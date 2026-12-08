/* test_crc.c - prints the CRC-32 of a few buffers (chunked); the Makefile compares with python's zlib. */
#include <stdio.h>
#include "crc.h"

int main(void)
{
    static const unsigned len[] = { 0, 1, 9, 1000, 70000 };
    static unsigned char b[70000];
    unsigned i, j, n;
    uint32_t c;

    for (i = 0; i < sizeof b; i++) b[i] = (unsigned char)(i * 7 + (i >> 8) + 3);
    for (i = 0; i < 5; i++) {
        for (c = 0, j = 0; j < len[i]; j += n) {
            n = len[i] - j > 4097 ? 4097 : len[i] - j;
            c = crc32_update(c, b + j, n);
        }
        printf("%u %08lx\n", len[i], (unsigned long)c);
    }
    return 0;
}
