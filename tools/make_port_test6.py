"""
Sixth port test for machine_pentagon (simulation): TurboSound chip select
with the TSFM / ZXM-SoundCard values #F6 / #F7 (SAA bit 3 = 0).

  #FFFD = #F6 (chip 1), reg 8 := #0F;  #FFFD = #F7 (chip 0), reg 8 := #05
  read back: #F6, reg 8 -> #4000 (expect 0F); #F7, reg 8 -> #4001 (expect 05)
  classic:   #FE, reg 8 -> #4002 (expect 0F); #FF, reg 8 -> #4003 (expect 05)
  #401F = #A5 = done.

  python -I tools/make_port_test6.py OUT_ROM OUT_ESX
"""
import sys

code = bytearray([0xF3, 0x31, 0x00, 0x80])   # di : ld sp,#8000

def sel(v):  # ld bc,#fffd : ld a,v : out (c),a
    code.extend([0x01, 0xFD, 0xFF, 0x3E, v, 0xED, 0x79])

def wr8(v):  # ld bc,#fffd : ld a,8 : out (c),a : ld b,#bf : ld a,v : out (c),a
    code.extend([0x01, 0xFD, 0xFF, 0x3E, 8, 0xED, 0x79, 0x06, 0xBF, 0x3E, v, 0xED, 0x79])

def rd8(dst):  # ld bc,#fffd : ld a,8 : out (c),a : in a,(c) : ld (dst),a
    code.extend([0x01, 0xFD, 0xFF, 0x3E, 8, 0xED, 0x79, 0xED, 0x78, 0x32, dst & 0xFF, dst >> 8])

sel(0xF6); wr8(0x0F)
sel(0xF7); wr8(0x05)
sel(0xF6); rd8(0x4000)
sel(0xF7); rd8(0x4001)
sel(0xFE); rd8(0x4002)
sel(0xFF); rd8(0x4003)
code += bytes([0x3E, 0xA5, 0x32, 0x1F, 0x40, 0x76, 0x18, 0xFE])

rom = bytearray(65536)
rom[0x8000:0x8000 + len(code)] = code
open(sys.argv[1], 'wb').write(rom)
esx = bytearray(8192)
esx[0:len(code)] = code
open(sys.argv[2], 'wb').write(esx)
print(len(code), "bytes")
