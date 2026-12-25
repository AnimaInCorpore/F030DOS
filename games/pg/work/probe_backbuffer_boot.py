"""Capture the original back-buffer and early viewport allocation sequence."""
import hashlib
class BootBackbufferProbe:
 def __init__(self,rsp,read,record,out):
  self.rsp,self.read,self.record,self.out=rsp,read,record,out;self.points={};self.expected={};self.events=[];record['backbuffer_boot']=self.events
 def arm_boot(self,exe):
  specs=((0x103c4,'bitmap_call'),(0x103c9,'bitmap_return'),(0x103d5,'full_view_call'),(0x103da,'full_view_return'),(0x12f68,'bottom_call'),(0x12f6d,'bottom_return'),(0x12f8b,'left_call'),(0x12f90,'left_return'),(0x12fab,'top_call'),(0x12fb0,'top_return'),(0x12fce,'right_call'),(0x12fd3,'right_return'),(0x12fec,'map_bitmap_call'))
  self.order=[name for _,name in specs]
  for v,name in specs:
   pc=v+0x16d000;b=exe[v+0x482a4:v+0x482a9]
   if name.endswith('_return'):
    if b[0]!=0xa2:raise RuntimeError('unexpected store opcode')
    b=b[:1]+(int.from_bytes(b[1:],'little')+0x1e0000).to_bytes(4,'little')
   self.points[pc]=name;self.expected[pc]=b
   if self.rsp.command(f'Z0,{pc:x},1')!='OK':raise RuntimeError('backbuffer breakpoint rejected')
 def hit(self,regs,at):
  pc=regs['EIP'];name=self.points[pc]
  if self.read(pc,5)!=self.expected[pc] or name!=self.order[len(self.events)]:raise RuntimeError(f'backbuffer boundary mismatch {name}')
  raw=b''.join(self.read(0x1e0000+o,min(4096,0x33240-o)) for o in range(0,0x33240,4096))
  path=f'backbuffer-{name}.obj2';(self.out/path).write_bytes(raw)
  self.events.append({'phase':name,'at':at,'registers':regs.copy(),'arena':{'file':path,'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}})
  if name=='map_bitmap_call':
   for address in list(self.points):
    if self.rsp.command(f'z0,{address:x},1')!='OK':raise RuntimeError('backbuffer breakpoint removal failed')
    del self.points[address]
 def finish(self):
  if len(self.events)!=len(self.order):self.record['problems'].append('backbuffer boot boundaries incomplete')
