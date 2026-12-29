; What the 68030 draws while the DSP still has faces of before: it waits in a list, not the 68030 for it.  Each
; entry says after which face it comes, and whoever takes that face's pixels does it then: p16_pump in
; rt/faces.s, called by the program or by the timer's interrupt.  So sprites, areas, the ornament at the top of the
; view, the pointer, the view's appearance and even the next view's page come in their order, and the game
; goes on meanwhile.  p16_sync is through when the list is, too.
;
; An entry: the number of faces before it, a word that is free, what does it, and what that needs.
;
; The pointer inside the view: before the game draws anything on the screen it takes the pointer away and puts it back
; afterwards.  Here it only notes that it is gone, and as a rule it is back at the same place soon.  p16_unpoint
; takes it away in earnest: when something wants to see what is under it, when it comes back elsewhere, or
; when it stays away.
; Target: MC68030.  No DOS counterpart but for the functions named.

LATE    equ     40960                   ; bytes for the list: rt/falcon/loader.s
AWAY    equ     4                       ; vertical blanks the pointer can be gone without being taken away
POINTROWS equ   32
        rsreset                         ; the pointer in a view
PT_N    rs.w    1                       ; rows:
PT_ROWS rs.w    3*POINTROWS             ; address in the VGA's memory, how many, where what was there is
PT_SIZE rs.w    0

; ---- the list -------------------------------------------------------------------------------
; Room for an entry of d7 bytes at most, done by a1: a2 = where what it needs begins.  Changes d6 d7
late_open:
        tst.b   late_on
        beq.s   .first
        move.l  late_next,a2
        add.l   a2,d7
        cmp.l   late_end,d7
        bls.s   .room
        bsr     p16_sync
.first  move.l  late_list,a2            ; there is none: nobody else looks at these
        move.l  a2,late_first
        move.l  a2,late_next
.room   move.w  faces_sent,(a2)+
        addq.l  #2,a2
        move.l  a1,(a2)+
        rts
; It ends at a2.  Changes nothing
late_close:
        move.l  a2,late_next
        move.b  #1,late_on
; The program looks itself: the last face can be back already.  Changes nothing
late_try:
        tst.b   late_on
        beq.s   .rts
        bset    #0,faces_lock
        bne.s   .rts
        bsr.s   late_due
        sf      faces_lock
.rts    rts
; What comes now, with faces_lock set.  Changes nothing
late_due:
        movem.l d0/a0,-(a7)
        move.l  late_first,a0
        move.w  faces_back,d0
        sub.w   (a0),d0
        bmi.s   .rts
        movem.l d1-d7/a1-a6,-(a7)
.next   cmp.l   late_next,a0
        beq.s   .none
        move.w  faces_back,d0
        sub.w   (a0),d0
        bmi.s   .not
        addq.l  #4,a0
        move.l  (a0)+,a1
        jsr     (a1)
        bra.s   .next
.none   sf      late_on
.not    move.l  a0,late_first
        movem.l (a7)+,d1-d7/a1-a6
.rts    movem.l (a7)+,d0/a0
        rts

; ---- what they do ---------------------------------------------------------------------------
; Each takes what it needs from a0 on and leaves a0 behind it; all other registers are free.

; Pixels: address, how many lines downwards have the same, less one, how many pixels, less one, they, ...; 0
late_rows:
        move.w  #T16,d2
        move.w  #-LINE16,d3
.next   move.l  (a0)+,d0
        beq.s   .end
        move.l  d0,a2
        movem.w (a0)+,d4-d5
        move.l  a0,a3
.line   move.l  a3,a0
        move.l  a2,a1
        move.w  d5,d0
.px     move.w  (a0)+,d1
        cmp.w   d2,d1
        beq.s   .skip
        move.w  d1,(a1)+
        dbra    d0,.px
        add.w   d3,a2
        dbra    d4,.line
        bra.s   .next
.skip   addq.l  #2,a1
        dbra    d0,.px
        add.w   d3,a2
        dbra    d4,.line
        bra.s   .next
.end    rts
; One colour: 0, it; address, how many less one, ...; 0
late_area:
        move.l  (a0)+,d2
.next   move.l  (a0)+,d0
        beq.s   .end
        move.l  d0,a1
        move.w  (a0)+,d0
.px     move.w  d2,(a1)+
        dbra    d0,.px
        bra.s   .next
.end    rts
; To the VGA's memory: whose rows they are; address, how many times four less one, address there, ...; 0
late_save:
        move.l  (a0)+,point_kept
        subq.b  #1,point_late
        move.l  p16_index,a3
        moveq   #0,d1
.row    move.l  (a0)+,d0
        beq.s   .end
        move.l  d0,a1
        move.w  (a0)+,d2
        moveq   #0,d6
        move.w  (a0)+,d6
        move.l  v_vram,a4
        lea     (a4,d6.l*4),a4
        moveq   #1,d7
        add.w   d2,d7
.four   rept    4
        move.w  (a1)+,d1
        move.b  (a3,d1.l),(a4)+
        endr
        dbra    d2,.four
        move.l  a0,-(a7)
        bsr     markrange
        move.l  (a7)+,a0
        bra.s   .row
.end    rts
; A view appears: where the page before has the line under it, or 0; that place here; the page
late_shown:
        move.l  (a0)+,d0
        move.l  (a0)+,a1
        move.l  (a0)+,a3
        move.l  a0,-(a7)
        tst.l   d0
        beq.s   .first
        move.l  d0,a0
        moveq   #V16W/16-1,d0
.frame  movem.l (a0)+,d1-d7/a2          ; the view's line 0 was drawn there, but it belongs to the frame
        movem.l d1-d7/a2,(a1)
        lea     32(a1),a1
        dbra    d0,.frame
.first  subq.b  #1,late_view
        move.l  v16_flip,d1
        beq.s   .done
        move.l  a3,d0
        move.l  d1,a0
        jsr     (a0)
.done   move.l  (a7)+,a0
        rts
; The next faces go to another page
late_page:
        move.l  (a0)+,faces_base
        rts

; ---- the pointer ----------------------------------------------------------------------------
; It goes: what it hid comes back, as 0x1E76B does it.  By the program or by the vertical blank.  Changes nothing
p16_unpoint:
        sf      point_state
        tst.b   late_view               ; what it hid is still to be kept.  The vertical blank does not come
        beq.s   .kept                   ; here with this
        bsr     p16_sync
.kept   movem.l d0/d6-d7/a0-a3,-(a7)
        move.l  point_shown,a3
        cmp.l   point_kept,a3
        bne.s   .out                    ; the next view is nearly there, without it
        move.w  (a3)+,d0
        bra.s   .in
.row    moveq   #0,d6
        move.w  (a3)+,d6
        moveq   #0,d7
        move.w  (a3)+,d7
        jsr     v_claim
        move.l  v_vram,a1
        moveq   #0,d6
        move.w  (a3)+,d6
        lea     (a1,d6.l*4),a2
        move.w  -6(a3),d6
        lea     (a1,d6.l*4),a1
        move.w  d7,-(a7)
        subq.w  #1,d7
.long   move.l  (a2)+,(a1)+
        dbra    d7,.long
        moveq   #0,d7
        move.w  (a7)+,d7
        bsr     markrange
.in     dbra    d0,.row
.out    movem.l (a7)+,d0/d6-d7/a0-a3
        rts

        ifd     FALCON
; DOS: 0x1E76B, which takes the pointer away if [0x26E] says that it is there, and returns that
x_1e76b:
        cmp.b   #1,point_state(pc)
        bne.s   .not
        tst.b   $7fff-$26e(a4)
        beq.s   .not
        lea     point_what(pc),a0
        lea     point_was(pc),a1
        moveq   #7-1,d7
.note   move.w  (a0)+,d6
        move.w  (a4,d6.w),(a1)+
        dbra    d7,.note
        move.l  vbls,point_since
        move.b  #2,point_state
        move.w  #$101,(a6)+             ; the page it would write to: 0x7F44
        move.w  #$7618,g_ds
        jsr     f07f44
        subq.l  #2,a6
        move.b  $7fff-$26e(a4),d0
        addq.l  #4,a7
        rts
.not    tst.b   point_late              ; what it hid is still to be kept
        bne     p16_sync
        rts
; DOS: 0x1F367, which keeps what is under it and draws it
x_1f367:
        cmp.b   #2,point_state(pc)
        beq.s   .away
        rts
.away   lea     point_what(pc),a0
        lea     point_was(pc),a1
        moveq   #7-1,d7
.same   move.w  (a0)+,d6
        move.w  (a4,d6.w),d6
        cmp.w   (a1)+,d6
        dbne    d7,.same
        bne     p16_unpoint
        move.w  sr,-(a7)
        or.w    #$700,sr                ; the vertical blank may have been quicker
        cmp.b   #2,point_state
        bne.s   .gone
        move.b  #1,point_state
        move.w  (a7)+,sr
        move.b  #1,$7fff-$26e(a4)
        clr.w   (a6)+
        move.w  #$7618,g_ds
        move.w  #$473c,g_es
        jsr     f07f44
        subq.l  #2,a6
        addq.l  #4,a7
        rts
.gone   move.w  (a7)+,sr
        rts
; from the vertical blank: it stays away.  Changes d0
point_look:
        cmp.b   #2,point_state
        bne.s   .rts
        tst.b   late_view
        bne.s   .rts
        move.l  vbls,d0
        sub.l   point_since,d0
        cmp.l   #AWAY,d0
        bcs.s   .rts
        bra     p16_unpoint
.rts    rts
; what the pointer's picture and place depend on, in DGROUP
point_what: dc.w $7ffe-$268,$7ffe-$26a,$7ffe-$238a,$7ffe-$2300,$7ffe-$2302,$7ffe-$2384,$7ffe-$238e
        else
x_1e76b:
        tst.b   point_late
        bne     p16_sync
x_1f367:
        rts
        endc

        cnop    0,4
late_list:
        ifd     FALCON
        dc.l    0                       ; rt/falcon/vga16.s
late_end: dc.l  0
        else
        dc.l    late_own
late_end: dc.l  late_own+LATE
        endc
late_first: dc.l 0                      ; the first that is still to come,
late_next: dc.l 0                       ; and behind the last
point_since: dc.l 0
point_shown: dc.l point_rows            ; the view on its page: the pointer in it,
point_new: dc.l point_rows+PT_SIZE      ; in the one that is drawn,
point_kept: dc.l 0                      ; and whose rows the VGA's memory has
point_rows: ds.b 2*PT_SIZE
point_was: ds.w 7
late_on: dc.b   0                       ; there is something in the list
late_view: dc.b 0                       ; views that are drawn and not there yet,
late_most: dc.b 1                       ; and how many there may be when the next one is begun: vga16.s
point_state: dc.b 0                     ; 1 the pointer is in the view, drawn with it, and nobody has had a look; 2 it should be gone
point_saved: dc.b 0                     ; the view that is drawn has it
point_late: dc.b 0                      ; what it hides is still to be kept
        cnop    0,4
        ifnd    FALCON
late_own: ds.b  LATE
        endc
