; ------------------------------------------------------
; -                 FAST16.inc                         -
; -  Include for the structures linked to              -
; -                FAT 16 elements                     -
; ------------------------------------------------------

    
    IFNDEF __FAST16_INC__
    DEFINE __FAST16_INC__ 1



    STRUCT FAT_PARTITION_ENTRY
STATE   BYTE
BEGINING_HEAD    BYTE
BEGINING_CYLSEC WORD
TYPE    BYTE
END_HEAD BYTE
END_CYLSEC WORD
BEGINING_LBA  DWORD
SIZE    DWORD
    ENDS

    STRUCT FAT_MBR
EXEC_CODE   BLOCK 446 , 0x00
PARTITION1  FAT_PARTITION_ENTRY
PARTITION2  FAT_PARTITION_ENTRY
PARTITION3  FAT_PARTITION_ENTRY
PARTITION4  FAT_PARTITION_ENTRY
BOOT_SIG    WORD 0xAA55
    ENDS

    STRUCT FAT_BOOT_RECORD
JUMP    D24 ; Jump instruction to the boot code
OEM_NAME TEXT  8 ; OEM name
BYTES_PER_SECTOR WORD  ; Bytes per sector
SECTORS_PER_CLUSTER BYTE  ; Sectors per cluster
RESERVED_SECTORS WORD  ; Reserved sectors
FAT_COUNT BYTE  ; Number of FATs
MAX_ROOT_DIR_ENTRIES WORD  ; Maximum number of root directory entries
TOTAL_SECTORS WORD  ; Total sectors (for FAT12)
MEDIA_DESCRIPTOR BYTE  ; Media descriptor
FAT_SIZE WORD  ; Size of each FAT in sectors
SECTORS_PER_TRACK WORD  ; Sectors per track
HEAD_COUNT WORD ; Number of heads
HIDDEN_SECTORS DWORD  ; Hidden sectors
TOTAL_SECTORS_32 DWORD  ; Total sectors for FAT32 (not used in FAT16)
LOGICAL_NUM WORD  ; Logical drive Number
EXTENDED_SIGNATURE BYTE  ; Extended signature
VOLUME_ID DWORD  ; Volume ID (random value)
VOLUME_LABEL TEXT 11 ; Volume label
FAT_NAME TEXT 8 ; File system type
; EXEC_CODE   BLOCK 448, 0x00 ; Boot code (not used in this example)
; BOOT_SIG WORD 0xAA55 ; Boot signature
    ENDS

    STRUCT FAT_DIR_ENTRY
FILENAME    TEXT 8
EXTENSION   TEXT 3
ATTRIBUTE   BYTE
RESERVED    BYTE
CREATION    BYTE
CREA_TIME   WORD
CREA_DATE   WORD
LAST_ACCESS WORD
RESERVED2   WORD
LAST_MODIF_TIME WORD
LAST_MODIF_DATE WORD
START_CLUSTER   WORD
SIZE    DWORD
    ENDS


    STRUCT FAT_DRIVE_CONTROL
DRIVE_LETTER BYTE
MOUNTED BYTE
SDCARD_CS BYTE
VOL_LABEL TEXT 12
LBA_START DWORD
LBA_FAT1 DWORD ; = LBA_Start + Reserved_Sectors
LBA_FAT2 DWORD ; = LBA_FAT1 + Sectors_Per_FAT
LBA_ROOT DWORD ; = LBA_FAT2 + Sectors_Per_FAT
LBA_DATA_START DWORD ; = LBA_Root + Taille_du_Root_Dir
ROOT_DIR_SIZE WORD ; = (max root entries * 32)/512
SPC BYTE ; Sectors per Cluster
SPC_SHIFT BYTE ; number of shift to divide by SPC
MAX_CLUSTER_NB DWORD ; max number of clusters available for 
    ENDS


    STRUCT FS_STRUCT
DRIVE BYTE
DIR_CLUSTER WORD
CURR_CLUSTER WORD
CURR_SECTOR DWORD
CURR_SECTOR_IDX BYTE
CURR_ENTRY_IDX BYTE
    ENDS

    STRUCT FS_FILE
DRIVE           BYTE    ; Drive letter ('B' or 'C')
OPEN            BYTE    ; 0 = closed, 1 = open
MODE            BYTE    ; 0 = read, 1 = write
DIRTY           BYTE    ; 0 = clean, 1 = FAT_BUFFER has unflushed write data
START_CLUSTER   WORD    ; First cluster of file
CURR_CLUSTER    WORD    ; Current cluster being read/written
CURR_SECTOR     DWORD   ; Current LBA sector
CURR_SECTOR_IDX BYTE    ; Remaining sectors in current cluster (1..SPC)
SECTOR_OFFSET   WORD    ; Current byte offset inside FAT_BUFFER (0..512)
FILE_SIZE       DWORD   ; Total file size in bytes
BYTES_REMAINING DWORD   ; Remaining bytes to read
DIR_SECTOR      DWORD   ; LBA of directory entry (for write/close)
DIR_ENTRY_IDX   BYTE    ; Index (0..15) in directory sector (for write/close)
    ENDS


    ENDIF