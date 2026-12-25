// =============================================================================
// rom_programmer_v2.ino - Z80 MainBoard v2 In-Circuit SST39SF040 Flasher (v2)
// Hardware: ROM Programmer Cartridge v2_1 (Arduino Nano + 3x 74HC595 + 1N5819)
// Capabilities: Full 512 KB (A0..A18), Bidirectional Read/Verify, Chip ID
//
// Serial Protocol @ 115200 baud (newline-terminated ASCII commands):
//   PING            -> OK Z80-ROM-PROG-V2
//   ACQ             -> OK BUS | ERR TIMEOUT
//   REL             -> OK REL
//   RST             -> OK RST
//   ID              -> OK ID <MM> <DD>   (e.g. OK ID BF B7)
//   ES <hex_addr>   -> OK ES             (4 KB sector erase)
//   EC              -> OK EC             (full chip erase)
//   W <addr> <len>  -> RDY, then <len> raw bytes + 1 XOR checksum -> OK W
//   R <addr> <len>  -> OK R, then <len> raw bytes + 1 XOR checksum
// =============================================================================

#include <Arduino.h>
#include "pins_v2.h"
#include "bus_io.h"
#include "sst39sf040.h"

static uint8_t pageBuf[MAX_CHUNK_SIZE];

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

static void handleWriteCmd(const String &cmd) {
  if (!busIsOwned()) { Serial.println(F("ERR NOBUS")); return; }
  int sp = cmd.indexOf(' ', 2);
  if (sp < 0) { Serial.println(F("ERR ARGS")); return; }

  uint32_t addr = strtoul(cmd.substring(2, sp).c_str(), nullptr, 16);
  uint16_t len  = (uint16_t)strtoul(cmd.substring(sp + 1).c_str(), nullptr, 16);
  if (len == 0 || len > MAX_CHUNK_SIZE || (addr + len) > FLASH_MAX_ADDR) {
    Serial.println(F("ERR RANGE"));
    return;
  }

  Serial.println(F("RDY"));
  if (!readExactBytes(pageBuf, len, 3000)) { Serial.println(F("ERR RXTO")); return; }
  uint8_t rxCksum = 0;
  if (!readExactBytes(&rxCksum, 1, 1000)) { Serial.println(F("ERR RXTO")); return; }

  uint8_t calc = 0;
  for (uint16_t i = 0; i < len; i++) calc ^= pageBuf[i];
  if (calc != rxCksum) { Serial.println(F("ERR CKSUM")); return; }

  for (uint16_t i = 0; i < len; i++) {
    flashProgramByte(addr + i, pageBuf[i]);
  }
  Serial.println(F("OK W"));
}

static void handleReadCmd(const String &cmd) {
  if (!busIsOwned()) { Serial.println(F("ERR NOBUS")); return; }
  int sp = cmd.indexOf(' ', 2);
  if (sp < 0) { Serial.println(F("ERR ARGS")); return; }

  uint32_t addr = strtoul(cmd.substring(2, sp).c_str(), nullptr, 16);
  uint16_t len  = (uint16_t)strtoul(cmd.substring(sp + 1).c_str(), nullptr, 16);
  if (len == 0 || len > MAX_CHUNK_SIZE || (addr + len) > FLASH_MAX_ADDR) {
    Serial.println(F("ERR RANGE"));
    return;
  }

  uint8_t cksum = 0;
  for (uint16_t i = 0; i < len; i++) {
    uint8_t b = flashReadByte(addr + i);
    pageBuf[i] = b;
    cksum ^= b;
  }

  Serial.println(F("OK R"));
  Serial.write(pageBuf, len);
  Serial.write(cksum);
}

static void handleIdCmd() {
  if (!busIsOwned()) { Serial.println(F("ERR NOBUS")); return; }
  uint8_t mfg = 0, dev = 0;
  flashReadId(mfg, dev);
  char buf[24];
  snprintf(buf, sizeof(buf), "OK ID %02X %02X", mfg, dev);
  Serial.println(buf);
}

void setup() {
  busInit();
  Serial.begin(115200);
  Serial.println(F("READY Z80-ROM-PROG-V2"));
}

void loop() {
  String cmd = readLineBlocking();
  cmd.trim();
  if (cmd.length() == 0) return;

  if (cmd == F("PING")) {
    Serial.println(F("OK Z80-ROM-PROG-V2"));
  } else if (cmd == F("ACQ")) {
    Serial.println(busAcquire() ? F("OK BUS") : F("ERR TIMEOUT"));
  } else if (cmd == F("REL")) {
    busRelease();
    Serial.println(F("OK REL"));
  } else if (cmd == F("RST")) {
    busPulseZ80Reset();
    Serial.println(F("OK RST"));
  } else if (cmd == F("ID")) {
    handleIdCmd();
  } else if (cmd == F("EC")) {
    if (!busIsOwned()) { Serial.println(F("ERR NOBUS")); return; }
    flashChipErase();
    Serial.println(F("OK EC"));
  } else if (cmd.startsWith(F("ES "))) {
    if (!busIsOwned()) { Serial.println(F("ERR NOBUS")); return; }
    uint32_t addr = strtoul(cmd.substring(3).c_str(), nullptr, 16);
    if (addr >= FLASH_MAX_ADDR) { Serial.println(F("ERR RANGE")); return; }
    flashSectorErase(addr);
    Serial.println(F("OK ES"));
  } else if (cmd.startsWith(F("W "))) {
    handleWriteCmd(cmd);
  } else if (cmd.startsWith(F("R "))) {
    handleReadCmd(cmd);
  } else {
    Serial.println(F("ERR CMD"));
  }
}
