"""N/A - original DOS layer dispatcher/indirect-reader boundary experiments."""
import time
from probe_geometry_contracts import GeometryProbe, BASE
from probe_tail_write import rsp_registers

SPECS = {'sub_000485BE': (0x485BE, 0x4869C, bytes.fromhex('5156575589e5')),
         'sub_00048350': (0x48350, 0x48400, bytes.fromhex('535156575589e5'))}

class LayerDispatchProbe(GeometryProbe):
    def __init__(self, rsp, qmp, read, record):
        self.rsp, self.qmp, self.read, self.record = rsp, qmp, read, record
        self.points, self.pending, self.done = {}, {}, False
        record['layer_dispatch_contracts'] = []

    def arm(self, exe, delta):
        for name,(entry,end,prefix) in SPECS.items():
            for v,phase,expected in ((entry,'entry',prefix),(end,'exit',b'\xc3')):
                address = v+0x482A4+delta
                if exe[v+0x482A4:v+0x482A4+len(expected)] != expected or self.read(address,len(expected)) != expected:
                    raise RuntimeError('layer dispatch boundary differs')
                if self.rsp.command(f'Z0,{address:x},1') != 'OK': raise RuntimeError('breakpoint rejected')
                self.points[address] = (name,phase)

    def inputs(self,name,regs):
        spans=[]
        def add(address,n):
            if not BASE <= address <= BASE+0x400000-n: raise RuntimeError('capture outside bounded arena')
            spans.append({'offset':address-BASE,'hex':self.read(address,n).hex()})
        def u(offset,n):
            add(BASE+offset,n)
            return int.from_bytes(self.read(BASE+offset,n),'little')
        add(BASE+0xCB88,8); add(BASE+0xCBE0,12)
        layer=(regs['EDX'] if name.endswith('48350') else regs['EBX']) & 255
        count=u(0x21BE,1)
        index=regs['EAX'] & 65535
        if name.endswith('485BE'):
            mx,my=u(0xCC90,2),u(0xCC8E,2)
            if index>mx or (regs['EDX']&65535)>my or layer>=count:
                return dict(eax=regs['EAX'],edx=regs['EDX'],ebx=regs['EBX'],stateSpans=spans)
            selector=u(0x21C0+layer,1)
            if selector:
                pointer=u(0xBE04+selector*4,4)
                address=pointer+(((mx+1)&65535)*(regs['EDX']&65535)+index)*2
                add(address,2); index=int.from_bytes(self.read(address,2),'little')
            else:
                width=u(0xCCA1+layer,1)
                if width in (1,2):
                    pointer=u(0xCBA0+layer*4,4)
                    address=pointer+(((mx+1)&65535)*(regs['EDX']&65535)+index)*width
                    add(address,width)
                return dict(eax=regs['EAX'],edx=regs['EDX'],ebx=regs['EBX'],stateSpans=spans)
        if layer<count:
            width=u(0xCCA1+layer,1)
            if width in (1,2):
                pointer=u(0xCBEC+layer*4,4); add(pointer+index*width,width)
        return dict(eax=regs['EAX'],edx=regs['EDX'],ebx=regs['EBX'],stateSpans=spans)

    def output(self,regs):
        return {**{r.lower():regs[r] for r in ('EAX','EDX','EBX')},'stateSpans':[
            {'offset':o,'hex':self.read(BASE+o,n).hex()} for o,n in ((0xCB88,8),(0xCBE0,12))]}

    def hit(self,regs,at):
        name,phase=self.points[regs['EIP']]
        if phase=='entry':
            self.pending[name]={'functionId':name,'kind':'connected-poland','at':at,
                'input':self.inputs(name,regs),'registersBefore':regs.copy()}
            return
        event=self.pending.pop(name)
        if regs['ESP']!=event['registersBefore']['ESP']: raise RuntimeError('stack differs')
        event.update(output=self.output(regs),registersAfter=regs.copy())
        self.record['layer_dispatch_contracts'].append(event)
        if name.endswith('485BE'):
            for address in self.points: self.rsp.command(f'z0,{address:x},1')
            self.points.clear()
            self.isolated()
            self.done=True

    def isolated(self):
        raw=self.rsp.command('g'); original=rsp_registers(raw)
        private,stack=0xF00000,0xF00100
        saved=[]
        def patch(address,data):
            saved.append((address,self.read(address,len(data)))); self.write(address,data)
        patch(private,self.read(private,0x300)); self.write(private,b'\x90')
        self.rsp.command(f'Z0,{private:x},1')
        try:
            # Each row: function, element size, selector, x/index, y/layer, layer.
            cases=[]
            for width in (0,1,2,3,255):
                cases += [('sub_00048350',width,0,3,0xABCD0001,0x12340007)]
                for selector in (0,2): cases += [('sub_000485BE',width,selector,3,2,0x12340001)]
            cases += [('sub_00048350',1,0,0xABCD0003,3,7),
                      ('sub_000485BE',1,0,4,2,1),('sub_000485BE',2,2,3,3,1),
                      ('sub_000485BE',2,2,3,2,3),
                      ('sub_000485BE',1,0,0xABCD0003,0x98760002,0x12340001),
                      ('sub_000485BE',2,2,0xABCD0003,0x98760002,0x12340001)]
            for name,width,selector,x,y,layer in cases:
                checkpoint=len(saved)
                patch(BASE+0x21BE,b'\x03');patch(BASE+0xCCA2,bytes([width]))
                patch(BASE+0x21C1,bytes([selector]));patch(BASE+0xCC90,b'\x03\x00');patch(BASE+0xCC8E,b'\x02\x00')
                patch(BASE+0xCB88,bytes.fromhex('1122334455667788'));patch(BASE+0xCBE0,bytes.fromhex('0123456789abcdef11223344'))
                patch(BASE+0xCBA4,(BASE+0x30401).to_bytes(4,'little'))
                patch(BASE+0xCBF0,(BASE+0x30401).to_bytes(4,'little'))
                patch(BASE+0xBE0C,(BASE+0x30501).to_bytes(4,'little'))
                patch(BASE+0x30401,bytes.fromhex('f180123456789abc')*8)
                patch(BASE+0x30501,b'\x03\x00'*12)
                self.write(stack,private.to_bytes(4,'little'))
                self.set_regs(raw,dict(EIP=SPECS[name][0]+0x16D000,ESP=stack,EAX=x,EDX=y,EBX=layer,EFLAGS=original['EFLAGS']&~0x300))
                before=rsp_registers(self.rsp.command('g')); inputs=self.inputs(name,before)
                self.qmp.hmp('cont');limit=time.monotonic()+3
                while self.qmp._cmd({'execute':'query-status'})['return']['running']:
                    if time.monotonic()>limit: raise RuntimeError('private dispatch timeout')
                    time.sleep(.002)
                after=rsp_registers(self.rsp.command('g'))
                if after['EIP']!=private or after['ESP']!=stack+4: raise RuntimeError('private return differs')
                if any(before[r]!=after[r] for r in ('ECX','ESI','EDI','EBP')): raise RuntimeError('preservation differs')
                self.record['layer_dispatch_contracts'].append(dict(functionId=name,kind='isolated-dos-body',interruptsMasked=True,input=inputs,output=self.output(after),registersBefore=before,registersAfter=after))
                for address,data in reversed(saved[checkpoint:]): self.write(address,data)
                del saved[checkpoint:]
        finally:
            self.qmp.hmp('stop');self.rsp.command(f'z0,{private:x},1')
            for address,data in reversed(saved): self.write(address,data)
            self.set_regs(raw,{})

    def finish(self):
        if not self.done or self.pending: self.record['problems'].append('layer dispatch capture incomplete')
