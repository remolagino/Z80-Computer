; ==============================================================================
; cracktro.asm - Classic MSX2/Amiga Demoscene "Cracktro" (50 FPS + IM 2 Music!)
; Target: Z80 @ 10 MHz, Yamaha V9938 (SCREEN 5), Yamaha YM3812 OPL2, Z80 CTC
;
; What's running simultaneously:
;   - BACKGROUND (Z80 CTC Ch 0 in IM 2 @ 200 Hz -> 50 Hz):
;       Upbeat 4-channel YM3812 OPL2 Demoscene Chiptune (Dm-Bb-C-A7 progression:
;       FM Synth Lead, Fast 16th Arpeggio, Driving Octave Bass, FM Drums).
;   - FOREGROUND (V9938 SCREEN 5 @ 50 FPS, zero-flicker single-page HMMM!):
;       * Animated 512-color neon palette-cycling "Z80 HOMEBREW" chrome logo
;       * 3-layer 16-sprite parallax starfield (V9938 Mode 2 hardware sprites)
;       * Silky 50 FPS 16x16 chrome-shaded SINE-WAVE scrolling marquee using
;         off-screen Page 1 strip + 16 hardware HMMM blits with auto-erase!
;       * Live 4-channel YM3812 VU equalizer meters at the bottom
;
; Controls (Keyboard or Serial):
;   1 / 2 / 3 / 4 : Mute / Unmute YM3812 Channels 1..4
;   + / - (UP/DN) : Increase / Decrease music tempo (BPM)
;   SPACE         : Toggle Sine Wave (Wave ON / Flat scroll)
;   Q / ESC       : Silence YM3812, disable CTC IRQ, restore IM 1 & Monitor v2
;
; Links against Monitor v2 ROM Jump Table (0x3E00) via jumpTable.inc
; Assembler: sjasmplus
; ==============================================================================

    ORG     0x4000
    JP      CRACKTRO_MAIN

    INCLUDE "../monitorv2/memoryMapv2.inc"
    INCLUDE "../jumpTable.inc"

; ------------------------------------------------------------------------------
; Hardware I/O Ports & Constants
; ------------------------------------------------------------------------------
CTC_CH0_PORT        EQU 0x20        ; Z80 CTC Channel 0 (10 MHz CLK)
VDP_DATA            EQU 0x40        ; V9938 VRAM Data
VDP_CTRL            EQU 0x41        ; V9938 Register/Address/Status
VDP_PAL             EQU 0x42        ; V9938 Palette Data
VDP_IREG            EQU 0x43        ; V9938 Indirect Register
YM_ADDR             EQU 0x50        ; Yamaha YM3812 OPL2 Address
YM_DATA             EQU 0x51        ; Yamaha YM3812 OPL2 Data

MMU_ROM_SELECT      EQU 0x00
MMU_RAM_SELECT      EQU 0x80

STREAM_OUT_VDP      EQU 0x02
STREAM_IN_SERIAL    EQU 0x10
STREAM_IN_KEYBOARD  EQU 0x20

UP_KEY_CODE         EQU 0x11
DOWN_KEY_CODE       EQU 0x13
ESC_KEY_CODE        EQU 0x1B

NUM_STARS           EQU 16
SCROLL_BASE_Y       EQU 86          ; Sine-wave vertical range: 86..117 (+32 = 149)

; Monitor v2 ROM Jump Table Calls
GetC                EQU JT_GetC
VDP_Clear_Screen    EQU JT_VDP_Clear_Screen
MMU_SetPage2        EQU JT_MMU_SetPage2

; ------------------------------------------------------------------------------
; Main Entry Point
; ------------------------------------------------------------------------------
CRACKTRO_MAIN:
    DI

    ; Save STDIO and enable keyboard + serial input
    LD      A, (STDIO_STREAM_SELECT)
    LD      (SAVED_STDIO), A
    LD      A, STREAM_OUT_VDP | STREAM_IN_KEYBOARD | STREAM_IN_SERIAL
    LD      (STDIO_STREAM_SELECT), A
    XOR     A
    LD      (STDIO_DEAD_KEY), A

    ; Initialize music & demo variables
    XOR     A
    LD      (TICK_DIV), A
    LD      (STEP_TIMER), A
    LD      (SONG_STEP), A
    LD      (CH_MUTE_MASK), A
    LD      (CH_VU + 0), A
    LD      (CH_VU + 1), A
    LD      (CH_VU + 2), A
    LD      (CH_VU + 3), A
    LD      (WAVE_PHASE), A
    LD      (PAL_PHASE), A
    LD      (SCROLL_COL), A
    LD      A, 1
    LD      (WAVE_ON), A
    LD      A, 6
    LD      (STEP_SPEED), A         ; 6 ticks/16th @ 50Hz (~125 BPM upbeat!)

    LD      HL, SCROLL_MSG
    LD      (SCROLL_PTR), HL

    ; 1. Initialize YM3812 OPL2 & load 4 upbeat cracktro FM instruments
    CALL    YM_INIT_PATCHES

    ; 2. Initialize V9938 SCREEN 5 with Mode 2 16x16 Hardware Sprites
    CALL    INIT_SCREEN5_SPRITES

    ; 3. Clear Page 0 & Page 1 (off-screen scroll strip @ Y=256..287)
    CALL    DRAW_STATIC_SCENE

    ; 4. Initialize 16-star 3-layer parallax starfield & upload sprite tables
    CALL    INIT_STARS
    CALL    UPLOAD_STAR_SPRITES
    CALL    UPDATE_STAR_ATTRS

    ; 5. Configure Z80 IM 2 Vector Table & CTC Ch 0 @ 200.32 Hz (-> 50.08 Hz)
    LD      A, HIGH(IM2_VEC_TABLE)
    LD      I, A
    IM      2
    LD      A, 0x00
    OUT     (CTC_CH0_PORT), A
    LD      A, 0xA7                 ; EI=1, Timer, Prescale 256, TC follows, Reset
    OUT     (CTC_CH0_PORT), A
    LD      A, 195                  ; 10,000,000 / 256 / 195 = 200.32 Hz
    OUT     (CTC_CH0_PORT), A

    ; 6. Go! Music starts playing immediately in IM 2!
    EI

; ------------------------------------------------------------------------------
; Main 50 FPS Demoscene Loop!
; ------------------------------------------------------------------------------
MAIN_LOOP:
    CALL    VDP_WAIT_VBLANK

    ; 1. Cycle metallic chrome logo palette (colors 10..15) smoothly
    CALL    CYCLE_LOGO_PALETTE

    ; 2. Update 16-sprite 3-layer parallax starfield
    CALL    STEP_STARS
    CALL    UPDATE_STAR_ATTRS

    ; 3. Advance off-screen scroll strip (Page 1) & blit 16 sine-wave columns!
    CALL    STEP_SINE_SCROLLER

    ; 4. Update 4 live beat-synced YM3812 VU equalizer bars
    CALL    DRAW_VU_METERS

    ; 5. Non-blocking keyboard / serial controls
    CALL    GetC
    OR      A
    JR      Z, MAIN_LOOP

    CP      ESC_KEY_CODE
    JP      Z, EXIT_DEMO
    CP      'q'
    JP      Z, EXIT_DEMO
    CP      'Q'
    JP      Z, EXIT_DEMO

    CP      '1'
    JR      Z, .m1
    CP      '2'
    JR      Z, .m2
    CP      '3'
    JR      Z, .m3
    CP      '4'
    JR      Z, .m4

    CP      ' '
    JR      Z, .tog_wave

    CP      '+'
    JR      Z, .bpm_up
    CP      '='
    JR      Z, .bpm_up
    CP      UP_KEY_CODE
    JR      Z, .bpm_up

    CP      '-'
    JR      Z, .bpm_dn
    CP      DOWN_KEY_CODE
    JR      Z, .bpm_dn

    JR      MAIN_LOOP

.m1:
    LD      A, 0x01
    JR      .tog_m
.m2:
    LD      A, 0x02
    JR      .tog_m
.m3:
    LD      A, 0x04
    JR      .tog_m
.m4:
    LD      A, 0x08
.tog_m:
    LD      B, A
    LD      A, (CH_MUTE_MASK)
    XOR     B
    LD      (CH_MUTE_MASK), A
    JR      MAIN_LOOP

.tog_wave:
    LD      A, (WAVE_ON)
    XOR     1
    LD      (WAVE_ON), A
    ; Clear sine-wave zone cleanly when toggling wave mode
    LD      HL, 0
    LD      DE, 82
    LD      BC, 256
    LD      IX, 74
    LD      A, 0x00
    CALL    VDP_HMMV
    JP      MAIN_LOOP

.bpm_up:
    LD      A, (STEP_SPEED)
    CP      3
    JP      Z, MAIN_LOOP
    DEC     A
    LD      (STEP_SPEED), A
    JP      MAIN_LOOP

.bpm_dn:
    LD      A, (STEP_SPEED)
    CP      12
    JP      Z, MAIN_LOOP
    INC     A
    LD      (STEP_SPEED), A
    JP      MAIN_LOOP

; ------------------------------------------------------------------------------
; Clean Exit back to Monitor v2
; ------------------------------------------------------------------------------
EXIT_DEMO:
    DI

    LD      A, 0x03                 ; Stop CTC Ch 0 interrupts
    OUT     (CTC_CH0_PORT), A

    CALL    YM_SILENCE_ALL
    IM      1

    CALL    VDP_WAIT_CE
    LD      C, 23
    XOR     A
    CALL    VDP_Write_Reg
    LD      C, 14
    XOR     A
    CALL    VDP_Write_Reg
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg

    LD      A, 1
    LD      B, MMU_ROM_SELECT
    CALL    MMU_SetPage2
    CALL    0x8000                  ; Monitor v2 VDP_T2_Init in ROM Bank 1
    LD      A, 2
    LD      B, MMU_RAM_SELECT
    CALL    MMU_SetPage2

    CALL    VDP_Clear_Screen
    LD      HL, 0x0000
    LD      (CURSOR_IDX), HL
    LD      A, (SAVED_STDIO)
    LD      (STDIO_STREAM_SELECT), A
    RET

; ==============================================================================
; IM 2 BACKGROUND ISR: Z80 CTC Ch 0 @ 200.32 Hz -> 50.08 Hz YM3812 Cracktro Tune
; Preserves AF, BC, DE, HL. Never touches IX, IY, or VDP ports!
; ==============================================================================
ISR_CTC_MUSIC:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL

    LD      A, (TICK_DIV)
    INC     A
    AND     0x03
    LD      (TICK_DIV), A
    JP      NZ, .isr_exit

    ; Decay VU bars smoothly at 50 Hz
    LD      HL, CH_VU
    LD      B, 4
.vdec:
    LD      A, (HL)
    OR      A
    JR      Z, .vnxt
    DEC     A
    LD      (HL), A
.vnxt:
    INC     HL
    DJNZ    .vdec

    LD      A, (STEP_TIMER)
    OR      A
    JR      Z, .next_step
    DEC     A
    LD      (STEP_TIMER), A
    JP      .isr_exit

.next_step:
    LD      A, (STEP_SPEED)
    DEC     A
    LD      (STEP_TIMER), A

    LD      A, (SONG_STEP)
    LD      E, A
    LD      D, 0
    LD      HL, PAT_LEAD
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 0
    CALL    ISR_PLAY_MELODY_CH

    LD      A, (SONG_STEP)
    LD      E, A
    LD      D, 0
    LD      HL, PAT_ARP
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 1
    CALL    ISR_PLAY_MELODY_CH

    LD      A, (SONG_STEP)
    LD      E, A
    LD      D, 0
    LD      HL, PAT_BASS
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 2
    CALL    ISR_PLAY_MELODY_CH

    LD      A, (SONG_STEP)
    LD      E, A
    LD      D, 0
    LD      HL, PAT_DRUM
    ADD     HL, DE
    LD      A, (HL)
    CALL    ISR_PLAY_DRUM_CH

    LD      A, (SONG_STEP)
    INC     A
    AND     0x3F
    LD      (SONG_STEP), A

.isr_exit:
    POP     HL
    POP     DE
    POP     BC
    POP     AF
    EI
    RETI

ISR_DUMMY_RETI:
    EI
    RETI

ISR_PLAY_MELODY_CH:
    OR      A
    RET     Z
    PUSH    AF
    LD      A, 1
    LD      B, C
    INC     B
.ms:
    DEC     B
    JR      Z, .mc
    RLCA
    JR      .ms
.mc:
    LD      B, A
    LD      A, (CH_MUTE_MASK)
    AND     B
    JR      Z, .nm
    POP     AF
    LD      A, 0xB0
    ADD     A, C
    LD      D, A
    XOR     A
    CALL    YM_WRITE_ISR
    RET
.nm:
    POP     AF
    CP      0xFF
    JR      NZ, .trig
    LD      A, 0xB0
    ADD     A, C
    LD      D, A
    XOR     A
    CALL    YM_WRITE_ISR
    RET
.trig:
    PUSH    AF
    LD      A, 0xB0
    ADD     A, C
    LD      D, A
    XOR     A
    CALL    YM_WRITE_ISR
    POP     AF

    LD      B, A
    AND     0x0F
    ADD     A, A
    LD      E, A
    LD      D, 0
    LD      HL, OPL2_FNUMS
    ADD     HL, DE
    LD      E, (HL)
    INC     HL
    LD      H, (HL)

    LD      A, 0xA0
    ADD     A, C
    LD      D, A
    LD      A, E
    CALL    YM_WRITE_ISR

    LD      A, B
    AND     0x70
    RRCA
    RRCA
    OR      0x20
    OR      H
    LD      E, A
    LD      A, 0xB0
    ADD     A, C
    LD      D, A
    LD      A, E
    CALL    YM_WRITE_ISR

    LD      HL, CH_VU
    LD      E, C
    LD      D, 0
    ADD     HL, DE
    LD      (HL), 28
    RET

ISR_PLAY_DRUM_CH:
    OR      A
    RET     Z
    LD      B, A
    LD      A, (CH_MUTE_MASK)
    AND     0x08
    RET     NZ
    LD      D, 0xB3
    XOR     A
    CALL    YM_WRITE_ISR
    LD      A, B
    CP      1
    JR      Z, .dk
    CP      2
    JR      Z, .ds
    ; 3 = Hi-Hat
    LD      D, 0x48
    LD      A, 0x00
    CALL    YM_WRITE_ISR
    LD      D, 0x8B
    LD      A, 0xFC
    CALL    YM_WRITE_ISR
    LD      D, 0xA3
    LD      A, 0x87
    CALL    YM_WRITE_ISR
    LD      D, 0xB3
    LD      A, 0x3A
    CALL    YM_WRITE_ISR
    LD      A, 15
    LD      (CH_VU + 3), A
    RET
.dk:
    ; 1 = Kick
    LD      D, 0x48
    LD      A, 0x10
    CALL    YM_WRITE_ISR
    LD      D, 0x8B
    LD      A, 0xF8
    CALL    YM_WRITE_ISR
    LD      D, 0xA3
    LD      A, 0x57
    CALL    YM_WRITE_ISR
    LD      D, 0xB3
    LD      A, 0x25
    CALL    YM_WRITE_ISR
    LD      A, 30
    LD      (CH_VU + 3), A
    RET
.ds:
    ; 2 = Snare
    LD      D, 0x48
    LD      A, 0x00
    CALL    YM_WRITE_ISR
    LD      D, 0x8B
    LD      A, 0xF7
    CALL    YM_WRITE_ISR
    LD      D, 0xA3
    LD      A, 0x20
    CALL    YM_WRITE_ISR
    LD      D, 0xB3
    LD      A, 0x32
    CALL    YM_WRITE_ISR
    LD      A, 26
    LD      (CH_VU + 3), A
    RET

YM_WRITE_ISR:
    PUSH    BC
    PUSH    AF
    LD      A, D
    OUT     (YM_ADDR), A
    LD      B, 3
.ya:
    DJNZ    .ya
    POP     AF
    OUT     (YM_DATA), A
    LD      B, 20
.yd:
    DJNZ    .yd
    POP     BC
    RET

YM_SILENCE_ALL:
    LD      B, 9
    LD      D, 0xB0
.ys:
    XOR     A
    CALL    YM_WRITE_ISR
    INC     D
    DJNZ    .ys
    RET

YM_INIT_PATCHES:
    LD      D, 0x01
.yc:
    XOR     A
    CALL    YM_WRITE_ISR
    INC     D
    LD      A, D
    CP      0xF6
    JR      NZ, .yc
    LD      D, 0x01
    LD      A, 0x20
    CALL    YM_WRITE_ISR
    LD      HL, YM_PATCH_DATA
.yp:
    LD      D, (HL)
    LD      A, D
    OR      A
    RET     Z
    INC     HL
    LD      A, (HL)
    INC     HL
    CALL    YM_WRITE_ISR
    JR      .yp

; ==============================================================================
; 50 FPS Hardware HMMM Sine-Wave Scroller!
; Uses Page 1 (Y = 256..287) as an off-screen 256x32 padded scroll strip:
;   Y = 256..263 : 8 rows of Black (auto-erases upward trail!)
;   Y = 264..277 : 14 rows of 2x-scaled chrome-shaded scrolling letters!
;   Y = 278..287 : 10 rows of Black (auto-erases downward trail!)
; Every frame:
;   1. HMMM shifts Page 1 strip left by 2 pixels (one hardware command!)
;   2. Plots 1 new 2-pixel column at X = 254 on Page 1 (14 VRAM bytes!)
;   3. Blits 16 vertical slices (16x32) to Page 0 at Y = 86 + SINE[phase+col*4]!
; ==============================================================================
STEP_SINE_SCROLLER:
    ; 1. Shift the 256x14 text band on Page 1 left by 2 pixels using HMMM
    ;    SX=2, SY=264, DX=0, DY=264, NX=254, NY=14
    LD      HL, 2
    LD      (BLIT_SX), HL
    LD      HL, 264
    LD      (BLIT_SY), HL
    LD      HL, 0
    LD      (BLIT_DX), HL
    LD      HL, 264
    LD      (BLIT_DY), HL
    LD      HL, 254
    LD      (BLIT_NX), HL
    LD      HL, 14
    LD      (BLIT_NY), HL
    CALL    VDP_HMMM

    ; 2. Draw next 2-pixel slice (bit SCROLL_COL of current char) at X=254, Y=264..277
    CALL    PLOT_SCROLL_SLICE

    ; Advance slice counter (0..5: 5 glyph bits + 1 inter-char space)
    LD      A, (SCROLL_COL)
    INC     A
    CP      6
    JR      C, .sc_ok
    XOR     A
    LD      HL, (SCROLL_PTR)
    INC     HL
    LD      A, (HL)
    OR      A
    JR      NZ, .ptr_ok
    LD      HL, SCROLL_MSG          ; Loop message!
.ptr_ok:
    LD      (SCROLL_PTR), HL
    XOR     A
.sc_ok:
    LD      (SCROLL_COL), A

    ; 3. Blit 32 vertical 8x32 columns from Page 1 (SY=256) to Page 0 with SINE Y!
    ;    (8px slices -> max 1-2px step between neighbors for silky smooth curves!)
    LD      HL, 0                   ; Column X = 0, 8, 16, ..., 248
    LD      A, (WAVE_PHASE)
    LD      C, A
    LD      B, 32
.slice_lp:
    PUSH    BC
    PUSH    HL

    ; Compute DY = SCROLL_BASE_Y + (WAVE_ON ? SINE64[C & 0x3F] : 16)
    LD      A, (WAVE_ON)
    OR      A
    JR      Z, .flat_y
    LD      A, C
    AND     0x3F
    LD      E, A
    LD      D, 0
    LD      HL, SINE64
    ADD     HL, DE
    LD      A, (HL)
    JR      .have_y
.flat_y:
    LD      A, 16
.have_y:
    ADD     A, SCROLL_BASE_Y
    LD      E, A
    LD      D, 0
    LD      (BLIT_DY), DE

    POP     HL                      ; HL = X (0..248)
    PUSH    HL
    LD      (BLIT_SX), HL
    LD      (BLIT_DX), HL
    LD      HL, 256
    LD      (BLIT_SY), HL
    LD      HL, 8
    LD      (BLIT_NX), HL
    LD      HL, 32
    LD      (BLIT_NY), HL
    CALL    VDP_HMMM

    POP     HL
    LD      DE, 8
    ADD     HL, DE                  ; X += 8
    POP     BC
    LD      A, C
    ADD     A, 2                    ; Gentle smooth wave curve across 32 slices
    LD      C, A
    DJNZ    .slice_lp

    ; Advance global sine-wave phase
    LD      A, (WAVE_PHASE)
    INC     A
    AND     0x3F
    LD      (WAVE_PHASE), A
    RET

; Plot 1 vertical 2-pixel-wide slice (1 byte/row x 14 rows) at Page 1, X=254, Y=264..277
PLOT_SCROLL_SLICE:
    ; Look up current character glyph (7 bytes) or blank if SCROLL_COL == 5
    LD      A, (SCROLL_COL)
    CP      5
    JR      Z, .plot_blank_col

    ; Compute bit mask: 0x80 >> SCROLL_COL
    LD      B, A
    LD      A, 0x80
    INC     B
.sh_m:
    DEC     B
    JR      Z, .got_mask
    RRCA
    JR      .sh_m
.got_mask:
    LD      (SLICE_MASK), A

    ; Find glyph in FONT_5X7_TABLE
    LD      HL, (SCROLL_PTR)
    LD      A, (HL)
    LD      HL, FONT_5X7_TABLE
.fg:
    LD      B, (HL)
    LD      C, A
    LD      A, B
    OR      A
    JR      Z, .plot_blank_col      ; Space or unknown -> blank slice
    LD      A, C
    CP      B
    JR      Z, .fg_found
    LD      DE, 8
    ADD     HL, DE
    JR      .fg

.fg_found:
    INC     HL                      ; HL -> 7 glyph rows
    LD      DE, SCROLL_ROW_COLORS   ; 7 chrome-gradient colors (1 per 2x row pair)
    LD      C, 8                    ; Page 1 row Y = 264 -> offset 8 from 256
    LD      B, 7
.ps_row:
    LD      A, (SLICE_MASK)
    AND     (HL)
    JR      Z, .ps_zero
    LD      A, (DE)                 ; Packed 4bpp chrome color (2 identical pixels!)
    JR      .ps_wr
.ps_zero:
    XOR     A                       ; Black background
.ps_wr:
    PUSH    AF
    ; Write 2 identical vertical rows (2x vertical scale -> 14px tall letters!)
    CALL    WRITE_P1_RIGHT_BYTE     ; Row C (Y = 256 + C)
    INC     C
    POP     AF
    CALL    WRITE_P1_RIGHT_BYTE     ; Row C+1
    INC     C
    INC     HL
    INC     DE
    DJNZ    .ps_row
    RET

.plot_blank_col:
    LD      C, 8
    LD      B, 14
.pb_lp:
    XOR     A
    CALL    WRITE_P1_RIGHT_BYTE
    INC     C
    DJNZ    .pb_lp
    RET

; Write byte A to Page 1 (VRAM 0x08000), row C (0..31), X=254 (byte offset 127!)
; Address = 0x08000 + (C * 128) + 127 -> A16..A14 = 2, A13..A0 = (C * 128) + 127
; Preserves BC, DE, HL!
WRITE_P1_RIGHT_BYTE:
    PUSH    BC
    PUSH    HL
    PUSH    DE
    PUSH    AF
    LD      H, C
    SRL     H                       ; H = C >> 1
    LD      L, 0
    RR      L                       ; L = (C & 1) << 7
    LD      A, L
    OR      127                     ; X = 254 -> byte 127!
    LD      L, A
    LD      A, 2                    ; Page 1 base (0x08000 -> A16..A14 = 2)
    CALL    VDP_SET_VRAM_WR
    POP     AF
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    POP     DE
    POP     HL
    POP     BC
    RET

; ==============================================================================
; Animated 512-Color Neon Palette Cycling for Top Chrome Logo (Colors 10..15)
; ==============================================================================
CYCLE_LOGO_PALETTE:
    LD      A, (PAL_PHASE)
    INC     A
    AND     0x3F
    LD      (PAL_PHASE), A
    ; Update every 2 frames (~25 Hz smooth metallic shimmer)
    BIT     0, A
    RET     NZ
    RRCA
    AND     0x0F                    ; 0..15 index into LOGO_CYCLE_TABLE

    LD      C, 16
    LD      B, A
    LD      A, 10                   ; Start at Palette slot 10
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY

    LD      A, B                    ; Base index 0..15
    LD      B, 6                    ; Update slots 10..15
.clp_lp:
    PUSH    BC
    PUSH    AF
    AND     0x0F
    ADD     A, A                    ; *2 bytes (RB, G)
    LD      E, A
    LD      D, 0
    LD      HL, LOGO_CYCLE_TABLE
    ADD     HL, DE
    LD      A, (HL)
    OUT     (VDP_PAL), A
    CALL    VDP_IO_DELAY
    INC     HL
    LD      A, (HL)
    OUT     (VDP_PAL), A
    CALL    VDP_IO_DELAY
    POP     AF
    INC     A
    POP     BC
    DJNZ    .clp_lp
    RET

; ==============================================================================
; 16-Sprite 3-Layer Parallax Starfield (V9938 Mode 2 Hardware Sprites)
; ==============================================================================
INIT_STARS:
    LD      HL, STAR_INIT_DATA
    LD      DE, STAR_TABLE
    LD      BC, NUM_STARS * 4
    LDIR
    RET

STEP_STARS:
    LD      HL, STAR_TABLE
    LD      B, NUM_STARS
.ss_lp:
    LD      A, (HL)                 ; X
    INC     HL
    INC     HL                      ; Skip Y
    LD      C, (HL)                 ; Speed (1, 2, or 4)
    SUB     C                       ; Scroll left (wraps 0..255 seamlessly!)
    DEC     HL
    DEC     HL
    LD      (HL), A
    LD      DE, 4
    ADD     HL, DE
    DJNZ    .ss_lp
    RET

UPLOAD_STAR_SPRITES:
    ; 3 Star Patterns in Sprite Pattern Table @ VRAM 0x07800:
    ;   Pat 0 (0x7800): 1x1 / 2x2 distant pinpoint star
    ;   Pat 1 (0x7820): 3x3 mid-layer cross star
    ;   Pat 2 (0x7840): 5x5 bright foreground sparkle star
    LD      A, 1
    LD      HL, 0x3800
    CALL    VDP_SET_VRAM_WR
    LD      HL, STAR_PATTERNS
    LD      B, 96                   ; 3 patterns * 32 bytes
.usp_lp:
    LD      A, (HL)
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    INC     HL
    DJNZ    .usp_lp

    ; Sprite Color Table @ VRAM 0x07400 (16 sprites * 16 rows)
    LD      A, 1
    LD      HL, 0x3400
    CALL    VDP_SET_VRAM_WR
    LD      HL, STAR_TABLE
    LD      B, NUM_STARS
.usc_s:
    PUSH    BC
    INC     HL
    INC     HL
    INC     HL
    LD      A, (HL)                 ; Color index (2=dim, 3=cyan, 9/15=bright)
    INC     HL
    LD      B, 16
.usc_r:
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    DJNZ    .usc_r
    POP     BC
    DJNZ    .usc_s
    RET

UPDATE_STAR_ATTRS:
    LD      A, 1
    LD      HL, 0x3600              ; Sprite Attr Table @ 0x07600
    CALL    VDP_SET_VRAM_WR
    LD      HL, STAR_TABLE
    LD      B, NUM_STARS
.ust_lp:
    LD      C, (HL)                 ; X
    INC     HL
    LD      A, (HL)                 ; Y
    DEC     A
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    LD      A, C                    ; X
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    INC     HL
    LD      A, (HL)                 ; Speed: 1->pat 0, 2->pat 4, 4->pat 8
    CP      1
    JR      Z, .sp0
    CP      2
    JR      Z, .sp1
    LD      A, 8                    ; 16x16 Pattern #2 (index 8)
    JR      .sp_wr
.sp0:
    XOR     A                       ; Pattern #0
    JR      .sp_wr
.sp1:
    LD      A, 4                    ; Pattern #1
.sp_wr:
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    XOR     A
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    INC     HL                      ; Skip color
    INC     HL                      ; Next star
    DJNZ    .ust_lp
    LD      A, 0xD8                 ; End of sprite list
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    RET

; ==============================================================================
; Bottom 4-Channel Live VU Equalizer Panel (Y = 166..211)
; ==============================================================================
DRAW_VU_METERS:
    LD      IX, CH_VU
    LD      DE, 171                 ; Starting Y
    LD      C, 1
    LD      B, 4
.dvu:
    PUSH    BC
    PUSH    DE
    PUSH    IX

    LD      A, (CH_MUTE_MASK)
    AND     C
    JR      NZ, .dmute

    LD      A, (IX + 0)
    CP      32
    JR      C, .dok
    LD      A, 31
.dok:
    LD      L, A
    ADD     A, A
    ADD     A, A
    ADD     A, L                    ; *5 (0..155)
    AND     0xFE
    LD      (VU_W), A
    JR      .ddraw
.dmute:
    XOR     A
    LD      (VU_W), A

.ddraw:
    LD      A, B
    LD      HL, VU_COLORS - 1
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    LD      A, (HL)
    LD      (VU_CLR), A

    POP     IX
    POP     DE
    PUSH    DE
    PUSH    IX

    LD      A, (VU_W)
    OR      A
    JR      Z, .dclr
    LD      C, A
    LD      B, 0
    LD      HL, 72
    PUSH    DE
    LD      IX, 6
    LD      A, (VU_CLR)
    CALL    VDP_HMMV
    POP     DE

.dclr:
    LD      A, (VU_W)
    LD      L, A
    LD      H, 0
    LD      BC, 72
    ADD     HL, BC
    LD      A, (VU_W)
    LD      C, A
    LD      A, 168
    SUB     C
    JR      Z, .dnxt
    LD      C, A
    LD      B, 0
    LD      IX, 6
    LD      A, 0x11
    CALL    VDP_HMMV

.dnxt:
    POP     IX
    INC     IX
    POP     DE
    LD      HL, 10
    ADD     HL, DE
    EX      DE, HL
    POP     BC
    SLA     C
    DJNZ    .dvu
    RET

; ==============================================================================
; V9938 SCREEN 5 Setup & Static Logo / UI Drawing
; ==============================================================================
INIT_SCREEN5_SPRITES:
    CALL    VDP_WAIT_CE
    LD      C, 0
    LD      A, 0x06
    CALL    VDP_Write_Reg
    LD      C, 1
    LD      A, 0x42                 ; Display ON, 16x16 sprites
    CALL    VDP_Write_Reg
    LD      C, 2
    LD      A, 0x1F                 ; Page 0
    CALL    VDP_Write_Reg
    LD      C, 5
    LD      A, 0xEF                 ; Sprite Attr @ 0x07600
    CALL    VDP_Write_Reg
    LD      C, 11
    XOR     A
    CALL    VDP_Write_Reg
    LD      C, 6
    LD      A, 0x0F                 ; Sprite Pat @ 0x07800
    CALL    VDP_Write_Reg
    LD      C, 7
    LD      A, 0x00
    CALL    VDP_Write_Reg
    LD      C, 8
    LD      A, 0x28                 ; TP=1, Sprites ON, 64Kx4
    CALL    VDP_Write_Reg
    LD      C, 9
    LD      A, 0x82                 ; 212 lines, PAL 50 Hz
    CALL    VDP_Write_Reg
    LD      C, 23
    XOR     A
    CALL    VDP_Write_Reg

    LD      C, 16
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    LD      HL, CRACK_PAL16
    LD      B, 32
.cp_lp:
    LD      A, (HL)
    OUT     (VDP_PAL), A
    CALL    VDP_IO_DELAY
    INC     HL
    DJNZ    .cp_lp
    RET

DRAW_STATIC_SCENE:
    ; Clear Page 0 (256x212) to Deep Space Black
    LD      HL, 0
    LD      DE, 0
    LD      BC, 256
    LD      IX, 212
    LD      A, 0x00
    CALL    VDP_HMMV

    ; Clear Page 1 scroll strip (256x32 @ DY=256) to Deep Space Black!
    LD      HL, 0
    LD      DE, 256
    LD      BC, 256
    LD      IX, 32
    LD      A, 0x00
    CALL    VDP_HMMV

    ; --- Top Chrome Logo Banner (Y = 0..43) ---
    ; Subtle dark-blue header backdrop
    LD      HL, 0
    LD      DE, 0
    LD      BC, 256
    LD      IX, 42
    LD      A, 0x11
    CALL    VDP_HMMV

    ; Sleek double-line horizon divider (Gold + Cyan)
    LD      HL, 0
    LD      DE, 42
    LD      BC, 256
    LD      IX, 1
    LD      A, 0x55                 ; Gold
    CALL    VDP_HMMV
    LD      HL, 0
    LD      DE, 44
    LD      BC, 256
    LD      IX, 1
    LD      A, 0x33                 ; Cyan
    CALL    VDP_HMMV

    ; Draw Bold 2x-Scaled Neon Palette-Cycling Logo: "Z80 HOMEBREW"
    ; (12 chars * 16px = 192px -> centered at X = 32, Y = 8..21!)
    LD      HL, STR_LOGO
    LD      B, 32
    LD      C, 8
    CALL    DRAW_BIG_LOGO_S5

    ; Subtitle under logo
    LD      HL, STR_SUB             ; "V9938 + YM3812 CRACKTRO"
    LD      B, 36
    LD      C, 30
    LD      A, 3                    ; Bright Cyan
    CALL    DRAW_TEXT_S5

    ; --- Bottom VU Meter Panel (Y = 164..211) ---
    LD      HL, 0
    LD      DE, 164
    LD      BC, 256
    LD      IX, 1
    LD      A, 0x33
    CALL    VDP_HMMV
    LD      HL, 0
    LD      DE, 166
    LD      BC, 256
    LD      IX, 1
    LD      A, 0x55
    CALL    VDP_HMMV

    LD      HL, 0
    LD      DE, 167
    LD      BC, 256
    LD      IX, 45
    LD      A, 0x22                 ; Dark Slate VU Panel
    CALL    VDP_HMMV

    LD      HL, STR_CH1
    LD      B, 10
    LD      C, 171
    LD      A, 5
    CALL    DRAW_TEXT_S5
    LD      HL, STR_CH2
    LD      B, 10
    LD      C, 181
    LD      A, 3
    CALL    DRAW_TEXT_S5
    LD      HL, STR_CH3
    LD      B, 10
    LD      C, 191
    LD      A, 6
    CALL    DRAW_TEXT_S5
    LD      HL, STR_CH4
    LD      B, 10
    LD      C, 201
    LD      A, 9
    CALL    DRAW_TEXT_S5
    RET

; Draw 2x-scaled (12x14 -> 16px pitch) Logo using animated palette slots 10..15!
DRAW_BIG_LOGO_S5:
    LD      A, B
    LD      (TXT_X), A
    LD      A, C
    LD      (TXT_Y), A
.dbl_lp:
    LD      A, (HL)
    OR      A
    RET     Z
    PUSH    HL
    CALL    DRAW_BIG_CHAR_S5
    LD      A, (TXT_X)
    ADD     A, 16
    LD      (TXT_X), A
    POP     HL
    INC     HL
    JR      .dbl_lp

DRAW_BIG_CHAR_S5:
    LD      HL, FONT_5X7_TABLE
.bfg:
    LD      B, (HL)
    LD      C, A
    LD      A, B
    OR      A
    RET     Z
    LD      A, C
    CP      B
    JR      Z, .bfg_ok
    LD      DE, 8
    ADD     HL, DE
    JR      .bfg
.bfg_ok:
    INC     HL
    LD      A, (TXT_Y)
    LD      (CUR_ROW_Y), A
    LD      DE, LOGO_ROW_COLORS     ; 7 animated palette slots (10..15)
    LD      B, 7
.brl:
    PUSH    BC
    PUSH    HL
    PUSH    DE
    LD      A, (DE)
    LD      (TXT_COLOR), A          ; Packed 4bpp animated color!
    LD      A, (HL)
    LD      (CUR_ROW_BITS), A

    ; Draw 2 identical pixel rows for 2x vertical scale
    CALL    DRAW_BIG_ROW
    LD      A, (CUR_ROW_Y)
    INC     A
    LD      (CUR_ROW_Y), A
    CALL    DRAW_BIG_ROW
    LD      A, (CUR_ROW_Y)
    INC     A
    LD      (CUR_ROW_Y), A

    POP     DE
    INC     DE
    POP     HL
    INC     HL
    POP     BC
    DJNZ    .brl
    RET

; Draw one 2x-horizontally-scaled row (5 bits -> 5 bytes = 10 pixels)
DRAW_BIG_ROW:
    LD      A, (CUR_ROW_Y)
    LD      H, A
    SRL     H
    LD      L, 0
    RR      L
    LD      A, (TXT_X)
    SRL     A
    OR      L
    LD      L, A
    LD      A, H
    RLCA
    RLCA
    AND     0x03
    CALL    VDP_SET_VRAM_WR

    LD      A, (CUR_ROW_BITS)
    LD      C, A
    LD      B, 5                    ; 5 glyph columns -> 5 bytes (2px each = 10px)
.dbr_lp:
    LD      A, 0x11                 ; Header blue bg
    SLA     C
    JR      NC, .dbr_bg
    LD      A, (TXT_COLOR)
.dbr_bg:
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    DJNZ    .dbr_lp
    RET

; Standard 1x 5x7 Text Renderer for SCREEN 5 (Page 0)
DRAW_TEXT_S5:
    LD      (TXT_COLOR), A
    LD      A, B
    LD      (TXT_X), A
    LD      A, C
    LD      (TXT_Y), A
    LD      A, C
    CP      100
    LD      A, 1
    JR      C, .tb_ok
    LD      A, 2
.tb_ok:
    LD      (TXT_BG), A
.dt_lp:
    LD      A, (HL)
    OR      A
    RET     Z
    PUSH    HL
    CALL    DRAW_CHAR_S5
    LD      A, (TXT_X)
    ADD     A, 8
    LD      (TXT_X), A
    POP     HL
    INC     HL
    JR      .dt_lp

DRAW_CHAR_S5:
    LD      HL, FONT_5X7_TABLE
.fg_lp:
    LD      B, (HL)
    LD      C, A
    LD      A, B
    OR      A
    RET     Z
    LD      A, C
    CP      B
    JR      Z, .fg_hit
    LD      DE, 8
    ADD     HL, DE
    JR      .fg_lp
.fg_hit:
    INC     HL
    LD      A, (TXT_Y)
    LD      (CUR_ROW_Y), A
    LD      B, 7
.rlp:
    PUSH    BC
    PUSH    HL
    LD      A, (HL)
    LD      (CUR_ROW_BITS), A
    LD      A, (CUR_ROW_Y)
    LD      H, A
    SRL     H
    LD      L, 0
    RR      L
    LD      A, (TXT_X)
    SRL     A
    OR      L
    LD      L, A
    LD      A, H
    RLCA
    RLCA
    AND     0x03
    CALL    VDP_SET_VRAM_WR
    LD      A, (CUR_ROW_BITS)
    LD      C, A
    LD      B, 3
.pxp:
    LD      A, (TXT_BG)
    LD      D, A
    SLA     C
    JR      NC, .lbg
    LD      A, (TXT_COLOR)
    LD      D, A
.lbg:
    LD      A, D
    RLCA
    RLCA
    RLCA
    RLCA
    LD      E, A
    LD      A, (TXT_BG)
    LD      D, A
    SLA     C
    JR      NC, .rbg
    LD      A, (TXT_COLOR)
    LD      D, A
.rbg:
    LD      A, E
    OR      D
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    DJNZ    .pxp
    LD      A, (CUR_ROW_Y)
    INC     A
    LD      (CUR_ROW_Y), A
    POP     HL
    INC     HL
    POP     BC
    DJNZ    .rlp
    RET

; ==============================================================================
; V9938 10 MHz-Safe Low-Level Helpers (HMMM, HMMV, VRAM, VBlank)
; ==============================================================================
VDP_IO_DELAY:
    PUSH    BC
    LD      B, 4
.vid:
    DJNZ    .vid
    POP     BC
    RET

VDP_VRAM_DELAY:
    PUSH    BC
    LD      B, 5
.vvd:
    DJNZ    .vvd
    POP     BC
    RET

VDP_Write_Reg:
    PUSH    AF
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    LD      A, C
    OR      0x80
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    POP     AF
    RET

VDP_OUT_IREG:
    OUT     (VDP_IREG), A
    CALL    VDP_IO_DELAY
    RET

VDP_SET_VRAM_WR:
    PUSH    AF
    LD      C, 14
    AND     0x07
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    LD      A, L
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    LD      A, H
    AND     0x3F
    OR      0x40
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    POP     AF
    RET

VDP_WAIT_CE:
    PUSH    AF
    PUSH    BC
    LD      C, 15
    LD      A, 2
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
.wce:
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
    BIT     0, A
    JR      NZ, .wce
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    POP     BC
    POP     AF
    RET

VDP_WAIT_VBLANK:
    PUSH    AF
    PUSH    BC
    LD      C, 15
    LD      A, 2
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
.wvb0:
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
    BIT     6, A
    JR      NZ, .wvb0
.wvb1:
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
    BIT     6, A
    JR      Z, .wvb1
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    POP     BC
    POP     AF
    RET

; Hardware HMMM VRAM-to-VRAM High-Speed Blitter (reads BLIT_SX..BLIT_NY)
VDP_HMMM:
    CALL    VDP_WAIT_CE
    LD      A, 32                   ; Start at R#32 (SX) with auto-increment
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    LD      A, 17 | 0x80
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY

    LD      HL, BLIT_SX
    LD      B, 12                   ; R#32..R#43 (SX, SY, DX, DY, NX, NY)
.hm_lp:
    LD      A, (HL)
    CALL    VDP_OUT_IREG
    INC     HL
    DJNZ    .hm_lp
    XOR     A
    CALL    VDP_OUT_IREG            ; R#44 CLR (unused by HMMM)
    XOR     A
    CALL    VDP_OUT_IREG            ; R#45 ARG (left-to-right, top-to-bottom)
    LD      A, 0xD0                 ; HMMM command!
    CALL    VDP_OUT_IREG            ; R#46 CMD
    CALL    VDP_WAIT_CE
    RET

VDP_HMMV:
    PUSH    AF
    CALL    VDP_WAIT_CE
    LD      A, 36
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    LD      A, 17 | 0x80
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    LD      A, L
    CALL    VDP_OUT_IREG
    LD      A, H
    CALL    VDP_OUT_IREG
    LD      A, E
    CALL    VDP_OUT_IREG
    LD      A, D
    CALL    VDP_OUT_IREG
    LD      A, C
    CALL    VDP_OUT_IREG
    LD      A, B
    CALL    VDP_OUT_IREG
    LD      A, IXL
    CALL    VDP_OUT_IREG
    LD      A, IXH
    CALL    VDP_OUT_IREG
    POP     AF
    CALL    VDP_OUT_IREG
    XOR     A
    CALL    VDP_OUT_IREG
    LD      A, 0xC0
    CALL    VDP_OUT_IREG
    CALL    VDP_WAIT_CE
    RET

; ==============================================================================
; Data Tables: Palette, Stars, Sine, OPL2 Patches & Upbeat Cracktro Chiptune!
; ==============================================================================
CRACK_PAL16:
    DB 0x00, 0x00   ; 0:  Deep Space Black
    DB 0x02, 0x01   ; 1:  Midnight Navy (Header bg / VU track)
    DB 0x13, 0x01   ; 2:  Dark Slate (VU panel / distant star)
    DB 0x17, 0x06   ; 3:  Electric Cyan (Mid stars / Ch2 VU / Scroller top)
    DB 0x05, 0x03   ; 4:  Steel Blue (Scroller shadow)
    DB 0x71, 0x06   ; 5:  Bright Gold (Ch1 VU / Scroller accent)
    DB 0x75, 0x01   ; 6:  Neon Magenta (Ch3 VU)
    DB 0x70, 0x03   ; 7:  Sunset Orange (Scroller lower chrome)
    DB 0x57, 0x07   ; 8:  Ice White-Cyan (Scroller specular highlight)
    DB 0x12, 0x07   ; 9:  Neon Green (Ch4 VU)
    ; Slots 10..15: Dynamically cycled metallic neon rainbow for Top Logo!
    DB 0x07, 0x03   ; 10
    DB 0x27, 0x06   ; 11
    DB 0x77, 0x07   ; 12
    DB 0x71, 0x06   ; 13
    DB 0x74, 0x02   ; 14
    DB 0x57, 0x00   ; 15

; 16-entry smooth metallic rainbow cycle for Logo slots 10..15
LOGO_CYCLE_TABLE:
    DB 0x05, 0x02   ; Deep Blue
    DB 0x07, 0x04   ; Azure
    DB 0x17, 0x06   ; Electric Cyan
    DB 0x57, 0x07   ; Ice Cyan
    DB 0x77, 0x07   ; Pure Chrome White
    DB 0x74, 0x07   ; Pale Gold
    DB 0x71, 0x06   ; Bright Gold
    DB 0x70, 0x04   ; Vivid Orange
    DB 0x71, 0x01   ; Crimson
    DB 0x74, 0x00   ; Hot Pink
    DB 0x76, 0x01   ; Neon Magenta
    DB 0x57, 0x00   ; Electric Violet
    DB 0x37, 0x01   ; Indigo
    DB 0x17, 0x03   ; Royal Blue
    DB 0x06, 0x04   ; Deep Cyan
    DB 0x05, 0x03   ; Ocean

; 7-row color gradient for 2x Top Logo (uses animated slots 10..15)
LOGO_ROW_COLORS:
    DB 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0xCC

; 7-row chrome-gold metallic gradient for Sine-Wave Scroller letters!
SCROLL_ROW_COLORS:
    DB 0x33, 0x88, 0x88, 0x55, 0x77, 0x66, 0x44

VU_COLORS:
    DB 0x99, 0x66, 0x33, 0x55

; 3 Star Sprite Patterns (32 bytes each in 16x16 MSX2 quadrant format)
STAR_PATTERNS:
    ; Pattern 0: Distant 2x2 pinpoint star
    DB 0x00, 0x00, 0x00, 0x18, 0x18, 0x00, 0x00, 0x00
    DS 24, 0x00
    ; Pattern 1: Mid-layer 3x3 cross star
    DB 0x00, 0x00, 0x10, 0x38, 0x10, 0x00, 0x00, 0x00
    DS 24, 0x00
    ; Pattern 2: Foreground 5x5 bright sparkle star
    DB 0x00, 0x10, 0x10, 0x7C, 0x10, 0x10, 0x00, 0x00
    DS 24, 0x00

; 16 Parallax Stars (X, Y, Speed [1/2/4], Color)
STAR_INIT_DATA:
    ; 6 Distant slow stars (Speed=1, Color=4 Steel Blue)
    DB  12,  52, 1, 4
    DB  58,  68, 1, 4
    DB 110, 148, 1, 4
    DB 164,  58, 1, 4
    DB 210, 138, 1, 4
    DB 242,  76, 1, 4
    ; 5 Mid-distance stars (Speed=2, Color=3 Cyan)
    DB  30,  60, 2, 3
    DB  88, 152, 2, 3
    DB 144,  50, 2, 3
    DB 196, 144, 2, 3
    DB 232,  66, 2, 3
    ; 5 Fast foreground stars (Speed=4, Color=8/5 Bright White & Gold)
    DB  20, 142, 4, 8
    DB  76,  54, 4, 5
    DB 132, 154, 4, 8
    DB 182,  64, 4, 5
    DB 248, 148, 4, 8

; 64-entry smooth Sine Table (0..30) for Sine-Wave Scroller
SINE64:
    DB 15,16,18,19,21,22,24,25,26,27,28,29,29,30,30,30
    DB 30,30,30,29,29,28,27,26,25,24,22,21,19,18,16,15
    DB 14,12,11, 9, 8, 6, 5, 4, 3, 2, 1, 1, 0, 0, 0, 0
    DB  0, 0, 0, 1, 1, 2, 3, 4, 5, 6, 8, 9,11,12,14,15

; Standard 12-TET OPL2 F-Numbers @ 3.579545 MHz (C..B)
OPL2_FNUMS:
    DW 343, 363, 385, 408, 432, 458, 485, 514, 544, 577, 611, 647

; Note Constants: (block << 4) | note_index
N_A1 EQU 0x19
N_Bb1 EQU 0x1A
N_C2 EQU 0x20
N_D2 EQU 0x22
N_E2 EQU 0x24
N_F2 EQU 0x25
N_G2 EQU 0x27
N_A2 EQU 0x29
N_Bb2 EQU 0x2A
N_C3 EQU 0x30
N_Cs3 EQU 0x31
N_D3 EQU 0x32
N_E3 EQU 0x34
N_F3 EQU 0x35
N_G3 EQU 0x37
N_A3 EQU 0x39
N_Bb3 EQU 0x3A
N_C4 EQU 0x40
N_Cs4 EQU 0x41
N_D4 EQU 0x42
N_E4 EQU 0x44
N_F4 EQU 0x45
N_G4 EQU 0x47
N_A4 EQU 0x49
N_Bb4 EQU 0x4A
N_C5 EQU 0x50
N_Cs5 EQU 0x51
N_D5 EQU 0x52
N_E5 EQU 0x54
N_F5 EQU 0x55
N_G5 EQU 0x57
N_A5 EQU 0x59

; Upbeat Cracktro YM3812 FM Patches
YM_PATCH_DATA:
    ; Ch 0: Punchy Demoscene Square/Pulse Lead (Mod=0x00, Car=0x03)
    DB 0x20, 0x22,  0x40, 0x12,  0x60, 0xF3,  0x80, 0x26,  0xE0, 0x02
    DB 0x23, 0x21,  0x43, 0x03,  0x63, 0xF2,  0x83, 0x26,  0xE3, 0x01
    DB 0xC0, 0x0C                   ; FB=6, FM

    ; Ch 1: Crisp Fast Chiptune Arpeggio (Mod=0x01, Car=0x04)
    DB 0x21, 0x03,  0x41, 0x1C,  0x61, 0xF5,  0x81, 0x77,  0xE1, 0x00
    DB 0x24, 0x01,  0x44, 0x0B,  0x64, 0xF4,  0x84, 0x57,  0xE4, 0x00
    DB 0xC1, 0x04

    ; Ch 2: Driving 80s FM Octave Bass (Mod=0x02, Car=0x05)
    DB 0x22, 0x01,  0x42, 0x0E,  0x62, 0xF4,  0x82, 0x57,  0xE2, 0x01
    DB 0x25, 0x01,  0x45, 0x04,  0x65, 0xF3,  0x85, 0x47,  0xE5, 0x00
    DB 0xC2, 0x0C

    ; Ch 3: FM Percussion (Mod=0x08, Car=0x0B)
    DB 0x28, 0x0F,  0x48, 0x00,  0x68, 0xF8,  0x88, 0xFA,  0xE8, 0x02
    DB 0x2B, 0x01,  0x4B, 0x04,  0x6B, 0xF7,  0x8B, 0xF8,  0xEB, 0x00
    DB 0xC3, 0x0E
    DB 0x00

; ==============================================================================
; 64-Step Upbeat Keygen/Cracktro Chiptune (Dm - Bb - C - A7, 16th notes)
; ==============================================================================
PAT_LEAD:
    ; Bar 1 (Dm)
    DB N_D5, 0, N_F5, N_E5, N_D5, 0, N_A4, 0,  N_D5, N_E5, N_F5, 0, N_A5, 0, N_G5, N_F5
    ; Bar 2 (Bb)
    DB N_F5, 0, N_D5, 0, N_Bb4, 0, N_D5, N_F5,  N_G5, 0, N_F5, N_E5, N_D5, 0, 0xFF, 0
    ; Bar 3 (C)
    DB N_E5, 0, N_G5, N_F5, N_E5, 0, N_C5, 0,  N_E5, N_F5, N_G5, 0, N_A5, 0, N_G5, N_E5
    ; Bar 4 (A7)
    DB N_E5, 0, N_Cs5, 0, N_A4, 0, N_Cs5, N_E5,  N_G5, N_F5, N_E5, N_Cs5, N_A4, 0, 0xFF, 0

PAT_ARP:
    ; Bar 1 (Dm: D4-F4-A4-D5)
    DB N_D4, N_F4, N_A4, N_D5, N_A4, N_F4, N_D4, N_F4,  N_D4, N_F4, N_A4, N_D5, N_A4, N_F4, N_A4, N_F4
    ; Bar 2 (Bb: Bb3-D4-F4-Bb4)
    DB N_Bb3, N_D4, N_F4, N_Bb4, N_F4, N_D4, N_Bb3, N_D4,  N_Bb3, N_D4, N_F4, N_Bb4, N_F4, N_D4, N_F4, N_D4
    ; Bar 3 (C: C4-E4-G4-C5)
    DB N_C4, N_E4, N_G4, N_C5, N_G4, N_E4, N_C4, N_E4,  N_C4, N_E4, N_G4, N_C5, N_G4, N_E4, N_G4, N_E4
    ; Bar 4 (A7: A3-C#4-E4-G4)
    DB N_A3, N_Cs4, N_E4, N_G4, N_E4, N_Cs4, N_A3, N_Cs4,  N_A3, N_Cs4, N_E4, N_G4, N_E4, N_Cs4, N_E4, N_Cs4

PAT_BASS:
    ; Bar 1 (Dm)
    DB N_D2, N_D3, N_D2, N_D3, N_D2, N_D3, N_D2, N_F2,  N_D2, N_D3, N_D2, N_D3, N_D2, N_C2, N_D2, 0
    ; Bar 2 (Bb)
    DB N_Bb1, N_Bb2, N_Bb1, N_Bb2, N_Bb1, N_Bb2, N_Bb1, N_D2,  N_Bb1, N_Bb2, N_Bb1, N_Bb2, N_Bb1, N_A1, N_Bb1, 0
    ; Bar 3 (C)
    DB N_C2, N_C3, N_C2, N_C3, N_C2, N_C3, N_C2, N_E2,  N_C2, N_C3, N_C2, N_C3, N_C2, N_D2, N_E2, 0
    ; Bar 4 (A7)
    DB N_A1, N_A2, N_A1, N_A2, N_A1, N_A2, N_A1, N_Cs3,  N_A1, N_A2, N_A1, N_A2, N_A2, N_G2, N_E2, 0

PAT_DRUM:
    DB 1, 3, 3, 1, 2, 3, 1, 3,  1, 3, 3, 1, 2, 3, 3, 3
    DB 1, 3, 3, 1, 2, 3, 1, 3,  1, 3, 3, 1, 2, 3, 2, 3
    DB 1, 3, 3, 1, 2, 3, 1, 3,  1, 3, 3, 1, 2, 3, 3, 3
    DB 1, 3, 3, 1, 2, 3, 1, 3,  1, 1, 2, 2, 1, 2, 2, 2

; Strings & Scrolling Marquee Text
STR_LOGO:       DB "Z80 HOMEBREW", 0
STR_SUB:        DB "V9938 + YM3812 CRACKTRO", 0
STR_CH1:        DB "1:LEAD", 0
STR_CH2:        DB "2:ARP", 0
STR_CH3:        DB "3:BASS", 0
STR_CH4:        DB "4:DRUM", 0

SCROLL_MSG:
    DB "   *** Z80 HOMEBREW COMPUTER ***   "
    DB "10 MHZ Z80 CPU + YAMAHA V9938 VDP + YM3812 OPL2 FM SYNTH ... "
    DB "IM2 CTC BACKGROUND MUSIC AT 50 HZ + HARDWARE HMMM SINE SCROLLER + 3-LAYER PARALLAX STARFIELD ... "
    DB "GREETINGS TO ALL RETRO BUILDERS!   "
    DB "KEYS: 1-4 MUTE CHANNELS, +/- TEMPO, SPACE WAVE ON/OFF, Q EXIT!      ", 0

; Full Uppercase + Digits + Punctuation 5x7 Pixel Font
FONT_5X7_TABLE:
    DB '0', 0x70, 0x88, 0x98, 0xA8, 0xC8, 0x88, 0x70
    DB '1', 0x20, 0x60, 0x20, 0x20, 0x20, 0x20, 0x70
    DB '2', 0x70, 0x88, 0x08, 0x10, 0x20, 0x40, 0xF8
    DB '3', 0x70, 0x88, 0x08, 0x30, 0x08, 0x88, 0x70
    DB '4', 0x10, 0x30, 0x50, 0x90, 0xF8, 0x10, 0x10
    DB '5', 0xF8, 0x80, 0xF0, 0x08, 0x08, 0x88, 0x70
    DB '6', 0x30, 0x40, 0x80, 0xF0, 0x88, 0x88, 0x70
    DB '7', 0xF8, 0x08, 0x10, 0x20, 0x40, 0x40, 0x40
    DB '8', 0x70, 0x88, 0x88, 0x70, 0x88, 0x88, 0x70
    DB '9', 0x70, 0x88, 0x88, 0x78, 0x08, 0x10, 0x60
    DB 'A', 0x70, 0x88, 0x88, 0xF8, 0x88, 0x88, 0x88
    DB 'B', 0xF0, 0x88, 0x88, 0xF0, 0x88, 0x88, 0xF0
    DB 'C', 0x70, 0x88, 0x80, 0x80, 0x80, 0x88, 0x70
    DB 'D', 0xF0, 0x88, 0x88, 0x88, 0x88, 0x88, 0xF0
    DB 'E', 0xF8, 0x80, 0x80, 0xF0, 0x80, 0x80, 0xF8
    DB 'F', 0xF8, 0x80, 0x80, 0xF0, 0x80, 0x80, 0x80
    DB 'G', 0x70, 0x88, 0x80, 0xB8, 0x88, 0x88, 0x78
    DB 'H', 0x88, 0x88, 0x88, 0xF8, 0x88, 0x88, 0x88
    DB 'I', 0x70, 0x20, 0x20, 0x20, 0x20, 0x20, 0x70
    DB 'J', 0x38, 0x10, 0x10, 0x10, 0x10, 0x90, 0x60
    DB 'K', 0x88, 0x90, 0xA0, 0xC0, 0xA0, 0x90, 0x88
    DB 'L', 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0xF8
    DB 'M', 0x88, 0xD8, 0xA8, 0xA8, 0x88, 0x88, 0x88
    DB 'N', 0x88, 0xC8, 0xA8, 0x98, 0x88, 0x88, 0x88
    DB 'O', 0x70, 0x88, 0x88, 0x88, 0x88, 0x88, 0x70
    DB 'P', 0xF0, 0x88, 0x88, 0xF0, 0x80, 0x80, 0x80
    DB 'Q', 0x70, 0x88, 0x88, 0x88, 0xA8, 0x90, 0x68
    DB 'R', 0xF0, 0x88, 0x88, 0xF0, 0xA0, 0x90, 0x88
    DB 'S', 0x78, 0x80, 0x80, 0x70, 0x08, 0x08, 0xF0
    DB 'T', 0xF8, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20
    DB 'U', 0x88, 0x88, 0x88, 0x88, 0x88, 0x88, 0x70
    DB 'V', 0x88, 0x88, 0x88, 0x88, 0x50, 0x50, 0x20
    DB 'W', 0x88, 0x88, 0x88, 0xA8, 0xA8, 0xD8, 0x88
    DB 'X', 0x88, 0x88, 0x50, 0x20, 0x50, 0x88, 0x88
    DB 'Y', 0x88, 0x88, 0x50, 0x20, 0x20, 0x20, 0x20
    DB 'Z', 0xF8, 0x08, 0x10, 0x20, 0x40, 0x80, 0xF8
    DB '*', 0x00, 0xA8, 0x70, 0xF8, 0x70, 0xA8, 0x00
    DB '+', 0x00, 0x20, 0x20, 0xF8, 0x20, 0x20, 0x00
    DB '-', 0x00, 0x00, 0x00, 0xF8, 0x00, 0x00, 0x00
    DB '.', 0x00, 0x00, 0x00, 0x00, 0x00, 0x60, 0x60
    DB ',', 0x00, 0x00, 0x00, 0x00, 0x00, 0x20, 0x40
    DB '/', 0x08, 0x08, 0x10, 0x20, 0x40, 0x80, 0x80
    DB ':', 0x00, 0x20, 0x20, 0x00, 0x20, 0x20, 0x00
    DB '!', 0x20, 0x20, 0x20, 0x20, 0x20, 0x00, 0x20
    DB 0

; ==============================================================================
; Variables
; ==============================================================================
SAVED_STDIO:        DB 0
TICK_DIV:           DB 0
STEP_TIMER:         DB 0
STEP_SPEED:         DB 6
SONG_STEP:          DB 0
CH_MUTE_MASK:       DB 0
CH_VU:              DB 0, 0, 0, 0

WAVE_ON:            DB 1
WAVE_PHASE:         DB 0
PAL_PHASE:          DB 0
SCROLL_PTR:         DW 0
SCROLL_COL:         DB 0
SLICE_MASK:         DB 0

VU_W:               DB 0
VU_CLR:             DB 0

BLIT_SX:            DW 0
BLIT_SY:            DW 0
BLIT_DX:            DW 0
BLIT_DY:            DW 0
BLIT_NX:            DW 0
BLIT_NY:            DW 0

TXT_COLOR:          DB 15
TXT_BG:             DB 1
TXT_X:              DB 0
TXT_Y:              DB 0
CUR_ROW_Y:          DB 0
CUR_ROW_BITS:       DB 0

STAR_TABLE:         DS NUM_STARS * 4

; ==============================================================================
; 256-Byte Aligned Z80 IM 2 Vector Table
; ==============================================================================
    ALIGN   256
IM2_VEC_TABLE:
    DW      ISR_CTC_MUSIC           ; +0x00: CTC Ch 0 (200 Hz -> 50 Hz music!)
    DUP     127
    DW      ISR_DUMMY_RETI
    EDUP
