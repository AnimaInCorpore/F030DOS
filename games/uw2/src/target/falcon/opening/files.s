; The game's files.  Target: Falcon030, GEMDOS; record: opening.md#falcon

STRINGS_MOST    equ     16384

; Target artefact: open a file.  a0 = name; returns the handle, or less than 0.
file_open:
        clr.w   -(sp)
        move.l  a0,-(sp)
        GEMDOS  $3d,8
        tst.l   d0
        rts

; Target artefact: d0 bytes from place d1 of file a0 to a1.
file_read:
        movem.l d3-d5/a3,-(sp)
        move.l  d0,d3
        move.l  d1,d4
        move.l  a1,a3
        bsr.s   file_open
        bmi     no_file
        move.w  d0,d5
        clr.w   -(sp)
        move.w  d5,-(sp)
        move.l  d4,-(sp)
        GEMDOS  $42,10                  ; Fseek
        move.l  a3,-(sp)
        move.l  d3,-(sp)
        move.w  d5,-(sp)
        GEMDOS  $3f,12                  ; Fread
        move.w  d5,-(sp)
        GEMDOS  $3e,4                   ; Fclose
        movem.l (sp)+,d3-d5/a3
        rts

; Target artefact: a whole file into memory of its own.  a0 = name; returns the
; address, or 0 if there is no such file.
file_load:
        movem.l d3-d5,-(sp)
        bsr.s   file_open
        bmi.s   .none
        move.w  d0,d5
        move.w  #2,-(sp)
        move.w  d5,-(sp)
        clr.l   -(sp)
        GEMDOS  $42,10
        move.l  d0,d3
        clr.w   -(sp)
        move.w  d5,-(sp)
        clr.l   -(sp)
        GEMDOS  $42,10
        move.l  d3,-(sp)
        GEMDOS  $48,6                   ; Malloc
        move.l  d0,d4
        beq     no_file
        move.l  d4,-(sp)
        move.l  d3,-(sp)
        move.w  d5,-(sp)
        GEMDOS  $3f,12
        move.w  d5,-(sp)
        GEMDOS  $3e,4
        move.l  d4,d0
        bra.s   .done
.none   moveq   #0,d0
.done   movem.l (sp)+,d3-d5
        rts

file_free:                              ; a0 = memory from file_load
        move.l  a0,-(sp)
        GEMDOS  $49,6
        rts

; Target artefact: the tables that the program needs out of the player's own
; UW2.EXE, and the head of STRINGS.PAK.  Returns 0 if it is another file.
exe_tables:
        movem.l d3-d4/a3,-(sp)
        lea     exe_name,a0
        bsr     file_open
        bmi.s   .no
        move.w  d0,d3
        move.w  #2,-(sp)
        move.w  d3,-(sp)
        clr.l   -(sp)
        GEMDOS  $42,10
        move.l  d0,d4
        move.w  d3,-(sp)
        GEMDOS  $3e,4
        cmp.l   #675968,d4
        bne.s   .no
        lea     .tables(pc),a3
.table  move.l  (a3)+,d0
        beq.s   .yes
        move.l  (a3)+,d1
        move.l  (a3)+,a1
        lea     exe_name,a0
        bsr     file_read
        bra.s   .table
.yes    cmp.l   #"4x5p",exe_fonts
        bne.s   .no
        move.l  #2048,d0
        moveq   #0,d1
        lea     strings_name,a0
        lea     strings_head,a1
        bsr     file_read
        moveq   #1,d0
        bra.s   .done
.no     moveq   #0,d0
.done   movem.l (sp)+,d3-d4/a3
        rts

DGROUP          equ     $68e80
.tables dc.l    128,$63b90,exe_keys             ; 60D8:0010, scan codes
        dc.l    128,DGROUP+$1bed,exe_kinds      ; kinds of characters
        dc.l    40,DGROUP+$14c8,exe_fonts       ; names of the fonts
        dc.l    64,DGROUP+$19ea,exe_buttons     ; the main menu
        dc.l    0

; DOS: ark_read_slot 0x72843 for BYT.ARK; record: opening.md#pictures
; d0 = slot; the picture is in `picture`.  The coded ones are 24K at most.
ark_read:
        movem.l d3-d6/a3-a4,-(sp)
        move.w  d0,d3
        lea     ark_head,a3
        lea     ark_name,a0
        move.l  a3,a1
        move.l  #ARK_HEAD,d0
        moveq   #0,d1
        bsr     file_read
        LE      (a3),d4
        lea     6(a3,d3.w*4),a0
        LEL     (a0),d1                 ; place
        lea     (a0,d4.w*4),a0
        LEL     (a0),d5                 ; kind
        lea     (a0,d4.w*4),a0
        LEL     (a0),d0                 ; size
        move.l  d0,d6
        lea     packed,a1
        btst    #1,d5
        bne.s   .packed
        lea     picture,a1
.packed lea     ark_name,a0
        bsr     file_read
        btst    #1,d5
        beq.s   .done
        lea     packed,a0
        LEL     (a0)+,d0
        lea     picture,a1
        bsr.s   lzss
.done   movem.l (sp)+,d3-d6/a3-a4
        rts

; DOS: the unpacker behind 0x72843; record: opening.md#pictures
; a0 = coded, a1 = where to, d0 = bytes.  The original's ring of 4096 bytes is
; the picture itself here; what lies before its start is zero.
lzss:
        movem.l d3-d7/a3-a4,-(sp)
        move.l  a1,a3
        lea     (a1,d0.l),a4            ; the end
        moveq   #0,d7                   ; flags
.item   cmp.l   a4,a1
        bhs.s   .done
        lsr.w   #1,d7
        btst    #8,d7
        bne.s   .flag
        moveq   #0,d7
        move.b  (a0)+,d7
        or.w    #$ff00,d7
.flag   btst    #0,d7
        beq.s   .copy
        move.b  (a0)+,(a1)+
        bra.s   .item
.copy   moveq   #0,d0
        moveq   #0,d1
        move.b  (a0)+,d0
        move.b  (a0)+,d1
        move.w  d1,d2
        and.w   #$f0,d2
        lsl.w   #4,d2
        or.w    d2,d0                   ; place in the ring
        and.w   #15,d1
        addq.w  #2,d1                   ; bytes but one
        move.l  a1,d2
        sub.l   a3,d2
        add.w   #4078,d2                ; the ring's place now
        sub.w   d0,d2
        and.w   #4095,d2                ; so far back, 0 being 4096
        bne.s   .back
        move.w  #4096,d2
.back   move.l  a1,a2
        sub.w   d2,a2
.byte   cmp.l   a4,a1
        bhs.s   .done
        moveq   #0,d0
        cmp.l   a3,a2
        blo.s   .before
        move.b  (a2),d0
.before addq.l  #1,a2
        move.b  d0,(a1)+
        dbra    d1,.byte
        bra.s   .item
.done   movem.l (sp)+,d3-d7/a3-a4
        rts
