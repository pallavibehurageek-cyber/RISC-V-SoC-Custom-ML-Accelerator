# UVM verification environments

This directory contains two separate, standalone verification environments:

- `riscv5_core/`: UVM verification for the optional five-stage RV32IM reference core in `rtl/cores/riscv5/`.
- `systolic_accel/`: UVM verification for the 4×4 INT8 systolic accelerator in `rtl/hw/systolic/`.

Neither environment is an integration-level test of the PicoRV32/APB SoC. The accelerator UVM environment exercises the accelerator register interface directly; the core UVM environment exercises the five-stage reference core directly.

Each subdirectory contains its own README and simulator files. Reference screenshots are stored under `documentation/uvm/` and are explicitly identified as prior-run evidence, not fresh runs in this repository.


## Other standalone reference verification

Non-UVM simulation scripts and board-level testbenches for the optional five-stage RV32IM reference system are in `verification/riscv5_core/`. Its tests and the UVM environment here remain separate from the primary PicoRV32/AXI/APB SoC. See `verification/riscv5_core/README.md` for the available Icarus commands.
