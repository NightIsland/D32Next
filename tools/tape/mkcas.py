#!/usr/bin/env python3
"""Dragon .CAS tape images for the D32Next tape tests (sim/system make tape).

usage: mkcas.py KIND OUT.cas

KIND
  basic   one tokenised BASIC program "BASIC" (CLOAD, RUN)
  mc      one machine-code file "MC" at $3000, 3 data blocks (CLOADM, EXEC)
  two     two BASIC programs "FIRST" and "SECOND" (CLOAD"SECOND", RUN)
  gap     gapped ASCII BASIC program "GAPPED" in 48-byte blocks (gap flag
          set: BASIC stops and restarts the motor between blocks; CLOAD, RUN)
  cue     the "MC" file with a CUE trailer (XRoar tape_cas.c read_cue_data,
          M5g): silences (0 ms, coalesced, a remainder chunk), the file in
          three sections at 1200/2400, 1100/2200 and 1300/2600 Hz (bit
          timing changes inside blocks; CLOADM, EXEC), an unknown entry type,
          an empty section; then, played by MOTORON: a section again from
          offset 0, sections at 65535 Hz and 50/100 Hz, and a section (1200 Hz)
          that starts in the trailer and runs past the end of the file (EOF)
  short   the "BASIC" program as many archived (TOSEC) .CAS files have it: 16-byte
          leaders (below XRoar's short-leader threshold) and no byte after the
          EOF block (tapefast: loads with fast loading as it stands)

Format (Dragon/CoCo BASIC cassette, XRoar tape_cas.c): a file is
  leader (LEADER x $55), filename block, leader, data blocks, EOF block,
each block being $55 $3C type length data[length] checksum $55 with
checksum = (type + length + sum(data)) & $FF.  Types: 0 filename, 1 data,
$FF EOF.  The 15-byte filename block holds the name (8 bytes, space
padded), file type (0 BASIC, 1 data, 2 machine code), ASCII flag, gap flag
($FF = motor stopped between blocks, so every block gets its own leader),
exec and load addresses (big endian).  LEADER = 128 is above XRoar's Dragon
"short leader" threshold (114), so loading needs no leader padding.
"""
import sys

LEADER = 128

# Dragon BASIC tokens (from the d32.rom keyword table at $8033)
TOKENS = {'CLS': 0xa0, 'FOR': 0x80, 'TO': 0xbc, 'PRINT': 0x87, 'NEXT': 0x8b,
          '*': 0xc5, '+': 0xc3, '=': 0xcb, 'POKE': 0x93, 'END': 0x8a}


def block(t, data):
    data = bytes(data)
    return bytes([0x55, 0x3c, t, len(data)]) + data + bytes([(t + len(data) + sum(data)) & 0xff, 0x55])


def cas_file(name, ftype, data, ascii_=False, gap=False, exec_=0, load=0, bsize=255, leader=LEADER):
    nb = name.ljust(8)[:8].encode() + bytes([ftype, 0xff if ascii_ else 0, 0xff if gap else 0,
                                             exec_ >> 8, exec_ & 0xff, load >> 8, load & 0xff])
    out = b'\x55' * leader + block(0, nb) + b'\x55' * leader
    for i in range(0, len(data), bsize):
        if gap and i:
            out += b'\x55' * leader
        out += block(1, data[i:i + bsize])
    if gap:
        out += b'\x55' * leader
    return out + block(0xff, b'')


def tokenise(lines, base=0x1e01):
    """Tokenised program as Dragon 32 BASIC stores it (text at $1E01)."""
    prog = b''
    for num, text in lines:
        body, i, quoted = b'', 0, False
        while i < len(text):
            if text[i] == '"':
                quoted = not quoted
            if not quoted:
                kw = max((k for k in TOKENS if text.startswith(k, i)), key=len, default=None)
                if kw:
                    body += bytes([TOKENS[kw]])
                    i += len(kw)
                    continue
            body += text[i].encode()
            i += 1
        line = bytes([num >> 8, num & 0xff]) + body + b'\0'
        nxt = base + len(prog) + 2 + len(line)
        prog += bytes([nxt >> 8, nxt & 0xff]) + line
    return prog + b'\0\0'


def basic(name, lines, leader=LEADER):
    return cas_file(name, 0, tokenise(lines), leader=leader)


def mc():
    # $3000: copy the 0-terminated message at $3010 to the screen at $0500, RTS
    code = bytes([0x8e, 0x05, 0x00,          # LDX #$0500
                  0x10, 0x8e, 0x30, 0x10,    # LDY #$3010
                  0xa6, 0xa0,                # loop LDA ,Y+
                  0x27, 0x04,                # BEQ done
                  0xa7, 0x80,                # STA ,X+
                  0x20, 0xf8,                # BRA loop
                  0x39])                     # done RTS
    msg = bytes(0x60 if c == ' ' else ord(c) for c in 'MC LOADED OK') + b'\0'
    data = code + msg
    data += bytes((i * 7 + 3) & 0xff for i in range(600 - len(data)))   # filler: 3 blocks
    return cas_file('MC', 2, data, exec_=0x3000, load=0x3000)


def main():
    kind, out = sys.argv[1:3]
    if kind in ('basic', 'short'):
        img = basic('BASIC', [(10, 'CLS'), (20, 'FOR I=1 TO 3'), (30, 'PRINT "TAPE OK";I'),
                              (40, 'NEXT I'), (50, 'PRINT 6*7')], 16 if kind == 'short' else LEADER)
        if kind == 'short':
            img = img[:-1]
    elif kind == 'mc':
        img = mc()
    elif kind == 'two':
        img = basic('FIRST', [(10, 'PRINT "WRONG FILE"')]) + \
              basic('SECOND', [(10, 'CLS'), (20, 'PRINT "SECOND FILE OK"')])
    elif kind == 'gap':
        text = ''.join(f'{n} PRINT "GAPPED LINE {n}"\r' for n in range(10, 60, 10)) + '60 END\r'
        img = cas_file('GAPPED', 0, text.encode(), ascii_=True, gap=True, bsize=48)
    elif kind == 'cue':
        img = mc()
        n = len(img)
        ent = lambda t, p: bytes([t, len(p)]) + p
        sil = lambda ms: ent(0x00, ms.to_bytes(2, 'big'))
        tim = lambda h0, h1: ent(0xf0, h0.to_bytes(2, 'big') + h1.to_bytes(2, 'big'))
        dat = lambda a, b: ent(0x0d, a.to_bytes(4, 'big') + b.to_bytes(4, 'big'))
        cue = (b'[CUE' + sil(0) + sil(300) + tim(1200, 2400) + dat(0, 200) + sil(1) + sil(2) +
               tim(1100, 2200) + dat(200, 400) + ent(0x42, b'xyz') + tim(1300, 2600) + dat(400, n) +
               dat(30, 30) + sil(110) + dat(0, 20) + tim(65535, 65535) + dat(20, 22) + tim(1200, 2400) +
               dat(22, 23) + tim(50, 100) + dat(23, 24) + tim(1200, 2400))
        end = n + len(cue) + 10 + 8
        cue += dat(n + 4, end + 40)
        img += cue + n.to_bytes(4, 'big') + b'CUE]'
        assert len(img) == end
    else:
        sys.exit(f'mkcas.py: unknown kind {kind}')
    open(out, 'wb').write(img)
    print(f'{out}: {len(img)} bytes')


if __name__ == '__main__':
    main()
