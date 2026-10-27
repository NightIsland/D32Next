#!/usr/bin/env python3
"""mkcards.py - FAT32 SD-card images for the helper tests (sim/board), built
with dosfstools + mtools (D32Next, GPLv3).

    mkcards.py <outdir>

internal.img  36 MiB, no partition table ("superfloppy"), used as an SDSC
              card in the test: /machines/dragon/ with stand-in ROM files
              and d32next.cfg.
external.img  41 MiB, MBR with one FAT32 partition (type 0x0C) at 1 MiB,
              used as an SDHC card: /disks, /tapes, /carts, a long-named
              directory, README.TXT.
FAT32 needs >= 65525 clusters (FatFs decides the type from the count), so the
images use 512-byte clusters.  File contents are deterministic.
"""
import os, struct, subprocess, sys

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

def main(od):
    os.makedirs(od, exist_ok=True)
    tmp = os.path.join(od, '.mkcards.tmp')
    # internal: superfloppy
    i = os.path.join(od, 'internal.img')
    with open(i, 'wb') as f: f.truncate(36 << 20)
    run('mkfs.fat', '-F', '32', '-s', '1', '-n', 'NEXT', i)
    run('mmd', '-i', i, '::/machines', '::/machines/dragon')
    put(i, '/machines/dragon/d32.rom', blob(16384, 1), tmp)
    put(i, '/machines/dragon/ddos10.rom', blob(8192, 2), tmp)
    put(i, '/machines/dragon/d32next.cfg', b'# D32Next settings\n', tmp)
    put(i, '/machines/dragon/core.bit', blob(3000, 3), tmp)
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
    put(p, '/disks/TEST.DSK', blob(184320, 4), tmp)
    put(p, '/disks/Long Named Disk Image.vdk', blob(184332, 5), tmp)
    put(p, '/tapes/TEST.CAS', blob(1200, 6), tmp)
    put(p, '/carts/TESTAUTO.ROM', blob(16384, 7), tmp)
    put(p, '/A long-named directory with spaces/inner file.txt', b'inside\n', tmp)
    put(p, '/README.TXT', b'D32Next test card\n', tmp)
    os.remove(tmp)

if __name__ == '__main__':
    main(sys.argv[1])
