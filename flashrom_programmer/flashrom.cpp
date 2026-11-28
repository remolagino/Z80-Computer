#include "flashrom.h"
#include "hexdump.h"
#include <Arduino.h>  // Toujours inclure pour Serial.print()

const int DELAY = 0;

void flashrom_init() {
  LOW_ADDRESS_DDR = OUTPUT_MODE;   // port set as output - address line A8-A15
  HIGH_ADDRESS_DDR = OUTPUT_MODE;  // port set as output - address line A8-A15
  DATA_DDR = OUTPUT_MODE;          // DATA port set as output

  pinMode(OUTPUT_ENABLE, OUTPUT);
  digitalWrite(OUTPUT_ENABLE, HIGH);
  pinMode(WRITE_ENABLE, OUTPUT);
  digitalWrite(WRITE_ENABLE, HIGH);
  pinMode(ADDR16, OUTPUT);
  pinMode(ADDR17, OUTPUT);
  pinMode(ADDR18, OUTPUT);
  digitalWrite(ADDR16, LOW);
  digitalWrite(ADDR17, LOW);
  digitalWrite(ADDR18, LOW);
}

void softwareId_read() {
  uint16_t seq[] = { 0x5555, 0xAA, 0x2AAA, 0x55, 0x5555, 0x90 };
  Serial.write("Software Id :\n");

  digitalWrite(OUTPUT_ENABLE, HIGH);
  DATA_DDR = OUTPUT_MODE;  // DATA port set as output

  for (int i = 0; i < 3; i = i + 1) {
    LOW_ADDRESS = seq[2 * i] & 0xFF;
    HIGH_ADDRESS = (seq[2 * i] >> 8) & 0xFF;

    delayMicroseconds(DELAY);
    digitalWrite(WRITE_ENABLE, LOW);

    DATA_OUT = seq[2 * i + 1];
    delayMicroseconds(DELAY);
    digitalWrite(WRITE_ENABLE, HIGH);
    delayMicroseconds(DELAY);
  }
  DATA_DDR = INPUT_MODE;  // DATA port set as input

  LOW_ADDRESS = 0x00;
  HIGH_ADDRESS = 0x00;
  digitalWrite(OUTPUT_ENABLE, LOW);
  Serial.write("Manufacturer (0xBF) : ");
  delayMicroseconds(DELAY);

  Serial.println(DATA_IN, HEX);
  delayMicroseconds(DELAY);

  LOW_ADDRESS = 0x01;
  HIGH_ADDRESS = 0x00;
  Serial.write("Device Id (0xB7) : ");
  delayMicroseconds(DELAY);
  Serial.println(DATA_IN, HEX);

  digitalWrite(OUTPUT_ENABLE, HIGH);
}

void softwareId_exit() {
  uint16_t seq[] = { 0x5555, 0xAA, 0x2AAA, 0x55, 0x5555, 0xF0 };

  digitalWrite(OUTPUT_ENABLE, HIGH);
  DATA_DDR = OUTPUT_MODE;  // DATA port set as output

  for (int i = 0; i < 3; i = i + 1) {
    LOW_ADDRESS = seq[2 * i] & 0xFF;
    HIGH_ADDRESS = (seq[2 * i] >> 8) & 0xFF;

    delayMicroseconds(DELAY);
    digitalWrite(WRITE_ENABLE, LOW);

    DATA_OUT = seq[2 * i + 1];
    delayMicroseconds(DELAY);
    digitalWrite(WRITE_ENABLE, HIGH);
    delayMicroseconds(DELAY);
  }

  digitalWrite(WRITE_ENABLE, HIGH);

  Serial.write("\n");
}


void read_data(unsigned long address, uint8_t* buffer, size_t length) {
  digitalWrite(WRITE_ENABLE, HIGH);
  digitalWrite(OUTPUT_ENABLE, LOW);
  DATA_DDR = INPUT_MODE;  // input mode


  for (unsigned long i = 0; i < length; i++) {
    unsigned long idx = address + i;

    LOW_ADDRESS = idx & 0xFF;
    HIGH_ADDRESS = (idx >> 8) & 0xFF;
    digitalWrite(ADDR16, (idx >> 16) & 0x01);
    digitalWrite(ADDR17, (idx >> 17) & 0x01);
    digitalWrite(ADDR18, (idx >> 18) & 0x01);
    buffer[i] = DATA_IN;
  }

  digitalWrite(OUTPUT_ENABLE, HIGH);
  digitalWrite(ADDR16, LOW);
  digitalWrite(ADDR17, LOW);
  digitalWrite(ADDR18, LOW);
}


void write_data(unsigned long address, uint8_t* buffer, size_t length) {
  for (size_t i = 0; i < length; i++) {
    write_initSeq();
    unsigned long idx = address + i;
    LOW_ADDRESS = idx & 0xFF;
    HIGH_ADDRESS = (idx >> 8) & 0xFF;
    digitalWrite(ADDR16, (idx >> 16) & 0x01);
    digitalWrite(ADDR17, (idx >> 17) & 0x01);
    digitalWrite(ADDR18, (idx >> 18) & 0x01);

    DATA_OUT = buffer[i];
    digitalWrite(WRITE_ENABLE, LOW);
    delayMicroseconds(DELAY);
    digitalWrite(WRITE_ENABLE, HIGH);
    delayMicroseconds(25);  // SST39SF040 T_BP max = 20us
  }

  digitalWrite(ADDR16, LOW);
  digitalWrite(ADDR17, LOW);
  digitalWrite(ADDR18, LOW);
}

void write_byte(unsigned long address, uint8_t val) {
  write_initSeq();
  LOW_ADDRESS = address & 0xFF;
  HIGH_ADDRESS = (address >> 8) & 0xFF;
  digitalWrite(ADDR16, (address >> 16) & 0x01);
  digitalWrite(ADDR17, (address >> 17) & 0x01);
  digitalWrite(ADDR18, (address >> 18) & 0x01);
  DATA_OUT = val;
  digitalWrite(WRITE_ENABLE, LOW);
  delayMicroseconds(DELAY);
  digitalWrite(WRITE_ENABLE, HIGH);
  delayMicroseconds(25);  // SST39SF040 T_BP max = 20us

  //reset the high addresses
  digitalWrite(ADDR16, LOW);
  digitalWrite(ADDR17, LOW);
  digitalWrite(ADDR18, LOW);
}


void write_initSeq() {
  //Initialisation
  uint16_t seq[] = { 0x5555, 0xAA, 0x2AAA, 0x55, 0x5555, 0xA0 };
  digitalWrite(OUTPUT_ENABLE, HIGH);
  DATA_DDR = OUTPUT_MODE;  // DATA port set as output

  for (int i = 0; i < 3; i = i + 1) {
    LOW_ADDRESS = seq[2 * i] & 0xFF;
    HIGH_ADDRESS = (seq[2 * i] >> 8) & 0xFF;
    delayMicroseconds(DELAY);
    digitalWrite(WRITE_ENABLE, LOW);

    DATA_OUT = seq[2 * i + 1];
    delayMicroseconds(DELAY);
    digitalWrite(WRITE_ENABLE, HIGH);
    delayMicroseconds(DELAY);
  }
}

void erase_chip() {
 
  uint16_t seq[] = { 0x5555, 0xAA, 0x2AAA, 0x55, 0x5555, 0x80, 0x5555, 0xAA, 0x2AAA, 0x55, 0x5555, 0x10 };
  digitalWrite(OUTPUT_ENABLE, HIGH);
  DATA_DDR = OUTPUT_MODE;  // DATA port set as output

  for (int i = 0; i < 6; i = i + 1) {
    LOW_ADDRESS = seq[2 * i] & 0xFF;
    HIGH_ADDRESS = (seq[2 * i] >> 8) & 0xFF;
    delayMicroseconds(DELAY);
    digitalWrite(WRITE_ENABLE, LOW);

    DATA_OUT = seq[2 * i + 1];
    delayMicroseconds(DELAY);
    digitalWrite(WRITE_ENABLE, HIGH);
    delayMicroseconds(DELAY);
  }
  delay(100);  // SST39SF040 T_CE max = 100ms
}

void erase_sector(uint8_t sector) {

  uint16_t seq[] = { 0x5555, 0xAA, 0x2AAA, 0x55, 0x5555, 0x80, 0x5555, 0xAA, 0x2AAA, 0x55 };
  unsigned long sAddr = ((unsigned long)sector) << 12;  // 4 KB sectors on A12..A18

  digitalWrite(OUTPUT_ENABLE, HIGH);
  DATA_DDR = OUTPUT_MODE;  // DATA port set as output

  for (int i = 0; i < 5; i = i + 1) {
    LOW_ADDRESS = seq[2 * i] & 0xFF;
    HIGH_ADDRESS = (seq[2 * i] >> 8) & 0xFF;
    delayMicroseconds(DELAY);
    digitalWrite(WRITE_ENABLE, LOW);

    DATA_OUT = seq[2 * i + 1];
    delayMicroseconds(DELAY);
    digitalWrite(WRITE_ENABLE, HIGH);
    delayMicroseconds(DELAY);
  }

  // 6th cycle: sector address (A12..A18) + 0x30
  LOW_ADDRESS = sAddr & 0xFF;
  HIGH_ADDRESS = (sAddr >> 8) & 0xFF;
  digitalWrite(ADDR16, (sAddr >> 16) & 0x01);
  digitalWrite(ADDR17, (sAddr >> 17) & 0x01);
  digitalWrite(ADDR18, (sAddr >> 18) & 0x01);
  digitalWrite(WRITE_ENABLE, LOW);
  DATA_OUT = 0x30;
  delayMicroseconds(DELAY);
  digitalWrite(WRITE_ENABLE, HIGH);

  digitalWrite(ADDR16, LOW);
  digitalWrite(ADDR17, LOW);
  digitalWrite(ADDR18, LOW);
  delay(25);  // SST39SF040 T_SE max = 25ms
}
