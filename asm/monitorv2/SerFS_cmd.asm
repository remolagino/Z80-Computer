    IFNDEF __SERFS_CMD__
    DEFINE __SERFS_CMD__ 1

; ------------------------------------------------------
; SerFS_cmd.asm - Serial File System (Drive A: via SIO B)
; Supports: ls, cd, cwd, cat, run, cp (A->A, A->SD, SD->A)
; ------------------------------------------------------

    include "memoryMapv2.inc"
    include "../lib/stdio.asm"
    include "../lib/serial.asm"
    include "../lib/string.asm"
    include "../lib/fs_api.asm"

EOT EQU 0x04
ENQ EQU 0x05
ACK EQU 0x06

SerFS_Init:
    PUSH HL
    LD A, 'A'
    LD (DRIVE_LETTER), A
    LD A, FS_SERIAL
    LD (FILE_SYSTEM), A
    LD HL, SerFS_Cmd_ls
    LD (FS_CMD_LS), HL
    LD HL, SerFS_Cmd_cd
    LD (FS_CMD_CD), HL
    LD HL, SerFS_Cmd_cwd
    LD (FS_CMD_CWD), HL
    LD HL, SerFS_Cmd_run
    LD (FS_CMD_RUN), HL
    LD HL, SerFS_Cmd_cat
    LD (FS_CMD_CAT), HL
    POP HL
    RET

; ------------------------------------------------------
; SerFS_SendByteB: Send single byte in A over SIO B (ROM-safe, preserves AF/HL)
; ------------------------------------------------------
SerFS_SendByteB:
    PUSH HL
    PUSH AF                     ; Stack: [F at SP+0, A at SP+1]
    LD HL, 1
    ADD HL, SP
    CALL SendCharB_HL
    POP AF
    POP HL
    RET

; ------------------------------------------------------
; SerFS_SendCmdStr: Send "<cmd>[ <arg>]\n" over SIO B
; * Input: HL = null-terminated command name, DE = null-terminated arg (may be "")
; ------------------------------------------------------
SerFS_SendCmdStr:
    PUSH AF
    PUSH DE
    PUSH HL
.cmd_lp:
    LD A, (HL)
    OR A
    JR Z, .check_arg
    CALL SendCharB_HL
    INC HL
    JR .cmd_lp
.check_arg:
    LD A, (DE)
    OR A
    JR Z, .send_nl
    LD A, ' '
    CALL SerFS_SendByteB
    EX DE, HL
.arg_lp:
    LD A, (HL)
    OR A
    JR Z, .send_nl
    CALL SendCharB_HL
    INC HL
    JR .arg_lp
.send_nl:
    LD A, 0x0A
    CALL SerFS_SendByteB
    POP HL
    POP DE
    POP AF
    RET

; ------------------------------------------------------
; SerFS_RecvAndPrint: Buffer bytes from SIO B into WORKING_MEMORY_START
; until EOT (0x04), then print via PutS (avoids SIO RX FIFO overrun at 57600 baud).
; ------------------------------------------------------
SerFS_RecvAndPrint:
    PUSH AF
    PUSH DE
    PUSH HL
    LD HL, WORKING_MEMORY_START
.rx_lp:
    CALL ReceiveChar_B_TO_
    JR C, .rx_timeout
    CP EOT
    JR Z, .rx_done
    LD (HL), A
    INC HL
    JR .rx_lp
.rx_timeout:
    CALL SerFS_PrintTimeout
    POP HL
    POP DE
    POP AF
    RET
.rx_done:
    XOR A
    LD (HL), A
    LD DE, WORKING_MEMORY_START
    LD HL, (CURSOR_IDX)
    CALL PutS
    LD (CURSOR_IDX), HL
    POP HL
    POP DE
    POP AF
    RET

SerFS_PrintTimeout:
    PUSH DE
    PUSH HL
    LD HL, (CURSOR_IDX)
    LD DE, SERFS_TIMEOUT_MSG
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    POP HL
    POP DE
    RET

; ------------------------------------------------------
; Text commands on A: (DE = arg string with any "A:" prefix stripped)
; ------------------------------------------------------
SerFS_Cmd_ls:
    LD HL, SERFS_STR_LS
    CALL SerFS_SendCmdStr
    JP SerFS_RecvAndPrint

SerFS_Cmd_cd:
    LD HL, SERFS_STR_CD
    CALL SerFS_SendCmdStr
    JP SerFS_RecvAndPrint

SerFS_Cmd_cwd:
    LD HL, SERFS_STR_CWD
    LD DE, SERFS_STR_EMPTY
    CALL SerFS_SendCmdStr
    JP SerFS_RecvAndPrint

SerFS_Cmd_cat:
    LD HL, SERFS_STR_CAT
    CALL SerFS_SendCmdStr
    JP SerFS_RecvAndPrint

SerFS_Cmd_CpA2A:
    LD HL, SERFS_STR_CP
    CALL SerFS_SendCmdStr
    JP SerFS_RecvAndPrint

; ------------------------------------------------------
; SerFS_Cmd_run: Download binary from A: to PROGRAM_BASE_ADDRESS ($4000) and run
; * Input: DE = filename (with any "A:" prefix stripped)
; ------------------------------------------------------
SerFS_Cmd_run:
    LD HL, SERFS_STR_RUN
    CALL SerFS_SendCmdStr

    CALL ReceiveChar_B_TO_      ; ACK or NACK
    JP C, SerFS_PrintTimeout
    CP ACK
    JP NZ, SerFS_RecvAndPrint

    LD DE, WORKING_MEMORY_START
    CALL ReceiveChar_B_TO_      ; Size MSB
    JP C, SerFS_PrintTimeout
    LD B, A
    CALL Bin2Hex_DE
    CALL ReceiveChar_B_TO_      ; Size LSB
    JP C, SerFS_PrintTimeout
    LD C, A
    CALL Bin2Hex_DE
    XOR A
    LD (DE), A
    LD HL, (CURSOR_IDX)
    LD DE, CMD_RUN_RECEIVING_MSG
    CALL PutS
    LD DE, WORKING_MEMORY_START
    CALL PutS
    LD (CURSOR_IDX), HL

    LD HL, PROGRAM_BASE_ADDRESS
.receive_loop:
    CALL ReceiveChar_B_TO_
    JP C, SerFS_PrintTimeout
    LD (HL), A
    DEC BC
    INC HL
    LD A, C
    OR B
    JR Z, .end_loop
    LD A, C
    AND 0x7F
    JR NZ, .receive_loop
    PUSH HL
    LD HL, (CURSOR_IDX)
    LD A, '.'
    CALL PutC
    LD (CURSOR_IDX), HL
    POP HL
    JR .receive_loop
.end_loop:
    CALL ReceiveChar_B_TO_      ; Trailing EOT
    LD HL, (CURSOR_IDX)
    LD DE, CMD_RUN_DOWNLOADED
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    CALL PROGRAM_BASE_ADDRESS
    RET

; ------------------------------------------------------
; SerFS_CpFromA_ToSD
; Streams a file from A: (serialFS.py "get") into already-created SD FS_FILE_HANDLE.
; * Input: DE = source filename on A: (stripped)
;          SD destination file must already be opened via FS_CreateFile!
; * Output: Carry clear on success, Carry set on error (closes SD handle)
; ------------------------------------------------------
SerFS_CpFromA_ToSD:
    PUSH BC
    PUSH DE
    PUSH HL

    LD HL, SERFS_STR_GET
    CALL SerFS_SendCmdStr

    CALL ReceiveChar_B_TO_      ; ACK or NACK
    JR C, .get_pre_to
    CP ACK
    JR Z, .get_ack
    CALL SerFS_RecvAndPrint
    SCF
    POP HL
    POP DE
    POP BC
    RET
.get_pre_to:
    CALL SerFS_PrintTimeout
    SCF
    POP HL
    POP DE
    POP BC
    RET
.get_to:
    CALL SerFS_PrintTimeout
    CALL FS_CloseFile
    SCF
    POP HL
    POP DE
    POP BC
    RET

.get_ack:
    ; Read 4-byte little-endian file size into SERFS_REM_SIZE (never FAT_TMP_DWORD!)
    LD HL, SERFS_REM_SIZE
    LD B, 4
.rd_sz:
    CALL ReceiveChar_B_TO_
    JR C, .get_pre_to
    LD (HL), A
    INC HL
    DJNZ .rd_sz

    ; Source file confirmed on A: -> now create destination file on SD
    LD HL, (SHELL_CP_DST_DIR)
    LD DE, WORKING_MEMORY_START
    CALL FS_CreateFile
    JR C, .get_create_err

.get_loop:
    ; Stop if 32-bit SERFS_REM_SIZE == 0
    LD HL, SERFS_REM_SIZE
    LD A, (HL)
    INC HL
    OR (HL)
    INC HL
    OR (HL)
    INC HL
    OR (HL)
    JR Z, .get_done

    ; chunk = min(SERFS_REM_SIZE, 512) -> BC
    LD HL, SERFS_REM_SIZE + 2
    LD A, (HL)
    INC HL
    OR (HL)
    JR NZ, .chunk_512
    LD HL, (SERFS_REM_SIZE)
    LD DE, 512
    OR A
    SBC HL, DE
    JR NC, .chunk_512
    LD BC, (SERFS_REM_SIZE)
    JR .do_chunk
.chunk_512:
    LD BC, 512

.do_chunk:
    ; Send ACK to request next chunk from serialFS.py
    LD A, ACK
    CALL SerFS_SendByteB

    ; Receive BC bytes into WORKING_MEMORY_START
    PUSH BC
    LD HL, WORKING_MEMORY_START
.rx_chunk:
    CALL ReceiveChar_B_TO_
    JR C, .rx_to
    LD (HL), A
    INC HL
    DEC BC
    LD A, B
    OR C
    JR NZ, .rx_chunk
    POP BC

    ; Write BC bytes to SD file
    PUSH BC
    LD HL, WORKING_MEMORY_START
    CALL FS_WriteBytes
    POP HL                      ; HL = chunk size written
    JR C, .get_sd_err

    ; SERFS_REM_SIZE -= chunk
    LD BC, SERFS_REM_SIZE
    LD DE, SERFS_REM_SIZE
    CALL MATH_SUB_WORD_TO_DWORD
    JR .get_loop

.rx_to:
    POP BC
    JR .get_to

.get_done:
    CALL ReceiveChar_B_TO_      ; Consume trailing EOT from serialFS.py
    CALL FS_CloseFile
    JR C, .get_err_ret
    XOR A
    POP HL
    POP DE
    POP BC
    RET

.get_sd_err:
    ; Abort PC transfer by sending EOT instead of ACK, then close SD
    LD A, EOT
    CALL SerFS_SendByteB
    CALL ReceiveChar_B_TO_      ; Consume PC's abort EOT
    CALL FS_CloseFile
.get_err_ret:
    SCF
    POP HL
    POP DE
    POP BC
    RET
.get_create_err:
    LD A, EOT
    CALL SerFS_SendByteB
    CALL ReceiveChar_B_TO_
    JR .get_err_ret

; ------------------------------------------------------
; SerFS_CpFromSD_ToA
; Streams open SD FS_FILE_HANDLE to A: (serialFS.py "put").
; * Input: DE = destination filename on A: (stripped)
;          SD source file must already be opened via FS_OpenFile!
; * Output: Carry clear on success, Carry set on error (closes SD handle)
; ------------------------------------------------------
SerFS_CpFromSD_ToA:
    PUSH BC
    PUSH DE
    PUSH HL

    ; Build "<dst_name> <8-hex-size>" in SHELL_TMP_STRING
    LD HL, SHELL_TMP_STRING
    CALL CopyStringDE2HL        ; HL = end (points at NUL)
    ; Find NUL at end of SHELL_TMP_STRING
    LD DE, SHELL_TMP_STRING
.find_end:
    LD A, (DE)
    OR A
    JR Z, .append_sz
    INC DE
    JR .find_end
.append_sz:
    LD A, ' '
    LD (DE), A
    INC DE
    LD A, (FS_FILE_HANDLE + FS_FILE.FILE_SIZE + 3)
    CALL Bin2Hex_DE
    LD A, (FS_FILE_HANDLE + FS_FILE.FILE_SIZE + 2)
    CALL Bin2Hex_DE
    LD A, (FS_FILE_HANDLE + FS_FILE.FILE_SIZE + 1)
    CALL Bin2Hex_DE
    LD A, (FS_FILE_HANDLE + FS_FILE.FILE_SIZE)
    CALL Bin2Hex_DE
    XOR A
    LD (DE), A

    LD HL, SERFS_STR_PUT
    LD DE, SHELL_TMP_STRING
    CALL SerFS_SendCmdStr

    CALL ReceiveChar_B_TO_      ; ACK or NACK
    JR C, .put_to
    CP ACK
    JR Z, .put_loop
    CALL SerFS_RecvAndPrint
    CALL FS_CloseFile
    SCF
    POP HL
    POP DE
    POP BC
    RET
.put_to:
    CALL SerFS_PrintTimeout
    JR .put_err

.put_loop:
    LD HL, WORKING_MEMORY_START
    LD BC, 512
    CALL FS_ReadBytes
    JR C, .put_err
    JR Z, .put_done             ; EOF (BC == 0)

    ; Send BC bytes from WORKING_MEMORY_START over SIO B
    LD HL, WORKING_MEMORY_START
.tx_chunk:
    CALL SendCharB_HL
    INC HL
    DEC BC
    LD A, B
    OR C
    JR NZ, .tx_chunk

    ; Wait for ACK from PC before reading next 512B chunk from SD
    CALL ReceiveChar_B_TO_
    JR C, .put_to
    CP ACK
    JR NZ, .put_err
    JR .put_loop

.put_done:
    CALL ReceiveChar_B_TO_      ; Consume trailing EOT from serialFS.py
    CALL FS_CloseFile
    XOR A
    POP HL
    POP DE
    POP BC
    RET

.put_err:
    CALL FS_CloseFile
    SCF
    POP HL
    POP DE
    POP BC
    RET

; ------------------------------------------------------
; Strings
; ------------------------------------------------------
SERFS_STR_LS:       DB "ls", 0x00
SERFS_STR_CD:       DB "cd", 0x00
SERFS_STR_CWD:      DB "cwd", 0x00
SERFS_STR_CAT:      DB "cat", 0x00
SERFS_STR_RUN:      DB "run", 0x00
SERFS_STR_CP:       DB "cp", 0x00
SERFS_STR_GET:      DB "get", 0x00
SERFS_STR_PUT:      DB "put", 0x00
SERFS_STR_EMPTY:    DB 0x00

CMD_RUN_RECEIVING_MSG:
    DB "Receiving file - Size : 0x", 0x00
CMD_RUN_DOWNLOADED:
    DB "File Downloaded", 0x00
SERFS_TIMEOUT_MSG:
    DB "SerialFS Timeout", 0x00

    ENDIF
