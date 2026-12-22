#!/usr/bin/env bash
# Runs the standalone directed, random, ISA, PS/2 and Basys 3 reference tests.
# Needs: iverilog, vvp, python3, git and a RISC-V GCC toolchain.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
"$HERE/run_directed.sh"
"$HERE/run_random.sh" "${RANDOM_SEEDS:-10}" "${RANDOM_INSTRUCTIONS:-100}"
"$HERE/run_riscv_tests.sh" "${RISCV_TESTS_DIR:-$HERE/work/riscv-tests}"
"$HERE/run_ps2.sh"
"$HERE/run_board_tests.sh"
