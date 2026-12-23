#!/usr/bin/env python3
"""Screen dump (.scr, 6912 bytes) of the manager -> text: 42 columns of the
6-pixel font tools/mgr/font6.inc (inverted characters shown as themselves,
unknown cells as '#'). Rows in the cursor colours (#69 / #68) are marked '>'.

  python tools/scr_text.py SCREEN.scr"""
import os
import re
import sys

scr = open(sys.argv[1], 'rb').read()
inc = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'mgr', 'font6.inc')
glyph = {}
code = 32
for line in open(inc):
    if line.startswith('font6_'):               # both fonts
        code = 32
    if line.strip().startswith('db'):
        b = tuple(int(x, 16) >> 2 for x in re.findall(r'#([0-9A-F]{2})', line))
        glyph.setdefault(b, chr(code))
        glyph.setdefault(tuple(x ^ 0x3F for x in b), chr(code))
        code += 1
glyph[tuple([0] * 8)] = ' '


def cell(row, col):
    x = col * 6
    out = []
    for k in range(8):
        a = (row & 0x18) << 8 | (row & 7) << 5 | k << 8
        w = scr[a | x >> 3] << 8 | (scr[a | (x >> 3) + 1] if (x >> 3) < 31 else 0)
        out.append(w >> (10 - (x & 7)) & 0x3F)
    return tuple(out)


for row in range(24):
    s = ''.join(glyph.get(cell(row, c), '#') for c in range(42))
    attr = scr[6144 + row * 32]
    print('%s%02d %s|' % ('>' if attr in (0x69, 0x68) and row > 1 else ' ', row, s))
