#!/usr/bin/env python3
"""Relocate DOS-observed output spans to an independent bounded arena layout.

The emulator executes an allocator, not the recorded allocation plan. This
host-side calculation is solely a comparison normalization of virtual pointers.
"""
import hashlib,json,sys
from pathlib import Path
root=Path(__file__).resolve().parents[1];path=root/'tests/fixtures/dos-startup-objectives-native.json';f=json.loads(path.read_text());case=f['cases'][0]
slots=[];active={};top=0
for kind,count,size,old in f['allocRecords']:
 if kind==1:
  n=count*size
  if not 0<n<=65536:raise ValueError('outside allocator scope')
  slot=next((x for x in slots if not x['active'] and x['capacity']>=n),None)
  if slot is None:
   slot={'offset':top,'capacity':(n+1)&~1,'active':False};slots.append(slot);top+=slot['capacity']
  if top>65536 or len(slots)>32 or old in active:raise ValueError('invalid allocation plan')
  slot['active']=True;active[old]=(0x220000+slot['offset'],n,slot)
 elif kind==2:
  if old not in active:raise ValueError('invalid free')
  active.pop(old)[2]['active']=False
 else:raise ValueError('unknown allocation event')
relocations=sorted((old,new,size) for old,(new,size,_) in active.items())
def translate(value):
 for old,new,size in relocations:
  if old<=value<old+size:return new+(value-old)
 return value
pointer_spans={0xcbec,0xcba0,0xbe04,0x17934,0xcb84,0xcb88,0xcbe0}
translated=[]
for span in case['output']['stateSpans']:
 off=span['offset'];data=bytearray.fromhex(span['hex'])
 if off>=0x40000:
  absolute=0x1e0000+off;mapped=translate(absolute)
  if mapped==absolute:raise ValueError(f'unmapped captured allocation {absolute:x}')
  off=mapped-0x1e0000
 if span['offset'] in pointer_spans:
  if len(data)%4:raise ValueError('invalid pointer span')
  for i in range(0,len(data),4):
   value=int.from_bytes(data[i:i+4],'little');mapped=translate(value)
   if 0x370000<=value<0x380000 and mapped==value:raise ValueError(f'unmapped live pointer {value:x}')
   data[i:i+4]=mapped.to_bytes(4,'little')
 translated.append({'offset':off,'hex':data.hex()})
translated.extend([{'offset':0x30090,'hex':top.to_bytes(4,'little').hex()},
                   {'offset':0x30094,'hex':len(slots).to_bytes(4,'little').hex()}])
# Replace the captured country word stream with a runtime executable read.
# Its captured bytes remain an independently checked output expectation.
initial=case['input']['stateSpans'][0]
if initial['offset']!=0:raise ValueError('unexpected initial arena span')
arena=bytearray.fromhex(initial['hex']); country=bytes(arena[0x24a4:0x24a4+1240])
exe=(root/'game/EXE/PANZER.EXE').read_bytes()
if hashlib.sha256(exe).hexdigest()!=f['authority'] or country!=exe[0xbd748:0xbd748+1240]:raise ValueError('country stream source mismatch')
arena[0x24a4:0x24a4+1240]=bytes(1240)
translated.append({'offset':0x24a4,'hex':country.hex()})
# These initialized slices feed the represented producers. Do not overwrite
# adjacent runtime state from the executable.
for offset,size in ((0xc18,16),(0x21d6,120),(0x137c,17),(0x13a4,15),(0x13b3,18),(0x1469,16),(0x2c13,512)):
 template=bytes(arena[offset:offset+size]); file_offset=0xbb2a4+offset
 if template!=exe[file_offset:file_offset+size]:raise ValueError('template source mismatch')
 arena[offset:offset+size]=bytes(size)
 translated.append({'offset':offset,'hex':template.hex()})
initial['hex']=arena.hex()
# Other fixture overlays can cover the same sources; remove them there too.
for span in case['input']['stateSpans'][1:]:
 data=bytearray.fromhex(span['hex']); begin=span['offset']; end=begin+len(data)
 for offset,size in ((0x24a4,1240),(0x21d6,120),(0xc18,16),(0x137c,17),(0x13a4,15),(0x13b3,18),(0x1469,16),(0x2c13,512)):
  lo=max(begin,offset);hi=min(end,offset+size)
  if lo<hi:data[lo-begin:hi-begin]=bytes(hi-lo)
 span['hex']=data.hex()
# Remove broad captured runtime blocks that the selected producer chain does
# not need; the synthetic local frame is initialized to zero as well. The native
# DOS-output comparison validates this selected-route reduction, not all paths.
for span in case['input']['stateSpans']:
 data=bytearray.fromhex(span['hex']);begin=span['offset'];end=begin+len(data)
 for lo,hi in ((0,0x21b9),(0x3000,0x74f0),(0x74f4,0xba84),(0x2a000,0x30000),(0x30000,0x33240)):
  start=max(begin,lo);stop=min(end,hi)
  if start<stop:data[start-begin:stop-begin]=bytes(stop-start)
 span['hex']=data.hex()
frames=[s for s in case['input']['stateSpans'] if s['offset']==0x30000 and len(bytes.fromhex(s['hex']))==108]
if len(frames)!=1 or any(bytes.fromhex(frames[0]['hex'])):raise ValueError('synthetic frame was not cleared')
case['input']['stateSpans'].remove(frames[0])
# Retain explicitly bounded selected input slices from the composed DOS
# snapshots. These include unresolved fields, so they are not a boot contract.
composed=bytearray(0x50000)
for span in case['input']['stateSpans']:
 data=bytes.fromhex(span['hex']);o=span['offset'];composed[o:o+len(data)]=data
# Selected startup writes are instruction-checked and match a direct DOS
# table-producer entry, but intervening boot behavior is not represented.
route_path=root/'work/qemu_out/objectives-20261023-3/route.json'
route=json.loads(route_path.read_text())
if route['status']!='CAPTURED' or route['problems'] or not route['hdd_unchanged'] or route['exe_sha256']!=f['authority']:raise ValueError('unaccepted startup witness')
e=next(e for e in route['table_producers'] if e['functionId']=='sub_00038817' and e['phase']=='entry')
snap=(route_path.parent/e['arena']['file']).read_bytes()
if len(snap)!=e['arena']['bytes'] or hashlib.sha256(snap).hexdigest()!=e['arena']['sha256']:raise ValueError('startup snapshot mismatch')
for o,expected in ((0x21b9,b'\x01'),(0x1dda4,b'\x04\x00\x06\x00')):
 if snap[o:o+len(expected)]!=expected or composed[o:o+len(expected)]!=expected:raise ValueError('startup initializer differs')
 translated.append({'offset':o,'hex':expected.hex()})
for offset,expected in ((0x13287,bytes.fromhex('66c705a6dd0100060066c705a4dd01000400')),(0x138ff,bytes.fromhex('c605b921000001'))):
 start=0x582a4+offset-0x10000
 if exe[start:start+len(expected)]!=expected:raise ValueError('startup initializer instruction mismatch')
sys.path.insert(0,str(root/'work'))
import le_map
for v,target in ((0x1328a,0x1dda6),(0x13293,0x1dda4),(0x13901,0x21b9)):
 page=(v-0x10000)//le_map.page_size+1;off=(v-0x10000)%le_map.page_size
 if (off,7,2,target) not in le_map.fixups(page):raise ValueError('startup initializer fixup mismatch')
inputs=[]
for o,n in ((0x74f0,4),(0xc694,18),(0xcc3a,1),(0xcc4b,5),(0xccb1,3),(0xf22c,8),(0x178fc,4),(0x1d338,20),(0x1d34c,20),(0x1dd86,2),(0x28ee8,1),(0x28eed,1)):
 inputs.append({'offset':o,'hex':composed[o:o+n].hex()})
# Earlier bitmap/viewport creation remains captured; execute the measured
# selected call to allocate the seventh row instead of injecting its result.
vp_path=root/'work/qemu_out/viewport-prefix-20261027/route.json'
vp=json.loads(vp_path.read_text())
if vp['status']!='CAPTURED' or vp['problems'] or not vp['hdd_unchanged'] or vp['exe_sha256']!=f['authority']:raise ValueError('unaccepted viewport witness')
ve=next(e for e in vp['viewport_prefix'] if e['phase']=='viewport1_call')
be=next(e for e in vp['viewport_prefix'] if e['phase']=='bitmap_call')
prebitmap=(vp_path.parent/be['arena']['file']).read_bytes()
if len(prebitmap)!=be['arena']['bytes'] or hashlib.sha256(prebitmap).hexdigest()!=be['arena']['sha256']:raise ValueError('bitmap snapshot mismatch')
vb=(vp_path.parent/ve['arena']['file']).read_bytes()
if len(vb)!=ve['arena']['bytes'] or hashlib.sha256(vb).hexdigest()!=ve['arena']['sha256']:raise ValueError('viewport snapshot mismatch')
if vb[0x28ee4]!=1 or vb[0xc694:0xc698]!=bytes(4) or vb[0xc680:0xc684]!=bytes(4):raise ValueError('unexpected pre-call viewport state')
# Replace row 6 and its bitmap index with the pre-call values.
inputs=[s for s in inputs if s['offset'] not in (0xc694,0xcc4b,0x28ee8)]
# The back-buffer and rows 0..4 are now produced by the target. One
# adjacent owner-index byte is from a later capture and remains a seam.
inputs.append({'offset':0x300a0,'hex':composed[0xcc4d:0xcc4e].hex()})
bb_path=root/'work/qemu_out/backbuffer-boot-20261027/route.json'
bb=json.loads(bb_path.read_text())
if bb['status']!='CAPTURED' or bb['problems'] or not bb['hdd_unchanged'] or bb['exe_sha256']!=f['authority']:raise ValueError('unaccepted backbuffer witness')
bbe=next(e for e in bb['backbuffer_boot'] if e['phase']=='map_bitmap_call')
bbs=(bb_path.parent/bbe['arena']['file']).read_bytes()
if len(bbs)!=bbe['arena']['bytes'] or hashlib.sha256(bbs).hexdigest()!=bbe['arena']['sha256']:raise ValueError('backbuffer snapshot mismatch')
backdesc=bytearray(bbs[0xc3c4:0xc3d8])
if int.from_bytes(backdesc[:4],'little')!=0x21cb5d:raise ValueError('unexpected backbuffer address')
backdesc[:4]=(0x270000).to_bytes(4,'little')
translated.append({'offset':0xc3c4,'hex':backdesc.hex()})
for o,n in ((0xc61c,100),(0xc874,16),(0xcc46,5),(0xcc64,1),(0xccb7,2),(0xccbc,1),(0x28ee6,2),(0x28eea,1)):
 translated.append({'offset':o,'hex':bbs[o:o+n].hex()})
descriptor=bytearray(vb[0xc3d8:0xc3ec])
if int.from_bytes(descriptor[:4],'little')!=0x277e90:raise ValueError('unexpected captured bitmap address')
descriptor[:4]=(0x230000).to_bytes(4,'little')
translated += [{'offset':0xc3d8,'hex':descriptor.hex()},
               {'offset':0xc884,'hex':vb[0xc884:0xc894].hex()},
               {'offset':0xcc65,'hex':vb[0xcc65:0xcc66].hex()},
               {'offset':0x28ee4,'hex':'01'}]
translated.append({'offset':0x28ee8,'hex':'06'})
translated.append({'offset':0xccb6,'hex':'05'})
# Connected original fill output/zero pixels; the target verifies every pixel.
fill_path=root/'work/qemu_out/startup-fill-private-20261027-2/route.json'
fill=json.loads(fill_path.read_text())
if fill['status']!='CAPTURED' or fill['problems'] or not fill['hdd_unchanged'] or fill['exe_sha256']!=f['authority']:raise ValueError('unaccepted fill witness')
fe,fx=fill['startup_fill']
if [fe['phase'],fx['phase']]!=['entry','exit'] or (fe['registers']['EAX'],fe['registers']['EDX'])!=(5,0) or (fx['registers']['EAX'],fx['registers']['EDX'])!=(0,426):raise ValueError('unexpected fill registers')
for event in (fe,fx):
 meta=event['pixels'];data=(fill_path.parent/meta['file']).read_bytes()
 if len(data)!=236430 or len(data)!=meta['bytes'] or hashlib.sha256(data).hexdigest()!=meta['sha256'] or any(data):raise ValueError('unexpected original bitmap capture')
translated.extend([{'offset':0x300a4,'hex':(0).to_bytes(4,'little').hex()}, {'offset':0x300a8,'hex':(426).to_bytes(4,'little').hex()}])
case['input']['stateSpans']=inputs
case['output']['stateSpans']=translated
case['input']['stateSpans'].append({'offset':0x4ffff,'hex':'00'})
case['transientSpans']=[{'offset':0,'bytes':0x50000}]
case['implementationSymbol']='startup_to_classes_arena_fixture'
f['scope']='resource-backed chain with sparse captured inputs and independent arena allocation; relocated DOS output comparison'
f['normalization']={'sourceFixtureSha256':hashlib.sha256(path.read_bytes()).hexdigest(),
 'liveRelocations':[{'dos':o,'target':n,'bytes':z} for o,n,z in relocations],
 'poolBytes':65536,'peakCommittedBytes':top,'slots':len(slots)}
print(json.dumps(f,separators=(',',':')))
