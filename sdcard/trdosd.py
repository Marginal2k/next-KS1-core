#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
trdosd: TR-DOS disk drives for the next-KS1-core Pentagon core, run on the
Next's Raspberry Pi (NextPi, Python 2.7; also Python 3, no extra modules).

The core's WD1793 works on raw tracks held in a track buffer in the FPGA. This
daemon reads the disk images (TRD) from the Next SD card itself (SPI0 CE0, the
core shares the card), builds the tracks and puts them in the buffer over SPI0
CE1 when TR-DOS moves the head, and writes the sectors TR-DOS changed back into
the image file on the card.

  python /NextPi/trdosd.py /GAMES/DISK1.TRD [B.FDI [C.UDI [D.SCL]]]   start
  python /NextPi/trdosd.py - - /GAMES/C.TRD                             "-" = empty drive
  python /NextPi/trdosd.py -r ...                                       read only
  python /NextPi/trdosd.py --stop                                       stop it
  python /NextPi/trdosd.py --ls /GAMES                                  list a folder

Images: TRD, SCL, FDI, UDI, TD0 (Teledisk, also with advanced compression).
FDI, UDI and TD0 keep their non-standard tracks (sector sizes, deleted data,
CRC errors, long tracks): what copy protections check. Only TRD is written
back (only the existing bytes of the file: it never changes size, FAT is never
written); changes to the other formats are kept in memory until the next start.

It starts in the background and logs to /ram/trdosd.log. Paths are on the Next
SD card (FAT32, long names allowed, any case).
"""
from __future__ import print_function
import os, struct, sys, time

TRACK_LEN = 6250
MARK = 0x100
TRDOS_ORDER = [1, 9, 2, 10, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15, 8, 16]   # TR-DOS FORMAT interleave
LOG = '/ram/trdosd.log'
PIDFILE = '/ram/trdosd.pid'
SD_DEV = '/dev/spidev0.0'
FDC_DEV = '/dev/spidev0.1'
SD_HZ = 8000000
FDC_HZ = 4000000
SAVE_IDLE = 0.5                        # s without WD activity before a written track is saved
FF = b'\xff'


# ---------------------------------------------------------------- tracks

def _crc16_table():
    tab = []
    for i in range(256):
        c = i << 8
        for _ in range(8):
            c = ((c << 1) ^ 0x1021) if c & 0x8000 else (c << 1)
        tab.append(c & 0xFFFF)
    return tab


CRC16_TAB = _crc16_table()


def crc16(data, crc=0xFFFF):
    """CRC-CCITT as the WD1793 (table driven: track building is mostly CRCs)"""
    tab = CRC16_TAB
    for b in data:
        crc = (crc << 8 & 0xFF00) ^ tab[(crc >> 8) ^ (b & 0xFF)]
    return crc


def build_track(sectors, gap1=60, gap2=22, gap3=50, length=TRACK_LEN):
    """sectors: list of dicts c, h, r, n, data, and optionally deleted,
    bad_id, bad_data, no_data. Returns `length` words (byte | MARK)."""
    t = [0x4E] * gap1
    for s in sectors:
        idf = [0xFE, s['c'] & 0xFF, s['h'] & 0xFF, s['r'] & 0xFF, s['n'] & 0xFF]
        crc = crc16([0xA1] * 3 + idf)
        if s.get('bad_id'):
            crc ^= 0x5555
        t += [0x00] * 12 + [0xA1 | MARK] * 3 + idf + [crc >> 8, crc & 0xFF]
        t += [0x4E] * gap2
        if s.get('no_data'):
            continue
        dam = 0xF8 if s.get('deleted') else 0xFB
        size = 128 << (s['n'] & 3)
        data = list(bytearray(s['data'])[:size])
        data += [0] * (size - len(data))
        crc = crc16([0xA1] * 3 + [dam] + data)
        if s.get('bad_data'):
            crc ^= 0x5555
        t += [0x00] * 12 + [0xA1 | MARK] * 3 + [dam] + data + [crc >> 8, crc & 0xFF]
        t += [0x4E] * gap3
    if len(t) > length:
        raise ValueError('track too long: %d bytes' % len(t))
    return t + [0x4E] * (length - len(t))


def blank_track():
    return [0x4E] * TRACK_LEN


def trd_track(img, cyl, side, order=TRDOS_ORDER):
    """track of a TRD image (16 x 256 byte sectors, sides interleaved per
    cylinder); past the end of the image: a blank (unformatted) track"""
    base = (cyl * 2 + side) * 4096
    if base >= len(img):
        return blank_track()
    secs = []
    for r in order:
        off = base + (r - 1) * 256
        secs.append({'c': cyl, 'h': 0, 'r': r, 'n': 1, 'data': img[off:off + 256]})
    return build_track(secs)


def track_to_trd(words, cyl):
    """sectors read back from a track as the WD1793 would: {r: 256 bytes} for
    sectors 1..16 with ID track = cyl, size 256 and good CRCs"""
    out = {}
    i, n = 0, len(words)
    A1 = 0xA1 | MARK
    while i < n - 10:
        if words[i] == A1 and words[i + 1] == A1 and words[i + 2] == A1 and words[i + 3] == 0xFE:
            idf = [w & 0xFF for w in words[i + 3:i + 10]]
            i += 10
            if crc16([0xA1] * 3 + idf[:5]) != (idf[5] << 8 | idf[6]):
                continue
            c, r, sz = idf[1], idf[3], 128 << (idf[4] & 3)
            for j in range(i, min(i + 43, n - 4)):
                if words[j] == A1 and words[j + 1] == A1 and words[j + 2] == A1 and words[j + 3] in (0xFB, 0xF8):
                    blk = [w & 0xFF for w in words[j + 3:j + 6 + sz]]
                    if len(blk) == sz + 3 and crc16([0xA1] * 3 + blk[:sz + 1]) == (blk[-2] << 8 | blk[-1]):
                        if c == cyl and sz == 256 and 1 <= r <= 16:
                            out[r] = bytes(bytearray(blk[1:sz + 1]))
                    i = j + 4
                    break
        else:
            i += 1
    return out


# ---------------------------------------------------------------- spi

class Spi(object):
    WR_MODE = 0x40016B01
    MESSAGE_1 = 0x40206B00

    def __init__(self, dev, hz):
        import fcntl
        self.fcntl = fcntl
        self.fd = os.open(dev, os.O_RDWR)
        self.hz = hz
        self.fcntl.ioctl(self.fd, self.WR_MODE, struct.pack('B', 0))

    def xfer(self, tx, keep=False):
        """full duplex; keep=True leaves CS asserted after it"""
        import ctypes
        tx = bytes(bytearray(tx))
        n = len(tx)
        txb = ctypes.create_string_buffer(tx, n)
        rxb = ctypes.create_string_buffer(n)
        tr = struct.pack('QQIIHBBBBBB', ctypes.addressof(txb), ctypes.addressof(rxb),
                         n, self.hz, 0, 8, 1 if keep else 0, 0, 0, 0, 0)
        self.fcntl.ioctl(self.fd, self.MESSAGE_1, tr)
        return bytearray(rxb.raw)


# ---------------------------------------------------------------- sd card

class SdError(Exception):
    pass


class Sd(object):
    """the Next SD card, shared with the core: the core gives it to the Pi only
    while the Next itself has it deselected, so every command is retried"""

    def __init__(self, spi):
        self.spi = spi
        self.block_addr = True
        self.ready = False

    def _cmd(self, idx, arg, crc=0x01, extra=0, keep=False):
        """R1 is polled byte by byte: no data byte after it is clocked out"""
        frame = bytearray([0xFF, 0x40 | idx]) + bytearray(struct.pack('>I', arg)) + bytearray([crc | 1, 0xFF])
        r1 = self.spi.xfer(frame, keep=True)[7]
        for _ in range(10):
            if r1 & 0x80 == 0:
                break
            r1 = self.spi.xfer(FF, keep=True)[0]
        data = bytearray()
        if extra and r1 & 0x80 == 0:
            data = self.spi.xfer(FF * extra, keep=True)
        if not keep:
            self.spi.xfer(FF)
        return r1, data

    def init(self):
        hz = self.spi.hz
        self.spi.hz = 400000
        try:
            for _ in range(10):
                r1, _d = self._cmd(0, 0, 0x95)
                if r1 == 0x01:
                    break
            else:
                raise SdError('no answer to CMD0')
            r1, d = self._cmd(8, 0x1AA, 0x87, extra=4)
            v2 = r1 == 0x01 and len(d) == 4 and d[3] == 0xAA
            t0 = time.time()
            while True:
                self._cmd(55, 0)
                r1, _d = self._cmd(41, 0x40000000 if v2 else 0)
                if r1 == 0:
                    break
                if time.time() - t0 > 2:
                    raise SdError('card stays idle')
            self.block_addr = False
            if v2:
                r1, ocr = self._cmd(58, 0, extra=4)
                self.block_addr = len(ocr) == 4 and bool(ocr[0] & 0x40)
            if not self.block_addr:
                self._cmd(16, 512)
            self.ready = True
        finally:
            self.spi.hz = hz

    def _retry(self, fn, *a):
        err = None
        for k in range(50):
            try:
                if not self.ready:
                    self.init()
                return fn(*a)
            except SdError as e:
                err = e
                if 'r1=01' in str(e):                    # the Next reset the card: init again
                    self.ready = False
                time.sleep(0.02 if k < 10 else 0.2)
        raise SdError('SD card: %s' % err)

    def read(self, lba, count=1):
        return self._retry(self._read, lba, count)

    def write(self, lba, data):
        return self._retry(self._write, lba, data)

    def _read(self, lba, count):
        r1, _d = self._cmd(18 if count > 1 else 17, lba if self.block_addr else lba * 512, keep=True)
        if r1 != 0:
            self.spi.xfer(FF)
            raise SdError('read r1=%02X' % r1)
        out = bytearray()
        for _ in range(count):
            tok = 0xFF
            for _t in range(5000):
                tok = self.spi.xfer(FF, keep=True)[0]
                if tok != 0xFF:
                    break
            if tok != 0xFE:
                self.spi.xfer(FF)
                raise SdError('read token %02X' % tok)
            out += self.spi.xfer(FF * 514, keep=True)[:512]
        if count > 1:
            self.spi.xfer(bytearray([0x4C, 0, 0, 0, 0, 0x01]) + FF * 8, keep=True)
            for _ in range(10000):
                if self.spi.xfer(FF, keep=True)[0] == 0xFF:
                    break
        self.spi.xfer(FF)
        return bytes(out)

    def _write(self, lba, data):
        r1, _d = self._cmd(24, lba if self.block_addr else lba * 512, keep=True)
        if r1 != 0:
            self.spi.xfer(FF)
            raise SdError('write r1=%02X' % r1)
        rx = self.spi.xfer(bytearray([0xFF, 0xFE]) + bytearray(data) + FF * 3, keep=True)
        if rx[-1] & 0x1F != 0x05:
            self.spi.xfer(FF)
            raise SdError('write rejected %02X' % rx[-1])
        for _ in range(100000):
            if self.spi.xfer(FF, keep=True)[0] == 0xFF:
                break
        self.spi.xfer(FF)


# ---------------------------------------------------------------- FAT32

def unichr_(c):
    try:
        return unichr(c)
    except NameError:
        return chr(c)


class Fat32(object):
    def __init__(self, sd):
        self.sd = sd
        s0 = bytearray(sd.read(0))
        part = 0
        if s0[510:512] == b'\x55\xaa' and s0[0x1C2] in (0x0B, 0x0C):
            part = struct.unpack_from('<I', bytes(s0), 0x1C6)[0]
        b = bytearray(sd.read(part))
        if bytes(b[0x52:0x57]) != b'FAT32':
            raise SdError('no FAT32 file system on the card')
        self.spc = b[0x0D]
        reserved = struct.unpack_from('<H', bytes(b), 0x0E)[0]
        fatsz = struct.unpack_from('<I', bytes(b), 0x24)[0]
        self.root = struct.unpack_from('<I', bytes(b), 0x2C)[0]
        self.fat = part + reserved
        self.data = self.fat + b[0x10] * fatsz
        self.cache = {}

    def next_cluster(self, c):
        lba = self.fat + c * 4 // 512
        if lba not in self.cache:
            self.cache[lba] = bytes(self.sd.read(lba))
        return struct.unpack_from('<I', self.cache[lba], c * 4 % 512)[0] & 0x0FFFFFFF

    def lbas(self, c):
        out = []
        while 2 <= c < 0x0FFFFFF8 and len(out) < 4000000:
            base = self.data + (c - 2) * self.spc
            out += list(range(base, base + self.spc))
            c = self.next_cluster(c)
        return out

    def listdir(self, c):
        """[(name, is_dir, cluster, size, short 8.3 name)]"""
        out, lfn = [], {}
        for lba in self.lbas(c):
            blk = bytearray(self.sd.read(lba))
            for o in range(0, 512, 32):
                e = blk[o:o + 32]
                if e[0] == 0:
                    return out
                if e[0] == 0xE5:
                    lfn = {}
                    continue
                if e[11] == 0x0F:
                    part = e[1:11] + e[14:26] + e[28:32]
                    chars = []
                    for k in range(0, 26, 2):
                        ch = part[k] | part[k + 1] << 8
                        if ch in (0, 0xFFFF):
                            break
                        chars.append(unichr_(ch))
                    lfn[e[0] & 0x1F] = u''.join(chars)
                    continue
                if e[11] & 0x08:
                    lfn = {}
                    continue
                base = bytes(e[0:8]).decode('latin-1').rstrip()
                ext = bytes(e[8:11]).decode('latin-1').rstrip()
                short = base + (u'.' + ext if ext else u'')
                name = u''.join(lfn[k] for k in sorted(lfn)) if lfn else short
                lfn = {}
                cl = (e[21] << 8 | e[20]) << 16 | e[27] << 8 | e[26]
                size = e[28] | e[29] << 8 | e[30] << 16 | e[31] << 24
                if name not in (u'.', u'..'):
                    out.append((name, bool(e[11] & 0x10), cl, size, short))
        return out

    def find(self, path):
        """(cluster, size, is_dir) of a path, case-insensitive, or None; each part
        may be the long or the short 8.3 name (the M1 manager sends short ones)"""
        if not isinstance(path, type(u'')):
            path = path.decode('utf-8', 'replace')
        c, size, is_dir = self.root, 0, True
        for part in [p for p in path.replace(u'\\', u'/').split(u'/') if p]:
            if not is_dir:
                return None
            for name, d, cl, sz, short in self.listdir(c):
                if part.lower() in (name.lower(), short.lower()):
                    c, size, is_dir = cl, sz, d
                    break
            else:
                return None
        return c, size, is_dir


# ---------------------------------------------------------------- images

MAX_TRACK = 8000                       # buffer: 8192 words per side


def fit_track(sectors):
    """track from a sector list in physical order (FDI, TD0): Unreal's layout
    (80 x 4E, 12 x 00, C2 C2 C2 FC, per sector 40 x 4E, ID, 22 x 4E, data),
    gaps shrunk when it does not fit 6250 bytes, then a longer track (a disk
    written by a faster drive) up to MAX_TRACK. Sector dicts as build_track,
    plus no_id (data field without an ID)."""
    for pre, g1 in ((80, 40), (80, 24), (40, 16), (16, 10), (16, 4)):
        t = sector_track(sectors, pre, g1)
        if len(t) <= TRACK_LEN:
            return t + [0x4E] * (TRACK_LEN - len(t))
    if len(t) > MAX_TRACK:
        raise ValueError('track too long: %d bytes' % len(t))
    return t + [0x4E] * 16


def sector_track(sectors, pre, g1):
    t = [0x4E] * pre + [0x00] * 12 + [0xC2 | MARK] * 3 + [0xFC]
    for s in sectors:
        t += [0x4E] * g1
        if not s.get('no_id'):
            idf = [0xFE, s['c'] & 0xFF, s['h'] & 0xFF, s['r'] & 0xFF, s['n'] & 0xFF]
            crc = crc16([0xA1] * 3 + idf)
            if s.get('bad_id'):
                crc ^= 0xFFFF
            t += [0x00] * 12 + [0xA1 | MARK] * 3 + idf + [crc >> 8, crc & 0xFF]
            if s.get('no_data'):
                continue
            t += [0x4E] * 22
        dam = 0xF8 if s.get('deleted') else 0xFB
        size = 128 << (s['n'] & 3)
        data = list(bytearray(s['data'])[:size])
        data += [0] * (size - len(data))
        crc = crc16([0xA1] * 3 + [dam] + data)
        if s.get('bad_data'):
            crc ^= 0xFFFF
        t += [0x00] * 12 + [0xA1 | MARK] * 3 + [dam] + data + [crc >> 8, crc & 0xFF]
    return t


def u16(d, o):
    return d[o] | d[o + 1] << 8


def u32(d, o):
    return d[o] | d[o + 1] << 8 | d[o + 2] << 16 | d[o + 3] << 24


class Image(object):
    """tracks of a disk image: track(cyl) -> (side 0 words, side 1 words).
    Tracks written by TR-DOS are kept in memory (raw); a TRD also gets them
    written back into the file (see Disk)."""
    kind = '?'
    cyls = 0

    def __init__(self):
        self.raw = {}

    def track(self, cyl):
        if cyl in self.raw:
            return self.raw[cyl]
        if cyl >= self.cyls:
            return blank_track(), blank_track()
        return self.build(cyl)

    def store(self, cyl, sides):
        self.raw[cyl] = sides
        return 'cylinder %d: kept in memory (%s images are not written back)' % (cyl, self.kind)


class TrdImage(Image):
    kind = 'TRD'

    def __init__(self, data):
        Image.__init__(self)
        self.img = bytearray(data)
        self.cyls = (len(self.img) + 8191) // 8192

    def build(self, cyl):
        return trd_track(self.img, cyl, 0), trd_track(self.img, cyl, 1)

    def store(self, cyl, sides):
        """into the image if it is still plain TR-DOS format: returns the
        changed 512 byte block numbers, or None (kept raw)"""
        secs = [track_to_trd(w, cyl) for w in sides]
        base = cyl * 8192
        if not (all(len(s) == 16 for s in secs) and base + 8192 <= len(self.img)):
            self.raw[cyl] = sides
            return None
        self.raw.pop(cyl, None)
        new = bytearray()
        for s in secs:
            for r in range(1, 17):
                new += bytearray(s[r])
        changed = []
        for k in range(0, 8192, 512):
            if self.img[base + k:base + k + 512] != new[k:k + 512]:
                self.img[base + k:base + k + 512] = new[k:k + 512]
                changed.append((base + k) // 512)
        return changed


def scl_to_trd(d):
    """SCL -> TRD as Unreal Speccy does it (80 cylinders, files from track 1)"""
    if bytes(d[:8]) != b'SINCLAIR':
        raise ValueError('not an SCL file')
    n = d[8]
    img = bytearray(80 * 8192)
    pos = 16                                       # logical sector: track 1 sector 0
    data = 9 + 14 * n
    for i in range(n):
        e = d[9 + 14 * i:9 + 14 * i + 14]
        secs = e[13]
        img[i * 16:i * 16 + 14] = e
        img[i * 16 + 14] = pos & 15
        img[i * 16 + 15] = pos >> 4
        img[pos * 256:(pos + secs) * 256] = d[data:data + secs * 256]
        data += secs * 256
        pos += secs
    s9 = 8 * 256
    img[s9 + 0xE1] = pos & 15
    img[s9 + 0xE2] = pos >> 4
    img[s9 + 0xE3] = 0x16
    img[s9 + 0xE4] = n
    free = max(0, 2560 - pos)
    img[s9 + 0xE5] = free & 0xFF
    img[s9 + 0xE6] = free >> 8
    img[s9 + 0xE7] = 0x10
    img[s9 + 0xEA:s9 + 0xF3] = b' ' * 9
    img[s9 + 0xF5:s9 + 0xFD] = b' ' * 8
    return img


class SclImage(TrdImage):
    kind = 'SCL'

    def __init__(self, data):
        TrdImage.__init__(self, scl_to_trd(bytearray(data)))

    def store(self, cyl, sides):
        TrdImage.store(self, cyl, sides)
        return None


class FdiImage(Image):
    """UKV FDI: sector lists per track (flags: bit N = data CRC good for size
    128 << N, 0x40 no data field, 0x80 deleted data)"""
    kind = 'FDI'

    def __init__(self, data):
        Image.__init__(self)
        d = bytearray(data)
        if bytes(d[:3]) != b'FDI':
            raise ValueError('not an FDI file')
        self.d = d
        self.cyls, self.heads = u16(d, 4), u16(d, 6)
        self.dat = u16(d, 0x0A)
        self.tracks = []
        p = 0x0E + u16(d, 0x0C)
        for _ in range(self.cyls * self.heads):
            toff, ns = u32(d, p), d[p + 6]
            secs = []
            for k in range(ns):
                q = p + 7 + 7 * k
                fl = d[q + 4]
                s = {'c': d[q], 'h': d[q + 1], 'r': d[q + 2], 'n': d[q + 3]}
                if fl & 0x40:
                    s['no_data'] = True
                else:
                    off = self.dat + toff + u16(d, q + 5)
                    s['data'] = d[off:off + (128 << (s['n'] & 3))]
                    s['bad_data'] = not fl & (1 << (s['n'] & 3))
                    s['deleted'] = bool(fl & 0x80)
                secs.append(s)
            self.tracks.append(secs)
            p += 7 + 7 * ns

    def build(self, cyl):
        out = []
        for h in (0, 1):
            if h < self.heads:
                out.append(fit_track(self.tracks[cyl * self.heads + h]))
            else:
                out.append(blank_track())
        return tuple(out)


def udi_crc32(data):
    crc = 0xFFFFFFFF
    for b in data:
        crc ^= 0xFFFFFFFF ^ b
        for _ in range(8):
            lsb = crc & 1
            crc = (crc >> 1) | (crc & 0x80000000)
            if lsb:
                crc ^= 0xEDB88320
        crc ^= 0xFFFFFFFF
    return crc


def fix_sync(words):
    """UDI made from flux captures: the first sync byte of a mark is often lost
    while the PLL locks (A1 A1 A1 FE comes as xx xx A1 A1 FE, all "marked").
    The WD1793 of the core takes the missing-clock flag as the sync, whatever the
    byte, and needs three: so the three bytes before each ID / data mark get the
    flag, and no other byte has it. The bytes themselves stay as captured: a
    sector overlapping them (copy protection) reads them as on the image."""
    n = len(words)
    out = [w & 0xFF for w in words]
    for i in range(n):
        if words[i] & 0xFF in (0xFE, 0xFB, 0xF8, 0xF9, 0xFA) and words[i - 1] == 0xA1 | MARK:
            for k in (1, 2, 3):
                out[i - k] |= MARK
    return out


class UdiImage(Image):
    """UDI: raw tracks with a clock bitmap (bit i & 7 of byte i >> 3 = byte i
    written with a missing clock): exactly the format of the core's buffer"""
    kind = 'UDI'

    def __init__(self, data):
        Image.__init__(self)
        d = bytearray(data)
        if bytes(d[:4]) != b'UDI!':
            raise ValueError('not a UDI file')
        self.cyls, self.heads = d[9] + 1, d[10] + 1
        p = 0x10 + u32(d, 0x0C)
        self.tracks = []
        for _ in range(self.cyls * self.heads):
            t, n = d[p], u16(d, p + 1)
            clen = (n + 7) // 8
            data_ = d[p + 3:p + 3 + n]
            clk = d[p + 3 + n:p + 3 + n + clen]
            if t & 0x7F > 0:                     # FM / mixed: not on TR-DOS disks
                words = blank_track()
            else:
                words = fix_sync([data_[i] | (MARK if clk[i >> 3] >> (i & 7) & 1 else 0) for i in range(n)])
                if len(words) > MAX_TRACK:
                    words = words[:MAX_TRACK]
            self.tracks.append(words)
            p += 3 + n + clen * (1 + (1 if t & 2 else 0) + (1 if t & 0x80 else 0))

    def build(self, cyl):
        out = []
        for h in (0, 1):
            out.append(self.tracks[cyl * self.heads + h] if h < self.heads else blank_track())
        return tuple(out)


# Teledisk "advanced compression": Okumura / Yoshizaki LZHUF

def _lzhuf_tables():
    code, ln = [], []
    c = 0
    for cnt, bits in ((1, 3), (3, 4), (8, 5), (12, 6), (24, 7), (16, 8)):
        for _ in range(cnt):
            code += [c] * (1 << (8 - bits))
            ln += [bits] * (1 << (8 - bits))
            c += 1
    return code, ln


def lzhuf(src):
    N, F, TH = 4096, 60, 2
    NC = 256 - TH + F
    T = NC * 2 - 1
    R = T - 1
    d_code, d_len = _lzhuf_tables()
    src = bytearray(src)
    st = {'pos': 0, 'buf': 0, 'len': 0}

    def fill():
        while st['len'] <= 8:
            b = src[st['pos']] if st['pos'] < len(src) else 0
            st['pos'] += 1
            st['buf'] |= b << (8 - st['len'])
            st['len'] += 8

    def getbit():
        fill()
        i = st['buf']
        st['buf'] = (i << 1) & 0xFFFF
        st['len'] -= 1
        return i >> 15 & 1

    def getbyte():
        fill()
        i = st['buf']
        st['buf'] = (i << 8) & 0xFFFF
        st['len'] -= 8
        return i >> 8 & 0xFF

    freq = [0] * (T + 1)
    prnt = [0] * (T + NC)
    son = [0] * T
    for i in range(NC):
        freq[i] = 1
        son[i] = i + T
        prnt[i + T] = i
    i, j = 0, NC
    while j <= R:
        freq[j] = freq[i] + freq[i + 1]
        son[j] = i
        prnt[i] = prnt[i + 1] = j
        i += 2
        j += 1
    freq[T] = 0xFFFF
    prnt[R] = 0

    def reconst():
        j = 0
        for i in range(T):
            if son[i] >= T:
                freq[j] = (freq[i] + 1) // 2
                son[j] = son[i]
                j += 1
        i, j = 0, NC
        while j < T:
            f = freq[i] + freq[i + 1]
            freq[j] = f
            k = j - 1
            while f < freq[k]:
                k -= 1
            k += 1
            freq[k + 1:j + 1] = freq[k:j]
            freq[k] = f
            son[k + 1:j + 1] = son[k:j]
            son[k] = i
            i += 2
            j += 1
        for i in range(T):
            k = son[i]
            if k >= T:
                prnt[k] = i
            else:
                prnt[k] = prnt[k + 1] = i

    def update(c):
        if freq[R] == 0x8000:
            reconst()
        c = prnt[c + T]
        while True:
            freq[c] += 1
            k = freq[c]
            l = c + 1
            if k > freq[l]:
                l += 1
                while k > freq[l]:
                    l += 1
                l -= 1
                freq[c] = freq[l]
                freq[l] = k
                i = son[c]
                prnt[i] = l
                if i < T:
                    prnt[i + 1] = l
                j = son[l]
                son[l] = i
                prnt[j] = c
                if j < T:
                    prnt[j + 1] = c
                son[c] = j
                c = l
            c = prnt[c]
            if c == 0:
                break

    text = bytearray(b' ' * (N - F)) + bytearray(F)
    r = N - F
    out = bytearray()
    while st['pos'] < len(src) or (st['pos'] < len(src) + 2 and st['len'] > 0):
        c = son[R]
        while c < T:
            c = son[c + getbit()]
        c -= T
        update(c)
        if c < 256:
            out.append(c)
            text[r] = c
            r = (r + 1) & (N - 1)
        else:
            i = getbyte()
            cc = d_code[i] << 6
            j = d_len[i] - 2
            while j:
                i = (i << 1) + getbit()
                j -= 1
            p = (r - (cc | (i & 0x3F)) - 1) & (N - 1)
            for k in range(c - 255 + TH):
                b = text[(p + k) & (N - 1)]
                out.append(b)
                text[r] = b
                r = (r + 1) & (N - 1)
    return out


def td0_crc(d):
    c = 0
    for b in d:
        c ^= b << 8
        for _ in range(8):
            c = ((c << 1) ^ 0xA097) & 0xFFFF if c & 0x8000 else (c << 1) & 0xFFFF
    return c


def td0_sector_data(d, p, size):
    """returns (data, next position)"""
    ln, enc = u16(d, p), d[p + 2]
    body = d[p + 3:p + 2 + ln]
    out = bytearray()
    if enc == 0:
        out = bytearray(body)
    elif enc == 1:
        cnt = u16(body, 0)
        out = bytearray(body[2:4]) * cnt
    elif enc == 2:
        q = 0
        while q < len(body) and len(out) < size:
            code, cnt = body[q], body[q + 1]
            q += 2
            if code == 0:
                out += body[q:q + cnt]
                q += cnt
            else:
                pl = 2 * code
                out += bytearray(body[q:q + pl]) * cnt
                q += pl
    out = out[:size]
    return out + bytearray(size - len(out)), p + 2 + ln


class Td0Image(Image):
    """Teledisk (normal and advanced compression): sector lists per track,
    flags 0x02 data CRC error, 0x04 deleted, 0x10/0x20 no data, 0x40 no ID"""
    kind = 'TD0'

    def __init__(self, data):
        Image.__init__(self)
        d = bytearray(data)
        sig = bytes(d[:2])
        if sig not in (b'TD', b'td'):
            raise ValueError('not a Teledisk file')
        body = lzhuf(d[12:]) if sig == b'td' else d[12:]
        p = 0
        if d[7] & 0x80:
            p = 10 + u16(body, 2)
        self.tracks = {}
        self.heads = 1
        cyls = 0
        while p < len(body) and body[p] != 0xFF:
            ns, cyl, head = body[p], body[p + 1], body[p + 2] & 1
            p += 4
            secs = []
            for _ in range(ns):
                c, h, r, n, fl = body[p:p + 5]
                p += 6
                s = {'c': c, 'h': h, 'r': r, 'n': n}
                if fl & 0x30:
                    s['no_data'] = True
                else:
                    s['data'], p = td0_sector_data(body, p, 128 << (n & 7))
                    s['bad_data'] = bool(fl & 0x02)
                    s['deleted'] = bool(fl & 0x04)
                    s['no_id'] = bool(fl & 0x40)
                secs.append(s)
            self.tracks[(cyl, head)] = secs
            cyls = max(cyls, cyl + 1)
            self.heads = max(self.heads, head + 1)
        self.cyls = cyls

    def build(self, cyl):
        return tuple(fit_track(self.tracks[(cyl, h)]) if (cyl, h) in self.tracks else blank_track()
                     for h in (0, 1))


def open_image(name, data):
    """image object for a file, by its signature (then by its extension)"""
    d = bytearray(data[:16])
    if bytes(d[:8]) == b'SINCLAIR':
        return SclImage(data)
    if bytes(d[:3]) == b'FDI':
        return FdiImage(data)
    if bytes(d[:4]) == b'UDI!':
        return UdiImage(data)
    if bytes(d[:2]) in (b'TD', b'td') and name.lower().endswith('.td0'):
        return Td0Image(data)
    if len(data) % 256 == 0:
        return TrdImage(data)
    raise ValueError('unknown disk image format')


class Disk(object):
    """an image file on the Next SD card, read whole into memory; TRD sectors
    TR-DOS changed are written back (only existing bytes, no FAT change)"""

    def __init__(self, fs, path, readonly):
        self.path = path
        self.sd = fs.sd
        f = fs.find(path)
        if f is None or f[2]:
            raise SdError('%s: not found' % path)
        cl, self.size, _d = f
        self.lbas = fs.lbas(cl)[:(self.size + 511) // 512]
        data = bytearray()
        i = 0
        while i < len(self.lbas):                       # contiguous runs, one CMD18 each
            j = i + 1
            while j < len(self.lbas) and j - i < 128 and self.lbas[j] == self.lbas[j - 1] + 1:
                j += 1
            data += bytearray(self.sd.read(self.lbas[i], j - i))
            i = j
        data = data[:self.size]
        try:
            self.image = open_image(path, data)
        except (ValueError, IndexError) as e:
            raise SdError('%s: %s' % (path, e))
        self.kind = self.image.kind
        self.writable = not readonly and self.kind == 'TRD' and self.size % 512 == 0
        self.readonly = readonly

    def track(self, cyl):
        return self.image.track(cyl)

    def store(self, cyl, sides):
        r = self.image.store(cyl, sides)
        if isinstance(r, str):
            return r
        if r is None:
            return 'cylinder %d: not TR-DOS format now, kept in memory' % cyl
        if not self.writable:
            return 'cylinder %d: %d blocks changed, kept in memory' % (cyl, len(r))
        img = self.image.img
        for blk in r:
            self.sd.write(self.lbas[blk], bytes(img[blk * 512:blk * 512 + 512]))
        return 'cylinder %d: %d blocks written' % (cyl, len(r))


# ---------------------------------------------------------------- the core's WD1793

class Fdc(object):
    CHUNK = 2040                                        # words per SPI transfer (4 KB spidev buffer)
    CHUNK8 = 4090                                       # the same for command 08 (a byte a word)

    def __init__(self, spi):
        self.spi = spi

    def status(self):
        r = self.spi.xfer(bytearray([1, 0, 0, 0, 0, 0, 0]))
        f = r[1]
        return {'ok': f & 0xE0 == 0xA0 and r[6] == 0x5A,
                'need': f & 1, 'valid': f >> 1 & 1, 'dirty': f >> 2 & 1, 'busy': f >> 3 & 1,
                'drive': r[2] & 3, 'buf_drive': r[2] >> 4 & 3, 'cyl': r[3], 'buf_cyl': r[4]}

    def disks(self, present, wp):
        self.spi.xfer(bytearray([7, present & 15 | (wp & 15) << 4]))

    @staticmethod
    def encode(words):
        """track words -> (the bytes, for command 08; runs (start, M D M D...) of marked words, for 02)"""
        data = bytearray([w & 0xFF for w in words])
        runs, i, n = [], 0, len(words)
        while i < n:
            if words[i] & MARK:
                j = i
                while j < n and words[j] & MARK:
                    j += 1
                run = bytearray()
                for w in words[i:j]:
                    run += bytearray([1, w & 0xFF])
                runs.append((i, run))
                i = j
            else:
                i += 1
        return data, runs

    def write(self, addr, enc):
        """enc = encode(words): all bytes with 08 (1 SPI byte a word), then the marks with 02"""
        data, runs = enc
        for k in range(0, len(data), self.CHUNK8):
            a = addr + k
            self.spi.xfer(bytearray([8, a >> 8 & 0x3F, a & 0xFF]) + data[k:k + self.CHUNK8])
        for i, run in runs:
            a = addr + i
            self.spi.xfer(bytearray([2, a >> 8 & 0x3F, a & 0xFF]) + run)

    def read(self, addr, n):
        out = []
        for k in range(0, n, self.CHUNK):
            a = addr + k
            m = min(self.CHUNK, n - k)
            rx = self.spi.xfer(bytearray([3, a >> 8 & 0x3F, a & 0xFF, 0]) + bytearray(2 * m))
            for i in range(4, 4 + 2 * m, 2):
                out.append((rx[i] & 1) << 8 | rx[i + 1])
        return out

    def load(self, drive, cyl, enc):
        """enc = (encode(side 0), encode(side 1))"""
        self.spi.xfer(bytearray([5]))
        self.write(0, enc[0])
        self.write(8192, enc[1])
        n0, n1 = len(enc[0][0]), len(enc[1][0])
        self.spi.xfer(bytearray([4, drive, cyl, n0 >> 8, n0 & 0xFF, n1 >> 8, n1 & 0xFF]))
        self.lens = (n0, n1)

    def save(self):
        n0, n1 = getattr(self, 'lens', (TRACK_LEN, TRACK_LEN))
        self.spi.xfer(bytearray([6]))                   # clean first: a write meanwhile sets dirty again
        return self.read(0, n0), self.read(8192, n1)


# ---------------------------------------------------------------- daemon

def log(msg):
    line = time.strftime('%H:%M:%S ') + msg
    try:
        with open(LOG, 'a') as f:
            f.write(line + '\n')
    except (IOError, OSError):
        pass
    if sys.stdout.isatty():
        print(line)


def stop_old():
    try:
        pid = int(open(PIDFILE).read())
        if pid != os.getpid():
            os.kill(pid, 15)
            time.sleep(0.5)
            print('stopped trdosd (pid %d)' % pid)
            return True
    except (IOError, OSError, ValueError):
        pass
    return False


READY = [None]                                          # pipe to the starting process (main)


def tell(msg):
    """a line for whoever started us (.trd prints it), and the log"""
    log(msg)
    if READY[0] is not None:
        try:
            data = msg if isinstance(msg, bytes) else msg.encode('utf-8')   # Python 2: str is bytes
            os.write(READY[0], data + b'\n')
        except (OSError, UnicodeError):
            pass


def ready_done():
    if READY[0] is not None:
        try:
            os.close(READY[0])
        except OSError:
            pass
        READY[0] = None


def serve(paths, readonly):
    sd = Sd(Spi(SD_DEV, SD_HZ))
    fdc = Fdc(Spi(FDC_DEV, FDC_HZ))
    if not fdc.status()['ok']:
        tell('ERROR: the core does not answer on SPI0 CE1 (Pentagon core of next-KS1-core?)')
        ready_done()
        return 1
    fs = Fat32(sd)
    disks = [None] * 4
    for i, p in enumerate(paths[:4]):
        if p == '-':
            continue
        short = p.replace('\\', '/').split('/')[-1]
        try:
            disks[i] = Disk(fs, p, readonly)
            log('%s: %s, %s, %d bytes, %d cylinders%s' % ('ABCD'[i], p, disks[i].kind, disks[i].size,
                disks[i].image.cyls, ', read only' if disks[i].readonly else
                '' if disks[i].writable else ', changes kept in memory'))
            tell('%s: %s %s %d cyl%s' % ('ABCD'[i], short, disks[i].kind, disks[i].image.cyls,
                 ' RO' if disks[i].readonly else ''))
        except Exception as e:                          # not found, not an image, read error: that drive only
            disks[i] = None
            tell('%s: %s ERROR: %s' % ('ABCD'[i], short, e))
    present = sum(1 << i for i in range(4) if disks[i])
    wp = sum(1 << i for i in range(4) if disks[i] and disks[i].readonly)
    fdc.disks(present, wp)
    tell('OK, F7 = TR-DOS' if present else 'ERROR: no disks')
    ready_done()
    last_busy = time.time()
    cache = {}                                          # (drive, cyl) -> encoded sides, ready for SPI
    head = 0
    slow = [0]

    def encoded(drv, cyl):
        k = (drv, cyl)
        if k not in cache:
            s = disks[drv].track(cyl)
            cache[k] = (Fdc.encode(s[0]), Fdc.encode(s[1]))
        return cache[k]

    def prefetch():
        """one not yet encoded cylinder, nearest to the head first (drive A first)"""
        for drv in range(4):
            d = disks[drv]
            if not d:
                continue
            n = max(d.image.cyls, 1)
            for dist in range(n + 1):
                for cyl in (head + dist, head - dist):
                    if 0 <= cyl < n and (drv, cyl) not in cache:
                        encoded(drv, cyl)
                        return True
        return False

    while True:
        st = fdc.status()
        if not st['ok']:
            time.sleep(1)                               # core reloaded / another core: wait for it
            if fdc.status()['ok']:
                fdc.disks(present, wp)
            continue
        if st['busy']:
            last_busy = time.time()
        if st['valid'] and st['dirty'] and (st['need'] or time.time() - last_busy > SAVE_IDLE):
            d = disks[st['buf_drive']]
            sides = fdc.save()
            if d:
                log('%s: %s' % ('ABCD'[st['buf_drive']], d.store(st['buf_cyl'], sides)))
                cache.pop((st['buf_drive'], st['buf_cyl']), None)
            continue
        if st['need']:
            d = disks[st['drive']]
            if d:
                t0 = time.time()
                hit = (st['drive'], st['cyl']) in cache
                enc = encoded(st['drive'], st['cyl'])
                t1 = time.time()
                fdc.load(st['drive'], st['cyl'], enc)
                t2 = time.time()
                head = st['cyl']
                if slow[0] < 40:                        # the first loads, to see where the time goes
                    slow[0] += 1
                    log('%s: cylinder %d in %d ms (%s %d ms, SPI %d ms)' % (
                        'ABCD'[st['drive']], st['cyl'], (t2 - t0) * 1000,
                        'cached' if hit else 'built', (t1 - t0) * 1000, (t2 - t1) * 1000))
            continue
        if not prefetch():
            time.sleep(0.004)


def main():
    """--trd (from the .trd dot command): the whole answer between STX and ETX, so
    that .trd shows just that and returns at once"""
    args = sys.argv[1:]
    trd = '--trd' in args
    if trd:
        args = [a for a in args if a != '--trd']
        sys.stdout.write('\x02')
        sys.stdout.flush()
    try:
        return run(args)
    finally:
        if trd:
            sys.stdout.write('\x03')
            sys.stdout.flush()


def run(args):
    if not args or args[0] in ('-h', '--help'):
        print(__doc__)
        return 0
    if args[0] == '--stop':
        if not stop_old():
            print('trdosd is not running')
        return 0
    if args[0] == '--ls':
        fs = Fat32(Sd(Spi(SD_DEV, SD_HZ)))
        f = fs.find(args[1] if len(args) > 1 else '/')
        if not f or not f[2]:
            print('no such folder')
            return 1
        for name, d, _c, size, _s in sorted(fs.listdir(f[0]), key=lambda e: (not e[1], e[0].lower())):
            line = u'%-30s %s' % (name, u'<DIR>' if d else size)
            print(line.encode('utf-8') if sys.version_info[0] < 3 else line)
        return 0
    readonly = '-r' in args
    paths = [a for a in args if a == '-' or not a.startswith('-')]     # "-" = no disk in that drive
    if not os.path.exists(FDC_DEV):
        print('%s missing: SPI is off. Run:  sed -i s/spi=off/spi=on/ /boot/config.txt /DietPi/config.txt'
              '  and reboot the Pi' % FDC_DEV)
        return 1
    stop_old()
    if '-f' not in args:                                 # to the background, detached from the console
        r, w = os.pipe()
        if os.fork():                                   # wait for the report: images opened or not
            os.close(w)
            out = b''
            while True:
                chunk = os.read(r, 1024)
                if not chunk:
                    break
                out += chunk
            os.close(r)
            out = out.rstrip(b'\n') or ('ERROR: trdosd did not start, see %s' % LOG).encode('utf-8')
            if sys.version_info[0] < 3:
                sys.stdout.write(out + b'\n')
            else:
                sys.stdout.buffer.write(out + b'\n')
            sys.stdout.flush()
            return 0
        os.close(r)
        os.setsid()
        if os.fork():
            os._exit(0)
        fd = os.open('/dev/null', os.O_RDWR)
        for k in (0, 1, 2):
            os.dup2(fd, k)
        READY[0] = w
    try:
        open(PIDFILE, 'w').write(str(os.getpid()))
    except (IOError, OSError):
        pass
    try:
        return serve(paths, readonly)
    except Exception as e:                               # keep the reason in the log
        import traceback
        log('stopped: %s\n%s' % (e, traceback.format_exc()))
        tell('ERROR: %s' % e)
        ready_done()
        return 1


if __name__ == '__main__':
    sys.exit(main())
