#!/usr/bin/env bash
# Compile and run the complete PicoRV32 SoC with its behavioral DDR3 MIG model.
# Requires: Icarus Verilog (iverilog) and vvp.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
WORK=$(mktemp -d "/tmp/soc-ddr3.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

iverilog -g2012 -s tb_soc \
    -o "$WORK/tb_soc" \
    "$ROOT/rtl/hw/picorv32.v" \
    "$ROOT/rtl/hw/axi_bram.v" \
    "$ROOT/rtl/hw/axi2apb_bridge.v" \
    "$ROOT/rtl/hw/uart_tx.v" \
    "$ROOT/rtl/hw/apb_uart.v" \
    "$ROOT/rtl/hw/mac_unit.v" \
    "$ROOT/rtl/hw/ml_accelerator.v" \
    "$ROOT/rtl/hw/ddr3/ddr3_arbiter.v" \
    "$ROOT/rtl/hw/ddr3/axi_ddr3_adapter.v" \
    "$ROOT/rtl/hw/ddr3/ml_ddr3_dma.v" \
    "$HERE/mig_ui_model.sv" \
    "$ROOT/verification/tb_soc.sv"

(cd "$ROOT" && vvp -n "$WORK/tb_soc")
