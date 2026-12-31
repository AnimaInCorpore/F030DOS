; The Tech Room's ship: a model of the player's SPECIES files, turned and lit,
; as edges for scan.s.  Target: MC68030.
; Records: tech.md#view, #falcon; flight.md for everything under a mesh.
;
; This and scan.s draw where the DSP is not to be had: ship.asm, dsp.s.  Of a model
; `ship_compile` and what it calls, of a picture `ship_turn` belong to both.
;
; `ship_compile` turns a SHIP record into what a frame needs: big-endian, only
; the meshes that the room shows, and everything worked out that does not
; depend on the angle.  It refuses a model that needs what none of the game's
; 66 does and what is therefore not here: another kind of mesh than 0x83, and
; one that reaches behind the eye (flight.md#near-clip).

VIEW_LEFT       equ     131             ; the room's window: 0x78E70
VIEW_TOP        equ     30
VIEW_W          equ     147             ; [D4C1E]
VIEW_H          equ     170             ; [D4C20]
VIEW_CX         equ     VIEW_W/2
VIEW_CY         equ     VIEW_H/2-30     ; with [EC170]
ASPECT          equ     $e8ba           ; [EB72C]
LAMP            equ     $49e6           ; [D4014] ff.: the light, the same along every axis

EDGES_MOST      equ     128
POINTS_MOST     equ     256
SHIP_MOST       equ     40960           ; bytes of a SHIP record: the largest has 32577
MESHES_MOST     equ     49152           ; and of what it is compiled to
RECORDS_MOST    equ     1024
TRACKS_MOST     equ     10240           ; points of all edges of a picture
SLOTS_MOST      equ     512
SURFACES_MOST   equ     64
MARKS_MOST      equ     128

; A node of the model's tree: a plane, or a component's mesh
N_NORMAL        equ     0
N_PLACE         equ     6
N_FIRST         equ     12              ; seen from its front this one comes first
N_SECOND        equ     16
N_MESH          equ     20              ; 0 for a plane
N_SIZE          equ     24

M_POINTS        equ     0               ; less one
M_EDGES         equ     2               ; less one
M_SIDES         equ     4               ; less one
M_MARKS         equ     6
M_VERTICES      equ     8               ; x, y, z and the normal
M_FACES         equ     12
M_TREE          equ     16              ; as in the file: face, link
M_SIZE          equ     20

F_NORMAL        equ     0
F_COLOUR        equ     6
F_LIST          equ     8               ; corners less one; vertex, edge ...; the first and the second vertex again.  A line: 1; width, two vertices, edge
F_MARK          equ     12              ; what is painted on it, as in the file, or 0
F_VERTEX        equ     16              ; the vertex that `front` takes
F_FACING        equ     20              ; bit 0: from its front, 4: from its back, 2: it is drawn
F_FLAGS         equ     22              ; $80 has a back, $40 is lit by vertices, corners
F_SIZE          equ     32

; A vertex in the view
V_X             equ     0
V_Y             equ     2
V_Z             equ     4
V_SX            equ     8               ; in the picture
V_SY            equ     10
V_SHADE         equ     12              ; -1: not lit yet
V_SHOWN         equ     14              ; whether it has its place in the picture
V_SIZE          equ     16

E_KNOWN         equ     0               ; 1 right of the window, 2 left, 4 above or below, 8 in it, $20 traced
E_RIGHT         equ     2               ; 1 or -1
E_DOWN          equ     4
E_HIGH          equ     6
E_WIDE          equ     8
E_START         equ     12
E_END           equ     16
E_RECORD        equ     20
E_SIZE          equ     32

; An edge for the scan: flight.md#edge-records
R_NEXT          equ     0
R_SECOND        equ     4               ; the other face, or 0; a mark's number
R_X             equ     8               ; 16.16, on this line
R_FIRST         equ     12              ; the face that it borders on; a mark's record
R_SURFACE       equ     16              ; 0: the border of something painted on a face
R_AT            equ     20              ; its light on this line: between two there is an x
R_LIVES         equ     24              ; it has not ended
R_PARTNER       equ     28
R_SIZE          equ     32

; A face of a surface, in the order in which they are drawn
S_LINE          equ     0               ; the line that it is open on
S_COLOUR        equ     2
S_SIZE          equ     4

SF_FACE         equ     0               ; the first open face
SF_EDGE         equ     4               ; and the edge where it began
SF_COUNT        equ     8               ; open faces
SF_END          equ     12              ; behind its last face
SF_BIT          equ     16              ; in the set of the open surfaces
SF_MORE         equ     20              ; in the second half of it
SF_SIZE         equ     32

; What is painted on one face
K_SURFACE       equ     0
K_SLOT          equ     4
K_COLOURS       equ     8               ; from number 1 on: the byte before is number 0
K_LIST          equ     24              ; the open ones, the first on top, then 0
K_SIZE          equ     48

; A product of two vectors that were multiplied into d-registers, 1.15 and held
; away from the sign: flight.md#arithmetic.  The sum is \1; its upper word stays.
        macro   HELD
        add.l   \1,\1
        bvc.s   .in\@
        bmi.s   .more\@
        move.l  #$80020000,\1
        bra.s   .in\@
.more\@ move.l  #$7ffe0000,\1
.in\@
        endm

; DOS: 0x5BBE0, 0x5BBE8, 0x5BC58; record: flight.md#angles
; d0.w = angle; returns 1.15 in d0.w.
cosine: add.w   #$4000,d0
sine:   move.l  d3,-(sp)
        move.w  d0,d2
        move.w  d0,d1
        lsr.w   #6,d1
        and.w   #$1ff,d1
        lea     sines,a0
        lea     (a0,d1.w*2),a0
        move.w  (a0)+,d1
        move.w  (a0),d3
        and.w   #$3f,d0                 ; between two entries
        lsl.w   #8,d0
        lsl.w   #2,d0
        sub.w   d1,d3
        bmi.s   .falls
        mulu.w  d3,d0
        swap    d0
        add.w   d0,d1
        bra.s   .half
.falls  neg.w   d3
        mulu.w  d3,d0
        swap    d0
        sub.w   d0,d1
.half   move.w  d1,d0
        lsr.w   #1,d0
        or.w    #$fffe,d1
        and.w   d1,d0
        tst.w   d2
        bpl.s   .done
        neg.w   d0
.done   move.l  (sp)+,d3
        rts

; DOS: 0x263AC; record: flight.md#rotation
; d0.w, d1.w = the two angles; right, front and up go to a2, which is kept.
heading:
        movem.l d3-d7,-(sp)
        move.w  d0,d7
        move.w  d1,d6
        neg.w   d6
        move.w  d6,d0
        bsr     cosine
        move.w  d0,d3                   ; c1
        move.w  d6,d0
        bsr     sine
        move.w  d0,d4                   ; s1
        move.w  #$c000,d0
        sub.w   d7,d0
        move.w  d0,d7
        bsr     cosine
        move.w  d0,d5                   ; c2
        move.w  d7,d0
        bsr     sine                    ; s2 in d0
        move.w  d3,(a2)
        move.w  d4,2(a2)
        clr.w   4(a2)
        move.w  d4,d1
        neg.w   d1
        muls.w  d5,d1
        add.l   d1,d1
        swap    d1
        move.w  d1,6(a2)
        move.w  d3,d1
        muls.w  d5,d1
        add.l   d1,d1
        swap    d1
        move.w  d1,8(a2)
        move.w  d0,10(a2)
        muls.w  d0,d4
        add.l   d4,d4
        swap    d4
        neg.w   d4
        move.w  d4,12(a2)
        neg.w   d3
        muls.w  d0,d3
        add.l   d3,d3
        swap    d3
        neg.w   d3
        move.w  d3,14(a2)
        neg.w   d5
        move.w  d5,16(a2)
        movem.l (sp)+,d3-d7
        rts

; DOS: inline everywhere; record: flight.md#arithmetic
; a0, a1 = two vectors of words; returns their product in d0.w.
dot:    move.w  (a0)+,d0
        muls.w  (a1)+,d0
        move.w  (a0)+,d1
        muls.w  (a1)+,d1
        add.l   d1,d0
        move.w  (a0)+,d1
        muls.w  (a1)+,d1
        add.l   d1,d0
        HELD    d0
        swap    d0
        rts

; ------------------------------------------------------------- a model is loaded

; Target artefact: the tables of the renderer out of the player's Z_TIE__.EXE.
; Returns 0 if it is not there or another one.
        macro   FROM_EXE                ; link address, bytes, to
        move.l  #$e8800+\1-$c0000,d0
        move.l  #\2,d1
        lea     \3,a0
        bsr     .read
        endm

tables_load:
        movem.l d3-d5/a2-a3,-(sp)
        clr.w   -(sp)
        pea     exe_name
        GEMDOS  $3d,8                   ; Fopen
        move.l  d0,d5
        bmi     .none
        moveq   #0,d4                   ; what is missing
        move.w  #2,-(sp)
        move.w  d5,-(sp)
        clr.l   -(sp)
        GEMDOS  $42,10                  ; Fseek: its size
        sub.l   #1031495,d0
        or.l    d0,d4
        FROM_EXE $cd200,2*513,sines
        FROM_EXE $c1c50,64,colour_add
        FROM_EXE $c181c,2560,ramp_space ; 0xC191C with what is around it
        FROM_EXE $d0e1e,$2d0,ramps      ; 0x7A438: the room's own in their place
        move.w  d5,-(sp)
        GEMDOS  $3e,4                   ; Fclose
        tst.l   d4
        bne     .none
        lea     sines,a0
        move.w  #513-1,d1
.sine   move.w  (a0),d0
        rol.w   #8,d0
        move.w  d0,(a0)+
        dbra    d1,.sine
        lea     ramps-16,a0             ; 0x64088: a seventeenth entry is the sixteenth
        lea     ramps_long,a1
        moveq   #64-1,d1
.ramp   move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.b  -1(a0),(a1)
        lea     16(a1),a1
        dbra    d1,.ramp
        lea     view_axes+18,a2         ; 0x26140 with 0x4000, 0: the camera stands still
        move.w  #$4000,d0
        moveq   #0,d1
        bsr     heading
        lea     view_axes,a0
        move.l  (a2)+,(a0)+
        move.w  (a2)+,(a0)+             ; right; then down and forward
        move.w  6(a2),(a0)+
        move.w  8(a2),(a0)+
        move.w  10(a2),(a0)+
        move.w  (a2),(a0)+
        move.w  2(a2),(a0)+
        move.w  4(a2),(a0)+
        lea     view_axes+6,a0
        moveq   #6-1,d0
.turn   neg.w   (a0)+
        dbra    d0,.turn
        moveq   #1,d0
        bra.s   .done
.none   moveq   #0,d0
.done   movem.l (sp)+,d3-d5/a2-a3
        rts
.read   move.l  a0,a3                   ; d0 = place in the file, d1 = bytes, a0 = to
        move.l  d1,d3
        clr.w   -(sp)
        move.w  d5,-(sp)
        move.l  d0,-(sp)
        GEMDOS  $42,10
        move.l  a3,-(sp)
        move.l  d3,-(sp)
        move.w  d5,-(sp)
        GEMDOS  $3f,12                  ; Fread
        sub.l   d3,d0
        or.l    d0,d4
        rts

; DOS: 0x79560, 0x79DEC, 0x1B0A8; record: tech.md#view
; The SHIP record in ship_space, after its length, as the room needs it: where
; it stands, the eye, its tree and meshes.  Returns 1 if the DSP has it, -1 if it is
; here, 0 if it is not supported.
ship_compile:
        movem.l d3-d7/a2-a6,-(sp)
        clr.l   ship_root
        lea     ship_space+2,a5         ; [EB27C]
        moveq   #0,d0                   ; as far away as it is large
        move.b  $a+1(a5),d0
        lsl.w   #8,d0
        move.b  $a(a5),d0
        lsl.l   #8,d0
        divu.l  #200,d0
        move.l  d0,d3                   ; [EAC44]
        lea     view_axes,a0
        lea     ship_place,a1
        moveq   #3-1,d2
.axis   move.w  2(a0),d1
        ext.l   d1
        move.l  d3,d0
        muls.l  d1,d5:d0                ; 0x59D20: 1.15
        moveq   #15,d1
        lsr.l   d1,d0
        moveq   #17,d1
        lsl.l   d1,d5
        or.l    d5,d0
        move.l  d0,(a1)+
        addq.l  #6,a0
        dbra    d2,.axis
        move.l  -(a1),ship_far
        move.l  #-$800,d0               ; the eye in the model: 0x79DEC
        sub.l   d3,d0
        add.l   d0,d0
        move.l  d0,d1
        swap    d1
        ext.l   d1
        bpl.s   .far
        neg.w   d1
.far    add.w   d1,d1
        moveq   #-1,d2
.halve  asr.l   #1,d0
        addq.w  #1,d2
        lsr.w   #1,d1
        bne.s   .halve
        move.w  d0,eye_y
        moveq   #0,d0
        move.b  $1e(a5),d0
        sub.w   d0,d2
        and.w   #31,d2
        move.w  d2,ship_shift
        moveq   #0,d0
        move.b  $1d(a5),d0
        mulu.w  #6,d0
        lea     $20(a5,d0.w),a4         ; [EB280]: the components
        move.l  a4,ship_parts
        lea     -6(a4),a0               ; its last and finest level
        bsr     raw_word
        lea     2(a0,d0.w),a2
        tst.b   dsp_on
        beq.s   .here
        move.l  a2,a0
        bsr     model_compile
        tst.w   d0
        bne.s   .done
.here   tst.b   steps_made
        bne.s   .steps
        st      steps_made
        bsr     steps_make
.steps  move.l  a2,a0
        move.l  #mesh_space,mesh_free
        sf      ship_bad
        bsr     node_compile
        tst.b   ship_bad
        bne.s   .bad
        move.l  d0,ship_root
        moveq   #-1,d0
        bra.s   .done
.bad    moveq   #0,d0
.done   movem.l (sp)+,d3-d7/a2-a6
        rts

; A little-endian word at a0, which is kept.
raw_word:
        move.b  1(a0),d0
        lsl.w   #8,d0
        move.b  (a0),d0
        rts

; `d1` bytes of mesh_space; returns them in a1.
mesh_take:
        move.l  mesh_free,a1
        add.l   a1,d1
        cmp.l   #mesh_space+MESHES_MOST,d1
        bhi.s   .full
        move.l  d1,mesh_free
        rts
.full   st      ship_bad
        lea     mesh_space,a1           ; anywhere: it is not used
        move.l  a1,mesh_free
        rts

; DOS: 0x79FD4 for what does not depend on the angle; record: tech.md#view
; a0 = a node as it is in the file; returns its own in d0.
node_compile:
        movem.l d3/a2-a3,-(sp)
        move.l  a0,a2
        moveq   #N_SIZE,d1
        bsr     mesh_take
        move.l  a1,a3
        clr.l   N_MESH(a3)
        lea     $c(a2),a0
        bsr     raw_word
        tst.w   d0
        beq.s   .leaf
        move.w  ship_shift,d3
        moveq   #6-1,d2
        move.l  a2,a0
.word   bsr     raw_word
        addq.l  #2,a0
        ext.l   d0
        asr.l   d3,d0
        move.w  d0,(a1)+
        dbra    d2,.word
        bsr     raw_word
        lea     (a2,d0.w),a0
        bsr     node_compile
        move.l  d0,N_FIRST(a3)
        lea     $e(a2),a0
        bsr     raw_word
        lea     (a2,d0.w),a0
        bsr     node_compile
        move.l  d0,N_SECOND(a3)
        bra.s   .done
.leaf   move.l  a2,a0
        bsr.s   mesh_find
        bsr     mesh_compile
        move.l  d0,N_MESH(a3)
.done   move.l  a3,d0
        movem.l (sp)+,d3/a2-a3
        rts

; a0 = a node without a plane; returns the mesh of its component that belongs to
; the ship's distance in a0.
mesh_find:
        lea     $e(a0),a0
        bsr     raw_word
        ext.l   d0
        lsl.l   #6,d0
        move.l  ship_parts,a0
        add.l   d0,a0
        move.l  a0,a1
        lea     $2c(a0),a0
        moveq   #0,d0
        bsr     raw_word
        lea     (a1,d0.l),a0            ; its meshes, each for a distance
.level  LEL     (a0),d0
        cmp.l   ship_far,d0
        bge.s   .found
        addq.l  #6,a0
        bra.s   .level
.found  move.l  a0,a1
        addq.l  #4,a0
        moveq   #0,d0
        bsr     raw_word
        lea     (a1,d0.l),a0
        rts

; a2 = the box of a mesh, behind it on return: `ge` if it may reach behind the eye.
mesh_reach:
        movem.l d3-d4,-(sp)
        moveq   #0,d3                   ; twice as far as it reaches, at most
        moveq   #3-1,d4
.axis   move.l  a2,a0
        bsr     raw_word
        move.w  d0,d1
        bpl.s   .least
        neg.w   d1
.least  addq.l  #6,a0
        bsr     raw_word
        tst.w   d0
        bpl.s   .most
        neg.w   d0
.most   cmp.w   d0,d1
        bhs.s   .more
        move.w  d0,d1
.more   and.l   #$ffff,d1
        add.l   d1,d3
        addq.l  #2,a2
        dbra    d4,.axis
        addq.l  #6,a2
        lsr.l   #1,d3
        cmp.l   ship_far,d3
        movem.l (sp)+,d3-d4             ; keeps the answer
        rts

; DOS: 0x1D61B for what does not depend on the angle; record: flight.md#mesh
; a0 = a mesh as it is in the file; returns its own in d0.
mesh_compile:
        movem.l d3-d7/a2-a6,-(sp)
        cmp.b   #$83,(a0)
        bne     .bad
        move.l  a0,a6
        moveq   #M_SIZE,d1
        bsr     mesh_take
        move.l  a1,a5
        moveq   #0,d5
        move.b  2(a6),d5                ; vertices
        moveq   #0,d0
        move.b  3(a6),d0
        bmi     .bad
        subq.w  #1,d0
        move.w  d0,M_EDGES(a5)
        moveq   #0,d6
        move.b  4(a6),d6                ; faces
        lea     5(a6,d6.w),a2           ; behind their colours: its box
        bsr     mesh_reach
        bge     .bad                    ; it may reach behind the eye
        move.w  d5,d1                   ; the vertices, then their normals
        mulu.w  #12,d1
        bsr     mesh_take
        move.l  a1,M_VERTICES(a5)
        move.w  d5,d0
        mulu.w  #6,d0
        lea     (a2,d0.w),a3
        move.w  d5,d4
        subq.w  #1,d4
        move.w  d4,M_POINTS(a5)
.vertex moveq   #3-1,d2
        move.l  a2,a0
.place  bsr     raw_word
        addq.l  #2,a0
        move.w  d0,d1
        clr.b   d1
        cmp.w   #$7f00,d1               ; as an earlier vertex has it
        bne.s   .own
        tst.b   1(a6)
        beq.s   .own
        and.w   #$fe,d0
        mulu.w  #6,d0
        neg.l   d0
        move.w  (a1,d0.l),d0
.own    move.w  d0,(a1)+
        dbra    d2,.place
        move.l  a0,a2
        moveq   #3-1,d2
        move.l  a3,a0
.normal bsr     raw_word
        addq.l  #2,a0
        move.w  d0,(a1)+
        dbra    d2,.normal
        move.l  a0,a3
        dbra    d4,.vertex
        moveq   #0,d1                   ; a3: the faces
        move.w  d6,d1
        lsl.l   #5,d1
        bsr     mesh_take
        move.l  a1,M_FACES(a5)
        move.l  a1,a4
        move.w  d6,d4
        subq.w  #1,d4
        move.w  d4,M_SIDES(a5)
        lea     5(a6),a2                ; their colours
        move.l  a3,a0
.face   move.l  a0,a3
        moveq   #3-1,d2
.side   bsr     raw_word
        addq.l  #2,a0
        move.w  d0,(a4)+
        dbra    d2,.side
        moveq   #0,d0
        move.b  (a2)+,d0
        moveq   #$3f,d1
        and.w   d0,d1
        lea     colour_add,a1
        add.b   (a1,d1.w),d0
        move.w  d0,(a4)                 ; F_COLOUR
        subq.l  #F_COLOUR,a4
        clr.l   F_MARK(a4)
        bsr     raw_word
        lea     (a3,d0.w),a3            ; its flags and corners
        moveq   #0,d3
        move.b  (a3)+,d3
        move.w  d3,F_FLAGS(a4)
        and.w   #$3f,d3
        move.w  d3,d1
        lsl.w   #2,d1
        addq.w  #8,d1
        ext.l   d1
        bsr     mesh_take
        move.l  a1,F_LIST(a4)
        subq.w  #1,d3
        move.w  d3,(a1)+
        moveq   #0,d0
        move.b  2(a3),d0
        lsl.w   #4,d0
        add.l   #vertices,d0
        move.l  d0,F_VERTEX(a4)
        cmp.w   #1,d3
        beq.s   .line
.corner moveq   #0,d0
        move.b  (a3)+,d0
        lsl.w   #4,d0
        move.w  d0,(a1)+
        moveq   #0,d0
        move.b  (a3)+,d0
        lsl.w   #5,d0
        move.w  d0,(a1)+
        dbra    d3,.corner
        moveq   #0,d0
        move.b  (a3)+,d0
        lsl.w   #4,d0
        move.w  d0,(a1)+                ; the first corner again
        clr.w   (a1)+
        moveq   #0,d0
        move.b  1(a3),d0
        lsl.w   #4,d0
        move.w  d0,(a1)+                ; and the second: what is painted there asks for it
        addq.l  #2,a3
        bra.s   .cornered
.line   exg     a0,a3
        bsr     raw_word
        exg     a0,a3
        addq.l  #2,a3
        move.w  d0,(a1)+                ; its width
        moveq   #0,d0
        move.b  (a3)+,d0
        lsl.w   #4,d0
        move.w  d0,(a1)+
        moveq   #0,d0
        move.b  (a3)+,d0
        lsl.w   #4,d0
        move.w  d0,(a1)+
        moveq   #0,d0
        move.b  (a3)+,d0
        lsl.w   #5,d0
        move.w  d0,(a1)+
        addq.l  #2,a3
.cornered
        addq.l  #2,a0                   ; the next face
        lea     F_SIZE(a4),a4
        dbra    d4,.face
        move.l  a3,M_TREE(a5)           ; behind the last one's corners
        move.w  d6,d0
        mulu.w  #3,d0
        lea     (a3,d0.w),a0
        clr.w   M_MARKS(a5)
        bsr     raw_word                ; what is painted on faces
        addq.l  #2,a0
        subq.w  #1,d0
        cmp.w   #$7f-1,d0
        bhs.s   .marked
        move.w  d0,d4
        addq.w  #1,d0
        move.w  d0,M_MARKS(a5)
.mark   moveq   #0,d1
        move.b  (a0)+,d1
        lsl.w   #5,d1
        move.l  M_FACES(a5),a1
        add.w   d1,a1
        bsr     raw_word
        lea     -1(a0,d0.w),a2
        move.l  a2,F_MARK(a1)
        cmp.b   #15,(a2)
        bhi.s   .bad
        addq.l  #2,a0
        dbra    d4,.mark
.marked move.l  a5,d0
        bra.s   .done
.bad    st      ship_bad
        moveq   #0,d0
.done   movem.l (sp)+,d3-d7/a2-a6
        rts

; --------------------------------------------------------------------- a picture

; DOS: 0x7975C, 0x265F8, 0x79DEC; record: tech.md#view
; d0.w, d1.w = the angles [F6534] and [F6546]: the ship's axes in the view, the
; light and the eye in the model.
ship_turn:
        movem.l d6-d7/a2/a4-a5,-(sp)
        lea     turned,a2
        bsr     heading
        lea     view_axes,a5            ; 0x265F8: its axes in the view
        lea     in_view,a4
        moveq   #3-1,d7
.axis   lea     turned,a0
        moveq   #3-1,d6
.part   move.l  a5,a1
        bsr     dot
        move.w  d0,(a4)+
        dbra    d6,.part
        addq.l  #6,a5
        dbra    d7,.axis
        lea     turned,a0               ; and the light in the model
        moveq   #3-1,d6
.light  lea     lamp,a1
        bsr     dot
        move.w  d0,(a4)+                ; light_now is behind in_view
        dbra    d6,.light
        lea     turned,a0               ; 0x79DEC: the eye in the model
        lea     eye,a1
        move.w  eye_y,d1
        move.w  2(a0),d0
        muls.w  d1,d0
        add.l   d0,d0
        swap    d0
        move.w  d0,(a1)+
        move.w  8(a0),d0
        neg.w   d0
        muls.w  d1,d0
        add.l   d0,d0
        swap    d0
        neg.w   d0
        move.w  d0,(a1)+
        move.w  14(a0),d0
        muls.w  d1,d0
        add.l   d0,d0
        swap    d0
        move.w  d0,(a1)+
        movem.l (sp)+,d6-d7/a2/a4-a5
        rts

; DOS: 0x7975C, 0x7A438; record: tech.md#view
; d0.w, d1.w = the angles [F6534] and [F6546]: the ship's runs go to `chunky`,
; and which pixels they are to `covers`.
ship_draw:
        movem.l d3-d7/a2-a6,-(sp)
        bsr     ship_turn
        move.l  #surfaces,surface_now
        move.l  #slots,slot_now
        move.l  #edge_records,record_free
        move.l  #tracks,track_free
        move.l  #marks,mark_free
        clr.w   surface_number
        clr.w   marks_all
        clr.w   step
        clr.w   level
        clr.l   line_lights
        sf      smooth
        lea     rows,a0
        moveq   #VIEW_H/10-1,d0
.rows   rept    10
        clr.l   (a0)+
        endr
        dbra    d0,.rows
        move.l  ship_root,d0
        beq.s   .none
        move.l  d0,a3
        bsr.s   walk
.none   bsr     scan
        movem.l (sp)+,d3-d7/a2-a6
        rts

; DOS: 0x79FD4; record: tech.md#view
; a3 = node: its components from the nearest to the farthest.
walk:   move.l  N_MESH(a3),d0
        bne.s   .leaf
        lea     eye,a0
        lea     N_PLACE(a3),a1
        move.w  (a0)+,d0
        sub.w   (a1)+,d0
        muls.w  (a3),d0
        move.w  (a0)+,d1
        sub.w   (a1)+,d1
        muls.w  2(a3),d1
        add.l   d1,d0
        move.w  (a0),d1
        sub.w   (a1),d1
        muls.w  4(a3),d1
        add.l   d1,d0
        bmi.s   .back
        move.l  N_SECOND(a3),-(sp)
        move.l  N_FIRST(a3),a3
        bsr.s   walk
        move.l  (sp)+,a3
        bra.s   walk
.back   move.l  N_FIRST(a3),-(sp)
        move.l  N_SECOND(a3),a3
        bsr.s   walk
        move.l  (sp)+,a3
        bra.s   walk
.leaf   move.l  d0,a3

; DOS: 0x1D61B; record: flight.md#mesh
; a3 = mesh: its vertices into the view, which faces can be seen, and those as
; edges.  That a mesh is out of sight as a whole is not looked at: none of its
; faces is in the window then.
mesh:   move.l  a3,mesh_now
        move.l  M_VERTICES(a3),a0       ; 0x59DF8
        move.w  M_POINTS(a3),d7
        lea     vertices,a1
        lea     in_view,a2
        lea     ship_place,a4
        move.w  2(a4),d5
        move.w  6(a4),d6
        move.l  8(a4),a4
.vertex movem.w (a0)+,d0-d2
        addq.l  #6,a0
        move.w  d0,d3
        muls.w  (a2)+,d3
        move.w  d1,d4
        muls.w  (a2)+,d4
        add.l   d4,d3
        move.w  d2,d4
        muls.w  (a2)+,d4
        add.l   d4,d3
        swap    d3
        add.w   d5,d3
        move.w  d3,(a1)+
        move.w  d0,d3
        muls.w  (a2)+,d3
        move.w  d1,d4
        muls.w  (a2)+,d4
        add.l   d4,d3
        move.w  d2,d4
        muls.w  (a2)+,d4
        add.l   d4,d3
        swap    d3
        add.w   d6,d3
        move.w  d3,(a1)+
        muls.w  (a2)+,d0
        muls.w  (a2)+,d1
        add.l   d1,d0
        muls.w  (a2)+,d2
        add.l   d2,d0
        swap    d0
        ext.l   d0
        add.l   a4,d0
        move.l  d0,(a1)+
        addq.l  #4,a1
        move.l  #$ffff0000,(a1)+        ; not lit and not in the picture yet
        lea     -18(a2),a2
        dbra    d7,.vertex
        lea     edges,a0
        move.w  M_EDGES(a3),d0
.edge   clr.w   (a0)
        lea     E_SIZE(a0),a0
        dbra    d0,.edge
        move.l  M_FACES(a3),a4
        move.w  M_SIDES(a3),d7
        moveq   #0,d6                   ; faces to be seen, in its upper half
.face   bsr     front
        moveq   #1,d1
        tst.l   d0
        bge.s   .faces
        moveq   #$10,d1
        tst.b   F_FLAGS+1(a4)
        bpl.s   .looked                 ; it has no back
.faces  move.l  F_LIST(a4),a3
        cmp.w   #1,(a3)
        beq.s   .line
        movem.l d1/d6-d7,-(sp)
        bsr     in_sight
        movem.l (sp)+,d1/d6-d7
        tst.w   d0
        beq.s   .looked
        bra.s   .seen
.line   move.w  d1,-(sp)                ; 0x5B41C
        addq.l  #4,a3
        lea     vertices,a0
        move.l  a0,a1
        add.w   (a3)+,a0
        tst.w   V_SHOWN(a0)
        bne.s   .one
        bsr     project
.one    exg     a0,a1
        add.w   (a3)+,a0
        tst.w   V_SHOWN(a0)
        bne.s   .other
        bsr     project
.other  lea     edges,a2
        add.w   (a3),a2
        move.l  a1,E_START(a2)
        move.l  a0,E_END(a2)
        move.w  (sp)+,d1
.seen   addq.w  #4,d1
        moveq   #1,d6
.looked move.w  d1,F_FACING(a4)
        lea     F_SIZE(a4),a4
        dbra    d7,.face
        tst.w   d6
        beq     .none
        move.l  surface_now,a0
        clr.w   SF_COUNT(a0)
        clr.l   SF_BIT(a0)
        clr.l   SF_MORE(a0)
        move.w  surface_number,d0       ; the first ones are in the highest bits
        addq.w  #1,surface_number
        moveq   #-1,d1
        sub.w   d0,d1
        moveq   #0,d2
        bset    d1,d2
        cmp.w   #32,d0
        bhs.s   .high
        move.l  d2,SF_BIT(a0)
        bra.s   .set
.high   move.l  d2,SF_MORE(a0)
.set    move.l  mesh_now,a3
        sf      painted
        move.w  M_MARKS(a3),d0
        beq.s   .unpainted
        add.w   marks_all,d0
        cmp.w   #$80,d0
        bhs.s   .unpainted
        move.w  d0,marks_all
        st      painted
.unpainted
        move.l  M_TREE(a3),a3
        bsr.s   by_tree
        move.l  surface_now,a0
        move.l  slot_now,SF_END(a0)
        cmp.w   #SURFACES_MOST-1,surface_number
        bhs.s   .none
        add.l   #SF_SIZE,surface_now
.none   rts

; DOS: 0x1E388; record: flight.md#faces
; a3 = node of the mesh's tree: its faces, the nearest first.
by_tree:
        moveq   #0,d0
        move.b  (a3),d0
        lsl.w   #5,d0
        move.l  mesh_now,a4
        move.l  M_FACES(a4),a4
        add.w   d0,a4
        move.b  2(a3),d1
        lsl.w   #8,d1
        move.b  1(a3),d1                ; from here to the next one
        move.w  F_FACING(a4),d0
        btst    #0,d0
        beq.s   .back
        cmp.w   #3,d1
        bls.s   .nearest                ; 0 to 3: there is none before it
        movem.l d1/a3-a4,-(sp)
        addq.l  #3,a3
        bsr.s   by_tree
        movem.l (sp)+,d1/a3-a4
        move.w  F_FACING(a4),d0
.nearest
        btst    #2,d0
        beq.s   .drawn
        movem.l d1/a3,-(sp)
        bsr.s   face
        movem.l (sp)+,d1/a3
.drawn  tst.w   d1
        ble.s   .done
        add.w   d1,a3
        bra.s   by_tree
.back   tst.w   d1
        ble.s   .first
        movem.l d1/a3-a4,-(sp)
        add.w   d1,a3
        bsr.s   by_tree
        movem.l (sp)+,d1/a3-a4
        move.w  F_FACING(a4),d0
.first  btst    #2,d0
        beq.s   .drawn_back
        movem.l d1/a3,-(sp)
        bsr.s   face
        movem.l (sp)+,d1/a3
.drawn_back
        cmp.w   #3,d1
        bls.s   .done
        addq.l  #3,a3
        bra     by_tree
.done   rts

; DOS: 0x1E0F9; record: flight.md#faces
; a4 = face: its colour, then its edges, then what is painted on it.
face:   move.l  slot_now,a0
        cmp.l   #slots+(SLOTS_MOST-1)*S_SIZE,a0
        bhs     .full
        move.w  F_FACING(a4),d0
        btst    #0,d0
        bne.s   .front
        bsr.s   .turn_light
        bsr     light
        bsr.s   .turn_light
        bra.s   .lit
.front  bsr     light
.lit    move.l  slot_now,a0
        moveq   #-1,d1
        move.w  d1,(a0)                 ; S_LINE
        move.w  d0,S_COLOUR(a0)
        move.l  surface_now,trace_surface
        move.l  a0,trace_first
        clr.l   trace_second
        move.l  F_LIST(a4),a3
        cmp.w   #1,(a3)
        bne.s   .polygon
        bsr     stroke
        bra.s   .edged
.polygon
        bsr     polygon
.edged  tst.b   painted
        beq.s   .plain
        tst.l   F_MARK(a4)
        beq.s   .plain
        bsr     markings
.plain  add.l   #S_SIZE,slot_now
.full   rts
.turn_light
        lea     light_now,a0
        neg.w   (a0)+
        neg.w   (a0)+
        neg.w   (a0)+
        rts

; DOS: 0x1E674; record: flight.md#faces
; a4 = face: whether its front is seen: d0.l is not negative.  Keeps d6, d7.
        macro   ACROSS                  ; the normal along an axis of the view: d3
        move.w  d0,d3
        muls.w  (a2)+,d3
        move.w  d1,d4
        muls.w  (a2)+,d4
        add.l   d4,d3
        move.w  d2,d4
        muls.w  (a2)+,d4
        add.l   d4,d3
        HELD    d3
        swap    d3
        endm

front:  move.l  F_VERTEX(a4),a0
        lea     in_view,a2
        movem.w (a4),d0-d2
        ACROSS
        muls.w  (a0)+,d3                ; 0x59D20: 1.15, each part rounded down
        add.l   d3,d3
        swap    d3
        ext.l   d3
        move.l  d3,d5
        ACROSS
        muls.w  (a0)+,d3
        add.l   d3,d3
        swap    d3
        ext.l   d3
        add.l   d3,d5
        ACROSS
        move.l  (a0),d4
        cmp.l   #$7fff,d4
        bhi.s   .far
        muls.w  d4,d3
        add.l   d3,d3
        swap    d3
        ext.l   d3
        add.l   d5,d3
        move.l  d3,d0
        rts
.far    ext.l   d3
        muls.l  d3,d3:d4
        moveq   #15,d0
        lsr.l   d0,d4
        moveq   #17,d0
        lsl.l   d0,d3
        or.l    d4,d3
        add.l   d5,d3
        move.l  d3,d0
        rts

; DOS: 0x5ACC4, 0x5AD60; record: flight.md#projection
; a0 = vertex: its place in the picture.  Changes d0 only.
project:
        move.w  #1,V_SHOWN(a0)
        moveq   #0,d0
        move.w  V_X(a0),d0
        bpl.s   .x
        neg.w   d0
.x      lsl.l   #8,d0
        move.b  #$80,d0
        tst.w   V_Z(a0)
        bne.s   .far
        divu.w  V_Z+2(a0),d0
.across tst.w   V_X(a0)
        bpl.s   .right
        neg.w   d0
.right  add.w   #VIEW_CX,d0
        move.w  d0,V_SX(a0)
        moveq   #0,d0
        move.w  V_Y(a0),d0
        bpl.s   .y
        neg.w   d0
.y      lsl.l   #8,d0
        move.b  #$80,d0
        tst.w   V_Z(a0)
        bne.s   .deep
        divu.w  V_Z+2(a0),d0
.down   mulu.w  #ASPECT,d0
        add.l   #$8000,d0
        swap    d0
        tst.w   V_Y(a0)
        bpl.s   .below
        neg.w   d0
.below  add.w   #VIEW_CY,d0
        move.w  d0,V_SY(a0)
        rts
.far    divu.l  V_Z(a0),d0
        bra.s   .across
.deep   divu.l  V_Z(a0),d0
        bra.s   .down

; DOS: 0x5B578, 0x5B658; record: flight.md#edges
; a3 = a face's corners: whether it can show in the window; its new edges are
; looked at.  Changes everything but a4.
in_sight:
        move.w  (a3)+,d6
        moveq   #-1,d3                  ; until all are above or below, or on the right
        sub.w   d6,d3
        move.w  d3,d4                   ; until all are on the left
        moveq   #0,d5
        lea     vertices,a5
        lea     edges,a6
.corner move.w  (a3)+,d0
        move.w  (a3)+,d1
        lea     (a6,d1.w),a2
        move.w  (a2),d1
        bne     .again
        lea     (a5,d0.w),a0
        tst.w   V_SHOWN(a0)
        bne.s   .first
        bsr     project
.first  move.l  a0,a1
        move.w  (a3),d0
        lea     (a5,d0.w),a0
        tst.w   V_SHOWN(a0)
        bne.s   .second
        bsr     project
.second exg     a0,a1                   ; from a0 to a1
        move.l  a0,E_START(a2)
        move.l  a1,E_END(a2)
        moveq   #1,d7
        move.w  V_SY(a1),d0
        sub.w   V_SY(a0),d0
        bpl.s   .falls
        neg.w   d0
        moveq   #-1,d7
.falls  move.w  d7,E_DOWN(a2)
        move.w  d0,E_HIGH(a2)
        moveq   #1,d2
        move.w  V_SX(a1),d1
        sub.w   V_SX(a0),d1
        bpl.s   .right
        neg.w   d1
        moveq   #-1,d2
.right  move.w  d2,E_RIGHT(a2)
        move.w  d1,E_WIDE(a2)
        tst.w   d7
        bmi.s   .up
        tst.w   d0
        beq.s   .over
        tst.w   V_SY(a1)
        bmi.s   .over
        cmp.w   #VIEW_H,V_SY(a0)
        bge.s   .over
        bra.s   .high
.up     tst.w   V_SY(a0)
        bmi.s   .over
        cmp.w   #VIEW_H,V_SY(a1)
        bge.s   .over
.high   tst.w   d2
        bpl.s   .ordered
        exg     a0,a1                   ; the left one first
.ordered
        tst.w   V_SX(a1)
        ble.s   .left
        cmp.w   #VIEW_W,V_SX(a0)
        bge.s   .beyond
        move.w  #8,(a2)
        moveq   #1,d5
        dbra    d6,.corner
        bra     .all
.left   move.w  #2,(a2)
        addq.w  #1,d4
        beq.s   .no
        dbra    d6,.corner
        bra.s   .all
.beyond move.w  #1,(a2)
        addq.w  #1,d3
        beq.s   .no
        moveq   #1,d5
        dbra    d6,.corner
        bra.s   .all
.over   move.w  #4,(a2)
        addq.w  #1,d3
        dbra    d6,.corner
        bra.s   .all
.again  neg.w   E_RIGHT(a2)             ; it is gone the other way now
        neg.w   E_DOWN(a2)
        move.l  E_START(a2),d0
        move.l  E_END(a2),E_START(a2)
        move.l  d0,E_END(a2)
        lsr.w   #1,d1
        bcs.s   .again_beyond
        lsr.w   #1,d1
        bcs.s   .again_left
        lsr.w   #1,d1
        bcs.s   .again_over
        moveq   #1,d5
        dbra    d6,.corner
        bra.s   .all
.again_beyond
        moveq   #1,d5
.again_over
        addq.w  #1,d3
        beq.s   .no
        dbra    d6,.corner
        bra.s   .all
.again_left
        addq.w  #1,d4
        beq.s   .no
        dbra    d6,.corner
.all    move.w  d5,d0
        rts
.no     moveq   #0,d0
        rts

; ------------------------------------------------------------------------- light

; DOS: 0x1E7E4, 0x1E961; record: flight.md#light
; a4 = face; returns its colour: that of a ramp if its vertices are lit.
light:  sf      smooth
        move.w  F_FLAGS(a4),d7
        btst    #6,d7
        beq.s   .flat
        st      smooth
        move.l  F_LIST(a4),a3
        move.w  (a3)+,d6
        cmp.w   #1,d6
        beq.s   .line
.corner move.w  (a3),d0
        bsr.s   .vertex
        addq.l  #4,a3
        dbra    d6,.corner
        bra.s   .lit
.line   move.w  4(a3),d0
        bsr.s   .vertex
        move.w  2(a3),d0
        bsr.s   .vertex
.lit    move.w  F_COLOUR(a4),d0
        tst.b   d0
        bmi.s   .flat
        rts
.flat   move.l  a4,a0
        lea     light_now,a1
        bsr     dot
        tst.w   d0
        bpl.s   .level
        moveq   #0,d0
.level  lsr.w   #8,d0
        lsr.w   #3,d0
        move.w  d0,level
        moveq   #$7f,d1
        and.w   F_COLOUR(a4),d1
        lsl.w   #4,d1
        sub.w   d0,d1
        lea     ramps-1,a0
        moveq   #0,d0
        move.b  (a0,d1.w),d0
        rts
.vertex lea     vertices+V_SHADE,a2
        add.w   d0,a2
        tst.b   d7
        bmi.s   .always                 ; from the other side it is another light
        cmp.w   #-1,(a2)
        bne.s   .known
.always lsr.w   #2,d0                   ; its normal: twelve bytes for sixteen
        move.w  d0,d1
        add.w   d0,d0
        add.w   d1,d0
        move.l  mesh_now,a0
        move.l  M_VERTICES(a0),a0
        lea     6(a0,d0.w),a0
        lea     light_now,a1
        bsr     dot
        tst.w   d0
        bpl.s   .bright
        cmp.w   #$c2,d7
        beq.s   .bright
        moveq   #0,d0
.bright move.w  d0,(a2)
.known  rts

; ------------------------------------------------------------------------- edges

; DOS: 0x59278; record: flight.md#edges
; a3 = a face's corners: those of its edges that are not there yet.  Keeps a4.
polygon:
        move.w  (a3)+,d7
.corner addq.l  #2,a3
        move.w  (a3)+,d1
        lea     edges,a2
        add.w   d1,a2
        move.w  (a2),d1
        btst    #2,d1
        bne.s   .next                   ; above or below the window, or level
        btst    #5,d1
        bne.s   .shared
        or.w    #$20,d1
        move.w  d1,(a2)
        move.l  E_START(a2),a0
        move.l  E_END(a2),a1
        move.w  V_SHADE(a0),d2
        move.w  V_SHADE(a1),d3
        move.w  E_HIGH(a2),d0
        tst.b   smooth
        beq.s   .even
        move.w  E_DOWN(a2),d1
        bsr.s   light_step
.even   move.w  E_WIDE(a2),d1
        move.w  E_RIGHT(a2),d5
        bsr     trace_edge
        move.l  d0,E_RECORD(a2)
        dbra    d7,.corner
        rts
.shared move.l  E_RECORD(a2),d1
        beq.s   .next
        move.l  d1,a0
        move.l  trace_first,R_SECOND(a0)
.next   dbra    d7,.corner
        rts

; DOS: 0x59442, 0x5990F; record: flight.md#tracing
; d0 = lines, d1 = 1 down or -1 up, d2 and d3 = the light at both ends: [EBF22],
; what it changes from line to line.  Keeps d0, d2 and d3.
light_step:
        move.w  d3,d6
        sub.w   d2,d6
        move.w  d6,d4
        bpl.s   .rises
        neg.w   d6
.rises  asr.w   #1,d6
        cmp.w   d0,d6
        ble.s   .none
        tst.w   d0
        beq.s   .none
        ext.l   d6
        divu.w  d0,d6
        cmp.w   #$ff,d6
        bls.s   .fine
        and.w   #$fffe,d6
.fine   eor.w   d1,d4
        bpl.s   .same
        neg.w   d6
.same   add.w   d6,d6
        move.w  d6,step
        rts
.none   clr.w   step
        rts

; DOS: 0x5951A, 0x59AC0, 0x59BB0, 0x58B08, 0x58D4C; record: flight.md#tracing
; From a0 to a1, d0 lines high and d1 columns wide, d5 = 1 to the right or -1,
; d2 and d3 = the light at both ends, `step` its way from line to line.  Returns
; the edge for the scan, or 0 if no line of it is in the window.  Keeps a2-a4, d7.
trace_edge:
        move.w  step,d4
        sf      steep
        move.w  d0,d6
        lsr.w   #1,d6
        cmp.w   d1,d6
        bhi.s   .steep
        beq.s   .twice
        moveq   #0,d6                   ; more across than down: columns a line
        move.w  d1,d6
        divu.w  d0,d6
        moveq   #0,d1
        move.w  d6,d1
        clr.w   d6
        divu.w  d0,d6
        swap    d1
        move.w  d6,d1
        bra.s   .sloped
.twice  st      steep
        move.l  #2<<16,d1
        bra.s   .sloped
.steep  st      steep                   ; lines a column
        tst.w   d1
        beq.s   .upright
        moveq   #0,d6
        move.w  d0,d6
        divu.w  d1,d6
        moveq   #0,d0
        move.w  d6,d0
        clr.w   d6
        divu.w  d1,d6
        move.l  d0,d1
        swap    d1
        move.w  d6,d1
        bra.s   .sloped
.upright
        move.l  #$7fffffff,d1
.sloped move.l  d1,a5                   ; 16.16
        lsr.l   #8,d1
        move.w  V_SY(a0),d0
        move.w  V_SY(a1),d6
        cmp.w   #VIEW_H,d0
        bhs.s   .outside
        cmp.w   #VIEW_H,d6
        bhs.s   .leaves
        cmp.w   d0,d6
        blt.s   .turned
        move.w  V_SX(a0),d3
        bra.s   .placed
.turned exg     d0,d6                   ; always from above, if both ends are in it
        bra.s   .second
.leaves move.w  V_SX(a0),d3
        tst.w   d6
        bmi.s   .to_top
        move.w  #VIEW_H,d6
        bra.s   .placed
.to_top moveq   #0,d6
        bra.s   .placed
.outside
        cmp.w   #VIEW_H,d6
        bhs     .through
        exg     d0,d6
        tst.w   d6
        bmi.s   .from_top
        move.w  #VIEW_H,d6
        bra.s   .second
.from_top
        moveq   #0,d6
.second move.w  d3,d2                   ; from the other end
        move.w  V_SX(a1),d3
        neg.w   d5
.placed cmp.w   d0,d6                   ; from line d0 to d6, x = d3
        beq.s   .none
        blt     .up
        bsr     record                  ; d0 = top, d6 = below its bottom
        beq.s   .none
        swap    d3
        clr.w   d3
        tst.b   steep
        bne.s   .steep_down
        lsl.l   #8,d1                   ; columns a line, 16.16
        move.l  d1,d0
        lsr.l   #1,d0
        and.w   #$ff00,d0
        tst.w   d5
        bpl.s   .right
        neg.l   d0
        neg.l   d1
.right  add.l   d0,d3
        move.w  d4,d0
        asr.w   #1,d0
        add.w   d0,d2
.level  move.l  d3,(a1)+
        move.w  d2,(a1)+
        add.l   d1,d3
        add.w   d4,d2
        dbra    d6,.level
.traced move.l  #$80000000,(a1)+        ; it ends
        move.l  a1,track_free
        move.l  R_AT(a6),a0
        move.l  -(a0),R_X(a6)
        move.l  a6,d0
        rts
.none   moveq   #0,d0
        rts
.steep_down
        move.l  d7,a5
        swap    d5
        clr.w   d5
        move.l  d1,d0                   ; half a column
        lsr.l   #1,d0
.column move.l  d0,d7
        lsr.l   #8,d7
        subq.w  #1,d7                   ; lines of this one, less one
        cmp.w   d6,d7
        bge.s   .last
        sub.w   d7,d6
        subq.w  #1,d6
.lines  move.l  d3,(a1)+
        move.w  d2,(a1)+
        add.w   d4,d2
        dbra    d7,.lines
        add.l   d5,d3
        moveq   #0,d7
        move.b  d0,d7
        move.l  d1,d0
        add.l   d7,d0
        bra.s   .column
.last   move.l  a5,d7
.bottom move.l  d3,(a1)+
        move.w  d2,(a1)+
        add.w   d4,d2
        dbra    d6,.bottom
        bra.s   .traced

; It leaves the window upwards: from its lowest line to the first.
.up     exg     d0,d6
        bsr     record
        beq.s   .none
        move.w  d6,d0
        addq.w  #1,d0
        mulu.w  #6,d0
        add.l   d0,a1
        move.l  a1,-(sp)
        swap    d3
        clr.w   d3
        tst.b   steep
        bne.s   .steep_up
        lsl.l   #8,d1
        move.l  d1,d0
        lsr.l   #1,d0
        and.w   #$ff00,d0
        tst.w   d5
        bpl.s   .right_up
        neg.l   d0
        neg.l   d1
.right_up
        add.l   d0,d3
        move.w  d4,d0
        asr.w   #1,d0
        sub.w   d0,d2
.level_up
        move.w  d2,-(a1)
        move.l  d3,-(a1)
        add.l   d1,d3
        sub.w   d4,d2
        dbra    d6,.level_up
        move.l  (sp)+,a1
        bra     .traced
.steep_up
        move.l  d7,a5
        swap    d5
        clr.w   d5
        move.l  d1,d0
        lsr.l   #1,d0
.column_up
        move.l  d0,d7
        lsr.l   #8,d7
        subq.w  #1,d7
        cmp.w   d6,d7
        bge.s   .last_up
        sub.w   d7,d6
        subq.w  #1,d6
.lines_up
        move.w  d2,-(a1)
        move.l  d3,-(a1)
        sub.w   d4,d2
        dbra    d7,.lines_up
        add.l   d5,d3
        moveq   #0,d7
        move.b  d0,d7
        move.l  d1,d0
        add.l   d7,d0
        bra.s   .column_up
.last_up
        move.l  a5,d7
.top    move.w  d2,-(a1)
        move.l  d3,-(a1)
        sub.w   d4,d2
        dbra    d6,.top
        move.l  (sp)+,a1
        bra     .traced

; Both ends are outside.
.through
        eor.w   d0,d6
        bpl     .none                   ; on the same side
        eor.w   d0,d6
        move.l  d7,-(sp)
        moveq   #0,d7                   ; lines out there
        move.w  d0,d7
        bmi.s   .above
        sub.w   #VIEW_H,d7
        move.w  d4,d3
        muls.w  d7,d3
        sub.w   d3,d2
        bra.s   .entered
.above  neg.w   d7
        move.w  d4,d3
        muls.w  d7,d3
        add.w   d3,d2
.entered
        tst.b   steep
        bne.s   .steep_far
        move.l  a5,d3                   ; columns until it is there
        mulu.w  d7,d3
        add.l   #$8000,d3
        clr.w   d3
        swap    d3
        exg     d3,a5
        swap    d3
        mulu.w  d3,d7
        add.w   a5,d7
        bra.s   .far
.steep_far
        cmp.l   #$7fffffff,a5
        bne.s   .slow
        moveq   #0,d7
        bra.s   .far
.slow   swap    d7
        move.l  a5,d3
        divu.l  d3,d7
.far    move.w  V_SX(a0),d3
        tst.w   d5
        bpl.s   .far_right
        neg.w   d7
.far_right
        add.w   d7,d3
        move.l  (sp)+,d7
        tst.w   d0
        bmi.s   .falls
        move.w  #VIEW_H,d0
        moveq   #0,d6
        bra     .placed
.falls  moveq   #0,d0
        move.w  #VIEW_H,d6
        bra     .placed

; DOS: 0x58267 and in every tracer; record: flight.md#edge-records
; A new edge from line d0 to above d6: a6, its points to a1; d6 = lines less one.
; Returns with Z if there is no room for it.  Changes d0, a0, a1, a5 and a6.
record: move.l  record_free,a6
        cmp.l   #edge_records+(RECORDS_MOST-1)*R_SIZE,a6
        bhs.s   .full
        move.l  track_free,a1
        cmp.l   #tracks+(TRACKS_MOST-VIEW_H-1)*6,a1
        bhs.s   .full
        lea     rows,a0
        lea     (a0,d0.w*4),a0
        move.l  (a0),(a6)
        move.l  a6,(a0)
        sub.w   d0,d6
        subq.w  #1,d6
        lea     trace_second,a0
        move.l  (a0)+,R_SECOND(a6)
        move.l  (a0)+,R_FIRST(a6)
        move.l  (a0),R_SURFACE(a6)
        lea     4(a1),a0
        move.l  a0,R_AT(a6)
        move.w  #1,R_LIVES(a6)
        clr.l   R_PARTNER(a6)
        add.l   #R_SIZE,record_free     ; not zero
        rts
.full   moveq   #0,d0
        rts

; DOS: 0x5818C; record: flight.md#edge-records
; d0 = line, d1 = lines, d2 = x, d3 = light.  Keeps a2-a4, d2-d5 and d7.
upright:
        tst.w   d1
        ble.s   .none
        tst.w   d0
        bmi.s   .none
        cmp.w   #VIEW_H,d0
        bge.s   .none
        move.w  d0,d6
        add.w   d1,d6
        bsr.s   record
        beq.s   .none
        move.w  d2,d0
        swap    d0
        clr.w   d0
        move.l  d0,R_X(a6)
.line   move.l  d0,(a1)+
        move.w  d3,(a1)+
        dbra    d6,.line
        move.l  #$80000000,(a1)+
        move.l  a1,track_free
.none   rts

; ------------------------------------------------------------------- thin things

; DOS: 0x1F328; record: flight.md#lines
; a3 = a face of two vertices: a line whose width shrinks with the distance.
stroke: lea     edges,a2
        add.w   8(a3),a2
        move.l  E_START(a2),a0
        move.l  E_END(a2),a1
        move.w  V_SHADE(a0),line_lights
        move.w  V_SHADE(a1),line_lights+2
        move.l  V_Z(a0),d0
        lsr.l   #1,d0
        move.l  V_Z(a1),d1
        lsr.l   #1,d1
        add.l   d1,d0
        lsr.l   #8,d0
        moveq   #0,d1
        move.w  2(a3),d1
        tst.w   d0
        beq.s   .near
        divu.w  d0,d1
.near   addq.w  #1,d1
        move.w  d1,d7
        lea     thin_ends,a5
        move.l  V_SX(a0),V_SX(a5)
        move.l  V_SX(a1),V_SIZE+V_SX(a5)
        lea     V_SIZE(a5),a6

; DOS: 0x1C6D0; record: flight.md#lines
; From a5 to a6, whose places it changes, d7 wide: four edges.  Keeps a3, a4.
thin:   movem.l a2-a4,-(sp)
        move.l  a5,a3                   ; p
        move.l  a6,a4                   ; q
        moveq   #1,d5
        move.w  V_SY(a3),d0
        sub.w   V_SY(a4),d0
        bpl.s   .down
        neg.w   d0
        moveq   #-1,d5
.down   move.w  d5,thin_down
        move.w  d0,thin_high
        moveq   #1,d5
        move.w  V_SX(a3),d1
        sub.w   V_SX(a4),d1
        bpl.s   .right
        neg.w   d1
        moveq   #-1,d5
.right  move.w  d5,thin_right
        move.w  d1,thin_wide
        move.w  V_SY(a3),d2             ; the lower and the upper line
        move.w  V_SY(a4),d3
        cmp.w   d2,d3
        ble.s   .tall
        exg     d2,d3
.tall   add.w   d7,d2                   ; -w > the lower, or w + H <= the upper
        bmi     .done
        move.w  #VIEW_H,d2
        add.w   d7,d2
        cmp.w   d3,d2
        ble     .done
        move.w  V_SX(a3),d2             ; -w >= the right end, or w + W <= the left one
        move.w  V_SX(a4),d3
        cmp.w   d2,d3
        ble.s   .broad
        exg     d2,d3
.broad  add.w   d7,d2
        ble     .done
        move.w  #VIEW_W,d2
        add.w   d7,d2
        cmp.w   d3,d2
        ble     .done
        lea     line_lights,a0
        move.w  (a0),d2
        bpl.s   .lit
        moveq   #0,d2
.lit    move.w  d2,side_light
        move.w  2(a0),d3
        move.w  d3,d4
        bpl.s   .far_lit
        moveq   #0,d3
.far_lit
        tst.w   d4                      ; compared with its sign on one side only
        bmi.s   .differ
        cmp.w   (a0),d4
        bne.s   .differ
        clr.l   (a0)
.differ cmp.w   d0,d1
        bge     .flat

        clr.w   step                    ; more down than across
        move.w  (a0),d4
        cmp.w   2(a0),d4
        beq.s   .even
        movem.w d0-d1,-(sp)
        move.w  d3,d1
        sub.w   d2,d1
        move.w  thin_down,d4
        bsr     thin_step
        movem.w (sp)+,d0-d1
.even   move.w  V_SY(a3),d4
        and.w   V_SY(a4),d4
        bmi     .done
        cmp.w   #VIEW_H,V_SY(a3)
        blt.s   .inside
        cmp.w   #VIEW_H,V_SY(a4)
        bge     .done
.inside move.w  d7,d4
        addq.w  #1,d4
        asr.w   #1,d4
        and.w   #$7fff,d4
        move.w  d4,thin_half
        sub.w   d4,V_SX(a4)
        sub.w   d4,V_SX(a3)
        move.w  V_SX(a4),d5
        move.w  V_SX(a3),d6
        tst.w   d5
        bmi.s   .left
        cmp.w   #VIEW_W,d5
        blt.s   .crosses
        cmp.w   #VIEW_W,d6
        bge     .done
        bra.s   .crosses
.left   tst.w   d6
        bpl.s   .crosses
        move.w  d7,d4
        neg.w   d4
        cmp.w   d4,d6
        bgt.s   .crosses
        cmp.w   d4,d5
        ble     .done
.crosses
        move.l  a4,a0
        move.l  a3,a1
        move.w  thin_right,d5
        bsr     trace_edge
        add.w   d7,V_SX(a4)
        add.w   d7,V_SX(a3)
        move.w  thin_half,d2            ; the original has the width in that register
        move.w  line_lights+2,d3
        bpl.s   .second
        moveq   #0,d3
.second move.w  thin_high,d0
        move.w  thin_wide,d1
        move.w  thin_right,d5
        move.l  a4,a0
        move.l  a3,a1
        bsr     trace_edge
        bra     .done

.flat   move.w  V_SX(a3),d4             ; more across than down
        and.w   V_SX(a4),d4
        bmi     .done
        cmp.w   #VIEW_W,V_SX(a3)
        blt.s   .in
        cmp.w   #VIEW_W,V_SX(a4)
        bge     .done
.in     clr.w   thin_side
        move.w  2(a0),d4
        bmi.s   .apart                  ; compared with its sign on one side only
        cmp.w   (a0),d4
        bne.s   .apart
        move.w  (a0),d1                 ; the light changes across it only
        sub.w   d2,d1
        move.w  d7,d0
        moveq   #1,d4
        bsr     thin_side_step
        move.w  step,thin_side
        clr.w   step
        bra.s   .cut
.apart  move.w  d3,d1
        sub.w   d2,d1
        move.w  thin_down,d4
        bsr     thin_step
.cut    move.w  d2,thin_light
        move.w  d3,-(sp)
        move.l  a4,a0                   ; what is outside, off both ends
        move.w  thin_down,d5
        bsr     .end
        move.l  a3,a0
        neg.w   d5
        bsr     .end
        move.w  (sp)+,d3
        move.w  d7,d4
        addq.w  #1,d4
        lsr.w   #1,d4
        sub.w   d4,V_SY(a4)
        sub.w   d4,V_SY(a3)
        move.w  thin_light,d2
        tst.w   V_SY(a4)
        bpl.s   .starts
        tst.w   V_SY(a3)
        bpl.s   .upper
        bra.s   .ends
.starts cmp.w   #VIEW_H,V_SY(a4)
        blt.s   .upper
        cmp.w   #VIEW_H,V_SY(a3)
        bge.s   .ends
.upper  bsr     .long
.ends   move.l  a4,a0
        bsr     .short
        move.l  a3,a0
        bsr     .short
        add.w   d7,V_SY(a4)
        add.w   d7,V_SY(a3)
        tst.w   V_SY(a4)
        bpl.s   .below
        tst.w   V_SY(a3)
        bmi     .done
        bra.s   .lower
.below  cmp.w   #VIEW_H,V_SY(a4)
        blt.s   .lower
        cmp.w   #VIEW_H,V_SY(a3)
        bge     .done
.lower  move.w  line_lights,d2
        bpl.s   .lit_again
        moveq   #0,d2
.lit_again
        move.w  line_lights+2,d3
        bpl.s   .long_again
        moveq   #0,d3
.long_again
        bsr     .long
.done   movem.l (sp)+,a2-a4
        rts

; One of its two long sides; none if it is level.
.long   move.w  thin_high,d0
        beq.s   .no_long
        move.w  thin_wide,d1
        move.w  thin_right,d5
        move.l  a4,a0
        move.l  a3,a1
        bsr     trace_level
.no_long
        rts

; An end at a0 that is outside comes to the border; d5 = the sign of its way.
.end    move.w  V_SX(a0),d4
        bpl.s   .not_left
        neg.w   d4
        moveq   #0,d6
        bra.s   .move
.not_left
        sub.w   #VIEW_W,d4
        ble.s   .stays
        move.w  #VIEW_W,d6
.move   move.w  d6,V_SX(a0)
        muls.w  thin_high,d4
        divs.w  thin_wide,d4
        tst.w   d5
        bpl.s   .moved
        neg.w   d4
.moved  add.w   d4,V_SY(a0)
        muls.w  step,d4
        add.w   d4,thin_light
        add.w   d4,line_lights
        add.w   d4,side_light
.stays  rts

; The short side at a0.
.short  move.w  V_SY(a0),d0
        bmi.s   .cut_top
        move.w  #VIEW_H,d1
        sub.w   d0,d1
        cmp.w   d7,d1
        ble.s   .drawn
        move.w  d7,d1
        bra.s   .drawn
.cut_top
        add.w   d7,d0
        bmi.s   .no_short
        move.w  d7,d1
        sub.w   d0,d1
        muls.w  thin_side,d1
        add.w   d1,side_light
        move.w  d0,d1
        cmp.w   #VIEW_H,d1
        ble.s   .from_top
        move.w  #VIEW_H,d1
.from_top
        moveq   #0,d0
.drawn  move.w  V_SX(a0),d2
        move.w  side_light,d3
        bra     upright
.no_short
        rts

; DOS: 0x1C912, 0x1C988, 0x1D172; record: flight.md#lines
; d1 = a difference of light, d0 = lines, d4 = 1 or -1: `step`.  Keeps d2, d3, d7.
thin_side_step:
        move.w  d1,d6
        bpl.s   .rises
        neg.w   d6
.rises  asr.w   #1,d6
        and.l   #$ffff,d0
        ext.l   d6
        cmp.l   d0,d6
        ble.s   thin_none
        bra.s   thin_divide
thin_step:
        move.w  d1,d6
        bpl.s   .rises
        neg.w   d6
.rises  asr.w   #1,d6
        cmp.w   d0,d6
        ble.s   thin_none
        ext.l   d6
thin_divide:
        tst.w   d0
        beq.s   .whole
        divu.w  d0,d6
.whole  cmp.w   #$ff,d6
        bls.s   .fine
        and.w   #$fffe,d6
.fine   eor.w   d1,d4
        bpl.s   .same
        neg.w   d6
.same   add.w   d6,d6
        move.w  d6,step
        rts
thin_none:
        clr.w   step
        rts

; trace_edge for a line that is known to go more across than down.
trace_level:
        move.w  step,d4
        sf      steep
        moveq   #0,d6
        move.w  d1,d6
        divu.w  d0,d6
        moveq   #0,d1
        move.w  d6,d1
        clr.w   d6
        divu.w  d0,d6
        swap    d1
        move.w  d6,d1
        bra     trace_edge\.sloped

; ------------------------------------------------------------- painted on a face

; DOS: 0x1EC68; record: flight.md#marks
; a4 = face: lines and polygons at places between its corners, each only while
; the ship is near enough.  Keeps a4.
markings:
        move.l  mark_free,a5
        cmp.l   #marks+(MARKS_MOST-1)*K_SIZE,a5
        bhs     .full
        move.l  a5,mark_now
        add.l   #K_SIZE,mark_free
        move.l  surface_now,K_SURFACE(a5)
        move.l  slot_now,K_SLOT(a5)
        clr.l   K_LIST(a5)
        clr.l   K_LIST+4(a5)
        clr.l   K_LIST+8(a5)
        clr.l   K_LIST+12(a5)
        clr.w   K_LIST+16(a5)
        clr.l   trace_surface
        move.l  a5,trace_first
        moveq   #1,d0
        move.l  d0,trace_second
        move.l  F_MARK(a4),a3
        moveq   #0,d0
        move.b  (a3)+,d0
        add.w   d0,a3
        move.w  d0,marks_left
.shape  cmp.b   #$ff,(a3)
        bne.s   .near
        LEL     1(a3),d0
        move.l  F_LIST(a4),a0
        move.w  2(a0),d1
        lea     vertices,a0
        cmp.l   V_Z(a0,d1.w),d0
        blt.s   .shaped
        addq.l  #5,a3
.near   moveq   #0,d7
        moveq   #0,d6
        move.b  (a3)+,d6                ; corners, or a line and its width
        cmp.w   #$10,d6
        bls.s   .corners
        move.w  d6,d7
        sub.w   #$10,d7
        moveq   #2,d6
.corners
        bsr     mark_place
        addq.l  #1,trace_second
        subq.w  #1,marks_left
        bne.s   .shape
.shaped move.l  mark_now,a5
        move.l  F_MARK(a4),a3           ; their colours in this light
        moveq   #0,d7
        move.b  (a3)+,d7
        add.l   #K_COLOURS+1,a5
        bra.s   .next
.colour moveq   #0,d0
        move.b  (a3)+,d0
        moveq   #$3f,d1
        and.w   d0,d1
        tst.b   smooth
        beq.s   .flat
        lea     colour_add,a0
        add.b   (a0,d1.w),d0
        move.b  d0,(a5)+
        bra.s   .next
.flat   lsl.w   #4,d1
        sub.w   level,d1
        lea     ramps-1,a0
        lsr.w   #6,d0
        neg.b   d0
        add.b   (a0,d1.w),d0
        move.b  d0,(a5)+
.next   dbra    d7,.colour
.full   rts

; DOS: 0x1EC68 for a ship that is near, as all are in the room; record: flight.md#marks
; a3 = d6 corners, each between three of the face's; d7 = the width of a line.
; Keeps a4 and leaves a3 behind them.
mark_place:
        movem.l d6-d7/a4,-(sp)
        move.l  F_LIST(a4),a4
        addq.l  #2,a4
        lea     loose,a5
        subq.w  #1,d6
.corner moveq   #0,d0
        move.b  (a3)+,d0
        lea     (a4,d0.w*2),a2          ; two bytes there, four here
        lea     vertices,a1
        add.w   (a2),a1
        move.w  V_X(a1),d1
        ext.l   d1
        move.w  V_Y(a1),d2
        ext.l   d2
        move.l  V_Z(a1),d3
        moveq   #0,d4
        move.b  (a3)+,d4
        beq.s   .after
        move.w  -4(a2),d0
        bsr     .towards
.after  moveq   #0,d4
        move.b  (a3)+,d4
        beq.s   .placed
        move.w  4(a2),d0
        bsr.s   .towards
.placed move.w  d1,V_X(a5)
        move.w  d2,V_Y(a5)
        move.l  d3,V_Z(a5)
        move.l  a5,a0
        bsr     project
        lea     V_SIZE(a5),a5
        dbra    d6,.corner
        move.l  a3,-(sp)
        movem.l 4(sp),d6-d7
        cmp.w   #2,d6
        beq.s   .line
        bsr     free_polygon
        bra.s   .done
.line   lea     loose,a6
        move.l  V_Z(a6),d0
        add.l   V_SIZE+V_Z(a6),d0
        lsr.l   #1,d0
        lsr.l   #8,d0
        beq.s   .close
        and.l   #$ffff,d7
        divu.w  d0,d7
.close  addq.w  #1,d7
        lea     V_SIZE(a6),a5
        bsr     thin
.done   move.l  (sp)+,a3
        movem.l (sp)+,d6-d7/a4
        rts
.towards                                ; d4 / 32 of the way to vertex d0
        lea     vertices,a0
        add.w   d0,a0
        move.w  V_X(a0),d0
        sub.w   V_X(a1),d0
        bvs.s   .wide_x
        muls.w  d4,d0
.x      asr.l   #5,d0
        add.l   d0,d1
        move.w  V_Y(a0),d0
        ext.l   d0
        move.w  V_Y(a1),d5
        ext.l   d5
        sub.l   d5,d0
        muls.l  d4,d0
        asr.l   #5,d0
        add.l   d0,d2
        move.l  V_Z(a0),d0
        sub.l   V_Z(a1),d0
        muls.l  d4,d0
        asr.l   #5,d0
        add.l   d0,d3
        rts
.wide_x move.w  V_X(a0),d0
        ext.l   d0
        move.w  V_X(a1),d5
        ext.l   d5
        sub.l   d5,d0
        muls.l  d4,d0
        bra.s   .x

; DOS: 0x5ABF8, 0x5AD28, 0x58F4C; record: flight.md#marks
; d6 places in `loose`: a polygon of its own.
free_polygon:
        lea     loose,a0
        move.l  a0,a1                   ; the first and the last from the left
        move.l  a0,a2
        move.l  a0,a3                   ; the upper and the lower
        move.l  a0,a4
        moveq   #1,d0                   ; as far left as the first
        moveq   #1,d1                   ; as high as the first
        move.w  d6,d2
        subq.w  #2,d2
.place  lea     V_SIZE(a0),a0
        move.w  V_SX(a0),d3
        cmp.w   V_SX(a1),d3
        beq.s   .same_x
        blt.s   .further_left
        cmp.w   V_SX(a2),d3
        ble.s   .x
        move.l  a0,a2
        bra.s   .x
.further_left
        move.l  a0,a1
        bra.s   .x
.same_x addq.w  #1,d0
.x      move.w  V_SY(a0),d3
        cmp.w   V_SY(a3),d3
        beq.s   .same_y
        blt.s   .higher
        cmp.w   V_SY(a4),d3
        ble.s   .y
        move.l  a0,a4
        bra.s   .y
.higher move.l  a0,a3
        bra.s   .y
.same_y addq.w  #1,d1
.y      dbra    d2,.place
        tst.w   V_SY(a4)
        bmi     .done
        tst.w   V_SX(a2)
        bmi     .done
        cmp.w   #VIEW_H,V_SY(a3)
        bge     .done
        cmp.w   #VIEW_W,V_SX(a1)
        bge     .done
        cmp.w   d0,d6
        beq     .column
        cmp.w   d1,d6
        beq     .level
        move.l  a3,a5                   ; round it from its upper corner
        moveq   #0,d2
        moveq   #0,d3
        move.w  d6,d0
        lsl.w   #4,d0
        lea     loose,a2
        add.w   d0,a2                   ; behind the last
.edge   move.l  a5,a0
        lea     V_SIZE(a5),a5
        cmp.l   a2,a5
        blo.s   .next
        lea     loose,a5
.next   move.l  a5,a1
        move.w  V_SY(a1),d0
        sub.w   V_SY(a0),d0
        beq.s   .skip
        bpl.s   .falls
        neg.w   d0
        tst.w   V_SY(a0)
        bmi.s   .skip
        cmp.w   #VIEW_H,V_SY(a1)
        bge.s   .skip
        bra.s   .seen
.falls  tst.w   V_SY(a1)
        bmi.s   .skip
        cmp.w   #VIEW_H,V_SY(a0)
        bge.s   .skip
.seen   moveq   #1,d5
        move.w  V_SX(a1),d1
        sub.w   V_SX(a0),d1
        bpl.s   .right
        neg.w   d1
        moveq   #-1,d5
.right  move.l  a5,-(sp)
        bsr     trace_edge
        move.l  (sp)+,a5
.skip   cmp.l   a3,a5
        bne.s   .edge
.done   rts
.column move.w  V_SY(a3),d0             ; one column: the original takes y for x there
        bpl.s   .top
        moveq   #0,d0
.top    move.w  V_SY(a4),d1
        cmp.w   #VIEW_H,d1
        blt.s   .bottom
        move.w  #VIEW_H,d1
.bottom sub.w   d0,d1
        moveq   #0,d2
        move.b  V_SY+1(a4),d2
        moveq   #0,d3
        movem.w d0-d1,-(sp)
        bsr     upright
        movem.w (sp)+,d0-d1
        addq.b  #1,d2
        bra     upright
.level  move.w  V_SY(a3),d0             ; one line
        moveq   #1,d1
        move.w  V_SX(a1),d2
        moveq   #0,d3
        bsr     upright
        move.w  V_SY(a3),d0
        moveq   #1,d1
        move.w  V_SX(a2),d2
        bra     upright
