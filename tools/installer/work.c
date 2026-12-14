/* work.c - stage 4, the work: the installer's own unzip (stored + deflate, CRC-32 checked) and the install steps, all in
   page 81 (docs/investigations/installer-c.md, "Memory plan for stage 4").  Plain C on the jf_* file layer (journal.h)
   and the journal; the window ring is win_move (main).  GPLv3. */
#include <string.h>
#include <ctype.h>
#include "work.h"
#include "journal.h"
#include "crc.h"
#include "ui.h"

#ifdef __Z88DK
#pragma codeseg PAGE_81
#pragma constseg PAGE_81
#endif

#define BUF UWP(buf)
#define BUFC ((char *)UW_AT(buf))
#define INB UWP(inb)
#define NM ((char *)UW_AT(nm))
#define P1 ((char *)UW_AT(p1))
#define P2 ((char *)UW_AT(p2))
#define P3 ((char *)UW_AT(p3))
#define ORD (*(struct order *)UW_AT(ord))
#define LC ((unsigned *)UW_AT(lc))
#define LS ((unsigned *)UW_AT(ls))
#define DC ((unsigned *)UW_AT(dc))
#define DS ((unsigned *)UW_AT(ds))
#define LENS UWP(lens)
#define CRC UWV(uint32_t, crc)
#define DONE UWV(uint32_t, done)
#define TOTAL UWV(uint32_t, total)
#define ECRC UWV(uint32_t, ecrc)
#define ESZ UWV(uint32_t, esz)
#define ELHO UWV(uint32_t, elho)
#define CDPOS UWV(uint32_t, cdpos)
#define ENEXT UWV(uint32_t, enext)
#define MSZ UWV(uint32_t, msz)
#define FILL UWV(unsigned, fill)
#define WPOS UWV(unsigned, wpos)
#define INPOS UWV(unsigned, inpos)
#define INCNT UWV(unsigned, incnt)
#define EMETH UWV(unsigned, emeth)
#define NENT UWV(unsigned, nent)
#define LASTPCT UWV(unsigned, lastpct)
#define ZH UWV(int, zh)
#define OH UWV(int, oh)
#define BITBUF UWV(unsigned char, bitbuf)
#define BITCNT UWV(unsigned char, bitcnt)
#define FULL UWV(unsigned char, full)
#define ERR UWV(unsigned char, err)
#define BRK UWV(unsigned char, brk)
#define LN UWV(unsigned char, ln)

#define BUFLIM 766              /* flush at this many bytes: UBUF - 258 (a match) */

static const char *const cn[2] = { "dragon", "coco" };
static const char *const where[3] = { "C:/machines/", "C:/tmp/d32next/old/", "C:/tmp/d32next/new/" };
static const char *const ckey[R_COUNT] = { "rom", "d64rom1", "d64rom2", "dos", "rom", "ext", "dos" };
static const char *const jword[6] = { "", "installed", "updated", "repaired", "updated", "ROM files set up" };
static const unsigned lbase[29] = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 };
static const unsigned char lext[29] = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 };
static const unsigned dbase[30] = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 };
static const unsigned char dext[30] = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 };
static const unsigned char clorder[19] = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 };

static const char *lbl;         /* the label of the line showing a percentage */
static unsigned o;              /* cfg(): the length of the new text in buf */

/* n characters (0: the whole strings) equal, ignoring case */
static int ieq(const char *a, const char *b, unsigned n)
{
    unsigned all = !n;

    while (all || n--) {
        if (tolower((unsigned char)*a) != tolower((unsigned char)*b)) return 0;
        if (!*a) return 1;
        a++; b++;
    }
    return 1;
}

/* the path of name in the core folder (w = 0), old/ (1) or new/ (2); a blank name is the folder itself */
static void pth(char *d, int w, int c, const char *name)
{
    strcpy(d, where[w]);
    strcat(d, cn[c]);
    if (*name) { strcat(d, "/"); strcat(d, name); }
}

/* the label of the running line, with " 62%" at the right edge (pc < 0: none) */
static void show(int pc)
{
    char s[34];
    int n = strlen(lbl);

    memset(s, ' ', 32);
    s[32] = 0;
    memcpy(s, lbl, n);
    if (pc >= 0) {
        n = 31;
        s[n--] = '%';
        do { s[n--] = '0' + pc % 10; pc /= 10; } while (pc);
    }
    ui_status(2 + LN, s);
}

/* BREAK: the question; 1 = the user said Yes (the work unwinds) */
static int poll(void)
{
    if (ui_key() == A_BREAK && work_ask()) { BRK = 1; ERR = 1; return -1; }
    return 0;
}

/* the staging buffer: to the file, into the CRC and the ring; the percentage and BREAK */
static int flush(void)
{
    unsigned pc;

    if (FILL) {
        if (jf_write(OH, BUF, FILL)) { ERR = 1; return -1; }
        CRC = crc32_update(CRC, BUF, FILL);
        win_move(1, WPOS, BUF, FILL);
        if (WPOS + FILL >= 32768u) FULL = 1;
        WPOS = (WPOS + FILL) & 0x7FFF;
        DONE += FILL; MSZ += FILL; FILL = 0;
        if (TOTAL) {
            pc = (unsigned)(DONE / (TOTAL / 100 + 1));
            if (pc != LASTPCT) { LASTPCT = pc; show(pc); }
        }
    }
    return poll();
}

static int getbit(void)
{
    int n, b;

    if (!BITCNT) {
        if (INPOS >= INCNT) {
            n = jf_read(ZH, INB, UINB);
            INCNT = n > 0 ? n : 0;
            INPOS = 0;
            if (!INCNT) { ERR = 1; return 0; }
        }
        BITBUF = INB[INPOS++];
        BITCNT = 8;
    }
    BITCNT--;
    b = BITBUF & 1;
    BITBUF >>= 1;
    return b;
}

static unsigned bits(int n)
{
    unsigned v = 0;
    int i;

    for (i = 0; i < n; i++) v |= getbit() << i;
    return v;
}

/* canonical Huffman decoding, a bit at a time: the symbol, or -1 */
static int decode(const unsigned *count, const unsigned *symbol)
{
    int len, code = 0, first = 0, index = 0, cnt;

    for (len = 1; len <= 15; len++) {
        code |= getbit();
        cnt = count[len];
        if (code - cnt < first) return symbol[index + (code - first)];
        index += cnt; first += cnt; first <<= 1; code <<= 1;
    }
    return -1;
}

/* the tables for n code lengths: 0 = complete, > 0 = incomplete, < 0 = over-subscribed */
static int construct(unsigned *count, unsigned *symbol, const unsigned char *length, int n)
{
    int len, sym, left;
    unsigned offs[16];

    for (len = 0; len <= 15; len++) count[len] = 0;
    for (sym = 0; sym < n; sym++) count[length[sym]]++;
    if ((int)count[0] == n) return 0;
    left = 1;
    for (len = 1; len <= 15; len++) {
        left <<= 1;
        left -= count[len];
        if (left < 0) return left;
    }
    offs[1] = 0;
    for (len = 1; len < 15; len++) offs[len + 1] = offs[len] + count[len];
    for (sym = 0; sym < n; sym++) if (length[sym]) symbol[offs[length[sym]]++] = sym;
    return left;
}

/* one deflate stream from the zip (at its data) into the file: 0, or -1 (ERR set) */
static int inflate(void)
{
    int last, type, sym, i, n, nlen, ndist;
    unsigned len, dist, back, n1;
    unsigned char *s, *d;

    do {
        last = bits(1);
        type = bits(2);
        if (type == 0) {                        /* stored */
            BITCNT = 0;
            len = bits(16);
            if (len != (~bits(16) & 0xFFFF)) ERR = 1;
            while (len-- && !ERR) {
                BUF[FILL++] = bits(8);
                if (FILL >= BUFLIM && flush()) return -1;
            }
        } else if (type == 3) ERR = 1;
        else {
            if (type == 1) {                    /* fixed codes */
                for (i = 0; i < 288; i++) LENS[i] = i < 144 ? 8 : i < 256 ? 9 : i < 280 ? 7 : 8;
                construct(LC, LS, LENS, 288);
                for (i = 0; i < 30; i++) LENS[i] = 5;
                construct(DC, DS, LENS, 30);
            } else {                            /* dynamic codes */
                nlen = bits(5) + 257;
                ndist = bits(5) + 1;
                n = bits(4) + 4;
                if (nlen > 286 || ndist > 30) ERR = 1;
                for (i = 0; i < 19; i++) LENS[clorder[i]] = i < n ? bits(3) : 0;
                if (construct(LC, LS, LENS, 19)) ERR = 1;
                for (i = 0; i < nlen + ndist && !ERR; ) {
                    sym = decode(LC, LS);
                    if (sym < 0) ERR = 1;
                    else if (sym < 16) LENS[i++] = sym;
                    else {
                        len = 0;
                        if (sym == 16) { if (!i) ERR = 1; else len = LENS[i - 1]; sym = 3 + bits(2); }
                        else if (sym == 17) sym = 3 + bits(3);
                        else sym = 11 + bits(7);
                        if (i + sym > nlen + ndist) ERR = 1;
                        while (sym-- && !ERR) LENS[i++] = len;
                    }
                }
                if (!ERR && !LENS[256]) ERR = 1;
                if (!ERR) {
                    sym = construct(LC, LS, LENS, nlen);
                    if (sym && (sym < 0 || nlen - (int)LC[0] != 1)) ERR = 1;
                    sym = construct(DC, DS, LENS + nlen, ndist);
                    if (sym && (sym < 0 || ndist - (int)DC[0] != 1)) ERR = 1;
                }
            }
            while (!ERR) {                      /* the symbols of the block */
                sym = decode(LC, LS);
                if (sym < 0) ERR = 1;
                else if (sym < 256) BUF[FILL++] = sym;
                else if (sym == 256) break;
                else {
                    sym -= 257;
                    if (sym >= 29) { ERR = 1; break; }
                    len = lbase[sym] + bits(lext[sym]);
                    sym = decode(DC, DS);
                    if (sym < 0 || sym >= 30) { ERR = 1; break; }
                    dist = dbase[sym] + bits(dext[sym]);
                    if (dist > FILL) {     /* the start of the match is in the ring */
                        back = dist - FILL;
                        if (!FULL && back > WPOS) { ERR = 1; break; }
                        n1 = back < len ? back : len;
                        win_move(0, (WPOS - back) & 0x7FFF, BUF + FILL, n1);
                        FILL += n1;
                        len -= n1;
                    }
                    if (len) {                  /* the rest from the staging buffer, forward (the match may overlap itself) */
                        s = BUF + FILL - dist; d = BUF + FILL;
                        FILL += len;
#ifdef __Z88DK
                        memcpy(d, s, len);
#else
                        while (len--) *d++ = *s++;
#endif
                    }
                }
                if (FILL >= BUFLIM && flush()) return -1;
            }
        }
    } while (!last && !ERR);
    return ERR || flush() ? -1 : 0;
}

/* the entry of the central directory at pos: name in nm, crc, size, local header, method, the next entry's position */
static int rdent(uint32_t pos)
{
    int nl;

    jf_seek(ZH, pos);
    if (jf_read(ZH, INB, 46) != 46 || INB[0] != 'P' || INB[1] != 'K' || INB[2] != 1 || INB[3] != 2) return -1;
    memcpy(&ECRC, INB + 16, 4);
    memcpy(&ESZ, INB + 24, 4);
    memcpy(&ELHO, INB + 42, 4);
    EMETH = INB[10] | INB[11] << 8;
    nl = INB[28];
    ENEXT = pos + 46 + nl + (INB[30] | INB[31] << 8) + (INB[32] | INB[33] << 8);
    if (nl > 79) { NM[0] = 0; return 0; }
    jf_read(ZH, NM, nl);
    NM[nl] = 0;
    return 0;
}

/* open a zip and find its central directory (no zip comment, as in C4/C5) */
static int zopen(const char *path)
{
    long size;

    ZH = jf_open(path, JF_READ);
    if (ZH < 0) return -1;
    size = jf_size(ZH);
    if (size < 22) return -1;
    jf_seek(ZH, size - 22);
    jf_read(ZH, INB, 22);
    if (INB[0] != 'P' || INB[1] != 'K' || INB[2] != 5 || INB[3] != 6) return -1;
    NENT = INB[10] | INB[11] << 8;
    memcpy(&CDPOS, INB + 16, 4);
    return 0;
}

/* the entry loaded by rdent into the file dest (made new): stored or deflated, size and CRC-32 checked */
static int extract(const char *dest)
{
    uint32_t rem;
    unsigned n;

    if (poll()) return -1;
    jf_seek(ZH, ELHO);
    if (jf_read(ZH, INB, 30) != 30 || INB[0] != 'P' || INB[1] != 'K' || INB[2] != 3 || INB[3] != 4) return -1;
    jf_seek(ZH, ELHO + 30 + (INB[26] | INB[27] << 8) + (INB[28] | INB[29] << 8));
    INPOS = INCNT = 0; BITCNT = 0; ERR = 0; FILL = 0; WPOS = 0; FULL = 0; CRC = 0; MSZ = 0;
    OH = jf_open(dest, JF_APPEND);
    if (OH < 0) return -1;
    if (EMETH == 8) inflate();
    else if (EMETH) ERR = 1;
    else for (rem = ESZ; rem && !ERR; rem -= n) {
        n = rem > UBUF ? UBUF : (unsigned)rem;
        if (jf_read(ZH, BUF, n) != (int)n) ERR = 1;
        else { FILL = n; flush(); }
    }
    jf_close(OH);
    return ERR || CRC != ECRC || MSZ != ESZ ? -1 : 0;
}

/* is rel a name in new/<core>/MANIFEST.TXT? (the whole file is read into the staging buffer: ERR if it does not fit) */
static int listed(const char *rel, int c)
{
    int h, n, rl = strlen(rel);
    char *p;

    pth(P1, 2, c, "MANIFEST.TXT");
    h = jf_open(P1, JF_READ);
    if (h < 0) return 0;
    n = jf_read(h, BUF, UBUF - 1);
    jf_close(h);
    if (n >= UBUF - 1) ERR = 1;
    if (n <= 0) return 0;
    BUF[n] = 0;
    for (p = BUFC; *p; ) {
        if (ieq(p, rel, rl) && p[rl] == ' ') return 1;
        while (*p && *p != '\n') p++;
        if (*p) p++;
    }
    return 0;
}

/* step 1: the package's files named in its manifest into new/<core>/ */
static int unpack(int c)
{
    uint32_t pos, mpos = 0;
    unsigned i, pl;
    char *sub;

    strcpy(P2, "machines/"); strcat(P2, cn[c]); strcat(P2, "/");
    pl = strlen(P2);
    if (zopen(ORD.zip[c])) return -1;
    TOTAL = 0; DONE = 0; LASTPCT = 200;
    for (i = 0, pos = CDPOS; i < NENT; i++, pos = ENEXT) {      /* the total size, and the manifest */
        if (rdent(pos)) return -1;
        if (!ieq(NM, P2, pl) || !NM[pl] || NM[strlen(NM) - 1] == '/') continue;
        TOTAL += ESZ;
        if (ieq(NM + pl, "MANIFEST.TXT", 0)) mpos = pos;
    }
    if (!mpos || rdent(mpos)) return -1;
    pth(P1, 2, c, "MANIFEST.TXT");
    if (extract(P1)) return -1;
    for (i = 0, pos = CDPOS; i < NENT; i++, pos = ENEXT) {
        if (rdent(pos)) return -1;
        if (!ieq(NM, P2, pl) || !NM[pl] || NM[strlen(NM) - 1] == '/' || ieq(NM + pl, "MANIFEST.TXT", 0)) continue;
        if (!listed(NM + pl, c)) { if (ERR) return -1; TOTAL -= ESZ; continue; }
        sub = strchr(NM + pl, '/');
        if (sub) {                                              /* one folder level: carts/X.ROM */
            if (strchr(sub + 1, '/')) return -1;
            *sub = 0;
            pth(P1, 2, c, NM + pl);
            if (!jf_exists(P1) && jf_mkdir(P1)) return -1;
            *sub = '/';
        }
        pth(P1, 2, c, NM + pl);
        if (extract(P1)) return -1;
    }
    jf_close(ZH);
    return 0;
}

/* step 2: new/<core>/ into the core folder; what is there is moved aside first.  A folder (carts, disks, tapes)
   that the core folder does not have goes whole, with one add record; one it has is the user's and stays. */
static int install(int c)
{
    int h, i, k, got, isd;

    pth(P1, 0, c, "");
    if (!jf_exists(P1) && (j_log("dir", c, "") || jf_mkdir(P1))) return -1;
    for (i = 0; ; i++) {
        pth(P1, 2, c, "");
        h = jf_dopen(P1);
        if (h < 0) return -1;
        for (k = 0, got = 1; k <= i && got; k++) got = jf_dnext(h, NM, &isd);
        jf_dclose(h);
        if (!got) break;
        if (poll()) return -1;
        pth(P1, 2, c, NM);
        pth(P2, 0, c, NM);
        if (jf_exists(P2) && (isd || ieq(NM, "d32next.cfg", 0))) continue;      /* the user's */
        if (jf_exists(P2)) {
            pth(P3, 1, c, NM);
            if (j_log("mv ", c, NM) || jf_rename(P2, P3)) return -1;
        }
        if (j_log("add", c, NM) || jf_rename(P1, P2)) return -1;
        i--;
    }
    return 0;
}

/* appends s to the new d32next.cfg text in buf */
static void emit(const char *s, unsigned n)
{
    if (o + n >= UBUF) { ERR = 1; return; }
    memcpy(BUF + o, s, n);
    o += n;
}

/* step 3 for one core: the ROMs of mask (bit = slot) copied under their standard names and set in d32next.cfg */
static int roms(int c)
{
    int r, h, n, lo = c ? R_COLOR : 0, hi = c ? R_COUNT : R_COLOR;
    unsigned mask = 0, done = 0, kl;
    char *p, *e;
    const char *src;
    uint32_t pos;

    for (r = lo; r < hi; r++) {
        if (!ORD.ch.use[r] || ORD.ch.kept[r]) continue;
        mask |= 1 << r;
        if (poll()) return -1;
        pth(P2, 0, c, rom_file[r]);
        src = ORD.ch.file[r];
        if (ieq(src, P2, 0)) continue;                          /* the file is in the core folder already */
        if (jf_exists(P2)) {
            pth(P3, 1, c, rom_file[r]);
            if (j_log("mv ", c, rom_file[r]) || jf_rename(P2, P3)) return -1;
        }
        if (j_log("rom", c, rom_file[r])) return -1;
        if (ORD.ch.member[r] == ZIP_NONE) {                     /* a file: copied */
            ZH = jf_open(src, JF_READ);
            OH = jf_open(P2, JF_APPEND);
            if (ZH < 0 || OH < 0) return -1;
            while ((n = jf_read(ZH, BUF, UBUF)) > 0 && !jf_write(OH, BUF, n) && !poll());
            jf_close(ZH); jf_close(OH);
            if (n) return -1;
        } else {                                                /* a zip member: unpacked */
            if (zopen(src)) return -1;
            for (n = 0, pos = CDPOS; n <= (int)ORD.ch.member[r]; n++, pos = ENEXT) if (rdent(pos)) return -1;
            h = extract(P2);
            jf_close(ZH);
            if (h) return -1;
        }
    }
    if (!mask) return 0;
    pth(P1, 0, c, "d32next.cfg");                               /* d32next.cfg: the user's, else the package's, else none */
    h = jf_exists(P1);
    pth(P2, 2, c, "d32next.cfg");
    n = 0;
    ZH = jf_open(h ? P1 : P2, JF_READ);
    if (ZH >= 0) { n = jf_read(ZH, INB, UINB - 1); jf_close(ZH); }
    if (n < 0 || n >= UINB - 1) return -1;
    INB[n] = 0;
    o = 0; ERR = 0;
    for (p = (char *)INB; *p; p = *e ? e + 1 : e) {             /* every line kept, the keys we set replaced in place */
        for (e = p; *e && *e != '\n'; e++);
        for (r = lo; r < hi; r++) {
            kl = strlen(ckey[r]);
            if ((mask & ~done) >> r & 1 && !strncmp(p, ckey[r], kl) && p[kl] == '=') break;
        }
        if (r < hi) { done |= 1 << r; emit(ckey[r], strlen(ckey[r])); emit("=", 1); emit(rom_file[r], strlen(rom_file[r])); }
        else emit(p, e - p);
        emit("\n", 1);
    }
    for (r = lo; r < hi; r++)
        if ((mask & ~done) >> r & 1) { emit(ckey[r], strlen(ckey[r])); emit("=", 1); emit(rom_file[r], strlen(rom_file[r])); emit("\n", 1); }
    if (ERR) return -1;
    if (h) {
        pth(P2, 1, c, "d32next.cfg");
        if (j_log("mv ", c, "d32next.cfg") || jf_rename(P1, P2)) return -1;
    }
    if (j_log("cfg", c, "d32next.cfg")) return -1;
    OH = jf_open(P1, JF_APPEND);
    if (OH < 0) return -1;
    n = jf_write(OH, BUF, o);
    jf_close(OH);
    return n;
}

int work_run(void)
{
    static int c, rc, j, anyrom;
    const char *old[2];

    LN = 0; BRK = 0; ERR = 0; wline = 0;
    for (c = 0, anyrom = 0; c < R_COUNT; c++) anyrom |= ORD.ch.use[c] && !ORD.ch.kept[c];
    for (c = 0; c < 2; c++) old[c] = ORD.ch.job[c] ? ORD.old[c] : 0;
    rc = j_begin(ORD.ver, old);
    for (c = 0; c < 2 && !rc; c++) {
        j = ORD.ch.job[c];
        if (!j || j == JOB_ROMS) continue;
        lbl = c ? "Unpacking Tandy CoCo 1/2" : "Unpacking Dragon 32/64";
        rc = unpack(c);
        if (!rc) { show(-1); ui_tick(2 + LN); wline = ++LN; rc = install(c); }
        if (!rc) { ui_tick(2 + LN); wline = ++LN; }
    }
    if (!rc && anyrom) {
        for (c = 0; c < 2 && !rc; c++) if (ORD.ch.job[c]) rc = roms(c);
        if (!rc) { ui_tick(2 + LN); wline = ++LN; }
    }
    if (!rc && poll()) rc = -1;
    for (c = 0; c < 2 && !rc; c++) {                            /* Tidying up: the log, then the journal is finished */
        if (!ORD.ch.job[c]) continue;
        pth(P1, 0, c, "install.log");
        OH = jf_open(P1, JF_APPEND);
        if (OH < 0) continue;
        strcpy(BUFC, ORD.ver); strcat(BUFC, " "); strcat(BUFC, jword[ORD.ch.job[c]]);
        if (ORD.old[c][0] != '-') { strcat(BUFC, " (was "); strcat(BUFC, ORD.old[c]); strcat(BUFC, ")"); }
        strcat(BUFC, "\n");
        jf_write(OH, BUF, strlen(BUFC));
        jf_close(OH);
    }
    if (!rc) { j_finish(); ui_tick(2 + LN); wline = ++LN; }
    return !rc ? W_OK : BRK ? W_BREAK_YES : W_FAILURE;
}
