#include "hexdump.h"
#include "flashrom.h"

uint8_t buffer[0x100];
char stringbuffer[] = "Manger des pommes, elles vont vous ravir le ventre et les jambes !";

void setup() {

  flashrom_init();

  Serial.begin(115200);

  for (int i = 0; i < 30; i++) {
    Serial.write("\n");
  }

  Serial.write("-- FLASH ROM PROGRAMMING UTILITY --\n");  //send the string "hello" and return the length of the string.
  Serial.println("");
  listCommand();
}

void loop() {
  unsigned long addr = 0;
  if (Serial.available() > 0) {
    // read the incoming byte:
    uint8_t incomingByte = Serial.read();
    // Serial.write(incomingByte);
    switch (incomingByte) {
      case 'r':
        addr = getNumber();
        Serial.write("\nRead Data - Address : ");
        Serial.println(addr, HEX);
        read_data(addr, buffer, sizeof(buffer));
        hexDump(addr, buffer, sizeof(buffer));
        break;

      case 'b':  //send binary data on the rom to serial
        addr = getNumber();
        for (unsigned long i = 0; i < addr; i = i + sizeof(buffer)) {
          read_data(i, buffer, sizeof(buffer));
          Serial.write(buffer, sizeof(buffer));
        }
        break;


      case 'w':
        addr = getNumber();
        Serial.write("\nWrite Data - Address : ");
        Serial.println(addr, HEX);
        stringTobytes(stringbuffer, buffer, sizeof(stringbuffer));
        write_data(addr, buffer, sizeof(stringbuffer));
        break;

      case 'e':  // Enter key
        Serial.write("\nErase Full Rom\n");
        erase_chip();
        break;

      case 's':  // Enter key
        addr = getNumber();
        Serial.write("\nErase Sector # ");
        Serial.println(addr, DEC);

        erase_sector(addr);
        break;

      case 'd':  // Enter key
        softwareId_read();
        softwareId_exit();
        break;

      case 'h':  // Enter key
        listCommand();
        break;

      case 'a':  // Enter key
        Serial.println("\nEnter an number for decoding :");
        addr = getNumber();
        Serial.print("Number in HEX : ");
        Serial.print(addr, HEX);
        Serial.print(" - Number in DEC : ");
        Serial.println(addr, DEC);
        break;

      case 't':
        unsigned long fileLength = getNumber();
        size_t BUFFER_SIZE = 128;
        Serial.write("\nWrite Data from File - File Length : ");
        Serial.println(fileLength, DEC);
        uint8_t writebuffer[BUFFER_SIZE];
        unsigned long addr = 0;
        Serial.println("Received data :");
        while (addr < fileLength) {
          size_t toRead = (fileLength - addr < BUFFER_SIZE) ? (size_t)(fileLength - addr) : BUFFER_SIZE;
          size_t length = Serial.readBytes(writebuffer, toRead);
          if (length == 0) {
            Serial.println("\nSerial Timeout!");
            break;
          }
          write_data(addr, writebuffer, length);
          addr += length;
          Serial.write('.');
        }
        Serial.println("\nFile Download completed\n");
        break;

      case 0x0D:             // Carriage Return
        Serial.println("");  // statements Do nothing
        break;

      case 0x0A:             // New Line
        Serial.println("");  // statements Do nothing
        break;

      default:
        Serial.print("Unknown Command : ");
        Serial.println(incomingByte, HEX);
        break;
    }
  }
}

void listCommand() {
  Serial.write("\n----------------------------------------\n");
  Serial.write("List of Commands :\n");
  Serial.write("  -r : read the ROM\n");
  Serial.write("  -w : write the ROM\n");
  Serial.write("  -t : Write Data from the terminal\n");
  Serial.write("  -e : erase the ROM\n");
  Serial.write("  -s : erase sector N\n");
  Serial.write("  -d : Device Manufacturer and ID\n");
  Serial.write("  -a : Read number\n");
  Serial.write("  -b : send binary content of the ROM to the serial line\n");
  Serial.write("  -h : List of commands\n\n");
}

unsigned long getNumber() {

  String input = Serial.readStringUntil('\n');  // Lire toute la ligne jusqu'à un retour à la ligne
  input.trim();                                 // Enlever les espaces ou caractères inutiles au début et à la fin

  // Convertir la chaîne en un entier en base 16 (hexadécimal)
  char *endptr;
  unsigned long number = strtol(input.c_str(), &endptr, 16);

  return number;
}
