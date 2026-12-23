"""
Ninth port test for machine_pentagon (simulation): configuration registers
#FC3B / #FD3B (tools/port_test9.asm, expected values there). Same layout as
make_port_test.py: the program in the 128 ROM slot and in an 8K DivMMC ROM.

  python -I tools/make_port_test9.py OUT_ROM OUT_ESX
  ESX=OUT_ESX tools/sim_pentagon.sh 4 OUT_ROM
"""
import os, subprocess, sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sj = os.environ.get('SJASMPLUS', 'C:/sjasmplus/sjasmplus.exe' if os.name == 'nt' else 'sjasmplus')
subprocess.check_call([sj, '--nologo', 'tools/port_test9.asm'], cwd=root, stdout=subprocess.DEVNULL)
code = open(os.path.join(root, 'build/port_test9.bin'), 'rb').read()
rom = bytearray(65536)
rom[0x8000:0x8000 + len(code)] = code
open(sys.argv[1], 'wb').write(rom)
esx = bytearray(8192)
esx[0:len(code)] = code
open(sys.argv[2], 'wb').write(esx)
