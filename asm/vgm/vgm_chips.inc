; ==============================================================================
; vgm_chips.inc - Sound chip low-level drivers for VGM playback
; Target: Yamaha YM3812 (OPL2) and Philips SAA1099 on Z80 Computer
; Supports register shadowing for clean pause / resume without timbre corruption.
; ==============================================================================

    IFNDEF __VGM_CHIPS__
    DEFINE __VGM_CHIPS__ 1

; Hardware I/O Ports
YM_PORT_ADDR    EQU 0x50            ; YM3812 Register Address Port
YM_PORT_DATA    EQU 0x51            ; YM3812 Data Port

SAA_PORT_DATA   EQU 0x30            ; SAA1099 Data Port
SAA_PORT_ADDR   EQU 0x31            ; SAA1099 Register Address Port

; ------------------------------------------------------------------------------
; VGM_YM3812_RAW_WRITE
; Low-level direct write to YM3812 hardware with required timing delays.
; Does NOT update shadow registers.
; Input:
;   A = Register address (0x01 - 0xF5)
;   C = Data value (0x00 - 0xFF)
; Destroys:
;   None (registers preserved)
; ------------------------------------------------------------------------------
VGM_YM3812_RAW_WRITE:
    PUSH    AF
    PUSH    BC

    ; 1. Output Register Address
    OUT     (YM_PORT_ADDR), A

    ; 2. Delay >= 3.35 us (12 OPL2 cycles @ 3.579545 MHz = 34 T-states @ 10 MHz)
    ; 11 NOPs (44T) + LD A, C (4T) + OUT (11T) = 59 T-states (5.9 us)
    NOP
    NOP
    NOP
    NOP
    NOP
    NOP
    NOP
    NOP
    NOP
    NOP
    NOP

    ; 3. Output Data Value
    LD      A, C
    OUT     (YM_PORT_DATA), A

    ; 4. Delay >= 23.47 us (84 OPL2 cycles @ 3.579545 MHz = 235 T-states @ 10 MHz)
    ; Z80 DJNZ = 13 T-states (taken), 8 T-states (final).
    ; LD B, 20 (7T) + 19*13 (247T) + 8T = 262 T-states (26.2 us).
    LD      B, 20
.ym_wait:
    DJNZ    .ym_wait

    POP     BC
    POP     AF
    RET

; ------------------------------------------------------------------------------
; VGM_YM3812_WRITE
; Normal stream write to YM3812: updates shadow register cache, then writes
; to physical hardware with required delays.
; Input:
;   A = Register address (0x01 - 0xF5)
;   C = Data value (0x00 - 0xFF)
; Destroys:
;   None
; ------------------------------------------------------------------------------
VGM_YM3812_WRITE:
    PUSH    HL
    PUSH    DE
    LD      HL, YM3812_REG_SHADOW
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    LD      (HL), C                     ; Save copy in shadow memory
    POP     DE
    POP     HL

    JP      VGM_YM3812_RAW_WRITE

; ------------------------------------------------------------------------------
; VGM_SAA1099_RAW_WRITE
; Low-level direct write to Philips SAA1099 hardware.
; Does NOT update shadow registers.
; Input:
;   A = Register address (0x00 - 0x1F)
;   C = Data value
; Destroys:
;   None
; ------------------------------------------------------------------------------
VGM_SAA1099_RAW_WRITE:
    PUSH    AF
    OUT     (SAA_PORT_ADDR), A          ; Write register address to port 0x31
    NOP
    NOP
    LD      A, C
    OUT     (SAA_PORT_DATA), A          ; Write data to port 0x30
    NOP
    NOP
    POP     AF
    RET

; ------------------------------------------------------------------------------
; VGM_SAA1099_WRITE
; Normal stream write to Philips SAA1099: filters out chip #2 writes (bit 7 = 1
; in dual-SAA1099 VGM streams), updates 32-byte shadow cache, then writes to HW.
; Input:
;   A = Register address (bit 7 = chip select, bits 4..0 = register 0x00..0x1F)
;   C = Data value
; Destroys:
;   None
; ------------------------------------------------------------------------------
VGM_SAA1099_WRITE:
    BIT     7, A
    RET     NZ                          ; Ignore 2nd SAA1099 chip on single-chip HW

    PUSH    AF
    PUSH    HL
    PUSH    DE
    AND     0x1F                        ; Clamp to 0x00..0x1F (32-byte shadow bounds)
    LD      HL, SAA1099_REG_SHADOW
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    LD      (HL), C                     ; Save copy in shadow memory
    CALL    VGM_SAA1099_RAW_WRITE
    POP     DE
    POP     HL
    POP     AF
    RET

; ------------------------------------------------------------------------------
; VGM_SILENCE_ALL
; Full hardware and shadow reset: zeroes out shadow memory and resets chips
; to completely silent state. Called on INIT and QUIT.
; ------------------------------------------------------------------------------
VGM_SILENCE_ALL:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL

    ; --- 0. Zero out Shadow Register Arrays ---
    LD      HL, YM3812_REG_SHADOW
    LD      (HL), 0
    LD      DE, YM3812_REG_SHADOW + 1
    LD      BC, 255
    LDIR

    LD      HL, SAA1099_REG_SHADOW
    LD      (HL), 0
    LD      DE, SAA1099_REG_SHADOW + 1
    LD      BC, 31
    LDIR

    ; --- 1. Reset YM3812 (OPL2) Hardware ---
    ; Enable waveform control (register 0x01 = 0x20, keep shadow synced)
    LD      A, 0x01
    LD      C, 0x20
    CALL    VGM_YM3812_WRITE

    ; Clear rhythm mode & timers (register 0xBD = 0x00)
    LD      A, 0xBD
    LD      C, 0x00
    CALL    VGM_YM3812_RAW_WRITE

    ; Clear all channel/operator registers from 0x20 to 0xF5
    LD      A, 0x20
    LD      C, 0x00
.ym_clear_loop:
    CALL    VGM_YM3812_RAW_WRITE
    INC     A
    CP      0xF6
    JR      NZ, .ym_clear_loop

    ; --- 2. Reset Philips SAA1099 Hardware ---
    ; Disable all channels
    LD      A, 0x1C
    LD      C, 0x00
    CALL    VGM_SAA1099_RAW_WRITE

    ; Clear volume on channels 0-5
    LD      A, 0x00
.saa_clear_vol:
    LD      C, 0x00
    CALL    VGM_SAA1099_RAW_WRITE
    INC     A
    CP      0x06
    JR      NZ, .saa_clear_vol

    ; Disable noise channels
    LD      A, 0x18
    LD      C, 0x00
    CALL    VGM_SAA1099_RAW_WRITE
    LD      A, 0x19
    LD      C, 0x00
    CALL    VGM_SAA1099_RAW_WRITE

    ; Disable envelopes & frequency enable
    LD      A, 0x14
    LD      C, 0x00
    CALL    VGM_SAA1099_RAW_WRITE
    LD      A, 0x15
    LD      C, 0x00
    CALL    VGM_SAA1099_RAW_WRITE

    ; Re-enable SAA1099 sound generator in silent state (update shadow too)
    LD      A, 0x1C
    LD      C, 0x01
    CALL    VGM_SAA1099_WRITE

    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

; ------------------------------------------------------------------------------
; VGM_PAUSE_AUDIO
; Cleanly mutes sound generation without altering instrument definitions or
; shadow registers.
; ------------------------------------------------------------------------------
VGM_PAUSE_AUDIO:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL

    ; --- 1. Mute YM3812 (OPL2) ---
    ; Set Total Level (TL) to maximum attenuation on all 22 operators (0x40 - 0x55)
    LD      A, 0x40
.ym_pause_tl:
    LD      C, 0x3F                     ; Maximum attenuation (-47.25 dB = silence)
    CALL    VGM_YM3812_RAW_WRITE
    INC     A
    CP      0x56
    JR      NZ, .ym_pause_tl

    ; Key-Off all 9 channels (clear bit 5 of registers 0xB0 - 0xB8)
    LD      A, 0xB0
.ym_pause_kon:
    PUSH    AF
    LD      HL, YM3812_REG_SHADOW
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    LD      A, (HL)
    AND     0xDF                        ; Clear bit 5 (Key-On)
    LD      C, A
    POP     AF
    CALL    VGM_YM3812_RAW_WRITE
    INC     A
    CP      0xB9
    JR      NZ, .ym_pause_kon

    ; Key-Off rhythm mode drums if active (register 0xBD)
    LD      HL, YM3812_REG_SHADOW + 0xBD
    LD      A, (HL)
    AND     0xE0                        ; Keep rhythm enable (bit 5), clear drum keys (bits 4-0)
    LD      C, A
    LD      A, 0xBD
    CALL    VGM_YM3812_RAW_WRITE

    ; --- 2. Mute Philips SAA1099 ---
    ; Disable audio output on all channels (register 0x1C = 0x00)
    LD      A, 0x1C
    LD      C, 0x00
    CALL    VGM_SAA1099_RAW_WRITE

    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

; ------------------------------------------------------------------------------
; VGM_RESUME_AUDIO
; Restores audio playback cleanly from shadow memory.
; Restores frequencies and Total Level (volume) while keeping Key-On bits
; cleared so previously decayed notes & drums do NOT falsely re-trigger.
; All instrument voice parameters (0x20..0x35, 0x60..0x95, 0xC0..0xC8, 0xE0..0xF5)
; remain intact in hardware so incoming notes resume cleanly.
; ------------------------------------------------------------------------------
VGM_RESUME_AUDIO:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL

    ; --- 1. Restore YM3812 (OPL2) ---
    ; 1a. Restore F-Number low (registers 0xA0 - 0xA8)
    LD      A, 0xA0
.ym_res_fnum:
    PUSH    AF
    LD      HL, YM3812_REG_SHADOW
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    LD      C, (HL)
    POP     AF
    CALL    VGM_YM3812_RAW_WRITE
    INC     A
    CP      0xA9
    JR      NZ, .ym_res_fnum

    ; 1b. Restore Total Level & KSL (registers 0x40 - 0x55)
    LD      A, 0x40
.ym_res_tl:
    PUSH    AF
    LD      HL, YM3812_REG_SHADOW
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    LD      C, (HL)
    POP     AF
    CALL    VGM_YM3812_RAW_WRITE
    INC     A
    CP      0x56
    JR      NZ, .ym_res_tl

    ; 1c. Restore Octave / F-Num high (0xB0 - 0xB8) with Key-On KEPT 0
    ;     (prevents simultaneous re-triggering of already-decayed notes)
    LD      A, 0xB0
.ym_res_kon:
    PUSH    AF
    LD      HL, YM3812_REG_SHADOW
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    LD      A, (HL)
    AND     0xDF                        ; Keep Key-On bit 5 cleared
    LD      C, A
    POP     AF
    CALL    VGM_YM3812_RAW_WRITE
    INC     A
    CP      0xB9
    JR      NZ, .ym_res_kon

    ; 1d. Restore Rhythm Register (0xBD) with drum triggers KEPT 0
    LD      HL, YM3812_REG_SHADOW + 0xBD
    LD      A, (HL)
    AND     0xE0                        ; Keep rhythm mode enable, clear drum keys
    LD      C, A
    LD      A, 0xBD
    CALL    VGM_YM3812_RAW_WRITE

    ; --- 2. Restore Philips SAA1099 ---
    LD      HL, SAA1099_REG_SHADOW + 0x1C
    LD      C, (HL)
    LD      A, C
    OR      A
    JR      NZ, .saa_en_ok
    LD      C, 0x01
.saa_en_ok:
    LD      A, 0x1C
    CALL    VGM_SAA1099_RAW_WRITE

    POP     HL
    POP     DE
    POP     BC
    POP     AF
    RET

; ------------------------------------------------------------------------------
; Shadow Register Buffers
; ------------------------------------------------------------------------------
YM3812_REG_SHADOW:      DS  256, 0x00
SAA1099_REG_SHADOW:     DS  32, 0x00

    ENDIF ; __VGM_CHIPS__
