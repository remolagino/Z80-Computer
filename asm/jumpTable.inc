; ==============================================================================
; jumpTable.inc - Fixed ROM Jump Table Pointers for Monitor v2 (ROM Bank 0)
; Include this file in RAM applications ($4000+) to call ROM routines directly
; without duplicating library code in RAM.
; ==============================================================================
    IFNDEF __JUMP_TABLE__
    DEFINE __JUMP_TABLE__ 1

JUMP_TABLE                  EQU 0x3E00 ; Start of Monitor v2 ROM jump table

; --- STDIO / VDP / Keyboard / LineEdit ---
JT_PutC                     EQU JUMP_TABLE + 0   ; Print char in A at VDP cursor HL
JT_PutS                     EQU JUMP_TABLE + 3   ; Print NUL-terminated string (DE) at HL
JT_PutS_LN                  EQU JUMP_TABLE + 6   ; Print string (DE) + CRLF at HL
JT_GetC                     EQU JUMP_TABLE + 9   ; Non-blocking char read -> A (0 if none)
JT_VDP_Clear_Screen         EQU JUMP_TABLE + 12  ; Clear V9938 Text 2 pattern & color tables
JT_VDP_Set_VRAM_Address     EQU JUMP_TABLE + 15  ; Set VRAM addr HL, mode A (READ/WRITE)
JT_VDP_Write_Reg            EQU JUMP_TABLE + 18  ; Write V9938 reg C = value A
JT_VDP_putC_VRAM            EQU JUMP_TABLE + 21  ; Write char A at VRAM pattern offset HL
JT_VDP_Set_Blink            EQU JUMP_TABLE + 24  ; Set/clear single-char blink at HL (C=1/0)
JT_LineEdit_Init            EQU JUMP_TABLE + 27  ; Initialize line editor state
JT_LineEdit                 EQU JUMP_TABLE + 30  ; Interactive line edit at HL -> LINE_EDIT_BUFFER_ADDRESS
JT_Keyboard_GetKey          EQU JUMP_TABLE + 33  ; Poll native matrix keyboard -> A

; --- Serial SIO Channel A & B ---
JT_SendChar_A               EQU JUMP_TABLE + 36  ; Send byte A to SIO A
JT_SendChar_HL              EQU JUMP_TABLE + 39  ; Send byte (HL) to SIO A
JT_ReceiveChar_A            EQU JUMP_TABLE + 42  ; Blocking read from SIO A -> A
JT_ReceiveCharNB_A          EQU JUMP_TABLE + 45  ; Non-blocking read from SIO A -> A (0 if empty)
JT_PrintString              EQU JUMP_TABLE + 48  ; Print NUL-terminated string (HL) to SIO A
JT_SendCharB_HL             EQU JUMP_TABLE + 51  ; Send byte (HL) to SIO B
JT_SendCharB_A              EQU JUMP_TABLE + 54  ; Send byte A to SIO B
JT_ReceiveChar_B            EQU JUMP_TABLE + 57  ; Blocking read from SIO B -> A

; --- Hardware MMU (74LS670) ---
JT_MMU_SetPage1             EQU JUMP_TABLE + 60  ; Map Page 1 ($4000-$7FFF): bank A, sel B
JT_MMU_SetPage2             EQU JUMP_TABLE + 63  ; Map Page 2 ($8000-$BFFF): bank A, sel B
JT_MMU_SetPage3             EQU JUMP_TABLE + 66  ; Map Page 3 ($C000-$FFFF): bank A, sel B

; --- Strings / Hex Conversion / Math ---
JT_StringLength             EQU JUMP_TABLE + 69  ; Length of NUL-terminated string (HL) -> A
JT_SpaceRemoval             EQU JUMP_TABLE + 72  ; Advance HL past leading spaces
JT_CopyStringHL2DE          EQU JUMP_TABLE + 75  ; Copy NUL-terminated string (HL) -> (DE)
JT_CopyStringDE2HL          EQU JUMP_TABLE + 78  ; Copy NUL-terminated string (DE) -> (HL)
JT_HexWord2Bin              EQU JUMP_TABLE + 81  ; Parse 4-char hex (HL) -> DE (Z=ok)
JT_HexByte2Bin              EQU JUMP_TABLE + 84  ; Parse 2-char hex (HL) -> A (Z=ok)
JT_Bin2Hex_DE               EQU JUMP_TABLE + 87  ; Format byte A as 2 hex chars at (DE)
JT_Bin2Hex_HL               EQU JUMP_TABLE + 90  ; Format byte A as 2 hex chars at (HL)
JT_MemoryDump               EQU JUMP_TABLE + 93  ; Format 256B hex dump of (HL) into (DE)
JT_MATH_ADD_WORD_TO_DWORD   EQU JUMP_TABLE + 96  ; (DE) = (BC) + HL (32-bit + 16-bit)
JT_MATH_SUB_WORD_TO_DWORD   EQU JUMP_TABLE + 99  ; (DE) = (BC) - HL (32-bit - 16-bit)
JT_MATH_ADD_DWORD_TO_DWORD  EQU JUMP_TABLE + 102 ; (DE) = (BC) + (HL) (32-bit + 32-bit)

; --- SD Card & FAT16 Filesystem API ---
JT_FAT_MOUNT                EQU JUMP_TABLE + 105 ; Mount SD drive A ('B'/'C'), C=err
JT_FAT_SELECT_MIRROR_DCB    EQU JUMP_TABLE + 108 ; Select mirror DCB for drive A, C=err
JT_FAT_GetLBAfromCluster    EQU JUMP_TABLE + 111 ; Cluster HL -> LBA BCDE
JT_FAT_ReadSector           EQU JUMP_TABLE + 114 ; Read LBA BCDE into FAT_BUFFER, C=err
JT_FAT_WriteSector          EQU JUMP_TABLE + 117 ; Write FAT_BUFFER to LBA BCDE, C=err
JT_FS_OpenDir               EQU JUMP_TABLE + 120 ; Open dir cluster HL on drive A -> IX
JT_FS_GetNextEntry          EQU JUMP_TABLE + 123 ; Advance IX to next dir entry (Z=end, C=err)
JT_FS_followPath            EQU JUMP_TABLE + 126 ; Follow path (DE) from cluster HL -> BC, IX
JT_FS_SearchEntry           EQU JUMP_TABLE + 129 ; Search name (DE) in dir cluster HL -> IX
JT_FS_OpenFile              EQU JUMP_TABLE + 132 ; Open file (DE) from dir HL -> FS_FILE_HANDLE
JT_FS_ReadBytes             EQU JUMP_TABLE + 135 ; Read up to BC bytes into (HL) -> BC actual
JT_FS_CreateFile            EQU JUMP_TABLE + 138 ; Create/truncate file (DE) from dir HL
JT_FS_WriteBytes            EQU JUMP_TABLE + 141 ; Write BC bytes from (HL) to open file
JT_FS_CloseFile             EQU JUMP_TABLE + 144 ; Flush & close active FS_FILE_HANDLE
JT_FS_DeleteFile            EQU JUMP_TABLE + 147 ; Delete file (DE) from dir cluster HL
JT_FS_MakeDir               EQU JUMP_TABLE + 150 ; Create subdir (DE) from dir cluster HL
JT_FS_RemoveDir             EQU JUMP_TABLE + 153 ; Remove empty subdir (DE) from dir HL
JT_FATtools_FileNamePrep    EQU JUMP_TABLE + 156 ; Format 8.3 name (DE) -> 11B (HL)
JT_FATtools_CanonicalizePath EQU JUMP_TABLE + 159 ; Update canonical path (HL) with rel (DE)

; --- RTC (DS3231) & EEPROM ---
JT_RtClock_Init             EQU JUMP_TABLE + 162 ; Init DS3231 RTC (Z=ok)
JT_RtClock_GetDS3231Data    EQU JUMP_TABLE + 165 ; Read 19B DS3231 regs into (HL)
JT_RtClock_GetDateTime      EQU JUMP_TABLE + 168 ; Format DS3231 data (HL) -> string (DE)
JT_RtClock_SetTime          EQU JUMP_TABLE + 171 ; Set DS3231 time from 7B BCD (HL)
JT_EEPROM_Init              EQU JUMP_TABLE + 174 ; Init I2C EEPROM
JT_EEPROM_SequentialRead    EQU JUMP_TABLE + 177 ; Read BC bytes from EEPROM addr DE -> (HL)
JT_EEPROM_BulkWrite         EQU JUMP_TABLE + 180 ; Write BC bytes from (HL) -> EEPROM addr DE

    ENDIF
