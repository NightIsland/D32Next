#!/usr/bin/env python3
# dwserver.py - a small deterministic DriveWire 4 server for XRoar's Becker
# port (TCP), for the D32Next OS-9 / NitrOS-9 DriveWire gates (plan P3/P4,
# docs/investigations/pi-storage-network.md).  Not a pyDriveWire replacement:
# it answers what rbdw, dwio and scdwv send, nothing more.
#   python3 dwserver.py --portfile F [--x0 IMG ... --x3 IMG] [--log F]
#                       [--serial DIR] [--dwinit N] [--mute]
# Listens on 127.0.0.1 (--port, default 0 = any free port, written to
# --portfile), serves one client (XRoar connects once, at start-up) and exits
# when it disconnects.  Disks are raw 256-byte-sector images (LSN 0 first,
# e.g. `os9 format` output); writes go straight to the file.  OP_TIME
# answers a fixed time (--time) so runs are reproducible.  Virtual serial
# output (scdwv /N1-/N14: OP_SERWRITE, fast write $80+n) is appended to
# DIR/n<port>.txt; SERREAD always answers "nothing".  --mute accepts the
# connection and never answers: an enabled Becker port with no server.
#
# Copyright (C) 2026 D32Next contributors.  GPLv3 or later (COPYING).
import argparse, os, socket, sys

p = argparse.ArgumentParser()
p.add_argument('--port', type=int, default=0)
p.add_argument('--portfile')
for n in range(4):
    p.add_argument('--x%d' % n)
p.add_argument('--log')
p.add_argument('--serial')
p.add_argument('--dwinit', type=lambda s: int(s, 0), default=4,
               help='OP_DWINIT answer: 4 = DW4 (dwio then polls), $FF = pyDriveWire')
p.add_argument('--time', default='2026-11-17 12:00:00')
p.add_argument('--mute', action='store_true')
a = p.parse_args()

disks = [getattr(a, 'x%d' % n) for n in range(4)]
y, mo, d = (int(v) for v in a.time.split()[0].split('-'))
h, mi, s = (int(v) for v in a.time.split()[1].split(':'))
TIME = bytes([y - 1900, mo, d, h, mi, s])
log = open(a.log, 'a') if a.log else None
stats = {}

srv = socket.socket()
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(('127.0.0.1', a.port))
srv.listen(1)
if a.portfile:
    with open(a.portfile + '.tmp', 'w') as f:
        f.write('%d\n' % srv.getsockname()[1])
    os.rename(a.portfile + '.tmp', a.portfile)
c, _ = srv.accept()
c.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
buf = bytearray()


def get(n):
    while len(buf) < n:
        b = c.recv(4096)
        if not b:
            raise EOFError
        buf.extend(b)
    r = bytes(buf[:n])
    del buf[:n]
    return r


def note(k, msg=None):
    stats[k] = stats.get(k, 0) + 1
    if log and msg:
        log.write(msg + '\n')
        log.flush()


try:
    while True:
        op = get(1)[0]
        if a.mute:
            note('muted')
            continue
        if op in (0xD2, 0xF2):                     # OP_READEX, OP_REREADEX
            drv, l1, l2, l3 = get(4)
            lsn = l1 << 16 | l2 << 8 | l3
            data, err = bytes(256), 0
            if drv < 4 and disks[drv]:
                with open(disks[drv], 'rb') as f:
                    f.seek(lsn * 256)
                    data = f.read(256).ljust(256, b'\0')
            else:
                err = 246                          # E$NotRdy
            c.sendall(data)
            if int.from_bytes(get(2), 'big') != sum(data) & 0xFFFF:
                err = err or 243                   # E$CRC
            c.sendall(bytes([err]))
            note('read', 'R x%d %06x %d' % (drv, lsn, err))
        elif op in (0x57, 0x77):                   # OP_WRITE, OP_REWRIT
            drv, l1, l2, l3 = get(4)
            lsn = l1 << 16 | l2 << 8 | l3
            data = get(256)
            err = 0 if int.from_bytes(get(2), 'big') == sum(data) & 0xFFFF else 243
            if not err and drv < 4 and disks[drv]:
                with open(disks[drv], 'r+b') as f:
                    f.seek(lsn * 256)
                    f.write(data)
            elif not err:
                err = 246
            c.sendall(bytes([err]))
            note('write', 'W x%d %06x %d' % (drv, lsn, err))
        elif op == 0x5A:                           # OP_DWINIT
            get(1)
            c.sendall(bytes([a.dwinit]))
            note('dwinit', 'DWINIT')
        elif op == 0x23:                           # OP_TIME
            c.sendall(TIME)
            note('time')
        elif op == 0x24:                           # OP_SETTIME
            get(6)
            note('settime')
        elif op == 0x43:                           # OP_SERREAD: nothing waiting
            c.sendall(b'\0\0')
            note('serread')
        elif op == 0x63:                           # OP_SERREADM port n
            c.sendall(bytes(get(2)[1]))
            note('serreadm')
        elif op == 0xC3 or 0x80 <= op <= 0x8F:     # OP_SERWRITE port b / fast write
            port, b = get(2) if op == 0xC3 else (op - 0x80, get(1)[0])
            if a.serial:
                with open(os.path.join(a.serial, 'n%d.txt' % port), 'ab') as f:
                    f.write(bytes([b]))
            note('serwrite')
        elif op == 0x64:                           # OP_SERWRITEM port n data
            port, n = get(2)
            b = get(n)
            if a.serial:
                with open(os.path.join(a.serial, 'n%d.txt' % port), 'ab') as f:
                    f.write(b)
            note('serwrite')
        elif op == 0xC4:                           # OP_SERSETSTAT port code
            port, code = get(2)
            if code == 0x28:                       # SS.ComSt: the 26 PD.OPT bytes
                get(26)
            note('sersetstat', 'SERSETSTAT n%d %02x' % (port, code))
        elif op in (0x44, 0x47, 0x53):             # OP_SERGETSTAT, OP_GETSTA, OP_SETSTA
            get(2)
            note('stat')
        elif op in (0x45, 0xC5, 0x50):             # OP_SERINIT, OP_SERTERM, OP_PRINT
            get(1)
            note('ser', 'OP %02x' % op)
        elif op in (0x01, 0x02):                   # named object mount/create: none
            get(get(1)[0])
            c.sendall(b'\0')
            note('nameobj')
        elif op in (0x00, 0x49, 0x54, 0x46, 0xFE, 0xFF, 0xF8):  # NOP INIT TERM FLUSH RESETs
            note('op%02x' % op, 'OP %02x' % op)
        else:
            note('unknown', 'UNKNOWN %02x' % op)
except (EOFError, ConnectionResetError):
    pass
print('dwserver: ' + ' '.join('%s=%d' % kv for kv in sorted(stats.items())), file=sys.stderr)
