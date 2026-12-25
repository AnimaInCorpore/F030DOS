"""Collect isolated DOS update-clock cases with callback channels disabled."""

import argparse
import json
from pathlib import Path
import struct
import sys

import capture_first_cockpit as oracle


class Complete(Exception):
    pass


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", required=True, type=Path, help="new directory under work/oracle")
    parser.add_argument("--function", choices=("clock", "objects"), default="clock")
    args = parser.parse_args()
    output = args.out.resolve()
    root = oracle.ROOT
    if not output.is_relative_to((root / "work/oracle").resolve()):
        parser.error("--out must be under work/oracle")
    run_to = oracle.run_to
    cases = []
    arenas = ((0x50000, 0xD000), (0x480000, 0x25E000))
    entry = 0x419608 if args.function == "clock" else 0x4194B0
    scope = ("clock arithmetic, callbacks disabled" if args.function == "clock"
             else "object timers with an empty dispatch handler")

    def write(rsp, offset, data):
        for start in range(0, len(data), 1024):
            part = data[start:start + 1024]
            address = oracle.SEGMENT_BASE + offset + start
            if rsp.cmd(f"M{address:x},{len(part):x}:{part.hex()}") != "OK":
                raise RuntimeError(f"diagnostic memory write failed at {offset + start:#x}")

    def snapshot(qmp, name):
        files = []
        for offset, size in arenas:
            file = output / f"{name}-{offset:x}.bin"
            oracle.hmp(qmp, f'memsave {oracle.SEGMENT_BASE + offset:#x} {size:#x} "{file.as_posix()}"')
            if file.stat().st_size != size:
                raise RuntimeError("short update snapshot")
            files.append(file.name)
        return files

    def observe(qmp, rsp, offset, *rest):
        if offset != oracle.COCKPIT_PRESENTED:
            return run_to(qmp, rsp, offset, *rest)
        registers = run_to(qmp, rsp, entry)
        stack = oracle.register(registers, "ESP")
        context = oracle.read_dword(rsp, stack + 4)
        return_pc = oracle.read_dword(rsp, stack)
        packet = bytearray.fromhex(rsp.cmd("g"))
        if struct.unpack_from("<I", packet, 8 * 4)[0] != entry:
            raise RuntimeError("unexpected i386 register packet layout")
        flags = struct.unpack_from("<I", packet, 9 * 4)[0] & ~0x200
        struct.pack_into("<I", packet, 9 * 4, flags)
        if args.function == "clock":
            configurations = [
                {"low": low, "accumulator": accumulator} for low, accumulator in (
                    (0, 0), (0xC22D, 0), (0xC22E, 0), (0x18461, 0),
                    (0, 0xFFFFFFFF), (0x80000BA6, 0), (0xFFFFFFFF, 0))]
        else:
            configurations = [
                {"active": active, "timer": timer, "period": period}
                for active, timer, period in (
                    (False, 0, 7), (True, 1, 7), (True, 0, 7),
                    (True, 255, 0), (True, 0, 0))]
        for index, configuration in enumerate(configurations):
            if rsp.cmd("G" + packet.hex()) != "OK":
                raise RuntimeError("could not restore isolated update entry")
            write(rsp, context + 1, bytes(114))
            if args.function == "clock":
                bindings = bytearray(oracle.read_guest(rsp, 0x63216C, 512))
                for slot in range(21):
                    bindings[slot * 8 + 5] &= 0xFE
                    bindings[slot * 8 + 6] = 0
                write(rsp, 0x63216C, bindings)
                write(rsp, 0x644BA4, struct.pack("<I", configuration["low"]))
                write(rsp, 0x644BAC, struct.pack("<I", configuration["accumulator"]))
                write(rsp, 0x644C18, b"\xff")
                write(rsp, 0x648B5A, b"\xff")
            else:
                object_address = context + 0x74 + 114 * 338
                write(rsp, context + 114, bytes([int(configuration["active"])]))
                write(rsp, object_address + 0x87, b"\x00")
                write(rsp, object_address + 0x8A,
                      bytes([configuration["period"], configuration["timer"]]))
                table = oracle.read_dword(rsp, 0x4D28D4)
                if oracle.read_dword(rsp, table + 5 * 4) != 0:
                    raise RuntimeError("object-timer diagnostic requires an empty slot-0 handler")
            inputs = snapshot(qmp, f"{index}-input")
            run_to(qmp, rsp, return_pc)
            outputs = snapshot(qmp, f"{index}-output")
            cases.append({**configuration, "context": context,
                          "input": inputs, "output": outputs,
                          "timeLow": oracle.read_dword(rsp, stack + 8),
                          "timeHigh": oracle.read_dword(rsp, stack + 12)})
        raise Complete()

    oracle.run_to = observe
    sys.argv = [sys.argv[0], "--out", str(output),
                "--reference", str(root / "fixtures/cockpit-v1.json")]
    try:
        oracle.main()
    except Complete:
        pass
    finally:
        oracle.run_to = run_to
    if len(cases) != (7 if args.function == "clock" else 5):
        raise RuntimeError("isolated update experiment did not complete")
    fixture = {
        "identity": json.loads((root / "fixtures/cockpit-v1.json").read_text())["identity"],
        "functionId": f"sub_{entry:08X}",
        "scope": scope + ", IRQ delivery suspended during each call",
        "arenas": [{"offset": offset, "length": size} for offset, size in arenas],
        "cases": cases,
    }
    oracle.save_json(output / "update-contracts.json", fixture)
    print(json.dumps({"cases": len(cases), "output": str(output)}))


if __name__ == "__main__":
    main()
