; Only with TEST: keys and mouse moves from TIE.KEY, at their time, and pictures and a log for Hatari.
; Target artefact: no DOS counterpart.  After games/uw2/translate/rt/falcon/test.s.
;
; A step is four words: what, a, b, c.
;   0  the end                             1  wait a ticks of 250 a second
;   2  wait until the flight has drawn a more pictures
;   3  scan code a                         4  the program's pointer to a, b, with the PC's buttons c
;   5  log a                               6  wait until the program's state is a, or b if that is not 0
;   7  take a picture: hatari.py watches the word at PICTURES
;   8  the mouse moves by a, b with the PC's buttons c
;   9  put the word b at the link address c << 16 | a
;  10  key a again and again, every 1/4 s, until the program's state is b or c

PICTURES equ    $3fc                    ; TOS uses it only when a program crashes
WHERE   equ     $3f8                    ; the PC's memory
SAMPLES equ     $3f4                    ; the places the clock interrupted, a ring
SHOWN   equ     $3f0                    ; the colours
WRITES  equ     $3ec                    ; what was written to the Ad Lib
STATS   equ     $3e8                    ; snd_played and what follows
MOSTWRITES equ  32768
MOSTSAMPLES equ 8192
MOSTSTEPS equ   4000
POINT_X equ     PC-1-$d2be6             ; the program's pointer
POINT_Y equ     PC-1-$d2be8
STATE_P equ     PC-3-$f56f8             ; a pointer to a structure with its state

test_open:
        clr.w   PICTURES.w
        move.l  #test_samples,SAMPLES.w
        move.l  #TOP-MEMTOP,WHERE.w
        move.l  #colours,SHOWN.w
        move.l  #snd_played,STATS.w
        clr.w   -(a7)
        move.l  #MOSTWRITES*12,-(a7)
        GEMDOS  $44,8                   ; Mxalloc
        move.l  d0,WRITES.w
        move.l  d0,test_write_at
        beq     .no_writes
        move.l  d0,a0
        move.w  #MOSTWRITES-1,d1
.empty  clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        dbra    d1,.empty
.no_writes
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
        pea     test_stderr(pc)
        subq.l  #4,a7
        dc.w    $7300
        addq.l  #8,a7
        move.l  d0,test_nf
        rts
; d1.b = a register, d2.b = its value, at IPL 7: with the clock's time and the sound's.  Changes d0
test_write:
        move.l  test_write_at,d0
        beq     .none
        move.l  a0,-(a7)
        move.l  d0,a0
        sub.l   WRITES.w,d0
        cmp.l   #(MOSTWRITES-1)*12,d0   ; the last one stays 0
        bhs     .full
        move.l  ticks,(a0)+
        moveq   #0,d0
        move.b  d1,d0
        lsl.w   #8,d0
        move.b  d2,d0
        move.l  d0,(a0)+
        move.l  snd_stamp,(a0)+
        move.l  a0,test_write_at
.full   move.l  (a7)+,a0
.none   rts
; d0 = the interrupted place
test_sample:
        movem.l d1/a0,-(a7)
        lea     test_samples,a0
        move.l  (a0),d1
        addq.l  #1,(a0)
        and.w   #MOSTSAMPLES-1,d1
        move.l  d0,4(a0,d1.w*4)
        movem.l (a7)+,d1/a0
        rts
; the crash handler has the registers in crash_pc and so on
test_crash:
        movem.l d0-d7/a0-a6,-(a7)
        lea     test_stopped(pc),a0
        bsr     test_print
        lea     crash_pc,a3
        move.w  #18+CRASHSTACK-1,d3
.long   move.l  (a3)+,d0
        bsr     test_long
        dbra    d3,.long
        lea     test_line(pc),a0
        bsr     test_print
        addq.w  #1,PICTURES.w
        movem.l (a7)+,d0-d7/a0-a6
        rts
test_stderr: dc.b "NF_STDERR",0
test_name: dc.b "TIE.KEY",0
test_stopped: dc.b "stopped ",0
test_line: dc.b 10,0
test_view: dc.b "view ",0
test_sound: dc.b "sound ",0
        even

; d0 = the program's state, or -1
test_state:
        move.l  STATE_P,d1
        moveq   #-1,d0
        cmp.l   #$100000,d1
        blo     .rts
        cmp.l   #MEMTOP,d1
        bhs     .rts
        move.l  #TOP-2-$14,a0
        sub.l   d1,a0
        moveq   #0,d0
        move.w  (a0),d0
.rts    rts

; from the retrace, all registers kept
test_vbl:
        movem.l d0-d7/a0-a6,-(a7)
.step   move.l  test_at,a2
        move.w  (a2),d0
        beq     .rts
        move.w  2(a2),d1
        ext.l   d1
        add.w   d0,d0
        move.w  .table(pc,d0.w),d0
        jmp     .table(pc,d0.w)
.table  dc.w    0,.ticks-.table,.drawn-.table,.key-.table,.point-.table,.log-.table,.state-.table,.picture-.table,.move-.table,.poke-.table,.press-.table
.ticks  move.l  ticks,d0
        and.l   #$ffff,d1
        bra     .until
.drawn  move.l  test_views,d0
.until  tst.b   test_waits
        bne     .waits
        st      test_waits
        add.l   d0,d1
        move.l  d1,test_end
.waits  cmp.l   test_end,d0
        bmi     .rts
        sf      test_waits
        bra     .next
.state  bsr     test_state
        cmp.w   2(a2),d0
        beq     .next
        tst.w   4(a2)
        beq     .rts
        cmp.w   4(a2),d0
        bne     .rts
        bra     .next
.press  bsr     test_state
        cmp.w   4(a2),d0
        beq     .come
        cmp.w   6(a2),d0
        beq     .come
        move.l  ticks,d0
        cmp.l   test_end,d0
        bmi     .rts
        add.l   #60,d0
        move.l  d0,test_end
        move.w  2(a2),d0
        bchg    #7,test_waits
        beq     .half
        or.b    #$80,d0
.half   move.w  sr,-(a7)
        or.w    #$700,sr
        bsr     key
        move.w  (a7)+,sr
        bra     .rts
.come   sf      test_waits
        clr.l   test_end
        bra     .next
.key    move.b  d1,d0
        move.w  sr,-(a7)
        or.w    #$700,sr
        bsr     key
        move.w  (a7)+,sr
        bra     .next
.point  move.w  d1,POINT_X
        move.w  4(a2),POINT_Y
        move.w  6(a2),d1
        bsr     mouse_now
        bra     .next
.move   move.w  sr,-(a7)
        or.w    #$700,sr
        add.w   d1,mouse_x
        move.w  4(a2),d0
        add.w   d0,mouse_y
        move.w  6(a2),d1
        bsr     mouse_now
        move.w  (a7)+,sr
        bra     .next
.poke   move.w  6(a2),d0
        swap    d0
        move.w  2(a2),d0
        move.l  #PC-1,a0
        sub.l   d0,a0
        move.w  4(a2),(a0)
        bra     .next
.picture
        addq.w  #1,PICTURES.w
.log    move.l  d1,d0
        bsr     test_long
        move.l  ticks,d0
        bsr     test_long
        move.l  test_views,d0
        bsr     test_long
        bsr     test_state
        bsr     test_long
        lea     test_line(pc),a0
        bsr     test_print
        lea     test_sound(pc),a0
        bsr     test_print
        lea     snd_gaps,a3
        moveq   #7-1,d3
.sound  move.l  (a3)+,d0
        bsr     test_long
        dbra    d3,.sound
        move.l  #$7fffffff,snd_least    ; since the last time
        clr.l   snd_waited
        lea     test_line(pc),a0
        bsr     test_print
        lea     test_view(pc),a0
        bsr     test_print
        lea     test_native,a3
        moveq   #5-1,d3
.view   move.l  (a3)+,d0
        bsr     test_long
        dbra    d3,.view
        lea     test_line(pc),a0
        bsr     test_print
.next   addq.l  #8,test_at
        bra     .step
.rts    movem.l (a7)+,d0-d7/a0-a6
        rts

; translate/picture.py takes the page here
test_shown:
        rts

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
test_write_at: ds.l 1
test_end: ds.l  1
test_nf: ds.l   1
test_views: ds.l 1
test_native: ds.l 1                     ; views by flight.s, by the translation, why (FL_REFUSED), and
test_other: ds.l 1                      ; tiles that were not marked, the last of them
test_refused: ds.l 1
test_undrawn: ds.l 1
test_undrawn_at: ds.l 1
test_missed: ds.l 1
test_missed_at: ds.l 1
TESTLOG equ     8
test_log: ds.b  24*TESTLOG              ; check.s: the first of what is not noted
test_waits: ds.b 1
test_digits: ds.b 11
        cnop    0,4
test_steps: ds.b MOSTSTEPS*8
        ds.w    4
test_samples: ds.l MOSTSAMPLES+1
