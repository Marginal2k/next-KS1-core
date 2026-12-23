"""
Eighth port test for machine_pentagon (simulation): Pi UART, looped back in
the testbench (GPIO 15 -> 14). Sends "PI" + #00 + #FF to #133B, reads the four
bytes back from #143B into #4000..#4003, the status before/after to #4010/#4011,
#401F = #A5 = done.

  python -I tools/make_port_test8.py OUT_ROM OUT_ESX
"""
import sys

code = bytearray()
def b(*v): code.extend(v)

b(0xF3, 0x31, 0x00, 0x80)                    # di : ld sp,#8000
b(0x01, 0x3B, 0x13)                          # ld bc,#133b
b(0xED, 0x78, 0x32, 0x10, 0x40)              # in a,(c) : ld (#4010),a
for v in (0x50, 0x49, 0x00, 0xFF):
    b(0xED, 0x78, 0xE6, 0x02, 0x20, 0xFA)    # 1: in a,(c) : and 2 : jr nz,1
    b(0x3E, v, 0xED, 0x79)                   # ld a,v : out (c),a
b(0x21, 0x00, 0x40)                          # ld hl,#4000
b(0x16, 0x04)                                # ld d,4
# loop: wait Rx ready, read #143b
b(0x01, 0x3B, 0x13)                          # 2: ld bc,#133b
b(0xED, 0x78, 0x0F, 0x30, 0xFB)              # 3: in a,(c) : rrca : jr nc,3
b(0x01, 0x3B, 0x14, 0xED, 0x78)              # ld bc,#143b : in a,(c)
b(0x77, 0x23, 0x15, 0x20, 0xEE)              # ld (hl),a : inc hl : dec d : jr nz,2
b(0x01, 0x3B, 0x13, 0xED, 0x78, 0x32, 0x11, 0x40)   # status after -> #4011
b(0x3E, 0xA5, 0x32, 0x1F, 0x40)              # ld a,#a5 : ld (#401f),a
b(0x76, 0x18, 0xFE)                          # halt : jr $

rom = bytearray(65536)
rom[0x8000:0x8000 + len(code)] = code
open(sys.argv[1], 'wb').write(rom)
esx = bytearray(8192)
esx[0:len(code)] = code
open(sys.argv[2], 'wb').write(esx)
