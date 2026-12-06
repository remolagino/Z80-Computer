/* ==========================================================================
   Z80 Homebrew Computer — Functional SVG Schematics
   ========================================================================== */

(function (ns) {
  "use strict";

  ns.schematics = {};

  /* 1. High-Level System Architecture Block Diagram (Interactive Nodes) */
  ns.schematics.systemBlock = function () {
    return `<svg viewBox="0 0 980 510" xmlns="http://www.w3.org/2000/svg" role="img" aria-label="Z80 Homebrew Computer System Architecture Schematic">
      <defs>
        <marker id="arr-cyan" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
          <path d="M 0 1 L 10 5 L 0 9 z" fill="#38bdf8"/>
        </marker>
        <marker id="arr-amber" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
          <path d="M 0 1 L 10 5 L 0 9 z" fill="#fbbf24"/>
        </marker>
        <marker id="arr-emerald" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
          <path d="M 0 1 L 10 5 L 0 9 z" fill="#34d399"/>
        </marker>
        <marker id="arr-rose" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
          <path d="M 0 1 L 10 5 L 0 9 z" fill="#fb7185"/>
        </marker>
      </defs>

      <!-- System Bus Backbone -->
      <rect x="20" y="218" width="940" height="28" rx="6" fill="#0f213b" stroke="#38bdf8" stroke-width="1.6"/>
      <text x="490" y="236" text-anchor="middle" fill="#7dd3fc" font-family="Consolas, monospace" font-size="12" font-weight="700">
        Z80 SYSTEM BUS  —  A0..A15 (16-bit Addr)  |  D0..D7 (8-bit Data)  |  MREQ# / IORQ# / RD# / WR# / M1# / INT#
      </text>

      <!-- Vertical Bus Taps (Top Row) -->
      <line x1="120" y1="158" x2="120" y2="218" stroke="#38bdf8" stroke-width="2.2" marker-end="url(#arr-cyan)" marker-start="url(#arr-cyan)"/>
      <line x1="340" y1="158" x2="340" y2="218" stroke="#fbbf24" stroke-width="2" marker-end="url(#arr-amber)" marker-start="url(#arr-amber)"/>
      <line x1="440" y1="100" x2="500" y2="100" stroke="#fbbf24" stroke-width="2" marker-end="url(#arr-amber)"/>
      <line x1="600" y1="158" x2="600" y2="218" stroke="#fbbf24" stroke-width="1.6" stroke-dasharray="4 3"/>
      <line x1="840" y1="158" x2="840" y2="218" stroke="#a78bfa" stroke-width="1.8" stroke-dasharray="5 3"/>

      <!-- Vertical Bus Taps (Bottom Row: I/O Peripherals) -->
      <line x1="115" y1="246" x2="115" y2="294" stroke="#34d399" stroke-width="2" marker-end="url(#arr-emerald)" marker-start="url(#arr-emerald)"/>
      <line x1="310" y1="246" x2="310" y2="294" stroke="#34d399" stroke-width="2" marker-end="url(#arr-emerald)" marker-start="url(#arr-emerald)"/>
      <line x1="505" y1="246" x2="505" y2="294" stroke="#34d399" stroke-width="2" marker-end="url(#arr-emerald)" marker-start="url(#arr-emerald)"/>
      <line x1="700" y1="246" x2="700" y2="294" stroke="#34d399" stroke-width="2" marker-end="url(#arr-emerald)" marker-start="url(#arr-emerald)"/>
      <line x1="875" y1="246" x2="875" y2="294" stroke="#34d399" stroke-width="2" marker-end="url(#arr-emerald)" marker-start="url(#arr-emerald)"/>

      <!-- NODE: Z80 CPU -->
      <g class="svg-node selected" data-node="cpu">
        <rect class="node-box" x="28" y="42" width="184" height="116" rx="12" fill="#132542" stroke="#38bdf8" stroke-width="2.2"/>
        <text x="120" y="72" text-anchor="middle" fill="#38bdf8" font-family="Segoe UI, sans-serif" font-size="14" font-weight="700">Z80 CPU</text>
        <text x="120" y="92" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="11.5">Z84C0010PEC @ 10 MHz</text>
        <text x="120" y="114" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="11">8-bit CMOS Processor</text>
        <text x="120" y="132" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="10.5">IM 1 + IM 2 Daisy-Chain</text>
      </g>

      <!-- NODE: MMU -->
      <g class="svg-node" data-node="mmu">
        <rect class="node-box" x="242" y="42" width="198" height="116" rx="12" fill="#241e12" stroke="#fbbf24" stroke-width="1.8"/>
        <text x="341" y="72" text-anchor="middle" fill="#fbbf24" font-family="Segoe UI, sans-serif" font-size="14" font-weight="700">Hardware MMU</text>
        <text x="341" y="92" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="11.5">Dual 74LS670 (4x16 KB)</text>
        <text x="341" y="114" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="11">Maps A14..A15 -> 1 MB</text>
        <text x="341" y="132" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="10.5">Ports 0x70..0x74</text>
      </g>

      <!-- NODE: Memory (Flash + SRAM) -->
      <g class="svg-node" data-node="memory">
        <rect class="node-box" x="502" y="28" width="210" height="130" rx="12" fill="#1d1a2e" stroke="#fbbf24" stroke-width="1.8"/>
        <text x="607" y="54" text-anchor="middle" fill="#fbbf24" font-family="Segoe UI, sans-serif" font-size="14" font-weight="700">1 MB Banked Memory</text>
        <rect x="518" y="66" width="178" height="36" rx="6" fill="#13192b" stroke="#f59e0b" stroke-width="1.2"/>
        <text x="607" y="83" text-anchor="middle" fill="#fde68a" font-family="Consolas, monospace" font-size="11" font-weight="700">512 KB Flash (SST39SF040)</text>
        <text x="607" y="96" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="9.5">32 Banks x 16 KB (Monitor v2)</text>
        <rect x="518" y="110" width="178" height="36" rx="6" fill="#13192b" stroke="#38bdf8" stroke-width="1.2"/>
        <text x="607" y="127" text-anchor="middle" fill="#bae6fd" font-family="Consolas, monospace" font-size="11" font-weight="700">512 KB SRAM (AS6C4008)</text>
        <text x="607" y="140" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="9.5">32 Banks x 16 KB (448 KB Free)</text>
      </g>

      <!-- NODE: General-Purpose Expansion Cartridge Slot -->
      <g class="svg-node" data-node="programmer">
        <rect class="node-box" x="744" y="42" width="208" height="116" rx="12" fill="#1d1533" stroke="#a78bfa" stroke-width="1.8" stroke-dasharray="6 3"/>
        <text x="848" y="70" text-anchor="middle" fill="#c4b5fd" font-family="Segoe UI, sans-serif" font-size="13.5" font-weight="700">Cartridge Expansion Slot</text>
        <text x="848" y="90" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="10.8">Full Z80 Bus + E_A14..18</text>
        <text x="848" y="111" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="11">General-Purpose Modular Slot</text>
        <text x="848" y="131" text-anchor="middle" fill="#ddd6fe" font-family="Consolas, monospace" font-size="10">e.g. ROM Programmer • MIDI</text>
      </g>

      <!-- NODE: V9938 Video -->
      <g class="svg-node" data-node="vdp">
        <rect class="node-box" x="28" y="294" width="174" height="112" rx="12" fill="#10292b" stroke="#34d399" stroke-width="1.8"/>
        <text x="115" y="320" text-anchor="middle" fill="#34d399" font-family="Segoe UI, sans-serif" font-size="13.5" font-weight="700">Yamaha V9938 VDP</text>
        <text x="115" y="339" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="11">Ports 0x40..0x43</text>
        <text x="115" y="359" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="11">128 KB VRAM • MSX2 RGB</text>
        <text x="115" y="377" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="10">Text 2 / Screen 5-7-8 / Blitter</text>
        <text x="115" y="394" text-anchor="middle" fill="#fb7185" font-family="Consolas, monospace" font-size="9.5">IM 1: VBlank + R#19 H-Int</text>
      </g>

      <!-- NODE: Dual Audio (YM3812 + SAA1099) -->
      <g class="svg-node" data-node="audio">
        <rect class="node-box" x="222" y="294" width="176" height="112" rx="12" fill="#2b1726" stroke="#fb7185" stroke-width="1.8"/>
        <text x="310" y="320" text-anchor="middle" fill="#fb7185" font-family="Segoe UI, sans-serif" font-size="13.5" font-weight="700">Dual Sound Card</text>
        <text x="310" y="339" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="10.8">YM3812 OPL2 (0x50-51)</text>
        <text x="310" y="357" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="10.8">SAA1099 PSG (0x30-31)</text>
        <text x="310" y="377" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10.5">9-Ch FM Synth + 6-Ch Stereo</text>
        <text x="310" y="394" text-anchor="middle" fill="#fda4af" font-family="Consolas, monospace" font-size="9.5">VGM Player + IM 2 BGM/SFX</text>
      </g>

      <!-- NODE: Z80 CTC + SIO/2 -->
      <g class="svg-node" data-node="ctcsio">
        <rect class="node-box" x="418" y="294" width="174" height="112" rx="12" fill="#132542" stroke="#38bdf8" stroke-width="1.8"/>
        <text x="505" y="320" text-anchor="middle" fill="#38bdf8" font-family="Segoe UI, sans-serif" font-size="13.5" font-weight="700">Z80 CTC + SIO/2</text>
        <text x="505" y="339" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="10.8">CTC 0x20-23 | SIO 0x10-13</text>
        <text x="505" y="359" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10.5">ChA Terminal • ChB SerialFS</text>
        <text x="505" y="377" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="10">115,200 bps • Ch0 200 Hz IRQ</text>
        <text x="505" y="394" text-anchor="middle" fill="#7dd3fc" font-family="Consolas, monospace" font-size="9.5">IM 2 Priority #1 (CTC) &amp; #2 (SIO)</text>
      </g>

      <!-- NODE: Z80 PIO (SPI + I2C) -->
      <g class="svg-node" data-node="pio">
        <rect class="node-box" x="612" y="294" width="176" height="112" rx="12" fill="#132b22" stroke="#34d399" stroke-width="1.8"/>
        <text x="700" y="320" text-anchor="middle" fill="#34d399" font-family="Segoe UI, sans-serif" font-size="13.5" font-weight="700">Z80 PIO (SPI + I2C)</text>
        <text x="700" y="339" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="11">Ports 0x00..0x03</text>
        <text x="700" y="359" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10.5">Port B: Dual SD SPI + I2C</text>
        <text x="700" y="377" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="10">DS3231 RTC + AT24C32 EEPROM</text>
        <text x="700" y="394" text-anchor="middle" fill="#6ee7b7" font-family="Consolas, monospace" font-size="9.5">IM 2 Priority #3 (1 Hz SQW)</text>
      </g>

      <!-- NODE: AZERTY Keyboard -->
      <g class="svg-node" data-node="keyboard">
        <rect class="node-box" x="808" y="294" width="144" height="112" rx="12" fill="#2b2113" stroke="#fb923c" stroke-width="1.8"/>
        <text x="880" y="320" text-anchor="middle" fill="#fb923c" font-family="Segoe UI, sans-serif" font-size="13.5" font-weight="700">AZERTY Kbd</text>
        <text x="880" y="339" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="11">Ports 0x60..0x6F</text>
        <text x="880" y="359" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10.5">Direct Matrix Scan</text>
        <text x="880" y="377" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="10">Port 0x6D Arrows</text>
        <text x="880" y="394" text-anchor="middle" fill="#fdba74" font-family="Consolas, monospace" font-size="9.5">Exit Key: ² (0xB2)</text>
      </g>

      <!-- Sub-peripherals under PIO -->
      <line x1="655" y1="406" x2="655" y2="442" stroke="#34d399" stroke-width="1.6" marker-end="url(#arr-emerald)"/>
      <line x1="745" y1="406" x2="745" y2="442" stroke="#34d399" stroke-width="1.6" marker-end="url(#arr-emerald)"/>

      <rect x="578" y="444" width="142" height="44" rx="8" fill="#0f231e" stroke="#10b981" stroke-width="1.3"/>
      <text x="649" y="463" text-anchor="middle" fill="#6ee7b7" font-family="Consolas, monospace" font-size="10.5" font-weight="700">Dual MicroSD (B:, C:)</text>
      <text x="649" y="478" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="9.5">FAT16 + LFN Read/Write</text>

      <rect x="730" y="444" width="150" height="44" rx="8" fill="#0f231e" stroke="#10b981" stroke-width="1.3"/>
      <text x="805" y="463" text-anchor="middle" fill="#6ee7b7" font-family="Consolas, monospace" font-size="10.5" font-weight="700">DS3231 + AT24C32</text>
      <text x="805" y="478" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="9.5">I2C Clock + Boot Log</text>

      <!-- Sub-peripherals under SIO/2 (ChA Console + ChB SerialFS) -->
      <path d="M 465 406 L 465 424 L 366 424 L 366 442" fill="none" stroke="#38bdf8" stroke-width="1.6" marker-end="url(#arr-cyan)"/>
      <line x1="504" y1="406" x2="504" y2="442" stroke="#38bdf8" stroke-width="1.6" marker-end="url(#arr-cyan)"/>

      <rect x="300" y="444" width="132" height="44" rx="8" fill="#101f38" stroke="#38bdf8" stroke-width="1.3"/>
      <text x="366" y="463" text-anchor="middle" fill="#7dd3fc" font-family="Consolas, monospace" font-size="10.2" font-weight="700">Serial Console (ChA)</text>
      <text x="366" y="478" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="9.5">Terminal @ 115.2k</text>

      <rect x="440" y="444" width="130" height="44" rx="8" fill="#101f38" stroke="#38bdf8" stroke-width="1.3"/>
      <text x="505" y="463" text-anchor="middle" fill="#7dd3fc" font-family="Consolas, monospace" font-size="10.2" font-weight="700">Host PC (ChB • A:)</text>
      <text x="505" y="478" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="9.5">serialFS.py @ 115.2k</text>

      <!-- Sub-peripheral under VDP -->
      <line x1="115" y1="406" x2="115" y2="442" stroke="#34d399" stroke-width="1.6" marker-end="url(#arr-emerald)"/>
      <rect x="34" y="444" width="162" height="44" rx="8" fill="#0f231e" stroke="#34d399" stroke-width="1.3"/>
      <text x="115" y="463" text-anchor="middle" fill="#6ee7b7" font-family="Consolas, monospace" font-size="10.5" font-weight="700">RGB TV / Monitor</text>
      <text x="115" y="478" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="9.5">50 Hz PAL Analog RGB</text>

      <!-- IM 2 Daisy-Chain Arrow between CTC -> SIO -> PIO -->
      <path d="M 592 350 L 612 350" stroke="#fb7185" stroke-width="2" marker-end="url(#arr-rose)"/>
      <text x="602" y="343" text-anchor="middle" fill="#fb7185" font-family="Consolas, monospace" font-size="8.5" font-weight="700">IEO</text>
    </svg>`;
  };

  /* 2. 64 KB Virtual Memory Map & MMU Bank Switching Schematic */
  ns.schematics.memoryMap = function () {
    return `<svg viewBox="0 0 920 330" xmlns="http://www.w3.org/2000/svg" role="img" aria-label="Z80 64 KB Memory Map and 74LS670 MMU Paging">
      <!-- Z80 64 KB Virtual Space -->
      <text x="155" y="26" text-anchor="middle" fill="#38bdf8" font-family="Segoe UI, sans-serif" font-size="13.5" font-weight="700">Z80 64 KB Address Space</text>

      <!-- Page 0 -->
      <rect x="30" y="42" width="250" height="62" rx="8" fill="#291f10" stroke="#fbbf24" stroke-width="1.8"/>
      <text x="44" y="63" fill="#fbbf24" font-family="Consolas, monospace" font-size="11.5" font-weight="700">Page 0: 0x0000 - 0x3FFF (16 KB)</text>
      <text x="44" y="80" fill="#f1f5f9" font-family="Segoe UI, sans-serif" font-size="11">Monitor v2 ROM (Bank 0)</text>
      <text x="44" y="95" fill="#fde68a" font-family="Consolas, monospace" font-size="9.8">0x0038 IM1 Trampoline • 0x3E00 Jump Table</text>

      <!-- Flexible 32 KB User Space Grouping (Page 1 + Page 2) -->
      <rect x="20" y="107" width="270" height="142" rx="10" fill="rgba(56,189,248,0.06)" stroke="#38bdf8" stroke-width="1.2" stroke-dasharray="5 3"/>

      <!-- Page 1 -->
      <rect x="30" y="114" width="250" height="60" rx="8" fill="#10253f" stroke="#38bdf8" stroke-width="1.8"/>
      <text x="44" y="134" fill="#38bdf8" font-family="Consolas, monospace" font-size="11.5" font-weight="700">Page 1: 0x4000 - 0x7FFF (16 KB)</text>
      <text x="44" y="150" fill="#f1f5f9" font-family="Segoe UI, sans-serif" font-size="11">User Space — Default RAM Bank 1</text>
      <text x="44" y="165" fill="#94a3b8" font-family="Consolas, monospace" font-size="9.6">Entry at 0x4000 • Code / Data / Remappable</text>

      <!-- Page 2 -->
      <rect x="30" y="182" width="250" height="60" rx="8" fill="#10253f" stroke="#34d399" stroke-width="1.8"/>
      <text x="44" y="202" fill="#34d399" font-family="Consolas, monospace" font-size="11.5" font-weight="700">Page 2: 0x8000 - 0xBFFF (16 KB)</text>
      <text x="44" y="218" fill="#f1f5f9" font-family="Segoe UI, sans-serif" font-size="11">User Space — Default RAM Bank 2</text>
      <text x="44" y="233" fill="#6ee7b7" font-family="Consolas, monospace" font-size="9.6">Contiguous &gt;16 KB App OR Bank-Switch Window</text>

      <!-- Page 3 -->
      <rect x="30" y="252" width="250" height="62" rx="8" fill="#231636" stroke="#a78bfa" stroke-width="1.8"/>
      <text x="44" y="273" fill="#c4b5fd" font-family="Consolas, monospace" font-size="11.5" font-weight="700">Page 3: 0xC000 - 0xFFFF (16 KB)</text>
      <text x="44" y="290" fill="#f1f5f9" font-family="Segoe UI, sans-serif" font-size="11">Monitor Variables &amp; Stack (Bank 3)</text>
      <text x="44" y="305" fill="#ddd6fe" font-family="Consolas, monospace" font-size="9.8">0xC000 IRQ Vec / FAT Buffers • 0xFF00 SP</text>

      <!-- Center MMU Box -->
      <rect x="355" y="98" width="170" height="150" rx="12" fill="#1b2438" stroke="#fbbf24" stroke-width="2"/>
      <text x="440" y="128" text-anchor="middle" fill="#fbbf24" font-family="Segoe UI, sans-serif" font-size="14" font-weight="700">74LS670 MMU</text>
      <text x="440" y="150" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="11">4 Page Registers</text>
      <text x="440" y="172" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="10">Bit 7 = 0: Flash ROM</text>
      <text x="440" y="190" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="10">Bit 7 = 1: SRAM</text>
      <text x="440" y="212" text-anchor="middle" fill="#7dd3fc" font-family="Consolas, monospace" font-size="10">Bits 4..0 = Bank 0..31</text>
      <text x="440" y="232" text-anchor="middle" fill="#fde68a" font-family="Consolas, monospace" font-size="9.8">32 KB Contiguous User RAM</text>

      <!-- Connecting Lines Left -> MMU -->
      <path d="M 280 73 L 355 135" stroke="#fbbf24" stroke-width="1.8"/>
      <path d="M 280 143 L 355 158" stroke="#38bdf8" stroke-width="1.8"/>
      <path d="M 280 213 L 355 186" stroke="#34d399" stroke-width="2.2"/>
      <path d="M 280 283 L 355 218" stroke="#a78bfa" stroke-width="1.8"/>

      <!-- Physical Chips (Right) -->
      <text x="745" y="26" text-anchor="middle" fill="#fbbf24" font-family="Segoe UI, sans-serif" font-size="13.5" font-weight="700">1 MB Physical Memory Chips</text>

      <!-- Flash ROM -->
      <rect x="600" y="42" width="290" height="122" rx="10" fill="#211a12" stroke="#f59e0b" stroke-width="1.8"/>
      <text x="745" y="66" text-anchor="middle" fill="#fbbf24" font-family="Consolas, monospace" font-size="12" font-weight="700">512 KB Flash (SST39SF040)</text>
      <rect x="616" y="76" width="258" height="22" rx="4" fill="#3b2a10" stroke="#fbbf24" stroke-width="1"/>
      <text x="745" y="91" text-anchor="middle" fill="#fef3c7" font-family="Consolas, monospace" font-size="10">Bank 0: Monitor v2 Core + Jump Table</text>
      <rect x="616" y="102" width="258" height="22" rx="4" fill="#312413" stroke="#d97706" stroke-width="1"/>
      <text x="745" y="117" text-anchor="middle" fill="#fde68a" font-family="Consolas, monospace" font-size="10">Bank 1: VDP_T2_Init + Boot Splash + Fonts</text>
      <rect x="616" y="128" width="258" height="24" rx="4" fill="#17130e" stroke="#78716c" stroke-width="1" stroke-dasharray="4 2"/>
      <text x="745" y="144" text-anchor="middle" fill="#a8a29e" font-family="Consolas, monospace" font-size="10">Banks 2..31: 480 KB Free (BASIC / OS)</text>

      <!-- SRAM -->
      <rect x="600" y="180" width="290" height="134" rx="10" fill="#0f2136" stroke="#38bdf8" stroke-width="1.8"/>
      <text x="745" y="204" text-anchor="middle" fill="#38bdf8" font-family="Consolas, monospace" font-size="12" font-weight="700">512 KB SRAM (AS6C4008)</text>
      <rect x="616" y="214" width="258" height="22" rx="4" fill="#163252" stroke="#38bdf8" stroke-width="1"/>
      <text x="745" y="229" text-anchor="middle" fill="#e0f2fe" font-family="Consolas, monospace" font-size="10">Banks 1 &amp; 2: 32 KB User Program Space</text>
      <rect x="616" y="240" width="258" height="22" rx="4" fill="#231940" stroke="#a78bfa" stroke-width="1"/>
      <text x="745" y="255" text-anchor="middle" fill="#ede9fe" font-family="Consolas, monospace" font-size="10">Bank 3: Monitor RAM, FAT Buffers &amp; Stack</text>
      <rect x="616" y="266" width="258" height="36" rx="4" fill="#0e2f26" stroke="#34d399" stroke-width="1.2"/>
      <text x="745" y="282" text-anchor="middle" fill="#a7f3d0" font-family="Consolas, monospace" font-size="10" font-weight="700">Banks 4..31: 448 KB Banked Extended RAM</text>
      <text x="745" y="296" text-anchor="middle" fill="#6ee7b7" font-family="Consolas, monospace" font-size="9.5">Used by VGM Player for full-song RAM streaming</text>

      <!-- Connecting Lines MMU -> Physical -->
      <path d="M 525 145 L 600 100" stroke="#fbbf24" stroke-width="2"/>
      <path d="M 525 205 L 600 245" stroke="#38bdf8" stroke-width="2"/>
      <path d="M 525 220 L 600 284" stroke="#34d399" stroke-width="1.8" stroke-dasharray="5 3"/>
    </svg>`;
  };

  /* 3. Interrupt Architecture Schematic (IM 1 vs IM 2 Daisy-Chain) */
  ns.schematics.interrupts = function () {
    return `<svg viewBox="0 0 920 230" xmlns="http://www.w3.org/2000/svg" role="img" aria-label="Z80 Interrupt Mode 1 and Mode 2 Daisy-Chain Architecture">
      <!-- Left Box: IM 1 -->
      <rect x="20" y="18" width="385" height="194" rx="12" fill="#1c1528" stroke="#fb7185" stroke-width="1.8"/>
      <text x="212" y="44" text-anchor="middle" fill="#fb7185" font-family="Segoe UI, sans-serif" font-size="14" font-weight="700">IM 1 — V9938 Raster &amp; VBlank Interrupts</text>
      <rect x="40" y="60" width="145" height="54" rx="8" fill="#10292b" stroke="#34d399" stroke-width="1.4"/>
      <text x="112" y="83" text-anchor="middle" fill="#6ee7b7" font-family="Consolas, monospace" font-size="11" font-weight="700">Yamaha V9938</text>
      <text x="112" y="100" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="9.5">VBlank (IE0) + Line R#19</text>
      <line x1="185" y1="87" x2="225" y2="87" stroke="#fb7185" stroke-width="2"/>
      <rect x="225" y="60" width="160" height="54" rx="8" fill="#2b1726" stroke="#fb7185" stroke-width="1.4"/>
      <text x="305" y="82" text-anchor="middle" fill="#fecdd3" font-family="Consolas, monospace" font-size="11" font-weight="700">ROM 0x0038 Trampoline</text>
      <text x="305" y="99" text-anchor="middle" fill="#fda4af" font-family="Consolas, monospace" font-size="9.2">PUSH HL / JP (0xC000)</text>
      <text x="212" y="142" text-anchor="middle" fill="#cbd5e1" font-family="Segoe UI, sans-serif" font-size="11">Preserves ALL registers &amp; flags into RAM ISR</text>
      <text x="212" y="162" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="10">Used by irq_vdp.bin for jitter-free split-screen</text>
      <text x="212" y="180" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="10">&amp; HBlank-locked Copper Rainbow Bars!</text>

      <!-- Right Box: IM 2 Daisy-Chain -->
      <rect x="430" y="18" width="470" height="194" rx="12" fill="#102038" stroke="#38bdf8" stroke-width="1.8"/>
      <text x="665" y="44" text-anchor="middle" fill="#38bdf8" font-family="Segoe UI, sans-serif" font-size="14" font-weight="700">IM 2 — Hardware IEI / IEO Priority Daisy-Chain</text>

      <!-- Priority 1: CTC -->
      <rect x="450" y="62" width="128" height="62" rx="8" fill="#132d4f" stroke="#38bdf8" stroke-width="1.6"/>
      <text x="514" y="82" text-anchor="middle" fill="#7dd3fc" font-family="Consolas, monospace" font-size="11" font-weight="700">#1 Z80 CTC</text>
      <text x="514" y="98" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="9.5">Ch0 @ 200.32 Hz</text>
      <text x="514" y="113" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="9">BGM + SFX Engine</text>

      <line x1="578" y1="93" x2="604" y2="93" stroke="#fbbf24" stroke-width="2"/>
      <text x="591" y="85" text-anchor="middle" fill="#fbbf24" font-family="Consolas, monospace" font-size="8.5">IEO</text>

      <!-- Priority 2: SIO -->
      <rect x="604" y="62" width="128" height="62" rx="8" fill="#132d4f" stroke="#38bdf8" stroke-width="1.6"/>
      <text x="668" y="82" text-anchor="middle" fill="#7dd3fc" font-family="Consolas, monospace" font-size="11" font-weight="700">#2 Z80 SIO/2</text>
      <text x="668" y="98" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="9.5">ChA RX Async</text>
      <text x="668" y="113" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="9">Vector Table +0x20</text>

      <line x1="732" y1="93" x2="758" y2="93" stroke="#fbbf24" stroke-width="2"/>
      <text x="745" y="85" text-anchor="middle" fill="#fbbf24" font-family="Consolas, monospace" font-size="8.5">IEO</text>

      <!-- Priority 3: PIO -->
      <rect x="758" y="62" width="124" height="62" rx="8" fill="#102b24" stroke="#34d399" stroke-width="1.6"/>
      <text x="820" y="82" text-anchor="middle" fill="#6ee7b7" font-family="Consolas, monospace" font-size="11" font-weight="700">#3 Z80 PIO</text>
      <text x="820" y="98" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="9.5">Port B2 (1 Hz)</text>
      <text x="820" y="113" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="9">DS3231 RTC SQW</text>

      <text x="665" y="152" text-anchor="middle" fill="#cbd5e1" font-family="Segoe UI, sans-serif" font-size="11">Hardware-vectored 256-byte table (I register + peripheral byte)</text>
      <text x="665" y="172" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="10">Powers preemptive 50 Hz YM3812 music in Tetris, Arkanoid, Cracktro &amp; irq_music!</text>
    </svg>`;
  };

  /* 4. Monitor v2 Boot, Unified 3-Drive FS & Execution Flow Schematic */
  ns.schematics.monitorFlow = function () {
    return `<svg viewBox="0 0 960 320" xmlns="http://www.w3.org/2000/svg" role="img" aria-label="Monitor v2 Boot Sequence and Unified 3-Drive Execution Flow">
      <defs>
        <marker id="m-arr" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto">
          <path d="M 0 1 L 10 5 L 0 9 z" fill="#38bdf8"/>
        </marker>
      </defs>

      <!-- Row 1: Cold Boot Pipeline -->
      <text x="24" y="26" fill="#fbbf24" font-family="Consolas, monospace" font-size="11.5" font-weight="700">1. COLD BOOT PIPELINE (Flash Bank 0 + Bank 1)</text>

      <rect x="24" y="40" width="150" height="62" rx="8" fill="#16233b" stroke="#38bdf8" stroke-width="1.5"/>
      <text x="99" y="64" text-anchor="middle" fill="#38bdf8" font-family="Consolas, monospace" font-size="11" font-weight="700">MMU + SP Init</text>
      <text x="99" y="82" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10">Pages 0..3 • SP=0xFF00</text>
      <line x1="174" y1="71" x2="206" y2="71" stroke="#38bdf8" stroke-width="1.8" marker-end="url(#m-arr)"/>

      <rect x="208" y="40" width="166" height="62" rx="8" fill="#241e12" stroke="#fbbf24" stroke-width="1.5"/>
      <text x="291" y="64" text-anchor="middle" fill="#fbbf24" font-family="Consolas, monospace" font-size="11" font-weight="700">ROM Bank 1 Splash</text>
      <text x="291" y="82" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10">Boot Logo + Chime + T2</text>
      <line x1="374" y1="71" x2="406" y2="71" stroke="#38bdf8" stroke-width="1.8" marker-end="url(#m-arr)"/>

      <rect x="408" y="40" width="162" height="62" rx="8" fill="#132b22" stroke="#34d399" stroke-width="1.5"/>
      <text x="489" y="64" text-anchor="middle" fill="#34d399" font-family="Consolas, monospace" font-size="11" font-weight="700">RTC &amp; EEPROM</text>
      <text x="489" y="82" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10">Read Prev Boot • Log Now</text>
      <line x1="570" y1="71" x2="602" y2="71" stroke="#38bdf8" stroke-width="1.8" marker-end="url(#m-arr)"/>

      <rect x="604" y="40" width="154" height="62" rx="8" fill="#132b22" stroke="#34d399" stroke-width="1.5"/>
      <text x="681" y="64" text-anchor="middle" fill="#34d399" font-family="Consolas, monospace" font-size="11" font-weight="700">Mount C: (SD)</text>
      <text x="681" y="82" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10">Park CS1/CS2 • FAT16</text>
      <line x1="758" y1="71" x2="790" y2="71" stroke="#38bdf8" stroke-width="1.8" marker-end="url(#m-arr)"/>

      <rect x="792" y="40" width="144" height="62" rx="8" fill="#1e1738" stroke="#a78bfa" stroke-width="1.8"/>
      <text x="864" y="64" text-anchor="middle" fill="#c4b5fd" font-family="Consolas, monospace" font-size="11" font-weight="700">Shell C:&gt;</text>
      <text x="864" y="82" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10">80x24 Text 2 Prompt</text>

      <!-- Row 2: Unified Filesystem & Program Execution -->
      <text x="24" y="144" fill="#38bdf8" font-family="Consolas, monospace" font-size="11.5" font-weight="700">2. UNIFIED SHELL DISPATCH &amp; 32 KB PROGRAM LOADER</text>

      <!-- Shell Parser -->
      <rect x="24" y="160" width="190" height="132" rx="10" fill="#16233b" stroke="#38bdf8" stroke-width="1.8"/>
      <text x="119" y="186" text-anchor="middle" fill="#38bdf8" font-family="Segoe UI, sans-serif" font-size="13" font-weight="700">Interactive Shell</text>
      <text x="119" y="207" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="10.5">LineEdit (Insert/Arrows)</text>
      <text x="119" y="227" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10.5">1. Built-in Commands</text>
      <text x="119" y="245" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10.5">2. DOS-style Fallback:</text>
      <text x="119" y="263" text-anchor="middle" fill="#fde68a" font-family="Consolas, monospace" font-size="10">typing "tetris" -> TETRIS.BIN</text>

      <!-- Arrows to Drives -->
      <line x1="214" y1="194" x2="268" y2="194" stroke="#38bdf8" stroke-width="1.8" marker-end="url(#m-arr)"/>
      <line x1="214" y1="258" x2="268" y2="258" stroke="#34d399" stroke-width="1.8" marker-end="url(#m-arr)"/>

      <!-- Drive A: SerialFS -->
      <rect x="270" y="160" width="206" height="58" rx="8" fill="#102138" stroke="#38bdf8" stroke-width="1.5"/>
      <text x="373" y="183" text-anchor="middle" fill="#7dd3fc" font-family="Consolas, monospace" font-size="11.5" font-weight="700">A: SerialFS (PC Host)</text>
      <text x="373" y="202" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10">SIO ChB 115.2k • Full Size Load</text>

      <!-- Drives B:/C: SD FAT16 -->
      <rect x="270" y="232" width="206" height="60" rx="8" fill="#102b24" stroke="#34d399" stroke-width="1.5"/>
      <text x="373" y="255" text-anchor="middle" fill="#6ee7b7" font-family="Consolas, monospace" font-size="11.5" font-weight="700">B: &amp; C: Dual MicroSD</text>
      <text x="373" y="274" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10">FAT16 + LFN • Up to 32 KB Load</text>

      <!-- Arrows to User RAM -->
      <line x1="476" y1="194" x2="536" y2="216" stroke="#38bdf8" stroke-width="1.8" marker-end="url(#m-arr)"/>
      <line x1="476" y1="258" x2="536" y2="236" stroke="#34d399" stroke-width="1.8" marker-end="url(#m-arr)"/>

      <!-- User Program RAM -->
      <rect x="538" y="160" width="196" height="132" rx="10" fill="#1e1738" stroke="#a78bfa" stroke-width="1.8"/>
      <text x="636" y="186" text-anchor="middle" fill="#c4b5fd" font-family="Segoe UI, sans-serif" font-size="13" font-weight="700">User Program RAM</text>
      <text x="636" y="207" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="11">0x4000 .. 0xBFFF (32 KB)</text>
      <text x="636" y="229" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10.5">CALL 0x4000 to execute</text>
      <text x="636" y="250" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10.5">Clean RET back to Shell</text>
      <text x="636" y="272" text-anchor="middle" fill="#fde68a" font-family="Consolas, monospace" font-size="9.5">Auto DI / IM 1 / Page 2 Restore</text>

      <!-- Bidirectional API link to ROM Jump Table -->
      <line x1="734" y1="226" x2="778" y2="226" stroke="#fbbf24" stroke-width="2" stroke-dasharray="4 2"/>
      <rect x="780" y="160" width="156" height="132" rx="10" fill="#241e12" stroke="#fbbf24" stroke-width="1.8"/>
      <text x="858" y="186" text-anchor="middle" fill="#fbbf24" font-family="Segoe UI, sans-serif" font-size="13" font-weight="700">ROM API</text>
      <text x="858" y="206" text-anchor="middle" fill="#f1f5f9" font-family="Consolas, monospace" font-size="11">0x3E00 Jump Table</text>
      <text x="858" y="226" text-anchor="middle" fill="#94a3b8" font-family="Segoe UI, sans-serif" font-size="10">61 OS Routines:</text>
      <text x="858" y="244" text-anchor="middle" fill="#fde68a" font-family="Consolas, monospace" font-size="9.5">STDIO • VDP • SIO</text>
      <text x="858" y="260" text-anchor="middle" fill="#fde68a" font-family="Consolas, monospace" font-size="9.5">MMU • FAT16 • RTC</text>
      <text x="858" y="276" text-anchor="middle" fill="#94a3b8" font-family="Consolas, monospace" font-size="9">Zero code duplication!</text>
    </svg>`;
  };
})(window.Z80Doc = window.Z80Doc || {});
