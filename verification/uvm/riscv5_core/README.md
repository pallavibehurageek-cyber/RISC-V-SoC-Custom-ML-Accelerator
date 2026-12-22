# Five-stage RV32IM core UVM verification

Standalone UVM environment for the optional five-stage RV32IM reference core in `rtl/cores/riscv5/`. It is separate from the PicoRV32-based SoC in `rtl/hw/` and does not replace or connect to that SoC.

## Environment layout

- `env_lib/`: CPU interface, constrained-random instruction/program items, memory and program agents, commit and pipeline monitors, reference-model scoreboard, functional coverage, and bound pipeline assertions.
- `env/`: UVM environment and component connections.
- `test/`: package, test library, and simulation top.
- `ref/`: C RV32IM instruction-set simulator (ISS) and image-generation utility.
- `tests/riscv-tests/`: 48 RV32I/RV32M program images and their list.
- `sim/`: Xcelium/IMC file lists, Makefile, regression list, and coverage scripts.

The simulator file list uses the CPU and component RTL under `rtl/cores/riscv5/`. This UVM environment targets the five-stage core top directly; it does not instantiate the separate system wrapper or the primary PicoRV32 SoC.

## Run with Cadence Xcelium

From this directory:

```sh
cd sim
make run TEST=core_riscv_tests
make run TEST=core_rand_test SEED=7
make regress
make cov_merge cov_report
make cov_gui
```

The environment uses UVM 1.2 or IEEE 1800.2 as provided by Xcelium. IMC is needed for coverage merge/report targets.

## Run with Verilator

From `verification/uvm/`, with `UVM_HOME` set to the Accellera UVM source directory:

```sh
./run_verilator.sh core core_riscv_tests
./run_verilator.sh core core_rand_test +NPROG=20
```

## What is checked

The program agent loads instruction and data memories, starts the core, and waits for completion. The commit monitor observes architectural register writes; the scoreboard advances the C ISS and compares every committed register write and store, rather than comparing only final register contents. A pipeline monitor feeds the coverage model.

The interface and bound probe assertions check committed values, stall ordering, hold/flush interaction, divide-stall duration, branch-mispredict flushing, aligned program counters, and quiet bubbles.

| Test | Focus |
|---|---|
| `core_rand_test` | Constrained-random RV32IM programs |
| `core_hazard_test` | Forwarding and load-use stalls |
| `core_branch_test` | Branches, jumps, loops, prediction and flushes |
| `core_muldiv_test` | RV32M arithmetic and divider stalls |
| `core_riscv_tests` | 48 supplied RV32I/RV32M ISA test images |

## Reference results

The retained screenshots and reported results are from a prior Xcelium/IMC run of this standalone core environment. They are reference evidence only; this repository has not rerun those simulations. They do not represent results for the PicoRV32/APB SoC or the systolic accelerator.

The previous run's report describes 48/48 ISA images passing, 10/10 core-regression seeds passing, 235/235 functional coverage bins hit, and the intentionally injected load-use hazard bug being detected. These are reported historical figures, not a new result from this destination repository.

### Retained reference screenshots

**Regression and ISA tests**

![Core regression](../../../documentation/uvm/riscv5_core/core_regression.png)

![48 RV32I/RV32M tests](../../../documentation/uvm/riscv5_core/core_riscv_tests_pass.png)

**Coverage**

![IMC coverage hierarchy](../../../documentation/uvm/riscv5_core/core_imc_hierarchy.png)

![PC adder coverage before exclusions](../../../documentation/uvm/riscv5_core/core_pcadd4_before.png)

![PC adder coverage after exclusions](../../../documentation/uvm/riscv5_core/core_pcadd4_after.png)

**Bug injection**

![Load-use hazard bug caught](../../../documentation/uvm/riscv5_core/core_bug_injection_errors.png)

![Load-use hazard bug summary](../../../documentation/uvm/riscv5_core/core_bug_injection_summary.png)

**Pipeline waveforms**

![Load-use and branch mispredict waveforms](../../../documentation/uvm/riscv5_core/core_wave_loaduse_mispredict.png)

![Divide stall waveform](../../../documentation/uvm/riscv5_core/core_wave_divide_stall.png)
