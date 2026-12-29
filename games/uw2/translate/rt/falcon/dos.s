; DOS and expanded memory for the translated game, by way of GEMDOS.
; Target: Falcon030, MC68030.  No DOS counterpart, but for the routines that name one.
;
; d0-d5 AX BX CX DX SI DI, segments in g_ds and g_es; the carry comes back in C and X.

BOUNCE  equ     16384                   ; a file's bytes on their way: memory runs downwards

; d6 = linear address -> a0, the byte's place here; changes d6-d7
lin_host:
        and.l   #$fffff,d6
        cmp.l   #$e0000,d6
        bcs   .low
        jsr     rt_ems
.low    neg.l   d6
.at     add.l   #G,d6
        GREL    .at+2
        move.l  d6,a0
        rts
; d6 = segment, d7 = offset -> d6 linear
linear: and.l   #$ffff,d6
        lsl.l   #4,d6
        and.l   #$ffff,d7
        add.l   d7,d6
        rts

; ds:dx, or in path2_at es:di -> a file name for GEMDOS in a1.  Changes d0 d6-d7 a0-a1
path_at:
        move.w  g_ds,d6
        move.w  FR_DX(a3),d7
        lea     path,a1
        bra   path_get
path2_at:
        move.w  g_es,d6
        move.w  FR_DI(a3),d7
        lea     path2,a1
path_get:
        move.l  a1,-(a7)
        bsr   linear
        bsr   lin_host
.dot    cmp.b   #".",(a0)               ; .\ at the start is where we are
        bne   .copy
        cmp.b   #"\",-1(a0)
        beq   .skip
        cmp.b   #"/",-1(a0)
        bne   .copy
.skip   subq.l  #2,a0
        bra   .dot
.copy   addq.l  #1,a0
        moveq   #126,d7
.char   move.b  -(a0),d0
        cmp.b   #"/",d0
        bne   .upper
        moveq   #"\",d0
.upper  cmp.b   #"a",d0
        bcs   .put
        cmp.b   #"z",d0
        bhi   .put
        sub.b   #32,d0
.put    move.b  d0,(a1)+
        dbeq    d7,.char
        clr.b   -1(a1)
        move.l  (a7)+,a1
        rts

; The caller's registers while a call is at work, at a3
        rsreset
FR_AX0  rs.w    1
FR_AX   rs.w    1
FR_BX0  rs.w    1
FR_BX   rs.w    1
FR_CX0  rs.w    1
FR_CX   rs.w    1
FR_DX0  rs.w    1
FR_DX   rs.w    1
FR_SI0  rs.w    1
FR_SI   rs.w    1
FR_DI0  rs.w    1
FR_DI   rs.w    1

rt_int21:
        movem.l d0-d5/a2-a3,-(a7)
        move.l  a7,a3
        lea     dos_calls(pc),a0
        moveq   #0,d1
        move.b  FR_AX(a3),d1
.find   move.l  (a0)+,d0
        beq   .none
        cmp.w   d1,d0
        bne   .find
        swap    d0
        lea     dos_calls(pc),a0
        jsr     (a0,d0.w)               ; d0.l < 0: an error of GEMDOS
        tst.l   d0
        bmi   .error
.done   movem.l (a7)+,d0-d5/a2-a3
        move.w  #0,ccr
        rts
.error  neg.l   d0
        sub.l   #31,d0                  ; -33, no such file, is 2, and so on
        bgt   .code
        moveq   #2,d0
.code   move.w  d0,FR_AX(a3)
        movem.l (a7)+,d0-d5/a2-a3
        move.w  #$11,ccr
        rts
.none   move.w  d1,d0
        illegal                         ; a call the game was not known to make

CALL    macro
        dc.w    \2-dos_calls,\1
        endm
dos_calls:
        CALL    $3f,dos_read
        CALL    $42,dos_seek
        CALL    $3d,dos_openf
        CALL    $3e,dos_close
        CALL    $40,dos_write
        CALL    $3c,dos_create
        CALL    $44,dos_ioctl
        CALL    $1a,dos_dta
        CALL    $4e,dos_first
        CALL    $4f,dos_next
        CALL    $2f,dos_getdta
        CALL    $41,dos_delete
        CALL    $43,dos_attrib
        CALL    $56,dos_rename
        CALL    $57,dos_ftime
        CALL    $39,dos_mkdir
        CALL    $3b,dos_chdir
        CALL    $47,dos_cwd
        CALL    $4a,dos_block
        CALL    $25,dos_fine
        CALL    $35,dos_vector
        CALL    $2a,dos_date
        CALL    $2c,dos_time
        CALL    $2b,dos_clock
        CALL    $2d,dos_clock
        CALL    $36,dos_free
        CALL    $19,dos_drive
        CALL    $0e,dos_drives
        CALL    $30,dos_version
        CALL    $33,dos_fine
        CALL    $09,dos_print
        CALL    $02,dos_fine
        CALL    $4c,dos_exit
        dc.l    0

dos_fine: moveq #0,d0
        rts
dos_exit: moveq #0,d0
        move.b  FR_AX+1(a3),d0
        move.w  d0,exit_code
        bra   quit

; the text is shown when the program has ended
dos_print:
        move.w  g_ds,d6
        move.w  FR_DX(a3),d7
        bsr   linear
        bsr   lin_host
        addq.l  #1,a0
        lea     message,a1
        moveq   #0,d7
        not.b   d7
.end    tst.b   (a1)+
        dbeq    d7,.end
        subq.l  #1,a1
        bra   .in
.char   move.b  -(a0),d0
        cmp.b   #"$",d0
        beq   .done
        move.b  d0,(a1)+
.in     dbra    d7,.char
.done   clr.b   (a1)
        moveq   #0,d0
        rts

; bx = a handle of the game's -> d3 = GEMDOS's; not equal if there is none
handle: moveq   #0,d3
        move.w  FR_BX(a3),d3
        cmp.w   #MOSTFILES,d3
        bcc   .none
        lea     files,a0
        move.w  (a0,d3.w*2),d3
        beq   .none
        cmp.w   d3,d3
        rts
.none   moveq   #-37,d0                 ; not a handle
        rts
MOSTFILES equ   20                      ; as many as the C library has room for

; d0 = GEMDOS's handle or an error -> the game's in ax
new_handle:
        tst.l   d0
        bmi   .out
        lea     files+5*2,a0
        moveq   #5,d1
.find   tst.w   (a0)+
        beq   .free
        addq.w  #1,d1
        cmp.w   #MOSTFILES,d1
        bne   .find
        move.w  d0,-(a7)
        GEMDOS  $3e,4
        moveq   #-35,d0
.out    rts
.free   move.w  d0,-(a0)
        move.w  d1,FR_AX(a3)
        moveq   #0,d0
        rts

dos_openf:
        bsr   path_at
        moveq   #3,d0
        and.b   FR_AX+1(a3),d0
        move.w  d0,-(a7)
        move.l  a1,-(a7)
        GEMDOS  $3d,8                   ; Fopen
        bra   new_handle
dos_create:
        bsr   path_at
        clr.w   -(a7)
        move.l  a1,-(a7)
        GEMDOS  $3c,8                   ; Fcreate
        bra   new_handle
dos_close:
        cmp.w   #5,FR_BX(a3)
        bcs   dos_fine
        bsr   handle
        bne   .out
        move.w  FR_BX(a3),d0
        clr.w   (a0,d0.w*2)
        move.w  d3,-(a7)
        GEMDOS  $3e,4                   ; Fclose
.out    rts
files_close:
        lea     files,a3
        moveq   #MOSTFILES-1,d4
.next   move.w  (a3),d0
        beq   .none
        clr.w   (a3)
        move.w  d0,-(a7)
        GEMDOS  $3e,4
.none   addq.l  #2,a3
        dbra    d4,.next
        rts

; d4 = linear address in the game's memory, d5 = bytes, a2 = here: from us to the game.
; A part never crosses a page of expanded memory.
copy_in:
        bsr   part
        addq.l  #1,a0
.byte   subq.w  #1,d6
        bcs   .next
        move.w  a0,d7
        lsr.w   #1,d7
        bcc   .even
        move.b  (a2)+,-(a0)
        bra   .byte
.even   addq.w  #1,d6
        move.w  d6,d1
        lsr.w   #2,d1
        bra   .in
.long   move.l  (a2)+,d7
        ror.w   #8,d7
        swap    d7
        ror.w   #8,d7
        move.l  d7,-(a0)
.in     dbra    d1,.long
        and.w   #3,d6
        bra   .in1
.one    move.b  (a2)+,-(a0)
.in1    dbra    d6,.one
.next   tst.l   d5
        bne   copy_in
        rts
copy_out:                               ; from the game to us
        bsr   part
        addq.l  #1,a0
        move.w  a0,d7
        lsr.w   #1,d7
        bcc.s   .even
        subq.w  #1,d6
        bcs.s   .next
        move.b  -(a0),(a2)+
.even   move.w  d6,d1
        lsr.w   #2,d1
        bra.s   .in4
.long   move.l  -(a0),d7
        ror.w   #8,d7
        swap    d7
        ror.w   #8,d7
        move.l  d7,(a2)+
.in4    dbra    d1,.long
        and.w   #3,d6
        bra.s   .in
.one    move.b  -(a0),(a2)+
.in     dbra    d6,.one
.next   tst.l   d5
        bne   copy_out
        rts
; the next part: d6 = its bytes, a0 = its first byte; d4 and d5 go on
part:   move.l  d4,d6
        bsr   lin_host
        move.w  #$4000,d6
        move.w  d4,d7
        and.w   #$3fff,d7
        sub.w   d7,d6
        and.l   #$ffff,d6
        cmp.l   d5,d6
        bls   .page
        move.l  d5,d6
.page   add.l   d6,d4
        sub.l   d6,d5
        rts

dos_read:
        bsr   handle
        bne   .out
        movem.l d4-d5/a4-a5,-(a7)
        move.w  g_ds,d6
        move.w  FR_DX(a3),d7
        bsr   linear
        move.l  d6,d4
        moveq   #0,d5
        move.w  FR_CX(a3),d5
        clr.w   FR_AX(a3)
.more   move.l  d5,a5                   ; still to come
        move.l  a5,d0
        beq   .done
        cmp.l   #BOUNCE,d0
        bls   .size
        move.l  #BOUNCE,d0
.size   move.l  d0,a4
        pea     bounce
        move.l  a4,-(a7)
        move.w  d3,-(a7)
        GEMDOS  $3f,12                  ; Fread
        tst.l   d0
        bmi   .bad
        add.w   d0,FR_AX(a3)
        move.l  d0,d5
        move.l  d0,-(a7)
        beq   .none
        lea     bounce,a2
        bsr   copy_in
.none   move.l  (a7)+,d0
        cmp.l   a4,d0
        bne   .done                   ; the end of the file
        move.l  a5,d5
        sub.l   d0,d5
        bra   .more
.done   moveq   #0,d0
.bad    movem.l (a7)+,d4-d5/a4-a5
.out    rts

dos_write:
        move.w  FR_BX(a3),d0
        cmp.w   #5,d0
        bcs   .screen
        bsr   handle
        bne   .out
        movem.l d4-d5/a4-a5,-(a7)
        move.w  g_ds,d6
        move.w  FR_DX(a3),d7
        bsr   linear
        move.l  d6,d4
        moveq   #0,d5
        move.w  FR_CX(a3),d5
        clr.w   FR_AX(a3)
.more   move.l  d5,a5
        move.l  a5,d0
        beq   .done
        cmp.l   #BOUNCE,d0
        bls   .size
        move.l  #BOUNCE,d0
.size   move.l  d0,a4
        move.l  d0,d5
        lea     bounce,a2
        bsr   copy_out
        pea     bounce
        move.l  a4,-(a7)
        move.w  d3,-(a7)
        GEMDOS  $40,12                  ; Fwrite
        tst.l   d0
        bmi   .bad
        add.w   d0,FR_AX(a3)
        cmp.l   a4,d0
        bne   .done                   ; the disk is full
        move.l  a5,d5
        sub.l   d0,d5
        bra   .more
.done   moveq   #0,d0
.bad    movem.l (a7)+,d4-d5/a4-a5
.out    rts
.screen move.w  FR_CX(a3),FR_AX(a3)
        moveq   #0,d0
        rts

dos_seek:
        bsr   handle
        bne   .out
        moveq   #3,d0
        and.b   FR_AX+1(a3),d0
        move.w  d0,-(a7)
        move.w  d3,-(a7)
        move.w  FR_CX(a3),d0
        swap    d0
        move.w  FR_DX(a3),d0
        move.l  d0,-(a7)
        GEMDOS  $42,10                  ; Fseek
        tst.l   d0
        bmi   .out
        move.w  d0,FR_AX(a3)
        swap    d0
        move.w  d0,FR_DX(a3)
        moveq   #0,d0
.out    rts

dos_ioctl:
        tst.b   FR_AX+1(a3)
        bne   .out
        move.w  #$80d3,d0               ; the keyboard and the screen
        cmp.w   #5,FR_BX(a3)
        bcs   .set
        bsr   handle
        bne   .out
        moveq   #2,d0
.set    move.w  d0,FR_DX(a3)
        move.w  d0,FR_AX(a3)
.fine   moveq   #0,d0
.out    rts

dos_dta:
        move.w  g_ds,d6
        move.w  FR_DX(a3),d7
        bsr   linear
        move.l  d6,dta_at
        moveq   #0,d0
        rts
dos_getdta:
        move.l  dta_at,d0
        moveq   #15,d1
        and.w   d0,d1
        move.w  d1,FR_BX(a3)
        lsr.l   #4,d0
        move.w  d0,g_es
        moveq   #0,d0
        rts
dos_first:
        bsr   path_at
        move.w  FR_CX(a3),d3
        bsr   first
        clr.w   FR_AX(a3)
        rts
; a1 = pattern, d3 = attributes
first:  move.l  a1,-(a7)
        pea     dta
        GEMDOS  $1a,6                   ; Fsetdta
        move.l  (a7)+,a1
        move.w  d3,-(a7)
        move.l  a1,-(a7)
        GEMDOS  $4e,8                   ; Fsfirst
        bra   found
dos_next:
        bsr   next
        clr.w   FR_AX(a3)
        rts
next:   GEMDOS  $4f,2                   ; Fsnext
; what was found, to the game's block: the same layout from byte 21 on, the PC's order of bytes
found:  tst.l   d0
        bmi   .out
        move.l  dta_at,d6
        bsr   lin_host
        lea     -21(a0),a0
        move.b  dta+21,(a0)
        move.b  dta+23,-1(a0)
        move.b  dta+22,-2(a0)
        move.b  dta+25,-3(a0)
        move.b  dta+24,-4(a0)
        move.b  dta+29,-5(a0)
        move.b  dta+28,-6(a0)
        move.b  dta+27,-7(a0)
        move.b  dta+26,-8(a0)
        lea     -8(a0),a0
        lea     dta+30,a1
        moveq   #12,d0
.name   move.b  (a1)+,-(a0)
        dbra    d0,.name
        moveq   #0,d0
.out    rts

dos_delete:
        bsr   path_at
        move.l  a1,-(a7)
        GEMDOS  $41,6                   ; Fdelete
        rts
dos_attrib:
        bsr   path_at
        clr.w   -(a7)
        clr.w   -(a7)
        move.l  a1,-(a7)
        GEMDOS  $43,10                  ; Fattrib: ask
        tst.l   d0
        bmi   .out
        tst.b   FR_AX+1(a3)
        bne   .out
        move.w  d0,FR_CX(a3)
.out    rts
dos_rename:
        bsr   path_at
        bsr   path2_at
        move.l  a1,-(a7)
        pea     path
        clr.w   -(a7)
        GEMDOS  $56,12                  ; Frename
        rts
dos_ftime:
        bsr   handle
        bne   .out
        tst.b   FR_AX+1(a3)
        bne   .fine
        clr.w   -(a7)
        move.w  d3,-(a7)
        pea     path2
        GEMDOS  $57,10                  ; Fdatime
        move.w  path2,FR_CX(a3)
        move.w  path2+2,FR_DX(a3)
.fine   moveq   #0,d0
.out    rts
dos_mkdir:
        bsr   path_at
        move.l  a1,-(a7)
        GEMDOS  $39,6                   ; Dcreate
        rts
dos_chdir:
        bsr   path_at
        move.l  a1,-(a7)
        GEMDOS  $3b,6                   ; Dsetpath
        rts
dos_cwd:                                ; to ds:si, without the first backslash
        clr.w   -(a7)
        pea     path
        GEMDOS  $47,8                   ; Dgetpath
        tst.l   d0
        bmi   .out
        move.w  g_ds,d6
        move.w  FR_SI(a3),d7
        bsr   linear
        bsr   lin_host
        addq.l  #1,a0
        lea     path,a1
        cmp.b   #"\",(a1)
        bne   .copy
        addq.l  #1,a1
.copy   move.b  (a1)+,-(a0)
        bne   .copy
        moveq   #0,d0
.out    rts
; the program's block grows and shrinks inside the 640 K
dos_block:
        move.w  g_es,d0
        moveq   #0,d1
        move.w  d0,d1
        moveq   #0,d2
        move.w  FR_BX(a3),d2
        add.l   d1,d2
        cmp.l   #$a000,d2
        bls   dos_fine
        move.w  #$a000,d2
        sub.w   d1,d2
        move.w  d2,FR_BX(a3)
        moveq   #-39,d0                 ; no memory: 8
        rts
; the vector of INT 67h leads to the name the game looks for; see ems_open
dos_vector:
        clr.w   FR_BX(a3)
        move.w  #$f000,g_es
        cmp.b   #$67,FR_AX+1(a3)
        bne   .out
        move.w  #EMMSEG,g_es
.out    moveq   #0,d0
        rts
dos_date:
        GEMDOS  $2a,2                   ; Tgetdate: as DOS packs it in files
        move.w  d0,d1
        lsr.w   #8,d1
        lsr.w   #1,d1
        add.w   #1980,d1
        move.w  d1,FR_CX(a3)
        move.w  d0,d1
        lsr.w   #5,d1
        and.w   #15,d1
        move.b  d1,FR_DX(a3)
        and.w   #31,d0
        move.b  d0,FR_DX+1(a3)
        clr.b   FR_AX+1(a3)             ; the day of the week: the game does not ask
        moveq   #0,d0
        rts
dos_time:
        GEMDOS  $2c,2                   ; Tgettime
        ifd     CLOCK
        move.w  #CLOCK,d0               ; tests: the game's random numbers begin with the time
        endc
        move.w  d0,d1
        lsr.w   #8,d1
        lsr.w   #3,d1
        move.b  d1,FR_CX(a3)
        move.w  d0,d1
        lsr.w   #5,d1
        and.w   #63,d1
        move.b  d1,FR_CX+1(a3)
        and.w   #31,d0
        add.w   d0,d0
        move.b  d0,FR_DX(a3)
        moveq   #0,d0
        move.b  ticks+3,d0              ; hundredths
        mulu.w  #100,d0
        lsr.w   #8,d0
        move.b  d0,FR_DX+1(a3)
        moveq   #0,d0
        rts
dos_clock:                              ; setting it: left alone
        clr.b   FR_AX+1(a3)
        moveq   #0,d0
        rts
dos_free:                               ; as if there were 32 MB
        move.w  #8,FR_AX(a3)
        move.w  #8000,FR_BX(a3)
        move.w  #512,FR_CX(a3)
        move.w  #16000,FR_DX(a3)
        moveq   #0,d0
        rts
dos_drive:
        GEMDOS  $19,2                   ; Dgetdrv
        move.b  d0,FR_AX+1(a3)
        moveq   #0,d0
        rts
dos_drives:
        move.b  #26,FR_AX+1(a3)
        moveq   #0,d0
        rts
dos_version:
        move.w  #$1606,FR_AX(a3)        ; 6.22
        moveq   #0,d0
        rts

; ---- the C library's ways to DOS ------------------------------------------------------------
; DOS: intdosx 0x130BD(in, out, segments): the registers, with the C library's error number
n_intdosx:
        movem.l d4-d5/a2-a3,-(a7)
        move.w  g_ds,-(a7)
        move.w  -6(a6),d7               ; es, cs, ss, ds
        bsr   word_at
        move.w  (a0),g_es
        move.w  -6(a0),g_ds
        move.w  -2(a6),d7
        bsr   word_at
        move.w  (a0),d0
        move.w  -2(a0),d1
        move.w  -4(a0),d2
        move.w  -6(a0),d3
        move.w  -8(a0),d4
        move.w  -10(a0),d5
        jsr     rt_int21
        scs     d6
        and.w   #1,d6
        move.w  -4(a6),d7
        bsr   word_at
        move.w  d0,(a0)
        move.w  d1,-2(a0)
        move.w  d2,-4(a0)
        move.w  d3,-6(a0)
        move.w  d4,-8(a0)
        move.w  d5,-10(a0)
        move.w  d6,-12(a0)
        move.w  d6,-14(a0)
        move.w  -6(a6),d7
        bsr   word_at
        move.w  g_es,(a0)
        move.w  g_ds,-6(a0)
        move.w  (a7)+,g_ds
        movem.l (a7)+,d4-d5/a2-a3
        tst.w   d6
        bne   io_error
        rts
; the word at DGROUP:d7 -> a0; the next one is at -2(a0)
word_at:
        neg.w   d7
        add.w   #$7ffe,d7
        lea     (a4,d7.w),a0
        rts
; errno from ax, which is kept.  DOS: 0x13147
io_error:
        move.w  d0,-(a7)
        move.w  d0,(a6)+
        jsr     f13147
        move.w  (a7)+,d0
        rts

; DOS: findfirst 0x12D43(name, block, attributes), findnext 0x12D76(block) -> 0 or -1
n_findfirst:
        movem.l d3/a2-a3,-(a7)
        move.w  -4(a6),d7
        bsr     block_at
        move.w  #$7618,d6
        move.w  -2(a6),d7
        lea     path,a1
        bsr     path_get
        move.w  -6(a6),d3
        bsr     first
        bra     find_end
n_findnext:
        movem.l d3/a2-a3,-(a7)
        move.w  -2(a6),d7
        bsr     block_at
        bsr     next
find_end:
        movem.l (a7)+,d3/a2-a3
        tst.l   d0
        bpl     .fine
        neg.l   d0
        sub.w   #31,d0
        bsr     io_error
        moveq   #-1,d0
        rts
.fine   moveq   #0,d0
        rts
block_at:
        move.w  #$7618,d6
        bsr     linear
        move.l  d6,dta_at
        rts

; DOS: __vprinter 0x1410E(function, stream, format, arguments), which it takes off: only
; printf calls it, and what that writes is not shown.
n_vprinter:
        moveq   #0,d0
        subq.l  #8,a6
        rts

; DOS: __scanner 0x135E1(get, unget, &string, format, arguments) -> how many were set.
; Only sscanf calls it, with "%d %d %x %d" for the lines of uw.cfg.
n_scanner:
        movem.l d2-d5/a2-a3,-(a7)
        move.w  -6(a6),d7
        bsr   word_at
        move.w  (a0),d7
        bsr   word_at
        lea     2(a0),a1                ; behind the string's first byte
        move.w  -8(a6),d7
        bsr   word_at
        lea     2(a0),a2                ; behind the format's
        move.w  -10(a6),d7
        bsr   word_at
        move.l  a0,a3                   ; the first pointer
        moveq   #0,d0
.format move.b  -(a2),d1
        beq   .done
        cmp.b   #"%",d1
        bne   .format
        moveq   #10,d2
        move.b  -(a2),d1
        cmp.b   #"d",d1
        beq   .number
        moveq   #16,d2
        cmp.b   #"x",d1
        beq   .number
        illegal
.number move.b  -(a1),d1
        beq   .done
        cmp.b   #" ",d1
        bls   .number
        moveq   #0,d3                   ; minus
        cmp.b   #"-",d1
        bne   .first
        moveq   #1,d3
        move.b  -(a1),d1
.first  moveq   #0,d4
        moveq   #0,d5                   ; digits
.digit  cmp.b   #"0",d1
        bcs   .end
        cmp.b   #"9",d1
        bls   .value
        and.b   #$df,d1
        cmp.b   #"A",d1
        bcs   .end
        cmp.b   #"F",d1
        bhi   .end
        subq.b  #7,d1
.value  sub.b   #"0",d1
        ext.w   d1
        cmp.w   d2,d1
        bcc   .end
        mulu.w  d2,d4
        add.w   d1,d4
        addq.w  #1,d5
        move.b  -(a1),d1
        bra   .digit
.end    addq.l  #1,a1                   ; that byte is read again
        tst.w   d5
        beq   .done
        tst.w   d3
        beq   .plus
        neg.w   d4
.plus   move.w  (a3),d7
        subq.l  #2,a3
        bsr   word_at
        move.w  d4,(a0)
        addq.w  #1,d0
        bra   .format
.done   movem.l (a7)+,d2-d5/a2-a3
        move.w  -10(a6),d7              ; which driver: here there are only these two, or none
        bsr   word_at
        move.w  (a0),d7
        bsr   word_at
        eor.w   #3,cfg_driver
        tst.w   (a0)
        beq   .out
        move.w  cfg_driver,(a0)
        tst.w   opl_there
        bne   .out
        clr.w   (a0)
.out    rts
cfg_driver: dc.w 1                      ; 2 for the first line, 1 for the second

; ---- expanded memory --------------------------------------------------------------------
; Pages of 16 K, page 0 with its first byte at ems_top-1 and all others below it; the game
; asks for 97.  rt_emsd says what to add to an address in E000 to find the page.
EMMSEG  equ     $0060                   ; a segment with the driver's name at 000A
HANDLES equ     8

ems_open:
        lea     .name(pc),a0
.at     lea     G-(EMMSEG*16+9),a1
        GREL    .at+2
        moveq   #7,d0
.copy   move.b  (a0)+,-(a1)
        dbra    d0,.copy
        move.w  #255,d0
        lea     ems_owner,a0
.free   st      (a0)+
        dbra    d0,.free
.at2    move.l  #G-$e0000,d0
        GREL    .at2+2
        sub.l   ems_top,d0
        addq.l  #1,d0
        move.l  d0,ems_base
        lea     rt_emsd,a0              ; nothing is mapped: the page behind the last
        moveq   #0,d2
.slot   move.w  ems_total,d1
        bsr   slot_set
        addq.w  #1,d2
        cmp.w   #4,d2
        bne   .slot
        rts
.name   dc.b    "EMMXXXX0"

; page d1.w to slot d2.w; changes d1, d6
slot_set:
        and.l   #$ffff,d1
        lsl.l   #7,d1
        lsl.l   #7,d1
        move.w  d2,d6
        ext.l   d6
        lsl.l   #7,d6
        lsl.l   #7,d6
        sub.l   d6,d1
        add.l   ems_base,d1
        lea     rt_emsd,a0
        move.l  d1,(a0,d2.w*4)
        rts

; handle d3.w, its page d1.w -> page d1.w; carry: it has no such page
page_of:
        cmp.w   #-1,d1
        beq   .none
        cmp.w   #HANDLES,d3
        bcc   .bad
        lea     ems_count,a0
        cmp.w   (a0,d3.w*2),d1
        bcc   .bad
        move.w  d3,d6
        lsl.w   #7,d6
        add.w   d1,d6
        lea     ems_lists,a0
        moveq   #0,d1
        move.b  (a0,d6.w),d1
        rts
.none   move.w  ems_total,d1
        rts
.bad    move.w  #1,ccr
        rts

rt_int67:
        movem.l d1-d2/d4-d5,-(a7)
        move.w  d0,d6
        lsr.w   #8,d6
        cmp.w   #$44,d6
        bne   .not44
        moveq   #3,d2                   ; map a page
        and.w   d0,d2
        bsr   page_of
        bcs   .badpage
        bsr   slot_set
        bra   .fine
.not44  cmp.w   #$50,d6
        bne   .not50
        move.w  g_ds,d6                 ; map cx pages from a list
        move.w  d4,d7
        bsr   linear
        bsr   lin_host
        subq.l  #1,a0
        move.l  a0,a1
        move.w  d2,d5
        beq   .fine
        subq.w  #1,d5
.each   move.w  (a1),d1
        subq.l  #2,a1
        moveq   #3,d2
        and.w   (a1),d2
        subq.l  #2,a1
        bsr   page_of
        bcs   .badpage
        bsr   slot_set
        dbra    d5,.each
        bra   .fine
.badpage
        movem.l (a7)+,d1-d2/d4-d5
        and.w   #$ff,d0
        or.w    #$8a00,d0
        rts
.not50  cmp.w   #$40,d6
        beq   .fine
        cmp.w   #$53,d6
        beq   .fine
        cmp.w   #$41,d6
        bne   .not41
        move.w  #$e000,2(a7)
        bra   .fine
.not41  cmp.w   #$42,d6
        bne   .not42
        bsr   .count
        move.w  d1,2(a7)
        move.w  ems_total,d3
        bra   .fine
.count  lea     ems_owner,a0            ; free pages
        moveq   #0,d1
        move.w  ems_total,d7
        subq.w  #1,d7
.page   tst.b   (a0)+
        bpl   .used
        addq.w  #1,d1
.used   dbra    d7,.page
        rts
.not42  cmp.w   #$43,d6
        bne   .not43
        move.w  d1,d5                   ; bx pages for a new handle
        bsr   .count
        cmp.w   d5,d1
        bcs   .full
        lea     ems_count,a1
        moveq   #1,d2
.find   tst.w   (a1,d2.w*2)
        bmi   .this
        addq.w  #1,d2
        cmp.w   #HANDLES,d2
        bne   .find
.full   movem.l (a7)+,d1-d2/d4-d5
        and.w   #$ff,d0
        or.w    #$8800,d0
        rts
.this   move.w  d5,(a1,d2.w*2)
        move.w  d2,d3
        move.w  d2,d6
        lsl.w   #7,d6
        lea     ems_lists,a1
        add.w   d6,a1
        lea     ems_owner,a0
        moveq   #0,d1
.take   tst.w   d5
        beq   .fine
        tst.b   (a0,d1.w)
        bpl   .taken
        move.b  d2,(a0,d1.w)
        move.b  d1,(a1)+
        subq.w  #1,d5
.taken  addq.w  #1,d1
        bra   .take
.not43  cmp.w   #$45,d6
        bne   .not45
        lea     ems_owner,a0            ; give handle dx back
        move.w  #255,d7
.give   cmp.b   (a0)+,d3
        bne   .other
        st      -1(a0)
.other  dbra    d7,.give
        lea     ems_count,a0
        cmp.w   #HANDLES,d3
        bcc   .fine
        move.w  #-1,(a0,d3.w*2)
        bra   .fine
.not45  cmp.w   #$46,d6
        bne   .bad
        movem.l (a7)+,d1-d2/d4-d5
        moveq   #$40,d0                 ; version 4.0
        rts
.bad    illegal
.fine   movem.l (a7)+,d1-d2/d4-d5
        and.w   #$ff,d0
        rts

; DOS: _OvrInitEms 0x396D0: the overlays are not kept anywhere, their code is translated
n_396d0: moveq  #0,d0
        rts

ems_count: dc.w 0,-1,-1,-1,-1,-1,-1,-1
        cnop    0,4
ems_base: ds.l  1
ems_top: ds.l   1
ems_total: ds.w 1
dta_at: ds.l    1
files:  ds.w    MOSTFILES
dta:    ds.b    44
path:   ds.b    130
path2:  ds.b    130
ems_owner: ds.b 256
ems_lists: ds.b HANDLES*128
bounce: ds.b    BOUNCE
