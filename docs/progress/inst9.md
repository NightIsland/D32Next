# inst9: C3 real + the journal module (branch inst9, from main beb4678)

## Resume after interruption
1. cd /home/claude/wt-inst9; `roms` is an untracked symlink: never git add it. git log -3; read this note.
2. Tools: z88dk /home/claude/ref/z88dk (Makefile sets ZCCCFG/PATH). Host test: `make -C tools/installer test`; nex: `make -C tools/installer nex [TEST=1]`.
3. State: code and host tests done (see below); waiting on the Architect for the memory decision.

## Done
- spec: "Journal format" under Screen 4 in installer-c.md (20-byte records, write-ahead, `-` mark per undone record, free names only, delete stays inside C:/tmp/d32next).
- journal.c/h (j_begin, j_log, j_finish, j_recover), jfile_zxn.c (esxDOS layer), test_journal.c (fake FS, fault injection at every undo operation), flow.c/flow.h (jver, one "Restored" line per core), main.c C3 real (scenario journal= still overrides), Makefile.
- Tests: make test: flow 276 checks, journal 1068 checks, crc ok, all pass.
- Release nex: 33280 bytes, BSS_END 0xFB08 (was 0xF308; iobuf cut 2048 -> 1024 to pay for the journal's ~2.3 KB). TEST nex does NOT link: BSS_END 0x10208 (over 64K).
- JNext and /home/claude/inst-pkg (zips, fixtures) are gone from this container: no walks done.

## Next (needs a decision)
- TEST build must shrink by >= 0x209 bytes (and the stack margin is only ~1 KiB in release).
- Then JNext walks (shots 17-c3-*): needs JNext + a writable card copy (run.sh uses --sdcard-readonly).

## Architect round 2 (13 Dec)
- Review fixes done (per-core chg, names > 13 refused, jv[14]; host tests 1078 journal checks). Core-file names in both test zips are <= 13 chars (media files sit in subfolders carts/ disks/ tapes/ and are not journaled: the work stage must give them dir records or leave them out of the undo).
- pkgsums.h regenerated from /home/claude/inst-pkg/*.zip: mkpkgsums.sh uses zlib.crc32 (same variant as the Architect's check); the zips on disk are other builds of the same sizes (CRC 0x9d4646af / 0x9d94e1cf).
- Memory map committed (installer-c.md). Work page = page 80 (16 KiB bank 40 carried by win.asm), mapped in slot 3 (0x6000) for the whole run: CRC tables, view, iobuf (2048), journal buffers, main's path/line/progress, esx_stat/dirent structs (struct win, winmap.h). Release nex 49664 bytes: BSS end 0xEC5C, stack 4604 bytes. TEST nex: BSS end 0xF354, stack 3076 bytes. Host tests unchanged (276 flow, 1078 journal checks).
- WALKS NOT DONE: JNext is not installed (gone after the restart). Downloading jnext_1.5.0_ubuntu24.04_amd64.deb into ref/debs was refused by the automatic permission check ("Destructive or Unwanted Actions"); not retried another way. Also still needed: the NextZXOS card from the Mac (D32Next/Resources/jnext/cspect-next-1gb.img.gz). Resume: install JNext (envsetup.md "JNext"), restore the card, `make -C tools/installer nex TEST=1`, copy the card image for the C3 walks (run.sh needs a writable copy instead of --sdcard-readonly), walks no tmp / finished / unfinished / undo fails, shots 17-c3-*.
- C3 walks DONE (13 Dec, JNext 1.5.0, TEST build 49664 bytes): none / finished / unfinished (files back, newdir removed, user file kept, tmp/d32next gone) / undofails (stop text, journal kept, `-` mark) / rerun after fixing (finishes): all as specified; shots 17-c3-*, README updated. The stub's C: is a host dir (OUT/w), so the card image was never touched; run.sh has WRITABLE=1 (--esxdos-stub-writable). Also OK in JNext: real C4 with the work-page CRC tables (Packages: Dragon, CoCo ok), crctest PASS (shots 18, 13-workpage).
- Stub supports mkdir/rmdir/rename/unlink/stat, a 1-byte write into an open file, readdir: all worked. Still unverified on the real Next: see report.
