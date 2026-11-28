; ==============================================================================
; vgm_player.asm - SD Card VGM Music Player with LFN 3-Column Browser UI
; Target: Z80 @ 10 MHz, 512 KB SRAM (MMU Page 2 Banks 4..31 = 448 KB VGM RAM),
;         Yamaha V9938 (Text 2 Mode 80x24 with hardware blink selection),
;         Yamaha YM3812 (OPL2) @ Port 0x50/0x51, Philips SAA1099 @ Port 0x30/0x31
; Assembler: sjasmplus
; ==============================================================================

    ORG     0x4000                      ; Executable entry point (RAM Page 1)

    JP      PLAYER_MAIN

    INCLUDE "../monitorv2/memoryMapv2.inc"
    INCLUDE "../jumpTable.inc"
    INCLUDE "vgm_chips.inc"
    INCLUDE "vgm_core.inc"

; ------------------------------------------------------------------------------
; Hardware & OS Constants (all library code lives in Monitor v2 ROM @ 0x3E00+)
; ------------------------------------------------------------------------------
VRAM_DATA                   EQU 0x40
VRAM_ADDR                   EQU 0x41
VDP_STAT_REG                EQU 0x41
VRAM_WRITE_MODE             EQU 0x40
COLOR_TABLE_BASE_ADDR       EQU 0x0A00
STREAM_OUT_SERIAL           EQU 0x01
STREAM_OUT_VDP              EQU 0x02
STREAM_IN_SERIAL            EQU 0x10
STREAM_IN_KEYBOARD          EQU 0x20
UP_KEY_CODE                 EQU 0x11
LEFT_KEY_CODE               EQU 0x12
DOWN_KEY_CODE               EQU 0x13
RIGHT_KEY_CODE              EQU 0x14
ENTER_KEY_CODE              EQU 0x0D
ESC_KEY_CODE                EQU 0x1B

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
CH_CIRC                     EQU 0x8E    ; Hollow circle (Paused)
CH_BUL                      EQU 0x8F    ; Filled circle (Playing)
CH_DOT                      EQU 0x91    ; Small centered dot
CH_NOTE                     EQU 0x99    ; Eighth note
CH_MUS                      EQU 0x9A    ; Beamed eighth notes

; Map routine names directly to Monitor v2 ROM Jump Table vectors
PutC                        EQU JT_PutC
PutS                        EQU JT_PutS
PutS_LN                     EQU JT_PutS_LN
GetC                        EQU JT_GetC
VDP_Clear_Screen            EQU JT_VDP_Clear_Screen
VDP_Set_VRAM_Address        EQU JT_VDP_Set_VRAM_Address
VDP_putC_VRAM               EQU JT_VDP_putC_VRAM
Bin2Hex_DE                  EQU JT_Bin2Hex_DE
FAT_MOUNT                   EQU JT_FAT_MOUNT
FAT_SELECT_MIRROR_DCB       EQU JT_FAT_SELECT_MIRROR_DCB
FAT_GetLBAfromCluster       EQU JT_FAT_GetLBAfromCluster
FAT_ReadSector              EQU JT_FAT_ReadSector
FS_OpenDir                  EQU JT_FS_OpenDir
FS_GetNextEntry             EQU JT_FS_GetNextEntry
FS_ReadBytes                EQU JT_FS_ReadBytes
FS_CloseFile                EQU JT_FS_CloseFile
FATtools_CanonicalizePath   EQU JT_FATtools_CanonicalizePath

; ------------------------------------------------------------------------------
; Browser Constants (Page 2 RAM Bank 2 @ $8000 in menu mode)
; Each entry = 32 bytes:
;   +0..+19 : 20-char ASCII display name (space-padded, no .vgm extension)
;   +20     : ATTR (0x10 = directory, 0x00 = VGM file)
;   +21..22 : START_CLUSTER (WORD)
;   +23..26 : FILE_SIZE (DWORD)
;   +27..31 : reserved
; ------------------------------------------------------------------------------
BROWSER_LIST_BASE   EQU 0x8000          ; Up to 250 entries * 32B = 8000 bytes
BROWSER_ENTRY_SIZE  EQU 32
BROWSER_MAX_ENTRIES EQU 250
BROWSER_ROWS        EQU 18              ; Rows 4..21 (18 rows * 3 cols = 54/page)
BROWSER_PER_PAGE    EQU 54
BROWSER_FIRST_ROW   EQU 4
BROWSER_NAME_LEN    EQU 20

ENT_ATTR            EQU 20
ENT_CLUSTER         EQU 21
ENT_SIZE            EQU 23

; ------------------------------------------------------------------------------
; Strings and UI Messages (80-column V9938 Text 2 Box-Drawing UI)
; ------------------------------------------------------------------------------
BOX_TOP:
    DB CH_TL
    DUP 78
    DB CH_H
    EDUP
    DB CH_TR, 0x00
BOX_MID:
    DB CH_LT
    DUP 78
    DB CH_H
    EDUP
    DB CH_RT, 0x00
BOX_BOT:
    DB CH_BL
    DUP 78
    DB CH_H
    EDUP
    DB CH_BR, 0x00
BROWSER_GRID_TOP:
    DB CH_LT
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
BROWSER_GRID_BOT:
    DB CH_BL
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

HEADER_TITLE:
    DB CH_V, "                 ", CH_MUS, " Z80 HOMEBREW COMPUTER  ", CH_DOT
    DB "  SD VGM PLAYER ", CH_MUS, "                  ", CH_V, 0x00
BROWSER_HDR:
    DB CH_V, " ", CH_MUS, " VGM PLAYER ", CH_V, " ", 0x00
BROWSER_PAGE_LBL:
    DB CH_V, " Page ", 0x00
BROWSER_SIZE_LBL:
    DB "Size: ", 0x00
BROWSER_SIZE_DIR:
    DB " <DIR>  ", 0x00
BROWSER_SIZE_KB:
    DB " KB  ", 0x00
BROWSER_SIZE_CLR:
    DB "               ", 0x00
STR_DOTDOT:
    DB "..", 0x00
BROWSER_HELP:
    DB CH_V, " [Up/Dn/Lt/Rt] Select ", CH_DOT, " [ENTER] Play/Open ", CH_DOT
    DB " [B/C] Drive ", CH_DOT, " [Q/ESC] Quit        ", CH_V, 0x00
MSG_EMPTY_DIR:
    DB "  (No VGM files or folders found)", 0x00
MSG_NO_CARD:
    DB "  Mount failed (Err 0x", 0x00
MSG_NO_CARD_END:
    DB ") - Insert card and press B or C", 0x00
MSG_LOADING:
    DB " ", CH_NOTE, " Loading ", 0x00
MSG_LOAD_ERR:
    DB " Error: Cannot read VGM file.", 0x00
MSG_LOAD_DONE1:
    DB " OK (", 0x00
MSG_LOAD_DONE2:
    DB " KB)", 0x00

INFO_TUNE_LABEL:
    DB CH_V, " Tune         : ", 0x00
INFO_CHIP_YM:
    DB CH_V, " Sound Engine : Yamaha YM3812 (OPL2 FM) [Ports 0x50/0x51]                     ", CH_V, 0x00
INFO_CHIP_SAA:
    DB CH_V, " Sound Engine : Philips SAA1099 (6-Voice PSG) [Ports 0x30/0x31]               ", CH_V, 0x00
INFO_CHIP_BOTH:
    DB CH_V, " Sound Engine : YM3812 (OPL2 FM) + SAA1099 (6-Voice PSG)                      ", CH_V, 0x00
INFO_CONTROLS:
    DB CH_V, " Controls     : [SPACE] Pause ", CH_DOT, " [L] Loop ", CH_DOT
    DB " [5] 50Hz ", CH_DOT, " [6] 60Hz ", CH_DOT, " [Q/ESC] Back ", CH_V, 0x00
MSG_STATUS_PLAY:
    DB " ", CH_BUL, " PLAYING   ", 0x00
MSG_STATUS_PAUSE:
    DB " ", CH_CIRC, " PAUSED    ", 0x00
MSG_LOOP_ON:
    DB "  ", CH_NOTE, " Loop: ON  ", 0x00
MSG_LOOP_OFF:
    DB "  ", CH_NOTE, " Loop: OFF ", 0x00
MSG_MODE_50HZ:
    DB "  [50Hz PAL] ", 0x00
MSG_MODE_60HZ:
    DB "  [60Hz NTSC]", 0x00
LABEL_TIME:
    DB "  Time: ", 0x00
STR_CRLF:
    DB 0x0D, 0x0A, 0x00
ERR_VGM_INVALID:
    DB " Invalid VGM header (missing 'Vgm '). Press any key...", 0x00

; ------------------------------------------------------------------------------
; Main Program Entry Point
; ------------------------------------------------------------------------------
PLAYER_MAIN:
    ; Save original STDIO stream configuration to restore on exit
    LD      A, (STDIO_STREAM_SELECT)
    LD      (SAVED_STDIO_SELECT), A

    ; Enable ONLY V9938 screen output and native matrix keyboard input
    LD      A, STREAM_OUT_VDP | STREAM_IN_KEYBOARD
    LD      (STDIO_STREAM_SELECT), A
    XOR     A
    LD      (STDIO_DEAD_KEY), A

    CALL    RESTORE_PAGE2_BANK2

    ; Monitor v2 already initialized SD DCBs & paths at boot!
    ; Open the currently active SD drive (B: or C:), defaulting to C: if launched from A:
    LD      A, (DRIVE_LETTER)
    CP      'B'
    JR      Z, .start_drv
    LD      A, 'C'
.start_drv:
    CALL    TRY_MOUNT_DRIVE

BROWSER_RELOAD:
    CALL    RESTORE_PAGE2_BANK2
    CALL    SCAN_DIR_ENTRIES
    XOR     A
    LD      (BROWSER_SEL), A
    LD      (BROWSER_PAGE_START), A
    JP      BROWSER_DRAW_ALL

; Re-enter browser after playback keeping cursor on the played tune
BROWSER_RETURN:
    CALL    RESTORE_PAGE2_BANK2
    CALL    SCAN_DIR_ENTRIES
    ; Clamp BROWSER_SEL < BROWSER_COUNT
    LD      A, (BROWSER_COUNT)
    OR      A
    JR      Z, .ret_zero
    LD      B, A
    LD      A, (BROWSER_SEL)
    CP      B
    JR      C, .ret_calc_page
    LD      A, B
    DEC     A
    LD      (BROWSER_SEL), A
    JR      .ret_calc_page
.ret_zero:
    XOR     A
    LD      (BROWSER_SEL), A
.ret_calc_page:
    CALL    SYNC_PAGE_START

BROWSER_DRAW_ALL:
    CALL    DRAW_BROWSER_SCREEN

; ------------------------------------------------------------------------------
; Browser Input Loop (Arrow navigation + Blinking Selection + Enter)
; ------------------------------------------------------------------------------
BROWSER_KEY_LOOP:
    CALL    GetC
    OR      A
    JR      Z, BROWSER_KEY_LOOP

    CP      DOWN_KEY_CODE
    JP      Z, .key_down
    CP      UP_KEY_CODE
    JP      Z, .key_up
    CP      RIGHT_KEY_CODE
    JP      Z, .key_right
    CP      LEFT_KEY_CODE
    JP      Z, .key_left
    CP      ENTER_KEY_CODE
    JP      Z, .key_enter
    CP      'b'
    JR      Z, .key_b
    CP      'B'
    JR      Z, .key_b
    CP      'c'
    JR      Z, .key_c
    CP      'C'
    JR      Z, .key_c
    CP      'q'
    JP      Z, EXIT_TO_MONITOR
    CP      'Q'
    JP      Z, EXIT_TO_MONITOR
    CP      ESC_KEY_CODE
    JP      Z, EXIT_TO_MONITOR
    JR      BROWSER_KEY_LOOP

.key_b:
    LD      A, 'B'
    CALL    TRY_MOUNT_DRIVE
    JP      BROWSER_RELOAD

.key_c:
    LD      A, 'C'
    CALL    TRY_MOUNT_DRIVE
    JP      BROWSER_RELOAD

.key_down:
    LD      A, (BROWSER_COUNT)
    OR      A
    JR      Z, BROWSER_KEY_LOOP
    LD      B, A
    LD      A, (BROWSER_SEL)
    LD      (BROWSER_OLD_SEL), A
    INC     A
    CP      B
    JR      C, .apply_move
    XOR     A                           ; Wrap bottom -> 0
    JR      .apply_move

.key_up:
    LD      A, (BROWSER_COUNT)
    OR      A
    JR      Z, BROWSER_KEY_LOOP
    LD      B, A
    LD      A, (BROWSER_SEL)
    LD      (BROWSER_OLD_SEL), A
    OR      A
    JR      NZ, .up_dec
    LD      A, B                        ; Wrap 0 -> last
.up_dec:
    DEC     A
    JR      .apply_move

.key_right:
    LD      A, (BROWSER_COUNT)
    OR      A
    JR      Z, BROWSER_KEY_LOOP
    LD      B, A
    LD      A, (BROWSER_SEL)
    LD      (BROWSER_OLD_SEL), A
    ADD     A, BROWSER_ROWS
    JR      C, .clamp_last
    CP      B
    JR      C, .apply_move
.clamp_last:
    LD      A, B
    DEC     A
    JR      .apply_move

.key_left:
    LD      A, (BROWSER_COUNT)
    OR      A
    JP      Z, BROWSER_KEY_LOOP
    LD      A, (BROWSER_SEL)
    LD      (BROWSER_OLD_SEL), A
    SUB     BROWSER_ROWS
    JR      NC, .apply_move
    XOR     A

.apply_move:
    LD      (BROWSER_SEL), A
    ; Check if page changed
    LD      B, A
    LD      A, (BROWSER_PAGE_START)
    LD      C, A
    CALL    SYNC_PAGE_START
    LD      A, (BROWSER_PAGE_START)
    CP      C
    JP      NZ, BROWSER_DRAW_ALL        ; Page changed -> full redraw

    ; Same page: fast blink swap + live size update in header (zero flicker!)
    LD      A, (BROWSER_OLD_SEL)
    LD      C, 0                        ; Blink OFF
    CALL    SET_ITEM_BLINK
    LD      A, (BROWSER_SEL)
    LD      C, 1                        ; Blink ON
    CALL    SET_ITEM_BLINK
    CALL    UPDATE_SEL_SIZE
    JP      BROWSER_KEY_LOOP

.key_enter:
    LD      A, (BROWSER_COUNT)
    OR      A
    JP      Z, BROWSER_KEY_LOOP

    ; Compute IX = BROWSER_LIST_BASE + BROWSER_SEL * 32
    LD      A, (BROWSER_SEL)
    CALL    GET_ENTRY_PTR               ; IX = entry pointer

    ; Directory or VGM file?
    LD      A, (IX + ENT_ATTR)
    AND     0x10
    JR      Z, .launch_vgm

    ; Open subdirectory: update SHELL_CURRENT_DIR & SHELL_CANONICAL_PATH
    LD      L, (IX + ENT_CLUSTER)
    LD      H, (IX + ENT_CLUSTER + 1)
    LD      DE, (SHELL_CURRENT_DIR_ADDR)
    LD      A, L
    LD      (DE), A
    INC     DE
    LD      A, H
    LD      (DE), A

    ; Update canonical path for header display
    LD      A, H
    OR      L
    JR      NZ, .cd_not_root
    ; Root directory: reset path to "/"
    LD      HL, (SHELL_CANONICAL_PATH_ADDR)
    LD      (HL), '/'
    INC     HL
    LD      (HL), 0
    JP      BROWSER_RELOAD
.cd_not_root:
    ; Check if "[..]"
    LD      A, (IX + 1)
    CP      '.'
    JR      NZ, .cd_subname
    LD      A, (IX + 2)
    CP      '.'
    JR      NZ, .cd_subname
    LD      A, (IX + 3)
    CP      ']'
    JR      NZ, .cd_subname
    LD      HL, (SHELL_CANONICAL_PATH_ADDR)
    LD      DE, STR_DOTDOT
    CALL    FATtools_CanonicalizePath
    JP      BROWSER_RELOAD
.cd_subname:
    ; Copy dir name between '[' and ']' into SHELL_TMP_STRING
    PUSH    IX
    POP     HL
    INC     HL                          ; skip '['
    LD      DE, SHELL_TMP_STRING
    LD      B, BROWSER_NAME_LEN - 2
.cd_cp_lp:
    LD      A, (HL)
    CP      ']'
    JR      Z, .cd_cp_end
    OR      A
    JR      Z, .cd_cp_end
    LD      (DE), A
    INC     HL
    INC     DE
    DJNZ    .cd_cp_lp
.cd_cp_end:
    XOR     A
    LD      (DE), A
    LD      HL, (SHELL_CANONICAL_PATH_ADDR)
    LD      DE, SHELL_TMP_STRING
    CALL    FATtools_CanonicalizePath
    JP      BROWSER_RELOAD

.launch_vgm:
    ; Copy trimmed 20-char display name into CURRENT_TUNE_NAME
    PUSH    IX
    POP     HL
    LD      DE, CURRENT_TUNE_NAME
    LD      BC, BROWSER_NAME_LEN
    LDIR
    XOR     A
    LD      (DE), A
    ; Trim trailing spaces from CURRENT_TUNE_NAME
    LD      HL, CURRENT_TUNE_NAME + BROWSER_NAME_LEN - 1
    LD      B, BROWSER_NAME_LEN
.trim_name:
    LD      A, (HL)
    CP      ' '
    JR      NZ, .trim_done
    LD      (HL), 0
    DEC     HL
    DJNZ    .trim_name
.trim_done:

    ; Save entry's START_CLUSTER & FILE_SIZE before Page 2 switches to VGM banks!
    LD      L, (IX + ENT_CLUSTER)
    LD      H, (IX + ENT_CLUSTER + 1)
    LD      (SEL_FILE_CLUSTER), HL
    LD      L, (IX + ENT_SIZE)
    LD      H, (IX + ENT_SIZE + 1)
    LD      (SEL_FILE_SIZE), HL
    LD      L, (IX + ENT_SIZE + 2)
    LD      H, (IX + ENT_SIZE + 3)
    LD      (SEL_FILE_SIZE + 2), HL

    ; Load VGM into MMU Banks 4..31
    CALL    LOAD_VGM_DIRECT
    JP      C, .load_failed

    ; Initialize VGM Core (reads header from Bank 4 @ $8000)
    CALL    VGM_INIT
    JR      NC, START_PLAYBACK_UI

    ; Invalid VGM header: show message on Row 23 and wait for key
    CALL    CLEAR_ROW23
    LD      HL, 23 * 80
    LD      (CURSOR_IDX), HL
    LD      DE, ERR_VGM_INVALID
    CALL    PutS
.wait_err_key:
    CALL    GetC
    OR      A
    JR      Z, .wait_err_key
    JP      BROWSER_RETURN

.load_failed:
    CALL    WAIT_ANY_KEY
    JP      BROWSER_RETURN

WAIT_ANY_KEY:
    CALL    GetC
    OR      A
    JR      Z, WAIT_ANY_KEY
    RET

; ------------------------------------------------------------------------------
; Playback UI & Main Loop (unchanged proven engine)
; ------------------------------------------------------------------------------
START_PLAYBACK_UI:
    CALL    VDP_Clear_Screen

    ; Row 0..2: Framed title banner
    LD      HL, 0
    LD      DE, BOX_TOP
    CALL    PutS
    LD      HL, 80
    LD      DE, HEADER_TITLE
    CALL    PutS
    LD      HL, 2 * 80
    LD      DE, BOX_MID
    CALL    PutS

    ; Row 3: Tune Name (LFN up to 20 chars) + right wall
    LD      HL, 3 * 80
    LD      DE, INFO_TUNE_LABEL
    CALL    PutS
    LD      DE, CURRENT_TUNE_NAME
    CALL    PutS
    LD      HL, 3 * 80 + 79
    LD      A, CH_V
    CALL    VDP_putC_VRAM

    ; Row 4: Detected Sound Chip Info
    LD      HL, 4 * 80
    LD      A, (VGM_HAS_YM3812)
    LD      B, A
    LD      A, (VGM_HAS_SAA1099)
    OR      A
    JR      Z, .chip_ym_only
    LD      A, B
    OR      A
    JR      Z, .chip_saa_only
    LD      DE, INFO_CHIP_BOTH
    JR      .print_chip_info
.chip_saa_only:
    LD      DE, INFO_CHIP_SAA
    JR      .print_chip_info
.chip_ym_only:
    LD      DE, INFO_CHIP_YM
.print_chip_info:
    CALL    PutS

    ; Row 5: Controls
    LD      HL, 5 * 80
    LD      DE, INFO_CONTROLS
    CALL    PutS

    ; Row 6: Divider above live status bar
    LD      HL, 6 * 80
    LD      DE, BOX_MID
    CALL    PutS

    ; Row 7: Live status bar side walls (cols 0 and 79)
    LD      HL, 7 * 80
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    LD      HL, 7 * 80 + 79
    LD      A, CH_V
    CALL    VDP_putC_VRAM

    ; Row 8: Bottom box border
    LD      HL, 8 * 80
    LD      DE, BOX_BOT
    CALL    PutS

    LD      HL, 7 * 80 + 1
    LD      (CURSOR_IDX), HL
    LD      (STATUS_LINE_CURSOR), HL

    XOR     A
    LD      (DISPLAY_TICK), A
    CALL    UPDATE_DISPLAY

PLAY_LOOP:
    LD      A, (VGM_PLAYING)
    OR      A
    JP      Z, .song_ended

    LD      A, (VGM_PAUSED)
    OR      A
    JR      NZ, .skip_audio_dispatch

    CALL    VGM_PLAY_FRAME
    CP      0x01
    JP      Z, .song_ended

.skip_audio_dispatch:
    CALL    VGM_WAIT_VBLANK

    LD      A, (DISPLAY_TICK)
    INC     A
    LD      (DISPLAY_TICK), A
    CP      10
    JR      C, .skip_display_update
    XOR     A
    LD      (DISPLAY_TICK), A
    CALL    UPDATE_DISPLAY
.skip_display_update:

    CALL    GetC
    OR      A
    JP      Z, PLAY_LOOP

    CP      ' '
    JR      Z, .handle_pause
    CP      'l'
    JR      Z, .handle_loop
    CP      'L'
    JR      Z, .handle_loop
    CP      '5'
    JR      Z, .handle_50hz
    CP      'p'
    JR      Z, .handle_50hz
    CP      'P'
    JR      Z, .handle_50hz
    CP      '6'
    JR      Z, .handle_60hz
    CP      'n'
    JR      Z, .handle_60hz
    CP      'N'
    JR      Z, .handle_60hz
    CP      'q'
    JR      Z, .handle_quit
    CP      'Q'
    JR      Z, .handle_quit
    CP      ESC_KEY_CODE
    JR      Z, .handle_quit
    JP      PLAY_LOOP

.handle_pause:
    LD      A, (VGM_PAUSED)
    XOR     0x01
    LD      (VGM_PAUSED), A
    OR      A
    JR      Z, .resume
    CALL    VGM_PAUSE_AUDIO
    JR      .pause_done
.resume:
    CALL    VGM_RESUME_AUDIO
.pause_done:
    CALL    UPDATE_DISPLAY
    JP      PLAY_LOOP

.handle_loop:
    LD      A, (VGM_LOOP_ENABLED)
    XOR     0x01
    LD      (VGM_LOOP_ENABLED), A
    CALL    UPDATE_DISPLAY
    JP      PLAY_LOOP

.handle_50hz:
    LD      HL, SAMPLES_PER_FRAME_50HZ
    LD      (VGM_SAMPLES_PER_FRAME), HL
    CALL    UPDATE_DISPLAY
    JP      PLAY_LOOP

.handle_60hz:
    LD      HL, SAMPLES_PER_FRAME_60HZ
    LD      (VGM_SAMPLES_PER_FRAME), HL
    CALL    UPDATE_DISPLAY
    JP      PLAY_LOOP

.handle_quit:
.song_ended:
    CALL    VGM_SILENCE_ALL
    JP      BROWSER_RETURN

; ------------------------------------------------------------------------------
; TRY_MOUNT_DRIVE
; Switches active drive to A ('B' or 'C'), auto-mounting if not yet mounted.
; Sets LAST_MOUNT_ERR = 0x00 on success, or error byte on failure.
; ------------------------------------------------------------------------------
TRY_MOUNT_DRIVE:
    PUSH    BC
    LD      B, A
    CALL    FAT_SELECT_MIRROR_DCB
    JR      C, .tm_fail
    LD      A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.MOUNTED)
    OR      A
    JR      NZ, .tm_ok

    LD      A, B
    CALL    FAT_MOUNT
    JR      C, .tm_fail

    LD      A, B
    CALL    FAT_SELECT_MIRROR_DCB
    JR      C, .tm_fail

.tm_ok:
    LD      A, B
    LD      (SHELL_DRIVE_LETTER), A
    CALL    FAT_CMD_SET_DRIVE_PARAMS
    XOR     A
    LD      (LAST_MOUNT_ERR), A
    POP     BC
    RET

.tm_fail:
    LD      (LAST_MOUNT_ERR), A
    LD      A, B
    LD      (SHELL_DRIVE_LETTER), A
    CALL    FAT_CMD_SET_DRIVE_PARAMS
    POP     BC
    RET

; ------------------------------------------------------------------------------
; SCAN_DIR_ENTRIES
; Scans the active directory into BROWSER_LIST_BASE ($8000, 32B/entry),
; extracting FAT16 Long File Names (LFN, up to 20 chars) when present and
; stripping the .VGM extension for files. Directories are shown as [NAME].
; ------------------------------------------------------------------------------
SCAN_DIR_ENTRIES:
    XOR     A
    LD      (BROWSER_COUNT), A
    LD      (LFN_VALID), A

    LD      A, (SHELL_DRIVE_LETTER)
    CALL    FAT_SELECT_MIRROR_DCB
    RET     C
    LD      A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.MOUNTED)
    OR      A
    RET     Z

    LD      HL, (SHELL_CURRENT_DIR_ADDR)
    LD      E, (HL)
    INC     HL
    LD      D, (HL)
    EX      DE, HL                      ; HL = active dir start cluster
    LD      A, (SHELL_DRIVE_LETTER)
    CALL    FS_OpenDir
    RET     C

.scan_loop:
    LD      A, (IX + 0)
    OR      A
    RET     Z                           ; 0x00 = end of directory
    CP      0xE5
    JR      Z, .skip_reset_lfn          ; Deleted entry

    LD      A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    CP      0x0F
    JP      Z, .handle_lfn              ; LFN entry

    AND     0x0E                        ; Skip Hidden/System/Volume Label
    JR      NZ, .skip_reset_lfn

    ; Skip "." entry (keep "..")
    LD      A, (IX + 0)
    CP      '.'
    JR      NZ, .check_type
    LD      A, (IX + 1)
    CP      ' '
    JR      Z, .skip_reset_lfn

.check_type:
    LD      A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    AND     0x10
    JR      NZ, .add_dir

    ; File: filter to .VGM extension only
    LD      A, (IX + 8)
    CP      'V'
    JR      NZ, .skip_reset_lfn
    LD      A, (IX + 9)
    CP      'G'
    JR      NZ, .skip_reset_lfn
    LD      A, (IX + 10)
    CP      'M'
    JR      NZ, .skip_reset_lfn

    CALL    STORE_FILE_ENTRY
    JR      .after_entry

.add_dir:
    CALL    STORE_DIR_ENTRY

.after_entry:
    XOR     A
    LD      (LFN_VALID), A
    LD      A, (BROWSER_COUNT)
    CP      BROWSER_MAX_ENTRIES
    RET     NC                          ; Reached 250-entry table limit
    JR      .next_entry

.skip_reset_lfn:
    XOR     A
    LD      (LFN_VALID), A
.next_entry:
    CALL    FS_GetNextEntry
    RET     C
    JR      NZ, .scan_loop
    RET

; --- Parse FAT16 LFN entry (ATTR == 0x0F) at IX into LFN_BUF (chars 0..25) ---
.handle_lfn:
    LD      A, (IX + 0)
    BIT     6, A                        ; Last (first-seen) LFN chunk?
    JR      Z, .lfn_extract
    ; Clear LFN_BUF (28 bytes)
    PUSH    HL
    PUSH    DE
    PUSH    BC
    LD      HL, LFN_BUF
    LD      DE, LFN_BUF + 1
    LD      BC, 27
    LD      (HL), 0
    LDIR
    POP     BC
    POP     DE
    POP     HL
    LD      A, 1
    LD      (LFN_VALID), A

.lfn_extract:
    LD      A, (LFN_VALID)
    OR      A
    JR      Z, .next_entry

    LD      A, (IX + 0)
    AND     0x1F                        ; Sequence number (1, 2, ...)
    CP      1
    JR      Z, .lfn_seq1
    CP      2
    JR      NZ, .next_entry             ; Only need chars 0..25 (seq 1 & 2)
    LD      DE, LFN_BUF + 13
    JR      .lfn_copy13
.lfn_seq1:
    LD      DE, LFN_BUF

.lfn_copy13:
    ; Copy 13 UTF-16LE low bytes from IX offsets:
    ; [1,3,5,7,9], [14,16,18,20,22,24], [28,30]
    PUSH    IX
    POP     HL
    INC     HL                          ; +1
    LD      B, 5
    CALL    .copy_utf16_run             ; HL is now +11
    LD      A, 3                        ; +11 + 3 = +14 (skip attr/type/chksum)
    CALL    .add_hl_a
    LD      B, 6
    CALL    .copy_utf16_run             ; HL is now +26
    INC     HL                          ; +26 -> +28 (skip clusterLo 2 bytes)
    INC     HL
    LD      B, 2
    CALL    .copy_utf16_run
    JR      .next_entry

.copy_utf16_run:
    LD      A, (HL)
    INC     HL
    INC     HL                          ; Skip high byte of UTF-16LE
    CP      0xFF
    JR      Z, .utf_nul
    OR      A
    JR      Z, .utf_nul
    CP      0x20
    JR      C, .utf_q
    CP      0x7F
    JR      C, .utf_store
.utf_q:
    LD      A, '?'
    JR      .utf_store
.utf_nul:
    XOR     A
.utf_store:
    LD      (DE), A
    INC     DE
    DJNZ    .copy_utf16_run
    RET

.add_hl_a:
    ADD     A, L
    LD      L, A
    RET     NC
    INC     H
    RET

; ------------------------------------------------------------------------------
; STORE_DIR_ENTRY / STORE_FILE_ENTRY
; Appends current IX FAT_DIR_ENTRY to BROWSER_LIST_BASE[BROWSER_COUNT].
; ------------------------------------------------------------------------------
STORE_DIR_ENTRY:
    CALL    PREP_NEW_ENTRY_DE           ; DE = dest entry pointer (pre-filled with spaces)
    PUSH    DE                          ; Save entry base
    LD      A, '['
    LD      (DE), A
    INC     DE
    LD      C, BROWSER_NAME_LEN - 2     ; Max 18 chars inside [...]

    LD      A, (LFN_VALID)
    OR      A
    JR      Z, .dir_83
    LD      HL, LFN_BUF
.dir_lfn_lp:
    LD      A, (HL)
    OR      A
    JR      Z, .dir_close
    LD      (DE), A
    INC     HL
    INC     DE
    DEC     C
    JR      NZ, .dir_lfn_lp
    JR      .dir_close

.dir_83:
    ; Copy trimmed 8.3 base name (up to 8 chars)
    PUSH    IX
    POP     HL
    LD      B, 8
.dir_83_lp:
    LD      A, (HL)
    CP      ' '
    JR      Z, .dir_close
    LD      (DE), A
    INC     HL
    INC     DE
    DJNZ    .dir_83_lp

.dir_close:
    LD      A, ']'
    LD      (DE), A
    POP     HL                          ; HL = entry base
    LD      A, 0x10                     ; Directory attribute
    JP      FINISH_ENTRY_META

STORE_FILE_ENTRY:
    CALL    PREP_NEW_ENTRY_DE           ; DE = dest entry pointer (pre-filled with spaces)
    PUSH    DE                          ; Save entry base

    LD      A, (LFN_VALID)
    OR      A
    JR      Z, .file_83

    ; Find last '.' in LFN_BUF (to strip .vgm extension)
    LD      HL, LFN_BUF
    LD      BC, 0x0000                  ; BC = pointer to last '.' (0 = none)
.find_dot:
    LD      A, (HL)
    OR      A
    JR      Z, .dot_done
    CP      '.'
    JR      NZ, .dot_next
    LD      B, H
    LD      C, L
.dot_next:
    INC     HL
    JR      .find_dot
.dot_done:
    LD      HL, LFN_BUF
    LD      A, BROWSER_NAME_LEN         ; Max 20 chars
.file_lfn_lp:
    PUSH    AF
    ; Stop if HL == BC (the '.' before extension)
    LD      A, H
    CP      B
    JR      NZ, .fl_not_dot
    LD      A, L
    CP      C
    JR      Z, .fl_stop_pop
.fl_not_dot:
    LD      A, (HL)
    OR      A
    JR      Z, .fl_stop_pop
    LD      (DE), A
    INC     HL
    INC     DE
    POP     AF
    DEC     A
    JR      NZ, .file_lfn_lp
    JR      .file_done
.fl_stop_pop:
    POP     AF
    JR      .file_done

.file_83:
    ; Copy 8.3 base name (no extension)
    PUSH    IX
    POP     HL
    LD      B, 8
.file_83_lp:
    LD      A, (HL)
    CP      ' '
    JR      Z, .file_done
    LD      (DE), A
    INC     HL
    INC     DE
    DJNZ    .file_83_lp

.file_done:
    POP     HL                          ; HL = entry base
    XOR     A                           ; File attribute (0x00)

FINISH_ENTRY_META:
    ; HL = entry base, A = attr, IX = FAT_DIR_ENTRY
    LD      DE, ENT_ATTR
    ADD     HL, DE
    LD      (HL), A                     ; +20: ATTR
    INC     HL
    LD      A, (IX + FAT_DIR_ENTRY.START_CLUSTER)
    LD      (HL), A                     ; +21: CLUSTER lo
    INC     HL
    LD      A, (IX + FAT_DIR_ENTRY.START_CLUSTER + 1)
    LD      (HL), A                     ; +22: CLUSTER hi
    INC     HL
    LD      A, (IX + FAT_DIR_ENTRY.SIZE)
    LD      (HL), A                     ; +23..26: FILE_SIZE
    INC     HL
    LD      A, (IX + FAT_DIR_ENTRY.SIZE + 1)
    LD      (HL), A
    INC     HL
    LD      A, (IX + FAT_DIR_ENTRY.SIZE + 2)
    LD      (HL), A
    INC     HL
    LD      A, (IX + FAT_DIR_ENTRY.SIZE + 3)
    LD      (HL), A

    LD      A, (BROWSER_COUNT)
    INC     A
    LD      (BROWSER_COUNT), A
    RET

; Returns DE = BROWSER_LIST_BASE + BROWSER_COUNT * 32, pre-filled with 20 spaces
PREP_NEW_ENTRY_DE:
    LD      A, (BROWSER_COUNT)
    CALL    GET_ENTRY_HL
    PUSH    HL
    LD      D, H
    LD      E, L
    INC     DE
    LD      BC, BROWSER_NAME_LEN - 1
    LD      (HL), ' '
    LDIR
    POP     DE
    RET

; Input: A = index (0..249) -> Output: IX = entry pointer
GET_ENTRY_PTR:
    CALL    GET_ENTRY_HL
    PUSH    HL
    POP     IX
    RET

; Input: A = index (0..249) -> Output: HL = BROWSER_LIST_BASE + A * 32
GET_ENTRY_HL:
    LD      L, A
    LD      H, 0
    ADD     HL, HL                      ; *2
    ADD     HL, HL                      ; *4
    ADD     HL, HL                      ; *8
    ADD     HL, HL                      ; *16
    ADD     HL, HL                      ; *32
    LD      DE, BROWSER_LIST_BASE
    ADD     HL, DE
    RET

; ------------------------------------------------------------------------------
; SYNC_PAGE_START
; Computes BROWSER_PAGE_START = floor(BROWSER_SEL / 54) * 54.
; ------------------------------------------------------------------------------
SYNC_PAGE_START:
    PUSH    BC
    LD      A, (BROWSER_SEL)
    LD      B, 0
.sp_lp:
    CP      BROWSER_PER_PAGE
    JR      C, .sp_done
    SUB     BROWSER_PER_PAGE
    LD      C, A
    LD      A, B
    ADD     A, BROWSER_PER_PAGE
    LD      B, A
    LD      A, C
    JR      .sp_lp
.sp_done:
    LD      A, B
    LD      (BROWSER_PAGE_START), A
    POP     BC
    RET

; ------------------------------------------------------------------------------
; DRAW_BROWSER_SCREEN
; Clears screen, draws header/help/dividers, renders up to 54 items in 3 columns
; (X = 8, 32, 56; Rows 4..21), and enables V9938 hardware blink on BROWSER_SEL.
; ------------------------------------------------------------------------------
DRAW_BROWSER_SCREEN:
    CALL    VDP_Clear_Screen

    ; Row 0: Top box border
    LD      HL, 0
    LD      DE, BOX_TOP
    CALL    PutS

    ; Row 1: Drive + Current Directory Path (max 30 chars) + Size + Page
    LD      HL, 80
    LD      DE, BROWSER_HDR
    CALL    PutS
    LD      A, (SHELL_DRIVE_LETTER)
    CALL    PutC
    LD      A, ':'
    CALL    PutC
    ; Print canonical path (clamped to 30 chars so it never overlaps Size:)
    LD      DE, (SHELL_CANONICAL_PATH_ADDR)
    LD      B, 30
.hdr_path_lp:
    LD      A, (DE)
    OR      A
    JR      Z, .hdr_path_done
    CALL    PutC
    INC     DE
    DJNZ    .hdr_path_lp
.hdr_path_done:

    ; Right side of Row 1 (Col 67): "? Page X/Y" + right wall at Col 79
    LD      HL, 80 + 67
    LD      DE, BROWSER_PAGE_LBL
    CALL    PutS
    ; Current page number (1-based)
    LD      A, (BROWSER_PAGE_START)
    CALL    DIV_BY_54
    INC     A
    ADD     A, '0'
    CALL    PutC
    LD      A, '/'
    CALL    PutC
    ; Total pages
    LD      A, (BROWSER_COUNT)
    OR      A
    JR      Z, .tot_1
    DEC     A
    CALL    DIV_BY_54
    INC     A
    JR      .tot_pr
.tot_1:
    LD      A, 1
.tot_pr:
    ADD     A, '0'
    CALL    PutC
    LD      HL, 80 + 79
    LD      A, CH_V
    CALL    VDP_putC_VRAM

    ; Row 2: Controls legend
    LD      HL, 2 * 80
    LD      DE, BROWSER_HELP
    CALL    PutS

    ; Row 3: 3-column grid top border (T-junctions at cols 30 & 54)
    LD      HL, 3 * 80
    LD      DE, BROWSER_GRID_TOP
    CALL    PutS

    ; Rows 4..21: Vertical column walls at cols 0, 30, 54, 79
    LD      HL, 4 * 80
    LD      B, BROWSER_ROWS
.br_grid_v:
    PUSH    HL
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    LD      DE, 30
    ADD     HL, DE
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    LD      DE, 24                      ; 30 + 24 = 54
    ADD     HL, DE
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    LD      DE, 25                      ; 54 + 25 = 79
    ADD     HL, DE
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    POP     HL
    LD      DE, 80
    ADD     HL, DE
    DJNZ    .br_grid_v

    ; Row 22: 3-column grid bottom border
    LD      HL, 22 * 80
    LD      DE, BROWSER_GRID_BOT
    CALL    PutS

    ; Check if drive mount failed
    LD      A, (LAST_MOUNT_ERR)
    OR      A
    JR      Z, .check_empty
    LD      HL, 5 * 80
    LD      DE, MSG_NO_CARD
    CALL    PutS
    LD      A, (LAST_MOUNT_ERR)
    LD      DE, SHELL_TMP_STRING
    CALL    Bin2Hex_DE
    XOR     A
    LD      (DE), A
    LD      DE, SHELL_TMP_STRING
    CALL    PutS
    LD      DE, MSG_NO_CARD_END
    CALL    PutS
    RET

.check_empty:
    LD      A, (BROWSER_COUNT)
    OR      A
    JR      NZ, .draw_grid
    LD      HL, 5 * 80
    LD      DE, MSG_EMPTY_DIR
    CALL    PutS
    RET

.draw_grid:
    LD      A, (BROWSER_PAGE_START)
    LD      (DRAW_IDX), A
    XOR     A
    LD      (DRAW_SLOT), A              ; 0..53

.grid_loop:
    LD      A, (DRAW_IDX)
    LD      HL, BROWSER_COUNT
    CP      (HL)
    JR      NC, .grid_done

    ; Compute VRAM screen address for DRAW_SLOT (0..53) -> HL
    LD      A, (DRAW_SLOT)
    CALL    SLOT_TO_VRAM_HL

    ; Get pointer to 20-char name in DE
    PUSH    HL
    LD      A, (DRAW_IDX)
    CALL    GET_ENTRY_HL
    EX      DE, HL                      ; DE = 20-char name
    POP     HL                          ; HL = VRAM position

    ; Write 20 chars directly via VDP_putC_VRAM
    LD      B, BROWSER_NAME_LEN
.char_lp:
    LD      A, (DE)
    CALL    VDP_putC_VRAM
    INC     DE
    INC     HL
    DJNZ    .char_lp

    LD      A, (DRAW_IDX)
    INC     A
    LD      (DRAW_IDX), A
    LD      A, (DRAW_SLOT)
    INC     A
    LD      (DRAW_SLOT), A
    CP      BROWSER_PER_PAGE
    JR      C, .grid_loop

.grid_done:
    ; Enable hardware blink on selected item & display its size in header
    LD      A, (BROWSER_SEL)
    LD      C, 1
    CALL    SET_ITEM_BLINK
    CALL    UPDATE_SEL_SIZE
    RET

; ------------------------------------------------------------------------------
; UPDATE_SEL_SIZE
; Updates the selected entry's size (in KB, or <DIR>) at Row 1, Col 52.
; ------------------------------------------------------------------------------
UPDATE_SEL_SIZE:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL
    PUSH    IX

    LD      HL, 80 + 52
    LD      A, (BROWSER_COUNT)
    OR      A
    JP      Z, .sz_clear

    LD      DE, BROWSER_SIZE_LBL
    CALL    PutS

    PUSH    HL                          ; Preserve VDP cursor across GET_ENTRY_PTR!
    LD      A, (BROWSER_SEL)
    CALL    GET_ENTRY_PTR               ; IX = selected entry
    POP     HL

    LD      A, (IX + ENT_ATTR)
    AND     0x10
    JR      Z, .sz_file
    LD      DE, BROWSER_SIZE_DIR
    CALL    PutS
    JR      .sz_done

.sz_file:
    ; Compute KB = ceil(FILE_SIZE / 1024) into DE (0..999)
    ; Low 10 bits = byte0 | (byte1 & 0x03)
    LD      A, (IX + ENT_SIZE + 1)
    LD      C, A
    AND     0x03
    OR      (IX + ENT_SIZE)
    LD      B, 0
    JR      Z, .sz_exact
    LD      B, 1                        ; round up if remainder > 0
.sz_exact:
    ; Shift (byte2:byte1) right by 2 -> DE = FILE_SIZE >> 10
    LD      D, (IX + ENT_SIZE + 2)
    LD      E, C
    SRL     D
    RR      E
    SRL     D
    RR      E
    ; Add round-up bit B (0 or 1)
    LD      A, E
    ADD     A, B
    LD      E, A
    JR      NC, .sz_print
    INC     D

.sz_print:
    ; Print DE (0..999) as 3 right-aligned decimal digits at HL
    PUSH    HL                          ; save VDP cursor
    EX      DE, HL                      ; HL = KB value
    ; Hundreds
    LD      B, 0
    LD      DE, 100
.sz_h:
    OR      A
    SBC     HL, DE
    JR      C, .sz_h_done
    INC     B
    JR      .sz_h
.sz_h_done:
    ADD     HL, DE
    ; Tens
    LD      C, 0
    LD      DE, 10
.sz_t:
    OR      A
    SBC     HL, DE
    JR      C, .sz_t_done
    INC     C
    JR      .sz_t
.sz_t_done:
    ADD     HL, DE
    LD      A, L                        ; A = units (0..9)
    POP     HL                          ; restore VDP cursor

    PUSH    AF                          ; save units
    LD      A, B
    OR      A
    JR      NZ, .pr_h_dig
    LD      A, ' '
    CALL    PutC
    ; No hundreds: check if tens == 0
    LD      A, C
    OR      A
    JR      NZ, .pr_t_dig
    LD      A, ' '
    CALL    PutC
    JR      .pr_u_dig
.pr_h_dig:
    ADD     A, '0'
    CALL    PutC
.pr_t_dig:
    LD      A, C
    ADD     A, '0'
    CALL    PutC
.pr_u_dig:
    POP     AF
    ADD     A, '0'
    CALL    PutC

    LD      DE, BROWSER_SIZE_KB
    CALL    PutS
    JR      .sz_done

.sz_clear:
    LD      DE, BROWSER_SIZE_CLR
    CALL    PutS

.sz_done:
    POP     IX
    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

; Input: A = value -> Output: A = floor(A / 54)
DIV_BY_54:
    PUSH    BC
    LD      B, 0
.d54:
    CP      BROWSER_PER_PAGE
    JR      C, .d54_done
    SUB     BROWSER_PER_PAGE
    INC     B
    JR      .d54
.d54_done:
    LD      A, B
    POP     BC
    RET

; ------------------------------------------------------------------------------
; SLOT_TO_ROW_COL
; Input:  A = slot on page (0..53)
; Output: B = screen row (4..21), C = column (0..2)
; ------------------------------------------------------------------------------
SLOT_TO_ROW_COL:
    LD      C, 0
.col_lp:
    CP      BROWSER_ROWS
    JR      C, .col_done
    SUB     BROWSER_ROWS
    INC     C
    JR      .col_lp
.col_done:
    ADD     A, BROWSER_FIRST_ROW
    LD      B, A
    RET

; ------------------------------------------------------------------------------
; SLOT_TO_VRAM_HL
; Input:  A = slot on page (0..53)
; Output: HL = screen character offset = row * 80 + (8 + col * 24)
; ------------------------------------------------------------------------------
SLOT_TO_VRAM_HL:
    PUSH    BC
    PUSH    DE
    CALL    SLOT_TO_ROW_COL             ; B = row (4..21), C = col (0..2)
    ; HL = B * 80 = B * (64 + 16)
    LD      L, B
    LD      H, 0
    ADD     HL, HL                      ; *2
    ADD     HL, HL                      ; *4
    ADD     HL, HL                      ; *8
    ADD     HL, HL                      ; *16
    LD      D, H
    LD      E, L                        ; DE = B * 16
    ADD     HL, HL                      ; *32
    ADD     HL, HL                      ; *64
    ADD     HL, DE                      ; HL = B * 80
    ; Add column X = 8 + C * 24
    LD      A, 8
    DEC     C
    INC     C
    JR      Z, .add_x
.cx_lp:
    ADD     A, 24
    DEC     C
    JR      NZ, .cx_lp
.add_x:
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    POP     DE
    POP     BC
    RET

; ------------------------------------------------------------------------------
; SET_ITEM_BLINK
; Sets or clears V9938 hardware blink for all 20 chars of item A.
; Because columns start at X = 8, 32, 56 (exact color-table bytes 1, 4, 7),
; blinking 20 chars is a fast 3-byte VRAM write: (0xFF, 0xFF, 0xF0) or (0,0,0)!
; Input: A = item index (must be on current page), C = 1 (blink ON) or 0 (OFF)
; ------------------------------------------------------------------------------
SET_ITEM_BLINK:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL

    LD      HL, BROWSER_PAGE_START
    SUB     (HL)                        ; A = slot on current page (0..53)
    CP      BROWSER_PER_PAGE
    JR      NC, .sb_exit

    PUSH    BC                          ; Save C (blink on/off)
    CALL    SLOT_TO_ROW_COL             ; B = row (4..21), C = col (0..2)

    ; Color table offset = row * 10 + (1 + col * 3)
    LD      L, B
    LD      H, 0
    ADD     HL, HL                      ; *2
    LD      D, H
    LD      E, L                        ; DE = row * 2
    ADD     HL, HL                      ; *4
    ADD     HL, HL                      ; *8
    ADD     HL, DE                      ; HL = row * 10

    LD      A, 1
    DEC     C
    INC     C
    JR      Z, .cb_add
.cb_lp:
    ADD     A, 3
    DEC     C
    JR      NZ, .cb_lp
.cb_add:
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    LD      DE, COLOR_TABLE_BASE_ADDR
    ADD     HL, DE

    LD      A, VRAM_WRITE_MODE
    CALL    VDP_Set_VRAM_Address
    CALL    VDP_VRAM_DELAY              ; >= 10us settle after VRAM addr write

    POP     BC                          ; Restore C (0=OFF, 1=ON)
    LD      A, C
    OR      A
    JR      Z, .sb_off
    LD      A, 0xFF
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY              ; >= 10us between V9938 Text 2 VRAM writes
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY
    LD      A, 0xF0
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY
    JR      .sb_exit
.sb_off:
    XOR     A
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY
    OUT     (VRAM_DATA), A
    CALL    VDP_VRAM_DELAY

.sb_exit:
    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

; ~14us delay at 10 MHz (safely exceeds V9938 8us Text 2 active-display VRAM cycle)
VDP_VRAM_DELAY:
    PUSH    BC
    LD      B, 7
.vd_lp:
    DJNZ    .vd_lp
    POP     BC
    RET

; ------------------------------------------------------------------------------
; CLEAR_ROW23
; Clears bottom status row (Row 23) with spaces.
; ------------------------------------------------------------------------------
CLEAR_ROW23:
    PUSH    AF
    PUSH    BC
    PUSH    HL
    LD      HL, 23 * 80
    LD      B, 80
.cr23:
    LD      A, ' '
    CALL    VDP_putC_VRAM
    INC     HL
    DJNZ    .cr23
    POP     HL
    POP     BC
    POP     AF
    RET

; ------------------------------------------------------------------------------
; LOAD_VGM_DIRECT
; Opens the selected file directly from (SEL_FILE_CLUSTER, SEL_FILE_SIZE) and
; streams it into MMU RAM Banks 4..31 (up to 448 KB) in 1 KB chunks.
; ------------------------------------------------------------------------------
LOAD_VGM_DIRECT:
    PUSH    BC
    PUSH    DE
    PUSH    HL
    PUSH    IY

    LD      A, (SHELL_DRIVE_LETTER)
    CALL    FAT_SELECT_MIRROR_DCB
    JP      C, .ld_fail

    ; Populate FS_FILE_HANDLE directly from saved cluster & size
    LD      IY, FS_FILE_HANDLE
    LD      A, (SHELL_DRIVE_LETTER)
    LD      (IY + FS_FILE.DRIVE), A
    LD      A, 1
    LD      (IY + FS_FILE.OPEN), A
    XOR     A
    LD      (IY + FS_FILE.MODE), A
    LD      (IY + FS_FILE.DIRTY), A
    LD      (IY + FS_FILE.SECTOR_OFFSET), A
    LD      (IY + FS_FILE.SECTOR_OFFSET + 1), A
    LD      A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SPC)
    LD      (IY + FS_FILE.CURR_SECTOR_IDX), A

    LD      HL, (SEL_FILE_CLUSTER)
    LD      (IY + FS_FILE.START_CLUSTER), L
    LD      (IY + FS_FILE.START_CLUSTER + 1), H
    LD      (IY + FS_FILE.CURR_CLUSTER), L
    LD      (IY + FS_FILE.CURR_CLUSTER + 1), H

    LD      A, (SEL_FILE_SIZE)
    LD      (IY + FS_FILE.FILE_SIZE), A
    LD      (IY + FS_FILE.BYTES_REMAINING), A
    LD      A, (SEL_FILE_SIZE + 1)
    LD      (IY + FS_FILE.FILE_SIZE + 1), A
    LD      (IY + FS_FILE.BYTES_REMAINING + 1), A
    LD      A, (SEL_FILE_SIZE + 2)
    LD      (IY + FS_FILE.FILE_SIZE + 2), A
    LD      (IY + FS_FILE.BYTES_REMAINING + 2), A
    LD      A, (SEL_FILE_SIZE + 3)
    LD      (IY + FS_FILE.FILE_SIZE + 3), A
    LD      (IY + FS_FILE.BYTES_REMAINING + 3), A

    ; Preload sector 0 into FAT_BUFFER
    CALL    FAT_GetLBAfromCluster
    LD      (IY + FS_FILE.CURR_SECTOR), E
    LD      (IY + FS_FILE.CURR_SECTOR + 1), D
    LD      (IY + FS_FILE.CURR_SECTOR + 2), C
    LD      (IY + FS_FILE.CURR_SECTOR + 3), B
    CALL    FAT_ReadSector
    JP      C, .ld_read_fail

    ; Print " Loading <name> " on Row 23
    CALL    CLEAR_ROW23
    LD      HL, 23 * 80
    LD      DE, MSG_LOADING
    CALL    PutS
    LD      DE, CURRENT_TUNE_NAME
    CALL    PutS
    LD      A, ' '
    CALL    PutC
    LD      (CURSOR_IDX), HL

    LD      A, VGM_BASE_BANK
    LD      (LOAD_CURR_BANK), A
    LD      HL, 0x0000
    LD      (LOAD_KB_COUNT), HL

.bank_loop:
    LD      A, (LOAD_CURR_BANK)
    CP      VGM_MAX_BANK + 1
    JR      NC, .ld_eof
    CALL    VGM_SET_BANK

    LD      HL, VGM_PAGE2_BASE
    LD      B, 16
.chunk_loop:
    PUSH    BC
    LD      BC, 0x0400                  ; 1 KB chunk
    CALL    FS_ReadBytes
    POP     BC
    JP      C, .ld_read_fail
    JR      Z, .ld_eof

    ; Increment KB count & print progress dot every 8 KB (also on KB #1)
    PUSH    HL
    LD      HL, (LOAD_KB_COUNT)
    INC     HL
    LD      (LOAD_KB_COUNT), HL
    LD      A, L
    AND     0x07                        ; Print '.' on KB 1, 9, 17, 25... (1 dot = 8 KB)
    CP      1
    JR      NZ, .skip_dot
    LD      HL, (CURSOR_IDX)
    LD      DE, 23 * 80 + 78
    OR      A
    SBC     HL, DE
    JR      NC, .skip_dot
    ADD     HL, DE
    LD      A, '.'
    CALL    PutC
    LD      (CURSOR_IDX), HL
.skip_dot:
    POP     HL

    ; Stop if BYTES_REMAINING == 0
    PUSH    HL
    LD      HL, FS_FILE_HANDLE + FS_FILE.BYTES_REMAINING
    LD      A, (HL)
    INC     HL
    OR      (HL)
    INC     HL
    OR      (HL)
    INC     HL
    OR      (HL)
    POP     HL
    JR      Z, .ld_eof

    DJNZ    .chunk_loop

    LD      A, (LOAD_CURR_BANK)
    INC     A
    LD      (LOAD_CURR_BANK), A
    JR      .bank_loop

.ld_eof:
    LD      A, (LOAD_CURR_BANK)
    LD      (VGM_END_BANK), A
    LD      (VGM_END_PTR), HL
    BIT     6, H
    JR      NZ, .skip_sent
    LD      (HL), 0x66
.skip_sent:
    CALL    FS_CloseFile
    XOR     A
    POP     IY
    POP     HL
    POP     DE
    POP     BC
    RET

.ld_read_fail:
    CALL    FS_CloseFile
.ld_fail:
    CALL    RESTORE_PAGE2_BANK2
    CALL    CLEAR_ROW23
    LD      HL, 23 * 80
    LD      DE, MSG_LOAD_ERR
    CALL    PutS
    SCF
    POP     IY
    POP     HL
    POP     DE
    POP     BC
    RET

; ------------------------------------------------------------------------------
; Exit Player cleanly back to Monitor v2
; ------------------------------------------------------------------------------
EXIT_TO_MONITOR:
    CALL    VGM_SILENCE_ALL
    CALL    RESTORE_PAGE2_BANK2
    CALL    VDP_Clear_Screen
    LD      HL, 0x0000
    LD      (CURSOR_IDX), HL
    LD      A, (SAVED_STDIO_SELECT)
    LD      (STDIO_STREAM_SELECT), A
    RET

RESTORE_PAGE2_BANK2:
    PUSH    AF
    PUSH    BC
    LD      A, 2
    LD      B, MMU_RAM_SELECT
    CALL    MMU_SetPage2
    POP     BC
    POP     AF
    RET

; Lightweight local helper (sets SHELL_CURRENT_DIR_ADDR & SHELL_CANONICAL_PATH_ADDR)
FAT_CMD_SET_DRIVE_PARAMS:
    PUSH    HL
    CP      'B'
    JR      Z, .sdp_b
    LD      HL, SHELL_CURRENT_DIR_C
    LD      (SHELL_CURRENT_DIR_ADDR), HL
    LD      HL, SHELL_CANONICAL_PATH_C
    LD      (SHELL_CANONICAL_PATH_ADDR), HL
    POP     HL
    RET
.sdp_b:
    LD      HL, SHELL_CURRENT_DIR_B
    LD      (SHELL_CURRENT_DIR_ADDR), HL
    LD      HL, SHELL_CANONICAL_PATH_B
    LD      (SHELL_CANONICAL_PATH_ADDR), HL
    POP     HL
    RET

; ------------------------------------------------------------------------------
; UPDATE_DISPLAY / PRINT_DEC2 / VGM_WAIT_VBLANK
; ------------------------------------------------------------------------------
UPDATE_DISPLAY:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL

    LD      HL, (STATUS_LINE_CURSOR)
    LD      (CURSOR_IDX), HL

    LD      A, (VGM_PAUSED)
    OR      A
    JR      Z, .disp_play
    LD      DE, MSG_STATUS_PAUSE
    JR      .print_st
.disp_play:
    LD      DE, MSG_STATUS_PLAY
.print_st:
    CALL    PutS

    LD      DE, LABEL_TIME
    CALL    PutS

    LD      BC, (VGM_SEC_ELAPSED)
    LD      A, C
    LD      B, 0
.min_loop:
    CP      60
    JR      C, .min_done
    SUB     60
    INC     B
    JR      .min_loop
.min_done:
    PUSH    AF
    LD      A, B
    CALL    PRINT_DEC2
    LD      A, ':'
    CALL    PutC
    POP     AF
    CALL    PRINT_DEC2

    LD      A, (VGM_LOOP_ENABLED)
    OR      A
    JR      Z, .disp_loop_off
    LD      DE, MSG_LOOP_ON
    JR      .print_lp
.disp_loop_off:
    LD      DE, MSG_LOOP_OFF
.print_lp:
    CALL    PutS

    LD      A, (VGM_SAMPLES_PER_FRAME + 1)
    CP      0x03
    JR      Z, .disp_50hz
    LD      DE, MSG_MODE_60HZ
    JR      .print_mode
.disp_50hz:
    LD      DE, MSG_MODE_50HZ
.print_mode:
    CALL    PutS

    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

PRINT_DEC2:
    PUSH    AF
    PUSH    BC
    LD      B, 0
.div10:
    CP      10
    JR      C, .done10
    SUB     10
    INC     B
    JR      .div10
.done10:
    PUSH    AF
    LD      A, B
    ADD     A, '0'
    CALL    PutC
    POP     AF
    ADD     A, '0'
    CALL    PutC
    POP     BC
    POP     AF
    RET

VGM_WAIT_VBLANK:
    PUSH    AF
    LD      A, 2
    OUT     (VRAM_ADDR), A
    NOP
    NOP
    NOP
    NOP
    LD      A, 15 | 0x80
    OUT     (VRAM_ADDR), A
    NOP
    NOP
    NOP
    NOP
.wait_active:
    IN      A, (VDP_STAT_REG)
    AND     0x40
    JR      NZ, .wait_active
.wait_frame:
    IN      A, (VDP_STAT_REG)
    AND     0x40
    JR      Z, .wait_frame
    LD      A, 0
    OUT     (VRAM_ADDR), A
    NOP
    NOP
    NOP
    NOP
    LD      A, 15 | 0x80
    OUT     (VRAM_ADDR), A
    POP     AF
    RET

; ------------------------------------------------------------------------------
; State Variables
; ------------------------------------------------------------------------------
STATUS_LINE_CURSOR:     DW  0x0000
DISPLAY_TICK:           DB  0x00
SAVED_STDIO_SELECT:     DB  STREAM_OUT_VDP | STREAM_OUT_SERIAL | STREAM_IN_KEYBOARD | STREAM_IN_SERIAL
LOAD_CURR_BANK:         DB  VGM_BASE_BANK
LOAD_KB_COUNT:          DW  0x0000
LAST_MOUNT_ERR:         DB  0x00

BROWSER_COUNT:          DB  0x00
BROWSER_SEL:            DB  0x00
BROWSER_OLD_SEL:        DB  0x00
BROWSER_PAGE_START:     DB  0x00
DRAW_IDX:               DB  0x00
DRAW_SLOT:              DB  0x00

LFN_VALID:              DB  0x00
LFN_BUF:                DS  28, 0x00

SEL_FILE_CLUSTER:       DW  0x0000
SEL_FILE_SIZE:          DS  4, 0x00
CURRENT_TUNE_NAME:      DS  24, 0x00

    END
