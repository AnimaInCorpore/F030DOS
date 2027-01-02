; The memory of the flight's view.  Target artefact.

        ifeq    WIDTH-640
FL_LIST_SIZE    equ     196608
FL_WORDS_SIZE   equ     65536
FL_OUTLINE_MOST equ     32768
        else
FL_LIST_SIZE    equ     131072
FL_WORDS_SIZE   equ     24576
FL_OUTLINE_MOST equ     4096
        endc
FL_FORM_MOST    equ     FD_SLOT*8+16384 ; a mesh, before it is found to be too large
FL_FORMS_SIZE   equ     262144
UNPACKED_SIZE   equ     163840                  ; all the pictures of all the recordings are 256,761 bytes, those of one 71,865 at most

        data
        even
fl_no_edge      dc.l    0,FD_NO_POINT,$7fffff,0,0,0,0,0,FD_FLAT,0
fl_powers       dc.w    $c0,$140,$1e0,$140,$140,$140,$140,$c0,$60,$30   ; 0x1CC50
fl_powers_small dc.w    $18,$30,$20,$10
fl_sets         dc.b    0,$ff,1
                even
        ifeq    WIDTH-640
flight_program  incbin  "flight6.bin"           ; flight.asm, by work/flight_dsp.py
        else
flight_program  incbin  "flight.bin"
        endc
flight_program_end

        bss
                cnop    0,4
flight_space    ds.b    FL_SIZE
                cnop    0,4
fl_sines        ds.w    514                     ; [CD200] as words
fl_atans        ds.w    258                     ; [CD904]
fl_lengths      ds.w    257                     ; [CDB08], behind them
                cnop    0,4
fl_names        ds.w    2*FL_NAMES_MOST         ; of each mesh of the picture: its object, its component
fl_kept         ds.b    FL_KEPT_MOST*KP_SIZE
fl_blocks       ds.b    (1+FL_BLOCKS_MOST)*BK_SIZE
fl_form_end     ds.l    1
fl_ramps_sent   ds.b    1280
fl_outline_was  ds.b    FL_OUTLINE_MOST
fl_rows         ds.l    HEIGHT
fl_half         ds.l    LINE_LONGS*HEIGHT       ; groups that the cockpit covers in part
fl_groups       ds.l    LINE_LONGS*HEIGHT       ; groups where flat pictures have any pixels
fl_solid        ds.l    4*256                   ; the eight planes of a group of one colour
fl_star_places  ds.l    STAR_PLACES
fl_stars        ds.l    1+STARS_MOST
fl_order        ds.l    SPRITES_MOST
fl_points       ds.b    ACROSS_MOST             ; a line of a picture that is larger than fl_unpacked_space
                cnop    0,4
fl_falls_on     ds.w    ACROSS_MOST
fl_unpacked_at  ds.l    2*UNPACKED_MOST         ; its runs, where it is
fl_unpacked_space ds.b  UNPACKED_SIZE
fl_pairs        ds.w    64*256                  ; the colours of two pixels
fl_open         ds.b    LINE_MASK*HEIGHT        ; a bit for each pixel: the cockpit is not before it,
fl_taken        ds.b    LINE_MASK*HEIGHT        ; the DSP has painted it,
fl_cover        ds.b    LINE_MASK*HEIGHT        ; a flat picture is there
fl_flat         ds.l    8
fl_back         ds.b    WIDTH*HEIGHT            ; the flat pictures' pixels
                ds.l    1
fl_words        ds.b    FL_WORDS_SIZE
fl_forms        ds.b    FL_FORMS_SIZE           ; the meshes for the DSP
fl_list         ds.b    FL_LIST_SIZE
fl_list_most    equ     fl_list+FL_LIST_SIZE-512
                cnop    0,4
        ifd     GAME
dosr            equ     TOP-$100000             ; the translated game has it all: the original's address 0
ptr_top         equ     TOP
        else
dos_data        ds.b    DOS_TO-DOS_FROM         ; the original's data, backwards
dosr            equ     dos_data+DOS_TO
ptr_top         equ     dosr
        endc
