"""
ZX Spectrum screen dump (.scr, 6912 bytes) to PNG, scaled, with a border.
  python tools/scr_png.py IN.scr OUT.png [scale=3] [border=0 (black)]
"""
import sys
from PIL import Image

def pal(i, bright):
    v = 0xFF if bright else 0xD7
    return ((v if i & 2 else 0), (v if i & 4 else 0), (v if i & 1 else 0))

d = open(sys.argv[1], 'rb').read()
scale = int(sys.argv[3]) if len(sys.argv) > 3 else 3
bcol = pal(int(sys.argv[4]) if len(sys.argv) > 4 else 0, False)
B = 16
img = Image.new('RGB', (256 + 2 * B, 192 + 2 * B), bcol)
px = img.load()
for y in range(192):
    row = ((y & 0xC0) << 5) | ((y & 7) << 8) | ((y & 0x38) << 2)
    for cx in range(32):
        bits = d[row + cx]
        a = d[6144 + (y >> 3) * 32 + cx]
        ink, paper = pal(a & 7, a & 64), pal((a >> 3) & 7, a & 64)
        for b in range(8):
            px[B + cx * 8 + b, B + y] = ink if bits & (0x80 >> b) else paper
img.resize((img.width * scale, img.height * scale), Image.NEAREST).save(sys.argv[2])
