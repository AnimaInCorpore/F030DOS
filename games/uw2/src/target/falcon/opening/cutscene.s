; The cutscene player and its script.  Target: MC68030; record: opening.md#player
;
; A script entry is a time, a command and its arguments, little-endian words.
; Only full-screen scenes play here; the ones in the game's window are the
; game's.

; Argument n of a command: ARG n,register.  a3 = the arguments.
        macro   ARG
        LE      \1*2(a3),\2
        endm

; DOS: cutscene_play 0x82B35; record: opening.md#player
; d0 = number
cutscene_play:
        TAP     10,d0
        move.l  d3,-(sp)
        move.w  d0,d3
        move.w  d0,playing
        moveq   #3,d0
        bsr     font_load
        add.w   #$c00,d3
        move.w  d3,string_block
        bsr     cursor_hide
        bsr.s   cutscene_run
        moveq   #1,d0
        bsr     font_load
        move.l  (sp)+,d3
        bra     cursor_show

; DOS: cutscene_run 0x828E3; record: opening.md#player
cutscene_run:
        TAP     11,playing,#0,#$c7,#$140,#$c8
        moveq   #0,d0
        bsr     poll
        clr.w   pan_x
        move.w  #$c7,pan_y
        moveq   #0,d0
        bsr     cuts_path
        lea     cuts_name,a0
        bsr     file_load
        tst.l   d0
        beq     .none
        move.l  d0,script_memory
        move.l  d0,script
        bsr     reset_clip
        move.w  #-1,scene_in            ; 0x8117D
        move.w  #-2,scene_out
        clr.w   line_count
        clr.w   resume
        clr.w   pause_at
        clr.w   pause_for
        clr.w   repeat
        clr.w   pan_count
        sf      scene_split
        sf      skipping
        sf      key_seen
        sf      pause_held
        st      running
        st      more
        st      escape
        lea     pal,a0
        lea     scene_pal,a1
        move.w  #768/4-1,d0
.copy   move.l  (a0)+,(a1)+
        dbra    d0,.copy
        lea     scene_pal,a0
        moveq   #2,d0
        bsr     fade_out
        move.w  #1,next_chunk
.chunk  tst.b   more
        beq.s   .end
        move.w  next_chunk,d0
        move.w  d0,this_chunk
        addq.w  #1,next_chunk
        bsr     cuts_path
        bsr     chunk_play
        bsr     morph_finish
        bra.s   .chunk
.end    move.l  script_memory,a0
        bsr     file_free
        cmp.w   #-2,scene_out
        beq.s   .black
        lea     scene_pal,a0
        moveq   #2,d0
        bsr     fade_out
.black  bsr     reset_clip
        move.w  #WIDTH,split_width      ; 0x83118
        move.w  #-1,band_top
        move.w  #WIDTH,d0
        move.w  #HEIGHT,d1
        moveq   #-1,d2
        bsr     split
        moveq   #0,d0
        move.w  #$c7,d1
        bsr     pan
        bsr     clip_full
        bra     reset_clip
.none   rts

; DOS: cuts_build_filename 0x811FC; record: opening.md#player
; `cuts_name` for chunk d0 of the scene that plays.
cuts_path:
        lea     cuts_digits+3,a0
        move.w  playing,d1
        moveq   #2,d2
        bsr.s   .octal
        lea     cuts_digits+7,a0        ; ".N" between
        move.w  d0,d1
        moveq   #1,d2
.octal  move.w  d1,-(sp)
        and.b   #7,d1
        add.b   #"0",d1
        move.b  d1,-(a0)
        move.w  (sp)+,d1
        lsr.w   #3,d1
        dbra    d2,.octal
        rts

; DOS: 0x82637; record: opening.md#player
chunk_play:
        movem.l d3-d5/a3-a4,-(sp)
        TAP     12
        clr.l   morph_last              ; 0x82D60(1)
        move.w  #$3e5,d0
        bsr     script_run
        lea     cuts_name,a0
        bsr     file_load
        move.l  d0,chunk
        bne.s   .there
        sf      more
        bra     .done
.there  move.l  d0,a3
        lea     $80(a3),a0
        lea     cycle_state,a1
        moveq   #CYCLES-1,d0
.cycle  LE      (a0),d1
        move.w  d1,(a1)+                ; last
        LE      2(a0),d1
        lsr.w   #8,d1
        and.w   #$3f,d1
        move.w  d1,(a1)+                ; rate
        moveq   #0,d1
        move.b  6(a0),d1
        move.w  d1,(a1)+                ; from
        move.b  7(a0),d1
        move.w  d1,(a1)+                ; to
        addq.l  #8,a0
        dbra    d0,.cycle
        lea     $100(a3),a0             ; 0x80638
        lea     scene_pal,a1
        move.w  #255,d0
.entry  move.b  2(a0),d1
        lsr.b   #2,d1
        move.b  d1,(a1)+
        move.b  1(a0),d1
        lsr.b   #2,d1
        move.b  d1,(a1)+
        move.b  (a0),d1
        lsr.b   #2,d1
        move.b  d1,(a1)+
        addq.l  #4,a0
        dbra    d0,.entry
        clr.w   frame
        sf      key_seen
        st      running
        tst.w   repeat
        bne.s   .pages
        moveq   #0,d0
        bsr     script_run
; Pages lie in the file in any order; each has the number of its first record.
.pages  LE      6(a3),d4                ; pages
        moveq   #-1,d3                  ; the last one's first record
        bra.s   .left
.page   tst.b   running
        beq.s   .played
        tst.b   more
        beq.s   .played
        lea     $500(a3),a0             ; 0x8041D
        move.l  a3,a1
        add.l   #$b00,a1
        moveq   #-1,d2                  ; nothing found: 0xFFFF
        LE      6(a3),d0
        bra.s   .try
.look   LE      (a0),d1
        cmp.w   d3,d1
        ble.s   .other
        cmp.w   d2,d1
        bhs.s   .other
        move.w  d1,d2
        move.l  a1,a4
        LE      2(a0),d5
.other  addq.l  #6,a0
        add.l   #$10000,a1
.try    dbra    d0,.look
        move.w  d2,d3
        move.l  a4,a0
        move.w  d5,d0
        move.w  d4,d1                   ; 0: the last page
        bsr     page_play
        tst.w   d0
        bne.s   .played
.left   dbra    d4,.page
.played tst.w   repeat
        bne.s   .free
        sf      key_seen                ; 0x825EB
        sf      skipping
        st      running
        st      escape
        clr.w   pause_for
        clr.w   pan_count
        clr.w   pause_at
        clr.w   resume
        clr.w   line_count
        sf      pause_held
        move.w  #$3e7,d0
        bsr     script_run
        cmp.w   #-2,scene_out
        bne.s   .free
        bsr     reset_clip
.free   move.l  chunk,a0
        bsr     file_free
.done   movem.l (sp)+,d3-d5/a3-a4
        rts

; DOS: 0x820C9; record: opening.md#player
; a0 = page, d0 = its records, d1 = 0 for the last page.  Returns 1 to repeat.
page_play:
        TAP     13
        movem.l d3-d7/a3-a5,-(sp)
        move.l  chunk,a1
        move.w  d0,d6
        lea     8(a0),a5                ; sizes of the records
        lea     (a5,d6.w*2),a4          ; the records
        tst.w   d1
        bne.s   .records
        tst.b   $1a(a1)
        beq.s   .records
        subq.w  #1,d6                   ; the last one leads back to the first picture
.records
        LE      $44(a1),d1              ; pictures a second
        move.l  #256,d0
        divu.w  d1,d0
        moveq   #0,d5
        move.w  d0,d5                   ; ticks for one
        move.l  ticks,d7
        move.l  d7,page_tick
        clr.w   pause_for
        clr.w   pause_at
        sf      key_seen
        clr.w   record
.record move.w  record,d0
        cmp.w   d6,d0
        bge     .played
        tst.b   running
        beq     .played
        tst.b   more
        beq     .played
        LE      (a5,d0.w*2),d4          ; its size
        bsr     first_frame
        beq.s   .pan
        bsr     page_flip
        bsr     reset_clip
.pan    tst.b   skipping
        bne     .drawn
        tst.w   pan_count
        beq.s   .draw
        bsr     pan_step
.draw   tst.w   d4
        beq     .drawn
        cmp.w   #4,d4
        beq     .drawn
        lea     2(a4),a3
        tst.b   1(a4)
        beq.s   .body
        LE      2(a4),d0
        addq.w  #1,d0
        and.w   #$fffe,d0
        lea     4(a4),a3
        add.w   d0,a3
.body   bsr     two_pages
        sne     d3
        beq.s   .kind
        bsr     page_flip
.kind   move.w  pan_x,d0
        and.w   #3,d0
        move.w  #$c7,d1
        move.w  #HEIGHT-1,d2
        sub.w   band_top,d2
        lea     2(a3),a0
        cmp.b   #1,(a3)
        beq.s   .delta
        tst.b   (a3)
        bne.s   .shown
        movem.l d3-d5,-(sp)
        move.w  #WIDTH,d3
        moveq   #0,d4
        moveq   #0,d5
        bsr     blit
        movem.l (sp)+,d3-d5
        bra.s   .shown
.delta  tst.b   d3
        beq.s   .one
        movem.l d0-d2/a0,-(sp)
        bsr     page_copy
        movem.l (sp)+,d0-d2/a0
.one    bsr     delta_draw
.shown  tst.b   d3
        beq.s   .drawn
        bsr     page_show
        bsr     page_flip
.drawn  bsr     first_frame
        beq.s   .next
        bsr     page_show
        lea     scene_pal,a0
        bsr     pal_set_all
        bsr     page_flip
.next   move.w  d4,d0
        and.l   #$ffff,d0
        add.l   d0,a4
        addq.w  #1,frame
        bsr     service
        moveq   #1,d0
        bsr     poll
        tst.w   repeat
        bne.s   .wait
        move.w  frame,d0
        bsr     script_run
.wait   tst.b   skipping
        bne.s   .waited
        move.l  ticks,d7
        move.l  d7,d0
        sub.l   page_tick,d0
        cmp.l   d5,d0
        bge.s   .due
        bsr     service
        moveq   #1,d0
        bsr     poll
        bra.s   .wait
.due    TAP     62,d7
        tst.w   line_count
        beq.s   .pause
        bsr     subtitle
        clr.w   line_count
.pause  tst.w   pause_for
        beq.s   .waited
        move.w  pause_at,d0
        cmp.w   frame,d0
        bne.s   .waited
        bsr     pause
.waited move.w  frame,d0
        cmp.w   resume,d0
        bne.s   .again
        clr.w   resume
        sf      skipping
.again  tst.w   repeat
        beq.s   .tick
        cmp.w   repeat_at,d0
        bne.s   .tick
        subq.w  #1,repeat
        move.w  this_chunk,next_chunk
        moveq   #1,d0
        bra.s   .out
.tick   move.l  d7,page_tick
        addq.w  #1,record
        bra     .record
.played moveq   #0,d0
.out    movem.l (sp)+,d3-d7/a3-a5
        rts

; The scene's first picture, not over a split screen: ne.
first_frame:
        tst.b   scene_split
        bne.s   .no
        tst.w   frame
        bne.s   .no
        cmp.w   #-2,scene_out
        sgt     d0
        tst.b   d0
        rts
.no     moveq   #0,d0
        rts

; Whether pictures are drawn on the page that is not shown: ne.
two_pages:
        cmp.w   #-1,band_top
        bne.s   .no
        tst.b   scene_split
        bne.s   .no
        bsr.s   first_frame
        seq     d0
        tst.b   d0
        rts
.no     moveq   #0,d0
        rts

; DOS: 0x808FE; record: opening.md#player
pan_step:
        lea     pan_ways(pc),a0
        move.w  pan_way,d0
        lea     (a0,d0.w*4),a0
        move.w  frame,d1
        addq.w  #1,d1
        muls.w  pan_by,d1
        move.w  d1,d0
        muls.w  (a0)+,d0
        muls.w  (a0),d1
        add.w   pan_from_x,d0
        add.w   pan_from_y,d1
        move.w  d0,pan_x
        move.w  d1,pan_y
        bsr     pan
        subq.w  #1,pan_count
        rts
pan_ways:                               ; [105E], [1066]
        dc.w    0,1,1,0,0,-1,-1,0

; DOS: 0x81403; record: opening.md#player
pause:
        move.l  d3,-(sp)
        moveq   #-1,d3
.more   cmp.w   #-1,d3
        bne.s   .done
        tst.b   key_seen
        bne.s   .done
        move.l  ticks,d0
        sub.l   page_tick,d0
        lsr.l   #8,d0
        cmp.w   pause_for,d0
        bhs.s   .over
        moveq   #1,d0
        tst.b   pause_held
        beq.s   .poll
        moveq   #0,d0
.poll   bsr.s   poll
        move.w  d0,d3
        bsr     service
        bra.s   .more
.over   TAP     61,ticks+2
.done   move.l  (sp)+,d3
        rts

; DOS: 0x8124F; record: opening.md#player
; d0 = 0: only look.  Returns the event, or -1.
poll:
        movem.l d3-d4,-(sp)
        move.w  d0,d4
        moveq   #-1,d3
.more   bsr     event_pump
        cmp.w   #3,d0
        ble.s   .low
        move.w  d0,d3
        bra.s   .more
.low    tst.w   d0
        bmi.s   .got
        move.w  d0,d3
.got    tst.w   d4
        beq.s   .done
        cmp.w   #-1,d3
        beq.s   .skip
        cmp.w   #$1b,d3
        bne.s   .key
        tst.b   escape
        beq.s   .key
        cmp.w   #2,playing
        beq.s   .key
        sf      running
        sf      more
.key    st      key_seen
.skip   tst.b   skipping
        bne.s   .done
        tst.w   resume
        beq.s   .done
        tst.b   key_seen
        beq.s   .done
        st      skipping
        clr.w   repeat
.done   move.w  d3,d0
        movem.l (sp)+,d3-d4
        rts

; DOS: 0x8139B; record: opening.md#player
service:
        bsr.s   cycle_run
        move.l  ticks,d0
        move.l  d0,d1
        sub.l   service_tick,d1
        cmp.l   #8,d1
        blt.s   .none
        move.l  d0,service_tick
        TAP     63,d0
        bra     morph_run
.none   rts

; DOS: 0x806A4 (0x25EA9 turns the range); record: opening.md#cycle
cycle_run:
        movem.l d3-d4/a3,-(sp)
        lea     cycle_state,a3
        moveq   #CYCLES-1,d3
.cycle  move.w  2(a3),d2
        beq.s   .next
        move.l  #$38e,d0
        divu.w  d2,d0
        move.l  ticks,d1
        sub.w   (a3),d1
        cmp.w   d0,d1
        blo.s   .next
        move.w  4(a3),d0
        move.w  d0,d1
        add.w   d0,d0
        add.w   d1,d0
        lea     pal,a0
        add.w   d0,a0
        move.b  (a0)+,d0                ; the first entry goes to the end
        swap    d0
        move.b  (a0)+,d0
        lsl.w   #8,d0
        move.b  (a0)+,d0
        move.w  6(a3),d2
        sub.w   d1,d2                   ; entries but one
        move.w  d2,d4
        bra.s   .turned
.turn   move.b  (a0),-3(a0)
        move.b  1(a0),-2(a0)
        move.b  2(a0),-1(a0)
        addq.l  #3,a0
.turned dbra    d4,.turn
        move.b  d0,-1(a0)
        lsr.w   #8,d0
        move.b  d0,-2(a0)
        swap    d0
        move.b  d0,-3(a0)
        move.w  d2,d0
        addq.w  #1,d0
        bsr     dac_set
        move.l  ticks,d0
        move.w  d0,(a3)
.next   addq.l  #8,a3
        dbra    d3,.cycle
        movem.l (sp)+,d3-d4/a3
        rts

; The palettes that change into others: MORPHS of these.
        rsreset
MO_RATE         rs.w    1               ; 0: free
MO_STEPS        rs.w    1
MO_AT           rs.w    1
MO_REST         rs.w    1
MO_START        rs.w    1
MO_END          rs.w    1
MO_FROM         rs.b    768
MO_TO           rs.b    768
MO_SIZE         rs.b    0

; DOS: 0x82D60(0); record: opening.md#morph
; d0 = the tick; DOS reads the clock again here
morph_run:
        movem.l d3-d5/a3,-(sp)
        move.l  d0,d1
        moveq   #0,d0
        tst.l   morph_last
        beq.s   .first
        move.l  d1,d0
        sub.l   morph_last,d0
.first  move.l  d1,morph_last
        moveq   #7,d1
        and.w   d0,d1
        lsr.l   #3,d0
        add.w   morph_rest,d1
        cmp.w   #7,d1
        ble.s   .rest
        subq.w  #8,d1
        addq.l  #1,d0
.rest   move.w  d1,morph_rest
        move.l  d0,d4                   ; units of eight ticks
        lea     morphs,a3
        moveq   #MORPHS-1,d3
.morph  move.w  MO_RATE(a3),d1
        beq.s   .next
        move.w  MO_AT(a3),d5
        move.l  d4,d0
        divu.w  d1,d0
        add.w   d0,MO_AT(a3)
        swap    d0
        add.w   d0,MO_REST(a3)
        cmp.w   MO_REST(a3),d1
        bhi.s   .whole
        sub.w   d1,MO_REST(a3)
        addq.w  #1,MO_AT(a3)
.whole  move.w  MO_AT(a3),d0
        cmp.w   MO_STEPS(a3),d0
        blt.s   .on
        move.w  MO_STEPS(a3),d0
        bsr.s   morph_step
        clr.w   MO_RATE(a3)
        bra.s   .done
.on     cmp.w   d5,d0
        ble.s   .next
        bsr.s   morph_step
.next   lea     MO_SIZE(a3),a3
        dbra    d3,.morph
.done   movem.l (sp)+,d3-d5/a3
        rts

; DOS: 0x82FB1 (0x8303C); record: opening.md#morph
; a3 = the morph, d0 = steps done
morph_step:
        movem.l d3-d7/a4,-(sp)
        move.w  d0,d4
        move.w  MO_START(a3),d5
        move.w  MO_END(a3),d6
        sub.w   d5,d6                   ; entries
        move.w  d5,d0
        mulu.w  #3,d0
        lea     MO_FROM(a3),a0
        add.w   d0,a0
        lea     MO_TO(a3),a1
        add.w   d0,a1
        lea     scene_pal,a2
        add.w   d0,a2
        move.w  MO_STEPS(a3),d7
        move.w  d6,d3
        mulu.w  #3,d3
        subq.w  #1,d3
        moveq   #0,d0
        moveq   #0,d1
.byte   move.b  (a0)+,d0
        move.b  (a1)+,d1
        sub.w   d0,d1
        muls.w  d4,d1
        divs.w  d7,d1
        add.w   d0,d1
        move.b  d1,(a2)+
        moveq   #0,d1
        dbra    d3,.byte
        lea     scene_pal,a0
        move.w  d6,d0
        move.w  d5,d1
        bsr     pal_set_range
        movem.l (sp)+,d3-d7/a4
        rts

; DOS: 0x82F01; record: opening.md#morph
; d0 = rate, d1 = steps.  Returns a free one in a0.
morph_add:
        lea     morphs,a0
        moveq   #MORPHS-2,d2
.look   tst.w   MO_RATE(a0)
        beq.s   .free
        lea     MO_SIZE(a0),a0
        dbra    d2,.look
.free   move.w  d0,MO_RATE(a0)
        move.w  d1,MO_STEPS(a0)
        clr.w   MO_AT(a0)
        clr.w   MO_REST(a0)
        rts

; DOS: 0x82EB8; record: opening.md#morph
morph_finish:
        movem.l d3/a3,-(sp)
        lea     morphs,a3
        moveq   #MORPHS-1,d3
.morph  tst.w   MO_RATE(a3)
        beq.s   .next
        move.w  MO_STEPS(a3),d0
        bsr     morph_step
        clr.w   MO_RATE(a3)
.next   lea     MO_SIZE(a3),a3
        dbra    d3,.morph
        movem.l (sp)+,d3/a3
        rts

; DOS: 0x814CF; record: opening.md#player
; d0 = time
script_run:
        movem.l d3-d7/a3-a6,-(sp)
        move.w  d0,d7
.entry  move.l  script,a3
        LE      (a3)+,d0
        cmp.w   d7,d0
        bne.s   .done
        tst.w   repeat
        bne.s   .done
        LE      (a3)+,d0
        cmp.w   #$1d,d0
        bhs.s   .done
        ifd     TAP_ON
        move.w  d0,d6
        lea     tap_args,a0
        moveq   #3,d1
        move.l  a3,a1
.word   LE      (a1)+,d2
        move.w  d2,(a0)+
        dbra    d1,.word
        add.w   #32,d0
        move.w  d0,tap_id
        bsr     tap
        move.w  d6,d0
        endc
        lea     commands(pc),a0
        move.l  (a0,d0.w*4),a0
        jsr     (a0)
        lea     (a3,d0.w*2),a3          ; behind the arguments
        move.l  a3,script
        bra.s   .entry
.done   movem.l (sp)+,d3-d7/a3-a6
        rts

; DOS: the table at DGROUP 1074; record: opening.md#commands
; A command: a3 = its arguments (kept), d7 = the time; returns their number.
commands:
        dc.l    cmd_subtitle,cmd_1,cmd_2,cmd_pause,cmd_pause_before,cmd_chunk_end,cmd_scene_end
        dc.l    cmd_repeat,cmd_next,cmd_out,cmd_in,cmd_skip_to,cmd_escape,cmd_voice,cmd_pause_silent
        dc.l    cmd_15,cmd_colours,cmd_morph_range,cmd_18,cmd_morph,cmd_split,cmd_pan,cmd_lback
        dc.l    cmd_pan_frames,cmd_band,cmd_music,cmd_2_less,cmd_2_less,cmd_15

cmd_1:                                  ; 0x80BBD
        clr.w   line_count
cmd_15: moveq   #0,d0                   ; 0x80E7B
        rts
cmd_2:  moveq   #2,d0                   ; 0x80BCC
        rts
cmd_2_less:                             ; 0x80959, 0x8076E: there is no voice to wait for
        moveq   #1,d0
        rts
cmd_18: moveq   #4,d0                   ; 0x80F91
        rts

; DOS: 0x80D4A, a voice; without digital sound its subtitle; record: opening.md#commands
cmd_voice:
        ifd     TAP_ON
        ARG     0,d0
        ARG     1,d1
        endc
        TAP     32,d0,d1
        bsr.s   cmd_subtitle
        moveq   #3,d0
        rts

; DOS: 0x809A8; record: opening.md#commands
cmd_subtitle:
        tst.b   skipping
        bne.s   .done
        ARG     1,d0
        cmp.w   #-1,d0
        bne.s   .text
        clr.w   line_count
        bra.s   .done
.text   move.b  (a3),subtitle_colour
        bsr     string_get
        bsr     wrap
.done   moveq   #2,d0
        rts

; DOS: 0x80BD4, 0x80C01; record: opening.md#commands
cmd_pause_silent:
        bsr.s   cmd_pause
        moveq   #2,d0
        rts
cmd_pause:
        tst.b   skipping
        bne.s   .done
        sf      key_seen
        move.w  d7,pause_at
        ARG     0,d0
        move.w  d0,pause_for
.done   moveq   #1,d0
        rts

; DOS: 0x80C48; record: opening.md#commands
cmd_pause_before:
        tst.b   skipping
        bne.s   .done
        sf      key_seen
        ARG     0,d0
        move.w  d0,resume
        subq.w  #1,d0
        move.w  d0,pause_at
        ARG     1,d0
        move.w  d0,pause_for
.done   moveq   #2,d0
        rts

; DOS: 0x80C97, 0x80C89; record: opening.md#commands
cmd_scene_end:
        sf      more
cmd_chunk_end:
        sf      running
        moveq   #0,d0
        rts

; DOS: 0x80CAB; record: opening.md#commands
cmd_repeat:
        ARG     0,d0
        move.w  d0,repeat
        move.w  d7,repeat_at
        move.w  d7,d0
        addq.w  #1,d0
        move.w  d0,resume
        clr.w   pause_at
        sf      key_seen
        moveq   #1,d0
        rts

; DOS: 0x80CD9; record: opening.md#commands
cmd_next:
        ARG     1,d0
        move.w  d0,next_chunk
        moveq   #2,d0
        rts

; DOS: 0x80DBC, 0x808DD, 0x80836; record: opening.md#commands
cmd_out:
        cmp.w   #-2,scene_out
        ble.s   .set
        ARG     0,d0
        move.w  d0,scene_out
.set    tst.b   skipping
        bne.s   .done
        move.w  scene_out,d0
        bmi.s   .done
        lea     scene_pal,a0
        bsr     fade_out
        moveq   #1,d0
        bsr     poll
        sf      key_seen
        sf      skipping
        move.w  #-2,scene_out
        move.w  #-1,scene_in
.done   moveq   #1,d0
        rts

; DOS: 0x80DF0, 0x8088A, 0x807C5; record: opening.md#commands
cmd_in:
        cmp.w   #-2,scene_in
        ble.s   .set
        ARG     0,d0
        move.w  d0,scene_in
.set    moveq   #$1b,d0
        bsr.s   .band
        tst.b   skipping
        bne.s   .done
        tst.w   scene_in
        bmi.s   .none
        move.b  #$f0,d0
        bsr.s   .band
        move.w  scene_in,d0
        lea     scene_pal,a0
        bsr     fade_in
        moveq   #1,d0
        bsr     poll
        sf      key_seen
        sf      skipping
        move.w  #-2,scene_in
        move.w  #-1,scene_out
        bra.s   .done
.none   tst.w   frame
        bne.s   .done
        lea     scene_pal,a0
        bsr     pal_set_all
.done   moveq   #1,d0
        rts
.band   move.b  d0,fill
        moveq   #0,d0
        move.w  band_top,d1
        move.w  #$13f,d2
        moveq   #0,d3
        bra     rect_unclipped

; DOS: 0x80E24; record: opening.md#commands
cmd_skip_to:
        ARG     0,d0
        subq.w  #1,d0
        cmp.w   d0,d7
        beq.s   .done
        move.w  d0,resume
        clr.w   pause_at
        clr.w   pause_for
        st      key_seen
.done   moveq   #1,d0
        rts

; DOS: 0x80E5D; record: opening.md#commands
cmd_escape:
        btst    #0,(a3)
        sne     escape
        moveq   #1,d0
        rts

; DOS: 0x80E82; record: opening.md#commands
cmd_colours:
        ARG     0,d0
        mulu.w  #3,d0
        lea     scene_pal,a0
        add.w   d0,a0
        ARG     1,d1
        mulu.w  #3,d1
        lea     4(a3),a1
        move.w  d1,d0
        bra.s   .next
.byte   move.w  (a1)+,d2
        lsr.w   #8,d2
        move.b  d2,(a0)+
.next   dbra    d0,.byte
        move.w  d1,d0
        addq.w  #2,d0
        rts

; DOS: 0x80ED5; record: opening.md#commands
cmd_morph_range:
        ARG     0,d0
        ARG     1,d1
        bsr     morph_add
        ARG     2,d0
        move.w  d0,MO_START(a0)
        ARG     3,d1
        mulu.w  #3,d1
        move.w  d1,d3
        ARG     3,d2
        add.w   d0,d2
        move.w  d2,MO_END(a0)
        mulu.w  #3,d0
        lea     scene_pal,a1
        add.w   d0,a1
        lea     MO_FROM(a0),a2
        add.w   d0,a2
        lea     8(a3),a4
        bra.s   .next
.byte   move.b  (a1)+,(a2)+
        move.w  (a4)+,d2
        lsr.w   #8,d2
        move.b  d2,MO_TO-MO_FROM-1(a2)
.next   dbra    d1,.byte
        move.w  d3,d0
        addq.w  #4,d0
        rts

; DOS: 0x80F99; record: opening.md#commands
cmd_morph:
        ARG     1,d0
        ARG     2,d1
        bsr     morph_add
        clr.w   MO_START(a0)
        tst.b   transparent
        beq.s   .all
        addq.w  #1,MO_START(a0)
.all    move.w  #256,MO_END(a0)
        lea     scene_pal,a1
        lea     MO_FROM(a0),a2
        move.w  #768/4-1,d0
.copy   move.l  (a1)+,(a2)+
        dbra    d0,.copy
        move.l  a2,a1                   ; MO_TO
        ARG     0,d0
        bsr     pal_read
        moveq   #3,d0
        rts

; DOS: 0x81043, 0x83118; record: opening.md#commands
cmd_split:
        ARG     0,d0
        ARG     1,d1
        ARG     2,d2
        move.w  d0,split_width
        st      scene_split
        cmp.w   #$3e7,d2
        bne.s   .split
        moveq   #0,d2
        cmp.w   #WIDTH,d0
        bne.s   .split
        cmp.w   #HEIGHT,d1
        bne.s   .split
        sf      scene_split
.split  subq.w  #1,d2
        move.w  d2,band_top
        bsr     split
        moveq   #3,d0
        rts

; DOS: 0x810A7; record: opening.md#commands
cmd_pan:
        ARG     0,d0
        ARG     1,d1
        move.w  d0,pan_x
        move.w  d1,pan_y
        cmp.w   #$3e7,d1
        bne.s   .pan
        moveq   #-1,d1
.pan    bsr     pan
        moveq   #2,d0
        rts

; DOS: 0x81103; record: opening.md#commands
cmd_pan_frames:
        move.w  pan_x,pan_from_x
        move.w  pan_y,pan_from_y
        ARG     0,d0
        move.w  d0,pan_way
        ARG     1,d0
        move.w  d0,pan_by
        ARG     2,d0
        move.w  d0,pan_count
        moveq   #3,d0
        rts

; DOS: 0x80961; record: opening.md#commands
cmd_band:
        ARG     0,d0
        cmp.w   #$3e7,d0
        bne.s   .band
        moveq   #0,d0
.band   subq.w  #1,d0
        move.w  d0,band_top
        moveq   #1,d0
        rts

; DOS: 0x80982; record: opening.md#commands.  Music: not ported yet.
cmd_music:
        ifd     TAP_ON
        tst.w   (a3)
        beq.s   .none
        TAP     22
.none
        endc
        moveq   #1,d0
        rts

; DOS: 0x810E5, cutscene_load_lback 0x83150; record: opening.md#player
cmd_lback:
        ARG     0,d4                    ; x
        ARG     1,d5                    ; y
        ARG     2,d0
        TAP     15,d4,d5,d0
        move.w  d0,d1
        lea     lback_digits+3,a0
        moveq   #2,d2
.octal  moveq   #7,d3
        and.w   d1,d3
        add.b   #"0",d3
        move.b  d3,-(a0)
        lsr.w   #3,d1
        dbra    d2,.octal
        lea     lback_name,a0
        lea     picture,a1
        move.l  #WIDTH*HEIGHT,d0
        moveq   #0,d1
        bsr     file_read
        move.w  band_top,d6             ; the split, or 0
        bpl.s   .line
        moveq   #0,d6
.line   move.w  d5,d1
        bsr     .window
        lea     picture,a0
        move.w  #HEIGHT,d2
        tst.w   d6
        beq.s   .upper
        move.w  #HEIGHT-1,d2
        sub.w   d6,d2
.upper  movem.l d4-d5,-(sp)
        moveq   #0,d0
        move.w  #$c7,d1
        move.w  #WIDTH,d3
        moveq   #0,d4
        moveq   #0,d5
        bsr     blit
        movem.l (sp)+,d4-d5
        tst.w   d6
        beq.s   .done
        sf      clip_blits
        move.w  d5,d1
        sub.w   #$c7,d1
        add.w   d6,d1
        bsr.s   .window
        cmp.w   #$c7,clip_bottom
        beq.s   .done
        lea     picture,a0
        movem.l d4-d5,-(sp)
        moveq   #0,d0
        move.w  #$c7,d1
        move.w  #HEIGHT,d2
        move.w  #WIDTH,d3
        moveq   #0,d4
        move.w  #HEIGHT-1,d5
        sub.w   d6,d5
        bsr     blit
        movem.l (sp)+,d4-d5
.done   sf      clip_blits
        move.w  pan_x,d0
        move.w  pan_y,d1
        bsr     pan
        bsr     clip_full
        moveq   #3,d0
        rts
; Bring the part of the wide picture that begins at line d1 into the window,
; and clip to it.
.window move.w  d1,-(sp)
        move.w  d4,d0
        bsr     pan
        move.w  #$c7-1,d3
        sub.w   (sp)+,d3
        bpl.s   .bottom
        moveq   #0,d3
.bottom move.w  split_width,d2
        sub.w   d4,d2
        cmp.w   #WIDTH,d2
        blt.s   .right
        move.w  #WIDTH-1,d2
.right  moveq   #0,d0
        move.w  #$c7,d1
        st      clip_blits
        bra     set_clip
