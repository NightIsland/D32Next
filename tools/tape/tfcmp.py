#!/usr/bin/env python3
"""Fast tape loading (tapefast): XRoar (fast on) vs the RTL, one scenario.

usage: tfcmp.py XDIR RDIR [--prefix] [--blink ADDR] [--skip ADDR]...

XDIR: tools/xroar-ref/run.sh --tape-fast output (tapefast.txt: one line per ROM
intercept, patch 0011; ram_end.bin: $0000-$7FFF and S at exit).
RDIR: sim/system tb --tape-fast --dump output (tapefast.txt, the same lines
and "END s=<S>"; dump.bin: the 64K RAM by CPU address).

The trap logs must be identical (--prefix: the shorter one a prefix of the
other, for a run that ends inside a loop of traps, e.g. at the end of the
tape).  Unless --prefix, the RAM must be identical except the bytes that
follow the machine's time, which a trap changes (it costs CPU cycles where
XRoar's costs none): TIMER $0112-$0113, the cursor blink counter (--blink,
default $008F: Dragon), the screen byte at the cursor (CURPOS $0088: it
blinks), bit 7 of the keyboard rollover table $0151-$0158 (PA7, the
joystick comparator, as last scanned: it follows the DAC and the key
events' timing; XRoar alone gives $7F or $FF there with fast on or off)
the bytes given with --skip (the Dragon 64's IRQ countdown $011E: its ROM
decrements it every frame and reloads it on a key, then clears the
rollover table at 0; time-driven like TIMER, so sim/system passes it for
the Dragon 64 scenarios) and the 256 bytes below S (IRQ frames); S must be
equal.  Prints a summary and the screen's text lines.
"""
import sys

a = sys.argv[1:]
prefix = '--prefix' in a
blink = int(a[a.index('--blink') + 1], 0) if '--blink' in a else 0x8f
extra = {int(a[i + 1], 0) for i in range(len(a) - 1) if a[i] == '--skip'}
xd, rd = a[0], a[1]
x = open(f'{xd}/tapefast.txt').read().splitlines()
r = open(f'{rd}/tapefast.txt').read().splitlines()
rs = int(r.pop()[6:], 16) if r and r[-1].startswith('END s=') else -1
n = min(len(x), len(r))
kinds = ' '.join(f'{sum(l[0] == k for l in x)} {k}' for k in 'MSWBC')
ok = x[:n] == r[:n] and (prefix or len(x) == len(r))
if ok:
    print(f'    trap log: {len(x)} XRoar / {len(r)} RTL lines ({kinds}): IDENTICAL{" (prefix)" if prefix else ""}')
else:
    i = next((i for i in range(n) if x[i] != r[i]), n)
    print(f'    trap log: DIFFERENT at line {i + 1} ({len(x)} XRoar / {len(r)} RTL lines)')
    for k in range(max(0, i - 2), min(i + 2, n)):
        print(f'      x {x[k]}\n      r {r[k]}')
if not prefix:
    xm = open(f'{xd}/ram_end.bin', 'rb').read()
    rm = open(f'{rd}/dump.bin', 'rb').read()[:0x8000]
    xs = xm[0x8000] << 8 | xm[0x8001]
    cur = xm[0x88] << 8 | xm[0x89]
    skip = {0x112, 0x113, blink, cur} | extra | set(range(xs - 256, xs))
    d = [i for i in range(0x8000) if (xm[i] ^ rm[i]) & (0x7f if 0x151 <= i <= 0x158 else 0xff) and i not in skip]
    print(f'    RAM $0000-$7FFF: {"IDENTICAL" if not d else "DIFFERENT at " + " ".join(f"${i:04x}" for i in d[:8])}'
          f' (outside TIMER, ${blink:04x}, {''.join(f'${i:04x}, ' for i in sorted(extra))}cursor ${cur:04x}, $0151-8 bit 7, ${max(xs - 256, 0):04x}-${xs - 1:04x}), S {xs:04x} / {rs:04x}')
    ok = ok and not d and xs == rs
    scr = [''.join(chr((c & 0x3f) + (0x40 if c & 0x3f < 0x20 else 0)) if c < 0x80 else ' '
                   for c in rm[0x400 + 32 * i:0x420 + 32 * i]).rstrip() for i in range(16)]
    print('    screen: ' + ' | '.join(l for l in scr if l))
sys.exit(0 if ok else 1)
