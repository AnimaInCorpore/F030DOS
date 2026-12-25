"""Build private callback contracts from a complete scenario 1 oracle trace."""

import argparse
import hashlib
import json
from pathlib import Path
import struct
import zlib

from capture_first_cockpit import SEGMENT_BASE, ROOT


GLOBALS = 0x480000
GLOBALS_END = 0x6DE000
ROW = struct.Struct("<IIIIQ")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--capture", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path, help="new directory under work/oracle")
    args = parser.parse_args()
    output = args.out.resolve()
    if not output.is_relative_to((ROOT / "work/oracle").resolve()):
        parser.error("--out must be under work/oracle")
    capture = args.capture.resolve()
    comparison = json.loads((capture / "comparison.json").read_text())
    if comparison != {"status": "PASS", "compared": 11, "first": None}:
        parser.error("a passing complete scenario 1 capture is required")
    original = (capture / "initial-globals.bin").read_bytes()
    if len(original) != GLOBALS_END - GLOBALS:
        parser.error("unexpected initial globals extent")
    heap = (capture / "initial-low-heap.bin").read_bytes()
    if len(heap) != 0xD000:
        parser.error("unexpected conventional-memory heap extent")
    arenas = [{"offset": 0x50000, "length": len(heap)},
              {"offset": GLOBALS, "length": len(original)}]
    code = (capture / "initial-code.bin").read_bytes()
    if len(code) != 0x6A000:
        parser.error("unexpected code window")
    trace = (capture / "init-memory.bin").read_bytes()
    output.mkdir(parents=True, exist_ok=False)
    (output / "initial-code.bin").write_bytes(code)
    memory = bytearray(heap + original)
    cases = []
    dispatches = []
    current = None
    reset = None
    selection = {}
    prefix = None
    entered = False

    def save_case(function_id, argument, before, after, label):
        name = f"{len(cases):03}-{label}"
        (output / f"{name}.input.z").write_bytes(zlib.compress(before))
        (output / f"{name}.output.z").write_bytes(zlib.compress(after))
        cases.append({"functionId": function_id, "argument": argument,
                      "input": f"{name}.input.z", "output": f"{name}.output.z"})

    def apply_store(address, flags, value):
        if not flags & 0x100:
            return
        packed_offset = 0
        for arena in arenas:
            if arena["offset"] <= address - SEGMENT_BASE < arena["offset"] + arena["length"]:
                break
            packed_offset += arena["length"]
        else:
            return
        width = flags & 0xFF
        offset = address - SEGMENT_BASE - arena["offset"]
        if width not in (1, 2, 4, 8) or offset + width > arena["length"]:
            raise RuntimeError("unsupported or out-of-range trace store")
        memory[packed_offset + offset:packed_offset + offset + width] = value.to_bytes(8, "little")[:width]

    for phase, pc, address, flags, value in ROW.iter_unpack(trace):
        pc -= SEGMENT_BASE
        if phase != 1:
            continue
        if flags == 0:
            if pc == 0x4193F0:
                if entered:
                    raise RuntimeError("repeated initializer entry")
                entered = True
                (output / "initial-state.bin").write_bytes(memory)
            continue
        if not entered:
            apply_store(address, flags, value)
            continue
        if pc == 0x4193F9 and flags & 0x100:
            reset = bytes(memory)
        if pc == 0x419349 and reset is not None:
            save_case(0x4192F0, 1, reset, bytes(memory), "registry")
            reset = None
        if pc == 0x41934F:
            selection = {"slot": value}
        elif pc == 0x419359:
            selection["event"] = value
        elif pc == 0x41935C:
            selection["target"] = value
            if value == 0:
                dispatches.append(dict(selection))
        elif pc == 0x419363:
            selection["argument"] = value
            dispatches.append(dict(selection))
        if pc == 0x419367 and flags & 0x100:
            current = (dict(selection), bytes(memory))
            if selection["slot"] == 2 and selection["argument"] == 0x101:
                prefix = bytes(memory)
        if pc == 0x419369 and current is not None:
            selected, before = current
            save_case(selected["target"], selected["argument"], before, bytes(memory),
                      f'{selected["target"]:x}-{selected["argument"]:x}')
            current = None
        apply_store(address, flags, value)
    if not entered or current is not None or reset is not None or prefix is None:
        raise RuntimeError("incomplete initializer trace")
    if len(cases) != 61 or len(dispatches) != 84:
        raise RuntimeError("expected one registry reset and 60 callbacks across 84 dispatches")
    (output / "prefix-before-433fbb.bin").write_bytes(prefix)
    fixture = json.loads((capture / "fixture.json").read_text())
    manifest = {
        "identity": fixture["identity"], "arenas": arenas,
        "entryPhase": "first initializer instruction after pending IRQ delivery",
        "codeOffset": 0x410000, "cases": cases, "dispatches": dispatches,
        "traceSha256": hashlib.sha256(trace).hexdigest(),
    }
    (output / "initializer-contracts.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(json.dumps({"cases": len(cases), "dispatches": len(dispatches), "output": str(output)}))


if __name__ == "__main__":
    main()
