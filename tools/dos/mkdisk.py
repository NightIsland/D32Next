#!/usr/bin/env python3
"""Make a DragonDOS disk image: raw (headerless JVC) 40 or 80 tracks, 1 or 2
sides, 18 sectors x 256 bytes (180K, 360K, 360K DS, 720K).

The layout is the one DragonDOS 1.0 and 1.2a write themselves, checked
byte for byte against images made in XRoar 1.12.1 (DSKINIT, then SAVE; see
--selftest):
  * DSKINIT fills every sector with $E5.
  * Directory on track 20, a backup copy on track 16 (written together).
    Sector 1: free-sector bitmap, bit (lsn & 7) of byte lsn >> 3 set = free
    (LSN = track * spt + sector - 1, spt = 18 per side: 36 double-sided,
    sectors 19..36 on side 1); bytes $FC..$FF = tracks, spt and their
    complements (40T SS: 28 12 D7 ED, 80T DS: 50 24 AF DB).  Sector 1 holds
    LSNs 0..1439 (bytes 0..179), sector 2 LSNs 1440.. (zero for 40T SS).
    Directory and backup: side 0 only.  Sectors 3..18: 10 entries of 25 bytes
    each (bytes 250..255 zero).  An unused entry is $89 then 24 zero bytes.
  * Image: track t side h at ((t * sides + h) * 18) * 256, so LSN * 256.
    80T DS layout checked against XRoar's DSKINIT 2,2,80 (--selftest-ds).
  * A file entry: flags (0), name (8, zero padded), extension (3), four
    extents of (LSN hi, LSN lo, sector count), then the number of bytes used
    in the last sector.
  * File data starts with DragonDOS's 9-byte header: $55, type (1 = BASIC,
    2 = binary), load address, length, exec address (big-endian), $AA.

usage:
  mkdisk.py [--80] [--ds] OUT.dsk [NAME.EXT=FILE ...]   add files from host
                                             files (--80: 80 tracks, --ds:
                                             double-sided)
  mkdisk.py [--80] [--ds] OUT.dsk --empty    a freshly DSKINITed disk
  mkdisk.py OUT.dsk --test                   the D32Next test disk (make dos)
  mkdisk.py OUT.vdk --test                   the same as a VDK image (12-byte header
                                             as XRoar writes it)
  mkdisk.py OUT.dsk --test-ds                80T DS test disk (720K, headerless:
                                             XRoar's >= 88 cylinders rule makes it DS)
  mkdisk.py [--wp] OUT.vdk ...               --wp: VDK write-protect flag set
  mkdisk.py OUT.dsk --seekpoll               M9.1: an empty disk whose boot sectors
                                             (BOOT) run the seek/status-poll test
                                             (seekpoll_code)
  mkdisk.py --selftest IMAGE                 rebuild the XRoar-made reference
                                             (HELLO.BAS at 324, PROG2.BAS at
                                             252) and compare with IMAGE
  mkdisk.py --list IMAGE                     print the directory
  mkdisk.py --selftest-ds IMAGE              compare IMAGE (JVC, header
                                             skipped) with an empty 80T DS disk
"""
import sys

TRACKS, SPT = 40, 18        # set by --80 / --ds (SPT = sectors per track, both sides)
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
            for s in range(1, 19):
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
        bm = bytearray(512)
        for l, f in enumerate(self.free):
            if f:
                bm[(l >> 3) + (76 if l >= 1440 else 0)] |= 1 << (l & 7)
        bm[0xfc:0x100] = bytes([TRACKS, SPT, TRACKS ^ 0xff, SPT ^ 0xff])
        d += bm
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


def test_disk_ds():
    """80T DS test disk: HELLO.BAS as on the 40T one, FAR.BAS on side 1 of the
    last cylinder (LSN 79*36+20 = track 79 sector 21 = side 1 sector 3)."""
    d = Disk()
    prog = basic([(10, ['A', '=', '42']),
                  (20, ['REM', 'X' * 200]),
                  (30, ['REM', 'Y' * 200]),
                  (40, ['PRINT', '"LOADED OK";A'])])
    d.add('HELLO', 'BAS', dos_file(1, BASIC_START, prog, 0x8b8d))
    far = basic([(10, ['B', '=', '7']),
                 (20, ['REM', 'Z' * 240]),
                 (30, ['PRINT', '"FAR OK";B'])])
    d.add('FAR', 'BAS', dos_file(1, BASIC_START, far, 0x8b8d), 79 * 36 + 20)
    return d.image()


def seekpoll_code():
    """M9.1 regression (ISSUES M9.1): with IRQ/FIRQ masked and NMI off, 34
    seeks with step rate 1 (171818 ticks), alternately 0 -> 16 and 16 -> 0,
    each polled by LDA $FF40 / LDB $FF41 every 17 cycles until BUSY clears,
    after a delay of 5 * (p + 1) cycles (p = 0..33).  The 8th and 16th step
    events fall on the cycle grid (16 x 171818 = 0 mod 16), and the delays move
    the poll through all 17 phases, so status and track register reads land
    exactly on the tick of a stepping event (T11 -> T12 -> T13) and of the
    final one (T11 -> V1 -> done).  Loaded at $2600 by BOOT, entered at $2602."""
    c = bytearray(b'OS')
    c += bytes([0x1a, 0x50,             # ORCC #$50
                0x86, 0x04,             # LDA #$04 (drive 0, motor, DD, no NMI)
                0xb7, 0xff, 0x48,       # STA $FF48
                0x7f, 0x27, 0x00])      # CLR $2700 (p)
    loop = len(c)
    c += bytes([0xb6, 0x27, 0x00,       # LDA p
                0x44,                   # LSRA (C = p & 1)
                0x86, 0x10,             # LDA #16
                0x24, 0x01,             # BCC +1
                0x4f,                   # CLRA
                0xb7, 0xff, 0x43,       # STA $FF43 (data register: target)
                0x86, 0x11,             # LDA #$11 (seek, rate 1, no verify)
                0xb7, 0xff, 0x40,       # STA $FF40
                0xf6, 0x27, 0x00,       # LDB p
                0x5c,                   # INCB
                0x5a, 0x26, 0xfd,       # DECB / BNE (5 cycles)
                0xb6, 0xff, 0x40,       # poll: LDA $FF40
                0xf6, 0xff, 0x41,       #       LDB $FF41
                0x85, 0x01,             #       BITA #1
                0x12,                   #       NOP
                0x26, 0xf5,             #       BNE poll (17 cycles)
                0x7c, 0x27, 0x00,       # INC p
                0xb6, 0x27, 0x00,       # LDA p
                0x81, 0x22])            # CMPA #34
    c += bytes([0x26, (loop - (len(c) + 2)) & 0xff,   # BNE loop
                0x20, 0xfe])            # BRA *
    return bytes(c)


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
    global TRACKS, SPT
    wp = 0
    while a and a[0] in ('--80', '--ds', '--wp'):
        o = a.pop(0)
        if o == '--80':
            TRACKS = 80
        elif o == '--ds':
            SPT = 36
        else:
            wp = 1
    if a and a[0] == '--selftest-ds':
        TRACKS, SPT = 80, 36
        ref = open(a[1], 'rb').read()
        ok = Disk().image() == ref[len(ref) % 256:]
        print('selftest-ds:', 'IDENTICAL' if ok else 'DIFFERENT', a[1])
        return 0 if ok else 1
    if len(a) == 2 and a[1] in ('--empty', '--seekpoll'):
        img = bytearray(Disk().image())
        if a[1] == '--seekpoll':
            c = seekpoll_code()
            img[512:512 + len(c)] = c          # track 0 sector 3: BOOT loads it at $2600
        open(a[0], 'wb').write(img)
        return 0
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
        img = open(a[1], "rb").read()
        listing(img[len(img) % 256:])
        return 0
    if len(a) == 2 and a[1] in ('--test', '--test-ds'):
        if a[1] == '--test-ds':
            TRACKS, SPT = 80, 36
        img = test_disk() if a[1] == '--test' else test_disk_ds()
        if a[0].lower().endswith('.vdk'):
            img = bytes([0x64, 0x6b, 12, 0, 0x10, 0x10, 0x58, 0, TRACKS, SPT // 18, wp, 0]) + img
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
