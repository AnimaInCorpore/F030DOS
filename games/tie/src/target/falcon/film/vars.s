; The film player's memory.  In brackets: the place in Z_TIE__.EXE.

        data
        even
picture_free    dc.l    pictures
page            dc.w    1                       ; the one shown
empire_name     dc.b    "RESOURCE\EMPIRE.LFD",0
menu_file       dc.b    "RESOURCE\MAINMENU.LFD",0
text_file       dc.b    "RESOURCE\TIETEXT0.LFD",0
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
desk_file       dc.b    "RESOURCE\REGISTER.LFD",0
desk_names      dc.b    "register","reg2",0,0,0,0
desk_actor_names
                dc.b    "reg-bak1reg-bak2reg-trpareg-dorareg-btns"
temp_name       dc.b    "__TEMP__.TFR",0        ; a pilot of a game that was left, 0x80714
pilot_all       dc.b    "*.TFR",0
pilot_end       dc.b    ".TFR",0
resource_file   dc.b    "RESOURCE\"
resource_path   dc.b    "12345678.LFD",0,0
exe_name        dc.b    "Z_TIE__.EXE",0
scene_path      dc.b    "RESOURCE\"
scene_path_end  ds.b    16
battle_path     dc.b    "RESOURCE\BATTLE"
battle_number   ds.b    8
arm_film        dc.b    "secarm2f",0
title_file      dc.b    "title.lfd",0
title_actors    dc.b    "DELTalong",0,0,0,"DELTstarwars","DELTstars",0,0,0
title_name      dc.b    "title",0,0,0
title_font_name dc.b    "helv-20",0
line_file       dc.b    "RESOURCE\TIETEXT"
line_file_number
                dc.b    "0.LFD",0
line_font_name  dc.b    "font8",0,0,0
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
                ifd     SCENE_ON
scene_raw_name  dc.b    "SCENE.RAW",0
                endc
                even

map_now         dc.l    dirty                   ; the groups that are made again
frame_ticks     dc.w    FRAME_TICKS             ; [D2B82]
layers_none     dc.l    nothing,nothing         ; hooks of an animation
title_hooks     dc.l    title_frame,title_after
title_layers    dc.w    20,0,0                  ; layer and place of the three below
                dc.l    ago_step
                dc.w    20,0,0                  ; its list has its places
                dc.l    name_step
                dc.w    100,0,0
                dc.l    stars_step
slow_states     dc.w    30,31,32,50,70,500,510,520,530,531,550,560,570,571,572,573
                dc.w    580,581,590,591,700,710,720,730,0       ; 24 ticks a frame
never_played    dc.w    409,410,411,0           ; a voice of theirs is in no file
line_firsts     dc.w    0,108,156               ; the first line of each TIETEXT in 0xCE9F6
arm_battles     dc.w    11                      ; 0x800E8, 0x800C0: with these battles
                dc.l    exe_data+$cfb5c-EXE_FROM
                dc.w    8
                dc.l    exe_data+$cfb4e-EXE_FROM
                dc.w    0
more_files      dc.w    520,520                 ; what these films need besides their own
                dc.l    exe_data+$d03ce-EXE_FROM
                dc.w    581,581
                dc.l    exe_data+$d03ce-EXE_FROM
                dc.w    590,591
                dc.l    exe_data+$d03b2-EXE_FROM
                dc.w    730,740
                dc.l    exe_data+$d03b2-EXE_FROM
                dc.w    623,623
                dc.l    exe_data+$d06fa-EXE_FROM
                dc.w    580,580
                dc.l    exe_data+$d0644-EXE_FROM
                dc.w    258,263
                dc.l    exe_data+$d04f4-EXE_FROM
                dc.w    0
ship_loaded     dc.w    -1                      ; the one that ship_space and the labels have
pilot_level     dc.w    1                       ; [F5042]
title_box       dc.w    98,153,257,161          ; 0x6E768 ff.
rotate_box      dc.w    98,167,257,175
data_box        dc.w    VIEW_LEFT,0,VIEW_LEFT+VIEW_W,0
lamp            dc.w    LAMP,LAMP,LAMP
dsp_no_edge     dc.l    0,D_NO_POINT,$7fffff,0,0,0,0,0,D_FLAT,0 ; the same for the DSP
dsp_silent      dc.w    $100,0                  ; what is read if it does not answer: no line
no_edge         dc.l    0,-1,$7fffffff,-1,-1,0,0,0      ; a record: the scan is over

ship_program    incbin  "ship.bin"              ; ship.asm, by work/ship_dsp.py
ship_program_end
                even
stream_program  incbin  "stream.bin"            ; stream.asm, by work/stream_dsp.py
stream_program_end
                even

LIST            equ     (GROUPS+2)*2
PICTURES_MOST   equ     1024
KNOWN_MOST      equ     320                     ; resources with pictures
ARENA_LEAST     equ     100000                  ; the largest picture as planes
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
                ifd     SCENE_ON
scene_raw       ds.l    2
                endc
                ifd     LIVE_ON
live            ds.l    2
live_menu       ds.w    1
live_taken      ds.w    1
                endc
ticks           ds.l    1                       ; [D2B84] + [FB650]
frame_mark      ds.l    1
present_from    ds.l    1
present_took    ds.l    1                       ; a transition's steps are no work
idle_until      ds.l    1
idle_main       ds.l    1                       ; the stack pointers
idle_sp         ds.l    1
idle_actor      ds.w    1                       ; the next picture
idle_state      ds.w    1
retrace         ds.l    1
retrace_part    ds.w    1
tick_part       ds.w    1
base            ds.l    1
canvas          ds.l    1                       ; these four as video_init makes them
pages           ds.l    3                       ; the third is for the animations: page_take
dirt_sets       ds.l    3                       ; the tiles that each of them has to get
page_space      ds.l    1                       ; the one that `under` is
list_at         ds.l    1
clip            ds.w    2                       ; left and right
page_back       ds.l    1                       ; the page being drawn, its map
map_back        ds.l    1
frame           ds.w    1                       ; film +2E
late            ds.w    1                       ; frames without a picture
scene           ds.l    1                       ; menu_scene, room_scene or desk_scene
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
menu_ready      ds.b    1                       ; menu_load has been called
pointer_on      ds.b    1
pointer_new     ds.b    1                       ; it moved, or is to come or go
mouse_keys      ds.b    1                       ; bit 1 left, bit 0 right
mouse_seen      ds.b    1                       ; [D2BFA]: down since the last frame
mouse_up        ds.b    1                       ; [D2BFC], [D2BFE]: up since then
button_was      ds.b    1                       ; [D2BF8]
catch_up        ds.b    1                       ; the scene keeps the time
idle_on         ds.b    1                       ; idle.s: it is running,
idle_busy       ds.b    1                       ; it is in the middle of a picture,
idle_ends       ds.b    1                       ; only that one,
idle_none       ds.b    1                       ; all are made,
idle_page       ds.b    1                       ; until the page is free
keys_on         ds.b    1                       ; and takes the keys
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
place_at        ds.w    2                       ; where the pointer was taken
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
replay_over     ds.w    1
                endc
current         ds.b    COLOURS                 ; [D2C4C]
old             ds.b    COLOURS                 ; [D2C50]
target          ds.b    COLOURS                 ; [D2C54]
dac             ds.b    COLOURS                 ; [D2C58]
black           ds.b    COLOURS                 ; the colour of a fade, +36
plain           ds.b    COLOURS                 ; black, and the film's own palette: +10
colours         ds.l    256
old_palette     ds.l    256
lines           ds.w    HEIGHT
film_now                                        ; what film_keep keeps
film_frames     ds.w    1                       ; film +2C
film_blocks     ds.w    1                       ; film +3C
actor_count     ds.w    1
actors_made     ds.w    1
blocks          ds.b    BLOCKS_MOST*B_SIZE
actors          ds.b    ACTORS_MOST*A_SIZE
idle_stack      ds.b    IDLE_STACK
order           ds.l    ACTORS_MOST             ; [D2C1C]: the last is in front
film_end
menu_film       ds.b    FILM_SIZE
room_film       ds.b    FILM_SIZE
desk_film       ds.b    FILM_SIZE
picture_groups  ds.l    PICTURES_MOST
pictures        ds.l    PICTURES_MOST
pictures_end
picture_lists   ds.l    4*PICTURES_MOST         ; as planes: layers.s
known           ds.l    2*KNOWN_MOST            ; a resource and its first picture
known_count     ds.w    1
made            ds.l    1                       ; what looks at a new actor, or 0
exe_data        ds.b    EXE_SIZE                ; 0xCE3D4 to 0xD0E0C
                even
scene_state     ds.w    1
scene_index     ds.w    1
scene_order     ds.w    1                       ; [FB3F6]
scene_memory_count
                ds.w    1
scene_memory    ds.l    2*12
files_kept      ds.l    2*FILES
known_kept      ds.w    1
picture_kept    ds.l    1
arena_block     ds.l    1
arena           ds.l    1
arena_at        ds.l    1
arena_end       ds.l    1
bits_space      ds.l    20                      ; the groups from a column on, as bits
bits_from       ds.l    44
dirt            ds.l    3*TILES                 ; the tiles to be drawn, for each page
dirt_back       ds.l    1
open            ds.l    TILES                   ; those that no layer has covered yet
tiles_all       ds.l    TILES                   ; every one
tiles_some      ds.l    2*TILES                 ; what is drawn of a layer, and what may be
layer_tiles     ds.b    ACTORS_MOST*TI_SIZE     ; A_TILES
drawing         ds.b    SD_SIZE
old_bus         ds.b    1
                even
place_now       ds.b    PL_SIZE
turn_count      ds.w    1
turns           ds.b    TURNS_MOST*TU_SIZE
turned_dac      ds.b    COLOURS
turns_on        ds.b    1
lines_still     ds.b    1
stream_marks    ds.b    STREAM_BLOCKS
stream_actor    ds.l    1
stream_shown    ds.w    1
stream_file     ds.w    1
stream_unread   ds.w    1
stream_length   ds.l    1                       ; of the next one that is not read
stream_now      ds.l    1
stream_had      ds.l    1
stream_page     ds.l    1
stream_ring     ds.l    1
stream_write    ds.l    1
stream_tail     ds.l    1
stream_waiting  ds.w    1
stream_first    ds.w    1
stream_queue    ds.l    STREAM_QUEUE
stream_sizes    ds.l    STREAM_QUEUE
stream_fast     ds.b    1                       ; the DSP has the stream
stream_fresh    ds.b    1                       ; no page has anything of it yet
                even
stream_chunks   ds.w    1                       ; that the picture still has
stream_due      ds.l    1                       ; the picture that comes, or 0
stream_due_size ds.l    1
stream_until    ds.l    1
stream_tiles    ds.l    1                       ; ST_COVER ff.
stream_source   ds.l    1                       ; a page that has the last picture
stream_turn     ds.w    1                       ; ST_CHANGED for this picture
stream_flags    ds.l    1                       ; HF2 and HF3 as they were
stream_at       ds.w    1                       ; the last tile that came
fill_at         ds.w    1                       ; the next one that is completed
fill_left       ds.w    1                       ; and how many are behind it in its row
cover_bits      ds.l    TILES                   ; where a line is shown
cover_next      ds.l    TILES
stream_head     ds.b    16+4
title_space     ds.l    1                       ; title.s: TP_PAGE ff.
title_stars     ds.l    1
title_dim       ds.w    1                       ; the text goes dark
title_width     ds.w    1                       ; the name's own size
title_height    ds.w    1
name_scale      ds.w    1                       ; $100 is its own size, 0 before it comes
name_zoom       ds.w    1
name_count      ds.w    1
name_high       ds.w    1                       ; planes 4 to 7 of its colours
title_bits      ds.b    5*BIT_ROW               ; a line of the name: its mask, planes 0 to 3
title_font      ds.l    1
text_order      ds.w    TEXT_ROWS               ; 0xCE3E4
text_lines      ds.b    TEXT_LINES*TL_SIZE
line_count      ds.w    1
line_texts      ds.l    3
line_font       ds.b    FONT_SIZE
scene_lines     ds.b    LINES_MOST*LN_SIZE
line_slots      ds.b    SLOTS_SHOWN*SH_SIZE
                even
map             ds.b    2*GROUPS                ; of each page: a byte a group, 0 if empty
list_space      ds.b    2*LIST                  ; and the numbers of the others, -1 after them
dirty           ds.b    GROUPS                  ; the groups that menu_draw makes again
masks           ds.w    GROUPS                  ; the canvas's
touched         ds.w    GROUPS+1
canvas_space    ds.b    5*WIDTH*HEIGHT+16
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
                ifd     RAW_TICKS
raw_ticks       ds.l    1
                endc
                ifd     PACE_ON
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
desk_state      ds.b    1                       ; as room_state
desk_bare       ds.b    1                       ; desk_under is still to be made
                even
desk_loaded     ds.w    1                       ; which of its two films
desk_blink      ds.w    1                       ; the half of its time that the cursor is in
name_blink      ds.w    1                       ; and when it is drawn
desk_guard      ds.l    1                       ; these as in desk_actor_names
desk_door       ds.l    1
desk_buttons    ds.l    3
pilot_last      ds.b    10                      ; [D14D6]: who signed in last
pilot_shown     ds.b    10                      ; [F6DF8]
pilot_record    ds.b    RECORD_SIZE             ; [FABC8]
file_space      ds.b    2*RECORD_SIZE
pilot_dta       ds.b    44
pilot_file      ds.b    16
pilots          ds.b    PILOTS_MOST*PE_SIZE
desk_text       ds.b    80
page_drawn      ds.l    1                       ; what the areas were drawn with
list_drawn      ds.w    3
name_drawn      ds.b    12
panel_right     ds.w    1
panel_end       ds.l    1
desk_clear                                      ; from here to its end 0 at each visit
chosen          ds.w    1                       ; [D11FC]: a pilot's number, or -1
list_first      ds.w    1                       ; [D11FE]
pilots_here     ds.w    1                       ; [D1200]
pilot_files     ds.w    1                       ; [D1202]
page_now        ds.w    1                       ; [F6E58]
page_count      ds.w    1                       ; [F6E54]
shown_step      ds.w    1                       ; the display's +1D and +1F
shown_count     ds.w    1
key_now         ds.w    1                       ; [D2C04]
key_ahead       ds.w    1
name_text       ds.b    10                      ; the field
delete_shown    ds.b    1
leaving         ds.b    1
name_new        ds.b    1
shown_new       ds.b    1
desk_new        ds.b    1
dialog_on       ds.b    1
dialog_new      ds.b    1
buttons_down    ds.b    BUTTONS                 ; which are down, and which have been let go
buttons_hit     ds.b    BUTTONS                 ; behind them
                even
actors_seen     ds.b    ACTORS_MOST*6
labels_desk     ds.b    DESK_LABELS*L_SIZE
desk_clear_end
                cnop    0,4
list_planes     ds.b    4*16*72
name_planes     ds.b    4*16*10
shown_planes    ds.b    4*16*86
dialog_planes   ds.b    12*16*46
desk_under      ds.b    WIDTH*HEIGHT
dsp_locked      ds.b    1
dsp_on          ds.b    1                       ; it has its program and tables, and it answers
dsp_has         ds.b    1                       ; which program: DSP_SHIP, DSP_STREAM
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
