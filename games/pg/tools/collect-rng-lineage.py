#!/usr/bin/env python3
"""Retain first DOS RNG calls and mathematically relate later captured seeds."""
import hashlib,json
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[1];p=Path(sys.argv[1]);raw=p.read_bytes();r=json.loads(raw)
sha=lambda b:hashlib.sha256(b).hexdigest()
if r['status']!='CAPTURED' or r['problems'] or not r['hdd_unchanged'] or r['qemu_returncode'] or sha((ROOT/'game/EXE/PANZER.EXE').read_bytes())!=r['exe_sha256']:
 raise SystemExit('unaccepted DOS capture')
calls=r['rng_boot_calls'];stores=r['rng_boot_seed_stores']
if len(calls)!=10:raise SystemExit('missing boot transitions')
sys.path.insert(0,str(ROOT/'work'));import le_map
initial=le_map.d[le_map.page_off(le_map.objs[1][3])+0x74f0:][:4]
if initial!=bytes.fromhex(calls[0]['beforeSeedHex']):raise SystemExit('first live seed differs from LE initialized data')
def transition(x):return (x*0x41c64e6d+0x3039)&0xffffffff
for i,c in enumerate(calls):
 before=int.from_bytes(bytes.fromhex(c['beforeSeedHex']),'little');after=int.from_bytes(bytes.fromhex(c['afterSeedHex']),'little')
 if transition(before)!=after or (i and c['beforeSeedHex']!=calls[i-1]['afterSeedHex']):raise SystemExit('first boot sequence differs')
 if c['registersAfter']['EAX']!=(after>>16)&0x7fff:raise SystemExit('boot return differs')
def distance(target):
 # The multiplier is 1 mod 4 and increment odd, so the 32-bit LCG has a full
 # period. Lift one bit of the exponent at a time; this proves an equivalent
 # transition count, not that no other writer touched the seed.
 state=int.from_bytes(initial,'little');mul=0x41c64e6d;inc=0x3039;n=0;mask=0xffffffff
 for bit in range(32):
  if (state^target)&(1<<bit):state=(mul*state+inc)&mask;n|=1<<bit
  inc=(inc*(mul+1))&mask;mul=mul*mul&mask
 if state!=target:raise SystemExit('LCG inverse mismatch')
 return n
points=[]
for event in r['checkpoints']:
 path=p.parent/(event['name']+'.ram');b=path.read_bytes()
 if sha(b)!=event['ram_sha256'] or len(b)!=0x1000000:raise SystemExit('checkpoint RAM mismatch')
 seed=int.from_bytes(b[0x1e74f0:0x1e74f4],'little')
 points.append({'name':event['name'],'at':event['at'],'seed':seed,'equivalentTransitionsFromInitial':distance(seed),'ramSha256':event['ram_sha256']})
for event in r['loader_state']:
 if event['functionId']!='sub_0003AFF3':continue
 m=event['arena'];b=(p.parent/m['file']).read_bytes()
 if sha(b)!=m['sha256']:raise SystemExit('class arena mismatch')
 seed=int.from_bytes(b[0x74f0:0x74f4],'little')
 points.append({'name':'class-'+event['phase'],'at':event['at'],'seed':seed,'equivalentTransitionsFromInitial':distance(seed),'arenaSha256':m['sha256']})
print(json.dumps({'authority':r['exe_sha256'],'hddSha256':r['hdd_sha256'],'routeSha256':sha(raw),
 'probeSha256':r['rng_boot_probe_sha256'],'initialLESeedHex':initial.hex(),
 'firstCalls':calls,'explicitSeedCalls':stores,'checkpoints':points},indent=2))
