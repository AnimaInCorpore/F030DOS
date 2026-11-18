// N/A - shared browser/Node comparisons against original DOS.
import { readFileSync } from 'node:fs';
import { checkUnitProducers } from '../web/reference/check-unit-producers.mjs';
for(const name of ['dos-unit-names.json','dos-unit-finalizers.json','dos-unit-producer-chain.json']) {
  const fixture=JSON.parse(readFileSync(new URL(`./fixtures/${name}`,import.meta.url)));
  console.log(`PASS ${checkUnitProducers(fixture)} DOS cases: ${name}`);
}
