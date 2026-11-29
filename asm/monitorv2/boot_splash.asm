; ==============================================================================
; boot_splash.asm - Custom MSX2-Style Boot Splash + Metallic Palette Sweep
; Lives in Monitor v2 ROM Bank 1 (mapped at 0x8000 at cold boot, zero Bank 0 cost)
;
; Uses custom 16-color indexed artwork (z80_splash.bmp -> boot_logo_rle.inc):
;   - Index 0      : Pure Black banner
;   - Index 1      : Royal Blue background & border (matches Monitor v2!)
;   - Indices 2..14: 13-step Z80 metallic crimson/chrome gradient (animated!)
;   - Index 15     : Pure White RAM readout text
; ==============================================================================

    IFNDEF __BOOT_SPLASH__
    DEFINE __BOOT_SPLASH__ 1

BS_VDP_DATA     EQU 0x40
BS_VDP_CTRL     EQU 0x41
BS_VDP_PAL      EQU 0x42
BS_YM_ADDR      EQU 0x50
BS_YM_DATA      EQU 0x51

; ------------------------------------------------------------------------------
; Entry Point (called once from Monitor v2 cold boot while Bank 1 is at 0x8000)
; ------------------------------------------------------------------------------
BOOT_SPLASH:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL
    PUSH    IX
    PUSH    IY

    ; 1. Reset YM3812 cleanly & silence all channels
    CALL    BS_YM_RESET

    ; 2. Switch V9938 to SCREEN 5 (G4 256x212, 16 colors), display BLANKED
    LD      C, 1
    XOR     A                       ; R#1 = 0x00 (Display OFF during draw)
    CALL    BS_VDP_REG
    LD      C, 0
    LD      A, 0x06                 ; G4 (SCREEN 5)
    CALL    BS_VDP_REG
    LD      C, 2
    LD      A, 0x1F                 ; Page 0 @ 0x00000
    CALL    BS_VDP_REG
    LD      C, 7
    LD      A, 0x01                 ; Border = Index 1 (Royal Blue!)
    CALL    BS_VDP_REG
    LD      C, 8
    LD      A, 0x2A                 ; TP=1 (Index 0 Black opaque!), 64Kx4 VRAM, Sprites OFF
    CALL    BS_VDP_REG
    LD      C, 9
    LD      A, 0x82                 ; 212 lines, 50Hz PAL RGB
    CALL    BS_VDP_REG
    LD      C, 23
    LD      A, 148                  ; Start off-screen below (will scroll UP: 148 -> 255 -> 0)
    CALL    BS_VDP_REG

    ; Start with ALL 16 palette slots = Royal Blue so the 1s settle screen is
    ; 100% pure solid Royal Blue (zero logo peeking at the bottom!)
    LD      A, 1
    CALL    BS_FADE_PALETTE

    ; 3. Clear full 256x256 VRAM Page 0 to Index 1 (0x11 = Royal Blue)
    CALL    BS_CLEAR_PAGE0_BLUE

    ; 4. Decompress custom RLE splash image directly into VRAM @ Y = BS_IMG_Y_START
    LD      HL, BS_IMG_Y_START * 128
    CALL    BS_SET_VRAM_HL
    LD      HL, BS_IMG_RLE
    CALL    BS_DECODE_RLE

    ; 5. Turn display ON, wait ~1.0 s (50 VBlanks) of pure Royal Blue for TV sync,
    ;    then fade the logo in while gliding UP majestically!
    LD      C, 1
    LD      A, 0x40
    CALL    BS_VDP_REG

    ; Pre-configure all 5 YM3812 channels with GM Celesta (Release = 1)
    CALL    BS_YM_INIT_CELESTA

    ; ~3.0 seconds of pure solid Royal Blue screen (150 VBlanks @ 50Hz)
    ; gives HD-VC9900 + TV plenty of time to lock sync and unblank!
    LD      B, 150
    CALL    BS_WAIT_N_VB

    ; Glide UP (R#23: 148 -> 255 -> 0) while fading logo in smoothly from Royal Blue!
    LD      HL, BS_SCROLL_UP_TAB
    LD      D, 1                    ; Fade-in step 1..7 over first 7 scroll frames
.scroll_lp:
    LD      A, (HL)
    CP      0x7F                    ; Sentinel (scroll values are 148..255 and 0)
    JR      Z, .scroll_done
    CALL    BS_WAIT_VBLANK
    CALL    BS_WAIT_VBLANK          ; 2 VBlanks/step -> majestic cinematic glide
    LD      C, 23
    CALL    BS_VDP_REG
    ; Fade in from Royal Blue on first 7 steps, then snap to exact chrome palette
    LD      A, D
    CP      8
    JR      Z, .sc_load_full
    JR      NC, .sc_no_fade
    PUSH    DE
    CALL    BS_FADE_PALETTE
    POP     DE
    INC     D
    JR      .sc_no_fade
.sc_load_full:
    LD      A, 0xFF
    CALL    BS_LOAD_PALETTE
    INC     D
.sc_no_fade:
    INC     HL
    JR      .scroll_lp
.scroll_done:
    LD      C, 23
    XOR     A
    CALL    BS_VDP_REG

    ; 6. Brief beat, then Celesta chord buildup: "ta - ta - ta - ta - taaaa!"
    ;    Gleam #1 starts right as Note 4 (Re 5) hits; Gleam #2 follows cleanly
    LD      B, 6
    CALL    BS_WAIT_N_VB

    LD      A, 0                    ; Ch 0: Do 4 (C4)
    CALL    BS_YM_NOTE_ON
    LD      B, 8
    CALL    BS_WAIT_N_VB

    LD      A, 1                    ; Ch 1: Mi 4 (E4)
    CALL    BS_YM_NOTE_ON
    LD      B, 8
    CALL    BS_WAIT_N_VB

    LD      A, 2                    ; Ch 2: Sol 4 (G4)
    CALL    BS_YM_NOTE_ON
    LD      B, 8
    CALL    BS_WAIT_N_VB

    LD      A, 3                    ; Ch 3: Do 5 (C5)
    CALL    BS_YM_NOTE_ON
    LD      B, 10
    CALL    BS_WAIT_N_VB

    LD      A, 4                    ; Ch 4: Re 5 (D5 - "taaaa!")
    CALL    BS_YM_NOTE_ON

    ; 7. TWO glossy chrome metallic gleams (gate off chord right after Gleam #1
    ;    so its silky RR=1 fade rings out smoothly across Gleam #2 into console!)
    CALL    BS_DO_GLEAM
    CALL    BS_YM_GATE_OFF
    LD      A, 0xFF
    CALL    BS_LOAD_PALETTE
    LD      B, 10
    CALL    BS_WAIT_N_VB
    CALL    BS_DO_GLEAM

    ; Restore crisp chrome palette & brief final beat (~0.2 s) before fade
    LD      A, 0xFF
    CALL    BS_LOAD_PALETTE
    LD      B, 10
    CALL    BS_WAIT_N_VB

    ; 9. Slow cinematic fade into Royal Blue (7 steps * 5 VBlanks = ~0.7 s)
    LD      B, 7
.fade_lp:
    PUSH    BC
    LD      B, 5
    CALL    BS_WAIT_N_VB
    POP     BC
    LD      A, B                    ; 7 down to 1
    CALL    BS_FADE_PALETTE
    DJNZ    .fade_lp

    ; 9. Blank display (screen stays solid Royal Blue via R#7=1) & pre-clear
    ;    Text 2 VRAM (0x0000..0x077F = spaces, 0x0A00..0x0B7F = 0x00) BEFORE
    ;    VDP_T2_Init turns Text 2 ON -> ZERO garbage character flash!
    LD      C, 1
    XOR     A
    CALL    BS_VDP_REG
    LD      C, 23
    XOR     A
    CALL    BS_VDP_REG
    LD      C, 15
    XOR     A
    CALL    BS_VDP_REG

    ; Fill Text 2 Name Table (0x0000..0x077F, 1920 bytes) with 0x20 (' ')
    LD      HL, 0x0000
    CALL    BS_SET_VRAM_HL
    LD      BC, 1920
.clr_t2_txt:
    LD      A, 0x20
    OUT     (BS_VDP_DATA), A
    CALL    BS_IO_DELAY
    DEC     BC
    LD      A, B
    OR      C
    JR      NZ, .clr_t2_txt

    ; Fill Text 2 Color/Blink Table (0x0A00..0x0B7F, 384 bytes) with 0x00
    LD      HL, 0x0A00
    CALL    BS_SET_VRAM_HL
    LD      BC, 384
.clr_t2_col:
    XOR     A
    OUT     (BS_VDP_DATA), A
    CALL    BS_IO_DELAY
    DEC     BC
    LD      A, B
    OR      C
    JR      NZ, .clr_t2_col

    POP     IY
    POP     IX
    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

; ==============================================================================
; RLE Decoder -> VDP_DATA (HL = pointer to BS_IMG_RLE)
;   0x00       = end of stream
;   0x01..0x7F = copy N literal bytes
;   0x81..0xFF = repeat next byte (N & 0x7F) + 1 times
; ==============================================================================
BS_DECODE_RLE:
.rle_next:
    LD      A, (HL)
    INC     HL
    OR      A
    RET     Z
    BIT     7, A
    JR      NZ, .rle_rep
    ; Literal run of A bytes
    LD      B, A
.rle_lit:
    LD      A, (HL)
    INC     HL
    OUT     (BS_VDP_DATA), A
    CALL    BS_IO_DELAY
    DJNZ    .rle_lit
    JR      .rle_next
.rle_rep:
    AND     0x7F
    INC     A
    LD      B, A
    LD      A, (HL)
    INC     HL
.rle_rep_lp:
    OUT     (BS_VDP_DATA), A
    CALL    BS_IO_DELAY
    DJNZ    .rle_rep_lp
    JR      .rle_next

; ==============================================================================
; Palette Management (Custom 16-Color Gradient + Moving Metallic Gleam + Fade)
; ==============================================================================
; Input: A = gleam center (0..18 across gradient indices 2..14; 0xFF = base palette)
BS_LOAD_PALETTE:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL
    LD      D, A                    ; D = gleam pos

    LD      C, 16
    XOR     A
    CALL    BS_VDP_REG              ; Start at slot 0

    ; Slot 0: Pure Black (0, 0, 0) - banner
    XOR     A
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY

    ; Slot 1: Royal Blue (1, 1, 7) - matches Monitor v2 Text 2!
    LD      A, 0x17
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY
    LD      A, 0x01
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY

    ; Slots 2..14: 13-step Crimson/Rose gradient with moving metallic white shine!
    LD      HL, BS_BASE_GRAD13
    LD      B, 13
    LD      E, 0                    ; gradient step 0..12
.lp_grad:
    LD      A, D
    CP      0xFF
    JR      Z, .lp_base
    LD      A, E
    SUB     D
    JR      NC, .lp_abs
    NEG
.lp_abs:
    OR      A
    JR      Z, .lp_g0               ; Gleam core: pure dazzling white (7,7,7)
    CP      1
    JR      Z, .lp_g1               ; Gleam edge: bright silver-white (6,6,7)
    CP      2
    JR      Z, .lp_g2               ; Gleam halo: light silver (5,5,6)
.lp_base:
    LD      A, (HL)
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY
    INC     HL
    LD      A, (HL)
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY
    INC     HL
    JR      .lp_next
.lp_g0:
    LD      A, 0x77                 ; (7,7,7) Pure white
    LD      C, 0x07
    JR      .lp_emit_skip
.lp_g1:
    LD      A, 0x67                 ; (6,6,7) Bright silver-white
    LD      C, 0x06
    JR      .lp_emit_skip
.lp_g2:
    LD      A, 0x56                 ; (5,5,6) Light chrome
    LD      C, 0x05
.lp_emit_skip:
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY
    LD      A, C
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY
    INC     HL
    INC     HL
.lp_next:
    INC     E
    DJNZ    .lp_grad

    ; Slot 15: Pure White (7, 7, 7) - RAM readout text
    LD      A, 0x77
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY
    LD      A, 0x07
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY

    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

; Smoothly fade all slots (except Slot 1 Royal Blue) into Royal Blue (1, 1, 7)
; Input: A = 7 (start) down to 1 (Royal Blue)
BS_FADE_PALETTE:
    PUSH    BC
    LD      D, A                    ; D = 7..1
    LD      C, 16
    XOR     A
    CALL    BS_VDP_REG

    ; Slot 0 (Black banner) fades UP to Royal Blue (1,1,7): blue = 8 - D
    LD      A, 8
    SUB     D
    AND     0x07
    OR      0x10
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY
    LD      A, 0x01
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY

    ; Slot 1 stays Royal Blue (1, 1, 7)
    LD      A, 0x17
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY
    LD      A, 0x01
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY

    ; Slots 2..15 fade cleanly Silver/White -> Sky Blue -> Royal Blue (1, 1, 7)
    ; (R = D, G = D, B = 7 -> zero pink tint!)
    LD      A, D
    RLCA
    RLCA
    RLCA
    RLCA
    OR      0x07                    ; R=D, B=7
    LD      E, A
    LD      C, D                    ; G=D (pure silver -> blue fade!)
    LD      B, 14                   ; Slots 2..15
.fp_lp:
    LD      A, E
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY
    LD      A, C
    OUT     (BS_VDP_PAL), A
    CALL    BS_IO_DELAY
    DJNZ    .fp_lp
    POP     BC
    RET

; Wait B VBlanks
BS_WAIT_N_VB:
    CALL    BS_WAIT_VBLANK
    DJNZ    BS_WAIT_N_VB
    RET

; Single glossy chrome gleam sweep across gradient indices 2..14
BS_DO_GLEAM:
    LD      B, 17
    XOR     A
.dg_lp:
    PUSH    AF
    PUSH    BC
    CALL    BS_WAIT_VBLANK
    CALL    BS_WAIT_VBLANK          ; 2 VBlanks/step -> crisp gleaming sweep
    CALL    BS_LOAD_PALETTE
    POP     BC
    POP     AF
    INC     A
    DJNZ    .dg_lp
    RET

; ==============================================================================
; YM3812 OPL2 GM Celesta (Preset #8, Release = 2) 5-Voice Building Arpeggio
; ==============================================================================
BS_YM_RESET:
    LD      B, 0xF5
    LD      A, 0x01
.ymr_lp:
    LD      C, 0x00
    CALL    BS_YM_WRITE
    INC     A
    DJNZ    .ymr_lp
    LD      A, 0x01
    LD      C, 0x20                 ; Waveform Select Enable (Celesta uses WS=2!)
    CALL    BS_YM_WRITE
    RET

; Configure all 5 channels (Ch 0..4) with GM Celesta patch (RR = 2)
BS_YM_INIT_CELESTA:
    LD      HL, BS_CHORD_DATA
    LD      B, 5
.ymc_lp:
    PUSH    BC
    LD      D, (HL)                 ; Modulator operator offset
    INC     HL
    LD      E, (HL)                 ; Carrier operator offset
    INC     HL
    LD      B, (HL)                 ; Channel index (0..4)
    INC     HL
    INC     HL                      ; skip A0
    INC     HL                      ; skip B0

    ; Modulator (GM Celesta with sustained bell shimmer: SL=4, RR=2)
    LD      A, 0x20
    ADD     A, D
    LD      C, 0x26
    CALL    BS_YM_WRITE
    LD      A, 0x40
    ADD     A, D
    LD      C, 0x4E
    CALL    BS_YM_WRITE
    LD      A, 0x60
    ADD     A, D
    LD      C, 0xF4                 ; AR=15, DR=4 (longer bell shimmer)
    CALL    BS_YM_WRITE
    LD      A, 0x80
    ADD     A, D
    LD      C, 0x41                 ; SL=4, RR=1 (long silky fade-out!)
    CALL    BS_YM_WRITE
    LD      A, 0xE0
    ADD     A, D
    LD      C, 0x02                 ; Abs-Sine
    CALL    BS_YM_WRITE

    ; Carrier (Sustained Celesta chord buildup: DR=1, SL=2, RR=1!)
    LD      A, 0x20
    ADD     A, E
    LD      C, 0x31
    CALL    BS_YM_WRITE
    LD      A, 0x40
    ADD     A, E
    LD      C, 0x08                 ; Balanced 5-voice chord level
    CALL    BS_YM_WRITE
    LD      A, 0x60
    ADD     A, E
    LD      C, 0xF1                 ; AR=15 crisp attack, DR=1 gentle sustain
    CALL    BS_YM_WRITE
    LD      A, 0x80
    ADD     A, E
    LD      C, 0x21                 ; SL=2 (stays ON loudly!), RR=1 (smooth fade-out!)
    CALL    BS_YM_WRITE
    LD      A, 0xE0
    ADD     A, E
    LD      C, 0x00                 ; Sine
    CALL    BS_YM_WRITE

    ; Feedback=4, Algo=1 (Additive - crystalline Celesta)
    LD      A, 0xC0
    ADD     A, B
    LD      C, 0x09
    CALL    BS_YM_WRITE

    POP     BC
    DJNZ    .ymc_lp
    RET

; Trigger note A (0..4) from BS_CHORD_DATA on its dedicated channel
BS_YM_NOTE_ON:
    PUSH    BC
    PUSH    DE
    PUSH    HL
    ; HL = BS_CHORD_DATA + A * 5
    LD      E, A
    ADD     A, A                    ; *2
    ADD     A, A                    ; *4
    ADD     A, E                    ; *5
    LD      E, A
    LD      D, 0
    LD      HL, BS_CHORD_DATA
    ADD     HL, DE
    INC     HL                      ; skip mod
    INC     HL                      ; skip car
    LD      B, (HL)                 ; B = channel (0..4)
    INC     HL
    LD      C, (HL)                 ; C = F-num low
    INC     HL
    LD      A, 0xA0
    ADD     A, B
    CALL    BS_YM_WRITE
    LD      C, (HL)                 ; C = KEY-ON | Block | F-num high
    LD      A, 0xB0
    ADD     A, B
    CALL    BS_YM_WRITE
    POP     HL
    POP     DE
    POP     BC
    RET

BS_YM_GATE_OFF:
    LD      HL, BS_CHORD_DATA
    LD      B, 5
.ymgo_lp:
    PUSH    BC
    INC     HL
    INC     HL
    LD      A, (HL)
    INC     HL
    INC     HL
    LD      C, (HL)
    INC     HL
    RES     5, C
    ADD     A, 0xB0
    CALL    BS_YM_WRITE
    POP     BC
    DJNZ    .ymgo_lp
    RET

BS_YM_WRITE:
    PUSH    AF
    PUSH    BC
    OUT     (BS_YM_ADDR), A
    LD      B, 4
.ymw1:
    DJNZ    .ymw1
    LD      A, C
    OUT     (BS_YM_DATA), A
    LD      B, 26
.ymw2:
    DJNZ    .ymw2
    POP     BC
    POP     AF
    RET

; ==============================================================================
; Low-Level V9938 Helpers (10 MHz-Safe, Self-Contained in Bank 1)
; ==============================================================================
BS_IO_DELAY:
    NOP
    RET

BS_VDP_REG:
    PUSH    AF
    OUT     (BS_VDP_CTRL), A
    CALL    BS_IO_DELAY
    LD      A, C
    OR      0x80
    OUT     (BS_VDP_CTRL), A
    CALL    BS_IO_DELAY
    POP     AF
    RET

BS_SET_VRAM_HL:
    PUSH    AF
    PUSH    BC
    LD      A, H
    RLCA
    RLCA
    AND     0x03
    LD      C, 14
    CALL    BS_VDP_REG
    LD      A, L
    OUT     (BS_VDP_CTRL), A
    CALL    BS_IO_DELAY
    LD      A, H
    AND     0x3F
    OR      0x40
    OUT     (BS_VDP_CTRL), A
    CALL    BS_IO_DELAY
    POP     BC
    POP     AF
    RET

; Fill 256x256 Page 0 (32,768 bytes) with 0x11 (Index 1 = Royal Blue)
BS_CLEAR_PAGE0_BLUE:
    LD      HL, 0x0000
    CALL    BS_SET_VRAM_HL
    LD      BC, 0x8000
.cp0_lp:
    LD      A, 0x11
    OUT     (BS_VDP_DATA), A
    CALL    BS_IO_DELAY
    DEC     BC
    LD      A, B
    OR      C
    JR      NZ, .cp0_lp
    RET

BS_WAIT_VBLANK:
    PUSH    AF
    PUSH    BC
    LD      C, 15
    LD      A, 2
    CALL    BS_VDP_REG
.bsvb0:
    CALL    BS_IO_DELAY
    IN      A, (BS_VDP_CTRL)
    BIT     6, A
    JR      NZ, .bsvb0
.bsvb1:
    CALL    BS_IO_DELAY
    IN      A, (BS_VDP_CTRL)
    BIT     6, A
    JR      Z, .bsvb1
    LD      C, 15
    XOR     A
    CALL    BS_VDP_REG
    POP     BC
    POP     AF
    RET

; ==============================================================================
; Data Tables (RLE Artwork, Base Gradient Palette, Upward Scroll, Chord)
; ==============================================================================
    include "boot_logo_rle.inc"

; 13-step Brushed Steel / Chrome Silver-Gray gradient for Z80 (indices 2..14)
BS_BASE_GRAD13:
    DB 0x33, 0x03   ; idx 2  (3,3,3) Dark steel
    DB 0x34, 0x03   ; idx 3  (3,3,4) Cool steel
    DB 0x44, 0x04   ; idx 4  (4,4,4) Mid gray
    DB 0x44, 0x04   ; idx 5  (4,4,4) Mid gray
    DB 0x45, 0x04   ; idx 6  (4,4,5) Cool mid silver
    DB 0x55, 0x05   ; idx 7  (5,5,5) Silver
    DB 0x55, 0x05   ; idx 8  (5,5,5) Silver
    DB 0x56, 0x05   ; idx 9  (5,5,6) Cool bright silver
    DB 0x66, 0x06   ; idx 10 (6,6,6) Light silver
    DB 0x66, 0x06   ; idx 11 (6,6,6) Light silver
    DB 0x67, 0x06   ; idx 12 (6,6,7) Chrome highlight
    DB 0x67, 0x06   ; idx 13 (6,6,7) Chrome highlight
    DB 0x77, 0x07   ; idx 14 (7,7,7) Pure white edge

; Smooth ease-out UPWARD vertical scroll (R#23 INCREASING: 148 -> 255 -> 0, ~1.2 s)
BS_SCROLL_UP_TAB:
    DB 152,156,160,164,168,172,176,180,184,188,192,196,200,204,207,210
    DB 213,216,219,222,225,228,230,232,234,236,238,240,242,244,245,246
    DB 247,248,249,250,251,252,252,253,253,254,254,255,255,  0, 0x7F

; 5-Note Celesta Arpeggio (Octave 4 -> 5): Do4, Mi4, Sol4, Do5, Re5 (C add9!)
BS_CHORD_DATA:
    DB 0x00, 0x03, 0, 0x6B, 0x31    ; Ch0: Do 4  (C4, Block 4, F=0x16B)
    DB 0x01, 0x04, 1, 0xCD, 0x31    ; Ch1: Mi 4  (E4, Block 4, F=0x1CD)
    DB 0x02, 0x05, 2, 0x05, 0x32    ; Ch2: Sol 4 (G4, Block 4, F=0x205)
    DB 0x08, 0x0B, 3, 0x6B, 0x35    ; Ch3: Do 5  (C5, Block 5, F=0x16B)
    DB 0x09, 0x0C, 4, 0x99, 0x35    ; Ch4: Re 5  (D5, Block 5, F=0x199)

    ENDIF
