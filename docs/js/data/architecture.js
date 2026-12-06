/* ==========================================================================
   Z80 Homebrew Computer — Tab 1 Data: Computer Architecture
   ========================================================================== */

(function (ns) {
  "use strict";

  ns.data = ns.data || {};

  ns.data.archNodes = {
    cpu: {
      picto: "cpu",
      title: "Z80 CMOS Microprocessor (Z84C0010PEC)",
      meta: "Clock: 10 MHz  |  16-bit Address Bus  |  8-bit Data Bus  |  IM 1 & IM 2",
      desc: "The heart of MainBoard v2. Running at 10 MHz (2.5x faster than classic 1980s MSX/Spectrum machines), it executes Monitor v2 from Flash ROM, manages I/O peripherals, and runs 50 FPS games with preemptive interrupt-driven FM music."
    },
    mmu: {
      picto: "mmu",
      title: "Hardware Memory Management Unit (Dual 74LS670)",
      meta: "I/O Ports: 0x70..0x74  |  4 Independent 16 KB Slots  |  1 MB Physical Reach",
      desc: "Translates the Z80's top two address lines (A14..A15) into a 6-bit physical bank index (5 bank bits + 1 ROM/RAM select bit). Lets software seamlessly bank-switch across 512 KB Flash and 512 KB SRAM without ever disturbing the Monitor or stack."
    },
    memory: {
      picto: "rom",
      title: "1 MB Total Banked Memory (512 KB Flash + 512 KB SRAM)",
      meta: "SST39SF040 (512 KB Flash)  +  AS6C4008 (512 KB SRAM)",
      desc: "Flash Bank 0 holds Monitor v2 and its fixed 0x3E00 ROM Jump Table; Bank 1 holds the boot splash and dual V9938 fonts (480 KB Flash still free for BASIC/OS!). SRAM provides 32 KB contiguous user RAM (0x4000..0xBFFF), 16 KB Monitor/Stack RAM, and 448 KB of banked extended RAM."
    },
    programmer: {
      picto: "cartridge",
      title: "General-Purpose Cartridge Expansion Slot",
      meta: "42-Pin Bus Header  |  A0..A18, D0..D7, MREQ#, IORQ#, RD#, WR#, BUSRQ#/BUSACK#, RESET#",
      desc: "Exposes the full Z80 system bus and extended 512 KB address lines for plug-in hardware cartridges. Current & in-progress cartridges include the In-Circuit Flash ROM Programmer (Arduino Nano DMA takeover via BUSRQ#, ~5 s for 32 KB) and a dedicated MIDI Interface Cartridge for live synth control."
    },
    vdp: {
      picto: "vdp",
      title: "Yamaha V9938 MSX2 Video Display Processor",
      meta: "I/O Ports: 0x40..0x43  |  128 KB Dedicated VRAM  |  50 Hz PAL Analog RGB",
      desc: "A powerhouse 1985 MSX2 graphics chip featuring 80x24 Text 2 console with hardware blinking, SCREEN 5 (256x212 16-color), SCREEN 7 (512x212 hi-res), SCREEN 8 (256 direct RGB colors), hardware HMMV/HMMM/LINE blitter, 32 multi-color Mode 2 sprites, and scanline R#19 raster interrupts."
    },
    audio: {
      picto: "audio",
      title: "Dual-Chip Synthesizer Sound Card (YM3812 + SAA1099)",
      meta: "YM3812 OPL2 @ 0x50..0x51  |  Philips SAA1099 @ 0x30..0x31",
      desc: "Combines the iconic Yamaha YM3812 (OPL2 — 9-channel 2-operator FM synthesis, Sound Blaster / AdLib heritage) with the Philips SAA1099 (6-voice stereo square/noise PSG). Drives both the SD VGM player and real-time 50 Hz IM 2 game soundtracks."
    },
    ctcsio: {
      picto: "timer",
      title: "Z80 CTC (4-Ch Timer) & Z80 SIO/2 (Dual UART)",
      meta: "CTC @ 0x20..0x23  |  SIO/2 @ 0x10..0x13  |  115,200 bps",
      desc: "CTC Ch1 & Ch2 generate 115,200 baud clocks for SIO ChA (serial console) and SIO ChB (PC SerialFS link). CTC Ch0 drives a rock-steady 200.32 Hz IM 2 interrupt (divided to 50.08 Hz for game music & SFX), while CTC Ch3 provides live hardware entropy for RNG."
    },
    pio: {
      picto: "sdcard",
      title: "Z80 PIO — Dual MicroSD (SPI) & RTC/EEPROM (I2C)",
      meta: "PIO @ 0x00..0x03  |  Bit-Banged SPI (CS1/CS2)  |  I2C (DS3231 + AT24C32)",
      desc: "PIO Port B multiplexes both storage and timekeeping: two independent MicroSD card slots (B: and C:) with full FAT16 + LFN read/write, plus an I2C bus connecting the DS3231 precision Real-Time Clock (with 1 Hz SQW interrupt on B2) and AT24C32 4 KB EEPROM."
    },
    keyboard: {
      picto: "keyboard",
      title: "Native AZERTY Mechanical Matrix Keyboard",
      meta: "I/O Ports: 0x60..0x6F  |  Direct Hardware Column Polling",
      desc: "Directly mapped into the Z80 I/O space for zero-latency scanning. Monitor v2 provides full debounced AZERTY decoding with dead keys, while arcade games poll Port 0x6D (arrows) and Port 0x62 ('Z') directly for instant frame-accurate response. Uses '²' (0xB2) as the native exit key."
    }
  };

  ns.data.archCards = [
    {
      picto: "cpu", color: "cyan",
      title: "Z80 @ 10 MHz", sub: "Z84C0010PEC CMOS",
      desc: "Full 10 MHz Z80 core with deterministic timing, supporting both IM 1 (VDP raster) and IM 2 hardware daisy-chained interrupts.",
      tags: ["10 MHz", "IM 1 + IM 2", "16-bit Bus"]
    },
    {
      picto: "mmu", color: "amber",
      title: "1 MB Banked Memory", sub: "Dual 74LS670 MMU",
      desc: "Four 16 KB virtual pages dynamically mapped across 512 KB SST39SF040 Flash ROM and 512 KB AS6C4008 SRAM.",
      tags: ["512 KB Flash", "512 KB SRAM", "32 KB User RAM"]
    },
    {
      picto: "vdp", color: "emerald",
      title: "Yamaha V9938 VDP", sub: "128 KB VRAM • RGB",
      desc: "MSX2 graphics engine with 80-col Text 2, 256-color bitmaps, hardware blitter/line commands, Mode 2 sprites, and scanline H-Ints.",
      tags: ["80x24 Text 2", "SCREEN 5/7/8", "HW Blitter"]
    },
    {
      picto: "audio", color: "rose",
      title: "YM3812 + SAA1099", sub: "Dual Hardware Synth",
      desc: "9-channel OPL2 FM synthesis paired with 6-channel stereo PSG & noise generators for arcade BGM/SFX and VGM playback.",
      tags: ["OPL2 FM", "6-Ch Stereo PSG", "50 Hz IM 2"]
    },
    {
      picto: "sdcard", color: "emerald",
      title: "Dual MicroSD + RTC", sub: "PIO Port B (SPI / I2C)",
      desc: "Two hot-swappable FAT16 MicroSD slots (B: & C:), DS3231 battery-backed RTC with 1 Hz SQW, and AT24C32 4 KB EEPROM.",
      tags: ["FAT16 + LFN", "DS3231 RTC", "AT24C32"]
    },
    {
      picto: "keyboard", color: "amber",
      title: "AZERTY Kbd & Serial", sub: "Ports 0x60-6F • SIO/2",
      desc: "Native matrix keyboard with direct held-key arcade polling plus dual 115,200 bps serial channels (Terminal + PC SerialFS).",
      tags: ["AZERTY Native", "115.2k UART", "SerialFS A:"]
    }
  ];

  ns.data.ioPorts = [
    { port: "0x00 – 0x03", device: "Z80 PIO", role: "Port B bit-banged SPI (SD B:/C:) & I2C (DS3231 RTC, AT24C32 EEPROM), IM 2 Priority #3" },
    { port: "0x10 – 0x13", device: "Z80 SIO/2", role: "Dual 115,200 bps UART — ChA Serial Console, ChB PC SerialFS (A: drive), IM 2 Priority #2" },
    { port: "0x20 – 0x23", device: "Z80 CTC", role: "Ch0 200 Hz IM 2 Audio Timer (Priority #1), Ch1/Ch2 SIO Baud Clocks, Ch3 RNG Entropy" },
    { port: "0x30 – 0x31", device: "Philips SAA1099", role: "6-Voice Stereo PSG & Noise Synthesizer (Data / Address)" },
    { port: "0x40 – 0x43", device: "Yamaha V9938", role: "MSX2 Video Display Processor (VRAM Data, Control/Status, Palette, Indirect Regs)" },
    { port: "0x50 – 0x51", device: "Yamaha YM3812", role: "OPL2 9-Channel FM Synthesizer (Address / Data)" },
    { port: "0x60 – 0x6F", device: "AZERTY Keyboard", role: "Direct Matrix Columns (0x60..0x6C), Control/Arrows (0x6D), Modifiers (0x6E)" },
    { port: "0x70 – 0x74", device: "74LS670 MMU", role: "Page 0..3 Bank Select Registers (0x70..0x73) & MMU Activate Latch (0x74)" }
  ];
})(window.Z80Doc = window.Z80Doc || {});
