; harness.s - D32Next M10.4: equivalence harness for fastfp.s (a cartridge
; ROM at $C000, run in the reference XRoar by tools/fastfp/harness.sh).
; Copyright (C) 2026 Claude Opus and Ian Wellock.  GPLv3 (D32Next).
;
; For each of N operand pairs: random inputs in the direct page, the ROM's
; multiply (ENTRY: the JSR entry at the caller, as BASIC's RND uses it), its
; registers and direct page kept; the same inputs, our routine (fastfp.s
; assembled here in the cartridge, calling the same ROM routines); compare
; A, B, X, CC (not H) and the direct page bytes $10-$17, $48-$67, $A8-$AF (every
; 256th pair: all 256, with the whole page restored before each run).
; Inputs: mantissas $50-$53, $5D-$60 (classes: random, random with zero
; bytes, edge values, squares; the top bytes' bit 7 set in 3 of 4 pairs),
; exponent $4F (1..$FE: no ?OV), signs, $5B, $5C, $61-$63, $13-$16, $AB-$AE.
; Parameters at the hook `params` (run.sh --dbg-edit): SEED (4 bytes) and
; NPAIR (4 bytes, big-endian).  Hooks: `diffpc` (X = differing pairs so
; far, PAIR at $7608), `donepc` (X = differing pairs, D = low word of pairs run).

INP     equ     $7300           ; input image of the direct page
RES     equ     $7400           ; direct page after the ROM's run
REGS    equ     $7500           ; CC A B X after the ROM's run
SEED    equ     $7600           ; xorshift16, Weyl increment
NPAIR   equ     $7604           ; pairs left (32 bits)
PAIR    equ     $7608           ; pair index (32 bits)
NDIFF   equ     $760c
FULL    equ     $760e           ; 0: this pair compares the whole page
TMP     equ     $7610

        org     $c000
        setdp   0
start   orcc    #$50
        lds     #$7f00
        clra
        tfr     a,dp
        ldx     #$0000          ; INP = the direct page as BASIC left it
        ldy     #INP
ini     ldd     ,x++
        std     ,y++
        cmpx    #$100
        bne     ini
        ldd     #$1234
        std     SEED
        ldd     #$0001
        std     SEED+2
        ldd     #0
        std     NPAIR
        std     PAIR
        std     PAIR+2
        std     NDIFF
        ldd     #1000
        std     NPAIR+2
params  nop                     ; run.sh --dbg-edit sets SEED, NPAIR here

pair    ldx     #INP+$13        ; random inputs
        lbsr     rnd4
        ldx     #INP+$4f
        lbsr     rnd4
        lbsr     rnd4
        lbsr     rnd4
        lbsr     rnd4
        ldx     #INP+$ab
        lbsr     rnd4
        lda     PAIR+3          ; class
        anda    #3
        beq     cls9
        cmpa    #2
        blo     cls1
        beq     cls2
        ldd     INP+$50         ; 3: a square
        std     INP+$5d
        ldd     INP+$52
        std     INP+$5f
        bra     cls9
cls1    lbsr    rnd             ; 1: zero bytes where a random bit is set
        ldx     #ztab
c1l     ldu     ,x++
        lsrb
        bcc     c1n
        clr     ,u
c1n     cmpx    #ztab+16
        bne     c1l
        bra     cls9
cls2    ldx     #ztab           ; 2: edge values
c2l     lbsr    rnd
        andb    #7
        ldy     #etab
        lda     b,y
        ldu     ,x++
        sta     ,u
        cmpx    #ztab+16
        bne     c2l
cls9    lda     PAIR+3          ; bit 7 of the top bytes: set unless PAIR & 12 = 12
        anda    #12
        cmpa    #12
        beq     top9
        lda     INP+$50
        ora     #$80
        sta     INP+$50
        lda     INP+$5d
        ora     #$80
        sta     INP+$5d
top9    lda     INP+$4f         ; exponent 1..$FE
        bne     ex1
        inc     INP+$4f
ex1     cmpa    #$ff
        bne     ex2
        dec     INP+$4f
ex2     lda     PAIR+3
        sta     FULL
        lbsr     load
        jsr     ENTRY           ; the ROM
        pshs    x,b,a,cc
        puls    a,b,x,y         ; (CC A B X: 5 bytes; Y takes X's low byte + 1 more)
        leas    -1,s
        anda    #$df            ; (H: no BASIC code runs DAA, so H is dead; the ROM leaves its last add's)
        sta     REGS
        stb     REGS+1
        stx     REGS+2
        tfr     y,d
        sta     REGS+4
        ldx     #$0000          ; the direct page -> RES
        ldy     #RES
        lbsr     wins
        lbsr     load
        jsr     fp_org          ; ours
        pshs    x,b,a,cc
        puls    a,b,x,y
        leas    -1,s
        anda    #$df
        cmpa    REGS
        bne     diff
        cmpb    REGS+1
        bne     diff
        cmpx    REGS+2
        bne     diff
        tfr     y,d
        cmpa    REGS+4
        bne     diff
        ldx     #$0000
        ldy     #RES
        lda     FULL
        beq     cfull
        ldb     #4
        lbsr    cmpw
        bne     diff
        ldx     #$0048
        ldy     #RES+$48
        ldb     #16
        lbsr    cmpw
        bne     diff
        ldx     #$00a8
        ldy     #RES+$a8
        ldb     #4
        lbsr    cmpw
        bne     diff
        bra     next
cfull   ldb     #128
        lbsr    cmpw
        beq     next
diff    ldx     NDIFF
        leax    1,x
        stx     NDIFF
diffpc  nop
next    ldd     PAIR+2
        addd    #1
        std     PAIR+2
        bcc     nx1
        ldd     PAIR
        addd    #1
        std     PAIR
nx1     ldd     NPAIR+2
        subd    #1
        std     NPAIR+2
        ldd     NPAIR
        sbcb    #0
        sbca    #0
        std     NPAIR
        ora     NPAIR+1
        ora     NPAIR+2
        ora     NPAIR+3
        lbne    pair
        ldx     NDIFF
        ldd     PAIR+2
donepc  nop
hang    bra     hang

rnd4    bsr     rnd             ; 4 random bytes at X+
        std     ,x++
        bsr     rnd
        std     ,x++
        rts

; xorshift16 (7, 9, 8) + a Weyl sequence: D = a random word
rnd     ldd     SEED            ; x ^= x << 7
        lsra
        rorb
        lda     #0
        rora
        eora    SEED+1
        eorb    SEED
        stb     SEED
        sta     SEED+1
        lsrb                    ; x ^= x >> 9
        eorb    SEED+1
        stb     SEED+1
        eorb    SEED            ; x ^= x << 8
        stb     SEED
        ldd     SEED+2
        addd    #$9e37
        std     SEED+2
        addd    SEED
        rts

; INP -> the direct page: the windows, or (FULL = 0) the whole page
load    ldx     #INP
        ldy     #$0000
wins    lda     FULL
        bne     wn
        ldb     #128
        bra     cpyw
wn      leax    $10,x
        leay    $10,y
        ldb     #4
        bsr     cpyw
        leax    $30,x
        leay    $30,y
        ldb     #16
        bsr     cpyw
        leax    $40,x
        leay    $40,y
        ldb     #4
cpyw    ldu     ,x++            ; B words X -> Y
        stu     ,y++
        decb
        bne     cpyw
        rts
cmpw    ldu     ,x++            ; B words X = Y?  Z set if equal
        cmpu    ,y++
        bne     cw9
        decb
        bne     cmpw
cw9     rts

ztab    fdb     INP+$50,INP+$51,INP+$52,INP+$53,INP+$5d,INP+$5e,INP+$5f,INP+$60
etab    fcb     $00,$01,$7f,$80,$81,$fe,$ff,$55

fp_org  equ     *
FP_ORG  equ     fp_org
FP_END  equ     $feff
        include "fastfp.s"
