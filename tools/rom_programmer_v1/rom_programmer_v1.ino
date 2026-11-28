// =============================================================================
// rom_programmer_v1.ino - Z80 MainBoard v2 In-Circuit SST39SF040 Flasher (v1)
// Hardware: ROM Programmer Cartridge v0.1 (Arduino Nano + 3x SN74HC595)
// Address Range: 0x00000 - 0x1FFFF (128 KB / Banks 0-7; A17-A18 pulled LOW)
//
// Pinout (verified against SCH_ROM Programmer_2026-11-28.pdf):
//   D7  = BUSACK#  (Input, active LOW from Z80)
//   D8  = BUSRQ#   (Active LOW; INPUT when idle, OUTPUT LOW to request bus)
//   D9  = WR#      (Active LOW; INPUT when idle)
//   D10 = RD#      (Active LOW; INPUT when idle, OUTPUT HIGH during DMA)
//   D11 = MREQ#    (Active LOW; INPUT when idle)
//   D12 = RESET#   (Active LOW, open-collector on MainBoard; NEVER drive HIGH!)
//   D13 = Onboard Nano LED (active HIGH while bus owned; PCB LED2 is on A0/SER -> GND)
//   A0  = SER      (74HC595 serial data -> U1 -> U2 -> U3)
//   A1  = SRCLR#   (74HC595 active-LOW clear -> held HIGH)
//   A2  = SRCLK    (74HC595 shift clock)
//   A3  = RCLK     (74HC595 latch clock)
//   A4  = OE#      (74HC595 active-LOW output enable; HIGH when idle)
//   A5  = E_ADDR16 (INPUT when idle, OUTPUT during DMA)
// =============================================================================

#include <Arduino.h>

const uint8_t PIN_BUSACK  = 7;
const uint8_t PIN_BUSRQ   = 8;
const uint8_t PIN_WR      = 9;
const uint8_t PIN_RD      = 10;
const uint8_t PIN_MREQ    = 11;
const uint8_t PIN_RESET   = 12;
const uint8_t PIN_LED     = 13;

const uint8_t PIN_SER     = A0;  // PC0
const uint8_t PIN_SRCLR   = A1;  // PC1
const uint8_t PIN_SRCLK   = A2;  // PC2
const uint8_t PIN_RCLK    = A3;  // PC3
const uint8_t PIN_OE      = A4;  // PC4
const uint8_t PIN_A16     = A5;  // PC5

const uint32_t MAX_ADDR   = 0x20000UL;  // 128 KB (A0..A16)
const uint16_t MAX_CHUNK  = 256;

static bool busOwned = false;
static uint8_t pageBuf[MAX_CHUNK];

// -----------------------------------------------------------------------------
// Fast 24-bit shift out to U1 (ADDR0..7) -> U2 (ADDR8..15) -> U3 (DATA0..7)
// Direct PORTC bit-banging (~12 us per 24-bit transfer @ 16 MHz)
// -----------------------------------------------------------------------------
static inline void shiftByteFast(uint8_t val) {
  for (uint8_t mask = 0x80; mask != 0; mask >>= 1) {
    if (val & mask) {
      PORTC |= _BV(PC0);   // SER = HIGH
    } else {
      PORTC &= ~_BV(PC0);  // SER = LOW
    }
    PORTC |= _BV(PC2);     // SRCLK = HIGH
    PORTC &= ~_BV(PC2);    // SRCLK = LOW
  }
}

static void latchAddrData(uint32_t addr, uint8_t data) {
  // Daisy chain order: U3 (DATA) first, then U2 (ADDR8..15), then U1 (ADDR0..7)
  shiftByteFast(data);
  shiftByteFast((uint8_t)((addr >> 8) & 0xFF));
  shiftByteFast((uint8_t)(addr & 0xFF));

  // Pulse RCLK to latch all 24 bits simultaneously
  PORTC |= _BV(PC3);
  PORTC &= ~_BV(PC3);

  // Set E_ADDR16 on A5 (PC5)
  if (addr & 0x10000UL) {
    PORTC |= _BV(PC5);
  } else {
    PORTC &= ~_BV(PC5);
  }
}

// -----------------------------------------------------------------------------
// Z80 Bus Handover (Safe Hi-Z Idle State)
// -----------------------------------------------------------------------------
static void releaseBus() {
  // 1. Deassert control strobes before releasing bus
  if (busOwned) {
    digitalWrite(PIN_WR, HIGH);
    digitalWrite(PIN_RD, HIGH);
    digitalWrite(PIN_MREQ, HIGH);
  }
  // 2. Tri-state all three 74HC595 shift registers
  digitalWrite(PIN_OE, HIGH);

  // 3. Return all shared bus pins to Hi-Z INPUT
  pinMode(PIN_WR, INPUT);
  pinMode(PIN_RD, INPUT);
  pinMode(PIN_MREQ, INPUT);
  pinMode(PIN_A16, INPUT);
  pinMode(PIN_BUSRQ, INPUT);   // External 10k pull-up on MainBoard releases Z80
  pinMode(PIN_RESET, INPUT);   // Open-collector on MainBoard

  busOwned = false;
  digitalWrite(PIN_LED, LOW);
}

static bool acquireBus() {
  if (busOwned) return true;

  // Keep shift registers tri-stated until Z80 grants the bus
  digitalWrite(PIN_OE, HIGH);

  // Pull BUSRQ# LOW to request Z80 DMA bus grant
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

  // Z80 has tri-stated the bus & MainBoard MMU (U34/U35) is tri-stated!
  // Pre-drive inactive HIGH levels on control strobes before enabling outputs
  digitalWrite(PIN_RD, HIGH);
  digitalWrite(PIN_WR, HIGH);
  digitalWrite(PIN_MREQ, HIGH);
  pinMode(PIN_RD, OUTPUT);
  pinMode(PIN_WR, OUTPUT);
  pinMode(PIN_MREQ, OUTPUT);

  digitalWrite(PIN_A16, LOW);
  pinMode(PIN_A16, OUTPUT);

  // Latch a safe initial value and enable shift register outputs
  latchAddrData(0x00000UL, 0xFF);
  digitalWrite(PIN_OE, LOW);

  busOwned = true;
  digitalWrite(PIN_LED, HIGH);
  return true;
}

static void pulseZ80Reset() {
  releaseBus();
  delay(5);
  // Open-collector style reset: OUTPUT LOW, then back to Hi-Z INPUT
  digitalWrite(PIN_RESET, LOW);
  pinMode(PIN_RESET, OUTPUT);
  delay(100);
  pinMode(PIN_RESET, INPUT);
}

// -----------------------------------------------------------------------------
// SST39SF040 Flash Write & Erase Sequences
// -----------------------------------------------------------------------------
static inline void flashWriteCycle(uint32_t addr, uint8_t data) {
  latchAddrData(addr, data);
  // Assert CE# (via MREQ#) then pulse WE# (via WR#)
  PORTB &= ~_BV(PB3);  // D11 = MREQ# LOW
  PORTB &= ~_BV(PB1);  // D9  = WR#   LOW
  // Hold WE# LOW for ~250 ns (SST39SF040 T_WP min = 40 ns)
  __asm__ __volatile__("nop\n\t nop\n\t nop\n\t nop\n\t");
  PORTB |= _BV(PB1);   // D9  = WR#   HIGH (data latched on rising edge)
  PORTB |= _BV(PB3);   // D11 = MREQ# HIGH
}

static void flashSectorErase(uint32_t sectorAddr) {
  flashWriteCycle(0x5555, 0xAA);
  flashWriteCycle(0x2AAA, 0x55);
  flashWriteCycle(0x5555, 0x80);
  flashWriteCycle(0x5555, 0xAA);
  flashWriteCycle(0x2AAA, 0x55);
  flashWriteCycle(sectorAddr, 0x30);
  delay(30);  // SST39SF040 T_SE max = 25 ms
}

static void flashChipErase() {
  flashWriteCycle(0x5555, 0xAA);
  flashWriteCycle(0x2AAA, 0x55);
  flashWriteCycle(0x5555, 0x80);
  flashWriteCycle(0x5555, 0xAA);
  flashWriteCycle(0x2AAA, 0x55);
  flashWriteCycle(0x5555, 0x10);
  delay(120); // SST39SF040 T_CE max = 100 ms
}

static void flashProgramByte(uint32_t addr, uint8_t data) {
  if (data == 0xFF) return;  // Already erased to 0xFF
  flashWriteCycle(0x5555, 0xAA);
  flashWriteCycle(0x2AAA, 0x55);
  flashWriteCycle(0x5555, 0xA0);
  flashWriteCycle(addr, data);
  delayMicroseconds(35);     // SST39SF040 T_BP max = 20 us
}

// -----------------------------------------------------------------------------
// Serial Helpers
// -----------------------------------------------------------------------------
static bool readExactBytes(uint8_t *dst, uint16_t count, unsigned long timeoutMs) {
  uint16_t got = 0;
  unsigned long start = millis();
  while (got < count) {
    if (Serial.available()) {
      dst[got++] = (uint8_t)Serial.read();
      start = millis();
    } else if (millis() - start > timeoutMs) {
      return false;
    }
  }
  return true;
}

static String readLineBlocking() {
  String s;
  while (true) {
    if (Serial.available()) {
      char c = (char)Serial.read();
      if (c == '\r') continue;
      if (c == '\n') return s;
      if (s.length() < 64) s += c;
    }
  }
}

// -----------------------------------------------------------------------------
// Setup & Command Loop
// -----------------------------------------------------------------------------
void setup() {
  // Immediately ensure shift registers are tri-stated and bus pins are Hi-Z
  pinMode(PIN_OE, OUTPUT);
  digitalWrite(PIN_OE, HIGH);

  pinMode(PIN_SRCLR, OUTPUT);
  digitalWrite(PIN_SRCLR, HIGH);
  pinMode(PIN_SER, OUTPUT);
  digitalWrite(PIN_SER, LOW);
  pinMode(PIN_SRCLK, OUTPUT);
  digitalWrite(PIN_SRCLK, LOW);
  pinMode(PIN_RCLK, OUTPUT);
  digitalWrite(PIN_RCLK, LOW);

  pinMode(PIN_BUSACK, INPUT);
  pinMode(PIN_LED, OUTPUT);
  digitalWrite(PIN_LED, LOW);

  releaseBus();

  Serial.begin(115200);
  Serial.println(F("READY Z80-ROM-PROG-V1"));
}

void loop() {
  String line = readLineBlocking();
  line.trim();
  if (line.length() == 0) return;

  if (line == F("PING")) {
    Serial.println(F("OK Z80-ROM-PROG-V1"));
    return;
  }

  if (line == F("ACQ")) {
    if (acquireBus()) {
      Serial.println(F("OK BUS"));
    } else {
      Serial.println(F("ERR BUSACK_TIMEOUT"));
    }
    return;
  }

  if (line == F("REL")) {
    releaseBus();
    Serial.println(F("OK REL"));
    return;
  }

  if (line == F("RST")) {
    pulseZ80Reset();
    Serial.println(F("OK RST"));
    return;
  }

  if (line == F("EC")) {
    if (!busOwned) {
      Serial.println(F("ERR NO_BUS"));
      return;
    }
    flashChipErase();
    Serial.println(F("OK EC"));
    return;
  }

  if (line.startsWith(F("ES "))) {
    if (!busOwned) {
      Serial.println(F("ERR NO_BUS"));
      return;
    }
    uint32_t addr = strtoul(line.c_str() + 3, nullptr, 16);
    if (addr >= MAX_ADDR) {
      Serial.println(F("ERR RANGE"));
      return;
    }
    flashSectorErase(addr & 0x1F000UL);
    Serial.println(F("OK ES"));
    return;
  }

  if (line.startsWith(F("W "))) {
    if (!busOwned) {
      Serial.println(F("ERR NO_BUS"));
      return;
    }
    char *endPtr = nullptr;
    uint32_t addr = strtoul(line.c_str() + 2, &endPtr, 16);
    uint32_t len  = strtoul(endPtr, nullptr, 16);

    if (len == 0 || len > MAX_CHUNK || addr + len > MAX_ADDR) {
      Serial.println(F("ERR RANGE"));
      return;
    }

    Serial.println(F("RDY"));
    if (!readExactBytes(pageBuf, (uint16_t)len, 3000)) {
      Serial.println(F("ERR TIMEOUT"));
      return;
    }
    uint8_t rxCksum = 0;
    if (!readExactBytes(&rxCksum, 1, 1000)) {
      Serial.println(F("ERR TIMEOUT"));
      return;
    }

    uint8_t calc = 0;
    for (uint16_t i = 0; i < (uint16_t)len; i++) {
      calc ^= pageBuf[i];
    }
    if (calc != rxCksum) {
      Serial.println(F("ERR CKSUM"));
      return;
    }

    for (uint16_t i = 0; i < (uint16_t)len; i++) {
      flashProgramByte(addr + i, pageBuf[i]);
    }
    Serial.println(F("OK W"));
    return;
  }

  Serial.println(F("ERR UNKNOWN_CMD"));
}
