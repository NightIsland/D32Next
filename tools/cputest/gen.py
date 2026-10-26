#!/usr/bin/env python3
"""Generate 6809 instruction-coverage ROMs for the Dragon 32 (D32Next).

usage: gen.py OUT.rom [--seed N] [--part K --parts P] [--stim FILE [--stim-ticks N]] [--list FILE]
       gen.py OUT.rom --hcf BYTES          (e.g. --hcf 10,14: HCF lock-up ROM)
       gen.py OUT.rom --arm K              (NMI arming case K, see ARM_CASES)
       gen.py OUT.rom --sync K --stim F    (SYNC loop, K=0 masked / 1 unmasked, with a
                                            HALT pulse swept around each wake-up)

The ROM replaces BASIC at $8000-$BFFF.  It runs a list of tests three times:
pass 1 with CC.F=CC.I=1 (masked), pass 2 with CC.I=0, pass 3 with CC.F=CC.I=0,
while PIA0 raises IRQ on every HS fall, so IRQs land at all points of all
instructions.  --stim also writes a random scripted IRQ/FIRQ/NMI/HALT
schedule (tools/xroar-ref patch 0003; tb.cpp --irq/--firq/--nmi/--halt), so
NMI (also inside IRQ/FIRQ handlers and CWAI/SYNC with masks set), FIRQ (also
during IRQ) and HALT (at every point of every instruction, SYNC and CWAI)
are exercised the same way.  Each test:

    setup:  S, DP, X, Y, U, D, CC to generator-chosen values, plus whatever
            the instruction needs (stack frames, pointers, RAM trampolines)
    the instruction under test
    dump:   PSHS CC,A,B,DP,X,Y,U   (the register state shows on the bus)

Coverage: every documented page 1/2/3 opcode in all its addressing modes,
every indexed postbyte mode on X/Y/U/S/PCR (direct and indirect), TFR/EXG
register pairs, PSH/PUL masks, all branches (taken and not), BSR/LBSR,
JMP/JSR via RAM trampolines, RTS, RTI (E=0/1), SWI/SWI2/SWI3, CWAI, SYNC.
Undocumented (as XRoar 1.12.1 mc6809.c models them): every opcode of pages
0, 2 and 3 (aliases, NGC/XDEC/XCLR, $18, $1B, $38, $3E/$103E/$113E, $87/$C7,
$8F/$CF, XADDD/XADDU, page 2/3 fall-through and "illegal" opcodes), prefix
chains ($10 $11 ..., the first prefix wins), the undocumented indexed postbytes
(1RRI0111, 1RRI1010, 1RRI1110, [,R+], [,-R], non-indirect 1RR01111, PCR with
any RR), and TFR/EXG with every register code 0-F.  HCF ($14/$15/$CD on
every page) never returns, so it gets its own small ROMs (--hcf).
All computed addresses stay in RAM ($1000-$7Dxx), so I/O is never written
(except PIA0 CRA by the init code).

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


def page0_kind(op):
    """XRoar page-0 behaviour of op -> (kind, mode) ('prefix', 'hcf' too)."""
    hi, lo = op >> 4, op & 15
    if op in (0x10, 0x11):
        return 'prefix', None
    if op in (0x14, 0x15, 0xCD):
        return 'hcf', None
    if hi == 0:
        return ('jmp' if lo == 0xE else 'mem'), 'dir'
    if hi == 1:
        return {0x13: ('sync', None), 0x16: ('lbra', None), 0x17: ('lbsr', None),
                0x1A: ('imm8', None), 0x1C: ('imm8', None), 0x1E: ('tfr', None),
                0x1F: ('tfr', None)}.get(op, ('plain', None))      # 12 18 19 1B 1D
    if hi == 2:
        return 'bra', None
    if hi == 3:
        if lo <= 3:
            return 'mem', 'idx'
        return {0x34: 'psh', 0x35: 'psh', 0x36: 'psh', 0x37: 'psh', 0x38: 'imm8', 0x39: 'rts',
                0x3B: 'rti', 0x3C: 'cwai', 0x3E: 'reset3e', 0x3F: 'swi'}.get(op, 'plain'), None
    if hi in (4, 5):
        return 'plain', None
    if hi in (6, 7):
        return ('jmp' if lo == 0xE else 'mem'), ('idx' if hi == 6 else 'ext')
    mode = ('imm', 'dir', 'idx', 'ext')[hi & 3]
    if lo == 0xD and hi == 8:
        return 'bsr', None
    if lo == 0xD and hi in (9, 0xA, 0xB):
        return 'jmp', mode
    if mode == 'imm':
        if lo == 0xF:
            return 'stimm', None
        return ('imm16' if lo in (3, 0xC, 0xE) else 'imm8'), None
    return 'mem', mode


def xroar_decode(page, op):
    """Mirror of mc6809i.v PageDecode (XRoar op | page) -> (kind, mode, eff)
    where eff = (page, op) as the core runs it (page 0 = fall-through)."""
    if page == 0 or op in (0x10, 0x11):
        k, m = page0_kind(op)
        return k, m, (0, op)
    hi, lo = op >> 4, op & 15
    keep = ill = False
    if op in (0x3E, 0x3F):
        keep = True
    elif hi == 2 or (op >= 0x80 and lo in (0xE, 0xF) and op not in (0x8F, 0xCF)):
        keep, ill = page == 2, page == 3
    elif hi == 3 and lo <= 3:
        ill = page == 3
    elif op >= 0x80 and lo == 3:
        keep = True
    elif op >= 0x80 and lo == 0xC:
        keep, ill = hi < 0xC, hi >= 0xC
    elif op >= 0x80 and lo == 0xD and hi >= 0xD:
        ill = True
    if ill:
        return 'plain', None, (page, None)
    if op == 0x8D:
        return 'lbra', None, (0, 0x16)
    if not keep:
        k, m = page0_kind(op)
        return k, m, (0, op)
    if op == 0x3E:
        return 'reset3e', None, (page, op)
    if op == 0x3F:
        return 'swi', None, (page, op)
    if hi == 2:
        return 'lbra', None, (page, op)
    mode = ('imm', 'dir', 'idx', 'ext')[hi & 3]
    if mode == 'imm':
        return 'imm16', None, (page, op)
    return 'mem', mode, (page, op)


def is_lds(eff):
    return eff[0] == 2 and eff[1] in (0xCE, 0xDE, 0xEE, 0xFE)


def idx_modes():
    m = []
    for rr in 'XYUS':
        m += [(rr, 'off5'), (rr, 0x80), (rr, 0x81), (rr, 0x82), (rr, 0x83), (rr, 0x84),
              (rr, 0x85), (rr, 0x86), (rr, 0x88), (rr, 0x89), (rr, 0x8B)]
        m += [(rr, x | 0x10) for x in (0x81, 0x83, 0x84, 0x85, 0x86, 0x88, 0x89, 0x8B)]
    m += [('PC', 0x8C), ('PC', 0x8D), ('PC', 0x9C), ('PC', 0x9D), (None, 0x9F)]
    return m


def idx_modes_undoc():
    m = []
    for rr in 'XYUS':
        m += [(rr, 0x87), (rr, 0x97), (rr, 0x8A), (rr, 0x9A), (rr, 0x8E), (rr, 0x9E), (rr, 0x90), (rr, 0x92)]
        m += [(rr, 0x8F), ('PC' + rr, 0x8C), ('PC' + rr, 0x9D)]
    m += [(None, 0x8F)]
    return m


def classify(op):
    """bytes (prefixes + opcode) -> (kind, mode, eff) as XRoar runs them."""
    page = {0x10: 2, 0x11: 3}[op[0]] if len(op) > 1 else 0   # the first prefix wins
    return xroar_decode(page, op[-1])


def gen_tests(stim=False):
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
    T += [dict(k='cwai', op=[0x3C]), dict(k='sync', op=[0x13])] * (16 if stim else 2)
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
    T += undoc_tests()
    return T


def undoc_tests():
    """XRoar's undocumented behaviour (mc6809.c): every opcode on every page,
    prefix chains, undocumented postbytes, all TFR/EXG register codes."""
    T = []
    r = random.Random(6809)                      # fixed: the same list for every part
    for pfx in ([], [0x10], [0x11]):
        for op in range(256):
            k, mode, eff = classify(pfx + [op])
            if k in ('prefix', 'hcf'):
                continue
            t = dict(k=k, op=pfx + [op], mode=mode)
            if k == 'tfr':
                t.update(s=r.randrange(16), d=r.randrange(16))
            if k == 'psh':
                t.update(m=r.randrange(256))
            if k == 'rti':
                t.update(e=r.randrange(2))
            n = 3 if (k == 'plain' and op >= 0x40) or mode == 'idx' else 1
            T += [dict(t) for _ in range(n)]
    for _ in range(80):                          # prefix chains: the first prefix wins
        chain = [r.choice((0x10, 0x11)) for _ in range(r.randint(2, 4))]
        while True:
            op = r.randrange(256)
            k, mode, eff = classify(chain + [op])
            if k not in ('prefix', 'hcf', 'tfr', 'psh', 'rti'):
                break
        T.append(dict(k=k, op=chain + [op], mode=mode))
    for md in idx_modes_undoc():                 # undocumented indexed postbytes
        for op in ([0xA6], [0xA7], [0xEC], [0x30], [0x32], [0x6C], [0xAD], [0x10, 0xAE], [0x11, 0xA3]):
            k, mode, eff = classify(op)
            T.append(dict(k=k, op=op, mode='idx', force=md))
    for op in (0x1E, 0x1F):                      # every register code pair
        for sr in range(16):
            for d in range(16):
                if sr not in CODE or d not in CODE:
                    T.append(dict(k='tfr', op=[op], s=sr, d=d))
    return T


def stores(op):
    """True if the instruction writes its memory operand."""
    o = op[-1]
    if o < 0x80:
        return (o >> 4) in (0, 6, 7) and (o & 0xf) not in (0xD, 0xE)
    return (o & 0xf) in (0x7, 0xF) or (o & 0xf) == 0xD and o >= 0xC0


def safe(ea, n=2):
    return 0x1000 <= ea and ea + n <= 0x7D00


def emit_test(t, r, stim=False):
    """Returns a Blk or None (test skipped)."""
    b = Blk()
    regs = dict(X=0x3100 + r.randrange(-0x80, 0x80), Y=0x3200 + r.randrange(-0x80, 0x80),
                U=0x3300 + r.randrange(-0x80, 0x80), S=STACK)
    D = r.randrange(0x10000) if r.random() < 0.5 else r.randrange(0x1000, 0x7000)
    cc = r.randrange(256)
    op, k = t['op'], t['k']
    kind, _, eff = classify(op)
    if k == 'plain' and 0x40 <= op[-1] < 0x60 and r.random() < 0.5:
        D = r.choice((0x0000, 0x8080, 0x7F7F, 0x0101, 0xFFFF, 0x00FF, 0xFF00, 0x8000, 0x0080))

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
        ex = op[-1] == 0x1E
        if (d in (4, 5) or (ex and s in (4, 5))) and not (s <= 5 and d <= 5):
            return None                                 # S or PC would get a non-16-bit value
        if {s, d} == {4, 5}:
            return None                                 # S would point into ROM
        if d == 4 or (ex and s == 4):
            D = r.randrange(0x1000, 0x7000)
        regs['D'] = D
        jumps = d == 5 or (ex and s == 5)
        header()
        if jumps:
            other = CODE[s if d == 5 else d]
        if jumps and other != 'PC':
            b(*LD16[other]).w('next')
            if other == 'D':
                d_and_cc(load_d=False)
            else:
                d_and_cc()
        else:
            d_and_cc()
        b(*op, (s << 4) | d).label('next')
        dump()
        return b
    regs['D'] = D
    if k in ('bra', 'lbra', 'bsr', 'lbsr'):
        header(); d_and_cc()
        if k in ('bra', 'bsr'): b(*op, 0x00)
        else: b(*op, 0, 0)
        dump()
        return b
    if k == 'rts':
        header(); b(0x8E).w('next'); b(0x34, 0x10); d_and_cc()
        b(*op).label('next'); dump()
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
        b(*op).label('next'); dump()
        return b
    if k == 'cwai':
        # without the NMI stimulus only masks that let the HS IRQ in can wake it
        masks = (0xEF, 0xAF, 0xBF, 0xFF) if stim else (0xEF, 0xAF)
        header(); d_and_cc(); b(*op, r.choice(masks)); dump(); return b
    if k == 'reset3e':
        if eff[0] == 3:
            cc |= 0x80              # $113E -> FIRQ vector (RTI handler): E=1 makes RTI pull the full frame
        header(); d_and_cc(); b(*op); dump(); return b
    if k in ('sync', 'swi', 'plain'):
        header(); d_and_cc(); b(*op); dump(); return b
    if k == 'stimm':        # reads PC, writes X/U low byte to PC+1: run it from RAM so the store lands
        ea = r.randrange(0x3800, 0x6000)
        header()
        for i, v in enumerate(op + [r.randrange(256), r.randrange(256), 0x7E]):
            b(0x86, v, 0xB7).w(ea + i)
        b(0x8E).w('next'); b(0xBF).w(ea + len(op) + 3)  # ... JMP next
        b(*LD16['X']).w(regs['X'])
        d_and_cc()
        b(0x7E).w(ea).label('next'); dump(); return b
    if k == 'psh':
        m = t['m']
        header()
        if op[-1] in (0x35, 0x37):
            psh = 0x34 if op[-1] == 0x35 else 0x36
            if m & 0x80:
                b(0x8E).w('next'); b(psh, 0x10)
            if m & 0x7F:
                b(psh, m & 0x7F)
        d_and_cc()
        b(*op, m).label('next'); dump()
        return b
    if k == 'imm8':
        v = r.randrange(256)
        header(); d_and_cc(); b(*op, v); dump(); return b
    if k == 'imm16':
        v = r.randrange(0x1000, 0x7000) if is_lds(eff) else r.randrange(0x10000)
        header(); d_and_cc(); b(*op).w(v); dump(); return b

    # memory operand (k = 'mem' or 'jmp')
    mode = t['mode']
    jump = k == 'jmp'
    wr = stores([eff[1]])
    leas = eff == (0, 0x32)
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
        if jump and rr and rr.startswith('PC'):
            return None
        operand, ea, ptr, how = encode_indexed(r, rr, pb, regs, D)
        if operand is None:
            return None
        lea = eff[1] in (0x30, 0x31, 0x32, 0x33)
        if how == 'lea' and not (lea and not leas):
            return None                                 # indirect through ROM/RAM 0: no access
        if ptr is not None:
            if not safe(ptr):
                return None
            ea = r.randrange(0x4000, 0x6000)
            tramp = ea
        elif ea is None:                                # PCR, PC|$FF, $FFFF: reads only
            if wr or jump:
                return None
            tramp = None
        else:
            if not safe(ea, 3) or (rr == 'S' and (wr or jump) and ea >= STACK - 0x20):
                return None
            tramp = ea
        # LEA: ea need not be RAM, but keep S sane
        if leas and (ea is None or not safe(ea, 0x30)):
            return None
    lds = is_lds(eff)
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
    """-> (postbytes, ea, pointer_location or None, how).  ea None = not
    known to the generator (PCR, PC|$FF, $FFFF): reads only.  how 'lea' =
    indirect through ROM / RAM $0000: only for LEA (no access at ea)."""
    rc = REG16[rr[-1]] << 5 if rr and rr[-1] in REG16 else 0
    if pb in (0x8F, 0x9F):
        loc = r.randrange(0x5000, 0x5800)
        post = [pb | rc, loc >> 8, loc & 0xff]
        return (post, None, loc, '') if pb & 0x10 else (post, loc, None, '')
    if rr.startswith('PC'):
        if (pb & 0xf) == 0xC:
            off = r.randrange(-128, 128); post = [pb | rc, off & 0xff]
        else:
            off = r.randrange(-0x400, 0x400); post = [pb | rc, (off >> 8) & 0xff, off & 0xff]
        return post, None, None, ''   # indirect via ROM pointer: read-only tests
    base = regs[rr]
    if pb == 'off5':
        off = r.randrange(-16, 16)
        return [rc | (off & 0x1f)], (base + off) & 0xffff, None, ''
    m = pb & 0xf
    post = [pb | rc]
    if m in (0xA, 0xE):                             # ea = PC|$FF or $FFFF (ROM)
        return post, None, None, 'lea' if pb & 0x10 else ''
    if m == 0x0: ea = base
    elif m == 0x1: ea = base
    elif m == 0x2: ea = base - 1
    elif m == 0x3: ea = base - 2
    elif m == 0x4: ea = base
    elif m == 0x5: ea = base + sx8(D & 0xff)
    elif m in (0x6, 0x7): ea = base + sx8(D >> 8)
    elif m == 0x8:
        off = r.randrange(-128, 128); post.append(off & 0xff); ea = base + off
    elif m == 0x9:
        off = r.randrange(-0x800, 0x800); post += [(off >> 8) & 0xff, off & 0xff]; ea = base + off
    elif m == 0xB: ea = base + D
    ea &= 0xffff
    return post, (None if pb & 0x10 else ea), (ea if pb & 0x10 else None), ''


def build(tests, r, stim=False, hcf=None, listing=None):
    blocks = []
    for t in tests:
        blk = emit_test(t, r, stim)
        if blk is not None:
            blocks.append((blk, t))
    out = bytearray()
    init = Blk()
    init(0xB7, 0xFF, 0xDD)                         # SAM M=2 (32K/64K dynamic RAM map)
    init(*LD16['S']).w(STACK)
    init(0x86, 0x20, 0x1F, 0x8B)                   # DP = $20
    init(0x86, 0xFF, 0x97, 0x10, 0x86, 0x50, 0x97, 0x11)   # pass 1: AND $FF, OR $50
    init(0x86, 0x05, 0xB7, 0xFF, 0x01, 0xB6, 0xFF, 0x00)   # PIA0 CRA=$05 (HS IRQ); clear flag
    if hcf:
        init(0x1C, 0xAF, *hcf)                     # IRQ/FIRQ unmasked, then lock up
    code, _ = init.assemble(ORG)
    out += code
    loop = ORG + len(out)
    for blk, t in blocks:
        code, _ = blk.assemble(ORG + len(out))
        if listing is not None:
            listing.append(f"{ORG + len(out):04x} {t['k']:8} {' '.join(f'{x:02x}' for x in t['op'])} {t.get('force', '')}")
        out += code
    tail = Blk()
    tail(0x86, 0x20, 0x1F, 0x8B, 0x96, 0x11)       # A = pass OR mask
    tail(0x81, 0x50, 0x26, 0x0B)                   # pass 1 -> pass 2: AND $EF, OR $40
    tail(0x86, 0xEF, 0x97, 0x10, 0x86, 0x40, 0x97, 0x11, 0x7E).w(loop)
    tail(0x81, 0x40, 0x26, 0x0B)                   # pass 2 -> pass 3: AND $AF, OR $00
    tail(0x86, 0xAF, 0x97, 0x10, 0x86, 0x00, 0x97, 0x11, 0x7E).w(loop)
    tail.label('done')(0x1A, 0x50, 0x20, 0xFE)
    tail.label('irq')(0xB6, 0xFF, 0x00, 0x3B)
    tail.label('rti')(0x3B)
    # Reset vector: cold start (S = 0 at power-on) or the $3E "reset" (S in RAM)
    tail.label('reset')(0x11, 0x8C, 0x10, 0x00, 0x24, 0x03, 0x7E).w(ORG)
    tail.label('pull')(0x35, 0xFF)                 # $3E/$103E push all regs without setting E
    code, lab = tail.assemble(ORG + len(out))
    out += code
    if len(out) > 0x3FF0:
        raise SystemExit(f"ROM overflow: {len(out)} bytes; use more --parts")
    rom = out + bytearray([0x12] * (0x3FF0 - len(out)))
    for v in (0, lab['rti'], lab['pull'], lab['rti'], lab['irq'], lab['rti'], lab['rti'], lab['reset']):
        rom += bytes([v >> 8, v & 0xff])
    return rom, len(out), len(blocks), lab


def stimulus(r, ticks):
    """Random scripted lines: {name: "A-B,..."} (tools/xroar-ref patch 0003).
    Per line: (gap range, width range, P(short gap), P(long width)); short NMI
    gaps put NMI edges inside NMI/IRQ/FIRQ stacking, long HALTs overlap them."""
    spec = dict(nmi=((1500, 7000), (1, 1500), 0.3, 0), firq=((2000, 9000), (8, 400), 0.1, 0),
                halt=((3000, 12000), (1, 600), 0.1, 0.15), irq=((6000, 20000), (8, 300), 0, 0))
    out = {}
    for name, ((g0, g1), (w0, w1), pshort, plong) in spec.items():
        iv, t = [], r.randrange(20000, 60000)
        while t < ticks:
            w = r.randint(2000, 8000) if r.random() < plong else r.randint(w0, w1)
            iv.append(f"{t}-{t + w}")
            t += w + (r.randint(8, 400) if r.random() < pshort else r.randint(g0, g1))
        out[name] = ','.join(iv)
    return out


# NMI arming ROMs (--arm K): XRoar arms NMI only when particular instructions
# write S (never at reset), so an NMI edge before that stays pending.  Each
# ROM runs one candidate instruction with NMI already asserted: (setup, insn).
# 'N' in a byte list = the address after the instruction.
ARM_CASES = [
    ([], [0x10, 0xCE, 0x70, 0x00]),                                        # LDS #
    ([0x8E, 0x70, 0x00, 0xBF, 0x00, 0x20], [0x10, 0xDE, 0x20]),            # LDS <
    ([0x10, 0x8E, 0x70, 0x00, 0x10, 0xBF, 0x00, 0x40, 0x8E, 0x00, 0x40], [0x10, 0xEE, 0x84]),   # LDS ,X
    ([0x10, 0x8E, 0x70, 0x00, 0x10, 0xBF, 0x00, 0x40], [0x10, 0xFE, 0x00, 0x40]),               # LDS >
    ([0x8E, 0x70, 0x00], [0x1F, 0x14]),                                    # TFR X,S
    ([0x8E, 0x70, 0x00], [0x1E, 0x14]),                                    # EXG X,S
    ([0x8E, 0x70, 0x00], [0x1E, 0x41]),                                    # EXG S,X
    ([0x8E, 0x70, 0x00], [0x32, 0x84]),                                    # LEAS ,X
    ([], [0x32, 0xE0]),                                                    # LEAS ,S+
    ([], [0x34, 0x00]),                                                    # PSHS #0
    ([], [0x34, 0x02]),                                                    # PSHS A
    ([], [0x35, 0x02]),                                                    # PULS A
    ([0x10, 0x8E, 0x70, 0x00, 0x10, 0xBF, 0x00, 0x40, 0xCE, 0x00, 0x40], [0x37, 0x40]),         # PULU S
    ([0xCE, 0x00, 0x40], [0x37, 0x02]),                                    # PULU A (no)
    ([0x86, 0x00, 0xB7, 0x00, 0x00, 0x8E, 'N', 0xBF, 0x00, 0x01], [0x3B]), # RTI (E=0)
    ([], [0xA6, 0xE0]),                                                    # LDA ,S+
    ([], [0xA6, 0xE4]),                                                    # LDA ,S (no)
    ([0x8E, 'N', 0xBF, 0x00, 0x00], [0x6E, 0xF1]),                         # JMP [,S++]
    ([], [0x6E, 0xE1]),                                                    # JMP ,S++ (to RAM 0: BRA *)
    ([], [0x10, 0xFF, 0x00, 0x40]),                                        # STS > (no)
    ([0xCE, 0x70, 0x00], [0x36, 0x40]),                                    # PSHU S (no)
    ([], [0xBD, 'N']),                                                     # JSR > (no)
    ([], [0xAE, 0xE1]),                                                    # LDX ,S++
    ([], [0x1F, 0x41]),                                                    # TFR S,X (no)
    ([], [0x30, 0xE1]),                                                    # LEAX ,S++
    ([], [0x10, 0x30, 0xE3]),                                              # $10 LEAX ,--S
    ([0x8E, 0x70, 0x00], [0x10, 0x1F, 0x14]),                              # $10 TFR X,S
]


def build_sync(k):
    """SYNC loop (k=0: I,F masked, SYNC just resumes; k=1: unmasked, the line
    is taken); woken by the scripted lines of sync_stimulus()."""
    b = Blk()
    b(0xB7, 0xFF, 0xDD, 0x10, 0xCE).w(STACK)              # SAM M=2; LDS
    b(0x1A, 0x50) if k == 0 else b(0x1C, 0xAF)
    b.label('loop')(0x13, 0x12, 0x4C, 0x5A, 0x12, 0x20)  # SYNC NOP INCA DECB NOP BRA loop
    b.items.append(0xF8)
    b.label('rti')(0x3B)
    code, lab = b.assemble(ORG)
    rom = code + bytearray([0x12] * (0x3FF0 - len(code)))
    for v in (0, lab['rti'], lab['rti'], lab['rti'], lab['rti'], lab['rti'], lab['rti'], ORG):
        rom += bytes([v >> 8, v & 0xff])
    return rom, lab


def sync_stimulus(r, ticks):
    """A wake-up (IRQ, FIRQ or NMI pulse) every 3000 ticks, with a HALT pulse
    swept from 400 ticks before to 500 after it (HALT during the wait, at
    the exit, after it)."""
    out = dict(irq=[], firq=[], nmi=[], halt=[])
    t, i = 30000, 0
    while t < ticks:
        out[('irq', 'firq', 'nmi')[i % 3]].append(f"{t}-{t + r.randint(4, 40)}")
        h = t - 400 + (i * 7) % 900
        out['halt'].append(f"{h}-{h + r.randint(1, 250)}")
        t += 3000
        i += 1
    return {k: ','.join(v) for k, v in out.items()}


def build_arm(k):
    """Cold start without LDS; NMI handler: LDS #STACK; BRA *."""
    setup, insn = ARM_CASES[k]
    b = Blk()
    b(0xB7, 0xFF, 0xDD, 0x86, 0x20, 0x1F, 0x8B, 0x86, 0x00, 0x1F, 0x8B)   # SAM M=2; DP = 0 (DP write, not S)
    b(0x86, 0x20, 0xB7, 0x00, 0x00)                                        # RAM $0000 = BRA * (for JMP ,S++)
    b(0x86, 0xFE, 0xB7, 0x00, 0x01)
    for x in setup:
        b.w('next') if x == 'N' else b(x)
    b(*[0x12] * 6)
    for x in insn:
        b.w('next') if x == 'N' else b(x)
    b.label('next')(0x12, 0x12, 0x12, 0x8E, 0x12, 0x34, 0x12)              # NOPs and an LDX #
    b.label('done')(0x20, 0xFE)
    b.label('nmi')(0x10, 0xCE).w(STACK)(0x20, 0xFE)
    code, lab = b.assemble(ORG)
    rom = code + bytearray([0x12] * (0x3FF0 - len(code)))
    for v in (0, lab['done'], lab['done'], lab['done'], lab['done'], lab['done'], lab['nmi'], ORG):
        rom += bytes([v >> 8, v & 0xff])
    return rom, lab


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('out')
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--part', type=int, default=0)
    ap.add_argument('--parts', type=int, default=1)
    ap.add_argument('--stim', help='also write a random IRQ/FIRQ/NMI/HALT schedule to this file')
    ap.add_argument('--stim-ticks', type=int, default=3000000)
    ap.add_argument('--hcf', help='HCF ROM: init, then these opcode bytes (hex, comma separated)')
    ap.add_argument('--list', help='write test start addresses and instruction bytes to this file')
    ap.add_argument('--arm', type=int, help=f'NMI arming ROM 0..{len(ARM_CASES) - 1}')
    ap.add_argument('--sync', type=int, help='SYNC/HALT ROM: 0 masked, 1 unmasked (with --stim)')
    a = ap.parse_args()
    r = random.Random(a.seed * 1000 + a.part)
    stim = a.stim is not None
    if a.sync is not None:
        rom, lab = build_sync(a.sync)
        open(a.out, 'wb').write(rom)
        if a.stim:
            with open(a.stim, 'w') as f:
                for name, v in sync_stimulus(random.Random(a.seed * 1000 + a.sync), a.stim_ticks).items():
                    f.write(f"{name} {v}\n")
        print(f"{a.out}: SYNC/HALT ROM {a.sync}")
        return
    if a.arm is not None:
        rom, lab = build_arm(a.arm)
        open(a.out, 'wb').write(rom)
        print(f"{a.out}: NMI arming case {a.arm}: {' '.join(f'{x:02x}' if isinstance(x, int) else x for x in ARM_CASES[a.arm][1])}")
        return
    if a.hcf:
        rom, used, n, lab = build([], r, hcf=[int(x, 16) for x in a.hcf.split(',')])
    else:
        tests = gen_tests(stim)[a.part::a.parts]
        listing = []
        rom, used, n, lab = build(tests, r, stim, listing=listing)
        if a.list:
            open(a.list, 'w').write('\n'.join(listing) + '\n')
    open(a.out, 'wb').write(rom)
    if stim:
        with open(a.stim, 'w') as f:
            for name, v in stimulus(random.Random(a.seed * 1000 + a.part + 500), a.stim_ticks).items():
                f.write(f"{name} {v}\n")
    print(f"{a.out}: {n} tests, {used} bytes, end loop at ${lab['done'] + 2:04x}")


if __name__ == '__main__':
    main()
