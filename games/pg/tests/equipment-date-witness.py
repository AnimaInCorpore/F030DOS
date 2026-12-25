#!/usr/bin/env python3
"""Check the recovered byte-width date logic against isolated DOS observations."""
import json
from pathlib import Path

f = json.loads((Path(__file__).parent / 'fixtures/dos-equipment-date.json').read_text())
signed = lambda n: n if n < 128 else n - 256
for number, case in enumerate(f['cases']):
    day, month, year = bytes.fromhex(case['dateHex'])
    before, observed = bytes.fromhex(case['rowBefore']), bytes.fromhex(case['rowAfter'])
    while signed(day) > 30:
        day = (day - 30) & 255
        month = (month + 1) & 255
    while signed(month) > 12:
        month = (month - 12) & 255
        year = (year + 1) & 255
    current = (signed(year) * 12 + signed(month)) & 0xffff
    start = (before[47] * 12 + before[46]) & 0xffff
    value = 0 if current < start else (2 if signed(year) > before[48] else 1)
    expected = bytearray(before)
    expected[40] = value
    result = int(value == 1 and before[40] == 0)
    assert bytes(expected) == observed, number
    after = case['registersAfter']
    assert after['EAX'] & 255 == result, number
    assert all(case['registersBefore'][r] == after[r] for r in ('EBX','ECX','EDX','ESI','EDI','EBP')), number
print(f'{len(f["cases"])} controlled DOS date cases match the recovered rule')
