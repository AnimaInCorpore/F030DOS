"""Capture one connected DOS key-present keyboard poll without polling stalls."""
class BootKeyboardKeyProbe:
 def __init__(self,rsp,read,record):
  self.rsp,self.read,self.record=rsp,read,record;self.points={};self.expected={};self.pending=None;self.done=False
  record['keyboard_key_polls']=[]
 def arm_boot(self,exe):
  self.exe=exe
  # Only stop when the poll has already observed a pending key. Other hooks
  # are installed after this hit, so idle polling does not stop millions of times.
  for v,phase,n in ((0x46df3,'present',5),(0x46df8,'read-exit',1),
    (0x46e02,'extended-entry',5),(0x46e07,'extended-exit',1),
    (0x46e0d,'rng-entry',5),(0x46e12,'rng-exit',1),(0x46e23,'exit',1)):
   addr=v+0x16d000;self.expected[addr]=exe[v+0x482a4:v+0x482a4+n]
   if phase=='present':self._arm(addr,phase)
   else:setattr(self,'point_'+phase.replace('-','_'),(addr,phase))
 def _arm(self,addr,phase):
  if self.rsp.command(f'Z0,{addr:x},1')!='OK':raise RuntimeError('key poll breakpoint rejected')
  self.points[addr]=phase
 def hit(self,regs,at):
  pc=regs['EIP'];phase=self.points[pc]
  if self.read(pc,len(self.expected[pc]))!=self.expected[pc]:raise RuntimeError('key poll boundary differs')
  if phase=='present':
   if self.pending or regs['EAX']==0:raise RuntimeError('invalid key-present boundary')
   saved=self.read(regs['EBP'],28)
   self.pending={'at':at,'checkStatus':regs['EAX'],'registersPresent':regs.copy(),
      'savedFrameHex':saved.hex(),'seedBeforeHex':self.read(0x1e74f0,4).hex(),'nested':[]}
   for name in ('read_exit','extended_entry','extended_exit','rng_entry','rng_exit','exit'):
    self._arm(*getattr(self,'point_'+name))
   return
  if not self.pending:raise RuntimeError('key poll boundary without call')
  e=self.pending
  if phase in ('read-exit','extended-entry','extended-exit','rng-entry','rng-exit'):
   item={'kind':phase,'registers':regs.copy()}
   if phase.startswith('rng-'):item['seedHex']=self.read(0x1e74f0,4).hex()
   e['nested'].append(item);return
  if regs['ESP']!=e['registersPresent']['EBP']+24:raise RuntimeError('key poll stack differs')
  e.update(registersAfter=regs.copy(),seedAfterHex=self.read(0x1e74f0,4).hex())
  self.record['keyboard_key_polls'].append(e);self.pending=None
  for address in list(self.points):self.rsp.command(f'z0,{address:x},1');del self.points[address]
  self.done=True
 def finish(self):
  if self.pending or not self.done:self.record['problems'].append('key-present poll capture incomplete')
