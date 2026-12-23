"""
ROM for the TR-DOS machine test: pentagon.rom with tools/fdc_mtest.asm in the
128 ROM page (page 2) and in a DivMMC ROM image (DivMMC maps at reset, the test
starts there and unmaps it through #1FF8); TR-DOS and 48K pages untouched.
Then checks the result.

  python tools/make_fdc_mtest.py PENTAGON_ROM BIN OUT_ROM OUT_ESX
  python tools/make_fdc_mtest.py --check SCREEN_SCR EXP_HEX
"""
import sys

JP_8000 = bytes([0xC3, 0x00, 0x80])

if sys.argv[1] == '--check':
    scr = open(sys.argv[2], 'rb').read()
    exp = bytes(int(l, 16) for l in open(sys.argv[3]) if l.strip())[:256]
    ok = True
    end = scr[0x12] | scr[0x13] << 8
    print('kempston outside DOS: %02X, end of data #%04X, done %02X' % (scr[0x10], end, scr[0x1F]))
    if scr[0x1F] != 0xA5:
        print('FAIL: test did not finish')
        ok = False
    if end != 0x5100:
        print('FAIL: not 256 bytes read')
        ok = False
    if scr[0x1000:0x1100] != exp:
        print('FAIL: sector 9 data differs')
        ok = False
    print('TR-DOS MACHINE TEST ' + ('PASSED' if ok else 'FAILED'))
    sys.exit(0 if ok else 1)

rom = bytearray(open(sys.argv[1], 'rb').read())
code = open(sys.argv[2], 'rb').read()
rom[0x8000:0x8000 + len(code)] = code
rom[0x8000 + 0x1FF8:0x8000 + 0x1FFB] = JP_8000
open(sys.argv[3], 'wb').write(rom)
esx = bytearray(8192)
esx[0:len(code)] = code
esx[0x1FF8:0x1FFB] = JP_8000
open(sys.argv[4], 'wb').write(esx)
