// N/A - binary resource and allocator boundaries are measured fixture adapters.
import { readFileSync } from 'node:fs';
import { checkTableInit } from '../web/reference/check-table-init.mjs';
const fixture=JSON.parse(readFileSync(new URL('./fixtures/dos-table-init.json',import.meta.url)));
console.log(`PASS ${checkTableInit(fixture)} DOS boot table producer contracts`);
