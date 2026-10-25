#!/usr/bin/env python3
"""Regenerate the font ROM initialisers in rtl/vdg6847.v from XRoar's
font-6847.c / font-6847t1.c (between the BEGIN/END FONT markers).
Usage: mkfont.py <xroar src/mc6847 dir> <rtl/vdg6847.v>"""
import re, sys
d, vfile = sys.argv[1], sys.argv[2]
def vals(f):
    return [int(x, 16) for x in re.findall(r'0x([0-9a-f]{2})', open(f'{d}/{f}').read())]
f = vals('font-6847.c')
assert len(f) == 768 and all((v & ~0x3e) == 0 for v in f)
t = vals('font-6847t1.c')
assert len(t) == 1536
def block(name, v, fmt, ind):
    return ''.join(ind + ' '.join(f'{name}[{i+j}]={fmt(v[i+j])};' for j in range(12)) + '\n'
                   for i in range(0, len(v), 12))
src = open(vfile).read()
def splice(src, tag, body):
    pat = re.compile(r'(// BEGIN %s[^\n]*\n).*?(\s*// END %s)' % (tag, tag), re.S)
    assert pat.search(src), tag
    return pat.sub(lambda m: m.group(1) + body.rstrip('\n') + m.group(2), src)
src = splice(src, 'FONT', block('font', f, lambda x: "5'h%02x" % (x >> 1), '        '))
src = splice(src, 'FONT_T1', block('font_t1', t, lambda x: "8'h%02x" % x, '            '))
open(vfile, 'w').write(src)
