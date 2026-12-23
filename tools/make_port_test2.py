"""
Second port test for machine_pentagon (simulation): ULA+, Covox, Gluk CMOS.

Same layout as make_port_test.py (program in the 128 ROM slot and in an 8K
DivMMC ROM copy). Results in screen memory (the testbench dumps bank 5):

  #4000  IN #FF3B after palette entry 8 := #1C   (expect 1C)
  #4001  IN #FF3B in the mode group after := 1     (expect 01); ULA+ stays on,
         so the border (paper of CLUT 0, entry 8) is red in frame.png
  #4010..#4019  CMOS 00 02 04 07 08 09 0B 0D 10 3F
         (the DS1307 model holds 23:59:58 03.12.26: 58 59 23 03 12 26 02 80 0A 39)
  #401A  CMOS 20 after writing #5A to it (expect 5A; the model reports
         "write 1A = 5A")
  #401F  #A5 = program finished

  python -I tools/make_port_test2.py OUT_ROM OUT_ESX
"""
import sys

code = bytearray()


def b(*v):
    code.extend(v)


def delay():
    b(0x21, 0x20, 0x4E)                      # ld hl,20000
    b(0x2B, 0x7C, 0xB5, 0x20, 0xFB)          # 1: dec hl : ld a,h : or l : jr nz,1


def cmos_rd(reg, dst):
    b(0x06, 0xDF, 0x3E, reg, 0xED, 0x79)     # ld b,#df : ld a,reg : out (c),a
    b(0x06, 0xBF, 0xED, 0x78)                # ld b,#bf : in a,(c)
    b(0x32, dst & 0xFF, dst >> 8)            # ld (dst),a


b(0xF3)                                      # di
b(0x31, 0x00, 0x80)                          # ld sp,#8000
b(0xAF, 0xD3, 0xFE)                          # xor a : out (#fe),a   border 0
# ULA+
b(0x01, 0x3B, 0xBF, 0x3E, 0x08, 0xED, 0x79)  # ld bc,#bf3b : ld a,8 : out (c),a
b(0x06, 0xFF, 0x3E, 0x1C, 0xED, 0x79)        # ld b,#ff : ld a,#1c : out (c),a
b(0xED, 0x78, 0x32, 0x00, 0x40)              # in a,(c) : ld (#4000),a
b(0x06, 0xBF, 0x3E, 0x40, 0xED, 0x79)        # ld b,#bf : ld a,#40 : out (c),a
b(0x06, 0xFF, 0x3E, 0x01, 0xED, 0x79)        # ld b,#ff : ld a,1 : out (c),a
b(0xED, 0x78, 0x32, 0x01, 0x40)              # in a,(c) : ld (#4001),a
# Covox
b(0x3E, 0xC0, 0xD3, 0xFB)                    # ld a,#c0 : out (#fb),a
# Gluk CMOS: wait for the first DS1307 read
delay()
b(0x01, 0xF7, 0xEF, 0x3E, 0x80, 0xED, 0x79)  # ld bc,#eff7 : ld a,#80 : out (c),a
for i, reg in enumerate((0x00, 0x02, 0x04, 0x07, 0x08, 0x09, 0x0B, 0x0D, 0x10, 0x3F)):
    cmos_rd(reg, 0x4010 + i)
b(0x06, 0xDF, 0x3E, 0x20, 0xED, 0x79)        # ld b,#df : ld a,#20 : out (c),a
b(0x06, 0xBF, 0x3E, 0x5A, 0xED, 0x79)        # ld b,#bf : ld a,#5a : out (c),a
delay()
cmos_rd(0x20, 0x401A)
b(0x3E, 0xA5, 0x32, 0x1F, 0x40)              # ld a,#a5 : ld (#401f),a
b(0x76, 0x18, 0xFE)                          # halt : jr $

rom = bytearray(65536)
rom[0x8000:0x8000 + len(code)] = code        # page 2 = 128 ROM slot
open(sys.argv[1], 'wb').write(rom)
esx = bytearray(8192)
esx[0:len(code)] = code
open(sys.argv[2], 'wb').write(esx)
print(len(code), "bytes")
