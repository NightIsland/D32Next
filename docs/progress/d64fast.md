# d64fast - fast tape loading in Dragon 64 64K mode + XRoar upstream patch (agent d64fast)

## Resume after interruption
1. `cd /home/claude/d64fast && rm -rf sim/*/build`
2. Check `sim/gates/*.txt` (PASS lines kept), `sim/system/out_tapefast/` and `git log -3`.
3. `roms` is an untracked symlink to /home/claude/d32next/roms (recreate if missing).
4. Private XRoar (0001-0011 + upstream patch): /home/claude/ref/xroar-build-d64fast
   (rebuild: `D32_REF=/home/claude/ref tools/xroar-ref/build.sh /home/claude/ref/xroar-1.12.1 /home/claude/ref/xroar-build-d64fast`);
   export XROAR=/home/claude/ref/xroar-build-d64fast/src/xroar for gates.
   Don't rebuild the shared /home/claude/ref/xroar-build (testsplit uses it).
5. Restart the remaining runs (see "Re-run"), keep a run_in_background waiter on them.

## Done
- 64K address table verified against roms/d64_2.rom (CRC 17893a42).
- Upstream XRoar not reachable (proxy 403 on www.6809.org.uk): patch based on 1.12.1.

## In progress / next
- Part A: upstream patch (symtab d64_2, rom.c tag, dragon64 get_symbol by PB2, tape re-place).
- Part B: cas_fast 64K set + opcode check; tapefast 64K scenarios + negative; docs; gates.

## Re-run
- (to fill)

## Gates passed
- (none yet)

## Pitfalls
- XRoar's 32K/64K BASIC choice is PIA1 PB2 (dragon64.c), not the SAM map type.
