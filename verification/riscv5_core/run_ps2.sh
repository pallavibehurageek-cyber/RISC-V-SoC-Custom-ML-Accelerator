#!/usr/bin/env bash
# Standalone PS/2 mouse-controller unit test.
# Needs: iverilog and vvp.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
OUT="$HERE/work/ps2"
mkdir -p "$OUT"
iverilog -g2005 -o "$OUT/sim" "$HERE/tb_ps2.v" "$ROOT/rtl/cores/riscv5/io/ps2.v"
vvp -n "$OUT/sim"
