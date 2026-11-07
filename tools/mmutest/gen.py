#!/usr/bin/env python3
"""MMU test ROMs for D32Next M9.2 (dragon_core mmu: MOOH semantics).

usage: gen.py OUT.rom CART.rom [--noirq]       full register/mapping test
       gen.py OUT.rom CART.rom --walk IDP      2 MB block walk (IDP 3f: MOOH,
                                               38: iMMUnity identity pages)

OUT.rom replaces BASIC (Dragon 64: both ROMs, 16K at $8000); CART.rom is the
16K cartridge image (an 8K pattern twice: XRoar's MOOH flash bank 0 and the
core's cartridge port alike).  Run on the RTL (tb --mmu N --cart CART) and on
XRoar (run.sh --mmu mooh|mooh8|immunity --cart CART) and compare
(sim/system: make mmu).

Full test (machine dragon64, 32K mode, SAM F = $0400):
  1  page registers: write 16 values, read back ($FF90/$FF91 reads: open bus)
  2  MMU on: blocks 0-255 through segment 1 ($2000/$3FFF, B and ~B), read back
     (512K: the 6-bit registers alias blocks n and n + 64)
  3  segment 7 is external even as $3F; segment 6 as $3F is the cartridge, as
     a block external; vectors without CRM from ROM; segment 0 -> block, the
     text screen gets the shadow writes
  4  CRM: constant page $FE00 independent of segment 7, IRQ vector from
     $FEF8 (FS IRQ x3; --noirq: skipped, for the turbo comparison)
  5  task 1 from code in the constant page: segments 0, 3, 4, 5 external
  6  MMU off: the motherboard shadow, cartridge, ROM vectors; registers again
  then MMU, CRM and task 1 (code segments $3F) left on; after a soft reset (tick > the end of part 1)
  the reset entry reads the registers ($3F) and the map (off) again.
Walk test: segment 0 shows the read-back of 248 blocks (not $38-$3F) as 2
bytes each on the text screen; frames = the results, so XRoar's iMMUnity
(-ram 2048, IDP 38) and the core's 8-bit MOOH (IDP 3f) must give the same
frames (their bus traces differ: identity pages and SRAM cycles).
"""
import argparse

ORG = 0x8000


class Asm:
    """Bytes with labels: ('W', l) 16-bit address, ('R', l) 8-bit branch
    offset, ('L', l) defines l here."""
    def __init__(self):
        self.it = []
    def __call__(self, *xs):
        for x in xs:
            if isinstance(x, str):
                self.it.append(('L', x))
            elif isinstance(x, tuple):
                self.it.append(x)
            else:
                self.it.append(x & 0xff)
        return self
    def assemble(self, org):
        lab, pc = {}, org
        for x in self.it:
            if isinstance(x, tuple):
                if x[0] == 'L': lab[x[1]] = pc
                else: pc += 2 if x[0] == 'W' else 1
            else:
                pc += 1
        out, pc = bytearray(), org
        for x in self.it:
            if isinstance(x, tuple):
                if x[0] == 'W':
                    out += bytes([lab[x[1]] >> 8, lab[x[1]] & 0xff]); pc += 2
                elif x[0] == 'R':
                    d = lab[x[1]] - (pc + 1)
                    assert -128 <= d < 128, x
                    out.append(d & 0xff); pc += 1
            else:
                out.append(x); pc += 1
        return out, lab


def W(v): return [v >> 8, v & 0xff]
def lda(v): return [0x86, v]
def ldb(v): return [0xC6, v]
def sta(a): return [0xB7, *W(a)]
def stb(a): return [0xF7, *W(a)]
def lda_(a): return [0xB6, *W(a)]
def ldd_(a): return [0xFC, *W(a)]
def ldx(v): return [0x8E, *W(v)]
def cmpx(v): return [0x8C, *W(v)]
def reads(*a): return [b for x in a for b in lda_(x)]
BNE, BEQ, BRA = 0x26, 0x27, 0x20


def full(a, irq):
    a(0x1A, 0x50, 0x10, 0xCE, *W(0x7E00))           # ORCC #$50, LDS #$7E00
    a(*sta(0xFFC9), *sta(0xFFDD))                  # SAM F1: display at $0400; M=2 (64K)
    a(*lda_(0x7000), 0x81, 0x5A, BNE, 3, 0x7E, ('W', 'part2'))   # JMP part2 if set
    # 1 page registers
    a(*ldx(0xFFA0), *lda(0xA5), 'r1', 0xA7, 0x80, 0x8B, 0x37, *cmpx(0xFFB0), BNE, ('R', 'r1'))
    a(*ldx(0xFFA0), 'r2', 0xA6, 0x80, *cmpx(0xFFB0), BNE, ('R', 'r2'))
    a(*reads(0xFF90, 0xFF91))
    a(*ldx(0xFFA0), *lda(0x3F), 'r3', 0xA7, 0x80, *cmpx(0xFFB0), BNE, ('R', 'r3'))
    # 2 block walk through segment 1
    a(*lda(0x40), *sta(0xFF90), 0x5F)               # MMU on; CLRB
    a('w1', *stb(0xFFA1), *stb(0x2000), 0x53, *stb(0x3FFF), 0x53, 0x5C, BNE, ('R', 'w1'))
    a('w2', *stb(0xFFA1), *lda_(0x2000), *lda_(0x3FFF), 0x5C, BNE, ('R', 'w2'))
    a(*ldb(0x3F), *stb(0xFFA1), *reads(0x2000, 0x3FFF))
    # 3 segments 7, 6, 0; vectors without CRM
    a(*lda(0x10), *sta(0xFFA7), *reads(0xE000))
    a(*lda(0x3F), *sta(0xFFA7), *lda(0x77), *sta(0xE000), *sta(0xFEFF), *reads(0xE000, 0xFEFF))
    a(*reads(0xC000, 0xDFFF), *lda(0x11), *sta(0xFFA6), *reads(0xC000), *lda(0x99), *sta(0xDFFF))
    a(*reads(0xDFFF), *lda(0x3F), *sta(0xFFA6), *reads(0xDFFF, 0xFFF8, 0xFFFE, 0xFF00, 0x8000))
    a(*lda(0x20), *sta(0xFFA0), *lda(0x0D), *sta(0x0400), *sta(0x0401), *reads(0x0400, 0x0000, 0x1FFF))
    a(*lda(0x3F), *sta(0xFFA0), *reads(0x0400, 0x0401))
    # 4 CRM, constant page, IRQ vector
    a(*lda(0x48), *sta(0xFF90), 0xCC, *W(0x1234), 0xFD, *W(0xFE00), *ldd_(0xFE00))
    a(0x8E, ('W', 'irq'), 0xBF, *W(0xFEF8), 0x7F, *W(0xFE80))   # LDX #irq, STX $FEF8, CLR $FE80
    a(0xCC, *W(0x5678), 0xFD, *W(0xFEFE))
    a(*lda(0x12), *sta(0xFFA7), *ldd_(0xFE00), *reads(0xE000, 0xFE01, 0xFFF8, 0xFFF9, 0xFFFE, 0xFEFF - 0xFF))
    a(*lda(0x3F), *sta(0xFFA7), *reads(0xFE00, 0xFEFE, 0xFFFF))
    if irq:
        a(*lda_(0xFF02), *lda(0x05), *sta(0xFF03), 0x1C, 0xEF)    # PIA0 CRB: FS IRQ; ANDCC #$EF
        a('wi', *lda_(0xFE80), 0x81, 0x03, BNE, ('R', 'wi'))
        a(0x1A, 0x50, *lda(0x04), *sta(0xFF03))
    # 5 task 1 from the constant page
    a(*ldx(0xFFA8), *lda(0x30), 'r4', 0xA7, 0x80, 0x4C, *cmpx(0xFFB0), BNE, ('R', 'r4'))
    a(*ldx(0xFE10), 0x10, 0x8E, ('W', 't1'), 'cp', 0xA6, 0xA0, 0xA7, 0x80, 0x10, 0x8C, ('W', 't1e'), BNE, ('R', 'cp'))
    a(0xBD, *W(0xFE10), *reads(0x8000, 0x7FFF, 0x0000, 0xBFFF))
    # 6 MMU off
    a(0x7F, *W(0xFF90), *reads(0x2000, 0x3FFF, 0xE000, 0xFE00, 0xFFF8, 0x7FFF, 0xC000))
    a(*ldx(0xFFA0), 'r5', 0xA6, 0x80, *cmpx(0xFFB0), BNE, ('R', 'r5'))
    a(*lda(0x5A), *sta(0x7000), *lda(0x3F), *sta(0xFFAC), *sta(0xFFAD), *lda(0x48), *sta(0xFF90), *lda(0x01), *sta(0xFF91), *lda(0x05), *sta(0xFFA1))
    a('done', BRA, ('R', 'done'))
    # after the soft reset
    a('part2', 0x7F, *W(0x7000), *ldx(0xFFA0), 'r6', 0xA6, 0x80, *cmpx(0xFFB0), BNE, ('R', 'r6'))
    a(*reads(0xE000, 0x2000, 0xFFFE), 'end', BRA, ('R', 'end'))
    a('irq', *lda_(0xFF02), 0x7C, *W(0xFE80), 0x3B)          # LDA $FF02, INC $FE80, RTI
    # the task 1 routine (copied to $FE10): STA $FF91 = 1, then segments 0/3/4/5
    a('t1', *lda(0x01), *sta(0xFF91), *lda(0xC3), *sta(0x8000), *sta(0xBFFF), *sta(0x7FFF), *sta(0x0000))
    a(*reads(0x8000, 0xBFFF, 0x2000, 0x7FFF, 0x0000, 0xFF00), 0x7F, *W(0xFF91), 0x39, 't1e')


def walk(a, idp):
    a(0x1A, 0x50, *sta(0xFFC9), *sta(0xFFDD))      # ORCC #$50; SAM F1: display at $0400, M=2
    a(*ldx(0x0400), 0xCC, 0x60, 0x60, 'cl', 0xED, 0x81, *cmpx(0x0600), BNE, ('R', 'cl'))   # clear the screen
    a(*ldx(0xFFA0))                                 # identity pages, segment 1 walks
    for s in range(8):
        a(*lda(0x3F if idp == 0x3F or s == 7 else idp + s), 0xA7, 0x80)
    a(*lda(0xC0), *sta(0xFF90), 0x5F)               # MMU on (iMMUnity: CoCo vectors); CLRB
    a('w1', 0xC1, 0x38, BNE, ('R', 'w1a'), 0xCB, 0x08)   # skip $38-$3F
    a('w1a', *stb(0xFFA1), *stb(0x2000), 0x53, *stb(0x3FFF), 0x53, 0x5C, BNE, ('R', 'w1'))
    a(*ldx(0x0400), 0x5F)
    a('w2', 0xC1, 0x38, BNE, ('R', 'w2a'), 0xCB, 0x08)
    a('w2a', *stb(0xFFA1), *lda_(0x3FFF), 0xA7, 0x80, *lda_(0x2000), 0xA7, 0x80, 0x5C, BNE, ('R', 'w2'))
    a('end', BRA, ('R', 'end'))


p = argparse.ArgumentParser()
p.add_argument('out'); p.add_argument('cart')
p.add_argument('--noirq', action='store_true')
p.add_argument('--walk', type=lambda s: int(s, 16))
o = p.parse_args()
a = Asm()
a('reset')
if o.walk is None: full(a, not o.noirq)
else: walk(a, o.walk)
a('rti', 0x3B)
code, lab = a.assemble(ORG)
assert len(code) <= 0x3FF0, len(code)
rom = code + bytes([0x12] * (0x3FF0 - len(code)))
for v in ('rti', 'rti', 'rti', 'rti', 'irq' if 'irq' in lab else 'rti', 'rti', 'rti', 'reset'):
    rom += bytes(W(lab[v]))
open(o.out, 'wb').write(rom)
cart = bytes((i * 7 + (i >> 8)) & 0xff for i in range(8192))
open(o.cart, 'wb').write(cart + cart)
