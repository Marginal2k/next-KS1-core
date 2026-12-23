#!/usr/bin/env bash
#
# WD1793 on tracks of real (copy protected) disk images: tools/make_fdc_img_test.py
# + sim/tb_fdc_img.vhd, GHDL. IMAGES=dir with V1.FDI V1.UDI prot.td0 (default build/images).
#
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GHDL="${GHDL:-$(command -v ghdl || echo "$LOCALAPPDATA/Programs/fpga-tools/ghdl/bin/ghdl.exe")}"
PYTHON="${PYTHON:-$(python3 -c "" 2>/dev/null && echo python3 || echo python)}"
W="${SIMDIR:-build/sim-fdc-img}"
OPTS=(--std=08 -fsynopsys -frelaxed)
cd "$ROOT"
rm -rf "$W"; mkdir -p "$W"
"$PYTHON" tools/make_fdc_img_test.py "$W" "${IMAGES:-build/images}"
for f in rtl/machine/fdc_wd.vhd rtl/machine/pi_spi.vhd sim/tb_fdc_img.vhd; do
   "$GHDL" -a "${OPTS[@]}" --workdir="$W" "$f"
done
"$GHDL" -e "${OPTS[@]}" --workdir="$W" tb_fdc_img
"$GHDL" -r "${OPTS[@]}" --workdir="$W" tb_fdc_img --assert-level=failure --ieee-asserts=disable -gg_dir="$W" 2>&1 | tee "$W/sim.log"
grep -q "IMAGE TEST PASSED" "$W/sim.log" || { echo "image test failed" >&2; exit 1; }
