"""
Fifth port test for machine_pentagon (simulation): SAA1099 on #1FF / #FF.

Sound on (#1C = 1), channel 2 amplitude #FF, envelope 0 = #82 (enabled,
shape 1 = max level, mixer off): the SAA outputs a steady level, so the
testbench log must show "SAA1099 left = 25" (37). #401F = #A5 = done.

  python -I tools/make_port_test5.py OUT_ROM OUT_ESX
"""
import sys

code = bytearray([0xF3, 0x31, 0x00, 0x80])   # di : ld sp,#8000
for reg, val in ((0x1C, 0x02), (0x1C, 0x01), (0x02, 0xFF), (0x18, 0x82)):
    code += bytes([0x01, 0xFF, 0x01, 0x3E, reg, 0xED, 0x79])   # ld bc,#1ff : ld a,reg : out (c),a
    code += bytes([0x05, 0x3E, val, 0xED, 0x79])               # dec b : ld a,val : out (c),a
code += bytes([0x3E, 0xA5, 0x32, 0x1F, 0x40])  # ld a,#a5 : ld (#401f),a
code += bytes([0x76, 0x18, 0xFE])              # halt : jr $

rom = bytearray(65536)
rom[0x8000:0x8000 + len(code)] = code
open(sys.argv[1], 'wb').write(rom)
esx = bytearray(8192)
esx[0:len(code)] = code
open(sys.argv[2], 'wb').write(esx)
print(len(code), "bytes")
