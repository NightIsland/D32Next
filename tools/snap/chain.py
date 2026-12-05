#!/usr/bin/env python3
"""Snapshot state chain: layout and completeness check (D32Next, GPLv3).

usage: chain.py [--check] [--yosys-json FILE] [--header FILE] RTL.v...

docs/investigations/snapshots.md section 1.3.  Every module with state has a
chain: statements `if (sn_sh) {f1, ..., fn, out} <= {in, f1, ..., fn};`
(fields, then the segment's output flop; the input link, then the same
fields) and instances `.sn_i(link), .sn_o(link)`, linked from `sn_i` to the
expression assigned to `sn_o`.  dragon_core's chain ends in SDATA.

1. Flip-flops and written memories of every module come from yosys `proc`
   (no flatten) of dragon_core, for the Dragon and the CoCo parameters.
   Every one must be in a chain or in a `// SNAP-SKIP: names (reason)`
   comment of its module (`*` wildcards; a wildcard never covers a chained
   flop), never both: a new flop fails the check until someone decides.
2. The chain must be linked: each segment's right side = its input link,
   then its left side without the output flop; every segment and chained
   instance used once, from sn_i to sn_o.
3. The layout: stream bit p = the p-th bit out of SDATA (bit p % 32 of word
   p / 32); a field's bit k is stream bit off + k (LSB first).  The pad
   segment (sn_pad, SNAP_PAD bits) makes the length a multiple of 32.
   Written: dragon_core.v's SNAP_LAYOUT localparams (SNAP_LEN, SNAP_ID =
   CRC-16 of the field list, SNAP_PAD) and tools/snap/snap_layout.h (the field table
   for the firmware and the test bench).  --check: fail instead of writing
   when either is out of date.
--mutant: the check's own test: a copy of the RTL with one new flop in
pia6821_side (neither chained nor skipped) must fail the completeness check.
"""
import fnmatch, json, os, re, subprocess, sys, tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '../..'))
FF = ('$dff', '$adff', '$dffe', '$sdff', '$sdffe', '$aldff', '$dffsr', '$sdffce', '$adffe', '$dlatch')


def die(m):
    sys.exit('chain.py: ' + m)


def yosys(files, coco):
    with tempfile.TemporaryDirectory() as d:
        j = os.path.join(d, 'n.json')
        cp = 'chparam -set COCO 1 dragon_core; ' if coco else ''
        subprocess.run(['yosys', '-q', '-p', f'read_verilog {" ".join(files)}; {cp}hierarchy -top dragon_core; proc; write_json {j}'],
                       check=True)
        return json.load(open(j))['modules']


def module_state(m):
    """{name: set of flop bit indices}, {memory: width} of one yosys module"""
    names = {}
    for n, v in m['netnames'].items():
        if '$' in n:
            continue
        for i, b in enumerate(v['bits']):
            if isinstance(b, int):
                names.setdefault(b, []).append((n, i))
    flops, unnamed = {}, 0
    for c in m['cells'].values():
        if c['type'] not in FF:
            continue
        for b in c['connections']['Q']:
            if b in names:
                for n, i in names[b]:
                    flops.setdefault(n, set()).add(i)
            else:
                unnamed += 1       # memory write-port registers ($memwr, $mem2bits)
    mems = {}
    for c in m['cells'].values():
        mid = c['parameters'].get('MEMID', '').lstrip('\\')
        if c['type'].startswith('$memwr') and '$' not in mid:
            mems[mid] = m['memories'][mid]['width']
    width = {n: len(v['bits']) for n, v in m['netnames'].items() if '$' not in n}
    width.update({n: v['width'] for n, v in m.get('memories', {}).items() if '$' not in n and n not in width})
    return flops, mems, width


def strip_comments(t):
    return re.sub(r'/\*.*?\*/', ' ', re.sub(r'//[^\n]*', '', t), flags=re.S)


def parse_source(files):
    """per module name: segments, instances, sn_o, skips"""
    mods = {}
    for f in files:
        txt = open(f).read()
        for mm in re.finditer(r'^\s*module\s+(\w+)(.*?)^\s*endmodule', txt, re.S | re.M):
            name, body = mm.group(1), mm.group(2)
            skips = []
            for sm in re.finditer(r'SNAP-SKIP:([^\n]*)', body):
                skips += re.sub(r'\([^()]*\)|;', ' ', sm.group(1)).split()
            code = strip_comments(body)
            segs = []
            for sm in re.finditer(r'if\s*\(\s*sn_sh\s*\)\s*\{([^}]*)\}\s*<=\s*\{([^}]*)\}\s*;', code):
                lhs = [x.strip() for x in sm.group(1).split(',')]
                rhs = [x.strip() for x in sm.group(2).split(',')]
                if rhs[1:] != lhs[:-1]:
                    die(f'{name}: segment sides differ: {{{", ".join(lhs)}}} <= {{{", ".join(rhs)}}}')
                segs.append((rhs[0], lhs[:-1], lhs[-1]))
            insts = []
            for im in re.finditer(r'\.sn_i\s*\(\s*([\w\[\]]+)\s*\)', code):
                hm = None
                for hm in re.finditer(r'\b([A-Za-z_]\w*)\s*(?:#\s*\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\))?\s*([A-Za-z_]\w*)\s*\(\s*\.',
                                      code[:im.start()]):
                    pass
                om = re.search(r'\.sn_o\s*\(\s*([\w\[\]]+)\s*\)', code[im.start():])
                if not hm or not om:
                    die(f'{name}: can\'t parse the instance at .sn_i({im.group(1)})')
                insts.append((im.group(1), hm.group(1), hm.group(2), om.group(1)))
            om = re.search(r'assign\s+sn_o\s*=\s*([\w\[\]]+)\s*;', code)
            mods[name] = dict(segs=segs, insts=insts, out=om.group(1) if om else 'sn_o', skips=skips,
                              chained=bool(segs or insts))
    return mods


def field_bits(f, width):
    """'x' -> (x, all bits), 'x[3]' -> (x, {3})"""
    m = re.fullmatch(r'(\w+)(?:\[(\d+)\])?', f)
    if not m:
        die(f'field {f}: only whole regs or single bits')
    n = m.group(1)
    if n not in width:
        die(f'field {f}: no such reg')
    return n, ({int(m.group(2))} if m.group(2) else set(range(width[n])))


def check_module(name, src, flops, mems, width):
    chained = {}
    for _, fields, out in src['segs']:
        for f in fields + [out]:
            n, b = field_bits(f, width)
            if n not in flops or not b <= flops[n]:
                die(f'{name}: chained {f} is not a flip-flop')
            if chained.get(n, set()) & b:
                die(f'{name}: {f} chained twice')
            chained.setdefault(n, set()).update(b)
    skips = src['skips']
    explicit = [s for s in skips if '*' not in s]
    for s in explicit:
        if s not in width and s not in mems:
            die(f'{name}: SNAP-SKIP {s}: no such signal or memory')
        if s in chained:
            die(f'{name}: {s} is both chained and skipped')
    missing = []
    for n, bits in sorted(flops.items()):
        if any(fnmatch.fnmatchcase(n, s) for s in skips) and n not in chained:
            continue
        if bits - chained.get(n, set()):
            missing.append(n)
    return missing, [mm for mm in mems if not any(fnmatch.fnmatchcase(mm, s) for s in skips)]


def crc16(data):
    c = 0xffff
    for b in data:
        c ^= b << 8
        for _ in range(8):
            c = (c << 1 ^ 0x1021 if c & 0x8000 else c << 1) & 0xffff
    return c


def main():
    a = sys.argv[1:]
    check, mutant = '--check' in a, '--mutant' in a
    a = [x for x in a if x not in ('--check', '--mutant')]
    hdr = os.path.join(ROOT, 'tools/snap/snap_layout.h')
    if '--header' in a:
        i = a.index('--header'); hdr = a[i + 1]; del a[i:i + 2]
    files = a or [os.path.join(ROOT, 'rtl', f) for f in
                  ('dragon_core.v', 'mc6809i.v', 'sam6883.v', 'vdg6847.v', 'pia6821.v', 'wd2797.v', 'cas_player.v', 'cas_fast.v')]
    if mutant:
        with tempfile.TemporaryDirectory() as d:
            for f in files:
                t = open(f).read()
                if os.path.basename(f) == 'pia6821.v':
                    t = t.replace('    assign sn_o = sn_q;\n', '    assign sn_o = sn_q;\n    reg snap_mutant_q = 1\'b0;\n'
                                  '    always @(posedge clk) if (ce) snap_mutant_q <= ~snap_mutant_q;\n', 1)
                open(os.path.join(d, os.path.basename(f)), 'w').write(t)
            r = subprocess.run([sys.executable, __file__, '--check', '--header', hdr] + [os.path.join(d, os.path.basename(f)) for f in files],
                               capture_output=True, text=True)
        if r.returncode == 0 or 'snap_mutant_q' not in r.stderr:
            die('mutant: a new flop was not caught:\n' + r.stdout + r.stderr)
        print('chain.py: mutant caught: ' + [l for l in r.stderr.splitlines() if 'snap_mutant_q' in l][0].strip())
        return
    src = parse_source(files)
    layouts = []
    for coco in (False, True):
        net = yosys(files, coco)
        state = {}
        for mn, m in net.items():
            base = re.sub(r'^\$paramod\$[0-9a-f]+\\|^\$paramod\\', '', mn).split('\\')[0]
            state[mn] = (base,) + module_state(m)
        bad = []
        for mn, (base, flops, mems, width) in state.items():
            if base not in src:
                die(f'no source for module {base}')
            # bits named twice (e.g. an output assigned from flops): drop the names not declared as regs
            missing, mmiss = check_module(base, src[base], flops, mems, width)
            # a missing name whose bits are all covered by another (chained or skipped) name is an alias
            m = net[mn]
            bits = lambda n: [m['netnames'][n]['bits'][i] for i in flops[n]]
            cov = {b for n in flops if n not in missing for b in bits(n)}
            missing = [n for n in missing if not all(b in cov for b in bits(n))]
            bad += [f'{base}: flip-flop {n} ({len(flops[n])} bits) neither chained nor in SNAP-SKIP' for n in missing]
            bad += [f'{base}: memory {n} neither chained nor in SNAP-SKIP' for n in mmiss]
        if bad:
            die('completeness check failed%s:\n  ' % (' (CoCo)' if coco else '') + '\n  '.join(sorted(set(bad))))
        # walk the chain from the top: (path, field, width) in chain order (input first)
        bymod = {}
        for mn, (base, flops, mems, width) in state.items():
            bymod.setdefault(base, []).append(mn)
        top = 'dragon_core'

        def walk(base, mn, path):
            s, width = src[base], state[mn][3]
            elems = [(i, ('seg', f, o)) for i, f, o in s['segs']] + \
                    [(i, ('inst', t, n, o)) for i, t, n, o in s['insts']]
            link, out, seq, used = 'sn_i', s['out'], [], set()
            if out is None:
                die(f'{base}: no "assign sn_o = ..."')
            while link != out:
                nx = [k for k, (i, e) in enumerate(elems) if i == link and k not in used]
                if len(nx) != 1:
                    die(f'{base}: chain link {link}: {len(nx)} elements take it')
                k = nx[0]; used.add(k)
                e = elems[k][1]
                if e[0] == 'seg':
                    for f in e[1] + [e[2]]:
                        n, b = field_bits(f, width)
                        seq.append((path + f, len(b)))
                    link = e[2]
                else:
                    cands = [m for m in bymod.get(e[1], []) if m in sub_of(mn, e[2])]
                    if len(cands) != 1:
                        die(f'{base}: instance {e[2]} ({e[1]}) not found in the netlist')
                    seq += walk(e[1], cands[0], path + e[2] + '.')
                    link = e[3]
            if len(used) != len(elems):
                die(f'{base}: chain elements not linked from sn_i to sn_o')
            return seq

        def sub_of(mn, inst):
            c = net[mn]['cells'].get(inst)
            return [c['type']] if c else []
        seq = walk(top, [m for m in bymod[top]][0], '')
        layouts.append(seq)
    if layouts[0] != layouts[1]:
        die('the Dragon and CoCo chains differ (a parameter changes a chained flop)')
    seq = layouts[0]
    # stream order: the last bit of the chain leaves first
    fields = [(p, w) for p, w in seq if p != 'sn_pad']
    raw = sum(w for p, w in fields)
    pad = (-raw) % 32 or 32
    total = raw + pad
    if total > 4095:
        die(f'chain of {total} bits does not fit SCTL [15:4]')
    out, off = [], 0
    for p, w in reversed([(p, (pad if p == 'sn_pad' else w)) for p, w in seq]):
        if p != 'sn_pad' and not re.search(r'(^|\.)sn_[qk](\[\d+\])?$', p):   # (link flops: no state)
            out.append((p, off, w))
        off += w
    assert off == total
    lid = crc16(''.join(f'{p}:{o}:{w};' for p, o, w in out).encode())
    # dragon_core.v localparams
    core = os.path.join(ROOT, 'rtl/dragon_core.v')
    t = open(core).read()
    blk = (f"// BEGIN SNAP_LAYOUT (generated by tools/snap/chain.py)\n"
           f"localparam [11:0] SNAP_LEN = 12'd{total};      // chain length in bits (a multiple of 32)\n"
           f"localparam [15:0] SNAP_ID  = 16'h{lid:04x};     // layout id (CRC-16 of the field list)\n"
           f"localparam        SNAP_PAD = {pad};            // pad bits that make SNAP_LEN a multiple of 32\n"
           f"// END SNAP_LAYOUT")
    t2 = re.sub(r'// BEGIN SNAP_LAYOUT.*?// END SNAP_LAYOUT', blk, t, flags=re.S)
    h = ['// tools/snap/snap_layout.h - the snapshot state chain layout (generated by tools/snap/chain.py;',
         '// docs/investigations/snapshots.md).  Stream bit p = the p-th bit out of SDATA',
         '// (word p / 32, bit p % 32); a field\'s bit k is stream bit off + k.',
         '// id = CRC-16/CCITT-FALSE of the name (the CORE chunk\'s field id).',
         '#ifndef SNAP_LAYOUT_H', '#define SNAP_LAYOUT_H',
         f'#define SNAP_LEN    {total}u', f'#define SNAP_WORDS  {total // 32}u', f'#define SNAP_ID     0x{lid:04x}u',
         f'#define SNAP_NFIELD {len(out)}u',
         'struct snap_field { const char *name; unsigned short id, off; unsigned char w; };',
         '#ifdef SNAP_FIELDS',
         'static const struct snap_field snap_fields[SNAP_NFIELD] = {']
    ids = set()
    for p, o, w in sorted(out, key=lambda x: x[1]):
        i = crc16(p.encode())
        if i in ids:
            die(f'field id clash at {p}')
        ids.add(i)
        h.append(f'\t{{"{p}", 0x{i:04x}, {o}, {w}}},')
    h += ['};', '#endif', '#endif', '']
    h = '\n'.join(h)
    old_h = open(hdr).read() if os.path.exists(hdr) else ''
    stale = [f for f, a_, b_ in ((core, t, t2), (hdr, old_h, h)) if a_ != b_]
    if check:
        if stale:
            die('out of date (run tools/snap/chain.py): ' + ' '.join(os.path.relpath(f, ROOT) for f in stale))
    else:
        if t != t2:
            open(core, 'w').write(t2)
        if old_h != h:
            open(hdr, 'w').write(h)
    print(f'chain.py: {len(out)} fields, {raw} bits + {pad} pad = {total} ({total // 32} words), id {lid:04x}'
          + (', up to date' if check else (', wrote ' + ' '.join(os.path.relpath(f, ROOT) for f in stale) if stale else ', unchanged')))


if __name__ == '__main__':
    main()
