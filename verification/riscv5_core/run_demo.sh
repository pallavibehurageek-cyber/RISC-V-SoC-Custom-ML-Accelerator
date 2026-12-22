#!/usr/bin/env bash
# Run the optional RV32IM TFT + PS/2 demo testbench using its matching prebuilt image.
# Needs: iverilog and vvp. PPM screen snapshots are written to the local work directory.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
RTL="$ROOT/rtl/cores/riscv5"
SYSTOLIC="$ROOT/rtl/hw/systolic"
WORK="$HERE/work/demo"
IMAGE="$HERE/prebuilt/nn_demo"
mkdir -p "$WORK"
cp "$IMAGE"/*.hex "$WORK/"
iverilog -g2005 -o "$WORK/sim" "$HERE/tb_demo.v" \
    "$RTL/riscv_cpu.v" "$RTL"/components/*.v "$RTL"/system/*.v "$RTL"/io/*.v "$SYSTOLIC"/*.v
cd "$WORK"
vvp -n sim +MOUSE +MAXCYC=20000000
