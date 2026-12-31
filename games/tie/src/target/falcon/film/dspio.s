; The Falcon's DSP from the 68030: a program is started and gets words.  Shared by the film player and
; the translated game (translate/rt/falcon).  Target: MC68030 and DSP56001.  Record: tech.md#dsp
; Target artefact, all of it: no DOS counterpart.

HOST_STATUS     equ     $ffffa202       ; bit 0: there is a word, bit 1: there is room for one
HOST_LONG       equ     $ffffa204       ; 24 bits
HOST_WORD       equ     $ffffa206       ; the lower 16 of them
DSP_WORDS       equ     512             ; that Dsp_ExecBoot loads

DSP_SHIP        equ     1               ; dsp_has
DSP_STREAM      equ     2
DSP_FLIGHT      equ     3

; a0 = a program as work/ship_dsp.py makes it, a1 = its end: start it.  `dsp_on` says
; whether it runs.  The DSP is ours until this program ends, if there is one and
; nobody has it.
dsp_start:
        sf      dsp_on
        ifnd    NO_DSP
        movem.l a3-a4,-(sp)
        move.l  a0,a3
        move.l  a1,a4
        tst.b   dsp_locked
        bne.s   .ours
        move.l  $5a0.w,d0               ; TOS names the sound hardware in a cookie
        beq     .none
        move.l  d0,a0
.cookie move.l  (a0)+,d0
        beq     .none
        move.l  (a0)+,d1
        cmp.l   #"_SND",d0
        bne.s   .cookie
        btst    #3,d1
        beq     .none
        XBIOS   104,2                   ; Dsp_Lock
        tst.w   d0
        bne     .none
        st      dsp_locked
        XBIOS   117,2                   ; Dsp_FlushSubroutines: they are in our memory
.ours   move.w  #$5449,-(sp)            ; any number of our own
        move.l  #DSP_WORDS,-(sp)
        move.l  a3,-(sp)
        XBIOS   110,12                  ; Dsp_ExecBoot
        moveq   #-1,d1
.begins btst    #0,HOST_STATUS.w
        dbne    d1,.begins
        beq     .none
        move.l  HOST_LONG.w,d0
        lsl.l   #8,d0
        cmp.l   #"TIE"<<8,d0            ; its first word
        bne     .none
        st      dsp_on                  ; until it does not answer
        lea     3*DSP_WORDS(a3),a3
.word   moveq   #0,d0                   ; the rest: blocks as it takes them
        move.b  (a3)+,d0
        swap    d0
        move.w  (a3)+,d0
        bsr     dsp_send
        tst.b   dsp_on
        beq     .none
        cmp.l   a4,a3
        blo.s   .word
.none   movem.l (sp)+,a3-a4
        endc
        rts

; Give it back.
dsp_close:
        tst.b   dsp_locked
        beq.s   .none
        sf      dsp_locked
        XBIOS   105,2                   ; Dsp_Unlock
.none   rts

; d0 = a word for the DSP.  If it does not take it, `dsp_on` is off from then on.
; Keeps everything.
dsp_send:
        move.l  d1,-(sp)
        moveq   #-1,d1
.wait   btst    #1,HOST_STATUS.w
        dbne    d1,.wait
        beq.s   .dead
        move.l  d0,HOST_LONG.w
        move.l  (sp)+,d1
        rts
.dead   sf      dsp_on
        move.l  (sp)+,d1
        rts
