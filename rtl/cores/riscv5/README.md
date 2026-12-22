# Optional five-stage RV32IM reference system

This directory holds a standalone five-stage RV32IM CPU and its reference SoC wrapper. It is intentionally separate from the primary PicoRV32-based design in `rtl/hw/`.

## RTL layout

- `riscv_cpu.v`: five-stage RV32IM CPU.
- `components/`: datapath, pipeline registers, ALU/control, forwarding/hazard logic, branch predictor and multiply/divide unit.
- `system/`: instruction/data memories, memory-mapped I/O, complete `soc` integration and the legacy `pl_riscv_cpu` wrapper.
- `io/`: UART TX/RX and program loader, seven-segment display, SPI TFT and PS/2 controller.

The optional `system/soc.v` uses the systolic accelerator RTL in `rtl/hw/systolic/`. Its memory map and peripheral structure are distinct from the primary PicoRV32 AXI4-Lite/APB SoC.

## Related files

- Standalone and board-level simulation: `verification/riscv5_core/`.
- UVM environment: `verification/uvm/riscv5_core/`.
- Basys 3 reference implementation: `fpga/riscv5_basys3_reference/`.
- Sky130 core-only reference flow: `asic/riscv5_core_reference/`.

The five-stage CPU is an optional reference subsystem. It is not instantiated by `rtl/hw/soc_top.v`, and its timing, FPGA and ASIC reports must not be attributed to the primary SoC.
