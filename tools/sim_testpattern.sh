#!/usr/bin/env bash
#
# Simulate machine(testpattern) with GHDL and check the picture.
#
#   tools/sim_testpattern.sh
#
# Output: build/sim/frame.txt (pixel dump), build/sim/frame.png,
#         pass/fail of the pixel comparison and of the key/F1 checks.
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GHDL="${GHDL:-$(command -v ghdl || echo "$LOCALAPPDATA/Programs/fpga-tools/ghdl/bin/ghdl.exe")}"
W="$ROOT/build/sim"
OPTS=(--std=08 -fsynopsys -frelaxed)

rm -rf "$W"; mkdir -p "$W"
cd "$ROOT"

for f in rtl/board/next/video/zxula_timing.vhd rtl/machine/machine_testpattern.vhd sim/tb_machine_testpattern.vhd; do
   "$GHDL" -a "${OPTS[@]}" --workdir="$W" "$f"
done
"$GHDL" -e "${OPTS[@]}" --workdir="$W" tb_machine_testpattern

log="$W/sim.log"
"$GHDL" -r "${OPTS[@]}" --workdir="$W" tb_machine_testpattern --assert-level=error 2>&1 | tee "$log"
grep -q "SIMULATION DONE" "$log" || { echo "simulation did not finish" >&2; exit 1; }
! grep -q "(assertion error)" "$log" || { echo "assertion errors" >&2; exit 1; }

python -I tools/check_sim_frame.py "$W/frame.txt" sdcard/machines/ks1test/screen.scr "$W/frame.png"
