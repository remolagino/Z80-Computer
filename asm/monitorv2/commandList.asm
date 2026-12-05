    IFNDEF __COMMAND_LIST__
    DEFINE __COMMAND_LIST__ 1

    include "../lib/string.asm"
    include "memoryMapv2.inc"
    include "SerFS_cmd.asm"
    include "FAT_cmd.asm"

; List of commands for Monitor v2
; Format : - command as null-terminated string
;          - address of the command routine as a WORD
; DE contains the parameter string (leading spaces already removed)

COMMAND_LIST:
    DB "a:", 0x00
    DW Cmd_DriveA
    DB "A:", 0x00
    DW Cmd_DriveA
    DB "b:", 0x00
    DW Cmd_DriveB
    DB "B:", 0x00
    DW Cmd_DriveB
    DB "c:", 0x00
    DW Cmd_DriveC
    DB "C:", 0x00
    DW Cmd_DriveC
    DB "echo", 0x00
    DW Cmd_Echo
    DB "dump", 0x00
    DW Cmd_Dump
    DB "load", 0x00
    DW Cmd_load
    DB "write", 0x00
    DW Cmd_write
    DB "clk", 0x00
    DW Cmd_Clk
    DB "clrscr", 0x00
    DW Cmd_clrscr
    DB "ls", 0x00
    DW Cmd_ls
    DB "cd", 0x00
    DW Cmd_cd
    DB "cwd", 0x00
    DW Cmd_cwd
    DB "cat", 0x00
    DW Cmd_cat
    DB "cp", 0x00
    DW Cmd_cp
    DB "rm", 0x00
    DW Cmd_rm
    DB "mkdir", 0x00
    DW Cmd_mkdir
    DB "rmdir", 0x00
    DW Cmd_rmdir
    DB "mount", 0x00
    DW Cmd_mount
    DB "peek", 0x00
    DW Cmd_peek
    DB "poke", 0x00
    DW Cmd_poke
    DB "run", 0x00
    DW Cmd_run
    DB "setclk", 0x00
    DW Cmd_setClk
    DB "help", 0x00
    DW Cmd_Help
    DB "?", 0x00
    DW Cmd_Help
    DB 0xFF                     ; End of commands list

; ======================================================
; Unified Drive & Auto-Mount Helpers
; ======================================================

; CMD_EnsureSDMounted: Ensures SD drive A ('B' or 'C') is mounted.
; * Input:  A = 'B' or 'C'
; * Output: Carry clear on success, Carry set on mount failure (message printed)
CMD_EnsureSDMounted:
    PUSH BC
    PUSH DE
    PUSH HL
    LD B, A
    CALL FAT_SELECT_MIRROR_DCB
    JR C, .m_fail
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.MOUNTED)
    OR A
    JR NZ, .m_ok

    LD A, B
    CALL FAT_MOUNT
    JR C, .m_fail
    LD A, B
    CALL FAT_SELECT_MIRROR_DCB
    JR C, .m_fail
.m_ok:
    LD A, B                     ; preserve drive letter in A, clear Carry
    OR A
    POP HL
    POP DE
    POP BC
    RET
.m_fail:
    PUSH AF
    LD HL, (CURSOR_IDX)
    LD DE, CMD_MOUNT_FAIL_MSG
    CALL PutS
    LD A, B
    CALL PutC
    LD A, ':'
    CALL PutC
    LD A, ' '
    CALL PutC
    POP AF
    LD DE, SHELL_TMP_STRING
    CALL Bin2Hex_DE
    XOR A
    LD (DE), A
    LD DE, SHELL_TMP_STRING
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    SCF
    POP HL
    POP DE
    POP BC
    RET

; CMD_ResolveDrive: Determines target drive ('A', 'B', or 'C') from param (DE).
; * Input:  DE = parameter string
; * Output: A  = uppercased drive letter ('A', 'B', or 'C')
;           HL = original DE (with any "X:" prefix intact)
;           DE = DE with any "X:" prefix stripped
;           Carry set if invalid drive prefix
CMD_ResolveDrive:
    LD H, D
    LD L, E
    LD A, (DE)
    OR A
    JR Z, .use_active
    INC DE
    LD A, (DE)
    CP ':'
    DEC DE
    JR NZ, .use_active

    ; Has "<X>:" prefix
    LD A, (DE)
    INC DE
    INC DE
    CP 'a'
    JR C, .chk_valid
    CP '{'
    JR NC, .chk_valid
    AND 0xDF                    ; uppercase
.chk_valid:
    CP 'A'
    JR Z, .drv_ok
    CP 'B'
    JR Z, .drv_ok
    CP 'C'
    JR Z, .drv_ok
    SCF
    RET
.use_active:
    LD A, (DRIVE_LETTER)
.drv_ok:
    OR A                        ; clear Carry
    RET

; CMD_PrintUnsupA: Prints "Unsupported on A:"
CMD_PrintUnsupA:
    LD HL, (CURSOR_IDX)
    LD DE, CMD_UNSUP_A_MSG
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    XOR A
    RET

; ======================================================
; Drive Switch Commands
; ======================================================
Cmd_DriveA:
    CALL SerFS_Init
    XOR A
    RET

Cmd_DriveB:
    LD A, 'B'
    JR Cmd_SwitchSD
Cmd_DriveC:
    LD A, 'C'
Cmd_SwitchSD:
    CALL CMD_EnsureSDMounted
    JR C, .sw_done              ; Mount failed: stay on current drive
    LD (DRIVE_LETTER), A
    LD (SHELL_DRIVE_LETTER), A
    CALL FAT_CMD_SET_DRIVE_PARAMS
    LD A, FS_SDCARD
    LD (FILE_SYSTEM), A
.sw_done:
    XOR A
    RET

Cmd_mount:
    LD A, (DE)
    OR A
    JR NZ, .has_arg
    LD A, (DRIVE_LETTER)
.has_arg:
    CP 'a'
    JR C, .up_ok
    CP '{'
    JR NC, .up_ok
    AND 0xDF
.up_ok:
    CP 'B'
    JR Z, .do_mnt
    CP 'C'
    JR Z, .do_mnt
    LD HL, (CURSOR_IDX)
    LD DE, CMD_MOUNT_USAGE
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    XOR A
    RET
.do_mnt:
    LD B, A
    CALL FAT_MOUNT
    JR C, .mnt_err
    LD A, B
    CALL FAT_SELECT_MIRROR_DCB
    ; Reset mounted drive's current directory to root ("/", cluster 0x0000)
    LD A, B
    CALL FAT_CMD_SET_DRIVE_PARAMS
    LD HL, (SHELL_CURRENT_DIR_ADDR)
    XOR A
    LD (HL), A
    INC HL
    LD (HL), A
    LD HL, (SHELL_CANONICAL_PATH_ADDR)
    LD (HL), '/'
    INC HL
    LD (HL), A
    LD A, (SHELL_DRIVE_LETTER)
    CALL FAT_CMD_SET_DRIVE_PARAMS
    LD HL, (CURSOR_IDX)
    LD DE, FAT_CMD_OK_MSG
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    XOR A
    RET
.mnt_err:
    PUSH AF
    LD HL, (CURSOR_IDX)
    LD DE, CMD_MOUNT_FAIL_MSG
    CALL PutS
    LD A, B
    CALL PutC
    LD A, ':'
    CALL PutC
    LD A, ' '
    CALL PutC
    POP AF
    LD DE, SHELL_TMP_STRING
    CALL Bin2Hex_DE
    XOR A
    LD (DE), A
    LD DE, SHELL_TMP_STRING
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    XOR A
    RET

; ======================================================
; Unified File System Commands (symmetric A:, B:, C:)
; ======================================================
Cmd_ls:
    CALL CMD_ResolveDrive
    JR C, .bad_drv
    CP 'A'
    JR NZ, .ls_sd
    CALL SerFS_Cmd_ls
    XOR A
    RET
.ls_sd:
    CALL CMD_EnsureSDMounted
    JR C, .done
    EX DE, HL                   ; DE = original param (with any B:/C:)
    LD HL, WORKING_MEMORY_START
    CALL FAT_CMD_LS
    LD HL, (CURSOR_IDX)
    LD DE, WORKING_MEMORY_START
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    LD A, (SHELL_DRIVE_LETTER)
    CALL FAT_CMD_SET_DRIVE_PARAMS
.done:
    XOR A
    RET
.bad_drv:
    LD HL, (CURSOR_IDX)
    LD DE, CMD_BAD_DRV_MSG
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    XOR A
    RET

Cmd_cd:
    CALL CMD_ResolveDrive
    JR C, Cmd_ls.bad_drv
    CP 'A'
    JR NZ, .cd_sd
    CALL SerFS_Cmd_cd
    XOR A
    RET
.cd_sd:
    CALL CMD_EnsureSDMounted
    JR C, .done
    EX DE, HL
    LD HL, WORKING_MEMORY_START
    CALL FAT_CMD_CD
    LD HL, (CURSOR_IDX)
    LD DE, WORKING_MEMORY_START
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    LD A, (SHELL_DRIVE_LETTER)
    CALL FAT_CMD_SET_DRIVE_PARAMS
.done:
    XOR A
    RET

Cmd_cwd:
    CALL CMD_ResolveDrive
    JR C, Cmd_ls.bad_drv
    CP 'A'
    JR NZ, .cwd_sd
    CALL SerFS_Cmd_cwd
    XOR A
    RET
.cwd_sd:
    LD B, A
    CALL FAT_CMD_SET_DRIVE_PARAMS
    LD HL, (CURSOR_IDX)
    LD A, B
    CALL PutC
    LD A, ':'
    CALL PutC
    LD DE, (SHELL_CANONICAL_PATH_ADDR)
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    LD A, (SHELL_DRIVE_LETTER)
    CALL FAT_CMD_SET_DRIVE_PARAMS
    XOR A
    RET

Cmd_cat:
    CALL CMD_ResolveDrive
    JR C, Cmd_ls.bad_drv
    CP 'A'
    JR NZ, .cat_sd
    CALL SerFS_Cmd_cat
    XOR A
    RET
.cat_sd:
    CALL CMD_EnsureSDMounted
    JR C, .done
    EX DE, HL
    CALL FAT_CMD_CAT
    LD A, (SHELL_DRIVE_LETTER)
    CALL FAT_CMD_SET_DRIVE_PARAMS
.done:
    XOR A
    RET

Cmd_run:
    CALL CMD_ResolveDrive
    JP C, Cmd_ls.bad_drv
    CP 'A'
    JR NZ, .run_sd
    CALL SerFS_Cmd_run
    CALL Cmd_SyncDriveAfterRun
    XOR A
    RET
.run_sd:
    CALL CMD_EnsureSDMounted
    JR C, .done
    EX DE, HL
    CALL FAT_CMD_RUN
.done:
    CALL Cmd_SyncDriveAfterRun
    XOR A
    RET

; Restore safe Monitor v2 IRQ/MMU state & sync SHELL_DRIVE_LETTER with (DRIVE_LETTER)
; so exiting any RAM program never leaves IM 2, EI, wrong Page 2 bank, or desynced drive.
Cmd_SyncDriveAfterRun:
    DI
    IM 1
    LD A, 0x02 OR MMU_RAM_SELECT
    OUT (MMU_PAGE2_SET), A
    LD A, (DRIVE_LETTER)
    CP 'B'
    JR Z, .sync_sd
    CP 'C'
    RET NZ
.sync_sd:
    LD (SHELL_DRIVE_LETTER), A
    CALL FAT_CMD_SET_DRIVE_PARAMS
    RET

; DOS-style fallback: try executing typed command (DE) as <name>.BIN.
; Returns Carry clear if handled (ran or printed error), Carry set if not found.
Cmd_TryExecBin:
    CALL CMD_ResolveDrive
    RET C                       ; invalid drive -> Unknown Command
    CP 'A'
    JR NZ, .try_sd
    CALL SerFS_Cmd_run
    CALL Cmd_SyncDriveAfterRun
    XOR A                       ; handled (ran or printed PC/timeout error)
    RET
.try_sd:
    CALL CMD_EnsureSDMounted
    JR C, .try_handled          ; mount error already printed
    EX DE, HL
    CALL FAT_CMD_RUN_SILENT
    PUSH AF
    CALL Cmd_SyncDriveAfterRun
    POP AF
    RET                         ; C=0 if ran, C=1 if not found -> Unknown Command
.try_handled:
    XOR A
    RET

; Shared wrapper for SD-only commands (load, write, rm, mkdir, rmdir).
; Input: HL = FAT_CMD_xxx handler address, DE = parameter string.
CMD_ExecSDOnly:
    PUSH HL
    CALL CMD_ResolveDrive
    JR C, .sd_bad_drv
    CP 'A'
    JR Z, .sd_unsup
    CALL CMD_EnsureSDMounted
    JR C, .sd_done
    EX DE, HL                   ; DE = original param with B:/C:
    POP HL                      ; HL = FAT_CMD_xxx handler
    CALL_HL
    LD A, (SHELL_DRIVE_LETTER)
    CALL FAT_CMD_SET_DRIVE_PARAMS
    XOR A
    RET
.sd_done:
    POP HL
    XOR A
    RET
.sd_bad_drv:
    POP HL
    JP Cmd_ls.bad_drv
.sd_unsup:
    POP HL
    JP CMD_PrintUnsupA

Cmd_load:
    LD HL, FAT_CMD_LOAD
    JR CMD_ExecSDOnly
Cmd_write:
    LD HL, FAT_CMD_WRITE
    JR CMD_ExecSDOnly
Cmd_rm:
    LD HL, FAT_CMD_RM
    JR CMD_ExecSDOnly
Cmd_mkdir:
    LD HL, FAT_CMD_MKDIR
    JR CMD_ExecSDOnly
Cmd_rmdir:
    LD HL, FAT_CMD_RMDIR
    JR CMD_ExecSDOnly

; ======================================================
; Cmd_cp: Unified Cross-FS Streaming Copy
; Supports: B/C <-> B/C, A -> A, A -> B/C, B/C -> A
; ======================================================
Cmd_cp:
    PUSH BC
    PUSH DE
    PUSH HL
    PUSH IX

    ; Save original full param pointer in SHELL_OUT_ADDR
    LD (SHELL_OUT_ADDR), DE

    ; Copy <src> token into SHELL_TMP_STRING, find <dst> pointer
    LD HL, SHELL_TMP_STRING
.cp_src_tok:
    LD A, (DE)
    OR A
    JP Z, .cp_usage
    CP ' '
    JR Z, .cp_src_end
    LD (HL), A
    INC HL
    INC DE
    JR .cp_src_tok
.cp_src_end:
    XOR A
    LD (HL), A
.cp_skip_sp:
    INC DE
    LD A, (DE)
    CP ' '
    JR Z, .cp_skip_sp
    OR A
    JP Z, .cp_usage
    LD (SHELL_CMD_PARAM_ADDR), DE ; <dst> pointer

    ; Resolve SRC drive -> B
    LD DE, SHELL_TMP_STRING
    CALL CMD_ResolveDrive
    JP C, .cp_bad_drv
    LD B, A                     ; B = SRC drive ('A', 'B', or 'C')

    ; Extract SRC leaf filename into SHELL_CP_LEAF (DE = stripped SRC path)
    LD H, D
    LD L, E
.cp_leaf_scan:
    LD A, (DE)
    OR A
    JR Z, .cp_leaf_copy
    CP '/'
    JR NZ, .cp_leaf_next
    INC DE
    LD H, D
    LD L, E
    JR .cp_leaf_scan
.cp_leaf_next:
    INC DE
    JR .cp_leaf_scan
.cp_leaf_copy:
    LD DE, SHELL_CP_LEAF
    CALL CopyStringHL2DE

    ; Resolve DST drive -> C
    LD DE, (SHELL_CMD_PARAM_ADDR)
    CALL CMD_ResolveDrive
    JP C, .cp_bad_drv
    LD C, A                     ; C = DST drive ('A', 'B', or 'C')

    ; Dispatch based on (B = SRC drive, C = DST drive)
    LD A, B
    CP 'A'
    JR Z, .src_is_A
    LD A, C
    CP 'A'
    JP Z, .sd_to_A

    ; --- Case 1: SD -> SD (B/C <-> B/C) ---
    LD A, B
    CALL CMD_EnsureSDMounted
    JP C, .cp_exit
    LD A, C
    CALL CMD_EnsureSDMounted
    JP C, .cp_exit
    LD DE, (SHELL_OUT_ADDR)
    CALL FAT_CMD_CP
    JP .cp_exit

.src_is_A:
    LD A, C
    CP 'A'
    JR NZ, .A_to_sd

    ; --- Case 2: A: -> A: ---
    ; Build "<stripped_src> <stripped_dst>" in WORKING_MEMORY_START
    LD DE, SHELL_TMP_STRING
    CALL CMD_ResolveDrive       ; DE = stripped src
    LD HL, WORKING_MEMORY_START
    CALL CopyStringDE2HL
    ; Find NUL at end of WORKING_MEMORY_START
    LD HL, WORKING_MEMORY_START
.a2a_end:
    LD A, (HL)
    OR A
    JR Z, .a2a_sp
    INC HL
    JR .a2a_end
.a2a_sp:
    LD (HL), ' '
    INC HL
    LD DE, (SHELL_CMD_PARAM_ADDR)
    CALL CMD_ResolveDrive       ; DE = stripped dst
    CALL CopyStringDE2HL
    LD DE, WORKING_MEMORY_START
    CALL SerFS_Cmd_CpA2A
    JP .cp_exit

    ; --- Case 3: A: -> SD (B:/C:) ---
.A_to_sd:
    LD A, C                     ; DST SD drive
    CALL CMD_EnsureSDMounted
    JP C, .cp_exit
    LD A, C
    CALL FAT_CMD_SET_DRIVE_PARAMS
    CALL FAT_SELECT_MIRROR_DCB

    ; Load DST drive's current dir cluster -> SHELL_CP_DST_DIR
    LD HL, (SHELL_CURRENT_DIR_ADDR)
    LD E, (HL)
    INC HL
    LD D, (HL)
    LD (SHELL_CP_DST_DIR), DE

    ; Resolve DST path (DE = stripped dst path from SHELL_CMD_PARAM_ADDR)
    LD DE, (SHELL_CMD_PARAM_ADDR)
    CALL CMD_ResolveDrive       ; DE = stripped dst path
    LD A, (DE)
    OR A
    JR Z, .a2sd_use_leaf        ; bare "B:" / "C:" -> use current dir + SRC leaf

    ; Test if DST path is an existing directory
    PUSH DE
    LD HL, WORKING_MEMORY_START
    CALL CopyStringDE2HL
    LD HL, (SHELL_CP_DST_DIR)
    LD DE, WORKING_MEMORY_START
    CALL FS_followPath
    POP DE
    JR C, .a2sd_create
    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    AND 0x10
    JR Z, .a2sd_create
    LD (SHELL_CP_DST_DIR), BC   ; existing dir -> target inside it
.a2sd_use_leaf:
    LD DE, SHELL_CP_LEAF

.a2sd_create:
    LD HL, WORKING_MEMORY_START
    CALL CopyStringDE2HL

    ; Stream from A: into SD (creates SD file only after PC confirms file exists!)
    LD DE, SHELL_TMP_STRING
    CALL CMD_ResolveDrive       ; DE = stripped SRC path on A:
    CALL SerFS_CpFromA_ToSD
    JP C, .cp_exit              ; error already printed (or SD err)
    JP .cp_ok

    ; --- Case 4: SD (B:/C:) -> A: ---
.sd_to_A:
    LD A, B                     ; SRC SD drive
    CALL CMD_EnsureSDMounted
    JP C, .cp_exit
    LD A, B
    CALL FAT_CMD_SET_DRIVE_PARAMS
    CALL FAT_SELECT_MIRROR_DCB

    ; Open SRC file on SD
    LD DE, SHELL_TMP_STRING
    CALL CMD_ResolveDrive       ; DE = stripped SRC path
    LD HL, WORKING_MEMORY_START
    CALL CopyStringDE2HL
    LD HL, (SHELL_CURRENT_DIR_ADDR)
    LD E, (HL)
    INC HL
    LD D, (HL)
    EX DE, HL
    LD DE, WORKING_MEMORY_START
    CALL FS_OpenFile
    JP C, .cp_fs_err

    ; Determine DST filename on A: (if bare "A:", use SHELL_CP_LEAF)
    LD DE, (SHELL_CMD_PARAM_ADDR)
    CALL CMD_ResolveDrive       ; DE = stripped DST path on A:
    LD A, (DE)
    OR A
    JR NZ, .sd2a_go
    LD DE, SHELL_CP_LEAF
.sd2a_go:
    CALL SerFS_CpFromSD_ToA
    JR C, .cp_exit
.cp_ok:
    LD HL, (CURSOR_IDX)
    LD DE, FAT_CMD_OK_MSG
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    JR .cp_exit

.cp_fs_err:
    CALL FAT_CMD_PrintFsErr
    JR .cp_exit
.cp_bad_drv:
    LD DE, CMD_BAD_DRV_MSG
    JR .cp_pr_err
.cp_usage:
    LD DE, FAT_CMD_CP_USAGE
.cp_pr_err:
    LD HL, (CURSOR_IDX)
    CALL PutS_LN
    LD (CURSOR_IDX), HL
.cp_exit:
    LD A, (SHELL_DRIVE_LETTER)
    CALL FAT_CMD_SET_DRIVE_PARAMS
    XOR A
    POP IX
    POP HL
    POP DE
    POP BC
    RET

; ======================================================
; Monitor Utility Commands (echo, clk, setclk, peek, poke, dump, clrscr, help)
; ======================================================
Cmd_Echo:
    LD HL, (CURSOR_IDX)
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    XOR A
    RET

Cmd_Clk:
    PUSH DE
    PUSH HL
    CALL RtClock_Init
    JP NZ, .rtClockFail

    LD HL, WORKING_MEMORY_START
    CALL RtClock_GetDS3231Data
    JP NZ, .rtClockFail

    LD DE, WORKING_MEMORY_START + 20
    CALL RtClock_GetDateTime
    LD HL, (CURSOR_IDX)
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    JR .rtClockExit
.rtClockFail:
    LD HL, (CURSOR_IDX)
    LD DE, RTCLOCK_FAIL
    CALL PutS
    CALL PutC
    LD DE, CR_LF
    CALL PutS
    LD (CURSOR_IDX), HL
.rtClockExit:
    POP HL
    POP DE
    XOR A
    RET

Cmd_peek:
    PUSH BC
    PUSH DE
    PUSH HL
    EX DE, HL
    CALL HexWord2Bin
    JP NZ, .peekError
    LD B, D
    LD C, E
    LD DE, WORKING_MEMORY_START
    LD A, '('
    LD (DE), A
    INC DE
    LD A, '0'
    LD (DE), A
    INC DE
    LD A, 'x'
    LD (DE), A
    INC DE
    LD A, (HL)
    LD (DE), A
    INC DE
    INC HL
    LD A, (HL)
    LD (DE), A
    INC DE
    INC HL
    LD A, (HL)
    LD (DE), A
    INC DE
    INC HL
    LD A, (HL)
    LD (DE), A
    INC DE
    INC HL
    LD A, ')'
    LD (DE), A
    INC DE
    LD A, '='
    LD (DE), A
    INC DE
    LD A, '0'
    LD (DE), A
    INC DE
    LD A, 'x'
    LD (DE), A
    INC DE
    EX DE, HL
    LD A, (BC)
    CALL Bin2Hex_HL
    LD DE, WORKING_MEMORY_START
    JR .exit
.peekError:
    LD DE, PEEK_CMD_MEM_ERROR
.exit:
    LD HL, (CURSOR_IDX)
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    XOR A
    POP HL
    POP DE
    POP BC
    RET

Cmd_poke:
    PUSH BC
    PUSH DE
    PUSH HL
    EX DE, HL
    CALL HexWord2Bin
    JP NZ, .pokeError
    INC HL
    INC HL
    INC HL
    INC HL
    CALL HexByte2Bin
    JP NZ, .pokeError
    LD (DE), A
    POP HL
    POP DE
    POP BC
    CALL Cmd_peek
    RET
.pokeError:
    LD DE, POKE_CMD_MEM_ERROR
    LD HL, (CURSOR_IDX)
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    XOR A
    POP HL
    POP DE
    POP BC
    RET

Cmd_Dump:
    EX DE, HL
    CALL HexWord2Bin
    JR NZ, .dumpMemError
    LD HL, WORKING_MEMORY_START
    EX DE, HL
    CALL MemoryDump
    JR .exit
.dumpMemError:
    LD DE, DUMP_CMD_MEM_ERROR
.exit:
    LD HL, (CURSOR_IDX)
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    XOR A
    RET

Cmd_clrscr:
    CALL VDP_Clear_Screen
    LD HL, 0x0000
    LD (CURSOR_IDX), HL
    XOR A
    RET

Cmd_setClk:
    LD HL, LINE_EDIT_BUFFER_ADDRESS
.send_loop:
    CALL SendCharB_HL
    INC HL
    LD A, (HL)
    OR A
    JR NZ, .send_loop
    LD A, 0x0A
    CALL SerFS_SendByteB

    CALL ReceiveChar_B_TO_
    JP C, .clk_to
    CP ACK
    LD A, '1'
    JR NZ, .errorMsg
    LD HL, WORKING_MEMORY_START
    LD B, 7
.setclk_loop:
    CALL ReceiveChar_B_TO_
    JP C, .clk_to
    LD (HL), A
    INC HL
    DJNZ .setclk_loop
    CALL ReceiveChar_B_TO_
    JP C, .clk_to
    CP EOT
    LD A, '2'
    JR NZ, .errorMsg

    LD B, 7
    LD HL, WORKING_MEMORY_START
    LD DE, WORKING_MEMORY_START + 10
.setclk_loop2:
    LD A, (HL)
    CALL Bin2Hex_DE
    LD A, ' '
    LD (DE), A
    INC DE
    INC HL
    DJNZ .setclk_loop2
    XOR A
    LD (DE), A
    LD DE, WORKING_MEMORY_START + 10
    LD HL, (CURSOR_IDX)
    CALL PutS_LN
    LD (CURSOR_IDX), HL

    LD HL, WORKING_MEMORY_START
    CALL RtClock_SetTime
    JR NZ, .errorMsg
    CALL Cmd_Clk
    XOR A
    RET
.errorMsg:
    LD DE, CMD_SETCLK_ERROR_MSG
    LD HL, (CURSOR_IDX)
    CALL PutS
    CALL PutC
    LD DE, CR_LF
    CALL PutS
    LD (CURSOR_IDX), HL
    XOR A
    RET
.clk_to:
    CALL SerFS_PrintTimeout
    XOR A
    RET

Cmd_Help:
    LD DE, CMD_HELP_MSG
    LD HL, (CURSOR_IDX)
    CALL PutS_LN
    LD (CURSOR_IDX), HL
    XOR A
    RET

CMD_SETCLK_ERROR_MSG:
    DB "Set Clock - Error : ", 0x00
CMD_HELP_MSG:
    DB "a: b: c: ls cd cwd cat cp rm mkdir rmdir load write run mount dump peek poke clk setclk clrscr echo", 0x00
DUMP_CMD_MEM_ERROR:
    DB "Memory Dump Error : Invalid Address", 0x00
PEEK_CMD_MEM_ERROR:
    DB "Peek Error : Invalid Address", 0x00
POKE_CMD_MEM_ERROR:
    DB "Poke Error - format : poke AAAA NN", 0x00
CMD_MOUNT_FAIL_MSG:
    DB "Mount failed ", 0x00
CMD_MOUNT_USAGE:
    DB "Usage: mount B|C", 0x00
CMD_BAD_DRV_MSG:
    DB "Invalid drive (use A:, B:, or C:)", 0x00
CMD_UNSUP_A_MSG:
    DB "Unsupported on A:", 0x00

    ENDIF
