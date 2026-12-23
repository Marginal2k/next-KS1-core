#!/usr/bin/env python3
"""
A small FAT32 card image for simulation (sim/tb_mgr.vhd): MBR with one type 0C
partition at sector 2048, 1 sector per cluster (so folders take many
clusters), clusters of a folder deliberately not contiguous, long names (LFN),
a deleted entry, a hidden file, a volume label, a macOS ._ file.

  python tools/make_fat32_image.py OUT.img [--showcase]

--showcase: the same tree with real-looking names (README screenshots).

Tree (names as the manager should show them):
  /GAMES/            40 images "Game NN long name.trd" + "readme.txt" + DEMOS/
  /GAMES/DEMOS/      "Demo one.scl", "B.UDI"
  /Mortal Kombat.fdi, /POP.udi, /zz.td0, /notes.txt, /._POP.udi (hidden by the
  manager), /HIDDEN.TRD (hidden attribute), a deleted A.TRD
"""
import struct, sys

SHOWCASE = '--showcase' in sys.argv
SHOW_GAMES = [
    'Black Raven.trd', 'Elite Legend 128K.trd', 'Exolon.trd', 'Head Over Heels.scl',
    'Locomotion.fdi', 'Lords of Chaos.scl', 'Mortal Kombat.fdi', 'Myth.trd',
    'NetWalk.fdi', 'Prince of Persia.udi', 'R-Type.trd', 'Saboteur 2.trd',
    'Spellbound Dizzy.trd', 'Target Renegade.scl', 'X-Reversi.fdi', 'Zynaps.trd']

SEC = 512
PART = 2048
TOTAL = 8 * 1024 * 1024 // SEC
PSECS = TOTAL - PART
RESERVED = 32
NFATS = 2
FATSZ = 120
DATA = PART + RESERVED + NFATS * FATSZ
NCL = (TOTAL - DATA)

img = bytearray(TOTAL * SEC)
fat = [0x0FFFFFF8, 0x0FFFFFFF] + [0] * (NCL + 2)
next_free = [3]                                  # cluster 2 = root


def alloc(n, gap=0):
    out = []
    for _ in range(n):
        c = next_free[0]
        next_free[0] += 1 + gap
        out.append(c)
    for a, b in zip(out, out[1:]):
        fat[a] = b
    fat[out[-1]] = 0x0FFFFFFF
    return out


def lba(c):
    return DATA + c - 2


def lfn_sum(sfn):
    s = 0
    for ch in sfn:
        s = (((s & 1) << 7) + (s >> 1) + ch) & 0xFF
    return s


class Dir(object):
    def __init__(self, cluster=None, parent=0):
        self.entries = []
        self.cluster = cluster
        self.parent = parent
        self.n = 0

    def sfn_for(self, name):
        if name in ('.', '..'):
            return name.ljust(11).encode('ascii'), False
        base, _, ext = name.rpartition('.') if '.' in name else (name, '', '')
        ok = name.upper() == name and ' ' not in name and len(base) <= 8 and len(ext) <= 3
        if ok:
            return (base.ljust(8) + ext.ljust(3)).encode('ascii'), False
        self.n += 1
        tail = '~%d' % self.n
        b = ''.join(ch for ch in base.upper() if ch.isalnum())[:8 - len(tail)] + tail
        return (b.ljust(8) + ext.upper()[:3].ljust(3)).encode('ascii'), True

    def add(self, name, attr=0x20, cluster=0, size=0, deleted=False):
        sfn, need_lfn = self.sfn_for(name)
        if need_lfn:
            u = name.encode('utf-16-le') + b'\0\0'
            chars = [u[i:i + 2] for i in range(0, len(u), 2)]
            while len(chars) % 13:
                chars.append(b'\xff\xff')
            parts = [chars[i:i + 13] for i in range(0, len(chars), 13)]
            ck = lfn_sum(sfn)
            for k in range(len(parts), 0, -1):
                p = b''.join(parts[k - 1])
                e = bytes([k | (0x40 if k == len(parts) else 0)]) + p[0:10] + bytes([0x0F, 0, ck]) + \
                    p[10:22] + b'\0\0' + p[22:26]
                self.entries.append(e)
        e = bytearray(sfn + bytes([attr]) + b'\0' * 8 + struct.pack('<H', cluster >> 16) +
                      b'\0' * 4 + struct.pack('<HI', cluster & 0xFFFF, size))
        if deleted:
            e[0] = 0xE5
        self.entries.append(bytes(e))

    def write(self, clusters):
        raw = b''.join(self.entries)
        raw = raw.ljust(len(clusters) * SEC, b'\0')
        for i, c in enumerate(clusters):
            img[lba(c) * SEC:(lba(c) + 1) * SEC] = raw[i * SEC:(i + 1) * SEC]


def file_cluster():
    return alloc(1)[0]


# /GAMES/DEMOS
demos_cl = alloc(1)
demos = Dir()
demos.add('.', 0x10, demos_cl[0])
demos.add('..', 0x10, 0)                         # parent is GAMES, written below (FAT: real cluster)
demos.add('Demo one.scl', cluster=file_cluster(), size=1)
demos.add('B.UDI', cluster=file_cluster(), size=1)

# /GAMES: 40 long names + others, ~ 3 entries each -> about 8 sectors, spread out
games = Dir()
games_cl = alloc(9, gap=2)                       # every third cluster: fragmented chain
games.add('.', 0x10, games_cl[0])
games.add('..', 0x10, 0)
if SHOWCASE:
    for n in reversed(SHOW_GAMES):
        games.add(n, cluster=file_cluster(), size=1)
else:
    for i in range(40, 0, -1):                   # reverse order: the manager sorts
        games.add('Game %02d long name.trd' % i, cluster=file_cluster(), size=1)
games.add('readme.txt', cluster=file_cluster(), size=1)
games.add('DEMOS', 0x10, demos_cl[0])

root = Dir()
root_cl = [2] + alloc(1)
fat[2] = root_cl[1]
root.add('KS1SIM     '.rstrip(), 0x08)          # volume label
root.add('GAMES', 0x10, games_cl[0])
root.add('A.TRD', cluster=0, deleted=True)
if SHOWCASE:
    root.add('Insult.scl', cluster=file_cluster(), size=1)
    root.add('Shock Megademo.trd', cluster=file_cluster(), size=1)
else:
    root.add('zz.td0', cluster=file_cluster(), size=1)
root.add('Mortal Kombat.fdi', cluster=file_cluster(), size=1)
root.add('._POP.udi', cluster=file_cluster(), size=1)
root.add('POP.udi', cluster=file_cluster(), size=1)
root.add('notes.txt', cluster=file_cluster(), size=1)
# /MACHINES/PENTAGON/KS1.CFG (ks1.cfg of the manager, one sector)
mach_cl = alloc(1)
pent_cl = alloc(1)
cfg_cl = file_cluster()
root.add('MACHINES', 0x10, mach_cl[0])
root.add('HIDDEN.TRD', 0x22, file_cluster(), 1)

demos.entries[1] = demos.entries[1][:20] + struct.pack('<H', games_cl[0] >> 16) + \
    demos.entries[1][22:26] + struct.pack('<H', games_cl[0] & 0xFFFF) + demos.entries[1][28:]
mach = Dir()
mach.add('.', 0x10, mach_cl[0])
mach.add('..', 0x10, 0)
mach.add('PENTAGON', 0x10, pent_cl[0])
mach.write(mach_cl)
pent = Dir()
pent.add('.', 0x10, pent_cl[0])
pent.add('..', 0x10, mach_cl[0])
pent.add('CORE.CFG', cluster=file_cluster(), size=1)
pent.add('KS1.CFG', cluster=cfg_cl, size=512)
pent.write(pent_cl)
print('KS1.CFG at sector', lba(cfg_cl))
demos.write(demos_cl)
games.write(games_cl)
root.write(root_cl)

# MBR
img[446:462] = struct.pack('<B3sB3sII', 0, b'\xfe\xff\xff', 0x0C, b'\xfe\xff\xff', PART, PSECS)
img[510:512] = b'\x55\xaa'
# boot sector
b = bytearray(SEC)
b[0:3] = b'\xeb\x58\x90'
b[3:11] = b'MKFAT32 '
struct.pack_into('<HBHBHHBHHHII', b, 11, SEC, 1, RESERVED, NFATS, 0, 0, 0xF8, 0, 63, 255, PART, PSECS)
struct.pack_into('<IHHIHH', b, 36, FATSZ, 0, 0, 2, 1, 6)
b[0x52:0x5A] = b'FAT32   '
b[510:512] = b'\x55\xaa'
img[PART * SEC:(PART + 1) * SEC] = b
# FATs
fatb = b''.join(struct.pack('<I', v) for v in fat[:FATSZ * SEC // 4])
for k in range(NFATS):
    o = (PART + RESERVED + k * FATSZ) * SEC
    img[o:o + len(fatb)] = fatb

open(sys.argv[1], 'wb').write(img)
print('%s: %d sectors, data at %d, GAMES clusters %s' % (sys.argv[1], TOTAL, DATA, games_cl))
