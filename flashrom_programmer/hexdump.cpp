#include "hexdump.h"
#include <Arduino.h>  // Toujours inclure pour Serial.print()


void hexDump(unsigned long address, uint8_t *buffer, size_t length) {

  address = (address >> 4) << 4;  //we align on a 4bit barrier

  for (size_t i = 0; i < length; i += 16) {  // 16 octets par ligne
    // Afficher l'offset
    headerPrintHex(i + address);
    Serial.print("  ");

    // Afficher les valeurs hexadécimales
    for (size_t j = 0; j < 16; j++) {
      if (i + j < length) {
        printHex(buffer[i + j]);
        Serial.print(" ");
      } else {
        Serial.print("   ");  // Espaces pour aligner
      }
    }

    Serial.print(" ");  // Séparateur entre hex et ASCII

    // Afficher les caractères ASCII
    for (size_t j = 0; j < 16; j++) {
      if (i + j < length) {
        char c = buffer[i + j];
        Serial.print((c >= 32 && c <= 126) ? c : '.');  // Affiche caractère ou "."
                                                        // Serial.print((c >= 32) ? c : '.');  // Affiche caractère ou "."
      }
    }

    Serial.println();
  }
}

// Fonction pour afficher un nombre en hexadécimal avec un certain nombre de chiffres
void printHex(unsigned int num) {
  char hexString[15];  // Assez grand pour 8 chiffres + null terminator
                       //int ret =snprintf(hexString, sizeof(hexString), "%0*X", width, num);
  snprintf(hexString, sizeof(hexString), "%02X", num);
  Serial.print(hexString);
}

void headerPrintHex(unsigned long num) {
  char hexString[15];  // Assez grand pour 8 chiffres + null terminator
                       //int ret =snprintf(hexString, sizeof(hexString), "%0*X", width, num);
  snprintf(hexString, sizeof(hexString), "%08lX", num);
  Serial.print(hexString);
}

void stringTobytes(char *stringbuffer, uint8_t *buffer, size_t size) {
  strncpy((char *)buffer, stringbuffer, size - 1);  // size - 1 pour laisser de la place au '\0'
  buffer[size - 1] = '\0';
}


void showAddress(unsigned long address) {

  uint8_t lowadd = address & 0xFF;
  uint8_t hiadd = (address >> 8) & 0xFF;
  uint8_t add16 = (address >> 16) & 0x01;
  uint8_t add17 = (address >> 17) & 0x01;
  uint8_t add18 = (address >> 18) & 0x01;

  char hexString[30];
  snprintf(hexString, sizeof(hexString), "Address : %08lX", address);
  Serial.println(hexString);
  snprintf(hexString, sizeof(hexString), "A18 : %u - A17 : %u - A16 : %u ", add18, add17, add16);
  Serial.println(hexString);
  snprintf(hexString, sizeof(hexString), "HiAddr : %02X - Low Addr : %02X", hiadd, lowadd);
  Serial.println(hexString);
}
