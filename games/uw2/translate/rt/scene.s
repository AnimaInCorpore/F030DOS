; The compiled code that makes the view's list of commands for the 3D engine: its most frequent small parts,
; by hand.  All are asmunits.SHORTCUTS: called at the head of a block or a function, before the translation
; of it.  They either do all of it, in the program's memory byte for byte (lock.py compares), or nothing.
; Target: MC68030.
;
; At the entry of a far function its arguments lie below a6: [bp+6] is the word at -2(a6), [bp+8] at -4(a6).

WORD    macro                           ; a word and a byte of DGROUP
        \1.w    $7ffe-\2(a4),\3
        endm
BYTE    macro
        \1.b    $7fff-\2(a4),\3
        endm
DSEA    macro                           ; \1.w an offset in DGROUP, \2 -> the host address of the byte there; d7
        move.w  #$7fff,d7
        sub.w   \1,d7
        lea     (a4,d7.w),\2
        endm
FARP    macro                           ; the far pointer in d6 -> \1 the host address of its byte; \2: expanded memory.  d6 d7
        moveq   #0,d7
        move.w  d6,d7
        clr.w   d6
        swap    d6
        lsl.l   #4,d6
        cmp.l   #$e0000,d6
        bcc     \2
        add.l   d7,d6
        move.l  #G,\1
        sub.l   d6,\1
        endm

; ---- cells of the map with nothing to draw ----------------------------------------------------
; 0x2325F goes along a row of cells, from both sides to the middle, and calls 0x23A39 for each.  Nearly all are
; out of sight: seen before, no bit 7 in the word at [0x2C64], nothing waiting to be drawn there (0x3265B).  Over those.
; d4 = si the cell, d5 = di from one to the next.  DOS: 0x2338A to 0x233B6, with 0x23A39 and 0x3265B
x_233b1:
        movem.l d0-d2/d5/a2,-(a7)
        WORD  move,$2c5a,d0
        cmp.w   #$10,d0
        bge     .out
        moveq   #0,d2
        bsr     cell_first
        beq     .out
.cell   move.w  d4,d6
        and.w   #$f000,d6
        bne     .over
        tst.b   (a0)
        bmi     .stop
        tst.b   (a1)
        beq     .stop
        tst.w   (a2)
        bne     .stop
.over   addq.w  #1,d2
        subq.l  #2,a0
        lea     -18(a2),a2
        sub.l   d5,a1
        add.w   d5,d4
        addq.w  #1,d0
        cmp.w   #$10,d0
        blt     .cell
.stop   move.w  d0,$7ffe-$2c5a(a4)
        add.w   d2,d2
        add.w   d2,$7ffe-$2c64(a4)
        add.w   d2,d2
        muls.w  d5,d2
        add.w   d2,$7ffe-$2f6c(a4)
.out    movem.l (a7)+,d0-d2/d5/a2
        rts
; the other way.  DOS: 0x233FF to 0x2342B
x_23426:
        movem.l d0-d2/d5/a2,-(a7)
        WORD  move,$2c5a,d0
        cmp.w   #$10,d0
        ble     .out
        moveq   #0,d2
        bsr     cell_first
        beq     .out
.cell   move.w  d4,d6
        and.w   #$f000,d6
        bne     .over
        tst.b   (a0)
        bmi     .stop
        tst.b   (a1)
        beq     .stop
        tst.w   (a2)
        bne     .stop
.over   addq.w  #1,d2
        addq.l  #2,a0
        lea     18(a2),a2
        add.l   d5,a1
        sub.w   d5,d4
        subq.w  #1,d0
        cmp.w   #$10,d0
        bgt     .cell
.stop   move.w  d0,$7ffe-$2c5a(a4)
        add.w   d2,d2
        sub.w   d2,$7ffe-$2c64(a4)
        add.w   d2,d2
        muls.w  d5,d2
        sub.w   d2,$7ffe-$2f6c(a4)
.out    movem.l (a7)+,d0-d2/d5/a2
        rts
; d0 the column -> a0 its word, a1 "seen" of the cell d4, a2 how many things wait there; d5 long.  Z: something waits
cell_first:
        WORD  tst,$2f9e
        bne     .none
        WORD  move,$2c66,d6
        cmp.w   #$7618,d6
        bne     .none
        WORD  move,$2c64,d6
        DSEA    d6,a0
        move.w  #$7fff-$36ec,d7
        sub.w   d4,d7
        lea     (a4,d7.w),a1
        move.w  d0,d6
        mulu.w  #18,d6
        neg.w   d6
        lea     $7ffe-$30e6(a4,d6.w),a2
        ext.l   d5
        moveq   #1,d6
        rts
.none   moveq   #0,d6
        rts

; ---- corners ----------------------------------------------------------------------------------
; A corner of the scene goes to the list: command 0x5B, x y z in eighths of a cell, its number.
VERTEX  macro                           ; a0 the list; bytes d0 x (from the eye's cell), d1 y, d3 z; d2 the number; d7
        move.w  #$b6,-(a0)
        move.b  d1,d7
        lsl.b   #3,d7
        lsl.w   #8,d7
        move.b  d0,d7
        lsl.b   #3,d7
        move.w  d7,-(a0)
        move.b  d2,d7
        lsl.w   #8,d7
        move.b  d3,d7
        add.b   d7,d7
        move.w  d7,-(a0)
        addq.w  #1,d2
        endm
; DOS: 0x22D09(x, y, z) -> ax the number
x_22d09:
        move.l  $7ffc-$8710(a4),d6
        FARP    a0,.rts
        addq.l  #1,a0
        move.w  #$b6,-(a0)
        move.b  -3(a6),d7
        lsl.b   #3,d7
        lsl.w   #8,d7
        move.b  -1(a6),d7
        sub.b   #$10,d7
        lsl.b   #3,d7
        move.w  d7,-(a0)
        WORD  move,$2f62,d0
        move.w  d0,d1
        move.b  d0,d7
        lsl.w   #8,d7
        move.b  -5(a6),d7
        add.b   d7,d7
        move.w  d7,-(a0)
        addq.w  #6,$7ffe-$8710(a4)
        addq.w  #1,$7ffe-$2f62(a4)
        addq.l  #4,a7
.rts    rts
; A cell that is in sight: its height, its material, its shape, and whether the eye is on the side of its slope that shows.
; It goes on at 0x23BEE, or at 0x23C8A without a floor.  Locals: [bp-1] height, [bp-9] shape 0 to 3 or 4 for a level
; floor, [bp-0xC] its heights, [bp-0x13] whether there is one, [bp-0x19] material.  DOS: 0x23A7A
x_23a7a:
        move.l  $7ffc-$2f6c(a4),d6
        FARP    a0,.rts
        move.l  $7ffc-$2c64(a4),d6
        FARP    a1,.rts
        addq.l  #4,a7
        move.w  #$c8,$7ffe-$2f62(a4)
        moveq   #0,d0
        move.b  (a0),d0
        moveq   #15,d1
        and.w   d0,d1                   ; what stands there
        lsr.w   #4,d0
        move.b  d0,2(a5)
        moveq   #15,d2
        and.b   -1(a1),d2
        move.b  d2,$7fff-$2f6a(a4)
        cmp.w   #8,d2
        bcc.s   .given
        moveq   #$3c,d6
        and.b   -1(a0),d6
        lsr.w   #1,d6
        move.w  #$7fff+$7e88,d7
        sub.w   d6,d7
        moveq   #-64,d6                 ; C0
        and.b   (a4,d7.w),d6
        or.b    d6,d1
        bra.s   .kind
.given  move.w  #$7fff,d7
        sub.w   -6(a5),d7
        move.b  (a4,d7.w),d6
        bne.s   .known
        move.w  #$7fff-$5e6,d7
        sub.w   d1,d7
        move.b  (a4,d7.w),d6
.known  move.b  d6,d1
.kind   move.b  d1,$19+1(a5)
        moveq   #$44,d1
        and.w   8(a5),d1
        subq.w  #4,d1
        bne.s   .level
        moveq   #3,d1
        and.b   9(a5),d1
        bra.s   .shape
.level  moveq   #4,d1
.shape  move.b  d1,9+1(a5)
        move.w  d1,d6
        lsl.w   #2,d6
        add.w   #$578,d6
        move.w  d6,12(a5)
        moveq   #-2,d4
        sub.w   a5,d4                   ; si
        move.l  $7ffc-$2158(a4),d6      ; the eye
        FARP    a0,.far
        subq.l  #1,a0                   ; words
        cmp.w   #4,d1
        bne.s   .slope
        add.w   d0,d0
        move.w  #$7ffe-$186a,d7
        sub.w   d0,d7
        move.w  -$e(a0),d0
        cmp.w   (a4,d7.w),d0
        sgt     d0
        neg.b   d0
        bra.s   .shown
.slope  move.w  12(a5),d6
        move.w  #$7fff,d7
        sub.w   d6,d7
        moveq   #0,d6
        move.b  (a4,d7.w),d6
        add.w   d6,d0
        add.w   d0,d0
        move.w  #$7ffe-$186a,d7
        sub.w   d0,d7
        move.w  (a4,d7.w),d0
        sub.w   -$e(a0),d0              ; how far above the eye
        mulu.w  #3,d1
        move.w  #$7fff-$5da,d7
        sub.w   d1,d7
        lea     (a4,d7.w),a1            ; the slope's direction
        move.b  -1(a1),d6
        ext.w   d6
        muls.w  d6,d0
        WORD  move,$2c5a,d3
        sub.w   #$10,d3
        lsl.w   #8,d3
        sub.w   -$a(a0),d3
        move.b  (a1),d6
        ext.w   d6
        muls.w  d6,d3
        WORD  move,$2c5c,d2
        lsl.w   #8,d2
        sub.w   -$12(a0),d2
        move.b  -2(a1),d6
        ext.w   d6
        muls.w  d6,d2
        add.w   d2,d3
        add.w   d0,d3
        slt     d0
        neg.b   d0
.shown  and.w   #1,d0
        move.b  d0,$13+1(a5)
        move.b  #$e0,$7fff-$2f84(a4)
        tst.w   d0
        beq     .none
        jmp     x_23bee_in
.none   jmp     L23c8a
.rts    rts
.far    illegal
; Four of them for a cell's floor; their numbers go to the bytes before si.  It goes on at 0x23C6C.  DOS: 0x23BEE
x_23bee_in:
        bsr.s   x_23bee
        jmp     L23bee
x_23bee:
        move.l  $7ffc-$8710(a4),d6
        FARP    a0,.rts
        addq.l  #1,a0
        movem.l d0-d5/a2,-(a7)
        move.w  12(a5),d6               ; heights of this shape of cell
        DSEA    d6,a2
        move.b  2(a5),d4                ; height of the cell: [bp-1]
        BYTE  move,$2c5a,d0
        sub.b   #$10,d0
        BYTE  move,$2c5c,d1
        addq.b  #1,d1
        WORD  move,$2f62,d2
        move.b  -2(a2),d3
        add.b   d4,d3
        VERTEX
        addq.b  #1,d0
        move.b  -3(a2),d3
        add.b   d4,d3
        VERTEX
        subq.b  #1,d1
        move.b  -1(a2),d3
        add.b   d4,d3
        VERTEX
        subq.b  #1,d0
        move.b  (a2),d3
        add.b   d4,d3
        VERTEX
        move.w  d2,$7ffe-$2f62(a4)
        move.w  18(a7),d6               ; si
        DSEA    d6,a1
        subq.b  #1,d2                   ; the byte at si - 1 is at 1(a1)
        move.b  d2,1(a1)
        subq.b  #1,d2
        move.b  d2,2(a1)
        subq.b  #1,d2
        move.b  d2,3(a1)
        subq.b  #1,d2
        move.b  d2,4(a1)
        add.w   #24,$7ffe-$8710(a4)
        movem.l (a7)+,d0-d5/a2
        addq.l  #4,a7
        jmp     L23c6c
.rts    rts
; Four for a wall of it: from the heights at [bp-0x1A], [bp-0x1B] down to the cell's.  It goes on at 0x23F1F.  DOS: 0x23E92
x_23e92:
        move.l  $7ffc-$8710(a4),d6
        FARP    a0,.rts
        addq.l  #1,a0
        movem.l d0-d5/a2-a3,-(a7)
        DSEA    d5,a3                   ; di: which cells, and which heights of them
        move.w  12(a5),d6
        DSEA    d6,a2
        move.b  2(a5),d4
        BYTE  move,$2c5a,d5
        sub.b   #$10,d5
        WORD  move,$2f62,d2
        move.b  (a3),d0
        add.b   d5,d0
        BYTE  move,$2c5c,d1
        add.b   -1(a3),d1
        move.b  $1a+1(a5),d3
        VERTEX
        move.b  -3(a3),d0
        add.b   d5,d0
        BYTE  move,$2c5c,d1
        add.b   -4(a3),d1
        move.b  $1b+1(a5),d3
        VERTEX
        moveq   #0,d6
        move.b  -5(a3),d6
        neg.w   d6
        move.b  (a2,d6.w),d3
        add.b   d4,d3
        VERTEX
        move.b  (a3),d0
        add.b   d5,d0
        BYTE  move,$2c5c,d1
        add.b   -1(a3),d1
        moveq   #0,d6
        move.b  -2(a3),d6
        neg.w   d6
        move.b  (a2,d6.w),d3
        add.b   d4,d3
        VERTEX
        move.w  d2,$7ffe-$2f62(a4)
        move.w  18(a7),d6
        DSEA    d6,a1
        subq.b  #1,d2
        move.b  d2,1(a1)
        subq.b  #1,d2
        move.b  d2,2(a1)
        subq.b  #1,d2
        move.b  d2,3(a1)
        subq.b  #1,d2
        move.b  d2,4(a1)
        add.w   #24,$7ffe-$8710(a4)
        movem.l (a7)+,d0-d5/a2-a3
        addq.l  #4,a7
        jmp     L23f1f
.rts    rts

; ---- things -------------------------------------------------------------------------------------
; Where the thing lies whose number is in the word at a far pointer -> dx:ax, or 0.  DOS: 0x2C2F9
x_2c2f9:
        move.l  -4(a6),d6
        beq     .none
        FARP    a0,.rts
        move.w  -1(a0),d0
        lsr.w   #6,d0
        beq     .none
        cmp.w   #$100,d0
        bcc     .small
        mulu.w  #27,d0
        WORD  add,$2578,d0
        WORD  move,$257a,d3
        addq.l  #4,a7
        rts
.small  sub.w   #$100,d0
        lsl.w   #3,d0
        WORD  add,$25a6,d0
        WORD  move,$25a8,d3
        addq.l  #4,a7
.rts    rts
.none   moveq   #0,d0
        moveq   #0,d3
        addq.l  #4,a7
        rts
; the same by its number.  DOS: 0x2C3AC
x_2c3ac:
        move.w  -2(a6),d0
        beq     .none
        cmp.w   #$100,d0
        bge     .small
        muls.w  #27,d0
        WORD  add,$2578,d0
        WORD  move,$257a,d3
        addq.l  #4,a7
        rts
.small  lsl.w   #3,d0
        WORD  add,$25a6,d0
        add.w   #$f800,d0
        WORD  move,$25a8,d3
        addq.l  #4,a7
        rts
.none   moveq   #0,d0
        moveq   #0,d3
        addq.l  #4,a7
        rts
; is it one of those with 27 bytes?  -> al.  DOS: 0x2C4C2
x_2c4c2:
        move.w  -2(a6),d0
        tst.l   -4(a6)
        beq     .no
        cmp.w   $7ffe-$25a6(a4),d0
        bcc     .no
        move.b  #1,d0
        addq.l  #4,a7
        rts
.no     clr.b   d0
        addq.l  #4,a7
        rts
; Where in its cell it stands, turned as the player looks: three bytes at si + 1.  DOS: 0x3257E(si, far thing)
x_3257e:
        move.l  -6(a6),d6
        FARP    a0,.rts
        movem.l d2/d4,-(a7)
        move.w  -3(a0),d0               ; its place: 3 bits for x, 3 for y, 7 for the height
        move.w  -2(a6),d6
        DSEA    d6,a1
        move.b  d0,d1
        and.b   #$7f,d1
        move.b  d1,-3(a1)
        BYTE  move,$2b42,d1
        ext.w   d1
        move.w  d1,d3
        lsl.w   #4,d1
        move.w  d0,d2
        lsr.w   #8,d2
        lsr.w   #5,d2
        add.w   d2,d2
        add.w   d2,d1                   ; for x
        addq.w  #1,d3
        and.w   #3,d3
        lsl.w   #4,d3
        and.w   #$1c00,d0
        lsr.w   #8,d0
        lsr.w   #1,d0
        add.w   d0,d3
        neg.w   d1
        neg.w   d3
        lea     $7fff-$6fe(a4),a0
        move.b  (a0,d1.w),d0
        add.b   (a0,d3.w),d0
        move.b  d0,-1(a1)
        subq.l  #1,a0
        move.b  (a0,d1.w),d0
        add.b   (a0,d3.w),d0
        move.b  d0,-2(a1)
        movem.l (a7)+,d2/d4
        addq.l  #4,a7
.rts    rts

; One thing of those that stand in a cell: where it is in the scene, and how bright.  It goes on at 0x32BF3, with the
; call that draws it.  DOS: 0x32A64 to 0x32BEE with 0x2C3AC, 0x2C4C2 and 0x2506F
x_32a64:
        BYTE  tst,$2f5c
        bne     .rts
        move.l  $7ffc-$2158(a4),d6
        FARP    a1,.rts
        move.w  $7ffe-$25a8(a4),d6      ; not in expanded memory
        cmp.w   #$e000,d6
        bcc     .rts
        movem.l d0-d3/d5/a2,-(a7)
        move.w  10(a5),d6
        move.w  #$7fff-$2fb1,d7
        sub.w   d6,d7
        move.b  (a4,d7.w),d4
        ext.w   d4                      ; si: which
        move.w  d4,d7
        add.w   d7,d7
        neg.w   d7
        move.w  $7ffe-$333e(a4,d7.w),d0 ; its number
        beq     .zero
        cmp.w   #$100,d0
        bge     .small
        muls.w  #27,d0
        WORD  add,$2578,d0
        WORD  move,$257a,d3
        bra     .have
.zero   moveq   #0,d3
        bra     .have
.small  lsl.w   #3,d0
        WORD  add,$25a6,d0
        add.w   #$f800,d0
        WORD  move,$25a8,d3
.have   move.w  d0,4(a5)                ; [bp-4], [bp-2]
        move.w  d3,2(a5)
        moveq   #0,d6
        move.w  d3,d6
        lsl.l   #4,d6
        moveq   #0,d7
        move.w  d0,d7
        add.l   d7,d6
        move.l  #G,a0
        sub.l   d6,a0
        move.w  d4,d7
        lsl.w   #2,d7
        neg.w   d7
        WORD  move,$2c5a,d1
        sub.w   #$10,d1
        lsl.w   #8,d1
        move.b  $7fff-$2fee(a4,d7.w),d2
        ext.w   d2
        lsl.w   #5,d2
        add.w   d2,d1
        add.w   #$10,d1
        move.w  d1,$7ffe-$3338(a4)
        WORD  move,$2c5c,d2
        lsl.w   #8,d2
        move.b  $7fff-$2fef(a4,d7.w),d5
        ext.w   d5
        lsl.w   #5,d5
        add.w   d5,d2
        add.w   #$10,d2
        move.w  d2,$7ffe-$333c(a4)
        move.w  -1(a0),d5
        and.w   #$1c0,d5
        cmp.w   #$40,d5
        beq     .low
        move.w  d3,d6                   ; 0x2C4C2: one of those with 27 bytes
        or.w    d0,d6
        beq     .low
        cmp.w   $7ffe-$25a6(a4),d0
        bcc     .low
        move.w  -$f-1(a0),d5
        bra     .high
.low    moveq   #$7f,d5
        and.b   -2(a0),d5
        lsl.w   #3,d5
.high   move.w  d5,$7ffe-$333a(a4)
        moveq   #0,d6                   ; how far from the eye, in 1/8 cells
        move.b  -$a(a1),d6
        sub.w   d6,d1
        asr.w   #5,d1
        muls.w  d1,d1
        moveq   #0,d6
        move.b  -$12(a1),d6
        sub.w   d6,d2
        asr.w   #5,d2
        muls.w  d2,d2
        add.w   d2,d1
        sub.w   -$e-1(a1),d5
        asr.w   #5,d5
        muls.w  d5,d5
        add.w   d5,d1
        tst.w   d1
        ble     .near
        cmp.w   #$100,d1                ; the root as DOS has it: five steps from a fixed start
        bcs     .byte
        moveq   #$40,d2
        moveq   #5-1,d5
.step   moveq   #0,d6
        move.w  d1,d6
        divu.w  d2,d6
        add.w   d6,d2
        roxr.w  #1,d2
        dbra    d5,.step
        bra     .root
.byte   moveq   #4,d2
        moveq   #5-1,d5
.bstep  moveq   #0,d6
        move.w  d1,d6
        divu.w  d2,d6
        add.b   d6,d2
        roxr.b  #1,d2
        dbra    d5,.bstep
        bra     .root
.near   moveq   #0,d2
.root   move.w  d2,$18(a5)
        muls.w  G-(GFXD+$64c+1),d2
        asr.w   #6,d2
        add.w   G-(GFXD+$650+1),d2
        bpl     .plus
        moveq   #0,d2
.plus   move.w  d2,$1a(a5)
        add.b   G-(GFXD+$64e),d2
        cmp.b   #$e,d2
        bls     .bright
        moveq   #$e,d2
.bright move.b  d2,$7fff-$2fb0(a4)
        movem.l (a7)+,d0-d3/d5/a2
        addq.l  #4,a7
        jmp     L32bf3
.rts    rts

; ---- what can be seen ---------------------------------------------------------------------------
; words of the map's flags are cleared up to the first that is seen: [bp-2] to [bx+0x2B5D].  DOS: 0x30CC5
x_30cd3:
        move.w  4(a5),d6
        DSEA    d6,a0
        move.b  (a0),d6
        ext.w   d6
        muls.w  #17,d6
        neg.w   d6
        move.w  $7ffe-$2b5d(a4,d6.w),d6
        bra     clear_words
; the rest of the row, up to di.  DOS: 0x30D08
x_30d16:
        move.w  d5,d6
clear_words:                            ; bytes 0 from [bp-2] on, every second one, below d6
        move.w  2(a5),d7
        cmp.w   d7,d6
        bls     .rts
        move.l  d0,a1
        move.w  d7,d0
        move.w  #$7fff,d7
        sub.w   d0,d7
        lea     (a4,d7.w),a0
.word   clr.b   (a0)
        subq.l  #2,a0
        addq.w  #2,d0
        cmp.w   d0,d6
        bhi     .word
        move.w  d0,2(a5)
        move.l  a1,d0
.rts    rts

; The end of a ray moves on by one cell, to one side: can it be seen past the walls and steps there?  Writes the cell's
; two bytes of flags -> al.  DOS: 0x301DA(si, which side, a wall), with 0x3018E and 0x301B4
;
; a2 the ray's 17 bytes, a3 the cell's in the map, a5 how such a cell is seen from here, a0 what its kind has
SIDE    macro                           ; \1 bit of d4, \2 the neighbour, \3 a wall there, \4 a slope's kind, \5 bit for d5
        moveq   #\1,d6
        and.w   d4,d6
        beq     .s\@
        moveq   #0,d0
        ifc     "\2","-a6"
        move.w  a6,d7
        neg.w   d7
        move.b  (a3,d7.w),d0
        else
        move.b  (a3,\2.w),d0
        endc
        moveq   #15,d6
        and.w   d0,d6
        neg.w   d6
        moveq   #0,d7
        move.b  (a5,d6.w),d7            ; its kind
        move.w  d7,d6
        neg.w   d6
        move.b  (a0,d6.w),d1
        moveq   #\3,d6
        and.b   d1,d6
        bne     .s\@
        lsr.w   #4,d0                   ; its height
        btst    #5,d1
        beq     .f\@
        addq.w  #1,d0
.f\@:  cmp.w   #\4,d7
        bne     .g\@
        subq.w  #1,d0
.g\@:  move.w  d2,d6                   ; and this one's
        cmp.w   #\4,d3
        bne     .h\@
        addq.w  #1,d6
.h\@:  cmp.w   d7,d3
        bne     .i\@
        cmp.w   #1,d3
        beq     .i\@
        addq.w  #1,d6
.i\@:  cmp.w   d6,d0
        bhi     .j\@
        sub.w   #\1,d4
        bra     .s\@
.j\@:  add.w   #\5,d5
.s\@:
        endm
x_301da:
        move.w  -2(a6),d6
        DSEA    d6,a0
        move.l  -9-3(a0),d6
        FARP    a1,.rts
        movem.l d2/d4-d5/a2-a3/a5-a6,-(a7)
        move.l  a0,a2
        move.l  a1,a3
        move.w  -$d-1(a2),d6            ; its word of flags
        DSEA    d6,a1
        moveq   #15,d5
        and.b   -1(a1),d5
        BYTE  move,$2b42,d1
        ext.w   d1                      ; which way the player looks
        move.w  d1,d2
        add.w   d2,d2
        add.w   d1,d2
        add.w   d2,d2
        neg.w   d2
        movem.w $7ffe-$434(a4,d2.w),d0/d6 ; to the next one ahead, and at the side; signs extended
        lsl.l   #2,d0
        neg.l   d0
        move.l  d0,a1
        lsl.l   #2,d6
        neg.l   d6
        move.l  d6,a6
        lsl.w   #4,d1
        move.w  #$7fff-$452,d6
        sub.w   d1,d6
        lea     (a4,d6.w),a5
        lea     $7fff-$1b9c(a4),a0
        moveq   #0,d2
        move.b  (a3),d2
        moveq   #15,d6
        and.w   d2,d6
        neg.w   d6
        moveq   #0,d3
        move.b  (a5,d6.w),d3            ; its kind
        lsr.w   #4,d2                   ; its height
        moveq   #0,d0                   ; which way the ray goes
        move.b  -5(a2),d6
        beq     .way
        ext.w   d6
        bpl     .right
        neg.w   d6
        moveq   #-1,d0
.right  addq.w  #2,d0
        move.b  -7(a2),d7
        ext.w   d7
        bpl     .plus
        neg.w   d7
.plus   cmp.w   d7,d6
        blt     .way
        beq     .equal
        addq.w  #2,d0
        bra     .way
.equal  addq.w  #4,d0
.way    move.w  d3,d6
        lsl.w   #3,d6
        sub.w   d3,d6
        add.w   d0,d6
        neg.w   d6
        moveq   #0,d4
        move.b  $7fff-$493(a4,d6.w),d4
        beq     .hidden
        SIDE    $10,a1,8,6,$20
        SIDE    $20,a6,2,8,$40
        SIDE    8,-a6,4,9,$10
        move.w  -$d-1(a2),d6
        DSEA    d6,a1
        move.b  d4,(a1)
        move.b  d5,-1(a1)
        move.l  24(a7),a6
        tst.b   -3(a6)
        beq     .no
        BYTE  move,$2b42,d1
        ext.w   d1
        move.w  d1,d2
        add.w   d2,d2
        add.w   d1,d2
        add.w   d2,d2
        neg.w   d2
        move.w  $7ffe-$434(a4,d2.w),d6
        lsl.w   #2,d6
        neg.w   d6
        moveq   #15,d7
        and.b   (a3,d6.w),d7
        neg.w   d7
        moveq   #0,d6
        move.b  (a5,d7.w),d6
        neg.w   d6
        moveq   #8,d0
        and.b   (a0,d6.w),d0
        neg.w   d3
        move.b  (a0,d3.w),d1            ; what this cell's kind has
        moveq   #$10,d4
        and.w   d1,d4
        move.b  -5(a6),d7
        ext.w   d7
        cmp.w   d0,d7
        bne     .other
        lea     $7ffe-$523(a4),a1
        cmp.w   #8,d7
        bne     .first
        subq.l  #2,a1
.first  cmp.w   (a1),d4
        beq     .on
.other  btst    #0,d1
        beq     .no
        lea     $7ffe-$523(a4),a1
        tst.w   d7
        bne     .second
        subq.l  #2,a1
.second cmp.w   (a1),d4
        bne     .no
.on     move.w  $7ffe-$432(a4,d2.w),d6
        lsl.w   #2,d6
        cmp.b   #1,-3(a6)
        bne     .back
        addq.b  #1,-5(a2)
        add.w   d6,-9-1(a2)
        addq.w  #2,-$d-1(a2)
        clr.b   -6(a2)
        bra     .yes
.back   subq.b  #1,-5(a2)
        sub.w   d6,-9-1(a2)
        subq.w  #2,-$d-1(a2)
        st      -6(a2)
.yes    moveq   #1,d0
        bra     .end
.hidden move.w  -$d-1(a2),d6
        DSEA    d6,a1
        clr.b   (a1)
.no     moveq   #0,d0
.end    movem.l (a7)+,d2/d4-d5/a2-a3/a5-a6
        addq.l  #4,a7
.rts    rts
