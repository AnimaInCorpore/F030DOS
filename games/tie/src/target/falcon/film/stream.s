; The whole pictures of the CD's ASTREAM folder.  Target: MC68030.
; Record: films.md#streams, #falcon
;
; The DSP has the pictures (stream.asm) and says what changes, in tiles of 16 x 8 pixels.
; They go straight onto the page that is not shown, `stream_decode`; the lines that this
; page still has of an older picture are copied from the page before, while the DSP is
; not ready.  Only where a line of text may lie over the stream (nothing else does in the
; CD's films) its tiles go to `stream_page` instead, from which layers.s takes them with
; everything else.
;
; Without a DSP: two pictures of a byte a pixel here, the one before and the one that
; comes, and the result in planes, `stream_page`, for the whole display.
;
; The file is read ahead while the CPU has nothing else to do.

STREAM_RING     equ     262144          ; for what is read ahead; a picture has up to 66482
STREAM_QUEUE    equ     32              ; and how many pictures at the most
STREAM_BLOCKS   equ     WIDTH/8*HEIGHT/8
STREAM_CHUNK    equ     256             ; bytes that the DSP asks for at a time: stream.asm
STREAM_TAIL     equ     144             ; that it wants behind a picture
STREAM_MARGIN   equ     STREAM_TAIL+STREAM_CHUNK

; Of each tile, where it is on a page / 2 (so there is room between the rows)
ST_COVER        equ     0               ; a line may be there: it is in layers.s's hands
ST_CHANGED      equ     2               ; what was new in the last three pictures, by turns: lines as
ST_SIZE         equ     8               ; bits, the left half's from bit 0 on, the right one's from 8
ST_ROW          equ     8*WIDTH/2       ; from a row of tiles to the next one
ST_ALL          equ     TILES*ST_ROW

; DOS: 0x78B70; record: films.md#streams
; a0 = the name as the original's table has it, or nothing.  Returns 0 if there is
; no memory or no file.
stream_open:
        movem.l d3/a3,-(sp)
        clr.w   stream_file
        tst.l   stream_actor
        beq     .yes
        tst.b   (a0)+                   ; it begins with a backslash
        beq     .no
        clr.w   -(sp)
        move.l  a0,-(sp)
        GEMDOS  $3d,8                   ; Fopen
        tst.l   d0
        bmi     .no
        move.w  d0,stream_file
        lea     stream_program,a0
        lea     stream_program_end,a1
        move.b  #DSP_STREAM,dsp_has
        bsr     dsp_start
        moveq   #0,d0                   ; the program is complete
        tst.b   dsp_on
        beq.s   .begun
        bsr     dsp_send
.begun  move.b  dsp_on,stream_fast
        clr.l   stream_flags
        clr.l   stream_due
        move.l  #3*WIDTH*HEIGHT+STREAM_RING+STREAM_MARGIN,d3
        tst.b   stream_fast
        beq.s   .size
        move.l  #WIDTH*HEIGHT+ST_ALL+STREAM_RING+STREAM_MARGIN,d3
.size   move.l  d3,-(sp)
        GEMDOS  $48,6                   ; Malloc
        tst.l   d0
        beq     .no
        move.l  d0,a3
        move.w  scene_memory_count,d1
        addq.w  #1,scene_memory_count
        lea     scene_memory,a0
        lea     (a0,d1.w*8),a0
        move.l  a3,(a0)+
        move.l  a3,(a0)
        move.l  a3,a0
        tst.b   stream_fast
        beq.s   .slow
        move.l  a3,stream_page
        add.l   #WIDTH*HEIGHT,a3
        move.l  a3,stream_tiles
        add.l   #ST_ALL,a3
        bra.s   .ring
.slow   move.l  a3,stream_now
        add.l   #WIDTH*HEIGHT,a3
        move.l  a3,stream_had
        add.l   #WIDTH*HEIGHT,a3
        move.l  a3,stream_page
        add.l   #WIDTH*HEIGHT,a3
.ring   move.l  a3,stream_ring
        move.l  a3,stream_write
        move.l  a3,stream_tail
.clear  clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        cmp.l   a3,a0
        blo.s   .clear
        clr.w   stream_waiting
        clr.w   stream_first
        pea     stream_head             ; and the first picture's length behind it
        pea     16+4
        move.w  stream_file,-(sp)
        GEMDOS  $3f,12                  ; Fread
        cmp.l   #16+4,d0
        bne.s   .no
        LE      stream_head+2,d0
        move.w  d0,stream_unread
        LEL     stream_head+16,d0
        move.l  d0,stream_length
        moveq   #4-1,d3                 ; a few before it begins
.ahead  bsr.s   stream_ahead
        dbra    d3,.ahead
.yes    moveq   #1,d0
        bra.s   .done
.no     moveq   #0,d0
.done   movem.l (sp)+,d3/a3
        rts

stream_close:
        move.w  stream_file,d0
        beq.s   .none
        clr.w   stream_file
        move.w  d0,-(sp)
        GEMDOS  $3e,4                   ; Fclose
.none   rts

; Target artefact: read the next picture if there is room; returns whether it did.
stream_ahead:
        movem.l d3/a3,-(sp)
        moveq   #0,d0
        tst.w   stream_file
        beq     .done
        tst.w   stream_unread
        beq     .done
        move.w  stream_waiting,d1
        cmp.w   #STREAM_QUEUE,d1
        bhs     .done
        move.l  stream_length,d3        ; with the length of the one behind it
        addq.l  #4+3,d3
        and.w   #$fffc,d3
        move.l  stream_write,a3
        tst.w   d1
        bne.s   .some
        move.l  stream_ring,a3          ; there is nothing in the ring
        move.l  a3,stream_tail
.some   move.l  a3,d2
        add.l   d3,d2
        move.l  stream_tail,d1
        cmp.l   d1,a3
        blo.s   .before
        move.l  stream_ring,d0
        add.l   #STREAM_RING,d0
        cmp.l   d0,d2
        bls.s   .read
        move.l  stream_ring,a3          ; not at its end: at its beginning
        move.l  a3,d2
        add.l   d3,d2
.before moveq   #0,d0
        cmp.l   d1,d2
        bhs.s   .done
.read   move.l  d2,stream_write
        move.l  stream_length,d3
        move.l  a3,-(sp)
        move.l  d3,d0
        addq.l  #4,d0
        move.l  d0,-(sp)
        move.w  stream_file,-(sp)
        GEMDOS  $3f,12
        subq.w  #1,stream_unread
        LEL     (a3,d3.l),d0
        move.l  d0,stream_length
        move.w  stream_first,d0
        add.w   stream_waiting,d0
        and.w   #STREAM_QUEUE-1,d0
        lea     stream_queue,a0
        move.l  a3,(a0,d0.w*4)
        lea     stream_sizes,a0
        move.l  d3,(a0,d0.w*4)
        addq.w  #1,stream_waiting
        moveq   #1,d0
.done   movem.l (sp)+,d3/a3
        rts

; DOS: 0x78D2C; record: films.md#streams
; a3 = the stream's actor, one film frame: its next picture, none while a transition
; is asked for.  It goes when there is no more.
stream_step:
        tst.w   A_SHOWN(a3)
        beq.s   .done
        tst.w   asked
        bne.s   .done
        tst.w   stream_waiting
        bne.s   .there
        bsr     stream_ahead
        tst.w   d0
        bne.s   .there
        clr.w   A_SHOWN(a3)
.done   rts
.there  move.w  stream_first,d0
        lea     stream_queue,a1
        move.l  (a1,d0.w*4),a0
        tst.b   stream_fast
        beq.s   .slow
        move.l  a0,stream_due           ; as soon as it is known onto which page
        lea     stream_sizes,a1
        move.l  (a1,d0.w*4),stream_due_size
        bra.s   .taken
.slow   bsr     stream_picture
        bsr     stream_planes
.taken  move.w  stream_first,d0
        addq.w  #1,d0
        and.w   #STREAM_QUEUE-1,d0
        move.w  d0,stream_first
        subq.w  #1,stream_waiting
        beq.s   .done
        lea     stream_queue,a1
        move.l  (a1,d0.w*4),stream_tail
        rts

; DOS: 0x89600; record: films.md#streams
; a0 = the picture's data: 40 x 25 blocks of 8 x 8 pixels, each said in terms of the
; picture before or new.
stream_picture:
        movem.l d3-d7/a3-a6,-(sp)
        move.l  stream_now,a3
        move.l  stream_had,a4
        lea     stream_marks,a5
        moveq   #HEIGHT/8-1,d7
.band   swap    d7
        move.w  #WIDTH/8-1,d7
.block  LE      (a0)+,d1                ; the code
        cmp.w   #$7ffe,d1
        bne.s   .other
        sf      (a5)+
.next   addq.l  #8,a3
        addq.l  #8,a4
        dbra    d7,.block
        lea     7*WIDTH(a3),a3
        lea     7*WIDTH(a4),a4
        swap    d7
        dbra    d7,.band
        movem.l (sp)+,d3-d7/a3-a6
        rts
.other  st      (a5)+
        cmp.w   #$7ffd,d1
        beq     .moved
        cmp.w   #$7fff,d1
        beq     .masked
        lea     (a4,d1.w),a2            ; where the pixels that move come from
        move.l  a3,a1
        move.w  #WIDTH-8,d5
        moveq   #8,d4                   ; pixels to the end of the row
        moveq   #8,d6                   ; rows
.code   moveq   #0,d0
        move.b  (a0)+,d0
        lsr.b   #1,d0
        bcs.s   .not_new
; new ones
.new    beq.s   .code
        cmp.w   d4,d0
        bhs.s   .new_row
        sub.w   d0,d4
        add.w   d0,a2
        subq.w  #1,d0
.new_pixel
        move.b  (a0)+,(a1)+
        dbra    d0,.new_pixel
        bra.s   .code
.new_row
        sub.w   d4,d0                   ; to the end of the row
        add.w   d4,a2
        subq.w  #1,d4
.new_left
        move.b  (a0)+,(a1)+
        dbra    d4,.new_left
        add.w   d5,a1
        add.w   d5,a2
        moveq   #8,d4
        subq.w  #1,d6
        beq.s   .next
        tst.w   d0
        bra.s   .new
.not_new
        beq.s   .run                    ; 1: a number and a colour
        lsr.b   #1,d0
        bcs.s   .old
; as they are: they are in `now` already
.skip   cmp.w   d4,d0
        bhs.s   .skip_row
        sub.w   d0,d4
        add.w   d0,a1
        add.w   d0,a2
        bra.s   .code
.skip_row
        sub.w   d4,d0
        add.w   d4,a1
        add.w   d4,a2
        add.w   d5,a1
        add.w   d5,a2
        moveq   #8,d4
        subq.w  #1,d6
        beq     .next
        bra.s   .skip
; from the other place
.old    beq.s   .code
        cmp.w   d4,d0
        bhs.s   .old_row
        sub.w   d0,d4
        subq.w  #1,d0
.old_pixel
        move.b  (a2)+,(a1)+
        dbra    d0,.old_pixel
        bra     .code
.old_row
        sub.w   d4,d0
        subq.w  #1,d4
.old_left
        move.b  (a2)+,(a1)+
        dbra    d4,.old_left
        add.w   d5,a1
        add.w   d5,a2
        moveq   #8,d4
        subq.w  #1,d6
        beq     .next
        tst.w   d0
        bra.s   .old
.run    move.b  (a0)+,d0
        move.b  (a0)+,d1
.same   tst.w   d0
        beq     .code
        cmp.w   d4,d0
        bhs.s   .same_row
        sub.w   d0,d4
        add.w   d0,a2
        subq.w  #1,d0
.same_pixel
        move.b  d1,(a1)+
        dbra    d0,.same_pixel
        bra     .code
.same_row
        sub.w   d4,d0
        add.w   d4,a2
        subq.w  #1,d4
.same_left
        move.b  d1,(a1)+
        dbra    d4,.same_left
        add.w   d5,a1
        add.w   d5,a2
        moveq   #8,d4
        subq.w  #1,d6
        beq     .next
        bra.s   .same

; a block from another place
.moved  LE      (a0)+,d1
        lea     (a4,d1.w),a2
        move.l  a3,a1
        move.w  #WIDTH-8,d5
        rept    8
        move.l  (a2)+,(a1)+
        move.l  (a2)+,(a1)+
        add.w   d5,a1
        add.w   d5,a2
        endr
        bra     .next

; the same but for some of its pixels: a bit for each, the first in bit 0.  The
; original looks for $0b in the upper half where $b0 was meant.
.masked LE      (a0)+,d1
        lea     (a4,d1.w),a2
        move.l  a3,a1
        moveq   #8-1,d6
.masked_row
        move.b  (a0)+,d0
        moveq   #-16,d1
        and.b   d0,d1
        cmp.b   #$b0,d1
        bne.s   .meant
        or.b    #$f0,d0
.meant  moveq   #8-1,d4
.masked_pixel
        lsr.b   #1,d0
        bcs.s   .stays
        move.b  (a2),(a1)
.stays  addq.l  #1,a1
        addq.l  #1,a2
        dbra    d4,.masked_pixel
        lea     WIDTH-8(a1),a1
        lea     WIDTH-8(a2),a2
        dbra    d6,.masked_row
        bra     .next

; Target artefact: what the picture has changed, as planes on `stream_page`, and
; marked for all pages; the picture before becomes this one.
stream_planes:
        movem.l d3-d7/a3-a6,-(sp)
        move.l  stream_now,a0
        move.l  stream_had,a2
        move.l  stream_page,a1
        lea     stream_marks,a3
        lea     dirt,a4
        move.l  #$0f0f0f0f,d5
        move.l  #$33333333,d6
        move.l  #$55555555,d7
        moveq   #HEIGHT/8-1,d4
.band   move.w  d4,-(sp)
        move.l  #1<<31,a5               ; the group as a bit
        move.w  #WIDTH/16-1,-(sp)
.group  tst.w   (a3)+
        beq     .next
        movem.l a0-a2,-(sp)
        move.w  #8-1,-(sp)
.line   movem.l (a0),d0-d3
        cmp.l   (a2),d0
        bne.s   .other
        cmp.l   4(a2),d1
        bne.s   .other
        cmp.l   8(a2),d2
        bne.s   .other
        cmp.l   12(a2),d3
        beq     .same
.other  movem.l d0-d3,(a2)
        PLANAR
        movem.l d1/d3,(a1)
        move.l  d0,8(a1)
        move.l  d2,12(a1)
        move.l  a5,d0
        or.l    d0,(a4)
        or.l    d0,TILES*4(a4)
        or.l    d0,2*TILES*4(a4)
.same   lea     WIDTH(a0),a0
        lea     WIDTH(a1),a1
        lea     WIDTH(a2),a2
        subq.w  #1,(sp)
        bpl     .line
        addq.l  #2,sp
        movem.l (sp)+,a0-a2
.next   lea     16(a0),a0
        lea     16(a1),a1
        lea     16(a2),a2
        move.l  a5,d0
        lsr.l   #1,d0
        move.l  d0,a5
        subq.w  #1,(sp)
        bpl     .group
        addq.l  #2,sp
        lea     7*WIDTH(a0),a0
        lea     7*WIDTH(a1),a1
        lea     7*WIDTH(a2),a2
        addq.l  #4,a4
        move.w  (sp)+,d4
        dbra    d4,.band
        movem.l (sp)+,d3-d7/a3-a6
        rts

; ------------------------------------------------------------------- with the DSP
; Target artefact, all of it; what it does is stream.asm's half of 0x89600.

STREAM_PATIENCE equ     250             ; ticks for a picture: then the DSP counts as dead

; The stream comes: no page has anything of it, and what they get is black before its
; first picture.
stream_begin:
        movem.l d3-d4/a4,-(sp)
        move.l  stream_page,stream_source
        lea     cover_bits,a0
        moveq   #TILES-1,d0
.clear  clr.l   (a0)+
        dbra    d0,.clear
        moveq   #0,d4
        move.w  #ST_CHANGED,stream_turn
        bsr.s   stream_new
        moveq   #-1,d4                  ; all of them were new in the two before it
        move.w  #ST_CHANGED+2,stream_turn
        bsr.s   stream_new
        move.w  #ST_CHANGED+4,stream_turn
        bsr.s   stream_new
        move.w  #ST_CHANGED,stream_turn
        st      stream_fresh
        movem.l (sp)+,d3-d4/a4
        rts

; Every tile's ST_CHANGED of the picture `stream_turn` = d4; 1 where a line may be.
stream_new:
        lea     cover_bits,a0
        move.l  stream_tiles,a4
        move.w  stream_turn,d2
        moveq   #TILES-1,d3
.band   move.l  (a0)+,d0
        moveq   #WIDTH/16-1,d1
.tile   clr.w   ST_COVER(a4)
        move.w  d4,(a4,d2.w)
        add.l   d0,d0
        bcc.s   .free
        move.w  #1,ST_COVER(a4)
        move.w  #1,(a4,d2.w)
.free   addq.l  #ST_SIZE,a4
        dbra    d1,.tile
        lea     ST_ROW-WIDTH/16*ST_SIZE(a4),a4
        dbra    d3,.band
        rts

; The tiles under the lines that are shown, and until the last page is without them again,
; are drawn by layers.s, from `stream_page`: `cover_bits`.
COVER_AFTER     equ     3               ; pages

stream_cover:
        movem.l d3-d7/a3-a6,-(sp)
        lea     cover_next,a0
        moveq   #TILES-1,d0
.clear  clr.l   (a0)+
        dbra    d0,.clear
        lea     scene_lines,a3
        lea     bits_from,a1
        move.w  line_count,d3
        bra.s   .next_line
.line   move.w  frame,d0
        cmp.w   LN_FROM(a3),d0
        blt.s   .rows
        subq.w  #COVER_AFTER,d0
        cmp.w   LN_TO(a3),d0
        bge.s   .rows
        move.w  LN_X(a3),d0             ; its groups, with the shadow
        move.w  d0,d1
        add.w   LN_WIDTH(a3),d1
        lsr.w   #4,d0
        lsr.w   #4,d1
        cmp.w   #WIDTH/16-1,d1
        bls.s   .last
        moveq   #WIDTH/16-1,d1
.last   move.l  (a1,d0.w*4),d0
        move.l  4(a1,d1.w*4),d1
        eor.l   d1,d0
        move.w  LN_Y(a3),d1             ; and its rows
        moveq   #LINE_ROWS-1,d2
        add.w   d1,d2
        lsr.w   #3,d1
        lsr.w   #3,d2
        lea     cover_next,a0
.row    cmp.w   #TILES,d1
        bhs.s   .rows
        or.l    d0,(a0,d1.w*4)
        addq.w  #1,d1
        cmp.w   d2,d1
        bls.s   .row
.rows   lea     LN_SIZE(a3),a3
.next_line
        dbra    d3,.line
        lea     cover_next,a3           ; what is another than in the picture before?
        lea     cover_bits,a5
        lea     dirt,a6
        moveq   #0,d7                   ; row
.band   move.l  (a3)+,d5
        move.l  (a5),d6
        move.l  d5,(a5)+
        eor.l   d5,d6
.tile   bfffo   d6{0:32},d4
        beq.s   .same
        moveq   #31,d3
        sub.w   d4,d3
        bclr    d3,d6
        move.w  d7,d0
        mulu.w  #ST_ROW,d0
        move.l  d4,d1
        lsl.l   #3,d1
        add.l   d1,d0                   ; its place in stream_tiles, half of that on a page
        move.l  stream_tiles,a4
        add.l   d0,a4
        btst    d3,d5
        beq.s   .free
        move.l  #1<<16+1,(a4)           ; no ST_CHANGED for it
        move.l  #1<<16+1,ST_CHANGED+2(a4)
        moveq   #0,d1
        bset    d3,d1
        or.l    d1,(a6)
        or.l    d1,TILES*4(a6)
        or.l    d1,2*TILES*4(a6)
        add.l   d0,d0
        move.l  stream_source,a0        ; the picture before is on that page
        move.l  stream_page,a1
        add.l   d0,a0
        add.l   d0,a1
        moveq   #8-1,d0
        move.w  #WIDTH-16,d1
.copy   move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        add.w   d1,a0
        add.w   d1,a1
        dbra    d0,.copy
        bra.s   .tile
.free   clr.w   ST_COVER(a4)            ; the page before has all of it, the others not
        moveq   #-1,d0
        move.w  d0,ST_CHANGED(a4)
        move.l  d0,ST_CHANGED+2(a4)
        add.w   stream_turn,a4
        clr.w   (a4)
        bra.s   .tile
.same   addq.l  #4,a6
        addq.w  #1,d7
        cmp.w   #TILES,d7
        blo     .band
        movem.l (sp)+,d3-d7/a3-a6
        rts

; sixteen pixels of a tile, as the DSP sends them, to (a1), and to the next line; d5 to d7
; are the masks, d0 to d4 are lost
        macro   STREAM_ROW
        move.w  (a6),d0                 ; the first pixels of both halves
        swap    d0
        move.w  (a6),d1
        swap    d1
        move.w  (a6),d2
        swap    d2
        move.w  (a6),d3
        swap    d3
        move.w  (a6),d0                 ; the fifth ones
        move.w  (a6),d1
        move.w  (a6),d2
        move.w  (a6),d3
        EXCHANGE 1,d5,d0,d1
        EXCHANGE 1,d5,d2,d3
        EXCHANGE 2,d6,d0,d2
        EXCHANGE 2,d6,d1,d3
        HALVES  d3,d2
        HALVES  d1,d0
        EXCHANGE 4,d7,d3,d2
        move.l  d2,(a1)                 ; it goes on while this is written
        move.l  d0,d4                   ; EXCHANGE 4,d7,d1,d0
        lsr.l   #4,d4
        eor.l   d1,d4
        and.l   d7,d4
        move.l  d3,8(a1)
        eor.l   d4,d1
        lsl.l   #4,d4
        eor.l   d4,d0
        move.l  d1,12(a1)
        move.l  d0,4(a1)
        lea     WIDTH(a1),a1
        endm

; eight pixels in planes; \1 = 0 for the left half, 1 for the right one
        macro   STREAM_HALF
        move.w  (a6),d0
        swap    d0
        move.w  (a6),d0
        movep.l d0,\1(a1)
        move.w  (a6),d0
        swap    d0
        move.w  (a6),d0
        movep.l d0,8+\1(a1)
        endm

; Which of the DSP's flags have changed, d0?  a2 has them as they were: HF2 in bit 3, there is
; a packet, and HF3 in bit 4, it wants more bytes.
        macro   STREAM_FLAGS
        move.b  (a5),d0
        move.l  a2,d1
        eor.b   d1,d0
        endm

; a1 = d0 * 2 in the page \1
        macro   STREAM_PLACE
        move.l  \1,a1
        add.l   d0,a1
        add.l   d0,a1
        endm

; `stream_due`, if there is a picture, onto `page_back`; then this page has everything of
; the stream but for the tiles under the lines, which are on `stream_page` and marked.
stream_decode:
        movem.l d3-d7/a3-a6,-(sp)
        lea     HOST_STATUS.w,a5
        lea     HOST_WORD.w,a6
        clr.w   fill_at
        move.w  #WIDTH/16,fill_left
        move.w  #-1,stream_at
        move.l  stream_due,d0
        beq     .rest
        move.l  d0,a3
        clr.l   stream_due
        move.l  stream_due_size,d0
        add.l   #STREAM_TAIL+STREAM_CHUNK-1,d0
        lsr.l   #8,d0
        move.w  d0,stream_chunks
        move.l  ticks,d0
        add.l   #STREAM_PATIENCE,d0
        move.l  d0,stream_until
        move.l  #$55555555,d5
        move.l  #$33333333,d6
        move.l  #$0f0f0f0f,d7
        move.l  stream_tiles,a4
        add.w   stream_turn,a4          ; this picture's ST_CHANGED
        move.l  stream_flags,a2

.wait   STREAM_FLAGS
        btst    #4,d0
        bne.s   .feed                   ; first: the DSP has nothing to do without it
.look   btst    #3,d0
        bne.s   .packet
        bsr     stream_fill             ; meanwhile
        bne.s   .wait
        move.l  ticks,d0
        cmp.l   stream_until,d0
        ble.s   .wait
        sf      dsp_on                  ; it does not answer: the stream is over
        sf      stream_fast
        move.l  stream_actor,a0
        clr.w   A_SHOWN(a0)
        bra     .done
.feed   tst.w   stream_chunks           ; that is for the next picture
        beq.s   .look
        bsr     stream_feed
        bra.s   .wait

.packet move.l  a2,d1
        eor.b   #1<<3,d1
        move.l  d1,a2
        tst.w   (a6)                    ; two that say nothing
        tst.w   (a6)
.tile   STREAM_FLAGS
        btst    #4,d0
        beq.s   .where
        tst.w   stream_chunks
        beq.s   .where
        bsr     stream_feed
.where  moveq   #0,d0
        move.w  (a6),d0
        cmp.w   #-2,d0
        bhs     .no_tile
        move.w  (a6),d1                 ; its lines
        lsr.w   #1,d0                   ; its place in stream_tiles
        bcc     .pixels
; planes, as they are on the page
        tst.w   (a4,d0.w)
        bne     .planes_covered
        move.w  d1,(a4,d0.w)
        move.w  d0,stream_at
        STREAM_PLACE page_back
.planes addq.w  #1,d1
        bne.s   .planes_some
        lea     8*WIDTH(a1),a0          ; all of them
        move.w  #WIDTH-16,d0
.whole  rept    8
        move.w  (a6),(a1)+
        endr
        add.w   d0,a1
        cmp.l   a0,a1
        bne.s   .whole
        bra.s   .tile
.planes_some
        subq.w  #1,d1
.line   lsr.w   #1,d1                   ; the left half's; the right one's is bit 7 now
        bcc.s   .not_left
        bclr    #7,d1
        beq.s   .left
        rept    8
        move.w  (a6),(a1)+
        endr
        lea     WIDTH-16(a1),a1
        tst.w   d1
        bne.s   .line
        bra     .tile
.left   STREAM_HALF 0
        lea     WIDTH(a1),a1
        tst.w   d1
        bne.s   .line
        bra     .tile
.not_left
        bclr    #7,d1
        beq.s   .none
        STREAM_HALF 1
.none   lea     WIDTH(a1),a1
        tst.w   d1
        bne.s   .line
        bra     .tile

; pixels where both halves have a line, else planes
.pixels tst.w   (a4,d0.w)
        bne     .pixels_covered
        move.w  d1,(a4,d0.w)
        move.w  d0,stream_at
        STREAM_PLACE page_back
.there  addq.w  #1,d1
        bne     .pixels_some
        lea     8*WIDTH(a1),a0
.row    STREAM_ROW
        cmp.l   a0,a1
        bne     .row
        bra     .tile
.pixels_some
        subq.w  #1,d1
.some   lsr.w   #1,d1
        bcc     .some_not_left
        bclr    #7,d1
        beq     .some_left
        move.w  d1,a0
        STREAM_ROW
        move.l  a0,d1
        tst.w   d1
        bne     .some
        bra     .tile
.some_left
        STREAM_HALF 0
        lea     WIDTH(a1),a1
        tst.w   d1
        bne     .some
        bra     .tile
.some_not_left
        bclr    #7,d1
        beq.s   .some_none
        STREAM_HALF 1
.some_none
        lea     WIDTH(a1),a1
        tst.w   d1
        bne     .some
        bra     .tile

; a line of text may be over it
.planes_covered
        bsr.s   .covered
        bra     .planes
.pixels_covered
        bsr.s   .covered
        bra     .there
.covered
        move.l  d0,d2
        divu.w  #ST_ROW,d2              ; row, and the group * 8
        lea     dirt,a0
        lea     (a0,d2.w*4),a0
        swap    d2
        lsr.w   #3,d2
        moveq   #31,d3
        sub.w   d2,d3
        moveq   #0,d2
        bset    d3,d2
        or.l    d2,(a0)
        or.l    d2,TILES*4(a0)
        or.l    d2,2*TILES*4(a0)
        STREAM_PLACE stream_page
        rts

.no_tile
        bne.s   .picture
        bsr     stream_fill             ; the end of the packet: now, not after the last one,
        bra     .wait                   ; the DSP goes on meanwhile
.picture
        tst.w   (a6)                    ; of the picture: that is its last word
        move.l  a2,stream_flags
.rest   move.w  #ST_ALL-1,stream_at
.more   bsr     stream_fill
        bne.s   .more
        move.l  page_back,stream_source
        tst.b   stream_fresh
        beq.s   .old
        sf      stream_fresh
        moveq   #-1,d4                  ; the other two pages have nothing yet
        bsr     stream_new
.old    move.w  stream_turn,d0
        addq.w  #2,d0
        cmp.w   #ST_SIZE,d0
        blo.s   .turn
        moveq   #ST_CHANGED,d0
.turn   move.w  d0,stream_turn
.done   movem.l (sp)+,d3-d7/a3-a6
        rts

; a3 = the picture's bytes: the next ones for the DSP.  It takes a word in less time than
; the 68030 needs for the next one, so nothing is asked for that.
stream_feed:
        subq.w  #1,stream_chunks
        move.l  a2,d1
        eor.b   #1<<4,d1
        move.l  d1,a2
        moveq   #STREAM_CHUNK/2/16-1,d1
.words  rept    16
        move.w  (a3)+,(a6)
        endr
        dbra    d1,.words
        rts

; One of the tiles up to `stream_at` in which this page has lines of an older picture: what was
; new in the two before this one and is not now.  They are on `stream_source`, the page
; before.  Returns the Z flag if there is none.  Keeps a2 to a6 and d5 to d7.
stream_fill:
        movem.w fill_at,d0-d1
        move.l  stream_tiles,a0
        add.w   d0,a0
        move.w  stream_turn,d2
        subq.w  #ST_CHANGED+2,d2
        blt.s   look_first
        beq     look_second
        bra     look_third

; \1 = this picture's ST_CHANGED, \2, \3 = those of the one before it and of the one before
; that; the latter's place is for the next picture
        macro   STREAM_LOOK
        bra.s   .on
.tile   move.w  \2(a0),d3
        or.w    \3(a0),d3
        bne.s   .some
.next   addq.l  #ST_SIZE,a0
        addq.w  #ST_SIZE,d0
        subq.w  #1,d1
        beq.s   .band
.on     cmp.w   stream_at,d0
        ble.s   .tile
        movem.w d0-d1,fill_at
        moveq   #0,d0
        rts
.band   moveq   #WIDTH/16,d1
        lea     ST_ROW-WIDTH/16*ST_SIZE(a0),a0
        add.w   #ST_ROW-WIDTH/16*ST_SIZE,d0
        bra.s   .on
.some   tst.w   ST_COVER(a0)
        bne.s   .next
        clr.w   \3(a0)
        move.w  \1(a0),d2
        move.w  d2,d4
        not.w   d4
        and.w   d4,d3
        beq.s   .next
        bra     fill_tile
        endm

look_first:
        STREAM_LOOK ST_CHANGED,ST_CHANGED+4,ST_CHANGED+2
look_second:
        STREAM_LOOK ST_CHANGED+2,ST_CHANGED,ST_CHANGED+4
look_third:
        STREAM_LOOK ST_CHANGED+4,ST_CHANGED+2,ST_CHANGED

; d0, d1 = the tile and how many are left in its row, d2 = what is new in it, d3 = what the
; page has not
fill_tile:
        moveq   #0,d4
        move.w  d0,d4
        addq.w  #ST_SIZE,d0             ; the next one
        subq.w  #1,d1
        bne.s   .same
        moveq   #WIDTH/16,d1
        add.w   #ST_ROW-WIDTH/16*ST_SIZE,d0
.same   movem.w d0-d1,fill_at
        add.l   d4,d4
        move.l  stream_source,a0
        move.l  page_back,a1
        add.l   d4,a0
        add.l   d4,a1
        move.w  d2,d1                   ; lines that are new in the other half: one half
        ror.w   #8,d1
        and.w   d3,d1
        move.w  d2,d0                   ; the others: both, whatever is missing
        lsr.w   #8,d0
        or.b    d2,d0
        not.b   d0
        move.w  d3,d2
        lsr.w   #8,d2
        or.b    d3,d2
        and.b   d2,d0
        move.w  #WIDTH-16,d2
        tst.w   d1
        bne.s   .half_lines
.line   lsr.b   #1,d0
        bcs.s   .both
        beq.s   .done
        lea     WIDTH(a0),a0
        lea     WIDTH(a1),a1
        bra.s   .line
.both   move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        add.w   d2,a0
        add.w   d2,a1
        tst.b   d0
        bne.s   .line
.done   moveq   #1,d0
        rts

.half_lines
        lsr.b   #1,d0
        bcs.s   .whole
        lsr.w   #1,d1                   ; now bit 7 is the right half's
        bcc.s   .not_left
        movep.l 0(a0),d3
        movep.l d3,0(a1)
        movep.l 8(a0),d3
        movep.l d3,8(a1)
        bra.s   .next
.not_left
        bclr    #7,d1
        beq.s   .next
        movep.l 1(a0),d3
        movep.l d3,1(a1)
        movep.l 9(a0),d3
        movep.l d3,9(a1)
        bra.s   .next
.whole  lsr.w   #1,d1
        move.l  (a0),(a1)
        move.l  4(a0),4(a1)
        move.l  8(a0),8(a1)
        move.l  12(a0),12(a1)
.next   lea     WIDTH(a0),a0
        lea     WIDTH(a1),a1
        tst.w   d1                      ; is there anything left?
        bne.s   .half_lines
        tst.b   d0
        bne.s   .half_lines
        moveq   #1,d0
        rts
