# Systolic accelerator UVM environment

Standalone UVM verification environment for the 4×4 INT8 systolic matrix-multiply accelerator.

## Layout
- `env_lib/`: interface, agent, sequences, scoreboard, and coverage
- `env/`: UVM environment
- `test/`: package, test library, and simulation top
- `sim/`: Xcelium/IMC scripts, file lists, and regression list

The simulator file list points to the RTL in `rtl/hw/systolic/`. The environment is standalone; it is not connected to the PicoRV32/APB SoC top level.

## Run
From this directory:

```sh
cd sim
make run TEST=accel_rand_test
make regress
make cov_merge cov_report
```

Requires Cadence Xcelium with UVM support. IMC is required for coverage merge/report targets.
