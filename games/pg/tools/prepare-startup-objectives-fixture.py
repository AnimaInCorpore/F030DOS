#!/usr/bin/env python3
"""Join captured table, map, objective and same-run class witnesses."""
import base64,hashlib,json,zlib
from pathlib import Path
root=Path(__file__).resolve().parents[1]
read=lambda n:json.loads((root/'tests/fixtures'/n).read_text())
chain=read('dos-startup-map-native.json');tables=read('dos-table-init.json');obj=read('dos-objectives.json')['cases'][0]
route_path=root/'work/qemu_out/scenario-setup-20261026/route.json'; route=json.loads(route_path.read_text()); sha=lambda b:hashlib.sha256(b).hexdigest()
if route['status']!='CAPTURED' or route['problems'] or not route['hdd_unchanged'] or len({chain['authority'],tables['authority'],route['exe_sha256']})!=1:raise SystemExit('route authority mismatch')
def arena(phase):
 e=next(x for x in route['loader_state'] if x['functionId']=='sub_0003AFF3' and x['phase']==phase);m=e['arena'];b=(route_path.parent/m['file']).read_bytes()
 if len(b)!=m['bytes'] or sha(b)!=m['sha256']:raise SystemExit('class arena mismatch')
 return b,e
cb,ce=arena('entry');ca,co=arena('exit');case=chain['cases'][0]
initial=bytes.fromhex(case['input']['stateSpans'][0]['hex'])
if initial[0x74f0:0x74f4]!=cb[0x74f0:0x74f4]:raise SystemExit('same-route seed continuity mismatch')
if cb[0x28eee]!=2:raise SystemExit('unexpected inline count')
# The source selector has an object-1 fixup; use its shipped bytes, never an
# object-2 guess, and verify them against the captured DOS fixture.
defaults=bytes.fromhex(tables['cases'][0]['selectorDefaults']['hex'])
exe=(root/'game/EXE/PANZER.EXE').read_bytes()
if defaults!=exe[0x7f333:0x7f333+15]:raise SystemExit('selector bytes mismatch')
case['input']['stateSpans'].extend(tables['cases'][0]['input']['stateSpans'])
for s in tables['cases'][1]['input']['stateSpans']:
 if s['offset'] in (0xcba0,0xbe04,0x17934,0xcb84):case['input']['stateSpans'].append(s)
# Compare all live table payloads and zero-filled allocated tails.  Map
# output spans overwrite the first loaded cells of the zeroed allocations.
table_outputs=tables['cases'][0]['output']['stateSpans']
live=[x for x in table_outputs if x['offset']>=0x30000 or x['offset'] in (0xba94,0x21c0,0x21be,0xba84,0xccb4,0xcc92,0xca54,0xcca1,0xcbec)]
alloc_outputs=tables['cases'][1]['output']['stateSpans']
alloc=[x for x in alloc_outputs if x['offset']>=0x30000 or x['offset'] in (0xcba0,0xbe04,0x17934,0xcb84)]
case['output']['stateSpans']=live+alloc+case['output']['stateSpans']
case['output']['stateSpans'].extend(obj['output']['stateSpans'])
for o,n in ((0x74f0,4),(0x10694,400),(0x1dd92,4),(0x28eee,1)):
 case['output']['stateSpans'].append({'offset':o,'hex':ca[o:o+n].hex()})
case['output']['stateSpans'].extend([{'offset':0x30084,'hex':obj['output']['eax'].to_bytes(4,'little').hex()},
 {'offset':0x30088,'hex':co['registers']['EAX'].to_bytes(4,'little').hex()},
 {'offset':0x3008c,'hex':cb[0x74f0:0x74f4].hex()}])
for o,n in ((0x28eed,1),(0x2b84,1),(0x2c15,2)):
 case['output']['stateSpans'].append({'offset':o,'hex':cb[o:o+n].hex()})
case['implementationSymbol']='startup_to_classes_fixture'
# Captured virtual allocation order is an explicit fixture-only seam.
records=[]
for c in tables['cases']:
 for call in c['calls']:
  if call['kind']=='allocate':records.append([1,call['count'],call['size'],call['eax']])
  elif call['kind']=='free':records.append([2,0,0,call['pointer']])
if len(records)!=21:raise SystemExit('unexpected allocation plan')
chain['allocRecords']=records;chain['selectorDefaultsHex']=defaults.hex()
chain['tableFixtureSha256']=sha((root/'tests/fixtures/dos-table-init.json').read_bytes())
chain['objectiveFixtureSha256']=sha((root/'tests/fixtures/dos-objectives.json').read_bytes())
chain['sameRouteClassEntrySha256']=sha(cb);chain['sameRouteClassExitSha256']=sha(ca);chain['sameRouteSha256']=sha(route_path.read_bytes())
end=max(s['offset']+len(bytes.fromhex(s['hex'])) for s in case['output']['stateSpans'])
case['transientSpans']=[{'offset':0,'bytes':(max(0x33240,end)+3)&~3}]
chain['scope']='table resource, captured allocator plan, startup and scenario through objectives/classes; mixed initial state'
print(json.dumps(chain,separators=(',',':')))
