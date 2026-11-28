#!/usr/bin/env python3
"""
flash_rom.py - PC Uploader for Z80 MainBoard v2 In-Circuit ROM Programmer (v1)
Flashes a binary image into the SST39SF040 Flash ROM (0x00000 - 0x1FFFF, 128 KB)
via the Arduino Nano ROM Programmer cartridge, then optionally resets the Z80.

Example:
    python tools/rom_programmer_v1/flash_rom.py COM6 asm/monitorv2/monitorv2.bin --reset
"""

import argparse
import sys
import time
from pathlib import Path
import serial

MAX_SIZE = 0x20000  # 128 KB (v1 hardware limit: A0..A16)
SECTOR_SIZE = 0x1000  # 4 KB SST39SF040 sector
CHUNK_SIZE = 256


def send_cmd(ser: serial.Serial, cmd: str, timeout: float = 3.0) -> str:
    ser.write((cmd + "\n").encode("ascii"))
    ser.flush()
    deadline = time.time() + timeout
    while time.time() < deadline:
        line = ser.readline().decode("ascii", errors="replace").strip()
        if line:
            return line
    raise TimeoutError(f"Timeout waiting for response to '{cmd}'")


def main():
    parser = argparse.ArgumentParser(description="Z80 In-Circuit SST39SF040 Flasher (v1)")
    parser.add_argument("port", help="Arduino Nano serial port (e.g. COM6 or /dev/ttyUSB0)")
    parser.add_argument("image", help="Path to binary ROM image (e.g. asm/monitorv2/monitorv2.bin)")
    parser.add_argument("--addr", default="0x0", help="Start hex address (4KB-aligned, default 0x0)")
    parser.add_argument("--chip-erase", action="store_true", help="Full chip erase instead of per-sector erase")
    parser.add_argument("--reset", action="store_true", help="Pulse Z80 RESET after flashing")
    args = parser.parse_args()

    start_addr = int(args.addr, 16)
    if start_addr % SECTOR_SIZE != 0:
        sys.exit(f"Error: start address 0x{start_addr:05X} must be 4 KB (0x1000) aligned.")

    rom_path = Path(args.image)
    if not rom_path.is_file():
        sys.exit(f"Error: file not found: {rom_path}")

    data = rom_path.read_bytes()
    if len(data) == 0:
        sys.exit("Error: ROM image is empty.")
    if start_addr + len(data) > MAX_SIZE:
        sys.exit(
            f"Error: image (0x{start_addr:05X}..0x{start_addr + len(data) - 1:05X}) "
            f"exceeds v1 128 KB limit (0x1FFFF)."
        )

    print(f"Opening {args.port} @ 115200 baud...")
    with serial.Serial(args.port, 115200, timeout=0.5) as ser:
        # Arduino Nano resets on serial open; wait for READY banner
        time.sleep(2.0)
        ser.reset_input_buffer()

        resp = send_cmd(ser, "PING")
        if not resp.startswith("OK"):
            sys.exit(f"Unexpected PING response: {resp}")
        print(f"Connected: {resp}")

        print("Requesting Z80 bus (/BUSRQ -> /BUSACK)...")
        resp = send_cmd(ser, "ACQ")
        if resp != "OK BUS":
            sys.exit(f"Failed to acquire Z80 bus: {resp} (is the Z80 powered on?)")

        try:
            t0 = time.time()
            if args.chip_erase:
                print("Erasing entire SST39SF040 chip...")
                resp = send_cmd(ser, "EC", timeout=5.0)
                if resp != "OK EC":
                    sys.exit(f"Chip erase failed: {resp}")
            else:
                num_sectors = (len(data) + SECTOR_SIZE - 1) // SECTOR_SIZE
                print(f"Erasing {num_sectors} sector(s) (4 KB each)...")
                for s in range(num_sectors):
                    sec_addr = start_addr + s * SECTOR_SIZE
                    resp = send_cmd(ser, f"ES {sec_addr:05X}")
                    if resp != "OK ES":
                        sys.exit(f"Sector erase failed at 0x{sec_addr:05X}: {resp}")

            print(f"Flashing {len(data)} bytes from {rom_path.name} @ 0x{start_addr:05X}...")
            offset = 0
            while offset < len(data):
                chunk = data[offset : offset + CHUNK_SIZE]
                addr = start_addr + offset
                cksum = 0
                for b in chunk:
                    cksum ^= b

                resp = send_cmd(ser, f"W {addr:05X} {len(chunk):X}")
                if resp != "RDY":
                    sys.exit(f"Write command rejected at 0x{addr:05X}: {resp}")

                ser.write(chunk)
                ser.write(bytes([cksum]))
                ser.flush()

                resp = None
                deadline = time.time() + 5.0
                while time.time() < deadline:
                    line = ser.readline().decode("ascii", errors="replace").strip()
                    if line:
                        resp = line
                        break
                if resp != "OK W":
                    sys.exit(f"Write failed at 0x{addr:05X}: {resp}")

                offset += len(chunk)
                pct = (offset * 100) // len(data)
                print(f"\r  Progress: {offset}/{len(data)} bytes ({pct}%)", end="", flush=True)

            elapsed = time.time() - t0
            print(f"\nFlashing complete in {elapsed:.2f} s!")

        finally:
            if args.reset:
                print("Releasing bus & resetting Z80...")
                resp = send_cmd(ser, "RST")
                print(f"  {resp}")
            else:
                print("Releasing Z80 bus...")
                resp = send_cmd(ser, "REL")
                print(f"  {resp}")


if __name__ == "__main__":
    main()
