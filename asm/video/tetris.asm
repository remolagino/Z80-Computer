; ==============================================================================
; tetris.asm - Classic Russian TETRIS for Z80-Computer MainBoard v2!
; Target: Z80 @ 10 MHz, Yamaha V9938 (SCREEN 5), Yamaha YM3812 OPL2, Z80 CTC
;
; Features:
;   - BACKGROUND (Z80 CTC Ch 0 in IM 2 @ 200 Hz -> 50 Hz):
;       * YM3812 Ch 0..3: Full 128-step "Korobeiniki" (Tetris Theme A, Parts 1+2)
;         with Russian Balalaika/Accordion FM Lead, Harmony, Oom-Pah Bass & Drums
;       * YM3812 Ch 4   : Lock-free Arcade SFX (Rotate, Drop/Lock, Line Clear,
;         Tetris 4-Line Fanfare, Game Over)
;   - FOREGROUND (V9938 SCREEN 5, 256x212, 16 colors):
;       * Russian St. Basil's Cathedral (colorful onion domes + golden spires)
;         & Kremlin Spasskaya Clock Tower with glowing Ruby Star over a starry
;         Moscow twilight horizon!
;       * 10x20 Playfield Well with 7 classic 3D-beveled Tetrominoes, wall-kick
;         rotation, NEXT piece preview, live 5-digit SCORE, LINES & LEVEL HUD!
;
; Controls (Native AZERTY Keyboard or Serial):
;   LEFT / RIGHT  : Move piece (held-key DAS auto-repeat on Port 0x6D!)
;   UP            : Rotate piece clockwise (with wall-kick)
;   DOWN          : Soft drop (fast fall + bonus points)
;   SPACE / ENTER : Hard drop (instant slam! Or restart on Game Over)
;   P             : Pause / Resume
;   M             : Mute / Unmute Korobeiniki music (SFX stay ON!)
;   ^2 (0xB2) / ESC: Cleanly silence YM3812, disable CTC IRQ & return to Monitor v2
;
; Links against Monitor v2 ROM Jump Table (0x3E00) via jumpTable.inc
; Assembler: sjasmplus
; ==============================================================================

    ORG     0x4000
    JP      TETRIS_MAIN

    INCLUDE "../monitorv2/memoryMapv2.inc"
    INCLUDE "../jumpTable.inc"

; ------------------------------------------------------------------------------
; Hardware I/O Ports & Constants
; ------------------------------------------------------------------------------
PIO_CTRL_B_PORT     EQU 0x03        ; Z80 PIO Port B Control (for IRQ silence)
SIO_CTRL_A_PORT     EQU 0x12        ; Z80 SIO Ch A Control (for IRQ silence)
SIO_CTRL_B_PORT     EQU 0x13        ; Z80 SIO Ch B Control (for IRQ silence)
CTC_CH0_PORT        EQU 0x20        ; Z80 CTC Channel 0 (10 MHz CLK)
CTC_CH3_PORT        EQU 0x23        ; CTC Ch 3 counter (great RNG seed!)
VDP_DATA            EQU 0x40        ; V9938 VRAM Data
VDP_CTRL            EQU 0x41        ; V9938 Register/Address/Status
VDP_PAL             EQU 0x42        ; V9938 Palette Data
VDP_IREG            EQU 0x43        ; V9938 Indirect Register
YM_ADDR             EQU 0x50        ; Yamaha YM3812 OPL2 Address
YM_DATA             EQU 0x51        ; Yamaha YM3812 OPL2 Data
KBD_CTRL_PORT       EQU 0x6D        ; Native keyboard control col (bit4=U,5=L,6=D,7=R)
KBD_COL2_PORT       EQU 0x62        ; Native AZERTY col 2 (bit1='z' for instant rotate!)

MMU_ROM_SELECT      EQU 0x00
MMU_RAM_SELECT      EQU 0x80

STREAM_OUT_VDP      EQU 0x02
STREAM_IN_SERIAL    EQU 0x10
STREAM_IN_KEYBOARD  EQU 0x20

UP_KEY_CODE         EQU 0x11
LEFT_KEY_CODE       EQU 0x12
DOWN_KEY_CODE       EQU 0x13
RIGHT_KEY_CODE      EQU 0x14
ENTER_KEY_CODE      EQU 0x0D
ESC_KEY_CODE        EQU 0x1B
SUP2_KEY_CODE       EQU 0xB2        ; Native AZERTY '^2' key (Exit!)

; Playfield Geometry (10 cols x 20 rows, 6x9 px blocks -> square on 16:9 TV!)
WELL_X0             EQU 98          ; X = 98..157 (60 px)
WELL_Y0             EQU 8           ; Y = 8..187 (180 px)
BOARD_W             EQU 10
BOARD_H             EQU 20

; SFX Codes (YM3812 Ch 4)
SFX_NONE            EQU 0
SFX_ROT             EQU 1
SFX_LOCK            EQU 2
SFX_LINE            EQU 3
SFX_TETRIS          EQU 4
SFX_OVER            EQU 5

; Monitor v2 ROM Jump Table Calls
GetC                EQU JT_GetC
VDP_Clear_Screen    EQU JT_VDP_Clear_Screen
MMU_SetPage2        EQU JT_MMU_SetPage2

; ------------------------------------------------------------------------------
; Main Entry Point
; ------------------------------------------------------------------------------
TETRIS_MAIN:
    DI

    ; Defensively ensure Page 2 = RAM Bank 2 (for RLE artwork in 0x8000..0x9CFF)
    LD      A, 2
    LD      B, MMU_RAM_SELECT
    CALL    MMU_SetPage2

    ; Defensively silence all other peripheral IRQ sources before IM 2 + EI
    LD      A, 0x03                 ; Disable CTC Ch 0
    OUT     (CTC_CH0_PORT), A
    LD      A, 1                    ; SIO Ch A WR1 = 0 (no interrupts)
    OUT     (SIO_CTRL_A_PORT), A
    XOR     A
    OUT     (SIO_CTRL_A_PORT), A
    LD      A, 1                    ; SIO Ch B WR1 = 0 (no interrupts)
    OUT     (SIO_CTRL_B_PORT), A
    XOR     A
    OUT     (SIO_CTRL_B_PORT), A
    LD      A, 0x03                 ; Disable PIO Port B interrupts
    OUT     (PIO_CTRL_B_PORT), A

    ; Save STDIO and enable keyboard + serial
    LD      A, (STDIO_STREAM_SELECT)
    LD      (SAVED_STDIO), A
    LD      A, STREAM_OUT_VDP | STREAM_IN_KEYBOARD | STREAM_IN_SERIAL
    LD      (STDIO_STREAM_SELECT), A
    XOR     A
    LD      (STDIO_DEAD_KEY), A

    ; Seed LFSR RNG from CTC Ch 3 + R register
    IN      A, (CTC_CH3_PORT)
    LD      B, A
    LD      A, R
    XOR     B
    OR      0x01
    LD      (RNG_SEED), A
    LD      A, 0xA7
    LD      (RNG_SEED + 1), A

    ; Init Music & SFX state
    XOR     A
    LD      (TICK_DIV), A
    LD      (STEP_TIMER), A
    LD      (SONG_STEP), A
    LD      (BGM_MUTE), A
    LD      (SFX_REQ), A
    LD      (SFX_TIMER), A
    LD      A, 9
    LD      (STEP_SPEED), A         ; Crisp upbeat Korobeiniki tempo (~166 BPM 8ths!)

    ; 1. Init YM3812 OPL2 (Ch 0..3 BGM + Ch 4 SFX)
    CALL    YM_INIT_PATCHES

    ; 2. Init V9938 SCREEN 5 (256x212, 16 colors, sprites OFF)
    CALL    INIT_SCREEN5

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
; BPS MSX2 Intro / Title Screen (Calm Introspective Russian Nocturne!)
; ------------------------------------------------------------------------------
SHOW_INTRO_SCREEN:
    ; Start calm, introspective Intro Nocturne (MUSIC_MODE = 0)
    XOR     A
    CALL    SET_MUSIC_MODE

    ; Decode BPS MSX2 TETRIS Title Screen directly to VRAM!
    LD      HL, TETRIS_TITLE_RLE
    CALL    RLE_DECODE_TO_VRAM

    ; Draw prompt inside the bottom black banner box (Y = 172..198)
    LD      HL, STR_PRESS_KEY       ; "PRESS ANY KEY TO PLAY"
    LD      B, 44
    LD      C, 181
    LD      A, 15                   ; Pure White
    CALL    DRAW_TEXT_S5

    ; Flush any residual key press before waiting
    LD      B, 10
.fl_wait:
    CALL    VDP_WAIT_VBLANK
    CALL    GetC
    DJNZ    .fl_wait

    XOR     A
    LD      (BLINK_TMR), A

.intro_loop:
    CALL    VDP_WAIT_VBLANK
    CALL    NEXT_RAND               ; Stir RNG with user wait duration!

    ; Gently blink "PRESS ANY KEY TO PLAY" every ~0.6 s (32 frames)
    LD      A, (BLINK_TMR)
    INC     A
    LD      (BLINK_TMR), A
    AND     0x1F
    JR      NZ, .intro_keys
    LD      A, (BLINK_TMR)
    BIT     5, A
    LD      A, 15                   ; White
    JR      Z, .draw_pk
    LD      A, 5                    ; Warm Gold shimmer!
.draw_pk:
    LD      HL, STR_PRESS_KEY
    LD      B, 44
    LD      C, 181
    CALL    DRAW_TEXT_S5

.intro_keys:
    CALL    GetC
    OR      A
    JR      Z, .intro_loop

    CP      ESC_KEY_CODE
    JP      Z, EXIT_GAME
    CP      SUP2_KEY_CODE           ; '^2' exits cleanly to Monitor v2
    JP      Z, EXIT_GAME
    CP      'm'
    JR      Z, .intro_mute
    CP      'M'
    JR      Z, .intro_mute
    ; Any other key starts the party!
    JR      START_NEW_PARTY

.intro_mute:
    LD      A, (BGM_MUTE)
    XOR     1
    LD      (BGM_MUTE), A
    JR      .intro_loop

; ------------------------------------------------------------------------------
; Transition from Intro -> Gameplay Screen + Korobeiniki!
; ------------------------------------------------------------------------------
START_NEW_PARTY:
    CALL    DRAW_RUSSIA_BG

; ------------------------------------------------------------------------------
; Start / Restart New Game
; ------------------------------------------------------------------------------
NEW_GAME:
    ; Switch to upbeat Korobeiniki (MUSIC_MODE = 1)!
    LD      A, 1
    CALL    SET_MUSIC_MODE

    ; Clear 10x20 board RAM (200 bytes)
    LD      HL, BOARD_MEM
    LD      DE, BOARD_MEM + 1
    LD      BC, BOARD_W * BOARD_H - 1
    LD      (HL), 0
    LDIR

    ; Clear playfield well on screen (X=98..157, Y=8..187 -> 60x180)
    LD      HL, WELL_X0
    LD      DE, WELL_Y0
    LD      BC, 60
    LD      IX, 180
    XOR     A
    CALL    VDP_HMMV

    ; Reset stats
    LD      HL, 0
    LD      (SCORE), HL
    LD      (LINES), HL
    LD      A, 1
    LD      (LEVEL), A
    XOR     A
    LD      (GAME_OVER), A
    LD      (PAUSED_FLAG), A
    LD      (PREV_LR), A
    LD      (DAS_TIMER), A
    LD      (PREV_UP), A
    LD      (UP_LATCHED), A
    LD      (UP_REP_TMR), A
    LD      (BAG_IDX), A            ; Force fresh 7-bag shuffle!
    LD      (DROP_TIMER), A

    ; Pick first NEXT piece and spawn first active piece
    CALL    RAND_PIECE
    LD      (NEXT_TYPE), A
    CALL    DRAW_HUD_STATS
    CALL    SPAWN_PIECE

; ------------------------------------------------------------------------------
; 50 FPS Main Tetris Loop
; ------------------------------------------------------------------------------
GAME_LOOP:
    CALL    VDP_WAIT_VBLANK
    ; Stir RNG every frame
    CALL    NEXT_RAND

    ; 1. Poll discrete keys (^2/ESC exit, M mute, P pause, SPACE hard drop / retry)
    CALL    GetC
    OR      A
    JP      Z, .no_key

    CP      ESC_KEY_CODE
    JP      Z, EXIT_GAME
    CP      SUP2_KEY_CODE           ; '^2' key on native AZERTY keyboard!
    JP      Z, EXIT_GAME

    CP      'm'
    JR      Z, .tog_mute
    CP      'M'
    JR      Z, .tog_mute

    ; Game Over? Space/Enter starts a new party, I returns to Intro screen!
    LD      B, A
    LD      A, (GAME_OVER)
    OR      A
    JR      Z, .chk_pause_key
    LD      A, B
    CP      ' '
    JP      Z, START_NEW_PARTY
    CP      ENTER_KEY_CODE
    JP      Z, START_NEW_PARTY
    CP      'i'
    JP      Z, SHOW_INTRO_SCREEN
    CP      'I'
    JP      Z, SHOW_INTRO_SCREEN
    JP      .no_key

.chk_pause_key:
    LD      A, B
    CP      'p'
    JR      Z, .tog_pause
    CP      'P'
    JR      Z, .tog_pause

    ; Ignore gameplay keys while paused
    LD      A, (PAUSED_FLAG)
    OR      A
    JP      NZ, .no_key

    LD      A, B
    CP      ' '
    JP      Z, .do_hard_drop
    CP      ENTER_KEY_CODE
    JP      Z, .do_hard_drop
    ; Serial fallback WASD (native UP/Z/LEFT/RIGHT/DOWN handled via fast raw ports!)
    CP      'w'
    JR      Z, .do_rotate
    CP      'W'
    JR      Z, .do_rotate
    CP      'a'
    JR      Z, .ser_left
    CP      'A'
    JR      Z, .ser_left
    CP      'd'
    JR      Z, .ser_right
    CP      'D'
    JR      Z, .ser_right
    CP      's'
    JR      Z, .ser_down
    CP      'S'
    JR      Z, .ser_down
    JP      .no_key

.tog_mute:
    LD      A, (BGM_MUTE)
    XOR     1
    LD      (BGM_MUTE), A
    JP      .no_key

.tog_pause:
    LD      A, (PAUSED_FLAG)
    XOR     1
    LD      (PAUSED_FLAG), A
    OR      A
    JR      NZ, .show_pause
    CALL    REDRAW_BOARD
    CALL    DRAW_CUR_PIECE
    JP      .no_key
.show_pause:
    LD      HL, STR_PAUSED
    LD      B, 104
    LD      C, 92
    LD      A, 5
    CALL    DRAW_TEXT_S5
    JP      .no_key

.do_rotate:
    CALL    TRY_ROTATE
    JP      .no_key
.ser_left:
    LD      B, 0xFF                 ; -1
    CALL    TRY_MOVE_X
    JP      .no_key
.ser_right:
    LD      B, 1
    CALL    TRY_MOVE_X
    JP      .no_key
.ser_down:
    CALL    STEP_GRAVITY_DOWN
    JP      .no_key
.do_hard_drop:
    CALL    DO_HARD_DROP
    JP      GAME_LOOP

.no_key:
    ; Skip physics if Game Over or Paused
    LD      A, (GAME_OVER)
    OR      A
    JP      NZ, GAME_LOOP
    LD      A, (PAUSED_FLAG)
    OR      A
    JP      NZ, GAME_LOOP

    ; 2. Direct Held-Key Polling on Native Keyboard Port 0x6D!
    ;    Bit 4 = UP (latched during VBlank wait + smooth auto-repeat!),
    ;    Bit 5 = LEFT, Bit 6 = DOWN, Bit 7 = RIGHT
    IN      A, (KBD_CTRL_PORT)
    LD      (KBD_RAW), A

    ; --- UP arrow: check VBlank-latched tap OR held auto-repeat ---
    LD      A, (UP_LATCHED)
    OR      A
    JR      Z, .chk_up_hold
    XOR     A
    LD      (UP_LATCHED), A
    LD      A, 11                   ; Initial repeat delay if user keeps holding UP
    LD      (UP_REP_TMR), A
    CALL    TRY_ROTATE
    JR      .chk_lr

.chk_up_hold:
    CALL    READ_ROT_BTN            ; NZ if UP (0x6D b4) or Z (0x62 b1) held!
    JR      Z, .up_rel
    LD      A, (PREV_UP)
    OR      A
    JR      NZ, .up_held_rep
    ; Rising edge right now
    LD      A, 1
    LD      (PREV_UP), A
    LD      A, 11
    LD      (UP_REP_TMR), A
    CALL    TRY_ROTATE
    JR      .chk_lr
.up_held_rep:
    LD      A, (UP_REP_TMR)
    OR      A
    JR      Z, .chk_lr
    DEC     A
    LD      (UP_REP_TMR), A
    JR      NZ, .chk_lr
    LD      A, 7                    ; Smooth repeat every 7 frames while held!
    LD      (UP_REP_TMR), A
    CALL    TRY_ROTATE
    JR      .chk_lr
.up_rel:
    XOR     A
    LD      (PREV_UP), A
    LD      (UP_REP_TMR), A

    ; --- LEFT / RIGHT with smooth DAS (10-frame delay, 4-frame repeat) ---
.chk_lr:
    LD      A, (KBD_RAW)
    AND     0xA0                    ; Bit 5 (LEFT=0x20) | Bit 7 (RIGHT=0x80)
    LD      B, A
    LD      A, (PREV_LR)
    CP      B
    JR      Z, .lr_held
    ; State changed!
    LD      A, B
    LD      (PREV_LR), A
    LD      A, 10                   ; Initial DAS delay = 10 frames (0.2s)
    LD      (DAS_TIMER), A
    LD      A, B
    OR      A
    JR      Z, .chk_down
    BIT     5, A
    JR      NZ, .mv_l
    LD      B, 1
    CALL    TRY_MOVE_X
    JR      .chk_down
.mv_l:
    LD      B, 0xFF
    CALL    TRY_MOVE_X
    JR      .chk_down

.lr_held:
    LD      A, B
    OR      A
    JR      Z, .chk_down
    LD      A, (DAS_TIMER)
    DEC     A
    LD      (DAS_TIMER), A
    JR      NZ, .chk_down
    LD      A, 4                    ; Repeat every 4 frames!
    LD      (DAS_TIMER), A
    LD      A, B
    BIT     5, A
    JR      NZ, .mv_l2
    LD      B, 1
    CALL    TRY_MOVE_X
    JR      .chk_down
.mv_l2:
    LD      B, 0xFF
    CALL    TRY_MOVE_X

    ; --- DOWN arrow (soft drop: drops every 3 frames!) ---
.chk_down:
    LD      A, (KBD_RAW)
    BIT     6, A                    ; DOWN held?
    JR      Z, .normal_grav
    LD      A, (DROP_TIMER)
    INC     A
    LD      (DROP_TIMER), A
    CP      3
    JP      C, GAME_LOOP
    XOR     A
    LD      (DROP_TIMER), A
    ; +1 soft-drop point
    LD      HL, (SCORE)
    INC     HL
    LD      (SCORE), HL
    CALL    STEP_GRAVITY_DOWN
    JP      GAME_LOOP

    ; --- Normal Level Gravity ---
.normal_grav:
    LD      A, (LEVEL)
    DEC     A
    CP      9
    JR      C, .gl_ok
    LD      A, 8
.gl_ok:
    LD      E, A
    LD      D, 0
    LD      HL, GRAV_TABLE
    ADD     HL, DE
    LD      B, (HL)                 ; Gravity threshold in frames
    LD      A, (DROP_TIMER)
    INC     A
    LD      (DROP_TIMER), A
    CP      B
    JP      C, GAME_LOOP
    XOR     A
    LD      (DROP_TIMER), A
    CALL    STEP_GRAVITY_DOWN
    JP      GAME_LOOP

; ------------------------------------------------------------------------------
; Piece Spawning, Movement, Wall-Kick Rotation, Hard Drop & Line Clearing
; ------------------------------------------------------------------------------
SPAWN_PIECE:
    LD      A, (NEXT_TYPE)
    LD      (CUR_TYPE), A
    CALL    RAND_PIECE
    LD      (NEXT_TYPE), A
    XOR     A
    LD      (CUR_ROT), A
    LD      A, 3                    ; Spawn centered (X = 3)
    LD      (CUR_X), A
    XOR     A                       ; Top row (Y = 0)
    LD      (CUR_Y), A

    CALL    DRAW_NEXT_PREVIEW

    ; Check if spawn position is blocked -> GAME OVER!
    LD      A, (CUR_X)
    LD      B, A
    LD      A, (CUR_Y)
    LD      C, A
    LD      A, (CUR_ROT)
    CALL    CHECK_COLLISION
    JR      Z, .sp_ok
    ; Game Over! Switch to sad, calm Russian Elegy (MUSIC_MODE = 2)!
    LD      A, 1
    LD      (GAME_OVER), A
    LD      A, 2
    CALL    SET_MUSIC_MODE
    LD      A, SFX_OVER
    LD      (SFX_REQ), A
    CALL    DRAW_CUR_PIECE
    CALL    DRAW_GAME_OVER
    RET
.sp_ok:
    CALL    DRAW_CUR_PIECE
    RET

; Try moving piece horizontally by signed B (-1 or +1)
TRY_MOVE_X:
    LD      A, (CUR_X)
    ADD     A, B
    LD      B, A                    ; Candidate X
    LD      A, (CUR_Y)
    LD      C, A
    LD      A, (CUR_ROT)
    PUSH    BC
    CALL    CHECK_COLLISION
    POP     BC
    RET     NZ                      ; Blocked!
    PUSH    BC
    CALL    ERASE_CUR_PIECE
    POP     BC
    LD      A, B
    LD      (CUR_X), A
    CALL    DRAW_CUR_PIECE
    RET

; Try rotating clockwise with wall-kick offsets (0, -1, +1, -2, +2)
TRY_ROTATE:
    LD      A, (CUR_ROT)
    INC     A
    AND     0x03
    LD      (TRY_R), A

    LD      HL, KICK_OFFSETS
    LD      D, 5
.rk_lp:
    PUSH    DE
    PUSH    HL
    LD      A, (CUR_X)
    ADD     A, (HL)
    LD      B, A                    ; Candidate X
    LD      A, (CUR_Y)
    LD      C, A
    LD      A, (TRY_R)
    PUSH    BC
    CALL    CHECK_COLLISION
    POP     BC
    JR      Z, .rk_ok
    POP     HL
    INC     HL
    POP     DE
    DEC     D
    JR      NZ, .rk_lp
    RET                             ; All kicks blocked

.rk_ok:
    POP     HL
    POP     DE
    PUSH    BC
    CALL    ERASE_CUR_PIECE
    POP     BC
    LD      A, B
    LD      (CUR_X), A
    LD      A, (TRY_R)
    LD      (CUR_ROT), A
    CALL    DRAW_CUR_PIECE
    LD      A, SFX_ROT
    LD      (SFX_REQ), A
    RET

; Drop piece 1 row; if blocked, lock it into BOARD_MEM and clear full lines!
STEP_GRAVITY_DOWN:
    LD      A, (CUR_X)
    LD      B, A
    LD      A, (CUR_Y)
    INC     A
    LD      C, A
    LD      A, (CUR_ROT)
    PUSH    BC
    CALL    CHECK_COLLISION
    POP     BC
    JR      NZ, .lock_it
    PUSH    BC
    CALL    ERASE_CUR_PIECE
    POP     BC
    LD      A, C
    LD      (CUR_Y), A
    CALL    DRAW_CUR_PIECE
    RET

.lock_it:
    CALL    LOCK_CUR_PIECE
    CALL    CLEAR_FULL_LINES
    CALL    DRAW_HUD_STATS
    CALL    SPAWN_PIECE
    RET

; Hard Drop: slam piece down immediately (+2 pts per row dropped!)
DO_HARD_DROP:
    CALL    ERASE_CUR_PIECE
.hd_lp:
    LD      A, (CUR_X)
    LD      B, A
    LD      A, (CUR_Y)
    INC     A
    LD      C, A
    LD      A, (CUR_ROT)
    PUSH    BC
    CALL    CHECK_COLLISION
    POP     BC
    JR      NZ, .hd_land
    LD      A, C
    LD      (CUR_Y), A
    LD      HL, (SCORE)
    INC     HL
    INC     HL
    LD      (SCORE), HL
    JR      .hd_lp
.hd_land:
    CALL    DRAW_CUR_PIECE
    CALL    LOCK_CUR_PIECE
    CALL    CLEAR_FULL_LINES
    CALL    DRAW_HUD_STATS
    CALL    SPAWN_PIECE
    RET

; Check if piece (CUR_TYPE, rot A) at (B=X, C=Y) collides with walls or board
; Returns Z = clear, NZ = collision!
CHECK_COLLISION:
    ; Get pointer to 4 (dx, dy) nibbles: TETRO_SHAPES + (CUR_TYPE*16 + rot*4)
    PUSH    BC
    ADD     A, A
    ADD     A, A                    ; rot * 4
    LD      E, A
    LD      A, (CUR_TYPE)
    RLCA
    RLCA
    RLCA
    RLCA                            ; type * 16
    ADD     A, E
    LD      E, A
    LD      D, 0
    LD      HL, TETRO_SHAPES
    ADD     HL, DE
    POP     BC                      ; B = X, C = Y

    LD      D, 4                    ; 4 minos
.cc_lp:
    LD      A, (HL)                 ; High nibble = dx (0..3), Low nibble = dy (0..3)
    PUSH    AF
    RRCA
    RRCA
    RRCA
    RRCA
    AND     0x0F
    ADD     A, B                    ; cell_x = X + dx
    CP      BOARD_W                 ; Unsigned check: < 0 (0xFF) or >= 10 -> collision!
    JR      NC, .cc_hit_pop
    LD      E, A                    ; E = cell_x

    POP     AF
    AND     0x0F
    ADD     A, C                    ; cell_y = Y + dy
    CP      BOARD_H                 ; >= 20 or < 0 -> collision!
    JR      NC, .cc_hit

    ; Check BOARD_MEM[cell_y * 10 + cell_x]
    PUSH    HL
    PUSH    DE
    ADD     A, A                    ; *2
    LD      H, A
    ADD     A, A                    ; *4
    ADD     A, A                    ; *8
    ADD     A, H                    ; *10
    ADD     A, E
    LD      E, A
    LD      D, 0
    LD      HL, BOARD_MEM
    ADD     HL, DE
    LD      A, (HL)
    POP     DE
    POP     HL
    OR      A
    JR      NZ, .cc_hit

    INC     HL
    DEC     D
    JR      NZ, .cc_lp
    XOR     A                       ; Z = clear!
    RET

.cc_hit_pop:
    POP     AF
.cc_hit:
    LD      A, 1
    OR      A                       ; NZ = collision!
    RET

; Write current piece's color (CUR_TYPE + 1) into BOARD_MEM
LOCK_CUR_PIECE:
    CALL    GET_CUR_SHAPE_PTR       ; HL -> 4 (dx, dy) bytes
    LD      A, (CUR_X)
    LD      B, A
    LD      A, (CUR_Y)
    LD      C, A
    LD      D, 4
.lcp_lp:
    LD      A, (HL)
    PUSH    AF
    RRCA
    RRCA
    RRCA
    RRCA
    AND     0x0F
    ADD     A, B
    LD      E, A                    ; cell_x
    POP     AF
    AND     0x0F
    ADD     A, C                    ; cell_y
    PUSH    HL
    PUSH    DE                      ; Preserve D (4-mino loop counter!)
    ADD     A, A
    LD      H, A
    ADD     A, A
    ADD     A, A
    ADD     A, H
    ADD     A, E
    LD      E, A
    LD      D, 0
    LD      HL, BOARD_MEM
    ADD     HL, DE
    LD      A, (CUR_TYPE)
    INC     A                       ; 1..7
    LD      (HL), A
    POP     DE
    POP     HL
    INC     HL
    DEC     D
    JR      NZ, .lcp_lp
    RET

; 2-Pass Full-Line Clear: flashes ALL full rows simultaneously with joyful SFX!
CLEAR_FULL_LINES:
    ; --- Pass 1: Mark all full rows in FULL_ROW_FLAGS[0..19] ---
    XOR     A
    LD      (CLEARED_CNT), A
    LD      HL, BOARD_MEM
    LD      DE, FULL_ROW_FLAGS
    LD      B, BOARD_H              ; 20 rows (0..19)
.p1_row:
    PUSH    BC
    LD      C, BOARD_W
    LD      B, 1                    ; Assume full
.p1_col:
    LD      A, (HL)
    OR      A
    JR      NZ, .p1_nz
    LD      B, 0                    ; Found empty cell -> not full
.p1_nz:
    INC     HL
    DEC     C
    JR      NZ, .p1_col
    LD      A, B
    LD      (DE), A
    OR      A
    JR      Z, .p1_next
    LD      A, (CLEARED_CNT)
    INC     A
    LD      (CLEARED_CNT), A
.p1_next:
    INC     DE
    POP     BC
    DJNZ    .p1_row

    ; If 0 lines cleared -> play crisp lock thud and return!
    LD      A, (CLEARED_CNT)
    OR      A
    JR      NZ, .has_clears
    LD      A, SFX_LOCK
    LD      (SFX_REQ), A
    RET

.has_clears:
    ; Trigger joyful Line Clear (or soaring 4-line TETRIS!) fanfare IMMEDIATELY!
    CP      4
    JR      C, .trig_line_sfx
    LD      A, SFX_TETRIS
    LD      (SFX_REQ), A
    JR      .do_flash
.trig_line_sfx:
    LD      A, SFX_LINE
    LD      (SFX_REQ), A

    ; --- Flash ALL cleared rows simultaneously (White -> Gold -> White!) ---
.do_flash:
    LD      A, 0xFF                 ; Pure White flash
    CALL    FLASH_MARKED_ROWS
    LD      B, 3
.fl1:
    CALL    VDP_WAIT_VBLANK
    DJNZ    .fl1

    LD      A, 0x55                 ; Imperial Gold flash
    CALL    FLASH_MARKED_ROWS
    LD      B, 3
.fl2:
    CALL    VDP_WAIT_VBLANK
    DJNZ    .fl2

    LD      A, 0xFF                 ; Pure White flash
    CALL    FLASH_MARKED_ROWS
    LD      B, 3
.fl3:
    CALL    VDP_WAIT_VBLANK
    DJNZ    .fl3

    ; --- Pass 2: Collapse non-full rows bottom-up ---
    ; dst_row (C) = 19, src_row (B) = 19 down to 0
    LD      B, BOARD_H - 1          ; src = 19
    LD      C, BOARD_H - 1          ; dst = 19
.col_lp:
    LD      E, B
    LD      D, 0
    LD      HL, FULL_ROW_FLAGS
    ADD     HL, DE
    LD      A, (HL)
    OR      A
    JR      NZ, .col_skip           ; Skip full row!
    ; Copy row B -> row C (if B != C)
    LD      A, B
    CP      C
    JR      Z, .col_dec_dst
    PUSH    BC
    ; HL = BOARD_MEM + B*10
    LD      A, B
    CALL    MUL10_A
    LD      E, A
    LD      D, 0
    LD      HL, BOARD_MEM
    ADD     HL, DE
    ; DE = BOARD_MEM + C*10
    LD      A, C
    CALL    MUL10_A
    LD      E, A
    LD      D, 0
    PUSH    HL
    LD      HL, BOARD_MEM
    ADD     HL, DE
    EX      DE, HL
    POP     HL
    LD      BC, BOARD_W
    LDIR
    POP     BC
.col_dec_dst:
    DEC     C
.col_skip:
    LD      A, B
    OR      A
    JR      Z, .col_zero_top
    DEC     B
    JR      .col_lp

.col_zero_top:
    ; Zero remaining top rows (0 .. C, inclusive if C != 0xFF)
    LD      A, C
    CP      BOARD_H
    JR      NC, .add_pts            ; C wrapped to 0xFF -> nothing left to zero
    PUSH    BC
    CALL    MUL10_A
    LD      E, A
    LD      D, 0
    LD      HL, BOARD_MEM
    ADD     HL, DE
    LD      B, BOARD_W
.zt_lp:
    LD      (HL), 0
    INC     HL
    DJNZ    .zt_lp
    POP     BC
    DEC     C
    JR      .col_zero_top

.add_pts:
    ; Update LINES count
    LD      A, (CLEARED_CNT)
    LD      E, A
    LD      D, 0
    LD      HL, (LINES)
    ADD     HL, DE
    LD      (LINES), HL

    ; Level = 1 + (LINES / 10), capped at 9
    LD      A, L
    LD      B, 1
.lv_div:
    CP      10
    JR      C, .lv_st
    SUB     10
    INC     B
    JR      .lv_div
.lv_st:
    LD      A, B
    CP      10
    JR      C, .lv_cap
    LD      A, 9
.lv_cap:
    LD      (LEVEL), A

    ; Score: 100 / 300 / 500 / 800
    LD      A, (CLEARED_CNT)
    DEC     A
    ADD     A, A
    LD      E, A
    LD      D, 0
    LD      HL, LINE_SCORES
    ADD     HL, DE
    LD      E, (HL)
    INC     HL
    LD      D, (HL)
    LD      HL, (SCORE)
    ADD     HL, DE
    LD      (SCORE), HL

    ; Redraw collapsed board cleanly
    CALL    REDRAW_BOARD
    RET

; Helper: A = A * 10 (for row 0..19)
MUL10_A:
    PUSH    BC
    ADD     A, A
    LD      C, A
    ADD     A, A
    ADD     A, A
    ADD     A, C
    POP     BC
    RET

; Helper: Paint all rows marked in FULL_ROW_FLAGS with packed color A
FLASH_MARKED_ROWS:
    LD      (CUR_BLK_CLR), A
    LD      HL, FULL_ROW_FLAGS
    LD      B, 0                    ; row = 0..19
.fmr_lp:
    LD      A, (HL)
    OR      A
    JR      Z, .fmr_next
    PUSH    HL
    PUSH    BC
    ; DY = WELL_Y0 + B * 9
    LD      A, B
    ADD     A, A                    ; *2
    ADD     A, A                    ; *4
    ADD     A, A                    ; *8
    ADD     A, B                    ; *9
    ADD     A, WELL_Y0
    LD      E, A
    LD      D, 0
    LD      HL, WELL_X0
    LD      BC, 60                  ; 10 cols * 6 px
    LD      IX, 9                   ; 9 px tall row!
    LD      A, (CUR_BLK_CLR)
    CALL    VDP_HMMV
    POP     BC
    POP     HL
.fmr_next:
    INC     HL
    INC     B
    LD      A, B
    CP      BOARD_H
    JR      NZ, .fmr_lp
    RET

; ------------------------------------------------------------------------------
; Piece & Board Rendering (3D Beveled 8x8 Blocks via Hardware VDP_HMMV)
; ------------------------------------------------------------------------------
GET_CUR_SHAPE_PTR:
    LD      A, (CUR_ROT)
    ADD     A, A
    ADD     A, A
    LD      E, A
    LD      A, (CUR_TYPE)
    RLCA
    RLCA
    RLCA
    RLCA
    ADD     A, E
    LD      E, A
    LD      D, 0
    LD      HL, TETRO_SHAPES
    ADD     HL, DE
    RET

DRAW_CUR_PIECE:
    LD      A, (CUR_TYPE)
    INC     A                       ; Color ID 1..7
    JR      RENDER_CUR_PIECE

ERASE_CUR_PIECE:
    XOR     A                       ; Color ID 0 (Black)

RENDER_CUR_PIECE:
    LD      (BLK_ID), A
    CALL    GET_CUR_SHAPE_PTR
    LD      A, (CUR_X)
    LD      B, A
    LD      A, (CUR_Y)
    LD      C, A
    LD      D, 4
.rcp_lp:
    PUSH    DE
    PUSH    BC
    PUSH    HL
    LD      A, (HL)
    PUSH    AF
    RRCA
    RRCA
    RRCA
    RRCA
    AND     0x0F
    ADD     A, B                    ; cell_x
    LD      B, A
    POP     AF
    AND     0x0F
    ADD     A, C                    ; cell_y
    LD      C, A
    LD      A, (BLK_ID)
    CALL    DRAW_WELL_BLOCK
    POP     HL
    POP     BC
    POP     DE
    INC     HL
    DEC     D
    JR      NZ, .rcp_lp
    RET

REDRAW_BOARD:
    LD      HL, BOARD_MEM
    LD      C, 0                    ; row 0..19
.rb_r:
    LD      B, 0                    ; col 0..9
.rb_c:
    PUSH    HL
    PUSH    BC
    LD      A, (HL)
    CALL    DRAW_WELL_BLOCK
    POP     BC
    POP     HL
    INC     HL
    INC     B
    LD      A, B
    CP      BOARD_W
    JR      NZ, .rb_c
    INC     C
    LD      A, C
    CP      BOARD_H
    JR      NZ, .rb_r
    RET

; Draw 6x9 block at well cell (B=col 0..9, C=row 0..19), A = piece_id (0=black, 1..7=beveled!)
DRAW_WELL_BLOCK:
    PUSH    AF
    ; DX = WELL_X0 + B * 6
    LD      A, B
    ADD     A, A                    ; *2
    LD      L, A
    ADD     A, A                    ; *4
    ADD     A, L                    ; *6
    ADD     A, WELL_X0
    LD      L, A
    LD      H, 0
    ; DY = WELL_Y0 + C * 9
    LD      A, C
    ADD     A, A                    ; *2
    ADD     A, A                    ; *4
    ADD     A, A                    ; *8
    ADD     A, C                    ; *9
    ADD     A, WELL_Y0
    LD      E, A
    LD      D, 0
    POP     AF
    JP      DRAW_BEVEL_6X9

; Draw 6x9 16:9-compensated block at (HL=DX, DE=DY), A = piece_id (0=black, 1..7=beveled!)
DRAW_BEVEL_6X9:
    OR      A
    JR      NZ, .bevel_col
    ; Erase 6x9 to Black
    LD      BC, 6
    LD      IX, 9
    XOR     A
    JP      VDP_HMMV

.bevel_col:
    ; Look up packed color in PIECE_COLORS[A - 1]
    DEC     A
    PUSH    HL
    PUSH    DE
    LD      E, A
    LD      D, 0
    LD      HL, PIECE_COLORS
    ADD     HL, DE
    LD      A, (HL)
    LD      (CUR_BLK_CLR), A
    POP     DE
    POP     HL

    ; Outer 6x9 BPS blue bevel frame (Color 4 = Bright Blue)
    PUSH    HL
    PUSH    DE
    LD      BC, 6
    LD      IX, 9
    LD      A, 0x44
    CALL    VDP_HMMV
    POP     DE
    POP     HL

    ; Top 4x1 white highlight glint
    PUSH    HL
    PUSH    DE
    LD      BC, 4
    LD      IX, 1
    LD      A, 0xFF
    CALL    VDP_HMMV
    POP     DE
    POP     HL

    ; Inner 4x7 rich color core at (DX, DY+1) -> even X for crisp HMMV!
    INC     DE
    LD      BC, 4
    LD      IX, 7
    LD      A, (CUR_BLK_CLR)
    JP      VDP_HMMV

; Draw Upcoming Piece in Right-Side BPS NEXT Preview Box (X=178..237, Y=40..87)
DRAW_NEXT_PREVIEW:
    ; Clear inner preview area
    LD      HL, 180
    LD      DE, 42
    LD      BC, 56
    LD      IX, 44
    XOR     A
    CALL    VDP_HMMV

    LD      A, (NEXT_TYPE)
    RLCA
    RLCA
    RLCA
    RLCA
    LD      E, A
    LD      D, 0
    LD      HL, TETRO_SHAPES        ; Rotation 0
    ADD     HL, DE
    LD      D, 4
.dnp_lp:
    PUSH    DE
    PUSH    HL
    LD      A, (HL)
    PUSH    AF
    RRCA
    RRCA
    RRCA
    RRCA
    AND     0x0F
    LD      B, A
    ADD     A, A                    ; *2
    LD      C, A
    ADD     A, A                    ; *4
    ADD     A, C                    ; *6
    ADD     A, 196                  ; DX = 196 + dx*6
    LD      L, A
    LD      H, 0
    POP     AF
    AND     0x0F
    LD      B, A
    ADD     A, A                    ; *2
    ADD     A, A                    ; *4
    ADD     A, A                    ; *8
    ADD     A, B                    ; *9
    ADD     A, 48                   ; DY = 48 + dy*9
    LD      E, A
    LD      D, 0
    LD      A, (NEXT_TYPE)
    INC     A
    CALL    DRAW_BEVEL_6X9
    POP     HL
    POP     DE
    INC     HL
    DEC     D
    JR      NZ, .dnp_lp
    RET

; ==============================================================================
; BPS MSX2 Russian Kremlin Pixel-Art Background (RLE Decoded Direct to VRAM!)
; ==============================================================================
DRAW_RUSSIA_BG:
    LD      HL, TETRIS_BG_RLE
    CALL    RLE_DECODE_TO_VRAM

    ; Draw crisp BPS-style HUD labels inside the cyan-framed black boxes (X=12..84)
    LD      HL, STR_SCORE           ; "SCORE"
    LD      B, 28
    LD      C, 19
    LD      A, 11                   ; Vivid Red
    CALL    DRAW_TEXT_S5

    LD      HL, STR_LINES           ; "LINES"
    LD      B, 28
    LD      C, 53
    LD      A, 11                   ; Vivid Red
    CALL    DRAW_TEXT_S5

    LD      HL, STR_STAGE           ; "STAGE"
    LD      B, 18
    LD      C, 88
    LD      A, 11                   ; Vivid Red
    CALL    DRAW_TEXT_S5

    LD      HL, STR_MUTE            ; "M:BGM"
    LD      B, 20
    LD      C, 113
    LD      A, 5                    ; Gold
    CALL    DRAW_TEXT_S5

    LD      HL, STR_PAUSE           ; "P:PAU"
    LD      B, 20
    LD      C, 122
    LD      A, 3                    ; Cyan
    CALL    DRAW_TEXT_S5

    LD      HL, STR_NEXT            ; "NEXT"
    LD      B, 192
    LD      C, 19
    LD      A, 11                   ; Vivid Red
    CALL    DRAW_TEXT_S5
    RET

; Decode 256x212 4bpp RLE stream at HL directly to Page 0 VRAM (display blanked!)
RLE_DECODE_TO_VRAM:
    PUSH    HL
    LD      C, 1
    LD      A, 0x00                 ; Blank display during upload
    CALL    VDP_Write_Reg
    XOR     A
    LD      HL, 0x0000
    CALL    VDP_SET_VRAM_WR
    POP     HL

.rle_lp:
    LD      A, (HL)
    OR      A
    JR      Z, .rle_done
    INC     HL
    BIT     7, A
    JR      NZ, .rle_run
    LD      B, A
.rle_lit:
    LD      A, (HL)
    OUT     (VDP_DATA), A
    CALL    VDP_IO_DELAY
    INC     HL
    DJNZ    .rle_lit
    JR      .rle_lp
.rle_run:
    AND     0x7F
    ADD     A, 2
    LD      B, A
    LD      A, (HL)
    INC     HL
.rle_rep:
    OUT     (VDP_DATA), A
    CALL    VDP_IO_DELAY
    DJNZ    .rle_rep
    JR      .rle_lp
.rle_done:
    LD      C, 1
    LD      A, 0x40                 ; Display ON!
    CALL    VDP_Write_Reg
    RET

; Render Live 5-digit SCORE, 3-digit LINES, and 1-digit STAGE into BPS boxes
DRAW_HUD_STATS:
    ; 5-digit SCORE at (28, 31) in Electric Cyan (like BPS MSX2!)
    LD      HL, (SCORE)
    LD      DE, NUM_BUF
    LD      BC, 10000
    CALL    DIV_DIGIT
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
    LD      B, 28
    LD      C, 31
    LD      A, 3                    ; Electric Cyan!
    CALL    DRAW_TEXT_S5

    ; 3-digit LINES at (36, 62) in Pure White
    LD      HL, (LINES)
    LD      DE, NUM_BUF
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
    LD      B, 36
    LD      C, 62
    LD      A, 15
    CALL    DRAW_TEXT_S5

    ; 1-digit STAGE at (66, 88) in Pure White
    LD      A, (LEVEL)
    ADD     A, '0'
    LD      (NUM_BUF), A
    XOR     A
    LD      (NUM_BUF + 1), A
    LD      HL, NUM_BUF
    LD      B, 66
    LD      C, 88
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
    ; Clean BPS-framed Game Over menu centered over the well!
    LD      HL, 84
    LD      DE, 68
    LD      BC, 88
    LD      IX, 52
    LD      A, 0x33                 ; Cyan outer border
    CALL    VDP_HMMV
    LD      HL, 86
    LD      DE, 70
    LD      BC, 84
    LD      IX, 48
    LD      A, 0x00                 ; Black interior
    CALL    VDP_HMMV

    LD      HL, STR_OVER            ; "GAME OVER"
    LD      B, 92
    LD      C, 76
    LD      A, 11                   ; Vivid Red
    CALL    DRAW_TEXT_S5
    LD      HL, STR_RETRY           ; "SPACE:NEW"
    LD      B, 92
    LD      C, 91
    LD      A, 15                   ; Pure White
    CALL    DRAW_TEXT_S5
    LD      HL, STR_TO_INTRO        ; "I:INTRO"
    LD      B, 100
    LD      C, 104
    LD      A, 3                    ; Electric Cyan
    CALL    DRAW_TEXT_S5
    RET

; Safely switch active background music track (A = 0:Intro, 1:Korobeiniki, 2:Elegy)
SET_MUSIC_MODE:
    DI
    LD      (MUSIC_MODE), A
    LD      B, 15                   ; Mode 0: Calm Intro Nocturne (~100 BPM)
    OR      A
    JR      Z, .smm_sp
    LD      B, 9                    ; Mode 1: Upbeat Korobeiniki (~166 BPM)
    CP      1
    JR      Z, .smm_sp
    LD      B, 18                   ; Mode 2: Slow Sad Game-Over Elegy (~83 BPM)
.smm_sp:
    LD      A, B
    LD      (STEP_SPEED), A
    XOR     A
    LD      (SONG_STEP), A
    LD      (STEP_TIMER), A
    ; Silence Ch 0..3 cleanly so no notes bleed across track transitions!
    LD      D, 0xB0
    CALL    YM_WRITE_ISR
    LD      D, 0xB1
    CALL    YM_WRITE_ISR
    LD      D, 0xB2
    CALL    YM_WRITE_ISR
    LD      D, 0xB3
    CALL    YM_WRITE_ISR
    EI
    RET

; Maximal-length 16-bit Galois LFSR (poly 0xB400, period 65,535)
; Stirred with live CTC Ch 3 counter entropy on every bag shuffle!
NEXT_RAND:
    LD      HL, (RNG_SEED)
    LD      A, H
    OR      L
    JR      NZ, .nr_nz
    LD      HL, 0xACE1              ; Guard against all-zero lockup
.nr_nz:
    SRL     H
    RR      L                       ; Shift right; LSB -> Carry
    JR      NC, .nr_ok
    LD      A, H
    XOR     0xB4                    ; Feedback tap 0xB400
    LD      H, A
.nr_ok:
    LD      (RNG_SEED), HL
    LD      A, L
    RET

; Official Tetris 7-Bag Shuffle Randomizer!
; Deals all 7 pieces (0..6) in a fresh Fisher-Yates shuffled order per bag
; -> never suffers long I-bar droughts or 4 identical pieces in a row!
RAND_PIECE:
    LD      A, (BAG_IDX)
    OR      A
    JR      NZ, .deal_next

    ; Refill & Fisher-Yates shuffle the 7-piece bag with fresh CTC Ch 3 entropy!
    IN      A, (CTC_CH3_PORT)
    LD      HL, (RNG_SEED)
    XOR     L
    LD      L, A
    LD      A, R
    XOR     H
    LD      H, A
    LD      (RNG_SEED), HL

    ; Initialize bag = [0, 1, 2, 3, 4, 5, 6]
    LD      HL, PIECE_BAG
    XOR     A
.bag_init:
    LD      (HL), A
    INC     HL
    INC     A
    CP      7
    JR      NZ, .bag_init

    ; Shuffle: for i = 6 down to 1, swap bag[i] with bag[rand % (i+1)]
    LD      B, 6
.bag_shuf:
    PUSH    BC
    ; Pick j in 0..B via rejection sampling
.pick_j:
    CALL    NEXT_RAND
    AND     0x07
    CP      B
    JR      Z, .got_j
    JR      NC, .pick_j             ; Retry if A > B
.got_j:
    ; Swap PIECE_BAG[B] and PIECE_BAG[A]
    LD      E, A
    LD      D, 0
    LD      HL, PIECE_BAG
    ADD     HL, DE                  ; HL = &bag[j]
    LD      C, (HL)                 ; C = bag[j]
    LD      E, B
    LD      IY, PIECE_BAG
    ADD     IY, DE                  ; IY = &bag[i]
    LD      A, (IY + 0)             ; A = bag[i]
    LD      (HL), A                 ; bag[j] = bag[i]
    LD      (IY + 0), C             ; bag[i] = old bag[j]
    POP     BC
    DJNZ    .bag_shuf

    LD      A, 7
    LD      (BAG_IDX), A

.deal_next:
    DEC     A
    LD      (BAG_IDX), A
    LD      E, A
    LD      D, 0
    LD      HL, PIECE_BAG
    ADD     HL, DE
    LD      A, (HL)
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

    ; Flush any latched V9938 S#1 / S#0 IRQ flags and leave R#15 = 0
    LD      C, 15
    LD      A, 1
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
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
; IM 2 BACKGROUND ISR: Z80 CTC Ch 0 @ 200.32 Hz -> 50.08 Hz Korobeiniki + SFX!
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

    ; --- 1. Lock-Free Multi-Note Arpeggio SFX Engine (YM3812 Ch 4) ---
    LD      A, (SFX_REQ)
    OR      A
    JR      Z, .sfx_step
    LD      B, A
    XOR     A
    LD      (SFX_REQ), A
    CALL    ISR_START_SFX_SEQ
    JR      .do_bgm

.sfx_step:
    LD      A, (SFX_TIMER)
    OR      A
    JR      Z, .do_bgm
    DEC     A
    LD      (SFX_TIMER), A
    JR      NZ, .do_bgm
    ; Current note finished -> play next note in SFX_SEQ_PTR (or silence!)
    CALL    ISR_ADVANCE_SFX_SEQ

    ; --- 2. 128-Step "Korobeiniki" (Tetris Theme A) on YM3812 Ch 0..3 ---
.do_bgm:
    LD      A, (BGM_MUTE)
    OR      A
    JR      Z, .bgm_on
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
    JP      .isr_done

.bgm_on:
    LD      A, (STEP_TIMER)
    OR      A
    JR      Z, .bgm_step
    DEC     A
    LD      (STEP_TIMER), A
    JP      .isr_done

.bgm_step:
    LD      A, (STEP_SPEED)
    DEC     A
    LD      (STEP_TIMER), A

    LD      A, (MUSIC_MODE)
    CP      1
    JP      Z, .play_koro
    CP      2
    JR      Z, .play_over

    ; --- MUSIC_MODE 0: Calm, Introspective Russian Intro Nocturne (64 steps) ---
    LD      A, (SONG_STEP)
    AND     0x3F
    LD      E, A
    LD      D, 0
    LD      HL, INTRO_LEAD
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 0
    CALL    ISR_PLAY_MELODY_CH

    LD      A, (SONG_STEP)
    AND     0x3F
    LD      E, A
    LD      D, 0
    LD      HL, INTRO_HARM
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 1
    CALL    ISR_PLAY_MELODY_CH

    LD      A, (SONG_STEP)
    AND     0x3F
    LD      E, A
    LD      D, 0
    LD      HL, INTRO_BASS
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 2
    CALL    ISR_PLAY_MELODY_CH

    LD      A, (SONG_STEP)
    INC     A
    AND     0x3F
    LD      (SONG_STEP), A
    JP      .isr_done

    ; --- MUSIC_MODE 2: Sadder, Calmer Russian Game-Over Elegy (64 steps) ---
.play_over:
    LD      A, (SONG_STEP)
    AND     0x3F
    LD      E, A
    LD      D, 0
    LD      HL, OVER_LEAD
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 0
    CALL    ISR_PLAY_MELODY_CH

    LD      A, (SONG_STEP)
    AND     0x3F
    LD      E, A
    LD      D, 0
    LD      HL, OVER_HARM
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 1
    CALL    ISR_PLAY_MELODY_CH

    LD      A, (SONG_STEP)
    AND     0x3F
    LD      E, A
    LD      D, 0
    LD      HL, OVER_BASS
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 2
    CALL    ISR_PLAY_MELODY_CH

    LD      A, (SONG_STEP)
    INC     A
    AND     0x3F
    LD      (SONG_STEP), A
    JR      .isr_done

    ; --- MUSIC_MODE 1: Upbeat 128-Step Korobeiniki + Folk Percussion ---
.play_koro:
    LD      A, (SONG_STEP)
    LD      E, A
    LD      D, 0
    LD      HL, KORO_LEAD
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 0
    CALL    ISR_PLAY_MELODY_CH

    LD      A, (SONG_STEP)
    LD      E, A
    LD      D, 0
    LD      HL, KORO_HARM
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 1
    CALL    ISR_PLAY_MELODY_CH

    LD      A, (SONG_STEP)
    LD      E, A
    LD      D, 0
    LD      HL, KORO_BASS
    ADD     HL, DE
    LD      A, (HL)
    LD      C, 2
    CALL    ISR_PLAY_MELODY_CH

    ; Light Russian oom-pah percussion (Kick on even beats, Hat on odd)
    LD      A, (SONG_STEP)
    AND     0x03
    LD      E, A
    LD      D, 0
    LD      HL, KORO_DRUM
    ADD     HL, DE
    LD      A, (HL)
    CALL    ISR_PLAY_DRUM_CH

    ; Loop 128 steps (0..127)!
    LD      A, (SONG_STEP)
    INC     A
    AND     0x7F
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

; Start multi-note SFX sequence B (1=ROT, 2=LOCK, 3=LINE, 4=TETRIS, 5=OVER)
ISR_START_SFX_SEQ:
    LD      HL, SFX_SEQ_ROT
    LD      A, B
    CP      SFX_ROT
    JR      Z, .set_sq
    LD      HL, SFX_SEQ_LOCK
    CP      SFX_LOCK
    JR      Z, .set_sq
    LD      HL, SFX_SEQ_LINE
    CP      SFX_LINE
    JR      Z, .set_sq
    LD      HL, SFX_SEQ_TETRIS
    CP      SFX_TETRIS
    JR      Z, .set_sq
    LD      HL, SFX_SEQ_OVER
.set_sq:
    LD      (SFX_SEQ_PTR), HL
    ; Fall through immediately to play note #0!

ISR_ADVANCE_SFX_SEQ:
    LD      HL, (SFX_SEQ_PTR)
    LD      A, H
    OR      L
    JR      Z, .sfx_off
    LD      A, (HL)                 ; Note byte (0 = end of sequence)
    OR      A
    JR      Z, .sfx_off
    INC     HL
    LD      B, (HL)                 ; Duration in 50 Hz ticks
    INC     HL
    LD      (SFX_SEQ_PTR), HL
    LD      C, 4                    ; YM3812 Channel 4!
    PUSH    BC
    CALL    ISR_PLAY_MELODY_CH
    POP     BC
    LD      A, B
    LD      (SFX_TIMER), A
    RET
.sfx_off:
    LD      HL, 0
    LD      (SFX_SEQ_PTR), HL
    LD      D, 0xB4
    XOR     A
    CALL    YM_WRITE_ISR
    RET

ISR_PLAY_MELODY_CH:
    OR      A
    RET     Z
    CP      0xFF
    JR      NZ, .tr
    LD      A, 0xB0
    ADD     A, C
    LD      D, A
    XOR     A
    CALL    YM_WRITE_ISR
    RET
.tr:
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
    ; 2 = Light tambourine/hat
    LD      D, 0x48
    LD      A, 0x06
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
    LD      A, 0x16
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
; V9938 SCREEN 5 Setup, Compact 5x7 Font & 10 MHz-Safe Helpers
; ==============================================================================
INIT_SCREEN5:
    CALL    VDP_WAIT_CE
    LD      C, 0
    LD      A, 0x06
    CALL    VDP_Write_Reg
    LD      C, 1
    LD      A, 0x40                 ; Display ON, sprites OFF
    CALL    VDP_Write_Reg
    LD      C, 2
    LD      A, 0x1F                 ; Page 0
    CALL    VDP_Write_Reg
    LD      C, 7
    LD      A, 0x00                 ; Black outer border (authentic BPS MSX2!)
    CALL    VDP_Write_Reg
    LD      C, 8
    LD      A, 0x2A                 ; TP=1, Sprites OFF, 64Kx4
    CALL    VDP_Write_Reg
    LD      C, 9
    LD      A, 0x82                 ; 212 lines, PAL 50 Hz
    CALL    VDP_Write_Reg
    LD      C, 23
    XOR     A
    CALL    VDP_Write_Reg

    ; Flush any latched V9938 S#1 / S#0 IRQ flags and leave R#15 = 0
    LD      C, 15
    LD      A, 1
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
    LD      C, 15
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)

    LD      C, 16
    XOR     A
    CALL    VDP_Write_Reg
    CALL    VDP_IO_DELAY
    LD      HL, TETRIS_PAL16
    LD      B, 32
.tp_lp:
    LD      A, (HL)
    OUT     (VDP_PAL), A
    CALL    VDP_IO_DELAY
    INC     HL
    DJNZ    .tp_lp
    RET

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
    LD      D, 0                    ; Black HUD box interior (BPS MSX2 style!)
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
    LD      D, 0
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
    CALL    POLL_UP_LATCH           ; Catch fast UP taps even during VBlank wait!
    CALL    VDP_IO_DELAY
    IN      A, (VDP_CTRL)
    BIT     6, A
    JR      NZ, .wvb0
.wvb1:
    CALL    POLL_UP_LATCH           ; Catch fast UP taps continuously!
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

; Return NZ if either UP arrow (Port 0x6D bit 4) OR AZERTY 'Z' (Port 0x62 bit 1) is pressed!
READ_ROT_BTN:
    IN      A, (KBD_CTRL_PORT)
    AND     0x10
    RET     NZ
    IN      A, (KBD_COL2_PORT)
    AND     0x02
    RET

; Continuously sample UP & Z so fast rotate taps are NEVER missed (zero debounce lag!)
POLL_UP_LATCH:
    CALL    READ_ROT_BTN
    LD      B, A
    LD      A, (PREV_UP)
    OR      A
    JR      NZ, .pul_was_hi
    LD      A, B
    OR      A
    RET     Z                       ; Still released
    ; Rising edge 0 -> 1 detected! Latch rotate request immediately!
    LD      A, 1
    LD      (PREV_UP), A
    LD      (UP_LATCHED), A
    RET
.pul_was_hi:
    LD      A, B
    OR      A
    RET     NZ                      ; Still held
    XOR     A
    LD      (PREV_UP), A            ; Released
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
; Data Tables: Palette, Tetrominoes, Russian Sky, Korobeiniki Theme A!
; ==============================================================================
TETRIS_PAL16:
    DB 0x00, 0x00   ; 0:  Black (Well & HUD box interiors)
    DB 0x04, 0x00   ; 1:  Deep Royal Blue (BPS MSX2 night sky!)
    DB 0x10, 0x02   ; 2:  Dark Forest Green (Foliage shadow)
    DB 0x27, 0x06   ; 3:  Electric Cyan (BPS frames & I-piece)
    DB 0x17, 0x02   ; 4:  Bright Blue (Bevel shadow & J-piece)
    DB 0x71, 0x06   ; 5:  Bright Gold (Onion domes & O-piece)
    DB 0x76, 0x02   ; 6:  Neon Magenta (T-piece)
    DB 0x51, 0x04   ; 7:  Warm Ochre (Kremlin brick wall)
    DB 0x21, 0x04   ; 8:  Olive/Emerald Green (Foliage & tent roof)
    DB 0x22, 0x07   ; 9:  Bright Green (S-piece)
    DB 0x70, 0x04   ; 10: Warm Orange (L-piece)
    DB 0x71, 0x01   ; 11: Vivid Red (Z-piece & HUD red labels)
    DB 0x65, 0x06   ; 12: Light Stone Cream (Cathedral walls)
    DB 0x46, 0x05   ; 13: Cool Stone Shadow (Cathedral shade / dome mid)
    DB 0x73, 0x07   ; 14: Pale Yellow Highlight (Dome glint)
    DB 0x77, 0x07   ; 15: Pure White (Block bevel / text / highlights)

; Packed 4bpp colors for the 7 Tetrominoes (I, O, T, S, Z, J, L)
PIECE_COLORS:
    DB 0x33, 0x55, 0x66, 0x99, 0xBB, 0x44, 0xAA

; Gravity frames-per-row for Levels 1..9 (50 Hz)
GRAV_TABLE:
    DB 34, 28, 23, 18, 14, 11, 8, 6, 4

LINE_SCORES:
    DW 100, 300, 500, 800

KICK_OFFSETS:
    DB 0, 0xFF, 1, 0xFE, 2

; Twinkling stars in left & right Russian twilight sky (X, Y; 0 = end)
SKY_STARS:
    DB  10, 42,  24, 52,  52, 38,  46, 62,  14, 78,  58, 86
    DB 174, 40, 246, 30, 160, 74, 250, 80, 178,132, 200,140
    DB 0

; 7 Tetrominoes x 4 Rotations x 4 Minos (High nibble = dx 0..3, Low nibble = dy 0..3)
TETRO_SHAPES:
    ; 0: I-Piece
    DB 0x01, 0x11, 0x21, 0x31
    DB 0x20, 0x21, 0x22, 0x23
    DB 0x02, 0x12, 0x22, 0x32
    DB 0x10, 0x11, 0x12, 0x13
    ; 1: O-Piece
    DB 0x10, 0x20, 0x11, 0x21
    DB 0x10, 0x20, 0x11, 0x21
    DB 0x10, 0x20, 0x11, 0x21
    DB 0x10, 0x20, 0x11, 0x21
    ; 2: T-Piece
    DB 0x10, 0x01, 0x11, 0x21
    DB 0x10, 0x11, 0x21, 0x12
    DB 0x01, 0x11, 0x21, 0x12
    DB 0x10, 0x01, 0x11, 0x12
    ; 3: S-Piece
    DB 0x10, 0x20, 0x01, 0x11
    DB 0x10, 0x11, 0x21, 0x22
    DB 0x11, 0x21, 0x02, 0x12
    DB 0x00, 0x01, 0x11, 0x12
    ; 4: Z-Piece
    DB 0x00, 0x10, 0x11, 0x21
    DB 0x20, 0x11, 0x21, 0x12
    DB 0x01, 0x11, 0x12, 0x22
    DB 0x10, 0x01, 0x11, 0x02
    ; 5: J-Piece
    DB 0x00, 0x01, 0x11, 0x21
    DB 0x10, 0x20, 0x11, 0x12
    DB 0x01, 0x11, 0x21, 0x22
    DB 0x10, 0x11, 0x02, 0x12
    ; 6: L-Piece
    DB 0x20, 0x01, 0x11, 0x21
    DB 0x10, 0x11, 0x12, 0x22
    DB 0x01, 0x11, 0x21, 0x02
    DB 0x00, 0x10, 0x11, 0x12

; OPL2 F-Numbers @ 3.579545 MHz
OPL2_FNUMS:
    DW 343, 363, 385, 408, 432, 458, 485, 514, 544, 577, 611, 647

N_E2  EQU 0x24
N_G2  EQU 0x27
N_Gs2 EQU 0x28
N_A2  EQU 0x29
N_B2  EQU 0x2B
N_C3  EQU 0x30
N_D3  EQU 0x32
N_E3  EQU 0x34
N_F3  EQU 0x35
N_G3  EQU 0x37
N_Gs3 EQU 0x38
N_A3  EQU 0x39
N_B3  EQU 0x3B
N_C4  EQU 0x40
N_D4  EQU 0x42
N_E4  EQU 0x44
N_F4  EQU 0x45
N_G4  EQU 0x47
N_Gs4 EQU 0x48
N_A4  EQU 0x49
N_B4  EQU 0x4B
N_C5  EQU 0x50
N_D5  EQU 0x52
N_E5  EQU 0x54
N_F5  EQU 0x55
N_G5  EQU 0x57
N_Gs5 EQU 0x58
N_A5  EQU 0x59
N_C6  EQU 0x60
N_E6  EQU 0x64
N_G6  EQU 0x67

; Multi-note Melodic SFX Sequences (note, duration_ticks_at_50Hz; 0 = end)
SFX_SEQ_ROT:
    DB N_G5, 2,  0
SFX_SEQ_LOCK:
    DB N_C3, 3,  0
SFX_SEQ_LINE:
    ; Joyful bright rising major triad chime!
    DB N_C5, 3,  N_E5, 3,  N_G5, 3,  N_C6, 8,  0
SFX_SEQ_TETRIS:
    ; Extra-joyful soaring 8-note TETRIS 4-Line Victory Fanfare!
    DB N_C5, 3,  N_E5, 3,  N_G5, 3,  N_C6, 4
    DB N_G5, 2,  N_C6, 3,  N_E6, 3,  N_G6, 12,  0
SFX_SEQ_OVER:
    DB N_E4, 6,  N_D4, 6,  N_C4, 6,  N_B3, 14,  0

; YM3812 FM Patches: Russian Balalaika/Accordion Lead, Harmony, Oom-Pah Bass, Drums & SFX
YM_PATCH_DATA:
    ; Ch 0: Bright Russian Accordion / Balalaika Lead (Mod=0x00, Car=0x03)
    DB 0x20, 0x21,  0x40, 0x14,  0x60, 0xF3,  0x80, 0x26,  0xE0, 0x01
    DB 0x23, 0x21,  0x43, 0x06,  0x63, 0xF2,  0x83, 0x27,  0xE3, 0x01
    DB 0xC0, 0x0A
    ; Ch 1: Warm Accordion Harmony (Mod=0x01, Car=0x04)
    DB 0x21, 0x21,  0x41, 0x1C,  0x61, 0xF4,  0x81, 0x56,  0xE1, 0x00
    DB 0x24, 0x21,  0x44, 0x0E,  0x64, 0xF3,  0x84, 0x46,  0xE4, 0x00
    DB 0xC1, 0x06
    ; Ch 2: Oom-Pah Russian Bass (Mod=0x02, Car=0x05)
    DB 0x22, 0x01,  0x42, 0x14,  0x62, 0xF4,  0x82, 0x67,  0xE2, 0x01
    DB 0x25, 0x01,  0x45, 0x08,  0x65, 0xF3,  0x85, 0x57,  0xE5, 0x00
    DB 0xC2, 0x0A
    ; Ch 3: Light Folk Percussion (Mod=0x08, Car=0x0B)
    DB 0x28, 0x0F,  0x48, 0x06,  0x68, 0xF8,  0x88, 0xFA,  0xE8, 0x02
    DB 0x2B, 0x01,  0x4B, 0x0C,  0x6B, 0xF7,  0x8B, 0xF8,  0xEB, 0x00
    DB 0xC3, 0x0E
    ; Ch 4: Dedicated Arcade SFX (Mod=0x09, Car=0x0C)
    DB 0x29, 0x03,  0x49, 0x0A,  0x69, 0xF6,  0x89, 0x58,  0xE9, 0x02
    DB 0x2C, 0x01,  0x4C, 0x00,  0x6C, 0xF5,  0x8C, 0x38,  0xEC, 0x01
    DB 0xC4, 0x0C
    DB 0x00

; ==============================================================================
; 128-Step Authentic "KOROBEINIKI" (Tetris Theme A ? Parts 1 & 2 in E Minor!)
; ==============================================================================
KORO_LEAD:
    ; Part 1 (Bars 1..8)
    DB N_E5, 0, N_B4, N_C5,  N_D5, 0, N_C5, N_B4
    DB N_A4, 0, N_A4, N_C5,  N_E5, 0, N_D5, N_C5
    DB N_B4, 0, 0,    N_C5,  N_D5, 0, N_E5, 0
    DB N_C5, 0, N_A4, 0,     N_A4, 0, 0xFF, 0
    DB 0,    N_D5, 0, N_F5,  N_A5, 0, N_G5, N_F5
    DB N_E5, 0, 0,    N_C5,  N_E5, 0, N_D5, N_C5
    DB N_B4, 0, N_B4, N_C5,  N_D5, 0, N_E5, 0
    DB N_C5, 0, N_A4, 0,     N_A4, 0, 0xFF, 0
    ; Part 2 (Bars 9..16)
    DB N_E5, 0, 0, 0,        N_C5, 0, 0, 0
    DB N_D5, 0, 0, 0,        N_B4, 0, 0, 0
    DB N_C5, 0, 0, 0,        N_A4, 0, 0, 0
    DB N_Gs4,0, 0, 0,        N_B4, 0, 0xFF, 0
    DB N_E5, 0, 0, 0,        N_C5, 0, 0, 0
    DB N_D5, 0, 0, 0,        N_B4, 0, 0, 0
    DB N_C5, 0, N_E5, 0,     N_A5, 0, 0, 0
    DB N_Gs5,0, 0, 0,        0,    0, 0xFF, 0

KORO_HARM:
    ; Part 1 Counter-Harmony
    DB N_B4, 0, N_Gs4,N_A4,  N_B4, 0, N_A4, N_Gs4
    DB N_E4, 0, N_E4, N_A4,  N_C5, 0, N_B4, N_A4
    DB N_Gs4,0, 0,    N_A4,  N_B4, 0, N_C5, 0
    DB N_A4, 0, N_E4, 0,     N_E4, 0, 0xFF, 0
    DB 0,    N_A4, 0, N_D5,  N_F5, 0, N_E5, N_D5
    DB N_C5, 0, 0,    N_G4,  N_C5, 0, N_B4, N_A4
    DB N_Gs4,0, N_Gs4,N_A4,  N_B4, 0, N_C5, 0
    DB N_A4, 0, N_E4, 0,     N_E4, 0, 0xFF, 0
    ; Part 2 Warm Sustained Harmony
    DB N_C5, 0, 0, 0,        N_A4, 0, 0, 0
    DB N_B4, 0, 0, 0,        N_Gs4,0, 0, 0
    DB N_A4, 0, 0, 0,        N_E4, 0, 0, 0
    DB N_E4, 0, 0, 0,        N_Gs4,0, 0xFF, 0
    DB N_C5, 0, 0, 0,        N_A4, 0, 0, 0
    DB N_B4, 0, 0, 0,        N_Gs4,0, 0, 0
    DB N_A4, 0, N_C5, 0,     N_E5, 0, 0, 0
    DB N_E5, 0, 0, 0,        0,    0, 0xFF, 0

KORO_BASS:
    ; Part 1 Classic Oom-Pah Bass
    DB N_E2, N_E3, N_E2, N_E3,  N_E2, N_E3, N_E2, N_E3
    DB N_A2, N_A3, N_A2, N_A3,  N_A2, N_A3, N_A2, N_A3
    DB N_Gs2,N_E3, N_Gs2,N_E3,  N_E2, N_E3, N_Gs2,N_B2
    DB N_A2, N_A3, N_A2, N_A3,  N_A2, N_B2, N_C3, N_D3
    DB N_D3, N_A3, N_D3, N_A3,  N_D3, N_A3, N_F3, N_D3
    DB N_C3, N_G3, N_C3, N_G3,  N_C3, N_G3, N_E3, N_C3
    DB N_B2, N_E3, N_B2, N_E3,  N_E2, N_E3, N_Gs2,N_B2
    DB N_A2, N_A3, N_A2, N_A3,  N_A2, 0,    N_E2, 0
    ; Part 2 Oom-Pah Bass
    DB N_A2, N_E3, N_A2, N_E3,  N_A2, N_E3, N_A2, N_E3
    DB N_Gs2,N_E3, N_Gs2,N_E3,  N_Gs2,N_E3, N_Gs2,N_E3
    DB N_A2, N_E3, N_A2, N_E3,  N_A2, N_E3, N_A2, N_E3
    DB N_E2, N_B2, N_E3, N_B2,  N_E2, N_B2, N_Gs2,N_E2
    DB N_A2, N_E3, N_A2, N_E3,  N_A2, N_E3, N_A2, N_E3
    DB N_Gs2,N_E3, N_Gs2,N_E3,  N_Gs2,N_E3, N_Gs2,N_E3
    DB N_A2, N_E3, N_C3, N_E3,  N_A2, N_E3, N_A2, N_E3
    DB N_E2, N_B2, N_E3, N_B2,  N_E2, 0,    0xFF, 0

KORO_DRUM:
    DB 1, 2, 1, 2

; ==============================================================================
; 64-Step Calm, Introspective Russian Intro Nocturne ("Moscow Twilight" in Am)
; Gentle lyrical melody + warm sustained chords + slow deep bass (no drums)
; ==============================================================================
INTRO_LEAD:
    ; Bars 1..4 (Am -> Dm -> E7 -> Am)
    DB N_E4, 0, N_A4, 0, N_C5, 0, N_B4, N_A4
    DB N_D5, 0, 0,    0, N_F5, 0, N_E5, N_D5
    DB N_E5, 0, N_B4, 0, N_Gs4,0, N_B4, 0
    DB N_A4, 0, 0,    0, 0,    0, 0xFF, 0
    ; Bars 5..8 (F -> Dm -> E7 -> Am)
    DB N_C5, 0, N_A4, 0, N_F4, 0, N_A4, N_C5
    DB N_D5, 0, N_A4, 0, N_F4, 0, N_D4, 0
    DB N_E4, 0, N_Gs4,0, N_B4, 0, N_D5, N_C5
    DB N_A4, 0, 0,    0, 0,    0, 0xFF, 0

INTRO_HARM:
    DB N_C4, 0, 0, 0, N_E4, 0, 0, 0
    DB N_F4, 0, 0, 0, N_A4, 0, 0, 0
    DB N_Gs4,0, 0, 0, N_E4, 0, 0, 0
    DB N_E4, 0, 0, 0, N_C4, 0, 0xFF, 0
    DB N_A4, 0, 0, 0, N_F4, 0, 0, 0
    DB N_A4, 0, 0, 0, N_F4, 0, 0, 0
    DB N_Gs4,0, 0, 0, N_E4, 0, 0, 0
    DB N_E4, 0, 0, 0, N_C4, 0, 0xFF, 0

INTRO_BASS:
    DB N_A2, 0, 0, 0, N_E3, 0, 0, 0
    DB N_D3, 0, 0, 0, N_A2, 0, 0, 0
    DB N_E2, 0, 0, 0, N_B2, 0, 0, 0
    DB N_A2, 0, 0, 0, N_E2, 0, 0, 0
    DB N_F3, 0, 0, 0, N_C3, 0, 0, 0
    DB N_D3, 0, 0, 0, N_A2, 0, 0, 0
    DB N_E2, 0, 0, 0, N_Gs2,0, 0, 0
    DB N_A2, 0, 0, 0, N_E2, 0, 0xFF, 0

; ==============================================================================
; 64-Step Sadder, Calmer Russian Game-Over Elegy ("Farewell" in E Minor)
; Slow, poignant descending minor lament with tender sustained harmonies
; ==============================================================================
OVER_LEAD:
    ; Bars 1..4 (Em -> C -> Am -> B7)
    DB N_B4, 0, 0, 0, N_A4, 0, N_G4, 0
    DB N_E4, 0, 0, 0, N_G4, 0, 0,    0
    DB N_A4, 0, 0, 0, N_G4, 0, N_E4, 0
    DB N_D4, 0, 0, 0, 0xFF, 0, 0,    0
    ; Bars 5..8 (Em -> Am -> B7 -> Em)
    DB N_G4, 0, 0, 0, N_E4, 0, N_D4, 0
    DB N_C4, 0, 0, 0, N_E4, 0, 0,    0
    DB N_D4, 0, N_E4,0, N_D4, 0, N_B3, 0
    DB N_E4, 0, 0, 0, 0,    0, 0xFF, 0

OVER_HARM:
    DB N_G4, 0, 0, 0, N_E4, 0, 0, 0
    DB N_C4, 0, 0, 0, N_E4, 0, 0, 0
    DB N_E4, 0, 0, 0, N_C4, 0, 0, 0
    DB N_B3, 0, 0, 0, 0xFF, 0, 0, 0
    DB N_E4, 0, 0, 0, N_B3, 0, 0, 0
    DB N_A3, 0, 0, 0, N_C4, 0, 0, 0
    DB N_B3, 0, 0, 0, N_Gs3,0, 0, 0
    DB N_B3, 0, 0, 0, 0,    0, 0xFF, 0

OVER_BASS:
    DB N_E2, 0, 0, 0, N_B2, 0, 0, 0
    DB N_C3, 0, 0, 0, N_G2, 0, 0, 0
    DB N_A2, 0, 0, 0, N_E2, 0, 0, 0
    DB N_B2, 0, 0, 0, N_E2, 0, 0, 0
    DB N_E2, 0, 0, 0, N_G2, 0, 0, 0
    DB N_A2, 0, 0, 0, N_E2, 0, 0, 0
    DB N_B2, 0, 0, 0, N_Gs2,0, 0, 0
    DB N_E2, 0, 0, 0, 0,    0, 0xFF, 0

STR_PRESS_KEY:  DB "PRESS ANY KEY TO PLAY", 0
STR_TO_INTRO:   DB "I:INTRO", 0
STR_NEXT:       DB "NEXT", 0
STR_SCORE:      DB "SCORE", 0
STR_LINES:      DB "LINES", 0
STR_STAGE:      DB "STAGE", 0
STR_MUTE:       DB "M:BGM", 0
STR_PAUSE:      DB "P:PAU", 0
STR_PAUSED:     DB "PAUSED", 0
STR_OVER:       DB "GAME OVER", 0
STR_RETRY:      DB "SPACE:NEW", 0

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
    DB 'B', 0xF0, 0x88, 0x88, 0xF0, 0x88, 0x88, 0xF0
    DB 'C', 0x70, 0x88, 0x80, 0x80, 0x80, 0x88, 0x70
    DB 'D', 0xF0, 0x88, 0x88, 0x88, 0x88, 0x88, 0xF0
    DB 'E', 0xF8, 0x80, 0x80, 0xF0, 0x80, 0x80, 0xF8
    DB 'G', 0x70, 0x88, 0x80, 0xB8, 0x88, 0x88, 0x78
    DB 'I', 0x70, 0x20, 0x20, 0x20, 0x20, 0x20, 0x70
    DB 'K', 0x88, 0x90, 0xA0, 0xC0, 0xA0, 0x90, 0x88
    DB 'L', 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0xF8
    DB 'M', 0x88, 0xD8, 0xA8, 0xA8, 0x88, 0x88, 0x88
    DB 'N', 0x88, 0xC8, 0xA8, 0x98, 0x88, 0x88, 0x88
    DB 'O', 0x70, 0x88, 0x88, 0x88, 0x88, 0x88, 0x70
    DB 'P', 0xF0, 0x88, 0x88, 0xF0, 0x80, 0x80, 0x80
    DB 'R', 0xF0, 0x88, 0x88, 0xF0, 0xA0, 0x90, 0x88
    DB 'S', 0x78, 0x80, 0x80, 0x70, 0x08, 0x08, 0xF0
    DB 'T', 0xF8, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20
    DB 'U', 0x88, 0x88, 0x88, 0x88, 0x88, 0x88, 0x70
    DB 'V', 0x88, 0x88, 0x88, 0x88, 0x50, 0x50, 0x20
    DB 'W', 0x88, 0x88, 0x88, 0xA8, 0xA8, 0xD8, 0x88
    DB 'X', 0x88, 0x88, 0x50, 0x20, 0x50, 0x88, 0x88
    DB 'Y', 0x88, 0x88, 0x50, 0x20, 0x20, 0x20, 0x20
    DB ':', 0x00, 0x20, 0x20, 0x00, 0x20, 0x20, 0x00
    DB 0

; ==============================================================================
; Variables
; ==============================================================================
SAVED_STDIO:        DB 0
RNG_SEED:           DW 0x5A3D

TICK_DIV:           DB 0
STEP_TIMER:         DB 0
STEP_SPEED:         DB 9
SONG_STEP:          DB 0
MUSIC_MODE:         DB 0            ; 0=Intro Nocturne, 1=Korobeiniki, 2=Elegy
BLINK_TMR:          DB 0
BGM_MUTE:           DB 0
SFX_REQ:            DB 0
SFX_TIMER:          DB 0
SFX_SEQ_PTR:        DW 0

SCORE:              DW 0
LINES:              DW 0
LEVEL:              DB 1
GAME_OVER:          DB 0
PAUSED_FLAG:        DB 0

CUR_TYPE:           DB 0
NEXT_TYPE:          DB 0
CUR_ROT:            DB 0
TRY_R:              DB 0
CUR_X:              DB 3
CUR_Y:              DB 0

KBD_RAW:            DB 0
PREV_LR:            DB 0
DAS_TIMER:          DB 0
PREV_UP:            DB 0
UP_LATCHED:         DB 0
UP_REP_TMR:         DB 0
DROP_TIMER:         DB 0
CLEARED_CNT:        DB 0
BAG_IDX:            DB 0
PIECE_BAG:          DS 7
FULL_ROW_FLAGS:     DS BOARD_H

BLK_ID:             DB 0
CUR_BLK_CLR:        DB 0
TXT_COLOR:          DB 15
TXT_X:              DB 0
TXT_Y:              DB 0
CUR_ROW_Y:          DB 0
CUR_ROW_BITS:       DB 0
NUM_BUF:            DS 8

BOARD_MEM:          DS BOARD_W * BOARD_H

; ==============================================================================
; 256-Byte Aligned Z80 IM 2 Vector Table (kept inside Page 1 before RLE blobs!)
; ==============================================================================
    ALIGN   256
IM2_VEC_TABLE:
    DW      ISR_CTC_AUDIO           ; +0x00: CTC Ch 0 (200 Hz -> 50 Hz Korobeiniki!)
    DUP     127
    DW      ISR_DUMMY_RETI
    EDUP

; ==============================================================================
; RLE-Compressed BPS MSX2 Title Screen & Gameplay Kremlin Background
; ==============================================================================
    INCLUDE "tetris_title_rle.inc"
    INCLUDE "tetris_bg_rle.inc"
