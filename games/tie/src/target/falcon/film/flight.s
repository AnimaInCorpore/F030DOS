; The flight's view: the camera, every object that is in it, and which of its meshes.
; Target: MC68030.  Record: analysis/functions/flight.md, reference:
; browser/tie-flight.js; every function here has the same name there or names its own.
;
; It works on the original's own data, which lies in memory backwards, as in the
; translated program (translate/): the original's byte A at dosr - 1 - A.  So its words and
; longs are the 68030's, and a pointer to something here is the address behind its last
; byte: a word at offset n of it is -n-2(a0), and what follows is read with -(a0).  What
; there is to draw goes to the DSP (fview.s), flat pictures into the back buffer (sprites.s).
;
; In all of the flight's files: a5 = dosr - $e8000, so that RG-2-address(a5) is the word that
; the original has at an address from $e0000 to $effff; a6 = flight_space, the view's own
; variables, FL_ names.  d0-d2/a0-a2 are scratch, everything else is kept.

; A line's groups of sixteen pixels: in fl_open and its like a word for each, in FL_DRAWN and its like a bit,
; the first one bit 31 of the first long
LINE_MASK       equ     WIDTH/8
LINE_LONGS      equ     (WIDTH/16+31)/32
LINE_SHIFT      equ     1+LINE_LONGS    ; 2^n bytes of them
LINE_SIZE       equ     4*LINE_LONGS

DOS_FROM        equ     $c1000          ; the data segment's part that is used
DOS_TO          equ     $ed000
RG              equ     $e8000

; An object, 88 bytes each from 0xE38BC on
OB_KIND         equ     3
OB_TYPE         equ     4               ; 0: none
OB_SIZE         equ     5
OB_X            equ     6               ; three longs
OB_B            equ     $1e             ; its angles
OB_A            equ     $20
OB_ROLL         equ     $22
OB_OFTYPE       equ     $32             ; of which ship a part broke off
OB_33           equ     $33
OB_SQUAD        equ     $34
OB_STATE        equ     $36
OB_AHEAD_OLD    equ     $38             ; 0: the three words behind it are its front
OB_AHEAD        equ     $3a
OB_OLD          equ     $40             ; 0: the nine words behind it are its matrix
OB_R1           equ     $42
OB_R0           equ     $48
OB_R2           equ     $4e
OB_EXT          equ     $54
OBJECTS         equ     $e38bc
OBJECT          equ     88
OBJECTS_MOST    equ     $78
; A shot, 18 bytes each from 0xEA6D6 on
SHOTS           equ     $ea6d6
SHOT            equ     18
SHOTS_MOST      equ     $40
; A type, 22 bytes each
TYPES           equ     $cbbc8          ; +0 its radius, +4 its model, +6 its states, +15 its class
TYPE            equ     22
; A component of a model, 64 bytes each
CP_KIND         equ     0
CP_FARTHEST     equ     $c
CP_MIDDLE       equ     $10
CP_MESHES       equ     $2c
CP_AXIS         equ     $32
CP_LIKE         equ     $34
CP_SHIFTED      equ     $36
CP_SIZE         equ     64

SPRITES_MOST    equ     $20
FOUND_MOST      equ     128
LAMPS_MOST      equ     8

; sprites.s: how the lines of a turned picture go
                rsreset
WY_ANGLE        rs.w    1
WY_KNOWN        rs.w    1
WY_UP           rs.w    1               ; 1 or 0
WY_LEFT         rs.w    1               ; the reference's `back`
WY_SINMINUS     rs.w    1
WY_COSMINUS     rs.w    1
WY_SIN          rs.w    1
WY_COS          rs.w    1
WY_STEEP        rs.w    1
WY_DOWN         rs.w    1               ; from line to line it is steep
WY_SLOPE        rs.w    1
WY_SCALE        rs.w    1
WY_PART         rs.w    1
WY_MORE         rs.w    1
WY_STRETCH      rs.w    1
WY_N            rs.w    1               ; points of a line, and how far the last one is on the other axis
WY_LAST         rs.w    1
WY_ONWARD       rs.w    1
WY_SIZE         rs.b    0

                rsreset
; vectors of words
FL_X            rs.w    3               ; an object's right, up and front in the world: in the order of
FL_U            rs.w    3               ; the reference's `turn`
FL_F            rs.w    3
FL_R0           rs.w    3               ; X, -F, U: the rows of its matrix
FL_R1           rs.w    3
FL_R2           rs.w    3
FL_VX           rs.w    3               ; the view's
FL_VY           rs.w    3
FL_VZ           rs.w    3
FL_AWAY         rs.w    3               ; the light in the world [D401C] [D4018] [D4014]: behind FL_VZ
FL_MX           rs.w    3               ; a model's axes seen in the view
FL_MY           rs.w    3
FL_MZ           rs.w    3
FL_L            rs.w    3               ; the light for the model: behind FL_MZ
FL_M            rs.w    9               ; `turning`
FL_SAVED        rs.b    12*2+12         ; `movePart`: FL_MX to FL_L, FL_P
FL_T            rs.l    3
FL_CAM          rs.l    3               ; [E2D8C] [E2D90] [E2D94]
FL_W            rs.l    3               ; from the camera to it, in the world [EAC48] [EAC44] [EAC40]
FL_P            rs.l    3               ; and in the view [EAC58] [EAC54] [EAC5C]
FL_RADIUS       rs.l    1               ; [EB6AE]
FL_EXT          rs.l    1               ; [EB28C]
FL_HEAD         rs.l    1               ; [EB27C]
FL_COMPS        rs.l    1               ; [EB280]
FL_ONSTACK      rs.l    1               ; what 0x1B690 finds at [ESP+0xC], -1: nothing yet
FL_EDI          rs.w    1
FL_CAMERA       rs.w    1               ; [E2D98]
FL_SURFACEOF    rs.w    1               ; [D4048]
FL_COMPONENT    rs.w    1               ; [D404A]
FL_TARGET       rs.w    1               ; [EB71E]
FL_MARKED       rs.w    1               ; [D35E0]
FL_MARKSON      rs.w    1               ; [EB732]
FL_FINER        rs.w    1               ; [EB730]
FL_FEWER        rs.w    1               ; [EB734]
FL_INWORLD      rs.b    1               ; [EB74A]
FL_NEW          rs.b    1               ; the DSP has not got the object as it is now
FL_REFUSED      rs.w    1               ; the last case that is not proven: it was not drawn
FL_FOUND_N      rs.w    1
FL_BURSTS_N     rs.w    1
FL_LAMPS_N      rs.w    1
FL_LAMPS_SENT   rs.w    1
FL_SPRITES_N    rs.w    1
; the window
FL_WIDTH        rs.w    1               ; [D4C1E]
FL_HEIGHT       rs.w    1               ; [D4C20]
FL_CX           rs.w    1
FL_CY           rs.w    1               ; with [EC170]
FL_HALF         rs.l    1               ; [EB140]
FL_ASPECT       rs.w    1               ; [EB72C]
FL_BACK         rs.l    1               ; the buffer of [D4C0C]
; sprites.s
FL_WAY          rs.b    WY_SIZE
FL_CORNERS      rs.w    8
FL_SP_OTHER     rs.w    1               ; where point 0 of the line is on the other axis
FL_SP_I         rs.w    1               ; the picture's line begins at this point of it
FL_SP_MOVE      rs.w    1               ; the way from line to line
FL_SP_WAY       rs.w    1               ; the way along the other axis
FL_SP_LIMIT     rs.w    1               ; the window's size on it
FL_SP_PIXEL     rs.w    1               ; 8.8: a pixel of the picture, a line of it
FL_SP_LINE      rs.w    1
FL_SP_ACC       rs.w    1
FL_SP_PART      rs.w    1
FL_SP_HOLD      rs.w    1
FL_SP_SHIFT     rs.w    1
FL_SP_BITS      rs.w    1
FL_SP_COUNT     rs.w    1
FL_SP_MAJOR     rs.w    1               ; in the back buffer: from point to point
FL_SP_MINOR     rs.w    1
FL_SP_BASE      rs.l    1               ; and where point 0 is
FL_SP_LENGTH    rs.w    1               ; points of the line, up to the last one that is there
FL_SP_FIRST     rs.w    1               ; and the first of those
FL_SP_WIDE      rs.w    1               ; pixels of a line of the picture, and one
FL_SP_STRIDE    rs.w    1               ; unpacked: from line to line, or 0: one line at a time,
FL_SP_ROW       rs.l    1               ; the next one,
FL_SP_RUNS      rs.l    1               ; and its runs, if it is not there yet
FL_SP_COLOURS   rs.w    1               ; how many it has
FL_SP_SOLID     rs.b    1               ; its line has no holes
FL_SP_PAIRS     rs.b    1               ; fl_pairs is for it
FL_UNPACKED_TO  rs.l    1               ; the end of fl_unpacked_space
FL_UNPACKED_N   rs.w    1               ; pictures in it
FL_SP_DOWN      rs.l    1               ; from line to line in the buffer
FL_BOX          rs.w    4               ; left, right, top, bottom
; fview.s
FL_LIST_AT      rs.l    1               ; the list of the picture: its end
FL_EXTENT       rs.w    2               ; the last mesh is between these lines
FL_STATES       rs.w    1               ; places for the state before a mesh, if there are several parts
FL_STATE_AT     rs.w    1               ; where they are in the DSP
FL_NAMES_WAS    rs.w    1               ; the names of the last picture
FL_SLOT         rs.w    1               ; the meshes get so much of the DSP's memory at least
FL_LARGEST      rs.w    1               ; the largest mesh of this picture
FL_FEWER_ON     rs.b    1               ; this part leaves out meshes
FL_TOO_LARGE    rs.b    1               ; a mesh found no room, though the picture may have
FL_SINCE        rs.w    1               ; words since the last ping
FL_ASKED        rs.w    1               ; pings that are not answered yet
FL_NAME         rs.w    1
FL_SET          rs.w    1               ; the colour set of the object, and the one that the DSP has
FL_SET_SENT     rs.w    1
FL_MARKED_SENT  rs.w    1
FL_TOP          rs.l    1               ; places in the DSP's memory
FL_MOST         rs.l    1               ; for the meshes
FL_NEED         rs.l    1
FL_USED         rs.l    1
FL_PARTS        rs.w    1
FL_PART         rs.w    1
FL_FIRST        rs.w    1               ; the lines of this part
FL_END          rs.w    1
FL_STAMP        rs.w    1               ; the picture's number
FL_HITS         rs.l    1               ; words of the meshes that the DSP had,
FL_LOADS        rs.l    1               ; and of those that it had to get
FL_FORMS_AT     rs.l    1               ; the end of fl_forms
FL_FREE         rs.w    1               ; the first free block
FL_CURSOR       rs.w    1               ; the one that was put last
FL_AGE          rs.w    1               ; a block stays if it was used in so many pictures
FL_SEGMENTS     rs.w    3
                rs.w    1
FL_OUTLINE_N    rs.w    1               ; the cockpit's outline as it was: its bytes less 1, or -1
FL_WINDOW_WAS   rs.l    2               ; and the window
FL_KEPT_N       rs.w    1               ; meshes in fl_kept
FL_KIND         rs.b    1               ; the last mesh's
                rs.b    1
FL_SEND         rs.l    6               ; words for the DSP
FL_PAGE         rs.l    1
FL_DRAWN        rs.l    1               ; its groups that are not empty
FL_HAS          rs.l    2               ; and those of the line that the DSP gives just now
FL_STARS_AT     rs.l    1
FL_STARS_DUE    rs.b    1               ; the DSP has them, or will have them
FL_LATER        rs.b    1               ; the flat pictures come behind all lines
FL_STUCK        rs.w    1               ; the first pixel is a star's: its colour + 1; who paints a
                                        ; new cockpit clears it
; tables
FL_FAR1         rs.w    3*16            ; [DC724 ...]
FL_FAR2         rs.w    3*16
FL_FAR3         rs.w    3*16
FL_FOUND        rs.w    FOUND_MOST
FL_BURSTS       rs.l    OBJECTS_MOST    ; the explosions
FL_LAMPS        rs.l    4*LAMPS_MOST
FL_SPRITES      rs.b    SPRITES_MOST*16
FL_SIZE         rs.b    0

; Something that is not proven: it is not drawn, and the number says what it was
        macro   REFUSE
        move.w  #\1,FL_REFUSED(a6)
        endm

; A pointer of the original's: where that is here
        macro   THERE
        neg.l   \1
        add.l   #ptr_top,\1
        endm

; ------------------------------------------------------------------- arithmetic

; DOS: inline everywhere; record: flight.md#arithmetic
; a0, a1 = three words each: their product in 1.15, held away from the sign, in d0.w.
; Both addresses are behind them then.
fl_dot: move.w  (a0)+,d0
        muls.w  (a1)+,d0
        move.w  (a0)+,d1
        muls.w  (a1)+,d1
        add.l   d1,d0
        move.w  (a0)+,d1
        muls.w  (a1)+,d1
        add.l   d1,d0
; d0.l = a sum of products
fl_hold:
        add.l   d0,d0
        bvs.s   .held
        swap    d0
        cmp.w   #$8000,d0
        beq.s   .least
        rts
.held   bpl.s   .minus
        move.w  #$7ffe,d0
        rts
.least  swap    d0                      ; -0x40000000 and nothing else
        tst.w   d0
        beq.s   .minus
        move.w  #$8000,d0
        rts
.minus  move.w  #-$7ffe,d0
        rts

; d0-d2.w = a point: its product with the three words of the original's in front of a0, in
; d0.w.
fl_dot_le:
        movem.l d3-d4,-(sp)
        move.w  -(a0),d3
        muls.w  d0,d3
        move.w  -(a0),d4
        muls.w  d1,d4
        add.l   d4,d3
        move.w  -(a0),d4
        muls.w  d2,d4
        add.l   d4,d3
        move.l  d3,d0
        movem.l (sp)+,d3-d4
        bra.s   fl_hold

; DOS: imul, shrd 15; record: flight.md#arithmetic
; d0.w * d1.l in 1.15: in d0.l.  Changes d2.
        macro   FAR15
        ext.l   d0
        muls.l  \1,d2:d0
        add.l   d0,d0
        addx.l  d2,d2
        move.w  d2,d0
        swap    d0
        endm

; DOS: 0x59D20, 0x59D68, 0x59DB0; record: flight.md#camera
; `across`: a0 = an axis, d3-d5.l = a place: how far along it in d0.l.  a0 is behind it.
fl_across:
        move.w  (a0)+,d0
        FAR15   d3
        move.l  d0,d1
        move.w  (a0)+,d0
        FAR15   d4
        add.l   d0,d1
        move.w  (a0)+,d0
        FAR15   d5
        add.l   d1,d0
        rts

; DOS: 0x31F68; record: flight.md#arithmetic
; `part16`: d0.l * d1.w / 65536, rounded in its lower half only, in d0.l.
fl_part16:
        cmp.w   #-1,d1
        beq.s   .all
        move.w  d0,d2
        mulu.w  d1,d2
        add.l   #$8000,d2
        clr.w   d2
        swap    d2
        swap    d0
        mulu.w  d1,d0
        add.l   d2,d0
.all    rts

; DOS: 0x15AF0; record: flight.md#arithmetic
; `distance`: d0-d2.l = a way: about its length in d0.l
fl_distance:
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
        ble.s   .not_x
        asr.l   #2,d1
        asr.l   #2,d2
        bra.s   .sum
.not_x  cmp.l   d0,d1
        ble.s   .not_y
        cmp.l   d2,d1
        ble.s   .not_y
        asr.l   #2,d0
        asr.l   #2,d2
        bra.s   .sum
.not_y  asr.l   #2,d0
        asr.l   #2,d1
.sum    add.l   d1,d0
        add.l   d2,d0
        rts

; ----------------------------------------------------------------------- angles

; DOS: 0x5BBE0; record: flight.md#angles
; `arch`: d0.w = an angle: half a turn of the sine, 0 to $ffff, in d0.w.
fl_arch:
        move.w  d0,d1
        lsr.w   #6,d1
        and.w   #$1ff,d1
        lea     fl_sines,a0
        lea     (a0,d1.w*2),a0
        and.w   #$3f,d0
        lsl.w   #8,d0
        lsl.w   #2,d0
        move.w  (a0)+,d1
        move.w  (a0),d2
        sub.w   d1,d2
        bmi.s   .down
        mulu.w  d2,d0
        swap    d0
        add.w   d1,d0
        rts
.down   neg.w   d2
        mulu.w  d2,d0
        swap    d0
        sub.w   d0,d1
        move.w  d1,d0
        rts

; DOS: 0x5BBE8, 0x5BC58, 0x5BEA4; record: flight.md#angles
; `cos`, `sin`: of d0.w, in d0.w.
fl_cos: add.w   #$4000,d0
fl_sin: move.w  d0,a1
        bsr.s   fl_arch
        move.w  d0,d1
        or.w    #$fffe,d1
        lsr.w   #1,d0
        and.w   d1,d0
        move.w  a1,d1
        bpl.s   .plus
        neg.w   d0
.plus   rts

; DOS: 0x5C258, 0x5C2C0; record: flight.md#angles
; `corner`: d0.l, d1.l = the sides of a right angle, not negative: d0.w = the angle,
; d1.l = the length of the third side.
fl_corner:
        movem.l d3-d5,-(sp)
        move.l  d0,d3                   ; the longer one
        move.l  d1,d4
        moveq   #0,d5
        cmp.l   d4,d3
        beq.s   .same
        bhi.s   .long
        exg     d3,d4
        moveq   #1,d5
.long   move.l  d3,d0
        move.l  d4,d1
        cmp.l   #$1000000,d0
        bhs.s   .large
        lsl.l   #8,d0
        lsl.l   #8,d1
        cmp.l   #$1000000,d0
        bhs.s   .large
        lsl.l   #8,d0
        lsl.l   #8,d1
.large  clr.w   d0
        swap    d0
        divu.l  d0,d1
        move.w  d1,d0                   ; the step in the table, and what is left
        lsr.w   #8,d0
        lsl.w   #8,d1
        bra.s   .step
.same   move.w  #$100,d0
        moveq   #0,d1
.step   lea     fl_atans,a0
        lea     (a0,d0.w*2),a0
        move.w  (fl_lengths-fl_atans)(a0),d4
        move.w  (a0)+,d0
        move.w  (a0),d2
        sub.w   d0,d2
        mulu.w  d1,d2
        swap    d2
        add.w   d2,d0
        tst.w   d5
        beq.s   .angle
        neg.w   d0
        add.w   #$4000,d0
.angle  move.l  d3,d1                   ; s + s * the table / 65536
        move.w  d1,d2
        mulu.w  d4,d2
        add.l   #$8000,d2
        clr.w   d2
        swap    d2
        swap    d1
        mulu.w  d4,d1
        add.l   d2,d1
        add.l   d3,d1
        movem.l (sp)+,d3-d5
        rts

; DOS: 0x5C3B4; record: flight.md#angles
; `atan`: d0.l = y, d1.l = x: the angle in d0.w.
fl_atan:
        movem.l d3-d4,-(sp)
        move.l  d0,d3
        bpl.s   .y
        neg.l   d0
.y      move.l  d1,d4
        bpl.s   .x
        neg.l   d1
.x      exg     d0,d1
        bsr   fl_corner
        tst.l   d3
        bpl.s   .up
        neg.w   d0
.up     tst.l   d4
        bpl.s   .right
        neg.w   d0
        add.w   #$8000,d0
.right  movem.l (sp)+,d3-d4
        rts

; DOS: 0x5C0BC; record: flight.md#angles
; `angles`: d0-d2.l = a way: d0.w = a, d1.w = b, d2.l = how far.
fl_angles:
        movem.l d3-d6,-(sp)
        move.l  d0,d3
        bpl.s   .x
        neg.l   d0
.x      move.l  d1,d4
        bpl.s   .y
        neg.l   d1
.y      move.l  d2,d5
        bsr     fl_corner
        move.w  d0,d6
        tst.l   d4
        bpl.s   .up
        neg.w   d6
.up     tst.l   d3
        bpl.s   .right
        neg.w   d6
        add.w   #$8000,d6
.right  neg.w   d6
        add.w   #$4000,d6
        move.l  d1,d0
        move.l  d5,d1
        bpl.s   .z
        neg.l   d1
.z      bsr     fl_corner
        tst.l   d5
        bpl.s   .above
        neg.w   d0
.above  neg.w   d0
        add.w   #$4000,d0
        move.l  d1,RG-4-$ec1bc(a5)      ; others look at it there
        move.l  d1,d2
        move.w  d6,d1
        movem.l (sp)+,d3-d6
        rts

; --------------------------------------------------------------------- rotation

; DOS: 0x287F4 and in 0x2759C; record: flight.md#rotation
; `turning`: a0 = an axis, d0.w = an angle: the matrix that turns about it to FL_M.
fl_turning:
        movem.l d3-d7/a2-a3,-(sp)
        move.l  a0,a3
        move.w  d0,d3
        bsr     fl_cos
        move.w  d0,d7                   ; c
        move.w  d3,d0
        bsr     fl_sin
        move.w  d0,d3
        move.w  d7,d6                   ; 1 - c, or -c and c once more
        bpl.s   .more
        neg.w   d6
        bra.s   .sines
.more   neg.w   d6
        add.w   #$7fff,d6
.sines  move.w  (a3),d4                 ; sx, sy, sz
        muls.w  d3,d4
        add.l   d4,d4
        swap    d4
        move.w  2(a3),d5
        muls.w  d3,d5
        add.l   d5,d5
        swap    d5
        muls.w  4(a3),d3
        add.l   d3,d3
        swap    d3
        lea     FL_M(a6),a2
        move.w  (a3),d0
        move.w  d0,d1
        move.w  d7,d2
        bsr.s   .word
        movem.w (a3),d0-d1
        move.w  d3,d2
        bsr.s   .word
        move.w  (a3),d0
        move.w  4(a3),d1
        move.w  d5,d2
        neg.w   d2
        bsr.s   .word
        movem.w (a3),d0-d1
        move.w  d3,d2
        neg.w   d2
        bsr.s   .word
        move.w  2(a3),d0
        move.w  d0,d1
        move.w  d7,d2
        bsr.s   .word
        movem.w 2(a3),d0-d1
        move.w  d4,d2
        bsr.s   .word
        move.w  (a3),d0
        move.w  4(a3),d1
        move.w  d5,d2
        bsr.s   .word
        movem.w 2(a3),d0-d1
        move.w  d4,d2
        neg.w   d2
        bsr.s   .word
        move.w  4(a3),d0
        move.w  d0,d1
        move.w  d7,d2
        bsr.s   .word
        movem.l (sp)+,d3-d7/a2-a3
        rts
.word   muls.w  d1,d0                   ; m(a, b, more)
        move.l  d0,d1
        add.l   d1,d1
        swap    d1
        muls.w  d6,d1
        tst.w   d7
        bpl.s   .small
        add.l   d0,d1
.small  swap    d2
        clr.w   d2
        asr.l   #1,d2
        move.l  d1,d0
        add.l   d2,d0
        bsr     fl_hold
        move.w  d0,(a2)+
        rts

; DOS: 0x287F4; record: flight.md#rotation
; `turn`: the object's axes about the axis a0 by the angle d0.w.
fl_turn:
        tst.w   d0
        beq.s   .none
        bsr     fl_turning
        movem.l d3-d6/a2-a3,-(sp)
        lea     FL_X(a6),a2
        moveq   #3-1,d6
.axis   movem.w (a2),d3-d5
        lea     FL_M(a6),a3
        bsr.s   .one
        bsr.s   .one
        bsr.s   .one
        dbra    d6,.axis
        movem.l (sp)+,d3-d6/a2-a3
.none   rts
.one    move.w  (a3)+,d0
        muls.w  d3,d0
        move.w  3*2-2(a3),d1
        muls.w  d4,d1
        add.l   d1,d0
        move.w  6*2-2(a3),d1
        muls.w  d5,d1
        add.l   d1,d0
        bsr     fl_hold
        move.w  d0,(a2)+
        rts

; DOS: 0x263AC; record: flight.md#rotation
; `heading`: d0.w = a, d1.w = b, a2 = the object that keeps its front, or 0.
fl_heading:
        movem.l d3-d6/a3,-(sp)
        move.w  d0,d5
        move.w  d1,d6
        neg.w   d6
        move.w  d6,d0
        bsr     fl_cos
        move.w  d0,d3                   ; c1
        move.w  d6,d0
        bsr     fl_sin
        move.w  d0,d4                   ; s1
        move.w  #$c000,d6
        sub.w   d5,d6
        move.w  d6,d0
        bsr     fl_cos
        move.w  d0,d5                   ; c2
        move.w  d6,d0
        bsr     fl_sin
        move.w  d0,d6                   ; s2
        lea     FL_X(a6),a3
        move.w  d3,(a3)+
        move.w  d4,(a3)+
        clr.w   (a3)+
        move.w  d4,d0                   ; U
        muls.w  d6,d0
        add.l   d0,d0
        swap    d0
        neg.w   d0
        move.w  d0,(a3)+
        move.w  d3,d0
        neg.w   d0
        muls.w  d6,d0
        add.l   d0,d0
        swap    d0
        neg.w   d0
        move.w  d0,(a3)+
        move.w  d5,d0
        neg.w   d0
        move.w  d0,(a3)+
        move.w  d4,d0                   ; F
        neg.w   d0
        muls.w  d5,d0
        add.l   d0,d0
        swap    d0
        move.w  d0,(a3)+
        move.w  d3,d0
        muls.w  d5,d0
        add.l   d0,d0
        swap    d0
        move.w  d0,(a3)+
        move.w  d6,(a3)+
        move.l  a2,d0
        beq.s   .none
        clr.b   -OB_AHEAD_OLD-1(a2)
        lea     -OB_AHEAD(a2),a0
        subq.l  #6,a3
        moveq   #3-1,d1
.keep   move.w  (a3)+,d0
        neg.w   d0
        move.w  d0,-(a0)
        dbra    d1,.keep
.none   movem.l (sp)+,d3-d6/a3
        rts

; DOS: 0x264DC; record: flight.md#rotation
; `rolled`: d0.w = roll, d1.w = about, a2 = as above: the rows of the matrix.
fl_rolled:
        move.w  d0,-(sp)
        lea     FL_U(a6),a0
        move.w  d1,d0
        bsr     fl_turn
        lea     FL_F(a6),a0
        move.w  (sp)+,d0
        bsr     fl_turn
        lea     FL_X(a6),a0
        lea     FL_R0(a6),a1
        move.l  (a0)+,(a1)+
        move.w  (a0)+,(a1)+
        move.l  (a0)+,FL_R2-FL_R1(a1)
        move.w  (a0)+,FL_R2-FL_R1+4(a1)
        moveq   #3-1,d1
.front  move.w  (a0)+,d0
        neg.w   d0
        move.w  d0,(a1)+
        dbra    d1,.front
        move.l  a2,d0
        beq.s   .none
        clr.b   -OB_OLD-1(a2)
        lea     FL_R1(a6),a0
        lea     -OB_R1(a2),a1
        bsr.s   .keep
        lea     FL_R0(a6),a0
        bsr.s   .keep
        lea     FL_R2(a6),a0
.keep   moveq   #3-1,d1
.word   move.w  (a0)+,-(a1)
        dbra    d1,.word
.none   rts

; DOS: 0x26258; record: flight.md#rotation
; `orient`: d0.w = roll, d1.w = a, d2.w = b, a2 = the object that keeps its matrix, or
; 0: an object's matrix, or the one it keeps while it does not turn.
fl_orient:
        tst.l   a2
        beq.s   .make
        tst.b   -OB_OLD-1(a2)
        bne.s   .make
        lea     -OB_R1(a2),a0
        lea     FL_R1(a6),a1
        moveq   #3-1,d1
.r1     move.w  -(a0),d0
        move.w  d0,(a1)+
        neg.w   d0
        move.w  d0,FL_F-FL_R1-2(a1)
        dbra    d1,.r1
        lea     FL_R0(a6),a1
        moveq   #3-1,d1
.r0     move.w  -(a0),d0
        move.w  d0,(a1)+
        move.w  d0,FL_X-FL_R0-2(a1)
        dbra    d1,.r0
        lea     FL_R2(a6),a1
        moveq   #3-1,d1
.r2     move.w  -(a0),d0
        move.w  d0,(a1)+
        move.w  d0,FL_U-FL_R2-2(a1)
        dbra    d1,.r2
        bra.s   fl_seen
.make   move.w  d0,-(sp)
        move.w  d1,d0
        move.w  d2,d1
        bsr     fl_heading
        move.w  (sp)+,d0
        moveq   #0,d1
        bsr     fl_rolled
; DOS: 0x265F8; record: flight.md#rotation
; `seen`: the object's axes and the light, each in the other's.
fl_seen:
        movem.l d3-d6/a2-a4,-(sp)
        st      FL_NEW(a6)
        lea     FL_MX(a6),a3
        lea     FL_AWAY(a6),a4
        lea     FL_X(a6),a2
        bsr.s   .axis
        lea     FL_F(a6),a2
        bsr.s   .axis
        lea     FL_U(a6),a2
        bsr.s   .axis
        movem.l (sp)+,d3-d6/a2-a4
        rts
.axis   movem.w (a2),d3-d5
        lea     FL_VX(a6),a0
        bsr.s   .one
        move.w  d0,(a3)+
        bsr.s   .one
        move.w  d0,FL_MY-FL_MX-2(a3)
        bsr.s   .one
        move.w  d0,FL_MZ-FL_MX-2(a3)
        move.w  (a4)+,d0
        tst.b   FL_INWORLD(a6)
        beq.s   .still
        bsr.s   .one
.still  move.w  d0,FL_L-FL_MX-2(a3)
        rts
.one    move.w  (a0)+,d0
        muls.w  d3,d0
        move.w  (a0)+,d1
        muls.w  d4,d1
        add.l   d1,d0
        move.w  (a0)+,d1
        muls.w  d5,d1
        add.l   d1,d0
        bra     fl_hold

; a3 = an object or 0x57518's caller's: its matrix.
fl_orient_of:
        move.w  -OB_ROLL-2(a3),d0
        move.w  -OB_A-2(a3),d1
        move.w  -OB_B-2(a3),d2
        move.l  a2,-(sp)
        move.l  a3,a2
        bsr     fl_orient
        move.l  (sp)+,a2
        rts

; DOS: 0x26140; record: flight.md#camera
; `look`: d0.w = roll, d1.w = a, d2.w = b, d3.w = about, d4.w = tilt, d5.w = pan, a2 =
; the object that the camera sits in, or 0: the view's axes.
fl_look:
        move.w  d0,-(sp)
        move.w  d1,d0
        move.w  d2,d1
        bsr     fl_heading
        move.w  (sp)+,d0
        move.w  d3,d1
        bsr     fl_rolled
        lea     FL_U(a6),a0             ; and F
        moveq   #6-1,d1
.minus  neg.w   (a0)+
        dbra    d1,.minus
        lea     FL_SAVED(a6),a0
        move.l  FL_U(a6),(a0)
        move.w  FL_U+4(a6),4(a0)
        lea     FL_X(a6),a0
        move.w  d4,d0
        bsr     fl_turn
        lea     FL_SAVED(a6),a0
        move.w  d5,d0
        bsr     fl_turn
        lea     FL_X(a6),a0
        lea     FL_VX(a6),a1
        moveq   #9-1,d1
.axes   move.w  (a0)+,(a1)+
        dbra    d1,.axes
        rts

; ----------------------------------------------------------------------- places

; DOS: 0x196C0; record: flight.md#objects
; `place`: d0.w = the number of an object or, from $3800 on, of a shot: d0-d2.l.
fl_place:
        cmp.w   #$3800,d0
        bhs.s   .shot
        mulu.w  #OBJECT,d0
        lea     RG-OBJECTS-OB_X(a5),a0
        sub.l   d0,a0
        bra.s   fl_place_at
.shot   tst.w   d0
        bmi.s   .point
        sub.w   #$3800,d0
        mulu.w  #SHOT,d0
        lea     RG-SHOTS-2(a5),a0
        sub.l   d0,a0
        bra.s   fl_place_shot
.point  REFUSE  1                       ; a mission's point
        moveq   #0,d0
        moveq   #0,d1
        moveq   #0,d2
        rts

; The original's three longs in front of a0, or words that are the longs' upper halves less a byte.
fl_place_at:
        move.l  -(a0),d0
        move.l  -(a0),d1
        move.l  -(a0),d2
        rts
fl_place_shot:
        move.w  -(a0),d0
        ext.l   d0
        lsl.l   #8,d0
        move.w  -(a0),d1
        ext.l   d1
        lsl.l   #8,d1
        move.w  -(a0),d2
        ext.l   d2
        lsl.l   #8,d2
        rts

; DOS: 0x57518; record: flight.md#objects
; `toView`: d0-d2.l = a place: where it is, from the camera.
fl_to_view:
        movem.l d3-d5,-(sp)
        st      FL_NEW(a6)
        movem.l d0-d2,-(sp)
        movem.l (sp)+,d3-d5
        sub.l   FL_CAM(a6),d3
        sub.l   FL_CAM+4(a6),d4
        sub.l   FL_CAM+8(a6),d5
        movem.l d3-d5,FL_W(a6)
        lea     FL_VX(a6),a0
        bsr     fl_across
        move.l  d0,FL_P(a6)
        bsr     fl_across
        move.l  d0,FL_P+4(a6)
        bsr     fl_across
        move.l  d0,FL_P+8(a6)
        movem.l (sp)+,d3-d5
        rts

; DOS: 0x575E4, 0x576E4; record: flight.md#objects
; `inView`: the same, and whether it is in the view: Z is set if it is not.
fl_in_view:
        bsr.s   fl_to_view
        move.l  FL_RADIUS(a6),d1
        move.l  FL_P+8(a6),d2
        add.l   d1,d2
        bmi.s   .none
        move.l  d2,d0
        asr.l   #8,d0
        cmp.l   d1,d0
        bgt.s   .none
        move.l  FL_P(a6),d0
        bpl.s   .x
        neg.l   d0
.x      sub.l   d1,d0
        cmp.l   d2,d0
        bgt.s   .none
        move.l  FL_P+4(a6),d0
        bpl.s   .y
        neg.l   d0
.y      sub.l   d1,d0
        cmp.l   d2,d0
        bgt.s   .none
        moveq   #1,d0
        rts
.none   moveq   #0,d0
        rts

; ----------------------------------------------------------------------- models

; DOS: 0x8BA84; record: flight.md#models
; `resource`: d0.w = its handle: its address in a0, or 0.
fl_resource:
        moveq   #0,d1
        move.w  d0,d1
        beq.s   .none
        move.l  dosr-4-$d2f84,d2
        THERE   d2
        move.l  d2,a1
        and.w   #$f000,d0
        lsr.w   #8,d0
        neg.w   d0
        move.l  -4(a1,d0.w),d0
        move.l  -$102-4(a1),d2
        THERE   d2
        move.l  d2,a1
        and.w   #$fff,d1
        neg.l   d1
        add.l   8-4(a1,d1.l*8),d0
        THERE   d0
        move.l  d0,a0
        rts
.none   sub.l   a0,a0
        rts

; DOS: 0x1AF50; record: flight.md#models
; `model`: d0.w = a type: where its model's head and components are.
fl_model:
        mulu.w  #TYPE,d0
        lea     dosr-TYPES-4,a0
        neg.l   d0
        move.w  -2(a0,d0.l),d0
        bsr.s   fl_resource
        subq.l  #2,a0
        move.l  a0,FL_HEAD(a6)
        moveq   #0,d0
        move.b  -$1d-1(a0),d0
        mulu.w  #6,d0
        neg.w   d0
        lea     -$20(a0,d0.w),a0
        move.l  a0,FL_COMPS(a6)
        rts

; d0.w = a type: its radius in d0.l.
fl_radius_of:
        mulu.w  #TYPE,d0
        lea     dosr-TYPES,a0
        sub.l   d0,a0
        moveq   #0,d0
        move.w  -2(a0),d0
        rts

; DOS: 0x1B0A8; record: flight.md#models
; `meshFor`: a0 = a list of meshes and how far each is good for, d0.l = how far it is:
; the mesh in a0.
fl_mesh_for:
        move.w  FL_FINER(a6),d2
        cmp.w   #-1,d2
        bne.s   .next
        asr.l   #1,d0
        moveq   #0,d2
.next   move.l  -(a0),d1
        cmp.l   d1,d0
        ble.s   .this
        subq.l  #2,a0
        bra.s   .next
.this   move.l  a0,a1
        moveq   #0,d0
        move.w  -2(a0),d0
        neg.l   d0
        lea     4(a0,d0.l),a0
        tst.w   d2
        ble.s   .done
        cmp.l   #$7fffffff,d1
        beq.s   .done
        move.b  -1(a0),d0
        and.b   #$fe,d0
        cmp.b   #$40,d0
        beq.s   .coarser
        moveq   #0,d0
        move.b  -4-1(a0),d0
        cmp.w   FL_FEWER(a6),d0
        bls.s   .done
.coarser
        subq.l  #6,a1
        moveq   #0,d0
        move.w  -2(a1),d0
        neg.l   d0
        lea     4(a1,d0.l),a0
.done   rts

; DOS: 0x1AFF0; record: flight.md#models
; `componentMesh`: a0 = a component, d0.l = how far its object is: its mesh in a0.
fl_component_mesh:
        movem.l d3-d4/a2,-(sp)
        move.l  a0,a2
        move.l  d0,d3
        move.w  FL_FEWER(a6),d4
        lea     -CP_MIDDLE(a2),a0
        tst.w   -CP_LIKE-2(a2)
        beq.s   .own
        lea     -CP_SHIFTED(a2),a0
        move.w  #4,FL_FEWER(a6)
.own    bsr.s   fl_behind
        add.l   d3,d0
        moveq   #0,d1
        move.w  -CP_MESHES-2(a2),d1
        neg.l   d1
        lea     (a2,d1.l),a0
        bsr   fl_mesh_for
        move.w  d4,FL_FEWER(a6)
        movem.l (sp)+,d3-d4/a2
        rts

; a0 = a place in the model: half of how much farther
; it is than the model's own, in d0.l.
fl_behind:
        movem.w FL_MZ(a6),d0-d2
        bsr     fl_dot_le
        ext.l   d0
        asr.l   #1,d0
        rts

; DOS: 0x1D480; record: flight.md#colours
; `colourSet`: d0.w = the squadron's number.  fview.s tells the DSP before a mesh.
fl_colour_set:
        cmp.w   #2,d0
        bhi.s   .none
        move.w  d0,FL_SET(a6)
        lea     dosr-$c1c5e,a1
        lea     fl_sets,a0
        move.b  (a0,d0.w),-1(a1)
        lsl.w   #4,d0
        lea     dosr-$c1c20,a0
        sub.w   d0,a0
        lea     dosr-$c19ec,a1
        move.l  -(a0),-(a1)
        move.l  -(a0),-(a1)
        move.l  -(a0),-(a1)
        move.l  -(a0),-(a1)
.none   rts

; DOS: 0x1B414; record: flight.md#models
; `tree`: a2 = a node, d3-d5.w = the eye, d6.w = the shift, d7 = 0 at its root: the
; components from the nearest to the farthest, behind a3.
fl_tree:
        move.w  -$c-2(a2),d0
        beq     .leaf
        move.w  -6-2(a2),d0
        ext.l   d0
        asr.l   d6,d0
        neg.w   d0
        add.w   d3,d0
        move.w  -8-2(a2),d1
        ext.l   d1
        asr.l   d6,d1
        neg.w   d1
        add.w   d4,d1
        move.w  -10-2(a2),d2
        ext.l   d2
        asr.l   d6,d2
        neg.w   d2
        add.w   d5,d2
        tst.b   d7
        bne.s   .inner
        move.l  d3,a0
        move.w  -2-2(a2),d3                ; what stays on the original's stack
        muls.w  d1,d3
        move.w  d3,FL_ONSTACK+2(a6)
        clr.w   FL_ONSTACK(a6)
        move.l  a0,d3
.inner  move.l  a2,a0
        bsr     fl_dot_le
        move.w  -$c-2(a2),d1               ; the one on the eye's side first
        move.w  -$e-2(a2),d2
        tst.w   d0
        bpl.s   .front
        exg     d1,d2
.front  move.l  a2,-(sp)
        movem.w d2/d7,-(sp)
        sub.w   d1,a2
        st      d7
        bsr.s   fl_tree
        movem.w (sp)+,d2/d7
        move.l  (sp)+,a2
        sub.w   d2,a2
        bra     fl_tree
.leaf   move.w  -$e-2(a2),d0
        move.w  d0,d2
        ext.l   d0
        lsl.l   #6,d0
        move.l  FL_COMPS(a6),a0
        sub.l   d0,a0
        move.l  FL_P+8(a6),d0
        tst.w   -CP_LIKE-2(a0)
        beq.s   .own
        movem.l d2/a0,-(sp)
        lea     -CP_SHIFTED(a0),a0
        bsr     fl_behind
        movem.l (sp)+,d2/a0
        add.l   FL_P+8(a6),d0
        cmp.w   #1,FL_FINER(a6)
        bne.s   .own
        moveq   #0,d1
        move.w  -CP_MESHES-2(a0),d1
        neg.l   d1
        cmp.l   #$7fffffff,-4(a0,d1.l)  ; good for any distance
        beq.s   .none
.own    cmp.w   #-1,FL_FINER(a6)
        bne.s   .far
        asr.l   #1,d0
.far    move.l  -CP_FARTHEST-4(a0),d1
        cmp.l   d1,d0
        bgt.s   .none
        cmp.w   #FOUND_MOST,FL_FOUND_N(a6)
        bhs.s   .none
        addq.w  #1,FL_FOUND_N(a6)
        move.w  d2,(a3)+
.none   rts

; d0-d2.l = a way: how many bits its largest part has, its sign left out, in d0.w: what
; the original's loops shift by.  Only the upper halves count.
fl_bits:
        swap    d0
        tst.w   d0
        bpl.s   .x
        neg.w   d0
.x      swap    d1
        tst.w   d1
        bpl.s   .y
        neg.w   d1
.y      swap    d2
        tst.w   d2
        bpl.s   .z
        neg.w   d2
.z      or.w    d1,d0
        or.w    d2,d0
        bfffo   d0{16:16},d0
        neg.w   d0
        add.w   #32,d0
        rts

; DOS: 0x1B12C; record: flight.md#models
; `ship`: d0.w = an object, or a shot from $3800 on.
fl_ship:
        movem.l d3-d7/a2-a4,-(sp)
        move.w  d0,d4
        cmp.w   #$3800,d0
        bhs.s   .shot
        mulu.w  #OBJECT,d0
        lea     RG-OBJECTS(a5),a2
        sub.l   d0,a2
        moveq   #0,d0
        move.b  -OB_SQUAD-1(a2),d0
        bsr     fl_colour_set
        moveq   #0,d5
        move.b  -OB_TYPE-1(a2),d5
        bra.s   .typed
.shot   sub.w   #$3800,d0
        mulu.w  #SHOT,d0
        lea     RG-SHOTS-1(a5),a2
        moveq   #0,d5
        neg.l   d0
        move.b  -1(a2,d0.l),d5
.typed  move.w  d5,d0
        bsr     fl_model
        move.l  FL_HEAD(a6),a2
        move.l  -$c-4(a2),d0
        cmp.l   FL_P+8(a6),d0
        ble     .far
        lea     -$20(a2),a4             ; its tree for this distance
        move.l  a4,a3
        moveq   #0,d3
        move.b  -$1d-1(a2),d3
        bra.s   .next
.level  moveq   #0,d0
        move.w  -2(a4),d0
        neg.l   d0
        lea     (a4,d0.l),a3
        move.l  -2-4(a4),d0
        cmp.l   FL_P+8(a6),d0
        blt.s   .tree
        subq.l  #6,a4
.next   dbra    d3,.level
.tree   movem.l d4-d5/a3,-(sp)
        move.w  d4,d0                   ; the eye in the model
        bsr     fl_place
        movem.l FL_CAM(a6),d3-d5
        sub.l   d0,d3
        sub.l   d1,d4
        sub.l   d2,d5
        add.l   d3,d3
        add.l   d4,d4
        add.l   d5,d5
        move.l  d3,d0
        move.l  d4,d1
        move.l  d5,d2
        bsr     fl_bits
        and.w   #15,d0                  ; -0x8000 has none
        move.w  d0,d6
        addq.w  #1,d0
        asr.l   d0,d3
        asr.l   d0,d4
        asr.l   d0,d5
        move.w  d5,FL_EDI(a6)
        lea     FL_T(a6),a1
        movem.w d3-d5,(a1)
        lea     FL_R0(a6),a0
        bsr     fl_dot
        move.w  d0,d3
        subq.l  #6,a1
        bsr     fl_dot                  ; R1
        move.w  d0,d4
        neg.w   d4
        subq.l  #6,a1
        bsr     fl_dot
        move.w  d0,d5
        move.l  FL_HEAD(a6),a0
        move.b  -$1e-1(a0),d0
        ext.w   d0
        sub.w   d0,d6
        bpl.s   .deep
        neg.w   d6
        asr.w   d6,d3
        asr.w   d6,d4
        asr.w   d6,d5
        moveq   #0,d6
.deep   move.l  (8,sp),a2
        subq.l  #2,a2
        lea     FL_FOUND(a6),a3
        clr.w   FL_FOUND_N(a6)
        moveq   #-1,d0
        move.l  d0,FL_ONSTACK(a6)
        moveq   #0,d7
        bsr     fl_tree
        movem.l (sp)+,d4-d5/a3
        bsr.s   fl_components
.far    moveq   #0,d0
        bsr     fl_colour_set
        movem.l (sp)+,d3-d7/a2-a4
        rts

; DOS: 0x1B690; record: flight.md#models
; `components`: d4.w = the object, d5.w = its type; FL_FOUND, FL_EDI.  The roll of an
; engine's glow is worked out once - if a word on the stack that nobody sets is 0.  It
; holds what the walk through the tree has left there; if that is not 0, the roll
; starts from the caller's EDI.
fl_components:
        movem.l d3/d6-d7/a2-a4,-(sp)
        move.w  FL_TARGET(a6),-(sp)
        clr.w   FL_MARKED(a6)
        move.w  d4,FL_SURFACEOF(a6)
        move.w  RG-2-$eb724(a5),d0
        cmp.w   d4,d0
        bne.s   .other
        move.w  d4,FL_TARGET(a6)
        move.w  #1,FL_MARKED(a6)
.other  move.l  FL_HEAD(a6),a0
        cmp.b   #2,-$1e-1(a0)
        bne.s   .near
        add.w   #$7000,FL_SURFACEOF(a6)
.near   lea     FL_FOUND(a6),a3
        move.w  FL_FOUND_N(a6),d7
        bra     .next
.part   moveq   #0,d3
        move.w  (a3)+,d3
        move.l  d3,d0
        lsl.l   #6,d0
        move.l  FL_COMPS(a6),a2
        sub.l   d0,a2
        move.w  d3,FL_COMPONENT(a6)
        move.w  FL_MARKSON(a6),-(sp)
        move.w  FL_TARGET(a6),-(sp)
        cmp.w   #2,FL_MARKED(a6)        ; the part that is aimed at
        bne.s   .aim
        clr.w   FL_MARKED(a6)
.aim    tst.w   FL_MARKED(a6)
        bne.s   .aimed
        move.w  RG-2-$eb718(a5),d0
        cmp.w   d3,d0
        beq.s   .this
        move.l  FL_HEAD(a6),a0
        moveq   #0,d1
        move.b  -$1c-1(a0),d1
        cmp.w   d1,d0
        bhs.s   .aimed
        move.w  -CP_LIKE-2(a2),d1          ; or one that is like it
        beq.s   .aimed
        cmp.w   #1,d1
        bne.s   .like
        cmp.w   #$0001,-CP_KIND-2(a2)
        bne.s   .aimed
.like   ext.l   d0
        lsl.l   #6,d0
        move.l  FL_COMPS(a6),a0
        sub.l   d0,a0
        move.w  -CP_LIKE-2(a2),d1
        cmp.w   -CP_LIKE-2(a0),d1
        bne.s   .aimed
        move.w  -CP_KIND-2(a2),d1
        cmp.w   -CP_KIND-2(a0),d1
        bne.s   .aimed
.this   move.w  #2,FL_MARKED(a6)
.aimed  moveq   #0,d6
        cmp.w   #$20,d4
        bhs.s   .whole
        move.l  FL_EXT(a6),a0
        sub.l   d3,a0
        tst.b   -$1a2-1(a0)             ; it is gone
        bne     .gone
        tst.w   -CP_AXIS-2(a2)
        beq.s   .whole
        move.b  -$1ca-1(a0),d6
        beq.s   .whole
        move.w  d6,d0
        lsl.w   #8,d0
        move.l  a2,a0
        bsr     fl_move_part
.whole  cmp.w   #$11,d5
        bne.s   .marks
        cmp.w   #$0002,-CP_KIND-2(a2)
        bne.s   .marks
        cmp.w   #$3800,d4
        bhs.s   .marks
        move.w  d4,d0
        mulu.w  #OBJECT,d0
        lea     RG-OBJECTS-OB_33(a5),a0
        moveq   #0,d1
        neg.l   d0
        tst.b   -1(a0,d0.l)
        bne.s   .hidden
        moveq   #1,d1
.hidden move.w  d1,FL_MARKSON(a6)
.marks  move.w  FL_TARGET(a6),d0
        cmp.w   #-1,d0
        beq.s   .draw
        cmp.w   #2,FL_MARKED(a6)
        bne.s   .draw
        btst    #9,d0
        beq.s   .draw
        move.w  FL_SURFACEOF(a6),FL_TARGET(a6)
.draw   move.l  a2,a0
        move.l  FL_P+8(a6),d0
        bsr     fl_component_mesh
        bsr     fl_mesh
        tst.w   d6
        beq.s   .stays
        bsr     fl_restore_part
.stays  move.w  (sp),FL_TARGET(a6)
        move.w  2(sp),FL_MARKSON(a6)
        cmp.w   #$0003,-CP_KIND-2(a2)
        bne.s   .gone
        cmp.w   #$20,d4
        bhs.s   .gone
        bsr.s   .glow
.gone   move.w  (sp)+,FL_TARGET(a6)
        move.w  (sp)+,FL_MARKSON(a6)
.next   dbra    d7,.part
        move.w  (sp)+,FL_TARGET(a6)
        movem.l (sp)+,d3/d6-d7/a2-a4
        rts
.glow   move.l  FL_HEAD(a6),a0          ; an engine: how bright it is
        moveq   #0,d0
        move.b  -$1c-1(a0),d0
        move.l  FL_EXT(a6),a0
        sub.l   d0,a0
        moveq   #0,d0
        move.b  -$1a2-1(a0),d0
        lea     dosr-$c1618,a0
        neg.w   d0
        move.w  -2(a0,d0.w*2),d3
        bpl     .dark
        cmp.w   #$ff00,d3
        bhs     .dark
        move.l  FL_ONSTACK(a6),d0
        bmi     .unknown
        bne.s   .rolled
        bsr     fl_turned
        move.w  d0,FL_EDI(a6)
        moveq   #1,d0
        move.l  d0,FL_ONSTACK(a6)
.rolled move.w  d4,d0
        mulu.w  #OBJECT,d0
        lea     RG-OBJECTS-OB_ROLL(a5),a0
        neg.l   d0
        move.w  -2(a0,d0.l),d1
        bsr     fl_middle
        beq.s   .outside
        add.w   d1,FL_EDI(a6)
        bra.s   .inside
.outside
        add.w   d1,FL_EDI(a6)
        rts
.inside move.w  FL_HEIGHT(a6),d1        ; counted from below, but by halves
        lsr.w   #1,d1
        sub.w   d1,d2
        neg.w   d2
        add.w   d1,d2
        move.w  d3,d1
        move.w  FL_EDI(a6),-(sp)
        move.w  #$100,-(sp)
        bsr     fl_sprite
        addq.l  #4,sp
.dark   rts
.unknown
        REFUSE  2                       ; a glow on a model of one component
        rts

; DOS: 0x2759C; record: flight.md#moving-parts
; `movePart`: d0.w = an angle, a0 = a component: the model's axes about the
; component's own, until `restorePart`.
fl_move_part:
        movem.l d3-d7/a2-a4,-(sp)
        st      FL_NEW(a6)
        move.w  d0,-(sp)
        moveq   #0,d0
        move.w  -CP_AXIS-2(a0),d0
        sub.l   d0,a0
        move.l  FL_HEAD(a6),a1
        move.b  -$1e-1(a1),d2
        ext.w   d2
        move.w  -(a0),d3                ; p
        move.w  -(a0),d4
        move.w  -(a0),d5
        ext.l   d3
        ext.l   d4
        ext.l   d5
        subq.w  #1,d2
        bpl.s   .large
        asr.l   #1,d3
        asr.l   #1,d4
        asr.l   #1,d5
        bra.s   .scaled
.large  lsl.l   d2,d3
        lsl.l   d2,d4
        lsl.l   d2,d5
.scaled lea     FL_T(a6),a1
        moveq   #3-1,d1
.about  move.w  -(a0),d0
        move.w  d0,(a1)+
        dbra    d1,.about
        lea     FL_T(a6),a0
        move.w  (sp)+,d0
        bsr     fl_turning
        lea     FL_MX(a6),a0
        lea     FL_SAVED(a6),a1
        moveq   #6-1,d1
.save   move.l  (a0)+,(a1)+
        dbra    d1,.save
        movem.l FL_P(a6),d0-d2
        movem.l d0-d2,(a1)
        ; u = p - p turned
        lea     FL_M(a6),a2
        neg.l   d3
        neg.l   d4
        neg.l   d5
        moveq   #3-1,d6
        lea     FL_T(a6),a3             ; three longs
.away   move.w  (a2)+,d0
        FAR15   d3
        move.l  d0,d1
        move.w  3*2-2(a2),d0
        FAR15   d4
        add.l   d0,d1
        move.w  6*2-2(a2),d0
        FAR15   d5
        add.l   d0,d1
        move.l  d1,(a3)+
        dbra    d6,.away
        movem.l FL_T(a6),d0-d2
        sub.l   d3,d0
        sub.l   d4,d1
        sub.l   d5,d2
        move.l  d0,d3
        move.l  d1,d4
        move.l  d2,d5
        lea     FL_MX(a6),a0
        lea     FL_P(a6),a3
        moveq   #3-1,d6
.place  bsr     fl_across
        add.l   d0,(a3)+
        dbra    d6,.place
        lea     FL_M(a6),a4             ; and the axes
        lea     FL_MX(a6),a3
        moveq   #3-1,d6
.row    lea     FL_SAVED(a6),a1
        moveq   #4-1,d7
        move.l  a3,a2
.axis   move.l  a4,a0
        bsr     fl_dot
        move.w  d0,(a2)
        addq.l  #6,a2
        dbra    d7,.axis
        addq.l  #2,a3
        addq.l  #6,a4
        dbra    d6,.row
        movem.l (sp)+,d3-d7/a2-a4
        rts

; DOS: 0x28100; record: flight.md#moving-parts
fl_restore_part:
        st      FL_NEW(a6)
        lea     FL_SAVED(a6),a0
        lea     FL_MX(a6),a1
        moveq   #6-1,d1
.axes   move.l  (a0)+,(a1)+
        dbra    d1,.axes
        lea     FL_P(a6),a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        rts

; ------------------------------------------------------------------- projection

; DOS: 0x5ACC4, 0x5AD60; record: flight.md#projection
; `divide`: d0.l * 256, in 640 x 480 * 512, / d1.l, rounded, in d0.l.  Changes d2.
fl_divide:
        move.l  d3,-(sp)
        move.l  d0,d3
        bpl.s   .plus
        neg.l   d0
.plus   tst.l   d1
        ble.s   .most
        ifeq    WIDTH-640
        add.l   d0,d0                   ; [EB771] = 9
        endc
        move.l  d0,d2
        lsl.l   #8,d0
        rol.l   #8,d2
        and.l   #$ff,d2
        add.l   FL_HALF(a6),d0
        bcc.s   .low
        addq.l  #1,d2
.low    cmp.l   d1,d2
        bhs.s   .most
        divu.l  d1,d2:d0
        bra.s   .sign
.most   move.l  #$7fffff00,d0
.sign   tst.l   d3
        bpl.s   .done
        neg.l   d0
.done   move.l  (sp)+,d3
        rts

; DOS: 0x5AD60; record: flight.md#projection
; `projectY`: d0.l = y, d1.l = z: the line in d0.l.
fl_project_y:
        bsr.s   fl_divide
        move.w  FL_ASPECT(a6),d1
        beq.s   .square
        tst.l   d0
        bpl.s   .down
        neg.l   d0
        bsr     fl_part16
        neg.l   d0
        bra.s   .square
.down   bsr     fl_part16
.square move.w  FL_CY(a6),d1
        ext.l   d1
        add.l   d1,d0
        rts

; Where FL_P is in the picture, if that is not beyond 65536: d0.w = x, d2.w = y, or Z.
; Keeps d1.
fl_middle:
        movem.l d1/d3,-(sp)
        move.l  FL_P(a6),d0
        move.l  FL_P+8(a6),d1
        bsr     fl_divide
        move.w  FL_CX(a6),d1
        ext.l   d1
        add.l   d1,d0
        move.l  d0,d3
        swap    d0
        tst.w   d0
        beq.s   .x
        cmp.w   #-1,d0
        bne.s   .none
.x      move.l  FL_P+4(a6),d0
        move.l  FL_P+8(a6),d1
        bsr.s   fl_project_y
        move.l  d0,d2
        swap    d0
        tst.w   d0
        beq.s   .y
        cmp.w   #-1,d0
        bne.s   .none
.y      move.w  d3,d0
        movem.l (sp)+,d1/d3
        and.b   #$fb,ccr
        rts
.none   movem.l (sp)+,d1/d3
        or.b    #4,ccr
        rts

; -------------------------------------------------------------- what a sprite is

; DOS: 0x106BC; record: flight.md#sprites
; `sprite`: d0.w = x, d2.w = y from below, d1.w = which; on the stack: its size and the
; angle; of FL_SURFACEOF, as far as FL_P.
fl_sprite:
        move.w  FL_SPRITES_N(a6),a0
        cmp.w   #SPRITES_MOST,a0
        bhs.s   .none
        addq.w  #1,FL_SPRITES_N(a6)
        add.l   a0,a0
        lea     FL_SPRITES(a6),a1
        lea     (a1,a0.l*8),a1
        move.w  FL_SURFACEOF(a6),(a1)+
        move.w  d1,(a1)+
        move.w  4(sp),(a1)+
        move.w  d0,(a1)+
        move.w  d2,(a1)+
        move.w  6(sp),(a1)+
        move.l  FL_P+8(a6),(a1)+
.none   rts

; DOS: in 0x10390, 0x54710 and 0x1B690; record: flight.md#sprites
; `turned`: how a flat picture is turned: by the axis that lies more across the view.
fl_turned:
        lea     FL_MX(a6),a0
        move.w  FL_MZ-FL_MX(a0),d0
        bpl.s   .first
        neg.w   d0
.first  move.w  FL_MZ-FL_MX+2(a0),d1
        bpl.s   .second
        neg.w   d1
.second cmp.w   d1,d0
        blt.s   .this
        addq.l  #2,a0
.this   move.w  FL_MY-FL_MX(a0),d0
        ext.l   d0
        move.w  (a0),d1
        ext.l   d1
        bmi.s   .left
        bsr     fl_atan
        neg.w   d0
        rts
.left   neg.l   d1
        bra     fl_atan

; ---------------------------------------------------------------------- objects

; DOS: 0x57158; record: flight.md#lights
; `lamps`: a3 = a ship: the explosions near it, as lights in its model's units, to
; FL_LAMPS.  FL_BURSTS has all the explosions there are.
fl_lamps:
        clr.w   FL_LAMPS_N(a6)
        tst.w   FL_BURSTS_N(a6)
        bne.s   .some
        rts
.some   movem.l d3-d7/a2-a4,-(sp)
        moveq   #0,d0
        move.b  -OB_TYPE-1(a3),d0
        bsr     fl_model
        move.l  FL_HEAD(a6),a0
        move.b  -$1e-1(a0),d6
        ext.w   d6
        move.l  #$4000,d7               ; how near
        subq.w  #1,d6
        bmi.s   .near
        add.l   d7,d7
        lsl.l   d6,d7
.near   lea     FL_BURSTS(a6),a4
        move.w  FL_BURSTS_N(a6),d5
        bra     .next
.burst  move.l  (a4)+,a2
        lea     -OB_X(a2),a0
        bsr     fl_place_at
        movem.l d0-d2,FL_T(a6)
        lea     -OB_X(a3),a0
        bsr     fl_place_at
        sub.l   d0,FL_T(a6)
        sub.l   d1,FL_T+4(a6)
        sub.l   d2,FL_T+8(a6)
        movem.l FL_T(a6),d0-d2
        bsr     fl_distance
        cmp.l   d7,d0
        bhs     .next
        move.w  FL_LAMPS_N(a6),d0
        lsl.w   #4,d0
        lea     FL_LAMPS(a6),a1
        add.w   d0,a1
        lea     -OB_R0(a3),a0
        bsr     .along
        bsr     .in_model
        lea     -OB_R1(a3),a0
        bsr     .along
        neg.l   d0                      ; before it is shifted: that rounds down
        bsr     .in_model
        lea     -OB_R2(a3),a0
        bsr     .along
        bsr     .in_model
        moveq   #$10,d1                 ; how bright
        moveq   #0,d0
        move.b  -OB_STATE-1(a2),d0
        subq.b  #2,d0
        move.b  -OB_TYPE-1(a2),d2
        cmp.b   #$83,d2
        beq.s   .small
        cmp.b   #$84,d2
        beq.s   .small
        cmp.b   #$7f,d2
        blo.s   .power
        cmp.b   #$82,d2
        bhi.s   .power
        cmp.b   #9,d0
        bhi.s   .size
        lea     fl_powers,a0
        move.w  (a0,d0.w*2),d1
.size   moveq   #4,d0
        cmp.b   -OB_SIZE-1(a2),d0
        bhi.s   .power
        add.b   -OB_SIZE-1(a2),d0
        and.w   #$ff,d0
        lsr.w   #2,d0
        mulu.w  d0,d1
        bra.s   .power
.small  cmp.b   #3,d0
        bhi.s   .power
        lea     fl_powers_small,a0
        move.w  (a0,d0.w*2),d1
.power  move.l  d1,(a1)+
        addq.w  #1,FL_LAMPS_N(a6)
        cmp.w   #LAMPS_MOST,FL_LAMPS_N(a6)
        bhs.s   .done
.next   dbra    d5,.burst
.done   movem.l (sp)+,d3-d7/a2-a4
        rts
.along  move.w  -(a0),d0                ; a product of longs, held as in fl_dot
        ext.l   d0
        muls.l  FL_T(a6),d0
        move.w  -(a0),d1
        ext.l   d1
        muls.l  FL_T+4(a6),d1
        add.l   d1,d0
        move.w  -(a0),d1
        ext.l   d1
        muls.l  FL_T+8(a6),d1
        add.l   d1,d0
        bsr     fl_hold
        ext.l   d0
        rts
.in_model
        tst.w   d6
        bmi.s   .twice
        asr.l   d6,d0
        move.l  d0,(a1)+
        rts
.twice  add.l   d0,d0
        move.l  d0,(a1)+
        rts

; DOS: 0x56C06; record: flight.md#objects
; `craft`: d3.w = the object's number, a3 = the object, FL_RADIUS.
fl_craft:
        move.l  -OB_EXT-4(a3),d0
        THERE   d0
        move.l  d0,FL_EXT(a6)
        lea     -OB_X(a3),a0
        bsr     fl_place_at
        bsr     fl_to_view
        move.l  FL_EXT(a6),a0
        lea     -$e(a0),a0
        lea     FL_P(a6),a1
        moveq   #3-1,d1
.keep   move.l  (a1)+,-(a0)
        dbra    d1,.keep
        move.l  FL_RADIUS(a6),d1
        move.l  FL_P+8(a6),d2
        move.l  d2,d0
        asr.l   #8,d0
        cmp.l   d1,d0
        bge.s   .none
        add.l   d1,d2
        ble.s   .none
        move.l  FL_P(a6),d0
        bpl.s   .x
        neg.l   d0
.x      sub.l   d1,d0
        cmp.l   d2,d0
        bge.s   .none
        move.l  FL_P+4(a6),d0
        bpl.s   .y
        neg.l   d0
.y      sub.l   d1,d0
        cmp.l   d2,d0
        bge.s   .none
        cmp.b   #$e,-OB_KIND-1(a3)
        beq.s   .unknown
        bsr     fl_orient_of
        bsr     fl_lamps
        move.w  d3,d0
        bsr     fl_ship
        clr.w   FL_LAMPS_N(a6)
        st      FL_INWORLD(a6)
        clr.l   dosr-4-$c1918
.none   rts
.unknown
        REFUSE  3                       ; an object of kind 14
        rts

; DOS: 0x56D1E, 0x1BAB4; record: flight.md#objects
; `thing`: the same for a thing of one mesh.
fl_thing:
        lea     -OB_X(a3),a0
        bsr     fl_place_at
        bsr     fl_in_view
        beq.s   .none
        bsr     fl_orient_of
        move.w  d3,FL_SURFACEOF(a6)
        moveq   #0,d1
        move.b  -OB_TYPE-1(a3),d1
        lea     dosr-$ccee8,a0
        move.w  d1,d2
        neg.w   d2
        move.l  -4(a0,d2.w*4),d0
        bne.s   .given
        move.w  d1,d0
        bsr     fl_model
        move.l  FL_COMPS(a6),a0
        moveq   #0,d0
        move.w  -CP_MESHES-2(a0),d0
        sub.l   d0,a0
        bra.s   .mesh
.given  THERE   d0
        move.l  d0,a0
.mesh
        move.l  FL_P+8(a6),d0
        bsr     fl_mesh_for
        bra     fl_mesh
.none   rts

; DOS: 0x10390; record: flight.md#sprites
; `pictureOf`: the same for what is a mesh or a flat picture, by its state.
fl_picture_of:
        lea     -OB_X(a3),a0
        bsr     fl_place_at
        bsr     fl_in_view
        beq     .none
        bsr     fl_orient_of
        movem.l d4-d5,-(sp)
        move.w  d3,FL_SURFACEOF(a6)
        moveq   #0,d4
        move.b  -OB_TYPE-1(a3),d4
        moveq   #0,d0
        move.b  -OB_STATE-1(a3),d0
        cmp.w   #$59,d4
        bne.s   .state
        move.b  -OB_OFTYPE-1(a3),d4        ; a part that broke off: of which ship, and which
        lsr.w   #1,d0
        move.w  d0,d5
        cmp.w   #$59,d4
        bne.s   .which
        REFUSE  4                       ; a part of a part
        bra     .done
.state  move.w  d4,d1
        mulu.w  #TYPE,d1
        lea     dosr-TYPES-6,a0
        neg.l   d1
        move.l  -4(a0,d1.l),d2
        beq     .done
        THERE   d2
        move.l  d2,a0
        neg.w   d0
        move.w  -2(a0,d0.w*2),d5
.which  cmp.w   #$ff00,d5
        bhs     .done
        tst.w   d5
        bmi.s   .flat
        move.w  d4,d0                   ; a component
        bsr     fl_model
        move.w  FL_MARKSON(a6),-(sp)
        moveq   #0,d0
        move.w  d5,d0
        lsl.l   #6,d0
        move.l  FL_COMPS(a6),a0
        sub.l   d0,a0
        cmp.w   #$11,d4
        bne.s   .marks
        cmp.w   #$0002,-CP_KIND-2(a0)
        bne.s   .marks
        clr.w   FL_MARKSON(a6)
        tst.b   -OB_33-1(a3)
        bne.s   .marks
        move.w  #1,FL_MARKSON(a6)
.marks  move.w  d5,FL_COMPONENT(a6)
        move.l  FL_P+8(a6),d0
        bsr     fl_component_mesh
        bsr     fl_mesh
        move.w  (sp)+,FL_MARKSON(a6)
        bra.s   .done
.flat   tst.l   FL_P+8(a6)
        bmi.s   .done
        bsr     fl_turned
        move.w  d0,-(sp)
        moveq   #0,d0
        move.b  -OB_SIZE-1(a3),d0
        lsl.w   #6,d0
        bne.s   .large
        move.w  #$100,d0
        bra.s   .size
.large  cmp.w   #$100,d0
        blo.s   .size
        add.w   #$100,d0
.size   move.w  d0,-(sp)
        bsr     fl_middle
        beq.s   .out
        neg.w   d2
        add.w   FL_HEIGHT(a6),d2
        move.w  d5,d1
        bsr     fl_sprite
.out    addq.l  #4,sp
.done   movem.l (sp)+,d4-d5
.none   rts

; DOS: 0x54710; record: flight.md#sprites
; `shot`: d3.w = its number, a3 = the shot: a mesh or a flat picture.
fl_shot:
        move.w  d3,d0
        add.w   #$3800,d0
        move.w  d0,FL_SURFACEOF(a6)
        moveq   #0,d1
        move.b  -1-1(a3),d1
        mulu.w  #TYPE,d1
        lea     dosr-TYPES-6,a0
        neg.l   d1
        move.l  -4(a0,d1.l),d2
        bne.s   .states
        tst.b   -$e-1(a3)
        beq     fl_ship
        rts
.states THERE   d2
        move.l  d2,a0
        moveq   #0,d0
        move.b  -$e-1(a3),d0
        neg.w   d0
        move.w  -2(a0,d0.w*2),d1
        cmp.w   #$ff00,d1
        bhs.s   .none
        tst.w   d1
        bmi.s   .flat
        REFUSE  5                       ; a shot that is a mesh by its state
.none   rts
.flat   tst.l   FL_P+8(a6)
        bmi.s   .none
        move.l  d4,-(sp)
        move.w  d1,d4
        bsr     fl_turned
        move.w  d0,-(sp)
        move.w  #$100,-(sp)
        bsr     fl_middle
        beq.s   .out
        move.w  FL_HEIGHT(a6),d1
        lsr.w   #1,d1
        sub.w   d1,d2
        neg.w   d2
        add.w   d1,d2
        move.w  d4,d1
        bsr     fl_sprite
.out    addq.l  #4,sp
        move.l  (sp)+,d4
        rts

; ----------------------------------------------------------------------- a frame

; DOS: 0x56574; record: flight.md#frame
; The view from the camera, onto the page a0; a1 = which of that page's groups are not
; empty, a long for each line, as the last picture on it has left them.
flight_draw:
        movem.l d3-d7/a2-a6,-(sp)
        lea     dosr-$e8000,a5
        lea     flight_space,a6
        move.l  a0,FL_PAGE(a6)
        move.l  a1,FL_DRAWN(a6)
        clr.w   FL_REFUSED(a6)
        FL_TIME 0
        tst.w   RG-2-$eb6c4(a5)
        bne     .refuse
        tst.w   RG-2-$eb6b2(a5)
        bne     .refuse
        tst.b   RG-1-$eb75d(a5)
        bne     .refuse
        tst.b   RG-1-$eb29c(a5)
        bne     .refuse
        bsr     fl_settings
        move.w  RG-2-$e2d98(a5),d0
        move.w  d0,FL_CAMERA(a6)
        cmp.w   #-1,d0
        beq     .space
        tst.w   RG-2-$e2db4(a5)
        bne     .refuse
        tst.w   RG-2-$e2db8(a5)
        bne     .refuse
        mulu.w  #OBJECT,d0
        lea     RG-OBJECTS(a5),a2
        sub.l   d0,a2
        move.w  -OB_ROLL-2(a2),d0
        move.w  -OB_A-2(a2),d1
        move.w  -OB_B-2(a2),d2
        move.w  RG-2-$e2da0(a5),d3
        move.w  RG-2-$e2da2(a5),d4
        move.w  RG-2-$e2da4(a5),d5
        bsr     fl_look
        lea     -OB_X(a2),a0
        bsr     fl_place_at
        movem.l d0-d2,FL_CAM(a6)
        bra.s   .looks
.space  move.l  RG-4-$e2d8c(a5),d3        ; from a place in space, towards the player
        move.l  d3,FL_CAM(a6)
        move.l  RG-4-$e2d90(a5),d4
        move.l  d4,FL_CAM+4(a6)
        move.l  RG-4-$e2d94(a5),d5
        move.l  d5,FL_CAM+8(a6)
        move.l  RG-4-$eb158(a5),d0
        THERE   d0
        move.l  d0,a0
        lea     -OB_X(a0),a0
        bsr     fl_place_at
        sub.l   d3,d0
        sub.l   d4,d1
        sub.l   d5,d2
        bsr     fl_angles
        move.w  d1,d2
        move.w  d0,d1
        moveq   #0,d0
        moveq   #0,d3
        move.w  RG-2-$e2da2(a5),d4
        move.w  RG-2-$e2da4(a5),d5
        sub.l   a2,a2
        bsr     fl_look
.looks  move.w  RG-2-$eb160(a5),d0
        cmp.w   FL_CAMERA(a6),d0
        bne.s   .there
        move.l  RG-4-$eb25a(a5),d0
        add.l   d0,FL_CAM(a6)
        move.l  RG-4-$eb25e(a5),d0
        add.l   d0,FL_CAM+4(a6)
        move.l  RG-4-$eb262(a5),d0
        add.l   d0,FL_CAM+8(a6)
.there  bsr     fl_window
        bsr.s   fl_scene
        movem.l (sp)+,d3-d7/a2-a6
        rts
.refuse REFUSE  6                       ; another kind of view or flight
        movem.l (sp)+,d3-d7/a2-a6
        rts

; The same, from where the camera is known.
fl_scene:
        bsr     fl_begin
        FL_TIME 1
        move.w  #$3000,FL_SURFACEOF(a6)
        bsr     fl_sky
        FL_TIME 2
        lea     RG-OBJECTS(a5),a3       ; the explosions, for `lamps`
        lea     FL_BURSTS(a6),a0
        move.w  #OBJECTS_MOST-1,d1
.burst  cmp.b   #$d,-OB_KIND-1(a3)
        bne.s   .no_burst
        tst.b   -OB_TYPE-1(a3)
        beq.s   .no_burst
        move.l  a3,(a0)+
        addq.w  #1,FL_BURSTS_N(a6)
.no_burst
        lea     -OBJECT(a3),a3
        dbra    d1,.burst
        lea     RG-OBJECTS(a5),a3
        moveq   #0,d3
.object cmp.w   #$70,d3
        bne.s   .one
        tst.b   RG-1-$eb776(a5)
        beq.s   .shots
.one    moveq   #0,d0
        move.b  -OB_TYPE-1(a3),d0
        beq.s   .next
        cmp.w   FL_CAMERA(a6),d3
        beq.s   .next
        bsr     fl_radius_of
        move.l  d0,FL_RADIUS(a6)
        move.b  -OB_KIND-1(a3),d0
        cmp.b   #5,d0
        bls.s   .craft
        cmp.b   #$e,d0
        beq.s   .craft
        cmp.b   #7,d0
        bls.s   .thing
        cmp.b   #$b,d0
        beq.s   .picture
        cmp.b   #$d,d0
        bne.s   .next
.picture
        bsr     fl_picture_of
        bra.s   .next
.thing  bsr     fl_thing
        bra.s   .next
.craft  bsr     fl_craft
.next   lea     -OBJECT(a3),a3
        addq.w  #1,d3
        cmp.w   #OBJECTS_MOST,d3
        blo.s   .object
.shots  FL_TIME 3
        lea     RG-SHOTS(a5),a3
        moveq   #0,d3
.shot   moveq   #0,d0
        move.b  -1-1(a3),d0
        beq     .next_shot
        move.b  -1(a3),d1
        subq.b  #8,d1
        cmp.b   #3,d1
        bhi     .next_shot
        bsr     fl_radius_of
        move.l  d0,FL_RADIUS(a6)
        lea     -2(a3),a0
        bsr     fl_place_shot
        bsr     fl_in_view
        beq     .next_shot
        move.b  -1-1(a3),d0
        sub.b   #$64,d0
        cmp.b   #$69-$64,d0
        bhi.s   .steady
        move.w  RG-2-$eb712(a5),d1        ; it tumbles
        move.w  d3,d0
        lsr.w   #4,d0
        move.w  d0,d2
        mulu.w  d1,d0
        lsr.l   #4,d0
        add.b   d0,-$a-1(a3)
        move.w  d3,d0
        lsr.w   #3,d0
        mulu.w  d1,d0
        lsr.l   #5,d0
        add.b   d0,-9-1(a3)
        neg.w   d2
        addq.w  #4,d2
        mulu.w  d1,d2
        lsr.l   #4,d2
        add.b   d2,-8-1(a3)
.steady moveq   #0,d0
        move.b  -$a-1(a3),d0
        lsl.w   #8,d0
        moveq   #0,d1
        move.b  -9-1(a3),d1
        lsl.w   #8,d1
        moveq   #0,d2
        move.b  -8-1(a3),d2
        lsl.w   #8,d2
        sub.l   a2,a2
        bsr     fl_orient
        bsr     fl_shot
.next_shot
        lea     -SHOT(a3),a3
        addq.w  #1,d3
        cmp.w   #SHOTS_MOST,d3
        blo     .shot
        FL_TIME 4
        bsr     fl_pictures
        FL_TIME 5
        bsr     fl_scan
        FL_TIME 6
        move.b  #$fb,dosr-1-$c5504
        rts

        ifd     GAME
; DOS: 0x56B3D, a part of 0x56574; record: flight.md#frame
; In the translated game (translate/rt/falcon/view.s): the camera is the original's own, and what the rest of
; the game reads of the original's variables is in them afterwards (translate/handover.py).  First
; `flight_look_at`: the window; then `flight_scene` with a0, a1 as above: d0.w = FL_REFUSED.
flight_look_at:
        movem.l d3-d7/a2-a6,-(sp)
        lea     dosr-$e8000,a5
        lea     flight_space,a6
        bsr     fl_settings
        bsr     fl_window
        movem.l (sp)+,d3-d7/a2-a6
        rts

flight_scene:
        movem.l d3-d7/a2-a6,-(sp)
        lea     dosr-$e8000,a5
        lea     flight_space,a6
        move.l  a0,FL_PAGE(a6)
        move.l  a1,FL_DRAWN(a6)
        clr.w   FL_REFUSED(a6)
        lea     FL_SEND(a6),a0          ; what the last picture has left, this one or another view's
        moveq   #FC_LOAD_X,d0
        move.l  d0,(a0)+
        moveq   #3,d0
        move.l  d0,(a0)+
        moveq   #FD_GAP,d0
        move.l  d0,(a0)+
        moveq   #0,d0
        move.w  RG-2-$ebf1e(a5),d0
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
        move.l  d0,(a0)+
        lea     FL_SEND(a6),a0
        moveq   #6,d0
        bsr     fl_send
        moveq   #0,d0
        move.w  RG-2-$eb6ae(a5),d0
        move.l  d0,FL_RADIUS(a6)
        move.l  RG-4-$eb28c(a5),d0
        THERE   d0
        move.l  d0,FL_EXT(a6)
        move.w  RG-2-$e2d98(a5),d0      ; the object that the camera is in is not drawn,
        move.w  RG-2-$e2db4(a5),d1      ; if it does not look at it from behind
        or.w    RG-2-$eb6c4(a5),d1
        beq.s   .in_it
        moveq   #-1,d0
.in_it  move.w  d0,FL_CAMERA(a6)
        move.l  RG-4-$e2d8c(a5),FL_CAM(a6)
        move.l  RG-4-$e2d90(a5),FL_CAM+4(a6)
        move.l  RG-4-$e2d94(a5),FL_CAM+8(a6)
        lea     RG-2-$ec174(a5),a0      ; the view's axes
        lea     FL_VX(a6),a1
        moveq   #3-1,d1
.axis   move.w  (a0),(a1)+
        move.w  $ec174-$ec18c(a0),(a1)+
        move.w  $ec174-$ec180(a0),(a1)+
        subq.l  #4,a0
        dbra    d1,.axis
        bsr     fl_scene
        move.w  FL_RADIUS+2(a6),RG-2-$eb6ae(a5)
        move.l  FL_EXT(a6),d0
        neg.l   d0
        add.l   #ptr_top,d0
        move.l  d0,RG-4-$eb28c(a5)
        tst.b   FL_INWORLD(a6)
        beq.s   .not_in
        move.b  #1,RG-1-$eb74a(a5)
.not_in bsr     fl_release              ; if there was nothing to scan
        moveq   #FC_TELL,d0
        bsr     fl_word
        bsr     fl_answer
        tst.w   d0
        beq.s   .none
        sub.w   #FD_EDGES,d0
        lsr.w   #2,d0
.none   move.w  d0,RG-2-$ebf1e(a5)
        bsr     fl_answer
        tst.l   d0
        sne     d0
        and.b   #$40,d0                 ; DOS: 0x1E8FF
        move.b  d0,dosr-1-$d4055
        bsr     fl_answer
        move.b  d0,dosr-1-$d404e
        move.w  FL_REFUSED(a6),d0
        movem.l (sp)+,d3-d7/a2-a6
        rts
        endc

; Target artefact: what the view is like, from the original's data.
fl_settings:
        move.w  dosr-2-$d4c1e,d0
        move.w  d0,FL_WIDTH(a6)
        lsr.w   #1,d0
        move.w  d0,FL_CX(a6)
        move.w  dosr-2-$d4c20,d0
        move.w  d0,FL_HEIGHT(a6)
        lsr.w   #1,d0
        move.l  RG-4-$ec170(a5),d1
        add.w   d1,d0
        move.w  d0,FL_CY(a6)
        move.l  RG-4-$eb140(a5),d0
        move.l  d0,FL_HALF(a6)
        move.w  RG-2-$eb72c(a5),d0
        move.w  d0,FL_ASPECT(a6)
        move.w  RG-2-$eb730(a5),d0
        move.w  d0,FL_FINER(a6)
        move.w  RG-2-$eb734(a5),d0
        move.w  d0,FL_FEWER(a6)
        move.w  RG-2-$eb732(a5),d0
        move.w  d0,FL_MARKSON(a6)
        move.w  RG-2-$eb71e(a5),d0
        move.w  d0,FL_TARGET(a6)
        clr.w   FL_MARKED(a6)
        move.b  RG-1-$eb74a(a5),FL_INWORLD(a6)
        move.l  #fl_back,FL_BACK(a6)
        move.l  dosr-4-$d401c,d0
        move.w  d0,FL_AWAY(a6)
        move.l  dosr-4-$d4018,d0
        move.w  d0,FL_AWAY+2(a6)
        move.l  dosr-4-$d4014,d0
        move.w  d0,FL_AWAY+4(a6)
        clr.w   FL_BURSTS_N(a6)
        clr.w   FL_LAMPS_N(a6)
        clr.w   FL_SPRITES_N(a6)
        rts

; ------------------------------------------------- the order of two meshes' objects

                rsreset
BP_AT           rs.l    1               ; one of the two: its object
BP_EXT          rs.l    1
BP_OBJECT       rs.w    1
BP_HIGH         rs.w    1
BP_LOW          rs.w    1
BP_PART         rs.w    1
BP_FACE         rs.w    1
BP_TYPE         rs.w    1
BP_RADIUS       rs.w    1
BP_ANSWER       rs.w    1
BP_SIZE         rs.b    0

; DOS: 0x1BBF4, 0x52EA0; record: flight.md#order
; `byPlane`: d0, d1 = two meshes, each its number * 256 + its open face: d0.l = 0 if
; the first one is in front, else 1.  Two meshes whose boxes meet: on which side of the
; first one's open face the eye is, and the other object.  Changes FL_P, the axes and
; the model.
fl_by_plane:
        movem.l d3-d7/a2-a4,-(sp)
        lea     -2*BP_SIZE(sp),sp
        tst.l   dosr-4-$d0e08
        bne     .first
        move.l  sp,a2
        moveq   #0,d2
        bsr     .side
        lea     BP_SIZE(sp),a2
        move.l  d1,d0                   ; more than 255 meshes: more than a word
        moveq   #1,d2
        bsr     .side
        move.l  sp,a3                   ; A; a2 = B
        move.w  BP_HIGH(a3),d0
        bsr     .apart
        beq     .second
        move.w  BP_HIGH(a2),d0
        bsr     .apart
        beq     .first
        move.w  BP_HIGH(a3),d0
        and.w   #$ff8f,d0
        bne     .refuse
        move.w  BP_HIGH(a2),d0
        and.w   #$ff8f,d0
        bne     .refuse
        tst.w   BP_HIGH(a3)
        bne.s   .b
        cmp.w   #$20,BP_LOW(a3)
        blo.s   .b
        tst.w   BP_HIGH(a2)
        bne.s   .a_none
        cmp.w   #$20,BP_LOW(a2)
        bhs     .second
.a_none clr.w   BP_RADIUS(a3)
        bra.s   .joined
.b      tst.w   BP_HIGH(a2)
        bne.s   .joined
        cmp.w   #$20,BP_LOW(a2)
        blo.s   .joined
        clr.w   BP_RADIUS(a2)
.joined moveq   #2,d7                   ; which one carries the other
        move.l  a2,a0
        move.l  a3,a1
        bsr     .carries
        beq.s   .tag
        moveq   #1,d7
        exg     a0,a1
        bsr     .carries
        beq.s   .tag
        moveq   #0,d7
.tag    cmp.w   #2,d7                   ; a2 = C, whose face it is; a3 = O
        beq.s   .chosen
        tst.w   d7
        bne.s   .turn
        cmp.w   #$70,BP_HIGH(a3)
        beq.s   .turn
        cmp.w   #$70,BP_HIGH(a2)
        beq.s   .chosen
        move.w  BP_RADIUS(a3),d0
        cmp.w   BP_RADIUS(a2),d0
        bls.s   .chosen
.turn   exg     a2,a3
.chosen move.l  BP_EXT(a2),FL_EXT(a6)
        move.l  BP_AT(a2),a0
        lea     -OB_X(a0),a0
        bsr     fl_place_at
        movem.l d0-d2,-(sp)
        movem.l FL_CAM(a6),d3-d5        ; the eye
        sub.l   d0,d3
        sub.l   d1,d4
        sub.l   d2,d5
        move.l  BP_AT(a3),a0
        lea     -OB_X(a0),a0
        bsr     fl_place_at
        sub.l   (sp)+,d0
        sub.l   (sp)+,d1
        sub.l   (sp)+,d2
        movem.l d0-d2,FL_T(a6)          ; the other one's middle
        lsl.l   #2,d0
        lsl.l   #2,d1
        lsl.l   #2,d2
        bsr     fl_bits
        bne.s   .bits
        moveq   #1,d0
.bits   move.w  d0,d6                   ; the scale
        asr.l   d0,d3
        asr.l   d0,d4
        asr.l   d0,d5
        move.w  d3,-(sp)
        move.w  d4,-(sp)
        move.w  d5,-(sp)
        movem.l FL_T(a6),d3-d5
        asr.l   d0,d3
        asr.l   d0,d4
        asr.l   d0,d5
        bsr     .in_model
        movem.w d0-d2,FL_CORNERS(a6)
        move.w  (sp)+,d5
        move.w  (sp)+,d4
        move.w  (sp)+,d3
        bsr     .in_model
        movem.w d0-d2,FL_CORNERS+6(a6)
        addq.w  #1,d6
        cmp.w   #$70,BP_HIGH(a2)
        bne.s   .near
        subq.w  #2,d6
.near   tst.w   d7
        beq.s   .plane
        bsr     .docked
        bmi.s   .plane
        beq     .other
        bra     .own
.plane  move.w  BP_TYPE(a2),d0
        bsr     fl_model
        moveq   #0,d0
        move.w  BP_PART(a2),d0
        lsl.l   #6,d0
        move.l  FL_COMPS(a6),a4
        sub.l   d0,a4
        move.l  a3,-(sp)
        move.l  BP_AT(a2),a3
        bsr     fl_orient_of
        move.l  (sp)+,a3
        tst.w   -CP_AXIS-2(a4)
        beq.s   .whole
        move.l  FL_EXT(a6),a0
        moveq   #0,d0
        move.w  BP_PART(a2),d0
        sub.l   d0,a0
        move.b  -$1ca-1(a0),d0
        beq.s   .whole
        lsl.w   #8,d0
        move.l  a4,a0
        bsr     fl_move_part
.whole  move.l  FL_EXT(a6),a0
        move.l  -$16-4(a0),d0
        move.l  a4,a0
        bsr     fl_component_mesh
        moveq   #0,d0
        move.b  -4-1(a0),d0
        move.w  d0,d1
        neg.w   d1
        lea     -$11(a0,d1.w),a1        ; its corners
        cmp.w   BP_FACE(a2),d0
        bhi.s   .face
        subq.w  #1,d0
        bra.s   .faces
.face   move.w  BP_FACE(a2),d0
.faces  moveq   #0,d1
        move.b  -2-1(a0),d1
        mulu.w  #12,d1
        neg.l   d1
        lea     (a1,d1.l),a0
        neg.w   d0
        lea     (a0,d0.w*8),a0          ; the face
        move.w  -6-2(a0),d0
        neg.w   d0
        lea     -1(a0,d0.w),a4
        moveq   #0,d0
        move.b  -1(a4),d0
        mulu.w  #6,d0
        sub.l   d0,a1                   ; and one of its corners
        lea     FL_CORNERS(a6),a4
        moveq   #3-1,d3
.corner move.l  a1,a4
.same   move.w  -2(a4),d0
        move.w  d0,d1
        and.w   #$ff00,d1
        cmp.w   #$7f00,d1
        bne.s   .value
        moveq   #0,d1                   ; another corner's
        move.b  d0,d1
        lsr.w   #1,d1
        mulu.w  #6,d1
        add.l   d1,a4
        bra.s   .same
.value  subq.l  #2,a1
        asr.w   d6,d0
        moveq   #2,d1
        sub.w   d3,d1
        lea     FL_CORNERS(a6),a4
        lea     (a4,d1.w*2),a4
        sub.w   d0,(a4)
        sub.w   d0,6(a4)
        dbra    d3,.corner
        move.l  a0,a4
        movem.w FL_CORNERS(a6),d0-d2
        bsr     fl_dot_le
        move.w  d0,d3
        move.l  a4,a0
        movem.w FL_CORNERS+6(a6),d0-d2
        bsr     fl_dot_le
        eor.w   d3,d0
        bmi.s   .own
.other  move.l  a3,a2
.own    moveq   #0,d0
        move.w  BP_ANSWER(a2),d0
        bra.s   .done
.refuse REFUSE  7                       ; the order of parts of two targets
.first  moveq   #0,d0
        bra.s   .done
.second moveq   #1,d0
.done   lea     2*BP_SIZE(sp),sp
        movem.l (sp)+,d3-d7/a2-a4
        rts

.side   move.w  d2,BP_ANSWER(a2)        ; `side`: d0 = its number and face
        moveq   #0,d2
        move.b  d0,d2
        move.w  d2,BP_FACE(a2)
        lsr.l   #8,d0
        lea     fl_names,a0
        lea     (a0,d0.w*4),a0
        move.w  (a0)+,d0
        move.w  (a0),BP_PART(a2)
        move.w  d0,BP_OBJECT(a2)
        move.b  d0,d2
        move.w  d2,BP_LOW(a2)
        lsr.w   #8,d0
        move.w  d0,BP_HIGH(a2)
        mulu.w  #OBJECT,d2
        lea     RG-OBJECTS(a5),a0
        sub.l   d2,a0
        move.l  a0,BP_AT(a2)
        move.l  -OB_EXT-4(a0),d0
        THERE   d0
        move.l  d0,BP_EXT(a2)
        moveq   #0,d2
        move.b  -OB_TYPE-1(a0),d2
        cmp.w   #$59,d2
        bne.s   .type
        move.b  -OB_OFTYPE-1(a0),d2
.type   move.w  d2,BP_TYPE(a2)
        mulu.w  #TYPE,d2
        lea     dosr-TYPES,a0
        neg.l   d2
        move.w  -2(a0,d2.l),d0
        move.w  d0,BP_RADIUS(a2)
        rts
.apart  cmp.w   #$10,d0                 ; Z: neither a ship nor a part of one
        beq.s   .is
        cmp.w   #$20,d0
        beq.s   .is
        cmp.w   #$30,d0
        beq.s   .is
        cmp.w   #$38,d0
        beq.s   .is
        cmp.w   #$78,d0
.is     rts
.carries                                ; `joined`: a0, a1: Z: the first one belongs to the second
        cmp.w   #$20,BP_LOW(a0)
        bhs.s   .not
        move.l  BP_EXT(a0),a4
        move.w  -$3e-2(a4),d0
        cmp.w   BP_LOW(a1),d0
        beq.s   .is
        cmp.w   BP_OBJECT(a1),d0
        beq.s   .is
        cmp.w   #$0212,-$61-2(a4)
        bne.s   .is
        move.w  -$2c-2(a4),d0
        cmp.w   BP_LOW(a1),d0
        rts
.not    moveq   #1,d0
        rts
.in_model                               ; d3-d5.w: in the axes of a2's object: d0-d2.w
        movem.w d3-d5,-(sp)
        move.l  BP_AT(a2),a0
        lea     -OB_R0(a0),a0
        movem.w (sp),d0-d2
        bsr     fl_dot_le
        move.w  d0,d3
        move.l  BP_AT(a2),a0
        lea     -OB_R1(a0),a0
        movem.w (sp),d0-d2
        bsr     fl_dot_le
        move.w  d0,d4
        neg.w   d4
        move.l  BP_AT(a2),a0
        lea     -OB_R2(a0),a0
        movem.w (sp)+,d0-d2
        bsr     fl_dot_le
        move.w  d0,d2
        move.w  d3,d0
        move.w  d4,d1
        rts
.docked move.w  BP_TYPE(a3),d0          ; one that lies in the other's dock: N: it does not;
        bsr     fl_model                ; Z: the other one is in front
        move.l  FL_HEAD(a6),a0
        move.w  -$1a-2(a0),d3
        asr.w   #1,d3
        move.w  BP_TYPE(a3),d0
        bsr.s   .class
        move.w  -$c7b84+$c7b80-2(a0),d0
        cmp.w   d3,d0
        bne.s   .free
        move.w  BP_TYPE(a2),d0
        bsr     fl_model
        move.l  FL_HEAD(a6),a0
        move.w  -$14-2(a0),d3
        move.w  BP_TYPE(a2),d0
        bsr.s   .class
        move.w  -$c7b88+$c7b80-2(a0),d0
        move.w  d3,d1
        asr.w   #1,d1
        cmp.w   d1,d0
        bne.s   .free
        asr.w   d6,d3
        cmp.w   FL_CORNERS+6+4(a6),d3
        ble.s   .c
        moveq   #0,d0
        rts
.c      moveq   #1,d0
        rts
.free   moveq   #-1,d0
        rts
.class  mulu.w  #TYPE,d0
        lea     dosr-TYPES-15,a0
        moveq   #0,d1
        neg.l   d0
        move.b  -1(a0,d0.l),d1
        mulu.w  #236,d1
        lea     dosr-$c7b80,a0
        sub.l   d1,a0
        rts
