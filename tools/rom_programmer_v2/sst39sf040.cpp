// =============================================================================
// sst39sf040.cpp - SST39SF040 (512 KB) Flash Read, ID, Erase & Program Driver
// =============================================================================

#include "sst39sf040.h"
#include "bus_io.h"

static inline void flashWriteCycle(uint32_t addr, uint8_t data) {
  busSetAddress(addr);
  busDataOutput(data);
  strobeMreqLow();
  strobeWrLow();
  // Hold WE# LOW >= 250 ns (SST39SF040 T_WP min = 40 ns)
  __asm__ __volatile__("nop\n\t nop\n\t nop\n\t nop\n\t");
  strobeWrHigh();
  strobeMreqHigh();
  busDataInput();
}

uint8_t flashReadByte(uint32_t addr) {
  busDataInput();
  busSetAddress(addr);
  strobeMreqLow();
  strobeRdLow();
  // Wait >= 250 ns for SST39SF040 T_ACC (70 ns max) + bus settle
  __asm__ __volatile__("nop\n\t nop\n\t nop\n\t nop\n\t");
  uint8_t val = busDataRead();
  strobeRdHigh();
  strobeMreqHigh();
  return val;
}

void flashReadId(uint8_t &mfgId, uint8_t &devId) {
  // Software ID Entry
  flashWriteCycle(0x5555, 0xAA);
  flashWriteCycle(0x2AAA, 0x55);
  flashWriteCycle(0x5555, 0x90);
  delayMicroseconds(1);

  mfgId = flashReadByte(0x0000);  // Expected: 0xBF (SST / Microchip)
  devId = flashReadByte(0x0001);  // Expected: 0xB7 (SST39SF040 512 KB)

  // Software ID Exit
  flashWriteCycle(0x5555, 0xAA);
  flashWriteCycle(0x2AAA, 0x55);
  flashWriteCycle(0x5555, 0xF0);
  delayMicroseconds(1);
}

void flashSectorErase(uint32_t sectorAddr) {
  flashWriteCycle(0x5555, 0xAA);
  flashWriteCycle(0x2AAA, 0x55);
  flashWriteCycle(0x5555, 0x80);
  flashWriteCycle(0x5555, 0xAA);
  flashWriteCycle(0x2AAA, 0x55);
  flashWriteCycle(sectorAddr, 0x30);
  delay(30);  // SST39SF040 T_SE max = 25 ms
}

void flashChipErase() {
  flashWriteCycle(0x5555, 0xAA);
  flashWriteCycle(0x2AAA, 0x55);
  flashWriteCycle(0x5555, 0x80);
  flashWriteCycle(0x5555, 0xAA);
  flashWriteCycle(0x2AAA, 0x55);
  flashWriteCycle(0x5555, 0x10);
  delay(120); // SST39SF040 T_CE max = 100 ms
}

void flashProgramByte(uint32_t addr, uint8_t data) {
  if (data == 0xFF) return;  // Already erased to 0xFF
  flashWriteCycle(0x5555, 0xAA);
  flashWriteCycle(0x2AAA, 0x55);
  flashWriteCycle(0x5555, 0xA0);
  flashWriteCycle(addr, data);
  delayMicroseconds(30);     // SST39SF040 T_BP max = 20 us
}
