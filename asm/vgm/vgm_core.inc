; ==============================================================================
; vgm_core.inc - Core VGM File Parser & Command Dispatch Engine
; Supported chips: Yamaha YM3812 (OPL2) and Philips SAA1099
; Supports MMU multi-bank streaming in Page 2 ($8000-$BFFF, RAM Banks 4..31 = 448 KB)
; ==============================================================================

    IFNDEF __VGM_CORE__
    DEFINE __VGM_CORE__ 1

    INCLUDE "../lib/MMU.asm"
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
VGM_YM3812_CLOCK_OFF    EQU 0x50        ; 4 bytes: YM3812 (OPL2) clock frequency
VGM_YMF262_CLOCK_OFF    EQU 0x5C        ; 4 bytes: YMF262 (OPL3) clock frequency (Bank 0 compatible)
VGM_SAA1099_CLOCK_OFF   EQU 0xC8        ; 4 bytes: SAA1099 clock frequency (VGM 1.71+)

; MMU Page 2 Banking Constants (RAM Banks 4..31 = 28 * 16 KB = 448 KB)
VGM_BASE_BANK           EQU 4           ; First RAM bank holding VGM file
VGM_MAX_BANK            EQU 31          ; Last RAM bank available
VGM_PAGE2_BASE          EQU 0x8000      ; Logical base address of Page 2

; Frame Sample Rates (at 44.1 kHz audio sample clock)
SAMPLES_PER_FRAME_50HZ  EQU 882         ; 44100 / 50 (PAL standard)
SAMPLES_PER_FRAME_60HZ  EQU 735         ; 44100 / 60 (NTSC standard)

; ------------------------------------------------------------------------------
; Playback State Variables
; ------------------------------------------------------------------------------
VGM_START_BANK:         DB  VGM_BASE_BANK
VGM_CURR_BANK:          DB  VGM_BASE_BANK
VGM_LOOP_BANK:          DB  0x00
VGM_END_BANK:           DB  VGM_MAX_BANK + 1
VGM_LOOP_ACTIVE:        DB  0x00        ; 1 if file has a valid loop point

VGM_STREAM_START:       DW  0x0000      ; Page 2 start address of audio stream
VGM_STREAM_PTR:         DW  0x0000      ; Current read pointer in Page 2 ($8000-$BFFF)
VGM_LOOP_PTR:           DW  0x0000      ; Page 2 target address for loop
VGM_END_PTR:            DW  0xC000      ; Page 2 end address of loaded file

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
; VGM_SET_BANK
; Maps RAM bank A (4..31) into Page 2 ($8000-$BFFF) and updates VGM_CURR_BANK.
; Destroys: None
; ------------------------------------------------------------------------------
VGM_SET_BANK:
    PUSH    AF
    LD      (VGM_CURR_BANK), A
    OR      MMU_RAM_SELECT
    OUT     (MMU_PAGE2_SET), A
    POP     AF
    RET

; ------------------------------------------------------------------------------
; VGM_FETCH_BYTE
; Reads next byte from banked VGM stream at (HL) into A, increments HL,
; and automatically switches to the next MMU RAM bank when HL wraps to $C000.
; Enforces VGM_END_BANK / VGM_END_PTR bounds: returns 0x66 (EOF) if past end
; so playback can never bleed into leftover RAM from a previous song.
; Destroys: A, HL (flags modified)
; ------------------------------------------------------------------------------
VGM_FETCH_BYTE:
    ; Bounds check against loaded file end (VGM_END_BANK : VGM_END_PTR)
    LD      A, (VGM_END_BANK)
    PUSH    BC
    LD      B, A
    LD      A, (VGM_CURR_BANK)
    CP      B
    POP     BC
    JR      C, .fetch_ok                ; VGM_CURR_BANK < VGM_END_BANK -> safe
    JR      NZ, .fetch_eof              ; VGM_CURR_BANK > VGM_END_BANK -> EOF
    ; Same bank as end: check HL < VGM_END_PTR
    PUSH    DE
    LD      DE, (VGM_END_PTR)
    PUSH    HL
    OR      A
    SBC     HL, DE
    POP     HL
    POP     DE
    JR      NC, .fetch_eof              ; HL >= VGM_END_PTR -> EOF
.fetch_ok:
    LD      A, (HL)
    INC     HL
    BIT     6, H                        ; $8000..$BFFF has H bit 6 = 0; $C000 has bit 6 = 1
    RET     Z                           ; Fast path: still inside Page 2
    PUSH    AF
    LD      HL, VGM_PAGE2_BASE          ; Wrap back to $8000
    LD      A, (VGM_CURR_BANK)
    INC     A
    CALL    VGM_SET_BANK
    POP     AF
    RET
.fetch_eof:
    LD      A, 0x66                     ; Synthetic End of Sound Data
    RET

; ------------------------------------------------------------------------------
; VGM_OFFSET_TO_BANK_PTR
; Converts a 24-bit file offset (C = bits 23:16, DE = bits 15:0) into:
;   A  = RAM bank number (VGM_BASE_BANK + (offset >> 14))
;   HL = Page 2 address  (0x8000 + (offset & 0x3FFF))
; Destroys: A, B, HL
; ------------------------------------------------------------------------------
VGM_OFFSET_TO_BANK_PTR:
    LD      A, D
    AND     0x3F
    OR      0x80
    LD      H, A
    LD      L, E                        ; HL = 0x8000 + (offset & 0x3FFF)

    LD      A, D
    RLCA
    RLCA
    AND     0x03                        ; A = bits 15:14 of offset
    LD      B, A
    LD      A, C
    ADD     A, A
    ADD     A, A                        ; A = C << 2
    ADD     A, B                        ; A = offset >> 14
    ADD     A, VGM_BASE_BANK            ; A = RAM bank index
    RET

; ------------------------------------------------------------------------------
; VGM_INIT
; Parses the VGM header loaded starting at MMU RAM Bank VGM_BASE_BANK ($8000).
; Returns:
;   Carry Flag CLEAR (NC) on success.
;   Carry Flag SET (C) if header is invalid.
; ------------------------------------------------------------------------------
VGM_INIT:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL
    PUSH    IX

    ; Map first VGM bank into Page 2 ($8000) to inspect header
    LD      A, VGM_BASE_BANK
    CALL    VGM_SET_BANK
    LD      IX, VGM_PAGE2_BASE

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

    ; 2. Determine 24-bit Data Stream Start Offset
    ; Offset at 0x34 is relative to 0x34. If 0, data starts at 0x40.
    LD      E, (IX + VGM_DATA_OFFSET + 0)
    LD      D, (IX + VGM_DATA_OFFSET + 1)
    LD      C, (IX + VGM_DATA_OFFSET + 2)
    LD      A, D
    OR      E
    OR      C
    JR      NZ, .has_custom_data_offset
    LD      DE, 0x0040
    LD      C, 0x00
    JR      .save_data_start

.has_custom_data_offset:
    ; 24-bit offset = 0x34 + CDE
    LD      HL, 0x0034
    ADD     HL, DE
    EX      DE, HL
    JR      NC, .save_data_start
    INC     C

.save_data_start:
    ; Save header length (low 16 bits DE, high C) for chip clock bounds check
    PUSH    DE
    PUSH    BC
    CALL    VGM_OFFSET_TO_BANK_PTR      ; A = start bank, HL = start ptr
    LD      (VGM_START_BANK), A
    LD      (VGM_STREAM_START), HL
    LD      (VGM_STREAM_PTR), HL
    POP     BC
    POP     DE

    ; 3. Check Chip Clocks (guarded by header length CDE)
    ; YM3812 at offset 0x50 (requires header_len >= 0x54)
    LD      A, C
    OR      D
    JR      NZ, .read_ym_clock          ; header_len >= 0x100
    LD      A, E
    CP      0x54
    JR      C, .no_ym
.read_ym_clock:
    LD      A, (IX + VGM_YM3812_CLOCK_OFF + 0)
    OR      (IX + VGM_YM3812_CLOCK_OFF + 1)
    OR      (IX + VGM_YM3812_CLOCK_OFF + 2)
    OR      (IX + VGM_YM3812_CLOCK_OFF + 3)
    JR      NZ, .has_ym
    ; Also check YMF262 (OPL3) clock at 0x5C (requires header_len >= 0x60)
    LD      A, C
    OR      D
    JR      NZ, .read_opl3_clock
    LD      A, E
    CP      0x60
    JR      C, .no_ym
.read_opl3_clock:
    LD      A, (IX + VGM_YMF262_CLOCK_OFF + 0)
    OR      (IX + VGM_YMF262_CLOCK_OFF + 1)
    OR      (IX + VGM_YMF262_CLOCK_OFF + 2)
    OR      (IX + VGM_YMF262_CLOCK_OFF + 3)
    JR      Z, .no_ym
.has_ym:
    LD      A, 0x01
    LD      (VGM_HAS_YM3812), A
    JR      .check_saa
.no_ym:
    XOR     A
    LD      (VGM_HAS_YM3812), A

.check_saa:
    ; SAA1099 at offset 0xC8 (VGM 1.71+, requires header_len >= 0xCC)
    LD      A, C
    OR      D
    JR      NZ, .read_saa_clock         ; header_len >= 0x100
    LD      A, E
    CP      0xCC
    JR      C, .no_saa
.read_saa_clock:
    LD      HL, VGM_PAGE2_BASE + VGM_SAA1099_CLOCK_OFF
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
    JR      .check_loop
.no_saa:
    XOR     A
    LD      (VGM_HAS_SAA1099), A

.check_loop:
    ; 4. Determine 24-bit Loop Address (relative to 0x1C; 0 = no loop)
    LD      E, (IX + VGM_LOOP_OFFSET + 0)
    LD      D, (IX + VGM_LOOP_OFFSET + 1)
    LD      C, (IX + VGM_LOOP_OFFSET + 2)
    LD      A, D
    OR      E
    OR      C
    JR      Z, .no_loop
    LD      HL, 0x001C
    ADD     HL, DE
    EX      DE, HL
    JR      NC, .loop_no_carry
    INC     C
.loop_no_carry:
    CALL    VGM_OFFSET_TO_BANK_PTR      ; A = loop bank, HL = loop ptr
    LD      (VGM_LOOP_BANK), A
    LD      (VGM_LOOP_PTR), HL
    LD      A, 0x01
    LD      (VGM_LOOP_ACTIVE), A
    JR      .calc_duration
.no_loop:
    XOR     A
    LD      (VGM_LOOP_ACTIVE), A
    LD      HL, 0x0000
    LD      (VGM_LOOP_PTR), HL

.calc_duration:
    LD      L, (IX + VGM_TOTAL_SAMPLES_OFF + 0)
    LD      H, (IX + VGM_TOTAL_SAMPLES_OFF + 1)
    LD      (VGM_SEC_TOTAL), HL

    ; 5. Reset Sound Chips, Timing & State
    CALL    VGM_SILENCE_ALL

    XOR     A
    LD      (VGM_PAUSED), A
    LD      HL, 0x0000
    LD      (VGM_WAIT_SAMPLES), HL
    LD      (VGM_FRAME_BUDGET), HL
    LD      (VGM_FRAME_COUNTER), HL
    LD      (VGM_SEC_ELAPSED), HL

    ; Map starting bank into Page 2 for playback
    LD      A, (VGM_START_BANK)
    CALL    VGM_SET_BANK

    LD      A, 0x01
    LD      (VGM_PLAYING), A            ; Active playback

    POP     IX
    POP     HL
    POP     DE
    POP     BC
    POP     AF
    OR      A                           ; Clear carry (success)
    RET

.invalid_header:
    POP     IX
    POP     HL
    POP     DE
    POP     BC
    POP     AF
    SCF                                 ; Set carry (error)
    RET

; ------------------------------------------------------------------------------
; VGM_PLAY_FRAME
; Interprets the banked stream to satisfy exactly 1 frame's worth of samples.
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

    ; Enough samples to wait another full frame
    LD      (VGM_WAIT_SAMPLES), HL
    CALL    .advance_timer
    XOR     A                           ; Frame satisfied!
    RET

.need_more_samples:
    ; Amount needed = (SAMPLES_PER_FRAME - old_WAIT_SAMPLES) = -HL
    EX      DE, HL
    LD      HL, 0
    OR      A
    SBC     HL, DE
    LD      (VGM_FRAME_BUDGET), HL

    LD      HL, 0
    LD      (VGM_WAIT_SAMPLES), HL

    ; 2. Ensure active VGM bank is mapped in Page 2 & load stream pointer
    LD      A, (VGM_CURR_BANK)
    CALL    VGM_SET_BANK
    LD      HL, (VGM_STREAM_PTR)

.parse_loop:
    CALL    VGM_FETCH_BYTE              ; Read opcode byte into A

    ; --- Opcode 0x5A: YM3812 (OPL2) write ---
    CP      0x5A
    JP      Z, .cmd_ym3812

    ; --- Opcode 0x5E: YMF262 (OPL3) Port 0 write (YM3812/OPL2 compatible) ---
    CP      0x5E
    JP      Z, .cmd_ym3812

    ; --- Opcode 0xBD: SAA1099 write (VGM 1.71+) ---
    CP      0xBD
    JP      Z, .cmd_saa1099

    ; --- Opcode 0x62: Wait 735 samples (60Hz frame) ---
    CP      0x62
    JP      Z, .cmd_wait_60hz

    ; --- Opcode 0x63: Wait 882 samples (50Hz frame) ---
    CP      0x63
    JP      Z, .cmd_wait_50hz

    ; --- Opcode 0x61: Wait n samples ---
    CP      0x61
    JP      Z, .cmd_wait_n

    ; --- Opcode 0x70 - 0x7F: Wait 1..16 samples ---
    CP      0x70
    JR      C, .check_eof
    CP      0x80
    JP      C, .cmd_wait_short

.check_eof:
    ; --- Opcode 0x64: Override wait length (3 data bytes) ---
    CP      0x64
    JP      Z, .skip_3_bytes

    ; --- Opcode 0x66: End of Sound Data ---
    CP      0x66
    JP      Z, .cmd_end_of_data

    ; --- Opcode 0x67: Data Block ---
    CP      0x67
    JP      Z, .cmd_data_block

    ; --- Opcode 0x68: PCM RAM Write (11 data bytes) ---
    CP      0x68
    JP      Z, .skip_11_bytes

    ; --- Skip Unhandled Opcodes by Exact VGM 1.71 Size Category ---
    CP      0x40
    JP      C, .skip_1_byte             ; 0x30..0x3F = 1 data byte
    CP      0x4F
    JP      C, .skip_2_bytes            ; 0x40..0x4E = 2 data bytes
    CP      0x51
    JP      C, .skip_1_byte             ; 0x4F..0x50 = 1 data byte
    CP      0x60
    JP      C, .skip_2_bytes            ; 0x51..0x5F = 2 data bytes
    CP      0x80
    JP      C, .parse_loop
    CP      0x90
    JP      C, .parse_loop              ; 0x80..0x8F = 0 data bytes
    CP      0x92
    JP      C, .skip_4_bytes            ; 0x90, 0x91 = 4 data bytes
    JP      Z, .skip_5_bytes            ; 0x92 = 5 data bytes
    CP      0x93
    JP      Z, .skip_10_bytes           ; 0x93 = 10 data bytes
    CP      0x94
    JP      Z, .skip_1_byte             ; 0x94 = 1 data byte
    CP      0x95
    JP      Z, .skip_4_bytes            ; 0x95 = 4 data bytes
    CP      0xC0
    JP      C, .skip_2_bytes            ; 0xA0..0xBF = 2 data bytes
    CP      0xE0
    JP      C, .skip_3_bytes            ; 0xC0..0xDF = 3 data bytes
    JP      .skip_4_bytes               ; 0xE0..0xFF = 4 data bytes

; ------------------------------------------------------------------------------
; Register Write Handlers
; ------------------------------------------------------------------------------
.cmd_ym3812:
    CALL    VGM_FETCH_BYTE              ; Register address
    LD      B, A
    CALL    VGM_FETCH_BYTE              ; Data value
    LD      C, A
    LD      A, B
    CALL    VGM_YM3812_WRITE
    JP      .parse_loop

.cmd_saa1099:
    CALL    VGM_FETCH_BYTE              ; Register address
    LD      B, A
    CALL    VGM_FETCH_BYTE              ; Data value
    LD      C, A
    LD      A, B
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
    CALL    VGM_FETCH_BYTE              ; Low byte of samples
    LD      C, A
    CALL    VGM_FETCH_BYTE              ; High byte of samples
    LD      B, A
    ; Fall-through to .add_delay

.add_delay:
    LD      DE, (VGM_FRAME_BUDGET)
    PUSH    HL                          ; Save stream pointer HL

    LD      H, B
    LD      L, C                        ; HL = delay
    OR      A
    SBC     HL, DE                      ; HL = delay - budget
    JR      C, .budget_not_met

    ; Budget is met!
    LD      (VGM_WAIT_SAMPLES), HL
    POP     HL
    LD      (VGM_STREAM_PTR), HL
    CALL    .advance_timer
    XOR     A                           ; Return 0 (frame complete)
    RET

.budget_not_met:
    EX      DE, HL
    LD      HL, 0
    OR      A
    SBC     HL, DE
    LD      (VGM_FRAME_BUDGET), HL
    POP     HL
    JP      .parse_loop

; ------------------------------------------------------------------------------
; Bank-Safe Skip Routines
; ------------------------------------------------------------------------------
.cmd_data_block:
    CALL    VGM_FETCH_BYTE              ; Skip compatibility byte (0x66)
    CALL    VGM_FETCH_BYTE              ; Skip type
    CALL    VGM_FETCH_BYTE              ; Length byte 0
    LD      E, A
    CALL    VGM_FETCH_BYTE              ; Length byte 1
    LD      D, A
    CALL    VGM_FETCH_BYTE              ; Length byte 2 (assumed 0)
    CALL    VGM_FETCH_BYTE              ; Length byte 3 (assumed 0)
.skip_db_loop:
    LD      A, D
    OR      E
    JP      Z, .parse_loop
    CALL    VGM_FETCH_BYTE
    DEC     DE
    JR      .skip_db_loop

.skip_1_byte:
    LD      B, 1
    JR      .skip_b_bytes
.skip_2_bytes:
    LD      B, 2
    JR      .skip_b_bytes
.skip_3_bytes:
    LD      B, 3
    JR      .skip_b_bytes
.skip_4_bytes:
    LD      B, 4
    JR      .skip_b_bytes
.skip_5_bytes:
    LD      B, 5
    JR      .skip_b_bytes
.skip_10_bytes:
    LD      B, 10
    JR      .skip_b_bytes
.skip_11_bytes:
    LD      B, 11
.skip_b_bytes:
    CALL    VGM_FETCH_BYTE
    DJNZ    .skip_b_bytes
    JP      .parse_loop

; ------------------------------------------------------------------------------
; End of Data Handler
; ------------------------------------------------------------------------------
.cmd_end_of_data:
    LD      A, (VGM_LOOP_ENABLED)
    OR      A
    JR      Z, .stop_playback

    LD      A, (VGM_LOOP_ACTIVE)
    OR      A
    JR      Z, .stop_playback

    ; Switch back to loop bank & loop pointer
    LD      A, (VGM_LOOP_BANK)
    CALL    VGM_SET_BANK
    LD      HL, (VGM_LOOP_PTR)
    JP      .parse_loop

.stop_playback:
    XOR     A
    LD      (VGM_PLAYING), A
    CALL    VGM_SILENCE_ALL
    LD      A, 0x01                     ; Signal song finished
    RET

; ------------------------------------------------------------------------------
; Internal Timer Helper
; ------------------------------------------------------------------------------
.advance_timer:
    LD      HL, (VGM_FRAME_COUNTER)
    INC     HL
    LD      (VGM_FRAME_COUNTER), HL
    LD      A, (VGM_SAMPLES_PER_FRAME + 1)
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
    LD      (VGM_FRAME_COUNTER), HL
    LD      HL, (VGM_SEC_ELAPSED)
    INC     HL
    LD      (VGM_SEC_ELAPSED), HL
.no_sec_inc:
    RET

    ENDIF ; __VGM_CORE__
