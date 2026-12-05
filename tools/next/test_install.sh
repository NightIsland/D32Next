#!/bin/sh
# test_install.sh - tests of the 1.2 installer and its packages (GPLv3;
# docs/investigations/installer-1.2.md, "Testing").
#
#   TXT2BAS=path/to/txt2bas sh tools/next/test_install.sh       host test (~1 min)
#   TXT2BAS=... sh tools/next/test_install.sh emu               + the ZEsarUX runs (~30 min)
#
# Host test: release.sh on two fake bitstreams (no ROMs anywhere) into a
# temporary folder, then: the two zips and INSTALL.BAS beside them; in each
# zip machines/<core>/ with MANIFEST.TXT (every other file of the folder, its
# size and CRC-32) and VERSION.TXT, INSTALL.BAS, README.txt, FIXCAS.DOT;
# core.cfg resource=d32next.cfg,15, d32next.cfg with no ROM chosen, the
# bitstream only as core3.bit; INSTALL.TXT: the version in line 20, every
# GO TO / GO SUB / RESTORE target and every screen (REG 127) exists, strings
# only in DATA, no FOR loop left by THEN NEXT, no handler that RETURNs; the
# replace/keep rule (replaced: the core files; d32next.cfg and the media kept
# when present, else new); the other-card note word for word (b7c70e0); the
# ROM table (CRCs as in XRoar 1.13.1's src/rom.c when $D32_REF has it, roles
# = the firmware's d32next.cfg keys); bas2txt of INSTALL.BAS = INSTALL.TXT.
#
# Emulator runs ("emu"): tools/next/emu.py (ZEsarUX with NextZXOS 2.10a, the
# distro card as C:, a blank card as D:), fake ROMs made with the CRC-32 of
# real ones (random bytes + 4 chosen ones: no ROM data). Scenarios: fresh
# install + ROMs from a folder (with a bad dump and an unknown file), update
# over 1.2, update over 1.1 with F (fresh), CoCo with ROMs from a zip (two
# candidates, an unknown dump), other-card install, ROMs only (a changed
# setting refused), Tidy, BREAK at every step + Look elsewhere + ROMs not found. Each result is
# written to tools/next/emu_out/emu.txt as soon as it is known; a scenario
# already PASS there for the same INSTALL.BAS and scripts is skipped.
set -e
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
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
python3 - "$o" "$here/install.txt" "$here/../../fw/media.c" "${D32_REF:-/home/claude/ref}/xroar-1.13.1-plain/src/rom.c" <<'PY'
import os, re, sys, zipfile, zlib
o, src, media, romc = sys.argv[1:]
assert sorted(f for f in os.listdir(o) if not os.path.isdir(os.path.join(o, f))) == \
    ['D32Next-1.2-CoCo.zip', 'D32Next-1.2-Dragon.zip', 'D32Next-1.2-src.zip', 'INSTALL.BAS'], os.listdir(o)
bas = open(os.path.join(o, 'INSTALL.BAS'), 'rb').read()
core = ('core3.bit', 'core.cfg', 'd32mon.bin', 'fastfp.pat', 'core.nxi', 'README.txt', 'VERSION.TXT')
for n, c in (('Dragon', 'dragon'), ('CoCo', 'coco')):
    z = zipfile.ZipFile(os.path.join(o, 'D32Next-1.2-%s.zip' % n))
    names = [i for i in z.namelist() if not i.endswith('/')]
    assert {'INSTALL.BAS', 'README.txt', 'FIXCAS.DOT', 'COPYING', 'GUIDE.md', 'RELEASE-NOTES.md'} <= set(names), (n, names)
    assert z.read('INSTALL.BAS') == bas, n + ': INSTALL.BAS differs from the one beside the zips'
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
lines = open(src).read().split('\n')
nums = [int(m.group(1)) for m in (re.match(r'(\d+) ', l) for l in lines) if m]
assert nums == sorted(set(nums)) and nums[-1] < 9990, 'line numbers'
s = '\n'.join(lines)
assert re.search(r'^20 LET v\$="@VER@"', s, re.M), 'the version placeholder in line 20'
code = re.sub(r'"[^"]*"', '""', '\n'.join(l for l in lines if not re.match(r'\d+ REM', l)))
for k, n in re.findall(r'(GO TO|GO SUB|RESTORE) (\d+)', code):
    assert int(n) in nums, (k, n, 'no such line')
screens = {int(x) for x in re.findall(r'LET x=(\d)', code)} | {int(x) for x in re.findall(r'LET b=(\d)', code)} | {5 + 3}
for x in screens - {0}:
    assert x * 100 in nums, ('screen', x, 'GO TO 100*f has no line')
assert 'GO TO 100*f' in code and 'REG 127,x' in code and 'REG 127,b' in code, 'screens by REG 127 + LOAD'
assert not re.search(r'^\d+ DATA .*,\d', s, re.M), 'a number in DATA (strings only)'
assert not re.search(r'THEN NEXT', code), 'a FOR loop left early'
assert not re.search(r'ON ERROR[^\n]*RETURN', code), 'a RETURN in an error handler'
note = 'The Cores menu only lists cores on the card the Next starts from. To use this copy, start the Next from this card.'
m = re.search(r'^230 PRINT (.*)$', s, re.M).group(1)
assert note in ' '.join(re.findall(r'"([^"]*)"', m)), 'the other-card note (b7c70e0, word for word)'
assert 'Install on the card you started' in s and 'Install on the other card' in s
assert re.search(r'IF x\$<>"core3.bit" AND x\$<>"core.cfg" AND x\$<>"d32mon.bin" AND x\$<>"fastfp.pat" AND x\$<>"core.nxi" AND x\$<>"README.txt" AND x\$<>"VERSION.TXT"', s), 'the replaced core files'
for w in ('.browse -t rom -t bin -t zip -m', '.$ crc32 h$', '.$ unzip h$', 'MANIFEST.TXT', 'VERSION.TXT', 'install.log', 'd32next.bak', '"ROMs only"', '"Tidy"', '"Look elsewhere (Browser)"', 'Try again'):
    assert w in s, w
# the ROM table (8510-8690) and the roles (8800, 8810)
tab = re.findall(r'"([^"]*)"', ' '.join(re.findall(r'^8[56]\d\d DATA (.*)$', s, re.M)))
assert tab[-1] == '*' and (len(tab) - 1) % 5 == 0, 'ROM table entries of 5'
tab = [tab[i:i + 5] for i in range(0, len(tab) - 1, 5)]
keys = set(re.findall(r'"([a-z0-9]+)"', re.search(r'key\[11\] = \{([^}]*)\}', open(media).read()).group(1)))
xr = open(romc).read() if os.path.exists(romc) else ''
for crc, role, std, name, flag in tab:
    assert re.fullmatch(r'[0-9A-F]{8}', crc) and role[0] in 'dc' and role[1:] in keys and flag in ('', 'bad'), (crc, role)
    assert re.fullmatch(r'[a-z0-9_]{1,8}\.rom', std) and 0 < len(name) <= 20, (crc, std, name)
    size = 0x4000 if role in ('drom', 'dd64rom1', 'dd64rom2') else 0x2000
    if xr and crc != 'D4041F0A':   # DragonDOS 1.2a: the core's own list, not XRoar's
        e = re.search(r'DESC\(0x%s, 0x([0-9a-f]+), "([^"]*)"' % crc.lower(), xr)
        assert e and int(e.group(1), 16) == size and ('[bad]' in e.group(2)) == (flag == 'bad'), (crc, 'not as in XRoar 1.13.1')
assert len({c for c, *_ in tab}) == len(tab), 'a CRC twice'
for ln, want in ((8800, [('drom', 'needed', 'd32.rom'), ('ddos', 'optional', 'ddos10.rom'), ('dd64rom1', 'optional', 'd64_1.rom'), ('dd64rom2', 'optional', 'd64_2.rom')]),
                 (8810, [('crom', 'needed', 'bas13.rom'), ('cext', 'needed', 'extbas11.rom'), ('cdos', 'optional', 'disk11.rom')])):
    d = re.findall(r'"([^"]*)"', re.search(r'^%d DATA (.*)$' % ln, s, re.M).group(1))
    assert d[-1] == '' and [(d[i], d[i + 2], d[i + 3]) for i in range(0, len(d) - 1, 4)] == want, (ln, d)
print('packages: 2 zips, MANIFEST/VERSION OK; INSTALL.TXT: %d lines, %d ROM table entries OK' % (len(nums), len(tab)))
PY
[ -f "$o/INSTALL.BAS" ] || { echo "no INSTALL.BAS (TXT2BAS?)" >&2; exit 1; }
b=$(dirname "$(command -v "${TXT2BAS:-txt2bas}")")/bas2txt
"$b" -i "$o/INSTALL.BAS" | grep -v '^#' | tr -d ' ' > "$t/back.txt"
sed 's/@VER@/1.2/' "$here/install.txt" | grep -v '^#' | tr -d ' ' | diff - "$t/back.txt" > /dev/null || { echo "INSTALL.BAS differs from install.txt" >&2; exit 1; }
echo "INSTALL.BAS: $(wc -c < "$o/INSTALL.BAS") bytes, same lines as install.txt"
[ "$1" = emu ] || { echo PASS; exit 0; }

# --- the emulator runs ---
E=$here/emu_out; mkdir -p "$E/ref"; touch "$E/emu.txt"; export EMU=$E
k=$(cat "$o/INSTALL.BAS" "$here/emu.py" "$0" | sha256sum | cut -c1-16)    # results of another installer are void
[ "$(head -1 "$E/emu.txt")" = "tree $k" ] || echo "tree $k" > "$E/emu.txt"
[ -f "$E/ref/card0.orig" ] || cp "${EMUREF:-/home/claude/chernandezba/bc}/card0.orig" "$E/ref/card0.orig"
if [ ! -f "$E/ref/card1.orig" ]; then        # a blank D: card, the reference card's FAT emptied
    cp "${EMUREF:-/home/claude/chernandezba/bc}/card1.orig" "$E/ref/card1.orig"
    MTOOLS_SKIP_CHECK=1 mdir -b -i "$E/ref/card1.orig@@1M" ::/ | while read -r f; do
        MTOOLS_SKIP_CHECK=1 mdeltree -i "$E/ref/card1.orig@@1M" "$f" 2> /dev/null || MTOOLS_SKIP_CHECK=1 mdel -i "$E/ref/card1.orig@@1M" "$f"; done
fi
python3 -u - "$o" "$E" "$here/emu.py" <<'PY'
import os, random, re, shutil, subprocess, sys, zipfile, zlib
o, E, emu = sys.argv[1:]
env = dict(os.environ, MTOOLS_SKIP_CHECK='1')
res = os.path.join(E, 'emu.txt'); done = open(res).read()
def forge(crc, size, seed):        # random bytes + 4 bytes chosen so the CRC-32 is crc (no ROM data)
    r = random.Random(seed); d = bytes(r.getrandbits(8) for _ in range(size - 4))
    f = lambda x: zlib.crc32(d + x.to_bytes(4, 'little'))
    b = f(0); basis = {}
    for i in range(32):
        v, m = f(1 << i) ^ b, 1 << i
        for bit in range(31, -1, -1):
            if v >> bit & 1:
                if bit not in basis: basis[bit] = (v, m); break
                v ^= basis[bit][0]; m ^= basis[bit][1]
    w, x = crc ^ b, 0
    for bit in range(31, -1, -1):
        if w >> bit & 1: w ^= basis[bit][0]; x ^= basis[bit][1]
    out = d + x.to_bytes(4, 'little'); assert zlib.crc32(out) == crc; return out
def run(*steps): subprocess.check_call(['python3', emu] + list(steps), env=env, stdout=subprocess.DEVNULL)
def ocr(): return subprocess.check_output(['python3', emu, 'o'], env=env).decode()
def card(n): return os.path.join(E, 'card%d.mmc@@1M' % n)
def get(n, p):
    r = subprocess.run(['mtype', '-i', card(n), '::/' + p], env=env, capture_output=True)
    return r.stdout if r.returncode == 0 else None
def ls(n, p):
    r = subprocess.run(['mdir', '-b', '-i', card(n), '::/' + p], env=env, capture_output=True, text=True)
    return sorted(os.path.basename(l.rstrip('/')) for l in r.stdout.split('\n') if l) if r.returncode == 0 else None
def tree(d, files):
    shutil.rmtree(d, ignore_errors=True); os.makedirs(d)
    for p, b in files.items():
        os.makedirs(os.path.dirname(os.path.join(d, p)), exist_ok=True); open(os.path.join(d, p), 'wb').write(b)
    return d
pkg = {'D32Next 1.2/' + f: open(os.path.join(o, f), 'rb').read() for f in ('D32Next-1.2-Dragon.zip', 'D32Next-1.2-CoCo.zip', 'INSTALL.BAS')}
zd = zipfile.ZipFile(os.path.join(o, 'D32Next-1.2-Dragon.zip')); zc = zipfile.ZipFile(os.path.join(o, 'D32Next-1.2-CoCo.zip'))
R = {'d32': forge(0xE3879310, 16384, 1), 'ddos10': forge(0xB44536F6, 8192, 2), 'd64bad': forge(0x60A4634C, 16384, 3),
     'd64_2': forge(0x17893A42, 16384, 4), 'bas13': forge(0xD8F4D15E, 8192, 5), 'bas12': forge(0x54368805, 8192, 6),
     'extbas11': forge(0xA82A6254, 8192, 7), 'sdose6': forge(0x8C1D6C45, 8192, 8), 'odd': forge(0x12345678, 8192, 9)}
def start(d1, d0=None, ref=None):
    run('stop')
    if ref:      # the cards a former scenario left
        for n in (0, 1): shutil.copy(os.path.join(E, ref + '%d.mmc' % n), os.path.join(E, 'card%d.mmc' % n))
    subprocess.check_call(['python3', emu, 'restart' if ref else 'start', d1] + ([d0] if d0 else []),
                          env=dict(env, EMUREF=os.path.join(E, 'ref')), stdout=subprocess.DEVNULL)
    run('s:2', 'k:CD "d:/D32Next 1.2"', 'e', 's:1', 'k:LOAD "INSTALL.BAS"', 'e', 'w:Quit')
def keep(name):
    run('stop')
    for n in (0, 1): shutil.copy(os.path.join(E, 'card%d.mmc' % n), os.path.join(E, name + '%d.mmc' % n))
def cfg(n, core):
    v = {}
    for l in (get(n, 'machines/%s/d32next.cfg' % core) or b'').decode().split('\n'):
        if '=' in l: v[l.split('=')[0]] = l.split('=', 1)[1]
    return v
# Browser (64 columns, no OCR; the keys counted): it opens in INSTALL.BAS's folder,
# ".", "..", then AAROMS (a folder) or AAROMS.ZIP, the zips, INSTALL.BAS
DOWN = lambda n: ['c:6'] * n
FOLDER = ['w:ENTER Browser', 'e', 's:3'] + DOWN(2) + ['e', 's:2'] + DOWN(2) + ['e', 's:2']     # AAROMS, its first file
ZIP = ['w:ENTER Browser', 'e', 's:3'] + DOWN(2) + ['e', 's:2']
def scen(name, f):
    if 'PASS ' + name + '\n' in done: print('PASS', name, '(done before)'); return
    try: f(); r = 'PASS'
    except Exception as x:
        r = 'FAIL'; print(name, 'FAILED:', repr(x))
        try: print(ocr())
        except Exception: pass
    open(res, 'a').write('%s %s\n' % (r, name)); print(r, name)
def install_d(card='C'):   # menu 2 (Dragon), where, plan, ENTER
    run('k:2', 'w:the Next from?', *(['k:y'] if card == 'C' else ['k:n', 'w:instead?', 'k:y']), 'w90:Replaced (core', 'e', 'w90:for the ROMs', 'k: ')
def fresh():
    start(tree(os.path.join(E, 'd'), dict(pkg, **{'D32Next 1.2/AAROMS/Dragon 32 BASIC.rom': R['d32'], 'D32Next 1.2/AAROMS/ddos10.rom': R['ddos10'],
        'D32Next 1.2/AAROMS/odd.bin': R['odd'], 'D32Next 1.2/AAROMS/d64a.rom': R['d64bad'], 'D32Next 1.2/AAROMS/d64b.rom': R['d64_2']})))
    assert 'not installed' in ocr()
    install_d(); run(*FOLDER, 'w90:anyway?')
    assert 'a known bad dump' in ocr(); run('k:y', 'w90:Set in d32next.cfg', 'w:Press a key', 'k: ', 'w90:Press a key for the menu')
    s = ocr(); assert 'Dragon 32 BASIC: d32.rom ok' in s and 'open the core browser' in s, s
    keep('s1')
    for f, _, crc in (l.split(' ') for l in zd.read('machines/dragon/MANIFEST.TXT').decode().split('\n') if l):
        d = get(0, 'machines/dragon/' + f); assert d is not None and ('%08X' % zlib.crc32(d) == crc or f == 'd32next.cfg'), f
    assert get(0, 'machines/dragon/VERSION.TXT') == b'1.2\n' and get(0, 'machines/dragon/MANIFEST.TXT') == zd.read('machines/dragon/MANIFEST.TXT')
    v = cfg(0, 'dragon'); assert (v['rom'], v['dos'], v['d64rom1'], v['d64rom2']) == ('d32.rom', 'ddos10.rom', 'd64_1.rom', 'd64_2.rom'), v
    assert get(0, 'machines/dragon/d32.rom') == R['d32'] and get(0, 'machines/dragon/d64_1.rom') == R['d64bad'], 'ROM copies'
    assert b'Dragon 32 BASIC: d32.rom ok' in get(0, 'machines/dragon/install.log'), 'install.log'
    assert get(0, 'dot/FIXCAS') == zd.read('FIXCAS.DOT') and 'd32next' not in (ls(0, 'tmp') or []), 'fixcas, tmp removed'
def update12():   # over scenario 1's cards: a stale core3.bit replaced, the user's disk and settings kept
    open(os.path.join(E, 'stale.bit'), 'wb').write(b'old')
    shutil.copy(os.path.join(E, 's10.mmc'), os.path.join(E, 'u0.mmc')); shutil.copy(os.path.join(E, 's11.mmc'), os.path.join(E, 'u1.mmc'))
    for a in (['mcopy', '-o', '-i', os.path.join(E, 'u0.mmc@@1M'), os.path.join(E, 'stale.bit'), '::/machines/dragon/core3.bit'],
              ['mcopy', '-o', '-i', os.path.join(E, 'u0.mmc@@1M'), os.path.join(E, 'stale.bit'), '::/machines/dragon/disks/MINE.DSK']):
        subprocess.check_call(a, env=env)
    start(tree(os.path.join(E, 'd'), {}), ref='u')
    run('c:6', 'w:reinstall'); assert 'installed: 1.2 -> reinstall' in ocr()
    run('k:2', 'w:the Next from?', 'k:y', 'w90:Replaced (core'); s = ocr()
    assert 'Kept (yours):' in s and 'd32next.cfg' in s and 'New:' in s and 'nothing' in s, s
    run('e', 'w90:for the ROMs', 'k: ', 'w:ENTER Browser', 'c: ', 'w90:Press a key for the menu')
    run('stop')
    assert get(0, 'machines/dragon/core3.bit') == zd.read('machines/dragon/core3.bit') and get(0, 'machines/dragon/disks/MINE.DSK') == b'old'
    assert cfg(0, 'dragon')['rom'] == 'd32.rom', 'settings kept'
def update11():   # over a 1.1 install (no VERSION.TXT), F = fresh
    c0 = tree(os.path.join(E, 'c'), {'machines/dragon/core.cfg': b'name=Dragon 32/64\n', 'machines/dragon/core3.bit': b'old',
        'machines/dragon/d32next.cfg': b'machine=d32\nrom=d32.rom\ndos=\n', 'machines/dragon/d32.rom': R['d32'], 'machines/dragon/disks/MINE.DSK': b'mine'})
    start(tree(os.path.join(E, 'd'), pkg), c0)
    run('c:6', 'w:installed: earlier version', 'e', 'w:the Next from?', 'k:y', 'w90:F fresh', 'k:f', 's:3'); assert 'kept as d32next.bak' in ocr()
    run('e', 'w90:for the ROMs', 'k: ', 'w:ENTER Browser', 'c: ', 'w90:Press a key for the menu')
    s = ocr(); assert 'Dragon 32 BASIC: none' in s, s     # the package's settings: no ROM chosen
    run('stop')
    assert get(0, 'machines/dragon/d32next.bak') == b'machine=d32\nrom=d32.rom\ndos=\n' and get(0, 'machines/dragon/d32next.cfg') == zd.read('machines/dragon/d32next.cfg')
    assert get(0, 'machines/dragon/d32.rom') == R['d32'] and get(0, 'machines/dragon/disks/MINE.DSK') == b'mine' and get(0, 'machines/dragon/VERSION.TXT') == b'1.2\n'
def coco_zip():   # CoCo, ROMs from a zip: two Colour BASICs (cursor pick), an unknown disk ROM refused
    z = os.path.join(E, 'AAROMS.ZIP')
    with zipfile.ZipFile(z, 'w') as f:
        for n, k in (('bas13.rom', 'bas13'), ('Colour BASIC 1.2.rom', 'bas12'), ('roms/extbas11.rom', 'extbas11'), ('disk_x.rom', 'odd')): f.writestr(n, R[k])
    start(tree(os.path.join(E, 'd'), dict(pkg, **{'D32Next 1.2/AAROMS.ZIP': open(z, 'rb').read()})))
    run('k:1', 'w:the Next from?', 'k:y', 'w90:Replaced (core', 'e', 'w90:for the ROMs', 'k: ', *ZIP, 'w90:choose the')
    s = ocr(); pick = 'bas12.rom' if re.search(r'^2 Colour BASIC 1\.2', s, re.M) else 'bas13.rom'
    run('k:2', 'w90:anyway?'); assert 'not a known ROM' in ocr()
    run('k:n', 'w90:Set in d32next.cfg', 'w:Press a key', 'k: ', 'w90:Press a key for the menu')
    run('stop'); v = cfg(0, 'coco')
    assert (v['rom'], v['ext'], v.get('dos', '')) == (pick, 'extbas11.rom', ''), v
    assert get(0, 'machines/coco/' + pick) == R['bas12' if pick == 'bas12.rom' else 'bas13'] and 'd32roms' not in (ls(0, 'tmp') or [])
def other():      # the other card (D:): the note, then the finish says so
    start(tree(os.path.join(E, 'd'), pkg))
    run('k:2', 'w:the Next from?', 'k:n', 'w:instead?')
    s = ' '.join(ocr().split()); assert 'The Cores menu only lists cores on the card the Next starts from. To use this copy, start the Next from this card.' in s, s
    run('k:y', 'w90:Replaced (core', 'e', 'w90:for the ROMs', 'k: ', 'w:ENTER Browser', 'c: ', 'w90:Press a key for the menu')
    assert 'This copy is on D:' in ' '.join(ocr().split())
    run('stop'); assert get(1, 'machines/dragon/VERSION.TXT') == b'1.2\n' and ls(0, 'machines/dragon') is None
def romsonly():   # over scenario 1's cards (AAROMS + SuperDOS): two DOS ROMs, SuperDOS picked, the setting (ddos10.rom) kept
    start(tree(os.path.join(E, 'd'), {'D32Next 1.2/INSTALL.BAS': pkg['D32Next 1.2/INSTALL.BAS'], 'D32Next 1.2/AAROMS/sdose6.rom': R['sdose6']}), ref='s1')
    run('k:4', 'w:which core', 'e', *FOLDER, 'w90:choose the')
    k = re.search(r'^(\d) SuperDOS E6', ocr(), re.M).group(1)
    run('k:' + k, 'w90:instead?'); s = ocr()
    assert 'Your settings use ddos10.rom; use sdose6.rom' in ' '.join(s.split()), s
    run('k:n', 'w90:anyway?'); assert 'a known bad dump' in ocr()     # AAROMS still has scenario 1's files
    run('k:y', 'w90:Set in d32next.cfg', 'w:Press a key', 'k: ', 'w90:Press a key for the menu'); run('stop')
    assert cfg(0, 'dragon')['dos'] == 'ddos10.rom' and ls(0, 'machines/dragon').count('sdose6.rom') == 0
def tidy():
    c0 = tree(os.path.join(E, 'c'), {'machines/coco/core.cfg': b'x'})
    start(tree(os.path.join(E, 'd'), dict(pkg, **{'machines/coco/core.cfg': b'x', 'machines/dragon/core.cfg': b'y'})), c0)
    run('k:5', 'w:.old?'); s = ocr(); assert 'machines/dragon is on D: only' in s and 'machines/coco is on D: and C:' in s, s
    run('k:y', 'w:for the menu'); assert 'Renamed.' in ocr(); run('stop')
    assert 'coco.old' in ls(1, 'machines') and 'coco' not in ls(1, 'machines') and 'dragon' in ls(1, 'machines')
def breaks():     # BREAK on every screen goes back; no ROM chosen: "Try again / Skip"
    start(tree(os.path.join(E, 'd'), pkg))
    run('k:3', 's:4', *DOWN(3), 'e', 'w:the Next from?'); assert 'Dragon 32/64 1.2' in ocr()   # Look elsewhere: the Dragon zip
    run('c: ', 'w:Quit', 'k:2', 'w:the Next from?', 'c: ', 'w:Quit', 'k:2', 'w:the Next from?', 'k:n', 'w:instead?', 'c: ', 'w:Quit')
    run('k:2', 'w:the Next from?', 'k:y', 'w90:Replaced (core', 'c: ', 'w:the Next from?', 'k:y', 'w90:Replaced (core', 'e', 'w90:for the ROMs', 'k: ')
    run('w:ENTER Browser', 'e', 's:3', 'k: ', 'w90:needed ROM was not found')   # SPACE in the Browser = none
    run('k:2', 'w90:Press a key for the menu', 'c: ', 'w:Quit', 'c: ', 'w:Logical drives')
for n, f in (('fresh', fresh), ('update12', update12), ('update11', update11), ('coco_zip', coco_zip), ('other', other),
             ('romsonly', romsonly), ('tidy', tidy), ('breaks', breaks)):
    scen(n, f)
run('stop')
bad = [l for l in open(res).read().split('\n') if l.startswith('FAIL')]
print('emulator runs:', 'FAIL ' + ', '.join(bad) if bad else 'all PASS'); sys.exit(1 if bad else 0)
PY
echo PASS
