"""
Fourth port test for machine_pentagon (simulation): Pentagon 512 paging.

Writes a marker into each bank n (n = 0..31, at #C000) as the value n + #40,
then reads them back to #5000..#501F (bank 5 #C000 is #4000). Then #EFF7 bit 2 = 1 (128K only):
#7FFD = #C1 must show bank 1, stored at #5020 (expect #41). #5021 = #A5 = done.

  python -I tools/make_port_test4.py OUT_ROM OUT_ESX
"""
import sys

code = bytearray()
def b(*v): code.extend(v)

def bank_sel():          # A = bank 0..31 -> #7FFD value in A (bits 2:0, 7:6), via E
    b(0x5F,              # ld e,a
      0xE6, 0x07,        # and 7
      0x57,              # ld d,a
      0x7B,              # ld a,e
      0xE6, 0x18,        # and #18
      0x87, 0x87, 0x87,  # add a,a x3  -> bits 7:6
      0xB2,              # or d
      0x01, 0xFD, 0x7F,  # ld bc,#7ffd
      0xED, 0x79)        # out (c),a

b(0xF3, 0x31, 0x00, 0x80)                    # di : ld sp,#8000
# write loop: for a = 31 downto 0
b(0x3E, 31)                                  # ld a,31
wr = len(code)
b(0xF5)                                      # push af
bank_sel()
b(0x7B, 0xC6, 0x40, 0x32, 0x00, 0xC0)        # ld a,e : add a,#40 : ld (#c000),a
b(0xF1, 0xD6, 0x01)                          # pop af : sub 1
b(0x30, (wr - (len(code) + 2)) & 0xFF)       # jr nc,wr
# read loop: a = 0..31 -> (#5000 + a)
b(0x21, 0x00, 0x50, 0xAF)                    # ld hl,#5000 : xor a
rd = len(code)
b(0xF5)                                      # push af
bank_sel()
b(0x3A, 0x00, 0xC0, 0x77, 0x23)              # ld a,(#c000) : ld (hl),a : inc hl
b(0xF1, 0x3C, 0xFE, 0x20)                    # pop af : inc a : cp 32
b(0x20, (rd - (len(code) + 2)) & 0xFF)       # jr nz,rd
# 128K only
b(0x01, 0xF7, 0xEF, 0x3E, 0x04, 0xED, 0x79)  # ld bc,#eff7 : ld a,4 : out (c),a
b(0x01, 0xFD, 0x7F, 0x3E, 0xC1, 0xED, 0x79)  # ld bc,#7ffd : ld a,#c1 : out (c),a
b(0x3A, 0x00, 0xC0, 0x32, 0x20, 0x50)        # ld a,(#c000) : ld (#5020),a
b(0x3E, 0xA5, 0x32, 0x21, 0x50)              # ld a,#a5 : ld (#5021),a
b(0x76, 0x18, 0xFE)                          # halt : jr $

rom = bytearray(65536)
rom[0x8000:0x8000 + len(code)] = code
open(sys.argv[1], 'wb').write(rom)
esx = bytearray(8192)
esx[0:len(code)] = code
open(sys.argv[2], 'wb').write(esx)
print(len(code), "bytes")
