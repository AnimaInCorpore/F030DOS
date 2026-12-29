; Only with TEST: keys and mouse moves from UW2.KEY, at their time, and a log for Hatari.
; Target artefact: no DOS counterpart.
;
; A step is four words: what, a, b, c.
;   0  the end        1  wait a ticks of 256 a second     2  wait until the view was drawn a times more
;   3  scan code a    4  mouse to a, b with the PC's buttons c     5  log a
;   7  take a picture: hatari.py watches the word at PICTURES
;   6  wait until the game has asked for the mouse a times more
;   8  lead the game's pointer to a, b, then the PC's buttons c
;   9  put the word b, or its bits if c is 1, into the game's data at a; if c is 2, the byte b to 8 behind
;      where the far pointer at a leads, which is the health when a is $827e
;  10  draw the next view twice, in bytes as lock.py proves it, and then in 16-bit pixels, and take a
;      picture with both still there: test_view
; If there is a file LIVE.ON the game is led from outside while it runs (live.py): test_live.
; It also keeps the last writes to the registers of the Ad Lib card, with their times.

PICTURES equ    $3fc                    ; TOS uses it only when a program crashes
WHERE   equ     $3f8                    ; just behind the PC's memory
SAMPLES equ     $3f4                    ; the places the clock interrupted, a ring
MOSTSAMPLES equ 8192
WRITES  equ     $3f0                    ; those writes, a ring
MOSTWRITES equ  8192
STACK   equ     40                      ; with STACKS: longs of the stack, for the first so many samples
MOSTSTACKS equ  4096
CALLERS equ     $3e4                    ; where they are
MOSTSTEPS equ   4000
PAGE    equ     $3ec                    ; step 10: the 16-bit page's top line,
COLOURS equ     $3e8                    ; and the palette in such pixels

test_open:
        clr.w   PICTURES.w
        move.l  #test_samples,SAMPLES.w
        move.l  #test_writes,WRITES.w
        move.l  #G+1-$a0000,WHERE.w     ; the PC's 640 K from the last byte to the first
        ifd     STACKS
        pea     STACK*4*MOSTSTACKS.l
        GEMDOS  $48,6                   ; Malloc
        move.l  d0,test_stacks
        move.l  d0,CALLERS.w
        endc
        clr.w   -(a7)
        pea     test_name(pc)
        GEMDOS  $3d,8
        move.l  d0,d7
        bmi     .none
        pea     test_steps
        pea     MOSTSTEPS*8.l
        move.w  d7,-(a7)
        GEMDOS  $3f,12
        move.w  d7,-(a7)
        GEMDOS  $3e,4
.none   move.l  #test_steps,test_at
        move.w  #160,test_x
        move.w  #100,test_y
        pea     test_stderr(pc)
        subq.l  #4,a7
        dc.w    $7300
        addq.l  #8,a7
        move.l  d0,test_nf
        clr.w   -(a7)
        pea     live_on(pc)
        GEMDOS  $3d,8
        tst.l   d0
        bmi     .alone
        move.w  d0,-(a7)
        GEMDOS  $3e,4
        st      live
        move.b  #2,live_flags           ; ticks, and that at once
.alone  rts
; d0 = the interrupted place
test_sample:
        tst.b   live
        bne     .live
        movem.l d1/a0,-(a7)
        lea     test_samples,a0
        move.l  (a0),d1
        addq.l  #1,(a0)
        and.w   #MOSTSAMPLES-1,d1
        move.l  d0,4(a0,d1.w*4)
        ifd     STACKS                  ; and the callers: what is on its stack
        cmp.l   #MOSTSTACKS,(a0)
        bhi     .full
        movem.l d2/a1,-(a7)
        move.l  (a0),d1
        subq.l  #1,d1
        mulu.l  #STACK*4,d1
        move.l  test_stacks,a0
        add.l   d1,a0
        lea     8+8+4+4+8(a7),a1        ; d2/a1, d1/a0, back to the timer, its d0, the interrupt's frame
        moveq   #STACK-1,d1
.level  move.l  (a1)+,(a0)+
        dbra    d1,.level
        movem.l (a7)+,d2/a1
.full
        endc
        movem.l (a7)+,d1/a0
.live   rts
; d1.b = register, d2.b = value
test_write:
        movem.l d0-d1/a0,-(a7)
        lea     test_writes,a0
        move.l  (a0),d0
        addq.l  #1,(a0)
        and.w   #MOSTWRITES-1,d0
        lea     4(a0,d0.w*4),a0
        move.w  ticks+2,(a0)+
        move.b  d1,(a0)+
        move.b  d2,(a0)
        movem.l (a7)+,d0-d1/a0
        rts
test_stderr: dc.b "NF_STDERR",0
test_name: dc.b "UW2.KEY",0
        even

; from the retrace, all registers kept
test_vbl:
        movem.l d0-d7/a0-a6,-(a7)
.step   move.l  test_at,a2
        move.w  (a2),d0
        beq     .rts
        move.w  2(a2),d1
        ext.l   d1
        subq.w  #1,d0
        beq     .ticks
        subq.w  #1,d0
        beq     .views
        subq.w  #1,d0
        beq     .key
        subq.w  #1,d0
        beq     .mouse
        subq.w  #1,d0
        beq     .log
        subq.w  #1,d0
        beq     .asked
        subq.w  #1,d0
        beq     .picture
        subq.w  #1,d0
        beq     .aim
        subq.w  #1,d0
        bne     .both
        and.l   #$ffff,d1
.at2    lea     G-(DGR+1),a0
        GREL    .at2+2
        sub.l   d1,a0
        move.w  4(a2),d0
        tst.w   6(a2)
        beq     .set
        cmp.w   #2,6(a2)
        beq     .far
        or.w    (a0),d0
.set    move.w  d0,(a0)
        bra     .next
.far    moveq   #0,d1
        move.w  -2(a0),d1               ; its segment, and its offset
        lsl.l   #4,d1
        moveq   #0,d2
        move.w  (a0),d2
        add.l   d2,d1
.at3    lea     G-8,a0
        GREL    .at3+2
        sub.l   d1,a0
        move.b  d0,(a0)
        bra     .next
.both   tst.b   test_waits
        bne     .drawn
        st      test_waits
        move.b  #1,test_twice
        bra     .rts
.drawn  tst.b   test_twice
        bne     .rts
        sf      test_waits
        bra     .next
.picture
        addq.w  #1,PICTURES.w
        bra     .log
.asked  move.l  test_asked,d0
        bra     .until
.views  move.l  test_views,d0
        bra     .until
.ticks  move.l  ticks,d0
.until  tst.b   test_waits
        bne     .waits
        st      test_waits
        add.l   d0,d1
        move.l  d1,test_end
.waits  cmp.l   test_end,d0
        bmi     .rts
        sf      test_waits
        bra     .next
.key    move.b  d1,d0
        move.w  sr,-(a7)
        or.w    #$700,sr
        bsr     key
        move.w  (a7)+,sr
        bra     .next
.mouse  move.w  4(a2),d2
        move.w  sr,-(a7)
        or.w    #$700,sr
        move.w  d1,d0
        sub.w   test_x,d0
        add.w   d0,mouse_x
        move.w  d1,test_x
        move.w  d2,d0
        sub.w   test_y,d0
        add.w   d0,mouse_y
        move.w  d2,test_y
.buttons
        move.w  6(a2),d0                ; the PC's: 1 left, 2 right
        moveq   #0,d1
        lsr.w   #1,d0
        bcc     .right
        addq.w  #2,d1
.right  lsr.w   #1,d0
        bcc     .put
        addq.w  #1,d1
.put    move.b  d1,mouse_keys
        move.w  (a7)+,sr
        bra     .next
; the game moves its pointer by half of what the mouse counts, and keeps it inside a rectangle
.aim    move.l  test_asked,d0
        cmp.l   test_next,d0
        bmi     .rts
.at     lea     G-(DGR+$268+1),a0
        GREL    .at+2
        sub.w   (a0),d1
        move.w  #199,d2                 ; its lines count from the bottom
        sub.w   -2(a0),d2
        neg.w   d2
        add.w   4(a2),d2
        move.w  sr,-(a7)
        or.w    #$700,sr
        move.w  d1,d0
        or.w    d2,d0
        beq     .there
        cmp.w   #12,test_tries
        beq     .there
        addq.w  #1,test_tries
        add.w   d1,d1
        add.w   d2,d2
        add.w   d1,mouse_x
        add.w   d2,mouse_y
        move.w  (a7)+,sr
        move.l  test_asked,d0
        addq.l  #6,d0
        move.l  d0,test_next
        bra     .rts
.there  clr.w   test_tries
        clr.l   test_next
        bra     .buttons
.log
        ifd     STACKS
        cmp.w   #103,d1                 ; from here on
        bne     .old
        clr.l   test_samples
.old
        endc
        move.l  d1,d0
        bsr     test_long
        move.l  ticks,d0
        bsr     test_long
        move.l  test_views,d0
        bsr     test_long
        move.l  vbls,d0
        tst.b   mode16
        beq     .planes
        bset    #31,d0                  ; the screen has 16-bit pixels
.planes bsr     test_long
        lea     test_line(pc),a0
        bsr     test_print
.next   addq.l  #8,test_at
        bra     .step
.rts    movem.l (a7)+,d0-d7/a0-a6
        rts
test_line: dc.b 10,0

; At the start of a view, from x_2fd68: with step 10 it is drawn as if there were no 16-bit page, and then
; again with it.  Its pages of expanded memory are forgotten in between, so that they are mapped again
test_view:
        cmp.b   #1,test_twice
        beq     .bytes
        cmp.b   #2,test_twice
        bne     .rts
        addq.l  #4,a7                   ; this is the first of them: v16 stays 0
.rts    rts
.bytes  addq.b  #1,test_twice
        sf      v16
        sf      v16_kept
        movem.l d0-d5/a2-a6,-(a7)
        move.l  g_es,-(a7)              ; and g_ds
        move.w  g_bp,-(a7)
        jsr     f2fd68
        move.w  (a7)+,g_bp
        move.l  (a7)+,g_es
        movem.l (a7)+,d0-d5/a2-a6
        st      G-($5fde0+$e4ce)
        st      G-($5fde0+$e4d1)
        addq.b  #1,test_twice
        rts
; at its end, when all of it is on the page
test_shown:
        cmp.b   #3,test_twice
        bne     .rts
        move.l  v16_page,PAGE.w
        add.l   #(V16H-1)*LINE16,PAGE.w
        move.l  #p16_colour,COLOURS.w
        sf      test_twice
        addq.w  #1,PICTURES.w
.rts    rts

; Led from outside.  The game goes on until one of these has come about, looked at whenever it asks for the
; mouse and in every pass of its main loop:
;   live_flags: 1 so many passes, 2 so many ticks, 4 the steps are done, 8 the function has returned
; Then it writes LIVE.OUT and waits for LIVE.IN, so that nothing changes but what interrupts do.
; LIVE.OUT: 16 longs, see .state; 4096 bytes of the stack, whose return addresses tell where the program is; the
; PC's 640 K from the last byte to the first.  LIVE.IN, in words:
;   1, address long, n, n words of which the low byte counts     into the PC's memory
;   2, n, n * 4 words                                            steps
;   3, address long, n, n words                                  call a far function from the main loop
;   0, flags, passes long, ticks long                            the end: go on
LIVESTACK equ   4096
MOSTLIVE equ    32768
live_orders equ test_samples+4          ; which is not kept then

; Once in every pass of the main loop, from x_1e272
test_loop:
        tst.b   live
        bne     .live
        rts
.live   movem.l d0-d7/a0-a6,-(a7)
        addq.l  #1,live_loops
        st      live_here
        bsr     test_live
        sf      live_here
        move.l  live_call,d0
        beq     .rts
        clr.l   live_call
        move.l  g_es,-(a7)              ; and g_ds
        move.w  g_bp,-(a7)
        moveq   #0,d1
        move.w  live_args,d1
        lea     4(a6,d1.l*2),a6         ; the callee steps over the return address
        lea     live_args+2,a0
        move.l  a6,a1
        bra     .in
.arg    move.w  (a0)+,-(a1)
.in     dbra    d1,.arg
        move.l  d0,a0
        st      live_calling
        jsr     (a0)
        sf      live_calling
        move.w  d0,live_ax
        move.w  d3,live_ax+2
        move.w  (a7)+,g_bp
        move.l  (a7)+,g_es
.rts    movem.l (a7)+,d0-d7/a0-a6
        rts

; Changes nothing
test_live:
        tst.b   live
        beq     .not
        tst.b   in_timer                ; not from an interrupt, which may have come while files are at work
        bne     .not
        movem.l d0-d7/a0-a6,-(a7)
        move.b  live_flags,d0
        btst    #0,d0
        beq     .ticks
        move.l  live_loops,d1
        cmp.l   live_passes,d1
        bge     .now
.ticks  btst    #1,d0
        beq     .steps
        move.l  ticks,d1
        cmp.l   live_ticks,d1
        bge     .now
.steps  btst    #2,d0
        beq     .calls
        move.l  test_at,a0
        tst.w   (a0)
        beq     .now
.calls  btst    #3,d0
        beq     .rts
        tst.l   live_call
        bne     .rts
        tst.b   live_calling
        bne     .rts
.now    bsr     .state
        bsr     .orders
.rts    movem.l (a7)+,d0-d7/a0-a6
.not    rts

.state  lea     live_state,a3
        move.l  live_loops,(a3)+
        moveq   #0,d0
        move.b  live_here,d0
        move.l  d0,(a3)+
        move.b  live_calling,d0
        or.l    live_call,d0
        move.l  d0,(a3)+
        move.l  live_ax,(a3)+
        move.l  test_at,a0
        moveq   #0,d0
        move.w  (a0),d0
        move.l  d0,(a3)+
        move.l  test_views,(a3)+
        move.l  acia_losses,(a3)+       ; and bytes that came
        move.l  ticks,(a3)+
        move.l  vbls,(a3)+
        move.b  mode16,d0
        move.l  d0,(a3)+
        lea     4+4+15*4(a7),a0         ; as it was where this was called
        move.l  a0,(a3)+
        move.l  a6,(a3)+
        move.l  #test_samples,(a3)+
        moveq   #0,d0
        move.w  faces_slips,d0
        move.l  d0,(a3)+
        move.l  live_early,(a3)+
        moveq   #2,d0
        add.b   late_most,d0            ; pages for views
        move.l  d0,(a3)+
        clr.w   -(a7)
        pea     live_new(pc)
        GEMDOS  $3c,8                   ; Fcreate
        move.w  d0,d7
        bmi     .state
        pea     live_state
        pea     64.w
        move.w  d7,-(a7)
        GEMDOS  $40,12
        move.l  live_state+40,-(a7)
        pea     LIVESTACK.w
        move.w  d7,-(a7)
        GEMDOS  $40,12
        move.l  WHERE.w,-(a7)
        pea     $a0000
        move.w  d7,-(a7)
        GEMDOS  $40,12
        move.w  d7,-(a7)
        GEMDOS  $3e,4
        pea     live_out(pc)
        pea     live_new(pc)
        clr.w   -(a7)
        GEMDOS  $56,12                  ; Frename
        rts

.orders clr.w   -(a7)
        pea     live_in(pc)
        GEMDOS  $3d,8
        move.w  d0,d7
        bmi     .orders
        pea     live_orders
        pea     MOSTLIVE
        move.w  d7,-(a7)
        GEMDOS  $3f,12
        move.w  d7,-(a7)
        GEMDOS  $3e,4
        pea     live_in(pc)
        GEMDOS  $41,6
        lea     live_orders,a3
.order  move.w  (a3)+,d0
        beq     .on
        subq.w  #1,d0
        beq     .poke
        subq.w  #1,d0
        beq     .play
        move.l  (a3)+,d1                ; a function
        lea     live_args,a0
        move.w  (a3)+,d0
        move.w  d0,(a0)+
        bra     .word
.words  move.w  (a3)+,(a0)+
.word   dbra    d0,.words
        move.l  d1,live_call
        bra     .order
.poke   move.l  WHERE.w,a0
        add.l   #$a0000,a0
        sub.l   (a3)+,a0                ; one behind the byte
        move.w  (a3)+,d0
        bra     .byte
.bytes  move.w  (a3)+,d1
        move.b  d1,-(a0)
.byte   dbra    d0,.bytes
        bra     .order
.play   lea     test_steps,a0
        move.w  (a3)+,d0
        move.w  sr,-(a7)
        or.w    #$700,sr
        move.l  a0,test_at
        bra     .step
.steps8 move.l  (a3)+,(a0)+
        move.l  (a3)+,(a0)+
.step   dbra    d0,.steps8
        clr.w   (a0)
        sf      test_waits
        move.w  (a7)+,sr
        bra     .order
.on     move.w  (a3)+,d0
        move.b  d0,live_flags
        move.l  (a3)+,d0
        add.l   live_loops,d0
        move.l  d0,live_passes
        move.l  (a3)+,d0
        add.l   ticks,d0
        move.l  d0,live_ticks
        rts
live_on: dc.b   "LIVE.ON",0
live_in: dc.b   "LIVE.IN",0
live_out: dc.b  "LIVE.OUT",0
live_new: dc.b  "LIVE.NEW",0
        even

; a0 = text
test_print:
        move.l  a0,-(a7)
        move.l  test_nf,-(a7)
        subq.l  #4,a7
        dc.w    $7301
        lea     12(a7),a7
        rts
test_long:
        lea     test_digits+8,a0
        clr.b   1(a0)
        move.b  #" ",(a0)
        moveq   #7,d1
.digit  moveq   #15,d2
        and.w   d0,d2
        move.b  .hex(pc,d2.w),-(a0)
        lsr.l   #4,d0
        dbra    d1,.digit
        bra     test_print
.hex    dc.b    "0123456789abcdef"

        cnop    0,4
test_at: ds.l   1
test_end: ds.l  1
test_nf: ds.l   1
test_views: ds.l 1
test_asked: ds.l 1
test_next: ds.l 1
test_tries: ds.w 1
test_x: ds.w    1
test_y: ds.w    1
live_loops: ds.l 1
live_early: ds.l 1                      ; pages drawn over before they were shown: vga16.s
live_passes: ds.l 1
live_ticks: ds.l 1
live_call: ds.l 1
live_ax: ds.l   1
live_state: ds.l 16
live_args: ds.w 32
live:   ds.b    1
live_here: ds.b 1
live_calling: ds.b 1
live_flags: ds.b 1
test_waits: ds.b 1
test_twice: ds.b 1
test_digits: ds.b 10
        even
test_steps: ds.b MOSTSTEPS*8
        ds.w    4
        cnop    0,4
test_samples: ds.l MOSTSAMPLES+1
        ifd     STACKS
test_stacks: ds.l 1
        endc
test_writes: ds.l MOSTWRITES+1
