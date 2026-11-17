#!/usr/bin/env python3
"""Compare a sim/system tb --dbg log with XRoar's debug log (xroar-ref 0008).

usage: dbgcheck.py exact XROAR_DBG RTL_DBG
       dbgcheck.py walk  XROAR_DBG RTL_DBG
       dbgcheck.py hist  XROAR_DBG RTL_DBG XROAR_BUS

exact: XRoar logged the hooks at the breakpoint PCs (XREF_DBG_PC) and the
       edits (XREF_DBG_EDIT); the RTL's stops (DBG lines, tags dropped) and
       EDIT lines must be the same lines in the same order.  (dbgbp, dbgedit)
walk:  XRoar logged every hook in a tick window (XREF_DBG_TICKS).  Each RTL
       stop must be the hook its command selects, counted from the previous
       stop (c= tag): s:N the N-th next, u:A the next at PC A, tbp:A:S the
       next at A with S >= S, fin:S the next with S > S, tk:T / brk:T the
       first at tick >= T (r=8, mid-instruction: no hook from T to the stop,
       and the stop >= T + one frame); its tick and registers must equal that
       hook's.  The END line's pending command must have no match before the
       end.  (dbgstep, dbgbrk)
       In exact mode the WP lines (watchpoint hits, M11 phase 2) are compared
       too.  (dbgwp)
hist:  XRoar logged every hook in a tick window; each RTL stop must be the
       hook at its tick, and each HIST block (the trace ring at a stop, oldest
       first; the newest entry is the stop's own boundary) must be the hooks
       before it: PC, the CPU cycles since the previous hook (bus trace
       cycles ending in (previous hook, hook], 8191 = more) and the last
       vector fetched in them (a read of $FFF2-$FFFE, even: address [3:1]).
       (dbghist)
"""
import sys

MID_T = 284544


def parse(fn):
    out = []
    for l in open(fn):
        w = l.split()
        if len(w) >= 2 and w[1] in ('DBG', 'EDIT', 'END', 'WP', 'HIST'):
            tags = dict(x.split('=', 1) for x in w if x[:2] in ('r=', 'c='))
            out.append((int(w[0]), w[1], ' '.join(x for x in w[1:] if x[:2] not in ('r=', 'c=')), tags))
    return out


def main():
    mode, xf, rf = sys.argv[1:4]
    x = [e for e in parse(xf) if e[1] != 'END']
    r = parse(rf)
    if mode == 'hist':
        import bisect
        bt, bv = [], []
        for l in open(sys.argv[4]):
            w = l.split()
            a = int(w[1], 16)
            bt.append(int(w[0]))
            bv.append((a >> 1 & 7) if w[2] == 'R' and a >> 4 == 0xfff and a & 0xf >= 2 and not a & 1 else 0)
        hooks = [(t, s) for t, k, s, _ in x if k == 'DBG']
        ht = [t for t, _ in hooks]
        at = {t: s for t, s in hooks}
        blocks, nst, ne = {}, 0, 0
        for t, k, s, _ in r:
            if k == 'DBG':
                if at.get(t) != s:
                    sys.exit(f'dbgcheck: stop at {t}: RTL {s}, XRoar {at.get(t)}')
                nst += 1
            elif k == 'HIST':
                blocks.setdefault(t, []).append(s.split()[1:])
        for T, es in blocks.items():
            j = bisect.bisect_left(ht, T)
            if j >= len(ht) or ht[j] != T:
                sys.exit(f'dbgcheck: HIST at {T}: no XRoar hook there')
            for k, (pc, cyc, vec) in enumerate(reversed(es)):
                if j - k < 1:
                    break                            # (the window's first hook: no previous one)
                h, p = j - k, j - k - 1
                lo, hi = bisect.bisect_right(bt, ht[p]), bisect.bisect_right(bt, ht[h])
                v = next((bv[i] for i in range(hi - 1, lo - 1, -1) if bv[i]), 0)
                exp = (hooks[h][1].split()[1], min(hi - lo, 8191), v)
                if (pc, int(cyc), int(vec)) != exp:
                    sys.exit(f'dbgcheck: HIST at {T}, entry -{k}: RTL {pc} {cyc} {vec}, XRoar {exp[0]} {exp[1]} {exp[2]}')
                ne += 1
        print(f'dbgcheck: {nst} stops as XRoar, {len(blocks)} trace rings: {ne} entries as XRoar\'s hooks')
        if not ne:
            sys.exit('dbgcheck: no trace entries compared')
        return
    if mode == 'exact':
        xs = [(t, s) for t, k, s, _ in x]
        rs = [(t, s) for t, k, s, _ in r if k != 'END']
        for i, (a, b) in enumerate(zip(xs, rs)):
            if a != b:
                sys.exit(f'dbgcheck: line {i + 1} differs:\n  XRoar {a[0]} {a[1]}\n  RTL   {b[0]} {b[1]}')
        if len(xs) != len(rs):
            sys.exit(f'dbgcheck: XRoar {len(xs)} lines, RTL {len(rs)}')
        pcs = {}
        for t, s in rs:
            if s.startswith('DBG'):
                pcs[s.split()[1]] = pcs.get(s.split()[1], 0) + 1
        nwp = sum(1 for t, s in rs if s.startswith('WP'))
        print(f'dbgcheck: {len(rs)} lines identical ({nwp} watchpoint hits); hits ' + ' '.join(f'{p}:{n}' for p, n in sorted(pcs.items())))
        return
    hooks = [(t, s.split()) for t, k, s, _ in x if k == 'DBG']      # s = DBG pc a b x y u s dp cc
    ticks = [t for t, _ in hooks]
    p, n, why, seen = None, 0, {}, set()
    import bisect

    def find(c, p, tend=None):
        op, *a = c.split(':')
        lo = 0 if p is None else p + 1
        if op == 's':
            return None if p is None else p + int(a[0])
        for j in range(lo, len(hooks)):
            t, h = hooks[j]
            if tend is not None and t >= tend:
                return None
            pc, s = int(h[1], 16), int(h[7], 16)
            if (op == 'u' and pc == int(a[0], 16)) or (op == 'tbp' and pc == int(a[0], 16) and s >= int(a[1], 16)) \
               or (op == 'fin' and s > int(a[0], 16)) or (op in ('tk', 'brk') and t >= int(a[0])):
                return j
        return None
    for t, k, s, tg in r:
        c = tg.get('c', 'go')
        if k in ('EDIT', 'WP', 'HIST'):
            continue
        if k == 'END':
            if c != 'go' and find(c, p, t) is not None:
                sys.exit(f'dbgcheck: pending {c} at the end, but XRoar has a match before tick {t}')
            break
        why[tg['r']] = why.get(tg['r'], 0) + 1
        if c.startswith('brk:'):
            if c in seen:
                sys.exit(f'dbgcheck: a second stop for {c} at {t}')
            seen.add(c)
        if tg['r'] == '8':
            T = int(c.split(':')[1])
            j = bisect.bisect_left(ticks, T)
            if t < T + MID_T or (j < len(ticks) and ticks[j] <= t):
                sys.exit(f'dbgcheck: mid-instruction stop at {t} for {c}: a hook at or before it, or too early')
            p = j - 1 if j else None
            n += 1
            continue
        if c == 'go' and p is None:
            j = bisect.bisect_left(ticks, t)
        else:
            j = find(c, p)
        if j is None or j >= len(hooks) or (hooks[j][0], ' '.join(hooks[j][1])) != (t, s):
            exp = 'none' if j is None or j >= len(hooks) else f'{hooks[j][0]} {" ".join(hooks[j][1])}'
            sys.exit(f'dbgcheck: stop {n + 1} ({c}):\n  RTL   {t} {s}\n  XRoar {exp}')
        p = j
        n += 1
    print(f'dbgcheck: {n} stops as XRoar ({len(hooks)} hooks logged); reasons ' +
          ' '.join(f'{k}:{v}' for k, v in sorted(why.items())))


main()
