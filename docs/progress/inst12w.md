# inst12w: screen 4 (Work) and 5 (Summary), real (branch inst12w, from main 119b7b9)

## Resume after interruption
1. cd /home/claude/wt-work; `roms` is an untracked symlink: never git add it. git log -5; read this note.
2. Tools: z88dk /home/claude/ref/z88dk. Host: `make -C tools/installer test`; nex: `make -C tools/installer nex [TEST=1]`.
3. Spec: docs/investigations/installer-c.md, "Memory plan for stage 4" (committed first), then Screen 4/5.
4. Walks: tools/installer/emu/README.md (WRITABLE=1), zips /home/claude/inst-pkg, JNext card folder copies.

## Done
- Chooser footer "ENTER pick DELETE up BREAK quit" + spec 3c BREAK line (Architect's extra item). make test passes.
- Memory plan written into the spec.

## In progress / next
- struct win / page 81 layout (journal block first), journal add-of-a-folder undo, inflate.c, work.c, host tests
  (fake FS, fault injection), main.c glue (win_move, ask_stop), JNext walks, release+TEST sizes.

## Decisions (flag in the report)
- install.log is written only on success, before j_finish (not journaled, not undone).
- A package subfolder (carts, disks, tapes) missing in the core folder is moved whole with one `add` record; undo removes the tree. An existing one is left alone.
- d32next.cfg: installed from the package only if missing; rewritten (mv aside + cfg record) only when ROM keys are set.

## Tests passed
- (14 Dec) make test: all pass before any work-stage code.

## Pitfalls
- see inst11.md (sccz80 constants, PAGE_80 code vanishes when slot 3 changes).
