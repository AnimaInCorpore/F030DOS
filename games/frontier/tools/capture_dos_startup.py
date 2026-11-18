"""Capture the First Encounters startup route with QEMU and F030Method's QMP helper."""

import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import time


ROOT = Path(__file__).resolve().parents[1]
ORACLE = ROOT / "work" / "oracle"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--method", type=Path, default=ROOT.parents[1] / "method")
    parser.add_argument("--out", type=Path, required=True, help="new capture directory")
    parser.add_argument("--key", action="append", default=[], metavar="SECONDS:QEMU_KEY")
    parser.add_argument("--shot", action="append", default=[], metavar="SECONDS:LABEL")
    parser.add_argument("--trace-range", help="QEMU -dfilter address range for execution logging")
    parser.add_argument("--pit-mode3", type=float, metavar="SECONDS",
                        help="reprogram QEMU PIT channel 0 with the canonical mode-3 encoding")
    args = parser.parse_args()
    events = []
    for kind, specs in (("key", args.key), ("shot", args.shot)):
        for spec in specs:
            when, separator, value = spec.partition(":")
            if not separator or not value or not value.replace("-", "").replace("_", "").isalnum():
                parser.error(f"invalid {kind} event: {spec}")
            try:
                seconds = float(when)
            except ValueError:
                parser.error(f"invalid event time: {when}")
            if not 0 <= seconds <= 120:
                parser.error("event times must be between 0 and 120 seconds")
            events.append((seconds, kind, value))
    if not args.shot or len({spec.partition(":")[2] for spec in args.shot}) != len(args.shot):
        parser.error("provide at least one uniquely labeled --shot")
    if args.pit_mode3 is not None:
        if not 0 <= args.pit_mode3 <= 120:
            parser.error("PIT event time must be between 0 and 120 seconds")
        events.append((args.pit_mode3, "pit", "mode3"))

    sys.path.insert(0, str(args.method.resolve() / "dos"))
    import run_qemu

    hdd = ORACLE / "frontier.hdd"
    cyls, heads, secs, _ = run_qemu.geometry(str(hdd))
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    port = run_qemu.free_port()
    command = [
        run_qemu.QEMU, "-accel", "tcg", "-M", "pc", "-cpu", "486", "-m", "16",
        "-drive", f"file={hdd.as_posix()},format=raw,if=none,id=hd0",
        "-device", f"ide-hd,drive=hd0,cyls={cyls},heads={heads},secs={secs}",
        "-boot", "c", "-display", "none", "-vga", "std", "-nic", "none", "-snapshot",
        "-no-reboot", "-qmp", f"tcp:127.0.0.1:{port},server=on,wait=off",
    ]
    if args.trace_range:
        command += ["-d", "in_asm,exec,nochain", "-dfilter", args.trace_range, "-D", str(out / "exec.log")]
    with hdd.open("rb") as disk:
        disk_hash = hashlib.file_digest(disk, "sha256").hexdigest()
    identity = {"command": command, "disk_sha256": disk_hash}
    (out / "run.json").write_text(json.dumps(identity, indent=2) + "\n", encoding="utf-8")

    with (out / "qemu.log").open("wb") as log, (out / "events.jsonl").open("w", encoding="utf-8", buffering=1) as journal:
        child = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT)
        qmp = None
        try:
            qmp = run_qemu.Qmp(port)
            start = time.monotonic()
            for seconds, kind, value in sorted(events):
                time.sleep(max(0, start + seconds - time.monotonic()))
                if child.poll() is not None or qmp.dead:
                    raise RuntimeError("QEMU exited before the capture finished")
                event = {"scheduled_seconds": seconds, "elapsed_seconds": round(time.monotonic() - start, 3),
                         "kind": kind, "value": value}
                print(json.dumps(event), flush=True)
                journal.write(json.dumps(event) + "\n")
                if kind == "key":
                    if result := qmp.hmp(f"sendkey {value}"):
                        raise RuntimeError(result)
                    continue
                qmp.hmp("stop")
                try:
                    if kind == "pit":
                        # FFE programs channel 0 with mode bits 111, an 8254
                        # alias for mode 3. Preserve its programmed divisor.
                        for operation in ("o /b 0x43 0x36", "o /b 0x40 0x0b", "o /b 0x40 0x17"):
                            if result := qmp.hmp(operation):
                                raise RuntimeError(result)
                        continue
                    (out / f"{value}.regs.txt").write_text(qmp.hmp("info registers"), encoding="utf-8")
                    (out / f"{value}.mem.txt").write_text(qmp.hmp("info mem"), encoding="utf-8")
                    (out / f"{value}.irq.txt").write_text(qmp.hmp("info irq"), encoding="utf-8")
                    shot = out / f"{value}.ppm"
                    aperture = out / f"{value}.vga.bin"
                    for operation, path in (("screendump", shot), ("pmemsave 0xa0000 0x10000", aperture)):
                        if result := qmp.hmp(f'{operation} "{path.as_posix()}"'):
                            raise RuntimeError(result)
                        if not path.is_file() or not path.stat().st_size:
                            raise RuntimeError(f"missing capture {path}")
                finally:
                    qmp.hmp("cont")
        finally:
            if qmp is not None:
                qmp.hmp("quit")
                qmp.close()
            try:
                child.wait(timeout=10)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()
                raise


if __name__ == "__main__":
    main()
