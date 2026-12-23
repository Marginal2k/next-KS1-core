#!/usr/bin/env python3
"""
make_gsauto.py: General Sound ROM 1.08 -> gsauto.rom for this core.

GS ROM 1.08 checks the RAM size as 2 MB / 4 MB (pages #3F / #7F) and assumes
2 MB, so on the core's 1 MB GS large modules overwrite each other. Five bytes
change the check to 512K / 1M (pages #0F / #1F): the ROM finds the size at once.
The GS ROM is (c) X-Trade and not part of this project: bring your own copy.

  python tools/make_gsauto.py gs108.rom gsauto.rom
"""
import hashlib
import sys

# offset: (1.08 byte, new byte)
PATCH = {0x154: (0x7F, 0x1F), 0x15A: (0x3F, 0x0F), 0x160: (0x7F, 0x1F),
         0x167: (0x7E, 0x1E), 0x16B: (0x3E, 0x0E)}
MD5_108 = "1a7ee5a8660e09dc4172671cc398e97b"


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    rom = bytearray(open(sys.argv[1], "rb").read())
    if len(rom) != 32768:
        sys.exit("expected a 32K ROM, got %d bytes" % len(rom))
    if hashlib.md5(rom).hexdigest() != MD5_108:
        print("warning: not the known GS 1.08 image (md5 differs)")
    for off, (old, new) in PATCH.items():
        if rom[off] != old:
            sys.exit("byte #%X is #%02X, expected #%02X: not GS 1.08?" % (off, rom[off], old))
        rom[off] = new
    open(sys.argv[2], "wb").write(rom)
    print("written", sys.argv[2])


if __name__ == "__main__":
    main()
