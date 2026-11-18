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
ROOT=Path(__file__).resolve().parents[1]
def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--out',type=Path,required=True)
parser.add_argument('--unit-records',action='store_true',help='check decoded unit record producer chain')
parser.add_argument('--unit-names',action='store_true',help='check decoded unit naming')
parser.add_argument('--unit-finalizers',action='store_true',help='check inline decoded unit finalizers')
parser.add_argument('--tables',action='store_true',help='check boot table producer contracts')
parser.add_argument('--objectives',action='store_true',help='check objective-list contracts')
parser.add_argument('--dispatch',action='store_true',help='check wrapper and indirect-reader contracts')
args=parser.parse_args()
if sum((args.tables,args.objectives,args.dispatch,args.unit_names,args.unit_finalizers,args.unit_records))>1:
    parser.error('select one contract family')
out=args.out.resolve()
out.mkdir(parents=True,exist_ok=False)
fixture_path=ROOT/'tests/fixtures'/('dos-unit-producer-chain.json' if args.unit_records else 'dos-unit-names.json' if args.unit_names else 'dos-unit-finalizers.json' if args.unit_finalizers else 'dos-table-init.json' if args.tables else 'dos-objectives.json' if args.objectives else 'dos-layer-dispatch.json' if args.dispatch else 'dos-layers.json')
fixture=json.loads(fixture_path.read_text())
if sha(ROOT/'game/EXE/PANZER.EXE')!=fixture['authority']:
    raise ValueError('wrong DOS build')
arena_size=max(0x33240,max(span['offset']+len(bytes.fromhex(span['hex']))
    for c in fixture['cases'] for span in (c['input']['stateSpans']+c['output'].get('stateSpans',[]))))
arena_size=(arena_size+3)&~3
register_bytes=0 if args.unit_finalizers or args.unit_records else 12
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
    if args.tables or args.unit_records:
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
    if args.unit_names:
        body += [f"        movea.l #${c['input']['nameTemporary']:x},a1"]
    if args.unit_finalizers:
        registers=[c['input']['slot'],c['input']['side'],int(c['input']['reserve'])]
    body += ['        lea state,a0',*[f"        move.l #${value:x},d{n}" for n,value in enumerate(registers)],
             f"        bsr {c.get('implementationSymbol',c['functionId'])}",'        lea returned,a1',
             '        bsr save_registers','        lea state,a0',f'        move.l #{arena_size},d0',
             '        bsr write_output']
    if register_bytes:
        body += ['        lea returned,a0','        moveq #12,d0','        bsr write_output']
if args.tables or args.unit_records:
    body=[line.replace('        bsr save_registers','        bsr save_registers\n        move.l table_cursor,d3\n        cmp.l table_end,d3\n        bne failed') for line in body]
source=(ROOT/'src/target/falcon/layers-fixture.s').read_text()
if args.unit_names or args.unit_finalizers or args.unit_records:
    source=source.replace('        include "layers.s"','        include "strings.s"\n        include "unit-producers.s"\n; N/A - unresolved optional random producer must not execute in this fixture.\nsub_0003AF00: bra failed')
if (args.unit_names or args.unit_finalizers) and not args.unit_records:
    source += '\n        section text,code\n; N/A - unit-row stream path is outside this fixture.\npg_read: bra failed\n'
if args.unit_records:
    source=source.replace('        include "unit-producers.s"','        include "unit-producers.s"\n        include "table-fixture-adapters.s"')
if args.tables:
    source=source.replace('        include "layers.s"','        include "strings.s"\n        include "table-init.s"\n        include "table-fixture-adapters.s"')
if args.objectives:
    source=source.replace('        include "layers.s"','        include "layers.s"\n        include "objectives.s"\n; N/A - any DOS fatal-exit path fails this bounded fixture harness.\nsub_00063D41: bra failed')
source=source.replace('; CASE_BODIES','\n'.join(body)).replace('; INPUT_DATA','\n'.join(data))
source=source.replace('ARENA_SIZE',str(arena_size))
(out/'layers-fixture.s').write_text(source)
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
command=[str(hatari),'--machine','falcon','--cpulevel','3','--cpuclock','16',
         '--cpu-exact','true','--compatible','true','--frameskips','0','--fpu','none',
         '--memsize','4','--tos',str(tos),'--patch-tos','true','--mmu','true','--dsp','off',
         '--monitor','rgb','--sound','off','--fast-boot','true','--fast-forward','true',
         '--confirm-quit','off','--disable-video','on','--run-vbls','1200','--alert-level','fatal',
         'PGLAYER.TOS']
sources=[ROOT/'src/common/layers.s',out/'layers-fixture.s',
         ROOT/'src/target/falcon/layers-fixture.s',Path(__file__)]
if args.unit_names or args.unit_finalizers or args.unit_records:
    sources += [ROOT/'src/common/unit-producers.s',ROOT/'src/common/strings.s']
if args.unit_records:
    sources.append(ROOT/'src/target/falcon/table-fixture-adapters.s')
if args.tables:
    sources += [ROOT/'src/common/table-init.s',ROOT/'src/common/strings.s',ROOT/'src/target/falcon/table-fixture-adapters.s']
if args.objectives:
    sources.append(ROOT/'src/common/objectives.s')
record={'status':'Unproven','assemble':assemble,'link':link,'command':command,
        'sha256':{str(p):sha(p) for p in [vasm,vlink,hatari,tos,fixture_path,out/'PGLAYER.TOS',*sources]}}
try:
    with (out/'hatari.log').open('w') as log:
        proc=subprocess.run(command,cwd=out,stdin=subprocess.DEVNULL,
                            stdout=log,stderr=subprocess.STDOUT,timeout=60)
    record['hatariReturncode']=proc.returncode
    result=out/'PGLAYER.OUT'
    actual=result.read_bytes() if result.is_file() else b''
    if proc.returncode or len(actual)!=len(expected) or any(m and x!=y for x,y,m in zip(actual,expected,comparison_mask)):
        raise RuntimeError(f'native layer readers differs from DOS: {len(actual)}/{len(expected)} bytes; see {out}')
    record.update(status='Verified layer contracts',bytesCompared=sum(comparison_mask),bytesSerialized=len(actual),resultSha256=sha(result),comparisonMaskSha256=sha(out/'comparison-mask.bin'))
    scope='game-owned arenas/registers; released allocator bytes excluded' if args.tables else 'full arenas; inline volatile registers excluded' if args.unit_finalizers or args.unit_records else 'full arenas/registers'
    print(f'PASS native contracts: {len(fixture["cases"])} cases, {sum(comparison_mask)} DOS bytes, {scope}, Falcon030 4MB')
finally:
    (out/'result.json').write_text(json.dumps(record,indent=2)+'\n')
