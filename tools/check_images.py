#!/usr/bin/env python3
"""
Checks the disk image converters of tools/pi/trdosd.py: builds every track of
each image, reads them back as the WD1793 does (ID mark, data mark within 43
bytes, CRCs, deleted marks, sector size 128 << (N & 3)) and

  * for FDI / TD0 compares that with the sector list of the file,
  * with --same A B compares two images of the same disk sector by sector
    (e.g. FDI against UDI).

  python tools/check_images.py IMAGE...
  python tools/check_images.py --same A.FDI A.UDI
"""
import os, sys, time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'pi'))
import trdosd as t

M = t.MARK


def sync3(words, i):
    """three sync bytes (missing clock = the mark, as the core's WD1793) then an unmarked byte"""
    return words[i] & M and words[i + 1] & M and words[i + 2] & M and not words[i + 3] & M


def decode(words):
    """[(C, H, R, N, id_ok, data or None, data_ok, deleted)] in track order"""
    out = []
    n = len(words)
    i = 0
    while i < n - 9:
        if sync3(words, i) and words[i + 3] == 0xFE:
            idf = [w & 0xFF for w in words[i + 3:i + 10]]
            id_ok = t.crc16([0xA1] * 3 + idf[:5]) == (idf[5] << 8 | idf[6])
            c, h, r, nn = idf[1:5]
            i += 10
            data, d_ok, dele = None, False, False
            for j in range(i, min(i + 43, n - 4)):
                if sync3(words, j) and words[j + 3] in (0xFB, 0xF8):
                    sz = 128 << (nn & 3)
                    k = j + 4
                    blk = [words[(k + q) % n] & 0xFF for q in range(sz + 2)]   # may wrap past the index
                    data = bytes(bytearray(blk[:sz]))
                    d_ok = t.crc16([0xA1] * 3 + [words[j + 3]] + blk[:sz]) == (blk[sz] << 8 | blk[sz + 1])
                    dele = words[j + 3] == 0xF8
                    break
            out.append((c, h, r, nn, id_ok, data, d_ok, dele))
        else:
            i += 1
    return out


def summary(img):
    sizes, bad, dele, noda, long_t = {}, 0, 0, 0, 0
    for cyl in range(img.cyls):
        for side, w in enumerate(img.track(cyl)):
            if len(w) > t.TRACK_LEN:
                long_t += 1
            for (c, h, r, n, iok, data, dok, de) in decode(w):
                sizes[128 << (n & 3)] = sizes.get(128 << (n & 3), 0) + 1
                bad += data is not None and not dok
                dele += de
                noda += data is None
    return 'sectors by size %s, bad data CRC %d, deleted %d, no data %d, tracks > 6250: %d' % (
        dict(sorted(sizes.items())), bad, dele, noda, long_t)


def check_lists(img):
    """FDI / TD0: decoded tracks = the sector lists of the file"""
    errors = 0
    for (cyl, h), secs in sorted(list_tracks(img).items()):
        got = decode(img.track(cyl)[h])
        want = [s for s in secs if not s.get('no_id')]
        if len(got) != len(want):
            print('  cyl %d side %d: %d IDs, file has %d' % (cyl, h, len(got), len(want)))
            errors += 1
            continue
        for g, s in zip(got, want):
            c, hh, r, n, iok, data, dok, de = g
            sz = 128 << (n & 3)
            exp = None if s.get('no_data') else bytes(bytearray(s['data'])[:sz]).ljust(sz, b'\0')
            if (c, hh, r, n) != (s['c'], s['h'], s['r'], s['n']) or not iok or data != exp or \
                    (exp is not None and (dok != (not s.get('bad_data')) or de != bool(s.get('deleted')))):
                print('  cyl %d side %d sector %d: differs' % (cyl, h, s['r']))
                errors += 1
    return errors


def list_tracks(img):
    if isinstance(img, t.FdiImage):
        return {(i // img.heads, i % img.heads): s for i, s in enumerate(img.tracks)}
    return img.tracks


def same(a, b):
    """two images of one disk: same sectors (by C H R N order on each track)"""
    errors = 0
    for cyl in range(max(a.cyls, b.cyls)):
        for h in (0, 1):
            da = [(s[0], s[1], s[2], s[3], s[5], s[6], s[7]) for s in decode(a.track(cyl)[h])]
            db = [(s[0], s[1], s[2], s[3], s[5], s[6], s[7]) for s in decode(b.track(cyl)[h])]
            if da != db:
                ka = [(s[0], s[2], s[3], s[5] is not None, s[5] is not None and s[5] == x[5]) for s, x in zip(da, db)]
                print('  cyl %d side %d differs: %d vs %d sectors' % (cyl, h, len(da), len(db)))
                for s1, s2 in zip(da, db):
                    if s1 != s2:
                        print('     %s/%s vs %s/%s: data %s, crc ok %s/%s, deleted %s/%s' % (
                            s1[:4], len(s1[4] or b''), s2[:4], len(s2[4] or b''), s1[4] == s2[4],
                            s1[5], s2[5], s1[6], s2[6]))
                        break
                errors += 1
    return errors


def load(path):
    t0 = time.time()
    data = open(path, 'rb').read()
    img = t.open_image(path, data)
    return img, time.time() - t0


def main():
    args = sys.argv[1:]
    if args and args[0] == '--same':
        a, _ = load(args[1])
        b, _ = load(args[2])
        e = same(a, b)
        print('%s = %s: %s' % (args[1], args[2], 'SAME SECTORS' if not e else '%d tracks differ' % e))
        return 1 if e else 0
    bad = 0
    for p in args:
        img, dt = load(p)
        print('%s: %s, %d cylinders, %d sides, opened in %.1f s' % (p, img.kind, img.cyls,
              getattr(img, 'heads', 2), dt))
        print('  ' + summary(img))
        if isinstance(img, (t.FdiImage, t.Td0Image)):
            e = check_lists(img)
            print('  tracks = sector lists of the file: %s' % ('OK' if not e else '%d errors' % e))
            bad += e
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
