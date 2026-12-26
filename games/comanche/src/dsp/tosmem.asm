; Keep what TOS has in the DSP memory that the terrain kernel overwrites.
;
; TOS leaves the loader behind Dsp_LoadProg and Dsp_ExecProg at P:$7EA9-$7F40,
; which is X:$3EA9-$3F40 on a Falcon: under terrain.asm's block map. Without it
; the next program that calls either of them waits forever. Dsp_ExecBoot does
; not need it, and does not put it back.
;
; src/terrdsp.s boots this twice, before the first kernel and at the end: it
; sends the top 512 words of X memory, then takes 512 words into the same
; place. The first time the 68030 keeps them and sends none; the second time it
; sends them back.

PBC     equ     $ffe0
HSR     equ     $ffe9
HRX     equ     $ffeb
HTX     equ     $ffeb
BCR     equ     $fffe

WORDS   equ     512
TOP     equ     $4000-WORDS

        org     p:$0
        jmp     main

        org     p:$40
main
        movep   #0,x:<<BCR
        movep   #1,x:<<PBC
        move    #>-1,m0
        move    #>TOP,r0
        do      #WORDS,_send
        jclr    #1,x:<<HSR,*
        movep   x:(r0)+,x:<<HTX
_send
        move    #>TOP,r0
        do      #WORDS,_take
        jclr    #0,x:<<HSR,*
        movep   x:<<HRX,x:(r0)+
_take
        jmp     *

        end
