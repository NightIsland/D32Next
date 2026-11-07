#!/usr/bin/env python3
# tools/turbo/check.py - D32Next M10.2 turbo gate checks (sim/system tb output).
#   check.py same RAM1 RAM2      two RAM dumps (tb --dump) agree where a BASIC
#                                program's results live: the text screen (the
#                                cursor cell aside), the graphics pages, the
#                                program + variables + arrays (TXTTAB..ARYEND)
#                                and the strings (FRETOP..MEMSIZ); pointers
#                                from the direct page (TXTTAB $19 ...)
#   check.py text RAM            the text screen
#   check.py speed SUMMARY T1 TT STEP TOL
#                                speed-up T1/TT (window ticks at 1x / turbo
#                                step 1..4) vs the hotspot-jit.md model with
#                                posted writes, from tools/m12/out/W.summary:
#                                32 wt + (mem + dd) 32/T + 48 ioR + (32/T) ioW
#                                clks; fails beyond +-TOL %
#   check.py speed1 ...          the same for the M10.2b build: its $FFFF
#                                (dead) cycles take 1 clk, dummy reads stay
#                                memory cycles
import gzip, sys

def opn(f):
    return gzip.open(f, 'rt') if f.endswith('.gz') else open(f)

def text(m):
    return [''.join(chr((c & 0x3f) + (0x40 if (c & 0x3f) < 0x20 else 0)) if c < 0x80 else '#'
                    for c in m[0x400 + 32 * r:0x420 + 32 * r]).rstrip() for r in range(16)]

def w(m, a):
    return m[a] << 8 | m[a + 1]

cmd = sys.argv[1]
if cmd == 'same':
    m1, m2 = (open(f, 'rb').read() for f in sys.argv[-2:])
    b = 0x19
    cur = w(m1, 0x88)
    rng = [(0x400, 0x600), (0x600, w(m1, b))]
    for lo, hi in ((b, b + 6), (b + 8, b + 14)):
        if (w(m1, lo), w(m1, hi)) != (w(m2, lo), w(m2, hi)): sys.exit('same: pointers $%02x/$%02x differ' % (lo, hi))
        rng.append((w(m1, lo), w(m1, hi) + (lo == b + 8)))
    n = 0
    for lo, hi in rng:
        for a in range(lo, hi):
            if a != cur and m1[a] != m2[a]: sys.exit('same: $%04x: %02x vs %02x' % (a, m1[a], m2[a]))
        n += max(hi - lo, 0)
    print('same: %d bytes equal (screen, graphics, program/variables/arrays $%04x-$%04x, strings $%04x-$%04x)'
          % (n, rng[2][0], rng[2][1], rng[3][0], rng[3][1]))
elif cmd in ('speed', 'speed1'):
    import re
    t = open(sys.argv[2]).read()
    tot = int(re.search(r'^cycles (\d+)', t, re.M).group(1))
    wt = float(re.search(r'^wait loops: +([\d.]+)%', t, re.M).group(1)) / 100 * tot
    mem, dd = map(int, re.search(r'compute part: mem (\d+) .*dead\+dummy (\d+)', t).groups())
    ior, iow = map(int, re.search(r'^io reads (\d+) writes (\d+)', t, re.M).groups())
    T = 1 << int(sys.argv[5])
    dead = int(re.search(r'^  dead +(\d+)', t, re.M).group(1)) if cmd == 'speed1' else 0
    model = 32.0 * tot / (32 * wt + (mem + dd - dead) * 32.0 / T + dead + 48 * ior + 32.0 / T * iow)
    got = int(sys.argv[3]) / int(sys.argv[4])
    dev = 100 * (got / model - 1)
    print('x%d %.2f (model %.2f, %+.1f%%)' % (T, got, model, dev))
    sys.exit(abs(dev) > float(sys.argv[6]))
elif cmd == 'text':
    print('\n'.join(text(open(sys.argv[2], 'rb').read())))
