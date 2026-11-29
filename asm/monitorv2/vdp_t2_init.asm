; V9938 VDP Mode Text 2 Initialisation Routines


    IFNDEF __VDP_T2_INIT__
    DEFINE __VDP_T2_INIT__ 1


  include "../lib/vdp_core.asm"

VDP_T2_Init:
    LD      C, 0        ; R#0: Mode set register
    LD      A, 0x04 ;
    CALL    VDP_Write_Reg

    LD      C, 1
    LD      A, 0x50     ; BL:screen enabled, M1: Mode Text 1 or 2
    CALL    VDP_Write_Reg

    LD      C, 8
    LD      A, 0x0A     ; VR: VRAM 64k*4b - sprite disabled
    CALL    VDP_Write_Reg

    LD      C, 9
    LD      A, 0x82     ; LN bit set (8x) - RGB output : NTSC x0, PAL x2
    CALL    VDP_Write_Reg

    LD      C, 2
    LD      A, 0x03     ; Pattern Name Table at 0x0000
    CALL    VDP_Write_Reg
    LD      C, 3
    LD      A, 0x2F     ; Color Table at 0x0A00
    CALL    VDP_Write_Reg
    LD      C, 10
    LD      A, 0x00     ; Color Table at 0x0A00
    CALL    VDP_Write_Reg

    LD      C, 4
    LD      A, 0x02     ; Pattern Generator at 0x0800
    CALL    VDP_Write_Reg

; Initialize Color Palette
    CALL Init_Color_Palette
    LD      C, 7
    LD      A, 0xF4         ; Text color: white (F) on blue (4)
    CALL    VDP_Write_Reg

; Initialize Pattern Generator Table
    CALL Init_Pattern_Generator_Table

    ; R#12: Text blink color
    LD C, 12
    LD A, 0x4F
    CALL VDP_Write_Reg

    ; R#13: Blink rate
    LD C, 13  
    LD A, 0x23
    CALL VDP_Write_Reg

    ; R#19: Interrupt line position (set to avoid issues)
    LD C, 19
    LD A, 0x00
    CALL VDP_Write_Reg

    LD C, 45
    LD A, 0x00 ; Video RAM standard
    CALL VDP_Write_Reg

    RET

Init_Color_Palette:
    PUSH AF
    PUSH BC
    PUSH HL

    LD HL, COLOR_PALETTE
    LD B, 16 ; 16 colors
.paletteLoop:
    LD C, 16
    LD A, (HL) ; palette idx 4
    CALL VDP_Write_Reg
    INC HL
    LD A, (HL)
    OUT (VDP_PAL_REG), A
    INC HL
    LD A, (HL)
    OUT (VDP_PAL_REG), A
    INC HL
    DJNZ .paletteLoop
    POP HL
    POP BC
    POP AF
    RET


Init_Pattern_Generator_Table:
    PUSH AF
    PUSH BC
    PUSH DE
    PUSH HL

    ; 1. Load Font 0 (Box-Drawing @ 0x80-0x9F) into VRAM 0x1000 (R#4 = 2, default)
    LD HL, PATTERN_GENERATOR_BASE_ADDR
    LD A, VRAM_WRITE_MODE
    CALL VDP_Set_VRAM_Address
    LD HL, Pattern_Generator_Table
    LD BC, 2048
    CALL .copy_font_bytes

    ; 2. Preload Font 1 (Semigraphics @ 0x80-0x9F) into VRAM 0x1800 (R#4 = 3)
    LD HL, PATTERN_GENERATOR_BASE_ADDR + 0x0800
    LD A, VRAM_WRITE_MODE
    CALL VDP_Set_VRAM_Address
    ; 0x00..0x7F (1024 bytes)
    LD HL, Pattern_Generator_Table
    LD BC, 1024
    CALL .copy_font_bytes
    ; 0x80..0x9F (256 bytes from Semigraphics_Table)
    LD HL, Semigraphics_Table
    LD BC, 256
    CALL .copy_font_bytes
    ; 0xA0..0xFF (768 bytes)
    LD HL, Pattern_Generator_Table + (0xA0 * 8)
    LD BC, 768
    CALL .copy_font_bytes

    POP HL
    POP DE
    POP BC
    POP AF
    RET

.copy_font_bytes:
    LD A, (HL)
    OUT (VRAM_DATA), A
    NOP7
    INC HL
    DEC BC
    LD A, B
    OR C
    JR NZ, .copy_font_bytes
    RET


COLOR_PALETTE:
    DB 0x00, 0x00, 0x00 ; Color 0: Transparent
    DB 0x01, 0x00, 0x00 ; Color 1: Black
    DB 0x02, 0x11, 0x06 ; Color 2: Green
    DB 0x03, 0x44, 0x07 ; Color 3: Light Green
    DB 0x04, 0x17, 0x01 ; Color 4: Dark Blue
    DB 0x05, 0x27, 0x03 ; Color 5: Light Blue   
    DB 0x06, 0x51, 0x01 ; Color 6: Dark Red 
    DB 0x07, 0x27, 0x06 ; Color 7: Cyan
    DB 0x08, 0x71, 0x01 ; Color 8: Red
    DB 0x09, 0x73, 0x03 ; Color 9: Light Red
    DB 0x0A, 0x61, 0x06 ; Color 10: Dark Yellow
    DB 0x0B, 0x70, 0x03 ; Color 11: Orange
    DB 0x0C, 0x11, 0x04 ; Color 12: Dark Green  
    DB 0x0D, 0x65, 0x02 ; Color 13: Magenta
    DB 0x0E, 0x55, 0x05 ; Color 14: Grey
    DB 0x0F, 0x77, 0x07 ; Color 15: White

; CR_LF:
;     DB 0x0A, 0x0D, 0x00 ; Carriage return + line feed

; Msg_VDP_T2_Init:
;     DB "V9938 - TEXT2 Mode Initialised", 0x0D, 0x0A,0x00 
; Msg_VDP_Pattern_Generator_Init:
;     DB "V9938 - Pattern Generator Initialised", 0x0D, 0x0A,0x00 
; Msg_VDP_Pattern_Layout_Init:
;     DB "V9938 - Pattern Layout Initialised", 0x0D, 0x0A,0x00 
; Msg_VDP_ColorMap_Init:
;     DB "V9938 - ColorMap Initialised", 0x0D, 0x0A,0x00 


    include "../lib/char_pattern_table.inc"
    
    ENDIF