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


## Reference regression evidence

The following screenshots are retained as reference artifacts from the standalone systolic-accelerator UVM run. They document that accelerator environment only; they are not results for the PicoRV32/APB SoC and have not been rerun in this destination repository.

- Regression summary: ![Accelerator regression](../../../documentation/uvm/systolic_accel/accel_regression.png)
- Scoreboard summary: ![Accelerator scoreboard](../../../documentation/uvm/systolic_accel/accel_scoreboard_summary.png)
- Assertions: ![Accelerator assertions](../../../documentation/uvm/systolic_accel/accel_assertions.png)
- Bug injection: ![Accelerator bug injection](../../../documentation/uvm/systolic_accel/accel_bug_injection.png)
- K × clear coverage: ![K x clear coverage](../../../documentation/uvm/systolic_accel/accel_cov_k_x_clear.png)
- Product coverage: ![Product coverage](../../../documentation/uvm/systolic_accel/accel_cov_products.png)
- Result coverage: ![Result coverage](../../../documentation/uvm/systolic_accel/accel_cov_results.png)


## Annotated coverage reference

The source verification notes report 7/7 accelerator UVM tests passing in Xcelium with the output stage and gather engine enabled. These are copied report artifacts, not a fresh simulation in this repository.

- Coverage summary: ![Coverage summary](../../../documentation/uvm/systolic_accel/accel_coverage_summary.png)
- Covergroups: ![Covergroups](../../../documentation/uvm/systolic_accel/accel_covergroups.png)
- IMC overview: ![IMC overview](../../../documentation/uvm/systolic_accel/accel_imc_overview.png)
