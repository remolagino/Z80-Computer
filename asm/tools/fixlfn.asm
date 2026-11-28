; ==============================================================================
; fixlfn.asm - FAT16 Orphaned Long File Name (LFN 0x0F) Cleanup Tool
; Scans the current directory on the active SD drive (B: or C:), verifies every
; LFN (ATTR=0x0F) run against the following 8.3 entry's FAT16 checksum, and
; marks only orphaned/mismatched LFN entries as deleted (0xE5). Valid LFNs are
; left completely untouched.
; Usage: cd <dir>, then run: fixlfn
; Links against Monitor v2 ROM Jump Table (0x3E00) via jumpTable.inc
; Assembler: sjasmplus
; ==============================================================================

    ORG     0x4000
    JP      FIXLFN_MAIN

    INCLUDE "../monitorv2/memoryMapv2.inc"
    INCLUDE "../jumpTable.inc"

PutC                        EQU JT_PutC
PutS                        EQU JT_PutS
PutS_LN                     EQU JT_PutS_LN
Bin2Hex_DE                  EQU JT_Bin2Hex_DE
FAT_SELECT_MIRROR_DCB       EQU JT_FAT_SELECT_MIRROR_DCB
FAT_ReadSector              EQU JT_FAT_ReadSector
FAT_WriteSector             EQU JT_FAT_WriteSector
FS_OpenDir                  EQU JT_FS_OpenDir
FS_GetNextEntry             EQU JT_FS_GetNextEntry

MAX_PENDING                 EQU 20          ; Up to 20 LFN entries per run

; ------------------------------------------------------------------------------
; Main Entry Point
; ------------------------------------------------------------------------------
FIXLFN_MAIN:
    LD      HL, (CURSOR_IDX)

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

    ; Print banner: "Scanning C:/path..."
    LD      DE, STR_SCAN
    CALL    PutS
    LD      A, (DRIVE_LETTER)
    CALL    PutC
    LD      A, ':'
    CALL    PutC
    LD      DE, (DIR_PATH_PTR)
    CALL    PutS_LN

    ; Select mirror DCB & open current directory
    LD      A, (DRIVE_LETTER)
    CALL    FAT_SELECT_MIRROR_DCB
    JP      C, .err_io

    PUSH    HL
    LD      HL, (DIR_CLUST_PTR)
    LD      E, (HL)
    INC     HL
    LD      D, (HL)
    EX      DE, HL
    LD      A, (DRIVE_LETTER)
    CALL    FS_OpenDir
    POP     HL
    JP      C, .err_io

    XOR     A
    LD      (PEND_COUNT), A
    LD      (CLEANED_COUNT), A

.scan_loop:
    LD      A, (IX + 0)
    OR      A
    JP      Z, .at_end              ; 0x00 = end of directory

    CP      0xE5
    JR      Z, .at_deleted          ; 0xE5 = deleted entry -> any pending LFN is orphan

    LD      A, (IX + 11)
    CP      0x0F
    JR      Z, .at_lfn              ; LFN entry -> push to PENDING_LFN

    ; Normal 8.3 entry: check if any pending LFN entries precede it
    LD      A, (PEND_COUNT)
    OR      A
    JR      Z, .next_entry

    ; Compute FAT16 8.3 checksum of (IX + 0..10) -> A
    CALL    CALC_83_CHKSUM
    LD      C, A                    ; C = expected checksum

    ; Verify every pending LFN entry matches C
    LD      A, (PEND_COUNT)
    LD      B, A
    LD      DE, PEND_TABLE
.chk_pend:
    PUSH    HL                      ; preserve VDP cursor
    PUSH    DE
    EX      DE, HL
    LD      DE, 5                   ; offset +5 = stored LFN checksum
    ADD     HL, DE
    LD      A, (HL)
    POP     DE
    POP     HL
    CP      C
    JR      NZ, .orphan_found       ; Mismatch -> entire pending run is orphaned!
    LD      A, E
    ADD     A, 6
    LD      E, A
    JR      NC, .cp_nc
    INC     D
.cp_nc:
    DJNZ    .chk_pend

    ; All checksums matched -> valid LFN, keep untouched!
    XOR     A
    LD      (PEND_COUNT), A
    JR      .next_entry

.orphan_found:
    CALL    PURGE_PENDING_LFN
    JP      C, .err_io
    JR      .next_entry

.at_deleted:
    LD      A, (PEND_COUNT)
    OR      A
    JR      Z, .next_entry
    CALL    PURGE_PENDING_LFN
    JP      C, .err_io
    JR      .next_entry

.at_lfn:
    ; Append (CURR_SECTOR[4], CURR_ENTRY_IDX[1], CHKSUM[1]) to PEND_TABLE
    LD      A, (PEND_COUNT)
    CP      MAX_PENDING
    JR      NC, .next_entry         ; Guard against overflow
    ; Compute DE = PEND_TABLE + A * 6
    LD      E, A
    ADD     A, A                    ; *2
    ADD     A, E                    ; *3
    ADD     A, A                    ; *6
    LD      E, A
    LD      D, 0
    PUSH    HL
    LD      HL, PEND_TABLE
    ADD     HL, DE
    EX      DE, HL                  ; DE = slot ptr
    LD      HL, FS_CONTEXT + FS_STRUCT.CURR_SECTOR
    LD      BC, 4
    LDIR                            ; +0..+3: LBA
    LD      A, (FS_CONTEXT + FS_STRUCT.CURR_ENTRY_IDX)
    LD      (DE), A                 ; +4: entry idx (0..15)
    INC     DE
    LD      A, (IX + 13)            ; +13: LDIR_Chksum
    LD      (DE), A                 ; +5: checksum
    POP     HL

    LD      A, (PEND_COUNT)
    INC     A
    LD      (PEND_COUNT), A

.next_entry:
    CALL    FS_GetNextEntry
    JP      C, .err_io
    JP      NZ, .scan_loop

.at_end:
    ; Any pending LFN at end of directory is orphaned!
    LD      A, (PEND_COUNT)
    OR      A
    JR      Z, .print_summary
    CALL    PURGE_PENDING_LFN
    JP      C, .err_io

.print_summary:
    LD      A, (CLEANED_COUNT)
    OR      A
    JR      NZ, .some_cleaned
    LD      DE, STR_NONE
    CALL    PutS_LN
    LD      (CURSOR_IDX), HL
    RET

.some_cleaned:
    LD      DE, STR_CLEAN1
    CALL    PutS
    LD      A, (CLEANED_COUNT)
    LD      DE, HEX_BUF
    CALL    Bin2Hex_DE
    XOR     A
    LD      (DE), A
    LD      DE, HEX_BUF
    CALL    PutS
    LD      DE, STR_CLEAN2
    CALL    PutS_LN
    LD      (CURSOR_IDX), HL
    RET

.err_io:
    LD      DE, STR_ERR
    CALL    PutS_LN
    LD      (CURSOR_IDX), HL
    RET

; ------------------------------------------------------------------------------
; CALC_83_CHKSUM: Compute standard FAT16 LFN checksum of 11-byte name at (IX)
; Output: A = checksum (preserves HL, DE, BC, IX)
; ------------------------------------------------------------------------------
CALC_83_CHKSUM:
    PUSH    BC
    PUSH    HL
    PUSH    IX
    POP     HL
    XOR     A
    LD      B, 11
.c83_lp:
    RRCA
    ADD     A, (HL)
    INC     HL
    DJNZ    .c83_lp
    POP     HL
    POP     BC
    RET

; ------------------------------------------------------------------------------
; PURGE_PENDING_LFN
; Marks every entry in PEND_TABLE as 0xE5 on SD, increments CLEANED_COUNT,
; clears PEND_COUNT, and restores FS_CONTEXT's current sector into FAT_BUFFER.
; Preserves HL (VDP cursor) and IX.
; ------------------------------------------------------------------------------
PURGE_PENDING_LFN:
    PUSH    BC
    PUSH    DE
    PUSH    HL
    PUSH    IX

    LD      A, (PEND_COUNT)
    LD      B, A
    LD      IY, PEND_TABLE
.pp_lp:
    PUSH    BC
    ; Read target LBA from (IY + 0..3)
    LD      E, (IY + 0)
    LD      D, (IY + 1)
    LD      C, (IY + 2)
    LD      B, (IY + 3)
    CALL    FAT_ReadSector
    JR      C, .pp_err_pop

    ; Locate entry in FAT_BUFFER + idx * 32
    LD      A, (IY + 4)
    LD      L, A
    LD      H, 0
    ADD     HL, HL                  ; *2
    ADD     HL, HL                  ; *4
    ADD     HL, HL                  ; *8
    ADD     HL, HL                  ; *16
    ADD     HL, HL                  ; *32
    LD      DE, FAT_BUFFER
    ADD     HL, DE
    LD      (HL), 0xE5              ; Mark orphaned LFN entry deleted

    ; Write sector back to SD
    LD      E, (IY + 0)
    LD      D, (IY + 1)
    LD      C, (IY + 2)
    LD      B, (IY + 3)
    CALL    FAT_WriteSector
    JR      C, .pp_err_pop

    LD      A, (CLEANED_COUNT)
    INC     A
    LD      (CLEANED_COUNT), A

    LD      DE, 6
    ADD     IY, DE
    POP     BC
    DJNZ    .pp_lp

    XOR     A
    LD      (PEND_COUNT), A

    ; Reload FS_CONTEXT's current directory sector so FS_GetNextEntry continues cleanly
    LD      DE, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR)
    LD      BC, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 2)
    CALL    FAT_ReadSector
    JR      C, .pp_err

    OR      A                       ; Clear Carry
    POP     IX
    POP     HL
    POP     DE
    POP     BC
    RET

.pp_err_pop:
    POP     BC
.pp_err:
    SCF
    POP     IX
    POP     HL
    POP     DE
    POP     BC
    RET

; ------------------------------------------------------------------------------
; Strings & Variables
; ------------------------------------------------------------------------------
STR_NOT_SD:     DB "Switch to an SD drive (B: or C:) first.", 0
STR_SCAN:       DB "Checking LFN entries in ", 0
STR_NONE:       DB "OK - No orphaned LFN entries found.", 0
STR_CLEAN1:     DB "Fixed! Marked 0x", 0
STR_CLEAN2:     DB " orphaned LFN entries as deleted.", 0
STR_ERR:        DB "SD I/O error while cleaning directory.", 0

DIR_CLUST_PTR:  DW 0
DIR_PATH_PTR:   DW 0
PEND_COUNT:     DB 0
CLEANED_COUNT:  DB 0
HEX_BUF:        DS 4
PEND_TABLE:     DS MAX_PENDING * 6
