; The film: its records, its operations, its frames.
; Target: MC68030.  Record: film.md

; DOS: XRES.C, 16-byte headers in a chain; record: film.md#resources
; d0 = type, a0 = name of eight characters; returns the record's data in a0 and
; its size in d0, or a0 = 0.  Names are compared without regard to case.
find_resource:
        movem.l d3-d5/a3-a5,-(sp)
        move.l  d0,d3
        move.l  a0,a3
        lea     files,a4
        moveq   #FILES-1,d5
.file   move.l  (a4)+,a0
        move.l  (a4)+,a5                ; its end
.record lea     16(a0),a1
        cmp.l   a5,a1
        bhi.s   .next
        LEL     12(a0),d4
        cmp.l   (a0),d3
        bne.s   .other
        lea     4(a0),a2
        move.l  a3,a1
        bsr.s   name_same
        bne.s   .other
        lea     16(a0),a0
        move.l  d4,d0
        bra.s   .done
.other  lea     16(a0,d4.l),a0
        bra.s   .record
.next   dbra    d5,.file
        sub.l   a0,a0
.done   movem.l (sp)+,d3-d5/a3-a5
        rts

; Whether two names of up to eight characters, a1 and a2, are the same: the Z flag.
name_same:
        moveq   #8-1,d0
.letter move.b  (a2)+,d1
        move.b  (a1)+,d2
        bsr.s   .lower
        exg     d1,d2
        bsr.s   .lower
        cmp.b   d1,d2
        bne.s   .done
        tst.b   d1
        beq.s   .done
        dbra    d0,.letter
        cmp.b   d0,d0
.done   rts
.lower  cmp.b   #"A",d1
        blo.s   .same
        cmp.b   #"Z",d1
        bhi.s   .same
        or.b    #$20,d1
.same   rts

; Target artefact: the colours before the first film; returns 0 if they are missing.
; The original has loaded them when it starts, 0x65D4E.
standard_load:
        move.l  #"PLTT",d0
        lea     standard_name,a0
        bsr     find_resource
        move.l  a0,d0
        beq.s   .none
        lea     current,a1
        bsr     palette_load
        lea     current,a0
        lea     dac,a1
        bsr     palette_copy
        moveq   #1,d0
.none   rts

; DOS: 0xA5A00 ff.; record: film.md#load
; a0 = the film's name.  Returns 0 if something is missing or not supported.
; It takes the place of the film before, which can be kept: film_keep.
film_load:
        movem.l d3-d5/a3-a6,-(sp)
        clr.w   actor_count
        move.l  #"FILM",d0
        bsr     find_resource
        move.l  a0,d0
        beq     .no
        LE      2(a0),d0
        move.w  d0,film_frames
        LE      4(a0),d3
        cmp.w   #BLOCKS_MOST,d3
        bhi     .no
        move.w  d3,film_blocks
        lea     6(a0),a4                ; the block in the file
        lea     blocks,a5
        bra     .next
.block  LE      16(a4),d4
        move.w  d4,B_KIND(a5)
        lea     22(a4),a0
        move.l  a0,B_AT(a5)
        move.l  a0,B_START(a5)
        clr.l   B_OBJECT(a5)
        cmp.w   #4,d4
        beq.s   .palette
        cmp.w   #3,d4
        beq.s   .actor
        cmp.w   #2,d4
        beq     .done
        cmp.w   #5,d4                   ; VOIC: no sound yet
        beq     .done
        bra     .no
.palette
        move.l  (a4),d0
        lea     4(a4),a0
        bsr     find_resource
        move.l  a0,B_OBJECT(a5)
        beq     .no
        bra     .done
.actor  move.l  a4,a0
        bsr.s   actor_make
        move.l  d0,B_OBJECT(a5)
        beq     .no
.done   LEL     12(a4),d0
        add.l   d0,a4
        lea     B_SIZE(a5),a5
.next   dbra    d3,.block
        moveq   #1,d0
        bra.s   .end
.no     moveq   #0,d0
.end    movem.l (sp)+,d3-d5/a3-a6
        rts

; DOS: 0xA2770, 0x9C0C0, and 0x910A8 for its place; record: film.md#load
; a0 = its type and its name of eight letters.  Returns the actor, or 0 if
; something is missing or not supported.
actor_make:
        movem.l d3-d5/a4-a6,-(sp)
        move.l  a0,a4
        move.w  actor_count,d0
        cmp.w   #ACTORS_MOST,d0
        bhs     .no
        addq.w  #1,actor_count
        move.w  d0,d1
        mulu.w  #A_SIZE,d1
        lea     actors,a6
        add.l   d1,a6
        move.l  a6,a0
        moveq   #A_SIZE/2-1,d1
.clear  clr.w   (a0)+
        dbra    d1,.clear
        lea     order,a0                ; 0x910A8: a new one before the others
        lea     (a0,d0.w*4),a1
        bra.s   .shift
.move   move.l  -(a1),4(a1)
.shift  cmp.l   a0,a1
        bne.s   .move
        move.l  a6,(a0)
        move.w  #WIDTH,A_RIGHT(a6)
        move.w  #HEIGHT,A_BOTTOM(a6)
        move.l  (a4),d0
        lea     4(a4),a0
        move.l  a0,A_NAME(a6)
        bsr     find_resource
        move.l  a0,d0
        beq     .no
        moveq   #0,d4                   ; the most groups of its pictures
        move.l  picture_free,a1
        move.l  a1,A_PICTURES(a6)
        cmp.l   #"DELT",(a4)
        beq.s   .single
        cmp.l   #"ANIM",(a4)
        bne     .no
        LE      (a0)+,d5
        move.w  d5,A_COUNT(a6)
        bra.s   .pictures
.picture
        LEL     (a0)+,d1
        lea     (a0,d1.l),a2
        move.l  a2,-(sp)
        bsr     picture_note
        move.l  (sp)+,a0
        tst.l   d0
        beq     .no
.pictures
        dbra    d5,.picture
        bra.s   .noted
.single bsr     picture_note
        tst.l   d0
        beq.s   .no
.noted  move.l  d4,d0
        mulu.w  #G_SIZE,d0
        move.l  d0,-(sp)
        GEMDOS  $48,6                   ; Malloc
        move.l  d0,A_CACHE(a6)
        beq.s   .no
        move.l  a6,d0
        bra.s   .end
.no     moveq   #0,d0
.end    movem.l (sp)+,d3-d5/a4-a6
        rts

; Target artefact: a film that has been shown, from its beginning again.
film_rewind:
        lea     blocks,a0
        move.w  film_blocks,d0
        bra.s   .next
.block  move.l  B_START(a0),B_AT(a0)
        lea     B_SIZE(a0),a0
.next   dbra    d0,.block
        rts

; Target artefact: the film that is loaded, with its actors as they are, to a0;
; and one that was kept there back again.  Each file is loaded once only.
film_keep:
        lea     film_now,a1
        exg     a0,a1
        bra.s   film_copy
film_take:
        lea     film_now,a1
film_copy:
        move.w  #FILM_SIZE/4-1,d0
.copy   move.l  (a0)+,(a1)+
        dbra    d0,.copy
        rts

; Target artefact: note a picture and prepare it, once if it is used twice.
; a0 = DELT, d4 = the most groups so far; returns 0 if it is not supported.
picture_note:
        move.l  picture_free,a1
        cmp.l   #pictures_end,a1
        bhs.s   .no
        move.l  a0,(a1)
        lea     pictures,a2
        lea     picture_groups,a1
.find   cmp.l   (a2)+,a0
        beq.s   .found
        addq.l  #4,a1
        bra.s   .find
.found  addq.l  #4,picture_free
        cmp.l   picture_free,a2
        bne.s   .groups                 ; it was there before
        move.l  a1,-(sp)
        bsr     delt_prepare
        move.l  (sp)+,a1
        move.l  d0,(a1)
.groups move.l  (a1),d0
        cmp.l   d0,d4
        bhs.s   .yes
        move.l  d0,d4
.yes    tst.l   d0
        rts
.no     moveq   #0,d0
        rts

; One 8.8 step: STEP whole,part,speed,speed's part; the actor is a3.
; DOS: 0x920F0, 0x92294; record: film.md#motion
        macro   STEP
        move.w  \2(a3),d0
        add.w   \4(a3),d0
        move.w  d0,d1
        bpl.s   .up\@
        add.w   #255,d1                 ; round to zero
.up\@   asr.w   #8,d1
        move.w  d1,d2
        add.w   \3(a3),d1
        add.w   d1,\1(a3)
        lsl.w   #8,d2
        sub.w   d2,d0
        move.w  d0,\2(a3)
        endm

; DOS: 0xA2AA0 (DELT), 0x9C634 (ANIM); record: film.md#motion
; a3 = actor
actor_step:
        STEP    A_X,A_XPART,A_XSPEED,A_XSPART
        STEP    A_Y,A_YPART,A_YSPEED,A_YSPART
        move.w  A_COUNT(a3),d2
        beq.s   .done
        move.w  d2,-(sp)
        STEP    A_STATE,A_SPART,A_SPEED,A_SSPART
        move.w  (sp)+,d2
        move.w  A_STATE(a3),d0
        ext.l   d0
        divs.w  d2,d0
        swap    d0
        tst.w   d0
        bpl.s   .in
        add.w   d2,d0
.in     move.w  d0,A_STATE(a3)
.done   rts

; DOS: 0xA8268; record: film.md#step
; One film frame: every actor moves and then gets its operations, so a new
; speed acts from the next frame on; then what becomes of the colours.
film_step:
        movem.l d3-d5/a3-a6,-(sp)
        tst.w   image_steps
        bne.s   .running
        tst.w   colour_type
        bne.s   .running
        lea     current,a0
        lea     target,a1
        bsr     palette_copy
        lea     current,a0
        lea     old,a1
        bsr     palette_copy
.running
        sf      target_new
        lea     blocks,a5
        move.w  film_blocks,d3
        bra     .next
.block  move.l  B_AT(a5),a4
        move.l  B_OBJECT(a5),a3
        cmp.w   #3,B_KIND(a5)
        bne.s   .time
        bsr     actor_step
.time   LE      2(a4),d0
        cmp.w   #3,d0                   ; a time, or the end
        bne.s   .done
        LE      4(a4),d0
        cmp.w   frame,d0
        bgt.s   .done
        addq.l  #6,a4
.operation
        LE      2(a4),d0
        cmp.w   #3,d0
        beq.s   .time
        cmp.w   #2,d0
        beq.s   .done
        bsr.s   operation
        LE      (a4),d0
        add.w   d0,a4
        bra.s   .operation
.done   move.l  a4,B_AT(a5)
        lea     B_SIZE(a5),a5
.next   dbra    d3,.block
        tst.w   image_steps
        bne.s   .end
        tst.w   asked
        beq.s   .colours
        clr.w   asked
        bsr     transition
        bra.s   .end
.colours
        tst.b   target_new
        beq.s   .end
        tst.w   colour_type
        bne.s   .end
        lea     old,a0
        lea     target,a1
        move.w  #COLOURS/4-1,d0
.compare
        cmpm.l  (a0)+,(a1)+
        dbne    d0,.compare
        beq.s   .end
        move.w  #1,colour_type          ; 0xA8449: at once
        clr.w   colour_n
        move.w  #1,colour_steps
.end    movem.l (sp)+,d3-d5/a3-a6
        rts

; DOS: 0xA8490 (VIEW), 0xA865C (PLTT), 0xA8760 (actors), 0xA89B4 (VOIC);
; record: film.md#operations
; a4 = operation, d0 = its number, a5 = block, a3 = object
operation:
        move.w  B_KIND(a5),d1
        cmp.w   #3,d1
        beq.s   .actor
        cmp.w   #4,d1
        beq.s   .palette
        cmp.w   #2,d1
        bne.s   .none                   ; VOIC: no sound yet
        LE      4(a4),d1                ; 18: a transition
        and.w   #255,d1
        move.w  d1,asked_image
        LE      6(a4),d1
        and.w   #255,d1
        move.w  d1,asked_colour
        move.w  #1,asked
.none   rts
.palette                                ; 15: these colours are to come
        move.l  a3,a0
        lea     target,a1
        st      target_new
        bra     palette_load
.actor  LE      4(a4),d1
        cmp.w   #14,d0
        bhs     .none
        move.w  .table(pc,d0.w*2),d2
        jmp     .table(pc,d2.w)
.table  dc.w    .none-.table,.none-.table,.none-.table,.none-.table
        dc.w    .place-.table,.speed-.table,.layer-.table,.state-.table
        dc.w    .rate-.table,.flag-.table,.second-.table,.clip-.table
        dc.w    .none-.table,.shown-.table
.place  move.w  d1,A_X(a3)
        LE      6(a4),d1
        move.w  d1,A_Y(a3)
        LE      8(a4),d1
        move.w  d1,A_XPART(a3)
        LE      10(a4),d1
        move.w  d1,A_YPART(a3)
        rts
.speed  move.w  d1,A_XSPEED(a3)
        LE      6(a4),d1
        move.w  d1,A_YSPEED(a3)
        LE      8(a4),d1
        move.w  d1,A_XSPART(a3)
        LE      10(a4),d1
        move.w  d1,A_YSPART(a3)
        rts
.layer  move.w  d1,A_LAYER(a3)
        st      sort_new
        rts
.state  move.w  d1,A_STATE(a3)
        LE      6(a4),d1
        move.w  d1,A_SPART(a3)
        rts
.rate   move.w  d1,A_SPEED(a3)
        LE      6(a4),d1
        move.w  d1,A_SSPART(a3)
        rts
.clip   move.w  d1,A_LEFT(a3)
        LE      6(a4),d1
        move.w  d1,A_TOP(a3)
        LE      8(a4),d1
        move.w  d1,A_RIGHT(a3)
        LE      10(a4),d1
        move.w  d1,A_BOTTOM(a3)
        rts
.shown  move.w  d1,A_SHOWN(a3)
        rts
.flag   move.w  d1,A_FLAG(a3)
        rts
.second move.w  d1,A_SECOND(a3)
        rts

; DOS: 0x924BC; record: film.md#draw
; The highest layer first, at the back; equal ones keep their order.
actor_sort:
        movem.l d3/a3,-(sp)
        lea     order+4,a0              ; the next to be put in its place
        move.w  actor_count,d3
        subq.w  #2,d3
        bmi.s   .done
.actor  move.l  (a0),a2
        move.w  A_LAYER(a2),d0
        move.l  a0,a1
.back   cmp.l   #order,a1
        beq.s   .here
        move.l  -4(a1),a3
        cmp.w   A_LAYER(a3),d0
        ble.s   .here
        move.l  a3,(a1)
        subq.l  #4,a1
        bra.s   .back
.here   move.l  a2,(a1)
        addq.l  #4,a0
        dbra    d3,.actor
.done   movem.l (sp)+,d3/a3
        rts

; DOS: 0x9F3C0, and 0x9FDC0 for the steps of a transition; record: film.md#frame
; Returns whether a key ended it.  With `menu_on` the `scene`, the menu or a room,
; goes on after its film's last frame until a place is chosen: menu.md#frame.
film_play:
        movem.l d3-d4,-(sp)
        clr.w   frame
        move.l  ticks,d0
        sub.l   #FRAME_TICKS,d0
        move.l  d0,frame_mark
.frame
        ifd     PACE_ON
        bsr     pace_begin
        endc
        tst.b   menu_on
        beq.s   .film
        move.l  scene,a0
        move.l  S_INPUT(a0),a0
        jsr     (a0)
        move.w  frame,d0
        cmp.w   film_frames,d0
        bhs.s   .over
.film   bsr     film_step
.over   tst.b   menu_on
        beq.s   .sort
        move.l  scene,a0
        move.l  S_UPDATE(a0),a0
        jsr     (a0)
        tst.w   d0
        beq.s   .drawn                  ; the page is as it was
.sort   tst.b   sort_new
        beq.s   .sorted
        sf      sort_new
        bsr     actor_sort
.sorted tst.b   menu_on
        beq.s   .all
        move.l  scene,a0
        move.w  frame,d0
        cmp.w   S_WHOLE(a0),d0
        blo.s   .all                    ; each page has all of it once
        move.l  S_DRAW(a0),a0
        jsr     (a0)
        bra.s   .drawn
.all    bsr     draw_actors
.drawn
        ifd     PACE_ON
        bsr     pace_ready
        endc
        bsr     wait_frame
        moveq   #0,d3                   ; step
        moveq   #0,d4                   ; the last one
        tst.w   image_steps
        beq.s   .step
        tst.b   image_inside
        beq.s   .step
        move.w  image_steps,d4
.step   bsr     colour_step
        tst.w   d0
        beq.s   .colours
        bsr     wait_retrace
        bsr     colours_set
.colours
        cmp.w   d4,d3
        beq.s   .show
        move.w  image_steps,d0
        lsr.w   #1,d0
        cmp.w   image_n,d0
        bne.s   .shown
.show   bsr     page_show
.shown  move.w  image_steps,d0
        beq.s   .image
        addq.w  #1,image_n
        cmp.w   image_n,d0
        bhs.s   .image
        clr.w   image_steps
.image
        ifd     TAP_ON
        bsr     tap
        endc
        ifd     PACE_ON
        bsr     pace_shown
        endc
        addq.w  #1,d3
        cmp.w   d4,d3
        ble.s   .step
        ifnd    REPLAY
        move.w  #$b,-(sp)               ; Cconis
        trap    #1
        addq.l  #2,sp
        tst.w   d0
        beq.s   .no_key
        GEMDOS  7,2                     ; Crawcin
        tst.b   menu_on                 ; a film ends with any key
        beq.s   .key
        cmp.b   #27,d0
        beq.s   .key
.no_key
        endc
        addq.w  #1,frame
        tst.b   menu_on
        bne.s   .menu
        move.w  film_frames,d0
        cmp.w   frame,d0
        bhi     .frame
        bra.s   .done
.menu   cmp.w   #1,frame                ; 0x70C8C
        bne.s   .shown_before
        st      pointer_on
        st      pointer_new
.shown_before
        tst.w   menu_next
        bne.s   .done
        subq.w  #1,late
        bmi     .frame
        move.l  scene,a0                ; a frame that goes by without a picture
        move.l  S_INPUT(a0),a0
        jsr     (a0)
        move.l  scene,a0
        move.l  S_UPDATE(a0),a0
        jsr     (a0)
        addq.w  #1,frame
        bra.s   .shown_before
.done   moveq   #0,d0
        bra.s   .end
.key    moveq   #1,d0
.end    movem.l (sp)+,d3-d4
        rts
