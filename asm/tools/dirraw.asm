; ==============================================================================
; dirraw.asm - Low-Level FAT16 Raw Directory Entry Inspector
; Inspects the current directory on the active SD drive (B: or C:) and dumps
; every raw 32-byte directory entry (including deleted 0xE5, LFN 0x0F, hidden,
; system, and volume entries) so hidden/orphaned entries are immediately visible.
; Usage: cd <dir>, then run: dirraw
; Links against Monitor v2 ROM Jump Table (0x3E00) via jumpTable.inc
; Assembler: sjasmplus
; ==============================================================================

    ORG     0x4000
    JP      DIRRAW_MAIN

    INCLUDE "../monitorv2/memoryMapv2.inc"
    INCLUDE "../jumpTable.inc"

PutC                        EQU JT_PutC
PutS                        EQU JT_PutS
PutS_LN                     EQU JT_PutS_LN
GetC                        EQU JT_GetC
Bin2Hex_DE                  EQU JT_Bin2Hex_DE
FAT_SELECT_MIRROR_DCB       EQU JT_FAT_SELECT_MIRROR_DCB
FS_OpenDir                  EQU JT_FS_OpenDir
FS_GetNextEntry             EQU JT_FS_GetNextEntry

; ------------------------------------------------------------------------------
; Main Entry Point
; ------------------------------------------------------------------------------
DIRRAW_MAIN:
    LD      HL, (CURSOR_IDX)

    ; Verify active drive is an SD drive (B: or C:)
    LD      A, (DRIVE_LETTER)
    CP      'B'
    JR      Z, .drv_b
    CP      'C'
    JR      Z, .drv_c
    LD      DE, STR_NOT_SD
    CALL    PutS_LN
    LD      (CURSOR_IDX), HL
    RET

.drv_b:
    LD      DE, SHELL_CURRENT_DIR_B
    LD      BC, SHELL_CANONICAL_PATH_B
    JR      .drv_ok
.drv_c:
    LD      DE, SHELL_CURRENT_DIR_C
    LD      BC, SHELL_CANONICAL_PATH_C

.drv_ok:
    LD      (DIR_CLUST_PTR), DE
    LD      (DIR_PATH_PTR), BC

    ; Print header: "Raw FAT16 Dir: C:/path"
    LD      DE, STR_HDR1
    CALL    PutS
    LD      A, (DRIVE_LETTER)
    CALL    PutC
    LD      A, ':'
    CALL    PutC
    LD      DE, (DIR_PATH_PTR)
    CALL    PutS_LN

    LD      DE, STR_COL_HDR
    CALL    PutS_LN

    ; Select mirror DCB & open current directory cluster
    LD      A, (DRIVE_LETTER)
    CALL    FAT_SELECT_MIRROR_DCB
    JP      C, .err_open

    PUSH    HL                      ; save VDP cursor
    LD      HL, (DIR_CLUST_PTR)
    LD      E, (HL)
    INC     HL
    LD      D, (HL)
    EX      DE, HL                  ; HL = current dir cluster
    LD      A, (DRIVE_LETTER)
    CALL    FS_OpenDir              ; IX = first 32-byte entry in FAT_BUFFER
    POP     HL                      ; restore VDP cursor
    JP      C, .err_open

    XOR     A
    LD      (ENTRY_NUM), A
    LD      (LINE_COUNT), A

.entry_loop:
    LD      A, (IX + 0)
    OR      A
    JP      Z, .end_of_dir          ; 0x00 = end of directory

    ; Print entry index (2 hex digits)
    LD      A, (ENTRY_NUM)
    CALL    PRINT_HEX_A
    LD      A, ' '
    CALL    PutC

    ; Print byte 0 (first byte of name / 0xE5 / LFN seq)
    LD      A, (IX + 0)
    CALL    PRINT_HEX_A
    LD      A, ' '
    CALL    PutC

    ; Print attribute byte (+11)
    LD      A, (IX + 11)
    CALL    PRINT_HEX_A
    LD      A, ' '
    CALL    PutC

    ; Print start cluster word (+26..27) as 4 hex digits
    LD      A, (IX + 27)
    CALL    PRINT_HEX_A
    LD      A, (IX + 26)
    CALL    PRINT_HEX_A
    LD      A, ' '
    CALL    PutC

    ; Print 11 raw name bytes (printable ASCII, '.' for non-printable)
    PUSH    IX
    POP     DE
    LD      B, 11
.name_lp:
    LD      A, (DE)
    CP      0x20
    JR      C, .non_print
    CP      0x7F
    JR      C, .do_print
.non_print:
    LD      A, '.'
.do_print:
    CALL    PutC
    INC     DE
    DJNZ    .name_lp

    ; Print tag based on byte 0 and attribute
    LD      A, ' '
    CALL    PutC
    LD      A, (IX + 0)
    CP      0xE5
    JR      Z, .tag_del
    LD      A, (IX + 11)
    CP      0x0F
    JR      Z, .tag_lfn
    BIT     4, A
    JR      NZ, .tag_dir
    BIT     3, A
    JR      NZ, .tag_vol
    AND     0x06                    ; Hidden (0x02) or System (0x04)
    JR      NZ, .tag_hid
    LD      DE, STR_TAG_FILE
    JR      .print_tag
.tag_del:
    LD      DE, STR_TAG_DEL
    JR      .print_tag
.tag_lfn:
    LD      DE, STR_TAG_LFN
    JR      .print_tag
.tag_dir:
    LD      DE, STR_TAG_DIR
    JR      .print_tag
.tag_vol:
    LD      DE, STR_TAG_VOL
    JR      .print_tag
.tag_hid:
    LD      DE, STR_TAG_HID
.print_tag:
    CALL    PutS_LN

    ; Increment entry counter & paginate every 18 lines
    LD      A, (ENTRY_NUM)
    INC     A
    LD      (ENTRY_NUM), A
    LD      A, (LINE_COUNT)
    INC     A
    LD      (LINE_COUNT), A
    CP      18
    JR      C, .next_ent
    XOR     A
    LD      (LINE_COUNT), A
    LD      DE, STR_MORE
    CALL    PutS_LN
.wait_more:
    CALL    GetC
    OR      A
    JR      Z, .wait_more
    CP      'q'
    JR      Z, .done_early
    CP      'Q'
    JR      Z, .done_early

.next_ent:
    CALL    FS_GetNextEntry
    JP      C, .err_open
    JP      NZ, .entry_loop

.end_of_dir:
    LD      DE, STR_END
    CALL    PutS_LN
.done_early:
    LD      (CURSOR_IDX), HL
    RET

.err_open:
    LD      DE, STR_ERR
    CALL    PutS_LN
    LD      (CURSOR_IDX), HL
    RET

; Print byte A as 2 hex digits at HL
PRINT_HEX_A:
    PUSH    AF
    PUSH    DE
    LD      DE, HEX_BUF
    CALL    Bin2Hex_DE
    XOR     A
    LD      (DE), A
    LD      DE, HEX_BUF
    CALL    PutS
    POP     DE
    POP     AF
    RET

; ------------------------------------------------------------------------------
; Strings & Variables
; ------------------------------------------------------------------------------
STR_NOT_SD:     DB "Switch to an SD drive (B: or C:) first.", 0
STR_HDR1:       DB "Raw FAT16 Dir: ", 0
STR_COL_HDR:    DB "ID B0 AT CLUS NAME(11)    TYPE", 0
STR_TAG_FILE:   DB "[FILE]", 0
STR_TAG_DIR:    DB "[DIR]", 0
STR_TAG_DEL:    DB "[DELETED 0xE5]", 0
STR_TAG_LFN:    DB "[LFN 0x0F <- BLOCKS RMDIR!]", 0
STR_TAG_HID:    DB "[HIDDEN/SYS]", 0
STR_TAG_VOL:    DB "[VOL LABEL]", 0
STR_MORE:       DB "-- More (any key, Q to quit) --", 0
STR_END:        DB "-- End of directory (0x00) --", 0
STR_ERR:        DB "Error reading directory.", 0

DIR_CLUST_PTR:  DW 0
DIR_PATH_PTR:   DW 0
ENTRY_NUM:      DB 0
LINE_COUNT:     DB 0
HEX_BUF:        DS 4
