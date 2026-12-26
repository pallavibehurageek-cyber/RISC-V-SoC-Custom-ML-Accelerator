# StrataSilicon: RISC-V Advanced Microarchitecture Systems

**RTL design, integration and verification of RISC-V processor architectures, memory-mapped SoCs and hardware acceleration engines.**

This repository brings together three related but separately scoped hardware designs:

1. A **PicoRV32-based bare-metal SoC** with AXI4-Lite, APB peripherals, on-chip BRAM, a custom fixed-point matrix accelerator, and a DDR3 memory/DMA path.
2. A **standalone five-stage RV32IM processor and reference SoC** with pipeline hazard handling, forwarding, branch prediction, and an iterative multiply/divide unit.
3. A **standalone 4×4 INT8 systolic-array accelerator** with operand gathering, double-buffered storage, post-processing, and a convolution/max-pooling layer engine. This accelerator is used by the optional five-stage reference system; it is not the active accelerator inside the PicoRV32 SoC.

The repository includes RTL, bare-metal firmware, simulation testbenches, UVM environments, FPGA reference files, and a Sky130/LibreLane reference flow. The sections below identify which artifacts belong to which design.

---

## Repository architecture at a glance

| Design | Main RTL | Role |
|---|---|---|
| PicoRV32 SoC | `rtl/hw/` | Primary AXI4-Lite/APB SoC with BRAM, Q4.4 matrix engine, UART and DDR3 DMA |
| Five-stage RV32IM system | `rtl/cores/riscv5/` | Separate pipelined CPU and memory-mapped reference system |
| INT8 systolic accelerator | `rtl/hw/systolic/` | Separate 4×4 array used by the five-stage reference system |

### Scope and integration boundaries

- `rtl/hw/soc_top.v` is the **primary SoC top**. It instantiates PicoRV32 and the Q4.4 4×4 single-MAC accelerator.
- `rtl/cores/riscv5/` contains a different, standalone five-stage RV32IM CPU and its own SoC wrapper. It is not instantiated by `rtl/hw/soc_top.v`.
- `rtl/hw/systolic/matmul_accel.v` is a separate INT8 systolic accelerator. The optional five-stage system wrapper uses this accelerator; the primary PicoRV32 SoC does not.
- The Basys 3 FPGA reference platform and the Sky130/LibreLane ASIC reference flow target the **five-stage RV32IM reference core**, not the PicoRV32/DDR3 SoC or the systolic accelerator.
- The primary SoC exposes a board-independent DDR3 MIG user interface. A board-specific MIG IP configuration, board pin constraints and physical DDR3 validation are not included.

---

## 1. Primary design: PicoRV32-based SoC

### System overview

The primary system is a bare-metal RISC-V SoC built around the PicoRV32 RV32IM processor. The CPU executes firmware from an 8 KB on-chip BRAM and accesses memory and peripherals through a memory-mapped address decoder.

Its main blocks are:

- PicoRV32 RV32IM processor with an AXI4-Lite master interface.
- 8 KB on-chip BRAM for boot/program/data storage.
- Address decode for BRAM, external DDR3 and peripheral address regions.
- AXI4-Lite-to-APB bridge for low-bandwidth peripheral control.
- Custom 4×4 Q4.4 fixed-point matrix-multiplication accelerator using a single MAC datapath.
- APB UART transmitter.
- External DDR3 access through AXI4-Lite-to-MIG adapters and a shared request arbiter.
- Dedicated APB-controlled DMA for the existing 4×4 accelerator.
- Bare-metal C firmware, RISC-V assembly startup and linker script.

### Primary SoC block diagram

```text
                         PicoRV32 RV32IM
                                |
                            AXI4-Lite
                                |
                         Address decode
                     _________|___________
                    |         |           |
                 8 KB BRAM  DDR3 path   AXI4-Lite
                              |         to APB
                         DDR3 arbiter       |
                         /        \      APB decoder
                    CPU port    DMA port  /   |    \
                       |          |      ML  UART  DMA
                  AXI-DDR3    AXI-DDR3    |          |
                   adapter     adapter   4x4 MAC <---+
                       \          /      engine
                        MIG user interface
                                |
                              DDR3
```

### Processor, interconnect and memory

The PicoRV32 core is configured for RV32IM and boots from address zero. The SoC routes CPU transactions to the selected target:

| Address region | Target |
|---|---|
| `0x0...` | On-chip BRAM |
| `0x1...` | External DDR3 window |
| `0x4...` and `0x5...` | AXI4-Lite-to-APB peripheral path |

The BRAM is 8 KB and is used for the firmware image, program execution and on-chip data/stack storage. The external DDR3 window is documented at `0x1000_0000–0x1FFF_FFFF` (256 MiB).

The AXI4-Lite-to-APB bridge separates processor-side transactions from the simpler peripheral register interfaces. The APB decoder selects the matrix accelerator, UART or DMA register block.

### Custom Q4.4 matrix accelerator

The accelerator actively integrated into the PicoRV32 SoC is a **4×4 matrix engine with one signed 8-bit multiply-accumulate datapath**. It is not the separate 16-PE systolic accelerator described later.

Key characteristics:

- Q4.4 fixed-point operands.
- 4×4 matrix operation.
- Single-MAC datapath reused across the computation.
- Explicit prepare, calculate and save sequencing.
- APB memory-mapped control and status.
- Dedicated DMA load and result-readback connections.

The DMA interface can load the accelerator's A/B operand arrays and retrieve its 16 32-bit result values. The accelerator's MAC sequencing includes explicit preparation, calculation and save phases so the final accumulated term is included before results are written back.

### DDR3 controller-side path and DMA

The SoC connects to an external DDR3 controller through a **board-independent MIG application/user interface**. The board-specific MIG IP is expected to be supplied by the FPGA project.

The DDR3 subsystem contains:

- `axi_ddr3_adapter.v`: AXI4-Lite-to-128-bit MIG request adapter.
- `ddr3_arbiter.v`: shared request arbitration and response routing for two clients.
- Two independent adapter paths: CPU on arbiter port 0 and accelerator DMA on port 1.
- A behavioral MIG user-interface model for simulation.
- Toggle-based clock-domain handshakes between the SoC clock and MIG `ui_clk`.

The arbiter uses round-robin request selection, tracks outstanding reads and routes returned data to the requesting port. Write completion is reported only after both the MIG command and write-data handshakes have been accepted.

The dedicated DMA is deliberately scoped to the existing 4×4 accelerator:

1. Reads two packed 4×4 INT8 input matrices from DDR3.
2. Transfers the operands into the active accelerator's A/B arrays.
3. Starts the matrix computation.
4. Reads sixteen 32-bit results from the accelerator.
5. Writes the result matrix back to DDR3.

This is a fixed-size accelerator DMA, **not a general-purpose tensor DMA**. The RTL exposes the MIG user-side signals, but the repository does not claim a completed board-specific DDR3 implementation, physical DDR3 validation, bandwidth measurement or post-integration timing result.

### Primary SoC memory-mapped peripherals

The APB peripheral region includes the accelerator, UART and DMA. The documented register map includes:

| Peripheral | Register | Address | Purpose |
|---|---|---:|---|
| ML accelerator | `ACCEL_CTRL` | `0x50000000` | Start/control |
| ML accelerator | `ACCEL_STATUS` | `0x50000004` | Accelerator status |
| ML accelerator | `MATRIX_A_BASE` | `0x50000040` | Matrix A base |
| ML accelerator | `MATRIX_B_BASE` | `0x50000080` | Matrix B base |
| UART | `TX_DATA` | `0x50000100` | Transmit data |
| UART | `TX_STATUS` | `0x50000104` | Transmitter status |
| ML DMA | `CTRL` | `0x50000200` | Start DMA |
| ML DMA | `STATUS` | `0x50000204` | Busy/done/error status |
| ML DMA | `SRC_A` | `0x50000208` | DDR3 source for A |
| ML DMA | `SRC_B` | `0x5000020C` | DDR3 source for B |
| ML DMA | `DST_C` | `0x50000210` | DDR3 destination for C |
| ML DMA | `CYCLES` | `0x50000214` | DMA cycle counter |

The external DDR3 window is mapped at `0x1000_0000–0x1FFF_FFFF`. Consult the RTL for the implemented address decode and register behavior.

### Bare-metal firmware

The primary SoC firmware is in `rtl/sw/`:

- `start.S`: assembly startup and stack initialization.
- `link.ld`: linker memory layout.
- `main.c`: example firmware that initializes matrix data, programs the DMA, starts the operation and reads back results.
- `include/accel.h` and `include/ml_ddr3_dma.h`: accelerator and DMA register definitions/helpers.
- `firmware.hex`: BRAM initialization image selected by the SoC RTL.
- `build_firmware.sh`: firmware build script.

Build from the repository root with the RISC-V GNU toolchain installed:

```sh
bash ./rtl/sw/build_firmware.sh
```

The script expects `riscv64-unknown-elf-gcc` and `riscv64-unknown-elf-objcopy` by default. Set `CROSS` to use a different toolchain prefix.

---

## 2. Standalone five-stage RV32IM processor

The separate processor in `rtl/cores/riscv5/` is a five-stage pipelined RV32IM reference CPU. It has its own datapath, control logic, memory system and memory-mapped peripherals. It is not the CPU used by the primary PicoRV32 SoC.

### Microarchitecture

The implementation includes:

- Five-stage instruction pipeline with pipeline registers.
- RV32I base integer datapath and RV32M multiply/divide support.
- Forwarding from later pipeline stages to the Execute stage.
- Load-use hazard detection with front-end stall and bubble insertion.
- Branch/jump misprediction flushing.
- Branch target buffer with 2-bit saturating prediction counters.
- Iterative restoring divider; divide operations stall the pipeline while the result is computed.
- Performance-event signals for retire, branch, jump and misprediction activity.

The multiply path supports the RV32M multiply variants. The iterative divide/remainder path handles signed and unsigned operations and the RISC-V divide-by-zero result behavior.

### Reference SoC and peripherals

The optional five-stage system wrapper is in `rtl/cores/riscv5/system/`. It includes instruction/data memories, memory-mapped I/O and the systolic accelerator connection. Its peripheral RTL includes UART transmit/receive and loader logic, seven-segment display, SPI TFT and PS/2 mouse support.

The system has a separate memory map and peripheral architecture from the PicoRV32 AXI4-Lite/APB SoC.

### FPGA and ASIC reference collateral

- `fpga/riscv5_basys3_reference/`: Basys 3 reference top, XDC constraints and Vivado build/program scripts for the five-stage reference system.
- `asic/riscv5_core_reference/`: SkyWater 130 nm / LibreLane configuration and SDC for the five-stage RV32IM core.

These are **reference flows for the five-stage core only**. They must not be interpreted as board implementation or RTL-to-GDS results for the primary PicoRV32 SoC or the systolic accelerator. See the corresponding folder READMEs for prerequisites and run instructions.

The ASIC folder retains source-flow reference figures, including reported area, timing, power and physical-verification summaries. Those figures have not been rerun or independently verified in this repository and are not presented as newly generated results.

---

## 3. Standalone INT8 systolic-array accelerator

The accelerator in `rtl/hw/systolic/` is a separate 4×4 output-stationary systolic array. It is used by the optional five-stage reference system, not by the primary PicoRV32 SoC.

### Processing-element architecture

The array contains 16 processing elements (PEs). Each PE:

- Multiplies signed INT8 A and B operands.
- Accumulates into a 32-bit result.
- Forwards A to its right neighbor and B to the PE below it.
- Retains its own output accumulator (output-stationary dataflow).

Operands are skewed by row and column so the matching A and B values reach each PE in the same cycle. The regular neighbor-to-neighbor data movement avoids requiring each PE to fetch operands independently from a shared memory.

### Accelerator capabilities

The RTL and design notes describe:

- 4×4 INT8 matrix tiles with INT32 accumulators.
- A programmable reduction length K.
- Accumulate mode across multiple runs.
- Two banks of operand buffers.
- A gather engine that reads strided operands from data memory.
- Background buffer filling while the array uses the other bank.
- Output post-processing with bias, scaling and ReLU.
- A layer engine for 3×3 convolution followed by 2×2 max pooling.
- A memory interface used by the gather and layer engines.

The layer engine can sequence tiles, gather input patches and weights, run the array, post-process outputs and write pooled results to data memory. Larger matrices are processed as 4×4 tiles by software or the layer engine.

### Systolic dataflow

For each reduction step k, a column of A is injected from the left and a row of B from the top. Row and column skew align the operands at each PE. Each PE accumulates one output element of C while forwarding operands to its neighbors.

The design notes specify a K + 6 cycle execution interval for a K-step 4×4 tile, accounting for the array's input skew and propagation to the farthest PE.

The notes also retain a historical 32×32 INT8 matrix-multiplication comparison reporting 238,905 CPU-only cycles and 22,806 CPU-plus-accelerator cycles (10.5×). These are documented reference measurements from the source design, not a fresh benchmark run in this repository.

---

## 4. Verification strategy

Verification assets are organized by design. The environments are not interchangeable and do not all target the primary SoC.

### Primary PicoRV32 SoC and DDR3 path

The primary SoC and DDR3-related testbenches include:

- `verification/tb_soc.sv`: SoC-level testbench with a behavioral MIG user-interface model.
- `verification/ddr3/tb_ddr3_arbiter.sv`: arbiter request/response behavior.
- `verification/ddr3/tb_axi_ddr3_adapter.sv`: AXI4-Lite-to-DDR3 adapter behavior.
- `verification/ddr3/tb_ml_ddr3_dma.sv`: fixed-size accelerator DMA behavior.
- `verification/ddr3/mig_ui_model.sv`: behavioral MIG model with memory and handshake/backpressure behavior.

Run the DDR3 scripts from the repository root when Icarus Verilog is installed:

```sh
bash ./verification/ddr3/run_ddr3_arbiter.sh
bash ./verification/ddr3/run_axi_ddr3_adapter.sh
bash ./verification/ddr3/run_ml_ddr3_dma.sh
bash ./verification/ddr3/run_soc_ddr3.sh
```

These scripts require `iverilog` and `vvp`. Testbench and script presence does not itself establish a passing simulation; run the commands in the target environment to obtain current results.

### Standalone systolic accelerator

The non-UVM testbench in `verification/systolic/` exercises the systolic accelerator's register interface. Run it from the repository root:

```sh
bash ./verification/systolic/run_tb_accel.sh
```

The `TESTS` environment variable can be used to change the randomized test count. This testbench does not verify the primary PicoRV32/APB SoC.

### Standalone five-stage RV32IM core

The non-UVM testbenches and scripts in `verification/riscv5_core/` cover directed, constrained-random, ISA, PS/2 and Basys 3 reference-system scenarios. Run from that directory:

```sh
cd verification/riscv5_core
./run_directed.sh
./run_random.sh
./run_riscv_tests.sh
./run_ps2.sh
./run_board_tests.sh
./run_reference_tests.sh
```

These scripts require Icarus Verilog and Python 3; the ISA suite additionally needs the RISC-V GCC/binutils toolchain. See the directory README for the optional TFT/PS2 demo and other requirements.

### UVM environments

Two standalone UVM environments are included:

- `verification/uvm/riscv5_core/`: five-stage RV32IM core UVM environment with program/memory agents, commit monitoring, a reference-model scoreboard, pipeline assertions and functional coverage.
- `verification/uvm/systolic_accel/`: systolic accelerator UVM environment with agent, sequences, scoreboard and functional coverage.

The core UVM environment compares committed architectural effects against an RV32IM instruction-set reference model. The accelerator UVM environment verifies the accelerator interface directly. **Neither UVM environment is an integration-level verification environment for the primary PicoRV32/APB SoC.**

The UVM flows use Cadence Xcelium; IMC is required for coverage merge/report targets. A Verilator runner is also provided for the core environment with a compatible UVM installation. Consult each UVM README for exact commands.

Screenshots under `documentation/uvm/` are retained reference artifacts from earlier runs. The accompanying READMEs explicitly distinguish those historical artifacts and reported results from fresh simulations in this repository. For example, the core README records prior-run figures of 48/48 ISA images, 10/10 regression seeds and 235/235 coverage bins; the systolic README records a prior 7/7 UVM test result. These are **historical reference figures, not newly rerun results**.

---

## 5. Repository layout

```text
.
├── rtl/
│   ├── hw/                         # Primary PicoRV32 SoC and active peripherals
│   │   ├── ddr3/                   # DDR3 adapter, arbiter and accelerator DMA
│   │   └── systolic/               # Separate INT8 systolic accelerator
│   ├── cores/riscv5/               # Standalone five-stage RV32IM reference system
│   └── sw/                         # Primary SoC bare-metal firmware
├── verification/
│   ├── ddr3/                       # Primary SoC DDR3-path testbenches
│   ├── systolic/                   # Standalone systolic accelerator testbench
│   ├── riscv5_core/                # Five-stage core non-UVM tests
│   └── uvm/
│       ├── riscv5_core/            # Five-stage core UVM environment
│       └── systolic_accel/         # Systolic accelerator UVM environment
├── fpga/riscv5_basys3_reference/   # Five-stage core Basys 3 reference platform
├── asic/riscv5_core_reference/     # Five-stage core Sky130/LibreLane reference flow
└── documentation/                 # Design notes, retained reports and waveform images
```

---

## 6. Tools and technologies

| Area | Technologies |
|---|---|
| RTL | Verilog, SystemVerilog |
| Processor architectures | PicoRV32 RV32IM, custom five-stage RV32IM |
| Interconnect | AXI4-Lite, APB |
| Memory | 8 KB BRAM, external DDR3 MIG user interface |
| Compute engines | Q4.4 single-MAC 4×4 matrix engine; separate INT8 4×4 systolic array |
| DMA | Fixed-size DDR3-to-accelerator matrix DMA |
| Firmware | C, RISC-V assembly, linker scripts |
| Simulation | Icarus Verilog, Verilator |
| Functional verification | SystemVerilog, UVM, assertions, scoreboards, functional coverage |
| FPGA reference | Xilinx Vivado, Basys 3 collateral for five-stage core |
| ASIC reference | SkyWater 130 nm, LibreLane, SDC |

---

## 7. Engineering topics demonstrated

- RISC-V processor and SoC architecture.
- Five-stage pipelining, data forwarding and hazard management.
- Branch target buffering and dynamic branch prediction.
- RV32M multiply/divide datapath design.
- AXI4-Lite and APB peripheral integration.
- On-chip BRAM and external-memory interfacing.
- DDR3 request arbitration, response routing and clock-domain handshaking.
- Fixed-point arithmetic and matrix-multiplication datapaths.
- Systolic-array dataflow, operand skewing and output-stationary accumulation.
- DMA-based data movement and memory-mapped control.
- Bare-metal firmware and hardware/software co-design.
- UVM agents, sequences, scoreboards, assertions and functional coverage.
- FPGA and ASIC reference-flow setup and report interpretation.

---

## Important implementation and results notes

- The PicoRV32 SoC, five-stage RV32IM reference system and systolic accelerator are separate design scopes. Do not infer that every block is integrated into one top-level system.
- The primary SoC's DDR3 connection is a MIG user-interface RTL boundary. Board-specific MIG generation, pin constraints and physical memory validation are not included.
- The Basys 3 and Sky130/LibreLane collateral applies to the optional five-stage RV32IM core only.
- Historical timing, synthesis, UVM, ASIC and performance figures are identified as reference results where applicable. They should not be represented as fresh results from the current repository without rerunning the corresponding flow.
- The primary SoC's earlier BRAM/APB timing baseline (158 MHz and +3.67 ns WNS) predates the DDR3 arbiter, adapters and DMA integration; it is not a current post-integration timing result.

