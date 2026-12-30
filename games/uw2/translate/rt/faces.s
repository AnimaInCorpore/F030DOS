; Textured faces of the 3D view on the DSP: the 68030's side of rt/falcon/faces.asm, which has the
; messages and what comes back.  The DSP gets the corners as the engine has them and does the rest.
; Its pixels are taken to the page whenever a packet is there: by the program as it goes, and
; from the timer's interrupt; whatever else is drawn to the page waits for the faces before it.
; faces_on: 0 the 68030 draws them (view16.s), as it does with those that do not fit in here.
; Target: MC68030, a DSP56001 behind the Falcon's host port.  No DOS counterpart.

DSPISR  equ     $ffffa202               ; bit 0 a word for us, 1 room for one, 3 HF2, 4 HF3
DSPDATA equ     $ffffa204
MD_FACE equ     $010000                 ; rt/falcon/faces.asm: M_..., R_..., SCREEN
MD_TEXELS equ   $040000
MD_POKE equ     $080000
MR_POKE equ     $200                    ; R_POKE, R_CYCLE: entries of its list that are no faces
MR_CYCLE equ    $400
MR_DARK equ     $800
MD_YPAGE equ    $400000
DPAGE   equ     $3000
DSHADES equ     $2000
DTURNS  equ     $2520
MOSTTURNS equ   700                     ; places of cycling colours: more go the long way
DSCREEN equ     $0868
QUEUED  equ     14                      ; faces under way at most
SLOTS   equ     8                       ; for textures of 64 texels a side, or for two that are 32 wide
SLIPTIME equ    3000                    ; faces: so many lost words, each within SLIPTIME of the one before,
MOSTSLIPS equ   8                       ; are no accident
UTAB    equ     $0840
DBASE   equ     $4000                   ; C_BASE

; a texture the game has used
TEXTURES equ    24                      ; as many are remembered
        rsreset
TX_TEX  rs.l    1                       ; its address, log2 of width and height
TX_LG   rs.l    1
TX_SUM  rs.l    1                       ; a number for what is there
TX_VIEW rs.l    1                       ; the view that used it last
TX_USED rs.w    1                       ; how many of that view's faces have it
TX_LEFT rs.w    1                       ; and how many more, if it is like the one before
TX_NTH  rs.w    1                       ; which one of the view's textures it was
TX_SLOT rs.w    1                       ; twice the slot, + 1 for the one at the right, or -1
TX_BASE rs.l    1                       ; what the engine's record says: its segment's base,
TX_SIZES rs.l   1                       ; its width, and (height - 1) * width
TX_UTAB rs.l    1                       ; R_UTAB, R_MULT, R_MASKS
TX_MULT rs.l    1
TX_MASKS rs.l   1
TX_DARK rs.w    1                       ; R_DARK, if all of it is black where it is darkest,
TX_KNOWN rs.w   1                       ; as was found with this number of faces_glow
TX_SIZE rs.w    0

; \1 = a long for the DSP, a0 = DSPISR, a1 = DSPDATA
TELL    macro
.w\@:   btst    #1,(a0)
        beq.s   .w\@
        move.l  \1,(a1)
        endm

; in p16_pump: \1 = a word from the DSP, when it is there.  a1 = DSPDATA + 2
ASK     macro
.w\@:   btst    #0,-4(a1)
        bne.s   .t\@
        subq.l  #1,d3
        bne.s   .w\@
        bra     .last                   ; p16_sync gives up
.t\@:   move.w  (a1),\1
        endm

; Until the DSP has drawn all faces, and what comes over them (rt/late.s) is there, too.  Changes nothing
p16_sync:
        move.l  d6,-(a7)
        move.w  faces_sent,d6
        cmp.w   faces_back,d6
        beq.s   .done
        move.l  d7,-(a7)
        move.l  #2000000,d7             ; seconds
.wait   bsr.s   p16_pump
        cmp.w   faces_back,d6
        beq.s   .there
        subq.l  #1,d7
        bne.s   .wait
        sf      faces_on                ; it does not answer: from now on without it
        move.w  faces_sent,faces_back
.there  move.l  (a7)+,d7
.done   move.l  (a7)+,d6
        bra     late_try

; Until no more than late_most views are on their way.  Changes nothing
p16_older:
        move.l  d7,-(a7)
        move.l  #2000000,d7
.wait   bsr.s   p16_pump
        cmp.b   #2,late_view
        bcs.s   .there
        bhi.s   .more
        cmp.b   #2,late_most
        beq.s   .there
.more
        subq.l  #1,d7
        bne.s   .wait
        bsr.s   p16_sync
.there  move.l  (a7)+,d7
        rts

; A packet, if the DSP has one ready, goes to the page.  Changes nothing
p16_pump:
        bset    #0,faces_lock           ; the interrupt leaves alone what the program is at
        bne.s   .rts
        move.l  d0,-(a7)
        btst    #3,DSPISR.w
        sne     d0
        cmp.b   faces_hf2,d0
        bne.s   .take
        move.l  (a7)+,d0
        sf      faces_lock
.rts    rts
.take   not.b   faces_hf2
        movem.l d1-d4/a0-a3,-(a7)
        lea     DSPDATA+2.w,a1
        move.l  faces_base,a2
        tst.b   faces_careful
        bne     .careful
        lea     .cols(pc),a3
        move.l  #LINE16,d3
        moveq   #0,d4
        cnop    0,16                    ; from here to .black it stays in the 68030's cache
.next   move.w  (a1),d0
        moveq   #0,d2
        move.w  (a1),d1
        sub.w   #DBASE,d0
        move.w  (a1),d2
        cmp.w   #.last-.cols,d0
        bhi     .slip
        lea     (a2,d2.l*2),a0
        cmp.w   #13,d1                  ; 208 pixels to the right
        bhi     .slip
        jmp     (a3,d0.w)
.cols   rept    32                      ; not faster than so: the DSP's answer to a word can take 40 of its clocks,
        move.w  (a1),(a0)               ; when long instructions and the sound's interrupt come together.  With
        adda.w  d3,a0                   ; ten or eleven of ours for a word some were read twice; ADDA.W takes two
        endr                            ; more than ADDA.L
        dbra    d1,.cols
        bra.w   .next
.rows   rept    16
        move.w  (a1),(a0)+
        nop                             ; for the same reason
        endr
.go     dbra    d1,.rows
        bra.w   .next
; the same in black, for which the DSP sends nothing more
.black  rept    32
        move.w  d4,(a0)
        add.l   d3,a0
        endr
        dbra    d1,.black
        bra.w   .next
.black2 rept    16
        move.w  d4,(a0)+
        move.w  d4,d4
        endr
        dbra    d1,.black2
        bra.w   .next
.done   bra.s   .face                   ; C_DONE
.last   movem.l (a7)+,d1-d4/a0-a3       ; C_END
        move.l  (a7)+,d0
        sf      faces_lock
        rts
.face   addq.w  #1,faces_back
        tst.b   late_on                 ; something else before the next one: rt/late.s
        beq.w   .next
        bsr     late_due
        move.l  faces_base,a2
        bra.w   .next
; The DSP was late with a word, so one was read twice and this is not a header.  Nothing is lost but
; pixels of this packet: its end is still to come, and those of faces.  Without the pauses above it happened with each twelfth
; face in Hatari, with them once in many minutes
.slip   addq.w  #1,faces_slips
        st      faces_torn              ; the view once more: x_1e272
        move.w  faces_sent,d3
        sub.w   faces_slipped,d3
        move.w  faces_sent,faces_slipped
        cmp.w   #SLIPTIME,d3
        bcs.s   .again
        clr.w   faces_near
.again  addq.w  #1,faces_near
        cmp.w   #MOSTSLIPS,faces_near
        bcs.s   .rare
        st      faces_careful           ; this machine needs a test for each word
.rare
        move.l  #200000,d3              ; a part of a second
.look   tst.w   d1
        bne.s   .on
        tst.w   d2
        bne.s   .on
        cmp.w   #.last-.cols,d0
        beq.s   .last
        cmp.w   #.done-.cols,d0
        bne.s   .on
        addq.w  #1,faces_back
.on     move.w  d1,d0
        sub.w   #DBASE,d0
        move.w  d2,d1
.late   btst    #0,-4(a1)
        bne.s   .word
        subq.l  #1,d3
        bne.s   .late
        bra     .last                   ; p16_sync gives up
.word   move.w  (a1),d2
        bra.s   .look
; The same with a test for each word.  d3 = how long it waits at most, in all of a packet
.careful move.l #500000,d3
.ask    ASK     d0
        ASK     d1
        moveq   #0,d2
        ASK     d2
        lea     (a2,d2.l*2),a0
        sub.w   #DBASE,d0
        cmp.w   #.done-.cols,d0
        beq     .back
        bhi     .last
        moveq   #0,d4
        cmp.w   #.black-.cols,d0
        bcs.s   .light
        sub.w   #.black-.cols,d0
        moveq   #1,d4
.light  neg.w   d0
        add.w   #32*4,d0
        bmi.s   .right
        lsr.w   #2,d0
        lsl.w   #5,d1
        add.w   d1,d0
        bra.s   .up
.upward tst.w   d4
        bne.s   .dark
        ASK     (a0)
        lea     LINE16(a0),a0
.up     dbra    d0,.upward
        bra     .ask
.dark   clr.w   (a0)
        lea     LINE16(a0),a0
        dbra    d0,.dark
        bra     .ask
.right  add.w   #.black-.cols-8-32*4,d0
        lsr.w   #2,d0
        lsl.w   #4,d1
        add.w   d1,d0
        bra.s   .to
.along  tst.w   d4
        bne.s   .dark2
        ASK     (a0)+
.to     dbra    d0,.along
        bra     .ask
.dark2  clr.w   (a0)+
        dbra    d0,.dark2
        bra     .ask
.back   addq.w  #1,faces_back
        tst.b   late_on
        beq     .ask
        bsr     late_due
        move.l  faces_base,a2
        bra     .ask
        ifne    (.go-.cols)-(136+64)
        fail
        endc
        ifne    (.black-.cols)-208      ; C_BLACK
        fail
        endc
        ifne    (.done-.cols)-416       ; C_DONE
        fail
        endc

; d7 + 1 longs from a2 on go to the DSP.  Changes d7/a0-a2
p16_tell:
        lea     DSPISR.w,a0
        lea     DSPDATA.w,a1
        st      faces_busy              ; the sound's messages wait
.next   TELL    (a2)+
        dbra    d7,.next
; the end of a message
p16_told:
        sf      faces_busy
        tst.b   faces_late
        bne.s   .sound
        rts
.sound  sf      faces_late
        move.l  faces_sound,a0
        jmp     (a0)

; A face as the engine has it: si (d4) = its corners of 12 bytes, cx (d2) = how many, bx (d1) = the
; texture's record, a2 = the engine's data.  Carry: the DSP cannot.  Changes d0 d2 d3 d6 d7 a0 a1 a3 a4
p16_face:
        cmp.w   #8,d2
        bhi     .no
        cmp.w   #3,d2
        bcs     .no
; its texture
        move.w  #$7ffe,d7
        sub.w   d1,d7
        lea     (a2,d7.w),a0
        moveq   #0,d6
        move.w  -4(a0),d6
        move.w  (a0),d0
        swap    d0
        move.w  -6(a0),d0
        move.w  d6,p16_state+S_SEG
        cmp.w   #$e000,d6               ; not from the expanded memory: p16_slot has to look at it
        scs     d3
        SEGA    a1                      ; may change d6 d7 and a0
        tst.b   d3
        bne     .slow
        move.l  a1,d7
        bfextu  d7{17:5},d7
        lea     faces_quick,a4
        move.l  (a4,d7.w*4),a3
        cmp.l   TX_BASE(a3),a1
        bne     .slow
        cmp.l   TX_SIZES(a3),d0
        bne     .slow
        move.l  faces_view(pc),d3
        cmp.l   TX_VIEW(a3),d3
        bne     .slow
        tst.w   TX_SLOT(a3)
        bmi     .slow
        addq.w  #1,TX_USED(a3)
        subq.w  #1,TX_LEFT(a3)
; what holds for all faces
.have   tst.w   $7ffe-$2688(a2)         ; as dark as it is far, or as the texture is
        beq     .bare
        move.l  G-(GFXD+$64e+1),d7
        cmp.l   faces_light(pc),d7
        bne     .light
        move.w  G-(GFXD+$650+1),d7
.lit    cmp.w   faces_light+4(pc),d7
        bne     .light
        cmp.l   faces_seen(pc),d3
        bne     .screen
.ready  move.w  faces_sent(pc),d7       ; room in its list?
        sub.w   faces_back(pc),d7
        cmp.w   #QUEUED,d7
        bcc     .full
.room   lea     DSPISR.w,a0
        lea     DSPDATA.w,a1
        st      faces_busy              ; the sound's messages wait
        move.w  #$7ffe,d7
        sub.w   d4,d7
        lea     (a2,d7.w),a4
        move.l  #MD_FACE+4,d7
        add.w   d2,d7
        add.w   d2,d7
        add.w   d2,d7
        TELL    d7
        moveq   #0,d7
        move.w  d2,d7
        move.w  $7ffe-$c788(a2),d6
        cmp.w   $7ffe-$c800(a2),d6
        bne.s   .lines
        add.w   #$100,d7
.lines  or.w    TX_DARK(a3),d7
        TELL    d7
        TELL    TX_UTAB(a3)
        TELL    TX_MULT(a3)
        TELL    TX_MASKS(a3)
        move.w  TX_LG(a3),d3
        subq.w  #1,d2
.corner move.w  (a4),d7
        lsl.l   #8,d7
        move.b  -8(a4),d7
        TELL    d7
        move.w  -10(a4),d6
        lsr.w   d3,d6
        move.w  -2(a4),d7
        lsl.l   #8,d7
        move.b  d6,d7
        TELL    d7
        move.w  -4(a4),d7
        lsl.l   #8,d7
        lsr.w   #8,d6
        move.b  d6,d7
        TELL    d7
        lea     -12(a4),a4
        dbra    d2,.corner
        bsr     p16_told
        addq.w  #1,faces_sent
        move.w  TX_SLOT(a3),d7
        and.w   #$fffe,d7
        lea     faces_last,a0
        move.w  faces_sent(pc),(a0,d7.w)
        bsr     p16_pump
        moveq   #0,d7                   ; no carry
        rts
.full   move.l  #100000,d6
.wait   bsr     p16_pump
        move.w  faces_sent(pc),d7
        sub.w   faces_back(pc),d7
        cmp.w   #QUEUED,d7
        bcs     .room
        subq.l  #1,d6
        bne.s   .wait
        bra     .stuck
.bare   moveq   #0,d7
        cmp.l   faces_light(pc),d7
        beq     .lit
.light
.screen bsr     faces_all_know
        move.l  d3,faces_seen
        bra     .ready
.slow   lea     p16_state,a6
        movem.l d1-d2/d4/a2/a5,-(a7)
        bsr     p16_texture
        movem.l (a7)+,d1-d2/d4/a2/a5
        bcs     .no
        move.l  faces_view(pc),d3
        bra     .have
.stuck
.no     bsr     p16_sync
        move.w  #1,ccr
        rts

; The light and the view's size, if they are not what the DSP has.  Changes d0 d6 d7 a0 a1
faces_all_know:
        lea     faces_light,a1
        moveq   #0,d6
        moveq   #0,d0
        tst.w   $7ffe-$2688(a2)
        beq.s   .bare
        move.l  G-(GFXD+$64e+1),d0
.bare   cmp.l   (a1),d0
        sne     d6
        move.l  d0,(a1)+
        moveq   #0,d0
        tst.w   $7ffe-$2688(a2)
        beq.s   .bare2
        move.w  G-(GFXD+$650+1),d0
.bare2  cmp.w   (a1),d0
        beq.s   .same
        moveq   #1,d6
.same   move.w  d0,(a1)+
        move.l  $7ffe-$2472(a2),d0      ; half its width and height
        cmp.l   (a1),d0
        beq.s   .same2
        moveq   #1,d6
.same2  move.l  d0,(a1)+
        move.l  $7ffe-$2476(a2),d0      ; its middle
        cmp.l   (a1),d0
        beq.s   .same3
        moveq   #1,d6
.same3  move.l  d0,(a1)+
        tst.b   d6
        bne.s   .tell
        rts
.tell   movem.l d2/d7/a2-a4,-(a7)
        lea     faces_words,a3
        move.l  a3,a2
        move.l  #MD_FACE+9,(a3)+        ; in the faces' list: those before it have the old one
        move.l  #MR_POKE+7,(a3)+
        move.l  #DSCREEN,(a3)+
        lea     faces_light+6,a4
        moveq   #14,d2
        move.w  (a4),d0                 ; [0x2472]: half the width
        bsr.s   .scaled
        move.w  2(a4),d0                ; [0x2470]
        bsr.s   .scaled
        move.w  6(a4),d0                ; [0x2474]
        bsr.s   .scaled
        move.w  4(a4),d0                ; [0x2476]
        bsr.s   .scaled
        moveq   #0,d0
        move.w  faces_light+2(pc),d0    ; [0x64C]
        lsl.l   #4,d0
        move.l  d0,(a3)+
        moveq   #15,d2
        move.w  faces_light+4(pc),d0    ; [0x650]
        bsr.s   .bright
        move.w  faces_light(pc),d0      ; [0x64E]
        bsr.s   .bright
        moveq   #10-1,d7
        bsr.s   p16_entry
        movem.l (a7)+,d2/d7/a2-a4
        rts
.bright cmp.w   #255,d0
        ble.s   .most
        move.w  #255,d0
.most   cmp.w   #-255,d0
        bge.s   .scaled
        move.w  #-255,d0
.scaled ext.l   d0
        lsl.l   d2,d0
        move.l  d0,(a3)+
        rts

; d7 + 1 longs from a2 on: a message for the DSP's list that is no face.  It counts as one.  Changes d6 d7 a0-a2
p16_entry:
        move.w  faces_sent,d6
        sub.w   faces_back,d6
        cmp.w   #QUEUED,d6
        bcs.s   .room
        bsr     p16_sync
.room   bsr     p16_tell
        addq.w  #1,faces_sent
        rts

; ---- textures -------------------------------------------------------------------------------
; The texture at base a1, with the sizes d0 (TX_SIZES): its record -> a3, ready in the DSP's memory.  Carry: the
; DSP has no room for one like that.  Changes d0-d7 a0-a5
p16_texture:
        move.l  a1,-(a7)
        move.l  d0,-(a7)
        moveq   #0,d1
        move.w  (a7),d1                 ; width
        beq     .no
        bfffo   d1{0:32},d7
        moveq   #31,d5
        sub.w   d7,d5
        move.w  d5,S_LG(a6)
        moveq   #0,d3
        move.w  d0,d3
        add.w   d1,d3
        bfffo   d3{0:32},d7
        neg.w   d7
        add.w   #31,d7
        sub.w   d5,d7
        move.w  d7,S_LG+2(a6)
        sub.l   d3,a1                   ; the last texel
        add.l   #$8000,a1
        move.l  a1,S_TEX(a6)
        cmp.w   #6,d5
        bhi     .no
        cmp.w   #2,d5                   ; narrower: p16_upload does not know them
        bcs     .no
        cmp.w   #6,d7
        bhi     .no
        bsr     p16_slot
        move.l  a0,a3
        move.w  faces_glows,d0
        cmp.w   TX_KNOWN(a3),d0
        beq.s   .known
        bsr     p16_dark
.known
        move.l  (a7)+,TX_SIZES(a3)
        move.l  (a7)+,a1
        move.l  a1,TX_BASE(a3)
        move.l  a1,d7
        bfextu  d7{17:5},d7
        lea     faces_quick,a4
        move.l  a3,(a4,d7.w*4)
        moveq   #1,d0                   ; what the DSP wants to know of it
        move.w  S_LG+2(a6),d1
        lsl.w   d1,d0
        subq.w  #1,d0
        lsl.w   #8,d0
        moveq   #1,d2
        move.w  S_LG(a6),d1
        lsl.w   d1,d2
        subq.w  #1,d2
        or.w    d2,d0
        ext.l   d0
        move.l  d0,TX_MASKS(a3)
        move.w  TX_SLOT(a3),d0
        move.w  d0,d1
        lsr.w   #1,d1
        lea     .slots(pc,d1.w*8),a0
        moveq   #0,d2                   ; which of the tables: all of it, or the left or right half?
        cmp.w   #6,S_LG(a6)
        beq.s   .whole
        moveq   #1,d2
        and.w   d0,d2
        addq.w  #1,d2
        lsl.w   #6,d2
.whole  add.l   (a0)+,d2
        move.l  d2,TX_UTAB(a3)
        move.l  (a0),TX_MULT(a3)
        moveq   #0,d0                   ; no carry
        rts
.no     addq.l  #8,a7
        move.w  #1,ccr
        rts
.slots  dc.l    UTAB+32,$ffff80,UTAB+32,$ff8000,UTAB+32,$800000
        dc.l    $800000+UTAB+32,$ffff80,$800000+UTAB+32,$ff8000,$800000+UTAB+32,$800000
        dc.l    UTAB+3*64+32,$ffff80,$800000+UTAB+6*64+32,$800000

; The texture S_TEX -> a0 its record, d0 its place in the DSP's memory: TX_SLOT.  If it has to make room, that one
; goes that most likely is not needed for the longest time: views are much like the ones before them.
; The game puts other textures where one was: once in a view a few of its texels are compared.  Those of paintings,
; tables and doors it unpacks to one place, each just before its face, so they are told apart by their texels, too.
; Changes d1-d3/d7/a0-a5
p16_slot:
        move.l  S_TEX(a6),d1
        cmp.w   #$e000,S_SEG(a6)
        bcc.s   .one
        move.l  d1,a1
        move.l  S_LG(a6),d2
        bsr     .texels
        move.l  d3,a4                   ; its number
.one    move.l  S_LG(a6),d2
        move.l  faces_view(pc),d3
        lea     faces_textures,a0
        move.l  a0,a5                   ; the one used least lately
        moveq   #TEXTURES-1,d7
.find   cmp.l   (a0),d1
        bne.s   .not
        cmp.l   TX_LG(a0),d2
        bne.s   .not
        cmp.w   #$e000,S_SEG(a6)
        bcc.s   .this
        cmp.l   TX_SUM(a0),a4
        beq.s   .this
.not    move.l  TX_VIEW(a0),d0
        cmp.l   TX_VIEW(a5),d0
        bcc.s   .newer
        move.l  a0,a5
.newer  lea     TX_SIZE(a0),a0
        dbra    d7,.find
        move.l  a5,a0                   ; takes its place
        bsr     .leaves
        move.l  d1,(a0)
        move.l  d2,TX_LG(a0)
        clr.l   TX_VIEW(a0)
        clr.l   TX_BASE(a0)
        clr.w   TX_KNOWN(a0)
.this   cmp.l   TX_VIEW(a0),d3
        beq.s   .again
; for the first time in this view
        move.l  TX_VIEW(a0),d0
        addq.l  #1,d0
        cmp.l   d0,d3
        beq.s   .seen
        clr.w   TX_USED(a0)
.seen   move.w  TX_USED(a0),TX_LEFT(a0)
        clr.w   TX_USED(a0)
        move.l  d3,TX_VIEW(a0)
        move.w  faces_nth(pc),TX_NTH(a0)
        addq.w  #1,faces_nth
        bsr     .sum
        cmp.l   TX_SUM(a0),d3
        beq.s   .again
        move.l  d3,TX_SUM(a0)
        clr.w   TX_KNOWN(a0)
        move.w  TX_SLOT(a0),d0
        bpl     .new                    ; it has changed
.again  addq.w  #1,TX_USED(a0)
        subq.w  #1,TX_LEFT(a0)
        move.w  TX_SLOT(a0),d0
        bmi.s   .which
        rts
; which slot, or which half of one: d1 the best yet, d3 its number, the less the better
.which  lea     faces_owner,a5
        moveq   #0,d0
        move.l  #$7fffffff,d3
        cmp.w   #6,TX_LG(a0)
        bne.s   .half
.wide   move.l  (a5,d0.w*4),a1
        bsr     .need
        move.l  d7,a4
        move.l  4(a5,d0.w*4),a1
        bsr     .need
        cmp.l   a4,d7
        bge.s   .more
        move.l  a4,d7
.more   cmp.l   d3,d7
        bge.s   .worse
        move.l  d7,d3
        move.w  d0,d1
.worse  addq.w  #2,d0
        cmp.w   #2*SLOTS,d0
        bne.s   .wide
        bsr     .empty
        addq.w  #1,d1
        bsr     .empty
        move.l  a0,(a5,d1.w*4)
        subq.w  #1,d1
        bra.s   .take
.half   move.l  (a5,d0.w*4),a1
        bsr     .need
        cmp.l   #$80000000,d7
        bne.s   .full
        eor.w   #1,d0                   ; empty: rather beside another
        tst.l   (a5,d0.w*4)
        bne.s   .beside
        addq.l  #1,d7
.beside eor.w   #1,d0
.full   moveq   #1,d2
        eor.w   d0,d2
        move.l  (a5,d2.w*4),d2
        beq.s   .free
        move.l  d2,a1
        move.l  (a1),d2                 ; beside one that comes from the same place each would drive out the other:
        cmp.l   (a0),d2                 ; p16_upload reads both
        bne.s   .free
        move.l  #$7ffffffe,d7
.free   cmp.l   d3,d7
        bge.s   .worse2
        move.l  d7,d3
        move.w  d0,d1
.worse2 addq.w  #1,d0
        cmp.w   #2*SLOTS,d0
        bne.s   .half
        bsr     .empty
.take   move.l  a0,(a5,d1.w*4)
        move.w  d1,d0
        move.w  d0,TX_SLOT(a0)
        bra.s   .load
.new    addq.w  #1,TX_USED(a0)
        subq.w  #1,TX_LEFT(a0)
.load   bsr     p16_upload
; the other half was read again, too: if the game has put something else there, that one has to come back
        moveq   #1,d7
        eor.w   d0,d7
        lea     faces_owner,a5
        move.l  (a5,d7.w*4),d7
        beq.s   .alone
        cmp.l   d7,a0
        beq.s   .alone
        move.l  a0,-(a7)
        move.l  d7,a0
        bsr     .sum
        cmp.l   TX_SUM(a0),d3
        beq.s   .same
        bsr.s   .leaves
.same   move.l  (a7)+,a0
.alone  rts
; whoever is in d1 goes
.empty  move.l  (a5,d1.w*4),d7
        beq.s   .gone
        move.l  a0,-(a7)
        move.l  d7,a0
        bsr.s   .leaves
        move.l  (a7)+,a0
.gone   rts
; the texture a0 has no slot any more.  Changes d7/a1
.leaves move.w  TX_SLOT(a0),d7
        bmi.s   .had
        lea     faces_owner,a1
        clr.l   (a1,d7.w*4)
        cmp.w   #6,TX_LG(a0)
        bne.s   .narrow
        clr.l   4(a1,d7.w*4)
.narrow move.w  #-1,TX_SLOT(a0)
.had    rts
; how much the texture a1 is needed yet -> d7: faces, and the less the later it came.  Changes d2
.need   move.l  a1,d7
        beq.s   .nobody
        moveq   #0,d7
        move.w  TX_USED(a1),d7
        move.l  faces_view(pc),d2
        sub.l   TX_VIEW(a1),d2
        beq.s   .now
        subq.l  #1,d2
        beq.s   .faces                  ; not yet in this view, but in the last one
        moveq   #-1,d7                  ; nobody has
        bra.s   .faces
.now    move.w  TX_LEFT(a1),d7
        bpl.s   .faces
        moveq   #0,d7
.faces  swap    d7
        move.w  TX_NTH(a1),d7
        not.w   d7
        rts
.nobody move.l  #$80000000,d7
        rts
; d3 = a number for what is where the texture a0 is: 28 longs of it.  Changes d2 d7 a1
.sum    move.l  (a0),a1
        move.l  TX_LG(a0),d2
; the same for the one at a1, with d2 = log2 of width and height
.texels move.l  d2,d3
        swap    d3
        add.w   d3,d2                   ; log2 of the size
        moveq   #1,d3
        lsl.l   d2,d3
        lsr.l   #5,d3
        cmp.w   #10,d2
        blt.s   .step
        addq.l  #4,d3                   ; not always the same column
.step   move.l  d3,d2
        moveq   #0,d3
        moveq   #28-1,d7
.add    add.l   (a1),d3
        rol.l   #5,d3
        add.l   d2,a1
        dbra    d7,.add
        rts

; Is all of the texture a3 black where it is darkest?  The DSP then sends such lines as one entry.
; Some colours glow in the dark.  Changes d0-d3/a0-a1
p16_dark:
        move.w  faces_glows,TX_KNOWN(a3)
        clr.w   TX_DARK(a3)
        move.w  TX_LG(a3),d2
        add.w   TX_LG+2(a3),d2
        moveq   #1,d1
        lsl.l   d2,d1
        lsr.l   #2,d1
        subq.w  #1,d1
        move.l  (a3),a1
        lea     faces_glow,a0
        moveq   #0,d0
        moveq   #0,d3
.four   rept    4
        move.b  (a1)+,d0
        or.b    (a0,d0.w),d3
        endr
        dbne    d1,.four
        bne.s   .rts
        move.w  #MR_DARK,TX_DARK(a3)
.rts    rts

; What belongs into the slot of place d0: 64 by 64 texels.  A message for each row, which has three texels
; in a word; it begins two texels early to end with the 64th.  Keeps d0 d4-d6 a0
p16_upload:
        movem.l d0/d4-d6/a0,-(a7)
        lea     faces_last,a0           ; faces under way that have what is there now?
        lsr.w   #1,d0
        move.w  (a0,d0.w*2),d6
        move.w  d6,d1
        sub.w   faces_back,d1
        subq.w  #1,d1
        cmp.w   #QUEUED,d1
        bcc.s   .old
        move.l  #100000,d4
.still  bsr     p16_pump
        move.w  d6,d1                   ; a packet may end more than one
        sub.w   faces_back,d1
        ble.s   .old
        subq.l  #1,d4
        bne.s   .still
        bsr     p16_sync                ; this knows what to do if there is no answer
.old    lea     DSPISR.w,a0
        lea     DSPDATA.w,a1
        lea     faces_owner,a5
        lea     (a5,d0.w*8),a5
        movem.l .bytes(pc,d0.w*8),d5-d6
        moveq   #0,d4                   ; the row, the other half first
.row    move.l  (a5),a3
        move.l  a3,d0
        beq.s   .narrow
        cmp.w   #6,TX_LG(a3)
        bne.s   .narrow
        bsr     .line                   ; as it is there
        bra.s   .go
.narrow move.l  4(a5),d1                ; two, 32 wide
        beq.s   .apart
        tst.l   d0
        beq.s   .apart
        move.l  d1,a4
        cmp.w   #5,TX_LG(a3)
        bne.s   .apart
        cmp.w   #5,TX_LG(a4)
        beq     .direct
.apart  lea     faces_words+4,a4
        bsr     .fill
        move.l  4(a5),a3
        bsr     .fill
        lea     faces_words+4,a2
.go     subq.l  #3,a2                   ; a long's first byte does not count
        st      faces_busy
        TELL    d5
        move.l  d6,d0
        add.w   d4,d0
        TELL    d0
        moveq   #22/2-1,d7
.word   btst    #1,(a0)
        beq.s   .word
        move.l  (a2),(a1)
        addq.l  #3,a2
.word2  btst    #1,(a0)
        beq.s   .word2
        move.l  (a2),(a1)
        addq.l  #3,a2
        dbra    d7,.word
.sent   sf      faces_busy
        tst.b   faces_late
        bne.s   .sound
.on     moveq   #3,d0
        and.w   d4,d0
        bne.s   .next
        bsr     p16_pump
.next   addq.w  #1,d4
        cmp.w   #64,d4
        bne     .row
        movem.l (a7)+,d0/d4-d6/a0
        rts
.sound  bsr     p16_told
        lea     DSPISR.w,a0
        lea     DSPDATA.w,a1
        bra.s   .on
; both from where they are: eleven words of the one, one that has a texel of it and two of the other, and ten
.direct bsr     .line
        move.l  a2,-(a7)
        move.l  a4,a3
        bsr     .line
        move.l  a2,a4
        move.l  (a7)+,a2
        moveq   #0,d1
        move.b  31(a2),d1
        swap    d1
        move.w  (a4)+,d1
        subq.l  #3,a2
        subq.l  #1,a4
        st      faces_busy
        TELL    d5
        move.l  d6,d0
        add.w   d4,d0
        TELL    d0
        moveq   #11-1,d7
.left   btst    #1,(a0)
        beq.s   .left
        move.l  (a2),(a1)
        addq.l  #3,a2
        dbra    d7,.left
        TELL    d1
        moveq   #10-1,d7
.right  btst    #1,(a0)
        beq.s   .right
        move.l  (a4),(a1)
        addq.l  #3,a4
        dbra    d7,.right
        bra     .sent
; 32 texels of the texture a3 to a4, as often as it fits.  Changes d0-d2/d7/a2
.fill   move.l  a3,d0
        beq.s   .nobody
        bsr.s   .line
        moveq   #1,d2
        lsl.w   d1,d2
        subq.w  #1,d2
        moveq   #0,d0
        moveq   #8-1,d7
.again  move.l  (a2,d0.w),(a4)+
        addq.w  #4,d0
        and.w   d2,d0
        dbra    d7,.again
        rts
.nobody lea     32(a4),a4
        rts
; row d4 of the texture a3 -> a2, and log2 of the width in d1.  Changes d0 d2
.line   moveq   #1,d2
        move.w  TX_LG+2(a3),d1
        lsl.l   d1,d2
        subq.l  #1,d2
        moveq   #32,d0
        eor.w   d4,d0
        and.w   d2,d0
        move.w  TX_LG(a3),d1
        lsl.l   d1,d0
        move.l  (a3),a2
        add.l   d0,a2
        rts
; message and address
.bytes  dc.l    MD_TEXELS,DPAGE+62*64,MD_TEXELS+1,DPAGE+62*64,MD_TEXELS+2,DPAGE+62*64
        dc.l    MD_TEXELS+MD_YPAGE,DPAGE+62*64,MD_TEXELS+MD_YPAGE+1,DPAGE+62*64,MD_TEXELS+MD_YPAGE+2,DPAGE+62*64
        dc.l    MD_TEXELS,DSHADES+62*64,MD_TEXELS+MD_YPAGE+2,$1000+62*64

; Once in every pass of the game's loop.  A view with pixels missing is drawn again, by the event that the game itself sets when
; something moves: bit 1 of [0x5D9C], in the mode in which it is played, [0x5D56] = 0.  DOS: 0x1E272
x_1e272:
        ifd     TEST
        jsr     test_loop
        endc
        ifd     FALCON
        tst.b   faces_torn
        beq.s   .rts
        sf      faces_torn
        tst.w   $7ffe-$5d56(a4)
        bne.s   .rts
        or.w    #2,$7ffe-$5d9c(a4)
.rts
        endc
        rts

; ---- a new view -----------------------------------------------------------------------------
; Before anything is drawn: the page, and the colours if they have changed.  Changes d0-d7/a0-a5
p16_faces:
        tst.b   faces_on
        bne.s   .on
        rts
.on     tst.b   faces_all
        beq.s   .alike
        bsr     p16_sync
.alike  lea     late_page,a1            ; behind the last view's faces
        moveq   #16,d7
        bsr     late_open
        move.l  v16_page(pc),d0
        sub.l   #(V16H-1)*640,d0
        move.l  d0,(a2)+
        bsr     late_close
        addq.l  #1,faces_view
        clr.w   faces_nth
        tst.b   faces_all
        bne.s   .all
        tst.b   faces_some
        bne.s   .some
        rts
.some   sf      faces_some
        tst.w   faces_turns
        beq     .tables
        lea     faces_words,a2          ; those that turn: the DSP knows where they are
        move.l  a2,a3
        lea     p16_colour,a1
        move.l  #MD_FACE+25,(a3)+       ; in the faces' list, too
        move.l  #MR_CYCLE,(a3)+
        moveq   #0,d0
        moveq   #3,d1
        moveq   #24-1,d7
.colour move.w  (a1,d1.w*2),d0
        move.l  d0,(a3)+
        addq.w  #1,d1
        cmp.w   #11,d1
        bne.s   .same
        move.w  #$e0,d1
.same   dbra    d7,.colour
        moveq   #26-1,d7
        bra     p16_entry
.all    sf      faces_all
        sf      faces_some
        bsr     .tables
; where each of the 24 is: so many places, and they
        clr.w   faces_turns
        move.w  p16_turning,d6
        beq.s   .rts
        cmp.w   #MOSTTURNS,d6
        bhi.s   .rts
        lea     faces_words,a3
        lea     2*4(a3),a4
        moveq   #3,d1
        moveq   #24-1,d5
.number move.l  a4,a5                   ; the count
        addq.l  #4,a4
        moveq   #0,d2
        lea     p16_turns,a0
        move.w  d6,d7
        subq.w  #1,d7
        moveq   #0,d0
.turn   move.w  (a0)+,d3
        move.w  (a0)+,d0
        cmp.w   d3,d1
        bne.s   .other
        move.l  d0,d3
        add.l   #DSHADES,d3
        move.l  d3,(a4)+
        addq.l  #1,d2
.other  dbra    d7,.turn
        move.l  d2,(a5)
        addq.w  #1,d1
        cmp.w   #11,d1
        bne.s   .follow
        move.w  #$e0,d1
.follow dbra    d5,.number
        move.l  a4,d7
        sub.l   a3,d7
        lsr.l   #2,d7
        subq.l  #1,d7                   ; words and the address, less one
        move.l  d7,d0
        subq.l  #1,d0
        or.l    #MD_POKE+MD_YPAGE,d0
        move.l  d0,(a3)
        move.l  #DTURNS,4(a3)
        move.w  d6,faces_turns
        move.l  a3,a2
        bra     p16_tell
.rts    rts
; all shades of all colours; the texture among them is gone
.tables lea     faces_owner+6*8,a0
        moveq   #2-1,d0
.gone   move.l  (a0),d1
        beq.s   .none
        move.l  d1,a1
        move.w  #-1,TX_SLOT(a1)
        clr.l   (a0)
.none   addq.l  #4,a0
        dbra    d0,.gone
        lea     p16_lit,a2
        move.l  #DSHADES,d1
        moveq   #16-1,d6
.shade  st      faces_busy
        lea     DSPISR.w,a0
        lea     DSPDATA.w,a1
        move.l  #MD_POKE+256,d0
        TELL    d0
        TELL    d1
        move.w  #256-1,d7
.word   btst    #1,(a0)
        beq.s   .word
        move.w  (a2)+,2(a1)
        dbra    d7,.word
        bsr     p16_told
        add.l   #256,d1
        dbra    d6,.shade
; the colours that are not black in the darkest shade, or that will not stay it because they turn
p16_glowing:
        lea     faces_words,a0
        lea     -256*2(a2),a2
        move.w  #256-1,d7
.black  tst.w   (a2)+
        sne     (a0)+
        dbra    d7,.black
        lea     p16_turns,a2
        move.w  p16_turning,d7
        bra.s   .turned
.turn   move.l  (a2)+,d0                ; colour and place
        sub.w   #15*256,d0
        bcs.s   .turned
        st      -256(a0,d0.w)
.turned dbra    d7,.turn
        lea     faces_glow,a2           ; any others than before?
        moveq   #0,d0
        moveq   #256/4-1,d7
.glow   move.l  -(a0),d1
        cmp.l   256-4(a2),d1
        beq.s   .same
        moveq   #1,d0
        move.l  d1,256-4(a2)
.same   subq.l  #4,a2
        dbra    d7,.glow
        add.w   d0,faces_glows
        rts

        cnop    0,4
faces_base: dc.l 0                      ; the view's upper left pixel
faces_view: dc.l 1
faces_sound: dc.l 0                     ; opl_host_service
faces_owner: ds.l 2*SLOTS               ; the texture in it, on the left and on the right; 0 is none
faces_last: ds.w SLOTS                  ; the last face with it, as faces_sent counts
faces_nth: dc.w 0                       ; textures in this view
        cnop    0,4
faces_textures:
        rept    TEXTURES
        dc.l    0,0,0,0
        dc.w    0,0,0,-1
        dc.l    0,0,0,0,0
        dc.w    0,0
        endr
faces_glow: ds.b 256                    ; for each colour: not black where it is darkest
faces_quick: dcb.l 32,faces_textures   ; by the base's bits 10 to 14: a texture that had them
faces_seen: dc.l 0                      ; the view faces_all_know was asked in
faces_light: dc.w 0,0,0                 ; what the DSP knows: [0x64E], [0x64C], [0x650],
        dc.w    0,0,0,0                 ; [0x2472], [0x2470], [0x2476], [0x2474]
        cnop    0,4
faces_sent: dc.w 0                      ; faces, and those that are drawn
faces_back: dc.w 0
faces_slips: dc.w 0                     ; packets with a word that came too late,
faces_slipped: dc.w 0                   ; faces_sent at the last of them,
faces_near: dc.w 0                      ; and how many came soon after one another
faces_glows: dc.w 1                     ; counts the changes of faces_glow
faces_turns: dc.w 0                     ; places of cycling colours the DSP knows
faces_on: dc.b  0
faces_all: dc.b -1                      ; the DSP needs all of the tables,
faces_some: dc.b 0                      ; or the colours that turn
faces_hf2: dc.b 0
faces_lock: dc.b 0
faces_busy: dc.b 0
faces_late: dc.b 0
faces_careful: dc.b 0                   ; p16_pump tests for each word
faces_torn: dc.b 0                      ; pixels are missing in the last view
        cnop    0,4
faces_words: ds.l MOSTTURNS+24+2
