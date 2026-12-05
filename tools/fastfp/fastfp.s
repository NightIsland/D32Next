; fastfp.s - D32Next M10.4: fast FP multiply for Microsoft Extended/Colour
; BASIC (Dragon 32, Dragon 64 IC17, CoCo Colour BASIC 1.3), used only in turbo.
; Copyright (C) 2026 Claude Opus and Ian Wellock.  Released into the public
; domain in intent (CC0); part of D32Next (GPLv3).
;
; It replaces the ROM's multiply caller and byte step (D32/D64 $9279-$92D8,
; CoCo $BAD0-$BB2D) in place; the helper firmware writes these bytes into an
; SRAM copy of the ROM page (tools/fastfp/mkpat.py, fastfp.pat;
; docs/investigations/patched-rom.md).  The ROM multiplies one byte b of the
; FPA0 mantissa at a time into the accumulator {$13..$16, $63} with 8 shift
; and add steps; one byte step is exactly acc = (acc >> 8) + b * M (M = the
; FPA1 mantissa $5D..$60), done here with 4 MULs.  A zero byte still takes the
; ROM's own byte shift (SHIFT, which fills $13 from $5B), and the most
; significant byte skips the zero test, as in the ROM.  Every byte the ROM
; writes gets the same value; the stack goes 1 byte deeper.
;
; Symbols (lwasm -D): FP_ORG (the caller's address), FP_END (the last byte
; that may be replaced), SHIFT (the byte shift), COPY (acc -> FPA0), NORM
; (normalise; the ROM's caller ends JSR COPY / JMP NORM).

        org     FP_ORG
        clra                    ; the ROM: LDA #0 / STA <$13..<$16
        clrb
        std     <$13
        std     <$15
        ldb     <$53
        bsr     byte
        ldb     <$63
        stb     <$ae
        ldb     <$52
        bsr     byte
        ldb     <$63
        stb     <$ad
        ldb     <$51
        bsr     byte
        ldb     <$63
        stb     <$ac
        ldb     <$50
        bsr     nz
        ldb     <$63
        stb     <$ab
        jsr     COPY
        jmp     NORM
byte    lbeq    SHIFT           ; a zero byte: the ROM's shift
nz      pshs    b
        lda     <$60            ; b * m3 + the old $16 -> the new sub-byte $63
        mul
        addb    <$16
        stb     <$63
        adca    #0
        ldx     #$5f
bl      sta     -$49,x          ; the carry, kept in the byte it ends up next to
        lda     ,x              ; m2, m1, m0
        ldb     ,s
        mul
        addb    -$4a,x          ; the old acc byte ($15, $14, $13)
        adca    #0
        addb    -$49,x          ; + the carry in (<= $FE01 + $FF + $FF: no overflow)
        adca    #0
        stb     -$49,x          ; -> $16, $15, $14
        leax    -1,x
        cmpx    #$5c
        bne     bl
        sta     <$13
        puls    b,pc
fp_last equ     *-1
        if      fp_last>FP_END
        error   "fastfp: the routine does not fit"
        endc
