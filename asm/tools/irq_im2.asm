; ==============================================================================
; irq_im2.asm - Z80 Mode 2 (IM 2) Vectored Daisy-Chain Interrupt Test
; Exercises ALL THREE Z80-family IM 2 chips on MainBoard v2 simultaneously:
;   Priority #1 (IEI=VCC) : Z80 CTC Ch 0  @ 0x20 -> 200 Hz precision timer IRQ
;   Priority #2 (CTC_IEO) : Z80 SIO/2 ChA @ 0x10 -> Serial RX character IRQ
;   Priority #3 (SIO_IEO) : Z80 PIO B2    @ 0x01 -> DS3231 1 Hz SQW heartbeat IRQ
;
; Links against Monitor v2 ROM Jump Table (0x3E00) via jumpTable.inc
; Assembler: sjasmplus
; ==============================================================================

    ORG     0x4000
    JP      IRQ_IM2_MAIN

    INCLUDE "../monitorv2/memoryMapv2.inc"
    INCLUDE "../jumpTable.inc"
    INCLUDE "../lib/i2c.asm"

; ------------------------------------------------------------------------------
; Hardware Ports & Constants
; ------------------------------------------------------------------------------
PIO_CTRL_B_PORT     EQU 0x03
SIO_DATA_A_PORT     EQU 0x10
SIO_CTRL_A_PORT     EQU 0x12
SIO_CTRL_B_PORT     EQU 0x13
CTC_CH0_PORT        EQU 0x20

DS3231_I2C_WR       EQU 0xD0

STREAM_OUT_VDP      EQU 0x02
STREAM_IN_KEYBOARD  EQU 0x20
ESC_KEY_CODE        EQU 0x1B

; V9938 Box-Drawing & Status Characters
CH_H                EQU 0x80
CH_V                EQU 0x81
CH_TL               EQU 0x82
CH_TR               EQU 0x83
CH_BL               EQU 0x84
CH_BR               EQU 0x85
CH_LT               EQU 0x86
CH_RT               EQU 0x87
CH_CIRC             EQU 0x8E
CH_BUL              EQU 0x8F
CH_DOT              EQU 0x91

; Monitor v2 ROM Jump Table Calls
PutC                EQU JT_PutC
PutS                EQU JT_PutS
VDP_Clear_Screen    EQU JT_VDP_Clear_Screen
VDP_putC_VRAM       EQU JT_VDP_putC_VRAM
Keyboard_GetKey     EQU JT_Keyboard_GetKey
Bin2Hex_DE          EQU JT_Bin2Hex_DE

; ------------------------------------------------------------------------------
; Main Entry Point
; ------------------------------------------------------------------------------
IRQ_IM2_MAIN:
    DI

    ; Save STDIO config and switch to VDP-only output
    LD      A, (STDIO_STREAM_SELECT)
    LD      (SAVED_STDIO), A
    LD      A, STREAM_OUT_VDP | STREAM_IN_KEYBOARD
    LD      (STDIO_STREAM_SELECT), A
    XOR     A
    LD      (STDIO_DEAD_KEY), A

    ; Zero counters & state
    LD      HL, 0
    LD      (CTC_CNT), HL
    LD      (SIO_CNT), HL
    LD      (PIO_CNT), HL
    LD      (ELAPSED_SEC), HL
    XOR     A
    LD      (CTC_SUB), A
    LD      (SIO_LAST_CH), A
    LD      (SIO_RX_HEAD), A
    LD      (SIO_RX_TAIL), A
    LD      (PIO_BEAT), A
    LD      (SPIN_IDX), A
    LD      (QUIT_FLAG), A

    ; Draw static framed dashboard
    CALL    DRAW_DASHBOARD

    ; Enable DS3231 1 Hz Square Wave on I2C_SQW (Reg 0x0E = 0x00 -> RS=00, INTCN=0)
    CALL    ENABLE_DS3231_1HZ

    ; Set Z80 Interrupt Vector High Byte I = HIGH(IM2_VEC_TABLE) (0x48) & IM 2!
    LD      A, HIGH(IM2_VEC_TABLE)
    LD      I, A
    IM      2

    ; --- Configure Priority #1: Z80 CTC Ch 0 @ 200 Hz ---
    ; Vector base = 0x00 (Ch0 -> 0x4800)
    LD      A, 0x00
    OUT     (CTC_CH0_PORT), A
    ; Control word: EI=1(0x80) | Timer(0x00) | Prescaler 256(0x20) | TimeConst(0x04) | Reset(0x02) | Ctrl(0x01) = 0xA7
    LD      A, 0xA7
    OUT     (CTC_CH0_PORT), A
    ; Time constant = 195 -> 10,000,000 / 256 / 195 = 200.32 Hz!
    LD      A, 195
    OUT     (CTC_CH0_PORT), A

    ; --- Configure Priority #2: Z80 SIO/2 Ch A RX Interrupt ---
    ; Flush any stale RX bytes from SIO A
.flush_sio:
    XOR     A
    OUT     (SIO_CTRL_A_PORT), A
    IN      A, (SIO_CTRL_A_PORT)
    BIT     0, A
    JR      Z, .sio_flushed
    IN      A, (SIO_DATA_A_PORT)
    JR      .flush_sio
.sio_flushed:
    ; Set SIO Ch B WR2 = 0x10 (vector base 0x10 -> Ch A Rx = 0x1C -> 0x481C)
    LD      A, 2
    OUT     (SIO_CTRL_B_PORT), A
    LD      A, 0x10
    OUT     (SIO_CTRL_B_PORT), A
    ; Set SIO Ch B WR1 = 0x04 (Status Affects Vector!)
    LD      A, 1
    OUT     (SIO_CTRL_B_PORT), A
    LD      A, 0x04
    OUT     (SIO_CTRL_B_PORT), A
    ; Set SIO Ch A WR1 = 0x18 (Int on All Rx Characters, Parity Does Not Affect Vector)
    LD      A, 1
    OUT     (SIO_CTRL_A_PORT), A
    LD      A, 0x18
    OUT     (SIO_CTRL_A_PORT), A

    ; --- Configure Priority #3: Z80 PIO Port B2 (DS3231 1 Hz SQW) ---
    ; Set PIO Port B Interrupt Vector = 0x20 (-> 0x4820)
    LD      A, 0x20
    OUT     (PIO_CTRL_B_PORT), A
    ; Interrupt Control Word: EI=1(0x80) | OR(0x00) | HIGH(0x20) | MaskFollows(0x10) | 0x07 = 0xB7
    LD      A, 0xB7
    OUT     (PIO_CTRL_B_PORT), A
    ; Mask: monitor ONLY bit 2 (0 = monitored, 1 = ignored) -> 0xFB
    LD      A, 0xFB
    OUT     (PIO_CTRL_B_PORT), A
    ; Enable PIO Port B interrupts
    LD      A, 0x83
    OUT     (PIO_CTRL_B_PORT), A

    ; Enable Z80 interrupts!
    EI

; ------------------------------------------------------------------------------
; Foreground Display & Input Loop (runs freely while all 3 IM 2 ISRs fire!)
; ------------------------------------------------------------------------------
.main_loop:
    CALL    UPDATE_DASHBOARD

    ; Drain any characters received via SIO Ch A IM 2 interrupt
.drain_sio:
    LD      A, (SIO_RX_TAIL)
    LD      HL, SIO_RX_HEAD
    CP      (HL)
    JR      Z, .chk_kbd
    ; Read char from ring buffer
    LD      E, A
    LD      D, 0
    LD      HL, SIO_RX_RING
    ADD     HL, DE
    LD      A, (HL)
    LD      B, A
    LD      A, (SIO_RX_TAIL)
    INC     A
    AND     0x0F
    LD      (SIO_RX_TAIL), A
    LD      A, B
    CP      'q'
    JR      Z, .do_exit
    CP      'Q'
    JR      Z, .do_exit
    CP      ESC_KEY_CODE
    JR      Z, .do_exit
    JR      .drain_sio

.chk_kbd:
    CALL    Keyboard_GetKey
    OR      A
    JR      Z, .main_loop
    CP      'q'
    JR      Z, .do_exit
    CP      'Q'
    JR      Z, .do_exit
    CP      ESC_KEY_CODE
    JR      Z, .do_exit
    JR      .main_loop

.do_exit:
    ; Cleanly shut down all IM 2 interrupt sources and restore Monitor v2 IM 1!
    DI
    ; Disable CTC Ch 0
    LD      A, 0x03
    OUT     (CTC_CH0_PORT), A
    ; Disable SIO Ch A & Ch B interrupts
    LD      A, 1
    OUT     (SIO_CTRL_A_PORT), A
    XOR     A
    OUT     (SIO_CTRL_A_PORT), A
    LD      A, 1
    OUT     (SIO_CTRL_B_PORT), A
    XOR     A
    OUT     (SIO_CTRL_B_PORT), A
    ; Disable PIO Port B interrupts
    LD      A, 0x03
    OUT     (PIO_CTRL_B_PORT), A

    IM      1

    CALL    VDP_Clear_Screen
    LD      HL, 0x0000
    LD      (CURSOR_IDX), HL
    LD      A, (SAVED_STDIO)
    LD      (STDIO_STREAM_SELECT), A
    RET

; ------------------------------------------------------------------------------
; Enable DS3231 1 Hz Square Wave on I2C_SQW (Reg 0x0E = 0x00)
; ------------------------------------------------------------------------------
ENABLE_DS3231_1HZ:
    CALL    I2C_Init
    CALL    I2C_Start_condition
    LD      A, DS3231_I2C_WR
    CALL    I2C_SendByte
    JR      NZ, .ds_done
    LD      A, 0x0E                 ; Control Register
    CALL    I2C_SendByte
    JR      NZ, .ds_done
    XOR     A                       ; EOSC=0, RS2=0, RS1=0, INTCN=0 -> 1.000 Hz SQW!
    CALL    I2C_SendByte
.ds_done:
    CALL    I2C_Stop_condition
    RET

; ==============================================================================
; IM 2 Interrupt Service Routines (Hardware Daisy-Chain!)
; ==============================================================================
ISR_CTC_CH0:                        ; Priority #1: 200 Hz Timer
    PUSH    AF
    PUSH    HL
    LD      HL, (CTC_CNT)
    INC     HL
    LD      (CTC_CNT), HL

    LD      A, (CTC_SUB)
    INC     A
    CP      200
    JR      C, .ctc_sub_ok
    XOR     A
    LD      HL, (ELAPSED_SEC)
    INC     HL
    LD      (ELAPSED_SEC), HL
.ctc_sub_ok:
    LD      (CTC_SUB), A
    POP     HL
    POP     AF
    EI
    RETI

ISR_SIO_A_RX:                       ; Priority #2: SIO Ch A Receive Char
    PUSH    AF
    PUSH    DE
    PUSH    HL
    IN      A, (SIO_DATA_A_PORT)    ; Read received byte (clears SIO Rx IRQ)
    LD      (SIO_LAST_CH), A
    ; Store in 16-byte ring buffer
    LD      D, A
    LD      A, (SIO_RX_HEAD)
    LD      E, A
    INC     A
    AND     0x0F
    LD      (SIO_RX_HEAD), A
    LD      A, D
    LD      D, 0
    LD      HL, SIO_RX_RING
    ADD     HL, DE
    LD      (HL), A

    LD      HL, (SIO_CNT)
    INC     HL
    LD      (SIO_CNT), HL
    POP     HL
    POP     DE
    POP     AF
    EI
    RETI

ISR_SIO_A_SPEC:                     ; Special Rx Condition (overrun/framing)
    PUSH    AF
    IN      A, (SIO_DATA_A_PORT)
    LD      A, 0x30                 ; WR0: Error Reset
    OUT     (SIO_CTRL_A_PORT), A
    POP     AF
    EI
    RETI

ISR_PIO_B:                          ; Priority #3: PIO Port B2 (DS3231 1 Hz SQW)
    PUSH    AF
    PUSH    HL
    LD      HL, (PIO_CNT)
    INC     HL
    LD      (PIO_CNT), HL
    LD      A, (PIO_BEAT)
    XOR     1
    LD      (PIO_BEAT), A
    POP     HL
    POP     AF
    EI
    RETI

ISR_DUMMY:
    EI
    RETI

; ==============================================================================
; V9938 Text 2 Dashboard Rendering
; ==============================================================================
DRAW_DASHBOARD:
    CALL    VDP_Clear_Screen
    LD      HL, 0
    LD      DE, STR_BOX_TOP
    CALL    PutS
    LD      HL, 80
    LD      DE, STR_TITLE
    CALL    PutS
    LD      HL, 2 * 80
    LD      DE, STR_BOX_MID
    CALL    PutS

    ; Rows 3..14 side walls
    LD      HL, 3 * 80
    LD      B, 12
.dw_lp:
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
    DJNZ    .dw_lp

    LD      HL, 4 * 80 + 3
    LD      DE, STR_HDR_INFO
    CALL    PutS

    LD      HL, 6 * 80 + 3
    LD      DE, STR_P1
    CALL    PutS
    LD      HL, 8 * 80 + 3
    LD      DE, STR_P2
    CALL    PutS
    LD      HL, 10 * 80 + 3
    LD      DE, STR_P3
    CALL    PutS

    LD      HL, 13 * 80 + 3
    LD      DE, STR_HINT
    CALL    PutS

    LD      HL, 15 * 80
    LD      DE, STR_BOX_BOT
    CALL    PutS
    RET

UPDATE_DASHBOARD:
    ; Row 6: CTC Ch 0 count (hex) + elapsed seconds + spinner
    LD      HL, 6 * 80 + 42
    DI
    LD      DE, (CTC_CNT)
    LD      BC, (ELAPSED_SEC)
    EI
    CALL    PRINT_HEX16_DE
    LD      DE, STR_SEC_LBL
    CALL    PutS
    LD      D, B
    LD      E, C
    CALL    PRINT_HEX16_DE
    LD      A, ' '
    CALL    PutC
    LD      A, (CTC_CNT)
    RRCA
    RRCA
    RRCA
    RRCA
    AND     0x03
    LD      E, A
    LD      D, 0
    PUSH    HL
    LD      HL, SPIN_CHARS
    ADD     HL, DE
    LD      A, (HL)
    POP     HL
    CALL    PutC

    ; Row 8: SIO Ch A Rx count (hex) + last char
    LD      HL, 8 * 80 + 42
    DI
    LD      DE, (SIO_CNT)
    LD      A, (SIO_LAST_CH)
    EI
    PUSH    AF
    CALL    PRINT_HEX16_DE
    LD      DE, STR_CHAR_LBL
    CALL    PutS
    POP     AF
    PUSH    AF
    CALL    PRINT_HEX8_A
    LD      A, ' '
    CALL    PutC
    LD      A, '('
    CALL    PutC
    POP     AF
    CP      0x20
    JR      C, .non_pr
    CP      0x7F
    JR      C, .do_pr
.non_pr:
    LD      A, '.'
.do_pr:
    CALL    PutC
    LD      A, ')'
    CALL    PutC

    ; Row 10: PIO B2 (DS3231 1 Hz) count (hex) + heartbeat dot
    LD      HL, 10 * 80 + 42
    DI
    LD      DE, (PIO_CNT)
    LD      A, (PIO_BEAT)
    EI
    PUSH    AF
    CALL    PRINT_HEX16_DE
    LD      DE, STR_BEAT_LBL
    CALL    PutS
    POP     AF
    OR      A
    LD      A, CH_CIRC
    JR      Z, .pr_beat
    LD      A, CH_BUL
.pr_beat:
    CALL    PutC
    RET

; Print 16-bit DE as 4 hex digits at VDP HL
PRINT_HEX16_DE:
    LD      A, D
    CALL    PRINT_HEX8_A
    LD      A, E
    CALL    PRINT_HEX8_A
    RET

PRINT_HEX8_A:
    PUSH    DE
    LD      DE, HEX_BUF
    CALL    Bin2Hex_DE
    XOR     A
    LD      (DE), A
    LD      DE, HEX_BUF
    CALL    PutS
    POP     DE
    RET

; ------------------------------------------------------------------------------
; Strings & Variables
; ------------------------------------------------------------------------------
STR_BOX_TOP:    DB CH_TL
                DUP 78
                DB CH_H
                EDUP
                DB CH_TR, 0
STR_BOX_MID:    DB CH_LT
                DUP 78
                DB CH_H
                EDUP
                DB CH_RT, 0
STR_BOX_BOT:    DB CH_BL
                DUP 78
                DB CH_H
                EDUP
                DB CH_BR, 0

STR_TITLE:      DB CH_V, "  Z80 MODE 2 (IM 2) VECTORED DAISY-CHAIN INTERRUPT TEST       [Q / ESC] Quit  ", CH_V, 0
STR_HDR_INFO:   DB "I-Reg = 0x48  (Hardware Priority: CTC -> SIO/2 -> PIO)", 0
STR_P1:         DB "#1 CTC Ch0 (200 Hz Timer)  [Vec 0x00]: 0x", 0
STR_P2:         DB "#2 SIO ChA (Serial RX)     [Vec 0x1C]: 0x", 0
STR_P3:         DB "#3 PIO B2  (DS3231 1Hz)    [Vec 0x20]: 0x", 0
STR_SEC_LBL:    DB "  Sec(hex): 0x", 0
STR_CHAR_LBL:   DB "  Last: 0x", 0
STR_BEAT_LBL:   DB "  1Hz Pulse: ", 0
STR_HINT:       DB "Type on Serial terminal to trigger SIO ChA IRQs; Q/ESC exits back to IM 1.", 0
SPIN_CHARS:     DB "|/-\\"

SAVED_STDIO:    DB 0
CTC_CNT:        DW 0
CTC_SUB:        DB 0
ELAPSED_SEC:    DW 0
SIO_CNT:        DW 0
SIO_LAST_CH:    DB 0
SIO_RX_HEAD:    DB 0
SIO_RX_TAIL:    DB 0
SIO_RX_RING:    DS 16
PIO_CNT:        DW 0
PIO_BEAT:       DB 0
SPIN_IDX:       DB 0
QUIT_FLAG:      DB 0
HEX_BUF:        DS 4

; ==============================================================================
; 256-Byte-Aligned Z80 IM 2 Vector Table @ 0x4800 (I = 0x48)
; ==============================================================================
    ASSERT $ <= 0x4800
    DS 0x4800 - $, 0x00
    ORG 0x4800

IM2_VEC_TABLE:
    ; 0x00..0x06 : Z80 CTC (Priority #1)
    DW ISR_CTC_CH0                  ; 0x4800: CTC Ch 0 (200 Hz Timer)
    DW ISR_DUMMY                    ; 0x4802: CTC Ch 1
    DW ISR_DUMMY                    ; 0x4804: CTC Ch 2
    DW ISR_DUMMY                    ; 0x4806: CTC Ch 3
    ; 0x08..0x0E : Unused
    DW ISR_DUMMY, ISR_DUMMY, ISR_DUMMY, ISR_DUMMY
    ; 0x10..0x1E : Z80 SIO/2 (Priority #2, Status Affects Vector)
    DW ISR_DUMMY                    ; 0x4810: SIO Ch B Tx Empty
    DW ISR_DUMMY                    ; 0x4812: SIO Ch B Ext/Status
    DW ISR_DUMMY                    ; 0x4814: SIO Ch B Rx Avail
    DW ISR_DUMMY                    ; 0x4816: SIO Ch B Special Rx
    DW ISR_DUMMY                    ; 0x4818: SIO Ch A Tx Empty
    DW ISR_DUMMY                    ; 0x481A: SIO Ch A Ext/Status
    DW ISR_SIO_A_RX                 ; 0x481C: SIO Ch A Rx Avail!
    DW ISR_SIO_A_SPEC               ; 0x481E: SIO Ch A Special Rx
    ; 0x20 : Z80 PIO Port B (Priority #3)
    DW ISR_PIO_B                    ; 0x4820: PIO Port B2 (DS3231 1 Hz SQW)
