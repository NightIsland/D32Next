#!/usr/bin/env python3
"""Logic depth per register endpoint of a yosys synth_xilinx netlist (JSON).

usage: logic_depth.py NETLIST.json [TOP] [--top N] [--xdc TIMING.xdc]

A proxy for Vivado timing: the deepest combinational cone into every
FDRE/FDSE/RAMB input, counted as LUT levels (CARRY4 0.25, MUXF7/8 0.2, so a
carry chain or wide mux counts less than a LUT).  Cones are walked back to a
register, BRAM or port; combinational loops (the documented false e_fall
loop) are cut where first met.  LUTRAM (RAM32M/RAM64M...) has a
synchronous write: only its address pins lead to its outputs, and its
data/write-enable/address pins are endpoints too.  Endpoints are grouped by (destination
register, source register) and the worst depth of each group is printed.
sim/board: make depth.  At 28.4 MHz (35.2 ns) about 30 levels is the limit.

--xdc (dragon_core, rtl/board/ks3_timing.xdc): then only the single-cycle
paths, i.e. those not between two flops of the multicycle set (every flop
except the ce_excl patterns): into an excluded flop or a BRAM from anything,
or into a multicycle flop from an excluded flop, a BRAM or a port.
"""
import fnmatch, json, re, sys

W = {'LUT1': 1, 'LUT2': 1, 'LUT3': 1, 'LUT4': 1, 'LUT5': 1, 'LUT6': 1,
     'MUXF7': 0.2, 'MUXF8': 0.2, 'CARRY4': 0.25, 'INV': 0}
SEQ = ('FDRE', 'FDSE', 'FDCE', 'FDPE', 'RAMB18E1', 'RAMB36E1', 'IBUF', 'OBUF', 'BUFG')
LUTR = ('RAM32M', 'RAM64M', 'RAM32X1D', 'RAM64X1D', 'RAM128X1D', 'RAM32X1S', 'RAM64X1S', 'RAM128X1S')


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    ntop = int(sys.argv[sys.argv.index('--top') + 1]) if '--top' in sys.argv else 25
    if '--top' in sys.argv:
        args.remove(str(ntop))
    pats = None
    if '--xdc' in sys.argv:
        xdc = sys.argv[sys.argv.index('--xdc') + 1]
        args.remove(xdc)
        blk = re.search(r'set ce_excl \{(.*?)\}', open(xdc).read(), re.S).group(1)
        pats = [p.replace('/', '.') for p in re.findall(r'board/core/(\S+?)_reg\*', blk)]
    d = json.load(open(args[0]))
    m = d['modules'][args[1]] if len(args) > 1 else next(iter(d['modules'].values()))
    sys.setrecursionlimit(1000000)
    pub = {}
    for n, v in m['netnames'].items():
        if not v.get('hide_name'):
            for i, b in enumerate(v['bits']):
                if isinstance(b, int):
                    pub.setdefault(b, n)
    cells, drv = m['cells'], {}
    for cn, c in cells.items():
        for p, dd in c['port_directions'].items():
            if dd == 'output':
                for b in c['connections'][p]:
                    if isinstance(b, int):
                        drv[b] = cn
    memo, memo_sc = {}, {}
    # multicycle flop (--xdc): an FD cell whose register is not in ce_excl
    mc = lambda cn: pats is not None and cells[cn]['type'].startswith('FD') and \
        not any(fnmatch.fnmatchcase(pub.get(cells[cn]['connections']['Q'][0], cn), p) for p in pats)

    def depth(bit, sc=False):
        # sc: single-cycle sources only (a multicycle flop source counts -inf)
        mm = memo_sc if sc else memo
        if not isinstance(bit, int):
            return (-1e9 if sc else 0), 'const'
        if bit in mm:
            return mm[bit]
        cn = drv.get(bit)
        if cn is None or cells[cn]['type'] in SEQ:
            mm[bit] = (-1e9 if sc and cn is not None and mc(cn) else 0,
                       pub.get(bit, cells[cn]['type'] if cn else 'port'))
            return mm[bit]
        mm[bit] = (-1e9 if sc else 0, 'loop')
        c, best = cells[cn], (-1e9, None)
        for p, dd in c['port_directions'].items():
            if dd == 'input' and (c['type'] not in LUTR or p.startswith(('ADDR', 'A', 'DPRA'))):
                for b in c['connections'][p]:
                    r = depth(b, sc)
                    if r[0] > best[0]:
                        best = r
        mm[bit] = (best[0] + W.get(c['type'], 1) if best[0] > -1e8 else -1e9, best[1])
        return mm[bit]

    res = {}
    for cn, c in cells.items():
        if c['type'] not in SEQ + LUTR:
            continue
        q = c['connections'].get('Q', [None])[0]
        dst = pub.get(q, cn) if c['type'].startswith('FD') else cn
        for p, dd in c['port_directions'].items():
            if dd == 'input' and p not in ('C', 'CLKARDCLK', 'CLKBWRCLK', 'WCLK'):
                for b in c['connections'][p]:
                    dp, src = depth(b, mc(cn))
                    if dp < 0:
                        continue
                    k = (dst, src)
                    res[k] = max(res.get(k, 0), dp)
    for (dst, src), dp in sorted(res.items(), key=lambda x: -x[1])[:ntop]:
        print('%6.2f  %-40s <- %s' % (dp, dst[:40], src))


if __name__ == '__main__':
    main()
