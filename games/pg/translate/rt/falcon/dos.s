; DOS, DPMI and the mouse driver for the translated PANZER.EXE, by way of GEMDOS.
; Target: Falcon030, MC68030.  No DOS counterpart, but for the routines that name one.
;
; d0-d5 eax ebx ecx edx esi edi; the carry comes back in C and X.  What the game asks for was counted on the
; reference PC over the routes of translate/route.py, and every INT in its code was read; anything else stops it with
; `illegal`.

BOUNCE  equ     32768                   ; a file's bytes on their way: memory runs downwards
MOSTFILES equ   20                      ; as many as the C library has room for
VIRTUAL equ     $7fff                   ; the handle of a file that is not on the disk
LOWMEM  equ     $2000                   ; conventional memory that is given out, linear
LOWEND  equ     $10000
HEAP    equ     $215000                 ; behind the program and its stack

        rsreset
FR_EAX  rs.l    1
FR_EBX  rs.l    1
FR_ECX  rs.l    1
FR_EDX  rs.l    1
FR_ESI  rs.l    1
FR_EDI  rs.l    1

rt_int21:
        move.w  d0,d6
        clr.b   d6
        sub.w   #$0b00,d6
        bne.s   .other
; AH = 0B: is there a key?
        ifd     TEST
        addq.l  #1,test_polls
        endc
        sf      d0
        tst.w   key_second
        bne.s   .yes
        move.l  key_ring,a0
        move.l  6(a0),d6                ; head, tail
        move.w  d6,d7
        swap    d6
        cmp.w   d6,d7
        beq.s   .rts
.yes    st      d0
.rts    move.w  #0,ccr
        rts
.other  movem.l d0-d5/a2-a4,-(a7)
        move.l  a7,a3
        lea     dos_calls(pc),a0
        moveq   #0,d1
        move.b  FR_EAX+2(a3),d1
.find   move.l  (a0)+,d0
        beq.s   .none
        cmp.w   d1,d0
        bne.s   .find
        swap    d0
        lea     dos_calls(pc),a0
        jsr     (a0,d0.w)               ; d0.l < 0: an error of GEMDOS
        tst.l   d0
        bmi.s   .error
        movem.l (a7)+,d0-d5/a2-a4
        move.w  #0,ccr
        rts
.error  neg.l   d0
        sub.l   #31,d0                  ; -33, no such file, is 2, and so on
        bgt.s   .code
        moveq   #2,d0
.code   move.w  d0,FR_EAX+2(a3)
        movem.l (a7)+,d0-d5/a2-a4
        move.w  #$11,ccr
        rts
.none   movem.l (a7)+,d0-d5/a2-a4
        illegal                         ; a call the game was not known to make: eax in d0

CALL    macro
        dc.w    \2-dos_calls,\1
        endm
dos_calls:
        CALL    $08,dos_key
        CALL    $3f,dos_read
        CALL    $42,dos_seek
        CALL    $44,dos_ioctl
        CALL    $3d,dos_openf
        CALL    $3e,dos_close
        CALL    $40,dos_write
        CALL    $3c,dos_create
        CALL    $41,dos_delete
        CALL    $25,dos_vector
        CALL    $35,dos_getvec
        CALL    $1a,dos_dta
        CALL    $4e,dos_first
        CALL    $4f,dos_next
        CALL    $2a,dos_date
        CALL    $2c,dos_time
        CALL    $19,dos_drive
        CALL    $4c,dos_exit
        dc.l    0

dos_exit:
        moveq   #0,d0
        move.b  FR_EAX+3(a3),d0
        move.w  d0,exit_code
        bra     quit
dos_drive:
        move.b  #2,FR_EAX+3(a3)
dos_fine: moveq #0,d0
        rts

; AH = 08: wait for a key; what is not a letter comes as 0 and, next time, its number
dos_key:
        move.w  key_second,d0
        beq.s   .wait
        clr.w   key_second
        move.b  d0,FR_EAX+3(a3)
        bra.s   dos_fine
.wait   move.l  key_ring,a0
        move.w  6(a0),d1
        cmp.w   8(a0),d1
        beq.s   .wait
        addq.w  #4,d1
        cmp.w   4(a0),d1
        blo.s   .in
        moveq   #0,d1
.in     move.l  (a0),a1
        move.l  (a1,d1.w),d2            ; its number in bits 16 to 23, the letter in 0 to 7
        move.w  d1,6(a0)
        move.l  d2,d3
        swap    d3
        and.w   #$ff,d3
        cmp.b   #$61,d3                 ; Undo
        bne.s   .not1
        moveq   #27,d2
.not1   cmp.b   #$62,d3                 ; Help
        bne.s   .not2
        moveq   #0,d2
        moveq   #$3b,d3
.not2   move.w  d3,d1
        sub.w   #$47,d1                 ; the arrows and what is around them: never a digit
        cmp.w   #$53-$47,d1
        bhi.s   .letter
        move.w  #%1111101010111,d0     ; all but $4a and $4e, - and +, and $4c
        btst    d1,d0
        beq.s   .letter
        moveq   #0,d2
.letter move.b  d2,FR_EAX+3(a3)
        bne.s   dos_fine
        move.w  d3,key_second
        bra.s   dos_fine

; d6 = linear address -> a name for GEMDOS in a1.  Changes d0 d7 a0
path_at:
        lea     B-1,a0
        sub.l   d6,a0
        lea     path,a1
        move.l  a1,-(a7)
        addq.l  #1,a0
        moveq   #126,d7
.char   move.b  -(a0),d0
        cmp.b   #"/",d0
        bne.s   .upper
        moveq   #"\",d0
.upper  cmp.b   #"a",d0
        blo.s   .put
        cmp.b   #"z",d0
        bhi.s   .put
        sub.b   #32,d0
.put    move.b  d0,(a1)+
        dbeq    d7,.char
        clr.b   -1(a1)
        move.l  (a7)+,a1
        rts

; bx = a handle of the game's -> d3 = GEMDOS's, a0 = its place; not equal if there is none
handle: moveq   #0,d3
        move.w  FR_EBX+2(a3),d3
        cmp.w   #MOSTFILES,d3
        bhs.s   .none
        lea     files,a0
        lea     (a0,d3.w*2),a0
        move.w  (a0),d3
        beq.s   .none
        cmp.w   d3,d3
        rts
.none   moveq   #-37,d0                 ; not a handle
        rts

; d0 = GEMDOS's handle or an error -> the game's in ax
new_handle:
        tst.l   d0
        bmi.s   .out
        lea     files+5*2,a0
        moveq   #5,d1
.find   tst.w   (a0)+
        beq.s   .free
        addq.w  #1,d1
        cmp.w   #MOSTFILES,d1
        bne.s   .find
        move.w  d0,-(a7)
        GEMDOS  $3e,4
        moveq   #-35,d0
.out    rts
.free   move.w  d0,-(a0)
        move.w  d1,FR_EAX+2(a3)
        moveq   #0,d0
        rts

dos_openf:
        move.l  FR_EDX(a3),d6
        bsr     path_at
        lea     sound_cfg(pc),a0        ; the driver it names is one for the PC: there is none
        move.l  a1,a2
.same   move.b  (a0)+,d0
        beq.s   .sound
        cmp.b   (a2)+,d0
        beq.s   .same
        moveq   #3,d0
        and.b   FR_EAX+3(a3),d0
        move.w  d0,-(a7)
        move.l  a1,-(a7)
        GEMDOS  $3d,8                   ; Fopen
        bra     new_handle
.sound  clr.l   virtual_at
        move.l  #VIRTUAL,d0
        bra     new_handle
sound_cfg: dc.b "SOUND.CFG",0
; what the game's own SOUND.EXE writes for "No Sound"
virtual_file:
        dc.b    $ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$71,0,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$71,0,8
        ds.b    31
        dc.b    4
        ds.b    59-53
VIRTUALSIZE equ *-virtual_file
        even
dos_create:
        move.l  FR_EDX(a3),d6
        bsr     path_at
        clr.w   -(a7)
        move.l  a1,-(a7)
        GEMDOS  $3c,8                   ; Fcreate
        bra     new_handle
dos_delete:
        move.l  FR_EDX(a3),d6
        bsr     path_at
        move.l  a1,-(a7)
        GEMDOS  $41,6                   ; Fdelete
        rts
dos_close:
        cmp.w   #5,FR_EBX+2(a3)
        blo     dos_fine
        bsr     handle
        bne.s   .out
        clr.w   (a0)
        cmp.w   #VIRTUAL,d3
        beq     dos_fine
        move.w  d3,-(a7)
        GEMDOS  $3e,4                   ; Fclose
.out    rts
files_close:
        lea     files,a3
        moveq   #MOSTFILES-1,d4
.next   move.w  (a3),d0
        beq.s   .none
        clr.w   (a3)
        cmp.w   #VIRTUAL,d0
        beq.s   .none
        move.w  d0,-(a7)
        GEMDOS  $3e,4
.none   addq.l  #2,a3
        dbra    d4,.next
        rts

; a0 = behind the first byte in the game's memory, a2 = here, d0 = bytes; from us to the game
copy_in:
        move.l  a0,d6
        and.l   #3,d6                   ; bytes until a0 is a multiple of 4
        cmp.l   d6,d0
        bhs.s   .head
        move.l  d0,d6
.head   sub.l   d6,d0
        bra.s   .h
.byte   move.b  (a2)+,-(a0)
.h      dbra    d6,.byte
        move.l  d0,d6
        lsr.l   #4,d6
        bra.s   .l
.long   rept    4
        move.l  (a2)+,d7
        ror.w   #8,d7
        swap    d7
        ror.w   #8,d7
        move.l  d7,-(a0)
        endr
.l      dbra    d6,.long
        and.w   #15,d0
        bra.s   .t
.tail   move.b  (a2)+,-(a0)
.t      dbra    d0,.tail
        rts
; the other way
copy_out:
        move.l  d0,d6
        lsr.l   #2,d6
        bra.s   .l
.long   move.l  -(a0),d7
        ror.w   #8,d7
        swap    d7
        ror.w   #8,d7
        move.l  d7,(a2)+
.l      dbra    d6,.long
        and.w   #3,d0
        bra.s   .t
.tail   move.b  -(a0),(a2)+
.t      dbra    d0,.tail
        rts

dos_read:
        cmp.w   #5,FR_EBX+2(a3)
        blo     .nothing
        bsr     handle
        bne     .out
        lea     B,a4
        sub.l   FR_EDX(a3),a4           ; behind its first byte
        move.l  FR_ECX(a3),d5           ; still to come
        clr.l   FR_EAX(a3)
        cmp.w   #VIRTUAL,d3
        beq     .virtual
.more   move.l  d5,d4
        beq.s   .done
        cmp.l   #BOUNCE,d4
        bls.s   .size
        move.l  #BOUNCE,d4
.size   pea     bounce
        move.l  d4,-(a7)
        move.w  d3,-(a7)
        GEMDOS  $3f,12                  ; Fread
        tst.l   d0
        bmi.s   .out
        beq.s   .done
        add.l   d0,FR_EAX(a3)
        sub.l   d0,d5
        sub.l   d0,d4                   ; not 0: the end of the file
        move.l  a4,a0
        sub.l   d0,a4
        lea     bounce,a2
        bsr     copy_in
        tst.l   d4
        beq.s   .more
.done   moveq   #0,d0
.out    rts
.nothing clr.l  FR_EAX(a3)
        bra.s   .done
.virtual move.l #VIRTUALSIZE,d0
        sub.l   virtual_at,d0
        cmp.l   d5,d0
        bls.s   .all
        move.l  d5,d0
.all    lea     virtual_file(pc),a2
        add.l   virtual_at,a2
        add.l   d0,virtual_at
        move.l  d0,FR_EAX(a3)
        move.l  a4,a0
        bsr     copy_in
        bra.s   .done

dos_write:
        lea     B,a4
        sub.l   FR_EDX(a3),a4
        move.l  FR_ECX(a3),d5
        cmp.w   #5,FR_EBX+2(a3)
        blo.s   .screen
        bsr     handle
        bne.s   .out
        clr.l   FR_EAX(a3)
.more   move.l  d5,d4
        beq.s   .done
        cmp.l   #BOUNCE,d4
        bls.s   .size
        move.l  #BOUNCE,d4
.size   move.l  a4,a0
        sub.l   d4,a4
        lea     bounce,a2
        move.l  d4,d0
        bsr     copy_out
        pea     bounce
        move.l  d4,-(a7)
        move.w  d3,-(a7)
        GEMDOS  $40,12                  ; Fwrite
        tst.l   d0
        bmi.s   .out
        add.l   d0,FR_EAX(a3)
        sub.l   d0,d5
        cmp.l   d0,d4
        beq.s   .more                   ; not equal: the disk is full
.done   moveq   #0,d0
.out    rts
.screen move.l  d5,FR_EAX(a3)           ; what it would print is shown when it has ended
        lea     message,a1
        move.w  #511,d1
.end    tst.b   (a1)+
        dbeq    d1,.end
        bne.s   .done
        subq.l  #1,a1
        bra.s   .in
.char   subq.w  #1,d1
        bmi.s   .full
        move.b  -(a4),d0
        cmp.b   #10,d0
        bne.s   .put
        move.b  #13,(a1)+
        subq.w  #1,d1
        bmi.s   .full
.put    move.b  d0,(a1)+
.in     dbra    d5,.char
.full   clr.b   (a1)
        bra.s   .done

dos_seek:
        bsr     handle
        bne.s   .out
        moveq   #3,d0
        and.b   FR_EAX+3(a3),d0
        move.w  FR_ECX+2(a3),d1
        swap    d1
        move.w  FR_EDX+2(a3),d1
        cmp.w   #VIRTUAL,d3
        beq.s   .virtual
        move.w  d0,-(a7)
        move.w  d3,-(a7)
        move.l  d1,-(a7)
        GEMDOS  $42,10                  ; Fseek
        tst.l   d0
        bmi.s   .out
.at     moveq   #0,d1
        move.w  d0,d1
        move.l  d1,FR_EAX(a3)
        clr.w   d0
        swap    d0
        move.l  d0,FR_EDX(a3)
        moveq   #0,d0
.out    rts
.virtual subq.w #1,d0
        bmi.s   .set
        bne.s   .end
        add.l   virtual_at,d1
        bra.s   .set
.end    add.l   #VIRTUALSIZE,d1
.set    move.l  d1,virtual_at
        move.l  d1,d0
        bra.s   .at

dos_ioctl:
        tst.b   FR_EAX+3(a3)
        bne.s   .no
        move.l  #$80d3,d1
        cmp.w   #5,FR_EBX+2(a3)
        blo.s   .set
        bsr     handle
        bne.s   .out
        moveq   #2,d1
.set    move.l  d1,FR_EDX(a3)
        move.w  d1,FR_EAX+2(a3)
        moveq   #0,d0
.out    rts
.no     moveq   #-32,d0
        rts

; The timer's vector is all that the game asks for: what it is given is host.s's.
dos_vector:
        cmp.b   #8,FR_EAX+3(a3)
        bne.s   .fine
        cmp.l   #$1d21f3,FR_EDX(a3)     ; its own, or the one it found
        seq     d0
        ext.w   d0
        move.w  d0,timer_on
.fine   moveq   #0,d0
        rts
dos_getvec:
        clr.l   FR_EBX(a3)
        clr.w   rt_es
        moveq   #0,d0
        rts

dos_date:
        GEMDOS  $2a,2                   ; Tgetdate
        move.w  d0,d1
        and.w   #31,d1
        move.b  d1,FR_EDX+3(a3)
        lsr.w   #5,d0
        moveq   #15,d1
        and.w   d0,d1
        move.b  d1,FR_EDX+2(a3)
        lsr.w   #4,d0
        add.w   #1980,d0
        move.w  d0,FR_ECX+2(a3)
        clr.b   FR_EAX+3(a3)
        bra     dos_fine
dos_time:
        GEMDOS  $2c,2                   ; Tgettime
        move.w  d0,d1
        and.w   #31,d1
        add.w   d1,d1
        lsl.w   #8,d1
        move.w  d1,FR_EDX+2(a3)
        lsr.w   #5,d0
        moveq   #63,d1
        and.w   d0,d1
        move.b  d1,FR_ECX+3(a3)
        lsr.w   #6,d0
        move.b  d0,FR_ECX+2(a3)
        bra     dos_fine

dos_dta:
        move.l  FR_EDX(a3),dta_at
        bra     dos_fine
dos_first:
        move.l  FR_EDX(a3),d6
        bsr     path_at
        move.l  a1,-(a7)
        pea     dta
        GEMDOS  $1a,6                   ; Fsetdta
        move.l  (a7)+,a1
        move.w  FR_ECX+2(a3),-(a7)
        move.l  a1,-(a7)
        GEMDOS  $4e,8                   ; Fsfirst
        bra.s   found
dos_next:
        GEMDOS  $4f,2                   ; Fsnext
; what was found, to the game's block: the same layout from byte 21 on, the PC's order of bytes
found:  tst.l   d0
        bmi.s   .out
        lea     B-21,a0
        sub.l   dta_at,a0
        lea     dta+21,a1
        move.b  (a1)+,-(a0)             ; attributes
        moveq   #1,d1
.word   move.b  1(a1),-(a0)             ; time, date
        move.b  (a1),-(a0)
        addq.l  #2,a1
        dbra    d1,.word
        move.b  3(a1),-(a0)
        move.b  2(a1),-(a0)
        move.b  1(a1),-(a0)
        move.b  (a1),-(a0)
        addq.l  #4,a1
        moveq   #12,d0
.name   move.b  (a1)+,-(a0)
        dbra    d0,.name
        moveq   #0,d0
.out    rts

; ---- DPMI ---------------------------------------------------------------------------------
rt_int31:
        cmp.w   #$0501,d0
        beq.s   .memory
        cmp.w   #$0100,d0
        beq.s   dos_memory
        cmp.w   #$0400,d0
        beq.s   .version
        cmp.w   #$0200,d0
        beq.s   .none
        cmp.w   #$0303,d0
        beq.s   .none
        cmp.w   #$0204,d0
        bne.s   .fine                   ; set a vector, lock memory, free it
        moveq   #0,d3
        clr.w   d2
        bra.s   .fine
.none   clr.w   d2
        clr.w   d3
.fine   move.w  #0,ccr
        rts
.version move.w #$5a,d0
        move.w  #5,d1
        move.b  #3,d2
        move.w  #$0870,d3
        bra.s   .fine
; BX:CX bytes of memory -> BX:CX its linear address, SI:DI a number
.memory move.w  d1,d6
        swap    d6
        move.w  d2,d6
        add.l   #$fff,d6
        and.w   #$f000,d6
        move.l  heap_next,d7
        add.l   d7,d6
        cmp.l   heap_end,d6
        bhi.s   .full
        move.l  d6,heap_next
        move.w  d7,d2
        swap    d7
        move.w  d7,d1
        clr.w   d4
        addq.w  #1,heap_count
        move.w  heap_count,d5
        bra.s   .fine
.full   move.w  #$8013,d0
        move.w  #$11,ccr
        rts
; BX paragraphs of conventional memory -> AX the segment, DX a selector
dos_memory:
        moveq   #0,d6
        move.w  d1,d6
        lsl.l   #4,d6
        move.l  low_next,d7
        add.l   d7,d6
        cmp.l   #LOWEND,d6
        bhi.s   .full
        move.l  d6,low_next
        lsr.l   #4,d7
        move.w  d7,d0
        move.w  #$1000,d3
        move.w  #0,ccr
        rts
.full   moveq   #8,d0
        clr.w   d1
        move.w  #$11,ccr
        rts

rt_int2f: move.w #0,ccr                 ; is this protected mode?  Not by DPMI's answer
        rts
rt_int10: illegal                       ; nobody asks the BIOS for a screen (drv_*, rt_textmode)

; DOS: int386x, 0x6C78E, behind its wrapper: d4 = the interrupt, d5 = the registers for it, d3 = where they go.
; Seven longs: eax ebx ecx edx esi edi, the carry.
rt_int386:
        movem.l d0-d2/a3-a4,-(a7)
        lea     B,a3
        sub.l   d5,a3
        lea     B,a4
        sub.l   d3,a4
        moveq   #0,d0
        moveq   #5,d1
.copy   move.l  -4(a3,d0.l),-4(a4,d0.l)
        subq.l  #4,d0
        dbra    d1,.copy
        clr.l   -28(a4)
        cmp.w   #$33,d4
        beq.s   .mouse
        cmp.w   #$31,d4
        bne.s   .what
        move.w  -2(a3),d0               ; DPMI
        cmp.w   #$0300,d0
        beq.s   .real
        move.w  -6(a3),d1
        move.w  -10(a3),d2
        move.l  d3,-(a7)
        move.w  -14(a3),d3
        bsr     rt_int31
        scs     d6
        ext.w   d6
        ext.l   d6
        move.l  d6,-28(a4)
        move.w  d0,-2(a4)
        move.w  d1,-6(a4)
        move.w  d2,-10(a4)
        move.w  d3,-14(a4)
        move.l  (a7)+,d3
        bra     .done
.what   illegal
; an interrupt in real mode, its registers at es:edi: only to give the mouse driver a program to call
.real   cmp.b   #$33,-5(a3)
        bne.s   .what
        lea     B,a0
        sub.l   -24(a3),a0
        cmp.w   #$0c,-30(a0)            ; ax
        bne.s   .what
        move.w  -26(a0),mouse_on        ; cx: when
        bra     .done
.mouse  move.w  -2(a3),d0
        beq.s   .reset
        cmp.w   #3,d0
        beq.s   .where
        cmp.w   #4,d0
        beq.s   .put
        cmp.w   #7,d0
        beq.s   .x
        cmp.w   #8,d0
        beq.s   .y
        cmp.w   #$0f,d0                 ; its speed
        beq.s   .done
        cmp.w   #2,d0                   ; its own pointer on and off
        bhi.s   .what
        bra.s   .done
.reset  move.w  #$ffff,-2(a4)
        move.w  #2,-6(a4)
        bra.s   .done
.where  move.w  mouse_b,-6(a4)
        move.w  mouse_x,-10(a4)
        move.w  mouse_y,-14(a4)
        bra.s   .done
.x      move.w  -10(a3),mouse_x0
        move.w  -14(a3),mouse_x1
        bra.s   .done
.y      move.w  -10(a3),mouse_y0
        move.w  -14(a3),mouse_y1
        bra.s   .done
.put    move.w  -10(a3),mouse_x
        move.w  -14(a3),mouse_y
.done   movem.l (a7)+,d0-d2/a3-a4
        rts

        cnop    0,4
heap_next: dc.l HEAP
low_next: dc.l  LOWMEM
dta_at: ds.l    1
virtual_at: ds.l 1
heap_count: ds.w 1
key_second: ds.w 1
files:  ds.w    MOSTFILES
path:   ds.b    128
dta:    ds.b    44
        cnop    0,4
bounce: ds.b    BOUNCE
