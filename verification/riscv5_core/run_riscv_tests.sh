#!/usr/bin/env bash
# Run official RV32UI/RV32UM ISA tests on the optional five-stage core.
# Usage: run_riscv_tests.sh [path/to/riscv-tests]
# Needs: riscv64-unknown-elf-gcc, objcopy, python3, git, iverilog, vvp.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
RTL="$ROOT/rtl/cores/riscv5"
SYSTOLIC="$ROOT/rtl/hw/systolic"
CROSS=${CROSS:-riscv64-unknown-elf-}
TESTS=${1:-$HERE/work/riscv-tests}
WORK="$HERE/work/isa"
if [ ! -d "$TESTS/isa" ]; then
    mkdir -p "$(dirname "$TESTS")"
    git clone -q --depth 1 https://github.com/riscv-software-src/riscv-tests.git "$TESTS"
fi
mkdir -p "$WORK"
iverilog -g2005 ${VFLAGS:-} -o "$WORK/sim" "$HERE/tb_program.v" \
    "$RTL/riscv_cpu.v" "$RTL"/components/*.v "$RTL"/system/*.v "$RTL"/io/*.v "$SYSTOLIC"/*.v
pass=0; fail=0
for t in "$TESTS"/isa/rv32ui/*.S "$TESTS"/isa/rv32um/*.S; do
    name=$(basename "$(dirname "$t")")-$(basename "$t" .S)
    case $name in *fence_i|*ma_data) continue ;; esac
    d="$WORK/$name"
    mkdir -p "$d"
    ${CROSS}gcc -march=rv32im -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
        -I"$HERE/riscv-tests-env" -I"$TESTS/isa/macros/scalar" \
        -T "$HERE/link.ld" "$t" -o "$d/test.elf"
    python3 "$HERE/elf2hex.py" "$d/test.elf" "$d" "${CROSS}objcopy"
    result=$(cd "$d" && vvp -n "$WORK/sim" +MAXCYC=200000 | grep -E "PASS|FAIL|TIMEOUT")
    printf "%-16s %s\n" "$name" "$result"
    case $result in PASS*) pass=$((pass + 1)) ;; *) fail=$((fail + 1)) ;; esac
done
echo "riscv-tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
