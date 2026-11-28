; ------------------------------------------------------
; -                  FAT16.asm                         -
; -       Filesystem management for FAT 16             -
; ------------------------------------------------------

    
    IFNDEF __FAT16__
    DEFINE __FAT16__ 1

; FAT_RAM_START EQU 0x8000
; FAT_DCB_B EQU FAT_RAM_START
; FAT_DCB_C EQU FAT_DCB_B + FAT_DRIVE_CONTROL
; FAT_MIRROR_DCB EQU FAT_DCB_C + FAT_DRIVE_CONTROL

; FAT_TMP_DWORD EQU FAT_MIRROR_DCB + FAT_DRIVE_CONTROL
; FAT_BUFFER EQU FAT_TMP_DWORD + 4 ; 0x200 - size of sector

    INCLUDE "FAT16.inc"
    INCLUDE "./math.asm"
    INCLUDE "./diskio.asm"
    INCLUDE "../monitorv2/memoryMapv2.inc"

; Initialise the DCB at system start
; set the B: and C: as unmounted
; put 0x00 in volume name to avoid weird chars
FAT_BOOT_INIT_DCBs:
    LD A, 0x00
    LD (FAT_DCB_B + FAT_DRIVE_CONTROL.MOUNTED), A
    LD (FAT_DCB_C + FAT_DRIVE_CONTROL.MOUNTED), A
    LD (FAT_DCB_B + FAT_DRIVE_CONTROL.VOL_LABEL), A
    LD (FAT_DCB_C + FAT_DRIVE_CONTROL.VOL_LABEL), A
    LD A, 'B'
    LD (FAT_DCB_B + FAT_DRIVE_CONTROL.DRIVE_LETTER), A
    LD A, SPI_CS2_BIT
    LD (FAT_DCB_B + FAT_DRIVE_CONTROL.SDCARD_CS), A
    LD A, 'C'
    LD (FAT_DCB_C + FAT_DRIVE_CONTROL.DRIVE_LETTER), A
    LD A, SPI_CS1_BIT
    LD (FAT_DCB_C + FAT_DRIVE_CONTROL.SDCARD_CS), A

    LD A, 'X' ; reset drive letter in mirror to avoid false positive
    LD (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER), A

    ; Park both SD card slots (CS1 & CS2) into SPI Idle mode before any mount
    CALL SDCARD_PREINIT_BUS
    
    RET

; Select the correct Drive Control Block based on the drive letter
; and copy it into the mirror DCB for easy access
; * Drive letter in A
; * DCB value copied in mirror variables FAT_MIRROR_DCB
; * Return : carry set if Drive Letter incorrect
FAT_SELECT_MIRROR_DCB:
    PUSH BC
    PUSH DE
    PUSH HL
    CP 'B'
    JP Z, .select_DCB_B
    CP 'b'
    JP Z, .select_DCB_B
    CP 'C'
    JP Z, .select_DCB_C
    CP 'c'
    JP Z, .select_DCB_C
    LD A, 0x94
    SCF
    JP .exit
.select_DCB_B:
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER)
    CP 'B'
    JP Z, .exit
    LD HL, FAT_DCB_B
    JP .mirrorLoop
.select_DCB_C:
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER)
    CP 'C'
    JP Z, .exit
    LD HL, FAT_DCB_C
.mirrorLoop:
    LD BC, FAT_DRIVE_CONTROL
    LD DE, FAT_MIRROR_DCB
    LDIR
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER)
    OR A ; reset the carry
    POP HL
    POP DE
    POP BC
    RET
.exit:
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER)
    OR A
    POP HL
    POP DE
    POP BC
    RET


; FAT_MOUNT : Initialise the SD CARD. Compute the FAT values
; * Parameters : Drive letter (B or C) in A
; * Return : set the Carry flag if failure
FAT_MOUNT:
    PUSH BC
    PUSH DE
    PUSH HL

    CP 'B'
    JP Z, .select_DCB_B
    CP 'b'
    JP Z, .select_DCB_B
    CP 'C'
    JP Z, .select_DCB_C
    CP 'c'
    JP Z, .select_DCB_C
    LD A, 0x94
    JP .selectError
.select_DCB_B:
    LD IY, FAT_DCB_B
    OR A
    JP .startMount
.select_DCB_C:
    LD IY, FAT_DCB_C
    OR A
.startMount:
    LD A, (IY + FAT_DRIVE_CONTROL.SDCARD_CS)
    CALL DISK_INIT
;    LD A, 0x90 ; error code Disk not ready
    JP C, .error
    LD BC, 0x0000
    LD DE, 0x0000
    LD HL, FAT_BUFFER
    LD A, (IY + FAT_DRIVE_CONTROL.SDCARD_CS)
    CALL DISK_READ
    LD A, 0x91
    JP C, .error
    ; check filesystem type (accept FAT16: 0x04, 0x06, 0x0E)
    LD A, (FAT_BUFFER + FAT_MBR.PARTITION1.TYPE)
    CP 0x06 ; FAT16 > 32MB
    JP Z, .fsTypeOk
    CP 0x04 ; FAT16 <= 32MB
    JP Z, .fsTypeOk
    CP 0x0E ; FAT16 LBA
    JP Z, .fsTypeOk
    LD A, 0x92 ; error code for wrong file system
    JP .error
.fsTypeOk:
    ; get LBA Start
    LD DE, (FAT_BUFFER + FAT_MBR.PARTITION1.BEGINING_LBA)
    LD BC, (FAT_BUFFER + FAT_MBR.PARTITION1.BEGINING_LBA + 2)
    LD (IY + FAT_DRIVE_CONTROL.LBA_START), E
    LD (IY + FAT_DRIVE_CONTROL.LBA_START + 1), D
    LD (IY + FAT_DRIVE_CONTROL.LBA_START + 2), C
    LD (IY + FAT_DRIVE_CONTROL.LBA_START + 3), B
    ; get Boot Record from LBA
    LD HL, FAT_BUFFER
    LD A, (IY + FAT_DRIVE_CONTROL.SDCARD_CS)
    CALL DISK_READ
    LD A, 0x92
    JP C, .error
    ; get Sectors per Cluster
    LD A, (FAT_BUFFER + FAT_BOOT_RECORD.SECTORS_PER_CLUSTER)
    LD (IY + FAT_DRIVE_CONTROL.SPC), A
    CALL FAT_GetSPCShift
    LD (IY + FAT_DRIVE_CONTROL.SPC_SHIFT), A
    ; get FAT1 Sector Address
    LD (FAT_TMP_DWORD), DE ; BCDE at LBA_START since last step
    LD (FAT_TMP_DWORD + 2), BC
    LD BC, FAT_TMP_DWORD
    LD HL, (FAT_BUFFER + FAT_BOOT_RECORD.RESERVED_SECTORS)
    LD DE, FAT_TMP_DWORD
    CALL MATH_ADD_WORD_TO_DWORD
    LD A, (FAT_TMP_DWORD)
    LD (IY + FAT_DRIVE_CONTROL.LBA_FAT1), A
    LD A, (FAT_TMP_DWORD + 1)
    LD (IY + FAT_DRIVE_CONTROL.LBA_FAT1 + 1), A
    LD A, (FAT_TMP_DWORD + 2)
    LD (IY + FAT_DRIVE_CONTROL.LBA_FAT1 + 2), A
    LD A, (FAT_TMP_DWORD + 3)
    LD (IY + FAT_DRIVE_CONTROL.LBA_FAT1 + 3), A
    ; get FAT2 Sector Address
    LD BC, FAT_TMP_DWORD
    LD HL, (FAT_BUFFER + FAT_BOOT_RECORD.FAT_SIZE)
    LD DE, FAT_TMP_DWORD
    CALL MATH_ADD_WORD_TO_DWORD
    LD A, (FAT_TMP_DWORD)
    LD (IY + FAT_DRIVE_CONTROL.LBA_FAT2), A
    LD A, (FAT_TMP_DWORD + 1)
    LD (IY + FAT_DRIVE_CONTROL.LBA_FAT2 + 1), A
    LD A, (FAT_TMP_DWORD + 2)
    LD (IY + FAT_DRIVE_CONTROL.LBA_FAT2 + 2), A
    LD A, (FAT_TMP_DWORD + 3)
    LD (IY + FAT_DRIVE_CONTROL.LBA_FAT2 + 3), A
    ; get ROOT Sector Address
    LD BC, FAT_TMP_DWORD
    LD HL, (FAT_BUFFER + FAT_BOOT_RECORD.FAT_SIZE)
    LD DE, FAT_TMP_DWORD
    CALL MATH_ADD_WORD_TO_DWORD
    LD A, (FAT_TMP_DWORD)
    LD (IY + FAT_DRIVE_CONTROL.LBA_ROOT), A
    LD A, (FAT_TMP_DWORD + 1)
    LD (IY + FAT_DRIVE_CONTROL.LBA_ROOT + 1), A
    LD A, (FAT_TMP_DWORD + 2)
    LD (IY + FAT_DRIVE_CONTROL.LBA_ROOT + 2), A
    LD A, (FAT_TMP_DWORD + 3)
    LD (IY + FAT_DRIVE_CONTROL.LBA_ROOT + 3), A
    ; get Root Dir Size 
    LD HL, (FAT_BUFFER + FAT_BOOT_RECORD.MAX_ROOT_DIR_ENTRIES)
    SRL H
    RR L  ; /2
    SRL H
    RR L  ; /4
    SRL H
    RR L  ; /8
    SRL H
    RR L  ; /16
    LD (IY + FAT_DRIVE_CONTROL.ROOT_DIR_SIZE), L
    LD (IY + FAT_DRIVE_CONTROL.ROOT_DIR_SIZE + 1), H
    ; get DATA Start Sector address
    LD BC, FAT_TMP_DWORD
    ; LD HL, (FAT_ROOT_DIR_SIZE) root dir size already in hl
    LD DE, FAT_TMP_DWORD
    CALL MATH_ADD_WORD_TO_DWORD
    LD A, (FAT_TMP_DWORD)
    LD (IY + FAT_DRIVE_CONTROL.LBA_DATA_START), A
    LD A, (FAT_TMP_DWORD + 1)
    LD (IY + FAT_DRIVE_CONTROL.LBA_DATA_START + 1), A
    LD A, (FAT_TMP_DWORD + 2)
    LD (IY + FAT_DRIVE_CONTROL.LBA_DATA_START + 2), A
    LD A, (FAT_TMP_DWORD + 3)
    LD (IY + FAT_DRIVE_CONTROL.LBA_DATA_START + 3), A
    ; get max number of clusters
    LD BC, (FAT_BUFFER + FAT_BOOT_RECORD.TOTAL_SECTORS)
    LD A, B
    OR C
    JP Z, .maxNumber32
    LD A, (FAT_BUFFER + FAT_BOOT_RECORD.TOTAL_SECTORS)
    LD (FAT_TMP_DWORD), A
    LD A, (FAT_BUFFER + FAT_BOOT_RECORD.TOTAL_SECTORS+1)
    LD (FAT_TMP_DWORD + 1), A
    LD A, 0x00
    LD (FAT_TMP_DWORD + 2), A
    LD (FAT_TMP_DWORD + 3), A
    JP .continueMaxClusters
.maxNumber32:
    LD A, (FAT_BUFFER + FAT_BOOT_RECORD.TOTAL_SECTORS_32)
    LD (FAT_TMP_DWORD), A
    LD A, (FAT_BUFFER + FAT_BOOT_RECORD.TOTAL_SECTORS_32 + 1)
    LD (FAT_TMP_DWORD + 1), A
    LD A, (FAT_BUFFER + FAT_BOOT_RECORD.TOTAL_SECTORS_32 + 2)
    LD (FAT_TMP_DWORD + 2), A
    LD A, (FAT_BUFFER + FAT_BOOT_RECORD.TOTAL_SECTORS_32 + 3)
    LD (FAT_TMP_DWORD + 3), A
.continueMaxClusters:
    LD BC, FAT_TMP_DWORD
    LD DE, FAT_TMP_DWORD
    LD HL, (FAT_BUFFER + FAT_BOOT_RECORD.RESERVED_SECTORS)
    CALL MATH_SUB_WORD_TO_DWORD
    LD HL, (FAT_BUFFER + FAT_BOOT_RECORD.FAT_SIZE)
    CALL MATH_SUB_WORD_TO_DWORD ; a bit rigid, FAT number is not dynamic...
    CALL MATH_SUB_WORD_TO_DWORD
    LD L, (IY + FAT_DRIVE_CONTROL.ROOT_DIR_SIZE)
    LD H, (IY + FAT_DRIVE_CONTROL.ROOT_DIR_SIZE + 1)
    CALL MATH_SUB_WORD_TO_DWORD
    LD A, (IY + FAT_DRIVE_CONTROL.SPC_SHIFT)
    CALL MATH_SHIFT_RIGHT_DWORD_BY_N
    LD A, (FAT_TMP_DWORD)
    LD (IY + FAT_DRIVE_CONTROL.MAX_CLUSTER_NB), A
    LD A, (FAT_TMP_DWORD + 1)
    LD (IY + FAT_DRIVE_CONTROL.MAX_CLUSTER_NB + 1), A
    LD A, (FAT_TMP_DWORD + 2)
    LD (IY + FAT_DRIVE_CONTROL.MAX_CLUSTER_NB + 2), A
    LD A, (FAT_TMP_DWORD + 3)
    LD (IY + FAT_DRIVE_CONTROL.MAX_CLUSTER_NB + 3), A
    ; get Volmue Name
    LD E, (IY + FAT_DRIVE_CONTROL.LBA_ROOT)
    LD D, (IY + FAT_DRIVE_CONTROL.LBA_ROOT + 1)
    LD C, (IY + FAT_DRIVE_CONTROL.LBA_ROOT + 2)
    LD B, (IY + FAT_DRIVE_CONTROL.LBA_ROOT + 3)
    LD HL, FAT_BUFFER
    LD A, (IY + FAT_DRIVE_CONTROL.SDCARD_CS)
    CALL DISK_READ
    LD A, 0x93
    JP C, .error
    LD A, (FAT_BUFFER + FAT_DIR_ENTRY.ATTRIBUTE)
    CP 0x08 ; record is Volume Label
    JP NZ, .continue
    LD HL, FAT_BUFFER + FAT_DIR_ENTRY.FILENAME
    ;LD DE, FAT_VOL_LABEL
    PUSH IY
    LD B, 11
.nameLoop:
    LD A, (HL)
    LD (IY + FAT_DRIVE_CONTROL.VOL_LABEL), A
    INC HL
    INC IY
    DJNZ .nameLoop
    LD A, 0x00
    LD (IY + FAT_DRIVE_CONTROL.VOL_LABEL), A
    POP IY    
.continue:
    LD A, 0x01
    LD (IY + FAT_DRIVE_CONTROL.MOUNTED), A
    LD A, 'X' ; force FAT_SELECT_MIRROR_DCB to refresh mirror from updated DCB
    LD (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER), A

    LD A, 0x00
    OR A ; reset carry flag
    POP HL
    POP DE
    POP BC
    RET
.error:
    PUSH AF
    LD A, 0x00
    LD (IY + FAT_DRIVE_CONTROL.MOUNTED), A
    LD A, 'X' ; invalidate mirror DCB
    LD (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.DRIVE_LETTER), A
    POP AF
.selectError:
    SCF
    POP HL
    POP DE
    POP BC
    RET


; take the cluster in HL
; Return the LBA in BCDE
FAT_GetLBAfromCluster:
    PUSH AF
    PUSH HL
    ;cluster 0 or 1 are Root directory
    LD A, L
    AND 0xFE
    OR H
    JP Z, .isRoot
    ; Calcul LBA = Data + (Cluster-2) x SPC
    DEC HL
    DEC HL
    LD BC, FAT_TMP_DWORD
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SPC)
    CALL MATH_MULT_WORD_BYTE
    LD HL, FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.LBA_DATA_START
    LD DE, FAT_TMP_DWORD
    CALL MATH_ADD_DWORD_TO_DWORD
    LD DE, (FAT_TMP_DWORD)
    LD BC, (FAT_TMP_DWORD + 2)
    POP HL
    POP AF
    RET
.isRoot:
    LD DE, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.LBA_ROOT)
    LD BC, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.LBA_ROOT + 2)
    POP HL
    POP AF
    RET

; read the FAT table and return the number of the next cluster
; / If no more cluster : 0xFFFF / 
; Cluster Free : 0x0000
;  * Cluster to search for in BC
; * Result in DE
; * Z flag if success, A==FF if end chain reached
; * Carry flag set if bigger than max cluster
FAT_GetNextCluster : 
    PUSH BC
    PUSH HL
; TODO : control BC is not bigger than max cluster
    LD A,B
    CP 0x00
    JP NZ, .getTheFAT
    LD A, C
    CP 0x02
    JP M, .endOfChain
.getTheFAT:
    PUSH BC
    LD L, B
    LD H, 0x00
    LD BC, FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.LBA_FAT1
    LD DE, FAT_TMP_DWORD
    CALL MATH_ADD_WORD_TO_DWORD

    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SDCARD_CS)
    LD BC, (FAT_TMP_DWORD +2)
    LD DE, (FAT_TMP_DWORD)
    LD HL, FAT_TABLE_BUFFER
 ;   CALL SDCARD_READ_BLOCK
    CALL DISK_READ
    POP BC
    JP C, .error

    LD HL, FAT_TABLE_BUFFER
    LD A, C ; index of the cluster in FAT sector
    ADD A ; Time 2 as cluster is word
    LD E, A
    LD A, 0x00 
    ADC A ; add the carry in D
    LD D, A
    ADD HL, DE
    LD E, (HL)
    INC HL
    LD D, (HL)
; verify if the result is End-of-Chain (0xFFF8..0xFFFF)
    LD A, D
    CP 0xFF
    JP NZ, .notEndOfChain
    LD A, E
    CP 0xF8
    JP NC, .endOfChain
.notEndOfChain:
    LD A, 0x00
    OR A
    POP HL
    POP BC
    RET
.endOfChain:
    LD A, 0xFF
    OR A
    POP HL
    POP BC
    RET
.error:
    SCF
    POP HL
    POP BC
    RET


; Read sector BCDE and put the result in FAT_Buffer
; * the disk is the one in the mirror DCB
; * Result : Success : A= Drive Letter, carry flag reset
; * Error : A = Error Code, Carry set
FAT_ReadSector :
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SDCARD_CS)
    LD HL, FAT_BUFFER
    CALL DISK_READ
    RET

    IFNDEF FAT_READ_ONLY
; Write FAT_BUFFER to sector BCDE
; * the disk is the one in the mirror DCB
; * Result : Success : carry flag reset
; * Error : A = Error Code, Carry set
FAT_WriteSector :
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SDCARD_CS)
    LD HL, FAT_BUFFER
    CALL DISK_WRITE
    RET


; ------------------------------------------------------
; FAT_FindFreeCluster
; Scans FAT1 via FAT_TABLE_BUFFER for the first free cluster (0x0000).
; * Does NOT modify FAT_BUFFER.
; * Output: DE = free cluster number (2..MAX_CLUSTER_NB), Carry clear
;           Carry set on error (A = 0xA5 if disk full)
; ------------------------------------------------------
FAT_FindFreeCluster:
    PUSH BC
    PUSH HL
    PUSH IX

    ; Compute max valid cluster = min(MAX_CLUSTER_NB + 1, 0xFFF6) -> IX
    LD HL, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.MAX_CLUSTER_NB + 2)
    LD A, H
    OR L
    JR NZ, .clampMax
    LD HL, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.MAX_CLUSTER_NB)
    INC HL
    LD A, H
    CP 0xFF
    JR NZ, .maxReady
    LD A, L
    CP 0xF7
    JR C, .maxReady
.clampMax:
    LD HL, 0xFFF6
.maxReady:
    PUSH HL
    POP IX ; IX = max valid cluster number

    LD DE, 0x0002 ; D = FAT sector index (0..255), E = entry index (0..255)
.readSector:
    ; Check if DE > IX
    PUSH IX
    POP HL
    OR A
    SBC HL, DE
    JP C, .diskFull

    ; Read LBA_FAT1 + D into FAT_TABLE_BUFFER
    PUSH DE
    LD L, D
    LD H, 0x00
    LD BC, FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.LBA_FAT1
    LD DE, FAT_TMP_DWORD
    CALL MATH_ADD_WORD_TO_DWORD
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SDCARD_CS)
    LD BC, (FAT_TMP_DWORD + 2)
    LD DE, (FAT_TMP_DWORD)
    LD HL, FAT_TABLE_BUFFER
    CALL DISK_READ
    POP DE
    JP C, .error

    ; HL = FAT_TABLE_BUFFER + (E * 2)
    LD L, E
    LD H, 0x00
    ADD HL, HL
    LD BC, FAT_TABLE_BUFFER
    ADD HL, BC

.scanEntry:
    ; Stop if DE > IX
    PUSH HL
    PUSH IX
    POP HL
    OR A
    SBC HL, DE
    POP HL
    JP C, .diskFull

    ; Check if 16-bit FAT entry == 0x0000
    LD A, (HL)
    INC HL
    OR (HL)
    INC HL
    JR Z, .found

    INC E
    JR NZ, .scanEntry
    INC D
    JR NZ, .readSector

.diskFull:
    LD A, 0xA5 ; Disk full
.error:
    SCF
    POP IX
    POP HL
    POP BC
    RET
.found:
    XOR A ; Carry clear
    POP IX
    POP HL
    POP BC
    RET


; ------------------------------------------------------
; FAT_SetClusterEntry
; Writes 16-bit value DE into cluster BC in BOTH FAT1 and FAT2.
; * Uses FAT_TABLE_BUFFER (does NOT modify FAT_BUFFER).
; * Input:  BC = cluster number (>= 2)
;           DE = value (next cluster, 0xFFFF for EOC, or 0x0000 for free)
; * Output: Carry clear on success, Carry set on error
; ------------------------------------------------------
FAT_SetClusterEntry:
    PUSH BC
    PUSH DE
    PUSH HL

    ; Reject cluster < 2
    LD A, B
    OR A
    JR NZ, .validClust
    LD A, C
    CP 0x02
    LD A, 0xA7
    JP C, .error
.validClust:
    PUSH DE ; save value
    PUSH BC ; save cluster number

    ; Read LBA_FAT1 + B into FAT_TABLE_BUFFER
    LD L, B
    LD H, 0x00
    LD BC, FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.LBA_FAT1
    LD DE, FAT_TMP_DWORD
    CALL MATH_ADD_WORD_TO_DWORD
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SDCARD_CS)
    LD BC, (FAT_TMP_DWORD + 2)
    LD DE, (FAT_TMP_DWORD)
    LD HL, FAT_TABLE_BUFFER
    CALL DISK_READ
    POP BC ; BC = cluster number
    POP DE ; DE = value to write
    JP C, .error

    ; Patch 16-bit entry at FAT_TABLE_BUFFER + (C * 2)
    PUSH BC
    LD L, C
    LD H, 0x00
    ADD HL, HL
    LD BC, FAT_TABLE_BUFFER
    ADD HL, BC
    LD (HL), E
    INC HL
    LD (HL), D
    POP BC ; B = sector offset

    ; Write updated sector to FAT1 (FAT_TMP_DWORD still holds LBA_FAT1 + B)
    PUSH BC
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SDCARD_CS)
    LD BC, (FAT_TMP_DWORD + 2)
    LD DE, (FAT_TMP_DWORD)
    LD HL, FAT_TABLE_BUFFER
    CALL DISK_WRITE
    POP BC
    JP C, .error

    ; Write updated sector to FAT2 (LBA_FAT2 + B)
    LD L, B
    LD H, 0x00
    LD BC, FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.LBA_FAT2
    LD DE, FAT_TMP_DWORD
    CALL MATH_ADD_WORD_TO_DWORD
    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SDCARD_CS)
    LD BC, (FAT_TMP_DWORD + 2)
    LD DE, (FAT_TMP_DWORD)
    LD HL, FAT_TABLE_BUFFER
    CALL DISK_WRITE
    JP C, .error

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
; FAT_FreeClusterChain
; Frees all clusters in a chain starting at BC (sets to 0x0000 in FAT1 & FAT2).
; * Uses FAT_TABLE_BUFFER (does NOT modify FAT_BUFFER).
; * Input:  BC = starting cluster (0 or 1 is a safe no-op)
; * Output: Carry clear on success, Carry set on error
; ------------------------------------------------------
FAT_FreeClusterChain:
    PUSH BC
    PUSH DE
    PUSH HL
.loop:
    LD A, B
    OR A
    JR NZ, .valid
    LD A, C
    CP 0x02
    JR C, .done
.valid:
    CALL FAT_GetNextCluster ; DE = next cluster, A = 0xFF if EOC
    JP C, .error
    PUSH AF ; save EOC flag
    PUSH DE ; save next cluster
    LD DE, 0x0000
    CALL FAT_SetClusterEntry
    POP DE ; next cluster
    POP HL ; H = saved A (EOC flag)
    JP C, .error
    LD A, H
    CP 0xFF
    JR Z, .done
    LD A, D
    OR E
    JR Z, .done ; guard against 0x0000 link
    LD B, D
    LD C, E
    JR .loop
.done:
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
; FAT_ZeroCluster
; Zeroes all SPC sectors of cluster HL on disk.
; * Clobbers FAT_BUFFER (fills with 0x00).
; * Input:  HL = cluster number (>= 2)
; * Output: Carry clear on success, Carry set on error
; ------------------------------------------------------
FAT_ZeroCluster:
    PUSH BC
    PUSH DE
    PUSH HL

    ; Get starting LBA in BCDE
    CALL FAT_GetLBAfromCluster
    LD (FAT_TMP_DWORD), DE
    LD (FAT_TMP_DWORD + 2), BC

    ; Fill FAT_BUFFER with 512 bytes of 0x00
    LD HL, FAT_BUFFER
    LD DE, FAT_BUFFER + 1
    LD BC, 511
    LD (HL), 0x00
    LDIR

    LD A, (FAT_MIRROR_DCB + FAT_DRIVE_CONTROL.SPC)
.zeroLoop:
    PUSH AF
    LD DE, (FAT_TMP_DWORD)
    LD BC, (FAT_TMP_DWORD + 2)
    CALL FAT_WriteSector
    JP C, .errorPop

    ; Increment FAT_TMP_DWORD by 1
    LD BC, FAT_TMP_DWORD
    LD DE, FAT_TMP_DWORD
    LD HL, 0x0001
    CALL MATH_ADD_WORD_TO_DWORD

    POP AF
    DEC A
    JR NZ, .zeroLoop

    XOR A ; Carry clear
    POP HL
    POP DE
    POP BC
    RET
.errorPop:
    POP AF
    SCF
    POP HL
    POP DE
    POP BC
    RET
    ENDIF ; FAT_READ_ONLY


; Get a SPC value (power of 2) in A, return the bit number for shift in A
FAT_GetSPCShift:
    PUSH BC
    LD B, 8
.shiftLoop:
    RLA
    JP C, .shiftFound
    DJNZ .shiftLoop
.noFound:
    SCF
    LD A, 0x00
    POP BC
    RET
.shiftFound:
    DEC B   
    LD A, B
    OR A
    POP BC
    RET



    ENDIF