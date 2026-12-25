"""Collect private inputs and outputs for Frontier's independent startup routines."""

import argparse
import json
from pathlib import Path
import struct
import sys

import capture_first_cockpit as oracle


SPANS = ((0x5013C4, 0x208), (0x6559A8, 12), (0x655680, 1))
ROOT = Path(__file__).resolve().parents[1]


def spans(rsp):
    return [{"offset": offset, "hex": oracle.read_guest(rsp, offset, size).hex()}
            for offset, size in SPANS]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", required=True, type=Path, help="new private capture directory")
    parser.add_argument("--memory-trace", required=True, type=Path,
                        help="accepted scenario1-memory capture for random-state witnesses")
    args = parser.parse_args()
    output = args.out.resolve()
    private = (ROOT / "work/oracle").resolve()
    if not output.is_relative_to(private):
        parser.error("--out must be under work/oracle")

    cases = []
    initial = {}
    run_to = oracle.run_to

    def observe(qmp, rsp, offset, *rest):
        before = port61 = None
        if offset == oracle.KEY_LATCHED:
            run_to(qmp, rsp, 0x44FB78)
            before = spans(rsp)
            registers = run_to(qmp, rsp, 0x44FB86)
            scan = oracle.register(registers, "EBX")
            port61 = oracle.inb(qmp, 0x61)
        registers = run_to(qmp, rsp, offset, *rest)
        if before is not None:
            cases.append({
                "functionId": "sub_0044FB78", "phase": "before_pic_ack",
                "scan": scan, "port61": port61,
                "input": before, "output": spans(rsp),
            })
        if offset == oracle.TICK_INCREMENT:
            initial["tick"] = oracle.read_dword(rsp, oracle.TICK)
        if offset == oracle.INTRO_PRESENTED:
            initial["scenario_table"] = {
                "offset": 0x4EEBF8 + 0x31 * 4,
                "hex": oracle.read_guest(rsp, 0x4EEBF8 + 0x31 * 4, 20).hex(),
            }
        return registers

    oracle.run_to = observe
    sys.argv = [sys.argv[0], "--out", str(output), "--reference", str(ROOT / "fixtures/cockpit-v1.json")]
    try:
        oracle.main()
    finally:
        oracle.run_to = run_to

    random_cases = []
    active = None
    for phase, pc, address, flags, value in struct.iter_unpack(
            "<IIIIQ", (args.memory_trace / "init-memory.bin").read_bytes()):
        if pc == oracle.SEGMENT_BASE + 0x4539F4 and flags == 4:
            if active is not None:
                raise RuntimeError("overlapping random function witnesses")
            active = {"first": value}
        elif active is not None:
            if pc == oracle.SEGMENT_BASE + 0x4539FA and flags == 4:
                active["second"] = value
            elif pc == oracle.SEGMENT_BASE + 0x453A22 and flags == 0x104:
                active["edx"] = value
            elif pc == oracle.SEGMENT_BASE + 0x453A28 and flags == 4:
                active["eax"] = value
                random_cases.append(active)
                active = None
    if active is not None or not random_cases:
        raise RuntimeError("incomplete random-state witness trace")
    baseline = json.loads((args.memory_trace / "comparison.json").read_text())
    if baseline != {"status": "PASS", "compared": 11, "first": None}:
        raise RuntimeError("random witnesses need a passing baseline")
    fixture = json.loads((output / "fixture.json").read_text())
    result = {"identity": fixture["identity"], "initial": initial,
              "keyboard": cases, "random": random_cases,
              "random_trace_sha256": oracle.digest((args.memory_trace / "init-memory.bin").read_bytes())}
    oracle.save_json(output / "startup-contracts.json", result)
    oracle.save_json(output / "startup-inputs.json", {
        "identity": fixture["identity"], "tick": initial["tick"],
        "scenario_table": initial["scenario_table"],
        "keyboard": cases[0]["input"], "port61": cases[0]["port61"],
    })
    print(json.dumps({"keyboard": len(cases), "random": len(random_cases),
                      "contracts": str(output / "startup-contracts.json")}))


if __name__ == "__main__":
    main()
