; Selected Falcon fixture video adapter. a0=256 00RRGGBB longword palette.
; pg_videl_begin returns d0=0 or -1; pg_videl_show converts a full chunky frame.
; pg_videl_end restores saved mode, screen bases and the Videl palette.
; No real-hardware or game timing claim; see analysis/viewport-present-adapter.md.
        section text,code
        xdef pg_videl_begin
        xdef pg_videl_show
        xdef pg_videl_end
pg_videl_begin:
        movem.l d1-d7/a0-a6,-(sp)
        movea.l a0,a4
        move.w #89,-(sp)
        trap #14
        addq.l #2,sp
        move.w d0,pg_videl_monitor
        cmpi.w #2,d0
        beq .vga
        cmpi.w #1,d0
        beq .rgb
; Other monitor types have not been verified in this fixture.
        bra .refuse
.rgb:
        move.w #$12b,pg_videl_mode
        bra .setup
.vga:
        move.w #$1b,pg_videl_mode
.setup:
; Capture the complete current Videl palette before changing the mode.
        pea pg_videl_oldpalette
        move.w #256,-(sp)
        clr.w -(sp)
        move.w #94,-(sp)
        trap #14
        lea 10(sp),sp
        move.w #-1,-(sp)
        move.w #88,-(sp)
        trap #14
        addq.l #4,sp
        move.w d0,pg_videl_oldmode
        move.w #2,-(sp)
        trap #14
        addq.l #2,sp
        move.l d0,pg_videl_oldphys
        move.w #3,-(sp)
        trap #14
        addq.l #2,sp
        move.l d0,pg_videl_oldlog
        lea pg_videl_fb_raw,a0
        move.l a0,d0
        addi.l #255,d0
        andi.l #$ffffff00,d0
        move.l d0,pg_videl_fb
        move.w pg_videl_mode,-(sp)
        move.w #3,-(sp)
        move.l d0,-(sp)
        move.l d0,-(sp)
        move.w #5,-(sp)
        trap #14
        lea 14(sp),sp
        move.l a4,-(sp)
        move.w #256,-(sp)
        clr.w -(sp)
        move.w #93,-(sp)
        trap #14
        lea 10(sp),sp
        moveq #0,d0
        bra .done
.refuse:
        moveq #-1,d0
.done:
        movem.l (sp)+,d1-d7/a0-a6
        rts
pg_videl_show:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l pg_videl_fb,a1
        move.l #19200,d0
        bsr gfx_c2p_groups
        movem.l (sp)+,d0-d7/a0-a6
        rts
pg_videl_end:
        movem.l d0-d7/a0-a6,-(sp)
        move.w pg_videl_oldmode,-(sp)
        move.w #3,-(sp)
        move.l pg_videl_oldphys,-(sp)
        move.l pg_videl_oldlog,-(sp)
        move.w #5,-(sp)
        trap #14
        lea 14(sp),sp
        pea pg_videl_oldpalette
        move.w #256,-(sp)
        clr.w -(sp)
        move.w #93,-(sp)
        trap #14
        lea 10(sp),sp
        movem.l (sp)+,d0-d7/a0-a6
        rts
        section bss,bss
        even
pg_videl_mode: ds.w 1
pg_videl_monitor: ds.w 1
pg_videl_oldmode: ds.w 1
        even
pg_videl_oldphys: ds.l 1
pg_videl_oldlog: ds.l 1
pg_videl_fb: ds.l 1
pg_videl_oldpalette: ds.l 256
pg_videl_fb_raw: ds.b 307456
        even
        section text,code
