"""Capture selected startup bitmap creation and two viewport allocations."""
import hashlib
class BootViewportPrefixProbe:
 def __init__(self,rsp,read,record,out):
  self.rsp,self.read,self.record,self.out=rsp,read,record,out;self.points={};self.expected={};self.events=[];record['viewport_prefix']=self.events
 def arm_boot(self,exe):
  specs=((0x12fec,'bitmap_call'),(0x12ff1,'bitmap_return'),(0x12ffd,'viewport1_call'),(0x13002,'viewport1_return'),(0x1301c,'viewport2_call'),(0x13021,'viewport2_return'),(0x13026,'stored'))
  for v,name in specs:
   pc=v+0x16d000;expected=exe[v+0x482a4:v+0x482a9]
   if name in ('bitmap_return','viewport1_return','viewport2_return'):
    if expected[0]!=0xa2:raise RuntimeError('unexpected relocated store opcode')
    expected=expected[:1]+(int.from_bytes(expected[1:],'little')+0x1e0000).to_bytes(4,'little')
   self.points[pc]=name;self.expected[pc]=expected
   if self.rsp.command(f'Z0,{pc:x},1')!='OK':raise RuntimeError('viewport prefix breakpoint rejected')
 def hit(self,regs,at):
  pc=regs['EIP'];name=self.points[pc]
  if self.read(pc,5)!=self.expected[pc]:raise RuntimeError(f'viewport prefix placement mismatch at {pc:x}')
  if name!=('bitmap_call','bitmap_return','viewport1_call','viewport1_return','viewport2_call','viewport2_return','stored')[len(self.events)]:raise RuntimeError('viewport prefix order differs')
  raw=b''.join(self.read(0x1e0000+o,min(4096,0x33240-o)) for o in range(0,0x33240,4096))
  path=f'viewport-prefix-{name}.obj2';(self.out/path).write_bytes(raw)
  self.events.append({'phase':name,'at':at,'registers':regs.copy(),'arena':{'file':path,'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}})
  if name=='stored':
   for address in list(self.points):
    if self.rsp.command(f'z0,{address:x},1')!='OK':raise RuntimeError('viewport prefix breakpoint removal failed')
    del self.points[address]
 def finish(self):
  if len(self.events)!=7:self.record['problems'].append('viewport prefix boundaries incomplete')
