; YM3812 Driver - Parmeter Definitions

   IFNDEF __YM_PARAM_INC__
   DEFINE __YM_PARAM_INC__ 1

; Structure for the YM3812 instrument parameters, based on the OPL2 chip specifications
    STRUCT YM3812_INSTRUMENT
MOD_20   BYTE ; tremolo, vibrato, sustain, KSR, MULT
MOD_40   BYTE ; KSL, TL
MOD_60   BYTE ; AR, DR
MOD_80   BYTE ; SL, RR
MOD_E0   BYTE ; waveform select
CARRIER_20   BYTE ; tremolo, vibrato, sustain, KSR, MULT
CARRIER_40   BYTE ; KSL, TL
CARRIER_60   BYTE ; AR, DR
CARRIER_80   BYTE ; SL, RR
CARRIER_E0   BYTE ; waveform select
FB_ALGO_C0  BYTE ; feedback + algorithm
    ENDS

; Structure for the YM3812 parameters, based on the OPL2 chip specifications
    STRUCT YM3812_STRUCT
OP_MOD_LOC   BYTE ;
OP_CARRIER_LOC   BYTE ;
CHANNEL_LOC   BYTE ;
INSTRUMENT   WORD ; instrument parameters address
;NOTE_IDX   BYTE ; index of the note to play
;FREQ_BLOCK  BYTE ; Frequency block (octave) (between 0 and 7)
GATE   BYTE ; gate on/off (1 = on, 0 = off)
LOWFREQ_A0   BYTE ; low frequency A0 (between 0 and 255)
GATE_FREQBLK_B0   BYTE ; gate + frequency block + low frequency B0 (between 0 and 255)
    ENDS

GATE_ON equ 0x20 ; OR with this value to turn on the gate (start playing the note)
GATE_OFF equ 0xDF ; AND with this value to turn off the gate (stop playing the note)


YM3812_OPERATOR_CHANNEL_LOCATION:
    DB  0x00, 0x03, 0x00 ; channel 1 - Mod loc, Carrier loc, Channel loc
    DB  0x01, 0x04, 0x01 ; channel 2 - Mod loc, Carrier loc, Channel loc
    DB  0x02, 0x05, 0x02 ; channel 3 - Mod loc, Carrier loc, Channel loc
    DB  0x08, 0x0B, 0x03 ; channel 4 - Mod loc, Carrier loc, Channel loc
    DB  0x09, 0x0C, 0x04 ; channel 5 - Mod loc, Carrier loc, Channel loc
    DB  0x0A, 0x0D, 0x05 ; channel 6 - Mod loc, Carrier loc, Channel loc
    DB  0x10, 0x13, 0x06 ; channel 7 - Mod loc, Carrier loc, Channel loc
    DB  0x11, 0x14, 0x07 ; channel 8 - Mod loc, Carrier loc, Channel loc
    DB  0x12, 0x15, 0x08 ; channel 9 - Mod loc, Carrier loc, Channel loc

; List of frequencies for the YM3812 chip, based on the MIDI note frequencies
YM_FREQ_TABLE:
    WORD  0x0AD, 0x0B7, 0x0C2, 0x0CD, 0x0D9, 0x0E6, 0x0F4, 0x102, 0x112, 0x122, 0x133, 0x145
    WORD  0x159, 0x16D, 0x183, 0x19A, 0x1B2, 0x1CC, 0x1E8, 0x205, 0x224, 0x244, 0x267, 0x28B
    WORD  0x2B2, 0x2DB, 0x306, 0x334, 0x365, 0x399, 0x3CF


    ENDIF