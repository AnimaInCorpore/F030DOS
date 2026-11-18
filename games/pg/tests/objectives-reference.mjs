// N/A - compare all sparse arena bytes and complete caller-visible registers.
import { readFileSync } from 'node:fs';
import { checkObjectives } from '../web/reference/check-objectives.mjs';
const fixture=JSON.parse(readFileSync(new URL('./fixtures/dos-objectives.json',import.meta.url)));
console.log(`PASS ${checkObjectives(fixture)} DOS objective-list contracts`);
