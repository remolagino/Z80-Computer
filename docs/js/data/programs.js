/* ==========================================================================
   Z80 Homebrew Computer — Tab 3 Data: Programs & Games Catalog
   ========================================================================== */

(function (ns) {
  "use strict";

  ns.data = ns.data || {};

  ns.data.programs = [
    {
      id: "tetris",
      category: "games",
      picto: "tetris",
      color: "rose",
      name: "Russian TETRIS",
      binary: "tetris.bin",
      size: "24.0 KB",
      desc: "BPS MSX2-inspired Tetris with RLE-compressed Kremlin intro & gameplay artwork, 16:9-compensated 6x9 beveled blocks, 7-Bag + CTC entropy RNG, simultaneous multi-line blink, and 3 dynamic YM3812 tracks (Intro Nocturne, Korobeiniki, Game-Over Elegy) + multi-note Ch4 SFX.",
      controls: "Arrows / Z: Move & Rotate • Space: Hard Drop • P: Pause • M: Mute • ²: Exit",
      tags: ["V9938 SCREEN 5", "YM3812 IM 2", "CTC 200 Hz"]
    },
    {
      id: "arkanoid",
      category: "games",
      picto: "gamepad",
      color: "cyan",
      name: "Arkanoid Brick Breaker",
      binary: "arkanoid.bin",
      size: "3.8 KB",
      desc: "50 FPS arcade brick breaker with 3 cycling beveled brick levels, Mode 2 multi-color hardware sprites, silky held-key Port 0x6D paddle gliding, live HUD, and preemptive IM 2 BGM + lock-free Ch4 arcade SFX.",
      controls: "Left / Right: Glide • Space: Launch • M: Mute • ² / ESC: Exit",
      tags: ["Mode 2 Sprites", "YM3812 IM 2", "50 FPS"]
    },
    {
      id: "cracktro",
      category: "demos",
      picto: "sparkle",
      color: "violet",
      name: "MSX2 / Amiga Cracktro",
      binary: "cracktro.bin",
      size: "4.1 KB",
      desc: "50 FPS demoscene tribute featuring a palette-cycling metallic Z80 HOMEBREW logo, 16-sprite 3-layer parallax starfield, 32-slice hardware HMMM sine-wave scroller, beat-synced VU equalizers, and upbeat 4-channel YM3812 chiptune.",
      controls: "1-4: Mute Channels • Space: Wave Toggle • +/-: Tempo • Q / ESC: Exit",
      tags: ["HMMM Wave Scroller", "16 Sprites", "YM3812 IM 2"]
    },
    {
      id: "irq_music",
      category: "demos",
      picto: "audio",
      color: "rose",
      name: "Preemptive Music & Fractal",
      binary: "irq_music.bin",
      size: "3.3 KB",
      desc: "Multitasking stress-test: Z80 CTC Ch0 plays 4-channel YM3812 music in the background (IM 2) with zero tempo jitter while the foreground computes 8.8 fixed-point Mandelbrot & Plasma graphics and animates 8 Mode 2 bouncing orbs.",
      controls: "D: Switch Fractal/Plasma • Space: Burst Orbs • 1-4: Mute • Q: Exit",
      tags: ["IM 2 Preemptive", "Mandelbrot", "YM3812"]
    },
    {
      id: "irq_vdp",
      category: "demos",
      picto: "irq",
      color: "amber",
      name: "V9938 Raster Split & Copper",
      binary: "irq_vdp.bin",
      size: "1.9 KB",
      desc: "Hardware raster interrupt showcase using Monitor v2's IM 1 trampoline: combines VBlank (IE0) and 9 chained scanline R#19 H-Ints (IE1) for a jitter-free split-screen scrolling neon grid and HBlank-locked Copper Rainbow Bar.",
      controls: "Up / Down: Scroll Speed • Space: Pause • Q / ESC: Exit",
      tags: ["V9938 IM 1", "R#19 Scanline IRQ", "Copper Bar"]
    },
    {
      id: "vdp_demo",
      category: "graphics",
      picto: "vdp",
      color: "emerald",
      name: "V9938 5-Scene Showcase",
      binary: "vdp_demo.bin",
      size: "2.6 KB",
      desc: "Interactive tour of Yamaha V9938 modes: SCREEN 5 512-color palette cycling, HMMM blitter tiling + 8 sprites, SCREEN 7 512x212 hi-res scroll, SCREEN 8 256-color RGB plasma, and double-buffered hardware LINE rotating star.",
      controls: "Space / Right: Next Scene • Left: Prev Scene • Q / ESC: Exit",
      tags: ["SCREEN 5/7/8", "HW LINE/HMMV", "5 Scenes"]
    },
    {
      id: "imgview",
      category: "graphics",
      picto: "image",
      color: "cyan",
      name: "Full-Color SD Image Viewer",
      binary: "imgview.bin",
      size: "3.4 KB",
      desc: "3-column LFN SD card browser and full-screen .V99 artwork viewer supporting SCREEN 5, SCREEN 7 (512x212), and SCREEN 8 (256 simultaneous RGB colors) with automatic 5-second slideshow mode.",
      controls: "Arrows / Enter: Browse & View • S: Slideshow • B / C: Drive • Q: Exit",
      tags: ["SCREEN 5/7/8", "FAT16 LFN", "Slideshow"]
    },
    {
      id: "vgm_player",
      category: "audio",
      picto: "psg",
      color: "rose",
      name: "Dual-Chip SD VGM Player",
      binary: "vgm_player.bin",
      size: "5.4 KB",
      desc: "Loads entire .VGM music files (up to 448 KB!) into banked SRAM (Banks 4..31) via the 74LS670 MMU for glitch-free playback on both Yamaha YM3812 (OPL2) and Philips SAA1099 (PSG), with a 3-column LFN browser.",
      controls: "Arrows / Enter: Play • Space: Pause • L: Loop • 5/6: 50/60 Hz • Q: Back",
      tags: ["448 KB MMU RAM", "YM3812 + SAA1099", "FAT16 LFN"]
    },
    {
      id: "ym_synth",
      category: "audio",
      picto: "audio",
      color: "amber",
      name: "YM3812 Patch Editor & Piano",
      binary: "ym_synth.bin",
      size: "8.7 KB",
      desc: "Interactive 9-voice polyphonic OPL2 synthesizer with 128 General MIDI presets, live 29-parameter FM operator editing (Modulator/Carrier ADSR, waveform, feedback, algorithm), and real-time AZERTY keyboard auditioning.",
      controls: "A..R: Play 9-Voice Piano • Tab: 128 GM Picker • ) / =: Octave • ²: Exit",
      tags: ["128 GM Presets", "9-Voice Poly", "80-Col Box UI"]
    },
    {
      id: "irq_im2",
      category: "tools",
      picto: "timer",
      color: "cyan",
      name: "IM 2 Daisy-Chain Monitor",
      binary: "irq_im2.bin",
      size: "2.1 KB",
      desc: "Real-time hardware diagnostic exercising all 3 Z80 IM 2 peripherals simultaneously on the IEI/IEO daisy chain: CTC Ch0 (200 Hz), SIO ChA (async RX ring buffer), and PIO Port B2 (DS3231 1 Hz SQW heartbeat).",
      controls: "Type on Serial to trigger SIO IRQ • Q / ESC: Clean Shutdown",
      tags: ["CTC + SIO + PIO", "IEI/IEO Chain", "Live Counters"]
    },
    {
      id: "sd_tools",
      category: "tools",
      picto: "wrench",
      color: "emerald",
      name: "FAT16 & VDP Utilities",
      binary: "charmap / dirraw / fixlfn",
      size: "0.4 – 0.8 KB",
      desc: "Compact ROM-linked utilities: charmap.bin displays all 256 V9938 Text 2 glyphs, dirraw.bin dumps raw 32-byte FAT16 directory entries, and fixlfn.bin repairs orphaned LFN entries using FAT16 8.3 checksums.",
      controls: "Run directly from Monitor v2 prompt (e.g. charmap, dirraw, fixlfn)",
      tags: ["V9938 Font Map", "FAT16 Repair", "ROM Jump Table"]
    }
  ];
})(window.Z80Doc = window.Z80Doc || {});
