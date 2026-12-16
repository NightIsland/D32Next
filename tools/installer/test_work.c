/* test_work.c - host test of work.c (the unzip, the inflate, the steps of screen 4) against a fake file system:
   zips made with zlib (tools/installer/mktestzips.py: build/tz), every job, every ROM source, BREAK at every poll and a
   failed write at every changing operation (the undo must leave the card exactly as before), and the real test zips. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "flow.h"
#include "journal.h"
#include "work.h"
#include "crc.h"
#include "ui.h"
#include "winmap.h"

struct ustate umem_u;
struct sstate umem_s;
struct win win_mem;
unsigned char wline;
unsigned dotm[2];
const char *const rom_file[R_COUNT] = { "d32.rom", "d64_1.rom", "d64_2.rom", "ddos10.rom", "bas13.rom", "extbas11.rom", "disk11.rom" };

#define NF 400
static struct { char path[100]; int used, dir; unsigned char *data; long size; } fs[NF];
static struct { int idx, used; long pos; int n; } hd[8];
static int failat, nops, checks, failed;
static int dotst;                               /* before the run: 0 no C:/dot, 1 C:/dot (with another file), 2 and the user's FIXCAS */
static const char *tz = "build/tz";

static int find(const char *p) { int i; for (i = 0; i < NF; i++) if (fs[i].used && !strcmp(fs[i].path, p)) return i; return -1; }
static int parent_ok(const char *p)
{
    char t[100]; char *s;
    strcpy(t, p); s = strrchr(t, '/');
    if (!s) return 0;
    *s = 0;
    return !strcmp(t, "C:") || (find(t) >= 0 && fs[find(t)].dir);
}
static int add(const char *p, int dir, const void *data, long size)
{
    int i;
    if (find(p) >= 0 || !parent_ok(p)) return -1;
    for (i = 0; i < NF && fs[i].used; i++);
    if (i == NF) { printf("fake fs full\n"); exit(2); }
    fs[i].used = 1; fs[i].dir = dir; strcpy(fs[i].path, p);
    fs[i].size = size; fs[i].data = malloc(size + 1);
    if (data) memcpy(fs[i].data, data, size);
    fs[i].data[size] = 0;
    return i;
}
static void adds(const char *p, const char *s) { add(p, 0, s, strlen(s)); }
static int fault(void) { nops++; return failat && nops == failat; }
static void loadhost(const char *fsp, const char *hp)
{
    FILE *f = fopen(hp, "rb"); long n; unsigned char *b;
    if (!f) { printf("cannot open %s (run make test)\n", hp); exit(2); }
    fseek(f, 0, SEEK_END); n = ftell(f); fseek(f, 0, SEEK_SET);
    b = malloc(n + 1); if (fread(b, 1, n, f) != (size_t)n) exit(2); fclose(f);
    add(fsp, 0, b, n); free(b);
}

int jf_open(const char *p, int mode)
{
    int h, x = find(p);
    if (!(mode & 8) ? x < 0 : (x < 0 && (fault() || (x = add(p, 0, "", 0)) < 0))) return -1;
    if (x >= 0 && fs[x].dir) return -1;
    for (h = 0; h < 8 && hd[h].used; h++);
    if (h == 8) { printf("handles used up\n"); exit(2); }
    hd[h].used = 1; hd[h].idx = x; hd[h].pos = mode & 8 ? fs[x].size : 0;
    return h;
}
int jf_read(int h, void *b, unsigned n)
{
    long r = fs[hd[h].idx].size - hd[h].pos;
    if (r > (long)n) r = n;
    if (r < 0) r = 0;
    memcpy(b, fs[hd[h].idx].data + hd[h].pos, r); hd[h].pos += r;
    return (int)r;
}
int jf_write(int h, const void *b, unsigned n)
{
    int x = hd[h].idx;
    if (fault()) return -1;
    if (hd[h].pos + n > fs[x].size) fs[x].data = realloc(fs[x].data, hd[h].pos + n + 1);
    memcpy(fs[x].data + hd[h].pos, b, n); hd[h].pos += n;
    if (hd[h].pos > fs[x].size) fs[x].size = hd[h].pos;
    fs[x].data[fs[x].size] = 0;
    return 0;
}
int jf_seek(int h, long pos) { hd[h].pos = pos; return 0; }
void jf_close(int h) { hd[h].used = 0; }
int jf_exists(const char *p) { return find(p) >= 0; }
long jf_size(int h) { return fs[hd[h].idx].size; }
static const char *cwd = "C:/";                 /* what jf_cwd says: where INSTALL.NEX started */
int jf_cwd(char *d) { strcpy(d, cwd); return 0; }
static int nth(const char *dir, int k, char *name, int *isdir)
{
    int i, n = strlen(dir);
    for (i = 0; i < NF; i++)
        if (fs[i].used && !strncmp(fs[i].path, dir, n) && fs[i].path[n] == '/' && !strchr(fs[i].path + n + 1, '/') && k-- == 0) {
            strcpy(name, fs[i].path + n + 1); name[13] = 0; *isdir = fs[i].dir; return 1;
        }
    return 0;
}
int jf_dopen(const char *dir)
{
    int h, x = find(dir);
    if (x < 0 || !fs[x].dir) return -1;
    for (h = 0; h < 8 && hd[h].used; h++);
    hd[h].used = 1; hd[h].idx = x; hd[h].n = 0;
    return h;
}
int jf_dnext(int h, char *name, int *isdir) { return nth(fs[hd[h].idx].path, hd[h].n++, name, isdir); }
void jf_dclose(int h) { hd[h].used = 0; }
int jf_first(const char *dir, char *name, int *isdir)
{
    int x = find(dir);
    if (x < 0 || !fs[x].dir) return -1;
    return nth(dir, 0, name, isdir);
}
int jf_rename(const char *a, const char *b)
{
    int x = find(a);
    if (fault() || x < 0 || find(b) >= 0 || !parent_ok(b)) return -1;
    if (fs[x].dir) {                                    /* a folder moves with all in it */
        int i, n = strlen(a);
        char t[100];
        for (i = 0; i < NF; i++)
            if (fs[i].used && i != x && !strncmp(fs[i].path, a, n) && fs[i].path[n] == '/') { strcpy(t, b); strcat(t, fs[i].path + n); strcpy(fs[i].path, t); }
    }
    strcpy(fs[x].path, b);
    return 0;
}
int jf_unlink(const char *p)
{
    int x = find(p);
    if (fault() || x < 0 || fs[x].dir) return -1;
    fs[x].used = 0; free(fs[x].data);
    return 0;
}
int jf_mkdir(const char *p) { return fault() ? -1 : add(p, 1, 0, 0) < 0 ? -1 : 0; }
int jf_rmdir(const char *p)
{
    char n[40]; int d, x = find(p);
    if (fault() || x < 0 || !fs[x].dir || jf_first(p, n, &d) != 0) return -1;
    fs[x].used = 0;
    return 0;
}

int uz_call(int core, unsigned member, const char *zip, const char *dest)
{
    strcpy(umem_u.zip, zip); strcpy(umem_u.dest, dest); umem_u.core = core; umem_u.member = member;
    return uz_run();
}
static unsigned char ring[32768];
void win_move(int put, unsigned w, unsigned char *b, unsigned n)
{
    while (n--) { if (put) ring[w] = *b++; else *b++ = ring[w]; w = (w + 1) & 0x7FFF; }
}
static int keycalls, breakat, askans, asks, ticks;
int ui_key(void) { return ++keycalls == breakat ? A_BREAK : 0; }
int work_ask(void) { asks++; return askans; }
void ui_status(int row, const char *s) { (void)row; (void)s; }
void ui_tick(int row) { (void)row; ticks++; }

/* everything outside C:/tmp as a string of path, size and a hash of the content */
static char *snapshot(void)
{
    static char out[40000];
    int i, j, o[NF], n = 0;
    unsigned h; long k;
    out[0] = 0;
    for (i = 0; i < NF; i++) if (fs[i].used && strncmp(fs[i].path, "C:/tmp", 6)) o[n++] = i;
    for (i = 0; i < n; i++) for (j = i + 1; j < n; j++) if (strcmp(fs[o[j]].path, fs[o[i]].path) < 0) { int t = o[i]; o[i] = o[j]; o[j] = t; }
    for (i = 0; i < n; i++) {
        for (h = 2166136261u, k = 0; !fs[o[i]].dir && k < fs[o[i]].size; k++) h = (h ^ fs[o[i]].data[k]) * 16777619u;
        sprintf(out + strlen(out), "%s%s %ld %08x;", fs[o[i]].path, fs[o[i]].dir ? "/" : "", fs[o[i]].size, h);
    }
    return out;
}

#define D(p) (find(p) >= 0 ? (char *)fs[find(p)].data : "(missing)")
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("FAIL line %d: %s\n", __LINE__, #c); } } while (0)
#define ORDER (*(struct order *)SA_AT(ord))

static void reset(void)
{
    int i;
    for (i = 0; i < NF; i++) { if (fs[i].used) free(fs[i].data); fs[i].used = 0; }
    memset(hd, 0, sizeof hd); failat = nops = 0; keycalls = breakat = asks = ticks = 0; askans = 1;
    add("C:", 1, 0, 0); fs[0].used = 1;
    add("C:/machines", 1, 0, 0);
    add("C:/start", 1, 0, 0);
    memset(&umem_u, 0, sizeof umem_u); memset(&umem_s, 0, sizeof umem_s);
}

/* what main reads in C5: 1 + the central directory entry of FIXCAS.DOT in the zip at path (0 = none) */
static unsigned dotidx(const char *path)
{
    unsigned char *d = fs[find(path)].data, *e;
    long n = fs[find(path)].size;
    unsigned i, ne = d[n - 12] | d[n - 11] << 8;

    e = d + (d[n - 6] | d[n - 5] << 8 | d[n - 4] << 16);
    for (i = 0; i < ne; i++, e += 46 + (e[28] | e[29] << 8) + (e[30] | e[31] << 8) + (e[32] | e[33] << 8))
        if (e[28] == 10 && !memcmp(e + 46, "FIXCAS.DOT", 10)) return i + 1;
    return 0;
}

/* the packages beside INSTALL.NEX, the ROM files, and what the order says */
enum { NEW, OLD };
static void setup(int dragon, int coco, int state)
{
    char p[200];
    int k;
    reset();
    sprintf(p, "%s/D32Next-1.2-Dragon.zip", tz); loadhost("C:/start/D32Next-1.2-Dragon.zip", p);
    sprintf(p, "%s/D32Next-1.2-CoCo.zip", tz); loadhost("C:/start/D32Next-1.2-CoCo.zip", p);
    dotm[0] = dotidx("C:/start/D32Next-1.2-Dragon.zip"); dotm[1] = dotidx("C:/start/D32Next-1.2-CoCo.zip");
    sprintf(p, "%s/roms.zip", tz); loadhost("C:/start/ROMS.ZIP", p);
    sprintf(p, "%s/rom/d32.rom", tz); loadhost("C:/start/D32.ROM", p);
    sprintf(p, "%s/rom/ddos10.rom", tz); loadhost("C:/start/ddos10.rom", p);
    sprintf(p, "%s/rom/bas13.rom", tz); loadhost("C:/start/bas13.rom", p);
    if (state == OLD) {
        add("C:/machines/dragon", 1, 0, 0);
        adds("C:/machines/dragon/core3.bit", "OLD-BIT");
        adds("C:/machines/dragon/VERSION.TXT", "1.1\n");
        adds("C:/machines/dragon/d32next.cfg", "machine=d32\nrom=my.rom\nfoo=1\n");
        adds("C:/machines/dragon/my.rom", "MYROM");
        adds("C:/machines/dragon/mine.txt", "mine");
        adds("C:/machines/dragon/INSTALL.NEX", "NEX");
        adds("C:/machines/dragon/D32Next-1.2-Dragon.zip", "ZIP");
        adds("C:/machines/dragon/d32.rom", "OLDROM");
        add("C:/machines/dragon/carts", 1, 0, 0);
        adds("C:/machines/dragon/carts/USER.ROM", "user");
        add("C:/machines/coco", 1, 0, 0);
        adds("C:/machines/coco/core3.bit", "OLD-COCO");
        adds("C:/machines/coco/d32next.cfg", "machine=coco\nrom=bas.rom\n");
    }
    if (dotst) { add("C:/dot", 1, 0, 0); adds("C:/dot/OTHER", "other"); }
    if (dotst > 1) adds("C:/dot/FIXCAS", "OLDFIX");
    memset(&ORDER, 0, sizeof ORDER);
    ORDER.ch.job[0] = dragon; ORDER.ch.job[1] = coco;
    strcpy(ORDER.str[2], "1.2");
    strcpy(ORDER.str[0], state == OLD ? "1.1" : "-"); strcpy(ORDER.str[1], state == OLD ? "1.1" : "-");
    strcpy(ORDER.str[3], "C:/start/D32Next-1.2-Dragon.zip"); strcpy(ORDER.str[4], "C:/start/D32Next-1.2-CoCo.zip");
    for (k = 0; k < R_COUNT; k++) ORDER.ch.member[k] = ZIP_NONE;
}

/* each file named in the installed MANIFEST.TXT is there with its size and CRC-32; unlisted members are not */
static int verify(int c, const char *cfgsame)
{
    char path[120], base[60], *m, *p, *e, name[40];
    unsigned long size, crc, k;
    int x, ok = 1;
    sprintf(base, "C:/machines/%s", c ? "coco" : "dragon");
    sprintf(path, "%s/MANIFEST.TXT", base);
    x = find(path);
    if (x < 0) return 0;
    m = malloc(fs[x].size + 1); memcpy(m, fs[x].data, fs[x].size); m[fs[x].size] = 0;
    for (p = m; *p; p = *e ? e + 1 : e) {
        for (e = p; *e && *e != '\n'; e++);
        if (sscanf(p, "%39s %lu %lx", name, &size, &crc) != 3) continue;
        if (cfgsame && (!strcmp(name, "d32next.cfg") || !strncmp(name, "carts/", 6))) continue;     /* the user's cfg and carts folder stay */
        sprintf(path, "%s/%s", base, name);
        x = find(path);
        if (x < 0 || (unsigned long)fs[x].size != size || crc32_update(0, fs[x].data, fs[x].size) != crc) { printf("  bad or missing %s\n", path); ok = 0; }
    }
    free(m);
    sprintf(path, "%s/extra.txt", base);
    for (k = 0; k < 1; k++) if (find(path) >= 0) ok = 0;
    return ok;
}

/* C:/dot/FIXCAS is the package's FIXCAS.DOT (once, whatever the cores), the user's old one is in nobody's way: gone with the move (it is in tmp, deleted) */
static int fixcas(void)
{
    char p[200];
    int x = find("C:/dot/FIXCAS"), n = 0;
    FILE *f;
    unsigned char *b;
    sprintf(p, "%s/FIXCAS.DOT", tz);
    f = fopen(p, "rb");
    if (!f || x < 0) return 0;
    b = malloc(fs[x].size + 1);
    n = fread(b, 1, fs[x].size + 1, f);
    fclose(f);
    n = n == fs[x].size && !memcmp(b, fs[x].data, n);
    free(b);
    return n;
}

/* run the work; on a stop or a failure the undo, and then the card must be as it was */
static int run(const char *before)
{
    int pre = find("C:/tmp") >= 0, r = work_run();
    char jv[2][14];
    if (r != W_OK) {
        CHECK(j_recover(jv) != J_UNDO_FAILS);
        CHECK((find("C:/tmp") >= 0) == pre);                  /* C:/tmp is gone after an undo only if this run made it */
        if (before) { if (strcmp(before, snapshot())) { failed++; checks++; { const char *a = before, *b = snapshot(); while (*a == *b) { a++; b++; } printf("FAIL undo left a different card (result %d, op %d, key %d)\n   before ...%.60s\n   after  ...%.60s\n", r, nops, keycalls, a, b); } } else checks++; }
    }
    return r;
}

int main(int argc, char **argv)
{
    static char before[40000];
    int k, n, r, nk, w, i, lim = 5000;
    char p[200];

    if (argc > 1) tz = argv[1];
    if (argc > 2) lim = atoi(argv[2]);

    /* a new Dragon install: every file of the manifest, the template cfg, a whole new carts folder */
    setup(JOB_INSTALL, 0, NEW);
    CHECK(run(0) == W_OK);
    CHECK(verify(0, 0));
    CHECK(find("C:/tmp/d32next") < 0 && find("C:/machines/dragon/carts/A.ROM") >= 0 && find("C:/machines/dragon/tapes/T.CAS") >= 0);
    CHECK(find("C:/machines/dragon/empty.dat") >= 0 && fs[find("C:/machines/dragon/empty.dat")].size == 0 && find("C:/machines/dragon/empty2.dat") >= 0);
    CHECK(ticks == 3 && wline == 3);                         /* unpacking, installing, tidying up */
    CHECK(dotm[0] == 2 && fixcas() && find("C:/dot") >= 0);                  /* FIXCAS.DOT of the package: C:/dot made, FIXCAS in it */
    CHECK(find("C:/tmp") < 0);                               /* this run made C:/tmp and it is empty again */
    setup(JOB_INSTALL, 0, NEW); add("C:/tmp", 1, 0, 0);
    CHECK(run(0) == W_OK && find("C:/tmp") >= 0 && find("C:/tmp/d32next") < 0);     /* there before: kept */

    /* both cores */
    setup(JOB_INSTALL, JOB_INSTALL, NEW);
    CHECK(run(0) == W_OK);
    CHECK(verify(0, 0) && verify(1, 0) && find("C:/machines/coco/carts/B.ROM") >= 0);
    CHECK(ticks == 5 && fixcas());
    dotst = 2; setup(JOB_INSTALL, 0, NEW); dotst = 0;
    CHECK(run(0) == W_OK && fixcas() && find("C:/dot/OTHER") >= 0 && find("C:/tmp") < 0);     /* a C:/dot of the user's: kept, the old FIXCAS replaced */
    setup(0, JOB_INSTALL, NEW);
    CHECK(run(0) == W_OK && fixcas());                        /* the CoCo zip alone: its FIXCAS.DOT is the same file */

    /* an update over the user's files: the user's stay, the cfg too, existing carts left alone, new folders added */
    setup(JOB_UPDATE, 0, OLD);
    strcpy(before, snapshot());
    CHECK(run(0) == W_OK);
    CHECK(verify(0, "keep"));
    CHECK(!strcmp(D("C:/machines/dragon/d32next.cfg"), "machine=d32\nrom=my.rom\nfoo=1\n"));
    CHECK(find("C:/machines/dragon/my.rom") >= 0 && find("C:/machines/dragon/mine.txt") >= 0 && find("C:/machines/dragon/INSTALL.NEX") >= 0 &&
        find("C:/machines/dragon/D32Next-1.2-Dragon.zip") >= 0 && find("C:/machines/dragon/d32.rom") >= 0);
    CHECK(find("C:/machines/dragon/carts/USER.ROM") >= 0 && find("C:/machines/dragon/carts/A.ROM") < 0 && find("C:/machines/dragon/disks/T.DSK") >= 0);
    CHECK(find("C:/machines/coco/core3.bit") >= 0 && !memcmp((unsigned char *)D("C:/machines/coco/core3.bit"), "OLD-COCO", 8));
    CHECK(!memcmp((unsigned char *)D("C:/machines/dragon/INSTALL.NEX"), "NEX", 3) && !memcmp((unsigned char *)D("C:/machines/dragon/D32Next-1.2-Dragon.zip"), "ZIP", 3));

    /* ROMs: a file, a stored zip member, a deflated zip member, one already in the core folder, an old d32.rom replaced; the cfg merged */
    setup(JOB_UPDATE, 0, OLD);
    ORDER.ch.use[R_D32] = 1; strcpy(ORDER.ch.file[R_D32], "C:/start/D32.ROM");
    ORDER.ch.use[R_DDOS] = 1; strcpy(ORDER.ch.file[R_DDOS], "C:/start/ROMS.ZIP"); ORDER.ch.member[R_DDOS] = 2;          /* members: junk.txt, d32.rom, ddos10.rom (stored) */
    ORDER.ch.use[R_D64A] = 1; strcpy(ORDER.ch.file[R_D64A], "C:/start/ROMS.ZIP"); ORDER.ch.member[R_D64A] = 3;        /* d64_1.rom (deflated) */
    ORDER.ch.use[R_D64B] = 1; strcpy(ORDER.ch.file[R_D64B], "C:/machines/dragon/my.rom");
    strcpy(before, snapshot());
    CHECK(run(0) == W_OK);
    n = find("C:/machines/dragon/d32.rom");
    sprintf(p, "%s/rom/d32.rom", tz);
    CHECK(n >= 0 && fs[n].size == 16384);
    n = find("C:/machines/dragon/ddos10.rom"); CHECK(n >= 0 && fs[n].size == 8192);
    n = find("C:/machines/dragon/d64_1.rom"); CHECK(n >= 0 && fs[n].size == 16384);
    n = find("C:/machines/dragon/d64_2.rom"); CHECK(n >= 0 && fs[n].size == 5 && !memcmp(fs[n].data, "MYROM", 5));
    n = find("C:/machines/dragon/d32next.cfg");
    CHECK(n >= 0 && !strcmp((char *)fs[n].data, "machine=d32\nrom=d32.rom\nfoo=1\nd64rom1=d64_1.rom\nd64rom2=d64_2.rom\ndos=ddos10.rom\n"));
    CHECK(find("C:/machines/dragon/my.rom") >= 0 && find("C:/tmp/d32next") < 0 && verify(0, "keep"));
    CHECK(wline == 4);

    /* ROMs on a new install: the package's d32next.cfg is the base; the CoCo's keys */
    setup(JOB_INSTALL, JOB_INSTALL, NEW);
    ORDER.ch.use[R_D32] = 1; strcpy(ORDER.ch.file[R_D32], "C:/start/D32.ROM");
    ORDER.ch.use[R_COLOR] = 1; strcpy(ORDER.ch.file[R_COLOR], "C:/start/bas13.rom");
    ORDER.ch.use[R_EXT] = 1; strcpy(ORDER.ch.file[R_EXT], "C:/start/ROMS.ZIP"); ORDER.ch.member[R_EXT] = 4;      /* bas13.rom, deliberately */
    CHECK(run(0) == W_OK);
    n = find("C:/machines/dragon/d32next.cfg"); CHECK(n >= 0 && !strcmp((char *)fs[n].data, "machine=d32\nrom=d32.rom\ndos=\nd64rom1=\nd64rom2=\n"));
    n = find("C:/machines/coco/d32next.cfg"); CHECK(n >= 0 && !strcmp((char *)fs[n].data, "machine=coco\nrom=bas13.rom\next=extbas11.rom\ndos=\n"));
    CHECK(find("C:/machines/coco/extbas11.rom") >= 0 && find("C:/machines/coco/bas13.rom") >= 0);

    /* ROMs only: no unpacking, core files untouched, a missing cfg made, kept ROMs not touched, no unpacking line */
    setup(JOB_ROMS, 0, OLD);
    ORDER.ch.use[R_DDOS] = 1; strcpy(ORDER.ch.file[R_DDOS], "C:/start/ddos10.rom");
    ORDER.ch.use[R_D32] = 1; ORDER.ch.kept[R_D32] = 1; strcpy(ORDER.ch.file[R_D32], "C:/machines/dragon/d32.rom");
    strcpy(before, snapshot());
    CHECK(run(0) == W_OK);
    CHECK(!memcmp((unsigned char *)D("C:/machines/dragon/core3.bit"), "OLD-BIT", 7) && !memcmp((unsigned char *)D("C:/machines/dragon/d32.rom"), "OLDROM", 6));
    CHECK(!strcmp(D("C:/machines/dragon/d32next.cfg"), "machine=d32\nrom=my.rom\nfoo=1\ndos=ddos10.rom\n"));
    CHECK(ticks == 2 && wline == 2 && find("C:/dot") < 0);    /* ROMs only: FIXCAS is not touched */
    setup(JOB_ROMS, 0, NEW);
    add("C:/machines/dragon", 1, 0, 0);
    ORDER.ch.use[R_DDOS] = 1; strcpy(ORDER.ch.file[R_DDOS], "C:/start/ddos10.rom");
    CHECK(run(0) == W_OK);
    CHECK(!strcmp(D("C:/machines/dragon/d32next.cfg"), "dos=ddos10.rom\n"));

    /* a ROM that is the standard file in the core folder already: no copy, the key is set */
    setup(JOB_ROMS, 0, OLD);
    ORDER.ch.use[R_D32] = 1; strcpy(ORDER.ch.file[R_D32], "C:/machines/dragon/D32.ROM");
    CHECK(run(0) == W_OK);
    CHECK(!memcmp((unsigned char *)D("C:/machines/dragon/d32.rom"), "OLDROM", 6) && strstr(D("C:/machines/dragon/d32next.cfg"), "rom=d32.rom\n"));

    /* INSTALL.NEX runs from the core folder: a ROM named relative to it ("D32.ROM") is the standard file already: no copy, the key is set */
    cwd = "C:/machines/dragon";
    setup(JOB_ROMS, 0, OLD);
    ORDER.ch.use[R_D32] = 1; strcpy(ORDER.ch.file[R_D32], "D32.ROM");
    strcpy(before, snapshot());
    CHECK(run(0) == W_OK);
    CHECK(!memcmp((unsigned char *)D("C:/machines/dragon/d32.rom"), "OLDROM", 6) && strstr(D("C:/machines/dragon/d32next.cfg"), "rom=d32.rom\n") && find("C:/tmp/d32next") < 0);
    /* the same folder: the file chosen for Dragon 64 is the core folder's d32.rom, which the Dragon 32 slot replaces (moved aside first): read from old/ */
    setup(JOB_ROMS, 0, OLD);
    ORDER.ch.use[R_D32] = 1; strcpy(ORDER.ch.file[R_D32], "C:/start/D32.ROM");
    ORDER.ch.use[R_D64A] = 1; strcpy(ORDER.ch.file[R_D64A], "d32.rom");
    strcpy(before, snapshot());
    CHECK(run(0) == W_OK);
    CHECK(!memcmp((unsigned char *)D("C:/machines/dragon/d64_1.rom"), "OLDROM", 6));
    CHECK(fs[find("C:/machines/dragon/d32.rom")].size == 16384);
    CHECK(strstr(D("C:/machines/dragon/d32next.cfg"), "d64rom1=d64_1.rom\n") != 0 && find("C:/tmp/d32next") < 0);
    cwd = "C:/";

    for (dotst = 0; dotst < 3; dotst++) {                      /* the BREAK and fault sweeps with no C:/dot, C:/dot with a file, and the user's FIXCAS */
    /* BREAK: No goes on; Yes at every poll point, undone to the exact card (an update with ROMs and an install of both) */
    for (w = 0; w < 4; w++) {
        setup(w & 1 ? JOB_INSTALL : JOB_UPDATE, w & 2 ? JOB_UPDATE : 0, w & 1 ? NEW : OLD);
        ORDER.ch.use[R_D32] = 1; strcpy(ORDER.ch.file[R_D32], "C:/start/D32.ROM");
        ORDER.ch.use[R_DDOS] = 1; strcpy(ORDER.ch.file[R_DDOS], "C:/start/ROMS.ZIP"); ORDER.ch.member[R_DDOS] = 2;
        strcpy(before, snapshot());
        askans = 0; breakat = 7;
        CHECK(run(before) == W_OK && asks == 1);               /* No */
        CHECK(w == 0 || (find("C:/tmp/d32next") < 0));
        setup(w & 1 ? JOB_INSTALL : JOB_UPDATE, w & 2 ? JOB_UPDATE : 0, w & 1 ? NEW : OLD);
        ORDER.ch.use[R_D32] = 1; strcpy(ORDER.ch.file[R_D32], "C:/start/D32.ROM");
        ORDER.ch.use[R_DDOS] = 1; strcpy(ORDER.ch.file[R_DDOS], "C:/start/ROMS.ZIP"); ORDER.ch.member[R_DDOS] = 2;
        run(0); nk = keycalls;
        for (k = 1; k <= nk; k++) {
            setup(w & 1 ? JOB_INSTALL : JOB_UPDATE, w & 2 ? JOB_UPDATE : 0, w & 1 ? NEW : OLD);
            ORDER.ch.use[R_D32] = 1; strcpy(ORDER.ch.file[R_D32], "C:/start/D32.ROM");
            ORDER.ch.use[R_DDOS] = 1; strcpy(ORDER.ch.file[R_DDOS], "C:/start/ROMS.ZIP"); ORDER.ch.member[R_DDOS] = 2;
            strcpy(before, snapshot());
            askans = 1; breakat = k;
            r = run(before);
            CHECK(r == W_BREAK_YES || (k == nk && r == W_OK));
        }
        printf("  break sweep %d (dot %d): %d poll points\n", w, dotst, nk);
    }

    /* a failed write, rename, mkdir or create at every changing operation: undone to the exact card */
    for (w = 0; w < 4; w++) {
        setup(w & 1 ? JOB_INSTALL : JOB_UPDATE, w & 2 ? JOB_UPDATE : 0, w & 1 ? NEW : OLD);
        ORDER.ch.use[R_D32] = 1; strcpy(ORDER.ch.file[R_D32], "C:/start/D32.ROM");
        ORDER.ch.use[R_DDOS] = 1; strcpy(ORDER.ch.file[R_DDOS], "C:/start/ROMS.ZIP"); ORDER.ch.member[R_DDOS] = 2;
        run(0); n = nops;
        for (i = 1; i <= n && i <= lim; i++) {
            setup(w & 1 ? JOB_INSTALL : JOB_UPDATE, w & 2 ? JOB_UPDATE : 0, w & 1 ? NEW : OLD);
            ORDER.ch.use[R_D32] = 1; strcpy(ORDER.ch.file[R_D32], "C:/start/D32.ROM");
            ORDER.ch.use[R_DDOS] = 1; strcpy(ORDER.ch.file[R_DDOS], "C:/start/ROMS.ZIP"); ORDER.ch.member[R_DDOS] = 2;
            strcpy(before, snapshot());
            failat = i;
            r = run(before);
            CHECK(r == W_FAILURE || r == W_OK);                  /* W_OK: the failure was in the clean-up or the log, which are not fatal */
            if (r == W_OK) { char *s = snapshot(); CHECK(strstr(s, "C:/machines/dragon/d32next.cfg") != 0); }
        }
        printf("  fault sweep %d (dot %d): %d operations\n", w, dotst, n);
    }

    }
    dotst = 0;

    /* the damaged package: a flipped byte in a member's data is caught by the CRC (or the inflate), and undone */
    setup(JOB_UPDATE, 0, OLD);
    n = find("C:/start/D32Next-1.2-Dragon.zip");
    fs[n].data[3000] ^= 0x55;
    strcpy(before, snapshot());
    r = run(before);
    CHECK(r == W_FAILURE);
    setup(JOB_UPDATE, 0, OLD);                               /* a truncated zip: no directory */
    fs[find("C:/start/D32Next-1.2-Dragon.zip")].size -= 40;
    strcpy(before, snapshot());
    CHECK(run(before) == W_FAILURE);

    /* the real test zips, if they are here: every file of the manifest with its CRC */
    if ((i = fopen("/home/claude/inst-pkg/D32Next-1.2-test-Dragon.zip", "rb") != 0)) {
        setup(JOB_INSTALL, JOB_INSTALL, NEW);
        loadhost("C:/start/real-D.zip", "/home/claude/inst-pkg/D32Next-1.2-test-Dragon.zip");
        loadhost("C:/start/real-C.zip", "/home/claude/inst-pkg/D32Next-1.2-test-CoCo.zip");
        strcpy(ORDER.str[3], "C:/start/real-D.zip"); strcpy(ORDER.str[4], "C:/start/real-C.zip");
        dotm[0] = dotidx("C:/start/real-D.zip"); dotm[1] = dotidx("C:/start/real-C.zip");
        CHECK(run(0) == W_OK);
        CHECK(verify(0, 0) && verify(1, 0));
        CHECK(find("C:/machines/dragon/carts/TESTAUTO.ROM") >= 0 && find("C:/machines/coco/tapes/TESTMC.CAS") >= 0);
    } else printf("  (real test zips not found: skipped)\n");

    printf("work: %d checks, %d failed\n", checks, failed);
    return failed != 0;
}
