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
                ifd     LIVE_ON
live_name       dc.b    "LIVE.RAW",0
                endc
                even

LIST            equ     (GROUPS+2)*2
PICTURES_MOST   equ     256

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
film_frames     ds.w    1                       ; film +2C
film_blocks     ds.w    1                       ; film +3C
actor_count     ds.w    1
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
font            ds.l    1
font_glyphs     ds.l    1
font_first      ds.w    1
font_count      ds.w    1
font_height     ds.w    1
texts           ds.l    1
                ifd     REPLAY
replay_at       ds.l    1
                endc
current         ds.b    COLOURS                 ; [D2C4C]
old             ds.b    COLOURS                 ; [D2C50]
target          ds.b    COLOURS                 ; [D2C54]
dac             ds.b    COLOURS                 ; [D2C58]
black           ds.b    COLOURS                 ; the colour of a fade, +36
colours         ds.l    256
old_palette     ds.l    256
lines           ds.w    HEIGHT
blocks          ds.b    BLOCKS_MOST*B_SIZE
actors          ds.b    ACTORS_MOST*A_SIZE
order           ds.l    ACTORS_MOST             ; [D2C1C]: the last is in front
picture_groups  ds.l    PICTURES_MOST
pictures        ds.l    PICTURES_MOST
pictures_end
map             ds.b    2*GROUPS                ; of each page: a byte a group, 0 if empty
list_space      ds.b    2*LIST                  ; and the numbers of the others, -1 after them
dirty           ds.b    GROUPS                  ; the groups that menu_draw makes again
masks           ds.w    GROUPS                  ; the canvas's
touched         ds.w    GROUPS+1
canvas_space    ds.b    4*WIDTH*HEIGHT+16
                ifd     TAP_ON
tap_file        ds.w    1
tap_colours     ds.b    COLOURS
                endc
                ifd     PACE_ON
raw_ticks       ds.l    1
pace_at         ds.l    1
pace_log        ds.b    16384
                endc
                even
stack_space     ds.b    8192
stack_top
