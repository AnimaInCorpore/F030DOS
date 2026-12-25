"""Measure DOS mouse/timer callback boundaries and restored private cases."""
import time
from probe_geometry_contracts import GeometryProbe
from probe_tail_write import rsp_registers
BASE=0x1e0000
OFFSETS=(0x21ba,0xeff0,0xeff4,0xf000,0xf044,0xf048,0xf04c,0xf058,0xf05c,0xf060,0xf078,0xf07c,0xf080,0xf088,0xf08c,0xf094)
class MouseCallbackProbe(GeometryProbe):
 def __init__(self,rsp,qmp,read,record):
  self.rsp,self.qmp,self.read,self.record=rsp,qmp,read,record;self.points={};self.pending=None;self.done=False
  record['mouse_callback']=[]
 def memory(self,addr,n):return b''.join(self.read(addr+i,min(4096,n-i)) for i in range(0,n,4096))
 def state(self):return {f'{o:x}':self.read(BASE+o,4).hex() for o in OFFSETS}|{'driverHex':self.read(0x4f0,6).hex()}
 def arm(self,exe,delta):
  for v,phase,n in ((0x49dd7,'entry',5),(0x49f85,'exit',1)):
   addr=v+0x482a4+delta;off=v+0x482a4;expected=exe[off:off+n]
   if self.read(addr,n)!=expected or self.rsp.command(f'Z0,{addr:x},1')!='OK':raise RuntimeError('mouse callback boundary mismatch')
   self.points[addr]=phase
 def hit(self,regs,at):
  phase=self.points[regs['EIP']]
  if phase=='entry':
   if self.pending:raise RuntimeError('nested mouse callback')
   self.pending={'kind':'connected','at':at,'registersBefore':regs.copy(),'input':self.state()};return
  e=self.pending
  if not e or e['registersBefore']['ESP']!=regs['ESP']:raise RuntimeError('mouse callback return mismatch')
  e.update(registersAfter=regs.copy(),output=self.state());self.record['mouse_callback'].append(e);self.pending=None
  if sum(x['kind']=='connected' for x in self.record['mouse_callback'])==2:
   for a in list(self.points):self.rsp.command(f'z0,{a:x},1');del self.points[a]
   self.isolated();self.done=True
 def isolated(self):
  raw=self.rsp.command('g');original=rsp_registers(raw);saved=[]
  def patch(a,b):saved.append((a,self.memory(a,len(b))));self.write(a,b)
  private,stack=0xf00000,0xf00200
  cases=[(1,0,0,0,0,0x12345678),(0,0,1,160,240,0),(0xffffffff,0,7,-8,-32768,0xffffffff),
         (0,1,3,512,1024,42),(0xff,0,5,32767,-1,0xfffffffe),(0,0,2,0,0,0x10203040)]
  try:
   patch(private,self.memory(private,0x500));self.write(private,b'\x90')
   patch(BASE+0xeff0,self.memory(BASE+0xeff0,0xb0));patch(BASE+0x21ba,self.read(BASE+0x21ba,4));patch(BASE+0x74f0,self.read(BASE+0x74f0,4));patch(0x4f0,self.read(0x4f0,6))
   if self.rsp.command(f'Z0,{private:x},1')!='OK':raise RuntimeError('callback return breakpoint rejected')
   for index,(lock,freeze,buttons,x,y,tick) in enumerate(cases):
    for o,v in ((0xeff0,0),(0xeff4,0xffffffff),(0xf000,0),(0xf04c,lock),(0xf088,freeze),(0x21ba,tick),
                (0xf044,0x102),(0xf08c,0x304),(0xf048,0x506),(0xf05c,0x1234),(0xf060,0x5678),
                (0xf058,0xaabbccdd),(0xf094,0xdeadbeef),(0xf080,0x12345678),(0xf07c,0x1357),(0xf078,0x2468)):
     self.write(BASE+o,v.to_bytes(4,'little'))
    self.write(0x4f0,bytes((buttons,0))+int(x&0xffff).to_bytes(2,'little')+int(y&0xffff).to_bytes(2,'little'))
    self.write(stack,private.to_bytes(4,'little'))
    self.set_regs(raw,{'EIP':0x49dd7+0x16d000,'ESP':stack,'EFLAGS':original['EFLAGS']&~0x300})
    before=rsp_registers(self.rsp.command('g'));inp=self.state();self.qmp.hmp('cont');deadline=time.monotonic()+4
    while self.qmp._cmd({'execute':'query-status'})['return']['running']:
     if time.monotonic()>deadline:raise RuntimeError('private callback timeout')
     time.sleep(.002)
    after=rsp_registers(self.rsp.command('g'))
    if after['EIP']!=private or after['ESP']!=stack+4 or any(before[k]!=after[k] for k in ('ESI','EDI','EBP')):raise RuntimeError('private callback return differs')
    callback_output=self.state()
    seed=(0x12345678+index)&0xffffffff;dest=private+0x300
    self.write(BASE+0x74f0,seed.to_bytes(4,'little'));self.write(dest,bytes.fromhex('a1a2a3a4a5'));self.write(stack,private.to_bytes(4,'little'))
    self.set_regs(raw,{'EIP':0x46e7d+0x16d000,'ESP':stack,'ESI':dest,'EFLAGS':original['EFLAGS']&~0x300})
    poll_before=rsp_registers(self.rsp.command('g'));self.qmp.hmp('cont');deadline=time.monotonic()+4
    while self.qmp._cmd({'execute':'query-status'})['return']['running']:
     if time.monotonic()>deadline:raise RuntimeError('private callback-to-poll timeout')
     time.sleep(.002)
    poll_after=rsp_registers(self.rsp.command('g'))
    if poll_after['EIP']!=private or poll_after['ESP']!=stack+4 or any(poll_before[k]!=poll_after[k] for k in ('EBX','ECX','EDX','EDI','EBP')):
     raise RuntimeError('callback-to-poll return differs')
    self.record['mouse_callback'].append({'kind':'isolated-dos-body','interruptsMasked':True,
      'registersBefore':before,'registersAfter':after,'input':inp,'output':callback_output,
      'poll':{'registersBefore':poll_before,'registersAfter':poll_after,'destination':dest,
       'destinationBeforeHex':'a1a2a3a4a5','destinationAfterHex':self.read(dest,5).hex(),
       'seedBeforeHex':seed.to_bytes(4,'little').hex(),'seedAfterHex':self.read(BASE+0x74f0,4).hex(),
       'stateAfter':self.state()}})
  finally:
   self.qmp.hmp('stop');self.rsp.command(f'z0,{private:x},1')
   for a,b in reversed(saved):self.write(a,b)
   self.set_regs(raw,{})
 def finish(self):
  if self.pending or not self.done:self.record['problems'].append('mouse callback capture incomplete')
