#!/usr/bin/env python3
"""
flash_rom_v2.py - PC Uploader & Verifier for Z80 ROM Programmer Cartridge v2
Supports full 512 KB SST39SF040 (0x00000 - 0x7FFFF), chip ID check (0xBF/0xB7),
fast sector/chip erase, byte-for-byte readback verify, and ROM dumping.

Examples:
    python tools/rom_programmer_v2/flash_rom_v2.py COM7 --id
    python tools/rom_programmer_v2/flash_rom_v2.py COM7 asm/monitorv2/monitorv2.bin --reset
    python tools/rom_programmer_v2/flash_rom_v2.py COM7 --dump backup.bin --addr 0x0 --len 0x8000
"""

import argparse
import sys
import time
from pathlib import Path
import serial

MAX_SIZE = 0x80000      # 512 KB (A0..A18)
SECTOR_SIZE = 0x1000    # 4 KB SST39SF040 sector
CHUNK_SIZE = 256
EXPECTED_ID = ("BF", "B7")  # SST39SF040 Manufacturer / Device ID


def send_cmd(ser: serial.Serial, cmd: str, timeout: float = 3.0) -> str:
    ser.write((cmd + "\n").encode("ascii"))
    ser.flush()
    deadline = time.time() + timeout
    while time.time() < deadline:
        line = ser.readline().decode("ascii", errors="replace").strip()
        if line:
            return line
    raise TimeoutError(f"Timeout waiting for response to '{cmd}'")


def read_exact(ser: serial.Serial, count: int, timeout: float = 3.0) -> bytes:
    buf = bytearray()
    deadline = time.time() + timeout
    while len(buf) < count:
        chunk = ser.read(count - len(buf))
        if chunk:
            buf.extend(chunk)
            deadline = time.time() + timeout
        elif time.time() > deadline:
            raise TimeoutError(f"Timeout reading {count} bytes (got {len(buf)})")
    return bytes(buf)


def read_chunk(ser: serial.Serial, addr: int, length: int) -> bytes:
    resp = send_cmd(ser, f"R {addr:05X} {length:X}")
    if resp != "OK R":
        raise RuntimeError(f"Read rejected at 0x{addr:05X}: {resp}")
    raw = read_exact(ser, length + 1)
    payload, rx_cksum = raw[:-1], raw[-1]
    calc = 0
    for b in payload:
        calc ^= b
    if calc != rx_cksum:
        raise RuntimeError(f"Read checksum mismatch at 0x{addr:05X}")
    return payload


def check_chip_id(ser: serial.Serial, strict: bool = True) -> tuple[str, str]:
    resp = send_cmd(ser, "ID")
    parts = resp.split()
    if len(parts) != 4 or parts[0] != "OK" or parts[1] != "ID":
        raise RuntimeError(f"Unexpected ID response: {resp}")
    mfg, dev = parts[2], parts[3]
    print(f"Flash Chip ID: Manufacturer=0x{mfg}, Device=0x{dev}", end="")
    if (mfg, dev) == EXPECTED_ID:
        print(" (SST39SF040 512 KB OK!)")
    else:
        print(" (WARNING: expected BF B7 for SST39SF040!)")
        if strict:
            raise RuntimeError("Chip ID mismatch — aborting (use --skip-id to override).")
    return mfg, dev


def flash_image(ser: serial.Serial, data: bytes, start_addr: int, chip_erase: bool) -> None:
    if chip_erase:
        print("Erasing entire SST39SF040 chip (512 KB)...")
        resp = send_cmd(ser, "EC", timeout=5.0)
        if resp != "OK EC":
            raise RuntimeError(f"Chip erase failed: {resp}")
    else:
        num_sectors = (len(data) + SECTOR_SIZE - 1) // SECTOR_SIZE
        print(f"Erasing {num_sectors} sector(s) (4 KB each)...")
        for s in range(num_sectors):
            sec_addr = start_addr + s * SECTOR_SIZE
            resp = send_cmd(ser, f"ES {sec_addr:05X}")
            if resp != "OK ES":
                raise RuntimeError(f"Sector erase failed at 0x{sec_addr:05X}: {resp}")

    print(f"Programming {len(data)} bytes @ 0x{start_addr:05X}...")
    offset = 0
    while offset < len(data):
        chunk = data[offset : offset + CHUNK_SIZE]
        addr = start_addr + offset
        cksum = 0
        for b in chunk:
            cksum ^= b

        resp = send_cmd(ser, f"W {addr:05X} {len(chunk):X}")
        if resp != "RDY":
            raise RuntimeError(f"Write rejected at 0x{addr:05X}: {resp}")

        ser.write(chunk)
        ser.write(bytes([cksum]))
        ser.flush()

        resp = send_cmd(ser, "", timeout=5.0) if False else None
        deadline = time.time() + 5.0
        while time.time() < deadline:
            line = ser.readline().decode("ascii", errors="replace").strip()
            if line:
                resp = line
                break
        if resp != "OK W":
            raise RuntimeError(f"Write failed at 0x{addr:05X}: {resp}")

        offset += len(chunk)
        pct = (offset * 100) // len(data)
        print(f"\r  Write:  {offset}/{len(data)} bytes ({pct}%)", end="", flush=True)
    print()


def verify_image(ser: serial.Serial, expected: bytes, start_addr: int) -> None:
    print(f"Verifying {len(expected)} bytes @ 0x{start_addr:05X}...")
    offset = 0
    while offset < len(expected):
        length = min(CHUNK_SIZE, len(expected) - offset)
        addr = start_addr + offset
        actual = read_chunk(ser, addr, length)
        ref = expected[offset : offset + length]
        if actual != ref:
            for i, (a, e) in enumerate(zip(actual, ref)):
                if a != e:
                    raise RuntimeError(
                        f"Verify MISMATCH at 0x{addr + i:05X}: read 0x{a:02X}, expected 0x{e:02X}"
                    )
        offset += length
        pct = (offset * 100) // len(expected)
        print(f"\r  Verify: {offset}/{len(expected)} bytes ({pct}%)", end="", flush=True)
    print(" -> VERIFY OK!")


def dump_rom(ser: serial.Serial, out_path: Path, start_addr: int, length: int) -> None:
    print(f"Dumping {length} bytes from 0x{start_addr:05X} -> {out_path}...")
    out = bytearray()
    offset = 0
    while offset < length:
        n = min(CHUNK_SIZE, length - offset)
        out.extend(read_chunk(ser, start_addr + offset, n))
        offset += n
        pct = (offset * 100) // length
        print(f"\r  Dump:   {offset}/{length} bytes ({pct}%)", end="", flush=True)
    out_path.write_bytes(out)
    print(f"\nSaved {len(out)} bytes to {out_path}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Z80 In-Circuit SST39SF040 Flasher (v2 - 512 KB)")
    parser.add_argument("port", help="Arduino Nano serial port (e.g. COM7)")
    parser.add_argument("image", nargs="?", help="Path to binary ROM image to flash")
    parser.add_argument("--addr", default="0x0", help="Start hex address (default 0x0)")
    parser.add_argument("--id", action="store_true", help="Read SST39SF040 Chip ID and exit")
    parser.add_argument("--dump", help="Dump ROM contents to output file instead of flashing")
    parser.add_argument("--len", default="0x8000", help="Hex byte length for --dump (default 0x8000 = 32 KB)")
    parser.add_argument("--chip-erase", action="store_true", help="Full 512 KB chip erase")
    parser.add_argument("--no-verify", action="store_true", help="Skip readback verification")
    parser.add_argument("--skip-id", action="store_true", help="Do not abort on unexpected Chip ID")
    parser.add_argument("--reset", action="store_true", help="Pulse Z80 RESET after operation")
    args = parser.parse_args()

    start_addr = int(args.addr, 16)
    if not args.id and not args.dump and not args.image:
        parser.error("Provide a ROM image path, --id, or --dump <file>.")

    print(f"Opening {args.port} @ 115200 baud...")
    with serial.Serial(args.port, 115200, timeout=0.5) as ser:
        time.sleep(2.0)  # Arduino Nano auto-reset on serial open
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
            check_chip_id(ser, strict=(not args.skip_id and not args.id))

            if args.id:
                return

            if args.dump:
                dump_len = int(args.len, 16)
                if start_addr + dump_len > MAX_SIZE:
                    sys.exit("Error: dump range exceeds 512 KB (0x80000).")
                dump_rom(ser, Path(args.dump), start_addr, dump_len)
                return

            if start_addr % SECTOR_SIZE != 0:
                sys.exit(f"Error: start address 0x{start_addr:05X} must be 4 KB aligned.")
            rom_path = Path(args.image)
            if not rom_path.is_file():
                sys.exit(f"Error: file not found: {rom_path}")
            data = rom_path.read_bytes()
            if len(data) == 0 or start_addr + len(data) > MAX_SIZE:
                sys.exit("Error: ROM image empty or exceeds 512 KB (0x80000).")

            flash_image(ser, data, start_addr, args.chip_erase)
            if not args.no_verify:
                verify_image(ser, data, start_addr)
            print(f"Done in {time.time() - t0:.2f} s!")

        finally:
            if args.reset:
                print("Releasing bus & resetting Z80...")
                print(" ", send_cmd(ser, "RST"))
            else:
                print("Releasing Z80 bus...")
                print(" ", send_cmd(ser, "REL"))


if __name__ == "__main__":
    main()
