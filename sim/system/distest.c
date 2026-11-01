// distest.c - fw/dis6809.c against XRoar's own disassembly (sim/system make
// dbgstep, D32Next M11): reads `xroar -trace` lines on stdin
// ("pppp| bytes MNEM operand  cc=..": mc6809_trace.c) and disassembles the
// same bytes; text and length must match.  Vector lines are skipped.
#include "../../fw/dis6809.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(void)
{
    char l[512], t[DIS_MAX];
    long n = 0, bad = 0;
    while (fgets(l, sizeof l, stdin)) {
        unsigned pc;
        char hb[64];
        uint8_t b[16] = { 0 };
        if (sscanf(l, "%4x| %63s", &pc, hb) != 2 || l[4] != '|' || strchr(l, '['))
            continue;
        int nb = strlen(hb) / 2;
        for (int i = 0; i < nb && i < 16; i++) sscanf(hb + 2 * i, "%2hhx", &b[i]);
        char *x = l + 6 + strlen(hb), *e = strstr(x, "  cc=");
        if (!e) continue;
        while (*x == ' ') x++;
        while (e > x && e[-1] == ' ') e--;
        *e = 0;
        int len = dis6809(pc, b, t) & 0xff;
        for (char *p = t + strlen(t); p > t && p[-1] == ' '; ) *--p = 0;
        n++;
        if (len != nb || strcmp(t, x)) {
            if (bad++ < 20) printf("distest: %04x %s: XRoar \"%s\" (%d bytes), dis6809 \"%s\" (%d)\n", pc, hb, x, nb, t, len);
        }
    }
    printf("distest: %ld instructions, %ld differ\n", n, bad);
    return bad || !n;
}
