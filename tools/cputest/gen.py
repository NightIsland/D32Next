#!/usr/bin/env python3
"""Generate 6809 instruction-coverage ROMs for the Dragon 32 (D32Next).

usage: gen.py OUT.rom [--seed N] [--part K --parts P] [--list]

The ROM replaces BASIC at $8000-$BFFF.  It runs a list of tests twice:
pass 1 with CC.I=1 (masked), pass 2 with CC.I=0 while PIA0 raises IRQ on
every HS fall, so IRQs land at all points of all instructions.  Each test:

    setup:  S, DP, X, Y, U, D, CC to generator-chosen values, plus whatever
            the instruction needs (stack frames, pointers, RAM trampolines)
    the instruction under test
    dump:   PSHS CC,A,B,DP,X,Y,U   (the register state shows on the bus)

Coverage: every documented page 1/2/3 opcode in all its addressing modes,
every indexed postbyte mode on X/Y/U/S/PCR (direct and indirect), TFR/EXG
register pairs, PSH/PUL masks, all branches (taken and not), BSR/LBSR,
JMP/JSR via RAM trampolines, RTS, RTI (E=0/1), SWI/SWI2/SWI3, CWAI, SYNC.
All computed addresses stay in RAM ($1000-$7Dxx), so I/O is never written
(except PIA0 CRA by the init code).  Undocumented opcodes are not covered.

Run the same ROM on XRoar (tools/xroar-ref/run.sh --rom) and the RTL
(sim/system: make cputest) and compare bus traces with tools/tracediff.
"""
import argparse, random

ORG, STACK = 0x8000, 0x7E00
REG16 = {'X': 0, 'Y': 1, 'U': 2, 'S': 3}
LD16 = {'D': [0xCC], 'X': [0x8E], 'Y': [0x10, 0x8E], 'U': [0xCE], 'S': [0x10, 0xCE]}
CODE = {0: 'D', 1: 'X', 2: 'Y', 3: 'U', 4: 'S', 5: 'PC', 8: 'A', 9: 'B', 10: 'CC', 11: 'DP'}


class Blk:
    """Byte list with forward references: ('W', label) = 16-bit address of a
    label, ('L', name) defines a label at that point."""
    def __init__(self):
        self.items = []
    def __call__(self, *xs):
        self.items.extend(xs)
        return self
    def w(self, v):
        if isinstance(v, str):
            self.items.append(('W', v))
        else:
            self.items += [(v >> 8) & 0xff, v & 0xff]
        return self
    def label(self, n):
        self.items.append(('L', n))
        return self
    def assemble(self, org):
        labels, pc = {}, org
        for it in self.items:
            if isinstance(it, tuple):
                if it[0] == 'L': labels[it[1]] = pc
                else: pc += 2
            else:
                pc += 1
        out = bytearray()
        for it in self.items:
            if isinstance(it, tuple):
                if it[0] == 'W':
                    v = labels[it[1]]
                    out += bytes([v >> 8, v & 0xff])
            else:
                out.append(it & 0xff)
        return out, labels


def sx8(v):
    return v - 256 if v >= 128 else v


def idx_modes():
    m = []
    for rr in 'XYUS':
        m += [(rr, 'off5'), (rr, 0x80), (rr, 0x81), (rr, 0x82), (rr, 0x83), (rr, 0x84),
              (rr, 0x85), (rr, 0x86), (rr, 0x88), (rr, 0x89), (rr, 0x8B)]
        m += [(rr, x | 0x10) for x in (0x81, 0x83, 0x84, 0x85, 0x86, 0x88, 0x89, 0x8B)]
    m += [('PC', 0x8C), ('PC', 0x8D), ('PC', 0x9C), ('PC', 0x9D), (None, 0x9F)]
    return m


def gen_tests():
    T = []
    rmw = [0x0, 0x3, 0x4, 0x6, 0x7, 0x8, 0x9, 0xA, 0xC, 0xD, 0xF]
    for hi in (0x40, 0x50):
        for lo in rmw:
            T += [dict(k='plain', op=[hi | lo])] * 2
    for lo in rmw:
        T += [dict(k='mem', op=[lo], mode='dir'), dict(k='mem', op=[0x70 | lo], mode='ext')]
        T += [dict(k='mem', op=[0x60 | lo], mode='idx')] * 3
    for op in (0x12, 0x19, 0x1D, 0x3A, 0x3D):
        T += [dict(k='plain', op=[op])] * 3
    for op in (0x1A, 0x1C):
        T += [dict(k='imm8', op=[op])] * 3
    for op in (0x1E, 0x1F):
        for s in CODE:
            for d in CODE:
                T.append(dict(k='tfr', op=[op], s=s, d=d))
    for op in range(0x20, 0x30):
        T += [dict(k='bra', op=[op])] * 3
        T += [dict(k='lbra', op=[0x10, op] if op != 0x20 else [0x16])] * 2
    T += [dict(k='bsr', op=[0x8D])] * 2 + [dict(k='lbsr', op=[0x17])] * 2
    for op in (0x30, 0x31, 0x32, 0x33):
        T += [dict(k='mem', op=[op], mode='idx')] * 8
    for op in (0x34, 0x35, 0x36, 0x37):
        T += [dict(k='psh', op=[op], m=m) for m in list(range(0, 256, 7)) + [0xff, 0x80, 0x01, 0x40]]
    T += [dict(k='rts', op=[0x39])] * 2
    T += [dict(k='rti', op=[0x3B], e=0), dict(k='rti', op=[0x3B], e=1)] * 2
    T += [dict(k='cwai', op=[0x3C]), dict(k='sync', op=[0x13])] * 2
    T += [dict(k='swi', op=[0x3F]), dict(k='swi', op=[0x10, 0x3F]), dict(k='swi', op=[0x11, 0x3F])]
    alu8 = [0x0, 0x1, 0x2, 0x4, 0x5, 0x6, 0x7, 0x8, 0x9, 0xA, 0xB]
    for base in (0x80, 0xC0):
        for lo in alu8:
            for mode, hi in (('imm', 0x00), ('dir', 0x10), ('idx', 0x20), ('ext', 0x30)):
                if lo == 0x7 and mode == 'imm':
                    continue
                T += [dict(k='imm8' if mode == 'imm' else 'mem', op=[base | hi | lo], mode=mode)] * (3 if mode == 'idx' else 2)
    w16 = [([], 0x83), ([], 0x8C), ([], 0x8E), ([], 0x8F), ([], 0xC3), ([], 0xCC), ([], 0xCD), ([], 0xCE), ([], 0xCF),
           ([0x10], 0x83), ([0x10], 0x8C), ([0x10], 0x8E), ([0x10], 0x8F), ([0x10], 0xCE), ([0x10], 0xCF),
           ([0x11], 0x83), ([0x11], 0x8C)]
    for pre, op in w16:
        for mode, hi in (('imm', 0x00), ('dir', 0x10), ('idx', 0x20), ('ext', 0x30)):
            if (op & 0xf) in (0xD, 0xF) and mode == 'imm':
                continue
            T += [dict(k='imm16' if mode == 'imm' else 'mem', op=pre + [op | hi], mode=mode)] * (3 if mode == 'idx' else 1)
    for mode, op in (('dir', 0x0E), ('ext', 0x7E), ('idx', 0x6E), ('dir', 0x9D), ('ext', 0xBD), ('idx', 0xAD)):
        T += [dict(k='jmp', op=[op], mode=mode)] * (8 if mode == 'idx' else 2)
    for md in idx_modes():
        T.append(dict(k='mem', op=[0xA6], mode='idx', force=md))
        T.append(dict(k='mem', op=[0xA7], mode='idx', force=md))
        T.append(dict(k='mem', op=[0xEC], mode='idx', force=md))
    return T


def stores(op):
    """True if the instruction writes its memory operand."""
    o = op[-1]
    if o < 0x80:
        return (o >> 4) in (0, 6, 7) and (o & 0xf) not in (0xD, 0xE)
    return (o & 0xf) in (0x7, 0xF) or (o & 0xf) == 0xD and o >= 0xC0


def safe(ea, n=2):
    return 0x1000 <= ea and ea + n <= 0x7D00


def emit_test(t, r):
    """Returns a Blk or None (test skipped)."""
    b = Blk()
    regs = dict(X=0x3100 + r.randrange(-0x80, 0x80), Y=0x3200 + r.randrange(-0x80, 0x80),
                U=0x3300 + r.randrange(-0x80, 0x80), S=STACK)
    D = r.randrange(0x10000) if r.random() < 0.5 else r.randrange(0x1000, 0x7000)
    cc = r.randrange(256)
    op, k = t['op'], t['k']

    def header():
        b(*LD16['S']).w(regs['S'])
        b(0x86, 0x20, 0x1F, 0x8B)                         # DP = $20
        b(*LD16['X']).w(regs['X'])
        b(*LD16['Y']).w(regs['Y'])
        b(*LD16['U']).w(regs['U'])

    def d_and_cc(load_d=True):
        if load_d:
            b(*LD16['D']).w(regs['D'])
        b(0x34, 0x02, 0x86, cc, 0x9A, 0x11, 0x94, 0x10, 0x1F, 0x8A, 0x35, 0x02)   # PSHS A; LDA #cc; ORA <$11; ANDA <$10; TFR A,CC; PULS A

    def dump():
        b(0x34, 0x7F)

    if k == 'tfr':
        s, d = t['s'], t['d']
        big = lambda c: c < 8
        ex = op[0] == 0x1E
        if (d in (4, 5) or (ex and s in (4, 5))) and not (big(s) and big(d)):
            return None
        if {s, d} == {4, 5}:
            return None                                 # S would point into ROM
        if d == 4 or (ex and s == 4):
            D = r.randrange(0x1000, 0x7000)
        regs['D'] = D
        jumps = d == 5 or (ex and s == 5)
        other = CODE[s if d == 5 else d]
        header()
        if jumps and other != 'PC':
            b(*LD16[other]).w('next')
            if other == 'D':
                d_and_cc(load_d=False)
            else:
                d_and_cc()
        else:
            d_and_cc()
        b(op[0], (s << 4) | d).label('next')
        dump()
        return b
    regs['D'] = D
    if k in ('bra', 'lbra', 'bsr', 'lbsr'):
        header(); d_and_cc()
        if k in ('bra', 'bsr'): b(op[0], 0x00)
        else: b(*op, 0, 0)
        dump()
        return b
    if k == 'rts':
        header(); b(0x8E).w('next'); b(0x34, 0x10); d_and_cc()
        b(0x39).label('next'); dump()
        return b
    if k == 'rti':
        header()
        b(0x8E).w('next'); b(0x34, 0x10)                     # PC
        if t['e'] == 0:
            b(0x86, (r.randrange(256) & 0x7F) | 0x50, 0x34, 0x02)
            d_and_cc()
        else:
            cc |= 0x80
            d_and_cc()
            b(0x34, 0x7F)                                    # U,Y,X,DP,B,A,CC (E=1)
        b(0x3B).label('next'); dump()
        return b
    if k == 'cwai':
        header(); d_and_cc(); b(0x3C, r.choice([0xEF, 0xAF, 0xFF & ~0x10])); dump(); return b
    if k in ('sync', 'swi', 'plain'):
        header(); d_and_cc(); b(*op); dump(); return b
    if k == 'psh':
        m = t['m']
        header()
        if op[0] in (0x35, 0x37):
            psh = 0x34 if op[0] == 0x35 else 0x36
            if m & 0x80:
                b(0x8E).w('next'); b(psh, 0x10)
            if m & 0x7F:
                b(psh, m & 0x7F)
        d_and_cc()
        b(op[0], m).label('next'); dump()
        return b
    if k == 'imm8':
        v = r.randrange(256)
        header(); d_and_cc(); b(*op, v); dump(); return b
    if k == 'imm16':
        v = r.randrange(0x1000, 0x7000) if op[-1] in (0xCE,) and op[0] == 0x10 else r.randrange(0x10000)
        header(); d_and_cc(); b(*op).w(v); dump(); return b

    # memory operand (k = 'mem' or 'jmp')
    mode = t['mode']
    jump = k == 'jmp'
    wr = stores(op)
    if mode == 'dir':
        ea = 0x2000 | r.randrange(0x20, 0xF0)
        operand = [ea & 0xff]
        tramp = ea
        ptr = None
    elif mode == 'ext':
        ea = r.randrange(0x3800, 0x6000)
        operand = [ea >> 8, ea & 0xff]
        tramp = ea
        ptr = None
    else:
        md = t.get('force') or r.choice(idx_modes())
        rr, pb = md
        if jump and rr == 'PC':
            return None
        operand, ea, ptr = encode_indexed(r, rr, pb, regs, D)
        if operand is None:
            return None
        if ptr is not None:
            if not safe(ptr):
                return None
            ea = r.randrange(0x4000, 0x6000)
            tramp = ea
        elif rr == 'PC':
            if wr:
                return None
            tramp = None
        else:
            if not safe(ea, 3) or (rr == 'S' and (wr or jump) and ea >= STACK - 0x20):
                return None
            tramp = ea
        # LEA: ea need not be RAM, but keep S sane
        if op[0] == 0x32 and (ea is None or not safe(ea, 0x30)):
            return None
    lds = len(op) == 2 and op[0] == 0x10 and op[1] in (0xDE, 0xEE, 0xFE)
    if lds and (ea is None or not safe(ea)):
        return None
    header()
    if ptr is not None:
        b(0x8E).w(ea); b(0xBF).w(ptr); b(*LD16['X']).w(regs['X'])        # pointer -> ea
    if lds:                                                            # LDS: a RAM stack value
        b(0x8E).w(r.randrange(0x4000, 0x7000)); b(0xBF).w(ea); b(*LD16['X']).w(regs['X'])
    if jump:
        b(0x86, 0x7E, 0xB7).w(tramp)                                   # JMP next at tramp
        b(0x8E).w('next'); b(0xBF).w(tramp + 1); b(*LD16['X']).w(regs['X'])
    d_and_cc()
    b(*op, *operand).label('next'); dump()
    return b


def encode_indexed(r, rr, pb, regs, D):
    """-> (postbytes, ea, pointer_location or None).  For PCR the ea is
    left None (the CPU computes it; reads only)."""
    if pb == 0x9F:
        loc = r.randrange(0x5000, 0x5800)
        return [0x9F, loc >> 8, loc & 0xff], None, loc
    if rr == 'PC':
        if (pb & 0xf) == 0xC:
            off = r.randrange(-128, 128); post = [pb, off & 0xff]
        else:
            off = r.randrange(-0x400, 0x400); post = [pb, (off >> 8) & 0xff, off & 0xff]
        return post, None, None   # indirect via ROM pointer: read-only tests
    base, rc = regs[rr], REG16[rr] << 5
    if pb == 'off5':
        off = r.randrange(-16, 16)
        return [rc | (off & 0x1f)], (base + off) & 0xffff, None
    m = pb & 0xf
    post = [pb | rc]
    if m == 0x0: ea = base
    elif m == 0x1: ea = base
    elif m == 0x2: ea = base - 1
    elif m == 0x3: ea = base - 2
    elif m == 0x4: ea = base
    elif m == 0x5: ea = base + sx8(D & 0xff)
    elif m == 0x6: ea = base + sx8(D >> 8)
    elif m == 0x8:
        off = r.randrange(-128, 128); post.append(off & 0xff); ea = base + off
    elif m == 0x9:
        off = r.randrange(-0x800, 0x800); post += [(off >> 8) & 0xff, off & 0xff]; ea = base + off
    elif m == 0xB: ea = base + D
    ea &= 0xffff
    return post, (None if pb & 0x10 else ea), (ea if pb & 0x10 else None)


def build(tests, r):
    blocks = []
    for t in tests:
        blk = emit_test(t, r)
        if blk is not None:
            blocks.append(blk)
    out = bytearray()
    init = Blk()
    init(0xB7, 0xFF, 0xDD)                         # SAM M=2 (32K/64K dynamic RAM map)
    init(*LD16['S']).w(STACK)
    init(0x86, 0x20, 0x1F, 0x8B)                   # DP = $20
    init(0x86, 0xFF, 0x97, 0x10, 0x86, 0x50, 0x97, 0x11)   # pass 1: AND $FF, OR $50
    init(0x86, 0x05, 0xB7, 0xFF, 0x01, 0xB6, 0xFF, 0x00)   # PIA0 CRA=$05 (HS IRQ); clear flag
    code, _ = init.assemble(ORG)
    out += code
    loop = ORG + len(out)
    for blk in blocks:
        code, _ = blk.assemble(ORG + len(out))
        out += code
    tail = Blk()
    tail(0x86, 0x20, 0x1F, 0x8B, 0x96, 0x11, 0x81, 0x40, 0x27).label('x')
    tail.items.append(0)  # patched below
    tail.label('y')
    tail(0x86, 0xEF, 0x97, 0x10, 0x86, 0x40, 0x97, 0x11, 0x7E).w(loop)
    tail.label('done')(0x1A, 0x50, 0x20, 0xFE)
    tail.label('irq')(0xB6, 0xFF, 0x00, 0x3B)
    tail.label('rti')(0x3B)
    code, lab = tail.assemble(ORG + len(out))
    code[lab['x'] - ORG - len(out)] = lab['done'] - lab['y']
    out += code
    if len(out) > 0x3FF0:
        raise SystemExit(f"ROM overflow: {len(out)} bytes; use more --parts")
    rom = out + bytearray([0x12] * (0x3FF0 - len(out)))
    for v in (0, lab['rti'], lab['rti'], lab['rti'], lab['irq'], lab['rti'], lab['rti'], ORG):
        rom += bytes([v >> 8, v & 0xff])
    return rom, len(out), len(blocks), lab


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('out')
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--part', type=int, default=0)
    ap.add_argument('--parts', type=int, default=1)
    a = ap.parse_args()
    r = random.Random(a.seed * 1000 + a.part)
    tests = gen_tests()[a.part::a.parts]
    rom, used, n, lab = build(tests, r)
    open(a.out, 'wb').write(rom)
    print(f"{a.out}: {n} tests, {used} bytes, end loop at ${lab['done'] + 2:04x}")


if __name__ == '__main__':
    main()
