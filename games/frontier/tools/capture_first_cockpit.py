"""Capture the pinned DOS cockpit route in QEMU or verify a saved capture offline."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import socket
import subprocess
import sys

from build_dos_oracle import DOS_PAYLOAD_SHA256


ROOT = Path(__file__).resolve().parents[1]
ORACLE = ROOT / "work" / "oracle"
SEGMENT_BASE = 0x80015000  # verified again after attaching to the game
TICK = 0x5015DC
TICK_INCREMENT = 0x44FFDB
INTRO_PRESENTED = 0x43C775
START_ARGUMENT = 0x43C7B0
START_RETURN = 0x43C7B5
FRAME_GATE = 0x43C7D6
COCKPIT_PRESENTED = 0x43C8F9
KEY_LATCHED = 0x44FC79
LAUNCHER_BASE = 0x48A0
GAME_STATE = 0x644BA4
UPDATE_BYTE = GAME_STATE + 0xE
FIRST_UPDATE, F2_UPDATE, F1_UPDATE = 2, 4, 6
SCREEN_CHECKPOINTS = ("first_cockpit", "after_f2", "after_f1")


def digest(data):
    return hashlib.sha256(data).hexdigest()


def hmp(qmp, command):
    if result := qmp.hmp(command):
        raise RuntimeError(f"{command}: {result}")


def read_guest(rsp, offset, length):
    reply = rsp.cmd(f"m{SEGMENT_BASE + offset:x},{length:x}")
    try:
        data = bytes.fromhex(reply)
    except ValueError as error:
        raise RuntimeError(f"GDB read at {offset:#x}: {reply}") from error
    if len(data) != length:
        raise RuntimeError(f"short GDB read at {offset:#x}")
    return data


def read_dword(rsp, offset):
    return int.from_bytes(read_guest(rsp, offset, 4), "little")


def run_to(qmp, rsp, offset, base=SEGMENT_BASE):
    address = base + offset
    if rsp.set_break(address) != "OK":
        raise RuntimeError(f"could not set breakpoint at {address:#x}")
    if not rsp.cont_until_stop():
        hmp(qmp, "stop")
        raise RuntimeError(f"guest did not reach {address:#x}: {qmp.hmp('info registers')}")
    if rsp.clear_break(address) != "OK":
        raise RuntimeError(f"could not clear breakpoint at {address:#x}")
    regs = qmp.hmp("info registers")
    if register(regs, "EIP") != offset:
        raise RuntimeError(f"unexpected stop while waiting for {offset:#x}: {regs}")
    return regs


def inb(qmp, port):
    result = qmp.hmp(f"i /b {port:#x}").strip()
    if not re.fullmatch(r"(?:portb\[0x[0-9a-fA-F]+\] = )?0x[0-9a-fA-F]{1,2}", result):
        raise RuntimeError(f"invalid byte from port {port:#x}: {result!r}")
    return int(result.rsplit("0x", 1)[1], 16)


def inject_scan(qmp, scancode):
    if inb(qmp, 0x64) & 3:
        raise RuntimeError("8042 buffers must be empty at the input checkpoint")
    # 8042 command D2 places a translated Set 1 byte in the keyboard output
    # buffer and raises IRQ1. Queue it while the guest is stopped.
    hmp(qmp, "o /b 0x64 0xd2")
    hmp(qmp, f"o /b 0x60 {scancode:#x}")


def register(regs, name):
    return int(re.search(rf"\b{name}=([a-fA-F0-9]+)", regs)[1], 16)


def save_json(path, data):
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def record_screen(qmp, rsp, out, label, regs):
    (out / f"{label}.regs.txt").write_text(regs, encoding="utf-8")
    shot = out / f"{label}.ppm"
    indexed = out / f"{label}.indexed"
    # The game presents Mode 13h at physical A0000. The in-memory blit source
    # can have a cursor restored into it after the hardware copy.
    hmp(qmp, f'pmemsave 0xa0000 64000 "{indexed.as_posix()}"')
    hmp(qmp, f'screendump "{shot.as_posix()}"')
    data = indexed.read_bytes()
    hmp(qmp, "o /b 0x3c7 0")
    palette = bytes(inb(qmp, 0x3C9) for _ in range(256 * 3))
    (out / f"{label}.dac-rgb6").write_bytes(palette)
    verify_vga_pair(data, palette, screen_rgb(out, label), label)
    if register(regs, "EBX") != GAME_STATE:
        raise RuntimeError(f"game-state base changed at {label}")
    state = read_guest(rsp, GAME_STATE + 0xC, 4)
    return {"eip": register(regs, "EIP"), "indexed_sha256": digest(data),
            "dac_rgb6_sha256": digest(palette),
            "screendump_sha256": digest(shot.read_bytes()), "counter": read_dword(rsp, TICK),
            "state_bytes_0c_to_0f": state.hex(), "simulation_frame_byte": state[2]}


def keyboard_checkpoint(qmp, rsp, scancode, update=None):
    inject_scan(qmp, scancode)
    regs = run_to(qmp, rsp, KEY_LATCHED)
    actual = register(regs, "EBX")
    if actual != scancode:
        raise RuntimeError(f"expected keyboard scan {scancode:#x}, got {actual:#x}")
    state = {"eip": KEY_LATCHED, "scan": actual, "queued_action": read_guest(rsp, 0x655680, 1)[0]}
    if update is not None:
        state["guest_update"] = read_guest(rsp, UPDATE_BYTE, 1)[0]
        if state["guest_update"] != update:
            raise RuntimeError(f"scan {scancode:#x} latched at update {state['guest_update']}, expected {update}")
    return state


def screen_rgb(out, name):
    magic, dimensions, maximum, pixels = (out / f"{name}.ppm").read_bytes().split(b"\n", 3)
    if (magic, dimensions, maximum) != (b"P6", b"640 400", b"255") or len(pixels) != 640 * 400 * 3:
        raise RuntimeError(f"unexpected QEMU screenshot format for {name}")
    return pixels


def verify_vga_pair(indexed, palette, pixels, label):
    if len(indexed) != 320 * 200 or len(set(indexed)) < 2:
        raise RuntimeError(f"{label}: invalid indexed frame")
    if len(palette) != 256 * 3 or max(palette) > 63 or len(set(palette)) < 2:
        raise RuntimeError(f"{label}: invalid VGA RGB6 palette")
    # This QEMU VGA expands RGB6 by repeating bit 0 in the low two bits.
    rgb = bytes((component << 2) | ((component & 1) * 3) for component in palette)
    doubled = [rgb[i:i + 3] * 2 for i in range(0, len(rgb), 3)]
    for y in range(200):
        row = b"".join(doubled[index] for index in indexed[y * 320:(y + 1) * 320])
        if row * 2 != pixels[y * 3840:(y + 1) * 3840]:
            raise RuntimeError(f"{label}: VGA framebuffer and DAC disagree with scanout at logical row {y}")


def reticle_region(out, name):
    pixels = screen_rgb(out, name)
    # Sample the bottom of the reticle, above the HUD and below the animated
    # scene. Compare displayed RGB because the equipment view changes palette.
    return b"".join(pixels[(y * 640 + 250) * 3:(y * 640 + 390) * 3] for y in range(168, 224))


def capture_view_sequence(out):
    front, equipment, restored = (reticle_region(out, label) for label in SCREEN_CHECKPOINTS)
    hashes = {
        "rgb_crop_xyxy_exclusive": [250, 168, 390, 224],
        "first_sha256": digest(front), "after_f2_sha256": digest(equipment),
        "after_f1_sha256": digest(restored),
    }
    return hashes, front != equipment and front == restored


def present_update(qmp, rsp, update):
    for _ in range(4):
        regs = run_to(qmp, rsp, COCKPIT_PRESENTED)
        actual = read_guest(rsp, UPDATE_BYTE, 1)[0]
        if actual == update:
            return regs
        if actual > update:
            break
        if not rsp.step():
            raise RuntimeError("could not leave frame checkpoint")
    raise RuntimeError(f"did not present guest update {update}; last update was {actual}")


def fixture_checkpoints(result):
    checkpoints = []
    for key in ("irq0_increment", "start_make", "start_break", "scenario_argument", "first_cockpit",
                "f2_make", "after_f2", "f2_break", "f1_make", "after_f1", "f1_break"):
        value = result[key]
        if key in SCREEN_CHECKPOINTS:
            value = {field: value[field] for field in (
                "eip", "simulation_frame_byte", "state_bytes_0c_to_0f", "indexed_sha256", "dac_rgb6_sha256",
            )}
        checkpoints.append({"key": key, "state": {"observed": value}})
    return checkpoints


def verify_saved_capture(out, reference, compare):
    saved = json.loads((out / "fixture.json").read_text(encoding="utf-8"))
    if saved["identity"] != reference["identity"]:
        raise RuntimeError("saved capture and reference identities differ")
    route = json.loads((out / "route.json").read_text(encoding="utf-8"))
    for label in SCREEN_CHECKPOINTS:
        indexed = (out / f"{label}.indexed").read_bytes()
        palette = (out / f"{label}.dac-rgb6").read_bytes()
        verify_vga_pair(indexed, palette, screen_rgb(out, label), label)
        for field, data in (("indexed_sha256", indexed), ("dac_rgb6_sha256", palette),
                            ("screendump_sha256", (out / f"{label}.ppm").read_bytes())):
            if digest(data) != route[label][field]:
                raise RuntimeError(f"{label}: {field} differs from the route record")
    views, switched_and_restored = capture_view_sequence(out)
    if not switched_and_restored:
        raise RuntimeError("F2/F1 did not switch and restore the cockpit view")
    if views != route["view_check"]:
        raise RuntimeError("cockpit view hashes differ from the route record")
    observed = fixture_checkpoints(route)
    for name, fixture in (("saved fixture", saved), ("reference fixture", reference)):
        report = compare(fixture["checkpoints"], observed, ("observed",))
        if report["status"] != "PASS":
            raise RuntimeError(f"{name}: {json.dumps(report)}")
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--out", type=Path, help="capture a fresh DOS run in a new directory")
    mode.add_argument("--verify-capture", type=Path, help="verify an existing capture without QEMU")
    parser.add_argument("--method", type=Path, default=ROOT.parents[1] / "method")
    parser.add_argument("--comanche", type=Path, default=ROOT.parent / "comanche")
    parser.add_argument("--reference", type=Path, help="compare against a saved F030Method fixture")
    parser.add_argument("--trace-plugin", type=Path, help="optional initializer TCG plugin for the DOS oracle")
    args = parser.parse_args()
    sys.path.insert(0, str(args.method.resolve()))
    from validation.checkpoints import compare

    if args.verify_capture:
        if not args.reference:
            parser.error("--verify-capture requires --reference")
        try:
            reference = json.loads(args.reference.read_text(encoding="utf-8"))
            report = verify_saved_capture(args.verify_capture, reference, compare)
        except (OSError, ValueError, KeyError, TypeError, RuntimeError) as error:
            parser.exit(1, f"capture verification failed: {error}\n")
        print(json.dumps(report))
        return

    sys.path.insert(0, str(args.method.resolve() / "dos"))
    import run_qemu
    from dosimg import host_tool
    sys.path.append(str(args.comanche.resolve() / "work"))
    from rsp import Rsp

    hdd = ORACLE / "frontier.hdd"
    cyls, heads, secs, partition = run_qemu.geometry(str(hdd))
    executable = subprocess.check_output([host_tool("mcopy"), "-i", f"{hdd}@@{partition}",
                                          "::/FIRSTENC/GAME/FIRSTENC.DAT", "-"])
    if digest(executable) != DOS_PAYLOAD_SHA256:
        raise RuntimeError("DOS disk does not contain the pinned FIRSTENC.DAT")
    qemu_version = subprocess.check_output([run_qemu.QEMU, "--version"], text=True).splitlines()[0]
    identity = {"profile": "ffe-v106-cockpit-qemu-icount6-v1", "dos_sha256": DOS_PAYLOAD_SHA256,
                "qemu_version": qemu_version, "width": 320, "height": 200, "palette": "256xRGB6"}
    expected = None
    if args.reference:
        expected = json.loads(args.reference.read_text(encoding="utf-8"))
        if expected["identity"] != identity:
            raise RuntimeError("reference executable, oracle profile, or frame format differs")
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    qmp_port = run_qemu.free_port()
    gdb_port = run_qemu.free_port()
    command = [
        run_qemu.QEMU, "-accel", "tcg", "-M", "pc", "-cpu", "486", "-m", "16",
        "-drive", f"file={hdd.as_posix()},format=raw,if=none,id=hd0",
        "-device", f"ide-hd,drive=hd0,cyls={cyls},heads={heads},secs={secs}",
        "-boot", "c", "-display", "none", "-vga", "std", "-nic", "none", "-snapshot", "-no-reboot",
        "-icount", "shift=6,sleep=off", "-rtc", "base=1995-01-01T12:00:00,clock=vm",
        "-qmp", f"tcp:127.0.0.1:{qmp_port},server=on,wait=off", "-gdb", f"tcp:127.0.0.1:{gdb_port}", "-S",
    ]
    if args.trace_plugin:
        command += ["-plugin",
                    f"file={args.trace_plugin.resolve().as_posix()},out={(out / 'init-memory.bin').as_posix()}"]
    with hdd.open("rb") as disk:
        disk_hash = hashlib.file_digest(disk, "sha256").hexdigest()
    result = {"command": command, "disk_sha256": disk_hash}
    save_json(out / "route.json", result)
    with (out / "qemu.log").open("wb") as log:
        child = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT)
        qmp = rsp = None
        try:
            qmp = run_qemu.Qmp(qmp_port)
            qmp.s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            rsp = Rsp(gdb_port, timeout=12)
            run_to(qmp, rsp, 0x102, LAUNCHER_BASE)
            if rsp.cmd(f"m{LAUNCHER_BASE + 0x102:x},5") != "cd1680fc15":
                raise RuntimeError("launcher is not waiting in the expected YN.COM input loop")
            inject_scan(qmp, 0x15)
            run_to(qmp, rsp, 0x104, LAUNCHER_BASE)
            inject_scan(qmp, 0x95)
            regs = run_to(qmp, rsp, TICK_INCREMENT)
            if not re.search(r"CS =\S+ 80015000", regs) or not re.search(r"DS =\S+ 80015000", regs):
                raise RuntimeError("game code/data segment bases changed")
            if read_guest(rsp, TICK_INCREMENT, 6) != bytes.fromhex("ff 05 dc 15 50 00"):
                raise RuntimeError("unexpected timer-handler instruction")
            before = read_dword(rsp, TICK)
            if not rsp.step() or read_dword(rsp, TICK) != before + 1:
                raise RuntimeError("counter did not advance when the IRQ0 increment executed")
            (out / "irq0.regs.txt").write_text(regs, encoding="utf-8")
            result["irq0_increment"] = {"eip": TICK_INCREMENT, "before": before, "after": before + 1}
            # Repair QEMU's PIT mode alias handling in the emulated hardware.
            # The disk, game code and counter never receive debugger writes.
            result["pit_writes"] = ["o /b 0x43 0x36", "o /b 0x40 0x0b", "o /b 0x40 0x17"]
            for operation in result["pit_writes"]:
                hmp(qmp, operation)
            run_to(qmp, rsp, INTRO_PRESENTED)
            result["start_make"] = keyboard_checkpoint(qmp, rsp, 0x02)
            if not rsp.step():
                raise RuntimeError("could not leave keyboard checkpoint")
            result["start_break"] = keyboard_checkpoint(qmp, rsp, 0x82)
            regs = run_to(qmp, rsp, START_ARGUMENT)
            result["start_key"] = "1"
            result["scenario_argument"] = read_dword(rsp, register(regs, "ESP"))
            run_to(qmp, rsp, START_RETURN)
            result["initializer_return_counter"] = read_dword(rsp, TICK)
            run_to(qmp, rsp, FRAME_GATE)
            result["first_frame_gate_counter"] = read_dword(rsp, TICK)
            regs = present_update(qmp, rsp, FIRST_UPDATE)
            result["first_cockpit"] = record_screen(qmp, rsp, out, "first_cockpit", regs)
            save_json(out / "route.json", result)

            result["f2_make"] = keyboard_checkpoint(qmp, rsp, 0x3C, FIRST_UPDATE)
            regs = present_update(qmp, rsp, F2_UPDATE)
            result["after_f2"] = record_screen(qmp, rsp, out, "after_f2", regs)
            result["f2_break"] = keyboard_checkpoint(qmp, rsp, 0xBC, F2_UPDATE)
            if not rsp.step():
                raise RuntimeError("could not leave keyboard breakpoint")
            result["f1_make"] = keyboard_checkpoint(qmp, rsp, 0x3B, F2_UPDATE)
            regs = present_update(qmp, rsp, F1_UPDATE)
            result["after_f1"] = record_screen(qmp, rsp, out, "after_f1", regs)
            result["f1_break"] = keyboard_checkpoint(qmp, rsp, 0xBB, F1_UPDATE)
            result["view_check"], switched_and_restored = capture_view_sequence(out)
            save_json(out / "route.json", result)
            if not switched_and_restored:
                raise RuntimeError("F2/F1 did not switch and restore the cockpit view")
            fixture = {"identity": identity, "checkpoints": fixture_checkpoints(result)}
            save_json(out / "fixture.json", fixture)
            if expected is not None:
                report = compare(expected["checkpoints"], fixture["checkpoints"], ("observed",))
                save_json(out / "comparison.json", report)
                print(json.dumps(report))
                if report["status"] != "PASS":
                    raise RuntimeError("cockpit fixture diverged")
        except RuntimeError:
            if qmp is not None and not qmp.dead:
                qmp.hmp("stop")
                qmp.hmp(f'screendump "{(out / "failure.ppm").as_posix()}"')
            raise
        finally:
            if qmp is not None:
                qmp.hmp("quit")
                qmp.close()
            if rsp is not None:
                rsp.close()
            try:
                child.wait(timeout=10)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()
                raise


if __name__ == "__main__":
    main()
