"""Direct boot boundaries for original equipment and country-table producers."""
import hashlib
from probe_geometry_contracts import BASE

SPECS = {'sub_000370CE': (0x370ce, 0x37215), 'sub_000382DC': (0x382dc, 0x38405)}
CALLS = {0x382f6: 'fill', 0x38333: 'open', 0x38377: 'read-count',
         0x38392: 'read-rows', 0x3839c: 'close'}

class StartupProducerProbe:
    def __init__(self, rsp, read, record, out):
        self.rsp, self.read, self.record, self.out = rsp, read, record, out
        self.points, self.expected, self.pending, self.calls, self.done = {}, {}, {}, {}, set()
        record['startup_producers'] = []
        record['startup_producer_calls'] = []

    def arm_boot(self, exe):
        def arm(v, name, phase, size):
            address = v + 0x16d000
            self.points[address] = (name, phase)
            self.expected[address] = exe[v + 0x482a4:v + 0x482a4 + size]
            if self.rsp.command(f'Z0,{address:x},1') != 'OK':
                raise RuntimeError('startup producer breakpoint rejected')
        for name, (entry, end) in SPECS.items():
            arm(entry, name, 'entry', 8)
            arm(end, name, 'exit', 1)
        for v, kind in CALLS.items():
            arm(v, 'sub_000382DC', kind + '-entry', 5)
            arm(v + 5, 'sub_000382DC', kind + '-exit', 1)

    def memory(self, address, size):
        return b''.join(self.read(address + i, min(4096, size-i)) for i in range(0, size, 4096))

    def save(self, name, data):
        (self.out / name).write_bytes(data)
        return {'file': name, 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest()}

    def snapshot(self, name, phase, regs, at):
        return {'functionId': name, 'phase': phase, 'at': at, 'registers': regs.copy(),
                'arena': self.save(name + '-' + phase + '.obj2', self.memory(BASE, 0x33240))}

    def hit(self, regs, at):
        pc = regs['EIP']
        name, phase = self.points[pc]
        if self.read(pc, len(self.expected[pc])) != self.expected[pc]:
            raise RuntimeError(f'startup producer placement/bytes mismatch at {pc:x}')
        if phase in ('entry', 'exit'):
            if phase == 'entry':
                if name in self.pending or name in self.done:
                    raise RuntimeError('unexpected repeated startup producer')
                self.pending[name] = self.snapshot(name, phase, regs, at)
            else:
                event = self.pending.pop(name)
                before = event['registers']
                if any(before[r] != regs[r] for r in ('ESP', 'EBX', 'ECX', 'EDX', 'ESI', 'EDI', 'EBP')):
                    raise RuntimeError('startup producer register/stack mismatch')
                self.record['startup_producers'].extend([event, self.snapshot(name, phase, regs, at)])
                for address in [a for a, pair in self.points.items() if pair[0] == name]:
                    self.rsp.command(f'z0,{address:x},1')
                    del self.points[address]
                self.done.add(name)
            return
        kind, part = phase.rsplit('-', 1)
        if name not in self.pending:
            return
        if part == 'entry':
            if name in self.calls:
                raise RuntimeError('overlapping startup producer calls')
            event = {'functionId': name, 'kind': kind, 'callVaddr': pc - 0x16d000,
                     'at': at, 'registersBefore': regs.copy()}
            if kind == 'open':
                path = self.read(regs['EAX'], 260)
                if b'\0' not in path:
                    raise RuntimeError('startup open path unterminated')
                event['path'] = path.split(b'\0', 1)[0].decode('cp437')
            self.calls[name] = event
            return
        if name not in self.calls:
            return
        event = self.calls.pop(name)
        before = event['registersBefore']
        if event['kind'] != kind or pc - 0x16d000 != event['callVaddr'] + 5 or regs['ESP'] != before['ESP']:
            raise RuntimeError('startup producer call pairing mismatch')
        event['registersAfter'] = regs.copy()
        if kind.startswith('read-'):
            if regs['EAX'] > before['EBX'] or before['EDX'] * regs['EAX'] > 0x20000:
                raise RuntimeError('startup producer read size outside bound')
            size = before['EDX'] * regs['EAX']
            event['data'] = self.save('startup-' + kind + '.bin', self.memory(before['EAX'], size))
        self.record['startup_producer_calls'].append(event)

    def finish(self):
        if self.pending or self.calls or self.done != set(SPECS):
            self.record['problems'].append('startup producer entry/exit capture incomplete')
