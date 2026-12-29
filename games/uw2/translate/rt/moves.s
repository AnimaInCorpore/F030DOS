; How things and creatures move: the most frequent parts of the compiled code for it, by hand.  As in
; rt/scene.s, whose macros are used here, all are asmunits.SHORTCUTS: they do all of a function or of a loop,
; in the program's memory byte for byte (lock.py compares), or nothing.  Target: MC68030.
;
; A cell of the map has 4 bytes: kind (4 bits) and height (4), ground (4 of bits 2 to 5 of the second
; byte), and in a word the number of its first thing.  Kinds: 0 solid, 1 open, 2 to 5 half of it is, 6 to 9 a slope.

DGSEG   equ     $7618                   ; DGROUP's segment

; the cell at x d1, y d0 -> d6 far pointer, 0 outside.  Changes d0 d7
cell_at move.w  d0,d6
        and.w   #$ffc0,d6
        move.w  d1,d7
        and.w   #$ffc0,d7
        add.w   d7,d6
        bne.s   .none
        lsl.w   #6,d0
        add.w   d1,d0
        lsl.w   #2,d0
        move.l  $7ffe-$188e(a4),d6
        add.w   d0,d6
        rts
.none   moveq   #0,d6
        rts

; DOS: 0x33BFA(x, y) -> dx:ax
x_33bfa:
        move.w  -4(a6),d0
        move.w  -2(a6),d3
        move.w  d0,d6
        and.w   #$ffc0,d6
        move.w  d3,d7
        and.w   #$ffc0,d7
        add.w   d7,d6
        bne.s   .none
        lsl.w   #6,d0
        add.w   d3,d0
        lsl.w   #2,d0
        WORD  add,$188c,d0
        WORD  move,$188e,d3
        addq.l  #4,a7
        rts
.none   moveq   #0,d0
        moveq   #0,d3
        addq.l  #4,a7
        rts

; ---- the ground under a thing ------------------------------------------------------------------
; 0x2A8F0(byte: how high it can step) looks at the ground under the thing that moves (its record is at [2552]):
; under its middle and its four corners.  0x2540: a word for each of the nine cells around it, 0x1111 if it was not looked
; at; 0x2554: for each corner, and the middle, the number of its cell, its place in it and a word of findings

; a word for the cell at a0, number d1 -> d0 and there (a3 the list).  Changes d6 d7
cell_in move.b  -1(a0),d6
        lsr.b   #1,d6
        and.w   #$1e,d6
        move.w  #$7ffe-$8178,d7
        sub.w   d6,d7
        move.w  (a4,d7.w),d6
        and.w   #$c0,d6
        lsl.w   #2,d6
        moveq   #0,d0
        move.b  (a0),d0
        or.w    d6,d0
        move.w  d1,d7
        add.w   d7,d7
        neg.w   d7
        move.w  d0,(a3,d7.w)
        rts

; how high is the ground (d0 the word of its cell) at the corner a1?  -> d1, $80 where there is none; d2 = 1 in a cell
; that is only half there.  Changes d3 d6 d7.  DOS: 0x2A579
ground  moveq   #0,d2
        move.w  d0,d1
        and.w   #$f0,d1
        lsr.w   #1,d1
        moveq   #15,d6
        and.w   d0,d6
        subq.w  #1,d6
        beq.s   .rts
        bcs.s   .solid
        cmp.w   #9-1,d6
        bhi.s   .rts
        moveq   #0,d7
        subq.w  #5,d6
        bcc.s   .slope
        moveq   #1,d2
        move.b  -1(a1),d7
        moveq   #0,d3
        move.b  -2(a1),d3
        addq.w  #4,d6
        beq.s   .two
        subq.w  #1,d6
        beq.s   .three
        subq.w  #1,d6
        beq.s   .four
        cmp.b   d7,d3
        bhi.s   .rts
        bra.s   .solid
.two    cmp.b   d7,d3
        bcs.s   .rts
        bra.s   .solid
.three  add.w   d7,d3
        cmp.w   #7,d3
        blt.s   .rts
        bra.s   .solid
.four   add.w   d7,d3
        cmp.w   #7,d3
        bgt.s   .rts
.solid  move.w  #$80,d1
.rts    rts
.slope  btst    #1,d6
        beq.s   .y
        move.b  -1(a1),d7
        bra.s   .part
.y      move.b  -2(a1),d7
.part   and.w   #7,d7
        btst    #0,d6
        beq.s   .up
        eor.w   #7,d7
.up     add.b   d7,d1
        rts

; is that a step for it? -> d6 $200 no ground, $100 it is higher, $800 deeper than the thing can step, or a bit for
; the kind of ground.  d0 the cell, d1 the height; a5 the thing's record.  Changes d3 d7
LEVEL16 macro
        move.w  #$200,d6
        cmp.w   #$80,d1
        beq.s   .is\@
        moveq   #0,d3
        move.b  -1(a6),d3
        move.w  -5(a5),d7
        add.w   d7,d3
        cmp.w   d1,d3
        blt.s   .above\@
        sub.w   d7,d3
        sub.w   d3,d7
        cmp.w   d1,d7
        bgt.s   .below\@
        moveq   #3,d3
        move.w  d0,d7
        lsr.w   #8,d7
        and.w   d7,d3
        moveq   #8,d6
        lsl.w   d3,d6
        bra.s   .is\@
.above\@ move.w #$100,d6
        bra.s   .is\@
.below\@ move.w #$800,d6
.is\@
        endm

x_2a8f0:
        WORD  move,$2552,d0
        DSEA    d0,a0
        move.w  -3(a0),d0
        asr.w   #3,d0
        move.w  -1(a0),d1
        asr.w   #3,d1
        bsr     cell_at
        move.l  d6,$7ffe-$2570(a4)
        FARP    a1,.far
        movem.l d2/d4-d5/a2-a3/a5,-(a7)
        move.l  a0,a5
        move.l  a1,a2
        lea     $7ffe-$2540(a4),a3
        lea     -16(a3),a0
        move.l  #$11111111,d0
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.w  d0,(a0)
        move.l  a2,a0                   ; the middle.  DOS: 0x2A83A
        moveq   #4,d1
        bsr     cell_in
        moveq   #7,d4
        and.w   -1(a5),d4
        moveq   #7,d5
        and.w   -3(a5),d5
        lea     $7fff-$2568(a4),a1
        move.b  #4,(a1)
        move.b  d4,-1(a1)
        move.b  d5,-2(a1)
        bsr     ground
        move.b  d1,-$10(a5)
        move.b  d1,-$11(a5)
        LEVEL16
        move.w  d0,d3
        and.w   #$300,d3
        lsr.w   #8,d3
        cmp.w   #$100,d6
        bcc.s   .kind
        addq.w  #4,d6
.kind   or.w    d3,d6
        moveq   #15,d3
        and.w   d0,d3
        cmp.w   #6,d3
        bcs.s   .flat
        or.w    #$2000,d6
.flat   move.w  d6,-$d(a5)
        move.w  d6,-$f(a5)
        moveq   #0,d3                   ; how far it reaches
        move.b  -8(a5),d3
        beq     .end
        moveq   #4,d2
        sub.w   d3,d5
        bpl.s   .in1
.up1    subq.b  #3,d2
        addq.w  #8,d5
        bmi.s   .up1
.in1    sub.w   d3,d4
        bpl.s   .in2
.up2    subq.b  #1,d2
        addq.w  #8,d4
        bmi.s   .up2
.in2    lea     $7fff-$2554(a4),a1
        bsr     .corner
        moveq   #0,d3
        move.b  -8(a5),d3
        add.w   d3,d3
        add.w   d3,d4
.more3  cmp.w   #7,d4
        ble.s   .in3
        addq.b  #1,d2
        subq.w  #8,d4
        bra.s   .more3
.in3    bsr     .corner
        moveq   #0,d3
        move.b  -8(a5),d3
        add.w   d3,d3
        add.w   d3,d5
.more4  cmp.w   #7,d5
        ble.s   .in4
        addq.b  #3,d2
        subq.w  #8,d5
        bra.s   .more4
.in4    bsr     .corner
        moveq   #0,d3
        move.b  -8(a5),d3
        add.w   d3,d3
        sub.w   d3,d4
        bpl.s   .in5
.up5    subq.b  #1,d2
        addq.w  #8,d4
        bmi.s   .up5
.in5    bsr     .corner
        move.b  #1,$7fff-$2574(a4)
        lea     $7fff-$2554(a4),a1
        moveq   #0,d4
.next   moveq   #0,d7                   ; DOS: 0x2A782
        move.b  (a1),d7
        add.w   d7,d7
        neg.w   d7
        move.w  (a3,d7.w),d0
        bsr     ground
        cmp.b   -$11(a5),d1
        bls.s   .lower
        move.b  d1,-$11(a5)
.lower  LEVEL16
        move.w  d6,-4(a1)
        tst.b   d2
        beq.s   .done
        and.w   #$300,d6
        bne.s   .done
        moveq   #15,d3                  ; half a cell: is its open side the one to the next corner's cell?
        and.w   d0,d3
        move.w  #$7fff-$1b9c,d7
        sub.w   d3,d7
        move.b  (a4,d7.w),d3
        moveq   #0,d1
.side   move.w  d1,d6
        add.w   d6,d6
        add.w   d4,d6
        addq.w  #1,d6
        and.w   #3,d6
        move.w  d6,d7
        lsl.w   #2,d6
        add.w   d7,d6
        move.w  #$7fff-$2554,d7
        sub.w   d6,d7
        move.b  (a4,d7.w),d6
        cmp.b   (a1),d6
        beq.s   .same
        move.w  #$7fff-$3bf,d7
        sub.w   d4,d7
        sub.w   d1,d7
        move.b  (a4,d7.w),d6
        and.b   d3,d6
        beq.s   .same
        move.w  #$200,-4(a1)
        move.b  #$80,-$11(a5)
        bra.s   .sides
.same   addq.w  #1,d1
        cmp.w   #2,d1
        bcs.s   .side
.sides  clr.b   $7fff-$2574(a4)
.done   subq.l  #5,a1
        addq.w  #1,d4
        cmp.w   #4,d4
        bcs     .next
        WORD  move,$2557,d0
        WORD  or,$255c,d0
        WORD  or,$2561,d0
        WORD  or,$2566,d0
        or.w    -$f(a5),d0
        move.w  d0,-$f(a5)
.end    movem.l (a7)+,d2/d4-d5/a2-a3/a5
        addq.l  #4,a7
.far    rts

; a corner: cell d2, place d4 d5 -> a1 and on; the cell's word, if it is not there.  Changes d0 d1 d6 d7 a0
.corner move.b  d2,(a1)
        move.b  d4,-1(a1)
        move.b  d5,-2(a1)
        subq.l  #5,a1
        moveq   #0,d1
        move.b  d2,d1
        move.w  d1,d7
        add.w   d7,d7
        neg.w   d7
        cmp.w   #$1111,(a3,d7.w)
        bne.s   .has
        move.w  #$7fff-$3b6,d7
        sub.w   d1,d7
        move.b  (a4,d7.w),d6
        ext.w   d6
        lsl.w   #2,d6
        move.l  a2,a0
        moveq   #0,d7                   ; in 16 bits, as on the PC: from the map's first row it leads to the segment's end
        move.w  $7ffe-$256e(a4),d7
        add.l   d7,a0
        add.w   d6,d7
        sub.l   d7,a0
        bra     cell_in
.has    rts

; ---- the things around it ----------------------------------------------------------------------
; 0x2B179 looks for things that a moving one touches: in the cells from [bp-0Eh] to [bp-10h] and [bp-0Dh] to [bp-0Fh]
; it goes along the lists of things.  Most cells have none, and most things are nothing to run into.  Its loops, up to
; one that may be: 0x2B34C looks closer at that and comes back to 0x2B3A1
WALK    macro
        move.l  2(a5),d6                ; the middle's cell
        FARP    a0,.rts\@
        move.l  $7ffe-$257a(a4),d6
        clr.w   d6
        FARP    a1,.rts\@
        move.l  $7ffe-$25a8(a4),d6
        clr.w   d6
        FARP    d1,.rts\@
        bra.s   .here\@
.rts\@  rts
.here\@ movem.l a2-a3,-(a7)
        moveq   #0,d6
        move.w  4(a5),d6
        add.l   d6,a0                   ; where the segment begins, as offsets go round at 64 KB on the PC
        move.l  a0,walk_cell
        move.l  a1,a2
        move.l  d1,a3
        WORD  move,$2552,d6
        DSEA    d6,a0
        move.w  -$b(a0),d5              ; its own number
        endm

x_2b3a1:
        WALK
        move.l  6(a5),d2
        move.l  d2,d6
        FARP    a0,.no
        bra     walk_thing
.no     movem.l (a7)+,a2-a3             ; not reached: the lists are in the same memory
        rts

x_2b287:
        WALK
walk_cells:
        move.b  19(a5),d0
        ext.w   d0
        lsl.w   #6,d0
        move.b  18(a5),d1
        ext.w   d1
        add.w   d1,d0
        lsl.w   #2,d0
        addq.w  #2,d0
        move.l  walk_cell(pc),a0
        move.l  2(a5),d2
        add.w   d0,d2                   ; the same as a far pointer
        moveq   #0,d4
        move.w  d2,d4
        sub.l   d4,a0
        moveq   #0,d4
walk_thing:
        move.w  -1(a0),d0
        lsr.w   #6,d0
        beq     .empty
        cmp.w   #$40,d4
        bge     .empty
        move.w  d0,d6                   ; DOS: 0x2C2F9
        cmp.w   #$100,d0
        bcc.s   .small
        mulu.w  #27,d0
        move.l  $7ffe-$257a(a4),d1
        add.w   d0,d1
        moveq   #0,d0
        move.w  d1,d0
        move.l  a2,a1
        bra.s   .there
.small  sub.w   #$100,d0
        lsl.w   #3,d0
        move.l  $7ffe-$25a8(a4),d1
        add.w   d0,d1
        moveq   #0,d0
        move.w  d1,d0
        move.l  a3,a1
.there  sub.l   d0,a1
        cmp.w   d5,d6
        beq.s   .skip
        move.w  -1(a1),d6               ; what kind of thing it is: 11 bytes at 6B64h
        and.w   #$1ff,d6
        mulu.w  #11,d6
        add.w   #$6b64,d6
        move.w  #$7fff,d7
        sub.w   d6,d7
        tst.b   21(a5)
        beq.s   .any
        btst    #2,-3(a4,d7.w)
        bne.s   .skip
.any    WORD  move,$25a6,d3
        tst.b   (a4,d7.w)
        bne.s   .body
        cmp.w   d3,d1
        bcc.s   .skip
.body   cmp.w   d3,d1
        bcc.s   .touch
        move.w  -1(a1),d7
        and.w   #$1c0,d7
        cmp.w   #$40,d7
        beq.s   .touch
        tst.b   -$15(a1)
        bmi.s   .skip
.touch  move.l  d2,6(a5)
        move.l  d1,10(a5)
        swap    d6
        move.w  #DGSEG,d6
        swap    d6
        move.l  d6,22(a5)
        movem.l (a7)+,a2-a3
        addq.l  #4,a7
        jmp     L2b34c
.skip   move.l  d1,d2
        addq.w  #4,d2
        lea     -4(a1),a0
        addq.w  #1,d4
        bra     walk_thing

.empty  cmp.w   #$40,d4
        beq.s   .end
        addq.b  #1,19(a5)
.line   move.b  19(a5),d0
        cmp.b   17(a5),d0
        ble     walk_cells
        addq.b  #1,18(a5)
        move.b  18(a5),d0
        cmp.b   16(a5),d0
        bgt.s   .end
        move.b  15(a5),19(a5)
        bra.s   .line
.end    movem.l (a7)+,a2-a3
        addq.l  #4,a7
        jmp     L2b3da
        cnop    0,4
walk_cell: dc.l 0

; ---- can a creature go there? ------------------------------------------------------------------
; 0x15DF5(where it was: x, y; where it is; where it wants to go; words: ground it can go on, and what it thinks of it;
; byte height; far pointers to a height and to a cost) -> al.  A step of the search for a way: hundreds in one view.
; By hand: all three cells are in the map, no thing lies in the middle one, no slope and no door
GROUND  macro                           ; the cell at \1 -> d0 = 8 << its ground.  d6 d7
        move.b  -1(\1),d6
        lsr.b   #1,d6
        and.w   #$1e,d6
        move.w  #$7ffe-$8178,d7
        sub.w   d6,d7
        moveq   #0,d6
        move.b  1(a4,d7.w),d6
        lsr.w   #6,d6
        moveq   #8,d0
        lsl.w   d6,d0
        endm
CELLAT  macro                           ; x \1, y \2 -> \3; d7 collects what is outside.  d0 d6
        moveq   #0,d0
        move.b  \2,d0
        or.b    d0,d7
        lsl.w   #6,d0
        moveq   #0,d6
        move.b  \1,d6
        or.b    d6,d7
        add.w   d6,d0
        lsl.w   #2,d0
        move.l  a0,\3
        sub.w   d0,\3
        endm
x_15df5:
        tst.b   -1(a6)
        beq     .no
        tst.b   -9(a6)
        beq     .no
        btst    #4,-14(a6)
        beq     .no
        move.l  $7ffe-$188e(a4),d6
        FARP    a0,.no
        movem.l d2/d4-d5/a2-a3,-(a7)
        moveq   #0,d7
        CELLAT  -5(a6),-7(a6),a1        ; where it is,
        CELLAT  -9(a6),-11(a6),a2       ; will be
        CELLAT  -1(a6),-3(a6),a3        ; and was
        and.b   #$c0,d7
        bne     .far
        move.w  -3(a1),d0
        and.w   #$ffc0,d0
        bne     .far
        moveq   #0,d3                   ; kinds: d1 d2, heights: d3 d4 d5
        move.b  (a1),d3
        moveq   #15,d1
        and.w   d3,d1
        lsr.w   #4,d3
        moveq   #0,d4
        move.b  (a2),d4
        moveq   #15,d2
        and.w   d4,d2
        lsr.w   #4,d4
        moveq   #0,d5
        move.b  (a3),d5
        lsr.w   #4,d5
        moveq   #-6,d0
        add.w   d2,d0
        cmp.w   #4,d0
        bcs     .far
        cmp.w   d3,d5                   ; d5: the highest it comes from
        bcc.s   .high
        move.w  d3,d5
.high   cmp.w   d3,d4                   ; d4: it goes to
        bcc.s   .goal
        move.w  d3,d4
.goal   moveq   #0,d0
        move.b  -17(a6),d0
        cmp.w   d0,d5
        bcc.s   .over
        move.w  d0,d5
.over   addq.w  #1,d3
        cmp.w   d3,d5
        bhi     .far
        move.l  -22(a6),d6
        FARP    a0,.far
        clr.b   $7fff-$223b(a4)         ; from here on it is written what the program writes, too
        move.b  -17(a6),(a0)
        move.w  #$7fff-$1b9c,d6         ; walls between the two cells
        move.w  d6,d7
        sub.w   d1,d6
        sub.w   d2,d7
        move.b  (a4,d6.w),d1
        move.b  (a4,d7.w),d2
        move.b  -9(a6),d0
        cmp.b   -5(a6),d0
        beq.s   .column
        bhi.s   .east
        and.b   #4,d2
        and.b   #2,d1
        bra     .wall
.far    movem.l (a7)+,d2/d4-d5/a2-a3
.no     rts
.east   and.b   #2,d2
        and.b   #4,d1
        bra     .wall
.column move.b  -11(a6),d0
        cmp.b   -7(a6),d0
        beq     .free
        bhi.s   .north
        and.b   #$10,d2
        and.b   #8,d1
        bra     .wall
.north  and.b   #8,d2
        and.b   #$10,d1
.wall   or.b    d2,d1
        bne     .never
.free   move.w  d5,d0
        cmp.w   d4,d5
        bcc.s   .top
        move.w  d4,d0
.top    lsl.w   #3,d0
        moveq   #0,d6
        move.b  $7fff-$2258(a4),d6
        add.w   d6,d0
        cmp.w   #$7f,d0
        bgt     .never
        addq.w  #1,d5
        cmp.w   d5,d4                   ; too high a step
        bgt     .never
        GROUND  a1
        and.w   -14(a6),d0
        beq.s   .yes
        GROUND  a2
        move.w  d0,d1
        and.w   -14(a6),d0
        bne     .never
        and.w   -16(a6),d1
        bne     .far
        WORD  move,$2244,d0
        DSEA    d0,a1
        btst    #5,-$a(a1)
        bne     .far
.never  moveq   #0,d0
.end    movem.l (a7)+,d2/d4-d5/a2-a3
        addq.l  #4,a7
        rts
.yes    move.b  d4,(a0)
        moveq   #1,d0
        bra     .end
