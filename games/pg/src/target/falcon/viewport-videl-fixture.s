; N/A - target Videl fixture; fixture pixels, not a running game.
; Input records (big-endian longs), 52-byte header then payload padded to even:
;   mode, maxX, maxY, bx0 by0 bx1 by1, sx0 sy0 sx1 sy1, payloadLen, outLen
; mode 0: payload = bitmap-rectangle rows, output = screen-rectangle rows
; mode 1: payload = screen-rectangle rows, output = the whole bitmap
        include "draw-input.inc"
        section text,code
        xdef _main
_main:
        lea     stack_end,sp
        lea     state,a0
        bsr     sub_0001039E_graphics
        lea     fixture_palette,a0
        bsr     pg_videl_begin
        tst.l   d0
        bne     failed
        lea     inputs,a5
        lea     results,a6
        move.w  #NUM_CASES-1,d7
.case:
        lea     state,a4
        adda.l  #$c61c,a4
        move.l  #$1ec3c4,d0
        bsr     put_le
        move.l  12(a5),d0
        bsr     put_le
        move.l  16(a5),d0
        bsr     put_le
        move.l  20(a5),d0
        bsr     put_le
        move.l  24(a5),d0
        bsr     put_le
        lea     52(a5),a1               ; payload
        tst.l   (a5)
        bne     .placescreen
        move.l  4(a5),d1
        addq.l  #1,d1                   ; bitmap stride
        move.l  16(a5),d0
        mulu.w  d1,d0
        add.l   12(a5),d0
        lea     pg_backbuffer_pixels,a0
        adda.l  d0,a0
        move.l  20(a5),d2
        sub.l   12(a5),d2
        addq.l  #1,d2                   ; width
        move.l  24(a5),d3
        sub.l   16(a5),d3               ; height-1
        bra     .doplace
.placescreen:
        move.l  #640,d1
        move.l  32(a5),d0
        mulu.w  d1,d0
        add.l   28(a5),d0
        lea     screen,a0
        adda.l  d0,a0
        move.l  36(a5),d2
        sub.l   28(a5),d2
        addq.l  #1,d2
        move.l  40(a5),d3
        sub.l   32(a5),d3
.doplace:
        move.l  d2,d4                   ; payload rows are packed
        bsr     place
        lea     state,a0
        lea     screen,a1
        moveq   #0,d0
        move.l  28(a5),d1
        move.l  32(a5),d2
        move.l  36(a5),d3
        move.l  40(a5),d4
        bsr     pg_present_viewport
        tst.l   d0
        bne     failed
; Convert the first DOS-derived screen after its viewport copy.
        cmpi.w  #NUM_CASES-1,d7
        bne     .no_planar
        lea     screen,a0
        bsr     pg_videl_show
        movea.l pg_videl_fb,a0
        lea     planar,a1
        move.l  #307200,d0
.copy_video:
        move.b  (a0)+,(a1)+
        subq.l  #1,d0
        bne     .copy_video
.no_planar:
        tst.l   (a5)
        bne     .outbitmap
        move.l  32(a5),d0
        mulu.w  #640,d0
        add.l   28(a5),d0
        lea     screen,a1
        adda.l  d0,a1
        movea.l a6,a0
        move.l  36(a5),d2
        sub.l   28(a5),d2
        addq.l  #1,d2
        move.l  d2,d1                   ; output rows are packed
        move.l  #640,d4
        move.l  40(a5),d3
        sub.l   32(a5),d3
        bsr     place
        bra     .advance
.outbitmap:
        lea     pg_backbuffer_pixels,a1
        movea.l a6,a0
        move.l  48(a5),d2
        move.l  d2,d1
        move.l  d2,d4
        moveq   #0,d3
        bsr     place
.advance:
        adda.l  48(a5),a6
        move.l  44(a5),d0
        addq.l  #1,d0
        bclr    #0,d0
        lea     52(a5),a5
        adda.l  d0,a5
        dbra    d7,.case
; Target-only refusal checks: out-of-range viewport and unequal spans.
        lea     screen,a0
        lea     screen_before_negative,a1
        move.l  #307200,d4
.save_negative_screen:
        move.b  (a0)+,(a1)+
        subq.l  #1,d4
        bne     .save_negative_screen
        lea     state,a0
        lea     screen,a1
        moveq   #30,d0
        bsr     pg_present_viewport
        cmpi.l  #-1,d0
        bne     failed
        lea     state,a0
        lea     screen,a1
        moveq   #0,d0
        moveq   #0,d1
        moveq   #0,d2
        moveq   #0,d3
        moveq   #0,d4
        bsr     pg_present_viewport
        cmpi.l  #-1,d0
        bne     failed
        lea     screen,a0
        lea     screen_before_negative,a1
        move.l  #307200,d4
.compare_negative_screen:
        cmpm.b  (a0)+,(a1)+
        bne     failed
        subq.l  #1,d4
        bne     .compare_negative_screen
        lea     planar,a0
        move.l  #307200,d0
.append_planar:
        move.b  (a0)+,(a6)+
        subq.l  #1,d0
        bne     .append_planar
        clr.w   -(sp)
        pea     filename
        move.w  #$3c,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi     failed
        move.w  d0,handle
        pea     results
        move.l  #RESULT_LEN,-(sp)
        move.w  d0,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        cmpi.l  #RESULT_LEN,d0
        bne     failed
        move.w  handle,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
; Record physical base/mode/monitor and the active Videl buffer.
        move.w  #2,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,videl_header
        move.w  #-1,-(sp)
        move.w  #88,-(sp)
        trap    #14
        addq.l  #4,sp
        move.w  d0,videl_header+4
        move.w  pg_videl_monitor,videl_header+6
        clr.w   -(sp)
        pea     videl_filename
        move.w  #$3c,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi     failed
        move.w  d0,handle
        pea     videl_header
        move.l  #8,-(sp)
        move.w  d0,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        cmpi.l  #8,d0
        bne     failed
        move.l  pg_videl_fb,-(sp)
        move.l  #307200,-(sp)
        move.w  handle,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        cmpi.l  #307200,d0
        bne     failed
        move.w  handle,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
; Restore-test run writes XBIOS readback before and after the restoration.
        moveq   #RESTORE_CHECK,d0
        beq     .wait_key
        bsr     pg_videl_end
        move.w  pg_videl_oldmode,restore_header
        move.w  #-1,-(sp)
        move.w  #88,-(sp)
        trap    #14
        addq.l  #4,sp
        move.w  d0,restore_header+2
        move.l  pg_videl_oldphys,restore_header+4
        move.w  #2,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,restore_header+8
        move.l  pg_videl_oldlog,restore_header+12
        move.w  #3,-(sp)
        trap    #14
        addq.l  #2,sp
        move.l  d0,restore_header+16
        pea     restore_palette
        move.w  #256,-(sp)
        clr.w   -(sp)
        move.w  #94,-(sp)
        trap    #14
        lea     10(sp),sp
        clr.w   -(sp)
        pea     restore_filename
        move.w  #$3c,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi     failed
        move.w  d0,handle
        pea     restore_header
        move.l  #20,-(sp)
        move.w  handle,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        cmpi.l  #20,d0
        bne     failed
        pea     pg_videl_oldpalette
        move.l  #1024,-(sp)
        move.w  handle,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        cmpi.l  #1024,d0
        bne     failed
        pea     restore_palette
        move.l  #1024,-(sp)
        move.w  handle,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        cmpi.l  #1024,d0
        bne     failed
        move.w  handle,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        clr.w   -(sp)
        move.w  #$4c,-(sp)
        trap    #1
.wait_key:
; Keep Videl active for the debugger; restore mode/base/palette on key.
        move.w  #8,-(sp)
        trap    #1
        addq.l  #2,sp
        bsr     pg_videl_end
        clr.w   -(sp)
        move.w  #$4c,-(sp)
        trap    #1
failed:
        move.w  #1,-(sp)
        move.w  #$4c,-(sp)
        trap    #1
; Harness-only row mover (independent of gfx_copy_rect).
; a0 destination, d1 its stride, a1 source, d4 its stride, d2 width (>=1), d3 rows-1.
place:
        movea.l a0,a2
        move.l  d2,d0
.pb:
        move.b  (a1)+,(a2)+
        subq.l  #1,d0
        bne     .pb
        suba.l  d2,a1
        adda.l  d4,a1
        adda.l  d1,a0
        dbra    d3,place
        rts
; d0 native value, a4 points to bytewise LE output; advance a4.
put_le:
        move.l d0,d5
        move.b d5,(a4)+
        lsr.l #8,d5
        move.b d5,(a4)+
        lsr.l #8,d5
        move.b d5,(a4)+
        lsr.l #8,d5
        move.b d5,(a4)+
        rts
        include "draw.s"
        include "c2p.s"
        include "startup-bitmap.s"
        include "geometry.s"
        include "startup-viewport.s"
        include "graphics-boot.s"
        include "viewport-present.s"
        include "videl-adapter.s"
pg_bitmap_unproven: bra failed
pg_viewport_unproven: bra failed
        section data,data
filename: dc.b "PGDRAW.OUT",0
videl_filename: dc.b "PGVIDEL.OUT",0
restore_filename: dc.b "PGREST.OUT",0
        even
fixture_palette: incbin "frame.palette.bin"
        even
inputs: incbin "draw-input.bin"
        section bss,bss
        even
handle: ds.w 1
        even
videl_header: ds.b 8
restore_header: ds.b 20
restore_palette: ds.l 256
results: ds.b RESULT_LEN
screen: ds.b 640*480
screen_before_negative: ds.b 640*480
state: ds.b $33240
planar: ds.b 640*480
stack: ds.b 8192
stack_end:
