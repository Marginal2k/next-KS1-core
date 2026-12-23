"""
Port test program for machine_pentagon (simulation).

Writes a 64K "pentagon.rom" with the program in the 128 ROM slot (page 2,
used after reset) and an 8K copy for the DivMMC ROM slot (automap at #0000
maps it in right after the first opcode). The program stores results in
screen memory (#4000, RAM bank 5); the testbench dumps bank 5 as screen.scr.

  #4000..#4007  bytes read from #57 after CMD0 sent through the Z-Controller
  #4010         IN #77 (Z-Controller status)
  #4011..#4013  IN #FBDF, #FFDF, #FADF (Kempston mouse X, Y, wheel+buttons)
  #4014, #4015  IN #103B after OUT #103B,0 / OUT #103B,1 (I2C SCL loopback)
  #4016, #4017  IN #113B after OUT #113B,0 / OUT #113B,1 (I2C SDA loopback)
  #401F         #A5 = program finished

  python -I tools/make_port_test.py OUT_ROM OUT_ESX
"""
import sys

code = bytearray()


def b(*v):
    code.extend(v)


b(0xF3)                                  # di
b(0x31, 0x00, 0x80)                      # ld sp,#8000
b(0x3E, 0xFF, 0xD3, 0x77)                # ld a,#ff : out (#77),a   card deselected
b(0x06, 0x0A)                            # ld b,10
b(0x3E, 0xFF, 0xD3, 0x57, 0x10, 0xFA)    # 1: ld a,#ff : out (#57),a : djnz 1
b(0x3E, 0xFD, 0xD3, 0x77)                # ld a,#fd : out (#77),a   CS low
for v in (0x40, 0x00, 0x00, 0x00, 0x00, 0x95):
    b(0x3E, v, 0xD3, 0x57)               # CMD0
b(0x21, 0x00, 0x40)                      # ld hl,#4000
b(0x06, 0x08)                            # ld b,8
b(0xDB, 0x57, 0x77, 0x23, 0x10, 0xFA)    # 1: in a,(#57) : ld (hl),a : inc hl : djnz 1
b(0x3E, 0xFF, 0xD3, 0x77)                # deselect
b(0xDB, 0x77, 0x32, 0x10, 0x40)          # in a,(#77) : ld (#4010),a
for port, dst in ((0xFBDF, 0x4011), (0xFFDF, 0x4012), (0xFADF, 0x4013)):
    b(0x01, port & 0xFF, port >> 8)      # ld bc,port
    b(0xED, 0x78)                        # in a,(c)
    b(0x32, dst & 0xFF, dst >> 8)        # ld (dst),a
for port, dst in ((0x103B, 0x4014), (0x113B, 0x4016)):
    b(0x01, port & 0xFF, port >> 8)      # ld bc,port
    b(0xAF, 0xED, 0x79)                  # xor a : out (c),a
    b(0xED, 0x78, 0x32, dst & 0xFF, dst >> 8)          # in a,(c) : ld (dst),a
    b(0x3E, 0x01, 0xED, 0x79)            # ld a,1 : out (c),a
    b(0xED, 0x78, 0x32, (dst + 1) & 0xFF, (dst + 1) >> 8)
b(0x3E, 0xA5, 0x32, 0x1F, 0x40)          # ld a,#a5 : ld (#401f),a
b(0x76, 0x18, 0xFE)                      # halt : jr $

rom = bytearray(65536)
rom[0x8000:0x8000 + len(code)] = code    # page 2 = 128 ROM slot
open(sys.argv[1], 'wb').write(rom)
esx = bytearray(8192)
esx[0:len(code)] = code
open(sys.argv[2], 'wb').write(esx)
print(len(code), "bytes")
