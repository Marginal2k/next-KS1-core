#!/usr/bin/env bash
#
# Command-line ISE 14.7 build of a KS1 (Spartan-6 xc6slx16) alternative core.
#
#   tools/build.sh [MACHINE] [VARIANT]
#     MACHINE : name of syn/machines/<MACHINE>.files   (default: testpattern)
#     VARIANT : hdmi | vga                              (default: hdmi)
#
# Result: build/<MACHINE>-<VARIANT>/core.bit  (+ reports in the same folder)
#
# The ISE tools (xst, ngdbuild, map, par, trce, bitgen) must be on PATH:
#   Linux / WSL : source /opt/Xilinx/14.7/ISE_DS/settings64.sh
#   Windows     : run from Git Bash after C:\Xilinx\14.7\ISE_DS\settings64.bat,
#                 or export PATH="/c/Xilinx/14.7/ISE_DS/ISE/bin/nt64:$PATH"
#
# Flow and options follow the official zxnext-issue2.xise project
# (xc6slx16-2-ftg256, XST opt Area/High + register balancing, MAP global
# opt Speed, placement MAP_T (default 3: no timing errors here), IOB packing for inputs and outputs, PAR effort high).
#
set -euo pipefail

MACHINE="${1:-testpattern}"
VARIANT="${2:-hdmi}"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PART="xc6slx16-ftg256-2"

case "$VARIANT" in
   hdmi) VIDEO_INC='"10"' ;;
   vga)  VIDEO_INC='"01"' ;;
   *)    echo "unknown variant '$VARIANT' (hdmi|vga)" >&2; exit 2 ;;
esac

FILES="$ROOT/syn/machines/$MACHINE.files"
[ -f "$FILES" ] || { echo "no machine list $FILES" >&2; exit 2; }

for t in xst ngdbuild map par trce bitgen; do
   command -v "$t" >/dev/null 2>&1 || { echo "ISE tool '$t' not on PATH (see header of $0)" >&2; exit 3; }
done

PYTHON="${PYTHON:-$(python3 -c "" 2>/dev/null && echo python3 || echo python)}"
"$PYTHON" -I "$ROOT/tools/check_machine_ports.py"

OUT="$ROOT/build/$MACHINE-$VARIANT"
rm -rf "$OUT"
mkdir -p "$OUT/xst/tmp"
cd "$OUT"

# dpram2 (Next) opens its init_file_g default "init/none.bin.txt" relative to the XST run folder
cp -r "$ROOT/rtl/board/next/ram/init" init

# top level with the variant's g_video_inc default (the only per-variant HDL change)
sed -E "s/(g_video_inc[[:space:]]*:[[:space:]]*unsigned\(1 downto 0\)[[:space:]]*:=[[:space:]]*)\"[01]{2}\"/\1$VIDEO_INC/" \
   "$ROOT/rtl/board/ks1_top.vhd" > ks1_top.vhd
grep -q "g_video_inc .*:= $VIDEO_INC" ks1_top.vhd || { echo "could not set g_video_inc in ks1_top.vhd" >&2; exit 4; }

# XST project file: board + machine sources, paths relative to this folder
{
   grep -h -v '^[[:space:]]*#' "$ROOT/syn/board.files" "$FILES" | awk -v r="../.." 'NF { printf "%s work \"%s/%s\"\n", $1, r, $2 }'
   echo 'vhdl work "ks1_top.vhd"'
} > ks1.prj

cat > ks1.xst <<EOF
set -tmpdir "xst/tmp"
set -xsthdpdir "xst"
run
-ifn ks1.prj
-ofn ks1_top
-ofmt NGC
-p $PART
-top ks1_top
-opt_mode Area
-opt_level 2
-register_balancing Yes
-iob Auto
-keep_hierarchy No
-netlist_hierarchy As_Optimized
-vlgincdir {"../../rtl/board/next/pll/S6"}
-use_new_parser yes
EOF

UCF_VARIANT="$ROOT/syn/ks1_$VARIANT.ucf"

echo "== xst";      xst -intstyle xflow -ifn ks1.xst -ofn ks1_top.syr
echo "== ngdbuild"; ngdbuild -intstyle xflow -dd _ngo -sd ../../rtl/board/next/ipcore -nt timestamp \
                       -uc ../../syn/ks1_common.ucf -uc "../../syn/ks1_$VARIANT.ucf" -p $PART ks1_top.ngc ks1_top.ngd
echo "== map";      map -intstyle xflow -p $PART -w -logic_opt off -ol high -t "${MAP_T:-3}" -xt 0 -register_duplication off \
                       -r 4 -global_opt speed -mt 2 -ir off -pr b -lc off -power off -detail -o ks1_top_map.ncd ks1_top.ngd ks1_top.pcf
echo "== par";      par -intstyle xflow -w -ol high -mt 4 ks1_top_map.ncd ks1_top.ncd ks1_top.pcf
echo "== trce";     trce -intstyle xflow -v 3 -s 2 -n 3 -fastpaths -xml ks1_top.twx ks1_top.ncd -o ks1_top.twr ks1_top.pcf
echo "== bitgen";   bitgen -intstyle xflow -w ks1_top.ncd core.bit ks1_top.pcf

# timing summary and size check (a flash slot is 512 KB)
grep -E "^(Timing summary|Timing errors|Score|Constraints cover)" ks1_top.twr || true
size=$(wc -c < core.bit)
echo "core.bit: $size bytes"
[ "$size" -le 524288 ] || { echo "core.bit larger than a 512 KB flash slot" >&2; exit 5; }
echo "OK -> $OUT/core.bit"
