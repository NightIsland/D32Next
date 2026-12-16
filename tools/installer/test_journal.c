/* test_journal.c - host test of journal.c against a fake file system with fault injection. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "flow.h"
#include "journal.h"
#include "winmap.h"

struct win win_mem;

#define NF 128
static struct { char path[100]; int used, dir; char *data; long size; } fs[NF];
static struct { int idx, used; long pos; } hd[8];
static int failat, nops;        /* the failat-th changing operation fails (0 = none) */
static int checks, failed;

static int find(const char *p) { int i; for (i = 0; i < NF; i++) if (fs[i].used && !strcmp(fs[i].path, p)) return i; return -1; }
static int parent_ok(const char *p)
{
    char t[100]; char *s;
    strcpy(t, p); s = strrchr(t, '/');
    if (!s) return 0;
    *s = 0;
    if (!strcmp(t, "C:")) return 1;
    return find(t) >= 0 && fs[find(t)].dir;
}
static int add(const char *p, int dir, const char *data)
{
    int i;
    if (find(p) >= 0 || !parent_ok(p)) return -1;
    for (i = 0; i < NF && fs[i].used; i++);
    fs[i].used = 1; fs[i].dir = dir; strcpy(fs[i].path, p);
    fs[i].size = data ? (long)strlen(data) : 0;
    fs[i].data = malloc(fs[i].size + 1);
    if (data) memcpy(fs[i].data, data, fs[i].size);
    return i;
}
static int fault(void) { return failat && ++nops == failat; }

int jf_open(const char *p, int mode)
{
    int h, x = find(p);
    if (!(mode & 8) ? x < 0 : (x < 0 && (fault() || (x = add(p, 0, "")) < 0))) return -1;
    if (x >= 0 && fs[x].dir) return -1;
    for (h = 0; h < 8 && hd[h].used; h++);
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
    return 0;
}
int jf_seek(int h, long pos) { hd[h].pos = pos; return 0; }
void jf_close(int h) { hd[h].used = 0; }
int jf_exists(const char *p) { return find(p) >= 0; }
int jf_first(const char *dir, char *name, int *isdir)
{
    int i, x = find(dir), n = strlen(dir);
    if (x < 0 || !fs[x].dir) return -1;
    for (i = 0; i < NF; i++)
        if (fs[i].used && !strncmp(fs[i].path, dir, n) && fs[i].path[n] == '/' && !strchr(fs[i].path + n + 1, '/')) {
            strcpy(name, fs[i].path + n + 1); *isdir = fs[i].dir; return 1;
        }
    return 0;
}
int jf_rename(const char *a, const char *b)
#define DBG 0
{
    int x = find(a);
    if (fault() || x < 0 || find(b) >= 0 || !parent_ok(b) || fs[x].dir) return -1;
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
int jf_mkdir(const char *p) { return fault() ? -1 : add(p, 1, 0) < 0 ? -1 : 0; }
int jf_rmdir(const char *p)
{
    char n[40]; int d, x = find(p);
    if (fault() || x < 0 || !fs[x].dir || jf_first(p, n, &d) != 0) return -1;
    fs[x].used = 0;
    return 0;
}

/* everything outside C:/tmp as one string, sorted by path */
static void snapshot(char *out)
{
    int i, j, o[NF], n = 0;
    out[0] = 0;
    for (i = 0; i < NF; i++) if (fs[i].used && strncmp(fs[i].path, "C:/tmp", 6)) o[n++] = i;
    for (i = 0; i < n; i++) for (j = i + 1; j < n; j++) if (strcmp(fs[o[j]].path, fs[o[i]].path) < 0) { int t = o[i]; o[i] = o[j]; o[j] = t; }
    for (i = 0; i < n; i++) {
        strcat(out, fs[o[i]].path); strcat(out, fs[o[i]].dir ? "/ " : "=");
        if (!fs[o[i]].dir) strncat(out, fs[o[i]].data, fs[o[i]].size);
        strcat(out, ";");
    }
}

#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("FAIL line %d: %s\n", __LINE__, #c); } } while (0)

static void reset(void)
{
    int i;
    for (i = 0; i < NF; i++) { if (fs[i].used) free(fs[i].data); fs[i].used = 0; }
    memset(hd, 0, sizeof hd); failat = nops = 0;
    add("C:", 1, 0) ; fs[0].used = 1;
    add("C:/machines", 1, 0);
    add("C:/machines/dragon", 1, 0);
    add("C:/machines/dragon/media", 1, 0);
    add("C:/machines/dragon/media/disk.dsk", 0, "user disk");
    add("C:/machines/dragon/core3.bit", 0, "OLD-BIT");
    add("C:/machines/dragon/d32mon.bin", 0, "OLD-MON");
    add("C:/machines/dragon/d32.rom", 0, "USER-ROM");
    add("C:/machines/dragon/d32next.cfg", 0, "rom=d32.rom\n");
    add("C:/machines/dragon/keep.txt", 0, "user");
}

/* the work stage, in the order the spec gives: begin, aside, add, rom, cfg, [end] */
static void work(int core_folder_new, int finish)
{
    const char *old[3] = { "1.1", core_folder_new ? "-" : 0 };
    char p[100], q[100];
    int c;

    CHECK(j_begin("1.2", old) == 0);
    for (c = 0; c < 2; c++) {
        const char *cn = c ? "coco" : "dragon";
        if (!old[c]) continue;
        sprintf(p, "C:/machines/%s", cn);
        if (c == 1) { CHECK(j_log("dir", 1, "") == 0); add(p, 1, 0); }
        sprintf(p, "C:/tmp/d32next/new/%s/core3.bit", cn); add(p, 0, c ? "COCO-BIT" : "NEW-BIT");
        sprintf(p, "C:/tmp/d32next/new/%s/d32mon.bin", cn); add(p, 0, "NEW-MON");
        if (c == 0) {
            CHECK(j_log("mv ", 0, "core3.bit") == 0);
            CHECK(jf_rename("C:/machines/dragon/core3.bit", "C:/tmp/d32next/old/dragon/core3.bit") == 0);
            CHECK(j_log("mv ", 0, "d32mon.bin") == 0);
            CHECK(jf_rename("C:/machines/dragon/d32mon.bin", "C:/tmp/d32next/old/dragon/d32mon.bin") == 0);
        }
        CHECK(j_log("add", c, "core3.bit") == 0);
        sprintf(p, "C:/tmp/d32next/new/%s/core3.bit", cn); sprintf(q, "C:/machines/%s/core3.bit", cn);
        CHECK(jf_rename(p, q) == 0);
        CHECK(j_log("add", c, "d32mon.bin") == 0);
        sprintf(p, "C:/tmp/d32next/new/%s/d32mon.bin", cn); sprintf(q, "C:/machines/%s/d32mon.bin", cn);
        CHECK(jf_rename(p, q) == 0);
        if (c == 0) {                   /* a ROM replaces the user's file; a new folder; the cfg */
            CHECK(j_log("mv ", 0, "d32.rom") == 0);
            CHECK(jf_rename("C:/machines/dragon/d32.rom", "C:/tmp/d32next/old/dragon/d32.rom") == 0);
            CHECK(j_log("rom", 0, "d32.rom") == 0);
            add("C:/machines/dragon/d32.rom", 0, "COPIED-ROM");
            CHECK(j_log("dir", 0, "newdir") == 0);
            add("C:/machines/dragon/newdir", 1, 0);
        }
        if (c == 0) {
            CHECK(j_log("mv ", 0, "d32next.cfg") == 0);
            CHECK(jf_rename("C:/machines/dragon/d32next.cfg", "C:/tmp/d32next/old/dragon/d32next.cfg") == 0);
        }
        CHECK(j_log("cfg", c, "d32next.cfg") == 0);
        sprintf(q, "C:/machines/%s/d32next.cfg", cn);
        add(q, 0, "rom=d32.rom\nnew=1\n");
    }
    if (finish) j_finish();
}

/* FIXCAS (core 2, journal letter T = C:/dot): pre 0 no C:/dot, 1 a C:/dot with a file of the user's, 2 and the user's FIXCAS */
static void dotpre(int pre)
{
    if (pre) { add("C:/dot", 1, 0); add("C:/dot/OTHER", 0, "other"); }
    if (pre > 1) add("C:/dot/FIXCAS", 0, "OLD-FIX");
}
static void dotwork(int finish)
{
    const char *old[3] = { "1.1", 0, "" };

    CHECK(j_begin("1.2", old) == 0);
    if (find("C:/dot") < 0) { CHECK(j_log("dir", 2, "") == 0); add("C:/dot", 1, 0); }
    add("C:/tmp/d32next/new/dot/FIXCAS", 0, "NEW-FIX");
    if (find("C:/dot/FIXCAS") >= 0) {
        CHECK(j_log("mv ", 2, "FIXCAS") == 0);
        CHECK(jf_rename("C:/dot/FIXCAS", "C:/tmp/d32next/old/dot/FIXCAS") == 0);
    }
    CHECK(j_log("add", 2, "FIXCAS") == 0);
    CHECK(jf_rename("C:/tmp/d32next/new/dot/FIXCAS", "C:/dot/FIXCAS") == 0);
    if (finish) j_finish();
}

int main(void)
{
    static char before[8192], after[8192], jv[2][14];
    int k, n, r;

    /* no folder: nothing found, nothing touched */
    reset(); snapshot(before);
    CHECK(j_recover(jv) == J_NONE_FOUND); snapshot(after); CHECK(!strcmp(before, after)); CHECK(jv[0][0] == 0 && jv[1][0] == 0);

    /* folder without a journal: deleted */
    reset(); add("C:/tmp", 1, 0); add("C:/tmp/d32next", 1, 0); add("C:/tmp/d32next/new", 1, 0); add("C:/tmp/d32next/new/x", 0, "junk");
    CHECK(j_recover(jv) == J_FINISHED); CHECK(find("C:/tmp/d32next") < 0); CHECK(find("C:/tmp") >= 0);

    /* finished: the new install stays, the folder goes */
    reset(); work(0, 1); snapshot(before);
    CHECK(find("C:/tmp/d32next") < 0);
    CHECK(!strstr(before, "OLD-BIT") && strstr(before, "NEW-BIT") && strstr(before, "new=1"));
    work(0, 0); CHECK(j_log("end", 0, "") == 0);
    CHECK(j_recover(jv) == J_FINISHED); CHECK(find("C:/tmp/d32next") < 0);

    /* C:/tmp: removed with the work folder only when this run made it and nothing else is in it */
    reset(); work(0, 1);                                                /* made by the run, empty at the end: gone */
    CHECK(find("C:/tmp") < 0);
    reset(); add("C:/tmp", 1, 0); work(0, 1);                           /* there before: kept */
    CHECK(find("C:/tmp") >= 0 && find("C:/tmp/d32next") < 0);
    reset(); { const char *old[3] = { "1.1", 0 }; j_begin("1.2", old); add("C:/tmp/other.txt", 0, "o"); j_finish(); }   /* made, not empty at the end: kept */
    CHECK(find("C:/tmp") >= 0 && find("C:/tmp/other.txt") >= 0 && find("C:/tmp/d32next") < 0);
    reset(); work(1, 0);                                                /* the undo of the same run (BREAK, failure) */
    CHECK(find("C:/tmp") >= 0); CHECK(j_recover(jv) == J_UNFINISHED); CHECK(find("C:/tmp") < 0);
    reset(); add("C:/tmp", 1, 0); work(1, 0);
    CHECK(j_recover(jv) == J_UNFINISHED); CHECK(find("C:/tmp") >= 0 && find("C:/tmp/d32next") < 0);
    reset(); work(0, 0); add("C:/tmp/other.txt", 0, "o");               /* crash, then C3: undone, the folder gone, tmp kept (not empty) */
    CHECK(j_recover(jv) == J_UNFINISHED); CHECK(find("C:/tmp") >= 0 && find("C:/tmp/d32next") < 0);
    CHECK(jf_unlink("C:/tmp/other.txt") == 0);
    reset(); work(0, 0); CHECK(j_log("end", 0, "") == 0);               /* crash between "end" and the delete: C3 still removes tmp */
    CHECK(j_recover(jv) == J_FINISHED); CHECK(find("C:/tmp") < 0);

    /* round trip, Dragon update plus a CoCo new install: undo restores exactly */
    reset(); snapshot(before); work(1, 0);
    snapshot(after); CHECK(strcmp(before, after));
    CHECK(find("C:/machines/coco/core3.bit") >= 0 && find("C:/machines/dragon/newdir") >= 0);
    CHECK(j_recover(jv) == J_UNFINISHED);
    snapshot(after); CHECK(!strcmp(before, after));
    CHECK(find("C:/tmp/d32next") < 0 && find("C:/machines/coco") < 0 && find("C:/machines/dragon/newdir") < 0);
    CHECK(!strcmp(jv[0], "1.1") && !strcmp(jv[1], "-"));
    CHECK(j_recover(jv) == J_NONE_FOUND);

    /* each action type alone */
    {
        static const char *const v[] = { "mv ", "add", "rom", "cfg", "dir" };
        const char *old[3] = { "1.1", 0 };
        for (k = 0; k < 5; k++) {
            reset(); if (k == 3) jf_unlink("C:/machines/dragon/d32next.cfg");
            snapshot(before); CHECK(j_begin("1.2", old) == 0);
            CHECK(j_log(v[k], 0, k == 4 ? "sub" : k == 0 ? "d32.rom" : k == 3 ? "d32next.cfg" : "new.bin") == 0);
            if (k == 0) CHECK(jf_rename("C:/machines/dragon/d32.rom", "C:/tmp/d32next/old/dragon/d32.rom") == 0);
            if (k == 1 || k == 2) add("C:/machines/dragon/new.bin", 0, "ADDED");
            if (k == 3) {   /* a cfg with no old one: just removed */
                add("C:/machines/dragon/d32next.cfg", 0, "new");
            }
            if (k == 4) add("C:/machines/dragon/sub", 1, 0);
            CHECK(j_recover(jv) == J_UNFINISHED);
            snapshot(after); CHECK(!strcmp(before, after)); CHECK(!strcmp(jv[0], "1.1"));
        }
    }

    /* rule: add/rom/cfg of a name that exists is refused; the user's file survives */
    {
        const char *old[3] = { "1.1", 0 };
        reset(); snapshot(before); j_begin("1.2", old);
        CHECK(j_log("add", 0, "keep.txt") != 0); CHECK(j_log("rom", 0, "d32.rom") != 0); CHECK(j_log("cfg", 0, "d32next.cfg") != 0);
        CHECK(j_log("mv ", 0, "keep.txt") == 0);       /* mv needs no free name */
        CHECK(jf_rename("C:/machines/dragon/keep.txt", "C:/tmp/d32next/old/dragon/keep.txt") == 0);
        CHECK(j_log("add", 0, "keep.txt") == 0);       /* now free */
        add("C:/machines/dragon/keep.txt", 0, "new");
        CHECK(j_recover(jv) == J_UNFINISHED); snapshot(after); CHECK(!strcmp(before, after));
        reset(); snapshot(before); j_begin("1.2", old);
        CHECK(j_log("add", 0, "keep.txt") != 0);
        CHECK(j_recover(jv) == J_FINISHED); snapshot(after); CHECK(!strcmp(before, after)); CHECK(find("C:/machines/dragon/keep.txt") >= 0);
    }

    /* both cores in the run, changes only in the Dragon: no line for the CoCo; a 13-character version fits jv; a long name is refused */
    {
        const char *old[3] = { "1.1", "1234567890abc" };
        reset(); snapshot(before); j_begin("1.2", old);
        CHECK(j_log("mv ", 0, "d32.rom") == 0); jf_rename("C:/machines/dragon/d32.rom", "C:/tmp/d32next/old/dragon/d32.rom");
        CHECK(j_recover(jv) == J_UNFINISHED); CHECK(!strcmp(jv[0], "1.1") && !jv[1][0]);
        snapshot(after); CHECK(!strcmp(before, after));
        reset(); j_begin("1.2", old); CHECK(j_log("dir", 1, "sub") == 0);
        CHECK(j_recover(jv) == J_UNFINISHED); CHECK(!jv[0][0] && !strcmp(jv[1], "1234567890abc"));
        reset(); j_begin("1.2", old); CHECK(j_log("mv ", 0, "123456789.abcde") != 0); CHECK(j_log("add", 0, "1234567890.abc") != 0);
        CHECK(j_log("add", 0, "1234567.89ab") == 0);
        j_recover(jv);
    }

    /* the folder delete stays inside C:/tmp/d32next: other things in C:/tmp survive (unfinished, finished, no journal) */
    for (k = 0; k < 3; k++) {
        reset(); add("C:/tmp", 1, 0); add("C:/tmp/other.txt", 0, "o"); add("C:/tmp/otherdir", 1, 0); add("C:/tmp/otherdir/x", 0, "x");
        work(0, k == 1); if (k == 2) { jf_unlink("C:/tmp/d32next/journal.txt"); }
        if (k != 1) CHECK(j_recover(jv) != J_NONE_FOUND);
        CHECK(find("C:/tmp/d32next") < 0 && find("C:/tmp") >= 0 && find("C:/tmp/other.txt") >= 0 && find("C:/tmp/otherdir/x") >= 0);
    }

    /* a dir that got the user's files meanwhile is kept, not an error */
    reset(); { const char *old[3] = { "1.1", 0 }; j_begin("1.2", old); j_log("dir", 0, "sub"); add("C:/machines/dragon/sub", 1, 0); add("C:/machines/dragon/sub/u.txt", 0, "u"); }
    CHECK(j_recover(jv) == J_UNFINISHED); CHECK(find("C:/machines/dragon/sub/u.txt") >= 0 && find("C:/tmp/d32next") < 0);

    /* an undo that stops at every possible operation leaves the journal; the next run finishes it */
    for (n = 1; n < 80; n++) {
        reset(); snapshot(before); work(1, 0);
        failat = n; nops = 0;
        r = j_recover(jv);
        if (r != J_UNDO_FAILS && failat > nops) break;        /* n is past the last operation */
        if (r == J_UNDO_FAILS) {
            CHECK(find("C:/tmp/d32next/journal.txt") >= 0);
            failat = 0;
            r = j_recover(jv); if (r != J_UNFINISHED) printf("n=%d second run %d\n", n, r); CHECK(r == J_UNFINISHED);
            CHECK(find("C:/tmp") < 0);                  /* the "tmp" record survived the stop: the next run removes C:/tmp too */
        }
        snapshot(after); if (strcmp(before, after)) printf("n=%d r=%d\n%s\n%s\n", n, r, before, after); CHECK(!strcmp(before, after));
    }
    CHECK(n > 8);
    printf("undo stopped at %d operations, each finished by a second run\n", n - 1);

    /* a power cut: the last record cut short (the change it names was never made) */
    reset(); snapshot(before); work(1, 0); j_log("add", 0, "zzz.bin");
    { int x = find("C:/tmp/d32next/journal.txt"); fs[x].size -= 7; }
    CHECK(j_recover(jv) == J_UNFINISHED); snapshot(after); CHECK(!strcmp(before, after));
    /* cut in the header: no change recorded, the folder is just deleted */
    reset(); snapshot(before); { const char *old[3] = { "1.1", 0 }; j_begin("1.2", old); }
    { int x = find("C:/tmp/d32next/journal.txt"); fs[x].size = 30; }
    CHECK(j_recover(jv) == J_FINISHED); snapshot(after); CHECK(!strcmp(before, after)); CHECK(find("C:/tmp/d32next") < 0);
    /* a cut "end" record: counts as unfinished, the old core comes back */
    reset(); snapshot(before); work(0, 0); j_log("end", 0, "");
    { int x = find("C:/tmp/d32next/journal.txt"); fs[x].size -= 3; }
    CHECK(j_recover(jv) == J_UNFINISHED); snapshot(after); CHECK(!strcmp(before, after));

    /* an "add" naming a folder (a whole subfolder moved in from new/): the undo removes the folder with all in it */
    reset(); snapshot(before);
    { const char *old[3] = { "1.1", 0 }; j_begin("1.2", old); }
    CHECK(j_log("add", 0, "carts") == 0);                    /* the folder is in place (moved whole) */
    add("C:/machines/dragon/carts", 1, 0); add("C:/machines/dragon/carts/A.ROM", 0, "a"); add("C:/machines/dragon/carts/sub", 1, 0);
    CHECK(find("C:/machines/dragon/carts/A.ROM") >= 0);
    CHECK(j_recover(jv) == J_UNFINISHED); snapshot(after); CHECK(!strcmp(before, after));

    /* FIXCAS in C:/dot: finished stays; undone, the card is as it was (C:/dot made by the run is removed again, the user's C:/dot and FIXCAS come back) */
    for (k = 0; k < 3; k++) {
        reset(); dotpre(k); dotwork(1);
        CHECK(find("C:/tmp") < 0 && !strcmp((char *)fs[find("C:/dot/FIXCAS")].data, "NEW-FIX") && (find("C:/dot/OTHER") >= 0) == (k > 0));
        reset(); dotpre(k); snapshot(before); dotwork(0);
        CHECK(strstr((char *)fs[find("C:/tmp/d32next/journal.txt")].data, "dir T ") != 0 || k > 0);
        CHECK(strstr((char *)fs[find("C:/tmp/d32next/journal.txt")].data, "mv  T FIXCAS") != 0 || k < 2);
        CHECK(strstr((char *)fs[find("C:/tmp/d32next/journal.txt")].data, "add T FIXCAS") != 0);
        CHECK(!strstr((char *)fs[find("C:/tmp/d32next/journal.txt")].data, "old T") && strstr((char *)fs[find("C:/tmp/d32next/journal.txt")].data, "old D 1.1"));   /* old records for cores 0/1 only */
        snapshot(after); CHECK(strcmp(before, after));
        CHECK(j_recover(jv) == J_UNFINISHED);
        snapshot(after); CHECK(!strcmp(before, after)); CHECK((find("C:/dot") >= 0) == (k > 0));
        CHECK(k < 2 || !strcmp((char *)fs[find("C:/dot/FIXCAS")].data, "OLD-FIX"));
        CHECK(find("C:/tmp") < 0 && !jv[0][0] && !jv[1][0]);        /* no core had a change: no version line */
        for (n = 1; n < 80; n++) {                                  /* an undo that stops at every operation, finished by a second run */
            reset(); dotpre(k); snapshot(before); dotwork(0);
            failat = n; nops = 0;
            r = j_recover(jv);
            if (r != J_UNDO_FAILS && failat > nops) break;
            failat = 0;
            if (r == J_UNDO_FAILS) CHECK(j_recover(jv) == J_UNFINISHED);
            snapshot(after); CHECK(!strcmp(before, after));
        }
        CHECK(n > 4);
        reset(); dotpre(k); snapshot(before); dotwork(0);           /* a crash before the add record: the user's FIXCAS (moved aside) comes back */
        { int x = find("C:/tmp/d32next/journal.txt"); fs[x].size -= 7; }
        jf_rename("C:/dot/FIXCAS", "C:/tmp/d32next/new/dot/FIXCAS");
        CHECK(j_recover(jv) == (k == 1 ? J_FINISHED : J_UNFINISHED));   /* k 1: the cut add was the only change */ snapshot(after); CHECK(!strcmp(before, after));
    }

    /* a failing append (card full) is reported */
    reset(); { const char *old[3] = { "1.1", 0 }; j_begin("1.2", old); failat = 1; nops = 0; CHECK(j_log("add", 0, "a.bin") != 0); failat = 0; }

    printf("journal: %d checks, %d failed\n", checks, failed);
    return failed != 0;
}
