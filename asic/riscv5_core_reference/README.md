# Sky130 RTL-to-GDS reference flow: five-stage RV32IM core

This flow hardens the optional core in `rtl/cores/riscv5/`. It is **not** an RTL-to-GDS flow for the PicoRV32/APB SoC or the systolic accelerator.

## Configuration

- PDK: SkyWater 130 nm (`sky130A`)
- Clock constraint: 50 ns (20 MHz)
- Core utilisation target: 40%
- Placement density target: 50%
- Flow: LibreLane with a dedicated SDC and post-global-route repair enabled

## Reported reference results

The source flow documentation reports a 0.52 mm² die, approximately 18k logic cells (99k including fill/tap/decap), zero DRC/LVS/antenna violations, +3.6 ns worst-corner setup slack at 20 MHz, and approximately 11 mW typical power.

These are reference results associated with this five-stage RV32IM core snapshot. They have not been rerun or independently verified in this destination repository and must not be presented as results for the PicoRV32 SoC or the systolic accelerator.

## Run

From a LibreLane Nix shell:

```sh
cd asic/riscv5_core_reference
librelane config.json
```

The design source paths in `config.json` point to `rtl/cores/riscv5/`. The generated reports and GDS are produced by the local LibreLane run.
