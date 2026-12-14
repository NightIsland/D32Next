/* main.c - INSTALL.NEX for the Next: the screens and keys around flow.c. GPLv3.
   Built with -DTEST, a hidden scenario file INSTALL.TST (key=value lines) beside
   INSTALL.NEX sets the check results and the work outcome. */
#include <string.h>
#include <errno.h>
#include <z80.h>
#include <arch/zxn.h>
#include <arch/zxn/esxdos.h>
#include <ctype.h>
#include "ui.h"
#include "crc.h"
#include "work.h"
#include "journal.h"
#include "chooser.h"
#include "rom.h"
#include "winmap.h"
#include "pkgsums.h"

/* in the work page (a constant address makes smaller code than W->member) */
#define v (*(struct view *)WIN_AT(v))
#define in (*(struct inputs *)WIN_AT(in))
#define f (*(struct flow *)WIN_AT(f))
#define ch (*(struct choice *)WIN_AT(ch))
#define iobuf ((unsigned char *)WIN_AT(iobuf))
#define st (*(struct esx_stat *)WIN_AT(st))
#define sf (*(struct esx_stat *)WIN_AT(sf))
#define dent (*(struct esx_dirent *)WIN_AT(de))
#define path ((char *)WIN_AT(path))
#define line ((char *)WIN_AT(line))
#define cs (*(struct chooser *)WIN_AT(cs))
#define pcts ((char *)WIN_AT(pcts))

#ifdef TEST
/* key, the values in order (the value's index is the number stored), and the field (set in main) */
static const char *tk[] = { "os", "machines", "journal", "dragon", "coco", "dragon_inst", "coco_inst",
    "space", 0 };
static const char *tv[] = { "old,ok", "no,yes", "none,finished,unfinished,undo_fails",
    "good,none,damaged,other", "good,none,damaged,other", "none,older,same,differs,newer",
    "none,older,same,differs,newer", "both,dragon,coco,none,either" };
static int *tp[8];
extern unsigned jf_failat;          /* failat=N: the Nth changing file operation fails; failall=1: and every one after it */
extern unsigned char jf_failall;
static const char *romname[R_COUNT] = { "d32", "d64a", "d64b", "ddos", "color", "ext", "disk" };
#endif

static unsigned dosver;
static unsigned char mmu3;
unsigned char wline;     /* the work: lines of screen 4 done (work.h) */

#ifdef TEST
static int romov;                /* the scenario set the ROMs (roms=): C7 is skipped */
#endif

/* page 81's calls into main (work.h): the BREAK question, and the 32 KiB window ring in pages 82-85 */
int work_ask(void)
{
    static int b, k;
    static unsigned char pg;

    pg = ZXN_READ_REG(REG_MMU3);
    ZXN_WRITE_REG(REG_MMU3, WIN_PAGE);
    flow_answer(&f, A_BREAK);
    flow_view(&f, &v);
    b = v.bar;
    ui_draw(&v, b);
    for (;;) {
        k = ui_key();
        if (k == A_UP || k == A_DOWN) { b ^= 1; ui_draw(&v, b); continue; }
        if (k == A_ENTER) k = b + 1;
        if (k == 1 || k == 2 || k == A_DELETE) break;
    }
    if (k == 1) { ZXN_WRITE_REG(REG_MMU3, pg); return 1; }
    flow_answer(&f, 2);                         /* No (or DELETE): the work goes on, its screen is drawn again */
    flow_view(&f, &v);
    ui_draw(&v, 0);
    for (k = 0; k < wline; k++) ui_tick(2 + k);
    ZXN_WRITE_REG(REG_MMU3, pg);
    return 0;
}

/* page 82's call into page 81: the command is copied in through the stack */
int uz_call(int core, unsigned member, const char *zip, const char *dest)
{
    char z[32], d[48];
    int r;

    strcpy(z, zip);
    strcpy(d, dest);
    ZXN_WRITE_REG(REG_MMU3, U_PAGE);
    strcpy((char *)UA_AT(zip), z);
    strcpy((char *)UA_AT(dest), d);
    UWV(unsigned char, core) = core;
    UWV(unsigned, member) = member;
    r = uz_run();
    ZXN_WRITE_REG(REG_MMU3, S_PAGE);
    return r;
}

void win_move(int put, unsigned w, unsigned char *b, unsigned n)
{
    unsigned char t[128];
    unsigned c;

    while (n) {
        c = 0x2000 - (w & 0x1FFF);
        if (c > n) c = n;
        if (c > 128) c = 128;
        if (put) memcpy(t, b, c);
        ZXN_WRITE_REG(REG_MMU3, W_FIRST + (w >> 13));
        if (put) memcpy((void *)(0x6000 + (w & 0x1FFF)), t, c);
        else memcpy(t, (void *)(0x6000 + (w & 0x1FFF)), c);
        ZXN_WRITE_REG(REG_MMU3, U_PAGE);
        if (!put) memcpy(b, t, c);
        b += c; w = (w + c) & 0x7FFF; n -= c;
    }
}

/* the one status line "<label>NN%" */
static void pct(const char *label, uint32_t done, uint32_t total)
{
    int n = (int)(done / (total / 100 + 1)), j;

    strcpy(pcts, label);
    j = strlen(pcts);
    if (n > 9) pcts[j++] = '0' + n / 10;
    pcts[j++] = '0' + n % 10; pcts[j++] = '%'; pcts[j] = 0;
    ui_status(2, pcts);
}

int main(void)
{
    static unsigned ver;
    static unsigned char dh;
    static int k, bar, i, j, n;
    static const char *a, *b;
    static unsigned x, y;
    static int cmp, pass, ne, nl, pl;
    static uint32_t zcrc, zsz, zpos, cdpos, ptotal, pdone;
    static const char *q;
    static unsigned char fh;
    static uint32_t crc, done, ntot;
    static unsigned nd[2], fr;
#ifdef TEST
    char *buf = (char *)iobuf;   /* the scenario file is read before any other use of iobuf */
    static unsigned freeov;      /* free=<KiB>: the free space on C: for the C6 decision */
    static char *p, *e, *val;
#endif

    /* the work page: page 80 (carried by the .NEX, win.asm) in slot 3, zeroed; the old page goes back at the end */
    mmu3 = ZXN_READ_REG(REG_MMU3);
    ZXN_WRITE_REG(REG_MMU3, WIN_PAGE);
    memset((void *)WIN_AT(crctab), 0, sizeof(struct win));
    in.machines = 1;
    /* M_DOSVERSION: DE = the NextZXOS version in BCD, also in 48K mode (a
       .NEX runs in it), where z88dk's esx_m_dosversion() returns 0; carry
       set = plain esxDOS (dosver stays 0) */
    dosver = 0;
#asm
    rst  8
    defb $88
    jr   c, dosver_esx
    ld   (_dosver), de
dosver_esx:
#endasm
    ver = dosver;
    in.os_ok = ver >= 0x0207;     /* 2.07 or later */
    in.osver[0] = '0' + (ver >> 8 & 15); in.osver[1] = '.';
    in.osver[2] = '0' + (ver >> 4 & 15); in.osver[3] = '0' + (ver & 15);
    errno = 0;
    dh = esx_f_opendir("C:/machines");
    if (errno) in.machines = 0; else esx_f_close(dh);
    in.space = -1;                                            /* -1: C6 decides (a scenario can set it) */
    for (n = 0; pkg_name[0][8 + n] == '.' || isdigit(pkg_name[0][8 + n]); n++) in.ver[n] = pkg_name[0][8 + n];   /* D32Next-<version>-Dragon.zip */
    in.pkg[0] = in.pkg[1] = in.inst[0] = in.inst[1] = in.journal = -1;     /* -1: check (a scenario can set it) */
#ifdef TEST
    tp[0] = &in.os_ok; tp[1] = &in.machines; tp[2] = &in.journal; tp[3] = (int *)in.pkg; tp[4] = (int *)in.pkg + 1;
    tp[5] = (int *)in.inst; tp[6] = (int *)in.inst + 1; tp[7] = &in.space;
    errno = 0;
    fh = esx_f_open("INSTALL.TST", ESX_MODE_OPEN_EXIST | ESX_MODE_READ);
    if (!errno) {
        n = esx_f_read(fh, buf, 511);
        esx_f_close(fh);
        buf[n] = 0;
        for (p = buf; *p; p = e) {
            for (e = p; *e && *e != '\n'; e++);
            if (*e) *e++ = 0;
            val = strchr(p, '=');
            if (!val) continue;
            *val++ = 0;
            if (*val && val[strlen(val) - 1] == '\r') val[strlen(val) - 1] = 0;
            if (!strcmp(p, "crctest")) {    /* crctest=1: CRC self-check on screen (values from python zlib) */
                static const unsigned cn[] = { 1, 255, 256, 257, 1024 };
                static const uint32_t cv[] = { 0x4B0BBE37UL, 0x8AF1EB92UL, 0x78825239UL, 0x8A1221CEUL, 0x3560DD26UL };
                for (i = 0; i < 1024; i++) iobuf[i] = i * 7 + (i >> 8) + 3;
                for (j = 0, n = 0; j < 5; j++) if (crc32_update(0, iobuf, cn[j]) != cv[j]) n++;
                if (crc32_update(crc32_update(0, iobuf, 1000), iobuf + 1000, 24) != cv[4]) n++;
                if (crc32_update(0, (const unsigned char *)"123456789", 9) != 0xCBF43926UL) n++;
                strcpy(line, "CRC asm PASS");
                if (n) { strcpy(line, "CRC asm FAIL "); line[13] = '0' + n; line[14] = 0; }
                ui_status(2, line);
                for (;;);
            }
            if (!strcmp(p, "failat")) { while (isdigit(*val)) jf_failat = jf_failat * 10 + *val++ - '0'; continue; }
            if (!strcmp(p, "failall")) { jf_failall = 1; continue; }
            if (!strcmp(p, "free")) { freeov = 0; while (isdigit(*val)) freeov = freeov * 10 + *val++ - '0'; continue; }
            if (!strcmp(p, "roms")) {       /* roms=d32,ddos,color */
                memset(in.rom, 0, R_COUNT); romov = 1;
                while (*val) {
                    for (i = 0; i < R_COUNT; i++) if (!strncmp(val, romname[i], strlen(romname[i])) &&
                        (val[strlen(romname[i])] == ',' || !val[strlen(romname[i])])) {
                        in.rom[i] = 1;
                        strcpy(ch.file[i], rom_file[i]); ch.member[i] = ZIP_NONE;
                    }
                    while (*val && *val != ',') val++;
                    if (*val) val++;
                }
                continue;
            }
            for (i = 0; tk[i]; i++) {
                if (strcmp(p, tk[i])) continue;
                for (j = 0, n = 0; tv[i][n]; j++) {
                    const char *s = tv[i] + n;
                    int l = 0;
                    while (s[l] && s[l] != ',') l++;
                    if (!strncmp(val, s, l) && !val[l]) { *tp[i] = j; break; }
                    n += l + (s[l] == ',');
                }
            }
        }
    }
#endif
    ui_init();
    nd[0] = nd[1] = 0;
    /* C3: an earlier install that did not finish (the journal puts the old core back; only when C1 and C2 passed) */
    if (in.journal < 0) in.journal = in.os_ok && in.machines ? j_recover(in.jver) : J_NONE_FOUND;
#ifdef TEST
    else if (in.journal == J_UNFINISHED) strcpy(in.jver[0], "1.1");
#endif
    /* C4: each core's zip beside INSTALL.NEX (the current folder): exact name, size, CRC-32 of the whole file */
    for (i = 0; i < 2; i++) {
        if (in.pkg[i] >= 0) continue;
        in.pkg[i] = P_NONE;
        errno = 0;
        fh = esx_f_open(pkg_name[i], ESX_MODE_OPEN_EXIST | ESX_MODE_READ);
        if (errno) {                /* another version's zip: D32Next-*-Dragon.zip / -CoCo.zip */
            fh = esx_f_opendir(".");
            if (!errno) {
                while (esx_f_readdir(fh, &dent)) {
                    for (n = 0; dent.name[n]; n++) line[n < 39 ? n : 39] = tolower(dent.name[n]);
                    line[n < 39 ? n : 39] = 0;
                    q = strrchr(pkg_name[i], '-');
                    if (!strncmp(line, "d32next-", 8) && n > 8 + strlen(q) && !strcmp(line + n - strlen(q), q[1] == 'D' ? "-dragon.zip" : "-coco.zip"))
                        in.pkg[i] = P_OTHER;
                }
                esx_f_close(fh);
            }
            continue;
        }
        esx_f_fstat(fh, &st);
        crc = 0;
        if (st.size == pkg_size[i]) {
            for (done = 0; (n = esx_f_read(fh, iobuf, IOBUF)) > 0; ) {
                crc = crc32_update(crc, iobuf, n);
                done += n;
                pct(i ? "Packages: checking CoCo " : "Packages: checking Dragon ", done, st.size);
            }
        }
        in.pkg[i] = st.size == pkg_size[i] && crc == pkg_crc[i] ? P_GOOD : P_DAMAGED;
        if (in.pkg[i] == P_GOOD && in.inst[i] < 0) {
            /* C5: what is installed in C:/machines/<core>/ (reads only) */
            in.inst[i] = I_NONE;
            strcpy(path, i ? "C:/machines/coco/" : "C:/machines/dragon/");
            pl = strlen(path);
            strcpy(path + pl, "core.cfg");
            errno = 0;
            dh = esx_f_open(path, ESX_MODE_OPEN_EXIST | ESX_MODE_READ);
            if (!errno) {
                esx_f_close(dh);
                strcpy(path + pl, "VERSION.TXT");
                strcpy(line, "1.1");            /* core.cfg alone: 1.1 */
                errno = 0;
                dh = esx_f_open(path, ESX_MODE_OPEN_EXIST | ESX_MODE_READ);
                if (!errno) {
                    n = esx_f_read(dh, line, 11);
                    esx_f_close(dh);
                    line[n > 0 ? n : 0] = 0;
                    for (n = strlen(line); n && line[n - 1] <= ' '; ) line[--n] = 0;
                }
                strcpy(in.instver[i], line);
                /* this installer's version is in the package name: D32Next-<version>-Dragon.zip */
                a = line; b = pkg_name[i] + 8; cmp = 0;
                while (!cmp && (isdigit(*a) || isdigit(*b))) {
                    for (x = 0; isdigit(*a); a++) x = x * 10 + *a - '0';
                    for (y = 0; isdigit(*b); b++) y = y * 10 + *b - '0';
                    cmp = x < y ? -1 : x > y;
                    if (*a == '.') a++;
                    if (*b == '.') b++;
                }
                in.inst[i] = cmp < 0 ? I_OLDER : cmp > 0 ? I_NEWER : I_SAME_OK;
            }
            /* the zip's central directory, read once for the sizes (C6: all members; C5: the core files)
               and, for the same version, once more to compare each core file (the zip's directory has
               the size and CRC-32; media folders and d32next.cfg are the user's) */
            esx_f_seek(fh, st.size - 22, ESX_SEEK_SET);
            esx_f_read(fh, iobuf, 22);
            ne = iobuf[10] | iobuf[11] << 8;
            memcpy(&cdpos, iobuf + 16, 4);
            if (iobuf[0] != 'P' || iobuf[1] != 'K' || iobuf[2] != 5 || iobuf[3] != 6) {
                ne = 0;
                if (in.inst[i] == I_SAME_OK) in.inst[i] = I_SAME_DIFFERS;
            }
            strcpy(path, "C:/");
            q = i ? "machines/coco/" : "machines/dragon/";
            pl = strlen(q);
            ntot = 0;
            for (pass = 0, ptotal = 0; pass < (in.inst[i] == I_SAME_OK ? 2 : 1); pass++) {
                pdone = 0; zpos = cdpos;
                for (j = 0; j < ne && (!pass || in.inst[i] == I_SAME_OK); j++) {
                    esx_f_seek(fh, zpos, ESX_SEEK_SET);
                    esx_f_read(fh, iobuf, 46);
                    memcpy(&zcrc, iobuf + 16, 4);
                    memcpy(&zsz, iobuf + 24, 4);
                    if (!pass) ntot += zsz + 1023;
                    nl = iobuf[28];
                    zpos += 46 + nl + (iobuf[30] | iobuf[31] << 8) + (iobuf[32] | iobuf[33] << 8);
                    if (nl > 60) continue;
                    esx_f_read(fh, path + 3, nl);
                    path[3 + nl] = 0;
                    if (strncmp(path + 3, q, pl) || !path[3 + pl] || strchr(path + 3 + pl, '/') ||
                        !strcmp(path + 3 + pl, "d32next.cfg")) continue;
                    if (!pass) { ptotal += zsz; continue; }
                    errno = 0;
                    dh = esx_f_open(path, ESX_MODE_OPEN_EXIST | ESX_MODE_READ);
                    if (errno) { in.inst[i] = I_SAME_DIFFERS; break; }
                    esx_f_fstat(dh, &sf);
                    crc = 0;
                    if (sf.size != zsz) in.inst[i] = I_SAME_DIFFERS;
                    else while ((n = esx_f_read(dh, iobuf, IOBUF)) > 0) {
                        crc = crc32_update(crc, iobuf, n);
                        pdone += n;
                        pct(i ? "CoCo: checking files " : "Dragon: checking files ", pdone, ptotal);
                    }
                    esx_f_close(dh);
                    if (crc != zcrc) in.inst[i] = I_SAME_DIFFERS;
                }
            }
            nd[i] = (unsigned)(ntot >> 10);
        }
        esx_f_close(fh);
    }
    for (i = 0; i < 2; i++) if (in.inst[i] < 0) in.inst[i] = I_NONE;
    if (in.space < 0) {
        /* C6: each core that unpacks (a good package, not the same version already installed) needs its
           unpacked size + 64 KiB (all in KiB); the free space on C: is esx_f_getfree() (512-byte blocks,
           -1 on an error: counts as plenty) */
        crc = esx_f_getfree();
        fr = crc > 0x1FFFFUL ? 0xFFFF : crc >> 1;
#ifdef TEST
        if (freeov) fr = freeov;
#endif
        for (i = 0; i < 2; i++) {
            if (in.pkg[i] != P_GOOD || in.inst[i] == I_SAME_OK) nd[i] = 0;
            else if (nd[i]) nd[i] += 64;
        }
        in.space_core = nd[0] ? 0 : 1;
        in.space_need = nd[in.space_core];
        in.space_free = fr;
        if (fr >= nd[0] + nd[1]) in.space = SP_BOTH;
        else if (fr >= nd[0] && fr >= nd[1]) in.space = SP_EITHER;      /* each fits alone, not both */
        else if (nd[0] && fr >= nd[0]) in.space = SP_DRAGON;
        else if (nd[1] && fr >= nd[1]) in.space = SP_COCO;
        else in.space = SP_NOTHING;
    }
    /* C7: the ROM files of each core with a good package.  Sources, in order: the core's d32next.cfg (a ROM named
       there and present in the core folder), the folder INSTALL.NEX started from (files, then the members of any zip
       there that is not a D32Next package: size + CRC-32 from the zip directory only), the core folders.  A file is
       known by size + CRC-32 (rt); an unknown file of 8 or 16 KiB by its content (DK / EX at the start, the reset
       vector at the end, "COLOR" in the first KiB, the ACIA's FF 06 for Dragon 64).  A ROM goes only to its own core.
       rk/re/rm remember where each came from: kind (1 file here, 2 zip member here, 3 core folder file, 4 named in
       d32next.cfg; bit 7: found by content, unknown version), the directory entry number, the zip member number. */
#ifdef TEST
    if (!romov)
#endif
    {
        static const char *const cd[3] = { ".", "C:/machines/dragon", "C:/machines/coco" };
        static const char *const ck[5] = { "rom=", "dos=", "d64rom1=", "d64rom2=", "ext=" };
        static const signed char cm[2][5] = { { R_D32, R_DDOS, R_D64A, R_D64B, -1 }, { R_COLOR, R_DISK, -1, -1, R_EXT } };
        static int src, r, m, nm, zip;
        static struct zdir zd;

        ui_status(2, "ROMs: looking");
        for (i = 0; i < 2; i++) {               /* named in d32next.cfg and present */
            if (in.pkg[i] != P_GOOD) continue;
            strcpy(path, cd[i + 1]); strcat(path, "/d32next.cfg");
            errno = 0;
            fh = esx_f_open(path, ESX_MODE_OPEN_EXIST | ESX_MODE_READ);
            if (errno) continue;
            n = esx_f_read(fh, iobuf, IOBUF - 1);
            esx_f_close(fh);
            iobuf[n > 0 ? n : 0] = 0;
            for (q = (const char *)iobuf; *q; ) {
                for (j = 0; j < 5; j++) {
                    r = cm[i][j];
                    pl = strlen(ck[j]);
                    if (r < 0 || strncmp(q, ck[j], pl)) continue;
                    strcpy(path, cd[i + 1]); strcat(path, "/");
                    for (n = strlen(path), x = 0; q[pl + x] > ' ' && x < 20; x++) path[n + x] = q[pl + x];
                    path[n + x] = 0;
                    errno = 0;
                    fh = esx_f_open(path, ESX_MODE_OPEN_EXIST | ESX_MODE_READ);
                    if (!errno && x) {
                        esx_f_close(fh);
                        in.rom[r] = 1;
                        strcpy(ch.file[r], path); ch.member[r] = ZIP_NONE; ch.kept[r] = 1;
                    }
                }
                while (*q && *q != '\n') q++;
                if (*q) q++;
            }
        }
        for (src = 0; src < 3; src++) {         /* here, then the core folders */
            if (src && in.pkg[src - 1] != P_GOOD) continue;
            errno = 0;
            fh = esx_f_opendir(cd[src]);
            if (errno) continue;
            while (esx_f_readdir(fh, &dent)) {
                if (dent.attr & ESX_DIR_A_DIR) continue;
                for (n = 0; dent.name[n]; n++) line[n < 39 ? n : 39] = tolower(dent.name[n]);
                if (n > 39) continue;
                line[n] = 0;
                strcpy(path, src ? cd[src] : ""); if (src) strcat(path, "/"); strcat(path, dent.name);
                if (strlen(path) > 39) continue;       /* does not fit struct romsrc */
                zip = n > 4 && !strcmp(line + n - 4, ".zip");
                if (zip && (src || (!strncmp(line, "d32next-", 8) && n > 11 &&
                    (!strcmp(line + n - 11, "-dragon.zip") || !strcmp(line + n - 9, "-coco.zip"))))) continue;   /* a package */
                errno = 0;
                dh = esx_f_open(path, ESX_MODE_OPEN_EXIST | ESX_MODE_READ);
                if (errno) continue;
                esx_f_fstat(dh, &st);
                nm = 1;
                if (zip) nm = zip_open(dh, st.size, &zd);
                else if (st.size != 0x2000 && st.size != 0x4000) nm = 0;
                for (m = 0; m < nm; m++) {
                    if (zip) { zip_next(dh, &zd); r = rom_crc(zd.crc, zd.size); }
                    else r = rom_scan(dh, st.size);
                    if (r < 0 || r & RBAD || in.rom[r] || in.pkg[r < R_COLOR ? 0 : 1] != P_GOOD) continue;
                    in.rom[r] = 1;
                    strcpy(ch.file[r], path); ch.member[r] = zip ? m : ZIP_NONE;
                }
                esx_f_close(dh);
            }
            esx_f_close(fh);
        }
    }
    flow_init(&f, &in, &ch);
    while (f.screen != S_QUIT) {
        if (cs.ct) ch_view(); else flow_view(&f, &v);
        bar = v.bar;
        ui_draw(&v, bar);
        if (f.screen == S_WORK) {
            /* the order for the unpack page (page 81): the choices, then 5 strings of 32 bytes (the old version of each
               core, this version, the package names), copied through the stack */
            {
                char bounce[64];
                for (n = 0; n < sizeof(struct choice); n += 64) {
                    j = sizeof(struct choice) - n < 64 ? sizeof(struct choice) - n : 64;
                    memcpy(bounce, (char *)WIN_AT(ch) + n, j);
                    ZXN_WRITE_REG(REG_MMU3, S_PAGE);
                    memcpy((char *)SA_AT(ord) + n, bounce, j);
                    ZXN_WRITE_REG(REG_MMU3, WIN_PAGE);
                }
                for (n = 0; n < 5; n++) {
                    strcpy(bounce, n < 2 ? (in.inst[n] == I_NONE ? "-" : in.instver[n]) : n == 2 ? in.ver : pkg_name[n - 3]);
                    ZXN_WRITE_REG(REG_MMU3, S_PAGE);
                    strcpy((char *)SA_AT(ord) + sizeof(struct choice) + n * 32, bounce);
                    ZXN_WRITE_REG(REG_MMU3, WIN_PAGE);
                }
            }
            ZXN_WRITE_REG(REG_MMU3, S_PAGE);
            k = work_run();
            ZXN_WRITE_REG(REG_MMU3, WIN_PAGE);
            if (k == W_OK) flow_event(&f, EV_DONE);
            else {                  /* a stop (the question was asked and answered Yes in work_ask) or a failure: undo from the journal */
                in.undo_fails = j_recover(in.jver) == J_UNDO_FAILS;
                if (k == W_BREAK_YES) flow_answer(&f, 1);
                else flow_event(&f, EV_FAIL);
            }
            continue;
        }
        for (;;) {
            k = ui_key();
            if (!k) continue;
            if (k == A_UP || k == A_DOWN) {
                for (i = bar + (k == A_DOWN ? 1 : -1); i >= 0 && i < v.nitem && v.item[i].dim; i += (k == A_DOWN ? 1 : -1)) ;
                if (i >= 0 && i < v.nitem) { bar = i; ui_draw(&v, bar); }
                else if (cs.ct && ch_answer(k)) break;     /* past the first or last entry: the page turns */
                continue;
            }
            if (k == A_ENTER && v.nitem) k = bar + 1;
            if (k >= 1 && k <= 9 && (k > v.nitem || v.item[k - 1].dim)) continue;
            if (cs.ct ? ch_answer(k) : flow_answer(&f, k)) break;
        }
        if (cs.ct && cs.out) {  /* the file chooser is over: the ROMs it took go on to the flow, the slot asked for last */
            if (cs.out == CH_QUIT) f.screen = S_QUIT;
            else {
                for (n = 0; n < R_COUNT; n++) if (n != cs.r && cs.taken >> n & 1) flow_rom(&f, n, 1);
                flow_rom(&f, cs.r, cs.out == CH_DONE && cs.taken >> cs.r & 1);
            }
            cs.ct = 0;
        } else if (f.want && !cs.ct) ch_open(&ch, f.want - 1);
    }
    ZXN_WRITE_REG(REG_MMU3, mmu3);
    return 0;
}
