"""
Seventh port test for machine_pentagon (simulation): General Sound.
Run with GS=ref/zxm-generalsound/frm1_08/gs108.rom (or gs105a.rom).

  command #02 (all volumes = #3F)
  command #20 (memory size, 3 bytes) -> #4000..#4002
  data #FF + command #0C + 3 more data bytes #FF (output to all channels):
      the testbench log then shows "GS L = 506 R = 506"
  #401F = #A5 = done

  python -I tools/make_port_test7.py OUT_ROM OUT_ESX
"""
import sys

code = bytearray()
def b(*v): code.extend(v)

b(0xF3, 0x31, 0x00, 0x80)                    # di : ld sp,#8000
CALL_CMD = 0x0100                            # subroutines at #0100 (the code runs at #0000)
# send_cmd A: out (#bb),a ; wait bit 0 clear
def cmd(c):  b(0x3E, c, 0xCD, CALL_CMD & 0xFF, CALL_CMD >> 8)
def getb(dst): b(0xCD, (CALL_CMD + 9) & 0xFF, (CALL_CMD + 9) >> 8, 0x32, dst & 0xFF, dst >> 8)
def putb(v): b(0x3E, v, 0xCD, (CALL_CMD + 17) & 0xFF, (CALL_CMD + 17) >> 8)

cmd(0x02)
cmd(0x20)
getb(0x4000); getb(0x4001); getb(0x4002)
b(0x3E, 0xFF, 0xD3, 0xB3)                    # ld a,#ff : out (#b3),a
cmd(0x0C)
putb(0xFF); putb(0xFF); putb(0xFF)
b(0x3E, 0xA5, 0x32, 0x1F, 0x40)              # ld a,#a5 : ld (#401f),a
b(0x76, 0x18, 0xFE)                          # halt : jr $

sub = bytearray()
# +0: send_cmd
sub += bytes([0xD3, 0xBB,                    # out (#bb),a
              0xDB, 0xBB, 0x0F, 0x38, 0xFB,  # 1: in a,(#bb) : rrca : jr c,1
              0xC9, 0x00])                   # ret (pad to 9)
# +9: get byte: wait bit 7 set, in a,(#b3)
sub += bytes([0xDB, 0xBB, 0x07, 0x30, 0xFB,  # 1: in a,(#bb) : rlca : jr nc,1
              0xDB, 0xB3, 0xC9])             # in a,(#b3) : ret
# +17: put byte A: wait bit 7 clear (GS took the last one), out (#b3),a
sub += bytes([0x47,                          # ld b,a
              0xDB, 0xBB, 0x07, 0x38, 0xFB,  # 1: in a,(#bb) : rlca : jr c,1
              0x78, 0xD3, 0xB3, 0xC9])       # ld a,b : out (#b3),a : ret
assert len(code) < 0x100

rom = bytearray(65536)
rom[0x8000:0x8000 + len(code)] = code
rom[0x8100:0x8100 + len(sub)] = sub
open(sys.argv[1], 'wb').write(rom)
esx = bytearray(8192)
esx[0:len(code)] = code
esx[0x100:0x100 + len(sub)] = sub
open(sys.argv[2], 'wb').write(esx)
print(len(code), "bytes +", len(sub))
