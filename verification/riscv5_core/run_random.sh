#!/usr/bin/env bash
# Random differential RV32IM test: RTL commit trace and final state vs Python model.
# Usage: verification/riscv5_core/run_random.sh [num_seeds] [instructions_per_program]
# Needs: iverilog, vvp, python3.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
RTL="$ROOT/rtl/cores/riscv5"
SYSTOLIC="$ROOT/rtl/hw/systolic"
WORK="$HERE/work/random"
GEN="$ROOT/verification/riscv5/gen_random.py"
N=${1:-100}
L=${2:-400}
mkdir -p "$WORK"
iverilog -g2005 ${VFLAGS:-} -o "$WORK/rsim" "$HERE/tb_random.v" \
    "$RTL/riscv_cpu.v" "$RTL"/components/*.v "$RTL"/system/*.v "$RTL"/io/*.v "$SYSTOLIC"/*.v
cd "$WORK"
pass=0; fail=0; total=0
for s in $(seq 1 "$N"); do
    n=$(python3 "$GEN" "$s" "$L")
    total=$((total + n))
    vvp -n rsim +CYC=$((L * 20)) > /dev/null 2>&1
    grep '^R' got_trace.txt > got_r.txt || true
    grep '^R' expect_trace.txt > exp_r.txt || true
    grep '^S' got_trace.txt > got_s.txt || true
    grep '^S' expect_trace.txt > exp_s.txt || true
    if cmp -s got.txt expect.txt && cmp -s got_r.txt exp_r.txt && cmp -s got_s.txt exp_s.txt; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        echo "FAIL seed $s"
    fi
done
echo "random test: $pass passed, $fail failed ($total instructions executed)"
[ "$fail" -eq 0 ]
