; The Tech Room's ship from the DSP: the 68030's part of ship.asm.
; Target: MC68030 and the Falcon's DSP56001.  Record: tech.md#dsp
;
; `dsp_open` starts the program and gives it its tables, `model_compile` makes of a
; SHIP record what it wants of a model, `dsp_draw` sends the angles of a picture and
; `dsp_show` takes the lines straight onto the page.  What a DSP model looks like is
; in ship.asm; work/ship_dsp.mjs makes the same one for the tests.
;
; Without a DSP, or if a model has more than there is room for, ship.s and scan.s
; draw the ship.
;
; Target artefact, all of it: no DOS counterpart but for the records that are named.

HOST_STATUS     equ     $ffffa202       ; bit 0: there is a word, bit 1: there is room for one
HOST_LONG       equ     $ffffa204       ; 24 bits
HOST_WORD       equ     $ffffa206       ; the lower 16 of them
DSP_WORDS       equ     512             ; that Dsp_ExecBoot loads

; Places in the DSP's memory, as in ship.asm
D_PLACE         equ     $0014           ; X: the ship in the view, its tree
D_TRACKS_AT     equ     $001f           ; X: the end of the model
D_RAW           equ     $0100           ; X: the ramps' bytes from 128 before them on
D_RAMPS         equ     $0600           ; X
D_CODES         equ     $0c00           ; L
D_NO_EDGE       equ     $0fe8           ; L
D_NO_POINT      equ     $0fec
D_VERTICES      equ     $1000           ; four words each
D_EDGES         equ     $1200
D_MODEL         equ     $1b88           ; L
D_MODEL_END     equ     $3ea0-172-3000  ; and room for the points of its edges
D_FLAT          equ     $800000         ; a colour that is no ramp
D_MESH          equ     $800000         ; a node that is a mesh

; What it has room for
D_POINTS_MOST   equ     110             ; of a mesh
D_SIDES_MOST    equ     160
D_FACES_MOST    equ     224             ; of a model
D_MESHES_MOST   equ     50
D_MARKS_MOST    equ     248             ; three for each face with marks, one for each of these
D_DEEPEST       equ     40              ; nodes under nodes; with D_SIDES_MOST its stack

; A word of a model has eight bytes here, X and Y; the offsets of a face
DF_NORMAL       equ     0*8
DF_MARK         equ     0*8+4
DF_COLOUR       equ     1*8+4
DF_FLAGS        equ     2*8+4
DF_VERTEX       equ     3*8
DF_LIST         equ     3*8+4
DF_FACING       equ     4*8
DF_COUNT        equ     4*8+4
DF_NEAR         equ     5*8
DF_FAR          equ     5*8+4
DF_WORDS        equ     6
DF_SIZE         equ     DF_WORDS*8

; ------------------------------------------------------------ the DSP and its tables

; The DSP is ours until the program ends, if there is one and nobody has it.
dsp_open:
        movem.l d3-d5/a2-a4,-(sp)
        ifnd    NO_DSP
        move.l  $5a0.w,d0               ; TOS names the sound hardware in a cookie
        beq     .none
        move.l  d0,a0
.cookie move.l  (a0)+,d0
        beq     .none
        move.l  (a0)+,d1
        cmp.l   #"_SND",d0
        bne.s   .cookie
        btst    #3,d1
        beq     .none
        XBIOS   104,2                   ; Dsp_Lock
        tst.w   d0
        bne     .none
        st      dsp_locked
        XBIOS   117,2                   ; Dsp_FlushSubroutines: they are in our memory
        move.w  #$5449,-(sp)            ; any number of our own
        move.l  #DSP_WORDS,-(sp)
        pea     dsp_program
        XBIOS   110,12                  ; Dsp_ExecBoot
        moveq   #-1,d1
.begins btst    #0,HOST_STATUS.w
        dbne    d1,.begins
        beq     .none
        move.l  HOST_LONG.w,d0
        lsl.l   #8,d0
        cmp.l   #"TIE"<<8,d0            ; its first word
        bne     .none
        st      dsp_on                  ; until it does not answer
        lea     dsp_program+3*DSP_WORDS,a3
.word   move.b  (a3)+,d0                ; the rest: blocks as it takes them
        swap    d0
        move.w  (a3)+,d0
        bsr     dsp_send
        tst.b   dsp_on
        beq     .none
        cmp.l   #dsp_program_end,a3
        blo.s   .word

        lea     mesh_space,a4           ; the ramps' bytes
        lea     ramp_space+128,a0
        move.w  #1280-1,d1
.raw    moveq   #0,d0
        move.b  (a0)+,d0
        move.l  d0,(a4)+
        dbra    d1,.raw
        lea     mesh_space,a0
        moveq   #0,d0
        move.w  #D_RAW,d1
        move.w  #1280,d2
        moveq   #4,d3
        bsr     dsp_block

        lea     mesh_space,a4           ; the ramps as places in CODES
        lea     ramps_long,a0
        move.l  #D_RAW+128-16,d2
        moveq   #64-1,d4
.ramp   moveq   #17-1,d1
.entry  moveq   #0,d0
        move.b  (a0)+,d0
        add.w   d0,d0
        add.w   #D_CODES,d0
        move.l  d0,(a4)+
        dbra    d1,.entry
        lea     32-17(a0),a0
        move.l  d2,(a4)+
        add.w   #16,d2
        dbra    d4,.ramp
        lea     mesh_space,a0
        moveq   #0,d0
        move.w  #D_RAMPS,d1
        move.w  #64*18,d2
        moveq   #4,d3
        bsr     dsp_block

        lea     mesh_space,a4           ; the colours: a byte for each plane, and 2^23 / colour
        moveq   #0,d4
.code   move.w  d4,d0
        lsr.w   #5,d0
        bsr     .bits                   ; planes 5 to 7
        move.l  d0,(a4)+
        move.w  d4,d0
        lsr.w   #2,d0
        bsr     .bits                   ; 2 to 4
        move.l  d0,(a4)+
        move.w  d4,d0
        add.w   d0,d0
        addq.w  #1,d0
        bsr     .bits                   ; that there is a pixel, 0 and 1
        move.l  d0,(a4)+
        move.l  d4,d0
        beq.s   .least
        move.l  #$7fffff,d0
        cmp.w   #1,d4
        beq.s   .least
        add.l   d4,d0                   ; rounded up
        divu.l  d4,d0
.least  move.l  d0,(a4)+
        addq.w  #1,d4
        cmp.w   #256,d4
        blo.s   .code
        clr.l   (a4)+                   ; no pixel
        clr.l   (a4)+
        clr.l   (a4)+
        clr.l   (a4)+
        lea     mesh_space,a0
        move.w  #D_CODES,d1
        move.w  #2*256+2,d2
        bsr     dsp_pairs
        lea     dsp_no_edge,a0
        move.w  #D_NO_EDGE,d1
        moveq   #5,d2
        bsr     dsp_pairs
        endc
.none   movem.l (sp)+,d3-d5/a2-a4
        rts
        ifnd    NO_DSP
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
.all    rts
        endc

; Give it back.
dsp_close:
        tst.b   dsp_locked
        beq.s   .none
        sf      dsp_locked
        XBIOS   105,2                   ; Dsp_Unlock
.none   rts

; d0 = a word for the DSP.  If it does not take it, `dsp_on` is off from then on.
; Keeps everything.
dsp_send:
        move.l  d1,-(sp)
        moveq   #-1,d1
.wait   btst    #1,HOST_STATUS.w
        dbne    d1,.wait
        beq.s   .dead
        move.l  d0,HOST_LONG.w
        move.l  (sp)+,d1
        rts
.dead   sf      dsp_on
        move.l  (sp)+,d1
        rts

; L words: a0 = X, Y ... as longs, d1.w = to, d2.w = how many.
dsp_pairs:
        move.l  d3,-(sp)
        moveq   #8,d3
        moveq   #0,d0
        bsr.s   dsp_block
        addq.l  #4,a0
        moveq   #1,d0
        bsr.s   dsp_block
        move.l  (sp)+,d3
        rts

; a0 = longs, d3.l = from one to the next, d0 = space: 0 X, 1 Y, d1.w = to, d2.w =
; how many.  Keeps a0, d1 and d2.
dsp_block:
        movem.l d1-d2/a0-a2,-(sp)
        exg     d0,d2
        and.l   #$ffff,d0
        bsr.s   dsp_send
        exg     d0,d2
        bsr.s   dsp_send
        moveq   #0,d0
        move.w  d1,d0
        bsr.s   dsp_send
        lea     HOST_STATUS.w,a1
        lea     HOST_LONG.w,a2
        tst.b   dsp_on
        beq.s   .done
        subq.w  #1,d2
.word   moveq   #-1,d1
.wait   btst    #1,(a1)
        dbne    d1,.wait
        beq.s   .dead
        move.l  (a0),(a2)
        add.l   d3,a0
        dbra    d2,.word
.done   movem.l (sp)+,d1-d2/a0-a2
        rts
.dead   sf      dsp_on
        bra.s   .done

; ------------------------------------------------------------------ a model for it

; \1 = an address in mesh_space: its place in the DSP
        macro   IN_DSP
        sub.l   #mesh_space,\1
        lsr.l   #3,\1
        add.l   #D_MODEL,\1
        endm

; The number at \1, four words each from \2 on, to \3
        macro   CORNER
        moveq   #0,d0
        move.b  \1,d0
        lsl.w   #2,d0
        add.w   #\2,d0
        move.l  d0,\3
        endm

; DOS: 0x79FD4, 0x1D61B for what does not depend on the angle; record: tech.md#view
; a0 = the tree of the SHIP record in ship_space, after `ship_compile` has its place:
; the model to the DSP.  Returns 0 if there is no room for it.
model_compile:
        movem.l d3/a2,-(sp)
        move.l  #mesh_space,mesh_free
        sf      ship_bad
        clr.w   model_meshes
        clr.w   model_faces
        clr.w   model_marked
        clr.w   model_marks
        clr.w   model_depth
        bsr     model_node
        tst.b   ship_bad
        bne.s   .bad
        lea     ship_words,a2           ; [EAC58], [EAC54], [EAC5C], its tree
        move.l  ship_place,(a2)
        move.l  ship_place+4,4(a2)
        move.l  ship_place+8,8(a2)
        move.l  d0,12(a2)
        move.l  a2,a0
        moveq   #0,d0
        moveq   #D_PLACE,d1
        moveq   #4,d2
        moveq   #4,d3
        bsr     dsp_block
        move.l  mesh_free,d2
        IN_DSP  d2
        move.l  d2,(a2)
        move.l  a2,a0
        moveq   #0,d0
        moveq   #D_TRACKS_AT,d1
        moveq   #1,d2
        bsr     dsp_block
        move.l  mesh_free,d2
        lea     mesh_space,a0
        sub.l   a0,d2
        lsr.l   #3,d2
        move.w  #D_MODEL,d1
        bsr     dsp_pairs
        moveq   #1,d0
        and.b   dsp_on,d0
        bra.s   .done
.bad    moveq   #0,d0
.done   movem.l (sp)+,d3/a2
        rts

; d1.w words of the model: returns them in a1, and in d1 where they are in the DSP.
model_take:
        move.l  mesh_free,a1
        and.l   #$ffff,d1
        lsl.l   #3,d1
        add.l   a1,d1
        cmp.l   #mesh_space+(D_MODEL_END-D_MODEL)*8,d1
        bhi.s   .full
        move.l  d1,mesh_free
        move.l  a1,d1
        IN_DSP  d1
        rts
.full   st      ship_bad
        lea     mesh_space,a1           ; anywhere: it is not used
        move.l  a1,mesh_free
        moveq   #0,d1
        rts

; a0 = a node as it is in the file; returns its place in d0.
model_node:
        movem.l d3/a2-a3,-(sp)
        addq.w  #1,model_depth
        cmp.w   #D_DEEPEST,model_depth
        bhi     .deep
        move.l  a0,a2
        tst.w   $c(a2)
        beq     .leaf
        moveq   #4,d1
        bsr     model_take
        move.l  a1,a3
        move.w  ship_shift,d3
        moveq   #3-1,d2
.axis   LE      6(a0),d0                ; the plane's place and its normal
        ext.l   d0
        asr.l   d3,d0
        lsl.l   #8,d0
        move.l  d0,4(a1)
        LE      (a0)+,d0
        ext.l   d0
        asr.l   d3,d0
        lsl.l   #7,d0
        move.l  d0,(a1)
        addq.l  #8,a1
        dbra    d2,.axis
        LE      $c(a2),d0
        lea     (a2,d0.w),a0
        bsr     model_node
        move.l  d0,3*8(a3)
        LE      $e(a2),d0
        lea     (a2,d0.w),a0
        bsr     model_node
        move.l  d0,3*8+4(a3)
        move.l  a3,d0
        IN_DSP  d0
        bra.s   .done
.deep   st      ship_bad
        moveq   #0,d0
        bra.s   .done
.leaf   bsr     mesh_find
        bsr.s   model_mesh
.done   subq.w  #1,model_depth
        movem.l (sp)+,d3/a2-a3
        rts

; a0 = a mesh as it is in the file; returns its place in d0.
model_mesh:
        movem.l d3-d7/a2-a6,-(sp)
        move.l  a0,a6
        cmp.b   #$83,(a6)
        bne     .bad
        moveq   #0,d3
        move.b  2(a6),d3                ; vertices
        beq     .bad
        cmp.w   #D_POINTS_MOST,d3
        bhi     .bad
        moveq   #0,d4
        move.b  3(a6),d4                ; edges
        ble     .bad
        moveq   #0,d6
        move.b  4(a6),d6                ; faces
        beq     .bad
        cmp.w   #D_SIDES_MOST,d6
        bhi     .bad
        add.w   d6,model_faces
        cmp.w   #D_FACES_MOST,model_faces
        bhi     .bad
        addq.w  #1,model_meshes
        cmp.w   #D_MESHES_MOST,model_meshes
        bhi     .bad
        lea     5(a6,d6.w),a2           ; behind their colours: its box
        bsr     mesh_reach
        bge     .bad                    ; it may reach behind the eye
        moveq   #4,d1
        bsr     model_take
        move.l  a1,a5
        move.l  d1,d5
        or.l    #D_MESH,d5              ; the answer
        move.l  d3,(a5)
        move.l  d4,1*8(a5)
        clr.l   1*8+4(a5)
        move.l  d6,2*8(a5)
        clr.l   3*8+4(a5)
        mulu.w  #3,d3
        move.w  d3,d1
        bsr     model_take
        move.l  d1,4(a5)
        lea     (a2,d3.w*2),a3          ; behind the vertices their normals
        subq.w  #1,d3
.vertex LE      (a2)+,d0
        tst.b   1(a6)
        beq.s   .own
        move.w  d0,d1
        clr.b   d1
        cmp.w   #$7f00,d1               ; as an earlier vertex has it
        bne.s   .own
        and.w   #$fe,d0
        mulu.w  #3*8/2,d0
        neg.l   d0
        move.l  (a1,d0.l),d0
        bra.s   .placed
.own    ext.l   d0
.placed move.l  d0,(a1)+
        LE      (a3)+,d0
        ext.l   d0
        lsl.l   #8,d0
        move.l  d0,(a1)+
        dbra    d3,.vertex
        move.w  d6,d1                   ; a3: the faces
        mulu.w  #DF_WORDS,d1
        bsr     model_take
        move.l  d1,2*8+4(a5)
        move.l  a1,a4
        lea     5(a6),a0                ; their colours
        move.w  d6,d7
        subq.w  #1,d7
.face   LE      6(a3),d0
        lea     (a3,d0.w),a2            ; its flags and corners
        LE      (a3)+,d0
        ext.l   d0
        lsl.l   #8,d0
        move.l  d0,DF_NORMAL(a4)
        LE      (a3)+,d0
        ext.l   d0
        lsl.l   #8,d0
        move.l  d0,DF_NORMAL+8(a4)
        LE      (a3)+,d0
        ext.l   d0
        lsl.l   #8,d0
        move.l  d0,DF_NORMAL+16(a4)
        addq.l  #2,a3
        clr.l   DF_MARK(a4)
        clr.l   DF_FACING(a4)
        moveq   #-1,d0
        move.l  d0,DF_NEAR(a4)          ; it is not in the tree yet
        moveq   #0,d1
        move.b  (a0)+,d1
        moveq   #$3f,d0
        and.w   d1,d0
        lea     colour_add,a1
        add.b   (a1,d0.w),d1
        moveq   #0,d2
        move.b  (a2)+,d2                ; its flags
        moveq   #$3f,d3
        and.w   d2,d3                   ; corners
        cmp.w   #2,d3
        blo     .bad
        moveq   #0,d4
        tst.b   d2
        bpl.s   .front
        moveq   #1,d4                   ; it has a back
.front  btst    #6,d2
        beq.s   .flat
        addq.w  #2,d4                   ; it is lit by vertices
        tst.b   d1
        bmi.s   .flat
        bsr     model_colour
        bra.s   .coloured
.flat   addq.w  #4,d4
        moveq   #$7f,d0
        and.w   d1,d0
        cmp.w   #64,d0
        bhs     .bad
        lsl.w   #4,d0
        add.w   #D_RAW+128-1,d0
.coloured
        move.l  d0,DF_COLOUR(a4)
        cmp.b   #$c2,d2
        bne.s   .flags
        addq.w  #8,d4
.flags  move.l  d4,DF_FLAGS(a4)
        CORNER  2(a2),D_VERTICES,DF_VERTEX(a4)
        move.l  d3,DF_COUNT(a4)
        move.w  d3,d1
        cmp.w   #2,d3
        beq.s   .list
        addq.w  #2,d1
.list   bsr     model_take
        move.l  d1,DF_LIST(a4)
        cmp.w   #2,d3
        beq.s   .line
        subq.w  #1,d3
.corner CORNER  (a2)+,D_VERTICES,(a1)+
        CORNER  (a2)+,D_EDGES,(a1)+
        dbra    d3,.corner
        CORNER  (a2),D_VERTICES,(a1)+   ; the first two corners again
        clr.l   (a1)+
        CORNER  2(a2),D_VERTICES,(a1)+
        clr.l   (a1)+
        addq.l  #3,a2
        bra.s   .cornered
.line   CORNER  2(a2),D_VERTICES,(a1)+
        CORNER  4(a2),D_EDGES,(a1)+
        CORNER  3(a2),D_VERTICES,(a1)+
        moveq   #0,d0
        LE      (a2),d0                 ; its width
        move.l  d0,(a1)+
        addq.l  #7,a2
.cornered
        lea     DF_SIZE(a4),a4
        dbra    d7,.face

        move.w  d6,d0
        mulu.w  #DF_SIZE,d0
        sub.l   d0,a4                   ; a2: the tree, behind the last face's corners
        move.l  2*8+4(a5),d2
        moveq   #0,d0
        move.b  (a2),d0
        mulu.w  #DF_WORDS,d0
        add.l   d2,d0
        move.l  d0,3*8(a5)
        move.w  d6,d7
        subq.w  #1,d7                   ; entries behind this one
.entry  moveq   #0,d0
        move.b  (a2),d0
        cmp.w   d6,d0
        bhs     .bad
        mulu.w  #DF_SIZE,d0
        lea     DF_NEAR(a4,d0.l),a1
        tst.l   (a1)
        bpl     .bad                    ; it is in the tree twice
        clr.l   (a1)
        clr.l   DF_FAR-DF_NEAR(a1)
        LE      1(a2),d3
        cmp.w   #3,d3
        bls.s   .far                    ; there is none before it
        moveq   #3,d1
        bsr.s   .child
        move.l  d0,(a1)
.far    tst.w   d3
        ble.s   .joined
        move.w  d3,d1
        bsr.s   .child
        move.l  d0,DF_FAR-DF_NEAR(a1)
.joined addq.l  #3,a2
        dbra    d7,.entry
        move.l  a2,a3
        bsr     model_paint
        move.l  d5,d0
        bra.s   .done
.bad    st      ship_bad
        moveq   #0,d0
.done   movem.l (sp)+,d3-d7/a2-a6
        rts
.child  moveq   #0,d0                   ; d1 = bytes from this entry to another one: its face
        move.w  d1,d0
        divu.w  #3,d0
        cmp.w   d7,d0
        bhi.s   .astray
        swap    d0
        tst.w   d0
        bne.s   .astray
        moveq   #0,d0
        move.b  (a2,d1.w),d0
        mulu.w  #DF_WORDS,d0
        add.l   d2,d0
        rts
.astray st      ship_bad
        moveq   #0,d0
        rts

; DOS: 0x1EC68 for what does not depend on the angle; record: flight.md#marks
; a3 = what is painted on the faces of a mesh, a4 = these, d6 = how many.
model_paint:
        movem.l d3-d7/a2-a6,-(sp)
        LE      (a3)+,d5
        beq     .done
        cmp.w   #$80,d5
        bhs     .done
        add.w   d5,model_marked
        cmp.w   #$80,model_marked
        bhs     .bad
        subq.w  #1,d5
.mark   moveq   #0,d0
        move.b  (a3)+,d0
        cmp.w   d6,d0
        bhs     .bad
        mulu.w  #DF_SIZE,d0
        lea     (a4,d0.l),a5
        LE      (a3)+,d0
        lea     -3(a3,d0.w),a2          ; how many shapes, then their colours
        moveq   #0,d4
        move.b  (a2)+,d4
        beq     .bad
        move.w  d4,d0
        addq.w  #3,d0
        add.w   d0,model_marks
        cmp.w   #D_MARKS_MOST,model_marks
        bhi     .bad
        move.w  d4,d1
        add.w   d1,d1
        addq.w  #1,d1
        bsr     model_take
        move.l  d1,DF_MARK(a5)
        clr.l   (a1)+
        move.l  d4,(a1)+
        subq.w  #1,d4
        move.w  d4,d3
.shape  moveq   #0,d1
        move.b  (a2)+,d1
        move.w  d1,d2
        moveq   #$3f,d7
        and.w   d1,d7
        lea     colour_add,a0
        add.b   (a0,d7.w),d1
        bsr     model_colour
        move.l  d0,(a1)+
        lsl.w   #4,d7
        add.w   #D_RAW+128-1,d7
        move.l  d7,(a1)+
        lsr.w   #6,d2
        move.l  d2,(a1)+
        clr.l   (a1)+
        dbra    d3,.shape
.border move.l  #$7fffff,d3             ; how far it can be seen
        cmp.b   #$ff,(a2)
        bne.s   .always
        LEL     1(a2),d0
        addq.l  #5,a2
        cmp.l   d3,d0
        bge.s   .always
        move.l  d0,d3
.always moveq   #0,d2
        move.b  (a2)+,d2                ; corners, or a line's width
        moveq   #0,d7
        cmp.w   #16,d2
        bls.s   .corners
        move.w  d2,d7
        sub.w   #16,d7
        moveq   #2,d2
.corners
        move.w  d2,d1
        addq.w  #1,d1
        add.w   d1,d1
        bsr     model_take
        move.l  d3,(a1)+
        move.l  d2,(a1)+
        move.l  d7,(a1)+
        clr.l   (a1)+
        bra.s   .next
.corner moveq   #0,d0
        move.b  (a2)+,d0
        lsr.w   #1,d0
        add.l   DF_LIST(a5),d0
        move.l  d0,(a1)+
        bsr.s   .weight
        move.l  d0,(a1)+
        bsr.s   .weight
        move.l  d0,(a1)+
        clr.l   (a1)+
.next   dbra    d2,.corner
        dbra    d4,.border
        dbra    d5,.mark
.done   movem.l (sp)+,d3-d7/a2-a6
        rts
.bad    st      ship_bad
        bra.s   .done
.weight moveq   #0,d0                   ; 32nds
        move.b  (a2)+,d0
        cmp.w   #32,d0
        blo.s   .part
        st      ship_bad
.part   swap    d0
        lsl.l   #2,d0
        rts

; d1.w = a byte of the ramps, what a smooth face has for a colour: returns the
; ramp, or where that colour itself is, in d0.
model_colour:
        moveq   #0,d0
        move.w  d1,d0
        cmp.w   #$40,d1
        bhs.s   .flat
        mulu.w  #18,d0
        add.w   #D_RAMPS,d0
        rts
.flat   add.w   d0,d0
        add.l   #D_FLAT+D_CODES,d0
        rts

; --------------------------------------------------------------------- a picture

; DOS: 0x7975C; record: tech.md#view
; d0.w, d1.w = the angles [F6534] and [F6546]: the DSP begins with the picture.
dsp_draw:
        movem.l d3/a2,-(sp)
        bsr     ship_turn
        moveq   #0,d0
        bsr     dsp_send
        lea     in_view,a2              ; the light is behind it
        moveq   #9+3-1,d3
.word   move.w  (a2)+,d0
        ext.l   d0
        lsl.l   #8,d0
        bsr     dsp_send
        dbra    d3,.word
        lea     eye,a2
        moveq   #3-1,d3
.eye    move.w  (a2)+,d0
        ext.l   d0
        lsl.l   #8,d0
        bsr     dsp_send
        dbra    d3,.eye
        movem.l (sp)+,d3/a2
        rts

; The lines of the picture onto a page, over what is behind the ship: as view_show,
; and with the same arguments.  The DSP has the eight words of a group faster than
; they can be read here; whether there is a line and a group is asked every time.
; If there is no answer the ship is gone, and the next one is drawn without the DSP.
        macro   BEHIND                  ; a group of what is behind the ship
        move.l  (a0,d6.l),(a0)+
        move.l  (a0,d6.l),(a0)+
        move.l  (a0,d6.l),(a0)+
        move.l  (a0,d6.l),(a0)+
        st      (a5)+
        endm

dsp_show:
        movem.l d3-d7/a2-a6,-(sp)
        move.l  a5,d6
        sub.l   a4,d6
        lea     (VIEW_TOP*WIDTH+VIEW_LEFT-CHUNKY_X)(a4),a4
        move.l  map_now,a3
        add.w   #VIEW_TOP*WIDTH/16+VIEW_LEFT/16,a3
        lea     HOST_STATUS.w,a1
        lea     HOST_WORD.w,a2
        moveq   #4-1,d0                 ; its first line can take a while
.first  moveq   #-1,d7
.begin  btst    #0,(a1)
        dbne    d7,.begin
        dbne    d0,.first
        move.w  #VIEW_H-1,d5
.line   moveq   #-1,d7
.header btst    #0,(a1)
        dbne    d7,.header
        bne.s   .there
        bsr     .dead
.there  move.w  (a2),d0                 ; 256 * the first group + how many
        move.b  (a6),d2                 ; what was there
        ext.w   d2
        move.b  1(a6),d3
        ext.w   d3
        moveq   #0,d1
        move.b  d0,d1
        beq     .empty
        lsr.w   #8,d0
        move.b  d0,(a6)+
        move.w  d0,d4
        add.w   d1,d4
        subq.w  #1,d4
        move.b  d4,(a6)+
        sub.w   d0,d2
        neg.w   d2                      ; groups that are free before it
        sub.w   d4,d3                   ; and behind it
        lea     (a3,d0.w),a5
        lsl.w   #4,d0
        lea     (a4,d0.w),a0
        tst.w   d2
        ble.s   .group
        sub.w   d2,a5
        move.w  d2,d0
        lsl.w   #4,d0
        sub.w   d0,a0
.before BEHIND
        subq.w  #1,d2
        bne.s   .before
.group  btst    #0,(a1)                 ; from here on it fits into the cache
        dbne    d7,.group
        beq.s   .lost
        move.w  (a2),d4                 ; which pixels are the ship's
        beq.s   .gap
        not.w   d4
        beq.s   .whole
        rept    8
        move.w  (a0,d6.l),d0
        and.w   d4,d0
        or.w    (a2),d0
        move.w  d0,(a0)+
        endr
        st      (a5)+
        subq.w  #1,d1
        bne.s   .group
        bra.s   .after
.whole  rept    8
        move.w  (a2),(a0)+
        endr
        st      (a5)+
        subq.w  #1,d1
        bne.s   .group
        bra.s   .after
.lost   bsr.s   .dead
.gap    BEHIND
        subq.w  #1,d1
        bne     .group
.after  tst.w   d3
        ble.s   .next
.behind BEHIND
        subq.w  #1,d3
        bne.s   .behind
.next   lea     WIDTH(a4),a4
        lea     WIDTH/16(a3),a3
        dbra    d5,.line
        movem.l (sp)+,d3-d7/a2-a6
        rts
.empty  move.w  #$7fff,(a6)+            ; none
        sub.w   d2,d3
        bmi.s   .next
        addq.w  #1,d3
        lea     (a3,d2.w),a5
        lsl.w   #4,d2
        lea     (a4,d2.w),a0
        bra.s   .behind
.dead   sf      dsp_on
        sf      ship_good
        lea     dsp_silent,a1           ; the rest is read from here: nothing
        lea     dsp_silent+2,a2
        rts
