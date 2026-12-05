# fastfp - M10.4 turbo-only fast FP multiply patch (agent fastfp)

## Resume after interruption
1. `cd /home/claude/fastfp && rm -rf sim/*/build`
2. Check `sim/gates/*.txt` (PASS lines kept), `git log -3`, this note.
3. `roms` is an untracked symlink to /home/claude/d32next/roms (recreate if missing).
4. Restart the remaining runs (see "Re-run"), keep a run_in_background waiter on them.

## Done
- docs/investigations/patched-rom.md brought in from m104 (14 Nov study).

## In progress
- Phase 2: tools/fastfp/ patch sources, builder, equivalence harness, safe_pc.

## Next
- Phase 3 RTL (dragon_core page mux + safe-point swap), phase 4 firmware.

## Re-run
- (none yet)

## Gates passed
- (none yet)

## Pitfalls
- Never commit ROMs or ROM-derived bytes; fastfp.pat holds only our bytes.
- Don't rebuild /home/claude/ref/xroar-build (shared); private copy in scratch.
