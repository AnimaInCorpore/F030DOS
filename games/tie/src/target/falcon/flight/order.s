; Which of two meshes is nearer, when the DSP cannot say it: their boxes meet.  Target: MC68030.
; Record: flight.md#order.

; What `side` finds about one of the two
X_OBJECT        equ     0               ; the number of its surface, long
X_PART          equ     4               ; component, long
X_FACE          equ     8               ; long
X_HIGH          equ     12              ; the number's two bytes, words
X_LOW           equ     14
X_AT            equ     16              ; -> its object
X_TYPE          equ     20              ; word
X_RADIUS        equ     22              ; word
X_BYTES         equ     24

; DOS: 0x1BBF4, 0x52EA0; record: flight.md#order
; `scene_question` = the object, component and open face of both: 0 the first one is nearer, 1 the second
; one, in d0.  On which side of the open face of one of them the eye is, and the other object.
scene_ask:
        movem.l d2-d7/a2-a6,-(sp)
        tst.w   order_as_is             ; [D0E08]
        bne     .first
        lea     scene_question,a0
        lea     sides,a2
        bsr     side
        lea     sides+X_BYTES,a3
        exg     a2,a3
        bsr     side
        exg     a2,a3                   ; a2 = the first, a3 = the second
        move.w  X_HIGH(a2),d0
        bsr     .apart
        beq     .second
        move.w  X_HIGH(a3),d0
        bsr     .apart
        beq     .first
        moveq   #$20,d1
        tst.w   X_HIGH(a2)
        bne.s   .first_craft
        cmp.w   X_LOW(a2),d1
        bhi.s   .first_craft
        tst.w   X_HIGH(a3)
        bne.s   .no_first
        cmp.w   X_LOW(a3),d1
        bls     .second
.no_first
        clr.w   X_RADIUS(a2)
        bra.s   .joined
.first_craft
        tst.w   X_HIGH(a3)
        bne.s   .joined
        cmp.w   X_LOW(a3),d1
        bhi.s   .joined
        clr.w   X_RADIUS(a3)
.joined moveq   #2,d7                   ; are they joined to each other?
        exg     a2,a3
        bsr     .joins
        exg     a2,a3
        beq.s   .to_second
        moveq   #1,d7
        bsr     .joins
        beq.s   .to_first
        moveq   #0,d7
        cmp.w   #$70,X_HIGH(a2)
        beq.s   .to_first
        cmp.w   #$70,X_HIGH(a3)
        beq.s   .to_second
        move.w  X_RADIUS(a2),d0
        cmp.w   X_RADIUS(a3),d0
        bhi.s   .to_first
.to_second
        exg     a2,a3                   ; a2 = the one whose face is taken, a3 = the other one
.to_first
        move.l  X_AT(a2),a4
        move.l  X_AT(a3),a5
        movem.l O_X(a4),d0-d2
        movem.l O_X(a5),d3-d5           ; the other object and the eye from it
        sub.l   d0,d3
        sub.l   d1,d4
        sub.l   d2,d5
        movem.l camera,a0-a1/a6
        sub.l   d0,a0
        sub.l   d1,a1
        sub.l   d2,a6
        moveq   #14,d2                  ; halved until the first has 16 bits
        moveq   #0,d1
        move.l  d3,d0
        bsr     .size
        move.l  d4,d0
        bsr     .size
        move.l  d5,d0
        bsr     .size
        moveq   #1,d6
        bfffo   d1{16:16},d0
        neg.w   d0
        add.w   #32,d0
        beq.s   .once
        move.w  d0,d6
.once   asr.l   d6,d3
        asr.l   d6,d4
        asr.l   d6,d5
        lea     order_other,a5
        bsr     .in_model
        move.l  a0,d3
        move.l  a1,d4
        move.l  a6,d5
        asr.l   d6,d3
        asr.l   d6,d4
        asr.l   d6,d5
        lea     order_eye,a5
        bsr     .in_model
        addq.w  #1,d6
        cmp.w   #$70,X_HIGH(a2)
        bne.s   .fine
        subq.w  #2,d6
.fine   and.w   #31,d6
        tst.w   d7
        beq.s   .not_joined
        move.w  X_TYPE(a3),d0           ; two that belong together by the height of their joint
        bsr     .model
        move.w  P_1A(a0),d2
        asr.w   #1,d2
        cmp.w   (a1),d2
        bne.s   .not_joined
        move.w  X_TYPE(a2),d0
        bsr     .model
        move.w  P_14(a0),d2
        move.w  d2,d1
        asr.w   #1,d1
        cmp.w   4(a1),d1
        bne.s   .not_joined
        asr.w   d6,d2
        cmp.w   order_eye+4,d2
        ble     .mine
        bra     .other

.not_joined
        exg     a3,a4                   ; a3 = its object, a4 = the other one
        bsr     orient_keep
        move.l  O_CRAFT(a3),a5
        move.w  X_TYPE(a2),d0
        bsr     .model
        move.l  P_COMPONENTS(a0),a0
        move.l  X_PART(a2),d0
        move.l  X_FACE(a2),d7
        move.l  a2,-(sp)
        move.w  d0,d1
        mulu.w  #K_BYTES,d1
        lea     (a0,d1.l),a2
        lea     C_TURN(a5),a0
        move.b  (a0,d0.w),d0
        beq.s   .stands
        tst.w   K_TURNS(a2)
        beq.s   .stands
        lsl.w   #8,d0
        bsr     part_turn
.stands move.l  C_PZ(a5),d0
        bsr     component_mesh
        move.l  (sp)+,a2
        move.l  a0,d0
        beq     .other
        move.l  G_RAW(a0),a1
        moveq   #0,d0                   ; its last face at most
        move.b  4(a1),d0
        lea     $11(a1,d0.w),a0         ; the vertices
        subq.w  #1,d0
        cmp.w   d7,d0
        bls.s   .face
        move.w  d7,d0
.face   moveq   #0,d1
        move.b  2(a1),d1
        mulu.w  #12,d1
        lea     (a0,d1.l),a1
        lea     (a1,d0.w*8),a1          ; the face
        LE      6(a1),d0
        moveq   #0,d1
        move.b  1(a1,d0.w),d1           ; its first corner
        mulu.w  #6,d1
        add.l   d1,a0
        lea     order_other,a5
        moveq   #0,d4
        moveq   #0,d5
        moveq   #3-1,d3
.axis   move.l  a0,a6
.earlier
        LE      (a6),d0
        move.w  d0,d1
        clr.b   d1
        cmp.w   #$7f00,d1               ; as an earlier vertex has it
        bne.s   .value
        and.w   #$fe,d0
        mulu.w  #3,d0
        sub.l   d0,a6
        bra.s   .earlier
.value  asr.w   d6,d0
        LE      (a1)+,d1
        move.w  (a5)+,d2
        sub.w   d0,d2
        muls.w  d1,d2
        add.l   d2,d4
        move.w  order_eye-order_other-2(a5),d2
        sub.w   d0,d2
        muls.w  d1,d2
        add.l   d2,d5
        addq.l  #2,a0
        dbra    d3,.axis
        eor.l   d4,d5
        bpl.s   .other                  ; both are on the same side of it

.mine   cmp.l   #sides,a2
        beq.s   .first
        bra.s   .second
.other  cmp.l   #sides,a2
        beq.s   .second
.first  moveq   #0,d0
        bra.s   .done
.second moveq   #1,d0
.done   movem.l (sp)+,d2-d7/a2-a6
        rts

; Z set if a number d0.w means something that is no mesh of an object
.apart  cmp.w   #$10,d0
        beq.s   .is
        cmp.w   #$20,d0
        beq.s   .is
        cmp.w   #$30,d0
        beq.s   .is
        cmp.w   #$38,d0
        beq.s   .is
        cmp.w   #$78,d0
.is     rts

; Z set if a2 is a craft that is joined to a3.  Uses d0, a0.
.joins  cmp.w   #$20,X_LOW(a2)
        bhs.s   .not
        move.l  X_AT(a2),a0
        move.l  O_CRAFT(a0),a0
        move.w  C_3E(a0),d0
        cmp.w   X_LOW(a3),d0
        beq.s   .is
        cmp.w   X_OBJECT+2(a3),d0
        beq.s   .is
        cmp.b   #$12,C_61(a0)
        bne.s   .is
        cmp.b   #2,C_62(a0)
        bne.s   .is
        move.w  C_2C(a0),d0
        cmp.w   X_LOW(a3),d0
        rts
.not    moveq   #1,d0
        rts

.size   asr.l   d2,d0
        tst.w   d0
        bpl.s   .positive
        neg.w   d0
.positive
        or.w    d0,d1
        rts

; d3.w, d4.w, d5.w = a way in the world: in the model of the object a4 to a5.  Uses d0-d1, a3-a5: a3 stays.
.in_model
        move.l  a3,-(sp)
        lea     O_R0(a4),a3
        ROW     a3,d3,d4,d5
        swap    d0
        move.w  d0,(a5)+
        lea     O_R1(a4),a3
        ROW     a3,d3,d4,d5
        swap    d0
        neg.w   d0
        move.w  d0,(a5)+
        lea     O_R2(a4),a3
        ROW     a3,d3,d4,d5
        swap    d0
        move.w  d0,(a5)+
        move.l  (sp)+,a3
        rts

; d0.w = a type: its model in a0, its class in a1.  Uses d0.
.model  lea     models,a0
        move.l  (a0,d0.w*4),-(sp)
        mulu.w  #T_BYTES,d0
        lea     types,a0
        add.l   d0,a0
        moveq   #0,d0
        move.b  T_CLASS(a0),d0
        mulu.w  #CLASS_BYTES,d0
        lea     classes,a1
        add.l   d0,a1
        move.l  (sp)+,a0
        rts

; a0 = three longs of the question (it goes on): what they mean to a2.  Uses d0-d1, a1.
side:   move.l  (a0)+,d0
        move.l  d0,X_OBJECT(a2)
        move.l  (a0)+,X_PART(a2)
        move.l  (a0)+,X_FACE(a2)
        moveq   #0,d1
        move.b  d0,d1
        lsr.w   #8,d0
        move.w  d0,X_HIGH(a2)
        move.w  d1,X_LOW(a2)
        mulu.w  #O_BYTES,d1
        lea     objects,a1
        add.l   d1,a1
        move.l  a1,X_AT(a2)
        moveq   #0,d0
        move.b  O_TYPE(a1),d0
        cmp.b   #$59,d0
        bne.s   .whole
        move.b  O_WHOSE(a1),d0
.whole  move.w  d0,X_TYPE(a2)
        mulu.w  #T_BYTES,d0
        lea     types,a1
        move.w  T_RADIUS(a1,d0.l),X_RADIUS(a2)
        rts
