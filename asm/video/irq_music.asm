; ==============================================================================
; irq_music.asm - Preemptive IM 2 Background YM3812 Music + V9938 Foreground Demo
; Demonstrates true Z80 interrupt multitasking on MainBoard v2:
;   - BACKGROUND (Z80 CTC Ch 0 in IM 2 @ 200 Hz -> 50 Hz music tick):
;       Drives a 4-channel Yamaha YM3812 (OPL2) FM chiptune (Lead, Arp, Bass,
;       Drums) 100% inside the interrupt handler. Never touches VDP ports!
;   - FOREGROUND (V9938 SCREEN 5 @ 256x212, 16 colors):
;       * 8 multi-color Sprite Mode 2 (16x16) glowing orbs bouncing smoothly
;       * 4 real-time beat-synced VU meter equalizer bars + mute indicators
;       * Press 'D' for a heavy live 8.8 fixed-point Mandelbrot Fractal /
;         Plasma stress-test computed pixel-by-pixel by the Z80 CPU ? while
;         the background OPL2 music keeps playing without a single stutter!
;
; Controls (Keyboard or Serial):
;   1 / 2 / 3 / 4 : Mute / Unmute YM3812 Channels 1..4 (Lead/Arp/Bass/Drum)
;   + / - (UP/DN) : Increase / Decrease music tempo (BPM)
;   SPACE         : Burst / scatter all 8 bouncing orbs
;   D             : Redraw heavy foreground Mandelbrot Fractal / Plasma pattern
;   Q / ESC       : Silence YM3812, disable CTC IRQ, restore IM 1 & Monitor v2
;
; Links against Monitor v2 ROM Jump Table (0x3E00) via jumpTable.inc
; Assembler: sjasmplus
; ==============================================================================

    ORG     0x4000
    JP      IRQ_MUSIC_MAIN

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

NUM_ORBS            EQU 8
ARENA_TOP           EQU 28
ARENA_BOT           EQU 144         ; 144 + 16 = 160 (above VU panel!)

; Monitor v2 ROM Jump Table Calls
GetC                EQU JT_GetC
VDP_Clear_Screen    EQU JT_VDP_Clear_Screen
MMU_SetPage2        EQU JT_MMU_SetPage2

; ------------------------------------------------------------------------------
; Main Entry Point
; ------------------------------------------------------------------------------
IRQ_MUSIC_MAIN:
    DI

    ; Save STDIO and enable keyboard + serial input
    LD      A, (STDIO_STREAM_SELECT)
    LD      (SAVED_STDIO), A
    LD      A, STREAM_OUT_VDP | STREAM_IN_KEYBOARD | STREAM_IN_SERIAL
    LD      (STDIO_STREAM_SELECT), A
    XOR     A
    LD      (STDIO_DEAD_KEY), A

    ; Initialize music engine state
    XOR     A
    LD      (TICK_DIV), A
    LD      (STEP_TIMER), A
    LD      (SONG_STEP), A
    LD      (CH_MUTE_MASK), A       ; Bit 0..3 = 1 means muted
    LD      (CH_VU + 0), A
    LD      (CH_VU + 1), A
    LD      (CH_VU + 2), A
    LD      (CH_VU + 3), A
    LD      (FRAME_TICK), A
    LD      (BG_MODE), A            ; 0 = Mandelbrot, 1 = Plasma
    LD      A, 7
    LD      (STEP_SPEED), A         ; 7 ticks/16th @ 50Hz (~107 BPM)

    ; 1. Initialize YM3812 OPL2 and load 4 FM instruments
    CALL    YM_INIT_PATCHES

    ; 2. Initialize V9938 SCREEN 5 with Mode 2 16x16 Hardware Sprites
    CALL    INIT_SCREEN5_SPRITES

    ; 3. Draw static Top Banner, Arena Frame, and Bottom VU Meter Panel
    CALL    DRAW_STATIC_UI

    ; 4. Initialize 8 bouncing orbs & upload Sprite Pattern + Multi-Color Tables
    CALL    INIT_ORBS
    CALL    UPLOAD_SPRITE_GFX
    CALL    UPDATE_SPRITE_ATTRS

    ; 5. Configure Z80 IM 2 Vector Table & CTC Ch 0 @ 200.32 Hz (-> 50.08 Hz)
    LD      A, HIGH(IM2_VEC_TABLE)
    LD      I, A
    IM      2
    LD      A, 0x00                 ; CTC vector base = 0x00 (Ch0 -> table+0)
    OUT     (CTC_CH0_PORT), A
    LD      A, 0xA7                 ; EI=1, Timer, Prescale 256, TC follows, Reset
    OUT     (CTC_CH0_PORT), A
    LD      A, 195                  ; 10,000,000 / 256 / 195 = 200.32 Hz
    OUT     (CTC_CH0_PORT), A

    ; 6. ENABLE INTERRUPTS! Background YM3812 music starts playing immediately!
    EI

    ; Draw initial Mandelbrot Fractal right away while music is ALREADY playing!
    CALL    DRAW_BG_PATTERN

; ------------------------------------------------------------------------------
; Foreground Main Loop (Runs continuously while IM 2 CTC plays YM3812 music!)
; ------------------------------------------------------------------------------
MAIN_LOOP:
    ; Wait for 50 Hz frame tick (from CTC ISR) or VBlank
    CALL    VDP_WAIT_VBLANK

    ; 1. Animate 8 bouncing glowing orbs (16x16 Mode 2 sprites)
    CALL    STEP_ORBS
    CALL    UPDATE_SPRITE_ATTRS

    ; 2. Update 4 live beat-synced VU meter bars at bottom of screen
    CALL    DRAW_VU_METERS

    ; 3. Poll keyboard / serial controls (non-blocking)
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
    JR      Z, .mute1
    CP      '2'
    JR      Z, .mute2
    CP      '3'
    JR      Z, .mute3
    CP      '4'
    JR      Z, .mute4

    CP      ' '
    JR      Z, .burst_orbs

    CP      'd'
    JR      Z, .redraw_bg
    CP      'D'
    JR      Z, .redraw_bg

    CP      '+'
    JR      Z, .tempo_up
    CP      '='
    JR      Z, .tempo_up
    CP      UP_KEY_CODE
    JR      Z, .tempo_up

    CP      '-'
    JR      Z, .tempo_dn
    CP      DOWN_KEY_CODE
    JR      Z, .tempo_dn

    JR      MAIN_LOOP

.mute1:
    LD      A, 0x01
    JR      .toggle_mute
.mute2:
    LD      A, 0x02
    JR      .toggle_mute
.mute3:
    LD      A, 0x04
    JR      .toggle_mute
.mute4:
    LD      A, 0x08
.toggle_mute:
    LD      B, A
    LD      A, (CH_MUTE_MASK)
    XOR     B
    LD      (CH_MUTE_MASK), A
    JR      MAIN_LOOP

.burst_orbs:
    CALL    SCATTER_ORBS
    JR      MAIN_LOOP

.redraw_bg:
    LD      A, (BG_MODE)
    XOR     1
    LD      (BG_MODE), A
    CALL    DRAW_BG_PATTERN
    JP      MAIN_LOOP

.tempo_up:
    LD      A, (STEP_SPEED)
    CP      3                       ; Fastest: 3 ticks/step (~250 BPM)
    JP      Z, MAIN_LOOP
    DEC     A
    LD      (STEP_SPEED), A
    JP      MAIN_LOOP

.tempo_dn:
    LD      A, (STEP_SPEED)
    CP      14                      ; Slowest: 14 ticks/step (~53 BPM)
    JP      Z, MAIN_LOOP
    INC     A
    LD      (STEP_SPEED), A
    JP      MAIN_LOOP

; ------------------------------------------------------------------------------
; Clean Exit back to Monitor v2
; ------------------------------------------------------------------------------
EXIT_DEMO:
    DI

    ; Stop CTC Ch 0 interrupts
    LD      A, 0x03                 ; Reset Ch0, EI=0
    OUT     (CTC_CH0_PORT), A

    ; Silence all 9 YM3812 OPL2 channels
    CALL    YM_SILENCE_ALL

    ; Restore Monitor v2 IM 1
    IM      1

    ; Restore Monitor v2 Text 2 Mode + Both Fonts via ROM Bank 1 @ 0x8000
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
    CALL    0x8000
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
; IM 2 BACKGROUND ISR: Z80 CTC Ch 0 @ 200.32 Hz -> 50.08 Hz YM3812 Music Engine
; Preserves AF, BC, DE, HL. Never touches IX, IY, or VDP ports!
; ==============================================================================
ISR_CTC_MUSIC:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL

    ; Divide 200 Hz by 4 -> 50 Hz music engine tick
    LD      A, (TICK_DIV)
    INC     A
    AND     0x03
    LD      (TICK_DIV), A
    JP      NZ, .isr_exit

    ; --- 50 Hz Tick ---
    LD      A, 1
    LD      (FRAME_TICK), A

    ; Decay VU meters smoothly every 50 Hz tick
    LD      HL, CH_VU
    LD      B, 4
.vu_dec:
    LD      A, (HL)
    OR      A
    JR      Z, .vu_next
    DEC     A
    LD      (HL), A
.vu_next:
    INC     HL
    DJNZ    .vu_dec

    ; Check step timer
    LD      A, (STEP_TIMER)
    OR      A
    JR      Z, .do_step
    DEC     A
    LD      (STEP_TIMER), A
    JP      .isr_exit

.do_step:
    LD      A, (STEP_SPEED)
    DEC     A
    LD      (STEP_TIMER), A

    ; Current pattern step (0..63)
    LD      A, (SONG_STEP)
    LD      E, A
    LD      D, 0

    ; --- Channel 0: FM Synth Lead ---
    LD      HL, PAT_LEAD
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 0
    CALL    ISR_PLAY_MELODY_CH

    ; --- Channel 1: Shimmering FM Arpeggio ---
    LD      A, (SONG_STEP)
    LD      E, A
    LD      D, 0
    LD      HL, PAT_ARP
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 1
    CALL    ISR_PLAY_MELODY_CH

    ; --- Channel 2: Punchy FM Synth Bass ---
    LD      A, (SONG_STEP)
    LD      E, A
    LD      D, 0
    LD      HL, PAT_BASS
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 2
    CALL    ISR_PLAY_MELODY_CH

    ; --- Channel 3: FM Drums (1=Kick, 2=Snare, 3=Hi-Hat) ---
    LD      A, (SONG_STEP)
    LD      E, A
    LD      D, 0
    LD      HL, PAT_DRUM
    ADD     HL, DE
    LD      A, (HL)
    CALL    ISR_PLAY_DRUM_CH

    ; Advance 64-step pattern (0..63 loop)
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

; ------------------------------------------------------------------------------
; ISR Helper: Play melody note A on YM3812 channel C (0..2)
;   A = 0x00 (sustain), 0xFF (key-off), or (block<<4 | note 0..11)
; ------------------------------------------------------------------------------
ISR_PLAY_MELODY_CH:
    OR      A
    RET     Z                       ; 0x00 = sustain current note

    ; Check if channel C is muted
    PUSH    AF
    LD      A, 1
    LD      B, C
    INC     B
.msh:
    DEC     B
    JR      Z, .mchk
    RLCA
    JR      .msh
.mchk:
    LD      B, A
    LD      A, (CH_MUTE_MASK)
    AND     B
    JR      Z, .not_muted
    ; Muted -> ensure Key-Off
    POP     AF
    LD      A, 0xB0
    ADD     A, C
    LD      D, A
    XOR     A
    CALL    YM_WRITE_ISR
    RET

.not_muted:
    POP     AF
    CP      0xFF
    JR      NZ, .trigger_note
    ; Explicit Key-Off
    LD      A, 0xB0
    ADD     A, C
    LD      D, A
    XOR     A
    CALL    YM_WRITE_ISR
    RET

.trigger_note:
    PUSH    AF
    ; Key-Off first so envelope re-triggers cleanly
    LD      A, 0xB0
    ADD     A, C
    LD      D, A
    XOR     A
    CALL    YM_WRITE_ISR
    POP     AF

    ; Extract block (A >> 4) in B, note index (A & 0x0F) in E
    LD      B, A
    AND     0x0F
    ADD     A, A                    ; *2 bytes per F-Num entry
    LD      E, A
    LD      D, 0
    LD      HL, OPL2_FNUMS
    ADD     HL, DE
    LD      E, (HL)                 ; F-Num low
    INC     HL
    LD      H, (HL)                 ; F-Num high (bits 1..0)

    ; Write 0xA0 + C = F-Num low
    LD      A, 0xA0
    ADD     A, C
    LD      D, A
    LD      A, E
    CALL    YM_WRITE_ISR

    ; Build 0xB0 + C = 0x20 (Key-On) | (block << 2) | F-Num high
    LD      A, B
    AND     0x70                    ; block in bits 6..4
    RRCA
    RRCA                            ; block in bits 4..2!
    OR      0x20                    ; Key-On!
    OR      H                       ; F-Num bits 9..8
    LD      E, A
    LD      A, 0xB0
    ADD     A, C
    LD      D, A
    LD      A, E
    CALL    YM_WRITE_ISR

    ; Peak VU meter for channel C (0..2) -> 28
    LD      HL, CH_VU
    LD      E, C
    LD      D, 0
    ADD     HL, DE
    LD      (HL), 28
    RET

; ------------------------------------------------------------------------------
; ISR Helper: Play FM Drum A (0=none, 1=Kick, 2=Snare, 3=Hi-Hat) on Ch 3
; ------------------------------------------------------------------------------
ISR_PLAY_DRUM_CH:
    OR      A
    RET     Z
    LD      B, A
    LD      A, (CH_MUTE_MASK)
    AND     0x08                    ; Bit 3 = Ch 3 mute
    RET     NZ

    ; Key-Off Ch 3
    LD      D, 0xB3
    XOR     A
    CALL    YM_WRITE_ISR

    LD      A, B
    CP      1
    JR      Z, .kick
    CP      2
    JR      Z, .snare

    ; --- 3: Crisp Hi-Hat (high freq, ultra-short release) ---
    LD      D, 0x48                 ; Mod TL (high FM index for metallic noise)
    LD      A, 0x00
    CALL    YM_WRITE_ISR
    LD      D, 0x8B                 ; Car SL/RR (very fast release)
    LD      A, 0xFB
    CALL    YM_WRITE_ISR
    LD      D, 0xA3
    LD      A, 0x87
    CALL    YM_WRITE_ISR
    LD      D, 0xB3
    LD      A, 0x3A                 ; Key-On, Block 6, high pitch
    CALL    YM_WRITE_ISR
    LD      A, 16
    LD      (CH_VU + 3), A
    RET

.kick:
    ; --- 1: Punchy FM Kick (low pitch, tight thump) ---
    LD      D, 0x48                 ; Mod TL (clean punch)
    LD      A, 0x12
    CALL    YM_WRITE_ISR
    LD      D, 0x8B                 ; Car SL/RR
    LD      A, 0xF8
    CALL    YM_WRITE_ISR
    LD      D, 0xA3
    LD      A, 0x57
    CALL    YM_WRITE_ISR
    LD      D, 0xB3
    LD      A, 0x25                 ; Key-On, Block 1, low C
    CALL    YM_WRITE_ISR
    LD      A, 30
    LD      (CH_VU + 3), A
    RET

.snare:
    ; --- 2: Snappy FM Snare (max feedback + crisp decay) ---
    LD      D, 0x48                 ; Mod TL (full modulation -> noisy crack)
    LD      A, 0x00
    CALL    YM_WRITE_ISR
    LD      D, 0x8B                 ; Car SL/RR
    LD      A, 0xF7
    CALL    YM_WRITE_ISR
    LD      D, 0xA3
    LD      A, 0x20
    CALL    YM_WRITE_ISR
    LD      D, 0xB3
    LD      A, 0x32                 ; Key-On, Block 4, G#
    CALL    YM_WRITE_ISR
    LD      A, 26
    LD      (CH_VU + 3), A
    RET

; ------------------------------------------------------------------------------
; 10 MHz-Safe YM3812 OPL2 Write (D = reg, A = data)
; Delays: >= 3.35 us after addr, >= 23.47 us after data (preserves BC, DE, HL)
; ------------------------------------------------------------------------------
YM_WRITE_ISR:
    PUSH    BC
    PUSH    AF
    LD      A, D
    OUT     (YM_ADDR), A
    LD      B, 3                    ; ~4.2 us @ 10 MHz (>= 3.35 us spec)
.ywa:
    DJNZ    .ywa
    POP     AF
    OUT     (YM_DATA), A
    LD      B, 20                   ; ~26.5 us @ 10 MHz (>= 23.47 us spec)
.ywd:
    DJNZ    .ywd
    POP     BC
    RET

; ------------------------------------------------------------------------------
; Initialize YM3812 OPL2 & Load 4 Distinct FM Patches
; ------------------------------------------------------------------------------
YM_SILENCE_ALL:
    LD      B, 9
    LD      D, 0xB0
.ys_lp:
    XOR     A
    CALL    YM_WRITE_ISR
    INC     D
    DJNZ    .ys_lp
    RET

YM_INIT_PATCHES:
    ; Clear all YM3812 registers 0x01..0xF5
    LD      D, 0x01
.yc_lp:
    XOR     A
    CALL    YM_WRITE_ISR
    INC     D
    LD      A, D
    CP      0xF6
    JR      NZ, .yc_lp

    ; Enable Waveform Select (Reg 0x01 = 0x20)
    LD      D, 0x01
    LD      A, 0x20
    CALL    YM_WRITE_ISR

    ; Load patch table (pairs of reg, val; terminated by 0x00)
    LD      HL, YM_PATCH_DATA
.yp_lp:
    LD      D, (HL)
    LD      A, D
    OR      A
    RET     Z
    INC     HL
    LD      A, (HL)
    INC     HL
    CALL    YM_WRITE_ISR
    JR      .yp_lp

; ==============================================================================
; FOREGROUND HEAVY CPU STRESS-TEST: Live 8.8 Fixed-Point Mandelbrot / Plasma!
; Runs with EI active! Background YM3812 music keeps playing without a hitch,
; AND the 8 bouncing hardware sprites keep animating every single scanline row!
; ==============================================================================
DRAW_BG_PATTERN:
    LD      A, (BG_MODE)
    OR      A
    JP      NZ, DRAW_PLASMA_BG

    ; --- Live 16-Color Mandelbrot Fractal (128x128 doubled to 256x128!) ---
    ; Arena: X = 0..255 (2px per fractal column), Y = 30..157 (128 rows)
    ; Real: -2.0 .. +1.0 (8.8 fixed: -512 .. +256, step +6/col)
    ; Imag: -1.125 .. +1.125 (8.8 fixed: -288 .. +288, step +4.5 -> +4/row, -256..+252)
    LD      HL, -256                ; ci = -1.000
    LD      (M_CI), HL
    LD      A, 30
    LD      (M_PY), A
    LD      B, 128                  ; 128 rows (Y = 30..157)
.m_row:
    PUSH    BC

    ; Keep orbs & VU meters animating smoothly even during heavy fractal math!
    LD      A, (FRAME_TICK)
    OR      A
    JR      Z, .no_row_anim
    XOR     A
    LD      (FRAME_TICK), A
    CALL    STEP_ORBS
    CALL    UPDATE_SPRITE_ATTRS
    CALL    DRAW_VU_METERS
.no_row_anim:

    ; Set VRAM write pointer to start of row (M_PY, X=0) on Page 0
    LD      A, (M_PY)
    CALL    VDP_SET_ROW_WR

    LD      HL, -512                ; cr = -2.000
    LD      (M_CR), HL
    LD      B, 128                  ; 128 byte pairs = 256 pixels!
.m_col:
    PUSH    BC
    CALL    CALC_MANDEL_PX          ; Returns color 0..15 in A
    ; Pack two identical pixels into 1 SCREEN 5 byte (2x1 crisp pixel!)
    AND     0x0F
    LD      C, A
    RLCA
    RLCA
    RLCA
    RLCA
    OR      C
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY

    LD      HL, (M_CR)
    LD      DE, 6                   ; cr += 6/256 (~0.0234)
    ADD     HL, DE
    LD      (M_CR), HL
    POP     BC
    DJNZ    .m_col

    ; Check if user pressed Q/ESC during fractal draw so exit is always instant!
    CALL    GetC
    OR      A
    JR      Z, .m_next_row
    CP      ESC_KEY_CODE
    JR      Z, .m_abort_exit
    CP      'q'
    JR      Z, .m_abort_exit
    CP      'Q'
    JR      Z, .m_abort_exit
    ; Also allow live 1-4 mute during fractal draw!
    CP      '1'
    JR      NZ, .mc2
    LD      A, 1
    JR      .m_tog
.mc2:
    CP      '2'
    JR      NZ, .mc3
    LD      A, 2
    JR      .m_tog
.mc3:
    CP      '3'
    JR      NZ, .mc4
    LD      A, 4
    JR      .m_tog
.mc4:
    CP      '4'
    JR      NZ, .m_next_row
    LD      A, 8
.m_tog:
    LD      C, A
    LD      A, (CH_MUTE_MASK)
    XOR     C
    LD      (CH_MUTE_MASK), A

.m_next_row:
    LD      HL, (M_CI)
    LD      DE, 4                   ; ci += 4/256 (0.015625)
    ADD     HL, DE
    LD      (M_CI), HL
    LD      A, (M_PY)
    INC     A
    LD      (M_PY), A
    POP     BC
    DEC     B
    JP      NZ, .m_row
    RET

.m_abort_exit:
    POP     BC
    POP     HL                      ; Discard CALL return address
    JP      EXIT_DEMO

; Compute Mandelbrot escape iterations (0..15) for (M_CR, M_CI) in 8.8 signed fixed
; Uses fast 8x8 signed square/multiply (~12 iterations max -> rich color bands!)
CALC_MANDEL_PX:
    LD      HL, 0
    LD      (M_ZR), HL
    LD      (M_ZI), HL
    LD      B, 14                   ; Max 14 iterations -> colors 1..14 (inside = 0)
.mi_lp:
    PUSH    BC
    ; zr2 = (zr * zr) >> 8
    LD      DE, (M_ZR)
    LD      B, D
    LD      C, E
    CALL    MUL_S88                 ; HL = (DE * BC) >> 8
    LD      (M_ZR2), HL

    ; zi2 = (zi * zi) >> 8
    LD      DE, (M_ZI)
    LD      B, D
    LD      C, E
    CALL    MUL_S88
    LD      (M_ZI2), HL

    ; Escape check: zr2 + zi2 >= 4.0 (0x0400)?
    LD      DE, (M_ZR2)
    ADD     HL, DE
    LD      A, H
    CP      4
    JR      NC, .mi_escaped

    ; new_zi = 2 * ((zr * zi) >> 8) + ci
    LD      DE, (M_ZR)
    LD      BC, (M_ZI)
    CALL    MUL_S88
    ADD     HL, HL                  ; * 2
    LD      DE, (M_CI)
    ADD     HL, DE
    LD      (M_ZI), HL

    ; new_zr = zr2 - zi2 + cr
    LD      HL, (M_ZR2)
    LD      DE, (M_ZI2)
    OR      A
    SBC     HL, DE
    LD      DE, (M_CR)
    ADD     HL, DE
    LD      (M_ZR), HL

    POP     BC
    DJNZ    .mi_lp
    XOR     A                       ; Inside Mandelbrot set -> Color 0 (Deep Space Black)
    RET

.mi_escaped:
    POP     BC
    LD      A, 15
    SUB     B                       ; 1..14 vivid palette color!
    RET

; Fast Signed 8.8 Fixed-Point Multiply: HL = (DE * BC) >> 8
; Clamps magnitudes safely for |x| < 4.0 (uses 16x16 unsigned core with sign tracking)
MUL_S88:
    ; Track result sign in A bit 7
    LD      A, D
    XOR     B
    PUSH    AF                      ; Save result sign

    ; DE = abs(DE)
    BIT     7, D
    JR      Z, .de_pos
    XOR     A
    SUB     E
    LD      E, A
    SBC     A, A
    SUB     D
    LD      D, A
.de_pos:
    ; BC = abs(BC)
    BIT     7, B
    JR      Z, .bc_pos
    XOR     A
    SUB     C
    LD      C, A
    SBC     A, A
    SUB     B
    LD      B, A
.bc_pos:
    ; Unsigned 16x16 -> top 24 bits (we need bits 23..8 = HL!)
    ; Since |DE|,|BC| < 1024 (10 bits), DE*BC < 2^20 -> fast 12-bit shift-add!
    ; HL = high word of product, A = low byte (only bits 23..8 kept)
    LD      HL, 0
    LD      A, 12                   ; 12 iterations (values < 4.0 = 0x0400 -> 11 bits!)
.m12_lp:
    SRL     B
    RR      C                       ; LSB of BC -> Carry
    JR      NC, .m12_noadd
    ADD     HL, DE
.m12_noadd:
    SRL     H
    RR      L                       ; Shift accumulator right by 1
    DEC     A
    JR      NZ, .m12_lp
    ; After 12 shifts right, result is (DE*BC) >> 12; wait: we want >> 8!
    ; Multiply HL by 16 (4 shifts left) -> exact >> 8 with 4-bit fractional precision!
    ADD     HL, HL
    ADD     HL, HL
    ADD     HL, HL
    ADD     HL, HL

    POP     AF
    BIT     7, A
    RET     Z
    ; Negate HL
    XOR     A
    SUB     L
    LD      L, A
    SBC     A, A
    SUB     H
    LD      H, A
    RET

; ------------------------------------------------------------------------------
; Alternate Stress-Test Pattern (BG_MODE = 1): Vivid Sine-Interference Plasma!
; ------------------------------------------------------------------------------
DRAW_PLASMA_BG:
    LD      A, 30
    LD      (M_PY), A
    LD      B, 128
.p_row:
    PUSH    BC
    LD      A, (FRAME_TICK)
    OR      A
    JR      Z, .p_no_anim
    XOR     A
    LD      (FRAME_TICK), A
    CALL    STEP_ORBS
    CALL    UPDATE_SPRITE_ATTRS
    CALL    DRAW_VU_METERS
.p_no_anim:
    LD      A, (M_PY)
    CALL    VDP_SET_ROW_WR

    LD      A, (M_PY)
    AND     0x3F
    LD      E, A
    LD      D, 0
    LD      HL, SINE64
    ADD     HL, DE
    LD      A, (HL)
    LD      (P_SY), A

    LD      C, 0
    LD      B, 128
.p_col:
    PUSH    BC
    ; Wave 1: sin(x)
    LD      A, C
    AND     0x3F
    LD      E, A
    LD      D, 0
    LD      HL, SINE64
    ADD     HL, DE
    LD      A, (HL)
    LD      B, A
    ; Wave 2: sin(x + y)
    LD      A, (M_PY)
    ADD     A, C
    AND     0x3F
    LD      E, A
    LD      HL, SINE64
    ADD     HL, DE
    LD      A, (HL)
    ADD     A, B
    LD      B, A
    ; Wave 3: sin(y)
    LD      A, (P_SY)
    ADD     A, B
    RRCA
    RRCA
    AND     0x0F
    OR      A
    JR      NZ, .p_nz
    INC     A
.p_nz:
    LD      E, A
    RLCA
    RLCA
    RLCA
    RLCA
    OR      E
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    POP     BC
    INC     C
    DJNZ    .p_col

    LD      A, (M_PY)
    INC     A
    LD      (M_PY), A
    POP     BC
    DJNZ    .p_row
    RET

; ==============================================================================
; Bouncing 16x16 Mode 2 Hardware Sprites (8 Glowing Multi-Color Orbs)
; ==============================================================================
INIT_ORBS:
    LD      HL, ORB_INIT_DATA
    LD      DE, ORB_TABLE
    LD      BC, NUM_ORBS * 4
    LDIR
    RET

SCATTER_ORBS:
    LD      HL, ORB_TABLE
    LD      B, NUM_ORBS
.sc_lp:
    INC     HL                      ; Skip X
    INC     HL                      ; Skip Y
    LD      A, (HL)                 ; Invert VX
    NEG
    LD      (HL), A
    INC     HL
    LD      A, (HL)                 ; Boost VY upward
    NEG
    OR      0xFE
    LD      (HL), A
    INC     HL
    DJNZ    .sc_lp
    RET

STEP_ORBS:
    LD      HL, ORB_TABLE
    LD      B, NUM_ORBS
.so_lp:
    ; X += VX (bounce 4..236)
    LD      A, (HL)                 ; X
    INC     HL
    LD      D, (HL)                 ; Y
    INC     HL
    LD      E, (HL)                 ; VX
    ADD     A, E
    CP      4
    JR      C, .bx_rev
    CP      236
    JR      C, .bx_ok
.bx_rev:
    LD      A, E
    NEG
    LD      (HL), A                 ; Flip VX
    LD      A, (HL)
    DEC     HL
    DEC     HL
    ADD     A, (HL)
    INC     HL
    INC     HL
.bx_ok:
    DEC     HL
    DEC     HL
    LD      (HL), A                 ; Store X
    INC     HL                      ; -> Y
    INC     HL                      ; -> VX
    INC     HL                      ; -> VY
    LD      E, (HL)                 ; VY
    LD      A, D                    ; Y
    ADD     A, E
    CP      ARENA_TOP + 2
    JR      C, .by_rev
    CP      ARENA_BOT - 2
    JR      C, .by_ok
.by_rev:
    LD      A, E
    NEG
    LD      (HL), A                 ; Flip VY
    ADD     A, D
.by_ok:
    DEC     HL
    DEC     HL
    LD      (HL), A                 ; Store Y
    INC     HL
    INC     HL
    INC     HL
    DJNZ    .so_lp
    RET

UPLOAD_SPRITE_GFX:
    ; 1. Upload 16x16 Glowing Orb Pattern to VRAM 0x07800 (R#6 = 0x0F -> 0x7800)
    LD      A, 1                    ; A16..A14 = 1 (0x4000..0x7FFF)
    LD      HL, 0x3800              ; 0x7800 & 0x3FFF
    CALL    VDP_SET_VRAM_WR
    LD      HL, ORB_PATTERN_16X16
    LD      B, 32
.up_pat:
    LD      A, (HL)
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    INC     HL
    DJNZ    .up_pat

    ; 2. Upload Mode 2 Multi-Color Tables for 8 sprites at VRAM 0x07400
    LD      A, 1
    LD      HL, 0x3400              ; 0x7400 & 0x3FFF
    CALL    VDP_SET_VRAM_WR
    LD      HL, ORB_SPRITE_COLORS
    LD      B, 8
.up_col_s:
    PUSH    BC
    LD      C, (HL)                 ; Base color
    INC     HL
    LD      D, (HL)                 ; Highlight color
    INC     HL
    PUSH    HL
    ; 16 rows per sprite: top highlight, bright core, base color!
    LD      HL, ORB_ROW_SHADE
    LD      B, 16
.up_col_r:
    LD      A, (HL)
    OR      A
    JR      Z, .use_base
    CP      1
    JR      Z, .use_hi
    LD      A, 15                   ; Specular white glint!
    JR      .wr_col
.use_hi:
    LD      A, D
    JR      .wr_col
.use_base:
    LD      A, C
.wr_col:
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    INC     HL
    DJNZ    .up_col_r
    POP     HL
    POP     BC
    DJNZ    .up_col_s
    RET

UPDATE_SPRITE_ATTRS:
    ; Sprite Attribute Table at VRAM 0x07600 (8 sprites * 4 bytes + 0xD8 terminator)
    LD      A, 1
    LD      HL, 0x3600
    CALL    VDP_SET_VRAM_WR
    LD      HL, ORB_TABLE
    LD      B, NUM_ORBS
.usa_lp:
    LD      C, (HL)                 ; X
    INC     HL
    LD      A, (HL)                 ; Y
    DEC     A                       ; V9938 sprite Y is Y-1
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    LD      A, C                    ; X
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    XOR     A                       ; Pattern #0 (16x16 orb)
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    XOR     A                       ; Unused in Mode 2
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    INC     HL                      ; -> VX
    INC     HL                      ; -> VY
    INC     HL                      ; -> next orb
    DJNZ    .usa_lp
    ; End-of-sprite-list marker (Y = 0xD8 in 212-line mode!)
    LD      A, 0xD8
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    RET

; ==============================================================================
; Real-Time 4-Channel YM3812 VU Meter Equalizer Bars (Y = 164..206)
; ==============================================================================
DRAW_VU_METERS:
    ; 4 horizontal meter bars inside the bottom panel:
    ;   Ch 0 (Y=166), Ch 1 (Y=176), Ch 2 (Y=186), Ch 3 (Y=196)
    ;   Bar X = 68..244 (max width 176 px = VU(0..30) * 5 -> 0..150 px)
    LD      IX, CH_VU
    LD      DE, 167                 ; Starting Y
    LD      C, 1                    ; Mute bit mask (1, 2, 4, 8)
    LD      B, 4
.dvu_lp:
    PUSH    BC
    PUSH    DE
    PUSH    IX

    ; Check if channel is muted
    LD      A, (CH_MUTE_MASK)
    AND     C
    JR      NZ, .vu_is_muted

    ; Width = VU * 5 (0..150 px, clamped to 160)
    LD      A, (IX + 0)
    CP      32
    JR      C, .vu_ok
    LD      A, 31
.vu_ok:
    LD      L, A
    ADD     A, A                    ; *2
    ADD     A, A                    ; *4
    ADD     A, L                    ; *5 (0..155)
    AND     0xFE                    ; Even width for fast HMMV
    LD      (VU_W), A
    JR      .vu_draw

.vu_is_muted:
    XOR     A
    LD      (VU_W), A

.vu_draw:
    ; Select bar color per channel (Ch0=Gold 5, Ch1=Cyan 3, Ch2=Magenta 6, Ch3=Green 9)
    LD      A, B
    LD      HL, VU_COLORS - 1
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    LD      A, (HL)                 ; Packed 4bpp color
    LD      (VU_CLR), A

    POP     IX
    POP     DE                      ; DE = Y
    PUSH    DE
    PUSH    IX

    ; Draw lit portion if VU_W > 0
    LD      A, (VU_W)
    OR      A
    JR      Z, .vu_clear_rest
    LD      C, A
    LD      B, 0                    ; BC = VU_W
    LD      HL, 72                  ; DX = 72
    PUSH    DE
    LD      IX, 6                   ; NY = 6 px tall bar
    LD      A, (VU_CLR)
    CALL    VDP_HMMV
    POP     DE

.vu_clear_rest:
    ; Clear remaining bar track to dark navy (Color 1)
    LD      A, (VU_W)
    LD      L, A
    LD      H, 0
    LD      BC, 72
    ADD     HL, BC                  ; DX = 72 + VU_W
    LD      A, (VU_W)
    LD      C, A
    LD      A, 168
    SUB     C                       ; Remaining width = 168 - VU_W
    JR      Z, .vu_done_ch
    LD      C, A
    LD      B, 0
    LD      IX, 6
    LD      A, 0x11                 ; Dark HUD Blue track
    CALL    VDP_HMMV

.vu_done_ch:
    POP     IX
    INC     IX
    POP     DE
    LD      HL, 10
    ADD     HL, DE
    EX      DE, HL                  ; Y += 10
    POP     BC
    SLA     C                       ; Next mute bit (1->2->4->8)
    DJNZ    .dvu_lp
    RET

; ==============================================================================
; V9938 SCREEN 5 + Mode 2 Sprites Setup & Static UI Drawing
; ==============================================================================
INIT_SCREEN5_SPRITES:
    CALL    VDP_WAIT_CE
    LD      C, 0
    LD      A, 0x06                 ; G4 (SCREEN 5), IE1 OFF
    CALL    VDP_Write_Reg
    LD      C, 1
    LD      A, 0x42                 ; Display ON, IE0 OFF, 16x16 sprites!
    CALL    VDP_Write_Reg
    LD      C, 2
    LD      A, 0x1F                 ; Page 0 (0x00000)
    CALL    VDP_Write_Reg
    LD      C, 5
    LD      A, 0xEF                 ; Sprite Attr Table @ 0x07600 (Color @ 0x07400)
    CALL    VDP_Write_Reg
    LD      C, 11
    XOR     A                       ; Sprite Attr A16..A15 = 0
    CALL    VDP_Write_Reg
    LD      C, 6
    LD      A, 0x0F                 ; Sprite Pattern Table @ 0x07800
    CALL    VDP_Write_Reg
    LD      C, 7
    LD      A, 0x00                 ; Border = Color 0 (Deep Space Black)
    CALL    VDP_Write_Reg
    LD      C, 8
    LD      A, 0x28                 ; TP=1 (Color 0 opaque), SPD=0 (Sprites ON!), 64Kx4
    CALL    VDP_Write_Reg
    LD      C, 9
    LD      A, 0x82                 ; 212 lines, PAL 50 Hz
    CALL    VDP_Write_Reg
    LD      C, 23
    XOR     A
    CALL    VDP_Write_Reg

    ; Load rich 16-color fractal + synthwave palette
    LD      C, 16
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    LD      HL, MUSIC_PAL16
    LD      B, 32
.mp_lp:
    LD      A, (HL)
    OUT     (VDP_PAL), A
    CALL    VDP_IO_DELAY
    INC     HL
    DJNZ    .mp_lp
    RET

DRAW_STATIC_UI:
    ; Clear Page 0 (256x212) to Color 0
    LD      HL, 0
    LD      DE, 0
    LD      BC, 256
    LD      IX, 212
    LD      A, 0x00
    CALL    VDP_HMMV

    ; --- Top Banner (Y = 0..27) ---
    LD      HL, 0
    LD      DE, 0
    LD      BC, 256
    LD      IX, 27
    LD      A, 0x11                 ; Deep Space Blue
    CALL    VDP_HMMV

    LD      HL, 0
    LD      DE, 26
    LD      BC, 256
    LD      IX, 2
    LD      A, 0x33                 ; Bright Cyan border
    CALL    VDP_HMMV

    LD      HL, STR_HDR1            ; "IM2 CTC MUSIC + VDP"
    LD      B, 52
    LD      C, 4
    LD      A, 5                    ; Gold
    CALL    DRAW_TEXT_S5

    LD      HL, STR_HDR2            ; "1-4:MUTE +/-:BPM D:DRAW"
    LD      B, 36
    LD      C, 15
    LD      A, 15                   ; White
    CALL    DRAW_TEXT_S5

    ; --- Bottom VU Meter Panel (Y = 160..211) ---
    LD      HL, 0
    LD      DE, 160
    LD      BC, 256
    LD      IX, 2
    LD      A, 0x33                 ; Cyan top divider
    CALL    VDP_HMMV

    LD      HL, 0
    LD      DE, 162
    LD      BC, 256
    LD      IX, 50
    LD      A, 0x22                 ; Panel dark slate
    CALL    VDP_HMMV

    ; Channel Labels (8px pitch)
    LD      HL, STR_CH1             ; "1:LEAD"
    LD      B, 10
    LD      C, 167
    LD      A, 5                    ; Gold
    CALL    DRAW_TEXT_S5

    LD      HL, STR_CH2             ; "2:ARP"
    LD      B, 10
    LD      C, 177
    LD      A, 3                    ; Cyan
    CALL    DRAW_TEXT_S5

    LD      HL, STR_CH3             ; "3:BASS"
    LD      B, 10
    LD      C, 187
    LD      A, 6                    ; Magenta
    CALL    DRAW_TEXT_S5

    LD      HL, STR_CH4             ; "4:DRUM"
    LD      B, 10
    LD      C, 197
    LD      A, 9                    ; Green
    CALL    DRAW_TEXT_S5
    RET

; ==============================================================================
; Compact 5x7 Pixel Font Renderer for SCREEN 5 (Page 0)
; ==============================================================================
DRAW_TEXT_S5:
    LD      (TXT_COLOR), A
    LD      A, B
    LD      (TXT_X), A
    LD      A, C
    LD      (TXT_Y), A
    ; Choose background fill color (1 for top HUD, 2 for bottom panel)
    LD      A, C
    CP      100
    LD      A, 1
    JR      C, .bg_set
    LD      A, 2
.bg_set:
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

; Set VRAM Write Pointer to Page 0, row A, X=0
VDP_SET_ROW_WR:
    LD      H, A
    SRL     H
    LD      L, 0
    RR      L
    LD      A, H
    RLCA
    RLCA
    AND     0x03
    JP      VDP_SET_VRAM_WR

; ==============================================================================
; V9938 10 MHz-Safe Low-Level Helpers (Foreground Exclusive Access)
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
; Data Tables: Palette, Sprites, Sine, OPL2 Patches & 4-Channel Chiptune!
; ==============================================================================

; 16-Color Fractal + UI Palette (RB, G; each 0..7)
MUSIC_PAL16:
    DB 0x00, 0x00   ; 0:  Deep Space Black (Mandelbrot interior)
    DB 0x03, 0x01   ; 1:  Midnight Blue (HUD bg / fractal outer)
    DB 0x13, 0x01   ; 2:  Dark Slate (VU Panel bg)
    DB 0x17, 0x06   ; 3:  Electric Cyan (Borders / Ch2 VU)
    DB 0x05, 0x03   ; 4:  Ocean Blue
    DB 0x71, 0x06   ; 5:  Bright Gold (Header / Ch1 VU)
    DB 0x75, 0x01   ; 6:  Neon Magenta (Ch3 VU)
    DB 0x57, 0x00   ; 7:  Royal Violet
    DB 0x06, 0x05   ; 8:  Turquoise
    DB 0x12, 0x07   ; 9:  Neon Green (Ch4 VU)
    DB 0x70, 0x04   ; 10: Bright Orange
    DB 0x71, 0x01   ; 11: Crimson Red
    DB 0x47, 0x03   ; 12: Lavender
    DB 0x67, 0x06   ; 13: Ice Cyan
    DB 0x74, 0x07   ; 14: Bright Yellow
    DB 0x77, 0x07   ; 15: Pure White (Text & Orb specular highlight)

; VU Meter colors indexed by B = 4..1 (reverse order: Ch3=9, Ch2=6, Ch1=3, Ch0=5)
VU_COLORS:
    DB 0x99, 0x66, 0x33, 0x55

; 16x16 Glowing Orb Sprite Pattern (MSX2 4-quadrant 8x8 layout: TL, BL, TR, BR)
ORB_PATTERN_16X16:
    ; Left-Top (8 rows)
    DB 0x03, 0x0F, 0x1F, 0x3F, 0x7F, 0x7F, 0xFF, 0xFF
    ; Left-Bottom (8 rows)
    DB 0xFF, 0xFF, 0x7F, 0x7F, 0x3F, 0x1F, 0x0F, 0x03
    ; Right-Top (8 rows)
    DB 0xC0, 0xF0, 0xF8, 0xFC, 0xFE, 0xFE, 0xFF, 0xFF
    ; Right-Bottom (8 rows)
    DB 0xFF, 0xFF, 0xFE, 0xFE, 0xFC, 0xF8, 0xF0, 0xC0

; Vertical shading profile for 16-row Mode 2 orb (0=base, 1=highlight, 2=white glint)
ORB_ROW_SHADE:
    DB 0, 1, 2, 2, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0

; 8 Orb Color Pairs (Base, Highlight)
ORB_SPRITE_COLORS:
    DB 11, 10   ; Red / Orange
    DB  4,  3   ; Blue / Cyan
    DB  9, 14   ; Green / Yellow
    DB  6, 12   ; Magenta / Lavender
    DB 10, 14   ; Orange / Yellow
    DB  7, 13   ; Violet / Ice
    DB  8,  3   ; Teal / Cyan
    DB  5, 14   ; Gold / Yellow

; Initial 8 Orb Positions & Velocities (X, Y, VX, VY)
ORB_INIT_DATA:
    DB  24,  48,  2,  1
    DB  64,  90, -2,  2
    DB 112,  52,  1, -2
    DB 160, 110, -1, -1
    DB 200,  64, -2,  1
    DB  44, 120,  2, -1
    DB 140,  76,  1,  2
    DB 216, 104, -1, -2

; 64-entry Quarter/Full Sine Table (0..31) for Plasma Stress-Test
SINE64:
    DB 16,18,19,21,22,24,25,26,28,29,30,30,31,31,31,31
    DB 31,31,31,30,30,29,28,26,25,24,22,21,19,18,16,14
    DB 13,11,10, 8, 7, 6, 4, 3, 2, 2, 1, 1, 1, 1, 1, 1
    DB  1, 2, 2, 3, 4, 6, 7, 8,10,11,13,14,16,16,16,16

; Standard 12-TET OPL2 F-Numbers @ 3.579545 MHz (C..B)
OPL2_FNUMS:
    DW 343, 363, 385, 408, 432, 458, 485, 514, 544, 577, 611, 647

; Note Constants: (block << 4) | note_index
N_C2 EQU 0x20
N_D2 EQU 0x22
N_E2 EQU 0x24
N_F2 EQU 0x25
N_G2 EQU 0x27
N_A2 EQU 0x29
N_B2 EQU 0x2B

N_C3 EQU 0x30
N_D3 EQU 0x32
N_E3 EQU 0x34
N_F3 EQU 0x35
N_G3 EQU 0x37
N_A3 EQU 0x39
N_B3 EQU 0x3B

N_C4 EQU 0x40
N_D4 EQU 0x42
N_E4 EQU 0x44
N_F4 EQU 0x45
N_G4 EQU 0x47
N_A4 EQU 0x49
N_B4 EQU 0x4B

N_C5 EQU 0x50
N_D5 EQU 0x52
N_E5 EQU 0x54
N_G5 EQU 0x57
N_A5 EQU 0x59

; 4-Channel YM3812 FM Instrument Patches (reg, val pairs; 0 = end)
YM_PATCH_DATA:
    ; Ch 0: Bright Synth Lead (Mod=0x00, Car=0x03)
    DB 0x20, 0x21,  0x40, 0x16,  0x60, 0xF2,  0x80, 0x35,  0xE0, 0x00
    DB 0x23, 0x21,  0x43, 0x04,  0x63, 0xF2,  0x83, 0x26,  0xE3, 0x01
    DB 0xC0, 0x0A                   ; FB=5, Algo=0 (FM)

    ; Ch 1: Sparkling FM Bell Arpeggio (Mod=0x01, Car=0x04)
    DB 0x21, 0x02,  0x41, 0x1A,  0x61, 0xF4,  0x81, 0x66,  0xE1, 0x00
    DB 0x24, 0x01,  0x44, 0x0A,  0x64, 0xF3,  0x84, 0x46,  0xE4, 0x00
    DB 0xC1, 0x04                   ; FB=2, Algo=0

    ; Ch 2: Punchy FM Synth Bass (Mod=0x02, Car=0x05)
    DB 0x22, 0x01,  0x42, 0x12,  0x62, 0xF3,  0x82, 0x57,  0xE2, 0x01
    DB 0x25, 0x01,  0x45, 0x05,  0x65, 0xF2,  0x85, 0x47,  0xE5, 0x00
    DB 0xC2, 0x0C                   ; FB=6, Algo=0

    ; Ch 3: FM Percussion (Mod=0x08, Car=0x0B)
    DB 0x28, 0x0F,  0x48, 0x00,  0x68, 0xF8,  0x88, 0xFA,  0xE8, 0x02
    DB 0x2B, 0x01,  0x4B, 0x04,  0x6B, 0xF7,  0x8B, 0xF8,  0xEB, 0x00
    DB 0xC3, 0x0E                   ; FB=7 (max noise-like FM!), Algo=0
    DB 0x00

; ==============================================================================
; 64-Step Catchy Retro Synthwave Chiptune (Am - F - C - G, 4 bars @ 16th notes)
; ==============================================================================
PAT_LEAD:
    ; Bar 1 (Am)
    DB N_A4, 0, N_C5, 0, N_E5, 0, N_D5, N_C5,  N_A4, 0, N_G4, 0, N_A4, 0, 0xFF, 0
    ; Bar 2 (F)
    DB N_F4, 0, N_A4, 0, N_C5, 0, N_D5, N_C5,  N_A4, 0, N_F4, 0, N_G4, 0, N_A4, 0
    ; Bar 3 (C)
    DB N_C5, 0, N_E5, 0, N_G5, 0, N_E5, N_D5,  N_C5, 0, N_G4, 0, N_C5, 0, N_D5, 0
    ; Bar 4 (G)
    DB N_D5, 0, N_B4, 0, N_G4, 0, N_A4, N_B4,  N_D5, 0, N_B4, 0, N_G4, 0, 0xFF, 0

PAT_ARP:
    ; Bar 1 (Am: A3-C4-E4-A4)
    DB N_A3, N_C4, N_E4, N_A4,  N_E4, N_C4, N_A3, N_C4,  N_A3, N_C4, N_E4, N_A4,  N_E4, N_C4, N_E4, N_C4
    ; Bar 2 (F: F3-A3-C4-F4)
    DB N_F3, N_A3, N_C4, N_F4,  N_C4, N_A3, N_F3, N_A3,  N_F3, N_A3, N_C4, N_F4,  N_C4, N_A3, N_C4, N_A3
    ; Bar 3 (C: C4-E4-G4-C5)
    DB N_C4, N_E4, N_G4, N_C5,  N_G4, N_E4, N_C4, N_E4,  N_C4, N_E4, N_G4, N_C5,  N_G4, N_E4, N_G4, N_E4
    ; Bar 4 (G: G3-B3-D4-G4)
    DB N_G3, N_B3, N_D4, N_G4,  N_D4, N_B3, N_G3, N_B3,  N_G3, N_B3, N_D4, N_G4,  N_D4, N_B3, N_D4, N_B3

PAT_BASS:
    ; Bar 1 (Am driving octave bass)
    DB N_A2, 0, N_A3, 0, N_A2, 0, N_A3, 0,  N_A2, 0, N_A3, 0, N_A2, N_G2, N_A2, 0
    ; Bar 2 (F)
    DB N_F2, 0, N_F3, 0, N_F2, 0, N_F3, 0,  N_F2, 0, N_F3, 0, N_F2, N_E2, N_F2, 0
    ; Bar 3 (C)
    DB N_C2, 0, N_C3, 0, N_C2, 0, N_C3, 0,  N_C2, 0, N_C3, 0, N_C2, N_B2, N_C3, 0
    ; Bar 4 (G)
    DB N_G2, 0, N_G3, 0, N_G2, 0, N_G3, 0,  N_G2, 0, N_G3, 0, N_G2, N_A2, N_B2, 0

PAT_DRUM:
    ; 1=Kick, 2=Snare, 3=Hi-Hat
    DB 1, 0, 3, 0, 2, 0, 3, 1,  1, 0, 3, 0, 2, 0, 3, 3
    DB 1, 0, 3, 0, 2, 0, 3, 1,  1, 0, 3, 0, 2, 0, 3, 2
    DB 1, 0, 3, 0, 2, 0, 3, 1,  1, 0, 3, 0, 2, 0, 3, 3
    DB 1, 0, 3, 0, 2, 0, 3, 1,  1, 1, 2, 0, 2, 3, 2, 2

; UI Strings
STR_HDR1:       DB "IM2 CTC MUSIC + VDP", 0
STR_HDR2:       DB "1-4:MUTE +/-:BPM D:DRAW", 0
STR_CH1:        DB "1:LEAD", 0
STR_CH2:        DB "2:ARP", 0
STR_CH3:        DB "3:BASS", 0
STR_CH4:        DB "4:DRUM", 0

; Compact 5x7 Pixel Font
FONT_5X7_TABLE:
    DB '1', 0x20, 0x60, 0x20, 0x20, 0x20, 0x20, 0x70
    DB '2', 0x70, 0x88, 0x08, 0x10, 0x20, 0x40, 0xF8
    DB '3', 0x70, 0x88, 0x08, 0x30, 0x08, 0x88, 0x70
    DB '4', 0x10, 0x30, 0x50, 0x90, 0xF8, 0x10, 0x10
    DB 'A', 0x70, 0x88, 0x88, 0xF8, 0x88, 0x88, 0x88
    DB 'B', 0xF0, 0x88, 0x88, 0xF0, 0x88, 0x88, 0xF0
    DB 'C', 0x70, 0x88, 0x80, 0x80, 0x80, 0x88, 0x70
    DB 'D', 0xF0, 0x88, 0x88, 0x88, 0x88, 0x88, 0xF0
    DB 'E', 0xF8, 0x80, 0x80, 0xF0, 0x80, 0x80, 0xF8
    DB 'I', 0x70, 0x20, 0x20, 0x20, 0x20, 0x20, 0x70
    DB 'L', 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0xF8
    DB 'M', 0x88, 0xD8, 0xA8, 0xA8, 0x88, 0x88, 0x88
    DB 'P', 0xF0, 0x88, 0x88, 0xF0, 0x80, 0x80, 0x80
    DB 'R', 0xF0, 0x88, 0x88, 0xF0, 0xA0, 0x90, 0x88
    DB 'S', 0x78, 0x80, 0x80, 0x70, 0x08, 0x08, 0xF0
    DB 'T', 0xF8, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20
    DB 'U', 0x88, 0x88, 0x88, 0x88, 0x88, 0x88, 0x70
    DB 'V', 0x88, 0x88, 0x88, 0x88, 0x50, 0x50, 0x20
    DB 'W', 0x88, 0x88, 0x88, 0xA8, 0xA8, 0xD8, 0x88
    DB ':', 0x00, 0x20, 0x20, 0x00, 0x20, 0x20, 0x00
    DB '+', 0x00, 0x20, 0x20, 0xF8, 0x20, 0x20, 0x00
    DB '-', 0x00, 0x00, 0x00, 0xF8, 0x00, 0x00, 0x00
    DB '/', 0x08, 0x08, 0x10, 0x20, 0x40, 0x80, 0x80
    DB 0

; ==============================================================================
; Variables
; ==============================================================================
SAVED_STDIO:        DB 0
TICK_DIV:           DB 0
STEP_TIMER:         DB 0
STEP_SPEED:         DB 7
SONG_STEP:          DB 0
CH_MUTE_MASK:       DB 0
CH_VU:              DB 0, 0, 0, 0
FRAME_TICK:         DB 0
BG_MODE:            DB 0

VU_W:               DB 0
VU_CLR:             DB 0

M_CR:               DW 0
M_CI:               DW 0
M_ZR:               DW 0
M_ZI:               DW 0
M_ZR2:              DW 0
M_ZI2:              DW 0
M_PY:               DB 0
P_SY:               DB 0

TXT_COLOR:          DB 15
TXT_BG:             DB 1
TXT_X:              DB 0
TXT_Y:              DB 0
CUR_ROW_Y:          DB 0
CUR_ROW_BITS:       DB 0

ORB_TABLE:          DS NUM_ORBS * 4

; ==============================================================================
; 256-Byte Aligned Z80 IM 2 Vector Table
; ==============================================================================
    ALIGN   256
IM2_VEC_TABLE:
    DW      ISR_CTC_MUSIC           ; +0x00: CTC Ch 0 (200 Hz -> 50 Hz music!)
    DUP     127
    DW      ISR_DUMMY_RETI          ; Safety fallback for any unused vector
    EDUP
