; ==============================================================================
; imgview.asm - Full-Color SD Card Image Viewer for Yamaha V9938 (MSX2 VDP)
; Target: Z80 @ 10 MHz, 128 KB VRAM (SCREEN 5 / SCREEN 7 / SCREEN 8), SD FAT16
; Displays .V99 files created by tools/img2v99.py:
;   - Mode 5 (SCREEN 5): 256x212, 16 custom colors (27,136 B)
;   - Mode 7 (SCREEN 7): 512x212, 16 custom colors (54,272 B)
;   - Mode 8 (SCREEN 8): 256x212, 256 direct RGB colors GGGRRRBB (54,272 B)
; Links against Monitor v2 ROM Jump Table (0x3E00) via jumpTable.inc
; Assembler: sjasmplus
; ==============================================================================

    ORG     0x4000
    JP      IMGVIEW_MAIN

    INCLUDE "../monitorv2/memoryMapv2.inc"
    INCLUDE "../jumpTable.inc"

; ------------------------------------------------------------------------------
; Hardware, Key & Box-Drawing Constants
; ------------------------------------------------------------------------------
VDP_DATA                    EQU 0x40
VDP_CTRL                    EQU 0x41
VDP_PAL                     EQU 0x42
VRAM_WRITE_MODE             EQU 0x40
COLOR_TABLE_BASE_ADDR       EQU 0x0A00

MMU_ROM_SELECT              EQU 0x00
MMU_RAM_SELECT              EQU 0x80

STREAM_OUT_VDP              EQU 0x02
STREAM_IN_SERIAL            EQU 0x10
STREAM_IN_KEYBOARD          EQU 0x20

BKSP_KEY_CODE               EQU 0x08
UP_KEY_CODE                 EQU 0x11
LEFT_KEY_CODE               EQU 0x12
DOWN_KEY_CODE               EQU 0x13
RIGHT_KEY_CODE              EQU 0x14
ENTER_KEY_CODE              EQU 0x0D
ESC_KEY_CODE                EQU 0x1B

; V9938 Text 2 Graphical Characters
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
CH_DOT                      EQU 0x91    ; Small centered dot
CH_BUL                      EQU 0x8F    ; Filled circle

; Monitor v2 ROM Jump Table Calls
PutC                        EQU JT_PutC
PutS                        EQU JT_PutS
GetC                        EQU JT_GetC
VDP_Clear_Screen            EQU JT_VDP_Clear_Screen
VDP_Set_VRAM_Address        EQU JT_VDP_Set_VRAM_Address
VDP_putC_VRAM               EQU JT_VDP_putC_VRAM
MMU_SetPage2                EQU JT_MMU_SetPage2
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

; Browser List in Page 2 RAM Bank 2 ($8000): 250 entries * 32B = 8000B
BROWSER_LIST_BASE           EQU 0x8000
BROWSER_ENTRY_SIZE          EQU 32
BROWSER_MAX_ENTRIES         EQU 250
BROWSER_ROWS                EQU 18
BROWSER_PER_PAGE            EQU 54
BROWSER_FIRST_ROW           EQU 4
BROWSER_NAME_LEN            EQU 20

ENT_ATTR                    EQU 20
ENT_CLUSTER                 EQU 21
ENT_SIZE                    EQU 23

SLIDESHOW_TICKS             EQU 250     ; ~5 seconds @ 50Hz PAL

; ------------------------------------------------------------------------------
; Main Entry Point
; ------------------------------------------------------------------------------
IMGVIEW_MAIN:
    LD      A, (STDIO_STREAM_SELECT)
    LD      (SAVED_STDIO), A
    LD      A, STREAM_OUT_VDP | STREAM_IN_KEYBOARD | STREAM_IN_SERIAL
    LD      (STDIO_STREAM_SELECT), A
    XOR     A
    LD      (STDIO_DEAD_KEY), A
    LD      (SLIDESHOW_ON), A

    CALL    RESTORE_PAGE2_BANK2

    ; Start on active SD drive (B: or C:, default C:)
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

BROWSER_RETURN:
    CALL    RESTORE_TEXT2
    CALL    RESTORE_PAGE2_BANK2
    CALL    SYNC_PAGE_START

BROWSER_DRAW_ALL:
    CALL    DRAW_BROWSER_SCREEN

; ------------------------------------------------------------------------------
; Browser Key Loop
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
    XOR     A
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
    LD      A, B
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
    LD      A, (BROWSER_PAGE_START)
    LD      C, A
    CALL    SYNC_PAGE_START
    LD      A, (BROWSER_PAGE_START)
    CP      C
    JP      NZ, BROWSER_DRAW_ALL

    LD      A, (BROWSER_OLD_SEL)
    LD      C, 0
    CALL    SET_ITEM_BLINK
    LD      A, (BROWSER_SEL)
    LD      C, 1
    CALL    SET_ITEM_BLINK
    CALL    UPDATE_SEL_SIZE
    JP      BROWSER_KEY_LOOP

.key_enter:
    LD      A, (BROWSER_COUNT)
    OR      A
    JP      Z, BROWSER_KEY_LOOP

    LD      A, (BROWSER_SEL)
    CALL    GET_ENTRY_PTR
    LD      A, (IX + ENT_ATTR)
    AND     0x10
    JR      Z, VIEW_CURRENT_IMAGE

    ; Open subdirectory
    LD      L, (IX + ENT_CLUSTER)
    LD      H, (IX + ENT_CLUSTER + 1)
    LD      DE, (SHELL_CURRENT_DIR_ADDR)
    LD      A, L
    LD      (DE), A
    INC     DE
    LD      A, H
    LD      (DE), A

    LD      A, H
    OR      L
    JR      NZ, .cd_not_root
    LD      HL, (SHELL_CANONICAL_PATH_ADDR)
    LD      (HL), '/'
    INC     HL
    LD      (HL), 0
    JP      BROWSER_RELOAD
.cd_not_root:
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
    PUSH    IX
    POP     HL
    INC     HL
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

; ------------------------------------------------------------------------------
; Image Viewer Loop (Loads selected .V99 file straight into V9938 VRAM!)
; ------------------------------------------------------------------------------
VIEW_CURRENT_IMAGE:
    CALL    LOAD_AND_SHOW_V99
    JP      C, BROWSER_RETURN       ; Invalid header or read error -> back to browser

    XOR     A
    LD      (SLIDE_TICK), A

.view_loop:
    CALL    GetC
    OR      A
    JR      Z, .chk_slide

    CP      'q'
    JP      Z, BROWSER_RETURN
    CP      'Q'
    JP      Z, BROWSER_RETURN
    CP      ESC_KEY_CODE
    JP      Z, BROWSER_RETURN
    CP      BKSP_KEY_CODE
    JP      Z, BROWSER_RETURN
    CP      's'
    JR      Z, .toggle_slide
    CP      'S'
    JR      Z, .toggle_slide
    CP      LEFT_KEY_CODE
    JR      Z, .prev_img
    CP      RIGHT_KEY_CODE
    JR      Z, .next_img
    CP      ' '
    JR      Z, .next_img
    CP      ENTER_KEY_CODE
    JR      Z, .next_img
    JR      .view_loop

.toggle_slide:
    LD      A, (SLIDESHOW_ON)
    XOR     1
    LD      (SLIDESHOW_ON), A
    XOR     A
    LD      (SLIDE_TICK), A
    JR      .view_loop

.chk_slide:
    LD      A, (SLIDESHOW_ON)
    OR      A
    JR      Z, .view_loop
    CALL    VDP_WAIT_VBLANK
    LD      A, (SLIDE_TICK)
    INC     A
    LD      (SLIDE_TICK), A
    CP      SLIDESHOW_TICKS
    JR      C, .view_loop
    XOR     A
    LD      (SLIDE_TICK), A

.next_img:
    CALL    FIND_NEXT_IMAGE
    JR      C, .view_loop           ; No other images
    JP      VIEW_CURRENT_IMAGE

.prev_img:
    CALL    FIND_PREV_IMAGE
    JR      C, .view_loop
    JP      VIEW_CURRENT_IMAGE

; Advance BROWSER_SEL to next non-directory entry (wraps around)
FIND_NEXT_IMAGE:
    LD      A, (BROWSER_COUNT)
    OR      A
    SCF
    RET     Z
    LD      B, A                    ; max tries = BROWSER_COUNT
    LD      A, (BROWSER_SEL)
.fni_lp:
    INC     A
    LD      HL, BROWSER_COUNT
    CP      (HL)
    JR      C, .fni_chk
    XOR     A
.fni_chk:
    PUSH    AF
    PUSH    BC
    CALL    GET_ENTRY_PTR
    LD      A, (IX + ENT_ATTR)
    AND     0x10
    POP     BC
    JR      Z, .fni_found
    POP     AF
    DJNZ    .fni_lp
    SCF
    RET
.fni_found:
    POP     AF
    LD      (BROWSER_SEL), A
    OR      A
    RET

; Move BROWSER_SEL to previous non-directory entry (wraps around)
FIND_PREV_IMAGE:
    LD      A, (BROWSER_COUNT)
    OR      A
    SCF
    RET     Z
    LD      B, A
    LD      A, (BROWSER_SEL)
.fpi_lp:
    OR      A
    JR      NZ, .fpi_dec
    LD      A, (BROWSER_COUNT)
.fpi_dec:
    DEC     A
    PUSH    AF
    PUSH    BC
    CALL    GET_ENTRY_PTR
    LD      A, (IX + ENT_ATTR)
    AND     0x10
    POP     BC
    JR      Z, .fpi_found
    POP     AF
    DJNZ    .fpi_lp
    SCF
    RET
.fpi_found:
    POP     AF
    LD      (BROWSER_SEL), A
    OR      A
    RET

; ------------------------------------------------------------------------------
; LOAD_AND_SHOW_V99
; Opens BROWSER_SEL directly by cluster/size, validates 38B .V99 header,
; sets V9938 mode + palette, streams pixels to VRAM with display blanked,
; then turns display ON for instant reveal!
; Output: Carry clear on success, Carry set on error
; ------------------------------------------------------------------------------
LOAD_AND_SHOW_V99:
    LD      A, (BROWSER_SEL)
    CALL    GET_ENTRY_PTR

    ; Populate FS_FILE_HANDLE directly from cached browser entry metadata
    LD      IY, FS_FILE_HANDLE
    LD      A, (SHELL_DRIVE_LETTER)
    LD      (IY + FS_FILE.DRIVE), A
    LD      A, 1
    LD      (IY + FS_FILE.OPEN), A
    XOR     A
    LD      (IY + FS_FILE.MODE), A
    LD      (IY + FS_FILE.DIRTY), A

    LD      L, (IX + ENT_CLUSTER)
    LD      H, (IX + ENT_CLUSTER + 1)
    LD      (IY + FS_FILE.START_CLUSTER), L
    LD      (IY + FS_FILE.START_CLUSTER + 1), H
    LD      (IY + FS_FILE.CURR_CLUSTER), L
    LD      (IY + FS_FILE.CURR_CLUSTER + 1), H

    LD      A, (IX + ENT_SIZE)
    LD      (IY + FS_FILE.FILE_SIZE), A
    LD      (IY + FS_FILE.BYTES_REMAINING), A
    LD      A, (IX + ENT_SIZE + 1)
    LD      (IY + FS_FILE.FILE_SIZE + 1), A
    LD      (IY + FS_FILE.BYTES_REMAINING + 1), A
    LD      A, (IX + ENT_SIZE + 2)
    LD      (IY + FS_FILE.FILE_SIZE + 2), A
    LD      (IY + FS_FILE.BYTES_REMAINING + 2), A
    LD      A, (IX + ENT_SIZE + 3)
    LD      (IY + FS_FILE.FILE_SIZE + 3), A
    LD      (IY + FS_FILE.BYTES_REMAINING + 3), A

    LD      A, (SHELL_DRIVE_LETTER)
    CALL    FAT_SELECT_MIRROR_DCB
    RET     C

    ; Read first sector of cluster into FAT_BUFFER
    LD      L, (IY + FS_FILE.START_CLUSTER)
    LD      H, (IY + FS_FILE.START_CLUSTER + 1)
    CALL    FAT_GetLBAfromCluster       ; BCDE = LBA
    LD      (IY + FS_FILE.CURR_SECTOR), E
    LD      (IY + FS_FILE.CURR_SECTOR + 1), D
    LD      (IY + FS_FILE.CURR_SECTOR + 2), C
    LD      (IY + FS_FILE.CURR_SECTOR + 3), B
    LD      A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SPC)
    LD      (IY + FS_FILE.CURR_SECTOR_IDX), A
    XOR     A
    LD      (IY + FS_FILE.SECTOR_OFFSET), A
    LD      (IY + FS_FILE.SECTOR_OFFSET + 1), A
    CALL    FAT_ReadSector
    RET     C

    ; Read 38-byte .V99 header into V99_HDR
    LD      HL, V99_HDR
    LD      BC, 38
    CALL    FS_ReadBytes
    JP      C, .v99_err_close
    LD      A, C
    CP      38
    JP      NZ, .v99_err_close

    ; Validate magic "V99\0"
    LD      A, (V99_HDR + 0)
    CP      'V'
    JP      NZ, .v99_err_close
    LD      A, (V99_HDR + 1)
    CP      '9'
    JP      NZ, .v99_err_close
    LD      A, (V99_HDR + 2)
    CP      '9'
    JP      NZ, .v99_err_close
    LD      A, (V99_HDR + 3)
    OR      A
    JP      NZ, .v99_err_close

    ; Validate mode byte (5, 7, or 8) -> A = R#0 value, DE = total 512B chunks
    LD      A, (V99_HDR + 4)
    CP      5
    JR      Z, .mode_5
    CP      7
    JR      Z, .mode_7
    CP      8
    JR      Z, .mode_8
    JP      .v99_err_close

.mode_5:
    LD      A, 0x06                     ; SCREEN 5 (G4: 256x212, 16 col)
    LD      HL, 27136
    JR      .setup_vdp
.mode_7:
    LD      A, 0x0A                     ; SCREEN 7 (G6: 512x212, 16 col)
    LD      HL, 54272
    JR      .setup_vdp
.mode_8:
    LD      A, 0x0E                     ; SCREEN 8 (G7: 256x212, 256 col)
    LD      HL, 54272

.setup_vdp:
    LD      (BYTES_LEFT), HL
    ; Blank display during VRAM upload for maximum speed & clean reveal!
    PUSH    AF
    LD      C, 1
    XOR     A                           ; R#1 = 0x00 (Display OFF)
    CALL    VDP_Write_Reg_Safe
    POP     AF

    LD      C, 0
    CALL    VDP_Write_Reg_Safe          ; R#0 = G4/G6/G7 mode
    LD      C, 2
    LD      A, 0x1F                     ; Page 0 @ 0x00000
    CALL    VDP_Write_Reg_Safe
    LD      C, 7
    LD      A, (V99_HDR + 5)            ; Border color
    CALL    VDP_Write_Reg_Safe
    LD      C, 8
    LD      A, 0x2A                     ; TP=1 (Color 0 opaque!), 64Kx4 VRAM, Sprites OFF
    CALL    VDP_Write_Reg_Safe
    LD      C, 9
    LD      A, 0x82                     ; 212 lines, 50Hz PAL RGB
    CALL    VDP_Write_Reg_Safe
    LD      C, 23
    XOR     A                           ; Vertical scroll = 0
    CALL    VDP_Write_Reg_Safe

    ; Load 32-byte custom palette for Modes 5 & 7
    LD      A, (V99_HDR + 4)
    CP      8
    JR      Z, .skip_pal
    LD      C, 16
    XOR     A
    CALL    VDP_Write_Reg_Safe
    LD      HL, V99_HDR + 6
    LD      B, 32
.pal_lp:
    LD      A, (HL)
    OUT     (VDP_PAL), A
    CALL    VDP_IO_DELAY
    INC     HL
    DJNZ    .pal_lp
.skip_pal:

    ; Set 17-bit VRAM write pointer to 0x00000 (auto-increments across 16KB banks!)
    LD      C, 14
    XOR     A
    CALL    VDP_Write_Reg_Safe
    XOR     A
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    LD      A, 0x40                     ; Write mode @ 0x0000
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY

    ; Stream image bytes from SD to VRAM in 512-byte chunks
.stream_lp:
    LD      HL, (BYTES_LEFT)
    LD      A, H
    OR      L
    JR      Z, .stream_done

    ; chunk = min(BYTES_LEFT, 512) -> BC
    LD      DE, 512
    OR      A
    SBC     HL, DE
    JR      C, .last_chunk
    LD      (BYTES_LEFT), HL
    LD      BC, 512
    JR      .read_chunk
.last_chunk:
    LD      BC, (BYTES_LEFT)
    LD      HL, 0
    LD      (BYTES_LEFT), HL

.read_chunk:
    PUSH    BC
    LD      HL, IMG_IO_BUF
    CALL    FS_ReadBytes                ; BC = actual bytes read
    POP     DE                          ; discard requested count
    JR      C, .v99_err_close
    LD      A, B
    OR      C
    JR      Z, .stream_done

    ; Pump BC bytes from IMG_IO_BUF -> VDP_DATA (display is blanked -> ~3.1us safe!)
    LD      HL, IMG_IO_BUF
.vram_pump:
    LD      A, (HL)
    OUT     (VDP_DATA), A
    CALL    VDP_IO_DELAY
    INC     HL
    DEC     BC
    LD      A, B
    OR      C
    JR      NZ, .vram_pump
    JR      .stream_lp

.stream_done:
    CALL    FS_CloseFile
    ; Turn display ON -> instant full-color reveal!
    LD      C, 1
    LD      A, 0x40
    CALL    VDP_Write_Reg_Safe
    OR      A                           ; Clear Carry (success)
    RET

.v99_err_close:
    CALL    FS_CloseFile
    SCF
    RET

; ------------------------------------------------------------------------------
; V9938 Safe 10 MHz Helpers & Text 2 Restore
; ------------------------------------------------------------------------------
VDP_IO_DELAY:
    NOP
    RET

VDP_Write_Reg_Safe:                     ; C = reg, A = value
    PUSH    AF
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    LD      A, C
    OR      0x80
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    POP     AF
    RET

VDP_WAIT_VBLANK:
    PUSH    AF
    PUSH    BC
    LD      C, 15
    LD      A, 2
    CALL    VDP_Write_Reg_Safe
.wvb0:
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
    BIT     6, A
    JR      NZ, .wvb0
.wvb1:
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
    BIT     6, A
    JR      Z, .wvb1
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg_Safe
    POP     BC
    POP     AF
    RET

RESTORE_TEXT2:
    LD      C, 23
    XOR     A
    CALL    VDP_Write_Reg_Safe
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg_Safe
    LD      C, 14
    XOR     A
    CALL    VDP_Write_Reg_Safe

    LD      A, 1
    LD      B, MMU_ROM_SELECT
    CALL    MMU_SetPage2
    CALL    0x8000                      ; VDP_T2_Init in Monitor v2 ROM Bank 1!
    CALL    RESTORE_PAGE2_BANK2
    CALL    VDP_Clear_Screen
    RET

EXIT_TO_MONITOR:
    CALL    RESTORE_PAGE2_BANK2
    CALL    VDP_Clear_Screen
    LD      HL, 0x0000
    LD      (CURSOR_IDX), HL
    LD      A, (SAVED_STDIO)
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

; ------------------------------------------------------------------------------
; SD Drive Mounting & FAT16 Directory Scanner (Dirs + .V99 files, LFN 20 chars)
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
    EX      DE, HL
    LD      A, (SHELL_DRIVE_LETTER)
    CALL    FS_OpenDir
    RET     C

.scan_loop:
    LD      A, (IX + 0)
    OR      A
    RET     Z
    CP      0xE5
    JR      Z, .skip_reset_lfn

    LD      A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    CP      0x0F
    JP      Z, .handle_lfn

    AND     0x0E
    JR      NZ, .skip_reset_lfn

    ; Skip "." entry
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

    ; Filter to .V99 files only
    LD      A, (IX + 8)
    CP      'V'
    JR      NZ, .skip_reset_lfn
    LD      A, (IX + 9)
    CP      '9'
    JR      NZ, .skip_reset_lfn
    LD      A, (IX + 10)
    CP      '9'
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
    RET     NC
    JR      .next_entry

.skip_reset_lfn:
    XOR     A
    LD      (LFN_VALID), A
.next_entry:
    CALL    FS_GetNextEntry
    RET     C
    JR      NZ, .scan_loop
    RET

.handle_lfn:
    LD      A, (IX + 0)
    BIT     6, A
    JR      Z, .lfn_extract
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
    AND     0x1F
    CP      1
    JR      Z, .lfn_seq1
    CP      2
    JR      NZ, .next_entry
    LD      DE, LFN_BUF + 13
    JR      .lfn_copy13
.lfn_seq1:
    LD      DE, LFN_BUF
.lfn_copy13:
    PUSH    IX
    POP     HL
    INC     HL
    LD      B, 5
    CALL    .copy_utf16_run
    LD      A, 3
    ADD     A, L
    LD      L, A
    JR      NC, .nc1
    INC     H
.nc1:
    LD      B, 6
    CALL    .copy_utf16_run
    INC     HL
    INC     HL
    LD      B, 2
    CALL    .copy_utf16_run
    JR      .next_entry

.copy_utf16_run:
    LD      A, (HL)
    INC     HL
    INC     HL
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

STORE_DIR_ENTRY:
    CALL    PREP_NEW_ENTRY_DE
    PUSH    DE
    LD      A, '['
    LD      (DE), A
    INC     DE
    LD      C, BROWSER_NAME_LEN - 2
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
    POP     HL
    LD      A, 0x10
    JP      FINISH_ENTRY_META

STORE_FILE_ENTRY:
    CALL    PREP_NEW_ENTRY_DE
    PUSH    DE
    LD      A, (LFN_VALID)
    OR      A
    JR      Z, .file_83
    LD      HL, LFN_BUF
    LD      BC, 0x0000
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
    LD      A, BROWSER_NAME_LEN
.file_lfn_lp:
    PUSH    AF
    LD      A, H
    CP      B
    JR      NZ, .fl_nd
    LD      A, L
    CP      C
    JR      Z, .fl_stop
.fl_nd:
    LD      A, (HL)
    OR      A
    JR      Z, .fl_stop
    LD      (DE), A
    INC     HL
    INC     DE
    POP     AF
    DEC     A
    JR      NZ, .file_lfn_lp
    JR      .file_done
.fl_stop:
    POP     AF
    JR      .file_done
.file_83:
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
    POP     HL
    XOR     A

FINISH_ENTRY_META:
    LD      DE, ENT_ATTR
    ADD     HL, DE
    LD      (HL), A
    INC     HL
    LD      A, (IX + FAT_DIR_ENTRY.START_CLUSTER)
    LD      (HL), A
    INC     HL
    LD      A, (IX + FAT_DIR_ENTRY.START_CLUSTER + 1)
    LD      (HL), A
    INC     HL
    LD      A, (IX + FAT_DIR_ENTRY.SIZE)
    LD      (HL), A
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

GET_ENTRY_PTR:
    CALL    GET_ENTRY_HL
    PUSH    HL
    POP     IX
    RET

GET_ENTRY_HL:
    LD      L, A
    LD      H, 0
    ADD     HL, HL
    ADD     HL, HL
    ADD     HL, HL
    ADD     HL, HL
    ADD     HL, HL
    LD      DE, BROWSER_LIST_BASE
    ADD     HL, DE
    RET

; ------------------------------------------------------------------------------
; Browser Screen Rendering (80-Column Framed Box-Drawing UI + Blink)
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

DRAW_BROWSER_SCREEN:
    CALL    VDP_Clear_Screen

    LD      HL, 0
    LD      DE, BOX_TOP
    CALL    PutS

    LD      HL, 80
    LD      DE, BROWSER_HDR
    CALL    PutS
    LD      A, (SHELL_DRIVE_LETTER)
    CALL    PutC
    LD      A, ':'
    CALL    PutC
    LD      DE, (SHELL_CANONICAL_PATH_ADDR)
    LD      B, 30
.hp_lp:
    LD      A, (DE)
    OR      A
    JR      Z, .hp_done
    CALL    PutC
    INC     DE
    DJNZ    .hp_lp
.hp_done:

    LD      HL, 80 + 67
    LD      DE, BROWSER_PAGE_LBL
    CALL    PutS
    LD      A, (BROWSER_PAGE_START)
    CALL    DIV_BY_54
    INC     A
    ADD     A, '0'
    CALL    PutC
    LD      A, '/'
    CALL    PutC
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

    LD      HL, 2 * 80
    LD      DE, BROWSER_HELP
    CALL    PutS

    LD      HL, 3 * 80
    LD      DE, BROWSER_GRID_TOP
    CALL    PutS

    ; Vertical walls at cols 0, 30, 54, 79 for rows 4..21
    LD      HL, 4 * 80
    LD      B, BROWSER_ROWS
.grid_v:
    PUSH    HL
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    LD      DE, 30
    ADD     HL, DE
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    LD      DE, 24
    ADD     HL, DE
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    LD      DE, 25
    ADD     HL, DE
    LD      A, CH_V
    CALL    VDP_putC_VRAM
    POP     HL
    LD      DE, 80
    ADD     HL, DE
    DJNZ    .grid_v

    LD      HL, 22 * 80
    LD      DE, BROWSER_GRID_BOT
    CALL    PutS

    LD      HL, 23 * 80
    LD      DE, VIEWER_HINT
    CALL    PutS

    LD      A, (LAST_MOUNT_ERR)
    OR      A
    JR      Z, .chk_empty
    LD      HL, 5 * 80 + 3
    LD      DE, MSG_NO_CARD
    CALL    PutS
    RET

.chk_empty:
    LD      A, (BROWSER_COUNT)
    OR      A
    JR      NZ, .draw_grid
    LD      HL, 5 * 80 + 3
    LD      DE, MSG_EMPTY_DIR
    CALL    PutS
    RET

.draw_grid:
    LD      A, (BROWSER_PAGE_START)
    LD      (DRAW_IDX), A
    XOR     A
    LD      (DRAW_SLOT), A
.g_lp:
    LD      A, (DRAW_IDX)
    LD      HL, BROWSER_COUNT
    CP      (HL)
    JR      NC, .g_done

    LD      A, (DRAW_SLOT)
    CALL    SLOT_TO_VRAM_HL
    PUSH    HL
    LD      A, (DRAW_IDX)
    CALL    GET_ENTRY_HL
    EX      DE, HL
    POP     HL
    LD      B, BROWSER_NAME_LEN
.c_lp:
    LD      A, (DE)
    CALL    VDP_putC_VRAM
    INC     DE
    INC     HL
    DJNZ    .c_lp

    LD      A, (DRAW_IDX)
    INC     A
    LD      (DRAW_IDX), A
    LD      A, (DRAW_SLOT)
    INC     A
    LD      (DRAW_SLOT), A
    CP      BROWSER_PER_PAGE
    JR      C, .g_lp

.g_done:
    LD      A, (BROWSER_SEL)
    LD      C, 1
    CALL    SET_ITEM_BLINK
    CALL    UPDATE_SEL_SIZE
    RET

UPDATE_SEL_SIZE:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL
    PUSH    IX

    LD      HL, 80 + 52
    LD      A, (BROWSER_COUNT)
    OR      A
    JP      Z, .sz_clr

    LD      DE, BROWSER_SIZE_LBL
    CALL    PutS
    PUSH    HL
    LD      A, (BROWSER_SEL)
    CALL    GET_ENTRY_PTR
    POP     HL

    LD      A, (IX + ENT_ATTR)
    AND     0x10
    JR      Z, .sz_file
    LD      DE, BROWSER_SIZE_DIR
    CALL    PutS
    JR      .sz_done

.sz_file:
    LD      A, (IX + ENT_SIZE + 1)
    LD      C, A
    AND     0x03
    OR      (IX + ENT_SIZE)
    LD      B, 0
    JR      Z, .sz_ex
    LD      B, 1
.sz_ex:
    LD      D, (IX + ENT_SIZE + 2)
    LD      E, C
    SRL     D
    RR      E
    SRL     D
    RR      E
    LD      A, E
    ADD     A, B
    LD      E, A
    JR      NC, .sz_pr
    INC     D
.sz_pr:
    PUSH    HL
    EX      DE, HL
    LD      B, 0
    LD      DE, 100
.sz_h:
    OR      A
    SBC     HL, DE
    JR      C, .sz_hd
    INC     B
    JR      .sz_h
.sz_hd:
    ADD     HL, DE
    LD      C, 0
    LD      DE, 10
.sz_t:
    OR      A
    SBC     HL, DE
    JR      C, .sz_td
    INC     C
    JR      .sz_t
.sz_td:
    ADD     HL, DE
    LD      A, L
    POP     HL
    PUSH    AF
    LD      A, B
    OR      A
    JR      NZ, .pr_h
    LD      A, ' '
    CALL    PutC
    LD      A, C
    OR      A
    JR      NZ, .pr_t
    LD      A, ' '
    CALL    PutC
    JR      .pr_u
.pr_h:
    ADD     A, '0'
    CALL    PutC
.pr_t:
    LD      A, C
    ADD     A, '0'
    CALL    PutC
.pr_u:
    POP     AF
    ADD     A, '0'
    CALL    PutC
    LD      DE, BROWSER_SIZE_KB
    CALL    PutS
    JR      .sz_done

.sz_clr:
    LD      DE, BROWSER_SIZE_CLR
    CALL    PutS
.sz_done:
    POP     IX
    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

DIV_BY_54:
    PUSH    BC
    LD      B, 0
.d54:
    CP      BROWSER_PER_PAGE
    JR      C, .d54d
    SUB     BROWSER_PER_PAGE
    INC     B
    JR      .d54
.d54d:
    LD      A, B
    POP     BC
    RET

SLOT_TO_RC:
    LD      C, 0
.strc:
    CP      BROWSER_ROWS
    JR      C, .strcd
    SUB     BROWSER_ROWS
    INC     C
    JR      .strc
.strcd:
    ADD     A, BROWSER_FIRST_ROW
    LD      B, A
    RET

SLOT_TO_VRAM_HL:
    PUSH    BC
    PUSH    DE
    CALL    SLOT_TO_RC
    LD      L, B
    LD      H, 0
    ADD     HL, HL
    ADD     HL, HL
    ADD     HL, HL
    ADD     HL, HL
    LD      D, H
    LD      E, L
    ADD     HL, HL
    ADD     HL, HL
    ADD     HL, DE                      ; HL = row * 80
    LD      A, 8
    DEC     C
    INC     C
    JR      Z, .sx_done
.sx_lp:
    ADD     A, 24
    DEC     C
    JR      NZ, .sx_lp
.sx_done:
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    POP     DE
    POP     BC
    RET

SET_ITEM_BLINK:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL
    LD      HL, BROWSER_PAGE_START
    SUB     (HL)
    CP      BROWSER_PER_PAGE
    JR      NC, .sib_exit
    PUSH    BC
    CALL    SLOT_TO_RC
    LD      L, B
    LD      H, 0
    ADD     HL, HL
    LD      D, H
    LD      E, L
    ADD     HL, HL
    ADD     HL, HL
    ADD     HL, DE                      ; row * 10
    LD      A, 1
    DEC     C
    INC     C
    JR      Z, .sib_c
.sib_cl:
    ADD     A, 3
    DEC     C
    JR      NZ, .sib_cl
.sib_c:
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    LD      DE, COLOR_TABLE_BASE_ADDR
    ADD     HL, DE
    LD      A, VRAM_WRITE_MODE
    CALL    VDP_Set_VRAM_Address
    CALL    VDP_BLINK_DELAY
    POP     BC
    LD      A, C
    OR      A
    JR      Z, .sib_off
    LD      A, 0xFF
    OUT     (VDP_DATA), A
    CALL    VDP_BLINK_DELAY
    OUT     (VDP_DATA), A
    CALL    VDP_BLINK_DELAY
    LD      A, 0xF0
    OUT     (VDP_DATA), A
    CALL    VDP_BLINK_DELAY
    JR      .sib_exit
.sib_off:
    XOR     A
    OUT     (VDP_DATA), A
    CALL    VDP_BLINK_DELAY
    OUT     (VDP_DATA), A
    CALL    VDP_BLINK_DELAY
    OUT     (VDP_DATA), A
    CALL    VDP_BLINK_DELAY
.sib_exit:
    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

VDP_BLINK_DELAY:
    PUSH    BC
    LD      B, 10
.vbd:
    DJNZ    .vbd
    POP     BC
    RET

; ------------------------------------------------------------------------------
; Strings & Variables
; ------------------------------------------------------------------------------
BOX_TOP:
    DB CH_TL
    DUP 78
    DB CH_H
    EDUP
    DB CH_TR, 0x00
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

BROWSER_HDR:        DB CH_V, " ", CH_BUL, " V9938 VIEW ", CH_V, " ", 0x00
BROWSER_PAGE_LBL:   DB CH_V, " Page ", 0x00
BROWSER_SIZE_LBL:   DB "Size: ", 0x00
BROWSER_SIZE_DIR:   DB " <DIR>  ", 0x00
BROWSER_SIZE_KB:    DB " KB  ", 0x00
BROWSER_SIZE_CLR:   DB "               ", 0x00
STR_DOTDOT:         DB "..", 0x00
BROWSER_HELP:       DB CH_V, " [Up/Dn/Lt/Rt] Select ", CH_DOT, " [ENTER] View/Open ", CH_DOT
                    DB " [B/C] Drive ", CH_DOT, " [Q/ESC] Quit        ", CH_V, 0x00
VIEWER_HINT:        DB "  Viewer: [Lt/Rt/SPACE] Prev/Next  ", CH_DOT, "  [S] Slideshow (5s)  ", CH_DOT, "  [Q/ESC] Back", 0x00
MSG_EMPTY_DIR:      DB "(No .V99 images or folders found)", 0x00
MSG_NO_CARD:        DB "Mount failed - insert SD card and press B or C", 0x00

SAVED_STDIO:        DB 0
LAST_MOUNT_ERR:     DB 0
BROWSER_COUNT:      DB 0
BROWSER_SEL:        DB 0
BROWSER_OLD_SEL:    DB 0
BROWSER_PAGE_START: DB 0
DRAW_IDX:           DB 0
DRAW_SLOT:          DB 0
LFN_VALID:          DB 0
SLIDESHOW_ON:       DB 0
SLIDE_TICK:         DB 0
BYTES_LEFT:         DW 0
LFN_BUF:            DS 28
V99_HDR:            DS 38
IMG_IO_BUF:         DS 512
