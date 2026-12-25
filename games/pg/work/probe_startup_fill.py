"""Capture the original map-view fill call and its complete pixel buffer."""
import hashlib,struct,time
from probe_tail_write import rsp_registers
class StartupFillProbe:
 def __init__(self,rsp,qmp,read,record,out):
  self.rsp,self.qmp,self.read,self.record,self.out=rsp,qmp,read,record,out;self.points={};self.expected={};self.events=[];record['startup_fill']=self.events;record['startup_fill_private']=[]
 def arm_boot(self,exe):
  for v,name in ((0x13010,'entry'),(0x13015,'exit')):
   pc=v+0x16d000;self.points[pc]=name;self.expected[pc]=exe[v+0x482a4:v+0x482a4+5]
   if self.rsp.command(f'Z0,{pc:x},1')!='OK':raise RuntimeError('startup fill breakpoint rejected')
 def memory(self,addr,size):return b''.join(self.read(addr+o,min(4096,size-o)) for o in range(0,size,4096))
 def save(self,name,b):
  (self.out/name).write_bytes(b);return {'file':name,'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest()}
 def hit(self,regs,at):
  pc=regs['EIP'];name=self.points[pc]
  if self.read(pc,5)!=self.expected[pc] or name!=('entry','exit')[len(self.events)]:raise RuntimeError('startup fill boundary mismatch')
  arena=self.memory(0x1e0000,0x33240);desc=arena[0xc3d8:0xc3e4]
  ptr=int.from_bytes(desc[:4],'little');w=int.from_bytes(desc[4:8],'little')+1;h=int.from_bytes(desc[8:12],'little')+1
  if not ptr or (w,h)!=(555,426):raise RuntimeError('unexpected startup fill bitmap')
  pixels=self.memory(ptr,w*h)
  self.events.append({'phase':name,'at':at,'registers':regs.copy(),'pixelAddress':ptr,'width':w,'height':h,'arena':self.save(f'startup-fill-{name}.obj2',arena),'pixels':self.save(f'startup-fill-{name}.bin',pixels)})
  if name=='exit':
   for address in list(self.points):
    if self.rsp.command(f'z0,{address:x},1')!='OK':raise RuntimeError('startup fill breakpoint removal failed')
    del self.points[address]
   self.isolated()
 def isolated(self):
  raw=self.rsp.command('g');original=rsp_registers(raw);base=0xf00000;stack=base+0x800;desc=base+0x1000;pixels=base+0x1200;row=0x1ec61c+29*20
  saved_private=self.memory(base,0x2000);saved_row=self.read(row,20)
  def write(addr,data):
   for i in range(0,len(data),512):
    part=data[i:i+512]
    if self.rsp.command(f'M{addr+i:x},{len(part):x}:{part.hex()}')!='OK':raise RuntimeError('private memory write failed')
  def regs(changes):
   v=raw
   for name,x in changes.items():
    idx={'EAX':0,'EDX':2,'ESP':4,'EIP':8,'EFLAGS':9}[name]*8;v=v[:idx]+x.to_bytes(4,'little').hex()+v[idx+8:]
   if self.rsp.command('G'+v)!='OK':raise RuntimeError('private register write failed')
  if self.rsp.command(f'Z0,{base:x},1')!='OK':raise RuntimeError('private breakpoint rejected')
  try:
   for bounds,color in (((1,2,5,4),0x5a),((-2,-1,2,2),0x17),((9,8,11,9),0xee),((0,0,7,6),0x83)):
    before=bytes((i*37+11)&255 for i in range(56));write(pixels,before);write(desc,struct.pack('<5I',pixels,7,6,0,0));write(row,struct.pack('<I4i',desc,*bounds));write(stack,base.to_bytes(4,'little'))
    regs({'EAX':29,'EDX':color,'ESP':stack,'EIP':0x1b5174,'EFLAGS':original['EFLAGS']&~0x300})
    self.qmp.hmp('cont');deadline=time.monotonic()+3
    while self.qmp._cmd({'execute':'query-status'})['return']['running']:
     if time.monotonic()>deadline:self.qmp.hmp('stop');raise RuntimeError('private fill timed out')
     time.sleep(.002)
    after=rsp_registers(self.rsp.command('g'))
    if after['EIP']!=base or after['ESP']!=stack+4:raise RuntimeError('private fill returned incorrectly')
    self.record['startup_fill_private'].append({'bounds':bounds,'color':color,'beforeHex':before.hex(),'afterHex':self.read(pixels,56).hex(),'registersAfter':after,'interruptsMasked':True})
  finally:
   self.qmp.hmp('stop');self.rsp.command(f'z0,{base:x},1');write(row,saved_row);write(base,saved_private);regs({})
 def finish(self):
  if len(self.events)!=2 or len(self.record['startup_fill_private'])!=4:self.record['problems'].append('startup fill boundaries/private cases incomplete')
