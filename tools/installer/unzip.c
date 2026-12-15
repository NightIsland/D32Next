/* unzip.c - page 81, the unzip page: the installer's own inflate (stored + deflate, CRC-32 checked), the unpack of a package
   and the unpack of one member (docs/investigations/installer-c.md, "Memory plan for stage 4").  Plain C on the jf_* file
   layer (journal.h); the window ring is win_move (main).  The package passed the whole-file CRC-32 in check C4, so the
   deflate data is trusted (only what could write outside the buffers is checked); every member's CRC-32 and size are
   checked.  GPLv3. */
#include <string.h>
#include <ctype.h>
#include "work.h"
#include "journal.h"
#include "crc.h"
#include "ui.h"

#ifdef __Z88DK
#pragma codeseg PAGE_81
#pragma constseg PAGE_81
#define crcu crc32n_update
uint32_t crc32n_update(uint32_t crc, const unsigned char *p, unsigned n);
#else
#define crcu crc32_update
#endif

#define BUF ((unsigned char *)UA_AT(buf))
#define BUFC ((char *)UA_AT(buf))
#define INB ((unsigned char *)UA_AT(inb))
#define NM ((char *)UA_AT(nm))
#define P1 ((char *)UA_AT(p1))
#define P2 ((char *)UA_AT(p2))
#define ZIPN ((char *)UA_AT(zip))
#define DEST ((char *)UA_AT(dest))
#define LC ((unsigned *)UA_AT(lc))
#define LS ((unsigned *)UA_AT(ls))
#define DC ((unsigned *)UA_AT(dc))
#define DS ((unsigned *)UA_AT(ds))
#define LENS ((unsigned char *)UA_AT(lens))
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
#define MEMBER UWV(unsigned, member)
#define ZH UWV(int, zh)
#define OH UWV(int, oh)
#define BITBUF UWV(unsigned char, bitbuf)
#define BITCNT UWV(unsigned char, bitcnt)
#define FULL UWV(unsigned char, full)
#define ERR UWV(unsigned char, err)
#define BRK UWV(unsigned char, brk)
#define CORE UWV(unsigned char, core)

#define BUFLIM (UBUF - 258)     /* flush at this many bytes: room for a match */

static const char *const cn[3] = { "dragon", "coco", "dot" };
static const char *const lab[2] = { "Unpacking Dragon 32/64      ", "Unpacking Tandy CoCo 1/2    " };
static const unsigned lbase[29] = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 };
static const unsigned char lext[29] = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 };
static const unsigned dbase[30] = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 };
static const unsigned char dext[30] = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 };
static const unsigned char clorder[19] = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 };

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

/* the path of name in new/<core>/ (core 2: new/dot/) */
static void pth(char *d, int c, const char *name)
{
    strcpy(d, "C:/tmp/d32next/new/");
    strcat(d, cn[c]);
    if (*name) { strcat(d, "/"); strcat(d, name); }
}

/* the label of the running line (28 columns), with " 62%" at the right edge (pc < 0: none) */
static void show(int pc)
{
    char s[33];

    strcpy(s, lab[CORE]);
    memset(s + 28, ' ', 4);
    s[32] = 0;
    if (pc >= 0) {
        s[31] = '%';
        s[30] = '0' + pc % 10;
        if (pc > 9) s[29] = '0' + pc / 10 % 10;
        if (pc > 99) s[28] = '1';
    }
    ui_status(2 + wline, s);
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
        CRC = crcu(CRC, BUF, FILL);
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
    unsigned len, code = 0, first = 0, index = 0, cnt;     /* unsigned: int is 16 bits, a 15-bit code overflows it */

    for (len = 1; len <= 15; len++) {
        code |= getbit();
        cnt = count[len];
        if (code - first < cnt) return symbol[index + code - first];
        index += cnt; first += cnt; first <<= 1; code <<= 1;
    }
    return -1;
}

/* the tables for n code lengths (a complete code is trusted) */
static void construct(unsigned *count, unsigned *symbol, const unsigned char *length, int n)
{
    int len, sym;
    unsigned offs[16];

    for (len = 0; len <= 15; len++) count[len] = 0;
    for (sym = 0; sym < n; sym++) count[length[sym]]++;
    offs[1] = 0;
    for (len = 1; len < 15; len++) offs[len + 1] = offs[len] + count[len];
    for (sym = 0; sym < n; sym++) if (length[sym]) symbol[offs[length[sym]]++] = sym;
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
            bits(16);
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
                construct(LC, LS, LENS, 19);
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
                if (!ERR) {
                    construct(LC, LS, LENS, nlen);
                    construct(DC, DS, LENS + nlen, ndist);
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

/* (ib: sccz80 gets INB[3], a constant offset into an array of the page, wrong; a local pointer is right)
   the entry of the central directory at pos: name in nm, crc, size, local header, method, the next entry's position */
static int rdent(uint32_t pos)
{
    int nl;
    unsigned char *ib = INB;

    jf_seek(ZH, pos);
    if (jf_read(ZH, INB, 46) != 46) return -1;
    if (ib[0] != 'P' || ib[1] != 'K' || ib[2] != 1 || ib[3] != 2) return -1;
    memcpy(&ECRC, ib + 16, 4);
    memcpy(&ESZ, ib + 24, 4);
    memcpy(&ELHO, ib + 42, 4);
    EMETH = ib[10] | ib[11] << 8;
    nl = ib[28];
    ENEXT = pos + 46 + nl + (ib[30] | ib[31] << 8) + (ib[32] | ib[33] << 8);
    if (nl > 79) { *NM = 0; return 0; }
    jf_read(ZH, NM, nl);
    NM[nl] = 0;
    return 0;
}

/* open a zip and find its central directory (no zip comment, as in C4/C5) */
static int zopen(const char *path)
{
    long size;
    unsigned char *ib = INB;

    ZH = jf_open(path, JF_READ);
    if (ZH < 0) return -1;
    size = jf_size(ZH);
    if (size < 22) return -1;
    jf_seek(ZH, size - 22);
    jf_read(ZH, INB, 22);
    if (ib[0] != 'P' || ib[1] != 'K' || ib[2] != 5 || ib[3] != 6) return -1;
    NENT = ib[10] | ib[11] << 8;
    memcpy(&CDPOS, ib + 16, 4);
    return 0;
}

/* the entry loaded by rdent into the file dest (made new): stored or deflated, size and CRC-32 checked */
static int extract(const char *dest)
{
    uint32_t rem;
    unsigned n;
    unsigned char *ib = INB;

    if (poll()) return -1;
    jf_seek(ZH, ELHO);
    if (jf_read(ZH, INB, 30) != 30) return -1;
    if (ib[0] != 'P' || ib[1] != 'K' || ib[2] != 3 || ib[3] != 4) return -1;
    jf_seek(ZH, ELHO + 30 + (ib[26] | ib[27] << 8) + (ib[28] | ib[29] << 8));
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

/* the package: every file under machines/<core>/ into new/<core>/ (the steps page moves only those the manifest names) */
static int unpack(int c)
{
    uint32_t pos;
    unsigned i, pl;
    char *sub;

    strcpy(P2, "machines/"); strcat(P2, cn[c]); strcat(P2, "/");
    pl = strlen(P2);
    if (zopen(ZIPN)) return -1;
    TOTAL = 0; DONE = 0; LASTPCT = 200;
    for (i = 0, pos = CDPOS; i < NENT; i++, pos = ENEXT) {      /* the total size */
        if (rdent(pos)) return -1;
        if ((ieq(NM, P2, pl) && NM[pl] && NM[strlen(NM) - 1] != '/') || (*DEST && ieq(NM, "FIXCAS.DOT", 0))) TOTAL += ESZ;
    }
    for (i = 0, pos = CDPOS; i < NENT; i++, pos = ENEXT) {
        if (rdent(pos)) return -1;
        if (*DEST && ieq(NM, "FIXCAS.DOT", 0)) {                 /* the top-level dot command: new/dot/FIXCAS */
            pth(P1, 2, "FIXCAS");
            if (extract(P1)) return -1;
            continue;
        }
        if (!ieq(NM, P2, pl) || !NM[pl] || NM[strlen(NM) - 1] == '/') continue;
        sub = strchr(NM + pl, '/');
        if (sub) {                                              /* one folder level: carts/X.ROM */
            if (strchr(sub + 1, '/')) return -1;
            *sub = 0;
            pth(P1, c, NM + pl);
            if (!jf_exists(P1) && jf_mkdir(P1)) return -1;
            *sub = '/';
        }
        pth(P1, c, NM + pl);
        if (extract(P1)) return -1;
    }
    return 0;
}

/* the command in the page: the whole package of CORE (MEMBER = 0xFFFF), or one entry to DEST */
int uz_run(void)
{
    int n;

    BRK = 0; ERR = 0; ZH = -1;
    if (MEMBER != 0xFFFF) {
        if (zopen(ZIPN)) return -1;
        for (n = 0, ENEXT = CDPOS; n <= (int)MEMBER; n++) if (rdent(ENEXT)) return -1;
        n = extract(DEST);
    } else n = unpack(CORE);
    if (ZH >= 0) jf_close(ZH);
    if (!n && MEMBER == 0xFFFF) show(-1);
    return !n ? 0 : BRK ? -2 : -1;
}
