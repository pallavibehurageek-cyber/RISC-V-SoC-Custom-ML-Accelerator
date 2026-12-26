#!/usr/bin/env bash
# Run the AXI4-Lite to DDR3 adapter test.
# Requires: Icarus Verilog (iverilog) and vvp.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
WORK=$(mktemp -d "/tmp/axi-ddr3-adapter.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

iverilog -g2012 -s tb_axi_ddr3_adapter \
    -o "$WORK/tb_axi_ddr3_adapter" \
    "$ROOT/rtl/hw/ddr3/ddr3_arbiter.v" \
    "$ROOT/rtl/hw/ddr3/axi_ddr3_adapter.v" \
    "$HERE/mig_ui_model.sv" \
    "$HERE/tb_axi_ddr3_adapter.sv"

output=$(cd "$WORK" && vvp -n ./tb_axi_ddr3_adapter)
printf '%s\n' "$output"

if ! grep -q "TEST PASSED" <<< "$output"; then
    echo "FAIL: AXI DDR3 adapter test did not pass" >&2
    exit 1
fi

echo "AXI DDR3 adapter test passed."
