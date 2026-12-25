#!/usr/bin/env python3
"""Link DOS header, country and unit witnesses into one native fixture."""
import base64,hashlib,json,zlib
from pathlib import Path
root=Path(__file__).resolve().parents[1]
read=lambda name:json.loads((root/'tests/fixtures'/name).read_text())
h=read('dos-scenario-header.json');u=read('dos-unit-producer-chain.json');c=read('dos-country-dispatch-native.json')
if len({h['authority'],u['authority'],c['authority']})!=1:raise SystemExit('authority mismatch')
entry,exit=h['events']; initial=zlib.decompress(base64.b64decode(entry['arenaZlibBase64']));header_out=zlib.decompress(base64.b64decode(exit['arenaZlibBase64']))
stream=h['calls'][0]['stream']
if int.from_bytes(initial[0x21a4:0x21a8],'little')!=stream:raise SystemExit('header stream mismatch')
raw=(root/'game/DAT/GAME001.SCN').read_bytes()
header_payload=b''.join(bytes.fromhex(x['hex']) for x in h['calls'])
case=u['cases'][0]
unit_payload=b''.join(bytes.fromhex(x['hex']) for x in case['calls'])
if header_payload+unit_payload!=raw:raise SystemExit('read boundaries differ from GAME001')
# Verify providers whose values are required at the header/dispatcher seam.
country_before=bytes.fromhex(c['cases'][0]['input']['stateSpans'][0]['hex'])
for o,n in ((0x179b0,0x57e4),(0x24a4,1240),(0xf23c,672),(0xf22c,8),(0x1067b,25)):
 if initial[o:o+n]!=country_before[o:o+n]:raise SystemExit(f'country provider differs at {o:x}')
# Name suffix/mode and initial unit records belong to the already-entered loader.
for span in case['input']['stateSpans']:
 o=span['offset'];b=bytes.fromhex(span['hex'])
 if o in (0x21a4,0x2b2d) or 0x179b0<=o<0x179b0+0x57e4:continue
 if initial[o:o+len(b)]!=b:raise SystemExit(f'unit input provider differs at {o:x}')
expected=bytes.fromhex(c['cases'][1]['output']['stateSpans'][0]['hex'])
outputs=[{'offset':0x179b0,'hex':expected[0x179b0:0x179b0+0x57e4].hex()},
         {'offset':0x178fc,'hex':expected[0x178fc:0x17900].hex()}]
outputs.extend(case['output']['stateSpans'])
for o,n in ((0x1dd68,10),(0x179a8,4),(0x1ddbc,8),(0x2ad9,1),(0x2adf,4),(0x2b81,4),(0x28ef3,1),(0x28ef5,2),(0x1d29c,4),(0x1ddca,2),(0x11b3c,80),(0x108bc,4),(0xf15c,8),(0x178cc,4)):
 outputs.append({'offset':o,'hex':header_out[o:o+n].hex()})
frame=bytes.fromhex(exit['frameHex'])
outputs.extend({'offset':0x30000+0x6c-off,'hex':frame[0x6c-off:0x6c-off+n].hex()} for off,n in ((0x14,2),(0x10,2),(0x18,2),(0x24,4)))
calls=[{'kind':'read','size':x['itemSize'],'count':x['itemCount'],'stream':stream,'eax':x['returnedItems'],'hex':x['hex']} for x in h['calls']]
calls.extend({'kind':'read','size':x['size'],'count':x['count'],'stream':stream,'eax':x['eax'],'hex':x['hex']} for x in case['calls'])
b=entry['registers']
result={'authority':h['authority'],'sourceFixtureSha256':{n:hashlib.sha256((root/'tests/fixtures'/n).read_bytes()).hexdigest() for n in ('dos-scenario-header.json','dos-unit-producer-chain.json','dos-country-dispatch-native.json')},'resourceSha256':hashlib.sha256(raw).hexdigest(),'scope':'header -> no-dialog country -> unit records; original loader entry is a fixture seam',
 'cases':[{'functionId':'sub_00037216','implementationSymbol':'scenario_chain_fixture',
 'input':{'eax':b['EAX'],'edx':b['EDX'],'ebx':b['EBX'],'stateSpans':[{'offset':0,'hex':initial.hex()},{'offset':0x30000,'hex':entry['frameHex']}]},
 'output':{'stateSpans':outputs},'transientSpans':[{'offset':0,'bytes':len(initial)}],'calls':calls}]}
print(json.dumps(result,separators=(',',':')))
