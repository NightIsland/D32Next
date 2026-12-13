/* rom.h - recognising ROM files (docs/investigations/installer-c.md, "Recognising ROM files"): the CRC-32 table, the
   content tests and the zip directory.  Plain C on the jf_* file layer (journal.h); C7 in main.c and the file
   chooser (chooser.c) both use it.  GPLv3. */
#ifndef ROM_H
#define ROM_H
#include <stdint.h>
#include "flow.h"

#define RBAD 0x80       /* added to a ROM kind: a known bad dump (recognised, never used unless confirmed) */

/* the ROM kind (an R_ slot) of a file of this CRC-32 and size by the table; -1 = not in the table.  A known bad
   dump gives its slot | RBAD */
int rom_crc(uint32_t crc, uint32_t size);
/* the kind of an open plain file of 8 or 16 KiB (read from its start; size = its size): the table, then the
   content tests (DK / EX at the start, the reset vector, "COLOR", the Dragon 64's ACIA); -1 = not a ROM */
int rom_scan(int h, uint32_t size);

/* a zip's central directory, one member at a time (only crc and size of each member are read) */
struct zdir { uint32_t pos, crc, size; unsigned n, i; };
/* z for the open zip h of this size: the number of members (0 = not a zip) */
unsigned zip_open(int h, uint32_t size, struct zdir *z);
/* the next member: 1, z->crc and z->size set (its number is z->i - 1); 0 = no more */
int zip_next(int h, struct zdir *z);
#endif
