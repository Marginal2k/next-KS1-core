#!/usr/bin/env bash
#
# Simulate machine(pentagon) booting pentagon.rom with GHDL.
#
#   tools/sim_pentagon.sh [FRAMES] [ROM]
#     FRAMES : frames to run before the dump (default 60)
#     ROM    : 64K pentagon.rom (default: rom/pentagon.rom, e.g. the one shipped with Unreal-NG)
#   environment:
#     ESX=path/ESXMMC.BIN  DivMMC ROM (default: none, DivMMC never maps)
#     SD=path/card.img     SD card image (tools/make_sd_image.sh; default: no card)
#     SD_TRACE=1           log every SPI byte of the card
#     TRACE=A-B            memory access trace of frames A..B to trace.txt
#     SIMDIR=dir           work/output directory (default build/sim-pentagon)
#     GS=path/gs108.rom    32K General Sound ROM (default: none)
#     FDC=path/trk0.hex    Pi loads this track into the WD1793 buffer (tools/make_fdc_test.py)
#     SPEED=1|2            press F8 once (7 MHz) or twice (14 MHz) after reset
#     TRDOS=1              press F7 during reset (TR-DOS mode)
#     MGR=build/mgr.rom    manager ROM at page 7;  M1=N  press M1 at frame N, B (back) later, check the return
#     EXPBUS=1             the expansion bus with a test card (tools/sim_expbus.sh)
#     ESP_LOOP=1           the ESP UART Tx wired back to its Rx (tools/sim_esp.sh)
#
# Output in build/sim-pentagon/: frame.txt (pixel dump), frame.png,
# screen.scr (RAM bank 5 after FRAMES frames), sim.log.
#
set -euo pipefail

FRAMES="${1:-60}"
ROM="${2:-rom/pentagon.rom}"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GHDL="${GHDL:-$(command -v ghdl || echo "$LOCALAPPDATA/Programs/fpga-tools/ghdl/bin/ghdl.exe")}"
PYTHON="${PYTHON:-$(python3 -c "" 2>/dev/null && echo python3 || echo python)}"
W="${SIMDIR:-$ROOT/build/sim-pentagon}"
OPTS=(--std=08 -fsynopsys -frelaxed)

rm -rf "$W"; mkdir -p "$W"
cd "$ROOT"

for f in $(awk '!/^[[:space:]]*#/ && NF {print $2}' syn/machines/pentagon.files) sim/sd_card_spi.vhd sim/ds1307_i2c.vhd sim/tb_machine_pentagon.vhd; do
   "$GHDL" -a "${OPTS[@]}" --workdir="$W" "$f"
done
"$GHDL" -e "${OPTS[@]}" --workdir="$W" tb_machine_pentagon

log="$W/sim.log"
EXTRA=()
[ -n "${ESX:-}" ] && EXTRA+=(-gg_esx_file="$ESX")
[ -n "${GS:-}" ] && EXTRA+=(-gg_gs_file="$GS")
[ -n "${GSBITS:-}" ] && EXTRA+=(-gg_gs_bits="$GSBITS")
[ -n "${UART_TRACE:-}" ] && EXTRA+=(-gg_uart_trace=true)
[ -n "${SD:-}" ] && EXTRA+=(-gg_sd_image="$SD")
[ -n "${SD_TRACE:-}" ] && EXTRA+=(-gg_sd_trace=true)
[ -n "${FDC:-}" ] && EXTRA+=(-gg_fdc_trk="$FDC")
[ -n "${SPEED:-}" ] && EXTRA+=(-gg_speed="$SPEED")
[ -n "${TRDOS:-}" ] && EXTRA+=(-gg_trdos=true)
[ -n "${MGR:-}" ] && EXTRA+=(-gg_mgr_file="$MGR")
[ -n "${M1:-}" ] && EXTRA+=(-gg_m1_frame="$M1")
[ -n "${EXPBUS:-}" ] && EXTRA+=(-gg_expbus=true)
[ -n "${ESP_LOOP:-}" ] && EXTRA+=(-gg_esp_loop=true)
[ -n "${TRACE:-}" ] && EXTRA+=(-gg_trace_from="${TRACE%-*}" -gg_trace_to="${TRACE#*-}" -gg_trace_file="$W/trace.txt")
"$GHDL" -r "${OPTS[@]}" --workdir="$W" tb_machine_pentagon --assert-level=error --ieee-asserts=disable \
   -gg_frames="$FRAMES" -gg_rom_file="$ROM" "${EXTRA[@]}" -gg_dump_file="$W/frame.txt" -gg_scr_file="$W/screen.scr" 2>&1 | tee "$log"
grep -q "SIMULATION DONE" "$log" || { echo "simulation did not finish" >&2; exit 1; }

"$PYTHON" -I tools/check_sim_frame.py "$W/frame.txt" "$W/screen.scr" "$W/frame.png" --auto-border
