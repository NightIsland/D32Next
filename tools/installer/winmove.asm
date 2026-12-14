; winmove.asm - win_move for INSTALL.NEX (z88dk sccz80), GPLv3.
; void win_move(int put, unsigned w, unsigned char *b, unsigned n): copy n bytes between b (in slot 3, page 81) and the 32 KiB
; window ring (pages 83-86, one at a time in slot 3) at ring position w, at most 128 bytes at a time through a stack buffer
; (the stack is never remapped).  put = 1: b -> ring, else ring -> b.  Page 81 is mapped again at the end.
; Stack at entry (caller pops): ret, n, b, w, put.  After push ix and ld ix,sp: n = ix+4, b = ix+6, w = ix+8, put = ix+10.

    section code_user
    public _win_move
_win_move:
    push ix
    ld   ix,0
    add  ix,sp
    ld   hl,-128
    add  hl,sp
    ld   sp,hl
wm_loop:
    ld   l,(ix+4)
    ld   h,(ix+5)
    ld   a,h
    or   l
    jp   z,wm_done
    ld   e,(ix+8)               ; hl = the chunk: bytes up to the end of the 8 KiB page, at most 128, at most n
    ld   a,(ix+9)
    and  $1f
    ld   d,a
    ld   hl,$2000
    or   a
    sbc  hl,de
    ld   bc,128
    push hl
    or   a
    sbc  hl,bc
    pop  hl
    jr   c,wm_a
    ld   h,b
    ld   l,c
wm_a:
    ld   c,(ix+4)
    ld   b,(ix+5)
    push hl
    or   a
    sbc  hl,bc
    pop  hl
    jr   c,wm_b
    ld   h,b
    ld   l,c
wm_b:
    push hl                     ; the chunk, on the stack at sp; the buffer is at sp+2
    ld   a,(ix+10)
    or   (ix+11)
    jr   z,wm_get
    ld   c,l                    ; put: b -> buffer, then the buffer -> the ring page
    ld   b,h
    ld   hl,2
    add  hl,sp
    ex   de,hl
    ld   l,(ix+6)
    ld   h,(ix+7)
    ldir
    call wm_map
    pop  bc
    push bc
    ld   hl,2
    add  hl,sp
    ld   a,(ix+9)
    and  $1f
    or   $60
    ld   d,a
    ld   e,(ix+8)
    ldir
    jr   wm_next
wm_get:
    call wm_map                 ; get: the ring page -> buffer, then the buffer -> b
    ld   c,l
    ld   b,h
    ld   a,(ix+9)
    and  $1f
    or   $60
    ld   h,a
    ld   l,(ix+8)
    ld   de,2
    ex   de,hl
    add  hl,sp
    ex   de,hl
    ldir
    defb $ed,$91,$53,81         ; nextreg $53,81
    pop  bc
    push bc
    ld   hl,2
    add  hl,sp
    ld   e,(ix+6)
    ld   d,(ix+7)
    ldir
    jr   wm_next2
wm_next:
    defb $ed,$91,$53,81
wm_next2:
    pop  bc                     ; the chunk: b += c, w = (w + c) & $7fff, n -= c
    ld   l,(ix+6)
    ld   h,(ix+7)
    add  hl,bc
    ld   (ix+6),l
    ld   (ix+7),h
    ld   l,(ix+8)
    ld   h,(ix+9)
    add  hl,bc
    res  7,h
    ld   (ix+8),l
    ld   (ix+9),h
    ld   l,(ix+4)
    ld   h,(ix+5)
    or   a
    sbc  hl,bc
    ld   (ix+4),l
    ld   (ix+5),h
    jp   wm_loop
wm_done:
    ld   hl,128
    add  hl,sp
    ld   sp,hl
    pop  ix
    ret
wm_map:                         ; slot 3 = page 83 + (w >> 13); hl (the chunk) is kept
    ld   a,(ix+9)
    rlca
    rlca
    rlca
    and  3
    add  a,83
    defb $ed,$92,$53            ; nextreg $53,a
    ret
