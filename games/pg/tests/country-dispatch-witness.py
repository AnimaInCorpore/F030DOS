#!/usr/bin/env python3
"""Check the static availability rule against the captured Poland DOS rows."""
import json
from pathlib import Path

fixture = json.loads((Path(__file__).parent / 'fixtures/dos-country-dispatch.json').read_text())
count = 0
for case in fixture['cases']:
    day, month, year = bytes.fromhex(case['dateBytes'])
    assert 0 <= day <= 30 and 0 <= month <= 12 and year < 128
    current_month = (year * 12 + month) & 0xffff
    for row in case['rows']:
        before, after = bytes.fromhex(row['before']), bytes.fromhex(row['after'])
        start_month = (before[47] * 12 + before[46]) & 0xffff
        value = 0 if current_month < start_month else (2 if year > before[48] else 1)
        expected = bytearray(before)
        expected[40] = value
        assert bytes(expected) == after, (case['side'], row['index'])
        count += 1
print(f'{count} DOS equipment row observations match the scoped availability rule')
