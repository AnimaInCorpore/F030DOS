#!/usr/bin/env python3
"""N/A - retain original boot table producers and exact resource/allocator calls."""
import argparse
import hashlib
import json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
def sha(b):return hashlib.sha256(b).hexdigest()
p=argparse.ArgumentParser(description=__doc__);p.add_argument('route',type=Path);a=p.parse_args();raw=a.route.read_bytes();r=json.loads(raw)
if r['status']!='CAPTURED' or r['qemu_returncode'] or not r['hdd_unchanged']:raise ValueError('completed unchanged route required')
exe=(ROOT/'game/EXE/PANZER.EXE').read_bytes()
if sha(exe)!=r['exe_sha256']:raise ValueError('DOS authority differs')
def data(info):
 b=(a.route.parent/info['file']).read_bytes()
 if len(b)!=info['bytes'] or sha(b)!=info['sha256']:raise ValueError('capture identity differs')
 return b
cases=[]
for name in ('sub_00038817','sub_00038C91'):
 events={e['phase']:e for e in r['table_producers'] if e['functionId']==name};before,after=events['entry'],events['exit'];arena0,arena1=data(before['arena']),data(after['arena'])
 if name=='sub_00038817':
  ranges=[(0xba94,240),(0x21c0,15),(0x21be,2),(0xba84,16),(0xccb4,1),(0xcc92,15),(0xca54,300),(0xcca1,15),(0xcbec,60),(0xcbe0,12),(0xcc28,16),(0x1dd72,64)]
  inputs=ranges+[(0x21b9,1),(0x1469,16),(0x1d338,20)]
  defaults=bytes.fromhex(before['selectorDefaults']['hex'])
  if defaults!=exe[0x582a4+0x2708f:0x582a4+0x2708f+15]:raise ValueError('live code-object selector constants differ')
 else:
  ranges=[(0xcba0,60),(0xbe04,128),(0x17934,4),(0xcb84,4)]
  inputs=ranges+[(0x21b9,1),(0x21be,1),(0xba94,240),(0x21c0,15),(0xcca1,15),(0xcc8e,4)]
 def spans(arena,rs):return [dict(offset=o,hex=arena[o:o+n].hex()) for o,n in rs]
 calls=[]
 for e in r['table_calls']:
  if e['functionId']!=name or e['kind']=='fill':continue
  b,z=e['registersBefore'],e['registersAfter'];kind=e['kind']
  c=dict(kind=kind,callVaddr=e['callVaddr'],eax=z['EAX'])
  if kind=='open':
   if b['EAX']!=0x1e0000+0x1dd72:raise ValueError('table open path address differs')
   c['path']=arena1[0x1dd72:arena1.index(0,0x1dd72)].decode('ascii')
  if kind=='read':c.update(size=b['EDX'],count=b['EBX'],stream=b['ECX'],hex=data(e['data']).hex())
  if kind=='allocate':c.update(count=b['EAX'],size=b['EDX'],pointer=z['EAX'])
  if kind=='free':c['pointer']=b['EAX']
  if kind=='close':c['stream']=b['EAX']
  calls.append(c)
 live={}
 for call in calls:
  if call['kind']=='allocate':live[call['pointer']]=call['count']*call['size']
  elif call['kind']=='free':live.pop(call['pointer'],None)
 outputs=spans(arena1,ranges)+[dict(offset=blob['address']-0x1e0000,hex=data(blob)[:live[blob['address']]].hex()) for blob in after['allocations'] if blob['address'] in live]
 transient=[dict(offset=blob['address']-0x1e0000,bytes=blob['bytes']) for blob in after['allocations']]
 c=dict(functionId=name,kind='connected-boot',input=dict(stateSpans=spans(arena0,inputs),**{k.lower():before['registers'][k] for k in ('EAX','EDX','EBX')}),output=dict(stateSpans=outputs,**{k.lower():after['registers'][k] for k in ('EAX','EDX','EBX')}),calls=calls,transientSpans=transient,registersBefore=before['registers'],registersAfter=after['registers'])
 if name=='sub_00038817':c['selectorDefaults']=before['selectorDefaults']
 cases.append(c)
resource=(ROOT/'game/DAT/TACMAP.TGF').read_bytes();readbytes=b''.join(bytes.fromhex(c['hex']) for c in cases[0]['calls'] if c['kind']=='read')
if resource!=readbytes:raise ValueError('reads do not exactly cover pristine TACMAP.TGF')
f=dict(authority=r['exe_sha256'],routeSha256=sha(raw),command=r['command'],probeSha256=r['objective_probe_sha256'],collectorSha256=sha(Path(__file__).read_bytes()),hddSha256=r['hdd_sha256'],qemuSha256=r['qemu_sha256'],virtualBase=0x1e0000,resource=dict(name='TACMAP.TGF',bytes=len(resource),sha256=sha(resource)),cases=cases)
out=ROOT/'tests/fixtures/dos-table-init.json';out.write_text(json.dumps(f,indent=2)+'\n');print(out)
