// Independent startup prefix. The full initializer and frame producer remain open.
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { isDeepStrictEqual } from 'node:util';
import { numberedStart, sub_0044FB78_to_0044FC79, sub_0044FFAC_increment } from './startup.mjs';

export function sourceMemory(spans) {
  const memory = new Uint8Array(0x700000);
  for (const span of spans) {
    memory.set(Buffer.from(span.hex, 'hex'), span.offset);
  }
  return memory;
}

export function startupPrefix(source, inputs) {
  const memory = sourceMemory([...source.keyboard, source.scenario_table]);
  const view = new DataView(memory.buffer);
  view.setUint32(0x5015dc, source.tick, true);
  const checkpoints = [{
    key: 'irq0_increment', state: { observed: sub_0044FFAC_increment(memory) },
  }];

  for (const [index, action] of ['press', 'release'].entries()) {
    const event = inputs[index];
    if (event?.phase !== 'intro' || event.key !== '1' || event.action !== action) {
      throw new Error('scenario 1 requires a press and release of 1 at the intro boundary');
    }
    // PC Set 1 scan for the physical 1 key. The DOS translation table supplies
    // the resulting action, including the shift-state behavior.
    const scan = action === 'press' ? 0x02 : 0x82;
    const { writes, ...observed } = sub_0044FB78_to_0044FC79(memory, scan, source.port61);
    checkpoints.push({ key: index === 0 ? 'start_make' : 'start_break', state: { observed } });
  }
  const scenario = numberedStart(memory, memory[0x655680], -1);
  checkpoints.push({ key: 'scenario_argument', state: { observed: scenario } });
  return checkpoints;
}

export function replay({ inputs, identity, outputDirectory, sourceInputs }) {
  const source = JSON.parse(readFileSync(sourceInputs, 'utf8'));
  if (!isDeepStrictEqual(source.identity, identity)) {
    throw new Error('startup inputs have a different source build or oracle profile');
  }
  const checkpoints = startupPrefix(source, inputs);
  writeFileSync(join(outputDirectory, 'unsupported.json'), JSON.stringify({
    status: 'INCOMPLETE',
    nextCheckpoint: 'first_cockpit',
    functionId: 'sub_004193F0',
    dependencies: ['scenario callbacks', 'first update', 'indexed renderer', 'palette producer'],
    startBoundary: 'captured IRQ increment and pre-input state',
    produced: checkpoints.length,
  }, null, 2) + '\n', { flag: 'wx' });
  return checkpoints;
}
