; ==============================================================================
; arkanoid.asm - MSX2-Style Brick Breaker with Preemptive IM 2 BGM + Live SFX!
; Target: Z80 @ 10 MHz, Yamaha V9938 (SCREEN 5 + Mode 2 Sprites), YM3812, CTC
;
; Architecture:
;   - BACKGROUND (Z80 CTC Ch 0 in IM 2 @ 200 Hz -> 50 Hz):
;       * YM3812 Channels 0..3: Upbeat 4-channel arcade BGM (toggle with 'M')
;       * YM3812 Channel 4    : Dedicated Arcade SFX engine (Wall, Paddle,
;                               Brick Smash, Lose Life, Level Clear) ? triggered
;                               lock-free via SFX_REQ so foreground NEVER races
;                               with YM3812 ports!
;   - FOREGROUND (V9938 SCREEN 5 @ 50 FPS):
;       * Direct held-key polling on native keyboard matrix (Port 0x6D: LEFT/RIGHT)
;         for silky-smooth 4 px/frame paddle gliding (+ serial A/D/arrows fallback)
;       * 32x6 chrome Vaus paddle (2 Mode 2 sprites) + glowing ball (1 sprite)
;       * 10x5 beveled colorful brick wall with 3 distinct cycling level layouts
;       * Live 4-digit decimal SCORE, LEVEL, and LIVES HUD
;
; Controls:
;   LEFT / RIGHT  : Smoothly glide paddle (held keys on native keyboard!)
;   SPACE / ENTER : Launch ball (or restart after Game Over)
;   M             : Mute / Unmute background music (SFX stay ON!)
;   ESC           : Cleanly silence YM3812, disable CTC IRQ & return to Monitor v2
;
; Links against Monitor v2 ROM Jump Table (0x3E00) via jumpTable.inc
; Assembler: sjasmplus
; ==============================================================================

    ORG     0x4000
    JP      ARK_MAIN

    INCLUDE "../monitorv2/memoryMapv2.inc"
    INCLUDE "../jumpTable.inc"

; ------------------------------------------------------------------------------
; Hardware I/O Ports & Constants
; ------------------------------------------------------------------------------
CTC_CH0_PORT        EQU 0x20        ; Z80 CTC Channel 0 (10 MHz CLK)
VDP_DATA            EQU 0x40        ; V9938 VRAM Data
VDP_CTRL            EQU 0x41        ; V9938 Register/Address/Status
VDP_PAL             EQU 0x42        ; V9938 Palette Data
VDP_IREG            EQU 0x43        ; V9938 Indirect Register
YM_ADDR             EQU 0x50        ; Yamaha YM3812 OPL2 Address
YM_DATA             EQU 0x51        ; Yamaha YM3812 OPL2 Data
KBD_CTRL_PORT       EQU 0x6D        ; Native keyboard control column (bit5=L, bit7=R)

MMU_ROM_SELECT      EQU 0x00
MMU_RAM_SELECT      EQU 0x80

STREAM_OUT_VDP      EQU 0x02
STREAM_IN_SERIAL    EQU 0x10
STREAM_IN_KEYBOARD  EQU 0x20

UP_KEY_CODE         EQU 0x11
LEFT_KEY_CODE       EQU 0x12
RIGHT_KEY_CODE      EQU 0x14
ENTER_KEY_CODE      EQU 0x0D
ESC_KEY_CODE        EQU 0x1B
SUP2_KEY_CODE       EQU 0xB2        ; Native AZERTY '²' key (top-left Esc position!)

; Playfield Geometry
WALL_LEFT           EQU 8
WALL_RIGHT          EQU 248
WALL_TOP            EQU 26
PADDLE_Y            EQU 194
PADDLE_W            EQU 32
PADDLE_MIN_X        EQU 8
PADDLE_MAX_X        EQU 248 - 32    ; 216
BALL_SIZE           EQU 6

BRICK_COLS          EQU 10
BRICK_ROWS          EQU 5
BRICK_X0            EQU 9           ; 9 + 10*24 = 249 (last brick 225..246)
BRICK_Y0            EQU 34          ; 34 + 5*10 = 84
BRICK_PITCH_X       EQU 24
BRICK_PITCH_Y       EQU 10
BRICK_W             EQU 22
BRICK_H             EQU 8

; SFX Request Codes (played safely on YM3812 Ch 4 inside CTC ISR!)
SFX_NONE            EQU 0
SFX_WALL            EQU 1
SFX_PADDLE          EQU 2
SFX_BRICK           EQU 3
SFX_LOSE            EQU 4
SFX_CLEAR           EQU 5

; Monitor v2 ROM Jump Table Calls
GetC                EQU JT_GetC
VDP_Clear_Screen    EQU JT_VDP_Clear_Screen
MMU_SetPage2        EQU JT_MMU_SetPage2

; ------------------------------------------------------------------------------
; Main Entry Point
; ------------------------------------------------------------------------------
ARK_MAIN:
    DI

    ; Save STDIO and enable keyboard + serial
    LD      A, (STDIO_STREAM_SELECT)
    LD      (SAVED_STDIO), A
    LD      A, STREAM_OUT_VDP | STREAM_IN_KEYBOARD | STREAM_IN_SERIAL
    LD      (STDIO_STREAM_SELECT), A
    XOR     A
    LD      (STDIO_DEAD_KEY), A

    ; Init Music & SFX state
    XOR     A
    LD      (TICK_DIV), A
    LD      (STEP_TIMER), A
    LD      (SONG_STEP), A
    LD      (BGM_MUTE), A
    LD      (SFX_REQ), A
    LD      (SFX_TIMER), A
    LD      A, 6
    LD      (STEP_SPEED), A

    ; 1. Init YM3812 OPL2 (Ch 0..3 BGM + Ch 4 SFX)
    CALL    YM_INIT_PATCHES

    ; 2. Init V9938 SCREEN 5 + Mode 2 16x16 Hardware Sprites
    CALL    INIT_SCREEN5_SPRITES
    CALL    UPLOAD_GAME_SPRITES

    ; 3. Start IM 2 CTC Ch 0 @ 200.32 Hz (-> 50.08 Hz BGM + SFX!)
    LD      A, HIGH(IM2_VEC_TABLE)
    LD      I, A
    IM      2
    LD      A, 0x00
    OUT     (CTC_CH0_PORT), A
    LD      A, 0xA7
    OUT     (CTC_CH0_PORT), A
    LD      A, 195
    OUT     (CTC_CH0_PORT), A
    EI

; ------------------------------------------------------------------------------
; Start / Restart Full Game
; ------------------------------------------------------------------------------
NEW_GAME:
    LD      HL, 0
    LD      (SCORE), HL
    LD      A, 1
    LD      (LEVEL), A
    LD      A, 3
    LD      (LIVES), A
    XOR     A
    LD      (GAME_OVER), A

START_LEVEL:
    CALL    DRAW_ARENA_AND_HUD
    CALL    INIT_LEVEL_BRICKS
    CALL    DRAW_ALL_BRICKS
    CALL    RESET_BALL_ON_PADDLE
    CALL    UPDATE_GAME_SPRITES

; ------------------------------------------------------------------------------
; 50 FPS Main Game Loop
; ------------------------------------------------------------------------------
GAME_LOOP:
    CALL    VDP_WAIT_VBLANK

    ; 1. Poll discrete keys (ESC exit, M mute, SPACE launch/restart, serial fallback)
    CALL    GetC
    OR      A
    JP      Z, .no_key

    CP      ESC_KEY_CODE
    JP      Z, EXIT_GAME
    CP      SUP2_KEY_CODE           ; '²' key on native AZERTY keyboard!
    JP      Z, EXIT_GAME

    CP      'm'
    JR      Z, .tog_mute
    CP      'M'
    JR      Z, .tog_mute

    ; Game Over state? Space/Enter restarts!
    LD      B, A
    LD      A, (GAME_OVER)
    OR      A
    JR      Z, .not_go
    LD      A, B
    CP      ' '
    JP      Z, NEW_GAME
    CP      ENTER_KEY_CODE
    JP      Z, NEW_GAME
    JR      .no_key

.not_go:
    LD      A, B
    CP      ' '
    JR      Z, .try_launch
    CP      ENTER_KEY_CODE
    JR      Z, .try_launch
    CP      UP_KEY_CODE
    JR      Z, .try_launch
    ; Serial fallback paddle nudges (in case playing via serial terminal)
    CP      LEFT_KEY_CODE
    JR      Z, .ser_left
    CP      'a'
    JR      Z, .ser_left
    CP      'A'
    JR      Z, .ser_left
    CP      RIGHT_KEY_CODE
    JR      Z, .ser_right
    CP      'd'
    JR      Z, .ser_right
    CP      'D'
    JR      Z, .ser_right
    JR      .no_key

.tog_mute:
    LD      A, (BGM_MUTE)
    XOR     1
    LD      (BGM_MUTE), A
    JR      .no_key

.try_launch:
    LD      A, (BALL_STUCK)
    OR      A
    JR      Z, .no_key
    XOR     A
    LD      (BALL_STUCK), A
    LD      A, 1
    LD      (BALL_VX), A
    LD      A, 0xFE                 ; -2 upward!
    LD      (BALL_VY), A
    LD      A, SFX_PADDLE
    LD      (SFX_REQ), A
    JR      .no_key

.ser_left:
    LD      A, (PADDLE_X)
    SUB     8
    JR      C, .sl_clamp
    CP      PADDLE_MIN_X
    JR      NC, .sl_ok
.sl_clamp:
    LD      A, PADDLE_MIN_X
.sl_ok:
    LD      (PADDLE_X), A
    JR      .no_key

.ser_right:
    LD      A, (PADDLE_X)
    ADD     A, 8
    CP      PADDLE_MAX_X + 1
    JR      C, .sr_ok
    LD      A, PADDLE_MAX_X
.sr_ok:
    LD      (PADDLE_X), A

.no_key:
    ; If Game Over, just keep music playing & wait for SPACE/ESC
    LD      A, (GAME_OVER)
    OR      A
    JP      NZ, GAME_LOOP

    ; 2. Direct Held-Key Polling on Native Z80 Keyboard (Port 0x6D)!
    ;    Bit 5 = LEFT, Bit 7 = RIGHT -> silky-smooth 4 px/frame gliding!
    IN      A, (KBD_CTRL_PORT)
    BIT     5, A                    ; LEFT held?
    JR      Z, .chk_right_hold
    LD      A, (PADDLE_X)
    SUB     4
    JR      C, .hl_clamp
    CP      PADDLE_MIN_X
    JR      NC, .hl_ok
.hl_clamp:
    LD      A, PADDLE_MIN_X
.hl_ok:
    LD      (PADDLE_X), A
    JR      .done_paddle

.chk_right_hold:
    BIT     7, A                    ; RIGHT held?
    JR      Z, .done_paddle
    LD      A, (PADDLE_X)
    ADD     A, 4
    CP      PADDLE_MAX_X + 1
    JR      C, .hr_ok
    LD      A, PADDLE_MAX_X
.hr_ok:
    LD      (PADDLE_X), A

.done_paddle:
    ; 3. Update Ball physics (or keep docked on paddle)
    LD      A, (BALL_STUCK)
    OR      A
    JR      Z, .move_ball
    LD      A, (PADDLE_X)
    ADD     A, 13                   ; Centered on 32px paddle
    LD      (BALL_X), A
    LD      A, PADDLE_Y - BALL_SIZE
    LD      (BALL_Y), A
    JR      .draw_frame

.move_ball:
    CALL    STEP_BALL

    ; Check if level cleared (BRICKS_LEFT == 0)
    LD      A, (BRICKS_LEFT)
    OR      A
    JR      NZ, .draw_frame
    LD      A, SFX_CLEAR
    LD      (SFX_REQ), A
    LD      A, (LEVEL)
    INC     A
    CP      10
    JR      C, .lv_ok
    LD      A, 1
.lv_ok:
    LD      (LEVEL), A
    ; Brief celebratory pause (~1 sec) while fanfare plays
    LD      B, 45
.clr_wait:
    CALL    VDP_WAIT_VBLANK
    DJNZ    .clr_wait
    JP      START_LEVEL

.draw_frame:
    CALL    UPDATE_GAME_SPRITES
    JP      GAME_LOOP

; ------------------------------------------------------------------------------
; Ball Movement, Wall/Paddle/Brick Collisions & Life Loss
; ------------------------------------------------------------------------------
STEP_BALL:
    ; --- Horizontal step ---
    LD      A, (BALL_VX)
    LD      B, A
    LD      A, (BALL_X)
    ADD     A, B
    ; Check left wall (< WALL_LEFT)
    CP      WALL_LEFT
    JR      NC, .chk_rwall
    LD      A, WALL_LEFT
    LD      (BALL_X), A
    LD      A, (BALL_VX)
    NEG
    LD      (BALL_VX), A
    LD      A, SFX_WALL
    LD      (SFX_REQ), A
    JR      .chk_h_brick
.chk_rwall:
    CP      WALL_RIGHT - BALL_SIZE + 1
    JR      C, .store_bx
    LD      A, WALL_RIGHT - BALL_SIZE
    LD      (BALL_X), A
    LD      A, (BALL_VX)
    NEG
    LD      (BALL_VX), A
    LD      A, SFX_WALL
    LD      (SFX_REQ), A
    JR      .chk_h_brick
.store_bx:
    LD      (BALL_X), A

.chk_h_brick:
    CALL    CHECK_BRICK_HIT
    JR      Z, .step_y
    ; Hit a brick horizontally -> bounce VX!
    LD      A, (BALL_VX)
    NEG
    LD      (BALL_VX), A

.step_y:
    ; --- Vertical step ---
    LD      A, (BALL_VY)
    LD      B, A
    LD      A, (BALL_Y)
    ADD     A, B
    ; Check top wall (< WALL_TOP)
    CP      WALL_TOP
    JR      NC, .chk_bot
    LD      A, WALL_TOP
    LD      (BALL_Y), A
    LD      A, (BALL_VY)
    NEG
    LD      (BALL_VY), A
    LD      A, SFX_WALL
    LD      (SFX_REQ), A
    JR      .chk_v_brick

.chk_bot:
    ; Check bottom pit (>= 206 -> lost a life!)
    CP      206
    JR      C, .store_by
    ; Lost ball!
    LD      A, SFX_LOSE
    LD      (SFX_REQ), A
    LD      A, (LIVES)
    DEC     A
    LD      (LIVES), A
    CALL    DRAW_HUD_STATS
    LD      A, (LIVES)
    OR      A
    JR      NZ, .respawn_ball
    ; Game Over!
    LD      A, 1
    LD      (GAME_OVER), A
    CALL    DRAW_GAME_OVER
    RET
.respawn_ball:
    CALL    RESET_BALL_ON_PADDLE
    RET

.store_by:
    LD      (BALL_Y), A

.chk_v_brick:
    CALL    CHECK_BRICK_HIT
    JR      Z, .chk_paddle
    ; Hit a brick vertically -> bounce VY!
    LD      A, (BALL_VY)
    NEG
    LD      (BALL_VY), A
    RET

.chk_paddle:
    ; Only bounce off paddle when moving downward (BALL_VY > 0)
    LD      A, (BALL_VY)
    BIT     7, A
    RET     NZ
    ; Check Y overlap: BALL_Y + BALL_SIZE >= PADDLE_Y and BALL_Y <= PADDLE_Y + 6
    LD      A, (BALL_Y)
    CP      PADDLE_Y - BALL_SIZE
    RET     C
    CP      PADDLE_Y + 4
    RET     NC
    ; Check X overlap: ball center (BALL_X + 3) vs PADDLE_X .. PADDLE_X + 32
    LD      A, (BALL_X)
    ADD     A, 3                    ; Ball center X
    LD      B, A
    LD      A, (PADDLE_X)
    SUB     2                       ; Generous 2px edge catch
    CP      B
    RET     NC                      ; Ball is left of paddle
    LD      A, (PADDLE_X)
    ADD     A, PADDLE_W + 2
    CP      B
    RET     C                       ; Ball is right of paddle

    ; HIT PADDLE! Compute angle based on hit offset (0..35)
    LD      A, PADDLE_Y - BALL_SIZE
    LD      (BALL_Y), A
    ; VY = -2 (or -3 on Level >= 3!)
    LD      A, (LEVEL)
    CP      3
    LD      A, 0xFE                 ; -2
    JR      C, .set_vy
    LD      A, 0xFD                 ; -3
.set_vy:
    LD      (BALL_VY), A

    ; Offset = (BALL_X + 3) - PADDLE_X
    LD      A, (PADDLE_X)
    LD      C, A
    LD      A, B
    SUB     C                       ; Signed offset (~ -2 .. +34)
    BIT     7, A
    JR      NZ, .ang_fl
    CP      6
    JR      C, .ang_fl
    CP      12
    JR      C, .ang_ml
    CP      16
    JR      C, .ang_cl
    CP      20
    JR      C, .ang_cr
    CP      26
    JR      C, .ang_mr
    LD      A, 3                    ; Far right -> +3
    JR      .set_vx
.ang_fl:
    LD      A, 0xFD                 ; Far left -> -3
    JR      .set_vx
.ang_ml:
    LD      A, 0xFE                 ; Mid left -> -2
    JR      .set_vx
.ang_cl:
    LD      A, 0xFF                 ; Center left -> -1
    JR      .set_vx
.ang_cr:
    LD      A, 1                    ; Center right -> +1
    JR      .set_vx
.ang_mr:
    LD      A, 2                    ; Mid right -> +2
.set_vx:
    LD      (BALL_VX), A
    LD      A, SFX_PADDLE
    LD      (SFX_REQ), A
    RET

; ------------------------------------------------------------------------------
; Check if ball center hits an active brick; if so, smash it & return NZ!
; ------------------------------------------------------------------------------
CHECK_BRICK_HIT:
    LD      A, (BALL_Y)
    ADD     A, 3                    ; Ball center Y
    CP      BRICK_Y0
    JR      C, .no_hit
    SUB     BRICK_Y0
    CP      BRICK_ROWS * BRICK_PITCH_Y
    JR      NC, .no_hit
    ; row = A / 10
    LD      B, 0
.div10:
    CP      10
    JR      C, .got_row
    SUB     10
    INC     B
    JR      .div10
.got_row:
    ; B = row (0..4)
    LD      A, (BALL_X)
    ADD     A, 3                    ; Ball center X
    CP      BRICK_X0
    JR      C, .no_hit
    SUB     BRICK_X0
    CP      BRICK_COLS * BRICK_PITCH_X
    JR      NC, .no_hit
    ; col = A / 24
    LD      C, 0
.div24:
    CP      24
    JR      C, .got_col
    SUB     24
    INC     C
    JR      .div24
.got_col:
    ; B = row (0..4), C = col (0..9) -> idx = row * 10 + col
    LD      A, B
    ADD     A, A                    ; *2
    LD      D, A
    ADD     A, A                    ; *4
    ADD     A, A                    ; *8
    ADD     A, D                    ; *10
    ADD     A, C
    LD      E, A
    LD      D, 0
    LD      HL, BRICK_GRID
    ADD     HL, DE
    LD      A, (HL)
    OR      A
    JR      Z, .no_hit

    ; SMASH BRICK!
    LD      (HL), 0
    LD      A, (BRICKS_LEFT)
    DEC     A
    LD      (BRICKS_LEFT), A

    ; Add points: (5 - row) * 10 -> 50, 40, 30, 20, 10!
    PUSH    BC
    LD      A, 5
    SUB     B
    ADD     A, A                    ; *2
    LD      D, A
    ADD     A, A                    ; *4
    ADD     A, A                    ; *8
    ADD     A, D                    ; *10
    LD      E, A
    LD      D, 0
    LD      HL, (SCORE)
    ADD     HL, DE
    LD      (SCORE), HL

    ; Erase brick on screen via VDP_HMMV
    POP     BC
    CALL    ERASE_BRICK_RC
    CALL    DRAW_HUD_STATS

    LD      A, SFX_BRICK
    LD      (SFX_REQ), A
    LD      A, 1
    OR      A                       ; Return NZ (hit!)
    RET

.no_hit:
    XOR     A                       ; Return Z (no hit)
    RET

RESET_BALL_ON_PADDLE:
    LD      A, 112
    LD      (PADDLE_X), A
    LD      A, 1
    LD      (BALL_STUCK), A
    LD      A, 112 + 13
    LD      (BALL_X), A
    LD      A, PADDLE_Y - BALL_SIZE
    LD      (BALL_Y), A
    RET

; ------------------------------------------------------------------------------
; Clean Exit back to Monitor v2
; ------------------------------------------------------------------------------
EXIT_GAME:
    DI
    LD      A, 0x03                 ; Disable CTC Ch 0
    OUT     (CTC_CH0_PORT), A
    CALL    YM_SILENCE_ALL
    IM      1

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

    LD      A, 1
    LD      B, MMU_ROM_SELECT
    CALL    MMU_SetPage2
    CALL    0x8000                  ; Monitor v2 VDP_T2_Init
    LD      A, 2
    LD      B, MMU_RAM_SELECT
    CALL    MMU_SetPage2

    CALL    VDP_Clear_Screen
    LD      HL, 0x0000
    LD      (CURSOR_IDX), HL
    LD      A, (SAVED_STDIO)
    LD      (STDIO_STREAM_SELECT), A
    RET

; ==============================================================================
; IM 2 BACKGROUND ISR: Z80 CTC Ch 0 @ 200.32 Hz -> 50.08 Hz BGM + SFX Engine!
; Ch 0..3 = Upbeat Arcade BGM, Ch 4 = Lock-Free Arcade SFX!
; ==============================================================================
ISR_CTC_AUDIO:
    PUSH    AF
    PUSH    BC
    PUSH    DE
    PUSH    HL

    LD      A, (TICK_DIV)
    INC     A
    AND     0x03
    LD      (TICK_DIV), A
    JP      NZ, .isr_done

    ; --- 1. Process Lock-Free SFX Channel (YM3812 Ch 4) ---
    LD      A, (SFX_REQ)
    OR      A
    JR      Z, .sfx_decay
    LD      B, A
    XOR     A
    LD      (SFX_REQ), A
    CALL    ISR_TRIGGER_SFX
    JR      .do_bgm

.sfx_decay:
    LD      A, (SFX_TIMER)
    OR      A
    JR      Z, .do_bgm
    DEC     A
    LD      (SFX_TIMER), A
    JR      NZ, .do_bgm
    ; Key-Off Ch 4 SFX when timer expires
    LD      D, 0xB4
    XOR     A
    CALL    YM_WRITE_ISR

    ; --- 2. Process 4-Channel Arcade BGM (Ch 0..3) ---
.do_bgm:
    LD      A, (BGM_MUTE)
    OR      A
    JR      Z, .bgm_active
    ; Silence Ch 0..3 if muted
    LD      D, 0xB0
    XOR     A
    CALL    YM_WRITE_ISR
    LD      D, 0xB1
    XOR     A
    CALL    YM_WRITE_ISR
    LD      D, 0xB2
    XOR     A
    CALL    YM_WRITE_ISR
    LD      D, 0xB3
    XOR     A
    CALL    YM_WRITE_ISR
    JR      .isr_done

.bgm_active:
    LD      A, (STEP_TIMER)
    OR      A
    JR      Z, .bgm_step
    DEC     A
    LD      (STEP_TIMER), A
    JR      .isr_done

.bgm_step:
    LD      A, (STEP_SPEED)
    DEC     A
    LD      (STEP_TIMER), A

    LD      A, (SONG_STEP)
    LD      E, A
    LD      D, 0
    LD      HL, PAT_LEAD
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 0
    CALL    ISR_PLAY_MELODY_CH

    LD      A, (SONG_STEP)
    LD      E, A
    LD      D, 0
    LD      HL, PAT_ARP
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 1
    CALL    ISR_PLAY_MELODY_CH

    LD      A, (SONG_STEP)
    LD      E, A
    LD      D, 0
    LD      HL, PAT_BASS
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 2
    CALL    ISR_PLAY_MELODY_CH

    LD      A, (SONG_STEP)
    LD      E, A
    LD      D, 0
    LD      HL, PAT_DRUM
    ADD     HL, DE
    LD      A, (HL)
    CALL    ISR_PLAY_DRUM_CH

    LD      A, (SONG_STEP)
    INC     A
    AND     0x3F
    LD      (SONG_STEP), A

.isr_done:
    POP     HL
    POP     DE
    POP     BC
    POP     AF
    EI
    RETI

ISR_DUMMY_RETI:
    EI
    RETI

; Trigger Arcade SFX B (1..5) on YM3812 Channel 4
ISR_TRIGGER_SFX:
    ; Key-Off Ch 4 first
    LD      D, 0xB4
    XOR     A
    CALL    YM_WRITE_ISR

    LD      A, B
    CP      SFX_WALL
    JR      Z, .s_wall
    CP      SFX_PADDLE
    JR      Z, .s_paddle
    CP      SFX_BRICK
    JR      Z, .s_brick
    CP      SFX_LOSE
    JR      Z, .s_lose

    ; SFX_CLEAR: Bright high victory chime!
    LD      D, 0xA4
    LD      A, 0x87
    CALL    YM_WRITE_ISR
    LD      D, 0xB4
    LD      A, 0x36                 ; Block 5, high B
    CALL    YM_WRITE_ISR
    LD      A, 18
    LD      (SFX_TIMER), A
    RET

.s_wall:
    ; Crisp high ping
    LD      D, 0xA4
    LD      A, 0xB0
    CALL    YM_WRITE_ISR
    LD      D, 0xB4
    LD      A, 0x35                 ; Block 5, E
    CALL    YM_WRITE_ISR
    LD      A, 3
    LD      (SFX_TIMER), A
    RET

.s_paddle:
    ; Punchy arcade boing
    LD      D, 0xA4
    LD      A, 0x57
    CALL    YM_WRITE_ISR
    LD      D, 0xB4
    LD      A, 0x31                 ; Block 4, C
    CALL    YM_WRITE_ISR
    LD      A, 5
    LD      (SFX_TIMER), A
    RET

.s_brick:
    ; Bright crisp brick smash!
    LD      D, 0xA4
    LD      A, 0x41
    CALL    YM_WRITE_ISR
    LD      D, 0xB4
    LD      A, 0x36                 ; Block 5, A
    CALL    YM_WRITE_ISR
    LD      A, 4
    LD      (SFX_TIMER), A
    RET

.s_lose:
    ; Low sad buzz
    LD      D, 0xA4
    LD      A, 0x81
    CALL    YM_WRITE_ISR
    LD      D, 0xB4
    LD      A, 0x29                 ; Block 2, D
    CALL    YM_WRITE_ISR
    LD      A, 16
    LD      (SFX_TIMER), A
    RET

ISR_PLAY_MELODY_CH:
    OR      A
    RET     Z
    CP      0xFF
    JR      NZ, .trig
    LD      A, 0xB0
    ADD     A, C
    LD      D, A
    XOR     A
    CALL    YM_WRITE_ISR
    RET
.trig:
    PUSH    AF
    LD      A, 0xB0
    ADD     A, C
    LD      D, A
    XOR     A
    CALL    YM_WRITE_ISR
    POP     AF
    LD      B, A
    AND     0x0F
    ADD     A, A
    LD      E, A
    LD      D, 0
    LD      HL, OPL2_FNUMS
    ADD     HL, DE
    LD      E, (HL)
    INC     HL
    LD      H, (HL)
    LD      A, 0xA0
    ADD     A, C
    LD      D, A
    LD      A, E
    CALL    YM_WRITE_ISR
    LD      A, B
    AND     0x70
    RRCA
    RRCA
    OR      0x20
    OR      H
    LD      E, A
    LD      A, 0xB0
    ADD     A, C
    LD      D, A
    LD      A, E
    CALL    YM_WRITE_ISR
    RET

ISR_PLAY_DRUM_CH:
    OR      A
    RET     Z
    LD      B, A
    LD      D, 0xB3
    XOR     A
    CALL    YM_WRITE_ISR
    LD      A, B
    CP      1
    JR      Z, .dk
    CP      2
    JR      Z, .ds
    LD      D, 0x48
    LD      A, 0x00
    CALL    YM_WRITE_ISR
    LD      D, 0x8B
    LD      A, 0xFC
    CALL    YM_WRITE_ISR
    LD      D, 0xA3
    LD      A, 0x87
    CALL    YM_WRITE_ISR
    LD      D, 0xB3
    LD      A, 0x3A
    CALL    YM_WRITE_ISR
    RET
.dk:
    LD      D, 0x48
    LD      A, 0x10
    CALL    YM_WRITE_ISR
    LD      D, 0x8B
    LD      A, 0xF8
    CALL    YM_WRITE_ISR
    LD      D, 0xA3
    LD      A, 0x57
    CALL    YM_WRITE_ISR
    LD      D, 0xB3
    LD      A, 0x25
    CALL    YM_WRITE_ISR
    RET
.ds:
    LD      D, 0x48
    LD      A, 0x00
    CALL    YM_WRITE_ISR
    LD      D, 0x8B
    LD      A, 0xF7
    CALL    YM_WRITE_ISR
    LD      D, 0xA3
    LD      A, 0x20
    CALL    YM_WRITE_ISR
    LD      D, 0xB3
    LD      A, 0x32
    CALL    YM_WRITE_ISR
    RET

YM_WRITE_ISR:
    PUSH    BC
    PUSH    AF
    LD      A, D
    OUT     (YM_ADDR), A
    LD      B, 3
.ya:
    DJNZ    .ya
    POP     AF
    OUT     (YM_DATA), A
    LD      B, 20
.yd:
    DJNZ    .yd
    POP     BC
    RET

YM_SILENCE_ALL:
    LD      B, 9
    LD      D, 0xB0
.ys:
    XOR     A
    CALL    YM_WRITE_ISR
    INC     D
    DJNZ    .ys
    RET

YM_INIT_PATCHES:
    LD      D, 0x01
.yc:
    XOR     A
    CALL    YM_WRITE_ISR
    INC     D
    LD      A, D
    CP      0xF6
    JR      NZ, .yc
    LD      D, 0x01
    LD      A, 0x20
    CALL    YM_WRITE_ISR
    LD      HL, YM_PATCH_DATA
.yp:
    LD      D, (HL)
    LD      A, D
    OR      A
    RET     Z
    INC     HL
    LD      A, (HL)
    INC     HL
    CALL    YM_WRITE_ISR
    JR      .yp

; ==============================================================================
; V9938 Arena, Bricks, HUD & Mode 2 Hardware Sprites
; ==============================================================================
INIT_SCREEN5_SPRITES:
    CALL    VDP_WAIT_CE
    LD      C, 0
    LD      A, 0x06
    CALL    VDP_Write_Reg
    LD      C, 1
    LD      A, 0x42                 ; Display ON, 16x16 sprites
    CALL    VDP_Write_Reg
    LD      C, 2
    LD      A, 0x1F                 ; Page 0
    CALL    VDP_Write_Reg
    LD      C, 5
    LD      A, 0xEF                 ; Sprite Attr @ 0x07600
    CALL    VDP_Write_Reg
    LD      C, 11
    XOR     A
    CALL    VDP_Write_Reg
    LD      C, 6
    LD      A, 0x0F                 ; Sprite Pat @ 0x07800
    CALL    VDP_Write_Reg
    LD      C, 7
    LD      A, 0x00
    CALL    VDP_Write_Reg
    LD      C, 8
    LD      A, 0x28                 ; TP=1, Sprites ON, 64Kx4
    CALL    VDP_Write_Reg
    LD      C, 9
    LD      A, 0x82                 ; 212 lines, PAL 50 Hz
    CALL    VDP_Write_Reg
    LD      C, 23
    XOR     A
    CALL    VDP_Write_Reg

    LD      C, 16
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    LD      HL, ARK_PAL16
    LD      B, 32
.ap_lp:
    LD      A, (HL)
    OUT     (VDP_PAL), A
    CALL    VDP_IO_DELAY
    INC     HL
    DJNZ    .ap_lp
    RET

UPLOAD_GAME_SPRITES:
    ; Upload 3 sprite patterns @ 0x07800:
    ;   Pat 0 (0x00): Left half of chrome Vaus paddle (16x6)
    ;   Pat 1 (0x04): Right half of chrome Vaus paddle (16x6)
    ;   Pat 2 (0x08): 6x6 Glowing arcade ball
    LD      A, 1
    LD      HL, 0x3800
    CALL    VDP_SET_VRAM_WR
    LD      HL, GAME_SPRITE_PATS
    LD      B, 96
.ugs_p:
    LD      A, (HL)
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    INC     HL
    DJNZ    .ugs_p

    ; Multi-Color Tables @ 0x07400 (3 sprites * 16 rows)
    LD      A, 1
    LD      HL, 0x3400
    CALL    VDP_SET_VRAM_WR
    ; Sprite 0 & 1 (Paddle L & R): shiny white/cyan/blue metallic gradient
    LD      B, 2
.ugs_pad:
    PUSH    BC
    LD      HL, PADDLE_COLORS
    LD      B, 16
.ugs_pr:
    LD      A, (HL)
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    INC     HL
    DJNZ    .ugs_pr
    POP     BC
    DJNZ    .ugs_pad
    ; Sprite 2 (Ball): bright white/gold glow
    LD      HL, BALL_COLORS
    LD      B, 16
.ugs_br:
    LD      A, (HL)
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    INC     HL
    DJNZ    .ugs_br
    RET

UPDATE_GAME_SPRITES:
    LD      A, 1
    LD      HL, 0x3600
    CALL    VDP_SET_VRAM_WR
    ; Sprite 0: Paddle Left
    LD      A, PADDLE_Y - 1
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    LD      A, (PADDLE_X)
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    XOR     A                       ; Pat #0
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    XOR     A
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    ; Sprite 1: Paddle Right
    LD      A, PADDLE_Y - 1
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    LD      A, (PADDLE_X)
    ADD     A, 16
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    LD      A, 4                    ; Pat #1
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    XOR     A
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    ; Sprite 2: Ball
    LD      A, (BALL_Y)
    DEC     A
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    LD      A, (BALL_X)
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    LD      A, 8                    ; Pat #2
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    XOR     A
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    ; End marker
    LD      A, 0xD8
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    RET

DRAW_ARENA_AND_HUD:
    ; Clear screen to Space Black
    LD      HL, 0
    LD      DE, 0
    LD      BC, 256
    LD      IX, 212
    LD      A, 0x00
    CALL    VDP_HMMV

    ; Top HUD bar (Y = 0..21)
    LD      HL, 0
    LD      DE, 0
    LD      BC, 256
    LD      IX, 22
    LD      A, 0x11                 ; Deep Navy
    CALL    VDP_HMMV

    ; Metallic Arena Frame (Top wall Y=22..25, Left X=0..7, Right X=248..255)
    LD      HL, 0
    LD      DE, 22
    LD      BC, 256
    LD      IX, 4
    LD      A, 0x33                 ; Bright Cyan top wall
    CALL    VDP_HMMV

    LD      HL, 0
    LD      DE, 26
    LD      BC, 8
    LD      IX, 186
    LD      A, 0x44                 ; Steel Blue left wall
    CALL    VDP_HMMV
    LD      HL, 6
    LD      DE, 26
    LD      BC, 2
    LD      IX, 186
    LD      A, 0x33                 ; Cyan inner bevel
    CALL    VDP_HMMV

    LD      HL, 248
    LD      DE, 26
    LD      BC, 8
    LD      IX, 186
    LD      A, 0x44                 ; Steel Blue right wall
    CALL    VDP_HMMV
    LD      HL, 248
    LD      DE, 26
    LD      BC, 2
    LD      IX, 186
    LD      A, 0x33                 ; Cyan inner bevel
    CALL    VDP_HMMV

    ; Static HUD Labels
    LD      HL, STR_SCORE
    LD      B, 8
    LD      C, 7
    LD      A, 5                    ; Gold
    CALL    DRAW_TEXT_S5

    LD      HL, STR_LVL
    LD      B, 112
    LD      C, 7
    LD      A, 3                    ; Cyan
    CALL    DRAW_TEXT_S5

    LD      HL, STR_LIVES
    LD      B, 176
    LD      C, 7
    LD      A, 9                    ; Green
    CALL    DRAW_TEXT_S5

    CALL    DRAW_HUD_STATS
    RET

; Render live 4-digit decimal SCORE, LEVEL, and LIVES into Top HUD
DRAW_HUD_STATS:
    ; Convert 16-bit SCORE to 4 ASCII digits in NUM_BUF
    LD      HL, (SCORE)
    LD      DE, NUM_BUF
    LD      BC, 1000
    CALL    DIV_DIGIT
    LD      BC, 100
    CALL    DIV_DIGIT
    LD      BC, 10
    CALL    DIV_DIGIT
    LD      A, L
    ADD     A, '0'
    LD      (DE), A
    INC     DE
    XOR     A
    LD      (DE), A

    LD      HL, NUM_BUF
    LD      B, 56
    LD      C, 7
    LD      A, 15                   ; White
    CALL    DRAW_TEXT_S5

    ; Level digit
    LD      A, (LEVEL)
    ADD     A, '0'
    LD      (NUM_BUF), A
    XOR     A
    LD      (NUM_BUF + 1), A
    LD      HL, NUM_BUF
    LD      B, 144
    LD      C, 7
    LD      A, 15
    CALL    DRAW_TEXT_S5

    ; Lives digit
    LD      A, (LIVES)
    ADD     A, '0'
    LD      (NUM_BUF), A
    XOR     A
    LD      (NUM_BUF + 1), A
    LD      HL, NUM_BUF
    LD      B, 224
    LD      C, 7
    LD      A, 15
    CALL    DRAW_TEXT_S5
    RET

DIV_DIGIT:
    LD      A, '0' - 1
.dd_lp:
    INC     A
    OR      A
    SBC     HL, BC
    JR      NC, .dd_lp
    ADD     HL, BC
    LD      (DE), A
    INC     DE
    RET

DRAW_GAME_OVER:
    LD      HL, 48
    LD      DE, 104
    LD      BC, 160
    LD      IX, 36
    LD      A, 0x11
    CALL    VDP_HMMV
    LD      HL, 48
    LD      DE, 104
    LD      BC, 160
    LD      IX, 2
    LD      A, 0xBB                 ; Crimson border
    CALL    VDP_HMMV
    LD      HL, 48
    LD      DE, 138
    LD      BC, 160
    LD      IX, 2
    LD      A, 0xBB
    CALL    VDP_HMMV

    LD      HL, STR_GAMEOVER        ; "GAME OVER!"
    LD      B, 88
    LD      C, 111
    LD      A, 11                   ; Red
    CALL    DRAW_TEXT_S5
    LD      HL, STR_RETRY           ; "SPACE:RETRY"
    LD      B, 84
    LD      C, 124
    LD      A, 15                   ; White
    CALL    DRAW_TEXT_S5
    RET

; Populate BRICK_GRID (50 bytes) based on (LEVEL - 1) % 3
INIT_LEVEL_BRICKS:
    LD      A, (LEVEL)
    DEC     A
.mod3:
    CP      3
    JR      C, .got_l
    SUB     3
    JR      .mod3
.got_l:
    LD      HL, LEVEL1_MAP
    OR      A
    JR      Z, .copy_m
    LD      HL, LEVEL2_MAP
    CP      1
    JR      Z, .copy_m
    LD      HL, LEVEL3_MAP
.copy_m:
    LD      DE, BRICK_GRID
    LD      BC, BRICK_COLS * BRICK_ROWS
    LDIR
    ; Count active bricks
    LD      HL, BRICK_GRID
    LD      B, BRICK_COLS * BRICK_ROWS
    LD      C, 0
.cnt_b:
    LD      A, (HL)
    OR      A
    JR      Z, .cnt_z
    INC     C
.cnt_z:
    INC     HL
    DJNZ    .cnt_b
    LD      A, C
    LD      (BRICKS_LEFT), A
    RET

DRAW_ALL_BRICKS:
    LD      HL, BRICK_GRID
    LD      B, 0                    ; row = 0..4
.dab_r:
    LD      C, 0                    ; col = 0..9
.dab_c:
    LD      A, (HL)
    OR      A
    JR      Z, .dab_skip
    PUSH    HL
    PUSH    BC
    CALL    DRAW_BRICK_RC
    POP     BC
    POP     HL
.dab_skip:
    INC     HL
    INC     C
    LD      A, C
    CP      BRICK_COLS
    JR      NZ, .dab_c
    INC     B
    LD      A, B
    CP      BRICK_ROWS
    JR      NZ, .dab_r
    RET

; Draw beveled brick at (B = row, C = col)
DRAW_BRICK_RC:
    ; Compute DX = BRICK_X0 + col * 24, DY = BRICK_Y0 + row * 10
    PUSH    BC
    ; Color from BRICK_ROW_COLORS[B]
    LD      E, B
    LD      D, 0
    LD      HL, BRICK_ROW_COLORS
    ADD     HL, DE
    LD      A, (HL)
    LD      (CUR_BRK_CLR), A

    ; DY = 34 + B*10
    LD      A, B
    ADD     A, A
    LD      D, A
    ADD     A, A
    ADD     A, A
    ADD     A, D
    ADD     A, BRICK_Y0
    LD      E, A
    LD      D, 0                    ; DE = DY

    ; DX = 9 + C*24
    LD      A, C
    ADD     A, A                    ; *2
    ADD     A, A                    ; *4
    ADD     A, A                    ; *8
    LD      L, A
    ADD     A, A                    ; *16
    ADD     A, L                    ; *24
    ADD     A, BRICK_X0
    LD      L, A
    LD      H, 0                    ; HL = DX

    ; Main 22x8 brick body
    PUSH    HL
    PUSH    DE
    LD      BC, BRICK_W
    LD      IX, BRICK_H
    LD      A, (CUR_BRK_CLR)
    CALL    VDP_HMMV
    POP     DE
    POP     HL

    ; Crisp 1px white top highlight bevel (22x1)
    LD      BC, BRICK_W
    LD      IX, 1
    LD      A, 0xFF                 ; White glint
    CALL    VDP_HMMV
    POP     BC
    RET

; Erase brick at (B = row, C = col)
ERASE_BRICK_RC:
    ; DY = 34 + B*10
    LD      A, B
    ADD     A, A
    LD      D, A
    ADD     A, A
    ADD     A, A
    ADD     A, D
    ADD     A, BRICK_Y0
    LD      E, A
    LD      D, 0
    ; DX = 9 + C*24
    LD      A, C
    ADD     A, A
    ADD     A, A
    ADD     A, A
    LD      L, A
    ADD     A, A
    ADD     A, L
    ADD     A, BRICK_X0
    LD      L, A
    LD      H, 0
    LD      BC, BRICK_W
    LD      IX, BRICK_H
    XOR     A                       ; Black
    CALL    VDP_HMMV
    RET

; ==============================================================================
; Compact 5x7 Pixel Font Renderer (SCREEN 5, Page 0, Navy BG = 1)
; ==============================================================================
DRAW_TEXT_S5:
    LD      (TXT_COLOR), A
    LD      A, B
    LD      (TXT_X), A
    LD      A, C
    LD      (TXT_Y), A
.dt_lp:
    LD      A, (HL)
    OR      A
    RET     Z
    PUSH    HL
    CALL    DRAW_CHAR_S5
    LD      A, (TXT_X)
    ADD     A, 8
    LD      (TXT_X), A
    POP     HL
    INC     HL
    JR      .dt_lp

DRAW_CHAR_S5:
    LD      HL, FONT_5X7_TABLE
.fg_lp:
    LD      B, (HL)
    LD      C, A
    LD      A, B
    OR      A
    RET     Z
    LD      A, C
    CP      B
    JR      Z, .fg_hit
    LD      DE, 8
    ADD     HL, DE
    JR      .fg_lp
.fg_hit:
    INC     HL
    LD      A, (TXT_Y)
    LD      (CUR_ROW_Y), A
    LD      B, 7
.rlp:
    PUSH    BC
    PUSH    HL
    LD      A, (HL)
    LD      (CUR_ROW_BITS), A
    LD      A, (CUR_ROW_Y)
    LD      H, A
    SRL     H
    LD      L, 0
    RR      L
    LD      A, (TXT_X)
    SRL     A
    OR      L
    LD      L, A
    LD      A, H
    RLCA
    RLCA
    AND     0x03
    CALL    VDP_SET_VRAM_WR
    LD      A, (CUR_ROW_BITS)
    LD      C, A
    LD      B, 3
.pxp:
    LD      D, 1
    SLA     C
    JR      NC, .lbg
    LD      A, (TXT_COLOR)
    LD      D, A
.lbg:
    LD      A, D
    RLCA
    RLCA
    RLCA
    RLCA
    LD      E, A
    LD      D, 1
    SLA     C
    JR      NC, .rbg
    LD      A, (TXT_COLOR)
    LD      D, A
.rbg:
    LD      A, E
    OR      D
    OUT     (VDP_DATA), A
    CALL    VDP_VRAM_DELAY
    DJNZ    .pxp
    LD      A, (CUR_ROW_Y)
    INC     A
    LD      (CUR_ROW_Y), A
    POP     HL
    INC     HL
    POP     BC
    DJNZ    .rlp
    RET

; ==============================================================================
; V9938 10 MHz-Safe Low-Level Helpers
; ==============================================================================
VDP_IO_DELAY:
    PUSH    BC
    LD      B, 4
.vid:
    DJNZ    .vid
    POP     BC
    RET

VDP_VRAM_DELAY:
    PUSH    BC
    LD      B, 5
.vvd:
    DJNZ    .vvd
    POP     BC
    RET

VDP_Write_Reg:
    PUSH    AF
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    LD      A, C
    OR      0x80
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    POP     AF
    RET

VDP_OUT_IREG:
    OUT     (VDP_IREG), A
    CALL    VDP_IO_DELAY
    RET

VDP_SET_VRAM_WR:
    PUSH    AF
    LD      C, 14
    AND     0x07
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    LD      A, L
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    LD      A, H
    AND     0x3F
    OR      0x40
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    POP     AF
    RET

VDP_WAIT_CE:
    PUSH    AF
    PUSH    BC
    LD      C, 15
    LD      A, 2
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
.wce:
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
    BIT     0, A
    JR      NZ, .wce
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    POP     BC
    POP     AF
    RET

VDP_WAIT_VBLANK:
    PUSH    AF
    PUSH    BC
    LD      C, 15
    LD      A, 2
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
.wvb0:
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
    BIT     6, A
    JR      NZ, .wvb0
.wvb1:
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
    BIT     6, A
    JR      Z, .wvb1
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    POP     BC
    POP     AF
    RET

VDP_HMMV:
    PUSH    AF
    CALL    VDP_WAIT_CE
    LD      A, 36
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    LD      A, 17 | 0x80
    OUT     (VDP_CTRL), A
    CALL    VDP_IO_DELAY
    LD      A, L
    CALL    VDP_OUT_IREG
    LD      A, H
    CALL    VDP_OUT_IREG
    LD      A, E
    CALL    VDP_OUT_IREG
    LD      A, D
    CALL    VDP_OUT_IREG
    LD      A, C
    CALL    VDP_OUT_IREG
    LD      A, B
    CALL    VDP_OUT_IREG
    LD      A, IXL
    CALL    VDP_OUT_IREG
    LD      A, IXH
    CALL    VDP_OUT_IREG
    POP     AF
    CALL    VDP_OUT_IREG
    XOR     A
    CALL    VDP_OUT_IREG
    LD      A, 0xC0
    CALL    VDP_OUT_IREG
    CALL    VDP_WAIT_CE
    RET

; ==============================================================================
; Data Tables: Palette, Sprites, Levels, OPL2 Patches & Arcade BGM!
; ==============================================================================
ARK_PAL16:
    DB 0x00, 0x00   ; 0:  Space Black
    DB 0x03, 0x01   ; 1:  HUD Navy
    DB 0x13, 0x01   ; 2:  Dark Slate
    DB 0x17, 0x06   ; 3:  Electric Cyan (Wall bevel / Row 4 bricks / Paddle)
    DB 0x05, 0x03   ; 4:  Steel Blue (Walls / Paddle bottom)
    DB 0x71, 0x06   ; 5:  Bright Gold (Row 2 bricks / Score)
    DB 0x75, 0x01   ; 6:  Neon Magenta
    DB 0x57, 0x00   ; 7:  Violet
    DB 0x06, 0x05   ; 8:  Teal
    DB 0x12, 0x07   ; 9:  Neon Green (Row 3 bricks / Lives)
    DB 0x70, 0x04   ; 10: Vivid Orange (Row 1 bricks)
    DB 0x71, 0x01   ; 11: Crimson Red (Row 0 bricks / Game Over)
    DB 0x47, 0x03   ; 12: Lavender
    DB 0x67, 0x06   ; 13: Ice Cyan
    DB 0x74, 0x07   ; 14: Bright Yellow (Ball glow)
    DB 0x77, 0x07   ; 15: Pure White (Bevel / Text / Paddle shine)

BRICK_ROW_COLORS:
    DB 0xBB, 0xAA, 0x55, 0x99, 0x33 ; Red, Orange, Gold, Green, Cyan

; 3 Level Layouts (10 cols x 5 rows)
LEVEL1_MAP:
    DB 1,1,1,1,1,1,1,1,1,1
    DB 1,1,1,1,1,1,1,1,1,1
    DB 1,1,1,1,1,1,1,1,1,1
    DB 1,1,1,1,1,1,1,1,1,1
    DB 1,1,1,1,1,1,1,1,1,1

LEVEL2_MAP:
    DB 1,0,1,0,1,1,0,1,0,1
    DB 0,1,0,1,1,1,1,0,1,0
    DB 1,0,1,1,0,0,1,1,0,1
    DB 0,1,1,0,1,1,0,1,1,0
    DB 1,1,0,1,0,0,1,0,1,1

LEVEL3_MAP:
    DB 0,0,1,1,1,1,1,1,0,0
    DB 0,1,1,0,1,1,0,1,1,0
    DB 1,1,0,1,1,1,1,0,1,1
    DB 0,1,1,0,1,1,0,1,1,0
    DB 0,0,1,1,1,1,1,1,0,0

; Mode 2 16x16 Sprite Patterns (32 bytes each: TL, BL, TR, BR)
GAME_SPRITE_PATS:
    ; Pat 0: Paddle Left Half (16x6 rounded capsule)
    DB 0x3F, 0x7F, 0xFF, 0xFF, 0x7F, 0x3F, 0x00, 0x00
    DS 8, 0x00
    DB 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x00
    DS 8, 0x00
    ; Pat 1: Paddle Right Half (16x6 rounded capsule)
    DB 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x00
    DS 8, 0x00
    DB 0xFC, 0xFE, 0xFF, 0xFF, 0xFE, 0xFC, 0x00, 0x00
    DS 8, 0x00
    ; Pat 2: 6x6 Glowing Arcade Ball
    DB 0x78, 0xFC, 0xFC, 0xFC, 0xFC, 0x78, 0x00, 0x00
    DS 24, 0x00

PADDLE_COLORS:
    DB 15, 13, 3, 3, 4, 4,  0,0,0,0,0,0,0,0,0,0
BALL_COLORS:
    DB 15, 15, 14, 14, 5, 10,  0,0,0,0,0,0,0,0,0,0

; OPL2 F-Numbers @ 3.579545 MHz
OPL2_FNUMS:
    DW 343, 363, 385, 408, 432, 458, 485, 514, 544, 577, 611, 647

N_C2 EQU 0x20
N_D2 EQU 0x22
N_E2 EQU 0x24
N_F2 EQU 0x25
N_G2 EQU 0x27
N_A2 EQU 0x29
N_B2 EQU 0x2B
N_C3 EQU 0x30
N_D3 EQU 0x32
N_E3 EQU 0x34
N_F3 EQU 0x35
N_G3 EQU 0x37
N_A3 EQU 0x39
N_B3 EQU 0x3B
N_C4 EQU 0x40
N_D4 EQU 0x42
N_E4 EQU 0x44
N_F4 EQU 0x45
N_G4 EQU 0x47
N_A4 EQU 0x49
N_B4 EQU 0x4B
N_C5 EQU 0x50
N_D5 EQU 0x52
N_E5 EQU 0x54
N_F5 EQU 0x55
N_G5 EQU 0x57
N_A5 EQU 0x59

; YM3812 FM Patches: Ch 0..3 Arcade BGM + Ch 4 Crisp Arcade SFX!
YM_PATCH_DATA:
    ; Ch 0: Bright Arcade Lead (Mod=0x00, Car=0x03)
    DB 0x20, 0x21,  0x40, 0x18,  0x60, 0xF3,  0x80, 0x36,  0xE0, 0x00
    DB 0x23, 0x21,  0x43, 0x08,  0x63, 0xF2,  0x83, 0x26,  0xE3, 0x01
    DB 0xC0, 0x08
    ; Ch 1: Light Chiptune Arp (Mod=0x01, Car=0x04)
    DB 0x21, 0x02,  0x41, 0x1E,  0x61, 0xF5,  0x81, 0x77,  0xE1, 0x00
    DB 0x24, 0x01,  0x44, 0x0E,  0x64, 0xF4,  0x84, 0x57,  0xE4, 0x00
    DB 0xC1, 0x04
    ; Ch 2: Bouncy Arcade Bass (Mod=0x02, Car=0x05)
    DB 0x22, 0x01,  0x42, 0x14,  0x62, 0xF4,  0x82, 0x57,  0xE2, 0x01
    DB 0x25, 0x01,  0x45, 0x08,  0x65, 0xF3,  0x85, 0x47,  0xE5, 0x00
    DB 0xC2, 0x0A
    ; Ch 3: FM Drums (Mod=0x08, Car=0x0B)
    DB 0x28, 0x0F,  0x48, 0x00,  0x68, 0xF8,  0x88, 0xFA,  0xE8, 0x02
    DB 0x2B, 0x01,  0x4B, 0x08,  0x6B, 0xF7,  0x8B, 0xF8,  0xEB, 0x00
    DB 0xC3, 0x0E
    ; Ch 4: Dedicated Punchy Arcade SFX (Mod=0x09, Car=0x0C) ? louder than BGM!
    DB 0x29, 0x03,  0x49, 0x0A,  0x69, 0xF6,  0x89, 0x58,  0xE9, 0x02
    DB 0x2C, 0x01,  0x4C, 0x00,  0x6C, 0xF5,  0x8C, 0x38,  0xEC, 0x01
    DB 0xC4, 0x0C
    DB 0x00

; Cheerful Upbeat Arcade BGM (C - G - Am - F progression!)
PAT_LEAD:
    DB N_C5, 0, N_E5, 0, N_G5, 0, N_E5, N_C5,  N_D5, 0, N_E5, 0, N_C5, 0, 0xFF, 0
    DB N_B4, 0, N_D5, 0, N_G5, 0, N_D5, N_B4,  N_C5, 0, N_D5, 0, N_B4, 0, 0xFF, 0
    DB N_A4, 0, N_C5, 0, N_E5, 0, N_A5, N_G5,  N_E5, 0, N_C5, 0, N_D5, 0, N_E5, 0
    DB N_F5, 0, N_E5, 0, N_D5, 0, N_C5, N_D5,  N_E5, 0, N_D5, 0, N_C5, 0, 0xFF, 0

PAT_ARP:
    DB N_C4, N_E4, N_G4, N_C5, N_G4, N_E4, N_C4, N_E4,  N_C4, N_E4, N_G4, N_C5, N_G4, N_E4, N_G4, N_E4
    DB N_G3, N_B3, N_D4, N_G4, N_D4, N_B3, N_G3, N_B3,  N_G3, N_B3, N_D4, N_G4, N_D4, N_B3, N_D4, N_B3
    DB N_A3, N_C4, N_E4, N_A4, N_E4, N_C4, N_A3, N_C4,  N_A3, N_C4, N_E4, N_A4, N_E4, N_C4, N_E4, N_C4
    DB N_F3, N_A3, N_C4, N_F4, N_C4, N_A3, N_F3, N_A3,  N_G3, N_B3, N_D4, N_G4, N_D4, N_B3, N_D4, N_B3

PAT_BASS:
    DB N_C2, 0, N_C3, 0, N_C2, 0, N_G2, 0,  N_C2, 0, N_C3, 0, N_C2, N_D2, N_E2, 0
    DB N_G2, 0, N_G3, 0, N_G2, 0, N_D2, 0,  N_G2, 0, N_G3, 0, N_G2, N_A2, N_B2, 0
    DB N_A2, 0, N_A3, 0, N_A2, 0, N_E2, 0,  N_A2, 0, N_A3, 0, N_A2, N_G2, N_E2, 0
    DB N_F2, 0, N_F3, 0, N_F2, 0, N_C2, 0,  N_G2, 0, N_G3, 0, N_G2, N_A2, N_B2, 0

PAT_DRUM:
    DB 1, 0, 3, 0, 2, 0, 3, 0,  1, 0, 3, 0, 2, 0, 3, 3
    DB 1, 0, 3, 0, 2, 0, 3, 0,  1, 0, 3, 0, 2, 0, 3, 2
    DB 1, 0, 3, 0, 2, 0, 3, 0,  1, 0, 3, 0, 2, 0, 3, 3
    DB 1, 0, 3, 0, 2, 0, 3, 1,  1, 0, 2, 0, 2, 3, 2, 2

STR_SCORE:      DB "SCORE:", 0
STR_LVL:        DB "LVL:", 0
STR_LIVES:      DB "LIVES:", 0
STR_GAMEOVER:   DB "GAME OVER!", 0
STR_RETRY:      DB "SPACE:RETRY", 0

FONT_5X7_TABLE:
    DB '0', 0x70, 0x88, 0x98, 0xA8, 0xC8, 0x88, 0x70
    DB '1', 0x20, 0x60, 0x20, 0x20, 0x20, 0x20, 0x70
    DB '2', 0x70, 0x88, 0x08, 0x10, 0x20, 0x40, 0xF8
    DB '3', 0x70, 0x88, 0x08, 0x30, 0x08, 0x88, 0x70
    DB '4', 0x10, 0x30, 0x50, 0x90, 0xF8, 0x10, 0x10
    DB '5', 0xF8, 0x80, 0xF0, 0x08, 0x08, 0x88, 0x70
    DB '6', 0x30, 0x40, 0x80, 0xF0, 0x88, 0x88, 0x70
    DB '7', 0xF8, 0x08, 0x10, 0x20, 0x40, 0x40, 0x40
    DB '8', 0x70, 0x88, 0x88, 0x70, 0x88, 0x88, 0x70
    DB '9', 0x70, 0x88, 0x88, 0x78, 0x08, 0x10, 0x60
    DB 'A', 0x70, 0x88, 0x88, 0xF8, 0x88, 0x88, 0x88
    DB 'C', 0x70, 0x88, 0x80, 0x80, 0x80, 0x88, 0x70
    DB 'E', 0xF8, 0x80, 0x80, 0xF0, 0x80, 0x80, 0xF8
    DB 'G', 0x70, 0x88, 0x80, 0xB8, 0x88, 0x88, 0x78
    DB 'I', 0x70, 0x20, 0x20, 0x20, 0x20, 0x20, 0x70
    DB 'L', 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0xF8
    DB 'M', 0x88, 0xD8, 0xA8, 0xA8, 0x88, 0x88, 0x88
    DB 'O', 0x70, 0x88, 0x88, 0x88, 0x88, 0x88, 0x70
    DB 'P', 0xF0, 0x88, 0x88, 0xF0, 0x80, 0x80, 0x80
    DB 'R', 0xF0, 0x88, 0x88, 0xF0, 0xA0, 0x90, 0x88
    DB 'S', 0x78, 0x80, 0x80, 0x70, 0x08, 0x08, 0xF0
    DB 'T', 0xF8, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20
    DB 'V', 0x88, 0x88, 0x88, 0x88, 0x50, 0x50, 0x20
    DB 'Y', 0x88, 0x88, 0x50, 0x20, 0x20, 0x20, 0x20
    DB ':', 0x00, 0x20, 0x20, 0x00, 0x20, 0x20, 0x00
    DB '!', 0x20, 0x20, 0x20, 0x20, 0x20, 0x00, 0x20
    DB 0

; ==============================================================================
; Variables
; ==============================================================================
SAVED_STDIO:        DB 0
TICK_DIV:           DB 0
STEP_TIMER:         DB 0
STEP_SPEED:         DB 6
SONG_STEP:          DB 0
BGM_MUTE:           DB 0
SFX_REQ:            DB 0
SFX_TIMER:          DB 0

SCORE:              DW 0
LEVEL:              DB 1
LIVES:              DB 3
GAME_OVER:          DB 0
BRICKS_LEFT:        DB 50

PADDLE_X:           DB 112
BALL_X:             DB 125
BALL_Y:             DB 188
BALL_VX:            DB 1
BALL_VY:            DB 0xFE
BALL_STUCK:         DB 1

CUR_BRK_CLR:        DB 0
TXT_COLOR:          DB 15
TXT_X:              DB 0
TXT_Y:              DB 0
CUR_ROW_Y:          DB 0
CUR_ROW_BITS:       DB 0
NUM_BUF:            DS 6

BRICK_GRID:         DS BRICK_COLS * BRICK_ROWS

; ==============================================================================
; 256-Byte Aligned Z80 IM 2 Vector Table
; ==============================================================================
    ALIGN   256
IM2_VEC_TABLE:
    DW      ISR_CTC_AUDIO           ; +0x00: CTC Ch 0 (200 Hz -> 50 Hz BGM+SFX!)
    DUP     127
    DW      ISR_DUMMY_RETI
    EDUP
