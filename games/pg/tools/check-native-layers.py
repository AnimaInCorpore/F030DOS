#!/usr/bin/env python3
"""N/A - compare original DOS layer state with the native contract body."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import time
ROOT=Path(__file__).resolve().parents[1]
def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--out',type=Path,required=True)
parser.add_argument('--startup-fill',action='store_true',help='check selected viewport fill')
parser.add_argument('--backbuffer-boot',action='store_true',help='check selected back-buffer and viewport setup')
parser.add_argument('--startup-bitmap',action='store_true',help='check selected startup bitmap creation')
parser.add_argument('--startup-viewport-first',action='store_true',help='check first selected startup viewport allocation')
parser.add_argument('--startup-viewport',action='store_true',help='check selected startup viewport allocation')
parser.add_argument('--unit-records',action='store_true',help='check decoded unit record producer chain')
parser.add_argument('--unit-names',action='store_true',help='check decoded unit naming')
parser.add_argument('--unit-finalizers',action='store_true',help='check inline decoded unit finalizers')
parser.add_argument('--resource-dir',type=Path,default=ROOT/'game/DAT',help='resource source for GEMDOS chain check')
parser.add_argument('--selector-exe',type=Path,default=ROOT/'game/EXE/PANZER.EXE',help='executable source for arena selector and country-stream reads')
parser.add_argument('--mouse-callback-poll',action='store_true',help='check captured callback-to-poll chain')
parser.add_argument('--mouse-callback',action='store_true',help='check selected mouse/timer callback paths')
parser.add_argument('--mouse-sampler',action='store_true',help='check recovered sampler and mouse poll chain')
parser.add_argument('--mouse-poll',action='store_true',help='check captured DOS mouse poll')
parser.add_argument('--keyboard-live',action='store_true',help='check captured keys using Hatari IKBD and GEMDOS')
parser.add_argument('--keyboard-key',action='store_true',help='check ordinary and extended key polling')
parser.add_argument('--keyboard-present-negative',action='store_true',help='verify key-present status is refused')
parser.add_argument('--keyboard-gemdos',action='store_true',help='check no-key poll with GEMDOS keyboard status')
parser.add_argument('--keyboard-poll',action='store_true',help='check selected no-key keyboard polling')
parser.add_argument('--arena-objectives-chain',action='store_true',help='check scenario chain with independent arena allocator')
parser.add_argument('--real-objectives-chain',action='store_true',help='check table, scenario, objectives and classes')
parser.add_argument('--scenario-map-setup',action='store_true',help='check scenario close and map-name slice')
parser.add_argument('--real-map-chain',action='store_true',help='check connected chain through GEMDOS map loading')
parser.add_argument('--real-stream-chain',action='store_true',help='check connected chain with actual GEMDOS resource reads')
parser.add_argument('--startup-setup-scenario-chain',action='store_true',help='check startup, scenario setup/open and record chain')
parser.add_argument('--scenario-setup',action='store_true',help='check selected scenario setup and open')
parser.add_argument('--startup-scenario-chain',action='store_true',help='check startup-to-scenario producer chain')
parser.add_argument('--scenario-chain',action='store_true',help='check connected header, country and unit producers')
parser.add_argument('--scenario-header',action='store_true',help='check selected scenario header slice')
parser.add_argument('--country-dispatch',action='store_true',help='check no-dialog country dispatcher')
parser.add_argument('--equipment-date',action='store_true',help='check equipment availability/date function')
parser.add_argument('--startup',action='store_true',help='check startup equipment/country producers')
parser.add_argument('--tables',action='store_true',help='check boot table producer contracts')
parser.add_argument('--objectives',action='store_true',help='check objective-list contracts')
parser.add_argument('--dispatch',action='store_true',help='check wrapper and indirect-reader contracts')
args=parser.parse_args()
if sum((args.startup_fill,args.backbuffer_boot,args.startup_bitmap,args.startup_viewport_first,args.startup_viewport,args.mouse_callback_poll,args.mouse_callback,args.mouse_sampler,args.mouse_poll,args.keyboard_live,args.keyboard_key,args.keyboard_present_negative,args.keyboard_gemdos,args.keyboard_poll,args.arena_objectives_chain,args.real_objectives_chain,args.scenario_map_setup,args.real_map_chain,args.real_stream_chain,args.startup_setup_scenario_chain,args.scenario_setup,args.startup_scenario_chain,args.scenario_chain,args.scenario_header,args.country_dispatch,args.equipment_date,args.startup,args.tables,args.objectives,args.dispatch,args.unit_names,args.unit_finalizers,args.unit_records))>1:
    parser.error('select one contract family')
out=args.out.resolve()
out.mkdir(parents=True,exist_ok=False)
fixture_path=ROOT/'tests/fixtures'/('dos-startup-fill-native.json' if args.startup_fill else 'dos-backbuffer-native.json' if args.backbuffer_boot else 'dos-startup-bitmap-native.json' if args.startup_bitmap else 'dos-startup-viewport-first-native.json' if args.startup_viewport_first else 'dos-startup-viewport-native.json' if args.startup_viewport else 'dos-arena-objectives-native.json' if args.arena_objectives_chain else 'dos-mouse-callback-chain-native.json' if args.mouse_callback_poll else 'dos-mouse-callback-native.json' if args.mouse_callback else 'dos-mouse-sampler-native.json' if args.mouse_sampler else 'dos-mouse-poll-native.json' if args.mouse_poll else 'dos-keyboard-key-native.json' if args.keyboard_live or args.keyboard_key else 'dos-keyboard-poll-native.json' if args.keyboard_present_negative or args.keyboard_gemdos or args.keyboard_poll else 'dos-startup-objectives-native.json' if args.real_objectives_chain else 'dos-scenario-tail-native.json' if args.scenario_map_setup else 'dos-startup-map-native.json' if args.real_map_chain else 'dos-startup-setup-scenario-chain.json' if args.real_stream_chain or args.startup_setup_scenario_chain else 'dos-scenario-setup-native.json' if args.scenario_setup else 'dos-startup-scenario-chain-native.json' if args.startup_scenario_chain else 'dos-scenario-chain-native.json' if args.scenario_chain else 'dos-scenario-header-native.json' if args.scenario_header else 'dos-country-dispatch-native.json' if args.country_dispatch else 'dos-equipment-date-native.json' if args.equipment_date else 'dos-startup-native.json' if args.startup else 'dos-unit-producer-chain.json' if args.unit_records else 'dos-unit-names.json' if args.unit_names else 'dos-unit-finalizers.json' if args.unit_finalizers else 'dos-table-init.json' if args.tables else 'dos-objectives.json' if args.objectives else 'dos-layer-dispatch.json' if args.dispatch else 'dos-layers.json')
fixture=json.loads(fixture_path.read_text())
if sha(ROOT/'game/EXE/PANZER.EXE')!=fixture['authority']:
    raise ValueError('wrong DOS build')
arena_size=max(0x33240,max(span['offset']+len(bytes.fromhex(span['hex']))
    for c in fixture['cases'] for span in (c['input']['stateSpans']+c['output'].get('stateSpans',[]))))
arena_size=(arena_size+3)&~3
register_bytes=0 if args.backbuffer_boot or args.arena_objectives_chain or args.mouse_callback or args.real_objectives_chain or args.scenario_map_setup or args.real_map_chain or args.real_stream_chain or args.startup_setup_scenario_chain or args.scenario_setup or args.startup_scenario_chain or args.scenario_chain or args.scenario_header or args.unit_finalizers or args.unit_records else 12
expected=bytearray()
comparison_mask=bytearray()
body=[]
data=[]
for i,c in enumerate(fixture['cases']):
    state=bytearray(arena_size)
    body += ['        lea state,a0',f'        move.l #{arena_size//4},d3',
             f'clear_{i}: clr.l (a0)+','        subq.l #1,d3',f'        bne clear_{i}']
    for j,span in enumerate(c['input']['stateSpans']):
        blob=bytes.fromhex(span['hex'])
        state[span['offset']:span['offset']+len(blob)]=blob
        label=f'input_{i}_{j}'
        data += [label+':']
        data += ['        dc.b '+','.join(str(x) for x in blob[k:k+32]) for k in range(0,len(blob),32)]
        data += ['        even']
        body += [f'        lea {label},a1','        lea state,a0',
                 f"        adda.l #{span['offset']},a0",f'        move.l #{len(blob)},d3',
                 f'copy_{i}_{j}: move.b (a1)+,(a0)+','        subq.l #1,d3',f'        bne copy_{i}_{j}']
    for span in c['output'].get('stateSpans', [{'offset':0xcb88,'hex':c['output'].get('scratchHex','')}]):
        blob=bytes.fromhex(span['hex'])
        state[span['offset']:span['offset']+len(blob)]=blob
    mask=bytearray(b'\1')*arena_size
    for span in c.get('transientSpans',[]):
        mask[span['offset']:span['offset']+span['bytes']]=b'\0'*span['bytes']
    for span in c['output'].get('stateSpans',[]):
        n=len(bytes.fromhex(span['hex']))
        mask[span['offset']:span['offset']+n]=b'\1'*n
    comparison_mask.extend(mask+b'\1'*register_bytes)
    expected.extend(state)
    if register_bytes:
        expected.extend(struct.pack('<III',*[c['output'][k] for k in ('eax','edx','ebx')]))
    if args.scenario_map_setup or args.startup_setup_scenario_chain or args.scenario_setup or args.startup_scenario_chain or args.scenario_chain or args.scenario_header or args.startup or args.tables or args.unit_records:
        kinds={'open':1,'read':2,'allocate':3,'free':4,'close':5}
        records=[]
        for j,call in enumerate(c['calls']):
            label=f'table_payload_{i}_{j}'
            blob=(call.get('path','').encode()+b'\0') if call['kind']=='open' else bytes.fromhex(call.get('hex',''))
            data += [label+':']
            data += ['        dc.b '+','.join(str(x) for x in blob[k:k+32]) for k in range(0,len(blob),32)]
            data += ['        even']
            records += ['        dc.l '+','.join(str(x) for x in (kinds[call['kind']],call.get('count',0),call.get('size',0),call['eax'],call.get('stream',call.get('pointer',0)),len(blob)))+','+label]
        data += [f'table_calls_{i}:',*records,f'table_calls_end_{i}:']
        body += [f'        move.l #table_calls_{i},table_cursor',f'        move.l #table_calls_end_{i},table_end']
        if 'selectorDefaults' in c:
            data += [f'table_defaults_{i}: dc.b '+','.join(str(x) for x in bytes.fromhex(c['selectorDefaults']['hex'])),'        even']
            body += [f'        lea table_defaults_{i},a1']
    registers=[c['input'][k] for k in ('eax','edx','ebx')]
    if args.unit_records:
        for field,reg in [('activeCountsHex','a1'),('reserveCountsHex','a2')]:
            label=f'{field}_{i}'
            data += [label+': dc.b '+','.join(str(x) for x in bytes.fromhex(c['input'][field])),'        even']
            body += [f'        lea {label},{reg}']
    if args.arena_objectives_chain or args.real_objectives_chain or args.scenario_map_setup or args.real_map_chain or args.real_stream_chain or args.startup_setup_scenario_chain or args.scenario_setup or args.startup_scenario_chain or args.scenario_chain or args.scenario_header:
        body += ['        lea state,a1','        adda.l #$30000,a1']
    if args.mouse_callback_poll:
        body += ['        lea state,a1','        adda.l #$30000,a1','        lea state,a2','        adda.l #$30040,a2','        clr.b mouse_sample_count']
    if args.mouse_callback:
        body += ['        lea state,a1','        adda.l #$30000,a1']
    if args.mouse_sampler:
        body += ['        lea state,a1','        adda.l #$30000,a1','        clr.b mouse_sample_count']
    if args.mouse_poll:
        sample=bytes.fromhex(c['sampleHex'])
        if len(sample)!=20:raise ValueError('invalid mouse sample size')
        data += [f'mouse_sample_{i}: dc.b '+','.join(str(x) for x in sample),'        even']
        body += ['        lea state,a1','        adda.l #$30000,a1',f'        move.l #mouse_sample_{i},mouse_sample_ptr','        clr.b mouse_sample_count']
    if args.unit_names:
        body += [f"        movea.l #${c['input']['nameTemporary']:x},a1"]
    if args.unit_finalizers:
        registers=[c['input']['slot'],c['input']['side'],int(c['input']['reserve'])]
    if args.keyboard_live or args.keyboard_key:
        values=c['keyReads']+[0]*(2-len(c['keyReads']))
        body += ['        clr.b keyboard_check_count','        clr.b keyboard_read_count',f'        move.l #${values[0]:x},keyboard_read0',f'        move.l #${values[1]:x},keyboard_read1']
    if args.keyboard_present_negative or args.keyboard_gemdos or args.keyboard_poll:
        body += ['        clr.b keyboard_check_count']
    body += ['        lea state,a0',*[f"        move.l #${value:x},d{n}" for n,value in enumerate(registers)],
             f"        bsr {c.get('implementationSymbol',c['functionId'])}",'        lea returned,a1',
             '        bsr save_registers','        lea state,a0',f'        move.l #{arena_size},d0',
             '        bsr write_output']
    if register_bytes:
        body += ['        lea returned,a0','        moveq #12,d0','        bsr write_output']
if args.mouse_callback_poll or args.mouse_sampler or args.mouse_poll:
    body=[line.replace('        bsr save_registers','        bsr save_registers\n        cmpi.b #1,mouse_sample_count\n        bne failed') for line in body]
if args.keyboard_live or args.keyboard_key:
    # Count each captured check and exact character reads without clobbering returns.
    positions=[i for i,line in enumerate(body) if line=='        bsr sub_00046DD5']
    if len(positions)!=len(fixture['cases']):raise ValueError('keyboard fixture calls differ')
    for position,c in zip(positions,fixture['cases']):
        body[position]+=f'\n        cmpi.b #1,keyboard_check_count\n        bne failed\n        cmpi.b #{len(c["keyReads"])},keyboard_read_count\n        bne failed'
if args.keyboard_present_negative or args.keyboard_gemdos or args.keyboard_poll:
    body=[line.replace('        bsr save_registers','        bsr save_registers\n        cmpi.b #1,keyboard_check_count\n        bne failed') for line in body]
if args.scenario_map_setup or args.startup_setup_scenario_chain or args.scenario_setup or args.startup_scenario_chain or args.scenario_chain or args.scenario_header or args.startup or args.tables or args.unit_records:
    body=[line.replace('        bsr save_registers','        bsr save_registers\n        move.l table_cursor,d3\n        cmp.l table_end,d3\n        bne failed') for line in body]
if args.backbuffer_boot:
    body=[line.replace('        bsr sub_0001039E_graphics','        move.b #$55,pg_backbuffer_pixels\n        move.b #$55,pg_backbuffer_pixels+307199\n        bsr sub_0001039E_graphics\n        movem.l d0/d4/a0,-(sp)\n        lea pg_backbuffer_pixels,a0\n        move.l #307200,d4\nbackbuffer_verify_zero:\n        tst.b (a0)+\n        bne failed\n        subq.l #1,d4\n        bne backbuffer_verify_zero\n        move.l #$270000,d0\n        bsr pg_bitmap_address\n        cmpa.l #pg_backbuffer_pixels,a0\n        bne failed\n        move.l #$2bafff,d0\n        bsr pg_bitmap_address\n        cmpa.l #pg_backbuffer_pixels+307199,a0\n        bne failed\n        movem.l (sp)+,d0/d4/a0') for line in body]
if args.startup_bitmap:
    body=[line.replace('        bsr sub_00012A82_bitmap','        move.l #445,d3\n        move.b #$55,pg_bitmap_pixels\n        move.b #$55,pg_bitmap_pixels+236429\n        bsr sub_00012A82_bitmap\n        movem.l d4/a0,-(sp)\n        lea pg_bitmap_pixels,a0\n        move.l #236430,d4\nbitmap_verify_zero:\n        tst.b (a0)+\n        bne failed\n        subq.l #1,d4\n        bne bitmap_verify_zero\n        movem.l (sp)+,d4/a0\n        movem.l d0/a0,-(sp)\n        move.l #$230000,d0\n        bsr pg_bitmap_address\n        cmpa.l #pg_bitmap_pixels,a0\n        bne failed\n        move.l #$269b8d,d0\n        bsr pg_bitmap_address\n        cmpa.l #pg_bitmap_pixels+236429,a0\n        bne failed\n        movem.l (sp)+,d0/a0') for line in body]
source=(ROOT/'src/target/falcon/layers-fixture.s').read_text()
if args.startup_fill:
    source=source.replace('        include "layers.s"','        include "startup-bitmap.s"\n        include "viewport-fill.s"\n        include "viewport-fill-fixture.s"\npg_fill_unproven: bra failed\npg_bitmap_unproven: bra failed')
if args.backbuffer_boot:
    source=source.replace('        include "layers.s"','        include "geometry.s"\n        include "startup-viewport.s"\n        include "startup-bitmap.s"\n        include "graphics-boot.s"\npg_viewport_unproven: bra failed\npg_bitmap_unproven: bra failed')
if args.startup_bitmap:
    source=source.replace('        include "layers.s"','        include "startup-bitmap.s"\npg_bitmap_unproven: bra failed')
if args.startup_viewport or args.startup_viewport_first:
    source=source.replace('        include "layers.s"','        include "geometry.s"\n        include "startup-viewport.s"\npg_viewport_unproven: bra failed')
if args.unit_names or args.unit_finalizers or args.unit_records:
    source=source.replace('        include "layers.s"','        include "strings.s"\n        include "unit-producers.s"\n; N/A - unresolved optional random producer must not execute in this fixture.\nsub_0003AF00: bra failed')
if (args.unit_names or args.unit_finalizers) and not args.unit_records:
    source += '\n        section text,code\n; N/A - unit-row stream path is outside this fixture.\npg_read: bra failed\n'
if args.unit_records:
    source=source.replace('        include "unit-producers.s"','        include "unit-producers.s"\n        include "table-fixture-adapters.s"')
if args.mouse_callback_poll:
    source=source.replace('        include "layers.s"','        include "rng.s"\n        include "mouse-callback.s"\n        include "mouse-sampler.s"\n        include "mouse-poll.s"\n        include "mouse-sampler-fixture.s"\n        include "mouse-callback-poll-fixture.s"')
if args.mouse_callback:
    source=source.replace('        include "layers.s"','        include "mouse-callback.s"\npg_mouse_callback_unproven: bra failed')
if args.mouse_sampler:
    source=source.replace('        include "layers.s"','        include "rng.s"\n        include "mouse-sampler.s"\n        include "mouse-poll.s"\n        include "mouse-sampler-fixture.s"')
if args.mouse_poll:
    source=source.replace('        include "layers.s"','        include "rng.s"\n        include "mouse-poll.s"\n        include "mouse-poll-fixture.s"')
if args.keyboard_live:
    source=source.replace('        include "layers.s"','        include "rng.s"\n        include "keyboard-poll.s"\n        include "gemdos-keyboard-adapter.s"\n        include "keyboard-live-fixture.s"')
if args.keyboard_key:
    source=source.replace('        include "layers.s"','        include "rng.s"\n        include "keyboard-poll.s"\n        include "keyboard-key-fixture.s"')
if args.keyboard_present_negative:
    source=source.replace('        include "layers.s"','        include "rng.s"\n        include "keyboard-poll.s"\n        include "keyboard-present-fixture.s"')
if args.keyboard_gemdos:
    source=source.replace('        include "layers.s"','        include "rng.s"\n        include "keyboard-poll.s"\n        include "gemdos-keyboard-adapter.s"\n        include "keyboard-gemdos-fixture.s"')
if args.keyboard_poll:
    source=source.replace('        include "layers.s"','        include "rng.s"\n        include "keyboard-poll.s"\n        include "keyboard-poll-fixture.s"')
if args.arena_objectives_chain:
    source=source.replace('        include "layers.s"','        include "layers.s"\n        include "strings.s"\n        include "geometry.s"\n        include "loader.s"\n        include "unit-producers.s"\n        include "scenario-setup.s"\n        include "scenario-header.s"\n        include "scenario-map-setup.s"\n        include "scenario-postmap.s"\n        include "equipment-date.s"\n        include "startup-producers.s"\n        include "table-init.s"\n        include "objectives.s"\n        include "rng.s"\n        include "unit-classes.s"\n        include "gemdos-resource-adapter.s"\n        include "arena-allocator.s"\n        include "startup-boot.s"\n        include "startup-bitmap.s"\n        include "startup-viewport.s"\n        include "graphics-boot.s"\n        include "viewport-fill.s"\n        include "executable-selectors.s"\n        include "scenario-chain-fixture.s"\n        include "startup-arena-classes-fixture.s"\npg_resource_error: bra failed\npg_viewport_unproven: bra failed\npg_bitmap_unproven: bra failed\npg_fill_unproven: bra failed')
if args.real_objectives_chain:
    source=source.replace('        include "layers.s"','        include "layers.s"\n        include "strings.s"\n        include "geometry.s"\n        include "loader.s"\n        include "unit-producers.s"\n        include "scenario-setup.s"\n        include "scenario-header.s"\n        include "scenario-map-setup.s"\n        include "scenario-postmap.s"\n        include "equipment-date.s"\n        include "startup-producers.s"\n        include "table-init.s"\n        include "objectives.s"\n        include "rng.s"\n        include "unit-classes.s"\n        include "gemdos-resource-adapter.s"\n        include "table-alloc-fixture.s"\n        include "scenario-chain-fixture.s"\n        include "startup-classes-fixture.s"\n        include "alloc-data.s"\npg_resource_error: bra failed')
if args.scenario_map_setup:
    source=source.replace('        include "layers.s"','        include "scenario-header.s"\n        include "scenario-map-setup.s"\n        include "table-fixture-adapters.s"')
if args.real_map_chain:
    source=source.replace('        include "layers.s"','        include "strings.s"\n        include "geometry.s"\n        include "loader.s"\n        include "unit-producers.s"\n        include "scenario-setup.s"\n        include "scenario-header.s"\n        include "scenario-map-setup.s"\n        include "equipment-date.s"\n        include "startup-producers.s"\n        include "gemdos-resource-adapter.s"\n        include "scenario-chain-fixture.s"\npg_resource_error: bra failed')
if args.real_stream_chain:
    source=source.replace('        include "layers.s"','        include "strings.s"\n        include "unit-producers.s"\n        include "scenario-setup.s"\n        include "scenario-header.s"\n        include "equipment-date.s"\n        include "startup-producers.s"\n        include "gemdos-resource-adapter.s"\n        include "scenario-chain-fixture.s"\npg_resource_error: bra failed')
if args.startup_setup_scenario_chain:
    source=source.replace('        include "layers.s"','        include "strings.s"\n        include "unit-producers.s"\n        include "scenario-setup.s"\n        include "scenario-header.s"\n        include "equipment-date.s"\n        include "startup-producers.s"\n        include "table-fixture-adapters.s"\n        include "scenario-chain-fixture.s"')
if args.scenario_setup:
    source=source.replace('        include "layers.s"','        include "strings.s"\n        include "scenario-setup.s"\n        include "table-fixture-adapters.s"')
if args.startup_scenario_chain:
    source=source.replace('        include "layers.s"','        include "strings.s"\n        include "unit-producers.s"\n        include "scenario-header.s"\n        include "equipment-date.s"\n        include "startup-producers.s"\n        include "table-fixture-adapters.s"\n        include "scenario-chain-fixture.s"')
if args.scenario_chain:
    source=source.replace('        include "layers.s"','        include "strings.s"\n        include "unit-producers.s"\n        include "scenario-header.s"\n        include "equipment-date.s"\n        include "table-fixture-adapters.s"\n        include "scenario-chain-fixture.s"')
if args.scenario_header:
    source=source.replace('        include "layers.s"','        include "scenario-header.s"\n        include "table-fixture-adapters.s"')
if args.equipment_date or args.country_dispatch:
    source=source.replace('        include "layers.s"','        include "equipment-date.s"')
if args.startup:
    source=source.replace('        include "layers.s"','        include "strings.s"\n        include "startup-producers.s"\n        include "table-fixture-adapters.s"')
if args.tables:
    source=source.replace('        include "layers.s"','        include "strings.s"\n        include "table-init.s"\n        include "table-fixture-adapters.s"')
if args.objectives:
    source=source.replace('        include "layers.s"','        include "layers.s"\n        include "objectives.s"\n; N/A - any DOS fatal-exit path fails this bounded fixture harness.\nsub_00063D41: bra failed')
source=source.replace('; CASE_BODIES','\n'.join(body)).replace('; INPUT_DATA','\n'.join(data))
source=source.replace('ARENA_SIZE',str(arena_size))
(out/'layers-fixture.s').write_text(source)
if args.real_objectives_chain:
    defaults=bytes.fromhex(fixture['selectorDefaultsHex'])
    lines=['        section data,data','fixture_selector_defaults: dc.b '+','.join(str(x) for x in defaults),'        even','fixture_alloc_plan:']
    if args.real_objectives_chain:
        lines += ['        dc.l '+','.join(str(x) for x in row) for row in fixture['allocRecords']]
    lines += ['fixture_alloc_end:','        section text,code']
    (out/'alloc-data.s').write_text('\n'.join(lines)+'\n')
(out/'expected.bin').write_bytes(expected)
(out/'comparison-mask.bin').write_bytes(comparison_mask)
toolroot=ROOT.parents[2] / 'F030Arcade/third_party/chorensha/tools'
vasm=Path(os.environ.get('VASM',toolroot/'vasmm68k_mot_mac')).resolve()
vlink=Path(os.environ.get('VLINK',toolroot/'vlink_mac')).resolve()
hatari=Path(shutil.which(os.environ.get('HATARI','hatari'))).resolve()
tos=Path(os.environ.get('TOS',ROOT.parents[2] / 'F030Arcade/third_party/tos/tos402.img')).resolve()
assemble=[str(vasm),str(out/'layers-fixture.s'),'-quiet','-Felf',
          '-m68000','-I'+str(ROOT/'src/target/falcon'),'-I'+str(ROOT/'src/common'),'-o',str(out/'layers.o'),'-L',str(out/'layers.lst')]
link=[str(vlink),str(out/'layers.o'),'-q','-Rstd','-b','ataritos','-tos-flags','1',
      '-e','_main','-M','-o',str(out/'PGLAYER.TOS')]
subprocess.run(assemble,cwd=out,check=True)
with (out/'PGLAYER.map').open('w') as log:
    subprocess.run(link,cwd=out,check=True,stdout=log,stderr=subprocess.STDOUT)
if args.arena_objectives_chain or args.real_objectives_chain or args.real_map_chain or args.real_stream_chain:
    (out/'dat').mkdir()
    for name in (('PANZEQUP.EQP','GAME001.SCN','MAP01.SET','MAP01.STM','TACMAP.TGF') if args.arena_objectives_chain or args.real_objectives_chain else ('PANZEQUP.EQP','GAME001.SCN','MAP01.SET','MAP01.STM') if args.real_map_chain else ('PANZEQUP.EQP','GAME001.SCN')):
        shutil.copyfile(args.resource_dir/name,out/'dat'/name.lower())
if args.arena_objectives_chain:
    (out/'exe').mkdir()
    shutil.copyfile(args.selector_exe,out/'exe/panzer.exe')
command=[str(hatari),'--machine','falcon','--cpulevel','3','--cpuclock','16',
         '--cpu-exact','true','--compatible','true','--frameskips','0','--fpu','none',
         '--memsize','4','--tos',str(tos),'--patch-tos','true','--mmu','true','--dsp','off',
         '--monitor','rgb','--sound','off','--fast-boot','true','--fast-forward','true',
         '--confirm-quit','off','--disable-video','on','--run-vbls','1200','--alert-level','fatal',
         'PGLAYER.TOS']
if args.keyboard_live:
    command[command.index('--fast-forward')+1]='false'
    command[-1:-1] = ['--cmd-fifo',str(out/'keyboard-control.fifo')]
sources=[ROOT/'src/common/layers.s',out/'layers-fixture.s',
         ROOT/'src/target/falcon/layers-fixture.s',Path(__file__)]
if args.startup_fill:
    sources += [ROOT/'src/common/viewport-fill.s',ROOT/'src/target/falcon/viewport-fill-fixture.s',ROOT/'src/target/falcon/startup-bitmap.s']
if args.backbuffer_boot:
    sources += [ROOT/'src/common/geometry.s',ROOT/'src/common/startup-viewport.s',ROOT/'src/common/graphics-boot.s',ROOT/'src/target/falcon/startup-bitmap.s']
if args.startup_bitmap:
    sources += [ROOT/'src/target/falcon/startup-bitmap.s']
if args.startup_viewport or args.startup_viewport_first:
    sources += [ROOT/'src/common/geometry.s',ROOT/'src/common/startup-viewport.s']
if args.unit_names or args.unit_finalizers or args.unit_records:
    sources += [ROOT/'src/common/unit-producers.s',ROOT/'src/common/strings.s']
if args.unit_records:
    sources.append(ROOT/'src/target/falcon/table-fixture-adapters.s')
if args.mouse_callback_poll:
    sources += [ROOT/'src/common/rng.s',ROOT/'src/common/mouse-callback.s',ROOT/'src/common/mouse-sampler.s',ROOT/'src/common/mouse-poll.s',ROOT/'src/target/falcon/mouse-sampler-fixture.s',ROOT/'src/target/falcon/mouse-callback-poll-fixture.s']
if args.mouse_callback:
    sources.append(ROOT/'src/common/mouse-callback.s')
if args.mouse_sampler:
    sources += [ROOT/'src/common/rng.s',ROOT/'src/common/mouse-sampler.s',ROOT/'src/common/mouse-poll.s',ROOT/'src/target/falcon/mouse-sampler-fixture.s']
if args.mouse_poll:
    sources += [ROOT/'src/common/rng.s',ROOT/'src/common/mouse-poll.s',ROOT/'src/target/falcon/mouse-poll-fixture.s']
if args.keyboard_live:
    sources += [ROOT/'src/common/rng.s',ROOT/'src/common/keyboard-poll.s',ROOT/'src/target/falcon/gemdos-keyboard-adapter.s',ROOT/'src/target/falcon/keyboard-live-fixture.s']
if args.keyboard_key:
    sources += [ROOT/'src/common/rng.s',ROOT/'src/common/keyboard-poll.s',ROOT/'src/target/falcon/keyboard-key-fixture.s']
if args.keyboard_present_negative:
    sources += [ROOT/'src/common/rng.s',ROOT/'src/common/keyboard-poll.s',ROOT/'src/target/falcon/keyboard-present-fixture.s']
if args.keyboard_gemdos:
    sources += [ROOT/'src/common/rng.s',ROOT/'src/common/keyboard-poll.s',ROOT/'src/target/falcon/gemdos-keyboard-adapter.s',ROOT/'src/target/falcon/keyboard-gemdos-fixture.s']
if args.keyboard_poll:
    sources += [ROOT/'src/common/rng.s',ROOT/'src/common/keyboard-poll.s',ROOT/'src/target/falcon/keyboard-poll-fixture.s']
if args.arena_objectives_chain:
    sources += [ROOT/'src/common/startup-boot.s',ROOT/'src/common/startup-viewport.s',ROOT/'src/common/graphics-boot.s',ROOT/'src/common/viewport-fill.s',ROOT/'src/target/falcon/startup-bitmap.s',ROOT/'src/target/falcon/executable-selectors.s',out/'exe/panzer.exe',out/'dat/panzequp.eqp',out/'dat/game001.scn',out/'dat/map01.set',out/'dat/map01.stm',out/'dat/tacmap.tgf']
    sources += [ROOT/'src/common'/n for n in ('layers.s','strings.s','geometry.s','loader.s','unit-producers.s','scenario-setup.s','scenario-header.s','scenario-map-setup.s','scenario-postmap.s','equipment-date.s','startup-producers.s','table-init.s','objectives.s','rng.s','unit-classes.s')]
    sources += [ROOT/'src/target/falcon'/n for n in ('gemdos-resource-adapter.s','arena-allocator.s','scenario-chain-fixture.s','startup-arena-classes-fixture.s')]
if args.real_objectives_chain:
    sources += [out/'alloc-data.s',out/'dat/panzequp.eqp',out/'dat/game001.scn',out/'dat/map01.set',out/'dat/map01.stm',out/'dat/tacmap.tgf']
    sources += [ROOT/'src/common'/n for n in ('layers.s','strings.s','geometry.s','loader.s','unit-producers.s','scenario-setup.s','scenario-header.s','scenario-map-setup.s','scenario-postmap.s','equipment-date.s','startup-producers.s','table-init.s','objectives.s','rng.s','unit-classes.s')]
    sources += [ROOT/'src/target/falcon'/n for n in ('gemdos-resource-adapter.s','table-alloc-fixture.s','scenario-chain-fixture.s','startup-classes-fixture.s')]
if args.scenario_map_setup:
    sources += [ROOT/'src/common/scenario-header.s',ROOT/'src/common/scenario-map-setup.s',ROOT/'src/target/falcon/table-fixture-adapters.s']
if args.real_map_chain:
    sources += [out/'dat/panzequp.eqp',out/'dat/game001.scn',out/'dat/map01.set',out/'dat/map01.stm',ROOT/'src/common/strings.s',ROOT/'src/common/geometry.s',ROOT/'src/common/loader.s',ROOT/'src/common/unit-producers.s',ROOT/'src/common/scenario-setup.s',ROOT/'src/common/scenario-header.s',ROOT/'src/common/scenario-map-setup.s',ROOT/'src/common/equipment-date.s',ROOT/'src/common/startup-producers.s',ROOT/'src/target/falcon/gemdos-resource-adapter.s',ROOT/'src/target/falcon/scenario-chain-fixture.s']
if args.real_stream_chain:
    sources += [out/'dat/panzequp.eqp',out/'dat/game001.scn']
    sources += [ROOT/'src/common/strings.s',ROOT/'src/common/unit-producers.s',ROOT/'src/common/scenario-setup.s',ROOT/'src/common/scenario-header.s',ROOT/'src/common/equipment-date.s',ROOT/'src/common/startup-producers.s',ROOT/'src/target/falcon/gemdos-resource-adapter.s',ROOT/'src/target/falcon/scenario-chain-fixture.s']
if args.startup_setup_scenario_chain:
    sources += [ROOT/'src/common/strings.s',ROOT/'src/common/unit-producers.s',ROOT/'src/common/scenario-setup.s',ROOT/'src/common/scenario-header.s',ROOT/'src/common/equipment-date.s',ROOT/'src/common/startup-producers.s',ROOT/'src/target/falcon/table-fixture-adapters.s',ROOT/'src/target/falcon/scenario-chain-fixture.s']
if args.scenario_setup:
    sources += [ROOT/'src/common/strings.s',ROOT/'src/common/scenario-setup.s',ROOT/'src/target/falcon/table-fixture-adapters.s']
if args.startup_scenario_chain:
    sources += [ROOT/'src/common/strings.s',ROOT/'src/common/unit-producers.s',ROOT/'src/common/scenario-header.s',ROOT/'src/common/equipment-date.s',ROOT/'src/common/startup-producers.s',ROOT/'src/target/falcon/table-fixture-adapters.s',ROOT/'src/target/falcon/scenario-chain-fixture.s']
if args.scenario_chain:
    sources += [ROOT/'src/common/strings.s',ROOT/'src/common/unit-producers.s',ROOT/'src/common/scenario-header.s',ROOT/'src/common/equipment-date.s',ROOT/'src/target/falcon/table-fixture-adapters.s',ROOT/'src/target/falcon/scenario-chain-fixture.s']
if args.scenario_header:
    sources += [ROOT/'src/common/scenario-header.s',ROOT/'src/target/falcon/table-fixture-adapters.s']
if args.equipment_date or args.country_dispatch:
    sources.append(ROOT/'src/common/equipment-date.s')
if args.startup:
    sources += [ROOT/'src/common/startup-producers.s',ROOT/'src/common/strings.s',ROOT/'src/target/falcon/table-fixture-adapters.s']
if args.tables:
    sources += [ROOT/'src/common/table-init.s',ROOT/'src/common/strings.s',ROOT/'src/target/falcon/table-fixture-adapters.s']
if args.objectives:
    sources.append(ROOT/'src/common/objectives.s')
record={'status':'Unproven','assemble':assemble,'link':link,'command':command,
        'sha256':{str(p):sha(p) for p in [vasm,vlink,hatari,tos,fixture_path,out/'PGLAYER.TOS',*sources]}}
try:
    with (out/'hatari.log').open('w') as log:
        if args.keyboard_live:
            proc=subprocess.Popen(command,cwd=out,stdin=subprocess.DEVNULL,stdout=log,stderr=subprocess.STDOUT)
            try:
                fifo=out/'keyboard-control.fifo'
                deadline=time.monotonic()+45
                record['keyboardInputs']=[]
                for i,scan in enumerate((0x39,0x4b)):
                    marker=out/f'KEY{i}.RDY'
                    while not (fifo.exists() and marker.exists()):
                        if proc.poll() is not None or time.monotonic()>deadline:
                            raise RuntimeError(f'live keyboard marker {i} not reached')
                        time.sleep(.02)
                    sent=[]
                    for action in ('keydown','keyup'):
                        with fifo.open('w') as control:control.write(f'hatari-event {action} 0x{scan:02x}\n')
                        sent.append({'event':action,'monotonic':time.monotonic()})
                        time.sleep(.12 if action=='keydown' else .05)
                    record['keyboardInputs'].append({'case':i,'ikbdScancode':scan,'readyMarker':marker.name,'events':sent})
                proc.wait(timeout=20)
            finally:
                if proc.poll() is None:proc.terminate();proc.wait(timeout=5)
        else:
            proc=subprocess.run(command,cwd=out,stdin=subprocess.DEVNULL,
                                stdout=log,stderr=subprocess.STDOUT,timeout=60)
    record['hatariReturncode']=proc.returncode
    result=out/'PGLAYER.OUT'
    actual=result.read_bytes() if result.is_file() else b''
    if proc.returncode or len(actual)!=len(expected) or any(m and x!=y for x,y,m in zip(actual,expected,comparison_mask)):
        raise RuntimeError(f'native layer readers differs from DOS: {len(actual)}/{len(expected)} bytes; see {out}')
    record.update(status='Verified layer contracts',bytesCompared=sum(comparison_mask),bytesSerialized=len(actual),resultSha256=sha(result),comparisonMaskSha256=sha(out/'comparison-mask.bin'))
    scope='captured callback-to-poll state with synthetic-arena checks' if args.mouse_callback_poll else 'captured callback globals with synthetic-arena checks' if args.mouse_callback else 'captured sampler and mouse outputs with synthetic-arena checks' if args.mouse_sampler else 'captured mouse destination/seed/registers with synthetic-arena checks' if args.mouse_poll else 'captured seed/registers and synthetic-arena checks' if args.keyboard_live or args.keyboard_key or args.keyboard_gemdos or args.keyboard_poll else 'resource-backed chain with independent bounded arena and relocated DOS expectations' if args.arena_objectives_chain else 'resource-backed scenario through objectives/classes; allocator and initial state captured' if args.real_objectives_chain else 'scenario close/map-name outputs; inline registers excluded' if args.scenario_map_setup else 'GEMDOS resource-backed chain through map loader; inline registers excluded' if args.real_map_chain else 'GEMDOS resource-backed chain outputs; inline registers excluded' if args.real_stream_chain else 'startup, setup/open and scenario outputs; inline registers excluded' if args.startup_setup_scenario_chain else 'scenario setup outputs; inline registers excluded' if args.scenario_setup else 'startup to scenario chain outputs; inline registers excluded' if args.startup_scenario_chain else 'selected chain outputs; inline registers excluded' if args.scenario_chain else 'selected header fields and local frame; inline registers excluded' if args.scenario_header else 'game arena and registers; stack excluded' if args.country_dispatch else 'selected producer-owned spans and registers' if args.startup else 'game-owned arenas/registers; released allocator bytes excluded' if args.tables else 'full arenas; inline volatile registers excluded' if args.unit_finalizers or args.unit_records else 'full arenas/registers'
    record['comparisonScope']=scope
    if args.mouse_callback_poll:
        record['capturedBytesCompared']=len(fixture['cases'])*85
        print(f'PASS native contracts: {len(fixture["cases"])} cases, {record["capturedBytesCompared"]} captured callback/poll state and register bytes plus synthetic-arena checks, Falcon030 4MB')
    elif args.mouse_callback:
        record['capturedBytesCompared']=len(fixture['cases'])*64
        print(f'PASS native contracts: {len(fixture["cases"])} cases, {record["capturedBytesCompared"]} captured callback state bytes plus synthetic-arena checks, Falcon030 4MB')
    elif args.mouse_sampler:
        record['capturedBytesCompared']=len(fixture['cases'])*45
        print(f'PASS native contracts: {len(fixture["cases"])} cases, {record["capturedBytesCompared"]} captured sample/lock/output/seed/register bytes plus synthetic-arena checks, Falcon030 4MB')
    elif args.mouse_poll:
        record['capturedBytesCompared']=len(fixture['cases'])*21
        print(f'PASS native contracts: {len(fixture["cases"])} cases, {record["capturedBytesCompared"]} captured output/seed/register bytes plus synthetic-arena checks, Falcon030 4MB')
    elif args.keyboard_live or args.keyboard_key or args.keyboard_gemdos or args.keyboard_poll:
        record['capturedBytesCompared']=len(fixture['cases'])*16
        print(f'PASS native contracts: {len(fixture["cases"])} cases, {record["capturedBytesCompared"]} captured seed/register bytes plus synthetic-arena checks, Falcon030 4MB')
    else:
        print(f'PASS native contracts: {len(fixture["cases"])} cases, {sum(comparison_mask)} compared bytes, {scope}, Falcon030 4MB')
finally:
    (out/'result.json').write_text(json.dumps(record,indent=2)+'\n')
