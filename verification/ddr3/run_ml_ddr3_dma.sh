#!/usr/bin/env bash
# End-to-end test: DDR3 -> two input matrices -> active 4x4 MAC -> DDR3 writeback.
# Requires: Icarus Verilog (iverilog) and vvp.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
WORK=$(mktemp -d "/tmp/ml-ddr3-dma.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

iverilog -g2012 -s tb_ml_ddr3_dma \
    -o "$WORK/tb_ml_ddr3_dma" \
    "$ROOT/rtl/hw/mac_unit.v" \
    "$ROOT/rtl/hw/ml_accelerator.v" \
    "$ROOT/rtl/hw/ddr3/ddr3_arbiter.v" \
    "$ROOT/rtl/hw/ddr3/axi_ddr3_adapter.v" \
    "$ROOT/rtl/hw/ddr3/ml_ddr3_dma.v" \
    "$HERE/mig_ui_model.sv" \
    "$HERE/tb_ml_ddr3_dma.sv"

output=$(cd "$WORK" && vvp -n ./tb_ml_ddr3_dma)
printf '%s\n' "$output"

if ! grep -q "TEST PASSED" <<< "$output"; then
    echo "FAIL: end-to-end ML DDR3 DMA test did not pass" >&2
    exit 1
fi

echo "End-to-end ML DDR3 DMA test passed."
