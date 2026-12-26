#!/usr/bin/env bash
# Build the bare-metal RISC-V firmware image used by axi_bram INIT_FILE.
# Requires riscv64-unknown-elf-gcc and riscv64-unknown-elf-objcopy.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
CROSS=${CROSS:-riscv64-unknown-elf}

command -v "${CROSS}-gcc" >/dev/null 2>&1 || {
    echo "Missing ${CROSS}-gcc; set CROSS to your RISC-V toolchain prefix." >&2
    exit 1
}
command -v "${CROSS}-objcopy" >/dev/null 2>&1 || {
    echo "Missing ${CROSS}-objcopy; set CROSS to your RISC-V toolchain prefix." >&2
    exit 1
}

"${CROSS}-gcc" \
    -march=rv32im -mabi=ilp32 -O2 \
    -ffreestanding -fno-builtin \
    -nostdlib -nostartfiles \
    -I"$HERE/include" \
    -Wl,-T,"$HERE/link.ld" \
    "$HERE/start.S" "$HERE/main.c" \
    -o "$HERE/firmware.elf"

"${CROSS}-objcopy" -O verilog --verilog-data-width=4 "$HERE/firmware.elf" "$HERE/firmware.hex"

echo "Built $HERE/firmware.hex"
