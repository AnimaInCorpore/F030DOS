; What the translated code calls everywhere: indirect calls, repeated string
; operations, pointers into expanded memory.  Target: MC68030.

; d6 = segment and offset of a function, as the program keeps it
rt_callfar:
        move.l  d6,d7                   ; the few that are called again and again.  An interrupt may do
        swap    d7                      ; the same: both longs of an entry at once
        add.w   d6,d7
        and.w   #63,d7
        lea     (far_known,pc,d7.w*8),a0
        movem.l (a0),d7/a0
        cmp.l   d7,d6
        bne.s   .search
        jmp     (a0)
.search lea     fartab,a0
        move.l  #FARSIZE*4,d7           ; half the table, 8 bytes an entry
.half   cmp.l   (a0,d7.l),d6
        bcs.s   .lower
        add.l   d7,a0
.lower  lsr.l   #1,d7
        cmp.l   #8,d7
        bcc.s   .half
        cmp.l   (a0),d6
        bne.s   .none
        move.l  4(a0),-(a7)
        move.l  d6,d7
        swap    d7
        add.w   d6,d7
        and.w   #63,d7
        lea     (far_known,pc,d7.w*8),a0
        move.l  (a7)+,d7
        movem.l d6-d7,(a0)
        move.l  d7,a0
        jmp     (a0)
.none   illegal
        cnop    0,4
far_known: ds.l 2*64

; d6 = linear address in the page frame: turn it into one that finds the page mapped there
rt_ems: cmp.l   #$f0000,d6
        bcc.s   .bios
        bfextu  d6{16:2},d7
        lea     rt_emsd,a0
        add.l   (a0,d7.w*4),d6
.bios   rts

; rep movs: a0 and a1 just behind the first element, d2 = how many
rt_rep_movsw:
        moveq   #0,d6
        move.w  d2,d6
        beq.s   .none
        add.w   d6,d4
        add.w   d6,d4
        add.w   d6,d5
        add.w   d6,d5
        add.l   d6,d6
        clr.w   d2
        move.l  a0,d7
        sub.l   a1,d7
        beq.s   .none
        cmp.l   #4,d7
        bcc.s   copy
.word   move.w  -(a0),-(a1)             ; each word is read after the one before was written
        subq.l  #2,d6
        bne.s   .word
.none   rts

rt_rep_movsb:
        moveq   #0,d6
        move.w  d2,d6
        beq.s   none1
        add.w   d6,d4
        add.w   d6,d5
        clr.w   d2
        move.l  a0,d7
        sub.l   a1,d7
        beq.s   none1
        cmp.l   #4,d7
        bcs.s   bytes
; d6 bytes from -(a0) to -(a1), at least four apart or the target first
copy:   cmp.l   #12,d6
        bcs.s   bytes
        move.w  a1,d7
        lsr.w   #1,d7
        bcc.s   .even
        move.b  -(a0),-(a1)
        subq.l  #1,d6
.even   move.w  d6,-(a7)
        lsr.l   #2,d6
        ror.l   #3,d6                   ; eights of longs, and the rest above
        bra.s   .in
.long   rept    8
        move.l  -(a0),-(a1)
        endr
.in     dbra    d6,.long
        clr.w   d6
        rol.l   #3,d6
        bra.s   .in4
.four   move.l  -(a0),-(a1)
.in4    dbra    d6,.four
        move.w  (a7)+,d6
        and.w   #3,d6
        bra.s   .in1
.one    move.b  -(a0),-(a1)
.in1    dbra    d6,.one
none1:  rts
bytes:  move.b  -(a0),-(a1)
        subq.l  #1,d6
        bne.s   bytes
        rts

; std, rep movs: a0 and a1 at the first element
rt_rep_movsb_back:
        moveq   #0,d6
        move.w  d2,d6
        beq.s   .none
        sub.w   d6,d4
        sub.w   d6,d5
        clr.w   d2
.byte   move.b  (a0)+,(a1)+
        subq.l  #1,d6
        bne.s   .byte
.none   rts
rt_rep_movsw_back:
        moveq   #0,d6
        move.w  d2,d6
        beq.s   .none
        sub.w   d6,d4
        sub.w   d6,d4
        sub.w   d6,d5
        sub.w   d6,d5
        clr.w   d2
.word   move.w  (a0)+,(a1)+
        subq.l  #1,d6
        bne.s   .word
.none   rts

; rep stos: a1 just behind the first element
rt_rep_stosb:
        moveq   #0,d6
        move.w  d2,d6
        beq.s   .none
        add.w   d6,d5
        clr.w   d2
        moveq   #7,d7
        cmp.l   d7,d6
        bls.s   .byte
        move.w  a1,d7
        lsr.w   #1,d7
        bcc.s   .even
        move.b  d0,-(a1)
        subq.l  #1,d6
.even   move.b  d0,d7
        lsl.w   #8,d7
        move.b  d0,d7
        lsr.l   #1,d6
        bcc.s   .words
        bsr.s   store
        move.b  d0,-(a1)
        rts
.words  bra.s   store
.byte   move.b  d0,-(a1)
        subq.l  #1,d6
        bne.s   .byte
.none   rts
rt_rep_stosw:
        moveq   #0,d6
        move.w  d2,d6
        beq.s   none2
        add.w   d6,d5
        add.w   d6,d5
        clr.w   d2
        move.w  d0,d7
; d6 words d7 to -(a1)
store:  move.w  d7,-(a7)
        swap    d7
        move.w  (a7)+,d7
        lsr.l   #1,d6
        bcc.s   .longs
        move.w  d7,-(a1)
.longs  ror.l   #3,d6
        bra.s   .in
.eight  rept    8
        move.l  d7,-(a1)
        endr
.in     dbra    d6,.eight
        clr.w   d6
        rol.l   #3,d6
        bra.s   .in1
.one    move.l  d7,-(a1)
.in1    dbra    d6,.one
none2:  rts

; repne scas: a1 just behind the first element; flags of the last comparison, or with a
; count of 0 those the caller has pushed
REPSCAS macro                           ; name, size, bytes, branch that ends it
\1:     tst.w   d2
        beq.s   .none\@
        move.l  a1,d6
.next\@ subq.w  #1,d2
        cmp.\2  -(a1),d0
        \4.s    .end\@
        tst.w   d2
        bne.s   .next\@
        cmp.\2  (a1),d0
.end\@  move.w  ccr,d7
        sub.l   a1,d6
        add.w   d6,d5
        move.w  d7,ccr
        rts
.none\@ move.w  4(a7),ccr
        rts
        endm
        REPSCAS rt_repne_scasb,b,1,beq
        REPSCAS rt_repne_scasw,w,2,beq
        REPSCAS rt_repe_scasb,b,1,bne
        REPSCAS rt_repe_scasw,w,2,bne

; repe cmps: a0 and a1 just behind the first elements
REPCMPS macro
\1:     tst.w   d2
        beq.s   .none\@
        move.l  a1,-(a7)
.next\@ subq.w  #1,d2
        move.\2 -(a0),d6
        cmp.\2  -(a1),d6
        \3.s    .end\@
        tst.w   d2
        bne.s   .next\@
        cmp.\2  (a1),d6
.end\@  move.w  ccr,d7
        move.l  (a7)+,d6
        sub.l   a1,d6
        add.w   d6,d4
        add.w   d6,d5
        move.w  d7,ccr
        rts
.none\@ move.w  4(a7),ccr
        rts
        endm
        REPCMPS rt_repe_cmpsb,b,bne
        REPCMPS rt_repe_cmpsw,w,bne
        REPCMPS rt_repne_cmpsb,b,beq

; ---- the engine's INT 0 ----------------------------------------------------------------
; A division whose quotient does not fit comes here with everything as it was before it.
; 0x60D8:0x05A5 says what the program does about it.
TRAPW   equ     G-($70e8*16+$5a5+1)
; 16 bits: the result goes to d6, remainder above quotient
rt_ovfw:
.at     move.w  TRAPW,d6
        GREL    .at+2
        cmp.w   #$3c91,d6
        bne.s   .other
        move.w  #$7fff,d6               ; DOS: 0xD051.  the largest number of its sign
        tst.w   d3
        bpl.s   .plus
        neg.w   d6
.plus   ext.l   d6                      ; dx is the sign
.at3    addq.w  #1,G-($166c*16+$3c8f+1) ; counted: such a picture is not drawn, 0xD432
        GREL    .at3+2
        rts
.other  cmp.w   #$0d83,d6
        bne.s   .bad
        move.w  d3,d6                   ; DOS: 0xA143.  halve until it fits
        swap    d6
        move.w  d0,d6
.half   asr.l   #1,d6
        move.l  d6,d7
        swap    d7
        cmp.w   d2,d7
        beq.s   .most
        divs.w  d2,d6
        bvs.s   .half
        rts
.most   move.l  #$7fff,d6
        rts
.bad    illegal
        dc.l    $a5a5

; 32 bits: eax gets a large number, and the engine a note.  DOS: 0xE2BF
rt_ovfl:
.at     move.w  TRAPW,d6
        GREL    .at+2
        cmp.w   #$4eff,d6
        bne.s   .bad
        move.l  #$30000000,d0
.at2    move.b  #1,G-($166c*16+$4efe)
        GREL    .at2+4
        rts
.bad    illegal
        dc.l    $a5a6

; exception 5: a division by nothing looks like one that overflows
rt_zdiv: or.w   #2,(a7)
        rte
