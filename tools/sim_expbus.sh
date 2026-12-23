#!/usr/bin/env bash
#
# Expansion bus test: sim/rom/expbus_test.asm as the ROM and the test card of
# sim/tb_machine_pentagon.vhd, at 3.5, 7 and 14 MHz. Output in build/sim-expbus/.
#
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PYTHON="${PYTHON:-$(python3 -c "" 2>/dev/null && echo python3 || echo python)}"
W="$ROOT/build/sim-expbus"
SJASM="${SJASM:-$(command -v sjasmplus || echo /c/sjasmplus/sjasmplus)}"
cd "$ROOT"
mkdir -p build
(cd build && "$SJASM" --nologo ../sim/rom/expbus_test.asm >/dev/null) || exit 1
"$PYTHON" -c "d=open('build/expbus_test.bin','rb').read(); open('build/expbus_test.rom','wb').write(d*4)"
SIMDIR="$W" EXPBUS=1 TRDOS=1 bash tools/sim_pentagon.sh "${1:-2}" build/expbus_test.rom >build/sim-expbus.log 2>&1
grep -q "SIMULATION DONE" "$W/sim.log" || { echo "simulation did not finish (see build/sim-expbus.log)"; exit 1; }
grep -o "EXPBUS: .*" "$W/sim.log"
"$PYTHON" - "$W/screen.scr" <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
names = ["bus off: #A7", "card port written and read", "card port with WAIT", "card ROM in", "card ROM out", "own port", "bus off again", "Beta 128 #1F"]
ok = d[0x20] == 0xA5
print("OK  program done" if ok else "BAD program not finished")
for i, mhz in enumerate(("3.5", "7", "14")):
    want = [0xFF, 0x31 + 0x40 * i, 0xC3, 0x79, 0x3C, 0x0F, 0xFF, 0x5E]
    for k, w in enumerate(want):
        got = d[i * 8 + k]
        ok &= got == w
        print(f"{'OK ' if got == w else 'BAD'} {mhz} MHz {names[k]}: #{got:02X}" + ("" if got == w else f" (want #{w:02X})"))
for k, (name, w) in enumerate([("card INTs", 3), ("card NMIs", 3), ("#1F outside the Beta ROM", 0), ("mode OFF", 0x20), ("#E3 in mode OFF", 0xFF)]):
    got = d[0x21 + k]
    ok &= got == w
    print(f"{'OK ' if got == w else 'BAD'} {name}: #{got:02X}" + ("" if got == w else f" (want #{w:02X})"))
print("EXPBUS TEST PASSED" if ok else "EXPBUS TEST FAILED")
sys.exit(0 if ok else 1)
PY
