; The display driver: what VESA480.DLL does for the game, on the Falcon's screen of 640x480 in 256 colours.
; Target: Falcon030, MC68030, supervisor mode.
;
; `shown` has the screen a byte a pixel, in the order of the game's memory: downwards.  A copy to the screen goes
; there and marks the groups of 16 pixels that are not as before; the vertical blank turns them into the Falcon's
; eight planes, each once however often it was drawn meanwhile.  What is written comes first and its mark after it,
; and a mark is taken away before what it stands for is read: so the interrupt that draws the pointer may come at
; any time, too.
; The driver's functions are called with their arguments on the game's stack: number k is at -4*k-4(a6).
; They keep every register but d0.

WIDE    equ     640
HIGH    equ     480
GROUPS  equ     WIDE/16

; 16 pixels, as they lie in `shown` from the lowest address up d0 d1 d2 d3, to the planes: d2 d0 d3 d1.
; The swaps were found by a search over the orders of the seven bits of a bit's place: five stages, 172 cycles.
; In: d5 = $55555555, d6 = $33333333, d7 = $0f0f0f0f.  Changes d4.
C2P     macro
        MERGE   d0,d2,8,#$00ff00ff
        MERGE   d1,d3,8,#$00ff00ff
        MERGE1  d0,d2
        MERGE1  d1,d3
        swap    d0
        move.w  d0,d4
        move.w  d2,d0
        move.w  d4,d2
        swap    d0
        swap    d1
        move.w  d1,d4
        move.w  d3,d1
        move.w  d4,d3
        swap    d1
        MERGEX  d0,d2,2,d6
        MERGEX  d1,d3,2,d6
        MERGE   d0,d1,4,d7
        MERGE   d2,d3,4,d7
        endm
MERGE   macro                           ; the high fields of \1 with the low ones of \2
        move.l  \1,d4
        lsr.l   #\3,d4
        eor.l   \2,d4
        and.l   \4,d4
        eor.l   d4,\2
        lsl.l   #\3,d4
        eor.l   d4,\1
        endm
MERGEX  macro                           ; the low fields of \1 with the high ones of \2
        move.l  \2,d4
        lsr.l   #\3,d4
        eor.l   \1,d4
        and.l   \4,d4
        eor.l   d4,\1
        lsl.l   #\3,d4
        eor.l   d4,\2
        endm
MERGE1  macro                           ; the same by one bit
        move.l  \2,d4
        lsr.l   #1,d4
        eor.l   \1,d4
        and.l   d5,d4
        eor.l   d4,\1
        add.l   d4,d4
        eor.l   d4,\2
        endm

; DOS: export 0, GetModeInfo() -> a record in the driver's own data
drv_0:  move.l  B-$1e55b8-4,d0
        sub.l   #$1c,d0
        rts
; DOS: export 1, SetMode; 2, text again; 5, WaitVsync
drv_1:
drv_2:
rt_textmode:
        rts
drv_5:  move.l  vbls,d7
.wait   cmp.l   vbls,d7
        beq.s   .wait
        rts

; DOS: export 9, SetPaletteEntry(index, rgb*): six bits each, as the Falcon has them
drv_9:  movem.l d0-d1,-(a7)
        lea     B,a0
        sub.l   -8(a6),a0
        moveq   #0,d0
        move.b  -(a0),d0
        lsl.w   #8,d0
        move.b  -(a0),d0
        swap    d0
        move.b  -(a0),d0
        and.l   #$3f3f003f,d0
        lsl.l   #2,d0
        moveq   #0,d1
        move.b  -1(a6),d1
        lea     dac,a0
        move.l  d0,(a0,d1.w*4)
        lea     $ffff9800.w,a0
        move.l  d0,(a0,d1.w*4)
        movem.l (a7)+,d0-d1
        rts
; DOS: export 8, GetPaletteEntry(index, rgb*)
drv_8:  movem.l d0-d1,-(a7)
        lea     B,a0
        sub.l   -8(a6),a0
        moveq   #0,d1
        move.b  -1(a6),d1
        lea     dac,a1
        move.l  (a1,d1.w*4),d0
        lsr.l   #2,d0
        move.b  d0,-3(a0)
        swap    d0
        move.b  d0,-2(a0)
        lsr.w   #8,d0
        move.b  d0,-1(a0)
        movem.l (a7)+,d0-d1
        rts

; ---- rectangles ---------------------------------------------------------------------------
        rsreset
BL_PIX  rs.l    1                       ; the bitmap: behind its first pixel, here
BL_WIDE rs.l    1                       ; a line of it
BL_SX   rs.l    1                       ; the source's rectangle, clipped
BL_SY   rs.l    1
BL_SX1  rs.l    1
BL_SY1  rs.l    1
BL_DX   rs.l    1                       ; the screen's
BL_DY   rs.l    1
BL_DX1  rs.l    1
BL_DY1  rs.l    1
BL_SIZE rs.w    0

; DOS: exports 6 and 7 name a bitmap, 11 a record {bitmap, x0, y0, x1, y1}; all then x0 y0 x1 y1 on the screen.
; A bitmap: {pixels, width - 1, height - 1, unused, unused here}.  Each rectangle is clipped by itself; if they
; are not of one size then, the source is stretched.  That is so when the doors run off the right edge.
; a2 = where the ten longs go; d0 < 0: nothing is left of it.  Changes d0-d3 a0-a1
clip_whole:
        lea     B,a0
        sub.l   -4(a6),a0
        clr.l   BL_SX(a2)
        clr.l   BL_SY(a2)
        move.l  -8(a0),d2
        move.l  -12(a0),d3
        move.l  d2,BL_SX1(a2)
        move.l  d3,BL_SY1(a2)
        bra.s   clip_screen
clip_part:
        lea     B,a1
        sub.l   -4(a6),a1
        lea     B,a0
        sub.l   -4(a1),a0
        move.l  -8(a0),d2               ; the last column
        move.l  -8(a1),d0
        move.l  -16(a1),d1
        bsr.s   clip
        bmi.s   clip_none
        move.l  d0,BL_SX(a2)
        move.l  d1,BL_SX1(a2)
        move.l  -12(a0),d2              ; the last line
        move.l  -12(a1),d0
        move.l  -20(a1),d1
        bsr.s   clip
        bmi.s   clip_none
        move.l  d0,BL_SY(a2)
        move.l  d1,BL_SY1(a2)
        move.l  -8(a0),d2
clip_screen:
        addq.l  #1,d2
        move.l  d2,BL_WIDE(a2)
        lea     B,a1
        sub.l   -4(a0),a1
        move.l  a1,BL_PIX(a2)
        move.l  #WIDE-1,d2
        move.l  -8(a6),d0
        move.l  -16(a6),d1
        bsr.s   clip
        bmi.s   clip_none
        move.l  d0,BL_DX(a2)
        move.l  d1,BL_DX1(a2)
        move.l  #HIGH-1,d2
        move.l  -12(a6),d0
        move.l  -20(a6),d1
        bsr.s   clip
        bmi.s   clip_none
        move.l  d0,BL_DY(a2)
        move.l  d1,BL_DY1(a2)
        moveq   #0,d0
clip_none:
        rts
; d0 to d1, within 0 to d2; negative if there is nothing.
clip:   cmp.l   d2,d0
        bgt.s   .none
        tst.l   d0
        bgt.s   .low
        moveq   #0,d0
.low    tst.l   d1
        bmi.s   .out
        cmp.l   d2,d1
        blt.s   .high
        move.l  d2,d1
.high   move.w  #0,ccr
.out    rts
.none   moveq   #-1,d3
        rts

drv_6:  movem.l d0-d5/a2-a4,-(a7)
        lea     -BL_SIZE(a7),a7
        move.l  a7,a2
        bsr     clip_whole
        bra.s   to_screen
drv_11: movem.l d0-d5/a2-a4,-(a7)
        lea     -BL_SIZE(a7),a7
        move.l  a7,a2
        bsr     clip_part
to_screen:
        bmi     .out
        move.l  BL_SY(a2),d0
        muls.l  BL_WIDE(a2),d0
        add.l   BL_SX(a2),d0
        sub.l   d0,BL_PIX(a2)           ; behind the rectangle's first pixel
        move.l  BL_DX1(a2),d3
        sub.l   BL_DX(a2),d3
        move.l  BL_SX1(a2),d0
        sub.l   BL_SX(a2),d0
        cmp.l   d0,d3
        bne     stretch
        move.l  BL_DY1(a2),d1
        sub.l   BL_DY(a2),d1
        move.l  BL_SY1(a2),d2
        sub.l   BL_SY(a2),d2
        cmp.l   d1,d2
        bne     stretch
        tst.l   d3
        bmi     .out                    ; an empty rectangle
        tst.l   d1
        bmi     .out
        move.l  d1,d2                   ; lines - 1
        addq.w  #1,d3                   ; pixels a line
        move.l  BL_PIX(a2),a0
        move.l  BL_WIDE(a2),d6
        movem.l BL_DX(a2),d0-d1
        bsr     blit
.out    lea     BL_SIZE(a7),a7
        movem.l (a7)+,d0-d5/a2-a4
        rts

; Each line of the screen takes one of the source's, each pixel one of its pixels: the 65536ths that are passed
; over are cut off, as the driver's division does it.
stretch:
        addq.l  #1,d3
        ble     .out
        move.l  d0,d1
        addq.l  #1,d1                   ; pixels of the source
        ble     .out
        swap    d1
        divu.l  d3,d1                   ; its pixels for one of the screen, * 65536
        move.l  BL_DY1(a2),d2
        sub.l   BL_DY(a2),d2            ; lines - 1
        bmi     .out
        move.l  BL_SY1(a2),d4
        sub.l   BL_SY(a2),d4
        addq.l  #1,d4
        ble     .out
        swap    d4
        move.l  d2,d5
        addq.l  #1,d5
        divu.l  d5,d4                   ; its lines for one of the screen's
        moveq   #0,d5                   ; where in them
        lea     -WIDE(a7),a7            ; a line, stretched
.line   movem.l d1-d5,-(a7)
        clr.w   d5
        swap    d5
        mulu.l  BL_WIDE(a2),d5
        move.l  BL_PIX(a2),a0
        sub.l   d5,a0
        lea     5*4+WIDE(a7),a1
        moveq   #0,d0
        move.w  d3,d2
.pixel  move.l  d0,d4
        clr.w   d4
        swap    d4
        not.l   d4
        move.b  (a0,d4.l),-(a1)
        add.l   d1,d0
        subq.w  #1,d2
        bne.s   .pixel
        lea     5*4+WIDE(a7),a0
        movem.l BL_DX(a2),d0-d1
        addq.l  #1,BL_DY(a2)
        moveq   #0,d2
        move.l  a2,-(a7)
        bsr.s   blit
        move.l  (a7)+,a2
        movem.l (a7)+,d1-d5
        add.l   d4,d5
        dbra    d2,.line
        lea     WIDE(a7),a7
.out    lea     BL_SIZE(a7),a7
        movem.l (a7)+,d0-d5/a2-a4
        rts

; A rectangle to `shown`: a0 = behind its first pixel, d6 = from a line to the next, d0 = x, d1 = y, d2.w = lines - 1,
; d3.w = pixels a line, not 0.  Each line from its right end, which is the lower address.  Changes all but a5-a7
blit:   movem.l a5-a6,-(a7)
        lea     lines_new,a6
        add.l   d1,a6
        move.l  d1,d4
        mulu.w  #WIDE,d4
        add.l   d0,d4
        lea     shown_end,a4
        sub.l   d4,a4
        moveq   #0,d4
        move.w  d3,d4
        sub.l   d4,a4                   ; the last pixel there
        move.l  a0,a3
        sub.l   d4,a3                   ; and here
        mulu.w  #GROUPS,d1
        lea     groups_new,a5
        add.l   d1,a5
        move.w  d0,d5
        add.w   d3,d5                   ; x behind the rectangle
        move.w  d5,d1
        lsr.w   #4,d1
        add.w   d1,a5                   ; the group with it
        move.w  d0,d4
        lsr.w   #4,d4
        cmp.w   d1,d4
        beq.s   .one                    ; the first is in the same
        moveq   #15,d3
        and.w   d5,d3                   ; pixels in the last group, if it is not whole
        neg.w   d0
        and.w   #15,d0                  ; and in the first
        beq.s   .left
        addq.w  #1,d4
.left   sub.w   d4,d1
        subq.w  #1,d1                   ; whole ones between them, - 1
        swap    d3
        move.w  d0,d3
        swap    d3
        bra.s   .count
.one    moveq   #-1,d1
        ext.l   d3
.count  tst.w   d3
        beq.s   .row
        addq.l  #1,a5                   ; behind the last group that is touched
.row    move.w  d2,-(a7)

.line   move.l  a3,a0
        move.l  a4,a1
        move.l  a5,a2
        moveq   #0,d7                   ; has anything changed?
        move.w  d3,d0
        beq.s   .whole
        bsr.s   part
.whole  move.w  d1,d0
        bmi.s   .first
.group  cmpm.l  (a0)+,(a1)+
        bne.s   .new4
        cmpm.l  (a0)+,(a1)+
        bne.s   .new3
        cmpm.l  (a0)+,(a1)+
        bne.s   .new2
        cmpm.l  (a0)+,(a1)+
        bne.s   .new1
        subq.l  #1,a2
        dbra    d0,.group
.first  swap    d3
        move.w  d3,d0
        beq.s   .none
        bsr.s   part
.none   swap    d3
        tst.b   d7
        beq.s   .old
        st      (a6)
        st      screen_new
.old    addq.l  #1,a6
        lea     GROUPS(a5),a5
        lea     -WIDE(a4),a4
        sub.l   d6,a3
        subq.w  #1,(a7)
        bpl.s   .line
        addq.l  #2,a7
        movem.l (a7)+,a5-a6
        rts
.new1   move.l  -4(a0),-4(a1)
        bra.s   .mark
.new2   move.l  -4(a0),-4(a1)
        move.l  (a0)+,(a1)+
        bra.s   .mark
.new3   move.l  -4(a0),-4(a1)
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        bra.s   .mark
.new4   move.l  -4(a0),-4(a1)
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
.mark   st      -(a2)
        st      d7
        dbra    d0,.group
        bra.s   .first

; d0.w pixels of a group, fewer than 16, from a0 to a1; a2 = behind its mark.  Changes d2 d4 d5
part:   sf      d5
        move.w  d0,d2
        lsr.w   #2,d2
        bra.s   .l
.long   move.l  (a0)+,d4
        cmp.l   (a1)+,d4
        beq.s   .l
        move.l  d4,-4(a1)
        st      d5
.l      dbra    d2,.long
        moveq   #3,d2
        and.w   d0,d2
        bra.s   .b
.byte   move.b  (a0)+,d4
        cmp.b   (a1)+,d4
        beq.s   .b
        move.b  d4,-1(a1)
        st      d5
.b      dbra    d2,.byte
        subq.l  #1,a2
        tst.b   d5
        beq.s   .rts
        st      (a2)
        st      d7
.rts    rts

; What is marked, to the planes.  From the vertical blank; changes all but a7
refresh:
        sf      screen_new
        lea     lines_new,a6
        lea     shown_end-16,a5
        lea     groups_new,a4
        move.l  scr_base,a3
        move.l  #$55555555,d5
        move.l  #$33333333,d6
        move.l  #$0f0f0f0f,d7
.line   tst.b   (a6)+
        bne.s   .some
        lea     GROUPS(a4),a4
.next   lea     -WIDE(a5),a5
        add.w   scr_line,a3
        cmp.l   #lines_new+HIGH,a6
        bne.s   .line
        rts
.some   sf      -1(a6)
        move.l  a5,a0
        move.l  a3,a1
        move.l  a4,a2
        lea     GROUPS(a4),a4
        bra.s   .four
        cnop    0,4
.none   lea     64(a1),a1
        lea     -64(a0),a0
        cmp.l   a4,a2
        beq.s   .next
.four   tst.l   (a2)+                   ; mostly there is nothing
        beq.s   .none
        subq.l  #4,a2
        bra.s   .group
.same   lea     16(a1),a1
        bra     .step
        cnop    0,4
.group  tst.b   (a2)+
        beq.s   .same
        sf      -1(a2)
        movem.l (a0),d0-d3
        C2P
        move.l  d2,(a1)+
        move.l  d0,(a1)+
        move.l  d3,(a1)+
        move.l  d1,(a1)+
.step   lea     -16(a0),a0
        moveq   #3,d0
        move.w  a2,d1
        and.w   d1,d0
        bne     .group
        cmp.l   a4,a2
        bne     .four
        bra     .next

; DOS: export 7, a rectangle of the screen into a whole bitmap
drv_7:  movem.l d0-d5/a2-a4,-(a7)
        lea     -BL_SIZE(a7),a7
        move.l  a7,a2
        bsr     clip_whole
        bmi.s   .out
        move.l  BL_DX1(a2),d3
        sub.l   BL_DX(a2),d3
        cmp.l   BL_SX1(a2),d3           ; as much as there is on both sides
        ble.s   .wide
        move.l  BL_SX1(a2),d3
.wide   move.l  BL_DY1(a2),d2
        sub.l   BL_DY(a2),d2
        cmp.l   BL_SY1(a2),d2
        ble.s   .high
        move.l  BL_SY1(a2),d2
.high   tst.l   d3
        bmi.s   .out
        tst.l   d2
        bmi.s   .out
        move.l  BL_DY(a2),d0
        mulu.w  #WIDE,d0
        add.l   BL_DX(a2),d0
        lea     shown_end,a0
        sub.l   d0,a0
        move.l  BL_PIX(a2),a1
        addq.w  #1,d3
        move.w  d3,d4
        lsr.w   #2,d3                   ; longs
        and.w   #3,d4
.line   move.l  a0,a3
        move.l  a1,a4
        move.w  d3,d0
        bra.s   .l
.long   move.l  -(a3),-(a4)
.l      dbra    d0,.long
        move.w  d4,d0
        bra.s   .b
.byte   move.b  -(a3),-(a4)
.b      dbra    d0,.byte
        lea     -WIDE(a0),a0
        sub.l   BL_WIDE(a2),a1
        dbra    d2,.line
.out    lea     BL_SIZE(a7),a7
        movem.l (a7)+,d0-d5/a2-a4
        rts

; ---- the screen ---------------------------------------------------------------------------
PALETTE equ     $ffff9800
TV_WIDE equ     768                     ; a television shows more than the 640 pixels: they are in the middle

screen_open:
        move.l  d3,-(a7)
        XBIOS   3,2                     ; Logbase
        move.l  d0,old_screen
        XBIOS   2,2                     ; Physbase
        move.l  d0,old_base
        move.w  #-1,-(a7)
        XBIOS   88,4                    ; VsetMode: ask
        move.w  d0,old_mode
        clr.w   -(a7)
        clr.w   -(a7)
        XBIOS   21,6                    ; Cursconf: no cursor
        lea     PALETTE.w,a0
        lea     old_palette,a1
        move.w  #255,d0
.pal    move.l  (a0),(a1)+
        clr.l   (a0)+
        dbra    d0,.pal
        move.w  #WIDE,scr_line
        XBIOS   89,2                    ; VgetMonitor
        move.w  #$01b,d3                ; VGA: 640x480, 256 colours
        cmp.w   #2,d0
        beq.s   .set
        move.w  #$14b,d3                ; RGB, television: 768x480 in two halves
        move.w  old_mode,d0
        and.w   #$20,d0                 ; PAL?
        or.w    d0,d3
        move.w  #TV_WIDE,scr_line
.set    XBIOS   37,2                    ; Vsync
        move.w  d3,-(a7)                ; TOS clears the new screen
        move.w  #3,-(a7)
        move.l  scr_base,-(a7)
        move.l  scr_base,-(a7)
        XBIOS   5,14                    ; VsetScreen
        XBIOS   37,2
        cmp.w   #WIDE,scr_line
        beq.s   .vga
        add.l   #(TV_WIDE-WIDE)/2,scr_base
.vga    move.l  (a7)+,d3
        rts

screen_close:
        XBIOS   37,2
        move.w  old_mode,-(a7)
        move.w  #3,-(a7)
        move.l  old_base,-(a7)
        move.l  old_screen,-(a7)
        XBIOS   5,14
        lea     old_palette,a0
        lea     PALETTE.w,a1
        move.w  #255,d0
.pal    move.l  (a0)+,(a1)+
        dbra    d0,.pal
        rts

        cnop    0,4
scr_base: ds.l  1
old_screen: ds.l 1
old_base: ds.l  1
scr_line: ds.w  1
old_mode: ds.w  1
screen_new: ds.w 1                      ; something is marked
lines_new: ds.b HIGH                    ; these lines,
        cnop    0,4
groups_new: ds.b HIGH*GROUPS            ; these groups of 16 pixels
        cnop    0,4
dac:    ds.l    256
old_palette: ds.l 256
        cnop    0,16
shown:  ds.b    WIDE*HIGH
shown_end:
