; The pictures of the animations.  Target: MC68030 and the Falcon's blitter.
; Record: film.md#delt, #draw, films.md#falcon
;
; In an animation up to 53 actors lie over each other, some of the whole width and
; moving a pixel in every frame.  So nothing is made for a place on the display: a
; picture becomes planes once, and the blitter shifts it while it draws.  It draws a
; run of pixels at a time, all eight planes of it with one start: the pixels that the
; run has not in its first and last group are the blitter's end masks, so no mask is
; read, and the next run is worked out while this one is drawn.
;
; Only tiles of 16 x 8 pixels in which something is another than before are drawn, all
; layers of them from the back to the front.  Which these are, is kept in bits, a long
; for each of the 25 rows of tiles, column 0 in bit 31, for each of the three pages.
; The third one is there so that nothing has to wait for the display: page_take.
; What a layer covers completely, the layers behind it leave out: `layers_seen` goes
; from the front to the back for that, before anything is drawn.
;
; A picture's list, all places as in the picture, that is as if it were at 0,0:
;
;   L_LEFT .. L_BOTTOM   its box, the last column and line included
;   L_LINES              how many lines have rows
;   L_KIND               0: groups with masks, as the texts make them; 1: runs of pixels
;   L_SHEET              where another list of the same box is that has all of its
;                        pixels, also the black ones: for a picture of hundreds of
;                        stars, where nothing is behind it; or 0
;   L_ROWS               for each line three longs: its groups as bits, those of them in
;                        which no pixel is missing, and where its runs begin, from the
;                        list's start on
;   runs of pixels       the first one's x and their number, and for each plane as many
;                        words as are needed for them, the first pixel in bit 15; -1 (a
;                        long) is the end of the line
;   groups with masks    a column, a number of groups, and the groups: a mask, the first
;                        pixel in bit 15, and 16 bytes of planes; a column of -1 is the
;                        end of the line

L_LEFT          equ     0
L_TOP           equ     2
L_RIGHT         equ     4
L_BOTTOM        equ     6
L_LINES         equ     8
L_KIND          equ     10
L_SHEET         equ     12
L_ROWS          equ     16

ROW_BITS        equ     0               ; a row
ROW_FULL        equ     4
ROW_RUNS        equ     8
ROW_SIZE        equ     12

SHEET_RUNS      equ     600             ; a picture with so many runs and as wide as the
SHEET_WIDTH     equ     304             ; display has a sheet

; Where an actor is drawn, as in A_DRAWN
PL_LIST         equ     0               ; 0 if it is not
PL_X            equ     4
PL_Y            equ     6
PL_LEFT         equ     8               ; its window, cut to the display
PL_TOP          equ     10
PL_RIGHT        equ     12
PL_BOTTOM       equ     14
PL_LAYER        equ     16
PL_KIND         equ     18              ; A_LIFT
PL_SIZE         equ     20

ALL_GROUPS      equ     $fffff000       ; a line's
TILES           equ     HEIGHT/8        ; rows of tiles

; An actor's tiles, as bits like a line's groups: A_TILES
TI_ANY          equ     0               ; it has a pixel in them
TI_FULL         equ     TILES*4         ; it has all pixels of them
TI_BOX          equ     2*TILES*4       ; its sheet has
TI_BELOW        equ     3*TILES*4       ; if it has a sheet: something is behind it
TI_SEEN         equ     4*TILES*4       ; what has to be drawn of it
TI_SOME         equ     5*TILES*4       ; is there anything of the latter
TI_SIZE         equ     TI_SOME+4

GAP_MOST        equ     3               ; tiles that are drawn in vain rather than to begin again

; The blitter's registers, from the first end mask on
BLIT            equ     $ffff8a28
BL_XSTEP        equ     -8              ; source
BL_YSTEP        equ     -6
BL_FROM         equ     -4
BL_FIRST        equ     0               ; end masks
BL_MIDDLE       equ     2
BL_LAST         equ     4
BL_TO_XSTEP     equ     6               ; destination
BL_TO_YSTEP     equ     8
BL_TO           equ     10
BL_WORDS        equ     14
BL_LINES        equ     16
BL_RULE         equ     18              ; HOP and OP
BL_START        equ     20              ; and the skew

RULE_CLEAR      equ     $0000
RULE_COPY       equ     $0203
START           equ     $c000           ; busy, and the bus is the blitter's until it is done
FXSR            equ     $80             ; read a word more, or one less, in a line
NFSR            equ     $40

; Target artefact: before an animation: nothing is drawn, all pages are to be made.
layers_open:
        lea     dirt_sets,a0
        move.l  #dirt,(a0)+
        move.l  #dirt+TILES*4,(a0)+
        move.l  #dirt+2*TILES*4,(a0)+
        lea     bits_space,a0           ; the groups from a column on, by the column:
        moveq   #20-1,d0                ; -20 to 43
.before move.l  #ALL_GROUPS+1,(a0)+     ; bits 0 and 1 are not on the display: a run that
        dbra    d0,.before              ; goes over its edge has one of them
        move.l  #ALL_GROUPS,d1
        moveq   #20-1,d0
.on     move.l  d1,(a0)+
        lsr.l   #1,d1
        and.w   #$f000,d1
        dbra    d0,.on
        clr.l   (a0)+
        moveq   #23-1,d0
.behind move.l  #2,(a0)+
        dbra    d0,.behind
        lea     tiles_all,a0
        move.l  #ALL_GROUPS,d1
        moveq   #TILES-1,d0
.all    move.l  d1,(a0)+
        dbra    d0,.all
        clr.w   stream_shown
        bsr.s   layers_all
; the lists of the pictures begin again
arena_clear:
        bsr     idle_open
        move.l  arena,arena_at
        lea     picture_lists,a0
        move.w  #4*PICTURES_MOST/4-1,d0
.list   clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        dbra    d0,.list
        rts

; Target artefact: everything on all pages has to be drawn, and no actor is.
layers_all:
        move.l  a3,-(sp)
        lea     dirt,a0
        move.l  #ALL_GROUPS,d1
        moveq   #3*TILES-1,d0
.row    move.l  d1,(a0)+
        dbra    d0,.row
        lea     order,a0
        move.w  actor_count,d0
        bra.s   .next
.actor  move.l  (a0)+,a3
        clr.l   A_DRAWN+PL_LIST(a3)
.next   dbra    d0,.actor
        move.l  (sp)+,a3
        rts

; DOS: 0x914C0 and 0x9F280; record: film.md#draw, films.md#falcon
; The picture of this frame on the page that is not shown.  Returns 0 if there is
; not enough memory.
layers_draw:
        movem.l d3/a3-a5,-(sp)
        bsr     layers_place
        tst.w   d0
        beq     .done
        bsr     page_take
        move.l  page_back,a4
        tst.b   stream_fast
        beq.s   .no_stream
        tst.w   stream_shown
        beq.s   .no_stream
        bsr     cache_clear             ; the blitter wrote what it may still hold
        bsr     stream_cover
        bsr     stream_decode           ; straight onto the page
        move.l  dirt_back,a0            ; and what is left for the layers
        lea     cover_bits,a1
        moveq   #TILES-1,d0
.under  move.l  (a1)+,d1
        and.l   d1,(a0)+
        dbra    d0,.under
.no_stream
        bsr     layers_seen
        tst.l   d0
        beq.s   .drawn                  ; it is as this page has it
        lea     order,a5
        move.w  actor_count,d3
        sub.l   a0,a0
        move.l  stream_actor,d0         ; what is behind it is not seen
        beq.s   .ground
        move.l  d0,a1
        tst.w   A_SHOWN(a1)
        beq.s   .ground
.behind subq.w  #1,d3
        cmp.l   (a5)+,a1
        bne.s   .behind
        move.l  stream_page,a0
.ground bsr     ground_draw
        bra.s   .next
.actor  move.l  (a5)+,a0
        move.l  A_TILES(a0),a1
        lea     A_DRAWN(a0),a0
        tst.l   (a0)
        beq.s   .next
        tst.l   TI_SOME(a1)
        beq.s   .next
        bsr     layer_draw
.next   dbra    d3,.actor
        move.l  dirt_back,a0
        moveq   #TILES-1,d0
.clean  clr.l   (a0)+
        dbra    d0,.clean
        bsr     cache_clear             ; the blitter wrote what it may still hold
.drawn  st      page_ready
        moveq   #1,d0
.done   movem.l (sp)+,d3/a3-a5
        rts

; Target artefact: the page that is drawn now, `page_back`, and what has to be drawn on it,
; `dirt_back`: the one that was shown before this one, or, while the display still has
; that, the third one, and it is the third one then.  A stream takes all of them by turns,
; and so does a test.
page_take:
        moveq   #1,d0
        sub.w   page,d0
        lsl.w   #2,d0
        lea     pages,a0
        ifnd    TAP_ON
        tst.w   stream_shown
        bne.s   .other
        tst.b   base_new
        beq.s   .free
        endc
.other  move.l  (a0,d0.w),d1
        move.l  8(a0),(a0,d0.w)
        move.l  d1,8(a0)
        lea     dirt_sets,a0            ; what belongs to it
        move.l  (a0,d0.w),d1
        move.l  8(a0),(a0,d0.w)
        move.l  d1,8(a0)
        lea     pages,a0
.free   move.l  (a0,d0.w),page_back
        lea     dirt_sets,a0
        move.l  (a0,d0.w),dirt_back
        rts

; Target artefact: what the data cache has of the pages is no longer there.
cache_clear:
        movec   cacr,d0
        bset    #11,d0
        movec   d0,cacr
        rts

; Target artefact: from the front to the back, which of the marked tiles every layer
; has to draw: not those that are full in a layer before it.  What is left for the
; ground is in `open`.  Returns 0 if nothing is marked.
layers_seen:
        movem.l d3-d7/a3-a6,-(sp)
        move.l  dirt_back,a0
        lea     open,a1
        moveq   #0,d1
        moveq   #TILES-1,d0
.copy   move.l  (a0)+,d2
        or.l    d2,d1
        move.l  d2,(a1)+
        dbra    d0,.copy
        move.l  d1,d0
        beq     .done
        move.w  actor_count,d3
        lea     order,a5
        lea     (a5,d3.w*4),a5
        bra     .next
.actor  move.l  -(a5),a4
        cmp.l   stream_actor,a4
        bne.s   .not_stream
        tst.w   A_SHOWN(a4)
        bne     .out
        bra     .next
.not_stream
        move.l  A_TILES(a4),a0
        tst.l   A_DRAWN(a4)
        beq     .next
        lea     TI_FULL(a0),a2
        lea     TI_SEEN(a0),a1
        lea     open,a3
        moveq   #0,d4
        moveq   #TILES-1,d5
.tiles  move.l  (a3),d0
        move.l  (a0)+,d1
        and.l   d0,d1
        move.l  d1,(a1)+
        or.l    d1,d4
        move.l  (a2)+,d2
        not.l   d2
        and.l   d2,d0
        move.l  d0,(a3)+
        dbra    d5,.tiles
        move.l  A_TILES(a4),a0
        move.l  d4,TI_SOME(a0)
        beq.s   .next
        move.l  A_DRAWN+PL_LIST(a4),a1
        tst.l   L_SHEET(a1)
        beq.s   .next
        lea     TI_BELOW(a0),a1         ; what is behind it: all layers from the back on
        move.l  a1,a2
        moveq   #TILES-1,d5
.none   clr.l   (a2)+
        dbra    d5,.none
        move.w  d3,d4
        lea     order,a6
        moveq   #0,d6                   ; and the stream, everywhere
        bra.s   .behind_next
.behind move.l  (a6)+,a3
        cmp.l   stream_actor,a3
        bne.s   .picture
        tst.w   A_SHOWN(a3)
        beq.s   .behind_next
        lea     tiles_all,a2
        bra.s   .add
.picture
        tst.l   A_DRAWN(a3)
        beq.s   .behind_next
        move.l  A_TILES(a3),a2
.add    move.l  a1,a3
        moveq   #TILES-1,d5
.or     move.l  (a2)+,d0
        or.l    d0,(a3)+
        dbra    d5,.or
.behind_next
        dbra    d4,.behind
        lea     TI_BOX(a0),a2           ; where nothing is and its sheet covers all, that
        lea     open,a3                 ; is the ground too
        lea     TI_SEEN(a0),a0
        moveq   #TILES-1,d5
.sheet  move.l  (a1)+,d0
        not.l   d0
        and.l   (a2)+,d0
        and.l   (a0)+,d0
        not.l   d0
        and.l   d0,(a3)+
        dbra    d5,.sheet
.next   dbra    d3,.actor
.out    moveq   #1,d0
.done   movem.l (sp)+,d3-d7/a3-a6
        rts

; Target artefact: where every actor is now; what is not as it was in the frame
; before is marked for all pages.  Returns 0 if a list finds no room.
layers_place:
        movem.l d3-d4/a3-a5,-(sp)
        move.l  stream_actor,d0
        beq.s   .none_streams
        move.l  d0,a0
        move.w  A_SHOWN(a0),d0
        cmp.w   stream_shown,d0
        beq.s   .none_streams
        move.w  d0,stream_shown
        bsr     layers_all              ; it comes or goes
        tst.b   stream_fast
        beq.s   .none_streams
        tst.w   stream_shown
        beq.s   .none_streams
        bsr     stream_begin
.none_streams
        moveq   #0,d4                   ; begun again
.again  lea     order,a4
        move.w  actor_count,d3
        bra     .next
.actor  move.l  (a4)+,a3
        lea     place_now,a5
        clr.l   (a5)
        tst.w   A_SHOWN(a3)
        beq     .compare
        cmp.l   stream_actor,a3
        beq     .compare                ; it marks its groups itself: below
        move.l  A_LIST(a3),d0           ; its own one
        tst.l   A_PICTURES(a3)
        beq.s   .listed
        bsr     layer_list
        tst.l   d0
        beq     .full
.listed move.l  d0,(a5)
        beq.s   .compare
        bsr     place_make
.compare
        lea     A_DRAWN(a3),a0
        move.l  (a5),d0
        cmp.l   (a0),d0
        bne.s   .other
        tst.l   d0
        beq.s   .next                   ; it was not seen and it is not
        movem.l (a5),d0/d1
        cmp.l   PL_X(a0),d1
        bne.s   .other
        movem.l PL_LEFT(a5),d0-d2
        cmp.l   PL_LEFT(a0),d0
        bne.s   .other
        cmp.l   PL_RIGHT(a0),d1
        bne.s   .other
        cmp.l   PL_LAYER(a0),d2
        beq.s   .next
.other  tst.l   (a0)
        beq.s   .was_not
        bsr     tiles_mark
.was_not
        lea     A_DRAWN(a3),a0
        move.l  a5,a1
        moveq   #PL_SIZE/4-1,d0
.copy   move.l  (a1)+,(a0)+
        dbra    d0,.copy
        lea     A_DRAWN(a3),a0
        tst.l   (a0)
        beq.s   .next
        bsr     tiles_make
        bsr     tiles_mark
.next   dbra    d3,.actor
        moveq   #1,d0
        bra.s   .done
.full   bset    #0,d4                   ; all lists away, and those of this frame again
        bne.s   .none
        bsr     layers_all
        bsr     arena_clear
        st      idle_none               ; there is no room for more than it needs
        bra     .again
.none   moveq   #0,d0
.done   movem.l (sp)+,d3-d4/a3-a5
        rts

; Target artefact: a5 = an actor whose list is going to be another: where it was, is
; marked, and it counts as not drawn.
layer_gone:
        tst.l   A_DRAWN(a5)
        beq.s   .done
        move.l  a3,-(sp)
        move.l  a5,a3
        bsr.s   tiles_mark
        clr.l   A_DRAWN(a5)
        move.l  (sp)+,a3
.done   rts

; Target artefact: a3 = actor: its tiles have to be drawn on all pages.
tiles_mark:
        move.l  A_TILES(a3),a0
        lea     dirt,a1
        moveq   #TILES-1,d1
.row    move.l  (a0)+,d0
        beq.s   .next
        or.l    d0,(a1)
        or.l    d0,TILES*4(a1)
        or.l    d0,2*TILES*4(a1)
.next   addq.l  #4,a1
        dbra    d1,.row
        rts

; Target artefact: a3 = actor: in which tiles it has pixels, and in which all.
tiles_make:
        movem.l a4-a5,-(sp)
        lea     A_DRAWN(a3),a0
        move.l  (a0),a1
        move.l  A_TILES(a3),a4
        lea     TI_FULL(a4),a5
        bsr.s   .list
        move.l  (a0),a1
        move.l  L_SHEET(a1),d0
        beq.s   .done
        add.l   d0,a1
        lea     TI_BELOW(a4),a5         ; not needed: it is made later
        exg     a4,a5
        lea     TI_BOX(a5),a5
        bsr.s   .list
.done   movem.l (sp)+,a4-a5
        rts
; a0 = place, a1 = list, a4, a5 = the bits for any and for all pixels; keeps them
.list   movem.l d3-d7/a0/a3-a5,-(sp)
        moveq   #TILES-1,d0
        moveq   #0,d1
        move.l  a4,a2
        move.l  a5,a3
.clear  move.l  d1,(a2)+
        move.l  d1,(a3)+
        dbra    d0,.clear
        bsr     place_lines
        beq     .listed
        move.w  d0,d6                   ; lines
        move.w  d1,d7
        lsr.w   #3,d1
        lea     (a4,d1.w*4),a4
        lea     (a5,d1.w*4),a5
        and.w   #7,d7                   ; the first one in its row of tiles
        bsr     place_columns
        move.l  d0,-(sp)
        moveq   #0,d0                   ; what makes lighter covers nothing
        tst.w   PL_KIND(a0)
        bne.s   .lift
        bsr     place_whole
.lift   move.l  d0,-(sp)                ; (sp) = all of a column in the window, 4(sp) = any
        move.w  PL_X(a0),d3
        moveq   #15,d5
        and.w   d3,d5
        asr.w   #4,d3
.tile   moveq   #8,d4                   ; lines in this row of tiles
        sub.w   d7,d4
        cmp.w   d6,d4
        ble.s   .some
        move.w  d6,d4
.some   sub.w   d4,d6
        move.w  d4,d7
        subq.w  #1,d7
        moveq   #0,d0
        moveq   #-1,d1
.line   or.l    (a2)+,d0
        and.l   (a2)+,d1
        addq.l  #4,a2
        dbra    d7,.line
        cmp.w   #8,d4
        beq.s   .complete
        moveq   #0,d1
.complete
        tst.w   d5
        beq.s   .even
        move.l  d0,d2                   ; also from the column before
        lsr.l   #1,d2
        or.l    d2,d0
        move.l  d1,d2
        lsr.l   #1,d2
        and.l   d2,d1
.even   tst.w   d3
        bmi.s   .to_left
        lsr.l   d3,d0
        lsr.l   d3,d1
        bra.s   .there
.to_left
        neg.w   d3
        lsl.l   d3,d0
        lsl.l   d3,d1
        neg.w   d3
.there  and.l   4(sp),d0
        and.l   (sp),d1
        move.l  d0,(a4)+
        move.l  d1,(a5)+
        moveq   #0,d7
        tst.w   d6
        bne.s   .tile
        addq.l  #8,sp
.listed movem.l (sp)+,d3-d7/a0/a3-a5
        rts

; DOS: 0xA2B08, and 0xB39B0 for the column that a mirrored picture loses;
; record: film.md#delt
; a3 = actor, a5 = its place, whose list is there already.
place_make:
        movem.l d3-d7,-(sp)
        move.l  (a5),a0
        movem.w A_X(a3),d0-d1
        movem.w d0-d1,PL_X(a5)
        movem.w A_LEFT(a3),d2-d5
        tst.w   d2
        bpl.s   .left
        moveq   #0,d2
.left   tst.w   d3
        bpl.s   .top
        moveq   #0,d3
.top    cmp.w   #WIDTH,d4
        ble.s   .right
        move.w  #WIDTH,d4
.right  cmp.w   #HEIGHT,d5
        ble.s   .bottom
        move.w  #HEIGHT,d5
.bottom tst.w   A_MIRROR(a3)
        beq.s   .whole
        move.w  L_LEFT(a0),d6           ; is all of it inside?
        add.w   d0,d6
        cmp.w   d2,d6
        blt.s   .cut
        move.w  L_RIGHT(a0),d6
        add.w   d0,d6
        cmp.w   d4,d6
        bge.s   .cut
        move.w  L_TOP(a0),d6
        add.w   d1,d6
        cmp.w   d3,d6
        blt.s   .cut
        move.w  L_BOTTOM(a0),d6
        add.w   d1,d6
        cmp.w   d5,d6
        blt.s   .whole
.cut    subq.w  #1,d4
.whole  movem.w d2-d5,PL_LEFT(a5)
        move.w  A_LAYER(a3),PL_LAYER(a5)
        move.w  A_LIFT(a3),PL_KIND(a5)
        movem.l (sp)+,d3-d7
        rts

; Target artefact: the lines of a place that are on the display and in its window.
; a0 = place, a1 = list; returns how many in d0, the first one in d1 and its row in a2;
; none if it is beside the display.
place_lines:
        movem.l d3-d4,-(sp)
        moveq   #0,d0
        move.w  PL_X(a0),d1
        cmp.w   #-WIDTH,d1
        ble.s   .done
        cmp.w   #WIDTH,d1
        bge.s   .done
        move.w  PL_LEFT(a0),d1
        cmp.w   PL_RIGHT(a0),d1
        bge.s   .done
        move.w  PL_Y(a0),d3
        add.w   L_TOP(a1),d3            ; its first line
        move.w  d3,d4
        add.w   L_LINES(a1),d4          ; behind its last one
        move.w  PL_TOP(a0),d1
        cmp.w   d3,d1
        bge.s   .top
        move.w  d3,d1
.top    move.w  PL_BOTTOM(a0),d2
        cmp.w   d4,d2
        ble.s   .bottom
        move.w  d4,d2
.bottom sub.w   d1,d2
        ble.s   .done
        move.w  d2,d0
        move.w  d1,d2
        sub.w   d3,d2
        mulu.w  #ROW_SIZE,d2
        lea     L_ROWS(a1,d2.w),a2
.done   movem.l (sp)+,d3-d4
        tst.w   d0
        rts

; Target artefact: the groups of a line that a place's window has something of, in
; d0; a0 = place.  Scratch: d1, d2, a1.
place_columns:
        lea     bits_from,a1
        move.w  PL_LEFT(a0),d1
        lsr.w   #4,d1
        move.l  (a1,d1.w*4),d0
        move.w  PL_RIGHT(a0),d1
        add.w   #15,d1
        lsr.w   #4,d1
        move.l  (a1,d1.w*4),d2
        eor.l   d2,d0
        rts

; Target artefact: the same, of which it has all of.
place_whole:
        lea     bits_from,a1
        move.w  PL_LEFT(a0),d1
        add.w   #15,d1
        lsr.w   #4,d1
        move.l  (a1,d1.w*4),d0
        move.w  PL_RIGHT(a0),d1
        lsr.w   #4,d1
        move.l  (a1,d1.w*4),d1
        and.l   #ALL_GROUPS,d0
        not.l   d1
        and.l   d1,d0
        rts

; Target artefact: the next columns side by side that are to be drawn: d4 = the tiles that
; have to be, d5 = those that may be.  Returns the first one in d0 and the one behind
; the last in d1, and in d4 what is left; the Z flag if there is none.
hull_next:
        bfffo   d4{0:32},d0
        beq.s   .none
        move.l  d3,-(sp)
        move.w  d0,d1
.more   move.l  d4,d2                   ; to the end of the ones
        lsl.l   d1,d2
        not.l   d2
        bfffo   d2{0:32},d2
        add.w   d2,d1
        move.l  d4,d2
        lsl.l   d1,d2
        bfffo   d2{0:32},d2             ; the gap behind it
        beq.s   .end
        cmp.w   #GAP_MOST,d2
        bhi.s   .end
        move.l  d5,d3
        lsl.l   d1,d3
        not.l   d3
        bfffo   d3{0:32},d3             ; may it be drawn?
        cmp.w   d2,d3
        blo.s   .end
        add.w   d2,d1
        bra.s   .more
.end    lea     bits_from,a0
        and.l   (a0,d1.w*4),d4
        move.l  (sp)+,d3
        moveq   #1,d2                   ; clears the Z flag
.none   rts

; Target artefact: the tiles in `open`, black, or as they are on the page a0.
; a4 = the page that is drawn.
ground_draw:
        movem.l d3-d7/a3-a6,-(sp)
        move.l  a0,a5
        lea     BLIT.w,a6
        move.l  #-1,BL_FIRST(a6)
        move.w  #-1,BL_LAST(a6)
        move.w  #2,BL_TO_XSTEP(a6)
        move.w  #2,BL_XSTEP(a6)
        move.w  #RULE_CLEAR,BL_RULE(a6)
        move.l  a5,d0
        beq.s   .rule
        move.w  #RULE_COPY,BL_RULE(a6)
.rule   lea     open,a3
        move.l  dirt_back,a2
        moveq   #0,d7                   ; row of tiles
.row    move.l  (a3,d7.w*4),d4
        move.l  (a2,d7.w*4),d5
        move.w  d7,d6                   ; how many are alike?
.alike  addq.w  #1,d6
        cmp.w   #TILES,d6
        bhs.s   .rows
        cmp.l   (a3,d6.w*4),d4
        bne.s   .rows
        cmp.l   (a2,d6.w*4),d5
        beq.s   .alike
.rows   bsr     hull_next
        beq.s   .next
        sub.w   d0,d1
        move.w  d7,d2                   ; from there
        mulu.w  #8*WIDTH,d2
        lsl.w   #4,d0
        ext.l   d0
        add.l   d0,d2
        move.l  a4,a1
        add.l   d2,a1
        lsl.w   #3,d1                   ; words
        move.w  #WIDTH+2,d0
        sub.w   d1,d0
        sub.w   d1,d0
        move.w  d0,BL_TO_YSTEP(a6)
        move.l  a1,BL_TO(a6)
        move.w  d1,BL_WORDS(a6)
        move.l  a5,d1
        beq.s   .black
        move.w  d0,BL_YSTEP(a6)
        add.l   a5,d2
        move.l  d2,BL_FROM(a6)
.black  move.w  d6,d0
        sub.w   d7,d0
        lsl.w   #3,d0
        move.w  d0,BL_LINES(a6)
        move.w  #START,BL_START(a6)
        bra.s   .rows
.next   move.w  d6,d7
        cmp.w   #TILES,d7
        blo.s   .row
        movem.l (sp)+,d3-d7/a3-a6
        rts

; DOS: 0xA2B08, 0xB3584, 0xB3605, mirrored 0xA2C4C, 0xB3790, 0xB39B0;
; record: film.md#delt
; a0 = place, a1 = its tiles, on the page `page_back`: what is to be drawn of it.
layer_draw:
        movem.l a2-a5,-(sp)
        move.l  (a0),a5
        lea     TI_SEEN(a1),a2
        tst.w   L_KIND(a5)
        beq.s   .groups
        tst.w   PL_KIND(a0)
        bne.s   .lift
        move.l  a1,a4
        tst.l   L_SHEET(a5)
        bne.s   .sheet
        move.l  dirt_back,a3
        move.l  a5,a1
        bsr     runs_draw
        bra.s   .done
.lift   move.l  a5,a1
        bsr     lift_draw
        bra.s   .done
.groups move.l  a5,a1
        bsr     groups_draw
.done   movem.l (sp)+,a2-a5
        rts

; where nothing is behind it, all of its sheet; where something is, its runs
.sheet  movem.l d3/a0/a4-a5,-(sp)
        lea     TI_BELOW(a4),a4
        lea     tiles_some,a3
        move.l  dirt_back,a5
        moveq   #TILES-1,d3
        moveq   #0,d2
.black  move.l  (a4)+,d0
        not.l   d0
        move.l  (a2)+,d1
        and.l   d0,d1
        or.l    d1,d2
        and.l   (a5)+,d0
        move.l  d0,TILES*4(a3)
        move.l  d1,(a3)+
        dbra    d3,.black
        movem.l (sp)+,d3/a0/a4-a5
        tst.l   d2
        beq.s   .behind
        movem.l a0/a4-a5,-(sp)
        move.l  a5,a1
        add.l   L_SHEET(a5),a1
        lea     tiles_some,a2
        lea     tiles_some+TILES*4,a3
        lea     tiles_all,a4            ; it has all pixels of its box
        bsr     runs_draw
        movem.l (sp)+,a0/a4-a5
.behind movem.l d3/a0/a4,-(sp)
        lea     TI_BELOW(a4),a0
        lea     TI_SEEN(a4),a2
        lea     tiles_some,a3
        moveq   #TILES-1,d3
        moveq   #0,d2
.over   move.l  (a0)+,d0
        and.l   (a2)+,d0
        or.l    d0,d2
        move.l  d0,(a3)+
        dbra    d3,.over
        movem.l (sp)+,d3/a0/a4
        tst.l   d2
        beq     .done
        lea     tiles_some,a2
        move.l  dirt_back,a3
        move.l  a5,a1
        bsr     runs_draw
        bra     .done

; What runs_draw works with, `drawing`
SD_LIST         equ     0
SD_ANY          equ     4               ; for the next row of tiles: has it pixels there,
SD_MUST         equ     8               ; what is to be drawn, what may be
SD_MAY          equ     12
SD_ROW          equ     16              ; the next lines, in the list and on the page
SD_PAGE         equ     20
SD_ALL_ROW      equ     24              ; lines that are drawn without a cut, if any
SD_ALL_PAGE     equ     28
SD_ALL_LINES    equ     32
SD_LINES        equ     34              ; that are left
SD_X            equ     36
SD_LEFT         equ     38              ; the window
SD_RIGHT        equ     40
SD_INSIDE       equ     42              ; it cuts nothing off
SD_SIZE         equ     44

; Target artefact: a0 = place, a1 = list, a2 = the tiles that have to be drawn, a3 = those
; that may be, a4 = those in which the list has pixels: the runs that are in them.
runs_draw:
        movem.l d3-d7/a3-a6,-(sp)
        lea     drawing,a6
        movem.l a1/a4,SD_LIST(a6)
        movem.l a2/a3,SD_MUST(a6)
        bsr     place_lines
        beq     .done
        move.l  a2,SD_ROW(a6)
        move.w  d0,SD_LINES(a6)
        move.w  d1,d3
        mulu.w  #WIDTH,d1
        add.l   page_back,d1
        move.l  d1,SD_PAGE(a6)
        move.w  d3,d0
        lsr.w   #3,d0
        lsl.w   #2,d0
        ext.l   d0
        add.l   d0,SD_ANY(a6)
        add.l   d0,SD_MUST(a6)
        add.l   d0,SD_MAY(a6)
        move.w  PL_X(a0),d2
        move.w  d2,SD_X(a6)
        movem.w PL_LEFT(a0),d0/d1/d4    ; left, top, right
        move.w  d0,SD_LEFT(a6)
        move.w  d4,SD_RIGHT(a6)
        clr.w   SD_INSIDE(a6)
        move.w  L_LEFT(a1),d1
        add.w   d2,d1
        cmp.w   d0,d1
        blt.s   .cuts
        add.w   L_RIGHT(a1),d2
        cmp.w   d4,d2
        bge.s   .cuts
        st      SD_INSIDE(a6)
.cuts   clr.w   SD_ALL_LINES(a6)
        lea     BLIT.w,a2
        move.l  #-1,BL_FIRST(a2)
        move.l  #2<<16+2,BL_XSTEP(a2)
        move.w  #16,BL_TO_XSTEP(a2)
        move.w  #RULE_COPY,BL_RULE(a2)

.row    moveq   #7,d0                   ; the lines to the end of this row of tiles
        and.w   d3,d0
        moveq   #8,d6
        sub.w   d0,d6
        cmp.w   SD_LINES(a6),d6
        ble.s   .lines
        move.w  SD_LINES(a6),d6
.lines  move.l  SD_MUST(a6),a0
        move.l  (a0)+,d4
        move.l  a0,SD_MUST(a6)
        move.l  SD_MAY(a6),a0
        move.l  (a0)+,d5
        move.l  a0,SD_MAY(a6)
        move.l  SD_ANY(a6),a0
        move.l  (a0)+,d7
        move.l  a0,SD_ANY(a6)
        bsr     hull_next
        beq.s   .nothing
        tst.w   SD_INSIDE(a6)
        beq.s   .cut
        move.l  (a0,d0.w*4),d2          ; a0 = bits_from: is all that it has in them?
        not.l   d2
        or.l    (a0,d1.w*4),d2
        and.l   d7,d2
        bne.s   .cut
        tst.w   SD_ALL_LINES(a6)
        bne.s   .longer
        move.l  SD_ROW(a6),SD_ALL_ROW(a6)
        move.l  SD_PAGE(a6),SD_ALL_PAGE(a6)
.longer add.w   d6,SD_ALL_LINES(a6)
        bra.s   .on
.cut    movem.w d0-d1,-(sp)
        bsr.s   .all
        movem.w (sp)+,d0-d1
.hull   lsl.w   #4,d0                   ; as pixels, in the window
        lsl.w   #4,d1
        cmp.w   SD_LEFT(a6),d0
        bge.s   .left
        move.w  SD_LEFT(a6),d0
.left   cmp.w   SD_RIGHT(a6),d1
        ble.s   .right
        move.w  SD_RIGHT(a6),d1
.right  movem.l d3-d6/a2/a6,-(sp)
        move.w  d0,a3
        move.w  d1,a4
        move.w  SD_X(a6),d7
        move.l  SD_ROW(a6),a0
        move.l  SD_PAGE(a6),a1
        bsr     runs_cut
        movem.l (sp)+,d3-d6/a2/a6
        bsr     hull_next
        bne.s   .hull
        bra.s   .on
.nothing
        bsr.s   .all
.on     move.w  d6,d0
        mulu.w  #ROW_SIZE,d0
        add.l   d0,SD_ROW(a6)
        move.w  d6,d0
        mulu.w  #WIDTH,d0
        add.l   d0,SD_PAGE(a6)
        add.w   d6,d3
        sub.w   d6,SD_LINES(a6)
        bne     .row
        bsr.s   .all
.done   movem.l (sp)+,d3-d7/a3-a6
        rts

; those that need no cut
.all    move.w  SD_ALL_LINES(a6),d0
        beq.s   .none
        clr.w   SD_ALL_LINES(a6)
        movem.l d3-d6,-(sp)
        move.w  d0,d6
        move.w  SD_X(a6),d7
        move.l  SD_ALL_ROW(a6),a0
        move.l  SD_ALL_PAGE(a6),a1
        move.l  ROW_RUNS(a0),a0
        add.l   SD_LIST(a6),a0
        bsr.s   runs_whole
        movem.l (sp)+,d3-d6
.none   rts

; Target artefact: the runs of d6 lines: a0 = the first one, a1 = the line on the page,
; d7 = x of the picture, a2 = the blitter.  In every case the next one is read before the
; blitter begins, and worked out while it draws.
runs_whole:
        move.w  #2,BL_YSTEP(a2)
        move.l  (a0)+,d0
        bmi     .line
.run    move.w  d0,d1                   ; pixels
        swap    d0
        add.w   d7,d0                   ; where
        moveq   #15,d2
        move.w  d1,d3
        add.w   d2,d3
        lsr.w   #4,d3                   ; its words
        and.w   d0,d2                   ; the first one's place in its group
        eor.w   d2,d0
        lea     (a1,d0.w),a4            ; the group
        add.w   d2,d1
        moveq   #-1,d4
        lsr.w   d2,d4                   ; the first mask
        neg.w   d1
        moveq   #15,d5
        and.w   d1,d5
        moveq   #-1,d0
        lsl.w   d5,d0                   ; and the last
        asr.w   #4,d1                   ; groups, negative
        cmp.w   #-1,d1
        bne.s   .two
        and.w   d0,d4
.two    move.w  d1,d5
        add.w   d3,d5                   ; one more than it has words?
        lsl.w   #6,d5
        neg.w   d5                      ; NFSR
        or.w    d5,d2
        or.w    #START,d2
        lsl.w   #4,d3
        lea     (a0,d3.w),a5            ; behind it
        moveq   #18,d5
        neg.w   d1
        move.w  d1,d3
        lsl.w   #4,d3
        sub.w   d3,d5                   ; from the last group to the next plane
        move.w  d4,(a2)
        move.w  d0,BL_LAST(a2)
        move.w  d5,BL_TO_YSTEP(a2)
        move.l  a4,BL_TO(a2)
        move.w  d1,BL_WORDS(a2)
        move.l  a0,BL_FROM(a2)
        move.w  #8,BL_LINES(a2)
        move.l  a5,a0
        move.l  (a0)+,d0
        move.w  d2,BL_START(a2)
        tst.l   d0
        bpl.s   .run
.line   lea     WIDTH(a1),a1
        subq.w  #1,d6
        beq.s   .done
        move.l  (a0)+,d0
        bpl     .run
        bra.s   .line
.done   rts

; Target artefact: the same, only from pixel a3 to a4 of the line; a0 = the row of the first
; line.  The runs of a line are in order: none is looked at behind the last pixel.
runs_cut:
        lea     ROW_RUNS(a0),a0
        swap    d7
        move.w  d6,d7                   ; lines
        swap    d7
        move.l  a0,d6                   ; the next row
        bra     .line
.before move.l  a5,a0
        move.l  (a0)+,d0
        bmi     .end
.run    move.w  d0,d1
        swap    d0
        add.w   d7,d0                   ; from d0
        cmp.w   a4,d0
        bge     .end
        moveq   #15,d3
        add.w   d1,d3
        lsr.w   #4,d3                   ; its words
        move.w  d3,d2
        lsl.w   #4,d2
        lea     (a0,d2.w),a5            ; behind it
        add.w   d0,d1                   ; to d1
        cmp.w   a3,d1
        ble.s   .before
        cmp.w   a4,d1                   ; but not beyond a4
        ble.s   .right
        move.w  a4,d1
.right  move.w  a3,d2                   ; and from d2 on
        cmp.w   d0,d2
        bge.s   .left
        move.w  d0,d2
.left   moveq   #-1,d4
        moveq   #15,d5
        and.w   d2,d5
        lsr.w   d5,d4                   ; the first mask
        swap    d4
        neg.w   d1
        moveq   #15,d5
        and.w   d1,d5
        lsl.w   d5,d4                   ; and the last
        asr.w   #4,d1
        lsr.w   #4,d2                   ; the first group
        move.w  d2,d5
        lsl.w   #4,d5
        lea     (a1,d5.w),a6
        add.w   d2,d1                   ; groups, negative
        moveq   #15,d5
        and.w   d0,d5                   ; the skew
        asr.w   #4,d0
        sub.w   d0,d2                   ; the word that begins in the first group
        move.w  d2,d0
        sub.w   d1,d0                   ; and behind the last one that is read
        tst.w   d5
        beq.s   .even
        tst.w   d2
        beq.s   .even
        subq.w  #1,d2                   ; also the one before it
        or.w    #FXSR,d5
.even   cmp.w   #-1,d1
        beq     .one
        cmp.w   d3,d0
        ble.s   .words
        move.w  d3,d0                   ; the last group has none that begins in it
        or.w    #NFSR,d5
.words  swap    d4
.masks  sub.w   d0,d3                   ; from the last word that is read to the same one
        addq.w  #1,d3                   ; as the first in the next plane
        add.w   d2,d3
        add.w   d3,d3
        add.w   d2,d2
        add.w   d2,a0
        or.w    #START,d5
        move.w  d4,(a2)
        swap    d4
        move.w  d4,BL_LAST(a2)
        move.w  d3,BL_YSTEP(a2)
        move.l  a0,BL_FROM(a2)
        move.l  a6,BL_TO(a2)
        move.w  d1,d0
        lsl.w   #4,d0
        add.w   #18,d0
        move.w  d0,BL_TO_YSTEP(a2)
        neg.w   d1
        move.w  d1,BL_WORDS(a2)
        move.w  #8,BL_LINES(a2)
        move.l  a5,a0
        move.l  (a0)+,d0
        move.w  d5,BL_START(a2)
        tst.l   d0
        bpl     .run
.end    lea     WIDTH(a1),a1
        sub.l   #1<<16,d7
        cmp.l   #1<<16,d7
        blo.s   .done
.line   move.l  d6,a0
        add.l   #ROW_SIZE,d6
        move.l  (a0),a0
        add.l   drawing+SD_LIST,a0
        move.l  (a0)+,d0
        bpl     .run
        bra.s   .end
.one    move.l  d4,d1                   ; first and last at once
        swap    d1
        and.w   d1,d4
        moveq   #-1,d1
        bra.s   .masks
.done   rts

; a long of planes over what is there; the pixels to keep are d2
        macro   OVER
        move.l  (a1),d1
        and.l   d2,d1
        or.l    (a0)+,d1
        move.l  d1,(a1)+
        endm

; Target artefact: a0 = place, whose x is the left edge, a1 = list, a2 = the tiles to be
; drawn: groups with masks, as the texts make them, by the CPU.
groups_draw:
        movem.l d3-d7/a3-a6,-(sp)
        move.l  a1,a5
        move.l  a2,a6                   ; the tiles, by rows
        bsr     cache_clear
        bsr     place_lines
        beq     .done
        move.w  d0,d7
        move.w  d1,d6                   ; line
        mulu.w  #WIDTH,d1
        move.l  page_back,a4
        add.l   d1,a4
.line   move.w  d6,d0
        lsr.w   #3,d0
        move.l  (a6,d0.w*4),d5
        and.l   ROW_BITS(a2),d5
        beq.s   .next
        move.l  ROW_RUNS(a2),a0
        add.l   a5,a0
.run    move.w  (a0)+,d4                ; column
        bmi.s   .next
        move.w  (a0)+,d0
        move.l  d5,d3
        lsl.l   d4,d3
        lsl.w   #4,d4
        lea     (a4,d4.w),a1
        bra.s   .count
.group  add.l   d3,d3
        bcc.s   .not
        move.w  (a0)+,d1
        not.w   d1
        move.w  d1,d2
        swap    d2
        move.w  d1,d2
        OVER
        OVER
        OVER
        OVER
        dbra    d0,.group
        bra.s   .run
.not    lea     18(a0),a0
        lea     16(a1),a1
.count  dbra    d0,.group
        bra.s   .run
.next   lea     ROW_SIZE(a2),a2
        lea     WIDTH(a4),a4
        addq.w  #1,d6
        subq.w  #1,d7
        bne.s   .line
.done   movem.l (sp)+,d3-d7/a3-a6
        rts

; DOS: 0x64C10; record: films.md#a-highlight
; a0 = place, a1 = list, a2 = the tiles to be drawn: 0x70 more for what is there: a one
; for planes 4 to 6, with its carry.
lift_draw:
        movem.l d3-d7/a3-a6,-(sp)
        move.l  a1,a5
        move.l  a2,a6
        move.l  a0,a3
        bsr     cache_clear
        bsr     place_lines
        beq     .done
        move.w  d0,-(sp)                ; lines
        move.w  d1,d7                   ; line
        mulu.w  #WIDTH,d1
        move.l  page_back,a4
        add.l   d1,a4
.line   move.w  d7,d0
        lsr.w   #3,d0
        move.l  (a6,d0.w*4),d5
        beq     .next
        move.l  ROW_RUNS(a2),a0
        add.l   a5,a0
.run    move.l  (a0)+,d0
        bmi     .next
        move.w  d0,d1                   ; from d0 to d1
        swap    d0
        moveq   #15,d2
        add.w   d1,d2
        and.w   #$fff0,d2
        add.w   d2,a0                   ; the next run
        add.w   PL_X(a3),d0
        add.w   d0,d1
        cmp.w   PL_LEFT(a3),d0
        bge.s   .left
        move.w  PL_LEFT(a3),d0
.left   cmp.w   PL_RIGHT(a3),d1
        ble.s   .right
        move.w  PL_RIGHT(a3),d1
.right  sub.w   d0,d1                   ; pixels
        ble.s   .run
.group  move.w  d0,d2                   ; those in this group
        lsr.w   #4,d2
        moveq   #15,d3
        and.w   d0,d3
        moveq   #-1,d4
        lsr.w   d3,d4
        neg.w   d3
        add.w   #16,d3                  ; up to its end
        cmp.w   d3,d1
        bhs.s   .to_end
        move.w  d3,d6
        sub.w   d1,d6
        lsr.w   d6,d4
        lsl.w   d6,d4
        move.w  d1,d3
.to_end add.w   d3,d0
        sub.w   d3,d1
        moveq   #31,d3
        sub.w   d2,d3
        btst    d3,d5
        beq.s   .group_done
        lsl.w   #4,d2
        lea     8(a4,d2.w),a1
        movem.l d0-d1,-(sp)
        moveq   #0,d2
        moveq   #3-1,d6
.add    move.w  (a1),d1
        move.w  d1,d3
        and.w   d4,d3
        or.w    d2,d3
        eor.w   d4,d1
        eor.w   d2,d1
        move.w  d1,(a1)+
        move.w  d3,d2
        dbra    d6,.add
        eor.w   d2,(a1)
        movem.l (sp)+,d0-d1
.group_done
        tst.w   d1
        bgt.s   .group
        bra     .run
.next   lea     ROW_SIZE(a2),a2
        lea     WIDTH(a4),a4
        addq.w  #1,d7
        subq.w  #1,(sp)
        bne     .line
        addq.l  #2,sp
.done   movem.l (sp)+,d3-d7/a3-a6
        rts

; Target artefact: a3 = actor: the list of its picture in d0, made if there is none
; yet; 0 if there is no room for it.
layer_list:
        move.w  A_STATE(a3),d0
        bsr     list_place
        move.l  (a1),d0
        bne.s   .there
        tst.b   idle_busy               ; perhaps it is being made just now
        beq.s   .make
        bsr     idle_finish
        bra.s   layer_list
.make   move.l  (a0),a0
        movem.w A_BOXX(a3),d0-d1
        move.l  a1,-(sp)
        bsr.s   planes_make
        move.l  (sp)+,a1
        move.l  d0,(a1)
.there  rts

; What planes_make has on the stack
PM_CANVAS       equ     0               ; the box's first group, on the canvas and in `masks`
PM_MASKS        equ     4
PM_ROW          equ     8
PM_LINES        equ     12
PM_LEFT         equ     14              ; in the first word of `masks`: the box's first pixel,
PM_BEHIND       equ     16              ; and the one behind its last
PM_COLUMNS      equ     18
PM_COLUMN       equ     20              ; the box's first one
PM_MIRROR       equ     22
PM_COUNT        equ     24              ; runs
PM_LIST         equ     26
PM_LEFT_LINES   equ     30
PM_SIZE         equ     32

LINE_MOST       equ     ROW_SIZE+WIDTH/2*(4+16)+4       ; bytes of a line, at the most

; DOS: 0xA2B08, 0xB3584, mirrored 0xA2C4C, 0xB3790; record: film.md#delt
; a0 = prepared DELT, d2 = its mirrors (1 across, 2 down), d0 and d1 = left + right
; and top + bottom of the actor's box, in which it is mirrored.  Returns its list, or
; 0 if there is no room.  The canvas and `masks` are empty before and after.
planes_make:
        movem.l d3-d7/a3-a6,-(sp)
        lea     -PM_SIZE(sp),sp
        move.w  d2,PM_MIRROR(sp)
        move.w  d0,d6
        move.w  d1,d7
        move.l  arena_at,a1
        move.l  a1,PM_LIST(sp)
        movem.w (a0)+,d0-d1/d3-d4       ; left, top, right, bottom
        btst    #0,d2
        beq.s   .across
        neg.w   d0
        neg.w   d3
        exg     d0,d3
        add.w   d6,d0
        add.w   d6,d3
.across btst    #1,d2
        beq.s   .down
        neg.w   d1
        neg.w   d4
        exg     d1,d4
        add.w   d7,d1
        add.w   d7,d4
.down   move.l  arena_end,d5
        sub.l   a1,d5
        cmp.l   #L_ROWS+LINE_MOST,d5
        blt     .no
        movem.w d0-d1/d3-d4,(a1)
        clr.w   L_LINES(a1)
        move.w  #1,L_KIND(a1)
        clr.l   L_SHEET(a1)
        tst.w   (a0)                    ; a picture without pixels
        beq     .empty
        clr.w   PM_COUNT(sp)
        move.w  d4,d2
        sub.w   d1,d2
        addq.w  #1,d2
        move.w  d2,L_LINES(a1)
        move.w  d2,PM_LINES(sp)
        moveq   #15,d5
        and.w   d0,d5
        move.w  d5,PM_LEFT(sp)
        add.w   d3,d5
        sub.w   d0,d5
        addq.w  #1,d5
        move.w  d5,PM_BEHIND(sp)
        lsr.w   #4,d0
        lsr.w   #4,d3
        move.w  d0,PM_COLUMN(sp)
        sub.w   d0,d3
        addq.w  #1,d3
        move.w  d3,PM_COLUMNS(sp)
        lea     masks,a5
        move.w  d1,d4
        mulu.w  #WIDTH/8,d4
        add.l   d4,a5
        add.w   d0,d0
        add.w   d0,a5
        move.l  a5,PM_MASKS(sp)
        lsl.w   #3,d0
        lsl.l   #3,d4
        add.l   d0,d4
        add.l   canvas,d4
        move.l  d4,PM_CANVAS(sp)
        lea     masks,a5
        lea     lines,a2
        move.l  canvas,a4
.span   IDLE
        move.w  (a0)+,d0
        beq     .listed
        move.w  (a0)+,d1                ; x
        move.w  (a0)+,d2                ; line
        btst    #1,PM_MIRROR+1(sp)
        beq.s   .line
        neg.w   d2
        add.w   d7,d2
.line   moveq   #0,d5
        move.w  (a2,d2.w*2),d5
        move.w  d0,d3
        lsr.w   #1,d3                   ; pixels
        btst    #0,PM_MIRROR+1(sp)
        beq.s   .x
        neg.w   d1
        add.w   d6,d1
        sub.w   d3,d1
        addq.w  #1,d1
.x      add.w   d1,d5                   ; its leftmost pixel
        lea     (a4,d5.l),a1
        and.w   #15,d1
        moveq   #-1,d4
        lsr.w   d1,d4
        add.w   d3,d1
        lsr.w   #4,d5
        lea     (a5,d5.w*2),a3
.group  sub.w   #16,d1
        bge.s   .whole
        moveq   #-1,d2                  ; the last one
        neg.w   d1
        lsl.w   d1,d2
        and.w   d2,d4
        moveq   #0,d1
.whole  or.w    d4,(a3)+
        moveq   #-1,d4
        tst.w   d1
        bgt.s   .group
        btst    #0,PM_MIRROR+1(sp)
        bne.s   .turned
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
.turned add.w   d3,a1                   ; from right to left
        btst    #0,d0
        bne.s   .turned_coded
        subq.w  #1,d3
.turned_raw
        move.b  (a0)+,-(a1)
        dbra    d3,.turned_raw
        bra     .span
.turned_coded
        moveq   #0,d1
        move.b  (a0)+,d1
        lsr.w   #1,d1
        bcs.s   .turned_run
        sub.w   d1,d3
        bra.s   .turned_literal
.turned_copy
        move.b  (a0)+,-(a1)
.turned_literal
        dbra    d1,.turned_copy
        tst.w   d3
        bgt.s   .turned_coded
        bra     .span
.turned_run
        sub.w   d1,d3
        move.b  (a0)+,d2
        bra.s   .turned_filled
.turned_fill
        move.b  d2,-(a1)
.turned_filled
        dbra    d1,.turned_fill
        tst.w   d3
        bgt.s   .turned_coded
        bra     .span


; its rows and runs
.listed move.l  PM_LIST(sp),a1
        lea     L_ROWS(a1),a2
        move.l  a2,PM_ROW(sp)
        moveq   #0,d0
        move.w  L_LINES(a1),d0
        mulu.w  #ROW_SIZE,d0
        lea     (a2,d0.l),a1            ; the runs
        move.l  PM_MASKS(sp),a5
        move.l  PM_CANVAS(sp),a3
        move.w  PM_LINES(sp),PM_LEFT_LINES(sp)
.row    IDLE
        move.l  arena_end,d0
        sub.l   a1,d0
        cmp.l   #LINE_MOST,d0
        blt     .full
        moveq   #0,d0                   ; its groups, and the full ones, as bits
        moveq   #0,d1
        moveq   #31,d2
        sub.w   PM_COLUMN(sp),d2
        move.l  a5,a0
        move.w  PM_COLUMNS(sp),d4
        bra.s   .groups_next
.groups move.w  (a0)+,d3
        beq.s   .none
        bset    d2,d0
        not.w   d3
        bne.s   .none
        bset    d2,d1
.none   subq.w  #1,d2
.groups_next
        dbra    d4,.groups
        move.l  PM_ROW(sp),a2
        move.l  d0,(a2)+
        move.l  d1,(a2)+
        move.l  a1,d0
        sub.l   PM_LIST(sp),d0
        move.l  d0,(a2)+
        move.l  a2,PM_ROW(sp)
        moveq   #0,d0
        move.w  PM_LEFT(sp),d0
.find   cmp.w   PM_BEHIND(sp),d0        ; the next pixel, bits of (a5) from d0 on
        bge.s   .row_end
        bfffo   (a5){d0:32},d1
        bne.s   .begins
        add.w   #32,d0
        bra.s   .find
.begins move.l  d1,d0
        cmp.w   PM_BEHIND(sp),d0
        bge.s   .row_end
.length bfextu  (a5){d1:32},d2          ; and the next one that is missing
        not.l   d2
        bne.s   .ends
        add.w   #32,d1
        cmp.w   PM_BEHIND(sp),d1
        blt.s   .length
        bra.s   .cut
.ends   bfffo   d2{0:32},d2
        add.w   d2,d1
        cmp.w   PM_BEHIND(sp),d1
        ble.s   .run_there
.cut    move.w  PM_BEHIND(sp),d1
.run_there
        addq.w  #1,PM_COUNT(sp)
        movem.l d0-d1,-(sp)
        sub.w   d0,d1
        lea     (a3,d0.w),a0            ; on the canvas
        moveq   #0,d2
        move.w  PM_COLUMN+8(sp),d2
        lsl.w   #4,d2
        add.w   d2,d0
        bsr     run_make
        movem.l (sp)+,d0-d1
        move.l  d1,d0
        bra.s   .find
.row_end
        moveq   #-1,d0
        move.l  d0,(a1)+
        lea     WIDTH/8(a5),a5
        lea     WIDTH(a3),a3
        subq.w  #1,PM_LEFT_LINES(sp)
        bne     .row

; a sheet, if there are many small runs on all of the display
        cmp.w   #SHEET_RUNS,PM_COUNT(sp)
        blt     .made
        move.w  PM_BEHIND(sp),d0
        sub.w   PM_LEFT(sp),d0
        cmp.w   #SHEET_WIDTH,d0
        blt     .made
        move.l  arena_end,d0            ; if there is room
        sub.l   a1,d0
        cmp.l   #L_ROWS+HEIGHT*(ROW_SIZE+8+WIDTH),d0
        blt     .made
        move.l  PM_LIST(sp),a0
        move.l  a1,d0
        sub.l   a0,d0
        move.l  d0,L_SHEET(a0)
        move.l  a1,a4                   ; the sheet
        moveq   #L_SHEET/4-1,d0         ; the same box, lines and kind
        move.l  a1,a2
.head   move.l  (a0)+,(a2)+
        dbra    d0,.head
        clr.l   L_SHEET(a4)
        lea     L_ROWS(a4),a2
        move.w  PM_LINES(sp),d5
        move.w  d5,d0
        mulu.w  #ROW_SIZE,d0
        lea     (a2,d0.l),a1
        lea     bits_from,a0
        move.w  PM_COLUMN(sp),d0        ; its groups
        move.w  d0,d1
        add.w   PM_COLUMNS(sp),d1
        move.l  (a0,d0.w*4),d3
        move.l  (a0,d1.w*4),d2
        eor.l   d2,d3
        move.w  PM_LEFT(sp),d2          ; the full ones
        beq.s   .from_first
        addq.w  #1,d0
.from_first
        moveq   #15,d2
        and.w   PM_BEHIND(sp),d2
        beq.s   .to_last
        subq.w  #1,d1
.to_last
        move.l  (a0,d0.w*4),d4
        move.l  (a0,d1.w*4),d2
        eor.l   d2,d4
        move.l  PM_CANVAS(sp),a3
        add.w   PM_LEFT(sp),a3
.sheet_row
        IDLE
        move.l  d3,(a2)+
        move.l  d4,(a2)+
        move.l  a1,d0
        sub.l   a4,d0
        move.l  d0,(a2)+
        movem.l d3-d5/a2,-(sp)
        moveq   #0,d0
        move.w  (a4),d0                 ; L_LEFT
        move.w  PM_BEHIND+16(sp),d1
        sub.w   PM_LEFT+16(sp),d1
        move.l  a3,a0
        bsr     run_make
        movem.l (sp)+,d3-d5/a2
        moveq   #-1,d0
        move.l  d0,(a1)+
        lea     WIDTH(a3),a3
        subq.w  #1,d5
        bne.s   .sheet_row

.made   move.l  PM_LIST(sp),d7
        move.l  a1,arena_at
        bra.s   .clean
.full   moveq   #0,d7
.clean  move.l  PM_CANVAS(sp),a0        ; all as it was
        move.l  PM_MASKS(sp),a1
        move.w  PM_COLUMNS(sp),d2
        move.w  d2,d3
        lsl.w   #4,d3
        neg.w   d3
        add.w   #WIDTH,d3
        move.w  d2,d4
        add.w   d4,d4
        neg.w   d4
        add.w   #WIDTH/8,d4
        move.w  PM_LINES(sp),d1
.black_row
        IDLE
        move.w  d2,d0
        bra.s   .black_next
.black  clr.w   (a1)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
.black_next
        dbra    d0,.black
        add.w   d3,a0
        add.w   d4,a1
        subq.w  #1,d1
        bne.s   .black_row
        move.l  d7,d0
        bra.s   .done
.empty  lea     L_ROWS(a1),a1
        move.l  PM_LIST(sp),d0
        move.l  a1,arena_at
        bra.s   .done
.no     moveq   #0,d0
.done   lea     PM_SIZE(sp),sp
        movem.l (sp)+,d3-d7/a3-a6
        rts

; Target artefact: d1 pixels of a line, from a0 on, as a run at d0, to a1, which is
; behind it then.  Keeps a3-a5.
run_make:
        movem.l a3-a4,-(sp)
        move.w  d0,(a1)+
        move.w  d1,(a1)+
        add.w   #15,d1
        lsr.w   #4,d1
        move.w  d1,a3
        add.w   d1,d1
        move.w  d1,a2                   ; from a plane to the next
        move.l  #$0f0f0f0f,d5
        move.l  #$33333333,d6
        move.l  #$55555555,d7
.group  movem.l (a0)+,d0-d3
        PLANAR
        move.l  a1,a4
        swap    d1
        move.w  d1,(a4)
        add.l   a2,a4
        swap    d1
        move.w  d1,(a4)
        add.l   a2,a4
        swap    d3
        move.w  d3,(a4)
        add.l   a2,a4
        swap    d3
        move.w  d3,(a4)
        add.l   a2,a4
        swap    d0
        move.w  d0,(a4)
        add.l   a2,a4
        swap    d0
        move.w  d0,(a4)
        add.l   a2,a4
        swap    d2
        move.w  d2,(a4)
        add.l   a2,a4
        swap    d2
        move.w  d2,(a4)
        addq.l  #2,a1
        subq.w  #1,a3
        move.w  a3,d0
        bne     .group
        move.l  a2,d0                   ; the other seven planes
        lsl.l   #3,d0
        sub.l   a2,d0
        add.l   d0,a1
        movem.l (sp)+,a3-a4
        rts
