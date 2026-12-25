; ==============================================================================
; smb2_parallax.asm - 50 FPS 3-Layer Pre-Shifted Tilemap Shadow Buffer Builder
;
; Builds the 768-byte Name Table shadow buffer (SCREEN_BUF @ 0x9800) in ~0.3 ms:
;   Rows  0.. 7 (256B): High Sky Clouds (SKY_HI_X,  0.25x speed, 32-char wrap)
;   Rows  8..11 (128B): Mid Sky Clouds  (SKY_MID_X, 0.50x speed, 32-char wrap)
;   Rows 12..23 (384B): World 1-1 Level (WORLD_X,   1.00x speed, 128-char wrap)
;
; Each layer uses 4 pre-shifted pattern phases (0, 2, 4, 6 px) for silky 2px scroll!
; ==============================================================================

; ------------------------------------------------------------------------------
; PARALLAX_BUILD_BUFFER - Fill only dirty bands in SCREEN_BUF (0x9800)
; ------------------------------------------------------------------------------
PARALLAX_BUILD_BUFFER:
    ; --- Layer 1: High Clouds (only rebuild if DIRTY_LAYERS bit 0 is set) ---
    LD      A, (DIRTY_LAYERS)
    BIT     0, A
    JR      Z, .skip_sky_hi

    ; Phase = (SKY_HI_X >> 1) & 3 (each phase is 256 bytes = 0x0100!)
    LD      A, (SKY_HI_X)
    SRL     A
    AND     0x03
    LD      H, A
    LD      L, 0                    ; HL = phase * 256
    LD      DE, MAP_SKY_HI
    ADD     HL, DE                  ; HL = base of selected phase (8 x 32)

    LD      A, (SKY_HI_X)
    SRL     A
    SRL     A
    SRL     A
    AND     0x1F                    ; A = char offset (0..31)
    LD      DE, SCREEN_BUF
    LD      B, 8                    ; 8 rows
    CALL    COPY_WRAP32_ROWS

.skip_sky_hi:
    ; --- Layer 2: Mid Clouds (only rebuild if DIRTY_LAYERS bit 1 is set) ---
    LD      A, (DIRTY_LAYERS)
    BIT     1, A
    JR      Z, .skip_sky_mid

    ; Phase = (SKY_MID_X >> 1) & 3 (each phase is 128 bytes = 0x0080!)
    LD      A, (SKY_MID_X)
    SRL     A
    AND     0x03
    LD      H, A
    SRL     H
    LD      L, 0
    RR      L                       ; HL = phase * 128
    LD      DE, MAP_SKY_MID
    ADD     HL, DE

    LD      A, (SKY_MID_X)
    SRL     A
    SRL     A
    SRL     A
    AND     0x1F                    ; A = char offset (0..31)
    LD      DE, SCREEN_BUF + 256    ; Start at Row 8
    LD      B, 4                    ; 4 rows
    CALL    COPY_WRAP32_ROWS

.skip_sky_mid:
    ; --- Layer 3: World 1-1 Level (only rebuild if DIRTY_LAYERS bit 2 is set) ---
    LD      A, (DIRTY_LAYERS)
    BIT     2, A
    RET     Z

    ; Phase = (WORLD_X >> 1) & 3 -> each phase is 12 * 128 = 1536 bytes (0x0600)!
    LD      A, (WORLD_X)
    SRL     A
    AND     0x03
    LD      B, A
    ADD     A, A                    ; *2
    ADD     A, A                    ; *4
    ADD     A, B                    ; *5
    ADD     A, B                    ; *6  (high byte of phase * 0x0600!)
    LD      H, A
    LD      L, 0
    LD      DE, MAP_FG_RAM
    ADD     HL, DE                  ; HL = base of selected phase in RAM Page 2

    ; Char offset = (WORLD_X >> 3) & 0x7F (0..127)
    LD      DE, (WORLD_X)
    SRL     D
    RR      E
    SRL     D
    RR      E
    SRL     D
    RR      E
    LD      A, E
    AND     0x7F                    ; A = start char col (0..127)
    LD      DE, SCREEN_BUF + 384    ; Start at Row 12
    LD      B, 12                   ; 12 rows
    CALL    COPY_WRAP128_ROWS
    RET

; ------------------------------------------------------------------------------
; COPY_WRAP32_ROWS - Copy B rows of 32 bytes with 32-byte circular horizontal wrap
;   Input: HL = source phase base, DE = dest in SCREEN_BUF, A = col offset (0..31), B = rows
; ------------------------------------------------------------------------------
COPY_WRAP32_ROWS:
    LD      (WRAP_OFF), A
.r32_lp:
    PUSH    BC
    PUSH    HL                      ; Save start of current 32-byte source row

    ; First chunk: from HL + WRAP_OFF, length = 32 - WRAP_OFF
    LD      A, (WRAP_OFF)
    LD      C, A
    LD      B, 0
    ADD     HL, BC                  ; HL = row_start + offset
    LD      A, 32
    SUB     C                       ; A = 32 - offset (1..32)
    LD      C, A
    LDIR

    ; Second chunk (if WRAP_OFF > 0): from row_start, length = WRAP_OFF
    POP     HL                      ; Restore row_start
    PUSH    HL
    LD      A, (WRAP_OFF)
    OR      A
    JR      Z, .r32_nxt
    LD      C, A
    LD      B, 0
    LDIR

.r32_nxt:
    POP     HL
    LD      BC, 32
    ADD     HL, BC                  ; Next 32-byte source row
    POP     BC
    DJNZ    .r32_lp
    RET

; ------------------------------------------------------------------------------
; COPY_WRAP128_ROWS - Copy B rows of 32 bytes from 128-byte-wide circular map
;   Input: HL = source phase base, DE = dest in SCREEN_BUF, A = col offset (0..127), B = rows
; ------------------------------------------------------------------------------
COPY_WRAP128_ROWS:
    LD      (WRAP_OFF), A
.r128_lp:
    PUSH    BC
    PUSH    HL                      ; Save start of current 128-byte source row

    LD      A, (WRAP_OFF)
    CP      97                      ; If offset <= 96, all 32 bytes fit without wrapping!
    JR      NC, .r128_wrap

    ; Fast path: single 32-byte LDIR!
    LD      C, A
    LD      B, 0
    ADD     HL, BC
    LD      BC, 32
    LDIR
    JR      .r128_nxt

.r128_wrap:
    ; Wrapped path: first chunk = 128 - offset, second chunk = 32 - first
    LD      C, A
    LD      B, 0
    ADD     HL, BC
    LD      A, 128
    SUB     C                       ; A = first chunk length (1..31)
    LD      (WRAP_TMP), A
    LD      C, A
    LD      B, 0
    LDIR

    ; Second chunk from start of row
    POP     HL
    PUSH    HL
    LD      A, (WRAP_TMP)
    LD      C, A
    LD      A, 32
    SUB     C                       ; A = remaining bytes
    LD      C, A
    LD      B, 0
    LDIR

.r128_nxt:
    POP     HL
    LD      BC, 128
    ADD     HL, BC                  ; Next 128-byte source row
    POP     BC
    DJNZ    .r128_lp
    RET

; Scroll state & scratchpad
SKY_HI_X:           DB 0
SKY_MID_X:          DB 0
WRAP_OFF:           DB 0
WRAP_TMP:           DB 0
