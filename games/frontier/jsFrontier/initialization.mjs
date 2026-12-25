// DOS function identities and supported branches are in analysis/functions/initialization.md.
export class UnimplementedFunction extends Error {
  constructor(address, detail) {
    super(`sub_${address.toString(16).padStart(8, '0').toUpperCase()}: ${detail}`);
    this.address = address;
  }
}

function view(memory) {
  return new DataView(memory.buffer, memory.byteOffset, memory.byteLength);
}

// These setters encode game-specific bindings as immediates in the player's
// executable. Decode their restricted straight-line forms from local code.
function constantStores(memory, entry, end = entry + 32, initialRegisters = {}) {
  const data = view(memory);
  let cursor = entry;
  const registers = new Uint32Array(8);
  for (const [index, value] of Object.entries(initialRegisters)) registers[index] = value;
  while (cursor < end) {
    const instruction = cursor;
    const opcode = memory[cursor++];
    if (opcode === 0xc3) return;
    if (opcode >= 0xb8 && opcode <= 0xbf) {
      registers[opcode - 0xb8] = data.getUint32(cursor, true);
      cursor += 4;
      continue;
    }
    if ((opcode === 0x31 || opcode === 0x33) && memory[cursor] === 0xc0) {
      registers[0] = 0;
      cursor += 1;
      continue;
    }
    if (![0xc6, 0xc7, 0x80, 0x89].includes(opcode)) {
      throw new UnimplementedFunction(entry, `registration opcode at ${instruction.toString(16)}`);
    }
    const modrm = memory[cursor++];
    const operation = (modrm >>> 3) & 7;
    const base = modrm & 7;
    const mode = modrm >>> 6;
    let address;
    if (mode === 0 && base === 5) {
      address = data.getUint32(cursor, true);
      cursor += 4;
    } else if (base !== 4 && mode < 3) {
      address = registers[base];
      if (mode === 1) address = (address + data.getInt8(cursor++)) >>> 0;
      if (mode === 2) {
        address = (address + data.getInt32(cursor, true)) >>> 0;
        cursor += 4;
      }
    } else {
      throw new UnimplementedFunction(entry, `registration addressing at ${instruction.toString(16)}`);
    }
    if (opcode === 0x89) {
      data.setUint32(address, registers[operation], true);
    } else if (opcode === 0xc7 && operation === 0) {
      data.setUint32(address, data.getUint32(cursor, true), true);
      cursor += 4;
    } else if (opcode === 0xc6 && operation === 0) {
      memory[address] = memory[cursor++];
    } else if (opcode === 0x80 && operation === 1) {
      memory[address] |= memory[cursor++];
    } else {
      throw new UnimplementedFunction(entry, `registration operation at ${instruction.toString(16)}`);
    }
  }
  if (end === entry + 32) {
    throw new UnimplementedFunction(entry, 'registration setter did not return');
  }
}

export function sub_004192F0(memory) {
  memory.fill(0, 0x63216c, 0x63216c + 512);
  const data = view(memory);
  for (let cursor = 0x419307; cursor < 0x419348; cursor += 5) {
    if (memory[cursor] !== 0xe8) {
      throw new UnimplementedFunction(0x4192f0, `expected setter call at ${cursor.toString(16)}`);
    }
    constantStores(memory, cursor + 5 + data.getInt32(cursor + 1, true));
  }
}

export function sub_0041D444(memory, index, enabled) {
  const data = view(memory);
  const selected = 0x4d4ae0 + Math.imul(index, 62);
  const group = data.getUint32(selected + 6, true);
  if (data.getUint32(selected, true) === (enabled >>> 0)) return;
  if (enabled !== 0) {
    for (let cursor = 0x4d4ae0, count = 0; count < 82; cursor += 62, count += 1) {
      if (data.getUint32(cursor + 6, true) === group) data.setUint32(cursor, 0, true);
    }
  }
  data.setUint32(selected, enabled, true);
}

export function sub_0043EC44(memory, argument) {
  if ((argument & 0xff) !== 1) return;
  const data = view(memory);
  memory[0x644f9e] = 0;
  data.setUint32(0x644fa4, data.getUint32(0x644ba4, true), true);
  data.setUint32(0x644fa8, data.getUint32(0x644ba8, true), true);
  data.setUint16(0x644fae, 0x2a, true);
  data.setUint16(0x644fac, 0x7fff, true);
  const scenario = argument >> 8;
  let code = 0x6f;
  if (scenario === 0) code = 0x6c;
  if (scenario === 2) code = 0x60;
  if (scenario === 3) code = 0x70;
  memory[0x644f9f] = code;
}

export function sub_0041C7C0(memory) {
  const data = view(memory);
  data.setUint32(0x649cbe, 0, true);
  data.setUint32(0x649cc2, 0, true);
}

export function sub_0041747C(memory, argument) {
  if ((argument & 0xff) !== 1) return;
  const data = view(memory);
  for (let record = 0; record < 5; record += 1) {
    const cursor = 0x60db18 + record * 56;
    data.setUint32(cursor, 0, true);
    data.setUint32(cursor - 8, 0, true);
    data.setUint32(cursor + 8, 0, true);
  }
  for (let record = 0; record < 700; record += 1) {
    data.setUint32(0x60dc14 + record * 68, 0xffffffff, true);
  }
  memory.fill(0, 0x60d7c0, 0x60d7c0 + 22);
  data.setUint32(0x60d7d8, 0, true);
}

export function sub_0041D264(memory, argument) {
  const data = view(memory);
  if ((argument & 0xff) === 1) {
    data.setUint32(0x644dd0, 0, true);
    let source = 0x4d4a68;
    let destination = 0x632ab8;
    while (data.getUint32(source, true) !== 0xffffffff) {
      data.setUint32(destination, data.getUint32(source, true), true);
      destination += 4;
      source += 4;
    }
    constantStores(memory, 0x41d29d, 0x41d321, { 6: 0x63539c });
    memory[0x644bb1] = 0xff;
    for (let index = 0x37; index <= 0x39; index += 1) {
      const address = 0x4d4adc + index * 62;
      if (!(memory[address] & 1)) {
        data.setUint32(address, data.getUint32(address, true) | 1, true);
      }
    }
  }
  for (let index = 0; index < 10; index += 1) memory[0x632b19 + index * 1038] = 0;
  data.setUint32(0x4d4a98, 0, true);
  data.setUint32(0x4d4a9c, 0, true);
  data.setUint32(0x4d4aa0, 0, true);
  data.setUint32(0x4d4aa4, 0, true);
  data.setUint32(0x4d4a64, 0xffffffff, true);
}

function copyString(memory, destination, source) {
  const data = view(memory);
  let end = source;
  while (memory[end] !== 0) end += 1;
  const length = end - source + 1;
  let offset = 0;
  for (; offset + 4 <= length; offset += 4) {
    data.setUint32(destination + offset, data.getUint32(source + offset, true), true);
  }
  for (; offset < length; offset += 1) {
    memory[destination + offset] = memory[source + offset];
  }
}

export function sub_0041AEF8(memory, source) {
  copyString(memory, 0x644d60, source);
  copyString(memory, 0x644d76, 0x644d60);
  for (let cursor = 0x644d76; ; cursor += 1) {
    const value = memory[cursor];
    if (value !== 0xff && (memory[0x60bb99 + value] & 8)) {
      memory[cursor] = value - 0x20;
    }
    if (memory[cursor] === 0) return;
  }
}

export function sub_0047777C(memory, requested) {
  requested >>>= 0;
  const data = view(memory);
  const needed = requested < 8 ? 16 : ((((requested + 3) >>> 0) & 0xfffffffc) + 8) >>> 0;
  if ((needed | 0) < 16 || requested === 0) return 0;
  let block = data.getUint32(0x6dd140, true);
  while (true) {
    const available = data.getUint32(block - 4, true);
    if (needed <= available) {
      const previous = data.getUint32(block, true);
      const next = data.getUint32(block + 4, true);
      const remaining = available - needed;
      if (remaining < 16) {
        data.setUint32(previous + 4, next, true);
        data.setUint32(next, previous, true);
        if (block === data.getUint32(0x6dd140, true)) {
          data.setUint32(0x6dd140, next, true);
        }
        data.setUint32(block + available - 8, available | 1, true);
        data.setUint32(block - 4, available | 1, true);
      } else {
        const remainder = block + needed;
        data.setUint32(previous + 4, remainder, true);
        data.setUint32(0x6dd140, remainder, true);
        data.setUint32(next, remainder, true);
        data.setUint32(remainder + 4, next, true);
        data.setUint32(remainder, previous, true);
        data.setUint32(remainder - 8, needed | 1, true);
        data.setUint32(block - 4, needed | 1, true);
        data.setUint32(remainder + remaining - 8, remaining, true);
        data.setUint32(remainder - 4, remaining, true);
      }
      return block;
    }
    block = data.getUint32(block + 4, true);
    if (block === data.getUint32(0x6dd140, true)) {
      throw new UnimplementedFunction(0x477508, 'heap extension requested by allocator');
    }
  }
}

export function sub_00413DC4(memory, first, second) {
  const data = view(memory);
  for (const offset of [0, 4, 8, 16, 20, 12]) {
    const left = data.getUint32(first + offset, true);
    const right = data.getUint32(second + offset, true);
    if (left !== right) return (left - right) | 0;
  }
  return 0;
}

export function sub_00413E60(memory, args) {
  const data = view(memory);
  const node = sub_0047777C(memory, 32);
  data.setUint32(node, 0, true);
  data.setUint32(node + 4, 0, true);
  for (let index = 0; index < 6; index += 1) {
    data.setUint32(node + 8 + index * 4, args[index], true);
  }
  let link = 0x60d7bc;
  while (data.getUint32(link, true) !== 0) {
    const entry = data.getUint32(link, true);
    link = sub_00413DC4(memory, node + 8, entry + 8) < 0 ? entry : entry + 4;
  }
  data.setUint32(link, node, true);
}

export function sub_00420F6C(memory, argument, call) {
  const phase = argument & 0xff;
  const data = view(memory);
  if (phase < 2) {
    data.setUint32(0x64947e, 0, true);
    memory[0x6321d2] = 0;
    memory[0x6321d3] = 0;
    data.setUint32(0x649598, 0, true);
    data.setUint32(0x4d8e70, 1, true);
  } else if (phase === 2) {
    call(0x413e60, [1, 0, 2, 0x42100c, 0, 0]);
  }
}

export function sub_0041E414(memory, argument, call) {
  const phase = argument & 0xff;
  const data = view(memory);
  if (phase < 2) {
    data.setUint32(0x6495bc, 0, true);
    data.setUint32(0x649bd0, 0, true);
    data.setUint32(0x649bd4, 0, true);
    memory[0x6495dd] = 0;
    data.setUint32(0x649a94, 0, true);
    data.setUint32(0x649c78, 0, true);
    for (let record = 0; record < 6; record += 1) {
      data.setUint32(0x649c84 + record * 4, 0, true);
    }
  } else if (phase === 2) {
    for (const event of [0x0b, 0x12, 0x13]) {
      call(0x413e60, [event, 0, data.getUint32(0x644c64, true), 0x41e3f4, 0, 1]);
    }
  }
}

export function callInitializer(memory, address, args) {
  const data = view(memory);
  const call = (target, inputs) => callInitializer(memory, target, inputs);
  switch (address) {
    case 0x4192f0: return sub_004192F0(memory);
    case 0x41d444: return sub_0041D444(memory, ...args);
    case 0x43ec44: return sub_0043EC44(memory, ...args);
    case 0x41c7c0: return sub_0041C7C0(memory);
    case 0x41d264: return sub_0041D264(memory, args[0]);
    case 0x41aef8: return sub_0041AEF8(memory, args[0]);
    case 0x413e60: return sub_00413E60(memory, args);
    case 0x420f6c: return sub_00420F6C(memory, args[0], call);
    case 0x41e414: return sub_0041E414(memory, args[0], call);
    case 0x4395ac:
      if (data.getUint32(0x4ec6f4, true) !== 0) {
        call(0x43798c, []);
        data.setUint32(0x4ec6f4, 0, true);
      }
      return;
    case 0x43e5d8:
      if (args[0] !== 0) return;
      throw new UnimplementedFunction(address, 'zero-argument setup');
    case 0x42d52d:
      if ((args[0] & 0xff) !== 3) return;
      memory[0x648b5a] &= 0xfe;
      return call(0x42d548, []);
    case 0x433fbb:
      if ((args[0] & 0xff) !== 1) return;
      throw new UnimplementedFunction(address, 'scenario data and coordinate setup');
    case 0x4405e4:
      if ((args[0] & 0xff) !== 1 && (args[0] & 0xff) !== 2) return;
      throw new UnimplementedFunction(address, 'world and object setup');
    case 0x42b4cc:
      if ((args[0] & 0xff) !== 1) return;
      throw new UnimplementedFunction(address, 'object-list initialization');
    case 0x41747c: return sub_0041747C(memory, args[0]);
    case 0x41b74c:
      data.setUint32(0x4d2a68, 0, true);
      memory[0x648b54] = 0;
      if ((args[0] & 0xff) === 0) {
        data.setUint32(0x6323e0, 0, true);
        call(data.getUint32(0x4d3054, true), []);
      }
      sub_0041D444(memory, 0x27, 1);
      if ((args[0] & 0xff) === 4) {
        copyString(memory, 0x64a0f6, 0x4d3029);
        sub_0041AEF8(memory, 0x4d3029);
        const scenario = args[0] >> 8;
        if (scenario === 5) call(data.getUint32(0x4d305c, true), []);
        if (scenario === 6) call(data.getUint32(0x4d3058, true), []);
      }
      return;
    case 0x414444:
      if ((args[0] & 0xff) === 1) {
        for (let index = 0; index < 150; index += 1) {
          const address = 0x60c2a4 + index * 36;
          if (data.getInt32(address, true) > 0) {
            call(0x477640, [data.getUint32(address + 32, true)]);
            data.setUint32(address, 0, true);
          }
        }
        call(0x41411c, [data.getUint32(0x60d7bc, true)]);
        data.setUint32(0x60d7bc, 0, true);
      }
      if ((args[0] & 0xff) === 4) {
        throw new UnimplementedFunction(address, 'event processing');
      }
      return;
    case 0x41411c:
      if (args[0] === 0) return;
      call(0x41411c, [data.getUint32(args[0], true)]);
      call(0x41411c, [data.getUint32(args[0] + 4, true)]);
      return call(0x477640, [args[0]]);
    default:
      throw new UnimplementedFunction(address, 'required initializer dependency');
  }
}

export function sub_0041934C(memory, slot, event, argument) {
  const data = view(memory);
  const table = data.getUint32(0x4d28d4 + slot * 4, true);
  const target = data.getUint32(table + event * 4, true);
  if (target !== 0) callInitializer(memory, target, [argument]);
  return target;
}

export function sub_004193F0_setup(memory, scenario) {
  sub_004192F0(memory);
  const data = view(memory);
  if ((scenario | 0) < 5) {
    data.setUint32(0x644bc8, 0x12345678, true);
    data.setUint32(0x644bcc, 0x456789ab, true);
  }
  data.setUint32(0x632160, 0, true);
  data.setUint32(0x644ba4, 0x80000000, true);
  data.setUint32(0x644ba8, 0x121cf7, true);
  data.setUint32(0x644c1e, 0xffffffff, true);
  data.setUint32(0x644bac, 0, true);
}

export function sub_004193F0(memory, scenario) {
  sub_004193F0_setup(memory, scenario);
  for (let phase = 1; phase < 5; phase += 1) {
    for (let slot = 0; slot < 21; slot += 1) {
      const argument = ((scenario << 8) + phase) >>> 0;
      sub_0041934C(memory, slot, 0, argument);
    }
  }
}
