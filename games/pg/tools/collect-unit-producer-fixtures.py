#!/usr/bin/env python3
"""N/A - retain original DOS naming and inline unit-finalization expectations."""
import argparse
import hashlib
import json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
def sha(b):return hashlib.sha256(b).hexdigest()
p=argparse.ArgumentParser(description=__doc__);p.add_argument('route',type=Path);a=p.parse_args();raw=a.route.read_bytes();r=json.loads(raw)
if r['status']!='CAPTURED' or r['qemu_returncode'] or not r['hdd_unchanged']:raise ValueError('completed unchanged DOS route required')
if sha((ROOT/'game/EXE/PANZER.EXE').read_bytes())!=r['exe_sha256']:raise ValueError('DOS authority differs')
common=dict(authority=r['exe_sha256'],routeSha256=sha(raw),command=r['command'],probeSha256=r['unit_producer_probe_sha256'],collectorSha256=sha(Path(__file__).read_bytes()),hddSha256=r['hdd_sha256'],qemuSha256=r['qemu_sha256'],virtualBase=0x1e0000)
for key,out,count in [('unit_names','dos-unit-names.json',45),('unit_finalizers','dos-unit-finalizers.json',32)]:
 cases=r[key]
 if len(cases)!=count or sum(c['kind']=='connected-poland' for c in cases)!=22:raise ValueError('unit witnesses missing')
 for c in cases:
  if key=='unit_names' and any(c['registersBefore'][k]!=c['registersAfter'][k] for k in ('EBX','ECX','ESI','EDI','EBP')):raise ValueError('DOS naming preservation differs')
  if key=='unit_finalizers':
   # Target alias covers only these inline ranges, never the whole scenario loader.
   c['implementationSymbol']='sub_00037216_unit_finalize'
   c['input']['reserve']=c['slice']=='reserve-finalizer'
  else:c['implementationSymbol']='sub_0002A980'
 (ROOT/'tests/fixtures'/out).write_text(json.dumps(dict(**common,cases=cases),indent=2)+'\n')
bounds={e['phase']:e for e in r['unit_producer_boundaries']}
entry,exit=bounds['entry'],bounds['exit']
resource=(ROOT/'game/DAT/GAME001.SCN').read_bytes()
if bytes.fromhex(exit['authoredCoordinatesHex'])!=resource[37:117]:raise ValueError('authored list does not match original resource')
# Retain all raw row reads, paired at the original consumer call sites.
reads=[e for e in r['loader_reads'] if 0x377D6<=e['callVaddr']<=0x378AE or 0x37A79<=e['callVaddr']<=0x37B51]
payload=bytearray()
for e in reads:
 b=(a.route.parent/e['data']['file']).read_bytes()
 if sha(b)!=e['data']['sha256']:raise ValueError('row read data differs')
 payload+=b
if len(reads)!=198 or payload!=resource[139:]:raise ValueError('row reads do not cover 22 original records')
fixture=dict(**common,functionId='sub_00037216',slice='unit-producer-chain',entry=entry,exit=exit,rawRowsHex=payload.hex(),rawRowReads=[{k:e[k] for k in ('callVaddr','destination','itemSize','itemCount','returnedItems','fileOffset')} for e in reads],resource=dict(name='GAME001.SCN',sha256=sha(resource),bytes=len(resource)))
spans=[dict(offset=0x11c54,hex=entry['unitsHex']),dict(offset=0x2b2d,hex=entry['countersHex'])]
seen=set()
for c in r['unit_finalizers']:
 if c['kind']!='connected-poland':continue
 for span in c['input']['stateSpans']:
  if 0x11c54<=span['offset']<0x179b0 or span['offset']==0x2b31:continue
  identity=(span['offset'],span['hex'])
  if identity not in seen:spans.append(span);seen.add(identity)
stream=reads[0]['stream']
spans.append(dict(offset=0x21a4,hex=stream.to_bytes(4,'little').hex()))
calls=[dict(kind='read',size=e['itemSize'],count=e['itemCount'],stream=e['stream'],eax=e['returnedItems'],hex=(a.route.parent/e['data']['file']).read_bytes().hex(),callVaddr=e['callVaddr']) for e in reads]
case=dict(functionId='sub_00037216',implementationSymbol='sub_00037216_units',slice='unit-records',kind='connected-poland',input=dict(stateSpans=spans,eax=stream,edx=entry['registers']['EDX'],ebx=entry['registers']['EBX'],activeCountsHex=entry['activeCountsHex'],reserveCountsHex=entry['reserveCountsHex']),output=dict(stateSpans=[dict(offset=0x11c54,hex=exit['unitsHex']),dict(offset=0x2b2d,hex=exit['countersHex'])]),calls=calls)
consumer=next(e for e in r['loader_state'] if e['functionId']=='sub_0003AFF3' and e['phase']=='entry')
consumer_arena=(a.route.parent/consumer['arena']['file']).read_bytes()
if sha(consumer_arena)!=consumer['arena']['sha256'] or consumer_arena[0x11c54:0x11c54+200*98]!=bytes.fromhex(exit['unitsHex']):raise ValueError('produced units differ at class-setup consumer')
fixture['downstreamConsumer']=dict(functionId='sub_0003AFF3',arenaSha256=sha(consumer_arena),unitsSha256=sha(bytes.fromhex(exit['unitsHex'])))
fixture['cases']=[case]
(ROOT/'tests/fixtures/dos-unit-producer-chain.json').write_text(json.dumps(fixture,indent=2)+'\n')
print('Retained 45 names, 32 finalizers, 198 raw field reads and complete unit/counter boundaries')
