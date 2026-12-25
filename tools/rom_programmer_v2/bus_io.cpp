// =============================================================================
// bus_io.cpp - Low-Level Z80 Bus Handover, 74HC595 Address Shifter & Data Bus I/O
// =============================================================================

#include "bus_io.h"
#include "pins_v2.h"

static bool s_busOwned = false;

// Fast MSB-first shift out: SER = PC1 (A1), SRCLK = PB5 (D13)
static inline void shiftByteFast(uint8_t val) {
  for (uint8_t mask = 0x80; mask != 0; mask >>= 1) {
    if (val & mask) {
      PORTC |= _BV(PC1);   // SER = HIGH
    } else {
      PORTC &= ~_BV(PC1);  // SER = LOW
    }
    PORTB |= _BV(PB5);     // SRCLK = HIGH
    PORTB &= ~_BV(PB5);    // SRCLK = LOW
  }
}

void busDataInput() {
  // D2..D7 (PD2..PD7) = INPUT, no pull-ups; leave PD0/PD1 (UART) untouched
  DDRD  &= 0x03;
  PORTD &= 0x03;
  // D8..D9 (PB0..PB1) = INPUT, no pull-ups; leave PB2..PB5 untouched
  DDRB  &= ~0x03;
  PORTB &= ~0x03;
}

void busDataOutput(uint8_t val) {
  // Map DATA7..DATA2 -> PD2..PD7 (reverse order per schematic!)
  uint8_t portd = PORTD & 0x03;
  if (val & 0x80) portd |= _BV(PD2);
  if (val & 0x40) portd |= _BV(PD3);
  if (val & 0x20) portd |= _BV(PD4);
  if (val & 0x10) portd |= _BV(PD5);
  if (val & 0x08) portd |= _BV(PD6);
  if (val & 0x04) portd |= _BV(PD7);
  PORTD = portd;
  DDRD |= 0xFC;

  // Map DATA1 -> PB0 (D8), DATA0 -> PB1 (D9)
  uint8_t portb = PORTB & ~0x03;
  if (val & 0x02) portb |= _BV(PB0);
  if (val & 0x01) portb |= _BV(PB1);
  PORTB = portb;
  DDRB |= 0x03;
}

uint8_t busDataRead() {
  uint8_t d = PIND;
  uint8_t b = PINB;
  uint8_t val = 0;
  if (d & _BV(PD2)) val |= 0x80;
  if (d & _BV(PD3)) val |= 0x40;
  if (d & _BV(PD4)) val |= 0x20;
  if (d & _BV(PD5)) val |= 0x10;
  if (d & _BV(PD6)) val |= 0x08;
  if (d & _BV(PD7)) val |= 0x04;
  if (b & _BV(PB0)) val |= 0x02;
  if (b & _BV(PB1)) val |= 0x01;
  return val;
}

void busSetAddress(uint32_t addr) {
  // Daisy-chain order: U3 (E_A16..E_A18 + IORQ#=1) -> U2 (A8..E_A15) -> U1 (A0..A7)
  uint8_t u3 = (uint8_t)(((addr >> 16) & 0x07) | U3_IORQ_INACTIVE);
  uint8_t u2 = (uint8_t)((addr >> 8) & 0xFF);
  uint8_t u1 = (uint8_t)(addr & 0xFF);

  shiftByteFast(u3);
  shiftByteFast(u2);
  shiftByteFast(u1);

  // Pulse RCLK (PC0 / A0) to latch all 24 bits simultaneously
  PORTC |= _BV(PC0);
  PORTC &= ~_BV(PC0);
}

void busInit() {
  // Immediately tri-state all 74HC595 outputs (OE# = HIGH, LED2 OFF)
  digitalWrite(PIN_OE, HIGH);
  pinMode(PIN_OE, OUTPUT);

  digitalWrite(PIN_SER, LOW);
  pinMode(PIN_SER, OUTPUT);
  digitalWrite(PIN_RCLK, LOW);
  pinMode(PIN_RCLK, OUTPUT);
  digitalWrite(PIN_SRCLK, LOW);
  pinMode(PIN_SRCLK, OUTPUT);

  pinMode(PIN_BUSACK, INPUT);
  busRelease();
}

bool busIsOwned() {
  return s_busOwned;
}

void busRelease() {
  // 1. Deassert control strobes if currently driving them
  if (s_busOwned) {
    strobeWrHigh();
    strobeRdHigh();
    strobeMreqHigh();
  }

  // 2. Tri-state data bus and 74HC595 address registers (OE# = HIGH)
  busDataInput();
  digitalWrite(PIN_OE, HIGH);

  // 3. Return all shared Z80 bus pins to Hi-Z INPUT
  pinMode(PIN_MREQ, INPUT);
  pinMode(PIN_WR, INPUT);
  pinMode(PIN_RD, INPUT);
  pinMode(PIN_BUSRQ, INPUT);
  pinMode(PIN_RESET, INPUT);

  s_busOwned = false;
}

bool busAcquire() {
  if (s_busOwned) return true;

  // Keep outputs tri-stated until Z80 grants the bus
  busDataInput();
  digitalWrite(PIN_OE, HIGH);

  // Pull BUSRQ# LOW to request DMA bus grant from Z80
  digitalWrite(PIN_BUSRQ, LOW);
  pinMode(PIN_BUSRQ, OUTPUT);

  // Wait up to 500 ms for Z80 to assert BUSACK# LOW
  unsigned long start = millis();
  while (digitalRead(PIN_BUSACK) != LOW) {
    if (millis() - start > 500) {
      pinMode(PIN_BUSRQ, INPUT);
      return false;
    }
  }

  // Z80 & MainBoard MMU are now tri-stated; pre-drive inactive HIGH strobes
  digitalWrite(PIN_MREQ, HIGH);
  digitalWrite(PIN_WR, HIGH);
  digitalWrite(PIN_RD, HIGH);
  pinMode(PIN_MREQ, OUTPUT);
  pinMode(PIN_WR, OUTPUT);
  pinMode(PIN_RD, OUTPUT);

  // Latch safe address 0x00000 with IORQ#=1 and enable 74HC595 outputs (LED2 ON)
  busSetAddress(0x00000UL);
  digitalWrite(PIN_OE, LOW);

  s_busOwned = true;
  return true;
}

void busPulseZ80Reset() {
  busRelease();
  delay(5);
  // Open-collector reset: OUTPUT LOW for 100 ms, then back to Hi-Z INPUT
  digitalWrite(PIN_RESET, LOW);
  pinMode(PIN_RESET, OUTPUT);
  delay(100);
  pinMode(PIN_RESET, INPUT);
}
