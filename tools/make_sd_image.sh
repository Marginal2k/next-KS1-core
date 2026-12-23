#!/usr/bin/env bash
#
# Build a small SD card image for simulation: MBR, one FAT16 partition
# (16 MB total), with the given directories/files copied to the root.
#
#   tools/make_sd_image.sh OUT.img DIR_OR_FILE...
#
# Runs on Linux/WSL: needs mkfs.fat (dosfstools) and mtools (mcopy). Without
# root, mtools can be unpacked with  apt-get download mtools; dpkg -x ... ~/xlibs/root
# (this script adds ~/xlibs/root/usr/bin to PATH).
#
set -euo pipefail

OUT="$1"; shift
export PATH="$PATH:$HOME/xlibs/root/usr/bin:/usr/sbin:/sbin"
export MTOOLS_SKIP_CHECK=1

TOTAL_MB=16
START=2048                                   # partition start, sectors
SECTORS=$(( TOTAL_MB * 2048 - START ))

rm -f "$OUT"
truncate -s "${TOTAL_MB}M" "$OUT"

# MBR: one partition, type 06 (FAT16 > 32 MB style, fine for small too), CHS unused
python3 - "$OUT" "$START" "$SECTORS" <<'EOF'
import struct, sys
path, start, count = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
entry = struct.pack('<B3sB3sII', 0x00, b'\xfe\xff\xff', 0x06, b'\xfe\xff\xff', start, count)
with open(path, 'r+b') as f:
    f.seek(446); f.write(entry)
    f.seek(510); f.write(b'\x55\xaa')
EOF

mkfs.fat -F 16 -s 4 -n KS1SIM --offset "$START" "$OUT" $(( SECTORS / 2 )) >/dev/null
for item in "$@"; do
   mcopy -i "$OUT@@$(( START * 512 ))" -s -o "$item" ::/
done
mdir -i "$OUT@@$(( START * 512 ))" -/ ::/ | tail -n 5
echo "image: $OUT"
