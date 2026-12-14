; crc_nib.asm - crc32n_update for INSTALL.NEX (z88dk sccz80): the same result as crc_zxn.asm and crc.c, but a nibble at a time
; from a 16-entry table, so the unpack page (page 81) needs no 1 KiB table (docs/investigations/installer-c.md, "Memory plan
; for stage 4").  About 300 T-states a byte.  GPLv3.
; uint32_t crc32n_update(uint32_t crc, const unsigned char *p, unsigned n)
; Stack at entry (caller pops): ret, n, p, crc low word, crc high word.  Result in DEHL.  IX is kept.
; The running ~crc is in the four bytes cb (low first); a nibble step: i = (c0 ^ nibble) & 15, crc = (crc >> 4) ^ tab[i], the
; shift by four bits being four RRDs through the bytes c3 to c0.

    section code_user
    public _crc32n_update
_crc32n_update:
    push ix
    ld ix,0
    add ix,sp               ; ix+2 = ret, +4 = n, +6 = p, +8 = crc low word, +10 = crc high word
    ld a,(ix+8)
    cpl
    ld (cb),a
    ld a,(ix+9)
    cpl
    ld (cb+1),a
    ld a,(ix+10)
    cpl
    ld (cb+2),a
    ld a,(ix+11)
    cpl
    ld (cb+3),a
    ld c,(ix+4)             ; BC = n
    ld b,(ix+5)
    ld l,(ix+6)             ; HL = p
    ld h,(ix+7)
    ld a,b
    or c
    jr z,done
byte:
    ld a,(hl)
    inc hl
    push hl
    push bc
    push af                 ; the byte
    call nib                ; low nibble (A = byte)
    pop af
    rrca
    rrca
    rrca
    rrca
    call nib                ; high nibble
    pop bc
    pop hl
    dec bc
    ld a,b
    or c
    jr nz,byte
done:
    ld hl,(cb)
    ld de,(cb+2)
    ld a,l
    cpl
    ld l,a
    ld a,h
    cpl
    ld h,a
    ld a,e
    cpl
    ld e,a
    ld a,d
    cpl
    ld d,a
    pop ix
    ret
; A: the nibble in its low four bits
nib:
    ld hl,cb
    xor (hl)
    and 15
    add a,a
    add a,a                 ; 4 bytes an entry
    ld e,a
    ld hl,cb+3
    xor a
    rrd
    dec hl
    rrd
    dec hl
    rrd
    dec hl
    rrd
    ld hl,tab
    ld a,e
    add a,l
    ld l,a
    jr nc,nocarry
    inc h
nocarry:
    ld de,cb
    ld b,4
xr:
    ld a,(de)
    xor (hl)
    ld (de),a
    inc hl
    inc de
    djnz xr
    ret
tab:
    defb 0x00,0x00,0x00,0x00
    defb 0x64,0x10,0xB7,0x1D
    defb 0xC8,0x20,0x6E,0x3B
    defb 0xAC,0x30,0xD9,0x26
    defb 0x90,0x41,0xDC,0x76
    defb 0xF4,0x51,0x6B,0x6B
    defb 0x58,0x61,0xB2,0x4D
    defb 0x3C,0x71,0x05,0x50
    defb 0x20,0x83,0xB8,0xED
    defb 0x44,0x93,0x0F,0xF0
    defb 0xE8,0xA3,0xD6,0xD6
    defb 0x8C,0xB3,0x61,0xCB
    defb 0xB0,0xC2,0x64,0x9B
    defb 0xD4,0xD2,0xD3,0x86
    defb 0x78,0xE2,0x0A,0xA0
    defb 0x1C,0xF2,0xBD,0xBD

SECTION bss_user
cb: defs 4
