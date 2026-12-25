"""Controlled original DOS sub_00038EC6 calls, restored before route resumes."""
import time
from probe_geometry_contracts import GeometryProbe, BASE
from probe_tail_write import rsp_registers

class EquipmentDateProbe(GeometryProbe):
    def __init__(self, rsp, qmp, read, record):
        self.rsp, self.qmp, self.read, self.record = rsp, qmp, read, record
        self.points, self.done = {}, False
        record['equipment_date'] = []

    def arm(self, exe, delta):
        v = 0x37722
        address = v + 0x482a4 + delta
        expected = exe[v + 0x482a4:v + 0x482a4 + 1]
        if self.read(address, len(expected)) != expected:
            raise RuntimeError('date probe anchor mismatch')
        if self.rsp.command(f'Z0,{address:x},1') != 'OK':
            raise RuntimeError('date probe breakpoint rejected')
        self.points[address] = 'anchor'
        self.code = 0x38ec6 + 0x482a4 + delta
        if self.read(self.code, 6) != bytes.fromhex('535152565755'):
            raise RuntimeError('date function entry mismatch')

    def hit(self, regs, at):
        address = regs['EIP']
        if self.rsp.command(f'z0,{address:x},1') != 'OK':
            raise RuntimeError('date probe anchor removal failed')
        self.points.clear()
        raw = self.rsp.command('g')
        original = rsp_registers(raw)
        private, stack = 0xf00000, 0xf00200
        saved = []
        def patch(address, data):
            saved.append((address, self.read(address, len(data))))
            self.write(address, data)
        cases = [
            # day, month, year, start-month, start-year, end-year, prior
            (30, 12, 39, 12, 39, 39, 0), (31, 12, 39, 1, 40, 40, 0),
            (60, 12, 39, 1, 40, 40, 1), (61, 12, 39, 2, 40, 40, 0),
            (1, 13, 39, 1, 40, 40, 0), (1, 24, 39, 12, 40, 40, 1),
            (1, 25, 39, 1, 41, 41, 0), (0, 0, 0, 0, 0, 0, 0),
            (1, 9, 39, 10, 39, 40, 0), (1, 9, 39, 9, 39, 39, 0),
            (1, 9, 39, 9, 39, 39, 1), (1, 9, 40, 9, 39, 39, 0),
            (1, 9, 39, 9, 39, 40, 2), (1, 9, 39, 9, 39, 40, 6),
            (127, 127, 127, 12, 127, 127, 0), (128, 128, 128, 1, 0, 0, 0),
            (255, 255, 255, 255, 255, 255, 0), (31, 12, 127, 1, 128, 128, 0),
        ]
        try:
            patch(private, self.read(private, 0x500))
            self.write(private, b'\x90')
            if self.rsp.command(f'Z0,{private:x},1') != 'OK':
                raise RuntimeError('private return breakpoint rejected')
            patch(BASE + 0x2b82, self.read(BASE + 0x2b82, 3))
            rowaddr = BASE + 0x179b0 + 50
            patch(rowaddr, self.read(rowaddr, 50))
            for number, (day, month, year, start_month, start_year, end_year, prior) in enumerate(cases):
                row = bytearray((i * 13 + number) & 255 for i in range(50))
                row[40], row[46], row[47], row[48] = prior, start_month, start_year, end_year
                self.write(rowaddr, row)
                self.write(BASE + 0x2b82, bytes((day, month, year)))
                self.write(stack, private.to_bytes(4, 'little'))
                changes = dict(EIP=self.code, ESP=stack, EAX=0x12340001,
                               EBX=0x11223344, ECX=0x55667788, EDX=0x99aabbcc,
                               ESI=0x13579bdf, EDI=0x2468ace0, EBP=0x10203040,
                               EFLAGS=original['EFLAGS'] & ~0x300)
                self.set_regs(raw, changes)
                before = rsp_registers(self.rsp.command('g'))
                self.qmp.hmp('cont')
                limit = time.monotonic() + 4
                while self.qmp._cmd({'execute': 'query-status'})['return']['running']:
                    if time.monotonic() > limit:
                        raise RuntimeError('date private call timeout')
                    time.sleep(.002)
                after = rsp_registers(self.rsp.command('g'))
                if after['EIP'] != private or after['ESP'] != stack + 4:
                    raise RuntimeError('date private return mismatch')
                if any(before[r] != after[r] for r in ('EBX', 'ECX', 'EDX', 'ESI', 'EDI', 'EBP')):
                    raise RuntimeError('date preserved register mismatch')
                self.record['equipment_date'].append(dict(dateHex=bytes((day, month, year)).hex(),
                    rowBefore=row.hex(), rowAfter=self.read(rowaddr, 50).hex(),
                    registersBefore=before, registersAfter=after, interruptsMasked=True))
        finally:
            self.qmp.hmp('stop')
            self.rsp.command(f'z0,{private:x},1')
            for address, data in reversed(saved):
                self.write(address, data)
            self.set_regs(raw, {})
        self.done = True

    def finish(self):
        if not self.done or len(self.record['equipment_date']) != 18:
            self.record['problems'].append('equipment date capture incomplete')
