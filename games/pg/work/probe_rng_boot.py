"""Capture first original DOS RNG transitions and any explicit seed stores."""
class BootRngProbe:
 def __init__(self,rsp,read,record):
  self.rsp,self.read,self.record=rsp,read,record;self.points={};self.expected={};self.pending={};self.done=False
  record['rng_boot_calls']=[];record['rng_boot_seed_stores']=[]
 def arm_boot(self,exe):
  for v,name,phase,n in ((0x6337b,'rng','entry',2),(0x6339e,'rng','exit',1),(0x6339f,'seed','entry',3),(0x633ae,'seed','exit',1)):
   addr=v+0x16d000;self.points[addr]=(name,phase);self.expected[addr]=exe[v+0x482a4:v+0x482a4+n]
   if self.rsp.command(f'Z0,{addr:x},1')!='OK':raise RuntimeError('boot RNG breakpoint rejected')
 def hit(self,regs,at):
  pc=regs['EIP'];name,phase=self.points[pc]
  if self.read(pc,len(self.expected[pc]))!=self.expected[pc]:raise RuntimeError('boot RNG entry placement differs')
  if phase=='entry':
   if name in self.pending:raise RuntimeError('overlapping RNG calls')
   caller=int.from_bytes(self.read(regs['ESP'],4),'little')
   call=self.read(caller-5,5)
   if call[0]!=0xe8:raise RuntimeError('RNG caller is not a direct call')
   displacement=int.from_bytes(call[1:],'little',signed=True)
   if (caller+displacement)&0xffffffff!=pc:raise RuntimeError('RNG caller target differs')
   self.pending[name]={'at':at,'callerVaddr':caller-5-0x16d000,
    'beforeSeedHex':self.read(0x1e74f0,4).hex(),'registersBefore':regs.copy()}
   return
  event=self.pending.pop(name,None)
  if not event or event['registersBefore']['ESP']!=regs['ESP']:raise RuntimeError('RNG return mismatch')
  event.update(afterSeedHex=self.read(0x1e74f0,4).hex(),registersAfter=regs.copy())
  self.record['rng_boot_calls' if name=='rng' else 'rng_boot_seed_stores'].append(event)
  if name=='rng' and len(self.record['rng_boot_calls'])==10:
   for address in [a for a,pair in self.points.items() if pair[0]=='rng']:
    self.rsp.command(f'z0,{address:x},1');del self.points[address]
   self.done=True
 def finish(self):
  if self.pending or not self.done:self.record['problems'].append('first RNG boot calls incomplete')
