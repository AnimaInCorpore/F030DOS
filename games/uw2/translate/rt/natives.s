; Functions of Borland's library written for the MC68030.  A native finds its first
; argument word at -2(a6), the next at -4(a6): a long argument is one at -4(a6).

; DOS: N_LXMUL@ 0x14A2B, 0x14E7B.  dx:ax = dx:ax * cx:bx
n_lmul: move.w  d3,d6
        swap    d6
        move.w  d0,d6
        move.w  d2,d7
        swap    d7
        move.w  d1,d7
        mulu.l  d7,d6
        move.w  d6,d0
        swap    d6
        move.w  d6,d3
        rts

; DOS: F_LDIV@ 0x14A45, F_LUDIV@ 0x14A4C, F_LMOD@ 0x14A54, F_LUMOD@ 0x14A5C
n_ldiv: move.l  -4(a6),d6
        divs.l  -8(a6),d6
        bra.s   long8
n_ludiv: move.l -4(a6),d6
        divu.l  -8(a6),d6
        bra.s   long8
n_lmod: move.l  -4(a6),d7
        divsl.l -8(a6),d6:d7
        bra.s   long8
n_lumod: move.l -4(a6),d7
        divul.l -8(a6),d6:d7
long8:  subq.l  #8,a6
        move.w  d6,d0
        swap    d6
        move.w  d6,d3
        rts

; DOS: N_LXLSH@ 0x14AF3, N_LXRSH@ 0x14B14, N_LXURSH@ 0x14B34.  dx:ax by cl
n_lshl: move.w  d3,d6
        swap    d6
        move.w  d0,d6
        lsl.l   d2,d6
        move.w  d6,d0
        swap    d6
        move.w  d6,d3
        rts
n_lsar: move.w  d3,d6
        swap    d6
        move.w  d0,d6
        asr.l   d2,d6
        move.w  d6,d0
        swap    d6
        move.w  d6,d3
        rts
n_lshr: move.w  d3,d6
        swap    d6
        move.w  d0,d6
        lsr.l   d2,d6
        move.w  d6,d0
        swap    d6
        move.w  d6,d3
        rts
