; --------------------------------------------
; -------- test program for SDCARD -------------
; --------------------------------------------
    .ORG 0x4000

    JP Main

 ;   INCLUDE "./lib/diskio.asm"
    INCLUDE "./monitorv2/memoryMapv2.inc"
    INCLUDE "./monitorv2/lineEdit.asm"
    INCLUDE "./monitorv2/FAT_cmd.asm"
    INCLUDE "./lib/stdio.asm"
    INCLUDE "./lib/string.asm"

SDCARD_BUFFER  EQU 0x8000

SDCARD_WORKSPACE:
    BLOCK 0x100, 0x00
SAVED_STDIO_SELECT:
    DB 0x00

Main:
    ; Save original STDIO stream configuration to restore on exit
    LD A, (STDIO_STREAM_SELECT)
    LD (SAVED_STDIO_SELECT), A
    LD A, STREAM_OUT_VDP | STREAM_OUT_SERIAL | STREAM_IN_KEYBOARD | STREAM_IN_SERIAL
    LD (STDIO_STREAM_SELECT), A
    
    CALL FAT_BOOT_INIT_DCBs
    CALL FAT_CMD_INIT_DRIVES

    ; Auto-mount C: on startup (non-fatal if no card in C:)
    LD DE, SDCARD_Init1_MSG
    CALL SDCARD_MsgPrint
    LD A, 'C'
    CALL FAT_MOUNT
    CALL SDCARD_CodePrint

;     LD DE, SDCARD_Init1_MSG
;     CALL SDCARD_MsgPrint

;     LD A, 'C'
;     CALL FAT_MOUNT
;     JP C, .initError
;     CALL SDCARD_CodePrint

;     ld b, 0
; .delayLoop:
;     NOP
;     NOP
;     NOP
;     DJNZ .delayLoop

;     LD DE, SDCARD_Init1_MSG
;     CALL SDCARD_MsgPrint

;     LD A, 'B'
;     CALL FAT_MOUNT
;     JP C, .initError
;     CALL SDCARD_CodePrint


.loop:
    LD HL, (CURSOR_IDX)
    LD A, (SHELL_DRIVE_LETTER)
    CALL PutC
    LD A, '>'
    CALL PutC
    CALL LineEdit_Init
    ; LD HL, (CURSOR_IDX)
    CALL LineEdit
    LD DE, LF_CR
    CALL PutS
    LD (CURSOR_IDX), HL

    LD DE, LINE_EDIT_BUFFER_ADDRESS
    ; Check for drive switch command "B:" / "C:" (case-insensitive)
    INC DE
    LD A, (DE)
    CP ':'
    DEC DE
    JP Z, .switchDrive

    LD A, (DE)
    CP '~'
    JP Z, .exit
    CP 'l'
    JP Z, .ls
    CP 'c'
    JP Z, .cd
    CP 'm'
    JP Z, .mount
    CP 't'
    JP Z, .cat
    CP 'r'
    JP Z, .load
    CP 'x'
    JP Z, .run
    CP 'w'
    JP Z, .write
    CP 'd'
    JP Z, .rm
    CP 'k'
    JP Z, .mkdir
    CP 'p'
    JP Z, .rmdir
    CP 'y'
    JP Z, .cp
    JP .loop
.ls:
    INC DE
    LD HL, SDCARD_BUFFER
    CALL FAT_CMD_LS
    JP .print_result
.cd:
    INC DE
    LD HL, SDCARD_BUFFER
    CALL FAT_CMD_CD
    JP .print_result
.cat:
    INC DE
    CALL FAT_CMD_CAT
    JP .loop
.load:
    INC DE
    CALL FAT_CMD_LOAD
    JP .loop
.run:
    INC DE
    CALL FAT_CMD_RUN
    JP .loop
.write:
    INC DE
    CALL FAT_CMD_WRITE
    JP .loop
.rm:
    INC DE
    CALL FAT_CMD_RM
    JP .loop
.mkdir:
    INC DE
    CALL FAT_CMD_MKDIR
    JP .loop
.rmdir:
    INC DE
    CALL FAT_CMD_RMDIR
    JP .loop
.cp:
    INC DE
    CALL FAT_CMD_CP
    JP .loop
.switchDrive:
    LD A, (DE)
    CP 'a'
    JR C, .swUpper
    CP '{'
    JR NC, .swUpper
    AND 0xDF
.swUpper:
    LD B, A ; save target drive letter
    CALL FAT_SELECT_MIRROR_DCB
    JP C, .loop
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.MOUNTED)
    OR A
    JR NZ, .swActivate
    ; Not mounted yet: auto-mount before switching
    PUSH BC
    LD DE, SDCARD_Init1_MSG
    CALL SDCARD_MsgPrint
    POP BC
    LD A, B
    CALL FAT_MOUNT
    PUSH AF
    CALL SDCARD_CodePrint
    POP AF
    JP C, .loop ; mount failed: stay on previous drive
.swActivate:
    LD A, B
    CALL FAT_CMD_SET_DRIVE_PARAMS
    JP C, .loop
    LD (SHELL_DRIVE_LETTER), A
    JP .loop
.print_result
    LD DE, SDCARD_BUFFER
    CALL SDCARD_MsgPrintLN
    JP .loop
.mount:
    PUSH DE
    LD DE, SDCARD_Init1_MSG
    CALL SDCARD_MsgPrint
    POP DE
    INC DE
    LD A, (DE)
    CALL FAT_MOUNT
;    JP C, .initError
    CALL SDCARD_CodePrint
    JP .loop
.exit:
    ; Restore original STDIO stream configuration
    LD A, (SAVED_STDIO_SELECT)
    LD (STDIO_STREAM_SELECT), A
    RET
.error:
    CALL SDCARD_ErrorMsgPrint
    JP .loop
;    RET
.initError:
    ; PUSH DE
    ; LD DE, SDCARD_ERRROR_MSG
    ; CALL SDCARD_MsgPrint
    ; POP DE

    CALL SDCARD_ErrorMsgPrint
    RET

SDCARD_MsgPrint: ; print message in DE
    PUSH HL
    LD HL, (CURSOR_IDX)
    CALL PutS
    LD (CURSOR_IDX), HL
    POP HL
    RET

SDCARD_MsgPrintLengthLN: ; print message in DE, length B
    PUSH HL
    LD HL, (CURSOR_IDX)
    CALL PutS_Length
    LD DE, LF_CR
    CALL PutS
    LD (CURSOR_IDX), HL
    POP HL
    RET

SDCARD_MsgPrintLN: ; print message in DE
    PUSH HL
    LD HL, (CURSOR_IDX)
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    POP HL
    RET

SDCARD_CodePrint: ; print code in A as hex
    PUSH AF
    PUSH DE
    PUSH HL
    LD DE, SDCARD_WORKSPACE
    JP NC, .noCarry
    LD A, '-'
    LD (DE), A
    INC DE
.noCarry:
    CALL Bin2Hex_DE ; Convert response to string for display
    LD A, 0x00
    LD (DE), A
    LD DE, SDCARD_WORKSPACE
    LD HL, (CURSOR_IDX)
    CALL PutS_LN ; Print 
    LD (CURSOR_IDX), HL
    POP HL
    POP DE
    POP AF
    RET

SDCARD_ErrorMsgPrint: ; print and error message for error code in A
    PUSH AF
    PUSH DE
    PUSH HL

    LD DE, SDCARD_ERRROR_MSG
    LD HL, (CURSOR_IDX)
    CALL PutS
    LD DE, SDCARD_WORKSPACE
    CALL Bin2Hex_DE ; Convert response to string for display
    LD A, 0x00
    LD (DE), A
    LD DE, SDCARD_WORKSPACE
    CALL PutS_LN
    LD (CURSOR_IDX), HL

    POP HL
    POP DE
    POP AF
    RET

; Text Constants
LF_CR:
    DB 0x0D, 0x0A, 0x00
SDCARD_Init1_MSG:
    DB "Starting Initialisation 1 : ", 0x00
SDCARD_Init2_MSG:
    DB "Starting Initialisation 2 : ", 0x00
SDCARD_INIT_SUCCESS_MSG:
    DB "SD Card initialized successfully.", 0x00
SDCARD_ERRROR_MSG:
    DB "Error: ", 0x00
SDCARD_SPACE:
    DB " - ", 0x00



