; crc_zxn.asm - crc32_update for INSTALL.NEX (z88dk sccz80, replaces crc.c on the Next). GPLv3.
; uint32_t crc32_update(uint32_t crc, const unsigned char *p, unsigned n): same result as crc.c.
; Stack at entry (caller pops): ret, n, p, crc low word, crc high word. Result in DEHL.
; Four 256-byte tables (one per CRC byte, page aligned), built on the first call.
; Loop: crc in BC:DE' (c1c0, c3c2), data pointer HL, count B (low) / C (high pages); 113 T-states per byte.

defc tab = 0x6000       ; the work page (winmap.h): 1024 bytes, zeroed at start (the build test is "tab+1 <> 0")

    section code_user
    public _crc32_update
_crc32_update:
    ld a,(tab+1)
    or a
    jr nz,go
    ld hl,tab           ; build: entry i in L, c = BCDE (c3 c2 c1 c0) = i, 8 shifts
build:
    ld e,l
    ld d,0
    ld c,d
    ld b,d
    ld a,8
    ex af,af'
bit:
    srl b
    rr c
    rr d
    rr e
    jr nc,noxor
    ld a,b
    xor 0xED
    ld b,a
    ld a,c
    xor 0xB8
    ld c,a
    ld a,d
    xor 0x83
    ld d,a
    ld a,e
    xor 0x20
    ld e,a
noxor:
    ex af,af'
    dec a
    jr z,bits
    ex af,af'
    jr bit
bits:
    ld (hl),e
    inc h
    ld (hl),d
    inc h
    ld (hl),c
    inc h
    ld (hl),b
    dec h
    dec h
    dec h
    inc l
    jr nz,build
go:
    ld hl,6
    add hl,sp
    ld a,(hl)           ; ~crc into BC (c1c0), DE (c3c2) of the shadow set
    cpl
    ld c,a
    inc hl
    ld a,(hl)
    cpl
    ld b,a
    inc hl
    ld a,(hl)
    cpl
    ld e,a
    inc hl
    ld a,(hl)
    cpl
    ld d,a
    ld hl,tab
    ld a,h
    ld (page0+1),a
    exx
    ld (alt_bc),bc      ; the alternate set is the caller's (the ROM keeps H'L':
    ld (alt_de),de      ; a changed H'L' crashes a return to BASIC): saved here,
    ld (alt_hl),hl      ; restored at done
    ld hl,2
    add hl,sp
    ld b,(hl)           ; B = n low, C = n high (+1 if low <> 0)
    inc hl
    ld c,(hl)
    inc hl
    ld e,(hl)
    inc hl
    ld d,(hl)
    ex de,hl            ; HL = p
    ld a,b
    or a
    jr z,hi
    inc c
hi:
    ld a,c
    or a
    jr z,done
loop:
    ld a,(hl)
    inc hl
    exx
    xor c
    ld l,a
page0:
    ld h,0
    ld a,(hl)
    xor b
    ld c,a
    inc h
    ld a,(hl)
    xor e
    ld b,a
    inc h
    ld a,(hl)
    xor d
    ld e,a
    inc h
    ld d,(hl)
    exx
    djnz loop
    dec c
    jr nz,loop
done:
    ld bc,(alt_bc)
    ld de,(alt_de)
    ld hl,(alt_hl)
    exx
    ld a,b
    cpl
    ld h,a
    ld a,c
    cpl
    ld l,a
    ld a,d
    cpl
    ld d,a
    ld a,e
    cpl
    ld e,a
    ret

SECTION bss_user
alt_bc: defs 2
alt_de: defs 2
alt_hl: defs 2
