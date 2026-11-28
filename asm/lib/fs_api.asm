; ------------------------------------------------------
; -                  fs_api.asm                        -
; -  abstraction between filesystem and shell cmd      -
; ------------------------------------------------------

    IFNDEF __FS_API__
    DEFINE __FS_API__ 1

    INCLUDE "./FAT16.asm"
    INCLUDE "./FATtools.asm"
    INCLUDE "../monitorv2/memoryMapv2.inc"

; ------------------------------------------------------
; Prepare directory reading (initialize FS_CONTEXT pointers)
; * Drive Letter in A
; * HL = starting cluster of the directory (0x0000 for root)
; * Return: IX positioned at start of FAT_BUFFER
; * Carry set if error
; ------------------------------------------------------
FS_OpenDir:
    CALL FAT_SELECT_MIRROR_DCB
    RET C

    PUSH BC
    PUSH DE
    PUSH HL
    LD (FS_CONTEXT + FS_STRUCT.DRIVE), A
    LD (FS_CONTEXT + FS_STRUCT.DIR_CLUSTER), HL
    LD (FS_CONTEXT + FS_STRUCT.CURR_CLUSTER), HL
; check if root dir
    LD A, H
    OR L
    JP NZ, .notRootDir
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.ROOT_DIR_SIZE)
    JP .setSectorIdx
.notRootDir:
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SPC)
.setSectorIdx:
    LD (FS_CONTEXT + FS_STRUCT.CURR_SECTOR_IDX), A

    CALL FAT_GetLBAfromCluster
    LD A, E
    LD (FS_CONTEXT + FS_STRUCT.CURR_SECTOR), A
    LD A, D
    LD (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 1), A
    LD A, C
    LD (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 2), A
    LD A, B
    LD (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 3), A

    CALL FAT_ReadSector
    JP C, .error

    LD A, 0x00
    LD (FS_CONTEXT + FS_STRUCT.CURR_ENTRY_IDX), A
    LD IX, FAT_BUFFER

    OR A
    POP HL
    POP DE
    POP BC
    RET
.error:
    SCF
    POP HL
    POP DE
    POP BC
    RET


; ------------------------------------------------------
; Follow the provided path and return the cluster of the end of the path
; * path in (DE) (note: '/' separators are replaced with 0x00 in-place)
; * start from cluster HL
; * Result in BC (start cluster of target dir or file)
; * IX positioned at last element's FAT_DIR_ENTRY in FAT_BUFFER
; * Carry flag set if error (BC = token that failed)
; ------------------------------------------------------
FS_followPath:
    PUSH DE
    PUSH HL
    LD IX, FS_VIRTUAL_ROOT_DIR
    LD A, (DE)
    CP '/' ; if path starts with / then root
    JP NZ, .followLoop
    LD HL, 0x0000
    INC DE
    LD A, (DE)
    CP 0x00
    JP NZ, .followLoop
    ; special treatment for root dir
    LD BC, 0x0000
    OR A
    POP HL
    POP DE
    RET
.followLoop:
    CALL FATtools_getPathElement
    JP C, .error
    CP 0x00
    JP Z, .endPath
    PUSH DE
    LD DE, BC
    CALL FS_SearchEntry
    POP DE
    JP C, .error
    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    AND 0x10
    CP 0x10
    JP NZ, .isItLast
    LD L, (IX + FAT_DIR_ENTRY.START_CLUSTER)
    LD H, (IX + FAT_DIR_ENTRY.START_CLUSTER + 1)
    JP .followLoop
.endPath:
    LD B, H
    LD C, L
    OR A
    POP HL
    POP DE
    RET
.isItLast:
    ; Target is a file: verify there are no trailing path elements
    LD A, (DE)
    CP 0x00
    JP NZ, .error
    LD C, (IX + FAT_DIR_ENTRY.START_CLUSTER)
    LD B, (IX + FAT_DIR_ENTRY.START_CLUSTER + 1)
    OR A
    POP HL
    POP DE
    RET
.error:
    SCF
    POP HL
    POP DE
    LD D, B
    LD E, C
    RET


; ------------------------------------------------------
; Search in a directory for the name provided and return the dir entry
; * Entry: folder cluster in HL
; * Entry: dir/file name in (DE), null-terminated string
; * Result: IX pointing to the dir entry in FAT_BUFFER
; * Carry set if name not found
; ------------------------------------------------------
FS_SearchEntry:
    PUSH BC
    PUSH DE
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER)
    CALL FS_OpenDir
    JP C, .error
    PUSH HL
    LD HL, FS_FILENAME_PREP
    CALL FATtools_FileNamePrep
    EX DE, HL
    POP HL
    JP C, .error
.entryLoop:
    PUSH DE
    PUSH IX
    POP HL
    LD A, (IX)
    CP 0x00 ; end of directory table: stop immediately
    JP Z, .notFoundPop
    CP 0xE5 ; deleted entry
    JP Z, .nextEntry
    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    CP 0x0F ; LFN entry
    JP Z, .nextEntry
    LD B, 11
.nameLoop:
    LD A, (DE)
    CP (HL)
    JP NZ, .nextEntry
    INC HL
    INC DE
    DJNZ .nameLoop
; name Match
    POP DE
    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    OR A
    POP DE
    POP BC
    RET
.nextEntry:
    POP DE
    CALL FS_GetNextEntry
    JP C, .error
    JP NZ, .entryLoop
    SCF
    LD A, 0xAA
    POP DE
    POP BC
    RET
.notFoundPop:
    POP DE
    SCF
    LD A, 0xAA
    POP DE
    POP BC
    RET
.error:
    POP DE
    POP BC
    RET


; ------------------------------------------------------
; Advance to next directory entry in IX
; * Set Carry if error
; * Z flag set if no more entries / end of chain
; ------------------------------------------------------
FS_GetNextEntry:
    PUSH HL
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_ENTRY_IDX)
    INC A
    CP 16
    JP Z, .nextSector
    LD (FS_CONTEXT + FS_STRUCT.CURR_ENTRY_IDX), A
    ; IX = Idx*32 + FAT_BUFFER
    ADD A ; *2
    ADD A ; *4
    ADD A ; *8
    ADD A ; *16
    ADD A ; *32
    LD L, A
    LD A, 0x00
    ADC A, A
    LD H, A
    LD BC, FAT_BUFFER
    ADD HL, BC
    PUSH HL
    POP IX
    POP HL
    LD A, (IX) ; set Z flag if 0x00 (no more entries)
    OR A
    RET
.nextSector:
    LD A, 0x00
    LD (FS_CONTEXT + FS_STRUCT.CURR_ENTRY_IDX), A
    LD IX, FAT_BUFFER
    CALL FS_ReadNextSector
    JP C, .exit
    CP 0xFF ; Z set if end of chain
    JP Z, .exit
    LD A, (FAT_BUFFER)
    OR A ; set Z flag if no more entries
.exit:
    POP HL
    RET


; ------------------------------------------------------
; Load the next sector in a directory cluster chain into FAT_BUFFER
; * Return: Carry set if error
; * Return: A = 0xFF (Carry clear) if end of chain reached
; ------------------------------------------------------
FS_ReadNextSector:
    PUSH BC
    PUSH DE
    PUSH HL
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR_IDX)
    DEC A
    JP Z, .nextCluster
    LD (FS_CONTEXT + FS_STRUCT.CURR_SECTOR_IDX), A
    ; next LBA = CURR_SECTOR + 1
    LD DE, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR)
    LD BC, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 2)
    LD HL, 0x0001
    ADD HL, DE
    LD (FS_CONTEXT + FS_STRUCT.CURR_SECTOR), HL
    LD HL, 0x0000
    ADC HL, BC
    LD (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 2), HL
    LD B, H
    LD C, L
    LD DE, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR)
    JP .getSectorData
.nextCluster:
    LD BC, (FS_CONTEXT + FS_STRUCT.CURR_CLUSTER)
    CALL FAT_GetNextCluster
    JP C, .error
    CP 0xFF
    JP Z, .endOfChain
    LD (FS_CONTEXT + FS_STRUCT.CURR_CLUSTER), DE
    EX DE, HL
    CALL FAT_GetLBAfromCluster
    LD (FS_CONTEXT + FS_STRUCT.CURR_SECTOR), DE
    LD (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 2), BC
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SPC)
    LD (FS_CONTEXT + FS_STRUCT.CURR_SECTOR_IDX), A
.getSectorData:
    CALL FAT_ReadSector
    JP C, .error
    LD A, 0x00
    OR A ; clear carry
    POP HL
    POP DE
    POP BC
    RET
.endOfChain:
    LD A, 0xFF
    OR A ; clear carry, keep A = 0xFF for FS_GetNextEntry
    POP HL
    POP DE
    POP BC
    RET
.error:
    SCF
    POP HL
    POP DE
    POP BC
    RET


; ======================================================
; Streaming File Read/Write API (FS_FILE_HANDLE in Slot 3)
; ======================================================

FS_DEFAULT_TIME EQU 0x6000  ; 12:00:00
FS_DEFAULT_DATE EQU 0x5D7B  ; 2026-11-27

; ------------------------------------------------------
; FS_OpenFile
; Opens an existing file for streaming read into FS_FILE_HANDLE.
; * Mirror DCB must already be selected & mounted.
; * Input:  HL = starting directory cluster (0x0000 for root)
;           DE = null-terminated path string (mutable workspace copy)
; * Output: Carry clear on success, HL = FS_FILE_HANDLE
;           Carry set on error, A = error code (0xA1=not found, 0xA2=is dir)
; ------------------------------------------------------
FS_OpenFile:
    PUSH BC
    PUSH DE
    PUSH IX
    PUSH IY

    CALL FS_followPath
    LD A, 0xA1 ; Not found
    JP C, .error

    ; Reject directories (attribute bit 4 = 0x10)
    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    AND 0x10
    LD A, 0xA2 ; Is a directory
    JP NZ, .error

    ; Populate FS_FILE_HANDLE
    LD IY, FS_FILE_HANDLE
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER)
    LD (IY + FS_FILE.DRIVE), A
    LD A, 0x01
    LD (IY + FS_FILE.OPEN), A
    XOR A
    LD (IY + FS_FILE.MODE), A  ; 0 = read mode
    LD (IY + FS_FILE.DIRTY), A ; 0 = clean

    ; Start & current cluster
    LD L, (IX + FAT_DIR_ENTRY.START_CLUSTER)
    LD H, (IX + FAT_DIR_ENTRY.START_CLUSTER + 1)
    LD (IY + FS_FILE.START_CLUSTER), L
    LD (IY + FS_FILE.START_CLUSTER + 1), H
    LD (IY + FS_FILE.CURR_CLUSTER), L
    LD (IY + FS_FILE.CURR_CLUSTER + 1), H

    ; Copy 32-bit FILE_SIZE and BYTES_REMAINING
    LD A, (IX + FAT_DIR_ENTRY.SIZE)
    LD (IY + FS_FILE.FILE_SIZE), A
    LD (IY + FS_FILE.BYTES_REMAINING), A
    LD A, (IX + FAT_DIR_ENTRY.SIZE + 1)
    LD (IY + FS_FILE.FILE_SIZE + 1), A
    LD (IY + FS_FILE.BYTES_REMAINING + 1), A
    LD A, (IX + FAT_DIR_ENTRY.SIZE + 2)
    LD (IY + FS_FILE.FILE_SIZE + 2), A
    LD (IY + FS_FILE.BYTES_REMAINING + 2), A
    LD A, (IX + FAT_DIR_ENTRY.SIZE + 3)
    LD (IY + FS_FILE.FILE_SIZE + 3), A
    LD (IY + FS_FILE.BYTES_REMAINING + 3), A

    ; Save directory entry location (for Phase 2 write/close)
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR)
    LD (IY + FS_FILE.DIR_SECTOR), A
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 1)
    LD (IY + FS_FILE.DIR_SECTOR + 1), A
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 2)
    LD (IY + FS_FILE.DIR_SECTOR + 2), A
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 3)
    LD (IY + FS_FILE.DIR_SECTOR + 3), A
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_ENTRY_IDX)
    LD (IY + FS_FILE.DIR_ENTRY_IDX), A

    ; Reset sector offset & cluster sector counter
    XOR A
    LD (IY + FS_FILE.SECTOR_OFFSET), A
    LD (IY + FS_FILE.SECTOR_OFFSET + 1), A
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SPC)
    LD (IY + FS_FILE.CURR_SECTOR_IDX), A

    ; Check if 0-byte file (no sector read needed)
    LD A, (IY + FS_FILE.FILE_SIZE)
    OR (IY + FS_FILE.FILE_SIZE + 1)
    OR (IY + FS_FILE.FILE_SIZE + 2)
    OR (IY + FS_FILE.FILE_SIZE + 3)
    JP Z, .openOk

    ; Preload first sector of file into FAT_BUFFER
    ; HL already holds START_CLUSTER
    CALL FAT_GetLBAfromCluster
    LD (IY + FS_FILE.CURR_SECTOR), E
    LD (IY + FS_FILE.CURR_SECTOR + 1), D
    LD (IY + FS_FILE.CURR_SECTOR + 2), C
    LD (IY + FS_FILE.CURR_SECTOR + 3), B
    CALL FAT_ReadSector
    JP C, .readError

.openOk:
    LD HL, FS_FILE_HANDLE
    XOR A ; A = 0, Carry clear
    POP IY
    POP IX
    POP DE
    POP BC
    RET
.readError:
    XOR A
    LD (FS_FILE_HANDLE + FS_FILE.OPEN), A
    LD A, 0xA3 ; Disk read error
.error:
    SCF
    POP IY
    POP IX
    POP DE
    POP BC
    RET


; ------------------------------------------------------
; FS_CloseFile
; Closes the active file handle.
; If open in write mode, flushes any dirty sector in FAT_BUFFER
; and updates START_CLUSTER and SIZE in the directory entry on disk.
; * Output: Carry clear on success, Carry set on disk error
; ------------------------------------------------------
FS_CloseFile:
    PUSH BC
    PUSH DE
    PUSH HL
    PUSH IX
    PUSH IY

    LD IY, FS_FILE_HANDLE
    LD A, (IY + FS_FILE.OPEN)
    OR A
    JP Z, .closeOk

    LD A, (IY + FS_FILE.MODE)
    OR A
    JP Z, .clearFlags ; Read mode: nothing to flush

    IFNDEF FAT_READ_ONLY
    ; Write mode: flush dirty FAT_BUFFER if needed
    LD A, (IY + FS_FILE.DIRTY)
    OR A
    JR Z, .updateDirEntry

    LD E, (IY + FS_FILE.CURR_SECTOR)
    LD D, (IY + FS_FILE.CURR_SECTOR + 1)
    LD C, (IY + FS_FILE.CURR_SECTOR + 2)
    LD B, (IY + FS_FILE.CURR_SECTOR + 3)
    CALL FAT_WriteSector
    JP C, .closeErr

.updateDirEntry:
    ; Read directory sector into FAT_BUFFER
    LD E, (IY + FS_FILE.DIR_SECTOR)
    LD D, (IY + FS_FILE.DIR_SECTOR + 1)
    LD C, (IY + FS_FILE.DIR_SECTOR + 2)
    LD B, (IY + FS_FILE.DIR_SECTOR + 3)
    CALL FAT_ReadSector
    JP C, .closeErr

    ; Compute IX = FAT_BUFFER + (DIR_ENTRY_IDX * 32)
    LD A, (IY + FS_FILE.DIR_ENTRY_IDX)
    ADD A ; *2
    ADD A ; *4
    ADD A ; *8
    ADD A ; *16
    ADD A ; *32
    LD L, A
    LD A, 0x00
    ADC A, A
    LD H, A
    LD DE, FAT_BUFFER
    ADD HL, DE
    PUSH HL
    POP IX

    ; Update START_CLUSTER and 32-bit SIZE in directory entry
    LD A, (IY + FS_FILE.START_CLUSTER)
    LD (IX + FAT_DIR_ENTRY.START_CLUSTER), A
    LD A, (IY + FS_FILE.START_CLUSTER + 1)
    LD (IX + FAT_DIR_ENTRY.START_CLUSTER + 1), A
    LD A, (IY + FS_FILE.FILE_SIZE)
    LD (IX + FAT_DIR_ENTRY.SIZE), A
    LD A, (IY + FS_FILE.FILE_SIZE + 1)
    LD (IX + FAT_DIR_ENTRY.SIZE + 1), A
    LD A, (IY + FS_FILE.FILE_SIZE + 2)
    LD (IX + FAT_DIR_ENTRY.SIZE + 2), A
    LD A, (IY + FS_FILE.FILE_SIZE + 3)
    LD (IX + FAT_DIR_ENTRY.SIZE + 3), A

    ; Write directory sector back to disk
    LD E, (IY + FS_FILE.DIR_SECTOR)
    LD D, (IY + FS_FILE.DIR_SECTOR + 1)
    LD C, (IY + FS_FILE.DIR_SECTOR + 2)
    LD B, (IY + FS_FILE.DIR_SECTOR + 3)
    CALL FAT_WriteSector
    JP C, .closeErr
    ENDIF ; FAT_READ_ONLY

.clearFlags:
    XOR A
    LD (IY + FS_FILE.OPEN), A
    LD (IY + FS_FILE.MODE), A
    LD (IY + FS_FILE.DIRTY), A
.closeOk:
    XOR A ; Carry clear
    POP IY
    POP IX
    POP HL
    POP DE
    POP BC
    RET
.closeErr:
    XOR A
    LD (IY + FS_FILE.OPEN), A
    LD (IY + FS_FILE.MODE), A
    LD (IY + FS_FILE.DIRTY), A
    SCF
    POP IY
    POP IX
    POP HL
    POP DE
    POP BC
    RET


; ------------------------------------------------------
; FS_FileNextSector (internal helper)
; Advances FS_FILE_HANDLE to the next sector (or next cluster via FAT_TABLE_BUFFER)
; and loads it into FAT_BUFFER.
; * Output: Carry clear & A = 0x00 on success
;           Carry clear & A = 0xFF if unexpected End-of-Chain
;           Carry set on disk error
; ------------------------------------------------------
FS_FileNextSector:
    PUSH BC
    PUSH DE
    PUSH HL
    PUSH IY

    LD IY, FS_FILE_HANDLE
    LD A, (IY + FS_FILE.CURR_SECTOR_IDX)
    DEC A
    JP Z, .nextCluster
    LD (IY + FS_FILE.CURR_SECTOR_IDX), A

    ; Increment 32-bit CURR_SECTOR by 1
    LD E, (IY + FS_FILE.CURR_SECTOR)
    LD D, (IY + FS_FILE.CURR_SECTOR + 1)
    LD C, (IY + FS_FILE.CURR_SECTOR + 2)
    LD B, (IY + FS_FILE.CURR_SECTOR + 3)
    LD HL, 0x0001
    ADD HL, DE
    LD (IY + FS_FILE.CURR_SECTOR), L
    LD (IY + FS_FILE.CURR_SECTOR + 1), H
    EX DE, HL
    LD HL, 0x0000
    ADC HL, BC
    LD (IY + FS_FILE.CURR_SECTOR + 2), L
    LD (IY + FS_FILE.CURR_SECTOR + 3), H
    LD B, H
    LD C, L
    JP .loadSector

.nextCluster:
    LD C, (IY + FS_FILE.CURR_CLUSTER)
    LD B, (IY + FS_FILE.CURR_CLUSTER + 1)
    CALL FAT_GetNextCluster ; reads into FAT_TABLE_BUFFER
    JP C, .error
    CP 0xFF
    JP Z, .endOfChain
    LD (IY + FS_FILE.CURR_CLUSTER), E
    LD (IY + FS_FILE.CURR_CLUSTER + 1), D
    EX DE, HL
    CALL FAT_GetLBAfromCluster
    LD (IY + FS_FILE.CURR_SECTOR), E
    LD (IY + FS_FILE.CURR_SECTOR + 1), D
    LD (IY + FS_FILE.CURR_SECTOR + 2), C
    LD (IY + FS_FILE.CURR_SECTOR + 3), B
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SPC)
    LD (IY + FS_FILE.CURR_SECTOR_IDX), A

.loadSector:
    CALL FAT_ReadSector
    JP C, .error
    XOR A
    LD (IY + FS_FILE.SECTOR_OFFSET), A
    LD (IY + FS_FILE.SECTOR_OFFSET + 1), A
    POP IY
    POP HL
    POP DE
    POP BC
    RET
.endOfChain:
    LD A, 0xFF
    OR A ; clear carry
    POP IY
    POP HL
    POP DE
    POP BC
    RET
.error:
    SCF
    POP IY
    POP HL
    POP DE
    POP BC
    RET


; ------------------------------------------------------
; FS_ReadBytes
; Streams up to BC bytes from open FS_FILE_HANDLE into (HL).
; * Input:  HL = destination RAM address
;           BC = requested byte count
; * Output: BC = actual bytes read (0 on EOF)
;           HL = updated destination RAM address
;           Z flag set if EOF (BC == 0), NZ if BC > 0
;           Carry set on error
; ------------------------------------------------------
FS_ReadBytes:
    PUSH DE
    PUSH IY

    LD IY, FS_FILE_HANDLE
    LD A, (IY + FS_FILE.OPEN)
    OR A
    LD A, 0xA4 ; File not open
    JP Z, .error

    LD (FS_RD_DEST), HL
    LD (FS_RD_REQ), BC
    LD HL, 0x0000
    LD (FS_RD_TOTAL), HL

.readLoop:
    ; 1. Stop if requested count reached 0
    LD HL, (FS_RD_REQ)
    LD A, H
    OR L
    JP Z, .done

    ; 2. Stop if BYTES_REMAINING == 0 (EOF)
    LD A, (IY + FS_FILE.BYTES_REMAINING)
    OR (IY + FS_FILE.BYTES_REMAINING + 1)
    OR (IY + FS_FILE.BYTES_REMAINING + 2)
    OR (IY + FS_FILE.BYTES_REMAINING + 3)
    JP Z, .done

    ; 3. If SECTOR_OFFSET >= 512 (0x0200), load next sector
    LD A, (IY + FS_FILE.SECTOR_OFFSET + 1)
    CP 0x02
    JP C, .sectorReady
    CALL FS_FileNextSector
    JP C, .error
    CP 0xFF
    JP Z, .done ; unexpected EOC

.sectorReady:
    ; 4. Compute avail_in_sector = 512 - SECTOR_OFFSET -> DE
    LD E, (IY + FS_FILE.SECTOR_OFFSET)
    LD D, (IY + FS_FILE.SECTOR_OFFSET + 1)
    LD HL, 0x0200
    OR A
    SBC HL, DE
    EX DE, HL ; DE = avail_in_sector (1..512)

    ; 5. chunk = min(FS_RD_REQ, avail_in_sector) -> HL
    LD HL, (FS_RD_REQ)
    OR A
    SBC HL, DE
    JR C, .useReq ; FS_RD_REQ < avail_in_sector
    ; avail_in_sector <= FS_RD_REQ
    LD H, D
    LD L, E
    JR .clampFileRem
.useReq:
    LD HL, (FS_RD_REQ)

.clampFileRem:
    ; 6. If BYTES_REMAINING high word == 0, clamp chunk to BYTES_REMAINING low word
    LD A, (IY + FS_FILE.BYTES_REMAINING + 2)
    OR (IY + FS_FILE.BYTES_REMAINING + 3)
    JR NZ, .chunkReady ; >= 65536 bytes remaining, no clamp needed
    LD E, (IY + FS_FILE.BYTES_REMAINING)
    LD D, (IY + FS_FILE.BYTES_REMAINING + 1)
    PUSH HL
    OR A
    SBC HL, DE
    POP HL
    JR C, .chunkReady ; chunk < rem_low
    LD H, D
    LD L, E

.chunkReady:
    LD (FS_RD_CHUNK), HL
    LD A, H
    OR L
    JP Z, .done

    ; 7. LDIR copy from FAT_BUFFER + SECTOR_OFFSET to (FS_RD_DEST)
    LD B, H
    LD C, L ; BC = chunk
    LD L, (IY + FS_FILE.SECTOR_OFFSET)
    LD H, (IY + FS_FILE.SECTOR_OFFSET + 1)
    LD DE, FAT_BUFFER
    ADD HL, DE ; HL = source in FAT_BUFFER
    LD DE, (FS_RD_DEST) ; DE = destination in RAM
    LDIR
    LD (FS_RD_DEST), DE

    ; 8. Update SECTOR_OFFSET += chunk
    LD DE, (FS_RD_CHUNK)
    LD L, (IY + FS_FILE.SECTOR_OFFSET)
    LD H, (IY + FS_FILE.SECTOR_OFFSET + 1)
    ADD HL, DE
    LD (IY + FS_FILE.SECTOR_OFFSET), L
    LD (IY + FS_FILE.SECTOR_OFFSET + 1), H

    ; 9. Update FS_RD_REQ -= chunk
    LD HL, (FS_RD_REQ)
    OR A
    SBC HL, DE
    LD (FS_RD_REQ), HL

    ; 10. Update FS_RD_TOTAL += chunk
    LD HL, (FS_RD_TOTAL)
    ADD HL, DE
    LD (FS_RD_TOTAL), HL

    ; 11. Update BYTES_REMAINING -= chunk
    EX DE, HL ; HL = chunk
    LD BC, FS_FILE_HANDLE + FS_FILE.BYTES_REMAINING
    LD DE, FS_FILE_HANDLE + FS_FILE.BYTES_REMAINING
    CALL MATH_SUB_WORD_TO_DWORD

    JP .readLoop

.done:
    LD BC, (FS_RD_TOTAL)
    LD HL, (FS_RD_DEST)
    LD A, B
    OR C ; clears Carry; Z=1 if EOF (0 bytes), Z=0 if bytes read
    POP IY
    POP DE
    RET
.error:
    SCF
    POP IY
    POP DE
    RET


    IFNDEF MONITOR_ROM_COMPACT
; ------------------------------------------------------
; FS_LoadFile (convenience wrapper)
; Opens file, reads up to BC bytes into (HL), and closes file.
; * Input:  IX = starting directory cluster
;           DE = null-terminated path string (mutable workspace copy)
;           HL = destination RAM address
;           BC = max bytes to read
; * Output: BC = actual bytes loaded
;           Carry clear on success, Carry set on error
; ------------------------------------------------------
FS_LoadFile:
    PUSH HL ; save dest
    PUSH BC ; save max bytes
    PUSH IX
    POP HL ; HL = starting dir cluster
    CALL FS_OpenFile
    POP BC ; restore max bytes
    POP HL ; restore dest
    RET C
    CALL FS_ReadBytes
    PUSH AF
    CALL FS_CloseFile
    POP AF
    RET
    ENDIF ; MONITOR_ROM_COMPACT


    IFNDEF FAT_READ_ONLY
; ======================================================
; Phase 2: File Write, Delete & Directory Management API
; ======================================================

; ------------------------------------------------------
; FS_InitDirEntry (internal helper)
; Populates a 32-byte FAT_DIR_ENTRY at (IX).
; * Input:  IX = target entry pointer inside FAT_BUFFER
;           HL = pointer to 11-byte formatted 8.3 name
;           A  = file attribute (0x20 = archive/file, 0x10 = dir)
;           DE = START_CLUSTER (0x0000 for new file)
; ------------------------------------------------------
FS_InitDirEntry:
    PUSH BC
    PUSH DE
    PUSH HL
    PUSH AF ; save attribute

    ; Copy 11-byte name to (IX + 0..10)
    PUSH IX
    POP DE
    LD BC, 11
    LDIR

    POP AF
    LD (IX + FAT_DIR_ENTRY.ATTRIBUTE), A
    XOR A
    LD (IX + FAT_DIR_ENTRY.RESERVED), A
    LD (IX + FAT_DIR_ENTRY.CREATION), A
    LD (IX + FAT_DIR_ENTRY.RESERVED2), A
    LD (IX + FAT_DIR_ENTRY.RESERVED2 + 1), A
    LD (IX + FAT_DIR_ENTRY.SIZE), A
    LD (IX + FAT_DIR_ENTRY.SIZE + 1), A
    LD (IX + FAT_DIR_ENTRY.SIZE + 2), A
    LD (IX + FAT_DIR_ENTRY.SIZE + 3), A

    ; Fixed default timestamps
    LD A, LOW FS_DEFAULT_TIME
    LD (IX + FAT_DIR_ENTRY.CREA_TIME), A
    LD (IX + FAT_DIR_ENTRY.LAST_MODIF_TIME), A
    LD A, HIGH FS_DEFAULT_TIME
    LD (IX + FAT_DIR_ENTRY.CREA_TIME + 1), A
    LD (IX + FAT_DIR_ENTRY.LAST_MODIF_TIME + 1), A

    LD A, LOW FS_DEFAULT_DATE
    LD (IX + FAT_DIR_ENTRY.CREA_DATE), A
    LD (IX + FAT_DIR_ENTRY.LAST_ACCESS), A
    LD (IX + FAT_DIR_ENTRY.LAST_MODIF_DATE), A
    LD A, HIGH FS_DEFAULT_DATE
    LD (IX + FAT_DIR_ENTRY.CREA_DATE + 1), A
    LD (IX + FAT_DIR_ENTRY.LAST_ACCESS + 1), A
    LD (IX + FAT_DIR_ENTRY.LAST_MODIF_DATE + 1), A

    POP HL
    POP DE
    LD (IX + FAT_DIR_ENTRY.START_CLUSTER), E
    LD (IX + FAT_DIR_ENTRY.START_CLUSTER + 1), D
    POP BC
    RET


; ------------------------------------------------------
; FS_SplitParentAndName (internal helper)
; Splits a mutable path in (DE) into parent directory cluster and leaf name,
; and formats the leaf name into FS_FILENAME_PREP (11-byte 8.3).
; * Input:  HL = current directory cluster
;           DE = mutable null-terminated path string
; * Output: (FS_TMP_PARENT_CLUST) = parent dir cluster
;           (FS_TMP_LEAF_PTR)     = pointer to leaf name string
;           FS_FILENAME_PREP      = 11-byte formatted 8.3 name
;           Carry clear on success, Carry set on error
; ------------------------------------------------------
FS_SplitParentAndName:
    PUSH BC
    PUSH DE
    PUSH HL
    PUSH IX

    LD (FS_TMP_PARENT_CLUST), HL ; default parent = current dir
    ; Find last '/' in DE -> store pointer in BC (0x0000 if none)
    LD BC, 0x0000
    PUSH DE
.scanSlash:
    LD A, (DE)
    OR A
    JR Z, .scanDone
    CP '/'
    JR NZ, .notSlash
    LD B, D
    LD C, E
.notSlash:
    INC DE
    JR .scanSlash
.scanDone:
    POP DE ; DE = start of path

    ; Check if any '/' was found
    LD A, B
    OR C
    JR Z, .noSlash

    ; Check if last '/' is at start of path (DE == BC, e.g. "/FILE.TXT")
    LD A, B
    CP D
    JR NZ, .hasParentPath
    LD A, C
    CP E
    JR NZ, .hasParentPath

    ; Path starts with single '/' -> parent is root (0x0000)
    LD HL, 0x0000
    LD (FS_TMP_PARENT_CLUST), HL
    INC DE
    LD (FS_TMP_LEAF_PTR), DE
    JR .validateLeaf

.hasParentPath:
    ; Terminate parent string at last '/'
    XOR A
    LD (BC), A
    INC BC
    LD (FS_TMP_LEAF_PTR), BC

    ; Resolve parent path starting from HL (current dir cluster)
    CALL FS_followPath
    LD A, 0xA1 ; Parent not found
    JP C, .error

    ; Ensure parent is a directory
    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    AND 0x10
    LD A, 0xA2 ; Parent is not a directory
    JP Z, .error

    LD (FS_TMP_PARENT_CLUST), BC
    JR .validateLeaf

.noSlash:
    LD (FS_TMP_LEAF_PTR), DE

.validateLeaf:
    LD DE, (FS_TMP_LEAF_PTR)
    LD A, (DE)
    OR A
    LD A, 0xA8 ; Empty / invalid name
    JP Z, .error

    ; Reject "." and ".."
    CP '.'
    JR NZ, .prepName
    INC DE
    LD A, (DE)
    OR A
    LD A, 0xA8
    JP Z, .error
    CP '.'
    JR NZ, .prepNameRestore
    INC DE
    LD A, (DE)
    OR A
    LD A, 0xA8
    JP Z, .error
.prepNameRestore:
    LD DE, (FS_TMP_LEAF_PTR)

.prepName:
    LD HL, FS_FILENAME_PREP
    CALL FATtools_FileNamePrep
    LD A, 0xA8 ; Invalid 8.3 filename
    JP C, .error

    XOR A ; Carry clear
    POP IX
    POP HL
    POP DE
    POP BC
    RET
.error:
    SCF
    POP IX
    POP HL
    POP DE
    POP BC
    RET


; ------------------------------------------------------
; FS_FindFreeDirEntry (internal helper)
; Finds the first free (0x00 or 0xE5) directory entry in directory HL.
; Automatically allocates & zeroes a new cluster if a subdirectory is full.
; * Input:  HL = directory start cluster (0x0000 for root)
; * Output: IX = pointer to free 32-byte slot in FAT_BUFFER
;           FS_CONTEXT.CURR_SECTOR & CURR_ENTRY_IDX set to that slot
;           Carry clear on success, Carry set on error (0xA5 = full)
; ------------------------------------------------------
FS_FindFreeDirEntry:
    PUSH BC
    PUSH DE
    PUSH HL

    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER)
    CALL FS_OpenDir
    JP C, .error

.scanLoop:
    LD A, (IX)
    OR A
    JR Z, .found ; 0x00 = end-of-dir (free)
    CP 0xE5
    JR Z, .found ; 0xE5 = deleted (reusable)

    ; Advance to next entry in sector
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_ENTRY_IDX)
    INC A
    CP 16
    JR Z, .nextSector
    LD (FS_CONTEXT + FS_STRUCT.CURR_ENTRY_IDX), A
    LD DE, 32
    ADD IX, DE
    JR .scanLoop

.nextSector:
    XOR A
    LD (FS_CONTEXT + FS_STRUCT.CURR_ENTRY_IDX), A
    LD IX, FAT_BUFFER
    CALL FS_ReadNextSector
    JP C, .error
    CP 0xFF
    JR NZ, .scanLoop ; Loaded next sector, keep scanning

    ; Reached end of directory chain: cannot grow fixed-size root dir
    LD HL, (FS_CONTEXT + FS_STRUCT.DIR_CLUSTER)
    LD A, H
    OR L
    LD A, 0xA5 ; Root directory full
    JP Z, .error

    ; Grow subdirectory by allocating a new cluster
    CALL FAT_FindFreeCluster ; DE = new cluster
    JP C, .error
    LD (FS_TMP_NEW_CLUST), DE

    ; Mark new cluster EOC (0xFFFF)
    LD B, D
    LD C, E
    LD DE, 0xFFFF
    CALL FAT_SetClusterEntry
    JP C, .error

    ; Link old last cluster -> new cluster
    LD BC, (FS_CONTEXT + FS_STRUCT.CURR_CLUSTER)
    LD DE, (FS_TMP_NEW_CLUST)
    CALL FAT_SetClusterEntry
    JP C, .error

    ; Zero all sectors of the new cluster (leaves FAT_BUFFER zeroed)
    LD HL, (FS_TMP_NEW_CLUST)
    CALL FAT_ZeroCluster
    JP C, .error

    ; Point FS_CONTEXT to sector 0, entry 0 of the new cluster
    LD HL, (FS_TMP_NEW_CLUST)
    LD (FS_CONTEXT + FS_STRUCT.CURR_CLUSTER), HL
    CALL FAT_GetLBAfromCluster
    LD (FS_CONTEXT + FS_STRUCT.CURR_SECTOR), DE
    LD (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 2), BC
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SPC)
    LD (FS_CONTEXT + FS_STRUCT.CURR_SECTOR_IDX), A
    XOR A
    LD (FS_CONTEXT + FS_STRUCT.CURR_ENTRY_IDX), A
    LD IX, FAT_BUFFER

.found:
    XOR A ; Carry clear
    POP HL
    POP DE
    POP BC
    RET
.error:
    SCF
    POP HL
    POP DE
    POP BC
    RET


; ------------------------------------------------------
; FS_CreateFile
; Creates a new file (or truncates an existing file) and opens FS_FILE_HANDLE
; in write mode.
; * Mirror DCB must already be selected & mounted.
; * Input:  HL = starting directory cluster (0x0000 for root)
;           DE = mutable null-terminated path string
; * Output: Carry clear on success, HL = FS_FILE_HANDLE
;           Carry set on error, A = error code
; ------------------------------------------------------
FS_CreateFile:
    PUSH BC
    PUSH DE
    PUSH IX
    PUSH IY

    CALL FS_SplitParentAndName
    JP C, .error

    ; Check if leaf already exists in parent directory
    LD HL, (FS_TMP_PARENT_CLUST)
    LD DE, (FS_TMP_LEAF_PTR)
    CALL FS_SearchEntry
    JR C, .notFound

    ; Exists: reject if it is a directory
    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    AND 0x10
    LD A, 0xA2 ; Is a directory
    JP NZ, .error

    ; Truncate existing file: free its old cluster chain
    LD C, (IX + FAT_DIR_ENTRY.START_CLUSTER)
    LD B, (IX + FAT_DIR_ENTRY.START_CLUSTER + 1)
    CALL FAT_FreeClusterChain
    JP C, .error
    JR .initSlot

.notFound:
    CP 0xAA ; 0xAA = normal not-found; anything else = disk error
    JP NZ, .error
    LD HL, (FS_TMP_PARENT_CLUST)
    CALL FS_FindFreeDirEntry
    JP C, .error

.initSlot:
    ; Write clean 32-byte directory entry (attr=0x20, cluster=0, size=0)
    LD HL, FS_FILENAME_PREP
    LD A, 0x20
    LD DE, 0x0000
    CALL FS_InitDirEntry

    ; Flush directory sector to disk
    LD DE, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR)
    LD BC, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 2)
    CALL FAT_WriteSector
    JP C, .error

    ; Initialize FS_FILE_HANDLE in write mode (lazy cluster allocation)
    LD IY, FS_FILE_HANDLE
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER)
    LD (IY + FS_FILE.DRIVE), A
    LD A, 0x01
    LD (IY + FS_FILE.OPEN), A
    LD (IY + FS_FILE.MODE), A  ; 1 = write mode
    XOR A
    LD (IY + FS_FILE.DIRTY), A
    LD (IY + FS_FILE.START_CLUSTER), A
    LD (IY + FS_FILE.START_CLUSTER + 1), A
    LD (IY + FS_FILE.CURR_CLUSTER), A
    LD (IY + FS_FILE.CURR_CLUSTER + 1), A
    LD (IY + FS_FILE.SECTOR_OFFSET), A
    LD (IY + FS_FILE.SECTOR_OFFSET + 1), A
    LD (IY + FS_FILE.FILE_SIZE), A
    LD (IY + FS_FILE.FILE_SIZE + 1), A
    LD (IY + FS_FILE.FILE_SIZE + 2), A
    LD (IY + FS_FILE.FILE_SIZE + 3), A
    LD (IY + FS_FILE.BYTES_REMAINING), A
    LD (IY + FS_FILE.BYTES_REMAINING + 1), A
    LD (IY + FS_FILE.BYTES_REMAINING + 2), A
    LD (IY + FS_FILE.BYTES_REMAINING + 3), A
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SPC)
    LD (IY + FS_FILE.CURR_SECTOR_IDX), A

    ; Save directory entry location for FS_CloseFile
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR)
    LD (IY + FS_FILE.DIR_SECTOR), A
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 1)
    LD (IY + FS_FILE.DIR_SECTOR + 1), A
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 2)
    LD (IY + FS_FILE.DIR_SECTOR + 2), A
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 3)
    LD (IY + FS_FILE.DIR_SECTOR + 3), A
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_ENTRY_IDX)
    LD (IY + FS_FILE.DIR_ENTRY_IDX), A

    LD HL, FS_FILE_HANDLE
    XOR A ; Carry clear
    POP IY
    POP IX
    POP DE
    POP BC
    RET
.error:
    SCF
    POP IY
    POP IX
    POP DE
    POP BC
    RET


; ------------------------------------------------------
; FS_WriteBytes
; Streams BC bytes from (HL) to the open write-mode FS_FILE_HANDLE.
; * Input:  HL = source RAM address
;           BC = byte count to write
; * Output: BC = actual bytes written
;           HL = updated source RAM address
;           Carry clear on success, Carry set on error
; ------------------------------------------------------
FS_WriteBytes:
    PUSH DE
    PUSH IY

    LD IY, FS_FILE_HANDLE
    LD A, (IY + FS_FILE.OPEN)
    OR A
    LD A, 0xA4 ; File not open
    JP Z, .error
    LD A, (IY + FS_FILE.MODE)
    OR A
    LD A, 0xA4 ; Not open for write
    JP Z, .error

    LD (FS_RD_DEST), HL ; source RAM pointer
    LD (FS_RD_REQ), BC  ; remaining bytes to write
    LD HL, 0x0000
    LD (FS_RD_TOTAL), HL

.writeLoop:
    ; 1. Stop if remaining request == 0
    LD HL, (FS_RD_REQ)
    LD A, H
    OR L
    JP Z, .done

    ; 2. If START_CLUSTER == 0, allocate the file's first cluster
    LD A, (IY + FS_FILE.START_CLUSTER)
    OR (IY + FS_FILE.START_CLUSTER + 1)
    JR NZ, .checkFlush

    CALL FAT_FindFreeCluster ; DE = first cluster
    JP C, .error
    LD (IY + FS_FILE.START_CLUSTER), E
    LD (IY + FS_FILE.START_CLUSTER + 1), D
    LD (IY + FS_FILE.CURR_CLUSTER), E
    LD (IY + FS_FILE.CURR_CLUSTER + 1), D
    ; Mark EOC (0xFFFF)
    LD B, D
    LD C, E
    PUSH DE
    LD DE, 0xFFFF
    CALL FAT_SetClusterEntry
    POP HL ; HL = first cluster
    JP C, .error
    CALL FAT_GetLBAfromCluster
    LD (IY + FS_FILE.CURR_SECTOR), E
    LD (IY + FS_FILE.CURR_SECTOR + 1), D
    LD (IY + FS_FILE.CURR_SECTOR + 2), C
    LD (IY + FS_FILE.CURR_SECTOR + 3), B
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SPC)
    LD (IY + FS_FILE.CURR_SECTOR_IDX), A
    XOR A
    LD (IY + FS_FILE.SECTOR_OFFSET), A
    LD (IY + FS_FILE.SECTOR_OFFSET + 1), A
    LD (IY + FS_FILE.DIRTY), A
    JP .sectorReady

.checkFlush:
    ; 3. If SECTOR_OFFSET >= 512 (0x0200), flush if still dirty & advance
    LD A, (IY + FS_FILE.SECTOR_OFFSET + 1)
    CP 0x02
    JR C, .sectorReady

    ; Flush FAT_BUFFER only if still dirty (already flushed if immediate-flush ran)
    LD A, (IY + FS_FILE.DIRTY)
    OR A
    JR Z, .skipFlush
    LD E, (IY + FS_FILE.CURR_SECTOR)
    LD D, (IY + FS_FILE.CURR_SECTOR + 1)
    LD C, (IY + FS_FILE.CURR_SECTOR + 2)
    LD B, (IY + FS_FILE.CURR_SECTOR + 3)
    CALL FAT_WriteSector
    JP C, .error
.skipFlush:
    XOR A
    LD (IY + FS_FILE.DIRTY), A
    LD (IY + FS_FILE.SECTOR_OFFSET), A
    LD (IY + FS_FILE.SECTOR_OFFSET + 1), A

    ; Advance sector or allocate next cluster
    LD A, (IY + FS_FILE.CURR_SECTOR_IDX)
    DEC A
    JR Z, .allocNextCluster
    LD (IY + FS_FILE.CURR_SECTOR_IDX), A

    ; Increment 32-bit CURR_SECTOR by 1
    LD BC, FS_FILE_HANDLE + FS_FILE.CURR_SECTOR
    LD DE, FS_FILE_HANDLE + FS_FILE.CURR_SECTOR
    LD HL, 0x0001
    CALL MATH_ADD_WORD_TO_DWORD
    JR .sectorReady

.allocNextCluster:
    CALL FAT_FindFreeCluster ; DE = new cluster
    JP C, .error
    LD (FS_TMP_NEW_CLUST), DE

    ; Mark new cluster EOC (0xFFFF)
    LD B, D
    LD C, E
    LD DE, 0xFFFF
    CALL FAT_SetClusterEntry
    JP C, .error

    ; Link old CURR_CLUSTER -> new cluster
    LD C, (IY + FS_FILE.CURR_CLUSTER)
    LD B, (IY + FS_FILE.CURR_CLUSTER + 1)
    LD DE, (FS_TMP_NEW_CLUST)
    CALL FAT_SetClusterEntry
    JP C, .error

    ; Update CURR_CLUSTER, CURR_SECTOR, CURR_SECTOR_IDX
    LD (IY + FS_FILE.CURR_CLUSTER), E
    LD (IY + FS_FILE.CURR_CLUSTER + 1), D
    EX DE, HL
    CALL FAT_GetLBAfromCluster
    LD (IY + FS_FILE.CURR_SECTOR), E
    LD (IY + FS_FILE.CURR_SECTOR + 1), D
    LD (IY + FS_FILE.CURR_SECTOR + 2), C
    LD (IY + FS_FILE.CURR_SECTOR + 3), B
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SPC)
    LD (IY + FS_FILE.CURR_SECTOR_IDX), A

.sectorReady:
    ; 4. space = 512 - SECTOR_OFFSET -> DE
    LD E, (IY + FS_FILE.SECTOR_OFFSET)
    LD D, (IY + FS_FILE.SECTOR_OFFSET + 1)
    LD HL, 0x0200
    OR A
    SBC HL, DE
    EX DE, HL ; DE = space in FAT_BUFFER (1..512)

    ; 5. chunk = min(FS_RD_REQ, space) -> HL
    LD HL, (FS_RD_REQ)
    OR A
    SBC HL, DE
    JR C, .useReq
    LD H, D
    LD L, E
    JR .copyChunk
.useReq:
    LD HL, (FS_RD_REQ)

.copyChunk:
    LD (FS_RD_CHUNK), HL
    LD B, H
    LD C, L ; BC = chunk

    ; LDIR from (FS_RD_DEST) to FAT_BUFFER + SECTOR_OFFSET
    LD L, (IY + FS_FILE.SECTOR_OFFSET)
    LD H, (IY + FS_FILE.SECTOR_OFFSET + 1)
    LD DE, FAT_BUFFER
    ADD HL, DE
    EX DE, HL ; DE = destination in FAT_BUFFER
    LD HL, (FS_RD_DEST) ; HL = source in RAM
    LDIR
    LD (FS_RD_DEST), HL

    ; Mark buffer dirty
    LD A, 0x01
    LD (IY + FS_FILE.DIRTY), A

    ; SECTOR_OFFSET += chunk
    LD DE, (FS_RD_CHUNK)
    LD L, (IY + FS_FILE.SECTOR_OFFSET)
    LD H, (IY + FS_FILE.SECTOR_OFFSET + 1)
    ADD HL, DE
    LD (IY + FS_FILE.SECTOR_OFFSET), L
    LD (IY + FS_FILE.SECTOR_OFFSET + 1), H

    ; FS_RD_REQ -= chunk
    LD HL, (FS_RD_REQ)
    OR A
    SBC HL, DE
    LD (FS_RD_REQ), HL

    ; FS_RD_TOTAL += chunk
    LD HL, (FS_RD_TOTAL)
    ADD HL, DE
    LD (FS_RD_TOTAL), HL

    ; FILE_SIZE += chunk
    EX DE, HL ; HL = chunk
    LD BC, FS_FILE_HANDLE + FS_FILE.FILE_SIZE
    LD DE, FS_FILE_HANDLE + FS_FILE.FILE_SIZE
    CALL MATH_ADD_WORD_TO_DWORD

    ; Immediate flush when a full 512B sector completes (keeps FAT_BUFFER free for streaming copy)
    LD A, (IY + FS_FILE.SECTOR_OFFSET + 1)
    CP 0x02
    JP C, .writeLoop
    LD E, (IY + FS_FILE.CURR_SECTOR)
    LD D, (IY + FS_FILE.CURR_SECTOR + 1)
    LD C, (IY + FS_FILE.CURR_SECTOR + 2)
    LD B, (IY + FS_FILE.CURR_SECTOR + 3)
    CALL FAT_WriteSector
    JP C, .error
    XOR A
    LD (IY + FS_FILE.DIRTY), A

    JP .writeLoop

.done:
    LD BC, (FS_RD_TOTAL)
    LD HL, (FS_RD_DEST)
    XOR A ; Carry clear
    POP IY
    POP DE
    RET
.error:
    SCF
    POP IY
    POP DE
    RET


; ------------------------------------------------------
; FS_DeleteFile
; Deletes an existing file (marks dir entry 0xE5 and frees cluster chain).
; * Input:  HL = starting directory cluster (0x0000 for root)
;           DE = mutable null-terminated path string
; * Output: Carry clear on success, Carry set on error (0xA1/0xA2)
; ------------------------------------------------------
FS_DeleteFile:
    PUSH BC
    PUSH DE
    PUSH HL
    PUSH IX

    CALL FS_followPath
    LD A, 0xA1 ; Not found
    JP C, .error

    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    AND 0x10
    LD A, 0xA2 ; Is a directory
    JP NZ, .error

    ; Save start cluster before freeing
    LD (FS_TMP_TARGET_CLUST), BC

    ; Mark directory entry as deleted (0xE5) and clear preceding LFN (0x0F) entries in this sector
    LD (IX + 0), 0xE5
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_ENTRY_IDX)
    LD B, A
    OR A
    JR Z, .del_write
    LD DE, -32
.del_lfn_lp:
    ADD IX, DE
    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    CP 0x0F
    JR NZ, .del_write
    LD (IX + 0), 0xE5
    DJNZ .del_lfn_lp
.del_write:
    LD DE, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR)
    LD BC, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 2)
    CALL FAT_WriteSector
    JP C, .error

    ; Free cluster chain in FAT1 & FAT2
    LD BC, (FS_TMP_TARGET_CLUST)
    CALL FAT_FreeClusterChain
    JP C, .error

    XOR A ; Carry clear
    POP IX
    POP HL
    POP DE
    POP BC
    RET
.error:
    SCF
    POP IX
    POP HL
    POP DE
    POP BC
    RET


; ------------------------------------------------------
; FS_MakeDir
; Creates a new subdirectory with "." and ".." entries.
; * Input:  HL = starting directory cluster (0x0000 for root)
;           DE = mutable null-terminated path string
; * Output: Carry clear on success, Carry set on error (0xA9=exists, 0xA5=full)
; ------------------------------------------------------
FS_MakeDir:
    PUSH BC
    PUSH DE
    PUSH HL
    PUSH IX

    CALL FS_SplitParentAndName
    JP C, .error

    ; Ensure target does not already exist
    LD HL, (FS_TMP_PARENT_CLUST)
    LD DE, (FS_TMP_LEAF_PTR)
    CALL FS_SearchEntry
    JR C, .notExists
    LD A, 0xA9 ; Already exists
    JP .error
.notExists:
    CP 0xAA ; 0xAA = normal not-found
    JP NZ, .error

    ; Allocate 1 cluster for the new directory
    CALL FAT_FindFreeCluster ; DE = new cluster
    JP C, .error
    LD (FS_TMP_NEW_CLUST), DE

    ; Mark new cluster EOC (0xFFFF)
    LD B, D
    LD C, E
    LD DE, 0xFFFF
    CALL FAT_SetClusterEntry
    JP C, .error

    ; Zero all sectors of the new cluster (leaves FAT_BUFFER zeroed)
    LD HL, (FS_TMP_NEW_CLUST)
    CALL FAT_ZeroCluster
    JP C, .error

    ; Write "." entry (index 0) and ".." entry (index 1) into FAT_BUFFER
    LD IX, FAT_BUFFER
    LD HL, FS_DOT_NAME
    LD A, 0x10
    LD DE, (FS_TMP_NEW_CLUST)
    CALL FS_InitDirEntry

    LD IX, FAT_BUFFER + 32
    LD HL, FS_DOTDOT_NAME
    LD A, 0x10
    LD DE, (FS_TMP_PARENT_CLUST)
    CALL FS_InitDirEntry

    ; Flush sector 0 of new directory cluster
    LD HL, (FS_TMP_NEW_CLUST)
    CALL FAT_GetLBAfromCluster
    CALL FAT_WriteSector
    JP C, .error

    ; Allocate a free directory slot in parent directory
    LD HL, (FS_TMP_PARENT_CLUST)
    CALL FS_FindFreeDirEntry
    JP C, .error

    ; Write new directory entry in parent
    LD HL, FS_FILENAME_PREP
    LD A, 0x10
    LD DE, (FS_TMP_NEW_CLUST)
    CALL FS_InitDirEntry

    LD DE, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR)
    LD BC, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 2)
    CALL FAT_WriteSector
    JP C, .error

    XOR A ; Carry clear
    POP IX
    POP HL
    POP DE
    POP BC
    RET
.error:
    SCF
    POP IX
    POP HL
    POP DE
    POP BC
    RET


; ------------------------------------------------------
; FS_RemoveDir
; Removes an empty subdirectory.
; * Input:  HL = starting directory cluster (0x0000 for root)
;           DE = mutable null-terminated path string
; * Output: Carry clear on success, Carry set on error (0xA1/0xA2/0xA6=not empty)
; ------------------------------------------------------
FS_RemoveDir:
    PUSH BC
    PUSH DE
    PUSH HL
    PUSH IX

    CALL FS_followPath
    LD A, 0xA1 ; Not found
    JP C, .error

    ; Must be a directory
    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    AND 0x10
    LD A, 0xA2 ; Not a directory
    JP Z, .error

    ; Cannot remove root directory (cluster 0)
    LD A, B
    OR C
    LD A, 0xA2
    JP Z, .error

    ; Save target cluster & parent dir entry location
    LD (FS_TMP_TARGET_CLUST), BC
    LD HL, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR)
    LD (FS_TMP_DIR_SECTOR), HL
    LD HL, (FS_CONTEXT + FS_STRUCT.CURR_SECTOR + 2)
    LD (FS_TMP_DIR_SECTOR + 2), HL
    LD A, (FS_CONTEXT + FS_STRUCT.CURR_ENTRY_IDX)
    LD (FS_TMP_DIR_IDX), A

    ; Scan target directory to confirm it contains only "." and ".."
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER)
    LD HL, (FS_TMP_TARGET_CLUST)
    CALL FS_OpenDir
    JP C, .error

.emptyCheckLoop:
    LD A, (IX)
    OR A
    JR Z, .isEmpty ; 0x00 = end of dir entries
    CP 0xE5
    JR Z, .nextEmptyEntry
    LD A, (IX + FAT_DIR_ENTRY.ATTRIBUTE)
    CP 0x0F
    JR Z, .nextEmptyEntry ; skip orphaned LFN entries
    LD A, (IX)
    CP '.'
    JR NZ, .notEmpty
    LD A, (IX + 1)
    CP ' '
    JR Z, .nextEmptyEntry ; "."
    CP '.'
    JR NZ, .notEmpty
    LD A, (IX + 2)
    CP ' '
    JR Z, .nextEmptyEntry ; ".."
.notEmpty:
    LD A, 0xA6 ; Directory not empty
    JP .error

.nextEmptyEntry:
    CALL FS_GetNextEntry
    JP C, .error
    JR NZ, .emptyCheckLoop

.isEmpty:
    ; Reload parent directory sector
    LD DE, (FS_TMP_DIR_SECTOR)
    LD BC, (FS_TMP_DIR_SECTOR + 2)
    CALL FAT_ReadSector
    JP C, .error

    ; Locate entry IX = FAT_BUFFER + (FS_TMP_DIR_IDX * 32)
    LD A, (FS_TMP_DIR_IDX)
    ADD A ; *2
    ADD A ; *4
    ADD A ; *8
    ADD A ; *16
    ADD A ; *32
    LD L, A
    LD A, 0x00
    ADC A, A
    LD H, A
    LD DE, FAT_BUFFER
    ADD HL, DE
    LD (HL), 0xE5 ; Mark deleted

    ; Write parent directory sector back
    LD DE, (FS_TMP_DIR_SECTOR)
    LD BC, (FS_TMP_DIR_SECTOR + 2)
    CALL FAT_WriteSector
    JP C, .error

    ; Free target directory cluster chain
    LD BC, (FS_TMP_TARGET_CLUST)
    CALL FAT_FreeClusterChain
    JP C, .error

    XOR A ; Carry clear
    POP IX
    POP HL
    POP DE
    POP BC
    RET
.error:
    SCF
    POP IX
    POP HL
    POP DE
    POP BC
    RET


; ------------------------------------------------------
; FS_SwapHandles
; Swaps FS_FILE_HANDLE and FS_FILE_HANDLE_2 in Slot 3 RAM.
; Preserves AF, BC, DE, HL.
; ------------------------------------------------------
FS_SwapHandles:
    PUSH AF
    PUSH BC
    PUSH DE
    PUSH HL
    LD HL, FS_FILE_HANDLE
    LD DE, FS_FILE_HANDLE_2
    LD B, FS_FILE
.swapLoop:
    LD A, (DE)
    LD C, (HL)
    LD (HL), A
    LD A, C
    LD (DE), A
    INC HL
    INC DE
    DJNZ .swapLoop
    POP HL
    POP DE
    POP BC
    POP AF
    RET


FS_DOT_NAME:
    DB ".          "
FS_DOTDOT_NAME:
    DB "..         "
    ENDIF ; FAT_READ_ONLY

FS_VIRTUAL_ROOT_DIR:
    DB "VIRTUALROOT"
    BYTE 0x10
    BYTE 0x00
    BYTE 0x00
    WORD 0x0000
    WORD 0x0000
    WORD 0x0000
    WORD 0x0000
    WORD 0x0000
    WORD 0x0000
    WORD 0x0000
    DWORD 0x00000000

    ENDIF
