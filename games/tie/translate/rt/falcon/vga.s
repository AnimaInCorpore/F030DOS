; The PC's display on the Falcon: its page at $A0000 is a byte a pixel, the Videl's has 8 planes.
; Target: Falcon030, MC68030.  No DOS counterpart, but for the routines that name one.
;
; The translated program draws into its own page.  Whatever has changed there since the last time,
; compared with `shown`, goes to the screen, 16 pixels at a time: page.s.  In flight it is different: view.s.
; Both are in the program twice, for 320 x 200 and for the 640 x 480 that the flight can have (`big`).

PALETTE equ     $ffff9800
; 249.986 / 70.086 = 3 + RETRACE / 65536 ticks from one retrace of the VGA to the next
RETRACE equ     37148
PAGE    equ     TOP-$a0000              ; the pixels lie below it, the first one highest

vga_open:
        movem.l d3-d4,-(a7)
        XBIOS   3,2                     ; Logbase
        move.l  d0,old_screen
        XBIOS   2,2                     ; Physbase
        move.l  d0,old_base
        move.w  #-1,-(a7)
        XBIOS   88,4                    ; VsetMode: ask
        move.w  d0,old_mode
        lea     PALETTE.w,a0
        lea     old_palette,a1
        move.w  #255,d0
.pal    move.l  (a0),(a1)+
        clr.l   (a0)+
        dbra    d0,.pal
        XBIOS   37,2                    ; Vsync
        XBIOS   89,2                    ; VgetMonitor
        cmp.w   #2,d0
        seq     monitor_vga
        move.b  $ffff8007.w,old_bus
        bset    #2,$ffff8007.w          ; the blitter at 16 MHz
        sf      big
        bsr     vga_mode
        movem.l (a7)+,d3-d4
        rts

; the size of picture that `big` asks for, all of it empty and black
vga_mode:
        movem.l d0-d3/a0-a2,-(a7)
        bsr     page_mode               ; of that size: pages, screen
        move.w  #$003,d3                ; RGB or television: 320x200, 256 colours
        tst.b   big
        beq     .small
        move.w  #$10b,d3                ; 640x400, interlaced
.small  tst.b   monitor_vga
        beq     .set
        move.w  #$113,d3                ; VGA: 320x240 with doubled lines
        tst.b   big
        beq     .set
        move.w  #$01b,d3                ; 640x480
.set    XBIOS   37,2
        move.w  d3,-(a7)
        move.w  #3,-(a7)
        move.l  pages,-(a7)
        move.l  pages,-(a7)
        XBIOS   5,14                    ; VsetScreen
        XBIOS   37,2
        cmp.w   #$113,d3
        bne     .high
        add.w   #80,$ffff82a8.w         ; the 200 lines in the middle of the 240
        sub.w   #80,$ffff82aa.w
.high   cmp.w   #$10b,d3
        bne     .size
        sub.w   #40,$ffff82a8.w         ; 240 lines in each field instead of 200, as TOS's overscan has them
        add.w   #40,$ffff82aa.w
        move.w  $ffff82a8.w,d0
        cmp.w   $ffff82a6.w,d0          ; not under the border
        bhs     .top
        move.w  d0,$ffff82a6.w
.top    move.w  $ffff82aa.w,d0
        cmp.w   $ffff82a4.w,d0
        bls     .size
        move.w  d0,$ffff82a4.w
.size   sf      base_new
        st      colours_new
        movem.l (a7)+,d0-d3/a0-a2
        rts

vga_close:
        bsr     dsp_close
        move.b  old_bus,$ffff8007.w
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

VFC     equ     $ffff82a0               ; the half line that the Videl is at,
VDB     equ     $ffff82a8               ; and where the picture begins
vbl:    addq.l  #1,vbls
        tst.b   base_new
        beq     .colours
; The address goes in three bytes, and the Videl takes them when it fetches the picture's first line, some 2 ms from
; here.  An interrupt of the sound (IPL 5) can hold this one up for so long: not then, or for a frame the address is made of both.
        move.w  d0,-(a7)
        move.w  sr,-(a7)
        ifd     TEST
        move.w  VFC.w,d0
        cmp.w   VDB.w,d0
        blo     .near
        cmp.w   VDB+2.w,d0
        bhs     .near                   ; still behind the last picture
        addq.l  #1,base_late
        endc
.near   move.w  (a7),sr                 ; others may come in here
        or.w    #$700,sr
        move.w  VFC.w,d0
        sub.w   VDB.w,d0
        addq.w  #4,d0
        cmp.w   #8,d0
        blo     .near
        move.b  base+1,$ffff8201.w
        move.b  base+2,$ffff8203.w
        move.b  base+3,$ffff820d.w
        move.w  (a7)+,sr
        move.w  (a7)+,d0
        sf      base_new
.colours
        tst.b   colours_new
        beq     .same
        movem.l d0/a0-a1,-(a7)
        sf      colours_new
        lea     colours,a0
        lea     PALETTE.w,a1
        moveq   #256/8-1,d0
.eight  rept    8
        move.l  (a0)+,(a1)+
        endr
        dbra    d0,.eight
        movem.l (a7)+,d0/a0-a1
.same
        ifd     TEST
        bsr     test_vbl
        endc
        move.l  old_vbl,-(a7)
        rts

; ---- the VGA's registers ----------------------------------------------------------------------
; `out dx,al`: d3.w and d0.b.  Only the colours do something here.
rt_outb:
        cmp.w   #$3c9,d3
        beq     .colour
        cmp.w   #$3c8,d3
        bne     .rts
        move.b  d0,dac_at
        clr.b   dac_part
.rts    rts
.colour moveq   #0,d7
        move.b  dac_at,d7
        lea     colours,a0
        lea     (a0,d7.l*4),a0
        move.b  dac_part,d7
        add.w   d7,a0
        cmp.b   #2,d7                   ; red, green, nothing, blue
        bne     .put
        addq.l  #1,a0
.put    addq.b  #1,d7
        cmp.b   #3,d7
        bne     .part
        addq.b  #1,dac_at
        moveq   #0,d7
.part   move.b  d7,dac_part
        move.b  d0,d7
        lsl.b   #2,d7                   ; both machines have six bits
        move.b  d7,(a0)
        st      colours_new
        rts
; `in al,dx`: d3.w -> d0.b
rt_inb: cmp.w   #$3da,d3
        beq     .status
        sf      d0
        cmp.w   #$201,d3                ; no joystick
        bne     .rts
        st      d0
.rts    rts
; the retrace, once in every 1/70 s for one who asks all the time
.status move.l  ticks,d7
        sub.l   retrace,d7
        bmi     .no
        bsr     retrace_next
        moveq   #9,d7
        move.b  d7,d0
        rts
.no     sf      d0
        rts
; `retrace` = when the next one is due.  Changes d7/a0
retrace_next:
        move.l  ticks,d7
        sub.l   retrace,d7
        cmp.l   #4096,d7
        blo     .count
        move.l  ticks,retrace           ; long ago: begin to count again
.count  add.w   #RETRACE,retrace_part
        bcc     .less
        addq.l  #1,retrace
.less   addq.l  #3,retrace
        move.l  ticks,d7
        cmp.l   retrace,d7
        bge     .count
        rts

; DOS: 0x8FE4C(esi = colours, ebx = the first, ecx = how many), in the VGA's next retrace.  The
; retraces are counted on the program's clock, so that a fade is as long here as there.
F_8fe4c:
        tst.l   d2
        beq     .rts
        bsr     vga_before
.wait   move.l  ticks,d7
        sub.l   retrace,d7
        bmi     .wait
        bsr     retrace_next
        move.l  a5,a0
        sub.l   d4,a0
        lea     colours,a1
        moveq   #0,d7
        move.b  d1,d7
        lea     (a1,d7.l*4),a1
        move.l  d1,d0
        subq.l  #1,d2
        and.l   #$ff,d2                 ; more than all there are makes no sense
.colour moveq   #0,d7
        move.b  -(a0),d7
        lsl.w   #8,d7
        move.b  -(a0),d7
        swap    d7
        move.b  -(a0),d0
        move.b  d0,d7
        and.l   #$3f3f003f,d7           ; the VGA keeps six bits
        lsl.l   #2,d7
        move.l  d7,(a1)+
        dbra    d2,.colour
        moveq   #0,d2
        st      colours_new
.rts    rts

; DOS: 0x8FA75, kbhit: the program waits for a key
F_8fa75:
        bsr     vga_idle
        bra     T_8fa75

; DOS: 0x8FA8C, memmove(eax = to, edx = from, ebx = bytes)
F_8fa8c:
        cmp.l   d3,d0
        beq     .rts
        move.l  d1,d7
        beq     .done
        move.l  a5,a0
        sub.l   d3,a0
        move.l  a5,a1
        sub.l   d0,a1
        cmp.l   d3,d0
        bhi     .up
        cmp.l   #20,d7                  ; to a lower place: the first byte, which is the highest here, first
        bcs     .in
.align  move.w  a1,d3
        and.w   #3,d3
        beq     .aligned
        move.b  -(a0),-(a1)
        subq.l  #1,d7
        bra     .align
.aligned
        move.l  d7,d3
        lsr.l   #4,d3
        subq.l  #1,d3
.block  move.l  -(a0),-(a1)
        move.l  -(a0),-(a1)
        move.l  -(a0),-(a1)
        move.l  -(a0),-(a1)
        dbra    d3,.block
        sub.l   #$10000,d3
        bcc     .block
        and.l   #15,d7
        bra     .in
.bytes  move.b  -(a0),-(a1)
.in     dbra    d7,.bytes
.done   move.l  #$168,d3
.rts    rts
.up     sub.l   d7,a0
        sub.l   d7,a1
        cmp.l   #20,d7                  ; up to 3 to begin with, and one block at least
        bcs     .in_up
.align_up
        move.w  a1,d3
        and.w   #3,d3
        beq     .aligned_up
        move.b  (a0)+,(a1)+
        subq.l  #1,d7
        bra     .align_up
.aligned_up
        move.l  d7,d3
        lsr.l   #4,d3
        subq.l  #1,d3
.block_up
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        dbra    d3,.block_up
        sub.l   #$10000,d3
        bcc     .block_up
        and.l   #15,d7
        bra     .in_up
.bytes_up
        move.b  (a0)+,(a1)+
.in_up  dbra    d7,.bytes_up
        bra     .done

; ---- the size of the flight's picture -------------------------------------------------------------------
; The program looks for VESA and sets its modes with INT 10h (dos.s).  In 640 x 480 the page begins at $a0000, too,
; and has 640 bytes a line, without banks: flow.py, LINEAR.
; DOS: 0x6659A reads FOPTION.CFG, with the size for the flight, 0x56048 sets the mode for it.  Where there is no
; memory for 640 x 480 it is 320 x 200.
F_6659a:
        bsr     T_6659a
        tst.b   big_pages
        beq     small
        rts
F_56048:
        sub.l   #256,film_when          ; no film any more: page.s, in_film
        tst.b   big_pages
        bne     T_56048
        bsr     small
        bra     T_56048
small:  clr.l   PC-3-$ce3d0
        move.w  #$13,PC-1-$cd180
        rts
; d0.w = 0: 320 x 200, else 640 x 480.
; Not equal: there is no memory for it.  Changes d0.
vga_set:
        bsr     view_leave
        tst.w   d0
        beq     .change
        tst.b   big_pages
        bne     .change
        moveq   #1,d0
        rts
.change sne     big
        bsr     vga_mode
        moveq   #0,d0
        rts
; DOS: 0x8E34F reads IMUSE.INI, with 0x8E185 (sound.s).  If there is nothing that plays it names no card
F_8e34f:
        bsr     T_8e34f
        tst.b   snd_there
        bne     .rts
        clr.l   PC-3-$fb848
        clr.l   PC-3-$fb84c
        clr.l   PC-3-$fb850
        clr.l   PC-3-$fb854
.rts    rts

        cnop    0,4
vbls:   ds.l    1
retrace: ds.l   1
vga_when: ds.l  1
film_when: ds.l 1                       ; the last picture of a film or a room
screen: ds.l    1
base:   ds.l    1
old_screen: ds.l 1
old_base: ds.l  1
old_mode: ds.w  1
retrace_part: ds.w 1
strip:  ds.w    1                       ; the line that `vga_idle` compares next
old_bus: ds.b   1
dac_at: ds.b    1
dac_part: ds.b  1
big:    ds.b    1                       ; 640 x 480
big_pages: ds.b 1                       ; there is memory for it
monitor_vga: ds.b 1
past_film: ds.b  1                       ; something was drawn into the page that no film brought there
base_new: ds.b  1                       ; from the next retrace on another page
view_on: ds.b   1                       ; view.s: the view is drawn on the Falcon's pages
view_new: ds.b  1                       ; a view is ready that is not shown
view_here: ds.b 1                       ; within 0x56574
dsp_on: ds.b    1
dsp_locked: ds.b 1
dsp_has: ds.b   1
colours_new: ds.b 1
        cnop    0,4
colours: ds.l   256
old_palette: ds.l 256
