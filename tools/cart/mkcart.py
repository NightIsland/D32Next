#!/usr/bin/env python3
"""Build the D32Next test cartridge ROMs (16 KiB images for $C000-$FFFF).

usage: mkcart.py auto OUT.rom     autostart cart (run by BASIC's CART FIRQ)
       mkcart.py exec OUT.rom     plain cart, started with EXEC 49152
       mkcart.py midrow OUT.rom   plain cart (EXEC 49152): VDG text-row write test

auto: own stack, FIRQ RAM vector ($010F) -> own handler; clears the text
      screen, prints a title and a row of semigraphics blocks; an S=3 write
      (cart ROM area) and an S=6 read ($FF40, no device); enables the PIA1
      CB1 (CART) FIRQ and counts FIRQs at $0420; then loops on PIA0 CB1 (FS)
      polling: frame counter at $0421, keyboard matrix (8 column strobes,
      PIA0 PA) shown raw at $0440-$0447, and the code of the first pressed
      key (row*8+col, $3F if none) as a hex digit pair at $044A.
exec: prints a message at $0500, does the same S=3/S=6 accesses, returns
      to BASIC with RTS.
midrow: (M5g) interrupts masked; every frame: wait for FS (PIA0 CB1 flag),
      count HS falls (PIA0 CA1 flag) into text row 5, then write two screen
      bytes of that row (columns 31 and 26) early in a scanline, before the
      VDG fetches them, so that the row's upper scanlines show the old bytes
      and the lower ones the new; a few scanlines later, still in row 5,
      write them again; loops forever.  A write into a text row between its
      scanlines: the VDG re-reads the row's bytes on every scanline.

The assembler is a minimal two-pass 6809 assembler for the instructions
these programs use (ext/imm/a few indexed modes, 8-bit branches).
"""
import sys

# mnemonic -> {mode: opcode bytes}; imm size: 2 for the 16-bit loads/compares
OPS = {
    'LDA': {'imm': [0x86], 'ext': [0xB6], 'idx': [0xA6]},
    'LDB': {'imm': [0xC6], 'ext': [0xF6], 'idx': [0xE6]},
    'LDD': {'imm': [0xCC], 'ext': [0xFC]},
    'LDX': {'imm': [0x8E], 'ext': [0xBE]},
    'LDU': {'imm': [0xCE]},
    'LDS': {'imm': [0x10, 0xCE]},
    'STA': {'ext': [0xB7], 'idx': [0xA7]},
    'STB': {'ext': [0xF7], 'idx': [0xE7]},
    'STD': {'ext': [0xFD], 'idx': [0xED]},
    'STX': {'ext': [0xBF]},
    'CMPA': {'imm': [0x81]}, 'CMPB': {'imm': [0xC1]}, 'CMPX': {'imm': [0x8C]},
    'ANDA': {'imm': [0x84]}, 'ADDA': {'imm': [0x8B]}, 'ORA': {'imm': [0x8A]},
    'ADDB': {'imm': [0xCB], 'ext': [0xFB]},
    'INC': {'ext': [0x7C]}, 'TST': {'ext': [0x7D]}, 'CLR': {'ext': [0x7F]},
    'JMP': {'ext': [0x7E]}, 'JSR': {'ext': [0xBD]},
    'ANDCC': {'imm': [0x1C]}, 'ORCC': {'imm': [0x1A]},
    'RTS': {'inh': [0x39]}, 'RTI': {'inh': [0x3B]},
    'COMA': {'inh': [0x43]}, 'LSRA': {'inh': [0x44]}, 'INCB': {'inh': [0x5C]},
    'LSLB': {'inh': [0x58]}, 'DECB': {'inh': [0x5A]},
    'BRA': {'rel': [0x20]}, 'BNE': {'rel': [0x26]}, 'BEQ': {'rel': [0x27]},
    'BPL': {'rel': [0x2A]}, 'BMI': {'rel': [0x2B]}, 'BCS': {'rel': [0x25]},
    'BLO': {'rel': [0x25]}, 'BHS': {'rel': [0x24]},
}
IMM16 = {'LDD', 'LDX', 'LDU', 'LDS', 'CMPX'}
IDX = {',X+': 0x80, ',X++': 0x81, ',X': 0x84, ',U+': 0xC0, ',U': 0xC4}
TFR_REG = {'D': 0, 'X': 1, 'Y': 2, 'U': 3, 'S': 4, 'PC': 5, 'A': 8, 'B': 9, 'CC': 10, 'DP': 11}


def assemble(src, org):
    labels = {}
    for pas in (0, 1):
        pc, out = org, bytearray()
        for raw in src.splitlines():
            line = raw.split(';')[0].rstrip()
            if not line.strip():
                continue
            if not line[0].isspace():
                lab, _, line = line.partition(' ')
                labels[lab.rstrip(':')] = pc
            f = line.split(None, 1)
            if not f:
                continue
            mn, arg = f[0].upper(), (f[1].strip() if len(f) > 1 else '')

            def val(e):
                if e.startswith("'"):
                    return ord(e[1])
                if e.startswith('$'):
                    return int(e[1:], 16)
                if e[0].isdigit():
                    return int(e)
                return labels.get(e, 0) if pas == 0 else labels[e]
            if mn == 'FCB':
                b = [val(x.strip()) & 0xFF for x in arg.split(',')]
            elif mn == 'FCC':
                b = list(arg.strip('"').encode())
            elif mn == 'TFR':
                r = [TFR_REG[x.strip().upper()] for x in arg.split(',')]
                b = [0x1F, r[0] << 4 | r[1]]
            else:
                ops = OPS[mn]
                if 'inh' in ops:
                    b = ops['inh'][:]
                elif 'rel' in ops:
                    d = val(arg) - (pc + 2)
                    if pas and not -128 <= d < 128:
                        sys.exit('branch out of range: ' + raw)
                    b = ops['rel'] + [d & 0xFF]
                elif arg.startswith('#'):
                    v = val(arg[1:])
                    b = ops['imm'] + ([v >> 8 & 0xFF, v & 0xFF] if mn in IMM16 else [v & 0xFF])
                elif arg.upper() in IDX:
                    b = ops['idx'] + [IDX[arg.upper()]]
                else:
                    v = val(arg)
                    b = ops['ext'] + [v >> 8 & 0xFF, v & 0xFF]
            out += bytes(b)
            pc += len(b)
    return bytes(out)


AUTO = r"""
start   LDS  #$7F00
        LDA  #$7E           ; FIRQ RAM vector: JMP firq
        STA  $010F
        LDX  #firq
        STX  $0110
        LDX  #$0400         ; clear the text screen
        LDD  #$6060
clr     STD  ,X++
        CMPX #$0600
        BNE  clr
        LDX  #title
        LDU  #$0400
cpy     LDA  ,X+
        BEQ  blocks
        STA  ,U+
        BRA  cpy
blocks  LDX  #$04E0         ; semigraphics: 32 cells, colours/patterns $80-$FF
        LDA  #$80
blk     STA  ,X+
        ADDA #$45
        ORA  #$80
        CMPX #$0500
        BNE  blk
        STA  $C123          ; S=3 write (unexpanded D32: ROM byte on the bus)
        LDA  $FF40          ; S=6 read (ROM cart: bus unchanged)
        STA  $0430
        CLR  $0420
        CLR  $0421
        LDA  $FF22          ; clear the PIA1 CB1 (CART) flag
        LDA  #$37           ; CB1 rising edge, FIRQ on, PB data
        STA  $FF23
        ANDCC #$BF          ; unmask FIRQ (IRQ stays masked)
loop    TST  $FF03          ; wait for FS (PIA0 CB1 flag)
        BPL  loop
        LDA  $FF02          ; clear it
        INC  $0421
        LDX  #$0440         ; keyboard: column strobes, raw PA rows on screen
        LDB  #$FE
scan    STB  $FF02
        LDA  $FF00
        STA  ,X+
        LSLB
        INCB
        CMPB #$FF
        BNE  scan
        LDX  #$0440         ; first pressed key: code = row*8 + col
        LDB  #0
find    LDA  ,X+
        ORA  #$80           ; PA7 = joystick comparator, not a key
        COMA                ; A: bit r set = (row r, this col) pressed
        BNE  found
        INCB
        CMPB #8
        BNE  find
        LDA  #$3F           ; none
        BRA  hex
found   STB  $7F10          ; col
        LDB  #0
row     LSRA
        BCS  rowok
        ADDB #8
        BRA  row
rowok   ADDB $7F10
        TFR  B,A
hex     STA  $044F          ; raw code (shown as a character too)
        TFR  A,B
        LSRA
        LSRA
        LSRA
        LSRA
        JSR  digit
        STA  $044A
        TFR  B,A
        ANDA #$0F
        JSR  digit
        STA  $044B
        JMP  loop
digit   CMPA #10
        BLO  dec
        ADDA #$37           ; 10..15 -> "A".."F" ($41..$46)
        RTS
dec     ADDA #$70           ; '0'..'9' are $70..$79 (green on black)
        RTS
firq    TST  $FF22          ; clear the CART flag (RTI restores CC)
        INC  $0420
        RTI
title   FCC  "D32NEXT CART TEST"
        FCB  0
"""

EXEC = r"""
start   LDX  #msg
        LDU  #$0500
cpy     LDA  ,X+
        BEQ  done
        STA  ,U+
        BRA  cpy
done    STA  $C123          ; S=3 write
        LDA  $FF40          ; S=6 read
        STA  $0520
        RTS
msg     FCC  "EXEC CART OK"
        FCB  0
"""

MIDROW = r"""
start   ORCC #$50           ; no interrupts
        LDX  #$04BF         ; row 5, column 31
        LDU  #$04BA         ; row 5, column 26
loop    LDA  $FF02          ; clear the FS flag
wfs     LDA  $FF03
        BPL  wfs
        LDA  $FF00          ; clear the HS flag
        LDB  #184
whs     LDA  $FF01
        BPL  whs
        LDA  $FF00
        DECB
        BNE  whs
        LDA  #$8F           ; semigraphics 4, all four elements, colour 0
        STA  ,X
        LDA  #$41           ; "A"
        STA  ,U
        LDB  #5
whs2    LDA  $FF01
        BPL  whs2
        LDA  $FF00
        DECB
        BNE  whs2
        LDA  #$BF           ; semigraphics 4, colour 3
        STA  ,X
        LDA  #$5A           ; "Z"
        STA  ,U
        BRA  loop
"""


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in ('auto', 'exec', 'midrow'):
        sys.exit(__doc__)
    code = assemble({'auto': AUTO, 'exec': EXEC, 'midrow': MIDROW}[sys.argv[1]], 0xC000)
    rom = bytearray([0xFF] * 0x4000)
    rom[:len(code)] = code
    open(sys.argv[2], 'wb').write(rom)


if __name__ == '__main__':
    main()
