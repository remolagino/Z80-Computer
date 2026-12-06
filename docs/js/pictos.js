/* ==========================================================================
   Z80 Homebrew Computer — Bespoke Inline SVG Picto Library
   ========================================================================== */

(function (ns) {
  "use strict";

  const PICTOS = {
    cpu: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <rect x="6" y="6" width="12" height="12" rx="2"/>
      <rect x="9.5" y="9.5" width="5" height="5" rx="0.5" fill="currentColor" opacity="0.25"/>
      <path d="M9 2v4M12 2v4M15 2v4M9 18v4M12 18v4M15 18v4M2 9h4M2 12h4M2 15h4M18 9h4M18 12h4M18 15h4"/>
    </svg>`,

    mmu: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <rect x="3" y="4" width="18" height="4" rx="1"/>
      <rect x="3" y="10" width="18" height="4" rx="1"/>
      <rect x="3" y="16" width="18" height="4" rx="1"/>
      <path d="M7 6h2M7 12h5M7 18h8"/>
    </svg>`,

    rom: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <rect x="5" y="3" width="14" height="18" rx="2"/>
      <circle cx="12" cy="10" r="2.5"/>
      <path d="M9 16h6M2 7h3M2 12h3M2 17h3M19 7h3M19 12h3M19 17h3"/>
    </svg>`,

    vdp: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <rect x="2" y="4" width="20" height="14" rx="2"/>
      <path d="M8 21h8M12 18v3"/>
      <path d="M6 13l3-3 3 2.5 4-4.5 2 2"/>
    </svg>`,

    audio: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <path d="M3 12h2l2-6 3 12 3-9 2 6 2-3h4"/>
      <circle cx="19" cy="6" r="2"/>
    </svg>`,

    psg: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <path d="M4 17V7l6 3v7"/>
      <circle cx="8" cy="17" r="2"/>
      <path d="M14 14V5l6 2v9"/>
      <circle cx="18" cy="16" r="2"/>
    </svg>`,

    timer: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <circle cx="12" cy="13" r="8"/>
      <path d="M12 9v4l3 2M9 2h6M12 2v3"/>
    </svg>`,

    serial: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <rect x="3" y="6" width="18" height="12" rx="3"/>
      <circle cx="8" cy="10.5" r="1" fill="currentColor"/>
      <circle cx="12" cy="10.5" r="1" fill="currentColor"/>
      <circle cx="16" cy="10.5" r="1" fill="currentColor"/>
      <circle cx="10" cy="14" r="1" fill="currentColor"/>
      <circle cx="14" cy="14" r="1" fill="currentColor"/>
    </svg>`,

    sdcard: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <path d="M6 3h9l4 4v14a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1z"/>
      <path d="M9 7v3M12 7v3M15 8v2"/>
    </svg>`,

    keyboard: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <rect x="2" y="5" width="20" height="14" rx="2"/>
      <path d="M6 9h.01M10 9h.01M14 9h.01M18 9h.01M6 12.5h.01M10 12.5h.01M14 12.5h.01M18 12.5h.01M8 16h8"/>
    </svg>`,

    rtc: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <circle cx="12" cy="12" r="9"/>
      <path d="M12 7v5l3.5 2"/>
    </svg>`,

    terminal: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <rect x="3" y="4" width="18" height="16" rx="2"/>
      <path d="M7 9l3 3-3 3M13 15h4"/>
    </svg>`,

    gamepad: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <rect x="2" y="7" width="20" height="11" rx="5"/>
      <path d="M8 10v5M5.5 12.5h5"/>
      <circle cx="16" cy="11.5" r="1" fill="currentColor"/>
      <circle cx="18.5" cy="13.5" r="1" fill="currentColor"/>
    </svg>`,

    tetris: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <rect x="9" y="4" width="6" height="6" rx="1"/>
      <rect x="3" y="10" width="6" height="6" rx="1"/>
      <rect x="9" y="10" width="6" height="6" rx="1"/>
      <rect x="15" y="10" width="6" height="6" rx="1"/>
    </svg>`,

    sparkle: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <path d="M12 2l2.4 6.6L21 11l-6.6 2.4L12 20l-2.4-6.6L3 11l6.6-2.4L12 2z"/>
    </svg>`,

    image: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <rect x="3" y="4" width="18" height="16" rx="2"/>
      <circle cx="8.5" cy="9.5" r="1.5"/>
      <path d="M21 16l-5-5-6 6-3-3-4 4"/>
    </svg>`,

    wrench: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <path d="M14.7 6.3a4 4 0 0 0-5.4 5.4l-5.6 5.6a2 2 0 1 0 2.8 2.8l5.6-5.6a4 4 0 0 0 5.4-5.4l-2.2 2.2-2.8-2.8 2.2-2.2z"/>
    </svg>`,

    irq: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <path d="M13 2L4 14h7l-1 8 9-12h-7l1-8z"/>
    </svg>`,

    cartridge: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
      <path d="M5 3h14v13l-2 2v3H7v-3l-2-2V3z"/>
      <path d="M8 7h8v5H8zM9 18v3M12 18v3M15 18v3"/>
    </svg>`
  };

  ns.getPicto = function (name) {
    return PICTOS[name] || PICTOS.cpu;
  };
})(window.Z80Doc = window.Z80Doc || {});
