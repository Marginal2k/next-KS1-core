"""
Sketch of the planned M1 WiFi / clock pages: PNG screens drawn the way the
manager draws (6-pixel font from tools/mgr/font6.inc, 42 columns, theme
colours, title stripes from a real manager screen). Nothing here runs on the
Spectrum; it only shows the layout before the Z80 code is written.

    python tools/mockup_wifi.py [OUTDIR=build/mockup] [theme 0 Classic / 1 Dark]
"""
import os
import re
import sys
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'build', 'mockup')
THEME = int(sys.argv[2]) if len(sys.argv) > 2 else 0

#          title norm  dir   sel   det   stat  foot  str0  str4  border
THEMES = [(0x47, 0x38, 0x39, 0x69, 0x79, 0x46, 0x47, 0x42, 0x68, 7),
          (0x4F, 0x07, 0x45, 0x68, 0x38, 0x46, 0x47, 0x4A, 0x69, 0)]
T = dict(zip('title norm dir sel det stat foot str0 str4 border'.split(), THEMES[THEME]))


def load_font():
    src = open(os.path.join(ROOT, 'tools', 'mgr', 'font6.inc')).read()
    src = src.split('font6_0:')[1].split('font6_1:')[0]
    vals = [int(v, 16) for v in re.findall(r'#([0-9A-Fa-f]{2})', re.sub(r';.*', '', src))]
    return {32 + i: vals[i * 8:i * 8 + 8] for i in range(len(vals) // 8)}


FONT = load_font()


def pal(i, bright):
    v = 0xFF if bright else 0xD7
    return ((v if i & 2 else 0), (v if i & 4 else 0), (v if i & 1 else 0))


class Screen:
    def __init__(self, title, wifi=3):
        self.pix = [[0] * 256 for _ in range(192)]
        self.attr = [[T['norm']] * 32 for _ in range(24)]
        self.fill(0, T['title'])
        self.fill(22, T['stat'])
        self.fill(23, T['foot'])
        self.text(0, 0, title)
        self.text(0, 20, '10.12.26 14:35')
        self.icon(wifi)

    def icon(self, bars, x0=104):
        # WiFi state in the title, between the name and the date (cell 13):
        # bars 1..3 = connected (signal), 0 = ESP found, not connected (a cross),
        # None = no ESP (nothing)
        if bars is None:
            return
        for y in range(8):
            for x in range(8):
                self.pix[y][x0 + x] = 0
        if bars == 0:
            for i in range(5):
                self.pix[1 + i][x0 + 1 + i] = 1
                self.pix[5 - i][x0 + 1 + i] = 1
            return
        for k in range(3):              # bars 2 px wide: x = 3k, heights 3, 5, 7
            h = 2 * k + 3
            for y in range(7 - h, 7):
                for dx in (0, 1):
                    if k < bars or y == 6:
                        self.pix[y][x0 + 3 * k + dx] = 1

    def fill(self, row, a):
        self.attr[row] = [a] * 32

    def bar(self, row, a, c0=0, c1=32):
        for c in range(c0, c1):
            self.attr[row][c] = a

    def text(self, row, col, s, inv=False):
        x = col * 6
        for ch in s:
            g = FONT.get(ord(ch), FONT[ord('?')])
            for y in range(8):
                b = g[y] ^ (0xFC if inv else 0)
                for i in range(6):
                    if x + i < 256:
                        self.pix[row * 8 + y][x + i] = 1 if b & (0x80 >> i) else 0
            x += 6

    def png(self, name):
        B = 16
        img = Image.new('RGB', (256 + 2 * B, 192 + 2 * B), pal(T['border'], False))
        px = img.load()
        for y in range(192):
            for x in range(256):
                a = self.attr[y // 8][x // 8]
                ink, paper = pal(a & 7, a & 64), pal((a >> 3) & 7, a & 64)
                px[B + x, B + y] = ink if self.pix[y][x] else paper
        # title stripes (a fixed picture in the real manager)
        cols = [2, 6, 4, 5]
        for y in range(8):
            for x in range(208, 248):
                k = (x - 208 + (7 - y)) // 8
                if 0 <= k < 4:
                    px[B + x, B + y] = pal(cols[k], True)
        img = img.resize((img.width * 2, img.height * 2), Image.NEAREST)
        os.makedirs(OUT, exist_ok=True)
        img.save(os.path.join(OUT, name))
        print(os.path.join(OUT, name))


def item(s, row, label, value='', sel=False, col=1, vcol=25):
    if sel:
        s.fill(row, T['sel'])
    s.text(row, col, label)
    if value:
        s.text(row, vcol, value)


def head(s, row, label):
    s.bar(row, T['dir'])
    s.text(row, 1, label)


# ---------------------------------------------------------------- screens
def wifi_main():
    s = Screen('WiFi')
    head(s, 2, 'Connection')
    item(s, 3, 'Status', 'connected', col=2)
    item(s, 4, 'Network', 'HomeNet_5', col=2)
    item(s, 5, 'Signal', '-61 dхBm  ####.', col=2)
    item(s, 6, 'IP address', '192.168.1.45', col=2)
    head(s, 8, 'Actions')
    item(s, 9, 'Choose a network', sel=True, col=2)
    item(s, 10, 'Network by name (hidden)', col=2)
    item(s, 11, 'Disconnect', col=2)
    item(s, 12, 'Clock from the internet', col=2)
    item(s, 13, 'Time zone', 'UTC+3', col=2)
    item(s, 14, 'Diagnostics', col=2)
    item(s, 15, 'Back', col=2)
    s.fill(20, T['det']); s.fill(21, T['det'])
    s.text(20, 1, 'ESP8266 on the ZX-Uno UART (#C6/#C7)')
    s.text(21, 1, 'Remembered by the ESP: HomeNet_5')
    s.text(23, 0, 'Q/A 7/6 move  ENTER/0 use  Back')
    s.png('wifi_1_main.png')


def wifi_scan():
    s = Screen('WiFi: networks')
    nets = [('HomeNet_5', -48, True), ('HomeNet', -55, True), ('Cafe Free', -67, False),
            ('TP-LINK_7A21', -71, True), ('Keenetic-0815', -78, True),
            ('DIRECT-2b-HP Laser', -80, True), ('Guest', -84, False), ('MTS_GPON_44', -90, True)]
    s.bar(2, T['dir'])
    s.text(2, 1, 'Network                    Signal  Lock')
    for i, (n, r, lock) in enumerate(nets):
        row = 3 + i
        if i == 0:
            s.fill(row, T['sel'])
        bars = 4 if r > -55 else 3 if r > -67 else 2 if r > -78 else 1
        s.text(row, 1, n[:26])
        s.text(row, 28, '#' * bars + '.' * (4 - bars))
        s.text(row, 36, '*' if lock else '-')
    s.text(12, 1, '8 networks. * = needs a password')
    s.text(22, 0, 'ENTER/0 connect   R scan again')
    s.text(23, 0, 'Q/A 7/6 move  0/P 5/8 page  Back')
    s.png('wifi_2_scan.png')


def wifi_pass():
    s = Screen('WiFi: password')
    item(s, 2, 'Network', 'TP-LINK_7A21', col=1, vcol=12)
    item(s, 4, 'Password', col=1)
    s.fill(5, T['sel'])
    s.text(5, 1, 'spectrum1982')
    s.text(5, 13, ' ', inv=True)
    s.text(7, 1, 'Letters, digits and symbols as in BASIC:')
    s.text(8, 1, 'CS = capital, SS = symbols (SS+Q <=).')
    s.text(9, 1, 'The ESP remembers the network itself:')
    s.text(10, 1, 'next time it connects with no password.')
    s.text(22, 0, 'EDIT (CS+1) show / hide the password')
    s.text(23, 0, 'ENTER connect  DEL erase  BREAK back')
    s.png('wifi_3_password.png')


def wifi_connect():
    s = Screen('WiFi: password')
    item(s, 2, 'Network', 'TP-LINK_7A21', col=1, vcol=12)
    item(s, 4, 'Password', col=1)
    s.text(5, 1, '************')
    for r in range(17, 22):
        s.fill(r, T['det'])
    s.text(17, 1, 'Connecting...')
    s.text(18, 1, 'WIFI CONNECTED')
    s.text(19, 1, 'WIFI GOT IP')
    s.text(20, 1, 'OK')
    s.text(21, 1, 'IP 192.168.1.45, signal -71 dBm')
    s.text(22, 0, 'Any key.')
    s.text(23, 0, '')
    s.png('wifi_4_connect.png')


def wifi_diag():
    s = Screen('WiFi: diagnostics')
    item(s, 2, 'ESP answers AT', 'OK', col=1)
    item(s, 3, 'Firmware', 'AT 1.2.0.0', col=1)
    item(s, 4, 'SDK', '1.5.4', col=1)
    item(s, 5, 'UART', '115200 8N1', col=1)
    item(s, 6, 'MAC', '5c:cf:7f:12:34:56', col=1)
    item(s, 7, 'Ping 8.8.8.8', '32 ms', col=1)
    head(s, 9, 'Tests')
    item(s, 10, 'Check again', sel=True, col=2)
    item(s, 11, 'Ping a host...', col=2)
    item(s, 12, 'AT console', col=2)
    item(s, 13, 'Reset the ESP', col=2)
    item(s, 14, 'Back', col=2)
    s.text(23, 0, 'Q/A 7/6 move  ENTER/0 use  Back')
    s.png('wifi_5_diag.png')


def wifi_console():
    s = Screen('WiFi: AT console')
    lines = ['> AT+GMR', 'AT version:1.2.0.0(Jul  1 2016)', 'SDK version:1.5.4.1',
             'OK', '> AT+CWLAP="HomeNet_5"', '+CWLAP:(3,"HomeNet_5",-48,', ' "e4:8d:8c:11:22:33",6)', 'OK']
    for i, l in enumerate(lines):
        s.text(2 + i, 1, l)
    s.fill(21, T['sel'])
    s.text(21, 1, '> AT+CIPSTA?')
    s.text(21, 13, ' ', inv=True)
    s.text(22, 0, 'The answer scrolls up, as for the Pi')
    s.text(23, 0, 'ENTER send  DEL erase  BREAK back')
    s.png('wifi_6_console.png')


def clock_page():
    s = Screen('Clock')
    item(s, 2, 'Date', '10.12.26', col=1, vcol=14)
    item(s, 3, 'Time', '14:35', col=1, vcol=14)
    item(s, 4, 'Time zone', 'UTC+3', col=1, vcol=14)
    s.fill(2, T['norm'])
    s.text(2, 14, '10', inv=True)
    head(s, 6, 'From the internet')
    item(s, 7, 'Set now (NTP)', sel=True, col=2)
    item(s, 8, 'Server', 'pool.ntp.org', col=2, vcol=14)
    for r in range(17, 22):
        s.fill(r, T['det'])
    s.text(17, 1, 'pool.ntp.org: 10.12.26 11:35:07 UTC')
    s.text(18, 1, 'UTC+3: 14:35:07, written to the clock')
    s.text(23, 0, 'Q/A move  O/P -/+  ENTER take  Back')
    s.png('wifi_7_clock.png')


def main_menu():
    s = Screen('KS1 Pentagon 512', wifi=3)
    head(s, 2, 'Drives')
    for i, d in enumerate('ABCD'):
        item(s, 3 + i, 'Sym + %s:' % d, sel=(i == 0), col=2)
    rows = [(8, 'Mode', 'TR-DOS'), (9, 'Memory', '512K'), (10, 'CPU', '7 MHz'),
            (11, 'Joy 1', 'Kempston 1'), (12, 'Joy 2', 'Sinclair 2'), (13, 'KeyJoy keys', ''),
            (15, 'Settings', ''), (17, 'WiFi', 'HomeNet_5'), (19, 'Back to the program', '')]
    for r, l, v in rows:
        item(s, r, l, v, col=1)
    s.fill(21, T['det']); s.fill(22, T['det'])
    s.text(21, 1, 'TBBlue Board Pentagon 1024 Core v1.0b')
    s.text(22, 1, '2026. Vertigo/Claude')
    s.text(23, 0, 'Q/A 7/6 move  ENTER/0 use  DEL disk out')
    s.png('wifi_0_menu.png')


def icons():
    # the four title states side by side, 4x
    imgs = []
    for b in (None, 0, 1, 2, 3):
        s = Screen('KS1 Pentagon 512', wifi=b)
        s.png('_t.png')
        imgs.append(Image.open(os.path.join(OUT, '_t.png')).crop((32, 32, 32 + 2 * 256, 32 + 16)))
    out = Image.new('RGB', (512, 5 * 20), (80, 80, 80))
    for i, im in enumerate(imgs):
        out.paste(im, (0, i * 20))
    out = out.resize((out.width * 2, out.height * 2), Image.NEAREST)
    out.save(os.path.join(OUT, 'wifi_icons.png'))
    os.remove(os.path.join(OUT, '_t.png'))
    print(os.path.join(OUT, 'wifi_icons.png'))


for f in (main_menu, icons, wifi_main, wifi_scan, wifi_pass, wifi_connect, wifi_diag, wifi_console, clock_page):
    f()
