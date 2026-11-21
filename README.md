# Z80 Homebrew Computer

A modular 8-bit homebrew microcomputer based on the **Zilog Z80 CPU**, featuring the complete Z80 peripheral family (**PIO**, **SIO**, **CTC**), a custom **MMU** with 1 MB physical address space, an advanced **Yamaha V9938 MSX2** video processor, and a dual sound engine combining **Yamaha YM3812 (OPL2)** FM synthesis and **Philips SAA1099** 6-voice stereo audio.

---

## Table of Contents

- [Overview](#overview)
- [System Architecture](#system-architecture)
- [Hardware Specifications](#hardware-specifications)
- [Memory Architecture & MMU](#memory-architecture--mmu)
  - [Logical Memory Map](#logical-memory-map)
  - [Physical Memory & Banking](#physical-memory--banking)
  - [MMU Registers](#mmu-registers)
- [I/O Port Map](#io-port-map)
- [Peripherals & Subsystems](#peripherals--subsystems)
  - [Z80 CTC (Counter/Timer)](#z80-ctc-countertimer)
  - [Z80 SIO (Serial I/O)](#z80-sio-serial-io)
  - [Z80 PIO (SPI & I2C Bus)](#z80-pio-spi--i2c-bus)
  - [Video Processor: Yamaha V9938](#video-processor-yamaha-v9938)
  - [Sound Generator: Yamaha YM3812 (OPL2)](#sound-generator-yamaha-ym3812-opl2)
  - [Sound Generator: Philips SAA1099](#sound-generator-philips-saa1099)
  - [Keyboard & Keypad Interface](#keyboard--keypad-interface)
  - [Real-Time Clock & EEPROM (I2C)](#real-time-clock--eeprom-i2c)
  - [Storage & Filesystems (FAT16 & SerialFS)](#storage--filesystems-fat16--serialfs)
- [Monitor v2 Operating System](#monitor-v2-operating-system)
  - [Built-in Commands](#built-in-commands)
  - [Drive System](#drive-system)
  - [STDIO Redirection](#stdio-redirection)
- [Development Toolchain (sjmasmplus)](#development-toolchain-sjmasmplus)
  - [Assembler Configuration](#assembler-configuration)
  - [VS Code Integration](#vs-code-integration)
  - [Flashing & Transfer Scripts](#flashing--transfer-scripts)
- [Code Examples](#code-examples)
  - [1. Program Skeleton](#1-program-skeleton)
  - [2. Playing a Note on the YM3812 (OPL2)](#2-playing-a-note-on-the-ym3812-opl2)
  - [3. SAA1099 Tone Initialization](#3-saa1099-tone-initialization)
  - [4. MMU Bank Switching](#4-mmu-bank-switching)

---

## Overview

This project is a fully-featured retro microcomputer engineered around the CMOS Z80 platform:
- **Z80 CPU** clocked at 10 MHz.
- **512 KB Flash ROM** (Microchip SST39SF040) and **512 KB high-speed SRAM** (Alliance AS6C4008-55PCN).
- **Custom MMU** dividing the 64 KB Z80 address space into 4 configurable 16 KB windows, dynamic mapping to any of 32 Flash banks or 32 RAM banks.
- **Yamaha V9938 MSX2 VDP** providing 80-column text mode (Text 2), bitmap graphic modes, hardware color palette, and hardware scrolling.
- **Dual Audio Generators**:
  - **Yamaha YM3812 (OPL2)**: 9 polyphonic 2-operator FM synthesis channels with YM3014B DAC.
  - **Philips SAA1099**: 6 stereo tone channels, 2 noise channels, and 2 envelope generators.
- **Z80 CTC**: Hardware timer and baud rate generator for dual serial channels.
- **Z80 SIO**: Dual-channel high-speed serial interface (up to 115,200 baud).
- **Z80 PIO**: Software-driven high-speed SPI (SD Card with FAT16) and I2C (DS3231 RTC and AT24C32 EEPROM).
- **Matrix Keyboard**: Custom scanned alphanumeric keyboard with full key-press/key-release event model and ring buffers.
- **Monitor v2 OS**: Command shell, line editor, file system navigation, hex editor/debugger, and program loader.

---

## System Architecture

```
                  +----------------------------------------------+
                  |               Z80 CPU (10 MHz)               |
                  +----------------------------------------------+
                        |                 |                |
                +---------------+ +---------------+ +---------------+
                |  Address Bus  | |   Data Bus    | |  Control Bus  |
                +---------------+ +---------------+ +---------------+
                        |                 |                |
   +--------------------+-----------------+----------------+--------------------+
   |                    |                 |                |                    |
+---------+        +---------+       +---------+      +---------+          +---------+
|   MMU   |        | Z80 CTC |       | Z80 SIO |      | Z80 PIO |          | Keyboard|
|  $70-$74|        |  $20-$23|       |  $10-$13|      |  $00-$03|          |   $60   |
+---------+        +---------+       +---------+      +---------+          +---------+
   |   |                |                 |                |                    |
   |   +--------+       +-- Baud Clocks --+         +------+------+             |
   |            |                                   |             |        Key Matrix
+---------+ +---------+                       +----------+  +-----------+
|512K Flash|512K SRAM |                       | SPI Bus  |  |  I2C Bus  |
|SST39SF040|AS6C4008  |                       +----------+  +-----------+
+---------+ +---------+                            |              |
                                            +------------+  +-----------+
                                            |  SD Card   |  |  DS3231   |
                                            |  (FAT16)   |  | AT24C32   |
                                            +------------+  +-----------+

   +--------------------+-----------------+----------------+
   |                                      |                |
+--------------------+            +-----------------+ +-----------------+
| Yamaha V9938 (VDP) |            | Yamaha YM3812   | | Philips SAA1099 |
|    Ports $40-$43   |            |    (OPL2 FM)    | |  (6-Voice PSG)  |
+--------------------+            |   Ports $50-$51 | |   Ports $30-$31 |
   |                              +-----------------+ +-----------------+
+--------------------+                    |                   |
| 128KB/64KB VRAM    |            +-----------------+         |
| (TMS4464 DRAM)     |            |  YM3014B DAC    |         |
+--------------------+            +-----------------+         |
   |                                      |                   |
RGB Video Out                       Audio Left / Right Stereo Mix Out
```

---

## Hardware Specifications

| Component | Part Number | Description | Operating Frequency |
| :--- | :--- | :--- | :--- |
| **CPU** | Zilog Z84C0010PEC | 8-bit CMOS Microprocessor | 10.000 MHz |
| **CTC** | Zilog Z84C3010PEC | Counter / Timer Circuit (4 Channels) | 10.000 MHz |
| **SIO** | Zilog Z84C4210PEC | Serial Input/Output Controller (SIO/2) | 10.000 MHz |
| **PIO** | Zilog Z84C2010PEC | Parallel Input/Output Controller (2x 8-bit) | 10.000 MHz |
| **VDP** | Yamaha V9938 | MSX2 Video Display Processor | 21.47727 MHz (XTAL) |
| **VRAM** | TI TMS4464-12NL | 64K x 4-bit Multiport DRAM | - |
| **FM Sound** | Yamaha YM3812 (OPL2) | 9-Channel 2-Op FM Sound Synthesizer | 3.579545 MHz |
| **DAC** | Yamaha YM3014B | Serial Input Floating D/A Converter | - |
| **PSG Sound**| Philips SAA1099 | 6-Voice Stereo Sound Generator | 7.15909 MHz / 8 MHz |
| **Flash ROM**| Microchip SST39SF040 | 512 KB CMOS Multi-Purpose Flash (DIP-32) | 70 ns |
| **SRAM** | Alliance AS6C4008-55PCN | 512 KB Low Power CMOS Static RAM (DIP-32) | 55 ns |
| **RTC** | Maxim DS3231 | Real-Time Clock with TCXO (I2C) | 400 kHz max |
| **EEPROM** | AT24C32 | 32 Kbit (4 KB) Serial EEPROM (I2C) | 400 kHz max |

---

## Memory Architecture & MMU

The computer integrates a custom hardware Memory Management Unit (**MMU**) that expands the Z80's native 64 KB address range across 1 MB of physical memory:
- **512 KB Flash ROM** (divided into 32 x 16 KB banks, Bank `0x00` to `0x1F`)
- **512 KB Static RAM** (divided into 32 x 16 KB banks, Bank `0x00` to `0x1F`)

### Logical Memory Map

The 64 KB logical CPU address space is segmented into four 16 KB pages:

```
+------------------+ 0xFFFF
|      Page 3      | 16 KB Window: System RAM, Stacks, Monitor Variables, Ring Buffers
|  0xC000 - 0xFFFF | (Default: RAM Bank 3)
+------------------+ 0xC000
|      Page 2      | 16 KB Window: Expansion RAM / Data Buffers / Heap
|  0x8000 - 0xBFFF | (Default: RAM Bank 2)
+------------------+ 0x8000
|      Page 1      | 16 KB Window: User Program Space (`PROGRAM_BASE_ADDRESS` = $4000)
|  0x4000 - 0x7FFF | (Default: RAM Bank 1)
+------------------+ 0x4000
|      Page 0      | 16 KB Window: Reset Vector, Monitor v2 ROM, Jump Table
|  0x0000 - 0x3FFF | (Default: ROM Bank 0)
+------------------+ 0x0000
```

### MMU Registers

The MMU is controlled via I/O ports `$70` to `$74`:

| Port | Register Name | R/W | Function |
| :--- | :--- | :--- | :--- |
| **`0x70`** | `MMU_PAGE0_SET` | Write | Configures 16 KB Page 0 (`$0000-$3FFF`) |
| **`0x71`** | `MMU_PAGE1_SET` | Write | Configures 16 KB Page 1 (`$4000-$7FFF`) |
| **`0x72`** | `MMU_PAGE2_SET` | Write | Configures 16 KB Page 2 (`$8000-$BFFF`) |
| **`0x73`** | `MMU_PAGE3_SET` | Write | Configures 16 KB Page 3 (`$C000-$FFFF`) |
| **`0x74`** | `MMU_ACTIVATE` | Write | Latches and applies bank configuration |
| **`0x70`** | `MMU_READ` | Read | Reads back current active configuration |

#### Page Control Byte Format

```
  Bit 7      Bit 6      Bit 5      Bit 4      Bit 3      Bit 2      Bit 1      Bit 0
+----------+----------+----------+----------+----------+----------+----------+----------+
| ROM/RAM  |    0     |    0     |  Bank 4  |  Bank 3  |  Bank 2  |  Bank 1  |  Bank 0  |
+----------+----------+----------+----------+----------+----------+----------+----------+
```
- **Bit 7 (`ROM/RAM`)**:
  - `0` (`MMU_ROM_SELECT`): Selects **Flash ROM**.
  - `1` (`MMU_RAM_SELECT` = `$80`): Selects **SRAM**.
- **Bits 4..0**: Bank index (`0x00` to `0x1F`, 0..31) selecting the 16 KB physical bank.

### System RAM Allocation (Page 3)

| Address Range | Size | Allocation / Description |
| :--- | :--- | :--- |
| `0xC000 - 0xC001` | 2 bytes | Interrupt Vector (`INTERRUPT_VECTOR`) |
| `0xC002 - 0xC00D` | 12 bytes | File System Context (`DRIVE_LETTER`, `FILE_SYSTEM`, etc.) |
| `0xC00E - 0xC058` | ~75 bytes| Line Editor Buffers (`LINE_EDIT_BUFFER_ADDRESS`) |
| `0xC068 - 0xC0B0` | ~72 bytes| Keyboard Scan & State Ring Buffer |
| `0xC0B1 - 0xC131` | 128 bytes| STDIO Streams & Scroll Memory |
| `0xC132 - 0xC134` | 3 bytes | PIO Port A/B Cache & Status |
| `0xC135 - 0xC154` | ~32 bytes| File System API Context & Parameters |
| `0xC155 - 0xC354` | 512 bytes| FAT16 Disk Control Block & Sector Buffer (`FAT_BUFFER`) |
| `0xC355 - 0xFEFF` | ~15 KB | Free Operating RAM / Working Buffers |
| `0xFF00` | - | **Top of Stack (`STACK_TOP`)** |

---

## I/O Port Map

The system uses full 8-bit port addressing decoded via 74HCT logic:

| Port Range | Device | Register / Line | Description |
| :--- | :--- | :--- | :--- |
| **`0x00`** | **PIO** | `PIO_DATA_A` | PIO Port A Data |
| **`0x01`** | **PIO** | `PIO_DATA_B` | PIO Port B Data (Bit-banged SPI & I2C lines) |
| **`0x02`** | **PIO** | `PIO_CTRL_A` | PIO Port A Control Register |
| **`0x03`** | **PIO** | `PIO_CTRL_B` | PIO Port B Control Register |
| **`0x10`** | **SIO** | `SIO_DATA_A` | Channel A Data (Terminal Serial Console) |
| **`0x11`** | **SIO** | `SIO_DATA_B` | Channel B Data (Auxiliary / SerialFS) |
| **`0x12`** | **SIO** | `SIO_CTRL_A` | Channel A Control / Status Registers (WR0-WR5, RR0-RR2) |
| **`0x13`** | **SIO** | `SIO_CTRL_B` | Channel B Control / Status Registers |
| **`0x20`** | **CTC** | `CTC_CHANNEL_0`| Channel 0: General Purpose / User Timer |
| **`0x21`** | **CTC** | `CTC_CHANNEL_1`| Channel 1: Baud Generator for SIO Channel A (115,200 baud) |
| **`0x22`** | **CTC** | `CTC_CHANNEL_2`| Channel 2: Baud Generator for SIO Channel B (115,200 baud) |
| **`0x23`** | **CTC** | `CTC_CHANNEL_3`| Channel 3: Down-counter / Millisecond System Timer |
| **`0x30`** | **SAA1099** | `SAA1099_DATA` | Data Port (Write sound parameter data) |
| **`0x31`** | **SAA1099** | `SAA1099_REG` | Address Port (Select register `$00-$1C`) |
| **`0x40`** | **V9938** | `VRAM_DATA` | Port #0: VRAM Data Read/Write Port |
| **`0x41`** | **V9938** | `VRAM_ADDR` / `VDP_STAT` | Port #1: VRAM Address Setup & Status Register Read |
| **`0x42`** | **V9938** | `VDP_PAL_REG` | Port #2: Color Palette Register |
| **`0x43`** | **V9938** | `VDP_REG_INDIR` | Port #3: Indirect Register Access (OTIR streaming) |
| **`0x50`** | **YM3812** | `YM_ADDR` | Register Address Select / Status Flag Read |
| **`0x51`** | **YM3812** | `YM_DATA` | Register Data Write |
| **`0x60`** | **Keyboard**| `KEYBOARD_IO` | Matrix Column Strobe & Modifier Input Latch |
| **`0x70`** | **MMU** | `MMU_PAGE0_SET` | Page 0 (`$0000-$3FFF`) Bank Select / Status Read |
| **`0x71`** | **MMU** | `MMU_PAGE1_SET` | Page 1 (`$4000-$7FFF`) Bank Select |
| **`0x72`** | **MMU** | `MMU_PAGE2_SET` | Page 2 (`$8000-$BFFF`) Bank Select |
| **`0x73`** | **MMU** | `MMU_PAGE3_SET` | Page 3 (`$C000-$FFFF`) Bank Select |
| **`0x74`** | **MMU** | `MMU_ACTIVATE` | MMU Configuration Latch Trigger |

---

## Peripherals & Subsystems

### Z80 CTC (Counter/Timer)

The CTC channels are clocked directly from the system clock and dedicated as follows:
- **Channel 1 (SIO A Baud Clock)**: Configured in Counter Mode with prescaler 16, time constant = `1` to generate a 115,200 baud serial clock on SIO Channel A.
- **Channel 2 (SIO B Baud Clock)**: Configured for SIO Channel B baud rate generation.
- **Channel 3 (System Down-Counter)**: Auto-reloading counter (time constant = `100`), readable on-the-fly via `IN A, (CTC_CHANNEL_3)` for precision timing and delay loops.

### Z80 SIO (Serial I/O)

- **Channel A**: Dedicated primary console (Standard I/O). Configured for 8 data bits, 1 stop bit, no parity (8N1), RTS/DTR handshaking asserted.
- **Channel B**: Auxiliary serial channel used for `SerialFS` disk protocol and PC uploads.

### Z80 PIO (SPI & I2C Bus)

PIO Port B is configured in **Mode 3 (Bit Control Mode)** (`PIO_MODE3_CONTROL = 0xCF`, configuration byte `0x87`):

```
  Bit 7      Bit 6      Bit 5      Bit 4      Bit 3      Bit 2      Bit 1      Bit 0
+----------+----------+----------+----------+----------+----------+----------+----------+
|   MISO   |   MOSI   |   SCLK   |   CS1    |   CS2    | Reserved | I2C SCL  | I2C SDA  |
| (Input)  | (Output) | (Output) | (Output) | (Output) |    -     | (Output) | (In/Out) |
+----------+----------+----------+----------+----------+----------+----------+----------+
```
- **SPI Bus**: Bit 7 (MISO), Bit 6 (MOSI), Bit 5 (SCLK), Bit 4 (SD Card 1 CS), Bit 3 (SD Card 2 CS). Transmits up to ~150-200 KB/s through optimized Z80 unrolled loops.
- **I2C Bus**: Bit 0 (SDA), Bit 1 (SCL) implement bit-banged multi-device I2C with software acknowledgment detection.

### Video Processor: Yamaha V9938

The V9938 provides video display output via RGB:
- **Default Display Mode**: **Text Mode 2 (T2)**
  - Resolution: **80 columns x 24 rows** (or 80x26).
  - VRAM: Multiport dynamic RAM (TMS4464).
  - Text Color: White foreground (`$F`) on Blue background (`$4`).
  - Tables: Pattern Name Table at `$0000`, Color Table at `$0A00`, Pattern Generator at `$0800`.
  - Built-in character blinking (`R#12` blink color, `R#13` blink rate).
  - Hardware accelerated block copy and fill commands (`HMMV`, `LMMV`).

### Sound Generator: Yamaha YM3812 (OPL2)

- 9 channels of 2-operator FM synthesis or 6 FM channels + 5 rhythm instruments.
- 4 selectable operator waveforms (Sine, Half-Sine, Absolute Sine, Pulse).
- Programmable Attack / Decay / Sustain / Release (ADSR) envelope generators.
- Software driver includes:
  - Automatic channel allocation (`YM_CHANNEL_SELECT`) and release (`YM_CHANNEL_DESELECT`).
  - Frequency calculation table (`YM_FREQ_TABLE`) converting note/octave values into F-Number and Block registers.
  - Instrument parameter presets (Grand Piano, Bass, Strings, Brass).
  - Mandatory delay loops: 3.3 µs between address and data writes, 23 µs between register writes.

### Sound Generator: Philips SAA1099

- 6 independent sound generator channels with 8-octave frequency range.
- Independent volume control per channel (16 levels left, 16 levels right for true stereo panning).
- 2 noise generators (3 frequencies + variable noise source).
- 2 envelope controllers for advanced effects.
- Direct port access at `$30` (Data) and `$31` (Address).

### Keyboard & Keypad Interface

- Custom scanned matrix connected to port `$60`.
- Scanned sequentially with row and column decoders.
- Dedicated modifier key detection (Shift, Ctrl, Alt).
- Circular FIFO ring buffer to prevent lost keystrokes during disk or video activity.
- Dual event handler architecture: invokes user-defined pointers on `KEY_PRESSED` and `KEY_RELEASED`.

### Real-Time Clock & EEPROM (I2C)

- **DS3231 RTC** at I2C address `0xD0`: Provides BCD real-time clock (seconds, minutes, hours, day, date, month, year) with temperature-compensated crystal.
- **AT24C32 EEPROM** at I2C address `0xAE`: 4 KB non-volatile memory for system calibration, user settings, and boot parameters.

### Storage & Filesystems (FAT16 & SerialFS)

The operating environment provides an abstracted File System API (`fs_api.asm`) addressing multiple drive letters:
- **`A:` Drive**: `SerialFS` - Host-linked serial file system over SIO.
- **`B:` Drive**: `EEPROM` - Internal I2C EEPROM storage.
- **`C:` Drive**: Primary MicroSD Card formatted in **FAT16** (MBR partition, BPB parsing, 512-byte sector cache, cluster chain traversal).
- **`D:` Drive**: Secondary MicroSD Card slot.

---

## Monitor v2 Operating System

**Monitor v2** is the onboard interactive operating system and command interpreter stored in Flash ROM Bank 0.

### Built-in Commands

| Command | Syntax | Description |
| :--- | :--- | :--- |
| **`A:` / `B:` / `C:` / `D:`** | `a:`, `b:`, `c:`, `d:` | Switch active drive letter |
| **`ls`** | `ls [path]` | List files in current or specified directory |
| **`cd`** | `cd <dirname>` | Change current working directory |
| **`cwd`** | `cwd` | Print current working directory |
| **`cat`** | `cat <filename>` | Display contents of a text file |
| **`load`** | `load <file> <addr>` | Load binary file into memory at specified address |
| **`ldtx`** | `ldtx <file> <addr>` | Load ASCII text file into memory |
| **`write`**| `write <file> <addr> <len>`| Write memory range to file |
| **`run`**  | `run <filename>` | Load binary to `$4000` and execute |
| **`exec`** | `exec <address>` | Jump to executable code at hexadecimal address |
| **`dump`** | `dump <addr> [len]` | Hexadecimal and ASCII memory dump (16 bytes/line) |
| **`peek`** | `peek <addr>` | Read and display a single byte from memory |
| **`poke`** | `poke <addr> <val>`| Write a single byte to memory |
| **`clk`**  | `clk` | Read and display real-time clock date & time |
| **`setclk`**| `setclk <YYMMDDhhmmss>`| Set DS3231 RTC date and time |
| **`clrscr`**| `clrscr` | Clear the V9938 screen |
| **`echo`** | `echo <text>` | Print string to current output stream |
| **`help`** / **`?`** | `help` | Display command help summary |

### STDIO Redirection

Monitor v2 features a unified I/O stream model controlled via `STDIO_STREAM_SELECT` (`$C0C5`):
- `STREAM_OUT_VDP`: Output to V9938 80-column display.
- `STREAM_OUT_SERIAL`: Output to SIO Channel A.
- `STREAM_IN_KEYBOARD`: Input from matrix keyboard.
- `STREAM_IN_SERIAL`: Input from serial terminal.

---

## Development Toolchain (sjmasmplus)

The software suite is assembled using **`sjmasmplus`**, a modern, multi-pass Z80 macro cross-assembler.

### Assembler Configuration

All assembly source files use standard Z80 mnemonics with `sjmasmplus` directives:
- Output flags: `--raw=<file>.bin` to output raw machine code binaries.
- Listing flags: `--lst=<file>.lst` to generate symbolic memory and opcode listings.

Command syntax:
```bash
sjmasmplus main.asm --raw=main.bin --lst=main.lst
```

### VS Code Integration

Pre-configured build tasks are located in `.vscode/tasks.json`:
- **`Assemble Z80`** (`Ctrl+Shift+B`): Runs `sjmasmplus.exe` on the active file.
- **`Upload ROM`**: Calls `uploadRom.py` to burn the generated `.bin` into the Flash ROM via an Arduino Mega programmer.
- **`Upload File to Z80`**: Calls `uploadFile.py` to transmit the binary directly to the running Z80 system via SIO serial.

### Flashing & Transfer Scripts

- **`uploadRom.py`**:
  ```bash
  python uploadRom.py asm/monitorv2/monitorv2.bin
  ```
  Connects to the Arduino Mega EEPROM programmer over USB serial at 115,200 baud, executes sector erase (`e`), and writes the binary image into the SST39SF040 Flash chip.

- **`uploadFile.py`**:
  ```bash
  python uploadFile.py program.bin
  ```
  Streams raw binary bytes over serial to the Monitor v2 serial receive loader.

- **`serialFS.py`**:
  ```bash
  python serialFS.py
  ```
  Runs a host-side server exposing a folder on your PC as Drive `A:` for the Z80 computer over serial.

---

## Code Examples

### 1. Program Skeleton

```assembly
; ==============================================================================
; Minimal user program skeleton for sjmasmplus
; Originates at $4000 (Page 1 - RAM Bank 1)
; ==============================================================================
    DEVICE NOSLOT64

    ORG 0x4000

    JP Start

    INCLUDE "lib/stdio.asm"
    INCLUDE "monitorv2/memoryMapv2.inc"

Start:
    ; Print message using Monitor STDIO routines
    LD HL, (CURSOR_IDX)
    LD DE, HelloMsg
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    RET

HelloMsg:
    DB "Hello from Z80 Homebrew Computer!", 0x00
```

### 2. Playing a Note on the YM3812 (OPL2)

```assembly
; ==============================================================================
; Play a note on YM3812 Channel 0 using Grand Piano instrument
; ==============================================================================
    INCLUDE "Tracker/ym3812driver.asm"

PlayNote:
    CALL YM_RESET               ; Clear all FM registers
    CALL YM_INIT_CHANNELS       ; Load default instruments into memory

    ; Set Frequency: Channel 0, Note Index 9 (A-440), Octave Block 4
    LD C, 0                     ; Channel 0
    LD E, 9                     ; Note index (A)
    LD B, 4                     ; Octave 4
    CALL YM_SET_FREQ

    ; Gate note on
    LD C, 0
    CALL YM_GATE_ON

    ; Delay loop
    LD BC, 0xFFFF
.delay:
    DEC BC
    LD A, B
    OR C
    JR NZ, .delay

    ; Gate note off
    LD C, 0
    CALL YM_GATE_OFF
    RET
```

### 3. SAA1099 Tone Initialization

```assembly
; ==============================================================================
; Output a 440 Hz square wave on SAA1099 Voice 0 (Stereo Center)
; ==============================================================================
SAA_DATA EQU 0x30
SAA_ADDR EQU 0x31

InitSAA:
    ; Enable sound output on all channels
    LD A, 0x1C                  ; All Channels Enable Register
    OUT (SAA_ADDR), A
    LD A, 0x01                  ; Enable sound
    OUT (SAA_DATA), A

    ; Set Channel 0 Volume (Full Left & Full Right: $FF)
    LD A, 0x00                  ; Channel 0 Amplitude
    OUT (SAA_ADDR), A
    LD A, 0xFF
    OUT (SAA_DATA), A

    ; Set Frequency Octave for Channel 0 & 1
    LD A, 0x10                  ; Octave Register for Channels 0 & 1
    OUT (SAA_ADDR), A
    LD A, 0x04                  ; Octave 4
    OUT (SAA_DATA), A

    ; Set Frequency Tone byte
    LD A, 0x08                  ; Channel 0 Tone Frequency
    OUT (SAA_ADDR), A
    LD A, 0xCD                  ; Pitch value
    OUT (SAA_DATA), A
    RET
```

### 4. MMU Bank Switching

```assembly
; ==============================================================================
; Switch Page 1 ($4000-$7FFF) to SRAM Bank 5
; ==============================================================================
    INCLUDE "lib/MMU.asm"

SwitchBank:
    LD A, 5                     ; Bank #5
    LD B, MMU_RAM_SELECT        ; Select RAM ($80)
    CALL MMU_SetPage1           ; Writes to port $71

    OUT (MMU_ACTIVATE), A       ; Latch new configuration
    RET
```

---

## License & Credits

- Designed, built, and programmed as a custom hardware retro computing project.
- Assembled with [sjmasmplus](https://github.com/z00m128/sjasmplus).
