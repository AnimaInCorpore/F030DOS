; The pictures.  Target: MC68030.  Record: film.md#delt, #draw, #falcon
;
; The display has eight planes, sixteen pixels in eight words: a group.  Most
; actors stand still or move up and down only, so a picture is converted once
; for the place of its left edge, into a list of its groups:
;
;   offset.w    320 * line + 16 * column, the picture's top line being 0
;   mask.w      its pixels, the first in bit 15
;   planes      16 bytes
;
; The list is good until the actor's picture, its x or the left or right end
; of its clip window changes.  Drawing copies the groups to the page that is
; not shown.  A page has a map of its groups that are not empty and a list of
; them, with which it is cleared before it is drawn on again.

G_SIZE          equ     20

        macro   EXCHANGE                ; shift, mask, x, y: x's low bits, y's high ones
        move.l  \4,d4
        lsr.l   #\1,d4
        eor.l   \3,d4
        and.l   \2,d4
        eor.l   d4,\3
        lsl.l   #\1,d4
        eor.l   d4,\4
        endm

        macro   HALVES                  ; x's low word, y's high one
        swap    \2
        move.w  \1,d4
        move.w  \2,\1
        move.w  d4,\2
        swap    \2
        endm

; Target artefact: turn the little-endian words of a DELT.  a0 = DELT; returns
; in d0 how many groups it can have, or 0 if it is higher than the screen.
delt_prepare:
        movem.l d3-d4,-(sp)
        moveq   #3,d1
.box    LE      (a0),d0
        move.w  d0,(a0)+
        dbra    d1,.box
        move.w  -4(a0),d3               ; right, less left
        sub.w   -8(a0),d3
        lsr.w   #4,d3
        addq.w  #2,d3                   ; columns at the most
        cmp.w   #WIDTH/16,d3
        bls.s   .columns
        moveq   #WIDTH/16,d3
.columns
        move.w  -2(a0),d4               ; bottom, less top
        sub.w   -6(a0),d4
        addq.w  #1,d4
        cmp.w   #HEIGHT,d4
        bls.s   .lines
        moveq   #0,d3
.lines  mulu.w  d4,d3
.span   LE      (a0),d0
        move.w  d0,(a0)+
        beq.s   .done
        LE      (a0),d1
        move.w  d1,(a0)+
        LE      (a0),d1
        move.w  d1,(a0)+
        lsr.w   #1,d0
        bcs.s   .coded
        add.w   d0,a0
        bra.s   .span
.coded  moveq   #0,d1
        move.b  (a0)+,d1
        lsr.w   #1,d1
        bcs.s   .run
        sub.w   d1,d0
        add.w   d1,a0
        bra.s   .more
.run    addq.l  #1,a0
        sub.w   d1,d0
.more   tst.w   d0
        bgt.s   .coded
        bra.s   .span
.done   move.l  d3,d0
        movem.l (sp)+,d3-d4
        rts

; DOS: 0x914C0 and 0x9F280; record: film.md#draw
draw_actors:
        movem.l d3/a3,-(sp)
        bsr     page_clear
        lea     order,a3
        move.w  actor_count,d3
        bra.s   .next
.actor  move.l  (a3)+,a1
        tst.w   A_SHOWN(a1)
        beq.s   .next
        bsr.s   actor_convert
        bsr     delt_draw
.next   dbra    d3,.actor
        move.l  list_at,a0
        move.w  #-1,(a0)
        st      page_ready
        movem.l (sp)+,d3/a3
        rts

; Target artefact: the list of an actor's groups, made again if it is another
; picture or place.  a1 = actor, which is kept; returns the picture in a0.
actor_convert:
        move.l  A_PICTURES(a1),a0
        move.w  A_STATE(a1),d0
        move.l  (a0,d0.w*4),a0
        move.w  A_X(a1),d0
        move.w  A_LEFT(a1),d1
        move.w  A_RIGHT(a1),d2
        cmp.l   A_KEY(a1),a0
        bne.s   .convert
        cmp.w   A_KEY+4(a1),d0
        bne.s   .convert
        cmp.w   A_KEY+6(a1),d1
        bne.s   .convert
        cmp.w   A_KEY+8(a1),d2
        beq.s   .same
.convert
        move.l  a0,A_KEY(a1)
        movem.w d0-d2,A_KEY+4(a1)
        movem.l a0-a1,-(sp)
        bsr.s   delt_convert
        movem.l (sp)+,a0-a1
.same   rts

; DOS: 0xA2B08, 0xB3584, 0xB3605 for what is drawn; record: film.md#delt
; a0 = prepared DELT, a1 = actor: make the list of its groups.
; The DELT goes to a canvas of a byte a pixel, which is black before and after.
delt_convert:
        movem.l d3-d7/a3-a6,-(sp)
        move.l  a1,-(sp)
        move.w  A_X(a1),d6
        move.w  2(a0),d7
        neg.w   d7                      ; the top line is 0
        move.w  A_LEFT(a1),d0
        bpl.s   .left
        moveq   #0,d0
.left   move.w  d0,clip
        move.w  A_RIGHT(a1),d0
        cmp.w   #WIDTH,d0
        ble.s   .right
        move.w  #WIDTH,d0
.right  move.w  d0,clip+2
        move.l  canvas,a4
        lea     masks,a5
        lea     touched,a6
        lea     clip,a3
        lea     lines,a2
        addq.l  #8,a0                   ; the box
.span   move.w  (a0)+,d0
        beq     .planes
        move.w  (a0)+,d1
        add.w   d6,d1                   ; x
        move.w  (a0)+,d2
        add.w   d7,d2                   ; line
        move.w  (a2,d2.w*2),d2          ; its place
        move.w  d0,d3
        lsr.w   #1,d3                   ; pixels
        cmp.w   (a3),d1
        blt     .cut
        move.w  d1,d4
        add.w   d3,d4
        cmp.w   2(a3),d4
        bgt     .cut
        moveq   #0,d5
        move.w  d2,d5
        add.w   d1,d5
        lea     (a4,d5.l),a1
        and.w   #15,d1                  ; the masks of its groups
        moveq   #-1,d4
        lsr.w   d1,d4
        add.w   d3,d1                   ; pixels from the first group's start
        lsr.w   #4,d5
.group  sub.w   #16,d1
        bge.s   .whole
        moveq   #-1,d2                  ; the last one
        neg.w   d1
        lsl.w   d1,d2
        and.w   d2,d4
        moveq   #0,d1
.whole  tst.w   (a5,d5.w*2)
        bne.s   .touched
        move.w  d5,(a6)+
.touched
        or.w    d4,(a5,d5.w*2)
        moveq   #-1,d4
        addq.w  #1,d5
        tst.w   d1
        bgt.s   .group
        btst    #0,d0
        bne.s   .coded
        subq.w  #1,d3
.raw    move.b  (a0)+,(a1)+
        dbra    d3,.raw
        bra     .span
.coded  moveq   #0,d1
        move.b  (a0)+,d1
        lsr.w   #1,d1
        bcs.s   .run
        sub.w   d1,d3
        bra.s   .literal
.copy   move.b  (a0)+,(a1)+
.literal
        dbra    d1,.copy
        tst.w   d3
        bgt.s   .coded
        bra     .span
.run    sub.w   d1,d3
        move.b  (a0)+,d2
        bra.s   .filled
.fill   move.b  d2,(a1)+
.filled dbra    d1,.fill
        tst.w   d3
        bgt.s   .coded
        bra     .span

; A span that is cut: a pixel at a time.
.cut    btst    #0,d0
        bne.s   .cut_coded
        bra.s   .cut_literal
.cut_raw
        move.b  (a0)+,d0
        bsr.s   .pixel
.cut_literal
        dbra    d3,.cut_raw
        bra     .span
.cut_coded
        moveq   #0,d4
        move.b  (a0)+,d4
        lsr.w   #1,d4
        bcs.s   .cut_run
        sub.w   d4,d3
        bra.s   .cut_copied
.cut_copy
        move.b  (a0)+,d0
        bsr.s   .pixel
.cut_copied
        dbra    d4,.cut_copy
        tst.w   d3
        bgt.s   .cut_coded
        bra     .span
.cut_run
        sub.w   d4,d3
        move.b  (a0)+,d0
        bra.s   .cut_filled
.cut_fill
        bsr.s   .pixel
.cut_filled
        dbra    d4,.cut_fill
        tst.w   d3
        bgt.s   .cut_coded
        bra     .span
.pixel  cmp.w   (a3),d1                 ; d0 at x = d1 of the line at d2
        blt.s   .not
        cmp.w   2(a3),d1
        bge.s   .not
        moveq   #0,d5
        move.w  d2,d5
        add.w   d1,d5
        move.b  d0,(a4,d5.l)
        move.w  d5,a1
        lsr.w   #4,d5
        tst.w   (a5,d5.w*2)
        bne.s   .known
        move.w  d5,(a6)+
.known  move.l  d0,-(sp)
        move.w  a1,d0
        not.w   d0
        and.w   #15,d0
        move.w  (a5,d5.w*2),a1
        exg     d5,a1
        bset    d0,d5
        exg     d5,a1
        move.w  a1,(a5,d5.w*2)
        move.l  (sp)+,d0
.not    addq.w  #1,d1
        rts

; The groups that were touched, to the list; canvas and masks are empty again.
.planes move.w  #-1,(a6)
        move.l  (sp)+,a1
        move.l  a1,-(sp)
        move.l  A_PAINT(a1),d0
        beq.s   .painted
        move.l  d0,a0                   ; a1 = actor, a4 = canvas
        jsr     (a0)
        move.l  (sp),a1
.painted
        move.l  A_CACHE(a1),a1
        move.l  a1,-(sp)
        lea     touched,a6
        move.l  #$0f0f0f0f,d5
        move.l  #$33333333,d6
        move.l  #$55555555,d7
        bra     .new
.convert
        lea     (a5,d0.w*2),a0
        lsl.l   #4,d0
        move.w  d0,(a1)+
        move.w  (a0),(a1)+
        clr.w   (a0)
        lea     (a4,d0.l),a0
        movem.l (a0),d0-d3
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        EXCHANGE 4,d5,d0,d1
        EXCHANGE 4,d5,d2,d3
        EXCHANGE 8,#$00ff00ff,d0,d2
        EXCHANGE 8,#$00ff00ff,d1,d3
        EXCHANGE 1,d7,d0,d2
        EXCHANGE 1,d7,d1,d3
        HALVES  d2,d0
        HALVES  d3,d1
        EXCHANGE 2,d6,d2,d0
        EXCHANGE 2,d6,d3,d1
        move.l  d1,(a1)+
        move.l  d3,(a1)+
        move.l  d0,(a1)+
        move.l  d2,(a1)+
.new    moveq   #0,d0
        move.w  (a6)+,d0
        cmp.w   #-1,d0
        bne     .convert
        move.l  a1,d0
        sub.l   (sp)+,d0
        divu.w  #G_SIZE,d0
        move.l  (sp)+,a1
        move.w  d0,A_CACHED(a1)
        movem.l (sp)+,d3-d7/a3-a6
        rts

; DOS: 0xA2B08, 0xB3584, 0xB3605 for where it is drawn; record: film.md#delt
; a0 = prepared DELT, a1 = actor: its groups to the page.  The lines of the
; clip window are a range of offsets.
delt_draw:
        movem.l d3-d7/a3-a6,-(sp)
        move.w  A_CACHED(a1),d4
        beq     .done
        subq.w  #1,d4
        move.w  A_TOP(a1),d5
        bpl.s   .top
        moveq   #0,d5
.top    move.w  A_BOTTOM(a1),d6
        cmp.w   #HEIGHT,d6
        ble.s   .bottom
        move.w  #HEIGHT,d6
.bottom sub.w   d5,d6
        ble     .done                   ; nothing of it is seen
        move.w  A_Y(a1),d7
        add.w   2(a0),d7                ; the picture's top line
        sub.w   d5,d7
        muls.w  #WIDTH,d5               ; the window's first group
        muls.w  #WIDTH,d6               ; its size
        muls.w  #WIDTH,d7               ; the picture's top in it
        move.l  A_CACHE(a1),a0
        move.l  page_back,a4
        move.l  map_back,a5
        move.l  list_at,a6
.group  moveq   #0,d0
        move.w  (a0)+,d0
        add.l   d7,d0
        cmp.l   d6,d0
        bhs.s   .out
        add.l   d5,d0
        lea     (a4,d0.l),a1
        lsr.w   #4,d0
        move.w  (a0)+,d1
        tst.b   (a5,d0.w)
        bne.s   .over
        st      (a5,d0.w)
        move.w  d0,(a6)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        dbra    d4,.group
        bra.s   .drawn
.out    lea     G_SIZE-2(a0),a0
        dbra    d4,.group
        bra.s   .drawn
.over   not.w   d1                      ; over what is there
        move.w  d1,d0
        swap    d1
        move.w  d0,d1
        rept    4
        move.l  (a1),d0
        and.l   d1,d0
        or.l    (a0)+,d0
        move.l  d0,(a1)+
        endr
        dbra    d4,.group
.drawn  move.l  a6,list_at
.done   movem.l (sp)+,d3-d7/a3-a6
        rts

; Target artefact: take the page that is not shown and clear what is on it.
; Waits until the display has left it.
page_clear:
.shown  tst.b   base_new
        bne.s   .shown
        movem.l a3-a4,-(sp)
        moveq   #1,d0
        sub.w   page,d0
        lea     pages,a0
        move.l  (a0,d0.w*4),a4
        move.l  a4,page_back
        lea     map,a3
        lea     list_space,a2
        tst.w   d0
        beq.s   .first
        lea     GROUPS(a3),a3
        lea     LIST(a2),a2
.first  move.l  a3,map_back
        move.l  a2,list_at
        tst.b   menu_on
        beq.s   .next
        move.w  #GROUPS/4-1,d0          ; the hangar covers all of it
.map    clr.l   (a3)+
        dbra    d0,.map
        bra.s   .cleared
.clear  clr.b   (a3,d0.w)
        lsl.l   #4,d0
        lea     (a4,d0.l),a1
        clr.l   (a1)+
        clr.l   (a1)+
        clr.l   (a1)+
        clr.l   (a1)+
.next   moveq   #0,d0
        move.w  (a2)+,d0
        cmp.w   #-1,d0
        bne.s   .clear
.cleared
        movem.l (sp)+,a3-a4
        rts

; Target artefact: the page that draw_actors has made, from the next vertical
; blank on.  The original copies the picture twice in a transition; the second
; time nothing is left to do.
page_show:
        tst.b   page_ready
        beq.s   .done
        sf      page_ready
        moveq   #1,d0
        sub.w   page,d0
        move.w  d0,page
        lea     pages,a0
        move.l  (a0,d0.w*4),base
        st      base_new
.done   rts

; Target artefact: places for the canvas, the pages and the lists.
video_init:
        lea     canvas_space+15,a0
        lea     canvas,a1
        moveq   #3,d1
.space  move.l  a0,d0
        and.w   #$fff0,d0
        move.l  d0,(a1)+                ; canvas, pages, pages+4, page_space
        add.l   #WIDTH*HEIGHT,a0
        dbra    d1,.space
        lea     lines,a0
        moveq   #0,d0
        move.w  #HEIGHT-1,d1
.line   move.w  d0,(a0)+
        add.w   #WIDTH,d0
        dbra    d1,.line
        moveq   #-1,d0
        move.w  d0,list_space
        move.w  d0,list_space+LIST
        rts
