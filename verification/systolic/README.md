# Systolic accelerator standalone verification

This testbench directly exercises the 4×4 INT8 systolic accelerator register interface. It is separate from both the PicoRV32/APB SoC testbench and the standalone five-stage RV32IM system.

## Run

From this directory:

```sh
./run_tb_accel.sh
```

Set `TESTS` to change the randomized test count, for example:

```sh
TESTS=5000 ./run_tb_accel.sh
```

Requires Icarus Verilog (`iverilog` and `vvp`). This testbench does not verify the AXI4-Lite/APB integration.
