; A mission's models are loaded: SHIP records as they are in the game's files become what a
; frame needs, big-endian, with addresses for offsets, and each mesh the words that flight.asm
; wants.  Target: MC68030.  Records: flight.md#models, #mesh; for the formats ship.md.
;
; Target artefact: the original works on the files' bytes in each frame.  What it asks about them is in objects.s.
; `model_bad` is set if a model needs what the DSP's program has not.

FIXES_MOST      equ     2048
MESH_WORDS_MOST equ     1024
MESHES_MADE_MOST equ    256

; d0.w bytes of `pool`: where they are in a1, at a multiple of four
pool_take:
        and.l   #$ffff,d0
        move.l  pool_free,a1
        add.l   a1,d0
        addq.l  #3,d0
        and.w   #-4,d0
        cmp.l   #pool_end,d0
        bhi.s   .full
        move.l  d0,pool_free
        rts
.full   st      model_bad
        lea     pool,a1
        rts

; DOS: 0x1AF50 and what follows it for one type; record: flight.md#models
; a0 = a SHIP record behind its first word: the prepared one in d0.
model_make:
        movem.l d3-d7/a2-a6,-(sp)
        move.l  a0,a5                   ; [EB27C]
        clr.w   meshes_n
        moveq   #P_BYTES,d0
        bsr     pool_take
        move.l  a1,a6
        LEL_TO  $c(a5),P_FAR(a6)
        move.b  $1e(a5),d0
        ext.w   d0
        move.w  d0,P_SHIFT(a6)
        moveq   #0,d3
        move.b  $1d(a5),d3
        move.w  d3,P_LEVELS(a6)
        moveq   #0,d4
        move.b  $1c(a5),d4
        move.w  d4,P_PARTS(a6)
        LE_TO   $14(a5),P_14(a6)
        LE_TO   $1a(a5),P_1A(a6)
        move.w  d3,d0
        mulu.w  #6,d0
        lea     $20(a5,d0.w),a4         ; [EB280]: the components
        move.w  d4,d0
        mulu.w  #K_BYTES,d0
        bsr     pool_take
        move.l  a1,P_COMPONENTS(a6)
        move.l  a1,a3
        move.l  a4,a2
        move.w  d4,d5
        bra.s   .next
.component
        bsr     component_make
        lea     64(a2),a2
        lea     K_BYTES(a3),a3
.next   dbra    d5,.component
        move.w  d3,d0
        lsl.w   #3,d0
        bsr     pool_take
        move.l  a1,P_TREES(a6)
        move.l  a1,a3
        lea     $20(a5),a2
        bra.s   .fewer
.level  LEL_TO  2(a2),(a3)+
        LE      (a2),d0
        lea     2(a2,d0.w),a0
        bsr     node_make
        move.l  d0,(a3)+
        addq.l  #6,a2
.fewer  dbra    d3,.level
        move.l  a6,d0
        movem.l (sp)+,d3-d7/a2-a6
        rts

; a0 = a node of a model's tree in the file: the prepared one in d0.  DOS: 0x1B414
node_make:
        movem.l a2-a3,-(sp)
        move.l  a0,a2
        moveq   #N_BYTES,d0
        bsr     pool_take
        move.l  a1,a3
        moveq   #6-1,d1
.word   LE      (a0)+,d0
        move.w  d0,(a1)+
        dbra    d1,.word
        clr.l   N_BEFORE(a3)
        LE      $e(a2),d0
        move.w  d0,N_BEHIND(a3)
        LE      $c(a2),d1
        beq.s   .done
        lea     (a2,d0.w),a0
        move.w  d1,-(sp)
        bsr     node_make
        move.w  (sp)+,d1
        move.l  d0,N_BEHIND(a3)
        lea     (a2,d1.w),a0
        bsr     node_make
        move.l  d0,N_BEFORE(a3)
.done   move.l  a3,d0
        movem.l (sp)+,a2-a3
        rts

; a2 = a component in the file, a3 = where it goes, a5 = the model.  DOS: 0x1AFF0, 0x2759C
component_make:
        movem.l d3-d4/a2-a3,-(sp)
        LE_TO   (a2),K_KIND(a3)
        LE_TO   $34(a2),K_LIKE(a3)
        LEL_TO  $c(a2),K_FAR(a3)
        lea     $10(a2),a0
        lea     K_MIDDLE(a3),a1
        bsr.s   .three
        lea     $36(a2),a0
        bsr.s   .three
        LE      $32(a2),d0
        move.w  d0,(a1)+                ; K_TURNS
        beq.s   .stands
        lea     6(a2,d0.w),a0
        bsr.s   .three                  ; the axis
        lea     -12(a0),a0
        moveq   #0,d3
        move.b  $1e(a5),d3
        ext.w   d3
        subq.w  #1,d3
        moveq   #3-1,d1
.point  LE      (a0)+,d0
        ext.l   d0
        tst.w   d3
        bmi.s   .half
        lsl.l   d3,d0
        bra.s   .scaled
.half   asr.l   #1,d0
.scaled move.l  d0,(a1)+
        dbra    d1,.point
.stands LE      $2c(a2),d0
        lea     (a2,d0.w),a0
        bsr.s   meshes_make
        move.l  d0,K_MESHES(a3)
        movem.l (sp)+,d3-d4/a2-a3
        rts
.three  moveq   #3-1,d1
.word   LE      (a0)+,d0
        move.w  d0,(a1)+
        dbra    d1,.word
        rts

; a0 = a list of a component's meshes in the file, the finest first: up to which distance, where; the
; prepared one in d0.  DOS: 0x1B0A8
meshes_make:
        movem.l d3/a2-a4,-(sp)
        move.l  a0,a2
        moveq   #0,d3
.count  LEL     (a0),d0
        addq.l  #6,a0
        addq.w  #8,d3
        cmp.l   #$7fffffff,d0
        bne.s   .count
        move.w  d3,d0
        bsr     pool_take
        move.l  a1,a3
        move.l  a1,a4
.mesh   LEL_TO  (a2),(a4)+
        LE      4(a2),d0
        lea     (a2,d0.w),a0
        lea     meshes_made,a1          ; it can be in another list already
        move.w  meshes_n,d1
        bra.s   .another
.known  cmp.l   (a1)+,a0
        beq.s   .found
        addq.l  #4,a1
.another
        dbra    d1,.known
        move.l  a0,-(sp)
        moveq   #0,d0
        bsr.s   mesh_make
        move.l  (sp)+,a0
        move.w  meshes_n,d1
        cmp.w   #MESHES_MADE_MOST,d1
        bhs.s   .made
        lea     (meshes_made,d1.w*8),a1
        move.l  a0,(a1)+
        move.l  d0,(a1)
        addq.w  #1,meshes_n
        bra.s   .made
.found  move.l  (a1),d0
.made   move.l  d0,(a4)+
        addq.l  #6,a2
        subq.w  #8,d3
        bne.s   .mesh
        move.l  a3,d0
        movem.l (sp)+,d3/a2-a4
        rts

; Words of a mesh: \1 = how many, they are at the end of `mesh_x` and `mesh_y`: a0 and a1 are there, and d0
; is the address that the DSP has them at.  a4, a5 = the two ends.
        macro   TAKE
        move.l  a4,a0
        move.l  a5,a1
        move.l  a4,d0
        sub.l   #mesh_x,d0
        lsr.l   #2,d0
        move.w  \1,d1
        bsr     mesh_clear
        endm
; \1.l = an address in the mesh to \2, X or Y: it is made for another place later
        macro   FIX_X
        move.l  \1,\2
        move.l  fixes_x_free,a6
        pea     \2
        move.l  (sp)+,d1
        sub.l   #mesh_x,d1
        move.w  d1,(a6)+
        move.l  a6,fixes_x_free
        endm
        macro   FIX_Y
        move.l  \1,\2
        move.l  fixes_y_free,a6
        pea     \2
        move.l  (sp)+,d1
        sub.l   #mesh_y,d1
        move.w  d1,(a6)+
        move.l  a6,fixes_y_free
        endm
; the byte \1 as a vertex or an edge: its address in \2.l
        macro   VERTEX
        moveq   #0,\2
        move.b  \1,\2
        cmp.w   mesh_points,\2
        bhs     mesh_wrong
        lsl.w   #2,\2
        add.w   #D_VERTICES,\2
        endm
        macro   EDGE
        moveq   #0,\2
        move.b  \1,\2
        cmp.w   mesh_edges,\2
        bhs     mesh_wrong
        lsl.w   #2,\2
        add.w   #D_EDGES,\2
        endm

; DOS: 0x1D4F0, 0x1D61B, 0x1EC68 for what does not depend on the view; record: flight.md#mesh, #dsp
; a0 = a mesh in the file, d0 = 1 if its places are to be four times as fine (0x5A050): the prepared one in d0.
mesh_make:
        movem.l d3-d7/a2-a6,-(sp)
        move.l  sp,mesh_stack
        move.l  a0,a3                   ; the file
        move.l  a0,mesh_raw
        move.w  d0,mesh_fine
        lea     mesh_x,a4
        lea     mesh_y,a5
        move.l  #fixes_x,fixes_x_free
        move.l  #fixes_y,fixes_y_free
        moveq   #0,d3
        move.b  2(a3),d3
        beq     mesh_wrong
        cmp.w   #D_VERTICES_MOST,d3
        bhi     mesh_wrong
        move.w  d3,mesh_points
        moveq   #0,d4
        move.b  3(a3),d4
        move.w  d4,mesh_edges
        move.b  (a3),d0
        and.b   #$fe,d0
        cmp.b   #$40,d0
        beq     .strokes
        cmp.b   #$81,(a3)
        beq.s   .known
        cmp.b   #$83,(a3)
        bne     mesh_wrong
.known  tst.w   d4
        beq     mesh_wrong
        cmp.w   #D_EDGES_MOST,d4
        bhi     mesh_wrong
        moveq   #0,d5
        move.b  4(a3),d5                ; faces
        beq     mesh_wrong
        TAKE    #7
        lea     5(a3,d5.w),a2           ; behind their colours: its box, its vertices
        lea     mesh_x+4*4,a0
        lea     mesh_y+4*4,a1
        moveq   #3-1,d2
.box    LE      6(a2),d0
        bsr     .place
        move.l  d0,(a1)+
        LE      (a2)+,d0
        bsr     .place
        move.l  d0,(a0)+
        dbra    d2,.box
        addq.l  #6,a2
        move.w  d3,d0                   ; behind the vertices their normals
        mulu.w  #6,d0
        lea     (a2,d0.w),a1
        bsr     .vertices
        move.l  d3,mesh_x
        FIX_Y   d0,mesh_y
        move.l  d4,mesh_x+1*4
        move.l  d5,mesh_x+2*4
        move.w  d3,d0
        mulu.w  #12,d0
        lea     (a2,d0.l),a2            ; behind the normals: the faces
        move.w  d5,d1
        mulu.w  #D_F_SIZE,d1
        TAKE    d1
        move.l  d0,d7                   ; where they are in the DSP
        move.l  a0,mesh_faces_x
        move.l  a1,mesh_faces_y
        FIX_Y   d7,mesh_y+2*4
        moveq   #0,d6                   ; a face's number
.face   move.w  d6,d0
        mulu.w  #D_F_SIZE*4,d0
        move.l  mesh_faces_x,a0
        add.l   d0,a0
        move.l  mesh_faces_y,a1
        add.l   d0,a1
        moveq   #3-1,d2
        move.l  a0,a6
.normal LE      (a2)+,d0
        ext.l   d0
        lsl.l   #8,d0
        move.l  d0,(a6)+
        dbra    d2,.normal
        LE      (a2)+,d0
        lea     -8(a2,d0.w),a6          ; its flags and corners
        moveq   #0,d0
        move.b  5(a3,d6.w),d0           ; its colour
        moveq   #$3f,d1
        and.w   d0,d1
        add.w   #D_TABLE,d1
        move.l  d1,1*4(a1)
        move.b  (a6)+,d2                ; its flags
        move.w  d6,d1
        lsl.w   #8,d1                   ; its number from bit 8 on
        tst.b   d2
        bpl.s   .front
        bset    #D_B_BACK,d1
.front  btst    #6,d2
        beq.s   .flat
        bset    #D_B_SMOOTH,d1
.flat   tst.b   d0
        bpl.s   .ramp
        bset    #D_B_FLAT,d1
.ramp   cmp.b   #$c2,d2
        bne.s   .signed
        bset    #D_B_SIGNED,d1
.signed moveq   #0,d0
        move.w  d1,d0
        move.l  d0,2*4(a1)
        VERTEX  2(a6),d0
        move.l  d0,3*4(a0)
        and.w   #$3f,d2
        ext.l   d2
        move.l  d2,4*4(a1)
        cmp.w   #2,d2
        blo     mesh_wrong
        move.l  a2,-(sp)
        move.l  a6,-(sp)
        move.l  a1,a2                   ; the face's words for Y
        cmp.w   #2,d2
        beq     .line
        move.w  d2,d1
        addq.w  #2,d1
        TAKE    d1
        FIX_Y   d0,3*4(a2)
        move.l  (sp)+,a6
        subq.w  #1,d2
.corner VERTEX  (a6)+,d0
        move.l  d0,(a0)+
        EDGE    (a6)+,d0
        move.l  d0,(a1)+
        dbra    d2,.corner
        VERTEX  (a6)+,d0                ; the first two again
        move.l  d0,(a0)+
        addq.l  #1,a6
        moveq   #0,d0
        move.b  (a6)+,d0
        cmp.w   mesh_points,d0
        bhs.s   .none
        lsl.w   #2,d0
        add.w   #D_VERTICES,d0
        move.l  d0,(a0)+
.none   bra     .cornered
.line   TAKE    #2
        FIX_Y   d0,3*4(a2)
        move.l  (sp)+,a6
        VERTEX  2(a6),d0
        move.l  d0,(a0)+
        EDGE    4(a6),d0
        move.l  d0,(a1)+
        VERTEX  3(a6),d0
        move.l  d0,(a0)+
        moveq   #0,d0
        LE      (a6),d0                 ; its width
        move.l  d0,(a1)+
        addq.l  #7,a6
.cornered
        move.l  (sp)+,a2
        move.l  a6,mesh_behind          ; the tree is behind the last face's corners
        addq.w  #1,d6
        cmp.w   d5,d6
        blo     .face

        move.l  mesh_behind,a2
        cmp.b   #$83,(a3)
        bne     .paint
        moveq   #0,d0                   ; its first entry
        move.b  (a2),d0
        cmp.w   d5,d0
        bhs     mesh_wrong
        mulu.w  #D_F_SIZE,d0
        add.l   d7,d0
        FIX_X   d0,mesh_x+3*4
        move.w  d5,d6
        subq.w  #1,d6                   ; entries behind this one
.entry  moveq   #0,d0
        move.b  (a2),d0
        cmp.w   d5,d0
        bhs     mesh_wrong
        mulu.w  #D_F_SIZE*4,d0
        move.l  mesh_faces_x,a0
        add.l   d0,a0
        move.l  mesh_faces_y,a1
        add.l   d0,a1
        LE      1(a2),d2
        cmp.w   #3,d2
        bls.s   .far                    ; there is none before it
        tst.w   d6
        beq     mesh_wrong
        moveq   #3,d0
        bsr     .child
        FIX_X   d0,5*4(a0)
.far    tst.w   d2
        ble.s   .joined
        move.w  d2,d0
        bsr     .child
        FIX_Y   d0,5*4(a1)
.joined addq.l  #3,a2
        dbra    d6,.entry

.paint  LE      (a2)+,d6                ; what is painted on its faces
        ble     .made
        subq.w  #1,d6
.mark   move.w  d6,-(sp)
        moveq   #0,d2
        move.b  (a2)+,d2
        cmp.w   d5,d2
        bhs     mesh_wrong
        mulu.w  #D_F_SIZE*4,d2
        LE      (a2)+,d0
        move.l  a2,-(sp)
        lea     -3(a2,d0.w),a2          ; how many shapes, their colours
        moveq   #0,d6
        move.b  (a2)+,d6
        beq     mesh_wrong
        move.w  d6,d1
        add.w   d1,d1
        addq.w  #1,d1
        TAKE    d1
        move.l  a0,-(sp)
        move.l  mesh_faces_y,a0
        add.l   d2,a0
        move.l  3*4(a0),mesh_corners    ; of the face
        FIX_Y   d0,(a0)
        move.l  (sp)+,a0
        clr.l   (a0)+
        move.l  d6,(a1)+
        move.w  d6,d2
        subq.w  #1,d2
.shape  moveq   #0,d1
        move.b  (a2)+,d1
        moveq   #$3f,d0
        and.w   d1,d0
        add.w   #D_TABLE,d0
        move.l  d0,(a0)+
        moveq   #$3f,d0
        and.w   d1,d0
        lsl.w   #4,d0
        add.w   #D_RAW+15,d0
        move.l  d0,(a1)+
        moveq   #0,d0
        move.w  d1,d0
        lsr.w   #6,d0
        move.l  d0,(a0)+
        and.w   #$c0,d1
        move.l  d1,(a1)+
        dbra    d2,.shape
        subq.w  #1,d6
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
        moveq   #0,d4
        cmp.w   #16,d2
        bls.s   .corners
        move.w  d2,d4
        sub.w   #16,d4
        moveq   #2,d2
.corners
        move.w  d2,d1
        addq.w  #1,d1
        add.w   d1,d1
        TAKE    d1
        and.l   #$ffffff,d3
        move.l  d3,(a0)+
        move.l  d2,(a1)+
        move.l  d4,(a0)+
        clr.l   (a1)+
        bra.s   .others
.place_of
        moveq   #0,d0
        move.b  (a2)+,d0
        lsr.w   #1,d0
        add.l   mesh_corners,d0
        FIX_X   d0,(a0)
        addq.l  #4,a0
        bsr     .weight
        move.l  d0,(a1)+
        bsr     .weight
        move.l  d0,(a0)+
        clr.l   (a1)+
.others dbra    d2,.place_of
        dbra    d6,.border
        move.l  (sp)+,a2
        move.w  (sp)+,d6
        dbra    d6,.mark

.made   move.l  a4,d3                   ; both lists and their addresses into `pool`
        sub.l   #mesh_x,d3
        move.l  fixes_x_free,d4
        sub.l   #fixes_x,d4
        move.l  fixes_y_free,d5
        sub.l   #fixes_y,d5
        move.l  #G_BYTES+2*8+2*2,d0
        add.l   d3,d0
        add.l   d3,d0
        add.l   d4,d0
        add.l   d5,d0
        bsr     pool_take
        move.l  a1,a2
        lsr.l   #2,d3
        move.w  d3,(a1)+                ; G_WORDS
        clr.w   (a1)+
        clr.l   (a1)+
        clr.w   (a1)+
        move.b  (a3),(a1)+
        move.b  4(a3),(a1)+
        lea     G_RAW(a2),a1
        move.l  a3,(a1)+
        clr.l   (a1)+
        move.l  a1,G_X(a2)
        moveq   #DX,d0
        move.l  d0,(a1)+
        clr.l   (a1)+
        lea     mesh_x,a0
        bsr.s   .copy
        move.l  a1,G_Y(a2)
        moveq   #DY,d0
        move.l  d0,(a1)+
        clr.l   (a1)+
        lea     mesh_y,a0
        bsr.s   .copy
        move.l  a1,G_FIXES(a2)
        lea     fixes_x,a0
        lsr.w   #1,d4
        move.w  d4,(a1)+
        bra.s   .fix_x
.fixes_x
        move.w  (a0)+,(a1)+
.fix_x  dbra    d4,.fixes_x
        lea     fixes_y,a0
        lsr.w   #1,d5
        move.w  d5,(a1)+
        bra.s   .fix_y
.fixes_y
        move.w  (a0)+,(a1)+
.fix_y  dbra    d5,.fixes_y
        move.l  a2,d0
        bra     mesh_done
.copy   move.w  d3,d1
        subq.w  #1,d1
.long   move.l  (a0)+,(a1)+
        dbra    d1,.long
        rts

; a mesh of lines only: DOS: 0x1D81C; record: flight.md#lines
.strokes
        tst.w   d4
        beq     mesh_wrong
        TAKE    #2
        lea     4(a3),a2
        sub.l   a1,a1
        bsr     .vertices
        move.l  d3,mesh_x
        FIX_Y   d0,mesh_y
        move.l  d4,mesh_x+1*4
        mulu.w  #6,d3
        lea     (a2,d3.w),a2
        move.w  d4,d1
        add.w   d1,d1
        TAKE    d1
        FIX_Y   d0,mesh_y+1*4
        moveq   #0,d5
        subq.w  #1,d4
.stroke VERTEX  2(a2),d0
        move.l  d0,(a0)+
        VERTEX  3(a2),d0
        move.l  d0,(a1)+
        LE      (a2),d5
        move.l  d5,(a0)+
        moveq   #0,d0
        move.b  4(a2),d0
        move.l  d0,(a1)+
        addq.l  #5,a2
        dbra    d4,.stroke
        bra     .made

; a2 = the vertices in the file, a1 = their normals or 0, d3 = how many: their address in d0
.vertices
        move.l  a1,a6
        move.w  d3,d1
        mulu.w  #3,d1
        move.w  d1,d2
        TAKE    d1
        move.l  d0,-(sp)
        move.l  a2,-(sp)
        subq.w  #1,d2
.part   LE      (a2)+,d0
        tst.b   1(a3)
        beq.s   .own
        tst.b   (a3)
        bpl.s   .own
        move.w  d0,d1
        clr.b   d1
        cmp.w   #$7f00,d1               ; as an earlier vertex has it
        bne.s   .own
        and.w   #$fe,d0
        mulu.w  #3*4/2,d0
        neg.l   d0
        move.l  (a0,d0.l),d0
        bra.s   .placed
.own    bsr.s   .place
.placed move.l  d0,(a0)+
        move.l  a6,d0
        beq.s   .plain
        LE      (a6)+,d0
        ext.l   d0
        lsl.l   #8,d0
.plain  move.l  d0,(a1)+
        dbra    d2,.part
        move.l  (sp)+,a2
        move.l  (sp)+,d0
        rts
.place  ext.l   d0
        tst.w   mesh_fine
        beq.s   .coarse
        lsl.l   #2,d0
.coarse rts

; d0.w = bytes from an entry of the tree at a2 to another one, d6 are behind it: its face in d0
.child  move.w  d0,d1
        ext.l   d1
        divu.w  #3,d1
        cmp.w   d6,d1
        bhi     mesh_wrong
        swap    d1
        tst.w   d1
        bne     mesh_wrong
        lea     (a2,d0.w),a6
        moveq   #0,d0
        move.b  (a6),d0
        cmp.w   d5,d0
        bhs     mesh_wrong
        mulu.w  #D_F_SIZE,d0
        add.l   d7,d0
        rts

; how many 32nds of an edge
.weight moveq   #0,d0
        move.b  (a2)+,d0
        cmp.w   #32,d0
        bhs     mesh_wrong
        swap    d0
        lsl.l   #2,d0
        rts

mesh_done:
        movem.l (sp)+,d3-d7/a2-a6
        rts
mesh_wrong:                             ; the DSP cannot have it, and it is not shown
        st      model_bad
        move.l  mesh_stack,sp
        moveq   #0,d0
        bra.s   mesh_done

; d1.w = double words more for the mesh, all 0.  Uses d1.
mesh_clear:
        move.l  a4,-(sp)
        move.w  d1,-(sp)
        and.l   #$ffff,d1
        lsl.l   #2,d1
        add.l   d1,a4
        cmp.l   #mesh_x+MESH_WORDS_MOST*4,a4
        bhi.s   mesh_wrong
        move.w  (sp)+,d1
        move.l  (sp)+,a4
        subq.w  #1,d1
.word   clr.l   (a4)+
        clr.l   (a5)+
        dbra    d1,.word
        rts
