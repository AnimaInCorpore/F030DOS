; Textured faces of the 3D view on the DSP, beside the synthesiser.  Goes into F030OPL2's kernel
; (translate/dsp.py); the 68030's side is rt/faces.s.
; Target: DSP56001 at 32 MHz with the Falcon's 32K words, zero wait states.
;
; The 68030 sends each face with the corners the engine has; this program cuts off what is outside
; the view, finds the corners' places on the screen and their brightness, the lines and their places
; in the texture as rt/view16.s does (DOS: 0xE345 and what it calls) and gives back runs of
; finished 16-bit pixels, in the faces' order.
;
; To the DSP: messages, taken by an interrupt.  First word: M_... | how many words follow
;   M_FACE    | words: the face as it lies in the queue, see R_..., or something else that comes when
;             the faces before it are done, and counts as one: R_POKE + words, address, the words for X memory;
;             R_CYCLE, the colours that change in SHADES, each at the places TURNS has for it
;   M_PERIOD  | events, the synthesiser's next period: two words each, 192 samples if M_PCM is set
;   M_TEXELS  | the byte in PAGE's words, 0 to 2: address, 22 words of three texels each: u goes up by
;             one from texel to texel, from 63 to 0; M_YPAGE
;   M_POKE    | words: address, the words for X memory, or for Y with M_YPAGE.  In SHADES this ends the texture there
;   M_STOP    the sound ends
; HF3 is set while the synthesiser can take a period.
; From the DSP: a stream of entries of three words, in packets.  HF2 changes when a packet is
; complete, and the next one waits until that one is read; the host never reads further, so the
; transmit interrupt needs nobody to stop it: behind a packet there are always two words more.
;   C_ROW - 4 * p, b, place     16 * b + p pixels to the right, which follow
;   C_COL - 4 * p, b, place     32 * b + p pixels upwards
;   either + C_BLACK            as many black ones, for which nothing follows
;   C_ROW, 0, 0                 nothing
;   C_DONE, 0, 0                a face is done
;   C_END, 0, 0                 so is the packet
; A place counts pixels of a screen of 320 from the view's upper left corner.  The first words are
; what hardly two pixels beside each other look like: the host sees when a word was lost.

M_FACE_BIT      equ     16
M_PERIOD_BIT    equ     17
M_TEXELS_BIT    equ     18
M_POKE_BIT      equ     19
M_STOP_BIT      equ     21
M_YPAGE_BIT     equ     22              ; with M_TEXELS and M_POKE
M_PCM_BIT       equ     15              ; in M_PERIOD's
C_BASE          equ     $4000           ; rt/faces.s: p16_pump
C_COL           equ     C_BASE+128
C_ROW           equ     C_BASE+200
C_BLACK         equ     208
C_DONE          equ     C_BASE+416
C_END           equ     C_DONE+2

VW              equ     208             ; the view
VH              equ     128
PACKET          equ     256             ; words after which a packet is closed
FACES_RESERVE   equ     1800            ; words of sound, 98 in a millisecond, that let them go before it
WORK            equ     512             ; pixels before the synthesiser gets its turn

; --- memory ---
CLIPA           equ     $0640           ; X: a face's corners while they are prepared, K_...: two lists of
CLIPB           equ     CLIPA+12*5      ; twelve, a side of the view is cut off from one to the other
CORNERS         equ     CLIPB           ; and as the lines need them, C_...
QUEUE           equ     CORNERS+12*6    ; X: faces that wait
QSLOT           equ     28
QSLOTS          equ     15
SCREEN          equ     QUEUE+QSLOTS*QSLOT      ; X: what is the same for all faces, see scr_...
RECIP           equ     $0640           ; Y: 1 / n in two words of 23 bits, for n up to 208
LIGHTS          equ     $0380           ; Y: at twice the brightness * 2, + 64 if the first point's number and
                                        ; the line's are odd together: that point's colours, and from
                                        ; there to the next one's
UTAB            equ     $0840           ; Y: where the texel u, 0 is, + 32, for u = -32 to 31.  Nine of them: for
                                        ; each page the whole width, and 32 texels at the left or at the right
FIFO            equ     $2c00           ; Y: what goes to the host
FIFO_SIZE       equ     1024
SHADES          equ     $2000           ; X: 16 * 256 colours
TURNS           equ     $2520           ; Y, behind the program: how many places, and they; for each colour of R_CYCLE
PAGE            equ     $3000           ; X and Y: a word has a texel of three textures each; the
                                        ; texel u, v is at 64 * u + (v exclusive-or 32).  One more is in the
                                        ; highest bytes of SHADES, of which the host takes only the others, and one
                                        ; in the lowest of the synthesiser's waves at Y:$1000, which are 0 there
BUF             equ     $00c0           ; L internal: 64 places, then texels
EDGES           equ     $0098           ; L internal: two sides of five times step and value

; a face in the queue
R_N             equ     0               ; corners, up to 8; bit 8: DOS draws it in columns, if its corners
                                        ; are not all equally high
R_UTAB          equ     1               ; the middle of one of UTAB's tables, bit 23: of a page in Y
R_MULT          equ     2               ; -2^-16, -2^-8, -1: the texture's byte
R_MASKS         equ     3               ; its width - 1, 256 * (its height - 1)
R_CORNERS       equ     4               ; three words each: x, u; y, the lower byte of v; z, the upper one:
                                        ; 16 bits and 8.  In DOS's order; v is a row
R_POKE_BIT      equ     9               ; in R_N: this is no face
R_CYCLE_BIT     equ     10
R_DARK_BIT      equ     11              ; its texture is all black where it is darkest
; a corner while it is prepared
K_X             equ     0               ; with as many bits of a fraction as all have room for
K_Y             equ     1
K_Z             equ     2
K_U             equ     3               ; mirrored, / (128 * 2^e)
K_V             equ     4
K_SIZE          equ     5
W_COLUMN        equ     0               ; bits: z is the same along a column, else along a line,
W_PLAIN         equ     1               ; lines without regard to z,
W_DEEP          equ     2               ; and with it
; a corner
C_S             equ     0               ; line or column it stands on, 14 bits of a fraction
C_T             equ     1               ; where on it
C_L             equ     2               ; twice the brightness, 18 of a fraction
C_UZ            equ     3               ; u / (128 * 2^e) / z, v, 1 / z: all at the same scale
C_VZ            equ     4
C_IZ            equ     5
C_SIZE          equ     6

SIDE            equ     10              ; words for a side in EDGES
E_T0            equ     EDGES+1
E_L0            equ     EDGES+3
E_UZ0           equ     EDGES+5
E_VZ0           equ     EDGES+7
E_IZ0           equ     EDGES+9
E_T1            equ     E_T0+SIDE
E_L1            equ     E_L0+SIDE
E_UZ1           equ     E_UZ0+SIDE
E_VZ1           equ     E_VZ0+SIDE
E_IZ1           equ     E_IZ0+SIDE

; f_k   bits from u / z * (2^-s / (1 / z)) to a place: 2 + e + s, where all u and v are below 64 * 2^e
; f_c   and 1 / z is above 2^-s; 2^(1 + e + s)
; f_one 2^-s, f_fast 63 texels in these units

; the rhythm section's variables: short addresses
f_way           equ     rhythm_inc_hh
stopped         equ     rhythm_inc_tc
l_left          equ     rhythm_g_hh     ; pixels before the synthesiser gets its turn
f_k             equ     rhythm_g_sd
f_c             equ     rhythm_g_tc
l_y             equ     noise_state     ; the line

; within a line: the synthesiser's mix, nothing but short addresses
        org     y:$0000
v_t0            ds      1               ; what EDGES has for this line, 24 bits
v_l0            ds      1
v_uz0           ds      1
v_vz0           ds      1
v_iz0           ds      1
v_t1            ds      1
v_l1            ds      1
v_uz1           ds      1
v_vz1           ds      1
v_iz1           ds      1
l_points        ds      1               ; points without a texel yet
l_wide          ds      1               ; the line's points, less one
l_first         ds      1               ; the first point's number + the line's
l_chunk         ds      1               ; texels without a colour yet
l_light         ds      1               ; the next one's place in LIGHTS
l_rem           ds      1               ; how often the brightness changes from there on, and if it does:
l_run           ds      1               ; points until then
l_dir           ds      1               ; to the next brightness in LIGHTS
l_pos           ds      1               ; the last change's place and from change to change, 15 bits of a
l_step          ds      1               ; fraction
l_span          ds      1               ; half the difference from end to end
l_scale         ds      1
l_buf           ds      1
l_n             ds      1
q_u0            ds      1               ; u and v at both ends, 24 bits
q_v0            ds      1
q_u1            ds      1
q_v1            ds      1
q_at            ds      1
q_base          ds      1               ; the column's first texel
d_block         ds      1               ; lines with regard to z: points in a block, a power of 2,
d_left          ds      1               ; from its start to the line's end, and behind it
d_rest          ds      1
d_at            ds      1               ; its end, from the line's start
d_over          ds      1               ; 1 / the line's points between
d_iz            ds      1               ; 1 / z at its start and at its end, u / z and v / z there
d_ize           ds      1
d_uz            ds      1
d_vz            ds      1
at_on           ds      1
at_back         ds      1
; the same for all of a face: kept in f_kept while the synthesiser works
f_vars
f_run           ds      1               ; lines before an edge ends
f_mult          ds      1
f_last          ds      1               ; the last line
f_one           ds      1
f_fast          ds      1
f_off           ds      1               ; half a texel in these units: twice what a block may be off
f_block         ds      1               ; how long a line's first block may be
c_first         ds      1               ; the corners
c_end           ds      1               ; behind the last
s0_next         ds      1               ; the corner a side goes to, its line, which way round
s0_line         ds      1
s0_dir          ds      1
s1_next         ds      1
s1_line         ds      1
s1_dir          ds      1
f_dark          ds      1               ; twice the brightness from which on it is black
f_go            ds      1               ; the lines' way
F_KEPT          equ     *-f_vars

        org     l:$0060
p_at            ds      1               ; V, U: 6 bits and 18 of a fraction each
p_step          ds      1

        org     x:$0fc0
is_r7           ds      1               ; what the interrupt keeps
is_x0           ds      1
is_x1           ds      1
is_r3           ds      1
is_a0           ds      1
is_a1           ds      1
is_a2           ds      1
is_b0           ds      1               ; and what it keeps for textures
is_b1           ds      1
is_b2           ds      1
is_y0           ds      1
is_y1           ds      1
is_n7           ds      1
q_in            ds      1               ; the interrupt's: the slot it fills next
q_out           ds      1               ; ours
g_state         ds      1               ; where to go on
fifo_in         ds      1               ; the next word to write
fifo_was        ds      1               ; what it was before the last turn within a period
packet_end      ds      1               ; r4, when the host has read the last packet
f_kept          ds      F_KEPT          ; from slice to slice
gain_at         ds      1               ; the synthesiser's: what it kept in r4

; ==== hot: internal P, behind the synthesiser's stages ==========================================
;HOT
; places in L:BUF -> words of the page in X:BUF.  n7 = how many + 1; 7 cycles a texel
face_texels:
        move    #BUF,r3
        move    #BUF-2,r2
ft_utab:
        move    #>UTAB+32,r1            ; face_next
        move    #>PAGE,r0
        move    #>$000020,y1            ; >> 18
        move    l:(r3)+,x
        do      n7,ft_done
        mpy     x0,y1,a   a1,x:(r2)+
        mpy     x1,y1,b   a1,n1
        move    l:(r3)+,x
        move    y:(r1+n1),y0
ft_load:
        add     y0,b      x:(r0),a1     ; the face's page: face_begin
        move    b1,r0
ft_done:
        move    a1,x:(r2)+
        rts

; The same for a column that is not longer than the texture: r0 = its first texel, m0 = 63,
; a = 0 and a fraction, x = the step.  n7 = how many; 4 cycles a texel.  Leaves a for the next ones
face_column:
        move    #BUF-1,r2
        do      n7,fc_done
        add     x,a       a1,n0
        move    y0,x:(r2)+
fc_load:
        move    x:(r0+n0),y0
fc_done:
        move    y0,x:(r2)+
        rts

; words of the page at r3 -> pixels from y:(r5 + 1) on.  x1 = the first one's colours, n2 = from there
; to the second one's, and so on; n7 = pairs of them; 3.5 cycles a pixel.  Leaves r5 behind the last
face_shade:
        move    y:<f_mult,y0
        move    #>$0000ff,y1
        move    x:(r3)+,x0
        mpy     -x0,y0,a  x:(r3)+,x0
        and     y1,a
        add     x1,a      y:(r5),b
        do      n7,fs_done
        mpy     -x0,y0,a  a1,r2
        and     y1,a      x:(r3)+,x0    b,y:(r5)+
        add     x1,a      x:(r2),b
        mpy     -x0,y0,a  a1,r2
        and     y1,a      x:(r3)+,x0    b,y:(r5)+
        add     x1,a      x:(r2+n2),b
fs_done:
        move    b,y:(r5)+
        rts

; a / x0 -> a0; a is not negative and less than x0.  No REP: the host's words cannot wait so long
face_divide:
        andi    #$fe,ccr
        do      #24,fd_done
        div     x0,a
fd_done:
        rts

; ==== the rest: external P =======================================================================
;COLD
; Before the stream starts: nothing in the queue, one empty entry on its way to the host
faces_open:
        move    #>QUEUE,a
        move    a1,x:q_in
        move    a1,x:q_out
        move    #>FIFO,r5
        clr     a         #>C_ROW,x0
        move    a1,x:<stopped
        move    x0,y:(r5)+
        move    a1,y:(r5)+
        move    r5,x:packet_end
        move    a1,y:(r5)+
        move    r5,x:fifo_in
        move    #>FIFO,r4
        move    #>FIFO_SIZE-1,m4
        move    #>face_next,a
        move    a1,x:g_state
        rts

; ---- a message from the host: the receive interrupt ----------------------------------------------
; The host's interrupts go before the codec's, which can wait longer; so this lets both in again
face_message:
        bclr    #0,x:m_hcr
        andi    #$fc,mr
        move    r7,x:is_r7
        move    x0,x:is_x0
        move    a2,x:is_a2
        move    a1,x:is_a1
        move    a0,x:is_a0
        movep   x:m_hrx,x0
        jset    #M_FACE_BIT,x0,fm_face
        jset    #M_TEXELS_BIT,x0,fm_texels
        jset    #M_PERIOD_BIT,x0,fm_period
        jset    #M_POKE_BIT,x0,fm_poke
        move    x0,x:<stopped            ; M_STOP
fm_end:
        ori     #$03,mr
        move    x:is_a0,a0
        move    x:is_a1,a1
        move    x:is_a2,a2
        move    x:is_x0,x0
        move    x:is_r7,r7
        bset    #0,x:m_hcr
        rti

fm_face:
        move    x:q_in,r7
        do      x0,fm_face_done
        jclr    #0,x:m_hsr,*
        movep   x:m_hrx,x:(r7)+
fm_face_done:
        move    x:q_in,a
        move    #>QSLOT,x0
        add     x0,a
        move    #>QUEUE+QSLOTS*QSLOT,x0
        cmp     x0,a
        jne     fm_slot
        move    #>QUEUE,a
fm_slot:
        move    a1,x:q_in
        jmp     fm_end

fm_poke:
        jclr    #0,x:m_hsr,*
        movep   x:m_hrx,r7
        jset    #M_YPAGE_BIT,x0,fm_ypoke
        do      x0,fm_poke_done
        jclr    #0,x:m_hsr,*
        movep   x:m_hrx,x:(r7)+
fm_poke_done:
        jmp     fm_end
fm_ypoke:
        do      x0,fm_ypoke_done
        jclr    #0,x:m_hsr,*
        movep   x:m_hrx,y:(r7)+
fm_ypoke_done:
        jmp     fm_end

fm_texels:
        move    x1,x:is_x1
        move    y0,x:is_y0
        move    y1,x:is_y1
        move    b0,x:is_b0
        move    b1,x:is_b1
        move    b2,x:is_b2
        move    n7,x:is_n7
        jclr    #0,x:m_hsr,*
        movep   x:m_hrx,r7
        move    #>4095,m7
        move    #>64,n7
        jset    #0,x0,fm_byte1
        jset    #1,x0,fm_byte2
        move    #>$ff0000,y1
        move    #>$00ffff,x1
        jset    #M_YPAGE_BIT,x0,fm_y0
        do      #22,fm_x0_done
        jclr    #0,x:m_hsr,*
        movep   x:m_hrx,x0
        move    x0,a
        and     y1,a      x:(r7),b
        and     x1,b
        add     a,b
        move    b1,x:(r7)+n7
        move    #>$000080,y0            ; << 8
        mpy     x0,y0,a   #>$008000,y0
        move    a0,a
        and     y1,a      x:(r7),b
        and     x1,b
        add     a,b
        move    b1,x:(r7)+n7
        mpy     x0,y0,a                 ; << 16
        move    a0,a
        and     y1,a      x:(r7),b
        and     x1,b
        add     a,b
        move    b1,x:(r7)+n7
fm_x0_done:
        jmp     fm_row_end
fm_y0:
        do      #22,fm_y0_done
        jclr    #0,x:m_hsr,*
        movep   x:m_hrx,x0
        move    x0,a
        and     y1,a      y:(r7),b
        and     x1,b
        add     a,b
        move    b1,y:(r7)+n7
        move    #>$000080,y0            ; << 8
        mpy     x0,y0,a   #>$008000,y0
        move    a0,a
        and     y1,a      y:(r7),b
        and     x1,b
        add     a,b
        move    b1,y:(r7)+n7
        mpy     x0,y0,a                 ; << 16
        move    a0,a
        and     y1,a      y:(r7),b
        and     x1,b
        add     a,b
        move    b1,y:(r7)+n7
fm_y0_done:
        jmp     fm_row_end
fm_byte1:
        move    #>$00ff00,y1
        move    #>$ff00ff,x1
        jset    #M_YPAGE_BIT,x0,fm_y1
        do      #22,fm_x1_done
        jclr    #0,x:m_hsr,*
        movep   x:m_hrx,x0
        move    #>$008000,y0            ; >> 8
        mpy     x0,y0,a   #>$000080,y0
        and     y1,a      x:(r7),b
        and     x1,b
        add     a,b
        move    b1,x:(r7)+n7
        move    x0,a
        and     y1,a      x:(r7),b
        and     x1,b
        add     a,b
        move    b1,x:(r7)+n7
        mpy     x0,y0,a                 ; << 8
        move    a0,a
        and     y1,a      x:(r7),b
        and     x1,b
        add     a,b
        move    b1,x:(r7)+n7
fm_x1_done:
        jmp     fm_row_end
fm_y1:
        do      #22,fm_y1_done
        jclr    #0,x:m_hsr,*
        movep   x:m_hrx,x0
        move    #>$008000,y0            ; >> 8
        mpy     x0,y0,a   #>$000080,y0
        and     y1,a      y:(r7),b
        and     x1,b
        add     a,b
        move    b1,y:(r7)+n7
        move    x0,a
        and     y1,a      y:(r7),b
        and     x1,b
        add     a,b
        move    b1,y:(r7)+n7
        mpy     x0,y0,a                 ; << 8
        move    a0,a
        and     y1,a      y:(r7),b
        and     x1,b
        add     a,b
        move    b1,y:(r7)+n7
fm_y1_done:
        jmp     fm_row_end
fm_byte2:
        move    #>$0000ff,y1
        move    #>$ffff00,x1
        jset    #M_YPAGE_BIT,x0,fm_y2
        do      #22,fm_x2_done
        jclr    #0,x:m_hsr,*
        movep   x:m_hrx,x0
        move    #>$000080,y0            ; >> 16
        mpy     x0,y0,a   #>$008000,y0
        and     y1,a      x:(r7),b
        and     x1,b
        add     a,b
        move    b1,x:(r7)+n7
        mpy     x0,y0,a                 ; >> 8
        and     y1,a      x:(r7),b
        and     x1,b
        add     a,b
        move    b1,x:(r7)+n7
        move    x0,a
        and     y1,a      x:(r7),b
        and     x1,b
        add     a,b
        move    b1,x:(r7)+n7
fm_x2_done:
        jmp     fm_row_end
fm_y2:
        do      #22,fm_y2_done
        jclr    #0,x:m_hsr,*
        movep   x:m_hrx,x0
        move    #>$000080,y0            ; >> 16
        mpy     x0,y0,a   #>$008000,y0
        and     y1,a      y:(r7),b
        and     x1,b
        add     a,b
        move    b1,y:(r7)+n7
        mpy     x0,y0,a                 ; >> 8
        and     y1,a      y:(r7),b
        and     x1,b
        add     a,b
        move    b1,y:(r7)+n7
        move    x0,a
        and     y1,a      y:(r7),b
        and     x1,b
        add     a,b
        move    b1,y:(r7)+n7
fm_y2_done:
fm_row_end:
        move    #>-1,m7
        move    x:is_n7,n7
        move    x:is_b0,b0
        move    x:is_b1,b1
        move    x:is_b2,b2
        move    x:is_y1,y1
        move    x:is_y0,y0
        move    x:is_x1,x1
        jmp     fm_end

fm_period:
        bclr    #4,x:m_hcr              ; HF3
        move    x0,x:pending_pcm
        move    x:current_events,a
        move    #>EVENTS_SWAP,x0
        eor     x0,a
        move    a1,r7
        move    x:pending_pcm,a
        move    #>$000fff,x0
        and     x0,a
        move    a1,x:pending_count
        jeq     fm_events_done
        do      a1,fm_events_done
        jclr    #0,x:m_hsr,*
        movep   x:m_hrx,x:(r7)+
        jclr    #0,x:m_hsr,*
        movep   x:m_hrx,x:(r7)+
fm_events_done:
        move    x:pending_pcm,x0
        clr     a
        jclr    #M_PCM_BIT,x0,fm_no_pcm
        move    #>PCM_PENDING,r7
        do      #PCM_PER_PERIOD,fm_pcm_done
        jclr    #0,x:m_hsr,*
        movep   x:m_hrx,x:(r7)+
fm_pcm_done:
        move    #>1,a
fm_no_pcm:
        move    a1,x:pending_pcm
        move    #>2,a
        move    a1,x:early_state
        jmp     fm_end

; ---- packets -------------------------------------------------------------------------------------
; Whatever there is becomes a packet, if the host has read the last one.  Changes a, b, x0
packet_any:
        move    #>2,b
        jmp     packet_if
; if it is worth it
packet_some:
        move    #>PACKET,b
packet_if:
        move    r4,a
        move    x:packet_end,x0
        cmp     x0,a
        jne     pk_done
        move    r5,a
        sub     x0,a
        move    #>FIFO_SIZE-1,x0
        and     x0,a
        move    a1,a
        cmp     b,a
        jlt     pk_done
        move    #>C_END,x0
        clr     a
        move    x0,y:(r5)+
        move    a1,y:(r5)+
        move    a1,y:(r5)+
        move    #>C_ROW,x0
        move    x0,y:(r5)+
        move    a1,y:(r5)+
        move    r5,x:packet_end
        move    a1,y:(r5)+
        bchg    #3,x:m_hcr              ; HF2
pk_done:
        rts

; ---- a slice of work: whenever the synthesiser waits.  Changes all but r4, r6 -------------------
faces_slice:
        move    #f_kept,r0
        move    #<f_vars,r1
        do      #F_KEPT,sl_there
        move    x:(r0)+,x0
        move    x0,y:(r1)+
sl_there:
        move    #>WORK,a
        move    a1,x:<l_left
        move    #>FIFO_SIZE-1,m5
        move    x:fifo_in,r5
        move    x:g_state,r0
        nop
        jmp     (r0)
; a1 = where to go on
slice_end:
        move    a1,x:g_state
        move    r5,x:fifo_in
        move    #f_kept,r0
        move    #<f_vars,r1
        do      #F_KEPT,sl_kept
        move    y:(r1)+,x0
        move    x0,x:(r0)+
sl_kept:
        move    #>-1,m5
        rts

; ---- the next face -------------------------------------------------------------------------------
face_none:
        jsr     packet_any
        move    #>face_next,a
        jmp     slice_end
face_next:
        move    r4,a                    ; room for its end, at least
        move    r5,x0
        sub     x0,a      #>FIFO_SIZE-1,x0
        and     x0,a      #>30,x0
        move    a1,a
        cmp     x0,a
        jlt     face_none
        move    x:q_out,r1
        move    x:q_in,a
        move    r1,x0
        cmp     x0,a
        jeq     face_none
        jmp     face_setup              ; N -> x1, CORNERS -> r1
face_sides:
        move    r1,y:<c_first
; the first and the last line; S becomes the line as DOS rounds it
        move    r1,r2                   ; the first line's corner
        move    #<C_SIZE,n1
        move    #>$000200,y0            ; >> 14
        move    x:(r1),y1               ; the least S
        move    y1,b                    ; the greatest
        do      x1,fb_corners
        move    x:(r1),a
        cmp     y1,a
        jge     fb_later
        move    a1,y1
        move    r1,r2
fb_later:
        cmp     b,a
        tgt     a,b
        move    #>16,x0
        add     x0,a
        move    a1,x0
        mpy     x0,y0,a
        move    a1,x:(r1)+n1
fb_corners:
        move    r1,y:<c_end
        move    b1,x0
        mpy     x0,y0,a   #>VH-1,x0
        move    a1,a
        jclr    #W_COLUMN,x:<f_way,fb_rows
        move    #>VW-1,x0
fb_rows:
        cmp     x0,a
        tgt     x0,a
        move    a1,y:<f_last
; one side goes on to the next corners of the list and one goes back
        move    x:(r2),x0
        move    x0,x:<l_y
        move    r2,y:<at_on                ; on from here
        move    r2,y:<at_back                ; back from here
        move    r2,r1
        move    #<C_SIZE,n1
        jsr     corner_next
        move    x:(r2),a
        move    x:<l_y,x0
        cmp     x0,a
        jne     fb_1
        move    r2,y:<at_on
fb_1:
        move    #>-C_SIZE,n1
        jsr     corner_next
        move    x:(r2),a
        move    x:<l_y,x0
        cmp     x0,a
        jne     fb_2
        move    r1,y:<at_on
        move    r2,y:<at_back
fb_2:
        move    y:<at_on,r1
        move    y:<at_back,x1
        move    #>C_SIZE,y0
        move    #>-C_SIZE,y1
        jclr    #W_COLUMN,x:<f_way,fb_lines      ; columns begin at the side that goes on,
        move    y0,y:<s0_dir
        move    y1,y:<s1_dir
        move    x1,y:<s1_next
        jmp     fb_sides
fb_lines:                               ; lines at that which goes back
        move    y1,y:<s0_dir
        move    y0,y:<s1_dir
        move    r1,y:<s1_next
        move    x1,r1
fb_sides:
        jsr     side_0
        move    y:<s1_next,r1
        jsr     side_1

; ---- lines up to the next corner -----------------------------------------------------------------
face_run:
        move    y:<f_last,a
        move    x:<l_y,x0
        sub     x0,a      #>1,b
        jmi     face_done
        jeq     fr_lines
fr_side_0:
        move    y:<s0_line,a
        cmp     x0,a
        jgt     fr_side_1
        move    y:<s0_next,r1
        jsr     side_0
        move    x:<l_y,x0
        jmp     fr_side_0
fr_side_1:
        move    y:<s1_line,a
        cmp     x0,a
        jgt     fr_until
        move    y:<s1_next,r1
        jsr     side_1
        move    x:<l_y,x0
        jmp     fr_side_1
fr_until:
        move    y:<s0_line,b
        cmp     b,a
        tlt     a,b
        move    y:<f_last,a
        cmp     a,b       #>1,x1
        jlt     fr_count
        add     x1,a
        move    a1,b
fr_count:
        sub     x0,b
fr_lines:
        move    b1,y:<f_run
        jmp     face_line

face_done:
        move    #>C_DONE,x0
        clr     a
        move    x0,y:(r5)+
        move    a1,y:(r5)+
        move    a1,y:(r5)+
        move    x:q_out,a
        move    #>QSLOT,x0
        add     x0,a
        move    #>QUEUE+QSLOTS*QSLOT,x0
        cmp     x0,a
        jne     fd_slot
        move    #>QUEUE,a
fd_slot:
        move    a1,x:q_out
        move    x:<l_left,a
        tst     a
        jgt     face_next
        move    #>face_next,a
        jmp     slice_end

; the corner r1 + n1 -> r2, round the list
corner_next:
        lua     (r1)+n1,r2
        move    y:<c_end,x0
        move    r2,a
        cmp     x0,a      y:<c_first,x0
        jne     cn_1
        move    x0,r2
        rts
cn_1:
        cmp     x0,a
        jge     cn_2
        move    y:<c_end,r2
        move    #>-C_SIZE,n2
        nop
        move    (r2)+n2
cn_2:
        rts

; A side starts at the corner r1
side_1:
        move    y:<s1_dir,n1
        jsr     corner_next
        move    r2,y:<s1_next
        move    #EDGES+SIDE,r3
        move    x:(r2),x0
        move    x0,y:<s1_line
        jmp     side_go
side_0:
        move    y:<s0_dir,n1
        jsr     corner_next
        move    r2,y:<s0_next
        move    #EDGES,r3
        move    x:(r2),x0
        move    x0,y:<s0_line
side_go:
        move    x:(r2)+,a
        move    x:(r1)+,x0
        sub     x0,a      #>0,x0
        tmi     x0,a
        asl     a         #>RECIP,x0
        add     x0,a
        move    a1,r0
        nop
        move    y:(r0)+,y1
        move    y:(r0),y0
        do      #SIDE/2,sg_done         ; T, L, u / z, v / z, 1 / z
        move    x:(r2)+,a
        move    x:(r1)+,x0
        sub     x0,a      x0,y:<at_on
        jmi     sg_down
        move    a1,x1
        mpy     x1,y0,b                 ; the difference / lines, 46 bits of a fraction
        asl     b
        move    b1,x0
        mpy     x1,y1,a   #<0,x1
        add     x,a
        jmp     sg_store
sg_down:
        neg     a
        move    a1,x1
        mpy     x1,y0,b
        asl     b
        move    b1,x0
        mpy     x1,y1,a   #<0,x1
        add     x,a
        neg     a
sg_store:
        move    a10,l:(r3)+
        move    y:<at_on,a
        move    a10,l:(r3)+
sg_done:
        rts

; ---- one line -------------------------------------------------------------------------------------
; 1 / a1 -> y1, 23 bits.  Changes x0, r0
OVER    macro
        asl     a         #>RECIP,x0
        add     x0,a
        move    a1,r0
        nop
        move    y:(r0),y1
        endm

line_full:                              ; the host has to read first
        jsr     packet_any
line_yield:
        move    #>face_line,a
        jmp     slice_end
face_line:
        move    x:<l_left,a
        tst     a
        jle     line_yield
        move    r4,a
        move    r5,x0
        sub     x0,a      #>FIFO_SIZE-1,x0
        and     x0,a      #>VW+24,x0    ; the longest line, its entry, the face's end, the packet's
        move    a1,a
        cmp     x0,a      #>FIFO_SIZE-PACKET,x0
        jlt     line_full
        cmp     x0,a
        jslt    packet_some
; the edges here, and at the next line
        move    #EDGES,r0
        move    #<v_t0,r1
        move    #>$000200,y0            ; >> 14
        do      #SIDE,fl_edges
        move    l:(r0)+,x
        move    l:(r0),a
        add     x,a       a1,y:(r1)+
        move    a10,l:(r0)+
fl_edges:
        move    y:<v_t0,x0
        mpy     x0,y0,a   y:<v_t1,x0
        mpy     x0,y0,b   a1,x1
        move    b1,b
        jclr    #W_COLUMN,x:<f_way,fl_rows
; a column: one point more at both ends
        move    x1,a
        move    #>1,x1
        sub     x1,a      #>VH-1,y1
        jpl     fl_top
        clr     a
fl_top:
        add     x1,b      a1,x1
        cmp     y1,b      x:<l_y,x0
        tgt     y1,b
        sub     x1,b      #>160,y0
        jmi     line_next
        move    b1,y:<l_wide
        move    y1,a
        sub     x1,a      b1,r0
        move    a1,y1
        mpy     y0,y1,a   x1,b          ; its place
        move    a0,a
        add     x0,a      (r0)+
        add     x0,b      r0,y:<l_points
        move    a1,x0
        move    b1,y:<l_first
        move    y:<l_points,a
        move    #>31,x1
        and     x1,a      #>$040000,y0
        asl     a         #>C_COL,b
        asl     a         y:<l_points,y1
        sub     a,b
        move    b1,y:(r5)+
        mpy     y1,y0,a                 ; >> 5
        move    a1,y:(r5)+
        move    x0,y:(r5)+
        jmp     fl_light
fl_rows:
        sub     x1,b      x:<l_y,x0
        jmi     line_next
        move    b1,y:<l_wide
        move    b1,r0
        move    x1,b
        add     x0,b      (r0)+
        move    r0,y:<l_points
        move    b1,y:<l_first
        move    #>160,y0
        mpy     x0,y0,a   #>(VH-1)*320,b
        move    a0,x0
        sub     x0,b      y:<l_points,a
        add     x1,b      #>15,x0
        and     x0,a      #>$080000,y0
        asl     a         b1,x0
        asl     a         #>C_ROW,b
        sub     a,b       y:<l_points,y1
        move    b1,y:(r5)+
        mpy     y1,y0,a                 ; >> 4
        move    a1,y:(r5)+
        move    x0,y:(r5)+
; the brightness
fl_light:
        move    x:<l_left,a
        sub     y1,a      #>64,x0       ; a line costs something, too
        sub     x0,a      #>$000020,y0  ; >> 18
        move    a1,x:<l_left
        move    y:<v_l0,x0
        mpy     x0,y0,a   y:<v_l1,x0
        mpy     x0,y0,b   a1,x1
        move    b1,b
        sub     x1,b      #>LIGHTS,a
        move    b1,y:<l_rem
        jclr    #0,y:<l_first,fl_even
        move    #>LIGHTS+64,a
fl_even:
        add     x1,a      y:<l_rem,b
        add     x1,a
        tst     b         a1,y:<l_light
        jne     fl_change
        move    y:<f_dark,x0            ; as dark as can be from end to end?
        tfr     x1,a
        cmp     x0,a
        jge     fl_black
fl_texture:
        move    y:<f_go,r0
        nop
        jmp     (r0)

; z is the same along the line
way_flat:
        jsr     line_z
        move    y:<v_uz0,x0
        mpyr    x0,y0,a   y:<v_uz1,x0
        tmi     x1,a
        mpyr    x0,y0,a   a1,y:<q_u0
        tmi     x1,a
        move    y:<v_vz0,x0
        mpyr    x0,y0,a   a1,y:<q_u1
        tmi     x1,a
        move    y:<v_vz1,x0
        mpyr    x0,y0,a   a1,y:<q_v0
        tmi     x1,a
        move    a1,y:<q_v1
        jmp     line_even
; without regard to z: what the corners have are the places
way_plain:
        move    y:<v_uz0,x0
        move    x0,y:<q_u0
        move    y:<v_vz0,x0
        move    x0,y:<q_v0
        move    y:<v_uz1,x0
        move    x0,y:<q_u1
        move    y:<v_vz1,x0
        move    x0,y:<q_v1
; even steps from end to end, 64 points at a time
line_even:
        move    y:<l_wide,a
        OVER
        jsr     even_steps
le_chunk:
        jsr     chunk_size
        move    #BUF,r3
        do      n7,le_places
        add     x,a       a10,l:(r3)+
le_places:
        move    a10,l:p_at
        move    x,l:p_step
        lua     (r7)+,n7
        jsr     face_texels
        jsr     chunk_colours
        jeq     line_next
        move    l:p_at,a
        move    l:p_step,x
        jmp     le_chunk

; a column: u and z are the same
way_wall:
        jsr     line_z
        move    y:<v_uz0,x0
        mpyr    x0,y0,a   y:<v_vz0,x0
        tmi     x1,a
        mpyr    x0,y0,a   a1,y:<q_u0
        tmi     x1,a
        move    y:<v_vz1,x0
        mpyr    x0,y0,b   a1,y:<q_v0
        tmi     x1,b
        sub     a,b       b1,y:<q_v1
        move    y:<f_fast,x0
        cmpm    x0,b      y:<l_wide,a
        jgt     ww_long
        OVER                            ; not longer than the texture
        move    b1,x0
        mpy     x0,y1,b   x:<f_k,n0
        move    x:<f_c,y0
        move    y:<q_v0,x1
        do      n0,ww_step
        asl     b
ww_step:
        mpy     x1,y0,a   y:<q_u0,x1    ; places: v
        move    a0,x0
        mpy     x1,y0,a   #>$000020,y0  ; and u
        move    a0,x1
        mpy     x1,y0,a   b1,x1         ; >> 18
        move    a1,n1
ww_utab:
        move    #>UTAB+32,r1            ; face_next
        mpy     x1,y0,b                 ; the step: texels, 24 bits of a fraction
        mpy     x0,y0,a   y:(r1+n1),x0  ; the first texel, and its fraction
        add     x0,a      b0,x0
        move    b1,x1
        move    a1,y:<q_base
        move    #<0,a1
lw_chunk:
        jsr     chunk_size
        move    y:<q_base,r0
        move    #<63,m0
        jsr     face_column
        move    #>-1,m0
        move    a10,l:p_at
        move    x,l:p_step
        jsr     chunk_colours
        jeq     line_next
        move    l:p_at,a
        move    l:p_step,x
        jmp     lw_chunk
ww_long:
        move    y:<q_u0,x0
        move    x0,y:<q_u1
        jmp     line_even

; z changes along the line: right at the ends of blocks, straight between them.  In the middle of a
; block that is off by du * dz' / (2 * (z'0 + z'1)), with z' = 1 / z: at most a quarter of a texel or
; half a point, or the block gets half as long, down to 2 points as in the original.  Nearer to the
; eye they grow again
way_deep:
        jsr     line_z
        move    y:<v_uz0,x0
        mpyr    x0,y0,a   y:<v_vz0,x0
        tmi     x1,a
        mpyr    x0,y0,a   a1,y:<q_u0
        tmi     x1,a
        move    a1,y:<q_v0
        move    y:<l_wide,a
        OVER
        move    y1,y:<d_over
        move    #<v_uz0,r0
        move    #<v_uz1,r1
        move    y:<v_iz0,x0
        do      #3,wd_differences       ; v_...1 is now what they add to v_...0
        move    y:(r0)+,x1
        move    y:(r1),a
        sub     x1,a
        move    a1,y:(r1)+
wd_differences:
        move    x0,y:<d_iz
        move    y:<f_block,x0
        move    x0,y:<d_block
        move    y:<l_points,x0
        move    x0,y:<d_left
wd_go:
        jsr     chunk_size
        move    #BUF,r3
wd_next:
        move    y:<d_left,a
        move    y:<d_block,b
        cmp     b,a
        tlt     a,b
        sub     b,a       b1,n7
        move    a1,y:<d_rest
        move    b1,r2
        jne     wd_whole
        move    (r2)-                   ; the last ones: as far as the line's end
        move    #>$7fffff,y1
        jmp     wd_end
wd_whole:
        move    y:<l_wide,b
        sub     a,b       #>1,x0
        add     x0,b      y:<d_over,y1
        move    b1,x1
        mpy     x1,y1,a   x1,y:<d_at
        asr     a         #>$7fffff,x0
        move    a0,a
        tst     a                       ; all of it: 128 / 128 would be -1
        tmi     x0,a
        move    a1,y1
wd_end:                                 ; that far along the line
        move    y:<v_uz1,x0
        move    y:<v_uz0,a
        macr    x0,y1,a   y:<v_vz1,x0
        move    y:<v_vz0,b
        macr    x0,y1,b   a1,y:<d_uz
        move    y:<v_iz1,x0
        move    y:<v_iz0,a
        macr    x0,y1,a   b1,y:<d_vz
        move    a1,y:<d_ize
        move    a1,x0
        jsr     line_over
        move    y:<d_uz,x0
        mpyr    x0,y0,a   y:<d_vz,x0
        tmi     x1,a
        mpyr    x0,y0,a   a1,y:<q_u1
        tmi     x1,a
        move    y:<q_v0,x0
        sub     x0,a      a1,y:<q_v1
        abs     a         y:<q_u1,b
        move    y:<q_u0,x0
        sub     x0,b      y:<d_iz,x0
        abs     b         y:<d_ize,y1
        cmp     b,a       y:<f_off,y0
        tlt     b,a
        mpy     x0,y0,b   a1,x1         ; the greater of |du| and |dv|
        mac     y1,y0,b
        tfr     y1,a
        sub     x0,a
        abs     a
        move    a1,y1
        mpy     x1,y1,a   #>2,x0
        cmp     b,a
        jle     wd_good
        move    y:<d_block,x1           ; half a point off is not to be seen either: dz' * points < z'0 + z'1
        mpy     x1,y1,a   #>1,x0
        move    y:<d_iz,y0
        mpy     x0,y0,b   y:<d_ize,y0
        mac     x0,y0,b
        cmp     b,a       x1,a
        jle     wd_take
        asr     a         #>1,x0
        cmp     x0,a
        jle     wd_take
        move    a1,y:<d_block
        jmp     wd_next
wd_good:                                ; an eighth of that: the next one can be twice as long, if
        asl     a                       ; it starts where such a block can
        asl     a
        asl     a
        cmp     b,a       #>64,x0
        jgt     wd_take
        move    y:<d_block,a
        cmp     x0,a      #>1,x0
        jge     wd_take
        asl     a
        move    a1,x1
        sub     x0,a      y:<d_at,x0
        and     x0,a
        jne     wd_take
        move    x1,y:<d_block
wd_take:
        move    y:<d_iz,a
        move    y:<v_iz0,x0
        cmp     x0,a      y:<d_block,x0
        jne     wd_steps
        move    x0,y:<f_block           ; the next line starts with that
wd_steps:
        move    r2,a
        OVER
        jsr     even_steps
        do      n7,wd_places
        add     x,a       a10,l:(r3)+
wd_places:
        move    y:<q_u1,x0
        move    x0,y:<q_u0
        move    y:<q_v1,x0
        move    x0,y:<q_v0
        move    y:<d_ize,x0
        move    x0,y:<d_iz
        move    y:<d_rest,a             ; more in this chunk?
        move    y:<l_points,x0
        cmp     x0,a      a1,y:<d_left
        move    y:<l_chunk,r7
        jgt     wd_next
        lua     (r7)+,n7
        jsr     face_texels
        jsr     chunk_colours
        jne     wd_go

; ---- on to the next line
line_next:
        move    x:<l_y,r0
        move    y:<f_run,b
        move    #>1,x0
        sub     x0,b      (r0)+
        move    r0,x:<l_y
        move    b1,y:<f_run
        jne     face_line
        jmp     face_run

; nothing but black: the entry is there, and it is all
fl_black:
        move    (r5)-
        move    (r5)-
        move    (r5)-
        move    #>C_BLACK,x0
        move    y:(r5),a
        add     x0,a
        move    a1,y:(r5)+
        move    (r5)+
        move    (r5)+
        jmp     line_next

; ---- the brightness changes in this line: where first, and how far apart after that.  It changes
; half as much as from end to end: the original adds the step for one point after every other one
; (DOS: 0xDE5F, 0xDE8F, 0xDC6C, 0xE705)
fl_change:
        move    y:<v_l1,a
        move    y:<v_l0,x0
        sub     x0,a      x0,b
        jmi     fl_down
        asr     a
        move    a1,y:<l_span
        move    #>2,x1
        move    x1,y:<l_dir
        move    #>$03ffff,x1
        and     x1,b      #>$040000,a
        sub     b,a                     ; up to the next one
        move    a1,x1
        jmp     fl_where
fl_down:
        neg     a         #>-2,x1
        asr     a
        move    a1,y:<l_span
        move    x1,y:<l_dir
        move    y:<l_rem,a
        neg     a         #>$03ffff,x1
        and     x1,b      a1,y:<l_rem
        move    b1,x1
fl_where:
        move    y:<l_wide,x0
        move    #>$004000,y0
        mpy     x0,y0,a   y:<l_span,x0
        move    a0,y0
        move    a0,y:<l_scale
        mpy     x1,y0,a
        cmp     x0,a
        jge     fl_never                ; behind the line's end
        jsr     face_divide
        move    a0,y:<l_pos
        move    a0,x0
        move    #>$000100,y0            ; >> 15
        mpy     x0,y0,a   #>1,x0
        add     x0,a      y:<l_rem,b
        cmp     x0,b      a1,y:<l_run
        jle     fl_texture
        move    #>$040000,x1
        move    y:<l_scale,y0
        mpy     x1,y0,a   y:<l_span,x0
        cmp     x0,a      #>$7f0000,y1
        jge     fl_once
        jsr     face_divide
        move    a0,b
        cmp     y1,b                    ; with the last one's fraction it has to fit, too
        tgt     y1,b
        move    b1,y1
fl_once:
        move    y1,y:<l_step
        jmp     fl_texture
fl_never:
        clr     a
        move    a1,y:<l_rem
        jmp     fl_texture

; ---- parts of a line -------------------------------------------------------------------------------
; 2^-s / (1 / z) -> y0, 0 -> x1.  Changes a and x0
line_z:
        move    y:<v_iz0,x0
line_over:                              ; 1 / z in x0
        move    y:<f_one,a
        jsr     face_divide
        move    a0,y0
        move    #<0,x1
        rts

; from q_u0, q_v0 to q_u1, q_v1 with y1 = 1 / points between: a = the first place, x = the step.
; Changes b, y0, n0
even_steps:
        move    y:<q_u0,x1
        move    y:<q_u1,a
        sub     x1,a      x:<f_c,y0
        mpy     x1,y0,b   a1,x0
        mpy     x0,y1,a   y:<q_v0,x1
        move    b0,y:<q_at
        move    y:<q_v1,b
        sub     x1,b      x:<f_k,n0
        move    b1,x0
        mpy     x0,y1,b
        do      n0,es_shift
        asl     a
        asl     b
es_shift:
        move    a1,x0
        mpy     x1,y0,a   b1,x1
        move    a0,a1
        move    y:<q_at,a0
        rts

; the next points, 64 at most: a chunk.  Taken off l_points -> l_chunk, r7, n7.  Changes b and y0
chunk_size:
        move    y:<l_points,b
        move    #>64,y0
        sub     y0,b      y0,r7
        jgt     cs_more
        add     y0,b
        move    b1,r7
        clr     b
cs_more:
        move    b1,y:<l_points
        move    r7,y:<l_chunk
        move    r7,n7
        rts

; Colours for l_chunk texels in X:BUF.  Not equal: there are more points in the line
chunk_colours:
        move    y:<l_light,r1
        move    y:<l_rem,b
        tst     b         #<BUF,r3
        jne     cc_changes
        move    y:<l_chunk,a
        move    #>1,x0
        add     x0,a      y:(r1)+,x1
        asr     a         (r5)-
        move    a1,n7
        move    y:(r1),n2
        jsr     face_shade
        jclr    #0,y:<l_chunk,cc_done
        move    (r5)-                   ; one too many
cc_done:
        move    y:<l_points,a
        tst     a
        rts
cc_changes:
        move    r3,y:<l_buf
cc_run:
        move    y:<l_run,x0
        move    y:<l_chunk,a
        cmp     x0,a      y:<l_light,r1
        tgt     x0,a
        tst     a         #>1,x0
        jeq     cc_next
        add     x0,a      a1,y:<l_n
        asr     a         y:(r1)+,x1
        move    a1,n7
        move    y:(r1),n2
        move    y:<l_buf,r3
        move    (r5)-
        jsr     face_shade
        move    y:<l_n,x0
        move    y:<l_buf,a
        add     x0,a      y:<l_run,b
        sub     x0,b      a1,y:<l_buf
        move    y:<l_chunk,a
        sub     x0,a      b1,y:<l_run
        move    a1,y:<l_chunk
        jclr    #0,y:<l_n,cc_pairs
        move    y:<l_light,a
        move    #>64,x0
        eor     x0,a      (r5)-
        move    a1,y:<l_light
cc_pairs:
        tst     b
        jne     cc_same
cc_next:                                ; the next brightness
        move    y:<l_light,a
        move    y:<l_dir,x0
        add     x0,a      y:<l_rem,b
        move    a1,y:<l_light
        move    #>1,x0
        sub     x0,b      #>VW+1,x0
        move    b1,y:<l_rem
        jeq     cc_until
        move    y:<l_pos,a
        move    #>$007fff,x0
        and     x0,a      y:<l_step,x0
        add     x0,a      #>$000100,y0
        move    a1,x0
        mpy     x0,y0,a   a1,y:<l_pos
        move    a1,x0
cc_until:
        move    x0,y:<l_run
cc_same:
        move    y:<l_chunk,a
        tst     a
        jne     cc_run
        jmp     cc_done

load_x:
        add     y0,b      x:(r0),a1
        move    x:(r0+n0),y0
load_y:
        add     y0,b      y:(r0),a1
        move    y:(r0+n0),y0

; ---- a face as the engine has it ------------------------------------------------------------------
; Turns u and v round, cuts off what is outside the view, and finds the corners on the screen and
; their brightness.  r1 = the face in the queue.  DOS: 0xE345 with 0xDA46, 0xE1D0 and 0xE4A0
scr_hx          equ     SCREEN          ; half the view's width and height, 14 bits of a fraction
scr_hy          equ     SCREEN+1
scr_cx          equ     SCREEN+2        ; its middle
scr_cy          equ     SCREEN+3
scr_la          equ     SCREEN+4        ; the light: 16 * [0x64C], 2^15 * [0x650], 2^15 * [0x64E]
scr_lb          equ     SCREEN+5
scr_lc          equ     SCREEN+6

k_n             equ     v_t0            ; corners
k_flags         equ     v_l0
k_masks         equ     v_uz0
k_or            equ     v_vz0           ; all bits of |x|, |y|, |z|
k_umax          equ     v_iz0
k_vmax          equ     v_t1
k_out           equ     v_l1            ; not 0: something is outside
k_other         equ     v_uz1           ; not 0: not all y are the same
k_zmin          equ     v_vz1
k_zmax          equ     v_iz1
k_x             equ     l_points
k_y             equ     l_wide
k_z             equ     l_first
k_u             equ     l_chunk
k_v             equ     l_light
k_first         equ     l_rem           ; the first y
k_shift         equ     l_run           ; 23 - bits of the fraction of x, y and z
k_unit          equ     l_dir           ; half a 1 with them
k_e             equ     l_pos
k_side          equ     l_step          ; 0: the side is at z = -x or -y, else at x or y
k_was           equ     l_span          ; how far inside the corner before is
k_is            equ     l_scale
k_prev          equ     l_buf
k_count         equ     l_n
k_least         equ     q_u0            ; the least 1 / z
k_s             equ     q_v0

        org     p:$2800
; no face
queue_poke:
        move    x:(r1)+,x0              ; R_POKE + how many
        move    #>$ff,a
        and     x0,a      x:(r1)+,r2
        do      a1,qp_done
        move    x:(r1)+,x0
        move    x0,x:(r2)+
qp_done:
        jmp     face_done
queue_cycle:
        move    (r1)+
        move    #>TURNS,r2
        move    #>$ff0000,y1            ; there is a texture, too: no row of one may come in between
qc_alone:
        bclr    #0,x:m_hcr
        nop
        nop
        nop
        nop
        jset    #0,x:m_hcr,qc_alone     ; a message came just then
        do      #24,qc_done
        move    x:(r1)+,x1
        move    y:(r2)+,a
        tst     a
        jeq     qc_none
        do      a1,qc_none
        move    y:(r2)+,r3
        nop
        move    x:(r3),a
        and     y1,a
        add     x1,a
        move    a1,x:(r3)
qc_none:
        nop
qc_done:
        bset    #0,x:m_hcr
        jmp     face_done
face_setup:
        jset    #R_POKE_BIT,x:(r1),queue_poke
        jset    #R_CYCLE_BIT,x:(r1),queue_cycle
        move    x:<l_left,a             ; as much work as so many pixels
        move    #>250,x0
        sub     x0,a
        move    a1,x:<l_left
        move    x:(r1)+,x0              ; R_N
        move    #>$ff,a
        and     x0,a
        move    x0,y:<k_flags
        move    a1,y:<k_n
        move    #>255,a                 ; more than there is
        jclr    #R_DARK_BIT,x0,fs_glows
        move    #>30,a
fs_glows:
        move    a1,y:<f_dark
        move    x:(r1)+,a               ; R_UTAB
        tst     a         #>load_x,r0
        jpl     fs_page
        move    #>load_y,r0
fs_page:
        move    #>ft_load,r2
        movem   p:(r0)+,x0
        nop                             ; the host reads the last face meanwhile, and between one of its words
        movem   x0,p:(r2)               ; and the next are four instructions: with the longest one after the
        nop                             ; other it was faster than its words
        move    #>fc_load,r2
        movem   p:(r0)+,x0
        nop
        movem   x0,p:(r2)
        nop
        move    #>$000fff,x0
        and     x0,a
        move    #>ft_utab+1,r2
        move    #>ww_utab+1,r0
        movem   a1,p:(r2)
        nop
        movem   a1,p:(r0)
        nop
        move    x:(r1)+,x0              ; R_MULT
        move    x0,y:<f_mult
        move    x:(r1)+,x0              ; R_MASKS
        move    x0,y:<k_masks
; the corners: DOS has the first one last
        move    y:<k_n,x0
        move    #>K_SIZE,y0
        mpy     x0,y0,a
        asr     a
        move    a0,a
        move    #>CLIPA-K_SIZE,x0
        add     x0,a
        move    a1,r2
        move    #>-2*K_SIZE+1,n2
        clr     a
        move    a1,y:<k_or
        move    a1,y:<k_umax
        move    a1,y:<k_vmax
        move    a1,y:<k_out
        move    a1,y:<k_other
        move    #>$7fffff,x0
        move    x0,y:<k_zmin
        move    #>$800000,x0
        move    x0,y:<k_zmax
        move    #>$0000ff,y0
        move    #>$ffff00,y1
        move    (r1)+
        move    x:(r1)-,a
        and     y1,a
        move    a1,y:<k_first
        do      y:<k_n,fs_fetched
        move    x:(r1)+,x0              ; x, u
        tfr     x0,a
        and     y1,a
        move    a1,x:(r2)+
        abs     a
        move    a,y:<k_x                ; |x|
        tfr     x0,a
        and     y0,a
        move    a1,a
        move    a1,y:<k_u
        move    y:<k_umax,x1
        cmp     x1,a
        tlt     x1,a
        move    a1,y:<k_umax
        move    x:(r1)+,x0              ; y, v
        tfr     x0,a
        and     y1,a      y:<k_first,x1
        move    a1,x:(r2)+
        cmp     x1,a
        jeq     fs_same
        move    #>1,x1
        move    x1,y:<k_other
fs_same:
        abs     a
        move    a,y:<k_y
        tfr     x0,a
        and     y0,a
        move    a1,y:<k_v
        move    x:(r1)+,x0              ; z, v
        tfr     x0,a
        and     y1,a      y:<k_x,x1
        move    a1,x:(r2)+
        cmp     x1,a      y:<k_y,x1     ; |x| < z, |y| < z?
        jle     fs_out
        cmp     x1,a
        jgt     fs_in
fs_out:
        move    #>1,x1
        move    x1,y:<k_out
fs_in:
        move    y:<k_zmin,x1
        cmp     x1,a      y:<k_zmax,x1
        jge     fs_notmin
        move    a1,y:<k_zmin
fs_notmin:
        cmp     x1,a
        jle     fs_notmax
        move    a1,y:<k_zmax
fs_notmax:
        abs     a
        move    a,b
        move    y:<k_x,x1
        or      x1,b      y:<k_y,x1
        or      x1,b      y:<k_or,x1
        or      x1,b
        move    b1,y:<k_or
        tfr     x0,a      y:<k_u,x1
        and     y0,a      x1,x:(r2)+
        move    a1,x0
        move    #>$000080,x1            ; << 8
        mpy     x0,x1,a   y:<k_v,x1
        move    a0,a
        add     x1,a      y:<k_vmax,x1
        move    a1,x:(r2)+n2
        cmp     x1,a
        tlt     x1,a
        move    a1,y:<k_vmax
fs_fetched:
; how many bits of a fraction: all is below a half
        move    #>16,r7
        move    #>$000040,b
        move    y:<k_or,a
        move    #>$400000,x0
        do      #14,fs_bits
        cmp     x0,a
        jge     fs_full
        asl     a         (r7)-
        asl     b
fs_full:
        nop
fs_bits:
        move    r7,y:<k_shift
        move    b1,y:<k_unit
; u becomes (a multiple of the width) - u - .5, v likewise
        move    y:<k_masks,x0
        move    #>$0000ff,a
        and     x0,a      y:<k_umax,x1
        or      x1,a      #>$008000,y0
        move    a1,y:<k_umax
        mpy     x0,y0,b   y:<k_vmax,x1
        move    b1,b
        or      x1,b
        move    b1,y:<k_vmax
        cmp     b,a
        tlt     b,a
        move    #>64,x0
        move    #>0,r7
        move    #>$004000,b
        do      #9,fs_scale
        cmp     x0,a
        jlt     fs_below
        asr     a         (r7)+
        asr     b
fs_below:
        nop
fs_scale:
        move    r7,y:<k_e
        move    b1,x1
        move    y:<k_unit,y1
        move    #>CLIPA,r1
        do      y:<k_n,fs_scaled
        move    x:(r1),x0
        mpy     x0,y0,a
        move    a1,x0
        mpy     x0,y1,a
        move    a0,x:(r1)+
        move    x:(r1),x0
        mpy     x0,y0,a
        move    a1,x0
        mpy     x0,y1,a
        move    a0,x:(r1)+
        move    x:(r1),x0
        mpy     x0,y0,a
        move    a1,x0
        mpy     x0,y1,a
        move    a0,x:(r1)+
        move    y:<k_umax,a
        move    x:(r1),x0
        sub     x0,a      #>1,x0
        asl     a
        add     x0,a
        move    a1,x0
        mpy     x0,x1,a
        move    a0,x:(r1)+
        move    y:<k_vmax,a
        move    x:(r1),x0
        sub     x0,a      #>1,x0
        asl     a
        add     x0,a
        move    a1,x0
        mpy     x0,x1,a
        move    a0,x:(r1)+
fs_scaled:
; which way DOS draws it: 0xE432
        clr     b         #>way_flat,r0
        move    y:<k_other,a
        tst     a
        jeq     fs_way                  ; floors and ceilings: lines
        move    #>way_wall,r0
        move    #>1<<W_COLUMN,b
        move    y:<k_flags,x0
        jset    #8,x0,fs_way
        move    #>way_deep,r0
        move    #>1<<W_DEEP,b
        move    y:<k_zmin,a
        tst     a         #>$000200,x0
        jmi     fs_way
        asl     a
        add     x0,a      y:<k_zmax,x0
        cmp     x0,a
        jlt     fs_way
        move    #>way_plain,r0
        move    #>1<<W_PLAIN,b
fs_way:
        move    r0,y:<f_go
        move    b1,x:<f_way
; the four sides
        move    y:<k_out,a
        tst     a
        jeq     fs_inside
        clr     a
        move    a1,y:<k_side            ; z + x
        move    #>CLIPA,r1
        move    #>CLIPB,r2
        move    #>K_X,n0
        move    #>cl_plus,r7
        jsr     clip
        move    #>1,x0
        move    x0,y:<k_side            ; z - x
        move    #>CLIPB,r1
        move    #>CLIPA,r2
        move    #>cl_minus,r7
        jsr     clip
        move    #>CLIPA,r1              ; z - y
        move    #>CLIPB,r2
        move    #>K_Y,n0
        jsr     clip
        clr     a
        move    a1,y:<k_side            ; z + y
        move    #>CLIPB,r1
        move    #>CLIPA,r2
        move    #>cl_plus,r7
        jsr     clip
fs_inside:
        move    y:<k_n,a
        move    #>3,x0
        cmp     x0,a      #>CLIPA+K_Z,r1
        jlt     face_done
; the least z: 1 / z is that over z
        move    #>K_SIZE,n1
        move    x:(r1),a
        do      y:<k_n,fs_least
        move    x:(r1)+n1,x0
        cmp     x0,a
        tgt     x0,a
fs_least:
        move    a1,y:<k_zmin
        move    y:<k_unit,x0
        move    #>$010000,y0            ; >> 7
        mpy     x0,y0,b
        cmp     b,a       #>$7fffff,x0  ; 1 / 256 is too near
        jle     face_done
        move    x0,y:<k_least
        move    #>CLIPA,r1
        move    #>CORNERS,r2
        do      y:<k_n,fs_placed
        move    x:(r1)+,x0
        move    x0,y:<k_x
        move    x:(r1)+,x0
        move    x0,y:<k_y
        move    x:(r1)+,x0
        move    x0,y:<k_z
        move    y:<k_x,b                ; the place on the screen
        jsr     over_z
        move    x:scr_hx,y0
        mpy     y1,y0,a
        tst     b         x:scr_cx,x0
        jpl     fs_right
        neg     a
fs_right:
        add     x0,a
        move    a1,y:<k_u
        move    y:<k_y,b
        jsr     over_z
        move    x:scr_hy,y0
        mpy     y1,y0,a
        tst     b         x:scr_cy,x0
        jpl     fs_up
        neg     a
fs_up:
        add     x0,a      y:<k_u,b      ; a: S, b: T
        move    #>VH<<14,x0
        move    #>VW<<14,x1
        jclr    #W_COLUMN,x:<f_way,fs_lines
        move    a1,x1
        move    b1,a
        move    x1,b
        move    #>VW<<14,x0
        move    #>VH<<14,x1
fs_lines:
        move    #>2,y0                  ; 1 / z is cut off: what is a whole line in DOS shall be one here
        add     y0,a
        cmp     x0,a      #<0,x0
        jlt     fs_s_low
        move    #>VH<<14,a              ; not beyond the last line or column
        jclr    #W_COLUMN,x:<f_way,fs_s_low
        move    #>VW<<14,a
fs_s_low:
        tst     a
        tmi     x0,a
        move    a1,x:(r2)+              ; C_S
        move    #>16,x0                 ; T: rounded, but never beyond the border
        add     x0,b      #>$80,x0
        cmp     x0,b
        tlt     x0,b
        move    x1,a
        move    #>$c0,x0
        sub     x0,a
        cmp     a,b
        tgt     a,b
        move    b1,x:(r2)+              ; C_T
        jsr     light
        move    a1,x:(r2)+              ; C_L
        jclr    #W_PLAIN,x:<f_way,fs_over
        move    x:(r1)+,x0
        move    x0,x:(r2)+
        move    x:(r1)+,x0
        move    x0,x:(r2)+
        clr     a
        move    a1,x:(r2)+
        jmp     fs_next
fs_over:
        move    y:<k_zmin,b
        jsr     over_z                  ; 1 / z
        tfr     y1,a      #>$000420,x0  ; never less than 2^-13
        cmp     x0,a
        tlt     x0,a
        move    a1,x1
        move    y:<k_least,x0
        cmp     x0,a
        tgt     x0,a
        move    a1,y:<k_least
        move    x:(r1)+,y0
        mpy     x1,y0,a   x:(r1)+,y0
        move    a1,x:(r2)+              ; C_UZ
        mpy     x1,y0,a
        move    a1,x:(r2)+              ; C_VZ
        move    x1,x:(r2)+              ; C_IZ
fs_next:
        nop
fs_placed:
; 1 / z is above 2^-s
        move    #>0,r7
        move    #>$7fffff,y1
        jset    #W_PLAIN,x:<f_way,fs_s
        move    y:<k_least,x0
        move    #>$ffe000,y0            ; - 2^-10
        tfr     x0,a
        mac     x0,y0,a   #>$400000,b
        move    #>1,r7
        do      #12,fs_ones
        cmp     b,a
        jge     fs_one
        asr     b         (r7)+
fs_one:
        nop
fs_ones:
        move    b1,y1
fs_s:
        move    y1,y:<f_one
        move    r7,a
        move    y:<k_e,x0
        add     x0,a      #>2,x0
        add     x0,a      #>1,x0
        move    a1,x:<f_k
        sub     x0,a
        move    a1,x1
        move    #>1,a
        move    #>$7e0000,b
        do      x1,fs_shifts
        asl     a
        asr     b
fs_shifts:
        move    a1,x:<f_c
        move    b1,y:<f_fast
        move    b1,x0
        move    #>$010000,y0            ; >> 7
        mpyr    x0,y0,b   #>64,x0
        move    x0,y:<f_block
        move    b1,y:<f_off
        move    y:<k_n,x1
        move    #>CORNERS,r1
        jmp     face_sides

; |b| / k_z -> y1, 1 less a little if they are the same.  Keeps b, x1
over_z:
        move    y:<k_z,x0
        tfr     b,a
        abs     a
over:
        cmp     x0,a
        jge     ov_one
        andi    #$fe,ccr
        do      #24,ov_done
        div     x0,a
ov_done:
        move    a0,y1
        rts
ov_one:
        move    #>$7fffff,y1
        rts

; twice the brightness -> a1: the corner's distance times one number and two others added
light:
        move    y:<k_x,x0
        mpy     x0,x0,b   y:<k_y,x0
        mac     x0,x0,b   y:<k_z,x0
        mac     x0,x0,b   #>$400000,y0
        move    #>0,y1
        do      #20,li_root
        tfr     y1,a
        add     y0,a
        move    a1,x0
        mpy     x0,x0,a
        cmp     b,a
        jgt     li_less
        move    x0,y1
li_less:
        move    y0,a
        lsr     a
        move    a1,y0
li_root:
        move    x:scr_la,x0
        mpy     x0,y1,a   #>$400000,x0  ; 128: enough
        do      y:<k_shift,li_shift
        asl     a
        cmp     x0,a
        tgt     x0,a
li_shift:
        move    x:scr_lb,x0
        add     x0,a      #>0,x0
        tmi     x0,a
        move    x:scr_lc,x0
        add     x0,a      #>$078000,x0
        tmi     x0,a
        cmp     x0,a
        tgt     x0,a
        asl     a
        asl     a
        asl     a
        asl     a
        rts

; How far the corner r0 is inside, -> a.  Changes x0, r3
cl_plus:
        move    r0,r3
        move    x:(r0+n0),x0
        move    x:(r3+n3),a
        add     x0,a
        rts
cl_minus:
        move    r0,r3
        move    x:(r0+n0),x0
        move    x:(r3+n3),a
        sub     x0,a
        rts

; One side: the corners from r1 on to r2 and on
clip:
        move    #>K_Z,n3
        move    #>K_SIZE,n1
        move    y:<k_n,a
        tst     a         a1,x0
        jeq     cl_rts
        move    #>K_SIZE,y0
        mpy     x0,y0,a   r1,x1
        asr     a
        move    a0,a
        add     x1,a      #>K_SIZE,x0
        sub     x0,a
        move    a1,r0                   ; the one before the first
        move    a1,y:<k_prev
        clr     a
        move    a1,y:<k_count
        jsr     (r7)
        move    a1,y:<k_was
        do      y:<k_n,cl_done
        move    r1,r0
        nop
        jsr     (r7)
        move    a1,y:<k_is
        tst     a         y:<k_was,b
        jle     cl_outside
        tst     b
        jgt     cl_keep
        move    r1,r0                   ; it comes in
        move    y:<k_prev,r3
        jsr     cl_cross
cl_keep:
        move    r1,r0
        move    y:<k_count,a
        move    #>1,x0
        add     x0,a      x:(r0)+,x0
        move    a1,y:<k_count
        move    x0,x:(r2)+
        move    x:(r0)+,x0
        move    x0,x:(r2)+
        move    x:(r0)+,x0
        move    x0,x:(r2)+
        move    x:(r0)+,x0
        move    x0,x:(r2)+
        move    x:(r0)+,x0
        move    x0,x:(r2)+
        jmp     cl_next
cl_outside:
        tst     b
        jle     cl_next
        tfr     b,a       a1,b          ; it goes out
        move    y:<k_prev,r0
        move    r1,r3
        jsr     cl_cross
cl_next:
        move    r1,y:<k_prev
        move    y:<k_is,x0
        move    x0,y:<k_was
        move    (r1)+n1
cl_done:
        move    y:<k_count,x0
        move    x0,y:<k_n
cl_rts:
        rts

; The new corner between r0, a inside, and r3, -b outside, to r2
cl_cross:
        sub     a,b
        neg     b
        asr     b
        asr     a         b1,x0
        jsr     over
        do      #2,cx_place
        move    x:(r0)+,a
        move    x:(r3)+,b
        sub     a,b
        move    b1,x0
        macr    x0,y1,a
        move    a1,x:(r2)+
cx_place:
        move    #>-2,n2                 ; z is what the side says, as in DOS
        nop
        move    (r2)+n2
        move    n0,n2
        nop
        move    x:(r2+n2),a
        move    (r2)+
        move    (r2)+
        move    y:<k_side,b
        tst     b
        jne     cx_side
        neg     a
cx_side:
        move    a1,x:(r2)+
        move    (r0)+
        move    (r3)+
        do      #2,cx_texel
        move    x:(r0)+,a
        move    x:(r3)+,b
        sub     a,b
        move    b1,x0
        macr    x0,y1,a
        move    a1,x:(r2)+
cx_texel:
        move    y:<k_count,a
        move    #>1,x0
        add     x0,a
        move    a1,y:<k_count
        rts
