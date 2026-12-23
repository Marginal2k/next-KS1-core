"""
Third port test for machine_pentagon (simulation): #EFF7 bit 4 = turbo off.

Run with SPEED=2 (14 MHz). The program writes #EFF7 = #90 (CMOS on, turbo
off), marks #4000 = #11, writes #EFF7 = #80 (turbo back to the F8 speed),
marks #401F = #A5. The testbench log must show o_CPU_SPEED 11 -> 01 -> 11.

  python -I tools/make_port_test3.py OUT_ROM OUT_ESX
"""
import sys

code = bytes([
    0xF3, 0x31, 0x00, 0x80,                    # di : ld sp,#8000
    0x21, 0xE8, 0x03, 0x2B, 0x7C, 0xB5, 0x20, 0xFB,  # ld hl,1000 (wait for the F8 presses) : 1: dec hl : ld a,h : or l : jr nz,1
    0x01, 0xF7, 0xEF, 0x3E, 0x90, 0xED, 0x79,  # ld bc,#eff7 : ld a,#90 : out (c),a
    0x3E, 0x11, 0x32, 0x00, 0x40,              # ld a,#11 : ld (#4000),a
    0x21, 0xE8, 0x03, 0x2B, 0x7C, 0xB5, 0x20, 0xFB,  # ld hl,1000 : 1: dec hl : ld a,h : or l : jr nz,1
    0x01, 0xF7, 0xEF, 0x3E, 0x80, 0xED, 0x79,  # ld bc,#eff7 : ld a,#80 : out (c),a
    0x3E, 0xA5, 0x32, 0x1F, 0x40,              # ld a,#a5 : ld (#401f),a
    0x76, 0x18, 0xFE,                          # halt : jr $
])
rom = bytearray(65536)
rom[0x8000:0x8000 + len(code)] = code
open(sys.argv[1], 'wb').write(rom)
esx = bytearray(8192)
esx[0:len(code)] = code
open(sys.argv[2], 'wb').write(esx)
print(len(code), "bytes")
