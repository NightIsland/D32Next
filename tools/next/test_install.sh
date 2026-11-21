#!/bin/sh
# test_install.sh - host test of the installer's packaging (GPLv3).
#
#   TXT2BAS=path/to/txt2bas sh tools/next/test_install.sh
#
# Builds a four-folder package (dragon, dragonfb, coco, cocofb) from a fake
# bitstream with package.sh into a temporary directory and checks INSTALL.TXT:
# one DATA list per folder, each file and folder of the tree exactly once,
# folders before their files, the "*" end marker, line numbers below 9990
# (the program's end); core.cfg has resource=d32next.cfg,15 and the folder a
# d32next.cfg with no ROMs chosen in dragon and coco only (romsimp), and the
# bitstream only as core3.bit (user, 21 Nov); INSTALL.BAS
# exists and bas2txt gives the same lines.
# The installer itself was run in the ZEsarUX emulator (NextZXOS 2.06H, two
# SD cards): docs/progress/installer.md.
set -e
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
python3 - "$t/fake.bit" <<'PY'
import sys
f = lambda k, v: k.encode() + len(v).to_bytes(2, 'big') + v
d = b'\xff' * 32 + bytes.fromhex('aa995566') + bytes(4096)
h = bytes.fromhex('00090ff00ff00ff00ff0000001') + f('a', b'ks3_top;UserID=0XFFFFFFFF\0') + f('b', b'7a35t\0') + f('c', b'2026/11/21\0') + f('d', b'00:00:00\0')
open(sys.argv[1], 'wb').write(h + b'e' + len(d).to_bytes(4, 'big') + d)
PY
o=$t/out
sh "$here/package.sh" "$t/fake.bit" none "$o" > /dev/null
MACHINE=coco sh "$here/package.sh" "$t/fake.bit" none "$o" > /dev/null
sh "$here/package.sh" "$t/fake.bit" none "$o" dragonfb "Dragon HDMI-FB" > /dev/null
MACHINE=coco sh "$here/package.sh" "$t/fake.bit" none "$o" cocofb "CoCo FB" > /dev/null
python3 - "$o" <<'PY'
import os, re, sys
o = sys.argv[1]
lines = open(os.path.join(o, 'INSTALL.TXT')).read().split('\n')
nums = [int(m.group(1)) for m in (re.match(r'(\d+) ', l) for l in lines) if m]
assert nums == sorted(set(nums)) and nums[-1] < 9990, 'line numbers'
data = [re.match(r'9\d\d\d DATA "(.*)"$', l) for l in lines]
data = [m.group(1) for m in data if m]
assert data[-1] == '*', 'end marker'
got, i = {}, 0
while data[i] != '*':
    name, i = data[i], i + 1
    got[name] = []
    while data[i] != '':
        got[name].append(data[i]); i += 1
    i += 1
want = {}
for name in sorted(os.listdir(os.path.join(o, 'machines'))):
    want[name] = set()
    for root, dirs, files in os.walk(os.path.join(o, 'machines', name)):
        r = os.path.relpath(root, os.path.join(o, 'machines', name))
        p = '' if r == '.' else r + '/'
        want[name] |= {p + d + '/' for d in dirs} | {p + f for f in files}
assert set(got) == set(want) == {'dragon', 'dragonfb', 'coco', 'cocofb'}, sorted(got)
for n in got:
    assert len(got[n]) == len(set(got[n])) and set(got[n]) == want[n], (n, sorted(set(got[n]) ^ want[n]))
    for k, f in enumerate(got[n]):
        if '/' in f.rstrip('/'):
            assert f[:f.rindex('/') + 1] in got[n][:k], (n, f, 'folder first')
for n in got:   # romsimp: settings preloaded by the firmware in the family folders only
    cfg = open(os.path.join(o, 'machines', n, 'core.cfg')).read().split('\n')
    res = [l for l in cfg if l.startswith('resource=')]
    fam = n in ('dragon', 'coco')
    assert res == (['resource=d32next.cfg,15'] if fam else []), (n, res)
    assert ('d32next.cfg' in got[n]) == fam, (n, 'd32next.cfg')
    assert 'core3.bit' in got[n] and 'core.bit' not in got[n] and 'core2.bit' not in got[n], (n, 'core3.bit only')
    if fam:
        d = open(os.path.join(o, 'machines', n, 'd32next.cfg')).read()
        assert d == ('machine=d32\nrom=\ndos=\nd64rom1=\nd64rom2=\n' if n == 'dragon' else 'machine=coco\next=\nrom=\ndos=\n'), (n, d)
print('INSTALL.TXT: %d folders, %d entries OK; core.cfg resource= and d32next.cfg OK' % (len(got), sum(map(len, got.values()))))
PY
[ -f "$o/INSTALL.BAS" ] || { echo "no INSTALL.BAS (TXT2BAS?)" >&2; exit 1; }
b=$(dirname "$(command -v "${TXT2BAS:-txt2bas}")")/bas2txt
"$b" -i "$o/INSTALL.BAS" | grep -v '^#' | tr -d ' ' > "$t/back.txt"
grep -v '^#' "$o/INSTALL.TXT" | tr -d ' ' | diff - "$t/back.txt" > /dev/null || { echo "INSTALL.BAS differs from INSTALL.TXT" >&2; exit 1; }
echo "INSTALL.BAS: $(wc -c < "$o/INSTALL.BAS") bytes, same lines as INSTALL.TXT"
echo PASS
