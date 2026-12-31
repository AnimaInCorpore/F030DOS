; Sixteen pixels of a byte each to the eight planes: shared by the film player and the translated
; game (translate/rt/falcon).  Target: MC68030, vasm Motorola syntax.  No DOS counterpart.

        macro   EXCHANGE                ; shift, mask, x, y: x's low bits, y's high ones
        move.l  \4,d4
        lsr.l   #\1,d4
        eor.l   \3,d4
        and.l   \2,d4
        eor.l   d4,\3
        ifeq    \1-1
        add.l   d4,d4
        else
        lsl.l   #\1,d4
        endc
        eor.l   d4,\4
        endm

        macro   HALVES                  ; x's low word, y's high one
        swap    \2
        move.w  \1,d4
        move.w  \2,\1
        move.w  d4,\2
        swap    \2
        endm

        macro   PLANAR                  ; sixteen pixels, a byte each in d0-d3, to planes in
                                        ; d1, d3, d0, d2; d5 to d7 are the masks, d4 is lost
        EXCHANGE 4,d5,d0,d1
        EXCHANGE 4,d5,d2,d3
        EXCHANGE 8,#$00ff00ff,d0,d2
        EXCHANGE 8,#$00ff00ff,d1,d3
        EXCHANGE 1,d7,d0,d2
        EXCHANGE 1,d7,d1,d3
        HALVES  d2,d0
        HALVES  d3,d1
        EXCHANGE 2,d6,d2,d0
        EXCHANGE 2,d6,d3,d1
        endm
