; ==============================================================================
; smb2_music.asm - Yamaha YM3812 (OPL2) 50 Hz SMB2 Overworld Ragtime Player
; Target: Z80 @ 10 MHz, YM3812 on Ports 0x50 (Address) / 0x51 (Data)
;
; Channels:
;   Ch 0: Bright SMB2 Lead (Clarinet / Square-Brass FM)
;   Ch 1: Ragtime Piano / Marimba Harmony
;   Ch 2: Warm Walking Ragtime Bass
;   Ch 3: Light Swing Brush Percussion (Kick / Snare / Hi-Hat)
; ==============================================================================

YM_ADDR             EQU 0x50
YM_DATA             EQU 0x51

; ------------------------------------------------------------------------------
; SMB2_MUSIC_INIT - Reset YM3812, load SMB2 ragtime patches & start intro
; ------------------------------------------------------------------------------
SMB2_MUSIC_INIT:
    ; Clear all YM3812 registers (0x01..0xF5)
    LD      D, 0x01
.ym_clr:
    XOR     A
    CALL    YM_WRITE
    INC     D
    LD      A, D
    CP      0xF6
    JR      NZ, .ym_clr

    ; Enable Waveform Select (Reg 0x01 bit 5 = 1)
    LD      D, 0x01
    LD      A, 0x20
    CALL    YM_WRITE

    ; Load 4 SMB2 ragtime instrument patches
    LD      HL, SMB2_YM_PATCHES
.ym_pat:
    LD      D, (HL)
    LD      A, D
    OR      A
    JR      Z, .ym_pat_done
    INC     HL
    LD      A, (HL)
    INC     HL
    CALL    YM_WRITE
    JR      .ym_pat

.ym_pat_done:
    LD      HL, SMB2_SONG_INTRO
    LD      (MUSIC_PTR), HL
    LD      A, 1
    LD      (MUSIC_WAIT), A
    XOR     A
    LD      (MUSIC_MUTED), A
    RET

; ------------------------------------------------------------------------------
; SMB2_MUSIC_SILENCE - Key-off all 9 YM3812 channels cleanly
; ------------------------------------------------------------------------------
SMB2_MUSIC_SILENCE:
    LD      B, 9
    LD      D, 0xB0
.ys_lp:
    XOR     A
    CALL    YM_WRITE
    INC     D
    DJNZ    .ys_lp
    RET

; ------------------------------------------------------------------------------
; SMB2_MUSIC_TOGGLE_MUTE - Toggle music mute on/off (key 'M')
; ------------------------------------------------------------------------------
SMB2_MUSIC_TOGGLE_MUTE:
    LD      A, (MUSIC_MUTED)
    XOR     1
    LD      (MUSIC_MUTED), A
    OR      A
    CALL    NZ, SMB2_MUSIC_SILENCE
    RET

; ------------------------------------------------------------------------------
; SMB2_MUSIC_TICK - Advance 50 Hz music stream (call once per VBlank!)
; ------------------------------------------------------------------------------
SMB2_MUSIC_TICK:
    LD      A, (MUSIC_WAIT)
    DEC     A
    LD      (MUSIC_WAIT), A
    RET     NZ

    LD      HL, (MUSIC_PTR)
.mt_loop:
    LD      A, (HL)
    INC     HL
    OR      A
    JR      Z, .mt_rewind           ; 0x00 -> seamless loop to SMB2_SONG_LOOP!

    CP      0x40
    JR      C, .mt_wait             ; 0x01..0x3F -> wait N frames

    CP      0x80
    JR      C, .mt_note_off         ; 0x40..0x42 -> note OFF ch 0..2

    CP      0xC0
    JR      C, .mt_note_on          ; 0x80..0x82 + byte -> note ON ch 0..2

    ; 0xC1..0xC3 -> swing drum hit on Ch 3
    AND     0x03
    PUSH    HL
    LD      B, A
    LD      A, (MUSIC_MUTED)
    OR      A
    LD      A, B
    CALL    Z, YM_PLAY_DRUM
    POP     HL
    JR      .mt_loop

.mt_rewind:
    LD      HL, SMB2_SONG_LOOP
    JR      .mt_loop

.mt_wait:
    LD      (MUSIC_WAIT), A
    LD      (MUSIC_PTR), HL
    RET

.mt_note_off:
    AND     0x03                    ; Channel 0..2
    ADD     A, 0xB0
    LD      D, A
    XOR     A
    CALL    YM_WRITE
    JR      .mt_loop

.mt_note_on:
    AND     0x03                    ; C = channel 0..2
    LD      C, A
    LD      A, (HL)                 ; Note byte: (block << 4) | semi (0..11)
    INC     HL
    PUSH    HL
    LD      B, A
    LD      A, (MUSIC_MUTED)
    OR      A
    LD      A, B
    CALL    Z, YM_PLAY_NOTE
    POP     HL
    JR      .mt_loop

; ------------------------------------------------------------------------------
; YM_PLAY_NOTE - Trigger OPL2 note A = (block<<4)|semi on channel C (0..2)
; ------------------------------------------------------------------------------
YM_PLAY_NOTE:
    PUSH    AF
    ; Key-off first for crisp ragtime re-trigger
    LD      A, 0xB0
    ADD     A, C
    LD      D, A
    XOR     A
    CALL    YM_WRITE
    POP     AF

    ; Look up 10-bit F-Number from OPL2_FNUMS[semi]
    LD      B, A
    AND     0x0F
    ADD     A, A
    LD      E, A
    LD      D, 0
    LD      HL, OPL2_FNUMS
    ADD     HL, DE
    LD      E, (HL)                 ; F-Num low
    INC     HL
    LD      H, (HL)                 ; F-Num high (bits 0..1)

    ; Write Reg 0xA0+C = F-Num low
    LD      A, 0xA0
    ADD     A, C
    LD      D, A
    LD      A, E
    CALL    YM_WRITE

    ; Write Reg 0xB0+C = Key-On (0x20) | (block << 2) | F-Num high
    LD      A, B
    AND     0x70
    RRCA
    RRCA                            ; bits 6..4 -> bits 4..2 (block)
    OR      0x20                    ; Key-On
    OR      H
    LD      E, A
    LD      A, 0xB0
    ADD     A, C
    LD      D, A
    LD      A, E
    CALL    YM_WRITE
    RET

; ------------------------------------------------------------------------------
; YM_PLAY_DRUM - Soft swing percussion on Ch 3 (A = 1:kick, 2:snare, 3:hat)
; ------------------------------------------------------------------------------
YM_PLAY_DRUM:
    LD      B, A
    LD      D, 0xB3
    XOR     A
    CALL    YM_WRITE                ; Key-off Ch 3
    LD      A, B
    CP      1
    JR      Z, .d_kick
    CP      2
    JR      Z, .d_snare
    ; 3 = Soft swing brush hi-hat
    LD      D, 0x4B
    LD      A, 0x16                 ; Gentle volume
    CALL    YM_WRITE
    LD      D, 0x8B
    LD      A, 0xFD
    CALL    YM_WRITE
    LD      D, 0xA3
    LD      A, 0x90
    CALL    YM_WRITE
    LD      D, 0xB3
    LD      A, 0x3A
    CALL    YM_WRITE
    RET
.d_kick:
    ; 1 = Soft thump kick
    LD      D, 0x4B
    LD      A, 0x0E
    CALL    YM_WRITE
    LD      D, 0x8B
    LD      A, 0xF8
    CALL    YM_WRITE
    LD      D, 0xA3
    LD      A, 0x58
    CALL    YM_WRITE
    LD      D, 0xB3
    LD      A, 0x25
    CALL    YM_WRITE
    RET
.d_snare:
    ; 2 = Light ragtime brush snare
    LD      D, 0x4B
    LD      A, 0x10
    CALL    YM_WRITE
    LD      D, 0x8B
    LD      A, 0xF8
    CALL    YM_WRITE
    LD      D, 0xA3
    LD      A, 0x24
    CALL    YM_WRITE
    LD      D, 0xB3
    LD      A, 0x32
    CALL    YM_WRITE
    RET

; ------------------------------------------------------------------------------
; YM_WRITE - Safe 10 MHz YM3812 register write (Reg in D, Value in A)
; YM3812 requires >= 3.3 us after addr write, >= 23 us after data write.
; ------------------------------------------------------------------------------
YM_WRITE:
    PUSH    BC
    PUSH    AF
    LD      A, D
    OUT     (YM_ADDR), A
    LD      B, 4                    ; ~5 us
.ywa:
    DJNZ    .ywa
    POP     AF
    OUT     (YM_DATA), A
    LD      B, 22                   ; ~28 us
.ywd:
    DJNZ    .ywd
    POP     BC
    RET

; Standard 12-TET OPL2 F-Numbers @ 3.579545 MHz (C..B)
OPL2_FNUMS:
    DW 343, 363, 385, 408, 432, 458, 485, 514, 544, 577, 611, 647

; SMB2 Ragtime / Overworld FM Patches
SMB2_YM_PATCHES:
    ; Ch 0: Bright Cheerful SMB2 Lead (Clarinet/Brass-Square, Mod=0x00, Car=0x03)
    DB 0x20, 0x22,  0x40, 0x16,  0x60, 0xF4,  0x80, 0x36,  0xE0, 0x01
    DB 0x23, 0x21,  0x43, 0x02,  0x63, 0xF2,  0x83, 0x26,  0xE3, 0x00
    DB 0xC0, 0x08

    ; Ch 1: Bouncy Ragtime Piano / Marimba Harmony (Mod=0x01, Car=0x04)
    DB 0x21, 0x02,  0x41, 0x1A,  0x61, 0xF6,  0x81, 0x67,  0xE1, 0x00
    DB 0x24, 0x01,  0x44, 0x09,  0x64, 0xF4,  0x84, 0x57,  0xE4, 0x00
    DB 0xC1, 0x04

    ; Ch 2: Warm Plucky Walking Bass (Mod=0x02, Car=0x05)
    DB 0x22, 0x01,  0x42, 0x12,  0x62, 0xF5,  0x82, 0x57,  0xE2, 0x00
    DB 0x25, 0x01,  0x45, 0x05,  0x65, 0xF3,  0x85, 0x47,  0xE5, 0x00
    DB 0xC2, 0x06

    ; Ch 3: Soft Swing Brush Percussion (Mod=0x08, Car=0x0B)
    DB 0x28, 0x0F,  0x48, 0x04,  0x68, 0xF8,  0x88, 0xFA,  0xE8, 0x02
    DB 0x2B, 0x01,  0x4B, 0x10,  0x6B, 0xF7,  0x8B, 0xF8,  0xEB, 0x00
    DB 0xC3, 0x0E
    DB 0x00

MUSIC_PTR:          DW 0
MUSIC_WAIT:         DB 1
MUSIC_MUTED:        DB 0

    INCLUDE "smb2_song.inc"
