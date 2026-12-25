// =============================================================================
// sst39sf040.h - SST39SF040 (512 KB) Flash Read, ID, Erase & Program Driver
// =============================================================================

#pragma once
#include <Arduino.h>

uint8_t flashReadByte(uint32_t addr);
void flashReadId(uint8_t &mfgId, uint8_t &devId);
void flashSectorErase(uint32_t sectorAddr);
void flashChipErase();
void flashProgramByte(uint32_t addr, uint8_t data);
