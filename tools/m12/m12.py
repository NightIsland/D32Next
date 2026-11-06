#!/usr/bin/env python3
# M12 hotspot/JIT investigation: profiler and flag-liveness analysis for
# XRoar reference traces (tools/xroar-ref, patches 0002 + 0008).
# GPLv3 (D32Next).
#
#   m12.py prof DBG BUS [--win A-B] [--rom FILE@ADDR ...] [--top N]
#       DBG = XREF_DBG log of every instruction hook (run.sh --dbg-ticks 0-N),
#       BUS = bus trace (.gz allowed).  Cycles between two hooks belong to the
#       first hook's instruction (plus an interrupt entry, split off by its
#       vector fetch).  Prints cycle classes, instruction mix, hot routines,
#       I/O accesses, dynamic flag liveness and fusion candidates.
#   m12.py static ROM@ADDR [...] [--seeds FILE]
#       static flag liveness over ROM code reached from the vectors, the
#       ROM's own JSR/JMP targets and (optionally) PCs seen in traces.
import sys, gzip, collections

C, V, Z, N, H = 1, 2, 4, 8, 0x20
AR = C | V | Z | N | H                       # the arithmetic flags
ALL = 0xff
FN = [(C, 'C'), (V, 'V'), (Z, 'Z'), (N, 'N'), (H, 'H')]

# --- 6809 opcode table: op -> (mnemonic, mode, flags read, flags written)
# modes: inh imm8 imm16 dir idx ext rel8 rel16; 'pp' push/pull, 'rr' tfr/exg,
# 'cc' andcc/orcc/cwai (8-bit immediate with special flag handling)
T = {}
rmw = {0: ('NEG', 0, N|Z|V|C), 1: ('NEG*', 0, N|Z|V|C), 2: ('NGC*', C, N|Z|V|C),
       3: ('COM', 0, N|Z|V|C), 4: ('LSR', 0, N|Z|C), 5: ('LSR*', 0, N|Z|C),
       6: ('ROR', C, N|Z|C), 7: ('ASR', 0, N|Z|C), 8: ('ASL', 0, N|Z|V|C),
       9: ('ROL', C, N|Z|V|C), 0xa: ('DEC', 0, N|Z|V), 0xb: ('DEC*', 0, N|Z|V),
       0xc: ('INC', 0, N|Z|V), 0xd: ('TST', 0, N|Z|V), 0xf: ('CLR', 0, N|Z|V|C)}
for hi, mode, sfx in ((0, 'dir', ''), (4, 'inh', 'A'), (5, 'inh', 'B'), (6, 'idx', ''), (7, 'ext', '')):
    for lo, (m, r, w) in rmw.items():
        T[hi << 4 | lo] = (m + sfx, mode, r, w)
    if hi in (0, 6, 7):
        T[hi << 4 | 0xe] = ('JMP', mode, 0, 0)
for op, m, r in ((0x20, 'BRA', 0), (0x21, 'BRN', 0), (0x22, 'BHI', C|Z), (0x23, 'BLS', C|Z),
                 (0x24, 'BCC', C), (0x25, 'BCS', C), (0x26, 'BNE', Z), (0x27, 'BEQ', Z),
                 (0x28, 'BVC', V), (0x29, 'BVS', V), (0x2a, 'BPL', N), (0x2b, 'BMI', N),
                 (0x2c, 'BGE', N|V), (0x2d, 'BLT', N|V), (0x2e, 'BGT', N|V|Z), (0x2f, 'BLE', N|V|Z)):
    T[op] = (m, 'rel8', r, 0)
    T[0x1000 | op] = ('L' + m, 'rel16', r, 0)
T.update({0x12: ('NOP', 'inh', 0, 0), 0x13: ('SYNC', 'inh', 0, 0), 0x16: ('LBRA', 'rel16', 0, 0),
          0x17: ('LBSR', 'rel16', 0, 0), 0x19: ('DAA', 'inh', C|H, N|Z|V|C), 0x1a: ('ORCC', 'cc', 0, 0),
          0x1c: ('ANDCC', 'cc', 0, 0), 0x1d: ('SEX', 'inh', 0, N|Z), 0x1e: ('EXG', 'rr', 0, 0),
          0x1f: ('TFR', 'rr', 0, 0), 0x30: ('LEAX', 'idx', 0, Z), 0x31: ('LEAY', 'idx', 0, Z),
          0x32: ('LEAS', 'idx', 0, 0), 0x33: ('LEAU', 'idx', 0, 0), 0x34: ('PSHS', 'pp', 0, 0),
          0x35: ('PULS', 'pp', 0, 0), 0x36: ('PSHU', 'pp', 0, 0), 0x37: ('PULU', 'pp', 0, 0),
          0x39: ('RTS', 'inh', 0, 0), 0x3a: ('ABX', 'inh', 0, 0), 0x3b: ('RTI', 'inh', 0, ALL),
          0x3c: ('CWAI', 'cc', ALL, 0), 0x3d: ('MUL', 'inh', 0, Z|C), 0x3f: ('SWI', 'inh', ALL, 0),
          0x103f: ('SWI2', 'inh', ALL, 0), 0x113f: ('SWI3', 'inh', ALL, 0)})
alu = {0: ('SUB', 0, N|Z|V|C), 1: ('CMP', 0, N|Z|V|C), 2: ('SBC', C, N|Z|V|C),
       4: ('AND', 0, N|Z|V), 5: ('BIT', 0, N|Z|V), 6: ('LD', 0, N|Z|V), 7: ('ST', 0, N|Z|V),
       8: ('EOR', 0, N|Z|V), 9: ('ADC', C, H|N|Z|V|C), 0xa: ('OR', 0, N|Z|V), 0xb: ('ADD', 0, H|N|Z|V|C)}
w16 = {(0, 3): ('SUBD', N|Z|V|C), (1, 3): ('ADDD', N|Z|V|C), (0, 0xc): ('CMPX', N|Z|V|C),
       (1, 0xc): ('LDD', N|Z|V), (1, 0xd): ('STD', N|Z|V), (0, 0xe): ('LDX', N|Z|V),
       (0, 0xf): ('STX', N|Z|V), (1, 0xe): ('LDU', N|Z|V), (1, 0xf): ('STU', N|Z|V)}
for side, reg in ((0, 'A'), (1, 'B')):
    for k, mode in enumerate(('imm', 'dir', 'idx', 'ext')):
        base = 0x80 + side * 0x40 + k * 0x10
        for lo in range(16):
            if mode == 'imm' and lo in (7, 0xf) or mode == 'imm' and side and lo == 0xd:
                continue
            if lo in alu:
                m, r, w = alu[lo]
                T[base | lo] = (m + reg, mode + '8' if mode == 'imm' else mode, r, w)
            elif (side, lo) in w16:
                m, w = w16[side, lo]
                T[base | lo] = (m, mode + '16' if mode == 'imm' else mode, 0, w)
                if m in ('CMPX', 'LDX', 'STX', 'LDU', 'STU'):
                    p2 = {'CMPX': ('CMPY', 0x1000), 'LDX': ('LDY', 0x1000), 'STX': ('STY', 0x1000),
                          'LDU': ('LDS', 0x1000), 'STU': ('STS', 0x1000)}[m]
                    T[p2[1] | base | lo] = (p2[0], T[base | lo][1], 0, w)
            elif lo == 0xd and not side:
                T[base | lo] = ('BSR', 'rel8', 0, 0) if mode == 'imm' else ('JSR', mode, 0, 0)
        if not side:
            T[0x1000 | base | 3] = ('CMPD', T[base | 3][1], 0, N|Z|V|C)
            T[0x1100 | base | 3] = ('CMPU', T[base | 3][1], 0, N|Z|V|C)
            T[0x1100 | base | 0xc] = ('CMPS', T[base | 3][1], 0, N|Z|V|C)
CALLS = {'BSR', 'JSR', 'LBSR'}


def oplen(b):
    """(key, length) of the instruction starting with bytes b (>= 5 bytes)."""
    k, n = b[0], 1
    if k in (0x10, 0x11):
        k, n = k << 8 | b[1], 2
    t = T.get(k)
    if not t:
        return k, n
    mode = t[1]
    if mode == 'idx':
        pb = b[n]
        x = 0 if pb < 0x80 else {8: 1, 9: 2, 0xc: 1, 0xd: 2, 0xf: 2}.get(pb & 0xf, 0)
        return k, n + 1 + x
    return k, n + {'inh': 0, 'imm8': 1, 'pp': 1, 'rr': 1, 'cc': 1, 'dir': 1, 'rel8': 1,
                   'imm16': 2, 'ext': 2, 'rel16': 2}[mode]


def flags(k, post):
    """(read, written) flag masks of opcode key k with postbyte post."""
    m, mode, r, w = T.get(k, ('???', 'inh', ALL, ALL))
    if mode == 'pp':
        if post & 1:
            return (ALL, 0) if m.startswith('PSH') else (0, ALL)
    elif mode == 'rr':
        s, d = post >> 4, post & 0xf
        r = ALL if s == 0xa or (m == 'EXG' and d == 0xa) else 0
        w = ALL if d == 0xa or (m == 'EXG' and s == 0xa) else 0
    elif m == 'ORCC':
        w = post
    elif m in ('ANDCC', 'CWAI'):
        w = ~post & 0xff
    return r, w


def opn(fh):
    return gzip.open(fh, 'rt') if fh.endswith('.gz') else open(fh)


def region(a):
    return 'RAM' if a < 0x8000 else 'ROM' if a < 0xc000 else 'CART' if a < 0xff00 else \
        'IO' if a < 0xfff0 else 'VEC'


def prof(args):
    dbgf, busf = args[0], args[1]
    win = (0, 1 << 62)
    top = 25
    waits = []
    groups = []
    i = 2
    while i < len(args):
        if args[i] == '--win':
            a, b = args[i + 1].split('-'); win = (int(a), int(b)); i += 2
        elif args[i] == '--top':
            top = int(args[i + 1]); i += 2
        elif args[i] == '--groups':
            groups = [(g.split(':')[0], [tuple(int(x, 16) for x in r.split('-')) for r in g.split(':')[1].split('+')])
                      for g in args[i + 1].split(',')]; i += 2
        elif args[i] == '--wait':
            waits = [tuple(int(x, 16) for x in r.split('-')) for r in args[i + 1].split(',')]; i += 2
        else:
            sys.exit('m12.py prof: bad option ' + args[i])
    bus = opn(busf)
    hooks = (l.split() for l in opn(dbgf) if ' DBG ' in l)
    cyc = collections.Counter()          # cycle class -> count
    regc = collections.Counter()         # (region, R/W) -> memory cycles
    mix = collections.Counter()          # mnemonic -> [n, cycles]
    mixc = collections.Counter()
    mixd = collections.Counter()         # mnemonic -> dead cycles
    pcc = collections.Counter()          # pc -> cycles (incl. sub-instruction waits)
    pcn = collections.Counter()
    pcx = collections.defaultdict(collections.Counter)   # pc -> cycle class -> n
    pcm = {}
    ioa = collections.Counter()          # I/O address -> accesses
    calls = set()
    pair = collections.Counter()         # (mnem, mnem) adjacent -> count
    pairc = collections.Counter()
    # flag liveness: pending[f] = writer record [mnem, nflags_left, anylive]
    pend = {}
    ctx = []
    fl = collections.Counter()           # (flag, 'dead'/'live') -> n
    inst_all_dead = collections.Counter()
    inst_w = collections.Counter()
    ninst = 0
    prev = None
    prevm = None
    cur = next(hooks, None)

    def busline():
        l = bus.readline()
        if not l:
            return None
        t, a, rw, d = l.split()
        return int(t), int(a, 16), rw, int(d, 16)

    bl = busline()
    while cur is not None:
        nxt = next(hooks, None)
        t0 = int(cur[0])
        t1 = int(nxt[0]) if nxt is not None else 1 << 62
        pc = int(cur[2], 16)
        cc = int(cur[10], 16)
        span = []
        while bl is not None and bl[0] <= t0:
            bl = busline()
        while bl is not None and bl[0] <= t1:
            span.append(bl); bl = busline()
        cur = nxt
        if t0 < win[0] or t0 >= win[1] or not span:
            continue
        # opcode bytes from the trace (reads at PC, PC+1, ...)
        bs = {}
        for t, a, rw, d in span:
            if rw == 'R' and 0 <= a - pc < 6 and (a - pc) not in bs:
                bs[a - pc] = d
        b = [bs.get(j, 0) for j in range(6)]
        k, n = oplen(b)
        m = T.get(k, ('???',))[0]
        ninst += 1
        # interrupt entry folded into this span: split at the 2 peeks + NVMA
        # before the first stack write that precedes an IRQ/FIRQ/NMI vector fetch
        cut = len(span)
        if m not in ('SWI', 'SWI2', 'SWI3', 'CWAI', 'SYNC'):
            for j, (t, a, rw, d) in enumerate(span):
                if rw == 'R' and a in (0xfff6, 0xfff8, 0xfffc):
                    w = j
                    while w > 0 and span[w - 1][2] != 'W':
                        w -= 1
                    while w > 0 and span[w - 1][2] == 'W':
                        w -= 1
                    cut = max(0, w - 3)
                    cyc['int_entry'] += len(span) - cut
                    pcx[-1]['int_entry'] += len(span) - cut
                    ctx.append(pend); pend = {}
                    break
        body = span[:cut]
        seen = set()
        dead = 0
        for t, a, rw, d in body:
            if rw == 'R' and a == 0xffff:
                cl = 'dead'; dead += 1
            elif rw == 'R' and 0 <= a - pc < n and a - pc not in seen:
                cl = 'fetch'; seen.add(a - pc)
            elif rw == 'R' and 0 <= a - pc <= n + 1:
                cl = 'dummy'; dead += 1
            else:
                cl = 'read' if rw == 'R' else 'write'
            cyc[cl] += 1
            pcx[pc][cl] += 1
            if cl != 'dead':
                regc[region(a), rw] += 1
            if 0xff00 <= a < 0xfff0:
                ioa[a & 0xfff0 if a >= 0xff40 else a & 0xfffc] += 1
                pcx[pc]['io'] += 1
                pcx[pc]['io' + rw] += 1
                cyc['io'] += 1
        mix[m] += 1
        mixc[m] += len(body)
        mixd[m] += dead
        pcc[pc] += len(body)
        pcn[pc] += 1
        pcm[pc] = m
        if prevm is not None:
            pair[prevm, m] += 1
            pairc[prevm, m] += len(body)
        prevm = m
        if prev in CALLS:
            calls.add(pc)
        prev = m
        # flag liveness (dynamic): reads first, then writes
        r, w = flags(k, b[n - 1] if T.get(k, ('', ''))[1] in ('pp', 'rr', 'cc') else 0)
        for f, _ in FN:
            if r & f and f in pend:
                rec = pend.pop(f); rec[2] = 1; rec[1] -= 1; fl[f, 'live'] += 1
        rec = [m, 0, 0]
        for f, _ in FN:
            if w & f:
                if f in pend:
                    o = pend[f]; o[1] -= 1; fl[f, 'dead'] += 1
                    if o[1] == 0 and not o[2]:
                        inst_all_dead[o[0]] += 1
                rec[1] += 1; pend[f] = rec
        if w & AR:
            inst_w[m] += 1
        if m == 'RTI' and ctx:
            pend = ctx.pop()
    tot = sum(cyc[c] for c in ('fetch', 'read', 'write', 'dead', 'dummy', 'int_entry'))
    P = lambda x: '%5.1f%%' % (100.0 * x / max(tot, 1))
    print('cycles %d (%.3f s at 0.89 MHz), instructions %d, CPI %.2f' % (tot, tot / 890000.0, ninst, tot / max(ninst, 1)))
    for c in ('fetch', 'read', 'write', 'dead', 'dummy', 'int_entry', 'io'):
        print('  %-10s %9d %s' % (c, cyc[c], P(cyc[c])))
    print('memory cycles by region: ' + ', '.join('%s %s %s' % (r, rw, P(v)) for (r, rw), v in sorted(regc.items())))
    print('I/O accesses: ' + ', '.join('%04x:%d' % kv for kv in ioa.most_common(8)))
    print('instruction mix (top %d by cycles): mnem n cycles%% CPI dead%%' % top)
    for m, c in mixc.most_common(top):
        print('  %-6s %8d %s %5.2f %5.1f%%' % (m, mix[m], P(c), c / mix[m], 100.0 * mixd[m] / max(c, 1)))
    # routines: exclusive cycles by nearest preceding call target (<= 0x300 back)
    tg = sorted(calls)
    import bisect
    rt = collections.Counter(); rtn = collections.Counter(); rtd = collections.Counter(); rtio = collections.Counter()
    for p, c in pcc.items():
        j = bisect.bisect_right(tg, p) - 1
        f = tg[j] if j >= 0 and p - tg[j] < 0x300 else p & 0xff00
        rt[f] += c; rtn[f] += pcn[p]; rtd[f] += pcx[p]['dead'] + pcx[p]['dummy']; rtio[f] += pcx[p]['io']
    print('hot routines (exclusive, by call target): addr cycles%% inst dead%% io')
    acc = 0
    for f, c in rt.most_common(top):
        acc += c
        print('  %04x %s %8d %5.1f%% %6d  cum %s' % (f, P(c), rtn[f], 100.0 * rtd[f] / c, rtio[f], P(acc)))
    # speed models, in clk_sys (28.4375 MHz) clocks; 1x = 32 per cycle.
    # Wait loops (--wait ranges, SYNC, CWAI) keep their 1x wall time.
    # I/O cycles in turbo: wait for the next SAM cycle (16 on average) + 32.
    wt = sum(c for p, c in pcc.items() if p >= 0 and (pcm.get(p) in ('SYNC', 'CWAI') or any(lo <= p <= hi for lo, hi in waits)))
    s = collections.Counter()
    for p, x in pcx.items():
        if p >= 0 and (pcm.get(p) in ('SYNC', 'CWAI') or any(lo <= p <= hi for lo, hi in waits)):
            continue
        for c, v in x.items():
            s[c] += v
        s['inst'] += pcn[p]
    io = s['io']
    mem = s['fetch'] + s['read'] + s['write'] + s['int_entry'] - io
    dd = s['dead'] + s['dummy']
    base = 32.0 * tot
    print('wait loops: %s; compute part: mem %d (fetch %d), dead+dummy %d, io %d' % (P(wt), mem, s['fetch'], dd, io))
    out = []
    for T_ in (2, 4, 8, 16):
        out.append('(a)%dx %.2f' % (T_, base / (32.0 * wt + (mem + dd) * 32.0 / T_ + 48.0 * io)))
    out.append('(b)16x+dead@1clk %.2f' % (base / (32.0 * wt + 2.0 * mem + dd + 48.0 * io)))
    out.append('(b)8x+dead@1clk %.2f' % (base / (32.0 * wt + 4.0 * mem + dd + 48.0 * io)))
    out.append('(d)1clk/mem,no dead %.2f' % (base / (32.0 * wt + mem + 48.0 * io)))
    out.append('(d)+16-bit fetch %.2f' % (base / (32.0 * wt + mem - s['fetch'] / 2.0 + 48.0 * io)))
    out.append('(a)16x+posted IO writes %.2f' % (base / (32.0 * wt + (mem + dd) * 2.0 + 48.0 * s['ioR'] + 2.0 * s['ioW'])))
    out.append('(b)16x+dead@0 %.2f' % (base / (32.0 * wt + 2.0 * mem + 48.0 * io)))
    out.append('(e)decoded-inst cache %.2f' % (base / (32.0 * wt + s['inst'] + s['read'] + s['write'] + s['int_entry'] - io + 48.0 * io)))
    out.append('(a)16x,no wait %.2f' % (32.0 * (tot - wt) / max(1, (mem + dd) * 2.0 + 48.0 * io)))
    print('speed-up vs 1x: ' + ', '.join(out))
    print('io reads %d writes %d' % (s['ioR'], s['ioW']))
    if groups:
        gc = collections.Counter()
        for p, c in pcc.items():
            g = next((nm for nm, rs in groups if any(lo <= p <= hi for lo, hi in rs)), 'other')
            gc[g] += c
        print('groups: ' + ', '.join('%s %s' % (g, P(c).strip()) for g, c in gc.most_common()))
    print('hot PCs: ' + ' '.join('%04x:%s' % (p, P(c).strip()) for p, c in pcc.most_common(12)))
    tw = sum(inst_w.values())
    print('flag liveness (dynamic): flag-writing instructions %d (%s of instructions)' % (tw, '%.1f%%' % (100.0 * tw / max(ninst, 1))))
    for f, nm in FN:
        d, l = fl[f, 'dead'], fl[f, 'live']
        print('  %s written %8d: dead %5.1f%%  read %5.1f%%' % (nm, d + l + 0, 100.0 * d / max(d + l, 1), 100.0 * l / max(d + l, 1)))
    ad = sum(inst_all_dead.values())
    print('  instructions whose flag results are all overwritten unread: %d = %.1f%% of flag writers' % (ad, 100.0 * ad / max(tw, 1)))
    print('adjacent pairs (top 12 by count): ' + ', '.join('%s+%s:%.1f%%' % (a, b, 100.0 * v / max(ninst, 1)) for (a, b), v in pair.most_common(12)))


def static(args):
    mem = bytearray(0x10000)
    have = bytearray(0x10000)
    seeds = set()
    for a in args:
        if a.startswith('--seeds='):
            for l in open(a[8:]):
                seeds.add(int(l.split()[0], 16))
            continue
        f, base = a.split('@')
        base = int(base, 16)
        d = open(f, 'rb').read()
        mem[base:base + len(d)] = d
        for j in range(len(d)):
            have[base + j] = 1
    # vectors at the top of the last ROM image (ROM $BFF0-$BFFF -> $FFF0)
    for v in range(0xbff2, 0xc000, 2):
        if have[v]:
            seeds.add(mem[v] << 8 | mem[v + 1])
    seeds = {s for s in seeds if have[s]}
    code = {}
    work = list(seeds)
    while work:
        p = work.pop()
        if p in code or not have[p] or p > 0xfffa:
            continue
        b = mem[p:p + 6]
        k, n = oplen(b)
        if k not in T:
            code[p] = (k, n, [], 'ILL'); continue
        m, mode = T[k][0], T[k][1]
        succ = []
        nx = (p + n) & 0xffff
        tgt = None
        if mode == 'rel8':
            tgt = (nx + (b[n - 1] ^ 0x80) - 0x80) & 0xffff
        elif mode == 'rel16':
            tgt = (nx + ((b[n - 2] << 8 | b[n - 1]) ^ 0x8000) - 0x8000) & 0xffff
        elif mode == 'ext' and m in ('JMP', 'JSR'):
            tgt = b[n - 2] << 8 | b[n - 1]
        if m in ('BRA', 'LBRA', 'JMP'):
            if tgt is not None:
                succ = [tgt]
        elif m in ('RTS', 'RTI', 'SWI', 'SWI2', 'SWI3') or (mode == 'pp' and m.startswith('PUL') and b[n - 1] & 0x80):
            succ = []
        elif m in CALLS:
            succ = [nx]
            if tgt is not None:
                work.append(tgt)
        else:
            succ = [nx] + ([tgt] if tgt is not None else [])
        code[p] = (k, n, succ, m)
        work.extend(succ)
    # backward liveness; unknown exits (RTS, indirect jumps, calls) = all live
    live = {p: 0 for p in code}
    post = {p: mem[p + c[1] - 1] for p, c in code.items()}
    ch = True
    while ch:
        ch = False
        for p, (k, n, succ, m) in code.items():
            r, w = flags(k, post[p])
            if m in CALLS or m in ('RTS', 'RTI', 'ILL', 'SWI', 'SWI2', 'SWI3') or (m == 'JMP' and not succ) \
                    or (m.startswith('PUL') and post[p] & 0x80):
                out = AR
            else:
                out = 0
                for s in succ:
                    out |= live.get(s, AR) if s in code else AR
            if m in CALLS:
                w = 0
            v = (r & AR) | (out & ~w & AR)
            if v != live[p]:
                live[p] = v; ch = True
    nw = 0; nd = 0; fw = collections.Counter(); fd = collections.Counter()
    for p, (k, n, succ, m) in code.items():
        r, w = flags(k, post[p])
        w &= AR
        if m in CALLS or not w:
            continue
        out = AR if (m.startswith('PUL') and post[p] & 0x80) or m == 'RTI' else 0
        for s in succ:
            out |= live.get(s, AR) if s in code else AR
        if not succ:
            out = AR
        nw += 1
        if not (w & out):
            nd += 1
        for f, nm in FN:
            if w & f:
                fw[nm] += 1
                if not (out & f):
                    fd[nm] += 1
    print('static: %d instructions reached (%d bytes), %d write flags; all flags dead (conservative): %d = %.1f%%'
          % (len(code), sum(c[1] for c in code.values()), nw, nd, 100.0 * nd / max(nw, 1)))
    print('  per flag dead/written: ' + ', '.join('%s %d/%d=%.0f%%' % (nm, fd[nm], fw[nm], 100.0 * fd[nm] / max(fw[nm], 1)) for _, nm in FN))


def dis(args):
    """dis ROM@ADDR[,ROM@ADDR] START N: plain listing (mnemonic, mode, bytes)."""
    mem = bytearray(0x10000)
    for r in args[0].split(','):
        f, base = r.split('@'); d = open(f, 'rb').read(); mem[int(base, 16):int(base, 16) + len(d)] = d
    p = int(args[1], 16)
    for _ in range(int(args[2])):
        k, n = oplen(mem[p:p + 6])
        t = T.get(k, ('???', ''))
        print('%04x  %-14s %-6s %s' % (p, mem[p:p + n].hex(), t[0], t[1]))
        p += n


if __name__ == '__main__':
    {'prof': prof, 'static': static, 'dis': dis}[sys.argv[1]](sys.argv[2:])
