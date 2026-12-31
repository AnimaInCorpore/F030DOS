; Names of the flight's 68030 part.  Target: MC68030, vasm Motorola syntax.
; What the game has too - objects, shots, crafts, types - keeps the places it has in
; Z_TIE__.EXE, with its words and longs big-endian; only pointers are ours.

VIEW_W          equ     320             ; [D4C1E]
VIEW_H          equ     189             ; [D4C20]
VIEW_CX         equ     VIEW_W/2
VIEW_CY         equ     VIEW_H/2
ASPECT          equ     $e8ba           ; [EB72C]
LINE            equ     VIEW_W*2        ; bytes of a line, 16 bits a pixel

HOST_STATUS     equ     $ffffa202       ; bit 0: there is a word from the DSP, bit 1: there is room for one
HOST_LONG       equ     $ffffa204       ; 24 bits

; An object: [E38BC]
OBJECTS_MOST    equ     $78
O_KIND          equ     $03             ; up to 5 a craft, 6, 7 a thing, $b, $d a picture or a part
O_TYPE          equ     $04             ; 0: there is none
O_SIZE          equ     $05
O_X             equ     $06             ; long
O_Y             equ     $0a
O_Z             equ     $0e
O_B             equ     $1e             ; its angles
O_A             equ     $20
O_ROLL          equ     $22
O_WHOSE         equ     $32             ; the type that a part broke off
O_BARE          equ     $33
O_SET           equ     $34             ; a squadron's colours
O_STATE         equ     $36
O_AHEAD_OLD     equ     $38
O_AHEAD         equ     $3a             ; the way it flies, before it is rolled
O_TURNS         equ     $40             ; its matrix has to be made again
O_R1            equ     $42             ; its matrix: -front, right, up
O_R0            equ     $48
O_R2            equ     $4e
O_CRAFT         equ     $54             ; -> what belongs to a craft
O_BYTES         equ     88

; What belongs to a craft
C_CLASS         equ     $00
C_PX            equ     $0e             ; its place in the view, long
C_PY            equ     $12
C_PZ            equ     $16
C_2C            equ     $2c             ; objects that it is joined to
C_3E            equ     $3e
C_61            equ     $61
C_62            equ     $62
C_LOST          equ     $1a2            ; for each component: it is not there; behind them: its engine's glow
C_TURN          equ     $1ca            ; for each component: how far it is turned, * 256
C_BYTES         equ     $21c
CRAFTS_MOST     equ     48

; A shot: [EA6D6]
SHOTS_MOST      equ     $40
S_SHOWN         equ     $00             ; from 8 to $b
S_TYPE          equ     $01
S_X             equ     $02             ; words, * 256
S_Y             equ     $04
S_Z             equ     $06
S_B             equ     $08             ; its angles, bytes
S_A             equ     $09
S_ROLL          equ     $0a
S_STATE         equ     $0e
S_BYTES         equ     18
SHOT            equ     $3800           ; from here on a number means a shot

; A type: [CBBC8]
TYPES_MOST      equ     $a0
T_RADIUS        equ     $00
T_STATES        equ     $06             ; -> for each state what it is shown by, words; or 0
T_CLASS         equ     $0f
T_BYTES         equ     22
STATES_MOST     equ     16

; A class: [C7B84]
CLASS_BYTES     equ     236

; A model that `model_make` has prepared from a SHIP record
P_FAR           equ     0               ; long: from here on it is not seen
P_SHIFT         equ     4               ; [head+1E]
P_LEVELS        equ     6               ; how many trees
P_PARTS         equ     8               ; how many components
P_14            equ     10
P_1A            equ     12
P_TREES         equ     16              ; -> for each: from this distance on; -> its tree
P_COMPONENTS    equ     20              ; ->
P_BYTES         equ     24
; its tree's nodes
N_NORMAL        equ     0
N_PLACE         equ     6
N_BEFORE        equ     12              ; -> what is nearer if the eye is before the plane; 0: a component
N_BEHIND        equ     16              ; -> ; or the component's number, a word
N_BYTES         equ     20
; its components
K_KIND          equ     0               ; 3: an engine
K_LIKE          equ     2               ; [+34]: a group of like ones, and it has a middle of its own
K_FAR           equ     4               ; long: not seen from here on
K_MESHES        equ     8               ; -> for each: up to this distance, long; -> mesh
K_MIDDLE        equ     12              ; words: what its distance is measured to
K_OWN           equ     18              ; [+36]
K_TURNS         equ     24              ; [+32]: it can be turned
K_AXIS          equ     26              ; words
K_POINT         equ     32              ; longs: a point of the axis
K_BYTES         equ     48              ; twice 16 and 16: see `component`
; a mesh
G_WORDS         equ     0               ; double words that the DSP needs for it
G_AT            equ     2               ; where it is in the DSP, 0: nowhere
G_FRAME         equ     4               ; long: the last frame that wanted it
G_BASE          equ     8               ; what its addresses are made for
G_KIND          equ     10              ; as in the file: $83, $81, $41
G_FACES         equ     11
G_X             equ     12              ; -> 0, address, its words for X
G_Y             equ     16              ; -> 1, address, its words for Y
G_FIXES         equ     20              ; -> how many, places in X that are addresses; the same for Y
G_RAW           equ     24              ; -> as it is in the file
G_FINE          equ     28              ; -> the same mesh, its places four times as fine, or 0
G_BYTES         equ     32

; A picture that waits for its turn: [DEB54]
SPRITES_MOST    equ     32
I_OBJECT        equ     0
I_ID            equ     2
I_SIZE          equ     4
I_X             equ     6
I_Y             equ     8
I_ANGLE         equ     10
I_Z             equ     12
I_BYTES         equ     16

BLASTS_MOST     equ     32
PLACES_MOST     equ     160             ; meshes in the DSP
STARS_MOST      equ     768

; Where flight.asm has what is loaded, D_..., is in places.s: work/falcon_flight16.py makes it from there.
D_VERTICES_MOST equ     110             ; of a mesh
D_EDGES_MOST    equ     127
DX              equ     0               ; the memories
DY              equ     1

; the commands
DO_FRAME        equ     $800000
DO_OBJECT       equ     $800001
DO_PART         equ     $800002
DO_MESH         equ     $800003
DO_LINES        equ     $800004
DO_PICTURE      equ     $800005
DO_POSTS        equ     $800006
DO_EXPLOSIONS   equ     $800007
DO_SCAN         equ     $800008
DO_STARS        equ     $800009

; A little-endian word of a DOS file: LE \1 -> \2 (a data register), and a long
LE              macro
                move.w  \1,\2
                rol.w   #8,\2
                endm
LEL             macro
                move.l  \1,\2
                rol.w   #8,\2
                swap    \2
                rol.w   #8,\2
                endm

; The same into memory, with d0
LE_TO           macro
                LE      \1,d0
                move.w  d0,\2
                endm
LEL_TO          macro
                LEL     \1,d0
                move.l  d0,\2
                endm

; A long to the DSP
SEND            macro
                ifnd    DUMP
.send\@          btst    #1,HOST_STATUS.w
                beq.s   .send\@
                move.l  \1,HOST_LONG.w
                else                    ; into memory: for work/falcon_flight16.py words
                move.l  \1,([dump_at])
                addq.l  #4,dump_at
                endc
                endm

; The product of a 32-bit value and a 1.15 one: \1 = the value, it stays, \2 = where the other
; is; the result goes to \3, \4 is used.  DOS: imul, shrd 15; record: flight.md#arithmetic
FAR15           macro
                move.w  \2,\3
                ext.l   \3
                muls.l  \1,\4:\3
                add.l   \3,\3
                addx.l  \4,\4
                move.w  \4,\3
                swap    \3
                endm
