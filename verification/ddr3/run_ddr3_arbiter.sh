#!/usr/bin/env bash
# Run the DDR3 arbiter regression with randomized MIG backpressure seeds.
# Requires: Icarus Verilog (iverilog) and vvp.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
WORK=$(mktemp -d "/tmp/ddr3-arbiter.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

if [ "$#" -eq 0 ]; then
    set -- 1 2 3 7 42
fi

for seed in "$@"; do
    echo "===== DDR3 arbiter test: seed $seed ====="
    iverilog -g2012 -D"DDR3_ARB_TB_SEED=$seed" -s tb_ddr3_arbiter \
        -o "$WORK/tb_ddr3_arbiter" \
        "$ROOT/rtl/hw/ddr3/ddr3_arbiter.v" \
        "$HERE/mig_ui_model.sv" \
        "$HERE/tb_ddr3_arbiter.sv"

    output=$(cd "$WORK" && vvp -n ./tb_ddr3_arbiter)
    printf '%s\n' "$output"

    if ! grep -q "TEST PASSED" <<< "$output"; then
        echo "FAIL: arbiter test did not pass for seed $seed" >&2
        exit 1
    fi
done

echo "DDR3 arbiter regression passed for all requested seeds."
