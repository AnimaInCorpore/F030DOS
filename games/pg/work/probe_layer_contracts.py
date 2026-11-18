"""N/A - capture unchanged DOS direct-layer reader; restore private experiments."""
import time
from probe_geometry_contracts import GeometryProbe, BASE
from probe_tail_write import rsp_registers

ENTRY, EXIT = 0x484D8, 0x485BD

class LayerProbe(GeometryProbe):
    def __init__(self, rsp, qmp, read, record):
        self.rsp, self.qmp, self.read, self.record = rsp, qmp, read, record
        self.points, self.pending, self.done = {}, None, False
        record['layer_contracts'] = []

    def arm(self, exe, delta):
        for v, phase, prefix in ((ENTRY, 'entry', bytes.fromhex('5156575589e5')), (EXIT, 'exit', b'\xc3')):
            f, address = v + 0x482A4, v + 0x482A4 + delta
            if exe[f:f+len(prefix)] != prefix or self.read(address, len(prefix)) != prefix:
                raise RuntimeError('direct-layer boundary mismatch')
            if self.rsp.command(f'Z0,{address:x},1') != 'OK':
                raise RuntimeError('direct-layer breakpoint rejected')
            self.points[address] = phase

    def inputs(self, regs):
        layer = regs['EBX'] & 255
        offsets = [(0x21BE, 1), (0xCCA1+layer, 1), (0xCC90, 2),
                   (0xCBA0+layer*4, 4), (0xCB88, 8)]
        count = self.read(BASE+0x21BE, 1)[0]
        width = self.read(BASE+0xCCA1+layer, 1)[0]
        if layer < count and width in (1, 2):
            pointer = int.from_bytes(self.read(BASE+0xCBA0+layer*4, 4), 'little')
            stride = (int.from_bytes(self.read(BASE+0xCC90, 2), 'little')+1) & 65535
            index = ((regs['EDX'] & 65535)*stride+(regs['EAX'] & 65535))*width
            address = (pointer+index) & 0xffffffff
            if not BASE <= address < BASE+0x400000-width:
                raise RuntimeError('sample outside bounded sparse arena')
            offsets.append((address-BASE, width))
        return {'eax': regs['EAX'], 'edx': regs['EDX'], 'ebx': regs['EBX'],
                'stateSpans': [{'offset': o, 'hex': self.read(BASE+o, n).hex()} for o,n in offsets]}

    def output(self, regs):
        return {**{r.lower(): regs[r] for r in ('EAX','EDX','EBX')},
                'scratchHex': self.read(BASE+0xCB88, 8).hex()}

    def hit(self, regs, at):
        if self.points[regs['EIP']] == 'entry':
            self.pending = {'functionId': 'sub_000484D8', 'kind': 'connected-poland',
                'at': at, 'input': self.inputs(regs), 'registersBefore': regs.copy()}
            return
        event = self.pending
        if regs['ESP'] != event['registersBefore']['ESP']:
            raise RuntimeError('layer stack mismatch')
        event.update(output=self.output(regs), registersAfter=regs.copy())
        self.record['layer_contracts'].append(event)
        self.pending = None
        for address in self.points:
            self.rsp.command(f'z0,{address:x},1')
        self.points.clear()
        self.isolated()
        self.done = True

    def isolated(self):
        raw = self.rsp.command('g')
        original = rsp_registers(raw)
        private, stack = 0xF00000, 0xF00100
        saved = []
        def save_write(address, data):
            saved.append((address, self.read(address, len(data))))
            self.write(address, data)
        save_write(private, self.read(private, 0x300))
        save_write(BASE+0xCB88, bytes.fromhex('1122334455667788'))
        save_write(BASE+0x21BE, b'\x03')
        save_write(BASE+0xCCA2, b'\x01')
        save_write(BASE+0xCBA4, (BASE+0x30401).to_bytes(4,'little'))
        save_write(BASE+0xCC90, b'\x03\x00')
        save_write(BASE+0x30401, bytes.fromhex('f180123456789abc')*4)
        self.write(private, b'\x90')
        self.rsp.command(f'Z0,{private:x},1')
        cases = [(1,0,0,1),(1,3,2,1),(2,0,0,1),(2,3,2,1),
                 (0,0,0,1),(3,0,0,1),(255,0,0,1),(1,0,0,3),
                 (1,0xABCD0003,0x98760002,0x12340001),(2,1,1,1)]
        try:
            for width,x,y,layer in cases:
                self.write(BASE+0xCCA2, bytes([width]))
                self.write(BASE+0xCC90, (65535 if (width,x,y)==(2,1,1) else 3).to_bytes(2,'little'))
                self.write(stack, private.to_bytes(4,'little'))
                self.set_regs(raw, {'EIP': ENTRY+0x16D000,'ESP':stack,'EAX':x,'EDX':y,'EBX':layer,
                                    'EFLAGS':original['EFLAGS'] & ~0x300})
                before = rsp_registers(self.rsp.command('g'))
                inputs = self.inputs(before)
                self.qmp.hmp('cont')
                limit = time.monotonic()+3
                while self.qmp._cmd({'execute':'query-status'})['return']['running']:
                    if time.monotonic()>limit:
                        self.qmp.hmp('stop')
                        raise RuntimeError('layer private call timeout')
                    time.sleep(0.002)
                after = rsp_registers(self.rsp.command('g'))
                if after['EIP'] != private or after['ESP'] != stack+4 or any(before[r]!=after[r] for r in ('ECX','ESI','EDI','EBP')):
                    raise RuntimeError('layer return/preservation mismatch')
                self.record['layer_contracts'].append({'functionId':'sub_000484D8','kind':'isolated-dos-body',
                    'interruptsMasked':True,'input':inputs,'output':self.output(after),
                    'registersBefore':before,'registersAfter':after})
        finally:
            self.qmp.hmp('stop')
            self.rsp.command(f'z0,{private:x},1')
            for address,data in reversed(saved):
                self.write(address,data)
            self.set_regs(raw,{})

    def finish(self):
        if not self.done or self.pending:
            self.record['problems'].append('direct-layer contracts incomplete')
