; ==============================================================================
; vgm_core.inc - Core VGM File Parser & Command Dispatch Engine
; Supported chips: Yamaha YM3812 (OPL2) and Philips SAA1099
; Fixed: Sample-accurate delay budgeting and multi-frame wait handling
; ==============================================================================

    IFNDEF __VGM_CORE__
    DEFINE __VGM_CORE__ 1

    INCLUDE "vgm_chips.inc"

; ------------------------------------------------------------------------------
; VGM Header Constants & Offsets
; ------------------------------------------------------------------------------
VGM_MAGIC_OFFSET        EQU 0x00        ; 4 bytes: "Vgm "
VGM_EOF_OFFSET          EQU 0x04        ; 4 bytes
VGM_VERSION_OFFSET      EQU 0x08        ; 4 bytes: e.g. 0x00000150
VGM_GD3_OFFSET          EQU 0x14        ; 4 bytes: offset to GD3 metadata
VGM_TOTAL_SAMPLES_OFF   EQU 0x18        ; 4 bytes: total samples @ 44.1kHz
VGM_LOOP_OFFSET         EQU 0x1C        ; 4 bytes: loop offset (from 0x1C)
VGM_LOOP_SAMPLES_OFF    EQU 0x20        ; 4 bytes: loop duration in samples
VGM_RATE_OFFSET         EQU 0x24        ; 4 bytes: frame rate (50/60Hz or 0)
VGM_DATA_OFFSET         EQU 0x34        ; 4 bytes: data stream offset (from 0x34)
VGM_YM3812_CLOCK_OFF    EQU 0x50        ; 4 bytes: YM3812 clock frequency
VGM_SAA1099_CLOCK_OFF   EQU 0x90        ; 4 bytes: SAA1099 clock frequency

; Frame Sample Rates (at 44.1 kHz audio sample clock)
SAMPLES_PER_FRAME_50HZ  EQU 882         ; 44100 / 50 (PAL standard)
SAMPLES_PER_FRAME_60HZ  EQU 735         ; 44100 / 60 (NTSC standard)

; ------------------------------------------------------------------------------
; Playback State Variables
; ------------------------------------------------------------------------------
VGM_STREAM_START:       DW  0x0000      ; Absolute start of audio stream
VGM_STREAM_PTR:         DW  0x0000      ; Current read pointer in stream
VGM_LOOP_PTR:           DW  0x0000      ; Target address for loop (0 if no loop)

VGM_PLAYING:            DB  0x00        ; 1 = active, 0 = stopped
VGM_PAUSED:             DB  0x00        ; 1 = paused, 0 = running
VGM_LOOP_ENABLED:       DB  0x01        ; 1 = loop enabled, 0 = play once

VGM_HAS_YM3812:         DB  0x00        ; 1 if YM3812 clock present
VGM_HAS_SAA1099:        DB  0x00        ; 1 if SAA1099 clock present

; Timing & Sample Budget Variables
VGM_SAMPLES_PER_FRAME:  DW  SAMPLES_PER_FRAME_50HZ ; Current frame budget (882 or 735)
VGM_WAIT_SAMPLES:       DW  0x0000      ; Pending samples to wait across future frames
VGM_FRAME_BUDGET:       DW  0x0000      ; Samples remaining to satisfy current frame
VGM_FRAME_COUNTER:      DW  0x0000      ; Total frames elapsed
VGM_SEC_ELAPSED:        DW  0x0000      ; Elapsed playback time in seconds
VGM_SEC_TOTAL:          DW  0x0000      ; Total duration in seconds

; ------------------------------------------------------------------------------
; VGM_INIT
; Parses the VGM header at address (HL).
; Returns:
;   Carry Flag CLEAR (NC) on success.
;   Carry Flag SET (C) if header is invalid.
; ------------------------------------------------------------------------------
VGM_INIT:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    IX

    PUSH    HL
    POP     IX                          ; IX = Pointer to start of VGM file

    ; 1. Verify "Vgm " magic identification
    LD      A, (IX + VGM_MAGIC_OFFSET + 0)
    CP      'V'
    JP      NZ, .invalid_header
    LD      A, (IX + VGM_MAGIC_OFFSET + 1)
    CP      'g'
    JP      NZ, .invalid_header
    LD      A, (IX + VGM_MAGIC_OFFSET + 2)
    CP      'm'
    JP      NZ, .invalid_header
    LD      A, (IX + VGM_MAGIC_OFFSET + 3)
    CP      ' '
    JP      NZ, .invalid_header

    ; 2. Determine Data Stream Start Address
    ; Offset at 0x34 is relative to 0x34. If 0, data starts at 0x40.
    LD      E, (IX + VGM_DATA_OFFSET + 0)
    LD      D, (IX + VGM_DATA_OFFSET + 1)
    LD      A, D
    OR      E
    JR      NZ, .has_custom_data_offset
    ; Default offset: file_start + 0x40
    PUSH    IX
    POP     HL
    LD      DE, 0x0040
    ADD     HL, DE
    JR      .save_data_start

.has_custom_data_offset:
    ; Data start = file_start + 0x34 + offset
    PUSH    IX
    POP     HL
    LD      BC, 0x0034
    ADD     HL, BC
    ADD     HL, DE

.save_data_start:
    LD      (VGM_STREAM_START), HL
    LD      (VGM_STREAM_PTR), HL

    ; 3. Determine Loop Address
    ; Loop offset at 0x1C is relative to 0x1C. If 0, no loop.
    LD      E, (IX + VGM_LOOP_OFFSET + 0)
    LD      D, (IX + VGM_LOOP_OFFSET + 1)
    LD      A, D
    OR      E
    JR      Z, .no_loop
    PUSH    IX
    POP     HL
    LD      BC, 0x001C
    ADD     HL, BC
    ADD     HL, DE
    LD      (VGM_LOOP_PTR), HL
    JR      .check_chips
.no_loop:
    LD      HL, 0x0000
    LD      (VGM_LOOP_PTR), HL

.check_chips:
    ; 4. Check Chip Clocks
    ; YM3812 at offset 0x50
    LD      A, (IX + VGM_YM3812_CLOCK_OFF + 0)
    OR      (IX + VGM_YM3812_CLOCK_OFF + 1)
    OR      (IX + VGM_YM3812_CLOCK_OFF + 2)
    OR      (IX + VGM_YM3812_CLOCK_OFF + 3)
    JR      Z, .no_ym
    LD      A, 0x01
    LD      (VGM_HAS_YM3812), A
    JR      .check_saa
.no_ym:
    XOR     A
    LD      (VGM_HAS_YM3812), A

.check_saa:
    ; SAA1099 at offset 0x90 (> 127 bytes, use HL access)
    PUSH    IX
    POP     HL
    LD      DE, VGM_SAA1099_CLOCK_OFF
    ADD     HL, DE
    LD      A, (HL)
    INC     HL
    OR      (HL)
    INC     HL
    OR      (HL)
    INC     HL
    OR      (HL)
    JR      Z, .no_saa
    LD      A, 0x01
    LD      (VGM_HAS_SAA1099), A
    JR      .calc_duration
.no_saa:
    XOR     A
    LD      (VGM_HAS_SAA1099), A

.calc_duration:
    ; Approximate total duration display
    LD      L, (IX + VGM_TOTAL_SAMPLES_OFF + 0)
    LD      H, (IX + VGM_TOTAL_SAMPLES_OFF + 1)
    LD      (VGM_SEC_TOTAL), HL

    ; 5. Reset Timing & State
    CALL    VGM_SILENCE_ALL

    XOR     A
    LD      (VGM_PAUSED), A
    LD      HL, 0x0000
    LD      (VGM_WAIT_SAMPLES), HL
    LD      (VGM_FRAME_BUDGET), HL
    LD      (VGM_FRAME_COUNTER), HL
    LD      (VGM_SEC_ELAPSED), HL

    LD      A, 0x01
    LD      (VGM_PLAYING), A            ; Active playback

    POP     IX
    POP     DE
    POP     BC
    POP     AF
    OR      A                           ; Clear carry (success)
    RET

.invalid_header:
    POP     IX
    POP     DE
    POP     BC
    POP     AF
    SCF                                 ; Set carry (error)
    RET

; ------------------------------------------------------------------------------
; VGM_PLAY_FRAME
; Interprets the stream to satisfy exactly 1 frame's worth of sample delays.
; Handles multi-frame pauses (e.g. 0x61 65535) and sub-frame delays accurately.
; Returns:
;   A = 0 if still playing.
;   A = 1 if song finished (EOF reached and not looping).
; ------------------------------------------------------------------------------
VGM_PLAY_FRAME:
    LD      A, (VGM_PLAYING)
    OR      A
    JR      NZ, .check_pause
    LD      A, 0x01
    RET

.check_pause:
    LD      A, (VGM_PAUSED)
    OR      A
    JR      Z, .check_wait
    XOR     A
    RET                                 ; Paused: do nothing this frame

.check_wait:
    ; 1. Check if we already have pending wait samples from a previous command
    LD      HL, (VGM_WAIT_SAMPLES)
    LD      DE, (VGM_SAMPLES_PER_FRAME)
    OR      A                           ; Clear carry
    SBC     HL, DE                      ; HL = WAIT_SAMPLES - SAMPLES_PER_FRAME
    JR      C, .need_more_samples

    ; We had enough samples to wait another full frame!
    LD      (VGM_WAIT_SAMPLES), HL      ; Save remaining wait samples
    CALL    .advance_timer
    XOR     A                           ; Frame satisfied!
    RET

.need_more_samples:
    ; We need to consume additional samples from the VGM stream.
    ; Amount needed = (SAMPLES_PER_FRAME - old_WAIT_SAMPLES) = -HL
    EX      DE, HL                      ; DE = negative difference
    LD      HL, 0
    OR      A
    SBC     HL, DE                      ; HL = positive budget needed this frame
    LD      (VGM_FRAME_BUDGET), HL

    ; Clear pending wait samples (now converted into budget)
    LD      HL, 0
    LD      (VGM_WAIT_SAMPLES), HL

    ; 2. Fetch opcodes from stream until budget is satisfied
    LD      HL, (VGM_STREAM_PTR)

.parse_loop:
    LD      A, (HL)                     ; Read opcode byte
    INC     HL

    ; --- Opcode 0x5A: YM3812 (OPL2) write ---
    CP      0x5A
    JP      Z, .cmd_ym3812

    ; --- Opcode 0xD1: SAA1099 write ---
    CP      0xD1
    JP      Z, .cmd_saa1099

    ; --- Opcode 0x62: Wait 735 samples (60Hz frame) ---
    CP      0x62
    JR      Z, .cmd_wait_60hz

    ; --- Opcode 0x63: Wait 882 samples (50Hz frame) ---
    CP      0x63
    JR      Z, .cmd_wait_50hz

    ; --- Opcode 0x61: Wait n samples ---
    CP      0x61
    JP      Z, .cmd_wait_n

    ; --- Opcode 0x70 - 0x7F: Wait 1..16 samples ---
    CP      0x70
    JR      C, .check_eof
    CP      0x80
    JP      C, .cmd_wait_short

.check_eof:
    ; --- Opcode 0x66: End of Sound Data ---
    CP      0x66
    JP      Z, .cmd_end_of_data

    ; --- Opcode 0x67: Data Block ---
    CP      0x67
    JP      Z, .cmd_data_block

    ; --- Skip Unhandled Opcodes by Size Category ---
    CP      0x51
    JR      C, .skip_1_byte
    CP      0xC0
    JR      C, .skip_2_bytes
    CP      0xE0
    JR      C, .skip_3_bytes
    JR      .skip_4_bytes

; ------------------------------------------------------------------------------
; Register Write Handlers
; ------------------------------------------------------------------------------
.cmd_ym3812:
    LD      A, (HL)                     ; Register address
    INC     HL
    LD      C, (HL)                     ; Data value
    INC     HL
    CALL    VGM_YM3812_WRITE
    JP      .parse_loop

.cmd_saa1099:
    LD      A, (HL)                     ; Register address
    INC     HL
    LD      C, (HL)                     ; Data value
    INC     HL
    CALL    VGM_SAA1099_WRITE
    JP      .parse_loop

; ------------------------------------------------------------------------------
; Delay Handlers
; ------------------------------------------------------------------------------
.cmd_wait_60hz:
    LD      BC, SAMPLES_PER_FRAME_60HZ
    JP      .add_delay

.cmd_wait_50hz:
    LD      BC, SAMPLES_PER_FRAME_50HZ
    JP      .add_delay

.cmd_wait_short:
    AND     0x0F
    INC     A
    LD      C, A
    LD      B, 0
    JP      .add_delay

.cmd_wait_n:
    LD      C, (HL)                     ; Low byte of samples
    INC     HL
    LD      B, (HL)                     ; High byte of samples
    INC     HL
    ; Fall-through to .add_delay

.add_delay:
    ; BC = samples to add from current command
    ; DE = current frame budget remaining
    LD      DE, (VGM_FRAME_BUDGET)
    PUSH    HL                          ; Save stream pointer HL!

    ; Test if BC >= DE (did we meet or exceed the frame budget?)
    LD      H, B
    LD      L, C                        ; HL = BC
    OR      A                           ; Clear carry
    SBC     HL, DE                      ; HL = delay - budget
    JR      C, .budget_not_met

    ; --- Budget is met! ---
    ; HL contains any leftover samples to wait in future frames
    LD      (VGM_WAIT_SAMPLES), HL
    POP     HL                          ; Restore stream pointer HL
    LD      (VGM_STREAM_PTR), HL        ; Save updated stream pointer
    CALL    .advance_timer
    XOR     A                           ; Return 0 (frame complete)
    RET

.budget_not_met:
    ; The delay was smaller than remaining budget.
    ; New remaining budget = DE - BC = -HL
    EX      DE, HL                      ; DE = negative difference
    LD      HL, 0
    OR      A
    SBC     HL, DE                      ; HL = positive remaining budget
    LD      (VGM_FRAME_BUDGET), HL
    POP     HL                          ; Restore stream pointer HL
    JP      .parse_loop                 ; Continue parsing next commands

; ------------------------------------------------------------------------------
; Skip Routines
; ------------------------------------------------------------------------------
.cmd_data_block:
    INC     HL                          ; Skip compatibility byte (0x66)
    INC     HL                          ; Skip type
    LD      E, (HL)
    INC     HL
    LD      D, (HL)
    INC     HL
    INC     HL
    INC     HL
    ADD     HL, DE                      ; Skip payload
    JP      .parse_loop

.skip_1_byte:
    INC     HL
    JP      .parse_loop
.skip_2_bytes:
    INC     HL
    INC     HL
    JP      .parse_loop
.skip_3_bytes:
    INC     HL
    INC     HL
    INC     HL
    JP      .parse_loop
.skip_4_bytes:
    INC     HL
    INC     HL
    INC     HL
    INC     HL
    JP      .parse_loop

; ------------------------------------------------------------------------------
; End of Data Handler
; ------------------------------------------------------------------------------
.cmd_end_of_data:
    LD      A, (VGM_LOOP_ENABLED)
    OR      A
    JR      Z, .stop_playback

    LD      DE, (VGM_LOOP_PTR)
    LD      A, D
    OR      E
    JR      Z, .stop_playback

    ; Loop back to loop point
    LD      HL, DE
    JP      .parse_loop

.stop_playback:
    XOR     A
    LD      (VGM_PLAYING), A
    CALL    VGM_SILENCE_ALL
    LD      A, 0x01                     ; Signal song finished
    RET

; ------------------------------------------------------------------------------
; Internal Timer Helper
; Updates frame counter and increments seconds according to current frame rate.
; ------------------------------------------------------------------------------
.advance_timer:
    LD      HL, (VGM_FRAME_COUNTER)
    INC     HL
    LD      (VGM_FRAME_COUNTER), HL
    ; Determine if 1 second elapsed (check against 50 or 60)
    LD      A, (VGM_SAMPLES_PER_FRAME + 1) ; High byte: 0x03 for 882 (50Hz), 0x02 for 735 (60Hz)
    CP      0x03
    JR      Z, .use_50hz
    LD      DE, 60
    JR      .compare_sec
.use_50hz:
    LD      DE, 50
.compare_sec:
    OR      A
    SBC     HL, DE
    JR      C, .no_sec_inc
    ; Reached 1 second
    LD      (VGM_FRAME_COUNTER), HL
    LD      HL, (VGM_SEC_ELAPSED)
    INC     HL
    LD      (VGM_SEC_ELAPSED), HL
.no_sec_inc:
    RET

    ENDIF ; __VGM_CORE__
