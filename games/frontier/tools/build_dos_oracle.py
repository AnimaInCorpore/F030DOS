"""Build a DOS 6.22 oracle disk from extracted First Encounters shareware."""

import argparse
import hashlib
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[1]
DOS_PAYLOAD_SHA256 = "86f2d54feac4701c4bb4b45d6551edd9ecc63fbd839d3745962b745daf73830d"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--method", type=Path, default=ROOT.parents[1] / "method")
    parser.add_argument("--floppies", type=Path, help="MS-DOS 6.22 install floppy directory")
    args = parser.parse_args()
    sys.path.insert(0, str(args.method.resolve() / "dos"))
    import dosimg
    import run_qemu

    oracle = ROOT / "work" / "oracle"
    media = oracle / "media" / "firstenc"
    payload = media / "game" / "FIRSTENC.DAT"
    if not payload.is_file() or hashlib.sha256(payload.read_bytes()).hexdigest() != DOS_PAYLOAD_SHA256:
        parser.error(f"expected the pinned shareware payload at {payload}")

    floppies = str(args.floppies.resolve()) if args.floppies else dosimg.find_floppies(str(ROOT))
    image = dosimg.DosImage(
        str(oracle / "frontier.hdd"), size_mb=32, work_dir=str(oracle / "build"),
        floppy_dir=floppies, label="FRONTIER",
    )
    image.add_tree("/FIRSTENC", str(media))
    image.add_bytes(b"FILES=30\r\nBUFFERS=30\r\n", "/CONFIG.SYS")
    image.add_bytes(dosimg.expand_autoexec(), "/AUTOEXEC.BAT")
    image.write()

    # The installer disks hold HIMEM in compressed DOS format. Expand it in
    # the first boot, then load the driver on subsequent game boots.
    run_qemu.OUTDIR = str(oracle / "bootstrap")
    sys.argv = [sys.argv[0], "--hdd", image.out, "--timeout", "30", "--cat", "::/BOOT.LOG"]
    if run_qemu.main() != 0:
        raise SystemExit("DOS bootstrap failed")

    _, _, _, partition_offset = run_qemu.geometry(image.out)
    partition = f"{image.out}@@{partition_offset}"
    for name, contents in {
        "CONFIG.SYS": b"DEVICE=C:\\DOS\\HIMEM.SYS\r\nDOS=HIGH\r\nFILES=30\r\nBUFFERS=30\r\n",
        "AUTOEXEC.BAT": b"@ECHO OFF\r\nC:\r\nCD \\FIRSTENC\r\nFIRSTENC.BAT\r\n",
    }.items():
        staged = oracle / "build" / f"game_{name}"
        staged.write_bytes(contents)
        subprocess.run([dosimg.host_tool("mcopy"), "-o", "-i", partition, str(staged), f"::/{name}"], check=True)


if __name__ == "__main__":
    main()
