// asmtest.c - fw/dis6809.c asm6809 round trip (sim/system make dbgstep, dbg.sh
// "asm"; M11 phase 2).  Every opcode of the three pages in every addressing
// mode it has (all 256 postbytes of the indexed, register and stack modes):
// text = dis6809(bytes), asm6809(text) must disassemble to the same text,
// and give the same bytes for the canonical encodings of the documented
// opcodes (not: XRoar's undocumented aliases, the PC-relative and [addr]
// postbytes with the register bits set).  The lines with an operand that
// cannot be written ('*': illegal postbytes, TFR codes) are skipped.  The
// canonical lines also go to DIR/cN.asm (size forced with < and >, as lwasm
// wants it) with our bytes in DIR/cN.bin, which dbg.sh assembles with lwasm
// (if installed) and compares.  Plus a few hand-written lines.
//   asmtest DIR
#include <stdio.h>
#include <stdlib.h>
#include "../../fw/dis6809.c"

static int sym(const char *s, int n, uint32_t *v)
{
    if (n == 3 && !strncmp(s, "FOO", 3)) { *v = 0x1234; return 1; }
    return 0;
}

static FILE *fa, *fb;
static int chunk, fails, lines, same, lw;
static uint16_t pc = 0x1000;

static void one(const uint8_t *b, int canon)
{
    char t[DIS_MAX], t2[DIS_MAX], fl[64];
    uint8_t o[ASM_MAX], bb[8];
    const char *err;
    int n = dis6809(pc, b, t) & 0xff;
    if (t[0] == '*' || strchr(t + 6, '*')) return;
    lines++;
    int m = asm6809(pc, t, o, sym, &err);
    for (int i = 0; i < 8; i++) bb[i] = i < m ? o[i] : 0;
    if (m > 0) dis6809(pc, bb, t2);
    if (m <= 0 || strcmp(t, t2)) {
        if (fails++ < 20) printf("asm: %04x '%s' -> %d %s '%s'\n", pc, t, m, m < 0 ? err : "", m > 0 ? t2 : "");
        return;
    }
    if (!canon) return;
    if (m != n || memcmp(o, b, n)) {
        if (fails++ < 20) printf("asm: %04x '%s' bytes differ\n", pc, t);
        return;
    }
    same++;
    // lwasm line: extended addresses and 8/16-bit offsets with their size forced
    unsigned e = dis_op[(b[0] == 0x10 ? 256 : b[0] == 0x11 ? 512 : 0) + b[b[0] == 0x10 || b[0] == 0x11]], ty = e >> 8 & 15;
    int pb = b[(b[0] == 0x10 || b[0] == 0x11) + 1], k = 6;
    if (t[k] == '[') k++;
    snprintf(fl, sizeof fl, "%.*s%s%s", k, t,
             ty == EXTENDED || (ty == INDEXED && pb & 0x80 && (pb & 15) == 9) ? ">" :
             ty == INDEXED && pb & 0x80 && (pb & 15) == 8 ? "<" : "", t + k);
    if (!fa) {
        char f[256];
        snprintf(f, sizeof f, "%s/c%d.asm", getenv("ASMDIR"), chunk);
        fa = fopen(f, "w");
        snprintf(f, sizeof f, "%s/c%d.bin", getenv("ASMDIR"), chunk);
        fb = fopen(f, "wb");
        if (!fa || !fb) { printf("asm: can't write %s\n", f); exit(1); }
        fprintf(fa, " pragma noindex0tonone\n org $%04x\n", pc);
    }
    fprintf(fa, " %s\n", fl);
    fwrite(o, 1, m, fb);
    lw++;
    pc += m;
    if (pc > 0xe000) { fclose(fa); fclose(fb); fa = fb = NULL; chunk++; pc = 0x1000; }
}

int main(int argc, char **argv)
{
    if (argc < 2) { fprintf(stderr, "usage: asmtest DIR\n"); return 2; }
    setenv("ASMDIR", argv[1], 1);
    static const uint8_t v8[] = { 0x00, 0x12, 0x7f, 0x80, 0xff }, v16[][2] = { { 0, 0 }, { 0x12, 0x34 }, { 0x7f, 0xff }, { 0x80, 0x00 }, { 0xff, 0xfd } };
    for (int i = 0; i < 768; i++) {
        unsigned e = dis_op[i], ty = e >> 8 & 15;
        int doc = !(e & 0x1000), p = i >> 8;
        if ((e & 255) == 255) continue;
        uint8_t b[8] = { 0 }, *q = b;
        if (p) *q++ = p == 1 ? 0x10 : 0x11;
        *q++ = i & 255;
        switch (ty) {
        case INHERENT: one(b, doc); break;
        case IMMEDIATE: case DIRECT: case RELATIVE:
            for (int k = 0; k < 5; k++) { q[0] = v8[k]; one(b, doc); }
            break;
        case WORD_IMMEDIATE: case EXTENDED: case LONG_RELATIVE:
            for (int k = 0; k < 5; k++) { q[0] = v16[k][0]; q[1] = v16[k][1]; one(b, doc); }
            break;
        case REGISTER: case STACKS: case STACKU:
            for (int k = ty == REGISTER ? 0 : 1; k < 256; k++) { q[0] = k; one(b, doc); }
            break;
        case INDEXED:
            for (int k = 0; k < 256; k++)
                for (int j = 0; j < 3; j++) {
                    int m = k & 0x8f;
                    if (m == 0x8f) continue;                    // [addr] without the indirect bit (undocumented)
                    q[0] = k; q[1] = j ? 0x80 + j : 0x05; q[2] = j == 2 ? 0xfb : 0x34;
                    one(b, doc && !(k & 0x80 && ((((k & 15) == 12 || (k & 15) == 13 || (k & 15) == 15) && k & 0x60) || (k & 0x9d) == 0x90)));   // [,R+] [,-R]: illegal
                    if (!(k & 0x80) || ((k & 15) != 8 && (k & 15) != 9 && (k & 15) != 12 && (k & 15) != 13)) break;
                }
            break;
        }
    }
    if (fa) { fclose(fa); fclose(fb); chunk++; }
    // hand-written lines: text, pc, expected bytes
    static const struct { const char *s; uint16_t pc; int n; uint8_t b[8]; } h[] = {
        { "fcb 1,2,$ff,-1", 0, 4, { 1, 2, 0xff, 0xff } }, { "FDB $1234,FOO+1", 0, 4, { 0x12, 0x34, 0x12, 0x35 } },
        { "fcc /AB;/ ; comment", 0, 3, { 'A', 'B', ';' } }, { "lda #'A", 0, 2, { 0x86, 0x41 } },
        { "LDD #*", 0x4e20, 3, { 0xcc, 0x4e, 0x20 } }, { "pshs d,x", 0, 2, { 0x34, 0x16 } },
        { "asla", 0, 1, { 0x48 } }, { "LDA [<$05,X]", 0, 3, { 0xa6, 0x98, 0x05 } }, { "LDA <-$05,X", 0, 3, { 0xa6, 0x88, 0xfb } },
        { "LDA 100,X", 0, 3, { 0xa6, 0x88, 100 } }, { "LDA 5,X", 0, 2, { 0xa6, 0x05 } }, { "LDA $0012", 0, 3, { 0xb6, 0, 0x12 } },
        { "jmp FOO", 0, 3, { 0x7e, 0x12, 0x34 } }, { "BRA *", 0x4000, 2, { 0x20, 0xfe } }, { "LDX FOO,PCR", 0x1230, 3, { 0xae, 0x8c, 0x01 } },
        { "LDX [FOO]", 0, 4, { 0xae, 0x9f, 0x12, 0x34 } }, { "tfr a,dp", 0, 2, { 0x1f, 0x8b } }, { "cmpu ,s++", 0, 3, { 0x11, 0xa3, 0xe1 } },
        { "NGC <$10", 0, 2, { 0x02, 0x10 } }, { "   ", 0, 0, { 0 } }, { "; only a comment", 0, 0, { 0 } },
    };
    static const char *const bad[] = { "LDA", "BRA $2000", "FOO", "LDA #256", "LDA ,Z", "TFR A", "PSHS S", "LDA [5,X", "LDA bar" };
    for (unsigned i = 0; i < sizeof h / sizeof h[0]; i++) {
        uint8_t o[ASM_MAX];
        const char *err;
        int m = asm6809(h[i].pc, h[i].s, o, sym, &err);
        if (m != h[i].n || memcmp(o, h[i].b, m > 0 ? m : 0)) { fails++; printf("asm: '%s' -> %d (want %d)\n", h[i].s, m, h[i].n); }
    }
    for (unsigned i = 0; i < sizeof bad / sizeof bad[0]; i++) {
        uint8_t o[ASM_MAX];
        const char *err;
        if (asm6809(0x1000, bad[i], o, sym, &err) >= 0) { fails++; printf("asm: '%s' not rejected\n", bad[i]); }
    }
    printf("asmtest: %d lines round trip, %d with the same bytes (%d for lwasm in %d chunks), %d FAIL\n", lines, same, lw, chunk, fails);
    return fails != 0;
}
