; YM3812 Driver - List of Instruments
; Loosely based on midi standard instruments, but not exactly the same. 
;These are just some example instruments to demonstrate the capabilities of the YM3812 chip.

    
   IFNDEF __YM_INSTRUMENT_INC__
   DEFINE __YM_INSTRUMENT_INC__ 1

YM_GRAND_PIANO:
    DB  0xD0, 0x10, 0xC1, 0xA5, 0x00 ; MOD_20, MOD_40, MOD_60, MOD_80, MOD_E0
    DB  0x02, 0x00, 0x71, 0x55, 0x02 ; CARRIER_20, CARRIER_40, CARRIER_60, CARRIER_80, CARRIER_E0
    DB  0x40 ; FB_ALGO_C0
YM_ELECTRIC_PIANO:
    DB  0x00, 0x00, 0x00, 0x00, 0x00 ; MOD_20, MOD_40, MOD_60, MOD_80, MOD_E0
    DB  0x00, 0x00, 0x00, 0x00, 0x00 ; CARRIER_20, CARRIER_40, CARRIER_60, CARRIER_80, CARRIER_E0
    DB  0x01 ; FB_ALGO_C0
YM_ORGAN:
    DB  0x00, 0x00, 0x00, 0x00, 0x00 ; MOD_20, MOD_40, MOD_60, MOD_80, MOD_E0
    DB  0x00, 0x00, 0x00, 0x00, 0x00 ; CARRIER_20, CARRIER_40, CARRIER_60, CARRIER_80, CARRIER_E0
     DB  0x02 ; FB_ALGO_C0
YM_STRINGS:
    DB  0x00, 0x00, 0x00, 0x00, 0x00 ; MOD_20   , MOD_40, MOD_60, MOD_80, MOD_E0
    DB  0x00, 0x00, 0x00, 0x00, 0x00 ; CARRIER_20, CARRIER_40, CARRIER_60, CARRIER_80, CARRIER_E0
    DB  0x03 ; FB_ALGO_C0

   ENDIF
