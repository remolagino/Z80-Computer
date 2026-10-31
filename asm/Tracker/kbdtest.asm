


    ORG     0x4000          ; Start address
    JP START

    include "../lib/stdio.asm"
    include "../monitorv2/memoryMapv2.inc"
    include "mkeyboard.asm"
    include "ym3812driver.asm"

START:

    LD A, 0x33
    LD (0xc0c5), A  ; set the STDIO to keyb-screen + serial 

    LD HL, (CURSOR_IDX)
    LD DE, START_MSG
    CALL PutS_LN
    LD (CURSOR_IDX), HL

    CALL mKeyboard_Init

; Define keyboard handlers for key pressed and key released events
    LD HL, kbdtest_onkeypressed
    LD (M_KEYBOARD_ONKEYPRESSED_HANDLER), HL
    LD HL, kbdtest_onkeyreleased
    LD (M_KEYBOARD_ONKEYRELEASED_HANDLER), HL

    CALL YM_RESET        ; Properly reset the YM3812

    CALL YM_INIT_CHANNELS 

;     LD IX, YM_GRAND_PIANO
;     LD HL, YM3812_OPERATOR_CHANNEL_LOCATION
;     LD B, 9
; .initInstrumentLoop:
;     CALL YM_SET_INSTRUMENT ; Set the instrument parameters for channel 0
;     DJNZ .initInstrumentLoop

.mainLoop:
    CALL mKeyboard_Scan

    JP NC, .mainLoop

    CALL    YM_RESET        ; Properly reset the YM3812
    LD HL, (CURSOR_IDX)
    LD DE, END_MSG
    CALL PutS_LN
    LD (CURSOR_IDX), HL

    LD A, 0x11
    LD (0xc0c5), A

    RET

kbdtest_onkeypressed:
    LD A, (IX)

    CP '²'
    JP Z, kbdtest_end
    CP '*'
    RET Z
;    CP 'a'
;    CALL Z, playNote
    CALL playNote
    OR A

    PUSH DE
    PUSH HL
    LD HL, (CURSOR_IDX)
    LD DE, KEY_PRESSED_MSG
    CALL PutS
    LD A, (IX)
    CALL PutC
    LD DE, CR_LF
    CALL PutS
    LD (CURSOR_IDX), HL
    POP HL
    POP DE
    RET

kbdtest_onkeyreleased:
    LD A, (IX)
    CP '²'
    JP Z, kbdtest_end
    CP '*'
    RET Z
;    CP 'a'
;    CALL Z, stopNote
    CALL stopNote
    OR A ; reset carry flag

    PUSH DE
    PUSH HL
    LD HL, (CURSOR_IDX)
    LD DE, KEY_RELEASED_MSG
    CALL PutS
    LD A, (IX)
    CALL PutC
    LD DE, CR_LF
    CALL PutS
    LD (CURSOR_IDX), HL
    POP HL
    POP DE
    RET

playNote:
    PUSH BC
    PUSH DE

    LD B, A ; store the key for later
; channel select
    CALL YM_CHANNEL_SELECT
    JP C, .endPlayNote
    LD C, A
    LD A, B ; retrieve the key for the pitch
    SUB 'a'
    LD E, A
    LD B, 0x03
    CALL YM_SET_FREQ 

    CALL YM_GATE_ON

.endPlayNote:
    POP DE
    POP BC
    RET

stopNote:     ; Turn off the note
    CALL YM_CHANNEL_DESELECT
    JP C, .endStopNote
    LD C, A
    CALL YM_GATE_OFF

.endStopNote:
    RET

kbdtest_end:
    SCF
    RET



CR_LF     DB 0x0D, 0x0A, 0x00
START_MSG DB "YM3812 Test Program", 0x00
END_MSG   DB "Program ended", 0x00
KEY_PRESSED_MSG DB "Key Pressed  : ", 0x00
KEY_RELEASED_MSG DB "Key Released : ", 0x00

    END