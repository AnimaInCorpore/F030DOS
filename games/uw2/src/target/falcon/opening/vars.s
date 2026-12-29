; The opening's memory.  What DOS keeps in its segments 372C and 01A0 and in
; its data group has the DOS place beside it.

        data
        even
stride          dc.w    WIDTH/4         ; [36A8]
virtual_height  dc.w    HEIGHT          ; [2CDC]
split_line      dc.w    -1              ; [2CDA]
band_top        dc.w    -1              ; [1072]
clip_left       dc.w    0               ; [3DF4]
clip_top        dc.w    199             ; [3DF6]
clip_right      dc.w    319             ; [3DF8]
clip_bottom     dc.w    0               ; [3DFA]
cursor_x        dc.w    100             ; [268]
cursor_y        dc.w    100             ; [26A]
vga_stride      dc.w    WIDTH/4
vga_compare     dc.w    $3ff
dirty_first     dc.w    -1
strings_loaded  dc.w    -1
alternate       dc.b    1               ; [291]
                even
pals_name       dc.b    "DATA\PALS.DAT",0
strings_name    dc.b    "DATA\STRINGS.PAK",0
exe_name        dc.b    "UW2.EXE",0
ark_name        dc.b    "DATA\BYT.ARK",0
aux_name        dc.b    "DATA\ALLPALS.DAT",0
cursors_name    dc.b    "DATA\CURSORS.GR",0
buttons_name    dc.b    "DATA\OPBTN.GR",0
font_name       dc.b    "DATA\FONT"
font_path       dc.b    "12345678.SYS",0
cuts_name       dc.b    "CUTS\CS"
cuts_digits     dc.b    "000.N00",0
lback_name      dc.b    "CUTS\LBACK"
lback_digits    dc.b    "000.BYT",0
                even

ARK_HEAD        equ     256
CURSORS_MOST    equ     2048
BUTTONS_MOST    equ     25800
LINE_MOST       equ     256

        bss
        even
old_ssp         ds.l    1
old_base        ds.l    1
old_screen      ds.l    1
old_vbl         ds.l    1
old_acia        ds.l    1
old_timer       ds.l    1
old_mode        ds.w    1
old_iera        ds.b    1
old_imra        ds.b    1
old_bus         ds.b    1
                even
ticks           ds.l    1               ; [2148] points at it
retrace         ds.l    1
spent           ds.l    1               ; ticks that `update` took since the game last waited
retrace_part    ds.w    1
vbls            ds.w    1
packet          ds.w    1
ring_in         ds.w    1
ring_out        ds.w    1
mouse_x         ds.w    1
mouse_y         ds.w    1
mouse_keys      ds.b    1
packet_mouse    ds.b    1
base_new        ds.b    1
colours_new     ds.b    1
view_new        ds.b    1
composed        ds.b    1
dirty           ds.b    1
                even
base            ds.l    1
vram            ds.l    1
mirror          ds.l    1
pages           ds.l    1
page            ds.w    1
stride_rest     ds.w    1               ; `copy_lines`: from the end of a line to the next
lines_left      ds.w    1
band_age        ds.w    1               ; counts the changes of the lines under a split
band_blocks     ds.w    1               ; how many blocks they are
page_ages       ds.w    3               ; `band_age` when each of `pages` got them
dirty_last      ds.w    1
vga_start       ds.w    1
vga_shift       ds.w    1

below           ds.w    1               ; [36AA], the line under the first of
row             ds.w    HEIGHT          ; [36AC]
                ds.w    1
other           ds.w    HEIGHT          ; [3840]

fill            ds.b    1               ; [4110]
clip_blits      ds.b    1               ; [0DC4]
transparent     ds.b    1               ; [0DC5]
text_colour     ds.b    1               ; [2D3A]
cursor_drawn    ds.b    1               ; [26E]
                even
cursor_shown    ds.w    1               ; [26C]
cursor_w        ds.w    1               ; [238E]
cursor_h        ds.w    1               ; [2384]
cursor_ox       ds.w    1               ; [2300]
cursor_oy       ds.w    1               ; [2302]
font_height     ds.w    1
font_bytes      ds.w    1
font_width      ds.w    1
font_size       ds.w    1
string_block    ds.w    1               ; [3498]

; The cutscene player's
playing         ds.w    1               ; [5CE4]
split_width     ds.w    1               ; [5CE8]
pan_x           ds.w    1               ; [106E]
pan_y           ds.w    1               ; [1070]
script          ds.l    1               ; 01A0:1C
script_memory   ds.l    1
chunk           ds.l    1
page_tick       ds.l    1               ; 01A0:2C
service_tick    ds.l    1               ; 01A0:30
morph_last      ds.l    1               ; [10F2]
morph_rest      ds.w    1               ; [10F0]
frame           ds.w    1               ; 01A0:18
record          ds.w    1
; ... and its state block, with the offsets there
line_count      ds.w    1               ; 39
resume          ds.w    1               ; 3B
pause_at        ds.w    1               ; 3D
pause_for       ds.w    1               ; 3F
repeat          ds.w    1               ; 41
repeat_at       ds.w    1               ; 43
scene_in        ds.w    1               ; 47
scene_out       ds.w    1               ; 49
next_chunk      ds.w    1               ; 4B
this_chunk      ds.w    1               ; 4D
pan_from_x      ds.w    1               ; 51
pan_from_y      ds.w    1               ; 53
pan_way         ds.w    1               ; 55
pan_by          ds.w    1               ; 57
pan_count       ds.w    1               ; 59
scene_split     ds.b    1               ; 4F
subtitle_colour ds.b    1               ; 38
skipping        ds.b    1               ; 5B, bit 0
key_seen        ds.b    1               ; bit 1
running         ds.b    1               ; bit 2
more            ds.b    1               ; bit 3
escape          ds.b    1               ; bit 4
pause_held      ds.b    1               ; bit 7
                even

old_palette     ds.l    256
colours         ds.l    256
black           ds.b    768
pal             ds.b    768             ; [219C]
scratch         ds.b    768             ; [5E24]
scene_pal       ds.b    768
menu_pal        ds.b    768
sums            ds.w    768
cycle_state     ds.w    4*CYCLES
planes          ds.w    8
ring            ds.b    256
keys_down       ds.b    128             ; 60D8:01EB
exe_keys        ds.b    128
exe_kinds       ds.b    128
exe_fonts       ds.b    40
exe_buttons     ds.b    64
buttons         ds.b    4*BU_SIZE
font            ds.b    $3000
aux             ds.b    512
cursor_image    ds.b    1024
cursor_under    ds.b    1024
strings_head    ds.b    2048
string          ds.b    1024
lines           ds.b    6*LINE_MOST
map             ds.b    BLOCKS+64
ark_head        ds.b    ARK_HEAD
morphs          ds.b    MORPHS*MO_SIZE
strings         ds.b    STRINGS_MOST
packed          ds.b    24576
buttons_file    ds.b    BUTTONS_MOST
picture         ds.b    WIDTH*HEIGHT
                even
vram_space      ds.b    VRAM+1024+16
mirror_space    ds.b    VRAM+1024+16
page_space      ds.b    3*SHOWN+16
                ds.l    1024
stack_top       ds.l    1
