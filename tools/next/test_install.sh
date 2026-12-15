#!/bin/sh
# test_install.sh - host test of the release packages (GPLv3; docs/investigations/installer-c.md).
#
#   sh tools/next/test_install.sh        (~1 min; needs z88dk for INSTALL.NEX, as release.sh)
#
# release.sh on two fake bitstreams (no ROMs anywhere) into a temporary folder,
# then: the two zips and INSTALL.NEX beside them (INSTALL.NEX never inside a
# zip, no INSTALL.BAS anywhere); in each zip machines/<core>/ with MANIFEST.TXT
# (every other file of the folder, its size and CRC-32) and VERSION.TXT,
# README.txt, FIXCAS.DOT; core.cfg resource=d32next.cfg,15, d32next.cfg with no
# ROM chosen, the bitstream only as core3.bit.  The installer's own tests are
# tools/installer (make test).  release.sh rewrites tools/installer/pkgsums.h
# with the fake zips' sums; it is put back here.
set -e
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d); cp "$here/../installer/pkgsums.h" "$t/pkgsums.h"
trap 'cp "$t/pkgsums.h" "$here/../installer/pkgsums.h"; rm -rf "$t"' EXIT
mkdir -p "$t/bld/ks3" "$t/bld/coco"
python3 - "$t/bld/ks3/ks3_top.bit" <<'PY'
import sys
f = lambda k, v: k.encode() + len(v).to_bytes(2, 'big') + v
d = b'\xff' * 32 + bytes.fromhex('aa995566') + bytes(4096)
h = bytes.fromhex('00090ff00ff00ff00ff0000001') + f('a', b'ks3_top;UserID=0XFFFFFFFF\0') + f('b', b'7a35t\0') + f('c', b'2026/11/21\0') + f('d', b'00:00:00\0')
open(sys.argv[1], 'wb').write(h + b'e' + len(d).to_bytes(4, 'big') + d)
PY
cp "$t/bld/ks3/ks3_top.bit" "$t/bld/coco/"
o=$t/out
sh "$here/release.sh" 1.2 "$t/bld" "$o" > /dev/null 2> "$t/rel.err" || { cat "$t/rel.err" >&2; exit 1; }
python3 - "$o" <<'PY'
import os, sys, zipfile, zlib
o = sys.argv[1]
assert sorted(f for f in os.listdir(o) if not os.path.isdir(os.path.join(o, f))) == \
    ['D32Next-1.2-CoCo.zip', 'D32Next-1.2-Dragon.zip', 'D32Next-1.2-src.zip', 'INSTALL.NEX'], os.listdir(o)
assert open(os.path.join(o, 'INSTALL.NEX'), 'rb').read(4) == b'Next', 'INSTALL.NEX is not a .NEX'
core = ('core3.bit', 'core.cfg', 'd32mon.bin', 'fastfp.pat', 'core.nxi', 'README.txt', 'VERSION.TXT')
for n, c in (('Dragon', 'dragon'), ('CoCo', 'coco')):
    z = zipfile.ZipFile(os.path.join(o, 'D32Next-1.2-%s.zip' % n))
    names = [i for i in z.namelist() if not i.endswith('/')]
    assert {'README.txt', 'FIXCAS.DOT', 'COPYING', 'GUIDE.md', 'RELEASE-NOTES.md'} <= set(names), (n, names)
    assert not [f for f in names if f.startswith('INSTALL')], (n, 'the installer is never inside the zips')
    p = 'machines/%s/' % c
    files = sorted(i[len(p):] for i in names if i.startswith(p))
    assert all(i.startswith(p) or '/' not in i for i in names), (n, 'one core per zip')
    assert z.read(p + 'VERSION.TXT') == b'1.2\n', n
    man = [l.split(' ') for l in z.read(p + 'MANIFEST.TXT').decode().split('\n') if l]
    assert sorted(m[0] for m in man) == [f for f in files if f != 'MANIFEST.TXT'], (n, 'MANIFEST lists every file but itself')
    for f, s, crc in man:
        d = z.read(p + f)
        assert int(s) == len(d) and crc == '%08X' % zlib.crc32(d), (n, f, 'size/CRC')
    for f, _, _ in man:   # the replace/keep rule: anything not a core file is the user's when present
        assert f in core or f == 'd32next.cfg' or f.split('/')[0] in ('carts', 'disks', 'tapes'), (n, f)
    assert all(f in files for f in core), (n, 'core files')
    assert 'core3.bit' in files and 'core.bit' not in files and 'core2.bit' not in files, n
    cfg = z.read(p + 'core.cfg').decode().split('\n')
    assert [l for l in cfg if l.startswith('resource=')] == ['resource=d32next.cfg,15'], n
    assert z.read(p + 'd32next.cfg').decode() == ('machine=d32\nrom=\ndos=\nd64rom1=\nd64rom2=\n' if c == 'dragon' else 'machine=coco\next=\nrom=\ndos=\n'), n
    assert not [f for f in names if f.endswith('.rom')], (n, 'a ROM in the package')
print('packages: 2 zips, MANIFEST/VERSION OK, INSTALL.NEX beside them')
PY
echo PASS
