// =============================================================================
// bus_io.h - Low-Level Z80 Bus Handover, 74HC595 Address Shifter & Data Bus I/O
// =============================================================================

#pragma once
#include <Arduino.h>

void busInit();
bool busIsOwned();
bool busAcquire();
void busRelease();
void busPulseZ80Reset();

// Latch 19-bit Flash address (A0..A18) + IORQ# = HIGH into U1..U3
void busSetAddress(uint32_t addr);

// Bidirectional DATA7..DATA0 bus helpers (D2..D9)
void busDataInput();
void busDataOutput(uint8_t val);
uint8_t busDataRead();

// Fast control strobe helpers (direct PORTB manipulation, bus must be owned)
static inline void strobeMreqLow()  { PORTB &= ~_BV(PB2); }  // D10
static inline void strobeMreqHigh() { PORTB |=  _BV(PB2); }
static inline void strobeWrLow()    { PORTB &= ~_BV(PB3); }  // D11
static inline void strobeWrHigh()   { PORTB |=  _BV(PB3); }
static inline void strobeRdLow()    { PORTB &= ~_BV(PB4); }  // D12
static inline void strobeRdHigh()   { PORTB |=  _BV(PB4); }
