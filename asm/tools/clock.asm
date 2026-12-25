; ==============================================================================
; clock.asm - Interactive DS3231 RTC Date & Time Setter for Z80-Computer v2
; Target: Z80 @ 10 MHz, V9938 Text 2 (80x24), DS3231 RTC (via Monitor v2 ROM)
;
; Controls (Native AZERTY Keyboard or Serial):
;   LEFT / RIGHT / TAB : Select field (Day, DD, MM, YYYY, HH, MM, SS)
;   UP / DOWN / + / -  : Increment / Decrement selected field
;   ENTER / S          : Save new date & time to DS3231 RTC
;   R                  : Reload current time from DS3231 RTC
;   ^2 (0xB2) / ESC / Q: Exit cleanly back to Monitor v2
;
; Links against Monitor v2 ROM Jump Table (0x3E00) via jumpTable.inc
; Assembler: sjasmplus
; ==============================================================================

    ORG     0x4000
    JP      CLOCK_MAIN

    INCLUDE "../monitorv2/memoryMapv2.inc"
    INCLUDE "../jumpTable.inc"

; ------------------------------------------------------------------------------
; Constants & V9938 Box-Drawing Characters
; ------------------------------------------------------------------------------
STREAM_OUT_VDP          EQU 0x02
STREAM_IN_SERIAL        EQU 0x10
STREAM_IN_KEYBOARD      EQU 0x20

TAB_KEY_CODE            EQU 0x09
ENTER_KEY_CODE          EQU 0x0D
UP_KEY_CODE             EQU 0x11
LEFT_KEY_CODE           EQU 0x12
DOWN_KEY_CODE           EQU 0x13
RIGHT_KEY_CODE          EQU 0x14
ESC_KEY_CODE            EQU 0x1B
SUP2_KEY_CODE           EQU 0xB2        ; Native AZERTY '^2' (Exit)

CH_H                    EQU 0x80
CH_V                    EQU 0x81
CH_TL                   EQU 0x82
CH_TR                   EQU 0x83
CH_BL                   EQU 0x84
CH_BR                   EQU 0x85
CH_LT                   EQU 0x86
CH_RT                   EQU 0x87
CH_DOT                  EQU 0x91

; Monitor v2 ROM Jump Table Calls
PutC                    EQU JT_PutC
PutS                    EQU JT_PutS
GetC                    EQU JT_GetC
VDP_Clear_Screen        EQU JT_VDP_Clear_Screen
RtClock_Init            EQU JT_RtClock_Init
RtClock_GetDS3231Data   EQU JT_RtClock_GetDS3231Data
RtClock_GetDateTime     EQU JT_RtClock_GetDateTime
RtClock_SetTime         EQU JT_RtClock_SetTime

; Field indices (0..6): 0=DOW, 1=DD, 2=MM, 3=YY, 4=HH, 5=MI, 6=SS
NUM_FIELDS              EQU 7

; ------------------------------------------------------------------------------
; Main Entry Point
; ------------------------------------------------------------------------------
CLOCK_MAIN:
    LD      A, (STDIO_STREAM_SELECT)
    LD      (SAVED_STDIO), A
    LD      A, STREAM_OUT_VDP | STREAM_IN_KEYBOARD | STREAM_IN_SERIAL
    LD      (STDIO_STREAM_SELECT), A
    XOR     A
    LD      (STDIO_DEAD_KEY), A
    LD      (CUR_FIELD), A

    CALL    DRAW_STATIC_FRAME
    CALL    LOAD_FROM_RTC

.key_loop:
    CALL    GetC
    OR      A
    JR      Z, .key_loop

    CP      SUP2_KEY_CODE
    JP      Z, EXIT_CLOCK
    CP      ESC_KEY_CODE
    JP      Z, EXIT_CLOCK
    CP      'q'
    JP      Z, EXIT_CLOCK
    CP      'Q'
    JP      Z, EXIT_CLOCK

    CP      LEFT_KEY_CODE
    JR      Z, .prev_field
    CP      RIGHT_KEY_CODE
    JR      Z, .next_field
    CP      TAB_KEY_CODE
    JR      Z, .next_field

    CP      UP_KEY_CODE
    JR      Z, .inc_val
    CP      '+'
    JR      Z, .inc_val
    CP      '='
    JR      Z, .inc_val

    CP      DOWN_KEY_CODE
    JR      Z, .dec_val
    CP      '-'
    JR      Z, .dec_val

    CP      ENTER_KEY_CODE
    JR      Z, .do_save
    CP      's'
    JR      Z, .do_save
    CP      'S'
    JR      Z, .do_save

    CP      'r'
    JR      Z, .do_reload
    CP      'R'
    JR      Z, .do_reload
    JR      .key_loop

.prev_field:
    LD      A, (CUR_FIELD)
    OR      A
    JR      NZ, .pf_dec
    LD      A, NUM_FIELDS
.pf_dec:
    DEC     A
    LD      (CUR_FIELD), A
    CALL    DRAW_FIELDS
    JR      .key_loop

.next_field:
    LD      A, (CUR_FIELD)
    INC     A
    CP      NUM_FIELDS
    JR      C, .nf_ok
    XOR     A
.nf_ok:
    LD      (CUR_FIELD), A
    CALL    DRAW_FIELDS
    JR      .key_loop

.inc_val:
    CALL    ADJUST_FIELD_INC
    CALL    DRAW_FIELDS
    LD      DE, MSG_MODIFIED
    CALL    PRINT_STATUS
    JR      .key_loop

.dec_val:
    CALL    ADJUST_FIELD_DEC
    CALL    DRAW_FIELDS
    LD      DE, MSG_MODIFIED
    CALL    PRINT_STATUS
    JP      .key_loop

.do_reload:
    CALL    LOAD_FROM_RTC
    JP      .key_loop

.do_save:
    CALL    SAVE_TO_RTC
    JP      .key_loop

; ------------------------------------------------------------------------------
; Clean Exit back to Monitor v2
; ------------------------------------------------------------------------------
EXIT_CLOCK:
    CALL    VDP_Clear_Screen
    LD      HL, 0x0000
    LD      (CURSOR_IDX), HL
    LD      A, (SAVED_STDIO)
    LD      (STDIO_STREAM_SELECT), A
    RET

; ------------------------------------------------------------------------------
; Load current DS3231 registers -> binary editing fields
; ------------------------------------------------------------------------------
LOAD_FROM_RTC:
    CALL    RtClock_Init
    JR      NZ, .rtc_err
    LD      HL, RTC_RAW
    CALL    RtClock_GetDS3231Data
    JR      NZ, .rtc_err

    ; Unpack BCD DS3231 regs [0..6]: SEC, MIN, HOUR, DOW, DATE, MONTH, YEAR
    LD      A, (RTC_RAW + 3)
    AND     0x07
    OR      A
    JR      NZ, .dow_ok
    LD      A, 1
.dow_ok:
    LD      (F_DOW), A

    LD      A, (RTC_RAW + 4)
    AND     0x3F
    CALL    BCD_TO_BIN
    OR      A
    JR      NZ, .dd_ok
    LD      A, 1
.dd_ok:
    LD      (F_DD), A

    LD      A, (RTC_RAW + 5)
    AND     0x1F
    CALL    BCD_TO_BIN
    OR      A
    JR      NZ, .mm_ok
    LD      A, 1
.mm_ok:
    LD      (F_MM), A

    LD      A, (RTC_RAW + 6)
    CALL    BCD_TO_BIN
    LD      (F_YY), A

    LD      A, (RTC_RAW + 2)
    AND     0x3F
    CALL    BCD_TO_BIN
    LD      (F_HH), A

    LD      A, (RTC_RAW + 1)
    AND     0x7F
    CALL    BCD_TO_BIN
    LD      (F_MI), A

    LD      A, (RTC_RAW + 0)
    AND     0x7F
    CALL    BCD_TO_BIN
    LD      (F_SS), A

    CALL    DRAW_FIELDS
    LD      DE, MSG_LOADED
    CALL    PRINT_STATUS
    RET

.rtc_err:
    ; Fallback defaults if RTC fails to respond
    LD      A, 1
    LD      (F_DOW), A
    LD      (F_DD), A
    LD      (F_MM), A
    LD      A, 26
    LD      (F_YY), A
    XOR     A
    LD      (F_HH), A
    LD      (F_MI), A
    LD      (F_SS), A
    CALL    DRAW_FIELDS
    LD      DE, MSG_RTC_ERR
    CALL    PRINT_STATUS
    RET

; ------------------------------------------------------------------------------
; Pack binary fields -> BCD & write to DS3231 RTC, then verify readback!
; ------------------------------------------------------------------------------
SAVE_TO_RTC:
    LD      A, (F_SS)
    CALL    BIN_TO_BCD
    LD      (RTC_RAW + 0), A

    LD      A, (F_MI)
    CALL    BIN_TO_BCD
    LD      (RTC_RAW + 1), A

    LD      A, (F_HH)
    CALL    BIN_TO_BCD
    LD      (RTC_RAW + 2), A

    LD      A, (F_DOW)
    LD      (RTC_RAW + 3), A

    LD      A, (F_DD)
    CALL    BIN_TO_BCD
    LD      (RTC_RAW + 4), A

    LD      A, (F_MM)
    CALL    BIN_TO_BCD
    LD      (RTC_RAW + 5), A

    LD      A, (F_YY)
    CALL    BIN_TO_BCD
    LD      (RTC_RAW + 6), A

    CALL    RtClock_Init
    JR      NZ, .sv_err
    LD      HL, RTC_RAW
    CALL    RtClock_SetTime
    JR      NZ, .sv_err

    ; Read back & format confirmation string from DS3231
    LD      HL, RTC_RAW
    CALL    RtClock_GetDS3231Data
    JR      NZ, .sv_err
    LD      HL, RTC_RAW
    LD      DE, STR_VERIFY_BUF
    CALL    RtClock_GetDateTime

    LD      DE, MSG_SAVED
    CALL    PRINT_STATUS
    LD      HL, 13 * 80 + 26
    LD      DE, STR_VERIFY_BUF
    CALL    PutS
    RET

.sv_err:
    LD      DE, MSG_SAVE_ERR
    CALL    PRINT_STATUS
    RET

; ------------------------------------------------------------------------------
; Increment / Decrement Selected Field with Exact Bounds Wrapping
; ------------------------------------------------------------------------------
GET_FIELD_INFO:
    ; Returns HL = &field_byte, B = min_val, C = max_val
    LD      A, (CUR_FIELD)
    LD      E, A
    LD      D, 0
    LD      HL, FIELD_VALS
    ADD     HL, DE                  ; HL = &FIELD_VALS[CUR_FIELD]
    PUSH    HL
    SLA     E                       ; *2
    LD      HL, FIELD_BOUNDS
    ADD     HL, DE
    LD      B, (HL)                 ; min
    INC     HL
    LD      C, (HL)                 ; max
    POP     HL
    RET

ADJUST_FIELD_INC:
    CALL    GET_FIELD_INFO
    LD      A, (HL)
    CP      C
    JR      NC, .wrap_min
    INC     A
    LD      (HL), A
    RET
.wrap_min:
    LD      (HL), B
    RET

ADJUST_FIELD_DEC:
    CALL    GET_FIELD_INFO
    LD      A, (HL)
    CP      B
    JR      Z, .wrap_max
    JR      C, .wrap_max
    DEC     A
    LD      (HL), A
    RET
.wrap_max:
    LD      (HL), C
    RET

; ------------------------------------------------------------------------------
; BCD <-> Binary Helpers (0..99)
; ------------------------------------------------------------------------------
BCD_TO_BIN:
    LD      B, A
    AND     0xF0
    RRCA
    RRCA
    RRCA
    RRCA                            ; A = tens (0..9)
    LD      C, A
    ADD     A, A                    ; *2
    ADD     A, A                    ; *4
    ADD     A, C                    ; *5
    ADD     A, A                    ; *10
    LD      C, A
    LD      A, B
    AND     0x0F                    ; ones
    ADD     A, C
    RET

BIN_TO_BCD:
    LD      B, 0
.b2b_lp:
    CP      10
    JR      C, .b2b_dn
    SUB     10
    INC     B
    JR      .b2b_lp
.b2b_dn:
    LD      C, A                    ; ones
    LD      A, B                    ; tens
    RLCA
    RLCA
    RLCA
    RLCA
    OR      C
    RET

; ------------------------------------------------------------------------------
; 80-Column V9938 Text 2 UI Drawing
; ------------------------------------------------------------------------------
DRAW_STATIC_FRAME:
    CALL    VDP_Clear_Screen

    LD      HL, 3 * 80
    LD      DE, BOX_TOP
    CALL    PutS
    LD      HL, 4 * 80
    LD      DE, HDR_TITLE
    CALL    PutS
    LD      HL, 5 * 80
    LD      DE, BOX_MID
    CALL    PutS

    ; Side borders for rows 6..15
    LD      B, 10
    LD      HL, 6 * 80
.side_lp:
    PUSH    HL
    LD      A, CH_V
    CALL    PutC
    POP     HL
    PUSH    HL
    LD      DE, 79
    ADD     HL, DE
    LD      A, CH_V
    CALL    PutC
    POP     HL
    LD      DE, 80
    ADD     HL, DE
    DJNZ    .side_lp

    LD      HL, 7 * 80 + 16
    LD      DE, HDR_LABELS
    CALL    PutS

    LD      HL, 16 * 80
    LD      DE, BOX_MID
    CALL    PutS
    LD      HL, 17 * 80
    LD      DE, STR_HELP1
    CALL    PutS
    LD      HL, 18 * 80
    LD      DE, STR_HELP2
    CALL    PutS
    LD      HL, 19 * 80
    LD      DE, BOX_BOT
    CALL    PutS
    RET

DRAW_FIELDS:
    ; Row 9: Render date & time values cleanly at fixed columns
    ;   Col 16: Day (3 chars)   Col 24: DD   Col 29: MM   Col 34: 20YY
    ;   Col 45: HH              Col 50: MM   Col 55: SS
    LD      HL, 9 * 80 + 16

    ; DOW (3-letter name)
    LD      A, (F_DOW)
    DEC     A
    ADD     A, A
    ADD     A, A                    ; *4
    LD      E, A
    LD      D, 0
    LD      IX, DOW_NAMES
    ADD     IX, DE
    PUSH    IX
    POP     DE
    CALL    PutS

    LD      HL, 9 * 80 + 24
    LD      A, (F_DD)
    CALL    PRINT_DEC2
    LD      DE, STR_SLASH
    CALL    PutS
    LD      A, (F_MM)
    CALL    PRINT_DEC2
    LD      DE, STR_SLASH20
    CALL    PutS
    LD      A, (F_YY)
    CALL    PRINT_DEC2

    LD      HL, 9 * 80 + 45
    LD      A, (F_HH)
    CALL    PRINT_DEC2
    LD      DE, STR_COLON
    CALL    PutS
    LD      A, (F_MI)
    CALL    PRINT_DEC2
    LD      DE, STR_COLON
    CALL    PutS
    LD      A, (F_SS)
    CALL    PRINT_DEC2

    ; Row 10: Clear old pointer bar & draw '^^^' under active field!
    LD      HL, 10 * 80 + 14
    LD      DE, STR_CLEAR_PTR
    CALL    PutS

    LD      A, (CUR_FIELD)
    SLA     A
    LD      E, A
    LD      D, 0
    LD      HL, FIELD_PTR_COLS
    ADD     HL, DE
    LD      C, (HL)                 ; Column
    INC     HL
    LD      B, (HL)                 ; Width (2, 3, or 4)
    LD      HL, 10 * 80
    LD      E, C
    LD      D, 0
    ADD     HL, DE
.ptr_lp:
    LD      A, '^'
    CALL    PutC
    DJNZ    .ptr_lp
    RET

PRINT_DEC2:
    PUSH    BC
    LD      B, 0
.pd_lp:
    CP      10
    JR      C, .pd_dn
    SUB     10
    INC     B
    JR      .pd_lp
.pd_dn:
    PUSH    AF
    LD      A, B
    ADD     A, '0'
    CALL    PutC
    POP     AF
    ADD     A, '0'
    CALL    PutC
    POP     BC
    RET

PRINT_STATUS:
    PUSH    DE
    LD      HL, 13 * 80 + 6
    LD      DE, STR_CLEAR_STAT
    CALL    PutS
    POP     DE
    LD      HL, 13 * 80 + 16
    CALL    PutS
    RET

; ------------------------------------------------------------------------------
; Static Strings & Tables
; ------------------------------------------------------------------------------
BOX_TOP:
    DB CH_TL
    DUP 78
    DB CH_H
    EDUP
    DB CH_TR, 0
BOX_MID:
    DB CH_LT
    DUP 78
    DB CH_H
    EDUP
    DB CH_RT, 0
BOX_BOT:
    DB CH_BL
    DUP 78
    DB CH_H
    EDUP
    DB CH_BR, 0

HDR_TITLE:
    DB CH_V, "               Z80 HOMEBREW COMPUTER  ", CH_DOT
    DB "  DS3231 REAL-TIME CLOCK               ", CH_V, 0
HDR_LABELS:
    DB "DAY     DD / MM / YYYY       HH : MM : SS", 0
STR_HELP1:
    DB CH_V, "  [Left/Right/TAB] Select Field   ", CH_DOT
    DB "   [Up/Down or +/-] Adjust Value           ", CH_V, 0
STR_HELP2:
    DB CH_V, "  [ENTER / S] Save to DS3231   ", CH_DOT
    DB "   [R] Reload   ", CH_DOT
    DB "   [^2 / ESC / Q] Exit       ", CH_V, 0

STR_SLASH:      DB " / ", 0
STR_SLASH20:    DB " / 20", 0
STR_COLON:      DB " : ", 0
STR_CLEAR_PTR:  DB "                                                ", 0
STR_CLEAR_STAT: DB "                                                                  ", 0

MSG_LOADED:     DB "Loaded live time from DS3231 RTC.", 0
MSG_MODIFIED:   DB "Modified (press ENTER or S to save to DS3231).", 0
MSG_SAVED:      DB "Saved! -> ", 0
MSG_RTC_ERR:    DB "Error: DS3231 RTC not responding on I2C!", 0
MSG_SAVE_ERR:   DB "Error: Failed to write DS3231 RTC!", 0

DOW_NAMES:
    DB "Mon", 0, "Tue", 0, "Wed", 0, "Thu", 0, "Fri", 0, "Sat", 0, "Sun", 0

; Bounds (min, max) for each of the 7 fields
FIELD_BOUNDS:
    DB 1, 7                         ; 0: DOW (Mon..Sun)
    DB 1, 31                        ; 1: DD
    DB 1, 12                        ; 2: MM
    DB 0, 99                        ; 3: YY (2000..2099)
    DB 0, 23                        ; 4: HH
    DB 0, 59                        ; 5: MI
    DB 0, 59                        ; 6: SS

; Screen column & caret width for each field on Row 10
FIELD_PTR_COLS:
    DB 16, 3                        ; 0: DOW ("Mon")
    DB 24, 2                        ; 1: DD
    DB 29, 2                        ; 2: MM
    DB 34, 4                        ; 3: YYYY ("2026")
    DB 45, 2                        ; 4: HH
    DB 50, 2                        ; 5: MI
    DB 55, 2                        ; 6: SS

; ------------------------------------------------------------------------------
; Variables
; ------------------------------------------------------------------------------
SAVED_STDIO:    DB 0
CUR_FIELD:      DB 0

FIELD_VALS:
F_DOW:          DB 1
F_DD:           DB 1
F_MM:           DB 1
F_YY:           DB 26
F_HH:           DB 0
F_MI:           DB 0
F_SS:           DB 0

RTC_RAW:        DS 20
STR_VERIFY_BUF: DS 32
