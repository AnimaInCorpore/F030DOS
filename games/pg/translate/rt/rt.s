; What the translated code calls: the 386's repeated string instructions, calls through a pointer.
; Memory lies the other way round (emit.py), so a string that runs upwards on the PC runs downwards here.
; d2 ecx, d4 esi, d5 edi, d0 eax; d6 d7 a0-a2 are free.
; Target artefact: no DOS counterpart.

rt_bad: illegal                         ; a place the translator could not translate, its address behind the call

; d7: a function's address on the PC.  Where its code would lie is a jump to the translation (build.py).
rt_icall:
        sub.l a5,d7
        neg.l d7
        subq.l #6,d7
        move.l d7,d6
        and.w #$fffe,d7
        movea.l d7,a0
        cmpi.w #$4ef9,(a0)
        bne rt_odd                      ; build.py: the functions that have not even room for a number; else here:
        jmp (a0)
rt_number:
        moveq #0,d7                     ; no room for a jump, the next function begins within: its number
        move.w (a0),d7
        bclr #15,d7
        beq.s .one
        not.w d6                        ; two functions a byte apart: the odd address here is the first
        and.w #1,d6
        add.w d6,d7
.one:   movea.l (pointed.l,d7.l*4),a0
        jmp (a0)

; The PC's flags on the stack.  rt_if, $ff or 0, stands for its interrupt flag: the Falcon's interrupts go on, and
; only what stands for the PC's looks at it.
rt_pushf:                               ; d6: the interrupt flag, all that is asked for
        moveq #0,d6
        tst.b (rt_if).l
        beq.s .off
        move.w #$200,d6
.off:   rts
rt_popf:
        btst #9,d6
        sne (rt_if).l
        rts
rt_pushff:                              ; with carry, zero, sign and overflow, for the few places that read them again
        move.w ccr,d7
        moveq #0,d6
        move.b d7,d6
        and.w #$c,d6                    ; N and Z are bits 7 and 6 there
        lsl.w #4,d6
        lsr.w #1,d7
        bcc.s .nc
        addq.w #1,d6
.nc:    lsr.w #1,d7
        bcc.s .nv
        or.w #$800,d6
.nv:    tst.b (rt_if).l
        beq.s .off
        or.w #$200,d6
.off:   rts
rt_popff:
        btst #9,d6
        sne (rt_if).l
        move.w d6,d7
        lsr.w #4,d7
        and.w #$c,d7
        lsr.w #1,d6
        bcc.s .nc
        or.w #$11,d7
.nc:    btst #10,d6                     ; bit 11 before the shift
        beq.s .nv
        addq.w #2,d7
.nv:    move.w d7,ccr
        rts

; DOS: AIL_register_driver, 0x6587F, begins: its argument, a sound driver, lies in memory as the game has loaded it.  The
; translation knows it at one place: it has to be this driver, there.  Then the jumps to its functions get where
; rt_icall looks for them.  driver_tab: build.py.
rt_driver:
        lea (drivers_tab).l,a0
        move.l -4(a6),d7
.find:  tst.l (a0)
        beq.s .no
        cmp.l (a0),d7
        beq.s .here
        lea 16(a0),a0
        bra.s .find
.here:  movea.l a5,a1                   ; the sum over its longs
        suba.l d7,a1
        move.l 4(a0),d7
        lsr.l #2,d7
        moveq #0,d6
.sum:   rol.l #1,d6
        add.l -(a1),d6
        subq.l #1,d7
        bne.s .sum
        cmp.l 8(a0),d6
        bne.s .no
        movea.l 12(a0),a0
.jump:  move.l (a0)+,d7
        beq.s .done
        movea.l d7,a1
        move.l (a0)+,d6
        cmp.l #$10000,d6
        bcs.s .near
        move.w #$4ef9,(a1)+
        move.l d6,(a1)
        bra.s .jump
.near:  move.w d6,(a1)
        bra.s .jump
.done:  movec cacr,d6
        or.w #$0808,d6                  ; what was written is code
        movec d6,cacr
        rts
.no:    illegal                         ; a driver that was not translated

; ---- movs
STRSRC  macro
        movea.l a5,a0
        suba.l d4,a0
        movea.l a5,a1
        suba.l d5,a1
        endm

rt_rep_movsl:
        STRSRC
        cmp.l #8,d2
        bcs.s .as_it_is
        move.w a1,d7                    ; the target odd: each long would take three accesses on the Falcon, not two
        lsr.w #1,d7
        bcc.s .as_it_is
        move.l d5,d7                    ; less than four bytes above the source: long by long, as the 386 does
        sub.l d4,d7
        subq.l #4,d7
        bcs.s .as_it_is
        move.l d2,d7
        lsl.l #2,d7
        add.l d7,d4
        add.l d7,d5
        move.b -(a0),-(a1)
        move.l d2,d7
        subq.l #1,d7
        bsr.s rt_longs
        move.w -(a0),-(a1)
        move.b -(a0),-(a1)
        moveq #0,d2
        rts
.as_it_is:
        move.l d2,d7
        lsl.l #2,d7
        add.l d7,d4
        add.l d7,d5
        move.l d2,d7
        moveq #0,d2
rt_longs:                               ; d7 longs
        move.l d7,d6
        and.w #7,d6
        neg.w d6
        lsr.l #3,d7
        jmp (.end,pc,d6.w*2)
.loop:  move.l -(a0),-(a1)
        move.l -(a0),-(a1)
        move.l -(a0),-(a1)
        move.l -(a0),-(a1)
        move.l -(a0),-(a1)
        move.l -(a0),-(a1)
        move.l -(a0),-(a1)
        move.l -(a0),-(a1)
.end:   subq.l #1,d7
        bcc.s .loop
        rts

rt_rep_movsw:
        STRSRC
        move.l d5,d6
        sub.l d4,d6
        subq.l #1,d6
        beq.s .apart                    ; the target a byte above the source: a word is read before it is written
        add.l d2,d2
        bra.s rt_bytes
.apart: tst.l d2
        beq.s .z
.l:     move.w -(a0),-(a1)
        addq.l #2,d4
        addq.l #2,d5
        subq.l #1,d2
        bne.s .l
.z:     rts
rt_rep_movsb:
        STRSRC
rt_bytes:                               ; d2 bytes
        moveq #16,d6
        cmp.l d6,d2
        bcs.s .few
        move.l d5,d6                    ; less than four bytes above the source: byte by byte, as the 386 does
        sub.l d4,d6
        cmp.l #4,d6
        bcs.s .few
        add.l d2,d4
        add.l d2,d5
        move.l a1,d6                    ; the target to a multiple of four
        and.w #3,d6
        beq.s .even
        sub.w d6,d2
        subq.w #1,d6
.b:     move.b -(a0),-(a1)
        dbf d6,.b
.even:  move.l d2,d7
        lsr.l #2,d7
        bsr.s rt_longs
        and.w #3,d2
        beq.s .z
        subq.w #1,d2
.c:     move.b -(a0),-(a1)
        dbf d2,.c
.z:     moveq #0,d2
        rts
.few:   add.l d2,d4
        add.l d2,d5
        tst.l d2
        beq.s .z
.d:     move.b -(a0),-(a1)
        subq.l #1,d2
        bne.s .d
        rts

; the same where the direction flag may be set: then from the last element down
DOWN    macro
        tst.b rt_df
        beq rt_rep_\1
        endm
rt_rep_movsb_down:
        DOWN movsb
        STRSRC
        subq.l #1,a0
        subq.l #1,a1
        sub.l d2,d4
        sub.l d2,d5
        tst.l d2
        beq.s .z
.l:     move.b (a0)+,(a1)+
        subq.l #1,d2
        bne.s .l
.z:     rts
rt_rep_movsl_down:
        DOWN movsl
        STRSRC
        subq.l #4,a0
        subq.l #4,a1
        move.l d2,d7
        lsl.l #2,d7
        sub.l d7,d4
        sub.l d7,d5
        tst.l d2
        beq.s .z
.l:     move.l (a0)+,(a1)+
        subq.l #1,d2
        bne.s .l
.z:     rts

rt_rep_movsw_down:
        DOWN movsw
        STRSRC
        subq.l #2,a0
        subq.l #2,a1
        move.l d2,d7
        add.l d7,d7
        sub.l d7,d4
        sub.l d7,d5
        tst.l d2
        beq.s .z
.l:     move.w (a0)+,(a1)+
        subq.l #1,d2
        bne.s .l
.z:     rts

; ---- stos
rt_rep_stosb:
        movea.l a5,a1
        suba.l d5,a1
        add.l d2,d5
        move.b d0,d6
        lsl.w #8,d6
        move.b d0,d6
        move.w d6,d7
        swap d6
        move.w d7,d6
        bra.s rt_fill
rt_rep_stosw:
        movea.l a5,a1
        suba.l d5,a1
        add.l d2,d2
        add.l d2,d5
        move.w d0,d6
        swap d6
        move.w d0,d6
rt_fill:                                ; d2 bytes of d6; a1 is even for words
        moveq #16,d7
        cmp.l d7,d2
        bcs.s .few
        move.w a1,d7
        and.w #3,d7
        beq.s .even
        cmp.w #2,d7
        beq.s .two
        sub.w d7,d2                     ; only bytes begin at an odd place, or a pattern that is the same all along
        subq.w #1,d7
.a:     move.b d6,-(a1)
        rol.l #8,d6
        dbf d7,.a
        bra.s .even
.two:   move.w d6,-(a1)
        subq.l #2,d2
.even:  move.l d2,d7
        lsr.l #2,d7
        move.w d7,-(a7)
        lsr.l #2,d7
        bra.s .in
.l:     move.l d6,-(a1)
        move.l d6,-(a1)
        move.l d6,-(a1)
        move.l d6,-(a1)
.in:    subq.l #1,d7
        bcc.s .l
        move.w (a7)+,d7
        and.w #3,d7
        bra.s .in2
.l2:    move.l d6,-(a1)
.in2:   dbf d7,.l2
        and.w #3,d2
.few:   tst.l d2
        beq.s .z
.b:     move.b d6,-(a1)
        rol.l #8,d6
        subq.w #1,d2
        bne.s .b
.z:     moveq #0,d2
        rts
rt_rep_stosl:
        movea.l a5,a1
        suba.l d5,a1
        move.l d2,d7
        beq.s .none
        lsl.l #2,d7
        add.l d7,d5
        move.w a1,d7                    ; the target odd: a byte first, as above
        lsr.w #1,d7
        bcc.s rt_stosl
        move.b d0,-(a1)
        ror.l #8,d0
        subq.l #1,d2
        bsr.s rt_stosl
        move.w d0,-(a1)
        swap d0
        move.b d0,-(a1)
        ror.l #8,d0
.none:  rts
rt_stosl:                               ; d2 longs d0 below a1.  Changes d6 d7 a0 a2; d2 = 0
        move.l d2,d7
        cmp.l #96,d7
        bcs.s .few
        movem.l d1-d5/a3-a5,-(a7)       ; a movem takes a sixth less than longs
        move.l d0,d1
        move.l d0,d2
        move.l d0,d3
        move.l d0,d4
        move.l d0,d5
        move.l d0,d6
        move.l d0,a0
        move.l d0,a2
        move.l d0,a3
        move.l d0,a4
        move.l d0,a5
        sub.l #12,d7
.l12:   movem.l d0-d6/a0/a2-a5,-(a1)
        sub.l #12,d7
        bcc.s .l12
        add.l #12,d7
        movem.l (a7)+,d1-d5/a3-a5
        move.l d7,d2
.few:   lsr.l #2,d7
        bra.s .in
.l:     move.l d0,-(a1)
        move.l d0,-(a1)
        move.l d0,-(a1)
        move.l d0,-(a1)
.in:    subq.l #1,d7
        bcc.s .l
        and.w #3,d2
        bra.s .in2
.l2:    move.l d0,-(a1)
.in2:   dbf d2,.l2
        moveq #0,d2
        rts
rt_rep_stosb_down:
        DOWN stosb
        movea.l a5,a1
        suba.l d5,a1
        subq.l #1,a1
        sub.l d2,d5
        tst.l d2
        beq.s .z
.l:     move.b d0,(a1)+
        subq.l #1,d2
        bne.s .l
.z:     rts
rt_rep_stosl_down:
        DOWN stosl
        movea.l a5,a1
        suba.l d5,a1
        subq.l #4,a1
        move.l d2,d7
        lsl.l #2,d7
        sub.l d7,d5
        tst.l d2
        beq.s .z
.l:     move.l d0,(a1)+
        subq.l #1,d2
        bne.s .l
.z:     rts

; ---- cmps, scas: the flags are those of the last comparison, and with ecx 0 those of `or ecx, ecx`
CMPS    macro                           ; size, branch out when
        STRSRC
        tst.l d2
        beq.s .z\@
.l\@:   subq.l #1,d2
        move.\1 -(a0),d6
        cmp.\1 -(a1),d6
        bne.s .z\@
        tst.l d2
        bne.s .l\@
.z\@:   move.w ccr,d7
        move.l a5,d4
        sub.l a0,d4
        move.l a5,d5
        sub.l a1,d5
        move.w d7,ccr
        rts
        endm
rt_repe_cmpsb:  CMPS b
rt_repe_cmpsw:  CMPS w
rt_repe_cmpsl:  CMPS l

SCAS    macro                           ; size, the branch that ends it
        movea.l a5,a1
        suba.l d5,a1
        tst.l d2
        beq.s .z\@
.l\@:   subq.l #1,d2
        cmp.\1 -(a1),d0
        \2.s .z\@
        tst.l d2
        bne.s .l\@
        cmp.\1 (a1),d0
.z\@:   move.w ccr,d7
        move.l a5,d5
        sub.l a1,d5
        move.w d7,ccr
        rts
        endm
rt_repne_scasb: SCAS b,beq
rt_repne_scasw: SCAS w,beq
rt_repne_scasl: SCAS l,beq
rt_repe_scasb:  SCAS b,bne
rt_repe_scasw:  SCAS w,bne
rt_repe_scasl:  SCAS l,bne
