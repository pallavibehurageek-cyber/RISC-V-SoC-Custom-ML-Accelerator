# Modular RISC-V SoC Architecture

**Design and Implementation of a Modular RISC-V System-on-Chip with Custom ML Acceleration, DMA and DDR3 Memory Interface**

## Project Overview

This project implements a modular, bare-metal RISC-V System-on-Chip (SoC) that integrates a lightweight processor, a custom fixed-point matrix accelerator, an accelerator-specific DMA engine, and an external DDR3 memory path.

The system combines a PicoRV32 RV32IM processor, AXI4-Lite interconnect, 8 KB on-chip BRAM, a custom Q4.4 fixed-point matrix-multiplication accelerator, an APB UART peripheral, and an external DDR3 memory path through a MIG-compatible user interface.

The project demonstrates hardware/software co-design in which the processor controls dedicated hardware through memory-mapped registers instead of relying on an operating system or standard runtime environment.


## Architecture separation: primary SoC and optional reference core

The primary project in this repository remains the **PicoRV32-based SoC**:

- `rtl/hw/soc_top.v`: PicoRV32, BRAM, AXI4-Lite-to-APB peripherals and the external DDR3 memory path.
- `rtl/hw/ddr3/`: AXI4-Lite-to-DDR3 adapter and MIG request arbiter.
- `rtl/sw/`: firmware and linker/startup files for that SoC.
- `verification/tb_soc.sv`, `verification/systolic/` and `verification/ddr3/`: SoC, systolic-accelerator and DDR3-path verification assets.

A second, **standalone five-stage RV32IM reference implementation** is also retained in separate folders. It is not wired into the PicoRV32 SoC and does not replace `rtl/hw/soc_top.v`:

- `rtl/cores/riscv5/`: five-stage CPU, pipeline components, memory/MMIO system wrapper and board peripherals.
- `verification/riscv5_core/`: standalone directed/random/ISA/PS2/Basys 3 tests, an optional TFT/PS2 demo runner, supporting tools and prebuilt test images.
- `verification/uvm/riscv5_core/`: UVM environment for the five-stage CPU.
- `fpga/riscv5_basys3_reference/`: separate Basys 3 reference top, XDC and Vivado build/program scripts.
- `asic/riscv5_core_reference/`: Sky130 / LibreLane reference configuration for the five-stage CPU only.

The five-stage reference system uses its own simple memory-mapped I/O architecture. Its Basys 3 and ASIC reference materials are **not** evidence of a board implementation or RTL-to-GDS flow for the primary PicoRV32/AXI/APB SoC. See the folder READMEs before running either flow.

---

🎯 Objectives

- Build a complete RISC-V-based SoC.
- Integrate a lightweight RV32IM processor.
- Implement a custom hardware accelerator for matrix operations.
- Use fixed-point arithmetic for hardware-efficient computation.
- Connect peripherals through AXI4-Lite and APB interfaces.
- Add an external DDR3 memory path through an AXI4-Lite adapter and shared MIG request arbiter.
- Implement memory-mapped control and status registers.
- Develop bare-metal firmware for SoC control.
- Create a custom assembly startup sequence and linker script.
- Verify the integrated hardware/software system.
- Evaluate FPGA timing performance.

---

🏗️ System Architecture

The main data and control paths are:

```text
                         PicoRV32 RV32IM
                                |
                           AXI4-Lite
                                |
                     +----------+-----------+
                     |                      |
                 Address decode       AXI-to-DDR3
                     |                 CPU adapter
          +----------+---------+             |
          |                    |              |
       8 KB BRAM          AXI-to-APB       DDR3 arbiter
                               |           /         \
                         APB decoder   CPU port 0   DMA port 1
                         /    |    \                  |
                       ML    UART  ML DMA         DMA adapter
                       |            |                 |
                 4x4 MAC engine     +-----------------+
                                      MIG user interface
                                               |
                                            DDR3

ML DMA reads A/B matrices from DDR3, loads the 4x4 MAC engine,
then writes the 16 INT32 results back to DDR3.
```

The primary SoC combines PicoRV32, 8 KB boot/data BRAM, an AXI4-Lite-to-APB peripheral path, the existing 4×4 single-MAC accelerator, an APB UART, and a separate DDR3 data path shared by the CPU and accelerator DMA.

---

🧠 RISC-V Processor

The processor subsystem is based on PicoRV32, configured around the RV32IM instruction set.

The CPU executes the bare-metal firmware stored in the on-chip memory and communicates with the hardware peripherals through memory-mapped addresses.

This allows software instructions to control the ML accelerator and UART without requiring an operating system.

---

⚡ Custom ML Accelerator

The SoC includes a custom accelerator designed for fixed-point matrix multiplication.

Accelerator Characteristics

- Q4.4 fixed-point arithmetic
- 4 × 4 matrix computation
- One signed 8-bit multiply-accumulate datapath
- Explicit prepare, calculate and result-save sequencing
- APB programming plus a dedicated DMA load/readback path

The accelerator is accessed through memory-mapped APB registers, allowing the RISC-V processor to configure and start computations from software.

Conceptual Data Flow

Matrix A ──┐
           │
           ▼
      ┌───────────┐
      │ ML        │
      │ Accelerator│
      └─────┬─────┘
            │
            ▼
        Matrix Result

The dedicated hardware datapath allows matrix operations to be performed without executing every multiplication and accumulation operation directly on the CPU.

---

🔌 AXI4-Lite to APB Interconnect

The system uses an AXI4-Lite to APB bridge to connect the processor-side bus infrastructure with low-complexity peripheral interfaces.

PicoRV32
   │
   ▼
AXI4-Lite
   │
   ▼
AXI4-Lite → APB Bridge
   │
   ├──────────► ML Accelerator
   │
   └──────────► UART

This architecture separates the processor/interconnect side from the peripheral-control side.

---

💾 Memory System

The SoC contains 8 KB of BRAM used for:

- Bootloader
- Program instructions
- Data
- Stack

The memory is therefore shared by the bare-metal firmware environment and processor execution system.

### External DDR3 memory and accelerator DMA

The SoC exposes a board-independent MIG user interface and maps a 256 MiB external DDR3 window at `0x1000_0000–0x1FFF_FFFF`.

- The CPU reaches DDR3 through `axi_ddr3_adapter.v` on arbiter port 0.
- The fixed-size 4×4 matrix DMA reaches DDR3 through a second `axi_ddr3_adapter.v` on arbiter port 1.
- `ddr3_arbiter.v` performs round-robin arbitration, tracks outstanding reads, returns read data to the requesting port and generates a write-completion pulse only after MIG has accepted both the command and write-data beat.
- Both adapters cross from the CPU clock into the MIG `ui_clk` domain using toggle-based bundled-data handshakes.
- `ml_ddr3_dma.v` reads two packed 4×4 INT8 matrices (each stored in one 128-bit DDR3 line, fetched as four 32-bit AXI words), loads the active APB accelerator's internal A/B arrays, starts the existing single-MAC engine, then writes the sixteen 32-bit results back as four 128-bit DDR3 lines.
- `ml_accelerator.v` now exposes a dedicated DMA load/readback interface. Its MAC sequencing uses explicit prepare, calculate and save phases so the saved dot product includes all four products.

The DMA is intentionally specific to the existing 4×4 accelerator; it is not presented as a general-purpose tensor DMA. The SoC top exposes the MIG user-side ports, but no board-specific MIG IP, pin constraints or physical DDR3 board validation are included because an Arty A7-35T (or another DDR3-capable board) has not been established as your hardware target. No DDR3 bandwidth or timing result is claimed.

Simulation assets are in `verification/ddr3/`. Run these from the repository root with Icarus Verilog:

```sh
bash ./verification/ddr3/run_ddr3_arbiter.sh
bash ./verification/ddr3/run_axi_ddr3_adapter.sh
bash ./verification/ddr3/run_ml_ddr3_dma.sh
bash ./verification/ddr3/run_soc_ddr3.sh
```

The first three are focused regressions; the last compiles and runs the complete SoC with the behavioral MIG model. All require `iverilog` and `vvp`.

---

🗺️ Memory-Mapped Peripheral Interface

The accelerator and UART are controlled using memory-mapped registers.

Peripheral| Register| Address| Access| Function
DDR3 Memory| "Memory Window"| "0x10000000–0x1FFFFFFF"| Read/Write| 256 MiB external memory window
ML Accelerator| "ACCEL_CTRL"| "0x50000000"| Write| Start the accelerator directly through APB
ML DDR3 DMA| "CTRL"| "0x50000200"| Write| Start one 4×4 DDR3-to-accelerator operation
ML DDR3 DMA| "STATUS"| "0x50000204"| Read| Bit 0 busy, bit 1 done, bit 2 error
ML DDR3 DMA| "SRC_A"| "0x50000208"| Read/Write| 16-byte-aligned DDR3 base of packed matrix A
ML DDR3 DMA| "SRC_B"| "0x5000020C"| Read/Write| 16-byte-aligned DDR3 base of packed matrix B
ML DDR3 DMA| "DST_C"| "0x50000210"| Read/Write| 16-byte-aligned DDR3 base for sixteen INT32 results
ML DDR3 DMA| "CYCLES"| "0x50000214"| Read| Clock cycles consumed by the last/current DMA operation
ML Accelerator| "ACCEL_STATUS"| "0x50000004"| Read| Accelerator status
ML Accelerator| "MATRIX_A_BASE"| "0x50000040"| Write| Matrix A base address
ML Accelerator| "MATRIX_B_BASE"| "0x50000080"| Write| Matrix B base address
UART| "TX_DATA"| "0x50000100"| Write| Transmit character
UART| "TX_STATUS"| "0x50000104"| Read| UART status

The APB address decoder in `rtl/hw/soc_top.v` selects the accelerator, UART and DMA register blocks using the address region.

---

📡 UART Peripheral

An APB-based UART transmitter provides a simple communication interface for the SoC.

The documented configuration uses:

- 115200 baud
- Memory-mapped transmit register
- Hardware status polling

The processor can write characters to the UART through the "TX_DATA" register and check the transmitter state using "TX_STATUS".

---

💻 Bare-Metal Firmware

The system operates without an operating system or standard C runtime.

The firmware environment contains three important elements:

"start.S"

Custom assembly startup code initializes the processor environment and sets the stack pointer.

"link.ld"

A custom linker script defines the memory layout and places the boot code at the required memory address.

"main.c" and "include/ml_ddr3_dma.h"

The bare-metal example places two packed 4×4 INT8 matrices in DDR3, programs the DMA source/destination registers, starts the accelerator transfer and reads the sixteen INT32 results back from DDR3.

Build the updated firmware image from the repository root:

```sh
bash ./rtl/sw/build_firmware.sh
```

The script uses `riscv64-unknown-elf-gcc` and `riscv64-unknown-elf-objcopy`, and regenerates `rtl/sw/firmware.hex`, which is the BRAM initialization file selected by `soc_top.v`. Override the toolchain prefix with `CROSS` when needed.

---

🔄 Hardware/Software Co-Design Flow

             ┌─────────────────┐
             │  RISC-V CPU     │
             └────────┬────────┘
                      │
                      ▼
             ┌─────────────────┐
             │ Bare-Metal      │
             │ Firmware        │
             └────────┬────────┘
                      │
              Memory-Mapped I/O
                      │
          ┌───────────┴───────────┐
          ▼                       ▼
 ┌─────────────────┐     ┌─────────────────┐
 │ ML Accelerator  │     │      UART       │
 └─────────────────┘     └─────────────────┘

This creates a hardware/software interface where software configures specialized hardware through registers.

---

⏱️ FPGA Timing Performance

The original BRAM/APB baseline implementation reported:

Maximum Frequency: 158 MHz

Worst Negative Slack (WNS): +3.67 ns

These are historical baseline figures from before the DDR3 arbiter, adapters and DMA integration. They are **not** post-integration timing results. Re-run Vivado synthesis and implementation on the updated SoC before reporting a current Fmax or WNS.

---

🧪 Verification & Testing

The integrated system can be evaluated at multiple levels:

RTL Level

Verify individual modules such as:

- CPU interface
- Bus bridge
- Accelerator
- UART
- Memory

Integration Level

Verify:

- Processor-to-peripheral communication
- Memory-mapped register accesses
- Accelerator control
- UART transmission
- System-level data flow

Hardware Level

Evaluate:

- FPGA synthesis
- Timing closure
- Maximum operating frequency
- Resource utilization

---

🛠️ Technologies Used

Category| Technology
Processor| PicoRV32
ISA| RV32IM
HDL| Verilog
Interconnect| AXI4-Lite / APB / MIG native application interface
Memory| 8 KB BRAM + external DDR3 (MIG user interface)
Accelerator| Q4.4 4×4 single-MAC matrix multiplier
DMA| APB-controlled DDR3 matrix load and result writeback
Peripheral| APB UART
Firmware| C + RISC-V Assembly
FPGA Flow| Vivado
Target| FPGA

---

🧠 Skills Demonstrated

- RISC-V Architecture
- SoC Design
- RTL Design
- Verilog
- Digital System Architecture
- AXI4-Lite
- APB
- Hardware/Software Co-Design
- Fixed-Point Arithmetic
- Matrix Multiplication Hardware
- Memory-Mapped I/O
- DDR3 Arbitration and DMA
- Clock-Domain Crossing
- Bare-Metal Firmware
- FPGA Synthesis
- Timing Analysis
- Hardware Accelerator Design

---

📚 Key Learning Outcomes

This project provides practical exposure to:

- Integrating a RISC-V processor into an SoC
- Designing custom hardware accelerators
- Connecting peripherals through standard bus protocols
- Using memory-mapped registers
- Developing bare-metal firmware
- Working with fixed-point arithmetic
- Understanding hardware/software interaction
- Building and synthesizing an FPGA-based SoC
- Interpreting FPGA timing results

---

📌 Project Summary

Parameter| Details
Architecture| RISC-V SoC
CPU| PicoRV32
ISA| RV32IM
ML Accelerator| 4 × 4 Matrix Multiplication
Arithmetic| Q4.4 Fixed Point
Interconnect| AXI4-Lite → APB
Memory| 8 KB BRAM + external DDR3 (MIG interface)
DMA| APB-controlled 4×4 matrix load/compute/writeback
Peripheral| APB UART
FPGA Flow| Vivado
Baseline Fmax (pre-DDR3)| 158 MHz
Baseline WNS (pre-DDR3)| +3.67 ns

The architectural and timing values above come from the repository's current documentation.

---
