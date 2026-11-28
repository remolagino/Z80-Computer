
    IFNDEF __MEMORY_MAP__
    DEFINE __MEMORY_MAP__ 1

    MACRO CALL_HL 
        RST 0x10
    ENDM

    include "../lib/FAT16.inc"

; ====== STACK Address ======
STACK_TOP EQU 0xFF00 ; adresse de la pile (top of stack)

; ============ MONITOR RAM START Address ==============
MONITOR_RAM_START EQU 0xC000 ; Start of RAM (block 4 of MMU)- variables area 
PROGRAM_BASE_ADDRESS EQU 0x4000 ; Block 2 of the MMU

; =============== INTERRUPT ROUTINE ADDRESS ============
INTERRUPT_VECTOR EQU MONITOR_RAM_START

; ============== File System Type ================
FS_SERIAL EQU 0x00
FS_SDCARD EQU 0x01
FS_EEPROM EQU 0x02
FS_START EQU MONITOR_RAM_START + 2
DRIVE_LETTER EQU FS_START  ; contains the letter of the drive
FILE_SYSTEM EQU DRIVE_LETTER + 0x01 ; contains the type of the filesystem
FS_CMD_CWD EQU FILE_SYSTEM + 0x01 ; address to the cwd command
FS_CMD_CD EQU FS_CMD_CWD + 0x02
FS_CMD_LS EQU FS_CMD_CD + 0x02
FS_CMD_RUN EQU FS_CMD_LS + 0x02
FS_CMD_CAT EQU FS_CMD_RUN + 0x02
FS_END EQU FS_CMD_CAT + 0x02

; ======= Line Edit Variables =======
LINE_EDIT_START EQU FS_END  ; start of line edit variables
LINE_EDIT_LINESTART EQU LINE_EDIT_START + 0x00 ; start of the line on the screen (word)
LINE_EDIT_INSERT_MODE EQU LINE_EDIT_LINESTART + 0x02 ; insert mode (0 = overwrite, 1 = insert)
LINE_EDIT_BUFFER_ADDRESS EQU LINE_EDIT_INSERT_MODE + 0x01 ; buffer address
LINE_EDIT_BUFFER_SIZE EQU 75  ; buffer size (75 bytes) including leading 0x00
LINE_EDIT_BUFFER_END EQU LINE_EDIT_BUFFER_ADDRESS + LINE_EDIT_BUFFER_SIZE ; end of buffer

; ======= Keyboard Variables =======
KEYBOARD_RAM_START EQU LINE_EDIT_BUFFER_END + 0x0010 ; Start of Keyboard RAM area
    include "../lib/keyboard_memoryMap.inc"

; ======= STDIO Variables =======
STDIO_MEMORY_START EQU KEYBOARD_RAM_END + 10; start of stdio memory area
STDIO_STREAM_SELECT EQU STDIO_MEMORY_START
STDIO_DEAD_KEY EQU STDIO_STREAM_SELECT + 1
CURSOR_IDX EQU STDIO_DEAD_KEY +1 ; word
STDIO_SCROLL_MEMORY EQU CURSOR_IDX + 2
STDIO_SCROLL_MEMORY_SIZE EQU 128 ; size of stdio memory area
STDIO_MEMORY_END EQU STDIO_SCROLL_MEMORY + STDIO_SCROLL_MEMORY_SIZE ; end of stdio memory area

; ======== PIO Port SPI & I2C - Variables =========
PIO_PORT_A_STATUS EQU STDIO_MEMORY_END
PIO_PORT_B_STATUS EQU PIO_PORT_A_STATUS + 1
PIO_MEMORY_END EQU PIO_PORT_B_STATUS + 1

; ======== FS API ===========
FS_CONTEXT EQU PIO_MEMORY_END
FS_FILENAME_PREP EQU FS_CONTEXT + FS_STRUCT ; need 12 chars
FS_FILE_HANDLE EQU FS_FILENAME_PREP + 0x10
FS_RD_REQ EQU FS_FILE_HANDLE + FS_FILE       ; 2B: remaining requested bytes (read/write)
FS_RD_TOTAL EQU FS_RD_REQ + 2                ; 2B: total bytes transferred (read/write)
FS_RD_DEST EQU FS_RD_TOTAL + 2               ; 2B: current RAM pointer (dest/src)
FS_RD_CHUNK EQU FS_RD_DEST + 2               ; 2B: current LDIR chunk size (1..512)
FS_TMP_PARENT_CLUST EQU FS_RD_CHUNK + 2      ; 2B: parent dir cluster (create/mkdir/rmdir)
FS_TMP_LEAF_PTR EQU FS_TMP_PARENT_CLUST + 2  ; 2B: pointer to leaf filename token
FS_TMP_NEW_CLUST EQU FS_TMP_LEAF_PTR + 2     ; 2B: newly allocated cluster
FS_TMP_DIR_SECTOR EQU FS_TMP_NEW_CLUST + 2   ; 4B: saved dir entry LBA
FS_TMP_DIR_IDX EQU FS_TMP_DIR_SECTOR + 4     ; 1B: saved dir entry index (0..15)
FS_TMP_TARGET_CLUST EQU FS_TMP_DIR_IDX + 1   ; 2B: saved target cluster (delete/rmdir)
FS_FILE_HANDLE_2 EQU FS_TMP_TARGET_CLUST + 2 ; secondary file handle for streaming copy
FSAPI_END EQU FS_FILE_HANDLE_2 + FS_FILE

; ====== FAT 16 ========
FAT_RAM_START EQU FSAPI_END
FAT_DCB_B EQU FAT_RAM_START
FAT_DCB_C EQU FAT_DCB_B + FAT_DRIVE_CONTROL
FAT_MIRROR_DCB EQU FAT_DCB_C + FAT_DRIVE_CONTROL

FAT_TMP_DWORD EQU FAT_MIRROR_DCB + FAT_DRIVE_CONTROL
FAT_BUFFER EQU FAT_TMP_DWORD + 4 ; 0x200 - size of data/dir sector
FAT_TABLE_BUFFER EQU FAT_BUFFER + 0x200 ; 0x200 - dedicated FAT table sector buffer
FAT_END EQU FAT_TABLE_BUFFER + 0x200

; ====== FAT SHELL CMD (Slot 3 RAM) ========
SHELL_DRIVE_LETTER EQU FAT_END                        ; 1B
SHELL_CURRENT_DIR_C EQU SHELL_DRIVE_LETTER + 1        ; 2B
SHELL_CURRENT_DIR_B EQU SHELL_CURRENT_DIR_C + 2       ; 2B
SHELL_CURRENT_DIR_ADDR EQU SHELL_CURRENT_DIR_B + 2    ; 2B
SHELL_START_PATH_C EQU SHELL_CURRENT_DIR_ADDR + 2     ; 1B (0x00 sentinel)
SHELL_CANONICAL_PATH_C EQU SHELL_START_PATH_C + 1     ; 256B
SHELL_START_PATH_B EQU SHELL_CANONICAL_PATH_C + 0x100 ; 1B (0x00 sentinel)
SHELL_CANONICAL_PATH_B EQU SHELL_START_PATH_B + 1     ; 256B
SHELL_CANONICAL_PATH_ADDR EQU SHELL_CANONICAL_PATH_B + 0x100 ; 2B
SHELL_CMD_PARAM_ADDR EQU SHELL_CANONICAL_PATH_ADDR + 2 ; 2B
SHELL_OUT_ADDR EQU SHELL_CMD_PARAM_ADDR + 2           ; 2B
SHELL_WRITE_LEN EQU SHELL_OUT_ADDR + 2                ; 2B (for FAT_CMD_WRITE)
SHELL_TMPBCD EQU SHELL_WRITE_LEN + 2                  ; 5B
SHELL_TMP_STRING EQU SHELL_TMPBCD + 5                 ; 256B
SHELL_CP_LEAF EQU SHELL_TMP_STRING + 0x100            ; 64B: leaf filename for cp (supports long A: names)
SHELL_CP_DST_DIR EQU SHELL_CP_LEAF + 64               ; 2B: target dir cluster for cp
SHELL_CP_FLAG EQU SHELL_CP_DST_DIR + 2                ; 1B: first-chunk reload flag
SERFS_REM_SIZE EQU SHELL_CP_FLAG + 1                  ; 4B: remaining byte count for SerFS get
FAT_CMD_RAM_END EQU SERFS_REM_SIZE + 4

; ======= Working Memory =======
WORKING_MEMORY_START EQU FAT_CMD_RAM_END ; start of working memory

    ENDIF ; __MONITOR_INC__
    