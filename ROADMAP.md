# Z80-Computer Project Roadmap & Notes

## Hardware & Firmware Conventions (Remember for All Future Programs!)
- **CPU / Memory**: 10 MHz Z84C0010PEC (0 wait states), 512 KB Flash (`SST39SF040`, 32 × 16 KB banks), 512 KB SRAM (`AS6C4008`, 32 × 16 KB banks) via dual `74LS670` Hardware MMU.
  - ROM Bank 0 (`0x0000–0x3FFF`): Monitor v2 (`monitorv2.bin`), Jump Table at `0x3E00`, `IM 1` trampoline at `0x0038` preserves `HL` and all flags.
  - ROM Bank 1 (`0x8000` when mapped to Page 2): `VDP_T2_Init` (preloads both Box-Drawing Font 0 and Semigraphics Font 1) + animated `boot_splash`.
  - **ROM Banks 2–31 (480 KB)** are completely free for resident ROM software (e.g. BASIC, Tracker, Utilities)!
- **Keyboard Quirk**: Native AZERTY keyboard (`0x60–0x6F`) has **no physical `ESC` key** — always map **`²` (`0xB2`)** as the Escape/Exit key alongside `0x1B` (serial terminal `ESC`). For arcade-crisp zero-debounce game controls, poll raw keyboard matrix ports directly (`0x6D` bit 4=`UP`, bit 5=`LEFT`, bit 6=`DOWN`, bit 7=`RIGHT`; `0x62` bit 1=`Z`) — and latch fast taps inside `VDP_WAIT_VBLANK` so taps are never missed!
- **16:9 Widescreen Aspect Ratio**: On the 16:9 TV displaying 256×212 `SCREEN 5`, pixels are ~1.47× wider than tall — **`6 × 9` pixel tiles** render virtually 1:1 square!
- **Interrupts**:
  - `IM 2` daisy chain: `CTC (0x20)` → `SIO/2 (0x10)` → `PIO (0x00)` (all 3 hardware-verified simultaneously).
  - `IM 1`: V9938 `/INT` (`IE0` VBlank + `IE1` `R#19` scanline splits synced to `S#2` `HR` HBlank; keep single-page `R#2` constant and gate `IE1` off after the last split until VBlank; `~7.5 µs` `VDP_CTRL` register spacing at 10 MHz).
  - Lock-free foreground+background audio: run YM3812 BGM (Ch 0–3) + multi-note SFX sequencer (Ch 4) together inside the 50 Hz `IM 2` CTC ISR triggered via a shared `SFX_REQ` byte so foreground code never races with YM3812 ports.
- **Video / Audio**:
  - Yamaha V9938 MSX2 VDP (`0x40–0x43`, 128 KB VRAM, 50 Hz PAL, 10 MHz-safe delays: `~7.5–8.5 µs` `VDP_CTRL`, `~9.5 µs` active-display `VDP_DATA`).
  - Yamaha YM3812 OPL2 (`0x50–0x51`, 9 FM channels, `3.35 µs` addr / `23.47 µs` data).
  - Philips SAA1099 (`0x30–0x31`, 6 stereo PSG channels + 2 noise generators).
- **Upcoming Hardware Milestones**:
  - Full bundled MSX / C65-style enclosure with **SNES gamepad** integration (`PIO Port A`).
  - **In-Circuit ROM Programmer v2** (3× `74HC595` for full 512 KB A0–A18 + Schottky `D2` back-power isolation).

---

## Upcoming Software Projects

### 1. C64 / Amiga-Style Music Tracker (YM3812 OPL2 + SAA1099)
- **Goal**: Full interactive pattern-based music tracker (inspired by C64 GoatTracker / Amiga ProTracker) to compose, edit, save/load, and play tunes directly on the Z80.
- **Core Features to Build**:
  - **80×24 V9938 Text 2 Box-Drawing UI** (vertical pattern grid: Step, Note, Instrument, Effect across 4–9 channels, order list, BPM/speed, live cursor highlight).
  - **Preemptive `IM 2` CTC 50 Hz Playback Engine**: Edit patterns live while the song loops uninterrupted.
  - **Built-in Instrument Bank**: Reuse the 128-GM OPL2 patch bank (`ym3812_gm_bank.inc`) + custom patch editor from `ym_synth.asm`, plus optional SAA1099 stereo PSG/noise channels for drums & chiptune layers!
  - **SD Card FAT16 Save / Load**: Compact native song format (`.Z8T` / `.TRK`) stored on `C:` / `D:`, plus standalone player / VGM export.
  - **`.MOD` File Support (Feasibility Notes)**:
    - Because YM3812 (FM) and SAA1099 (PSG) are hardware synthesizers rather than 4-channel DMA PCM samplers, true sample-based Amiga `.MOD` playback isn't native — **however**, we *can* build a **`.MOD` Pattern Importer / Player** that reads standard 4-channel ProTracker `.MOD` files directly from the SD card (or converts them via a PC tool), maps Amiga period values → OPL2 F-Numbers, and assigns matching GM/FM instruments to each `.MOD` sample slot (so classic `.MOD` melodies & rhythms play right out of the box on your OPL2 + SAA1099!).

### 2. Resident Microsoft / MSX-Style BASIC in Flash ROM (`basic` Command)
- **Goal**: Run a full BASIC interpreter directly from upper Flash ROM banks (e.g. **ROM Banks 2–3**, 32 KB) by simply typing `basic` at the Monitor v2 prompt!
- **Two Paths to Consider**:
  1. **True Microsoft MSX-BASIC (v1.0 / v2.0, 32 KB ROM)**:
     - Uses the exact Z80 Microsoft MSX-BASIC core (`0x0000–0x7FFF` in MSX slot 0), adapted with a thin BIOS shim layer in ROM that bridges MSX BIOS calls (`CHPUT`, `CHGET`, `INITXT`, `GRPPRT`, `WRTVDP`, `WRTVRM`, `RDVRM`, `GTSTCK`, etc.) to our Monitor v2 V9938, native AZERTY keyboard, and FAT16 SD card!
     - Pros: Instant compatibility with classic MSX-BASIC syntax (`SCREEN 5`, `LINE`, `CIRCLE`, `PLAY` MML, `SPRITE$`, `VPOKE`/`VPEEK`).
     - Caveat: MSX-BASIC expects to live at `0x0000–0x7FFF` with its BIOS jump table at `0x0000–0x015F` and work RAM at `0xF380–0xFFFF` — completely doable with our MMU! Typing `basic` maps ROM Bank 2 → Page 0 and ROM Bank 3 → Page 1 (with a tiny RAM trampoline in Page 3 `0xC000–0xFFFF` to switch back to Monitor v2 on `SYSTEM` / `BYE`!).
  2. **Microsoft Z80 BASIC (NASCOM / MS-BASIC 4.7) + Custom MSX2/OPL2 Extensions**:
     - Clean, well-documented, fully assemblable Z80 source (`sjasmplus`-ready) in ~12–16 KB (fits in a single ROM Bank 2!), extended with custom keywords: `SCREEN`, `COLOR`, `PSET`, `LINE`, `CLS`, `SOUND`/`PLAY` (YM3812), `LOAD`/`SAVE` (SD FAT16), `PEEK`/`POKE`/`INP`/`OUT`, and `BYE` back to Monitor v2.
     - Pros: 100% open source, easy to customize and extend for your exact MainBoard v2 peripherals (RTC, EEPROM, SNES, SAA1099, YM3812, V9938).

### 3. Wishlist: Dream Custom Z80 OS from Scratch ("Z80-OS")
- **Goal**: A purpose-built, ultra-optimized Z80 operating system designed from the ground up to exploit *every* hardware superpower of MainBoard v2 — like a modern MSX-DOS 2 meets SymbOS / Unix-lite!
- **Dream Architecture & Niceties**:
  - **Preemptive `IM 2` Microkernel (CTC Ch 0 @ 100–200 Hz + SIO RX Ring Buffer + PIO 1 Hz DS3231 RTC Heartbeat)**:
    - True background services: non-blocking interrupt-driven Serial RX/TX, live wall-clock/uptime status bar (top row of 80×24 Text 2!), background audio daemon (YM3812 / SAA1099 music & system notification chimes while you work in the shell!).
    - Cooperative/preemptive bank-switched multitasking using the **512 KB SRAM MMU** (up to 4–8 isolated 32 KB/48 KB user tasks or instant hotkey task-switching between Shell, Editor, Tracker, and BASIC!).
  - **Unified VFS (Virtual File System) & Clean Syscall ABI (`RST 0x08` / `RST 0x10`)**:
    - Unified `open / read / write / seek / close / stat / readdir` across `A:` (SerialFS), `C:` & `D:` (Dual MicroSD FAT16 with full LFN support + RAM disk / sector cache in spare SRAM banks!), `E:` (AT24C32 EEPROM), plus device nodes (`CON:`, `SER:`, `RTC:`, `OPL2:`, `SAA:`).
    - Clean, versioned syscall ABI so apps (`*.COM` / `*.BIN`) are tiny, relocatable, and never hardcode hardware ports or ROM internals!
  - **Modern Retro Shell & Built-In ROM Suite (Using the 512 KB Flash!)**:
    - Command history (`UP`/`DOWN`), Tab auto-completion of filenames/commands, pipes/redirection, batch scripts (`AUTOEXEC.BAT`), colorized `ls`, `tree`, `hexdump`, `top` (live CPU/IRQ/MMU bank monitor!), and a split-screen **Midnight Commander-style Dual-Pane File Manager** in 80-col Text 2 box-drawing!
    - Resident ROM apps in Flash Banks 2–31: Full-screen **Text/Hex Editor**, **BASIC**, **Tracker**, **VGM Player**, and **Image Viewer** — instant zero-load launch!
  - **Optional Graphical Desktop Shell (`SCREEN 7` 512×212 Hi-Res or `SCREEN 5`)**:
    - Hardware `HMMM` window blitting, 16×16 Mode 2 sprite cursor (keyboard / SNES pad), icon launcher, clock widget, and mini-apps — all backed by the 128 KB VRAM & 512 KB SRAM!

### 4. Wishlist: Arcade Pac-Man Port (`SCREEN 5` + YM3812/SAA1099)
- **Goal**: Authentic, silky 50 FPS arcade Pac-Man running natively on the Z80 + V9938!
- **Highlights**:
  - Classic glowing blue maze, dots, power pellets, fruit bonuses, and animated Mode 2 multi-color hardware sprites for Pac-Man + all 4 ghosts (**Blinky, Pinky, Inky, Clyde**) with their genuine arcade AI personalities (Chase / Scatter / Frightened / Eaten eyes returning to the ghost house!).
  - Iconic arcade jingle, waka-waka, siren pitch-ramp, and power-pellet/death SFX driven via preemptive `IM 2` CTC audio on YM3812 / SAA1099.
  - Direct held-key arrow controls (Port `0x6D`) + future SNES D-Pad support, plus persistent high-score table saved in the **AT24C32 EEPROM**!

### 5. Wishlist: Self-Hosting Dev Suite — Full-Screen Text Editor & Native Z80 Assembler
- **Goal**: Write, edit, assemble, and run Z80 programs **100% directly on the Z80-Computer** without needing a PC!
- **Full-Screen 80×24 Text Editor (`edit.bin` / ROM resident)**:
  - Crisp V9938 Text 2 UI with box-drawing status bar (filename, line/col, modified flag, memory used), smooth scrolling, insert/overwrite, copy/cut/paste, find, and direct FAT16 SD load/save.
  - Backed by a full 16 KB–64 KB SRAM bank via the MMU so you can edit large `.asm` files effortlessly!
- **Native On-Machine Z80 Assembler (`asm.bin` / ROM resident)**:
  - 2-pass Z80 assembler supporting standard Zilog mnemonics, labels, `EQU`, `ORG`, `DB`/`DW`/`DS`, `INCLUDE`, hex/binary/ASCII literals, and clean error reporting with line numbers.
  - Reads `.asm` directly from SD FAT16, uses spare SRAM banks for the symbol table, and outputs runnable `.bin` files right back to SD (or directly into RAM at `0x4000` for instant Edit → Assemble → Run workflow!).

### 6. Wishlist: CP/M 2.2 Port with Native V9938 80-Column Support
- **Goal**: Boot full **CP/M 2.2** (64 KB all-RAM TPA via the hardware MMU!) directly from Monitor v2 (e.g. `cpm` command or Flash ROM loader), running classic software like **WordStar, Turbo Pascal, Zork, M80/L80, MBASIC, and Ladder** natively on the TV + AZERTY keyboard!
- **Hardware Fit & Custom BIOS Design**:
  - **True 64 KB All-RAM Map**: MMU maps 4 contiguous 16 KB SRAM banks across `0x0000–0xFFFF` (full ~56–60 KB TPA!).
  - **V9938 80×24 Text 2 Console (`CONOUT` / `CONIN`)**: Custom CBIOS with built-in **VT52 / ANSI / Kaypro** escape-sequence parser (cursor positioning, clear screen, erase-to-EOL, reverse/highlight via V9938 Text 2 blink/color attributes!) + optional mirror to SIO Ch A serial terminal.
  - **SD Card Disk Drives (`A:`–`D:`)**: Standard 8 MB CP/M disk images (`CPM_A.DSK`..`CPM_D.DSK`) stored on SD card (or raw SD sectors) with 512-byte ↔ 128-byte sector deblocking in CBIOS — super fast at 10 MHz!
  - **Bonus**: Cold/warm boot from Flash ROM + clean exit hook back to Monitor v2, and potential upgrade path to **Banked CP/M 3 (CP/M Plus)** using the remaining 448 KB of SRAM!

---

## Recently Completed & Hardware-Validated (2026-11-29)
- **Monitor v2 ROM (`asm/monitorv2/monitorv2.bin`, 32,768 B)**: Fixed `0x0038` `IM 1` handler with 6-byte `PUSH HL / LD HL,(INTERRUPT_VECTOR) / EX (SP),HL / RET` trampoline so `IM 1` ISRs preserve `HL` and all flags (flashed & verified on hardware!).
- **Interrupt Suite**:
  - `asm/tools/irq_im2.bin`: Simultaneous 3-chip `IM 2` daisy-chain test (`CTC Ch0 200 Hz` + `SIO ChA RX` + `PIO B2 DS3231 1 Hz SQW`).
  - `asm/video/irq_vdp.bin`: Single-page `R#23` + `S#2` `HR` hardware HBlank-locked `IM 1` VBlank + `R#19` scanline split-screen & copper rainbow bar demo.
  - `asm/video/irq_music.bin`: Preemptive `IM 2` 4-channel YM3812 chiptune + Mode 2 bouncing orbs + VU meters + live 8.8 fixed-point Mandelbrot/Plasma CPU stress-test.
  - `asm/video/cracktro.bin`: 50 FPS MSX2/Amiga Cracktro (palette-cycling `Z80 HOMEBREW` logo, 16-sprite 3-layer parallax starfield, 32-slice `HMMM` sine-wave scroller, VU meters, `IM 2` YM3812 chiptune).
- **Arcade Games**:
  - `asm/video/arkanoid.bin`: 50 FPS Brick Breaker with held-key paddle gliding, 3 levels, Mode 2 sprites, and `IM 2` BGM + Ch 4 SFX.
  - `asm/video/tetris.bin`: Full BPS MSX2-style Russian TETRIS with RLE Kremlin Title Screen & Gameplay background (`tools/gen_tetris_title.py`, `tools/gen_tetris_bg.py`), 16:9-square `6×9` beveled blocks, 7-Bag + CTC hardware entropy RNG, instant raw-port `UP`/`Z` rotation, simultaneous multi-line blink, joyful arpeggio Line Clear / 4-line TETRIS fanfare, and 3 dynamic YM3812 tracks (Intro Nocturne, Korobeiniki, Game-Over Elegy).




