; ==============================================================================
; irq_vdp.asm - Yamaha V9938 IM 1 VBlank + Scanline (R#19) Raster Interrupt Demo
; Exercises BOTH V9938 hardware interrupts on MainBoard v2 via Monitor v2 IM 1:
;   - VBlank Interrupt (R#1 IE0, S#0 bit 7): resets top HUD & wakes main loop
;   - Horizontal Line Interrupt (R#0 IE1, R#19, S#1 bit 0):
;       * Split #1 (Y=31): HBlank-synced R#23 scroll into seamless 32x32 grid
;       * 9 chained R#19 interrupts: HBlank-synced glowing Copper Rainbow Bar
;       * Split #2 (Y=176): HBlank-synced R#23=40 jump to fixed bottom footer
;         + disables IE1 until VBlank (zero spurious blanking H-Ints!)
;
; Single-Page (Page 0, R#2=0x1F constant ? NO mid-frame R#2 page switching!):
;   VRAM Y =   0.. 31 : Fixed Top HUD      (screen Y =   0.. 31, R#23 = 0)
;   VRAM Y =  32..215 : 32x32 Neon Grid    (screen Y =  32..175, R#23 = 0..31)
;   VRAM Y = 216..251 : Fixed Bottom HUD   (screen Y = 176..211, R#23 = 40)
;
; Controls (Keyboard or Serial):
;   SPACE       : Pause / Resume motion
;   UP / '+'    : Scroll faster / reverse up
;   DOWN / '-'  : Scroll slower / reverse down
;   Q / ESC     : Cleanly disable V9938 IRQs and return to Monitor v2
;
; Links against Monitor v2 ROM Jump Table (0x3E00) via jumpTable.inc
; Assembler: sjasmplus
; ==============================================================================

    ORG     0x4000
    JP      IRQ_VDP_MAIN

    INCLUDE "../monitorv2/memoryMapv2.inc"
    INCLUDE "../jumpTable.inc"

; ------------------------------------------------------------------------------
; V9938 I/O Ports & Constants
; ------------------------------------------------------------------------------
VDP_DATA            EQU 0x40        ; VRAM Read/Write
VDP_CTRL            EQU 0x41        ; Register/Address Write, Status Read
VDP_PAL             EQU 0x42        ; Palette Data Write (R/B, then G)
VDP_IREG            EQU 0x43        ; Indirect Register Write (via R#17)

MMU_ROM_SELECT      EQU 0x00
MMU_RAM_SELECT      EQU 0x80

STREAM_OUT_VDP      EQU 0x02
STREAM_IN_SERIAL    EQU 0x10
STREAM_IN_KEYBOARD  EQU 0x20

UP_KEY_CODE         EQU 0x11
DOWN_KEY_CODE       EQU 0x13
ESC_KEY_CODE        EQU 0x1B

; Split-screen scanline coordinates (Single-Page R#23-only architecture)
SPLIT_TOP_Y         EQU 31          ; End of static top header -> scrolling grid
SPLIT_BOT_Y         EQU 176         ; End of scrolling middle -> fixed footer
BOT_FOOTER_R23      EQU 40          ; 176 + 40 = 216 (VRAM Y=216..251)
COPPER_MIN_Y        EQU 44          ; Highest top scanline of copper bar
COPPER_MAX_Y        EQU 132         ; Lowest top scanline (132+36 = 168 < 176)

; Monitor v2 ROM Jump Table Calls
GetC                EQU JT_GetC
VDP_Clear_Screen    EQU JT_VDP_Clear_Screen
MMU_SetPage2        EQU JT_MMU_SetPage2

; ------------------------------------------------------------------------------
; Main Entry Point
; ------------------------------------------------------------------------------
IRQ_VDP_MAIN:
    DI

    ; Save STDIO config and enable keyboard + serial for interactive controls
    LD      A, (STDIO_STREAM_SELECT)
    LD      (SAVED_STDIO), A
    LD      A, STREAM_OUT_VDP | STREAM_IN_KEYBOARD | STREAM_IN_SERIAL
    LD      (STDIO_STREAM_SELECT), A
    XOR     A
    LD      (STDIO_DEAD_KEY), A

    ; Save Monitor v2's default IM 1 INTERRUPT_VECTOR
    LD      HL, (INTERRUPT_VECTOR)
    LD      (SAVED_IRQ_VEC), HL

    ; Initialize animation variables
    XOR     A
    LD      (VBLANK_FLAG), A
    LD      (RASTER_STEP), A
    LD      (PAUSED_FLAG), A
    LD      (SCROLL_Y), A
    LD      (CUR_SCROLL_Y), A
    LD      A, 1
    LD      (SCROLL_SPEED), A       ; Default: scroll +1 px/frame
    LD      A, COPPER_MIN_Y + 20
    LD      (COPPER_Y), A
    LD      (CUR_COPPER_Y), A
    LD      A, 1
    LD      (COPPER_DIR), A         ; Moving downward (+1)

    ; 1. Initialize V9938 SCREEN 5 (G4 256x212, 16 colors, PAL 50Hz, Page 0)
    CALL    INIT_SCREEN5

    ; 2. Draw all three zones onto Page 0 (Top HUD 0..31, Grid 32..215, Footer 216..251)
    CALL    DRAW_PAGE0_SCENE

    ; 3. Install our V9938 IM 1 ISR at INTERRUPT_VECTOR (0xC000)
    LD      HL, VDP_IM1_ISR
    LD      (INTERRUPT_VECTOR), HL
    IM      1

    ; 4. Wait for VBlank so Frame 0 starts cleanly, then clear S#0 & S#1 flags
    CALL    VDP_WAIT_VBLANK
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)           ; Clear S#0 F flag
    LD      C, 15
    LD      A, 1
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)           ; Clear S#1 FH flag (and leave R#15 = 1!)

    ; 5. Arm initial R#19 = SPLIT_TOP_Y and enable BOTH IE1 (R#0) & IE0 (R#1)!
    LD      C, 19
    LD      A, SPLIT_TOP_Y
    CALL    VDP_Write_Reg
    LD      C, 0
    LD      A, 0x16                 ; G4 (M4=1, M5=1) + IE1=1 (H-Int ON!)
    CALL    VDP_Write_Reg
    LD      C, 1
    LD      A, 0x60                 ; BL=1 (Display ON) + IE0=1 (VBlank ON!)
    CALL    VDP_Write_Reg

; ------------------------------------------------------------------------------
; Main Loop (HALT-synced to VBlank!)
; NOTE: Monitor v2's 0x0038 handler executes LD HL,(INTERRUPT_VECTOR) / JP (HL),
; which clobbers HL on IRQ entry. Keeping EI active ONLY during HALT guarantees:
;   1. HL is never clobbered in main-loop code
;   2. Zero scanline jitter (exact HALT wake-up latency on every R#19 IRQ)
; ------------------------------------------------------------------------------
MAIN_LOOP:
.wait_vblank:
    EI
    HALT                            ; Sleeps until next H-Int or VBlank IRQ
    DI
    LD      A, (VBLANK_FLAG)
    OR      A
    JR      Z, .wait_vblank
    XOR     A
    LD      (VBLANK_FLAG), A

    ; --- Now safely inside VBlank (with DI, ~6.4 ms available!) ---

    ; Update motion if not paused
    LD      A, (PAUSED_FLAG)
    OR      A
    JR      NZ, .latch_vars

    ; Update vertical scroll position (seamless 32-line tile period: 0..31)
    LD      A, (SCROLL_SPEED)
    LD      B, A
    LD      A, (SCROLL_Y)
    ADD     A, B
    AND     0x1F
    LD      (SCROLL_Y), A

    ; Bounce copper bar smoothly between COPPER_MIN_Y and COPPER_MAX_Y
    LD      A, (COPPER_DIR)
    LD      B, A
    LD      A, (COPPER_Y)
    ADD     A, B
    CP      COPPER_MIN_Y
    JR      NC, .chk_max
    LD      A, COPPER_MIN_Y
    LD      (COPPER_Y), A
    LD      A, 1
    LD      (COPPER_DIR), A
    JR      .latch_vars
.chk_max:
    CP      COPPER_MAX_Y + 1
    JR      C, .store_cy
    LD      A, COPPER_MAX_Y
    LD      (COPPER_Y), A
    LD      A, 0xFF                 ; -1
    LD      (COPPER_DIR), A
    JR      .latch_vars
.store_cy:
    LD      (COPPER_Y), A

.latch_vars:
    ; Latch frame coordinates for the upcoming active display's H-Ints
    LD      A, (SCROLL_Y)
    LD      (CUR_SCROLL_Y), A
    LD      A, (COPPER_Y)
    LD      (CUR_COPPER_Y), A

    ; Check non-blocking keyboard / serial input
    CALL    GetC
    OR      A
    JR      Z, MAIN_LOOP

    CP      ESC_KEY_CODE
    JR      Z, EXIT_DEMO
    CP      'q'
    JR      Z, EXIT_DEMO
    CP      'Q'
    JR      Z, EXIT_DEMO

    CP      ' '
    JR      NZ, .chk_up
    LD      A, (PAUSED_FLAG)
    XOR     1
    LD      (PAUSED_FLAG), A
    JR      MAIN_LOOP

.chk_up:
    CP      UP_KEY_CODE
    JR      Z, .speed_up
    CP      '+'
    JR      Z, .speed_up
    CP      '='
    JR      Z, .speed_up
    CP      DOWN_KEY_CODE
    JR      Z, .speed_dn
    CP      '-'
    JR      Z, .speed_dn
    JP      MAIN_LOOP

.speed_up:
    LD      A, (SCROLL_SPEED)
    INC     A
    CP      5
    JP      Z, MAIN_LOOP
    LD      (SCROLL_SPEED), A
    JP      MAIN_LOOP

.speed_dn:
    LD      A, (SCROLL_SPEED)
    DEC     A
    CP      0xFB                    ; -5
    JP      Z, MAIN_LOOP
    LD      (SCROLL_SPEED), A
    JP      MAIN_LOOP

; ------------------------------------------------------------------------------
; Clean Exit back to Monitor v2 Text 2 Mode
; ------------------------------------------------------------------------------
EXIT_DEMO:
    DI

    ; Disable BOTH V9938 interrupts (IE1=0, IE0=0)
    LD      C, 0
    LD      A, 0x06
    CALL    VDP_Write_Reg
    LD      C, 1
    LD      A, 0x40
    CALL    VDP_Write_Reg

    ; Clear any latched S#1 and S#0 flags
    LD      C, 15
    LD      A, 1
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)

    ; Restore Monitor v2's original IM 1 INTERRUPT_VECTOR
    LD      HL, (SAVED_IRQ_VEC)
    LD      (INTERRUPT_VECTOR), HL

    ; Reset VDP scroll, page, and status pointer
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

    ; Restore Monitor v2 Text 2 Mode + Both Fonts via ROM Bank 1 @ 0x8000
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
; V9938 IM 1 Interrupt Service Routine (Handles BOTH H-Int S#1 and VBlank S#0)
; - R#2 stays 0x1F permanently (NO mid-frame page switching!)
; - R#15 is kept at 1 (S#1) during active display for 1-instruction H-Int check
; - Every palette & R#23 split is locked to TRUE hardware HBlank (S#2 bit 5 HR)
; - IE1 is disabled from Step 10 (Y=176) until VBlank (Y=212) -> zero stray IRQs
; ==============================================================================
VDP_IM1_ISR:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL

    ; 1. Fast H-Int check: R#15 is kept at 1 (S#1), so 1 IN reads & clears FH!
    IN      A, (VDP_CTRL)
    BIT     0, A
    JR      NZ, .handle_hint

    ; 2. Not H-Int -> Select S#0 (R#15 = 0) and check VBlank flag (bit 7 = F)
    XOR     A
    LD      C, 15
    CALL    ISR_Write_Reg
    IN      A, (VDP_CTRL)           ; Reading S#0 clears F!
    BIT     7, A
    JP      Z, .restore_s1_done

    ; --- VBlank Handler (beam at Y=212) ---
    ; Reset R#23 = 0 for Fixed Top HUD and arm first split at SPLIT_TOP_Y (31)
    XOR     A
    LD      C, 23
    CALL    ISR_Write_Reg
    LD      A, SPLIT_TOP_Y
    LD      C, 19
    CALL    ISR_Write_Reg

    ; Set Color 0 = Deep HUD Navy (R=0, G=0, B=2 -> RB=0x02, G=0x00)
    XOR     A
    LD      C, 16
    CALL    ISR_Write_Reg
    LD      A, 0x02
    OUT     (VDP_PAL), A
    CALL    ISR_PAL_DELAY
    XOR     A
    OUT     (VDP_PAL), A
    CALL    ISR_PAL_DELAY

    ; Clear any stale S#1 FH flag before re-enabling IE1!
    LD      A, 1
    LD      C, 15
    CALL    ISR_Write_Reg
    IN      A, (VDP_CTRL)           ; Clears any stale FH!
    CALL    ISR_REG_DELAY

    ; Re-enable Horizontal Line Interrupts (IE1 = 1) for the new frame
    LD      A, 0x16
    LD      C, 0
    CALL    ISR_Write_Reg

    XOR     A
    LD      (RASTER_STEP), A
    LD      A, 1
    LD      (VBLANK_FLAG), A
    JP      .isr_done               ; R#15 is already 1!

; --- Horizontal Line Interrupt Handler (R#19 matched!) ---
.handle_hint:
    LD      A, (RASTER_STEP)
    OR      A
    JR      Z, .step0_top_split
    CP      10
    JP      Z, .step10_bot_split
    JP      NC, .isr_done           ; Step >= 11: nothing to do (R#15 already 1!)

    ; --- Steps 1..9: Copper Bar Color Bands (HBlank-Synced!) ---
    DEC     A                       ; 0..8
    ADD     A, A                    ; *2 bytes per palette entry
    LD      E, A
    LD      D, 0
    LD      HL, COPPER_PAL
    ADD     HL, DE
    LD      E, (HL)                 ; RB byte
    INC     HL
    LD      D, (HL)                 ; G byte

    ; Pre-select Palette Index 0 (R#16 = 0) BEFORE HBlank wait
    XOR     A
    LD      C, 16
    CALL    ISR_Write_Reg

    ; Lock onto rising edge of V9938 hardware HBlank (S#2 bit 5 = HR)
    CALL    ISR_WAIT_HBLANK

    ; Write BOTH palette bytes squarely inside the 15.8 us HBlank window!
    LD      A, E
    OUT     (VDP_PAL), A
    CALL    ISR_PAL_DELAY
    LD      A, D
    OUT     (VDP_PAL), A
    CALL    ISR_PAL_DELAY

    ; Advance RASTER_STEP and compute next R#19
    LD      A, (RASTER_STEP)
    INC     A
    LD      (RASTER_STEP), A
    CP      10
    JR      Z, .arm_bot_split

    ; Next copper band: Y = CUR_COPPER_Y + (step - 1) * 4
    DEC     A                       ; 1..8
    ADD     A, A                    ; *2
    ADD     A, A                    ; *4
    LD      B, A
    LD      A, (CUR_COPPER_Y)
    ADD     A, B
    LD      B, A
    LD      A, (CUR_SCROLL_Y)
    ADD     A, B                    ; R#19 = (screen_Y + R#23) & 0xFF
    LD      C, 19
    CALL    ISR_Write_Reg
    JR      .restore_s1_done

.arm_bot_split:
    LD      A, (CUR_SCROLL_Y)
    ADD     A, SPLIT_BOT_Y          ; R#19 = (176 + R#23) & 0xFF
    LD      C, 19
    CALL    ISR_Write_Reg
    JR      .restore_s1_done

    ; --- Step 0 (Y = 31): HBlank-synced R#23 scroll into Middle Grid ---
.step0_top_split:
    ; Pre-arm first copper line R#19 & palette index 0 BEFORE HBlank
    LD      A, (CUR_SCROLL_Y)
    LD      B, A
    LD      A, (CUR_COPPER_Y)
    ADD     A, B
    LD      C, 19
    CALL    ISR_Write_Reg
    XOR     A
    LD      C, 16
    CALL    ISR_Write_Reg

    ; Wait for hardware HBlank so R#23 & Color 0 switch cleanly off-screen!
    CALL    ISR_WAIT_HBLANK

    LD      A, (CUR_SCROLL_Y)       ; Apply smooth vertical scroll (0..31)
    LD      C, 23
    CALL    ISR_Write_Reg
    XOR     A                       ; Color 0 = Space Black (RB=0, G=0)
    OUT     (VDP_PAL), A
    CALL    ISR_PAL_DELAY
    XOR     A
    OUT     (VDP_PAL), A
    CALL    ISR_PAL_DELAY

    LD      A, 1
    LD      (RASTER_STEP), A
    JR      .restore_s1_done

    ; --- Step 10 (Y = 176): HBlank-synced jump to Fixed Bottom Footer (R#23=40) ---
.step10_bot_split:
    ; Disable IE1 immediately -> ZERO further H-Ints until VBlank re-enables IE1!
    LD      A, 0x06                 ; G4 (M4=1, M5=1), IE1 = 0!
    LD      C, 0
    CALL    ISR_Write_Reg
    XOR     A
    LD      C, 16
    CALL    ISR_Write_Reg

    ; Wait for hardware HBlank so R#23=40 & Color 0 switch cleanly off-screen!
    CALL    ISR_WAIT_HBLANK

    LD      A, BOT_FOOTER_R23       ; R#23 = 40 -> screen Y=176..211 maps to VRAM 216..251!
    LD      C, 23
    CALL    ISR_Write_Reg
    LD      A, 0x02                 ; Color 0 = Deep HUD Navy (RB=0x02, G=0x00)
    OUT     (VDP_PAL), A
    CALL    ISR_PAL_DELAY
    XOR     A
    OUT     (VDP_PAL), A
    CALL    ISR_PAL_DELAY

    LD      A, 11
    LD      (RASTER_STEP), A

.restore_s1_done:
    ; Keep R#15 = 1 (S#1) selected for 1-instruction H-Int check
    LD      A, 1
    LD      C, 15
    CALL    ISR_Write_Reg

.isr_done:
    POP     HL
    POP     DE
    POP     BC
    POP     AF
    EI
    RETI

; Proven 10 MHz-safe register delay (~7.5 us between VDP_CTRL writes)
ISR_REG_DELAY:
    PUSH    BC
    LD      B, 3
.ird:
    DJNZ    .ird
    POP     BC
    RET

; Tight HBlank palette-pair delay (~4.6 us > 2x V9938 2.0 us palette spec)
ISR_PAL_DELAY:
    NOP
    NOP
    RET

; 10 MHz-safe ISR VDP register write: C = reg, A = val
ISR_Write_Reg:
    OUT     (VDP_CTRL), A
    CALL    ISR_REG_DELAY
    LD      A, C
    OR      0x80
    OUT     (VDP_CTRL), A
    CALL    ISR_REG_DELAY
    RET

; Wait for the rising edge (0 -> 1) of V9938 Horizontal Blanking (S#2 bit 5 = HR)
; Bounded by B=64 so it can never hang. Leaves R#15 = 2 on exit.
ISR_WAIT_HBLANK:
    LD      A, 2
    LD      C, 15
    CALL    ISR_Write_Reg
    LD      B, 64
.whb_wait0:
    IN      A, (VDP_CTRL)           ; Read S#2 (~4.5 us/iter @ 10 MHz)
    BIT     5, A                    ; Wait until HR == 0 (in active display)
    JR      Z, .whb_wait1_init
    NOP
    NOP
    DJNZ    .whb_wait0
    RET
.whb_wait1_init:
    LD      B, 64
.whb_wait1:
    IN      A, (VDP_CTRL)           ; Read S#2 (~4.5 us/iter @ 10 MHz)
    BIT     5, A                    ; Catch HR 0 -> 1 rising edge (HBlank start!)
    RET     NZ
    NOP
    NOP
    DJNZ    .whb_wait1
    RET

; ==============================================================================
; V9938 SCREEN 5 Initialization & Single-Page Scene Drawing (Run once before EI)
; ==============================================================================
INIT_SCREEN5:
    CALL    VDP_WAIT_CE
    LD      C, 0
    LD      A, 0x06                 ; G4 (SCREEN 5), IE1 OFF for now
    CALL    VDP_Write_Reg
    LD      C, 1
    LD      A, 0x40                 ; Display ON, IE0 OFF for now
    CALL    VDP_Write_Reg
    LD      C, 2
    LD      A, 0x1F                 ; Page 0 (0x00000) ? FIXED FOREVER!
    CALL    VDP_Write_Reg
    LD      C, 7
    LD      A, 0x00                 ; Border = Color 0 (shows copper bar too!)
    CALL    VDP_Write_Reg
    LD      C, 8
    LD      A, 0x2A                 ; TP=1 (Color 0 opaque), Sprites OFF, 64Kx4
    CALL    VDP_Write_Reg
    LD      C, 9
    LD      A, 0x82                 ; 212 lines, PAL 50 Hz
    CALL    VDP_Write_Reg
    LD      C, 23
    XOR     A                       ; Vertical scroll = 0
    CALL    VDP_Write_Reg

    ; Load 16-color palette
    LD      C, 16
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    LD      HL, DEMO_PAL16
    LD      B, 32
.pal_lp:
    LD      A, (HL)
    OUT     (VDP_PAL), A
    CALL    VDP_IO_DELAY
    INC     HL
    DJNZ    .pal_lp
    RET

; ------------------------------------------------------------------------------
; Draw Complete Single-Page Scene onto Page 0 (Y = 0..255):
;   Y =   0.. 31 : Fixed Top HUD
;   Y =  32..215 : Seamless 32x32 Synthwave Grid (Color 0 background -> copper!)
;   Y = 216..251 : Fixed Bottom Footer (mapped to screen Y=176..211 via R#23=40)
; ------------------------------------------------------------------------------
DRAW_PAGE0_SCENE:
    ; Clear entire Page 0 (256x256) to Color 0
    LD      HL, 0
    LD      DE, 0
    LD      BC, 256
    LD      IX, 256
    LD      A, 0x00
    CALL    VDP_HMMV

    ; ==================== ZONE 1: Top HUD (Y = 0..31) ====================
    LD      HL, 4
    LD      DE, 1
    LD      BC, 248
    LD      IX, 28
    LD      A, 0x11                 ; Color 1 (Deep Space Blue)
    CALL    VDP_HMMV

    LD      HL, 4
    LD      DE, 1
    LD      BC, 248
    LD      IX, 2
    LD      A, 0x33                 ; Color 3 (Bright Cyan)
    CALL    VDP_HMMV

    LD      HL, 4
    LD      DE, 27
    LD      BC, 248
    LD      IX, 2
    LD      A, 0x33
    CALL    VDP_HMMV

    ; Gold accent divider at Y=30 (right above the top raster split!)
    LD      HL, 0
    LD      DE, 30
    LD      BC, 256
    LD      IX, 1
    LD      A, 0x55                 ; Color 5 (Gold)
    CALL    VDP_HMMV

    LD      HL, STR_TOP_TITLE       ; "V9938 IM1 RASTER IRQ"
    LD      B, 48
    LD      C, 6
    LD      A, 5                    ; Gold
    CALL    DRAW_TEXT_S5

    LD      HL, STR_TOP_SUB         ; "TOP HUD FIXED  R23=0"
    LD      B, 48
    LD      C, 17
    LD      A, 4                    ; White
    CALL    DRAW_TEXT_S5

    ; =============== ZONE 2: Seamless 32x32 Grid (Y = 32..215) ===============
    ; 8 vertical neon magenta columns (X = 0, 32, ..., 224; Y = 32..215 -> NY=184)
    LD      HL, 0
.v_cols:
    PUSH    HL
    LD      DE, 32
    LD      BC, 2
    LD      IX, 184
    LD      A, 0x66                 ; Color 6 (Neon Magenta)
    CALL    VDP_HMMV
    POP     HL
    LD      DE, 32
    ADD     HL, DE
    LD      A, H
    OR      A
    JR      Z, .v_cols

    ; 6 horizontal electric purple rows (Y = 32, 64, 96, 128, 160, 192)
    LD      DE, 32
    LD      B, 6
.h_rows:
    PUSH    BC
    PUSH    DE
    LD      HL, 0
    LD      BC, 256
    LD      IX, 2
    LD      A, 0x77                 ; Color 7 (Electric Purple)
    CALL    VDP_HMMV
    POP     DE
    LD      HL, 32
    ADD     HL, DE
    EX      DE, HL
    POP     BC
    DJNZ    .h_rows

    ; Hollow 14x14 cyan tiles centered in every 32x32 cell (6 rows: Y=42..202)
    ; Note: row 6 is Y=202..215 -> fits strictly inside Y=32..215!
    LD      DE, 42                  ; Starting Y = 32 + 10
    LD      B, 6
.tile_rows:
    PUSH    BC
    LD      HL, 10
    LD      C, 8
.tile_cols:
    PUSH    BC
    PUSH    HL
    PUSH    DE
    LD      BC, 14
    LD      IX, 14
    LD      A, 0x33                 ; Color 3 (Cyan)
    CALL    VDP_HMMV
    POP     DE
    POP     HL
    PUSH    HL
    PUSH    DE
    INC     HL
    INC     HL
    INC     DE
    INC     DE
    LD      BC, 10
    LD      IX, 10
    LD      A, 0x00                 ; Color 0 (Copper Bar shines through!)
    CALL    VDP_HMMV
    POP     DE
    POP     HL
    PUSH    DE
    LD      DE, 32
    ADD     HL, DE
    POP     DE
    POP     BC
    DEC     C
    JR      NZ, .tile_cols

    LD      HL, 32
    ADD     HL, DE
    EX      DE, HL
    POP     BC
    DJNZ    .tile_rows

    ; =============== ZONE 3: Bottom Footer (VRAM Y = 216..251) ===============
    ; Displayed at screen Y = 176..211 when Step 10 sets R#23 = 40!
    ; Gold accent divider at Y=217 (screen Y=177)
    LD      HL, 0
    LD      DE, 217
    LD      BC, 256
    LD      IX, 1
    LD      A, 0x55
    CALL    VDP_HMMV

    LD      HL, 4
    LD      DE, 219
    LD      BC, 248
    LD      IX, 30
    LD      A, 0x11
    CALL    VDP_HMMV

    LD      HL, 4
    LD      DE, 219
    LD      BC, 248
    LD      IX, 2
    LD      A, 0x33
    CALL    VDP_HMMV

    LD      HL, 4
    LD      DE, 248
    LD      BC, 248
    LD      IX, 2
    LD      A, 0x33
    CALL    VDP_HMMV

    LD      HL, STR_BOT_TITLE       ; "SPLIT SCREEN + COPPER"
    LD      B, 44
    LD      C, 225
    LD      A, 9                    ; Bright Green
    CALL    DRAW_TEXT_S5

    LD      HL, STR_BOT_KEYS        ; "SPACE:PAUSE  Q:EXIT"
    LD      B, 52
    LD      C, 237
    LD      A, 4                    ; White
    CALL    DRAW_TEXT_S5
    RET

; ==============================================================================
; Compact 5x7 Pixel Font Renderer for SCREEN 5 (Page 0, Y = 0..255)
; Input: HL = null-terminated ASCII string, B = X (even, 0..248), C = Y, A = color
; ==============================================================================
DRAW_TEXT_S5:
    LD      (TXT_COLOR), A
    LD      A, B
    LD      (TXT_X), A
    LD      A, C
    LD      (TXT_Y), A
.dt_loop:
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
    JR      .dt_loop

DRAW_CHAR_S5:
    LD      HL, FONT_5X7_TABLE
.find_g:
    LD      B, (HL)
    LD      C, A
    LD      A, B
    OR      A
    RET     Z
    LD      A, C
    CP      B
    JR      Z, .found_g
    LD      DE, 8
    ADD     HL, DE
    JR      .find_g

.found_g:
    INC     HL
    LD      A, (TXT_Y)
    LD      (CUR_ROW_Y), A
    LD      B, 7
.row_lp:
    PUSH    BC
    PUSH    HL
    LD      A, (HL)
    LD      (CUR_ROW_BITS), A

    ; 17-bit VRAM addr on Page 0: (CUR_ROW_Y * 128) + (TXT_X / 2)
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
.px_pair:
    LD      D, 1
    SLA     C
    JR      NC, .left_bg
    LD      A, (TXT_COLOR)
    LD      D, A
.left_bg:
    LD      A, D
    RLCA
    RLCA
    RLCA
    RLCA
    LD      E, A
    LD      D, 1
    SLA     C
    JR      NC, .right_bg
    LD      A, (TXT_COLOR)
    LD      D, A
.right_bg:
    LD      A, E
    OR      D
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    DJNZ    .px_pair

    LD      A, (CUR_ROW_Y)
    INC     A
    LD      (CUR_ROW_Y), A
    POP     HL
    INC     HL
    POP     BC
    DJNZ    .row_lp
    RET

; ==============================================================================
; V9938 10 MHz-Safe Low-Level Helpers (Main-Loop / Setup)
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

; Hardware HMMV Fast Fill: HL = DX, DE = DY, BC = NX, IX = NY, A = packed CLR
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
    CALL    VDP_OUT_IREG            ; R#36 DX lo
    LD      A, H
    CALL    VDP_OUT_IREG            ; R#37 DX hi
    LD      A, E
    CALL    VDP_OUT_IREG            ; R#38 DY lo
    LD      A, D
    CALL    VDP_OUT_IREG            ; R#39 DY hi
    LD      A, C
    CALL    VDP_OUT_IREG            ; R#40 NX lo
    LD      A, B
    CALL    VDP_OUT_IREG            ; R#41 NX hi
    LD      A, IXL
    CALL    VDP_OUT_IREG            ; R#42 NY lo
    LD      A, IXH
    CALL    VDP_OUT_IREG            ; R#43 NY hi
    POP     AF
    CALL    VDP_OUT_IREG            ; R#44 CLR
    XOR     A
    CALL    VDP_OUT_IREG            ; R#45 ARG
    LD      A, 0xC0                 ; HMMV command
    CALL    VDP_OUT_IREG            ; R#46 CMD
    CALL    VDP_WAIT_CE
    RET

; ==============================================================================
; Data Tables
; ==============================================================================
DEMO_PAL16:
    DB 0x02, 0x00   ; 0: Dynamic (Deep Navy in HUD / Copper Bar in middle)
    DB 0x03, 0x01   ; 1: Deep Space Blue (HUD fill)
    DB 0x15, 0x02   ; 2: Mid Blue
    DB 0x27, 0x06   ; 3: Bright Cyan (HUD border & tile frames)
    DB 0x77, 0x07   ; 4: Pure White
    DB 0x71, 0x06   ; 5: Bright Gold (Title & split markers)
    DB 0x76, 0x01   ; 6: Neon Magenta (Vertical grid)
    DB 0x46, 0x00   ; 7: Electric Purple (Horizontal grid)
    DB 0x04, 0x03   ; 8: Dark Teal
    DB 0x12, 0x07   ; 9: Bright Green
    DB 0x72, 0x03   ; 10: Orange
    DB 0x74, 0x00   ; 11: Hot Pink
    DB 0x37, 0x04   ; 12: Sky Blue
    DB 0x55, 0x05   ; 13: Silver
    DB 0x22, 0x02   ; 14: Dark Gray
    DB 0x77, 0x04   ; 15: Cream

COPPER_PAL:
    DB 0x31, 0x00   ; Band 0: Deep Crimson
    DB 0x70, 0x01   ; Band 1: Bright Red
    DB 0x70, 0x04   ; Band 2: Vivid Orange
    DB 0x71, 0x07   ; Band 3: Bright Yellow
    DB 0x77, 0x07   ; Band 4: Pure White Core
    DB 0x17, 0x07   ; Band 5: Electric Cyan
    DB 0x07, 0x03   ; Band 6: Royal Blue
    DB 0x36, 0x00   ; Band 7: Deep Violet
    DB 0x00, 0x00   ; Band 8: Back to Space Black

STR_TOP_TITLE:  DB "V9938 IM1 RASTER IRQ", 0
STR_TOP_SUB:    DB "TOP HUD FIXED  R23=0", 0
STR_BOT_TITLE:  DB "SPLIT SCREEN + COPPER", 0
STR_BOT_KEYS:   DB "SPACE:PAUSE  Q:EXIT", 0

FONT_5X7_TABLE:
    DB '0', 0x70, 0x88, 0x98, 0xA8, 0xC8, 0x88, 0x70
    DB '1', 0x20, 0x60, 0x20, 0x20, 0x20, 0x20, 0x70
    DB '2', 0x70, 0x88, 0x08, 0x10, 0x20, 0x40, 0xF8
    DB '3', 0x70, 0x88, 0x08, 0x30, 0x08, 0x88, 0x70
    DB '8', 0x70, 0x88, 0x88, 0x70, 0x88, 0x88, 0x70
    DB '9', 0x70, 0x88, 0x88, 0x78, 0x08, 0x10, 0x60
    DB 'A', 0x70, 0x88, 0x88, 0xF8, 0x88, 0x88, 0x88
    DB 'C', 0x70, 0x88, 0x80, 0x80, 0x80, 0x88, 0x70
    DB 'D', 0xF0, 0x88, 0x88, 0x88, 0x88, 0x88, 0xF0
    DB 'E', 0xF8, 0x80, 0x80, 0xF0, 0x80, 0x80, 0xF8
    DB 'F', 0xF8, 0x80, 0x80, 0xF0, 0x80, 0x80, 0x80
    DB 'H', 0x88, 0x88, 0x88, 0xF8, 0x88, 0x88, 0x88
    DB 'I', 0x70, 0x20, 0x20, 0x20, 0x20, 0x20, 0x70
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
    DB 'X', 0x88, 0x88, 0x50, 0x20, 0x50, 0x88, 0x88
    DB ':', 0x00, 0x20, 0x20, 0x00, 0x20, 0x20, 0x00
    DB '+', 0x00, 0x20, 0x20, 0xF8, 0x20, 0x20, 0x00
    DB '=', 0x00, 0x00, 0xF8, 0x00, 0xF8, 0x00, 0x00
    DB 0

; ==============================================================================
; Variables
; ==============================================================================
SAVED_STDIO:        DB 0
SAVED_IRQ_VEC:      DW 0

VBLANK_FLAG:        DB 0
RASTER_STEP:        DB 0
PAUSED_FLAG:        DB 0

SCROLL_Y:           DB 0
SCROLL_SPEED:       DB 1
CUR_SCROLL_Y:       DB 0

COPPER_Y:           DB 64
COPPER_DIR:         DB 1
CUR_COPPER_Y:       DB 64

TXT_COLOR:          DB 4
TXT_X:              DB 0
TXT_Y:              DB 0
CUR_ROW_Y:          DB 0
CUR_ROW_BITS:       DB 0
