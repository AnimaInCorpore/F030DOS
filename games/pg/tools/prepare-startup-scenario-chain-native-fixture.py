#!/usr/bin/env python3
"""Join observed boot providers to selected scenario slices via an open-stream seam."""
import base64,hashlib,json,zlib
from pathlib import Path
root=Path(__file__).resolve().parents[1]
read=lambda n:json.loads((root/'tests/fixtures'/n).read_text())
startup=read('dos-startup-producers.json'); chain=read('dos-scenario-chain-native.json')
if startup['exeSha256']!=chain['authority']:raise SystemExit('authority mismatch')
decode=lambda e:zlib.decompress(base64.b64decode(e['arenaZlibBase64']))
equipment_before=decode(startup['events'][0]);country_before=decode(startup['events'][2]);
case=chain['cases'][0]; initial=bytes.fromhex(case['input']['stateSpans'][0]['hex'])
for o,n in ((0x13b3,18),(0x24a4,1240)):
 if equipment_before[o:o+n]!=initial[o:o+n]:raise SystemExit('startup input source differs')
if equipment_before[0x1d34c:0x1d34f]!=initial[0x1d34c:0x1d34f]:raise SystemExit('startup path differs')
spans=case['input']['stateSpans']
spans.extend([{'offset':0x179b0,'hex':equipment_before[0x179b0:0x179b0+0x57e4].hex()},
              {'offset':0xf23c,'hex':country_before[0xf23c:0xf23c+672].hex()},
              {'offset':0x1067c,'hex':country_before[0x1067c:0x10694].hex()},
              {'offset':0x3006c,'hex':initial[0x21a4:0x21a8].hex()}])
boot=[]
for c in startup['calls'][1:]:
 kind=c['kind'].split('-')[0];b=c['registersBefore'];a=c['registersAfter']
 item={'kind':kind,'eax':a['EAX']}
 if kind=='open':item['path']=c['path']
 if kind=='read':item.update(size=b['EDX'],count=b['EBX'],stream=b['ECX'],hex=c['dataHex'])
 if kind=='close':item['stream']=b['EAX']
 boot.append(item)
country=read('dos-country-dispatch-native.json')
country_out=bytes.fromhex(country['cases'][1]['output']['stateSpans'][0]['hex'])
case['output']['stateSpans'].extend({'offset':o,'hex':country_out[o:o+n].hex()} for o,n in ((0x1067c,24),(0xf23c,672)))
case['calls']=boot+case['calls'];case['implementationSymbol']='startup_scenario_chain_fixture'
chain['startupFixtureSha256']=hashlib.sha256((root/'tests/fixtures/dos-startup-producers.json').read_bytes()).hexdigest()
chain['scope']='boot producers -> supplied open scenario stream -> header, no-dialog country, units'
print(json.dumps(chain,separators=(',',':')))
