; Short cuts: hand-written loops that the translation calls at the head of a block (asmunits.SHORTCUTS).
; Each does as much of the work as it can and leaves registers and memory just as the program has
; them when it comes to that place again; the translated code does the rest.  lock.py therefore
; compares the result like that of any translated code.  They keep every register that is not the result.
; Target: MC68030.

; d6 = far pointer -> a0 = its byte + 1, for -(a0); d7 = bytes from there on that are together,
; 0 for the video memory.  Changes d6-d7.
near_run:
        moveq   #0,d7
        move.w  d6,d7
        clr.w   d6
        lsr.l   #8,d6
        lsr.l   #4,d6
        add.l   d7,d6
        neg.l   d7
        add.l   #$10000,d7
        cmp.l   #$a0000,d6
        bcs.s   .low
        cmp.l   #$e0000,d6
        bcs.s   .none
        cmp.l   #$f0000,d6
        bcc.s   .none
        move.l  d6,a0
        and.l   #$3fff,d6
        neg.l   d6
        add.l   #$4000,d6
        cmp.l   d7,d6
        bcc.s   .page
        move.l  d6,d7
.page   move.l  a0,d6
        move.l  d7,-(a7)
        jsr     rt_ems
        move.l  (a7)+,d7
.low    neg.l   d6
.at     add.l   #G+1,d6
        GREL    .at+2
        move.l  d6,a0
        rts
.none   moveq   #0,d7
        rts

; DOS: 0x92059 in 0x91FD0, the head of the loop that unpacks LZSS (ring of 4096, 18 at most).
; [bp-0x10] bytes made, [bp-0x0a] flags, [bp-0x0e] far pointer to the input, SI bytes left there,
; [bp+6] far pointer to the output, DI place in the ring at +0x12 of the block at [0x1aca],
; which counts the bytes made at +1 and moves the mark at +9 by 1024 when they pass it.
x_92059:
        cmp.w   #3,d4
        bcs     .quick
        movem.l d2-d3/a2-a4/a6,-(a7)
        move.l  $7ffe-$1aca-2(a4),d6
        jsr     near_run
        cmp.l   #4096+$12,d7
        bcs     .none
        lea     -$12(a0),a2             ; ring[k] is the byte at -1-k(a2)
        move.l  -6-2(a5),d6
        jsr     near_run
        cmp.l   #18,d7
        bcs     .none
        move.l  a0,a1
        move.l  d7,a6
        move.l  14-2(a5),d6
        jsr     near_run
        moveq   #0,d2
        move.w  d4,d2
        cmp.l   d7,d2
        bls.s   .src
        move.l  d7,d2
.src    subq.l  #3,d2
        bcs     .none
        move.w  10(a5),d1
        movem.l a0-a1,-(a7)
        move.l  a1,d7
        sub.l   a6,d7
        moveq   #18,d0
        add.l   d0,d7                   ; as long as a1 is not below this, a match fits
        move.l  d7,a6
        move.l  a0,d6
        sub.l   d2,d6                   ; and here three bytes of input
        moveq   #0,d3
        move.w  d5,d3
        neg.l   d3
        lea     (a2,d3.l),a3            ; the ring's next place, for -(a3)
        moveq   #0,d0
        move.w  d1,d2                   ; flags

.token  cmp.l   d6,a0
        bcs     .out
        cmp.l   a6,a1
        bcs     .out
        lsr.w   #1,d2
        btst    #8,d2
        bne.s   .flags
        move.w  #$ff00,d2
        move.b  -(a0),d2
.flags  btst    #0,d2
        beq.s   .match
.byte   move.b  -(a0),d0
        move.b  d0,-(a1)
        move.b  d0,-(a3)
        lea     4096(a3),a4
        cmp.l   a2,a4
        bne.s   .token
        move.l  a2,a3
        bra.s   .token

.match  moveq   #0,d7
        move.b  -(a0),d0
        move.b  -(a0),d7
        moveq   #15,d5
        and.w   d7,d5
        lsl.w   #4,d7
        move.b  d0,d7                   ; bits 4 to 7 stay as bits 8 to 11
        addq.w  #2,d5
        move.w  d7,2(a5)
        move.w  d5,4(a5)
        addq.w  #1,d5                   ; as many
        move.w  d5,6(a5)
        moveq   #0,d3
        move.w  d7,d3
        neg.l   d3
        lea     (a2,d3.l),a4
        add.w   #4096-18,d3
        bmi     .wrap                   ; it goes on at the start of the ring
        lea     4096-18(a3),a4
        cmp.l   a4,a2
        bhi     .wrap
        moveq   #0,d3
        move.w  d7,d3
        neg.l   d3
        lea     (a2,d3.l),a4
        moveq   #18,d1
        sub.w   d5,d1
        move.w  d1,d3
        add.w   d1,d1
        add.w   d3,d1
        jmp     .copy(pc,d1.w*2)
        cnop    0,4
.copy   rept    18
        move.b  -(a4),d0
        move.b  d0,-(a1)
        move.b  d0,-(a3)
        endr
        lea     4096(a3),a4
        cmp.l   a4,a2
        bne     .token
        move.l  a2,a3
        bra     .token

.wrap   move.w  d7,d3
        move.w  d5,d1
        subq.w  #1,d1
.next   and.w   #4095,d3
        neg.w   d3
        move.b  -1(a2,d3.w),d0
        neg.w   d3
        addq.w  #1,d3
        move.b  d0,-(a1)
        move.b  d0,-(a3)
        lea     4096(a3),a4
        cmp.l   a4,a2
        bne.s   .in
        move.l  a2,a3
.in     dbra    d1,.next
        bra     .token

.out
        move.w  d2,10(a5)
        movem.l (a7)+,d6-d7             ; where a0 and a1 began
        sub.l   a0,d6
        beq     .none
        sub.w   d6,d4
        add.w   d6,14(a5)
        moveq   #0,d0
        move.b  (a0),d0
        move.w  d0,20(a5)               ; [bp-0x14] the last byte in
        move.b  (a1),d0
        move.w  d0,8(a5)                ; [bp-8]    the last byte out
        sub.l   a1,d7
        add.w   d7,16(a5)
        add.w   d7,-6(a5)
        move.l  a2,d5
        sub.l   a3,d5
        and.w   #4095,d5
        lea     $12-1(a2),a0            ; the block's first byte
        move.l  -1-3(a0),d0
        add.l   d7,d0
        move.l  d0,-1-3(a0)
        move.l  -9-3(a0),d1
.mark   cmp.l   d1,d0
        bls.s   .marked
        add.l   #$400,d1
        move.l  d1,-9-3(a0)
        bra.s   .mark
.marked movem.l (a7)+,d2-d3/a2-a4/a6
.quick  rts
.none   movem.l (a7)+,d2-d3/a2-a4/a6
        rts

; The compressor of the levels, LZSS with the trees of Haruhiko Okumura's program: the game writes a
; level when it leaves it.  The block at [0x1aca] (static, below 640 KB, in one segment) holds the
; ring at +0x12; for each place k in it the smaller child at +0x1025+2k, the greater one at
; +0x3027+2k (k above 0x1000: the root for a first byte) and the parent at +0x5229+2k; 0x1000 = none.

; a0 = the ring behind its byte 1 (-1-k(a0) is byte k+1), a2 = greater, a3 = smaller, a4 = parent,
; each for (an,-k.w*2); d6 = none.  Changes d7.
lz_tables:
        moveq   #0,d6
        move.w  $7ffe-$1acc(a4),d6
        lsl.l   #4,d6
        moveq   #0,d7
        move.w  $7ffe-$1aca(a4),d7
        add.l   d7,d6
        neg.l   d6
.at     add.l   #G+1-$13,d6
        GREL    .at+2
        move.l  d6,a0
        lea     $13-$1027(a0),a3
        lea     $13-$3029(a0),a2
        lea     $13-$522b(a0),a4
        move.w  #$1000,d6
        rts

; The string at place d2 goes into its tree; the longest match is left at +0x10, its place at +0x0e.
; Changes d0-d5, d7, a1, a5-a6.
lz_insert:
        move.w  d2,-(a7)
        neg.w   d2
        lea     (a0,d2.w),a5            ; -(a5) is byte 1 of the string
        move.w  d6,(a2,d2.w*2)
        move.w  d6,(a3,d2.w*2)
        move.w  #$1001,d1
        moveq   #0,d0
        move.b  (a5),d0
        add.w   d0,d1
        neg.w   d1
        move.b  -1(a5),d2
        moveq   #0,d4                   ; the longest, at d5
.right  move.w  d1,d7
        move.w  (a2,d1.w*2),d1
        cmp.w   d6,d1
        beq     .newr
.look   neg.w   d1                      ; -p
        cmp.b   -1(a0,d1.w),d2
        bne.s   .one
        lea     -1(a0,d1.w),a1
        lea     -1(a5),a6
        moveq   #3,d3
.four   move.l  -(a6),d0                ; bytes 2 to 17
        cmp.l   -(a1),d0
        dbne    d3,.four
        beq     .same
        move.l  (a1),d7                 ; the lowest byte is the first
        neg.w   d3
        lsl.w   #2,d3
        add.w   #14,d3
        cmp.b   d7,d0
        bne.s   .found
        lsr.l   #8,d0
        lsr.l   #8,d7
        addq.w  #1,d3
        cmp.b   d7,d0
        bne.s   .found
        lsr.w   #8,d0
        lsr.w   #8,d7
        addq.w  #1,d3
        cmp.b   d7,d0
        bne.s   .found
        move.b  (a6),d0
        addq.w  #1,d3
        cmp.b   (a1),d0
.found  bcs.s   .less
        cmp.w   d4,d3
        ble.s   .right
        move.w  d3,d4
        move.w  d1,d5
        bra.s   .right
.one    bcs.s   .less1
        tst.w   d4
        bne.s   .right
        moveq   #1,d4
        move.w  d1,d5
        bra.s   .right
.less1  tst.w   d4
        bne.s   .left
        moveq   #1,d4
        move.w  d1,d5
        bra.s   .left
.less   cmp.w   d4,d3
        ble.s   .left
        move.w  d3,d4
        move.w  d1,d5
.left   move.w  d1,d7
        move.w  (a3,d1.w*2),d1
        cmp.w   d6,d1
        bne.s   .look
        lea     (a3,d7.w*2),a1
        bra.s   .new
.newr   lea     (a2,d7.w*2),a1
.new    move.w  (a7)+,d2
        move.w  d2,(a1)
        neg.w   d2
        neg.w   d7
        move.w  d7,(a4,d2.w*2)
        move.w  d4,1(a0)
        beq.s   .none
        neg.w   d5
        move.w  d5,3(a0)
.none   rts

.same   move.w  (a7)+,d2                ; it takes the place of p, whose string is the same
        move.w  d1,d5
        neg.w   d5
        move.w  d5,3(a0)
        move.w  #18,1(a0)
        move.w  d2,d3
        neg.w   d3
        move.w  (a3,d1.w*2),d7
        move.w  d7,(a3,d3.w*2)
        neg.w   d7
        move.w  (a2,d1.w*2),d0
        move.w  d0,(a2,d3.w*2)
        neg.w   d0
        move.w  (a4,d1.w*2),d4
        move.w  d4,(a4,d3.w*2)
        move.w  d2,(a4,d7.w*2)
        move.w  d2,(a4,d0.w*2)
        move.w  (a4,d1.w*2),d4
        neg.w   d4
        cmp.w   (a2,d4.w*2),d5
        beq.s   .r
        move.w  d2,(a3,d4.w*2)
        move.w  d6,(a4,d1.w*2)
        rts
.r      move.w  d2,(a2,d4.w*2)
        move.w  d6,(a4,d1.w*2)
        rts

; Place d5 leaves its tree.  Changes d0-d4, d7.
lz_delete:
        move.w  d5,d1
        neg.w   d1
        cmp.w   (a4,d1.w*2),d6
        beq     .out
        move.w  (a3,d1.w*2),d2          ; the smaller child
        move.w  (a2,d1.w*2),d3
        cmp.w   d6,d3
        beq.s   .put
        cmp.w   d6,d2
        bne.s   .both
        move.w  d3,d2
        bra.s   .put
.both   move.w  d2,d0
        neg.w   d0
        cmp.w   (a2,d0.w*2),d6
        beq.s   .top
.down   move.w  (a2,d0.w*2),d2          ; the greatest of the smaller ones
        move.w  d2,d0
        neg.w   d0
        cmp.w   (a2,d0.w*2),d6
        bne.s   .down
        move.w  (a3,d0.w*2),d4
        move.w  (a4,d0.w*2),d7
        neg.w   d7
        move.w  d4,(a2,d7.w*2)
        neg.w   d4
        neg.w   d7
        move.w  d7,(a4,d4.w*2)
        move.w  (a3,d1.w*2),d4
        move.w  d4,(a3,d0.w*2)
        neg.w   d4
        move.w  d2,(a4,d4.w*2)
.top    move.w  (a2,d1.w*2),d3
        move.w  d3,(a2,d0.w*2)
        neg.w   d3
        move.w  d2,(a4,d3.w*2)
.put    move.w  d2,d0
        neg.w   d0
        move.w  (a4,d1.w*2),d7
        move.w  d7,(a4,d0.w*2)
        neg.w   d7
        cmp.w   (a2,d7.w*2),d5
        beq.s   .r
        move.w  d2,(a3,d7.w*2)
        move.w  d6,(a4,d1.w*2)
        rts
.r      move.w  d2,(a2,d7.w*2)
        move.w  d6,(a4,d1.w*2)
.out    rts

; DOS: 0x91B90, insert(place)
n_91b90:
        movem.l d4-d5/a2-a6,-(a7)
        move.w  -2(a6),d2
        bsr     lz_tables
        bsr     lz_insert
        movem.l (a7)+,d4-d5/a2-a6
        rts

; DOS: 0x91DCC, delete(place)
n_91dcc:
        movem.l d4-d5/a2-a4,-(a7)
        move.w  -2(a6),d5
        bsr     lz_tables
        bsr     lz_delete
        movem.l (a7)+,d4-d5/a2-a4
        rts

; DOS: 0x925E7 in 0x92325, the head of the loop that takes the bytes of a match in: SI of [bp-8] are,
; [bp+0x12] are left at the far pointer [bp+6]; DI is the place of the oldest string, [bp-6] of the
; newest; [bp-2] and [bp-0x0e] keep the last byte.
x_925e7:
        movem.l d0-d3/a2-a6,-(a7)
        move.w  8(a5),d3
        sub.w   d4,d3
        ble     .none
        move.w  -18(a5),d2
        beq     .none
        cmp.w   d2,d3
        bls.s   .some
        move.w  d2,d3
.some   move.l  -6-2(a5),d6
        jsr     near_run
        moveq   #0,d2
        move.w  d3,d2
        cmp.l   d7,d2
        bhi     .none
        sub.w   d3,-18(a5)
        add.w   d3,-6(a5)
        add.w   d3,d4
        move.w  6(a5),d2
        movem.l d4/a5,-(a7)
        move.w  d3,-(a7)
        move.l  a0,a5                   ; the input, for -(a5)
        bsr     lz_tables
.byte   move.w  d2,-(a7)
        bsr     lz_delete
        moveq   #0,d0
        move.b  -(a5),d0
        move.w  d5,d1
        neg.w   d1
        move.b  d0,(a0,d1.w)
        cmp.w   #17,d5
        bge.s   .in
        move.b  d0,-4096(a0,d1.w)       ; its first 17 bytes are behind its end again
.in     addq.w  #1,d5
        and.w   #4095,d5
        move.w  (a7)+,d2
        addq.w  #1,d2
        and.w   #4095,d2
        move.w  d2,-(a7)
        move.w  d5,-(a7)
        move.w  d0,-(a7)
        move.l  a5,-(a7)
        bsr     lz_insert
        move.l  (a7)+,a5
        move.w  (a7)+,d0
        move.w  (a7)+,d5
        move.w  (a7)+,d2
        subq.w  #1,(a7)
        bne.s   .byte
        addq.l  #2,a7
        movem.l (a7)+,d4/a5
        move.w  d2,6(a5)
        move.w  d0,2(a5)
        move.w  d0,14(a5)
.none   movem.l (a7)+,d0-d3/a2-a6
        rts
