; What the CPU does while an animation waits: the lists of pictures to come.
; Target: MC68030.  Record: films.md#falcon
;
; A picture as runs of planes takes up to 0.2 s to make, more than a frame has.  This
; makes them ahead, on a stack of its own, in the time that is left before a frame is
; due and until the display has left a page; `planes_make` asks after every few pixels
; whether that time is over, and goes on in the next one.
;
; Target artefact, all of it: no DOS counterpart.

IDLE_ROOM       equ     128*1024        ; that stays free, for the pictures that are needed
IDLE_STACK      equ     4096            ; also for the interrupts

; in what may be interrupted: is the time over?  Keeps all registers.
        macro   IDLE
        tst.b   idle_on
        beq.s   .go\@
        bsr     idle_check
.go\@
        endm

; Before an animation: nothing is made yet.
idle_open:
        bsr     idle_finish
        clr.w   idle_actor
        clr.w   idle_state
        sf      idle_none
        clr.l   idle_sp
        rts

; d0 = until then, in `ticks`, there is nothing else to do.
idle_run:
        sf      idle_page
        bra.s   idle_begin
; until the display has left the page
idle_shown:
        move.l  #$7fffffff,d0
        st      idle_page
idle_begin:
        tst.b   idle_none
        bne.s   idle_nothing
        move.l  d0,idle_until
        movem.l d3-d7/a3-a6,-(sp)
        st      idle_on
        move.l  sp,idle_main
        move.l  idle_sp,d0
        beq.s   .begin
        move.l  d0,sp
        movem.l (sp)+,d0-d7/a0-a6
        rts
.begin  lea     idle_stack+IDLE_STACK,sp
        bra.s   idle_task
idle_nothing:
        rts

; A picture that is begun: to its end.  Its canvas and the memory for lists are free.
idle_finish:
        tst.b   idle_busy
        beq.s   idle_nothing
        st      idle_ends
        move.l  #$7fffffff,d0
        bsr.s   idle_run
        sf      idle_ends
        rts

idle_check:
        move.l  d0,-(sp)
        tst.b   idle_page
        beq.s   .time
        tst.b   base_new
        bne.s   .time
        tst.b   idle_ends
        beq.s   .over
.time   move.l  idle_until,d0
        sub.l   ticks,d0
        ble.s   .over
        move.l  (sp)+,d0
        rts
.over   move.l  (sp)+,d0
; the task's side of idle_run: from here on it goes on
idle_yield:
        movem.l d0-d7/a0-a6,-(sp)
        move.l  sp,idle_sp
        move.l  idle_main,sp
        sf      idle_on
        movem.l (sp)+,d3-d7/a3-a6
        rts

; The pictures of all actors, one by one, each as its actor is turned now.
idle_task:
.next   IDLE
        move.w  idle_actor,d0
        cmp.w   actor_count,d0
        bhs     .none
        mulu.w  #A_SIZE,d0
        lea     actors,a3
        add.l   d0,a3
        tst.l   A_PICTURES(a3)
        beq.s   .actor
        cmp.l   stream_actor,a3
        beq.s   .actor
        move.w  idle_state,d0
        beq.s   .state                  ; a DELT has one
        cmp.w   A_COUNT(a3),d0
        bhs.s   .actor
.state  addq.w  #1,idle_state
        bsr     list_place
        tst.l   (a1)
        bne.s   .next
        move.l  arena_end,d1
        sub.l   arena_at,d1
        cmp.l   #IDLE_ROOM,d1
        blt.s   .none
        st      idle_busy
        move.l  a1,-(sp)
        move.l  (a0),a0
        movem.w A_BOXX(a3),d0-d1
        bsr     planes_make
        move.l  (sp)+,a1
        move.l  d0,(a1)
        sf      idle_busy
        tst.b   idle_ends
        beq     .next
        bsr     idle_yield
        bra     .next
.actor  addq.w  #1,idle_actor
        clr.w   idle_state
        bra     .next
.none   st      idle_none
        bsr     idle_yield
        bra.s   .none

; a3 = actor, d0.w = one of its pictures: its place in a0, that of its list in a1, and
; its mirrors in d2.
list_place:
        and.l   #$ffff,d0
        move.l  A_PICTURES(a3),a0
        lea     (a0,d0.l*4),a0
        move.l  a0,d0
        sub.l   #pictures,d0
        lea     picture_lists,a1        ; four for each picture, by its mirrors
        lea     (a1,d0.l*4),a1
        move.w  A_MIRROR(a3),d2
        lea     (a1,d2.w*4),a1
        rts

; DOS: 0x8D370; record: film.md#clock, films.md#falcon
; The rest of the frame of an animation.  A frame that took too long shortens the ones
; behind it, up to LATE_MOST, so that the film keeps the original's time; what the
; original itself waits for in a transition is no such debt.
LATE_MOST       equ     125             ; ticks: half a second

scene_wait:
        move.l  d3,-(sp)
        moveq   #0,d3
        move.w  frame_ticks,d3
        cmp.l   present_took,d3
        bge.s   .least
        move.l  present_took,d3
.least  add.l   frame_mark,d3           ; when it is due
.more   move.l  d3,d0
        sub.l   ticks,d0
        ble.s   .due
        cmp.l   #AHEAD_TICKS,d0
        blt.s   .lists
        bsr     stream_ahead            ; there is time to read
        tst.w   d0
        bne.s   .more
.lists  move.l  d3,d0
        bsr     idle_run
        bra.s   .more
.due    move.l  ticks,d0
        move.l  d0,present_from
        sub.l   d3,d0
        cmp.l   #LATE_MOST,d0
        ble.s   .debt
        moveq   #LATE_MOST,d0
.debt   move.l  present_from,d1
        sub.l   d0,d1
        move.l  d1,frame_mark
        move.l  (sp)+,d3
        rts

; how long the picture took to show
scene_shown:
        move.l  ticks,d0
        sub.l   present_from,d0
        move.l  d0,present_took
        rts
