; The recorder of a test build (-DTAP_ON): what the program does goes to
; TAP.LOG as work/dostap/uwtap.s records the original in DOS, and
; work/opening_check.mjs compares both with the JavaScript reference.
; Target artefact: nothing of this is in the program that is played.
;
; Records are those of work/dos_tap.py with big-endian numbers and "TF" at the
; front.  A picture is what the Falcon shows: 768 bytes of colours, back from
; the display's registers, and the 64000 bytes at its base address.
; The game's clock stands while a record is made.
;
;   TAP_LAST, TAP_COUNT   the program ends at that call of that function
;   TAP_PACE              no pictures, and the clock goes on
;   TAP_INPUT             keys and mouse at the ticks that input.i lists

TAP_BUFFER      equ     32768

tap_open:
        clr.w   -(sp)
        pea     tap_name
        GEMDOS  $3c,8                   ; Fcreate
        move.w  d0,tap_file
        rts

tap_close:
        bsr.s   tap_write
        move.w  tap_file,-(sp)
        GEMDOS  $3e,4
        clr.w   -(sp)
        pea     tap_end
        GEMDOS  $3c,8
        move.w  d0,-(sp)
        GEMDOS  $3e,4
        rts

tap_write:
        pea     tap_buffer
        move.l  tap_used,-(sp)
        move.w  tap_file,-(sp)
        GEMDOS  $40,12
        clr.l   tap_used
        rts

; tap_id, tap_args: the call.  Changes nothing.
tap:
        movem.l d0-d7/a0-a6,-(sp)
        move.l  spent,-(sp)
        move.l  ticks,d7
        move.w  tap_id,d6
        cmp.w   #9,d6
        bne.s   .draws
        tst.b   tap_drawn               ; a poll counts when something was drawn
        beq     .none
        sf      tap_drawn
.draws  move.l  #$1713c1a0,d0           ; functions that draw
        cmp.w   #32,d6
        bhs.s   .known
        btst    d6,d0
        beq.s   .known
        st      tap_drawn
.known  moveq   #0,d5                   ; bytes with it
        cmp.w   #4,d6
        bne.s   .poll
        move.w  #768,d5
.poll   ifnd    TAP_PACE
        cmp.w   #9,d6
        bne.s   .write
        move.l  #768+SHOWN,d5
        endc
.write  move.l  tap_used,d0
        cmp.l   #TAP_BUFFER-1024,d0
        blt.s   .fits
        bsr     tap_write
        moveq   #0,d0
.fits   lea     tap_buffer,a0
        add.l   d0,a0
        move.w  #"TF",(a0)+
        move.b  d6,(a0)+
        clr.b   (a0)+
        move.l  d7,(a0)+
        moveq   #2,d0
.clear  clr.l   (a0)+
        dbra    d0,.clear
        lea     tap_args,a1
        moveq   #3,d0
.args   move.l  (a1)+,(a0)+
        dbra    d0,.args
        clr.l   (a0)+
        move.l  d5,(a0)+
        move.l  tap_seq,(a0)+
        addq.l  #1,tap_seq
        cmp.w   #4,d6
        bne.s   .colours
        lea     pal,a1
        move.w  #768/4-1,d0
.pal    move.l  (a1)+,(a0)+
        dbra    d0,.pal
.colours
        ifnd    TAP_PACE
        cmp.w   #9,d6
        bne.s   .used
        bsr     tap_shown
        lea     PALETTE.w,a1
        move.w  #255,d0
.entry  move.l  (a1)+,d1
        move.b  d1,d2
        lsr.b   #2,d2                   ; blue
        swap    d1
        lsr.w   #2,d1
        move.b  d1,d3
        and.b   #63,d3                  ; green
        lsr.w   #8,d1
        move.b  d1,(a0)+
        move.b  d3,(a0)+
        move.b  d2,(a0)+
        dbra    d0,.entry
        endc
.used   lea     tap_buffer,a1
        sub.l   a1,a0
        move.l  a0,tap_used
        ifnd    TAP_PACE
        cmp.w   #9,d6
        bne.s   .last
        bsr     tap_write
        moveq   #0,d0                   ; the display's own base address
        move.b  $ffff8201.w,d0
        lsl.l   #8,d0
        move.b  $ffff8203.w,d0
        lsl.l   #8,d0
        move.b  $ffff820d.w,d0
        move.l  d0,-(sp)
        move.l  #SHOWN,-(sp)
        move.w  tap_file,-(sp)
        GEMDOS  $40,12
        endc
.last   cmp.w   #TAP_LAST,d6
        bne.s   .clock
        addq.w  #1,tap_calls
        cmp.w   #TAP_COUNT,tap_calls
        beq     quit
.clock  ifnd    TAP_PACE
        move.l  d7,ticks
        endc
.none   move.l  (sp)+,spent
        movem.l (sp)+,d0-d7/a0-a6
        rts

; What the game reads from the mouse: d0 and d1, its way, if it moved; and d1,
; its buttons, if they changed.
tap_mouse:
        move.w  d0,d2
        or.w    d1,d2
        beq.s   .none
        TAP     31,d0,d1,tap_pressed
.none   rts
tap_buttons:
        cmp.b   tap_keys,d1
        beq.s   .none
        move.b  d1,tap_keys
        moveq   #0,d2
        lsr.b   #1,d1                   ; the PC's order
        bcc.s   .left
        moveq   #2,d2
.left   lsr.b   #1,d1
        bcc.s   .note
        addq.w  #1,d2
.note   move.w  d2,tap_pressed
        TAP     30,d2
        move.b  tap_keys,d1
.none   rts

        ifd     TAP_INPUT
; Called by the clock: what the keyboard's processor would have sent.
tap_input:
        movem.l d0-d1/a0-a1,-(sp)
        move.l  tap_next,a0
        move.l  ticks,d0
        cmp.l   (a0)+,d0
        blo.s   .none
        tst.w   (a0)+
        bne.s   .mouse
        move.w  (a0),d0
        lea     ring,a1
        move.w  ring_in,d1
        move.b  d0,(a1,d1.w)
        addq.b  #1,d1
        bset    #7,d0
        move.b  d0,(a1,d1.w)
        addq.b  #1,d1
        move.w  d1,ring_in
        bra.s   .next
.mouse  move.w  (a0),d0
        add.w   d0,mouse_x
        move.w  2(a0),d0
        add.w   d0,mouse_y
        move.w  4(a0),d0
        lsr.w   #1,d0
        bcc.s   .keys
        bset    #1,d0
.keys   move.b  d0,mouse_keys
.next   addq.l  #6,a0
        move.l  a0,tap_next
.none   movem.l (sp)+,d0-d1/a0-a1
        rts
        endc

; Wait until the display shows what was drawn last.
tap_shown:
        move.l  a0,-(sp)
.more   bsr     update
        moveq   #2,d1
.wait   move.w  vbls,d0
.vbl    cmp.w   vbls,d0
        beq.s   .vbl
        dbra    d1,.wait
        tst.b   view_new
        bne.s   .more
        move.l  (sp)+,a0
        rts

        data
tap_name        dc.b    "TAP.LOG",0
tap_end         dc.b    "TAP.END",0
        even
        ifd     TAP_INPUT
tap_next        dc.l    tap_script
tap_script      include "input.i"
        endc

        bss
tap_file        ds.w    1
tap_id          ds.w    1
tap_calls       ds.w    1
tap_pressed     ds.w    1
tap_seq         ds.l    1
tap_used        ds.l    1
tap_args        ds.w    8
tap_drawn       ds.b    1
tap_keys        ds.b    1
                even
tap_buffer      ds.b    TAP_BUFFER
        text
