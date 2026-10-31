; YM3812 (OPL2) Driver for Z80
; Sound card connected to port 0x50 (address) and 0x51 (data)


   IFNDEF __SOUND_YM__
   DEFINE __SOUND_YM__ 1

YM_ADDR EQU     0x50            ; YM3812 address/status port
YM_DATA EQU     0x51            ; YM3812 data port



        include "ym3812_param.inc"
        include "ym3812_memoryMap.inc"
        include "ym3812_instrument.inc"


; set the frequency of the note to play on the YM3812;
; C = channel (0-8) E = note index, B = block (octave) (between 0 and 7)
YM_SET_FREQ:
        PUSH BC
        PUSH DE
        PUSH HL
        PUSH IX

;get the note frequency from the index in the table
        LD HL, YM_FREQ_TABLE
        LD D, 0x00
        ADD HL, DE ; go to index DE
        ADD HL, DE ; multiply by 2 to get the word address
        EX DE, HL ; DE = address of the frequency word in the table
        PUSH DE
; get the address of the channel structure in memory
        LD DE, YM3812_STRUCT
        LD HL, YM_CHANNEL_1
        LD A, 0x00
.channelLoop:
        CP C
        JP Z, .endChannelLoop
        CP 0x09
        JP Z, .outOfBounds
        INC A
        ADD HL, DE ; add the channel index to get the channel structure address
        JP .channelLoop
.outOfBounds:
        LD HL, YM_CHANNEL_1
.endChannelLoop:
        PUSH HL
        POP IX

        POP DE ; DE = address of the frequency word in the table
        ; Set the frequency registers on the YM3812
        LD A, (DE)
        LD C, A
        LD (IX + YM3812_STRUCT.LOWFREQ_A0), C
        LD A, (IX + YM3812_STRUCT.CHANNEL_LOC)
        ADD A, 0xA0         ; Frequency low byte register for channel 0
        CALL YM_WRITE

        INC DE
        LD A, (DE) ; Load the high byte of frequency
        LD C, A
        LD A, B
        RLA
        RLA
        AND 0x1C ; Mask to get the block bits (bits 2-4)
        OR C ; Combine with the low byte of frequency
        LD B, (IX + YM3812_STRUCT.GATE)
        OR B ; combine A with the gate bit (bit 5) to keep the gate state (on/off) for the note
        LD (IX + YM3812_STRUCT.GATE_FREQBLK_B0), A
        LD C, A ; Store the high byte of frequency with block bits
        LD A, (IX + YM3812_STRUCT.CHANNEL_LOC)
        ADD A, 0xB0         ; Frequency high byte register for channel 0
        CALL YM_WRITE

        POP IX
        POP HL
        POP DE
        POP BC
        RET

; set the gate on for the note to play on the YM3812;
; C = channel (0-8)
YM_GATE_ON:
        PUSH AF
        PUSH BC
        PUSH DE
        PUSH HL
        PUSH IX

; get the address of the channel structure in memory
        LD DE, YM3812_STRUCT
        LD HL, YM_CHANNEL_1
        LD A, 0x00
.channelLoop:
        CP C
        JP Z, .endChannelLoop
        CP 0x09
        JP Z, .outOfBounds
        INC A
        ADD HL, DE ; add the channel index to get the channel structure address
        JP .channelLoop
.outOfBounds:
        LD HL, YM_CHANNEL_1
.endChannelLoop:
        PUSH HL
        POP IX

        LD (IX + YM3812_STRUCT.GATE), GATE_ON ; set the gate bit to 1 (on)
        LD A, (IX + YM3812_STRUCT.GATE_FREQBLK_B0)
        OR GATE_ON ; set the gate bit to 1 (on)
        LD (IX + YM3812_STRUCT.GATE_FREQBLK_B0), A

        LD C, A ; Store the high byte of frequency with block bits
        LD A, (IX + YM3812_STRUCT.CHANNEL_LOC)
        ADD A, 0xB0         ; Frequency high byte register for channel 0
        CALL YM_WRITE

        POP IX
        POP HL
        POP DE
        POP BC
        POP AF
        RET


; set the gate off for the note to play on the YM3812;
; C = channel (0-8)
YM_GATE_OFF:
        PUSH AF
        PUSH BC
        PUSH DE
        PUSH HL
        PUSH IX

; get the address of the channel structure in memory
        LD DE, YM3812_STRUCT
        LD HL, YM_CHANNEL_1
        LD A, 0x00
.channelLoop:
        CP C
        JP Z, .endChannelLoop
        CP 0x09
        JP Z, .outOfBounds
        INC A
        ADD HL, DE ; add the channel index to get the channel structure address
        JP .channelLoop
.outOfBounds:
        LD HL, YM_CHANNEL_1
.endChannelLoop:
        PUSH HL
        POP IX

        LD (IX + YM3812_STRUCT.GATE), 0x00 ; set the gate bit to 0 (off)
        LD A, (IX + YM3812_STRUCT.GATE_FREQBLK_B0)
        AND GATE_OFF ; set the gate bit to 0 (off)
        LD (IX + YM3812_STRUCT.GATE_FREQBLK_B0), A

        LD C, A ; Store the high byte of frequency with block bits
        LD A, (IX + YM3812_STRUCT.CHANNEL_LOC)
        ADD A, 0xB0         ; Frequency high byte register for channel 0
        CALL YM_WRITE

        POP IX
        POP HL
        POP DE
        POP BC
        POP AF
        RET



; configure the instrument parameters on the YM3812 for channel IX
; IX  = pointer to the Channel structure (YM3812_STRUCT)
YM_SET_INSTRUMENT:
        PUSH AF
        PUSH BC
        PUSH IY

        LD C, (IX + YM3812_STRUCT.INSTRUMENT) ; Load the instrument parameters address
        LD B, (IX + YM3812_STRUCT.INSTRUMENT + 1) ; Load the instrument parameters address
        PUSH BC ; Save the instrument parameters address on the stack
        POP IY ; Use IY to access the instrument parameters

       ; Configure Operator 1 (Modulator)
        LD B, (IX + YM3812_STRUCT.OP_MOD_LOC)
        LD  A, 0x20 ; tremolo, vibrato, sustain, KSR, MULT
        ADD A, B ; location of modulator operator
        LD  C, (IY + YM3812_INSTRUMENT.MOD_20)
        CALL    YM_WRITE
        
        LD  A, 0x40         ; KSL/TL (Key Scale Level/Total Level)
        ADD A, B ; location of modulator operator
        LD  C, (IY + YM3812_INSTRUMENT.MOD_40)
        CALL    YM_WRITE
        
        LD  A, 0x60         ; AR/DR (Attack Rate/Decay Rate)
        ADD A, B ; location of modulator operator
        LD  C, (IY + YM3812_INSTRUMENT.MOD_60)
        CALL    YM_WRITE
        
        LD  A, 0x80         ; SL/RR (Sustain Level/Release Rate)
        ADD A, B ; location of modulator operator
        LD  C, (IY + YM3812_INSTRUMENT.MOD_80)
        CALL    YM_WRITE
        
        LD      A, 0xE0         ; waveform select
        ADD A, B ; location of modulator operator
        LD      C, (IY + YM3812_INSTRUMENT.MOD_E0)
        CALL    YM_WRITE
        
        ; Configure Operator 2 (Carrier) for Channel 0
        LD B, (IX + YM3812_STRUCT.OP_CARRIER_LOC)

        LD  A, 0x20 ; tremolo, vibrato, sustain, KSR, MULT
        ADD A, B ; location of modulator operator
        LD  C, (IY + YM3812_INSTRUMENT.CARRIER_20)
        CALL    YM_WRITE
        
        LD  A, 0x40         ; KSL/TL (Key Scale Level/Total Level)
        ADD A, B ; location of modulator operator
        LD  C, (IY + YM3812_INSTRUMENT.CARRIER_40)
        CALL    YM_WRITE
        
        LD  A, 0x60         ; AR/DR (Attack Rate/Decay Rate)
        ADD A, B ; location of modulator operator
        LD  C, (IY + YM3812_INSTRUMENT.CARRIER_60)
        CALL    YM_WRITE
        
        LD  A, 0x80         ; SL/RR (Sustain Level/Release Rate)
        ADD A, B ; location of modulator operator
        LD  C, (IY + YM3812_INSTRUMENT.CARRIER_80)
        CALL    YM_WRITE
        
        LD  A, 0xE0         ; waveform select
        ADD A, B ; location of modulator operator
        LD  C, (IY + YM3812_INSTRUMENT.CARRIER_E0)
        CALL    YM_WRITE

        ; Configure Feedback and Algorithm 
        LD B, (IX + YM3812_STRUCT.CHANNEL_LOC)
        LD  A, 0xC0         ; Feedback + Algo
        ADD A, B ; location of modulator operator
        LD  C, (IY + YM3812_INSTRUMENT.FB_ALGO_C0)
        CALL    YM_WRITE

        POP IY
        POP BC
        POP AF
        RET


; Initialise all 9 channels in memory with default values (GRAND PIANO)
;default address is YM_CHANNEL_1 as defined in memory map
YM_INIT_CHANNELS:
        PUSH AF
        PUSH BC
        PUSH DE
        PUSH HL
        PUSH IX

        LD HL, YM3812_OPERATOR_CHANNEL_LOCATION
        LD B, 9 ; Number of channels to initialize
        LD IX, YM_CHANNEL_1 ; Start with channel 1
.initChannelLoop:
        LD A, (HL)
        LD (IX + YM3812_STRUCT.OP_MOD_LOC), A
        INC HL
        LD A, (HL)
        LD (IX + YM3812_STRUCT.OP_CARRIER_LOC), A
        INC HL
        LD A, (HL)
        LD (IX + YM3812_STRUCT.CHANNEL_LOC), A
        LD DE, YM_GRAND_PIANO
        LD (IX + YM3812_STRUCT.INSTRUMENT), E
        LD (IX + YM3812_STRUCT.INSTRUMENT + 1), D
        LD (IX + YM3812_STRUCT.LOWFREQ_A0), 0x24
        LD (IX + YM3812_STRUCT.GATE_FREQBLK_B0), 0x12
        LD (IX + YM3812_STRUCT.GATE), 0x00
        INC HL
        LD DE, YM3812_STRUCT

        CALL YM_SET_INSTRUMENT

        ADD IX, DE ; Move to the next channel structure
        DJNZ .initChannelLoop

; init channel select memory location
        LD HL, YM_CHANNEL_SELECT_MAP
        LD B, 9
.initChannelSelectLoop:
        LD (HL), 0x00 ; Initialize channel select to 0
        INC HL
        DJNZ .initChannelSelectLoop

        POP IX
        POP HL
        POP DE
        POP BC
        POP AF
        RET

; select the next free channel to play the next note on the YM3812
; entry : A is the value to store in the channel select memory location
; return A is the channel number (0-8) that was selected
; CARRY SET if no free channel was found (all channels are busy)
YM_CHANNEL_SELECT:
        PUSH BC
        PUSH HL

        LD C, A ; store the value to store in the channel select memory location
        LD B, 9
        LD HL, YM_CHANNEL_SELECT_MAP
.channelSelectLoop:
        LD A, (HL) ; find the next free channel
        CP 0x00
        JP Z, .channelSelectFound
        INC HL
        DJNZ .channelSelectLoop
        ; No free channel found, return with carry set
        SCF
        LD A, 0xFF ; Return an invalid channel number
        JP .channelSelectEnd
.channelSelectFound:
        LD (HL), C ; Mark the channel as busy, store the key value
        LD A, 9
        SUB B ; Return the channel number (0-8)
        OR A ; Clear carry flag to indicate success
.channelSelectEnd:
        POP HL
        POP BC
        RET



; Retrieve the channel associated to a specific key value
; in the channel select memory and reset the value
; enter : A is the key
; return : A is the associated channel
; CARRY SET if no channel was found
YM_CHANNEL_DESELECT:
        PUSH BC
        PUSH HL

        LD C, A ; store the value to find in the channel select memory location
        LD B, 9
        LD HL, YM_CHANNEL_SELECT_MAP
.channelDeselectLoop:
        LD A, (HL) ; find the next free channel
        CP C
        JP Z, .channelDeselectFound
        INC HL
        DJNZ .channelDeselectLoop
        ; No associated channel found, return with carry set
        SCF
        LD A, 0xFF ; Return an invalid channel number
        JP .channelSelectEnd
.channelDeselectFound:
        LD (HL), 0x00 ; Mark the channel as busy, store the key value
        LD A, 9
        SUB B ; Return the channel number (0-8)
        OR A ; Clear carry flag to indicate success
.channelSelectEnd:
        POP HL
        POP BC
        RET



; Subroutine to properly reset YM3812
; Clears all registers to silent state
YM_RESET:
        PUSH    AF
        PUSH    BC
        PUSH    DE
        
        ; Clear test register and set waveform select enable
        LD      A, 0x01
        LD      C, 0x20         ; Enable waveform select
        CALL    YM_WRITE
        
        ; Clear all channel registers (0x20-0xF5)
        LD      A, 0x20         ; Start register
        LD      C, 0x00         ; Clear value
.ym_resetLoop:
       ; LD      A, D
        CALL    YM_WRITE
        INC A
        CP      0xF6            ; Stop at 0xF6
        JR      NZ, .ym_resetLoop
        
        POP     DE
        POP     BC
        POP     AF
        RET



; Subroutine to write to YM3812
; A = register address, C = data value
YM_WRITE:
        PUSH    AF
        OUT     (YM_ADDR), A    ; Write register address
        ; Wait ~3.3 microseconds (12 cycles at 3.58 MHz)
        NOP
        NOP
        NOP
        NOP
        NOP
        NOP
        LD      A, C
        OUT     (YM_DATA), A    ; Write data
        ; Wait ~23 microseconds (84 cycles at 3.58 MHz)
        PUSH    BC
        LD      B, 25
.ym_waitLoop:
        DJNZ    .ym_waitLoop
        POP     BC
        
        POP     AF
        RET


        ENDIF