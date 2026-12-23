#!/usr/bin/env python3
"""Check a frame dumped by sim/tb_machine_testpattern.vhd.

Input : dump text, one line per 7 MHz pixel "RRR B H" (RGB333 as 3 hex
        digits, blank_n, hsync_n) and the .scr that was preloaded.
Output: a PNG of the visible frame and a pixel-exact comparison of the
        256x192 paper area with the picture the .scr must produce.

usage: python -I tools/check_sim_frame.py DUMP SCR PNG [--auto-border]
  --auto-border : take the border colour from the first visible pixel
                  instead of the stage-0 blue; accept either flash phase
"""
import struct
import sys
import zlib

BORDER = 0x005           # blue, RGB333


def zx_rgb(idx: int, bright: int) -> int:
    lvl = 0b111 if bright else 0b101
    r = lvl if idx & 2 else 0
    g = lvl if idx & 4 else 0
    b = lvl if idx & 1 else 0
    return (r << 6) | (g << 3) | b


def expected(scr: bytes, flash_on: bool = False) -> list[list[int]]:
    img = []
    for y in range(192):
        row = []
        for x in range(256):
            a = ((y & 0xC0) << 5) | ((y & 0x07) << 8) | ((y & 0x38) << 2) | (x >> 3)
            bit = (scr[a] >> (7 - (x & 7))) & 1
            at = scr[6144 + (y >> 3) * 32 + (x >> 3)]
            # flash is not active in the first 16 frames
            if flash_on and at & 0x80:
                bit ^= 1
            row.append(zx_rgb(at & 7 if bit else (at >> 3) & 7, (at >> 6) & 1))
        img.append(row)
    return img


def read_frame(path: str) -> list[list[int]]:
    lines, cur, hs_d = [], [], 1
    with open(path) as f:
        for ln in f:
            rgb, bk, hs = ln.split()
            hs = int(hs)
            if hs_d == 1 and hs == 0:          # falling hsync starts a new line
                if cur:
                    lines.append(cur)
                cur = []
            hs_d = hs
            if bk == "1":
                cur.append(int(rgb, 16) & 0x1FF)
    if cur:
        lines.append(cur)
    return [l for l in lines if l]


def write_png(path: str, frame: list[list[int]], scale: int = 2) -> None:
    w = max(len(l) for l in frame)
    raw = bytearray()
    for l in frame:
        row = bytearray()
        for v in l + [0] * (w - len(l)):
            px = bytes((((v >> 6) & 7) * 255 // 7, ((v >> 3) & 7) * 255 // 7, (v & 7) * 255 // 7))
            row += px * scale
        for _ in range(scale):
            raw += b"\0" + row
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w * scale, len(frame) * scale, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    open(path, "wb").write(png)


def compare(frame, exp, x0, y0):
    bad, first = 0, None
    for y in range(192):
        for x in range(256):
            yy, xx = y0 + y, x0 + x
            got = frame[yy][xx] if yy < len(frame) and xx < len(frame[yy]) else -1
            if got != exp[y][x]:
                bad += 1
                first = first or (x, y, got, exp[y][x])
    return bad, first


def main() -> int:
    dump, scr_path, png = sys.argv[1:4]
    auto = "--auto-border" in sys.argv[4:]
    frame = read_frame(dump)
    write_png(png, frame)
    widths = sorted({len(l) for l in frame})
    print(f"visible frame: {len(frame)} lines, widths {widths} -> {png}")

    border = frame[0][0] if auto else BORDER
    if auto:
        # the 256x192 paper sits where stage 0 measured it: 64 px left, 64 lines top
        x0, y0 = 64, 64
        print(f"border colour {border:03x}; paper assumed at x 64, y 64")
    else:
        pts = [(x, y) for y, l in enumerate(frame) for x, v in enumerate(l) if v != border]
        if not pts:
            print("FAIL: no paper pixels (everything is border colour)")
            return 1
        x0, y0 = min(p[0] for p in pts), min(p[1] for p in pts)
        x1, y1 = max(p[0] for p in pts), max(p[1] for p in pts)
        print(f"paper bounding box: x {x0}..{x1}, y {y0}..{y1} (size {x1 - x0 + 1}x{y1 - y0 + 1})")
        left, right = x0, len(frame[y0]) - x1 - 1
        top, bottom = y0, len(frame) - y1 - 1
        print(f"border: left {left}, right {right}, top {top}, bottom {bottom}")

    scr = open(scr_path, "rb").read()
    phases = (False, True) if auto else (False,)
    results = [compare(frame, expected(scr, f), x0, y0) for f in phases]
    bad, first = min(results, key=lambda r: r[0])
    if bad:
        x, y, g, e = first
        print(f"FAIL: {bad} of 49152 paper pixels differ; first at ({x},{y}) got {g:03x} expected {e:03x}")
        return 1
    print("OK: paper area matches the .scr pixel for pixel (49152 pixels)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
