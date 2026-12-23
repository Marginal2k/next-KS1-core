#!/usr/bin/env python3
"""Generate the stage-0 test screen (6912-byte ZX .scr).

Designed so that screen-fetch mistakes are obvious on a real display:
  * 1-pixel frame round the 256x192 paper and a centre cross: wrong X/Y
    offsets or a missing first/last cell show up immediately
  * 45-degree stripes: any error in the third / char-row / pixel-line
    interleave of the bitmap address breaks the diagonals
  * attributes: 8 paper colours across, ink = complement, bright on
    alternate bands of 6 char rows, flashing cells in the bottom 3 rows

usage: python -I tools/make_test_scr.py [out.scr]
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "sdcard/machines/ks1test/screen.scr"


def pixel(x: int, y: int) -> int:
    if x in (0, 255) or y in (0, 191):
        return 1                      # frame
    if x in (127, 128) or y in (95, 96):
        return 1                      # centre cross
    return 1 if ((x + y) // 4) % 2 == 0 else 0   # diagonal stripes


def main() -> None:
    scr = bytearray(6912)
    for y in range(192):
        for cx in range(32):
            b = 0
            for bit in range(8):
                b = (b << 1) | pixel(cx * 8 + bit, y)
            addr = ((y & 0xC0) << 5) | ((y & 0x07) << 8) | ((y & 0x38) << 2) | cx
            scr[addr] = b
    for row in range(24):
        for cx in range(32):
            paper = (cx // 4) & 7
            ink = paper ^ 7
            bright = (row // 6) & 1
            flash = 1 if row >= 21 and cx % 2 == 0 else 0
            scr[6144 + row * 32 + cx] = (flash << 7) | (bright << 6) | (paper << 3) | ink
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_bytes(scr)
    print(f"wrote {OUT} ({len(scr)} bytes)")


if __name__ == "__main__":
    main()
