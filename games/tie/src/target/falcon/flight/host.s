; What the DSP gets for a frame, and what it has already.  Target: MC68030.
; Record: flight.md#dsp.  Target artefact but for the two tables of `colours_send`.

; d0.w words, a2 = space, address, the words: into the DSP's memory.  Uses d0-d2, a2.
load:   movem.l d3/a5-a6,-(sp)
        ifnd    DUMP
        lea     HOST_STATUS.w,a6
        lea     HOST_LONG.w,a5
        moveq   #1,d3
        and.l   #$ffff,d0
        bsr     scene_load
        else
        and.l   #$ffff,d0
        SEND    d0
        addq.w  #2-1,d0
.word   SEND    (a2)+
        dbra    d0,.word
        endc
        movem.l (sp)+,d3/a5-a6
        rts

; A frame begins.  `edges` is how many records of edges the last one had: a quarter more get their room, and what
; is above them is for meshes.
frame_begin:
        addq.l  #1,frame_number
        move.w  edges,d0
        mulu.w  #5,d0
        addq.l  #3,d0
        lsr.l   #2,d0
        add.w   #20,d0
        cmp.w   #640,d0
        bls.s   .room
        move.w  #640,d0
.room   mulu.w  #D_R_SIZE,d0
        add.w   #D_RECORDS,d0
        move.w  d0,places_limit
        move.w  d0,places_pass
        clr.w   places_over
        lea     places,a0
        move.w  places_n,d1
        lea     (a0,d1.w*4),a0
        bra.s   .next
.over   clr.w   G_AT(a1)                ; the edges are where it was
        subq.w  #1,d1
.next   tst.w   d1
        beq.s   .kept
        move.l  -(a0),a1
        cmp.w   G_AT(a1),d0
        bhi.s   .over
.kept   move.w  d1,places_n
        SEND    #DO_FRAME
        move.l  rise,d1
        add.l   #VIEW_CY,d1
        SEND    d1
        SEND    d0
        rts

; a0 = a mesh: its place in the DSP in d0.  It stays where it is as long as it is wanted in each frame.  A new one goes to the
; first place from above where nothing is wanted; but room for the largest one is left over the edges, and what has no
; place there goes through this room, one after the other.  Uses d1-d2, a1.
mesh_place:
        move.l  frame_number,G_FRAME(a0)
        moveq   #0,d0
        move.w  G_AT(a0),d0
        beq.s   .new
        cmp.w   places_lowest,d0        ; it may not have been wanted until now
        bhs.s   .there
        cmp.w   places_over,d0
        blo.s   .there
        move.w  d0,places_lowest
.there  rts
.new    movem.l d3-d7/a2-a4,-(sp)
        moveq   #0,d4
        move.w  G_WORDS(a0),d4
        cmp.w   places_largest,d4
        bls.s   .smaller
        move.w  d4,places_largest
.smaller
        moveq   #0,d6
        move.w  places_limit,d6
        moveq   #0,d0
        move.w  places_largest,d0
        add.l   d0,d6                   ; what is through there
        cmp.w   places_over,d6
        beq.s   .known
        move.w  d6,places_over          ; a new frame, or a larger mesh than all before
        bsr     places_look
.known  cmp.w   places_failed,d4        ; in a frame the gaps only get smaller
        bhs.s   .through
        move.l  frame_number,d7
        subq.l  #1,d7                   ; wanted: in this frame or in the last one
        move.l  #D_MODEL_END,d5
        sub.l   d4,d5                   ; the place
        lea     places,a1
        move.w  places_n,d3
        bra.s   .next
.other  move.l  (a1)+,a2
        cmp.l   G_FRAME(a2),d7
        bhi.s   .next
        moveq   #0,d0
        move.w  G_AT(a2),d0
        move.l  d5,d1
        add.l   d4,d1
        cmp.l   d1,d0
        bge.s   .next                   ; it is above
        moveq   #0,d1
        move.w  G_WORDS(a2),d1
        add.l   d0,d1
        cmp.l   d5,d1
        ble.s   .found                  ; and all the others are below
        move.l  d0,d5
        sub.l   d4,d5
        cmp.l   d6,d5
        blt.s   .full
.next   dbra    d3,.other
.found  cmp.l   d6,d5
        bge     .placed
.full   move.w  d4,places_failed
.through
        moveq   #0,d5
        move.w  places_pass,d5
        move.l  d5,d0
        add.l   d4,d0
        moveq   #0,d2
        move.w  places_lowest,d2
        cmp.l   d2,d0
        bls.s   .goes
        moveq   #0,d5
        move.w  places_limit,d5
        move.l  d5,d0
        add.l   d4,d0
.goes   move.w  d0,places_pass
        move.w  places_n,d3             ; it is one of the lowest: from the last one up
        lea     places,a1
        lea     (a1,d3.w*4),a1
        move.w  d3,d0
        bra.s   .behind_next
.behind move.l  -4(a1),a2
        moveq   #0,d1
        move.w  G_AT(a2),d1
        moveq   #0,d7
        move.w  G_WORDS(a2),d7
        add.l   d7,d1
        cmp.l   d5,d1
        bhi.s   .in_way
        subq.l  #4,a1
        subq.w  #1,d0
.behind_next
        tst.w   d0
        bne.s   .behind
.in_way move.w  d0,d2                   ; so many before those behind it
        move.l  a1,a3
        move.l  d5,d6
        add.l   d4,d6
        bra.s   .evict_next
.evict  move.l  -4(a3),a2
        moveq   #0,d1
        move.w  G_AT(a2),d1
        cmp.l   d6,d1
        bhs.s   .last
        clr.w   G_AT(a2)
        subq.l  #4,a3
        subq.w  #1,d0
.evict_next
        tst.w   d0
        bne.s   .evict
        bra.s   .last
.placed move.l  d5,d6                   ; what is there now goes
        add.l   d4,d6
        lea     places,a1
        move.w  places_n,d3
        moveq   #0,d0                   ; how many before it
.above  cmp.w   d3,d0
        bhs.s   .first
        move.l  (a1),a2
        moveq   #0,d1
        move.w  G_AT(a2),d1
        cmp.l   d6,d1
        blo.s   .first
        addq.l  #4,a1
        addq.w  #1,d0
        bra.s   .above
.first  move.l  a1,a3                   ; where it is put in
        move.w  d0,d2
.under  cmp.w   d3,d2
        bhs.s   .last
        move.l  (a1),a2
        moveq   #0,d1
        move.w  G_AT(a2),d1
        moveq   #0,d7
        move.w  G_WORDS(a2),d7
        add.l   d1,d7
        cmp.l   d5,d7
        bls.s   .last
        clr.w   G_AT(a2)
        addq.l  #4,a1
        addq.w  #1,d2
        bra.s   .under
.last   move.w  d3,d1                   ; a1: those behind it, d1 of them
        sub.w   d2,d1
        add.w   d1,d0
        addq.w  #1,d0
        move.w  d0,places_n
        lea     4(a3),a4
        cmp.l   a1,a4
        beq.s   .moved
        bhi.s   .down
        bra.s   .up_next
.up     move.l  (a1)+,(a4)+
.up_next
        dbra    d1,.up
        bra.s   .moved
.down   lea     (a1,d1.w*4),a1          ; one more than before
        lea     4(a1),a4
        bra.s   .down_next
.lower  move.l  -(a1),-(a4)
.down_next
        dbra    d1,.lower
.moved  move.l  a0,(a3)
        move.w  d5,G_AT(a0)
        cmp.w   places_over,d5
        blo.s   .low
        cmp.w   places_lowest,d5
        bhs.s   .low
        move.w  d5,places_lowest
.low
        move.l  G_X(a0),a2
        move.l  G_Y(a0),a3
        move.w  d5,d0
        sub.w   G_BASE(a0),d0
        beq.s   .ready
        ext.l   d0                      ; it is made for another place
        move.w  d5,G_BASE(a0)
        move.l  d5,4(a2)
        move.l  d5,4(a3)
        move.l  G_FIXES(a0),a1
        lea     8(a2),a4
        moveq   #2-1,d2
.space  move.w  (a1)+,d1
        bra.s   .fix_next
.fix    move.w  (a1)+,d3
        add.l   d0,(a4,d3.w)
.fix_next
        dbra    d1,.fix
        lea     8(a3),a4
        dbra    d2,.space
.ready  move.w  d4,d0
        bsr     load
        move.w  d4,d0
        move.l  a3,a2
        bsr     load
        moveq   #0,d0
        move.w  d5,d0
        movem.l (sp)+,d3-d7/a2-a4
        rts

; places_lowest: of the wanted meshes over the room for those that go through.  d6 = where that ends.  Uses d0-d3, d7, a1, a2.
places_look:
        move.w  #-1,places_failed
        move.w  #D_MODEL_END,places_lowest
        move.l  frame_number,d7
        subq.l  #1,d7
        lea     places,a1
        move.w  places_n,d3
        bra.s   .next
.one    move.l  (a1)+,a2
        cmp.l   G_FRAME(a2),d7
        bhi.s   .next
        move.w  G_AT(a2),d1
        cmp.w   d6,d1
        blo.s   .end
        move.w  d1,places_lowest
.next   dbra    d3,.one
.end    rts

; DOS: 0x1D480, 0x1E7E4; record: flight.md#colours, #light
; What a face's colour is for the object: by its squadron, `set`, and other ones for a target.  Uses d0-d2, a0-a2.
colours_send:
        moveq   #0,d0
        move.w  surface_of,d1
        cmp.w   target,d1
        bne.s   .plain
        move.w  marked,d0
        addq.w  #1,d0
        lsl.w   #2,d0
.plain  add.w   colour_set,d0
        cmp.w   colours_now,d0
        bne.s   .other
        rts
.other  movem.l d4/a3,-(sp)
        move.w  d0,colours_now
        move.w  d0,d4
        move.w  colour_set,d0           ; which one the DSP has
        cmp.w   raw_set,d0
        beq.s   .same
        move.w  d0,raw_set
        lsl.w   #4,d0
        lea     exe_colours+$c1c20-$c1beb,a0
        add.w   d0,a0
        lea     words,a1
        move.l  a1,a2
        clr.l   (a1)+                   ; DX
        move.l  #D_RAW+$c19ec-$c190c,(a1)+
        moveq   #16-1,d1
.raw    moveq   #0,d0
        move.b  (a0)+,d0
        move.l  d0,(a1)+
        dbra    d1,.raw
        moveq   #16,d0
        bsr     load
.same   move.w  d4,d0
        lsr.w   #2,d0
        bne.s   .target
        lea     exe_colours+$c1c50-$c1beb,a0
        lea     words,a1
        move.l  a1,a2
        clr.l   (a1)+
        tst.w   table_plain             ; only its fifteenth colour is another one for each squadron
        beq.s   .all
        move.l  #D_TABLE+14,(a1)+
        bsr.s   .fifteenth
        move.l  d0,(a1)+
        moveq   #1,d0
        bsr     load
        bra     .done
.all    st      table_plain
        move.l  #D_TABLE,(a1)+
        moveq   #0,d1
.colour move.b  (a0)+,d0
        add.b   d1,d0
        and.l   #$3f,d0
        move.l  d0,(a1)+
        addq.w  #1,d1
        cmp.w   #64,d1
        bne.s   .colour
        bsr.s   .fifteenth
        move.l  d0,words+8+14*4
        moveq   #64,d0
        bsr     load
        bra.s   .done
.fifteenth                              ; [C1C5E]
        moveq   #14,d0
        move.w  colour_set,d2
        beq.s   .known
        subq.w  #1,d0
        subq.w  #1,d2
        beq.s   .known
        addq.w  #2,d0
.known  rts
.target clr.w   table_plain
        subq.w  #1,d0
        mulu.w  #3,d0
        lea     exe_colours+$c1c13-$c1beb,a3
        add.w   d0,a3
        lea     exe_colours,a0          ; [C1BEB]
        lea     words,a1
        move.l  a1,a2
        clr.l   (a1)+
        move.l  #D_MARKED,(a1)+
        moveq   #64-1,d1
.marked moveq   #0,d0
        move.b  (a0)+,d0
        move.b  (a3,d0.w),d0
        move.l  d0,(a1)+
        dbra    d1,.marked
        move.l  a2,-(sp)
        moveq   #64,d0
        bsr     load
        move.l  (sp)+,a2
        move.l  #D_TABLE,4(a2)          ; all faces have these
        moveq   #64,d0
        bsr     load
.done   movem.l (sp)+,d4/a3
        rts

; DOS: 0x265F8, 0x57518; record: flight.md#rotation, #objects
; An object's place and axes, if there are others than before.  Uses d0-d2, a0-a1.
object_send:
        move.b  object_new,d2
        bne.s   .other
        rts
.other  clr.b   object_new
        moveq   #DO_OBJECT-DO_FRAME,d0
        subq.b  #2,d2
        beq.s   .whole
        moveq   #DO_PART-DO_FRAME,d0
.whole  or.l    #DO_FRAME,d0
        SEND    d0
        lea     in_view,a0
        moveq   #12-1,d1
.axis   move.w  (a0)+,d0
        ext.l   d0
        lsl.l   #8,d0
        SEND    d0
        dbra    d1,.axis
        lea     place,a0
        SEND    (a0)+
        SEND    (a0)+
        SEND    (a0)+
        tst.b   d2
        bne     .done
        lea     axes,a0
        moveq   #3-1,d1
.world  move.w  12(a0),d2
        ext.l   d2
        lsl.l   #2,d2
        move.w  6(a0),d0
        ext.l   d0
        lsl.l   #2,d0
        move.l  d0,a1
        move.w  (a0)+,d0
        ext.l   d0
        lsl.l   #2,d0
        SEND    d0
        SEND    a1
        SEND    d2
        dbra    d1,.world
        lea     away,a0
        moveq   #3-1,d1
.away   move.l  (a0)+,d0
        asr.l   #5,d0
        ext.l   d0
        lsl.l   #8,d0
        SEND    d0
        dbra    d1,.away
        moveq   #0,d0
        move.w  surface_of,d0
        SEND    d0
        SEND    radius
        move.w  lamps_n,d1
        beq.s   .done
        SEND    #DO_EXPLOSIONS
        moveq   #0,d0
        move.w  d1,d0
        SEND    d0
        subq.w  #1,d1
        lea     lamps_now,a0
.lamp   SEND    (a0)+
        SEND    (a0)+
        SEND    (a0)+
        SEND    (a0)+
        dbra    d1,.lamp
.done   rts

; DOS: 0x1D4F0; record: flight.md#mesh
; a0 = a prepared mesh of the object `surface_of`, its component `component`, or 0.  Uses d0-d2, a0-a2.
mesh_send:
        move.l  a0,d0
        beq     .none
        moveq   #1,d0
        and.b   G_KIND(a0),d0
        bne.s   .own
        bsr     .worldly
.own    cmp.w   #$5000,surface_of
        blo.s   .coarse
        tst.b   G_KIND(a0)              ; 0x5A050: its places are four times as fine
        bpl.s   .coarse
        move.l  G_FINE(a0),d0
        bne.s   .fine
        move.l  a0,-(sp)
        move.l  G_RAW(a0),a0
        moveq   #1,d0
        bsr     mesh_make
        move.l  (sp)+,a0
        move.l  d0,G_FINE(a0)
        beq     .none
.fine   move.l  d0,a0
.coarse move.l  a0,-(sp)
        bsr     colours_send
        move.l  (sp)+,a0
        bsr     mesh_place
        move.l  a0,-(sp)
        move.l  d0,-(sp)
        bsr     object_send
        move.l  (sp)+,d1
        move.l  (sp)+,a0
        tst.b   G_KIND(a0)
        bpl.s   .lines
        SEND    #DO_MESH
        SEND    d1
        moveq   #0,d0
        move.w  component,d0
        SEND    d0
        moveq   #0,d0
        cmp.w   #$5000,surface_of
        blo.s   .near
        bset    #D_S_FAR,d0
.near   move.w  surface_of,d1
        cmp.w   target,d1
        bne.s   .other
        bset    #D_S_TARGET,d0
.other  tst.w   marks_on
        bne.s   .marks
        bset    #D_S_PLAIN,d0
.marks  SEND    d0
.none   rts
.lines  SEND    #DO_LINES
        SEND    d1
        moveq   #0,d0
        SEND    d0
        rts
.worldly                                ; it lies as the world does
        lea     view_axes,a1
        lea     in_view,a2
        moveq   #9-1,d0
.axis   move.w  (a1)+,(a2)+
        dbra    d0,.axis
        tst.b   object_new
        bne.s   .new
        move.b  #1,object_new
.new    rts
