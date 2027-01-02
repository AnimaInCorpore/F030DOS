; The flight's picture: what goes to the DSP (flight.asm) for it, and onto the page.
; Target: MC68030 and the Falcon's DSP56001.  Record: analysis/dsp-3d.md#scene;
; work/flight_dsp.mjs makes the same words for the tests of the DSP's half alone.
;
; What a picture consists of goes into a list as flight.s finds it, and at once to the
; DSP, which turns, lights and clips it while the 68030 looks for more.  If the DSP's
; memory is not enough for a picture it is made in parts from the same list; from the
; second part on a mesh is left out that has no line in it.  The DSP gives groups of
; sixteen pixels as eight words for the planes and a mask of what is a mesh's or a
; line's, and one word for groups of one colour; behind those are the flat pictures
; (sprites.s) and stars.
; a5, a6 and the FL_ names as in flight.s.
;
; Target artefact but for the records that are named.

; The commands
FC_SCAN         equ     0
FC_LOAD_X       equ     1
FC_LOAD_Y       equ     2
FC_LOAD_L       equ     4
FC_PING         equ     5
FC_PICTURE      equ     6
FC_OBJECT       equ     7
FC_LAMPS        equ     8
FC_MESH         equ     9
FC_STROKES      equ     10
FC_FLAT         equ     11
FC_POSTS        equ     12
FC_STARS        equ     13
FC_TELL         equ     14
; Places in the DSP's memory, as in flight.asm
FD_RAW          equ     $0100           ; X
FD_RAMPS        equ     $0600           ; X
FD_MORE         equ     $0b88           ; X
FD_CHOSEN       equ     $1000           ; X
FD_CODES        equ     $1200           ; L
FD_NO_EDGE      equ     $1404           ; L
FD_NO_POINT     equ     $1408
FD_VERTICES     equ     $1410
FD_EDGES        equ     $15f0
        ifeq    WIDTH-640
FD_ARENA        equ     $1a60           ; L
FD_SPARE        equ     600             ; an edge takes a place for each line before it is cut
        else
FD_ARENA        equ     $17c0
FD_SPARE        equ     300
        endc
FD_OUT_ROWS     equ     $3e00           ; Y
FD_STARS        equ     $3f00           ; X
        ifd     GAME                    ; in the game the synthesizer has the memory from here on between two pictures
FD_MESHES       equ     $2a40
        ifeq    WIDTH-640
FD_SECOND       equ     $e00-64-485     ; so much of it is there for a picture, when its first part is full; less an
        else                            ; edge that did not fit before
FD_SECOND       equ     $e00-64-205
        endc
        else
FD_MESHES       equ     $3e00           ; the program's end is above them
FD_SECOND       equ     0
        endc
FD_WINDOW       equ     5               ; X: its size
FD_MIDDLE       equ     $43             ; X: its middle, the pixels' aspect * -128
FD_GAP          equ     $46             ; X: what the last picture has left
FD_OVERFLOW     equ     $52             ; X: bit 23: the picture has to be made again
FD_FLAT         equ     $800000         ; a colour that is no ramp

FD_SLOT         equ     900             ; the largest mesh
FD_MANY         equ     900             ; so much for them if the picture fits beside it, though without FD_SPARE
FD_POINTS_MOST  equ     84              ; of a mesh
FD_EDGES_MOST   equ     113
QUEUE_HALF      equ     480             ; words on the way before it has to say how far it is
FL_CHUNK        equ     400
FL_KEPT_MOST    equ     512             ; places for meshes: a power of 2
FL_BLOCKS_MOST  equ     240             ; and in the DSP
FL_NAMES_MOST   equ     1024

; What stands in the list: a positive number: so many longs, sent as they are; or
FE_MESH         equ     -1              ; the original's mesh, its number, its flags << 16, FL_EXTENT
FE_FLAT         equ     -2              ; the entry's length, then as FC_FLAT without its number

; --------------------------------------------------------------- words to the DSP

; If it does not answer there is no picture: `dsp_on` is off from then on, and what waits
; for it gets nothing.

; d0.w = so many words, FL_CHUNK at most: waits until there is room for them in its queue.
; It has to be a whole command: how far the DSP is it can only be asked between two; or
; from one line of a flat picture to the next.
fl_room_line:
        move.l  #$800000,d1
        bra.s   fl_room_ask
fl_room:
        moveq   #FC_PING,d1
fl_room_ask:
        tst.b   dsp_on
        beq.s   .none
        ifd     GAME
        tst.l   snd_list_at
        beq.s   .direct
        bsr     fl_listed
        beq.s   .none
.direct
        endc
        add.w   d0,FL_SINCE(a6)
        cmp.w   #QUEUE_HALF,FL_SINCE(a6)
        bls.s   .none
        bsr.s   fl_ask
.none   rts
; d1.l = the word for it: how far is it?  d0.w words come next.  First it has to answer when it was asked the last time.
fl_ask: move.w  d0,-(sp)
        tst.b   FL_STARS_DUE(a6)
        beq.s   .no_stars
        movem.l d1/a0-a1,-(sp)
        bsr     fl_stars_take
        movem.l (sp)+,d1/a0-a1
.no_stars
        tst.w   FL_ASKED(a6)
        beq.s   .ask
        subq.w  #1,FL_ASKED(a6)
        bsr     fl_answer
.ask    move.l  d1,d0
        bsr     fl_word
        addq.w  #1,FL_ASKED(a6)
        move.w  (sp)+,FL_SINCE(a6)
        rts

        ifd     GAME
; While the DSP still makes the music for this picture's time (translate/rt/falcon/sound.s), its commands go to `snd_list`.
; A command of d0.w words comes, d1.l = the word with which `fl_ask` would ask.  Equal: it goes there, too.  Not equal: the
; DSP is the picture's from now on, and has all that was there.  Keeps all registers.
fl_listed:
        movem.l d0-d2/a0-a1,-(sp)
        moveq   #0,d2
        move.w  d0,d2
        move.l  snd_list_at,a0
        lea     (a0,d2.l*4),a1
        cmp.l   #snd_list_end,a1
        bhi.s   .release
        bsr     snd_enough
        bge.s   .release
        add.w   d2,FL_SINCE(a6)
        cmp.w   #QUEUE_HALF,FL_SINCE(a6)
        bls.s   .listed
        move.w  d2,FL_SINCE(a6)         ; here it has to be asked
        move.l  snd_cuts_at,a1
        move.l  a0,(a1)+
        move.l  d1,(a1)+
        move.l  a1,snd_cuts_at
.listed movem.l (sp)+,d0-d2/a0-a1
        cmp.w   d0,d0
        rts
.release
        bsr.s   fl_release
        movem.l (sp)+,d0-d2/a0-a1
        cmp.w   #0,a7
        rts

; The DSP makes no more music: it gets what is in the list, and what follows comes directly.  Keeps all registers.
fl_release:
        tst.l   snd_list_at
        bne.s   .list
        rts
.list   movem.l d0-d3/a0-a4,-(sp)
        bsr     snd_fold
        lea     snd_list,a0
        lea     snd_cuts,a3
        move.l  snd_list_at,a4
        clr.l   snd_list_at
        move.b  FL_STARS_DUE(a6),d3     ; not before it has been asked for them
        sf      FL_STARS_DUE(a6)
.part   move.l  a4,d2
        cmp.l   snd_cuts_at,a3
        bhs.s   .last
        move.l  (a3),d2
.last   move.l  d2,d0
        sub.l   a0,d0
        lsr.l   #2,d0
        bsr     fl_put
        tst.b   d3
        beq.s   .no_stars
        cmp.l   snd_stars_at,d2
        blo.s   .no_stars
        st      FL_STARS_DUE(a6)
        moveq   #0,d3
.no_stars
        cmp.l   snd_cuts_at,a3
        bhs.s   .all
        addq.l  #4,a3
        move.l  (a3)+,d1
        move.w  FL_SINCE(a6),d0
        move.l  a0,-(sp)
        bsr     fl_ask
        move.l  (sp)+,a0
        bra.s   .part
.all    movem.l (sp)+,d0-d3/a0-a4
        rts
        endc

; The next word that comes from it, in d0.l.
fl_answer:
        tst.b   dsp_on
        beq.s   .none
        move.l  #$400000,d0             ; more than ten seconds
.wait   btst    #0,HOST_STATUS.w
        bne.s   .there
        subq.l  #1,d0
        bne.s   .wait
        sf      dsp_on
.none   moveq   #0,d0
        rts
.there  move.l  HOST_LONG.w,d0
        and.l   #$ffffff,d0
        rts

        ifd     GAME
; What it still has to answer: nobody else may find that there (translate/rt/falcon/sound.s).  Keeps all registers.
fl_settle:
        movem.l d0/a6,-(sp)
        lea     flight_space,a6
        bra.s   .next
.one    subq.w  #1,FL_ASKED(a6)
        bsr     fl_answer
.next   tst.w   FL_ASKED(a6)
        bne.s   .one
        movem.l (sp)+,d0/a6
        rts
        endc

; d0.l = a word for it.
fl_word:
        move.l  d1,-(sp)
        move.l  #$400000,d1
.wait   btst    #1,HOST_STATUS.w
        bne.s   .there
        subq.l  #1,d1
        bne.s   .wait
        sf      dsp_on
        bra.s   .none
.there  move.l  d0,HOST_LONG.w
.none   move.l  (sp)+,d1
        rts

; a0 = longs, d0.w = how many: a command for the DSP.  a0 is behind them.
fl_send:
        move.w  d0,-(sp)
        bsr     fl_room
        move.w  (sp)+,d0
; The same words when there is room for them.
fl_put: tst.b   dsp_on
        beq.s   .none
        ifd     GAME
        tst.l   snd_list_at
        bne.s   .list
        endc
        move.l  a2,-(sp)
        lea     HOST_STATUS.w,a1
        lea     HOST_LONG.w,a2
        lsr.w   #1,d0
        bcc.s   .next
.word   btst    #1,(a1)
        beq.s   .word
        move.l  (a0)+,(a2)
        bra.s   .next
.pair   btst    #2,(a1)                 ; there is room for two
        beq.s   .pair
        move.l  (a0)+,(a2)
        move.l  (a0)+,(a2)
.next   dbra    d0,.pair
        move.l  (sp)+,a2
.none   rts
        ifd     GAME
.list   move.l  snd_list_at,a1
        lsr.w   #1,d0
        bcc.s   .list_next
        move.l  (a0)+,(a1)+
        bra.s   .list_next
.list_pair
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
.list_next
        dbra    d0,.list_pair
        move.l  a1,snd_list_at
        rts
        endc

; d0.w = a command that loads, d1.w = to, d2.w = how many, a0 = longs.
fl_load:
        movem.l d3-d5,-(sp)
        move.w  d0,d3
        move.w  d1,d4
        move.w  d2,d5
.chunk  move.w  d5,d2
        beq.s   .none
        cmp.w   #FL_CHUNK-3,d2
        bls.s   .last
        move.w  #FL_CHUNK-3,d2
.last   sub.w   d2,d5
        lea     FL_SEND(a6),a1
        moveq   #0,d0
        move.w  d3,d0
        move.l  d0,(a1)+
        move.w  d2,d0
        move.l  d0,(a1)+
        move.w  d4,d0
        move.l  d0,(a1)+
        add.w   d2,d4
        move.w  d2,-(sp)
        move.l  a0,-(sp)
        moveq   #3,d0
        add.w   d2,d0
        bsr     fl_room
        lea     FL_SEND(a6),a0
        moveq   #3,d0
        bsr     fl_put
        move.l  (sp)+,a0
        move.w  (sp)+,d0
        bsr     fl_put
        bra.s   .chunk
.none   movem.l (sp)+,d3-d5
        rts

; L words: a0 = X, Y ... as longs, d1.w = to, d2.w = how many.
fl_load_pairs:
        movem.l d3-d5/a2-a3,-(sp)
        move.l  a0,a3
        move.w  d1,d4
        move.w  d2,d5
.chunk  move.w  d5,d3
        beq.s   .none
        cmp.w   #(FL_CHUNK-4)/2,d3
        bls.s   .last
        move.w  #(FL_CHUNK-4)/2,d3
.last   sub.w   d3,d5
        bsr     fl_load_l
        move.l  a3,a0
        move.w  d3,d0
        add.w   d0,d0
        bsr     fl_put
        move.l  a0,a3
        bra.s   .chunk
.none   movem.l (sp)+,d3-d5/a2-a3
        rts

; -------------------------------------------------------------- a mesh for the DSP

; \1 = an address behind a5: its place in the block, marked as one
        macro   IN_BLOCK
        sub.l   a5,\1
        lsr.l   #3,\1
        bset    #31,\1
        endm
; \1 = a line's width: [EB144]
        macro   THICKER
        ifeq    WIDTH-640
        add.w   \1,\1
        endc
        endm
; the vertex or edge whose number is \1, to (a3)+
        macro   VERTEX_OF
        moveq   #0,d0
        move.b  \1,d0
        lsl.w   #2,d0
        add.w   #FD_VERTICES,d0
        move.l  d0,(a3)+
        endm
        macro   EDGE_OF
        moveq   #0,d0
        move.b  \1,d0
        lsl.w   #2,d0
        add.w   #FD_EDGES,d0
        move.l  d0,(a3)+
        endm

; DOS: 0x1D61B for what does not depend on where it is; record: flight.md#mesh
; `compile`: a0 = the original's mesh: to FL_FORMS_AT, as flight.asm wants it; d0.l = how
; many L words, or 0: the DSP has no room for so many points.
fl_compile:
        movem.l d3-d7/a2-a6,-(sp)
        move.l  a0,a2
        move.l  FL_FORMS_AT(a6),a5
        lea     FD_SLOT*8(a5),a0
        move.l  a0,fl_form_end
        moveq   #0,d3
        move.b  -3(a2),d3               ; points
        moveq   #0,d4
        move.b  -4(a2),d4               ; edges
        cmp.w   #FD_POINTS_MOST,d3
        bhi     .bad
        cmp.w   #FD_EDGES_MOST,d4
        bhi     .bad
        move.b  -1(a2),d0
        and.b   #$fe,d0
        cmp.b   #$40,d0
        beq     .strokes
        moveq   #0,d5
        move.b  -5(a2),d5               ; faces
        move.w  d5,d0
        neg.w   d0
        lea     -5(a2,d0.w),a0          ; the box
        move.l  a5,a3
        move.l  d3,(a3)+                ; M_POINTS
        moveq   #7*8,d0
        add.l   a5,d0
        IN_BLOCK d0
        move.l  d0,(a3)+
        move.l  d4,(a3)+                ; M_EDGES
        moveq   #0,d0
        move.w  d5,d0
        add.w   d0,d0
        move.w  d4,d1
        lsl.w   #2,d1
        add.w   d1,d0
        add.w   #$218,d0
        move.l  d0,(a3)+
        move.l  d5,(a3)+                ; M_SIDES
        move.w  d3,d0
        mulu.w  #3*8,d0
        lea     7*8(a5,d0.l),a4         ; the faces
        move.l  a4,d0
        IN_BLOCK d0
        move.l  d0,(a3)+
        clr.l   (a3)+                   ; M_TREE
        clr.l   (a3)+
        move.l  #$ffffff,d6             ; bit 31 is for places
        moveq   #3-1,d1
.box    move.w  -(a0),d0
        ext.l   d0
        and.l   d6,d0
        move.l  d0,(a3)+
        move.w  -6+2-2(a0),d0
        ext.l   d0
        and.l   d6,d0
        move.l  d0,(a3)+
        dbra    d1,.box
        subq.l  #6,a0
        move.w  d3,d1                   ; the points and their normals
        mulu.w  #6,d1
        neg.w   d1
        lea     (a0,d1.w),a1
        move.w  d3,d2
        mulu.w  #3,d2
        bra.s   .next_word
.word   move.w  -(a0),d0
        tst.b   -2(a2)
        beq.s   .plain
        move.w  d0,d1
        clr.b   d1
        cmp.w   #$7f00,d1
        bne.s   .plain
        moveq   #0,d1                   ; the same as another point's
        move.b  d0,d1
        lsr.w   #1,d1
        mulu.w  #3*8,d1
        neg.l   d1
        move.l  (a3,d1.l),(a3)+
        bra.s   .normal
.plain  ext.l   d0
        and.l   d6,d0
        move.l  d0,(a3)+
.normal move.w  -(a1),d0
        swap    d0
        clr.w   d0
        lsr.l   #8,d0
        move.l  d0,(a3)+
.next_word
        dbra    d2,.word
        ; a1 = the faces' records, a4 = F, a3 = the lists behind them
        move.l  a4,a3
        move.w  d5,d0
        mulu.w  #6*8,d0
        add.l   d0,a3
        moveq   #0,d7                   ; the end of what they have
        move.w  d5,d7
        lsl.w   #3,d7
        neg.l   d7
        add.l   a1,d7
        moveq   #0,d6
        bra     .next_face
.face   move.w  -6-2(a1),d0
        neg.w   d0
        lea     (a1,d0.w),a6            ; its corners
        move.w  -2(a1),d0
        swap    d0
        clr.w   d0
        lsr.l   #8,d0
        move.l  d0,(a4)+                ; F_NORMAL, F_MARK
        clr.l   (a4)+
        move.w  -2-2(a1),d0
        swap    d0
        clr.w   d0
        lsr.l   #8,d0
        move.l  d0,(a4)+
        move.w  d6,d1
        neg.w   d1
        moveq   #0,d0
        move.b  -5-1(a2,d1.w),d0
        move.l  d0,(a4)+                ; F_COLOUR
        move.w  -4-2(a1),d0
        swap    d0
        clr.w   d0
        lsr.l   #8,d0
        move.l  d0,(a4)+
        move.b  -(a6),d1
        moveq   #0,d0
        move.w  d6,d0
        swap    d0
        move.b  d1,d2
        lsr.b   #6,d2                   ; bit 7: it has a back, bit 6: smooth
        lsr.b   #1,d2
        bcc.s   .dull
        addq.w  #2,d0
.dull   tst.b   d2
        beq.s   .open
        addq.w  #1,d0
.open   cmp.b   #$c2,d1
        bne.s   .signs
        addq.w  #8,d0
.signs  move.l  d0,(a4)+                ; F_FLAGS
        moveq   #0,d0
        move.b  -3(a6),d0
        lsl.w   #2,d0
        add.w   #FD_VERTICES,d0
        move.l  d0,(a4)+                ; F_VERTEX
        move.l  a3,d0
        IN_BLOCK d0
        move.l  d0,(a4)+                ; F_LIST
        clr.l   (a4)+
        moveq   #$3f,d2
        and.w   d1,d2
        move.l  d2,(a4)+                ; F_COUNT
        clr.l   (a4)+
        clr.l   (a4)+
        cmp.w   #2,d2
        bne.s   .corners
        VERTEX_OF -3(a6)                ; a line
        EDGE_OF -5(a6)
        VERTEX_OF -4(a6)
        moveq   #0,d0
        move.w  -2(a6),d0
        THICKER d0
        move.l  d0,(a3)+
        subq.l  #7,a6
        bra.s   .listed
.corners
        bra.s   .next_corner
.corner VERTEX_OF -(a6)
        EDGE_OF -(a6)
.next_corner
        dbra    d2,.corner
        VERTEX_OF -1(a6)
        clr.l   (a3)+
        VERTEX_OF -3(a6)
        clr.l   (a3)+
        subq.l  #3,a6
.listed cmp.l   d7,a6                   ; the end is the lowest one: it lies backwards
        bhs.s   .inside
        move.l  a6,d7
.inside cmp.l   fl_form_end,a3
        bhi     .bad
        subq.l  #8,a1
        addq.w  #1,d6
.next_face
        cmp.w   d5,d6
        blo     .face
        move.l  20(a5),a4               ; F
        cmp.b   #$82,-1(a2)
        blo.s   .no_tree
        move.l  d7,a1                   ; the tree: a node for each face
        moveq   #0,d0
        move.b  -1(a1),d0
        mulu.w  #6,d0
        add.l   a4,d0
        move.l  d0,3*8(a5)              ; M_TREE
        move.w  d5,d6
        bra.s   .next_node
.node   moveq   #0,d0
        move.b  -1(a1),d0
        mulu.w  #6,d0
        add.l   a4,d0                   ; as it is in the block
        and.l   #$ffffff,d0
        lea     5*8(a5,d0.l*8),a0
        move.w  -1-2(a1),d1
        beq.s   .next_in_row
        bmi.s   .both
        moveq   #0,d0
        neg.w   d1
        move.b  -1(a1,d1.w),d0
        mulu.w  #6,d0
        add.l   a4,d0
        move.l  d0,4(a0)
        cmp.w   #-3,d1
        bge.s   .next_in_row
.both   moveq   #0,d0
        move.b  -4(a1),d0
        mulu.w  #6,d0
        add.l   a4,d0
        move.l  d0,(a0)
.next_in_row
        subq.l  #3,a1
.next_node
        dbra    d6,.node
        move.l  a1,d7
.no_tree
        move.l  d7,a1                   ; what is painted on them
        move.w  -(a1),d6
        ble     .done
        ext.l   d6
        move.l  d6,3*8+4(a5)
        bra     .next_mark
.mark   moveq   #0,d0
        move.b  -1(a1),d0
        mulu.w  #6,d0
        add.l   a4,d0
        and.l   #$ffffff,d0
        lea     (a5,d0.l*8),a0          ; its face
        move.w  -1-2(a1),d0
        neg.w   d0
        lea     (a1,d0.w),a6
        move.l  a3,d0
        IN_BLOCK d0
        move.l  d0,4(a0)                ; F_MARK
        move.l  3*8+4(a0),d3            ; F_LIST
        moveq   #0,d5
        move.b  -(a6),d5                ; shapes
        clr.l   (a3)+
        move.l  d5,(a3)+
        move.w  d5,d1
        bra.s   .next_colour
.colour moveq   #0,d0
        move.b  -(a6),d0
        move.l  d0,(a3)+
        clr.l   (a3)+
.next_colour
        dbra    d1,.colour
        bra     .next_shape
.shape  move.l  #$7fffff,d1             ; how far it can be seen
        cmp.b   #$ff,-1(a6)
        bne.s   .always
        move.l  -1-4(a6),d0
        subq.l  #5,a6
        cmp.l   d1,d0
        bge.s   .always
        move.l  d0,d1
        and.l   #$ffffff,d1
.always moveq   #0,d2
        move.b  -(a6),d2                ; corners, or a line's width
        moveq   #0,d4
        cmp.w   #16,d2
        bls.s   .polygon
        move.w  d2,d4
        sub.w   #16,d4
        THICKER d4
        moveq   #2,d2
.polygon
        move.l  d1,(a3)+
        move.l  d2,(a3)+
        move.l  d4,(a3)+
        clr.l   (a3)+
        bra.s   .next_point
.point  moveq   #0,d0
        move.b  -(a6),d0
        lsr.w   #1,d0
        add.l   d3,d0
        move.l  d0,(a3)+
        bsr     .part
        bsr     .part
        clr.l   (a3)+
.next_point
        dbra    d2,.point
        cmp.l   fl_form_end,a3
        bhi.s   .bad
.next_shape
        dbra    d5,.shape
        subq.l  #3,a1
.next_mark
        dbra    d6,.mark
.done   move.l  a3,d0
        sub.l   a5,d0
        lsr.l   #3,d0
        cmp.l   #FD_SLOT,d0
        bls.s   .good
.bad    moveq   #0,d0
.good   movem.l (sp)+,d3-d7/a2-a6
        rts
.part   moveq   #0,d0                   ; 32nds
        move.b  -(a6),d0
        swap    d0
        lsl.l   #2,d0
        move.l  d0,(a3)+
        rts

; DOS: 0x1D81C; record: flight.md#lines
; Lines in space: a2 = the mesh, d3 = points, d4 = lines.
.strokes
        tst.w   d4
        beq.s   .bad
        move.l  a5,a3
        move.l  d3,(a3)+
        move.w  d4,d0
        lsl.w   #4,d0
        lea     2*8(a5,d0.w),a4         ; the points behind the lines
        move.l  a4,d0
        IN_BLOCK d0
        move.l  d0,(a3)+
        move.l  d4,(a3)+
        clr.l   (a3)+
        lea     -4(a2),a1
        move.w  d3,d1
        mulu.w  #3,d1
        bra.s   .next_place
.place  move.w  -(a1),d0
        ext.l   d0
        and.l   #$ffffff,d0
        move.l  d0,(a4)+
        clr.l   (a4)+
.next_place
        dbra    d1,.place
        bra.s   .next_line
.line   VERTEX_OF -3(a1)
        VERTEX_OF -4(a1)
        moveq   #0,d0
        move.w  -2(a1),d0
        THICKER d0
        move.l  d0,(a3)+
        moveq   #0,d0
        move.b  -5(a1),d0
        add.w   d0,d0
        add.l   #FD_FLAT+FD_CODES,d0
        move.l  d0,(a3)+
        subq.l  #5,a1
.next_line
        dbra    d4,.line
        move.l  a4,a3
        bra     .done

; -------------------------------------------------------------- the picture's list

; `mesh`: a0 = a mesh: FL_P, FL_MX to FL_L, FL_R0 to FL_R2, FL_W, FL_SURFACEOF ...:
; it, and what has changed since the last one.
fl_mesh:
        movem.l d3/a2-a3,-(sp)
        move.l  a0,a2
        move.b  -1(a2),d3
        cmp.b   #$ff,d3
        beq     .unknown
        btst    #0,d3
        bne.s   .own
        lea     FL_VX(a6),a0            ; it does not turn with the object, nor does
        lea     FL_MX(a6),a1            ; what comes behind it
        moveq   #9-1,d1
.axes   move.w  (a0)+,(a1)+
        dbra    d1,.axes
        st      FL_NEW(a6)
.own    move.b  FL_KIND(a6),d0
        eor.b   d3,d0
        btst    #0,d0
        beq.s   .same_kind
        st      FL_NEW(a6)
.same_kind
        move.b  d3,FL_KIND(a6)
        move.b  d3,d0
        and.b   #$fe,d0
        cmp.b   #$40,d0
        beq.s   .is
        and.b   #$fc,d0
        cmp.b   #$80,d0
        bne     .none
.is     move.l  #$80007fff,FL_EXTENT(a6)
        cmp.b   #$42,d3                 ; lines have no box
        blo.s   .in_view
        bsr     fl_find
        tst.w   d0
        beq     .none
        tst.w   KP_BLOCK(a3)
        bne.s   .known
        bsr     fl_box_seen
        tst.w   d0
        beq     .none
.known  cmp.w   #1,FL_PARTS(a6)
        beq.s   .in_view
        bsr     fl_extent
.in_view
        cmp.l   #fl_list_most,FL_LIST_AT(a6)
        bhs     .full
        cmp.w   #FL_NAMES_MOST,FL_NAME(a6)
        bhs     .full
        move.w  FL_SET(a6),d0
        cmp.w   FL_SET_SENT(a6),d0
        beq.s   .colours
        bsr     fl_send_set
.colours
        moveq   #0,d3                   ; M_MARKS, M_TARGET
        tst.w   FL_MARKSON(a6)
        beq.s   .unpainted
        moveq   #1,d3
.unpainted
        move.w  FL_SURFACEOF(a6),d0
        cmp.w   FL_TARGET(a6),d0
        bne.s   .not_it
        addq.w  #2,d3
        move.w  FL_MARKED(a6),d0
        cmp.w   FL_MARKED_SENT(a6),d0
        beq.s   .not_it
        bsr     fl_send_chosen
.not_it tst.b   FL_NEW(a6)
        beq.s   .object
        bsr     fl_send_object
.object move.w  FL_LAMPS_N(a6),d0
        or.w    FL_LAMPS_SENT(a6),d0
        beq.s   .lamps
        bsr     fl_send_lamps
.lamps  move.w  FL_NAME(a6),d1
        addq.w  #1,FL_NAME(a6)
        lea     fl_names,a0
        lea     (a0,d1.w*4),a0
        move.w  FL_SURFACEOF(a6),(a0)+
        move.w  FL_COMPONENT(a6),(a0)
        move.l  FL_LIST_AT(a6),a0
        move.l  a0,a3
        moveq   #FE_MESH,d0
        move.l  d0,(a0)+
        move.l  a2,(a0)+
        ext.l   d1
        move.l  d1,(a0)+
        swap    d3
        move.l  d3,(a0)+
        move.l  FL_EXTENT(a6),(a0)+
        move.l  a0,FL_LIST_AT(a6)
        move.l  a3,a0
        bsr     fl_emit
.none   movem.l (sp)+,d3/a2-a3
        rts
.unknown
        REFUSE  10                      ; a mesh of free polygons
        bra.s   .none
.full   REFUSE  8                       ; no room in the list
        bra.s   .none

; The object.
fl_send_object:
        movem.l d3-d4/a2,-(sp)
        sf      FL_NEW(a6)
        move.l  FL_LIST_AT(a6),a0
        moveq   #31,d0
        move.l  d0,(a0)+
        moveq   #FC_OBJECT,d0
        move.l  d0,(a0)+
        lea     FL_MX(a6),a1            ; and the light behind them
        moveq   #12-1,d1
.axes   move.w  (a1)+,d0
        ext.l   d0
        lsl.l   #8,d0
        move.l  d0,(a0)+
        dbra    d1,.axes
        lea     FL_P(a6),a1
        move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
        moveq   #2,d2                   ; O_OWN
        btst    #0,FL_KIND(a6)
        bne.s   .own
        moveq   #0,d2
.own    moveq   #2,d3
        cmp.w   #$5000,FL_SURFACEOF(a6)
        blo.s   .near
        addq.w  #1,d2                   ; O_FAR
        moveq   #4,d3
.near   lea     FL_R0(a6),a1
        moveq   #3-1,d1
.rows   move.w  (a1)+,d0
        ext.l   d0
        lsl.l   d3,d0
        move.l  d0,(a0)+
        move.w  FL_R1-FL_R0-2(a1),d0
        ext.l   d0
        neg.l   d0
        lsl.l   d3,d0
        move.l  d0,(a0)+
        move.w  FL_R2-FL_R0-2(a1),d0
        ext.l   d0
        lsl.l   d3,d0
        move.l  d0,(a0)+
        dbra    d1,.rows
        lea     FL_W(a6),a1
        moveq   #3-1,d1
.world  move.l  (a1)+,d0
        asr.l   #5,d0
        lsl.l   #8,d0
        move.l  d0,(a0)+
        dbra    d1,.world
        moveq   #0,d0
        move.w  FL_SURFACEOF(a6),d0
        move.l  d0,(a0)+
        move.l  FL_RADIUS(a6),(a0)+
        move.l  d2,(a0)+
        movem.l (sp)+,d3-d4/a2
; Target artefact: a0 = the end of an entry that begins at the list's: to the DSP.
fl_send_entry:
        move.l  FL_LIST_AT(a6),a1
        move.l  a0,FL_LIST_AT(a6)
        move.l  a1,a0
        bra     fl_emit

fl_send_lamps:
        move.l  FL_LIST_AT(a6),a0
        moveq   #0,d1
        move.w  FL_LAMPS_N(a6),d1
        move.w  d1,FL_LAMPS_SENT(a6)
        move.l  d1,d0
        lsl.w   #2,d0
        addq.w  #2,d0
        move.l  d0,(a0)+
        moveq   #FC_LAMPS,d0
        move.l  d0,(a0)+
        move.l  d1,(a0)+
        lea     FL_LAMPS(a6),a1
        bra.s   .next
.lamp   move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
.next   dbra    d1,.lamp
        bra.s   fl_send_entry

; DOS: 0x1D480; record: flight.md#colours
; What [C19EC] and [C1C5E] have now.
fl_send_set:
        move.w  FL_SET(a6),FL_SET_SENT(a6)
        move.l  FL_LIST_AT(a6),a0
        moveq   #3+16+4,d0
        move.l  d0,(a0)+
        moveq   #FC_LOAD_X,d0
        move.l  d0,(a0)+
        moveq   #16,d0
        move.l  d0,(a0)+
        move.l  #FD_RAW+128+$c19ec-$c191c,(a0)+
        lea     dosr-$c19ec,a1
        moveq   #16-1,d1
.ramp   moveq   #0,d0
        move.b  -(a1),d0
        move.l  d0,(a0)+
        dbra    d1,.ramp
        moveq   #FC_LOAD_X,d0
        move.l  d0,(a0)+
        moveq   #1,d0
        move.l  d0,(a0)+
        move.l  #FD_MORE+$c1c5e-$c1c50,(a0)+
        moveq   #0,d0
        move.b  dosr-1-$c1c5e,d0
        move.l  d0,(a0)+
        bra   fl_send_entry

; DOS: in 0x1E7E4; record: flight.md#light
; The colours of the target, by FL_MARKED.
fl_send_chosen:
        move.w  FL_MARKED(a6),d2
        move.w  d2,FL_MARKED_SENT(a6)
        move.l  FL_LIST_AT(a6),a0
        moveq   #3+64,d0
        move.l  d0,(a0)+
        moveq   #FC_LOAD_X,d0
        move.l  d0,(a0)+
        moveq   #64,d0
        move.l  d0,(a0)+
        move.l  #FD_CHOSEN,(a0)+
        move.l  a2,-(sp)
        lea     dosr-$c1c13,a2
        mulu.w  #3,d2
        sub.w   d2,a2
        lea     dosr-$c1beb,a1
        moveq   #64-1,d1
.colour moveq   #0,d2
        move.b  -(a1),d2
        neg.w   d2
        moveq   #0,d0
        move.b  -1(a2,d2.w),d0
        move.l  d0,(a0)+
        dbra    d1,.colour
        move.l  (sp)+,a2
        bra     fl_send_entry

; a0 = an entry of the list: to the DSP, as far as it belongs to this part.
fl_emit:
        move.l  (a0)+,d0
        bpl     fl_send
        cmp.l   #FE_FLAT,d0
        beq.s   .flat
        movem.l d3-d4/a2,-(sp)
        move.l  (a0)+,a2                ; a mesh
        movem.l (a0)+,d3-d4
        cmp.w   FL_STATES(a6),d3
        bhs.s   .wanted
        move.w  d3,d0
        add.w   d0,d0
        add.w   FL_STATE_AT(a6),d0
        tst.w   FL_PART(a6)
        beq.s   .first
        tst.b   FL_FEWER_ON(a6)
        beq.s   .wanted
        move.w  (a0)+,d1                ; is it on this part's lines?
        cmp.w   FL_END(a6),d1
        bge.s   .none
        move.w  (a0),d1
        cmp.w   FL_FIRST(a6),d1
        ble.s   .none
        bset    #19,d4
.first  bset    #18,d4
        move.w  d0,d4
.wanted bsr     fl_keep
        move.w  d0,d1
        beq.s   .none
        lea     FL_SEND(a6),a0
        cmp.b   #$42,-1(a2)
        blo.s   .strokes
        moveq   #FC_MESH,d0
        move.l  d0,(a0)+
        move.l  d1,(a0)+
        move.l  d3,(a0)+
        move.l  d4,(a0)+
        moveq   #4,d0
        bra.s   .send
.strokes
        moveq   #FC_STROKES,d0
        move.l  d0,(a0)+
        move.l  d1,(a0)+
        moveq   #2,d0
.send   lea     FL_SEND(a6),a0
        bsr     fl_send
.none   movem.l (sp)+,d3-d4/a2
        rts
.flat   movem.l d3-d6/a2,-(sp)
        addq.l  #4,a0
        lea     fl_flat,a1
        moveq   #FC_FLAT,d0
        move.l  d0,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,d3                ; its first line
        move.l  (a0)+,d4                ; and how many
        add.l   d3,d4
        move.w  FL_FIRST(a6),d0
        ext.l   d0
.above  cmp.l   d0,d3                   ; those above this part are left out
        bge.s   .top
        addq.l  #1,d3
        cmp.l   d4,d3
        bgt.s   .beyond
        move.l  (a0)+,d1
        lea     (a0,d1.l*8),a0
        bra.s   .above
.beyond move.l  d0,d3                   ; all of it
        move.l  d0,d4
.top    move.l  d3,(a1)+
        move.w  FL_END(a6),d0
        ext.l   d0
        cmp.l   d0,d4
        ble.s   .bottom
        move.l  d0,d4
        cmp.l   d3,d4
        bge.s   .cut
        move.l  d3,d4
.cut                                    ; and those below it
.bottom sub.l   d3,d4
        move.l  d4,(a1)+
        move.l  a0,a2
        lea     fl_flat,a0
        moveq   #8,d0
        bsr     fl_send
.some   tst.l   d4                      ; as many lines as there is room for at a time
        beq.s   .all
        move.l  a2,a0
        moveq   #0,d5
.line   move.l  (a2),d1
        add.w   d1,d1
        addq.w  #1,d1
        move.w  d5,d0
        add.w   d1,d0
        cmp.w   #FL_CHUNK,d0
        bls.s   .fits
        tst.w   d5                      ; one alone goes in any case
        bne.s   .piece
.fits
        move.w  d0,d5
        lea     (a2,d1.w*4),a2
        subq.l  #1,d4
        bne.s   .line
.piece  move.w  d5,d0
        bsr     fl_room_line
        move.w  d5,d0
        bsr     fl_put
        bra.s   .some
.all    movem.l (sp)+,d3-d6/a2
        rts

; ------------------------------------------------------- the meshes that the DSP has

; A mesh stays as `fl_compile` has made it: the original does not change them while it
; flies.  Of the DSP's memory they have what the last picture has left, from the top down,
; as a list of blocks in order.  A cursor goes round in it: a mesh that the DSP has not got
; goes where the cursor is, over what is there, but not over what this picture has or the
; last one had; if there is no such place then over the last one's, and then over any.  A
; mesh's words may go as soon as the command that draws it is done.

                rsreset
KP_MESH         rs.l    1               ; the original's, or 0
KP_DATA         rs.l    1               ; what `fl_compile` has made of it
KP_BLOCK        rs.w    1               ; its block in fl_blocks, or 0: the DSP has not got it
KP_LENGTH       rs.w    1               ; L words
KP_FIRST        rs.w    1               ; so many of them before the points,
KP_POINTS       rs.w    1               ; that have no places among them
KP_SIZE         rs.b    0

                rsreset
BK_NEXT         rs.w    1               ; the one below it, or 0; of a free one: the next free one
BK_FROM         rs.w    1               ; down from FL_TOP
BK_END          rs.w    1
BK_PLACE        rs.w    1               ; the same for the DSP
BK_STAMP        rs.w    1               ; the last picture that it was in
                rs.w    1
BK_KEPT         rs.l    1               ; whose it is
BK_SIZE         rs.b    0

; a2 = a mesh: a3 = what is known of it, d0.w = 0 if the DSP has no room for so many points.
fl_find:
        move.l  a2,d0
        lsr.l   #1,d0
        move.l  d0,d1
        lsr.l   #8,d1
        eor.w   d1,d0
.look   and.w   #FL_KEPT_MOST-1,d0
        move.w  d0,d1
        lsl.w   #4,d1
        lea     fl_kept,a3
        add.w   d1,a3
        cmp.l   KP_MESH(a3),a2
        beq.s   .there
        addq.w  #1,d0
        tst.l   KP_MESH(a3)
        bne.s   .look
        cmp.w   #FL_KEPT_MOST-64,FL_KEPT_N(a6)
        bhs.s   .full
        cmp.l   #fl_forms+FL_FORMS_SIZE-FL_FORM_MOST,FL_FORMS_AT(a6)
        bhi.s   .full
        move.l  a2,a0
        bsr     fl_compile
        tst.w   d0
        beq.s   .bad
        addq.w  #1,FL_KEPT_N(a6)
        move.l  a2,KP_MESH(a3)
        move.l  FL_FORMS_AT(a6),a0
        move.l  a0,KP_DATA(a3)
        clr.w   KP_BLOCK(a3)
        move.w  d0,KP_LENGTH(a3)
        move.w  2(a0),d1
        mulu.w  #3,d1
        move.w  d1,KP_POINTS(a3)
        cmp.b   #$42,-1(a2)
        blo.s   .strokes
        move.w  #7,KP_FIRST(a3)
        bra.s   .add
.strokes
        move.w  d0,d2                   ; they are behind the lines
        sub.w   d1,d2
        move.w  d2,KP_FIRST(a3)
.add    lsl.l   #3,d0
        add.l   d0,FL_FORMS_AT(a6)
.there  moveq   #1,d0
        rts
.full   bsr     fl_forget
        bra     fl_find
.bad    REFUSE  12                      ; a mesh that is too large
        moveq   #0,d0
        rts

; a2 = a mesh: where the DSP has it from now on, d0.w, or 0 if it cannot be drawn.
fl_keep:
        movem.l d3-d7/a3-a4,-(sp)
        bsr     fl_find
        tst.w   d0
        beq     .done
        moveq   #0,d3
        move.w  KP_LENGTH(a3),d3
        cmp.w   FL_LARGEST(a6),d3
        bls.s   .not_larger
        move.w  d3,FL_LARGEST(a6)
.not_larger
        lea     fl_blocks,a4
        move.w  KP_BLOCK(a3),d1
        beq.s   .new
        lea     (a4,d1.w),a0
        add.l   d3,FL_HITS(a6)
        move.w  FL_STAMP(a6),BK_STAMP(a0)
        moveq   #0,d0
        move.w  BK_PLACE(a0),d0
        bra     .done
.new    add.l   d3,FL_LOADS(a6)
.place  move.w  FL_MOST+2(a6),d7
        cmp.w   d7,d3
        bhi     .too_large
.lap    sf      d5
        move.w  FL_CURSOR(a6),d0
        lea     (a4,d0.w),a0
.from   move.w  BK_END(a0),d6           ; behind this one?
        add.w   d3,d6
        cmp.w   d7,d6
        bhi.s   .round
        move.w  BK_NEXT(a0),d0
.next   beq.s   .take
        lea     (a4,d0.w),a1
        cmp.w   BK_FROM(a1),d6
        bls.s   .take
        move.w  FL_STAMP(a6),d1
        sub.w   BK_STAMP(a1),d1
        cmp.w   FL_AGE(a6),d1
        blo.s   .used
        move.w  BK_NEXT(a1),d0
        bra.s   .next
.used   move.l  a1,a0
        bra.s   .from
.round  tst.b   d5
        bne.s   .no_place
        st      d5
        move.l  a4,a0
        bra.s   .from
.no_place
        subq.w  #1,FL_AGE(a6)           ; at 0 there is always one
        bra.s   .lap
.take   move.w  BK_NEXT(a0),d1          ; a0 = the one before it, d0 = the one behind it, or 0
        bsr     fl_blocks_free
        move.w  d0,BK_NEXT(a0)
        move.w  FL_FREE(a6),d1
        beq.s   .none_free
        lea     (a4,d1.w),a1
        move.w  BK_NEXT(a1),FL_FREE(a6)
        move.w  d0,BK_NEXT(a1)
        move.w  d1,BK_NEXT(a0)
        move.w  d1,FL_CURSOR(a6)
        move.w  d1,KP_BLOCK(a3)
        move.l  a3,BK_KEPT(a1)
        move.w  FL_STAMP(a6),BK_STAMP(a1)
        move.w  d6,BK_END(a1)
        move.w  FL_TOP+2(a6),d4
        sub.w   d6,d4
        move.w  d4,BK_PLACE(a1)
        sub.w   d3,d6
        move.w  d6,BK_FROM(a1)
        bsr.s   fl_load_mesh
        moveq   #0,d0
        move.w  d4,d0
.done   movem.l (sp)+,d3-d7/a3-a4
        rts
.none_free
        bsr     fl_blocks_forget
        bra     .place
.too_large                              ; larger than all that the last picture had: once more, with room for any
        st      FL_TOO_LARGE(a6)
        lea     fl_again,a0
        moveq   #FC_LOAD_X,d0
        moveq   #FD_OVERFLOW,d1
        moveq   #1,d2
        bsr     fl_load
        moveq   #0,d0
        bra.s   .done
; what the DSP's answer is like if it had not enough memory
fl_again:
        dc.l    $800000

; a4 = fl_blocks, d1.w = a block: from it to the one before d0.w, or to the last if that is
; 0: they are free, and the DSP has not got their meshes.  a1, d1, d2 are used.
fl_blocks_free:
        move.l  a2,-(sp)
.block  cmp.w   d0,d1
        beq.s   .done
        lea     (a4,d1.w),a1
        move.l  BK_KEPT(a1),a2
        clr.w   KP_BLOCK(a2)
        move.w  BK_NEXT(a1),d2
        move.w  FL_FREE(a6),BK_NEXT(a1)
        move.w  d1,FL_FREE(a6)
        move.w  d2,d1
        bra.s   .block
.done   move.l  (sp)+,a2
        rts

; a3 = a mesh as in fl_kept, d4.w = to: its words for the DSP.
fl_load_mesh:
        movem.l d3-d7/a2-a4,-(sp)
        lea     FL_SEGMENTS(a6),a4
        move.w  KP_LENGTH(a3),d5
        move.w  KP_FIRST(a3),d0
        move.w  KP_POINTS(a3),d1
        move.w  d0,(a4)
        move.w  d1,2(a4)
        add.w   d1,d0
        neg.w   d0
        add.w   d5,d0
        move.w  d0,4(a4)
        move.l  KP_DATA(a3),a3
        moveq   #0,d6
        move.w  d4,d6
.chunk  move.w  d5,d3
        beq     .none
        cmp.w   #(FL_CHUNK-4)/2,d3
        bls.s   .last
        move.w  #(FL_CHUNK-4)/2,d3
.last   sub.w   d3,d5
        bsr     fl_load_l
        tst.b   dsp_on
        beq     .none
        lea     HOST_STATUS.w,a1
        lea     HOST_LONG.w,a2
        ifd     GAME
        move.l  snd_list_at,d0
        beq.s   .segment
        move.l  d0,a2
        sub.l   a1,a1                   ; to the list
        endc
.segment
        move.w  (a4),d7
        cmp.w   d3,d7
        bls.s   .all
        move.w  d3,d7
.all    sub.w   d7,(a4)
        sub.w   d7,d3
        lea     FL_SEGMENTS+2(a6),a0
        cmp.l   a0,a4
        ifd     GAME
        beq     .points
        move.l  a1,d0
        beq     .list_next
        else
        beq.s   .points
        endc
        bra.s   .next_pair
.pair   move.l  (a3)+,d0
        bpl.s   .x
        add.l   d6,d0
.x      move.l  (a3)+,d1
        bpl.s   .y
        add.l   d6,d1
.y      btst    #2,(a1)                 ; there is room for two
        beq.s   .y
        move.l  d0,(a2)
        move.l  d1,(a2)
.next_pair
        dbra    d7,.pair
.sent   tst.w   (a4)
        bne.s   .chunk
        addq.l  #2,a4
        tst.w   d3
        bne.s   .segment
        bra.s   .chunk
        ifd     GAME
.list_pair
        move.l  (a3)+,d0
        bpl.s   .list_x
        add.l   d6,d0
.list_x move.l  d0,(a2)+
        move.l  (a3)+,d1
        bpl.s   .list_y
        add.l   d6,d1
.list_y move.l  d1,(a2)+
.list_next
        dbra    d7,.list_pair
.list_sent
        move.l  a2,snd_list_at
        bra     .sent
.list_point
        move.l  (a3)+,(a2)+
        move.l  (a3)+,(a2)+
.list_points
        dbra    d7,.list_point
        bra.s   .list_sent
        endc
.points
        ifd     GAME
        move.l  a1,d0
        beq.s   .list_points
        endc
        moveq   #3,d0
        and.w   d7,d0
        lsr.w   #2,d7
        bra.s   .next_one
.one    btst    #2,(a1)
        beq.s   .one
        move.l  (a3)+,(a2)
        move.l  (a3)+,(a2)
.next_one
        dbra    d0,.one
        bra.s   .next_four
.four   btst    #2,(a1)
        beq.s   .four
        move.l  (a3)+,(a2)
        move.l  (a3)+,(a2)
.second btst    #2,(a1)
        beq.s   .second
        move.l  (a3)+,(a2)
        move.l  (a3)+,(a2)
.third  btst    #2,(a1)
        beq.s   .third
        move.l  (a3)+,(a2)
        move.l  (a3)+,(a2)
.fourth btst    #2,(a1)
        beq.s   .fourth
        move.l  (a3)+,(a2)
        move.l  (a3)+,(a2)
.next_four
        dbra    d7,.four
        bra.s   .sent
.none   movem.l (sp)+,d3-d7/a2-a4
        rts

; d3.w = so many L words follow, to d4.w, which is then behind them.
fl_load_l:
        lea     FL_SEND(a6),a0
        moveq   #FC_LOAD_L,d0
        move.l  d0,(a0)+
        moveq   #0,d0
        move.w  d3,d0
        move.l  d0,(a0)+
        move.w  d4,d0
        move.l  d0,(a0)+
        add.w   d3,d4
        moveq   #3,d0
        add.w   d3,d0
        add.w   d3,d0
        bsr     fl_room
        lea     FL_SEND(a6),a0
        moveq   #3,d0
        bra     fl_put

; DOS: 0x5A2A8, 0x5A458, 0x5A608, 0x5A7F4, 0x1D61B; record: flight.md#box
; a3 = a mesh as in fl_kept: d0.w = 0 if its box is not in the view.  The DSP asks the same
; when it is told to draw one; this is for those that it has not got.
; \1 = a row of the axes, \2 = 0 for its most, 4 for its least: d0.l
        macro   REACH_ONE
        move.w  \1(a6),d1
        bmi.s   .down\@
        muls.w  \2(a0),d1
        bra.s   .add\@
.down\@ muls.w  \3(a0),d1
.add\@  add.l   d1,d0
        endm
        macro   REACH
        moveq   #0,d0
        REACH_ONE \1,4-\2,\2
        REACH_ONE \1+2,8+4-\2,8+\2
        REACH_ONE \1+4,16+4-\2,16+\2
        asr.l   d2,d0
        endm
fl_box_seen:
        move.l  KP_DATA(a3),a0
        lea     4*8+2(a0),a0            ; M_BOX: the least, the most of each axis
        move.l  d3,-(sp)
        moveq   #16,d2
        cmp.w   #$5000,FL_SURFACEOF(a6)
        blo.s   .near
        moveq   #14,d2
.near   REACH   FL_MZ,0
        add.l   FL_P+8(a6),d0
        bmi     .not
        move.l  d0,d3                   ; the farthest
        REACH   FL_MX,0
        add.l   FL_P(a6),d0
        bpl.s   .right
        neg.l   d0                      ; all of it is left of the view
        cmp.l   d3,d0
        bge     .not
        bra.s   .across
.right  REACH   FL_MX,4
        add.l   FL_P(a6),d0
        cmp.l   d3,d0
        bge     .not
.across REACH   FL_MY,0
        add.l   FL_P+4(a6),d0
        bpl.s   .below
        neg.l   d0
        cmp.l   d3,d0
        bge.s   .not
        bra.s   .in
.below  REACH   FL_MY,4
        add.l   FL_P+4(a6),d0
        cmp.l   d3,d0
        bge.s   .not
.in     move.l  (sp)+,d3
        moveq   #1,d0
        rts
.not    move.l  (sp)+,d3
        moveq   #0,d0
        rts

; a3 = a mesh as in fl_kept, in the view: FL_EXTENT = the line above all of it, the one
; below it, from the corners of its box; all lines if it is near.  Target artefact.
fl_extent:
        movem.l d3-d6,-(sp)
        move.l  KP_DATA(a3),a0
        lea     4*8+2(a0),a0
        moveq   #16,d2
        cmp.w   #$5000,FL_SURFACEOF(a6)
        blo.s   .near
        moveq   #14,d2
.near   REACH   FL_MZ,4
        add.l   FL_P+8(a6),d0
        cmp.l   #2048,d0                ; what is rounded matters there
        blt     .done
        move.l  d0,d3
        REACH   FL_MZ,0
        add.l   FL_P+8(a6),d0
        move.l  d0,d4
        REACH   FL_MY,0
        add.l   FL_P+4(a6),d0
        move.l  d0,d5
        REACH   FL_MY,4
        add.l   FL_P+4(a6),d0
        move.l  d3,d1
        tst.l   d0
        bmi.s   .top
        move.l  d4,d1
.top    bsr     fl_project_y
        subq.l  #4,d0
        cmp.l   #-$8000,d0
        blt.s   .bottom
        cmp.l   #$7fff,d0
        ble.s   .top_is
        move.w  #$7fff,d0
.top_is move.w  d0,FL_EXTENT(a6)
.bottom move.l  d5,d0
        move.l  d3,d1
        tst.l   d0
        bpl.s   .low
        move.l  d4,d1
.low    bsr     fl_project_y
        addq.l  #4,d0
        cmp.l   #$7fff,d0
        bgt.s   .done
        cmp.l   #-$8000,d0
        bge.s   .low_is
        move.w  #-$8000,d0
.low_is move.w  d0,FL_EXTENT+2(a6)
.done   movem.l (sp)+,d3-d6
        rts

; No mesh is known.  The game calls it when it has loaded others.
fl_forget:
        bsr     fl_unpacked_forget
        clr.w   FL_KEPT_N(a6)
        move.l  #fl_forms,FL_FORMS_AT(a6)
        lea     fl_kept,a0
        move.w  #FL_KEPT_MOST-1,d1
.none   clr.l   (a0)
        lea     KP_SIZE(a0),a0
        dbra    d1,.none
; The DSP has none.
fl_blocks_forget:
        lea     fl_kept+KP_BLOCK,a0
        move.w  #FL_KEPT_MOST-1,d1
.gone   clr.w   (a0)
        lea     KP_SIZE(a0),a0
        dbra    d1,.gone
        clr.w   FL_CURSOR(a6)
        lea     fl_blocks,a0            ; the first one is empty, at the top
        clr.l   BK_NEXT(a0)
        clr.w   BK_END(a0)
        moveq   #BK_SIZE,d0
        move.w  d0,FL_FREE(a6)
        move.w  #FL_BLOCKS_MOST-1,d1
.free   add.w   #BK_SIZE,d0
        lea     BK_SIZE(a0),a0
        move.w  d0,BK_NEXT(a0)
        dbra    d1,.free
        clr.w   BK_NEXT(a0)
        rts

; ------------------------------------------------------------------- the beginning

; The program and its tables, once; and the 68030's own from the original's data.
; Returns 0 if there is no DSP.
flight_open:
        movem.l d3-d5/a2-a6,-(sp)
        lea     dosr-$e8000,a5
        lea     flight_space,a6
        move.l  a6,a0                   ; nothing is known yet
        move.w  #FL_SIZE/2-1,d0
.clear  clr.w   (a0)+
        dbra    d0,.clear
        lea     fl_cover,a0
        move.w  #HEIGHT*WIDTH/32-1,d0
.bare   clr.l   (a0)+
        dbra    d0,.bare
        lea     fl_groups,a0
        move.w  #HEIGHT*LINE_LONGS-1,d0
.no_group
        clr.l   (a0)+
        dbra    d0,.no_group
        lea     fl_back,a0              ; no picture in it: a pixel below $40 is one of a
        moveq   #-1,d1                  ; picture that has not got its colour yet
        move.w  #WIDTH*HEIGHT/16-1,d0
.blank  move.l  d1,(a0)+
        move.l  d1,(a0)+
        move.l  d1,(a0)+
        move.l  d1,(a0)+
        dbra    d0,.blank
        lea     fl_solid,a1             ; a colour in all pixels of a group
        moveq   #0,d0
.solid  move.w  d0,d1
        moveq   #8-1,d2
.plane  lsr.w   #1,d1
        subx.w  d3,d3
        move.w  d3,(a1)+
        dbra    d2,.plane
        addq.w  #1,d0
        cmp.w   #256,d0
        bne.s   .solid
        lea     dosr-$cd200,a0           ; the sine, the arc's tangent and the length
        lea     fl_sines,a1
        move.w  #513-1,d1
        bsr     .words
        lea     dosr-$cd904,a0
        lea     fl_atans,a1
        move.w  #258+257-1,d1
        bsr     .words
        lea     dosr-$de7c4,a0           ; the stars: where a cell is, how bright it is
        lea     fl_star_places,a1
        move.w  #STAR_PLACES-1,d1
.star   moveq   #0,d0
        move.b  -(a0),d0
        mulu.w  #3,d0
        swap    d0
        move.b  -(a0),d0
        swap    d0
        add.w   #FD_ARENA,d0
        move.l  d0,(a1)+
        dbra    d1,.star
        move.b  #DSP_FLIGHT,dsp_has
        lea     flight_program,a0
        lea     flight_program_end,a1
        ifd     GAME
        bsr     dsp_flight              ; translate/rt/falcon/sound.s: the synthesizer stays
        else
        bsr     dsp_start
        moveq   #0,d0                   ; there are no more blocks
        bsr     dsp_send
        endc
        tst.b   dsp_on
        beq     .none
        lea     fl_words,a2             ; a colour: a bit for each plane, and 2^23 / colour
        moveq   #0,d4
.code   move.w  d4,d0
        lsr.w   #5,d0
        moveq   #7,d1
        bsr     .bits                   ; planes 5 to 7
        move.w  d4,d0
        lsr.w   #2,d0
        bsr     .bits                   ; 2 to 4
        move.w  d4,d0
        add.w   d0,d0
        addq.w  #1,d0
        bsr     .bits                   ; that there is a pixel, 0 and 1
        move.l  d4,d0
        beq.s   .least
        move.l  #$7fffff,d0
        cmp.w   #1,d4
        beq.s   .least
        add.l   d4,d0                   ; rounded up
        divu.l  d4,d0
.least  move.l  d0,(a2)+
        addq.w  #1,d4
        cmp.w   #256,d4
        blo.s   .code
        moveq   #$fb>>5,d0              ; no pixel: empty space
        bsr     .bits
        moveq   #($fb>>2)&7,d0
        bsr     .bits
        moveq   #($fb*2)&7,d0
        bsr     .bits
        clr.l   (a2)+
        lea     fl_words,a0
        move.w  #FD_CODES,d1
        move.w  #2*256+2,d2
        bsr     fl_load_pairs
        lea     fl_star_places,a0
        moveq   #FC_LOAD_X,d0
        move.w  #FD_STARS,d1
        move.w  #STAR_PLACES,d2
        bsr     fl_load
        lea     fl_no_edge,a0
        move.w  #FD_NO_EDGE,d1
        moveq   #5,d2
        bsr     fl_load_pairs
        bsr     fl_forget
        moveq   #-1,d0
        move.w  d0,FL_OUTLINE_N(a6)
        lea     fl_ramps_sent,a0        ; no ramp is like this one
        move.w  #1280/4-1,d1
.unlike move.l  d0,(a0)+
        dbra    d1,.unlike
.none   moveq   #0,d0
        move.b  dsp_on,d0
        movem.l (sp)+,d3-d5/a2-a6
        rts
.words  move.w  -(a0),d0
        move.w  d0,(a1)+
        dbra    d1,.words
        rts
.bits   moveq   #7,d1                   ; three bits, one for each byte
        and.w   d0,d1
        moveq   #0,d0
        lsr.w   #1,d1
        bcc.s   .second
        moveq   #1,d0
.second lsr.w   #1,d1
        bcc.s   .third
        or.w    #$100,d0
.third  lsr.w   #1,d1
        bcc.s   .all
        bset    #16,d0
.all    move.l  d0,(a2)+
        rts

; The beginning of a picture, after `fl_window`: what is not as in the last one, how much memory there is.
fl_begin:
        bsr     fl_stars_ask
        bsr     fl_ramps
        move.w  FL_NAME(a6),FL_NAMES_WAS(a6)
        move.w  #1,FL_NAME(a6)
        move.w  FL_LARGEST(a6),FL_SLOT(a6)
        clr.w   FL_LARGEST(a6)
        sf      FL_TOO_LARGE(a6)
        move.l  #fl_list,FL_LIST_AT(a6)
        clr.l   FL_W(a6)
        clr.l   FL_W+4(a6)
        moveq   #-1,d0
        move.w  d0,FL_MARKED_SENT(a6)
        move.w  d0,FL_LAMPS_SENT(a6)
        clr.w   FL_SET_SENT(a6)
        st      FL_NEW(a6)
        clr.w   FL_WAY+WY_KNOWN(a6)
        bsr     fl_room_for             ; more than one part?
        move.l  FL_NEED(a6),d0
        add.l   #64-1,d0
        add.l   d1,d0
        divu.w  d1,d0
        bne.s   .parts
        moveq   #1,d0
.parts  move.w  d0,FL_PARTS(a6)
        clr.w   FL_PART(a6)
        clr.l   FL_HITS(a6)
        clr.l   FL_LOADS(a6)
        bsr.s   fl_memory
        bra     fl_part

; d1.l = the most that a part of a picture can have: all but room for the largest mesh.  Target artefact.
fl_room_for:
        moveq   #0,d1
        move.w  FL_SLOT(a6),d1
        neg.l   d1
        add.l   FL_TOP(a6),d1
        sub.l   #FD_ARENA-FD_SECOND,d1
        rts

; Room for the meshes: what FL_NEED, or the stars of the next picture, leave of the rest.
; Those that stand below it go.
fl_memory:
        move.l  FL_NEED(a6),d1
        add.l   #FD_SPARE-FD_SECOND,d1
        cmp.l   #STARS_MOST,d1
        bge.s   .enough
        move.l  #STARS_MOST,d1
.enough move.l  FL_TOP(a6),d0
        sub.l   #FD_ARENA,d0
        sub.l   d1,d0
        moveq   #0,d1
        move.w  FL_SLOT(a6),d1
        cmp.w   #1,FL_PARTS(a6)
        bne.s   .least
        move.l  FL_TOP(a6),d2
        sub.l   #FD_ARENA+FD_MANY-FD_SECOND,d2
        cmp.l   FL_NEED(a6),d2          ; it fits beside more of them
        blt.s   .least
        move.w  #FD_MANY,d1
.least  cmp.l   d1,d0
        bge.s   .some
        move.l  d1,d0
.some   move.l  d0,FL_MOST(a6)
        move.l  a4,-(sp)
        lea     fl_blocks,a4
        move.l  a4,a0
.block  move.w  BK_NEXT(a0),d1
        beq.s   .stay
        lea     (a4,d1.w),a1
        cmp.w   BK_END(a1),d0
        blo.s   .below
        move.l  a1,a0
        bra.s   .block
.below  clr.w   BK_NEXT(a0)
        clr.w   FL_CURSOR(a6)
        moveq   #0,d0
        bsr     fl_blocks_free
.stay   move.l  (sp)+,a4
        rts

; FL_PART of FL_PARTS: its lines, and the DSP begins with it.
fl_part:
        tst.w   FL_PART(a6)
        bne.s   .places
        sf      FL_FEWER_ON(a6)
        moveq   #0,d0
        cmp.w   #1,FL_PARTS(a6)
        beq.s   .one
        moveq   #16,d0
        add.w   FL_NAMES_WAS(a6),d0
        cmp.w   #192,d0
        bls.s   .one
        move.w  #192,d0
.one    move.w  d0,FL_STATES(a6)
        add.w   d0,d0
        neg.w   d0
        add.w   FL_TOP+2(a6),d0
        sub.w   FL_MOST+2(a6),d0
        move.w  d0,FL_STATE_AT(a6)
.places moveq   #0,d1
        move.w  FL_PARTS(a6),d1
        move.w  FL_PART(a6),d0
        mulu.w  FL_HEIGHT(a6),d0
        divu.w  d1,d0
        move.w  d0,FL_FIRST(a6)
        move.w  FL_PART(a6),d0
        addq.w  #1,d0
        mulu.w  FL_HEIGHT(a6),d0
        divu.w  d1,d0
        move.w  d0,FL_END(a6)
        addq.w  #1,FL_STAMP(a6)
        move.w  #2,FL_AGE(a6)
        lea     FL_SEND(a6),a0
        moveq   #FC_PICTURE,d0
        move.l  d0,(a0)+
        moveq   #0,d0
        move.w  FL_STATE_AT(a6),d0
        move.l  d0,(a0)+
        moveq   #0,d0
        move.w  FL_FIRST(a6),d0
        move.l  d0,(a0)+
        moveq   #4,d0
        bsr     fl_room
        lea     FL_SEND(a6),a0
        moveq   #3,d0
        bsr     fl_put
        lea     FL_SEND(a6),a0
        moveq   #0,d0
        move.w  FL_END(a6),d0
        move.l  d0,(a0)
        moveq   #1,d0
        bra     fl_put

; DOS: [C191C] ff., [C1C50]; record: flight.md#colours
; The ramps, if the game has changed them.
fl_ramps:
        moveq   #0,d0
        bsr     fl_colour_set
        lea     dosr-$c191c+128-1280,a0 ; kept as it lies there, backwards
        lea     fl_ramps_sent,a1
        move.w  #1280/4-1,d1
.same   cmpm.l  (a0)+,(a1)+
        dbne    d1,.same
        bne.s   .new
        rts
.new    movem.l d3/a2,-(sp)
        lea     dosr-$c191c+128,a0
        lea     fl_ramps_sent+1280,a1
        lea     fl_words,a2
        move.w  #1280-1,d1
.byte   moveq   #0,d0
        move.b  -(a0),d0
        move.b  d0,-(a1)
        move.l  d0,(a2)+
        dbra    d1,.byte
        lea     fl_words,a0
        moveq   #FC_LOAD_X,d0
        move.w  #FD_RAW,d1
        move.w  #1280,d2
        bsr     fl_load
        lea     fl_words,a2             ; the 64 ramps as places in CODES, the last one twice
        lea     dosr-$c191c+16,a0
        move.l  #FD_RAW+128-16,d2
        moveq   #64-1,d3
.ramp   moveq   #16-1,d1
.entry  moveq   #0,d0
        move.b  -(a0),d0
        add.w   d0,d0
        add.w   #FD_CODES,d0
        move.l  d0,(a2)+
        dbra    d1,.entry
        move.l  d0,(a2)+
        move.l  d2,(a2)+                ; and where it is in RAW
        add.w   #16,d2
        dbra    d3,.ramp
        lea     fl_words,a0
        moveq   #FC_LOAD_X,d0
        move.w  #FD_RAMPS,d1
        move.w  #64*18,d2
        bsr     fl_load
        lea     dosr-$c1c50,a0
        lea     fl_words,a2
        moveq   #64-1,d1
.more   moveq   #0,d0
        move.b  -(a0),d0
        move.l  d0,(a2)+
        dbra    d1,.more
        lea     fl_words,a0
        moveq   #FC_LOAD_X,d0
        move.w  #FD_MORE,d1
        moveq   #64,d2
        bsr     fl_load
        movem.l (sp)+,d3/a2
        rts

; \1 = 32 at most: of so many groups at (a0)+ those that are open in part, as bits of the long at (a1)+.
; Changes d0, d1, d3.
        macro   PARTLY
        moveq   #0,d0
        moveq   #\1-1,d1
.group\@ add.l   d0,d0
        move.w  (a0)+,d3
        beq.s   .whole\@
        addq.w  #1,d3
        beq.s   .whole\@
        addq.l  #1,d0
.whole\@ dbra    d1,.group\@
        ifne    32-\1
        moveq   #32-\1,d3
        lsl.l   d3,d0
        endc
        move.l  d0,(a1)+
        endm

; DOS: 0x62A72 for the outline's stretches; record: flight.md#outline
; The window and the cockpit's outline, if it is another one: for the DSP, and as
; `fl_open`, a bit for each pixel that is open, and `fl_half`, a bit for each group
; that is not all open nor covered.
fl_window:
        movem.l d3-d7/a2-a4,-(sp)
        move.l  RG-4-$eac64(a5),d0
        THERE   d0
        move.l  d0,a2
        moveq   #0,d0
        move.w  dosr-2-$cdde6,d0
        sub.l   d0,a2                   ; as the original has it, in front of a2
        move.w  FL_OUTLINE_N(a6),d1
        bmi     .new
        move.l  FL_WIDTH(a6),d0         ; and the height
        cmp.l   FL_WINDOW_WAS(a6),d0
        bne.s   .new
        move.w  FL_CY(a6),d0
        swap    d0
        move.w  FL_ASPECT(a6),d0
        cmp.l   FL_WINDOW_WAS+4(a6),d0
        bne.s   .new
        moveq   #0,d0                   ; it is kept as it lies there, backwards
        move.w  d1,d0
        not.l   d0
        lea     (a2,d0.l),a0
        lea     fl_outline_was,a1
        move.w  d1,d0
        lsr.w   #2,d0
        subq.w  #1,d0
.four   cmpm.l  (a0)+,(a1)+
        dbne    d0,.four
        bne.s   .new
        and.w   #3,d1                   ; the last one to four
.byte   cmpm.b  (a0)+,(a1)+
        dbne    d1,.byte
        beq     .done
.new
        ifd     GAME
        bsr     view_leave              ; it still needs the old one
        endc
        move.l  FL_WIDTH(a6),FL_WINDOW_WAS(a6)
        move.w  FL_CY(a6),d0
        swap    d0
        move.w  FL_ASPECT(a6),d0
        move.l  d0,FL_WINDOW_WAS+4(a6)
        lea     fl_open,a0
        move.w  #HEIGHT*WIDTH/32-1,d0
.shut   clr.l   (a0)+
        dbra    d0,.shut
        lea     fl_words,a4             ; the DSP's: pairs, covered up to and open up to
        lea     fl_rows,a3              ; and where each line begins there
        move.l  a2,-(sp)
        move.l  a2,a1
        lea     fl_open,a2
        moveq   #0,d7
        move.l  a4,d4                   ; the last ones, and where those of this line begin
.line   move.l  a4,d3
        moveq   #-1,d5
        tst.b   -(a1)
        bmi.s   .side
        moveq   #1,d5
        clr.l   (a4)+
.side   moveq   #0,d6                   ; where the stretch ends
.stretch
        move.w  d6,d1
        moveq   #0,d0
        move.b  -(a1),d0
        bne.s   .length
        move.b  -(a1),d0
        bne.s   .long
        move.b  -(a1),d0
        add.w   #$100,d0
.long   add.w   #$ff,d0
.length add.w   d0,d6
        moveq   #0,d2                   ; in 640 x 480 some end one further, on the next line, which
        move.w  d6,d2                   ; paints over it: the original not always
        cmp.w   FL_WIDTH(a6),d2
        bls.s   .inside
        move.w  FL_WIDTH(a6),d2
.inside move.l  d2,(a4)+
        tst.w   d5
        bmi.s   .covered
        bsr     fl_mark_cover
.covered
        neg.w   d5
        cmp.w   FL_WIDTH(a6),d6
        blo.s   .stretch
        move.l  a4,d0
        sub.l   d3,d0                   ; its bytes
        btst    #2,d0
        beq.s   .paired
        clr.l   (a4)+
        addq.l  #4,d0
.paired move.l  d0,d2
        lsr.l   #3,d2
        swap    d2                      ; how many pairs
        move.l  d3,d1
        sub.l   d4,d1
        cmp.l   d0,d1
        bne.s   .other
        move.l  d4,a0                   ; the same as the last ones?
        move.l  d3,a4
        lsr.l   #2,d0
.like   cmpm.l  (a0)+,(a4)+
        bne.s   .unlike
        subq.l  #1,d0
        bne.s   .like
        move.l  d3,a4
        bra.s   .placed
.unlike move.l  d3,a4
        add.l   d1,a4
.other  move.l  d3,d4
.placed move.l  d4,d0
        sub.l   #fl_words,d0
        lsr.l   #3,d0
        ifd     GAME
        or.l    d2,d0
        endc
        move.l  d0,(a3)+
        lea     LINE_MASK(a2),a2
        addq.w  #1,d7
        cmp.w   FL_HEIGHT(a6),d7
        blo     .line
        move.l  (sp)+,a2
        moveq   #-1,d0
        move.w  d0,FL_OUTLINE_N(a6)
        move.l  a2,d0
        sub.l   a1,d0
        cmp.l   #FL_OUTLINE_MOST,d0
        bhi.s   .not_kept
        subq.w  #1,d0
        move.w  d0,FL_OUTLINE_N(a6)
        move.l  a1,a0
        lea     fl_outline_was,a1
.copy   move.b  (a0)+,(a1)+
        dbra    d0,.copy
.not_kept
        lea     fl_open,a0
        lea     fl_half,a1
        move.w  #HEIGHT-1,d2
.half
        ifeq    WIDTH-640
        PARTLY  32
        PARTLY  8
        else
        PARTLY  20
        endc
        dbra    d2,.half
        move.l  a4,d3                   ; now to the DSP: at the end of its memory
        sub.l   #fl_words,d3
        lsr.l   #3,d3
        ifd     GAME
        bsr     fl_pack
        endc
        move.l  #FD_MESHES,d4
        sub.l   d3,d4
        move.l  d4,FL_TOP(a6)
        lea     fl_words,a0
        move.w  d4,d1
        move.w  d3,d2
        bsr     fl_load_pairs
        lea     fl_rows,a0
        move.w  FL_HEIGHT(a6),d1
        subq.w  #1,d1
.row
        ifd     GAME
        cmp.w   2(a0),d7
        bhi.s   .in_x
        move.l  (a0),d0
        sub.w   d7,d0                   ; its pairs are in Y
        bset    #23,d0
        move.l  d0,(a0)
.in_x
        endc
        add.l   d4,(a0)+
        dbra    d1,.row
        lea     fl_rows,a0
        moveq   #FC_LOAD_Y,d0
        move.w  #FD_OUT_ROWS,d1
        move.w  FL_HEIGHT(a6),d2
        bsr     fl_load
        lea     fl_rows,a0
        moveq   #0,d0
        move.w  FL_WIDTH(a6),d0
        move.l  d0,(a0)+
        move.w  FL_HEIGHT(a6),d0
        move.l  d0,(a0)+
        move.w  FL_CX(a6),d0
        move.l  d0,(a0)+
        move.w  FL_CY(a6),d0
        ext.l   d0
        move.l  d0,(a0)+
        moveq   #0,d0
        move.w  FL_ASPECT(a6),d0
        lsl.l   #7,d0
        neg.l   d0
        bne.s   .aspect
        move.l  #$800000,d0             ; - 1
.aspect move.l  d0,(a0)
        lea     fl_rows,a0
        moveq   #FC_LOAD_X,d0
        moveq   #FD_WINDOW,d1
        moveq   #2,d2
        bsr     fl_load
        lea     fl_rows+8,a0
        moveq   #FC_LOAD_X,d0
        moveq   #FD_MIDDLE,d1
        moveq   #3,d2
        bsr     fl_load
        bsr     fl_blocks_forget
.done   movem.l (sp)+,d3-d7/a2-a4
        rts

        ifd     GAME
; The outline for the game's DSP, where there is less room: a pair is one word, covered up to << 12 | open up to.  The
; first half of them is in X, the other one in Y, and all of a line's are in the same.  d3.w = how many at
; fl_words, fl_rows = so many << 16 | the first one's number for each line -> d7.w = how many in X,
; d3.w = L words.  Changes d0-d2/d5-d6/a0-a2
fl_pack:
        lea     fl_rows,a0
        move.w  FL_HEIGHT(a6),d1
        subq.w  #1,d1
        move.w  d3,d2
.end    move.w  (a0)+,d0                ; a line's last one: the first that leaves no more than
        add.w   (a0)+,d0                ; half of all behind it
        move.w  d0,d5
        add.w   d5,d5
        cmp.w   d3,d5
        blo.s   .before
        cmp.w   d2,d0
        bhs.s   .before
        move.w  d0,d2
.before dbra    d1,.end
        move.w  d3,d5                   ; in Y
        sub.w   d2,d5
        move.w  d2,d3                   ; the longer one
        cmp.w   d3,d5
        bls.s   .long
        move.w  d5,d3
.long   lea     fl_words,a0
        move.l  a0,a1
        lea     (a0,d2.w*8),a2
        moveq   #12,d7
        moveq   #0,d6
.pair   moveq   #0,d0
        cmp.w   d2,d6
        bhs.s   .no_x
        move.l  (a0)+,d0
        lsl.l   d7,d0
        or.l    (a0)+,d0
.no_x   moveq   #0,d1
        cmp.w   d5,d6
        bhs.s   .no_y
        move.l  (a2)+,d1
        lsl.l   d7,d1
        or.l    (a2)+,d1
.no_y   move.l  d0,(a1)+                ; it never comes up to what is still to be read
        move.l  d1,(a1)+
        addq.w  #1,d6
        cmp.w   d3,d6
        blo.s   .pair
        move.w  d2,d7
        rts
        endc

; -------------------------------------------------------------- onto the page

; DOS: 0x626C0; record: flight.md#scan
; `scan`: all is sent: the DSP's picture onto the page, then what is behind it.
fl_scan:
        movem.l d3-d4/a2,-(sp)
        bsr     fl_colours_last         ; the ramps are read now
        ifd     GAME
        bsr     snd_listed
        bsr     fl_release
        bsr     fl_stars_take
        endc
        clr.l   FL_USED(a6)
        moveq   #FC_SCAN,d0
        bsr     fl_word
        sf      FL_LATER(a6)
        bsr     fl_parted
        FL_TIME 7
.answer tst.w   FL_ASKED(a6)            ; what it has said to the pings
        beq.s   .asked
        subq.w  #1,FL_ASKED(a6)
        bsr     fl_answer
        bra.s   .answer
.asked  clr.w   FL_SINCE(a6)
        bsr     fl_answer               ; how much memory it took
        FL_TIME 8
        tst.b   dsp_on
        beq     .dead
        btst    #23,d0
        bne.s   .more
        bclr    #22,d0                  ; one of DOS's limits: then every part needs all meshes
        bne.s   .limit
        tst.w   FL_PART(a6)
        bne.s   .limit
        move.w  FL_NAME(a6),d1
        cmp.w   FL_STATES(a6),d1
        bhi.s   .limit
        st      FL_FEWER_ON(a6)
.limit  add.l   d0,FL_USED(a6)
        sub.l   #FD_ARENA,FL_USED(a6)
        bsr     fl_lines
        addq.w  #1,FL_PART(a6)
        move.w  FL_PART(a6),d0
        cmp.w   FL_PARTS(a6),d0
        bhs.s   .whole
        bsr     .again                  ; the next part
        bra.s   .answer
.more   move.w  FL_LARGEST(a6),d0       ; it was not enough.  By now all meshes are known
        cmp.w   FL_SLOT(a6),d0
        bls.s   .slot
        move.w  d0,FL_SLOT(a6)
.slot   move.l  FL_NEED(a6),d0
        bsr     fl_room_for
        tst.b   FL_TOO_LARGE(a6)
        sf      FL_TOO_LARGE(a6)
        bne.s   .retry                  ; it was only a mesh that had no room
        cmp.w   #1,FL_PARTS(a6)
        bne.s   .halves
        move.l  FL_TOP(a6),d2           ; more memory for it, or more parts
        sub.l   #FD_ARENA+FD_MANY-FD_SECOND+64,d2
        cmp.l   d2,d0
        bge.s   .halves
        move.l  d2,FL_NEED(a6)
        bra.s   .retry
.halves addq.w  #1,FL_PARTS(a6)
        add.l   d1,FL_NEED(a6)
.retry  clr.w   FL_PART(a6)
        move.w  FL_NAME(a6),FL_NAMES_WAS(a6)
        clr.l   FL_USED(a6)
        bsr     fl_memory
        bsr     fl_parted
        bsr.s   .again
        bra     .answer
.whole  move.l  FL_USED(a6),FL_NEED(a6)
        FL_TIME 9
        tst.b   FL_LATER(a6)
        beq.s   .merged
        bsr     fl_merge
.merged FL_TIME 10
        bsr     fl_stars_show
.dead   movem.l (sp)+,d3-d4/a2
        rts
.again  bsr     fl_part
        lea     fl_list,a2
.entry  cmp.l   FL_LIST_AT(a6),a2
        bhs.s   .sent
        move.l  a2,a0
        move.l  (a2)+,d0
        bmi.s   .special
        lea     (a2,d0.l*4),a2
        bra.s   .emit
.special
        cmp.l   #FE_FLAT,d0
        beq.s   .flat
        lea     4*4(a2),a2
        bra.s   .emit
.flat   move.l  (a2),d0
        lea     -4(a2,d0.l*4),a2
.emit   bsr     fl_emit
        bra.s   .entry
.sent   moveq   #FC_SCAN,d0
        bra     fl_word

; The colour set that the ramps have while the picture is made, if it is not that of the
; last mesh.
fl_colours_last:
        tst.w   FL_SET_SENT(a6)
        beq.s   .none
        moveq   #0,d0
        bsr     fl_colour_set
        bra     fl_send_set
.none   rts

; What is behind the meshes, the flat pictures and empty space, is done for a line when the
; DSP has given it, while it makes the next one.  If the picture is in parts it may have to
; begin again: then all of the page is cleared before, and the flat pictures come at the end.
fl_parted:
        cmp.w   #1,FL_PARTS(a6)
        beq.s   fl_whole
        tst.b   FL_LATER(a6)
        bne.s   fl_whole
        st      FL_LATER(a6)
        move.l  FL_PAGE(a6),a0
        move.l  FL_DRAWN(a6),a1
; Target artefact: all that has been drawn on the page a0, as its lines at a1 say, to empty space.  Changes d0-d2/a0-a1.
fl_clear_page:
        movem.l d6-d7/a2-a4,-(sp)
        move.l  a0,a4
        move.l  a1,a3
        moveq   #0,d7
.line   move.l  (a3),d0
        clr.l   (a3)+
        ifeq    LINE_LONGS-2
        move.l  (a3),d1
        clr.l   (a3)+
        endc
        bsr     fl_clear
        lea     WIDTH(a4),a4
        addq.w  #1,d7
        cmp.w   FL_HEIGHT(a6),d7
        blo.s   .line
        movem.l (sp)+,d6-d7/a2-a4
fl_whole:
        rts

; d0.l = groups of the line d7.w, the first one bit 31, at a4 on the page: to empty space.
; In 640 x 480 a line has 40: the others are in d1.l.
fl_clear:
        ifeq    LINE_LONGS-2
        movem.l d4-d6,-(sp)
        move.w  d7,d6
        add.w   d6,d6
        move.l  d1,-(sp)
        bsr.s   .half_line
        move.l  (sp)+,d0
        beq.s   .cleared
        addq.w  #1,d6
        lea     32*16(a4),a4
        bsr.s   .half_line
        lea     -32*16(a4),a4
.cleared
        movem.l (sp)+,d4-d6
        rts
.half_line                              ; d6 = which one of the long words
        endc
        tst.l   d0
        beq     .done
        movem.l d4-d6,-(sp)
        moveq   #-1,d4
        moveq   #0,d5
        not.w   d5                      ; $0000ffff: plane 2 is empty
        ifne    LINE_LONGS-2
        move.w  d7,d6
        endc
        lea     fl_half,a0
        move.l  (a0,d6.w*4),d1
        and.l   d0,d1
        beq.s   .whole
        bsr.s   .halves
        eor.l   d1,d0
        beq.s   .next
.whole  move.l  a4,a0
        bfffo   d0{0:32},d1
        lsl.l   d1,d0
        lsl.w   #4,d1
        add.w   d1,a0
.group  add.l   d0,d0
        bcc.s   .none
        move.l  d4,(a0)+
        move.l  d5,(a0)+
        move.l  d4,(a0)+
        move.l  d4,(a0)+
        tst.l   d0
        bne.s   .group
        bra.s   .next
.none   lea     16(a0),a0
        bra.s   .group
.next   movem.l (sp)+,d4-d6
.done   rts
.halves movem.l d0-d2/d6-d7,-(sp)       ; d1 = groups that the cockpit covers in part
        lea     fl_open,a1
        ifeq    LINE_LONGS-2
        lsr.w   #1,d6
        bcc.s   .begin
        lea     32*2(a1),a1
.begin
        endc
        move.w  d6,d0
        mulu.w  #LINE_MASK,d0
        add.l   d0,a1
        move.l  a4,a0
.half   add.l   d1,d1
        bcs.s   .this
        beq.s   .halved
        addq.l  #2,a1
        lea     16(a0),a0
        bra.s   .half
.this   move.w  (a1)+,d2
        or.w    d2,(a0)+
        or.w    d2,(a0)+
        not.w   d2
        and.w   d2,(a0)+
        not.w   d2
        rept    5
        or.w    d2,(a0)+
        endr
        tst.l   d1
        bne.s   .half
.halved movem.l (sp)+,d0-d2/d6-d7
        rts

; The DSP's lines from FL_FIRST to FL_END onto the page; FL_DRAWN is then what they have,
; `fl_taken` which pixels of a group are the DSP's.  What each line and each group needs is together, in less than the 256
; bytes of the 68030's cache; what some of them need is behind it.  a1, a5, a4, d6.l = the line in FL_DRAWN, in fl_half
; and fl_groups, on the page, in `fl_taken`, d7.w = its number, FL_HAS = the groups that it has now.
fl_lines:
        movem.l d3-d7/a2-a5,-(sp)
        move.w  FL_FIRST(a6),d7
        move.w  d7,d0
        mulu.w  #WIDTH,d0
        move.l  FL_PAGE(a6),a4
        add.l   d0,a4
        move.l  FL_DRAWN(a6),a1
        lea     (a1,d7.w*LINE_SIZE),a1
        lea     fl_half,a5
        lea     (a5,d7.w*LINE_SIZE),a5
        move.w  d7,d6
        mulu.w  #LINE_MASK,d6
        add.l   #fl_taken,d6
        lea     HOST_WORD.w,a2
        clr.l   FL_HAS(a6)
        clr.l   FL_HAS+4(a6)
.header moveq   #-1,d1
.poll   btst    #0,HOST_STATUS-HOST_WORD(a2)
        dbne    d1,.poll
        beq     .slow
.there  move.l  HOST_LONG-HOST_WORD(a2),d0
        bne.s   .stretch
        move.l  (a1),d0                 ; the line ends: has it anything, or had it?
        or.l    fl_groups-fl_half(a5),d0
        or.l    FL_HAS(a6),d0
        ifeq    LINE_LONGS-2
        or.l    4(a1),d0
        or.l    fl_groups-fl_half+4(a5),d0
        or.l    FL_HAS+4(a6),d0
        endc
        bne     .something
.next   lea     WIDTH(a4),a4
        addq.l  #LINE_SIZE,a1
        addq.l  #LINE_SIZE,a5
        add.l   #LINE_MASK,d6
        addq.w  #1,d7
        cmp.w   FL_END(a6),d7
        blo.s   .header
.done   movem.l (sp)+,d3-d7/a2-a5
        rts
.stretch
        btst    #23,d0
        bne     .question
        moveq   #0,d5
        move.b  d0,d5                   ; so many groups
        lsr.w   #8,d0                   ; from this one on
        move.l  d6,a3
        lea     (a3,d0.w*2),a3
        move.w  d0,d1
        lsl.w   #4,d1
        lea     (a4,d1.w),a0
        ifeq    LINE_LONGS-2
        cmp.w   #32,d5
        bhi     .long
        endc
        bfset   FL_HAS(a6){d0:d5}
        bftst   (a5){d0:d5}
        bne     .careful                ; the cockpit covers some of them in part
.group  btst    #0,HOST_STATUS-HOST_WORD(a2)    ; the DSP has the words of a group faster than
        beq.s   .group                  ; they can be read here
        move.w  (a2),d0
        beq.s   .same
        move.w  d0,(a3)+
        rept    8
        move.w  (a2),(a0)+
        endr
        subq.w  #1,d5
        bne.s   .group
        bra     .header
; Groups of one colour, as a macro: the DSP's word says how many and which; the cockpit covers nothing of them.
FL_SAME macro
        move.w  (a2),d0
        sub.w   #FD_CODES,d0
        move.w  d0,d4
        lsr.w   #8,d4
        lsr.w   #2,d4
        sub.w   d4,d5
        and.w   #$1fe,d0
        lsl.w   #3,d0
        movem.l (fl_solid,d0.w),d0-d3
.all\@  move.l  d0,(a0)+
        move.l  d1,(a0)+
        move.l  d2,(a0)+
        move.l  d3,(a0)+
        move.w  #-1,(a3)+
        subq.w  #1,d4
        bne.s   .all\@
        tst.w   d5
        endm
.same   FL_SAME
        bne.s   .group
        bra     .header

        ifeq    LINE_LONGS-2
.long   bfset   FL_HAS(a6){d0:32}       ; more than 32: 32 and the rest
        moveq   #32,d1
        move.w  d5,d2
        sub.w   d1,d2
        add.l   d0,d1
        bfset   FL_HAS(a6){d1:d2}
        endc
.careful
        btst    #0,HOST_STATUS-HOST_WORD(a2)
        beq.s   .careful
        move.w  (a2),d0
        beq     .same_here
        move.w  (fl_open-fl_taken)(a3),d3
        move.w  d0,(a3)+
        cmp.w   #-1,d3
        bne.s   .part
        rept    8
        move.w  (a2),(a0)+
        endr
        subq.w  #1,d5
        bne.s   .careful
        bra     .header
.part   move.w  d3,d4
        not.w   d4
        rept    8
        move.w  (a2),d0
        and.w   d3,d0
        move.w  (a0),d1
        and.w   d4,d1
        or.w    d0,d1
        move.w  d1,(a0)+
        endr
        subq.w  #1,d5
        bne     .careful
        bra     .header
.same_here
        FL_SAME
        bne     .careful
        bra     .header

.something
        ifeq    LINE_LONGS-2
        move.l  4(a1),d1                ; what the page has had there and has no more
        move.l  FL_HAS+4(a6),d3
        move.l  d3,4(a1)
        clr.l   FL_HAS+4(a6)
        not.l   d3
        and.l   d3,d1
        endc
        move.l  (a1),d0
        move.l  FL_HAS(a6),d2
        move.l  d2,(a1)
        clr.l   FL_HAS(a6)
        tst.b   FL_LATER(a6)
        bne     .next
        not.l   d2
        and.l   d2,d0
        ifeq    LINE_LONGS-2
        move.l  d0,d2
        or.l    d1,d2
        endc
        beq.s   .clean
        move.l  a1,-(sp)
        bsr     fl_clear
        move.l  (sp)+,a1
.clean  lea     fl_groups-fl_half(a5),a0
        move.l  (a0),d0
        ifeq    LINE_LONGS-2
        move.l  4(a0),d1
        move.l  d0,d2
        or.l    d1,d2
        endc
        beq     .next
        movem.l a1/a5,-(sp)
        move.l  a1,a5
        bsr     fl_merge_line
        movem.l (sp)+,a1/a5
        bra     .next
.slow   bsr     fl_answer_wait
        bne     .there
        bra     .done
.question
        movem.l a1/a5,-(sp)
        lea     dosr-$e8000,a5
        and.l   #$7fffff,d0
        move.l  d0,d3
        bsr     fl_answer
        move.l  d0,d1
        move.l  d3,d0
        bsr     fl_by_plane
        bsr     fl_word
        movem.l (sp)+,a1/a5
        bra     .header

; Whether a word comes at all: Z: it does not.
fl_answer_wait:
        move.l  #$400000,d0
.wait   btst    #0,HOST_STATUS.w
        bne.s   .there
        subq.l  #1,d0
        bne.s   .wait
        sf      dsp_on
        moveq   #0,d0
.there  rts

; The flat pictures where nothing of the DSP's is before them: from the back buffer, as
; `fl_cover` says.  It is empty then.
fl_merge:
        movem.l d7/a4-a5,-(sp)
        moveq   #0,d7
        move.l  FL_DRAWN(a6),a5
        move.l  FL_PAGE(a6),a4
.line   lea     fl_groups,a0
        ifeq    LINE_LONGS-2
        lea     (a0,d7.w*8),a0
        move.l  4(a0),d1
        move.l  (a0),d0
        move.l  d0,d2
        or.l    d1,d2
        else
        lea     (a0,d7.w*4),a0
        move.l  (a0),d0
        endc
        beq.s   .next
        bsr.s   fl_merge_line
.next   lea     WIDTH(a4),a4
        addq.l  #LINE_SIZE,a5
        addq.w  #1,d7
        cmp.w   FL_HEIGHT(a6),d7
        blo.s   .line
        movem.l (sp)+,d7/a4-a5
        rts
; d7.w = a line, d0.l = its groups with flat pictures (in 640 x 480 d1.l = the others), which are at a0;
; a4 = the line on the page, a5 = what it has in FL_DRAWN.
fl_merge_line:
        movem.l d3-d7/a2-a3,-(sp)
        clr.l   (a0)+
        ifeq    LINE_LONGS-2
        clr.l   (a0)
        move.l  d1,-(sp)
        endc
        move.l  d0,d3
        lea     fl_cover,a2
        move.w  d7,d1
        mulu.w  #LINE_MASK,d1
        add.l   d1,a2
        mulu.w  FL_WIDTH(a6),d7
        move.l  FL_BACK(a6),a3
        add.l   d7,a3
        move.l  #$0f0f0f0f,d5
        move.l  #$33333333,d6
        move.l  #$55555555,d7
        ifeq    LINE_LONGS-2
        bsr.s   .group
        move.l  (sp)+,d3
        beq.s   .merged
        lea     32*2(a2),a2
        lea     32*16(a3),a3
        lea     32*16(a4),a4
        addq.l  #4,a5
        bsr.s   .group
        lea     -32*16(a4),a4
        subq.l  #4,a5
.merged movem.l (sp)+,d3-d7/a2-a3
        rts
        endc
.group  bfffo   d3{0:32},d4
        beq     .done
        bfclr   d3{d4:1}
        move.w  (a2,d4.w*2),d0
        clr.w   (a2,d4.w*2)
        lea     (a2,d4.w*2),a0
        and.w   (fl_open-fl_cover)(a0),d0
        beq.s   .group
        moveq   #0,d1
        bfset   (a5){d4:1}
        beq.s   .free
        move.w  (fl_taken-fl_cover)(a0),d1
.free   move.w  d1,d2
        or.w    d0,d2
        move.w  d2,(fl_taken-fl_cover)(a0)
        not.w   d1                      ; those that nothing is before
        and.w   d1,d0
        beq.s   .group
        lsl.w   #4,d4
        lea     (a4,d4.w),a1
        lea     (a3,d4.w),a0
        move.l  d3,-(sp)
        move.w  d0,-(sp)
        movem.l (a0),d0-d3
        PLANAR
        move.w  (sp)+,d4
        cmp.w   #-1,d4
        bne.s   .some
        move.l  d1,(a1)+
        move.l  d3,(a1)+
        move.l  d0,(a1)+
        move.l  d2,(a1)+
        move.l  (sp)+,d3
        bra     .group
.some   move.l  d5,-(sp)
        move.w  d4,d5                   ; the mask, twice
        swap    d4
        move.w  d5,d4
        move.l  d4,d5
        not.l   d5
        and.l   d4,d1
        and.l   d4,d3
        and.l   d4,d0
        and.l   d4,d2
        and.l   d5,(a1)
        or.l    d1,(a1)+
        and.l   d5,(a1)
        or.l    d3,(a1)+
        and.l   d5,(a1)
        or.l    d0,(a1)+
        and.l   d5,(a1)
        or.l    d2,(a1)+
        move.l  (sp)+,d5
        move.l  (sp)+,d3
        bra     .group
.done
        ifne    LINE_LONGS-2
        movem.l (sp)+,d3-d7/a2-a3
        endc
        rts

; DOS: 0x4D9F8; record: flight.md#space
; `stars`, its second half: those that nothing is before.  The original puts the last
; picture's stars out, but not one on the display's first pixel: an empty place of its
; table says 0, as if there were one now.  That star stays until something is before it.
fl_stars_show:
        movem.l d3-d7/a2-a5,-(sp)
        lea     fl_stars,a2
        move.l  FL_DRAWN(a6),a5
        bra     .next
.star   move.l  (a2)+,d1
        move.w  d1,d2
        lsr.w   #8,d2
        lsr.w   #4,d2                   ; the colour
        moveq   #0,d0
        move.w  d1,d0
        and.w   #STAR_X,d0              ; x
        swap    d1
        and.w   #STAR_X>>1,d1           ; y
        moveq   #15,d3
        and.w   d0,d3
        move.w  #$8000,d4
        lsr.w   d3,d4                   ; the pixel
        lsr.w   #4,d0                   ; its group
        move.w  d1,d5
        mulu.w  #LINE_MASK,d5
        lea     fl_open,a0
        add.l   d5,a0
        lea     (a0,d0.w*2),a0
        move.w  (a0),d5
        and.w   d4,d5
        beq     .next
        ifeq    LINE_LONGS-2
        lea     (a5,d1.w*8),a1
        else
        lea     (a5,d1.w*4),a1
        endc
        bfset   (a1){d0:1}
        bne.s   .drawn
        clr.w   (fl_taken-fl_open)(a0)
.drawn  move.w  (fl_taken-fl_open)(a0),d5
        mulu.w  #WIDTH,d1
        lsl.w   #4,d0
        move.l  FL_PAGE(a6),a0
        add.l   d1,a0
        add.w   d0,a0
        and.w   d4,d5
        beq.s   .free
        move.w  (a0),d5                 ; something is there: is its colour below $fb, that
        and.w   1*2(a0),d5              ; of empty space?
        or.w    2*2(a0),d5
        and.w   3*2(a0),d5
        and.w   4*2(a0),d5
        and.w   5*2(a0),d5
        and.w   6*2(a0),d5
        and.w   7*2(a0),d5
        and.w   d4,d5
        beq.s   .next
.free
        or.w    d4,2*2(a0)
        move.w  d4,d5
        not.w   d5
        lsr.w   #1,d2
        bcs.s   .odd
        and.w   d5,(a0)
        bra.s   .second
.odd    or.w    d4,(a0)
.second lsr.w   #1,d2
        bcs.s   .high
        and.w   d5,2(a0)
        bra.s   .next
.high   or.w    d4,2(a0)
.next   cmp.l   FL_STARS_AT(a6),a2
        blo     .star
        clr.w   FL_STUCK(a6)
        tst.w   fl_open
        bpl.s   .done
        tst.l   (a5)
        bpl.s   .done
        tst.w   fl_taken
        bmi.s   .done
        move.l  FL_PAGE(a6),a0
        moveq   #0,d0
        tst.w   4(a0)                   ; $fb has no plane 2
        bpl.s   .done
        moveq   #1,d0
        tst.w   (a0)
        bpl.s   .even
        addq.w  #1,d0
.even   tst.w   2(a0)
        bpl.s   .low
        addq.w  #2,d0
.low    move.w  d0,FL_STUCK(a6)
.done   movem.l (sp)+,d3-d7/a2-a5
        rts
