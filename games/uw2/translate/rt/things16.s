; The rest of the 3D view in 16-bit colours: scaled pictures, plain and shaded areas, the
; pointer, the tint of the whole view.  See view16.s, which this goes with.
; Target: MC68030.

GW      macro                           ; a word of the drawing module's data
        move.w  G-(GFXD+\1+1),\2
        endm
T16     equ     $0020                   ; nothing to draw: no colour of the palette becomes this

; Does this view go to the page?  Falls through if so, with the registers put away.  Changes no flag
; that anyone reads.  \1 = which
HERE16  macro
        tst.b   v16(pc)
        bne.s   .here
        rts
.here   SYNC16
        movem.l d0-d5/a2-a6,-(a7)
        endm
; Back; and the translated function is left out, unless lock.py wants both
DONE16  macro
        movem.l (a7)+,d0-d5/a2-a6
        tst.b   v16(pc)
        bmi.s   .both
        addq.l  #4,a7
.both   rts
        endm

; d0 = line, d1 = column -> a0 the pixel.  Changes d0 d1
p16_at: muls.w  #LINE16,d0
        ext.l   d1
        add.l   d1,d0
        add.l   d1,d0
        move.l  v16_page(pc),a0
        add.l   d0,a0
        rts

; ---- rows of a picture ----------------------------------------------------------------------
; A list at SS:SI: line, first and last column, offset in the segment [0x55EC]; a line with bit 15
; ends it.  DOS: 0x3D79, 0 is transparent; 0x3D48, it is not
x_03d79:
        tst.b   v16(pc)
        bgt.s   .late
        bmi.s   .now
        rts
.late   move.w  faces_sent,d6           ; behind faces?
        cmp.w   faces_back,d6
        bne     rows_late
.now    SYNC16
        movem.l d0-d5/a2-a6,-(a7)
        bsr     p16_list
.row    move.w  (a1),d0
        bmi.s   .end
        bsr     p16_row
.px     move.b  -(a4),d6
        beq.s   .skip
        move.w  (a3,d6.w*2),(a0)+
        dbra    d2,.px
        bra.s   .row
.skip   addq.l  #2,a0
        dbra    d2,.px
        bra.s   .row
.end    DONE16
x_03d48:
        tst.b   v16(pc)
        bgt.s   .late
        bmi.s   .now
        rts
.late   move.w  faces_sent,d6
        cmp.w   faces_back,d6
        beq.s   .now
        moveq   #0,d7                   ; all of them count
        bra.s   rows_later
.now    SYNC16
        movem.l d0-d5/a2-a6,-(a7)
        bsr     p16_list
.row    move.w  (a1),d0
        bmi.s   .end
        bsr     p16_row
.px     move.b  -(a4),d6
        move.w  (a3,d6.w*2),(a0)+
        dbra    d2,.px
        bra.s   .row
.end    DONE16
; the same for the list of rt/late.s.  Its colours are taken now
rows_late:
        moveq   #T16,d7
rows_later:
        movem.l d0-d5/a2-a6,-(a7)
        move.w  d7,d5
        bsr     p16_list
        move.l  a5,rows_from
        move.w  (a3),-(a7)              ; colour 0
        tst.w   d5
        beq.s   .every
        move.w  d5,(a7)
.every  move.w  (a7),d5
        bsr     rows_open
.row    move.w  (a1),d0
        bmi.s   .end
        bsr     p16_row
        moveq   #0,d0
        move.w  d2,d0
        lea     14(a2,d0.l*2),a5        ; is there room for this one and the end?
        cmp.l   late_end,a5
        bls.s   .room
        clr.l   (a2)+
        bsr     late_close
        bsr     rows_open
.room   move.l  a0,(a2)+
        clr.w   (a2)+
        move.w  d2,(a2)+
.px     move.b  -(a4),d6
        beq.s   .none
        move.w  (a3,d6.w*2),(a2)+
        dbra    d2,.px
        bra.s   .next
.none   move.w  d5,(a2)+
        dbra    d2,.px
.next   move.l  rows_from(pc),a5
        bra.s   .row
.end    clr.l   (a2)+
        bsr     late_close
        addq.l  #2,a7
        movem.l (a7)+,d0-d5/a2-a6
        addq.l  #4,a7
        rts
; an entry of rows -> a2
rows_open:
        move.l  a1,-(a7)
        lea     late_rows,a1
        move.l  #2048,d7
        bsr     late_open
        move.l  (a7)+,a1
        moveq   #0,d6
        rts
rows_from: dc.l 0                       ; the pictures' segment
; An area of one colour, [0x4111]: line, first and last column.  DOS: 0x4019
x_04019:
        tst.b   v16(pc)
        bgt.s   .behind
        bmi     .now
        rts
.behind move.w  faces_sent,d6           ; faces are under way: into the list of rt/late.s
        cmp.w   faces_back,d6
        beq.s   .now
        movem.l d0-d5/a2-a6,-(a7)
        lea     late_area,a1
        move.l  #8+4+6*2*V16H,d7
        bsr     late_open
        moveq   #0,d6
        move.w  d4,d6
        neg.l   d6
        add.l   #G-(GFXD+1),d6
        move.l  d6,a1
        moveq   #0,d5
        move.b  G-(GFXD+$4111),d5
        lea     p16_colour,a3
        clr.w   (a2)+
        move.w  (a3,d5.w*2),(a2)+
        move.w  #2*V16H-1,d5            ; more are not to be expected
.later  move.w  (a1),d0
        bmi.s   .last
        bsr.s   .span
        beq.s   .later
        bsr     p16_at
        move.l  a0,(a2)+
        move.w  d2,(a2)+
        dbra    d5,.later
.last   clr.l   (a2)+
        bsr     late_close
        movem.l (a7)+,d0-d5/a2-a6
        addq.l  #4,a7
        rts
; the span at a1: d1 = its first column, d2 = how many less one; a1 the next.  Equal: none
.span   move.w  -2(a1),d1
        move.w  -4(a1),d2
        subq.l  #6,a1
        sub.w   d1,d2
        addq.w  #1,d2
        beq.s   .rts
        bpl.s   .right
        add.w   d2,d1                   ; from the last to the first: DOS begins one further right
        neg.w   d2
        addq.w  #1,d2
.right  subq.w  #1,d2
        moveq   #1,d7
.rts    rts
.now    SYNC16
        movem.l d0-d5/a2-a6,-(a7)
        moveq   #0,d6
        move.w  d4,d6
        neg.l   d6
        add.l   #G-(GFXD+1),d6
        move.l  d6,a1
        moveq   #0,d5
        move.b  G-(GFXD+$4111),d5
        lea     p16_colour,a3
        move.w  (a3,d5.w*2),d5
.row    move.w  (a1),d0
        bmi.s   .end
        bsr.s   .span
        beq.s   .row
        bsr     p16_at
.px     move.w  d5,(a0)+
        dbra    d2,.px
        bra.s   .row
.end    DONE16
; SI -> a1 the list; a5 = the pictures' segment, a3 = colours, d6 = 0
p16_list:
        moveq   #0,d6
        GW      $55ec,d6
        SEGA    a5
        moveq   #0,d6
        move.w  d4,d6
        neg.l   d6
        add.l   #G-(GFXD+1),d6
        move.l  d6,a1
        lea     p16_colour,a3
        moveq   #0,d6
        rts
; the row at a1 -> a0 its first pixel, a4 just behind its first byte, d2 = how many less one; a1 the next
p16_row:
        move.w  -2(a1),d1
        move.w  -4(a1),d2
        sub.w   d1,d2
        bsr     p16_at
        moveq   #0,d7
        move.w  -6(a1),d7
        neg.l   d7
        lea     1(a5,d7.l),a4
        add.l   #$7fff,a4
        subq.l  #8,a1
        rts

; What the pointer will hide goes to a place of the VGA that is not on the screen, to be put back
; later.  A list at SS:SI: line, first and last column; to [0x4116] on.  DOS: 0x404C
x_0404c:
        tst.b   v16(pc)
        bgt.s   .here
        rts
.here   movem.l d0-d5/a2-a6,-(a7)
        bsr     p16_list
        move.l  a1,a5
        lea     late_save,a1            ; what it hides is there when the faces are
        move.l  #8+4+8*V16H,d7
        bsr     late_open
        addq.b  #1,point_late
        move.l  a5,a1
        move.l  point_new,a4
        move.l  a4,(a2)+
        clr.w   (a4)+
        move.l  v16_page(pc),d4
        sub.l   #(VIEWY+VIEWH)*640+VIEWX*2,d4
        GW      $4116,d5
.row    move.w  (a1),d0
        bmi.s   .end
        move.w  -2(a1),d1
        move.w  -4(a1),d3
        subq.l  #6,a1
        and.w   #$fffc,d1
        and.w   #$fffc,d3
        sub.w   d1,d3
        lsr.w   #2,d3                   ; how many addresses, less one
        bsr     p16_at
        move.l  a0,(a2)+
        move.w  d3,(a2)+
        move.w  d5,(a2)+
        move.l  point_new,a3
        addq.w  #1,(a3)
        cmp.w   #POINTROWS,(a3)
        bhi.s   .on
        sub.l   d4,a0                   ; where that is on the VGA's page
        move.l  a0,d6
        lsr.l   #3,d6
        move.l  v16_block(pc),d7
        lsl.l   #3,d7
        add.w   d7,d6
        move.w  d6,(a4)+
        moveq   #1,d7
        add.w   d3,d7
        move.w  d7,(a4)+
        move.w  d5,(a4)+
.on     add.w   d3,d5
        addq.w  #1,d5
        move.w  #8,v_state              ; the last plane's map mask
        bra.s   .row
.end    clr.l   (a2)+
        move.l  point_new,a3
        cmp.w   #POINTROWS,(a3)
        bhi.s   .many
        move.b  #1,point_saved
.many   bsr     late_close
        movem.l (a7)+,d0-d5/a2-a6
        addq.l  #4,a7
        rts

; ---- areas of one colour --------------------------------------------------------------------
; Spans at SI in the module's data: line, two columns and the brightness at each; a line with bit 15 ends them.  Two
; words in the code say what they do: the colour [0x6D20] at that brightness, or what is behind
; at it.  DOS: 0x4263 with 0x4217, 0x4242, 0x42E3, 0x4329
x_04263:
        HERE16
        moveq   #0,d6
        move.w  d4,d6
        neg.l   d6
        add.l   #G-(GFXD+1),d6
        move.l  d6,a1                   ; the spans
        lea     p16_lit,a3
        move.l  p16_index,a4
        moveq   #0,d5
        move.b  G-(SHADES+$6d20),d5
.next   move.w  (a1),d0
        bpl.s   .span
        DONE16
.span   move.w  d0,d7                   ; its lowest bit: which pixels are brighter
        move.w  -2(a1),d1
        move.w  -4(a1),d2
        move.w  -6(a1),d3
        move.w  -8(a1),d4
        lea     -10(a1),a1
        sub.w   d1,d2
        bge.s   .order
        neg.w   d2
        sub.w   d2,d1
        exg     d3,d4
.order  bsr     p16_at                  ; d2 = how many less one, d3 = brightness of the first, d4 the last
        sub.w   d3,d4
        bne.s   .slope
        lsl.w   #8,d3
        cmp.w   #$bc7,G-(GFXC+$bc3+1)
        bne.s   .behind
        move.b  d5,d3
        move.w  (a3,d3.w*2),d3
.fill   move.w  d3,(a0)+
        dbra    d2,.fill
        bra.s   .next
.behind and.l   #$ff00,d3
        moveq   #0,d0
.dim    move.w  (a0),d0
        move.b  (a4,d0.l),d3
        move.w  (a3,d3.w*2),(a0)+
        dbra    d2,.dim
        bra     .next
; from one brightness to another: 8 bits of a fraction, every other pixel half a step more
.slope  ext.l   d4
        lsl.l   #8,d4
        move.w  d2,d0
        addq.w  #1,d0
        divs.w  d0,d4
        add.w   d4,d4                   ; for two pixels
        lsl.w   #8,d3
        move.w  d3,d0
        add.w   #$80-$40,d0
        add.w   #$80+$40,d3
        lsr.w   #1,d7
        bcc.s   .even
        exg     d0,d3
.even   moveq   #0,d1
        cmp.w   #$c93,G-(GFXC+$bc5+1)
        bne.s   .glass
.two    move.w  d0,d1
        move.b  d5,d1
        move.w  (a3,d1.w*2),(a0)+
        add.w   d4,d0
        exg     d0,d3
        dbra    d2,.two
        bra     .next
.glass  move.l  d7,a5
        moveq   #0,d7
.two2   move.w  d0,d1
        move.w  (a0),d7
        move.b  (a4,d7.l),d1
        move.w  (a3,d1.w*2),(a0)+
        add.w   d4,d0
        exg     d0,d3
        dbra    d2,.two2
        bra     .next

; ---- the whole view through a table ---------------------------------------------------------
; As dark as CX says.  DOS: 0x3DB4
x_03db4:
        HERE16
        ror.w   #8,d2                   ; CL is the brightness
        moveq   #0,d0
        move.w  d2,d0
        neg.l   d0
        add.l   #G-(SHADES+$6d3e),d0
        move.l  d0,a0
        bsr     p16_map
        DONE16
; CX times through another table.  DOS: 0x3DD8
x_03dd8:
        HERE16
        move.w  d2,d5
.again  move.l  #G-(GFXC+$1173),a0
        bsr     p16_map
        subq.w  #1,d5
        bne.s   .again
        DONE16
; every pixel by the table of 256 bytes at a0
p16_map:
        lea     p16_mapped,a1
        move.l  a1,a3
        lea     p16_colour,a4
        moveq   #0,d0
        move.w  #255,d7
.entry  move.b  (a0),d0
        subq.l  #1,a0
        move.w  (a4,d0.w*2),(a1)+
        dbra    d7,.entry
        move.l  p16_index,a4
        move.l  v16_page(pc),a0
        moveq   #0,d0
        moveq   #0,d1
        move.w  #V16H-1,d6
.line   move.w  #V16W/4-1,d7
.four   rept    4
        move.w  (a0),d0
        move.b  (a4,d0.l),d1
        move.w  (a3,d1.w*2),(a0)+
        endr
        dbra    d7,.four
        lea     LINE16-V16W*2(a0),a0
        dbra    d6,.line
        rts

; ---- fades ----------------------------------------------------------------------------------
; The view gets darker in 12 steps, or comes back from black.  DOS makes each one of the picture in
; its memory, takes the next from the one before and keeps a copy for the way back.  Here that picture
; stays as it is, and each step is drawn from it, through all the tables so far at once.
; The arguments: -2(a6) steps, -6(a6) what makes a step, -8(a6) the colour of an empty picture.
; Only for 0x24DE7, the one the game uses, and while the game shows 16-bit pixels.
DARKER  equ     $31430cb7               ; 0x24DE7, as a far pointer
FADES   equ     30546                   ; [0x8AD]: 0 while a fade is going on

; darker, then empty.  DOS: 0x8B00F
x_8b00f:
        movem.l d0-d5/a2-a3/a5,-(a7)
        move.l  g_es,-(a7)              ; and g_ds
        bsr     fade_open
        bne     fade_not
        bsr     fade_none
        moveq   #0,d4
.step   move.w  d4,d0
        bsr     fade_darker
        bsr     fade_view
        addq.w  #1,d4
        cmp.w   -2(a6),d4
        ble.s   .step
        move.w  -8(a6),d0               ; the picture itself is empty afterwards
        move.w  d0,(a6)+
        jsr     f24db4
        subq.l  #2,a6
        jsr     f353d3
        bra.s   fade_done

; from empty to what it is.  DOS: 0x8B052
x_8b052:
        movem.l d0-d5/a2-a3/a5,-(a7)
        move.l  g_es,-(a7)
        bsr     fade_open
        bne     fade_not
        lea     fade_to(pc),a0
        move.w  -8(a6),d0
        move.w  #255,d7
.empty  move.b  d0,(a0)+
        dbra    d7,.empty
        bsr     fade_view
        move.w  -2(a6),d4
        ble.s   .all
        move.w  d4,d0                   ; the first step is made of the empty one
        bra.s   .darker
.step   bsr     fade_none
        move.w  d4,d0
.darker bsr     fade_darker
        bsr     fade_view
        subq.w  #1,d4
        bgt.s   .step
.all    bsr     fade_none
        bsr     fade_view
fade_done:
        move.b  #1,FADES(a4)
        jsr     f1e7b7                  ; the pointer again
        move.l  (a7)+,g_es
        movem.l (a7)+,d0-d5/a2-a3/a5
        addq.l  #4,a7                   ; the original's loop is left out
        rts
fade_not:
        move.l  (a7)+,g_es
        movem.l (a7)+,d0-d5/a2-a3/a5
        rts

; The pointer goes, and the picture comes to the PC's memory if it is only on the page.  Equal: the
; fade can be done here; else all is as the original wants it
fade_open:
        tst.l   v16_start               ; lock.py has no screen
        beq.s   .no
        cmp.l   #DARKER,-6(a6)
        bne.s   .fetch
        clr.b   FADES(a4)
        jsr     f1e7cd
        jsr     p16_picture
        bsr.s   fade_page
        beq.s   .rts
        jsr     f1e7b7                  ; the original hides it once more
        move.b  #1,FADES(a4)
        bra.s   .no
.fetch  jsr     p16_picture
.no     moveq   #1,d6
.rts    rts
; a page to draw to.  Equal: there is one.  Changes d6 d7 a0 a1
fade_page:
        move.l  v16_start,d6
        beq.s   .no
        move.l  d6,a0
        jsr     (a0)
        cmp.b   #1,v16_on
        rts
.no     moveq   #1,d6
        rts
; every colour becomes itself.  Changes d0 a0
fade_none:
        lea     fade_to+256(pc),a0
        move.w  #255,d0
.next   move.b  d0,-(a0)
        dbra    d0,.next
        rts
; and then what 0x3DB4 makes of it with the brightness d0.  Changes d0 d1 d7 a0-a2
fade_darker:
        lsl.w   #8,d0
        moveq   #0,d1
        move.w  d0,d1
        neg.l   d1
        add.l   #G-(SHADES+$6d3e),d1
        move.l  d1,a1
        lea     fade_to(pc),a0
        moveq   #0,d0
        move.w  #255,d7
.next   move.b  (a0),d0
        move.l  a1,a2
        sub.l   d0,a2
        move.b  (a2),(a0)+
        dbra    d7,.next
        rts
; The picture that way, on the screen.  Changes d0-d3 d5-d7 a0-a3
fade_view:
        bsr     fade_page
        bne     .rts                    ; the colours have changed meanwhile: without this step
        lea     fade_to(pc),a0
        lea     p16_colour,a1
        lea     p16_mapped,a3
        move.l  a3,a2
        moveq   #0,d0
        move.w  #255,d7
.colour move.b  (a0)+,d0
        move.w  (a1,d0.w*2),(a2)+
        dbra    d7,.colour
        move.l  v16_page,a1
        moveq   #0,d5                   ; the line
        moveq   #0,d0
        moveq   #0,d1
.line   move.w  d5,d2
        add.w   d2,d2
        neg.w   d2
        move.l  #G-(GFXD+$95c+1),a2
        move.w  (a2,d2.w),d1
        move.l  #G-$4d240+1,a0
        sub.l   d1,a0
        move.w  #V16W/4-1,d7
.four   move.l  -(a0),d2                ; the first pixel is the lowest byte
        move.b  d2,d0
        move.w  (a3,d0.w*2),d3
        swap    d3
        lsr.l   #8,d2
        move.b  d2,d0
        move.w  (a3,d0.w*2),d3
        move.l  d3,(a1)+
        lsr.l   #8,d2
        move.b  d2,d0
        move.w  (a3,d0.w*2),d3
        swap    d3
        lsr.l   #8,d2
        move.w  (a3,d2.w*2),d3
        move.l  d3,(a1)+
        dbra    d7,.four
        lea     LINE16-V16W*2(a1),a1
        addq.w  #1,d5
        cmp.w   #V16H,d5
        bne.s   .line
        tst.b   $7fff-$2c4d(a4)         ; while one plays, 0x353D3 puts the ornament on every step anew
        beq.s   .show
        move.w  d4,-(a7)
        move.b  #1,v16                  ; on the page, as in a view.  The weapon is not drawn in a fade
        jsr     f35290
        move.w  (a7)+,d4
.show   jsr     p16_show
        sf      v16_kept                ; the picture in the PC's memory holds
.rts    rts
fade_to: ds.b   256
        cnop    0,4

; ---- scaled pictures ------------------------------------------------------------------------
; What it takes is in the module's data from 0xB0C on: how a row is read, [0xB0E]: two pixels in a
; byte with 16 colours at 0xB28, or one; how it is written, [0xB10]; where the picture is, [0xB18]
; and [0xB1A]; its width [0xB1C] and height [0xB1E]; its lower left corner [0xB20], [0xB22] and size
; [0xB24], [0xB26] on the screen.  From there upwards, on the screen downwards.  DOS: 0x436E
        rsreset
B_STEP  rs.l    1                       ; from pixel to pixel, 16.16
B_ROW   rs.w    1                       ; from row to row, 8.8
B_AT    rs.w    1                       ; the row, 8.8
B_SRC   rs.l    1                       ; row 0
B_BYTES rs.w    1                       ; from row to row
B_LAST  rs.w    1                       ; pixels to write, less one
B_LEFT  rs.w    1                       ; rows still to write
B_NOW   rs.w    1                       ; the row that is unpacked
B_READ  rs.w    1                       ; 0: two pixels in a byte
B_GLASS rs.w    1                       ; some of its pixels change what is behind them
B_SOME  rs.w    1                       ; some of the 16 colours do
        rs.w    1
B_BASE  rs.l    1                       ; the unpacked row
B_RUN   rs.l    1                       ; where its pixels go: p16_run, or the list of rt/late.s
B_HEAD  rs.l    1                       ; there: the last row, if the next one is the same
B_LATE  rs.w    1                       ; faces are under way: it goes there
B_SIZE  rs.w    0

x_0436e:
        tst.b   v16(pc)
        bgt.s   .late
        bmi.s   .now
        rts
.late   move.w  faces_sent,d6
        cmp.w   faces_back,d6
        beq.s   .now
        movem.l d0-d5/a2-a6,-(a7)
        lea     p16_thing,a6
        move.w  #1,B_LATE(a6)
        bsr     p16_scaled
        movem.l (a7)+,d0-d5/a2-a6
        addq.l  #4,a7
        rts
.now    SYNC16
        movem.l d0-d5/a2-a6,-(a7)
        lea     p16_thing,a6
        clr.w   B_LATE(a6)
        bsr     p16_scaled
        DONE16
p16_nothing:
        rts
p16_scaled:
        moveq   #0,d2
        GW      $b26,d2
        cmp.w   #2,d2
        ble     p16_nothing
        moveq   #0,d3
        GW      $b24,d3
        cmp.w   #2,d3
        ble     p16_nothing
        moveq   #0,d0
        GW      $b1c,d0
        subq.w  #1,d0
        lsl.l   #8,d0
        move.w  d2,d1
        subq.w  #1,d1
        divu.w  d1,d0
        moveq   #0,d1
        move.w  d0,d1                   ; from pixel to pixel
        beq     p16_nothing
        GW      $b20,d4
        move.w  d4,d0                   ; too far right
        add.w   d2,d0
        subq.w  #2,d0
        sub.w   G-(GFXD+$3df8+1),d0
        ble.s   .right
        sub.w   d0,d2
        ble     p16_nothing
.right  moveq   #0,d5                   ; or left
        GW      $3df4,d0
        sub.w   d4,d0
        ble.s   .left
        move.w  d0,d5
        add.w   d0,d4
        sub.w   d0,d2
        ble     p16_nothing
.left   cmp.w   #$200,d2
        bge     p16_nothing
        move.w  d4,d0                   ; DOS has two bytes beside each row that nobody sees
        add.w   d2,d0
        sub.w   #V16W,d0
        ble.s   .fits
        sub.w   d0,d2
        ble     p16_nothing
.fits   subq.w  #1,d2
        move.w  d2,B_LAST(a6)
; the picture's rows
        GW      $b1c,d7
        clr.w   B_READ(a6)
        cmp.w   #$1421,G-(GFXD+$b0e+1)
        beq.s   .pairs
        addq.w  #1,B_READ(a6)
        mulu.w  d1,d5                   ; as many bytes as were cut off
        lsr.l   #8,d5
        bra.s   .bytes
.pairs  lsr.w   #1,d7
.bytes  and.w   #$ff,d7
        move.w  d7,B_BYTES(a6)
        moveq   #0,d6
        GW      $b1a,d6
        cmp.w   #UNPACKED,d6               ; unpacked for this, or not yet: engine.s
        bne.s   .here
        bsr     sprite_there
        bra.s   .there
.here   SEGA    a0
        add.l   #$7fff,a0
.there  GW      $b18,d6
        add.w   d5,d6                   ; for pairs DOS counts pixels as bytes here
        and.l   #$ffff,d6
        sub.l   d6,a0
        move.l  a0,B_SRC(a6)
        lsl.l   #8,d1
        neg.l   d1                      ; offsets grow downwards here
        move.l  d1,B_STEP(a6)
        moveq   #0,d0
        GW      $b1e,d0
        lsl.l   #8,d0
        divu.w  d3,d0
        move.w  d0,B_ROW(a6)
        clr.w   B_AT(a6)
        GW      $b22,d5                 ; the first line
        GW      $3df6,d6
        move.w  d5,d1
        sub.w   d6,d1
        ble.s   .low
        sub.w   d1,d3
        ble     p16_nothing
        mulu.w  d1,d0
        move.w  d0,B_AT(a6)
        move.w  d6,d5
.low    move.w  d5,d1                   ; the last one
        sub.w   d3,d1
        addq.w  #1,d1
        sub.w   G-(GFXD+$3dfa+1),d1
        bge.s   .high
        add.w   d1,d3
        ble     p16_nothing
.high   move.w  d3,B_LEFT(a6)
        move.w  d5,d0
        move.w  d4,d1
        bsr     p16_at
        move.l  a0,a5                   ; the line's first pixel
        move.w  #$ff,B_NOW(a6)
        bsr     p16_dyes                ; a3 = its colours
        move.l  #p16_run,B_RUN(a6)
        tst.w   B_LATE(a6)
        beq.s   .row
        lea     late_rows,a1
        moveq   #0,d7
        move.w  B_LAST(a6),d7
        lsl.l   #4,d7                   ; for a few rows, at least
        add.l   #128,d7
        bsr     late_open
        addq.l  #8,a2
        move.l  a2,B_RUN(a6)
.row    move.w  B_AT(a6),d0
        lsr.w   #8,d0
        cmp.w   B_NOW(a6),d0
        beq     .known
        move.w  d0,B_NOW(a6)
        mulu.w  B_BYTES(a6),d0
        move.l  B_SRC(a6),a0
        sub.l   d0,a0
        clr.l   B_HEAD(a6)
        move.l  B_RUN(a6),a1
        move.l  B_STEP(a6),d1
        move.l  d1,d3
        swap    d3                      ; whole pixels
        move.w  #$ff00,d0               ; so that -n goes to -n, -n + .5 to -n + 1
        moveq   #0,d2
        moveq   #0,d6
        move.w  B_LAST(a6),d7
        move.l  a0,B_BASE(a6)
        clr.w   B_GLASS(a6)
        tst.w   B_READ(a6)
        beq.s   .two
        move.w  #$f9,d5
.byte   move.b  (a0,d2.w),d6
        cmp.w   d5,d6
        bcc.s   .glass
.set    move.w  (a3,d6.w*2),(a1)+
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.byte
        bra.s   .known
.glass  move.w  d6,B_GLASS(a6)
        bra.s   .set
.two    move.w  B_SOME(a6),B_GLASS(a6)
        moveq   #15,d5
.pair   move.w  d2,d6
        asr.w   #1,d6
        bcs.s   .odd
        move.b  (a0,d6.w),d6
        and.w   #$f0,d6
        lsr.w   #4,d6
        move.w  (a3,d6.w*2),(a1)+
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.pair
        bra.s   .known
.odd    move.b  1(a0,d6.w),d6
        and.w   d5,d6
        move.w  (a3,d6.w*2),(a1)+
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.pair
.known  tst.w   B_LATE(a6)
        bne.s   .late
.draw   lea     p16_run,a1
        move.l  a5,a0
        move.w  B_LAST(a6),d7
        tst.w   B_GLASS(a6)
        bne.s   .mixed
        moveq   #T16,d1
.write  move.w  (a1)+,d0
        cmp.w   d1,d0
        beq.s   .skip
        move.w  d0,(a0)+
        dbra    d7,.write
.next   move.w  B_ROW(a6),d0
        add.w   d0,B_AT(a6)
        lea     -LINE16(a5),a5          ; one line up in the engine's picture is down on the screen
        subq.w  #1,B_LEFT(a6)
        bne     .row
        rts
.skip   addq.l  #2,a0
        dbra    d7,.write
        bra.s   .next
.mixed  bsr     p16_through
        bra.s   .next
; The row waits.  Its pixels are at B_RUN, and in front of them there is room for its address, how many lines
; are the same, how many pixels
.late   tst.w   B_GLASS(a6)             ; this has to see what is behind it
        bne.s   .alone
        move.l  B_HEAD(a6),d0
        bne.s   .same
        move.l  B_RUN(a6),a1
        lea     -8(a1),a0
        move.l  a0,B_HEAD(a6)
        move.l  a5,(a0)+
        clr.w   (a0)+
        moveq   #0,d0
        move.w  B_LAST(a6),d0
        move.w  d0,(a0)+
        lea     10(a1,d0.l*2),a1
        move.l  a1,B_RUN(a6)            ; the next one's
        lea     8(a1,d0.l*2),a1         ; and it has room, too
        cmp.l   late_end,a1
        bls.s   .on
        bsr.s   .close                  ; no: without the list from the next line on
        bsr     p16_sync
        bra.s   .on
.same   move.l  d0,a0
        addq.w  #1,4(a0)
.on     move.w  B_ROW(a6),d0
        add.w   d0,B_AT(a6)
        lea     -LINE16(a5),a5
        subq.w  #1,B_LEFT(a6)
        bne     .row
        tst.w   B_LATE(a6)
        beq.s   .rts
; the list has all of it
.close  move.l  B_RUN(a6),a2
        subq.l  #8,a2
        clr.l   (a2)+
        bsr     late_close
        clr.w   B_LATE(a6)
        move.l  #p16_run,B_RUN(a6)
        move.w  #$ff,B_NOW(a6)
.rts    rts
.alone  bsr.s   .close
        bsr     p16_sync
        bra     .row

; The colours for this picture -> a3; B_SOME: 16 colours, and one is above 0xF8
p16_dyes:
        clr.w   B_SOME(a6)
        moveq   #0,d0
        GW      $b10,d3                 ; how a row is written
        lea     p16_colour,a4
        tst.w   B_READ(a6)
        bne.s   .all
        move.l  #G-(GFXD+$b28),a0
        lea     p16_dye4,a3
        move.l  a3,a1
        moveq   #15,d7
.entry  move.b  (a0),d0
        subq.l  #1,a0
        bsr.s   .one
        move.w  d1,(a1)+
        dbra    d7,.entry
        rts
.all    lea     p16_dye8,a3
        cmp.w   p16_dyed,d3             ; the same as last time?
        bne.s   .each
        cmp.w   #$13f9,d3
        bne.s   .same
.each   move.w  d3,p16_dyed
        move.l  a3,a1
.next   bsr.s   .one
        move.w  d1,(a1)+
        addq.b  #1,d0
        bne.s   .next
        clr.w   B_SOME(a6)
.same   rts
; colour d0 -> d1.  0 shows what is behind, and those from 0xF9 on change it, if the row is written so
.one    cmp.w   #$13d6,d3               ; 0x4A26: every pixel
        beq.s   .plain
        tst.b   d0
        beq.s   .none
        cmp.w   #$13f9,d3               ; 0x4A49: one colour
        bne.s   .many
        moveq   #0,d1
        move.b  G-(GFXD+$dc1),d1
        move.w  (a4,d1.w*2),d1
        rts
.many   cmp.w   #$13ab,d3               ; 0x49FB, and not 0x4A29
        bne.s   .plain
        cmp.b   #$f9,d0
        bcs.s   .plain
        move.w  d0,B_SOME(a6)
.none   moveq   #T16,d1
        rts
.plain  move.w  (a4,d0.w*2),d1
        rts

; A row in which some pixels change what is behind them, by tables at 0xE73: a0 = where to, d7 = how
; many less one.  The last one does not.  The tables are in the module's code.  DOS: 0x49ED
p16_through:
        movem.l d4-d5/a5,-(a7)
        cmp.w   #$13ab,G-(GFXD+$b10+1)
        bne     .out
        move.l  #G-(GFXC+$e73),a5
        move.l  B_BASE(a6),a1
        lea     p16_colour,a3
        move.l  p16_index,a4
        move.l  B_STEP(a6),d1
        move.l  d1,d3
        swap    d3
        move.w  #$ff00,d0
        moveq   #0,d2
        moveq   #0,d6
.next   tst.w   B_READ(a6)
        beq.s   .two
        move.b  (a1,d2.w),d6
        bra.s   .got
.two    move.w  d2,d5
        asr.w   #1,d5
        bcs.s   .odd
        move.b  (a1,d5.w),d6
        lsr.w   #4,d6
        bra.s   .pair
.odd    move.b  1(a1,d5.w),d6
        and.w   #15,d6
.pair   neg.w   d6
        move.l  a4,-(a7)
        move.l  #G-(GFXD+$b28),a4
        move.b  (a4,d6.w),d6
        and.w   #$ff,d6
        move.l  (a7)+,a4
.got    tst.w   d6
        beq.s   .none
        cmp.w   #$f9,d6
        bcs.s   .plain
        tst.w   d7
        beq.s   .none
        sub.w   #$f9,d6
        lsl.w   #8,d6
        moveq   #0,d5
        move.w  (a0),d5
        move.b  (a4,d5.l),d6
        neg.w   d6
        move.b  (a5,d6.w),d5
        moveq   #0,d6
        move.b  d5,d6
.plain  move.w  (a3,d6.w*2),(a0)
.none   addq.l  #2,a0
        moveq   #0,d6
        add.w   d1,d0
        addx.w  d3,d2
        dbra    d7,.next
.out    movem.l (a7)+,d4-d5/a5
        rts

        cnop    0,4
p16_thing: ds.b B_SIZE
p16_dyed: ds.w  1                       ; how rows are written that p16_dye8 is made for
        cnop    0,4
p16_run: ds.w   512
p16_dye4: ds.w  16
p16_dye8: ds.w  256
p16_mapped: ds.w 256
p16_index: dc.l P16INDEX                ; 64 K bytes: the number of every colour
