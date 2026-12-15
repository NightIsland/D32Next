/* journal.h - the install journal (docs/investigations/installer-c.md, "Journal format").
   Plain C; the file operations are the jf_* layer (jfile_zxn.c on the Next, a fake in test_journal.c). GPLv3. */
#ifndef JOURNAL_H
#define JOURNAL_H

/* jf_open modes = the esxDOS open modes (bit 0 read, bit 1 write, bit 3 create), so the Next layer passes them on */
#define JF_READ   0x01          /* an existing file, from the start */
#define JF_UPDATE 0x03          /* an existing file, read and write, from the start */
#define JF_APPEND 0x0A          /* created if missing; writes go to the end */

/* the file layer: 0 = ok, -1 = error, unless noted */
int jf_open(const char *path, int mode);                 /* a handle (>= 0) or -1 */
int jf_read(int h, void *buf, unsigned n);               /* bytes read */
int jf_write(int h, const void *buf, unsigned n);
int jf_seek(int h, long pos);                            /* from the start */
void jf_close(int h);
int jf_exists(const char *path);                         /* 1 if the file or folder exists */
long jf_size(int h);                                     /* the size of an open file */
int jf_cwd(char *dir);                                   /* the current folder as "X:/a/b" (no closing / but at the root; up to 63 characters): 0, or -1 */
int jf_hasd(void);                                          /* 1 if drive D: exists */
int jf_dopen(const char *dir);                           /* a folder to list: a handle (>= 0) or -1 */
int jf_dnext(int h, char *name, int *isdir);             /* the next entry (not . or ..; name <= 13 characters): 1; no more: 0 */
void jf_dclose(int h);
int jf_first(const char *dir, char *name, int *isdir);   /* the first entry (not . or ..): 1; empty: 0; no such folder: -1 */
int jf_rename(const char *from, const char *to);
int jf_unlink(const char *path);
int jf_mkdir(const char *path);
int jf_rmdir(const char *path);

/* cores: 0 Dragon (machines/dragon), 1 CoCo (machines/coco), 2 the dot command folder C:/dot (FIXCAS; journal letter T) */
/* start a journal: the folders, the header; old[c] = the version the core has now ("-": none), NULL: the core is not in this run; old[2] != NULL: FIXCAS is in this run (its old/ and new/ folders are made) */
int j_begin(const char *ver, const char *old[3]);
/* append a record; add/rom/cfg are refused (-1) when that name already exists in the core folder (move it aside with an mv record first) (verb "mv ", "add", "rom", "cfg", "dir", name <= 13 chars, longer: refused (-1), "" = the core folder) BEFORE making the change */
int j_log(const char *verb, int core, const char *name);
/* all done: append "end", delete the folder */
void j_finish(void);
/* C3 and the work stage's undo: J_NONE_FOUND (no folder), J_FINISHED (nothing to undo; folder deleted),
   J_UNFINISHED (undone, folder deleted; jv[c] = the version put back, "-" = none, "" = core untouched),
   J_UNDO_FAILS (stopped; journal kept, run again) */
int j_recover(char jv[2][14]);
#endif
