"""Capture the original startup's selected bitmap-to-viewport call and store."""
import hashlib

class BootViewportProbe:
    def __init__(self,rsp,read,record,out):
        self.rsp,self.read,self.record,self.out=rsp,read,record,out
        self.points={};self.expected={};self.events=[]
        record['viewport_boot']=self.events
    def arm_boot(self,exe):
        for v,name,n in ((0x1301c,'call',5),(0x13021,'return',5),(0x13026,'stored',5)):
            address=v+0x16d000;self.points[address]=name;self.expected[address]=exe[v+0x482a4:v+0x482a4+n]
            if name=='return':
                if self.expected[address] != bytes.fromhex('a2e88e0200'): raise RuntimeError('unexpected stored operand')
                self.expected[address] = b'\xa2' + (0x1e0000+0x28ee8).to_bytes(4,'little')
            if self.rsp.command(f'Z0,{address:x},1')!='OK':raise RuntimeError('viewport breakpoint rejected')
    def hit(self,regs,at):
        pc=regs['EIP'];name=self.points[pc]
        if self.read(pc,len(self.expected[pc]))!=self.expected[pc]:raise RuntimeError('viewport placement mismatch')
        if name!=('call','return','stored')[len(self.events)]:raise RuntimeError('viewport boundary order differs')
        raw=b''.join(self.read(0x1e0000+o,min(4096,0x33240-o)) for o in range(0,0x33240,4096))
        path=f'viewport-{name}.obj2';(self.out/path).write_bytes(raw)
        self.events.append({'phase':name,'at':at,'registers':regs.copy(),
                            'arena':{'file':path,'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}})
        if name=='stored':
            for address in list(self.points):
                if self.rsp.command(f'z0,{address:x},1')!='OK':raise RuntimeError('viewport breakpoint removal failed')
                del self.points[address]
    def finish(self):
        if len(self.events)!=3:self.record['problems'].append('viewport boot boundaries incomplete')
