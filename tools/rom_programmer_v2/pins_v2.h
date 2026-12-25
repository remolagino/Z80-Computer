// =============================================================================
// pins_v2.h - Hardware Pinout & Constants for Z80 ROM Programmer Cartridge v2
// Verified against EasyEDA schematic: ROM Programmer_v2_1 (2026-12-05)
//
// Hardware Summary:
//   - Bidirectional Data Bus on D2..D9 (reverse bit order: D2=DATA7 .. D9=DATA0)
//   - 3x SN74HC595 Shift Register Chain (SER -> U1 -> U2 -> U3, SRCLR# = VCC):
//       U1 QA..QH = ADDR0..ADDR7
//       U2 QA..QF = ADDR8..ADDR13, QG = E_ADDR14, QH = E_ADDR15
//       U3 QA..QC = E_ADDR16..E_ADDR18, QD = IORQ# (1 = inactive HIGH)
//   - Full 512 KB SST39SF040 Flash address range (0x00000 - 0x7FFFF)
//   - D1 (1N5819 Schottky) on U5 pin 2 for safe diode-OR VCC isolation
// =============================================================================

#pragma once
#include <Arduino.h>

// Bidirectional Data Bus (D2..D9 = DATA7..DATA0)
static constexpr uint8_t PIN_DATA7   = 2;   // PD2
static constexpr uint8_t PIN_DATA6   = 3;   // PD3
static constexpr uint8_t PIN_DATA5   = 4;   // PD4
static constexpr uint8_t PIN_DATA4   = 5;   // PD5
static constexpr uint8_t PIN_DATA3   = 6;   // PD6
static constexpr uint8_t PIN_DATA2   = 7;   // PD7
static constexpr uint8_t PIN_DATA1   = 8;   // PB0
static constexpr uint8_t PIN_DATA0   = 9;   // PB1

// Z80 Bus Control Strobes (Active LOW, 10k pull-ups R2/R3/R4 on PCB)
static constexpr uint8_t PIN_MREQ    = 10;  // PB2
static constexpr uint8_t PIN_WR      = 11;  // PB3
static constexpr uint8_t PIN_RD      = 12;  // PB4

// 74HC595 Address Shift Register Control
static constexpr uint8_t PIN_SRCLK   = 13;  // PB5
static constexpr uint8_t PIN_RCLK    = A0;  // PC0
static constexpr uint8_t PIN_SER     = A1;  // PC1
static constexpr uint8_t PIN_OE      = A2;  // PC2 (Active LOW; also drives LED2)

// Z80 DMA Handshake & Open-Collector Reset
static constexpr uint8_t PIN_RESET   = A3;  // PC3 (NEVER drive HIGH! OUTPUT LOW or INPUT)
static constexpr uint8_t PIN_BUSRQ   = A4;  // PC4 (Active LOW; INPUT when idle)
static constexpr uint8_t PIN_BUSACK  = A5;  // PC5 (Input, Active LOW from Z80)

// SST39SF040 Capacity & Protocol Limits
static constexpr uint32_t FLASH_MAX_ADDR = 0x80000UL;  // 512 KB (A0..A18)
static constexpr uint16_t MAX_CHUNK_SIZE = 256;

// U3 bit 3 = IORQ# (must stay HIGH during memory/Flash cycles)
static constexpr uint8_t U3_IORQ_INACTIVE = 0x08;
