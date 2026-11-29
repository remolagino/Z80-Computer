#!/usr/bin/env python3
"""
Generate a 256x212 16-color MSX2 SCREEN 5 pixel-art background inspired by
BPS MSX2 Tetris (deep royal-blue night sky, cyan double-beveled HUD boxes,
and detailed Kremlin cathedrals, golden onion domes, brick walls & foliage).
Outputs:
  - asm/video/tetris_bg_rle.inc (RLE-compressed 4bpp VRAM data)
  - tools/tetris_bg_preview.png (visual preview)
"""
import math
import random
from PIL import Image

W, H = 256, 212

# Exact 16-color V9938 palette (3-bit R, G, B -> 0..7)
PAL_V99 = [
    (0, 0, 0),  # 0:  Black (Well & HUD interior)
    (0, 0, 4),  # 1:  Deep Royal Blue (BPS MSX2 night sky!)
    (1, 2, 0),  # 2:  Dark Forest Green (Foliage shadow)
    (2, 6, 7),  # 3:  Electric Cyan (BPS frames & I-piece)
    (1, 2, 7),  # 4:  Bright Blue (Bevel shadow & J-piece)
    (7, 6, 1),  # 5:  Bright Gold (Onion domes & O-piece)
    (7, 2, 6),  # 6:  Magenta (T-piece)
    (5, 4, 1),  # 7:  Warm Ochre (Kremlin brick wall & dome shadow)
    (2, 4, 1),  # 8:  Olive/Emerald Green (Foliage & tent roof)
    (2, 7, 2),  # 9:  Bright Green (S-piece)
    (7, 4, 0),  # 10: Orange (L-piece)
    (7, 1, 1),  # 11: Vivid Red (Z-piece & HUD red labels)
    (6, 6, 5),  # 12: White-Stone Cream (Cathedral walls)
    (4, 5, 6),  # 13: Cool Stone Shadow (Cathedral shade / cyan dome mid)
    (7, 7, 3),  # 14: Pale Gold Highlight (Dome glint)
    (7, 7, 7),  # 15: Pure White (Highlights / text)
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

def bps_box(x, y, w, h):
    """Draw iconic BPS MSX2 cyan/blue double-beveled black box."""
    rect(x, y, w, h, 3)
    rect(x + 1, y + 1, w - 2, h - 2, 4)
    rect(x + 2, y + 2, w - 4, h - 4, 0)

def draw_onion_dome(cx, base_y, rad_x, height, c_main, c_hi, c_sh):
    """Draw a detailed shaded Russian onion dome with spire & cross."""
    # Spire & cross
    for sy in range(base_y - height - 7, base_y - height):
        pset(cx, sy, 5)
    pset(cx - 1, base_y - height - 5, 14)
    pset(cx + 1, base_y - height - 5, 14)
    pset(cx, base_y - height - 6, 15)

    for dy in range(height):
        t = dy / max(1, height - 1)  # 0 at tip, 1 at base
        # Onion curve: narrow pointed tip -> wide bulb at t=0.65 -> tucked base
        if t < 0.35:
            r = rad_x * (t / 0.35) ** 1.3 * 0.75
        else:
            u = (t - 0.35) / 0.65
            r = rad_x * (0.75 + 0.28 * math.sin(u * math.pi * 0.85))
        rx = max(1, int(round(r)))
        yy = base_y - height + dy
        for dx in range(-rx, rx + 1):
            # 3D shading from left-top highlight to right shadow
            nx = dx / max(1, rx)
            if nx < -0.25 and t > 0.2 and t < 0.85:
                col = c_hi
            elif nx > 0.45:
                col = c_sh
            else:
                col = c_main
            pset(cx + dx, yy, col)

def draw_tent_roof(cx, base_y, half_w, height, c1, c2):
    """Draw dark-green Kremlin pyramidal tent tower roof."""
    for dy in range(height):
        t = dy / max(1, height - 1)
        rx = max(0, int(round(half_w * t)))
        yy = base_y - height + dy
        for dx in range(-rx, rx + 1):
            col = c1 if ((dx + dy) & 1) == 0 else c2
            if dx > rx * 0.4:
                col = 2
            pset(cx + dx, yy, col)
    # Golden tip
    for sy in range(base_y - height - 4, base_y - height):
        pset(cx, sy, 5)

def draw_stone_tower(x, y, w, h):
    """Draw textured Russian white-stone cathedral tower with dark arched windows."""
    for yy in range(y, y + h):
        for xx in range(x, x + w):
            # Light from left, cool stone shadow on right
            if xx >= x + w - max(2, w // 3):
                col = 13 if ((xx + yy) & 1) == 0 else 12
            elif xx == x:
                col = 15
            else:
                col = 12 if ((xx * 3 + yy) & 3) != 0 else 13
            pset(xx, yy, col)
    # Horizontal cornice bands
    for band_y in (y, y + h // 2):
        for xx in range(x - 1, x + w + 1):
            pset(xx, band_y, 15 if xx < x + w - 3 else 13)
    # Dark arched windows
    if w >= 8 and h >= 10:
        for wx in range(x + 2, x + w - 3, 4):
            rect(wx, y + 3, 2, 4, 1)
            pset(wx, y + 2, 13)
            if h >= 18:
                rect(wx, y + h // 2 + 3, 2, 4, 1)

def draw_brick_wall(x0, x1, y0, y1):
    """Draw warm golden-ochre dithered Kremlin brick wall with merlons."""
    # Swallowtail merlons along top
    for mx in range(x0, x1 - 3, 6):
        rect(mx, y0 - 3, 4, 3, 7)
        pset(mx, y0 - 3, 5)
        pset(mx + 3, y0 - 3, 5)
        pset(mx + 1, y0 - 3, 1)  # V-notch!
    for yy in range(y0, y1):
        for xx in range(x0, x1):
            if (yy % 4) == 0:
                col = 2 if (xx & 1) else 7
            else:
                col = 5 if ((xx + yy * 2) % 5 == 0) else 7
            pset(xx, yy, col)

def draw_foliage(x0, x1, base_y, max_h, seed=42):
    """Draw lush dark/olive dithered Russian treeline & foreground bushes."""
    rng = random.Random(seed)
    # Undulating treetop silhouette
    heights = []
    cur = max_h // 2
    for xx in range(x0, x1):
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
                col = 2 if rng.random() < 0.75 else 8
            # Occasional warm golden leaf highlight
            if dy > th - 4 and rng.random() < 0.12:
                col = 7
            pset(xx, yy, col)

# 1. Subtle deep royal-blue night sky (already filled with 1)
# Add tiny faint star specks in upper sky
for sx, sy in [(22, 134), (56, 128), (74, 136), (178, 102), (206, 98), (240, 108), (192, 118)]:
    pset(sx, sy, 13)

# 2. LEFT KREMLIN PANORAMA (X = 4..94, Y = 140..207)
# Distant Kremlin brick wall
draw_brick_wall(4, 94, 178, 198)
# White-stone Church (Ivan-the-Great / Annunciation style) on left!
draw_stone_tower(16, 154, 16, 26)
draw_stone_tower(20, 144, 8, 12)
draw_onion_dome(24, 144, 5, 8, 3, 15, 13)  # Cyan/white onion dome!
# Smaller white building to the right of church
draw_stone_tower(46, 166, 26, 14)
draw_onion_dome(54, 166, 4, 6, 5, 14, 7)
draw_onion_dome(66, 166, 3, 5, 3, 15, 13)
# Lush trees behind & in front of left wall
draw_foliage(4, 94, 178, 14, seed=11)
draw_brick_wall(4, 94, 180, 196)
draw_foliage(4, 94, 208, 22, seed=22)

# 3. RIGHT KREMLIN PANORAMA (X = 162..252, Y = 118..207)
# Grand multi-dome Cathedral (Cathedral of the Assumption / St. Basil cluster!)
draw_stone_tower(184, 152, 36, 28)
draw_stone_tower(190, 142, 24, 14)
draw_stone_tower(197, 134, 10, 10)
# 5 clustered golden & cyan onion domes!
draw_onion_dome(202, 134, 6, 10, 5, 14, 7)  # Tall central golden dome!
draw_onion_dome(191, 144, 4, 7, 3, 15, 13)  # Left cyan dome
draw_onion_dome(213, 144, 4, 7, 5, 14, 7)   # Right gold dome
draw_onion_dome(182, 154, 4, 6, 5, 14, 7)   # Far-left gold dome
draw_onion_dome(221, 152, 4, 6, 3, 15, 13)  # Far-right cyan dome
# Corner Kremlin Watchtower (Spasskaya / Vodovzvodnaya) with dark green tent roof!
draw_brick_wall(162, 252, 176, 198)
rect(230, 162, 18, 34, 7)
for yy in range(162, 196):
    for xx in range(230, 248):
        if xx >= 242:
            pset(xx, yy, 2 if ((xx + yy) & 1) else 7)
        elif ((xx + yy * 2) % 5) == 0:
            pset(xx, yy, 5)
# Dark window slits on watchtower
rect(234, 168, 2, 4, 0)
rect(239, 168, 2, 4, 0)
draw_tent_roof(239, 162, 10, 22, 8, 2)
# Foreground Kremlin foliage spanning bottom-right & beneath well!
draw_foliage(162, 252, 208, 24, seed=33)
draw_foliage(92, 164, 208, 17, seed=44)

# 4. OUTER BPS ELECTRIC-CYAN SCREEN FRAME (X=2..253, Y=2..209)
for x in range(2, 254):
    pset(x, 2, 3); pset(x, 3, 4)
    pset(x, 208, 4); pset(x, 209, 3)
for y in range(2, 210):
    pset(2, y, 3); pset(3, y, 4)
    pset(252, y, 4); pset(253, y, 3)

# 5. CENTER PLAYFIELD WELL (Inner black 60x180 @ X=98..157, Y=8..187 for 6x9 16:9-square blocks!)
bps_box(96, 6, 64, 184)

# 6. LEFT COLUMN BPS HUD BOXES (X=12..84)
bps_box(12, 14, 72, 30)   # SCORE box
bps_box(12, 50, 72, 24)   # LINES box
bps_box(12, 80, 72, 24)   # STAGE box
bps_box(12, 110, 72, 22)  # MUSIC / PAUSE hint box

# 7. RIGHT COLUMN BPS NEXT BOXES (X=174..242)
bps_box(176, 14, 64, 18)  # "NEXT" label box
bps_box(176, 38, 64, 52)  # Next piece preview box

# Save visual preview PNG
img = Image.new("RGB", (W, H))
pix = img.load()
for y in range(H):
    for x in range(W):
        pix[x, y] = PAL_RGB[buf[y][x]]
img.save("tools/tetris_bg_preview.png")

# Pack into 4bpp SCREEN 5 bytes (2 pixels per byte: hi nibble = left, lo = right)
raw = bytearray()
for y in range(H):
    for x in range(0, W, 2):
        raw.append((buf[y][x] << 4) | buf[y][x + 1])

# Simple fast RLE encoder:
#   0x00..0x7F -> literal run of (n + 1) bytes (1..128)
#   0x80..0xFF -> repeat next byte ((n & 0x7F) + 3) times (3..130)
#   Terminator: 0x00 followed by? Actually we know exact decoded size = 27136 bytes!
#   Even simpler: terminator byte = 0x80 with 0? No, use 0x00 as EOF!
#   Format:
#     0x00       -> END OF STREAM
#     0x01..0x7F -> literal count (1..127 bytes follow)
#     0x80..0xFF -> repeat count = (hdr & 0x7F) + 2 (2..129 copies of next byte)
rle = bytearray()
i = 0
n = len(raw)
while i < n:
    # Check run length
    run = 1
    while i + run < n and raw[i + run] == raw[i] and run < 129:
        run += 1
    if run >= 3:
        rle.append(0x80 | (run - 2))
        rle.append(raw[i])
        i += run
    else:
        # Gather literals until a run >= 3 or 127 bytes
        lit_start = i
        while i < n and (i - lit_start) < 127:
            r2 = 1
            while i + r2 < n and raw[i + r2] == raw[i] and r2 < 3:
                r2 += 1
            if r2 >= 3:
                break
            i += 1
        lit_len = i - lit_start
        rle.append(lit_len)
        rle.extend(raw[lit_start:i])
rle.append(0x00)  # EOF

with open("asm/video/tetris_bg_rle.inc", "w", encoding="ascii") as f:
    f.write("; Auto-generated by tools/gen_tetris_bg.py\n")
    f.write(f"; 256x212 4bpp SCREEN 5 BPS MSX2 Tetris Kremlin Background\n")
    f.write(f"; Raw: {len(raw)} bytes -> RLE: {len(rle)} bytes\n")
    f.write("TETRIS_BG_RLE:\n")
    for off in range(0, len(rle), 16):
        chunk = rle[off:off + 16]
        f.write("    DB " + ", ".join(f"0x{b:02X}" for b in chunk) + "\n")

print(f"Generated tools/tetris_bg_preview.png and asm/video/tetris_bg_rle.inc ({len(rle)} bytes RLE)")
