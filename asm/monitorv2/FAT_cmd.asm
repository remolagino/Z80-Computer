; ------------------------------------------------------
; -                   FAT_cmd.asm                      -
; -      FAT16  shell command : ls, cd, cat ....       -
; ------------------------------------------------------

    
    IFNDEF __FAT_CMD__
    DEFINE __FAT_CMD__ 1

    INCLUDE "../lib/fs_api.asm"
    INCLUDE "../lib/doubleDabble.asm"


; Shell state & buffers live in Slot 3 RAM (see memoryMapv2.inc)
    
; Initialise the shell with drive C at the root (cold-boot safe for ROM)
FAT_CMD_INIT_DRIVES:
    PUSH AF
    PUSH HL
    LD A, 'C'
    LD (SHELL_DRIVE_LETTER), A
    LD HL, 0x0000
    LD (SHELL_CURRENT_DIR_C), HL
    LD (SHELL_CURRENT_DIR_B), HL
    XOR A
    LD (SHELL_START_PATH_C), A
    LD (SHELL_START_PATH_B), A
    LD HL, SHELL_CANONICAL_PATH_C
    LD (HL), '/'
    INC HL
    LD (HL), A
    LD HL, SHELL_CANONICAL_PATH_B
    LD (HL), '/'
    INC HL
    LD (HL), A
    LD A, 'C'
    CALL FAT_CMD_SET_DRIVE_PARAMS
    POP HL
    POP AF
    RET

; Set current dir and canonical path variables based on the drive letter
; * input : drive letter in A
FAT_CMD_SET_DRIVE_PARAMS:
    CP 'B'
    JP Z, .setB
    CP 'b'
    JP Z, .setB
    CP 'C'
    JP Z, .setC
    CP 'c'
    JP Z, .setC
    SCF ; drive is neither B or C
    RET
.setB:
    PUSH HL
    LD HL, SHELL_CURRENT_DIR_B
    LD (SHELL_CURRENT_DIR_ADDR), HL
    LD HL, SHELL_CANONICAL_PATH_B
    LD (SHELL_CANONICAL_PATH_ADDR), HL
    POP HL
    RET
.setC:
    PUSH HL
    LD HL, SHELL_CURRENT_DIR_C
    LD (SHELL_CURRENT_DIR_ADDR), HL
    LD HL, SHELL_CANONICAL_PATH_C
    LD (SHELL_CANONICAL_PATH_ADDR), HL
    POP HL
    RET


; Cmd LS. Parse cmd line in (DE)
; * Result (printable text) in (HL)
; * success A=0x00, Carry flag reset
; * failure : A= error code, Carry flag set
FAT_CMD_LS:
    PUSH BC
    PUSH DE
    PUSH HL
    LD (SHELL_OUT_ADDR), HL
    INC DE
    LD A, (DE)
    CP ':'
    JP NZ, .useCurrentDrive
    DEC DE
    LD A, (DE); get the drive letter
    INC DE
    INC DE
    JP .setMirrorDCB
.useCurrentDrive:
    DEC DE ; put DE back at begining of buffer
    LD A, (SHELL_DRIVE_LETTER)
.setMirrorDCB:
    CALL FAT_CMD_SET_DRIVE_PARAMS
    CALL FAT_SELECT_MIRROR_DCB
    JP C, .driveError
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.MOUNTED)
    CP 0x00
    JP Z, .driveError

    LD (SHELL_CMD_PARAM_ADDR), DE
    LD HL, SHELL_TMP_STRING
    CALL CopyStringDE2HL ; copy line edit buffer to workspace

    LD HL, (SHELL_CURRENT_DIR_ADDR)
    LD A, (HL)
    LD E, A
    INC HL
    LD A, (HL)
    LD D, A
    EX DE, HL
;    LD HL, (SHELL_CURRENT_DIR)
    LD DE, SHELL_TMP_STRING
    CALL FS_followPath
    JP C, .notFound

    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    AND 0x10
    CP 0x10
    JP NZ, .file


    LD DE, (SHELL_CANONICAL_PATH_ADDR)
    ; LD A, (HL)
    ; LD E, A
    ; INC HL
    ; LD A, (HL)
    ; LD D, A
;    LD DE, SHELL_CANONICAL_PATH
    LD HL, SHELL_TMP_STRING
    CALL CopyStringDE2HL ; copy canonical path to tmp

    LD HL, SHELL_TMP_STRING
    LD DE, (SHELL_CMD_PARAM_ADDR) 
    CALL FATtools_CanonicalizePath

    LD DE, (SHELL_OUT_ADDR)
; Put the name of the volume:
    LD HL, FAT_CMD_LS_VolLabel
    CALL CopyStringHL2DE
    LD HL, FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.VOL_LABEL
    CALL CopyStringHL2DE
    LD A, 0x0A
    LD (DE), A
    INC DE
    LD A, 0x0D
    LD (DE), A
    INC DE
; Put the canonical path:
    LD HL, FAT_CMD_LS_DirOf
    CALL CopyStringHL2DE
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER)
    LD (DE), A
    INC DE
    LD A, ':'
    LD (DE), A
    INC DE
    LD HL, SHELL_TMP_STRING
    CALL CopyStringHL2DE
    LD A, 0x0A
    LD (DE), A
    INC DE
    LD A, 0x0D
    LD (DE), A
    INC DE
    CALL FAT_CMD_ListDir
    JP C, .driveError
    POP HL
    POP DE
    POP BC
    RET
.file:
    LD DE, (SHELL_OUT_ADDR)
    LD HL, FAT_CMD_LS_File
    CALL CopyStringHL2DE
    LD HL, (SHELL_CMD_PARAM_ADDR)
    CALL CopyStringHL2DE
    POP HL
    POP DE
    POP BC
    RET
.notFound:
;    LD BC, DE ; put the unfound token in BC
    LD DE, (SHELL_OUT_ADDR)
    LD HL, FAT_CMD_LS_NotFound
    CALL CopyStringHL2DE
    LD HL, BC ; BC contains the address on the token not found
    CALL CopyStringHL2DE
    POP HL
    POP DE
    POP BC
    RET
.driveError:
    JP FAT_CMD_DriveErrCommon


; Cmd CD. Parse cmd line in (DE)
; * Result: currrent dir set to cluster
; * result message in (HL)
; * success A=0x00, Carry flag reset
; * failure : A= error code, Carry flag set
FAT_CMD_CD:
    PUSH BC
    PUSH DE
    PUSH HL
    LD (SHELL_OUT_ADDR), HL
    INC DE
    LD A, (DE)
    CP ':'
    JP NZ, .useCurrentDrive
    DEC DE
    LD A, (DE); get the drive letter
    INC DE
    INC DE
    JP .setMirrorDCB
.useCurrentDrive:
    DEC DE ; put DE back at begining of buffer
    LD A, (SHELL_DRIVE_LETTER)
.setMirrorDCB:
    CALL FAT_CMD_SET_DRIVE_PARAMS
    CALL FAT_SELECT_MIRROR_DCB
    JP C, .driveError
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.MOUNTED)
    CP 0x00
    JP Z, .driveError

    LD (SHELL_CMD_PARAM_ADDR), DE
    LD HL, SHELL_TMP_STRING
    CALL CopyStringDE2HL ; copy line edit buffer to workspace

    LD HL, (SHELL_CURRENT_DIR_ADDR)
    LD A, (HL)
    LD E, A
    INC HL
    LD A, (HL)
    LD D, A
    EX DE, HL
;    LD HL, (SHELL_CURRENT_DIR)
    LD DE, SHELL_TMP_STRING
    CALL FS_followPath
    JP C, .notFound

    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    AND 0x10
    CP 0x10
    JP NZ, .file


    LD HL, (SHELL_CURRENT_DIR_ADDR)
    LD (HL), C
    INC HL
    LD (HL), B
;    LD (SHELL_CURRENT_DIR), BC

    LD HL, (SHELL_CANONICAL_PATH_ADDR)
    ; LD A, (HL)
    ; LD E, A
    ; INC HL
    ; LD A, (HL)
    ; LD D, A
    ; EX DE, HL
;    LD HL, SHELL_CANONICAL_PATH
    LD DE, (SHELL_CMD_PARAM_ADDR) 
    CALL FATtools_CanonicalizePath

    LD DE, (SHELL_OUT_ADDR)
; Put the canonical path:
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER)
    LD (DE), A
    INC DE
    LD A, ':'
    LD (DE), A
    INC DE

;    PUSH DE
    LD HL, (SHELL_CANONICAL_PATH_ADDR)
;    LD A, (HL)
;    LD E, A
;    INC HL
;    LD A, (HL)
;    LD D, A
;    EX DE, HL
;    POP DE
;    LD HL, SHELL_CANONICAL_PATH
    CALL CopyStringHL2DE
    LD A, 0x0A
    LD (DE), A
    INC DE
    LD A, 0x0D
    LD (DE), A
    INC DE
    LD A, 0x00
    LD (DE), A
    POP HL
    POP DE
    POP BC
    RET
.file:
    LD DE, (SHELL_OUT_ADDR)
    LD HL, FAT_CMD_LS_File
    CALL CopyStringHL2DE
    LD HL, (SHELL_CMD_PARAM_ADDR)
    CALL CopyStringHL2DE
    POP HL
    POP DE
    POP BC
    RET
.notFound:
;    LD BC, DE ; put the unfound token in BC
    LD DE, (SHELL_OUT_ADDR)
    LD HL, FAT_CMD_LS_NotFound
    CALL CopyStringHL2DE
    LD HL, BC ; BC contains the address on the token not found
    CALL CopyStringHL2DE
    POP HL
    POP DE
    POP BC
    RET
.driveError:
    JP FAT_CMD_DriveErrCommon




; Shared drive error handler for FAT_CMD_LS & FAT_CMD_CD
FAT_CMD_DriveErrCommon:
    XOR A
    LD (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.MOUNTED), A
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER)
    CP 'B'
    JR NZ, .unm_c
    XOR A
    LD (FAT_DCB_B + FAT_DRIVE_CONTROL.MOUNTED), A
    JR .pr_err
.unm_c:
    CP 'C'
    JR NZ, .pr_err
    XOR A
    LD (FAT_DCB_C + FAT_DRIVE_CONTROL.MOUNTED), A
.pr_err:
    LD DE, (SHELL_OUT_ADDR)
    LD HL, FAT_CMD_LS_Error
    CALL CopyStringHL2DE
    SCF
    POP HL
    POP DE
    POP BC
    RET


; SHELL_ListDir : list the files and directory in a directory
; * Params : cluster number in BC
; * Result in (DE)
; * success A=0x00, Carry flag reset
; * failure : A= error code, Carry flag set
FAT_CMD_ListDir:
    PUSH BC
    PUSH DE
    PUSH HL
; init var and read first sector
    LD HL, BC
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER)
    CALL FS_OpenDir
    JP C, .error
; iterate on the directory entries  in the sector
.entryLoop:
    LD A, (IX)
    CP 0x00
    JP Z, .exit
    CP 0xE5
    JP Z, .nextEntry
    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    AND 0x0E ; skip Hidden (0x02), System (0x04), Volume Label (0x08), and LFN (0x0F)
    JP NZ, .nextEntry
    ; do the stuff on the dir entry
    CALL FAT_CMD_DirEntryFormat
    ; end of stuff on the dir entry, now we loop
.nextEntry:
    CALL FS_GetNextEntry
    JP C, .error
    JP NZ, .entryLoop
.exit:
    LD A, 0x00
    LD (DE), A
    OR A
    POP HL
    POP DE
    POP BC
    RET
.error:
    XOR A
    LD (DE), A ; always null-terminate output buffer on error
    SCF
    POP HL
    POP DE
    POP BC
    RET
   

; Create a formated string (\n terminated) of the dir entry
; * Dir entry in IX
; * result string in (DE)
; * HL at the end of the string for next iteration
FAT_CMD_DirEntryFormat:
    PUSH BC
    PUSH HL
    LD A, (IX + FAT_DIR_ENTRY.LAST_MODIF_DATE)
    LD C, A
    LD A, (IX + FAT_DIR_ENTRY.LAST_MODIF_DATE + 1)
    LD B, A
    CALL FATtools_WordToDate
    LD A, ' '
    LD (DE), A
    INC DE
    LD A, (IX + FAT_DIR_ENTRY.LAST_MODIF_TIME)
    LD C, A
    LD A, (IX + FAT_DIR_ENTRY.LAST_MODIF_TIME + 1)
    LD B, A
    CALL FATtools_WordToTime
    LD A, ' '
    LD (DE), A
    INC DE
    LD A, ' '
    LD (DE), A
    INC DE
    LD A, ' '
    LD (DE), A
    INC DE

    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    AND 0x10 ; Bit 4 = Directory attribute
    JP Z, .displaySize
    LD A, ' '
    LD (DE), A
    INC DE
    LD A, ' '
    LD (DE), A
    INC DE
    LD A, ' '
    LD (DE), A
    INC DE
    LD A, '<'
    LD (DE), A
    INC DE
    LD A, 'D'
    LD (DE), A
    INC DE
    LD A, 'I'
    LD (DE), A
    INC DE
    LD A, 'R'
    LD (DE), A
    INC DE
    LD A, '>'
    LD (DE), A
    INC DE
    JP .displayName
.displaySize:
    PUSH DE
    LD B, (IX + FAT_DIR_ENTRY.SIZE + 3)
    LD C, (IX + FAT_DIR_ENTRY.SIZE + 2)
    LD D, (IX + FAT_DIR_ENTRY.SIZE + 1)
    LD E, (IX + FAT_DIR_ENTRY.SIZE)
    LD HL, SHELL_TMPBCD
    CALL DBDAB_bin2dec_dword
    POP DE
    LD A, 4 ; no file of size 100MB or more
    CALL Dbdab_printable
.displayName:
    LD A, 0x09 ; tab
    LD (DE), A
    INC DE
; init filename loop
    PUSH IX ; put IX in HL
    POP HL
    LD B, 8
.fileNameLoop:
    LD A, (HL)
    CP ' '
    JP Z, .skipSpaceInName
    LD (DE), A
    INC DE
.skipSpaceInName:
    INC HL
    DJNZ .fileNameLoop
    LD A, '.'
    LD (DE), A
    INC DE
    LD B, 3
.extLoop:
    LD A, (HL)
    CP ' '
    JP Z, .skipSpaceInExt
    LD (DE), A
    INC DE
.skipSpaceInExt:
    INC HL
    DJNZ .extLoop
    DEC DE
    LD A, (DE)
    CP '.'
    JP NZ, .eol
    LD A, ' '
    LD (DE), A
.eol:
    INC DE
    LD A, 0x0A
    LD (DE), A
    INC DE
    LD A, 0x0D
    LD (DE), A
    INC DE

    POP HL
    POP BC
    RET


FAT_CMD_LS_VolLabel:
    DB 'Volume Label : ', 0x00
FAT_CMD_LS_DirOf:
    DB "Directory of ", 0x00
FAT_CMD_LS_File:
    DB "File : ", 0x00
FAT_CMD_LS_NotFound:
    DB "Not Found : ", 0x00
FAT_CMD_LS_Error:
    DB "Error Disk : ", 0x00
FAT_CMD_IS_DIR:
    DB "Is a directory", 0x00
FAT_CMD_BAD_ADDR:
    DB "Invalid hex address", 0x00
FAT_CMD_LOADED_MSG1:
    DB "Loaded 0x", 0x00
FAT_CMD_LOADED_MSG2:
    DB " bytes at 0x", 0x00
FAT_CMD_RUNNING_MSG:
    DB "Running...", 0x00
FAT_CMD_WROTE_MSG:
    DB "Wrote 0x", 0x00
FAT_CMD_BYTES_MSG:
    DB " bytes", 0x00
FAT_CMD_OK_MSG:
    DB "OK", 0x00
FAT_CMD_NOT_EMPTY:
    DB "Dir not empty", 0x00
FAT_CMD_EXISTS:
    DB "Already exists", 0x00
FAT_CMD_DISK_FULL:
    DB "Disk/dir full", 0x00
FAT_CMD_BAD_NAME:
    DB "Invalid name", 0x00
FAT_CMD_CP_USAGE:
    DB "Usage: cp <src> <dst>", 0x00
FAT_CMD_SAME_FILE:
    DB "Same file", 0x00


; ======================================================
; Internal helper: Parse optional drive prefix (B:/C:) from (DE),
; select drive params & mirror DCB, verify mounted.
; * Input:  DE = parameter string (leading spaces skipped)
; * Output: DE = path after optional "X:", Carry set on drive error
; ======================================================
FAT_CMD_PrepareDrive:
    ; Skip leading spaces
.skipSp:
    LD A, (DE)
    CP ' '
    JR NZ, .checkDrive
    INC DE
    JR .skipSp
.checkDrive:
    INC DE
    LD A, (DE)
    CP ':'
    JP NZ, .useCurr
    DEC DE
    LD A, (DE)
    INC DE
    INC DE
    JP .selectDcb
.useCurr:
    DEC DE
    LD A, (SHELL_DRIVE_LETTER)
.selectDcb:
    CALL FAT_CMD_SET_DRIVE_PARAMS
    RET C
    CALL FAT_SELECT_MIRROR_DCB
    RET C
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.MOUNTED)
    OR A
    RET NZ
    SCF
    RET


    IFNDEF FAT_READ_ONLY
; ======================================================
; FAT_CMD_CAT : Stream file contents directly via PutC
; * Input:  DE = file path (optional B:/C: prefix)
; * Output: Carry clear on success, Carry set on error
; ======================================================
FAT_CMD_CAT:
    PUSH BC
    PUSH DE
    PUSH HL

    CALL FAT_CMD_PrepareDrive
    JP C, .driveErr

    LD HL, SHELL_TMP_STRING
    CALL CopyStringDE2HL

    ; Load current dir cluster for active drive
    LD HL, (SHELL_CURRENT_DIR_ADDR)
    LD E, (HL)
    INC HL
    LD D, (HL)
    EX DE, HL
    LD DE, SHELL_TMP_STRING
    CALL FS_OpenFile
    JP C, .openErr

.catLoop:
    LD HL, SHELL_TMP_STRING
    LD BC, 128
    CALL FS_ReadBytes
    JP C, .readErr
    JP Z, .catDone ; EOF (BC == 0)

    ; Stream BC bytes from SHELL_TMP_STRING to PutC
    LD DE, SHELL_TMP_STRING
    LD HL, (CURSOR_IDX)
.printChunk:
    LD A, (DE)
    CALL PutC
    INC DE
    DEC BC
    LD A, B
    OR C
    JR NZ, .printChunk
    LD (CURSOR_IDX), HL
    JP .catLoop

.catDone:
    CALL FS_CloseFile
    LD HL, (CURSOR_IDX)
    LD A, 0x0D
    CALL PutC
    LD A, 0x0A
    CALL PutC
    LD (CURSOR_IDX), HL
    XOR A
    POP HL
    POP DE
    POP BC
    RET
.readErr:
    CALL FS_CloseFile
.driveErr:
    LD A, 0xA3
.openErr:
    CALL FAT_CMD_PrintFsErr
    POP HL
    POP DE
    POP BC
    RET


; ======================================================
; FAT_CMD_LOAD : Load file into memory at specified hex address
; * Input:  DE = "<path> <hex_addr>" (e.g. "TEST.BIN 8000")
; * Output: Carry clear on success (BC = bytes loaded, HL = dest addr)
;           Carry set on error
; ======================================================
FAT_CMD_LOAD:
    PUSH DE

    CALL FAT_CMD_PrepareDrive
    JP C, .driveErr

    ; Copy filename (up to space or NUL) into SHELL_TMP_STRING
    LD HL, SHELL_TMP_STRING
.copyPath:
    LD A, (DE)
    CP 0x00
    JP Z, .badAddr
    CP ' '
    JR Z, .endPath
    LD (HL), A
    INC HL
    INC DE
    JR .copyPath
.endPath:
    XOR A
    LD (HL), A
    ; Skip spaces before hex address
.skipSp2:
    INC DE
    LD A, (DE)
    CP ' '
    JR Z, .skipSp2
    CP 0x00
    JP Z, .badAddr

    ; Parse 16-bit hex address using HexWord2Bin (HL=str -> DE=word, Z=ok)
    EX DE, HL
    CALL HexWord2Bin
    JP NZ, .badAddr
    LD (SHELL_OUT_ADDR), DE ; save target RAM address

    ; Open file from current directory
    LD HL, (SHELL_CURRENT_DIR_ADDR)
    LD E, (HL)
    INC HL
    LD D, (HL)
    EX DE, HL
    LD DE, SHELL_TMP_STRING
    CALL FS_OpenFile
    JP C, .openErr

    ; Read up to 32 KB (0x8000) into target RAM address
    LD HL, (SHELL_OUT_ADDR)
    LD BC, 0x8000
    CALL FS_ReadBytes
    PUSH AF
    CALL FS_CloseFile
    POP AF
    JP C, .driveErr

    ; Print "Loaded 0xNNNN bytes at 0xAAAA"
    PUSH BC
    LD HL, (CURSOR_IDX)
    LD DE, FAT_CMD_LOADED_MSG1
    CALL PutS
    ; Format BC (bytes loaded) as 4 hex digits in SHELL_TMP_STRING
    LD DE, SHELL_TMP_STRING
    LD A, B
    CALL Bin2Hex_DE
    LD A, C
    CALL Bin2Hex_DE
    XOR A
    LD (DE), A
    LD DE, SHELL_TMP_STRING
    CALL PutS
    LD DE, FAT_CMD_LOADED_MSG2
    CALL PutS
    ; Format target address as 4 hex digits
    LD DE, SHELL_TMP_STRING
    LD A, (SHELL_OUT_ADDR + 1)
    CALL Bin2Hex_DE
    LD A, (SHELL_OUT_ADDR)
    CALL Bin2Hex_DE
    XOR A
    LD (DE), A
    LD DE, SHELL_TMP_STRING
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    POP BC

    LD HL, (SHELL_OUT_ADDR)
    XOR A ; Carry clear
    POP DE
    RET
.badAddr:
    LD DE, FAT_CMD_BAD_ADDR
    LD HL, (CURSOR_IDX)
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    SCF
    POP DE
    RET
.driveErr:
    LD A, 0xA3
.openErr:
    CALL FAT_CMD_PrintFsErr
    POP DE
    RET


; ======================================================
; FAT_CMD_RUN / FAT_CMD_RUN_SILENT
; Load binary file to PROGRAM_BASE_ADDRESS ($4000) and execute.
; Auto-appends ".BIN" if leaf filename has no '.'.
; * Input:  DE = "<path>"
; * Output: Carry clear on success, Carry set on error
; ======================================================
FAT_CMD_RUN:
    XOR A                       ; 0 = verbose errors
    JR FAT_CMD_RUN_EX
FAT_CMD_RUN_SILENT:
    LD A, 1                     ; 1 = silent if not found (for DOS fallback)
FAT_CMD_RUN_EX:
    LD (SHELL_CP_FLAG), A
    PUSH BC
    PUSH DE
    PUSH HL

    CALL FAT_CMD_PrepareDrive
    LD A, 0xA3
    JR C, .openErr

    ; Copy path (up to space or NUL) into SHELL_TMP_STRING, track '.' in leaf
    LD HL, SHELL_TMP_STRING
    LD C, 0                     ; C = 1 if '.' seen after last '/'
.r_cp:
    LD A, (DE)
    OR A
    JR Z, .r_end_cp
    CP ' '
    JR Z, .r_end_cp
    CP '/'
    JR NZ, .r_not_sl
    LD C, 0                     ; reset dot flag on directory separator
    JR .r_st
.r_not_sl:
    CP '.'
    JR NZ, .r_st
    LD C, 1
.r_st:
    LD (HL), A
    INC HL
    INC DE
    JR .r_cp
.r_end_cp:
    ; If no '.' in leaf name, auto-append ".BIN"
    LD A, C
    OR A
    JR NZ, .r_nul
    LD (HL), '.'
    INC HL
    LD (HL), 'B'
    INC HL
    LD (HL), 'I'
    INC HL
    LD (HL), 'N'
    INC HL
.r_nul:
    XOR A
    LD (HL), A

    LD HL, (SHELL_CURRENT_DIR_ADDR)
    LD E, (HL)
    INC HL
    LD D, (HL)
    EX DE, HL
    LD DE, SHELL_TMP_STRING
    CALL FS_OpenFile
    JR C, .openErr

    ; Read up to full 32 KB user RAM (0x4000..0xBFFF, stops before Monitor RAM 0xC000)
    LD HL, PROGRAM_BASE_ADDRESS
    LD BC, 0x8000
    CALL FS_ReadBytes
    PUSH AF
    CALL FS_CloseFile
    POP AF
    LD A, 0xA3
    JR C, .openErr

    LD HL, (CURSOR_IDX)
    LD DE, FAT_CMD_RUNNING_MSG
    CALL PutS_LN
    LD (CURSOR_IDX), HL

    CALL PROGRAM_BASE_ADDRESS
    XOR A
    POP HL
    POP DE
    POP BC
    RET
.openErr:
    LD B, A
    LD A, (SHELL_CP_FLAG)
    OR A
    JR NZ, .silentErr
    LD A, B
    CALL FAT_CMD_PrintFsErr
.silentErr:
    SCF
    POP HL
    POP DE
    POP BC
    RET


; ======================================================
; Internal helper: Print human-readable FS error message for error code in A
; ======================================================
FAT_CMD_PrintFsErr:
    CP 0xA1
    JR Z, .eNotFound
    CP 0xA2
    JR Z, .eIsDir
    CP 0xA5
    JR Z, .eFull
    CP 0xA6
    JR Z, .eNotEmpty
    CP 0xA8
    JR Z, .eBadName
    CP 0xA9
    JR Z, .eExists
    JR .eDisk
.eNotFound:
    LD DE, FAT_CMD_LS_NotFound
    JR .print
.eIsDir:
    LD DE, FAT_CMD_IS_DIR
    JR .print
.eFull:
    LD DE, FAT_CMD_DISK_FULL
    JR .print
.eNotEmpty:
    LD DE, FAT_CMD_NOT_EMPTY
    JR .print
.eBadName:
    LD DE, FAT_CMD_BAD_NAME
    JR .print
.eExists:
    LD DE, FAT_CMD_EXISTS
.print:
    LD HL, (CURSOR_IDX)
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    SCF
    RET
.eDisk:
    PUSH AF
    LD HL, (CURSOR_IDX)
    LD DE, FAT_CMD_LS_Error
    CALL PutS
    POP AF
    LD DE, SHELL_TMP_STRING
    CALL Bin2Hex_DE
    XOR A
    LD (DE), A
    LD DE, SHELL_TMP_STRING
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    SCF
    RET


; ======================================================
; FAT_CMD_WRITE : Create/overwrite file from RAM range
; * Input:  DE = "<path> <hex_addr> <hex_len>"
; * Output: Carry clear on success, Carry set on error
; ======================================================
FAT_CMD_WRITE:
    PUSH BC
    PUSH DE
    PUSH HL

    CALL FAT_CMD_PrepareDrive
    LD A, 0xA3
    JP C, .err

    ; Copy path up to space into SHELL_TMP_STRING
    LD HL, SHELL_TMP_STRING
.copyPath:
    LD A, (DE)
    OR A
    JP Z, .badParam
    CP ' '
    JR Z, .endPath
    LD (HL), A
    INC HL
    INC DE
    JR .copyPath
.endPath:
    XOR A
    LD (HL), A

    ; Skip spaces before hex source address
.skipSp1:
    INC DE
    LD A, (DE)
    CP ' '
    JR Z, .skipSp1
    OR A
    JP Z, .badParam

    ; Parse 4-digit hex source address -> SHELL_OUT_ADDR
    EX DE, HL
    CALL HexWord2Bin
    JP NZ, .badParam
    LD (SHELL_OUT_ADDR), DE
    ; HexWord2Bin preserves HL at start of the 4 hex digits; advance past them
    LD DE, 4
    ADD HL, DE
    EX DE, HL ; DE = pointer past hex address

    ; Skip spaces before hex length
.skipSp2:
    LD A, (DE)
    CP ' '
    JR NZ, .parseLen
    INC DE
    JR .skipSp2
.parseLen:
    OR A
    JP Z, .badParam

    ; Parse 4-digit hex length -> SHELL_WRITE_LEN
    EX DE, HL
    CALL HexWord2Bin
    JP NZ, .badParam
    LD (SHELL_WRITE_LEN), DE

    ; Create / truncate file in current directory
    LD HL, (SHELL_CURRENT_DIR_ADDR)
    LD E, (HL)
    INC HL
    LD D, (HL)
    EX DE, HL
    LD DE, SHELL_TMP_STRING
    CALL FS_CreateFile
    JP C, .err

    ; Stream SHELL_WRITE_LEN bytes from SHELL_OUT_ADDR
    LD HL, (SHELL_OUT_ADDR)
    LD BC, (SHELL_WRITE_LEN)
    CALL FS_WriteBytes
    JP C, .writeErr

    ; Flush final sector & update directory entry
    PUSH BC
    CALL FS_CloseFile
    POP BC
    JP C, .err

    ; Print "Wrote 0xNNNN bytes"
    LD HL, (CURSOR_IDX)
    LD DE, FAT_CMD_WROTE_MSG
    CALL PutS
    LD DE, SHELL_TMP_STRING
    LD A, B
    CALL Bin2Hex_DE
    LD A, C
    CALL Bin2Hex_DE
    XOR A
    LD (DE), A
    LD DE, SHELL_TMP_STRING
    CALL PutS
    LD DE, FAT_CMD_BYTES_MSG
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    XOR A ; Carry clear
    POP HL
    POP DE
    POP BC
    RET
.writeErr:
    PUSH AF
    CALL FS_CloseFile
    POP AF
    JR .err
.badParam:
    LD DE, FAT_CMD_BAD_ADDR
    LD HL, (CURSOR_IDX)
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    SCF
    POP HL
    POP DE
    POP BC
    RET
.err:
    CALL FAT_CMD_PrintFsErr
    POP HL
    POP DE
    POP BC
    RET


; ======================================================
; FAT_CMD_RM / FAT_CMD_MKDIR / FAT_CMD_RMDIR (shared wrapper)
; * Input:  DE = "<path>"
; ======================================================
FAT_CMD_RM:
    PUSH IX
    LD IX, FS_DeleteFile
    JR FAT_CMD_SinglePathOp
FAT_CMD_MKDIR:
    PUSH IX
    LD IX, FS_MakeDir
    JR FAT_CMD_SinglePathOp
FAT_CMD_RMDIR:
    PUSH IX
    LD IX, FS_RemoveDir
FAT_CMD_SinglePathOp:
    PUSH BC
    PUSH DE
    PUSH HL

    CALL FAT_CMD_PrepareDrive
    LD A, 0xA3
    JR C, .sp_err

    LD HL, SHELL_TMP_STRING
    CALL CopyStringDE2HL

    LD HL, (SHELL_CURRENT_DIR_ADDR)
    LD E, (HL)
    INC HL
    LD D, (HL)
    EX DE, HL                   ; HL = current dir cluster
    LD DE, SHELL_TMP_STRING     ; DE = path string
    CALL .call_ix               ; CALL (IX) -> FS_DeleteFile / FS_MakeDir / FS_RemoveDir
    JR C, .sp_err

    LD DE, FAT_CMD_OK_MSG
    LD HL, (CURSOR_IDX)
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    XOR A
    POP HL
    POP DE
    POP BC
    POP IX
    RET
.call_ix:
    JP (IX)
.sp_err:
    CALL FAT_CMD_PrintFsErr
    POP HL
    POP DE
    POP BC
    POP IX
    RET


; ======================================================
; FAT_CMD_CP : Streaming file copy (handles per-drive current dirs & B:<->C:)
; * Input:  DE = "<src> <dst>"
; * Examples (with C:/TEST and B:/TEST2 active):
;     cp toto.txt B:         -> C:/TEST/TOTO.TXT to B:/TEST2/TOTO.TXT
;     cp toto.txt B:new.txt  -> C:/TEST/TOTO.TXT to B:/TEST2/NEW.TXT
;     cp toto.txt sub        -> C:/TEST/TOTO.TXT to C:/TEST/SUB/TOTO.TXT
; * Uses 2 KB streaming buffer at WORKING_MEMORY_START (handles any file size).
; ======================================================
FAT_CMD_CP:
    PUSH BC
    PUSH DE
    PUSH HL
    PUSH IX

    ; 1. Skip leading spaces before <src>
.skipSp1:
    LD A, (DE)
    CP ' '
    JR NZ, .copySrcTok
    INC DE
    JR .skipSp1

    ; Copy <src> token into SHELL_TMP_STRING
.copySrcTok:
    OR A
    JP Z, .badUsage
    LD HL, SHELL_TMP_STRING
.srcTokLoop:
    LD A, (DE)
    OR A
    JP Z, .badUsage
    CP ' '
    JR Z, .endSrcTok
    LD (HL), A
    INC HL
    INC DE
    JR .srcTokLoop
.endSrcTok:
    XOR A
    LD (HL), A

    ; Skip spaces before <dst>
.skipSp2:
    INC DE
    LD A, (DE)
    CP ' '
    JR Z, .skipSp2
    OR A
    JP Z, .badUsage
    LD (SHELL_CMD_PARAM_ADDR), DE ; save pointer to <dst>

    ; 2. Prepare SRC drive & extract SRC leaf filename into SHELL_CP_LEAF
    LD DE, SHELL_TMP_STRING
    CALL FAT_CMD_PrepareDrive
    LD A, 0xA3
    JP C, .err

    ; Scan DE to find last '/' (or start of path) for leaf filename
    LD H, D
    LD L, E ; HL = leaf start candidate
    PUSH DE
.findLeaf:
    LD A, (DE)
    OR A
    JR Z, .leafFound
    CP '/'
    JR NZ, .nextLeafChar
    INC DE
    LD H, D
    LD L, E
    JR .findLeaf
.nextLeafChar:
    INC DE
    JR .findLeaf
.leafFound:
    ; Copy leaf name (HL) into SHELL_CP_LEAF
    LD DE, SHELL_CP_LEAF
    CALL CopyStringHL2DE
    POP DE ; DE = SRC path (after optional "X:")

    ; Open SRC file from SRC drive's current directory
    LD HL, (SHELL_CURRENT_DIR_ADDR)
    LD C, (HL)
    INC HL
    LD B, (HL)
    LD H, B
    LD L, C
    CALL FS_OpenFile
    JP C, .err

    ; Move open SRC handle into FS_FILE_HANDLE_2
    CALL FS_SwapHandles

    ; 3. Prepare DST drive & resolve DST target dir + filename
    LD DE, (SHELL_CMD_PARAM_ADDR)
    LD HL, SHELL_TMP_STRING
    CALL CopyStringDE2HL
    LD DE, SHELL_TMP_STRING
    CALL FAT_CMD_PrepareDrive
    LD A, 0xA3
    JP C, .errCloseSrc

    ; Load DST drive's current dir cluster -> SHELL_CP_DST_DIR
    LD HL, (SHELL_CURRENT_DIR_ADDR)
    LD C, (HL)
    INC HL
    LD B, (HL)
    LD (SHELL_CP_DST_DIR), BC

    ; Case A: empty DST path (e.g. "B:" or "C:") -> use DST current dir + SRC leaf
    LD A, (DE)
    OR A
    JR Z, .dstUseLeaf

    ; Case B: test if DST path is an existing directory
    ; Copy DST path into WORKING_MEMORY_START (free scratch) for FS_followPath
    PUSH DE
    LD HL, WORKING_MEMORY_START
    CALL CopyStringDE2HL
    LD HL, (SHELL_CP_DST_DIR)
    LD DE, WORKING_MEMORY_START
    CALL FS_followPath
    POP DE
    JR C, .dstPathReady ; doesn't exist yet -> treat as destination file path

    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    AND 0x10
    JR Z, .dstPathReady ; exists as a file -> treat as destination file path (overwrite)

    ; Existing directory: target dir = BC, target name = SHELL_CP_LEAF
    LD (SHELL_CP_DST_DIR), BC
.dstUseLeaf:
    LD DE, SHELL_CP_LEAF

.dstPathReady:
    ; 4. Self-copy guard: check if DST resolves to same drive & dir entry as SRC
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER)
    LD HL, FS_FILE_HANDLE_2 + FS_FILE.DRIVE
    CP (HL)
    JR NZ, .createDst

    PUSH DE
    LD HL, WORKING_MEMORY_START
    CALL CopyStringDE2HL
    LD HL, (SHELL_CP_DST_DIR)
    LD DE, WORKING_MEMORY_START
    CALL FS_followPath
    POP DE
    JR C, .createDst ; DST doesn't exist -> cannot be same file

    ; Compare DIR_ENTRY_IDX & 4-byte DIR_SECTOR with SRC (FS_FILE_HANDLE_2)
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_ENTRY_IDX)
    LD HL, FS_FILE_HANDLE_2 + FS_FILE.DIR_ENTRY_IDX
    CP (HL)
    JR NZ, .createDst
    LD HL, FS_CONTEXT + FS_STRUCT.CURR_SECTOR
    LD BC, FS_FILE_HANDLE_2 + FS_FILE.DIR_SECTOR
    LD A, (BC)
    CP (HL)
    JR NZ, .createDst
    INC HL
    INC BC
    LD A, (BC)
    CP (HL)
    JR NZ, .createDst
    INC HL
    INC BC
    LD A, (BC)
    CP (HL)
    JR NZ, .createDst
    INC HL
    INC BC
    LD A, (BC)
    CP (HL)
    JP Z, .sameFileErr

.createDst:
    ; Copy target path into WORKING_MEMORY_START so FS_CreateFile can mutate it
    LD HL, WORKING_MEMORY_START
    CALL CopyStringDE2HL
    LD HL, (SHELL_CP_DST_DIR)
    LD DE, WORKING_MEMORY_START
    CALL FS_CreateFile
    JP C, .errCloseSrc

    ; 5. Streaming copy loop (2 KB chunks at WORKING_MEMORY_START)
    ; Currently: FS_FILE_HANDLE = DST, FS_FILE_HANDLE_2 = SRC
    LD A, 0x01
    LD (SHELL_CP_FLAG), A ; chunk 1 needs SRC sector 0 reloaded into FAT_BUFFER

.copyLoop:
    CALL FS_SwapHandles ; FS_FILE_HANDLE = SRC
    LD A, (FS_FILE_HANDLE + FS_FILE.DRIVE)
    CALL FAT_SELECT_MIRROR_DCB
    JP C, .errCloseBoth

    ; On first chunk, reload SRC sector 0 if file is non-empty
    LD A, (SHELL_CP_FLAG)
    OR A
    JR Z, .doRead
    XOR A
    LD (SHELL_CP_FLAG), A
    LD HL, FS_FILE_HANDLE + FS_FILE.BYTES_REMAINING
    LD A, (HL)
    INC HL
    OR (HL)
    INC HL
    OR (HL)
    INC HL
    OR (HL)
    JR Z, .copyEof ; 0-byte file: done immediately
    LD DE, (FS_FILE_HANDLE + FS_FILE.CURR_SECTOR)
    LD BC, (FS_FILE_HANDLE + FS_FILE.CURR_SECTOR + 2)
    CALL FAT_ReadSector
    JP C, .errCloseBoth

.doRead:
    LD HL, WORKING_MEMORY_START
    LD BC, 0x0800 ; 2048 bytes (4 sectors, exact 512B multiple)
    CALL FS_ReadBytes
    JP C, .errCloseBoth
    JR Z, .copyEof ; BC == 0 -> EOF

    PUSH BC ; save actual bytes read
    CALL FS_SwapHandles ; FS_FILE_HANDLE = DST
    LD A, (FS_FILE_HANDLE + FS_FILE.DRIVE)
    CALL FAT_SELECT_MIRROR_DCB
    POP BC
    JP C, .errCloseBoth

    LD HL, WORKING_MEMORY_START
    CALL FS_WriteBytes
    JP C, .errCloseBoth
    JR .copyLoop

.copyEof:
    ; Currently FS_FILE_HANDLE = SRC, FS_FILE_HANDLE_2 = DST
    CALL FS_CloseFile ; close SRC
    CALL FS_SwapHandles ; FS_FILE_HANDLE = DST
    LD A, (FS_FILE_HANDLE + FS_FILE.DRIVE)
    CALL FAT_SELECT_MIRROR_DCB
    CALL FS_CloseFile ; flush DST tail sector & update dir entry
    JP C, .err

    ; Restore active shell drive params
    LD A, (SHELL_DRIVE_LETTER)
    CALL FAT_CMD_SET_DRIVE_PARAMS

    LD DE, FAT_CMD_OK_MSG
    LD HL, (CURSOR_IDX)
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    XOR A ; Carry clear
    POP IX
    POP HL
    POP DE
    POP BC
    RET

.sameFileErr:
    CALL FS_SwapHandles
    CALL FS_CloseFile
    LD A, (SHELL_DRIVE_LETTER)
    CALL FAT_CMD_SET_DRIVE_PARAMS
    LD DE, FAT_CMD_SAME_FILE
    JR .printMsgErr
.badUsage:
    LD DE, FAT_CMD_CP_USAGE
.printMsgErr:
    LD HL, (CURSOR_IDX)
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    SCF
    POP IX
    POP HL
    POP DE
    POP BC
    RET
.errCloseBoth:
    PUSH AF
    CALL FS_CloseFile
    CALL FS_SwapHandles
    LD A, (FS_FILE_HANDLE + FS_FILE.DRIVE)
    CALL FAT_SELECT_MIRROR_DCB
    CALL FS_CloseFile
    POP AF
    JR .err
.errCloseSrc:
    PUSH AF
    CALL FS_SwapHandles
    CALL FS_CloseFile
    POP AF
.err:
    PUSH AF
    LD A, (SHELL_DRIVE_LETTER)
    CALL FAT_CMD_SET_DRIVE_PARAMS
    POP AF
    CALL FAT_CMD_PrintFsErr
    POP IX
    POP HL
    POP DE
    POP BC
    RET
    ENDIF ; FAT_READ_ONLY



    ENDIF