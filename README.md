RISC-V SoC with Custom ML Accelerator

🚀 Project Overview

This project implements a bare-metal RISC-V System-on-Chip (SoC) integrating a lightweight RISC-V processor with a custom hardware accelerator for matrix computation.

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

The overall architecture consists of the following major blocks:

                    ┌──────────────────────┐
                    │      PicoRV32        │
                    │      RV32IM CPU      │
                    └──────────┬───────────┘
                               │
                         AXI4-Lite Bus
                               │
                    ┌──────────▼──────────┐
                    │ AXI4-Lite → APB     │
                    │      Bridge         │
                    └──────────┬──────────┘
                               │
                             APB
              ┌────────────────┼────────────────┐
              │                │                │
              ▼                ▼                ▼
       ┌────────────┐   ┌──────────────┐   ┌────────────┐
       │ ML         │   │ APB UART     │   │ Other      │
       │ Accelerator│   │ Transmitter  │   │ Peripherals│
       └────────────┘   └──────────────┘   └────────────┘

                    ┌──────────────────────┐
                    │      8 KB BRAM       │
                    │ Boot / Code / Data   │
                    └──────────────────────┘

The architecture documented by the project uses a PicoRV32 RV32IM CPU, an AXI4-Lite to APB bridge, 8 KB BRAM, a custom matrix accelerator, and an APB UART.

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
- MAC-based processing
- Hardware-controlled computation
- 64-cycle matrix dot-product operation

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

### External DDR3 memory path

The SoC now includes a separate AXI4-Lite path for an external DDR3 memory controller:

- The CPU accesses the DDR3 window at `0x1000_0000–0x1FFF_FFFF`.
- `axi_ddr3_adapter.v` converts 32-bit AXI4-Lite reads/writes into 128-bit DDR3 BL8 line requests and maps the four byte strobes into the MIG write mask.
- A toggle-based clock-domain crossing transfers requests between the CPU clock and the MIG `ui_clk`.
- `ddr3_arbiter.v` arbitrates requests before the MIG native application interface, tracks outstanding reads and routes returned data using response tags.
- Arbiter port 0 is connected to the CPU adapter. Port 1 is reserved for a future accelerator DMA master and is currently inactive.

The SoC exposes the MIG user-side interface as top-level ports. The board-specific MIG IP configuration, DDR3 physical pin constraints and hardware validation are intentionally not included until a supported FPGA board is selected. No DDR3 bandwidth or timing result is claimed at this stage.

Simulation assets are located in `verification/ddr3/`: a behavioral MIG model, arbiter and AXI-adapter testbenches, and Icarus Verilog runner scripts. Run them from the repository root with:

```sh
bash ./verification/ddr3/run_ddr3_arbiter.sh
bash ./verification/ddr3/run_axi_ddr3_adapter.sh
```

Both scripts require `iverilog` and `vvp`.

---

🗺️ Memory-Mapped Peripheral Interface

The accelerator and UART are controlled using memory-mapped registers.

Peripheral| Register| Address| Access| Function
DDR3 Memory| "Memory Window"| "0x10000000–0x1FFFFFFF"| Read/Write| 256 MiB external memory window
ML Accelerator| "ACCEL_CTRL"| "0x50000000"| Write| Start computation
ML Accelerator| "ACCEL_STATUS"| "0x50000004"| Read| Accelerator status
ML Accelerator| "MATRIX_A_BASE"| "0x50000040"| Write| Matrix A base address
ML Accelerator| "MATRIX_B_BASE"| "0x50000080"| Write| Matrix B base address
UART| "TX_DATA"| "0x50000100"| Write| Transmit character
UART| "TX_STATUS"| "0x50000104"| Read| UART status

These addresses and register functions are documented in the original project.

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

"main.c"

The main C program communicates with the hardware using memory-mapped register accesses.

The original project uses a freestanding RISC-V compilation flow with "riscv64-unknown-elf-gcc" and converts the resulting executable into a Verilog-compatible firmware image.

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

The documented FPGA implementation achieved:

Maximum Frequency: 158 MHz

with:

Worst Negative Slack (WNS): +3.67 ns

The project reports this as achieved timing closure in Vivado.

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
Interconnect| AXI4-Lite / APB
Memory| 8 KB BRAM + external DDR3 (MIG user interface) + external DDR3 (MIG user interface)
Accelerator| Q4.4 Fixed-Point Matrix Multiplier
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
Memory| 8 KB BRAM
Peripheral| APB UART
FPGA Flow| Vivado
Reported Fmax| 158 MHz
Reported WNS| +3.67 ns

The architectural and timing values above come from the repository's current documentation.

---
