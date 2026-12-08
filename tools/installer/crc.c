/* crc.c - table-driven CRC-32, plain C (INSTALL.NEX and the host test). GPLv3. */
#include "crc.h"

static uint32_t tab[256];

uint32_t crc32_update(uint32_t crc, const unsigned char *p, unsigned n)
{
    unsigned i, k;
    uint32_t c;

    if (!tab[1]) for (i = 0; i < 256; i++) {
        for (c = i, k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320UL ^ (c >> 1) : c >> 1;
        tab[i] = c;
    }
    c = ~crc;
    while (n--) c = tab[(unsigned char)c ^ *p++] ^ (c >> 8);
    return ~c;
}
