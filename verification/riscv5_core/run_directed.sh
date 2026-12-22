#!/usr/bin/env bash
# Run the retained directed RV32I instruction testbench.
# Needs: iverilog and vvp.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
RTL="$ROOT/rtl/cores/riscv5"
SYSTOLIC="$ROOT/rtl/hw/systolic"
WORK="$HERE/work/directed"
mkdir -p "$WORK"
cp "$HERE/programs/rv32i_test/rv32i_test.hex" "$WORK/imem.hex"
for lane in 0 1 2 3; do
    printf '00\n%.0s' {1..8192} > "$WORK/dmem\${lane}.hex"
done
iverilog -g2005 -o "$WORK/sim" "$HERE/tb_directed.v" \
    "$RTL/riscv_cpu.v" "$RTL"/components/*.v "$RTL"/system/*.v "$RTL"/io/*.v "$SYSTOLIC"/*.v
(cd "$WORK" && vvp -n sim)
