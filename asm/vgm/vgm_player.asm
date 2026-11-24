; ==============================================================================
; vgm_player.asm - Standalone VGM Music Player for Z80 Homebrew Computer
; Target: Z80 @ 10 MHz, Yamaha V9938 (Text 2 Mode 80x24),
;         Yamaha YM3812 (OPL2) @ Port 0x50/0x51, Philips SAA1099 @ Port 0x30/0x31
; Assembler: sjmasmplus
; ==============================================================================

    ORG     0x4000                      ; Executable entry point (RAM Page 1)

    JP      PLAYER_MAIN

    INCLUDE "../lib/stdio.asm"
    INCLUDE "../monitorv2/memoryMapv2.inc"
    INCLUDE "vgm_chips.inc"
    INCLUDE "vgm_core.inc"
    INCLUDE "mandarin.inc"       ; 5 KB MegaRace Fractalian Space tune
;   INCLUDE "test_tune.inc"             ; Default embedded test song

; ------------------------------------------------------------------------------
; Strings and UI Messages
; ------------------------------------------------------------------------------
BANNER_LINE:
    DB "================================================================================", 0x0D, 0x0A, 0x00
HEADER_TITLE:
    DB "                  *** Z80 HOMEBREW COMPUTER - VGM PLAYER ***", 0x0D, 0x0A, 0x00
INFO_CHIP_YM:
    DB " Sound Engine   : Yamaha YM3812 (OPL2 FM) [Ports 0x50/0x51]", 0x0D, 0x0A, 0x00
INFO_CONTROLS:
    DB " Controls       : [SPACE] Pause | [L] Loop | [5] 50Hz | [6] 60Hz | [Q/ESC] Quit", 0x0D, 0x0A, 0x00
MSG_STATUS_PLAY:
    DB " [PLAYING] ", 0x00
MSG_STATUS_PAUSE:
    DB " [PAUSED]  ", 0x00
MSG_LOOP_ON:
    DB " Loop: ON  ", 0x00
MSG_LOOP_OFF:
    DB " Loop: OFF ", 0x00
MSG_MODE_50HZ:
    DB " [50Hz PAL] ", 0x00
MSG_MODE_60HZ:
    DB " [60Hz NTSC]", 0x00
MSG_QUIT:
    DB 0x0D, 0x0A, 0x0A, " Stopping playback. Sound chips silenced.", 0x0D, 0x0A, 0x00
MSG_FINISHED:
    DB 0x0D, 0x0A, 0x0A, " Song playback finished.", 0x0D, 0x0A, 0x00
LABEL_TIME:
    DB " Time: ", 0x00

; ------------------------------------------------------------------------------
; Main Program Entry Point
; ------------------------------------------------------------------------------
PLAYER_MAIN:
    ; 1. Save original STDIO stream configuration to restore on exit
    LD      A, (STDIO_STREAM_SELECT)
    LD      (SAVED_STDIO_SELECT), A

    ; Disable Serial input and output during playback:
    ; Enable ONLY V9938 screen output and native matrix keyboard input
    LD      A, STREAM_OUT_VDP | STREAM_IN_KEYBOARD
    LD      (STDIO_STREAM_SELECT), A
    XOR     A
    LD      (STDIO_DEAD_KEY), A

    ; 2. Clear Screen
    CALL    VDP_Clear_Screen
    LD      HL, 0x0000
    LD      (CURSOR_IDX), HL

    ; 3. Print Banner and UI
    LD      HL, (CURSOR_IDX)
    LD      DE, BANNER_LINE
    CALL    PutS
    LD      DE, HEADER_TITLE
    CALL    PutS
    LD      DE, BANNER_LINE
    CALL    PutS

    ; 4. Initialize VGM Core with Embedded or Loaded Tune
    ; Point HL to the VGM file start
    LD      HL, VGM_DATA_STREAM
;   LD      HL, TEST_VGM_DATA
    CALL    VGM_INIT
    JR      NC, .init_ok

    ; Header Error: restore original STDIO config before returning
    LD      A, (SAVED_STDIO_SELECT)
    LD      (STDIO_STREAM_SELECT), A

    LD      HL, (CURSOR_IDX)
    LD      DE, ERR_VGM_INVALID
    CALL    PutS_LN
    LD      (CURSOR_IDX), HL
    RET

.init_ok:
    ; 5. Print Detected Sound Chip Info
    LD      HL, (CURSOR_IDX)
    LD      DE, INFO_CHIP_YM
    CALL    PutS

    LD      DE, INFO_CONTROLS
    CALL    PutS
    LD      DE, BANNER_LINE
    CALL    PutS_LN
    LD      (CURSOR_IDX), HL

    ; Save line cursor for the status line
    LD      (STATUS_LINE_CURSOR), HL

    ; Initial UI paint
    CALL    UPDATE_DISPLAY

; ------------------------------------------------------------------------------
; Main Playback Loop
; ------------------------------------------------------------------------------
PLAY_LOOP:
    ; 1. Play one audio frame if active and not paused
    LD      A, (VGM_PLAYING)
    OR      A
    JP      Z, .song_ended

    LD      A, (VGM_PAUSED)
    OR      A
    JR      NZ, .skip_audio_dispatch

    CALL    VGM_PLAY_FRAME
    CP      0x01
    JP      Z, .song_ended

.skip_audio_dispatch:
    ; 2. Wait for V9938 Vertical Blank (exact 50Hz/60Hz frame pacing)
    CALL    VGM_WAIT_VBLANK

    ; 3. Refresh Real-Time UI on screen (every 10 frames to keep serial/VRAM light)
    LD      A, (DISPLAY_TICK)
    INC     A
    LD      (DISPLAY_TICK), A
    CP      10                          ; Update screen ~5 times per second
    JR      C, .skip_display_update
    XOR     A
    LD      (DISPLAY_TICK), A
    CALL    UPDATE_DISPLAY
.skip_display_update:

    ; 4. Poll Keyboard / Serial Input (Non-blocking GetC)
    CALL    GetC
    OR      A
    JP      Z, PLAY_LOOP                ; No key pressed, loop

    ; Check ' ' (Space) -> Pause / Resume
    CP      ' '
    JR      Z, .handle_pause

    ; Check 'L' or 'l' -> Toggle Looping
    CP      'l'
    JR      Z, .handle_loop
    CP      'L'
    JR      Z, .handle_loop

    ; Check '5' or 'P' / 'p' -> Switch to 50 Hz (PAL, 882 samples/frame)
    CP      '5'
    JR      Z, .handle_50hz
    CP      'p'
    JR      Z, .handle_50hz
    CP      'P'
    JR      Z, .handle_50hz

    ; Check '6' or 'N' / 'n' -> Switch to 60 Hz (NTSC, 735 samples/frame)
    CP      '6'
    JR      Z, .handle_60hz
    CP      'n'
    JR      Z, .handle_60hz
    CP      'N'
    JR      Z, .handle_60hz

    ; Check 'Q', 'q', or ESC (0x1B) -> Quit
    CP      'q'
    JR      Z, .handle_quit
    CP      'Q'
    JR      Z, .handle_quit
    CP      0x1B
    JR      Z, .handle_quit

    JP      PLAY_LOOP

; ------------------------------------------------------------------------------
; Key Actions
; ------------------------------------------------------------------------------
.handle_pause:
    LD      A, (VGM_PAUSED)
    XOR     0x01                        ; Toggle pause state
    LD      (VGM_PAUSED), A
    OR      A
    JR      Z, .resume
    CALL    VGM_PAUSE_AUDIO             ; Cleanly mute notes on pause (preserves instruments)
    JR      .pause_done
.resume:
    CALL    VGM_RESUME_AUDIO            ; Restore active voices & instruments on resume
.pause_done:
    CALL    UPDATE_DISPLAY
    JP      PLAY_LOOP

.handle_loop:
    LD      A, (VGM_LOOP_ENABLED)
    XOR     0x01
    LD      (VGM_LOOP_ENABLED), A
    CALL    UPDATE_DISPLAY
    JP      PLAY_LOOP

.handle_50hz:
    LD      HL, SAMPLES_PER_FRAME_50HZ
    LD      (VGM_SAMPLES_PER_FRAME), HL
    CALL    UPDATE_DISPLAY
    JP      PLAY_LOOP

.handle_60hz:
    LD      HL, SAMPLES_PER_FRAME_60HZ
    LD      (VGM_SAMPLES_PER_FRAME), HL
    CALL    UPDATE_DISPLAY
    JP      PLAY_LOOP

.handle_quit:
    CALL    VGM_SILENCE_ALL
    ; Restore original STDIO config
    LD      A, (SAVED_STDIO_SELECT)
    LD      (STDIO_STREAM_SELECT), A

    LD      HL, (CURSOR_IDX)
    LD      DE, MSG_QUIT
    CALL    PutS_LN
    LD      (CURSOR_IDX), HL
    RET

.song_ended:
    CALL    VGM_SILENCE_ALL
    ; Restore original STDIO config
    LD      A, (SAVED_STDIO_SELECT)
    LD      (STDIO_STREAM_SELECT), A

    LD      HL, (CURSOR_IDX)
    LD      DE, MSG_FINISHED
    CALL    PutS_LN
    LD      (CURSOR_IDX), HL
    RET

; ------------------------------------------------------------------------------
; UPDATE_DISPLAY
; Rewrites the status line in-place with elapsed time, status, and loop state.
; ------------------------------------------------------------------------------
UPDATE_DISPLAY:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL

    ; Return cursor to status line position
    LD      HL, (STATUS_LINE_CURSOR)
    LD      (CURSOR_IDX), HL

    ; Print Play/Pause status
    LD      A, (VGM_PAUSED)
    OR      A
    JR      Z, .disp_play
    LD      DE, MSG_STATUS_PAUSE
    JR      .print_st
.disp_play:
    LD      DE, MSG_STATUS_PLAY
.print_st:
    CALL    PutS

    ; Print Time Label
    LD      DE, LABEL_TIME
    CALL    PutS

    ; Print Elapsed Minutes (Seconds / 60)
    LD      BC, (VGM_SEC_ELAPSED)
    LD      A, C                        ; Low byte of seconds
    LD      B, 0
.min_loop:
    CP      60
    JR      C, .min_done
    SUB     60
    INC     B
    JR      .min_loop
.min_done:
    PUSH    AF                          ; Save remaining seconds (0..59)
    LD      A, B                        ; Minutes in A
    CALL    PRINT_DEC2                  ; Print MM
    LD      A, ':'
    CALL    PutC
    POP     AF                          ; Seconds in A
    CALL    PRINT_DEC2                  ; Print SS

    ; Print Looping status
    LD      A, (VGM_LOOP_ENABLED)
    OR      A
    JR      Z, .disp_loop_off
    LD      DE, MSG_LOOP_ON
    JR      .print_lp
.disp_loop_off:
    LD      DE, MSG_LOOP_OFF
.print_lp:
    CALL    PutS

    ; Print Mode (50Hz vs 60Hz)
    LD      A, (VGM_SAMPLES_PER_FRAME + 1)
    CP      0x03                        ; High byte of 882 is 0x03
    JR      Z, .disp_50hz
    LD      DE, MSG_MODE_60HZ
    JR      .print_mode
.disp_50hz:
    LD      DE, MSG_MODE_50HZ
.print_mode:
    CALL    PutS

    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

; ------------------------------------------------------------------------------
; PRINT_DEC2
; Prints a 2-digit decimal number in A (00 - 99) to output stream.
; ------------------------------------------------------------------------------
PRINT_DEC2:
    PUSH    AF
    PUSH    BC
    LD      B, 0
.div10:
    CP      10
    JR      C, .done10
    SUB     10
    INC     B
    JR      .div10
.done10:
    PUSH    AF                          ; Save units
    LD      A, B
    ADD     A, '0'
    CALL    PutC                        ; Print tens digit
    POP     AF                          ; Restore units
    ADD     A, '0'
    CALL    PutC                        ; Print units digit
    POP     BC
    POP     AF
    RET

; ------------------------------------------------------------------------------
; VGM_WAIT_VBLANK
; Waits for Yamaha V9938 Vertical Blanking signal (Status Register 0, bit 7).
; Explicitly forces Status Register 0 pointer (R#15 = 0) so Port 0x41 always
; reads the hardware Frame flag.
; ------------------------------------------------------------------------------
VGM_WAIT_VBLANK:
    PUSH    AF

    ; 1. Ensure V9938 Register 15 is set to 0 (Select Status Register S#0)
    LD      A, 0
    OUT     (VRAM_ADDR), A
    LD      A, 15 | 0x80                ; Register 15 setup
    OUT     (VRAM_ADDR), A

    ; 2. Clear any pending flag from previous frame
    IN      A, (VDP_STAT_REG)

.wait_frame:
    IN      A, (VDP_STAT_REG)
    AND     0x80                        ; Test bit 7 (VBLANK / Frame flag)
    JR      Z, .wait_frame

    POP     AF
    RET

; ------------------------------------------------------------------------------
; State Variables
; ------------------------------------------------------------------------------
STATUS_LINE_CURSOR:     DW  0x0000
DISPLAY_TICK:           DB  0x00
SAVED_STDIO_SELECT:     DB  STREAM_OUT_VDP | STREAM_OUT_SERIAL | STREAM_IN_KEYBOARD | STREAM_IN_SERIAL

ERR_VGM_INVALID:
    DB " ERROR: Invalid VGM file header (missing 'Vgm ' signature).", 0x0D, 0x0A, 0x00

    END
