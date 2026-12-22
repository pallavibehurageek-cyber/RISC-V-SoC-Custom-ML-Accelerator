# Standalone RV32IM reference verification

This folder contains non-UVM simulations for the optional five-stage RV32IM reference system in `rtl/cores/riscv5/`. These tests do not exercise or replace the primary PicoRV32/AXI/APB integration.

## Contents

- `tb_directed.v`, `programs/rv32i_test/`, `run_directed.sh`: directed RV32I instruction test and its program image.
- `tb_random.v`, `run_random.sh`: constrained-random RV32IM generation with a Python reference model and commit-trace comparison.
- `tb_program.v`, `run_riscv_tests.sh`: program runner and official RV32I/RV32M test runner.
- `tb_basys3.v`, `run_board_tests.sh`: simulation of the optional Basys 3 top, built-in firmware, UART loader and damaged-packet rejection.
- `tb_ps2.v`, `run_ps2.sh`: standalone PS/2 mouse-controller test.
- `tb_demo.v`, `run_demo.sh`, `prebuilt/nn_demo/`: optional TFT/PS2 demo testbench and its matching prebuilt program image.
- `load.py`, `elf2hex.py`, `link.ld`, `riscv-tests-env/`: packet/image utilities, memory map and ISA-test support.

The random generator is shared from `verification/riscv5/gen_random.py`. The directed harness uses the retained RV32I assembly and hex image under `programs/rv32i_test/`.

## Run

Run from this directory:

```sh
./run_directed.sh
./run_random.sh 100 400
./run_riscv_tests.sh
./run_ps2.sh
./run_board_tests.sh
./run_demo.sh
```

To run the standard standalone reference regression (directed, random, ISA, PS/2 and Basys 3) in sequence:

```sh
./run_reference_tests.sh
```

The optional TFT/PS/2 demo is run separately with `./run_demo.sh`; it writes PPM screen snapshots under `work/demo/`.

Requirements: Icarus Verilog (`iverilog` and `vvp`), Python 3 and Git. The ISA suite additionally needs a RISC-V GCC/binutils toolchain (default prefix `riscv64-unknown-elf-`; override with `CROSS=`). It downloads the upstream `riscv-tests` suite into the local `work/` directory on first use. The Basys 3 simulation uses the included `fpga/riscv5_basys3_reference/prebuilt/hello/` memory image. The optional TFT/PS2 demo uses the included `prebuilt/nn_demo/` image and writes PPM snapshots under `work/demo/`. The `+DIGIT` mode additionally requires a 784-byte digit image file.

## Important scope note

These are adapted reference testbenches and scripts. They have **not been executed in this destination repository**. The UVM screenshots under `documentation/uvm/riscv5_core/` and the reported historical pass/coverage figures are prior-run evidence, not a fresh run here. The TFT demo testbench requires additional matching demo firmware and assets.
