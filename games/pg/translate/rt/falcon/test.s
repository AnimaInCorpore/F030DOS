; Only with TEST: keys, mouse and pictures from PG.KEY, each at its time, and samples of what the program does.
; Target artefact: no DOS counterpart.
;
; A step is four words: what, a, b, c.
;   0  the end                              1  wait a hundredths of a second
;   2  wait until the game has asked for a key a times more: it is not computing then; b hundredths at most,
;      since some of its screens look at the mouse alone
;   3  the key a, as TOS has it: number << 8 | letter
;   4  the mouse to a, b, in pixels, with the PC's buttons c
;   5  take a picture: hatari.py watches the word at PICTURES
;   6  a = 0: remember what the lowest button shows; else wait until it shows that again, with a space every
;      a hundredths, b times at most
;   7  wait until the game has asked for keys a hundredths long without a pause of 15; b hundredths at most.
;      The time of this step is the end of the last such pause: then the game was done with what it had to do
; Times and the steps they belong to are kept in test_times.

PICTURES equ    $3fc                    ; TOS uses these only when a program crashes
SHOWN   equ     $3f8                    ; the screen, a byte a pixel, from the last to the first
SAMPLES equ     $3f4                    ; the places the clock interrupted, a ring
TIMES   equ     $3f0                    ; when each step was done, in the clock's ticks
DEAD    equ     $3ec
WRITES  equ     $3e8                    ; what the sound cards were told, 8 bytes each: memory of TOS's
MOSTWRITES equ  98304
MOSTSAMPLES equ 65536
MOSTSTEPS equ   4000
TEST_PAUSE equ  15                      ; box86.py and pc/pgtest.s have the same

test_open:
        clr.w   PICTURES.w
        clr.w   DEAD.w
        move.l  #shown,SHOWN.w
        move.l  #test_samples,SAMPLES.w
        move.l  #test_times,TIMES.w
        move.l  #MOSTWRITES*8,-(a7)     ; not from the game's memory: with less it arranges everything in another way
        GEMDOS  $48,6                   ; Malloc
        tst.l   d0
        ble     crash
        move.l  d0,test_log
        move.l  d0,test_log_at
        move.l  d0,WRITES.w
        move.l  d0,a0
        move.l  #MOSTWRITES,d0
.clear  clr.l   (a0)+
        clr.l   (a0)+
        subq.l  #1,d0
        bne.s   .clear
        clr.w   -(a7)
        pea     test_name(pc)
        GEMDOS  $3d,8
        move.l  d0,d3
        bmi.s   .none
        pea     test_steps
        pea     MOSTSTEPS*8.l
        move.w  d3,-(a7)
        GEMDOS  $3f,12
        move.w  d3,-(a7)
        GEMDOS  $3e,4
.none   move.l  #test_steps,test_at
        rts
test_name: dc.b "PG.KEY",0
        even

; An interrupt of the PC's clock comes so late that it is given up: why?  Changes d2 a0
test_lose:
        lea     test_lost,a0
        tst.w   timer_on
        beq.s   .this
        addq.l  #4,a0
        tst.b   rt_if
        beq.s   .flag
        tst.b   opl_busy
        bne.s   .this
        addq.l  #4,a0
.this   addq.l  #1,(a0)
        rts
.flag   addq.l  #8,a0
        tst.w   B-AIL_BUSY-2
        beq.s   .if
        addq.l  #4,a0                   ; the last one is still at work
.if     addq.l  #1,(a0)
        rts

; d6.w = register << 8 | value: with the number of the clock's interrupts that the game has had.  Changes a0 d6 d7
test_write:
        and.l   #$ffff,d6
; the same for a block of the effects: address and length after 1 << 24 and 2 << 24
test_put:
        move.w  sr,-(a7)
        move.w  #$2700,sr
        move.l  test_log_at,a0
        move.l  a0,d7
        sub.l   test_log,d7
        cmp.l   #(MOSTWRITES-1)*8,d7    ; the last one stays 0
        bhs.s   .full
        move.l  test_served,(a0)+
        move.l  d6,(a0)+
        move.l  a0,test_log_at
.full   move.w  (a7)+,sr
        rts
; d6 = how long, keeps it
test_block:
        move.l  d6,-(a7)
        move.l  sb_dma,d6
        or.l    #1<<24,d6
        bsr.s   test_put
        move.l  (a7),d6
        or.l    #2<<24,d6
        bsr.s   test_put
        move.l  (a7)+,d6
        rts

; from the clock; d0 = the interrupted place; all registers are saved
test_tick:
        lea     test_samples,a0
        move.l  (a0),d1
        addq.l  #1,(a0)
        and.l   #MOSTSAMPLES-1,d1
        move.l  d0,4(a0,d1.l*4)
        move.l  ticks,d2
        move.l  test_polls,d0
        cmp.l   test_asked,d0
        beq.s   .step
        move.l  d0,test_asked
        move.l  d2,d0
        sub.l   test_asked_at,d0
        move.l  d2,test_asked_at
        cmp.l   #TEST_PAUSE,d0
        blo.s   .step
        move.l  d2,test_pause
.step   move.l  test_at,a2
        move.w  2(a2),d1
        move.w  (a2),d0
        beq     .rts
        subq.w  #1,d0
        beq.s   .ticks
        subq.w  #1,d0
        beq.s   .polls
        subq.w  #1,d0
        beq     .key
        subq.w  #1,d0
        beq     .mouse
        subq.w  #1,d0
        bne     .button
        addq.w  #1,PICTURES.w
        bra     .next
.polls  move.l  test_polls,d0
        move.l  ticks,d2
        tst.b   test_waits
        bne.s   .late
        moveq   #0,d3
        move.w  4(a2),d3
        add.l   d2,d3
        move.l  d3,test_late
.late   cmp.l   test_late,d2
        bmi.s   .until
        move.l  test_end,d0             ; so be it
        bra.s   .until
.ticks  move.l  ticks,d0
.until  and.l   #$ffff,d1
        tst.b   test_waits
        bne.s   .waits
        st      test_waits
        add.l   d0,d1
        move.l  d1,test_end
.waits  cmp.l   test_end,d0
        bmi.s   .rts
        sf      test_waits
.next   move.l  a2,d0
        sub.l   #test_steps,d0
        lsr.l   #1,d0
        lea     test_times,a0
        move.l  ticks,(a0,d0.l)
        addq.l  #8,test_at
        cmp.w   #5,(a2)                 ; one picture at a time
        bne     .step
.rts    rts
.key    bsr     test_key
        bra     .next
.mouse  move.w  d1,d0
        lsl.w   #3,d0
        move.w  4(a2),d1
        lsl.w   #3,d1
        move.w  6(a2),mouse_b
        bsr     mouse_to
        bra     .next

.quiet  move.l  ticks,d0
        tst.b   test_waits
        bne.s   .still
        st      test_waits
        move.l  d0,test_end             ; here: since when
.still  move.l  d0,d2
        sub.l   test_end,d2
        cmp.w   4(a2),d2
        bhs.s   .over
        move.l  d0,d2
        sub.l   test_asked_at,d2
        cmp.l   #TEST_PAUSE,d2          ; at work
        bhs     .rts
        move.l  test_pause,d2
        cmp.l   test_end,d2
        bpl.s   .later
        move.l  test_end,d2
.later  sub.l   d2,d0
        and.l   #$ffff,d1
        cmp.l   d1,d0
        blo     .rts
.over   sf      test_waits
        move.l  a2,d0
        sub.l   #test_steps,d0
        lsr.l   #1,d0
        lea     test_times,a0
        move.l  test_pause,(a0,d0.l)
        addq.l  #8,test_at
        bra     .step

.button cmp.w   #2,d0
        beq.s   .quiet
        moveq   #0,d2                   ; 32 x 18 pixels
        lea     shown_end-422*WIDE-594,a0
        moveq   #17,d3
.line   moveq   #7,d4
.long   rol.l   #1,d2
        add.l   -(a0),d2
        dbra    d4,.long
        lea     -WIDE+32(a0),a0
        dbra    d3,.line
        tst.w   d1
        bne.s   .until_it
        move.l  d2,test_button
        bra     .next
.until_it:
        cmp.l   test_button,d2
        beq.s   .is
        move.l  ticks,d0
        tst.b   test_waits
        bne.s   .asked
        st      test_waits
        clr.w   test_spaces
        bra.s   .again
.asked  cmp.l   test_end,d0
        bmi     .rts
        addq.w  #1,test_spaces
        move.w  test_spaces,d2
        cmp.w   4(a2),d2
        bhi.s   .is
        movem.l d0-d1,-(a7)
        move.w  #$3920,d1
        bsr.s   test_key
        movem.l (a7)+,d0-d1
.again  add.l   d0,d1
        move.l  d1,test_end
        rts
.is     sf      test_waits
        bra     .next

; d1.w into TOS's ring
test_key:
        move.l  key_ring,a0
        move.w  8(a0),d0
        addq.w  #4,d0
        cmp.w   4(a0),d0
        blo.s   .in
        moveq   #0,d0
.in     move.l  (a0),a1
        moveq   #0,d2
        move.b  d1,d2
        swap    d2
        lsr.w   #8,d1
        move.b  d1,d2
        swap    d2
        move.l  d2,(a1,d0.w)
        move.w  d0,8(a0)
        rts

        cnop    0,4
test_button: ds.l 1
test_spaces: ds.w 1
        cnop    0,4
test_polls: ds.l 1
test_asked: ds.l 1
test_asked_at: ds.l 1
test_pause: ds.l 1
test_served: ds.l 1
test_lost: ds.l 5                       ; no timer, the DSP, unknown, the PC's flag, still at work
test_log: ds.l  1
test_log_at: ds.l 1
test_at: ds.l   1
test_end: ds.l  1
test_late: ds.l 1
test_waits: ds.b 1
test_dead: ds.b 1
        cnop    0,4
test_steps: ds.b MOSTSTEPS*8+8
test_times: ds.l MOSTSTEPS
test_samples: ds.l MOSTSAMPLES+1
