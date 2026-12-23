#!/usr/bin/env bash
#
# The image manager (build/mgr.rom) on a T80 with an SD card model:
# sim/tb_mgr.vhd, FAT32 image from tools/make_fat32_image.py. Screens at the
# dump times and before each key (kN) as text and PNG in build/sim-mgr/. TB_ARGS="-gg_script=1 -gg_end_ms=900
# -gg_p0=<addr>..." for a short run with fetch addresses timed (build/mgr.sym).
# SHOWCASE=1 TB_ARGS="-gg_script=4 -gg_end_ms=2700": the README screenshots.
#
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GHDL="${GHDL:-$(command -v ghdl || echo "$LOCALAPPDATA/Programs/fpga-tools/ghdl/bin/ghdl.exe")}"
PYTHON="${PYTHON:-$(python3 -c "" 2>/dev/null && echo python3 || echo python)}"
SJASM="${SJASM:-$(command -v sjasmplus || echo /c/sjasmplus/sjasmplus)}"
W="${SIMDIR:-build/sim-mgr}"
OPTS=(--std=08 -fsynopsys -frelaxed)
cd "$ROOT"
rm -rf "$W"; mkdir -p "$W"
"$SJASM" --nologo tools/mgr/mgr.asm >/dev/null
"$SJASM" --nologo tools/mgr/font6bin.asm >/dev/null
"$PYTHON" tools/make_fat32_image.py "$W/card.img" ${SHOWCASE:+--showcase}
for f in rtl/machine/t80/T80_Pack.vhd rtl/machine/t80/T80_ALU.vhd rtl/machine/t80/T80_MCode.vhd \
         rtl/machine/t80/T80_Reg.vhd rtl/machine/t80/T80.vhd rtl/machine/t80/T80pa.vhd \
         rtl/board/next/serial/spi_master.vhd sim/sd_card_spi.vhd sim/tb_mgr.vhd; do
   "$GHDL" -a "${OPTS[@]}" --workdir="$W" "$f"
done
"$GHDL" -e "${OPTS[@]}" --workdir="$W" tb_mgr
"$GHDL" -r "${OPTS[@]}" --workdir="$W" tb_mgr --assert-level=failure --ieee-asserts=disable -gg_dir="$W" \
   -gg_sd_image="$W/card.img" ${TB_ARGS:-} 2>&1 | tee "$W/sim.log" | grep -v "key down\|UART: "
echo "to the Pi: $(sed -n 's/.*UART: \(.\)$/\1/p' "$W/sim.log" | tr -d '\n\r')"
for s in "$W"/*.scr; do "$PYTHON" tools/scr_text.py "$s" > "${s%.scr}.txt"; "$PYTHON" tools/scr_png.py "$s" "${s%.scr}.png"; done
grep -q "SIMULATION DONE" "$W/sim.log"
