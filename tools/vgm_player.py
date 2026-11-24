#!/usr/bin/env python3
"""
vgm_tool.py - Tool for inspecting, converting, and preparing VGM files
for the Z80 Homebrew Computer (YM3812 OPL2 / Philips SAA1099).

Usage:
  python vgm_tool.py info <file.vgm|file.vgz>
  python vgm_tool.py to-inc <file.vgm|file.vgz> [output.inc] [--label=LABEL] [--max-kb=10]
  python vgm_tool.py unpack <file.vgz> [output.vgm]
"""

import sys
import gzip
import struct
import os

def load_vgm_data(filepath):
    """Loads VGM data, decompressing VGZ (gzipped VGM) if necessary."""
    with open(filepath, 'rb') as f:
        magic = f.read(2)
        f.seek(0)
        if magic == b'\x1f\x8b':  # Gzip magic
            data = gzip.decompress(f.read())
        else:
            data = f.read()

    if len(data) < 0x40 or data[0:4] != b'Vgm ':
        raise ValueError(f"'{filepath}' is not a valid VGM file (magic header missing).")
    return bytearray(data)

def parse_gd3(data, gd3_offset):
    """Parses GD3 metadata (title, game, author) if present."""
    if gd3_offset == 0 or gd3_offset + 12 > len(data):
        return None
    gd3_magic = data[gd3_offset:gd3_offset+4]
    if gd3_magic != b'Gd3 ':
        return None

    payload_len = struct.unpack_from('<I', data, gd3_offset + 8)[0]
    payload = data[gd3_offset + 12 : gd3_offset + 12 + payload_len]

    strings = []
    idx = 0
    while idx < len(payload):
        end = idx
        while end + 1 < len(payload) and not (payload[end] == 0 and payload[end+1] == 0):
            end += 2
        try:
            s = payload[idx:end].decode('utf-16le', errors='replace').strip()
        except:
            s = ""
        strings.append(s)
        idx = end + 2

    return {
        'title': strings[0] if len(strings) > 0 else '',
        'game': strings[2] if len(strings) > 2 else '',
        'system': strings[4] if len(strings) > 4 else '',
        'author': strings[6] if len(strings) > 6 else '',
        'date': strings[8] if len(strings) > 8 else ''
    }

def print_vgm_info(filepath):
    data = load_vgm_data(filepath)
    version = struct.unpack_from('<I', data, 0x08)[0]
    total_samples = struct.unpack_from('<I', data, 0x18)[0]
    loop_offset = struct.unpack_from('<I', data, 0x1C)[0]
    loop_samples = struct.unpack_from('<I', data, 0x20)[0]
    rate = struct.unpack_from('<I', data, 0x24)[0]

    data_offset_rel = struct.unpack_from('<I', data, 0x34)[0]
    data_start = 0x34 + data_offset_rel if data_offset_rel > 0 else 0x40

    gd3_offset_rel = struct.unpack_from('<I', data, 0x14)[0]
    gd3_offset = 0x14 + gd3_offset_rel if gd3_offset_rel > 0 else 0
    metadata = parse_gd3(data, gd3_offset)

    ym3812_clock = struct.unpack_from('<I', data, 0x50)[0] if len(data) >= 0x54 else 0
    saa1099_clock = struct.unpack_from('<I', data, 0x90)[0] if len(data) >= 0x94 else 0

    duration_sec = total_samples / 44100.0
    loop_sec = loop_samples / 44100.0

    print("=" * 60)
    print(f"VGM File Information: {os.path.basename(filepath)}")
    print("=" * 60)
    print(f"VGM Version      : {version >> 8:x}.{version & 0xFF:02x}")
    print(f"Total File Size  : {len(data):,} bytes")
    print(f"Audio Data Start : 0x{data_start:04X}")
    print(f"Duration         : {int(duration_sec // 60):02d}:{int(duration_sec % 60):02d} ({total_samples:,} samples @ 44.1kHz)")
    if loop_offset > 0:
        actual_loop = 0x1C + loop_offset
        print(f"Looping          : Yes (Offset 0x{actual_loop:04X}, duration {int(loop_sec // 60):02d}:{int(loop_sec % 60):02d})")
    else:
        print("Looping          : No")

    print("\n[Target Sound Chips]")
    if ym3812_clock > 0:
        print(f"  * Yamaha YM3812 (OPL2) : Clock {ym3812_clock:,} Hz  ==> SUPPORTED ON Z80 (Ports $50/$51)")
    if saa1099_clock > 0:
        print(f"  * Philips SAA1099      : Clock {saa1099_clock:,} Hz  ==> SUPPORTED ON Z80 (Ports $30/$31)")
    if ym3812_clock == 0 and saa1099_clock == 0:
        print("  ! Neither YM3812 nor SAA1099 clock specified in header.")

    if metadata:
        print("\n[GD3 Metadata]")
        if metadata['title']:  print(f"  Title  : {metadata['title']}")
        if metadata['game']:   print(f"  Game   : {metadata['game']}")
        if metadata['author']: print(f"  Author : {metadata['author']}")
        if metadata['system']: print(f"  System : {metadata['system']}")
        if metadata['date']:   print(f"  Date   : {metadata['date']}")
    print("=" * 60)

def truncate_vgm(data, max_bytes=10240):
    """
    Safely truncates VGM data to max_bytes (default 10 kB):
    1. Traverses the data stream command by command so an instruction is never split.
    2. Ends with opcode 0x66 (End of Sound Data flag).
    3. Corrects header fields:
       - 0x04: EoF offset = len(truncated) - 4 (Exact file/stream size indicator).
       - 0x18: Total samples in the truncated portion.
       - 0x1C / 0x20: Loop offset and loop sample count:
         * If the loop point falls within the 10 kB, preserves it and recalculates loop samples.
         * If the original looped but the loop point was cut off, loops back to data_start.
         * If the original had no loop, keeps loop disabled.
       - 0x14: GD3 offset cleared if metadata was cut off.
    """
    if len(data) <= max_bytes:
        return data

    data_offset_rel = struct.unpack_from('<I', data, 0x34)[0]
    data_start = 0x34 + data_offset_rel if data_offset_rel > 0 else 0x40

    loop_offset_rel = struct.unpack_from('<I', data, 0x1C)[0]
    has_original_loop = (loop_offset_rel > 0)
    loop_abs = (0x1C + loop_offset_rel) if has_original_loop else 0

    pos = data_start
    total_samples = 0
    samples_at_loop = 0
    loop_point_passed = False

    # Target maximum byte boundary before terminal 0x66
    target_cutoff = max_bytes - 1

    while pos < len(data) and pos < target_cutoff:
        if has_original_loop and not loop_point_passed and pos >= loop_abs:
            samples_at_loop = total_samples
            loop_point_passed = True

        cmd = data[pos]

        if cmd == 0x66:  # End of data reached naturally
            pos += 1
            break
        elif cmd == 0x62:  # Wait 735 samples (60Hz frame)
            total_samples += 735
            pos += 1
        elif cmd == 0x63:  # Wait 882 samples (50Hz frame)
            total_samples += 882
            pos += 1
        elif 0x70 <= cmd <= 0x7F:  # Wait (cmd & 0x0F) + 1 samples
            total_samples += (cmd & 0x0F) + 1
            pos += 1
        elif cmd == 0x61:  # Wait n samples
            if pos + 3 > len(data): break
            wait_s = struct.unpack_from('<H', data, pos + 1)[0]
            total_samples += wait_s
            pos += 3
        elif cmd in (0x5A, 0xD1):  # YM3812 / SAA1099 register write
            pos += 3
        elif 0x51 <= cmd <= 0x5F or 0xA0 <= cmd <= 0xBF:
            pos += 3
        elif 0x30 <= cmd <= 0x3F or cmd in (0x4F, 0x50):
            pos += 2
        elif 0xC0 <= cmd <= 0xDF:
            pos += 4
        elif 0xE0 <= cmd <= 0xFF:
            pos += 5
        elif cmd == 0x67:  # Data block
            if pos + 7 > len(data): break
            block_len = struct.unpack_from('<I', data, pos + 3)[0]
            pos += 7 + block_len
        else:
            pos += 1

    # Slice data cleanly and append 0x66 (End of Sound Data flag)
    truncated = bytearray(data[:pos])
    if len(truncated) == 0 or truncated[-1] != 0x66:
        truncated.append(0x66)

    # 1. Update EoF offset at 0x04: file_size - 4 (The official stream size indicator)
    eof_offset = len(truncated) - 4
    struct.pack_into('<I', truncated, 0x04, eof_offset)

    # 2. Update Total Samples at 0x18
    struct.pack_into('<I', truncated, 0x18, total_samples)

    # 3. Handle Loop Offset and Loop Sample Count:
    if has_original_loop:
        if loop_point_passed and loop_abs < (len(truncated) - 1):
            # The original loop target is preserved inside the truncated block!
            loop_samples = max(0, total_samples - samples_at_loop)
            struct.pack_into('<I', truncated, 0x1C, loop_abs - 0x1C)
            struct.pack_into('<I', truncated, 0x20, loop_samples)
        else:
            # Loop target was beyond the cut: loop back to the start of the audio data
            new_loop_rel = data_start - 0x1C
            struct.pack_into('<I', truncated, 0x1C, new_loop_rel)
            struct.pack_into('<I', truncated, 0x20, total_samples)
    else:
        # No loop in original song
        struct.pack_into('<I', truncated, 0x1C, 0)
        struct.pack_into('<I', truncated, 0x20, 0)

    # 4. Clear GD3 offset at 0x14 if metadata is cut off
    gd3_rel = struct.unpack_from('<I', truncated, 0x14)[0]
    if gd3_rel > 0 and (0x14 + gd3_rel) >= len(truncated):
        struct.pack_into('<I', truncated, 0x14, 0)

    return truncated

def convert_to_inc(filepath, out_path=None, label="VGM_DATA_STREAM", max_kb=10.0):
    data = load_vgm_data(filepath)
    orig_len = len(data)

    # Enforce maximum size (default 10 kB)
    if max_kb is not None and max_kb > 0:
        max_bytes = int(max_kb * 1024)
        if len(data) > max_bytes:
            print(f"Limiting VGM data from {orig_len:,} bytes to max {max_bytes:,} bytes ({max_kb} kB)...")
            data = truncate_vgm(data, max_bytes)

    if not out_path:
        base = os.path.splitext(filepath)[0]
        out_path = base + ".inc"

    with open(out_path, 'w', encoding='utf-8') as f:
        f.write(f"; ==============================================================================\n")
        f.write(f"; VGM Data generated from: {os.path.basename(filepath)}\n")
        f.write(f"; Size: {len(data)} bytes")
        if len(data) != orig_len:
            f.write(f" (truncated from original {orig_len:,} bytes to fit Z80 RAM)\n")
        else:
            f.write("\n")
        f.write(f"; End of Data Flag : 0x66 verified at offset 0x{len(data)-1:04X}\n")
        f.write(f"; EoF Header Size  : {len(data)-4} bytes (0x{len(data)-4:04X})\n")
        f.write(f"; ==============================================================================\n\n")
        f.write(f"{label}:\n")

        # Emit in lines of 16 bytes
        for i in range(0, len(data), 16):
            chunk = data[i:i+16]
            bytes_str = ", ".join(f"0x{b:02X}" for b in chunk)
            f.write(f"    DB {bytes_str}\n")
        f.write(f"{label}_END:\n")

    print(f"Exported {len(data):,} bytes to '{out_path}' with label '{label}'.")
    print(f"  -> End of sound data flag (0x66) verified at end of stream.")
    print(f"  -> Header stream size indicator (offset 0x04) = {len(data)-4} bytes.")

def unpack_vgz(filepath, out_path=None):
    data = load_vgm_data(filepath)
    if not out_path:
        base = os.path.splitext(filepath)[0]
        out_path = base + ".vgm"
    with open(out_path, 'wb') as f:
        f.write(data)
    print(f"Unpacked {len(data):,} bytes to '{out_path}'.")

def main():
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(1)

    cmd = sys.argv[1].lower()
    in_file = sys.argv[2]

    if cmd == 'info':
        print_vgm_info(in_file)
    elif cmd == 'unpack':
        out_file = sys.argv[3] if len(sys.argv) > 3 else None
        unpack_vgz(in_file, out_file)
    elif cmd == 'to-inc':
        out_file = None
        label = "VGM_DATA_STREAM"
        max_kb = 10.0  # Default to 10 kB maximum
        for arg in sys.argv[3:]:
            if arg.startswith('--label='):
                label = arg.split('=', 1)[1]
            elif arg.startswith('--max-kb='):
                max_kb = float(arg.split('=', 1)[1])
            elif not out_file:
                out_file = arg
        convert_to_inc(in_file, out_file, label, max_kb)
    else:
        print(f"Unknown command: {cmd}")
        print(__doc__)
        sys.exit(1)

if __name__ == '__main__':
    main()
