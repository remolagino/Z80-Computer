#ifndef FLASHROM_H
#define FLASHROM_H

#include <Arduino.h>


#define LOW_ADDRESS PORTF
#define LOW_ADDRESS_DDR DDRF
#define HIGH_ADDRESS PORTK
#define HIGH_ADDRESS_DDR DDRK
#define DATA_OUT PORTA
#define DATA_IN PINA
#define DATA_DDR DDRA
#define OUTPUT_ENABLE 3
#define WRITE_ENABLE 4
#define ADDR16 5
#define ADDR17 6
#define ADDR18 7
#define OUTPUT_MODE 0xFF
#define INPUT_MODE 0x00

void flashrom_init();

void softwareId_read();

void softwareId_exit();

void read_data(unsigned long, uint8_t*, size_t);

void write_data(unsigned long, uint8_t*, size_t);
void write_byte(unsigned long, uint8_t);

void write_initSeq();

void erase_chip();

void erase_sector(uint8_t);

#endif