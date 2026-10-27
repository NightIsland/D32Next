#!/usr/bin/env python3
"""Make a DragonDOS disk image (raw 180K: 40 tracks x 18 sectors x 256 bytes).

The layout is the one DragonDOS 1.0 and 1.2a write themselves, checked
byte for byte against images made in XRoar 1.12.1 (DSKINIT, then SAVE; see
--selftest):
  * DSKINIT fills every sector with $E5.
  * Directory on track 20, a backup copy on track 16 (written together).
    Sector 1: free-sector bitmap, bit (lsn & 7) of byte lsn >> 3 set = free
    (LSN = track * 18 + sector - 1); bytes $FC..$FF = tracks, sectors per
    track and their complements (28 12 D7 ED).  Sector 2: zero (the bitmap
    continuation for larger disks).  Sectors 3..18: 10 entries of 25 bytes
    each (bytes 250..255 zero).  An unused entry is $89 then 24 zero bytes.
  * A file entry: flags (0), name (8, zero padded), extension (3), four
    extents of (LSN hi, LSN lo, sector count), then the number of bytes used
    in the last sector.
  * File data starts with DragonDOS's 9-byte header: $55, type (1 = BASIC,
    2 = binary), load address, length, exec address (big-endian), $AA.

usage:
  mkdisk.py OUT.dsk [NAME.EXT=FILE ...]      add files from host files
  mkdisk.py OUT.dsk --test                   the D32Next test disk (make dos)
  mkdisk.py OUT.vdk --test                   the same as a VDK image (12-byte header
                                             as XRoar writes it)
  mkdisk.py --selftest IMAGE                 rebuild the XRoar-made reference
                                             (HELLO.BAS at 324, PROG2.BAS at
                                             252) and compare with IMAGE
  mkdisk.py --list IMAGE                     print the directory
"""
import sys

TRACKS, SPT = 40, 18
DIR_TRACK, BAK_TRACK = 20, 16
BASIC_START = 0x2401        # BASIC program start with DragonDOS
TOKENS = {'REM': 0x82, 'PRINT': 0x87, '=': 0xcb}


def lsn_of(track, sector):
    return track * SPT + sector - 1


class Disk:
    def __init__(self):
        self.img = bytearray([0xe5]) * (TRACKS * SPT * 256)
        self.free = [True] * (TRACKS * SPT)
        for t in (DIR_TRACK, BAK_TRACK):
            for s in range(1, SPT + 1):
                self.free[lsn_of(t, s)] = False
        self.entries = []

    def add(self, name, ext, data, lsn=None):
        n = (len(data) + 255) // 256
        if lsn is None:              # first free run, from the directory outwards
            lsn = next(l for l in range(lsn_of(DIR_TRACK + 1, 1), len(self.free) - n)
                       if all(self.free[l:l + n]))
        assert all(self.free[lsn:lsn + n]) and n <= 255
        for i in range(n):
            self.free[lsn + i] = False
        self.img[lsn * 256:lsn * 256 + len(data)] = data
        last = len(data) - (n - 1) * 256
        assert last < 256, 'files of a whole number of sectors are not checked'
        e = bytes([0]) + name.encode().ljust(8, b'\0') + ext.encode().ljust(3, b'\0')
        e += bytes([lsn >> 8, lsn & 0xff, n]) + bytes(9) + bytes([last])
        self.entries.append(e)

    def image(self):
        d = bytearray()
        bm = bytearray(256)
        for l, f in enumerate(self.free):
            if f:
                bm[l >> 3] |= 1 << (l & 7)
        bm[0xfc:0x100] = bytes([TRACKS, SPT, TRACKS ^ 0xff, SPT ^ 0xff])
        d += bm + bytes(256)
        ents = self.entries + [bytes([0x89]) + bytes(24)] * (160 - len(self.entries))
        for s in range(16):
            d += b''.join(ents[s * 10:s * 10 + 10]) + bytes(6)
        img = bytearray(self.img)
        for t in (DIR_TRACK, BAK_TRACK):
            img[lsn_of(t, 1) * 256:lsn_of(t, 1) * 256 + len(d)] = d
        return bytes(img)


def dos_file(ftype, load, body, exe):
    return bytes([0x55, ftype, load >> 8, load & 0xff, len(body) >> 8, len(body) & 0xff,
                  exe >> 8, exe & 0xff, 0xaa]) + body


def basic(lines):
    """Tokenise [(number, [str or token, ...]), ...] for loading at BASIC_START."""
    out = bytearray()
    for num, parts in lines:
        body = b''.join(bytes([TOKENS[p]]) if p in TOKENS else p.encode() for p in parts)
        nxt = BASIC_START + len(out) + 4 + len(body) + 1
        out += bytes([nxt >> 8, nxt & 0xff, num >> 8, num & 0xff]) + body + b'\0'
    return bytes(out + b'\0\0')


def test_disk():
    d = Disk()
    # Two sectors (a long REM), so LOAD reads more than one sector.
    prog = basic([(10, ['A', '=', '42']),
                  (20, ['REM', 'X' * 200]),
                  (30, ['REM', 'Y' * 200]),
                  (40, ['PRINT', '"LOADED OK";A'])])
    d.add('HELLO', 'BAS', dos_file(1, BASIC_START, prog, 0x8b8d))
    d.add('DATA', 'BIN', dos_file(2, 0x3000, bytes(range(256)) * 3, 0x3000))
    return d.image()


def listing(img):
    t = lsn_of(DIR_TRACK, 3) * 256
    for i in range(160):
        e = img[t + (i // 10) * 256 + (i % 10) * 25:][:25]
        if e[0] & 0x80:
            continue
        print('%-8s.%-3s flags %02x extents %s last %d' % (
            e[1:9].rstrip(b'\0').decode(), e[9:12].rstrip(b'\0').decode(), e[0],
            [(e[12 + 3 * k] << 8 | e[13 + 3 * k], e[14 + 3 * k]) for k in range(4)], e[24]))


def main(a):
    if a and a[0] == '--selftest':
        ref = open(a[1], 'rb').read()
        d = Disk()
        p1 = basic([(10, ['PRINT', '"HELLO"'])])
        p2 = basic([(10, ['PRINT', '"HELLO"']), (20, ['A', '=', '1'])])
        d.add('HELLO', 'BAS', dos_file(1, BASIC_START, p1, 0x8b8d), 324)
        d.add('PROG2', 'BAS', dos_file(1, BASIC_START, p2, 0x8b8d), 252)
        ok = d.image() == ref
        print('selftest:', 'IDENTICAL' if ok else 'DIFFERENT', a[1])
        return 0 if ok else 1
    if a and a[0] == '--list':
        listing(open(a[1], 'rb').read())
        return 0
    if len(a) == 2 and a[1] == '--test':
        img = test_disk()
        if a[0].lower().endswith('.vdk'):
            img = bytes([0x64, 0x6b, 12, 0, 0x10, 0x10, 0x58, 0, TRACKS, 1, 0, 0]) + img
        open(a[0], 'wb').write(img)
        return 0
    if not a:
        print(__doc__)
        return 2
    d = Disk()
    for spec in a[1:]:
        n, fn = spec.split('=', 1)
        name, ext = (n.split('.', 1) + [''])[:2]
        d.add(name.upper(), ext.upper(), open(fn, 'rb').read())
    open(a[0], 'wb').write(d.image())
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
