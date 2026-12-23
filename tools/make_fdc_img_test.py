#!/usr/bin/env python3
"""
Data for sim/tb_fdc_img.vhd: tracks of real (copy protected) disk images, as
tools/pi/trdosd.py builds them, and a script of WD1793 commands with the
results expected from the image files themselves.

  python tools/make_fdc_img_test.py OUTDIR IMAGES_DIR

Script lines (decimal):
  1 n cyl            the Pi loads trk<n>.hex as cylinder cyl (drive A)
  2 v                OUT #FF,v
  3 reg v            WD register reg (1 track, 2 sector, 3 data) := v
  4 cmd st cnt off   type II/III command: status st, cnt bytes, = exp.hex[off..]
  5 cmd              type I command, wait INTRQ
  0                  end
"""
import os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, 'pi'))
import trdosd as t
import check_images as ci

out, imgdir = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
script, exp = [], bytearray()
ntrk = [0]
head = [0]
names = []


def load(img, cyl, side1_extra=0):
    s0, s1 = img.track(cyl)
    s1 = list(s1) + [0x4E] * side1_extra
    n = ntrk[0]
    ntrk[0] += 1
    with open(os.path.join(out, 'trk%d.hex' % n), 'w') as f:
        f.write('%04X\n%04X\n' % (len(s0), len(s1)))
        for w in s0 + s1:
            f.write('%03X\n' % w)
    script.append('3 1 %d' % head[0])            # TR = where the head really is (reads change TR)
    head[0] = cyl
    script.append('3 3 %d' % cyl)
    script.append('5 %d' % 0x18)                  # seek (TR follows), no verify
    script.append('1 %d %d' % (n, cyl))
    return s0, s1


def read(words, tr, r, what):
    """read sector r with TR = tr: what the WD finds on this track"""
    secs = [s for s in ci.decode(words) if s[0] == tr and s[2] == r]
    script.append('3 1 %d' % tr)
    script.append('3 2 %d' % r)
    if not secs or all(s[5] is None for s in secs):
        script.append('4 %d %d 0 -1' % (0x80, 0x10))        # record not found
        names.append('%s: sector %d -> not found' % (what, r))
        return
    s = [x for x in secs if x[5] is not None][0]
    st = (0x08 if not s[6] else 0) | (0x20 if s[7] else 0)
    script.append('4 %d %d %d %d' % (0x80, st, len(s[5]), len(exp)))
    exp.extend(s[5])
    names.append('%s: sector %d, %d bytes, status %02X' % (what, r, len(s[5]), st))


def raddr(words, what):
    script.append('4 %d 0 6 -1' % 0xC0)
    names.append('%s: read address' % what)


# Voron (FDI): cylinder 59 side 1 has a 1024 byte sector with ID track 55 and a bad data CRC
v = t.open_image('V1.FDI', open(os.path.join(imgdir, 'V1.FDI'), 'rb').read())
s0, s1 = load(v, 59)
script.append('2 %d' % 0x2C)                      # side 1
for tr, r in ((55, 192), (59, 193), (59, 196), (59, 192)):
    read(s1, tr, r, 'V1.FDI cyl 59 side 1, TR %d' % tr)
raddr(s1, 'V1.FDI cyl 59 side 1')

# the same disk from the UDI (raw tracks)
u = t.open_image('V1.UDI', open(os.path.join(imgdir, 'V1.UDI'), 'rb').read())
s0, s1 = load(u, 59)
for tr, r in ((55, 192), (59, 194)):
    read(s1, tr, r, 'V1.UDI cyl 59 side 1, TR %d' % tr)

# Teledisk test disk: sizes 128..1024, deleted, bad CRC, ID without data, duplicates, odd numbers
p = t.open_image('prot.td0', open(os.path.join(imgdir, 'prot.td0'), 'rb').read())
s0, s1 = load(p, 0, side1_extra=300)              # side 1 longer than side 0 (6550 bytes)
script.append('2 %d' % 0x2C)
for r in (3, 5, 9, 1):
    read(s1, 0, r, 'prot.td0 cyl 0 side 1 (6550 bytes)')
s0, s1 = load(p, 1)
script.append('2 %d' % 0x3C)
for r in (4, 7, 10):
    read(s0, 1, r, 'prot.td0 cyl 1 side 0')
s0, s1 = load(p, 2)
read(s0, 2, 5, 'prot.td0 cyl 2 side 0')           # 5 x 1024 + a data field without ID
script.append('2 %d' % 0x2C)
for tr, r in ((2, 1), (2, 2), (40, 7), (2, 4)):    # 128, 256, 512 (ID track 40), 1024
    read(s1, tr, r, 'prot.td0 cyl 2 side 1, TR %d' % tr)

# games (when present in IMAGES_DIR/user): Mortal Kombat (FDI) and Prince of Persia (UDI from a flux capture)
mk = os.path.join(imgdir, 'user', 'MortalKombat.fdi', 'MK.FDI')
if os.path.exists(mk):
    m = t.open_image('MK.FDI', open(mk, 'rb').read())
    s0, s1 = load(m, 0)                           # 256 byte sectors and one of 512
    script.append('2 %d' % 0x3C)
    for r in (9, 12):
        read(s0, 0, r, 'MK.FDI cyl 0 side 0')
    s0, s1 = load(m, 10)                          # 9 x 512, numbers 231..239
    script.append('2 %d' % 0x2C)
    read(s1, 10, 235, 'MK.FDI cyl 10 side 1')
pop = os.path.join(imgdir, 'user', 'POP_O', 'POP.udi')
if os.path.exists(pop):
    p = t.open_image('POP.udi', open(pop, 'rb').read())
    s0, s1 = load(p, 0)                           # 201 IDs, most without data
    script.append('2 %d' % 0x3C)
    read(s0, 0, 9, 'POP.udi cyl 0 side 0, TR 0')
    read(s0, 1, 76, 'POP.udi cyl 0 side 0, TR 1')
    s0, s1 = load(p, 5)                           # 16 x 256 + a 1024 sector (ID track 3) over them
    script.append('2 %d' % 0x2C)
    for tr, r in ((3, 3), (5, 16)):
        read(s1, tr, r, 'POP.udi cyl 5 side 1, TR %d' % tr)
script.append('0')

with open(os.path.join(out, 'script.txt'), 'w') as f:
    f.write('\n'.join(script) + '\n')
with open(os.path.join(out, 'exp.hex'), 'w') as f:
    for b in exp:
        f.write('%02X\n' % b)
with open(os.path.join(out, 'names.txt'), 'w') as f:
    f.write('\n'.join(names) + '\n')
print('%d tracks, %d checks, %d expected bytes' % (ntrk[0], len(names), len(exp)))
