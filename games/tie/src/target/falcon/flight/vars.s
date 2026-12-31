; The flight's variables.  Target: MC68030.  What is in Z_TIE__.EXE has its address there.

RAW_MOST        equ     600000          ; bytes of a mission's models and pictures as they are in the files
POOL_MOST       equ     900000          ; and of what the models become
STRETCHES_MOST  equ     4096
QUESTIONS_MOST  equ     128
FOUND_MOST      equ     128

        section bss,bss
        cnop    0,4

; ------------------------------------------------------------- tables of Z_TIE__.EXE
exe_tables:
sines           ds.w    513             ; [CD200]
corner_angles   ds.w    $102            ; [CD904]
corner_lengths  ds.w    $102            ; [CDB08]
slopes_flat     ds.w    137             ; [C7564]
slopes_steep    ds.w    137             ; [C7788]
slopes_square   ds.w    137             ; [C7676]: for a square pixel, not used
glows           ds.w    110             ; [C1618]
exe_colours     ds.b    $a5+1           ; [C1BEB]
picture_formats ds.b    18              ; [C7884]
ramps_raw       ds.b    1024            ; [C190C]
palette         ds.b    768             ; [DC424]
planet_types    ds.b    64              ; [C16F4]
planet_sides    ds.b    64              ; [C1734]
planet_counts   ds.w    6               ; [C1774]
star_table      ds.b    1536            ; [DE7C4]: made by the game
classes         ds.b    CLASS_BYTES*20  ; [C7B84]
types           ds.b    T_BYTES*TYPES_MOST      ; [CBBC8]
states          ds.w    STATES_MOST*TYPES_MOST  ; where [CBBCE] leads to
; the palette as the picture has it: Target artefact
colours_ramps   ds.w    64*32           ; half shades of the ramps
colours_flat    ds.w    256
picture_colours ds.w    256             ; of a flat picture
                cnop    0,4
exe_tables_end:

; ------------------------------------------------------------- the state of the game
globals:
frame_shown     ds.l    1               ; its number in the recording: work/flight_world.mjs
rise            ds.l    1               ; [EC170]
camera_place    ds.l    3               ; [E2D8C]
eye_offset      ds.l    3               ; [EB25A]
gap_was         ds.l    1               ; [EBF1E] * 4
level_was       ds.l    1               ; [D404E]
camera_on       ds.w    1               ; [E2D98]: the object it is in, or 0xFFFF
player          ds.w    1               ; [EB160]
player_object   ds.w    1               ; [EB158]
camera_about    ds.w    1               ; [E2DA0]
camera_tilt     ds.w    1               ; [E2DA2]
camera_pan      ds.w    1               ; [E2DA4]
view_axes       ds.w    9               ; the view's right, down and ahead; the light is behind them
light           ds.w    3               ; [D401C], [D4018], [D4014]
target          ds.w    1               ; [EB71E]
target_framed   ds.w    1               ; [EB16A]
aim             ds.w    1               ; [EB718]: the component aimed at
second_target   ds.w    1               ; [EB724]
marks_on        ds.w    1               ; [EB732]
finer           ds.w    1               ; [EB730]
fewer           ds.w    1               ; [EB734]
in_world        ds.w    1               ; [EB74A]
sky_on          ds.w    1               ; [EB775]
more_objects    ds.w    1               ; [EB776]
pointer_on      ds.w    1               ; [EB168]
view_kind       ds.w    1               ; [E2DA6]
pointer_most    ds.w    1               ; [CD180]
ticks           ds.w    1               ; [EB712]
star_light      ds.w    1               ; [EB74B]
star_stride     ds.w    1               ; [C7A00]
order_as_is     ds.w    1               ; [D0E08]
                ds.w    1
objects         ds.b    O_BYTES*OBJECTS_MOST    ; [E38BC]
shots           ds.b    S_BYTES*SHOTS_MOST      ; [EA6D6]
crafts          ds.b    C_BYTES*CRAFTS_MOST
globals_end:

; ------------------------------------------------------------- the models
                cnop    0,4
models          ds.l    256             ; for each type: its model,
pictures        ds.l    256             ; its pictures,
thing_meshes    ds.l    256             ; [CCEE8]: or its own meshes
pool_free       ds.l    1
mesh_stack      ds.l    1
mesh_raw        ds.l    1
mesh_faces_x    ds.l    1
mesh_faces_y    ds.l    1
mesh_behind     ds.l    1
mesh_corners    ds.l    1
fixes_x_free    ds.l    1
fixes_y_free    ds.l    1
mesh_fine       ds.w    1
mesh_points     ds.w    1
mesh_edges      ds.w    1
meshes_n        ds.w    1
meshes_made     ds.l    2*MESHES_MADE_MOST
mesh_x          ds.l    MESH_WORDS_MOST
mesh_y          ds.l    MESH_WORDS_MOST
fixes_x         ds.w    FIXES_MOST
fixes_y         ds.w    FIXES_MOST
model_bad       ds.w    1
refused         ds.w    1               ; how often something was wanted that the record does not prove

; ------------------------------------------------------------- what the DSP has
                cnop    0,4
frame_number    ds.l    1
places          ds.l    PLACES_MOST     ; -> meshes, from above down
places_n        ds.w    1
places_limit    ds.w    1               ; where the edges' room ends
places_pass     ds.w    1
places_largest  ds.w    1
places_over     ds.w    1               ; the room for those that go through ends here; 0: a new frame
places_lowest   ds.w    1               ; of those over it that are wanted
places_failed   ds.w    1               ; no gap is as large as this
edges           ds.w    1               ; records of the last frame
colours_now     ds.w    1
raw_set         ds.w    1
table_plain     ds.w    1
object_new      ds.w    1               ; 2: another object, 1: other axes than the DSP has; the upper byte
words           ds.l    72

; ------------------------------------------------------------- a frame
frame_again     ds.w    1
surface_of      ds.w    1               ; [D4048]
component       ds.w    1               ; [D404A]
colour_set      ds.w    1
marked          ds.w    1               ; [D35E0]
on_stack        ds.w    1
part_turned     ds.w    1
camera          ds.l    3               ; [E2D8C] and what is added to it
radius          ds.l    1               ; [EB6AE]
away            ds.l    3               ; [EAC48], [EAC44], [EAC40]
axes            ds.w    9               ; the object's right, front and up in the world
turner          ds.w    9               ; the last matrix of `turning`
in_view         ds.w    9+3             ; the axes in the view: right, down, ahead; the light for the model
place           ds.l    3               ; [EAC58], [EAC54], [EAC5C]
part_kept       ds.w    12
                ds.l    3
part_way        ds.l    3
craft_now       ds.l    1               ; [EB28C]
tree_stack      ds.l    1
eye             ds.w    3
eye_way         ds.w    3
found           ds.w    FOUND_MOST
                cnop    0,4
blasts          ds.l    BLASTS_MOST
blasts_n        ds.w    1
lamps_n         ds.w    1
lamp_way        ds.l    3
lamps_now       ds.l    4*8             ; [D3F4C]
shot_object     ds.b    O_BYTES
sides           ds.b    2*X_BYTES
order_other     ds.w    3
order_eye       ds.w    3
                cnop    0,4
scene_question  ds.l    6
posts           ds.l    3*4

; ------------------------------------------------------------- pictures
back_buffer     ds.l    1               ; [D4C0C]
sprites         ds.b    I_BYTES*SPRITES_MOST
sprites_drawn   ds.b    SPRITES_MOST
sprites_n       ds.w    1               ; [EB6A8]
image_x         ds.w    1
image_y         ds.w    1
image_size      ds.w    1
image_inside    ds.w    1
image_box       ds.w    4               ; its lines from, to; left, right
corners         ds.w    8
way_angle       ds.w    1               ; [D7984]: a turned line
way_su          ds.w    1               ; 1 or -1
way_sv          ds.w    1
way_sin         ds.w    1
way_cos         ds.w    1
way_sin_minus   ds.w    1               ; bit 15
way_cos_minus   ds.w    1
way_steep       ds.w    1
way_down        ds.w    1
way_slope       ds.w    1
way_scale       ds.w    1
way_part        ds.w    1
way_more        ds.w    1
way_stretch     ds.w    1
way_onward      ds.w    1
way_last        ds.w    1
copy_colours    ds.l    1
copy_i          ds.l    1
copy_down       ds.l    1
copy_end        ds.l    1
copy_mask       ds.w    1
copy_shift      ds.w    1
copy_line       ds.w    1
copy_pixel      ds.w    1
copy_n          ds.w    1
copy_wide       ds.w    1
copy_move       ds.w    1
copy_ahead      ds.w    1
copy_aside      ds.w    1
copy_from       ds.w    1
copy_begin      ds.w    1
copy_least      ds.w    1
copy_most       ds.w    1
copy_fraction   ds.w    1
copy_hold       ds.w    1
copy_count      ds.w    1
runs            ds.w    2*RUNS_MOST
                cnop    0,4
widths          ds.l    256
copy_most_points ds.l   1
gap_free        ds.w    1
                cnop    0,4
lines           ds.b    Q_BYTES*VIEW_H
gaps            ds.b    Q_BYTES*(GAPS_MOST+1)
sorted          ds.l    512
more            ds.l    4*GAPS_MOST

; ------------------------------------------------------------- space
in_sky          ds.l    3
far_1           ds.w    4*16*3          ; [DC724], [DE6A4], [DDFE4]
space_colour    ds.w    1
stars_old       ds.l    2*(STARS_MOST+1)        ; for each page: how many, where

                cnop    0,4
raw             ds.b    RAW_MOST
pool            ds.b    POOL_MOST
pool_end:
