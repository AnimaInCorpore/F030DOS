; Target artefact, no DOS counterpart: the DSP's side of work/send_trial.py.  It keeps lists of words and
; sends one when it is asked.  A command is two words, address and count; a count below 0 loads that many.
HSR     equ     $ffe9
HTX     equ     $ffeb
        org     p:0
        jmp     <start
        org     p:$40
start   movep   #0,x:$fffe
        movep   #1,x:$ffe0
next    jclr    #0,x:HSR,*
        movep   x:HTX,r0
        jclr    #0,x:HSR,*
        movep   x:HTX,a
        tst     a
        jmi     <load
        do      a1,sent
        jclr    #1,x:HSR,*
        movep   y:(r0)+,x:HTX
sent
        jmp     <next
load    neg     a
        do      a1,got
        jclr    #0,x:HSR,*
        movep   x:HTX,y:(r0)+
got
        jmp     <next
        end
