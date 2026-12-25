; ==============================================================================
; smb2.asm - Super Mario Bros. 2 (World 1-1) 50 FPS V9938 Sprite & Parallax Demo
; Target: Z80 @ 10 MHz, Yamaha V9938 (SCREEN 4 / Graphic 3 + Mode 2 Sprites)
;
; Architecture for true locked 50.0 Hz (zero tearing, zero flicker):
;   - Active scan period:
;       1. Step 8.8 fixed-point Mario physics (accel, gravity, parabolic jumps)
;       2. Build 768-byte Name Table shadow buffer (3 parallax layers, 2px phases)
;   - VBlank period (7.68 ms):
;       3. Upload Mario's 8 hardware Mode 2 sprites (0.6 ms)
;       4. Stream 768-byte Name Table to VRAM 0x1800 (3.15 ms) -> 100% in VBlank!
;
; Controls (Keyboard or Serial):
;   SPACE   : Jump! (with 6-frame jump buffer & 5-frame coyote time)
;   A       : Toggle Auto-Demo / Manual SPACE mode
;   M       : Mute / Unmute YM3812 SMB2 Overworld music
;   Q / ESC : Cleanly silence YM3812, restore VDP Text 2 mode & return to Monitor v2
;
; Assemble with sjasmplus:
;   sjasmplus asm/video/smb2/smb2.asm --raw=asm/video/smb2/smb2.bin
; ==============================================================================

    ORG     0x4000
    JP      SMB2_MAIN

    INCLUDE "../../monitorv2/memoryMapv2.inc"
    INCLUDE "../../jumpTable.inc"

; ------------------------------------------------------------------------------
; Monitor v2 Constants & Jump Table Aliases
; ------------------------------------------------------------------------------
MMU_ROM_SELECT      EQU 0x00
MMU_RAM_SELECT      EQU 0x80

STREAM_OUT_VDP      EQU 0x02
STREAM_IN_SERIAL    EQU 0x10
STREAM_IN_KEYBOARD  EQU 0x20

ESC_KEY_CODE        EQU 0x1B

GetC                EQU JT_GetC
VDP_Clear_Screen    EQU JT_VDP_Clear_Screen
MMU_SetPage2        EQU JT_MMU_SetPage2

; ------------------------------------------------------------------------------
; Main Entry Point
; ------------------------------------------------------------------------------
SMB2_MAIN:
    DI

    ; Save STDIO config and enable non-blocking keyboard + serial input
    LD      A, (STDIO_STREAM_SELECT)
    LD      (SAVED_STDIO), A
    LD      A, STREAM_OUT_VDP | STREAM_IN_KEYBOARD | STREAM_IN_SERIAL
    LD      (STDIO_STREAM_SELECT), A
    XOR     A
    LD      (STDIO_DEAD_KEY), A

    ; 1. Initialize V9938 SCREEN 4 (Graphic 3), palette, patterns & sprites
    CALL    VDP_INIT_SMB2

    ; 2. Initialize Mario physics & YM3812 SMB2 Overworld music
    CALL    MARIO_INIT
    CALL    SMB2_MUSIC_INIT

    ; 3. Build initial frame and flush on first VBlank
    CALL    PARALLAX_BUILD_BUFFER
    CALL    VDP_WAIT_VBLANK
    CALL    MARIO_UPLOAD_SPRITES
    CALL    VDP_FLUSH_NAMETABLE

; ------------------------------------------------------------------------------
; Main Locked 50.0 Hz Animation + Music Loop!
; ------------------------------------------------------------------------------
SMB2_LOOP:
    ; Step 8.8 fixed-point physics, auto-jump AI & 3-layer parallax scroll
    CALL    MARIO_UPDATE_PHYSICS

    ; Build 768-byte Name Table shadow buffer in RAM (~0.3 ms)
    CALL    PARALLAX_BUILD_BUFFER

    ; Wait for VBlank, then stream sprites + Name Table (100% tear-free!)
    CALL    VDP_WAIT_VBLANK
    CALL    MARIO_UPLOAD_SPRITES
    CALL    VDP_FLUSH_NAMETABLE

    ; Advance 50 Hz YM3812 OPL2 SMB2 Overworld music (~0.2 ms in active scan!)
    CALL    SMB2_MUSIC_TICK

    ; Drain all pending non-blocking key events (zero input lag!)
.poll_keys:
    CALL    GetC
    OR      A
    JR      Z, SMB2_LOOP
    CP      ' '
    JR      Z, .do_jump
    CP      'a'
    JR      Z, .tog_auto
    CP      'A'
    JR      Z, .tog_auto
    CP      'm'
    JR      Z, .tog_mute
    CP      'M'
    JR      Z, .tog_mute
    CP      ESC_KEY_CODE
    JR      Z, SMB2_EXIT
    CP      'q'
    JR      Z, SMB2_EXIT
    CP      'Q'
    JR      Z, SMB2_EXIT
    JR      .poll_keys
.do_jump:
    CALL    MARIO_TRIGGER_JUMP
    JR      .poll_keys
.tog_auto:
    CALL    MARIO_TOGGLE_AUTO
    JR      .poll_keys
.tog_mute:
    CALL    SMB2_MUSIC_TOGGLE_MUTE
    JR      .poll_keys

; ------------------------------------------------------------------------------
; Clean Exit back to Monitor v2
; ------------------------------------------------------------------------------
SMB2_EXIT:
    DI
    CALL    SMB2_MUSIC_SILENCE
    CALL    VDP_WAIT_CE
    LD      C, 23
    XOR     A
    CALL    VDP_Write_Reg
    LD      C, 14
    XOR     A
    CALL    VDP_Write_Reg
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg

    ; Restore Monitor v2 Text 2 video mode from ROM Bank 1
    LD      A, 1
    LD      B, MMU_ROM_SELECT
    CALL    MMU_SetPage2
    CALL    0x8000
    LD      A, 2
    LD      B, MMU_RAM_SELECT
    CALL    MMU_SetPage2

    CALL    VDP_Clear_Screen
    LD      HL, 0x0000
    LD      (CURSOR_IDX), HL
    LD      A, (SAVED_STDIO)
    LD      (STDIO_STREAM_SELECT), A
    RET

SAVED_STDIO:        DB 0

; ------------------------------------------------------------------------------
; Modular Subsystems & Generated SCREEN 4 Assets
; ------------------------------------------------------------------------------
    INCLUDE "smb2_vdp.asm"
    INCLUDE "smb2_level.asm"
    INCLUDE "smb2_parallax.asm"
    INCLUDE "smb2_mario.asm"
    INCLUDE "smb2_music.asm"
    INCLUDE "smb2_assets.inc"
