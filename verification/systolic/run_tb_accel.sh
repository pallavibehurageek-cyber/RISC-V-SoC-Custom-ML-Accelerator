#!/usr/bin/env bash
# Run the standalone self-checking systolic accelerator testbench.
# Needs: iverilog and vvp.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
WORK="$HERE/work"
mkdir -p "$WORK"
iverilog -g2005 -o "$WORK/tb_accel" "$HERE/tb_accel.v" "$ROOT"/rtl/hw/systolic/*.v
(cd "$WORK" && vvp -n ./tb_accel +TESTS=${TESTS:-1000})
