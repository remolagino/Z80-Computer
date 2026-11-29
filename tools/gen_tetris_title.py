#!/usr/bin/env python3
"""
Generate a 256x212 16-color MSX2 SCREEN 5 Title Screen inspired by BPS MSX2 Tetris:
  - Deep royal-blue night sky + electric-cyan outer frame
  - "Z80 PRESENTS" header
  - Giant bold 3D drop-shadowed "TETRIS" logo with dithered yellow->orange->red gradient
  - Dramatic full-width Moscow Kremlin / Ivan the Great Bell Tower & Cathedrals
  - Clean black bottom banner box for "PRESS ANY KEY TO START"
Uses the EXACT same 16-color palette as tetris.asm (TETRIS_PAL16)!
Outputs:
  - asm/video/tetris_title_rle.inc
  - tools/tetris_title_preview.png
"""
import math
import random
from PIL import Image

W, H = 256, 212

PAL_V99 = [
    (0, 0, 0),  # 0:  Black
    (0, 0, 4),  # 1:  Deep Royal Blue (BPS night sky)
    (1, 2, 0),  # 2:  Dark Forest Green
    (2, 6, 7),  # 3:  Electric Cyan
    (1, 2, 7),  # 4:  Bright Blue
    (7, 6, 1),  # 5:  Bright Gold
    (7, 2, 6),  # 6:  Magenta
    (5, 4, 1),  # 7:  Warm Ochre / Stone shadow
    (2, 4, 1),  # 8:  Olive/Emerald Green
    (2, 7, 2),  # 9:  Bright Green
    (7, 4, 0),  # 10: Warm Orange
    (7, 1, 1),  # 11: Vivid Red
    (6, 6, 5),  # 12: White-Stone Cream
    (4, 5, 6),  # 13: Cool Stone Shadow
    (7, 7, 3),  # 14: Pale Yellow
    (7, 7, 7),  # 15: Pure White
]
PAL_RGB = [(r * 255 // 7, g * 255 // 7, b * 255 // 7) for (r, g, b) in PAL_V99]

buf = [[1 for _ in range(W)] for _ in range(H)]

def pset(x, y, c):
    if 0 <= x < W and 0 <= y < H:
        buf[y][x] = c

def rect(x, y, w, h, c):
    for yy in range(y, y + h):
        for xx in range(x, x + w):
            pset(xx, yy, c)

def draw_onion_dome(cx, base_y, rad_x, height, c_main, c_hi, c_sh):
    for sy in range(base_y - height - 8, base_y - height):
        pset(cx, sy, 5)
    pset(cx - 1, base_y - height - 6, 14)
    pset(cx + 1, base_y - height - 6, 14)
    pset(cx, base_y - height - 7, 15)
    for dy in range(height):
        t = dy / max(1, height - 1)
        if t < 0.35:
            r = rad_x * (t / 0.35) ** 1.3 * 0.75
        else:
            u = (t - 0.35) / 0.65
            r = rad_x * (0.75 + 0.28 * math.sin(u * math.pi * 0.85))
        rx = max(1, int(round(r)))
        yy = base_y - height + dy
        for dx in range(-rx, rx + 1):
            nx = dx / max(1, rx)
            if nx < -0.25 and 0.18 < t < 0.85:
                col = c_hi
            elif nx > 0.42:
                col = c_sh
            else:
                col = c_main
            pset(cx + dx, yy, col)

def draw_tent_roof(cx, base_y, half_w, height, c1, c2):
    for dy in range(height):
        t = dy / max(1, height - 1)
        rx = max(0, int(round(half_w * t)))
        yy = base_y - height + dy
        for dx in range(-rx, rx + 1):
            col = c1 if ((dx + dy) & 1) == 0 else c2
            if dx > rx * 0.38:
                col = 2
            pset(cx + dx, yy, col)
    for sy in range(base_y - height - 5, base_y - height):
        pset(cx, sy, 5)
    pset(cx, base_y - height - 6, 14)

def draw_stone_tower(x, y, w, h, arched=True):
    for yy in range(y, y + h):
        for xx in range(x, x + w):
            if xx >= x + w - max(3, w // 3):
                col = 7 if ((xx + yy) & 1) == 0 else 13
            elif xx <= x + 1:
                col = 15 if (yy & 1) == 0 else 12
            else:
                col = 12 if ((xx * 3 + yy) & 3) != 0 else 13
            pset(xx, yy, col)
    # Cornices
    for by in (y, y + h // 2, y + h - 2):
        for xx in range(x - 1, x + w + 1):
            pset(xx, by, 14 if xx < x + w - 4 else 7)
    if arched and w >= 10 and h >= 12:
        for wx in range(x + 3, x + w - 4, 5):
            rect(wx, y + 4, 2, 5, 0)
            pset(wx, y + 3, 7)
            if h >= 22:
                rect(wx, y + h // 2 + 4, 2, 5, 0)

def draw_foliage(x0, x1, base_y, max_h, seed=99):
    rng = random.Random(seed)
    heights = []
    cur = max_h // 2
    for _ in range(x0, x1):
        cur += rng.choice([-2, -1, 0, 0, 1, 2])
        cur = max(4, min(max_h, cur))
        heights.append(cur)
    for i, xx in enumerate(range(x0, x1)):
        th = heights[i]
        for dy in range(th):
            yy = base_y - dy
            if dy > th - 3:
                col = 8 if rng.random() < 0.7 else 2
            elif dy > th // 2:
                col = 8 if ((xx + yy) & 1) == 0 else 2
            else:
                col = 2 if rng.random() < 0.8 else 0
            pset(xx, yy, col)

# 1. Subtle stars in the deep royal-blue Moscow night sky
for sx, sy in [(18, 86), (48, 76), (172, 82), (210, 74), (236, 92), (195, 106), (62, 102), (148, 88)]:
    pset(sx, sy, 13)

# 2. GRAND MOSCOW KREMLIN SKYLINE (matching BPS MSX2 Title Screen composition!)
# Far-left palace wing
draw_stone_tower(4, 128, 22, 46)
draw_onion_dome(32, 134, 6, 10, 8, 9, 2)
draw_stone_tower(26, 134, 12, 40)

# Main foreground Kremlin white-stone complex (X=40..152)
draw_stone_tower(44, 136, 96, 38)
# Left bell-tower tier
draw_stone_tower(64, 114, 18, 28)
draw_onion_dome(73, 114, 6, 10, 5, 14, 7)
# TALL CENTRAL IVAN THE GREAT BELL TOWER! (X=86..106, Y=90..150)
draw_stone_tower(86, 112, 20, 40)
draw_stone_tower(88, 92, 16, 22)
draw_onion_dome(96, 92, 8, 14, 5, 14, 7)  # Iconic tall golden dome!
# Cathedral domes cluster to the right of Ivan Bell Tower
draw_stone_tower(108, 124, 24, 34)
draw_onion_dome(118, 124, 9, 15, 7, 14, 2)  # Big shaded bronze/gold dome
draw_stone_tower(132, 134, 14, 28)
draw_onion_dome(139, 134, 5, 8, 5, 14, 7)
# Dark archways / windows at base
for ax in (54, 70, 92, 114, 126):
    rect(ax, 156, 4, 8, 0)
    pset(ax + 1, 155, 0); pset(ax + 2, 155, 0)

# Right-side Kremlin Watchtowers (Spasskaya clock tower + dark tent tower!)
# Spasskaya Tower (X=178..194)
rect(179, 148, 14, 28, 7)
for yy in range(148, 176):
    for xx in range(179, 193):
        if xx >= 188:
            pset(xx, yy, 2 if ((xx + yy) & 1) else 7)
rect(183, 154, 6, 6, 0)
rect(184, 155, 4, 4, 5)  # Golden clock!
rect(185, 156, 2, 2, 0)
draw_tent_roof(186, 148, 7, 18, 8, 2)

# Far-right dark Kremlin Corner Tower (X=214..238)
rect(216, 152, 20, 24, 7)
for yy in range(152, 176):
    for xx in range(216, 236):
        if xx >= 228:
            pset(xx, yy, 2 if ((xx + yy) & 1) else 7)
draw_tent_roof(226, 152, 11, 22, 8, 2)

# Dark lush treeline base along bottom behind & below banner
draw_foliage(4, 252, 208, 42, seed=77)
# Re-stamp bright Kremlin base slightly over top of distant trees
for ax in (54, 70, 92, 114, 126):
    rect(ax, 156, 4, 8, 0)

# 3. GIANT BOLD BPS-STYLE "TETRIS" LOGO (Y = 26..62, 6 letters x 34px pitch!)
# Each letter defined on a bold 7x9 pixel art grid, scaled 4x4 (28x36 px!) with
# black 2px 3D drop shadow and smooth dithered yellow -> gold -> orange -> red sunset!
BIG_LETTERS = {
    'T': [
        "1111111",
        "1111111",
        "0011100",
        "0011100",
        "0011100",
        "0011100",
        "0011100",
        "0011100",
        "0011100",
    ],
    'E': [
        "1111111",
        "1111111",
        "1110000",
        "1110000",
        "1111110",
        "1110000",
        "1110000",
        "1111111",
        "1111111",
    ],
    'R': [
        "1111110",
        "1111111",
        "1110011",
        "1110011",
        "1111110",
        "1111100",
        "1110110",
        "1110011",
        "1110011",
    ],
    'I': [
        "0111110",
        "0111110",
        "0011100",
        "0011100",
        "0011100",
        "0011100",
        "0011100",
        "0111110",
        "0111110",
    ],
    'S': [
        "0111111",
        "1111111",
        "1110000",
        "1111110",
        "0111111",
        "0000111",
        "0000111",
        "1111111",
        "1111110",
    ],
}

def sunset_color(x, y, y0, h):
    """Dithered BPS MSX2 yellow -> gold -> orange -> vivid red vertical gradient!"""
    t = (y - y0) / max(1, h - 1)
    d = ((x ^ y) & 1) * 0.08
    v = t + d
    if v < 0.28:
        return 14  # Pale bright yellow top
    elif v < 0.50:
        return 5   # Bright gold
    elif v < 0.72:
        return 10  # Vivid orange
    else:
        return 11  # Vivid crimson red bottom!

word = "TETRIS"
start_x = 24
start_y = 26
sx, sy = 4, 4
pitch = 35

# Pass 1: 3D Black drop shadow (+2, +2)
for idx, ch in enumerate(word):
    grid = BIG_LETTERS[ch]
    lx = start_x + idx * pitch
    for gy, row in enumerate(grid):
        for gx, bit in enumerate(row):
            if bit == '1':
                rect(lx + gx * sx + 2, start_y + gy * sy + 2, sx, sy, 0)

# Pass 2: Glowing sunset gradient fill!
for idx, ch in enumerate(word):
    grid = BIG_LETTERS[ch]
    lx = start_x + idx * pitch
    for gy, row in enumerate(grid):
        for gx, bit in enumerate(row):
            if bit == '1':
                for py in range(sy):
                    yy = start_y + gy * sy + py
                    for px in range(sx):
                        xx = lx + gx * sx + px
                        pset(xx, yy, sunset_color(xx, yy, start_y, 9 * sy))

# 4. "Z80" Cyan-striped badge + "PRESENTS" mini-header (Y = 8..18)
MINI = {
    'Z': ["11111", "00010", "00100", "01000", "11111"],
    '8': ["01110", "10001", "01110", "10001", "01110"],
    '0': ["01110", "10011", "10101", "11001", "01110"],
    'P': ["11110", "10001", "11110", "10000", "10000"],
    'R': ["11110", "10001", "11110", "10010", "10001"],
    'E': ["11111", "10000", "11110", "10000", "11111"],
    'S': ["01111", "10000", "01110", "00001", "11110"],
    'N': ["10001", "11001", "10101", "10011", "10001"],
    'T': ["11111", "00100", "00100", "00100", "00100"],
}
# "Z80" in bold 2x2 cyan (like BPS logo!)
bx = 72
for ch in "Z80":
    g = MINI[ch]
    for gy, row in enumerate(g):
        for gx, bit in enumerate(row):
            if bit == '1':
                rect(bx + gx * 2 + 1, 9 + gy * 2 + 1, 2, 2, 0)
                rect(bx + gx * 2, 9 + gy * 2, 2, 2, 3 if gy < 3 else 4)
    bx += 12

# "PRESENTS" in 1x2 gold->red
bx = 114
for ch in "PRESENTS":
    g = MINI[ch]
    for gy, row in enumerate(g):
        for gx, bit in enumerate(row):
            if bit == '1':
                col = 14 if gy < 2 else (10 if gy < 4 else 11)
                pset(bx + gx + 1, 10 + gy * 2 + 1, 0)
                pset(bx + gx, 10 + gy * 2, col)
                pset(bx + gx, 10 + gy * 2 + 1, col)
    bx += 7

# 5. BOTTOM BLACK BANNER BOX (Y = 172..198, crisp white/cyan trim like BPS!)
rect(8, 172, 240, 26, 15)
rect(9, 173, 238, 24, 0)

# 6. OUTER BPS ELECTRIC-CYAN FRAME (X=2..253, Y=2..209)
for x in range(2, 254):
    pset(x, 2, 3); pset(x, 3, 4)
    pset(x, 208, 4); pset(x, 209, 3)
for y in range(2, 210):
    pset(2, y, 3); pset(3, y, 4)
    pset(252, y, 4); pset(253, y, 3)

# Save preview PNG
img = Image.new("RGB", (W, H))
pix = img.load()
for y in range(H):
    for x in range(W):
        pix[x, y] = PAL_RGB[buf[y][x]]
img.save("tools/tetris_title_preview.png")

# Pack & RLE encode (same format as tetris_bg_rle.inc)
raw = bytearray()
for y in range(H):
    for x in range(0, W, 2):
        raw.append((buf[y][x] << 4) | buf[y][x + 1])

rle = bytearray()
i, n = 0, len(raw)
while i < n:
    run = 1
    while i + run < n and raw[i + run] == raw[i] and run < 129:
        run += 1
    if run >= 3:
        rle.append(0x80 | (run - 2))
        rle.append(raw[i])
        i += run
    else:
        lit_start = i
        while i < n and (i - lit_start) < 127:
            r2 = 1
            while i + r2 < n and raw[i + r2] == raw[i] and r2 < 3:
                r2 += 1
            if r2 >= 3:
                break
            i += 1
        rle.append(i - lit_start)
        rle.extend(raw[lit_start:i])
rle.append(0x00)

with open("asm/video/tetris_title_rle.inc", "w", encoding="ascii") as f:
    f.write("; Auto-generated by tools/gen_tetris_title.py\n")
    f.write(f"; 256x212 4bpp SCREEN 5 BPS MSX2 Tetris Intro / Title Screen\n")
    f.write(f"; Raw: {len(raw)} bytes -> RLE: {len(rle)} bytes\n")
    f.write("TETRIS_TITLE_RLE:\n")
    for off in range(0, len(rle), 16):
        chunk = rle[off:off + 16]
        f.write("    DB " + ", ".join(f"0x{b:02X}" for b in chunk) + "\n")

print(f"Generated tools/tetris_title_preview.png and asm/video/tetris_title_rle.inc ({len(rle)} bytes RLE)")
