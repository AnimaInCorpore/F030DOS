; N/A fixture orchestration, not a represented DOS function or connected game.
; Input a0=arena, a1=108-byte loader frame. Successful EDX=0 Poland path.
        section text,code
scenario_chain_fixture:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l a0,a6
        movea.l a1,a5
        bsr sub_00037216_header
        movea.l a6,a0
        moveq #0,d0
        moveq #0,d1
        bsr sub_00038FB1_no_dialog
        movea.l a6,a0
        moveq #1,d0
        moveq #0,d1
        bsr sub_00038FB1_no_dialog
        movea.l a6,a0
        adda.l #$21a4,a0
        bsr header_load32
        movea.l a6,a0
        movea.l a5,a1
        adda.l #$58,a1
        movea.l a5,a2
        adda.l #$5c,a2
        bsr sub_00037216_units
        movem.l (sp)+,d0-d7/a0-a6
        rts
; The measured mode-zero route excludes this unresolved optional random path.
sub_0003AF00:
        bra failed

; Fixture-only orchestration of startup and selected scenario chain. The four
; bytes after the frame supply the already-open scenario stream handle; no
; target file-open implementation is claimed by this adapter.
startup_scenario_chain_fixture:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l a0,a6
        movea.l a1,a5
        bsr sub_000382DC
        movea.l a6,a0
        bsr sub_000370CE
        movea.l a5,a1
        adda.l #$6c,a1
        movea.l a6,a0
        adda.l #$21a4,a0
        move.b (a1)+,(a0)+
        move.b (a1)+,(a0)+
        move.b (a1)+,(a0)+
        move.b (a1),(a0)
        movea.l a6,a0
        movea.l a5,a1
        bsr scenario_chain_fixture
        movem.l (sp)+,d0-d7/a0-a6
        rts

; Fixture-only connected provider/setup/header/country/unit chain. a0=arena,
; a1=captured pre-setup local frame; stream adapter supplies raw DOS resources.
startup_setup_scenario_chain_fixture:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l a0,a6
        movea.l a1,a5
        bsr sub_000382DC
        movea.l a6,a0
        bsr sub_000370CE
        movea.l a6,a0
        movea.l a5,a1
        bsr sub_00037216_setup
        movea.l a6,a0
        movea.l a5,a1
        bsr scenario_chain_fixture
        movem.l (sp)+,d0-d7/a0-a6
        rts

; Fixture chain through observed map-loader return; preloaded allocation and
; loader-entry arena state remain explicit capture seams.
startup_to_map_fixture:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l a0,a6
        movea.l a1,a5
        bsr startup_setup_scenario_chain_fixture
        movea.l a6,a0
        movea.l a5,a1
        bsr sub_00037216_map_setup
        movea.l a6,a0
        bsr sub_00037E75
        movea.l a6,a0
        adda.l #$30080,a0
        bsr startup_put32
        movem.l (sp)+,d0-d7/a0-a6
        rts

