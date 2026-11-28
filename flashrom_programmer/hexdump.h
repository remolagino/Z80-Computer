#ifndef HEXDUMP_H
#define HEXDUMP_H

#include <Arduino.h>

void hexDump(unsigned long, uint8_t*, size_t);

void printHex(unsigned int);

void headerPrintHex(unsigned long);

void stringTobytes(char*, uint8_t*, size_t);

void showAddress(unsigned long);
#endif