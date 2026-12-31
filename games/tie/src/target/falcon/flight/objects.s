; The objects of a frame: which are seen, which meshes and pictures they are, and what the DSP
; gets of them.  Target: MC68030.
; Records: flight.md#frame, #objects, #models, #moving-parts, #lights, #sprites, #target.
;
; a3 is always an object's record; a shot has one of its own, `shot_object`.  Routines keep d3-d7
; and a2-a6 unless they say something else.

; DOS: 0x56574; record: flight.md#frame
; What is before the scan: the DSP has everything then but the command.  A frame that is sent once more (`frame_again`) does not
; turn the shots a second time.
flight_send:
        movem.l d3-d7/a2-a6,-(sp)
        bsr     camera_look
        bsr     frame_begin
        clr.w   sprites_n
        clr.w   lamps_n
        clr.w   component
        move.w  #$3000,surface_of
        bsr     blasts_find
        bsr     pictures_begin
        bsr     sky
        lea     objects,a3
        moveq   #0,d7
.object cmp.w   camera_on,d7
        beq     .next
        moveq   #0,d0
        move.b  O_TYPE(a3),d0
        beq     .next
        mulu.w  #T_BYTES,d0
        lea     types,a0
        moveq   #0,d1
        move.w  T_RADIUS(a0,d0.l),d1
        move.l  d1,radius
        move.b  O_KIND(a3),d0
        cmp.b   #5,d0
        bls.s   .craft
        cmp.b   #7,d0
        bls.s   .thing
        cmp.b   #$b,d0
        beq.s   .picture
        cmp.b   #$d,d0
        beq.s   .picture
        cmp.b   #$e,d0
        bne.s   .next
        addq.w  #1,refused              ; 0x29088
        bra.s   .next
.craft  move.w  d7,d0
        bsr     craft
        bra.s   .next
.thing  bsr     in_sight
        bne.s   .next
        bsr     orient_keep
        move.w  d7,surface_of
        bsr     thing
        bra.s   .next
.picture
        bsr     in_sight
        bne.s   .next
        bsr     orient_keep
        move.w  d7,surface_of
        bsr     picture_of
.next   lea     O_BYTES(a3),a3
        addq.w  #1,d7
        cmp.w   #$70,d7
        bne.s   .more
        tst.w   more_objects
        beq.s   .shots
.more   cmp.w   #OBJECTS_MOST,d7
        blo     .object

.shots  lea     shots,a2
        moveq   #0,d7
.shot   moveq   #0,d0
        move.b  S_TYPE(a2),d0
        beq     .no_shot
        mulu.w  #T_BYTES,d0
        lea     types,a0
        moveq   #0,d1
        move.w  T_RADIUS(a0,d0.l),d1
        move.l  d1,radius
        move.b  S_SHOWN(a2),d0
        cmp.b   #8,d0
        blo.s   .no_shot
        cmp.b   #$b,d0
        bhi.s   .no_shot
        lea     shot_object,a3
        move.w  S_X(a2),d0
        ext.l   d0
        lsl.l   #8,d0
        move.l  d0,O_X(a3)
        move.w  S_Y(a2),d0
        ext.l   d0
        lsl.l   #8,d0
        move.l  d0,O_Y(a3)
        move.w  S_Z(a2),d0
        ext.l   d0
        lsl.l   #8,d0
        move.l  d0,O_Z(a3)
        bsr     in_sight
        bne.s   .no_shot
        bsr     tumble
        move.b  S_TYPE(a2),O_TYPE(a3)
        move.b  S_STATE(a2),O_STATE(a3)
        move.w  S_B(a2),d0              ; its angles are bytes, * 256
        clr.b   d0
        move.w  d0,O_B(a3)
        move.b  S_A(a2),d0
        lsl.w   #8,d0
        move.w  d0,O_A(a3)
        move.w  S_ROLL(a2),d0
        clr.b   d0
        move.w  d0,O_ROLL(a3)
        st      O_TURNS(a3)
        bsr     orient_keep
        move.w  d7,d0
        add.w   #SHOT,d0
        move.w  d0,surface_of
        bsr     shot
.no_shot
        lea     S_BYTES(a2),a2
        addq.w  #1,d7
        cmp.w   #SHOTS_MOST,d7
        blo     .shot
        bsr     sprites_draw
        bsr     pointer
        movem.l (sp)+,d3-d7/a2-a6
        rts

; Missiles that turn as they fly, by the frame's ticks.  DOS: in 0x56574; record: flight.md#frame
; a2 = a shot, d7 = its number.  Uses d0-d2.
tumble: tst.w   frame_again
        bne.s   .not
        move.b  S_TYPE(a2),d0
        cmp.b   #$64,d0
        blo.s   .not
        cmp.b   #$69,d0
        bhi.s   .not
        move.w  d7,d1
        lsr.w   #4,d1
        move.w  d1,d2
        mulu.w  ticks,d1
        lsr.l   #4,d1
        add.b   d1,S_ROLL(a2)
        neg.w   d2
        addq.w  #4,d2
        mulu.w  ticks,d2
        lsr.l   #4,d2
        add.b   d2,S_B(a2)
        move.w  d7,d1
        lsr.w   #3,d1
        mulu.w  ticks,d1
        lsr.l   #5,d1
        add.b   d1,S_A(a2)
.not    rts

; `orient` for the loop: it keeps its registers
orient_keep:
        movem.l d3-d6/a2,-(sp)
        bsr     orient
        movem.l (sp)+,d3-d6/a2
        rts

; DOS: 0x56574, 0x26140; record: flight.md#camera
camera_look:
        moveq   #-1,d0
        cmp.w   camera_on,d0
        bne.s   .object
        move.l  camera_place,camera     ; from a place in space, towards the player
        move.l  camera_place+4,camera+4
        move.l  camera_place+8,camera+8
        move.w  player_object,d0
        mulu.w  #O_BYTES,d0
        lea     objects,a3
        add.l   d0,a3
        movem.l O_X(a3),d0-d2
        sub.l   camera,d0
        sub.l   camera+4,d1
        sub.l   camera+8,d2
        bsr     angles
        lea     shot_object,a3
        move.w  d0,O_A(a3)
        move.w  d1,O_B(a3)
        clr.w   O_ROLL(a3)
        moveq   #0,d4
        bra.s   .look
.object move.w  camera_on,d0
        mulu.w  #O_BYTES,d0
        lea     objects,a3
        add.l   d0,a3
        move.l  O_X(a3),camera
        move.l  O_Y(a3),camera+4
        move.l  O_Z(a3),camera+8
        move.w  camera_about,d4
.look   move.w  camera_tilt,d5
        move.w  camera_pan,d6
        bsr     look
        move.w  camera_on,d0
        cmp.w   player,d0
        bne.s   .there
        movem.l eye_offset,d0-d2
        add.l   d0,camera
        add.l   d1,camera+4
        add.l   d2,camera+8
.there  rts

; DOS: 0x57518, 0x575E4, 0x576E4; record: flight.md#objects
; a3 = an object: whether it can be seen, a pyramid of 90 degrees with its `radius` (Z set).
; Uses d0-d2, a0-a1.
in_sight:
        movem.l d3-d6,-(sp)
        movem.l O_X(a3),d0-d2
        bsr     to_view
        move.l  radius,d1
        add.l   d1,d2
        bmi.s   .out
        move.l  d2,d0
        asr.l   #8,d0
        cmp.l   d1,d0
        bgt.s   .out
        bsr.s   .beside
        bne.s   .out
        moveq   #0,d0
.out    movem.l (sp)+,d3-d6
        rts
.beside add.l   d1,d2                   ; |x| - radius <= z + radius
        move.l  place,d0
        bpl.s   .right
        neg.l   d0
.right  cmp.l   d2,d0
        bgt.s   .no
        move.l  place+4,d0
        bpl.s   .down
        neg.l   d0
.down   cmp.l   d2,d0
        bgt.s   .no
        moveq   #0,d0
        rts
.no     moveq   #1,d0
        rts

; DOS: 0x56C06; record: flight.md#objects
; a3 = a craft, d0.w = its number
craft:  movem.l d3-d7/a2/a4-a5,-(sp)
        move.w  d0,d7
        movem.l O_X(a3),d0-d2
        bsr     to_view
        move.l  O_CRAFT(a3),a5
        move.l  a5,craft_now
        move.l  place,C_PX(a5)
        move.l  place+4,C_PY(a5)
        move.l  d2,C_PZ(a5)
        move.l  radius,d1
        move.l  d2,d0
        asr.l   #8,d0
        cmp.l   d1,d0
        bge.s   .out
        add.l   d1,d2
        ble.s   .out
        add.l   d1,d2                   ; |x| - radius < z + radius
        move.l  place,d0
        bpl.s   .right
        neg.l   d0
.right  cmp.l   d2,d0
        bge.s   .out
        move.l  place+4,d0
        bpl.s   .down
        neg.l   d0
.down   cmp.l   d2,d0
        bge.s   .out
        bsr     orient
        bsr     lamps
        move.w  d7,d0
        bsr     ship
        clr.w   lamps_n
        move.w  #1,in_world
.out    movem.l (sp)+,d3-d7/a2/a4-a5
        rts

; The explosions of a frame, for `lamps`: the original looks at all objects for each craft
blasts_find:
        lea     objects,a3
        lea     blasts,a0
        moveq   #0,d1
        moveq   #OBJECTS_MOST-1,d0
.object cmp.b   #$d,O_KIND(a3)
        bne.s   .next
        tst.b   O_TYPE(a3)
        beq.s   .next
        cmp.w   #BLASTS_MOST,d1
        bhs.s   .next
        move.l  a3,(a0)+
        addq.w  #1,d1
.next   lea     O_BYTES(a3),a3
        dbra    d0,.object
        move.w  d1,blasts_n
        rts

; DOS: 0x57158; record: flight.md#lights
; a3 = a craft: the explosions near it, at most 8, as lights in its model's units to `lamps_now`.  Uses d3-d6, a2.
lamps:  move.w  blasts_n,d0
        bne.s   .some
        clr.w   lamps_n
        rts
.some   movem.l d7/a4-a6,-(sp)
        moveq   #0,d0
        move.b  O_TYPE(a3),d0
        lea     models,a0
        move.l  (a0,d0.w*4),d0
        beq     .none
        move.l  d0,a0
        move.w  P_SHIFT(a0),d6
        move.l  #$4000,d5               ; how far they reach
        tst.w   d6
        beq.s   .near
        lsl.l   d6,d5
.near   lea     blasts,a4
        lea     lamps_now,a2
        move.w  blasts_n,d7
        clr.w   lamps_n
        bra     .next
.blast  move.l  (a4)+,a5
        movem.l O_X(a5),d0-d2
        sub.l   O_X(a3),d0
        sub.l   O_Y(a3),d1
        sub.l   O_Z(a3),d2
        movem.l d0-d2,lamp_way
        bsr     distance
        cmp.l   d5,d0
        bhs     .next
        lea     O_R0(a3),a0
        bsr     .part
        move.l  d0,(a2)+
        lea     O_R1(a3),a0
        bsr     .part_raw
        neg.l   d0
        bsr     .scale
        move.l  d0,(a2)+
        lea     O_R2(a3),a0
        bsr     .part
        move.l  d0,(a2)+
        moveq   #0,d1
        move.b  O_STATE(a5),d1
        subq.b  #2,d1
        moveq   #$10,d0
        move.b  O_TYPE(a5),d2
        cmp.b   #$83,d2
        beq.s   .small
        cmp.b   #$84,d2
        beq.s   .small
        cmp.b   #$7f,d2
        blo.s   .shines
        cmp.b   #$82,d2
        bhi.s   .shines
        cmp.b   #9,d1
        bhi.s   .size
        move.w  .large_ones(pc,d1.w*2),d0
.size   moveq   #0,d1
        move.b  O_SIZE(a5),d1
        cmp.w   #4,d1
        blo.s   .shines
        addq.w  #4,d1
        lsr.w   #2,d1
        mulu.w  d1,d0
        bra.s   .shines
.small  cmp.b   #3,d1
        bhi.s   .shines
        move.w  .small_ones(pc,d1.w*2),d0
.shines move.l  d0,(a2)+
        addq.w  #1,lamps_n
        cmp.w   #8,lamps_n
        bhs.s   .none
.next   dbra    d7,.blast
.none   movem.l (sp)+,d7/a4-a6
        rts
.small_ones
        dc.w    $18,$30,$20,$10
.large_ones
        dc.w    $c0,$140,$1e0,$140,$140,$140,$140,$c0,$60,$30
.part   bsr.s   .part_raw
.scale  tst.w   d6
        beq.s   .twice
        move.w  d6,d1
        subq.w  #1,d1
        asr.l   d1,d0
        rts
.twice  add.l   d0,d0
        rts
.part_raw                               ; `lamp_way`, 32 bits wide, along the axis a0
        lea     lamp_way,a1
        moveq   #0,d0
        moveq   #3-1,d2
.along  move.w  (a0)+,d1
        ext.l   d1
        muls.l  (a1)+,d1
        add.l   d1,d0
        dbra    d2,.along
        HELD    d0
        swap    d0
        ext.l   d0
        rts

; DOS: 0x15AF0; record: flight.md#arithmetic
; d0.l, d1.l, d2.l = a place: about how far off, in d0
distance:
        tst.l   d0
        bpl.s   .x
        neg.l   d0
.x      tst.l   d1
        bpl.s   .y
        neg.l   d1
.y      tst.l   d2
        bpl.s   .z
        neg.l   d2
.z      cmp.l   d1,d0
        ble.s   .not_x
        cmp.l   d2,d0
        ble.s   .is_z
        bra.s   .sum
.not_x  cmp.l   d0,d1
        ble.s   .is_z
        cmp.l   d2,d1
        ble.s   .is_z
        exg     d0,d1
        bra.s   .sum
.is_z   exg     d0,d2
.sum    asr.l   #2,d1
        asr.l   #2,d2
        add.l   d1,d0
        add.l   d2,d0
        rts

; DOS: 0x1B0A8; record: flight.md#models
; a0 = a list of meshes, d0.l = how far off, d1.w = [EB734]: the mesh in a0.  Uses d0-d2, a1.
mesh_for:
        move.w  finer,d2
        bpl.s   .near
        asr.l   #1,d0
        moveq   #0,d2
.near   cmp.l   (a0),d0
        ble.s   .found
        addq.l  #8,a0
        bra.s   .near
.found  move.l  4(a0),a1
        tst.w   d2
        beq.s   .this
        cmp.l   #$7fffffff,(a0)
        beq.s   .this
        move.l  a1,d0
        beq.s   .this
        moveq   #-2,d0                  ; the next coarser one, if it has many faces
        and.b   G_KIND(a1),d0
        cmp.b   #$40,d0
        beq.s   .next
        moveq   #0,d0
        move.b  G_FACES(a1),d0
        cmp.w   d1,d0
        bls.s   .this
.next   move.l  12(a0),a1
.this   move.l  a1,a0
        rts

; DOS: 0x1AFF0; record: flight.md#models
; a2 = a component, d0.l = how deep its model is: its mesh in a0.  Uses d0-d2, a1.
component_mesh:
        lea     K_MIDDLE(a2),a0
        move.w  fewer,-(sp)
        tst.w   K_LIKE(a2)
        beq.s   .middle
        lea     K_OWN(a2),a0
        move.w  #4,(sp)
.middle move.l  d0,-(sp)
        bsr.s   middle
        add.l   (sp)+,d0
        move.w  (sp)+,d1
        move.l  K_MESHES(a2),a0
        bra.s   mesh_for
; half of how deep the place a0 of a model is, in d0
middle: movem.w in_view+12,d1-d2
        move.w  (a0)+,d0
        muls.w  d1,d0
        muls.w  (a0)+,d2
        add.l   d2,d0
        move.w  in_view+16,d1
        muls.w  (a0)+,d1
        add.l   d1,d0
        HELD    d0
        swap    d0
        ext.l   d0
        asr.l   #1,d0
        rts

; DOS: 0x56D1E, 0x1BAB4; record: flight.md#objects
; a3 = a thing of one mesh
thing:  moveq   #0,d0
        move.b  O_TYPE(a3),d0
        lea     thing_meshes,a0
        move.l  (a0,d0.w*4),d1
        bne.s   .own
        lea     models,a0
        move.l  (a0,d0.w*4),d1
        beq.s   .none
        move.l  d1,a0
        move.l  P_COMPONENTS(a0),a0
        move.l  K_MESHES(a0),d1
.own    move.l  d1,a0
        move.l  place+8,d0
        move.w  fewer,d1
        bsr     mesh_for
        move.l  a2,-(sp)
        bsr     mesh_send
        move.l  (sp)+,a2
.none   rts

; ------------------------------------------------------------- a ship

; DOS: 0x1B12C, 0x1B414; record: flight.md#models
; a3 = an object or a shot, d0.w = its number.  Uses d3-d7, a2, a4-a5.
ship:   move.w  d0,d7
        clr.w   colour_set
        cmp.w   #SHOT,d7
        bhs.s   .shot
        moveq   #0,d0
        move.b  O_SET(a3),d0
        cmp.w   #2,d0
        bhi.s   .shot
        move.w  d0,colour_set
.shot   moveq   #0,d0
        move.b  O_TYPE(a3),d0
        lea     models,a0
        move.l  (a0,d0.w*4),d0
        beq     .done
        move.l  d0,a4                   ; the model
        move.l  place+8,d6
        cmp.l   P_FAR(a4),d6
        bge     .done
        move.l  P_TREES(a4),a0
        move.w  P_LEVELS(a4),d0
        beq     .done
        subq.w  #1,d0
.level  move.l  (a0)+,d1
        move.l  (a0)+,a2                ; its tree
        cmp.l   d6,d1
        dblt    d0,.level
        movem.l camera,d0-d2            ; the eye in the model's space, halved until it has 16 bits
        sub.l   O_X(a3),d0
        sub.l   O_Y(a3),d1
        sub.l   O_Z(a3),d2
        add.l   d0,d0
        add.l   d1,d1
        add.l   d2,d2
        movem.l d0-d2,-(sp)
        moveq   #0,d5
        moveq   #3-1,d4
.side   move.l  (sp,d4.w*4),d3
        swap    d3
        tst.w   d3
        bpl.s   .ahead
        neg.w   d3
.ahead  add.w   d3,d3
        or.w    d3,d5
        dbra    d4,.side
        moveq   #1,d4                   ; how often
        bfffo   d5{16:16},d3
        neg.w   d3
        add.w   #32,d3
        beq.s   .once
        move.w  d3,d4
.once   movem.l (sp)+,d0-d2
        asr.l   d4,d0
        asr.l   d4,d1
        asr.l   d4,d2
        movem.w d0-d2,eye_way
        subq.w  #1,d4
        sub.w   P_SHIFT(a4),d4
        move.w  d4,d6                   ; the planes' places are shifted by this
        move.w  d0,d3
        move.w  d1,d4
        move.w  d2,d5
        lea     eye,a1
        lea     O_R0(a3),a0
        ROW     a0,d3,d4,d5
        swap    d0
        move.w  d0,(a1)+
        lea     O_R1(a3),a0
        ROW     a0,d3,d4,d5
        swap    d0
        neg.w   d0
        move.w  d0,(a1)+
        lea     O_R2(a3),a0
        ROW     a0,d3,d4,d5
        swap    d0
        move.w  d0,(a1)+
        clr.w   on_stack
        lea     found,a5
        bsr.s   tree
        move.l  a5,d5
        sub.l   #found,d5
        lsr.w   #1,d5
        beq.s   .done
        bsr     components
.done   clr.w   colour_set
        rts

; DOS: 0x1B414; record: flight.md#models
; a2 = a tree of the model a4, d6.w = the planes' shift: its components from the nearest to the farthest, as
; far as they are near enough, to a5 on.  Uses d0-d5, a0-a2.
tree:   move.l  sp,tree_stack
        movem.w eye,d3-d5
.node   tst.l   N_BEFORE(a2)
        beq.s   .leaf
        movem.w N_PLACE(a2),d0-d2       ; from the plane to the eye
        tst.w   d6
        bmi.s   .far
        asr.l   d6,d0
        asr.l   d6,d1
        asr.l   d6,d2
        neg.w   d0
        neg.w   d1
        neg.w   d2
        add.w   d3,d0
        add.w   d4,d1
        add.w   d5,d2
        bra.s   .side
.far    move.l  d3,-(sp)
        move.w  d6,a0
        neg.w   d6
        asr.w   d6,d3
        sub.w   d0,d3
        move.w  d3,d0
        move.w  d4,d3
        asr.w   d6,d3
        sub.w   d1,d3
        move.w  d3,d1
        move.w  d5,d3
        asr.w   d6,d3
        sub.w   d2,d3
        move.w  d3,d2
        move.w  a0,d6
        move.l  (sp)+,d3
.side   move.l  a2,a0
        muls.w  (a0)+,d0
        muls.w  (a0)+,d1
        muls.w  (a0)+,d2
        cmp.l   tree_stack,sp
        bne.s   .inner
        move.w  d1,on_stack             ; [esp+0xC] of 0x1B690
.inner  add.l   d1,d0
        add.l   d2,d0
        bmi.s   .behind
        move.l  N_BEHIND(a2),-(sp)
        move.l  N_BEFORE(a2),a2
        bra.s   .node
.behind move.l  N_BEFORE(a2),-(sp)
        move.l  N_BEHIND(a2),a2
        bra.s   .node
.leaf   move.w  N_BEHIND(a2),d2
        move.w  d2,d0
        mulu.w  #K_BYTES,d0
        move.l  P_COMPONENTS(a4),a2
        add.l   d0,a2
        moveq   #0,d0
        tst.w   K_LIKE(a2)
        beq.s   .depth
        cmp.w   #1,finer
        bne.s   .own
        move.l  K_MESHES(a2),a0
        cmp.l   #$7fffffff,(a0)
        beq.s   .next
.own    lea     K_OWN(a2),a0
        move.w  d2,-(sp)
        bsr     middle
        move.w  (sp)+,d2
.depth  add.l   place+8,d0
        tst.w   finer
        bpl.s   .near
        asr.l   #1,d0
.near   cmp.l   K_FAR(a2),d0
        bgt.s   .next
        cmp.l   #found+2*FOUND_MOST,a5
        bhs.s   .next
        move.w  d2,(a5)+
.next   cmp.l   tree_stack,sp
        beq.s   .done
        move.l  (sp)+,a2
        bra     .node
.done   rts

; DOS: 0x1B690; record: flight.md#models
; a3 = the object, d7.w = its number, a4 = its model, d5.w = how many components are in `found`.
; Uses d3-d6, a2, a5.
components:
        move.w  target,-(sp)
        clr.w   marked
        move.w  d7,surface_of
        cmp.w   second_target,d7
        bne.s   .other
        move.w  d7,target
        move.w  #1,marked
.other  cmp.w   #2,P_SHIFT(a4)
        bne.s   .near
        add.w   #$7000,surface_of
.near   move.w  eye_way+4,d6            ; what a glow's angle begins with: see flight.md
        lea     found,a5
        subq.w  #1,d5
.component
        move.w  (a5)+,d4
        move.w  d4,component
        move.w  d4,d0
        mulu.w  #K_BYTES,d0
        move.l  P_COMPONENTS(a4),a2
        add.l   d0,a2
        cmp.w   #2,marked
        bne.s   .no_mark
        clr.w   marked
.no_mark
        tst.w   marked
        bne.s   .aimed
        move.w  aim,d0
        cmp.w   d0,d4
        beq.s   .mark
        cmp.w   P_PARTS(a4),d0
        bhs.s   .aimed
        move.w  K_LIKE(a2),d1
        beq.s   .aimed
        cmp.w   #1,d1
        bne.s   .like
        cmp.w   #1,K_KIND(a2)
        bne.s   .aimed
.like   mulu.w  #K_BYTES,d0
        move.l  P_COMPONENTS(a4),a0
        add.l   d0,a0
        cmp.w   K_LIKE(a0),d1
        bne.s   .aimed
        move.w  K_KIND(a2),d1
        cmp.w   K_KIND(a0),d1
        bne.s   .aimed
.mark   move.w  #2,marked
.aimed  clr.w   part_turned
        cmp.w   #$20,d7
        bhs.s   .whole
        move.l  craft_now,a0
        tst.b   C_LOST(a0,d4.w)
        bne     .next
        tst.w   K_TURNS(a2)
        beq.s   .whole
        moveq   #0,d0
        move.b  C_TURN(a0,d4.w),d0
        beq.s   .whole
        lsl.w   #8,d0
        bsr     part_turn
.whole  move.w  marks_on,-(sp)
        move.w  target,-(sp)
        cmp.w   #SHOT,d7
        bhs.s   .marks
        cmp.b   #$11,O_TYPE(a3)
        bne.s   .marks
        cmp.w   #2,K_KIND(a2)
        bne.s   .marks
        clr.w   marks_on
        tst.b   O_BARE(a3)
        bne.s   .marks
        move.w  #1,marks_on
.marks  move.w  target,d0
        cmp.w   #$ffff,d0
        beq.s   .shown
        cmp.w   #2,marked
        bne.s   .shown
        btst    #9,d0
        beq.s   .shown
        move.w  surface_of,target
.shown  move.l  place+8,d0
        bsr     component_mesh
        move.l  a2,-(sp)
        bsr     mesh_send
        move.l  (sp)+,a2
        move.w  (sp)+,target
        move.w  (sp)+,marks_on
        tst.w   part_turned
        beq.s   .stands
        bsr     part_restore
.stands cmp.w   #3,K_KIND(a2)
        bne.s   .next
        cmp.w   #$20,d7
        bhs.s   .next
        bsr.s   glow
.next   dbra    d5,.component
        move.w  (sp)+,target
        rts

; DOS: in 0x1B690; record: flight.md#models
; The glow of an engine: a3 = the craft, a4 = its model, d6 = the angle until now, it changes
glow:   move.l  craft_now,a0
        move.w  P_PARTS(a4),d0
        moveq   #0,d1
        move.b  C_LOST(a0,d0.w),d1
        lea     glows,a0
        move.w  (a0,d1.w*2),d3
        bpl.s   .none
        cmp.w   #$ff00,d3
        bhs.s   .none
        tst.w   on_stack
        bne.s   .known
        bsr     turned
        move.w  d0,d6
        move.w  #1,on_stack
.known  add.w   O_ROLL(a3),d6
        move.w  d3,d0
        move.w  #$100,d1
        move.w  d6,d2
        bra.s   sprite_lower
.none   rts

; DOS: in 0x10390 and 0x54710; record: flight.md#sprites
; How a flat picture is turned: by the axis that lies more across the view; in d0.w.  Uses d1-d2, a0.
turned: movem.w in_view+12,d0-d1
        tst.w   d0
        bpl.s   .right
        neg.w   d0
.right  tst.w   d1
        bpl.s   .front
        neg.w   d1
.front  lea     in_view,a0
        cmp.w   d1,d0
        blt.s   .this
        addq.l  #2,a0
.this   move.w  6(a0),d0
        move.w  (a0),d1
        bmi.s   .left
        bsr     atan
        neg.w   d0
        rts
.left   neg.w   d1
        bra     atan

; DOS: 0x106BC and what is before it in 0x1B690, 0x10390, 0x54710; record: flight.md#sprites
; A picture of `surface_of` at `place`: d0.w = which, d1.w = its size, d2.w = its angle; it waits until all
; objects are there.  Uses d0-d2, a0-a1.
sprite_lower:                           ; glows and shots are a line lower
        lea     VIEW_CY*2.w,a1
        bra.s   sprite_any
sprite: lea     VIEW_H.w,a1
sprite_any:
        movem.l d3-d6,-(sp)
        move.w  d0,d3
        move.w  d1,d4
        move.w  d2,d5
        move.l  place+8,d1
        bmi.s   .none
        move.l  place,d0
        bsr     divide
        add.l   #VIEW_CX,d0
        move.l  d0,d6
        bsr.s   .outside
        bne.s   .none
        move.l  place+4,d0
        move.l  place+8,d1
        bsr     project_y
        bsr.s   .outside
        bne.s   .none
        neg.w   d0                      ; counted from below
        add.w   a1,d0
        move.w  sprites_n,d1
        cmp.w   #SPRITES_MOST,d1
        bhs.s   .none
        addq.w  #1,sprites_n
        lsl.w   #4,d1
        lea     sprites,a0
        add.w   d1,a0
        move.w  surface_of,(a0)+
        move.w  d3,(a0)+
        move.w  d4,(a0)+
        move.w  d6,(a0)+
        move.w  d0,(a0)+
        move.w  d5,(a0)+
        move.l  place+8,(a0)
.none   movem.l (sp)+,d3-d6
        rts
.outside                                ; does d0.l need more than 16 bits, and one?
        move.l  d0,d1
        swap    d1
        tst.w   d1
        beq.s   .inside
        addq.w  #1,d1
.inside rts

; DOS: 0x10390; record: flight.md#sprites
; a3 = an object that is a picture, or a part of a model, by its state.  Uses d0-d2, a0-a2.
picture_of:
        moveq   #0,d0
        move.b  O_TYPE(a3),d0
        moveq   #0,d1
        move.b  O_STATE(a3),d1
        cmp.b   #$59,d0
        beq.s   .part
        move.w  d0,d2
        mulu.w  #T_BYTES,d2
        lea     types,a0
        move.l  T_STATES(a0,d2.l),d2
        beq.s   .none
        move.l  d2,a0
        move.w  (a0,d1.w*2),d1
        bra.s   .shown
.none   rts
.part   lsr.w   #1,d1                   ; it broke off: of which ship, and which
        move.b  O_WHOSE(a3),d0
        cmp.b   #$59,d0
        bne.s   .shown
        addq.w  #1,refused
        rts
.shown  cmp.w   #$ff00,d1
        bhs.s   .none
        tst.w   d1
        bpl.s   .component
        bsr     turned_keep
        move.w  d0,d2
        move.w  d1,d0
        moveq   #0,d1
        move.b  O_SIZE(a3),d1
        lsl.w   #6,d1
        bne.s   .sized
        move.w  #$100,d1
        bra     sprite
.sized  cmp.w   #$100,d1
        blo     sprite
        add.w   #$100,d1
        bra     sprite
.component
        lea     models,a0
        move.l  (a0,d0.w*4),d2
        beq.s   .none
        move.l  d2,a0
        cmp.w   P_PARTS(a0),d1
        bhs.s   .none
        move.l  a2,-(sp)
        move.w  marks_on,-(sp)
        move.w  d1,component
        mulu.w  #K_BYTES,d1
        move.l  P_COMPONENTS(a0),a2
        add.l   d1,a2
        cmp.w   #$11,d0
        bne.s   .marks
        cmp.w   #2,K_KIND(a2)
        bne.s   .marks
        clr.w   marks_on
        tst.b   O_BARE(a3)
        bne.s   .marks
        move.w  #1,marks_on
.marks  move.l  place+8,d0
        bsr     component_mesh
        bsr     mesh_send
        move.w  (sp)+,marks_on
        move.l  (sp)+,a2
        rts

turned_keep:                            ; as `turned`, but d1 stays
        move.w  d1,-(sp)
        bsr     turned
        move.w  (sp)+,d1
        rts

; DOS: 0x54710; record: flight.md#sprites
; a3 = `shot_object` as a shot is, d7 = the shot's number.  Uses d0-d2, a0-a1.
shot:   moveq   #0,d0
        move.b  O_TYPE(a3),d0
        moveq   #0,d1
        move.b  O_STATE(a3),d1
        mulu.w  #T_BYTES,d0
        lea     types,a0
        move.l  T_STATES(a0,d0.l),d0
        beq.s   .model
        move.l  d0,a0
        move.w  (a0,d1.w*2),d1
        cmp.w   #$ff00,d1
        bhs.s   .none
        tst.w   d1
        bpl.s   .mesh
        bsr.s   turned_keep
        move.w  d0,d2
        move.w  d1,d0
        move.w  #$100,d1
        bra     sprite_lower
.mesh   addq.w  #1,refused
.none   rts
.model  tst.w   d1
        bne.s   .none
        movem.l d3-d7/a2/a4-a5,-(sp)
        move.w  surface_of,d0
        bsr     ship
        movem.l (sp)+,d3-d7/a2/a4-a5
        rts

; ------------------------------------------------------------- moving parts

; DOS: 0x2759C; record: flight.md#moving-parts
; a2 = a component, d0.w = the angle: the model's axes, its light and its place are turned about
; the component's own axis; `part_restore` puts them back.
part_turn:
        movem.l d3-d7/a2-a4,-(sp)
        move.w  d0,d3
        lea     in_view,a0
        lea     part_kept,a1
        moveq   #(12*2+3*4)/4-1,d1      ; `place` is behind `in_view`
.keep   move.l  (a0)+,(a1)+
        dbra    d1,.keep
        movem.w K_AXIS(a2),d0-d2
        bsr     turning
        lea     K_POINT(a2),a4          ; the point less the turned point
        lea     turner,a0
        lea     part_way,a1
        moveq   #3-1,d7
.point  moveq   #0,d6
        moveq   #0,d5
.part   move.l  (a4,d5.w*4),d0
        neg.l   d0
        move.w  d5,d4
        mulu.w  #6,d4
        FAR15   d0,<(a0,d4.w)>,d1,d2
        add.l   d1,d6
        addq.w  #1,d5
        cmp.w   #3,d5
        bne.s   .part
        moveq   #3-1,d0
        sub.w   d7,d0
        add.l   (a4,d0.w*4),d6
        move.l  d6,(a1)+
        addq.l  #2,a0
        dbra    d7,.point
        movem.l part_way,d0-d2
        lea     in_view,a0
        lea     place,a1
        moveq   #3-1,d7
.place  FAR15   d0,(a0)+,d3,d5
        FAR15   d1,(a0)+,d4,d5
        add.l   d4,d3
        FAR15   d2,(a0)+,d4,d5
        add.l   d4,d3
        add.l   d3,(a1)+
        dbra    d7,.place
        lea     part_kept,a0            ; the axes and the light: they are behind them
        lea     in_view,a1
        moveq   #4-1,d7
.axis   movem.w (a0)+,d3-d5
        lea     turner,a3
        moveq   #3-1,d2
.row    ROW     a3,d3,d4,d5
        swap    d0
        move.w  d0,(a1)+
        dbra    d2,.row
        dbra    d7,.axis
        tst.b   object_new
        bne.s   .new
        move.b  #1,object_new
.new    move.w  #1,part_turned
        movem.l (sp)+,d3-d7/a2-a4
        rts

; DOS: 0x28100; record: flight.md#moving-parts
part_restore:
        lea     part_kept,a0
        lea     in_view,a1
        moveq   #(12*2+3*4)/4-1,d1
.back   move.l  (a0)+,(a1)+
        dbra    d1,.back
        tst.b   object_new
        bne.s   .new
        move.b  #1,object_new
.new    rts

; ------------------------------------------------------------- the target

; DOS: 0x603EC, 0x447F8; record: flight.md#target
; A frame round the target when it is too far away to be seen well.
pointer:
        move.w  target_framed,d7
        cmp.w   #$ffff,d7
        beq     .none
        tst.w   pointer_on
        beq     .none
        move.w  view_kind,d0
        beq.s   .front
        cmp.w   #$13,d0
        bne     .none
.front  move.w  player,d0
        cmp.w   player_object,d0
        bne     .refused
        mulu.w  #O_BYTES,d0
        lea     objects,a3
        add.l   d0,a3
        move.w  d7,d0
        bsr     object_place
        bmi     .refused
        sub.l   O_X(a3),d0
        sub.l   O_Y(a3),d1
        sub.l   O_Z(a3),d2
        movem.l d0-d2,-(sp)
        bsr     angles
        moveq   #4,d5
        cmp.l   #$80000,d2
        blt.s   .near
        moveq   #8,d5
.near   movem.l (sp)+,d0-d2
        asr.l   d5,d0
        asr.l   d5,d1
        asr.l   d5,d2
        movem.w d0-d2,eye_way
        tst.b   O_TURNS(a3)
        beq.s   .kept
        moveq   #0,d4
        bsr     axes_make
.kept   lea     O_R1(a3),a0
        bsr     .along
        move.l  d0,d6                   ; how deep
        ble     .none
        lea     O_R0(a3),a0
        bsr     .along
        move.l  d6,d1
        bsr     divide
        add.l   #VIEW_CX,d0
        bmi     .none
        cmp.l   #VIEW_W,d0
        bgt     .none
        move.l  d0,d3
        lea     O_R2(a3),a0
        bsr     .along
        neg.l   d0
        move.l  d6,d1
        bsr     project_y
        tst.l   d0
        bmi     .none
        cmp.l   #VIEW_H,d0
        bgt     .none
        move.l  d0,d4
        cmp.w   #$20,d7
        bhs.s   .by_type
        move.w  d7,d0                   ; a craft: the mean of its class's sides
        mulu.w  #O_BYTES,d0
        lea     objects,a0
        move.l  O_CRAFT(a0,d0.l),a0
        moveq   #0,d0
        move.b  C_CLASS(a0),d0
        mulu.w  #CLASS_BYTES,d0
        lea     classes+$c7b98-$c7b84,a0
        add.l   d0,a0
        move.w  2(a0),d0
        add.w   4(a0),d0
        add.w   6(a0),d0
        ext.l   d0
        divs.w  #3,d0
        ext.l   d0
        moveq   #31,d1
        and.w   (a0),d1
        lsl.l   d1,d0
        bra.s   .large
.by_type
        moveq   #0,d0
        cmp.w   #SHOT,d7
        bhs.s   .of_shot
        move.w  d7,d1
        mulu.w  #O_BYTES,d1
        lea     objects,a0
        move.b  O_TYPE(a0,d1.l),d0
        bra.s   .typed
.of_shot
        move.w  d7,d1
        sub.w   #SHOT,d1
        mulu.w  #S_BYTES,d1
        lea     shots,a0
        move.b  S_TYPE(a0,d1.l),d0
.typed  mulu.w  #T_BYTES,d0
        lea     types,a0
        move.w  T_RADIUS(a0,d0.l),d0
        and.l   #$ffff,d0
.large  asr.l   d5,d0
        lsl.l   #8,d0                   ; [EB13C]
        divu.l  d6,d0
        moveq   #10,d1
        cmp.w   #$13,pointer_most
        bne.s   .limit
        moveq   #5,d1
.limit  cmp.w   d1,d0
        bgt     .none
        subq.l  #VIEW_W/$30/2,d3        ; 0x447F8: x, y; w, h
        subq.l  #200/$30/2,d4
        moveq   #VIEW_W/$30,d5
        moveq   #200/$30,d6
        move.l  d4,d0
        add.l   d6,d0
        bmi     .none
        move.l  d3,d0
        add.l   d5,d0
        bmi     .none
        cmp.l   #VIEW_W,d3
        bge     .none
        cmp.l   #VIEW_H,d4
        bge     .none
        lea     posts,a2                ; upright edges: x, the first line, lines
        move.l  d6,d2
        move.l  d4,d1
        bpl.s   .top
        add.l   d1,d2
        moveq   #0,d1
.top    move.l  d3,d0
        bsr     .post_left
        movem.l d1-d2,-(sp)
        subq.l  #2,d6
        move.l  d4,d1
        addq.l  #1,d1
        bpl.s   .inside
        add.l   d1,d6
        moveq   #0,d1
.inside move.l  d6,d2
        move.l  d3,d0
        addq.l  #1,d0
        bsr     .post_left
        move.l  d3,d0
        add.l   d5,d0
        cmp.l   #VIEW_W,d0
        bgt.s   .no_right
        bsr     .post
        addq.l  #1,d0
        cmp.l   #VIEW_W,d0
        bgt.s   .no_right
        movem.l (sp),d1-d2
        bsr     .post
.no_right
        addq.l  #8,sp
        move.l  a2,d1
        lea     posts,a0
        sub.l   a0,d1
        beq     .none
        SEND    #DO_POSTS
        moveq   #0,d0
        move.b  #$ce,d0
        SEND    d0
        move.l  #$200,d0
        SEND    d0
        moveq   #0,d0
        SEND    d0
        SEND    d0
        SEND    d0
        lsr.w   #2,d1
        move.w  d1,d2
        divu.w  #3,d1
        and.l   #$ffff,d1
        SEND    d1
        subq.w  #1,d2
.send   SEND    (a0)+
        dbra    d2,.send
.none   rts
.refused
        addq.w  #1,refused
        rts
.post_left
        tst.l   d0
        bpl.s   .post
        moveq   #0,d0
.post   tst.l   d2
        ble.s   .no_post
        movem.l d0-d2,(a2)
        lea     12(a2),a2
.no_post
        rts
.along  lea     eye_way,a1              ; each product is cut by itself
        moveq   #0,d0
        moveq   #3-1,d2
.product
        move.w  (a0)+,d1
        muls.w  (a1)+,d1
        add.l   d1,d1
        swap    d1
        ext.l   d1
        add.l   d1,d0
        dbra    d2,.product
        rts

; DOS: 0x196C0; record: flight.md#objects
; d0.w = an object or a shot: its place in d0-d2; N set if it is neither.  Uses a0.
object_place:
        tst.w   d0
        bmi.s   .point
        cmp.w   #SHOT,d0
        bhs.s   .shot
        mulu.w  #O_BYTES,d0
        lea     objects,a0
        movem.l O_X(a0,d0.l),d0-d2
        bra.s   .there
.shot   sub.w   #SHOT,d0
        mulu.w  #S_BYTES,d0
        lea     shots,a0
        movem.w S_X(a0,d0.l),d0-d2
        lsl.l   #8,d0
        lsl.l   #8,d1
        lsl.l   #8,d2
.there  move.w  #0,ccr
        rts
.point  move.w  #8,ccr                  ; a point of the mission
        rts
