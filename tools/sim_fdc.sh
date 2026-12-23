#!/usr/bin/env bash
#
# WD1793 + Pi SPI unit test (sim/tb_fdc.vhd), GHDL.
#
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GHDL="${GHDL:-$(command -v ghdl || echo "$LOCALAPPDATA/Programs/fpga-tools/ghdl/bin/ghdl.exe")}"
PYTHON="${PYTHON:-$(python3 -c "" 2>/dev/null && echo python3 || echo python)}"
W="${SIMDIR:-build/sim-fdc}"
OPTS=(--std=08 -fsynopsys -frelaxed)
cd "$ROOT"
rm -rf "$W"; mkdir -p "$W"
"$PYTHON" tools/make_fdc_test.py "$W"
for f in rtl/machine/fdc_wd.vhd rtl/machine/pi_spi.vhd sim/tb_fdc.vhd; do
   "$GHDL" -a "${OPTS[@]}" --workdir="$W" "$f"
done
"$GHDL" -e "${OPTS[@]}" --workdir="$W" tb_fdc
"$GHDL" -r "${OPTS[@]}" --workdir="$W" tb_fdc --assert-level=failure --ieee-asserts=disable -gg_dir="$W" 2>&1 | tee "$W/sim.log"
grep -q "FDC TEST PASSED" "$W/sim.log" || { echo "FDC test failed" >&2; exit 1; }
"$PYTHON" tools/make_fdc_test.py "$W" --check "$W/out.hex"
