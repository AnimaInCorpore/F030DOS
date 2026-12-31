; Recorded frames of the flight on the Falcon, from the game's own state that
; work/flight_world.mjs took out of the recordings: drawn, timed and written to a file, or shown
; one after the other.  Target artefact: no DOS counterpart.
;
; Each frame is drawn PASSES times from the same state, and the last time counts: the DSP has the meshes of the frame before
; then, as in a flight.  To RESULT.BIN for each frame: in 1/38400 s from its beginning until the scan begins, until
; its last pixel, until its last star; how many questions, how many things that are not proven, how often it was sent once more; the
; picture.  DUMP: no DSP; what it would get goes to memory and from there to RESULT.BIN, and that is timed.

PAGE            equ     LINE*200
DSP_WORDS       equ     512             ; that Dsp_ExecBoot loads
HZ_200          equ     $4ba
TIMER_C         equ     $fffffa23       ; from 192 down to 1, 200 times a second
        ifnd    PASSES
PASSES          equ     3
        endc
WORDS_MOST      equ     30000
COCKPIT         equ     $0841

        include "defs.s"
        include "places.s"

        section text,code
start:  lea     stack,sp
        clr.l   -(sp)
        move.w  #$20,-(sp)              ; Super
        trap    #1
        addq.l  #6,sp
        move.w  #3,-(sp)                ; Logbase
        trap    #14
        addq.l  #2,sp
        move.l  d0,desktop
        move.l  #screens+255,d0
        and.w   #$ff00,d0
        move.l  d0,page
        add.l   #PAGE,d0
        move.l  d0,page+4
        move.w  #-1,-(sp)
        move.w  #88,-(sp)               ; VsetMode: ask
        trap    #14
        addq.l  #4,sp
        move.w  d0,desktop+4
        and.w   #$30,d0                 ; VGA or not, PAL or not
        btst    #4,d0
        beq.s   .rgb
        or.w    #$104,d0                ; 320 x 240 with double lines
        bra.s   .mode
.rgb    or.w    #$4,d0                  ; 320 x 200, 16 bits
.mode   move.w  d0,-(sp)
        move.w  #3,-(sp)
        move.l  page,-(sp)
        move.l  page,-(sp)
        move.w  #5,-(sp)                ; VsetScreen
        trap    #14
        lea     14(sp),sp
        clr.l   $ffff9800.w             ; a black border
        ifnd    DUMP
        move.w  #$5449,-(sp)
        move.l  #DSP_WORDS,-(sp)
        pea     dsp_program
        move.w  #110,-(sp)              ; Dsp_ExecBoot
        trap    #14
        lea     12(sp),sp
        endc
        move.l  #$3919,d0               ; both caches on with bursts, both empty
        movec   d0,cacr
        ifnd    DUMP
.begins btst    #0,HOST_STATUS.w        ; its first word
        beq.s   .begins
        move.l  HOST_LONG.w,d0
        lea     dsp_program+3*DSP_WORDS,a3
.word   moveq   #0,d0
        move.b  (a3)+,d0
        swap    d0
        move.w  (a3)+,d0
        SEND    d0
        cmp.l   #dsp_program_end,a3
        blo.s   .word
        endc

        ifnd    SHOW
        clr.w   -(sp)
        pea     result
        move.w  #$3c,-(sp)              ; Fcreate
        trap    #1
        addq.l  #8,sp
        move.w  d0,out
        endc
again:  move.l  #back,back_buffer
        bsr     world_load
        bsr     flight_begin

frame:  lea     saved,a0
        move.l  #saved_end-saved,d0
        bsr     read
        cmp.l   #saved_end-saved,d0
        bne     .none
        lea     saved,a0                ; places in `crafts` are addresses
        add.l   #objects-globals,a0
        moveq   #OBJECTS_MOST-1,d1
.craft  move.l  O_CRAFT(a0),d0
        bmi.s   .no_craft
        add.l   #crafts,d0
        move.l  d0,O_CRAFT(a0)
.no_craft
        lea     O_BYTES(a0),a0
        dbra    d1,.craft
        move.w  #PASSES-1,pass
.pass   lea     saved,a0
        lea     globals,a1
        move.w  #(globals_end-globals+3)/4-1,d0
.state  move.l  (a0)+,(a1)+
        dbra    d0,.state
        bsr     frame_prepare
        clr.l   counts
        clr.l   counts+4
        clr.l   counts+8
        ifd     DUMP
        move.l  #dumped,dump_at
        endc
        move.l  page+4,a0               ; the hidden page: space, the last picture's
        move.w  space_colour,d0
        move.w  d0,d1
        swap    d0
        move.w  d1,d0
        move.l  #PAGE/16-1,d1
.space  move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        dbra    d1,.space
        bsr     cockpit
        clr.l   stars_old
        clr.l   stars_old+(STARS_MOST+1)*4
        move.l  #$3919,d0
        movec   d0,cacr
        bsr     now
        move.l  d1,-(sp)
        bsr     flight_send
        bsr     now
        sub.l   (sp),d1
        move.l  d1,times
        ifnd    DUMP
        clr.w   frame_again
.draw   SEND    #DO_SCAN
        SEND    #0
        move.l  page+4,a4
        move.l  back_buffer,a3
        bsr     scene_draw
        tst.l   d0
        bne.s   .drawn
        addq.l  #1,counts+8             ; no room for the edges
        move.w  edges,d0
        add.w   #64,d0
        add.w   d0,edges
        move.w  #1,frame_again
        bsr     flight_send
        bra.s   .draw
.drawn  sub.l   #D_RECORDS,d0
        divu.w  #D_R_SIZE,d0
        move.w  d0,edges
        clr.w   frame_again
        bsr     now
        sub.l   (sp),d1
        move.l  d1,times+4
        endc
        ifnd    DUMP
        move.l  page+4,a4
        moveq   #0,d0
        bsr     stars
        endc
        bsr     now
        sub.l   (sp)+,d1
        move.l  d1,times+8
        subq.w  #1,pass
        bpl     .pass
        moveq   #0,d0
        move.w  refused,d0
        move.l  d0,counts+4
        ifnd    SHOW
        lea     times,a0
        moveq   #24,d0
        bsr     write
        ifnd    DUMP
        move.l  page+4,a0
        move.l  #LINE*VIEW_H,d0
        bsr     write
        else
        move.l  dump_at,d0
        sub.l   #dumped,d0
        move.l  d0,dump_size
        lea     dump_size,a0
        moveq   #4,d0
        bsr     write
        lea     dumped,a0
        move.l  dump_size,d0
        bsr     write
        endc
        endc
        movem.l page,d0-d1              ; the other page
        exg     d0,d1
        movem.l d0-d1,page
        move.w  #-1,-(sp)
        move.w  #-1,-(sp)
        move.l  page,-(sp)
        move.l  page,-(sp)
        move.w  #5,-(sp)
        trap    #14
        lea     14(sp),sp
        ifd     SHOW
        move.l  HZ_200.w,d0             ; so long
        add.l   #SHOW,d0
.stay   cmp.l   HZ_200.w,d0
        bhi.s   .stay
        move.w  #$b,-(sp)               ; Cconis
        trap    #1
        addq.l  #2,sp
        tst.w   d0
        bne     over
        endc
        bra     frame

.none   move.w  in,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        ifd     SHOW
        addq.b  #1,world_name+5         ; the next recording, or the first again
        bra     again
        else
        move.w  out,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        clr.w   -(sp)
        pea     finished
        move.w  #$3c,-(sp)
        trap    #1
        addq.l  #8,sp
.rest   bra.s   .rest
        endc
over:   move.w  desktop+4,-(sp)         ; as it was
        move.w  #3,-(sp)
        move.l  desktop,-(sp)
        move.l  desktop,-(sp)
        move.w  #5,-(sp)
        trap    #14
        lea     14(sp),sp
        move.w  #7,-(sp)                ; Crawcin: the key
        trap    #1
        addq.l  #2,sp
        clr.w   -(sp)
        trap    #1

; the tables, the types and the resources of a recording
world_load:
.open   clr.w   -(sp)
        pea     world_name
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bpl.s   .there
        move.b  #"0",world_name+5
        bra.s   .open
.there  move.w  d0,in
        move.l  #pool,pool_free
        lea     models,a0
        move.w  #3*256-1,d0
.empty  clr.l   (a0)+
        dbra    d0,.empty
        lea     exe_tables,a0
        move.l  #exe_tables_end-exe_tables,d0
        bsr     read
        lea     types+T_STATES,a0       ; the states' lists have addresses
        move.l  #states,d0
        move.w  #TYPES_MOST-1,d1
.type   tst.l   (a0)
        beq.s   .stateless
        move.l  d0,(a0)
.stateless
        add.l   #STATES_MOST*2,d0
        lea     T_BYTES(a0),a0
        dbra    d1,.type
        lea     world_head,a0
        moveq   #4,d0
        bsr     read
        move.l  world_head,d7
        lea     raw,a6
        bra.s   .next
.resource
        lea     world_head,a0           ; type, what, bytes
        moveq   #12,d0
        bsr     read
        move.l  a6,a0
        move.l  world_head+8,d0
        bsr     read
        move.l  world_head,d6
        move.l  world_head+4,d0
        beq.s   .ship
        subq.l  #1,d0
        beq.s   .pictures
        move.l  a6,a0
        bsr     meshes_make
        lea     thing_meshes,a0
        move.l  d0,(a0,d6.w*4)
        bra.s   .loaded
.pictures
        move.l  a6,a0
        bsr     pictures_make
        lea     pictures,a0
        move.l  d0,(a0,d6.w*4)
        bra.s   .loaded
.ship   lea     2(a6),a0
        bsr     model_make
        lea     models,a0
        move.l  d0,(a0,d6.w*4)
.loaded add.l   world_head+8,a6
        cmp.l   #raw+RAW_MOST-65536,a6
        bhi     too_much
.next   dbra    d7,.resource
        tst.w   model_bad
        bne     too_much
        rts

; what the DSP and the pages have at the beginning
flight_begin:
        ifd     DUMP
        move.l  #dumped,dump_at
        endc
        clr.w   places_n
        move.w  #100,edges
        move.w  colours_flat+$fb*2,space_colour
        lea     dsp_words,a0            ; the ramps' colours, for a byte its ramp or its colour, space
        clr.l   (a0)
        addq.l  #1,(a0)+
        move.l  #D_RAMPS,(a0)+
        lea     colours_ramps,a1
        move.w  #64*32-1,d1
        moveq   #0,d0
.ramp   move.w  (a1)+,d0
        move.l  d0,(a0)+
        dbra    d1,.ramp
        lea     dsp_words,a2
        move.w  #64*32,d0
        bsr     load
        lea     dsp_words,a0
        clr.l   (a0)+
        move.l  #D_COLOURS,(a0)+
        move.l  #$800000+D_RAMPS,d0
        moveq   #64-1,d1
.of_ramp
        move.l  d0,(a0)+
        add.l   #32,d0
        dbra    d1,.of_ramp
        lea     colours_flat+64*2,a1
        move.w  #192-1,d1
        moveq   #0,d0
.flat   move.w  (a1)+,d0
        move.l  d0,(a0)+
        dbra    d1,.flat
        lea     dsp_words,a2
        move.w  #256,d0
        bsr     load
        lea     dsp_words,a0
        move.l  a0,a2
        clr.l   (a0)+
        move.l  #D_SPACE,(a0)+
        moveq   #7-1,d1
.space  clr.l   (a0)+
        dbra    d1,.space
        moveq   #7,d0
        bsr     load
        lea     dsp_words,a2
        addq.l  #1,(a2)
        clr.w   2*4+1*4(a2)
        move.w  space_colour,2*4+1*4+2(a2)
        moveq   #7,d0
        bsr     load
        lea     dsp_words,a0            ; the ramps' bytes, with the first squadron's colours
        clr.l   (a0)+
        move.l  #D_RAW,(a0)+
        lea     ramps_raw,a1
        move.w  #1024-1,d1
.byte   moveq   #0,d0
        move.b  (a1)+,d0
        move.l  d0,(a0)+
        dbra    d1,.byte
        lea     dsp_words,a2
        move.w  #1024,d0
        bsr     load
        lea     dsp_words,a2
        bsr     stars_begin
        move.w  #-1,raw_set
        move.w  #-1,colours_now
        clr.w   table_plain
        moveq   #0,d0
        bra     way_make

; Not a part of the frame: the cockpit's outline, which the DSP keeps, the borders of the last picture on this page and
; what else lasts from one frame to the next
frame_prepare:
        ifd     DUMP
        move.l  #dumped,dump_at
        move.w  #100,edges
        endc
        lea     saved_mask,a2           ; how many; space, address, words
        move.l  (a2)+,d0
        bsr     load
        lea     saved_borders,a2
        move.l  #2*192,d0
        bsr     load
        lea     dsp_words,a2
        clr.l   (a2)
        move.l  #D_PERSIST,4(a2)
        move.l  gap_was,8(a2)
        move.l  level_was,12(a2)
        moveq   #2,d0
        bra     load

; the place of the cockpit's picture, which nothing is painted over: COCKPIT, not black nor space
cockpit:
        move.l  page+4,a1
        lea     saved_mask+3*4,a0
        move.w  #VIEW_H-1,d2
.line   moveq   #0,d0                   ; the last stretch's end
.stretch
        move.l  (a0)+,d1
        bclr    #22,d1
        sne     d3                      ; the line's first is covered
        tst.w   d0
        bne.s   .turns
        move.b  d3,d4
        bra.s   .paint
.turns  not.b   d4
.paint  neg.w   d0
        add.w   d1,d0
        subq.w  #1,d0
        bmi.s   .painted
.pixel  tst.b   d4
        beq.s   .free
        move.w  #COCKPIT,(a1)
.free   addq.l  #2,a1
        dbra    d0,.pixel
.painted
        move.w  d1,d0
        cmp.w   #VIEW_W,d1
        blo.s   .stretch
        dbra    d2,.line
        rts

; d0 bytes to a0; d0 = how many there were
read:   movem.l d1-d2/a1-a2,-(sp)
        move.l  a0,-(sp)
        move.l  d0,-(sp)
        move.w  in,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        movem.l (sp)+,d1-d2/a1-a2
        rts
write:  move.l  a0,-(sp)
        move.l  d0,-(sp)
        move.w  out,-(sp)
        move.w  #$40,-(sp)              ; Fwrite
        trap    #1
        lea     12(sp),sp
        rts
too_much:
        illegal

; d1 = the time in 1/38400 s; d0 stays
now:    move.l  d0,-(sp)
.again  move.l  HZ_200.w,d0
        moveq   #0,d1
        move.b  TIMER_C.w,d1
        cmp.l   HZ_200.w,d0
        bne.s   .again
        neg.l   d1
        mulu.l  #192,d0
        add.l   d0,d1
        move.l  (sp)+,d0
        rts

        include "../turn.s"
        include "axes.s"
        include "model.s"
        include "host.s"
        include "objects.s"
        include "picture.s"
        include "stars.s"
        include "order.s"
        include "scene.s"

        section data,data
world_name
        dc.b    "WORLD0.DAT",0
result  dc.b    "RESULT.BIN",0
finished dc.b   "END.BIN",0
        even
dsp_program:
        incbin  "flight16.bin"
dsp_program_end:
        even

        include "vars.s"
        section bss,bss
                cnop    0,4
page            ds.l    2
desktop         ds.w    3
in              ds.w    1
out             ds.w    1
pass            ds.w    1
world_head      ds.l    3
times           ds.l    3
counts          ds.l    3               ; behind `times`
dump_at         ds.l    1
dump_size       ds.l    1
dsp_words       ds.l    2+2048
; a frame of the file
                ds.l    1
saved           ds.b    globals_end-globals
saved_mask      ds.l    3+STRETCHES_MOST
saved_borders   ds.l    2+2*192
saved_questions ds.l    1+7*QUESTIONS_MOST
saved_end:
back            ds.b    LINE*VIEW_H
        ifd     DUMP
dumped          ds.l    WORDS_MOST
        endc
                cnop    0,16
screens         ds.b    PAGE*2+256
                ds.l    2000
stack           ds.l    1
