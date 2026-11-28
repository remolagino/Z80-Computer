; ==============================================================================
; charmap.asm - V9938 Text 2 Full Character Map Viewer (0x00 - 0xFF)
; Displays all 256 raw VRAM character glyphs with their 2-digit hex code beside
; each glyph (16 rows x 16 cols = 80x16), then waits for any key to exit.
; Links against Monitor v2 ROM Jump Table (0x3E00) via jumpTable.inc
; Assembler: sjasmplus
; ==============================================================================

    ORG     0x4000
    JP      CHARMAP_MAIN

    INCLUDE "../monitorv2/memoryMapv2.inc"
    INCLUDE "../jumpTable.inc"

STREAM_OUT_VDP      EQU 0x02
STREAM_IN_SERIAL    EQU 0x10
STREAM_IN_KEYBOARD  EQU 0x20

PutS                EQU JT_PutS
GetC                EQU JT_GetC
VDP_Clear_Screen    EQU JT_VDP_Clear_Screen
VDP_putC_VRAM       EQU JT_VDP_putC_VRAM
Bin2Hex_DE          EQU JT_Bin2Hex_DE

; ------------------------------------------------------------------------------
; Main Entry Point
; ------------------------------------------------------------------------------
CHARMAP_MAIN:
    ; Save STDIO stream config; enable VDP output + BOTH keyboard & serial input
    LD      A, (STDIO_STREAM_SELECT)
    LD      (SAVED_STDIO), A
    LD      A, STREAM_OUT_VDP | STREAM_IN_KEYBOARD | STREAM_IN_SERIAL
    LD      (STDIO_STREAM_SELECT), A
    XOR     A
    LD      (STDIO_DEAD_KEY), A

    CALL    VDP_Clear_Screen

    ; Header
    LD      HL, 0
    LD      DE, STR_TITLE
    CALL    PutS

    LD      HL, 2 * 80
    LD      DE, STR_COL_HDR
    CALL    PutS

    LD      HL, 3 * 80
    LD      DE, STR_SEP
    CALL    PutS

    ; Draw all 256 glyphs: 16 rows (rows 4..19) x 16 columns (5 chars/cell = 80)
    ; Cell format: "HH G " where HH = hex code, G = raw VRAM glyph
    LD      HL, 4 * 80              ; Start at Row 4, Col 0
    XOR     A                       ; Start at char code 0x00
    LD      (CUR_CHAR), A

.char_loop:
    ; Format CUR_CHAR into HEX_BUF (2 ASCII hex chars)
    LD      A, (CUR_CHAR)
    LD      DE, HEX_BUF
    CALL    Bin2Hex_DE

    ; Write high hex digit
    LD      A, (HEX_BUF)
    CALL    VDP_putC_VRAM
    INC     HL

    ; Write low hex digit
    LD      A, (HEX_BUF + 1)
    CALL    VDP_putC_VRAM
    INC     HL

    ; Space between hex code and glyph
    LD      A, ' '
    CALL    VDP_putC_VRAM
    INC     HL

    ; Write raw glyph directly to VRAM (so 0x00..0x1F render their font glyph)
    LD      A, (CUR_CHAR)
    CALL    VDP_putC_VRAM
    INC     HL

    ; Trailing space separator
    LD      A, ' '
    CALL    VDP_putC_VRAM
    INC     HL

    ; Next character (0x00..0xFF)
    LD      A, (CUR_CHAR)
    INC     A
    LD      (CUR_CHAR), A
    JR      NZ, .char_loop

    ; Footer
    LD      HL, 20 * 80
    LD      DE, STR_SEP
    CALL    PutS

    LD      HL, 21 * 80
    LD      DE, STR_FOOTER
    CALL    PutS

    ; Wait for any key press (keyboard or serial)
.wait_key:
    CALL    GetC
    OR      A
    JR      Z, .wait_key

    ; Clean exit back to Monitor v2
    CALL    VDP_Clear_Screen
    LD      HL, 0x0000
    LD      (CURSOR_IDX), HL
    LD      A, (SAVED_STDIO)
    LD      (STDIO_STREAM_SELECT), A
    RET

; ------------------------------------------------------------------------------
; Strings & Variables
; ------------------------------------------------------------------------------
STR_TITLE:
    DB "  V9938 TEXT 2 CHARACTER MAP (0x00 - 0xFF)       [Press any key to exit]", 0
STR_COL_HDR:
    DB "   0    1    2    3    4    5    6    7    8    9    A    B    C    D    E    F", 0
STR_SEP:
    DB "--------------------------------------------------------------------------------", 0
STR_FOOTER:
    DB "  Format: [HEX] [GLYPH]   (raw VRAM pattern codes 0x00..0xFF)", 0

SAVED_STDIO:    DB 0
CUR_CHAR:       DB 0
HEX_BUF:        DS 3
