#!/usr/bin/env bash
#
# Unit test of membrane_stick (joystick -> keys): sim/tb_mstick.vhd.
#
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GHDL="${GHDL:-$(command -v ghdl || echo "$LOCALAPPDATA/Programs/fpga-tools/ghdl/bin/ghdl.exe")}"
W=build/sim-mstick
OPTS=(--std=08 -fsynopsys -frelaxed)
cd "$ROOT"
rm -rf "$W"; mkdir -p "$W"
# the RAM model first (it is in the tb file), then membrane_stick, then the tb again
"$GHDL" -a "${OPTS[@]}" --workdir="$W" sim/tb_mstick.vhd 2>/dev/null || true
"$GHDL" -a "${OPTS[@]}" --workdir="$W" rtl/board/next/input/membrane/membrane_stick.vhd
"$GHDL" -a "${OPTS[@]}" --workdir="$W" sim/tb_mstick.vhd
"$GHDL" -e "${OPTS[@]}" --workdir="$W" tb_mstick
"$GHDL" -r "${OPTS[@]}" --workdir="$W" tb_mstick 2>&1 | sed 's/.*note): //'
