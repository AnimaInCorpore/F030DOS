        section text,code
        xdef sub_00049C59_sample
; DOS PANZER.EXE SHA256 115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86.
; Selected non-null five-output sub_00049C59 path. a0=arena; a1=20-byte
; little-endian sample block. Stack/volatile register equivalence is excluded.
; Lock byte updates reproduce the final LE dword in the tested no-concurrent-
; callback scope. Atomicity against asynchronous target callbacks is Unproven.
sub_00049C59_sample:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l a0,a6
        movea.l a1,a5
        movea.l a6,a2
        adda.l #$f04c,a2
        addq.b #1,(a2)
        bne .locked
        addq.b #1,1(a2)
        bne .locked
        addq.b #1,2(a2)
        bne .locked
        addq.b #1,3(a2)
.locked:
        movea.l a6,a0
        adda.l #$f05c,a0
        bsr .copy32
        movea.l a6,a0
        adda.l #$f060,a0
        bsr .copy32
        movea.l a6,a0
        adda.l #$f044,a0
        bsr .copy32
        movea.l a6,a0
        adda.l #$f08c,a0
        bsr .copy32
        movea.l a6,a0
        adda.l #$f048,a0
        bsr .copy32
        tst.b (a2)
        bne .decrement0
        tst.b 1(a2)
        bne .decrement1
        tst.b 2(a2)
        bne .decrement2
        subq.b #1,3(a2)
.decrement2:
        subq.b #1,2(a2)
.decrement1:
        subq.b #1,1(a2)
.decrement0:
        subq.b #1,(a2)
        movem.l (sp)+,d0-d7/a0-a6
        rts
.copy32:
        move.b (a0)+,(a5)+
        move.b (a0)+,(a5)+
        move.b (a0)+,(a5)+
        move.b (a0)+,(a5)+
        rts
