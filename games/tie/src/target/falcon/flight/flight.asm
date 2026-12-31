; A scene of the flight on the DSP: meshes, lines and pictures of many objects to
; runs of 16-bit colours.  Target: DSP56001 at 32 MHz with the Falcon's 32K words.
; Record: analysis/functions/flight.md, for each routine under its DOS address, and
; #dsp there.  Derived from ../film/ship.asm, the Tech Room's single ship.
;
; To the DSP: how many words, where to (0 X, 1 Y, 2 P), the address, the words; or
; $800000 + a command and what belongs to it, see `commands`.  After `scan` it
; sends the picture: 256 * place + pieces, then for each piece 65536 * pixels +
; colour; with 0 pieces the number of pixels that come from the back buffer;
; ASK and what `ask` needs, which wants an answer; END and how far the edges' records
; went; or, before any run, AGAIN: they did not fit under what `frame` was given.
;
; Numbers are integers in 24 bits.  What has 16 bits in the original and has to run
; over like that, light and the boxes in the world, is held 256 times as large.
; Places in the picture are held to 22 bits, x of an edge to 16.8.

        opt     mu,nohdr,nomd,nointr

M_PBC           equ     $ffe0
M_HSR           equ     $ffe9
M_HRX           equ     $ffeb
M_HTX           equ     $ffeb
M_BCR           equ     $fffe

VIEW_W          equ     320             ; [D4C1E]
VIEW_H          equ     189             ; [D4C20]
VIEW_CX         equ     160
ASPECT          equ     $745d00         ; [EB72C] * 128
FARTHEST        equ     $3fffff         ; of a place in the picture

END             equ     $ffff00         ; to the host
ASK             equ     $fffe00
AGAIN           equ     $fffd00         ; the edges had no room: the frame once more

PERSIST         equ     $001b           ; X: where `gap` and `level` are

; ------------------------------------------------------------------ the memory
; X:$0000-$3fff is P:$4000-$7fff, Y:$0000-$3fff is P:$0000-$3fff; TOS has its
; loader at X:$3ea9.  The program is in P:$0200-$107f and P:$7da0-$7e9f.  work/flight16_dsp.mjs knows
; the places that are loaded.

PIECES          equ     $0100           ; X: of a run: at most 128
TREE            equ     $0100           ; Y: 256
TABLE           equ     $0180           ; X: 64: what a face's colour is for this object: [C1C50]
MARKED          equ     $01c0           ; X: 64: and what is painted on the target: [C1BEB], [C1C13]
RAW             equ     $0200           ; X: the ramps' bytes from 0xC190C on
COLOURS         equ     $0600           ; X: for each byte: a ramp in RAMPS + $800000 below 0x40, else a colour
ROWS            equ     $0740           ; X: the edges that begin on each line
BORDERS         equ     $0800           ; X: for each of two pages: [CDDF0], [CDDF4], 192 each
BORDER_RIGHT    equ     192
SLOT_FACES      equ     $0b00           ; X: which face: with SLOTS
LISTS           equ     $0ca0           ; X: x of edges that are no line
LISTS_END       equ     $1000
MASK            equ     $1000           ; X: the cockpit's outline: where each stretch ends; + $400000: a line's first is covered
RAMPS           equ     $1080           ; Y: 64 ramps, 32 colours each
VERTICES        equ     $1880           ; L: at most 110
CLIPS           equ     VERTICES+110*4  ; 48 points where an edge meets the eye's plane
CLIPS_END       equ     CLIPS+48*4
CORNERS         equ     CLIPS_END       ; 17 of something painted
LOOSE           equ     CORNERS+17*4    ; 24 places of it
LOOSE_END       equ     LOOSE+24
THIN_P          equ     LOOSE_END       ; the two of a line
THIN_Q          equ     THIN_P+1
EDGES           equ     THIN_Q+1        ; at most 127
SLOTS           equ     EDGES+128*4     ; 416
SLOTS_END       equ     SLOTS+416
MARKS           equ     SLOTS_END       ; 400
MARKS_END       equ     MARKS+400
SURFACES        equ     MARKS_END       ; 80 meshes
SURFACES_END    equ     SURFACES+80*7
SPACE           equ     SURFACES_END    ; what is behind everything, and 72 lines and pictures
SINGLES         equ     SPACE+7
SINGLES_END     equ     SPACE+73*7
RECORDS         equ     SINGLES_END
RECORDS_END     equ     RECORDS+640*6   ; so many at most;
MODEL           equ     RECORDS         ; what is above the last is for meshes: the host's to give away
MODEL_END       equ     $3da0
STARS           equ     MODEL_END       ; Y: 256 stars: how bright * 65536, its place in ST_CELLS; X: the program for them, up to $3e9f
; after a scan, where vertices were
ST_CELLS        equ     VERTICES        ; L: 125 * 2 words: z, x; y, y
ST_FAR          equ     ST_CELLS+250    ; L: for each axis 17 * 2, the farthest first, and one more for 0

; --- a mesh, all of it L: X, Y
M_POINTS        equ     0               ; how many, their places and normals * 256
M_EDGES         equ     1               ; how many
M_SIDES         equ     2               ; how many, the faces
M_TREE          equ     3               ; the first face of its tree, or 0: in their order
M_BOX           equ     4               ; least and most, three times
; a face
F_NORMAL        equ     0               ; X, * 256
F_MARK          equ     0               ; Y: what is painted on it, or 0
F_COLOUR        equ     1               ; Y: its place in TABLE
F_FLAGS         equ     2               ; Y; from bit 8 on its number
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
; what is painted on a face: Y: how many shapes; for each: X: its place in TABLE, Y: its byte for no light in RAW;
; X: what is taken off that, Y: what is added to a colour of TABLE; then for
; each: how far it can be seen, corners; width of a line; for each corner: its place in the face's list, * 2^18
; how many 32nds towards the one before; X: towards the one behind it
; a mesh of lines: M_POINTS; how many, the lines: for each its two vertices; width, colour

; --- a picture
; a vertex, a clipped point, a corner of something loose
V_XY            equ     0
V_ZS            equ     1               ; z, light * 256: -1 if it is not known yet
V_PLACE         equ     2               ; in the picture; X: $800000: not known
V_NORMAL        equ     3               ; X: where it is
V_SIZE          equ     4
; an edge of a mesh: flight.md#edges
E_KNOWN         equ     0               ; X: 1 right of the window, 2 left, 4 above or below, 8 in it, 32 traced, 128 behind the eye; Y: its record or 0
E_WIDE          equ     1               ; 1 right or -1, how much
E_HIGH          equ     2               ; 1 down or -1, how much
E_ENDS          equ     3               ; the V_PLACE of both ends
E_SIZE          equ     4
; an edge for the scan: flight.md#edge-records
R_NEXT          equ     0               ; the next one, how many lines are left with this one; 0: it has ended
R_STEP          equ     1               ; what changes from line to line: x, light
R_X             equ     2               ; on this line: x * 256, light * 256
R_REST          equ     3               ; X: 0: that is all; above 0, steep: lines until it moves a column, * 256 + 1; Y: lines a column,
                                        ; below 0 to the left; below 0: its x are in LISTS from Y on: A_LIST or A_LONG
R_SURFACE       equ     4               ; 0: a mark; the face's slot or the mark's record
R_SECOND        equ     5               ; the other face's or 0, a mark's shape; its partner
R_SIZE          equ     6
A_LIST          equ     $800000         ; one x for each line
A_LONG          equ     $800001         ; x * 256 and its step with 48 bits
; a surface
SF_WHERE        equ     0               ; X: 0 not open, SEEN, or its place in the stack; Y: open faces
SF_OBJECT       equ     1               ; X; Y: the first open face's slot; of a single thing its colour
SF_END          equ     2               ; X: behind its last slot; Y: the edge where it began.  Of a single thing: X: 1: behind
                                        ; every mesh; Y: the surface that came next
SF_BOX          equ     3               ; least and most in the world * 256: [rec+0], three times.  Of a single thing X: where it is
SF_PART         equ     6               ; X: component
SF_SIZE         equ     7
SEEN            equ     $ff
COPY            equ     $400000         ; as a colour: from the back buffer
; what is painted on one face
K_SURFACE       equ     0               ; its surface, its slot
K_TOP           equ     1               ; the next record, the first open shape
K_OWN           equ     2               ; the face's own colour, 1; then for each shape: its colour, whether it is open

; ----------------------------------------------------------- internal variables

        org     x:$0000
c_0             dc      0
c_1             dc      1
c_least         dc      $800002         ; no line
c_100           dc      $000100
c_15            dc      $008000         ; a number * 2^-8 or 2^16
c_w             dc      VIEW_W
c_h             dc      VIEW_H
c_7e            dc      $7e0000
c_ff            dc      $0000ff
c_20            dc      $000020
; $0a to $0d: L
        org     x:$000e
c_80            dc      $000080
c_high          dc      $ffff00
c_unknown       dc      $800000
c_space         dc      SPACE
c_whole         dc      $ff0000
state           dc      0               ; of the mesh
S_CROSSES       equ     0               ; it reaches behind the eye: [EBF26]
S_NEAR          equ     1               ; [D4051]
S_FAR           equ     2               ; four times as fine: 0x5A050
S_TARGET        equ     3               ; its marks have the target's colours
S_PLAIN         equ     4               ; nothing is painted on it
view_cy         dc      0
radius          dc      0
place           ds      3               ; of the object in the view
object          ds      1
lamps_n         dc      0
        org     x:PERSIST               ; they last from one picture to the next
gap             dc      0               ; [EBF1E]: an edge that shows nothing, * 4
level           dc      0               ; [D404E]
surface_now     ds      1               ; what a picture goes through
slot_now        ds      1
record_free     ds      1

        org     l:$000a
c_round         dc      $000000800000
c_half2         dc      $000000000100
tr_l48          ds      1
tr_s48          ds      1               ; the slope of a large one

; of the scan
        org     x:$0020
line            ds      1
row             ds      1               ; 256 * the place of its first pixel
active          ds      1               ; as R_NEXT of an edge before the first
row_at          ds      1
from            ds      1
to              ds      1
end             ds      1               ; of the stretch
covered         ds      1               ; bit 0
current         ds      1               ; the surface that is seen; 0: not known
depth           ds      1
above           ds      1               ; [F5003]
marks_open      ds      1
border          ds      1               ; this line's in BORDERS
run_n           ds      1
run_left        ds      1
run_off         ds      1               ; from its edge to its first pixel
run_d           ds      1               ; what its light changes, * 2^17
run_by          ds      1
run_a           ds      1
mark_top        ds      1
near_x          ds      1

; of the faces and edges, in the same place
        org     x:$0020
face_now        ds      1
lamp_now        ds      1
smooth          ds      1
facing          ds      1
beyond          ds      1
left_of         ds      1
in_it           ds      1
seen_any        ds      1
missing         ds      1
tr_high         ds      1
tr_wide         ds      1
tr_right        ds      1
tr_down         ds      1
tr_a            ds      1               ; the light at both ends
tr_b            ds      1
tr_step         ds      1
tr_steep        ds      1               ; bit 0
tr_slope        ds      1               ; 16.8
tr_top          ds      1
tr_n            ds      1
tr_x            ds      1
tr_l            ds      1
tr_r            ds      1
tr_far          ds      1
tr_whole        ds      1
tr_part         ds      1
tr_up           ds      1               ; bit 0: it is given from below
tr_large        ds      1               ; bit 0: beyond 15 bits
tr_surface      ds      1
tr_first        ds      1
tr_second       ds      1
mesh_now        ds      1

; of the stars, in the same place and in Y
        org     l:$0020
st_axes         ds      6               ; along right, down and ahead of the view: z, x three times; y, y
st_steps        ds      6               ; one of them on: z, x; 48 bits each
st_least        ds      2               ; where the cube round the eye begins: z, x; y, y
st_slice        ds      2               ; and where a slice of it is
st_a            ds      2
st_b            ds      2
        org     x:$0036
st_n            ds      1
st_scale        ds      1
st_light        ds      1
st_x            ds      1

        org     x:$0040
turned          ds      3
bounds          ds      6               ; the box in the view: x, y, z
world_at        ds      3               ; from the camera to the object / 32 * 256
part            ds      1
lt_x            ds      3               ; from a lamp to a vertex

        org     x:$0080
RECIP           dc      $7fffff,$7fffff ; 2^23 / n
nth             set     2
                dup     62
                dc      (8388608+nth-1)/nth
nth             set     nth+1
                endm

        org     y:$0000
mat7            dsm     9               ; the object's axes in the view, * 128
; $0a to $0d: L
        org     y:$0010
mat8            dsm     9               ; and * 256
        org     y:$0019
clip_free       ds      1
        org     y:$0020
; a line of some width
th_w            ds      1
th_a            ds      1               ; [D35F4]
th_b            ds      1
th_half         ds      1
th_light        ds      1
th_side         ds      1
th_step         ds      1
th_take         ds      1               ; SF_SIZE if it is a surface of its own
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
; what a picture goes through
single_now      ds      1
mark_free       ds      1
list_free       ds      1
; lit by lamps
lt_v            ds      1
lt_d            ds      1
lt_w            ds      1
; cut, and loose places
clip_t          ds      1
clip_b          ds      1
clip_f          ds      1
cl_n            ds      1
cl_at           ds      1
cl_to           ds      1
cl_k            ds      1
ln_left         ds      1
ln_at           ds      1
        org     y:$0040
world           dsm     9               ; its axes in the world: right, -front, up for each axis there * 4
record_end      ds      1               ; how far RECORDS go in this frame; 0: that was not enough
        org     y:$0050
lamps           ds      32              ; at most eight explosions: x, y, z, power
        org     y:$0080
stack           ds      64              ; [EFF10]: the surfaces under the first
        org     l:$00c0
NO_EDGE         dc      $0000c0000000   ; behind the last one: not left, 0, as far right as can be, 0, no surface, 0
                dc      0
                dc      $7fffff000000
                dc      0
                dc      0
                dc      0
        org     l:$00c8
lamp            ds      6               ; the light, and turned round

; ==================================================================== commands

; No interrupt is ever let in, so the program begins where their vectors would be.
; What the internal memory has room for is what is done for each line, each edge
; on it and each run.

SEND    macro   what
        jclr    #1,x:<<M_HSR,*
        movep   what,x:<<M_HTX
        endm

        org     p:$0000
start   movep   #1,x:<<M_PBC
        movep   #0,x:<<M_BCR
        ori     #3,mr
        movep   #>$464c59,x:<<M_HTX     ; "FLY": the host wants to see that it runs
main    jsr     <get
        tst     a       #commands,r0
        jmi     <command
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
command move    a1,n0
        nop
        movem   p:(r0+n0),r0
        nop
        jmp     (r0)

get     jclr    #0,x:<<M_HSR,*
        movep   x:<<M_HRX,a
        rts

; ==================================================================== the scan

; DOS: 0x627F1; record: flight.md#scan
; The next line's edges in order; new ones before those at the same place.  r7 =
; the one before, x0 = its x.
sl      move    #active,r7
        move    x:<c_least,x0
        move    x:<active,r0
        move    x:<c_1,y1
ad      move    y:(r0),a
        sub     y1,a    x:(r0),r2
        jle     <ad_ends
        move    r0,r1
        move    a1,y:(r0)+
        move    l:(r0)+,y
        move    l:(r0)+,ab
        add     y0,b    x:(r0)-,y0
        add     y1,a    b1,y:(r0)
        tfr     y0,b    x:<c_1,y1
        tst     b
        jne     <ad_steep
ad_x    cmp     x0,a    a,x:(r0)
        jlt     <ad_moved
        move    a,x0
        move    r1,r7
        move    r2,r0
        jmp     <ad

ad_moved
        move    r2,x:(r7)               ; out, and in again
        move    #active,r3
        move    #R_X,n5
ad_find move    x:(r3),r5
        nop
        move    x:(r5+n5),b
        cmp     a,b
        jgt     <ad_place
        move    r5,r3
        jmp     <ad_find
ad_place
        move    r5,x:(r1)
        move    r1,x:(r3)
        move    r2,r0
        jmp     <ad

; Its x goes by columns: b = lines until the next one.
ad_steep
        jmi     <ad_list
        move    x:<c_100,y0
        sub     y0,b    (r0)+
        jgt     <ad_same
        move    x:<c_100,x1
        move    y:(r0),y0
        jset    #23,y0,ad_left
        add     y0,b
        add     x1,a    b1,x:(r0)-
        jmp     <ad_x
ad_left sub     y0,b
        sub     x1,a    b1,x:(r0)-
        jmp     <ad_x
ad_same move    b1,x:(r0)-
        jmp     <ad_x

ad_ends jlt     <ad_new
        move    a1,y:(r0)
        move    r2,x:(r7)
        move    r2,r0
        jmp     <ad

ad_new  move    x:<row_at,r3
        nop
        move    x:(r3)+,a
        tst     a       r3,x:<row_at
        jeq     <sl_go
        move    #R_X,n0
        move    #R_X,n1
nw      move    a1,r0
        move    #active,r3
        move    x:(r0),x1
        move    x:(r0+n0),a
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

; DOS: 0x626C0; record: flight.md#scan, #outline
; r4 = the outline's next stretch.
sl_go   move    x:(r4)+,a
        clr     b       #>$400000,x0
        cmp     x0,a    b1,x:<covered
        jlt     <sl_open
        sub     x0,a    x:<c_w,x1
        bset    #0,x:<covered
        cmp     x1,a
        jge     <sl_next                ; the whole line
sl_open move    a1,x:<end
        move    x:<c_space,x0
        move    x0,x:<current
        move    b1,x:<depth
        move    b1,x:<above
        move    x:<border,r0
        move    x:<active,r6
        move    #>NO_EDGE,x0
        move    r6,a
        cmp     x0,a    #R_X,n6
        jeq     <sl_from                ; its left border stays
        move    x:<c_15,y1
        move    x:(r6+n6),x0
        mpy     x0,y1,b x:(r0),x1
        move    b1,b
        cmp     x1,b    x:<c_w,a
        jle     <sl_no_space
        cmp     x1,a
        jgt     <sl_space               ; space that was covered on the left
sl_no_space
        tst     b       x:<c_0,x0
        tmi     x0,b
        cmp     b,a
        tlt     a,b
        move    b1,x:(r0)
sl_from move    x:(r0),b
sl_which
        move    x:<end,x0
        cmp     x0,b    x:<c_w,x1
        jlt     <sl_begins
        jsr     <next
        jmp     <sl_which
sl_begins
        move    b1,x:<from
        jclr    #0,x:<covered,ev
        tfr     x0,a    x0,x:<from
        cmp     x1,a
        jge     <sl_next

; An edge: x is as far as this stretch goes, or beyond it.
ev      move    r6,r7
        move    #R_X,n7
        move    x:<c_15,y1
        move    x:(r7+n7),x1
        mpy     y1,x1,a #R_SURFACE,n7
        move    a1,a
ev_far  move    x:<end,x0
        cmp     x0,a    a1,x:<to
        jge     <ev_border
        move    l:(r7+n7),ab
        tst     a       a1,r3
        jeq     <ev_mark
        move    x:<c_space,x0
        cmp     x0,a    b1,r1
        jgt     <ev_single
        move    y:(r3),b
        tst     b       x:<line,y0
        jeq     <ev_fresh
        move    #R_SECOND,n7
        move    x:<c_1,x1
        cmp     x1,b    x:(r1),a
        jne     <ev_many
        cmp     y0,a    x:(r7+n7),b
        jne     <ev_more
        tst     b       x:<c_least,x0   ; it was the only one
        jeq     <ev_leave
        move    x0,x:(r1)
        move    b1,r1                   ; and the other one begins
        jsr     <close_run
        move    x:<line,y0
        move    y0,x:(r1)
ev_show move    (r3)+
        move    r1,y:(r3)+
        move    r7,y:(r3)
ev_next move    x:(r7),r6
        jmp     <ev

ev_leave
        clr     a       x0,x:(r1)
ev_left move    a1,y:(r3)

; DOS: 0x63CD0; record: flight.md#scan
; The surface r3 ends.  If it was the first, another one is seen.
leave   move    x:(r3),a
        move    r3,x1
        clr     b       x:<current,x0
        move    b1,x:(r3)
        tfr     x1,b
        cmp     x0,b    x:<above,b
        jeq     <lv_seen
        jsr     <take
        jmp     <ev_next
lv_seen tst     b
        jeq     <lv_order
        jsr     <paint                  ; the last one is known to be the next
        move    #stack,r0
        move    x:<depth,n0
        nop
        move    y:(r0+n0),r1
        move    #>SEEN,x0
        move    r1,x:<current
        move    x0,x:(r1)
        move    x:<above,a
        move    x:<depth,b
        move    x:<c_1,x0
        sub     x0,a
        sub     x0,b    a1,x:<above
        move    b1,x:<depth
        jmp     <ev_next
lv_order
        jset    #0,x:<covered,lv_covered
        jsr     <paint
        jsr     <uncover
        jmp     <ev_next
lv_covered
        move    x:<depth,a
        tst     a       x:<c_space,x0
        jeq     <lv_nothing
        move    x:<c_0,x0
lv_nothing
        move    x0,x:<current
        jmp     <ev_next

ev_single
        move    x:(r3),a
        tst     a
        jne     <leave

; DOS: 0x63E78; record: flight.md#scan
; The surface r3 begins.
enter   move    x:<current,b
        tst     b       x:<c_space,x0
        jeq     <en_under               ; what is seen is not known
        cmp     x0,b    b1,r2
        jeq     <en_first
        move    r3,r0
        jsr     <nearer
        move    r3,x0
        move    r0,b
        cmp     x0,b    x:<above,a
        jne     <en_under
        move    x:<c_1,x0
        add     x0,a    x:<current,r2
        move    a1,x:<above
        jsr     <put
en_first
        jsr     <paint
        move    #>SEEN,x0
        move    r3,x:<current
        move    x0,x:(r3)
        jmp     <ev_next
en_under
        move    r3,r2
        clr     a
        move    a1,x:<above
        jsr     <put
        jmp     <ev_next

; None of its faces was open: the surface begins.
ev_fresh
        move    #R_SECOND,n7
        nop
        move    x:(r7+n7),b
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
        move    r7,y:(r3)-
        move    (r3)-
        jmp     <enter

; ------------------------------------------------------------------------- runs

; DOS: 0x64088; record: flight.md#runs
; A run of what is seen, from `from` up to `to`; then that is `from`.  Keeps r1,
; r3, r4 and r7.
close_run                               ; if that is r3
        move    r3,x1
        move    x:<current,b
        cmp     x1,b
        jne     <pt_none
paint   move    x:<from,x0
        move    x:<to,b
        sub     x0,b    x:<current,r0
        jle     <pt_none
        move    b1,x:<run_n
        move    #SF_OBJECT,n0
        move    x:<c_space,x1
        move    r0,a
        cmp     x1,a    y:(r0+n0),a
        jge     <pt_flat                ; what is no mesh has its colour here
        move    a1,x:<run_a
        move    a1,r2
        nop
        move    y:(r2),a
        tst     a
        jmi     <pt_ramp
pt_flat move    x:<c_80,y0
        mpy     x0,y0,b x:<row,y1
        move    b0,b
        add     y1,b    x:<to,x0
        move    x0,x:<from
        move    #>COPY,x0
        cmp     x0,a    a1,x1
        jeq     <pt_copy
        move    x:<run_n,a
        move    x:<c_ff,y0
        cmp     y0,a    a1,x0
        jgt     <pt_wide
        move    x:<c_1,y0
        add     y0,b    x:<c_15,y1
        mpy     x0,y1,a
        SEND    b1
        move    a0,a
        add     x1,a
        SEND    a1
pt_none rts
pt_copy
        SEND    b1
        move    x:<run_n,x0
        SEND    x0
        rts

; Shaded: r2 = the edge on the left, r0 = the one on the right.
pt_ramp move    a1,r5
        move    #SF_END,n0
        move    #R_SURFACE,n7
        move    y:(r0+n0),r2
        move    l:(r7+n7),ab
        move    r0,x0
        cmp     x0,a    x:<run_a,x1
        jne     <pt_partner
        cmp     x1,b    #R_SECOND,n7
        jeq     <pt_here
        nop
        move    x:(r7+n7),b
        cmp     x1,b
        jne     <pt_partner
pt_here move    r7,r0
pt_between
        move    #R_X,n2
        move    #R_X,n0
        move    x:<c_15,y0
        move    l:(r2+n2),x             ; x1 = where, x0 = its light
        mpy     x1,y0,a x:<c_7e,y1
        tfr     x0,b    x:<from,x1
        not     b       a1,x0           ; dark is far along the ramp
        and     y1,b    x1,a
        sub     x0,a    b1,x:<run_a
        move    a1,x:<run_off
        move    l:(r0+n0),x
        tfr     x0,b    x:<run_a,x0
        not     b
        and     y1,b
        move    b1,b
        sub     x0,b    a1,y1
        jeq     <pt_even
        mpy     x1,y0,a b1,x:<run_d
        move    a1,a
        move    x:<from,x0
        sub     x0,a
        add     y1,a    #>$000040,x1    ; from the one edge to the other
        jle     <pt_odd
        move    b1,b
        abs     b       y1,x0
        move    b1,x0
        mpy     x0,x1,b x:<c_100,x0     ; b1 = how many steps of 64
        cmp     x0,a    a1,y0
        jge     <pt_odd
        tfr     y1,a
        cmp     x0,a    b1,x1
        jge     <pt_odd
        tst     a       #RECIP,r0
        jpl     <pt_begun
        clr     a                       ; it begins before the edge
        move    a1,x:<run_off
pt_begun
        jmp     <shaded

; Even light, run_a: one colour.
pt_even move    x:<run_a,x0
        move    x:<c_20,y0
        mpy     x0,y0,b x:<from,x0
        move    b1,n5
        nop
        move    y:(r5+n5),a
        jmp     <pt_flat

; ---------------------------------- of the meshes: what is done for each vertex

; DOS: 0x59DF8, 0x5A050; record: flight.md#vertices
; The vertices of the mesh mesh_now into the view.  A mesh four times as fine has
; been compiled as four times as large.
vertices
        move    x:<mesh_now,r3
        move    #VERTICES,r1
        move    #mat7,r5
        move    y:(r3),r0
        do      x:(r3),ve_all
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
        move    y0,y:(r1)+              ; not lit yet
        move    x:<c_unknown,x0
        move    x0,x:(r1)+              ; and no place in the picture
        move    r2,x:(r1)+
ve_all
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


; Target artefact: x0 * y0 / x1, all positive, in a0.
quotient
        mpy     x0,y0,a
        andi    #$fe,ccr
        rep     #24
        div     x1,a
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

; ============================================================ external program

        org     p:$0200

commands
        dc      frame
        dc      new_object
        dc      new_part
        dc      mesh
        dc      lines
        dc      picture
        dc      posts
        dc      explosions
        dc      scan
        dc      stars

; ---------------------------------------------------------- of the scan: the rest

; the host sends which borders: 0 or 384
scan    move    y:record_end,b
        tst     b
        jeq     <sc_again
        jsr     <get
        move    #>BORDERS,x0
        move    #-1,m5
        add     x0,a
        move    a1,x:<border
        clr     a       #ROWS,r0
        move    a1,x:<line
        move    a1,x:<row
        move    a1,x:<marks_open
        move    r0,x:<row_at
        move    #NO_EDGE,r0
        move    #MASK,r4
        move    r0,x:<active
        jmp     <sl

; Is the outline's list where the next line begins?  It is: all of a line's
; stretches have been taken when it ends at the window's border.
sl_done move    x:<border,r0            ; an edge or the outline has reached the right border
        move    #BORDER_RIGHT,n0
        move    x:<c_w,x0
        move    x0,x:(r0+n0)
sl_ends move    x:<marks_open,a
        tst     a       x:<current,b
        jne     <close_marks
sl_marked
        tst     b       b1,r0           ; what is open is closed
        jeq     <sl_hidden
        clr     a
        move    a1,x:(r0)
        move    a1,y:(r0)
sl_hidden
        move    x:<depth,b
        tst     b       #stack+1,r5
        jeq     <sl_next
        clr     a
        do      b1,sl_next
        move    y:(r5)+,r0
        nop
        move    a1,x:(r0)
        move    a1,y:(r0)
        nop
sl_next move    x:<line,a
        move    x:<c_1,x0
        add     x0,a    x:<c_h,x1
        cmp     x1,a    a1,x:<line
        jeq     <sc_ends
        move    #>VIEW_W*256,x0
        move    x:<row,a
        add     x0,a    x:<c_1,x0
        move    a1,x:<row
        move    x:<border,a
        add     x0,a
        move    a1,x:<border
        jmp     <sl
sc_again
        jsr     <get
        SEND    #>AGAIN
        jmp     <main
sc_ends SEND    #>END
        move    x:<record_free,b
        SEND    b1
        move    #8,m5
        jmp     <main

; DOS: 0x62A72 and eight more; record: flight.md#outline
; The next stretch: x0 = its end.  Keeps a, b and x1.
next    move    x:(r4)+,x0
        bchg    #0,x:<covered
        move    x0,x:<end
        rts

; DOS: 0x626C0; record: flight.md#scan
; What was covered on the left in the last picture and is space now: up to b.
sl_space
        move    b1,x:<near_x
        move    x1,x:<from
ss_which
        tfr     x1,a    x:<end,x0
        cmp     x0,a
        jlt     <ss_first
        jsr     <next
        jmp     <ss_which
ss_first
        jclr    #0,x:<covered,ss_loop
        move    x0,x:<from
        tfr     x0,a    x:<c_w,x1
        cmp     x1,a
        jge     <sl_next
ss_loop move    x:<near_x,a
        move    x:<end,x0
        cmp     x0,a    x:<c_w,x1
        jlt     <ss_last
        tfr     x0,b
        cmp     x1,b
        jge     <ss_border
        jset    #0,x:<covered,ss_covered
        move    x0,x:<to
        jsr     <paint
        jsr     <next
        jmp     <ss_loop
ss_covered
        move    x0,x:<from
        jsr     <next
        jmp     <ss_loop
ss_border
        move    x1,x:<near_x
ss_last jset    #0,x:<covered,ss_behind
        move    x:<near_x,x0
        move    x0,x:<to
        jsr     <paint
        jmp     <ss_done
ss_behind
        move    x:<end,x0
        move    x0,x:<from
ss_done move    x:<c_w,x0
        move    x:<from,b
        cmp     x0,b    x:<border,r0
        jge     <sl_next
        move    x:<near_x,x0
        move    x0,x:(r0)
        jmp     <sl_from

; The edge r7, at a, is where this stretch ends or beyond it.
ev_border
        move    r7,b
        move    #>NO_EDGE,x1
        cmp     x1,b    a1,x:<near_x
        jeq     <rest
        jset    #0,x:<covered,eb_open
        move    x0,x:<to
        bset    #0,x:<covered
        jsr     <paint
        move    x:<end,b
        move    x:<c_w,x1
        cmp     x1,b
        jge     <sl_done
        move    x:(r4)+,b
        cmp     x1,b    b1,x:<end
        move    b1,x:<from
        jge     <sl_done
        jmp     <eb_next
eb_open bclr    #0,x:<covered
        move    x:<current,a
        tst     a       a1,r0
        jne     <eb_known
        jsr     <under
        move    r0,x:<current
eb_known
        move    #>SEEN,x0
        move    x0,x:(r0)
        move    x:(r4)+,x0
        move    x0,x:<end
eb_next move    #R_SURFACE,n7
        move    x:<near_x,a
        jmp     <ev_far

; DOS: 0x62EC3; record: flight.md#scan
; From the last edge to the right border.
rest    move    x:<end,x0
        move    x:<c_w,b
        cmp     x0,b
        jle     <re_last
        jset    #0,x:<covered,re_covered
        jsr     <re_what
        jeq     <re_space
        move    x:<end,x0
        move    x0,x:<to
        jsr     <paint
        jmp     <re_next
re_covered
        move    x0,x:<from
re_next jsr     <next
        jmp     <rest
re_last jset    #0,x:<covered,sl_done
        jsr     <re_what
        jeq     <re_space
        move    x:<c_w,x0
        move    x0,x:<to
        jsr     <paint
        jmp     <sl_done
re_space                                ; only what was not space in the last picture
        move    x:<border,r0
        move    #BORDER_RIGHT,n0
        move    x:<from,x0
        move    x:(r0+n0),x1
        move    x0,x:(r0+n0)
        move    x1,x:<near_x
rs_one  move    x:<near_x,a             ; to the stretch's end, or as far as that
        move    x:<end,x0
        jset    #0,x:<covered,rs_covered
        cmp     x0,a
        tgt     x0,a
        move    a1,x:<to
        jsr     <paint
        jmp     <rs_next
rs_covered
        move    x0,x:<from
rs_next move    x:<end,b
        move    x:<c_w,x0
        cmp     x0,b
        jge     <sl_ends
        jsr     <next
        jmp     <rs_one

re_what move    x:<current,a            ; what is seen here: Z if it is space
        tst     a       x:<c_space,x0
        jne     <rw_known
        jsr     <under
        move    r0,x:<current
        move    r0,a
        move    x:<c_space,x0
rw_known
        cmp     x0,a
        rts

; a run of more than 255 pixels of one colour: a = how many, b = its place, x1 = the colour
pt_wide move    #>2,y1
        add     y1,b    #>$ff0000,x0
        SEND    b1
        sub     y0,a    x:<c_15,y1
        move    a1,y0
        tfr     x1,b
        add     x0,b
        SEND    b1
        mpy     y0,y1,a
        move    a0,a
        add     x1,a
        SEND    a1
        rts

; The edge on the right is the one that the left one had last, if that has not
; ended, or the first from here on that the face has.
pt_partner
        move    #R_SECOND,n2
        nop
        move    y:(r2+n2),a
        tst     a       a1,r0
        jeq     <pp_look
        nop
        move    y:(r0),b
        tst     b
        jne     <pt_between
pp_look move    x:<current,y1
        move    x:<run_a,y0
        move    r7,r0
        move    #R_SURFACE,n0
        move    #>NO_EDGE,x1
pp_one  move    r0,a
        cmp     x1,a
        jeq     <pp_none
        move    l:(r0+n0),ab
        cmp     y1,a    x:(r0),x0       ; the next one
        jne     <pp_next
        cmp     y0,b    #R_SECOND,n0
        jeq     <pp_met
        nop
        move    x:(r0+n0),b
        cmp     y0,b    #R_SURFACE,n0
        jeq     <pp_met
pp_next move    x0,r0
        jmp     <pp_one
pp_none clr     a       #R_X,n0         ; none: the light stays as it is
        move    a1,y:(r2+n2)
        move    r2,r0
        move    x:<c_7e,y1
        move    y:(r0+n0),b
        not     b
        and     y1,b
        move    b1,x:<run_a
        jmp     <pt_even
pp_met  move    r0,y:(r2+n2)
        jmp     <pt_between

; Between two edges, not far apart: y0 = how many pixels, x1 = how many steps of
; 64 the light changes, r0 = RECIP.  The original adds an error along the line,
; so that two shades mix; here the shades have halves between them instead, 32 in
; a ramp, and the run goes to the host in pieces of one colour.  Target artefact
; from here to `sd_send`.
shaded  tfr     y0,b    x1,n0
        cmp     x1,b    #>$004000,y1
        jlt     <sh_steep
        move    x:(r0+n0),x0
        mpy     y0,y1,a
        move    a0,y0
        mpy     x0,y0,a                 ; pixels a step, * 2^15
        tfr     a,b
        asl     b
        asl     b       x:<run_off,x0
        move    b,x:<run_by             ; two steps are a colour, * 2^16
        jclr    #17,x:<run_a,sh_first
        asl     a
        jset    #23,x:<run_d,sh_first
        clr     a
sh_first
        mpy     x0,y1,b x:<run_a,x1
        move    b0,b
        sub     b,a     x:<c_20,y1
        asl     a
        mpy     y1,x1,b x:<run_d,y0     ; the first colour
; a = pixels until the next colour * 2^16, b1 = the first colour, y0 = the sign of
; the way
sh_pieces
        move    r5,r6
        move    b1,n6
        jset    #23,y0,sh_down
        move    #>31,b
        move    n6,x0
        sub     x0,b    (r6)+n6
        move    #1,n6
        jmp     <sh_ways
sh_down move    n6,b
        move    (r6)+n6
        move    #-1,n6
sh_ways move    #>$00ffff,x0
        add     x0,a    x:<run_n,y0
        jsr     <sh_most
        move    #PIECES,r2
        tst     b       #0,y0
        jeq     <sh_last
        move    x:<c_whole,x0
        do      b1,sh_pieced
        cmp     y1,a    a,b
        jlt     <sh_goes_on
        enddo
        jmp     <sh_last
sh_goes_on
        and     x0,b    x:<run_by,x1
        jgt     <sh_piece
        add     x1,a    (r6)+n6
        jmp     <sh_next
sh_piece
        sub     y0,b    b1,y0
        add     x1,a    y:(r6)+n6,x1
        add     x1,b
        move    b1,x:(r2)+
sh_next nop
        nop
sh_pieced
        jmp     <sh_last
sh_last tfr     y1,b    y:(r6),x1
        sub     y0,b
        add     x1,b
        move    b1,x:(r2)+

; r2 = behind the pieces
sd_send move    r2,a
        move    #>PIECES,x0
        sub     x0,a    x:<from,x0
        move    x:<c_80,y0
        mpy     x0,y0,b a1,x1
        move    b0,b
        add     x1,b    x:<row,y1
        add     y1,b    #PIECES,r2
        SEND    b1
        do      x1,sd_sent
        jclr    #1,x:<<M_HSR,*
        movep   x:(r2)+,x:<<M_HTX
sd_sent
        tfr     x0,a    x:<run_n,x1
        add     x1,a    x:<to,x0
        cmp     x0,a    a1,x:<from
        jlt     <paint                  ; there is more
        rts

; run_n is at most 127: y1 = that * 2^16.  Keeps a and b.
sh_most move    #>$7f0000,y1
        jset    #7,x:<run_n,sm_most
        jset    #8,x:<run_n,sm_most
        move    x:<run_n,x1
        move    x:<c_15,y1
        asr     a                       ; it can be beyond 24 bits
        move    a,l:<tr_l48
        mpy     y1,x1,a
        move    a0,y1
        move    l:<tr_l48,a
        asl     a
        rts
sm_most move    #>127,x1
        move    x1,x:<run_n
        rts

; More than a step a pixel.
sh_steep
        move    y0,n0
        move    x:<run_d,y1
        move    x:(r0+n0),x0
        mpy     x0,y1,b x:<run_a,a
        move    #>$01ff00,x0
        add     x0,a    x:<run_off,x0
        move    b1,x1                   ; what a pixel changes
        tfr     x0,b    #>64,y0
        cmp     y0,b
        jlt     <sh_near
        tfr     y0,b
sh_near tst     b
        jeq     <sh_pixels
        rep     b1
        add     x1,a
; a = the light, x1 = what it changes from pixel to pixel
sh_pixels
        move    x1,x:<run_by
        jsr     <sh_most
        move    x:<run_by,x1
        move    #PIECES,r2
        move    x:<c_20,y0
        move    x:<c_0,x0
        do      x:<run_n,sp_pixel
        tst     a       a,b
        tmi     x0,b
        add     x1,a    b1,y1
        mpy     y0,y1,b
        move    b1,n5
        nop
        move    y:(r5+n5),b
        bset    #16,b1
        move    b1,x:(r2)+
sp_pixel
        jmp     <sd_send

; The same for edges that are far apart, or the wrong way round: exactly as the
; original steps on from its edge, 512ths of a step for each pixel, cut off.
pt_odd  move    x:<c_15,y0
        move    #R_X,n0
        nop
        move    x:(r0+n0),x1
        mpy     x1,y0,a x:<from,x0
        move    a1,a
        sub     x0,a    x:<run_off,x0
        add     x0,a    x:<c_0,x1       ; how far apart
        tfr     x0,b    x:<run_d,y1
        tst     b
        tmi     x1,b
        move    b1,x:<run_off
        tfr     y1,b
        tst     a
        jpl     <po_right
        neg     b
po_right
        move    b1,x:<run_d             ; from here on the sign of its way
        abs     b
        abs     a       b1,x0
        mpy     x0,y0,b a1,x1
        tst     a       b1,x0
        jeq     <po_step                ; then it is the whole difference
        move    x:<c_1,y0
        jsr     <quotient
        move    a0,x0
po_step tfr     x0,a    x0,x:<run_by
        tst     a       x:<c_80,y0
        jeq     <pt_even
        mpy     x0,y0,b x:<run_off,y1
        move    b0,x1                   ; the same * 256
        mpy     y1,x1,a
        asr     a       x:<run_a,x0
        jclr    #23,x:<run_d,po_up
        neg     a
po_up   clr     b
        move    x0,b0
        add     b,a
        jpl     <po_light
        clr     a
po_light
        clr     b       x:<c_7e,x0
        move    x0,b0
        cmp     b,a
        tgt     b,a
        move    a0,a
        move    #>$01ff00,x0
        add     x0,a    x:<run_by,b
        move    #>1024,x0
        cmp     x0,b    x:<c_20,y1
        jlt     <po_pieces
        jclr    #23,x:<run_d,sh_pixels
        tfr     x1,b
        neg     b
        move    b1,x1
        jmp     <sh_pixels
po_pieces
        move    a1,x0
        mpy     x0,y1,b #>$03ffff,x1
        and     x1,a    b1,x:<run_a     ; its first colour
        jset    #23,x:<run_d,po_falls
        move    a1,x0
        move    #>$040000,a
        sub     x0,a
po_falls
        move    a1,x:<run_off           ; so far to the next one
        move    #>1024,x0
        move    #>4096,y0
        move    x:<run_by,x1
        jsr     <quotient               ; pixels a colour, * 4096
        move    a0,a
        tfr     a,b     a1,y1
        rep     #4
        asl     b
        move    b,x:<run_by
        move    x:<run_off,x0
        move    #>8,y0
        mpy     x0,y0,a
        move    a0,x0
        mpy     x0,y1,a x:<run_a,b
        rep     #5
        asl     a
        move    x:<run_d,y0
        jmp     <sh_pieces

; A second face of a surface, or two more: r1 is not open yet, b = the other one.
ev_more tst     b       y0,x:(r1)
        move    #>2,a
        jeq     <em_count
        move    b1,r2
        move    r1,x1
        move    x:(r2),b
        cmp     y0,b    x:<c_least,x0
        jne     <em_three
        move    x0,x:(r2)               ; the open one ends, and this one begins
        jsr     <close_run
        jmp     <ev_show
em_three
        move    y0,x:(r2)
        move    r2,b
        cmp     x1,b    #>3,a
        jge     <em_count
        move    r2,r1
em_count
        move    a1,y:(r3)
em_near move    #SF_OBJECT,n3
        move    r1,a
        move    y:(r3+n3),x0
        cmp     x0,a
        jge     <ev_next
        jsr     <close_run
        jmp     <ev_show

; Two or more of its faces were open: b.
ev_many cmp     y0,a
        jeq     <mn_ends
        move    y0,x:(r1)
        add     x1,b    #SF_OBJECT,n3
        move    b1,y:(r3)
        move    r1,a
        move    y:(r3+n3),x0
        cmp     x0,a
        jge     <mn_second
        jsr     <close_run
        jsr     <show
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
        move    #SF_OBJECT,n3
        move    r1,a
        move    y:(r3+n3),x0
        cmp     x0,a
        jne     <ev_next
        jsr     <close_run
mn_rest jsr     <another
        jmp     <ev_next
mn_ends sub     x1,b    x:<c_least,x0
        move    x0,x:(r1)
        move    b1,y:(r3)
        move    #SF_OBJECT,n3
        move    r1,a
        move    y:(r3+n3),x0
        cmp     x0,a
        jne     <mn_second
        jsr     <close_run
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
        cmp     x0,a    #SF_END,n3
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

; The surface shows face r1 from the edge r7 on.
show    move    #SF_OBJECT,n3
        nop
        move    r1,y:(r3+n3)
        move    #SF_END,n3
        nop
        move    r7,y:(r3+n3)
        rts

; The first open face from r1 on, and the first edge that it has on this line.
another move    #SF_END,n3
        move    x:<line,y0
        move    x:(r3+n3),x0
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
        move    #>NO_EDGE,x1
an_whose
        move    r0,a
        cmp     x1,a
        jeq     <an_next_face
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
        jmp     <an_whose
an_next_face                            ; open, but its edges are gone
        move    (r1)+
        move    #SF_END,n3
        move    x:<line,y0
        move    x:(r3+n3),x0
        move    r1,a
        cmp     x0,a
        jlt     <an_one
        rts
an_it   move    #SF_OBJECT,n3
        nop
        move    r1,y:(r3+n3)
        move    #SF_END,n3
        nop
        move    r0,y:(r3+n3)
        rts

; -------------------------------------------------- the order of the surfaces

; The surface under the one that ended is seen.
uncover jsr     <under
        move    #>SEEN,x0
        move    r0,x:<current
        move    x0,x:(r0)
        rts

; DOS: 0x64668; record: flight.md#order
; r0 = the first of the surfaces under the current one, out of the stack.  Keeps
; r3, r4 and r7.
under   move    x:<depth,n5
        move    #stack,r5
        move    n5,b
        tst     b       x:<c_1,x0
        jeq     <un_none
        sub     x0,b    (r5)+n5
        nop
        move    y:(r5)-,r0
        jeq     <un_found
        do      b1,un_found
        move    y:(r5)-,r2
        jsr     <nearer
        nop
un_found
        nop
        move    x:(r0),a

; a surface at place a out of the stack: the last one takes it.  Keeps r0
take    move    x:<depth,b
        cmp     a,b     #stack,r1
        jeq     <tk_last
        move    b1,n1
        move    #stack,r6
        move    a1,n6
        move    y:(r1+n1),r2
        nop
        move    r2,y:(r6+n6)
        move    a1,x:(r2)
        clr     a       x:<c_1,x0
        jmp     <tk_out
tk_last move    x:<above,a
        tst     a       x:<c_1,x0
        jeq     <tk_out
        sub     x0,a
tk_out  sub     x0,b    a1,x:<above
        move    b1,x:<depth
        rts
un_none move    x:<c_space,r0
        rts

; the surface r2 into the stack.
put     move    x:<depth,a
        move    x:<c_1,x0
        add     x0,a    #stack,r1
        move    a1,x:<depth
        move    a1,n1
        move    a1,x:(r2)
        move    r2,y:(r1+n1)
        rts

; DOS: 0x64720; record: flight.md#order
; Which of the surfaces r0 and r2 is nearer: r0.  Keeps r3, r4, r5 and r7.
nearer  move    x:<c_space,x0
        move    r0,a
        cmp     x0,a    r2,b
        jgt     <nr_single
        cmp     x0,b    #SF_OBJECT,n0
        jgt     <nr_other_single
        move    #SF_OBJECT,n2           ; two meshes
        move    r2,x1
        move    x:(r0+n0),y0
        move    x:(r2+n2),b
        cmp     y0,b    r0,r1
        jeq     <nr_one_object
        move    #SF_BOX,n1
        move    r2,r6
        move    #SF_BOX,n6
        move    (r1)+n1
        move    (r6)+n6
        do      #3,nr_axes              ; apart along an axis, and the eye beside one
        move    l:(r1)+,x
        move    l:(r6)+,ab
        cmp     x1,b
        jgt     <nr_not_before
        jset    #23,x1,nr_first
        tst     b
        jpl     <nr_second
nr_not_before
        cmp     x0,a
        jlt     <nr_axis
        jclr    #23,x0,nr_first
        tst     a
        jpl     <nr_axis
nr_second
        enddo
        jmp     <nr_is_second
nr_first
        enddo
        rts
nr_axis nop
        nop
nr_axes
        jmp     <ask
nr_is_second
        move    r2,r0
        rts
nr_one_object                           ; the one that was drawn first
        cmp     x1,a
        jge     <nr_is_second
        rts
nr_single
        cmp     x0,b    r0,r1
        jgt     <nr_two_singles
        move    r2,r0
        jsr     <mesh_or_single         ; r0 = the mesh, r1 = the other one
        rts
nr_other_single
        move    r2,r1
        jsr     <mesh_or_single
        rts
nr_two_singles                          ; the one that was drawn last
        move    r2,x1
        cmp     x1,a
        jlt     <nr_is_second
        rts

mesh_or_single
        move    #SF_END,n1
        move    #SF_OBJECT,n0
        move    x:(r1+n1),a
        tst     a       y:(r1+n1),x1    ; behind every mesh
        jne     <ms_mesh
        move    #SF_OBJECT,n1
        move    x:(r0+n0),x0
        move    x:(r1+n1),b
        cmp     x0,b    r0,a
        jne     <ms_apart
        cmp     x1,a                    ; of the same object: after which mesh it was drawn
        jge     <ms_single
ms_mesh rts
ms_apart
        move    #SF_BOX,n1
        move    r1,r6
        move    #SF_BOX,n6
        move    r0,r2
        move    #SF_BOX,n2
        move    (r6)+n6
        move    (r2)+n2
        do      #3,ms_axes
        move    x:(r6)+,b
        move    l:(r2)+,x               ; x1 = least, x0 = most
        cmp     x1,b
        jgt     <ms_not_before
        jclr    #23,x1,ms_single_done
ms_mesh_done
        enddo
        rts
ms_not_before
        cmp     x0,b
        jlt     <ms_axis
        jclr    #23,x0,ms_mesh_done
ms_single_done
        enddo
        jmp     <ms_single
ms_axis nop
        nop
ms_axes
ms_single
        move    r1,r0
        rts

; DOS: 0x1BBF4 is the host's: record: flight.md#order
; The boxes of r0 and r2 meet: the object, the component and the open face of
; both; the answer is 0 for r0.
ask     SEND    #>ASK
        jsr     <tell
        move    r0,r6
        move    r2,r0
        jsr     <tell
        move    r6,r0
        jsr     <get
        tst     a
        jne     <nr_is_second
        rts
tell    move    #SF_OBJECT,n0
        nop
        move    x:(r0+n0),x0
        SEND    x0
        move    y:(r0+n0),b
        move    #SF_PART,n0
        move    #>SLOT_FACES-SLOTS,x0
        add     x0,b    x:(r0+n0),x0
        SEND    x0
        move    b1,r1
        nop
        move    x:(r1),x0
        SEND    x0
        rts

; ------------------------------------------------------------ marks in the scan

; DOS: 0x633E6; record: flight.md#marks
; The border of something painted on a face: it opens or closes there, and the
; face has the colour of the last of the open ones.  r1 = its record.
ev_mark move    b1,r1
        move    #R_SECOND,n7
        move    #1,n1
        move    x:(r7+n7),r2
        nop
        move    y:(r2),a
        tst     a       x:<marks_open,b
        jne     <mk_ends
        move    x:<c_1,x1
        add     x1,b    x1,y:(r2)
        move    b1,x:<marks_open
        move    r2,a
        move    y:(r1+n1),x0
        cmp     x0,a
        jle     <ev_next                ; it is under another one
        jmp     <mk_show
mk_ends move    x:<c_1,x1
        sub     x1,b    x:<c_0,x0
        move    x0,y:(r2)
        move    b1,x:<marks_open
        move    r2,a
        move    y:(r1+n1),x0
        cmp     x0,a
        jne     <ev_next
mk_under
        move    (r2)-
        nop
        move    y:(r2),a
        tst     a
        jeq     <mk_under
mk_show move    r2,x:<mark_top
        move    x:(r1),r3
        move    x:<current,x0
        move    r3,a
        cmp     x0,a    #SF_OBJECT,n3
        jne     <mk_painted
        move    y:(r1),x0
        move    y:(r3+n3),a
        cmp     x0,a
        jne     <mk_painted
        jsr     <paint
mk_painted
        move    x:<mark_top,r2
        move    y:(r1),r0
        move    #1,n1
        move    x:(r2),x0
        move    r2,y:(r1+n1)
        move    x0,y:(r0)
        jmp     <ev_next

; DOS: 0x631D5; record: flight.md#marks
; What is painted there and goes on: the face gets its colour back.
close_marks
        clr     a       #MARKS,r1
        move    a1,x:<marks_open
        move    #1,n1
cm_one  move    y:<mark_free,x0
        move    r1,a
        cmp     x0,a    r1,r0
        jge     <cm_all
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
cm_all  move    x:<current,b
        jmp     <sl_marked

; ================================================================== a picture

; the host sends where the picture's middle line is: H / 2 + [EC170]
frame   jsr     <get
        move    a1,x:<view_cy
        jsr     <get
        move    a1,y:record_end
        clr     a       #ROWS,r0
        rep     #VIEW_H
        move    a,x:(r0)+
        move    #>SURFACES,x0
        move    x0,x:<surface_now
        move    #>SINGLES,x0
        move    x0,y:<single_now
        move    #>SLOTS,x0
        move    x0,x:<slot_now
        move    #>RECORDS,x0
        move    x0,x:<record_free
        move    #>MARKS,x0
        move    x0,y:<mark_free
        move    #>LISTS,x0
        move    x0,y:<list_free
        move    #>CLIPS,x0
        move    x0,y:<clip_free
        move    a1,y:<th_a
        move    a1,y:<th_b
        move    a1,x:<tr_step
        move    a1,x:<lamps_n
        move    #8,m5
        jmp     <main

; What the 68030 knows of an object: its axes in the view, 1.15 * 256, the light in
; the model, the same, its place in the view; then its axes in the world * 4, its
; place from the camera / 32 * 256, its number and its radius.
new_object
        jsr     <axes
        move    #world,r0
        do      #9,no_world
        jsr     <get
        move    a1,y:(r0)+
        nop
no_world
        move    #world_at,r0
        do      #3,no_at
        jsr     <get
        move    a1,x:(r0)+
        nop
no_at   jsr     <get
        move    a1,x:<object
        jsr     <get
        move    a1,x:<radius
        clr     a
        move    a1,x:<lamps_n
        jmp     <main

; A part that has turned: the first fifteen words of an object.
new_part
        jsr     <axes
        jmp     <main

axes    move    #mat8,r4
        move    #mat7,r5
        do      #9,ax_turn
        jsr     <get
        move    a1,y:(r4)+
        asr     a
        move    a1,y:(r5)+
ax_turn
        move    #lamp,r0
        move    #3,n0
        do      #3,ax_lamp
        jsr     <get
        move    a1,x:(r0)
        move    a1,y:(r0)
        neg     a
        move    a1,x:(r0+n0)
        move    a1,y:(r0+n0)
        move    (r0)+
ax_lamp
        move    #place,r0
        do      #3,ax_place
        jsr     <get
        move    a1,x:(r0)+
        nop
ax_place
        rts

; The explosions near an object: how many; x, y, z in the model, how strong.
explosions
        jsr     <get
        move    a1,x:<lamps_n
        tst     a       #lamps,r0
        jeq     <main
        asl     a
        asl     a
        do      a1,ex_words
        jsr     <get
        move    a1,y:(r0)+
        nop
ex_words
        jmp     <main

; DOS: 0x1D4F0, 0x1D61B; record: flight.md#mesh
; The host sends where the mesh is, its component and its S_ bits.
mesh    jsr     <get
        move    a1,x:<mesh_now
        move    a1,r3
        jsr     <get
        move    a1,x:part
        jsr     <get
        move    a1,x:<state
        move    x:<surface_now,a
        move    #>SURFACES_END,x0
        cmp     x0,a    #M_SIDES,n3
        jge     <main                   ; no room: the original has room for 126
        move    x:(r3+n3),b
        move    x:<slot_now,x0
        add     x0,b    #>SLOTS_END,x0
        cmp     x0,b    #M_BOX,n3
        jgt     <main

; DOS: 0x5A2A8, 0x5A458, 0x5A608, 0x5A7F4; record: flight.md#box
        move    #bounds,r0
        move    #place,r1
        move    #mat7,r5
        lua     (r3)+n3,r2
        do      #3,mb_view
        move    x:(r1),a
        move    x:(r1)+,b
        jsr     <reach
        move    a1,x:(r0)+
        move    b1,x:(r0)+
mb_view
        move    x:bounds+4,a           ; the nearest of it / 4
        asr     a
        asr     a       x:<radius,x0
        move    a1,a
        tst     a
        jpl     <mb_before
        bset    #S_CROSSES,x:<state
        jmp     <mb_near
mb_before
        cmp     x0,a
        jge     <mb_far
mb_near bset    #S_NEAR,x:<state
mb_far  move    x:bounds+5,x1          ; the farthest
        jset    #23,x1,main
        move    #bounds,r0
        do      #2,mb_sides
        move    x:(r0)+,a
        move    x:(r0)+,b
        tst     b
        jpl     <mb_not_left
        neg     b
        cmp     x1,b
        jlt     <mb_side
        jmp     <mb_out
mb_not_left
        cmp     x1,a
        jlt     <mb_side
mb_out  enddo
        jmp     <main
mb_side nop
        nop
mb_sides
        move    x:<surface_now,r1       ; its box in the world
        move    #world,r5
        move    #SF_BOX,n1
        move    #world_at,r0
        move    (r1)+n1
        do      #3,mb_world
        move    l:<c_round,a
        clr     b
        jsr     <reach
        move    l:<c_round,x
        sub     x,b     x:<c_80,y0
        move    a1,x0
        mpy     x0,y0,a b1,x1
        move    a0,a
        mpy     x1,y0,b x:(r0)+,x0
        move    b0,b
        add     x0,a
        add     x0,b    a1,x:(r1)
        move    b1,y:(r1)+
mb_world
        jsr     <vertices
        move    x:<mesh_now,r3
        clr     a       #EDGES,r0
        move    #E_SIZE,n0
        move    a1,x:<seen_any
        move    (r3)+
        rep     x:(r3)+
        move    a,x:(r0)+n0
        move    #mat8,r5
        move    y:(r3),r2
        do      x:(r3)+,mf_faces
        move    r2,x:<face_now
        jsr     <front
        jpl     <mf_front
        move    x:<c_0,x0
        move    x0,x:<facing
        move    #>lamp+3,x1
        jclr    #B_BACK,y:(r2)+,mf_unseen
        jmp     <mf_sides
mf_front
        move    x:<c_1,x0
        move    #>lamp,x1
        move    x0,x:<facing
        move    (r2)+
mf_sides
        move    x1,x:<lamp_now
        move    y:(r2)+,r6              ; its corners
        move    #>2,x0
        move    y:(r2),a
        cmp     x0,a
        jne     <mf_polygon
        jsr     <segment
        jeq     <mf_unseen
        jmp     <mf_seen
mf_polygon
        jsr     <in_sight
        jne     <mf_seen
        jclr    #S_CROSSES,x:<state,mf_unseen
        move    x:<face_now,r2          ; 0x5B578: or one of its corners is behind the eye
        move    #F_LIST,n2
        move    #V_PLACE,n0
        move    y:(r2+n2),r6
        move    #F_COUNT,n2
        clr     b
        do      y:(r2+n2),mf_corners
        move    x:(r6)+,r0
        move    x:<c_unknown,x0
        move    x:(r0+n0),a
        cmp     x0,a    x:<c_1,x1
        teq     x1,b
mf_corners
        tst     b
        jeq     <mf_unseen
mf_seen bset    #2,x:<facing
        bset    #0,x:<seen_any
mf_unseen
        move    x:<face_now,r2
        move    #F_FACING,n2
        move    x:<facing,x0
        move    x0,x:(r2+n2)
        move    #F_SIZE,n2
        nop
        move    (r2)+n2
        nop
mf_faces
        jclr    #0,x:<seen_any,main
        move    x:<mesh_now,r3
        move    #M_TREE,n3
        move    x:<surface_now,r1
        move    (r3)+n3
        clr     a       #SF_OBJECT,n1
        move    a1,x:(r1)
        move    a1,y:(r1)
        move    x:<object,x0
        move    x0,x:(r1+n1)
        move    #SF_PART,n1
        move    x:part,x0
        move    x0,x:(r1+n1)

; DOS: 0x1E388; record: flight.md#faces
; The faces along the mesh's tree, the nearest first; or as they come.
        move    #TREE,r7
        nop
        move    a1,y:(r7)+
        move    x:(r3),a
        tst     a
        jeq     <in_order
bt_down tst     a       a1,r2
        jeq     <bt_up
        move    a1,y:(r7)+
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
bt_up   move    y:-(r7),a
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
in_order
        move    (r3)-
        nop
        move    y:(r3),r2
        do      x:(r3),bt_done
        move    r2,x:<face_now
        move    #F_FACING,n2
        nop
        jclr    #2,x:(r2+n2),io_drawn
        jsr     <face
io_drawn
        move    x:<face_now,r2
        move    #F_SIZE,n2
        nop
        move    (r2)+n2
        nop
bt_done move    x:<surface_now,r1
        move    #SF_END,n1
        move    x:<slot_now,x0
        move    x0,x:(r1+n1)
        move    #SF_SIZE,n1
        nop
        move    (r1)+n1
        move    r1,x:<surface_now
        jmp     <main

; a, b + the least and the most of the box r2 along the axis r5: three products.
; Keeps r0, r1 and r2.
reach   move    r2,r6
        do      #3,rc_sum
        move    l:(r6)+,x
        move    y:(r5)+,y0
        jset    #23,y0,rc_turned
        mac     x1,y0,a
        mac     x0,y0,b
        jmp     <rc_next
rc_turned
        mac     x0,y0,a
        mac     x1,y0,b
rc_next nop
        nop
rc_sum
        rts

; DOS: 0x1E0F9; record: flight.md#faces
; The face face_now, r2: its colour, then its edges, then what is painted on it.
face    move    x:<slot_now,r0
        move    x:<c_least,x0
        move    #>SLOT_FACES-SLOTS,b
        move    x0,x:(r0)
        move    r0,x0
        add     x0,b    #>lamp,a
        move    #>3,x0
        jset    #0,x:(r2+n2),fc_front
        add     x0,a
fc_front
        move    b1,r1
        move    a1,x:<lamp_now
        move    #F_FLAGS,n2
        move    x:<c_15,y0
        move    y:(r2+n2),x0
        mpy     x0,y0,a
        move    a1,x:(r1)               ; which one it is in the file
        jsr     <light
        move    x:<slot_now,r0
        move    x:<surface_now,x0
        move    a1,y:(r0)
        move    x0,x:<tr_surface
        move    r0,x:<tr_first
        clr     a       x:<face_now,r2
        move    a1,x:<tr_second
        move    a1,y:<th_take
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
        jset    #S_PLAIN,x:<state,fc_plain
        jsr     <markings
fc_plain
        move    x:<slot_now,r0
        nop
        move    (r0)+
        move    r0,x:<slot_now
        rts

; DOS: 0x5ACC4, 0x5AD60; record: flight.md#projection
; r1 = a vertex before the eye: its place in the picture.  Keeps all r.
project move    (r1)+
        move    #V_PLACE,n1
        move    x:(r1)-,x1
        move    x:<c_100,y0
        move    x:<c_80,x0
        tfr     x1,b    x:(r1),a
        cmp     x0,b
        jlt     <pj_near
        abs     a
        move    a1,x0
        move    l:<c_half2,a
        mac     x0,y0,a x:(r1),b
        andi    #$fe,ccr
        rep     #24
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
        move    l:<c_half2,a
        mac     x0,y0,a y:(r1),b
        andi    #$fe,ccr
        rep     #24
        div     x1,a
pj_down move    a0,x0
        move    #>ASPECT,y0
        move    l:<c_round,a
        mac     x0,y0,a
        move    a1,a
        tst     b       x:<view_cy,x0
        jpl     <pj_below
        neg     a
pj_below
        add     x0,a
        move    a1,y:(r1+n1)
        rts
pj_near jsr     <pj_part                ; close to the eye's plane: it may be too far off
        move    x:(r1),b
        tst     b       a0,a
        jpl     <pj_near_right
        neg     a
pj_near_right
        move    #>VIEW_CX,x0
        add     x0,a
        move    a1,x:(r1+n1)
        move    y:(r1),a
        jsr     <pj_part
        move    y:(r1),b
        jmp     <pj_down
pj_part abs     a       x:<c_100,y0
        move    a1,x0
        move    #>$000400,y1            ; * 2^-13
        mpy     x0,y1,b
        asr     b
        move    b1,b
        cmp     x1,b
        jge     <pj_farthest
        move    l:<c_half2,a
        mac     x0,y0,a
        andi    #$fe,ccr
        rep     #24
        div     x1,a
        rts
pj_farthest
        clr     a       #>FARTHEST,x0
        move    x0,a0
        rts

; DOS: 0x5B090; record: flight.md#near-clip
; Where the edge from r0, behind the eye, to r1, before it, meets the eye's plane:
; r3 = its place.  Keeps r0 to r2 and r4 to r6.  When this is the first to ask for a
; vertex's light, the normal's words are taken without their signs.
clip    jsr     <cut
        move    r4,y:<clip_b
        move    x:<face_now,r4
        move    #F_FLAGS,n4
        clr     a
        jclr    #B_SMOOTH,y:(r4+n4),cp_dark
        move    r0,y:<clip_f
        jsr     <cp_shade
        move    r1,r0
        jsr     <cp_shade
        move    y:<clip_f,r0
        move    #V_ZS,n0
        move    #V_ZS,n1
        move    y:<clip_t,a             ; how far, in half its bits and with the sign of all
        asl     a
        move    a1,a
        asr     a       x:<c_high,x0
        and     x0,a    y:(r0+n0),y0
        move    y:(r1+n1),b
        sub     y0,b    a1,x1
        move    b1,x0
        mpy     x0,x1,a x:<c_high,x0
        and     x0,a
        add     y0,a
cp_dark move    y:<clip_free,r3
        move    #V_PLACE,n3
        move    r3,b
        move    #>CLIPS_END-V_SIZE,x0
        cmp     x0,b    y:<clip_b,r4
        jge     <cp_full                ; the last one again: the original has room for all
        move    (r3)+
        nop
        move    a1,y:(r3)-
        move    (r3)+n3
        jsr     <at_plane
        move    (r3)+
        move    (r3)+
        move    r3,y:<clip_free
        move    (r3)-
        move    (r3)-
        rts
cp_full move    (r3)+
        nop
        move    a1,y:(r3)+
        jmp     <at_plane

; the light of vertex r0, if it has none
cp_shade
        move    #V_ZS,n0
        move    x:<c_high,x0
        move    y:(r0+n0),a
        cmp     x0,a    #V_NORMAL,n0
        jne     <cp_shaded
        move    x:<lamp_now,r3
        move    r4,y:<cl_at
        move    x:(r0+n0),r4
        clr     a
        clr     b
        do      #3,cp_sum
        move    x:(r3)+,x0      y:(r4)+,y0
        mac     x0,y0,a
        jclr    #23,y0,cp_positive
        add     x0,b
        add     x0,b
cp_positive
        nop
        nop
cp_sum
        add     b,a                     ; 32 bits: bit 48 is the sign
        jset    #0,a2,cp_minus
        move    #0,a2
        jmp     <cp_wrapped
cp_minus
        move    #-1,a2
cp_wrapped
        tst     a       x:<c_high,y0
        jses    <held
        and     y0,a    y:<cl_at,r4
        move    a1,a
        tst     a       #V_ZS,n0
        jpl     <cp_bright
        jset    #B_SIGNED,y:(r4+n4),cp_bright
        clr     a
cp_bright
        move    a1,y:(r0+n0)
cp_shaded
        rts

; How much of the way from r0 to r1: clip_t = 1.0 is 2^23.
cut     move    #V_ZS,n0
        move    #V_ZS,n1
        move    #>$010000,x0
        move    x:(r0+n0),a
        move    x:(r1+n1),b
        sub     a,b
        neg     a
ct_large
        cmp     x0,a
        jlt     <ct_small
        asr     a
        asr     b
        jmp     <ct_large
ct_small
        move    a1,a
        move    b1,x1
        move    #>$008000,y1
        move    x0,y0
        cmp     y1,a    a1,x0
        jge     <ct_minus               ; the original divides with a sign
        jsr     <quotient
        move    a0,a
        jmp     <ct_way
ct_minus
        tfr     y0,b
        sub     a,b
        move    b1,x0
        jsr     <quotient
        move    a0,a
        neg     a
ct_way  move    a1,x0
        move    #>$000040,y0
        mpy     x0,y0,a #>$7fff80,x0
        move    a0,a
        and     x0,a
        move    a1,y:<clip_t
        rts

; DOS: 0x5B090; record: flight.md#near-clip
; The point there: clip_t of the way from r0 to r1, its place goes to r3.  Keeps
; all r.
at_plane
        move    x:(r0),x0
        move    x:(r1),b
        jsr     <between
        jsr     <spread
        move    #>VIEW_CX,x0
        add     x0,a
        move    a1,x:(r3)
        move    y:(r0),x0
        move    y:(r1),b
        jsr     <between
        abs     a       a,b
        move    a1,x0
        move    #>ASPECT,y0
        move    l:<c_round,a
        mac     x0,y0,a
        move    a1,a
        tst     b
        jpl     <ap_below
        neg     a
ap_below
        jsr     <spread
        move    x:<view_cy,x0
        add     x0,a
        move    a1,y:(r3)
        rts
between sub     x0,b    y:<clip_t,y1    ; x0 to b
        move    b1,x1
        abs     b       #>$7fff80,a
        cmp     y1,a    b1,y0
        jeq     <bw_whole
        move    l:<c_round,a
        mac     y0,y1,a
        move    a1,b
bw_whole
        jclr    #23,x1,bw_more
        neg     b
bw_more tfr     x0,a
        add     b,a
        rts
spread  move    #>$003fff,x0            ; a * 256, held to 22 bits
        cmpm    x0,a    a1,x1
        jge     <sp_far
        move    x:<c_80,y0
        mpy     x1,y0,a
        move    a0,a
        rts
sp_far  tst     a       #>FARTHEST-VIEW_CX,a
        jpl     <sp_held
        neg     a
sp_held rts

; ---------------------------------------------------------------- the edges of a face

; The place of vertex r0, or, if that is behind the eye, where the edge to vertex r1
; comes out: r3.  Z: both are behind it.  Keeps r0 to r2 and r4 to r7.
end_of  move    #V_PLACE,n0
        move    x:<c_unknown,x0
        move    x:(r0+n0),a
        cmp     x0,a    #V_ZS,n0
        jne     <eo_known
        move    #V_ZS,n1
        move    x:(r0+n0),a
        tst     a       x:(r1+n1),b
        jmi     <eo_behind
        move    r1,r3
        move    r0,r1
        jsr     <project
        move    r3,r1
eo_known
        move    r0,r3
        move    x:<c_1,a
        move    (r3)+
        tst     a       (r3)+
        rts
eo_behind
        tst     b
        jmi     <eo_none
        jsr     <clip
        move    x:<c_1,a
        tst     a
        rts
eo_none clr     a
        rts

; DOS: 0x5B41C; record: flight.md#edges
; r6 = the corners of a line: its two ends; Z: both are behind the eye.
segment move    x:(r6),r0
        move    y:(r6)+,r4
        move    x:(r6),r1
        move    #E_ENDS,n4
        jsr     <end_of
        jeq     <eo_none
        move    r3,x:(r4+n4)
        move    r0,r3
        move    r1,r0
        move    r3,r1
        jsr     <end_of
        move    #E_ENDS,n4
        nop
        move    r3,y:(r4+n4)
        rts

; DOS: 0x5B658; record: flight.md#edges
; r6 = a face's corners, a of them: whether it can show in the window; its new
; edges are looked at.
in_sight
        neg     a
        move    a1,x:<beyond            ; until all are above or below, or on the right
        move    a1,x:<left_of           ; until all are on the left
        neg     a
        clr     b       #E_ENDS,n4
        move    b1,x:<in_it
        do      a1,is_corners
        move    x:(r6),r0
        move    y:(r6)+,r4
        move    x:(r6),r1               ; the next one
        move    x:(r4),a
        tst     a       x:<c_unknown,x0
        jne     <is_again
        jset    #S_CROSSES,x:<state,is_crossing
        move    (r0)+
        move    (r0)+
        move    (r1)+
        move    (r1)+
        move    x:(r0),a
        cmp     x0,a    x:(r1),b
        jne     <is_first
        move    r1,r3
        move    (r0)-
        move    (r0)-
        move    r0,r1
        jsr     <project
        move    (r0)+
        move    (r0)+
        move    r3,r1
        move    x:<c_unknown,x0
        move    x:(r3),b
is_first
        cmp     x0,b
        jne     <is_measured
        move    (r1)-
        move    (r1)-
        jsr     <project
        move    (r1)+
        move    (r1)+
is_measured
        move    r0,x:(r4+n4)
        move    r1,y:(r4+n4)
        move    (r4)+
        move    x:(r0),x1
        move    x:(r1),b
        sub     x1,b    #>1,y0
        jpl     <is_right
        neg     b       #>-1,y0
is_right
        move    y0,x:(r4)
        move    b1,y:(r4)+
        move    y:(r0),x0
        move    y:(r1),a
        sub     x0,a    #>1,y0
        jpl     <is_down
        neg     a       #>-1,y0
is_down move    y0,x:(r4)
        move    a1,y:(r4)-
        tst     a       (r4)-
        jeq     <is_over                ; level
        move    y:(r1),a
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
is_high move    x:(r1),a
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
is_crossing                             ; one of its ends may be behind the eye
        jsr     <end_of
        jeq     <is_behind
        move    r3,y:<cl_n
        move    r0,r3
        move    r1,r0
        move    r3,r1
        jsr     <end_of
        move    r3,r1
        move    #E_ENDS,n4
        move    y:<cl_n,r0
        jmp     <is_measured
is_behind
        move    x:<c_80,x0
        move    x0,x:(r4)
        bset    #0,x:<in_it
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
        clr     a
        rts
is_next nop
        nop
is_corners
        move    x:<in_it,a
        tst     a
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
        move    #COLOURS,r1
        move    y:(r2),r0               ; its place in TABLE
        nop
        move    x:(r0),n1
        nop
        move    x:(r1+n1),a
        rts
lt_flat move    x:<face_now,r0
        move    x:<lamp_now,r4
        jsr     <dotted
        jpl     <lt_bright
        clr     a
lt_bright
        move    a1,x0
        move    #>$000010,y0
        mpy     x0,y0,a (r2)-
        move    a1,x:<level
        move    y:(r2),r0
        nop
        move    x:(r0),x0
        jsr     <raw
; a byte, a: the colour that it is
colour  move    a1,n1
        move    #COLOURS,r1
        nop
        move    x:(r1+n1),a
        rts

; the byte of colour x0 in this light, in a1
raw     mpy     x0,y0,a #>RAW+15,x1     ; * 32
        asr     a       x:<level,x0
        move    a0,a
        add     x1,a
        sub     x0,a
        move    a1,r1
        nop
        move    x:(r1),a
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
        move    x:<lamps_n,a
        tst     a
        jne     <explode
sh_known
        rts

; DOS: 0x1E961; record: flight.md#light, #lights
; The explosions' light for the vertex whose V_ZS is r1.  Keeps r1, r2 and r6.
explode move    #lamps,r5
        move    #V_NORMAL-V_ZS,n1
        move    #-1,m5
        move    x:(r1+n1),r4
        move    r4,y:<lt_v
        do      a1,ex_all
        move    y:<lt_v,r4
        move    #lt_x,r0
        do      #3,ex_sides
        move    x:(r4)+,a
        jclr    #S_FAR,x:<state,ex_as_is
        asr     a
        asr     a
        move    a1,a
ex_as_is
        move    y:(r5)+,x0
        sub     x0,a
        move    a1,x:(r0)+
ex_sides
        move    y:(r5)+,x0              ; how strong
        move    x0,y:<cl_k
        jsr     <ex_length
        move    y:<cl_k,x0
        move    #>$000040,y0
        mpy     x0,y0,b
        move    b0,x0                   ; * 128
        tfr     x0,b
        cmp     a,b     a1,y:<lt_d
        jlt     <ex_next                ; too far off
        tst     a
        jeq     <ex_most
        move    a1,x1
        move    #lt_x,r0
        move    y:<lt_v,r4
        move    #>$008000,y0
        clr     b
        do      #3,ex_way
        move    x:(r0),a
        abs     a
        move    a1,x0
        jsr     <quotient               ; its way in 1.15
        move    a0,x0
        move    #>$000040,y1
        mpy     x0,y1,a x:(r0)+,x0
        move    a0,a
        jclr    #23,x0,ex_ahead
        neg     a
ex_ahead
        move    a1,x0
        move    y:(r4)+,y1
        mac     x0,y1,b
ex_way
        asl     b       #>$008000,x1
        tfr     b,a     x:<c_high,y0
        tst     a
        jses    <held
        and     y0,a    x:<c_15,y1
        move    a1,x0
        mpy     x0,y1,a                 ; / 256
        move    a1,a
        add     x1,a    y:<lt_d,x0
        jle     <ex_next                ; it is turned away
        mpy     x0,x0,b a1,y:<lt_w
        rep     #15                     ; the square / 4096 as the original has it, in 32 bits
        asl     b
        move    b1,b
        rep     #4
        asr     b
        move    x:<c_1,x0
        move    b1,b
        add     x0,b    y:<lt_w,x0
        move    b1,y1
        abs     b       y:<cl_k,y0
        move    b1,x1
        mpy     x0,y0,a
        cmp     x1,a
        jge     <ex_great
        jsr     <quotient
        move    a0,a
        jclr    #23,y1,ex_adds
        neg     a
ex_adds move    y:(r1),x0
        move    x:<c_15,y0
        mpy     x0,y0,b #>$007fff,x0
        move    b1,x1
        add     x1,a
        cmp     x0,a    a1,x1
        jgt     <ex_most
        move    x:<c_80,y0
        mpy     x1,y0,a
        move    a0,y:(r1)
        jmp     <ex_next
ex_great
        jset    #23,y1,ex_next
ex_most enddo
        move    #>$7fff00,x0
        move    x0,y:(r1)
        jmp     <ex_all
ex_next nop
        nop
ex_all  move    #mat8,r5
        move    #8,m5
        rts

; DOS: 0x15AF0; record: flight.md#arithmetic
; The length of lt_x, about: the greatest side and a quarter of each of the others.
; If two of them are the greatest, it is the third side that counts whole.
ex_length
        move    #lt_x,r3
        nop
        move    x:(r3)+,a
        abs     a       x:(r3)+,b
        abs     b       a1,x1
        move    x:(r3),a
        abs     a       b1,y1
        move    a1,x0                   ; x1, y1, x0 = x, y, z
        cmp     x1,b
        jeq     <el_z
        jgt     <el_y
        tfr     x1,b
        cmp     x0,b
        jgt     <el_rest
        jmp     <el_z
el_y    cmp     x0,b
        jle     <el_z
        move    x1,y1
        jmp     <el_rest
el_z    tfr     x0,b    x1,x0
el_rest tfr     x0,a
        asr     a
        asr     a
        move    a1,a
        add     a,b     y1,a
        asr     a
        asr     a
        move    a1,a
        add     b,a
        rts

; ---------------------------------------------------------------------- edges

; DOS: 0x59278; record: flight.md#edges
; r2 = face: those of its edges that are not there yet.
polygon clr     a       #F_LIST,n2
        move    a1,x:<missing
        move    y:(r2+n2),r6
        move    #F_COUNT,n2
        nop
        do      y:(r2+n2),pg_corners
        move    x:(r6),r0
        move    y:(r6)+,r2
        move    x:(r6),r1
        jclr    #S_CROSSES,x:<state,pg_before
        move    #V_PLACE,n0
        move    x:<c_unknown,x0
        move    x:(r0+n0),a
        cmp     x0,a    x:<missing,b
        jne     <pg_before
        move    x:<c_1,x0
        add     x0,b
        move    b1,x:<missing
pg_before
        jset    #2,x:(r2),pg_gap        ; above or below the window, or level
        jset    #7,x:(r2),pg_gap
        jset    #5,x:(r2),pg_shared
        bset    #5,x:(r2)
        move    (r0)+                   ; the light at both ends
        move    (r1)+
        move    #E_ENDS,n2
        move    y:(r0)+,x0
        move    y:(r1)+,x1
        move    r0,y0
        move    y:(r2+n2),a
        cmp     y0,a    a1,r1
        jne     <pg_same_way
        move    x0,y0                   ; it goes the other way
        move    x1,x0
        move    y0,x1
pg_same_way
        move    x0,x:<tr_a
        move    x1,x:<tr_b
        move    x:(r2+n2),r0
        jsr     <measured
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
        jmp     <pg_next
pg_gap  jset    #5,x:(r2),pg_next
        move    r2,a
        move    #>EDGES,x0
        sub     x0,a
        move    a1,x:<gap
pg_next nop
        nop
pg_corners
        move    x:<missing,a
        tst     a       x:<face_now,r2
        jne     <close
        rts

; what the edge r2 measures
measured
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
        rts

; DOS: 0x59698; record: flight.md#near-clip
; The edge along the eye's plane that closes the polygon r2, cut there; missing =
; how many of its corners are behind it.
close   move    #F_COUNT,n2
        move    a1,x0
        move    y:(r2+n2),b
        cmp     x0,b    #F_LIST,n2
        jeq     <co_none
        move    #V_PLACE,n0
        move    y:(r2+n2),r6
        move    x:<c_unknown,y1
        move    x:(r6)+,r0
        nop
        move    x:(r0+n0),a
        cmp     y1,a
        jeq     <co_behind
        jsr     <co_to_behind
        move    r1,y:<clip_b
        jsr     <co_to_front
        jmp     <co_both
co_behind
        jsr     <co_to_front
        move    r1,y:<clip_b
        jsr     <co_to_behind
co_both move    y:<clip_b,r0            ; from r0 to r1
        nop
        move    (r0)-
        move    (r1)-
        move    y:(r0)+,x0
        move    y:(r1)+,x1
        move    x0,x:<tr_a
        move    x1,x:<tr_b
        jsr     <apart
        jeq     <co_none
        move    x:<gap,a
        tst     a
        jne     <co_gap

; DOS: 0x59A78; record: flight.md#near-clip: an edge that nothing shows
        move    x:<mesh_now,r3
        move    #EDGES,r2
        move    (r3)+
        move    #E_SIZE,n2
        do      x:(r3),fe_edges
        jset    #1,x:(r2),fe_used
        jset    #3,x:(r2),fe_used
        jset    #5,x:(r2),fe_used
        enddo
        jmp     <co_edge
fe_used move    (r2)+n2
        nop
        nop
fe_edges
        move    (r2)-n2
        jmp     <co_edge
co_gap  move    #>EDGES,x0
        add     x0,a
        move    a1,r2
co_edge jclr    #0,x:<smooth,co_even
        jsr     <light_step
co_even bset    #5,x:(r2)
        jsr     <trace
        move    a1,y:(r2)
        clr     a
        move    a1,x:<gap
co_none rts

; on to a corner that is behind the eye: r1 = where the edge there comes out
co_to_behind
        move    x:(r6)+,r0
        nop
        move    x:(r0+n0),a
        cmp     y1,a
        jne     <co_to_behind
        move    (r6)-
        move    (r6)-
        nop
        move    x:(r6),r0               ; the last one before it
        jmp     <co_end
; on to one that is before it
co_to_front
        move    x:(r6)+,r0
        nop
        move    x:(r0+n0),a
        cmp     y1,a
        jeq     <co_to_front
        move    (r6)-
        move    (r6)-
; the other end of the edge at r6 than vertex r0's.  Leaves r6 behind the corner
; that has been found.
co_end  move    y:(r6)+,r3
        move    #E_ENDS,n3
        move    (r0)+
        move    (r0)+
        move    r0,x0
        move    x:(r3+n3),a
        cmp     x0,a    a1,r1
        jne     <co_ended
        nop
        move    y:(r3+n3),r1
co_ended
        move    (r6)+
        rts

; What lies between the places r0 and r1; Z: nothing of it is in the window's lines.
apart   move    y:(r0),x0
        move    y:(r1),a
        tfr     x0,b    x:<c_h,x1
        sub     x0,a    #>1,y0
        jeq     <ap_none
        jpl     <ap_down
        neg     a       #>-1,y0
ap_down move    a1,x:<tr_high
        move    y0,x:<tr_down
        move    y:(r1),a
        tst     a
        jpl     <ap_not_above
        tst     b
        jpl     <ap_across
ap_none clr     a
        rts
ap_not_above
        cmp     x1,a
        jlt     <ap_across
        cmp     x1,b
        jge     <ap_none
ap_across
        move    x:(r0),x0
        move    x:(r1),a
        sub     x0,a    #>1,y0
        jpl     <ap_right
        neg     a       #>-1,y0
ap_right
        move    a1,x:<tr_wide
        move    y0,x:<tr_right
        move    x:<c_1,a
        tst     a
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
; From the place r0 to r1, tr_high lines high and tr_wide columns wide, tr_right =
; 1 to the right or -1, tr_a and tr_b = the light at both ends, tr_step its way
; from line to line.  Returns the edge for the scan, or 0 if no line of it is in
; the window.  Keeps r2, r5 to r7 and all of that.
trace   clr     b       #>$008000,x0
        move    b1,x:<tr_large
        move    b1,x:<tr_up
        jclr    #S_NEAR,x:<state,tc_usual
        move    x:(r0),a                ; near the eye places can be far off
        cmpm    x0,a    x:(r1),a
        jge     <tc_is_large
        cmpm    x0,a    x:<tr_wide,a
        jge     <tc_is_large
        cmp     x0,a    x:<tr_high,a
        jge     <tc_is_large
        cmp     x0,a
        jlt     <tc_usual
tc_is_large
        bset    #0,x:<tr_large
tc_usual
        move    x:<tr_high,a
        lsr     a       x:<tr_wide,x0
        cmp     x0,a    x:<tr_high,x1
        jgt     <tc_steep
        jeq     <tc_twice
        bclr    #0,x:<tr_steep          ; more across than down: columns a line
        jset    #0,x:<tr_large,tc_wide
        move    x:<c_100,y0
        jsr     <quotient
        move    a0,x:<tr_slope
        jmp     <tc_sloped
tc_wide jsr     <whole                  ; with 48 bits
        move    x:<tr_whole,x0
        move    x:<c_80,y0
        mpy     x0,y0,a x:<tr_part,x1
        move    x:<c_15,y0
        mpy     x1,y0,b x:<c_0,x1       ; / 256
        move    b1,x0
        add     x,a
        move    a10,l:<tr_s48
        jmp     <tc_sloped
tc_twice
        move    #>$000200,x0
        jmp     <tc_lines
tc_steep                                ; lines a column
        tfr     x0,a    x0,y1
        tst     a       #>$7fffff,x0
        jeq     <tc_lines
        jclr    #0,x:<tr_large,tc_some
        move    #>$000100,y0            ; / 2^15
        mpy     x1,y0,a
        move    a1,a
        cmp     y1,a
        jge     <tc_lines               ; so many that it is upright
tc_some move    x1,x0
        move    y1,x1
        move    x:<c_100,y0
        jsr     <quotient
        move    a0,x0
tc_lines
        bset    #0,x:<tr_steep
        move    x0,x:<tr_slope
tc_sloped
        move    y:(r0),a
        move    y:(r1),b
        move    x:<tr_right,x0
        move    x0,x:<tr_r
        move    x:(r0),x0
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
        move    x:(r1),x1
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
        sub     x0,b
        jeq     <tc_none
        jgt     <tc_falls
        move    b1,x1                   ; it leaves the window upwards: its last line is the first
        add     x1,a    b1,b
        neg     b       a1,x:<tr_top
        bset    #0,x:<tr_up
tc_falls
        move    b1,x:<tr_n
        jsr     <record
        jeq     <tc_none
        move    x:<tr_x,x0
        move    x:<c_80,y0
        mpy     x0,y0,a (r3)+
        jset    #0,x:<tr_steep,tc_columns
        jset    #0,x:<tr_large,tc_long
        move    a0,a                    ; x * 256
        move    x:<tr_slope,b
        lsr     b       b1,x1
        move    b1,x0                   ; half a line's columns
        jset    #23,x:<tr_r,tc_left
        add     x0,a
        jmp     <tc_half
tc_left sub     x0,a    x1,b
        neg     b
        move    b1,x1
tc_half jclr    #0,x:<tr_up,tc_down
        move    x:<tr_n,b               ; on its first line it is where it has come to
        move    x:<c_1,x0
        sub     x0,b
        move    b1,y1
        mpy     y1,x1,b
        asr     b
        move    b0,x0
        tfr     x1,b
        neg     b
        add     x0,a    b1,x1
tc_down move    x1,x:(r3)+
        move    a1,x:(r3)-
; the light of one that has begun half a line before its first point: r3 = R_STEP
tc_light
        move    x:<tr_step,a
        asr     a       x:<tr_l,b
        move    a1,x0
        jset    #0,x:<tr_up,tc_dim
        add     x0,b
        jmp     <tc_lit
tc_dim  sub     x0,b
tc_first
        move    x:<tr_n,a
        move    x:<c_1,x0
        sub     x0,a    x:<tr_step,x1
        move    a1,y1
        mpy     y1,x1,a
        asr     a
        move    a0,x0
        sub     x0,b
tc_lit  move    x:<tr_step,x0
        move    x0,y:(r3)+
        move    b1,y:(r3)-
        move    (r3)-
        move    r3,a
        tst     a
        rts

; steep: r3 = R_STEP, a = its first x * 256 in 48 bits
tc_columns
        jclr    #0,x:<tr_large,tc_near
        jsr     <hold_x
        jmp     <tc_first_column
tc_near move    a0,a
tc_first_column
        clr     b
        move    b1,x:(r3)+
        move    x:<tr_slope,b
        lsr     b       b1,y1
        jset    #0,x:<tr_up,tc_rises
        move    #>255,x0
        sub     x0,b    a1,x:(r3)+
        move    b1,x:(r3)
        tfr     y1,b
        jclr    #23,x:<tr_r,tc_to_right
        neg     b
tc_to_right
        move    b1,y:(r3)-
        move    x:<tr_l,b
        move    (r3)-
        jmp     <tc_lit
tc_rises                                ; how many columns it has gone, and what is left of the last one
        move    b1,x0
        move    x:<tr_n,x1
        move    x:<c_80,y0
        mpy     x1,y0,b a1,x:(r3)
        move    b0,b
        sub     x0,b    x:<c_1,y0
        jle     <tc_no_column
        sub     y0,b    y1,x1
        move    b1,x0
        jsr     <quotient
        move    a0,y0
        mpy     y0,x1,a
        asr     a       x:<c_1,x0
        move    a0,x1
        sub     x1,b    x:<c_100,y1
        add     x0,b
        tfr     y0,a    b1,x:<tr_far
        add     x0,a    x:(r3),b
        move    a1,x0
        mpy     x0,y1,a
        asr     a       x:<tr_slope,y1
        move    a0,x0
        jset    #23,x:<tr_r,tc_was_left
        add     x0,b
        jmp     <tc_first_x
tc_was_left
        sub     x0,b
tc_first_x
        move    b,x:(r3)+               ; held, if it is far out
        move    x:<tr_far,b
        jmp     <tc_first_lines
tc_no_column
        add     y1,b    (r3)+
tc_first_lines
        move    b1,x:(r3)
        tfr     y1,b
        jset    #23,x:<tr_r,tc_back
        neg     b
tc_back move    b1,y:(r3)-
        move    x:<tr_l,b
        move    (r3)-
        jmp     <tc_first

; more across than down, and beyond 15 bits: r3 = R_STEP, a = x * 256 in 48 bits
tc_long clr     b
        move    b1,x:(r3)
        move    a10,l:<tr_l48
        move    l:<tr_s48,b
        tfr     b,a
        jclr    #23,x:<tr_r,tn_right
        neg     a
tn_right
        move    a10,l:<tr_s48
        asr     b
        jclr    #23,x:<tr_r,tn_half
        neg     b
tn_half move    l:<tr_l48,a
        add     b,a     l:<tr_s48,x
        jclr    #0,x:<tr_up,tn_first
        move    x:<tr_n,b
        move    x:<c_1,y0
        sub     y0,b
        jeq     <tn_one
        rep     b1
        add     x,a
tn_one  move    a10,l:<tr_l48
        clr     a
        sub     x,a
        move    a10,l:<tr_s48
        move    l:<tr_l48,a
tn_first
        move    a10,l:<tr_l48
        jsr     <hold_x
        move    (r3)+
        move    a1,x:(r3)+
        move    y:<list_free,r4
        move    #>LISTS_END-4,x0
        move    r4,b
        cmp     x0,b    #>A_LONG,x0
        jgt     <tn_full
        move    x0,x:(r3)
        move    r4,y:(r3)
        move    x:<tr_l48,x0
        move    x0,x:(r4)+
        move    y:<tr_l48,x0
        move    x0,x:(r4)+
        move    x:<tr_s48,x0
        move    x0,x:(r4)+
        move    y:<tr_s48,x0
        move    x0,x:(r4)+
        move    r4,y:<list_free
tn_full move    (r3)-
        move    (r3)-
        jmp     <tc_light

; a, 48 bits, as x of an edge
hold_x  clr     b       #>$7fff00,x1
        move    x1,b0
        cmp     b,a
        tgt     b,a
        neg     b
        cmp     b,a
        tlt     b,a
        move    a0,a
        rts

; an edge whose x are in LISTS, on the next line: r0 = its R_X.  Keeps x0, y1, r1,
; r2 and r7.
ad_list move    (r0)+
        jset    #0,b1,ad_long
        move    y:(r0),r5
        nop
        move    x:(r5)+,a
        move    r5,y:(r0)-
        jmp     <ad_x
ad_long move    y:(r0)-,r5
        nop
        move    x:(r5)+,a
        move    x:(r5)+,a0
        move    x:(r5)+,b
        move    x:(r5)-,b0
        add     b,a     (r5)-
        move    a0,x:(r5)-
        move    a1,x:(r5)
        jsr     <hold_x
        jmp     <ad_x

; x0 / x1: tr_whole, and tr_part in 65536ths.  Keeps both.
whole   move    x:<c_1,y0
        jsr     <quotient
        move    a0,y0
        move    y0,x:<tr_whole
        mpy     y0,x1,a
        asr     a       x0,b
        move    a0,y0
        sub     y0,b    x0,y1
        move    b1,x0
        move    #>$010000,y0
        jsr     <quotient
        move    a0,x:<tr_part
        move    y1,x0
        rts

; Both ends are outside: a, b = their lines, x0 = the window's height.
tc_through
        move    a1,x1
        eor     x1,b
        jpl     <tc_none                ; on the same side
        tst     a
        jmi     <tt_above
        sub     x0,a    x0,x:<tr_top
        move    a1,x:<tr_far            ; lines out there
        tfr     a,b
        neg     b
        jmp     <tt_entered
tt_above
        neg     a       x:<c_0,x0
        move    x0,x:<tr_top
        move    a1,x:<tr_far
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
        jsr     <whole                  ; columns a line
        move    x:<tr_whole,x0
        move    x:<tr_far,x1
        mpy     x0,x1,a x:<tr_part,b
        asr     a       #>$00ffff,x0
        move    a0,a
        cmp     x0,b    b1,x0
        jeq     <tt_next
        move    #>$000040,y0
        mpy     x0,y0,b
        move    b0,x0
        move    l:<c_round,b
        mac     x0,x1,b
        move    b1,x1
tt_next add     x1,a
        jmp     <tt_far
tt_steep                                ; lines a column
        tfr     x0,a    x0,y1
        tst     a
        jeq     <tt_far
        move    x1,x0
        move    y1,x1
        jsr     <whole
        move    x:<tr_whole,b
        move    #>$00ffff,x0
        cmp     x0,b    x:<tr_far,x0
        jle     <tt_columns
        move    b1,x1
        move    x:<c_1,y0
        jsr     <quotient
        move    a0,a
        jmp     <tt_far
tt_columns                              ; the slope has been cut off, so there may be one more
        move    x1,y0
        move    x:<tr_high,x1
        jsr     <quotient
        move    a0,a
tt_one_more
        move    x:<c_1,x0
        add     x0,a    a1,x:<tr_n
        move    a1,x0
        move    x:<tr_whole,x1
        mpy     x0,x1,b
        asr     b       x:<tr_far,y1
        move    b0,y0
        tfr     y1,b    x:<tr_part,x1
        sub     y0,b    #>$010000,y1
        jmi     <tt_no_more
        move    b1,y0
        mpy     y0,y1,b
        mpy     x0,x1,a a1,y0
        cmp     a,b     y0,a
        jge     <tt_one_more
tt_no_more
        move    x:<tr_n,a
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
; A new edge, r3, of tr_n lines from tr_top on.  Returns with Z if there is no
; room for it.
record  move    x:<record_free,r3
        move    y:record_end,x0
        move    r3,a
        cmp     x0,a    #>ROWS,x0
        jge     <rc_full
        move    x:<tr_top,a
        add     x0,a    x:<tr_n,y0
        move    a1,r4
        nop
        move    x:(r4),x0
        move    r3,x:(r4)
        move    x0,x:(r3)
        move    y0,y:(r3)+
        clr     a       (r3)+
        move    x:<tr_surface,x0
        move    (r3)+
        move    a1,x:(r3)+
        move    x0,x:(r3)
        move    x:<tr_first,x0
        move    x0,y:(r3)+
        move    x:<tr_second,x0
        move    x0,x:(r3)
        move    a1,y:(r3)+
        move    #R_SIZE,n3
        move    r3,x:<record_free
        move    (r3)-n3
        move    r3,a
        tst     a
        rts
rc_full clr     a
        move    a1,y:record_end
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
        mpy     x1,y0,b (r3)+
        clr     a       x:<tr_l,x0
        move    a1,x:(r3)
        move    a1,y:(r3)+
        move    b0,x:(r3)
        move    x0,y:(r3)
up_none rts

; ---------------------------------------------------------------- thin things

; DOS: 0x1F328; record: flight.md#lines
; r2 = a face of two vertices: a line whose width shrinks with the distance.
stroke  move    #F_LIST,n2
        move    #E_ENDS,n4
        move    y:(r2+n2),r6
        move    #THIN_P,r3
        move    y:(r6),r4
        nop
        move    x:(r4+n4),r0
        move    y:(r4+n4),r1
        nop
        move    l:(r0),x
        move    x,l:(r3)+
        move    l:(r1),x
        move    x,l:(r3)
        move    x:(r6)+,r0
        move    x:(r6),r1
        move    (r0)+
        move    (r1)+
        move    y:(r0),x0
        move    x0,y:<th_a
        move    y:(r1),x0
        move    x0,y:<th_b
        move    y:(r6),x1
        jsr     <between_z
        move    #THIN_P,r2
        move    #THIN_Q,r6
        jmp     <thin

; th_w: the width x1 as far away as r0 and r1, two V_ZS, are in the mean.
between_z
        move    x:(r0),a
        asr     a       x:(r1),b
        asr     b       a1,x0
        move    b1,b
        add     x0,b    x:<c_15,y0
        move    b1,x0
        mpy     x0,y0,a
; Target artefact: the same if a1 is their distance / 256.
narrow  move    a1,a
        tst     a       x1,x0
        tfr     x1,b
        jle     <na_near
        move    a1,x1
        move    x:<c_1,y0
        jsr     <quotient
        move    a0,b
na_near move    x:<c_1,x0
        add     x0,b
        move    b1,y:<th_w
        rts

; DOS: 0x1D81C; record: flight.md#lines
; A mesh of lines, each a surface of its own.  The host sends where it is and its
; S_ bits.
lines   jsr     <get
        move    a1,x:<mesh_now
        jsr     <get
        move    a1,x:<state
        bset    #S_NEAR,x:<state        ; they are never far from it
        jsr     <vertices
        move    #>NO_EDGE,x0
        move    x0,x:<face_now          ; not smooth
        move    x:<mesh_now,r3
        clr     a       #>SF_SIZE,x0
        move    a1,x:<tr_first
        move    a1,x:<tr_second
        move    x0,y:<th_take
        move    (r3)+
        nop
        move    x:(r3),x0
        move    x0,y:<ln_left
        move    y:(r3),x0
        move    x0,y:<ln_at
ln_one  move    y:<ln_at,r6
        nop
        move    x:(r6),r0
        move    y:(r6)+,r1
        jsr     <end_of
        jeq     <ln_next
        move    l:(r3),x
        move    x,l:THIN_Q
        move    r0,r3
        move    r1,r0
        move    r3,r1
        jsr     <end_of
        move    l:(r3),x
        move    x,l:THIN_P
        move    y:(r6),x1
        jsr     <free_surface
        jeq     <main
        move    (r0)+
        move    (r1)+
        move    x:(r6),x1
        jsr     <between_z
        move    #THIN_P,r2
        move    #THIN_Q,r6
        jsr     <thin
ln_next move    y:<ln_at,a
        move    #>2,x0
        add     x0,a    y:<ln_left,b
        move    a1,y:<ln_at
        move    x:<c_1,x0
        sub     x0,b
        move    b1,y:<ln_left
        jne     <ln_one
        jmp     <main

; DOS: 0x1D8F7, 0x58FBC; record: flight.md#lines
; A surface of its own for one thing of the colour x1 where the object is.  Z:
; there is no room.  Keeps r0, r1, r2 and r6.
free_surface
        move    y:<single_now,r3
        move    #>SINGLES_END,x0
        move    r3,a
        cmp     x0,a    r3,x:<tr_surface
        jge     <fs_full
        clr     a       #world_at,r4
        move    a1,x:(r3)
        move    a1,y:(r3)+
        move    x:<object,x0
        move    x0,x:(r3)
        move    x1,y:(r3)+
        move    a1,x:(r3)
        move    x:<surface_now,x0
        move    x0,y:(r3)+
        do      #3,fs_place
        move    x:(r4)+,x0
        move    x0,x:(r3)+
fs_place
        move    x:<c_1,a
        tst     a
        rts
fs_full clr     a
        rts

; whether both ends of a line, or lines a and b, are above the window or both
; below it: Z
out_y   move    y:(r2),a
        move    y:(r6),b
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
shift_x move    x:(r2),a
        add     x0,a    x:(r6),b
        add     x0,b    a1,x:(r2)
        move    b1,x:(r6)
        rts
shift_y move    y:(r2),a
        add     x0,a    y:(r6),b
        add     x0,b    a1,y:(r2)
        move    b1,y:(r6)
        rts

; DOS: 0x1C6D0; record: flight.md#lines
; From r2 to r6, places that it changes, th_w wide: four edges.
thin    move    y:<th_w,y1
        move    y:(r2),a
        move    y:(r6),x0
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
        move    x:(r2),a
        move    x:(r6),x0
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
        move    y:<single_now,a         ; from here on it counts
        move    y:<th_take,x0
        add     x0,a
        move    a1,y:<single_now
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
        move    x:(r2),a
        add     x0,a    x:(r6),b
        jgt     <th_not_left_of
        add     x0,b
        jle     <th_done
th_not_left_of
        move    x:(r2),a
        move    x:<c_w,x0
        cmp     x0,a    x:(r6),b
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
        move    x:(r2),a
        move    x:(r6),b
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
th_end  move    x:(r3),a
        tst     a       x:<c_0,x1
        jpl     <te_not_left
        neg     a
        jmp     <te_move
te_not_left
        move    x:<c_w,x1
        sub     x1,a
        jle     <te_stays
te_move move    x1,x:(r3)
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
        move    y:(r3),b
        add     x0,b    x:<tr_step,y0
        mpy     x0,y0,a b1,y:(r3)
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
        move    y:(r3),a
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
        move    x:(r3),x0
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
        move    y:(r6)+,x1
        move    r1,a
        add     x1,a    #>3,x0
        add     x0,a    #>MARKS_END,x0
        cmp     x0,a    x:<surface_now,x0
        jgt     <mg_shaped              ; no room
        move    x:<slot_now,r0
        move    x0,x:(r1)
        move    r1,x:<tr_first
        move    r0,y:(r1)+
        move    x1,y:<mk_left
        move    r1,r3
        move    a1,x:(r1)
        move    (r3)+                   ; r3: the face's own colour
        move    a1,y:<mark_free
        move    r3,y:(r1)
        move    r3,x:<tr_second
        move    y:(r0),x0
        move    x0,x:(r3)
        move    x:<c_1,x0
        move    x0,y:(r3)+
        do      x1,mg_colours           ; their colours in this light
        jset    #S_TARGET,x:<state,mg_target
        jset    #0,x:<smooth,mg_smooth
        move    y:(r6),a                ; its byte for no light
        jmp     <mg_level
mg_target
        move    x:(r6),r0
        move    #MARKED-TABLE,n0
        move    #>$000010,y0
        nop
        move    x:(r0+n0),x0
        jsr     <raw
        jmp     <mg_less
mg_level
        move    x:<level,x0
        sub     x0,a
        move    a1,r0
        nop
        move    x:(r0),a
mg_less move    (r6)+
        nop
        move    x:(r6)+,x0
        sub     x0,a    x:<c_ff,x0
        and     x0,a
        move    a1,a
        jmp     <mg_colour
mg_smooth
        move    x:(r6)+,r0
        nop
        move    x:(r0),a
        move    y:(r6)+,x0
        add     x0,a
mg_colour
        jsr     <colour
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
        move    y:<mk_at,r6
        move    y:<mk_left,a
        move    x:<c_1,x0
        sub     x0,a
        move    a1,y:<mk_left
        jne     <mg_shape
mg_shaped
        rts

; DOS: 0x1EC68; record: flight.md#marks
; r6 = the a corners of a shape, each between three of the face's; mk_at = behind
; them.  In the picture if the ship is not near and it is no line, else in space.
mark_place
        move    #>2,x0
        cmp     x0,a    #CORNERS+V_SIZE,r1
        jeq     <mp_space
        jset    #S_NEAR,x:<state,mp_space
        move    #LOOSE,r1
        do      a1,mv_corners
        move    x:(r6),r2
        move    #V_PLACE,n0
        move    #V_PLACE,n3
        move    x:(r2),r0
        move    y:(r6)+,a
        move    l:(r0+n0),x
        move    x,l:(r1)
        tst     a       a1,y1
        jeq     <mv_after
        move    #-1,n2
        jsr     <way_there
mv_after
        move    x:(r6)+,a
        tst     a       a1,y1
        jeq     <mv_placed
        move    #1,n2
        jsr     <way_there
mv_placed
        move    (r1)+
        nop
mv_corners
        move    r6,y:<mk_at
        jmp     <free_polygon

way_there                               ; y1 = how much of the way from r0 to vertex (r2+n2): 2^18 for 1/32
        nop
        move    x:(r2+n2),r3
        move    x:(r0+n0),x0
        move    x:(r3+n3),a
        sub     x0,a    x:(r1),b
        move    a1,x0
        mpy     x0,y1,a
        move    a1,x0
        add     x0,b
        move    b1,x:(r1)
        move    y:(r0+n0),x0
        move    y:(r3+n3),a
        sub     x0,a    y:(r1),b
        move    a1,x0
        mpy     x0,y1,a
        move    a1,x0
        add     x0,b
        move    b1,y:(r1)
        rts

mp_space
        clr     b
        move    b1,y:<cl_k
        move    a1,y:<cl_n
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
        move    (r1)+
        move    #V_SIZE-1,n1
        move    x:(r1),a
        tst     a
        jpl     <mp_before
        bset    #0,y:<cl_k
mp_before
        move    (r1)+n1
        nop
mp_corners
        move    r6,y:<mk_at
        move    #LOOSE,r4
        move    #CORNERS+V_SIZE,r1
        jset    #0,y:<cl_k,mp_cut
        do      y:<cl_n,mp_projected
        jsr     <project
        move    l:(r1+n1),x
        move    x,l:(r4)+
        move    #V_SIZE,n1
        nop
        move    (r1)+n1
mp_projected
mp_all  move    y:<cl_n,a
        move    #>2,x0
        cmp     x0,a    #CORNERS+V_SIZE+V_ZS,r0
        jne     <free_polygon
        move    y:<mk_n,b
        tst     b       #CORNERS+2*V_SIZE+V_ZS,r1
        jeq     <mp_nothing
        move    y:<mk_width,x1
        jsr     <between_z
        move    #LOOSE+1,r2
        move    #LOOSE,r6
        jmp     <thin
mp_nothing
        rts

towards                                 ; the same in space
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

; DOS: 0x5AE30; record: flight.md#marks
; Some of the corners are behind the eye: the places where the edges next to them
; come out.  A line has no neighbours beyond its ends.
mp_cut  move    r4,y:<cl_to
        move    #CORNERS,r0             ; before the first: the last
        move    #V_SIZE,n1
        move    r1,r3
        move    y:<cl_n,a
        asl     a       #>CORNERS,x0
        asl     a
        add     x0,a
        move    a1,r2
        nop
        move    l:(r2)+,x
        move    x,l:(r0)+
        move    l:(r2)+,x
        move    x,l:(r0)
        move    (r2)+
        move    l:(r3)+,x               ; and behind the last the first
        move    (r2)+
        move    x,l:(r2)+
        move    l:(r3),x
        move    x,l:(r2)
        move    y:<cl_n,a
        move    #>2,x0
        cmp     x0,a    x:<c_unknown,x0
        jne     <mc_ring
        move    x0,x:(r0)
        move    x0,x:(r2)
mc_ring do      y:<cl_n,mc_corners
        move    r1,y:<cl_at
        move    (r1)+
        nop
        move    x:(r1)-,a
        tst     a
        jmi     <mc_behind
        jsr     <project
        move    y:<cl_to,r4
        move    l:(r1+n1),x
        move    x,l:(r4)+
        move    r4,y:<cl_to
        jmp     <mc_next
mc_behind
        move    r1,r0
        move    #V_SIZE,n1
        nop
        move    (r1)-n1
        jsr     <mc_out
        move    y:<cl_at,r1
        move    #V_SIZE,n1
        nop
        move    (r1)+n1
        jsr     <mc_out
mc_next move    y:<cl_at,r1
        move    #V_SIZE,n1
        nop
        move    (r1)+n1
        nop
mc_corners
        move    y:<cl_to,a
        move    #>LOOSE,x0
        sub     x0,a
        move    a1,y:<mk_n
        jmp     <mp_all
mc_out  move    (r1)+                   ; to r1, if that is before the eye
        nop
        move    x:(r1)-,a
        tst     a
        jmi     <mp_nothing
        jsr     <cut
        move    y:<cl_to,r3
        jsr     <at_plane
        move    (r3)+
        move    r3,y:<cl_to
        rts

; DOS: 0x5ABF8, 0x5AD28, 0x58F4C; record: flight.md#marks
; mk_n places in LOOSE: a polygon of its own.
free_polygon
        move    #LOOSE,r0
        move    y:<mk_n,b
        tst     b       r0,r1           ; the first and the last from the left
        jeq     <fp_done
        move    r0,r2
        move    r0,r3                   ; the upper and the lower
        move    r0,r4
        move    x:<c_1,x0
        move    x0,y:<fp_x              ; as far left as the first
        move    x0,y:<fp_y              ; as high as the first
        sub     x0,b
        jeq     <fp_done                ; it takes three
        do      b1,fp_places
        move    (r0)+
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
        cmp     x0,a    #>LOOSE,x0
        jeq     <fp_level
        add     x0,a    r3,y:<fp_upper  ; round it from its upper corner
        move    a1,y:<fp_end
        move    r3,r6
fp_edge move    r6,r0
        move    y:<fp_end,x0
        move    (r6)+
        move    r6,a
        cmp     x0,a
        jlt     <fp_next
        move    #LOOSE,r6
fp_next move    r6,r1
        jsr     <apart
        jeq     <fp_skip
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

; ------------------------------------------------- pictures and other single things

; DOS: 0x486F8; record: flight.md#turned
; A picture that the host has drawn into its back buffer, or what is behind
; everything there: 1 if so; its object, its place from the camera / 32 * 256;
; its first line, how many; for each of them x * 256 where it begins, for each of
; them where it ends; then how many more such places there are, for each its line
; and x * 256.
picture jsr     <get
        move    a1,y:<cl_k
        jsr     single
        jsr     <get
        move    a1,x:<tr_top
        jsr     <get
        move    a1,x:<tr_n
        jsr     pc_side
        jsr     pc_side
        move    x:<c_1,x0
        move    x0,x:<tr_n
        jsr     <get
        tst     a
        jeq     pc_whole
        do      a1,pc_whole
        jsr     <get
        move    a1,x:<tr_top
        jsr     <get
        move    a1,x0
        jsr     pc_edge
        nop
pc_whole
sg_done move    y:<single_now,a
        move    #>SF_SIZE,x0
        add     x0,a    #>SINGLES_END,x0
        cmp     x0,a
        jge     <main
        move    a1,y:<single_now
        jmp     <main

pc_side move    y:<list_free,r6         ; one of its sides
        jsr     <get
        move    a1,x0
        jsr     pc_edge
        move    x:<tr_n,b
        move    x:<c_1,x0
        sub     x0,b    r6,a
        jeq     pc_short
        add     b,a     #>LISTS_END,x0
        cmp     x0,a    #>A_LIST,x0
        jgt     pc_no_room
        move    r3,r4
        move    #R_REST,n4
        nop
        move    x0,x:(r4+n4)
        move    r6,y:(r4+n4)
        do      b1,pc_listed
        jsr     <get
        move    a1,x:(r6)+
        nop
pc_listed
        move    r6,y:<list_free
pc_short
        rts
pc_no_room
        do      b1,pc_passed
        jsr     <get
        nop
        nop
pc_passed
        rts

; an edge of tr_n lines from tr_top on that begins at x0
pc_edge move    x0,y:<cl_at
        jsr     <record
        jeq     rx_none
        move    r3,r4
        clr     a
        move    (r4)+
        move    y:<cl_at,x0
        move    a1,x:(r4)
        move    a1,y:(r4)+
        move    x0,x:(r4)
        move    a1,y:(r4)
rx_none rts

; a surface of the colour COPY or, a1 = 0, x1; the host sends its object and its place
single  move    #>COPY,x1
single_of
        jsr     <get
        move    a1,x:<object
        move    #world_at,r0
        do      #3,sl_at
        jsr     <get
        move    a1,x:(r0)+
        nop
sl_at   jsr     <free_surface
        move    y:<single_now,r3
        move    #SF_END,n3
        clr     a       y:<cl_k,x0
        move    x0,x:(r3+n3)
        move    a1,x:<tr_first
        move    a1,x:<tr_second
        rts

; DOS: 0x447F8, 0x58140; record: flight.md#target
; Upright edges, for the frame round the target: the colour; its object and place
; as for a picture; how many; x, the first line and how many of each.
posts   jsr     <get
        move    a1,x1
        clr     a
        move    a1,y:<cl_k
        jsr     single_of
        clr     a
        move    a1,x:<tr_l
        jsr     <get
        tst     a
        jeq     sg_done
        do      a1,po_all
        jsr     <get
        move    a1,x:<tr_x
        jsr     <get
        move    a1,x:<tr_top
        jsr     <get
        move    a1,x:<tr_n
        jsr     <upright
        nop
po_all  jmp     sg_done

; ================================================================== the stars

        org     p:$7da0

; DOS: 0x4D9F8, in 0x11C90; record: flight.md#space
; After a scan: 256 places on each of three planes through the cube round the eye.  The host sends how many of 16 steps
; there are in a row, 2^18 * how many are left out + 1, 65536 * what all are brighter, and the view's axes: z of right,
; down and ahead, x of them, y of them.  It gets 65536 * how bright + the place in the picture, the last star first,
; and END.  In the original a star is painted over those before it; so the host paints only where there is space.
stars   move    #-1,m5
        jsr     <get
        move    a1,x:<st_n
        jsr     <get
        move    a1,x:<st_scale
        jsr     <get
        move    a1,x:<st_light
        move    #st_axes,r1
        do      #3,st_z
        jsr     <get
        move    a1,x:(r1)+
        nop
st_z    move    #st_axes,r1
        do      #3,st_xs
        jsr     <get
        move    a1,y:(r1)+
        nop
st_xs   do      #3,st_ys
        jsr     <get
        move    a1,x:(r1)
        move    a1,y:(r1)+
st_ys

; first z and x, then y
        move    #0,n2
        jsr     >st_tables
        move    #1,n2
        jsr     >st_tables

        move    #>ST_FAR+34,r6          ; places along down, slices along ahead: the last plane first
        move    #>ST_FAR+70,r5
        jsr     >st_plane
        move    #>ST_FAR,r6
        move    #>ST_FAR+70,r5
        jsr     >st_plane
        move    #>ST_FAR,r6
        move    #>ST_FAR+36,r5
        jsr     >st_plane
        SEND    #>END
        move    #8,m5
        jmp     <main

; One plane: r6 = the places along a slice, r5 = where the slices are, from the one before the last on: the original is
; one behind.
st_plane
        move    x:<st_n,x0
        mpy     x0,x0,a #>STARS-1,x1
        asr     a                       ; n * n
        move    a0,a
        add     x1,a    x:<st_n,x0
        move    a1,r0
        move    #1,n0
        do      x0,st_planed
        move    l:(r5)+,x
        move    l:<st_least,ab
        add     x1,a    y:(r5)+,x1
        add     x0,b    r6,r4
        move    ab,l:<st_slice
        move    y:<st_least+1,a
        add     x1,a    x:<st_n,x0
        move    a1,x:<st_slice+1
        do      x0,st_sliced
        move    y:(r0)-,r1              ; its cell
        move    l:(r4)+,x               ; its place: z, x
        move    l:(r1)+,y               ; and in the cell
        move    l:<st_slice,ab
        add     x1,a    y:(r4)+,x1
        add     y1,a    y:(r1),y1
        add     x0,b
        add     y0,b
        cmpm    b,a     b,x0            ; beside the view, or at 45 degrees, which is far beside it
        jle     >st_no
        move    x:<st_slice+1,b
        add     x1,b
        add     y1,b
        cmpm    b,a     b,y0
        jle     >st_no
        tst     a       x0,b
        jgt     >st_ahead
        neg     a                       ; behind the eye there is one, too
        neg     b
        tfr     y0,b    b1,x0
        neg     b
        move    b1,y0
st_ahead
        move    a1,x1
        move    x:<c_80,y1
        mpy     x1,y1,a
        move    a0,x1                   ; z * 256
        tfr     x0,b
        jsr     >st_div
        move    #>VIEW_CX,x0
        add     x0,b    x:<c_w,x0
        jmi     >st_no
        cmp     x0,b    b1,x:<st_x
        jge     >st_no
        tfr     y0,b
        jsr     >st_div
        move    x:<view_cy,x0
        add     x0,b    x:<c_h,x0
        jmi     >st_no
        cmp     x0,b    b1,x1
        jge     >st_no
        move    #>VIEW_W/2,x0
        mpy     x0,x1,a x:<st_x,x0
        move    a0,a
        add     x0,a    x:<st_light,x0
        move    y:(r0+n0),b
        add     x0,b    #>$fc0000,x0
        move    b1,y1
        and     x0,b    #>$030000,x0    ; brighter than 3 is 3
        jeq     >st_dim
        move    x0,y1
st_dim  tfr     y1,b
        and     x0,b
        add     a,b
        SEND    b1
st_no   nop
st_sliced
        nop
st_planed
        rts

; b = v, x1 = z * 256: (|v| * 256 + 128) / z with v's sign, in b.  |v| < z.
st_div  abs     b       b1,y1
        rep     #8
        asl     b
        move    x:<c_80,a
        add     a,b
        andi    #$fe,ccr
        rep     #9
        div     x1,b
        move    b0,b
        tfr     y1,a
        tst     a
        jpl     >st_right
        neg     b
st_right
        rts

; ST_FAR, st_least and ST_CELLS of z and x (n2 = 0) or of y (n2 = 1)
st_tables
        move    #>$200000,y1            ; / 4
        jsr     >st_scaled
        move    #st_least,r2
        nop
        move    ab,l:(r2+n2)
        move    #>$010000,y1            ; / 128
        jsr     >st_scaled
        asl     a       #>ST_CELLS,r2
        asl     b       #2,n1
        lua     (r2)+n2,r1
        do      #5,st_i
        move    a,l:<st_a
        move    b,l:<st_a+1
        do      #5,st_j
        move    a,l:<st_b
        move    b,l:<st_b+1
        move    l:<st_steps+4,x
        move    l:<st_steps+5,y
        do      #5,st_k
        add     x,a     ab,l:(r1)+n1
        add     y,b
st_k    move    l:<st_b,a
        move    l:<st_b+1,b
        move    l:<st_steps+2,x
        move    l:<st_steps+3,y
        add     x,a
        add     y,b
        nop
st_j    move    l:<st_a,a
        move    l:<st_a+1,b
        move    l:<st_steps+0,x
        move    l:<st_steps+1,y
        add     x,a
        add     y,b
        nop
st_i
        move    x:<st_scale,y1          ; i * v / 32
        jsr     >st_scaled
        move    x:<st_n,b
        asl     b       #>ST_FAR,x0
        add     x0,b    #st_steps,r3
        move    b1,r2
        move    #34,n3
        do      #3,st_fars
        lua     (r2)+n2,r1
        move    l:(r3)+,x
        move    l:(r3)+,y
        clr     a       r2,r7
        clr     b       n3,n7
        move    ab,l:(r1)-n1
        do      x:<st_n,st_far
        add     x,a     ab,l:(r1)-n1
        add     y,b
st_far  lua     (r7)+n7,r2
        nop
        nop
st_fars rts

; y1 = a scale: st_steps, and - the sum of all three in a and b
st_scaled
        move    #st_axes,r1
        move    #st_steps,r3
        move    n2,a
        tst     a       #3,n1
        jeq     >st_first
        move    (r1)+n1
st_first
        do      #3,st_scale_1
        move    l:(r1)+,x
        mpy     x1,y1,a
        mpy     x0,y1,b a,l:(r3)+
        move    b,l:(r3)+
st_scale_1
        move    #st_steps,r3
        clr     a
        clr     b
        do      #3,st_sum
        move    l:(r3)+,x
        sub     x,a     l:(r3)+,x
        sub     x,b
st_sum  move    #2,n1
        rts

        end
