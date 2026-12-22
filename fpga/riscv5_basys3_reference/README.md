# Optional RV32IM Basys 3 reference implementation

This folder contains a separate board-level reference implementation for the five-stage RV32IM core in `rtl/cores/riscv5/`. It is **not** the board top for the PicoRV32 / AXI4-Lite / APB SoC in `rtl/hw/`.

## Contents

- `basys3_top.v`: Basys 3 clock/reset, UART, LEDs, 7-segment display, SPI TFT and PS/2 mouse integration.
- `basys3.xdc`: Basys 3 pin and timing constraints.
- `build.tcl`: Vivado batch build; RTL file paths have been adapted to this repository.
- `program.tcl`: programs the generated bitstream over the Vivado hardware server.
- `prebuilt/hello/`: instruction and data memory images used as the default initial program.

## Build

From the repository root, with Vivado on PATH:

```sh
vivado -mode batch -source fpga/riscv5_basys3_reference/build.tcl
```

Optional clock frequency in MHz and an alternate directory containing `imem.hex` and `dmem0..3.hex`:

```sh
vivado -mode batch -source fpga/riscv5_basys3_reference/build.tcl -tclargs 50 fpga/riscv5_basys3_reference/prebuilt/hello
```

The bitstream is written to `fpga/riscv5_basys3_reference/build/basys3_rv32im.bit`. To program a connected Basys 3:

```sh
vivado -mode batch -source fpga/riscv5_basys3_reference/program.tcl
```

## Scope

This is a standalone reference platform for the optional five-stage core and its memory-mapped peripherals. It does not replace `rtl/hw/soc_top.v`, and its board timing, resource and performance figures must not be attributed to the PicoRV32/APB SoC. The provided prebuilt memory image has not been rebuilt or tested from this destination repository.
