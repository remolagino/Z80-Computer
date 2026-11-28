; ==============================================================================
; ym_synth.asm - Interactive YM3812 OPL2 Synth Patch Editor & 9-Voice Piano
; Target: Z80 @ 10 MHz, Yamaha V9938 (80x24 Text 2 with hardware blink),
;         Yamaha YM3812 (OPL2) @ Ports 0x50/0x51, Native Matrix Keyboard
; Links against Monitor v2 ROM Jump Table (0x3E00) via jumpTable.inc
; Assembler: sjasmplus
; ==============================================================================

    ORG     0x4000
    JP      SYNTH_MAIN

    INCLUDE "../monitorv2/memoryMapv2.inc"
    INCLUDE "../jumpTable.inc"

; Hardware & Key Constants (all VDP/STDIO routines live in Monitor v2 ROM)
VRAM_DATA                   EQU 0x40
VRAM_ADDR                   EQU 0x41
VRAM_WRITE_MODE             EQU 0x40
COLOR_TABLE_BASE_ADDR       EQU 0x0A00
STREAM_OUT_VDP              EQU 0x02

INSERT_KEY_CODE             EQU 0x05
BKSP_KEY_CODE               EQU 0x08
TAB_KEY_CODE                EQU 0x09
ENTER_KEY_CODE              EQU 0x0D
CAPSLOCK_KEY_CODE           EQU 0x0E
UP_KEY_CODE                 EQU 0x11
LEFT_KEY_CODE               EQU 0x12
DOWN_KEY_CODE               EQU 0x13
RIGHT_KEY_CODE              EQU 0x14
ESC_KEY_CODE                EQU 0x1B
DELETE_KEY_CODE             EQU 0x7F

; V9938 Text 2 Graphical Characters (verified from char_pattern_table.inc)
CH_H                        EQU 0x80    ; Horizontal line
CH_V                        EQU 0x81    ; Vertical line
CH_TL                       EQU 0x82    ; Top-left corner
CH_TR                       EQU 0x83    ; Top-right corner
CH_BL                       EQU 0x84    ; Bottom-left corner
CH_BR                       EQU 0x85    ; Bottom-right corner
CH_LT                       EQU 0x86    ; Left T-junction
CH_RT                       EQU 0x87    ; Right T-junction
CH_TT                       EQU 0x88    ; Top T-junction
CH_BT                       EQU 0x89    ; Bottom T-junction
CH_CR                       EQU 0x8A    ; Cross junction
CH_CIRC                     EQU 0x8E    ; Hollow circle (OFF)
CH_BUL                      EQU 0x8F    ; Filled circle (ON)
CH_DOT                      EQU 0x91    ; Small centered dot
CH_NOTE                     EQU 0x99    ; Eighth note
CH_MUS                      EQU 0x9A    ; Beamed eighth notes
CH_SUP2                     EQU 0xB2    ; Superscript 2 (Quit key)

; Map VDP/STDIO calls directly to Monitor v2 ROM Jump Table
PutC                        EQU JT_PutC
PutS                        EQU JT_PutS
VDP_Clear_Screen            EQU JT_VDP_Clear_Screen
VDP_Set_VRAM_Address        EQU JT_VDP_Set_VRAM_Address
VDP_putC_VRAM               EQU JT_VDP_putC_VRAM
Bin2Hex_DE                  EQU JT_Bin2Hex_DE

    INCLUDE "mkeyboard.asm"
    INCLUDE "ym3812driver.asm"
    INCLUDE "ym3812_gm_bank.inc"

; ------------------------------------------------------------------------------
; UI & Parameter Constants
; ------------------------------------------------------------------------------
PARAM_COUNT         EQU 29          ; 0=Preset, 1..4=Global, 5..16=Mod, 17..28=Car
GM_PER_PAGE         EQU 54          ; 18 rows * 3 columns
GM_ROWS             EQU 18
GM_FIRST_ROW        EQU 4

; Special PATCH_OFF codes in PARAM_TABLE
OFF_PRESET          EQU 0xFE
OFF_OCTAVE          EQU 0xFD
OFF_DEPTH           EQU 0xFC

; Value Format codes
FMT_BOOL            EQU 0           ; "0 (OFF) " / "1 (ON)  "
FMT_DEC             EQU 1           ; 2-digit decimal
FMT_WAVE            EQU 2           ; "0 Sine  " / "1 Half  " / "2 Abs   " / "3 Qtr   "
FMT_ALGO            EQU 3           ; "0 (FM)  " / "1 (ADD) "
FMT_PRESET          EQU 4           ; "[NNN] Name..."
FMT_DEPTH           EQU 5           ; "0/0" .. "AM/VB"

; ------------------------------------------------------------------------------
; Main Entry Point
; ------------------------------------------------------------------------------
SYNTH_MAIN:
    ; Save STDIO config and switch to fast VDP-only output
    LD      A, (STDIO_STREAM_SELECT)
    LD      (SAVED_STDIO), A
    LD      A, STREAM_OUT_VDP
    LD      (STDIO_STREAM_SELECT), A

    CALL    mKeyboard_Init
    LD      HL, SYNTH_ON_KEY_DOWN
    LD      (M_KEYBOARD_ONKEYPRESSED_HANDLER), HL
    LD      HL, SYNTH_ON_KEY_UP
    LD      (M_KEYBOARD_ONKEYRELEASED_HANDLER), HL

    CALL    YM_RESET
    CALL    YM_INIT_CHANNELS

    ; Point all 9 channels to our live editable ACTIVE_PATCH buffer
    CALL    BIND_ACTIVE_PATCH_ALL_CH

    ; Initialize state: Preset 0 (Acoustic Grand Piano), Octave 3, Depth 0
    XOR     A
    LD      (CUR_PRESET), A
    LD      (CUR_DEPTH), A
    LD      (CUR_PARAM), A
    LD      (UI_MODE), A            ; 0 = Patch Editor, 1 = GM Picker
    LD      (GM_PAGE_START), A
    LD      A, 3
    LD      (CUR_OCTAVE), A

    ; Load GM Preset 0 into ACTIVE_PATCH & push to YM3812
    XOR     A
    CALL    LOAD_GM_PRESET
    CALL    DRAW_EDITOR_SCREEN

; ------------------------------------------------------------------------------
; Main Loop (scans matrix keyboard for polyphonic notes + UI keys)
; ------------------------------------------------------------------------------
.main_loop:
    CALL    mKeyboard_Scan
    JP      NC, .main_loop

    ; Clean exit back to Monitor v2
    CALL    YM_RESET
    CALL    VDP_Clear_Screen
    LD      HL, 0x0000
    LD      (CURSOR_IDX), HL
    LD      A, (SAVED_STDIO)
    LD      (STDIO_STREAM_SELECT), A
    RET

; ------------------------------------------------------------------------------
; Matrix Keyboard Event Handlers
; Input: IX points to decoded key byte in M_DECODE_MATRIX / M_CTRL_KEYS_MATRIX
; ------------------------------------------------------------------------------
SYNTH_ON_KEY_DOWN:
    LD      A, (IX)
    CP      0xB2                    ; '^2' (ISO-8859-1 / Latin-1) -> Quit
    JR      Z, .quit_synth
    CP      '*'
    JR      Z, .ignore_key

    ; Direct octave control on AZERTY )/] (dec) and =/} (inc) in both modes
    CP      ')'
    JR      Z, .oct_dec
    CP      '='
    JR      Z, .oct_inc

    ; Live polyphonic piano keys: 'a'..'r' work in BOTH Editor and GM Picker!
    CP      'a'
    JR      C, .ui_key
    CP      'r' + 1
    JR      NC, .ui_key
    CALL    PLAY_PIANO_NOTE
    OR      A                       ; Clear Carry (keep running)
    RET

.oct_dec:
    LD      A, (CUR_OCTAVE)
    OR      A
    JR      Z, .ignore_key
    DEC     A
    JR      .oct_apply
.oct_inc:
    LD      A, (CUR_OCTAVE)
    CP      7
    JR      NC, .ignore_key
    INC     A
.oct_apply:
    LD      (CUR_OCTAVE), A
    LD      A, (UI_MODE)
    OR      A
    JR      NZ, .ignore_key
    LD      A, 1                    ; Param 1 = Octave
    CALL    DRAW_PARAM_VALUE
    OR      A
    RET

.ui_key:
    LD      B, A
    LD      A, (UI_MODE)
    OR      A
    LD      A, B
    JP      NZ, GM_PICKER_KEY
    JP      EDITOR_KEY

.quit_synth:
    SCF                             ; Set Carry -> exit main loop
    RET
.ignore_key:
    OR      A
    RET

SYNTH_ON_KEY_UP:
    LD      A, (IX)
    CP      'a'
    JR      C, .up_done
    CP      'r' + 1
    JR      NC, .up_done
    CALL    STOP_PIANO_NOTE
.up_done:
    OR      A                       ; Clear Carry
    RET

; ------------------------------------------------------------------------------
; Live 9-Voice Polyphonic Piano Note On / Off
; ------------------------------------------------------------------------------
PLAY_PIANO_NOTE:
    PUSH    BC
    PUSH    DE
    LD      B, A
    CALL    YM_CHANNEL_SELECT
    JR      C, .pn_done
    LD      C, A                    ; Channel 0..8
    LD      A, B
    SUB     'a'                     ; Semitone 0..17
    LD      E, A
    LD      A, (CUR_OCTAVE)
    LD      B, A
    CALL    YM_SET_FREQ
    CALL    YM_GATE_ON
.pn_done:
    POP     DE
    POP     BC
    RET

STOP_PIANO_NOTE:
    PUSH    BC
    CALL    YM_CHANNEL_DESELECT
    JR      C, .sn_done
    LD      C, A
    CALL    YM_GATE_OFF
.sn_done:
    POP     BC
    RET

; ------------------------------------------------------------------------------
; Patch Editor Key Handling (UI_MODE == 0)
; ------------------------------------------------------------------------------
EDITOR_KEY:
    CP      TAB_KEY_CODE
    JP      Z, ENTER_GM_PICKER
    CP      ENTER_KEY_CODE
    JP      Z, .ed_enter
    CP      DOWN_KEY_CODE
    JR      Z, .ed_down
    CP      UP_KEY_CODE
    JR      Z, .ed_up
    CP      RIGHT_KEY_CODE
    JP      Z, .ed_inc
    CP      LEFT_KEY_CODE
    JP      Z, .ed_dec
    CP      INSERT_KEY_CODE
    JR      Z, .ed_swap_col
    CP      DELETE_KEY_CODE
    JR      Z, .ed_swap_col
    CP      BKSP_KEY_CODE
    JR      Z, .ed_swap_col
    OR      A
    RET

.ed_enter:
    LD      A, (CUR_PARAM)
    OR      A
    JP      Z, ENTER_GM_PICKER      ; Enter on Preset -> open GM Picker
    JR      .ed_inc                 ; Enter on any other param -> increment/toggle

.ed_down:
    LD      A, (CUR_PARAM)
    LD      (OLD_PARAM), A
    INC     A
    CP      PARAM_COUNT
    JR      C, .ed_move
    XOR     A
    JR      .ed_move

.ed_up:
    LD      A, (CUR_PARAM)
    LD      (OLD_PARAM), A
    OR      A
    JR      NZ, .ed_up_dec
    LD      A, PARAM_COUNT
.ed_up_dec:
    DEC     A
    JR      .ed_move

.ed_swap_col:
    ; Jump between Modulator (5..16) and Carrier (17..28) on same row
    LD      A, (CUR_PARAM)
    LD      (OLD_PARAM), A
    CP      5
    JR      C, .ed_swap_glob
    CP      17
    JR      C, .ed_to_car
    SUB     12
    JR      .ed_move
.ed_to_car:
    ADD     A, 12
    JR      .ed_move
.ed_swap_glob:
    OR      A
    JR      Z, .ed_done
    ; Swap 1<->2 (Octave<->Algo), 3<->4 (Feedback<->Depth)
    CP      1
    JR      Z, .sg_2
    CP      2
    JR      Z, .sg_1
    CP      3
    JR      Z, .sg_4
    LD      A, 3
    JR      .ed_move
.sg_2:
    LD      A, 2
    JR      .ed_move
.sg_1:
    LD      A, 1
    JR      .ed_move
.sg_4:
    LD      A, 4
    JR      .ed_move

.ed_move:
    LD      (CUR_PARAM), A
    LD      A, (OLD_PARAM)
    LD      C, 0
    CALL    SET_PARAM_BLINK
    LD      A, (CUR_PARAM)
    LD      C, 1
    CALL    SET_PARAM_BLINK
.ed_done:
    OR      A
    RET

.ed_inc:
    LD      B, 1                    ; +1
    JR      .ed_adjust
.ed_dec:
    LD      B, 0xFF                 ; -1
.ed_adjust:
    LD      A, (CUR_PARAM)
    CALL    ADJUST_PARAM
    LD      A, (CUR_PARAM)
    OR      A
    JR      NZ, .ed_redraw_one
    ; Preset changed -> redraw ALL values + raw regs!
    CALL    DRAW_ALL_VALUES
    JR      .ed_done
.ed_redraw_one:
    CALL    DRAW_PARAM_VALUE
    CALL    DRAW_RAW_REGS
    OR      A
    RET

; ------------------------------------------------------------------------------
; GM Instrument Picker Mode (UI_MODE == 1) - 3-Column Blinking List (128 GM)
; ------------------------------------------------------------------------------
ENTER_GM_PICKER:
    LD      A, 1
    LD      (UI_MODE), A
    CALL    SYNC_GM_PAGE
    CALL    DRAW_GM_SCREEN
    OR      A
    RET

GM_PICKER_KEY:
    CP      ENTER_KEY_CODE
    JR      Z, .gm_exit
    CP      TAB_KEY_CODE
    JR      Z, .gm_exit
    CP      DOWN_KEY_CODE
    JR      Z, .gm_down
    CP      UP_KEY_CODE
    JR      Z, .gm_up
    CP      RIGHT_KEY_CODE
    JR      Z, .gm_right
    CP      LEFT_KEY_CODE
    JR      Z, .gm_left
    OR      A
    RET

.gm_exit:
    XOR     A
    LD      (UI_MODE), A
    CALL    DRAW_EDITOR_SCREEN
    OR      A
    RET

.gm_down:
    LD      A, (CUR_PRESET)
    LD      (OLD_PRESET), A
    INC     A
    AND     0x7F                    ; Wrap 0..127
    JR      .gm_apply

.gm_up:
    LD      A, (CUR_PRESET)
    LD      (OLD_PRESET), A
    DEC     A
    AND     0x7F                    ; Wrap 0..127
    JR      .gm_apply

.gm_right:
    LD      A, (CUR_PRESET)
    LD      (OLD_PRESET), A
    ADD     A, GM_ROWS
    CP      YM_GM_COUNT
    JR      C, .gm_apply
    LD      A, YM_GM_COUNT - 1
    JR      .gm_apply

.gm_left:
    LD      A, (CUR_PRESET)
    LD      (OLD_PRESET), A
    SUB     GM_ROWS
    JR      NC, .gm_apply
    XOR     A

.gm_apply:
    LD      (CUR_PRESET), A
    ; Live-load preset so user can audition notes right from the GM list!
    CALL    LOAD_GM_PRESET

    LD      A, (GM_PAGE_START)
    LD      C, A
    CALL    SYNC_GM_PAGE
    LD      A, (GM_PAGE_START)
    CP      C
    JR      Z, .gm_fast_blink
    CALL    DRAW_GM_SCREEN
    OR      A
    RET
.gm_fast_blink:
    LD      A, (OLD_PRESET)
    LD      C, 0
    CALL    SET_GM_BLINK
    LD      A, (CUR_PRESET)
    LD      C, 1
    CALL    SET_GM_BLINK
    OR      A
    RET

; ------------------------------------------------------------------------------
; Patch Management: Bind / Load GM Preset / Push to All 9 YM3812 Channels
; ------------------------------------------------------------------------------
BIND_ACTIVE_PATCH_ALL_CH:
    PUSH    BC
    PUSH    DE
    PUSH    IX
    LD      IX, YM_CHANNEL_1
    LD      DE, YM3812_STRUCT
    LD      B, 9
.bind_lp:
    LD      (IX + YM3812_STRUCT.INSTRUMENT), LOW ACTIVE_PATCH
    LD      (IX + YM3812_STRUCT.INSTRUMENT + 1), HIGH ACTIVE_PATCH
    ADD     IX, DE
    DJNZ    .bind_lp
    POP     IX
    POP     DE
    POP     BC
    RET

; Input: A = GM preset index (0..127)
LOAD_GM_PRESET:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL
    LD      (CUR_PRESET), A
    CALL    GET_GM_ENTRY_HL         ; HL = YM_GM_BANK + A * 32
    LD      DE, ACTIVE_PATCH
    LD      BC, YM3812_INSTRUMENT   ; 11 bytes
    LDIR
    CALL    APPLY_PATCH_ALL_CH
    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

; Pushes ACTIVE_PATCH to all 9 YM3812 channels + Reg 0xBD (AM/VIB depth)
APPLY_PATCH_ALL_CH:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    IX
    LD      IX, YM_CHANNEL_1
    LD      DE, YM3812_STRUCT
    LD      B, 9
.ap_lp:
    CALL    YM_SET_INSTRUMENT
    ADD     IX, DE
    DJNZ    .ap_lp
    ; Write global AM/VIB depth (Reg 0xBD bits 7..6)
    LD      A, (CUR_DEPTH)
    RRCA
    RRCA                            ; bits 1..0 -> bits 7..6
    AND     0xC0
    LD      C, A
    LD      A, 0xBD
    CALL    YM_WRITE
    POP     IX
    POP     DE
    POP     BC
    POP     AF
    RET

; Input: A = GM index (0..127) -> Output: HL = YM_GM_BANK + A * 32
GET_GM_ENTRY_HL:
    LD      L, A
    LD      H, 0
    ADD     HL, HL                  ; *2
    ADD     HL, HL                  ; *4
    ADD     HL, HL                  ; *8
    ADD     HL, HL                  ; *16
    ADD     HL, HL                  ; *32
    LD      DE, YM_GM_BANK
    ADD     HL, DE
    RET

; ------------------------------------------------------------------------------
; Parameter Table Helpers (GET_PARAM_DESC, READ_PARAM_VAL, ADJUST_PARAM)
; Descriptor (6 bytes): [PATCH_OFF, SHIFT, MASK, ROW, COL_BYTE, FMT]
; ------------------------------------------------------------------------------
; Input: A = param index (0..28) -> Output: IY = &PARAM_TABLE[A]
GET_PARAM_DESC:
    PUSH    DE
    PUSH    HL
    LD      L, A
    LD      H, 0
    ADD     HL, HL                  ; *2
    LD      D, H
    LD      E, L
    ADD     HL, HL                  ; *4
    ADD     HL, DE                  ; *6
    LD      DE, PARAM_TABLE
    ADD     HL, DE
    PUSH    HL
    POP     IY
    POP     HL
    POP     DE
    RET

; Input: IY = param descriptor -> Output: A = current field value
READ_PARAM_VAL:
    PUSH    BC
    PUSH    HL
    LD      A, (IY + 0)             ; PATCH_OFF
    CP      OFF_PRESET
    JR      NZ, .rp_not_pre
    LD      A, (CUR_PRESET)
    JR      .rp_ret
.rp_not_pre:
    CP      OFF_OCTAVE
    JR      NZ, .rp_not_oct
    LD      A, (CUR_OCTAVE)
    JR      .rp_ret
.rp_not_oct:
    CP      OFF_DEPTH
    JR      NZ, .rp_patch
    LD      A, (CUR_DEPTH)
    JR      .rp_ret
.rp_patch:
    LD      HL, ACTIVE_PATCH
    ADD     A, L
    LD      L, A
    JR      NC, .rp_ld
    INC     H
.rp_ld:
    LD      A, (HL)                 ; raw register byte
    LD      B, (IY + 1)             ; shift count
    INC     B
    DEC     B
    JR      Z, .rp_mask
.rp_sh:
    SRL     A
    DJNZ    .rp_sh
.rp_mask:
    AND     (IY + 2)                ; mask
.rp_ret:
    POP     HL
    POP     BC
    RET

; Input: A = param index, B = delta (+1 or -1 = 0xFF)
ADJUST_PARAM:
    PUSH    BC
    PUSH    DE
    PUSH    HL
    PUSH    IY
    CALL    GET_PARAM_DESC          ; IY = descriptor
    CALL    READ_PARAM_VAL          ; A = current value
    LD      C, (IY + 2)             ; C = max value (mask: 1,3,7,15,63,127)
    ADD     A, B
    AND     C                       ; Clean wrap 0..max (all max+1 are powers of 2!)
    LD      D, A                    ; D = new value

    LD      A, (IY + 0)             ; PATCH_OFF
    CP      OFF_PRESET
    JR      NZ, .ap_not_pre
    LD      A, D
    CALL    LOAD_GM_PRESET
    JR      .ap_done
.ap_not_pre:
    CP      OFF_OCTAVE
    JR      NZ, .ap_not_oct
    LD      A, D
    LD      (CUR_OCTAVE), A
    JR      .ap_done
.ap_not_oct:
    CP      OFF_DEPTH
    JR      NZ, .ap_patch
    LD      A, D
    LD      (CUR_DEPTH), A
    CALL    APPLY_PATCH_ALL_CH
    JR      .ap_done
.ap_patch:
    ; Compute HL = &ACTIVE_PATCH[PATCH_OFF]
    LD      HL, ACTIVE_PATCH
    ADD     A, L
    LD      L, A
    JR      NC, .ap_addr
    INC     H
.ap_addr:
    ; Shift mask C and new value D left by (IY + 1)
    LD      B, (IY + 1)
    INC     B
    DEC     B
    JR      Z, .ap_write
.ap_shl:
    SLA     C
    SLA     D
    DJNZ    .ap_shl
.ap_write:
    LD      A, C
    CPL                             ; ~shifted_mask
    AND     (HL)                    ; clear old field bits
    OR      D                       ; insert new field bits
    LD      (HL), A
    CALL    APPLY_PATCH_ALL_CH
.ap_done:
    POP     IY
    POP     HL
    POP     DE
    POP     BC
    RET

; ------------------------------------------------------------------------------
; Editor Screen Rendering
; ------------------------------------------------------------------------------
DRAW_EDITOR_SCREEN:
    CALL    VDP_Clear_Screen

    ; Row 0: Top box border
    LD      HL, 0
    LD      DE, STR_BOX_TOP
    CALL    PutS
    ; Row 1: Title & controls
    LD      HL, 80
    LD      DE, STR_TITLE
    CALL    PutS
    ; Row 2: Header / Global divider
    LD      HL, 2 * 80
    LD      DE, STR_BOX_MID
    CALL    PutS

    ; Rows 3..5: Global parameter box side walls (cols 0 and 79)
    LD      HL, 3 * 80
    LD      B, 3
.glob_walls:
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    PUSH    HL
    LD      DE, 79
    ADD     HL, DE
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    POP     HL
    LD      DE, 80
    ADD     HL, DE
    DJNZ    .glob_walls

    ; Row 3: Preset label
    LD      HL, 3 * 80 + 2
    LD      DE, STR_LBL_PRESET
    CALL    PutS
    ; Row 4: Octave + Algorithm labels
    LD      HL, 4 * 80 + 2
    LD      DE, STR_LBL_OCT
    CALL    PutS
    LD      HL, 4 * 80 + 30
    LD      DE, STR_LBL_ALGO
    CALL    PutS
    ; Row 5: Feedback + AM/VIB Depth labels
    LD      HL, 5 * 80 + 2
    LD      DE, STR_LBL_FB
    CALL    PutS
    LD      HL, 5 * 80 + 30
    LD      DE, STR_LBL_DEPTH
    CALL    PutS
    ; Row 6: Table header
    LD      HL, 6 * 80
    LD      DE, STR_TBL_HDR
    CALL    PutS
    ; Row 7: Table divider
    LD      HL, 7 * 80
    LD      DE, STR_TBL_SEP
    CALL    PutS

    ; Rows 8..19: 12 Operator Parameter Labels + vertical dividers at cols 46 & 79
    LD      HL, 8 * 80
    LD      DE, STR_OP_LABELS
    LD      B, 12
.lbl_lp:
    PUSH    BC
    PUSH    HL
    CALL    PutS
    POP     HL
    PUSH    HL
    PUSH    DE
    LD      DE, 46
    ADD     HL, DE
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    LD      DE, 33                  ; 46 + 33 = 79
    ADD     HL, DE
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    POP     DE
    POP     HL
    LD      BC, 80
    ADD     HL, BC
    ; Advance DE past NUL to next label
.skip_lbl:
    LD      A, (DE)
    INC     DE
    OR      A
    JR      NZ, .skip_lbl
    POP     BC
    DJNZ    .lbl_lp

    ; Row 20: Table bottom / Raw regs divider
    LD      HL, 20 * 80
    LD      DE, STR_TBL_BOT
    CALL    PutS
    ; Row 21: Raw regs side wall at col 79 (col 0 is in STR_RAW_M)
    LD      HL, 21 * 80 + 79
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    ; Row 22: Bottom box border
    LD      HL, 22 * 80
    LD      DE, STR_BOX_BOT
    CALL    PutS
    ; Row 23: Piano & shortcut help footer
    LD      HL, 23 * 80
    LD      DE, STR_EDIT_HELP
    CALL    PutS

    CALL    DRAW_ALL_VALUES

    ; Enable hardware blink on active parameter
    LD      A, (CUR_PARAM)
    LD      C, 1
    CALL    SET_PARAM_BLINK
    RET

DRAW_ALL_VALUES:
    XOR     A
.dav_lp:
    PUSH    AF
    CALL    DRAW_PARAM_VALUE
    POP     AF
    INC     A
    CP      PARAM_COUNT
    JR      C, .dav_lp
    CALL    DRAW_RAW_REGS
    RET

; Draws parameter A's formatted value at its (ROW, COL_BYTE * 8) screen cell
DRAW_PARAM_VALUE:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL
    PUSH    IY

    CALL    GET_PARAM_DESC          ; IY = descriptor
    CALL    READ_PARAM_VAL          ; A = value
    LD      B, A                    ; B = value

    ; Compute VDP screen offset HL = ROW * 80 + COL_BYTE * 8
    LD      A, (IY + 3)             ; ROW
    CALL    ROW_TIMES_80            ; HL = ROW * 80
    LD      A, (IY + 4)             ; COL_BYTE
    ADD     A, A                    ; *2
    ADD     A, A                    ; *4
    ADD     A, A                    ; *8
    LD      E, A
    LD      D, 0
    ADD     HL, DE                  ; HL = screen position

    LD      A, (IY + 5)             ; FMT
    CP      FMT_BOOL
    JR      Z, .fmt_bool
    CP      FMT_DEC
    JP      Z, .fmt_dec
    CP      FMT_WAVE
    JR      Z, .fmt_wave
    CP      FMT_ALGO
    JR      Z, .fmt_algo
    CP      FMT_DEPTH
    JR      Z, .fmt_depth

    ; FMT_PRESET: "[NNN] 21-char name"
    LD      A, '['
    CALL    PutC
    LD      A, B
    CALL    PRINT_DEC3
    LD      A, ']'
    CALL    PutC
    LD      A, ' '
    CALL    PutC
    PUSH    HL
    LD      A, B
    CALL    GET_GM_ENTRY_HL
    LD      DE, 11                  ; name starts at +11
    ADD     HL, DE
    EX      DE, HL                  ; DE = 21-char name
    POP     HL                      ; HL = VDP pos
    LD      B, 21
.pr_nm:
    LD      A, (DE)
    CALL    VDP_putC_VRAM
    INC     DE
    INC     HL
    DJNZ    .pr_nm
    JR      .dpv_done

.fmt_bool:
    LD      DE, STR_OFF
    LD      A, B
    OR      A
    JR      Z, .dpv_puts
    LD      DE, STR_ON
    JR      .dpv_puts

.fmt_algo:
    LD      DE, STR_ALG_FM
    LD      A, B
    OR      A
    JR      Z, .dpv_puts
    LD      DE, STR_ALG_ADD
    JR      .dpv_puts

.fmt_wave:
    LD      A, B
    LD      DE, STR_WS0
    OR      A
    JR      Z, .dpv_puts
    LD      DE, STR_WS1
    CP      1
    JR      Z, .dpv_puts
    LD      DE, STR_WS2
    CP      2
    JR      Z, .dpv_puts
    LD      DE, STR_WS3
    JR      .dpv_puts

.fmt_depth:
    LD      A, B
    LD      DE, STR_DEP0
    OR      A
    JR      Z, .dpv_puts
    LD      DE, STR_DEP1
    CP      1
    JR      Z, .dpv_puts
    LD      DE, STR_DEP2
    CP      2
    JR      Z, .dpv_puts
    LD      DE, STR_DEP3
    JR      .dpv_puts

.fmt_dec:
    LD      A, B
    CALL    PRINT_DEC2_SP
    LD      DE, STR_PAD6
.dpv_puts:
    CALL    PutS
.dpv_done:
    POP     IY
    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

; Draws Row 21: "  Raw: M[20:XX 40:XX 60:XX 80:XX E0:XX]  C[20:XX 40:XX 60:XX 80:XX E0:XX] C0:XX"
DRAW_RAW_REGS:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL
    LD      HL, 21 * 80
    LD      DE, STR_RAW_M
    CALL    PutS
    LD      IX, ACTIVE_PATCH
    CALL    .print_op_regs
    LD      DE, STR_RAW_C
    CALL    PutS
    LD      IX, ACTIVE_PATCH + 5
    CALL    .print_op_regs
    LD      DE, STR_RAW_C0
    CALL    PutS
    LD      A, (ACTIVE_PATCH + 10)
    CALL    PRINT_HEX_BYTE
    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

.print_op_regs:
    LD      A, (IX + 0)
    CALL    PRINT_HEX_BYTE
    LD      A, ' '
    CALL    PutC
    LD      A, (IX + 1)
    CALL    PRINT_HEX_BYTE
    LD      A, ' '
    CALL    PutC
    LD      A, (IX + 2)
    CALL    PRINT_HEX_BYTE
    LD      A, ' '
    CALL    PutC
    LD      A, (IX + 3)
    CALL    PRINT_HEX_BYTE
    LD      A, ' '
    CALL    PutC
    LD      A, (IX + 4)
    CALL    PRINT_HEX_BYTE
    RET

; ------------------------------------------------------------------------------
; Hardware Blink for Editor Parameter A (C = 1 ON, C = 0 OFF)
; Blinks 2 color bytes (16 chars) for normal params, 3 bytes (24 chars) for Preset
; ------------------------------------------------------------------------------
SET_PARAM_BLINK:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL
    PUSH    IY

    LD      D, A                    ; D = param idx
    CALL    GET_PARAM_DESC
    LD      B, (IY + 3)             ; ROW
    LD      A, (IY + 4)             ; COL_BYTE
    CALL    COLOR_ADDR_HL           ; HL = 0x0A00 + ROW*10 + COL_BYTE

    LD      A, VRAM_WRITE_MODE
    CALL    VDP_Set_VRAM_Address
    CALL    VDP_VRAM_DELAY

    LD      A, C
    OR      A
    JR      Z, .spb_zero
    LD      A, 0xFF
.spb_zero:
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY
    LD      E, A
    LD      A, D
    OR      A                       ; Preset (idx 0) blinks 4 bytes (32 chars)? 3 bytes = 24 chars!
    JR      NZ, .spb_exit
    LD      A, E
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY
.spb_exit:
    POP     IY
    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

; ------------------------------------------------------------------------------
; GM Instrument Picker Screen (3 columns x 18 rows = 54 per page, 3 pages)
; ------------------------------------------------------------------------------
SYNC_GM_PAGE:
    PUSH    BC
    LD      A, (CUR_PRESET)
    LD      B, 0
.sgp_lp:
    CP      GM_PER_PAGE
    JR      C, .sgp_done
    SUB     GM_PER_PAGE
    LD      C, A
    LD      A, B
    ADD     A, GM_PER_PAGE
    LD      B, A
    LD      A, C
    JR      .sgp_lp
.sgp_done:
    LD      A, B
    LD      (GM_PAGE_START), A
    POP     BC
    RET

DRAW_GM_SCREEN:
    CALL    VDP_Clear_Screen
    LD      HL, 0
    LD      DE, STR_BOX_TOP
    CALL    PutS
    LD      HL, 80
    LD      DE, STR_GM_HDR
    CALL    PutS
    ; Page number 1..3
    LD      A, (GM_PAGE_START)
    LD      B, '1'
    OR      A
    JR      Z, .gm_p_pr
    INC     B
    CP      GM_PER_PAGE
    JR      Z, .gm_p_pr
    INC     B
.gm_p_pr:
    LD      A, B
    CALL    PutC
    LD      DE, STR_GM_OF3
    CALL    PutS
    LD      HL, 80 + 79
    LD      A, CH_V
    CALL    VDP_putC_VRAM

    LD      HL, 2 * 80
    LD      DE, STR_GM_HELP
    CALL    PutS
    LD      HL, 3 * 80
    LD      DE, STR_GM_TOP
    CALL    PutS

    ; Draw vertical column borders at cols 0, 30, 54, 79 for rows 4..21
    LD      HL, 4 * 80
    LD      B, GM_ROWS
.gm_grid_v:
    PUSH    HL
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    LD      DE, 30
    ADD     HL, DE
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    LD      DE, 24                  ; 30 + 24 = 54
    ADD     HL, DE
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    LD      DE, 25                  ; 54 + 25 = 79
    ADD     HL, DE
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    POP     HL
    LD      DE, 80
    ADD     HL, DE
    DJNZ    .gm_grid_v

    LD      HL, 22 * 80
    LD      DE, STR_GM_BOT
    CALL    PutS
    LD      HL, 23 * 80
    LD      DE, STR_PIANO_HELP
    CALL    PutS

    ; Draw up to 54 GM instruments
    LD      A, (GM_PAGE_START)
    LD      (DRAW_IDX), A
    XOR     A
    LD      (DRAW_SLOT), A
.gm_lp:
    LD      A, (DRAW_IDX)
    CP      YM_GM_COUNT
    JR      NC, .gm_done

    LD      A, (DRAW_SLOT)
    CALL    GM_SLOT_TO_VRAM_HL      ; HL = row*80 + (8 + col*24)

    PUSH    HL
    LD      A, (DRAW_IDX)
    CALL    GET_GM_ENTRY_HL
    LD      DE, 11
    ADD     HL, DE
    EX      DE, HL                  ; DE = 21-char name
    POP     HL

    LD      B, 20                   ; Display 20 chars
.gm_ch:
    LD      A, (DE)
    CALL    VDP_putC_VRAM
    INC     DE
    INC     HL
    DJNZ    .gm_ch

    LD      A, (DRAW_IDX)
    INC     A
    LD      (DRAW_IDX), A
    LD      A, (DRAW_SLOT)
    INC     A
    LD      (DRAW_SLOT), A
    CP      GM_PER_PAGE
    JR      C, .gm_lp

.gm_done:
    LD      A, (CUR_PRESET)
    LD      C, 1
    CALL    SET_GM_BLINK
    RET

; Input: A = slot (0..53) -> Output: B = row (4..21), C = col (0..2)
GM_SLOT_TO_RC:
    LD      C, 0
.gsrc:
    CP      GM_ROWS
    JR      C, .gsrc_d
    SUB     GM_ROWS
    INC     C
    JR      .gsrc
.gsrc_d:
    ADD     A, GM_FIRST_ROW
    LD      B, A
    RET

GM_SLOT_TO_VRAM_HL:
    PUSH    BC
    PUSH    DE
    CALL    GM_SLOT_TO_RC
    LD      A, B
    CALL    ROW_TIMES_80
    LD      A, 8
    DEC     C
    INC     C
    JR      Z, .gs_add
.gs_x:
    ADD     A, 24
    DEC     C
    JR      NZ, .gs_x
.gs_add:
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    POP     DE
    POP     BC
    RET

SET_GM_BLINK:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL
    LD      HL, GM_PAGE_START
    SUB     (HL)
    CP      GM_PER_PAGE
    JR      NC, .sgb_exit
    PUSH    BC                      ; save C (on/off)
    CALL    GM_SLOT_TO_RC           ; B = row, C = col
    LD      A, 1
    DEC     C
    INC     C
    JR      Z, .sgb_col
.sgb_c:
    ADD     A, 3
    DEC     C
    JR      NZ, .sgb_c
.sgb_col:
    CALL    COLOR_ADDR_HL
    LD      A, VRAM_WRITE_MODE
    CALL    VDP_Set_VRAM_Address
    CALL    VDP_VRAM_DELAY
    POP     BC
    LD      A, C
    OR      A
    JR      Z, .sgb_off
    LD      A, 0xFF
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY
    LD      A, 0xF0
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY
    JR      .sgb_exit
.sgb_off:
    XOR     A
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY
.sgb_exit:
    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

; ------------------------------------------------------------------------------
; Utility Subroutines (Math, Formatting, V9938 Timing)
; ------------------------------------------------------------------------------
; Input: A = row (0..23) -> Output: HL = row * 80
ROW_TIMES_80:
    PUSH    DE
    LD      L, A
    LD      H, 0
    ADD     HL, HL                  ; *2
    ADD     HL, HL                  ; *4
    ADD     HL, HL                  ; *8
    ADD     HL, HL                  ; *16
    LD      D, H
    LD      E, L
    ADD     HL, HL                  ; *32
    ADD     HL, HL                  ; *64
    ADD     HL, DE                  ; *80
    POP     DE
    RET

; Input: B = row (0..23), A = col_byte (0..9) -> Output: HL = 0x0A00 + row*10 + col_byte
COLOR_ADDR_HL:
    PUSH    DE
    LD      L, B
    LD      H, 0
    ADD     HL, HL                  ; *2
    LD      D, H
    LD      E, L
    ADD     HL, HL                  ; *4
    ADD     HL, HL                  ; *8
    ADD     HL, DE                  ; *10
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    LD      DE, COLOR_TABLE_BASE_ADDR
    ADD     HL, DE
    POP     DE
    RET

; ~14us delay at 10 MHz (exceeds V9938 Text 2 8us active-display VRAM cycle)
VDP_VRAM_DELAY:
    PUSH    BC
    LD      B, 7
.vd_lp:
    DJNZ    .vd_lp
    POP     BC
    RET

; Print A (0..99) as 2 chars (" 5" or "26") via PutC
PRINT_DEC2_SP:
    PUSH    AF
    PUSH    BC
    LD      B, 0
.d2:
    CP      10
    JR      C, .d2_end
    SUB     10
    INC     B
    JR      .d2
.d2_end:
    PUSH    AF
    LD      A, B
    OR      A
    JR      NZ, .d2_t
    LD      A, ' '
    JR      .d2_pt
.d2_t:
    ADD     A, '0'
.d2_pt:
    CALL    PutC
    POP     AF
    ADD     A, '0'
    CALL    PutC
    POP     BC
    POP     AF
    RET

; Print A (0..127) as 3 digits ("000".."127") via PutC
PRINT_DEC3:
    PUSH    AF
    PUSH    BC
    LD      B, '0'
    CP      100
    JR      C, .d3_h
    SUB     100
    INC     B
.d3_h:
    PUSH    AF
    LD      A, B
    CALL    PutC
    POP     AF
    LD      B, '0'
.d3_t:
    CP      10
    JR      C, .d3_u
    SUB     10
    INC     B
    JR      .d3_t
.d3_u:
    PUSH    AF
    LD      A, B
    CALL    PutC
    POP     AF
    ADD     A, '0'
    CALL    PutC
    POP     BC
    POP     AF
    RET

; Print byte A as 2 hex digits via PutC
PRINT_HEX_BYTE:
    PUSH    AF
    PUSH    DE
    LD      DE, HEX_TMP
    CALL    Bin2Hex_DE
    XOR     A
    LD      (DE), A
    LD      DE, HEX_TMP
    CALL    PutS
    POP     DE
    POP     AF
    RET

; ------------------------------------------------------------------------------
; 29-Entry Parameter Descriptor Table
; Format: DB PATCH_OFF, SHIFT, MASK, ROW, COL_BYTE, FMT
; ------------------------------------------------------------------------------
PARAM_TABLE:
    ; 0: Preset # (0..127)
    DB OFF_PRESET, 0, 127, 3, 2, FMT_PRESET
    ; 1..4: Global (Octave, Algorithm, Feedback, AM/VIB Depth)
    DB OFF_OCTAVE, 0,   7, 4, 2, FMT_DEC
    DB 10,         0,   1, 4, 5, FMT_ALGO
    DB 10,         1,   7, 5, 2, FMT_DEC
    DB OFF_DEPTH,  0,   3, 5, 5, FMT_DEPTH
    ; 5..16: Modulator (Op 1) - offsets 0..4, Rows 8..19, COL_BYTE=3 (X=24)
    DB  0, 7,  1,  8, 3, FMT_BOOL   ; AM
    DB  0, 6,  1,  9, 3, FMT_BOOL   ; VIB
    DB  0, 5,  1, 10, 3, FMT_BOOL   ; EG (Sustain)
    DB  0, 4,  1, 11, 3, FMT_BOOL   ; KSR
    DB  0, 0, 15, 12, 3, FMT_DEC    ; MULT
    DB  1, 6,  3, 13, 3, FMT_DEC    ; KSL
    DB  1, 0, 63, 14, 3, FMT_DEC    ; TL
    DB  2, 4, 15, 15, 3, FMT_DEC    ; AR
    DB  2, 0, 15, 16, 3, FMT_DEC    ; DR
    DB  3, 4, 15, 17, 3, FMT_DEC    ; SL
    DB  3, 0, 15, 18, 3, FMT_DEC    ; RR
    DB  4, 0,  3, 19, 3, FMT_WAVE   ; WS
    ; 17..28: Carrier (Op 2) - offsets 5..9, Rows 8..19, COL_BYTE=6 (X=48)
    DB  5, 7,  1,  8, 6, FMT_BOOL   ; AM
    DB  5, 6,  1,  9, 6, FMT_BOOL   ; VIB
    DB  5, 5,  1, 10, 6, FMT_BOOL   ; EG (Sustain)
    DB  5, 4,  1, 11, 6, FMT_BOOL   ; KSR
    DB  5, 0, 15, 12, 6, FMT_DEC    ; MULT
    DB  6, 6,  3, 13, 6, FMT_DEC    ; KSL
    DB  6, 0, 63, 14, 6, FMT_DEC    ; TL
    DB  7, 4, 15, 15, 6, FMT_DEC    ; AR
    DB  7, 0, 15, 16, 6, FMT_DEC    ; DR
    DB  8, 4, 15, 17, 6, FMT_DEC    ; SL
    DB  8, 0, 15, 18, 6, FMT_DEC    ; RR
    DB  9, 0,  3, 19, 6, FMT_WAVE   ; WS

; ------------------------------------------------------------------------------
; Strings & Labels (80-column V9938 Text 2 Box-Drawing UI)
; ------------------------------------------------------------------------------
STR_BOX_TOP:    DB CH_TL
                DUP 78
                DB CH_H
                EDUP
                DB CH_TR, 0x00
STR_BOX_MID:    DB CH_LT
                DUP 78
                DB CH_H
                EDUP
                DB CH_RT, 0x00
STR_BOX_BOT:    DB CH_BL
                DUP 78
                DB CH_H
                EDUP
                DB CH_BR, 0x00

STR_TITLE:      DB CH_V, " ", CH_MUS, " YM3812 OPL2 SYNTH EDITOR  ", CH_DOT
                DB "  [Up/Dn] Param [Lt/Rt] -/+ [TAB] GM  [", CH_SUP2, "] Quit  ", CH_V, 0x00
STR_LBL_PRESET: DB "Preset  :     ", 0x00
STR_LBL_OCT:    DB "Octave  :     ", 0x00
STR_LBL_ALGO:   DB "Algo    : ", 0x00
STR_LBL_FB:     DB "Feedback:     ", 0x00
STR_LBL_DEPTH:  DB "AM/VIB  : ", 0x00

STR_TBL_HDR:    DB CH_V, " PARAMETER           ", CH_V, " MODULATOR (Op 1)      ", CH_V
                DB " CARRIER (Op 2)                 ", CH_V, 0x00
STR_TBL_SEP:    DB CH_LT
                DUP 21
                DB CH_H
                EDUP
                DB CH_CR
                DUP 23
                DB CH_H
                EDUP
                DB CH_CR
                DUP 32
                DB CH_H
                EDUP
                DB CH_RT, 0x00
STR_TBL_BOT:    DB CH_LT
                DUP 21
                DB CH_H
                EDUP
                DB CH_BT
                DUP 23
                DB CH_H
                EDUP
                DB CH_BT
                DUP 32
                DB CH_H
                EDUP
                DB CH_RT, 0x00

STR_OP_LABELS:
    DB CH_V, " AM  (Tremolo)       ", CH_V, 0x00
    DB CH_V, " VIB (Vibrato)       ", CH_V, 0x00
    DB CH_V, " EG  (Sustain)       ", CH_V, 0x00
    DB CH_V, " KSR (Key Scale)     ", CH_V, 0x00
    DB CH_V, " MULT (Freq 0-15)    ", CH_V, 0x00
    DB CH_V, " KSL (Level 0-3)     ", CH_V, 0x00
    DB CH_V, " TL  (Atten 0-63)    ", CH_V, 0x00
    DB CH_V, " AR  (Attack 0-15)   ", CH_V, 0x00
    DB CH_V, " DR  (Decay 0-15)    ", CH_V, 0x00
    DB CH_V, " SL  (Sustain 0-15)  ", CH_V, 0x00
    DB CH_V, " RR  (Release 0-15)  ", CH_V, 0x00
    DB CH_V, " WS  (Waveform 0-3)  ", CH_V, 0x00

STR_RAW_M:      DB CH_V, " Raw: M[", 0x00
STR_RAW_C:      DB "]  C[", 0x00
STR_RAW_C0:     DB "]  C0:", 0x00
STR_PIANO_HELP: DB " ", CH_NOTE, " Piano: Bottom 2 rows (18 notes, 9-voice)  ", CH_DOT
                DB "  [)/]] Oct-  [=/}] Oct+", 0x00
STR_EDIT_HELP:  DB " ", CH_NOTE, " Piano: 2 rows  ", CH_DOT, "  [)/]] Oct- [=/}] Oct+  ", CH_DOT
                DB "  [INS/DEL] Mod/Car  ", CH_DOT, "  [TAB] GM", 0x00

STR_GM_HDR:     DB CH_V, " ", CH_MUS, " GENERAL MIDI OPL2 INSTRUMENT BANK (128 Patches)                 Page ", 0x00
STR_GM_OF3:     DB "/3 ", 0x00
STR_GM_HELP:    DB CH_V, " [Up/Dn/Lt/Rt] Browse & Audition  ", CH_DOT
                DB "  [ENTER/TAB] Edit Patch  ", CH_DOT, "  [", CH_SUP2, "] Quit      ", CH_V, 0x00
STR_GM_TOP:     DB CH_LT
                DUP 29
                DB CH_H
                EDUP
                DB CH_TT
                DUP 23
                DB CH_H
                EDUP
                DB CH_TT
                DUP 24
                DB CH_H
                EDUP
                DB CH_RT, 0x00
STR_GM_BOT:     DB CH_BL
                DUP 29
                DB CH_H
                EDUP
                DB CH_BT
                DUP 23
                DB CH_H
                EDUP
                DB CH_BT
                DUP 24
                DB CH_H
                EDUP
                DB CH_BR, 0x00

STR_OFF:        DB CH_CIRC, " OFF   ", 0x00
STR_ON:         DB CH_BUL,  " ON    ", 0x00
STR_ALG_FM:     DB "0 (FM)  ", 0x00
STR_ALG_ADD:    DB "1 (ADD) ", 0x00
STR_WS0:        DB "0 Sine  ", 0x00
STR_WS1:        DB "1 Half  ", 0x00
STR_WS2:        DB "2 Abs   ", 0x00
STR_WS3:        DB "3 Qtr   ", 0x00
STR_DEP0:       DB "Low/Low ", 0x00
STR_DEP1:       DB "Low/HiV ", 0x00
STR_DEP2:       DB "HiA/Low ", 0x00
STR_DEP3:       DB "HiA/HiV ", 0x00
STR_PAD6:       DB "      ", 0x00

; ------------------------------------------------------------------------------
; Runtime State Variables
; ------------------------------------------------------------------------------
SAVED_STDIO:    DB 0x00
UI_MODE:        DB 0x00             ; 0 = Patch Editor, 1 = GM Picker
CUR_PRESET:     DB 0x00             ; 0..127
OLD_PRESET:     DB 0x00
GM_PAGE_START:  DB 0x00             ; 0, 54, or 108
CUR_OCTAVE:     DB 0x03             ; 0..7
CUR_DEPTH:      DB 0x00             ; 0..3 (Reg 0xBD bits 7..6)
CUR_PARAM:      DB 0x00             ; 0..28
OLD_PARAM:      DB 0x00
DRAW_IDX:       DB 0x00
DRAW_SLOT:      DB 0x00
HEX_TMP:        DS 4, 0x00

ACTIVE_PATCH:   DS YM3812_INSTRUMENT, 0x00 ; 11-byte live editable OPL2 patch

    END
