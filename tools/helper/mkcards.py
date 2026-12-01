#!/usr/bin/env python3
"""mkcards.py - FAT32 SD-card images for the helper tests (sim/board), built
with dosfstools + mtools (D32Next, GPLv3).

    mkcards.py <outdir> [--roms DIR [--d64]]

internal.img  36 MiB, no partition table ("superfloppy"), used as an SDSC
              card in the test (the boot card C:, CS1): /machines/dragon/
              with d32next.cfg (naming the ROMs with --roms; also written as
              <outdir>/d32next.cfg for the Makefile; tb.cpp --fwcfg preloads the
              card's copy) and, with
              --roms, d32.rom, ddos10.rom and ddos12a.rom copied from DIR
              (with --d64 also d64_1.rom and d64_2.rom, M6)
              (those present; the helper loads the ROMs from here, M5d; ROMs
              are never in git, the test copies them in at run time).
external.img  41 MiB, MBR with one FAT32 partition (type 0x0C) at 1 MiB,
              used as an SDHC card (D:, CS0): /disks (TEST.DSK = tools/dos/mkdisk.py
              --test, a random-content .vdk that is no disk image), /tapes
              (TEST.CAS = tools/next/mkcas.py), /carts (TESTAUTO.ROM =
              tools/cart/mkcart.py auto4k: a 4 KiB cartridge), a long-named directory, README.TXT.
FAT32 needs >= 65525 clusters (FatFs decides the type from the count), so the
images use 512-byte clusters.  File contents are deterministic.
"""
import os, struct, subprocess, sys

TOOLS = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))

def run(*a):
    subprocess.run(a, check=True, stdout=subprocess.DEVNULL, env=dict(os.environ, MTOOLS_SKIP_CHECK='1'))

def blob(n, seed):
    out, x = bytearray(n), seed
    for i in range(n):
        x = (x * 1103515245 + 12345) & 0xffffffff
        out[i] = x >> 16 & 0xff
    return bytes(out)

def put(img, path, data, tmp):
    with open(tmp, 'wb') as f: f.write(data)
    run('mcopy', '-i', img, tmp, '::' + path)

def main(od, roms=None, d64=False, mon=None):
    os.makedirs(od, exist_ok=True)
    tmp = os.path.join(od, '.mkcards.tmp')
    # internal: superfloppy
    i = os.path.join(od, 'internal.img')
    with open(i, 'wb') as f: f.truncate(36 << 20)
    run('mkfs.fat', '-F', '32', '-s', '1', '-n', 'NEXT', i)
    run('mmd', '-i', i, '::/machines', '::/machines/dragon')
    for n in ('d32.rom', 'ddos10.rom', 'ddos12a.rom') + (('d64_1.rom', 'd64_2.rom') if d64 else ()):
        if roms and os.path.exists(os.path.join(roms, n)):
            run('mcopy', '-i', i, os.path.join(roms, n), '::/machines/dragon/' + n)
    # the settings, also as <outdir>/d32next.cfg: the copy the Next firmware
    # preloads (core.cfg resource=d32next.cfg,15; tb.cpp --fwcfg); ROM names
    # only with --roms (romsimp: no default names)
    cfg = ('machine=d32\nrom=d32.rom\ndos=ddos10.rom\n' + ('d64rom1=d64_1.rom\nd64rom2=d64_2.rom\n' if d64 else '')
           if roms else 'machine=d32\nrom=\ndos=\nd64rom1=\nd64rom2=\n').encode()
    with open(os.path.join(od, 'd32next.cfg'), 'wb') as f: f.write(cfg)
    put(i, '/machines/dragon/d32next.cfg', cfg, tmp)
    put(i, '/machines/dragon/core3.bit', blob(3000, 3), tmp)   # (the boot card test: main.c)
    if mon:                                     # M11: the debug monitor overlay
        run('mcopy', '-i', i, mon, '::/machines/dragon/d32mon.bin')
    # external: MBR + FAT32 partition at sector 2048
    e = os.path.join(od, 'external.img')
    size = 41 << 20
    with open(e, 'wb') as f: f.truncate(size)
    nsec = size // 512 - 2048
    mbr = bytearray(512)
    mbr[446:462] = bytes([0, 0, 0, 0, 0x0c, 0, 0, 0]) + struct.pack('<II', 2048, nsec)
    mbr[510:512] = b'\x55\xaa'
    with open(e, 'r+b') as f: f.write(mbr)
    run('mkfs.fat', '-F', '32', '-s', '1', '-n', 'DRAGON', '--offset', '2048', e)
    p = e + '@@1M'
    run('mmd', '-i', p, '::/disks', '::/tapes', '::/carts', '::/A long-named directory with spaces')
    for tool, name in (('dos/mkdisk.py', 'TEST.DSK'), ('next/mkcas.py', 'TEST.CAS'), ('cart/mkcart.py', 'TESTAUTO.ROM')):
        f = os.path.join(od, name)
        a = [f, '--test'] if name == 'TEST.DSK' else ['auto4k', f] if name == 'TESTAUTO.ROM' else [f]
        subprocess.run([sys.executable, os.path.join(TOOLS, tool)] + a, check=True, stdout=subprocess.DEVNULL)
        run('mcopy', '-i', p, f, '::/%s/%s' % ({'DSK': 'disks', 'CAS': 'tapes', 'ROM': 'carts'}[name[-3:]], name))
    put(p, '/disks/Long Named Disk Image.vdk', blob(184332, 5), tmp)
    put(p, '/A long-named directory with spaces/inner file.txt', b'inside\n', tmp)
    put(p, '/README.TXT', b'D32Next test card\n', tmp)
    os.remove(tmp)

if __name__ == '__main__':
    main(sys.argv[1], sys.argv[3] if len(sys.argv) > 3 and sys.argv[2] == '--roms' else None, '--d64' in sys.argv,
         sys.argv[sys.argv.index('--mon') + 1] if '--mon' in sys.argv else None)
