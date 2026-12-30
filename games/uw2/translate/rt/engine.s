; The 3D engine's most frequent commands and what the view's small parts need, by hand.  Two kinds:
;   whole      asmunits.WHOLE: a command of the engine, done here instead of translated.  It leaves
;              the same bytes in the PC's memory, and lock.py compares them
;   16 bits    asmunits.SHORTCUTS: shaded areas and pictures of objects, for the page of 16-bit pixels
;              only (view16.s); views.py compares the pictures
; Target: MC68030.
;
; An engine command: SI (d4) is behind its number in the model, a2 = DS = ES the engine's data.  BX
; is the number, and it stays in AX when the next one is there, as in DOS.

ENGD    equ     $5fde0                  ; the engine's data, linear
EB      macro                           ; a byte and a word there
        \1.b    $7fff-\2(a2),\3
        endm
EW      macro
        \1.w    $7ffe-\2(a2),\3
        endm
ARGS    macro                           ; a0 = just behind the byte at SI: -(a0) reads on
        move.w  #$7fff,d7
        sub.w   d4,d7
        lea     1(a2,d7.w),a0
        endm
NEXT    macro                           ; the next command; \1 = bytes since this one's number, with the next one's
        move.w  d1,d0
        move.w  -(a0),d1
        ifle    \1-8
        addq.w  #\1,d4
        else
        add.w   #\1,d4
        endc
        jmp     ([tokens,d1.w*2])
        endm
CORNER  macro                           ; a1 = the word 0x14D0 of corner \1.w (8 times its number); d7 changes
        move.w  #$7ffe-$14d0,d7
        sub.w   \1,d7
        lea     (a2,d7.w),a1
        endm

AREAPT  macro                           ; a corner of an area: d0 d1 = x y, d3 brightness -> (a1)+; \1: outside
        cmp.w   #V16H-1,d1
        bhi     \1
        move.w  d0,(a1)+
        move.w  d1,(a1)+
        move.w  d3,(a1)+
        addq.l  #2,a1
        cmp.w   d4,d1
        bge   .g\@
        move.w  d1,d4
.g\@:  cmp.w   d5,d1
        blt   .l\@
        move.w  d1,d5
        lea     -8(a1),a4
.l\@:
        endm

; ---- corners --------------------------------------------------------------------------------
; Each has 8 bytes from 0x14D0 on: x, y, z and on which sides of the view it lies: 1 left, 2 right,
; 4 above, 8 below, 0x80 behind.
; Puts d1 d2 d6 = x y z there for corner d5, and goes on; a0 = the next command's number, SI is done.
; DOS: 0xCE48 and what follows its calls
corner_done:
        CORNER  d5
        move.w  d1,(a1)
        move.w  d2,-(a1)
        move.w  d6,-(a1)
        move.w  d6,g_bp
        move.w  d6,d7
        neg.w   d7
        bge   .behind
        moveq   #0,d0
        cmp.w   d7,d1
        blt   .left
        cmp.w   d6,d1
        ble   .across
        moveq   #2,d0
.across cmp.w   d6,d2
        bgt   .above
        cmp.w   d7,d2
        bge   .put
        addq.w  #8,d0
.put    move.b  d0,-(a1)
        move.w  d1,d0
        move.w  -(a0),d1
        jmp     ([tokens,d1.w*2])
.left   moveq   #1,d0
        bra   .across
.above  addq.w  #4,d0
        bra   .put
.behind move.w  #$81,d0                 ; z is not positive: both sides of everything, nearly
        cmp.w   d7,d1
        blt   .bleft
        move.w  #$82,d0
        bra   .bon
.bleft  cmp.w   d6,d1
        ble   .bon
        move.w  #$83,d0
.bon    cmp.w   d6,d2
        bgt   .babove
        addq.w  #8,d0
        bra   .put
.babove addq.w  #4,d0
        cmp.w   d7,d2
        bge   .put
        addq.w  #8,d0
        bra   .put

; 0x5B: a corner from three bytes, seen from the eye; then its number.  DOS: 0xA89D with 0xC8B2 and 0xC8F4
x_0a89d:
        ARGS
        move.l  #G-$19bb3,a1            ; what the program writes into 0xC8B2: how far to shift, and
        move.b  (a1),d3                 ; the eye
        move.b  -(a0),d1
        ext.w   d1
        lsl.w   #5,d1
        sub.w   -$08(a1),d1
        lsl.w   d3,d1
        move.b  -(a0),d6
        ext.w   d6
        lsl.w   #5,d6
        sub.w   -$14(a1),d6
        lsl.w   d3,d6
        move.b  -(a0),d2
        ext.w   d2
        lsl.w   #5,d2
        sub.w   -$20(a1),d2
        lsl.w   d3,d2
        moveq   #0,d5
        move.b  -(a0),d5
        lsl.w   #3,d5
        addq.w  #6,d4
        cmp.b   #$c5,-$4a(a1)           ; which of the two is at 0xC8F4
        bne   .free
        move.w  d1,d3                   ; the view is level
        EW      muls,$14b2,d3
        swap    d3
        move.w  d6,d0
        EW      muls,$14be,d0
        swap    d0
        add.w   d3,d0
        EW      muls,$14b6,d1
        swap    d1
        EW      muls,$14c2,d6
        swap    d6
        move.w  d6,d3
        add.w   d1,d6
        move.w  d0,d1
        asr.w   #1,d2
        bra     corner_done
.free   move.w  d1,d3
        EW      muls,$14b2,d3
        swap    d3
        move.w  d2,d0
        EW      muls,$14b8,d0
        swap    d0
        add.w   d0,d3
        move.w  d6,d0
        EW      muls,$14be,d0
        swap    d0
        add.w   d0,d3
        move.w  d3,$7ffe-$24c8(a2)
        move.w  d1,d7                   ; y -> a1
        EW      muls,$14b4,d7
        swap    d7
        move.w  d2,d0
        EW      muls,$14ba,d0
        swap    d0
        add.w   d0,d7
        move.w  d6,d0
        EW      muls,$14c0,d0
        swap    d0
        add.w   d0,d7
        EW      muls,$14c2,d6
        swap    d6
        EW      muls,$14b6,d1
        swap    d1
        add.w   d1,d6
        move.w  d3,d1
        EW      muls,$14bc,d2
        swap    d2
        move.w  d2,d3
        add.w   d2,d6
        move.w  d7,d2
        bra     corner_done

; 0x45, 0x43: a corner that lies so far from another along one axis, and the view is level.
; DOS: 0xB109, 0xB065
x_0b109:
        lea     $7ffe-$14be(a2),a3
        bra   along
x_0b065:
        lea     $7ffe-$14b2(a2),a3
along:  ARGS
        move.w  -(a0),d5
        move.w  -(a0),d0
        move.b  $7fff-$25e0(a2),d2
        lsl.w   d2,d0
        CORNER  d5
        move.w  (a1),d1
        move.w  -(a1),d2
        move.w  -(a1),d6
        move.w  d0,d3
        muls.w  (a3),d3
        swap    d3
        add.w   d3,d1
        muls.w  -4(a3),d0
        swap    d0
        move.w  d0,d3
        move.w  -(a0),d5
        CORNER  d5
        move.w  d1,(a1)
        move.w  d2,-(a1)
        moveq   #0,d0
        add.w   d3,d6
        bgt   .front
        move.w  #$80,d0
.front  move.w  d6,-(a1)
        move.w  d6,g_bp
        cmp.w   d6,d1
        ble   .right
        addq.w  #2,d0
.right  cmp.w   d6,d2
        ble   .above
        addq.w  #4,d0
.above  add.w   d6,d1
        bge   .left
        addq.w  #1,d0
.left   add.w   d6,d2
        bge   .below
        addq.w  #8,d0
.below  move.b  d0,-(a1)
        move.l  a2,a3
        NEXT    8

; 0x44: the same upwards.  DOS: 0xAEB8
x_0aeb8:
        ARGS
        move.w  -(a0),d3                ; from
        move.w  -(a0),d0
        move.b  $7fff-$25e0(a2),d2
        lsl.w   d2,d0
        asr.w   #1,d0
        CORNER  d3
        move.w  -(a0),d5                ; to
        move.w  (a1),d3
        move.w  -2(a1),d2
        add.w   d0,d2
        move.w  -4(a1),d6
        moveq   #-13,d0
        and.b   -5(a1),d0
        CORNER  d5
        move.w  d3,(a1)
        move.w  d2,-(a1)
        move.w  d6,-(a1)
        cmp.w   d6,d2
        ble   .notover
        add.w   d6,d2
        bge   .over
        or.b    #8,d0
.over   or.b    #4,d0
        bra   .put
.notover
        add.w   d6,d2
        bge   .put
        or.b    #8,d0
.put    move.b  d0,-(a1)
        add.w   #$14d7,d5
        move.w  d6,d3
        move.w  d4,d6
        addq.w  #6,d6
        move.w  d6,g_bp
        NEXT    8

; 0x46: the sum of two.  DOS: 0xB702
x_0b702:
        ARGS
        move.w  -(a0),d3
        CORNER  d3
        move.w  (a1),d1
        move.w  -(a1),d2
        move.w  -(a1),d6
        move.w  -(a0),d5
        CORNER  d5
        add.w   (a1),d1
        add.w   -(a1),d2
        add.w   -(a1),d6
        move.w  -(a0),d5
        addq.w  #8,d4
        bra     corner_done

; 0x01: a word goes to a place.  DOS: 0xA796
x_0a796:
        ARGS
        move.w  -(a0),d5
        move.w  #$7ffe,d7
        sub.w   d5,d7
        move.w  -(a0),(a2,d7.w)
        addq.w  #2,d5
        NEXT    6

; 0x55: a texture's place in expanded memory.  DOS: 0x110FE
x_110fe:
        ARGS
        move.w  -(a0),d5
        move.w  -(a0),d6
        move.w  d6,d0
        lsr.w   #2,d0
        add.b   $7fff-$e4cf(a2),d0
        cmp.b   $7fff-$e4ce(a2),d0
        ifd     FALCON
        beq.s   .there
        move.b  d0,$7fff-$e4ce(a2)
        movem.l d6/a0,-(a7)
        moveq   #0,d6
        move.b  d0,d6
        moveq   #3,d7
        bsr.s   ems_map
        movem.l (a7)+,d6/a0
.there
        else
        bne     R110fe                  ; INT 67 is the reference's
        endc
        and.w   #3,d6
        add.w   #12,d6
        lsl.w   #8,d6
        add.w   $7ffe-$e4d2(a2),d6      ; its segment
        add.w   d5,d5
        addq.w  #1,d5
        lsl.w   #2,d5
        move.w  #$7ffe-$c802,d7
        sub.w   d5,d7
        move.w  d6,(a2,d7.w)
        moveq   #0,d6                   ; DOS takes a byte from where that lies in the data, as if it were a segment
        move.w  #$c802,d6
        add.w   d5,d6
        lsl.l   #4,d6
        move.l  #G,a1
        sub.l   d6,a1
        moveq   #0,d6
        move.b  (a1),d6
        move.w  d6,$7ffe-$2696(a2)
        move.w  #$4fce,d1
        NEXT    6
; The segment of a picture: ax its number, the page in the upper four bits.  DOS: 0x1129E
x_1129e:
        move.w  d0,d6
        lsr.w   #8,d6
        lsr.w   #4,d6
        cmp.b   $7fff-$e4d1(a2),d6
        ifd     FALCON
        beq.s   .there
        move.b  d6,$7fff-$e4d1(a2)
        move.w  d6,d1
        moveq   #2,d7
        bsr.s   ems_map
.there
        else
        bne.s   .rts
        endc
        move.w  d0,d5
        move.b  #12,d2
        and.w   #$3ff,d0
        add.w   $7ffe-$e4d2(a2),d0
        add.w   #$800,d0
        addq.l  #4,a7
.rts    rts
        ifd     FALCON
; d6.w = one of the game's pages, d7.w = where in the frame.  As INT 67 with AH = 44: DX (d3) the handle.
; Changes d6 d7 a0
ems_map:
        movem.l d1-d2,-(a7)
        move.w  d6,d1
        move.w  d7,d2
        move.w  $7ffe-$e4d4(a2),d3
        bsr     page_of
        bcs.s   .bad
        bsr     slot_set
        movem.l (a7)+,d1-d2
        rts
.bad    illegal
        endc

; ---- faces ----------------------------------------------------------------------------------
; 0x3F: a flat or shaded area: how many corners and which.  They go to the list at 0x1BA, 8 bytes
; each.  DOS: 0xAAF3; it goes on at 0xAB2C
x_0aaf3:
        ARGS
        move.w  -(a0),d2
        lea     $8000-$1ba(a2),a1
        move.w  #$1ba,d5
        moveq   #0,d1                   ; on some corner's outside
        moveq   #-1,d3                  ; on every one's
        addq.w  #2,d4
.corner move.w  #$7ffe-$14d6,d7
        sub.w   -(a0),d7
        move.l  4(a2,d7.w),-(a1)        ; y, x
        move.l  (a2,d7.w),d0            ; its sides, z
        move.l  d0,-(a1)
        swap    d0
        or.b    d0,d1
        and.b   d0,d3
        addq.w  #2,d4
        addq.w  #8,d5
        subq.w  #1,d2
        bne   .corner
        tst.b   d3
        bne   .out
        move.b  d1,$7fff-$14ca(a2)
        move.b  d3,$7fff-$14cb(a2)
        move.w  d5,$7ffe-$1b6(a2)
        lsl.w   #8,d1
        jmp     L0ab2c
.out    clr.w   $7ffe-$25e4(a2)
        lsl.w   #8,d1
        move.b  d3,d1
        NEXT    2

; Textured faces: corners of 12 bytes at 0x1BA: x, y, z, sides, u, v.
; 0x51 and 0x50: four corners, a byte each; the whole texture.  DOS: 0xD178, 0xD170
x_0d178:
        move.w  #$20f,$7ffe-$c788(a2)
        bra   whole_texture
x_0d170:
        move.w  #$60,$7ffe-$c788(a2)
whole_texture:
        ARGS
        bsr     face_texture            ; a3 = its record
        move.w  (a3),d1
        subq.w  #1,d1
        rol.w   #8,d1                   ; its last column
        move.w  -2(a3),d2               ; and height
        lea     $8000-$1ba(a2),a1
        moveq   #-1,d6
        move.l  a4,-(a7)
        lea     .uv(pc),a4
        moveq   #4-1,d5
.corner moveq   #0,d0
        move.b  -(a0),d0
        lsl.w   #3,d0
        move.w  #$7ffe-$14d6,d7
        sub.w   d0,d7
        move.l  4(a2,d7.w),-(a1)
        move.w  2(a2,d7.w),d0
        move.w  d0,-(a1)
        move.b  1(a2,d7.w),d0
        move.w  d0,-(a1)
        or.b    d0,d3
        and.b   d0,d6
        moveq   #0,d0
        tst.b   (a4)+
        beq   .left
        move.w  d1,d0
.left   move.w  d0,-(a1)
        moveq   #0,d0
        tst.b   (a4)+
        beq   .top
        move.w  d2,d0
.top    move.w  d0,-(a1)
        dbra    d5,.corner
        move.l  (a7)+,a4
        addq.w  #8,d4
        move.w  #$1ba+4*12,d5
        moveq   #4,d2
        bra     face_done
.uv     dc.b    0,0,1,0,1,1,0,1
; the texture's number at -(a0) -> a3 = its record, g_bp; d3 = 0.  DOS: 0xD17E, 0xD28F
face_texture:
        move.w  -(a0),d0
        lsl.w   #3,d0
        add.w   #$c802,d0
        move.w  d0,$7ffe-$c7fe(a2)
        move.w  d0,g_bp
texture_there:
        move.w  #$1ba,$7ffe-$1b8(a2)
        move.w  #$7ffe,d7
        sub.w   d0,d7
        lea     (a2,d7.w),a3
        moveq   #0,d3
        rts
; 0x1B, 0x1A, 0x4F: corners by word, and for each where in the texture: bit 0 at its right side, 2 and more
; at its lower one.  DOS: 0xD282, 0xD27A, 0xD26F
x_0d282:
        move.w  #$60,$7ffe-$c788(a2)
        moveq   #4,d2
        bra   some_texture
x_0d27a:
        move.w  #$20f,$7ffe-$c788(a2)
        moveq   #4,d2
        bra   some_texture
x_0d26f:
        move.w  #$60,$7ffe-$c788(a2)
        moveq   #3,d2
some_texture:
        move.w  d2,$7ffe-$c78e(a2)
        ARGS
        bsr   face_texture
        lea     $8000-$1ba(a2),a1
        moveq   #-1,d6
        move.w  (a3),d1
        subq.w  #1,d1
        rol.w   #8,d1
        st      d1
        move.w  d2,d5
        subq.w  #1,d5
.corner move.w  #$7ffe-$14d6,d7
        sub.w   -(a0),d7
        move.l  4(a2,d7.w),-(a1)
        move.w  2(a2,d7.w),d0
        move.w  d0,-(a1)
        move.b  1(a2,d7.w),d0
        move.w  d0,-(a1)
        or.b    d0,d3
        and.b   d0,d6
        move.w  -(a0),d7
        moveq   #0,d0
        btst    #0,d7
        beq   .left
        move.w  d1,d0
.left   move.w  d0,-(a1)
        moveq   #0,d0
        cmp.b   #2,d7
        blt   .top
        move.w  -2(a3),d0
.top    move.w  d0,-(a1)
        addq.w  #4,d4
        dbra    d5,.corner
        addq.w  #4,d4
        move.w  d2,d5
        mulu.w  #12,d5
        add.w   #$1ba,d5
        bra   face_done
; 0x67, 0x59...: corners by word, with u and v as parts of the texture.  DOS: 0xD0EA, 0xD0DE, 0xD0FE, 0xD106
x_0d0ea:
        ARGS
        move.w  $7ffe-$c78c(a2),$7ffe-$c788(a2)
        move.w  $7ffe-$c7fe(a2),d0
        move.w  d0,g_bp
        bsr   texture_there
        bra   part_texture
x_0d106:
        ARGS
        move.w  #$20f,$7ffe-$c788(a2)
        bsr   face_texture
        addq.w  #2,d4
part_texture:
        move.w  -(a0),d2
        lea     $8000-$1ba(a2),a1
        moveq   #-1,d6
        move.w  d2,d5
        subq.w  #1,d5
.corner move.w  #$7ffe-$14d6,d7
        sub.w   -(a0),d7
        move.l  4(a2,d7.w),-(a1)
        move.w  2(a2,d7.w),d0
        move.w  d0,-(a1)
        move.b  1(a2,d7.w),d0
        move.w  d0,-(a1)
        or.b    d0,d3
        and.b   d0,d6
        move.w  -(a0),d0
        mulu.w  (a3),d0
        lsr.l   #8,d0
        move.w  d0,-(a1)
        move.w  -(a0),d0
        mulu.w  -2(a3),d0
        swap    d0
        move.w  d0,-(a1)
        addq.w  #6,d4
        dbra    d5,.corner
        addq.w  #4,d4
        move.w  d2,d5
        mulu.w  #12,d5
        add.w   #$1ba,d5
; The list is there: SI is behind the next command's number at -(a0), di (d5) behind the list, d2 corners,
; d3.b sides of some, d6.b of every one.  DOS: 0xD2EE, 0xD337
face_done:
        move.b  d3,$7fff-$14ca(a2)
        move.b  d6,$7fff-$14cb(a2)
        move.w  d5,$7ffe-$1b6(a2)
        move.l  a2,a3
        tst.w   $7ffe-$2690(a2)
        bne   .plain
        tst.b   d6
        bne   .out
        movem.l d2/d4-d5/a0,-(a7)
        move.w  g_bp,-(a7)
        move.w  #$1ba,d4
        move.w  $7ffe-$c7fe(a2),d1
        jsr     f0e345
        move.w  (a7)+,g_bp
        movem.l (a7)+,d2/d4-d5/a0
.out    moveq   #0,d2
        move.w  -(a0),d1
        jmp     ([tokens,d1.w*2])
.plain  subq.w  #2,d4                   ; a silhouette
        jmp     L0d303

; ---- the page of 16-bit pixels: shaded areas ------------------------------------------------
; Corners x, y at [0x415E], and the brightness of each at [0x55EE]; cx = how many.  DOS: 0x8FA6
x_08fa6:
        tst.b   v16(pc)
        beq   .rts
        cmp.w   #$bc7,G-(GFXC+$bc3+1)   ; what is behind can be seen: things16.s
        beq   .here
.rts    rts
.here   movem.l d0-d5/a2-a6,-(a7)
        lea     G-(GFXD+$415e+1),a0
        lea     G-(GFXD+$55ee+1),a3
        lea     area_points,a1
        move.w  d2,d6
        subq.w  #1,d6
        moveq   #127,d4                 ; the least line
        moveq   #0,d5                   ; the last, and where
.point  move.w  (a0),d0
        move.w  -(a0),d1
        subq.l  #2,a0
        move.w  (a3),d3
        subq.l  #2,a3
        AREAPT  .no
        dbra    d6,.point
        bra   area_edges
.no     movem.l (a7)+,d0-d5/a2-a6
        rts
; the same with x, y and brightness together at [0x415E]: after cutting.  DOS: 0x8FAC
x_08fac:
        tst.b   v16(pc)
        beq   .rts
        cmp.w   #$bc7,G-(GFXC+$bc3+1)
        beq   .here
.rts    rts
.here   movem.l d0-d5/a2-a6,-(a7)
        lea     G-(GFXD+$415e+1),a0
        lea     area_points,a1
        move.w  d2,d6
        subq.w  #1,d6
        moveq   #127,d4
        moveq   #0,d5
.point  move.w  (a0),d0
        move.w  -(a0),d1
        move.w  -(a0),d3
        subq.l  #2,a0
        AREAPT  .no
        dbra    d6,.point
        bra   area_edges
.no     movem.l (a7)+,d0-d5/a2-a6
        rts
; d2 corners of 8 bytes: x, y, brightness; a1 behind them, d4 the least line, d5 the greatest, a4 a corner there
area_edges:
        SYNC16
        lea     area_points,a2
        move.l  (a2),(a1)               ; the first again
        move.l  4(a2),4(a1)
        lea     area_rows,a6
        lea     (a6,d4.w*8),a0
        lea     (a6,d5.w*8),a1
        move.l  a0,area_first
        move.l  a1,area_last
        move.w  d4,area_line
        move.l  #1000<<16|$fc18,d0
        bra   .in
.clear  move.l  d0,(a0)
        addq.l  #8,a0
.in     cmp.l   a1,a0
        bne   .clear
        move.w  (a4),d0                 ; the last line: only that corner
        move.w  d0,(a1)+
        move.w  d0,(a1)+
        move.w  4(a4),d0
        move.w  d0,(a1)+
        move.w  d0,(a1)
        subq.w  #1,d2
        move.w  d2,area_left
.edge   move.l  a2,a3                   ; from the greater line a3 to the lesser a4
        addq.l  #8,a2
        move.l  a2,a4
        move.w  2(a3),d6
        sub.w   2(a4),d6
        beq     .level
        bpl   .down
        exg     a3,a4
        neg.w   d6
.down   ext.l   d6
        move.w  (a4),d4
        sub.w   (a3),d4
        beq   .upright
        swap    d4
        clr.w   d4
        asr.l   #1,d4
        divs.l  d6,d4
        add.l   d4,d4
.uon    move.l  d4,d5
        swap    d5
        move.w  4(a4),d7
        sub.w   4(a3),d7
        beq   .even
        swap    d7
        clr.w   d7
        asr.l   #1,d7
        divs.l  d6,d7
        add.l   d7,d7
.eon    move.l  d7,d6
        swap    d7
        move.w  2(a3),d0
        lea     (a6,d0.w*8),a0          ; just behind the first line's
        move.w  2(a4),d0
        lea     (a6,d0.w*8),a1          ; the last one's
        move.w  (a3),d1
        move.w  4(a3),d3
        move.w  #$8000,d0
        move.w  d0,d2
.line   add.w   d4,d0
        addx.w  d5,d1
        add.w   d6,d2
        addx.w  d7,d3
        subq.l  #8,a0
        cmp.w   (a0),d1
        bge   .notleft
        move.w  d1,(a0)
        move.w  d3,4(a0)
.notleft
        cmp.w   2(a0),d1
        ble   .notright
        move.w  d1,2(a0)
        move.w  d3,6(a0)
.notright
        cmp.l   a1,a0
        bne   .line
.done   subq.w  #1,area_left
        bpl     .edge
        bra   area_fill
.upright
        moveq   #0,d4
        bra   .uon
.even   moveq   #0,d7
        bra   .eon
.level  move.w  2(a3),d0
        lea     (a6,d0.w*8),a0
        move.w  (a3),d0
        cmp.w   (a4),d0
        ble   .sorted
        exg     a3,a4
        move.w  (a3),d0
.sorted cmp.w   (a0),d0
        bgt   .l1
        move.w  d0,(a0)
        move.w  4(a3),4(a0)
.l1     move.w  (a4),d0
        cmp.w   2(a0),d0
        blt   .done
        move.w  d0,2(a0)
        move.w  4(a4),6(a0)
        bra   .done
; the lines from area_first to area_last.  As x_04263
area_fill:
        lea     p16_lit,a3
        move.l  area_first,a1
        move.w  area_line,d0
        moveq   #0,d5
        move.w  d0,d5
        swap    d5                      ; the line's number above the colour
        muls.w  #LINE16,d0
        move.l  v16_page(pc),a4
        add.l   d0,a4
        move.b  G-(SHADES+$6d20),d5
.row    movem.w (a1)+,d1-d4             ; d1 d2 columns, d3 d4 brightness; signs extended
        lea     (a4,d1.l*2),a0
        sub.w   d1,d2
        blt     .swap
.known  cmp.w   d3,d4
        bne   .slope
        lsl.w   #8,d3
        move.b  d5,d3
        move.w  (a3,d3.w*2),d0
        move.w  d0,d1
        swap    d0
        move.w  d1,d0
        addq.w  #1,d2
        lsr.w   #1,d2
        bcc   .two
        move.w  d0,(a0)+
.two    subq.w  #1,d2
        bcs   .next
.fill   move.l  d0,(a0)+
        dbra    d2,.fill
.next   lea     LINE16(a4),a4
        add.l   #$10000,d5
        cmp.l   area_last(pc),a1
        bls   .row
        movem.l (a7)+,d0-d5/a2-a6
        tst.b   v16(pc)
        bmi   .both
        addq.l  #4,a7
.both   rts
.swap   neg.w   d2
        sub.w   d2,d1
        ext.l   d1
        lea     (a4,d1.l*2),a0
        exg     d3,d4
        bra   .known
.slope  sub.w   d3,d4
        ext.l   d4
        lsl.l   #8,d4
        move.w  d2,d0
        addq.w  #1,d0
        divs.w  d0,d4
        add.w   d4,d4
        lsl.w   #8,d3
        move.w  d3,d0
        btst    #16,d5                  ; which pixels are brighter
        bne   .odd
        add.w   #$80-$40,d0
        add.w   #$80+$40,d3
        bra   .in
.odd    add.w   #$80+$40,d0
        add.w   #$80-$40,d3
.in     moveq   #0,d1
        subq.w  #1,d2
        bcs   .last
.pair   move.w  d0,d1
        move.b  d5,d1
        move.w  (a3,d1.w*2),(a0)+
        add.w   d4,d0
        move.w  d3,d1
        move.b  d5,d1
        move.w  (a3,d1.w*2),(a0)+
        add.w   d4,d3
        subq.w  #2,d2
        bcc   .pair
        cmp.w   #-2,d2
        beq   .next
.last   move.w  d0,d1
        move.b  d5,d1
        move.w  (a3,d1.w*2),(a0)+
        bra   .next
        cnop    0,4
area_first: dc.l 0
area_last: dc.l 0
area_line: dc.w 0
area_left: dc.w 0
area_points: ds.w 4*64
area_rows: ds.w 4*130

; ---- the page of 16-bit pixels: pictures of objects -----------------------------------------
; DOS unpacks an object's picture before it knows whether it is in view, and again for every view.
; Here it is only noted, 0x1120E and 0x1145F, and unpacked when 0x436E draws it: from the original's own
; code, and then kept for as long as its packed bytes, its colours and its shade are the same.
SP_SRC  equ     0                       ; the packed picture, its last byte's address upwards
SP_SHADE equ    4                       ; DH in the upper half, then 1 or 2 times 16 colours
SP_LEN  equ     8                       ; packed bytes in longs, less one
SP_DATA equ     10                      ; the picture's first byte (downwards)
SP_COPY equ     14                      ; the packed bytes again
SP_LO   equ     18                      ; all its memory
SP_HI   equ     22
SP_SIZE equ     26
SP_DYES equ     28
SP_USED equ     60                      ; spr_turn when it was drawn last
SP_REC  equ     64
SPRITES equ     64
UNPACKED equ    $43bf+$540+$1010        ; the segment DOS unpacks to, where it is loaded here

x_1120e:
x_1145f:
        st      spr_lazy
        rts
; ax:bp the packed picture, ds:si colours, dh a shade.  DOS: 0x9499, 0x94DC
x_09499:
        moveq   #1,d7
        bra   sprite
x_094dc:
        moveq   #2,d7
sprite: sf      spr_asked
        tst.b   v16(pc)
        beq   .rts
        tst.b   spr_lazy
        bne   .note
.rts    rts
.note   lea     spr_colours,a1
        move.w  d7,-(a1)
        move.w  d3,-(a1)
        clr.b   1(a1)
        sf      spr_lazy
        st      spr_asked
        movem.l d0/d3-d4/a2-a4,spr_regs
        move.w  g_bp,spr_bp
        move.w  #$7fff-3,d7
        sub.w   d4,d7
        lea     (a2,d7.w),a0
        addq.l  #4,a1
        move.l  (a0),(a1)+              ; 32 of them, whether used or not
        rept    7
        move.l  -(a0),(a1)+
        endr
        moveq   #0,d6
        move.w  d0,d6
        SEGA    a0
        move.w  g_bp,d6
        and.l   #$ffff,d6
        sub.l   d6,a0
        add.l   #$7fff,a0
        move.l  a0,spr_src
        tst.b   v16(pc)
        bmi   .rts
        move.w  #UNPACKED,d0               ; where DOS puts it
        addq.l  #4,a7
        rts

; The picture that was asked for last -> a0 = its first byte's address.  For p16_scaled: d0 d6 d7 a1 may change
sprite_there:
        lea     G-UNPACKED*16,a0
        tst.b   spr_asked
        beq     .rts
        tst.l   spr_pool
        beq     .plain
        movem.l d1-d5/a2-a5,-(a7)
        move.l  spr_src(pc),d1
        move.l  d1,d0
        lsr.l   #1,d0
        move.l  d1,d2
        lsr.l   #7,d2
        eor.w   d2,d0
        move.w  spr_shade(pc),d2
        lsr.w   #8,d2
        eor.w   d2,d0
        and.l   #SPRITES-2,d0           ; one of two places
        lsl.w   #6,d0
        lea     spr_table,a5
        add.l   d0,a5
        move.l  spr_shade(pc),d0
        cmp.l   (a5),d1
        bne.s   .second
        cmp.l   SP_SHADE(a5),d0
        beq.s   .known
.second cmp.l   SP_REC(a5),d1
        bne.s   .older
        cmp.l   SP_REC+SP_SHADE(a5),d0
        bne.s   .older
        lea     SP_REC(a5),a5
.known  move.w  spr_turn(pc),SP_USED(a5)
        lea     SP_DYES(a5),a1
        lea     spr_colours(pc),a2
        subq.w  #1,d0                   ; 1 or 2
        lsl.w   #2,d0
        addq.w  #3,d0                   ; so many longs less one
.dye    cmpm.l  (a1)+,(a2)+
        dbne    d0,.dye
        bne   .new
        move.l  SP_COPY(a5),a1
        move.w  SP_LEN(a5),d0
        moveq   #0,d2
        move.w  d0,d2
        lsl.l   #2,d2
        move.l  d1,a2
        sub.l   d2,a2
        subq.l  #3,a2                   ; the lowest long
        cnop    0,4
.same   cmpm.l  (a1)+,(a2)+
        dbne    d0,.same
        bne   .new
        move.l  SP_DATA(a5),a0
        movem.l (a7)+,d1-d5/a2-a5
.rts    rts
.plain  bsr     .unpack                 ; no memory for that
        sf      spr_asked
        lea     G-UNPACKED*16,a0
        rts
; in neither: it takes the place of the one that was drawn longer ago
.older  move.w  spr_turn(pc),d2
        move.w  d2,d3
        sub.w   SP_USED(a5),d2
        tst.l   (a5)
        beq.s   .new
        sub.w   SP_REC+SP_USED(a5),d3
        tst.l   SP_REC(a5)
        beq.s   .other
        cmp.w   d2,d3
        bls.s   .new
.other  lea     SP_REC(a5),a5
.new    bsr     .unpack
        clr.l   (a5)                    ; not known until it is all there
        move.l  spr_src(pc),a3
        moveq   #0,d1
        move.w  -1(a3),d1               ; how many colours
        cmp.w   #1,spr_kind
        bne   .five
        addq.l  #1,d1
        lsr.l   #1,d1
        bra   .bytes
.five   addq.l  #7,d1
        lsr.l   #3,d1
        mulu.w  #5,d1
.bytes  addq.l  #2+3,d1                 ; with their number
        lsr.l   #2,d1                   ; longs
        moveq   #0,d2
        move.w  G-(GFXD+$b1c+1),d2
        mulu.w  G-(GFXD+$b1e+1),d2
        addq.l  #3+1,d2                 ; the drawing can read one byte more
        lsr.l   #2,d2
        move.l  d1,d3
        add.l   d2,d3
        lsl.l   #2,d3
        cmp.l   #16384,d3
        bhi   .big
        move.l  spr_next(pc),d4         ; from here on
        move.l  d4,d5
        add.l   d3,d5
        cmp.l   spr_end,d5
        bls   .fits
        move.l  spr_pool,d4
        move.l  d4,d5
        add.l   d3,d5
.fits   move.l  d5,spr_next
        lea     spr_table,a1            ; who had this is forgotten
        moveq   #SPRITES-1,d0
.owner  cmp.l   SP_LO(a1),d5
        bls   .far
        cmp.l   SP_HI(a1),d4
        bcc   .far
        clr.l   (a1)
.far    lea     SP_REC(a1),a1
        dbra    d0,.owner
        move.l  d4,SP_LO(a5)
        move.l  d5,SP_HI(a5)
        move.l  d4,SP_COPY(a5)
        move.l  d4,a1
        move.l  d1,d0
        lsl.l   #2,d0
        move.l  a3,a2
        sub.l   d0,a2
        addq.l  #1,a2                   ; its lowest byte
        subq.w  #1,d1
        move.w  d1,SP_LEN(a5)
.keep   move.l  (a2)+,(a1)+
        dbra    d1,.keep
        lsl.l   #2,d2
        lea     G+1-UNPACKED*16,a2
        sub.l   d2,a2
        lsr.l   #2,d2
        subq.w  #1,d2
.data   move.l  (a2)+,(a1)+
        dbra    d2,.data
        subq.l  #1,a1
        move.l  a1,SP_DATA(a5)
        move.l  a1,a0
        move.l  spr_shade(pc),SP_SHADE(a5)
        lea     spr_colours(pc),a2
        lea     SP_DYES(a5),a1
        rept    8
        move.l  (a2)+,(a1)+
        endr
        move.l  spr_src(pc),(a5)
        lea     spr_turn(pc),a1
        addq.w  #1,(a1)                 ; counts what was unpacked
        move.w  (a1),SP_USED(a5)
        movem.l (a7)+,d1-d5/a2-a5
        rts
.big    movem.l (a7)+,d1-d5/a2-a5
        sf      spr_asked
        lea     G-UNPACKED*16,a0
        rts
; by the original's code to UNPACKED.  It is there already if lock.py wants both pictures
.unpack tst.b   v16(pc)
        bmi     .done
        movem.l d0-d7/a0-a6,-(a7)
        move.w  g_bp,-(a7)
        movem.l spr_regs(pc),d0/d3-d4/a2-a4
        move.w  spr_bp(pc),g_bp
        lea     spr_stack,a6
        move.w  g_es,-(a7)
        move.w  g_ds,-(a7)
        cmp.w   #1,spr_kind
        bne   .two
        jsr     f09499
        bra   .got
.two    jsr     f094dc
.got    move.w  (a7)+,g_ds
        move.w  (a7)+,g_es
        move.w  (a7)+,g_bp
        movem.l (a7)+,d0-d7/a0-a6
.done   st      spr_asked               ; the hook took this for another one
        rts
        cnop    0,4
spr_pool: dc.l  0                       ; memory for them, or 0
spr_end: dc.l   0
spr_next: dc.l  0
spr_src: dc.l   0
spr_regs: ds.l  6
spr_bp: dc.w    0
spr_shade: dc.w 0                       ; the next three lie together
spr_kind: dc.w  0
spr_colours: ds.b 32
spr_turn: dc.w  0
spr_lazy: dc.b  0
spr_asked: dc.b 0
        cnop    0,4
spr_table: ds.b SPRITES*SP_REC
spr_stack: ds.b 256
