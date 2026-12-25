"""N/A - capture original Poland loader state; no game implementation."""
import hashlib
import capstone

BASE = 0x1E0000
SPECS = {'sub_00037216': (0x37216, 0x37E74),
         'sub_00037E75': (0x37E75, 0x382DB),
         'sub_0003AFF3': (0x3AFF3, 0x3B290)}


class LoaderStateProbe:
    def __init__(self, rsp, read, out, record):
        self.rsp, self.read, self.out, self.record = rsp, read, out, record
        self.points, self.pending, self.done = {}, {}, set()
        self.read_pending, self.positions = {}, {}
        self.string_pending = {}
        record['loader_state'] = []
        record['loader_reads'] = []
        record['loader_strings'] = []
        record['country_dispatch'] = []
        record['scenario_header'] = []
        self.header_pending = None
        self.scenario_open_pending = None
        record['scenario_open'] = []
        self.country_pending = None

    def arm(self, exe, delta):
        for name, (entry, end) in SPECS.items():
            for v, phase, prefix in ((entry, 'entry', bytes.fromhex('53515256575589e5')),
                                      (end, 'exit', b'\xc3')):
                f = v + 0x482A4
                address = f + delta
                if exe[f:f + len(prefix)] != prefix or self.read(address, len(prefix)) != prefix:
                    raise RuntimeError(f'loader state boundary mismatch: {name}')
                if self.rsp.command(f'Z0,{address:x},1') != 'OK':
                    raise RuntimeError('loader state breakpoint rejected')
                self.points[address] = (name, phase)
            decoder = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_32)
            raw = exe[entry + 0x482A4:end + 0x482A4]
            for ins in decoder.disasm(raw, entry):
                if ins.mnemonic != 'call' or ins.op_str != '0x66170':
                    continue
                for v, phase in ((ins.address, 'read-entry'),
                                 (ins.address + ins.size, 'read-exit')):
                    f, address = v + 0x482A4, v + 0x482A4 + delta
                    # The original five-byte call and following instruction
                    # establish this boundary; relocated operands after it may differ.
                    expected = exe[f:f + (5 if phase == 'read-entry' else 1)]
                    if self.read(address, len(expected)) != expected:
                        raise RuntimeError(f'loader read boundary mismatch: {v:x}')
                    if self.rsp.command(f'Z0,{address:x},1') != 'OK':
                        raise RuntimeError('loader read breakpoint rejected')
                    self.points[address] = (name, phase)
        for v, phase, length in ((0x37388, 'scenario-open-entry', 5), (0x3738d, 'scenario-open-exit', 1)):
            f, address = v + 0x482A4, v + 0x482A4 + delta
            expected = exe[f:f + length]
            if self.read(address, length) != expected or self.rsp.command(f'Z0,{address:x},1') != 'OK':
                raise RuntimeError('scenario open boundary mismatch')
            self.points[address] = ('scenario-open', phase)
        for v, phase in ((0x373b9, 'header-entry'), (0x37700, 'header-exit')):
            f, address = v + 0x482A4, v + 0x482A4 + delta
            expected = exe[f:f + 1]
            if self.read(address, 1) != expected or self.rsp.command(f'Z0,{address:x},1') != 'OK':
                raise RuntimeError('scenario header boundary mismatch')
            self.points[address] = ('scenario-header', phase)
        for v, phase, expected in ((0x3771B, 'country-entry', bytes.fromhex('e891180000')),
                                   (0x37720, 'country-exit', bytes.fromhex('ebea'))):
            f, address = v + 0x482A4, v + 0x482A4 + delta
            if exe[f:f + len(expected)] != expected or self.read(address, len(expected)) != expected:
                raise RuntimeError('country dispatch boundary mismatch')
            if self.rsp.command(f'Z0,{address:x},1') != 'OK':
                raise RuntimeError('country dispatch breakpoint rejected')
            self.points[address] = ('country-dispatch', phase)
        for name, entry, end, prefix in (
                ('sub_00060907', 0x60907, 0x60925, bytes.fromhex('51508a0a')),
                ('sub_00060926', 0x60926, 0x6095C, bytes.fromhex('51565789c7'))):
            for v, phase, expected in ((entry, 'string-entry', prefix),
                                        (end, 'string-exit', b'\xc3')):
                address, f = v + 0x482A4 + delta, v + 0x482A4
                if exe[f:f + len(expected)] != expected or self.read(address, len(expected)) != expected:
                    raise RuntimeError('string helper boundary mismatch')
                if self.rsp.command(f'Z0,{address:x},1') != 'OK':
                    raise RuntimeError('string helper breakpoint rejected')
                self.points[address] = (name, phase)

    def memory(self, address, size):
        return b''.join(self.read(address + i, min(4096, size - i)) for i in range(0, size, 4096))

    def save(self, name, data):
        (self.out / name).write_bytes(data)
        return {'file': name, 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest()}

    def hit(self, regs, at):
        name, phase = self.points[regs['EIP']]
        if phase == 'scenario-open-entry':
            path = self.memory(regs['EAX'], 260)
            mode = self.memory(regs['EDX'], 16)
            if b'\0' not in path or b'\0' not in mode or self.scenario_open_pending:
                raise RuntimeError('invalid scenario open input')
            self.scenario_open_pending = {'path': path.split(b'\0',1)[0].decode('cp437'),
                'mode': mode.split(b'\0',1)[0].decode('cp437'),
                'at': at, 'registersBefore': regs.copy()}
            return
        if phase == 'scenario-open-exit':
            event=self.scenario_open_pending
            if not event or event['registersBefore']['ESP'] != regs['ESP']:
                raise RuntimeError('scenario open return mismatch')
            self.scenario_open_pending = None
            event['registersAfter'] = regs.copy()
            self.record['scenario_open'].append(event)
            return
        if phase in ('header-entry', 'header-exit'):

            if phase == 'header-entry':
                if self.header_pending is not None:
                    raise RuntimeError('unexpected scenario header entry')
                self.header_pending = (regs['ESP'], regs['EBP'])
            else:
                if self.header_pending != (regs['ESP'], regs['EBP']):
                    raise RuntimeError('scenario header frame differs')
                self.header_pending = None
            self.record['scenario_header'].append({'phase': phase, 'at': at,
                'registers': regs.copy(),
                'frameHex': self.memory(regs['EBP']-0x6c, 0x6c).hex(),
                'arena': self.save(phase+'.obj2', self.memory(BASE, 0x33240))})
            return
        if phase in ('country-entry', 'country-exit'):

            if phase == 'country-entry':
                if self.country_pending is not None or regs['EDX'] != 0:
                    raise RuntimeError('unexpected country dispatch entry')
                side = regs['EAX']
                if side not in (0, 1):
                    raise RuntimeError('unexpected country side')
                self.country_pending = (side, regs['ESP'])
            else:
                if self.country_pending is None or regs['ESP'] != self.country_pending[1]:
                    raise RuntimeError('country dispatch return stack mismatch')
                side = self.country_pending[0]
                self.country_pending = None
            arena = self.memory(BASE, 0x33240)
            event = {'side': side, 'phase': phase, 'at': at, 'registers': regs.copy(),
                     'arena': self.save(f'country-{side}-{phase}.obj2', arena)}
            if phase == 'country-entry':
                lists = []
                for slot in range(5):
                    country = arena[0x1dd68 + 2 * slot + side]
                    if not country:
                        break
                    group = arena[0x1067b + country]
                    for index in range(12):
                        offset = 0xf23c + group * 48 + index * 4
                        pointer = int.from_bytes(arena[offset:offset + 4], 'little')
                        raw = bytearray()
                        for n in range(4096):
                            word = self.read(pointer + 2 * n, 2)
                            raw.extend(word)
                            if word == b'\xff\xff':
                                break
                        else:
                            raise RuntimeError('country equipment list lacks terminator')
                        lists.append({'slot': slot, 'country': country, 'group': group,
                                      'index': index, 'pointer': pointer, 'hex': raw.hex()})
                event['lists'] = lists
            self.record['country_dispatch'].append(event)
            return
        if phase == 'string-entry':
            if not self.pending:
                return
            source = self.read(regs['EDX'], 64)
            destination = self.read(regs['EAX'], 64)
            if 0 not in source or 0 not in destination:
                raise RuntimeError('string capture exceeds terminated 64-byte scope')
            if regs['EAX'] == regs['EDX']:
                raise RuntimeError('this string fixture requires distinct buffers')
            self.string_pending[name] = {'functionId': name, 'at': at,
                'input': {'sourceHex': source.hex(), 'destinationHex': destination.hex()},
                'registersBefore': regs.copy()}
            return
        if phase == 'string-exit':
            if name not in self.string_pending:
                return
            event = self.string_pending.pop(name)
            before = event['registersBefore']
            if regs['ESP'] != before['ESP'] or any(regs[r] != before[r]
                    for r in ('EBX', 'ECX', 'ESI', 'EDI', 'EBP')):
                raise RuntimeError('string helper register/stack contract differs')
            event.update(registersAfter=regs.copy(), output={
                'destinationHex': self.read(before['EAX'], 64).hex(),
                'eaxReturnsDestination': regs['EAX'] == before['EAX'],
                'edxSourceDelta': (regs['EDX'] - before['EDX']) & 0xffffffff})
            self.record['loader_strings'].append(event)
            return
        if phase == 'read-entry':
            size = regs['EDX'] * regs['EBX']
            if size > 0x20000:
                raise RuntimeError('loader read exceeds bounded capture scope')
            stream = regs['ECX']
            self.read_pending[name] = {
                'functionId': name, 'calleeId': 'sub_00066170',
                'callVaddr': regs['EIP'] - 0x16D000, 'at': at,
                'destination': regs['EAX'], 'stream': stream,
                'fileOffset': self.positions.get((name, stream), 0),
                'itemSize': regs['EDX'], 'itemCount': regs['EBX'],
                'registersBefore': regs.copy()}
            return
        if phase == 'read-exit':
            # Some return boundaries are also branch joins (e.g. 0x38199).
            # A hit without the paired call is not an fread return witness.
            if name not in self.read_pending:
                return
            event = self.read_pending.pop(name)
            if regs['EIP'] - 0x16D000 != event['callVaddr'] + 5:
                raise RuntimeError('loader read returned at the wrong boundary')
            if regs['ESP'] != event['registersBefore']['ESP']:
                raise RuntimeError('loader stream read stack mismatch')
            if regs['EAX'] > event['itemCount']:
                raise RuntimeError('loader stream returned too many items')
            size = regs['EAX'] * event['itemSize']
            number = len(self.record['loader_reads'])
            event.update(returnedItems=regs['EAX'], registersAfter=regs.copy(),
                         data=self.save(f'loader-read-{number:03}.bin',
                                        self.memory(event['destination'], size)))
            self.positions[(name, event['stream'])] = event['fileOffset'] + size
            self.record['loader_reads'].append(event)
            return
        arena = self.memory(BASE, 0x33240)
        event = {'functionId': name, 'phase': phase, 'at': at, 'registers': regs.copy(),
                 'arena': self.save(name + '-' + phase + '.obj2', arena)}
        if phase == 'entry':
            self.pending[name] = regs['ESP']
        else:
            if self.pending.pop(name) != regs['ESP']:
                raise RuntimeError('loader entry/exit stack mismatch')
            def u16(offset):
                return int.from_bytes(arena[offset:offset + 2], 'little')
            def u32(offset):
                return int.from_bytes(arena[offset:offset + 4], 'little')
            cells = (u16(0xCC90) + 1) * (u16(0xCC8E) + 1)
            if cells > 0x20000:
                raise RuntimeError('loader array exceeds bounded capture scope')
            event.update(maxWidth=u16(0xCC90), maxHeight=u16(0xCC8E), cells=cells)
            for field, offset in (('stmWords', 0xCB84), ('mapWords', 0x17934)):
                address = u32(offset)
                event[field] = {'address': address, **self.save(
                    name + '-' + field + '.bin', self.memory(address, cells * 2))}
            event['layers'] = []
            for index in range(arena[0x21BE]):
                layer = arena[0xBA94 + arena[0x21B9] * 15 + index]
                if arena[0x21C0 + layer] or arena[0xCCA1 + layer] not in (1, 2):
                    continue
                width = arena[0xCCA1 + layer]
                address = u32(0xCBA0 + layer * 4)
                event['layers'].append({'index': index, 'layer': layer,
                    'itemSize': width, 'address': address, **self.save(
                        f'{name}-layer-{layer:02}.bin', self.memory(address, cells * width))})
            for address in [p for p, pair in self.points.items() if pair[0] == name]:
                self.rsp.command(f'z0,{address:x},1')
                del self.points[address]
            self.done.add(name)
        self.record['loader_state'].append(event)

    def finish(self):
        if self.pending or self.read_pending or self.string_pending or self.country_pending or self.scenario_open_pending or len(self.record['scenario_open']) != 1 or self.header_pending or len(self.record['scenario_header']) != 2 or self.done != set(SPECS):
            self.record['problems'].append('requested loader/class state contracts did not complete')
