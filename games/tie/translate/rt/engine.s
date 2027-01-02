; IMUSE.ENG's own stack.  Its timer interrupt works there; the two functions are called for their effect on esp, so
; they are written by hand, in both builds.  N/A - platform replacement for the change of ss:esp.

ENGINE equ $229038              ; where the game loads it: translate/drivers.py

; IMUSE.ENG+2158: onto it.  What the caller's stack was stands in the engine's data.
F_12b190:
 move.l d0,(-4-(ENGINE+$7e60),a5)
 move.w #$168,(-2-(ENGINE+$7e58),a5)
 move.l a5,d7
 sub.l a6,d7
 move.l d7,(-4-(ENGINE+$7e5c),a5)
 lea (-(ENGINE+$8664),a5),a6
 rts

; IMUSE.ENG+217a: back
F_12b1b2:
 move.l d0,(-4-(ENGINE+$7e60),a5)
 movea.l a5,a6
 suba.l (-4-(ENGINE+$7e5c),a5),a6
 rts
