#!/usr/bin/env python3
"""
Test data for sim/tb_fdc.vhd (tools/sim_fdc.sh):
  trk0.hex, trk1.hex : cylinder 0 / 1, side 0 then side 1, 6250 words each (hex, one per line)
  exp.hex            : expected sector contents read by the testbench
and, with --check out.hex, checks the track saved back by the testbench.
"""
import os, random, sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'pi'))
import trdosd as tt

rnd = random.Random(7)
img = bytearray(rnd.getrandbits(8) for _ in range(4 * 16 * 256))   # cylinders 0..1, both sides


def side1_cyl1():
    # protection-like track: 1024 byte sector, deleted data, bad data CRC, ID without data
    s = [
        {'c': 1, 'h': 1, 'r': 1, 'n': 3, 'data': img[0x3000:0x3400]},
        {'c': 1, 'h': 1, 'r': 2, 'n': 1, 'data': img[0x3400:0x3500], 'deleted': True},
        {'c': 1, 'h': 1, 'r': 3, 'n': 1, 'data': img[0x3500:0x3600], 'bad_data': True},
        {'c': 1, 'h': 1, 'r': 4, 'n': 0, 'data': img[0x3600:0x3680]},
        {'c': 1, 'h': 1, 'r': 6, 'n': 1, 'no_data': True},
    ]
    return tt.build_track(s)


def write_hex(path, words, fmt='%03X'):
    with open(path, 'w') as f:
        for w in words:
            f.write(fmt % w + '\n')


def main():
    out = sys.argv[1]
    if len(sys.argv) > 3 and sys.argv[2] == '--check':
        return check(sys.argv[3])
    os.makedirs(out, exist_ok=True)
    write_hex(os.path.join(out, 'trk0.hex'), tt.trd_track(img, 0, 0) + tt.trd_track(img, 0, 1))
    write_hex(os.path.join(out, 'trk1.hex'), tt.trd_track(img, 1, 0) + side1_cyl1())
    exp = list(img[8 * 256:9 * 256])               # cyl 0 side 0 sector 9
    exp += list(img[0x3000:0x3400])                # cyl 1 side 1 sector 1 (1024)
    exp += list(img[0x3400:0x3500])                # sector 2 (deleted)
    exp += list(img[0x3600:0x3680])                # sector 4 (128)
    exp += list(img[0x2000:0x2100])                # cyl 1 side 0 sector 1
    write_hex(os.path.join(out, 'exp.hex'), exp, '%02X')
    print('test data in', out)


def check(path):
    words = [int(l, 16) for l in open(path) if l.strip()]
    secs = tt.track_to_trd(words, 0)
    bad = 0
    for r in range(1, 17):
        if r == 3:
            want = bytes(bytearray((i * 7 + 3) & 0xFF for i in range(256)))
        else:
            want = bytes(img[(r - 1) * 256:r * 256])
        if secs.get(r) != want:
            print('saved track: sector %d wrong' % r)
            bad += 1
    print('saved track: %s' % ('OK, 16 sectors' if not bad else '%d bad sectors' % bad))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
