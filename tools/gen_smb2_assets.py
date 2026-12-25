#!/usr/bin/env python3
"""
gen_smb2_assets.py - Convert SMB2 (SNES) spritesheets to Yamaha V9938 SCREEN 4 (Graphic 3)
assets for silky-smooth 50 FPS multi-layer parallax scrolling + Mode 2 Big Mario sprites!

SCREEN 4 (256x192, 32x24 tiles of 8x8, 16-color V9938 palette, 2 colors per 8x1 row):
  - Bank 0 (Rows  0.. 7, Y =   0.. 63): Sky + Clouds (0.25x parallax, 4 pre-shifted phases: 0,2,4,6 px)
  - Bank 1 (Rows  8..15, Y =  64..127):
      * Rows  8..11 (Y =  64.. 95): Distant SMB2 Green Hills (0.50x parallax, 4 phases)
      * Rows 12..15 (Y =  96..127): Tall platforms & cherries (1.00x foreground, 4 phases)
  - Bank 2 (Rows 16..23, Y = 128..191): Ground grass/dirt, wavy platforms, pits, red grass (1.00x, 4 phases)
  - Mode 2 Hardware Sprites (16x16, 4 layers top + 4 layers bottom): Big Mario (5 frames)

Generates:
  - asm/video/smb2/smb2_assets.inc
  - scratch/smb2_s4_preview.png (exact V9938 SCREEN 4 visual verification)
"""

import os
from collections import Counter, deque
from PIL import Image

ASSETS_DIR = r"C:\Users\remol\.gemini\antigravity\brain\54100999-c4bb-48d7-831d-4297b3081550\scratch\smb2_assets"
PREVIEW_OUT = r"C:\Users\remol\.gemini\antigravity\brain\54100999-c4bb-48d7-831d-4297b3081550\scratch\smb2_s4_preview.png"
INC_OUT = os.path.join(os.path.dirname(__file__), "..", "asm", "video", "smb2", "smb2_assets.inc")

# 16-color V9938 palette (3-bit R, G, B in 0..7)
V9938_PAL_RGB3 = [
    (4, 6, 7),  #  0: Sky Blue (border & background)
    (0, 0, 0),  #  1: Black (Mario outlines, platform borders)
    (7, 7, 7),  #  2: Pure White (clouds, Mario gloves/eyes)
    (5, 6, 7),  #  3: Cloud Soft Blue-White
    (7, 1, 1),  #  4: Mario Red (cap, shirt, red grass, cherries)
    (4, 0, 0),  #  5: Dark Red (shading)
    (1, 3, 7),  #  6: Mario Blue (overalls)
    (7, 5, 4),  #  7: Mario Skin / Peach
    (7, 6, 1),  #  8: Yellow / Gold (buttons, hill sun highlight)
    (6, 4, 2),  #  9: Light Brown / Dirt
    (3, 2, 1),  # 10: Dark Brown (hair, shoes, dirt shadow)
    (4, 7, 2),  # 11: Bright Lime Green (grass highlight, distant hills light)
    (1, 6, 1),  # 12: Medium Green (grass, wavy platforms, hills mid)
    (0, 4, 1),  # 13: Dark Green (platform waves, hills shade)
    (0, 2, 0),  # 14: Deep Forest Green (platform border/shadow)
    (3, 4, 6),  # 15: Cloud Outline Blue
]
PAL_RGB8 = [tuple(int(round(c * 255 / 7)) for c in rgb) for rgb in V9938_PAL_RGB3]

# Level definition (64 columns x 16px = 1024px = 128 chars wide)
# Format: (ground_type, plat_height, plat_edge, deco)
#   ground_type: 0=pit, 1=mid, 2=left, 3=right
#   plat_height: 0..3 (height 3 => Y = 160 - 48 = 112, fits inside Y=96..191 cleanly!)
#   plat_edge  : 0=mid, 1=left, 2=right
#   deco       : 0=none, 1=red grass tuft, 2=cherry
GND_PIT, GND_MID, GND_L, GND_R = 0, 1, 2, 3
PLAT_M, PLAT_L, PLAT_R = 0, 1, 2
DECO_NONE, DECO_GRASS, DECO_CHERRY = 0, 1, 2

GROUND_Y = 160  # Ground grass top at Y=160 (rows 20-21), dirt at Y=176 (rows 22-23)

LEVEL_64 = [
    # 0..7: Opening flat meadow
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 0
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 1
    (GND_MID, 0, PLAT_M, DECO_GRASS),  # 2
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 3
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 4
    (GND_MID, 0, PLAT_M, DECO_GRASS),  # 5
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 6
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 7
    # 8..11: Step 1 green hill (h=1 -> Y=144)
    (GND_MID, 1, PLAT_L, DECO_NONE),   # 8
    (GND_MID, 1, PLAT_M, DECO_GRASS),  # 9
    (GND_MID, 1, PLAT_M, DECO_NONE),   # 10
    (GND_MID, 1, PLAT_R, DECO_NONE),   # 11
    # 12..15: Step 2 green hill (h=2 -> Y=128)
    (GND_MID, 2, PLAT_L, DECO_NONE),   # 12
    (GND_MID, 2, PLAT_M, DECO_CHERRY), # 13
    (GND_MID, 2, PLAT_M, DECO_NONE),   # 14
    (GND_MID, 2, PLAT_R, DECO_NONE),   # 15
    # 16..18: Run-up to Pit 1
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 16
    (GND_MID, 0, PLAT_M, DECO_GRASS),  # 17
    (GND_R,   0, PLAT_M, DECO_NONE),   # 18
    # 19..20: Pit 1 (32px)
    (GND_PIT, 0, PLAT_M, DECO_CHERRY), # 19
    (GND_PIT, 0, PLAT_M, DECO_NONE),   # 20
    # 21..25: Landing meadow
    (GND_L,   0, PLAT_M, DECO_NONE),   # 21
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 22
    (GND_MID, 0, PLAT_M, DECO_GRASS),  # 23
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 24
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 25
    # 26..29: Tall green hill (h=3 -> Y=112)
    (GND_MID, 3, PLAT_L, DECO_NONE),   # 26
    (GND_MID, 3, PLAT_M, DECO_GRASS),  # 27
    (GND_MID, 3, PLAT_M, DECO_NONE),   # 28
    (GND_MID, 3, PLAT_R, DECO_NONE),   # 29
    # 30..31: Valley
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 30
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 31
    # 32..34: Medium hill (h=2 -> Y=128)
    (GND_MID, 2, PLAT_L, DECO_NONE),   # 32
    (GND_MID, 2, PLAT_M, DECO_CHERRY), # 33
    (GND_MID, 2, PLAT_R, DECO_NONE),   # 34
    # 35..38: Tall summit hill (h=3 -> Y=112)
    (GND_MID, 3, PLAT_L, DECO_NONE),   # 35
    (GND_MID, 3, PLAT_M, DECO_GRASS),  # 36
    (GND_MID, 3, PLAT_M, DECO_CHERRY), # 37
    (GND_MID, 3, PLAT_R, DECO_NONE),   # 38
    # 39..42: Step-down hill (h=2 -> Y=128)
    (GND_MID, 2, PLAT_L, DECO_NONE),   # 39
    (GND_MID, 2, PLAT_M, DECO_NONE),   # 40
    (GND_MID, 2, PLAT_M, DECO_GRASS),  # 41
    (GND_MID, 2, PLAT_R, DECO_NONE),   # 42
    # 43..47: Flat sprint before wide pit
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 43
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 44
    (GND_MID, 0, PLAT_M, DECO_GRASS),  # 45
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 46
    (GND_R,   0, PLAT_M, DECO_NONE),   # 47
    # 48..50: Wide Pit 2 (48px)
    (GND_PIT, 0, PLAT_M, DECO_NONE),   # 48
    (GND_PIT, 0, PLAT_M, DECO_CHERRY), # 49
    (GND_PIT, 0, PLAT_M, DECO_NONE),   # 50
    # 51..54: Raised landing step (h=1 -> Y=144)
    (GND_L,   1, PLAT_L, DECO_NONE),   # 51
    (GND_MID, 1, PLAT_M, DECO_NONE),   # 52
    (GND_MID, 1, PLAT_M, DECO_GRASS),  # 53
    (GND_MID, 1, PLAT_R, DECO_NONE),   # 54
    # 55..58: Final tall hill (h=3 -> Y=112)
    (GND_MID, 3, PLAT_L, DECO_NONE),   # 55
    (GND_MID, 3, PLAT_M, DECO_CHERRY), # 56
    (GND_MID, 3, PLAT_M, DECO_NONE),   # 57
    (GND_MID, 3, PLAT_R, DECO_NONE),   # 58
    # 59..63: Smooth meadow back to Col 0
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 59
    (GND_MID, 0, PLAT_M, DECO_GRASS),  # 60
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 61
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 62
    (GND_MID, 0, PLAT_M, DECO_NONE),   # 63
]


def nearest_color(rgb, allowed=None):
    r, g, b = rgb
    best_i = 0
    best_d = 10**12
    indices = allowed if allowed is not None else range(len(PAL_RGB8))
    for i in indices:
        pr, pg, pb = PAL_RGB8[i]
        dr, dg, db = r - pr, g - pg, b - pb
        d = dr * dr * 2 + dg * dg * 4 + db * db * 2
        if d < best_d:
            best_d = d
            best_i = i
    return best_i


def extract_mario_frame(im, x0, x1, y0, y1):
    bg = im.getpixel((0, 0))
    w, h = x1 - x0, y1 - y0
    pw, ph = w + 2, h + 2
    padded = [[bg] * pw for _ in range(ph)]
    for y in range(h):
        for x in range(w):
            padded[y + 1][x + 1] = im.getpixel((x0 + x, y0 + y))
    trans = [[False] * pw for _ in range(ph)]
    q = deque([(0, 0)])
    trans[0][0] = True
    while q:
        cx, cy = q.popleft()
        for nx, ny in ((cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)):
            if 0 <= nx < pw and 0 <= ny < ph and not trans[ny][nx]:
                if padded[ny][nx] == bg:
                    trans[ny][nx] = True
                    q.append((nx, ny))
    grid = [[0] * 16 for _ in range(32)]
    ox = (16 - w) // 2
    oy = 32 - h
    mario_allowed = [1, 2, 4, 5, 6, 7, 8, 9, 10]
    for y in range(h):
        for x in range(w):
            if not trans[y + 1][x + 1]:
                grid[oy + y][ox + x] = nearest_color(padded[y + 1][x + 1], mario_allowed)
    return grid


def decompose_sprite_16x16_mode2(block16, max_layers=4):
    layers_pat = [bytearray(32) for _ in range(max_layers)]
    layers_col = [bytearray(16) for _ in range(max_layers)]
    for y in range(16):
        row = block16[y]
        counts = Counter(c for c in row if c != 0)
        if not counts:
            continue
        top_cols = [c for c, _ in counts.most_common(max_layers)]
        mapped = [0 if c == 0 else (c if c in top_cols else nearest_color(PAL_RGB8[c], top_cols)) for c in row]
        for li, col in enumerate(top_cols):
            layers_col[li][y] = col
            lb, rb = 0, 0
            for x in range(8):
                if mapped[x] == col:
                    lb |= (0x80 >> x)
                if mapped[8 + x] == col:
                    rb |= (0x80 >> x)
            layers_pat[li][y] = lb
            layers_pat[li][16 + y] = rb
    return layers_pat, layers_col


def extract_tile(im, row, col, transparent_colors=()):
    x0 = 19 + col * 17
    y0 = 1 + row * 17
    grid = [[0] * 16 for _ in range(16)]
    for y in range(16):
        for x in range(16):
            rgb = im.getpixel((x0 + x, y0 + y))
            if rgb in transparent_colors:
                grid[y][x] = 0
            else:
                grid[y][x] = nearest_color(rgb, range(1, 16))
    return grid


def encode_block_8x8_s4(grid, bx, by):
    """Convert an 8x8 indexed block to V9938 SCREEN 4 (8B pattern, 8B color).
    Each 8-pixel row picks the 2 best colors (fg, bg) minimizing perceptual error.
    """
    pat = bytearray(8)
    col = bytearray(8)
    for y in range(8):
        row = [grid[by + y][bx + x] for x in range(8)]
        uniq = list(dict.fromkeys(row))
        if len(uniq) == 1:
            fg, bg = uniq[0], uniq[0]
            bits = 0x00
        elif len(uniq) == 2:
            # Canonical ordering so identical patterns deduplicate maximally!
            bg, fg = sorted(uniq)
            bits = 0
            for x, c in enumerate(row):
                if c == fg:
                    bits |= (0x80 >> x)
        else:
            # Find the pair (bg, fg) minimizing total perceptual squared error
            best_pair = (uniq[0], uniq[1])
            best_err = 10**12
            for i in range(len(uniq)):
                for j in range(i + 1, len(uniq)):
                    c0, c1 = sorted((uniq[i], uniq[j]))
                    err = 0
                    for c in row:
                        if c == c0 or c == c1:
                            continue
                        r, g, b = PAL_RGB8[c]
                        r0, g0, b0 = PAL_RGB8[c0]
                        r1, g1, b1 = PAL_RGB8[c1]
                        d0 = (r - r0)**2 * 2 + (g - g0)**2 * 4 + (b - b0)**2 * 2
                        d1 = (r - r1)**2 * 2 + (g - g1)**2 * 4 + (b - b1)**2 * 2
                        err += min(d0, d1)
                    if err < best_err:
                        best_err = err
                        best_pair = (c0, c1)
            bg, fg = best_pair
            bits = 0
            for x, c in enumerate(row):
                if c == fg:
                    bits |= (0x80 >> x)
                elif c != bg:
                    r, g, b = PAL_RGB8[c]
                    r0, g0, b0 = PAL_RGB8[bg]
                    r1, g1, b1 = PAL_RGB8[fg]
                    d0 = (r - r0)**2 * 2 + (g - g0)**2 * 4 + (b - b0)**2 * 2
                    d1 = (r - r1)**2 * 2 + (g - g1)**2 * 4 + (b - b1)**2 * 2
                    if d1 < d0:
                        bits |= (0x80 >> x)
        pat[y] = bits
        col[y] = ((fg & 0x0F) << 4) | (bg & 0x0F)
    return (bytes(pat), bytes(col))


def block_distance(b1, b2):
    """Perceptual RGB distance between two encoded 8x8 SCREEN 4 blocks."""
    p1, c1 = b1
    p2, c2 = b2
    err = 0
    for y in range(8):
        fg1, bg1 = c1[y] >> 4, c1[y] & 0x0F
        fg2, bg2 = c2[y] >> 4, c2[y] & 0x0F
        m1, m2 = p1[y], p2[y]
        for x in range(8):
            bit = 0x80 >> x
            i1 = fg1 if (m1 & bit) else bg1
            i2 = fg2 if (m2 & bit) else bg2
            if i1 != i2:
                r1, g1, bl1 = PAL_RGB8[i1]
                r2, g2, bl2 = PAL_RGB8[i2]
                err += (r1 - r2)**2 * 2 + (g1 - g2)**2 * 4 + (bl1 - bl2)**2 * 2
    return err


def quantize_bank(blocks_list, max_patterns=256):
    """Deduplicate a list of encoded 8x8 blocks to at most max_patterns.
    If unique count > max_patterns, greedily map least-frequent blocks to closest kept block.
    Returns (kept_blocks, index_map_for_each_input).
    """
    counts = Counter(blocks_list)
    unique = [b for b, _ in counts.most_common()]
    if len(unique) <= max_patterns:
        b2i = {b: i for i, b in enumerate(unique)}
        return unique, [b2i[b] for b in blocks_list], len(unique)

    kept = unique[:max_patterns]
    b2i = {b: i for i, b in enumerate(kept)}
    remap = {}
    for b in unique[max_patterns:]:
        best_i = 0
        best_d = 10**12
        for i, kb in enumerate(kept):
            d = block_distance(b, kb)
            if d < best_d:
                best_d = d
                best_i = i
        remap[b] = best_i
    indices = [b2i[b] if b in b2i else remap[b] for b in blocks_list]
    return kept, indices, len(unique)


def rle_encode(data):
    """PackBits RLE: 0x00=end, 0x01..0x7F=N literals, 0x81..0xFF=repeat (N-0x80+1)."""
    out = bytearray()
    i, n = 0, len(data)
    while i < n:
        run = 1
        while i + run < n and data[i + run] == data[i] and run < 128:
            run += 1
        if run >= 3:
            out.append(0x80 + (run - 1))
            out.append(data[i])
            i += run
        else:
            start = i
            lit = 0
            while i < n and lit < 127:
                if i + 2 < n and data[i] == data[i + 1] == data[i + 2]:
                    break
                i += 1
                lit += 1
            out.append(lit)
            out.extend(data[start:start + lit])
    out.append(0x00)
    return out


def format_db(label, data, cols=16):
    lines = [f"{label}:"]
    for i in range(0, len(data), cols):
        chunk = data[i:i + cols]
        lines.append("    DB " + ", ".join(f"0x{b:02X}" for b in chunk))
    return "\n".join(lines)


def shift_grid_x(grid, dx):
    w = len(grid[0])
    return [[row[(x + dx) % w] for x in range(w)] for row in grid]


def main():
    mario_im = Image.open(os.path.join(ASSETS_DIR, "mario.png")).convert("RGB")
    tiles_im = Image.open(os.path.join(ASSETS_DIR, "tiles.png")).convert("RGB")
    bg_im = Image.open(os.path.join(ASSETS_DIR, "bg-1-1.png")).convert("RGB")
    hills_im = Image.open(os.path.join(ASSETS_DIR, "bg-hills.png")).convert("RGB")

    # --- 1. Mario 5 frames -> 40 Mode 2 sprites (16x16) ---
    mario_boxes = [
        ("STAND",  7,  22,  9, 36),
        ("RUN1",   25, 41, 10, 36),
        ("RUN2",   44, 60,  9, 36),
        ("CROUCH", 63, 79,  9, 36),
        ("JUMP",   82, 98,  9, 36),
    ]
    all_mario_pats = bytearray()
    all_mario_cols = bytearray()
    for _, x0, x1, y0, y1 in mario_boxes:
        g = extract_mario_frame(mario_im, x0, x1, y0, y1)
        tp, tc = decompose_sprite_16x16_mode2(g[0:16], 4)
        bp, bc = decompose_sprite_16x16_mode2(g[16:32], 4)
        for p in tp + bp:
            all_mario_pats.extend(p)
        for c in tc + bc:
            all_mario_cols.extend(c)

    # --- 2. Bank 0: Sky + Clouds (128x64 seamless -> 16 cols x 8 rows x 4 phases) ---
    # Sample the big iconic cloud from bg-1-1.png scaled/cropped to a clean 128x64 seamless loop!
    sky_rgb = bg_im.getpixel((270, 235))
    cloud_crop = bg_im.crop((267 + 270, 278, 267 + 270 + 256, 278 + 112))
    # Resize 256x112 -> 128x56 with NEAREST or crop cleanly? Crop 256x64 at 1:1 looks super crisp!
    # Let's check 256x64 (32 cols x 8 rows) - many tiles are solid sky or solid white!
    clouds_grid = [[0] * 256 for _ in range(64)]
    for y in range(64):
        for x in range(256):
            rgb = bg_im.getpixel((267 + 270 + x, 278 + y))
            if rgb == sky_rgb:
                clouds_grid[y][x] = 0
            else:
                lum = rgb[0] * 3 + rgb[1] * 6 + rgb[2]
                if lum >= 1750:
                    clouds_grid[y][x] = 2   # Pure white cloud body (no dark blue patch!)
                else:
                    clouds_grid[y][x] = 15  # Crisp 1px blue outline only
    # Close bottom edge of big cloud cleanly with outline + sky row
    for x in range(256):
        if clouds_grid[61][x] != 0:
            clouds_grid[62][x] = 15
        else:
            clouds_grid[62][x] = 0
        clouds_grid[63][x] = 0

    # --- 3. Bank 1 top (Rows 8..11, Y=64..95): Distant SMB2 Green Hills (256x32 seamless!) ---
    # bg-hills.png bottom half (y=135..268) has green hills on black bg, 768px wide (= 3x256).
    # Find the green hills peak y in bg-hills.png
    hill_black = hills_im.getpixel((0, 140))
    hill_top = next(y for y in range(135, 269) if any(hills_im.getpixel((x, y)) != hill_black for x in range(256)))
    hill_allowed = [8, 11, 12, 13, 14]
    hills_grid = [[0] * 256 for _ in range(32)]
    # Scale the 64px-tall hills nicely into 32px height (or take top 32px of peaks + gentle slopes)
    hills_strip = hills_im.crop((0, hill_top - 4, 512, 268)).resize((256, 32), Image.NEAREST)
    for y in range(32):
        for x in range(256):
            rgb = hills_strip.getpixel((x, y))
            if rgb[0] < 10 and rgb[1] < 10 and rgb[2] < 10:
                hills_grid[y][x] = 0
            else:
                hills_grid[y][x] = nearest_color(rgb, hill_allowed)

    # --- 4. Foreground World 1-1 Level Strip (1024 x 96 -> Y=96..191, Rows 12..23) ---
    cyan1 = tiles_im.getpixel((19 + 8 * 17, 1 + 22 * 17))
    cyan2 = tiles_im.getpixel((19 + 3 * 17, 1 + 2 * 17))
    tile_trans = {cyan1, cyan2, (0, 255, 255), (0, 248, 248)}

    tile_specs = {
        1:  (0, 0, False),   # grass top L
        2:  (0, 1, False),   # grass top M
        3:  (0, 2, False),   # grass top R
        4:  (1, 0, False),   # dirt L
        5:  (1, 1, False),   # dirt M
        6:  (1, 2, False),   # dirt R
        7:  (2, 3, True),    # green plat top L
        8:  (2, 4, False),   # green plat top M
        9:  (2, 5, True),    # green plat top R
        10: (3, 3, False),   # green plat body L
        11: (3, 4, False),   # green plat body M
        12: (3, 5, False),   # green plat body R
        14: (22, 8, True),   # red grass tuft
        15: (22, 15, True),  # cherry
    }
    tiles = {tid: extract_tile(tiles_im, r, c, tile_trans if tr else set()) for tid, (r, c, tr) in tile_specs.items()}

    # Clean up red grass (14) and cherry (15) to be 2-color-per-row friendly on sky blue!
    for y in range(16):
        for x in range(16):
            if tiles[14][y][x] != 0:
                tiles[14][y][x] = 4 if tiles[14][y][x] in (4, 7, 8, 9, 11) else 5
            if tiles[15][y][x] != 0:
                # Stem in top half = dark brown (10), berry body = bright red (4)
                if y < 7:
                    tiles[15][y][x] = 10
                else:
                    tiles[15][y][x] = 4 if tiles[15][y][x] != 1 else 1

    # Render full 1024x96 foreground strip (local y=0 corresponds to screen Y=96)
    fg_grid = [[0] * 1024 for _ in range(96)]

    def draw_tile(tid, dx, sy, transp=False):
        ly0 = sy - 96
        tg = tiles[tid]
        for ty in range(16):
            ly = ly0 + ty
            if 0 <= ly < 96:
                for tx in range(16):
                    c = tg[ty][tx]
                    if not transp or c != 0:
                        fg_grid[ly][(dx + tx) % 1024] = c

    # Fill distant grass base at bottom of hills (Y=96..159)? Keep sky blue (0) so hills sit cleanly on horizon!
    # Wait: put subtle distant green bushes at Y=96..103? No, hills end at Y=95 in green, so let's make Y=96..159
    # have a clean 16px bush horizon? Actually if Y=95 is bottom of hills (green), Y=96 being sky would cut hills!
    # SOLUTION: Put distant hills in Y=64..95 with a flat base or put distant hills sitting on Y=96..111?
    # Even better: put clouds in Y=0..63 (Rows 0..7), distant hills in Y=64..95 (Rows 8..11) floating above
    # a 1-row distant treeline or directly meeting the foreground meadow?
    # Let's check: in SMB2 World 1-1, the green hills sit on a flat green horizon band! If hills_grid ends
    # with medium green (12) at y=31, and foreground rows 12..19 (Y=96..159) start with sky? No, that would cut!
    # Instead, let's place the **SMB2 Palm Tops / Distant Clouds** or **Floating Hills** — OR even simpler:
    # Put the **distant hills** at Y=80..95? No, hills always sit at the bottom!
    # Put **2 layers of Clouds** in Bank 0 + top of Bank 1 (Rows 0..7 = high clouds 0.25x, Rows 8..11 = low clouds/distant peaks 0.50x that fade/sit on a clean green ridge, OR **Row 8..11 = small white clouds 0.50x** and **green hills/bushes** as part of the foreground Y=96..159)!
    # WAIT A SECOND! Look at bg-hills.png: if hills are at Y=64..95 and we draw a dark-green meadow strip behind Y=96..159,
    # then every platform and pit looks like it's in front of lush hills — EXCEPT pits need blue sky!
    # No, in SMB2 1-1, the clouds are in the sky (Rows 0..11, Y=0..95) with 2 parallax speeds:
    #   - Rows 0..7 (Y=0..63): Large high clouds (0.25x parallax!)
    #   - Rows 8..11 (Y=64..95): Distant smaller clouds + mountain peaks? Wait: if hills sit at Y=64..95 with a clean
    #     cloud-bank / mist base at y=31 (sky blue underneath), OR **SMB2 floating cloud layer** at Y=64..95,
    #     let's make Rows 8..11 a second **mid-sky cloud layer (0.50x parallax)** AND put the **green hills** smoothly
    #     rising from the ground behind the foreground, OR keep the iconic green hills in Rows 8..11 with a crisp horizon line!
    # Wait: the user specifically asked: "scrolling différentiel du ciel si possible" -> 2-layer differential sky!
    # Let's make:
    #   - Rows  0.. 7 (Y= 0..63): High big SMB2 clouds (scroll 0.25x)
    #   - Rows  8..11 (Y=64..95): Mid-layer distant SMB2 clouds & tiny distant hills? Let's use the real lower SMB2
    #     clouds from bg-1-1.png (0.50x parallax) -> 100% seamless sky blue above AND below, ZERO horizon seam!
    mid_clouds_grid = [[0] * 256 for _ in range(32)]
    # Extract distinct puffy lower clouds from bg-1-1.png (left cloud at x=267+0..256, y=296..328)
    for y in range(32):
        for x in range(256):
            # Take smaller fluffy clouds from bg-1-1.png x=267+10..266, y=288..320 (shifted for variety)
            rgb = bg_im.getpixel((267 + ((x + 80) % 256), 288 + y))
            if rgb == sky_rgb:
                mid_clouds_grid[y][x] = 0
            else:
                lum = rgb[0] * 3 + rgb[1] * 6 + rgb[2]
                mid_clouds_grid[y][x] = 3 if lum >= 2100 else 15
    # Gently round off bottom edge (y=30..31) to sky/outline so mid-clouds float naturally in the sky!
    for x in range(256):
        if mid_clouds_grid[29][x] != 0:
            mid_clouds_grid[30][x] = 15
        else:
            mid_clouds_grid[30][x] = 0
        mid_clouds_grid[31][x] = 0

    # Draw level tiles onto fg_grid (1024 x 96, screen Y=96..191)
    for col, (gnd, ph, pedge, deco) in enumerate(LEVEL_64):
        dx = col * 16
        # Ground at Y=160 (grass) and Y=176 (dirt)
        if gnd != GND_PIT:
            gt = 1 if gnd == GND_L else (3 if gnd == GND_R else 2)
            dt = 4 if gnd == GND_L else (6 if gnd == GND_R else 5)
            draw_tile(gt, dx, 160)
            draw_tile(dt, dx, 176)
        # Green wavy platform (height 1..3 above Y=160)
        top_y = 160
        if ph > 0:
            top_y = 160 - ph * 16
            top_tid = 7 if pedge == PLAT_L else (9 if pedge == PLAT_R else 8)
            bod_tid = 10 if pedge == PLAT_L else (12 if pedge == PLAT_R else 11)
            draw_tile(top_tid, dx, top_y, transp=(pedge != PLAT_M))
            for k in range(1, ph):
                draw_tile(bod_tid, dx, top_y + k * 16)
        # Decorations (red grass on surface, cherry floating)
        if deco == DECO_GRASS:
            draw_tile(14, dx, top_y - 16, transp=True)
        elif deco == DECO_CHERRY:
            cy = 112 if gnd == GND_PIT else max(96, top_y - 32)
            draw_tile(15, dx, cy, transp=True)

    # --- 5. Encode & Deduplicate the 3 V9938 SCREEN 4 Pattern Banks (4 phases: 0,2,4,6 px) ---
    # Bank 0: Clouds (Rows 0..7, 32 cols x 8 rows x 4 phases)
    b0_raw = []
    for phase in range(4):
        sg = shift_grid_x(clouds_grid, phase * 2)
        for r in range(8):
            for c in range(32):
                b0_raw.append(encode_block_8x8_s4(sg, c * 8, r * 8))
    b0_pats, b0_map, b0_uniq = quantize_bank(b0_raw, 256)

    # Bank 1: Rows 8..11 (Mid-clouds, 32 cols x 4 rows x 4 phases) + Rows 12..15 (FG top, 128 cols x 4 rows x 4 phases)
    b1_raw = []
    for phase in range(4):
        sg = shift_grid_x(mid_clouds_grid, phase * 2)
        for r in range(4):
            for c in range(32):
                b1_raw.append(encode_block_8x8_s4(sg, c * 8, r * 8))
    mid_cloud_count = len(b1_raw)  # 4 * 4 * 32 = 512
    for phase in range(4):
        sg = shift_grid_x(fg_grid, phase * 2)
        for r in range(4):
            for c in range(128):
                b1_raw.append(encode_block_8x8_s4(sg, c * 8, r * 8))
    b1_pats, b1_all_map, b1_uniq = quantize_bank(b1_raw, 256)
    b1_mid_map = b1_all_map[:mid_cloud_count]
    b1_fg_top_map = b1_all_map[mid_cloud_count:]

    # Bank 2: Rows 16..23 (FG bottom, 128 cols x 8 rows x 4 phases)
    b2_raw = []
    for phase in range(4):
        sg = shift_grid_x(fg_grid, phase * 2)
        for r in range(4, 12):
            for c in range(128):
                b2_raw.append(encode_block_8x8_s4(sg, c * 8, r * 8))
    b2_pats, b2_fg_bot_map, b2_uniq = quantize_bank(b2_raw, 256)

    print(f"SCREEN 4 Pattern counts (limit 256/bank):")
    print(f"  Bank 0 (High Clouds)      : {len(b0_pats)} used (unique before clamp: {b0_uniq})")
    print(f"  Bank 1 (Mid Clouds+FG top): {len(b1_pats)} used (unique before clamp: {b1_uniq})")
    print(f"  Bank 2 (FG Ground+Plats)  : {len(b2_pats)} used (unique before clamp: {b2_uniq})")

    # Pack Pattern Generator & Color Tables (pad each bank to 256*8 = 2048 bytes, then RLE compress!)
    def pack_bank_tables(pats):
        pg = bytearray(2048)
        ct = bytearray(2048)
        for i, (p, c) in enumerate(pats):
            pg[i * 8:(i + 1) * 8] = p
            ct[i * 8:(i + 1) * 8] = c
        return rle_encode(pg), rle_encode(ct)

    b0_pg_rle, b0_ct_rle = pack_bank_tables(b0_pats)
    b1_pg_rle, b1_ct_rle = pack_bank_tables(b1_pats)
    b2_pg_rle, b2_ct_rle = pack_bank_tables(b2_pats)

    # Maps:
    #  - MAP_SKY_HI : 4 phases x 8 rows x 32 cols = 1024 bytes (direct RAM lookup!)
    #  - MAP_SKY_MID: 4 phases x 4 rows x 32 cols =  512 bytes (direct RAM lookup!)
    #  - MAP_FG     : 4 phases x 12 rows x 128 cols = 6144 bytes (direct RAM lookup! Super fast!)
    map_fg = bytearray()
    for phase in range(4):
        # Rows 0..3 (screen rows 12..15, Bank 1)
        off1 = phase * 4 * 128
        map_fg.extend(b1_fg_top_map[off1:off1 + 4 * 128])
        # Rows 4..11 (screen rows 16..23, Bank 2)
        off2 = phase * 8 * 128
        map_fg.extend(b2_fg_bot_map[off2:off2 + 8 * 128])

    # Surface Y table (64 bytes, 1 per 16px column: 112..160 or 208=pit)
    surface_y_tab = bytearray()
    for gnd, ph, _, _ in LEVEL_64:
        if ph > 0:
            surface_y_tab.append(GROUND_Y - ph * 16)
        elif gnd != GND_PIT:
            surface_y_tab.append(GROUND_Y)
        else:
            surface_y_tab.append(208)

    # --- 6. Write asm/video/smb2/smb2_assets.inc ---
    os.makedirs(os.path.dirname(INC_OUT), exist_ok=True)
    pal_bytes = bytearray()
    for r, g, b in V9938_PAL_RGB3:
        pal_bytes.append(((r & 7) << 4) | (b & 7))
        pal_bytes.append(g & 7)

    # Compress MAP_FG (6144 B -> ~1.3 KB RLE) to unpack into RAM Page 2 (0x8000) at startup!
    map_fg_rle = rle_encode(map_fg)

    with open(INC_OUT, "w", encoding="ascii") as f:
        f.write("; ==============================================================================\n")
        f.write("; smb2_assets.inc - Auto-generated SCREEN 4 (Graphic 3) 50 FPS Assets\n")
        f.write("; ==============================================================================\n\n")
        f.write(format_db("SMB2_PALETTE", pal_bytes) + "\n\n")
        f.write(format_db("SMB2_MARIO_PATS", all_mario_pats) + "\n\n")
        f.write(format_db("SMB2_MARIO_COLS", all_mario_cols) + "\n\n")
        f.write(format_db("LEVEL_SURFACE_Y", surface_y_tab) + "\n\n")
        f.write(format_db("B0_PG_RLE", b0_pg_rle) + "\n\n")
        f.write(format_db("B0_CT_RLE", b0_ct_rle) + "\n\n")
        f.write(format_db("B1_PG_RLE", b1_pg_rle) + "\n\n")
        f.write(format_db("B1_CT_RLE", b1_ct_rle) + "\n\n")
        f.write(format_db("B2_PG_RLE", b2_pg_rle) + "\n\n")
        f.write(format_db("B2_CT_RLE", b2_ct_rle) + "\n\n")
        f.write("; Direct-lookup Sky Tilemaps:\n")
        f.write("; MAP_SKY_HI : 4 phases x 8 rows x 32 cols = 1024 bytes\n")
        f.write(format_db("MAP_SKY_HI", bytes(b0_map)) + "\n\n")
        f.write("; MAP_SKY_MID: 4 phases x 4 rows x 32 cols = 512 bytes\n")
        f.write(format_db("MAP_SKY_MID", bytes(b1_mid_map)) + "\n\n")
        f.write(f"; MAP_FG_RLE : RLE-compressed 4 phases x 12 rows x 128 cols ({len(map_fg_rle)} B, raw 6144 B -> RAM 0x8000)\n")
        f.write(format_db("MAP_FG_RLE", map_fg_rle) + "\n")

    total = (len(pal_bytes) + len(all_mario_pats) + len(all_mario_cols) + len(surface_y_tab)
             + len(b0_pg_rle) + len(b0_ct_rle) + len(b1_pg_rle) + len(b1_ct_rle)
             + len(b2_pg_rle) + len(b2_ct_rle) + len(b0_map) + len(b1_mid_map) + len(map_fg_rle))
    print(f"Generated {INC_OUT} (total asset bytes: {total}, MAP_FG_RLE: {len(map_fg_rle)} B)")

    # --- 7. Render exact 256x192 V9938 SCREEN 4 preview ---
    prev = Image.new("RGB", (256, 192), PAL_RGB8[0])
    px = prev.load()

    def draw_s4_char(bank_pats, pid, cx, cy):
        pat, col = bank_pats[pid]
        for y in range(8):
            fg, bg = col[y] >> 4, col[y] & 0x0F
            m = pat[y]
            for x in range(8):
                px[cx * 8 + x, cy * 8 + y] = PAL_RGB8[fg if (m & (0x80 >> x)) else bg]

    # Sample scroll position showing hills + cherry + red grass (col 24 = char 48, phase 1)
    for r in range(8):
        for c in range(32):
            draw_s4_char(b0_pats, b0_map[r * 32 + c], c, r)
    for r in range(4):
        for c in range(32):
            draw_s4_char(b1_pats, b1_mid_map[r * 32 + c], c, 8 + r)
    fg_char_off = 48  # Col 24
    for r in range(4):
        for c in range(32):
            pid = map_fg[r * 128 + ((fg_char_off + c) & 127)]
            draw_s4_char(b1_pats, pid, c, 12 + r)
    for r in range(8):
        for c in range(32):
            pid = map_fg[(4 + r) * 128 + ((fg_char_off + c) & 127)]
            draw_s4_char(b2_pats, pid, c, 16 + r)

    # Draw Mario jumping over the tall hill
    mx, my, idx = 64, 96, 4
    base_s = idx * 8
    for part, py_off in ((0, 0), (4, 16)):
        for y in range(16):
            for x in range(16):
                for layer in range(4):
                    s_idx = base_s + part + layer
                    pat_off = s_idx * 32 + (y if x < 8 else 16 + y)
                    if all_mario_pats[pat_off] & (0x80 >> (x & 7)):
                        col = all_mario_cols[s_idx * 16 + y] & 0x0F
                        px[mx + x, my + py_off + y] = PAL_RGB8[col]
                        break

    prev.resize((512, 384), Image.NEAREST).save(PREVIEW_OUT)
    print(f"Saved SCREEN 4 preview to {PREVIEW_OUT}")


if __name__ == "__main__":
    main()
