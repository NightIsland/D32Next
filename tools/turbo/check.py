#!/usr/bin/env python3
# tools/turbo/check.py - D32Next M10.2 turbo gate checks (sim/system tb output).
#   check.py io BUS IOLOG        the CPU's I/O cycles ($FF00-$FFDF) in the bus
#                                trace = the devices' (tb --iolog), in order
#   check.py same RAM1 RAM2      two RAM dumps (tb --dump) agree where a BASIC
#                                program's results live: the text screen (the
#                                cursor cell aside), the graphics pages, the
#                                program + variables + arrays (TXTTAB..ARYEND)
#                                and the strings (FRETOP..MEMSIZ); pointers
#                                from the direct page (Dragon: TXTTAB at $1A;
#                                with --coco: $19)
#   check.py text RAM            the text screen
import gzip, sys

def opn(f):
    return gzip.open(f, 'rt') if f.endswith('.gz') else open(f)

def text(m):
    return [''.join(chr((c & 0x3f) + (0x40 if (c & 0x3f) < 0x20 else 0)) if c < 0x80 else '#'
                    for c in m[0x400 + 32 * r:0x420 + 32 * r]).rstrip() for r in range(16)]

def w(m, a):
    return m[a] << 8 | m[a + 1]

cmd = sys.argv[1]
if cmd == 'io':
    cpu = []
    for l in opn(sys.argv[2]):
        t, a, rw, d = l.split()
        if 'ff00' <= a < 'ffe0': cpu.append(' '.join((a, rw, d)))
    dev = [l.strip() for l in opn(sys.argv[3])]
    n = min(len(cpu), len(dev))
    for i in range(n):
        if cpu[i] != dev[i]: sys.exit('io: access %d: CPU %s, devices %s' % (i, cpu[i], dev[i]))
    # the run may end with a posted write not yet drained
    if len(cpu) - len(dev) not in (0, 1) or not n: sys.exit('io: %d CPU vs %d device accesses' % (len(cpu), len(dev)))
    print('io: %d I/O accesses in the same order, same data' % n)
elif cmd == 'same':
    m1, m2 = (open(f, 'rb').read() for f in sys.argv[2:4])
    b = 0x19 if '--coco' in sys.argv else 0x1a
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
elif cmd == 'text':
    print('\n'.join(text(open(sys.argv[2], 'rb').read())))
