#!/usr/bin/env python3
"""d32s.py - check or edit a D32Next .D32S snapshot (GPLv3; snap2).

usage: d32s.py FILE [--want NAME=VALUE ...] [--conf TEXT ...]
                    [--set NAME=VALUE ...] [--meda INDEX=VALUE ...] [-o OUT]

Prints the chunks and checks them (magic, HEAD, CONF, MEDA, CORE with every
field of tools/snap/snap_layout.h, RAM_ 64 KiB; docs/investigations/
snapshots.md section 3, fw/snap.c).  --want: a CORE field must have that
value; --conf: CONF must contain that line.  --set / --meda write a copy
(-o) with a CORE field / a MEDA word (0-16, fw/snap.c) changed (the sim/board
snap test's crafted files).  Exit 1 on a failed check.
"""
import re
import struct
import sys
import os

LAYOUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'snap_layout.h')


def layout():
    t = open(LAYOUT).read()
    f = {m[0]: (int(m[1], 16), int(m[2]), int(m[3])) for m in re.findall(r'\{"([^"]+)", (0x[0-9a-f]+), (\d+), (\d+)\}', t)}
    return f, int(re.search(r'SNAP_ID\s+(0x[0-9a-f]+)', t).group(1), 16)


def chunks(d):
    if d[:8] != b'D32SNAP\0':
        sys.exit('not a .D32S file')
    p, out = 8, []
    while p + 8 <= len(d):
        cid, n = d[p:p + 4].decode('latin1'), struct.unpack_from('<I', d, p + 4)[0]
        out.append((cid, p + 8, n))
        p += 8 + ((n + 3) & ~3)
    return out


def core(d, off, n):
    """CORE records -> {id: (width, value, byte offset of the value)}"""
    r, i = {}, off
    while i + 3 <= off + n:
        fid, w = d[i] | d[i + 1] << 8, d[i + 2]
        nb = (w + 7) // 8
        r[fid] = (w, int.from_bytes(d[i + 3:i + 3 + nb], 'little'), i + 3)
        i += 3 + nb
    return r


def main(a):
    fn, out, want, conf, sets, meda = a[0], None, [], [], [], []
    i = 1
    while i < len(a):
        k, v = a[i], a[i + 1] if i + 1 < len(a) else ''
        {'--want': want, '--conf': conf, '--set': sets, '--meda': meda}.get(k, []).append(v)
        if k == '-o':
            out = v
        i += 2
    d = bytearray(open(fn, 'rb').read())
    fl, sid = layout()
    ch = {c[0]: c for c in chunks(d)}
    bad = []
    print('%s: %d bytes, chunks %s' % (fn, len(d), ' '.join('%s(%d)' % (c, n) for c, _, n in ch.values())))
    for c in ('HEAD', 'CONF', 'MEDA', 'CORE', 'RAM_'):
        if c not in ch:
            bad.append('no ' + c)
    if bad:
        sys.exit('d32s: ' + ', '.join(bad))
    ver, lid, tick = struct.unpack_from('<III', d, ch['HEAD'][1])
    cf = d[ch['CONF'][1]:ch['CONF'][1] + ch['CONF'][2]].decode('latin1')
    md = struct.unpack_from('<17I', d, ch['MEDA'][1])
    co = core(d, ch['CORE'][1], ch['CORE'][2])
    print('HEAD version %d layout %04x tick %d; CORE %d fields; RAM_ %d bytes' % (ver, lid, tick, len(co), ch['RAM_'][2]))
    print('MEDA ' + ' '.join('%x' % x for x in md))
    if lid != sid:
        bad.append('layout %04x, not %04x' % (lid, sid))
    if ch['RAM_'][2] != 65536:
        bad.append('RAM_ is not 64 KiB')
    for nm, (fid, _, w) in fl.items():
        if co.get(fid, (None,))[0] != w:
            bad.append('CORE: field %s missing' % nm)
    for x in want:
        nm, v = x.split('=')
        got = co[fl[nm][0]][1]
        print('%s = %d' % (nm, got))
        if got != int(v, 0):
            bad.append('%s = %d, want %s' % (nm, got, v))
    for x in conf:
        if x not in cf.split('\n'):
            bad.append('CONF has no line ' + x)
    for x in sets:
        nm, v = x.split('=')
        w, _, o = co[fl[nm][0]]
        d[o:o + (w + 7) // 8] = int(v, 0).to_bytes((w + 7) // 8, 'little')
    for x in meda:
        k, v = x.split('=')
        struct.pack_into('<I', d, ch['MEDA'][1] + 4 * int(k), int(v, 0))
    if out:
        open(out, 'wb').write(d)
    if bad:
        sys.exit('d32s: ' + '; '.join(bad))


if __name__ == '__main__':
    main(sys.argv[1:])
