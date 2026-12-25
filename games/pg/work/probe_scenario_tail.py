"""Direct inline scenario close/map-name boundaries on the DOS route."""
import hashlib
class ScenarioTailProbe:
 def __init__(self,rsp,read,record,out):
  self.rsp,self.read,self.record,self.out=rsp,read,record,out;self.points={};self.pending=None;self.close=None
  record['scenario_tail']=[];record['scenario_close']=[]
 def arm(self,exe,delta):
  for v,phase,n in ((0x37c50,'entry',1),(0x37c55,'close-entry',5),(0x37c5a,'close-exit',1),(0x37cb3,'exit',5)):
   off=v+0x482a4;address=off+delta;expected=exe[off:off+n]
   if self.read(address,n)!=expected or self.rsp.command(f'Z0,{address:x},1')!='OK':raise RuntimeError('scenario tail boundary mismatch')
   self.points[address]=phase
 def memory(self,address,n):return b''.join(self.read(address+i,min(4096,n-i)) for i in range(0,n,4096))
 def hit(self,regs,at):
  phase=self.points[regs['EIP']]
  if phase=='close-entry':
   if self.close:raise RuntimeError('scenario close overlap')
   self.close={'at':at,'registersBefore':regs.copy()};return
  if phase=='close-exit':
   if not self.close or self.close['registersBefore']['ESP']!=regs['ESP']:raise RuntimeError('scenario close mismatch')
   self.close['registersAfter']=regs.copy();self.record['scenario_close'].append(self.close);self.close=None;return
  if phase=='entry':
   if self.pending:raise RuntimeError('scenario tail overlap')
   self.pending=(regs['ESP'],regs['EBP'])
  else:
   if self.pending!=(regs['ESP'],regs['EBP']):raise RuntimeError('scenario tail frame mismatch')
   self.pending=None
  data=self.memory(0x1e0000,0x33240);name='scenario-tail-'+phase+'.obj2';(self.out/name).write_bytes(data)
  self.record['scenario_tail'].append({'phase':phase,'at':at,'registers':regs.copy(),
   'frameHex':self.memory(regs['EBP']-0x6c,0x6c).hex(),
   'arena':{'file':name,'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest()}})
  if phase=='exit':
   for p in list(self.points):self.rsp.command(f'z0,{p:x},1');del self.points[p]
 def finish(self):
  if self.pending or self.close or len(self.record['scenario_tail'])!=2 or len(self.record['scenario_close'])!=1:self.record['problems'].append('scenario tail capture incomplete')
