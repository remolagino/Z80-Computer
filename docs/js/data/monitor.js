/* ==========================================================================
   Z80 Homebrew Computer — Tab 2 Data: Monitor v2 (OS & Shell)
   ========================================================================== */

(function (ns) {
  "use strict";

  ns.data = ns.data || {};

  ns.data.bootSteps = [
    {
      num: "1",
      title: "MMU & Stack Init",
      desc: "Maps ROM Bank 0 (Page 0) and RAM Banks 1..3 (Pages 1..3), activates the 74LS670 MMU, and sets SP = 0xFF00."
    },
    {
      num: "2",
      title: "SIO/2 & CTC Clocks",
      desc: "Configures CTC Ch1/Ch2 for 115,200 bps on SIO ChA (terminal) and ChB (SerialFS), plus CTC Ch3 downcounter."
    },
    {
      num: "3",
      title: "ROM Bank 1 Splash & Fonts",
      desc: "Temporarily maps Flash Bank 1 at 0x8000 to play the MSX2 chrome boot splash + Celesta chord, then loads Text 2 + both fonts."
    },
    {
      num: "4",
      title: "RTC & EEPROM Boot Log",
      desc: "Displays the previous boot timestamp from AT24C32 EEPROM, reads current time from DS3231 RTC, and saves the new boot log."
    },
    {
      num: "5",
      title: "Dual SD Init & Auto-Mount",
      desc: "Parks both SPI MicroSD slots into Idle mode, initializes B:/C: shell paths to '/', and auto-mounts C: if present."
    },
    {
      num: "6",
      title: "Interactive Shell Loop",
      desc: "Presents the C:> prompt on 80x24 Text 2 (and serial) with line editing, unified A:/B:/C: commands, and DOS-style .BIN execution."
    }
  ];

  ns.data.drives = [
    {
      picto: "serial", color: "cyan",
      title: "A: — SerialFS (Host PC)", sub: "SIO ChB @ 115,200 bps",
      desc: "Bridges directly to serialFS.py running on the host PC. Ideal for instant assemble-and-run development cycles without swapping SD cards.",
      tags: ["ls / cd / cat", "run (full size)", "cp A: -> B:/C:"]
    },
    {
      picto: "sdcard", color: "emerald",
      title: "B: & C: — Dual MicroSD", sub: "PIO Port B SPI • FAT16 + LFN",
      desc: "Two independent FAT16 MicroSD slots with Long File Name display, directory navigation, file creation/deletion, and 32 KB program loading.",
      tags: ["FAT16 R/W", "LFN Clean Delete", "Auto-Root on mount"]
    },
    {
      picto: "cartridge", color: "violet",
      title: "In-Circuit Flash Update", sub: "ROM Programmer Cartridge",
      desc: "Monitor v2 occupies Banks 0..1 (32 KB) of the 512 KB SST39SF040 Flash. Reflashing via the Arduino Nano cartridge takes ~5 seconds.",
      tags: ["32,768 B Exact", "78 B Free in B0", "480 KB Flash Free"]
    }
  ];

  ns.data.commands = [
    { cmd: "A: / B: / C:", group: "Drives", desc: "Switch active drive between PC SerialFS (A:) and MicroSD slots (B:, C:). Auto-mounts SD if needed." },
    { cmd: "mount [B|C]", group: "Drives", desc: "Mount or remount an SD card slot and cleanly reset that drive's working directory back to '/'." },
    { cmd: "ls / cd / cwd", group: "Files", desc: "List directories (with LFN support), change directory, or print current working path across A:, B:, and C:." },
    { cmd: "cat / cp / rm", group: "Files", desc: "Print text files, stream-copy files across any drives (A: <-> B: <-> C:), or delete files (including LFN entries)." },
    { cmd: "mkdir / rmdir", group: "Files", desc: "Create subdirectories or remove empty subdirectories on SD drives B: and C:." },
    { cmd: "run <prog> / <prog>", group: "Execution", desc: "Load a binary up to 32 KB into 0x4000..0xBFFF and execute it. Typing a bare name auto-appends .BIN!" },
    { cmd: "load / write", group: "Memory", desc: "Load an SD file (up to 32 KB) to any hex RAM address, or save a RAM range back to an SD file." },
    { cmd: "dump / peek / poke", group: "Memory", desc: "Inspect hex/ASCII memory dumps or read/write individual bytes directly in Z80 memory." },
    { cmd: "clk / setclk", group: "System", desc: "Display or set the battery-backed DS3231 Real-Time Clock date and time." },
    { cmd: "clrscr / echo / help", group: "System", desc: "Clear the 80x24 V9938 Text 2 screen, echo text, or print the built-in command reference." }
  ];

  ns.data.jumpTable = [
    { range: "0x3E00 (+0..+33)", group: "STDIO, VDP & Keyboard", count: "12 calls", desc: "PutC, PutS, PutS_LN, GetC, VDP_Clear_Screen, VDP_Set_VRAM_Address, VDP_Write_Reg, VDP_Set_Blink, LineEdit, Keyboard_GetKey." },
    { range: "0x3E24 (+36..+57)", group: "Serial SIO ChA & ChB", count: "8 calls", desc: "SendChar_A/B, ReceiveChar_A/B, non-blocking RX, PrintString, and SerialFS byte framing." },
    { range: "0x3E3C (+60..+66)", group: "Hardware MMU Paging", count: "3 calls", desc: "MMU_SetPage1, MMU_SetPage2, MMU_SetPage3 — safe bank switching from any user binary." },
    { range: "0x3E45 (+69..+102)", group: "Strings, Hex & 32-bit Math", count: "12 calls", desc: "StringLength, SpaceRemoval, CopyString, HexWord/Byte conversion, MemoryDump, 32-bit DWORD add/sub." },
    { range: "0x3E69 (+105..+159)", group: "SD Card & FAT16 API", count: "19 calls", desc: "FAT_MOUNT, sector R/W, FS_OpenDir, FS_OpenFile, FS_ReadBytes, FS_CreateFile, FS_WriteBytes, FS_DeleteFile, mkdir/rmdir." },
    { range: "0x3EA2 (+162..+180)", group: "DS3231 RTC & AT24C32", count: "7 calls", desc: "RtClock_Init, GetDS3231Data, GetDateTime, SetTime, EEPROM_Init, SequentialRead, BulkWrite." }
  ];
})(window.Z80Doc = window.Z80Doc || {});
