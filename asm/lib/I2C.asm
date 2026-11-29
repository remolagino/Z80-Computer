; -------------       I2C            --------------
; ----- Connected to PIO (IORQ 0x00) PORT B -------
; -----  SDA on bit 0, SCL on bit 1     -----------
; -----  Preserves SPI CS1 (bit 4) & CS2 (bit 3) HIGH!
; -------------------------------------------------
    IFNDEF __I2C__
    DEFINE __I2C__ 1

    INCLUDE "../monitorv2/memoryMapv2.inc"
    INCLUDE "../lib/pio.inc"

PIO_PORT_CFG        EQU 0x87    ; MISO in, MOSI/SCLK/CS1/CS2 out, SDA/SCL in (HIGH)
I2C_PIO_DATA_IDLE   EQU 0x58    ; MOSI=1, SCLK=0, CS1=1, CS2=1, SDA=0, SCL=0

I2C_SDA_LINE_BIT    EQU 0
I2C_SCL_LINE_BIT    EQU 1

I2C_READ            EQU 1
I2C_WRITE           EQU 0

; ~10 us delay at 10 MHz -> ~50 kHz rock-solid I2C clock with pull-up margin
I2C_Delay:
    PUSH BC
    LD B, 6
.delay_loop:
    DJNZ .delay_loop
    POP BC
    RET

I2C_Apply:
    LD A, PIO_MODE3_CONTROL     ; Force Mode 3 (Bit Control)
    OUT (PIO_CTRL_B), A
    LD A, (PIO_PORT_B_STATUS)
    OUT (PIO_CTRL_B), A         ; Apply directions (1=In/HIGH, 0=Out/LOW)
    RET

SDA_HIGH:                       ; Release SDA (Input -> pulled HIGH)
    PUSH AF
    LD A, (PIO_PORT_B_STATUS)
    SET I2C_SDA_LINE_BIT, A
    LD (PIO_PORT_B_STATUS), A
    CALL I2C_Apply
    POP AF
    RET

SDA_LOW:                        ; Drive SDA LOW (keeping SPI CS1/CS2 HIGH!)
    PUSH AF
    LD A, I2C_PIO_DATA_IDLE
    OUT (PIO_DATA_B), A
    LD A, (PIO_PORT_B_STATUS)
    RES I2C_SDA_LINE_BIT, A
    LD (PIO_PORT_B_STATUS), A
    CALL I2C_Apply
    POP AF
    RET

SCL_HIGH:                       ; Release SCL (Input -> pulled HIGH)
    PUSH AF
    LD A, (PIO_PORT_B_STATUS)
    SET I2C_SCL_LINE_BIT, A
    LD (PIO_PORT_B_STATUS), A
    CALL I2C_Apply
    POP AF
    RET

SCL_LOW:                        ; Drive SCL LOW (keeping SPI CS1/CS2 HIGH!)
    PUSH AF
    LD A, I2C_PIO_DATA_IDLE
    OUT (PIO_DATA_B), A
    LD A, (PIO_PORT_B_STATUS)
    RES I2C_SCL_LINE_BIT, A
    LD (PIO_PORT_B_STATUS), A
    CALL I2C_Apply
    POP AF
    RET

; Init PIO Port B for I2C + 9-clock bus recovery (unsticks wedged slaves after reset)
I2C_Init:
    PUSH AF
    PUSH BC
    LD A, PIO_MODE3_CONTROL
    OUT (PIO_CTRL_B), A
    LD A, PIO_PORT_CFG          ; SDA & SCL = Input (HIGH), SPI CS1/CS2 = Output
    LD (PIO_PORT_B_STATUS), A
    OUT (PIO_CTRL_B), A
    LD A, 0x03                  ; Disable PIO Port B interrupts
    OUT (PIO_CTRL_B), A
    LD A, I2C_PIO_DATA_IDLE     ; Keep CS1/CS2 HIGH, SDA/SCL output latch LOW
    OUT (PIO_DATA_B), A

    ; 9-clock bus recovery: clock SCL 9 times with SDA released HIGH, then STOP
    LD B, 9
.rec_lp:
    CALL SCL_LOW
    CALL I2C_Delay
    CALL SCL_HIGH
    CALL I2C_Delay
    DJNZ .rec_lp
    CALL I2C_Stop_condition
    POP BC
    POP AF
    RET

I2C_Start_condition:
    PUSH AF
    CALL SDA_HIGH
    CALL I2C_Delay
    CALL SCL_HIGH
    CALL I2C_Delay
    CALL SDA_LOW                ; SDA falls while SCL is HIGH (START)
    CALL I2C_Delay
    CALL SCL_LOW
    CALL I2C_Delay
    POP AF
    RET

I2C_Restart_condition:
    PUSH AF
    CALL SDA_HIGH
    CALL I2C_Delay
    CALL SCL_HIGH
    CALL I2C_Delay
    CALL SDA_LOW                ; Repeated START
    CALL I2C_Delay
    CALL SCL_LOW
    CALL I2C_Delay
    POP AF
    RET

I2C_Stop_condition:
    PUSH AF
    CALL SDA_LOW
    CALL I2C_Delay
    CALL SCL_HIGH
    CALL I2C_Delay
    CALL SDA_HIGH               ; SDA rises while SCL is HIGH (STOP)
    CALL I2C_Delay
    POP AF
    RET

I2C_SendByte:                   ; Byte in A -> Z flag set if ACK (SDA=0), NZ if NACK
    PUSH BC
    LD B, 8
.sendByteLoop:
    RLA
    JR C, .sendOne
    CALL SDA_LOW
    JR .clock
.sendOne:
    CALL SDA_HIGH
.clock:
    CALL I2C_Delay
    CALL SCL_HIGH
    CALL I2C_Delay
    CALL SCL_LOW
    DJNZ .sendByteLoop
.receiveAck:
    CALL SDA_HIGH               ; Release SDA for slave ACK
    CALL I2C_Delay
    CALL SCL_HIGH
    CALL I2C_Delay              ; Allow pull-up / slave ACK to settle!
    IN A, (PIO_DATA_B)
    CALL SCL_LOW
    CALL I2C_Delay
    BIT I2C_SDA_LINE_BIT, A     ; Z=1 if ACK (bit 0 == 0), Z=0 if NACK
    POP BC
    RET

I2C_ReceiveByte:                ; Returns received byte in A
    PUSH BC
    LD B, 8
    LD C, 0
    CALL SDA_HIGH               ; Release SDA for slave data
    CALL SCL_LOW
.receiveByteLoop:
    CALL I2C_Delay
    CALL SCL_HIGH
    CALL I2C_Delay
    IN A, (PIO_DATA_B)
    OR A                        ; Clear Carry
    BIT I2C_SDA_LINE_BIT, A
    JR Z, .shiftZero
    SCF
.shiftZero:
    RL C
    CALL SCL_LOW
    DJNZ .receiveByteLoop
    LD A, C
    POP BC
    RET

I2C_Send_Ack:
    CALL SDA_LOW
    CALL I2C_Delay
    CALL SCL_HIGH
    CALL I2C_Delay
    CALL SCL_LOW
    CALL I2C_Delay
    CALL SDA_HIGH
    RET

I2C_Send_NAck:
    CALL SDA_HIGH
    CALL I2C_Delay
    CALL SCL_HIGH
    CALL I2C_Delay
    CALL SCL_LOW
    CALL I2C_Delay
    RET

    ENDIF
