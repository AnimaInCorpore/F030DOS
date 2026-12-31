; The repeated string instructions.  d4 esi, d5 edi, d2 ecx; in reversed memory both pointers go down,
; element by element as on the PC, so that overlapping copies come out the same.  d7, a0 and a1 are free.
; N/A - platform replacement for `rep movs`, `rep stos`, `repe cmps` and `repne scas`.

rt_movsb:
 tst.l d2
 beq.s .e
 movea.l a5,a0
 suba.l d4,a0
 movea.l a5,a1
 suba.l d5,a1
 move.l d2,d7
 add.l d7,d4
 add.l d7,d5
 move.l d2,d7
 lsr.l #4,d2
 beq.s .r
.l: rept 16
 move.b -(a0),-(a1)
 endr
 subq.l #1,d2
 bne.s .l
.r: moveq #15,d2
 and.l d2,d7
 beq.s .o
.s: move.b -(a0),-(a1)
 subq.l #1,d7
 bne.s .s
.o: moveq #0,d2
.e: rts
rt_stosb:
 tst.l d2
 beq.s .e
 movea.l a5,a1
 suba.l d5,a1
 move.l d2,d7
 add.l d7,d5
 move.l d2,d7
 lsr.l #4,d2
 beq.s .r
.l: rept 16
 move.b d0,-(a1)
 endr
 subq.l #1,d2
 bne.s .l
.r: moveq #15,d2
 and.l d2,d7
 beq.s .o
.s: move.b d0,-(a1)
 subq.l #1,d7
 bne.s .s
.o: moveq #0,d2
.e: rts
rt_repe_scasb:
 tst.l d2
 beq.s .e
 movea.l a5,a1
 suba.l d5,a1
.l: addq.l #1,d5
 subq.l #1,d2
 beq.s .o
 cmp.b -(a1),d0
 beq.s .l
 bra.s .c
.o: subq.l #1,a1
.c: cmp.b (a1),d0
.e: rts
rt_repe_cmpsb:
 tst.l d2
 beq.s .e
 movea.l a5,a0
 suba.l d4,a0
 movea.l a5,a1
 suba.l d5,a1
.l: addq.l #1,d4
 addq.l #1,d5
 move.b -(a0),d7
 subq.l #1,d2
 beq.s .o
 cmp.b -(a1),d7
 beq.s .l
 bra.s .c
.o: subq.l #1,a1
.c: cmp.b (a1),d7
.e: rts
rt_repne_scasb:
 tst.l d2
 beq.s .e
 movea.l a5,a1
 suba.l d5,a1
.l: addq.l #1,d5
 subq.l #1,d2
 beq.s .o
 cmp.b -(a1),d0
 bne.s .l
 bra.s .c
.o: subq.l #1,a1
.c: cmp.b (a1),d0
.e: rts
rt_repne_cmpsb:
 tst.l d2
 beq.s .e
 movea.l a5,a0
 suba.l d4,a0
 movea.l a5,a1
 suba.l d5,a1
.l: addq.l #1,d4
 addq.l #1,d5
 move.b -(a0),d7
 subq.l #1,d2
 beq.s .o
 cmp.b -(a1),d7
 bne.s .l
 bra.s .c
.o: subq.l #1,a1
.c: cmp.b (a1),d7
.e: rts
rt_movsw:
 tst.l d2
 beq.s .e
 movea.l a5,a0
 suba.l d4,a0
 movea.l a5,a1
 suba.l d5,a1
 move.l d2,d7
 lsl.l #1,d7
 add.l d7,d4
 add.l d7,d5
 move.l d2,d7
 lsr.l #4,d2
 beq.s .r
.l: rept 16
 move.w -(a0),-(a1)
 endr
 subq.l #1,d2
 bne.s .l
.r: moveq #15,d2
 and.l d2,d7
 beq.s .o
.s: move.w -(a0),-(a1)
 subq.l #1,d7
 bne.s .s
.o: moveq #0,d2
.e: rts
rt_stosw:
 tst.l d2
 beq.s .e
 movea.l a5,a1
 suba.l d5,a1
 move.l d2,d7
 lsl.l #1,d7
 add.l d7,d5
 move.l d2,d7
 lsr.l #4,d2
 beq.s .r
.l: rept 16
 move.w d0,-(a1)
 endr
 subq.l #1,d2
 bne.s .l
.r: moveq #15,d2
 and.l d2,d7
 beq.s .o
.s: move.w d0,-(a1)
 subq.l #1,d7
 bne.s .s
.o: moveq #0,d2
.e: rts
rt_repe_scasw:
 tst.l d2
 beq.s .e
 movea.l a5,a1
 suba.l d5,a1
.l: addq.l #2,d5
 subq.l #1,d2
 beq.s .o
 cmp.w -(a1),d0
 beq.s .l
 bra.s .c
.o: subq.l #2,a1
.c: cmp.w (a1),d0
.e: rts
rt_repe_cmpsw:
 tst.l d2
 beq.s .e
 movea.l a5,a0
 suba.l d4,a0
 movea.l a5,a1
 suba.l d5,a1
.l: addq.l #2,d4
 addq.l #2,d5
 move.w -(a0),d7
 subq.l #1,d2
 beq.s .o
 cmp.w -(a1),d7
 beq.s .l
 bra.s .c
.o: subq.l #2,a1
.c: cmp.w (a1),d7
.e: rts
rt_repne_scasw:
 tst.l d2
 beq.s .e
 movea.l a5,a1
 suba.l d5,a1
.l: addq.l #2,d5
 subq.l #1,d2
 beq.s .o
 cmp.w -(a1),d0
 bne.s .l
 bra.s .c
.o: subq.l #2,a1
.c: cmp.w (a1),d0
.e: rts
rt_repne_cmpsw:
 tst.l d2
 beq.s .e
 movea.l a5,a0
 suba.l d4,a0
 movea.l a5,a1
 suba.l d5,a1
.l: addq.l #2,d4
 addq.l #2,d5
 move.w -(a0),d7
 subq.l #1,d2
 beq.s .o
 cmp.w -(a1),d7
 bne.s .l
 bra.s .c
.o: subq.l #2,a1
.c: cmp.w (a1),d7
.e: rts
rt_movsd:
 tst.l d2
 beq.s .e
 movea.l a5,a0
 suba.l d4,a0
 movea.l a5,a1
 suba.l d5,a1
 move.l d2,d7
 lsl.l #2,d7
 add.l d7,d4
 add.l d7,d5
 move.l d2,d7
 lsr.l #4,d2
 beq.s .r
.l: rept 16
 move.l -(a0),-(a1)
 endr
 subq.l #1,d2
 bne.s .l
.r: moveq #15,d2
 and.l d2,d7
 beq.s .o
.s: move.l -(a0),-(a1)
 subq.l #1,d7
 bne.s .s
.o: moveq #0,d2
.e: rts
rt_stosd:
 tst.l d2
 beq.s .e
 movea.l a5,a1
 suba.l d5,a1
 move.l d2,d7
 lsl.l #2,d7
 add.l d7,d5
 move.l d2,d7
 lsr.l #4,d2
 beq.s .r
.l: rept 16
 move.l d0,-(a1)
 endr
 subq.l #1,d2
 bne.s .l
.r: moveq #15,d2
 and.l d2,d7
 beq.s .o
.s: move.l d0,-(a1)
 subq.l #1,d7
 bne.s .s
.o: moveq #0,d2
.e: rts
rt_repe_scasd:
 tst.l d2
 beq.s .e
 movea.l a5,a1
 suba.l d5,a1
.l: addq.l #4,d5
 subq.l #1,d2
 beq.s .o
 cmp.l -(a1),d0
 beq.s .l
 bra.s .c
.o: subq.l #4,a1
.c: cmp.l (a1),d0
.e: rts
rt_repe_cmpsd:
 tst.l d2
 beq.s .e
 movea.l a5,a0
 suba.l d4,a0
 movea.l a5,a1
 suba.l d5,a1
.l: addq.l #4,d4
 addq.l #4,d5
 move.l -(a0),d7
 subq.l #1,d2
 beq.s .o
 cmp.l -(a1),d7
 beq.s .l
 bra.s .c
.o: subq.l #4,a1
.c: cmp.l (a1),d7
.e: rts
rt_repne_scasd:
 tst.l d2
 beq.s .e
 movea.l a5,a1
 suba.l d5,a1
.l: addq.l #4,d5
 subq.l #1,d2
 beq.s .o
 cmp.l -(a1),d0
 bne.s .l
 bra.s .c
.o: subq.l #4,a1
.c: cmp.l (a1),d0
.e: rts
rt_repne_cmpsd:
 tst.l d2
 beq.s .e
 movea.l a5,a0
 suba.l d4,a0
 movea.l a5,a1
 suba.l d5,a1
.l: addq.l #4,d4
 addq.l #4,d5
 move.l -(a0),d7
 subq.l #1,d2
 beq.s .o
 cmp.l -(a1),d7
 bne.s .l
 bra.s .c
.o: subq.l #4,a1
.c: cmp.l (a1),d7
.e: rts
