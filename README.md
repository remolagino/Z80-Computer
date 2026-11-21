# Z80 Homebrew Computer (MainBoard v2)

A modular 8-bit homebrew microcomputer based on the **Zilog Z80 CPU**, featuring the complete Z80 peripheral family (**PIO**, **SIO**, **CTC**), a custom **MMU** with 1 MB physical address space, an advanced **Yamaha V9938 MSX2** video processor, and a dual sound engine combining **Yamaha YM3812 (OPL2)** FM synthesis and **Philips SAA1099** 6-voice stereo audio.

---

## Table of Contents

- [Overview](#overview)
- [System Architecture](#system-architecture)
- [Schematic Directory & Hardware Sheets](#schematic-directory--hardware-sheets)
- [Memory Architecture & Hardware MMU](#memory-architecture--hardware-mmu)
  - [Logical Memory Map](#logical-memory-map)
  - [MMU Circuit Design (Dual 74LS670)](#mmu-circuit-design-dual-74ls670)
  - [MMU Registers & Control Format](#mmu-registers--control-format)
  - [Cartridge Bus & Bank Intercept](#cartridge-bus--bank-intercept)
  - [System RAM Allocation (Page 3)](#system-ram-allocation-page-3)
- [Complete I/O Port Map](#complete-io-port-map)
- [Subsystems & Hardware Implementation](#subsystems--hardware-implementation)
  - [1. Z80 CPU & Power-On Reset Circuit](#1-z80-cpu--power-on-reset-circuit)
  - [2. Z80 CTC (Counter/Timer & Baud Generator)](#2-z80-ctc-countertimer--baud-generator)
  - [3. Z80 SIO & Dual USB Type-C Interface (CH340N)](#3-z80-sio--dual-usb-type-c-interface-ch340n)
  - [4. Z80 PIO: SNES Gamepads, SPI & I2C Bus](#4-z80-pio-snes-gamepads-spi--i2c-bus)
  - [5. Video Processor: Yamaha V9938 with 128 KB VRAM](#5-video-processor-yamaha-v9938-with-128-kb-vram)
  - [6. Dual Sound Engine & Active Op-Amp Mixer](#6-dual-sound-engine--active-op-amp-mixer)
  - [7. Keyboard Matrix & Status LED Latches](#7-keyboard-matrix--status-led-latches)
  - [8. Real-Time Clock (DS3231) & EEPROM (AT24C32)](#8-real-time-clock-ds3231--eeprom-at24c32)
  - [9. Dual MicroSD Storage & FAT16 Filesystem](#9-dual-microsd-storage--fat16-filesystem)
  - [10. Power Supply & Circuit Protection](#10-power-supply--circuit-protection)
- [Monitor v2 Operating System](#monitor-v2-operating-system)
  - [Built-in Commands](#built-in-commands)
  - [Drive Subsystem](#drive-subsystem)
  - [STDIO Stream Redirection](#stdio-stream-redirection)
- [Development Toolchain (sjmasmplus)](#development-toolchain-sjmasmplus)
  - [Assembler Configuration](#assembler-configuration)
  - [VS Code Integration](#vs-code-integration)
  - [Flashing & Transfer Scripts](#flashing--transfer-scripts)
- [Assembly Code Examples](#assembly-code-examples)
  - [1. Program Skeleton](#1-program-skeleton)
  - [2. Playing a Note on the YM3812 (OPL2)](#2-playing-a-note-on-the-ym3812-opl2)
  - [3. SAA1099 Stereo Tone Generation](#3-saa1099-stereo-tone-generation)
  - [4. MMU Bank Switching](#4-mmu-bank-switching)

---

## Overview

The **Z80 MainBoard v2** is a modular retro computer providing:
- **CMOS Z80 CPU** running at 10.000 MHz.
- **512 KB Flash ROM** (Microchip SST39SF040) and **512 KB high-speed SRAM** (Alliance AS6C4008, 55 ns).
- **Zero-Wait-State Hardware MMU** implemented with dual **74LS670** 4x4 register files, segmenting memory into four 16 KB windows mapped to 32 ROM or 32 RAM banks.
- **42-pin Cartridge Expansion Slot** (CN8) with dynamic onboard ROM bank swap (`CART_ROM_SWAP`).
- **Yamaha V9938 MSX2 Video Display Processor** with **128 KB VRAM** (4x TMS4464 DRAMs), supporting 80-column text (Mode T2), 512x212/256x212 bitmap modes, hardware color palette, and RGB/Composite Sync output via standard Mini-DIN 6 connector.
- **Dual Sound Engine**:
  - **Yamaha YM3812 (OPL2)**: 9 FM channels, multiple waveforms, rhythm mode, and dedicated **Yamaha YM3014B** DAC.
  - **Philips SAA1099**: 6 stereo tone channels, 2 noise generators, and 2 envelope controllers.
- **Active Analog Stereo Mixer**: Dual **TL072CP** low-noise JFET op-amps combining SAA1099 stereo and YM3812 mono audio with individual level trim potentiometers and standard 3.5mm stereo output jack.
- **Z80 CTC**: 4-channel counter/timer fed by an independent **1.8432 MHz** baud oscillator for precise 115,200 baud serial clocking.
- **Z80 SIO/2 with Onboard Dual USB Type-C**: Two **WCH CH340N** USB-to-UART converters providing direct plug-and-play USB connection for Terminal Console (Channel A) and SerialFS / PC file transfer (Channel B).
- **Z80 PIO**: Software-driven high-speed SPI (supporting dual MicroSD cards with native FAT16), I2C bus (DS3231 RTC & AT24C32 EEPROM), and **dual SNES gamepad connectors**.
- **Keyboard Subsystem**: Custom scanned alphanumeric matrix keyboard with dedicated status LED flip-flop latches (Caps Lock / Activity).


---

## System Architecture

```
                                  +----------------------------------------------+
                                  |            Zilog Z80 CPU (10 MHz)            |
                                  +----------------------------------------------+
                                        |                 |                |
                                +---------------+ +---------------+ +---------------+
                                |  Address Bus  | |   Data Bus    | |  Control Bus  |
                                |   (A0-A15)    | |    (D0-D7)    | | (/RD, /WR...) |
                                +---------------+ +---------------+ +---------------+
                                        |                 |                |
   +--------------------+---------------+-----------------+----------------+--------------------+
   |                    |                                 |                |                    |
+---------+        +---------+                       +---------+      +---------+          +---------+
|   MMU   |        | 74LS138 |                       | Z80 CTC |      | Z80 SIO |          | Z80 PIO |
| 2x670   |        | Address |                       |  (10M/  |      | Dual    |          | Gamepads|
| $70-$74 |        | Decoder |                       | 1.843M) |      | Channel |          | SPI/I2C |
+---------+        +---------+                       +---------+      +---------+          +---------+
   |   |             |  |  |                              |                |                    |
   |   |       /IORQ |  |  | /CSx                  Baud Clocks         Dual CH340N          +---+---+
   |   |       Lines |  |  |                              |            (USB Type-C)         |       |
   |   |             |  |  +---------------+              v                |            Dual SNES Dual SD
   |   +--------+    |  +-------------+    |          +-------+      +-----------+      Gamepads  FAT16
   |            |    |                |    |          | SIO_A |      | USB2 (A)  |       (JST)    (SPI)
+---------+ +---------+         +--------+ |          +-------+      +-----------+          |       |
|512K Flash|512K SRAM |         | V9938  | |          | SIO_B |      | USB1 (B)  |      DS3231  AT24C32
|SST39SF  |AS6C4008  |         | MSX2   | |          +-------+      +-----------+       RTC    EEPROM
+---------+ +---------+         |  VDP   | |
     ^                          +--------+ |
     |                               |     |
42-Pin Cartridge Slot (CN8)      128K VRAM |
with Auto ROM Bank Swap        (4xTMS4464) |
                                     |     |
                               RGB Mini-DIN|
                                     |     |
            +------------------------+-----+-------------------------+
            |                                                        |
    +-----------------+                                      +-----------------+
    |  Yamaha YM3812  |                                      | Philips SAA1099 |
    | (OPL2 FM Synth) |                                      |  (6-Voice PSG)  |
    +-----------------+                                      +-----------------+
            |                                                        |
    +-----------------+                                              | Left / Right
    |   YM3014B DAC   |                                              | Audio Lines
    +-----------------+                                              |
            | (Mono)                                                 |
            +------------------------+      +------------------------+
                                     |      |
                                     v      v
                        +----------------------------------+
                        |  Active Dual Op-Amp Stereo Mixer |
                        |       (2x TL072CP + Pots)        |
                        +----------------------------------+
                                         |
                                         v
                            3.5mm Stereo Jack (CN3)
```

---

## Schematic Directory & Hardware Sheets

The design files are located in [`schematics/`](file:///c:/Users/remol/Documents/Z80-Computer/schematics) :

| Sheet | File Name | Principal Components | Functional Description |
| :---: | :--- | :--- | :--- |
| **1** | [`SCH_Main Board_1-CPU & Memory.pdf`](file:///c:/Users/remol/Documents/Z80-Computer/schematics/SCH_Main%20Board_1-CPU%20&%20Memory_2026-11-21.pdf) | U1 (Z80 CPU), U2 (SST39SF040), U3 (AS6C4008), OSC1 (10 MHz), U45 (74AHCT1G14), Q1 (PN2222), CN8 (ER42BGFBK) | Z80 CPU core, 512K Flash ROM, 512K SRAM, 10 MHz oscillator, Schmitt trigger power-on reset circuit, and 42-pin Cartridge Bus. |
| **2** | [`SCH_Main Board_2-PIO-SIO-CTC.pdf`](file:///c:/Users/remol/Documents/Z80-Computer/schematics/SCH_Main%20Board_2-PIO-SIO-CTC_2026-11-21.pdf) | U8 (Z80 PIO), U10 (Z80 SIO/2), U11 (Z80 CTC), U9 (74LS138), OSC2 (1.8432 MHz), U29/H1 (SD 1/2), U46/U47 (SNES) | Z80 peripheral trio, 74LS138 I/O address decoding, 1.8432 MHz baud rate clock, dual MicroSD sockets, RTC header, and dual SNES gamepad headers. |
| **3** | [`SCH_Main Board_3-YM3812.pdf`](file:///c:/Users/remol/Documents/Z80-Computer/schematics/SCH_Main%20Board_3-YM3812_2026-11-21.pdf) | U6 (YM3812 OPL2), U7 (YM3014B DAC), OSC3 (3.579545 MHz), U16 (TL072CP) | 9-channel FM synthesizer, 3.58 MHz NTSC color burst crystal clock, serial floating-point DAC, and first-stage JFET buffer/filter. |
| **4** | [`SCH_Main Board_4-Mixer.pdf`](file:///c:/Users/remol/Documents/Z80-Computer/schematics/SCH_Main%20Board_4-Mixer_2026-11-21.pdf) | U27 (TL072CP), U28 (TL072CP), R29/R30/R31 (10k Trimpots), CN3 (PJ-328A0-B) | Active 2-stage stereo summing amplifier, virtual ground generator (`AGND`), low-pass filter (27pF/47pF), and 3.5mm headphone/line-out jack. |
| **5** | [`SCH_Main Board_5-SAA1099.pdf`](file:///c:/Users/remol/Documents/Z80-Computer/schematics/SCH_Main%20Board_5-SAA1099_2026-11-21.pdf) | U22 (Philips SAA1099), OSC4 (8.000 MHz), Low-Pass RC Network | 6-channel stereo sound generator, dedicated 8 MHz canned oscillator, and stereo output biasing networks. |
| **6** | [`SCH_Main Board_6-V9938.pdf`](file:///c:/Users/remol/Documents/Z80-Computer/schematics/SCH_Main%20Board_6-V9938_2026-11-21.pdf) | U17 (Yamaha V9938), U18–U21 (4x TMS4464), X1 (21.47727 MHz), Q6–Q9 (2SC1815-GR), U23 (74LS32), PS1 (Mini-DIN 6), P2 | MSX2 VDP, 128 KB VRAM with dual CAS banks, 21.477 MHz crystal, 75Ω NPN video output drivers, Mini-DIN 6 RGB jack, and 16-pin keyboard matrix header. |
| **7** | [`SCH_Main Board_7-Serial Adapter CH340.pdf`](file:///c:/Users/remol/Documents/Z80-Computer/schematics/SCH_Main%20Board_7-Serial%20Adapter%20CH340_2026-11-21.pdf) | U50 (CH340N for SIO Channel A), U24 (CH340N for SIO Channel B), USB1 & USB2 (UX-150-ARG4 Type-C) | Onboard dual USB Type-C serial adapters with 22Ω damping resistors and independent VBUS decoupling. |
| **8** | [`SCH_Main Board_8-MMU.pdf`](file:///c:/Users/remol/Documents/Z80-Computer/schematics/SCH_Main%20Board_8-MMU_2026-11-21.pdf) | U34 (74LS670), U35 (74LS670), U38 (74LS74), U33 (74LS541), U41 (74LS14), U43/U44 (74LS32) | Hardware MMU built from dual 4x4 register files, configuration latch, bus readback transceiver, and cartridge swap multiplexer. |
| **9** | [`SCH_Main Board_9-9. Keyboard Led.pdf`](file:///c:/Users/remol/Documents/Z80-Computer/schematics/SCH_Main%20Board_9-9.%20Keyboard%20Led_2026-11-21.pdf) | U48 (74LS74), CN9 (JST-PH 3-pin B3B-PH-K-S), R75/R76 (500Ω) | Dual D-Flip-Flop latching keyboard status LEDs (Caps Lock / Num Lock / Activity) driven from PIO Port A. |
| **10**| [`SCH_Main Board_10-Power.pdf`](file:///c:/Users/remol/Documents/Z80-Computer/schematics/SCH_Main%20Board_10-Power_2026-11-21.pdf) | F1 (RXEF110-2 PTC Fuse), L2 (CBM453215 Choke), C67 (470µF Bulk Cap), CN4/CN6/CN7 (JST-XH 2-pin) | Overcurrent protection, high-frequency EMI power filtering, bulk decoupling, and external DC power input headers. |

---

## Memory Architecture & Hardware MMU

### Logical Memory Map

The Z80 address space (`$0000` to `$FFFF`) is partitioned into four independent 16 KB windows:

```
+------------------+ 0xFFFF
|      Page 3      | 16 KB Window: System RAM, Stacks, Monitor Variables, Ring Buffers
|  0xC000 - 0xFFFF | (Default: RAM Bank 3)
+------------------+ 0xC000
|      Page 2      | 16 KB Window: User Data / Heap / Buffers
|  0x8000 - 0xBFFF | (Default: RAM Bank 2)
+------------------+ 0x8000
|      Page 1      | 16 KB Window: User Code / Programs (`PROGRAM_BASE_ADDRESS` = $4000)
|  0x4000 - 0x7FFF | (Default: RAM Bank 1)
+------------------+ 0x4000
|      Page 0      | 16 KB Window: Boot ROM / Interrupt Vectors / Jump Table
|  0x0000 - 0x3FFF | (Default: ROM Bank 0)
+------------------+ 0x0000
```

### MMU Circuit Design (Dual 74LS670)

The MMU on Sheet 8 uses two **74LS670** 4x4 Register Files (U34 and U35):
- **Dual-Port Asynchronous Translation**: The registers have completely separate write and read ports.
  - **Read Port (Address Translation)**: Read addresses `RA` and `RB` are hardwired to CPU address lines `ADDR14` and `ADDR15`. Whenever the CPU accesses memory, the register file asynchronously emits the stored bank bits on outputs `Q1..Q4` onto extended address lines `E_ADDR[14:18]`, plus ROM/RAM select (`E_ADDR19`) and expansion (`E_ADDR20`). **Translation latency is under 25 ns, eliminating the need for CPU wait states.**
  - **Write Port (Configuration)**: Write addresses `WA` and `WB` are wired to I/O address lines `ADDR0` and `ADDR1`. A write to port `$70-$73` asserts `/IORQ_70` and `/WR`, latching data bus lines `D0..D7` into the corresponding page register.
- **MMU Activation Latch (U38)**: Flip-flop U38 (74LS74) latches the configuration on an `OUT (0x74), A` strobe.
- **MMU Status Readback (U33)**: An octal 3-state buffer **74LS541** connects to the extended lines, allowing the operating system to read back the active page configuration via `IN A, (0x70)`.

### MMU Registers & Control Format

| Port | Register Name | R/W | Function |
| :---: | :--- | :---: | :--- |
| **`0x70`** | `MMU_PAGE0_SET` | W | Configures 16 KB Page 0 (`$0000-$3FFF`) |
| **`0x71`** | `MMU_PAGE1_SET` | W | Configures 16 KB Page 1 (`$4000-$7FFF`) |
| **`0x72`** | `MMU_PAGE2_SET` | W | Configures 16 KB Page 2 (`$8000-$BFFF`) |
| **`0x73`** | `MMU_PAGE3_SET` | W | Configures 16 KB Page 3 (`$C000-$FFFF`) |
| **`0x74`** | `MMU_ACTIVATE` | W | Triggers activation latch (U38) to apply settings |
| **`0x70`** | `MMU_READ` | R | Reads active configuration via 74LS541 buffer |

#### Configuration Byte Format (Written to Ports `$70-$73`)

```
  Bit 7      Bit 6      Bit 5      Bit 4      Bit 3      Bit 2      Bit 1      Bit 0
+----------+----------+----------+----------+----------+----------+----------+----------+
| ROM/RAM  |  Ext_20  |    0     |  Bank 4  |  Bank 3  |  Bank 2  |  Bank 1  |  Bank 0  |
+----------+----------+----------+----------+----------+----------+----------+----------+
```
- **Bit 7 (`ROM/RAM`)**:
  - `0` (`MMU_ROM_SELECT`): Selects **Flash ROM** (`CE_ROM_MB` active).
  - `1` (`MMU_RAM_SELECT` = `$80`): Selects **SRAM** (`CE_RAM` active).
- **Bits 4..0**: Bank index (`0x00` to `0x1F`, 0..31) selecting one of the 32 physical 16 KB banks.

### Cartridge Bus & Bank Intercept

The 42-pin expansion port CN8 incorporates dedicated signals for cartridge expansion:
- `CART_ROM_SWAP` (Pin 4): When pulled high or asserted by a cartridge, U44 gates `CE_ROM_MB` off and routes memory requests to `CE_ROM_CART` (Pin 2). This allows external cartridges to instantly take over the boot vector and Page 0 without flashing the onboard chip.

### System RAM Allocation (Page 3)

| Address Range | Size | Allocation / Description |
| :--- | :--- | :--- |
| `0xC000 - 0xC001` | 2 bytes | Interrupt Vector Table Pointer (`INTERRUPT_VECTOR`) |
| `0xC002 - 0xC00D` | 12 bytes | File System Context (`DRIVE_LETTER`, `FILE_SYSTEM`, command vectors) |
| `0xC00E - 0xC058` | 75 bytes | Line Editor Buffer (`LINE_EDIT_BUFFER_ADDRESS`) |
| `0xC068 - 0xC0B0` | 72 bytes | Keyboard Matrix Scan States & Ring Buffer |
| `0xC0B1 - 0xC131` | 128 bytes| STDIO Stream Configuration & Screen Scroll Memory |
| `0xC132 - 0xC134` | 3 bytes | PIO Port A & Port B Cached State |
| `0xC135 - 0xC154` | 32 bytes | FAT16 / SerialFS API File Context |
| `0xC155 - 0xC354` | 512 bytes| FAT16 Disk Control Block & 512-byte Sector Buffer (`FAT_BUFFER`) |
| `0xC355 - 0xFEFF` | ~15 KB | Free Operating RAM / Working Buffers / Heap |
| `0xFF00` | - | **Top of Stack (`STACK_TOP`)** |

---

## Complete I/O Port Map

The system uses full 8-bit I/O address decoding through 74LS138 (U9) and 74LS32 glue logic:

| Port Range | Device | Register / Pin | Function / Description |
| :---: | :--- | :--- | :--- |
| **`0x00`** | **PIO** | `PIO_DATA_A` | Port A Data: SNES Gamepads (A0-A3) & Keyboard LED lines (A4-A7) |
| **`0x01`** | **PIO** | `PIO_DATA_B` | Port B Data: Bit-banged SPI (SD 1/2) & I2C (RTC/EEPROM) |
| **`0x02`** | **PIO** | `PIO_CTRL_A` | Port A Control Register |
| **`0x03`** | **PIO** | `PIO_CTRL_B` | Port B Control Register |
| **`0x10`** | **SIO** | `SIO_DATA_A` | Channel A Data (Terminal Console via USB2 CH340N) |
| **`0x11`** | **SIO** | `SIO_DATA_B` | Channel B Data (SerialFS / Auxiliary via USB1 CH340N) |
| **`0x12`** | **SIO** | `SIO_CTRL_A` | Channel A Control / Status Registers (WR0-WR5, RR0-RR2) |
| **`0x13`** | **SIO** | `SIO_CTRL_B` | Channel B Control / Status Registers |
| **`0x20`** | **CTC** | `CTC_CHANNEL_0`| Channel 0: General Purpose / User Timer |
| **`0x21`** | **CTC** | `CTC_CHANNEL_1`| Channel 1: SIO Channel A Baud Rate Generator (115,200 baud) |
| **`0x22`** | **CTC** | `CTC_CHANNEL_2`| Channel 2: SIO Channel B Baud Rate Generator (115,200 baud) |
| **`0x23`** | **CTC** | `CTC_CHANNEL_3`| Channel 3: Millisecond Down-Counter & Delay Timer |
| **`0x30`** | **SAA1099** | `SAA1099_DATA` | Sound Data Port (Parameter data write) |
| **`0x31`** | **SAA1099** | `SAA1099_REG` | Register Address Select (`$00-$1C`) |
| **`0x40`** | **V9938** | `VRAM_DATA` | Port #0: VRAM Read/Write Data Port |
| **`0x41`** | **V9938** | `VRAM_ADDR` / `VDP_STAT` | Port #1: VRAM Address Setup & Status Register Read |
| **`0x42`** | **V9938** | `VDP_PAL_REG` | Port #2: Color Palette Register Port |
| **`0x43`** | **V9938** | `VDP_REG_INDIR`| Port #3: Indirect Register Access (Auto-increment OTIR streaming) |
| **`0x50`** | **YM3812** | `YM_ADDR` | FM Register Address Select & Timer Status Read |
| **`0x51`** | **YM3812** | `YM_DATA` | FM Register Data Write |
| **`0x60`** | **Keyboard**| `KEYBOARD_IO` | Matrix Column Strobe Latch & Modifier Status Read |
| **`0x70`** | **MMU** | `MMU_PAGE0_SET`| Configure Page 0 (`$0000-$3FFF`) / Status Read (`MMU_READ`) |
| **`0x71`** | **MMU** | `MMU_PAGE1_SET`| Configure Page 1 (`$4000-$7FFF`) |
| **`0x72`** | **MMU** | `MMU_PAGE2_SET`| Configure Page 2 (`$8000-$BFFF`) |
| **`0x73`** | **MMU** | `MMU_PAGE3_SET`| Configure Page 3 (`$C000-$FFFF`) |
| **`0x74`** | **MMU** | `MMU_ACTIVATE` | Trigger MMU Latch Strobe |

---

## Subsystems & Hardware Implementation

### 1. Z80 CPU & Power-On Reset Circuit

- **CPU**: Z84C0010PEC operating at 10 MHz. All control lines (`/MREQ`, `/IORQ`, `/RD`, `/WR`, `/M1`) feature clean, short traces with 10kΩ pull-up resistors on `/INT`, `/NMI`, `/WAIT`, and `/BUSRQ`.
- **Power-On Reset (Sheet 1)**: Formed by pushbutton SW1, diode D1 (1N914), capacitor C8 (470nF), resistor R7 (10kΩ), transistor Q1 (PN2222ATF), and Schmitt-trigger inverter U45 (**SN74AHCT1G14**). Ensures a minimum 50 ms active-low reset pulse on power-up and clean contact debounce.

### 2. Z80 CTC (Counter/Timer & Baud Generator)

- **Channel 1 & 2 (Baud Generators)**: Connected to external 1.8432 MHz oscillator (OSC2) on `CLK/TRG1` and `CLK/TRG2`. With CTC programmed for Counter Mode and time constant = `1`, the zero count outputs (`ZC/TO1`, `ZC/TO2`) deliver a 115,200 baud clock (16x prescaler on SIO).
- **Channel 3 (Down-Counter)**: Driven by 10 MHz system clock, providing millisecond delays via `IN A, (CTC_CHANNEL_3)`.

### 3. Z80 SIO & Dual USB Type-C Interface (CH340N)

- **Z84C4210PEC (SIO/2)**: Provides two independent full-duplex serial channels.
- **Onboard Dual CH340N USB-to-UART (Sheet 7)**:
  - **USB2 (Channel A)**: WCH CH340N (U50) connected to SIO Channel A (`TXA`, `RXA`). Primary console interface.
  - **USB1 (Channel B)**: WCH CH340N (U24) connected to SIO Channel B (`TXB`, `RXB`). Used for PC SerialFS link and high-speed data uploading.
  - Both ports use modern USB Type-C receptacles (UX-150-ARG4) with 22Ω damping resistors and 100nF filtering.

### 4. Z80 PIO: SNES Gamepads, SPI & I2C Bus

#### Port A: Dual SNES Controller Interface & Keyboard LEDs
- **SNES Gamepad 1 & 2 (Connectors U46 & U47)**:
  - `A0`: `SNES_DATA` (Serial data in from controllers)
  - `A1`: `SNES_LATCH1` (Shift register latch for Player 1)
  - `A2`: `SNES_LATCH2` (Shift register latch for Player 2)
  - `A3`: `SNES_CLK` (Shared shift clock)
- **Keyboard Status LEDs (Sheet 9)**:
  - `A4`: `KBD_LED1` (Data bit for Caps Lock)
  - `A5`: `KBD_LED2` (Data bit for Scroll/Activity)
  - `A6`: `KBD_LED_CLK` (Clock strobe to 74LS74 U48)

#### Port B: Bit-Banged SPI & I2C Bus
Configured in **Mode 3 (Bit Control Mode)**:

```
  Bit 7      Bit 6      Bit 5      Bit 4      Bit 3      Bit 2      Bit 1      Bit 0
+----------+----------+----------+----------+----------+----------+----------+----------+
| SPI MISO | SPI MOSI | SPI SCK  | SPI CS1  | SPI CS2  | I2C SQW  | I2C SCL  | I2C SDA  |
| (Input)  | (Output) | (Output) | (Output) | (Output) | (Input)  | (Output) | (In/Out) |
+----------+----------+----------+----------+----------+----------+----------+----------+
```
- **Dual MicroSD SPI**: Slot 1 CS on `B4` (U29), Slot 2 CS on `B3` (H1).
- **I2C Bus**: SCL on `B1`, SDA on `B0`, with RTC square-wave interrupt line on `B2`.

### 5. Video Processor: Yamaha V9938 with 128 KB VRAM

- **VRAM Subsystem (Sheet 6)**: Four **TMS4464** multiport dynamic RAMs organized in two interleaved banks (driven by `CAS0` and `CAS1`), providing the maximum **128 KB of Video RAM**.
- **Display Modes**:
  - **Text Mode 2 (T2)**: 80 columns x 24 lines, configurable color palette (default: white on blue), hardware character blinking (`R#12`, `R#13`), and custom font generator table.
  - **Graphics Modes**: Screen 5 (256x212, 16 colors), Screen 7 (512x212, 16 colors), Screen 8 (256x212, 256 colors direct RGB).
  - Hardware accelerated drawing engine: `HMMV` (High-speed move to VRAM), `LMMV` (Logical move to VRAM).
- **RGB Video Output Buffer**: Emitter-follower amplifier stage with four **2SC1815-GR** high-frequency NPN transistors (Q6, Q7, Q8, Q9) driving 75Ω lines for Red (`VID_R`), Green (`VID_G`), Blue (`VID_B`), and Composite Sync (`VID_S`).
- **Video Connector (PS1)**: 6-pin Mini-DIN connector compatible with standard RGB monitor/SCART cables.

### 6. Dual Sound Engine & Active Op-Amp Mixer

- **Yamaha YM3812 (OPL2)**: Driven at 3.579545 MHz (OSC3). Paired with **YM3014B** DAC and TL072CP pre-filter (U16). Produces 9 polyphonic FM channels.
- **Philips SAA1099**: Driven at 8.000 MHz (OSC4). Delivers 6 stereo channels of PSG audio, noise, and envelope generation.
- **Active Analog Mixer (Sheet 4)**:
  - Dual **TL072CP** low-noise JFET op-amps (U27 and U28).
  - Virtual Ground reference (`AGND`) generated at 2.5V via precision voltage divider (R34, R35).
  - Left Channel: SAA1099 Left + YM3812 Mono mixed via summing resistors.
  - Right Channel: SAA1099 Right + YM3812 Mono mixed via summing resistors.
  - Individual 10kΩ trimming potentiometers (R29 for SAA Left, R31 for SAA Right, R30 for YM3812) for audio balance.
  - Active 2nd-order low-pass filter (27pF/47pF capacitors) removing high-frequency DAC sampling harmonics.
  - Standard 3.5mm stereo jack (CN3, PJ-328A0-B) with AC coupling capacitors (10µF C16, C22) and 100Ω output protection.

### 7. Keyboard Matrix & Status LED Latches

- **Keyboard Port (P2)**: 16-pin connector carrying data bus lines and column strobe lines decoded from port `$60`.
- **Keyboard LED Latches (Sheet 9)**: Dual D-Flip-Flop **74LS74** (U48) clocked by `KBD_LED_CLK` latches Caps Lock and Scroll Lock / Activity LEDs on 3-pin connector CN9.

### 8. Real-Time Clock (DS3231) & EEPROM (AT24C32)

- Header U30 connects an external DS3231 RTC module and AT24C32 EEPROM over I2C.
- Battery-backed real-time clock maintains calendar time across power cycles.

### 9. Dual MicroSD Storage & FAT16 Filesystem

- Two onboard push-pull MicroSD card sockets (U29 and H1).
- Native FAT16 master boot record (MBR), partition boot record (BPB), directory table traversal, and cluster management routines in ROM.

---

## Connectors & Pinout Reference

| Connector | Type | Function | Pinout / Description |
| :--- | :--- | :--- | :--- |
| **CN8** | ER42BGFBK (42-Pin Edge) | Cartridge & Expansion Bus | Full address (`A0-A15`), extended address (`E_ADDR[14:18]`), data (`D0-D7`), control lines, `CART_ROM_SWAP`, `CE_ROM_CART`, +5V, GND. |
| **PS1** | Mini-DIN 6-Pin | RGB Video Output | **Pin 1**: Red (`VID_R`), **Pin 2**: Green (`VID_G`), **Pin 3**: Blue (`VID_B`), **Pin 4**: Sync (`VID_S`), **Pins 5–6**: GND. |
| **CN3** | 3.5mm Stereo Jack (PJ-328A0-B) | Audio Output | **Tip**: Left Audio, **Ring**: Right Audio, **Sleeve**: Ground. |
| **USB2** | USB Type-C (UX-150-ARG4) | Terminal Console (CH340N) | Connected to Z80 SIO Channel A (115,200 baud). |
| **USB1** | USB Type-C (UX-150-ARG4) | Auxiliary / SerialFS (CH340N) | Connected to Z80 SIO Channel B (115,200 baud). |
| **U46** | JST-XH 5-Pin | SNES Gamepad 1 | **1**: +5V, **2**: `SNES_CLK`, **3**: `SNES_LATCH1`, **4**: `SNES_DATA`, **5**: GND. |
| **U47** | JST-XH 5-Pin | SNES Gamepad 2 | **1**: +5V, **2**: `SNES_CLK`, **3**: `SNES_LATCH2`, **4**: `SNES_DATA`, **5**: GND. |
| **U29** | MicroSD Push-Pull Slot | Primary MicroSD Slot 1 | SPI Mode: CS1 on PIO Port B Pin 4 (`SPI_CS_1`). |
| **H1** | MicroSD Push-Pull Slot | Secondary MicroSD Slot 2 | SPI Mode: CS2 on PIO Port B Pin 3 (`SPI_CS_2`). |
| **U30** | 5-Pin Header | Real-Time Clock (I2C) | **1**: VCC, **2**: GND, **3**: `I2C_SDA`, **4**: `I2C_SCL`, **5**: `I2C_SQW`. |
| **P2** | 2x8 Pin Header (16-Pin) | Alphanumeric Keyboard Matrix| Matrix row/column scan lines and modifier strobe lines. |
| **CN9** | JST-PH 3-Pin (B3B-PH) | Keyboard Status LEDs | **1**: LED 1 (Caps Lock), **2**: LED 2 (Activity), **3**: VCC (via 500Ω resistors). |
| **CN4/6/7**| JST-XH 2-Pin | DC 5V Power Input | **1**: +5V DC, **2**: GND. |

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
| **`cat`** | `cat <filename>` | Display contents of an ASCII text file |
| **`load`** | `load <file> <addr>` | Load binary file into memory at specified address |
| **`ldtx`** | `ldtx <file> <addr>` | Load text file into memory |
| **`write`**| `write <file> <addr> <len>`| Write memory range to file |
| **`run`**  | `run <filename>` | Load binary to `$4000` and execute |
| **`exec`** | `exec <address>` | Jump to executable code at hexadecimal address |
| **`dump`** | `dump <addr> [len]` | Hexadecimal and ASCII memory dump (16 bytes/line) |
| **`peek`** | `peek <addr>` | Read and display a single byte from memory |
| **`poke`** | `poke <addr> <val>`| Write a single byte to memory |
| **`clk`**  | `clk` | Read and display DS3231 real-time clock date & time |
| **`setclk`**| `setclk <YYMMDDhhmmss>`| Set DS3231 RTC date and time |
| **`clrscr`**| `clrscr` | Clear the V9938 screen |
| **`echo`** | `echo <text>` | Print string to current output stream |
| **`help`** / **`?`** | `help` | Display command help summary |

### Drive Subsystem

- **`A:` Drive**: `SerialFS` - Host-linked serial file system over SIO Channel B.
- **`B:` Drive**: `EEPROM` - Internal I2C EEPROM storage (AT24C32).
- **`C:` Drive**: Primary MicroSD Card (U29) formatted in **FAT16**.
- **`D:` Drive**: Secondary MicroSD Card (H1) formatted in **FAT16**.

### STDIO Stream Redirection

Monitor v2 features a unified I/O stream model controlled via `STDIO_STREAM_SELECT` (`$C0C5`):
- `STREAM_OUT_VDP`: Output to V9938 80-column display.
- `STREAM_OUT_SERIAL`: Output to SIO Channel A (USB2 CH340N).
- `STREAM_IN_KEYBOARD`: Input from matrix keyboard.
- `STREAM_IN_SERIAL`: Input from serial terminal.

---

## Development Toolchain (sjmasmplus)

The software suite is assembled using **`sjmasmplus`**, a multi-pass Z80 macro cross-assembler.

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

## Assembly Code Examples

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

### 3. SAA1099 Stereo Tone Generation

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
- Schematics and PCB designed with EasyEDA.
- Assembled with [sjmasmplus](https://github.com/z00m128/sjasmplus).
