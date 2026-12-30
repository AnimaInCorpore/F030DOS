; The 3D view in 16-bit colours: what the engine draws goes straight to the Falcon's hidden
; page instead of to a picture of bytes that is converted afterwards.  Used while the game is
; played; everything else, and any view that needs something this file lacks, goes the old way.
;
; v16_on: 0 off; 1 the view is drawn here; -1 for lock.py: here and by the translated code, too.
; v16_page: the first pixel of the view's line 0, its lowest: the engine's picture is upside
; down, and DOS turns it over when it copies it to the screen (0x3E49).  Points, edges and brightness are worked out as DOS does.
; Registers as in the translated code: d0-d5 AX BX CX DX SI DI, a2 DS (0x7FFF below its first
; byte).  A byte's address goes down as its offset goes up, so textures are read mirrored.
; Target: MC68030.

V16W    equ     208                     ; the view
V16H    equ     128
LINE16  equ     -640                    ; bytes from one line of the picture to the next

; a corner; S is the line (or the column) it stands on, T where on it
        rsreset
V_X     rs.l    1
V_Y     rs.l    1
V_Z     rs.l    1
V_U     rs.l    1
V_V     rs.l    1
V_S     rs.l    1
V_T     rs.l    1
V_IZ    rs.l    1                       ; 2^n / z, below 2^30
V_UZ    rs.l    1
V_VZ    rs.l    1
V_L     rs.l    1                       ; twice the brightness
V_R     rs.l    1                       ; S as DOS rounds it (word)
VSIZE   rs.w    0

; what changes from line to line: how much, and what it is
        rsreset
S_T0    rs.l    2                       ; where the line begins
S_T1    rs.l    2                       ; and ends
S_L0    rs.l    2
S_L1    rs.l    2
S_IZ    rs.l    2                       ; at its beginning
S_UZ    rs.l    2
S_VZ    rs.l    2
S_VE    rs.l    2                       ; V / z at its end: columns
S_GU    rs.l    1                       ; along the line, for each point
S_GV    rs.l    1
S_GIZ   rs.l    1
S_M     rs.l    1                       ; 2^m / 2^32, so that 2^m / iz * uz is a place in the texture
S_RUN   rs.w    1                       ; lines before something else begins
S_Y     rs.w    1                       ; the line's number
S_REST  rs.w    1                       ; points of the line behind this brightness
S_DIR   rs.w    1
S_TEX   rs.l    1                       ; the texture's last texel, its lowest address
S_MASK  rs.w    1                       ; (height - 1) * width
S_LSR   rs.w    1                       ; 16 - log2 of the width
S_LAST  rs.w    1                       ; the last line
S_N     rs.w    1                       ; corners
S_VTX   rs.l    1                       ; the first of them
S_END   rs.l    1                       ; behind the last
S_NEXT0 rs.l    1                       ; the corner the edge of the beginnings goes to
S_NEXT1 rs.l    1
S_DRAW  rs.l    1                       ; what draws the lines
S_LG    rs.w    2                       ; log2 of width and height
S_WAY   rs.w    1                       ; what kind of face
S_BIG   rs.w    1                       ; bits of u and v above the lowest eight
S_DS    rs.l    1                       ; the engine's data
S_SPAN  rs.w    2                       ; how far the brightness goes on the way, / 64
S_POS   rs.w    1                       ; number of the next point + of the line
S_H     rs.w    1                       ; twice the next brightness
S_WIDE  rs.w    1                       ; the line's points, less one
S_SEG   rs.w    1                       ; the texture's segment, for rt/faces.s
S_IX    rs.l    1                       ; 1/z, u/z, v/z, u, v, brightness on the way: lines with regard to z
S_UX    rs.l    1
S_VX    rs.l    1
S_PU    rs.l    1
S_PV    rs.l    1
S_LX    rs.l    1
S_DL    rs.l    1
S_FAR   rs.l    1                       ; the greatest 1/z
SSIZE   rs.w    0

WAY_FLAT equ    0                       ; floors and ceilings: z is the same along a line
WAY_WALL equ    1                       ; columns, the same
WAY_NEAR equ    2                       ; lines without regard to z
WAY_DEEP equ    3                       ; lines with it

; \1 (state) from field \2 of the corners a0 to a1; d7 = 2^31 / lines, d6 = lines gone by.  Changes d0-d3
ALONG   macro
        move.l  \2(a0),d0
        move.l  \2(a1),d1
        sub.l   d0,d1
        muls.l  d7,d2:d1
        add.l   d2,d2
        tst.w   d6
        beq.s   .a\@
        move.l  d2,d3
        muls.l  d6,d3
        add.l   d3,d0
.a\@:   move.l  d0,\1+4(a6)
        move.l  d2,\1(a6)
        endm
; Before something else is drawn to the page: the faces the DSP still has.  Changes nothing
SYNC16  macro
        tst.b   faces_on
        beq.s   .s\@
        bsr     p16_sync
.s\@:
        endm
; DOS: 0xE345(si = corners of 12 bytes, cx = how many, bx = the texture's record)
x_0e345:
        tst.b   v16(pc)
        bne.s   .here
        rts
.here   tst.b   faces_on
        beq.s   .self
        movem.l d0/d2-d3/a3-a4/a6,-(a7)
        bsr     p16_face
        movem.l (a7)+,d0/d2-d3/a3-a4/a6
        bcc.s   .drawn
.self   movem.l d0-d5/a2-a6,-(a7)
        bsr     p16_poly
        movem.l (a7)+,d0-d5/a2-a6
.drawn  tst.b   v16(pc)
        bmi.s   .both
        addq.l  #4,a7
.both   rts

p16_poly:
        lea     p16_state,a6
        move.l  a2,S_DS(a6)
; the texture
        move.w  #$7ffe,d7
        sub.w   d1,d7
        lea     (a2,d7.w),a0
        move.w  (a0),d0                 ; width
        move.w  -6(a0),d3               ; (height - 1) * width
        moveq   #0,d6
        move.w  -4(a0),d6               ; segment
        move.w  d3,S_MASK(a6)
        moveq   #31,d5
        moveq   #0,d1
        move.w  d0,d1
        bfffo   d1{0:32},d7
        sub.w   d7,d5
        move.w  d5,S_LG(a6)
        add.w   d0,d3
        moveq   #0,d1
        move.w  d3,d1
        bfffo   d1{0:32},d7
        neg.w   d7
        add.w   #31,d7
        sub.w   d5,d7
        move.w  d7,S_LG+2(a6)
        moveq   #16,d7
        sub.w   d5,d7
        move.w  d7,S_LSR(a6)
        SEGA    a1
        sub.l   d1,a1                   ; the last texel
        add.l   #$8000,a1
        move.l  a1,S_TEX(a6)
; the corners: DOS has the first one last
        move.w  d2,S_N(a6)
        lea     p16_corners,a4
        move.l  a4,S_VTX(a6)
        move.w  d2,d0
        mulu.w  #VSIZE,d0
        lea     (a4,d0.l),a1
        move.l  a1,S_END(a6)
        move.w  #$7ffe,d7
        sub.w   d4,d7
        lea     (a2,d7.w),a0
        move.w  -2(a0),d7               ; y of the first
        swap    d7
        clr.w   d7                      ; no other y, nothing to cut off yet
        move.l  #$7fff8000,a5           ; z: least, greatest
        move.w  d2,d6
        subq.w  #1,d6
        moveq   #0,d5                   ; all bits of u and v
.corner lea     -VSIZE(a1),a1
        move.w  -4(a0),d2               ; z
        move.w  (a0),d0
        clr.w   2(a1)
        move.w  d0,(a1)
        bpl.s   .xp
        neg.w   d0
.xp     cmp.w   d2,d0
        blt.s   .xin
        bset    #0,d7
.xin    move.w  -2(a0),d0
        move.w  d0,V_Y(a1)
        clr.w   V_Y+2(a1)
        swap    d7
        cmp.w   d0,d7
        beq.s   .ysame
        bset    #17,d7
.ysame  swap    d7
        tst.w   d0
        bpl.s   .yp
        neg.w   d0
.yp     cmp.w   d2,d0
        blt.s   .yin
        bset    #0,d7
.yin    move.w  d2,V_Z(a1)
        clr.w   V_Z+2(a1)
        move.l  a5,d0
        cmp.w   d0,d2
        ble.s   .nomax
        move.w  d2,d0
.nomax  swap    d0
        cmp.w   d0,d2
        bge.s   .nomin
        move.w  d2,d0
.nomin  swap    d0
        move.l  d0,a5
        moveq   #0,d0
        move.b  -8(a0),d0               ; u: its high byte
        move.w  d0,V_U(a1)
        move.w  -10(a0),d1
        move.w  S_LG(a6),d3
        lsr.w   d3,d1
        move.w  d1,V_V(a1)
        lea     -12(a0),a0
        dbra    d6,.corner
; which way DOS draws it: 0xE432
        moveq   #WAY_FLAT,d5
        btst    #1,d7
        beq.s   .way
        moveq   #WAY_WALL,d5
        move.w  $7ffe-$c788(a2),d0
        cmp.w   $7ffe-$c800(a2),d0
        beq.s   .way
        moveq   #WAY_DEEP,d5
        move.l  a5,d0
        move.w  d0,d1
        swap    d0
        tst.w   d0
        bmi.s   .way
        addq.w  #1,d0
        lsl.w   #2,d0
        lsr.w   #1,d0
        cmp.w   d0,d1
        bgt.s   .way
        moveq   #WAY_NEAR,d5
.way    move.w  d5,S_WAY(a6)
; u and v: mirrored, and not further from 0 than need be
        move.w  d7,-(a7)
        bsr     p16_shift
        move.w  (a7)+,d7
        btst    #0,d7
        beq.s   .inside
        bsr     p16_clip
        cmp.w   #3,S_N(a6)
        blt     p16_none
.inside bsr     p16_project
        bcs     p16_none
        bsr     p16_places
        bra     p16_scan
p16_none:
        rts

; All u become (a multiple of the width) - u - .5, the least below the width; v likewise.
p16_shift:
        moveq   #V_U,d5
        move.w  S_LG(a6),d4
        clr.w   S_BIG(a6)
        bsr.s   .one
        moveq   #V_V,d5
        move.w  S_LG+2(a6),d4
.one    moveq   #1,d3
        lsl.w   d4,d3
        subq.w  #1,d3                   ; the period less one
        moveq   #0,d0                   ; the greatest
        move.l  S_VTX(a6),a0
        add.l   d5,a0
        move.w  S_N(a6),d6
        subq.w  #1,d6
        move.w  d6,d2
.most   move.w  (a0),d1
        cmp.w   d0,d1
        bls.s   .less
        move.w  d1,d0
.less   lea     VSIZE(a0),a0
        dbra    d6,.most
        or.w    d3,d0                   ; the last one of its period
        move.w  d0,d1
        lsr.w   #8,d1
        or.w    d1,S_BIG(a6)
        move.l  S_VTX(a6),a0
        add.l   d5,a0
.turn   move.w  d0,d1
        sub.w   (a0),d1
        move.w  d1,(a0)
        move.w  #$8000,2(a0)
        lea     VSIZE(a0),a0
        dbra    d2,.turn
        rts

; ---- the four sides: |x| < z, |y| < z.  DOS: 0xDA46 -----------------------------------------
; d0 = how far the corner at \2 is inside
FARIN   macro                           ; which side, corner
        move.l  V_Z(\2),d0
        ifeq    \1-0
        add.l   V_X(\2),d0
        endc
        ifeq    \1-1
        sub.l   V_X(\2),d0
        endc
        ifeq    \1-2
        sub.l   V_Y(\2),d0
        endc
        ifeq    \1-3
        add.l   V_Y(\2),d0
        endc
        endm
; field \1 of the new corner a3, between a0 (inside) and a2; d7 = how far, 16.16
MIDWAY  macro
        move.l  \1(a2),d1
        move.l  \1(a0),d3
        sub.l   d3,d1
        muls.l  d7,d2:d1
        move.w  d2,d1
        swap    d1
        add.l   d3,d1
        move.l  d1,\1(a3)
        endm
; z of a new corner is what the side says, as in DOS
ONSIDE  macro
        ifeq    \1-0
        move.l  V_X(a3),d1
        neg.l   d1
        endc
        ifeq    \1-1
        move.l  V_X(a3),d1
        endc
        ifeq    \1-2
        move.l  V_Y(a3),d1
        endc
        ifeq    \1-3
        move.l  V_Y(a3),d1
        neg.l   d1
        endc
        move.l  d1,V_Z(a3)
        lea     VSIZE(a3),a3
        endm
SIDE    macro                           ; which: from S_VTX to a3 and on
        move.l  S_VTX(a6),a0
        move.l  S_END(a6),a1
        move.l  a3,a4                   ; the first new one
        lea     -VSIZE(a1),a2           ; the one before the first
        FARIN   \1,a2
        move.l  d0,d5
.next\@:
        FARIN   \1,a0
        move.l  d0,d6                   ; this one, and the one before: d5
        ble     .out\@
        tst.l   d5
        bgt.s   .keep\@
        move.l  d6,d0                   ; it comes in: a0 inside, a2 outside
        move.l  d6,d1
        sub.l   d5,d1
        bsr     p16_ratio
        MIDWAY  V_X
        MIDWAY  V_Y
        MIDWAY  V_U
        MIDWAY  V_V
        ONSIDE  \1
.keep\@:
        move.l  a0,a2
        movem.l (a0),d0-d4
        movem.l d0-d4,(a3)
        lea     VSIZE(a3),a3
        bra.s   .done\@
.out\@: tst.l   d5
        ble.s   .was\@
        move.l  d5,d0                   ; it goes out: a2 inside, a0 outside
        move.l  d5,d1
        sub.l   d6,d1
        bsr     p16_ratio
        exg     a0,a2
        MIDWAY  V_X
        MIDWAY  V_Y
        MIDWAY  V_U
        MIDWAY  V_V
        exg     a0,a2
        ONSIDE  \1
.was\@: move.l  a0,a2
.done\@:
        move.l  d6,d5
        lea     VSIZE(a0),a0
        cmp.l   a1,a0
        bne     .next\@
        move.l  a4,S_VTX(a6)
        move.l  a3,S_END(a6)
        cmp.l   a4,a3
        beq     p16_gone
        endm

p16_clip:
        lea     p16_corners+8*VSIZE,a3
        SIDE    0
        lea     p16_corners,a3
        SIDE    1
        lea     p16_corners+16*VSIZE,a3
        SIDE    2
        lea     p16_corners,a3
        SIDE    3
        move.l  S_END(a6),d0
        sub.l   S_VTX(a6),d0
        divu.w  #VSIZE,d0
        move.w  d0,S_N(a6)
        rts
p16_gone:
        clr.w   S_N(a6)
        rts
; d0 / d1 -> d7, 16.16; 0 < d0 < d1
p16_ratio:
        move.l  d0,d7
        clr.w   d7
        swap    d7
        swap    d0
        clr.w   d0
        divu.l  d1,d7:d0
        move.l  d0,d7
        rts

; ---- where the corners are on the screen, and how bright.  DOS: 0xE1D0, 0xE4A0 ----------------
; carry: do not draw it
p16_project:
        move.l  S_DS(a6),a2
        move.w  $7ffe-$2472(a2),d4
        ext.l   d4                      ; half the width
        move.w  $7ffe-$2470(a2),d5
        ext.l   d5                      ; half the height
        move.l  S_VTX(a6),a0
        moveq   #-1,d7
        lsr.l   #1,d7
.least  cmp.l   V_Z(a0),d7              ; the least z
        ble.s   .more
        move.l  V_Z(a0),d7
.more   lea     VSIZE(a0),a0
        cmp.l   S_END(a6),a0
        bne.s   .least
        cmp.l   #$100,d7
        ble     .away
        bfffo   d7{0:32},d0             ; 1 / z is a power of two over z: 2^29 to 2^30 at most
        moveq   #29,d1
        sub.w   d0,d1
        moveq   #0,d6
        bset    d1,d6
        move.l  S_VTX(a6),a0
        moveq   #0,d7                   ; the greatest 1 / z
.next   move.l  V_Z(a0),a1
        move.l  (a0),d0
        muls.l  d4,d1:d0
        swap    d1
        swap    d0
        move.w  d0,d1
        clr.w   d0
        move.l  a1,d2
        divs.l  d2,d1:d0
        move.w  $7ffe-$2474(a2),d3
        swap    d3
        clr.w   d3
        add.l   d3,d0                   ; x on the screen
        move.l  V_Y(a0),d3
        muls.l  d5,d1:d3
        swap    d1
        swap    d3
        move.w  d3,d1
        clr.w   d3
        divs.l  d2,d1:d3
        move.w  $7ffe-$2476(a2),d1
        swap    d1
        clr.w   d1
        add.l   d1,d3                   ; y
        bpl.s   .top
        moveq   #0,d3
.top    cmp.w   #WAY_WALL,S_WAY(a6)
        bne.s   .lines
        exg     d0,d3
.lines  move.l  d3,V_S(a0)
        move.l  d3,d1
        add.l   #$41,d1
        swap    d1
        move.w  d1,V_R(a0)
        add.l   #$41,d0                 ; rounded like that, but never beyond the border
        cmp.l   #$200,d0
        bge.s   .low
        move.l  #$200,d0
.low    move.l  #V16W<<16-$300,d1
        cmp.w   #WAY_WALL,S_WAY(a6)
        bne.s   .wide
        move.l  #V16H<<16-$300,d1
.wide   cmp.l   d1,d0
        ble.s   .high
        move.l  d1,d0
.high   move.l  d0,V_T(a0)
        moveq   #0,d0
        move.l  d6,d1
        divu.l  d2,d1:d0
        move.l  d0,V_IZ(a0)
        cmp.l   d7,d0
        bls.s   .far
        move.l  d0,d7
.far    bsr     p16_light
        lea     VSIZE(a0),a0
        cmp.l   S_END(a6),a0
        bne     .next
        move.l  d7,S_FAR(a6)
        moveq   #0,d0                   ; no carry
        rts
.away   move.w  #1,ccr
        rts
; places in the texture, divided by z: a number of bits so that nothing runs over
p16_places:
        move.l  S_FAR(a6),d7
        move.w  S_WAY(a6),d0
        cmp.w   #WAY_NEAR,d0
        beq     .near
        bfffo   d7{0:32},d1             ; q = bits of the greatest 1 / z - 6, and what u and v
        moveq   #26,d5                  ; have above eight, but at least log2 of the width
        sub.w   d1,d5
        moveq   #0,d1
        move.w  S_BIG(a6),d1
        bfffo   d1{0:32},d1
        sub.w   d1,d5
        add.w   #32,d5
        cmp.w   S_LG(a6),d5
        bge.s   .q
        move.w  S_LG(a6),d5
.q      moveq   #0,d1                   ; m - 32 = q - log2 of the width
        move.w  d5,d1
        sub.w   S_LG(a6),d1
        moveq   #1,d2
        lsl.l   d1,d2
        move.l  d2,S_M(a6)
        move.w  d5,d6                   ; u: q
        sub.w   S_LG(a6),d6
        add.w   S_LG+2(a6),d6           ; v: q + log2 height - log2 width
        cmp.w   #WAY_WALL,d0
        bne.s   .vq
        move.w  d5,d6                   ; for a column v * 2^(32 + log2 width): q + 16 - 2 * log2 width
        add.w   #16,d6
        sub.w   S_LG(a6),d6
        sub.w   S_LG(a6),d6
.vq     move.l  S_VTX(a6),a0
.scale  move.l  V_IZ(a0),d0
        move.l  V_U(a0),d1
        muls.l  d0,d2:d1
        lsr.l   d5,d1
        moveq   #32,d3
        sub.w   d5,d3
        lsl.l   d3,d2
        or.l    d2,d1
        move.l  d1,V_UZ(a0)
        move.l  V_V(a0),d1
        muls.l  d0,d2:d1
        lsr.l   d6,d1
        moveq   #32,d3
        sub.w   d6,d3
        lsl.l   d3,d2
        or.l    d2,d1
        move.l  d1,V_VZ(a0)
        lea     VSIZE(a0),a0
        cmp.l   S_END(a6),a0
        bne.s   .scale
        rts
.near   move.l  S_VTX(a6),a0            ; 12 bits and 20 of a fraction
.plain  move.l  V_U(a0),d1
        lsl.l   #4,d1
        move.l  d1,V_UZ(a0)
        move.l  V_V(a0),d1
        lsl.l   #4,d1
        move.l  d1,V_VZ(a0)
        lea     VSIZE(a0),a0
        cmp.l   S_END(a6),a0
        bne.s   .plain
        rts

; Twice the brightness of the corner a0, 0 to 30, 16.16: its distance times one number and
; two others added.  DOS: 0xE4A0, 0xE51A.  0, as the texture is, where [0x2688] says so: 0xF111, 0xE6C6.
; Keeps d4-d7/a0/a2/a6
p16_light:
        move.l  S_DS(a6),a1
        tst.w   $7ffe-$2688(a1)
        bne.s   .shaded
        clr.l   V_L(a0)
        rts
.shaded movem.l d4-d7,-(a7)
        move.l  (a0),d0
        muls.l  d0,d1:d0
        move.l  V_Y(a0),d2
        muls.l  d2,d3:d2
        add.l   d2,d0
        addx.l  d3,d1
        move.l  V_Z(a0),d2
        muls.l  d2,d3:d2
        add.l   d2,d0
        addx.l  d3,d1                   ; the square, 32.32
        bfffo   d1{0:32},d2             ; it is at least z * z
        cmp.w   #32,d2
        beq.s   .tiny
        and.w   #$1e,d2                 ; an even number of bits up: 2^30 to 2^32
        beq.s   .up
        lsl.l   d2,d1
        moveq   #32,d3
        sub.w   d2,d3
        lsr.l   d3,d0
        or.l    d0,d1
.up     move.l  d1,d0                   ; the root of d1, 16 bits
        moveq   #24,d3
        lsr.l   d3,d0
        lea     p16_roots(pc),a1
        moveq   #0,d3
        move.b  (a1,d0.w),d3            ; 8 bits of it, for the middle of what begins so
        lsl.w   #8,d3
        move.b  #$80,d3
        move.l  d1,d0
        divu.w  d3,d0
        bvs.s   .most
        and.l   #$ffff,d0
        add.l   d3,d0
        lsr.l   #1,d0
        move.l  d0,d1
        bra.s   .root
.most   moveq   #0,d1
        not.w   d1
.root   lsr.w   #1,d2                   ; half as many bits down: the distance, 16.16
        swap    d1
        clr.w   d1
        lsr.l   d2,d1
        bra.s   .light
.tiny   moveq   #0,d1
.light  lsr.l   #5,d1
        moveq   #0,d0
        move.w  G-(GFXD+$64c+1),d0
        mulu.l  d0,d2:d1
        lsr.l   #6,d1
        move.w  G-(GFXD+$650+1),d0
        swap    d0
        clr.w   d0
        add.l   d0,d1
        bpl.s   .pos
        moveq   #0,d1
.pos    move.w  G-(GFXD+$64e+1),d0
        swap    d0
        clr.w   d0
        add.l   d0,d1
        cmp.l   #$f0000,d1
        bls.s   .max
        move.l  #$f0000,d1
.max    add.l   d1,d1
        move.l  d1,V_L(a0)
        movem.l (a7)+,d4-d7
        rts

; ---- the lines ------------------------------------------------------------------------------
; Which corner comes first, and on from edge to edge.  DOS: 0xED26, 0xEE84, 0xF9F2, 0xFB36
p16_scan:
        btst    #0,S_WAY+1(a6)          ; walls have no need of them
        bne.s   .maybe
        cmp.w   #WAY_FLAT,S_WAY(a6)
        bne.s   .slopes
        bra.s   .need
.maybe  cmp.w   #WAY_DEEP,S_WAY(a6)
        bne.s   .slopes
.need   bsr     p16_slopes
.slopes move.l  S_VTX(a6),a0
        move.l  S_END(a6),a1
        move.l  a0,a2                   ; the first line's corner
        move.l  V_S(a0),d0
        move.l  d0,d1                   ; the last line
.look   lea     VSIZE(a0),a0
        cmp.l   a1,a0
        beq.s   .seen
        move.l  V_S(a0),d2
        cmp.l   d0,d2
        bge.s   .later
        move.l  d2,d0
        move.l  a0,a2
.later  cmp.l   d1,d2
        ble.s   .look
        move.l  d2,d1
        bra.s   .look
.seen   swap    d1
        move.w  #V16H-1,d2
        cmp.w   #WAY_WALL,S_WAY(a6)
        bne.s   .border
        move.w  #V16W-1,d2
.border cmp.w   d2,d1
        ble.s   .last
        move.w  d2,d1
.last   move.w  d1,S_LAST(a6)
; the edge that goes to the next corners of the list and the one that goes back
        move.l  a2,a3                   ; back from here, on from a2
        move.w  V_R(a2),d5              ; the first line
        lea     VSIZE(a2),a0
        cmp.l   a1,a0
        bne.s   .n1
        move.l  S_VTX(a6),a0
.n1     move.l  a2,a4
        cmp.w   V_R(a0),d5
        bne.s   .n2
        move.l  a0,a2
.n2     move.l  a4,a0
        bsr     .before
        cmp.w   V_R(a0),d5
        bne.s   .n3
        move.l  a4,a2
        move.l  a0,a3
.n3     tst.w   d5
        bpl.s   .n4
        moveq   #0,d5
.n4     cmp.w   #WAY_WALL,S_WAY(a6)
        beq.s   .walls
        move.l  a3,a0                   ; lines begin at the edge that goes back
        bsr     p16_back
        move.l  a2,a0
        bsr     p16_on
        lea     p16_draw(pc),a0
        bra.s   .begin
.walls  move.l  a2,a0                   ; columns at that of those going on
        bsr     w16_on
        move.l  a3,a0
        bsr     w16_back
        lea     p16_draw(pc),a0
.begin  move.w  S_WAY(a6),d0
        move.l  (a0,d0.w*4),S_DRAW(a6)
.run    move.w  S_LAST(a6),d0
        sub.w   d5,d0
        bmi     .rts
        beq     .lastone
; the next corners: done with an edge?
.edge0  move.l  S_NEXT0(a6),a0
        cmp.w   V_R(a0),d5
        blt.s   .edge1
        cmp.w   #WAY_WALL,S_WAY(a6)
        beq.s   .wall0
        bsr     p16_back
        bra.s   .edge0
.wall0  bsr     w16_on
        bra.s   .edge0
.edge1  move.l  S_NEXT1(a6),a0
        cmp.w   V_R(a0),d5
        blt.s   .how
        cmp.w   #WAY_WALL,S_WAY(a6)
        beq.s   .wall1
        bsr     p16_on
        bra.s   .edge1
.wall1  bsr     w16_back
        bra.s   .edge1
.how    move.l  S_NEXT0(a6),a0
        move.w  V_R(a0),d0
        move.l  S_NEXT1(a6),a0
        cmp.w   V_R(a0),d0
        ble.s   .near
        move.w  V_R(a0),d0
.near   move.w  S_LAST(a6),d1
        cmp.w   d1,d0
        blt.s   .till
        addq.w  #1,d1                   ; to the end
        move.w  d1,d0
.till   sub.w   d5,d0                   ; lines
        bgt.s   .many
.lastone
        moveq   #1,d0
.many   move.w  d5,S_Y(a6)
        cmp.w   #WAY_WALL,S_WAY(a6)
        beq.s   .columns
        add.w   d0,d5
        move.w  d0,S_RUN(a6)
        move.w  d5,-(a7)
        move.w  S_Y(a6),d0
        muls.w  #LINE16,d0
.go     move.l  v16_page(pc),a4
        add.l   d0,a4
        lea     p16_lights(pc),a5
        move.l  S_DRAW(a6),a0
        jsr     (a0)
        move.w  (a7)+,d5
        bra     .run
.columns
        move.w  d0,S_RUN(a6)
        add.w   d5,d0
        move.w  d0,-(a7)
        moveq   #0,d0
        move.w  d5,d0
        add.l   d0,d0
        bra.s   .go
.before cmp.l   S_VTX(a6),a0
        bne.s   .b1
        move.l  S_END(a6),a0
.b1     lea     -VSIZE(a0),a0
.rts    rts

p16_draw:
        dc.l    p16_flat,p16_wall,p16_near,p16_deep

; the edge that starts at the corner a0; d5 = the line it is needed for
; d7 = 2^31 / lines, d6 = lines between a0 and d5, a1 = the corner it goes to
SPAN16  macro
        moveq   #0,d7
        move.w  V_R(a1),d7
        sub.w   V_R(a0),d7
        bpl.s   .s\@
        moveq   #0,d7
.s\@:   move.l  p16_part(pc,d7.w*4),d7
        moveq   #0,d6
        move.w  d5,d6
        sub.w   V_R(a0),d6
        ext.l   d6
        endm
p16_after:
        lea     VSIZE(a0),a1
        cmp.l   S_END(a6),a1
        bne.s   .rts
        move.l  S_VTX(a6),a1
.rts    rts
p16_prior:
        move.l  a0,a1
        cmp.l   S_VTX(a6),a1
        bne.s   .b1
        move.l  S_END(a6),a1
.b1     lea     -VSIZE(a1),a1
        rts

p16_part:                               ; 2^31 / n, a little less
        dc.l    0,$7fffffff
RN      set     2
        rept    V16W+48
        dc.l    $7fffffff/RN
RN      set     RN+1
        endr

p16_back:                               ; lines begin here
        bsr     p16_prior
        move.l  a1,S_NEXT0(a6)
        SPAN16
        ALONG   S_T0,V_T
        ALONG   S_L0,V_L
        ALONG   S_UZ,V_UZ
        ALONG   S_VZ,V_VZ
        cmp.w   #WAY_NEAR,S_WAY(a6)
        beq.s   .rts
        ALONG   S_IZ,V_IZ
.rts    rts
p16_on:                                 ; and end here
        bsr     p16_after
        move.l  a1,S_NEXT1(a6)
        SPAN16
        ALONG   S_T1,V_T
        ALONG   S_L1,V_L
        cmp.w   #WAY_NEAR,S_WAY(a6)
        bne.s   .rts
        ALONG   S_IZ,V_UZ               ; u and v at the end
        ALONG   S_VE,V_VZ
.rts    rts
w16_on:                                 ; columns begin here
        bsr     p16_after
        move.l  a1,S_NEXT0(a6)
        SPAN16
        ALONG   S_T0,V_T
        ALONG   S_L0,V_L
        ALONG   S_UZ,V_UZ
        ALONG   S_VZ,V_VZ
        ALONG   S_IZ,V_IZ
        rts
w16_back:                               ; and end here
        bsr     p16_prior
        move.l  a1,S_NEXT1(a6)
        SPAN16
        ALONG   S_T1,V_T
        ALONG   S_L1,V_L
        ALONG   S_VE,V_VZ
        rts
SLOPE16 macro
        move.l  \2(a2),d0
        sub.l   \2(a0),d0
        muls.l  d4,d1:d0
        move.l  \2(a3),d2
        sub.l   \2(a1),d2
        muls.l  d5,d3:d2
        sub.l   d2,d0
        subx.l  d3,d1
        lsl.l   #8,d1                   ; 256 times
        rol.l   #8,d0
        move.b  d0,d1
        clr.b   d0
        tst.l   d6
        beq.s   .z\@
        divs.l  d6,d1:d0
        bvc.s   .v\@
.z\@:   moveq   #0,d0
.v\@:   move.l  d0,\1(a6)
        endm
; How much u/z, v/z and 1/z grow from point to point of a line: from two diagonals,
; ((P2-P0)(S3-S1) - (P3-P1)(S2-S0)) / ((T2-T0)(S3-S1) - (T3-T1)(S2-S0))
p16_slopes:
        move.w  S_N(a6),d0
        move.l  S_VTX(a6),a0
        move.w  d0,d1
        lsr.w   #2,d1                   ; the corners 0, n/4, n/2, n/2 + n/4
        bne.s   .four
        moveq   #1,d1                   ; three: 0, 1, 1, 2
        moveq   #1,d2
        bra.s   .which
.four   move.w  d0,d2
        lsr.w   #1,d2
.which  move.w  d1,d3
        add.w   d2,d3
        mulu.w  #VSIZE,d1
        mulu.w  #VSIZE,d2
        mulu.w  #VSIZE,d3
        lea     (a0,d1.l),a1
        lea     (a0,d2.l),a2
        lea     (a0,d3.l),a3
        moveq   #9,d0
        move.l  V_S(a3),d4
        sub.l   V_S(a1),d4
        asr.l   d0,d4                   ; S3 - S1, 7 bits of a fraction
        move.l  V_S(a2),d5
        sub.l   V_S(a0),d5
        asr.l   d0,d5                   ; S2 - S0
        move.l  V_T(a2),d6
        sub.l   V_T(a0),d6
        asr.l   #8,d6
        muls.l  d4,d6
        move.l  V_T(a3),d7
        sub.l   V_T(a1),d7
        asr.l   #8,d7
        muls.l  d5,d7
        sub.l   d7,d6                   ; 15 bits of a fraction
        SLOPE16 S_GU,V_UZ
        SLOPE16 S_GV,V_VZ
        SLOPE16 S_GIZ,V_IZ
        rts

; ---- drawing --------------------------------------------------------------------------------
; a4 = the line in the page (for columns: the column), a5 = p16_lights, a6 = the state.
; Everything a line needs has to fit into the instruction cache, with the loop.
; The colours are in a2 and a3 by turns, those of the last point in a3.
STEP16  macro                           ; the next line's values
        rept    \1
        move.l  (a6)+,d0
        add.l   d0,(a6)+
        endr
        lea     -\1*8(a6),a6
        endm
; d5 = twice the brightness (whole), d6 = number of the last point + of the line -> a2, a3
TABLES  macro
        not.w   d6
        and.w   #1,d6
        add.w   d5,d5
        add.w   d6,d5
        movem.l (a5,d5.w*8),a2-a3
        endm
PUT16   macro                           ; colours at \1 to \2
        move.w  (\1,d3.w*2),\2
        endm
TEXEL16 macro                           ; d0 = place u, v; d1 = step; d4, d5 = shifts; \1 = colours
        move.l  d0,d2
        lsr.w   d4,d2
        rol.l   d5,d2
        move.b  (a0,d2.w),d3
        add.l   d1,d0
        PUT16   \1,(a1)+
        endm
LINELOOP macro                          ; d7 = points less one
        moveq   #0,d3
        move.w  S_LG(a6),d5
        moveq   #16,d4
        sub.w   S_LG+2(a6),d4
        lsr.w   #1,d7
        bcc.s   .mid\@
.pair\@:
        TEXEL16 a2
.mid\@: TEXEL16 a3
        dbra    d7,.pair\@
        endm
COLTEXEL macro                          ; d0 = place v, its fraction in the upper half; d1 = step
        move.w  d0,d2
        and.w   d4,d2
        move.b  (a0,d2.w),d3
        add.l   d1,d0
        PUT16   \1,(a1)
        addx.w  d5,d0
        add.l   d6,a1
        endm
; the line's points from the two ends: d6 = the first, d7 = how many less one
ENDS16  macro
        move.w  S_T0+4(a6),d6
        move.w  S_T1+4(a6),d7
        sub.w   d6,d7
        bmi     .next
        endm
PLACE16 macro                           ; where they are: a1
        lea     (a4,d6.w*2),a1
        endm
NEXT16  macro                           ; how many values
        STEP16  \1
        lea     LINE16(a4),a4
        addq.w  #1,S_Y(a6)
        subq.w  #1,S_RUN(a6)
        bne     .line
        rts
        endm
; The brightness changes on the way, but only half as much as from end to end: the original adds
; the step for one point after every other one (0xDE5F, 0xDE8F, 0xDC6C, 0xE705), and its last
; point alone has the brightness of the end.  So as far as it stays the same.
; d5 = twice the brightness, d6 = number of the first point + of the line, d7 = points less one
SPLIT16 macro
.split  move.w  d7,S_WIDE(a6)
        move.l  S_L1+4(a6),d2
        sub.l   S_L0+4(a6),d2
        bmi.s   .darker
        moveq   #0,d3
        move.w  S_L0+6(a6),d3           ; up to the next whole number
        neg.l   d3
        add.l   #$10000,d3
        moveq   #1,d4
        bra.s   .where
.darker neg.l   d2
        moveq   #0,d3
        move.w  S_L0+6(a6),d3
        moveq   #-1,d4
.where  move.w  d4,S_DIR(a6)
        lsr.l   #7,d2                   ; half of it, as words
        beq.s   .all
        lsr.l   #6,d3
        move.w  d2,S_SPAN(a6)
        mulu.w  d7,d3
        divu.w  d2,d3
        bvs.s   .all
        addq.w  #1,d3                   ; points with it
.cut    cmp.w   d7,d3
        bhi.s   .all
        sub.w   d3,d7
        addq.w  #1,d7
        move.w  d7,S_REST(a6)
        move.w  d3,d7
        subq.w  #1,d7
        add.w   d6,d3
        move.w  d3,S_POS(a6)
        move.w  d5,d3
        add.w   d4,d3
        move.w  d3,S_H(a6)
        bra     .part
.all    clr.w   S_REST(a6)
        bra     .part
; on with the next brightness: a1, d0 and d1 are where they should be
.more   move.w  S_H(a6),d5
        move.w  S_POS(a6),d6
        move.w  S_REST(a6),d7
        subq.w  #1,d7
        move.w  #$10000/64,d3           ; a whole half step
        mulu.w  S_WIDE(a6),d3
        divu.w  S_SPAN(a6),d3
        bvs.s   .all
        move.w  S_DIR(a6),d4
        tst.w   d3
        bne.s   .cut
        moveq   #1,d3
        bra.s   .cut
        endm

FLAT16  macro
.line   ENDS16
        move.l  S_M(a6),d3
        moveq   #0,d2
        divu.l  S_IZ+4(a6),d3:d2        ; z
        move.l  S_UZ+4(a6),d1
        muls.l  d2,d0:d1
        move.l  S_VZ+4(a6),d1
        muls.l  d2,d3:d1
        swap    d0
        move.w  d3,d0                   ; u and v
        move.l  S_GU(a6),d4
        muls.l  d2,d1:d4
        swap    d1
        clr.w   d1
        move.l  S_GV(a6),d4
        muls.l  d2,d3:d4
        ext.l   d3
        add.l   d3,d1                   ; from point to point
        PLACE16
        add.w   S_Y(a6),d6
        move.w  S_L0+4(a6),d5
        cmp.w   S_L1+4(a6),d5
        bne     .split
.part   add.w   d7,d6
        TABLES
        LINELOOP
        tst.w   S_REST(a6)
        bne     .more
.next   NEXT16  7
        SPLIT16
        endm

NEAR16  macro
.line   move.w  S_T1+4(a6),d7
        sub.w   S_T0+4(a6),d7
        bmi     .next
        move.l  p16_part-p16_lights(a5,d7.w*4),d2
        move.l  S_IZ+4(a6),d0
        sub.l   S_UZ+4(a6),d0
        muls.l  d2,d1:d0
        move.l  S_VE+4(a6),d0
        sub.l   S_VZ+4(a6),d0
        muls.l  d2,d3:d0
        moveq   #12,d4
        sub.w   S_LG(a6),d4
        moveq   #12,d5
        sub.w   S_LG+2(a6),d5
        move.l  S_UZ+4(a6),d0
        lsl.l   d4,d0
        addq.w  #1,d4
        lsl.l   d4,d1
        move.l  S_VZ+4(a6),d2
        lsl.l   d5,d2
        addq.w  #1,d5
        lsl.l   d5,d3
        swap    d2
        move.w  d2,d0
        clr.w   d1
        swap    d3
        ext.l   d3
        add.l   d3,d1
        ENDS16
        PLACE16
        add.w   S_Y(a6),d6
        move.w  S_L0+4(a6),d5
        cmp.w   S_L1+4(a6),d5
        bne     .split
.part   add.w   d7,d6
        TABLES
        LINELOOP
        tst.w   S_REST(a6)
        bne     .more
.next   NEXT16  8
        SPLIT16
        endm

WALL16  macro
.line   move.w  S_T0+4(a6),d6           ; one point more at both ends
        subq.w  #1,d6
        bpl.s   .top
        moveq   #0,d6
.top    move.w  S_T1+4(a6),d7
        cmp.w   #V16H-1,d7
        bge.s   .bottom
        addq.w  #1,d7
.bottom sub.w   d6,d7
        bmi     .next
        move.l  S_M(a6),d3
        moveq   #0,d2
        divu.l  S_IZ+4(a6),d3:d2        ; z
        move.l  S_UZ+4(a6),d1
        muls.l  d2,d0:d1
        move.w  S_LSR(a6),d4
        lsr.w   d4,d0
        move.l  S_TEX(a6),a0
        add.w   d0,a0                   ; the texture's column
        move.l  S_VZ+4(a6),d0
        muls.l  d2,d3:d0
        move.w  d3,d0
        swap    d0                      ; v at its beginning
        move.l  S_VE+4(a6),d1
        muls.l  d2,d3:d1
        move.w  d3,d1
        swap    d1                      ; and its end
        sub.l   d0,d1
        muls.l  p16_part-p16_lights(a5,d7.w*4),d3:d1
        add.l   d3,d3
        swap    d3
        move.l  d3,d1
        swap    d0
        move.l  p16_rows-p16_lights(a5,d6.w*4),a1
        add.l   a4,a1
        add.w   S_Y(a6),d6
        move.w  S_L0+4(a6),d5
        cmp.w   S_L1+4(a6),d5
        bne     .split
.part   add.w   d7,d6
        TABLES
        moveq   #0,d3
        moveq   #0,d5
        move.w  S_MASK(a6),d4
        move.l  #LINE16,d6
        lsr.w   #1,d7
        bcc.s   .mid
.pair   COLTEXEL a2
.mid    COLTEXEL a3
        dbra    d7,.pair
        tst.w   S_REST(a6)
        bne     .more
.next   STEP16  8
        addq.l  #2,a4
        addq.w  #1,S_Y(a6)
        subq.w  #1,S_RUN(a6)
        bne     .line
        rts
        SPLIT16
        endm

; u and v are right every sixteenth point; the brightness stays as it is between those
        ifnd    BLOCK16
BLOCK16 equ     16
        endc
DEEP16  macro
.line   ENDS16
        move.l  S_IZ+4(a6),d3
        move.l  S_UZ+4(a6),d4
        move.l  S_VZ+4(a6),d5
        movem.l d3-d5,S_IX(a6)
        bsr     .where
        movem.l d0-d1,S_PU(a6)
        PLACE16
        add.w   S_Y(a6),d6
        move.w  d6,S_POS(a6)
        move.w  S_T1+4(a6),d0           ; brightness from block to block
        sub.w   S_T0+4(a6),d0
        move.l  S_L1+4(a6),d1
        sub.l   S_L0+4(a6),d1
        muls.l  p16_part-p16_lights(a5,d0.w*4),d0:d1
        lsl.l   #4,d0                   ; for 16 points, half of it as above
        move.l  d0,S_DL(a6)
        asr.l   #1,d0
        add.l   S_L0+4(a6),d0
        move.l  d0,S_LX(a6)
        addq.w  #1,d7
        move.w  d7,S_REST(a6)
.block  move.w  S_REST(a6),d7
        moveq   #16,d6
        sub.w   d6,d7
        bgt.s   .full
        add.w   d7,d6                   ; the last ones
        moveq   #0,d7
        tst.w   d6
        beq     .next
.full   move.w  d7,S_REST(a6)
        movem.l S_IX(a6),d3-d5          ; a block further
        tst.w   d7
        beq     .short
        moveq   #4,d2
        move.l  S_GIZ(a6),d0
        lsl.l   d2,d0
        add.l   d0,d3
        bgt.s   .front
        move.l  S_IX(a6),d3
.front  move.l  S_GU(a6),d0
        lsl.l   d2,d0
        add.l   d0,d4
        move.l  S_GV(a6),d0
        lsl.l   d2,d0
        add.l   d0,d5
        movem.l d3-d5,S_IX(a6)
        bsr     .where
        movem.l S_PU(a6),d2-d3          ; from d2, d3 to d0, d1
        movem.l d0-d1,S_PU(a6)
        sub.l   d2,d0
        sub.l   d3,d1
        asr.l   #4,d0
        asr.l   #4,d1
.step   swap    d2
        move.w  d3,d2                   ; the first point
        swap    d0
        clr.w   d0
        ext.l   d1
        add.l   d0,d1                   ; the step
        move.l  d2,d0
        move.w  S_LX+0(a6),d5
        bpl.s   .light
        moveq   #0,d5
.light  cmp.w   #30,d5
        ble.s   .bright
        moveq   #30,d5
.bright move.l  S_DL(a6),d2
        add.l   d2,S_LX(a6)
        move.w  d6,d7
        subq.w  #1,d7
        add.w   S_POS(a6),d6
        move.w  d6,S_POS(a6)
        subq.w  #1,d6
        TABLES
        LINELOOP
        bra     .block
.next   NEXT16  7
; the last block: only as far as the line goes, d6 points
.short  moveq   #0,d2
        move.w  d6,d2
        move.l  S_GIZ(a6),d0
        muls.l  d2,d0
        add.l   d0,d3
        bgt.s   .fore
        move.l  S_IX(a6),d3
.fore   move.l  S_GU(a6),d0
        muls.l  d2,d0
        add.l   d0,d4
        move.l  S_GV(a6),d0
        muls.l  d2,d0
        add.l   d0,d5
        bsr     .where
        movem.l S_PU(a6),d2-d3
        sub.l   d2,d0
        sub.l   d3,d1
        move.l  p16_part-p16_lights(a5,d6.w*4),d4
        muls.l  d4,d5:d0
        add.l   d5,d5
        muls.l  d4,d0:d1
        add.l   d0,d0
        move.l  d0,d1
        move.l  d5,d0
        bra     .step
; 1/z d3, u/z d4, v/z d5 -> u d0, v d1, 32 bits each, the lowest ones a fraction.  Changes d2-d4
.where  move.l  S_M(a6),d1
        moveq   #0,d2
        divu.l  d3,d1:d2
        muls.l  d2,d0:d4
        muls.l  d2,d1:d5
        rts
        endm

p16_flat:
        move.l  S_TEX(a6),a0
        FLAT16
p16_wall:
        WALL16
p16_near:
        move.l  S_TEX(a6),a0
        NEAR16
p16_deep:
        move.l  S_TEX(a6),a0
        DEEP16

; ---- colours --------------------------------------------------------------------------------
; Every brightness of every colour, from the engine's table and p16_colour
p16_shades:
        movem.l d2-d5/a2-a5,-(a7)
        sf      v16_new                 ; first this: the colours may change again while it goes on
        st      faces_all
        clr.w   p16_turning
        lea     G-(SHADES+$6d3e),a0
        lea     p16_colour,a1
        lea     p16_lit,a2
        lea     p16_turns,a4
        move.w  #TURNS,d5
        move.w  #16*256-1,d4
        moveq   #0,d2
.next   move.b  (a0),d2
        subq.l  #1,a0
        move.w  (a1,d2.w*2),d3
        move.w  d3,(a2)+
        cmp.w   #$e0,d2                 ; those that turn: their places
        bcs.s   .low
        cmp.w   #$f0,d2
        bcs.s   .turns
.steady dbra    d4,.next
        bra.s   .index
.low    cmp.w   #3,d2
        bcs.s   .steady
        cmp.w   #11,d2
        bcc.s   .steady
.turns  subq.w  #1,d5
        bmi.s   .steady
        move.w  d2,(a4)+
        move.w  #16*256-1,d3
        sub.w   d4,d3
        move.w  d3,(a4)+
        bra.s   .steady
.index  move.w  #TURNS,d3
        sub.w   d5,d3
        cmp.w   #TURNS,d3
        ble.s   .fits
        moveq   #0,d3                   ; too many
.fits   move.w  d3,p16_turning
        clr.w   p16_dyed
        lea     p16_colour,a1           ; and the number of every colour; of two that are the same
        move.l  p16_index,a0            ; the one that does not change by itself
        lea     p16_ranges(pc),a2
        moveq   #0,d2
        moveq   #0,d3
        moveq   #3,d1
.range  move.b  (a2)+,d2
        move.b  (a2)+,d4
.number move.w  (a1,d2.w*2),d3
        move.b  d2,(a0,d3.l)
        addq.b  #1,d2
        cmp.b   d4,d2
        bne.s   .number
        dbra    d1,.range
        movem.l (a7)+,d2-d5/a2-a5
        rts
; The cycling colours are new in p16_colour: bring the tables after them.  Changes d0-d1/a0-a3
p16_cycle:
        clr.w   p16_dyed
        move.w  p16_turning,d1
        beq.s   .all
        lea     p16_turns,a0
        lea     p16_colour,a1
        lea     p16_lit,a3
        subq.w  #1,d1
        move.l  d2,-(a7)
.next   move.w  (a0)+,d0
        move.w  (a1,d0.w*2),d2
        move.w  (a0)+,d0
        move.w  d2,(a3,d0.w*2)
        dbra    d1,.next
        move.l  (a7)+,d2
        st      faces_some
        rts
.all    st      v16_new
        rts

p16_ranges: dc.b 3,11,$e0,$f0,11,$e0,$f0,3 ; from, up to and without; the first two change

; ---- the view -------------------------------------------------------------------------------
; One view, from the empty picture to the copy on the screen.  DOS: 0x2FD68.  The game calls the
; engine in two more ways, to find the thing under the pointer: each thing in a colour of its own,
; read back from the picture.  Those stay as they are.
x_2fd68:
        ifd     TEST
        bsr     test_view
        endc
        move.l  v16_start(pc),d6
        beq.s   .plain
        move.l  d6,a0                   ; the screen layer says whether, and where to
        jsr     (a0)
.plain  move.b  v16_on(pc),v16
        sf      v16_kept
        sf      point_saved
        rts

; ---- the view on the screen, and back -------------------------------------------------------
; While it is played the game shows one of two pages of the VGA, at address 0 or $3F00: it takes the other
; one when a game is restored, for one.  The view is at column 16, line 17, its line 127 on top; line 0 is not shown.
VIEWX   equ     16
VIEWY   equ     17
VIEWH   equ     V16H-1
PLAY    equ     $3f00                   ; the second page's address
FIRST   equ     VIEWY*10                ; the view's first block of 32 pixels in a page, ten in a line of the screen

; DOS: 0x3E49, when the view was drawn here
p16_show:
        ifd     TEST
        cmp.b   #3,test_twice           ; all of it is looked at
        bne.s   .usual
        SYNC16
        bsr     test_shown
.usual
        endc
        move.l  a2,-(a7)
        addq.b  #1,late_view            ; first this: until its faces are there the vertical blank leaves
        sf      v16                     ; the view alone
        st      v16_kept
        lea     late_shown,a1
        moveq   #24,d7
        bsr     late_open
        move.l  v16_shown(pc),d0        ; the line below belongs to the frame
        beq.s   .first
        add.l   #(VIEWY+VIEWH)*640+VIEWX*2,d0
.first  move.l  d0,(a2)+
        move.l  v16_page(pc),d0
        move.l  d0,(a2)+
        sub.l   #(VIEWY+VIEWH)*640+VIEWX*2,d0
        move.l  d0,(a2)+
        move.l  a2,v16_late
        move.l  (a7)+,a2
        sf      point_state
        tst.b   point_saved
        beq.s   .bare
        move.l  point_new,d6
        move.l  point_shown,point_new
        move.l  d6,point_shown
        move.b  #1,point_state
        sf      point_saved
.bare   move.l  v16_shown(pc),v16_before
        move.l  d0,v16_shown
        move.l  v_map,a0                ; its blocks are not in the VGA's memory now, and what
        add.l   v16_block(pc),a0        ; was written there does not matter any more
        lea     FIRST(a0),a0
        lea     OWN(a0),a1
        move.w  #VIEWH-1,d6
        moveq   #-1,d0
        moveq   #0,d1
.line   move.l  d0,(a1)+                ; seven: the first one is half the frame's
        move.w  d0,(a1)+
        move.b  d0,(a1)+
        move.w  d1,1(a0)
        move.l  d1,3(a0)
        addq.l  #3,a1
        lea     10(a0),a0
        dbra    d6,.line
        st      v_held
        move.l  a2,-(a7)                ; now it can come
        move.l  v16_late(pc),a2
        bsr     late_close
        move.l  (a7)+,a2
        move.w  #1,v_state              ; the last plane's map mask
        rts
v16_late: dc.l  0

; The game wants something with the picture the engine drew, but that is only on the page: make it
; of that.  Blocks that were fetched since are in it already, without what the game has drawn over them,
; such as its pointer.  A view that was drawn and not shown yet, as the one before a fade, is on the next
; page.  DOS: the fades 0x8B00F and 0x8B052 (rt/things16.s), and 0x3E49 without a new view
p16_picture:
        tst.b   v16
        bgt.s   .next_page
        tst.b   v16_kept
        beq.s   .rts
        tst.b   late_view
        beq.s   .kept
        bsr     p16_sync
        bra.s   .kept
.rts    rts
.next_page:
        SYNC16
        sf      v16
        movem.l d0-d5/a2-a6,-(a7)
        move.l  v16_page(pc),a0
        lea     .all(pc),a5
        sub.l   a4,a4
        bra.s   .from
.all    dc.b    -1,-1,-1,-1,-1,-1,-1,0
.kept   movem.l d0-d5/a2-a6,-(a7)
        move.l  v16_shown(pc),a0
        add.l   #(VIEWY+VIEWH)*640+VIEWX*2,a0
        move.l  v_map,a5
        add.l   v16_block(pc),a5
        add.l   #OWN+FIRST+VIEWH*10,a5
        move.w  #-10,a4
.from   move.l  p16_index,a3
        moveq   #0,d5                   ; the line
        moveq   #0,d0
        moveq   #0,d1
.line   move.w  d5,d2
        add.w   d2,d2
        neg.w   d2
        move.l  #G-(GFXD+$95c+1),a1
        move.w  (a1,d2.w),d1
        move.l  #G-$4d240+1,a1
        sub.l   d1,a1
        move.l  a5,a2
        moveq   #7-1,d3
        moveq   #(32-VIEWX)/4-1,d7      ; half of the first one is the frame's
.block  tst.b   (a2)+
        bne.s   .four
        addq.w  #1,d7
        lsl.w   #2,d7
        sub.w   d7,a1
        add.w   d7,d7
        add.w   d7,a0
        bra.s   .next
.four   rept    4
        move.w  (a0)+,d0
        move.b  (a3,d0.l),-(a1)
        endr
        dbra    d7,.four
.next   moveq   #32/4-1,d7
        dbra    d3,.block
        lea     LINE16-V16W*2(a0),a0
        add.l   a4,a5
        addq.w  #1,d5
        cmp.w   #V16H,d5
        bne.s   .line
        movem.l (a7)+,d0-d5/a2-a6
        sf      v16_kept                ; not before: v_fetch can come in between
        rts

; The block of 32 pixels whose byte of v_map is at a0 comes back to the VGA's memory, and to the
; engine's picture.  Changes nothing
v_fetch:
        tst.b   late_view               ; it is not on the page yet
        beq.s   .there
        bsr     p16_sync
.there  cmp.b   #2,point_state            ; the pointer should not be there any more
        bne.s   .right
        bsr     p16_unpoint
        tst.b   OWN(a0)
        bne.s   .right
        rts
.right  sf      point_state
        movem.l d0-d2/d7/a0-a3,-(a7)
        sf      OWN(a0)
        sub.l   v_map,a0
        move.l  a0,d0
        move.l  d0,d1
        lsl.l   #5,d1
        move.l  v_vram,a1
        add.l   d1,a1
        sub.l   v16_block(pc),d0
        lsl.l   #6,d0                   ; two bytes a pixel, 640 a line
        move.l  v16_shown(pc),a2
        add.l   d0,a2
        divu.w  #640,d0
        tst.b   v16_kept
        beq.s   .known
        move.w  #VIEWY+VIEWH,d1         ; the line as the engine counts
        sub.w   d0,d1
        add.w   d1,d1
        neg.w   d1
        move.l  #G-(GFXD+$95c+1),a0
        moveq   #0,d2
        move.w  (a0,d1.w),d2
        move.l  #G-$4d240+1,a0
        sub.l   d2,a0
.known  swap    d0
        moveq   #32/4-1,d7
        move.w  d0,d1                   ; the first of the line: only what is in the view
        bne.s   .whole
        lea     VIEWX(a1),a1
        lea     VIEWX*2(a2),a2
        moveq   #(32-VIEWX)/4-1,d7
        move.w  #VIEWX*2,d1
.whole  lsr.w   #1,d1
        sub.w   #VIEWX,d1
        sub.w   d1,a0                   ; its first pixel there
        move.l  p16_index,a3
        moveq   #0,d0
        tst.b   v16_kept
        beq.s   .four
.both   rept    4
        move.w  (a2)+,d0
        move.b  (a3,d0.l),d1
        move.b  d1,(a1)+
        move.b  d1,-(a0)
        endr
        dbra    d7,.both
        bra.s   .done
.four   rept    4
        move.w  (a2)+,d0
        move.b  (a3,d0.l),(a1)+
        endr
        dbra    d7,.four
.done   movem.l (a7)+,d0-d2/d7/a0-a3
        rts
; the same for all from the address d6 on, d7 = how many addresses.  Changes nothing
v_claim:
        tst.b   v_held
        bne.s   .held
.quick  rts
.held   movem.l d6-d7/a0,-(a7)
        add.l   d6,d7
        subq.l  #1,d7
        lsr.l   #3,d7
        lsr.l   #3,d6
        sub.l   d6,d7
        move.l  v_map,a0
        add.l   d6,a0
.next   tst.b   OWN(a0)
        beq.s   .ours
        bsr     v_fetch
.ours   addq.l  #1,a0
        dbra    d7,.next
        movem.l (a7)+,d6-d7/a0
        rts
; all of them
v_release:
        tst.b   v_held
        beq.s   .none
        movem.l d6-d7,-(a7)
        move.l  v16_block(pc),d6
        lsl.l   #3,d6
        move.l  #80*200,d7
        bsr     v_claim
        movem.l (a7)+,d6-d7
        sf      v_held
.none   rts
; none of them: the view is written over.  Changes d6 d7 a0
v_drop: tst.b   v_held
        beq.s   .none
        sf      v_held
        sf      point_state
        move.l  v_map,a0
        add.l   v16_block(pc),a0
        lea     OWN(a0),a0
        move.w  #2000/4-1,d7
        moveq   #0,d6
.next   move.l  d6,(a0)+
        dbra    d7,.next
.none   rts

; DOS: 0x3D32, the empty picture
x_03d32:
        tst.b   v16(pc)
        bne.s   .here
        sf      v16_kept                ; drawn into the PC's memory, for the thing under the pointer or
        rts                             ; before a fade: what is on the page is not the last one now
.here   movem.l d0-d5/a2-a6,-(a7)
        tst.b   v16_new(pc)
        beq.s   .known
        bsr     p16_shades
.known  bsr     p16_faces
        move.w  p16_colour,d1
        move.w  d1,d2
        swap    d1
        move.w  d2,d1
        move.l  d1,d2
        move.l  d1,d3
        move.l  d1,d4
        move.l  d1,d5
        move.l  d1,d6
        move.l  d1,d7
        move.l  d1,a2
        move.l  d1,a3
        move.l  d1,a5
        move.l  d1,a6
        move.l  v16_page(pc),a0
        lea     V16W*2(a0),a0
        move.w  #V16H-1,d0
.line   rept    9                       ; 104 longs
        movem.l d1-d7/a2-a3/a5-a6,-(a0)
        endr
        movem.l d1-d5,-(a0)
        lea     LINE16+V16W*2(a0),a0
        dbra    d0,.line
        movem.l (a7)+,d0-d5/a2-a6
        tst.b   v16(pc)
        bmi.s   .both
        addq.l  #4,a7
.both   rts

v16_on: dc.b    0
v16:    dc.b    0                       ; the same while a view is drawn, else 0
v16_new: dc.b   -1
v16_kept: dc.b  0                       ; the last view is only in 16 bits
        cnop    0,4
v16_page: dc.l  0
v16_block: dc.l PLAY/8                 ; the VGA's page while the screen has 16 bits: its address / 8
v16_shown: dc.l 0                       ; the page with the last view, its first pixel
v16_before: dc.l 0                      ; and that with the one before
v16_start: dc.l 0                       ; rt/falcon/vga16.s: before a view is drawn,
v16_flip: dc.l  0                       ; and after

        cnop    0,4
p16_state:
        ds.b    SSIZE
        cnop    0,4
p16_corners:
        ds.b    VSIZE*28
RN      set     0
p16_rows:                               ; the view's lines
        rept    V16H
        dc.l    RN*LINE16
RN      set     RN+1
        endr
PAIR16  macro                           ; two tables for a point: brightness \1, and half a step more
        dc.l    \2+(\1>>1)*\3,\2+((\1+1)>>1)*\3
        dc.l    \2+((\1+1)>>1)*\3,\2+(\1>>1)*\3
        endm
p16_lights:
RN      set     0
        rept    31
        PAIR16  RN,p16_lit,512
RN      set     RN+1
        endr
p16_roots:                              ; 256 * root of (n + .5) / 256
        dc.b    11,20,25,30,34,38,41,44,47,49,52,54,57,59,61,63
        dc.b    65,67,69,71,72,74,76,78,79,81,82,84,85,87,88,90
        dc.b    91,93,94,95,97,98,99,101,102,103,104,106,107,108,109,110
        dc.b    111,113,114,115,116,117,118,119,120,121,122,123,124,125,126,127
        dc.b    128,129,130,131,132,133,134,135,136,137,138,139,140,141,142,143
        dc.b    144,144,145,146,147,148,149,150,151,151,152,153,154,155,156,156
        dc.b    157,158,159,160,160,161,162,163,164,164,165,166,167,167,168,169
        dc.b    170,170,171,172,173,173,174,175,176,176,177,178,179,179,180,181
        dc.b    181,182,183,183,184,185,186,186,187,188,188,189,190,190,191,192
        dc.b    192,193,194,194,195,196,196,197,198,198,199,200,200,201,201,202
        dc.b    203,203,204,205,205,206,206,207,208,208,209,210,210,211,211,212
        dc.b    213,213,214,214,215,216,216,217,217,218,219,219,220,220,221,221
        dc.b    222,223,223,224,224,225,225,226,227,227,228,228,229,229,230,230
        dc.b    231,232,232,233,233,234,234,235,235,236,237,237,238,238,239,239
        dc.b    240,240,241,241,242,242,243,243,244,244,245,246,246,247,247,248
        dc.b    248,249,249,250,250,251,251,252,252,253,253,254,254,255,255,255
p16_colour: ds.w 256
p16_lit: ds.w   16*256
TURNS   equ     1024
p16_turning: ds.w 1                     ; how many entries of the tables have cycling colours,
p16_turns: ds.w 2*TURNS                 ; their colours and places
