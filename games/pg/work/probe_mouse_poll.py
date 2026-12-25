"""Capture initial connected DOS mouse polls with sample and RNG boundaries."""
import time
from probe_geometry_contracts import GeometryProbe
from probe_tail_write import rsp_registers

class BootMouseProbe(GeometryProbe):
 def __init__(self,rsp,qmp,read,record):
  self.rsp,self.qmp,self.read,self.record=rsp,qmp,read,record;self.points={};self.expected={};self.pending=None;self.done=False
  record['mouse_boot_polls']=[]
 def memory(self,address,size):
  return b''.join(self.read(address+i,min(4096,size-i)) for i in range(0,size,4096))
 def arm_boot(self,exe):
  for v,phase,n in ((0x46e7d,'entry',5),(0x46e9d,'sample-entry',5),(0x46ea2,'sample-exit',1),
                    (0x46ebd,'rng-entry',5),(0x46ec2,'rng-exit',1),(0x46edc,'exit',1)):
   addr=v+0x16d000;self.points[addr]=phase;self.expected[addr]=exe[v+0x482a4:v+0x482a4+n]
   if self.rsp.command(f'Z0,{addr:x},1')!='OK':raise RuntimeError('mouse poll breakpoint rejected')
 def hit(self,regs,at):
  pc=regs['EIP'];phase=self.points[pc]
  if self.read(pc,len(self.expected[pc]))!=self.expected[pc]:raise RuntimeError('mouse poll boundary differs')
  if phase=='entry':
   if self.pending:raise RuntimeError('nested mouse poll')
   dest=regs['ESI'];self.pending={'at':at,'registersBefore':regs.copy(),'destination':dest,
    'destinationBeforeHex':self.read(dest,5).hex(),'seedBeforeHex':self.read(0x1e74f0,4).hex(),'nested':[]}
   return
  e=self.pending
  if not e:raise RuntimeError('mouse poll event without entry')
  if phase=='sample-entry':
   pointers=[regs[k] for k in ('EAX','EDX','EBX','ECX')]+[int.from_bytes(self.read(regs['ESP'],4),'little')]
   if len(set(pointers))!=5 or any(not 0x1e0000<=p<0x213240-3 for p in pointers):raise RuntimeError('mouse sample pointers outside captured stack')
   offsets=(0xf05c,0xf060,0xf044,0xf08c,0xf048)
   e['sourceGlobalsHex']=[self.read(0x1e0000+o,4).hex() for o in offsets]
   e['sampleLockBeforeHex']=self.read(0x1ef04c,4).hex()
   e['samplePointers']=pointers;e['nested'].append({'kind':phase,'registers':regs.copy()});return
  if phase=='sample-exit':
   e['sampleWordsHex']=[self.read(p,4).hex() for p in e['samplePointers']]
   e['sampleLockAfterHex']=self.read(0x1ef04c,4).hex()
   e['nested'].append({'kind':phase,'registers':regs.copy()});return
  if phase in ('rng-entry','rng-exit'):
   e['nested'].append({'kind':phase,'registers':regs.copy(),'seedHex':self.read(0x1e74f0,4).hex()});return
  if regs['ESP']!=e['registersBefore']['ESP']:raise RuntimeError('mouse poll stack differs')
  if [x['kind'] for x in e['nested']]!=['sample-entry','sample-exit','rng-entry','rng-exit']:raise RuntimeError('mouse nested ordering differs')
  e.update(registersAfter=regs.copy(),destinationAfterHex=self.read(e['destination'],5).hex(),seedAfterHex=self.read(0x1e74f0,4).hex())
  self.record['mouse_boot_polls'].append(e);self.pending=None
  if len(self.record['mouse_boot_polls'])==8:
   for addr in list(self.points):self.rsp.command(f'z0,{addr:x},1');del self.points[addr]
   self.isolated()
   self.done=True
 def isolated(self):
  raw=self.rsp.command('g');original=rsp_registers(raw);saved=[]
  def patch(addr,data):
   saved.append((addr,self.memory(addr,len(data))));self.write(addr,data)
  private,stack,dest=0xf00000,0xf00200,0xf00300
  offsets=(0xf05c,0xf060,0xf044,0xf08c,0xf048)
  samples=[(0,0,0,0,0,1,0),(639,479,1,0,0,0x12345678,0xff),(1,2,0,1,7,0xffffffff,0xffff),
   (0x12345678,0xabcdef01,0xff,0x80,0x89abcdef,0x80000000,0xffffff),
   (0xffffffff,0xffff0000,0x102,0x203,0,0,0xffffffff),(320,240,1,1,1,0x31415926,0x12345678)]
  try:
   patch(private,self.memory(private,0x500));self.write(private,b'\x90')
   for offset in offsets+(0xf04c,0x74f0):patch(0x1e0000+offset,self.read(0x1e0000+offset,4))
   if self.rsp.command(f'Z0,{private:x},1')!='OK':raise RuntimeError('private mouse return breakpoint rejected')
   for values in samples:
    for offset,value in zip(offsets,values[:5]):self.write(0x1e0000+offset,value.to_bytes(4,'little'))
    self.write(0x1ef04c,values[6].to_bytes(4,'little'))
    lock_before=self.read(0x1ef04c,4).hex()
    self.write(0x1e74f0,values[5].to_bytes(4,'little'));self.write(dest,bytes.fromhex('a1a2a3a4a5'));self.write(stack,private.to_bytes(4,'little'))
    self.set_regs(raw,{'EIP':0x46e7d+0x16d000,'ESP':stack,'ESI':dest,'EFLAGS':original['EFLAGS']&~0x300})
    before=rsp_registers(self.rsp.command('g'));self.qmp.hmp('cont');limit=time.monotonic()+4
    while self.qmp._cmd({'execute':'query-status'})['return']['running']:
     if time.monotonic()>limit:raise RuntimeError('private mouse poll timeout')
     time.sleep(.002)
    after=rsp_registers(self.rsp.command('g'))
    if after['EIP']!=private or after['ESP']!=stack+4 or any(before[k]!=after[k] for k in ('EBX','ECX','EDX','EDI','EBP')):
     raise RuntimeError('private mouse return/register mismatch')
    self.record['mouse_boot_polls'].append({'kind':'isolated-dos-body','registersBefore':before,'registersAfter':after,
     'destination':dest,'destinationBeforeHex':'a1a2a3a4a5','destinationAfterHex':self.read(dest,5).hex(),
     'sourceGlobalsHex':[v.to_bytes(4,'little').hex() for v in values[:5]],
     'sampleWordsHex':[v.to_bytes(4,'little').hex() for v in values[:5]],
     'sampleLockBeforeHex':lock_before,'sampleLockAfterHex':self.read(0x1ef04c,4).hex(),
     'seedBeforeHex':values[5].to_bytes(4,'little').hex(),'seedAfterHex':self.read(0x1e74f0,4).hex(),'interruptsMasked':True})
  finally:
   self.qmp.hmp('stop');self.rsp.command(f'z0,{private:x},1')
   for addr,data in reversed(saved):self.write(addr,data)
   self.set_regs(raw,{})
 def finish(self):
  if self.pending or not self.done:self.record['problems'].append('mouse boot capture incomplete')
