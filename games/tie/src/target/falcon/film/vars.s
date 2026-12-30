; The film player's memory.  In brackets: the place in Z_TIE__.EXE.

        data
        even
picture_free    dc.l    pictures
page            dc.w    1                       ; the one shown
logo_name       dc.b    "RESOURCE\LOGO.LFD",0
empire_name     dc.b    "RESOURCE\EMPIRE.LFD",0
menu_file       dc.b    "RESOURCE\MAINMENU.LFD",0
text_file       dc.b    "RESOURCE\TIETEXT0.LFD",0
film_name       dc.b    "logo_f",0,0
standard_name   dc.b    "standard"
menu_name       dc.b    "mainmenu"
font_name       dc.b    "font8",0,0,0
text_name       dc.b    "tietext0"
sign_name       dc.b    "DELTtitle",0,0,0
door_names      dc.b    "m-hang-dm-door-1m-door-2m-door-3"
                dc.b    "m-door-4m-door-5m-door-6m-door-7"
room_file       dc.b    "RESOURCE\BLUEPRNT.LFD",0
room_name       dc.b    "blueprnt"
small_name      dc.b    "font6",0,0,0
under_names     dc.b    "back",0,0,0,0,"back2",0,0,0,"blueroom"
room_names      dc.b    "bludoor",0,"bluexfrt","arrows",0,0,"projctr",0
set_names       dc.b    "SHIPSET1SHIPSET2"
set_files       dc.b    "SPECIES.LFD",0,"SPECIES2.LFD",0
lfd_end         dc.b    ".LFD"
empty_text      dc.b    0
resource_file   dc.b    "RESOURCE\"
resource_path   dc.b    "12345678.LFD",0,0
exe_name        dc.b    "Z_TIE__.EXE",0
no_game_text    dc.b    13,10,"This is not the TIECD folder of TIE Fighter's",13,10
                dc.b    "Collector's CD-ROM: LOGO, MAINMENU, EMPIRE",13,10
                dc.b    "and TIETEXT0.LFD of RESOURCE are needed.",13,10,0
                ifd     TAP_ON
tap_name        dc.b    "TAP.LOG",0
tap_end         dc.b    "TAP.END",0
                endc
                ifd     PACE_ON
pace_name       dc.b    "PACE.LOG",0
tap_end         dc.b    "TAP.END",0
                endc
                ifd     REPLAY
replay_name     dc.b    "INPUT.RAW",0
                endc
                ifd     ROOM_ON
room_input_name dc.b    "ROOM.RAW",0
                endc
                ifd     VIEWS_ON
views_name      dc.b    "VIEWS.RAW",0
                endc
                ifd     LIVE_ON
live_name       dc.b    "LIVE.RAW",0
                endc
                even

map_now         dc.l    dirty                   ; the groups that are made again
ship_loaded     dc.w    -1                      ; the one that ship_space and the labels have
title_box       dc.w    98,153,257,161          ; 0x6E768 ff.
rotate_box      dc.w    98,167,257,175
data_box        dc.w    VIEW_LEFT,0,VIEW_LEFT+VIEW_W,0
lamp            dc.w    LAMP,LAMP,LAMP
dsp_no_edge     dc.l    0,D_NO_POINT,$7fffff,0,0,0,0,0,D_FLAT,0 ; the same for the DSP
dsp_silent      dc.w    $100,0                  ; what is read if it does not answer: no line
no_edge         dc.l    0,-1,$7fffffff,-1,-1,0,0,0      ; a record: the scan is over

dsp_program     incbin  "ship.bin"              ; ship.asm, by work/ship_dsp.py
dsp_program_end
                even

LIST            equ     (GROUPS+2)*2
PICTURES_MOST   equ     256
FILM_SIZE       equ     film_end-film_now

        bss
        even
old_ssp         ds.l    1
old_screen      ds.l    1
old_base        ds.l    1
old_vbl         ds.l    1
old_timer       ds.l    1
old_mode        ds.w    1
old_iera        ds.b    1
old_imra        ds.b    1
files           ds.l    2*FILES                 ; begin and end of each
                ifd     REPLAY
replay          ds.l    2
room_replay     ds.l    2
                endc
                ifd     LIVE_ON
live            ds.l    2
live_menu       ds.w    1
                endc
ticks           ds.l    1                       ; [D2B84] + [FB650]
frame_mark      ds.l    1
retrace         ds.l    1
retrace_part    ds.w    1
tick_part       ds.w    1
base            ds.l    1
canvas          ds.l    1                       ; these four as video_init makes them
pages           ds.l    2
page_space      ds.l    1                       ; the one that `under` is
list_at         ds.l    1
clip            ds.w    2                       ; left and right
page_back       ds.l    1                       ; the page being drawn, its map
map_back        ds.l    1
frame           ds.w    1                       ; film +2E
late            ds.w    1                       ; frames without a picture
scene           ds.l    1                       ; menu_scene or room_scene
asked           ds.w    1
asked_image     ds.w    1                       ; [D3000]
asked_colour    ds.w    1                       ; [D3002]
image_steps     ds.w    1                       ; the transition [D2F54]: +2B, 0 if there is none
image_n         ds.w    1                       ; +29
colour_type     ds.w    1                       ; +2D, 0 if there is none
colour_n        ds.w    1                       ; +32
colour_steps    ds.w    1                       ; +34
image_inside    ds.b    1                       ; +27
base_new        ds.b    1
colours_new     ds.b    1
page_ready      ds.b    1
sort_new        ds.b    1                       ; [D2C20]
menu_on         ds.b    1
pointer_on      ds.b    1
pointer_new     ds.b    1                       ; it moved, or is to come or go
mouse_keys      ds.b    1                       ; bit 1 left, bit 0 right
mouse_seen      ds.b    1                       ; [D2BFA]: down since the last frame
mouse_up        ds.b    1                       ; [D2BFC], [D2BFE]: up since then
button_was      ds.b    1                       ; [D2BF8]
target_new      ds.b    1
catch_up        ds.b    1                       ; the scene keeps the time
                even
mouse_x         ds.w    1                       ; [D2BE6]
mouse_y         ds.w    1                       ; [D2BE8]
pressed         ds.w    2                       ; [D2BEA]: where it was down
old_mouse       ds.l    1
pointer_at      ds.l    1                       ; the first group under it, 0 if it is not shown
pointer_lines   ds.w    1
pointer_left    ds.w    1
pointer_masks   ds.w    2*POINTER_LINES         ; inside and rim
pointer_under   ds.b    POINTER_LINES*32
menu_next       ds.w    1                       ; [D2F48]: the state that was chosen
menu_chosen     ds.w    1                       ; an area's +1F
place_held      ds.l    1                       ; [D300C]
sign_place      ds.l    1                       ; +5C
sign_new        ds.b    1
                even
doors           ds.l    8                       ; [F5D98]
sign            ds.l    1                       ; [F5DC0], behind the doors: CHANGING
menu_changed    ds.w    1                       ; a bit for each of these nine
menu_before     ds.w    1                       ; and what changed on the other page
under           ds.l    1                       ; the background alone, as a page
font            ds.l    1                       ; the one in use, as F_WIDTHS ff.
font_glyphs     ds.l    1
font_first      ds.w    1
font_count      ds.w    1
font_height     ds.w    1
font_wide       ds.w    1
big_font        ds.b    FONT_SIZE               ; font8, font6
small_font      ds.b    FONT_SIZE
texts           ds.l    1
                ifd     REPLAY
replay_at       ds.l    1
replay_end      ds.l    1
                endc
current         ds.b    COLOURS                 ; [D2C4C]
old             ds.b    COLOURS                 ; [D2C50]
target          ds.b    COLOURS                 ; [D2C54]
dac             ds.b    COLOURS                 ; [D2C58]
black           ds.b    COLOURS                 ; the colour of a fade, +36
colours         ds.l    256
old_palette     ds.l    256
lines           ds.w    HEIGHT
film_now                                        ; what film_keep keeps
film_frames     ds.w    1                       ; film +2C
film_blocks     ds.w    1                       ; film +3C
actor_count     ds.w    1
                ds.w    1
blocks          ds.b    BLOCKS_MOST*B_SIZE
actors          ds.b    ACTORS_MOST*A_SIZE
order           ds.l    ACTORS_MOST             ; [D2C1C]: the last is in front
film_end
menu_film       ds.b    FILM_SIZE
room_film       ds.b    FILM_SIZE
picture_groups  ds.l    PICTURES_MOST
pictures        ds.l    PICTURES_MOST
pictures_end
map             ds.b    2*GROUPS                ; of each page: a byte a group, 0 if empty
list_space      ds.b    2*LIST                  ; and the numbers of the others, -1 after them
dirty           ds.b    GROUPS                  ; the groups that menu_draw makes again
masks           ds.w    GROUPS                  ; the canvas's
touched         ds.w    GROUPS+1
canvas_space    ds.b    4*WIDTH*HEIGHT+16
                ifd     VIEWS_ON
views           ds.l    2
view_result     ds.w    1
view_picture    ds.b    160*VIEW_H              ; the ten groups of each line
                endc
                even
                ifd     TAP_ON
tap_file        ds.w    1
tap_colours     ds.b    COLOURS
                endc
                ifd     PACE_ON
raw_ticks       ds.l    1
pace_at         ds.l    1
pace_log        ds.b    98304
                endc
                even
room_state      ds.b    1                       ; 0 it is not loaded yet, -1 it cannot be
ship_good       ds.b    1                       ; there is a ship: 1 the DSP has it, -1 it has not
under_made      ds.b    1
behind_new      ds.b    1                       ; behind_map has marks
room_ship       ds.w    1                       ; [FB3FE], from visit to visit
room_shown      ds.w    1                       ; [F5998], -1 at the beginning
room_angle      ds.w    1                       ; [F6534]
room_round      ds.w    1                       ; [F6546], from visit to visit
room_written    ds.w    1                       ; [F599A]
room_button     ds.w    1                       ; the one that was let go, 1 to 4
data_count      ds.w    1                       ; lines of the ship's data
ship_count      ds.w    1
room_door       ds.l    1                       ; these three as in room_names
room_exit       ds.l    1
room_arrows     ds.l    1
room_projectors ds.l    3
ship_key        ds.l    2
size_text       ds.b    80
label_bits      ds.w    WIDTH/16+2
view_spans      ds.w    2*VIEW_H                ; what the ship covers on each page
labels          ds.b    LABELS*L_SIZE
behind_map      ds.b    GROUPS                  ; a mark for each group that is made again,
page_maps       ds.b    2*GROUPS                ; and on each page: behind behind_map
ship_list       ds.b    SHIPS_MOST*SE_SIZE
ship_texts      ds.b    SHIP_TEXTS
ship_texts_end
rmap            ds.b    RMAP_MOST
room_under      ds.b    WIDTH*HEIGHT
room_behind     ds.b    WIDTH*HEIGHT
dsp_locked      ds.b    1
dsp_on          ds.b    1                       ; it has the program and its tables, and it answers
steps_made      ds.b    1
                even
ship_words      ds.l    4
model_meshes    ds.w    1                       ; these five are counted while a model is compiled
model_faces     ds.w    1
model_marked    ds.w    1
model_marks     ds.w    1
model_depth     ds.w    1
sines           ds.w    513+1                   ; [CD200]
colour_add      ds.b    64                      ; [C1C50]
ramp_space      ds.b    2560                    ; [C181C]
ramps           equ     ramp_space+256          ; [C191C]
ramps_long      ds.b    64*32                   ; the light above
view_axes       ds.w    18
ship_place      ds.l    3                       ; [EAC58], [EAC54], [EAC5C]
ship_far        ds.l    1
ship_parts      ds.l    1                       ; [EB280]
ship_root       ds.l    1                       ; 0 if there is none
ship_shift      ds.w    1
eye_y           ds.w    1
eye             ds.w    3
ship_bad        ds.b    1
smooth          ds.b    1
steep           ds.b    1
painted         ds.b    1
turned          ds.w    9
in_view         ds.w    9
light_now       ds.w    3                       ; behind in_view
mesh_free       ds.l    1
mesh_now        ds.l    1
surface_now     ds.l    1
surface_number  ds.w    1
marks_all       ds.w    1                       ; [D35E0]
slot_now        ds.l    1
record_free     ds.l    1
track_free      ds.l    1
mark_free       ds.l    1
mark_now        ds.l    1
marks_left      ds.w    1
step            ds.w    1                       ; [EBF22]
level           ds.w    1                       ; [EB2A2]
line_lights     ds.w    2
trace_second    ds.l    1                       ; these three as in a record
trace_first     ds.l    1
trace_surface   ds.l    1
thin_down       ds.w    1
thin_high       ds.w    1
thin_right      ds.w    1
thin_wide       ds.w    1
thin_half       ds.w    1
thin_side       ds.w    1
thin_light      ds.w    1
side_light      ds.w    1
active          ds.l    1
open_more       ds.l    1
cover_line      ds.l    1
cover_at        ds.l    1
view_lines      ds.w    1
view_row        ds.l    1
view_dirty      ds.l    1
line_masks      ds.w    10
rows            ds.l    VIEW_H
thin_ends       ds.b    2*V_SIZE
loose           ds.b    16*V_SIZE
vertices        ds.b    POINTS_MOST*V_SIZE
edges           ds.b    EDGES_MOST*E_SIZE
surfaces        ds.b    SURFACES_MOST*SF_SIZE
slots           ds.b    SLOTS_MOST*S_SIZE
marks           ds.b    MARKS_MOST*K_SIZE
edge_records    ds.b    RECORDS_MOST*R_SIZE
tracks          ds.b    TRACKS_MOST*6
runs            ds.b    RUNS_SIZE
light_steps     ds.b    65536
chunky          ds.b    CHUNKY_W*VIEW_H
covers          ds.b    COVER_SIZE*VIEW_H
ship_length     ds.w    1                       ; and the record behind it
ship_space      ds.b    SHIP_MOST
mesh_space      ds.b    MESHES_MOST
                even
stack_space     ds.b    8192
stack_top
