# Optional five-stage RV32IM core

This is a standalone reference core and is kept separate from the PicoRV32-based SoC in `rtl/hw/`. It is not connected to `soc_top.v` by default.

## Contents
- `riscv_cpu.v`: five-stage RV32IM CPU top
- `components/`: pipeline registers, datapath, control, hazard, branch-prediction, ALU, and multiply/divide modules

Compile the core with the complete `components/` directory on the simulator source list. No board-level integration or timing result is implied by this RTL-only transfer.
