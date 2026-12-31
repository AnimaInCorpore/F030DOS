; The flight's view with the frames of a recording, for work/falcon_flight.py: what DOS
; had in its memory when it began each of them, from FLIGHT.RAW.  Every picture goes to
; TAP.LOG, the times of its parts to FLIGHT.LOG.
; Target artefact: nothing of this is in the program that is played.
;
; FLIGHT.RAW: longs: from which address on the memory outside of the data segment is
; needed, and up to which.  Then for each frame its length and: the first pixel's colour * 256,
; + 1 if the cockpit is a new one, and then the display as it was, a byte a pixel, with the
; empty space of the window; how many pieces, for each its address, its length, its bytes; how many
; pointers, for each where it is and what it is.  Bit 31 of an address: in the data segment.

FT_TIMES        equ     16
FT_RECORD       equ     2+2+4*4+4*FT_TIMES
FT_BUFFER       equ     400000+4*WIDTH*HEIGHT

fl_time:
        movem.l d0-d1/a0,-(sp)
.again  move.l  raw_ticks,d0
        moveq   #0,d1
        move.b  $fffffa1f.w,d1
        cmp.l   raw_ticks,d0
        bne.s   .again
        mulu.l  #TIMER_COUNT,d0
        add.l   #TIMER_COUNT,d0
        sub.l   d1,d0
        move.w  4*3+4(sp),d1
        lea     ft_log+2+2+4*4,a0
        move.l  d0,(a0,d1.w*4)
        movem.l (sp)+,d0-d1/a0
        rtd     #2

flight_test:
        movem.l d3-d7/a2-a6,-(sp)
        clr.w   -(sp)
        pea     ft_name
        GEMDOS  $3d,8
        move.w  d0,ft_file
        clr.w   -(sp)
        pea     ft_tap_name
        GEMDOS  $3c,8
        move.w  d0,ft_tap
        clr.w   -(sp)
        pea     ft_log_name
        GEMDOS  $3c,8
        move.w  d0,ft_times
        ifd     BIG_VIEW                ; the player's own pages are too small
        move.l  #ft_pages+15,d0
        and.w   #$fff0,d0
        lea     pages,a0
        rept    3
        move.l  d0,(a0)+
        add.l   #WIDTH*HEIGHT,d0
        endr
        endc
        lea     ft_range,a0
        moveq   #8,d0
        bsr     .read
        move.l  ft_range+4,d0
        sub.l   ft_range,d0
        move.l  d0,-(sp)
        GEMDOS  $48,6                   ; Malloc
        tst.l   d0
        beq     .close
        add.l   ft_range+4,d0           ; it lies backwards in it
        move.l  d0,ft_heap
        move.l  #FT_BUFFER,-(sp)
        GEMDOS  $48,6
        move.l  d0,ft_buffer
        beq     .close
        moveq   #0,d6                   ; the page
        moveq   #0,d7                   ; it has begun
.frame  lea     ft_length,a0
        moveq   #4,d0
        bsr     .read
        cmp.l   #4,d0
        bne     .close
        move.l  ft_buffer,a0
        move.l  ft_length,d0
        beq     .close
        bsr     .read
        move.l  ft_buffer,a3
        move.l  (a3)+,d3
        move.l  a3,a4                   ; the display
        move.w  d3,ft_first
        btst    #0,d3
        beq.s   .same
        add.l   #WIDTH*HEIGHT,a3
.same   move.l  (a3)+,d4                ; the pieces
        bra.s   .next_piece
.piece  move.l  (a3)+,d0
        bsr     .where
        move.l  (a3)+,d1
        lsr.l   #2,d1
.copy   move.l  (a3)+,d0
        rol.w   #8,d0
        swap    d0
        rol.w   #8,d0
        move.l  d0,-(a0)
        subq.l  #1,d1
        bne.s   .copy
.next_piece
        subq.l  #1,d4
        bpl.s   .piece
        move.l  (a3)+,d4
        bra.s   .next_pointer
.pointer
        move.l  (a3)+,d0
        bsr     .where
        move.l  a0,a1
        move.l  (a3)+,d0
        bsr     .where
        move.l  #ptr_top,d0
        sub.l   a0,d0
        move.l  d0,-(a1)
.next_pointer
        subq.l  #1,d4
        bpl.s   .pointer
        btst    #0,d3
        beq.s   .cockpit
        bsr     .show
.cockpit
        tst.w   d7
        bne.s   .open
        moveq   #1,d7
        bsr     flight_open
        tst.b   d0
        beq     .close
.open   lea     dosr-$e8000,a5          ; what the picture before has left: there are frames between
        lea     flight_space,a6
        moveq   #0,d0
        move.b  ft_first,d0
        sub.w   #$fb,d0
        bpl.s   .star
        moveq   #0,d0
.star   move.w  d0,FL_STUCK(a6)
        lea     ft_left,a0
        moveq   #0,d0
        move.b  RG-1-$ebf1e(a5),d0
        beq.s   .no_gap
        lsl.w   #2,d0
        add.w   #FD_EDGES,d0
.no_gap move.l  d0,(a0)+
        moveq   #0,d0
        tst.b   dosr-1-$d4055
        beq.s   .dull
        moveq   #1,d0
.dull   move.l  d0,(a0)+
        moveq   #0,d0
        move.b  dosr-1-$d404e,d0
        move.l  d0,(a0)
        lea     ft_left,a0
        moveq   #FC_LOAD_X,d0
        moveq   #FD_GAP,d1
        moveq   #3,d2
        bsr     fl_load
        lea     pages,a0
        move.l  (a0,d6.w*4),a0
        move.l  a0,a3
        lea     ft_drawn,a1
        move.w  d6,d0
        mulu.w  #LINE_SIZE*HEIGHT,d0
        add.l   d0,a1
        bsr     flight_draw
        lea     flight_space,a6
        lea     ft_log,a0
        move.w  FL_REFUSED(a6),(a0)+
        move.w  FL_PARTS(a6),(a0)+
        move.l  FL_NEED(a6),(a0)+
        move.l  FL_MOST(a6),(a0)+
        move.l  FL_HITS(a6),(a0)+
        move.l  FL_LOADS(a6),(a0)+
        move.l  a3,base
        st      base_new
        pea     ft_log
        move.l  #FT_RECORD,-(sp)
        move.w  ft_times,-(sp)
        GEMDOS  $40,12
        move.l  a3,-(sp)
        move.l  #WIDTH*HEIGHT,-(sp)
        move.w  ft_tap,-(sp)
        GEMDOS  $40,12
        tst.b   dsp_on
        beq.s   .close
        addq.w  #1,d6
        cmp.w   #3,d6
        blo     .frame
        moveq   #0,d6
        bra     .frame
.close  move.w  ft_tap,-(sp)
        GEMDOS  $3e,4
        move.w  ft_times,-(sp)
        GEMDOS  $3e,4
        clr.w   -(sp)
        pea     ft_end_name
        GEMDOS  $3c,8
        move.w  d0,-(sp)
        GEMDOS  $3e,4
        movem.l (sp)+,d3-d7/a2-a6
        rts
.read   move.l  a0,-(sp)                ; d0.l bytes to a0
        move.l  d0,-(sp)
        move.w  ft_file,-(sp)
        GEMDOS  $3f,12
        rts
.where  lea     dosr,a0                 ; an address of the original's
        bclr    #31,d0
        bne.s   .data
        move.l  ft_heap,a0
.data   sub.l   d0,a0
        rts
.show   movem.l d3-d7/a2-a4,-(sp)       ; a4 = the display: onto the three pages
        move.l  a4,a3
        move.l  pages,a2
        move.l  #$0f0f0f0f,d5
        move.l  #$33333333,d6
        move.l  #$55555555,d7
        move.w  #WIDTH*HEIGHT/16-1,ft_count
.group  movem.l (a3)+,d0-d3
        PLANAR
        move.l  d1,(a2)+
        move.l  d3,(a2)+
        move.l  d0,(a2)+
        move.l  d2,(a2)+
        subq.w  #1,ft_count
        bpl   .group
        movem.l pages,a0-a2
        move.w  #WIDTH*HEIGHT/16-1,d0
.three  rept    4
        move.l  (a0),(a1)+
        move.l  (a0)+,(a2)+
        endr
        dbra    d0,.three
        lea     ft_drawn,a0
        move.w  #3*LINE_LONGS*HEIGHT-1,d0
.none   clr.l   (a0)+
        dbra    d0,.none
        lea     dosr-$d2c58,a0          ; the colours
        lea     dac,a1
        move.w  #COLOURS-1,d0
.colour move.b  -(a0),(a1)+
        dbra    d0,.colour
        bsr     colours_set
        movem.l (sp)+,d3-d7/a2-a4
        rts

        data
ft_name         dc.b    "FLIGHT.RAW",0
ft_tap_name     dc.b    "TAP.LOG",0
ft_log_name     dc.b    "FLIGHT.LOG",0
ft_end_name     dc.b    "TAP.END",0
                even
        bss
                cnop    0,4
ft_range        ds.l    2
ft_heap         ds.l    1
ft_buffer       ds.l    1
ft_length       ds.l    1
ft_file         ds.w    1
ft_tap          ds.w    1
ft_times        ds.w    1
ft_count        ds.w    1
ft_first        ds.w    1
ft_left         ds.l    3
ft_log          ds.b    FT_RECORD
ft_drawn        ds.l    3*LINE_LONGS*HEIGHT
        ifd     BIG_VIEW
ft_pages        ds.b    3*WIDTH*HEIGHT+16
        endc
        text
