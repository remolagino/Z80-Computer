; ==============================================================================
; smb2_mario.asm - 50 FPS Mario Physics (8.8 Fixed-Point) & V9938 Mode 2 Sprites
;
; Controls & Physics:
;   - Manual mode (default): Press SPACE to jump!
;       * 6-frame Jump Buffer (120 ms) so early presses trigger right on landing
;       * 5-frame Coyote Time (100 ms) when running off ledges/pits
;       * Horizontal wall collision against taller platforms (Mario stops & waits
;         until you jump over, then smoothly re-accelerates!)
;       * Clean pit respawn onto next solid ground if you fall into a pit
;   - Auto-demo mode (toggle with 'A'): Automatic lookahead obstacle jumping
;   - 8 hardware Mode 2 16x16 sprites (4 color layers top + 4 layers bottom)
; ==============================================================================

MARIO_SCREEN_X      EQU 64

; Mario sprite animation frame indices
FRAME_STAND         EQU 0
FRAME_RUN1          EQU 1
FRAME_RUN2          EQU 2
FRAME_CROUCH        EQU 3
FRAME_JUMP          EQU 4

; 50 Hz Fixed-Point 8.8 Physics Constants
ACCEL_RUN           EQU 0x0014      ; Responsive horizontal acceleration (clears tall walls easily)
VX_CRUISE           EQU 0x0200      ; 2.00 px/frame exact cruise speed (100 px/s @ 50 Hz)

GRAV_RISE           EQU 0x0046      ; Crisp SMB2 upward gravity
GRAV_FALL           EQU 0x0062      ; Snappy downward gravity
MAX_FALL_VY         EQU 0x0580      ; Terminal fall velocity (+5.5 px/frame)

; Jump initial vertical velocities (negative = upward, 8.8 signed)
VY_JUMP_SMALL       EQU 0xFCC0      ; -3.25 px/frame (auto 1-tile step)
VY_JUMP_MED         EQU 0xFBA0      ; -4.375 px/frame (auto 2-tile hill)
VY_JUMP_BIG         EQU 0xFA90      ; -5.4375 px/frame (manual SPACE & big jumps: ~70px apex!)

JUMP_BUF_FRAMES     EQU 6           ; 120 ms jump input buffer
COYOTE_FRAMES       EQU 5           ; 100 ms coyote time after leaving a ledge

; ------------------------------------------------------------------------------
; MARIO_INIT - Reset physics, parallax accumulators & sprite state
; ------------------------------------------------------------------------------
MARIO_INIT:
    LD      HL, 0
    LD      (WORLD_X), HL
    XOR     A
    LD      (WORLD_X_SUB), A
    LD      (SKY_HI_X), A
    LD      (SKY_MID_X), A
    ; Stagger accumulators so High Clouds (1/2) and Mid Clouds (1/4) NEVER flush together!
    LD      (SKY_HI_ACC), A
    LD      A, 2
    LD      (SKY_MID_ACC), A

    ; Start from gentle standstill to visibly show acceleration
    LD      HL, 0x0018
    LD      (MARIO_VX), HL

    ; Feet on ground (Y = 160.00 in 8.8)
    LD      HL, GROUND_BASE_Y * 256
    LD      (MARIO_Y), HL
    LD      HL, 0
    LD      (MARIO_VY), HL

    LD      A, 1
    LD      (MARIO_ON_GND), A
    XOR     A
    LD      (AUTO_MODE), A          ; 0 = Manual SPACE jump (default!)
    LD      (JUMP_BUF), A
    LD      (COYOTE_TIMER), A
    LD      (WALL_BLOCKED), A
    LD      (MARIO_ANIM_ACC), A
    LD      (MARIO_ANIM_STEP), A
    LD      (MARIO_FRAME), A
    LD      A, 0xFF
    LD      (MARIO_PREV_FRAME), A   ; Force initial Sprite Color Table upload
    RET

; ------------------------------------------------------------------------------
; MARIO_TRIGGER_JUMP - Called when user presses SPACE (buffers jump for 6 frames)
; ------------------------------------------------------------------------------
MARIO_TRIGGER_JUMP:
    LD      A, JUMP_BUF_FRAMES
    LD      (JUMP_BUF), A
    RET

; ------------------------------------------------------------------------------
; MARIO_TOGGLE_AUTO - Toggle between Manual SPACE mode (0) and Auto-Demo mode (1)
; ------------------------------------------------------------------------------
MARIO_TOGGLE_AUTO:
    LD      A, (AUTO_MODE)
    XOR     1
    LD      (AUTO_MODE), A
    RET

; ------------------------------------------------------------------------------
; MARIO_UPDATE_PHYSICS - Step wall checks, acceleration, SPACE/auto jump & gravity
; ------------------------------------------------------------------------------
MARIO_UPDATE_PHYSICS:
    ; --- 1. Query Surface Y under Mario's center & front edge ---
    LD      HL, (WORLD_X)
    LD      DE, MARIO_SCREEN_X + 8
    ADD     HL, DE
    CALL    WORLD_X_TO_COL
    CALL    LEVEL_GET_SURFACE_Y
    LD      (SURF_UNDER), A

    ; Front wall probe (front edge of Mario's body: +15 px)
    LD      HL, (WORLD_X)
    LD      DE, MARIO_SCREEN_X + 15
    ADD     HL, DE
    CALL    WORLD_X_TO_COL
    CALL    LEVEL_GET_SURFACE_Y
    LD      (SURF_FRONT), A

    ; --- 2. Wall Collision Check (stop horizontal motion if hitting platform side) ---
    ; Blocked if SURF_FRONT + 6 < MARIO_Y (allow 6px forgiving step-up onto corners!)
    XOR     A
    LD      (WALL_BLOCKED), A
    LD      A, (SURF_FRONT)
    CP      PIT_SURFACE_Y
    JR      Z, .wall_clear
    ADD     A, 6
    LD      B, A                    ; B = SURF_FRONT + 6
    LD      A, (MARIO_Y + 1)
    CP      B
    JR      C, .wall_clear          ; Feet are above (or near) platform top -> clear!
    JR      Z, .wall_clear
    ; Hitting vertical side of a higher platform -> halt horizontal scroll!
    LD      A, 1
    LD      (WALL_BLOCKED), A
    LD      HL, 0
    LD      (MARIO_VX), HL
    JR      .vx_done

.wall_clear:
    ; Smooth horizontal acceleration up to VX_CRUISE (2.00 px/frame)
    LD      HL, (MARIO_VX)
    LD      DE, VX_CRUISE
    OR      A
    SBC     HL, DE
    JR      NC, .vx_done
    LD      HL, (MARIO_VX)
    LD      DE, ACCEL_RUN
    ADD     HL, DE
    PUSH    HL
    LD      DE, VX_CRUISE
    OR      A
    SBC     HL, DE
    POP     HL
    JR      C, .store_vx
    LD      HL, VX_CRUISE
.store_vx:
    LD      (MARIO_VX), HL
.vx_done:

    ; --- 3. Advance World X (1024-pixel wrap = 64 columns x 16 px) ---
    LD      HL, (MARIO_VX)
    LD      A, (WORLD_X_SUB)
    ADD     A, L
    LD      (WORLD_X_SUB), A
    LD      A, H
    ADC     A, 0
    LD      (FRAME_DX), A

    LD      E, A
    LD      D, 0
    LD      HL, (WORLD_X)
    LD      A, L
    AND     0xFE
    LD      (PREV_EVEN_X), A
    ADD     HL, DE
    LD      A, H
    AND     0x03                    ; Wrap 0..1023
    LD      H, A
    LD      (WORLD_X), HL
    LD      A, L
    AND     0xFE
    LD      B, A
    LD      A, (PREV_EVEN_X)
    CP      B
    JR      Z, .fg_clean
    LD      A, (DIRTY_LAYERS)
    OR      0x04
    LD      (DIRTY_LAYERS), A
.fg_clean:

    ; --- 4. Differential Sky Parallax (High White Clouds 0.50x, Distant Blue 0.25x) ---
    LD      A, (FRAME_DX)
    OR      A
    JR      Z, .sky_done
    LD      B, A
    ; High white clouds: +2 px every 4 px (0.50x)
    LD      A, (SKY_HI_ACC)
    ADD     A, B
    CP      4
    JR      C, .sh_ok
    SUB     4
    LD      C, A
    LD      A, (SKY_HI_X)
    ADD     A, 2
    LD      (SKY_HI_X), A
    LD      A, (DIRTY_LAYERS)
    OR      0x01
    LD      (DIRTY_LAYERS), A
    LD      A, C
.sh_ok:
    LD      (SKY_HI_ACC), A

    ; Distant blue clouds: +2 px every 8 px (0.25x)
    LD      A, (SKY_MID_ACC)
    ADD     A, B
    CP      8
    JR      C, .sm_ok
    SUB     8
    LD      C, A
    LD      A, (SKY_MID_X)
    ADD     A, 2
    LD      (SKY_MID_X), A
    LD      A, (DIRTY_LAYERS)
    OR      0x02
    LD      (DIRTY_LAYERS), A
    LD      A, C
.sm_ok:
    LD      (SKY_MID_ACC), A
.sky_done:

    ; Re-query SURF_UNDER after advancing WORLD_X
    LD      HL, (WORLD_X)
    LD      DE, MARIO_SCREEN_X + 8
    ADD     HL, DE
    CALL    WORLD_X_TO_COL
    CALL    LEVEL_GET_SURFACE_Y
    LD      (SURF_UNDER), A

    ; --- 5. Ground Check, Coyote Time & Jump Input (Manual SPACE or Auto-AI) ---
    LD      A, (MARIO_ON_GND)
    OR      A
    JR      Z, .in_air_timers

    ; On ground: refresh coyote time and check if we walked off a ledge
    LD      A, COYOTE_FRAMES
    LD      (COYOTE_TIMER), A

    LD      A, (MARIO_Y + 1)
    LD      B, A
    LD      A, (SURF_UNDER)
    CP      B
    JR      Z, .check_jump_trigger
    JR      C, .snap_step_up
    ; Walked off a ledge -> enter freefall (coyote timer stays active for 5 frames!)
    XOR     A
    LD      (MARIO_ON_GND), A
    LD      HL, 0
    LD      (MARIO_VY), HL
    JR      .check_jump_trigger

.snap_step_up:
    ; Forgiving 6px step-up onto a slightly higher ledge corner
    LD      H, A
    LD      L, 0
    LD      (MARIO_Y), HL
    JR      .check_jump_trigger

.in_air_timers:
    ; Decrement coyote timer while airborne
    LD      A, (COYOTE_TIMER)
    OR      A
    JR      Z, .check_jump_trigger
    DEC     A
    LD      (COYOTE_TIMER), A

.check_jump_trigger:
    ; Check Manual vs Auto mode
    LD      A, (AUTO_MODE)
    OR      A
    JR      NZ, .auto_jump_ai

    ; --- Manual SPACE Jump (with Jump Buffer + Coyote Time) ---
    LD      A, (JUMP_BUF)
    OR      A
    JR      Z, .step_vertical
    DEC     A
    LD      (JUMP_BUF), A

    ; Can jump if on ground OR within coyote window
    LD      A, (MARIO_ON_GND)
    OR      A
    JR      NZ, .do_manual_jump
    LD      A, (COYOTE_TIMER)
    OR      A
    JR      Z, .step_vertical

.do_manual_jump:
    LD      HL, VY_JUMP_BIG
    LD      (MARIO_VY), HL
    XOR     A
    LD      (MARIO_ON_GND), A
    LD      (JUMP_BUF), A
    LD      (COYOTE_TIMER), A
    JR      .step_vertical

    ; --- Auto-Demo AI (optional via 'A' key) ---
.auto_jump_ai:
    LD      A, (MARIO_ON_GND)
    OR      A
    JR      Z, .step_vertical
    LD      HL, (WORLD_X)
    LD      DE, MARIO_SCREEN_X + 24
    ADD     HL, DE
    CALL    WORLD_X_TO_COL
    CALL    LEVEL_GET_SURFACE_Y
    LD      B, A                    ; B = SURF_AHEAD
    LD      A, (MARIO_Y + 1)
    LD      C, A                    ; C = cur_y
    LD      A, B
    CP      PIT_SURFACE_Y
    JR      Z, .do_manual_jump
    CP      C
    JR      NC, .step_vertical
    LD      A, C
    SUB     B
    CP      20
    JR      C, .aj_sm
    CP      38
    JR      C, .aj_md
    LD      HL, VY_JUMP_BIG
    JR      .aj_go
.aj_sm:
    LD      HL, VY_JUMP_SMALL
    JR      .aj_go
.aj_md:
    LD      HL, VY_JUMP_MED
.aj_go:
    LD      (MARIO_VY), HL
    XOR     A
    LD      (MARIO_ON_GND), A

    ; --- 6. Vertical Integration (Asymmetric Gravity + Platform Landing) ---
.step_vertical:
    LD      A, (MARIO_ON_GND)
    OR      A
    JP      NZ, .select_anim

    LD      HL, (MARIO_VY)
    BIT     7, H
    JR      NZ, .grav_up
    LD      DE, GRAV_FALL
    ADD     HL, DE
    LD      A, H
    CP      MAX_FALL_VY >> 8
    JR      C, .vy_ok
    LD      HL, MAX_FALL_VY
    JR      .vy_ok
.grav_up:
    LD      DE, GRAV_RISE
    ADD     HL, DE
.vy_ok:
    LD      (MARIO_VY), HL

    EX      DE, HL
    LD      HL, (MARIO_Y)
    ADD     HL, DE
    ; Unsigned 8.8 ceiling check (36..223 valid)
    LD      A, H
    CP      224
    JR      NC, .clamp_top
    CP      36
    JR      NC, .y_ok
.clamp_top:
    LD      HL, 36 * 256
.y_ok:
    LD      (MARIO_Y), HL

    ; Check landing ONLY when descending (vy >= 0)
    LD      HL, (MARIO_VY)
    BIT     7, H
    JR      NZ, .select_anim

    LD      A, (SURF_UNDER)
    CP      PIT_SURFACE_Y
    JR      Z, .check_pit_fall
    LD      B, A
    LD      A, (MARIO_Y + 1)
    CP      B
    JR      C, .select_anim

    ; Land cleanly on surface B and immediately resume running!
    LD      H, B
    LD      L, 0
    LD      (MARIO_Y), HL
    LD      HL, 0
    LD      (MARIO_VY), HL
    LD      A, 1
    LD      (MARIO_ON_GND), A
    JR      .select_anim

.check_pit_fall:
    ; Fell into a pit? Once below screen (Y >= 196), drop Mario back from above
    ; onto the next solid ground so gameplay continues seamlessly!
    LD      A, (MARIO_Y + 1)
    CP      196
    JR      C, .select_anim
    ; Advance WORLD_X past the pit to solid ground (16px steps)
.skip_pit:
    LD      HL, (WORLD_X)
    LD      DE, 16
    ADD     HL, DE
    LD      A, H
    AND     0x03
    LD      H, A
    LD      (WORLD_X), HL
    LD      DE, MARIO_SCREEN_X + 8
    ADD     HL, DE
    CALL    WORLD_X_TO_COL
    CALL    LEVEL_GET_SURFACE_Y
    CP      PIT_SURFACE_Y
    JR      Z, .skip_pit
    ; Drop smoothly from above onto solid landing ground
    LD      HL, 48 * 256
    LD      (MARIO_Y), HL
    LD      HL, 0
    LD      (MARIO_VY), HL
    LD      HL, 0x0020
    LD      (MARIO_VX), HL
    LD      A, (DIRTY_LAYERS)
    OR      0x04
    LD      (DIRTY_LAYERS), A

    ; --- 7. Authentic SMB2 Animation Frame Selection ---
.select_anim:
    LD      A, (MARIO_ON_GND)
    OR      A
    JR      NZ, .anim_gnd
    LD      A, FRAME_JUMP
    LD      (MARIO_FRAME), A
    RET

.anim_gnd:
    ; If blocked against a wall (VX == 0), show standing idle pose!
    LD      A, (WALL_BLOCKED)
    OR      A
    JR      Z, .anim_run
    LD      A, FRAME_STAND
    LD      (MARIO_FRAME), A
    RET

.anim_run:
    ; Run cadence scales with horizontal speed MARIO_VX
    LD      A, (MARIO_VX + 1)
    ADD     A, A
    LD      B, A
    LD      A, (MARIO_VX)
    RLCA
    AND     0x01
    ADD     A, B
    ADD     A, 1
    LD      B, A
    LD      A, (MARIO_ANIM_ACC)
    ADD     A, B
    CP      18
    JR      C, .acc_ok
    SUB     18
    LD      (MARIO_ANIM_ACC), A
    LD      A, (MARIO_ANIM_STEP)
    INC     A
    AND     0x03
    LD      (MARIO_ANIM_STEP), A
    JR      .map_step
.acc_ok:
    LD      (MARIO_ANIM_ACC), A
.map_step:
    LD      A, (MARIO_ANIM_STEP)
    LD      HL, RUN_CYCLE_TABLE
    LD      E, A
    LD      D, 0
    ADD     HL, DE
    LD      A, (HL)
    LD      (MARIO_FRAME), A
    RET

RUN_CYCLE_TABLE:
    DB FRAME_RUN1, FRAME_STAND, FRAME_RUN2, FRAME_STAND

WORLD_X_TO_COL:
    SRL     H
    RR      L
    SRL     H
    RR      L
    SRL     H
    RR      L
    SRL     H
    RR      L
    LD      A, L
    AND     0x3F
    RET

; ------------------------------------------------------------------------------
; MARIO_UPLOAD_SPRITES - 100% V9938-Safe Mode 2 Sprite Update
; ------------------------------------------------------------------------------
MARIO_UPLOAD_SPRITES:
    LD      A, (MARIO_FRAME)
    LD      B, A
    LD      A, (MARIO_PREV_FRAME)
    CP      B
    JR      Z, .upload_attrs

    LD      A, B
    LD      (MARIO_PREV_FRAME), A

    LD      H, A
    SRL     H
    LD      L, 0
    RR      L
    LD      DE, SMB2_MARIO_COLS
    ADD     HL, DE
    PUSH    HL

    XOR     A
    LD      HL, VRAM_SPR_COLOR
    CALL    VDP_SET_VRAM_WR
    POP     HL
    LD      B, 128
    CALL    VDP_STREAM_FAST

.upload_attrs:
    LD      HL, MARIO_SAT_BUF

    LD      A, (MARIO_FRAME)
    RLCA
    RLCA
    RLCA
    RLCA
    RLCA
    LD      C, A

    LD      A, (MARIO_Y + 1)
    SUB     33
    LD      D, A

    LD      A, (WORLD_X)
    AND     0x01
    LD      B, A
    LD      A, MARIO_SCREEN_X
    SUB     B
    LD      E, A

    LD      B, 4
.sat_top:
    LD      (HL), D
    INC     HL
    LD      (HL), E
    INC     HL
    LD      (HL), C
    INC     HL
    LD      (HL), 0
    INC     HL
    LD      A, C
    ADD     A, 4
    LD      C, A
    DJNZ    .sat_top

    LD      A, D
    ADD     A, 16
    LD      D, A

    LD      B, 4
.sat_bot:
    LD      (HL), D
    INC     HL
    LD      (HL), E
    INC     HL
    LD      (HL), C
    INC     HL
    LD      (HL), 0
    INC     HL
    LD      A, C
    ADD     A, 4
    LD      C, A
    DJNZ    .sat_bot

    LD      (HL), 0xD8

    XOR     A
    LD      HL, VRAM_SPR_ATTR
    CALL    VDP_SET_VRAM_WR
    LD      HL, MARIO_SAT_BUF
    LD      B, 33
    CALL    VDP_STREAM_FAST
    RET

; Physics & input state variables
WORLD_X:            DW 0
WORLD_X_SUB:        DB 0
PREV_EVEN_X:        DB 0
FRAME_DX:           DB 0
SKY_HI_ACC:         DB 0
SKY_MID_ACC:        DB 0
MARIO_SAT_BUF:      DS 33

MARIO_VX:           DW 0
MARIO_Y:            DW 0
MARIO_VY:           DW 0

MARIO_ON_GND:       DB 1
AUTO_MODE:          DB 0
JUMP_BUF:           DB 0
COYOTE_TIMER:       DB 0
WALL_BLOCKED:       DB 0

SURF_UNDER:         DB 0
SURF_FRONT:         DB 0

MARIO_ANIM_ACC:     DB 0
MARIO_ANIM_STEP:    DB 0
MARIO_FRAME:        DB 0
MARIO_PREV_FRAME:   DB 0xFF
