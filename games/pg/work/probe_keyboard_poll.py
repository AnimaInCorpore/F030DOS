"""Capture first no-key DOS keyboard polls and nested RNG calls at boot."""
class BootKeyboardProbe:
 def __init__(self,rsp,read,record):
  self.rsp,self.read,self.record=rsp,read,record;self.points={};self.expected={};self.pending=None;self.done=False
  record['keyboard_boot_polls']=[]
 def arm_boot(self,exe):
  for v,phase,n in ((0x46dd5,'entry',8),(0x46dea,'check-entry',5),(0x46def,'check-exit',1),
                    (0x46e0d,'rng-entry',5),(0x46e12,'rng-exit',1),(0x46e23,'exit',1)):
   addr=v+0x16d000;self.points[addr]=phase;self.expected[addr]=exe[v+0x482a4:v+0x482a4+n]
   if self.rsp.command(f'Z0,{addr:x},1')!='OK':raise RuntimeError('keyboard poll breakpoint rejected')
 def hit(self,regs,at):
  pc=regs['EIP'];phase=self.points[pc]
  if self.read(pc,len(self.expected[pc]))!=self.expected[pc]:raise RuntimeError('keyboard poll boundary differs')
  if phase=='entry':
   if self.pending:raise RuntimeError('nested keyboard poll')
   self.pending={'at':at,'registersBefore':regs.copy(),'seedBeforeHex':self.read(0x1e74f0,4).hex(),'nested':[]}
   return
  event=self.pending
  if not event:raise RuntimeError('keyboard poll event without entry')
  if phase=='check-entry':event['nested'].append({'kind':'check-entry','registers':regs.copy()});return
  if phase=='check-exit':
   event['nested'].append({'kind':'check-exit','registers':regs.copy()})
   if regs['EAX']!=0:raise RuntimeError('boot poll has key; selected no-key capture excludes it')
   return
  if phase=='rng-entry':event['nested'].append({'kind':'rng-entry','registers':regs.copy(),'seedHex':self.read(0x1e74f0,4).hex()});return
  if phase=='rng-exit':event['nested'].append({'kind':'rng-exit','registers':regs.copy(),'seedHex':self.read(0x1e74f0,4).hex()});return
  if regs['ESP']!=event['registersBefore']['ESP']:raise RuntimeError('keyboard poll stack differs')
  if [x['kind'] for x in event['nested']]!=['check-entry','check-exit','rng-entry','rng-exit']:
   raise RuntimeError('keyboard poll nested ordering differs')
  event.update(registersAfter=regs.copy(),seedAfterHex=self.read(0x1e74f0,4).hex())
  self.record['keyboard_boot_polls'].append(event);self.pending=None
  if len(self.record['keyboard_boot_polls'])==8:
   for address in list(self.points):self.rsp.command(f'z0,{address:x},1');del self.points[address]
   self.done=True
 def finish(self):
  if self.pending or not self.done:self.record['problems'].append('keyboard boot capture incomplete')
