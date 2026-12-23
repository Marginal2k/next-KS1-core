#!/usr/bin/env bash
#
# ESP (WiFi) UART loop test: sim/rom/esp_test.asm as the ROM, the ESP Tx wired
# back to Rx. Checks the ZX-Uno UART (#FC3B #C6/#C7) and the AY-UART line
# (AY port A: bit 3 Tx, bit 7 Rx). TR-DOS mode: no DivMMC ROM at #0000.
#
#   tools/sim_esp.sh            (output in build/sim-esp/)
#
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PYTHON="${PYTHON:-$(python3 -c "" 2>/dev/null && echo python3 || echo python)}"
W="$ROOT/build/sim-esp"
SJASM="${SJASM:-$(command -v sjasmplus || echo /c/sjasmplus/sjasmplus)}"
cd "$ROOT"
mkdir -p build
(cd build && "$SJASM" --nologo ../sim/rom/esp_test.asm >/dev/null) || exit 1
"$PYTHON" -c "import sys; d=open('build/esp_test.bin','rb').read(); open('build/esp_test.rom','wb').write(d*4)"
SIMDIR="$W" ESP_LOOP=1 TRDOS=1 bash tools/sim_pentagon.sh 8 build/esp_test.rom >/dev/null 2>&1
grep -q "SIMULATION DONE" "$W/sim.log" || { echo "simulation did not finish (see $W/sim.log)"; exit 1; }
"$PYTHON" - "$W/screen.scr" <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
checks = [("ZX-Uno UART loop", d[0:4], b"KS1!"),
          ("#C7 before", d[4], 0x00),
          ("AY Tx 0 -> Rx", d[5] & 0x80, 0x00),
          ("AY Tx 1 -> Rx", d[6] & 0x80, 0x80),
          ("AY port input: Tx idle", d[7] & 0x80, 0x80),
          ("#C7 after: the AY Tx pulse heard by the UART (one line)", d[8], 0x80),
          ("program done", d[9], 0xA5)]
ok = True
for name, got, want in checks:
    good = got == want
    ok &= good
    print(("OK  " if good else "BAD ") + name + ": " + repr(got) + (" (want " + repr(want) + ")" if not good else ""))
print("ESP TEST PASSED" if ok else "ESP TEST FAILED")
sys.exit(0 if ok else 1)
PY
