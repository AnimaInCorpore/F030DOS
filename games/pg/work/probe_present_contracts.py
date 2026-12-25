"""N/A - DOS oracle probe: entry/exit witnesses of the present function sub_000481AB.

sub_000481AB(al = rect-record index) -> sub_0004A485 draws the dirty rectangle to the screen
through the display driver, with a software cursor. A witness holds everything the call can
read or write: the whole data window 0x1E0000..0x400000 before and after (saved with
`pmemsave`, paging is off), the 640x480 linear framebuffer before and after, and every call
to a function pointer the present path uses (display-driver exports 5, 6, 11 and the game
callbacks), with its stack arguments. Expected values are DOS output only.
"""
import struct
import hashlib

ENTRY = 0x481AB
ENTRY_BYTES = bytes.fromhex('53515256575589e581')
FILE_DELTA = 0x482A4
ARENA = 0x1E0000
WINDOW = 0x220000                      # 0x1E0000..0x400000
LFB = 0xFD000000
SCREEN_BYTES = 640 * 480
# function pointers in the arena the present path calls through (offset -> name)
POINTERS = {0x55E4: 'driver11', 0x55CC: 'driver5', 0x55D0: 'driver6', 0xEFF0: 'cb_eff0', 0xF000: 'cb_f000', 0xF004: 'cb_f004'}
MAX_CASES = 8
LOW_BYTES = 0x1000                      # DOS linear 0..0xFFF: the mouse state at 0x4F0 is polled by the present path
WANTED = (1, 2, 3, 4)                   # record indices of the tactical frame (menus and briefing use others)


class PresentProbe:
    def __init__(self, rsp, qmp, read, record, out, activate_at=None, capture_palette=False):
        self.rsp, self.qmp, self.read, self.record, self.out = rsp, qmp, read, record, out
        self.points, self.pending, self.count, self.seen_calls = {}, None, 0, 0
        self.activate_at = activate_at          # route checkpoint from which witnesses are recorded
        self.capture_palette = capture_palette
        self.recording = activate_at is None
        record['present_contracts'] = []

    def arm(self, exe, delta):
        f = ENTRY + FILE_DELTA
        if exe[f:f + len(ENTRY_BYTES)] != ENTRY_BYTES or self.read(f + delta, len(ENTRY_BYTES)) != ENTRY_BYTES:
            raise RuntimeError('present entry mismatch')
        self.entry = f + delta
        self.insert(self.entry, ('enter',))          # always armed: the stops keep the guest's pace the route needs

    def activate(self):
        self.recording = True

    def u32s(self, address, count):
        return list(struct.unpack(f'<{count}I', self.read(address, 4 * count)))

    def save(self, address, size, name):
        path = self.out / name
        self.qmp.hmp(f'pmemsave {address:#x} {size:#x} "{path.as_posix()}"')
        if not path.is_file() or path.stat().st_size != size:
            raise RuntimeError(f'pmemsave of {size} bytes at {address:#x} failed')
        return name

    def insert(self, address, tag):
        if address not in self.points:
            if self.rsp.command(f'Z0,{address:x},1') != 'OK':
                raise RuntimeError('breakpoint rejected')
        self.points[address] = tag

    def remove(self, address):
        if address in self.points:
            self.rsp.command(f'z0,{address:x},1')
            del self.points[address]

    def hit(self, regs, at):
        tag = self.points[regs['EIP']]
        if tag[0] == 'enter':
            self.enter(regs, at)
        elif tag[0] == 'call':
            self.call(tag[1], regs, at)
        else:
            self.leave(regs, at)

    def enter(self, regs, at):
        self.seen_calls += 1
        self.record.setdefault('present_call_log', []).append([round(at, 2), regs['EAX'] & 255, self.recording])
        if not self.recording or self.pending is not None or self.count >= MAX_CASES or (regs['EAX'] & 255) not in WANTED:
            return
        esp = regs['ESP']
        ret = self.u32s(esp, 1)[0]
        n = self.count
        pointers = {name: self.u32s(ARENA + off, 1)[0] for off, name in POINTERS.items()}
        ev = {'functionId': 'sub_000481AB', 'kind': 'connected-poland', 'at': at, 'esp': esp, 'ret': ret,
              'al': regs['EAX'] & 255, 'pointers': pointers, 'calls': [], 'n': n,
              'windowBeforeFile': self.save(ARENA, WINDOW, f'present-{n}.window.before'),
              'screenBeforeFile': self.save(LFB, SCREEN_BYTES, f'present-{n}.screen.before'),
              'lowBeforeFile': self.save(0, LOW_BYTES, f'present-{n}.low.before'),
              'registers': {k: regs[k] for k in ('EAX', 'EBX', 'ECX', 'EDX', 'ESI', 'EDI', 'EBP')}}
        if self.capture_palette:
            shot=self.out/f'present-{n}.screen.before.ppm'
            self.qmp.hmp(f'screendump "{shot.as_posix()}"')
            if not shot.is_file():raise RuntimeError('present screenshot missing')
            ev['screenBeforePpm']={'file':shot.name,'sha256':hashlib.sha256(shot.read_bytes()).hexdigest()}
        self.pending = ev
        self.insert(ret, ('leave',))
        for name, address in pointers.items():
            if address:
                self.insert(address, ('call', name))

    def call(self, name, regs, at):
        if self.pending is None:
            return
        esp = regs['ESP']
        self.pending['calls'].append({'target': name, 'address': regs['EIP'], 'esp': esp, 'args': self.u32s(esp + 4, 5),
                                      'retAddress': self.u32s(esp, 1)[0], 'at': at})

    def leave(self, regs, at):
        ev = self.pending
        if ev is None or regs['EIP'] != ev['ret'] or regs['ESP'] != ev['esp'] + 4:
            return
        self.pending = None
        n = ev['n']
        ev['windowAfterFile'] = self.save(ARENA, WINDOW, f'present-{n}.window.after')
        ev['screenAfterFile'] = self.save(LFB, SCREEN_BYTES, f'present-{n}.screen.after')
        ev['eax'] = regs['EAX']
        ev['exitAt'] = at
        ev['registersAfter'] = {k: regs[k] for k in ('EAX', 'EBX', 'ECX', 'EDX', 'ESI', 'EDI', 'EBP', 'ESP')}
        for address in [a for a, t in self.points.items() if t[0] in ('leave', 'call')]:
            self.remove(address)
        self.record['present_contracts'].append(ev)
        self.count += 1

    def finish(self):
        self.record['present_calls_seen'] = self.seen_calls
        if self.count == 0:
            self.record['problems'].append('no present witness')
