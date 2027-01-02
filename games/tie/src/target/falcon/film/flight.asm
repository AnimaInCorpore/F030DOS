; The flight's picture on the DSP: every ship, part, bolt and painted mark of a
; scene, turned, lit and in the right order, to pixels in the display's planes.
; Target: DSP56001 at 32 MHz with the Falcon's 32K words.
; Records: flight.md for everything named; dsp-3d.md#scene.
;
; The 68030 decides what there is to draw and which mesh of it, turns the objects'
; axes and draws the flat pictures; this program does the rest.  What ship.asm has
; for the one ship of the Tech Room is here for a scene: objects one behind the
; other, meshes that reach behind the eye, the cockpit's outline, the order between
; objects, lines in space, lamps, and the places where flat pictures are.
;
; To the DSP: commands, a word and what it needs, see `commands`.  They go through a
; queue that the host port's interrupt fills, so that the 68030 need not wait; it
; must have asked with `ping` before more than 1000 words can be on their way.
; `scan` is the last one of a picture.  Then, from the DSP: how far the memory was
; used, bit 23: it was not enough and there is nothing more, the picture has to be
; asked for in parts; bit 22: one of the original's limits was reached, so the other
; parts need every mesh to reach it too.  For each line: for each stretch of groups of sixteen pixels a
; word, 256 * the first group + how many, and for each group a word with a bit for each
; pixel that is a mesh's or a line's and the eight words for the display, all other
; pixels as empty space; 0 ends a line.  Groups of one colour are two words together, 0 and
; 1024 * how many + the colour's place in CODES.  A word with bit 23 is a question, see
; `question`; it is answered with a word.
;
; Numbers are integers in 24 bits; what has 16 bits in the original and has to
; run over like that, light above all, is held 256 times as large.  Upper words
; of accumulators go through a1 and b1 where they may run over: a and b limit.

        opt     mu,nohdr,nomd,nointr

M_PBC           equ     $ffe0
M_HCR           equ     $ffe8
M_HSR           equ     $ffe9
M_HRX           equ     $ffeb
M_HTX           equ     $ffeb
M_BCR           equ     $fffe
M_IPR           equ     $ffff

BIG             equ     0               ; 1: the view in 640 x 480; work/flight_dsp.py makes both programs
SOUND           equ     0               ; 1: with the game's synthesizer beside it, translate/rt/falcon/synth.asm, which
                                        ; has L:$3840-$3dff, and L:SECOND to there but while a picture is made
SHIFT           equ     8+BIG           ; [EB771]
LINES           equ     200+256*BIG     ; there are at most, and
COLUMNS         equ     320*(1+BIG)

; ------------------------------------------------------------------ the memory
; X:$0000-$3fff is P:$4000-$7fff, Y:$0000-$3fff is P:$0000-$3fff.  flight.s and
; work/flight_dsp.mjs know the ones that are loaded.

        IF      SOUND
SYNTH           equ     $7840           ; P: jumps: a period of sound, there is a new program, another program, room for
                                        ; the sound, room for a picture
PACKED          equ     $7d80           ; P: behind it: a part of this program, to $7dfe
ROOMY           equ     $7cc0           ; P: and another one between the two, to $7cff
hopped          equ     $3dff           ; X: what `hop` has left out
SECOND          equ     $2a40           ; L: when ARENA is full, or its end as the 68030 gives it: up to
SECOND_END      equ     $3840-64        ; here
        ENDIF
RAW             equ     $0100           ; X: the ramps' bytes, from 128 before them on
RAW0            equ     RAW+128
RAMPS           equ     $0600           ; X: 64 ramps, 18 words each: as places in CODES; the last is where it is in RAW
RAMP_RAW        equ     17
TREE            equ     $0b48           ; X: faces on the way through a mesh's tree
MORE            equ     $0b88           ; X: what is added to each of 64 colours, [C1C50]
QUEUE           equ     $0c00           ; X: 1024
CHOSEN          equ     $1000           ; X: the colours of the target
STACK           equ     $1108           ; X: surfaces behind the first one: from STACK+1 on
LAMPS           equ     $01a0           ; Y: 8: x, y, z, power
; Y:$0200-$11ff: the program
CODES           equ     $1200           ; L: two for each colour: a bit for each plane and
                                        ; one for the pixel; Y of the second: 2^23 / n
CLEAR           equ     CODES+512       ; no pixel: empty space, without the bit
NO_EDGE         equ     $1404           ; L: behind the last one
NO_POINT        equ     $1408           ; L
VERTICES        equ     $1410           ; L: at most 84
THIN_P          equ     $1560
THIN_Q          equ     $1564
LOOSE           equ     $1568           ; 16
LOOSE2          equ     $15a8           ; 16
EDGES           equ     $15f0           ; L: at most 113
                                        ; ROWS, X: the edges that begin on each line
                                        ; LINE, Y: the pixels of a line as places in CODES, with room for a
                                        ; group on both sides
        IF      BIG
ROWS            equ     $17c0
LINE            equ     $17c0
ARENA           equ     LINE+COLUMNS+32
        ELSE
ROWS            equ     $0a80
ARENA           equ     $17c0
        ENDIF
; ARENA                                 ; L: what a picture needs; behind it the meshes that stay, and at the
                                        ; end the cockpit's outline: for each line pairs: X: up to where it is
                                        ; covered, Y: and then open; the last one is as wide as the window
                                        ; with SOUND a pair is one word, 2^12 * the first + the second, and a
                                        ; line's are all in X or all in Y
OUT_ROWS        equ     $3e00           ; Y: where each line is in the outline; with SOUND + 2^16 * how many
                                        ; pairs, bit 23: they are in Y
; X:$3e00-$3eff and $1040-$1107: the rest of the program
STARS           equ     $3f00           ; X: 256

; --- a mesh, all of it L: X, Y
M_POINTS        equ     0               ; how many, their places and normals * 256
M_EDGES         equ     1               ; how many; its size in the original's pool
M_SIDES         equ     2               ; how many, the faces
M_TREE          equ     3               ; the first face of its tree or 0: one after the other; how many marks
M_BOX           equ     4               ; least x, y, z; most
; a face
F_NORMAL        equ     0               ; X, * 256
F_MARK          equ     0               ; Y: what is painted on it, or 0
F_COLOUR        equ     1               ; Y
F_FLAGS         equ     2               ; Y: its number * 2^16
F_VERTEX        equ     3               ; X: the vertex that `front` takes
F_LIST          equ     3               ; Y: its corners: vertex, edge; the first two vertices again
                                        ; a line: vertex, edge; vertex, width
F_FACING        equ     4               ; X: bit 0: from its front, 2: it is drawn
F_COUNT         equ     4               ; Y: how many corners
F_NEAR          equ     5               ; X: before it in the tree if its front is seen; Y: behind it
F_SIZE          equ     6
B_BACK          equ     0               ; it has one
B_SMOOTH        equ     1               ; lit by vertices
B_SIGNED        equ     3               ; dark can be less than nothing
; what is painted on a face: Y: how many shapes; for each: X: its colour; then for each:
; how far it can be seen, corners; width of a line; for each corner: its place in
; the face's list, * 2^18 how many 32nds towards the one before; X: towards the
; one behind it
; lines in space: how many points, their places; X: how many lines; for each: its two
; vertices; its width, its colour as a place in CODES + COLOUR_FLAT
; a colour: a ramp in RAMPS, or COLOUR_FLAT and a place in CODES; 0: not drawn; the
; face's number * 2^16
COLOUR_FLAT     equ     $800000

; --- a picture
; a vertex
V_XY            equ     0
V_ZS            equ     1               ; z, light * 256: -1 if it is not known yet
V_PLACE         equ     2               ; in the picture, if z is not negative
V_NORMAL        equ     3               ; X: where it is; of a vertex that was cut at the eye's plane: its
                                        ; place / 2^SHIFT, from the middle: V_PLACE has a limit
; an edge of a mesh: flight.md#edges
E_KNOWN         equ     0               ; X: 1 right of the window, 2 left, 4 above or below, 8 in it,
                                        ; 32 traced, 128 behind the eye; Y: its record or 0
E_WIDE          equ     1               ; 1 right or -1, how much
E_HIGH          equ     2               ; 1 down or -1, how much
E_ENDS          equ     3
E_SIZE          equ     4
; an edge for the scan: flight.md#edge-records; its points follow
R_NEXT          equ     0               ; the next one, its next point; 0: it has ended
R_X             equ     1               ; on this line: x * 256, light * 256
R_SURFACE       equ     2               ; 0: a mark; the face or the mark's record
R_SECOND        equ     3               ; the other face or 0, a mark's shape; its partner
R_SIZE          equ     4
; a face of a surface, in the order in which they are drawn: the line on which it
; is open, its colour

; a surface: a mesh, a line in space, a flat picture
SF_COUNT        equ     0               ; Y: open faces
SF_FACE         equ     1               ; Y: the first of them
SF_EDGE         equ     2               ; Y: the edge where it began
SF_WHERE        equ     3               ; Y: 0 not open, -1 the first one, or its place in STACK
SF_END          equ     4               ; Y: behind its last face
SF_NAME         equ     6               ; Y: the number that the 68030 gave the mesh
SF_OBJECT       equ     0               ; X: whose; bit 16: not a mesh
SF_BOX          equ     1               ; X: from the camera in the world / 32, * 256: least x, most x,
                                        ; y, z; not a mesh: x, y, z
SF_KEY          equ     7               ; X: what was made later has more
SF_SIZE         equ     8
B_SINGLE        equ     16
UNKNOWN         equ     1               ; as the first surface: not looked for yet, under the cockpit
; what is painted on one face
K_SURFACE       equ     0               ; its surface, its slot
K_TOP           equ     1               ; the record before, the first open shape
K_OWN           equ     2               ; the face's own colour, 1; then for each shape: its colour, whether it is open

; ----------------------------------------------------------- internal variables

        org     x:$0000
c_0             dc      0
c_1             dc      1
c_least         dc      $800001
c_ended         dc      $800000
c_15            dc      $008000         ; a number * 2^-8 or 2^16
c_w             dc      320             ; [D4C1E]: loaded
c_h             dc      189             ; [D4C20]: loaded
c_7e            dc      $7e0000
c_ff            dc      $0000ff
c_10            dc      $000010
; $0a to $0f: L
        org     x:$0010
c_80            dc      $000080
c_clear         dc      CLEAR
c_pixels        dc      LINE+16
c_high          dc      $ffff00
place           ds      3               ; of the object in the view
o_flags         ds      1               ; of the object
c_100           dc      $000100
; $19 to $1e: L
        org     x:$001f
arena           dc      ARENA           ; free from here on

O_FAR           equ     0               ; its model is four times as large
O_OWN           equ     1               ; turned with the object, not with the view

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
rows_at         ds      1
from            ds      1
to              ds      1
seg             ds      1               ; the outline's stretch: 1 it is open, -1 covered
end             ds      1               ; where it ends
mask            ds      1               ; and the next one
top             ds      1               ; the last one in STACK
sorted          ds      1               ; so many of the last ones are in order
marks_open      ds      1
mark_top        ds      1
span_at         ds      1               ; in SPANS
span_end        ds      1
last_group      ds      1
half2           ds      1
run_n           ds      1
run_from        ds      1
run_right       ds      1
sw_way          ds      1
sw_n            ds      1
sw_light        ds      1
sw_step         ds      1
sw_err          ds      1

; of the stars, in the same place
        org     x:$0020
st_origin       ds      3
st_base         ds      3
st_count        ds      1
st_bright       ds      1
st_x            ds      1
st_y            ds      1

; of the faces and edges, in the same place
        org     x:$0020
surface_now     ds      1
slot_now        ds      1
face_now        ds      1
corners         ds      1               ; so many
flags_now       ds      1
colour_now      ds      1
lamp_now        ds      1
smooth          ds      1
level           ds      1
m_flags         ds      1
crosses         ds      1               ; the mesh reaches behind the eye
facing          ds      1
beyond          ds      1
left_of         ds      1
in_it           ds      1
tr_high         ds      1
tr_wide         ds      1
tr_right        ds      1
tr_down         ds      1
tr_a            ds      1               ; the light at both ends
tr_b            ds      1
tr_step         ds      1
tr_steep        ds      1               ; bit 0: lines a column; 1: tr_whole, tr_part columns a line
tr_slope        ds      1               ; 24.8
tr_top          ds      1
tr_n            ds      1
tr_x            ds      1
tr_l            ds      1
tr_s            ds      1
tr_r            ds      1
tr_first        ds      1
tr_second       ds      1

        org     x:$0040
turned          ds      3
v_cx            dc      160             ; the middle of the window: loaded
v_cy            dc      100
v_aspect        dc      $8ba300         ; - [EB72C] * 128, or -1: loaded
kept_gap        dc      0               ; what a picture leaves for the next one
kept_smooth     dc      0
kept_level      dc      0
begun_gap       dc      0               ; and what this one has begun with
begun_smooth    dc      0
begun_level     dc      0
gap             dc      0               ; [EBF1E]
q_in            dc      0
q_out           dc      QUEUE
arena_end       dc      ARENA
band_0          dc      0               ; the lines that are drawn, all of them if there is room
band_1          dc      189
overflow        dc      0
object          ds      1
radius          ds      1
mesh_now        ds      1
name_now        ds      1
size_now        ds      1
near            ds      1               ; nearer than [EB6AE]
seen_n          ds      1               ; faces
missing         ds      1               ; corners
surface_n       ds      1
single_n        ds      1
used            ds      1               ; of the original's pool
marks_n         ds      1
marks_first     dc      0
lamps_n         dc      0
track_free      ds      1
tr_surface      ds      1
th_in           ds      1               ; a part of a line is in the window
cl_behind       ds      1
cl_r0           ds      1
cl_r4           ds      1
un_at           ds      1
rows            ds      9               ; the object's axes in the world
world           ds      3               ; where it is, from the camera
bounds          ds      6
        org     x:$0080
SPANS           ds      128

M_MARKS         equ     16              ; what is painted on it is drawn
M_TARGET        equ     17              ; in the target's colours
M_STATE         equ     18              ; the lower 16 bits: a place for what DOS carries on from mesh to mesh
M_LATER         equ     19              ; it is there, from the picture's first part

        org     y:$0000
mat7            dsm     9               ; the object's axes in the view, * 128
bt_at           ds      1               ; in TREE
        org     y:$0010
mat8            dsm     9               ; and * 256
        org     y:$001f
face_bits       ds      1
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
tr_whole        ds      1
tr_part         ds      1
cl_t            ds      1
c_m1            dc      -1
c_2             dc      2
c_8             dc      8
c_40            dc      $000040
        IF      BIG
        ELSE
        org     y:$0040
LINE            ds      COLUMNS+32
        ENDIF

        org     y:LAMPS+32
cl_x            ds      1
cl_y            ds      1
ce_from         ds      1
la_x            ds      3
la_d            ds      1
la_power        ds      1
la_sum          ds      1
la_low          ds      1
st_at           ds      1
st_n            ds      1
si_colour       ds      1

; ==================================================================== commands

; What the internal memory has room for is what is done for each edge, each run and
; each pixel.

        org     p:$0000
start   movep   #1,x:<<M_PBC
        movep   #0,x:<<M_BCR
        ori     #3,mr
        movep   #>$544945,x:<<M_HTX     ; "TIE": flight.s wants to see that it runs
bo_next jsr     <bo_word                ; the rest of this program: how many words, 0 X, 1 Y or 2 P, where; 0 ends it
        tst     a
        jeq     <begin
        move    a1,x1
        jsr     <bo_word
        move    a1,x0
        jsr     <bo_word
        move    a1,r0
        do      x1,bo_block
        jsr     <bo_word
        jset    #0,x0,bo_y
        jset    #1,x0,bo_p
        move    a1,x:(r0)+
        jmp     <bo_put
bo_y    move    a1,y:(r0)+
        jmp     <bo_put
bo_p    move    a1,p:(r0)+
bo_put  nop
bo_block
        jmp     <bo_next

        org     p:$0020                 ; a word from the host
        movep   x:<<M_HRX,x:(r7)+
        nop

bo_word jclr    #0,x:<<M_HSR,*
        movep   x:<<M_HRX,a
        rts

; r6 = the queue while a command takes its words; ARGS_END before anything else
; uses it.
ARGS_END macro
        move    r6,x:q_out
        move    #-1,m6
        endm

; ==================================================================== the scan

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
        cmp     x1,b    (r1)-
        jeq     <ad_new
        jclr    #0,y:(r1)+,ad_far       ; no, it is as far out as that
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
        jmp     <sl_go

; An edge.
ev      move    r6,r7
        move    (r6)+
        move    x:(r6)+,x0
        mpy     x0,y1,a l:(r6)+,x
        move    x:<end,y0
        cmp     y0,a    x1,r3
        jge     <ev_border
ev_at   move    a1,x:<to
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

; DOS: 0x63CD0; record: flight.md#scan
; The surface ends.  If it was the first, the next one is seen.
ev_leave
        clr     a       x0,x:(r1)
ev_left move    a1,y:(r3)
        move    #SF_WHERE,n3
        move    r3,x1
        move    r5,b
        cmp     x1,b    y:(r3+n3),r0
        move    a1,y:(r3+n3)
        jne     <lv_under
        jsr     <run_here
        move    x:<sorted,a
        tst     a       x:<c_1,x0
        jeq     <lv_look
        sub     x0,a    x:<top,r0       ; the last one is the next
        move    a1,x:<sorted
        nop
        move    x:(r0)-,r5
        move    r0,x:<top
lv_first
        move    #SF_WHERE,n5
        move    y:<c_m1,x0
        move    x0,y:(r5+n5)
        jmp     <ev_next
lv_look jset    #23,x:<seg,lv_covered
        jsr     <under
        move    r5,a
        tst     a
        jne     <lv_first
        jmp     <ev_next
lv_under
        jsr     <take
        jmp     <ev_next

; DOS: 0x63E78; record: flight.md#scan
; None of its faces was open: the surface begins.
ev_fresh
        move    x:(r6),b
        tst     b       x:<c_1,a
        jeq     <fr_one
        move    b1,r2
        move    r1,x0
        cmp     x0,b    y0,x:(r2)
        move    y:<c_2,a
        jge     <fr_one
        move    y0,x:(r1)
        move    r2,r1
        nop
fr_one  move    y0,x:(r1)
        move    a1,y:(r3)+
        move    r1,y:(r3)+
        move    r7,y:(r3)-
        move    (r3)-
        move    r5,b
        tst     b       #>UNKNOWN,x0
        jeq     <en_first
        cmp     x0,b    r3,r0
        jeq     <en_put
        move    r5,r2
        jsr     <nearer
        move    r0,a
        move    r3,x0
        cmp     x0,a    x:<top,r0
        jne     <en_put
        move    x:<sorted,a             ; it is in front of the first
        move    x:<c_1,x0
        add     x0,a    (r0)+
        move    a1,x:<sorted
        move    r0,x:<top
        move    #SF_WHERE,n5
        move    r5,x:(r0)
        move    r0,y:(r5+n5)
        jsr     <run_partner
en_now  move    #SF_WHERE,n3
        move    y:<c_m1,x0
        move    x0,y:(r3+n3)
        move    r3,r5
        jmp     <ev_next
en_first
        move    x:<from,x0
        move    x:<to,b
        cmp     x0,b    b1,x1
        jle     <en_now
        move    x1,x:<from
        jmp     <en_now

; ----------------------------------------------------------------- to the host

; Target artefact: a line's pixels as words for the display, and whether there
; is one.  Each byte of a colour's CODES has a bit of a plane; eight pixels go
; into the accumulators, then the bytes p of the first eight of a group come
; together with the bytes q of the others.
; x0 = p2 p1 p0, x1 = q2 q1 q0, y1 = $ff: p0 q0, p1 q1, p2 q2; what is above is not
; looked at.
MERGE   macro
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

sl_end  move    x:<span_at,r0           ; the last span's end
        move    x:<span_end,x0
        move    y:<c_m1,x1
        move    x0,x:(r0)
        move    x1,x:<last_group
        move    #SPANS+1,r3
sp_one  move    x:<span_at,x0
        move    r3,a
        cmp     x0,a    x:<c_1,x1
        jge     <sl_none
        move    x:(r3)+,x0              ; the first pixel
        move    x:(r3)+,b               ; behind the last
        move    #<$08,y0            ; / 16
        mpy     x0,y0,a
        sub     x1,b    a1,a
        move    b1,x0
        mpy     x0,y0,b x:<last_group,x0
        move    b1,b
        cmp     x0,a
        jgt     <sp_apart
        tfr     x0,a                    ; the one before had this group
        add     x1,a
sp_apart
        cmp     a,b     a1,x0
        jlt     <sp_one
        move    b1,x:<last_group
        sub     x0,b
        add     x1,b    x0,x1
        move    x:<c_80,y0
        mpy     x1,y0,a b1,n3
        move    a0,a
        add     b,a     y:<c_8,y0
        mpy     x1,y0,b #>LINE+16,x0
        move    b0,b
        add     x0,b
        jclr    #1,x:<<M_HSR,*
        movep   a1,x:<<M_HTX
        move    b1,x:<run_from          ; where they are
        move    b1,r4
        move    n3,x:<run_n             ; so many are left
        move    #14,n2
cp_next move    #0,r1                   ; from here on so many of one colour
        move    r4,r2
        move    y:(r4),a
cp_like move    y:(r2)+,x0              ; the first, the last, all between them
        cmp     x0,a    y:(r2+n2),x0
        jne     <cp_told
        cmp     x0,a    y:(r2)+,x0
        jne     <cp_told
        clr     b       x:<c_1,x1
        do      #14,cp_all
        cmp     x0,a    y:(r2)+,x0
        tne     x1,b
cp_all  tst     b       x:<run_n,b
        jne     <cp_told
        sub     x1,b    r2,r4
        move    b1,x:<run_n
        move    (r1)+
        jne     <cp_like
cp_told move    r1,b
        tst     b
        jne     <cp_same
        move    y:(r4)+,r0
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
        do      #9,cp_words
        jclr    #1,x:<<M_HSR,*
        movep   y:(r6)+,x:<<M_HTX
cp_words
        move    (r4)-                   ; it was one ahead
        move    x:<run_n,a
        move    x:<c_1,x0
        sub     x0,a
        move    a1,x:<run_n
cp_rest jne     <cp_next
        move    x:<run_from,r4          ; the line is empty again
        move    n3,x1
        move    y:<c_8,y0
        mpy     x1,y0,a x:<c_clear,x0
        move    a0,n4
        nop
        rep     n4
        move    x0,y:(r4)+
        jmp     <sp_one

sl_none clr     a
        jclr    #1,x:<<M_HSR,*
        movep   a1,x:<<M_HTX
        move    #1,n1
        move    x:<line,a
        move    x:<c_1,x0
        add     x0,a    x:band_1,x1
        cmp     x1,a    a1,x:<line
        bchg    #23,y:<dither
        jne     <sl
        jmp     <scanned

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
        move    x1,x:<from
        move    y:(r0),a                ; its colour
        tst     a       b1,x:<run_n
        jeq     <run_none               ; the 68030 has drawn it
        move    x:<span_end,b
        cmp     x0,b    a1,r6
        jeq     <run_joins
        move    x:<span_at,r0
        nop
        jset    #6,x:<span_at,run_many
run_apart
        move    b1,x:(r0)+
        move    x0,x:(r0)+
        move    r0,x:<span_at
run_joins
        move    x:<c_pixels,b
        add     x0,b    x1,x:<span_end
        tst     a       b1,r4
        jpl     <run_ramp
        rep     x:<run_n
        move    a1,y:(r4)+
run_none
        rts
run_ramp
        move    x0,x:<run_from
        move    #SF_EDGE,n5
        move    x:<run_right,a
        move    y:(r5+n5),r2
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
        sub     y0,a    x:<c_100,x1        ; the way
        cmp     x1,a    b1,x1
        jge     <run_wide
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
rb_way  and     y1,a    x:<c_10,y1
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
        move    #<$78,y1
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

; r1 groups of one colour, a: no pixel, which a group never has, and 1024 * how many + the colour's place.  The 68030 takes
; the second word without asking.
cp_same move    r1,x0
        move    #>$000200,y0
        mpy     x0,y0,b
        move    b0,b
        add     a,b
        clr     a
        jclr    #1,x:<<M_HSR,*
        movep   a1,x:<<M_HTX
        jclr    #1,x:<<M_HSR,*
        movep   b1,x:<<M_HTX
        move    x:<run_n,a
        tst     a
        jmp     <cp_rest

; A surface that opens behind others, r3, to the top of STACK.
en_put  move    x:<top,r0
        clr     a       #SF_WHERE,n3
        move    a1,x:<sorted
        move    (r0)+
        move    r0,x:<top
        move    r3,x:(r0)
        move    r0,y:(r3+n3)
        jmp     <ev_next

; The edge is further on the left than x * 256 can say: it comes before all others.
ad_far  move    r2,x:(r7)
        move    l:-(r1),ab
        move    (r1)+
        move    ab,l:(r0)-
        move    #active,r3
        move    r1,y:(r0)
        move    x:(r3),x1
        move    x1,x:(r0)
        move    r0,x:(r3)
        move    r3,x1
        move    r7,b
        cmp     x1,b
        jne     <af_on
        move    r0,r7                   ; there was none before it
af_on   move    r2,r0
        jmp     <ad

; DOS: 0x626C0, 0x627F1; record: flight.md#scan
; r5 = the first surface, 0 or UNKNOWN; r7 = the edge, r3 = its surface, r1 = its
; first face; n1 = 1.
scan    clr     a       x:band_0,b
        move    b1,x:<line
        move    a1,x:<marks_open
        move    #>ROWS,x0
        add     x0,b    #>OUT_ROWS-ROWS,x0
        move    b1,x:<row_at
        add     x0,b
        move    b1,r0
        jclr    #0,x:<line,sc_even
        move    x:<c_ended,a
sc_even move    a1,y:<dither
        move    #1,n1
        move    r0,x:<rows_at
        move    #NO_EDGE,r0
        nop
        move    r0,x:<active
        jmp     <sl

; Where the line's first edge is in the outline.
sl_go   move    x:<rows_at,r0
        move    x:<active,r6
        IF      SOUND
        move    y:(r0)+,y0
        ELSE
        move    y:(r0)+,r2
        ENDIF
        move    r0,x:<rows_at
        move    x:<c_15,y1
        clr     b       (r6)+
        move    x:(r6)-,x0
        mpy     x0,y1,a x:<c_w,x1
        tmi     b,a
        cmp     x1,a    a1,x:<from
        jge     <sl_none
        IF      SOUND
        jmp     >so_packed
        ENDIF
so_find move    l:(r2)+,x               ; the stretch of the outline where the first edge is
        cmp     x1,a
        jlt     <so_covered
        cmp     x0,a    x0,b
        jge     <so_find
        move    x:<c_1,x0
        jmp     <so_there
so_covered
        tfr     x1,b    x:<c_w,x0
        cmp     x0,b    x1,x:<from
        jge     <sl_none
        move    y:<c_m1,x0
        move    (r2)-
so_there
        move    b1,x:<end
        move    x0,x:<seg
        move    r2,x:<mask
        clr     a       #STACK,r0
        move    a1,r5
        move    r0,x:<top
        move    a1,x:<sorted
        move    #SPANS,r0
        move    y:<c_m1,x0
        move    r0,x:<span_at
        move    x0,x:<span_end
        jmp     <ev

; so many pieces on one line: what is between them is copied as empty space
run_many
        move    r0,b
        move    #>SPANS+126,y0
        cmp     y0,b    x:<span_end,b
        jne     <run_apart
        jmp     <run_joins

; 256 columns and more, a of them: the same without a table.
run_wide
        move    a1,y0
        move    y:(r0),b
        not     b
        and     y1,b
        move    b1,b
        sub     x0,b
        jeq     <run_even
        tfr     b,a
        abs     a
        move    a1,y1
        clr     a
        move    y1,a0
        asl     a
        andi    #$fe,ccr
        rep     #24
        div     y0,a
        move    x:<c_high,y1
        move    a0,a
        jmp     <rb_way

; DOS: 0x62A72 and eight more, 0x62EC3; record: flight.md#outline, #scan
; The edge is behind the end of the outline's stretch: one stretch further.
ev_border
        move    r5,a
        tst     a       #>NO_EDGE,x0
        jne     <eb_goes_on
        move    r7,b
        cmp     x0,b
        jeq     <er_close               ; nothing is left on this line
eb_goes_on
        jset    #23,x:<seg,eb_covered
        move    y0,x:<to
        tst     a       y:<c_m1,x0
        move    x0,x:<seg
        jeq     <eb_ran
        move    r3,x0
        cmp     x0,a
        jeq     <eb_here
        jsr     <run_partner
        jmp     <eb_ran
eb_here jsr     <run_edge
eb_ran  move    x:<end,a
        move    x:<c_w,x0
        cmp     x0,a    x:<mask,r0
        jge     <er_close
        move    x:(r0),a
        cmp     x0,a
        jge     <er_close
        move    a1,x:<end
        move    a1,x:<from
eb_again
        move    r7,r6
        move    x:<c_15,y1
        jmp     <ev
eb_covered
        move    x:<c_1,x0
        cmp     x0,a    x0,x:<seg       ; UNKNOWN
        jne     <eb_known
        jsr     <under
        move    r5,a
        tst     a       #SF_WHERE,n5
        jeq     <eb_known
        move    y:<c_m1,x0
        move    x0,y:(r5+n5)
eb_known
        move    x:<mask,r0
        nop
        move    y:(r0)+,x0
        move    x0,x:<end
        move    r0,x:<mask
        jmp     <eb_again

; The line's end: what is open is closed.
er_close
        move    r5,b
        move    #>UNKNOWN,x0
        cmp     x0,b    #SF_WHERE,n5
        jle     <er_stack
        clr     a
        move    a1,y:(r5)
        move    a1,y:(r5+n5)
er_stack
        move    x:<top,r0
        move    #>STACK,x0
        clr     a       #SF_WHERE,n2
er_one  move    r0,b
        cmp     x0,b
        jeq     <er_closed
        move    x:(r0)-,r2
        nop
        move    a1,y:(r2)
        move    a1,y:(r2+n2)
        jmp     <er_one
er_closed
        move    x:<marks_open,a
        tst     a
        jne     <close_marks
        jmp     <sl_end

; DOS: 0x63CD0; record: flight.md#scan
; The first surface ends under the cockpit: what follows it is asked for later.
lv_covered
        move    x:<top,a
        move    #>STACK,x0
        cmp     x0,a    #UNKNOWN,r5
        jne     <ev_next
        move    #0,r5
        jmp     <ev_next

; DOS: 0x64668; record: flight.md#order
; r5 = the first of the surfaces in STACK, which is taken out, or 0.
under   move    x:<top,r0
        move    #>STACK,x0
        move    r0,a
        cmp     x0,a    #0,r5
        jeq     <un_none
        move    x:(r0)-,r5
un_more move    r0,a
        move    #>STACK,x0
        cmp     x0,a    #SF_WHERE,n5
        jeq     <un_found
        move    x:(r0)-,r2
        move    r0,x:un_at
        move    r5,r0
        jsr     <nearer
        move    r0,r5
        move    x:un_at,r0
        jmp     <un_more
un_found
        move    y:(r5+n5),r0

; r0 = a place in STACK: what is there is out.
take    move    x:<top,r2
        move    r0,a
        move    r2,x0
        cmp     x0,a    x:<sorted,b
        jeq     <tk_last
        move    #SF_WHERE,n4
        move    x:(r2),r4
        clr     a
        move    r4,x:(r0)
        move    r0,y:(r4+n4)
        move    a1,x:<sorted
        jmp     <tk_out
tk_last tst     b       x:<c_1,x0
        jeq     <tk_out
        sub     x0,b
        move    b1,x:<sorted
tk_out  move    (r2)-
        move    r2,x:<top
un_none rts

; DOS: 0x64720; record: flight.md#order
; r0, r2 = two surfaces: r0 = the one before the other.  Keeps r1, r3, r5, r7.
nearer  move    x:(r0),a
        move    x:(r2),x0
        cmp     x0,a    r2,x1
        jne     <nr_apart
        jset    #B_SINGLE,x0,nr_singles
        move    r0,a                    ; parts of one object: as they were drawn
        cmp     x1,a
        jle     <nr_first
        move    r2,r0
nr_first
        rts
; Two surfaces that are not of one object: a, x0 = whose r0 and r2 are.
nr_apart
        jset    #B_SINGLE,x0,nr_other_single
        move    a1,x0
        jset    #B_SINGLE,x0,nr_this_single
        move    r0,r6                   ; two meshes: apart along an axis, and the eye beside one
        move    r2,r4
        move    (r6)+
        move    (r4)+
        do      #3,nr_axes
        move    x:(r4)+,x0
        move    x:(r4)+,b
        move    x:(r6)+,a
        cmp     a,b     x:(r6)+,x1      ; the other one's most, this one's least
        jgt     <nr_overlap
        tst     a
        jmi     <nr_this
        tst     b
        jpl     <nr_that
nr_overlap
        tfr     x0,b
        cmp     x1,b    x1,a
        jlt     <nr_next
        tst     a
        jpl     <nr_this
        tst     b
        jpl     <nr_next
nr_that enddo
        move    r2,r0
        rts
nr_this enddo
        rts
nr_next nop
        nop
nr_axes jmp     <question

nr_singles                              ; the later one
        move    #SF_KEY,n0
        move    #SF_KEY,n2
        nop
        move    x:(r0+n0),a
        move    x:(r2+n2),x0
        cmp     x0,a
        jge     <nr_later
        move    r2,r0
nr_later
        rts

nr_other_single
        move    a1,x0
        jset    #B_SINGLE,x0,nr_singles
        move    r2,r4
        move    r0,r6
        jmp     <nr_mixed
nr_this_single
        move    r0,r4
        move    r2,r6
nr_mixed                                ; r4 is no mesh, r6 is one
        move    #3,n4
        move    r4,y0
        move    r6,y1
        move    x:(r4+n4),b
        move    #>$800100,x0
        cmp     x0,b    x:(r6),a
        jle     <nr_mesh                ; behind everything
        move    #<$01,x0
        add     x0,a    x:(r4),x0
        cmp     x0,a    #SF_KEY,n4
        jeq     <nr_own
        move    (r4)+
        move    (r6)+
        do      #3,nr_sides
        move    x:(r4)+,b
        move    x:(r6)+,x0
        cmp     x0,b    x:(r6)+,x1
        jgt     <nr_beyond_least
        tfr     x0,a
        tst     a
        jmi     <nr_ends_mesh
nr_ends_single
        enddo
        move    y0,r0
        rts
nr_beyond_least
        cmp     x1,b    x1,a
        jlt     <nr_within
        tst     a
        jmi     <nr_ends_single
nr_ends_mesh
        enddo
nr_mesh move    y1,r0
        rts
nr_within
        nop
        nop
nr_sides
nr_single
        move    y0,r0
        rts
nr_own  move    #SF_KEY,n6              ; of the same object: as they were made
        nop
        move    x:(r6+n6),a
        move    x:(r4+n4),x0
        cmp     x0,a
        jgt     <nr_single
        jmp     <nr_mesh

; DOS: 0x1BBF4, 0x52EA0; record: flight.md#order
; Two meshes whose boxes meet: the 68030 looks on which side of the first one's face
; the eye is, and the other object.  $800000, 256 * the number of r0's mesh, which face of it is seen;
; the same for r2.  The answer is 0 if r0 is the one before the other.
question
        move    r0,r4
        jsr     <qu_word
        move    #<$80,x0
        or      x0,a
        jclr    #1,x:<<M_HSR,*
        movep   a1,x:<<M_HTX
        move    r2,r4
        jsr     <qu_word
        jclr    #1,x:<<M_HSR,*
        movep   a1,x:<<M_HTX
        jclr    #0,x:<<M_HSR,*
        movep   x:<<M_HRX,a
        tst     a
        jeq     <qu_first
        move    r2,r0
qu_first
        rts
qu_word move    #SF_FACE,n4
        move    x:<c_80,y0
        move    y:(r4+n4),r6
        move    #SF_NAME,n4
        move    #<$7f,x0
        move    y:(r6),b
        and     x0,b    y:(r4+n4),x0
        mpy     x0,y0,a b1,x1
        mpy     x1,y0,b a0,a
        move    b1,x0
        or      x0,a
        rts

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
        add     b,a     x:<c_10,x0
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
        tst     b       y:<c_2,a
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
an_one  move    r1,b
        cmp     x0,b    x:(r1),a
        jge     <an_out
        cmp     y0,a
        jeq     <an_found
        move    (r1)+
        jmp     <an_one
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
an_next tfr     x0,a    x0,r0
        tst     a
        jne     <an_whose
        move    (r1)+                   ; it has none any more: the next one
        jmp     <another
an_it   move    #SF_FACE,n3
        nop
        move    r1,y:(r3+n3)
        move    #SF_EDGE,n3
        nop
        move    r0,y:(r3+n3)
an_out  rts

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
        clr     a       x:marks_first,r1
        move    a1,x:<marks_open
cm_one  move    r1,a
        tst     a       r1,r0
        jeq     <sl_end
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

begin   move    #QUEUE,r7
        move    #1023,m7
        move    #LINE,r0
        move    x:<c_clear,x0
        move    #COLUMNS+32,n0
        nop
        rep     n0
        move    x0,y:(r0)+
        movep   #$0c00,x:<<M_IPR
        bset    #0,x:<<M_HCR
        andi    #$fc,mr
        IF      SOUND
        jsr     >SYNTH+2
        ENDIF

main    move    x:q_out,r6
        move    #1023,m6
        jsr     <get
        move    a1,n0
        move    #commands,r0
        nop
        move    p:(r0+n0),r0
        nop
        jmp     (r0)

; the next word of the host, in a; x0 is lost
get     move    r6,x0
gt_wait move    r7,a
        cmp     x0,a
        jeq     <gt_wait
        move    x:(r6)+,a
        rts

; what the 68030 can ask for
commands
        dc      scan_all
        dc      load
        dc      load_y
        dc      load_p
        dc      load_l
        dc      ping
        dc      picture
        dc      an_object
        dc      lamps
        dc      a_mesh
        dc      strokes
        dc      flat
        dc      posts
        dc      stars
        dc      tell
        IF      SOUND
        dc      sound
        dc      SYNTH+4
        dc      unfold
        dc      fold
        ENDIF

; How much memory it took, bit 23: there was not enough and nothing follows.  Then the
; lines; nothing comes from the host while it takes them, except answers.
scan_all
        ARGS_END
        move    x:<arena,a
        IF      SOUND
        move    x:>hopped,x0
        sub     x0,a
        ENDIF
        move    x:overflow,x0
        or      x0,a
        jclr    #1,x:<<M_HSR,*
        movep   a1,x:<<M_HTX
        jset    #23,x0,main
        bclr    #0,x:<<M_HCR
        move    x:band_0,a              ; the next parts may not have all meshes
        tst     a
        jne     <sc_kept
        move    x:gap,x0
        move    x0,x:kept_gap
        move    x:<smooth,x0
        move    x0,x:kept_smooth
        move    x:<level,x0
        move    x0,x:kept_level
sc_kept move    r7,x:q_in
        move    #-1,m7
        jmp     <scan
scanned move    x:q_in,r7
        move    #1023,m7
        bset    #0,x:<<M_HCR
        jmp     <main

; how many words, where to, the words
load    jsr     <ld_where
        do      y0,ld_x_end
        jsr     <get
        move    a1,x:(r0)+
        nop
ld_x_end
        jmp     <ld_end
load_y  jsr     <ld_where
        do      y0,ld_y_end
        jsr     <get
        move    a1,y:(r0)+
        nop
ld_y_end
        jmp     <ld_end
load_l  jsr     <ld_where               ; pairs: X, Y
        do      y0,ld_l_end
        jsr     <get
        move    a1,x:(r0)
        jsr     <get
        move    a1,y:(r0)+
        nop
ld_l_end
ld_end  ARGS_END
        jmp     <main
ld_where
        jsr     <get
        move    a1,y0
        jsr     <get
        move    a1,r0
        rts

; the 68030 gets a word when all before it is done
        IF      SOUND
        ELSE                            ; with SOUND it is behind PACKED
ping    ARGS_END
        clr     a
        jclr    #1,x:<<M_HSR,*
        movep   a1,x:<<M_HTX
        jmp     <main
; As `roomy` with SOUND, but there is no second region: from then on all goes into the last words before the meshes.
; Nobody sees that picture.  Changes a, x0
roomy   move    x:<arena,a
        move    x:<c_10,x0
        add     x0,a    x:arena_end,x0
        cmp     x0,a
        jle     <ro_done
        tfr     x0,a    x:<c_10,x0
        sub     x0,a
        move    a1,x:<arena
        jmp     <rc_full
ro_done rts
        ENDIF

; ================================================================= a picture

; A new picture: how far its memory goes; the first of its lines that are wanted and the
; one behind the last.
picture jsr     <get
        move    a1,x:arena_end
        jsr     <get
        move    a1,x:band_0
        jsr     <get
        move    a1,x:band_1
        ARGS_END
        clr     a       #ROWS,r0
        do      x:<c_h,pi_rows
        move    a1,x:(r0)+
        nop
pi_rows
        move    #>ARENA,x0
        move    x0,x:<arena
        move    a1,x:surface_n
        move    a1,x:used
        move    a1,x:marks_n
        move    a1,x:marks_first
        move    a1,x:lamps_n
        move    a1,x:overflow
        IF      SOUND
        move    a1,x:>hopped
        ENDIF
        move    a1,x:<tr_step
        move    x:<c_1,x0
        move    x0,x:single_n
        move    #kept_gap,r0
        move    #begun_gap,r1
        move    x:band_0,a
        tst     a
        jne     <pi_begun               ; another part of the same picture
        do      #3,pi_begun
        move    x:(r0)+,x0
        move    x0,x:(r1)+
pi_begun
        move    x:begun_gap,x0
        move    x0,x:gap
        move    x:begun_smooth,x0
        move    x0,x:<smooth
        move    x:begun_level,x0
        move    x0,x:<level
        jmp     <main

; An object: its axes in the view, 1.15 * 256; the light in it, the same; where it
; is in the view; its axes in the world, columns and the middle one turned round,
; 1.15 * 4 or, if it is a large one, * 16; from the camera in the world / 32, * 256;
; its number; [EB6AE]; O_ bits.
an_object
        move    #mat8,r4
        move    #mat7,r5
        do      #9,ob_axes
        jsr     <get
        move    a1,y:(r4)+
        asr     a
        move    a1,y:(r5)+
        nop
ob_axes
        move    #lamp,r0
        move    #3,n0
        do      #3,ob_lamp
        jsr     <get
        move    a1,x:(r0)
        move    a1,y:(r0)
        neg     a
        move    a1,x:(r0+n0)
        move    a1,y:(r0+n0)
        move    (r0)+
        nop
ob_lamp
        move    #place,r0
        jsr     <three
        move    #rows,r0
        jsr     <three
        jsr     <three
        jsr     <three
        move    #world,r0
        jsr     <three
        jsr     <get
        move    a1,x:object
        jsr     <get
        move    a1,x:radius
        jsr     <get
        move    a1,x:<o_flags
        ARGS_END
        jmp     <main
three   do      #3,th_got
        jsr     <get
        move    a1,x:(r0)+
        nop
th_got  rts

; DOS: 0x57158; record: flight.md#lights
; The explosions near the object: how many; x, y, z in its model, power.
lamps   jsr     <get
        move    a1,x:lamps_n
        tst     a       #LAMPS,r0
        jeq     <lp_none
        do      a1,lp_got
        do      #4,lp_one
        jsr     <get
        move    a1,y:(r0)+
        nop
lp_one  nop
        nop
lp_got
lp_none ARGS_END
        jmp     <main

; DOS: 0x1D4F0, 0x1D61B; record: flight.md#mesh
; A mesh: where it is, its number, M_ bits: its vertices into the view, which faces
; can be seen, and those as edges.
a_mesh  jsr     <get
        move    a1,x:mesh_now
        jsr     <get
        move    a1,x:name_now
        jsr     <get
        move    a1,x:<m_flags
        ARGS_END
        jset    #M_STATE,x:<m_flags,me_state
me_stated
        move    x:surface_n,a           ; [D4030] from 1 on
        move    #>$7e,x0
        cmp     x0,a    x:mesh_now,r3
        jge     <me_limit
        move    (r3)+
        move    y:(r3)-,x0
        move    x:used,a
        add     x0,a    #>$c000,x1
        cmp     x1,a    a1,x:size_now
        jgt     <me_limit
        move    #8,m5
        jsr     <box
        jeq     <me_out
        clr     a       #VERTICES,r1
        move    a1,x:seen_n
        move    y:(r3),r0
        move    #mat7,r5
        jset    #O_FAR,x:<o_flags,me_far
        do      x:(r3),ms_vertex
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
        move    a1,x:(r1)
        move    y0,y:(r1)-              ; not lit yet
        tst     a       #V_PLACE,n1
        jmi     <ms_behind
        jsr     <project
ms_behind
        move    #V_NORMAL,n1
        nop
        move    r2,x:(r1+n1)
        move    (r1)+n1
        move    (r1)+
ms_vertex
        jmp     <me_edges
me_far  do      x:(r3),mf_vertex        ; the same, four times as large
        move    r0,r2
        move    x:(r0)+,x0      y:(r5)+,y0
        move    x:(r0)+,x1
        move    x:(r0)+,y1
        mpy     x0,y0,a y:(r5)+,y0
        mac     x1,y0,a y:(r5)+,y0
        mac     y1,y0,a y:(r5)+,y0
        mpy     x0,y0,b y:(r5)+,y0
        mac     x1,y0,b y:(r5)+,y0
        mac     y1,y0,b y:(r5)+,y0
        asl     a
        asl     b
        asl     a       x:<place+1,y1
        asl     b
        add     y1,b    x:<place,y1
        add     y1,a
        move    x:-(r0),y1
        move    (r0)+
        move    ab,l:(r1)+
        mpy     x0,y0,a y:(r5)+,y0
        mac     x1,y0,a y:(r5)+,y0
        mac     y1,y0,a x:<c_high,y0
        asl     a       x:<place+2,x0
        asl     a       y0,y:(r1)
        add     x0,a    #V_PLACE,n1
        move    a1,x:(r1)-
        tst     a
        jmi     <mf_behind
        jsr     <project
mf_behind
        move    #V_NORMAL,n1
        nop
        move    r2,x:(r1+n1)
        move    (r1)+n1
        move    (r1)+
mf_vertex
me_edges
        clr     a       #EDGES,r0
        move    #E_SIZE,n0
        move    (r3)+
        do      x:(r3)+,ms_edges
        move    a1,x:(r0)+n0
        nop
ms_edges
        move    #mat8,r5
        move    y:(r3),r2
        do      x:(r3),ms_faces
        move    r2,x:<face_now
        jsr     <front
        move    y:(r2),y0
        move    y0,x:<flags_now
        jpl     <ms_front
        move    x:<c_0,x0
        move    x0,x:<facing
        jclr    #B_BACK,y:(r2)+,ms_unseen
        move    #>lamp+3,x0
        jmp     <ms_sides
ms_front
        move    x:<c_1,x0
        move    x0,x:<facing
        move    (r2)+
        move    #>lamp,x0
ms_sides
        move    x0,x:<lamp_now
        move    y:(r2)+,r6              ; its corners
        move    y:<c_2,x0
        move    y:(r2),a
        cmp     x0,a
        jne     <ms_polygon
        jsr     <segment                ; a line
        jeq     <ms_unseen
        jmp     <ms_seen
ms_polygon
        move    a1,x:<corners
        jsr     <in_sight
        jeq     <ms_unseen
ms_seen bset    #2,x:<facing
        move    x:seen_n,a
        move    x:<c_1,x0
        add     x0,a
        move    a1,x:seen_n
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
        move    x:seen_n,b
        tst     b       x:<arena,r1
        jeq     <me_out

; its surface, then a place for each face that is drawn
        move    x:<arena,a
        move    #>SF_SIZE,x0
        add     x0,a    r1,x:<surface_now
        move    a1,x:<slot_now
        add     b,a     x:arena_end,x0
        cmp     x0,a    a1,x:<arena
        jgt     <me_full
        move    x:size_now,x0
        move    x0,x:used
        move    x:surface_n,a
        move    x:<c_1,x0
        add     x0,a    x:object,x1
        move    a1,x:surface_n
        clr     a       x1,x:(r1)       ; SF_OBJECT
        move    a1,y:(r1)+              ; SF_COUNT
        move    r1,r2
        nop
        move    (r2)+
        move    (r2)+
        move    a1,y:(r2)+              ; SF_WHERE
        jsr     <in_world               ; SF_BOX
        move    x:<surface_now,x0
        move    x0,x:(r1)-              ; SF_KEY
        move    x:name_now,x0
        move    x0,y:(r1)               ; SF_NAME
        move    x:mesh_now,r3
        move    #M_TREE,n3
        nop
        move    (r3)+n3
        nop
        move    y:(r3),x0               ; what is painted on it
        move    x:marks_n,a
        add     x0,a    x:<c_80,x1
        jclr    #M_MARKS,x:<m_flags,me_unmarked
        cmp     x1,a    a1,x1
        jge     <me_no_marks
        move    x1,x:marks_n
        jmp     <me_marked
me_no_marks
        bset    #22,x:overflow
me_unmarked
        bclr    #M_MARKS,x:<m_flags
me_marked
        move    x:(r3)-,a
        tst     a       #TREE,r2
        jeq     <me_in_turn

; DOS: 0x1E388; record: flight.md#faces
; The faces along the mesh's tree, the nearest first.
        clr     b
        move    b1,x:(r2)+
        move    r2,y:bt_at
bt_down tst     a       a1,r2
        jeq     <bt_up
        move    y:bt_at,r3
        move    #F_FACING,n2
        move    a1,x:(r3)+
        move    r3,y:bt_at
        jset    #0,x:(r2+n2),bt_near
        move    #F_NEAR,n2
        nop
        move    y:(r2+n2),a
        jmp     <bt_down
bt_near move    #F_NEAR,n2
        nop
        move    x:(r2+n2),a
        jmp     <bt_down
bt_up   move    y:bt_at,r3
        nop
        move    x:-(r3),a
        tst     a       a1,r2
        jeq     <bt_done
        move    r3,y:bt_at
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
me_in_turn                              ; it has no tree
        move    y:(r3),r2
        do      x:(r3),mt_faces
        move    r2,x:<face_now
        move    #F_FACING,n2
        nop
        jclr    #2,x:(r2+n2),mt_drawn
        jsr     <face
mt_drawn
        move    x:<face_now,r2
        move    #F_SIZE,n2
        nop
        move    (r2)+n2
        nop
mt_faces
bt_done move    x:<surface_now,r1
        move    #SF_END,n1
        move    x:<slot_now,x0
        move    x0,y:(r1+n1)
        jmp     <me_out
        IF      SOUND
me_full jmp     >me_hop
        ELSE
me_full bset    #23,x:overflow
        move    x:<surface_now,x0
        move    x0,x:<arena
        ENDIF
me_out  move    #-1,m5
        jmp     <main
me_limit                                ; there are as many as DOS draws
        bset    #22,x:overflow
        jmp     <main

; DOS: 0x5A2A8, 0x5A458, 0x5A608, 0x5A7F4, 0x1D61B; record: flight.md#box
; r3 = mesh: whether its box can be in the view; crosses, near.  Z: it cannot.
; Keeps r3.
box     move    #M_BOX,n3
        move    #mat7,r5
        move    #bounds,r4
        move    #place,r2
        do      #3,bx_axis
        move    r3,r0
        move    n3,n0
        nop
        move    (r0)+n0
        clr     a       y:(r5)+,y0
        clr     b
        do      #3,bx_part
        move    x:(r0),x0
        move    y:(r0)+,x1
        jclr    #23,y0,bx_up
        mac     x1,y0,a
        mac     x0,y0,b y:(r5)+,y0
        jmp     <bx_next
bx_up   mac     x0,y0,a
        mac     x1,y0,b y:(r5)+,y0
bx_next nop
        nop
bx_part
        move    (r5)-
        jclr    #O_FAR,x:<o_flags,bx_small
        asl     a
        asl     b
        asl     a
        asl     b
bx_small
        move    x:(r2)+,x0
        add     x0,a
        add     x0,b    a1,x:(r4)+
        move    b1,x:(r4)+
        nop
bx_axis
        clr     b       x:<c_1,x1
        move    b1,x:<crosses
        move    b1,x:near
        move    x:bounds+4,a
        asr     a       x:radius,x0
        asr     a
        move    a1,a
        tst     a
        jpl     <bx_before
        move    x1,x:<crosses
        jmp     <bx_near
bx_before
        cmp     x0,a
        jge     <bx_clear
bx_near move    x1,x:near
bx_clear
        move    x:bounds+5,b
        tst     b       #bounds,r4
        jmi     <bx_out
        move    b1,x1                   ; the farthest
        move    x:(r4)+,x0
        jsr     <bx_side
        jeq     <bx_out
        move    x:(r4)+,x0
bx_side move    x:(r4)+,a
        tst     a
        jpl     <bs_right
        neg     a
        cmp     x1,a                    ; all of it is left of the view
        jge     <bx_out
        jmp     <bx_in
bs_right
        tfr     x1,a
        cmp     x0,a
        jle     <bx_out
bx_in   move    x:<c_1,a
        tst     a
        rts
bx_out  clr     a
        rts

; DOS: 0x1D61B; record: flight.md#box
; The mesh's box in the world: least, most * 3 at (r1)+, / 32 * 256 with 16 bits.
in_world
        move    x:mesh_now,r3
        move    #M_BOX,n3
        move    #rows,r4
        move    #world,r2
        move    (r3)+n3
        jclr    #O_OWN,x:<o_flags,iw_still
        do      #3,iw_axis
        move    r3,r0
        clr     a       x:(r4)+,y0
        clr     b
        do      #3,iw_part
        move    x:(r0),x0
        move    y:(r0)+,x1
        jclr    #23,y0,iw_up
        mac     x1,y0,a
        mac     x0,y0,b x:(r4)+,y0
        jmp     <iw_next
iw_up   mac     x0,y0,a
        mac     x1,y0,b x:(r4)+,y0
iw_next nop
        nop
iw_part
        move    (r4)-
        move    l:<c_round,x
        add     x,a     x:<c_80,y0
        sub     x,b     a1,x0
        mpy     x0,y0,a b1,x1
        mpy     x1,y0,b x:(r2)+,x0
        move    a0,a
        move    b0,b
        add     x0,a
        add     x0,b    a1,x:(r1)+
        move    b1,x:(r1)+
        nop
iw_axis rts
iw_still                                ; turned with the view: the box as it is
        do      #3,is_axis
        move    x:(r3),a
        move    y:(r3)+,b
        jclr    #O_FAR,x:<o_flags,is_small
        asl     a
        asl     b
        asl     a
        asl     b
is_small
        rep     #6
        asr     a
        rep     #6
        asr     b
        move    a1,x0
        move    b1,x1
        move    x:<c_80,y0
        mpy     x0,y0,a x:(r2)+,x0
        mpy     x1,y0,b
        move    a0,a
        move    b0,b
        add     x0,a
        add     x0,b    a1,x:(r1)+
        move    b1,x:(r1)+
        nop
is_axis rts

; DOS: 0x1E0F9; record: flight.md#faces
; A face: its colour, then its edges, then what is painted on it.
face    move    #F_COUNT,n2
        nop
        move    y:(r2+n2),x0
        move    x0,x:<corners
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
        move    x0,x:tr_surface
        move    r0,x:<tr_first
        move    x:<c_least,x0
        move    x0,x:(r0)
        clr     a       x:<face_now,r2
        move    a1,x:<tr_second
        move    y:<c_2,x0
        move    x:<corners,a
        cmp     x0,a
        jeq     <fc_line
        jsr     <polygon
        jmp     <fc_edged
fc_line jsr     <stroke
fc_edged
        move    x:<face_now,r2
        jclr    #M_MARKS,x:<m_flags,fc_plain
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
hold    jes     <held
        and     y0,a
        rts

; DOS: 0x5ACC4, 0x5AD60; record: flight.md#projection
; r1 = vertex, not behind the eye: its place in the picture.  Keeps r0, r1, r2.
; What is further out than 2^22 is held there.
project move    (r1)+
        move    #V_PLACE,n1
        move    x:(r1)-,x1
        tfr     x1,b    x:<c_15,y0
        cmp     y0,b    x:(r1),a
        jlt     <pj_close
pj_short
        abs     a
        move    a1,x0
        move    l:<c_half,a
        mac     x0,y0,a x:(r1),b
        andi    #$fe,ccr
        rep     #SHIFT+9
        div     x1,a
        tst     b       a0,a
        jpl     <pj_right
        neg     a
pj_right
        move    x:v_cx,x0
        add     x0,a    y:(r1),b
        move    a1,x:(r1+n1)
        abs     b
        move    b1,x0
        move    l:<c_half,a
        mac     x0,y0,a y:(r1),b
        andi    #$fe,ccr
        rep     #SHIFT+9
        div     x1,a
        move    a0,x0
pj_down move    x:v_aspect,y0
        move    l:<c_round,a
        mac     -x0,y0,a
        move    a1,a
        tst     b       x:v_cy,x0
        jpl     <pj_below
        neg     a
pj_below
        add     x0,a
        move    a1,y:(r1+n1)
        rts
pj_close                                ; so near that the quotient may have more than 16 bits
        abs     a       x:<c_80,y0
        mpy     x1,y0,b a1,x0
        move    b0,b
        cmp     x0,b    y:(r1),a
        jle     <pj_far
        abs     a
        cmp     a,b     x:(r1),a
        move    x:<c_15,y0
        jgt     <pj_short
pj_far  move    x:(r1),a
        jsr     <pj_long
        move    x:(r1),b
        tst     b       x:v_cx,x0
        jpl     <pj_rightwards
        neg     a
pj_rightwards
        add     x0,a
        move    a1,x:(r1+n1)
        move    y:(r1),a
        jsr     <pj_long
        move    a1,x0
        move    y:(r1),b
        jmp     <pj_down
pj_long abs     a       #>$200000>>SHIFT,y0     ; |a| * 256 / x1, rounded: at most 2^22
        mpy     x1,y0,b a1,x0
        clr     a
        move    x0,a0
        IF      BIG
        cmp     b,a     #>$000200,y0    ; * 512
        ELSE
        cmp     b,a     x:<c_100,y0
        ENDIF
        jge     <pj_most
        clr     a
        move    y0,a0
        mac     x0,y0,a
        andi    #$fe,ccr
        rep     #24
        div     x1,a
        move    a0,a
        rts
pj_most move    #>$3fffff,a
        rts

; Target artefact: x0 * y0 / x1, all positive, in a0.
quotient
        mpy     x0,y0,a
        andi    #$fe,ccr
        rep     #24
        div     x1,a
        rts

; ------------------------------------------------------------ behind the eye

; DOS: 0x5B090; record: flight.md#near-clip
; Where the edge from vertex r0, behind the eye, to r1 meets the eye's plane: r0 = a
; vertex with a place and a light of its own.  Keeps r1, r2, r4, r6.
clip
        IF      SOUND
        jsr     cl_room
        ELSE
        jsr     <roomy
        move    x:<arena,r3
        jsr     clip_place
        ENDIF
        clr     a
        jclr    #B_SMOOTH,x:<flags_now,cl_lit
        jsr     <cl_light
        move    r0,x:cl_behind
        move    r1,r0
        jsr     <cl_light
        move    x:cl_behind,r0
        move    (r1)+
        move    (r0)+
        move    y:(r1)-,a
        move    y:(r0),x0
        sub     x0,a    y:cl_t,x0
        move    a1,x1                   ; what the light changes
        move    x0,b                    ; the way * 128 is a number with a sign here
        jclr    #22,x0,cl_first_half
        move    #<$80,y1
        or      y1,b
cl_first_half
        move    x:<c_high,y1
        and     y1,b    y:(r0),x0
        move    b1,y0
        mpy     x1,y0,a
        and     y1,a
        add     x0,a
cl_lit  move    r3,r0
        move    (r3)+
        nop
        move    a1,y:(r3)+
        move    (r3)+
        move    (r3)+
        move    r3,x:<arena
        rts
; from a towards b as far as cl_t
between move    a1,x1
        sub     a,b     y:cl_t,y0
        move    b1,y1
        abs     b
        move    b1,x0
        move    l:<c_round,a
        mac     x0,y0,a
        move    a1,x0
        tfr     y1,b
        tst     b
        tfr     x1,a
        jmi     <bw_back
        add     x0,a
        rts
bw_back sub     x0,a
        rts
; The light of vertex r0 if nobody has asked for it yet: its normal is taken
; without its signs.  Keeps all r's.
cl_light
        move    (r0)+
        move    x:<c_high,x0
        move    y:(r0),a
        cmp     x0,a    #V_NORMAL-V_ZS,n0
        jne     <cl_known
        move    r4,x:cl_r4
        move    r0,x:cl_r0
        move    x:(r0+n0),r0
        move    x:<lamp_now,r4
        clr     a
        clr     b
        do      #3,cl_dot
        move    y:(r0)+,x0
        move    x:(r4)+,y0
        mac     x0,y0,a
        jclr    #23,x0,cl_positive
        add     y0,b                    ; + 2^16 of it
cl_positive
        nop
        nop
cl_dot
        asl     b       x:<c_ff,x0
        add     b,a     #0,x1
        jset    #0,a2,cl_minus          ; what 32 bits have of that
        move    x1,a2
        jmp     <cl_wrapped
cl_minus
        move    x0,a2
cl_wrapped
        tst     a       x:<c_high,y0
        jsr     <hold
        jset    #B_SIGNED,x:<flags_now,cl_new
        tst     a
        jpl     <cl_new
        clr     a
cl_new  move    x:cl_r0,r0
        move    x:cl_r4,r4
        move    a1,y:(r0)
cl_known
        move    (r0)-
        rts

; DOS: 0x5B658, 0x5B41C; record: flight.md#near-clip, #edges
; An edge or a line from vertex r0 to r1 in a mesh that reaches behind the eye: an
; end that is behind is replaced.  Z: both are.  Keeps r2, r4, r6.
ends    move    (r0)+
        move    (r1)+
        nop
        move    x:(r0)-,a
        move    x:(r1)-,b
        tst     a
        jmi     <ed_first
        tst     b       r0,x0
        jpl     <ed_there
        move    r1,r0
        move    x0,r1
        jsr     <clip
        move    r0,x0
        move    r1,r0
        move    x0,r1
ed_there
        move    x:<c_1,a
        tst     a
        rts
ed_first
        tst     b
        jmi     <ed_none
        jsr     <clip
        jmp     <ed_there
ed_none clr     a
        rts

; r6 = a line's vertices: its two ends.  Z: it is behind the eye.
segment move    x:(r6),r0
        move    y:(r6)+,r4
        move    #>lamp,x0               ; whatever side is seen
        move    x:(r6),r1
        move    x0,x:<lamp_now
        jclr    #0,x:<crosses,sg_whole
        jsr     <ends
        jeq     <ed_none
sg_whole
        move    #E_ENDS,n4
        move    x:<c_1,a
        tst     a       r0,x:(r4+n4)
        move    r1,y:(r4+n4)
        rts

; DOS: 0x5B578, 0x5B658; record: flight.md#edges
; r6 = a face's corners, a of them: whether it can show in the window; its new
; edges are looked at.
in_sight
        neg     a
        move    a1,x:<beyond            ; until all are above or below, or on the right
        move    a1,x:<left_of           ; until all are on the left
        neg     a       #V_PLACE,n1
        clr     b       #E_ENDS,n4
        move    b1,x:<in_it
        move    #V_PLACE,n0
        do      a1,is_corners
        move    x:(r6),r0
        move    y:(r6)+,r4
        move    x:(r6),r1               ; the next one
        move    x:(r4),a
        tst     a
        jne     <is_again
        jclr    #0,x:<crosses,is_whole
        jsr     <ends
        jeq     <is_behind
        move    #V_PLACE,n0
        move    #V_PLACE,n1
is_whole
        move    r0,x:(r4+n4)
        move    r1,y:(r4+n4)
        move    (r4)+
        move    y:(r0+n0),x0
        move    x:(r0+n0),x1
        move    x:(r1+n1),b
        sub     x1,b    x:<c_1,y0
        jpl     <is_right
        neg     b       y:<c_m1,y0
is_right
        move    y0,x:(r4)
        move    b1,y:(r4)+
        move    y:(r1+n1),a
        sub     x0,a    x:<c_1,y0
        jpl     <is_down
        neg     a       y:<c_m1,y0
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
is_high jsset   #0,x:<crosses,is_far
        move    x:(r1+n1),a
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
is_here move    y:<c_8,x0
        move    x0,x:(r4)
        bset    #0,x:<in_it
        jmp     <is_next
is_left move    y:<c_2,x0
        move    x0,x:(r4)
is_left_again
        move    x:<left_of,a
        move    x:<c_1,x0
        add     x0,a
        move    a1,x:<left_of
        jeq     <is_no
        jmp     <is_next
is_beyond
        move    x:<c_1,x0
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
is_behind
        move    x:<c_80,x0
        move    x0,x:(r4)
        bset    #0,x:<in_it
        move    #V_PLACE,n0
        move    #V_PLACE,n1
        jmp     <is_next
is_again
        move    x:(r4)+,x0              ; it is gone the other way now
        jset    #7,x0,is_behind_again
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
is_behind_again
        bset    #0,x:<in_it
        jmp     <is_next
is_no   enddo
        jmp     <is_nothing
is_next nop
        nop
is_corners
        move    x:<in_it,a
        tst     a
        jeq     <is_nothing
        rts
is_nothing                              ; if it reaches behind the eye it is looked at in any case
        jclr    #0,x:<crosses,is_hidden
        move    x:<face_now,r2
        move    #F_LIST,n2
        move    #1,n0
        move    y:(r2+n2),r6
        clr     b
        do      x:<corners,is_ends
        move    x:(r6)+,r0
        nop
        move    x:(r0+n0),a
        tst     a       x:<c_1,x0
        tmi     x0,b
is_ends tst     b
        rts
is_hidden
        clr     a
        rts
; ---------------------------------------------------------------------- light

; DOS: 0x1E7E4, 0x1E961; record: flight.md#light
; The colour of the face face_now, in a1.
light   move    x:<face_now,r2
        move    #MORE,r0
        move    (r2)+
        move    #>$3f,x1
        move    y:(r2)+,a
        and     x1,a    a1,y1
        move    a1,n0
        move    y:(r2),b                ; its flags, its number
        move    #<$7f,x0
        and     x0,b    b1,x:<flags_now
        move    b1,y:face_bits
        move    y1,a
        move    x:(r0+n0),x0
        add     x0,a    x:<c_ff,x0
        and     x0,a
        move    a1,a
        jclr    #O_OWN,x:<o_flags,colour
        jclr    #M_TARGET,x:<m_flags,lt_own
        and     x1,a    a1,x0           ; the target's: another one in its place
        move    a1,n0
        move    #CHOSEN,r0
        move    x0,a
        move    x:<c_80,x0
        and     x0,a    x:(r0+n0),x1
        or      x1,a
        move    a1,a
lt_own  move    a1,x:<colour_now
        clr     a
        move    a1,x:<smooth
        jclr    #B_SMOOTH,x:<flags_now,lt_flat
        bset    #0,x:<smooth
        move    #F_LIST-F_FLAGS,n2
        nop
        move    y:(r2+n2),r6
        do      x:<corners,lt_corners
        move    x:(r6)+,r1
        jsr     <shade
        nop
lt_corners
        jset    #7,x:<colour_now,lt_flat
        move    x:<colour_now,a
        jmp     <colour
lt_flat move    x:<face_now,r0
        move    x:<lamp_now,r4
        jsr     <dotted
        jpl     <lt_bright
        clr     a
lt_bright
        move    a1,x0
        move    x:<c_10,y0
        mpy     x0,y0,a x:<colour_now,b
        move    a1,x:<level
        move    b1,x0
        move    #>$7f,a
        and     x0,a
        jsr     <in_ramp

; a byte of RAW: the colour that it is
colour  move    y:<c_40,x0
        cmp     x0,a    a1,x0
        jge     <co_flat
        move    #>9,y0
        mpy     x0,y0,a
        move    a0,a
        move    #>RAMPS,x0
        add     x0,a    y:face_bits,x0
        or      x0,a
        rts
co_flat asl     a       #>COLOUR_FLAT+CODES,x0
        add     x0,a    y:face_bits,x0
        or      x0,a
        rts
; a = ramp a's byte in the light `level`
in_ramp move    a1,x0
        move    y:<c_8,y0
        mpy     x0,y0,a #>RAW0-1,x0
        move    a0,a
        add     x0,a    x:<level,x0
        sub     x0,a
        move    a1,r0
        nop
        move    x:(r0),a
        rts

; The light of vertex r1.  Keeps r2, r6.
shade   move    (r1)+
        jset    #B_BACK,x:<flags_now,sh_new     ; from the other side it is another light
        move    x:<c_high,x0
        move    y:(r1),a
        cmp     x0,a
        jne     <sh_known
sh_new  move    #V_NORMAL-V_ZS,n1
        move    x:<lamp_now,r0
        move    x:(r1+n1),r4
        jsr     <dotted
        jpl     <sh_bright
        jset    #B_SIGNED,x:<flags_now,sh_bright
        clr     a
sh_bright
        move    a1,y:(r1)
        move    x:lamps_n,a
        tst     a
        jne     <by_lamps
sh_known
        rts

; DOS: 0x1E961; record: flight.md#light, #lights
; What a lamps give to vertex r1 (at V_ZS).
by_lamps
        move    #LAMPS,r3
        do      a1,bl_lamps
        move    r3,r5
        move    #4,n3
        move    x:(r1+n1),r0
        move    (r3)+n3
        move    x:(r0)+,a               ; from the lamp
        move    #-1,m5
        nop
        move    y:(r5)+,x0
        sub     x0,a    y:(r5)+,x0
        move    a1,y:la_x
        abs     a       x:(r0)+,b
        sub     x0,b    a1,x1
        move    b1,y:la_x+1
        abs     b       y:(r5)+,x0
        move    b1,y1
        move    x:(r0),a
        sub     x0,a    x1,x0
        move    a1,y:la_x+2
        abs     a       y1,x1
        move    a1,y0                   ; |x|, |y|, |z| = x0, x1, y0
        tfr     x0,a
        cmp     x1,a
        jle     <bl_not_x
        cmp     y0,a
        jle     <bl_not_x
        move    y0,x0
        jmp     <bl_distance
bl_not_x
        tfr     x1,a
        cmp     x0,a
        jle     <bl_not_y
        cmp     y0,a
        jle     <bl_not_y
        move    y0,x1
        jmp     <bl_distance
bl_not_y
        tfr     y0,a
bl_distance                             ; DOS: 0x15AF0: the longest and a quarter of the others
        tfr     x0,b
        asr     b
        asr     b
        move    b1,b
        add     b,a
        tfr     x1,b
        asr     b
        asr     b
        move    b1,b
        add     b,a     y:(r5),x1
        move    x1,y:la_power
        move    y:<c_40,y0
        mpy     x1,y0,b a1,y:la_d
        move    b0,b
        cmp     b,a     a1,x1
        jgt     <bl_next                ; too far for it
        tst     a
        jeq     <bl_brightest
        move    #la_x,r5
        move    (r0)-
        clr     b       (r0)-
        move    b1,y:la_sum
        move    b0,y:la_low
        do      #3,bl_axes
        move    y:(r5)+,a
        abs     a       x:<c_15,y0
        move    a1,x0
        jsr     <quotient
        move    a0,x0
        move    y:<c_40,y0
        mpy     x0,y0,a (r5)-           ; 1.15 * 128
        move    a0,a
        move    y:(r5)+,b
        tst     b
        jpl     <bl_ahead
        neg     a
bl_ahead
        move    y:(r0)+,y0
        move    a1,x0
        move    y:la_sum,b
        move    y:la_low,y1
        move    y1,b0
        mac     x0,y0,b
        move    b1,y:la_sum
        move    b0,y:la_low
        nop
bl_axes
        asl     b       x:<c_high,y0
        tfr     b,a
        tst     a
        jsr     <hold
        move    a1,x0
        move    x:<c_15,y0
        mpy     x0,y0,a x:<c_15,x0    ; as a whole number
        move    a1,a
        add     x0,a    y:la_power,y0
        jle     <bl_next
        move    a1,y1
        move    y:la_d,x0
        mpy     x0,x0,a                 ; the square in 32 bits / 4096 + 1
        asr     a
        rep     #16
        asl     a
        move    a1,a
        rep     #4
        asr     a
        move    a1,a
        move    x:<c_1,x0
        add     x0,a    y1,x0
        jeq     <bl_brightest
        move    a1,y:la_sum
        abs     a       #<$01,y1
        move    a1,x1
        mpy     x1,y1,b
        mpy     x0,y0,a
        cmp     b,a     y:la_sum,b
        jge     <bl_most
        andi    #$fe,ccr
        rep     #24
        div     x1,a
        tst     b       a0,a
        jpl     <bl_adds
        neg     a
bl_adds move    y:(r1),x1
        move    x:<c_15,y0
        mpy     x1,y0,b #>$7fff,x0
        add     b,a
        cmp     x0,a    a1,x1
        jgt     <bl_brightest
        move    x:<c_80,y0
        mpy     x1,y0,a
        move    a0,y:(r1)
        jmp     <bl_next
bl_most tst     b
        jmi     <bl_next
bl_brightest
        move    #>$7fff00,x0
        move    x0,y:(r1)
        enddo
        jmp     <bl_end
bl_next nop
        nop
bl_lamps
bl_end  rts

; ---------------------------------------------------------------------- edges

; DOS: 0x59278; record: flight.md#edges
; r2 = face, tr_n = how many corners: those of its edges that are not there yet.
polygon move    #F_LIST,n2
        clr     a
        move    a1,x:missing
        move    y:(r2+n2),r6
        do      x:<corners,pg_corners
        move    x:(r6),r0
        move    y:(r6)+,r2
        move    x:(r6),r1
        move    (r0)+
        move    (r1)+
        move    x:(r0),a
        tst     a       #E_ENDS,n2
        jpl     <pg_here
        move    x:missing,b
        move    x:<c_1,x0
        add     x0,b
        move    b1,x:missing
pg_here jset    #2,x:(r2),pg_none       ; above or below the window, or level
        jset    #7,x:(r2),pg_none       ; behind the eye
        jset    #5,x:(r2),pg_shared
        bset    #5,x:(r2)
        move    y:(r0)-,x0              ; the light of its first corner here and of the other one
        move    y:(r1)-,x1
        tst     a       y:(r2+n2),b
        jmi     <pg_this_way
        move    r0,y0
        cmp     y0,b
        jne     <pg_this_way
        move    x1,x:<tr_a
        move    x0,x:<tr_b
        jmp     <pg_lit
pg_this_way
        move    x0,x:<tr_a
        move    x1,x:<tr_b
pg_lit  move    x:(r2+n2),r0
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
        move    (r2)-
        jclr    #0,x:<smooth,pg_even
        jsr     <light_step
pg_even jsr     <trace
        move    a1,y:(r2)
        jmp     <pg_next
pg_none jset    #5,x:(r2),pg_next
        move    r2,x:gap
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
        move    x:missing,a
        tst     a       x:<corners,x0
        jeq     <pg_whole
        cmp     x0,a
        jne     <close
pg_whole
        rts

; DOS: 0x59698, 0x59A78; record: flight.md#near-clip
; The edge along the eye's plane that closes a polygon cut there.
close   move    x:<face_now,r2
        move    #F_LIST,n2
        nop
        move    y:(r2+n2),r6
        jsr     <ce_corner
        jmi     <ce_behind
ce_a    move    (r6)+                   ; the first one behind it
        jsr     <ce_corner
        jpl     <ce_a
        move    (r6)-
        jsr     <ce_far
        move    r0,y:ce_from
        move    (r6)+
ce_b    move    (r6)+                   ; and the next one before it
        jsr     <ce_corner
        jmi     <ce_b
        move    x:(r6)-,r1
        jsr     <ce_far_of
        jmp     <ce_ends
ce_behind
        move    (r6)+
        jsr     <ce_corner
        jmi     <ce_behind
        move    x:(r6)-,r1
        jsr     <ce_far_of
        move    r0,y:ce_from
        move    (r6)+
ce_c    move    (r6)+
        jsr     <ce_corner
        jpl     <ce_c
        move    (r6)-
        jsr     <ce_far
ce_ends move    r0,r1
        move    y:ce_from,r0
        move    #V_ZS,n0
        move    #V_ZS,n1
        nop
        move    y:(r0+n0),x0
        move    x0,x:<tr_a
        move    y:(r1+n1),x0
        move    x0,x:<tr_b
        move    #V_PLACE,n0
        move    #V_PLACE,n1
        move    x:<c_h,x0
        move    y:(r0+n0),a
        move    y:(r1+n1),b
        jsr     <out
        jeq     <ce_none
        move    y:(r0+n0),x0
        sub     x0,b
        jeq     <ce_none
        jsr     ways
        move    x:gap,a
        tst     a       #>EDGES,x0
        jeq     <ce_free
        cmp     x0,a    a1,r2
        jne     <ce_gap
ce_free move    x:mesh_now,r3          ; an edge that nobody has looked at, or the last
        move    #EDGES,r2
        nop
        move    (r3)+
        move    #E_SIZE,n2
        move    #>$2a,x0
        do      x:(r3),ce_edges
        move    x:(r2)+n2,a
        and     x0,a
        jne     <ce_used
        enddo
        jmp     <ce_taken
ce_used nop
        nop
ce_edges
ce_taken
        move    (r2)-n2
ce_gap  clr     a
        move    a1,x:gap
        jclr    #0,x:<smooth,ce_even
        jsr     <light_step
ce_even bset    #5,x:(r2)
        jsr     <trace
        move    a1,y:(r2)
ce_none rts
ce_corner                               ; whether corner r6 is behind the eye
        move    #V_ZS,n0
        move    x:(r6),r0
        nop
        move    x:(r0+n0),a
        tst     a
        rts
ce_far  nop
        move    x:(r6),r1
ce_far_of                               ; r0 = the other end of edge r6 than r1
        move    y:(r6),r2
        move    #E_ENDS,n2
        move    r1,x0
        move    x:(r2+n2),a
        cmp     x0,a    a1,r0
        jne     <ce_other
        move    y:(r2+n2),r0
ce_other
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
        clr     a       x:<c_15,y0      ; more across than down: columns a line
        move    a1,x:<tr_steep
        tfr     x0,b    x:<c_100,y1
        cmp     y0,b    y1,y0
        jge     <tc_wide
        jsr     <quotient
        move    a0,x:<tr_slope
        jmp     <tc_sloped
tc_wide jsr     <tc_long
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
        tfr     x0,b    x:<c_15,y1
        cmp     y1,b
        jlt     <tc_short
        move    #>$004000,y1
        mpy     x1,y1,a
        clr     b
        move    x0,b0
        cmp     a,b
        jlt     <tc_short
        move    #>$7fffff,x0            ; so many lines that its first column is all there is
        jmp     <tc_lines
tc_short
        jsr     <quotient
        move    a0,x0
tc_lines
        move    x:<c_1,x1
        move    x1,x:<tr_steep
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
        mpy     x0,y0,a x0,b
        abs     b       x:<c_15,y0
        cmp     y0,b    r4,r1
        jge     <tc_away
        move    a0,a                    ; x * 256
        jset    #1,x:<tr_steep,tc_away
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
tc_level                                ; what is too far out for 24 bits stays as far as they go
        do      x:<tr_n,tc_points
        add     x1,a    a,x:(r4)+n4
tc_points
tc_lit  move    x:<tr_s,b
        asr     b       x:<tr_l,x0
        add     x0,b
tc_light
        move    x:<tr_s,y1
        move    r1,r4
        nop
        do      x:<tr_n,tc_lights
        add     y1,b    b1,y:(r4)+n4
tc_lights

; r3 = the edge: it ends behind its last line, and what it has on the first is in it.
; a = r3, or 0 if none of it is on a line that is wanted.
rc_ends move    x:track_free,r1
        move    x:band_0,b
        move    x:<tr_top,x0
        sub     x0,b    x:band_1,a
        jgt     <rc_band                ; it begins before those
        sub     x0,a    x:<tr_n,x1
        cmp     x1,a    x1,n1
        jlt     <rc_band                ; it ends behind them
rc_kept
        move    x:<c_ended,x0
        move    l:(r1),y
        move    (r1)+n1
        move    x:<c_1,x1
        move    r3,a
        move    x1,y:(r1)
        move    x0,x:(r1)+
        move    r1,x:<arena
        move    (r3)+
        nop
        move    y,l:(r3)
        rts

rc_band                                 ; what is wanted of it moves to its first point
        move    x:band_1,a
        sub     x0,a    x:<tr_n,x1
        cmp     x1,a    #>ROWS,x0
        tgt     x1,a
        move    x:<tr_top,y0
        tst     b       a1,a
        jpl     <rb_first
        clr     b
rb_first
        move    b1,x1                   ; so many too early
        sub     x1,a    b1,n0
        move    a1,n1
        jle     <rb_unlink
        tst     b       r1,r0
        jeq     <rc_kept
        move    r1,r4
        move    (r0)+n0
        do      n1,rb_points
        move    l:(r0)+,x
        move    x,l:(r4)+
rb_points
        move    #>ROWS,x0
rb_unlink
        tfr     y0,b
        add     x0,b    a1,y1
        move    b1,r0                   ; its line, where it is the last one that came
        move    x:(r3),x1
        move    x1,x:(r0)
        tst     a       x:band_0,b
        jle     <rb_none
        add     x0,b
        move    b1,r0
        nop
        move    x:(r0),x1
        move    x1,x:(r3)
        move    r3,x:(r0)
        jmp     <rc_kept
rb_none clr     a
        rts

tc_away                                 ; it begins far out, or has more than 15 bits of columns a line
        move    x0,a
        rep     #8
        asl     a
        jset    #0,x:<tr_steep,tc_away_columns
        jset    #1,x:<tr_steep,tc_away_wide
        move    x:<tr_slope,b
        jmp     <tc_away_level
tc_away_wide
        move    y:tr_whole,b
        move    y:tr_part,b0
        rep     #8
        asl     b
tc_away_level
        move    x:<tr_r,x1
        jclr    #23,x1,tc_away_on
        asr     b       x:<c_ended,a0   ; half a line's columns, rounded down
        sub     b,a
        asl     b
        neg     b
        jmp     <tc_away_draw
tc_away_on
        asr     b
        add     b,a
        asl     b
tc_away_draw
        do      x:<tr_n,tc_far_points
        add     b,a     a,x:(r4)+n4
tc_far_points
        jmp     <tc_lit
tc_away_columns
        move    a,x0
        move    x0,a

tc_columns                              ; a = x: the lines of a column, 24.24, half of them for the first one
        move    x:<tr_r,x1
        move    x:<c_80,y0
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
        do      y1,st_points
        move    x0,x:(r4)+n4
st_points
        tfr     x0,b    x:<c_0,y1
        add     x1,b
        and     y1,a    b,x0            ; what is left of a line
        move    l:<tr_long,y
        add     y,a
        jmp     <st_column
st_last move    r0,y1
        do      y1,st_rest
        move    x0,x:(r4)+n4
st_rest move    x:<tr_l,b
        jmp     <tc_light

; Target artefact: tr_whole, tr_part = x0 / x1: whole ones, 256th * 2^16; bit 1 of tr_steep.
tc_long move    x0,x:<tr_x
        move    x:<c_1,y0
        jsr     <quotient
        move    a0,y1
        move    a0,y:tr_whole
        mpy     x1,y1,a
        asr     a       x:<tr_x,b
        move    a0,x0
        sub     x0,b    x:<c_100,y0
        move    b1,x0                   ; what is left
        jsr     <quotient
        move    a0,x0
        move    x:<c_15,y0
        mpy     x0,y0,a
        move    a0,y:tr_part
        move    y:<c_2,x0
        move    x0,x:<tr_steep
        rts

; Both ends are outside.
tc_through
        move    a1,x1
        eor     x1,b
        jpl     <tc_none                ; on the same side
        jsset   #0,x:<crosses,fa_try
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
        move    #>$000020,y0            ; more than 64 columns a line?
        mpy     x1,y0,a
        clr     b
        move    x0,b0
        cmp     a,b     #<$01,y0
        jge     <tt_wide
        jsr     <quotient               ; columns a line, 16.16
        move    a0,x0
        clr     b
        jmp     <tt_product
tt_wide move    x:<c_1,y0
        jsr     <quotient
        move    a0,y1
        mpy     x1,y1,a x0,b
        asr     a
        move    a0,x0
        sub     x0,b    #<$01,y0
        move    b1,x0                   ; what is left
        jsr     <quotient
        move    x:<tr_n,x1
        mpy     x1,y1,b a0,x0           ; the whole columns
        asr     b
        move    b0,b
tt_product                              ; b + tr_n lines of x0 / 65536
        move    x:<tr_n,x1
        clr     a       #<$01,y1
        move    y1,a0
        mac     x0,x1,a
        rep     #7
        asl     a
        move    a1,x0
        add     x0,b
        tfr     b,a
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
        sub     y0,a    #<$01,y0
        move    a1,x0
        jsr     <quotient
        move    a0,x0
        move    x0,y:tr_part
        move    y1,y:tr_whole
        move    x:<tr_n,x0              ; at least so many columns
        move    x:<tr_wide,y0
        move    x:<tr_high,x1
        jsr     <quotient
        move    x:<tr_n,b
        move    a0,x0
        move    x0,x:<tr_n
        move    #0,r3                   ; so many more
        mpy     x0,y1,a y:tr_part,x1
        asr     a
        move    a0,y1
        sub     y1,b    x:<c_80,y0
        mpy     x1,y0,a
        move    a0,y0                   ; 0.16 as 0.24
        move    y:<c_40,y1
        mpy     x1,y1,a
        move    a0,y1
        mpy     x0,y1,a
        sub     a,b     y:tr_whole,y1
tt_column
        sub     y,b
        jmi     <tt_columns
        move    (r3)+
        jmp     <tt_column
tt_columns
        move    x:<tr_n,a
        move    r3,x0
        add     x0,a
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
; with Z if there is no room for it.  Keeps r2, r5, r6.
record  move    x:<arena,r3
        move    x:<tr_n,x0
        move    r3,a
        add     x0,a    #>R_SIZE+1,x0
        add     x0,a    x:arena_end,x0
        cmp     x0,a    x:<tr_top,b
        jgt     <rc_full
        move    #>ROWS,x0
        add     x0,b    #R_SIZE+1,n3
        move    b1,r1
        lua     (r3)+n3,r4
        move    x:(r1),x0
        move    r3,x:(r1)
        move    x0,x:(r3)
        move    r4,y:(r3)+
        move    (r4)-
        move    r4,x:track_free
        move    (r3)+
        move    x:tr_surface,x0
        move    x0,x:(r3)
        move    x:<tr_first,x0
        move    x0,y:(r3)+
        move    x:<tr_second,x0
        move    x0,x:(r3)
        clr     a
        move    a1,y:(r3)
        move    x:<arena,r3
        move    x:<c_1,a
        tst     a
        rts
        IF      SOUND
rc_full jmp     >rc_hop
mg_full jmp     >mg_hop
        ELSE
rc_full
mg_full bset    #23,x:overflow
        clr     a
        rts
        ENDIF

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
        move    x:<tr_x,a
        rep     #8
        asl     a
        move    a,x1
        move    x:<tr_l,x0
        do      x:<tr_n,up_lines
        move    x,l:(r4)+
up_lines
        jmp     <rc_ends
up_none rts

; ---------------------------------------------------------------- thin things

; DOS: 0x1F328; record: flight.md#lines
; r2 = a face of two vertices: a line whose width shrinks with the distance.
stroke  move    x:single_n,a
        move    #>$6f,x0
        cmp     x0,a    #F_LIST,n2      ; there are so many lines that it takes no more
        jeq     <th_done
        move    #E_ENDS,n4
        move    y:(r2+n2),r6
        move    #V_PLACE,n0
        move    y:(r6),r4
        move    #V_PLACE,n1
        move    x:(r4+n4),r0
        move    y:(r4+n4),r1
        move    #THIN_P+V_PLACE,r3
        move    l:(r0+n0),x
        move    x,l:(r3)
        move    #THIN_Q+V_PLACE,r3
        move    l:(r1+n1),x
        move    x,l:(r3)
        move    x:(r6)+,r0
        move    x:(r6),r1
        move    (r0)+
        move    (r1)+
        move    y:(r0),x0
        move    x0,y:<th_a
        move    y:(r1),x0
        move    x0,y:<th_b
        move    x:(r0),a
        jsr     <st_half
        move    a1,y:cl_x
        move    x:(r1),a
        jsr     <st_half
        move    y:cl_x,x0
        add     x0,a    x:<c_15,y0
        move    a1,x0
        mpy     x0,y0,a y:(r6),x1
        jsr     <narrow
        move    #THIN_P,r2
        move    #THIN_Q,r6
        jmp     <thin
st_half tst     a                       ; a / 2, towards 0
        jpl     <sh_halved
        move    x:<c_1,x0
        add     x0,a
sh_halved
        asr     a
        move    a1,a
        rts

; Target artefact: th_w = the width x1 as far away as a1 is.
narrow  move    a1,a
        tst     a       x1,x0
        tfr     x1,b
        jle     <nr_near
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
ou_in   move    x:<c_1,a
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
th_tall sub     x0,a    x:<c_1,y0
        jpl     <th_down
        neg     a       y:<c_m1,y0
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
        move    x:<c_1,b
        move    b1,x:th_in
        sub     x0,a    x:<c_1,y0
        jpl     <th_right
        neg     a       y:<c_m1,y0
th_right
        move    y0,x:<tr_right
        jsr     th_fit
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
; DOS: 0x1D81C, 0x1D8F7; record: flight.md#lines
; Lines in space, each a surface of its own: where they are.
strokes jsr     <get
        move    a1,x:mesh_now
        ARGS_END
        move    #8,m5
        clr     a
        move    a1,x:<crosses
        move    a1,x:<flags_now
        move    x:mesh_now,r3
        move    #VERTICES,r1
        move    #mat7,r5
        move    y:(r3),r0
        do      x:(r3)+,sk_vertex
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
        mac     y1,y0,a
        move    a1,x:(r1)-
        tst     a       #V_PLACE,n1
        jmi     <sk_behind
        jsr     <project
        jmp     <sk_next
sk_behind
        bset    #0,x:<crosses
sk_next move    #E_SIZE,n1
        nop
        move    (r1)+n1
        nop
sk_vertex
        move    #-1,m5
        move    x:(r3)+,x0              ; how many lines
        move    x0,y:st_n
        move    r3,y:st_at
sk_line move    y:st_at,r6
        nop
        move    x:(r6),r0
        move    y:(r6)+,r1
        jclr    #0,x:<crosses,sk_whole
        jsr     <ends
        jeq     <sk_done
sk_whole
        move    #V_PLACE,n0
        move    #V_PLACE,n1
        move    #THIN_Q+V_PLACE,r3
        move    l:(r0+n0),x
        move    x,l:(r3)
        move    #THIN_P+V_PLACE,r3
        move    l:(r1+n1),x
        move    x,l:(r3)
        move    x:single_n,a
        move    #>$6f,x0
        cmp     x0,a    y:(r6),x1
        jeq     <main
        move    x1,y:si_colour
        move    #world,r0
        move    x:object,x1
        clr     b                       ; its place in the order: as it is made
        jsr     <new_single
        move    y:st_at,r6
        clr     a
        move    a1,y:<th_a
        move    a1,y:<th_b
        move    a1,x:th_in
        move    x:(r6),r0
        move    y:(r6)+,r1
        move    (r0)+
        move    (r1)+
        move    x:(r0),a
        asr     a       x:(r1),b
        asr     b       a1,x0
        move    b1,b
        add     x0,b    x:<c_15,y0
        move    b1,x0
        mpy     x0,y0,a x:(r6),x1
        jsr     <narrow
        move    #THIN_P,r2
        move    #THIN_Q,r6
        jsr     <thin
        move    x:th_in,a
        tst     a       x:single_n,b
        jeq     <sk_unseen
        move    x:<c_1,x0
        add     x0,b
        move    b1,x:single_n
        jmp     <sk_done
sk_unseen
        move    x:tr_surface,x0
        IF      SOUND
        jsr     back
        ELSE
        move    x0,x:<arena
        ENDIF
sk_done move    y:st_at,r6
        move    y:st_n,a
        move    (r6)+
        move    (r6)+
        move    r6,y:st_at
        move    x:<c_1,x0
        sub     x0,a
        move    a1,y:st_n
        jne     <sk_line
        jmp     <main

; DOS: 0x1D8F7, 0x58FBC; record: flight.md#lines
; A surface that is no mesh: x1 = whose, r0 = where in the world, b = its place in
; the order or 0, si_colour.  Keeps r6.
new_single
        jsr     roomy                   ; they take it without a question
        move    x:<arena,r1
        bset    #B_SINGLE,x1
        clr     a       r1,x:tr_surface
        move    x1,x:(r1)
        move    a1,y:(r1)+
        move    x:(r0)+,x0
        move    x0,x:(r1)+
        move    x:(r0)+,x0
        move    x0,x:(r1)+
        move    x:(r0)+,x0
        move    x0,x:(r1)
        move    a1,y:(r1)+              ; SF_WHERE
        move    #SF_KEY-SF_END,n1
        tst     b       #SF_SIZE,n0
        jne     <ns_key
        move    x:tr_surface,b
ns_key  move    x:tr_surface,r0
        move    b1,x:(r1+n1)
        move    (r0)+n0
        move    a1,x:<tr_second
        move    r0,x:<tr_first
        move    y:si_colour,x0
        move    x:<c_least,x1
        move    r0,y:(r1)+n1            ; SF_END: only `another` asks for it
        move    x1,x:(r0)
        move    x0,y:(r0)+
        move    r0,x:<arena
        rts

; DOS: 0x486F8; record: flight.md#turned
; Where a flat picture is, whose pixels the 68030 draws: whose, x, y, z in the world,
; its place in the order or 0, the first line, how many; for each line how many
; stretches, at least one, and x * 256 where each begins and ends.  All of that may be more
; than the queue has room for: $800000 before a line is answered as `ping` is.
flat    jsr     <single_at
        clr     a
        move    a1,y:si_colour
        jsr     <new_single
        jsr     <get
        move    a1,x:<tr_top
        jsr     <get
        move    a1,x:<tr_n
        tst     a       a1,y:st_n
        jeq     <fl_done
        jsr     <fl_edge
        move    r4,r2                   ; the first two go through all lines
        move    r3,y:st_at
        jsr     <fl_edge
        move    r4,r5
        move    r3,y:cl_x
        move    x:<c_1,x0
        move    x0,x:<tr_n
        move    y:st_n,x0
        do      x0,fl_lines
fl_row  jsr     <get
        jclr    #23,a1,fl_is            ; the same as `ping`, before a line
        clr     a
        jclr    #1,x:<<M_HSR,*
        movep   a1,x:<<M_HTX
        jmp     <fl_row
fl_is   move    a1,y:cl_y
        jsr     <get
        clr     b
        move    ab,l:(r2)+
        jsr     <get
        move    ab,l:(r5)+
fl_more move    y:cl_y,a
        move    x:<c_1,x0
        sub     x0,a
        move    a1,y:cl_y
        jeq     <fl_next
        jsr     <fl_one
        jsr     <fl_one
        jmp     <fl_more
fl_next move    x:<tr_top,a
        move    x:<c_1,x0
        add     x0,a
        move    a1,x:<tr_top
        nop
fl_lines
        move    y:st_at,r3
        jsr     <fl_first
        move    y:cl_x,r3
        jsr     <fl_first
fl_done ARGS_END
        jmp     <main
fl_first                                ; what the edge has on its first line
        move    #R_SIZE,n3
        nop
        move    l:(r3+n3),y
        move    (r3)+
        nop
        move    y,l:(r3)
        rts
fl_edge jsr     <record                 ; an edge that has its points later
        jeq     <fl_full
        move    r4,r1
        move    x:<tr_n,n1
        move    x:<c_ended,x0
        move    x:<c_1,x1
        move    (r1)+n1
        nop
        move    x1,y:(r1)
        move    x0,x:(r1)+
        move    r1,x:<arena
        rts
fl_full move    #LOOSE,r4               ; no room: the words have to go somewhere
        move    #THIN_P,r3
        rts
fl_one  jsr     <record
        jsr     <get
        clr     b
        move    ab,l:(r4)
        jmp     <rc_ends

; whose, x, y, z: r0 = where they are now; then the place in the order, b
single_at
        jsr     <get
        move    a1,x1
        move    #bounds,r0
        do      #3,sa_got
        jsr     <get
        move    a1,x:(r0)+
        nop
sa_got  jsr     <get
        tfr     a,b     #bounds,r0
        rts

; DOS: 0x447F8, 0x58140; record: flight.md#target
; Upright lines of one column: whose, x, y, z, the place in the order, the colour as a
; place in CODES + COLOUR_FLAT, how many; for each x, the first line, how many.
posts   jsr     <single_at
        jsr     <get
        move    a1,y:si_colour
        jsr     <new_single
        jsr     <get
        clr     b       a1,x0
        tst     a       b1,x:<tr_l
        jeq     <fl_done
        do      x0,po_posts
        jsr     <get
        move    a1,x:<tr_x
        jsr     <get
        move    a1,x:<tr_top
        jsr     <get
        move    a1,x:<tr_n
        jsr     <upright
        nop
po_posts
        ARGS_END
        jmp     <main
; ---------------------------------------------------------- painted on a face

; DOS: 0x1EC68; record: flight.md#marks
; r6 = what is painted on the face face_now: lines and polygons at places between
; its corners, each only while the ship is near enough.
markings
        move    x:<arena,r1
        move    y:(r6)+,x1
        move    r1,a
        move    #>K_OWN+1,x0
        add     x0,a    x:arena_end,x0
        add     x1,a
        cmp     x0,a    a1,y:cl_x
        jgt     <mg_full
        move    x1,y:<mk_left
        move    x:<surface_now,x0
        move    x:<slot_now,r0
        move    x0,x:(r1)
        move    r1,x:<tr_first
        move    r0,y:(r1)+
        move    x:marks_first,x0
        move    r1,r3
        move    x0,x:(r1)
        move    (r3)+                   ; r3: the face's own colour
        move    x:<tr_first,x0
        move    x0,x:marks_first
        move    r3,y:(r1)
        move    r3,x:<tr_second
        move    y:(r0),x0
        move    x0,x:(r3)
        move    x:<c_1,x0
        move    x0,y:(r3)+
        do      x1,mg_colours           ; their colours in this light
        move    x:(r6)+,x0
        move    x0,y:cl_y
        move    #>$3f,a
        and     x0,a    #MORE,r0
        jset    #M_TARGET,x:<m_flags,mg_target
        jset    #0,x:<smooth,mg_smooth
        jsr     <in_ramp
        jmp     mg_darker
mg_target
        move    a1,n0
        move    #CHOSEN,r0
        nop
        move    x:(r0+n0),a
        jsr     <in_ramp
mg_darker
        move    y:cl_y,x0
        move    #<$02,y0            ; / 64
        mpy     x0,y0,b
        move    b1,x0
        sub     x0,a    x:<c_ff,x0
        and     x0,a
        move    a1,a
        jmp     mg_colour
mg_smooth
        move    a1,n0
        move    x0,a
        move    x:(r0+n0),x0
        add     x0,a    x:<c_ff,x0
        and     x0,a
        move    a1,a
mg_colour
        jsr     <colour
        move    a1,x:(r3)
        clr     a
        move    a1,y:(r3)+
        nop
mg_colours
        move    y:cl_x,x0
        move    x0,x:<arena
        clr     a
        move    a1,x:tr_surface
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
        nop
        move    x:(r1),x0               ; its first corner's distance
        move    x:(r6),a
        cmp     x0,a    x:<tr_second,b
        jlt     mg_shaped
        move    x:<c_1,x0
        add     x0,b    y:(r6)+,a
        move    b1,x:<tr_second
        move    a1,y:<mk_n
        move    x:(r6)+,x0
        move    x0,y:<mk_width
        jsr     mark_place
        move    y:<mk_left,a
        move    x:<c_1,x0
        sub     x0,a
        move    a1,y:<mk_left
        jne     mg_shape
mg_shaped
        rts

; DOS: 0x1EC68; record: flight.md#marks
; r6 = the corners of a shape, a of them, each between three of the face's: between
; their places in the picture, or in the view if it is a line or the ship is near.
; Leaves mk_at behind them.
mark_place
        move    y:<c_2,x0
        cmp     x0,a    x:near,b
        jeq     mp_in_space
        tst     b
        jne     mp_in_space
        move    #LOOSE+V_PLACE,r1
        do      a1,mp_flat
        move    x:(r6),r2
        move    #V_PLACE,n0
        move    x:(r2),r0
        nop
        move    (r0)+n0
        nop
        move    l:(r0),x
        move    x,l:(r1)
        move    y:(r6)+,a
        tst     a       a1,y1
        jeq     mp_flat_after
        move    #-1,n2
        jsr     across_to
mp_flat_after
        move    x:(r6)+,a
        tst     a       a1,y1
        jeq     mp_flat_placed
        move    #1,n2
        jsr     across_to
mp_flat_placed
        move    #4,n1
        nop
        move    (r1)+n1
        nop
mp_flat
        move    r6,y:<mk_at
        jmp     mp_polygon
mp_in_space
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
        jeq     mp_after
        move    #-1,n2
        jsr     towards
mp_after
        move    x:(r6)+,a
        tst     a       a1,y1
        jeq     mp_placed
        move    #1,n2
        jsr     towards
mp_placed
        jset    #0,x:<crosses,mp_next
        jsr     <project
mp_next move    #4,n1
        nop
        move    (r1)+n1
        nop
mp_corners
        move    r6,y:<mk_at
        jclr    #0,x:<crosses,mp_front
        jsr     in_front
        move    y:<mk_n,a
        tst     a
        jeq     mp_done
mp_front
        move    y:<mk_width,a
        tst     a       #LOOSE+V_ZS,r0
        jeq     mp_polygon
        move    #4,n0
        move    a1,x1
        move    x:(r0)+n0,a
        move    x:(r0),x0
        add     x0,a    #>$004000,y0
        move    a1,x0
        mpy     x0,y0,a
        jsr     <narrow
        move    x:<level,x0             ; [D35F4], [D35F6]: it has one colour anyway
        clr     a
        move    a1,y:<th_a
        move    a1,y:<th_b
        move    #LOOSE+4,r2
        move    #LOOSE,r6
        jsr     <thin
        jmp     mp_done
mp_polygon
        jsr     free_polygon
mp_done move    y:<mk_at,r6
        rts

across_to                               ; y1 = how much of the way from r0, a place, to that of vertex (r2+n2)
        move    #V_PLACE,n3
        move    x:(r2+n2),r3
        move    x:(r0),x0
        move    (r3)+n3
        move    x:(r1),b
        move    x:(r3),a
        sub     x0,a
        move    a1,x0
        mpy     x0,y1,a
        move    a1,x0
        add     x0,b    y:(r0),x0
        move    b1,x:(r1)
        move    y:(r3),a
        sub     x0,a    y:(r1),b
        move    a1,x0
        mpy     x0,y1,a
        move    a1,x0
        add     x0,b
        move    b1,y:(r1)
        rts

; DOS: 0x5ADF8, 0x5AE30; record: flight.md#marks
; mk_n corners in LOOSE, some of them behind the eye: what of them is before it, in
; the picture, in LOOSE again, and how many those are, mk_n.
in_front
        move    y:<mk_n,a
        asl     a       #LOOSE,r1
        asl     a       #>LOOSE,x0
        add     x0,a    #LOOSE2,r3
        move    a1,y:fp_end             ; behind the last
if_corner
        move    (r1)+
        nop
        move    x:(r1)-,a
        tst     a       #4,n1
        jmi     if_behind
        jsr     <project
        move    #V_PLACE,n1
        move    #V_PLACE,n3
        nop
        move    l:(r1+n1),x
        move    x,l:(r3+n3)
        jsr     if_took
        jmp     if_next
if_behind
        move    r1,r0
        move    r1,x:cl_behind
        move    r1,a                    ; the one before; a line has none before the first
        move    #>LOOSE,x0
        cmp     x0,a    #4,n1
        jne     if_before
        move    y:<mk_width,a
        tst     a       y:fp_end,r1
        jne     if_after
if_before
        move    (r1)-n1
        jsr     if_edge
if_after
        move    x:cl_behind,r1
        move    #4,n1
        nop
        move    (r1)+n1
        move    y:fp_end,x0
        move    r1,a
        cmp     x0,a    y:<mk_width,b
        jne     if_onward
        tst     b       #LOOSE,r1
        jne     if_line_ends
if_onward
        jsr     if_edge
if_line_ends
        move    x:cl_behind,r1
if_next move    #4,n1
        move    y:fp_end,x0
        move    (r1)+n1
        move    r1,a
        cmp     x0,a
        jne     if_corner
        move    #LOOSE2+V_PLACE,r0      ; back
        move    #LOOSE+V_PLACE,r1
        move    #4,n0
        move    #4,n1
        clr     b
        move    r3,a
        move    #>LOOSE2,x0
        sub     x0,a    x:<c_1,x1
        jeq     if_none
if_copy move    l:(r0)+n0,y
        move    y,l:(r1)+n1
        add     x1,b    #>4,x0
        sub     x0,a
        jne     if_copy
if_none move    b1,y:<mk_n
        rts
if_edge                                 ; from r0, behind, to r1 if that is before the eye
        move    (r1)+
        nop
        move    x:(r1)-,a
        tst     a
        jmi     if_no_edge
        jsr     clip_place
if_took move    #4,n3
        nop
        move    (r3)+n3
if_no_edge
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
        jeq     fp_same_x
        jlt     fp_further_left
        cmp     x1,a
        jle     fp_across
        move    r0,r2
        jmp     fp_across
fp_further_left
        move    r0,r1
        jmp     fp_across
fp_same_x
        move    y:<fp_x,b
        move    x:<c_1,x0
        add     x0,b
        move    b1,y:<fp_x
fp_across
        move    y:(r0),a
        move    y:(r3),x0
        cmp     x0,a    y:(r4),x1
        jeq     fp_same_y
        jlt     fp_higher
        cmp     x1,a
        jle     fp_down
        move    r0,r4
        jmp     fp_down
fp_higher
        move    r0,r3
        jmp     fp_down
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
        jmi     fp_done
        tst     b       x:<c_h,x0
        jmi     fp_done
        move    y:(r3),a
        cmp     x0,a    x:<c_w,x0
        jge     fp_done
        move    x:(r1),a
        cmp     x0,a    x:<c_0,x1
        jge     fp_done
        move    x1,x:<tr_l
        move    x1,x:<tr_a
        move    x1,x:<tr_b
        move    y:<mk_n,a
        move    y:<fp_x,x0
        cmp     x0,a    y:<fp_y,x0
        jeq     fp_column
        cmp     x0,a    #V_PLACE,n3
        jeq     fp_level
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
        jlt     fp_next
        move    #LOOSE,r6
fp_next move    #V_PLACE,n1
        move    r6,r1
        move    y:(r0+n0),a
        move    y:(r1+n1),b
        move    x:<c_h,x0
        jsr     <out
        jeq     fp_skip
        move    y:(r0+n0),x0
        move    y:(r1+n1),a
        sub     x0,a
        jeq     fp_skip
        jpl     fp_falls
        neg     a
fp_falls
        move    a1,x:<tr_high
        move    x:(r0+n0),x0
        move    x:(r1+n1),a
        sub     x0,a    x:<c_1,y0
        jpl     fp_right_on
        neg     a       y:<c_m1,y0
fp_right_on
        move    a1,x:<tr_wide
        move    y0,x:<tr_right
        jsr     <trace
fp_skip move    r6,a
        move    y:<fp_upper,x0
        cmp     x0,a
        jne     fp_edge
fp_done rts
fp_column                               ; one column: the original takes y for x there
        move    y:(r3),a
        tst     a       x:<c_h,x0
        jpl     fp_top
        clr     a
fp_top  move    a1,x:<tr_top
        move    y:(r4),b
        cmp     x0,b
        jlt     fp_bottom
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

; DOS: 0x59AC0, 0x59BB0; record: flight.md#tracing
; Both ends are outside, and one or both have been cut at the eye's plane: then they can be further out than 23 bits
; say, and what comes in at the window's border is counted as in the original, with 32 bits.  Otherwise it goes back.
fa_try  move    #>ARENA,y0
        move    r0,b
        cmp     y0,b
        jge     fa_cut
        move    r1,b
        cmp     y0,b
        jge     fa_cut
        rts
fa_cut  move    ssh,x0                  ; it does not go back
        jsr     deltas
        tst     a
        jne     fa_leans
        move    #1,a0                   ; upright: next to nothing instead of nothing
fa_leans
        jset    #0,x:<tr_steep,fa_steep
        move    b10,l:<tr_long          ; columns a line
        jmp     fa_ratio
fa_steep
        tfr     b,a     a10,l:<tr_long  ; lines a column
fa_ratio
        move    l:<tr_long,y
        jsr     fa_div
        move    b10,l:<tr_long
        move    x:<c_h,x0
        move    x:<c_1,y0
        move    l:<half1,a
        tst     a       x:<c_0,x1
        jmi     fa_above
        mpy     x0,y0,b x0,x1
        sub     b,a
fa_above
        move    x1,x:<tr_top
        asr     a       x:<tr_step,y0   ; so many lines out there, less than none above
        move    a0,x1
        mpy     x1,y0,b
        asr     b       x:<tr_l,x0
        move    b0,b
        neg     b
        add     x0,b
        move    b1,x:<tr_l
        abs     a
        move    l:<tr_long,y
        jclr    #0,x:<tr_steep,fa_across
        move    y1,b
        move    x:<c_100,x0
        cmp     x0,b    #<$ff,x0
        jlt     fa_lines
        move    y0,b                    ; whole lines if there are 65536 or more
        and     x0,b
        move    b1,y0
fa_lines
        jsr     fa_div
        tfr     b,a
        jmp     fa_there
fa_across
        move    a1,b2
        move    a0,b1
        clr     a       l:<c_half,x
        do      #32,fa_product
        asl     a
        asl     b
        jcc     fa_no_bit
        add     y,a
fa_no_bit
        nop
fa_product
        add     x,a
        rep     #16
        asr     a
fa_there
        jclr    #23,x:<tr_right,fa_right
        neg     a
fa_right
        move    l:<half0,b
        asr     b
        add     b,a
        rep     #24                     ; what is over 32 bits is lost there too
        asl     a
        move    a,x:<tr_x
        move    x:<tr_top,x0
        move    x:<c_h,b
        sub     x0,b
        tfr     x0,a
        jmp     <tc_placed

; DOS: 0x4D9F8; record: flight.md#space
; `stars`, its first half: where they are in the window.  Three planes of 16 * 16, each star
; in a cell; those behind the eye are mirrored.  It has the memory of a picture for that
; and must come before `picture`.  The axes of the view, of each its z, x, y * 256; [EB140];
; [EB74B] * 2^16; three times the steps to the next star, less 2; how many there are along
; an axis.  STARS has 2^16 * the colour + where its cell is in CELLS, for each star of a
; plane.  To the 68030: how many, and for each 2^16 y, or 2^14 y in 640 x 480, + 2^12 * colour + x.
CELLS           equ     ARENA           ; X: 125 of z, x, y
FARS            equ     ARENA+375       ; X: for each axis 16 places
STARS_OUT       equ     ARENA           ; Y
        org     p:$7e00
stars   move    #planes,r4
        move    #FARS,r1
        move    #3,n0
        move    #45,n1
        do      #3,st_axis
        do      #3,st_part
        jsr     <get
        move    a1,x0
        move    #>$000400,y0            ; i * axis / 32
        mpy     x0,y0,b x0,y:(r4)+
        clr     a       r1,r0
        nop
        rep     #16
        add     b,a     a1,x:(r0)+n0
        move    (r1)+
st_part
        move    (r1)+n1
st_axis
        jsr     <get
        move    a1,x0
        move    #>$200000>>SHIFT,x1
        mpy     x0,x1,a
        move    a10,l:<half0
        jsr     <get
        move    a1,x:<st_bright
        jsr     <get
        move    a1,n1
        move    a1,n5
        jsr     <get
        move    a1,x:<st_count
        ARGS_END
        move    #planes,r4
        move    #3,n4
        move    #st_origin,r5
        move    #CELLS,r1
        do      #3,st_cells
        move    x:<c_100,y0            ; (i A + j B + k C) / 128 for -2 to 2
        move    y:(r4)+n4,x0
        move    y:(r4)+n4,x1
        move    y:(r4)-n4,y1
        mpy     x0,y0,b (r4)-n4
        rep     #5
        mac     -x1,y0,b
        move    b10,l:<tr_long
        mpy     x1,y0,b (r4)+
        rep     #5
        mac     -y1,y0,b
        mpy     x0,y0,a b10,l:<half1
        mac     x1,y0,a
        mac     y1,y0,a
        asl     a
        neg     a
        tfr     a,b
        rep     #4
        asl     b
        move    b1,x:(r5)+              ; - (A + B + C) / 4: a corner of the cube
        mpy     y1,y0,b r1,r0
        move    b1,x1
        move    b0,x0
        move    l:<half1,y
        move    l:<tr_long,b
        do      #5,st_i
        do      #5,st_j
        rep     #5
        add     x,a     a1,x:(r0)+n0
        add     y,a
        nop
st_j
        add     b,a
        nop
st_i
        move    (r1)+
st_cells
        move    #STARS_OUT,r4
        move    #<$20,y0
        move    #FARS+48,r6
        move    #FARS,r0
        jsr     st_plane
        move    #FARS+96,r6
        jsr     st_plane
        move    #FARS+48,r0
        jsr     st_plane
        move    r4,a
        move    #>STARS_OUT,x0
        sub     x0,a    #STARS_OUT,r4
        move    a1,x0
        jclr    #1,x:<<M_HSR,*
        movep   x0,x:<<M_HTX
        tst     a
        jeq     <main
        do      x0,st_told
        jclr    #1,x:<<M_HSR,*
        movep   y:(r4)+,x:<<M_HTX
        nop
st_told
        jmp     <main

; r6, r0 = its two axes in FARS.
st_plane
        move    #STARS,r3
        move    r6,r5
        jsr     st_slice                ; the first two are at the same place
        move    r6,r5
        do      x:<st_count,st_slices
        move    r0,r1
        do      x:<st_count,st_stars
        move    x:(r3)+,r2
        move    x:(r1)+,x1
        move    x:<st_base,a
        add     x1,a    x:(r2)+,x0
        add     x0,a    x:(r1)+,x1
        move    x:<st_base+1,b
        add     x1,b    x:(r2)+,x0
        add     x0,b    x:(r1)+n1,x1
        move    a1,y1
        cmpm    y1,b    x:<st_base+2,a  ; is it in the view?
        jgt     st_none
        add     x1,a    x:(r2)+,x0
        add     x0,a    b1,x:<st_x
        cmpm    y1,a
        jgt     st_none
        tfr     y1,b    a1,x:<st_y
        abs     b
        jeq     st_none
        move    b1,x1
        move    x:<st_x,a
        jsr     st_over
        move    x:v_cx,x0
        add     x0,a    x:<c_w,x0
        jmi     st_none
        cmp     x0,a    a1,x:<st_x
        jge     st_none
        move    x:<st_y,a
        jsr     st_over
        move    x:v_cy,x0
        add     x0,a    x:<c_h,x0
        jmi     st_none
        cmp     x0,a    a1,x1
        jge     st_none
        IF      BIG
        move    #>$002000,x0
        ELSE
        move    x:<c_15,x0
        ENDIF
        mpy     x0,x1,a (r3)-
        move    x:<st_bright,x0
        move    x:(r3)+,b
        add     x0,b    #>$03ffff,x0
        move    b1,b
        tst     b
        jmi     st_most
        cmp     x0,b
        jle     st_dim
st_most tfr     x0,b
st_dim  move    b1,x0
        move    #<$08,x1
        mpy     x0,x1,b #>$003000,x0
        and     x0,b    x:<st_x,x0
        or      x0,b    a0,x0
        or      x0,b
        move    b1,y:(r4)+
st_none nop
st_stars
        jsr     st_slice
        nop
st_slices
        rts

st_slice                                ; the slice at (r5)+n
        move    x:<st_origin,a
        move    x:(r5)+,x0
        add     x0,a    x:(r5)+,x0
        move    a1,x:<st_base
        move    x:<st_origin+1,a
        add     x0,a    x:(r5)+n5,x0
        move    a1,x:<st_base+1
        move    x:<st_origin+2,a
        add     x0,a
        move    a1,x:<st_base+2
        rts

; a = (a * 256 + [EB140]) / z with the sign held away; y1 = z, x1 = |z|, y0 = 2^21.
st_over tfr     a,b
        eor     y1,b
        abs     a
        move    a1,x0
        move    l:<half0,a
        mac     x0,y0,a
        andi    #$fe,ccr
        rep     #SHIFT+3
        div     x1,a
        move    a0,a
        jclr    #23,b1,st_right
        neg     a
st_right
        rts

load_p  jsr     ld_where
        do      y0,ld_p_end
        jsr     <get
        move    a1,p:(r0)+
        nop
ld_p_end
        jmp     ld_end

; What the last picture has left for the next one, as `load` takes it back.
tell    ARGS_END
        move    #kept_gap,r0
        do      #3,te_told
        jclr    #1,x:<<M_HSR,*
        movep   x:(r0)+,x:<<M_HTX
        nop
te_told jmp     main

; What DOS carries on from mesh to mesh, as it is before this one.  The picture's first part has all
; meshes and keeps it; the others take it from there, and so the 68030 can leave out what is not on
; their lines.  Target artefact.
me_state
        move    x:<m_flags,r0
        move    x:gap,x1
        move    x:<level,x0
        jset    #M_LATER,x:<m_flags,me_later
        move    x,l:(r0)+
        move    x:<tr_step,x0
        move    x0,x:(r0)
        jmp     <me_stated
        IF      SOUND
; Target artefact: a line's pairs of the outline, y0 = its entry in OUT_ROWS, as `so_find` and what follows it
; read them: to VERTICES, which nobody needs now.  Keeps y1, a is `from` again.
        org     p:PACKED
so_packed
        move    y0,r2
        move    x:<c_80,x0
        mpy     x0,y0,b #>$00007f,x1
        and     x1,b    #>VERTICES,r3
        move    #>$000fff,x1
        jset    #23,y0,so_in_y
        move    #>$000800,y0
        do      b1,so_even
        move    x:(r2)+,x0
        mpy     x0,y0,a x0,b
        and     x1,b    a1,x:(r3)
        move    b1,y:(r3)+
so_even jmp     so_open
so_in_y move    #>$000800,y0
        do      b1,so_open
        move    y:(r2)+,x0
        mpy     x0,y0,a x0,b
        and     x1,b    a1,x:(r3)
        move    b1,y:(r3)+
so_open move    #>VERTICES,r2
        move    x:<from,a
        move    x:<c_w,x1
        jmp     so_find

; Target artefact: no room is left where pictures have theirs: then there is that of the sound.  For a surface, an
; edge, what is painted on a face; each of them asks again.
me_hop  move    x:<surface_now,x0
        move    x0,x:<arena
        jsr     hop
        jne     ms_faces
        bset    #23,x:overflow
        jmp     me_out
rc_hop  jsr     hop
        jne     record
hp_over bset    #23,x:overflow
        clr     a
        rts
mg_hop  jsr     hop
        move    (r6)-
        jne     markings
        jmp     hp_over
; Z: it is there already.  Changes a, x0
hop     move    x:arena_end,a
        move    #>SECOND_END,x0
        cmp     x0,a    x0,x:arena_end
        jeq     hp_last
        move    #>SECOND,a
        move    x:<arena,x0
        move    a1,x:<arena
        sub     x0,a                    ; what `scan_all` must not count, never 0
        move    a1,x:>hopped
hp_last rts
sound   jsr     SYNTH                   ; how many events, then for each: when and where, its value
        jmp     so_done
unfold  jsr     SYNTH+6
        jmp     so_done
fold    jsr     SYNTH+8
so_done ARGS_END
        jmp     main
ping    ARGS_END
        clr     a
        jclr    #1,x:<<M_HSR,*
        movep   a1,x:<<M_HTX
        jmp     main

        org     p:ROOMY
; A corner that is cut, and a surface that is no mesh, take their memory without a question: they may not reach into
; the mesh that is behind it, nor into the synthesizer.  Changes a, x0
cl_room jsr     roomy
        move    x:<arena,r3
        jmp     clip_place
roomy   move    x:<arena,a
        move    x:<c_10,x0
        add     x0,a    x:arena_end,x0
        cmp     x0,a
        jle     ro_done
        jsr     hop
        jne     ro_done
        bset    #23,x:overflow
        move    #>SECOND_END,x0
        move    x0,x:<arena
ro_done rts
; What began at x0 is not needed: from there on the memory is free again, or the whole second region if `hop` has
; been here since.  Changes a, x0, x1
back    move    x:arena_end,a
        move    #>SECOND_END,x1
        cmp     x1,a    #>SECOND,x1
        jne     bk_same
        tfr     x0,a
        cmp     x1,a
        jge     bk_same
        move    x1,x0
bk_same move    x0,x:<arena
        rts
        ENDIF

; X:$1040-$1107: what has no room elsewhere and is not asked for often
        org     p:$5040
; a * 256, or * 512, as much as there is room for
spread
        IF      BIG
        asl     a
        move    a,x0
        move    x0,a
        ENDIF
        rep     #8
        asl     a
        move    a,x0
        move    x0,a
        rts
; the same without the light: the place goes to that of vertex r3.  Keeps all r's.
clip_place
        move    (r0)+
        move    (r1)+
        clr     a       #V_PLACE,n3
        move    x:(r0)-,x0
        move    x:(r1)-,b
        sub     x0,a    #<$01,y0    ; lines up to the plane
        sub     x0,b
cl_shift
        cmp     y0,a
        jlt     cl_small
        asr     a
        asr     b       a1,a
        move    b1,b
        jmp     cl_shift
cl_small
        move    a1,x0
        move    b1,x1
        jsr     <quotient               ; of the way, 0.16; the whole way is 0
        move    a0,a
        move    #>$00ffff,x0
        and     x0,a    y:<c_40,y0
        cmp     x0,a    a1,x1
        mpy     x1,y0,b #>$7fffff,x0    ; the most is the whole way
        move    b0,b
        teq     x0,b
        move    b1,y:cl_t               ; * 128
        move    x:(r0),a
        move    x:(r1),b
        jsr     <between
        move    (r3)+
        nop
        move    a1,x:(r3+n3)            ; V_NORMAL: without a limit
        move    (r3)-
        jsr     spread
        move    x:v_cx,x0
        add     x0,a
        move    a,x:(r3+n3)
        move    y:(r0),a
        move    y:(r1),b
        jsr     <between
        tfr     a,b     x:v_aspect,y0
        abs     a
        move    a1,x0
        move    l:<c_round,a
        mac     -x0,y0,a
        tst     b       a1,a
        jpl     cl_below
        neg     a
cl_below
        move    (r3)+
        nop
        move    a1,y:(r3+n3)
        move    (r3)-
        jsr     spread
        move    x:v_cy,x0
        add     x0,a
        move    a,y:(r3+n3)
        rts
; Target artefact: edge r4 from vertex r0 to r1, n0 and n1 = V_PLACE: its ways are those of the places without their
; limit if one of the two has been cut at the eye's plane.  x1 = where r0 is.  Keeps y and the r's but r3.
is_far  move    r0,a
        move    #>ARENA,x0
        cmp     x0,a    r1,b
        jge     if_cut
        cmp     x0,b
        jlt     if_done
if_cut  jsr     ways
        move    (r4)+
        move    x:<tr_right,x0
        move    x0,x:(r4)
        move    x:<tr_wide,x0
        move    x0,y:(r4)+
        move    x:<tr_down,x0
        move    x0,x:(r4)
        move    x:<tr_high,x0
        move    x0,y:(r4)-
        move    (r4)-
        move    x:(r0+n0),x1
if_done rts

; tr_right, tr_wide, tr_down, tr_high: the way from vertex r0 to r1; wide and high are halved together until
; they have 23 bits, high is 1 at least.  Keeps the r's but r3, n0, n1.
ways    jsr     deltas
        move    l:<c_round,y            ; 2^23
wy_half asr     b
        asr     a
        sub     y,a
        jpl     wy_wide
        sub     y,b
        jpl     wy_high
        add     y,a
        add     y,b
        move    a0,x:<tr_wide
        move    b0,b
        tst     b       x:<c_1,x0
        teq     x0,b
        move    b1,x:<tr_high
        rts
wy_high add     y,b
wy_wide add     y,a
        jmp     wy_half
; tr_right, tr_down; a, b = twice how wide and how high, half0, half1 = twice where vertex r0 is: whole numbers
; of 48 bits
deltas  move    r0,r3
        jsr     full
        move    a10,l:<half0
        move    b10,l:<half1
        move    r1,r3
        jsr     full
        move    l:<half1,x
        sub     x,b     l:<half0,x
        sub     x,a     x:<c_1,x0
        jpl     wy_right
        neg     a       y:<c_m1,x0
wy_right
        move    x0,x:<tr_right
        tst     b       x:<c_1,x0
        jpl     wy_down
        neg     b       y:<c_m1,x0
wy_down move    x0,x:<tr_down
        rts
; a, b = twice where vertex r3 is, as whole numbers of 48 bits
full    move    r3,a
        move    #>ARENA,x0
        cmp     x0,a    x:<c_1,y0
        jlt     fu_place
        move    #V_NORMAL,n3
        move    #>1<<SHIFT,y1
        move    l:(r3+n3),x
        mpy     x1,y1,a x:v_cx,x1
        mac     x1,y0,a
        mpy     x0,y1,b x:v_cy,x0
        mac     x0,y0,b
        rts
fu_place
        move    #V_PLACE,n3
        nop
        move    l:(r3+n3),x
        mpy     x1,y0,a
        mpy     x0,y0,b
        rts

; b = a * 2^16 / y, whole numbers of 48 bits.  Keeps y.
fa_div  move    a1,b2
        move    a0,b1
        clr     a       #0,b0
        do      #48,fa_divided
        asl     b       a1,x1
        move    a0,x0
        adc     x,a
        sub     y,a
        jpl     fa_one
        add     y,a
        jmp     fa_bit
fa_one  bset    #0,b0
fa_bit  nop
fa_divided
        rts

; tr_wide = a1, and both ways halved if one has more than 23 bits: an end far behind the eye.
th_fit  move    a1,x0
        jset    #23,x0,tf_halve
        jclr    #23,x:<tr_high,tf_ok
tf_halve
        lsr     a       x:<tr_high,b
        lsr     b
        move    b1,x:<tr_high
tf_ok   move    a1,x:<tr_wide
        rts
me_later
        move    l:(r0)+,x
        move    x1,x:gap
        move    x0,x:<level
        move    x:(r0),x0
        move    x0,x:<tr_step
        jmp     <me_stated


        end
