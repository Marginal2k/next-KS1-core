#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
Speed test of the Next SD card read by the Raspberry Pi over SPI0.
Python 2.7 (NextPi) or 3, no extra modules. READ ONLY: only CMD0/8/55/41/58/16/18/12
are sent to the card, nothing is written to it.

The next-KS1-core core gives the Next SD card to the Pi SPI0 (GPIO 8 CE0, 9 MISO,
10 MOSI, 11 SCLK) while the Pi holds CE0 low, and has a UART to the Pi console.

Install once, in the Next core (NextZXOS): .piput sdbench.py, then .term and
        cp $(find / -name sdbench.py -not -path '/proc/*' 2>/dev/null | head -1) /NextPi/
Run in the next-KS1-core core: .piterm, then
        python /NextPi/sdbench.py
The results are also written to /NextPi/sdbench.txt.

Options: --delay seconds before the test (0), --out file (/NextPi/sdbench.txt),
--speeds MHz list, --mb size of the sequential test.
"""
import argparse, ctypes, fcntl, hashlib, os, random, struct, sys, time

SPI_IOC_WR_MODE = 0x40016B01
SPI_IOC_MESSAGE_1 = 0x40206B00
SPI_NO_CS = 0x40
CHUNK = 4096                      # spidev default bufsiz
FF = b'\xff'

out_file = None


def log(msg):
    sys.stdout.write(msg + '\n')
    sys.stdout.flush()
    if out_file:
        with open(out_file, 'a') as f:
            f.write(msg + '\n')


def raw(lst):
    return bytes(bytearray(lst))


class Spi:
    def __init__(self, dev):
        self.fd = os.open(dev, os.O_RDWR)
        self.speed = 400000
        self.mode(0)

    def mode(self, m):
        fcntl.ioctl(self.fd, SPI_IOC_WR_MODE, struct.pack('B', m))

    def xfer(self, tx, keep=True):
        """full duplex transfer; keep=True leaves CS asserted afterwards"""
        tx = bytes(tx)
        n = len(tx)
        txb = ctypes.create_string_buffer(tx, n)
        rxb = ctypes.create_string_buffer(n)
        tr = struct.pack('QQIIHBBBBBB', ctypes.addressof(txb), ctypes.addressof(rxb),
                         n, self.speed, 0, 8, 1 if keep else 0, 0, 0, 0, 0)
        fcntl.ioctl(self.fd, SPI_IOC_MESSAGE_1, tr)
        return bytearray(rxb.raw)

    def release(self):
        self.xfer(FF, keep=False)


class Sd:
    def __init__(self, spi):
        self.spi = spi
        self.block_addr = True

    def cmd(self, idx, arg, crc=0x01, extra=0, keep=False):
        frame = raw([0x40 | idx]) + struct.pack('>I', arg) + raw([crc | 1])
        rx = self.spi.xfer(FF + frame + FF * (10 + extra), keep=True)
        r1, data = 0xFF, bytearray()
        for i in range(7, len(rx)):
            if rx[i] & 0x80 == 0:
                r1, data = rx[i], rx[i + 1:i + 1 + extra]
                break
        if not keep:
            self.spi.release()
        return r1, data

    def init(self):
        """returns an error text or None"""
        self.spi.speed = 400000
        try:                                   # 80 clocks with CS high
            self.spi.mode(SPI_NO_CS)
            self.spi.xfer(FF * 10, keep=False)
            self.spi.mode(0)
        except (IOError, OSError):
            self.spi.mode(0)
            self.spi.xfer(FF * 10, keep=False)
        r1 = 0xFF
        for _ in range(10):
            r1, _d = self.cmd(0, 0, 0x95)
            if r1 == 0x01:
                break
        else:
            return 'no answer to CMD0 (r1=%02X)' % r1
        r1, d = self.cmd(8, 0x1AA, 0x87, extra=4)
        v2 = r1 == 0x01 and len(d) == 4 and d[2] == 0x01 and d[3] == 0xAA
        t0 = time.time()
        while True:
            self.cmd(55, 0)
            r1, _d = self.cmd(41, 0x40000000 if v2 else 0)
            if r1 == 0x00:
                break
            if time.time() - t0 > 2:
                return 'card does not leave idle (ACMD41 r1=%02X)' % r1
        self.block_addr = False
        if v2:
            r1, ocr = self.cmd(58, 0, extra=4)
            self.block_addr = len(ocr) == 4 and bool(ocr[0] & 0x40)
        if not self.block_addr:
            self.cmd(16, 512)
        log('card: %s, %s addressing' % ('SD v2' if v2 else 'SD v1',
            'block (SDHC/SDXC)' if self.block_addr else 'byte'))
        return None

    def read(self, lba, count):
        """CMD18 multi-block read of count sectors, returns the data"""
        arg = lba if self.block_addr else lba * 512
        r1, _d = self.cmd(18, arg, keep=True)
        if r1 != 0:
            self.spi.release()
            raise IOError('CMD18 r1=%02X' % r1)
        out = bytearray()
        buf, pos = bytearray(), 0
        need = count * 512
        state, left = 'token', 0
        while len(out) < need:
            if pos >= len(buf):
                buf, pos = self.spi.xfer(FF * CHUNK), 0
            if state == 'token':
                while pos < len(buf) and buf[pos] == 0xFF:
                    pos += 1
                if pos >= len(buf):
                    continue
                if buf[pos] != 0xFE:
                    self.spi.release()
                    raise IOError('data error token %02X' % buf[pos])
                pos += 1
                state, left = 'data', 512
            else:
                take = min(left, len(buf) - pos)
                if state == 'data':
                    out += buf[pos:pos + take]
                pos += take
                left -= take
                if left == 0:
                    if state == 'data':
                        state, left = 'crc', 2
                    else:
                        state = 'token'
        # stop transmission, skip the stuff byte, wait while busy
        self.spi.xfer(raw([0x40 | 12, 0, 0, 0, 0, 0x01]) + FF * 8)
        for _ in range(10000):
            if self.spi.xfer(FF)[0] == 0xFF:
                break
        self.spi.release()
        return bytes(out)


def enable_spi(dev):
    if os.path.exists(dev):
        return True
    log('%s missing, trying: dtparam spi=on' % dev)
    for c in ('dtparam spi=on', '/opt/vc/bin/dtparam spi=on', 'modprobe spidev'):
        os.system(c + ' >/dev/null 2>&1')
        time.sleep(1)
        if os.path.exists(dev):
            return True
    log('could not enable SPI: add the line  dtparam=spi=on  to /DietPi/config.txt and reboot the Pi')
    return False


def main():
    global out_file
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--dev', default='/dev/spidev0.0')
    ap.add_argument('--delay', type=int, default=0, help='seconds to wait before the test')
    ap.add_argument('--out', default='/NextPi/sdbench.txt', help='results file ("" = screen only)')
    ap.add_argument('--speeds', default='4,8,12,16,20,25,32', help='SPI clocks in MHz')
    ap.add_argument('--mb', type=float, default=2, help='MB for the sequential test')
    ap.add_argument('--tracks', type=int, default=50, help='random track reads')
    a = ap.parse_args()

    if a.out:
        out_file = a.out
        try:
            open(out_file, 'w').close()
        except (IOError, OSError) as e:
            out_file = '/ram/sdbench.txt'
            try:
                open(out_file, 'w').close()
            except (IOError, OSError):
                out_file = None
            log('cannot write %s (%s), results in %s' % (a.out, e, out_file))
    log('sdbench: %s, python %s' % (time.strftime('%Y-%m-%d %H:%M:%S'), sys.version.split()[0]))
    if not enable_spi(a.dev):
        return
    if a.delay:
        log('waiting %d s' % a.delay)
        time.sleep(a.delay)

    spi = Spi(a.dev)
    sd = Sd(spi)
    err = None
    for _ in range(12):                        # the core may still be loading
        err = sd.init()
        if not err:
            break
        time.sleep(10)
    if err:
        log('%s: is the next-KS1-core core loaded and the SD card inserted?' % err)
        return

    seq = int(a.mb * 2048)
    rnd = random.Random(1)
    places = [rnd.randrange(0, 2 * 1024 * 1024) for _ in range(a.tracks)]   # within the first 1 GB
    ref = None
    log('%7s %9s %10s %12s  %s' % ('MHz', 'MB/s', 'TRD 640K', 'track 6.5K', 'md5'))
    for mhz in [float(s) for s in a.speeds.split(',')]:
        spi.speed = int(mhz * 1e6)
        try:
            t0 = time.time(); data = sd.read(0, seq); t_seq = time.time() - t0
            t0 = time.time(); sd.read(0, 1280); t_trd = time.time() - t0
            t0 = time.time()
            for p in places:
                sd.read(p, 13)
            t_trk = (time.time() - t0) / len(places)
        except IOError as e:
            log('%7.2f  error: %s' % (mhz, e))
            if sd.init():
                break
            continue
        md5 = hashlib.md5(data).hexdigest()[:12]
        if ref is None:
            ref = md5
        log('%7.2f %9.2f %8.0f ms %9.1f ms  %s%s' % (mhz, len(data) / t_seq / 1e6, t_trd * 1000,
            t_trk * 1000, md5, '' if md5 == ref else '  <- DIFFERENT DATA'))
    log('done')


if __name__ == '__main__':
    main()
