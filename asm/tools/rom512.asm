; ==============================================================================
; test_rom512.asm - Verify 512 KB SST39SF040 Upper Banks (A15..A18) on Z80!
; Maps Flash ROM Banks 2, 4, 8, 16, and 31 into MMU Page 2 (0x8000) one by one
; and prints the signature string written by ROM Programmer Cartridge v2.
;
; Run from Monitor v2 (e.g. A:test_rom512). Cleanly restores RAM Bank 2 on exit.
; Assembler: sjasmplus
; ==============================================================================

    ORG     0x4000
    JP      TEST_MAIN

    INCLUDE "../monitorv2/memoryMapv2.inc"
    INCLUDE "../jumpTable.inc"

MMU_ROM_SELECT      EQU 0x00
MMU_RAM_SELECT      EQU 0x80

PutS                EQU JT_PutS
PutS_LN             EQU JT_PutS_LN
MMU_SetPage2        EQU JT_MMU_SetPage2

TEST_MAIN:
    LD      HL, (CURSOR_IDX)
    LD      DE, MSG_HEADER
    CALL    PutS_LN
    LD      (CURSOR_IDX), HL

    LD      IX, BANK_LIST
.bank_lp:
    LD      A, (IX + 0)
    CP      0xFF
    JR      Z, .done

    ; Map Flash ROM Bank A into Page 2 (0x8000)
    LD      B, MMU_ROM_SELECT
    CALL    MMU_SetPage2

    ; Copy up to 48 bytes from 0x8000 into local RAM buffer (Page 1)
    ; so we can safely restore RAM Bank 2 before calling Monitor PutS_LN
    LD      HL, 0x8000
    LD      DE, LINE_BUF
    LD      BC, 48
    LDIR
    XOR     A
    LD      (LINE_BUF + 48), A      ; Guarantee NUL termination

    ; Restore Page 2 = RAM Bank 2 before printing
    LD      A, 2
    LD      B, MMU_RAM_SELECT
    CALL    MMU_SetPage2

    ; Check if first byte is printable ASCII ('R' from "ROM BANK ...")
    LD      A, (LINE_BUF)
    CP      0x20
    JR      C, .blank_bank
    CP      0x7F
    JR      NC, .blank_bank

    LD      HL, (CURSOR_IDX)
    LD      DE, MSG_PREFIX
    CALL    PutS
    LD      DE, LINE_BUF
    CALL    PutS_LN
    LD      (CURSOR_IDX), HL
    JR      .next_bank

.blank_bank:
    LD      HL, (CURSOR_IDX)
    LD      DE, MSG_BLANK
    CALL    PutS_LN
    LD      (CURSOR_IDX), HL

.next_bank:
    INC     IX
    JR      .bank_lp

.done:
    LD      HL, (CURSOR_IDX)
    LD      DE, MSG_DONE
    CALL    PutS_LN
    LD      (CURSOR_IDX), HL
    RET

BANK_LIST:
    DB      2, 4, 8, 16, 31, 0xFF

MSG_HEADER:
    DB      "=== SST39SF040 512 KB (A15..A18) Bank Test ===", 0
MSG_PREFIX:
    DB      "  -> ", 0
MSG_BLANK:
    DB      "  -> [EMPTY / NON-ASCII DATA]", 0
MSG_DONE:
    DB      "=== Test complete (Page 2 restored to RAM Bank 2) ===", 0

LINE_BUF:
    DS      50
