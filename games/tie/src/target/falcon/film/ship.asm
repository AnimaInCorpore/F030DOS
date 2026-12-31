; The Tech Room's ship on the DSP: a model, turned and lit, to pixels in the
; display's planes.  Target: DSP56001 at 32 MHz with the Falcon's 32K words.
; Records: tech.md#view, #dsp; flight.md for everything under a mesh.
;
; dsp.s on the 68030 compiles a SHIP record to what is under "the model" and
; loads it, sends the angles of each picture and takes its lines.  Each routine
; here is the one of the same name in ship.s or scan.s, which are the same thing
; for the 68030 and draw where there is no DSP; what they say of the original holds
; here.
;
; To the DSP: how many words, where to (0 X, 1 Y, 2 P), the address, the words;
; or 0 and a picture, 15 words: the ship's axes in the view, 1.15 * 256; the
; light in the model, the same; the eye in the model, * 256.
; From the DSP, when it begins: "TIE".  Then for each of the VIEW_H lines: 256 * its first group of sixteen
; pixels + how many, or 0; then for each group a word with a bit for each pixel
; that is the ship's and, if there is one, the eight words for the display.  The
; host tests the port before the first word of a line and of each group; the
; eight behind it come faster than it can read them.
;
; Numbers are integers in 24 bits; what has 16 bits in the original and has to
; run over like that, light above all, is held 256 times as large.  Upper words
; of accumulators go through a1 and b1 where they may run over: a and b limit.

        opt     mu,nohdr,nomd,nointr

M_PBC           equ     $ffe0
M_HSR           equ     $ffe9
M_HRX           equ     $ffeb
M_HTX           equ     $ffeb
M_BCR           equ     $fffe

VIEW_W          equ     147             ; [D4C1E]
VIEW_H          equ     170             ; [D4C20]
VIEW_CX         equ     73
VIEW_CY         equ     55
CHUNKY_X        equ     3               ; the window's first pixel in its group
ASPECT          equ     $745d00         ; [EB72C] * 128

; ------------------------------------------------------------------ the memory
; X:$0000-$3fff is P:$4000-$7fff, Y:$0000-$3fff is P:$0000-$3fff; TOS has its
; loader at X:$3ea9.  dsp.s and work/ship_dsp.mjs know the ones that are loaded.

RAW             equ     $0100           ; X: the ramps' bytes, from 128 before them on
RAMPS           equ     $0600           ; X: 64 ramps, 18 words each: as places in CODES; the last is where it is in RAW
RAMP_RAW        equ     17
ROWS            equ     $0a80           ; X: the edges that begin on each line
STACK           equ     $0b30           ; X
SURFACES        equ     $0100           ; Y: at most 50
CODES           equ     $0c00           ; L: two for each colour: a bit for each plane and
                                        ; one for the pixel; Y of the second: 2^23 / n
CLEAR           equ     CODES+512       ; no pixel
SLOTS           equ     $0e10           ; L: at most 224
MARKS           equ     $0ef0           ; L: at most 248
NO_EDGE         equ     $0fe8           ; L: behind the last one
NO_POINT        equ     $0fec           ; L
VERTICES        equ     $1000           ; L: at most 110
THIN_P          equ     VERTICES+110*4
THIN_Q          equ     VERTICES+111*4
LOOSE           equ     VERTICES+112*4  ; 16
EDGES           equ     $1200           ; L: at most 128
RECORDS         equ     $1400           ; L
RECORDS_END     equ     $1b80
MODEL           equ     $1b88           ; L; behind it the edges' points
TRACKS_END      equ     $3ea0-VIEW_H-2

; --- the model, all of it L: X, Y
; a node's address, bit 23: it is a mesh
; a node: its plane's normal * 128, place * 256, three times; seen from its
; front, the first, the second
; a mesh
M_POINTS        equ     0               ; how many, their places and normals * 256
M_EDGES         equ     1               ; how many
M_SIDES         equ     2               ; how many, the faces
M_TREE          equ     3               ; the first face of its tree
; a face
F_NORMAL        equ     0               ; X, * 256
F_MARK          equ     0               ; Y: what is painted on it, or 0
F_COLOUR        equ     1               ; Y: its colour if it is smooth, or its byte for no light in RAW
F_FLAGS         equ     2               ; Y
F_VERTEX        equ     3               ; X: the vertex that `front` takes
F_LIST          equ     3               ; Y: its corners: vertex, edge; the first two vertices again.  A line: vertex, edge; vertex, width
F_FACING        equ     4               ; X: bit 0: from its front, 2: it is drawn
F_COUNT         equ     4               ; Y: how many corners
F_NEAR          equ     5               ; X: before it in the tree if its front is seen; Y: behind it
F_SIZE          equ     6
B_BACK          equ     0               ; it has one
B_SMOOTH        equ     1               ; lit by vertices
B_FLAT          equ     2               ; but its colour is no ramp
B_SIGNED        equ     3               ; dark can be less than nothing
; what is painted on a face: Y: how many shapes; for each: its colour on a smooth
; face, its byte in RAW on another one; X: what is taken off that; then for each:
; how far it can be seen, corners; width of a line; for each corner: its place in
; the face's list, * 2^18 how many 32nds towards the one before; X: towards the
; one behind it
; a colour: a ramp in RAMPS, or COLOUR_FLAT and a place in CODES
COLOUR_FLAT     equ     $800000

; --- a picture
; a vertex
V_XY            equ     0
V_ZS            equ     1               ; z, light * 256: -1 if it is not known yet
V_PLACE         equ     2               ; in the picture
V_NORMAL        equ     3               ; X: where it is
; an edge of a mesh: flight.md#edges
E_KNOWN         equ     0               ; X: 1 right of the window, 2 left, 4 above or below, 8 in it, 32 traced; Y: its record or 0
E_WIDE          equ     1               ; 1 right or -1, how much
E_HIGH          equ     2               ; 1 down or -1, how much
E_ENDS          equ     3
E_SIZE          equ     4
; an edge for the scan: flight.md#edge-records
R_NEXT          equ     0               ; the next one, its next point; 0: it has ended
R_X             equ     1               ; on this line: x * 256, light * 256
R_SURFACE       equ     2               ; 0: a mark; the face or the mark's record
R_SECOND        equ     3               ; the other face or 0, a mark's shape; its partner
R_SIZE          equ     4
; a face of a surface, in the order in which they are drawn: the line on which it
; is open, its colour

; a surface, Y only
SF_COUNT        equ     0               ; open faces
SF_FACE         equ     1               ; the first of them
SF_EDGE         equ     2               ; the edge where it began
SF_NEXT         equ     3               ; the next surface that is open behind it
SF_END          equ     4               ; behind its last face
SF_SIZE         equ     5
; what is painted on one face
K_SURFACE       equ     0               ; its surface, its slot
K_TOP           equ     1               ; the next record, the first open shape
K_OWN           equ     2               ; the face's own colour, 1; then for each shape: its colour, whether it is open

; ----------------------------------------------------------- internal variables

        org     x:$0000
c_0             dc      0
c_1             dc      1
c_least         dc      $800001
c_ended         dc      $800000
c_15            dc      $008000         ; a number * 2^-8 or 2^16
c_w             dc      VIEW_W
c_h             dc      VIEW_H
c_7e            dc      $7e0000
c_ff            dc      $0000ff
c_10            dc      $000010
; $0a, $0b: L
        org     x:$0010
c_80            dc      $000080
c_clear         dc      CLEAR
c_pixels        dc      LINE+16+CHUNKY_X
c_high          dc      $ffff00
place           ds      3               ; of the ship in the view: loaded
root            ds      1               ; its tree: loaded
c_100           dc      $000100
        org     x:$001f
tracks_at       ds      1               ; behind the model: loaded

        org     l:$000a
c_round         dc      $000000800000
c_half          dc      $000000008000
half0           ds      1
half1           ds      1
tr_long         ds      1
dither          dc      0               ; 0, $800000 on every second line
        org     l:$0019
lamp            ds      6               ; the light, and turned round

; of the scan
        org     x:$0020
line            ds      1
active          ds      1               ; as R_NEXT of an edge before the first
row_at          ds      1
from            ds      1
to              ds      1
first           ds      1
run_n           ds      1
run_from        ds      1
run_right       ds      1
groups          ds      1
marks_open      ds      1
half2           ds      1
sw_way          ds      1
sw_n            ds      1
sw_light        ds      1
sw_step         ds      1
sw_err          ds      1
mark_top        ds      1

; of the faces and edges, in the same place
        org     x:$0020
surface_now     ds      1
slot_now        ds      1
record_free     ds      1
track_free      ds      1
face_now        ds      1
lamp_now        ds      1
smooth          ds      1
level           ds      1
facing          ds      1
beyond          ds      1
left_of         ds      1
in_it           ds      1
seen_any        ds      1
tr_high         ds      1
tr_wide         ds      1
tr_right        ds      1
tr_down         ds      1
tr_a            ds      1               ; the light at both ends
tr_b            ds      1
tr_step         ds      1
tr_steep        ds      1
tr_slope        ds      1               ; 24.8
tr_top          ds      1
tr_n            ds      1
tr_x            ds      1
tr_l            ds      1
tr_s            ds      1
tr_r            ds      1
tr_surface      ds      1
tr_first        ds      1
tr_second       ds      1
mesh_now        ds      1

        org     x:$0040
turned          ds      3
eye             ds      3

        org     y:$0000
mat7            dsm     9               ; the ship's axes in the view, * 128
        org     y:$0010
mat8            dsm     9               ; and * 256
        org     y:$001f
mark_free       ds      1
        org     y:$0020
planes          ds      9
; a line of some width
th_w            ds      1
th_a            ds      1               ; line_lights
th_b            ds      1
th_half         ds      1
th_light        ds      1
th_side         ds      1
th_step         ds      1
; what is painted
mk_at           ds      1
mk_left         ds      1
mk_n            ds      1
mk_width        ds      1
fp_x            ds      1
fp_y            ds      1
fp_upper        ds      1
fp_end          ds      1
fp_right        ds      1
        org     y:$0040
; the pixels of a line as places in CODES, with room for a group on both sides
LINE            ds      192

; ==================================================================== commands

; No interrupt is ever let in, so the program begins where their vectors would be.
; What the internal memory has room for is what is done for each line, each run
; and each pixel.

        org     p:$0000
start   movep   #1,x:<<M_PBC
        movep   #0,x:<<M_BCR
        ori     #3,mr
        movep   #>$544945,x:<<M_HTX     ; "TIE": dsp.s wants to see that it runs
main    jsr     <get
        tst     a
        jeq     <draw
        move    a1,x1
        jsr     <get
        move    a1,x0
        jsr     <get
        move    a1,r0
        jset    #0,x0,load_y
        jset    #1,x0,load_p
        do      x1,loaded_x
        jclr    #0,x:<<M_HSR,*
        movep   x:<<M_HRX,x:(r0)+
loaded_x
        jmp     <main
load_y  do      x1,loaded_y
        jclr    #0,x:<<M_HSR,*
        movep   x:<<M_HRX,y:(r0)+
loaded_y
        jmp     <main
load_p  do      x1,loaded_p
        jclr    #0,x:<<M_HSR,*
        movep   x:<<M_HRX,p:(r0)+
loaded_p
        jmp     <main

get     jclr    #0,x:<<M_HSR,*
        movep   x:<<M_HRX,a
        rts

; ==================================================================== the scan

; DOS: 0x626C0, 0x627F1; record: flight.md#scan
; r5 = the first open surface or 0, r7 = the edge, r3 = its surface, r1 = its
; first face; n1 = 1.
scan    clr     a       #ROWS,r0
        move    a1,x:<line
        move    a1,y:<dither
        move    a1,x:<marks_open
        move    r0,x:<row_at
        move    #NO_EDGE,r0
        move    #1,n1
        move    r0,x:<active

; The next line's edges in order, see scan.s.  r7 = the one before, x0 = its x.
sl      move    #active,r7
        move    x:<c_least,x0
        move    x:<active,r0
        nop
ad      move    y:(r0),r1
        move    x:(r0)+,r2
        move    l:(r1)+,ab
        cmp     x0,a
        jlt     <ad_moved
        move    ab,l:(r0)-
        move    a,x0
        move    r1,y:(r0)
        move    r0,r7
        move    r2,r0
        jmp     <ad

ad_moved
        move    x:<c_ended,x1
        cmp     x1,a    r0,b
        jeq     <ad_ended
        move    r2,x:(r7)               ; out, and in again
        move    l:-(r1),ab              ; b was used
        move    (r1)+
        move    ab,l:(r0)-
        move    #active,r3
        move    r1,y:(r0)
ad_find move    x:(r3),r1
        nop
        move    x:(r1+n1),b
        cmp     a,b
        jgt     <ad_place
        move    r1,r3
        jmp     <ad_find
ad_place
        move    r1,x:(r0)
        move    r0,x:(r3)
        move    r2,r0
        jmp     <ad
ad_ended
        move    #>NO_EDGE+1,x1
        cmp     x1,b
        jeq     <ad_new
        clr     a       (r0)-
        move    r2,x:(r7)
        move    a1,y:(r0)
        move    r2,r0
        jmp     <ad

ad_new  move    x:<row_at,r3
        nop
        move    x:(r3)+,a
        tst     a       r3,x:<row_at
        jeq     <sl_go
nw      move    a1,r0
        move    #active,r3
        move    x:(r0)+,x1
        move    x:(r0)-,a
nw_find move    x:(r3),r1
        nop
        move    x:(r1+n1),b
        cmp     a,b
        jge     <nw_place
        move    r1,r3
        jmp     <nw_find
nw_place
        tfr     x1,a    r1,x:(r0)
        tst     a       r0,x:(r3)
        jne     <nw

sl_go   move    x:<active,r6
        move    x:<c_15,y1
        clr     b       (r6)+
        move    x:(r6)-,x0
        mpy     x0,y1,a x:<c_w,x1
        tmi     b,a
        cmp     x1,a    a1,x:<from
        jge     <sl_none
        move    x:<c_pixels,x0
        add     x0,a    a1,x:<first
        move    a1,r4
        move    x:<c_clear,x0
        move    (r4)-
        rep     #15
        move    x0,y:(r4)-
        move    #0,r5

; An edge.
ev      move    r6,r7
        move    (r6)+
        move    x:(r6)+,x0
        mpy     x0,y1,a l:(r6)+,x
        move    x:<c_w,y0
        cmp     y0,a    x1,r3
        jge     <ev_right
        move    a1,x:<to
        tfr     x1,a    x0,r1
        tst     a       y:(r3),b
        jeq     <ev_mark
        tst     b       x:<line,y0
        jeq     <ev_fresh
        move    x:<c_1,x1
        cmp     x1,b    x:(r1),a
        jne     <ev_many
        cmp     y0,a    x:(r6),b
        jne     <ev_more
        tst     b       x:<c_least,x0   ; it was the only one
        jeq     <ev_leave
        move    x0,x:(r1)
        move    b1,r1                   ; and the other one begins
        jsr     <seen_run
        move    x:<line,y0
        move    y0,x:(r1)
ev_show move    (r3)+
        move    r1,y:(r3)+
        move    r7,y:(r3)
ev_next move    x:(r7),r6
        move    x:<c_15,y1
        jmp     <ev

; DOS: 0x63CD0, 0x64668; record: flight.md#scan, #order
; The surface ends.  If it was the first, the next one is seen.
ev_leave
        clr     a       x0,x:(r1)
ev_left move    a1,y:(r3)
        move    r3,x1
        move    r5,b
        cmp     x1,b    #SF_NEXT,n3
        jne     <ev_under
        jsr     <run_here
        move    y:(r3+n3),r5
        jmp     <ev_next
ev_under
        move    r5,r2
        move    #SF_NEXT,n2
eu_find move    r2,r0
        move    y:(r2+n2),r2
        move    r2,b
        cmp     x1,b    #SF_NEXT,n0
        jne     <eu_find
        move    y:(r3+n3),r2
        move    r2,y:(r0+n0)
        jmp     <ev_next

; DOS: 0x63E78; record: flight.md#scan
; None of its faces was open: the surface begins.
ev_fresh
        move    x:(r6),b
        tst     b       #>1,a
        jeq     <fr_one
        move    b1,r2
        move    r1,x0
        cmp     x0,b    y0,x:(r2)
        move    #>2,a
        jge     <fr_one
        move    y0,x:(r1)
        move    r2,r1
        nop
fr_one  move    y0,x:(r1)
        move    a1,y:(r3)+
        move    r1,y:(r3)+
        move    r7,y:(r3)+
        move    r5,b
        tst     b       r3,a
        jeq     <en_first
        move    #>SF_NEXT,x1
        sub     x1,a
        cmp     a,b     a1,x0           ; what is seen, and this one
        jgt     <en_front
        move    #SF_NEXT,n2
        move    r5,r2
en_find move    r2,r0
        move    y:(r2+n2),r2
        move    r2,b
        tst     b       #SF_NEXT,n0
        jeq     <en_place
        cmp     x0,b
        jlt     <en_find
en_place
        move    r2,y:(r3)
        move    x0,y:(r0+n0)
        jmp     <ev_next
en_front
        move    b1,y:(r3)
        move    x0,r3
        jsr     <run_partner
        move    r3,r5
        jmp     <ev_next
en_first
        move    b1,y:(r3)
        move    r3,r5
        move    x:<from,x0
        move    x:<to,b
        sub     x0,b    x:<c_pixels,a
        move    #SF_NEXT,n5
        jle     <en_none
        add     x0,a    x:<to,x1
        move    a1,r4
        move    x:<c_clear,x0
        rep     b1
        move    x0,y:(r4)+
        move    x1,x:<from
en_none move    (r5)-n5
        jmp     <ev_next

; ----------------------------------------------------------------- to the host

; Target artefact: a line's pixels as words for the display, and whether there
; is one.  Each byte of a colour's CODES has a bit of a plane; eight pixels go
; into the accumulators, then the bytes p of the first eight of a group come
; together with the bytes q of the others.
MERGE   macro                           ; x0 = p2 p1 p0, x1 = q2 q1 q0, y1 = $ff: p0 q0, p1 q1, p2 q2; what is above is not looked at
        move    x:<c_80,y0
        mpy     x0,y0,a
        tfr     x1,b    a0,a
        and     y1,b    x:<c_15,y0
        add     b,a
        mpy     x1,y0,a a1,y:(r6)+
        eor     x0,a
        and     y1,a
        eor     x0,a
        mpy     x0,y0,b a1,y:(r6)+
        move    x:<c_80,y0
        mpy     x1,y0,a b1,x0
        eor     x0,a
        and     y1,a
        eor     x0,a
        move    a1,y:(r6)+
        endm

sl_end  move    x:<from,a
        move    x:<first,x1
        cmp     x1,a    x:<c_pixels,x0
        jle     <sl_none
        add     x0,a    x:<c_clear,x0
        move    a1,r4                   ; behind the last
        move    #>$080000,y0            ; / 16
        rep     #15
        move    x0,y:(r4)+
        move    #>CHUNKY_X,a
        add     x1,a    x:<from,b
        move    a1,x0
        mpy     x0,y0,a #>CHUNKY_X-1,x0
        add     x0,b    a1,x0           ; its first group
        move    b1,x1
        mpy     x1,y0,b #>$000008,y0
        move    b1,b
        sub     x0,b    x:<c_1,x1
        add     x1,b    x:<c_80,y1
        mpy     x0,y0,a b1,x:<groups
        move    a0,a
        move    #>LINE+16,x1
        add     x1,a
        move    a1,r4
        mpy     x0,y1,a x:<groups,x1
        move    a0,a
        add     x1,a    y:(r4)+,r0
        jclr    #1,x:<<M_HSR,*
        movep   a1,x:<<M_HTX

        do      x:<groups,cp_sent
        clr     a       #planes,r6
        clr     b
        do      #4,cp_first
        asl     a       y:(r4)+,r1
        asl     b       l:(r0)+,x
        add     x,a     x:(r0),y1
        add     y1,b    y:(r4)+,r0
        asl     a
        asl     b       l:(r1)+,x
        add     x,a     x:(r1),y1
        add     y1,b
cp_first
        move    a10,l:<half0
        clr     a       b1,x:<half2
        clr     b
        do      #4,cp_second
        asl     a       y:(r4)+,r1
        asl     b       l:(r0)+,x
        add     x,a     x:(r0),y1
        add     y1,b    y:(r4)+,r0
        asl     a
        asl     b       l:(r1)+,x
        add     x,a     x:(r1),y1
        add     y1,b
cp_second
        move    a10,l:<half1
        move    b1,x1
        move    x:<half2,x0
        move    x:<c_ff,y1
        MERGE                           ; whether there is a pixel, planes 0 and 1
        move    y:<half0,x0
        move    y:<half1,x1
        MERGE                           ; 2 to 4
        move    x:<half0,x0
        move    x:<half1,x1
        MERGE                           ; 5 to 7
        move    #planes,r6
        nop
        move    y:(r6)+,a
        tst     a
        jclr    #1,x:<<M_HSR,*
        movep   a1,x:<<M_HTX
        jeq     <cp_none
        do      #8,cp_none
        jclr    #1,x:<<M_HSR,*
        movep   y:(r6)+,x:<<M_HTX
cp_none nop
        nop
cp_sent
sl_next move    x:<line,a
        move    x:<c_1,x0
        add     x0,a    x:<c_h,x1
        cmp     x1,a    a1,x:<line
        bchg    #23,y:<dither
        jne     <sl
        jmp     <main
sl_none clr     a
        jclr    #1,x:<<M_HSR,*
        movep   a1,x:<<M_HTX
        jmp     <sl_next

; ------------------------------------------------------------------------- runs

; DOS: 0x64088; record: flight.md#runs
; A run of the first surface, r5, from `from` up to `to`; then that is `from`.
; run_here: its light ends at this edge, r7.  run_partner: it does not.
; seen_run: run_here if the edge's surface, r3, is the first.  Keeps r1, r3, r5,
; r7 and n3.
seen_run
        move    r3,x1
        move    r5,b
        cmp     x1,b
        jne     <run_none
run_here
        move    r7,a
        jmp     <run
run_partner
        clr     a
run     move    x:<from,x0
        move    x:<to,b
        sub     x0,b    a1,x:<run_right
        move    #SF_FACE,n5
        jle     <run_none
        move    x:<to,x1
        move    y:(r5+n5),r0
        move    x:<c_pixels,a
        add     x0,a    b1,x:<run_n
        move    a1,r4
        move    y:(r0),a                ; its colour
        tst     a       a1,r6
        jpl     <run_ramp
        move    x1,x:<from
        rep     x:<run_n
        move    a1,y:(r4)+
run_none
        rts
run_ramp
        move    x0,x:<run_from
        move    #SF_EDGE,n5
        move    x1,x:<from
        move    y:(r5+n5),r2
        move    x:<run_right,a
        tst     a       a1,r0
        jeq     <run_search
run_between                             ; r2 = the edge on the left, r0 = on the right
        move    (r2)+
        move    (r0)+
        move    x:(r2),x1
        move    x:<c_15,y0
        mpy     x1,y0,a y:(r2),b
        not     b       x:(r0),x1       ; dark is far along the ramp
        move    x:<c_7e,y1
        and     y1,b    a1,y0
        move    x:<c_15,x0
        mpy     x1,x0,a b1,x0
        move    x:<from,x1
        cmp     x1,a    x:<run_from,b
        jlt     <run_slow               ; it goes on where its light has ended
        sub     y0,b
        jlt     <run_slow               ; it begins before it
        sub     y0,a    #>256,x1        ; the way
        cmp     x1,a    b1,x1
        jge     <run_slow
        lsl     a       y:(r0),b        ; without what is behind the point
        move    a1,n0
        not     b       #CODES+1,r0
        and     y1,b
        move    b1,b
        sub     x0,b    y:(r0+n0),y0
        jeq     <run_even
        tfr     b,a
        abs     a
        move    a1,y1
        mpy     y1,y0,a x:<c_high,y1    ; from pixel to pixel
        and     y1,a    x:<c_10,y1
        move    a1,a
        tst     b
        jpl     <rb_rises
        neg     a
rb_rises
        move    a1,y0
        mpy     x1,y0,b
        asr     b
        move    b0,b
        add     x0,b
        mpy     y0,y1,a b1,x0
        mpy     x0,y1,b a1,y1
        move    a0,y0

; r4 = the first pixel, r6 = the ramp, b = its light, y = what that changes from
; pixel to pixel, both / 2048 with 24 bits behind the point.  A pixel comes a
; turn late.
run_dither
        move    l:<dither,a
        move    (r4)-
        move    x:<c_0,x1
        move    r4,r2
        move    y:(r4),r0
        do      x:<run_n,rd_end
        add     b,a     x:(r6+n6),x0
        add     y,b     a1,n6
        and     x1,a    x0,y:(r4)+
rd_end
        move    x:(r6+n6),x0
        move    x0,y:(r4)
        move    r0,y:(r2)
        rts

; Even light, x0: one colour, or two if it is between.
run_even
        move    #>$07ff00,y1
        tfr     x0,a    x:<c_10,y0
        and     y1,a    x0,b
        jeq     <re_flat
        move    #>$780000,y1
        cmp     y1,b    y0,y1
        jge     <re_flat
        mpy     x0,y1,b x:<c_0,y1
        move    y1,y0
        jmp     <run_dither
re_flat mpy     x0,y0,a
        move    a1,n6
        nop
        move    x:(r6+n6),x0
        rep     x:<run_n
        move    x0,y:(r4)+
        rts

; ============================================================ external program

        org     p:$0200

; The right border, or surfaces that nothing has closed: the last run.
ev_right
        move    y0,x:<to
        move    r5,b
        tst     b
        jeq     <er_closed
        cmp     x1,b    #SF_FACE,n5
        jne     <er_elsewhere
        move    x0,b
        move    y:(r5+n5),x1
        cmp     x1,b    x:(r6),b
        jeq     <er_here
        cmp     x1,b
        jne     <er_elsewhere
er_here jsr     <run_here
        jmp     <er_close
er_elsewhere
        jsr     <run_partner
er_close
        clr     a       #SF_NEXT,n5     ; what is open is closed
er_one  move    a1,y:(r5)
        move    y:(r5+n5),r5
        move    r5,b
        tst     b
        jne     <er_one
er_closed
        move    x:<marks_open,a
        tst     a
        jne     <close_marks
        jmp     <sl_end

; The edge on the right is the one that the left one had last, if that has not
; ended, or the first from here on that the face has.
run_search
        move    #R_SECOND,n2
        nop
        move    y:(r2+n2),a
        tst     a       a1,r0
        jeq     <rs_look
        nop
        move    y:(r0),b
        tst     b
        jne     <run_between
rs_look move    #SF_FACE,n5
        move    #R_SURFACE,n0
        move    y:(r5+n5),y0
        move    r5,y1
        move    r7,r0
        nop
rs_one  move    l:(r0+n0),ab
        cmp     y1,a    x:(r0),x0       ; the next one
        jne     <rs_next
        cmp     y0,b    #R_SECOND,n0
        jeq     <rs_met
        nop
        move    x:(r0+n0),b
        cmp     y0,b    #R_SURFACE,n0
        jeq     <rs_met
rs_next tfr     x0,a    x0,r0
        tst     a
        jne     <rs_one
        move    a1,y:(r2+n2)            ; none: the light stays as it is
        move    (r2)+
        move    x:<c_7e,y1
        move    y:(r2),b
        not     b
        and     y1,b
        move    b1,x0
        jmp     <run_even
rs_met  move    r0,y:(r2+n2)
        jmp     <run_between

; The run goes on where its light has ended, or begins before it: the original
; steps on, out of the ramp if need be.  r2, r0 = where the light of both edges is.
run_slow
        move    x:(r2),x1
        move    x:<c_15,y0
        mpy     x1,y0,a x:(r0),x1
        mpy     x1,y0,b a1,x0
        move    b1,b
        sub     x0,b    x:<run_from,a
        sub     x0,a    b1,x:<sw_way
        move    a1,x:<sw_n
        move    x:<c_7e,y1
        move    y:(r2),a
        not     a       y:(r0),b
        not     b
        and     y1,a
        and     y1,b    a1,x0
        move    b1,b
        sub     x0,b
        jeq     <run_even
        mpy     x0,y0,a b1,x1           ; from here on as whole numbers
        mpy     x1,y0,b a1,x:<sw_light
        move    b1,x:<sw_step
        move    b1,b
        move    x:<sw_way,a
        tst     a
        jeq     <rw_no_way              ; then it is the whole difference
        abs     a
        abs     b       a1,x1
        move    b1,x0
        move    x:<c_1,y0
        jsr     <quotient
        move    x:<sw_step,b
        tst     b       a0,a
        jpl     <rw_rises
        neg     a
rw_rises
        move    x:<sw_way,b
        tst     b
        jpl     <rw_right
        neg     a
rw_right
        move    a1,x:<sw_step
rw_no_way
        move    x:<sw_light,a
        move    x:<sw_n,b
        tst     b       b1,x1
        jle     <rw_there
        move    x:<sw_step,y0
        mpy     x1,y0,b
        asr     b
        move    b0,x0
        add     x0,a
rw_there
        move    a1,x0
        move    #>$001000,y0
        mpy     x0,y0,b x:<sw_step,x1
        mpy     x1,y0,a #RAMP_RAW,n6
        move    a1,y1
        move    a0,y0
        move    x:(r6+n6),x1
        move    l:<dither,a
        do      x:<run_n,rw_end
        add     b,a     #>16,x0
        move    a0,x:<sw_err
        move    a1,a
        cmp     x0,a
        jne     <rw_entry
        move    #>15,a
rw_entry
        add     x1,a    #>CODES,x0
        move    a1,r0
        add     y,b
        move    x:(r0),a
        asl     a
        add     x0,a
        move    a1,y:(r4)+
        clr     a       x:<sw_err,x0
        move    x0,a0
rw_end
        rts

; its light ends at this edge if that borders on the face that is seen
run_edge
        move    #SF_FACE,n5
        move    #R_SURFACE,n7
        move    y:(r5+n5),x0
        move    y:(r7+n7),a
        cmp     x0,a    #R_SECOND,n7
        jeq     <run_here
        nop
        move    x:(r7+n7),a
        cmp     x0,a
        jeq     <run_here
        jmp     <run_partner

; A second face of a surface, or two more: r1 is not open yet, b = the other one.
ev_more move    y0,x:(r1)
        tst     b       #>2,a
        jeq     <em_count
        move    b1,r2
        move    r1,x1
        move    x:(r2),b
        cmp     y0,b    x:<c_least,x0
        jne     <em_three
        move    x0,x:(r2)               ; the open one ends, and this one begins
        jsr     <seen_run
        jmp     <ev_show
em_three
        move    y0,x:(r2)
        move    r2,b
        cmp     x1,b    #>3,a
        jge     <em_count
        move    r2,r1
em_count
        move    a1,y:(r3)
em_near move    #SF_FACE,n3
        move    r1,a
        move    y:(r3+n3),x0
        cmp     x0,a
        jge     <ev_next
        jsr     <change
        jmp     <ev_next

; The surface shows face r1 from here on.
change  jsr     <edge_run
ch_set  move    #SF_FACE,n3
        nop
        move    r1,y:(r3+n3)
        move    #SF_EDGE,n3
        nop
        move    r7,y:(r3+n3)
        rts
edge_run                                ; run_edge if the surface is the first
        move    r3,x0
        move    r5,a
        cmp     x0,a
        jeq     <run_edge
        rts

; Two or more of its faces were open: b.
ev_many cmp     y0,a
        jeq     <mn_ends
        move    y0,x:(r1)
        add     x1,b    #SF_FACE,n3
        move    b1,y:(r3)
        move    r1,a
        move    y:(r3+n3),x0
        cmp     x0,a
        jge     <mn_second
        jsr     <change
mn_second
        move    #R_SECOND,n7
        move    x:<line,y0
        move    x:(r7+n7),a
        tst     a       a1,r1
        jeq     <ev_next
        move    y:(r3),b
        move    x:(r1),a
        cmp     y0,a    x:<c_1,x1
        jeq     <mn_second_ends
        move    y0,x:(r1)
        add     x1,b
        move    b1,y:(r3)
        jmp     <em_near
mn_second_ends
        sub     x1,b    x:<c_least,x0
        move    x0,x:(r1)
        move    b1,y:(r3)
        move    #SF_FACE,n3
        move    r1,a
        move    y:(r3+n3),x0
        cmp     x0,a
        jne     <ev_next
        jsr     <edge_run
mn_rest jsr     <another
        jmp     <ev_next
mn_ends sub     x1,b    x:<c_least,x0
        move    x0,x:(r1)
        move    b1,y:(r3)
        move    #SF_FACE,n3
        move    r1,a
        move    y:(r3+n3),x0
        cmp     x0,a
        jne     <mn_second
        jsr     <edge_run
        move    #R_SECOND,n7
        move    x:<line,y0
        move    x:(r7+n7),a
        tst     a       a1,r2
        jeq     <mn_rest
        move    y:(r3),b
        move    x:(r2),a
        cmp     y0,a    x:<c_1,x1
        jeq     <mn_both
        move    y0,x:(r2)               ; the other one begins: it is one of those that are open now
        add     x1,b    r1,x0
        move    b1,y:(r3)
        move    r2,a
        cmp     x0,a
        jlt     <mn_becomes
        jsr     <another
        move    #R_SECOND,n7
        move    r1,x0
        move    x:(r7+n7),a
        cmp     x0,a    #SF_EDGE,n3
        jne     <ev_next
        nop
        move    r7,y:(r3+n3)            ; from here on, wherever it was open before
        jmp     <ev_next
mn_becomes
        move    r2,r1
        jmp     <ev_show
mn_both move    x:<c_least,x0
        move    x0,x:(r2)
        sub     x1,b
        move    b1,y:(r3)
        jne     <mn_rest
        clr     a
        jmp     <ev_left

; The first open face from r1 on, and the first edge that it has on this line.
another move    #SF_END,n3
        move    x:<line,y0
        move    y:(r3+n3),x0
an_one  move    x:(r1),a
        cmp     y0,a
        jeq     <an_found
        move    (r1)+
        move    r1,a
        cmp     x0,a
        jlt     <an_one
        rts
an_found
        move    r1,y0
        move    r3,y1
        move    x:<active,r0
        move    #R_SURFACE,n0
        nop
an_whose
        move    l:(r0+n0),ab
        cmp     y1,a    x:(r0),x0
        jne     <an_next
        cmp     y0,b    #R_SECOND,n0
        jeq     <an_it
        nop
        move    x:(r0+n0),b
        cmp     y0,b    #R_SURFACE,n0
        jeq     <an_it
an_next move    x0,r0
        nop
        jmp     <an_whose
an_it   move    #SF_FACE,n3
        nop
        move    r1,y:(r3+n3)
        move    #SF_EDGE,n3
        nop
        move    r0,y:(r3+n3)
        rts

; DOS: 0x633E6; record: flight.md#marks
; The border of something painted on a face: it opens or closes there, and the
; face has the colour of the last of the open ones.  r1 = its record.
ev_mark move    x:(r6),r2
        nop
        move    y:(r2),a
        tst     a       x:<marks_open,b
        jne     <em_ends
        move    x:<c_1,x1
        add     x1,b    x1,y:(r2)
        move    b1,x:<marks_open
        move    r2,a
        move    y:(r1+n1),x0
        cmp     x0,a
        jle     <ev_next                ; it is under another one
        jmp     <em_show
em_ends move    x:<c_1,x1
        sub     x1,b    x:<c_0,x0
        move    x0,y:(r2)
        move    b1,x:<marks_open
        move    r2,a
        move    y:(r1+n1),x0
        cmp     x0,a
        jne     <ev_next
em_under
        move    (r2)-
        nop
        move    y:(r2),a
        tst     a
        jeq     <em_under
em_show move    r2,x:<mark_top
        move    x:(r1),a
        move    r5,x0
        cmp     x0,a    #SF_FACE,n5
        jne     <em_painted
        move    y:(r1),x0
        move    y:(r5+n5),a
        cmp     x0,a
        jne     <em_painted
        jsr     <run_partner
em_painted
        move    x:<mark_top,r2
        move    y:(r1),r0
        move    r2,y:(r1+n1)
        move    x:(r2),x0
        move    x0,y:(r0)
        jmp     <ev_next

; DOS: 0x631D5; record: flight.md#marks
; What is painted there and goes on: the face gets its colour back.
close_marks
        clr     a       #MARKS,r1
        move    a1,x:<marks_open
cm_one  move    y:<mark_free,x0
        move    r1,a
        cmp     x0,a    r1,r0
        jge     <sl_end
        move    y:(r1+n1),r2
        move    (r0)+
        move    (r0)+
        move    r0,x0
        move    x:<c_0,y0
cm_shape
        move    r2,a
        cmp     x0,a
        jle     <cm_closed
        move    y0,y:(r2)-
        jmp     <cm_shape
cm_closed
        move    y:(r1),r2
        move    x:(r0),x1
        move    r0,y:(r1+n1)
        move    x1,y:(r2)
        move    x:(r1+n1),r1
        jmp     <cm_one

; ================================================================= a picture

; DOS: 0x7975C, 0x7A438; record: tech.md#view
draw    move    #mat8,r4
        move    #mat7,r5
        do      #9,dr_axes
        jsr     <get
        move    a1,y:(r4)+
        asr     a
        move    a1,y:(r5)+
dr_axes
        move    #lamp,r0
        move    #3,n0
        do      #3,dr_lamp
        jsr     <get
        move    a1,x:(r0)
        move    a1,y:(r0)
        neg     a
        move    a1,x:(r0+n0)
        move    a1,y:(r0+n0)
        move    (r0)+
dr_lamp
        move    #eye,r0
        do      #3,dr_eye
        jsr     <get
        move    a1,x:(r0)+
        nop
dr_eye
        clr     a       #ROWS,r0
        move    a1,x:<tr_step
        rep     #VIEW_H
        move    a,x:(r0)+
        move    a1,x:<smooth
        move    a1,x:<level
        move    a1,y:<th_a
        move    a1,y:<th_b
        move    #>SURFACES,x0
        move    x0,x:<surface_now
        move    #>SLOTS,x0
        move    x0,x:<slot_now
        move    #>RECORDS,x0
        move    x0,x:<record_free
        move    #>MARKS,x0
        move    x0,y:<mark_free
        move    x:<tracks_at,x0
        move    x0,x:<track_free
        move    #8,m5
        move    #STACK,r7
        nop
        move    a1,x:(r7)+
        move    x:<root,a

; DOS: 0x79FD4; record: tech.md#view
; a = node: its components from the nearest to the farthest.
wk_node tst     a       a1,r3
        jmi     <mesh
        clr     a       #eye,r0
        nop
        move    x:(r0)+,b
        do      #3,wk_side
        move    l:(r3)+,x
        sub     x0,b
        move    b1,y0
        mac     x1,y0,a x:(r0)+,b
wk_side
        move    a1,a                    ; 32 bits of the original's sum
        move    l:(r3),x
        tst     a       x0,b
        jpl     <wk_front
        tfr     x1,b    x0,x1
wk_front
        move    b1,x:(r7)+
        tfr     x1,a
        jmp     <wk_node
wk_next move    x:-(r7),a
        tst     a
        jne     <wk_node
        move    #-1,m5
        jmp     <scan

; DOS: 0x1D61B; record: flight.md#mesh
; r3 = mesh: its vertices into the view, which faces can be seen, and those as
; edges.  That a mesh is out of sight as a whole is not looked at: none of its
; faces is in the window then.
mesh    move    #VERTICES,r1
        move    a1,x:<mesh_now
        move    y:(r3),r0
        move    #mat7,r5
        do      x:(r3)+,ms_vertex
        move    r0,r2
        move    x:(r0)+,x0      y:(r5)+,y0
        move    x:(r0)+,x1
        move    x:(r0)+,y1
        move    x:<place,a
        mac     x0,y0,a y:(r5)+,y0
        mac     x1,y0,a y:(r5)+,y0
        mac     y1,y0,a x:<place+1,b
        move    y:(r5)+,y0
        mac     x0,y0,b y:(r5)+,y0
        mac     x1,y0,b y:(r5)+,y0
        mac     y1,y0,b y:(r5)+,y0
        move    ab,l:(r1)+
        move    x:<place+2,a
        mac     x0,y0,a y:(r5)+,y0
        mac     x1,y0,a y:(r5)+,y0
        mac     y1,y0,a x:<c_high,y0
        move    a,x:(r1)
        move    y0,y:(r1)-              ; not lit yet
        jsr     <project
        move    #V_NORMAL,n1
        nop
        move    r2,x:(r1+n1)
        move    (r1)+n1
        move    (r1)+
ms_vertex
        clr     a       #EDGES,r0
        move    #E_SIZE,n0
        move    a1,x:<seen_any
        rep     x:(r3)+
        move    a,x:(r0)+n0
        move    #mat8,r5
        move    y:(r3),r2
        do      x:(r3)+,ms_faces
        move    r2,x:<face_now
        jsr     <front
        jpl     <ms_front
        move    x:<c_0,x0
        move    x0,x:<facing
        jclr    #B_BACK,y:(r2)+,ms_unseen
        jmp     <ms_sides
ms_front
        move    x:<c_1,x0
        move    x0,x:<facing
        move    (r2)+
ms_sides
        move    y:(r2)+,r6              ; its corners
        move    #>2,x0
        move    y:(r2),a
        cmp     x0,a    #E_ENDS,n4
        jne     <ms_polygon
        move    y:(r6),r4               ; 0x5B41C: a line
        move    x:(r6)+,x0
        move    x0,x:(r4+n4)
        move    x:(r6),x0
        move    x0,y:(r4+n4)
        jmp     <ms_seen
ms_polygon
        jsr     <in_sight
        jeq     <ms_unseen
ms_seen bset    #2,x:<facing
        bset    #0,x:<seen_any
ms_unseen
        move    x:<face_now,r2
        move    #F_FACING,n2
        move    x:<facing,x0
        move    x0,x:(r2+n2)
        move    #F_SIZE,n2
        nop
        move    (r2)+n2
        nop
ms_faces
        jclr    #0,x:<seen_any,wk_next
        move    x:<surface_now,r1
        clr     a
        move    a1,y:(r1)               ; SF_COUNT

; DOS: 0x1E388; record: flight.md#faces
; The faces along the mesh's tree, the nearest first.
        move    a1,x:(r7)+
        move    x:(r3),a
bt_down tst     a       a1,r2
        jeq     <bt_up
        move    a1,x:(r7)+
        move    #F_FACING,n2
        nop
        jset    #0,x:(r2+n2),bt_near
        move    #F_NEAR,n2
        nop
        move    y:(r2+n2),a
        jmp     <bt_down
bt_near move    #F_NEAR,n2
        nop
        move    x:(r2+n2),a
        jmp     <bt_down
bt_up   move    x:-(r7),a
        tst     a       a1,r2
        jeq     <bt_done
        move    a1,x:<face_now
        move    #F_FACING,n2
        nop
        jclr    #2,x:(r2+n2),bt_drawn
        jsr     <face
bt_drawn
        move    x:<face_now,r2
        move    #F_FACING,n2
        nop
        jset    #0,x:(r2+n2),bt_far
        move    #F_NEAR,n2
        nop
        move    x:(r2+n2),a
        jmp     <bt_down
bt_far  move    #F_NEAR,n2
        nop
        move    y:(r2+n2),a
        jmp     <bt_down
bt_done move    x:<surface_now,r1
        move    #SF_END,n1
        move    x:<slot_now,x0
        move    x0,y:(r1+n1)
        move    (r1)+n1
        move    (r1)+
        move    r1,x:<surface_now
        jmp     <wk_next

; DOS: 0x1E0F9; record: flight.md#faces
; A face: its colour, then its edges, then what is painted on it.
face    move    x:<slot_now,r0
        move    x:<c_least,x0
        move    x0,x:(r0)
        move    #>lamp,a
        move    #>3,x0
        jset    #0,x:(r2+n2),fc_front
        add     x0,a
fc_front
        move    a1,x:<lamp_now
        jsr     <light
        move    x:<slot_now,r0
        move    x:<surface_now,x0
        move    a1,y:(r0)
        move    x0,x:<tr_surface
        move    r0,x:<tr_first
        clr     a       x:<face_now,r2
        move    a1,x:<tr_second
        move    #F_COUNT,n2
        move    #>2,x0
        move    y:(r2+n2),a
        cmp     x0,a
        jeq     <fc_line
        jsr     <polygon
        jmp     <fc_edged
fc_line jsr     <stroke
fc_edged
        move    x:<face_now,r2
        nop
        move    y:(r2),a
        tst     a       a1,r6
        jeq     <fc_plain
        jsr     <markings
fc_plain
        move    x:<slot_now,r0
        nop
        move    (r0)+
        move    r0,x:<slot_now
        rts

; DOS: 0x1E674; record: flight.md#faces
; r2 = face: whether its front is seen: not negative.  Leaves r2 at its flags.
front   move    x:(r2)+,x0
        move    x:(r2)+,x1
        move    x:(r2)+,y1
        move    #turned,r0
        jsr     <across
        move    a1,x:(r0)+
        jsr     <across
        move    a1,x:(r0)+
        jsr     <across
        move    a1,x:(r0)
        move    x:(r2)-,r1              ; F_VERTEX
        move    #turned,r0
        move    x:(r1),y0
        move    x:(r0)+,x0
        mpy     x0,y0,a y:(r1)+,y0      ; 0x59D20: 1.15, each part rounded down
        move    x:(r0)+,x0
        mpy     x0,y0,b x:(r1),y0
        move    a1,a
        move    b1,x1
        move    x:(r0),x0
        add     x1,a
        mpy     x0,y0,b
        move    b1,x1
        add     x1,a
        rts

; The normal along an axis of the view, 1.15 * 256 and held away from the sign:
; flight.md#arithmetic.  x0, x1, y1 = the normal * 256.
across  move    y:(r5)+,y0
        mpy     x0,y0,a y:(r5)+,y0
        mac     x1,y0,a y:(r5)+,y0
        mac     y1,y0,a x:<c_high,y0
        jes     <held
        and     y0,a
        rts
held    tst     a       #>$7ffe00,a
        jpl     <hl_more
        move    #>$800200,a
hl_more tst     a
        rts

; r0, r4 = two vectors in X and in Y: their product, the same.
dotted  move    x:(r0)+,x0      y:(r4)+,y0
        mpy     x0,y0,a x:(r0)+,x0      y:(r4)+,y0
        mac     x0,y0,a x:(r0)+,x0      y:(r4)+,y0
        mac     x0,y0,a x:<c_high,y0
        jes     <held
        and     y0,a
        rts

; DOS: 0x5ACC4, 0x5AD60; record: flight.md#projection
; r1 = vertex: its place in the picture.
project move    (r1)+
        move    #V_PLACE,n1
        move    x:(r1)-,x1
        move    x:<c_15,y0
        move    x:(r1),a
        abs     a
        move    a1,x0
        move    l:<c_half,a
        mac     x0,y0,a x:(r1),b
        andi    #$fe,ccr
        rep     #17
        div     x1,a
        tst     b       a0,a
        jpl     <pj_right
        neg     a
pj_right
        move    #>VIEW_CX,x0
        add     x0,a    y:(r1),b
        move    a1,x:(r1+n1)
        abs     b
        move    b1,x0
        move    l:<c_half,a
        mac     x0,y0,a y:(r1),b
        andi    #$fe,ccr
        rep     #17
        div     x1,a
        move    a0,x0
        move    #>ASPECT,y0
        move    l:<c_round,a
        mac     x0,y0,a
        move    a1,a
        tst     b       #>VIEW_CY,x0
        jpl     <pj_below
        neg     a
pj_below
        add     x0,a
        move    a1,y:(r1+n1)
        rts

; Target artefact: x0 * y0 / x1, all positive, in a0.
quotient
        mpy     x0,y0,a
        andi    #$fe,ccr
        rep     #24
        div     x1,a
        rts

; DOS: 0x5B578, 0x5B658; record: flight.md#edges
; r6 = a face's corners, a of them: whether it can show in the window; its new
; edges are looked at.
in_sight
        neg     a       #V_PLACE,n0
        move    a1,x:<beyond            ; until all are above or below, or on the right
        move    a1,x:<left_of           ; until all are on the left
        neg     a       #V_PLACE,n1
        clr     b       #E_ENDS,n4
        move    b1,x:<in_it
        do      a1,is_corners
        move    x:(r6),r0
        move    y:(r6)+,r4
        move    x:(r6),r1               ; the next one
        move    x:(r4),a
        tst     a       y:(r0+n0),x0
        jne     <is_again
        move    r0,x:(r4+n4)
        move    r1,y:(r4+n4)
        move    (r4)+
        move    x:(r0+n0),x1
        move    x:(r1+n1),b
        sub     x1,b    #>1,y0
        jpl     <is_right
        neg     b       #>-1,y0
is_right
        move    y0,x:(r4)
        move    b1,y:(r4)+
        move    y:(r1+n1),a
        sub     x0,a    #>1,y0
        jpl     <is_down
        neg     a       #>-1,y0
is_down move    y0,x:(r4)
        move    a1,y:(r4)-
        tst     a       (r4)-
        jeq     <is_over                ; level
        move    y:(r1+n1),a
        tfr     x0,b    x:<c_h,y0
        tst     a
        jpl     <is_not_above
        tst     b
        jmi     <is_over
        jmp     <is_high
is_not_above
        cmp     y0,a
        jlt     <is_high
        cmp     y0,b
        jge     <is_over
is_high move    x:(r1+n1),a
        tfr     x1,b    x:<c_w,y0
        tst     a
        jgt     <is_not_left
        tst     b
        jle     <is_left
        jmp     <is_here
is_not_left
        cmp     y0,a
        jlt     <is_here
        cmp     y0,b
        jge     <is_beyond
is_here move    #>8,x0
        move    x0,x:(r4)
        bset    #0,x:<in_it
        jmp     <is_next
is_left move    #>2,x0
        move    x0,x:(r4)
is_left_again
        move    x:<left_of,a
        move    x:<c_1,x0
        add     x0,a
        move    a1,x:<left_of
        jeq     <is_no
        jmp     <is_next
is_beyond
        move    #>1,x0
        move    x0,x:(r4)
is_beyond_again
        bset    #0,x:<in_it
is_over_again
        move    x:<beyond,a
        move    x:<c_1,x0
        add     x0,a
        move    a1,x:<beyond
        jeq     <is_no
        jmp     <is_next
is_over move    #>4,x0
        move    x0,x:(r4)
        move    x:<beyond,a
        move    x:<c_1,x0
        add     x0,a
        move    a1,x:<beyond
        jmp     <is_next
is_again
        move    x:(r4)+,x0              ; it is gone the other way now
        move    x:(r4),a
        neg     a
        move    a1,x:(r4)+
        move    x:(r4),a
        neg     a
        move    a1,x:(r4)+
        move    x:(r4),x1
        move    y:(r4),y1
        move    y1,x:(r4)
        move    x1,y:(r4)
        jset    #0,x0,is_beyond_again
        jset    #1,x0,is_left_again
        jset    #2,x0,is_over_again
        bset    #0,x:<in_it
        jmp     <is_next
is_no   enddo
        jmp     <is_nothing
is_next nop
        nop
is_corners
        move    x:<in_it,a
        tst     a
        rts
is_nothing
        clr     a
        rts

; ---------------------------------------------------------------------- light

; DOS: 0x1E7E4, 0x1E961; record: flight.md#light
; The colour of the face face_now, in a1.
light   move    x:<face_now,r2
        clr     a       #F_FLAGS,n2
        move    a1,x:<smooth
        move    (r2)+n2
        nop
        jclr    #B_SMOOTH,y:(r2),lt_flat
        bset    #0,x:<smooth
        move    #F_LIST-F_FLAGS,n2
        nop
        move    y:(r2+n2),r6
        move    #F_COUNT-F_FLAGS,n2
        nop
        do      y:(r2+n2),lt_corners
        move    x:(r6)+,r1
        jsr     <shade
        nop
lt_corners
        jset    #B_FLAT,y:(r2),lt_flat
        move    (r2)-
        nop
        move    y:(r2),a
        rts
lt_flat move    x:<face_now,r0
        move    x:<lamp_now,r4
        jsr     <dotted
        jpl     <lt_bright
        clr     a
lt_bright
        move    a1,x0
        move    x:<c_10,y0
        mpy     x0,y0,a (r2)-
        move    a1,x0
        move    y:(r2),a
        sub     x0,a    x0,x:<level
        move    a1,r0
        nop
        move    x:(r0),a

; a byte of RAW: the colour that it is
colour  move    #>$40,x0
        cmp     x0,a    a1,x0
        jge     <cl_flat
        move    #>9,y0
        mpy     x0,y0,a
        move    a0,a
        move    #>RAMPS,x0
        add     x0,a
        rts
cl_flat asl     a       #>COLOUR_FLAT+CODES,x0
        add     x0,a
        rts

; The light of vertex r1; r2 = the face's flags.
shade   move    (r1)+
        jset    #B_BACK,y:(r2),sh_new   ; from the other side it is another light
        move    x:<c_high,x0
        move    y:(r1),a
        cmp     x0,a
        jne     <sh_known
sh_new  move    #V_NORMAL-V_ZS,n1
        move    x:<lamp_now,r0
        move    x:(r1+n1),r4
        jsr     <dotted
        jpl     <sh_bright
        jset    #B_SIGNED,y:(r2),sh_bright
        clr     a
sh_bright
        move    a1,y:(r1)
sh_known
        rts

; ---------------------------------------------------------------------- edges

; DOS: 0x59278; record: flight.md#edges
; r2 = face: those of its edges that are not there yet.
polygon move    #F_LIST,n2
        nop
        move    y:(r2+n2),r6
        move    #F_COUNT,n2
        nop
        do      y:(r2+n2),pg_corners
        move    y:(r6)+,r2
        move    #E_ENDS,n2
        jset    #2,x:(r2),pg_next       ; above or below the window, or level
        jset    #5,x:(r2),pg_shared
        bset    #5,x:(r2)
        move    x:(r2+n2),r0
        move    y:(r2+n2),r1
        move    (r2)+
        move    x:(r2),x0
        move    x0,x:<tr_right
        move    y:(r2)+,x0
        move    x0,x:<tr_wide
        move    x:(r2),x0
        move    x0,x:<tr_down
        move    y:(r2)-,x0
        move    x0,x:<tr_high
        move    (r0)+
        move    (r1)+
        move    y:(r0)-,x0
        move    x0,x:<tr_a
        move    y:(r1)-,x0
        move    x0,x:<tr_b
        move    (r2)-
        jclr    #0,x:<smooth,pg_even
        jsr     <light_step
pg_even jsr     <trace
        move    a1,y:(r2)
        jmp     <pg_next
pg_shared
        move    y:(r2),a
        tst     a       a1,r0
        jeq     <pg_next
        move    #R_SECOND,n0
        move    x:<tr_first,x0
        move    x0,x:(r0+n0)
pg_next nop
        nop
pg_corners
        rts

; DOS: 0x59442, 0x5990F, 0x1C912, 0x1C988, 0x1D172; record: flight.md#tracing, #lines
; tr_step: what the light, tr_a to tr_b, changes from line to line, [EBF22].
; step_any: b = a difference, x1 = lines, y1 = 1 or -1.  Keeps r's.
light_step
        move    x:<tr_a,x0
        move    x:<tr_b,b
        sub     x0,b    x:<tr_high,x1
        move    x:<tr_down,y1
        move    b1,b
step_any
        tst     b       #>$004000,y0
        jpl     <ls_rises
        tfr     y1,a
        neg     a
        neg     b       a,y1
ls_rises
        move    b1,x0
        mpy     x0,y0,a
        move    a1,a
        cmp     x1,a    a1,x0
        jle     <ls_none
        tfr     x1,b    x:<c_1,y0
        tst     b
        jeq     <ls_whole
        jsr     <quotient
        move    a0,a
ls_whole
        move    x:<c_ff,x0
        cmp     x0,a    #>$fffffe,x0
        jle     <ls_fine
        and     x0,a
ls_fine tfr     y1,b    a1,x0
        move    x:<c_100,y0
        mpy     x0,y0,a
        tst     b       a0,a
        jpl     <ls_same
        neg     a
ls_same move    a1,x:<tr_step
        rts
ls_none clr     a
        move    a1,x:<tr_step
        rts

; DOS: 0x5951A, 0x59AC0, 0x59BB0, 0x58B08, 0x58D4C; record: flight.md#tracing
; From vertex r0 to r1, tr_high lines high and tr_wide columns wide, tr_right =
; 1 to the right or -1, tr_a and tr_b = the light at both ends, tr_step its way
; from line to line.  Returns the edge for the scan, or 0 if no line of it is in
; the window.  Keeps r2, r5 to r7 and all of that.
trace   move    #V_PLACE,n0
        move    #V_PLACE,n1
        move    x:<tr_high,a
        lsr     a       x:<tr_wide,x0
        cmp     x0,a    x:<tr_high,x1
        jgt     <tc_steep
        jeq     <tc_twice
        bclr    #0,x:<tr_steep          ; more across than down: columns a line
        move    x:<c_100,y0
        jsr     <quotient
        move    a0,x:<tr_slope
        jmp     <tc_sloped
tc_twice
        move    #>$000200,x0
        jmp     <tc_lines
tc_steep                                ; lines a column
        tfr     x0,a    x0,y1
        tst     a       #>$7fffff,x0
        jeq     <tc_lines
        move    x1,x0
        move    y1,x1
        move    x:<c_100,y0
        jsr     <quotient
        move    a0,x0
tc_lines
        bset    #0,x:<tr_steep
        move    x0,x:<tr_slope
tc_sloped
        move    y:(r0+n0),a
        move    y:(r1+n1),b
        move    x:<tr_right,x0
        move    x0,x:<tr_r
        move    x:(r0+n0),x0
        move    x0,x:<tr_x
        move    x:<tr_a,x0
        move    x0,x:<tr_l
        move    x:<c_h,x0
        tst     a
        jmi     <tc_outside
        cmp     x0,a
        jge     <tc_outside
        tst     b
        jmi     <tc_to_top
        cmp     x0,b
        jge     <tc_to_bottom
        cmp     a,b     b1,x1
        jge     <tc_placed
        tfr     a,b                     ; always from above, if both ends are in it
        tfr     x1,a
tc_second                               ; from the other end
        move    x:(r1+n1),x1
        move    x1,x:<tr_x
        move    x:<tr_b,x1
        move    x1,x:<tr_l
        move    x:<tr_right,x1
        move    a1,y1
        tfr     x1,a
        neg     a
        move    a1,x:<tr_r
        tfr     y1,a
        jmp     <tc_placed
tc_to_top
        clr     b
        jmp     <tc_placed
tc_to_bottom
        tfr     x0,b
        jmp     <tc_placed
tc_outside
        tst     b
        jmi     <tc_through
        cmp     x0,b
        jge     <tc_through
        tst     a
        tfr     b,a
        jmi     <tc_from_top
        tfr     x0,b
        jmp     <tc_second
tc_from_top
        clr     b
        jmp     <tc_second
tc_none clr     a
        rts

tc_placed                               ; from line a to b, tr_x, tr_l
        move    a1,x:<tr_top
        move    a1,x0
        sub     x0,b    x:<tr_step,x0
        jeq     <tc_none
        move    x0,x:<tr_s
        jgt     <tc_falls
        move    b1,x1                   ; it leaves the window upwards: from its lowest line to the first
        add     x1,a    b1,b
        move    a1,x:<tr_top
        neg     b
        move    b1,x:<tr_n
        jsr     <record
        jeq     <tc_none
        move    x:<tr_n,n4
        move    x:<tr_step,a
        neg     a       (r4)+n4
        move    a1,x:<tr_s
        move    (r4)-
        move    #-1,n4
        jmp     <tc_draw
tc_falls
        move    b1,x:<tr_n
        jsr     <record
        jeq     <tc_none
        move    #1,n4
tc_draw move    x:<tr_x,x0
        move    x:<c_80,y0
        mpy     x0,y0,a r4,r1
        move    a0,a                    ; x * 256
        jset    #0,x:<tr_steep,tc_columns
        move    x:<tr_slope,b
        move    b1,x1
        lsr     b
        move    b1,x0                   ; half a line's columns
        move    x:<tr_r,b
        tst     b
        jpl     <tc_right
        tfr     x1,b
        neg     b
        sub     x0,a    b1,x1
        jmp     <tc_level
tc_right
        add     x0,a
tc_level
        rep     x:<tr_n
        add     x1,a    a1,x:(r4)+n4
        move    x:<tr_s,b
        asr     b       x:<tr_l,x0
        add     x0,b
tc_light
        move    x:<tr_s,y1
        move    r1,r4
        nop
        rep     x:<tr_n
        add     y1,b    b1,y:(r4)+n4

; r3 = the edge: it ends behind its last line, and what it has on the first is in it.
rc_ends move    x:<track_free,r1
        move    x:<tr_n,n1
        move    x:<c_ended,x0
        move    l:(r1),y
        move    (r1)+n1
        move    r3,a
        move    x0,x:(r1)+
        move    r1,x:<track_free
        move    (r3)+
        nop
        move    y,l:(r3)
        rts

tc_columns                              ; a = x: the lines of a column, 24.24, half of them for the first one
        move    x:<tr_r,x1
        mpy     x1,y0,b a1,x0
        move    b0,x1
        move    x:<tr_slope,y1
        move    x:<c_15,y0
        mpy     y1,y0,a x:<tr_n,r0
        move    a10,l:<tr_long
        asr     a
st_column
        move    r0,b
        move    a1,y1
        sub     y1,b
        jle     <st_last
        move    b1,r0
        rep     y1
        move    x0,x:(r4)+n4
        tfr     x0,b    x:<c_0,y1
        add     x1,b
        and     y1,a    b1,x0           ; what is left of a line
        move    l:<tr_long,y
        add     y,a
        jmp     <st_column
st_last move    r0,y1
        rep     y1
        move    x0,x:(r4)+n4
        move    x:<tr_l,b
        jmp     <tc_light

; Both ends are outside.
tc_through
        move    a1,x1
        eor     x1,b
        jpl     <tc_none                ; on the same side
        tst     a
        jmi     <tt_above
        sub     x0,a    x0,x:<tr_top
        move    a1,x:<tr_n              ; lines out there
        tfr     a,b
        neg     b
        jmp     <tt_entered
tt_above
        neg     a       x:<c_0,x0
        move    x0,x:<tr_top
        move    a1,x:<tr_n
        tfr     a,b
tt_entered
        move    b1,x1
        move    x:<tr_step,y0
        mpy     x1,y0,a x:<tr_l,x0
        asr     a
        move    a0,a
        add     x0,a    x:<tr_wide,x0
        move    a1,x:<tr_l
        move    x:<tr_high,x1
        jset    #0,x:<tr_steep,tt_steep
        move    #>$010000,y0
        jsr     <quotient               ; columns a line, 16.16
        move    a0,x0
        move    x:<tr_n,x1
        move    #>$000040,y1
        mpy     x1,y1,a
        move    a0,y0
        move    l:<c_round,a
        mac     x0,y0,a
        jmp     <tt_far
tt_steep
        tfr     x0,a    x0,y1
        tst     a       x1,x0
        jeq     <tt_far
        move    y1,x1
        move    x:<c_1,y0
        jsr     <quotient               ; lines a column, 24.24
        move    a0,y1
        mpy     x1,y1,a
        asr     a
        move    a0,y0
        tfr     x0,a
        sub     y0,a    #>$010000,y0
        move    a1,x0
        jsr     <quotient
        move    a0,x0
        move    x:<c_80,y0
        mpy     x0,y0,a #0,r3
        move    a0,y0
        move    x:<tr_n,b
tt_column
        sub     y,b
        jmi     <tt_columns
        move    (r3)+
        jmp     <tt_column
tt_columns
        move    r3,a
tt_far  move    a1,a
        move    x:<tr_r,b
        tst     b       x:<tr_x,x0
        jpl     <tt_right
        neg     a
tt_right
        add     x0,a    x:<tr_top,x0
        move    a1,x:<tr_x
        move    x:<c_h,b
        sub     x0,b
        tfr     x0,a
        jmp     <tc_placed

; DOS: 0x58267 and in every tracer; record: flight.md#edge-records
; A new edge, r3, of tr_n lines from tr_top on; its points go to r4.  Returns
; with Z if there is no room for it.
record  move    x:<record_free,r3
        move    #>RECORDS_END,x0
        move    r3,a
        cmp     x0,a    x:<track_free,b
        jge     <rc_full
        move    #>TRACKS_END,x0
        cmp     x0,b    b1,r4
        jge     <rc_full
        move    x:<tr_top,a
        move    #>ROWS,x0
        add     x0,a
        move    a1,r1
        nop
        move    x:(r1),x0
        move    r3,x:(r1)
        move    x0,x:(r3)
        move    r4,r1
        nop
        move    (r1)+
        move    r1,y:(r3)+
        move    (r3)+
        move    x:<tr_surface,x0
        move    x0,x:(r3)
        move    x:<tr_first,x0
        move    x0,y:(r3)+
        move    x:<tr_second,x0
        move    x0,x:(r3)
        clr     a       #R_SIZE,n3
        move    a1,y:(r3)+
        move    r3,x:<record_free
        move    (r3)-n3
        move    r3,a
        tst     a
        rts
rc_full clr     a
        rts

; DOS: 0x5818C; record: flight.md#edge-records
; tr_n lines from tr_top on, tr_x, with the light tr_l.
upright move    x:<tr_n,a
        tst     a
        jle     <up_none
        move    x:<tr_top,a
        tst     a       x:<c_h,x0
        jmi     <up_none
        cmp     x0,a
        jge     <up_none
        jsr     <record
        jeq     <up_none
        move    x:<tr_x,x1
        move    x:<c_80,y0
        mpy     x1,y0,a x:<tr_l,x0
        move    a0,x1
        rep     x:<tr_n
        move    x,l:(r4)+
        jmp     <rc_ends
up_none rts

; ---------------------------------------------------------------- thin things

; DOS: 0x1F328; record: flight.md#lines
; r2 = a face of two vertices: a line whose width shrinks with the distance.
stroke  move    #F_LIST,n2
        move    #E_ENDS,n4
        move    y:(r2+n2),r6
        move    #V_PLACE,n0
        move    y:(r6)+,r4
        move    #V_PLACE,n1
        move    x:(r4+n4),r0
        move    y:(r4+n4),r1
        move    #THIN_P+V_PLACE,r3
        move    l:(r0+n0),x
        move    x,l:(r3)
        move    #THIN_Q+V_PLACE,r3
        move    l:(r1+n1),x
        move    x,l:(r3)
        move    (r0)+
        move    (r1)+
        move    y:(r0),x0
        move    x0,y:<th_a
        move    y:(r1),x0
        move    x0,y:<th_b
        move    x:(r0),a
        lsr     a       x:(r1),b
        lsr     b       a1,x0
        add     x0,b    x:<c_15,y0
        move    b1,x0
        mpy     x0,y0,a y:(r6),x1
        jsr     <narrow
        move    #THIN_P,r2
        move    #THIN_Q,r6
        jmp     <thin

; Target artefact: th_w = the width x1 as far away as a1 is.
narrow  move    a1,a
        tst     a       x1,x0
        tfr     x1,b
        jeq     <nr_near
        move    a1,x1
        move    x:<c_1,y0
        jsr     <quotient
        move    a0,b
nr_near move    x:<c_1,x0
        add     x0,b
        move    b1,y:<th_w
        rts

; whether both ends of a line, or lines a and b, are above the window or both
; below it: Z
out_y   move    y:(r2+n2),a
        move    y:(r6+n6),b
        move    x:<c_h,x0
out     tst     a
        jpl     <ou_below
        tst     b
        jpl     <ou_in
ou_out  clr     a
        rts
ou_below
        cmp     x0,a
        jlt     <ou_in
        cmp     x0,b
        jge     <ou_out
ou_in   move    #>1,a
        tst     a
        rts

; both ends of a line x0 further
shift_x move    x:(r2+n2),a
        add     x0,a    x:(r6+n6),b
        add     x0,b    a1,x:(r2+n2)
        move    b1,x:(r6+n6)
        rts
shift_y move    y:(r2+n2),a
        add     x0,a    y:(r6+n6),b
        add     x0,b    a1,y:(r2+n2)
        move    b1,y:(r6+n6)
        rts

; DOS: 0x1C6D0; record: flight.md#lines
; From r2 to r6, whose places it changes, th_w wide: four edges.
thin    move    #V_PLACE,n2
        move    #V_PLACE,n6
        move    y:<th_w,y1
        move    y:(r2+n2),a
        move    y:(r6+n6),x0
        tfr     a,b
        add     y1,b                    ; -w > the lower one
        jpl     <th_not_above
        tfr     x0,b
        add     y1,b
        jmi     <th_done
th_not_above
        move    x:<c_h,b                ; w + H <= the upper one
        add     y1,b
        move    b1,x1
        cmp     x1,a
        jlt     <th_tall
        tfr     x0,b
        cmp     x1,b
        jge     <th_done
th_tall sub     x0,a    #>1,y0
        jpl     <th_down
        neg     a       #>-1,y0
th_down move    a1,x:<tr_high
        move    y0,x:<tr_down
        move    x:(r2+n2),a
        move    x:(r6+n6),x0
        tfr     a,b
        add     y1,b                    ; -w >= the right end
        jgt     <th_not_left
        tfr     x0,b
        add     y1,b
        jle     <th_done
th_not_left
        move    x:<c_w,b                ; w + W <= the left one
        add     y1,b
        move    b1,x1
        cmp     x1,a
        jlt     <th_broad
        tfr     x0,b
        cmp     x1,b
        jge     <th_done
th_broad
        sub     x0,a    #>1,y0
        jpl     <th_right
        neg     a       #>-1,y0
th_right
        move    a1,x:<tr_wide
        move    y0,x:<tr_right
        jsr     <lights
        move    a1,y:<th_side
        move    y:<th_a,x0
        move    y:<th_b,a
        tst     a                       ; compared with its sign on one side only
        jmi     <th_differ
        cmp     x0,a    x:<c_0,y0
        jne     <th_differ
        move    y0,y:<th_a
        move    y0,y:<th_b
th_differ
        move    x:<tr_wide,a
        move    x:<tr_high,x0
        cmp     x0,a    x:<c_0,y0
        jge     <th_flat

        move    y0,x:<tr_step           ; more down than across
        move    y:<th_a,x0
        move    y:<th_b,a
        cmp     x0,a
        jeq     <th_even
        jsr     <light_step
th_even jsr     <out_y
        jeq     <th_done
        jsr     <th_halve
        jsr     <shift_x
        move    y:<th_w,x0
        move    x:(r2+n2),a
        add     x0,a    x:(r6+n6),b
        jgt     <th_not_left_of
        add     x0,b
        jle     <th_done
th_not_left_of
        move    x:(r2+n2),a
        move    x:<c_w,x0
        cmp     x0,a    x:(r6+n6),b
        jlt     <th_crosses
        cmp     x0,b
        jge     <th_done
th_crosses
        jsr     <th_trace
        move    y:<th_w,x0
        jsr     <shift_x
        jsr     <lights
        move    y:<th_half,x0           ; the original has the width in that register
        move    x:<c_80,y0
        mpy     x0,y0,a
        move    a0,x:<tr_a
th_trace
        move    r6,r0
        move    r2,r1
        jmp     <trace

; tr_a and tr_b: the light at both ends, dark at least.
lights  move    y:<th_b,a
        tst     a
        jpl     <li_far
        clr     a
li_far  move    a1,x:<tr_b
        move    y:<th_a,a
        tst     a
        jpl     <li_near
        clr     a
li_near move    a1,x:<tr_a
th_done rts

th_halve                                ; x0 = - half the width
        move    y:<th_w,a
        move    x:<c_1,x0
        add     x0,a
        lsr     a
        move    a1,y:<th_half
        move    a1,a
        neg     a
        move    a1,x0
        rts

th_flat move    y0,y:<th_step           ; more across than down
        move    x:(r2+n2),a
        move    x:(r6+n6),b
        move    x:<c_w,x0
        jsr     <out
        jeq     <th_done
        move    y:<th_a,x0
        move    y:<th_b,a
        tst     a                       ; compared with its sign on one side only
        jmi     <th_apart
        cmp     x0,a
        jne     <th_apart
        tfr     x0,b    x:<tr_a,x0      ; the light changes across it only
        sub     x0,b    y:<th_w,x1
        move    b1,b
        move    x:<c_1,y1
        jsr     <step_any
        move    x:<tr_step,x0
        move    x0,y:<th_step
        clr     a
        move    a1,x:<tr_step
        jmp     <th_cut
th_apart
        jsr     <light_step
th_cut  move    x:<tr_a,x0
        move    x0,y:<th_light
        move    r6,r3                   ; what is outside, off both ends
        move    x:<tr_down,y1
        jsr     <th_end
        move    x:<tr_down,a
        neg     a       r2,r3
        move    a,y1
        jsr     <th_end
        jsr     <th_halve
        jsr     <shift_y
        move    y:<th_light,x0
        move    x0,x:<tr_a
        jsr     <out_y
        jeq     <th_ends
        jsr     <th_long
th_ends move    r6,r3
        jsr     <th_short
        move    r2,r3
        jsr     <th_short
        move    y:<th_w,x0
        jsr     <shift_y
        jsr     <out_y
        jeq     <th_done
        jsr     <lights
th_long move    x:<tr_high,a            ; one of its two long sides; none if it is level
        tst     a
        jne     <th_trace
        rts

; An end, r3, that is outside comes to the border; y1 = the sign of its way.
th_end  move    #V_PLACE,n3
        nop
        move    x:(r3+n3),a
        tst     a       x:<c_0,x1
        jpl     <te_not_left
        neg     a
        jmp     <te_move
te_not_left
        move    x:<c_w,x1
        sub     x1,a
        jle     <te_stays
te_move move    x1,x:(r3+n3)
        move    a1,x0
        move    x:<tr_high,y0
        move    x:<tr_wide,x1
        jsr     <quotient
        tfr     y1,b
        tst     b       a0,a
        jpl     <te_moved
        neg     a
te_moved
        move    a1,x0
        move    y:(r3+n3),b
        add     x0,b    x:<tr_step,y0
        mpy     x0,y0,a b1,y:(r3+n3)
        asr     a
        move    a0,x0
        move    y:<th_light,a
        add     x0,a    y:<th_a,b
        add     x0,b    a1,y:<th_light
        move    b1,y:<th_a
        move    y:<th_side,a
        add     x0,a
        move    a1,y:<th_side
te_stays
        rts

; The short side at r3.
th_short
        move    #V_PLACE,n3
        nop
        move    y:(r3+n3),a
        tst     a       y:<th_w,x1
        jmi     <ts_cut_top
        move    a1,x:<tr_top
        move    a1,x0
        move    x:<c_h,b
        sub     x0,b
        cmp     x1,b
        jle     <ts_drawn
        tfr     x1,b
        jmp     <ts_drawn
ts_cut_top
        add     x1,a
        jmi     <th_done
        tfr     x1,b    a1,x0
        sub     x0,b    y:<th_step,y0
        move    b1,x1
        mpy     x1,y0,b
        asr     b
        move    b0,x0
        move    y:<th_side,b
        add     x0,b    x:<c_0,x0
        move    b1,y:<th_side
        move    x0,x:<tr_top
        tfr     a,b     x:<c_h,x0
        cmp     x0,b
        jle     <ts_drawn
        tfr     x0,b
ts_drawn
        move    b1,x:<tr_n
        move    x:(r3+n3),x0
        move    x0,x:<tr_x
        move    y:<th_side,x0
        move    x0,x:<tr_l
        jmp     <upright

; ---------------------------------------------------------- painted on a face

; DOS: 0x1EC68; record: flight.md#marks
; r6 = what is painted on the face face_now: lines and polygons at places between
; its corners, each only while the ship is near enough.
markings
        move    y:<mark_free,r1
        move    x:<surface_now,x0
        move    x:<slot_now,r0
        move    x0,x:(r1)
        move    r1,x:<tr_first
        move    r0,y:(r1)+
        move    y:(r6)+,x1
        move    x1,y:<mk_left
        move    r1,r3
        move    r1,a
        add     x1,a    #>2,x0
        add     x0,a    (r3)+           ; r3: the face's own colour
        move    a1,x:(r1)
        move    a1,y:<mark_free
        move    r3,y:(r1)
        move    r3,x:<tr_second
        move    y:(r0),x0
        move    x0,x:(r3)
        move    x:<c_1,x0
        move    x0,y:(r3)+
        do      x1,mg_colours           ; their colours in this light
        jset    #0,x:<smooth,mg_smooth
        move    y:(r6)+,a
        move    x:<level,x0
        sub     x0,a
        move    a1,r4
        move    x:(r6)+,x0
        move    x:(r4),a
        sub     x0,a    x:<c_ff,x0
        and     x0,a
        move    a1,a
        jsr     <colour
        jmp     <mg_colour
mg_smooth
        move    x:(r6)+,a
        move    (r6)+
mg_colour
        move    a1,x:(r3)
        clr     a
        move    a1,y:(r3)+
mg_colours
        clr     a
        move    a1,x:<tr_surface
mg_shape
        move    r6,y:<mk_at
        move    x:<face_now,r2
        move    #F_LIST,n2
        nop
        move    y:(r2+n2),r0
        nop
        move    x:(r0),r1
        nop
        move    (r1)+
        move    x:(r1),x0               ; its first corner's distance
        move    x:(r6),a
        cmp     x0,a    x:<tr_second,b
        jlt     <mg_shaped
        move    x:<c_1,x0
        add     x0,b    y:(r6)+,a
        move    b1,x:<tr_second
        move    a1,y:<mk_n
        move    x:(r6)+,x0
        move    x0,y:<mk_width
        jsr     <mark_place
        move    y:<mk_left,a
        move    x:<c_1,x0
        sub     x0,a
        move    a1,y:<mk_left
        jne     <mg_shape
mg_shaped
        rts

; DOS: 0x1EC68 for a ship that is near, as all are in the room; record: flight.md#marks
; r6 = the corners of a shape, each between three of the face's.  Leaves r6
; behind them.
mark_place
        move    #LOOSE,r1
        do      a1,mp_corners
        move    x:(r6),r2
        nop
        move    x:(r2),r0
        nop
        move    l:(r0)+,x
        move    x,l:(r1)+
        move    x:(r0)-,x0
        move    x0,x:(r1)-
        move    y:(r6)+,a
        tst     a       a1,y1
        jeq     <mp_after
        move    #-1,n2
        jsr     <towards
mp_after
        move    x:(r6)+,a
        tst     a       a1,y1
        jeq     <mp_placed
        move    #1,n2
        jsr     <towards
mp_placed
        jsr     <project
        move    (r1)+n1
        move    (r1)+n1
mp_corners
        move    r6,y:<mk_at
        move    y:<mk_n,a
        move    #>2,x0
        cmp     x0,a    #LOOSE+V_ZS,r0
        jne     <mp_polygon
        move    #4,n0
        move    y:<mk_width,x1
        move    x:(r0)+n0,a
        move    x:(r0),x0
        add     x0,a    #>$004000,y0
        move    a1,x0
        mpy     x0,y0,a
        jsr     <narrow
        move    #LOOSE+4,r2
        move    #LOOSE,r6
        jsr     <thin
        jmp     <mp_done
mp_polygon
        jsr     <free_polygon
mp_done move    y:<mk_at,r6
        rts

towards                                 ; y1 = how much of the way from r0 to vertex (r2+n2): 2^18 for 1/32
        nop
        move    x:(r2+n2),r3
        move    x:(r0),x0
        move    x:(r3),a
        sub     x0,a    x:(r1),b
        move    a1,x0
        mpy     x0,y1,a
        move    a1,x0
        add     x0,b    y:(r0)+,x0
        move    b1,x:(r1)
        move    y:(r3)+,a
        sub     x0,a    y:(r1),b
        move    a1,x0
        mpy     x0,y1,a
        move    a1,x0
        add     x0,b    x:(r0)-,x0
        move    b1,y:(r1)+
        move    x:(r3),a
        sub     x0,a    x:(r1),b
        move    a1,x0
        mpy     x0,y1,a
        move    a1,x0
        add     x0,b
        move    b1,x:(r1)-
        rts

; DOS: 0x5ABF8, 0x5AD28, 0x58F4C; record: flight.md#marks
; mk_n places in LOOSE: a polygon of its own.
free_polygon
        move    #LOOSE+V_PLACE,r0
        move    #4,n0
        move    r0,r1                   ; the first and the last from the left
        move    r0,r2
        move    r0,r3                   ; the upper and the lower
        move    r0,r4
        move    x:<c_1,x0
        move    x0,y:<fp_x              ; as far left as the first
        move    x0,y:<fp_y              ; as high as the first
        move    y:<mk_n,b
        sub     x0,b
        do      b1,fp_places
        move    (r0)+n0
        move    x:(r1),x0
        move    x:(r0),a
        cmp     x0,a    x:(r2),x1
        jeq     <fp_same_x
        jlt     <fp_further_left
        cmp     x1,a
        jle     <fp_across
        move    r0,r2
        jmp     <fp_across
fp_further_left
        move    r0,r1
        jmp     <fp_across
fp_same_x
        move    y:<fp_x,b
        move    x:<c_1,x0
        add     x0,b
        move    b1,y:<fp_x
fp_across
        move    y:(r0),a
        move    y:(r3),x0
        cmp     x0,a    y:(r4),x1
        jeq     <fp_same_y
        jlt     <fp_higher
        cmp     x1,a
        jle     <fp_down
        move    r0,r4
        jmp     <fp_down
fp_higher
        move    r0,r3
        jmp     <fp_down
fp_same_y
        move    y:<fp_y,b
        move    x:<c_1,x0
        add     x0,b
        move    b1,y:<fp_y
fp_down nop
        nop
fp_places
        move    y:(r4),a
        tst     a       x:(r2),b
        jmi     <fp_done
        tst     b       x:<c_h,x0
        jmi     <fp_done
        move    y:(r3),a
        cmp     x0,a    x:<c_w,x0
        jge     <fp_done
        move    x:(r1),a
        cmp     x0,a    x:<c_0,x1
        jge     <fp_done
        move    x1,x:<tr_l
        move    x1,x:<tr_a
        move    x1,x:<tr_b
        move    y:<mk_n,a
        move    y:<fp_x,x0
        cmp     x0,a    y:<fp_y,x0
        jeq     <fp_column
        cmp     x0,a    #V_PLACE,n3
        jeq     <fp_level
        asl     a       (r3)-n3         ; round it from its upper corner
        asl     a       #>LOOSE,x0
        add     x0,a    r3,y:<fp_upper
        move    a1,y:<fp_end
        move    r3,r6
fp_edge move    r6,r0
        move    #4,n6
        move    #V_PLACE,n0
        move    (r6)+n6
        move    r6,a
        move    y:<fp_end,x0
        cmp     x0,a
        jlt     <fp_next
        move    #LOOSE,r6
fp_next move    #V_PLACE,n1
        move    r6,r1
        move    y:(r0+n0),a
        move    y:(r1+n1),b
        move    x:<c_h,x0
        jsr     <out
        jeq     <fp_skip
        move    y:(r0+n0),x0
        move    y:(r1+n1),a
        sub     x0,a
        jeq     <fp_skip
        jpl     <fp_falls
        neg     a
fp_falls
        move    a1,x:<tr_high
        move    x:(r0+n0),x0
        move    x:(r1+n1),a
        sub     x0,a    #>1,y0
        jpl     <fp_right_on
        neg     a       #>-1,y0
fp_right_on
        move    a1,x:<tr_wide
        move    y0,x:<tr_right
        jsr     <trace
fp_skip move    r6,a
        move    y:<fp_upper,x0
        cmp     x0,a
        jne     <fp_edge
fp_done rts
fp_column                               ; one column: the original takes y for x there
        move    y:(r3),a
        tst     a       x:<c_h,x0
        jpl     <fp_top
        clr     a
fp_top  move    a1,x:<tr_top
        move    y:(r4),b
        cmp     x0,b
        jlt     <fp_bottom
        tfr     x0,b
fp_bottom
        move    a1,x0
        sub     x0,b    x:<c_ff,x0
        move    b1,x:<tr_n
        move    y:(r4),a
        and     x0,a
        move    a1,x:<tr_x
        jsr     <upright
        move    x:<tr_x,a
        move    x:<c_1,x0
        add     x0,a    x:<c_ff,x0
        and     x0,a
        move    a1,x:<tr_x
        jmp     <upright
fp_level                                ; one line
        move    y:(r3),x0
        move    x0,x:<tr_top
        move    x:<c_1,x0
        move    x0,x:<tr_n
        move    x:(r1),x0
        move    x0,x:<tr_x
        move    x:(r2),x0
        move    x0,y:<fp_right
        jsr     <upright
        move    y:<fp_right,x0
        move    x0,x:<tr_x
        jmp     <upright

        end
