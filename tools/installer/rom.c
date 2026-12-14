/* rom.c - recognising ROM files (rom.h).  GPLv3. */
#include <string.h>
#include "rom.h"
#include "crc.h"
#include "journal.h"
#include "winmap.h"

/* a variable, not the constant address: sccz80 mis-compiles comparisons of io[i] with a constant pointer */
static unsigned char *io;

#ifdef __Z88DK
#pragma codeseg PAGE_80       /* the work page (winmap.h, WIN_CODE) */
#endif

/* the ROM table (XRoar 1.13.1 src/rom.c checksums, DragonDOS 1.2a from the project's docs): CRC-32, size in
   256-byte units, the R_ index (RBAD: a known bad dump) */
static const struct { uint32_t crc; unsigned char sz, r; } rt[] = {
    { 0xe3879310UL, 0x40, R_D32 }, { 0xff7bf41eUL, 0x40, R_D32 }, { 0x9c7eed69UL, 0x40, R_D32 },
    { 0x84f68bf9UL, 0x40, R_D64A }, { 0xee33ae92UL, 0x40, R_D64A }, { 0x95af0a0aUL, 0x40, R_D64A }, { 0x60a4634cUL, 0x40, R_D64A | RBAD },
    { 0x17893a42UL, 0x40, R_D64B }, { 0x1660ae35UL, 0x40, R_D64B }, { 0x48b985dfUL, 0x40, R_D64B },
    { 0xb44536f6UL, 0x20, R_DDOS }, { 0xd4041f0aUL, 0x20, R_DDOS }, { 0x67bd6e27UL, 0x20, R_DDOS }, { 0x0d1b492cUL, 0x20, R_DDOS },
    { 0x14f4c54aUL, 0x20, R_DDOS }, { 0x16d25658UL, 0x20, R_DDOS }, { 0x6bb0b4bbUL, 0x20, R_DDOS }, { 0xd4d954a0UL, 0x20, R_DDOS },
    { 0x7c6dfca8UL, 0x20, R_DDOS }, { 0x8023c1c8UL, 0x20, R_DDOS }, { 0x460b703aUL, 0x20, R_DDOS }, { 0x8c1d6c45UL, 0x20, R_DDOS },
    { 0x00b50aaaUL, 0x20, R_COLOR }, { 0x6270955aUL, 0x20, R_COLOR }, { 0x54368805UL, 0x20, R_COLOR }, { 0xd8f4d15eUL, 0x20, R_COLOR },
    { 0xd918156eUL, 0x20, R_COLOR }, { 0xd11b1c96UL, 0x20, R_COLOR },
    { 0xe031d076UL, 0x20, R_EXT }, { 0xa82a6254UL, 0x20, R_EXT }, { 0x322a3d58UL, 0x20, R_EXT }, { 0x6111a086UL, 0x20, R_EXT | RBAD },
    { 0xb4f9968eUL, 0x20, R_DISK }, { 0x0b9c5415UL, 0x20, R_DISK },
};

int rom_crc(uint32_t crc, uint32_t size)
{
    unsigned j;

    for (j = 0; j < sizeof rt / sizeof rt[0]; j++)
        if (rt[j].crc == crc && size == (uint32_t)rt[j].sz << 8) return rt[j].r;
    return -1;
}

int rom_scan(int h, uint32_t size)
{
    static uint32_t crc;
    static int n, k, first, color, acia;
    static unsigned x;
    static unsigned char c0, c1, rv, prev;

    io = (unsigned char *)WIN_AT(iobuf);
    crc = 0; first = 1; color = acia = 0; prev = rv = c0 = c1 = 0;
    while ((n = jf_read(h, io, IOBUF)) > 0) {
        crc = crc32_update(crc, io, n);
        if (first) {
            first = 0;
            c0 = io[0]; c1 = io[1];
            for (x = 0; x < 1000; x++) if (!memcmp(io + x, "COLOR", 5)) color = 1;
        }
        rv = io[n - 2];
        if (size == 0x4000) for (x = 0; x < n; x++) { if (prev == 0xFF && io[x] == 6) acia = 1; prev = io[x]; }
    }
    k = rom_crc(crc, size);
    if (k >= 0) return k;
    /* not in the table: what the machines themselves look for */
    if (c0 == 'D' && c1 == 'K') return color ? R_DISK : R_DDOS;
    if (size == 0x4000) return rv < 0x80 ? -1 : rv >= 0xC0 ? R_D64B : acia ? R_D64A : R_D32;
    if (c0 == 'E' && c1 == 'X') return R_EXT;
    return color && rv >= 0xA0 && rv < 0xC0 ? R_COLOR : -1;
}

unsigned zip_open(int h, uint32_t size, struct zdir *z)
{
    io = (unsigned char *)WIN_AT(iobuf);
    z->i = z->n = 0;
    if (size < 22) return 0;
    jf_seek(h, size - 22);
    jf_read(h, io, 22);
    if (io[0] != 'P' || io[1] != 'K' || io[2] != 5 || io[3] != 6) return 0;
    z->n = io[10] | io[11] << 8;
    memcpy(&z->pos, io + 16, 4);
    return z->n;
}

int zip_next(int h, struct zdir *z)
{
    if (z->i >= z->n) return 0;
    io = (unsigned char *)WIN_AT(iobuf);
    jf_seek(h, z->pos);
    jf_read(h, io, 46);
    memcpy(&z->crc, io + 16, 4);
    memcpy(&z->size, io + 24, 4);
    z->pos += 46 + io[28] + (io[30] | io[31] << 8) + (io[32] | io[33] << 8);
    z->i++;
    return 1;
}
