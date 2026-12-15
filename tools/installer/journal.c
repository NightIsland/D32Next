/* journal.c - the install journal and its undo (shared by check C3 and the work stage). GPLv3. */
#include <string.h>
#include "flow.h"
#include "journal.h"
#include "winmap.h"

#define RL 20                                   /* a record: "vvv c name(13)\n"; c = D, C (a core folder) or T (C:/dot) */
#define JDIR "C:/tmp/d32next"
#define JFILE JDIR "/journal.txt"

static const char *const cn[3] = { "dragon", "coco", "dot" };
static const char *const base[3] = { "C:/machines/", JDIR "/old/", JDIR "/new/" };   /* where: 0 core folder, 1 old, 2 new */
#define rec ((char *)WIN_AT(jrec))
#define pa ((char *)WIN_AT(jpa))
#define pb ((char *)WIN_AT(jpb))
static int isd, mk;                             /* mk: C:/tmp is this run's own (made by j_begin, or a "tmp" record found) */

/* the path of <name> (blank: the folder) in the core folder (0), old/ (1) or new/ (2); core 2 is C:/dot (FIXCAS) */
static void jpath(char *d, int where, int core, const char *name)
{
    if (core > 1 && !where) strcpy(d, "C:/dot");
    else { strcpy(d, base[where]); strcat(d, cn[core]); }
    if (*name) { strcat(d, "/"); strcat(d, name); }
}

int j_log(const char *verb, int core, const char *name)
{
    int h, n;

    if (strlen(name) > 13) return -1;                           /* a cut name would make the undo act on another file */
    if (verb[0] == 'a' || verb[0] == 'r' || verb[0] == 'c') {   /* add, rom, cfg: the undo deletes the name, so it must be free (moved aside by an mv record first) */
        jpath(pa, 0, core, name);
        if (jf_exists(pa)) return -1;
    }
    memset(rec, ' ', RL);
    memcpy(rec, verb, 3);
    rec[4] = "DCT"[core];
    for (n = 0; name[n] && n < 13; n++) rec[6 + n] = name[n];
    rec[RL - 1] = '\n';
    h = jf_open(JFILE, JF_APPEND);
    if (h < 0) return -1;
    n = jf_write(h, rec, RL);
    jf_close(h);
    return n;
}

/* delete the folder in pa (length n) with everything in it: any entry, until none is left */
static int rmtree(int n)
{
    int r, d;

    for (;;) {
        r = jf_first(pa, pa + n + 1, &d);
        if (r <= 0) break;
        pa[n] = '/';
        r = d ? rmtree(n + 1 + strlen(pa + n + 1)) : jf_unlink(pa);
        pa[n] = 0;
        if (r) return -1;
    }
    return r < 0 || jf_rmdir(pa) ? -1 : 0;
}

/* the work folder goes (the end of every run, and a j_begin that fails), and C:/tmp with it when it is this run's own and empty */
static void drop(void)
{
    strcpy(pa, JDIR);
    rmtree(strlen(pa));
    if (mk) jf_rmdir("C:/tmp");                 /* a failure (something else is in it) is ignored */
}

int j_begin(const char *ver, const char *old[3])
{
    int i, k, c;

    mk = 0;
    for (i = 0; i < 6; i++) {                   /* old/<core> and new/<core> of each core in this run (and of the dot: old[2]), with their parents */
        if (!old[i % 3]) continue;
        jpath(pa, 1 + i / 3, i % 3, "");
        for (k = 3; ; k++) {
            if (pa[k] != '/' && pa[k]) continue;
            c = pa[k]; pa[k] = 0;
            if (jf_first(pa, pb, &isd) < 0) {
                if (jf_mkdir(pa)) goto bad;
                mk |= k == 6;                   /* "C:/tmp" itself did not exist */
            }
            pa[k] = c;
            if (!c) break;
        }
    }
    if (mk && j_log("tmp", 0, "")) goto bad;    /* first: a crash from here on still lets C3 remove C:/tmp */
    if (j_log("ver", 0, ver)) goto bad;
    for (i = 0; i < 2; i++) if (old[i] && j_log("old", i, old[i])) goto bad;
    return 0;
bad:
    drop();                                     /* nothing was changed yet: the folders made so far go again */
    return -1;
}

void j_finish(void)
{
    j_log("end", 0, "");
    drop();
}

int j_recover(char jv[2][14])
{
    static int h, k, c, chg[3], bad;
    static long pos;

    jv[0][0] = jv[1][0] = 0;
    if (jf_first(JDIR, pb, &isd) < 0) return J_NONE_FOUND;
    chg[0] = chg[1] = chg[2] = bad = mk = 0;
    h = jf_open(JFILE, JF_UPDATE);
    if (h < 0 && jf_exists(JFILE)) return J_UNDO_FAILS;
    /* the whole records (a partial one at the end is ignored), then back from the last */
    for (pos = 0; h >= 0 && jf_read(h, rec, RL) == RL; ) { pos += RL; mk |= rec[0] == 't'; }
    while (pos && !bad) {
        pos -= RL;
        if (jf_seek(h, pos) || jf_read(h, rec, RL) != RL) { bad = 1; break; }
        if (rec[0] == 'e') break;                               /* finished: nothing to undo */
        c = rec[4] == 'T' ? 2 : rec[4] == 'C';
        rec[RL - 1] = 0;
        for (k = RL - 2; rec[k] == ' '; k--) rec[k] = 0;
        if (rec[0] == 'o') {
            if (chg[c]) strcpy(jv[c], rec + 6);
            continue;
        }
        if (rec[0] == 'v' || rec[0] == 't') continue;
        chg[c] = 1;
        if (rec[0] == '-') continue;                            /* undone by an earlier run */
        jpath(pa, 0, c, rec + 6);
        if (rec[0] == 'm') {                                    /* mv: put the old file back */
            jpath(pb, 1, c, rec + 6);
            bad = jf_exists(pb) && jf_rename(pb, pa);
        } else if (rec[0] == 'd')                               /* dir: remove it if empty */
            bad = jf_first(pa, pb, &isd) == 0 && jf_rmdir(pa);
        else if (jf_first(pa, pb, &isd) >= 0)                   /* add of a whole folder (carts: moved in from new/, a free name): remove it with all in it */
            bad = rmtree(strlen(pa));
        else                                                    /* add, rom, cfg: remove the file */
            bad = jf_exists(pa) && jf_unlink(pa);
        /* mark the record undone, so a run after a stop does not remove what an earlier record put back */
        if (!bad && (jf_seek(h, pos) || jf_write(h, "-", 1))) bad = 1;
    }
    if (h >= 0) jf_close(h);
    if (bad) return J_UNDO_FAILS;
    drop();
    return chg[0] || chg[1] || chg[2] ? J_UNFINISHED : J_FINISHED;
}
