"""N/A - boot table-producer and objective-list witnesses from original DOS."""
import hashlib
import time
import capstone
from probe_geometry_contracts import GeometryProbe, BASE
from probe_tail_write import rsp_registers

SPECS={'sub_00038817':(0x38817,0x38C2B),
       'sub_00038C91':(0x38C91,0x38EC5),
       'sub_00039244':(0x39244,0x39450)}
CALLEES={0x66170:'read',0x5758D:'allocate',0x575D9:'free',0x660DA:'open',0x6633A:'close',0x66480:'fill'}
OUT_RANGES=((0x28EEC,1),(0x1D372,0x9F6),(0x1D320,4),(0x28EF9,1),(0x28DDA,255),(0xCB88,8),(0xCBE0,12))

class ObjectiveProbe(GeometryProbe):
    def __init__(self,rsp,qmp,read,record,out):
        self.rsp,self.qmp,self.read,self.record,self.out=rsp,qmp,read,record,out
        self.points,self.pending,self.calls,self.done={},{},{},set()
        self.allocations={}
        record['objective_contracts']=[];record['table_producers']=[];record['table_calls']=[];record['objective_layer_calls']=[]

    def arm_boot(self,exe):
        # Prior placement is only a candidate until each hit verifies shipped bytes.
        self.expected={}
        def arm(v,pair,n):
            address=v+0x16D000
            self.points[address]=pair
            self.expected[address]=exe[v+0x482A4:v+0x482A4+n]
            if self.rsp.command(f'Z0,{address:x},1')!='OK':raise RuntimeError('boot probe breakpoint rejected')
        decoder=capstone.Cs(capstone.CS_ARCH_X86,capstone.CS_MODE_32)
        for name,(entry,end) in SPECS.items():
            arm(entry,(name,'entry'),8);arm(end,(name,'exit'),1)
            for ins in decoder.disasm(exe[entry+0x482A4:end+0x482A4],entry):
                if ins.mnemonic=='call' and ins.op_str.startswith('0x') and int(ins.op_str,16) in ({0x485BE} if name=='sub_00039244' else CALLEES):
                    kind='layer' if name=='sub_00039244' else CALLEES[int(ins.op_str,16)]
                    arm(ins.address,(name,kind+'-entry'),5)
                    arm(ins.address+ins.size,(name,kind+'-exit'),1)

    def memory(self,address,n):
        return b''.join(self.read(address+i,min(4096,n-i)) for i in range(0,n,4096))

    def save(self,name,data):
        (self.out/name).write_bytes(data)
        return dict(file=name,bytes=len(data),sha256=hashlib.sha256(data).hexdigest())

    def snapshot(self,name,phase,regs,at):
        arena=self.memory(BASE,0x33240)
        event=dict(functionId=name,phase=phase,at=at,registers=regs.copy(),
                    arena=self.save(name+'-'+phase+'.obj2',arena))
        if name=='sub_00038817' and phase=='entry':
            pointer=int.from_bytes(self.read(0x38829+0x16D000,4),'little')
            event['selectorDefaults']=dict(address=pointer,hex=self.read(pointer,15).hex())
        if phase=='exit':
            event['allocations']=[dict(address=p,**self.save(f'{name}-allocation-{p:x}.bin',self.memory(p,n))) for p,n in self.allocations.items()]
        return event

    def inputs(self,regs):
        arena=self.memory(BASE,0x33240)
        def u(o,n):return int.from_bytes(arena[o:o+n],'little')
        spans=[dict(offset=0,hex=arena.hex())]
        cells=(u(0xCC90,2)+1)*(u(0xCC8E,2)+1)
        if cells>0x20000:raise RuntimeError('objective capture cell bound')
        seen=set()
        for layer in (4,5,6):
            selector=u(0x21C0+layer,1);width=u(0xCCA1+layer,1)
            if selector:
                ptr=u(0xBE04+selector*4,4);size=cells*2
                pointer=u(0xCBEC+layer*4,4)
                table=self.memory(ptr,size)
                count=max(int.from_bytes(table[i:i+2],'little') for i in range(0,size,2))+1
                pairs=[(ptr,size),(pointer,count*width)]
            else:pairs=[(u(0xCBA0+layer*4,4),cells*width)]
            for pointer,size in pairs:
                if (pointer,size) in seen:continue
                if not BASE<=pointer<=BASE+0x400000-size:raise RuntimeError('objective pointer outside bounded arena')
                seen.add((pointer,size));spans.append(dict(offset=pointer-BASE,hex=self.memory(pointer,size).hex()))
        return dict(eax=regs['EAX'],edx=regs['EDX'],ebx=regs['EBX'],stateSpans=spans)

    def output(self,regs):
        return {**{r.lower():regs[r] for r in ('EAX','EDX','EBX')},'stateSpans':[
            dict(offset=o,hex=self.read(BASE+o,n).hex()) for o,n in OUT_RANGES]}

    def hit(self,regs,at):
        pc=regs['EIP'];name,phase=self.points[pc]
        if self.read(pc,len(self.expected[pc]))!=self.expected[pc]:raise RuntimeError(f'boot placement/bytes mismatch at {pc:x}')
        if phase not in ('entry','exit'):
            kind,part=phase.split('-')
            if name not in self.pending:return
            if part=='entry':
                self.calls[name]=dict(functionId=name,kind=kind,callVaddr=pc-0x16D000,registersBefore=regs.copy(),at=at)
            elif name in self.calls:
                event=self.calls.pop(name);before=event['registersBefore']
                if pc-0x16D000!=event['callVaddr']+5 or before['ESP']!=regs['ESP']:raise RuntimeError('table call boundary differs')
                event['registersAfter']=regs.copy()
                if kind=='read':
                    size=before['EDX']*regs['EAX']
                    if size>0x20000:raise RuntimeError('table read too large')
                    event['data']=self.save(f'table-read-{len(self.record["table_calls"]):03}.bin',self.memory(before['EAX'],size))
                if kind=='allocate':self.allocations[regs['EAX']]=max(self.allocations.get(regs['EAX'],0),before['EAX']*before['EDX'])
                self.record['objective_layer_calls' if kind=='layer' else 'table_calls'].append(event)
            return
        if phase=='entry':
            if name=='sub_00039244':
                self.pending[name]=dict(functionId=name,kind='connected-poland',input=self.inputs(regs),registersBefore=regs.copy(),at=at)
            else:self.pending[name]=self.snapshot(name,phase,regs,at)
            return
        if name not in self.pending:raise RuntimeError('producer return without entry')
        event=self.pending.pop(name)
        before=event.get('registersBefore',event.get('registers'))
        if any(before[r]!=regs[r] for r in ('ESP','EBX','ECX','EDX','ESI','EDI','EBP')):raise RuntimeError('producer preservation differs')
        if name=='sub_00039244':
            event.update(output=self.output(regs),registersAfter=regs.copy())
            self.record['objective_contracts'].append(event)
        else:self.record['table_producers'] += [event,self.snapshot(name,phase,regs,at)]
        for address in [p for p,pair in self.points.items() if pair[0]==name]:
            self.rsp.command(f'z0,{address:x},1');del self.points[address]
        self.done.add(name)
        if name=='sub_00039244':self.isolated()

    def isolated(self):
        raw=self.rsp.command('g');original=rsp_registers(raw);saved=[]
        def patch(address,data):
            saved.append((address,self.memory(address,len(data))));self.write(address,data)
        private,stack=0xF00000,0xF00100
        patch(private,self.memory(private,0x300));self.write(private,b'\x90')
        self.rsp.command(f'Z0,{private:x},1')
        try:
            for label,maxx,maxy,points,objectives in [
                ('empty',0,0,[],[]),('no-markers',4,4,[],[]),
                ('mixed-owners',4,4,[(1,1,0),(1,2,1),(2,1,2),(3,3,0)],[(1,1),(1,2),(2,1)]),
                ('border-exclusion',3,3,[(0,1,0),(1,0,0),(3,1,0),(1,3,0),(2,2,1)],[(2,2)]),
                ('duplicate-objectives',3,3,[(1,1,0),(2,1,1)],[(1,1),(1,1),(2,1)])]:
                checkpoint=len(saved)
                for o,n in OUT_RANGES:patch(BASE+o,b'\xa5'*n)
                patch(BASE+0xCC90,maxx.to_bytes(2,'little'));patch(BASE+0xCC8E,maxy.to_bytes(2,'little'))
                patch(BASE+0x21BE,b'\x07');patch(BASE+0x21C0,bytes(15));patch(BASE+0xCCA1,b'\x01'*15)
                coords=b''.join(x.to_bytes(2,'little')+y.to_bytes(2,'little') for x,y in objectives)+b'\xff\xff\xff\xff'
                patch(BASE+0x11B3C,coords)
                cells=(maxx+1)*(maxy+1)
                for layer in (4,5,6):
                    ptr=BASE+0x30000+layer*256;data=bytearray(cells)
                    for x,y,owner in points:data[y*(maxx+1)+x]=1 if layer==4 else owner if layer==5 else 30+x+y
                    patch(BASE+0xCBA0+layer*4,ptr.to_bytes(4,'little'));patch(ptr,data)
                self.write(stack,private.to_bytes(4,'little'))
                self.set_regs(raw,dict(EIP=0x39244+0x16D000,ESP=stack,EAX=0x12345678,EDX=0xABCD1234,EBX=0x98765432,EFLAGS=original['EFLAGS']&~0x300))
                before=rsp_registers(self.rsp.command('g'));inputs=self.inputs(before)
                self.qmp.hmp('cont');limit=time.monotonic()+5
                while self.qmp._cmd({'execute':'query-status'})['return']['running']:
                    if time.monotonic()>limit:raise RuntimeError('objective private call timeout')
                    time.sleep(.002)
                after=rsp_registers(self.rsp.command('g'))
                if after['EIP']!=private or after['ESP']!=stack+4:raise RuntimeError('objective private return differs')
                self.record['objective_contracts'].append(dict(functionId='sub_00039244',kind='isolated-dos-body',label=label,interruptsMasked=True,input=inputs,output=self.output(after),registersBefore=before,registersAfter=after))
                for address,data in reversed(saved[checkpoint:]):self.write(address,data)
                del saved[checkpoint:]
        finally:
            self.qmp.hmp('stop');self.rsp.command(f'z0,{private:x},1')
            for address,data in reversed(saved):self.write(address,data)
            self.set_regs(raw,{})

    def finish(self):
        if self.pending or self.calls or self.done!=set(SPECS):self.record['problems'].append('objective/table producer capture incomplete: '+str(self.done))
