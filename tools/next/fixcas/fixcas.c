// fixcas.c - FIXCAS.DOT, the D32Next tape fixer as a NextZXOS dot command (GPLv3,
// Claude Opus and Ian Wellock).  Build: tools/next/fixcas/build.sh (z88dk).
//
//   .fixcas FILE.CAS     fix that file
//   FIXCAS.DOT           opened from the Browser: choose a .CAS in its file picker
//                        (browser.cfg runs .DOT files and then returns to the Browser)
//
// Writes NAME-fix.cas next to the original, which is kept: every leader of fewer
// than 256 sync bytes ($55) before a block grows to 256 (a real CSAVE writes ~233;
// many archived .CAS files have 128, which runs out while the ROM starts the
// motor), and a $55 goes after the last block if the file ends there (the ROM
// needs one more edge to read the last bit).  Blocks ($3C, type, length, data,
// checksum) are copied byte for byte; the 2-byte gaps between blocks stay.  The
// same rule as the earlier FIXCAS.BAS (tested on a KS3, 30 Nov).
#include <arch/zxn/esxdos.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <strings.h>

#define MAXFIX 200

static unsigned char buf[512];
static uint32_t fixpos[MAXFIX];
static unsigned char fixcnt[MAXFIX];
static char sfn[16], lfn[262], out[270];
static unsigned char types[] = { 4, 'C', 'A', 'S', ':', 0xff };

int main(int argc, char **argv)
{
    char *name = argc > 1 ? argv[argc - 1] : 0;         // from the Browser the argument is our own path (../FIXCAS.DOT)
    if (name && strlen(name) > 3 && !strcasecmp(name + strlen(name) - 4, ".dot")) name = 0;
    unsigned char brw = !name;                         // browser.cfg's DOT entry waits for a key after us
    if (brw) {
        if (esx_ide_browser(ESX_BROWSERCAP_NONE, types, "D32Next tape fixer: choose a .CAS\rENTER fixes it, SPACE cancels", sfn, lfn)) return 0;
        name = lfn[0] ? lfn : sfn;
    }
    putchar(12);                                        // clear the screen: the console prints from the top
    printf("D32Next tape fixer\n\n");
    unsigned char h = esx_f_open(name, ESX_MODE_OPEN_EXIST | ESX_MODE_R);
    if (errno) { printf("Cannot open %s\n", name); goto done; }

    // scan: rn = $55 bytes in a row, skip = block bytes still to pass over
    uint32_t x = 0;
    unsigned int nfix = 0, rn = 0, skip = 0, n, i;
    unsigned char st = 0, last = 0, cut = 0, any = 0;   // st 1: next is the type, 2: the length
    while ((n = esx_f_read(h, buf, sizeof buf)) > 0) {
        for (i = 0; i < n; i++, x++) {
            unsigned char b = buf[i];
            last = b;
            if (skip) { skip--; continue; }
            if (st == 1) { st = 2; continue; }
            if (st == 2) { st = 0; skip = b + 1; continue; }      // data + checksum
            if (b == 0x55) { rn++; any = 1; continue; }
            if (b == 0x3c && rn) {
                if (rn >= 8 && rn < 256 && nfix < MAXFIX) { fixpos[nfix] = x; fixcnt[nfix++] = 256 - rn; }
                st = 1;
            }
            rn = 0;
        }
    }
    cut = skip || st;
    if (!any) { esx_f_close(h); printf("Not a tape image (no $55 bytes)\n"); goto done; }
    unsigned char z = last != 0x55 && !cut;
    if (cut) printf("(the last block is cut short)\n");
    if (!nfix && !z) { esx_f_close(h); printf("Nothing to fix: %s\nshould load as it is.\n", name); goto done; }
    printf("Leaders to lengthen: %u\nEnd byte to add: %s\n", nfix, z ? "yes" : "no");

    // NAME-fix.cas beside the original
    strcpy(out, name);
    char *dot = strrchr(out, '.'), *sl = strrchr(out, '/');
    if (dot && (!sl || dot > sl)) *dot = 0;
    strcat(out, "-fix.cas");
    unsigned char o = esx_f_open(out, ESX_MODE_OPEN_CREAT_TRUNC | ESX_MODE_W);
    if (errno) { esx_f_close(h); printf("Cannot create %s\n", out); goto done; }

    // copy, padding before each fix point
    esx_f_seek(h, 0, ESX_SEEK_SET);
    unsigned int f = 0;
    x = 0;
    while ((n = esx_f_read(h, buf, sizeof buf)) > 0) {
        i = 0;
        while (i < n) {
            unsigned int m = n - i;
            if (f < nfix && fixpos[f] - x < m) m = fixpos[f] - x;
            if (m && esx_f_write(o, buf + i, m) != m) goto werr;
            i += m; x += m;
            if (f < nfix && fixpos[f] == x) {
                static unsigned char pad[256];
                memset(pad, 0x55, fixcnt[f]);
                if (esx_f_write(o, pad, fixcnt[f]) != fixcnt[f]) goto werr;
                f++;
            }
        }
    }
    if (z) { buf[0] = 0x55; if (esx_f_write(o, buf, 1) != 1) goto werr; }
    esx_f_close(o); esx_f_close(h);
    printf("Written: %s\nLoad it with the media menu's\nTape row, as the original.\n", out);
    goto done;
werr:
    esx_f_close(o); esx_f_close(h);
    printf("Write failed: %s\n", out);
done:
    if (brw) printf("\nPress a key for the Browser.\n");
    return 0;
}
