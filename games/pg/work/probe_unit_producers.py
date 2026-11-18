"""N/A - measure original inline unit finalizers and the naming function."""
import time
from probe_geometry_contracts import GeometryProbe, BASE
from probe_tail_write import rsp_registers

NAME,NAME_END=0x2A980,0x2AB07
ROW_START,ROW_END=0x378B3,0x37A17
RESERVE_START,RESERVE_END=0x37B56,0x37C46

class UnitProducerProbe(GeometryProbe):
    def __init__(self,rsp,qmp,read,record):
        self.rsp,self.qmp,self.read,self.record=rsp,qmp,read,record
        self.points,self.pending,self.done={},{},False
        self.frame=None
        record['unit_names']=[];record['unit_finalizers']=[];record['unit_producer_boundaries']=[]

    def memory(self,address,n):
        return b''.join(self.read(address+i,min(4096,n-i)) for i in range(0,n,4096))

    def arm(self,exe,delta):
        self.expected={}
        for v,kind,n in [(NAME,'name-entry',6),(NAME_END,'name-exit',1),
                         (ROW_START+4,'row-entry',2),(ROW_END,'row-exit',1),
                         (RESERVE_START+2,'reserve-entry',3),(RESERVE_END,'reserve-exit',1),
                         (0x37722,'units-entry',1),(0x37C50,'units-exit',1)]:
            p=v+0x482A4+delta;self.expected[p]=exe[v+0x482A4:v+0x482A4+n]
            if self.read(p,n)!=self.expected[p]:raise RuntimeError('unit producer placement mismatch')
            if self.rsp.command(f'Z0,{p:x},1')!='OK':raise RuntimeError('unit breakpoint rejected')
            self.points[p]=kind

    def inputs(self,slot,side,regs):
        record=0x11C54+slot*98+side*49
        row=self.read(BASE+record,49)
        equipment={int.from_bytes(row[o:o+2],'little') for o in (0x15,0x17,0x19)}
        spans=[dict(offset=record,hex=row.hex())]
        for o,n in [(0xC18,16),(0x2A66,1),(0x2B3F,1),(0x2B31,4)]:
            spans.append(dict(offset=o,hex=self.read(BASE+o,n).hex()))
        for index in sorted(equipment):
            offset=0x179B0+index*50
            if offset+50>0x33240:raise RuntimeError('equipment outside bounded arena')
            spans.append(dict(offset=offset,hex=self.read(BASE+offset,50).hex()))
        return dict(eax=regs['EAX'],edx=regs['EDX'],ebx=regs['EBX'],slot=slot,side=side,
                    nameTemporary=(regs['ESP']-64)&0xffffffff,stateSpans=spans)

    def output(self,event,regs):
        o=0x11C54+event['input']['slot']*98+event['input']['side']*49
        return {**{k.lower():regs[k] for k in ('EAX','EDX','EBX')},'stateSpans':[
            dict(offset=o,hex=self.read(BASE+o,49).hex()),
            dict(offset=0x2B31,hex=self.read(BASE+0x2B31,4).hex())]}

    def boundary(self,regs,phase):
        frame=regs['EBP']
        self.record['unit_producer_boundaries'].append(dict(phase=phase,registers=regs.copy(),
            activeCountsHex=self.read(frame-0x14,2).hex(),reserveCountsHex=self.read(frame-0x10,2).hex(),
            unitsHex=self.memory(BASE+0x11C54,200*98).hex(),
            countersHex=self.read(BASE+0x2B2D,8).hex(),authoredCoordinatesHex=self.read(BASE+0x11B3C,80).hex()))

    def hit(self,regs,at):
        pc=regs['EIP'];phase=self.points[pc]
        if self.read(pc,len(self.expected[pc]))!=self.expected[pc]:raise RuntimeError('unit boundary bytes differ')
        if phase=='units-entry':self.boundary(regs,'entry');return
        if phase=='units-exit':
            self.boundary(regs,'exit')
            for p in self.points:self.rsp.command(f'z0,{p:x},1')
            self.points.clear();self.isolated();self.done=True;return
        if phase.endswith('entry'):
            if phase=='name-entry':slot,side=regs['EAX']&255,regs['EDX']&255;key='name'
            else:
                slot=self.read(regs['EBP']-12,1)[0];side=self.read(regs['EBP']-4,1)[0];key='row'
                pointer=int.from_bytes(self.read(regs['EBP']-0x1C,4),'little')
                if pointer!=BASE+0x11C54+slot*98+side*49:raise RuntimeError('temporary/discard unit path outside selected capture')
            self.pending[key]=dict(functionId='sub_0002A980' if key=='name' else 'sub_00037216',
                slice='naming' if key=='name' else 'reserve-finalizer' if phase.startswith('reserve') else 'active-finalizer',
                kind='connected-poland',at=at,input=self.inputs(slot,side,regs),registersBefore=regs.copy())
            if key=='row':self.pending[key]['nameCalls']=[]
            return
        key='name' if phase=='name-exit' else 'row';event=self.pending.pop(key)
        if event['registersBefore']['ESP']!=regs['ESP']:raise RuntimeError('unit stack differs')
        event.update(output=self.output(event,regs),registersAfter=regs.copy())
        self.record['unit_names' if key=='name' else 'unit_finalizers'].append(event)
        if key=='name' and 'row' in self.pending:self.pending['row']['nameCalls'].append(len(self.record['unit_names'])-1)

    def isolated(self):
        raw=self.rsp.command('g');original=rsp_registers(raw);saved=[]
        def patch(address,data):saved.append((address,self.memory(address,len(data))));self.write(address,data)
        private,frame=0xF00000,0xF00200
        patch(private,self.memory(private,0x500));self.write(private,b'\x90')
        self.rsp.command(f'Z0,{private:x},1')
        suspended=[v+0x16D000 for v in (0x60907,0x60925,0x60926,0x6095C,0x378B3,0x37B56)] if 'loader_state' in self.record else []
        for address in suspended:self.rsp.command(f'z0,{address:x},1')
        def run(changes,stop):
            self.set_regs(raw,dict(EFLAGS=original['EFLAGS']&~0x300,**changes))
            before=rsp_registers(self.rsp.command('g'))
            self.qmp.hmp('cont');limit=time.monotonic()+4
            while self.qmp._cmd({'execute':'query-status'})['return']['running']:
                if time.monotonic()>limit:raise RuntimeError('unit private call timeout')
                time.sleep(.002)
            after=rsp_registers(self.rsp.command('g'))
            if after['EIP']!=stop:raise RuntimeError(f'unit private stopped at {after["EIP"]:x}, expected {stop:x}')
            return before,after
        def undo(checkpoint):
            for address,data in reversed(saved[checkpoint:]):self.write(address,data)
            del saved[checkpoint:]
        try:
            name_cases=[(s,0,'ABCDEFGHIJKLMNOPQRSTUVWX') for s in (0,1,2,3,9,10,11,12,19,20,21,22,99,110,111,112,120,121,122,254,255)]
            name_cases += [(5,1,''),(0xABCD0002,0x98760001,'Z')]
            for slot,side,label in name_cases:
                cp=len(saved);o=0x11C54+(slot&255)*98+(side&255)*49
                row=bytearray(b'\xa5'*49);row[0x15:0x17]=b'\x01\x00';row[0x17:0x1B]=bytes(4)
                patch(BASE+o,row);patch(BASE+0x179B0+50,label.encode()+b'\0')
                stack=frame;self.write(stack,private.to_bytes(4,'little'))
                # Inputs must be retained before the original executes.
                self.set_regs(raw,dict(EIP=NAME+0x16D000,ESP=stack,EAX=slot,EDX=side,EFLAGS=original['EFLAGS']&~0x300))
                before=rsp_registers(self.rsp.command('g'));inp=self.inputs(slot&255,side&255,before)
                before,after=run(dict(EIP=NAME+0x16D000,ESP=stack,EAX=slot,EDX=side),private)
                if after['ESP']!=stack+4 or any(before[k]!=after[k] for k in ('EBX','ECX','ESI','EDI','EBP')):raise RuntimeError('name private preservation differs')
                event=dict(functionId='sub_0002A980',slice='naming',kind='isolated-dos-body',input=inp,registersBefore=before,registersAfter=after,interruptsMasked=True)
                event['output']=self.output(event,after);self.record['unit_names'].append(event);undo(cp)
            # side, campaign, mode, primary attribute, secondary index, transport, transport class, reserve
            cases=[(0,0,0,7,2,0,0,False),(0,0,0,0,2,0,0,False),
                (1,0,0,0,0,0,0,False),(0,0,0,9,0,3,1,False),
                (1,0,0,9,0,3,2,False),(0,1,0,0,2,3,1,False),
                (1,1,0,0,2,3,1,False),(0,1,1,0,2,3,2,False),
                (0,1,0,0,2,3,1,True),(1,0,0,0,2,3,2,True)]
            for side,campaign,mode,primary,secondary,transport,cls,reserve in cases:
                cp=len(saved);slot=80 if reserve else 7;o=0x11C54+slot*98+side*49
                row=bytearray(b'\xa5'*49)
                for offset,value in ((0x15,1),(0x17,secondary),(0x19,transport)):row[offset:offset+2]=value.to_bytes(2,'little')
                row[0x1f]=0 # excludes the separate optional random producer when mode>1
                patch(BASE+o,row);patch(BASE+0x2A66,bytes([mode]));patch(BASE+0x2B3F,bytes([campaign]));patch(BASE+0x2B31,bytes.fromhex('0001ff80'))
                for index in (1,2,3):
                    equip=bytearray(50);equip[:6]=b'UnitX\0';equip[0x25]=primary if index==1 else 13;equip[0x26]=17;equip[0x22]=cls
                    patch(BASE+0x179B0+index*50,equip)
                patch(frame-4,bytes([side]));patch(frame-12,bytes([slot]));patch(frame-0x1C,(BASE+o).to_bytes(4,'little'))
                start,end=(RESERVE_START,RESERVE_END) if reserve else (ROW_START,ROW_END)
                stop=end+0x16D000;self.rsp.command(f'Z0,{stop:x},1')
                changes=dict(EIP=start+0x16D000,ESP=frame-0x6C,EBP=frame,EAX=0x12345678,EDX=0x87654321,EBX=0xABCDEF01)
                self.set_regs(raw,dict(EFLAGS=original['EFLAGS']&~0x300,**changes));before=rsp_registers(self.rsp.command('g'));inp=self.inputs(slot,side,before)
                before,after=run(changes,stop)
                self.rsp.command(f'z0,{stop:x},1')
                if before['ESP']!=after['ESP'] or before['EBP']!=after['EBP']:raise RuntimeError('inline finalizer frame differs')
                event=dict(functionId='sub_00037216',slice='reserve-finalizer' if reserve else 'active-finalizer',kind='isolated-dos-body',input=inp,registersBefore=before,registersAfter=after,interruptsMasked=True)
                event['output']=self.output(event,after);self.record['unit_finalizers'].append(event);undo(cp)
        finally:
            self.qmp.hmp('stop');self.rsp.command(f'z0,{private:x},1')
            for address,data in reversed(saved):self.write(address,data)
            self.set_regs(raw,{})
            for address in suspended:self.rsp.command(f'Z0,{address:x},1')

    def finish(self):
        if self.pending or not self.done:self.record['problems'].append('decoded unit producer capture incomplete')
