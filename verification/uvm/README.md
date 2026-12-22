# UVM verification environments

This directory contains two separate, standalone verification environments:

- `riscv5_core/`: UVM verification for the optional five-stage RV32IM reference core in `rtl/cores/riscv5/`.
- `systolic_accel/`: UVM verification for the 4×4 INT8 systolic accelerator in `rtl/hw/systolic/`.

Neither environment is an integration-level test of the PicoRV32/APB SoC. The accelerator UVM environment exercises the accelerator register interface directly; the core UVM environment exercises the five-stage reference core directly.

Each subdirectory contains its own README and simulator files. Reference screenshots are stored under `documentation/uvm/` and are explicitly identified as prior-run evidence, not fresh runs in this repository.
