#!/usr/bin/env bash
#
# GHDL analysis (syntax + type check) of every VHDL file of a machine build:
# board shell + machine + ks1_top. No ISE needed.
#
#   tools/check_vhdl.sh [MACHINE]        (default: testpattern)
#
# Notes
#  * --std=08: the Next sources use VHDL-2008 expressions in port maps
#    (XST "VHDL-200X" accepts them).
#  * dpram2.vhd uses the VHDL-87 form "file f : text is in name;" which
#    VHDL-2008 rejects; a temporary copy with the 2008 form is analysed
#    instead (the source file is not changed).
#  * UNISIM primitives come from sim/unisim_stub (declarations only), so
#    this checks the board shell but cannot elaborate it. Verilog files
#    (PLLs, ps2_mouse, hdmidataencoder) are not checked here.
#
set -euo pipefail

MACHINE="${1:-testpattern}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GHDL="${GHDL:-$(command -v ghdl || echo "$LOCALAPPDATA/Programs/fpga-tools/ghdl/bin/ghdl.exe")}"
W="$ROOT/build/ghdl-check"
OPTS=(--std=08 -fsynopsys -frelaxed)

rm -rf "$W"; mkdir -p "$W/unisim" "$W/compat"
cd "$ROOT"

"$GHDL" -a "${OPTS[@]}" --work=unisim --workdir="$W/unisim" sim/unisim_stub/vcomponents.vhd

sed -E 's/file[[:space:]]+RamFile[[:space:]]*:[[:space:]]*text[[:space:]]+is[[:space:]]+in[[:space:]]+RamFileName;/file RamFile : text open read_mode is RamFileName;/' \
   rtl/board/next/ram/dpram2.vhd > "$W/compat/dpram2.vhd"

fail=0
for f in $(grep -h -v '^[[:space:]]*#' syn/board.files "syn/machines/$MACHINE.files" | awk '$1=="vhdl"{print $2}') rtl/board/ks1_top.vhd; do
   src="$f"; [ "$f" = rtl/board/next/ram/dpram2.vhd ] && src="$W/compat/dpram2.vhd"
   if out=$("$GHDL" -a "${OPTS[@]}" --workdir="$W" -P"$W/unisim" "$src" 2>&1); then
      echo "OK   $f"
   else
      echo "FAIL $f"; echo "$out" | head -8 | sed 's/^/     /'; fail=1
   fi
done
[ $fail = 0 ] && echo "all VHDL files analysed" || { echo "analysis errors" >&2; exit 1; }
