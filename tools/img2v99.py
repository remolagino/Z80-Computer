#!/usr/bin/env python3
"""
img2v99.py - Convert PNG/JPG/BMP/GIF images to Z80 V9938 .V99 format
Supports:
  - Mode 8 (SCREEN 8): 256x212, 256 direct RGB colors (GGGRRRBB), 54,310 bytes
  - Mode 7 (SCREEN 7): 512x212, 16 optimal colors (from 512-color palette), 54,310 bytes
  - Mode 5 (SCREEN 5): 256x212, 16 optimal colors (from 512-color palette), 27,174 bytes

Uses Floyd-Steinberg error-diffusion dithering for photographic quality.

Examples:
    python tools/img2v99.py photo.jpg                     # -> photo.v99 (Mode 8, 256 colors)
    python tools/img2v99.py art.png --mode 7              # -> art.v99 (Mode 7, 512x212 16 colors)
    python tools/img2v99.py photo.jpg --fill -o out.v99   # Crop-to-fill instead of letterbox
"""

import argparse
import sys
from pathlib import Path

try:
    from PIL import Image, ImageOps
except ImportError:
    sys.exit("Error: Pillow is required. Install it with: pip install pillow")


# Exact 3-bit (0..7 -> 0..255) and 2-bit (0..3 -> 0..255) V9938 DAC levels
LUT3 = [round(i * 255 / 7) for i in range(8)]
LUT2 = [round(i * 255 / 3) for i in range(4)]


def fit_image(img: Image.Image, target_w: int, target_h: int, fill: bool, par_x: float = 1.0) -> Image.Image:
    """Resize image to (target_w, target_h) respecting display aspect ratio."""
    img = img.convert("RGB")
    # Effective display width in square pixels is target_w / par_x (e.g. 512/2 = 256 for SCREEN 7)
    disp_w = int(round(target_w / par_x))
    disp_h = target_h

    if fill:
        fitted = ImageOps.fit(img, (disp_w, disp_h), method=Image.Resampling.LANCZOS)
    else:
        fitted = ImageOps.pad(img, (disp_w, disp_h), method=Image.Resampling.LANCZOS, color=(0, 0, 0))

    if disp_w != target_w:
        fitted = fitted.resize((target_w, target_h), resample=Image.Resampling.LANCZOS)
    return fitted


def convert_mode8(img: Image.Image, dither: bool = True) -> tuple[bytes, bytes]:
    """Convert RGB image (256x212) to V9938 SCREEN 8 GGGRRRBB with Floyd-Steinberg dithering."""
    w, h = img.size
    px = img.load()
    # Floating-point RGB buffer for error diffusion
    buf = [[[float(px[x, y][c]) for c in range(3)] for x in range(w)] for y in range(h)]
    out = bytearray(w * h)

    for y in range(h):
        row = buf[y]
        for x in range(w):
            r = max(0.0, min(255.0, row[x][0]))
            g = max(0.0, min(255.0, row[x][1]))
            b = max(0.0, min(255.0, row[x][2]))

            r3 = int(round(r * 7.0 / 255.0))
            g3 = int(round(g * 7.0 / 255.0))
            b2 = int(round(b * 3.0 / 255.0))

            # SCREEN 8 byte format: G2 G1 G0 R2 R1 R0 B1 B0
            out[y * w + x] = (g3 << 5) | (r3 << 2) | b2

            if dither:
                er = r - LUT3[r3]
                eg = g - LUT3[g3]
                eb = b - LUT2[b2]
                if x + 1 < w:
                    row[x + 1][0] += er * (7.0 / 16.0)
                    row[x + 1][1] += eg * (7.0 / 16.0)
                    row[x + 1][2] += eb * (7.0 / 16.0)
                if y + 1 < h:
                    nrow = buf[y + 1]
                    if x > 0:
                        nrow[x - 1][0] += er * (3.0 / 16.0)
                        nrow[x - 1][1] += eg * (3.0 / 16.0)
                        nrow[x - 1][2] += eb * (3.0 / 16.0)
                    nrow[x][0] += er * (5.0 / 16.0)
                    nrow[x][1] += eg * (5.0 / 16.0)
                    nrow[x][2] += eb * (5.0 / 16.0)
                    if x + 1 < w:
                        nrow[x + 1][0] += er * (1.0 / 16.0)
                        nrow[x + 1][1] += eg * (1.0 / 16.0)
                        nrow[x + 1][2] += eb * (1.0 / 16.0)

    return bytes(32), bytes(out)


def convert_4bpp(img: Image.Image, dither: bool = True) -> tuple[bytes, bytes, int]:
    """Convert RGB image (256x212 or 512x212) to 16-color V9938 4bpp + 32-byte palette + darkest border idx."""
    # Quantize to 16 adaptive colors, snap palette to 3-bit V9938 RGB (512 colors)
    q = img.quantize(colors=16, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    raw_pal = q.getpalette()[:48]
    while len(raw_pal) < 48:
        raw_pal.append(0)

    vdp_pal_bytes = bytearray(32)
    snapped_rgb = []
    darkest_idx = 0
    darkest_luma = 999
    for i in range(16):
        r3 = int(round(raw_pal[i * 3 + 0] * 7.0 / 255.0))
        g3 = int(round(raw_pal[i * 3 + 1] * 7.0 / 255.0))
        b3 = int(round(raw_pal[i * 3 + 2] * 7.0 / 255.0))
        # V9938 palette entry: byte0 = 0RRR0BBB, byte1 = 00000GGG
        vdp_pal_bytes[i * 2 + 0] = (r3 << 4) | b3
        vdp_pal_bytes[i * 2 + 1] = g3
        snapped_rgb.extend([LUT3[r3], LUT3[g3], LUT3[b3]])
        luma = r3 * 3 + g3 * 6 + b3
        if luma < darkest_luma:
            darkest_luma = luma
            darkest_idx = i

    # Build a Pillow palette image with the exact snapped V9938 colors & dither against it
    pal_img = Image.new("P", (1, 1))
    pal_img.putpalette(snapped_rgb + [0] * (768 - len(snapped_rgb)))
    dither_mode = Image.Dither.FLOYDSTEINBERG if dither else Image.Dither.NONE
    indexed = img.quantize(palette=pal_img, dither=dither_mode)

    w, h = indexed.size
    data = indexed.tobytes()
    out = bytearray((w * h) // 2)
    for i in range(0, w * h, 2):
        out[i >> 1] = ((data[i] & 0x0F) << 4) | (data[i + 1] & 0x0F)

    return bytes(vdp_pal_bytes), bytes(out), darkest_idx


def main():
    parser = argparse.ArgumentParser(description="Convert image to Z80 V9938 .V99 format")
    parser.add_argument("input", help="Input image file (PNG, JPG, BMP, GIF, WebP)")
    parser.add_argument("-o", "--output", help="Output .v99 path (default: <input>.v99)")
    parser.add_argument("--mode", type=int, choices=[5, 7, 8], default=8,
                        help="V9938 SCREEN mode: 8=256x212 256-col (default), 7=512x212 16-col, 5=256x212 16-col")
    parser.add_argument("--fill", action="store_true", help="Crop to fill screen instead of letterboxing")
    parser.add_argument("--no-dither", action="store_true", help="Disable Floyd-Steinberg dithering")
    args = parser.parse_args()

    in_path = Path(args.input)
    if not in_path.is_file():
        sys.exit(f"Error: file not found: {in_path}")

    out_path = Path(args.output) if args.output else in_path.with_suffix(".v99")

    img = Image.open(in_path)
    dither = not args.no_dither

    if args.mode == 8:
        fitted = fit_image(img, 256, 212, args.fill, par_x=1.0)
        pal, pixels = convert_mode8(fitted, dither=dither)
        border = 0
    elif args.mode == 7:
        fitted = fit_image(img, 512, 212, args.fill, par_x=2.0)
        pal, pixels, border = convert_4bpp(fitted, dither=dither)
        # In SCREEN 7 (G6), R#7 packs even/odd border dots in bits 7..4 and 3..0!
        border = (border << 4) | border
    else:  # mode 5
        fitted = fit_image(img, 256, 212, args.fill, par_x=1.0)
        pal, pixels, border = convert_4bpp(fitted, dither=dither)

    # 38-byte header: "V99\0" + mode (1B) + border (1B) + palette (32B)
    header = b"V99\x00" + bytes([args.mode, border]) + pal
    assert len(header) == 38
    out_path.write_bytes(header + pixels)
    print(f"Created {out_path} (SCREEN {args.mode}, {len(header) + len(pixels)} bytes)")


if __name__ == "__main__":
    main()
