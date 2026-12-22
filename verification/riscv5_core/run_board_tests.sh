#!/usr/bin/env bash
# Simulate the optional Basys 3 reference top: boot image, UART load and bad-checksum reject.
# Needs: iverilog, vvp, python3.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
RTL="$ROOT/rtl/cores/riscv5"
SYSTOLIC="$ROOT/rtl/hw/systolic"
BOARD="$ROOT/fpga/riscv5_basys3_reference"
WORK="$HERE/work/board"
PREBUILT="$BOARD/prebuilt/hello"
mkdir -p "$WORK"
python3 "$HERE/load.py" --dump "$WORK/hello.pkt" "$PREBUILT" > /dev/null
compile() {
    iverilog -g2005 -o "$1/sim" "$HERE/tb_basys3.v" "$BOARD/basys3_top.v" \
        "$RTL/riscv_cpu.v" "$RTL"/components/*.v "$RTL"/system/*.v "$RTL"/io/*.v "$SYSTOLIC"/*.v
}
pass=0; fail=0
check() {
    if echo "$2" | grep -q "BOARD PASS"; then
        echo "PASS  $1"; pass=$((pass + 1))
    else
        echo "FAIL  $1"; echo "$2" | tail -15; fail=$((fail + 1))
    fi
}
mkdir -p "$WORK/built_in"
cp "$PREBUILT"/*.hex "$WORK/built_in/"
compile "$WORK/built_in"
check "program in built-in memories, UART output" "$(cd "$WORK/built_in" && vvp -n sim)"
mkdir -p "$WORK/empty"
cd "$WORK/empty"
python3 -c "open('imem.hex','w').write('00000000\n' * 4096); [open('dmem%d.hex' % i,'w').write('00\n' * 8192) for i in range(4)]"
compile "$WORK/empty"
check "program loaded over UART" "$(vvp -n sim +LOAD=../hello.pkt 2>/dev/null)"
check "damaged program rejected" "$(vvp -n sim +LOAD=../hello.pkt +EXPECT_E 2>/dev/null)"
echo "board tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
