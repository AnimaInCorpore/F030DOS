// N/A - browser-compatible checks against original DOS captures.
import { readFileSync } from 'node:fs';
import { checkLayers } from '../web/reference/check-layers.mjs';
const fixture = JSON.parse(readFileSync(new URL('./fixtures/dos-layer-dispatch.json', import.meta.url)));
console.log(`PASS ${checkLayers(fixture)} DOS layer dispatcher/indirect cases, full arenas and EAX/EDX/EBX`);
