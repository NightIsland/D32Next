#!/bin/sh
# dwgen.sh - add DriveWire (Becker port) to the boot file of an OS-9 or
# NitrOS-9 boot disk, like os9gen: rbdw + dwio + /X0-/X3 (hard disks on the
# DriveWire server) and scdwv + /N, /N1-/N4 (virtual serial channels).
# D32Next plan P3/P4 (docs/investigations/pi-storage-network.md, GUIDE
# "OS-9 and NitrOS-9 with DriveWire").
#   sh tools/os9dw/dwgen.sh dragon|coco|dragon-l2 DISK [DISK...]
#     dragon     Level One, Becker port at $FF49 (DragonDOS cartridge):
#                Dragon 64 OS-9 V1.2/V2.0, NitrOS-9 Level 1 for the D64
#     coco       Level One, Becker port at $FF41 (RS-DOS cartridge):
#                Tandy OS-9 Level One V1.00-V2.01, NitrOS-9 Level 1 coco1
#     dragon-l2  NitrOS-9 Level 2 for the Dragon 64 with i-MMU-nity, $FF49
# Each DISK (raw .dsk, or .vdk/.jvc with a header) is changed in place
# (keep a copy): its OS9Boot gets the modules appended (earlier copies of
# them are dropped first) and must then fit in one contiguous free run (the
# kernels load it in one piece); otherwise the disk is left as it was.  The
# kernel / boot track is not touched.
# The modules are assembled from the user's NitrOS-9 checkout (NITROS9DIR,
# default $D32_REF/nitros9-src/nitros9) with lwtools (lwasm) and python3 on
# PATH ($D32_REF/tools/bin is added); nothing Microware-made is
# shipped: this changes the user's own disk.  os9l1.patch, Level One only
# (NitrOS-9 behaves as before): dwio, on a kernel without F$VIRQ (the
# original Dragon and Tandy V1.0x clocks), polls the server from the
# kernel's tick routine instead of looping forever; rbdw and scdwv don't
# trust D.DWSubAddr, which the original kernels leave uncleared.
# MODS=DIR keeps the assembled modules there.
# Copyright (C) 2026 D32Next contributors.  GPLv3 or later (COPYING).
set -eu
SET=$1; shift
REF=${D32_REF:-/home/claude/ref}
SRC=${NITROS9DIR:-$REF/nitros9-src/nitros9}
PATH=$REF/tools/bin:$PATH
D=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
case $SET in
dragon)    DEFS=$SRC/level1/d64; F="-Dd64=1"; B=65353 ;;
coco)      DEFS=$SRC/level1/coco1; F="-Dcoco1=1"; B=65345 ;;
dragon-l2) DEFS=$SRC/recipes/immunity/dragon; F="-Dd64=1 -DH6309=0"; B=65353 ;;
*) echo "dwgen.sh: unknown set $SET (dragon, coco, dragon-l2)" >&2; exit 2 ;;
esac
M=${MODS:-$T/mods}; mkdir -p "$M"
# the rules.mak assembler line; dwio, rbdw and scdwv patched in a copy, the
# files they `use` from the checkout
cp "$SRC/level1/modules/dwio.asm" "$SRC/level1/modules/rbdw.asm" "$SRC/level1/modules/scdwv.asm" "$T/"
patch -s -d "$T" -p3 < "$D/os9l1.patch"
as() { o=$1; s=$2; shift 2
	lwasm --no-warn=ifp1 --6309 --format=os9 --pragma=pcaspcr,nosymbolcase,condundefzero,undefextern,dollarnotlocal,noforwardrefmax \
		--includedir="$SRC/defs" -I"$DEFS" -I"$SRC/level1/modules" $F "$@" "$s" -o"$M/$o" > "$T/as.log" 2>&1 \
		|| { cat "$T/as.log"; exit 1; }; }
as rbdw "$T/rbdw.asm"
as dwio "$T/dwio.asm" -DBECKER=1 -DBECKBASE=$B
for n in 0 1 2 3; do as x$n "$SRC/level1/modules/dwdesc.asm" -DDNum=$n; done
as scdwv "$T/scdwv.asm"
as n "$SRC/level1/modules/scdwvdesc.asm" -DAddr=255
for n in 1 2 3 4; do as n$n "$SRC/level1/modules/scdwvdesc.asm" -DAddr=$n; done
cat "$M"/rbdw "$M"/dwio "$M"/x[0-3] "$M"/scdwv "$M"/n "$M"/n[1-4] > "$T/dw"
for DISK; do
	# RBF by hand: `os9 gen` allocates first-fit and may fragment OS9Boot,
	# which the original kernels can't load.  Keep every module of the old
	# boot file except earlier DriveWire ones, append ours, put the result in
	# the first contiguous free run (the old file's sectors count as free),
	# point its file descriptor and LSN 0 (DD.BT, DD.BSZ) at it.  An image
	# header (VDK, JVC: size mod 256) is kept.  The image is written only at
	# the end, and only if everything fits.
	python3 -I - "$DISK" "$T/dw" "$SET" <<'EOF'
import sys
img, dw = sys.argv[1], open(sys.argv[2], 'rb').read()
raw = bytearray(open(img, 'rb').read()); d = memoryview(raw)[len(raw) % 256:]
u24 = lambda b: b[0] << 16 | b[1] << 8 | b[2]
sec = lambda n: d[n * 256:(n + 1) * 256]
def segs(fd):
    s = sec(fd); r = []
    for o in range(16, 251, 5):
        if s[o + 3] << 8 | s[o + 4] == 0: break
        r.append((u24(s[o:o + 3]), s[o + 3] << 8 | s[o + 4]))
    return r
def data(fd):
    n = int.from_bytes(sec(fd)[9:13], 'big')
    return b''.join(bytes(d[a * 256:(a + c) * 256]) for a, c in segs(fd))[:n]
tot, mapb, bit = u24(d[0:3]), d[4] << 8 | d[5], max(1, d[6] << 8 | d[7])
root, fd = data(u24(d[8:11])), None
for o in range(0, len(root), 32):
    e = root[o:o + 29]; k = next((x for x in range(29) if e[x] & 0x80), 28)
    if e[0] and bytes(c & 0x7F for c in e[:k + 1]).upper() == b'OS9BOOT':
        fd = u24(root[o + 29:o + 32])
if fd is None:
    sys.exit('dwgen.sh: %s has no OS9Boot' % img)
old, new, i = data(fd), bytearray(), 0
drop = {b'RBDW', b'DWIO', b'X0', b'X1', b'X2', b'X3', b'SCDWV', b'N', b'N1', b'N2', b'N3', b'N4'}
while i + 9 <= len(old) and old[i] == 0x87 and old[i + 1] == 0xCD:
    n = old[i + 2] << 8 | old[i + 3]; j = i + (old[i + 4] << 8 | old[i + 5]); nm = b''
    while True:
        nm += bytes([old[j] & 0x7F]); j += 1
        if old[j - 1] & 0x80: break
    if nm.upper() not in drop: new += old[i:i + n]
    i += n
new += dw
bm = bytearray(d[256:256 + mapb])
used = lambda k: bm[k >> 3] & 0x80 >> (k & 7)
for a, c in segs(fd):
    for k in range(a // bit, (a + c + bit - 1) // bit): bm[k >> 3] &= ~(0x80 >> (k & 7))
need = (len(new) + 255) // 256; cl = (need + bit - 1) // bit; run = 0
for k in range(min(tot // bit, mapb * 8)):
    run = 0 if used(k) else run + 1
    if run == cl: break
else:
    sys.exit('dwgen.sh: %s: no %d contiguous free sectors for OS9Boot (%d bytes): free some space' % (img, cl * bit, len(new)))
st = (k - cl + 1) * bit
for k in range(st // bit, st // bit + cl): bm[k >> 3] |= 0x80 >> (k & 7)
d[256:256 + mapb] = bm
d[st * 256:(st + need) * 256] = bytes(new.ljust(need * 256, b'\0'))
s = sec(fd); s[9:13] = len(new).to_bytes(4, 'big'); s[16:256] = bytes(240)
s[16:21] = st.to_bytes(3, 'big') + (cl * bit).to_bytes(2, 'big')
d[0x15:0x18] = st.to_bytes(3, 'big'); d[0x18:0x1A] = len(new).to_bytes(2, 'big')
open(img, 'wb').write(raw)
print('%s: OS9Boot %d -> %d bytes at LSN %d (%s)' % (img, len(old), len(new), st, sys.argv[3]))
EOF
done
