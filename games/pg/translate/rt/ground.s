; The map's ground, 0x11448, written by hand in place of its translation (build.py, AGAIN).
; Target: MC68030.
;
; DOS: 0x11448 clears the map's bitmap and 0x10A64 draws each hex that can be seen on it: its ground, what else the map
; has there and the line around it, all plain or through the table of colours at DATA+0x6E48.  The units come later.
; The game does this for each click and each move, and mostly it is the same picture again, or a part of it is darker
; or lighter than before.  So the ground is kept, in a picture of its own, and with it for each hex what was drawn
; there.  Only where that has changed the picture is drawn anew, everything that reaches into the rectangle around it
; in the original's order, as the hexes overlap by some pixels.  Then it is copied to the map.
; What is not as the game has it (two layers of ground, a pane that is a part of its bitmap) goes on in the
; translation, R11448, and so does all without the memory for the picture.
; translate/lock.py and ground.py run this against the original, from the function's begin to its end.
; Registers as in the translated code (emit.py).

GR_BYTES equ    640*480                 ; no larger picture
GR_HEXES equ    1024
GR_SPARE equ    8                       ; the picture lies as the map does, to a long
GR_COLOURS equ  $1e6e48                 ; the table

MAP_FIRST equ   $1e218a                 ; the first column and row that are seen: words
MAP_SEEN equ    $1ecc86                 ; how many rows and columns: words, 0x1088B makes them
MAP_ZOOM equ    $1eccb1
MAP_ZOOMS equ   $1e21d6                 ; 24 bytes for each: measures of a hex
MAP_PANE equ    $1eccb9
MAP_PANES equ   $1ec61c                 ; bitmap, x0, y0, x1, y1
MAP_GROUNDS equ $1e21b8                 ; the layers of ground; which of them are drawn, 1 to there;
MAP_GROUND equ  $1e21a8
MAP_TILES equ   $1ebe44                 ; words for the hexes: 15 to darken none, 12-0 the shape
MAP_SHAPES equ  $1ebe84                 ; the files with the shapes
MAP_SHAPES1 equ $1e2178                 ; the one the game has in hand
MAP_FLAGS equ   $1f78f0                 ; a file with shapes, for layer 4
MAP_LINES equ   $1f7928                 ; and with the lines around a hex: 0, and 1 where layer 5 has a 3
MAP_BARE equ    $1e2b38                 ; not 0: without layer 4
MAP_DARK equ    $1e2189                 ; not 0: hexes may be darkened
MAP_LINED equ   $1e2188                 ; not 0: with lines
MAP_CHOSEN equ  $1f1b3c                 ; column and row, up to -1: layer 4 is another there

; A hex as it is drawn, a long: its shape in bits 12-0, 13 the line 0 and 14 the line 1, 15 it is not darkened, and
; above that what comes of layer 4; or -1, it is not on the map
HX_LINE equ     $2000
HX_LINE3 equ    $4000

        rsreset                         ; what all hexes have in common
GH_FIRST rs.l   1
GH_SEEN rs.l    1
GH_SIZE rs.l    1
GH_WIDE rs.l    1                       ; of the bitmap, - 1
GH_HIGH rs.l    1
GH_X    rs.w    1                       ; from a hex to the next
GH_ODD  rs.w    1                       ; every other column lies so much lower
GH_LEFT rs.w    1                       ; the map's corner from the one of the hex 0, 0
GH_Y    rs.w    1
GH_SHAPES rs.l  1
GH_FLAGS rs.l   1
GH_LINES rs.l   1
GH_READS rs.l   1                       ; no shape changes without a file being read
GH_PLACE rs.l   1                       ; the map's address, its lowest two bits
GH_SIZEOF rs.w  0

f11448: tst.l   ground_mem
        beq     R11448
        movem.l d1-d5/a3-a4/a6,-(a7)
        addq.l  #4,a6
        bsr     ground_read
        bne.s   .odd
        move.l  a5,d0
        sub.l   ground_map,d0
        movem.l ground_head1+GH_WIDE,d1-d2
        bsr     mark_begin
        bsr     ground_changed
        move.l  7*4(a7),a6
        addq.l  #4,a6
        bsr     ground_draw
        bsr     ground_copy
        move.l  A3L-MAP_DIRECT-5*4-4(a3),A3L-MAP_DIRECT1-4(a3)  ; where the game has looked last
        movem.l (a7)+,d1-d5/a3-a4/a6
        move.l  A3L-MAP_SHAPES1-4(a3),d0
        rts
.odd    sf      ground_on
        clr.l   mark_map                ; and no marks
        movem.l (a7)+,d1-d5/a3-a4/a6
        bra     R11448

; What is to be drawn -> ground_head1, ground_keys1, ground_line3 and where the map's bitmap is, ground_map; eq, or ne
; if that is not for us.  a6 = B - esp, free from there.  Changes all but a5 and a7; a3 is right again at the end
ground_read:
        moveq   #0,d7                   ; one layer of ground?
        move.b  A3L-MAP_GROUNDS-1(a3),d7
        beq     .odd
        cmp.w   #15,d7
        bhi     .odd
        lea     B-MAP_GROUND-1,a0
        moveq   #0,d0
        moveq   #0,d1
        bra.s   .in
.layer  subq.l  #1,d0                   ; - its number
        cmp.b   #1,-(a0)
        bne.s   .in
        tst.l   d1
        bne     .odd
        move.l  d0,d1
.in     dbra    d7,.layer
        tst.l   d1
        beq     .odd
        bsr     f1088b                  ; makes MAP_SEEN
        lea     ground_head1,a4
        lea     B-MAP_SHAPES-4,a0
        move.l  (a0,d1.l*4),GH_SHAPES(a4)
        lea     B-MAP_TILES-4,a0
        move.l  (a0,d1.l*4),d0
        move.l  a5,a2
        sub.l   d0,a2
        subq.l  #2,a2                   ; the word of hex 0, 0

        moveq   #0,d0                   ; the whole of a bitmap?
        move.b  A3L-MAP_PANE-1(a3),d0
        mulu.w  #20,d0
        lea     B-MAP_PANES,a0
        sub.l   d0,a0
        movem.l -20(a0),d0-d3/a1        ; y1, x1, y0, x0
        or.l    d2,d3
        bne     .odd
        move.l  a5,a0
        sub.l   a1,a0
        movem.l -12(a0),d2-d4           ; height - 1, width - 1, the pixels
        cmp.l   d0,d2
        bne     .odd
        cmp.l   d1,d3
        bne     .odd
        cmp.l   #639,d3
        bhi     .odd
        cmp.l   #479,d2
        bhi     .odd
        move.l  d3,GH_WIDE(a4)
        move.l  d2,GH_HIGH(a4)
        move.l  a5,d0
        sub.l   d4,d0
        move.l  d0,ground_map           ; behind the first pixel
        moveq   #3,d1
        and.l   d1,d0
        move.l  d0,GH_PLACE(a4)

        lea     B-MAP_DIRECT-6*4,a0     ; the layers 4 and 5: bytes, by the hex
        cmp.b   #5,A3L-MAP_LAYERS-1(a3)
        bls     .odd
        cmp.w   #$0101,B-MAP_SIZES-6
        bne     .odd
        tst.w   B-MAP_VIA-6
        bne     .odd
        move.l  a5,a1
        sub.l   (a0)+,a1
        subq.l  #1,a1
        move.l  a5,d5
        sub.l   (a0),d5
        subq.l  #1,d5
        move.l  d5,a0

        move.l  A3L-MAP_FIRST-4(a3),GH_FIRST(a4)
        move.l  A3L-MAP_SEEN-4(a3),d4
        move.l  d4,GH_SEEN(a4)
        move.l  A3L-MAP_ROW-4(a3),d2
        move.l  d2,GH_SIZE(a4)
        move.l  d2,d0                   ; the last column, and the last row
        or.l    d4,d0
        and.l   #$fc00fc00,d0
        bne     .odd
        move.l  #$20002,d0
        add.l   d0,d4                   ; columns, and rows, to go through
        move.l  d4,d0
        swap    d0
        mulu.w  d4,d0
        cmp.l   #GR_HEXES,d0
        bhi     .odd
        move.l  d4,ground_seen          ; columns, rows
        move.l  B-MAP_FLAGS-4,GH_FLAGS(a4)
        move.l  B-MAP_LINES-4,GH_LINES(a4)
        move.l  file_reads,GH_READS(a4)

        moveq   #0,d7                   ; which lines
        moveq   #0,d0
        move.b  A3L-MAP_ZOOM-1(a3),d0
        beq.s   .plain
        move.w  #HX_LINE3,d7
.plain  swap    d7
        tst.l   d7
        beq.s   .no
        tst.b   A3L-MAP_LINED-1(a3)
        beq.s   .no
        move.w  #HX_LINE,d7
.no     mulu.w  #24,d0
        lea     B-MAP_ZOOMS,a6
        sub.l   d0,a6
        moveq   #0,d0
        move.b  -3(a6),d0
        addq.w  #1,d0
        move.w  d0,GH_X(a4)
        moveq   #0,d0
        move.b  -8(a6),d0
        addq.w  #1,d0
        move.w  d0,GH_ODD(a4)
        moveq   #0,d0
        move.b  -12(a6),d0
        addq.w  #1,d0
        move.w  d0,GH_Y(a4)
        moveq   #0,d0
        move.b  -5(a6),d0
        addq.w  #1,d0
        add.w   d0,d0
        move.w  d0,GH_LEFT(a4)

        moveq   #0,d6                   ; are all light?
        tst.b   A3L-MAP_DARK-1(a3)
        bne.s   .dark
        move.w  #$8000,d6
.dark   sf      ground_line3
        sf      ground_any
        move.l  GH_FIRST(a4),d3
        sub.l   #$20000,d3
        subq.w  #2,d3                   ; row, column: one less than the first
        move.w  d3,ground_column
        swap    d3
        move.w  d3,ground_row
        move.w  d2,d3                   ; the last row
        clr.w   d2
        swap    d2
        addq.w  #1,d2                   ; hexes in a row of the map
        move.l  ground_keys1,a4
        clr.w   ground_i

.column addq.w  #1,ground_i
        addq.w  #1,ground_column
        move.w  ground_seen+2,d4
        subq.w  #1,d4
        moveq   #0,d0
        move.w  ground_column,d0
        cmp.w   d2,d0
        bcc     .out
        move.w  ground_i,d5             ; the odd ones are lower if the first one is: the original's columns from 1 on
        and.w   B-MAP_FIRST-2,d5
        and.w   #1,d5
        add.w   ground_row,d5
        addq.w  #1,d5
        ext.l   d5
        move.l  d5,d1
        muls.w  d2,d1
        add.l   d0,d1                   ; the hex
        movem.l a0-a2,-(a7)
        sub.l   d1,a0
        sub.l   d1,a1
        add.l   d1,d1
        sub.l   d1,a2

.hex    cmp.w   d3,d5
        bhi.s   .none
        moveq   #0,d0
        move.b  (a0),d0
        bne     .flag
.flagged swap   d0
        move.w  (a2),d0
        cmp.w   #$ffff,d0
        beq.s   .strange
        and.w   #$9fff,d0
        or.w    d6,d0
        cmp.b   #3,(a1)
        beq.s   .third
        or.w    d7,d0
.key    move.l  d0,(a4)+
        st      ground_any
.next   sub.l   d2,a0
        sub.l   d2,a1
        sub.l   d2,a2
        sub.l   d2,a2
        addq.w  #1,d5
        dbra    d4,.hex
        movem.l (a7)+,a0-a2
.on     move.w  ground_i,d0
        cmp.w   ground_seen,d0
        bne     .column
        lea     B-A3L,a3
        tst.b   ground_any              ; the game notes where it has looked, if it has
        beq.s   .odd
        moveq   #0,d0
        rts
.none   moveq   #-1,d0
        move.l  d0,(a4)+
        bra.s   .next
.third  swap    d7
        or.w    d7,d0
        swap    d7
        st      ground_line3
        bra.s   .key
.out    moveq   #-1,d0                  ; the whole column is not on the map
.o      move.l  d0,(a4)+
        dbra    d4,.o
        bra.s   .on
.strange lea    12(a7),a7
.odd    lea     B-A3L,a3
        moveq   #1,d0
        rts

.flag   tst.b   B-MAP_BARE-1
        bne.s   .nothing
        cmp.b   #$32,d0
        beq.s   .nothing
        move.w  d5,d1
        swap    d1
        move.w  ground_column,d1
        move.l  d1,a3
        lea     B-MAP_CHOSEN,a6
.chosen move.l  -(a6),d1
        cmp.w   #$ffff,d1
        beq     .flagged
        cmp.b   #$19,d0
        bcc     .flagged
        cmp.l   a3,d1
        bne.s   .chosen
        add.b   #$18,d0
        bra.s   .chosen
.nothing moveq  #0,d0
        bra     .flagged

; 0x67E50 and 0x6B929 read d1 bytes of a file to d3.  The shapes are beyond the first megabyte; what comes lower is for
; the sound driver, as each move of a unit reads its noise.  Nothing but the flags changes
ground_file:
        cmp.l   #$100000,d3
        bcs.s   .noise
        addq.l  #1,file_reads
.noise  rts

; What of the picture is to be drawn again -> ground_box: x0, y0, x1, y1; x1 < x0: nothing; and the marks for it, hex by
; hex.  Changes all but a3 a5 a7
ground_changed:
        moveq   #0,d7                   ; is all else as it was?
        lea     ground_head1,a0
        lea     ground_head,a1
        moveq   #GH_SIZEOF/4-1,d0
.head   move.l  (a0)+,d1
        cmp.l   (a1)+,d1
        beq.s   .h
        move.l  d1,-4(a1)
        moveq   #1,d7
.h      dbra    d0,.head
        lea     B-GR_COLOURS-256,a0
        lea     ground_colours,a1
        moveq   #63,d0
.colour move.l  (a0)+,d1
        cmp.l   (a1)+,d1
        beq.s   .c
        move.l  d1,-4(a1)
        moveq   #1,d7
.c      dbra    d0,.colour
        tst.b   ground_on
        beq.s   .all
        tst.w   d7
        beq.s   .keys
.all    bsr     mark_all                ; the map will not be as the picture (panes.s)
        movem.l ground_head1+GH_WIDE,d2-d3
        moveq   #0,d0
        moveq   #0,d1
        movem.l d0-d3,ground_box
        rts
.keys   move.l  #$7fffffff,d0
        move.l  d0,d1
        moveq   #-1,d2
        moveq   #-1,d3
        movem.l d0-d3,ground_box
        move.l  ground_keys,a2
        move.l  ground_keys1,a4
        move.w  ground_seen,d4          ; columns
        moveq   #0,d5                   ; the hex's corner
        sub.w   ground_head+GH_LEFT,d5
.column add.w   ground_head+GH_X,d5
        move.w  ground_seen+2,d6
        moveq   #0,d7
        sub.w   ground_head+GH_Y,d7
        move.w  ground_seen,d0
        sub.w   d4,d0                   ; 0 for the first column, which is the original's 1
        btst    #0,d0
        bne.s   .in
        add.w   ground_head+GH_ODD,d7
        bra.s   .in
.hex    move.l  (a2)+,d0
        cmp.l   (a4)+,d0
        beq.s   .same
        bsr.s   .box
        move.l  -4(a4),d0
        bsr.s   .box
.same   add.w   ground_head+GH_Y,d7
.in     dbra    d6,.hex
        subq.w  #1,d4
        bne.s   .column
        movem.l ground_box,d0-d3        ; to the picture
        tst.l   d0
        bpl.s   .x0
        moveq   #0,d0
.x0     tst.l   d1
        bpl.s   .y0
        moveq   #0,d1
.y0     cmp.l   ground_head+GH_WIDE,d2
        ble.s   .x1
        move.l  ground_head+GH_WIDE,d2
.x1     cmp.l   ground_head+GH_HIGH,d3
        ble.s   .y1
        move.l  ground_head+GH_HIGH,d3
.y1     cmp.l   d1,d3
        bge.s   .some
        moveq   #-1,d2
.some   movem.l d0-d3,ground_box
        rts

; The box gets larger by the shapes of the hex d0 at d5, d7.  Changes d0-d3 a0 a1
.box    cmp.l   #-1,d0
        beq.s   .not
        move.l  d0,-(a7)
        and.w   #$1fff,d0
        move.l  ground_head+GH_SHAPES,d1
        bsr.s   .shape
        move.w  (a7),d0
        beq.s   .b1
        subq.w  #1,d0
        move.l  ground_head+GH_FLAGS,d1
        bsr.s   .shape
.b1     move.l  ground_head+GH_LINES,d1
        move.w  2(a7),d0
        btst    #13,d0
        beq.s   .b2
        moveq   #0,d0
        bsr.s   .shape
.b2     move.w  2(a7),d0
        btst    #14,d0
        beq.s   .b3
        moveq   #1,d0
        move.l  ground_head+GH_LINES,d1
        bsr.s   .shape
.b3     addq.l  #4,a7
.not    rts
.shape  move.l  a5,a0                   ; shape d0.w of the file d1
        sub.l   d1,a0
        move.l  a0,a1
        neg.w   d0
        add.l   -12(a1,d0.w*8),d1
        move.l  a5,a0
        sub.l   d1,a0
        movem.l -24(a0),d0-d3           ; y1, x1, y0, x0
        lea     ground_box,a1
        ext.l   d5
        ext.l   d7
        add.l   d5,d3
        cmp.l   (a1)+,d3
        bge.s   .s1
        move.l  d3,-4(a1)
.s1     add.l   d7,d2
        cmp.l   (a1)+,d2
        bge.s   .s2
        move.l  d2,-4(a1)
.s2     add.l   d5,d1
        cmp.l   (a1)+,d1
        ble.s   .s3
        move.l  d1,-4(a1)
.s3     add.l   d7,d0
        cmp.l   (a1),d0
        ble.s   .s4
        move.l  d0,(a1)
.s4     movem.l d4-d7,-(a7)             ; and there it will not be as the map
        move.l  d3,d6
        move.l  d2,d7
        move.l  d1,d4
        move.l  d0,d5
        bsr     mark_cut
        movem.l (a7)+,d4-d7
        rts

; The box of the picture anew.  a6 = B - esp, free from there.  Changes all but a3 a5-a7
ground_draw:
        move.l  ground_mem,d0           ; behind its first pixel
        add.l   #GR_BYTES+4,d0
        add.l   ground_head+GH_PLACE,d0
        move.l  d0,ground_end
        movem.l ground_box,d0-d3
        cmp.l   d0,d2
        blt     .nothing
        sf      ground_on

        move.l  ground_head+GH_WIDE,d5
        addq.l  #1,d5                   ; a line
        move.l  d1,d4
        mulu.w  d5,d4
        add.l   d0,d4
        move.l  ground_end,a4
        sub.l   d4,a4                   ; the box's first line
        sub.l   d1,d3                   ; lines - 1
        sub.l   d0,d2
        addq.l  #1,d2
        move.l  d2,d4                   ; pixels a line
.clear  move.l  a4,a1
        moveq   #0,d0
        move.l  d4,d2
        move.w  a1,d1                   ; to an even address
        lsr.w   #1,d1
        bcc.s   .even
        move.b  d0,-(a1)
        subq.l  #1,d2
.even   move.w  d2,d1
        lsr.l   #2,d2
        bsr     rt_stosl
        and.w   #3,d1
        bra.s   .b
.byte   move.b  d0,-(a1)
.b      dbra    d1,.byte
        sub.l   d5,a4
        dbra    d3,.clear

        lea     ground_bitmap+12,a0     ; as the PC has them: a bitmap,
        move.l  a5,d0
        sub.l   ground_end,d0
        move.l  d0,-4(a0)
        move.l  ground_head+GH_WIDE,-8(a0)
        move.l  ground_head+GH_HIGH,-12(a0)
        move.l  a5,d1
        sub.l   a0,d1
        movem.l ground_box,d2-d5
        lea     ground_pane+20,a0       ; and a pane of it, the box
        move.l  d1,-4(a0)
        move.l  d2,-8(a0)
        move.l  d3,-12(a0)
        move.l  d4,-16(a0)
        move.l  d5,-20(a0)
        move.l  a5,d0
        sub.l   a0,d0
        lea     20(a6),a6               ; what 0x58AB4 gets: the pane, a file, a shape, x and y from the pane's corner
        move.l  d0,-4(a6)
        move.b  shapes_map,-(a7)
        st      shapes_map
        addq.l  #1,shapes_epoch
        clr.w   shape_now               ; the table may be another one
        bsr     .pass
        tst.b   ground_line3
        beq.s   .drawn
        move.l  ground_head+GH_LINES,-8(a6)
        moveq   #1,d0
        move.l  d0,-12(a6)
        bsr     .pass3
.drawn  move.b  (a7)+,shapes_map
        move.l  ground_keys,d0          ; these are the picture's now
        move.l  ground_keys1,ground_keys
        move.l  d0,ground_keys1
        st      ground_on
.nothing rts

; All hexes in the original's order.  In it: a4 the hexes, d1 x, d5 y, both from the box's corner, d4 hexes to come
.pass   move.l  ground_keys1,a4
        bsr     .start
.column bsr     .top
        bra.s   .in
.hex    move.l  (a4)+,d0
        cmp.l   #-1,d0
        beq.s   .no
        move.l  d1,-16(a6)
        move.l  d5,-20(a6)
        move.l  ground_head+GH_SHAPES,-8(a6)
        and.l   #$1fff,d0
        move.l  d0,-12(a6)
        tst.w   -2(a4)
        bmi.s   .light
        bsr     f58f9e
        bra.s   .on
.light  bsr     f58ab4
.on     moveq   #0,d0
        move.w  -4(a4),d0
        bne.s   .flag
.flagged btst   #5,-2(a4)
        beq.s   .no
        move.l  ground_head+GH_LINES,-8(a6)
        clr.l   -12(a6)
        bsr     f58ab4
.no     add.l   ground_y,d5
.in     dbra    d4,.hex
        subq.w  #1,ground_i
        bne.s   .column
        rts
.flag   subq.l  #1,d0
        move.l  d0,-12(a6)
        move.l  ground_head+GH_FLAGS,-8(a6)
        tst.w   -2(a4)
        bmi.s   .lflag
        bsr     f58f9e
        bra.s   .flagged
.lflag  bsr     f58ab4
        bra.s   .flagged

; and the lines that come behind all others
.pass3  move.l  ground_keys1,a4
        bsr.s   .start
.column3 bsr.s  .top
        bra.s   .in3
.hex3   move.l  (a4)+,d0
        cmp.l   #-1,d0
        beq.s   .no3
        btst    #14,d0
        beq.s   .no3
        move.l  d1,-16(a6)
        move.l  d5,-20(a6)
        bsr     f58ab4
.no3    add.l   ground_y,d5
.in3    dbra    d4,.hex3
        subq.w  #1,ground_i
        bne.s   .column3
        rts

.start  move.w  ground_seen,ground_i
        moveq   #0,d0
        move.w  ground_head+GH_Y,d0
        move.l  d0,ground_y
        moveq   #0,d1
        sub.w   ground_head+GH_LEFT,d1
        ext.l   d1
        sub.l   ground_box,d1
        rts
.top    moveq   #0,d0
        move.w  ground_head+GH_X,d0
        add.l   d0,d1
        move.l  ground_y,d5
        neg.l   d5
        sub.l   ground_box+4,d5
        move.w  ground_seen,d4
        sub.w   ground_i,d4
        btst    #0,d4
        bne.s   .t
        moveq   #0,d0
        move.w  ground_head+GH_ODD,d0
        add.l   d0,d5
.t      move.w  ground_seen+2,d4
        rts

; The picture to the map, where that is not as it: panes.s has the marks.  Changes all but a7
ground_copy:
        lea     marks,a0
.take   bsr     mark_ground
        beq.s   .out
        move.l  a0,-(a7)
        bsr.s   ground_part
        move.l  (a7)+,a0
        bra.s   .take
.out    lea     B-A3L,a3
        rts

; The rectangle d0 d1 d2 d3 = x0 y0 x1 y1 of it.  Both pictures lie alike, to a long
ground_part:
        move.l  ground_head+GH_WIDE,d5
        addq.l  #1,d5                   ; a line
        move.l  d3,d4
        mulu.w  d5,d4
        add.l   d2,d4
        addq.l  #1,d4
        move.l  ground_end,a0
        move.l  ground_map,a1
        sub.l   d4,a0                   ; the last pixel, the lowest
        sub.l   d4,a1
        sub.l   d1,d3                   ; lines - 1
        sub.l   d0,d2
        addq.l  #1,d2                   ; pixels a line
        move.l  d5,d4
        sub.l   d2,d4
        beq.s   .whole
        move.l  d4,a2
        move.l  d4,a3
        move.l  d3,d0
        move.l  d2,d1
        bra     pane_lines
.whole  move.l  d3,d0                   ; whole lines: in one piece
        addq.l  #1,d0
        mulu.w  d5,d0
        move.l  a1,d1
        neg.l   d1
        and.w   #3,d1
        bra.s   .f
.first  move.b  (a0)+,(a1)+
        subq.l  #1,d0
.f      dbra    d1,.first
        divu.w  #192,d0
        move.w  d0,ground_i
        swap    d0
        move.w  d0,-(a7)
        lsr.w   #2,d0
        bra.s   .l
.long   move.l  (a0)+,(a1)+
.l      dbra    d0,.long
        bra.s   .in
        cnop    0,4
.more   movem.l (a0)+,d0-d7/a2-a4/a6
        movem.l d0-d7/a2-a4/a6,(a1)
        movem.l (a0)+,d0-d7/a2-a4/a6
        movem.l d0-d7/a2-a4/a6,48(a1)
        movem.l (a0)+,d0-d7/a2-a4/a6
        movem.l d0-d7/a2-a4/a6,96(a1)
        movem.l (a0)+,d0-d7/a2-a4/a6
        movem.l d0-d7/a2-a4/a6,144(a1)
        lea     192(a1),a1
.in     subq.w  #1,ground_i
        bpl.s   .more
        moveq   #3,d0
        and.w   (a7)+,d0
        bra.s   .b
.byte   move.b  (a0)+,(a1)+
.b      dbra    d0,.byte
        rts

; The variables; for the tests build.py puts them where the translation may write
GROUND_VARS macro                       ; the picture's memory, GR_BYTES + GR_SPARE, or 0
        cnop    0,4
ground_mem: dc.l \1
ground_keys: dc.l ground_hexes          ; the hexes of the picture
ground_keys1: dc.l ground_hexes+GR_HEXES*4      ; and as they are to be
ground_end: ds.l 1                      ; the picture ends here: behind its first pixel
ground_map: ds.l 1                      ; and the map's bitmap
ground_box: ds.l 4
ground_y: ds.l  1
file_reads: ds.l 1                      ; how often the game has read from a file, but for noises
ground_head: ds.b GH_SIZEOF
ground_head1: ds.b GH_SIZEOF
ground_bitmap: ds.l 3
ground_pane: ds.l 5
ground_seen: ds.w 2                     ; columns and rows of hexes
ground_i: ds.w  1
ground_column: ds.w 1
ground_row: ds.w 1
ground_on: ds.b 1                       ; the picture is as the hexes say
ground_line3: ds.b 1
ground_any: ds.b 1
        cnop    0,4
ground_colours: ds.b 256
ground_hexes: ds.l 2*GR_HEXES
        endm
        ifnd    POOL
        GROUND_VARS 0                   ; host.s gets the memory
        endc
