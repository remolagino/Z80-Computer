; ==============================================================================
; vdp_demo.asm - Yamaha V9938 MSX2 Hardware Graphics Showcase Demo
; Target: Z80 @ 10 MHz, Yamaha V9938 (128 KB VRAM, Analog RGB, Ports 0x40..0x43)
; Links against Monitor v2 ROM Jump Table (0x3E00) via jumpTable.inc
;
; Scenes (SPACE/ENTER/RIGHT = Next, LEFT = Prev, Q/ESC = Exit to Monitor v2):
;   1. SCREEN 5 (G4 256x212, 16 colors): Hardware HMMV + LINE Starburst +
;      Live 512-Color Palette Cycling @ 50Hz
;   2. SCREEN 5 (G4 256x212): Hardware HMMM Blitter Tiling + 8 Bouncing
;      16x16 Multi-Color Sprite Mode 2 Hardware Sprites
;   3. SCREEN 7 (G6 512x212 Hi-Res, 16 colors): Hardware LINE/HMMV Neon Grid +
;      Smooth Hardware Vertical Scroll (R#23)
;   4. SCREEN 8 (G7 256x212, 256 Simultaneous Colors): Full 256-Color RGB
;      Palette Mosaic + Animated Hardware-Scrolled Color Plasma
;   5. SCREEN 5 Double-Buffered (Page 0/1) Animated Hardware LINE Rotating Star
;
; Assembler: sjasmplus
; ==============================================================================

    ORG     0x4000
    JP      DEMO_MAIN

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

LEFT_KEY_CODE       EQU 0x12
RIGHT_KEY_CODE      EQU 0x14
ENTER_KEY_CODE      EQU 0x0D
ESC_KEY_CODE        EQU 0x1B

; Monitor v2 ROM Jump Table Calls
GetC                EQU JT_GetC
VDP_Clear_Screen    EQU JT_VDP_Clear_Screen
MMU_SetPage2        EQU JT_MMU_SetPage2

NUM_SCENES          EQU 5
NUM_SPRITES         EQU 8

; ------------------------------------------------------------------------------
; Main Entry Point
; ------------------------------------------------------------------------------
DEMO_MAIN:
    ; Save STDIO config and enable BOTH keyboard & serial input for scene keys
    LD      A, (STDIO_STREAM_SELECT)
    LD      (SAVED_STDIO), A
    LD      A, STREAM_OUT_VDP | STREAM_IN_KEYBOARD | STREAM_IN_SERIAL
    LD      (STDIO_STREAM_SELECT), A
    XOR     A
    LD      (STDIO_DEAD_KEY), A
    LD      (CUR_SCENE), A

.scene_dispatch:
    LD      A, (CUR_SCENE)
    OR      A
    JR      Z, .run_s1
    CP      1
    JR      Z, .run_s2
    CP      2
    JR      Z, .run_s3
    CP      3
    JR      Z, .run_s4
    CALL    SCENE5_ROTATING_STAR
    JR      .after_scene
.run_s1:
    CALL    SCENE1_G4_PALETTE
    JR      .after_scene
.run_s2:
    CALL    SCENE2_BLIT_SPRITES
    JR      .after_scene
.run_s3:
    CALL    SCENE3_G6_HIRES_SCROLL
    JR      .after_scene
.run_s4:
    CALL    SCENE4_G7_256COLOR

.after_scene:
    ; Return code in A: 0xFF = quit, 1 = next scene, 2 = prev scene
    CP      0xFF
    JR      Z, .exit_demo
    CP      2
    JR      Z, .prev_scene
    LD      A, (CUR_SCENE)
    INC     A
    CP      NUM_SCENES
    JR      C, .set_sc
    XOR     A
    JR      .set_sc
.prev_scene:
    LD      A, (CUR_SCENE)
    OR      A
    JR      NZ, .dec_sc
    LD      A, NUM_SCENES
.dec_sc:
    DEC     A
.set_sc:
    LD      (CUR_SCENE), A
    JR      .scene_dispatch

.exit_demo:
    ; Cleanly restore Monitor v2 Text 2 Mode + Font via ROM Bank 1 @ 0x8000!
    CALL    VDP_WAIT_CE
    LD      C, 23
    XOR     A
    CALL    VDP_Write_Reg           ; Reset vertical scroll
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg           ; Status register back to S#0
    LD      C, 14
    XOR     A
    CALL    VDP_Write_Reg           ; VRAM page bits back to 0

    LD      A, 1
    LD      B, MMU_ROM_SELECT
    CALL    MMU_SetPage2
    CALL    0x8000                  ; VDP_T2_Init in ROM Bank 1!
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
; SCENE 1: SCREEN 5 (G4 256x212, 16 Colors)
; Hardware HMMV Concentric Boxes + Hardware LINE Starburst + Live Palette Cycle
; ==============================================================================
SCENE1_G4_PALETTE:
    CALL    SET_MODE_G4             ; 256x212, 16 colors, sprites OFF
    LD      C, 8
    LD      A, 0x0A                 ; Sprites OFF
    CALL    VDP_Write_Reg

    ; Clear Page 0 (256x212) to Color 0 using hardware HMMV
    LD      HL, 0
    LD      DE, 0
    LD      BC, 256
    LD      IX, 212
    XOR     A
    CALL    VDP_HMMV

    ; Draw 14 concentric stepped rectangles with HMMV (colors 1..14)
    LD      B, 14
    LD      A, 1
    LD      (TMP_COL), A
    LD      HL, 8                   ; X = 8
    LD      (TMP_X), HL
    LD      HL, 6                   ; Y = 6
    LD      (TMP_Y), HL
    LD      HL, 240                 ; W = 240
    LD      (TMP_W), HL
    LD      HL, 200                 ; H = 200
    LD      (TMP_H), HL
.s1_box_lp:
    PUSH    BC
    LD      A, (TMP_COL)
    CALL    PACK_4BPP               ; A = (c << 4) | c
    LD      HL, (TMP_X)
    LD      DE, (TMP_Y)
    LD      BC, (TMP_W)
    LD      IX, (TMP_H)
    CALL    VDP_HMMV

    ; Inset next rectangle: X+=6, Y+=5, W-=12, H-=10
    LD      HL, (TMP_X)
    LD      DE, 6
    ADD     HL, DE
    LD      (TMP_X), HL
    LD      HL, (TMP_Y)
    LD      DE, 5
    ADD     HL, DE
    LD      (TMP_Y), HL
    LD      HL, (TMP_W)
    LD      DE, 12
    OR      A
    SBC     HL, DE
    LD      (TMP_W), HL
    LD      HL, (TMP_H)
    LD      DE, 10
    OR      A
    SBC     HL, DE
    LD      (TMP_H), HL
    LD      A, (TMP_COL)
    INC     A
    LD      (TMP_COL), A
    POP     BC
    DJNZ    .s1_box_lp

    ; Draw 32 radiant starburst lines from center (128,106) to screen edges
    LD      B, 16
    LD      HL, 0                   ; X2 = 0..240 step 16
    LD      A, 1
    LD      (TMP_COL), A
.s1_rays_tb:
    PUSH    BC
    PUSH    HL
    ; Center (128,106) -> Top (HL, 0)
    LD      DE, 128
    LD      (LINE_X0), DE
    LD      DE, 106
    LD      (LINE_Y0), DE
    LD      (LINE_X1), HL
    LD      DE, 0
    LD      (LINE_Y1), DE
    LD      A, (TMP_COL)
    CALL    VDP_DRAW_LINE
    ; Center (128,106) -> Bottom (255-HL, 211)
    POP     HL
    PUSH    HL
    EX      DE, HL
    LD      HL, 255
    OR      A
    SBC     HL, DE
    LD      (LINE_X1), HL
    LD      DE, 211
    LD      (LINE_Y1), DE
    LD      A, (TMP_COL)
    CALL    VDP_DRAW_LINE
    ; Next color (1..15)
    LD      A, (TMP_COL)
    INC     A
    CP      16
    JR      C, .s1_c1
    LD      A, 1
.s1_c1:
    LD      (TMP_COL), A
    POP     HL
    LD      DE, 16
    ADD     HL, DE
    POP     BC
    DJNZ    .s1_rays_tb

    ; Live 512-color rainbow palette cycling loop!
    XOR     A
    LD      (PAL_PHASE), A
.s1_loop:
    CALL    VDP_WAIT_VBLANK
    CALL    UPDATE_RAINBOW_PALETTE
    LD      A, (PAL_PHASE)
    INC     A
    AND     0x0F
    LD      (PAL_PHASE), A
    ; Slow down palette cycle slightly (1 step every 3 frames)
    CALL    VDP_WAIT_VBLANK
    CALL    VDP_WAIT_VBLANK
    CALL    POLL_DEMO_KEY
    OR      A
    RET     NZ
    JR      .s1_loop

; Load 15 rotating rainbow colors into V9938 palette slots 1..15 (slot 0 = black)
UPDATE_RAINBOW_PALETTE:
    LD      C, 16
    XOR     A
    CALL    VDP_Write_Reg           ; Start at palette index 0
    CALL    VDP_IO_DELAY
    ; Color 0 = Black (0,0,0)
    XOR     A
    OUT     (VDP_PAL), A
    CALL    VDP_IO_DELAY
    OUT     (VDP_PAL), A
    CALL    VDP_IO_DELAY

    LD      A, (PAL_PHASE)
    LD      C, A                    ; C = starting index in 16-entry rainbow table
    LD      B, 15
.urp_lp:
    LD      A, C
    AND     0x0F
    ADD     A, A                    ; *2 bytes per palette entry
    LD      E, A
    LD      D, 0
    LD      HL, RAINBOW_PAL16
    ADD     HL, DE
    LD      A, (HL)                 ; R/B byte
    OUT     (VDP_PAL), A
    CALL    VDP_IO_DELAY
    INC     HL
    LD      A, (HL)                 ; G byte
    OUT     (VDP_PAL), A
    CALL    VDP_IO_DELAY
    INC     C
    DJNZ    .urp_lp
    RET

; ==============================================================================
; SCENE 2: SCREEN 5 Hardware HMMM Blitter + 8 Bouncing Mode 2 Multi-Color Sprites
; ==============================================================================
SCENE2_BLIT_SPRITES:
    CALL    SET_MODE_G4
    CALL    LOAD_VIVID_PALETTE

    ; Build a 32x32 beveled tile offscreen at Page 1 (X=0, Y=256) using HMMV
    LD      HL, 0
    LD      DE, 256
    LD      BC, 32
    LD      IX, 32
    LD      A, 0x11                 ; Dark blue base
    CALL    VDP_HMMV

    LD      HL, 2
    LD      DE, 258
    LD      BC, 28
    LD      IX, 28
    LD      A, 0x44                 ; Mid blue inner
    CALL    VDP_HMMV

    LD      HL, 6
    LD      DE, 262
    LD      BC, 20
    LD      IX, 20
    LD      A, 0x55                 ; Cyan diamond/center
    CALL    VDP_HMMV

    LD      HL, 12
    LD      DE, 268
    LD      BC, 8
    LD      IX, 8
    LD      A, 0x11                 ; Dark center dot
    CALL    VDP_HMMV

    ; Stamp the 32x32 tile across the entire 256x212 screen (8 x 7) via HMMM!
    LD      HL, 0
    LD      (TMP_Y), HL
    LD      B, 7
.s2_ty:
    PUSH    BC
    LD      HL, 0
    LD      (TMP_X), HL
    LD      B, 8
.s2_tx:
    PUSH    BC
    LD      HL, (TMP_X)
    LD      DE, (TMP_Y)
    CALL    VDP_HMMM_TILE32         ; Blit (0,256) 32x32 -> (HL, DE)
    LD      HL, (TMP_X)
    LD      DE, 32
    ADD     HL, DE
    LD      (TMP_X), HL
    POP     BC
    DJNZ    .s2_tx
    LD      HL, (TMP_Y)
    LD      DE, 32
    ADD     HL, DE
    LD      (TMP_Y), HL
    POP     BC
    DJNZ    .s2_ty

    ; Upload 16x16 Glowing Orb sprite pattern to Sprite Pattern Table @ 0x7800
    LD      A, 0x01                 ; A16..14 = 1 (0x4000) -> 0x7800 is offset 0x3800!
    LD      HL, 0x3800
    CALL    VDP_SET_VRAM_WR
    LD      HL, SPRITE_ORB_PAT
    LD      B, 32                   ; 16x16 sprite = 32 bytes (left 16, right 16)
.s2_pat:
    LD      A, (HL)
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    INC     HL
    DJNZ    .s2_pat

    ; Upload Multi-Color Sprite Color Table @ 0x7400 (8 sprites * 16 lines)
    ; Each sprite gets a shimmering vertical gradient of colors!
    LD      A, 0x01
    LD      HL, 0x3400              ; 0x7400 = 0x4000 + 0x3400
    CALL    VDP_SET_VRAM_WR
    LD      C, 0                    ; sprite index 0..7
.s2_sc_spr:
    LD      HL, SPRITE_GRADIENT
    LD      B, 16
.s2_sc_ln:
    LD      A, (HL)
    ADD     A, C
    AND     0x0F
    JR      NZ, .s2_sc_ok
    LD      A, 15
.s2_sc_ok:
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    INC     HL
    DJNZ    .s2_sc_ln
    INC     C
    LD      A, C
    CP      NUM_SPRITES
    JR      C, .s2_sc_spr

    ; Initialize 8 bouncing sprite positions & velocities
    LD      HL, SPRITE_INIT_DATA
    LD      DE, SPR_STATE
    LD      BC, NUM_SPRITES * 4
    LDIR

    ; Enable 16x16 Mode 2 Hardware Sprites!
    LD      C, 5
    LD      A, 0xEF                 ; SAT @ 0x7600 (Color Table @ 0x7400)
    CALL    VDP_Write_Reg
    LD      C, 11
    XOR     A
    CALL    VDP_Write_Reg
    LD      C, 6
    LD      A, 0x0F                 ; SPT @ 0x7800
    CALL    VDP_Write_Reg
    LD      C, 1
    LD      A, 0x42                 ; Display ON + 16x16 Sprites
    CALL    VDP_Write_Reg
    LD      C, 8
    LD      A, 0x08                 ; 64Kx4 VRAM + Sprites ENABLED!
    CALL    VDP_Write_Reg

.s2_loop:
    CALL    VDP_WAIT_VBLANK

    ; Update Sprite Attribute Table @ 0x7600 (0x4000 + 0x3600)
    LD      A, 0x01
    LD      HL, 0x3600
    CALL    VDP_SET_VRAM_WR
    LD      IX, SPR_STATE
    LD      B, NUM_SPRITES
.s2_upd:
    ; Update X += VX (bounce 0..239)
    LD      A, (IX + 0)
    ADD     A, (IX + 2)
    CP      240
    JR      C, .s2_xok
    LD      A, (IX + 2)
    NEG
    LD      (IX + 2), A
    LD      A, (IX + 0)
    ADD     A, (IX + 2)
.s2_xok:
    LD      (IX + 0), A

    ; Update Y += VY (bounce 0..195)
    LD      A, (IX + 1)
    ADD     A, (IX + 3)
    CP      196
    JR      C, .s2_yok
    LD      A, (IX + 3)
    NEG
    LD      (IX + 3), A
    LD      A, (IX + 1)
    ADD     A, (IX + 3)
.s2_yok:
    LD      (IX + 1), A

    ; Write 4 SAT bytes: Y, X, Pattern (0), Reserved (0)
    OUT     (VDP_DATA), A           ; Y
    CALL    VDP_IO_DELAY
    LD      A, (IX + 0)
    OUT     (VDP_DATA), A           ; X
    CALL    VDP_IO_DELAY
    XOR     A
    OUT     (VDP_DATA), A           ; Pattern #0 (16x16 uses patterns 0..3)
    CALL    VDP_IO_DELAY
    OUT     (VDP_DATA), A           ; Unused in Mode 2
    CALL    VDP_IO_DELAY

    LD      DE, 4
    ADD     IX, DE
    DJNZ    .s2_upd
    ; Terminate SAT with Y = 216 (hides remaining 24 sprites)
    LD      A, 216
    OUT     (VDP_DATA), A

    CALL    POLL_DEMO_KEY
    OR      A
    RET     NZ
    JR      .s2_loop

; ==============================================================================
; SCENE 3: SCREEN 7 (G6 512x212 Hi-Res, 16 Colors) + Smooth Hardware Scroll R#23
; ==============================================================================
SCENE3_G6_HIRES_SCROLL:
    CALL    SET_MODE_G6             ; 512x212, 16 colors, 128 KB interleaved
    CALL    LOAD_VIVID_PALETTE

    ; Clear full 512x256 canvas with HMMV (so R#23 wraps seamlessly!)
    LD      HL, 0
    LD      DE, 0
    LD      BC, 512
    LD      IX, 256
    XOR     A
    CALL    VDP_HMMV

    ; Draw 16 crisp horizontal neon stripes (16px tall each across 512x256)
    LD      HL, 0
    LD      (TMP_Y), HL
    LD      A, 1
    LD      (TMP_COL), A
    LD      B, 16
.s3_bar_lp:
    PUSH    BC
    LD      A, (TMP_COL)
    CALL    PACK_4BPP
    LD      HL, 0
    LD      DE, (TMP_Y)
    LD      BC, 512
    LD      IX, 4                   ; 4px colored bar every 16px
    CALL    VDP_HMMV

    ; Crisp 1-pixel white highlight line via hardware LINE
    LD      HL, 0
    LD      (LINE_X0), HL
    LD      HL, (TMP_Y)
    LD      (LINE_Y0), HL
    LD      HL, 511
    LD      (LINE_X1), HL
    LD      HL, (TMP_Y)
    LD      (LINE_Y1), HL
    LD      A, 15
    CALL    VDP_DRAW_LINE

    LD      HL, (TMP_Y)
    LD      DE, 16
    ADD     HL, DE
    LD      (TMP_Y), HL
    LD      A, (TMP_COL)
    INC     A
    AND     0x0F
    JR      NZ, .s3_cok
    INC     A
.s3_cok:
    LD      (TMP_COL), A
    POP     BC
    DJNZ    .s3_bar_lp

    ; Draw crisp 512px diagonal lattice lines using hardware LINE!
    LD      HL, 0
    LD      B, 16
    LD      A, 2
    LD      (TMP_COL), A
.s3_diag:
    PUSH    BC
    PUSH    HL
    ; Top (HL, 0) -> Bottom (511 - HL, 255)
    LD      (LINE_X0), HL
    LD      DE, 0
    LD      (LINE_Y0), DE
    EX      DE, HL
    LD      HL, 511
    OR      A
    SBC     HL, DE
    LD      (LINE_X1), HL
    LD      DE, 255
    LD      (LINE_Y1), DE
    LD      A, (TMP_COL)
    CALL    VDP_DRAW_LINE
    POP     HL
    LD      DE, 32
    ADD     HL, DE
    LD      A, (TMP_COL)
    INC     A
    CP      16
    JR      C, .s3_dc
    LD      A, 2
.s3_dc:
    LD      (TMP_COL), A
    POP     BC
    DJNZ    .s3_diag

    ; Butter-smooth 50Hz hardware vertical scroll using R#23!
    XOR     A
    LD      (SCROLL_Y), A
.s3_loop:
    CALL    VDP_WAIT_VBLANK
    LD      C, 23
    LD      A, (SCROLL_Y)
    CALL    VDP_Write_Reg
    INC     A
    LD      (SCROLL_Y), A
    CALL    POLL_DEMO_KEY
    OR      A
    JR      NZ, .s3_exit
    JR      .s3_loop
.s3_exit:
    PUSH    AF
    LD      C, 23
    XOR     A
    CALL    VDP_Write_Reg
    POP     AF
    RET

; ==============================================================================
; SCENE 4: SCREEN 8 (G7 256x212, 256 Simultaneous Colors GGGRRRBB)
; Full 256-Color Swatch Grid (top) + 256-Color Plasma Wave (bottom) + Scroll
; ==============================================================================
SCENE4_G7_256COLOR:
    CALL    SET_MODE_G7             ; 256x212, 256 direct RGB colors!

    ; Clear 256x256 to black (0x00)
    LD      HL, 0
    LD      DE, 0
    LD      BC, 256
    LD      IX, 256
    XOR     A
    CALL    VDP_HMMV

    ; Top 128 rows: All 256 simultaneous colors in a 16x16 grid (16x8 px each)!
    XOR     A
    LD      (TMP_COL), A
    LD      HL, 0
    LD      (TMP_Y), HL
    LD      B, 16
.s4_gy:
    PUSH    BC
    LD      HL, 0
    LD      (TMP_X), HL
    LD      B, 16
.s4_gx:
    PUSH    BC
    LD      HL, (TMP_X)
    LD      DE, (TMP_Y)
    LD      BC, 16
    LD      IX, 8
    LD      A, (TMP_COL)
    CALL    VDP_HMMV
    LD      A, (TMP_COL)
    INC     A
    LD      (TMP_COL), A
    LD      HL, (TMP_X)
    LD      DE, 16
    ADD     HL, DE
    LD      (TMP_X), HL
    POP     BC
    DJNZ    .s4_gx
    LD      HL, (TMP_Y)
    LD      DE, 8
    ADD     HL, DE
    LD      (TMP_Y), HL
    POP     BC
    DJNZ    .s4_gy

    ; Bottom 128 rows (Y=128..255): Direct-VRAM 256-color interference wave!
    ; Row Y starts at VRAM address Y * 256 (Y=128 -> 0x08000, A16..14 = 2)
    LD      A, 2
    LD      HL, 0x0000              ; 0x08000 = Y=128, X=0
    CALL    VDP_SET_VRAM_WR
    LD      D, 128                  ; Y = 128..255
.s4_py:
    LD      E, 0                    ; X = 0..255
.s4_px:
    ; Compute smooth 256-color GGGRRRBB plasma:
    ; G = sin(X+Y), R = sin(X-Y), B = (X^Y) >> 6
    LD      HL, SIN64_TAB
    LD      A, E
    ADD     A, D
    AND     0x3F
    ADD     A, L
    LD      L, A
    JR      NC, .s4_nc0
    INC     H
.s4_nc0:
    LD      A, (HL)                 ; 0..7 -> Green (bits 7..5)
    RLCA
    RLCA
    RLCA
    RLCA
    RLCA
    AND     0xE0
    LD      C, A

    LD      HL, SIN64_TAB
    LD      A, E
    SUB     D
    AND     0x3F
    ADD     A, L
    LD      L, A
    JR      NC, .s4_nc1
    INC     H
.s4_nc1:
    LD      A, (HL)                 ; 0..7 -> Red (bits 4..2)
    RLCA
    RLCA
    AND     0x1C
    OR      C
    LD      C, A

    LD      A, E
    XOR     D
    RLCA
    RLCA
    AND     0x03                    ; Blue (bits 1..0)
    OR      C
    OUT     (VDP_DATA), A

    INC     E
    JR      NZ, .s4_px
    INC     D
    JR      NZ, .s4_py

    ; Gently pan the 256-color display smoothly with R#23!
    XOR     A
    LD      (SCROLL_Y), A
.s4_loop:
    CALL    VDP_WAIT_VBLANK
    CALL    VDP_WAIT_VBLANK
    LD      C, 23
    LD      A, (SCROLL_Y)
    CALL    VDP_Write_Reg
    INC     A
    LD      (SCROLL_Y), A
    CALL    POLL_DEMO_KEY
    OR      A
    JR      NZ, .s4_exit
    JR      .s4_loop
.s4_exit:
    PUSH    AF
    LD      C, 23
    XOR     A
    CALL    VDP_Write_Reg
    POP     AF
    RET

; ==============================================================================
; SCENE 5: SCREEN 5 Double-Buffered Animated Rotating Geometric Star (LINE)
; Draws on hidden page (0 or 1), flips R#2 on VBlank -> zero flicker/tearing!
; ==============================================================================
SCENE5_ROTATING_STAR:
    CALL    SET_MODE_G4
    CALL    LOAD_VIVID_PALETTE
    LD      C, 8
    LD      A, 0x0A                 ; Sprites OFF
    CALL    VDP_Write_Reg

    ; Pre-clear both Page 0 (Y=0..211) and Page 1 (Y=256..467) once
    LD      HL, 0
    LD      DE, 0
    LD      BC, 256
    LD      IX, 212
    XOR     A
    CALL    VDP_HMMV
    LD      HL, 0
    LD      DE, 256
    LD      BC, 256
    LD      IX, 212
    XOR     A
    CALL    VDP_HMMV

    LD      A, 1
    LD      (DB_PAGE), A            ; Start drawing on hidden Page 1 (Page 0 visible)
    XOR     A
    LD      (STAR_ANG), A

.s5_loop:
    ; Select hidden draw page Y offset: 0 (Page 0) or 256 (Page 1)
    LD      A, (DB_PAGE)
    OR      A
    JR      Z, .s5_p0
    LD      DE, 256
    JR      .s5_clr
.s5_p0:
    LD      DE, 0
.s5_clr:
    LD      (DRAW_YOFF), DE

    ; Fast hardware clear of ONLY the star bounding box (X=36..220, Y=16..196)
    ; 40% fewer pixels -> finishes comfortably inside a single 50Hz frame!
    LD      HL, 16
    ADD     HL, DE
    EX      DE, HL                  ; DE = DRAW_YOFF + 16
    LD      HL, 36                  ; DX = 36 (even)
    LD      BC, 184                 ; NX = 184 (even)
    LD      IX, 180                 ; NY = 180
    XOR     A
    CALL    VDP_HMMV

    ; Draw 12-vertex rotating star/spirograph (connects vertex i to i+5)
    LD      B, 12
    LD      A, (STAR_ANG)
    LD      (TMP_ANG), A
    LD      A, 2
    LD      (TMP_COL), A
.s5_star_lp:
    PUSH    BC
    LD      A, (TMP_ANG)
    CALL    GET_CIRCLE_XY           ; HL = X0, DE = Y0
    LD      (LINE_X0), HL
    LD      HL, (DRAW_YOFF)
    ADD     HL, DE
    LD      (LINE_Y0), HL

    LD      A, (TMP_ANG)
    ADD     A, 27                   ; +152 deg chord -> dramatic star!
    AND     0x3F
    CALL    GET_CIRCLE_XY           ; HL = X1, DE = Y1
    LD      (LINE_X1), HL
    LD      HL, (DRAW_YOFF)
    ADD     HL, DE
    LD      (LINE_Y1), HL

    LD      A, (TMP_COL)
    CALL    VDP_DRAW_LINE

    LD      A, (TMP_ANG)
    ADD     A, 5
    AND     0x3F
    LD      (TMP_ANG), A
    LD      A, (TMP_COL)
    INC     A
    CP      16
    JR      C, .s5_cok
    LD      A, 2
.s5_cok:
    LD      (TMP_COL), A
    POP     BC
    DJNZ    .s5_star_lp

    ; Wait for drawing to finish, then lock to exact 25 Hz (2 VBlanks per page)
    ; so both fields of PAL LCD deinterlacers see the exact same page (zero ghost/flicker)
    CALL    VDP_WAIT_CE
    CALL    VDP_WAIT_VBLANK
    CALL    VDP_WAIT_VBLANK
    LD      A, (DB_PAGE)
    OR      A
    LD      A, 0x1F                 ; Show Page 0
    JR      Z, .s5_flip
    LD      A, 0x3F                 ; Show Page 1
.s5_flip:
    LD      C, 2
    CALL    VDP_Write_Reg

    ; Toggle draw page & advance angle
    LD      A, (DB_PAGE)
    XOR     1
    LD      (DB_PAGE), A
    LD      A, (STAR_ANG)
    INC     A
    AND     0x3F
    LD      (STAR_ANG), A

    CALL    POLL_DEMO_KEY
    OR      A
    RET     NZ
    JP      .s5_loop

; Input: A = angle (0..63) -> Output: HL = X (128 + cos*90), DE = Y (106 + sin*90)
GET_CIRCLE_XY:
    PUSH    BC
    PUSH    AF
    AND     0x3F
    LD      HL, CIRCLE_X_TAB
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    LD      E, (HL)
    LD      D, 0
    PUSH    DE                      ; save X
    POP     BC                      ; BC = X
    POP     AF
    ADD     A, 16                   ; +90 deg for Y
    AND     0x3F
    LD      HL, CIRCLE_Y_TAB
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    LD      E, (HL)
    LD      D, 0                    ; DE = Y
    LD      H, B
    LD      L, C                    ; HL = X
    POP     BC
    RET

; ==============================================================================
; V9938 Mode Setup & Low-Level Hardware Primitives
; ==============================================================================
SET_MODE_G4:                        ; SCREEN 5: 256x212, 16 colors
    CALL    VDP_WAIT_CE
    LD      C, 0
    LD      A, 0x06
    CALL    VDP_Write_Reg
    LD      C, 1
    LD      A, 0x40
    CALL    VDP_Write_Reg
    LD      C, 2
    LD      A, 0x1F                 ; Page 0
    CALL    VDP_Write_Reg
    LD      C, 7
    XOR     A                       ; Black border
    CALL    VDP_Write_Reg
    LD      C, 8
    LD      A, 0x0A                 ; 64Kx4 DRAM, sprites OFF
    CALL    VDP_Write_Reg
    LD      C, 9
    LD      A, 0x82                 ; 212 lines, 50Hz PAL RGB
    CALL    VDP_Write_Reg
    LD      C, 23
    XOR     A
    CALL    VDP_Write_Reg
    RET

SET_MODE_G6:                        ; SCREEN 7: 512x212, 16 colors
    CALL    VDP_WAIT_CE
    LD      C, 0
    LD      A, 0x0A
    CALL    VDP_Write_Reg
    LD      C, 1
    LD      A, 0x40
    CALL    VDP_Write_Reg
    LD      C, 2
    LD      A, 0x1F
    CALL    VDP_Write_Reg
    LD      C, 7
    XOR     A
    CALL    VDP_Write_Reg
    LD      C, 8
    LD      A, 0x0A
    CALL    VDP_Write_Reg
    LD      C, 9
    LD      A, 0x82
    CALL    VDP_Write_Reg
    LD      C, 23
    XOR     A
    CALL    VDP_Write_Reg
    RET

SET_MODE_G7:                        ; SCREEN 8: 256x212, 256 colors
    CALL    VDP_WAIT_CE
    LD      C, 0
    LD      A, 0x0E
    CALL    VDP_Write_Reg
    LD      C, 1
    LD      A, 0x40
    CALL    VDP_Write_Reg
    LD      C, 2
    LD      A, 0x1F
    CALL    VDP_Write_Reg
    LD      C, 7
    XOR     A
    CALL    VDP_Write_Reg
    LD      C, 8
    LD      A, 0x0A
    CALL    VDP_Write_Reg
    LD      C, 9
    LD      A, 0x82
    CALL    VDP_Write_Reg
    LD      C, 23
    XOR     A
    CALL    VDP_Write_Reg
    RET

; Load a rich 16-color MSX2 vivid palette into slots 0..15
LOAD_VIVID_PALETTE:
    LD      C, 16
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    LD      HL, VIVID_PAL16
    LD      B, 32
.lvp:
    LD      A, (HL)
    OUT     (VDP_PAL), A
    CALL    VDP_IO_DELAY
    INC     HL
    DJNZ    .lvp
    RET

; Set 17-bit VRAM Write Address: A = A16..A14 (0..7), HL = A13..A0 (0..0x3FFF)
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
    OR      0x40                    ; Write mode
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    POP     AF
    RET

; ~8.5 us delay at 10 MHz (extra-generous V9938 register/status recovery)
VDP_IO_DELAY:
    PUSH    BC
    LD      B, 4
.vid_lp:
    DJNZ    .vid_lp
    POP     BC
    RET

; 10 MHz-safe V9938 register write (3.1 us between both OUT (VDP_CTRL) bytes)
; Input: C = register number (0..46), A = value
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

; ~9.5 us delay at 10 MHz (exceeds V9938 8.0 us active-display VRAM write cycle)
VDP_VRAM_DELAY:
    PUSH    BC
    LD      B, 5
.vvd:
    DJNZ    .vvd
    POP     BC
    RET

; Wait for V9938 Hardware Command Engine (S#2 bit 0 == 0)
VDP_WAIT_CE:
    PUSH    AF
    PUSH    BC
    LD      C, 15
    LD      A, 2
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
.wce_lp:
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
    BIT     0, A
    JR      NZ, .wce_lp
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    POP     BC
    POP     AF
    RET

; Wait for VBlank using S#0 bit 7 (F flag, latches at scanline 212)
VDP_WAIT_VBLANK_S0:
    PUSH    AF
    PUSH    BC
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg           ; Select S#0
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)           ; Clear any stale F flag
.wvs0_lp:
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
    BIT     7, A
    JR      Z, .wvs0_lp
    POP     BC
    POP     AF
    RET

; Wait for rising edge of VBlank (S#2 bit 6: 0 -> 1)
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
    JR      NZ, .wvb0               ; wait if already in VBlank
.wvb1:
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
    BIT     6, A
    JR      Z, .wvb1                ; wait for VBlank start
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    POP     BC
    POP     AF
    RET

; Pack 4-bit color A -> (A << 4) | A for HMMV in 4bpp modes
PACK_4BPP:
    PUSH    BC
    AND     0x0F
    LD      B, A
    RLCA
    RLCA
    RLCA
    RLCA
    OR      B
    POP     BC
    RET

; Hardware HMMV Fast Rectangle Fill:
;   HL = DX, DE = DY, BC = NX, IX = NY, A = packed CLR
VDP_HMMV:
    PUSH    AF
    CALL    VDP_WAIT_CE
    ; Select R#36 with auto-increment via R#17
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
    CALL    VDP_OUT_IREG            ; R#45 ARG = 0
    LD      A, 0xC0                 ; R#46 CMD = HMMV
    CALL    VDP_OUT_IREG
    RET

; Safe 10 MHz indirect register write (3.1 us spacing)
VDP_OUT_IREG:
    OUT     (VDP_IREG), A
    NOP
    RET

; Hardware HMMM Blit 32x32 tile from (0, 256) to (HL, DE)
VDP_HMMM_TILE32:
    CALL    VDP_WAIT_CE
    LD      A, 32
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    LD      A, 17 | 0x80
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY

    XOR     A
    CALL    VDP_OUT_IREG            ; R#32 SX lo = 0
    CALL    VDP_OUT_IREG            ; R#33 SX hi = 0
    CALL    VDP_OUT_IREG            ; R#34 SY lo = 0
    LD      A, 1
    CALL    VDP_OUT_IREG            ; R#35 SY hi = 1 (256)
    LD      A, L
    CALL    VDP_OUT_IREG            ; R#36 DX lo
    LD      A, H
    CALL    VDP_OUT_IREG            ; R#37 DX hi
    LD      A, E
    CALL    VDP_OUT_IREG            ; R#38 DY lo
    LD      A, D
    CALL    VDP_OUT_IREG            ; R#39 DY hi
    LD      A, 32
    CALL    VDP_OUT_IREG            ; R#40 NX lo = 32
    XOR     A
    CALL    VDP_OUT_IREG            ; R#41 NX hi = 0
    LD      A, 32
    CALL    VDP_OUT_IREG            ; R#42 NY lo = 32
    XOR     A
    CALL    VDP_OUT_IREG            ; R#43 NY hi = 0
    CALL    VDP_OUT_IREG            ; R#44 CLR = 0
    CALL    VDP_OUT_IREG            ; R#45 ARG = 0
    LD      A, 0xD0                 ; R#46 CMD = HMMM
    CALL    VDP_OUT_IREG
    RET

; Hardware LINE from (LINE_X0, LINE_Y0) to (LINE_X1, LINE_Y1), color in A
VDP_DRAW_LINE:
    LD      (LINE_CLR), A
    CALL    VDP_WAIT_CE

    XOR     A
    LD      (LINE_ARG), A

    ; Compute abs(X1 - X0) -> BC, set ARG bit 2 (DIX) if X1 < X0
    LD      HL, (LINE_X1)
    LD      DE, (LINE_X0)
    OR      A
    SBC     HL, DE
    JR      NC, .dl_dx_pos
    LD      A, (LINE_ARG)
    OR      0x04                    ; DIX = 1 (left)
    LD      (LINE_ARG), A
    LD      HL, (LINE_X0)
    LD      DE, (LINE_X1)
    OR      A
    SBC     HL, DE
.dl_dx_pos:
    LD      B, H
    LD      C, L                    ; BC = abs(dX)

    ; Compute abs(Y1 - Y0) -> DE, set ARG bit 3 (DIY) if Y1 < Y0
    LD      HL, (LINE_Y1)
    LD      DE, (LINE_Y0)
    OR      A
    SBC     HL, DE
    JR      NC, .dl_dy_pos
    LD      A, (LINE_ARG)
    OR      0x08                    ; DIY = 1 (up)
    LD      (LINE_ARG), A
    LD      HL, (LINE_Y0)
    LD      DE, (LINE_Y1)
    OR      A
    SBC     HL, DE
.dl_dy_pos:
    EX      DE, HL                  ; DE = abs(dY), BC = abs(dX)

    ; Determine MAJ (long axis) vs MIN (short axis): if dY > dX set ARG bit 0
    LD      H, B
    LD      L, C
    OR      A
    SBC     HL, DE
    JR      NC, .dl_x_maj
    ; Y is major axis: swap BC and DE, set MAJ=1
    LD      A, (LINE_ARG)
    OR      0x01
    LD      (LINE_ARG), A
    LD      H, B
    LD      L, C
    LD      B, D
    LD      C, E                    ; BC = MAJ = dY
    EX      DE, HL                  ; DE = MIN = dX
.dl_x_maj:
    ; Issue V9938 LINE command (R#36..R#46)
    LD      A, 36
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    LD      A, 17 | 0x80
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY

    LD      HL, (LINE_X0)
    LD      A, L
    CALL    VDP_OUT_IREG            ; R#36 DX lo
    LD      A, H
    CALL    VDP_OUT_IREG            ; R#37 DX hi
    LD      HL, (LINE_Y0)
    LD      A, L
    CALL    VDP_OUT_IREG            ; R#38 DY lo
    LD      A, H
    CALL    VDP_OUT_IREG            ; R#39 DY hi
    LD      A, C
    CALL    VDP_OUT_IREG            ; R#40 MAJ lo
    LD      A, B
    CALL    VDP_OUT_IREG            ; R#41 MAJ hi
    LD      A, E
    CALL    VDP_OUT_IREG            ; R#42 MIN lo
    LD      A, D
    CALL    VDP_OUT_IREG            ; R#43 MIN hi
    LD      A, (LINE_CLR)
    CALL    VDP_OUT_IREG            ; R#44 CLR
    LD      A, (LINE_ARG)
    CALL    VDP_OUT_IREG            ; R#45 ARG
    LD      A, 0x70                 ; R#46 CMD = LINE (IMP)
    CALL    VDP_OUT_IREG
    RET

; Non-blocking scene key poll:
; Returns A = 0 (none), 1 (next), 2 (prev), 0xFF? Wait: returns:
;   0 = no action, 1 = next scene, 2 = prev scene, 0 -> wait!
;   Scene functions return: 0 = quit, 1 = next, 2 = prev!
;   So POLL_DEMO_KEY returns: 0 = continue, 1 = next, 2 = prev, 3 = quit!
;   Wait: let's return 0 = continue, and if quit set A=0? No:
;   Return: 0 = none, 1 = next, 2 = prev, 3 = quit! Wait: scenes check OR A / RET NZ,
;   so let's make 0xFF = quit and map 0xFF -> exit in .after_scene!
POLL_DEMO_KEY:
    CALL    GetC
    OR      A
    RET     Z                       ; 0 = keep running
    CP      'q'
    JR      Z, .pk_quit
    CP      'Q'
    JR      Z, .pk_quit
    CP      ESC_KEY_CODE
    JR      Z, .pk_quit
    CP      LEFT_KEY_CODE
    JR      Z, .pk_prev
    CP      ' '
    JR      Z, .pk_next
    CP      ENTER_KEY_CODE
    JR      Z, .pk_next
    CP      RIGHT_KEY_CODE
    JR      Z, .pk_next
    CP      '1'
    JR      Z, .pk_m1
    CP      '2'
    JR      Z, .pk_m2
    CP      '3'
    JR      Z, .pk_m3
    CP      '4'
    JR      Z, .pk_m4
    XOR     A                       ; Ignore other keys
    RET
.pk_m1:
    LD      A, 0x11
    RET
.pk_m2:
    LD      A, 0x12
    RET
.pk_m3:
    LD      A, 0x13
    RET
.pk_m4:
    LD      A, 0x14
    RET
.pk_next:
    LD      A, 1
    RET
.pk_prev:
    LD      A, 2
    RET
.pk_quit:
    LD      A, 0xFF                 ; Non-zero so scene exits immediately!
    RET

; ==============================================================================
; Data Tables (Palettes, Sprites, Trig Tables)
; ==============================================================================
; 16-entry Rainbow Palette (byte 0 = 0RRR0BBB, byte 1 = 00000GGG)
RAINBOW_PAL16:
    DB 0x70, 0x00   ; Red
    DB 0x70, 0x03   ; Orange
    DB 0x70, 0x05   ; Gold
    DB 0x70, 0x07   ; Yellow
    DB 0x40, 0x07   ; Chartreuse
    DB 0x00, 0x07   ; Green
    DB 0x03, 0x07   ; Spring Green
    DB 0x07, 0x07   ; Cyan
    DB 0x07, 0x05   ; Sky Blue
    DB 0x07, 0x02   ; Azure
    DB 0x07, 0x00   ; Blue
    DB 0x37, 0x00   ; Indigo
    DB 0x57, 0x00   ; Violet
    DB 0x77, 0x00   ; Magenta
    DB 0x74, 0x00   ; Rose
    DB 0x72, 0x00   ; Crimson

; Vivid 16-color MSX2 Palette
VIVID_PAL16:
    DB 0x00, 0x00   ; 0  Black
    DB 0x02, 0x00   ; 1  Deep Blue
    DB 0x16, 0x01   ; 2  Bright Green
    DB 0x37, 0x05   ; 3  Light Green
    DB 0x05, 0x01   ; 4  Mid Blue
    DB 0x17, 0x04   ; 5  Cyan-Blue
    DB 0x61, 0x01   ; 6  Red
    DB 0x07, 0x07   ; 7  Cyan
    DB 0x72, 0x02   ; 8  Bright Red
    DB 0x74, 0x04   ; 9  Coral
    DB 0x71, 0x06   ; 10 Yellow
    DB 0x74, 0x07   ; 11 Pale Yellow
    DB 0x12, 0x05   ; 12 Forest Green
    DB 0x66, 0x01   ; 13 Magenta
    DB 0x55, 0x05   ; 14 Gray
    DB 0x77, 0x07   ; 15 White

; 16x16 Glowing Orb Sprite Pattern (32 bytes: left 8x16, right 8x16)
SPRITE_ORB_PAT:
    ; Left half (16 rows)
    DB 0x03, 0x0F, 0x1F, 0x3F, 0x7E, 0x7C, 0xFC, 0xFF
    DB 0xFF, 0xFF, 0x7F, 0x7F, 0x3F, 0x1F, 0x0F, 0x03
    ; Right half (16 rows)
    DB 0xC0, 0xF0, 0xF8, 0xFC, 0xFE, 0xFE, 0xFF, 0xFF
    DB 0xFF, 0xFF, 0xFE, 0xFE, 0xFC, 0xF8, 0xF0, 0xC0

; Per-line color gradient for 16x16 Mode 2 Sprites
SPRITE_GRADIENT:
    DB 15, 15, 11, 10, 10, 9, 8, 8, 6, 6, 13, 13, 7, 7, 5, 4

; Initial (X, Y, VX, VY) for 8 bouncing sprites
SPRITE_INIT_DATA:
    DB  20,  20,  2,  1
    DB  60,  50, -2,  2
    DB 100,  80,  1, -2
    DB 140, 110, -1, -2
    DB 180,  30,  2,  2
    DB  40, 140, -2, -1
    DB 120, 160,  3, -1
    DB 200,  90, -3,  2

; 64-entry sine wave scaled 0..7 for 256-color plasma
SIN64_TAB:
    DB 3,4,4,5,5,6,6,6, 7,7,7,7,7,7,7,7
    DB 7,7,7,7,7,7,7,7, 6,6,6,5,5,4,4,3
    DB 3,2,2,1,1,0,0,0, 0,0,0,0,0,0,0,0
    DB 0,0,0,0,0,0,0,0, 0,0,0,1,1,2,2,3

; 64-entry circle coordinates: X = 128 + 90*cos(a), Y = 106 + 88*sin(a)
CIRCLE_X_TAB:
    DB 218,218,216,214,211,207,203,197, 192,185,178,170,162,154,146,137
    DB 128,119,110,102, 94, 86, 78, 71,  64, 59, 53, 49, 45, 42, 40, 38
    DB  38, 38, 40, 42, 45, 49, 53, 59,  64, 71, 78, 86, 94,102,110,119
    DB 128,137,146,154,162,170,178,185, 192,197,203,207,211,214,216,218

CIRCLE_Y_TAB:
    DB 194,194,192,190,187,183,179,174, 168,162,155,147,140,131,123,115
    DB 106, 97, 89, 81, 72, 65, 57, 50,  44, 38, 33, 29, 25, 22, 20, 18
    DB  18, 18, 20, 22, 25, 29, 33, 38,  44, 50, 57, 65, 72, 81, 89, 97
    DB 106,115,123,131,140,147,155,162, 168,174,179,183,187,190,192,194

; ------------------------------------------------------------------------------
; Runtime Variables
; ------------------------------------------------------------------------------
SAVED_STDIO:    DB 0
CUR_SCENE:      DB 0
S5_MODE:        DB 1
PAL_PHASE:      DB 0
SCROLL_Y:       DB 0
DB_PAGE:        DB 0
STAR_ANG:       DB 0
TMP_ANG:        DB 0
TMP_COL:        DB 0
TMP_X:          DW 0
TMP_Y:          DW 0
TMP_W:          DW 0
TMP_H:          DW 0
DRAW_YOFF:      DW 0
LINE_X0:        DW 0
LINE_Y0:        DW 0
LINE_X1:        DW 0
LINE_Y1:        DW 0
LINE_CLR:       DB 0
LINE_ARG:       DB 0
SPR_STATE:      DS NUM_SPRITES * 4
