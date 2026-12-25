"""Capture the scenario 1 initializer's private code, heap, and memory-access trace."""

import argparse
from pathlib import Path
import sys

import capture_first_cockpit as oracle


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True, help="new directory under work/oracle")
    parser.add_argument("--plugin", type=Path, required=True, help="compiled trace_initializer.c plugin")
    args = parser.parse_args()
    output = args.out.resolve()
    if not output.is_relative_to((oracle.ROOT / "work/oracle").resolve()):
        parser.error("--out must be under work/oracle")
    plugin = args.plugin.resolve()
    if not plugin.is_file() or "," in str(plugin) or "," in str(output):
        parser.error("provide a plugin file and paths without commas")
    run_to = oracle.run_to

    def observe(qmp, rsp, offset, *rest):
        if offset == oracle.START_RETURN:
            call = oracle.read_guest(rsp, oracle.START_ARGUMENT, 5)
            if call[0] != 0xE8:
                raise RuntimeError("scenario call is not a near CALL rel32")
            target = oracle.START_RETURN + int.from_bytes(call[1:], "little", signed=True)
            if target != 0x4193F0:
                raise RuntimeError("scenario initializer entry differs from the traced build")
            registers = run_to(qmp, rsp, target)
            (output / "initializer-entry.regs.txt").write_text(registers)
            for start, end, name in (
                    (0x50000, 0x5D000, "initial-low-heap.bin"),
                    (0x480000, 0x6DE000, "initial-globals.bin"),
                    (0x410000, 0x47A000, "initial-code.bin")):
                destination = (output / name).as_posix()
                oracle.hmp(qmp, f'memsave {oracle.SEGMENT_BASE + start:#x} {end-start:#x} "{destination}"')
        return run_to(qmp, rsp, offset, *rest)

    oracle.run_to = observe
    sys.argv = [sys.argv[0], "--out", str(output), "--trace-plugin", str(plugin),
                "--reference", str(oracle.ROOT / "fixtures/cockpit-v1.json")]
    try:
        oracle.main()
    finally:
        oracle.run_to = run_to


if __name__ == "__main__":
    main()
