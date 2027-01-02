; DOS, its extender, BIOS and the mouse driver for the translated game, by way of GEMDOS.
; Target: Falcon030, MC68030.  No DOS counterpart, but for the routines that name one.
;
; Registers as in the translated code; the PC's address L is the byte at TOP-1-L.  An error comes
; back as the carry, in C and in X.

MOSTFILES equ   40
BOUNCE  equ     16384                   ; a file's bytes on their way: the PC's memory runs downwards
DEVICE  equ     $7fff                   ; NUL and CON
VESA_AT equ     $11000                  ; 256 bytes of the PC's memory, behind what DOS and the BIOS keep

; Where the game's drives are.  C: is the folder the program was started from, which has the folder
; TIECD and the file TIE.CD in it as on the PC.  D: is the CD: the first of the program's folder,
; its folder CD and the roots of all drives that has ASTREAM\A.WRK.
files_open:
        movem.l d2-d4/a2-a3,-(a7)
        GEMDOS  $19,2                   ; Dgetdrv
        move.w  d0,d3
        lea     base_c,a3
        add.b   #"A",d0
        move.b  d0,(a3)+
        move.b  #":",(a3)+
        clr.w   -(a7)
        move.l  a3,-(a7)
        GEMDOS  $47,8                   ; Dgetpath
        lea     base_c,a0               ; as the CD, too?
        lea     base_d,a1
.same   move.b  (a0)+,(a1)+
        bne     .same
        bsr     .cd
        bpl     .found
        lea     base_d,a1
.end    tst.b   (a1)+
        bne     .end
        subq.l  #1,a1
        move.b  #"\",(a1)+
        move.b  #"C",(a1)+
        move.b  #"D",(a1)+
        clr.b   (a1)
        bsr     .cd
        bpl     .found
        GEMDOS  $19,2
        move.w  d0,-(a7)
        GEMDOS  $0e,4                   ; Dsetdrv: which are there?
        move.l  d0,d4
        moveq   #2,d3
.drive  btst    d3,d4
        beq     .no_drive
        lea     base_d,a1
        move.b  d3,d0
        add.b   #"A",d0
        move.b  d0,(a1)+
        move.b  #":",(a1)+
        clr.b   (a1)
        bsr     .cd
        bpl     .found
.no_drive
        addq.w  #1,d3
        cmp.w   #26,d3
        bne     .drive
        clr.b   base_d                  ; the program will ask for the CD
.found  movem.l (a7)+,d2-d4/a2-a3
        rts
.cd     lea     base_d,a0
        lea     path,a1
.copy   move.b  (a0)+,(a1)+
        bne     .copy
        subq.l  #1,a1
        lea     cd_file(pc),a0
.name   move.b  (a0)+,(a1)+
        bne     .name
        clr.w   -(a7)
        pea     path
        GEMDOS  $3d,8                   ; Fopen
        tst.l   d0
        bmi     .rts
        move.w  d0,-(a7)
        GEMDOS  $3e,4
        moveq   #0,d0
.rts    rts
cd_file: dc.b   "\ASTREAM\A.WRK",0
        even

files_close:
        lea     files,a3
        moveq   #MOSTFILES-1,d4
.next   move.w  (a3),d0
        beq     .none
        clr.w   (a3)
        cmp.w   #DEVICE,d0
        beq     .none
        move.w  d0,-(a7)
        GEMDOS  $3e,4                   ; Fclose
.none   addq.l  #2,a3
        dbra    d4,.next
        rts

; d6 = a name in the PC's memory -> path for GEMDOS at a1, which has room for 256.  Equal: there is
; no such drive.  Changes d0-d2/d6/a0/a2.
path_get:
        move.l  a5,a0
        sub.l   d6,a0                   ; its first byte is -(a0)
        moveq   #0,d2
        move.b  drive,d2
        cmp.b   #":",-2(a0)
        bne     .here
        moveq   #-$43,d2                ; C is 0
        move.b  -1(a0),d0
        and.b   #$df,d0
        add.b   d0,d2
        subq.l  #2,a0
.here   cmp.b   #1,d2
        bhi     .none
        lea     base_c,a2
        lea     cwd,a3
        tst.b   d2
        beq     .base
        lea     base_d,a2
        lea     cwd+128,a3
.base   tst.b   (a2)
        beq     .none
.copy   move.b  (a2)+,(a1)+
        bne     .copy
        subq.l  #1,a1
        move.b  -1(a0),d0
        cmp.b   #"\",d0
        beq     .root
        cmp.b   #"/",d0
        beq     .root
        tst.b   (a3)
        beq     .part
        move.b  #"\",(a1)+
.cwd    move.b  (a3)+,(a1)+
        bne     .cwd
        subq.l  #1,a1
        bra     .part
.root   subq.l  #1,a0
; a part of the path: "." is where we are
.part   cmp.b   #".",-1(a0)
        bne     .name
        move.b  -2(a0),d0
        beq     .end
        cmp.b   #"\",d0
        beq     .dot
        cmp.b   #"/",d0
        bne     .name
.dot    subq.l  #2,a0
        bra     .part
.name   tst.b   -1(a0)
        beq     .end
        move.b  #"\",(a1)+
.char   move.b  -(a0),d0
        beq     .end
        cmp.b   #"\",d0
        beq     .part
        cmp.b   #"/",d0
        beq     .part
        cmp.b   #"a",d0
        blo     .put
        cmp.b   #"z",d0
        bhi     .put
        sub.b   #32,d0
.put    move.b  d0,(a1)+
        bra     .char
.end    clr.b   (a1)
        moveq   #1,d0
        rts
.none   moveq   #0,d0
        rts

; The caller's registers while a call is at work, at a3
        rsreset
FR_EAX  rs.l    1
FR_EBX  rs.l    1
FR_ECX  rs.l    1
FR_EDX  rs.l    1
FR_ESI  rs.l    1
FR_EDI  rs.l    1
FR_SIZE rs.w    0

; DOS: INT 21h
rt_int21:
        movem.l d0-d6/a4-a6,-(a7)
        move.l  a7,a3
        lea     dos_calls(pc),a0
        moveq   #0,d1
        move.b  FR_EAX+2(a3),d1
.find   move.l  (a0)+,d0
        beq     .none
        cmp.w   d1,d0
        bne     .find
        swap    d0
        lea     dos_calls(pc),a0
        jsr     (a0,d0.w)               ; d0.l < 0: an error of GEMDOS
        tst.l   d0
        bmi     .error
        movem.l (a7)+,d0-d6/a4-a6
        move.w  #0,ccr
        rts
.error  neg.l   d0
        sub.l   #31,d0                  ; -33, no such file, is 2, and so on
        bgt     .code
        moveq   #2,d0
.code   move.w  d0,FR_EAX+2(a3)
        movem.l (a7)+,d0-d6/a4-a6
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
        CALL    $0b,dos_key_there
        CALL    $3d,dos_openf
        CALL    $3e,dos_close
        CALL    $44,dos_ioctl
        CALL    $08,dos_key
        CALL    $06,dos_key_now
        CALL    $07,dos_key
        CALL    $01,dos_key
        CALL    $40,dos_write
        CALL    $3c,dos_create
        CALL    $1a,dos_dta
        CALL    $4e,dos_first
        CALL    $4f,dos_next
        CALL    $19,dos_drive
        CALL    $0e,dos_setdrive
        CALL    $47,dos_cwd
        CALL    $3b,dos_chdir
        CALL    $43,dos_attrib
        CALL    $41,dos_delete
        CALL    $56,dos_rename
        CALL    $57,dos_ftime
        CALL    $39,dos_mkdir
        CALL    $3a,dos_rmdir
        CALL    $2a,dos_date
        CALL    $2c,dos_time
        CALL    $36,dos_free
        CALL    $37,dos_switch
        CALL    $30,dos_version
        CALL    $33,dos_fine
        CALL    $48,dos_no_block
        CALL    $49,dos_fine
        CALL    $4a,dos_fine
        CALL    $58,dos_fine
        CALL    $25,dos_fine
        CALL    $02,dos_char
        CALL    $4c,dos_exit
        dc.l    0

dos_fine: moveq #0,d0
        rts
dos_exit: moveq #0,d0
        move.b  FR_EAX+3(a3),d0
        move.w  d0,exit_code
        bra     quit
dos_char:
        move.b  FR_EDX+3(a3),d0
        bsr     message_add
        moveq   #0,d0
        rts

; ebx = a handle of the game's -> d3 = GEMDOS's, a0 = where it is kept; not equal if there is none
handle: moveq   #0,d3
        move.w  FR_EBX+2(a3),d3
        cmp.w   #MOSTFILES,d3
        bcc     .none
        lea     files,a0
        add.w   d3,d3
        add.w   d3,a0
        move.w  (a0),d3
        beq     .none
        cmp.w   d3,d3
        rts
.none   moveq   #-37,d0                 ; not a handle, and not equal
        rts

; d0 = GEMDOS's handle or an error -> the game's in eax
new_handle:
        tst.l   d0
        bmi     .out
        lea     files+5*2,a0
        moveq   #5,d1
.find   tst.w   (a0)+
        beq     .free
        addq.w  #1,d1
        cmp.w   #MOSTFILES,d1
        bne     .find
        move.w  d0,-(a7)
        GEMDOS  $3e,4
        moveq   #-35,d0
.out    rts
.free   move.w  d0,-(a0)
        move.l  d1,FR_EAX(a3)
        moveq   #0,d0
        rts

; edx = a name -> a1 = its path; not equal.  Equal: d0 = the error
path_at:
        move.l  FR_EDX(a3),d6
path_d6:
        lea     path,a1
        move.l  a3,-(a7)
        bsr     path_get
        move.l  (a7)+,a3
        beq     .none
        lea     path,a1
        moveq   #1,d0
        rts
.none   moveq   #0,d0
        moveq   #-34,d0                 ; no such path
        cmp.w   d0,d0
        rts

dos_openf:
        bsr     path_at
        beq     .out
        bsr     is_device
        beq     .device
        moveq   #3,d0
        and.b   FR_EAX+3(a3),d0
        move.w  d0,-(a7)
        move.l  a1,-(a7)
        GEMDOS  $3d,8                   ; Fopen
        bra     new_handle
.device move.l  #DEVICE,d0
        bra     new_handle
.out    rts
dos_create:
        bsr     path_at
        beq     .out
        clr.w   -(a7)
        move.l  a1,-(a7)
        GEMDOS  $3c,8                   ; Fcreate
        bra     new_handle
.out    rts
; a1 = path; equal: it ends with \NUL or \CON
is_device:
        move.l  a1,a0
.end    tst.b   (a0)+
        bne     .end
        move.b  -5(a0),d0
        cmp.b   #"\",d0
        bne     .rts
        move.b  -4(a0),d0
        lsl.w   #8,d0
        move.b  -3(a0),d0
        swap    d0
        move.b  -2(a0),d0
        lsl.w   #8,d0
        lsr.l   #8,d0
        cmp.l   #"NUL",d0
        beq     .rts
        cmp.l   #"CON",d0
.rts    rts
dos_close:
        cmp.w   #5,FR_EBX+2(a3)
        bcs     dos_fine
        bsr     handle
        bne     .out
        clr.w   (a0)
        cmp.w   #DEVICE,d3
        beq     dos_fine
        move.w  d3,-(a7)
        GEMDOS  $3e,4                   ; Fclose
.out    rts

dos_read:
        bsr     handle
        bne     .out
        clr.l   FR_EAX(a3)
        cmp.w   #DEVICE,d3
        beq     dos_fine
        move.l  FR_ECX(a3),d5           ; still to come
        move.l  a5,a4
        sub.l   FR_EDX(a3),a4           ; the first byte's place is -(a4)
.more   move.l  d5,d4
        beq     .done
        cmp.l   #BOUNCE,d4
        bls     .size
        move.l  #BOUNCE,d4
.size   pea     bounce
        move.l  d4,-(a7)
        move.w  d3,-(a7)
        GEMDOS  $3f,12                  ; Fread
        tst.l   d0
        bmi     .out
        beq     .done                   ; the file ends here: nothing to copy, whatever came before
        add.l   d0,FR_EAX(a3)
        move.l  d0,a2
        lea     bounce,a0
        bsr     mirror_in
        cmp.l   a2,d4
        bne     .done                   ; the end of the file
        sub.l   d4,d5
        bra     .more
.done   moveq   #0,d0
.out    rts

; d0 bytes from a0 to those below a4, which goes down.  Changes d0-d2/d6/a0
mirror_in:
        move.w  a4,d1
        lsr.w   #1,d1
        bcc     .even
        move.b  (a0)+,-(a4)
        subq.l  #1,d0
.even   move.w  d0,d2
        lsr.w   #5,d2
        bra     .in32
.more   rept    4                       ; one is written while the next one is turned
        move.l  (a0)+,d1
        ror.w   #8,d1
        swap    d1
        ror.w   #8,d1
        move.l  (a0)+,d6
        move.l  d1,-(a4)
        ror.w   #8,d6
        swap    d6
        ror.w   #8,d6
        move.l  d6,-(a4)
        endr
.in32   dbra    d2,.more
        moveq   #31,d2
        and.w   d0,d2
        lsr.w   #2,d2
        bra     .in
.long   move.l  (a0)+,d1
        ror.w   #8,d1
        swap    d1
        ror.w   #8,d1
        move.l  d1,-(a4)
.in     dbra    d2,.long
        and.w   #3,d0
        bra     .in1
.one    move.b  (a0)+,-(a4)
.in1    dbra    d0,.one
        rts
; and d0 bytes from below a4 to a0
mirror_out:
        move.w  a4,d1
        lsr.w   #1,d1
        bcc     .even
        move.b  -(a4),(a0)+
        subq.l  #1,d0
.even   move.w  d0,d2
        lsr.w   #2,d2
        bra     .in
.long   move.l  -(a4),d1
        ror.w   #8,d1
        swap    d1
        ror.w   #8,d1
        move.l  d1,(a0)+
.in     dbra    d2,.long
        and.w   #3,d0
        bra     .in1
.one    move.b  -(a4),(a0)+
.in1    dbra    d0,.one
        rts

dos_write:
        cmp.w   #5,FR_EBX+2(a3)
        bcs     .screen
        bsr     handle
        bne     .out
        move.l  FR_ECX(a3),d5
        cmp.w   #DEVICE,d3
        beq     .all
        clr.l   FR_EAX(a3)
        move.l  a5,a4
        sub.l   FR_EDX(a3),a4
.more   move.l  d5,d4
        beq     .done
        cmp.l   #BOUNCE,d4
        bls     .size
        move.l  #BOUNCE,d4
.size   lea     bounce,a0
        move.l  d4,d0
        bsr     mirror_out
        pea     bounce
        move.l  d4,-(a7)
        move.w  d3,-(a7)
        GEMDOS  $40,12                  ; Fwrite
        tst.l   d0
        bmi     .out
        add.l   d0,FR_EAX(a3)
        cmp.l   d0,d4
        bne     .done                   ; the disk is full
        sub.l   d4,d5
        bra     .more
.done   moveq   #0,d0
.out    rts
; the standard output: shown when the program has ended
.screen move.l  FR_ECX(a3),d5
        move.l  a5,a4
        sub.l   FR_EDX(a3),a4
        move.l  d5,d4
        bra     .in
.char   move.b  -(a4),d0
        bsr     message_add
.in     subq.l  #1,d4
        bcc     .char
.all    move.l  d5,FR_EAX(a3)
        moveq   #0,d0
        rts

dos_seek:
        bsr     handle
        bne     .out
        moveq   #3,d0
        and.b   FR_EAX+3(a3),d0
        move.w  d0,-(a7)
        move.w  d3,-(a7)
        move.w  FR_ECX+2(a3),d0
        swap    d0
        move.w  FR_EDX+2(a3),d0
        move.l  d0,-(a7)
        GEMDOS  $42,10                  ; Fseek
        tst.l   d0
        bmi     .out
        move.w  d0,FR_EAX+2(a3)
        swap    d0
        move.w  d0,FR_EDX+2(a3)
        moveq   #0,d0
.out    rts

dos_ioctl:
        moveq   #-32,d0
        tst.b   FR_EAX+3(a3)
        bne     .out
        move.w  #$80d3,d1               ; the keyboard and the screen
        cmp.w   #5,FR_EBX+2(a3)
        bcs     .set
        bsr     handle
        bne     .out
        move.w  #$80c0,d1
        cmp.w   #DEVICE,d3
        beq     .set
        moveq   #2,d1
.set    move.w  d1,FR_EDX+2(a3)
        move.w  d1,FR_EAX+2(a3)
        moveq   #0,d0
.out    rts

dos_dta:
        move.l  FR_EDX(a3),dta_at
        moveq   #0,d0
        rts
; What is found goes to the game's block, which has the same layout with the PC's order of bytes.
; GEMDOS's own notes for the next one are kept there, too, as DOS's are.
dos_first:
        bsr     path_at
        beq     found_none
        pea     dta
        GEMDOS  $1a,6                   ; Fsetdta
        move.w  FR_ECX+2(a3),-(a7)
        pea     path
        GEMDOS  $4e,8                   ; Fsfirst
        bra     found
dos_next:
        move.l  a5,a0
        sub.l   dta_at,a0
        lea     dta,a1
        moveq   #20,d0
.note   move.b  -(a0),(a1)+
        dbra    d0,.note
        pea     dta
        GEMDOS  $1a,6
        GEMDOS  $4f,2                   ; Fsnext
found:  tst.l   d0
        bmi     found_none
        move.l  a5,a0
        sub.l   dta_at,a0
        lea     dta,a1
        moveq   #21,d0                  ; the notes and the attributes
.note   move.b  (a1)+,-(a0)
        dbra    d0,.note
        move.w  dta+22,-(a0)            ; time, date, size
        move.w  dta+24,-(a0)
        move.l  dta+26,-(a0)
        lea     dta+30,a1
        moveq   #12,d0
.name   move.b  (a1)+,-(a0)
        dbra    d0,.name
        clr.w   FR_EAX+2(a3)
        moveq   #0,d0
found_none:
        rts

dos_delete:
        bsr     path_at
        beq     .out
        move.l  a1,-(a7)
        GEMDOS  $41,6                   ; Fdelete
.out    rts
dos_mkdir:
        bsr     path_at
        beq     .out
        move.l  a1,-(a7)
        GEMDOS  $39,6
.out    rts
dos_rmdir:
        bsr     path_at
        beq     .out
        move.l  a1,-(a7)
        GEMDOS  $3a,6
.out    rts
dos_attrib:
        bsr     path_at
        beq     .out
        clr.w   -(a7)
        tst.b   FR_EAX+3(a3)
        beq     .get
        move.w  FR_ECX+2(a3),(a7)
        move.w  #1,-(a7)
        bra     .call
.get    clr.w   -(a7)
.call   move.l  a1,-(a7)
        GEMDOS  $43,10                  ; Fattrib
        tst.l   d0
        bmi     .out
        tst.b   FR_EAX+3(a3)
        bne     .set
        move.w  d0,FR_ECX+2(a3)
.set    moveq   #0,d0
.out    rts
dos_rename:
        bsr     path_at
        beq     .out
        lea     path2,a1                ; the old one there
        lea     path,a0
.byte   move.b  (a0)+,(a1)+
        bne     .byte
        move.l  FR_EDI(a3),d6
        bsr     path_d6
        beq     .out
        move.l  a1,-(a7)
        pea     path2
        clr.w   -(a7)
        GEMDOS  $56,12                  ; Frename
.out    rts
; a file's time: none of those the game sees is newer than its CD
dos_ftime:
        tst.b   FR_EAX+3(a3)
        bne     dos_fine
        move.w  #$6000,FR_ECX+2(a3)
        move.w  #$1a21,FR_EDX+2(a3)
        bra     dos_fine

dos_drive:
        move.b  drive,d0
        addq.b  #2,d0
        move.b  d0,FR_EAX+3(a3)
        bra     dos_fine
dos_setdrive:
        move.b  FR_EDX+3(a3),d0
        subq.b  #2,d0
        cmp.b   #1,d0
        bhi     .out
        move.b  d0,drive
.out    move.b  #26,FR_EAX+3(a3)
        bra     dos_fine
dos_cwd:
        moveq   #0,d0
        move.b  FR_EDX+3(a3),d0
        bne     .given
        move.b  drive,d0
        addq.b  #3,d0
.given  subq.w  #3,d0
        cmp.w   #1,d0
        bhi     .none
        lsl.w   #7,d0
        lea     cwd,a0
        add.w   d0,a0
        move.l  a5,a1
        sub.l   FR_ESI(a3),a1
.copy   move.b  (a0)+,-(a1)
        bne     .copy
        bra     dos_fine
.none   moveq   #-46,d0                 ; 15: no such drive
        rts
dos_chdir:
        bsr     path_at
        beq     .out
        move.l  a5,a1
        sub.l   FR_EDX(a3),a1
        moveq   #0,d4
        move.b  drive,d4
        cmp.b   #":",-2(a1)
        bne     .here
        moveq   #-$43,d4
        move.b  -1(a1),d0
        and.b   #$df,d0
        add.b   d0,d4
.here   lea     path,a4                 ; from the drive's root on
        lea     base_c,a0
        lea     cwd,a6
        and.w   #1,d4
        beq     .base
        lea     base_d,a0
        lea     cwd+128,a6
.base   tst.b   (a0)+
        beq     .cut
        addq.l  #1,a4
        bra     .base
.cut    tst.b   (a4)                    ; the root is always there
        beq     .there
        pea     dta
        GEMDOS  $1a,6
        move.w  #16,-(a7)
        pea     path
        GEMDOS  $4e,8                   ; Fsfirst: a folder?
        tst.l   d0
        bmi     .none
        btst    #4,dta+21
        beq     .none
        addq.l  #1,a4                   ; without the first "\"
.there  moveq   #126,d0
.copy   move.b  (a4)+,(a6)+
        dbeq    d0,.copy
        clr.b   -1(a6)
        moveq   #0,d0
.out    rts
.none   moveq   #-34,d0
        rts

dos_date:
        GEMDOS  $2a,2                   ; Tgetdate
        move.w  d0,d1
        moveq   #31,d2
        and.w   d1,d2                   ; day
        move.w  d1,d3
        lsl.w   #3,d3
        and.w   #$f00,d3                ; month
        or.w    d3,d2
        move.w  d2,FR_EDX+2(a3)
        lsr.w   #8,d1
        lsr.w   #1,d1
        add.w   #1980,d1
        move.w  d1,FR_ECX+2(a3)
        clr.b   FR_EAX+3(a3)
        bra     dos_fine
dos_time:
        GEMDOS  $2c,2                   ; Tgettime
        move.w  d0,d1
        moveq   #31,d2
        and.w   d1,d2
        lsl.w   #8,d2
        lsl.w   #1,d2                   ; seconds in dh
        move.w  d2,FR_EDX+2(a3)
        move.w  d1,d2
        lsr.w   #5,d2
        and.w   #63,d2
        lsr.w   #3,d1
        and.w   #$1f00,d1
        or.w    d1,d2
        move.w  d2,FR_ECX+2(a3)
        bra     dos_fine
dos_free:                               ; there is room enough
        move.w  #32,FR_EAX+2(a3)
        move.w  #20000,FR_EBX+2(a3)
        move.w  #512,FR_ECX+2(a3)
        move.w  #40000,FR_EDX+2(a3)
        bra     dos_fine
dos_switch:
        clr.b   FR_EAX+3(a3)
        move.b  #"/",FR_EDX+3(a3)
        bra     dos_fine
dos_version:
        move.l  #5,FR_EAX(a3)
        clr.w   FR_EBX+2(a3)
        clr.w   FR_ECX+2(a3)
        bra     dos_fine
dos_no_block:                           ; memory comes from the extender
        clr.w   FR_EBX+2(a3)
        moveq   #-39,d0
        rts

; keys from the BIOS's ring; one without a character comes as 0 and its scan code after it
dos_key_there:
        moveq   #-1,d0
        tst.b   key_half
        bne     .set
        move.w  KEYHEAD,d1
        cmp.w   KEYTAIL,d1
        bne     .set
        moveq   #0,d0
.set    move.b  d0,FR_EAX+3(a3)
        bra     dos_fine
dos_key_now:                            ; 6, with dl = $ff
        cmp.b   #-1,FR_EDX+3(a3)
        bne     dos_char
dos_key:
        move.b  key_half,d0
        beq     .ring
        clr.b   key_half
        bra     .set
.ring   bsr     key_take
        beq     .ring
        tst.b   d0
        bne     .set
        lsr.w   #8,d0
        move.b  d0,key_half
        moveq   #0,d0
.set    move.b  d0,FR_EAX+3(a3)
        bra     dos_fine

; DOS/4GW: INT 31h
rt_int31:
        movem.l d0-d6/a4-a6,-(a7)
        move.l  a7,a3
        cmp.w   #$501,d0
        beq     .take
        cmp.w   #$502,d0
        beq     .give
        cmp.w   #$500,d0
        beq     .how_much
        illegal
; bytes in bx:cx -> address in bx:cx, and in si:di as its handle
.take   move.w  d1,d0
        swap    d0
        move.w  d2,d0
        add.l   #$fff,d0
        and.w   #$f000,d0
        move.l  heap,d1
        add.l   d1,d0
        cmp.l   #MEMTOP,d0
        bhi     .no
        move.l  d0,heap
        move.w  d1,FR_ECX+2(a3)
        move.w  d1,FR_EDI+2(a3)
        swap    d1
        move.w  d1,FR_EBX+2(a3)
        move.w  d1,FR_ESI+2(a3)
        bra     .fine
.no     move.w  #$8013,FR_EAX+2(a3)
        movem.l (a7)+,d0-d6/a4-a6
        move.w  #$11,ccr
        rts
.give   move.w  d4,d0
        swap    d0
        move.w  d5,d0
        move.l  d0,heap                 ; the program gives back only at its end
        bra     .fine
.how_much
        move.l  a5,a0
        sub.l   d5,a0
        move.l  #MEMTOP,d0
        sub.l   heap,d0
        move.l  d0,-(a0)
        moveq   #12,d1
        lsr.l   d1,d0
        moveq   #5,d1
.page   move.l  d0,-(a0)
        dbra    d1,.page
        moveq   #-1,d0
        moveq   #4,d1
.rest   move.l  d0,-(a0)
        dbra    d1,.rest
.fine   movem.l (a7)+,d0-d6/a4-a6
        move.w  #0,ccr
        rts

; the mouse's keys, as the program gets them: d7.w
mouse_asked:
        move.w  sr,-(a7)
        or.w    #$700,sr
        move.w  ticks+2,d7
        sub.w   mouse_when,d7
        cmp.w   #250,d7                 ; a click of the last second counts, one into a fade does not
        bhi.s   .old
        move.w  mouse_seen,d7
        or.w    mouse_keys,d7
        bra.s   .got
.old    move.w  mouse_keys,d7
.got    clr.w   mouse_seen
        move.w  (a7)+,sr
        rts
; DOS: 0x8F2A4(eax, edx = where x and y go, ebx = where the keys are added): the pointer by the mouse's steps, within
; the rectangle at [0xFB91C], top left bottom right.  The films ask for it some twenty times a picture; the original
; goes through four functions and two calls of int386x.  Changes d0-d1/d3
; record: analysis/translation.md#by-hand
F_8f2a4:
        move.l  a5,a0
        sub.l   d0,a0
        move.l  a5,a1
        sub.l   d3,a1
        move.l  a5,a2
        sub.l   d1,a2
        bsr     mouse_asked
        move.w  sr,d3
        or.w    #$700,sr
        move.w  mouse_x,d0
        move.w  mouse_y,d1
        clr.w   mouse_x
        clr.w   mouse_y
        move.w  d3,sr
        add.w   PC-1-$d2be6,d0
        add.w   PC-1-$d2be8,d1
        cmp.w   PC-1-$fb91e,d0
        bge.s   .left
        move.w  PC-1-$fb91e,d0
.left   cmp.w   PC-1-$fb922,d0
        ble.s   .right
        move.w  PC-1-$fb922,d0
.right  cmp.w   PC-1-$fb91c,d1
        bge.s   .top
        move.w  PC-1-$fb91c,d1
.top    cmp.w   PC-1-$fb920,d1
        ble.s   .bottom
        move.w  PC-1-$fb920,d1
.bottom move.w  d0,PC-1-$d2be6
        move.w  d1,PC-1-$d2be8
        move.w  d0,-2(a0)
        move.w  d1,-2(a1)
        or.w    d7,-2(a2)
        tst.w   d7
        beq.s   .none
        move.w  d0,PC-1-$d2bea          ; where it was clicked
        move.w  d1,PC-1-$d2bec
        or.w    d7,PC-1-$d2bfa          ; any key, since somebody looked
        move.w  d7,d0
        rts
.none   or.w    #1,PC-1-$d2bfc          ; and none
        moveq   #0,d0
        rts
; DOS: 0xB6D94, int386x(esi = number, edi = &in, edx = &out, ebx = &segments).  The structures are
; eax ebx ecx edx esi edi and the carry, in longs.  Only what the program asks for.
F_b6d94:
        movem.l d1-d6,-(a7)
        move.l  a5,a0
        sub.l   d5,a0
        move.l  -4(a0),d0               ; eax
        move.l  a5,a1
        sub.l   d3,a1
        move.l  -(a0),-(a1)             ; out = in, first of all
        move.l  -(a0),-(a1)
        move.l  -(a0),-(a1)
        move.l  -(a0),-(a1)
        move.l  -(a0),-(a1)
        move.l  -(a0),-(a1)
        clr.l   -(a1)
        lea     7*4(a1),a1              ; its eax is -4(a1), and so on
        cmp.w   #$33,d4
        beq     .mouse
        cmp.w   #$10,d4
        beq     .video
        cmp.w   #$16,d4
        beq     .keys
        cmp.w   #$31,d4
        beq     .extender
        cmp.w   #$2f,d4
        beq     .cd
        illegal
.done   move.l  a5,a0
        sub.l   d3,a0
        move.l  -4(a0),d0
        movem.l (a7)+,d1-d6
        rts
; the mouse driver: 0 is it there, 3 where and which keys, 5 and 6 keys, $b steps
.mouse  cmp.w   #3,d0
        beq     .where
        cmp.w   #$b,d0
        beq     .steps
        tst.w   d0
        bne     .done                   ; its pointer is never seen
        move.w  #-1,-2(a1)
        move.w  #2,-6(a1)
        clr.w   mouse_x
        clr.w   mouse_y
        bra     .done
.where  bsr     mouse_asked
        move.w  d7,-6(a1)
        move.w  #320,-10(a1)            ; the middle: the driver counts to 639 in 320 x 200 also
        move.w  #100,-14(a1)
        bra     .done
.steps  move.w  sr,d1
        or.w    #$700,sr
        move.w  mouse_x,-10(a1)
        move.w  mouse_y,-14(a1)
        clr.w   mouse_x
        clr.w   mouse_y
        move.w  d1,sr
        bra     .done
.video  move.w  d0,d1
        lsr.w   #8,d1
        beq     .mode_13
        cmp.w   #$0f,d1
        bne     .vesa
        move.w  #$2813,-2(a1)
        clr.b   -7(a1)
        bra     .done
.mode_13
        tst.b   big                     ; else it is on already
        beq     .done
        moveq   #0,d0
        bsr     vga_set
        bra     .done
.vesa   cmp.w   #$4f,d1
        bne     .done
        cmp.b   #5,d0                   ; which part of the picture is at $a0000: all of it
        beq     .can
        cmp.b   #6,d0                   ; bytes a line: 640, as it asks (flow.py, LINEAR)
        beq     .can
        cmp.b   #2,d0
        bne     .cannot
        cmp.w   #$101,-6(a1)            ; bx: the mode
        bne     .cannot
        moveq   #1,d0
        bsr     vga_set
        beq     .can
.cannot move.w  #$014f,-2(a1)           ; it is there, but this it cannot do
        bra     .done
.can    move.w  #$004f,-2(a1)
        bra     .done
.keys   lsr.w   #8,d0
        subq.w  #2,d0
        bne     .none
        move.b  KEYFLAGS,-1(a1)
        bra     .done
.none   illegal
; 300h, a real mode interrupt: 256 bytes below 640 K, and VESA's answer in them
.extender
        cmp.w   #$300,d0
        bne     .none
        move.l  a5,a0
        sub.l   d5,a0
        move.l  -24(a0),d1              ; edi: its registers
        move.l  a5,a0
        sub.l   d1,a0
        move.w  -30(a0),d2              ; ax
        lsr.w   #8,d2
        cmp.w   #$49,d2
        beq     .done
        cmp.w   #$4f,d2
        beq     .about
        cmp.w   #$48,d2
        bne     .none
        move.w  #VESA_AT>>4,-30(a0)
        bclr    #0,-33(a0)
        tst.b   big_pages
        bne     .done
        move.w  #8,-30(a0)
        clr.w   -18(a0)                 ; bx
        bset    #0,-33(a0)              ; the carry
        bra     .done
; what the card is, and the mode: nothing of this is looked at but the window's 64 K and the size
.about  move.w  -30(a0),d2
        moveq   #0,d1
        move.w  -36(a0),d1              ; es
        lsl.l   #4,d1
        move.l  a5,a2
        sub.l   d1,a2
        tst.b   d2
        beq     .card
        cmp.w   #$101,-26(a0)           ; cx
        bne     .no_mode
        lea     vesa_mode(pc),a3
        moveq   #32-1,d1
.mode_byte
        move.b  (a3)+,-(a2)
        dbra    d1,.mode_byte
        bra     .known
.card   move.l  #"ASEV",-(a2)           ; "VESA", from the end
        move.w  #$0102,-(a2)
.known  move.w  #$004f,-30(a0)
        bra     .done
.no_mode
        move.w  #$014f,-30(a0)
        bra     .done
; MSCDEX: one CD, the third drive
.cd     sub.w   #$1500,d0
        bne     .cd_check
        move.w  #1,-6(a1)
        move.w  #3,-10(a1)
        bra     .done
.cd_check
        sub.w   #$b,d0                  ; is drive cx one?
        bne     .cd_version
        move.w  #$adad,-6(a1)
        moveq   #0,d1
        cmp.w   #3,-10(a1)
        bne     .is
        moveq   #1,d1
.is     move.w  d1,-2(a1)
        bra     .done
.cd_version
        subq.w  #1,d0
        bne     .none
        move.w  #$217,-6(a1)
        bra     .done

; 640 x 480 with 256 colours: attributes, window A and its 64 K, bytes a line, width, height, ...
vesa_mode:
        dc.b    $1b,0,7,0,64,0,64,0,0,$a0,0,0,0,0,0,0,$80,2,$80,2,$e0,1,8,16,1,8,1,4,0,0,1,0
        cnop    0,4
dta_at: ds.l    1
files:  ds.w    MOSTFILES
drive:  dc.b    0                       ; 0 C:, 1 D:
key_half: ds.b  1
cwd:    dc.b    "TIECD",0               ; C:'s, and D:'s 128 bytes behind it
        ds.b    128-6
        ds.b    128
base_c: ds.b    128                     ; where they are: drive and path, without a "\" at the end
base_d: ds.b    128+16
path:   ds.b    400
path2:  ds.b    400
        cnop    0,4
dta:    ds.b    44
        cnop    0,4
bounce: ds.b    BOUNCE
