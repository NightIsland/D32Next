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
#include "journal.h"
#include "winmap.h"
#include "pkgsums.h"

#define v (W->v)                /* in the work page */
#define in (W->in)
#define f (W->f)
#define ch (W->ch)
#define iobuf (W->iobuf)
#define st (W->st)
#define sf (W->sf)
#define dent (W->de)
#define path (W->path)
#define line (W->line)

#ifdef TEST
/* key, the values in order (the value's index is the number stored), and the field (set in main) */
static const char *tk[] = { "os", "machines", "journal", "dragon", "coco", "dragon_inst", "coco_inst",
    "space", "work", "undo", "browser", 0 };
static const char *tv[] = { "old,ok", "no,yes", "none,finished,unfinished,undo_fails",
    "good,none,damaged,other", "good,none,damaged,other", "none,older,same,differs,newer",
    "none,older,same,differs,newer", "both,dragon,coco,none,either", "ok,break_yes,break_no,failure,undo_fails",
    "ok,fails", "cancel,ok" };
static int *tp[11];
static const char *romname[R_COUNT] = { "d32", "d64a", "d64b", "ddos", "color", "ext", "disk" };
#endif

static unsigned dosver;

/* C7: the ROM table (XRoar 1.13.1 src/rom.c checksums, DragonDOS 1.2a from the project's docs): CRC-32, size in
   256-byte units, the R_ index (bit 7: a known bad dump: recognised, never used) */
#define RBAD 0x80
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
#ifdef TEST
static int romov;                /* the scenario set the ROMs (roms=): C7 is skipped */
#endif

/* the one status line "<label>NN%" */
static void pct(const char *label, uint32_t done, uint32_t total)
{
    int n = (int)(done / (total / 100 + 1)), j;

    strcpy(W->pcts, label);
    j = strlen(W->pcts);
    if (n > 9) W->pcts[j++] = '0' + n / 10;
    W->pcts[j++] = '0' + n % 10; W->pcts[j++] = '%'; W->pcts[j] = 0;
    ui_status(W->pcts);
}

int main(void)
{
    static unsigned ver;
    static unsigned char dh;
    static int k, bar, step, auto_key, broke, fired, i, j, n;
    static unsigned char mmu3;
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
    memset(W, 0, sizeof *W);
    in.machines = in.browser_ok = 1;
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
    tp[5] = (int *)in.inst; tp[6] = (int *)in.inst + 1; tp[7] = &in.space; tp[8] = &in.work; tp[9] = &in.undo_fails;
    tp[10] = &in.browser_ok;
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
                ui_status(line);
                for (;;);
            }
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
            for (done = 0; (n = esx_f_read(fh, iobuf, sizeof iobuf)) > 0; ) {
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
                    else while ((n = esx_f_read(dh, iobuf, sizeof iobuf)) > 0) {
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
        static int src, r, m, nm, unk, color, acia, zip;
        static unsigned char c0, c1, rv, prev;

        ui_status("ROMs: looking");
        for (i = 0; i < 2; i++) {               /* named in d32next.cfg and present */
            if (in.pkg[i] != P_GOOD) continue;
            strcpy(path, cd[i + 1]); strcat(path, "/d32next.cfg");
            errno = 0;
            fh = esx_f_open(path, ESX_MODE_OPEN_EXIST | ESX_MODE_READ);
            if (errno) continue;
            n = esx_f_read(fh, iobuf, sizeof iobuf - 1);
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
                if (zip) {
                    esx_f_seek(dh, st.size - 22, ESX_SEEK_SET);
                    esx_f_read(dh, iobuf, 22);
                    nm = iobuf[10] | iobuf[11] << 8;
                    memcpy(&zpos, iobuf + 16, 4);
                    if (iobuf[0] != 'P' || iobuf[1] != 'K' || iobuf[2] != 5 || iobuf[3] != 6) nm = 0;
                } else if (st.size != 0x2000 && st.size != 0x4000) nm = 0;
                for (m = 0; m < nm; m++) {
                    color = acia = 0; prev = 0; rv = 0; c0 = c1 = 0;
                    if (zip) {
                        esx_f_seek(dh, zpos, ESX_SEEK_SET);
                        esx_f_read(dh, iobuf, 46);
                        memcpy(&zcrc, iobuf + 16, 4);
                        memcpy(&zsz, iobuf + 24, 4);
                        zpos += 46 + iobuf[28] + (iobuf[30] | iobuf[31] << 8) + (iobuf[32] | iobuf[33] << 8);
                    } else {
                        zsz = st.size;
                        for (zcrc = 0, done = 0; (n = esx_f_read(dh, iobuf, sizeof iobuf)) > 0; done += n) {
                            zcrc = crc32_update(zcrc, iobuf, n);
                            if (!done) {
                                c0 = iobuf[0]; c1 = iobuf[1];
                                for (x = 0; x < 1000; x++) if (!memcmp(iobuf + x, "COLOR", 5)) color = 1;
                            }
                            rv = iobuf[n - 2];
                            if (zsz == 0x4000) for (x = 0; x < n; x++) { if (prev == 0xFF && iobuf[x] == 6) acia = 1; prev = iobuf[x]; }
                        }
                    }
                    for (j = 0, r = -1, unk = 1; j < sizeof rt / sizeof rt[0]; j++)
                        if (rt[j].crc == zcrc && zsz == (uint32_t)rt[j].sz << 8) {
                            r = rt[j].r & RBAD ? -1 : rt[j].r; unk = 0;
                            break;
                        }
                    if (unk && !zip) {          /* not in the table: what the machines themselves look for */
                        if (c0 == 'D' && c1 == 'K') r = color ? R_DISK : R_DDOS;
                        else if (zsz == 0x4000) r = rv < 0x80 ? -1 : rv >= 0xC0 ? R_D64B : acia ? R_D64A : R_D32;
                        else if (c0 == 'E' && c1 == 'X') r = R_EXT;
                        else if (color && rv >= 0xA0 && rv < 0xC0) r = R_COLOR;
                    }
                    if (r < 0 || in.rom[r] || in.pkg[r < R_COLOR ? 0 : 1] != P_GOOD) continue;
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
        flow_view(&f, &v);
        bar = v.bar;
        ui_draw(&v, bar);
        if (f.screen == S_WORK) {
            /* the placeholder work: each line is "done" in turn; a scenario's outcome comes after line 1 */
            for (i = 0; i < step; i++) ui_tick(2 + i);
            for (n = 0, j = 0; v.body[j]; j++) n += v.body[j] == '\n';
            while (step < n) {
                for (k = 0; k < 30 && !broke; k++) {
                    z80_delay_ms(20);
                    if (ui_key() == A_BREAK) broke = 1;
                }
                if (broke) { broke = 0; flow_answer(&f, A_BREAK); break; }
                ui_tick(2 + step);
                step++;
                if (step == 1 && !fired) {
                    fired = 1;
                    if (in.work == W_FAILURE || in.work == W_UNDO_FAILS) { flow_event(&f, EV_FAIL); break; }
                    if (in.work == W_BREAK_YES || in.work == W_BREAK_NO) {
                        flow_answer(&f, A_BREAK);
                        auto_key = in.work == W_BREAK_YES ? 1 : 2;
                        break;
                    }
                }
            }
            if (f.screen == S_WORK && step >= n) flow_event(&f, EV_DONE);
            continue;
        }
        for (;;) {
            k = auto_key ? auto_key : ui_key();
            auto_key = 0;
            if (!k) continue;
            if (k == A_UP || k == A_DOWN) {
                for (i = bar + (k == A_DOWN ? 1 : -1); i >= 0 && i < v.nitem && v.item[i].dim; i += (k == A_DOWN ? 1 : -1)) ;
                if (i >= 0 && i < v.nitem) { bar = i; ui_draw(&v, bar); }
                continue;
            }
            if (k == A_ENTER && v.nitem) k = bar + 1;
            if (k >= 1 && k <= 9 && (k > v.nitem || v.item[k - 1].dim)) continue;
            if (flow_answer(&f, k)) break;
        }
        if (f.want) {           /* the file chooser: not built yet.  TEST, browser=ok: it chooses the slot's standard file */
            n = f.want - 1;
            j = 0;
#ifdef TEST
            if (in.browser_ok) {
                strcpy(ch.file[n], rom_file[n]); ch.member[n] = ZIP_NONE; ch.kept[n] = 0;
                j = 1;
            }
#endif
            flow_rom(&f, n, j);
        }
    }
    ZXN_WRITE_REG(REG_MMU3, mmu3);
    return 0;
}
