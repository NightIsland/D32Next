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
#include "pkgsums.h"

static struct inputs in;
static struct flow f;
static struct view v;

#ifdef TEST
/* key, the values in order (the value's index is the number stored), and the field (set in main) */
static const char *tk[] = { "os", "machines", "journal", "dragon", "coco", "dragon_inst", "coco_inst",
    "space", "work", "undo", "browser", 0 };
static const char *tv[] = { "old,ok", "no,yes", "none,finished,unfinished,undo_fails",
    "good,none,damaged,other", "good,none,damaged,other", "none,older,same,differs,newer",
    "none,older,same,differs,newer", "both,dragon,coco,none", "ok,break_yes,break_no,failure,undo_fails",
    "ok,fails", "cancel,ok" };
static int *tp[11];
static const char *romname[R_COUNT] = { "d32", "d64a", "d64b", "ddos", "color", "ext", "disk" };
#endif

static unsigned dosver;

/* the one status line "<label>NN%" */
static void pct(const char *label, uint32_t done, uint32_t total)
{
    static char s[40];
    int n = (int)(done / (total / 100 + 1)), j;

    strcpy(s, label);
    j = strlen(s);
    if (n > 9) s[j++] = '0' + n / 10;
    s[j++] = '0' + n % 10; s[j++] = '%'; s[j] = 0;
    ui_status(s);
}

int main(void)
{
    unsigned ver;
    unsigned char dh;
    int k, bar, step = 0, auto_key = 0, broke = 0, fired = 0, i, j, n;
#ifdef TEST
    static unsigned char iobuf[1024];     /* TEST: the scenario parse and its tables need the room */
#else
    static unsigned char iobuf[2048];
#endif
    static struct esx_stat st, sf;
    static char path[72];
    const char *a, *b;
    unsigned x, y;
    int cmp, pass, ne, nl, pl;
    uint32_t zcrc, zsz, zpos, cdpos, ptotal, pdone;
    static struct esx_dirent de;
    static char line[40];
    const char *q;
    unsigned char fh;
    uint32_t crc, done, ntot;
    unsigned nd[2], fr;
#ifdef TEST
    char *buf = (char *)iobuf;   /* the scenario file is read before any other use of iobuf */
    static unsigned freeov;      /* free=<KiB>: the free space on C: for the C6 decision */
    char *p, *e, *val;
#endif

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
    in.pkg[0] = in.pkg[1] = in.inst[0] = in.inst[1] = -1;     /* -1: check (a scenario can set it) */
    in.rom[R_D32] = in.rom[R_DDOS] = in.rom[R_COLOR] = 1;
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
                memset(in.rom, 0, sizeof in.rom);
                while (*val) {
                    for (i = 0; i < R_COUNT; i++) if (!strncmp(val, romname[i], strlen(romname[i])) &&
                        (val[strlen(romname[i])] == ',' || !val[strlen(romname[i])])) in.rom[i] = 1;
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
    /* C4: each core's zip beside INSTALL.NEX (the current folder): exact name, size, CRC-32 of the whole file */
    for (i = 0; i < 2; i++) {
        if (in.pkg[i] >= 0) continue;
        in.pkg[i] = P_NONE;
        errno = 0;
        fh = esx_f_open(pkg_name[i], ESX_MODE_OPEN_EXIST | ESX_MODE_READ);
        if (errno) {                /* another version's zip: D32Next-*-Dragon.zip / -CoCo.zip */
            fh = esx_f_opendir(".");
            if (!errno) {
                while (esx_f_readdir(fh, &de)) {
                    for (n = 0; de.name[n]; n++) line[n < 39 ? n : 39] = tolower(de.name[n]);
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
        else if (nd[0] && fr >= nd[0]) in.space = SP_DRAGON;
        else if (nd[1] && fr >= nd[1]) in.space = SP_COCO;
        else in.space = SP_NOTHING;
    }
    flow_init(&f, &in);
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
    }
    return 0;
}
