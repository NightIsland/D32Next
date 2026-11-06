#!/usr/bin/env python3
"""Opcode tables for fw/dis6809.c from XRoar's mc6809_trace.c (GPLv3).

usage: distab.py XROAR_SRC/src/mc6809/mc6809_trace.c > table.c

Writes the C arrays between the "generated" markers of fw/dis6809.c:
dis_names (NUL-separated name pool) and dis_op[768] = page * 256 + opcode ->
[7:0] name index (255 = none, printed "*"), [11:8] type (XRoar's enum),
[12] the XRoar name ends in '*' (undocumented).
"""
import re, sys

TYPES = ['ILLEGAL', 'INHERENT', 'WORD_IMMEDIATE', 'IMMEDIATE', 'EXTENDED', 'DIRECT',
         'INDEXED', 'RELATIVE', 'LONG_RELATIVE', 'STACKS', 'STACKU', 'REGISTER']
src = open(sys.argv[1]).read()
blk = src[src.index('instructions[3][256] = {'):src.index('// Indexed addressing modes')]
ents = re.findall(r'\{ *(NULL|"[^"]*") *, *([A-Z_]+) *\}', blk)
assert len(ents) == 768
names, ops = [], []
for n, t in ents:
    star = 0
    if n == 'NULL':
        idx = 255
    else:
        n = n.strip('"')
        if n.endswith('*'):
            n, star = n[:-1], 1
        if n not in names:
            names.append(n)
        idx = names.index(n)
    ops.append(star << 12 | TYPES.index(t) << 8 | idx)
assert len(names) < 255
pool = '\\0'.join(names)
print('static const char dis_names[] =')
for i in range(0, len(names), 12):
    print('    "' + '\\0'.join(names[i:i + 12]) + ('\\0"' if i + 12 < len(names) else '"') + (';' if i + 12 >= len(names) else ''))
print('static const uint16_t dis_op[768] = {')
for i in range(0, 768, 12):
    print('    ' + ', '.join('0x%04x' % v for v in ops[i:i + 12]) + ',')
print('};')
