; Comanche's high-detail terrain on the DSP56001. The host side is
; src/terrdsp.s; the design and the figures are in docs/DSP-EXECUTION-PLAN.md,
; "2026-12-25: the terrain on the DSP".
;
; It produces what render_terrain_ring (src/render.s) produces: the same map
; cells, page rows, horizon test, spans and archived horizons. The work is
; split where the data is:
;
;   the DSP    walks a ring's 192 positions and rules out the samples that
;              cannot rise above their column's horizon, with a 128x128 map of
;              the highest cell in each 8x8 block. For the others it sends the
;              address of the cell, gets the cell back, projects it, tests it,
;              keeps the horizon, and returns the clipped spans.
;   the 68030  reads the cells and paints the spans.
;
; It runs one ring behind: while the 68030 answers ring b's addresses, the DSP
; projects ring b-1 and rules out samples of ring b+1.
;
; Both lists go out by interrupt while the DSP computes. A list alternates an
; HCR value with the data word it goes with, and the two-word fast interrupt
; writes both. The last pair's HCR value switches the transmit interrupt off,
; so a list ends itself.
;
; The archive - the horizon as each ring left it - is 250 rows of 192 bytes,
; and an object reads one row of it. So it stays here, as a log: a word per
; ring with the number of columns that rose, then one word for each of them,
; row << 16 | the column's address in HZ. From LOGROW columns on the ring is
; stored as its finished row, two columns a word. The 68030 asks for the rows
; it wants after the frame, nearest first, and the log is replayed up to each.
; Rings that no longer fit send their row with their results, as the last ring
; always does.
;
; The kernel is Dsp_ExecBoot's 512 words of internal P memory. A new map or a
; new depth table boots it again. The host sends, in this order:
;   once       the 33 words of Y:$00..$20, the 16384 words of the block map,
;              and M, C1, C0 for each of the 250 rings
;   per frame  0, the page bias << 8, the tables HI1 to LIM (Y:$0100..$067F),
;              and 8 position words for each ring
;   after it   for each row wanted, how many rings to go on: 1 for ring 0 or
;              for the ring after the last one asked for
; It answers the boot with HELLO; a frame with ring b's address list (count,
; addresses) followed by ring b-1's results (count, + $8000 if a row follows
; the spans; spans; row); and a request with the row's 96 words.

HELLO   equ     $544452                 ; "TDR"
PBC     equ     $ffe0
HCR     equ     $ffe8
HSR     equ     $ffe9
HRX     equ     $ffeb
HTX     equ     $ffeb
BCR     equ     $fffe
IPR     equ     $ffff

RINGS   equ     250
COLS    equ     192

; --- Y internal: short-addressed constants and variables, then the horizon
BIAS8   equ     $00             ; page bias << 8
K48     equ     $01
M       equ     $02             ; ring constants, cull ring
CC1     equ     $03
CC0     equ     $04
MASKX   equ     $05
MASKY   equ     $06
MASKH   equ     $07
MASKC   equ     $08
C254    equ     $09
ONE     equ     $0a
K17     equ     $0b
MASKB   equ     $0c
MAPB    equ     $0d             ; 68030 address of the packed map
K8000   equ     $0e
UM      equ     $0f             ; ring constants, update ring
UC1     equ     $10
UC0     equ     $11
HON     equ     $12             ; HCR: receive and transmit interrupts
HLAST   equ     $13             ; HCR: receive only - ends a list
FRMP    equ     $14
RSTC    equ     $15
RSTU    equ     $16
COLP    equ     $17             ; survivors of ring b-1: columns, count, cells
NP      equ     $18
CELP    equ     $19
COLN    equ     $1a             ; the same for ring b
NN      equ     $1b
CELN    equ     $1c
ENDS1   equ     $1d             ; the control word that ended list 1 / list 2,
ENDS2   equ     $1e             ; to reopen: S1 and S2 at the start
PALY    equ     $1f             ; PAL
K80     equ     $20             ; the last of the words sent at the start
LOGP    equ     $21             ; the log's end
SPARE   equ     $22             ; what has to be free behind it to keep a ring:
                                ; its row, and what the next writes before it
                                ; is found not to fit

HZ      equ     $40             ; 192 horizons, one per column

; --- Y external. The column tables follow HZ at the same distance, and LIM
; follows ROW at that distance too. A span's address is ROW[row] + COL[column].
; A longer span than LIM[row] goes out as rows + 48: the 68030 writes the others,
; 48 rows at most, straight down.
HI1     equ     $0100           ; the highest page row on the surface, + 1
LO      equ     $01c0           ; the lowest
TOP     equ     $0280           ; the entry of ROW for page row -1
COL     equ     $0340
PAL     equ     $0400           ; RGB565
ROW     equ     $0500           ; per screen row
LIM     equ     $05c0
RST     equ     $0680           ; per ring: M, C1, C0
XX      equ     $0970
YY      equ     $0a30
COLA    equ     $0af0
COLB    equ     $0bb0
CELA    equ     $0c70
CELB    equ     $0d30
S1      equ     $0df0           ; count, addresses
S2      equ     $0f80           ; count, spans, a finished row
LOG     equ     $1350           ; it grows into what cull has read of FRM
FRM     equ     $3830           ; per ring: x, dx, y, dy as 48-bit pairs
LOGROW  equ     96

        org     p:$0
        jmp     <main

        org     p:$20
        movep   x:<<HRX,y:(r6)+         ; host receive data
        nop
        movep   y:(r7)+,x:<<HCR         ; host transmit data: the control word
        movep   y:(r7)+,x:<<HTX         ; first, so a list's last word is final

        org     p:$40
main
        movep   #0,x:<<BCR
        movep   #1,x:<<PBC
        movep   #$0c00,x:<<IPR
        movep   #0,x:<<HCR
        move    #>-1,m0
        move    m0,m1
        move    m0,m3
        move    m0,m4
        move    m0,m5
        move    m0,m6
        move    m0,m7
        move    #>16383,m2

        movep   #HELLO,x:<<HTX

        ; every control slot of the transmit lists says "go on"
        move    #3,n0
        move    #S1,r0
        do      #LOG-S1,_fill
        move    n0,y:(r0)+
_fill

        ; Y:$00..$20, in the order of the equates above
        move    #BIAS8,r0
        move    #<K80+1,n0
        jsr     <get
        ; the block map, the whole of X memory
        move    #0,r0
        move    #>16384,x0
        do      x0,_coarse
        jclr    #0,x:<<HSR,*
        movep   x:<<HRX,x:(r0)+
_coarse
        move    #RST,r0
        move    #>RINGS*3,n0
        jsr     <get
        jmp     <rows                    ; and wait for the first frame

; ---------------------------------------------------------------- one frame
frame
        move    #BIAS8,r0
        move    #1,n0
        jsr     <get
        move    #HI1,r0
        move    #>RST-HI1,n0
        jsr     <get
        move    #FRM,r0
        move    #>RINGS*8,n0
        jsr     <get
        clr     a       #HZ,r0
        rep     #COLS
        move    a1,y:(r0)+
        move    #>FRM,x0
        move    x0,y:<FRMP
        move    #>RST,x0
        move    x0,y:<RSTC
        move    x0,y:<RSTU
        move    #>COLA,x0
        move    x0,y:<COLP
        move    #>COLB,x0
        move    x0,y:<COLN
        move    #>CELA,x0
        move    x0,y:<CELP
        move    #>CELB,x0
        move    x0,y:<CELN
        move    y:<CELN,r6
        move    #>LOG,x0
        move    x0,y:<LOGP
        move    #>1+LOGROW+COLS,x0
        move    x0,y:<SPARE
        movep   #1,x:<<HCR
        andi    #$fc,mr

        jsr     <cull                    ; ring 0 -> S1, COLP, NP

        do      #RINGS,_ring
        ; ring b's list goes out, its cells come in
        ; swap: what cull just filled (P) becomes "ring b" (N)
        move    y:<COLP,x0
        move    y:<COLN,x1
        move    x0,y:<COLN
        move    x1,y:<COLP
        move    y:<CELP,x0
        move    y:<CELN,x1
        move    x0,y:<CELN
        move    x1,y:<CELP
        move    y:<NP,x0
        move    y:<NN,x1
        move    x0,y:<NN
        move    x1,y:<NP
        move    y:<CELN,r6
        move    #S1,r7
        nop
        bset    #1,x:<<HCR

        move    lc,x0                   ; RINGS on the first pass
        move    #>RINGS,a
        cmp     x0,a
        jeq     <_first
        jsr     <update                  ; ring b-1 -> S2
        jset    #1,x:<<HCR,*
        move    #S2,r7
        nop
        bset    #1,x:<<HCR
        jmp     <_free
_first
        jset    #1,x:<<HCR,*
_free                                   ; list 1 is out: its buffer is free
        move    lc,x0
        move    #>1,a
        cmp     x0,a
        jeq     <_nocull
        jsr     <cull
_nocull
        jset    #1,x:<<HCR,*
        move    y:<CELN,a               ; and ring b's cells are all in
        move    y:<NN,x0
        add     x0,a
        move    a1,x0
_lw     move    r6,a
        cmp     x0,a
        jlt     <_lw
        nop
        nop
_ring
        ; the last ring: its cells are complete once the 68030 asks for more
        move    y:<COLN,x0
        move    x0,y:<COLP
        move    y:<CELN,x0
        move    x0,y:<CELP
        move    y:<NN,x0
        move    x0,y:<NP
        clr     a
        move    a1,y:<FRMP              ; no room: its row goes with its results
        jsr     <update
        move    #S2,r7
        nop
        bset    #1,x:<<HCR
        jset    #1,x:<<HCR,*

; ------------------------------------------------- rows of the archive, or 0
rows
        ori     #3,mr
        movep   #0,x:<<HCR
        clr     a       #HZ,r3
        rep     #COLS
        move    a1,y:(r3)+
        move    #LOG,r0
_ask    jclr    #0,x:<<HSR,*
        movep   x:<<HRX,a
        tst     a       y:<K80,y0
        jeq     <frame
        move    y:<MASKC,y1
        move    y:<K8000,x1
        move    #>LOGROW,b
        do      a1,_go
        move    y:(r0)+,a               ; columns that rose in this ring
        tst     a
        jeq     <_next
        cmp     b,a
        jge     <_row
        do      a1,_event
        move    y:(r0)+,x0
        mpy     x0,y0,a         x0,r3   ; >> 16, signed
        and     y1,a
        move    a1,y:(r3)
_event
        jmp     <_next
_row    move    #HZ,r3
        do      #COLS/2,_two
        move    y:(r0)+,x0
        mpy     x0,x1,a                 ; >> 8
        move    a1,y:(r3)+
        tfr     x0,a
        and     y1,a
        move    a1,y:(r3)+
_two
_next   nop
_go
        move    #HZ,r3
        clr     b
        move    y:(r3)+,x0
        do      #COLS/2,_send
        mpy     x0,y0,a         y:(r3)+,b0
        add     b,a             y:(r3)+,x0
        jclr    #1,x:<<HSR,*
        movep   a0,x:<<HTX
_send
        jmp     <_ask

; ----------------------------------------------------------------- cull
; Next ring -> list S1 (count, addresses), columns at COLP, count at NP.
cull
        move    y:<ENDS1,r0             ; reopen the list's last control slot
        move    y:<HON,x0
        move    x0,y:(r0)

        move    y:<RSTC,r5              ; M and C + bias*M, 48 bits
        nop
        move    y:(r5)+,y0
        move    y:(r5)+,b
        move    y:(r5)+,b0
        move    r5,y:<RSTC
        move    y0,y:<M
        move    y:<BIAS8,x0
        mac     x0,y0,b
        move    b1,y:<CC1
        move    b0,y:<CC0

        move    y:<FRMP,r5
        nop
        move    y:(r5)+,a
        move    y:(r5)+,a0
        move    y:(r5)+,x1
        move    y:(r5)+,x0
        move    y:(r5)+,b
        move    y:(r5)+,b0
        move    y:(r5)+,y1
        move    y:(r5)+,y0
        move    r5,y:<FRMP
        move    #XX,r0
        move    #YY,r4
        do      #COLS,_pos
        add     x,a     a1,y:(r0)+
        add     y,b     b1,y:(r4)+
_pos
        move    #XX,r0
        move    #YY,r4
        move    #>-1,n0
        move    #>-1,n4
        move    #HZ,r3
        move    #0,r2
        move    #S1+3,r1
        move    #2,n1
        move    y:<COLP,r5
        move    y:<K17,x1
        move    y:<MASKB,y1
        move    y:(r0)+,x0
        do      #COLS,_cl
        mpy     x0,x1,a         y:(r4)+,b       ; X block, signed
        and     y1,b            a1,x0           ; Y block * 128
        add     x0,b            y:<M,x0
        move    b1,n2
        move    y:<CC1,b
        move    y:<CC0,b0
        move    x:(r2+n2),y0                    ; highest cell << 8
        mac     y0,x0,b         y:(r3)+,a       ; its page row - 1
        cmp     a,b
        jge     <_hit
_cr     move    y:(r0)+,x0
_cl
        move    r5,a
        move    y:<COLP,x0
        sub     x0,a
        move    a1,y:<NP
        move    a1,y:S1+1
        move    (r1)-                           ; the last word's control slot
        move    (r1)-
        move    (r1)-
        move    y:<HLAST,x0
        move    x0,y:(r1)
        move    r1,y:<ENDS1
        rts

_hit    move    y:(r0+n0),x0
        move    #$10,y0                         ; 2^-3
        mpy     x0,y0,a         y:(r4+n4),x0
        mpy     x0,y0,b         y:<MASKX,x0
        and     x0,a            y:<MASKY,x0
        and     x0,b            a1,x0
        add     x0,b            y:<MAPB,x0
        add     x0,b            r3,y:(r5)+
        move    b1,y:(r1)+n1
        jmp     <_cr

; --------------------------------------------------------------- update
; Ring b-1's cells -> horizon, log, and list S2 (count, spans, perhaps a row).
update
        move    y:<ENDS2,r0
        move    y:<HON,x0
        move    x0,y:(r0)
        move    y:<RSTU,r5
        nop
        move    y:(r5)+,x0
        move    x0,y:<UM
        move    y:(r5)+,x0
        move    x0,y:<UC1
        move    y:(r5)+,x0
        move    x0,y:<UC0
        move    r5,y:<RSTU
        move    #S2+3,r1
        move    #2,n1
        move    #>-1,n4
        move    #HI1-HZ,n3
        move    y:<LOGP,r5
        move    y:<NP,a
        tst     a               y:(r5)+,x0      ; past the count's place
        jeq     <_upd
        move    y:<COLP,r0
        move    y:<CELP,r4
        move    y:<BIAS8,y1
        move    y:<MASKH,x1
        move    y:<UM,y0
        move    y:<UC1,b
        move    y:<UC0,b0
        move    y:(r4)+,a
        do      y:<NP,_upd
        add     y1,a            y:(r0)+,r3
        and     x1,a
        tfr     b,a             a1,x0
        mac     x0,y0,a         y:-(r3),x0      ; page row - 1 against the horizon
        cmp     x0,a
        jge     <_vis
_nx     move    y:(r4)+,a
_upd
        move    r1,a                    ; four list words a span
        move    #>S2+3,x0
        sub     x0,a
        asr     a
        asr     a
        move    a1,x1
        move    y:<LOGP,b
        move    b1,r3
        move    r5,a
        move    b1,x0
        sub     x0,a            y:<ONE,x0
        sub     x0,a            y:<SPARE,x0
        add     x0,b            y:<FRMP,x0
        cmp     x0,b            a1,y:(r3)+      ; the columns that rose
        jge     <_full
        move    #>LOGROW,x0
        cmp     x0,a            r1,r0
        jlt     <_short
        move    r3,r1                   ; as a row instead
        move    #1,n1
        jsr     <putrow
        move    r1,r5
_short  move    r0,r1
        move    r5,y:<LOGP
        tfr     x1,a
        jmp     <_count
_full   move    b1,y:<SPARE             ; nor does any later ring fit
        jsr     <putrow
        tfr     x1,a            y:<K8000,x0
        add     x0,a
_count  move    a1,y:S2+1
        move    (r1)-                   ; the last word's control slot
        move    (r1)-
        move    (r1)-
        move    y:<HLAST,x0
        move    x0,y:(r1)
        move    r1,y:<ENDS2
        rts

; p, the span's end, is the page row the sample reaches; it covers [h, p), h
; the old horizon. All limits are kept as ends, one above the row they name.
_vis    move    a1,x1                           ; p - 1
        move    y:<C254,a
        cmp     x1,a            y:<ONE,y1
        tgt     x1,a
        add     y1,a            r3,b0           ; p; HZ + column
        move    y:<K8000,y1
        move    a1,x1
        mac     x1,y1,b         a1,y:(r3)+n3    ; the new horizon
        move    b0,y:(r5)+                      ; the log: p << 16 | HZ + column
        move    y:(r3)+n3,y1                    ; HI1
        cmp     y1,a
        tgt     y1,a
        tfr     x0,b            y:(r3)+n3,y1    ; LO
        cmp     y1,b            a1,x1           ; the end drawn
        tlt     y1,b
        sub     b,a             y:(r3)+n3,b     ; TOP
        jle     <_none
        sub     x1,b            y:(r3),y1       ; COL
        move    b1,r3
        move    a1,x0                           ; rows
        move    y:(r3)+n3,b                     ; ROW of the top row
        add     y1,b            y:(r3),y1       ; LIM
        cmp     y1,a            y:(r4+n4),y1    ; this cell again
        jgt     <_steps
_colour tfr     y1,a            y:<MASKC,y1
        and     y1,a            y:<PALY,y1
        add     y1,a            y:<K8000,y1
        move    a1,r3
        move    b1,y:(r1)+n1                    ; the top row's address
        move    y:(r3),a0
        mac     -x0,y1,a                        ; (256 - rows) << 16 | colour
        move    a0,y:(r1)+n1
_none
        move    y:<BIAS8,y1
        move    y:<MASKH,x1
        move    y:<UC1,b
        move    y:<UC0,b0
        jmp     <_nx

_steps  move    y:<K48,x1
        add     x1,a
        move    a1,x0
        jmp     <_colour

; N0 words from the host -> Y:(R0), without interrupts.
get
        do      n0,_got
        jclr    #0,x:<<HSR,*
        movep   x:<<HRX,y:(r0)+
_got
        rts

; HZ -> 96 words of two columns each at Y:(R1), in steps of N1.
putrow
        move    #HZ,r3
        move    y:<K80,y0
        clr     b
        move    y:(r3)+,x0
        do      #COLS/2,_arc
        mpy     x0,y0,a         y:(r3)+,b0
        add     b,a             y:(r3)+,x0
        move    a0,y:(r1)+n1
_arc
        rts

        end
