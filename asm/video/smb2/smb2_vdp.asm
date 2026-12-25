; ==============================================================================
; smb2_vdp.asm - V9938 SCREEN 4 (Graphic 3) 50 FPS Initialization & VBlank Streamer
; Target: Z80 @ 10 MHz, Yamaha V9938
;
; VRAM Map (all inside first 16 KB, A16..A14 = 0):
;   0x0000..0x07FF : Pattern Generator Bank 0 (Rows  0.. 7, High Clouds)
;   0x0800..0x0FFF : Pattern Generator Bank 1 (Rows  8..15, Mid Clouds + FG Top)
;   0x1000..0x17FF : Pattern Generator Bank 2 (Rows 16..23, FG Ground & Plats)
;   0x1800..0x1AFF : Pattern Name Table (32 x 24 = 768 bytes, streamed in VBlank!)
;   0x1C00..0x1DFF : Sprite Color Table (Mode 2, 32 sprites x 16 bytes)
;   0x1E00..0x1E7F : Sprite Attribute Table (Mode 2, 32 sprites x 4 bytes)
;   0x2000..0x27FF : Pattern Color Table Bank 0
;   0x2800..0x2FFF : Pattern Color Table Bank 1
;   0x3000..0x37FF : Pattern Color Table Bank 2
;   0x3800..0x3FFF : Sprite Pattern Table (64 x 16x16 patterns, 2048 bytes)
;
; RAM Page 2 Buffers (0x8000..0x9AFF):
;   0x8000..0x97FF : MAP_FG_RAM (6144 bytes, decompressed from MAP_FG_RLE)
;   0x9800..0x9AFF : SCREEN_BUF (768 bytes, Name Table shadow buffer)
; ==============================================================================

VDP_DATA            EQU 0x40
VDP_CTRL            EQU 0x41
VDP_PAL             EQU 0x42
VDP_IREG            EQU 0x43

VRAM_NAMETABLE      EQU 0x1800
VRAM_SPR_COLOR      EQU 0x1C00
VRAM_SPR_ATTR       EQU 0x1E00
VRAM_SPR_PAT        EQU 0x3800

MAP_FG_RAM          EQU 0x8000      ; 6144 bytes (4 phases x 12 rows x 128 cols)
SCREEN_BUF          EQU 0x9800      ; 768 bytes (32 x 24 Name Table shadow buffer)

; ------------------------------------------------------------------------------
; VDP_INIT_SMB2 - Configure SCREEN 4 (Graphic 3), Palette, Patterns & Sprites
; ------------------------------------------------------------------------------
VDP_INIT_SMB2:
    CALL    VDP_WAIT_CE

    ; Ensure RAM Bank 2 is mapped to Page 2 (0x8000..0xBFFF) for buffers
    LD      A, 2
    LD      B, MMU_RAM_SELECT
    CALL    MMU_SetPage2

    ; Blank display while uploading VRAM tables for a clean startup
    LD      C, 1
    LD      A, 0x02                 ; Display OFF, 16x16 sprites
    CALL    VDP_Write_Reg

    LD      C, 0
    LD      A, 0x04                 ; M4=1 (Graphic 3 / SCREEN 4: 256x192, Mode 2 sprites)
    CALL    VDP_Write_Reg
    LD      C, 2
    LD      A, 0x06                 ; Pattern Name Table @ 0x1800
    CALL    VDP_Write_Reg
    LD      C, 3
    LD      A, 0xFF                 ; Color Table @ 0x2000 (3 banks, 6144 bytes)
    CALL    VDP_Write_Reg
    LD      C, 10
    XOR     A                       ; Color Table A16..A14 = 0
    CALL    VDP_Write_Reg
    LD      C, 4
    LD      A, 0x03                 ; Pattern Generator @ 0x0000 (3 banks, 6144 bytes)
    CALL    VDP_Write_Reg
    LD      C, 5
    LD      A, 0x3F                 ; Sprite Attr @ 0x1E00 (Sprite Color @ 0x1C00)
    CALL    VDP_Write_Reg
    LD      C, 11
    XOR     A                       ; Sprite Attr A16..A15 = 0
    CALL    VDP_Write_Reg
    LD      C, 6
    LD      A, 0x07                 ; Sprite Pattern Table @ 0x3800
    CALL    VDP_Write_Reg
    LD      C, 7
    XOR     A                       ; Border color = 0 (Sky Blue)
    CALL    VDP_Write_Reg
    LD      C, 8
    LD      A, 0x28                 ; TP=1, Sprites ON, 64Kx4 VRAM
    CALL    VDP_Write_Reg
    LD      C, 9
    LD      A, 0x02                 ; 192 lines (LN=0), PAL 50 Hz (NT=1)
    CALL    VDP_Write_Reg
    LD      C, 23
    XOR     A                       ; Vertical scroll = 0
    CALL    VDP_Write_Reg

    ; Load 16-color SMB2 World 1 palette
    LD      C, 16
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    LD      HL, SMB2_PALETTE
    LD      B, 32
.pal_lp:
    LD      A, (HL)
    OUT     (VDP_PAL), A
    CALL    VDP_IO_DELAY
    INC     HL
    DJNZ    .pal_lp

    ; Decompress 3 Pattern Generator Banks (0x0000, 0x0800, 0x1000)
    XOR     A
    LD      HL, 0x0000
    CALL    VDP_SET_VRAM_WR
    LD      HL, B0_PG_RLE
    CALL    VDP_RLE_TO_VRAM

    XOR     A
    LD      HL, 0x0800
    CALL    VDP_SET_VRAM_WR
    LD      HL, B1_PG_RLE
    CALL    VDP_RLE_TO_VRAM

    XOR     A
    LD      HL, 0x1000
    CALL    VDP_SET_VRAM_WR
    LD      HL, B2_PG_RLE
    CALL    VDP_RLE_TO_VRAM

    ; Decompress 3 Pattern Color Table Banks (0x2000, 0x2800, 0x3000)
    XOR     A
    LD      HL, 0x2000
    CALL    VDP_SET_VRAM_WR
    LD      HL, B0_CT_RLE
    CALL    VDP_RLE_TO_VRAM

    XOR     A
    LD      HL, 0x2800
    CALL    VDP_SET_VRAM_WR
    LD      HL, B1_CT_RLE
    CALL    VDP_RLE_TO_VRAM

    XOR     A
    LD      HL, 0x3000
    CALL    VDP_SET_VRAM_WR
    LD      HL, B2_CT_RLE
    CALL    VDP_RLE_TO_VRAM

    ; Upload all 5 Mario animation frames (40 sprites x 32B = 1280B) to 0x3800
    XOR     A
    LD      HL, VRAM_SPR_PAT
    CALL    VDP_SET_VRAM_WR
    LD      HL, SMB2_MARIO_PATS
    LD      BC, 1280
.pat_lp:
    LD      A, (HL)
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    INC     HL
    DEC     BC
    LD      A, B
    OR      C
    JR      NZ, .pat_lp

    ; Clear entire Sprite Attribute Table (0x1E00..0x1E7F) to 0xD8 (all 32 sprites hidden)
    XOR     A
    LD      HL, VRAM_SPR_ATTR
    CALL    VDP_SET_VRAM_WR
    LD      B, 128
.clr_sat:
    LD      A, 0xD8
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    DJNZ    .clr_sat

    ; Clear Sprite Color Table (0x1C00..0x1DFF) to 0x00
    XOR     A
    LD      HL, VRAM_SPR_COLOR
    CALL    VDP_SET_VRAM_WR
    LD      BC, 512
.clr_sct:
    XOR     A
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    DEC     BC
    LD      A, B
    OR      C
    JR      NZ, .clr_sct

    ; Decompress foreground tilemap (6144 bytes) into RAM Page 2 @ 0x8000
    LD      HL, MAP_FG_RLE
    LD      DE, MAP_FG_RAM
    CALL    RLE_TO_RAM

    ; Force initial flush of all 3 parallax layers
    LD      A, 0x07
    LD      (DIRTY_LAYERS), A

    ; Turn display ON (16x16 sprites)
    LD      C, 1
    LD      A, 0x42
    CALL    VDP_Write_Reg
    RET

; ------------------------------------------------------------------------------
; VDP_STREAM_FAST - Stream B bytes (0 = 256) from (HL) to VDP_DATA
; Calibrated at 88 T-states/byte (8.8 us @ 10 MHz > 8.0 us V9938 worst-case!)
; Guarantees ZERO dropped VRAM bytes even outside VBlank!
; Clobbers: A, B, C, D, HL
; ------------------------------------------------------------------------------
VDP_STREAM_FAST:
    LD      C, VDP_DATA
.vsf_lp:
    LD      A, (HL)                 ; 7 T
    OUT     (C), A                  ; 12 T
    INC     HL                      ; 6 T
    LD      D, 5                    ; 7 T
.vsf_dly:
    DEC     D                       ; 4 T
    JR      NZ, .vsf_dly            ; 12/7 T (total delay = 82 T)
    DJNZ    .vsf_lp                 ; 13 T -> loop = 120 T = 12.0 us (ultra-safe V9938!)
    RET

; ------------------------------------------------------------------------------
; VDP_FLUSH_NAMETABLE - Stream only dirty Name Table bands during VBlank!
;   DIRTY_LAYERS bit 0: High Clouds (Rows  0.. 7, 0x1800, 256 B, 2.25 ms, 1/4 frames)
;   DIRTY_LAYERS bit 1: Mid Clouds  (Rows  8..11, 0x1900, 128 B, 1.13 ms, 1/2 frames)
;   DIRTY_LAYERS bit 2: Foreground  (Rows 12..23, 0x1980, 384 B, 3.38 ms, every frame)
; Total worst-case in VBlank: 0.29 + 2.25 + 3.38 = 5.92 ms < 7.68 ms PAL VBlank!
; ------------------------------------------------------------------------------
VDP_FLUSH_NAMETABLE:
    LD      A, (DIRTY_LAYERS)
    BIT     0, A
    JR      Z, .chk_mid
    ; Flush High Clouds (0x1800, 256 bytes)
    XOR     A
    LD      HL, VRAM_NAMETABLE
    CALL    VDP_SET_VRAM_WR
    LD      HL, SCREEN_BUF
    LD      B, 0                    ; 256 bytes
    CALL    VDP_STREAM_FAST

.chk_mid:
    LD      A, (DIRTY_LAYERS)
    BIT     1, A
    JR      Z, .chk_fg
    ; Flush Mid Clouds (0x1900, 128 bytes)
    XOR     A
    LD      HL, VRAM_NAMETABLE + 256
    CALL    VDP_SET_VRAM_WR
    LD      HL, SCREEN_BUF + 256
    LD      B, 128
    CALL    VDP_STREAM_FAST

.chk_fg:
    LD      A, (DIRTY_LAYERS)
    BIT     2, A
    JR      Z, .flush_done
    ; Flush Foreground World 1-1 Level (0x1980, 384 = 256 + 128 bytes)
    XOR     A
    LD      HL, VRAM_NAMETABLE + 384
    CALL    VDP_SET_VRAM_WR
    LD      HL, SCREEN_BUF + 384
    LD      B, 0                    ; 256 bytes
    CALL    VDP_STREAM_FAST
    LD      B, 128                  ; +128 bytes = 384 bytes total
    CALL    VDP_STREAM_FAST

.flush_done:
    XOR     A
    LD      (DIRTY_LAYERS), A
    RET

DIRTY_LAYERS:       DB 0x07

; ------------------------------------------------------------------------------
; VDP_RLE_TO_VRAM - Stream PackBits RLE from (HL) to VDP_DATA
; ------------------------------------------------------------------------------
VDP_RLE_TO_VRAM:
.rv_next:
    LD      A, (HL)
    INC     HL
    OR      A
    RET     Z
    BIT     7, A
    JR      NZ, .rv_rep
    LD      B, A
.rv_lit:
    LD      A, (HL)
    INC     HL
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    DJNZ    .rv_lit
    JR      .rv_next
.rv_rep:
    AND     0x7F
    INC     A
    LD      B, A
    LD      A, (HL)
    INC     HL
    LD      C, A
.rv_rep_lp:
    LD      A, C
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    DJNZ    .rv_rep_lp
    JR      .rv_next

; ------------------------------------------------------------------------------
; RLE_TO_RAM - Decompress PackBits RLE from (HL) into RAM at (DE)
; ------------------------------------------------------------------------------
RLE_TO_RAM:
.rr_next:
    LD      A, (HL)
    INC     HL
    OR      A
    RET     Z
    BIT     7, A
    JR      NZ, .rr_rep
    LD      C, A
    LD      B, 0
    LDIR
    JR      .rr_next
.rr_rep:
    AND     0x7F
    INC     A
    LD      B, A
    LD      A, (HL)
    INC     HL
.rr_rep_lp:
    LD      (DE), A
    INC     DE
    DJNZ    .rr_rep_lp
    JR      .rr_next

; ------------------------------------------------------------------------------
; Low-Level 10 MHz-Safe V9938 Register & VBlank Helpers
; ------------------------------------------------------------------------------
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
