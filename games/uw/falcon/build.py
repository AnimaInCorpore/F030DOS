"""Build and time Underworld's 3D view on a Falcon, with textures in perspective.

  build.py NAME [--level 1] [--pictures 200] [--start X,Y] [--set 8] [--reach 13.6] [--tables]
           [--bend 99] [--affine] [--dump] [--memory 14] [--run] [--check] [--film NAME]

Target artefact: no DOS counterpart.  Everything goes to games/uw/build/falcon/NAME, which git ignores: it holds
game data.  Needs F030TREX beside this repository (F030TREX), DOSBox for the DSP assembler (DOSBOX), and for
--run F030Arcade's patched Hatari (HATARI) and a TOS 4.02 image (TOS402).
"""
import argparse, io, os, re, shutil, subprocess, sys, tarfile, tempfile, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
E = os.environ.get
TREX = Path(E("F030TREX", ROOT.parent / "F030TREX"))
ARCADE = Path(E("F030ARCADE_ROOT", ROOT.parent / "F030Arcade"))
HATARI = E("HATARI", str(ARCADE / "third_party/hatari/build-ucrt64/src/hatari.exe"))
TOS = E("TOS402", str(ARCADE / "third_party/tos/tos402.img"))
OUT = HERE.parent / "build/falcon"
COMMIT = "66daa8f"                          # of F030TREX: its working copy may be in the middle of something else


def once(text, a, b):
    assert text.count(a) == 1, (text.count(a), a)
    return text.replace(a, b)


def text(path):
    return path.read_text("latin-1").replace("\r\n", "\n")


def source():
    """F030TREX's files as they are in COMMIT.  Only the assembler, the linker and ssi_dma4.o come from the checkout."""
    there = OUT / ("f030trex-" + COMMIT)
    if not there.exists():
        r = subprocess.run(["git", "-C", str(TREX), "-c", "core.autocrlf=false", "archive", COMMIT, "TREX/ps1", "src", "tools"], capture_output=True)
        if r.returncode: sys.exit("no commit %s in %s: %s" % (COMMIT, TREX, r.stderr.decode(errors="replace")))
        OUT.mkdir(parents=True, exist_ok=True)
        new = Path(tempfile.mkdtemp(dir=OUT)); tarfile.open(fileobj=io.BytesIO(r.stdout)).extractall(new / "x", filter="data")
        try: (new / "x").rename(there)
        except OSError:
            if not there.exists(): raise            # another build was faster
        shutil.rmtree(new)
    return there


def prepare(d, affine):
    """F030TREX's player and tools as this film needs them, in private copies.  Its triangle list starts inside
    the 2048 words of `heads` when a picture is less than 193 pixels wide: keep 270 rows of the mask there."""
    src = d / "src"; shutil.copytree(source() / "TREX/ps1", src)
    s = text(src / "ps1_dsp.asm")
    s, n = re.subn(r"(?m)^ytri\s+equ\s+mask\+SCREEN_H0\*COLS.*$",
                   "\tIF\tCOLS<9\nytri\t\tequ\tmask+270*COLS\n\tELSE\nytri\t\tequ\tmask+SCREEN_H0*COLS\n\tENDIF", s); assert n == 1
    (src / "ps1_dsp.asm").write_text(s, "latin-1", newline="\r\n")
    s = once(text(source() / "tools/make_scene_demo.py"), "(self.height if wide else 240) * cols", "(self.height if wide else max(240, 270 * (cols < 9))) * cols")
    (src / "make_scene_demo.py").write_text(s, "latin-1", newline="\n")
    if not affine:
        shutil.copy(HERE / "draw_persp.s", src / "draw_film.s")
        s, n = re.subn(r"dc\.l\t1,DSP_XGRAD,1025,data\+PD_GRAD", "dc.l\t1,$100,1024,persp_tables", text(src / "ps1_demo.s")); assert n == 1
        (src / "ps1_demo.s").write_text(s, "latin-1", newline="\n")


def tool(*args, **more):
    r = subprocess.run([str(a) for a in args], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, **more)
    if r.returncode: sys.exit("%s\n%s" % (" ".join(map(str, args)), r.stdout))
    return r.stdout


def film(d, a):
    env = dict(os.environ, LEVEL=str(a.level), PICS=str(a.pictures), SETLEN=str(a.set), REACH=str(a.reach), BEND=str(a.bend),
               LIGHTS="0" if a.tables else "16", PYTHONPATH=os.pathsep.join(map(str, (d / "src", source() / "tools", source() / "tools/ps1ref"))))
    if a.start: env["START"] = a.start
    print(tool(sys.executable, "-B", HERE / "uwfilm.py", d, env=env).strip().split("\n")[-1])


def program(d, a, patch=None, scene=(), name="FILM.TOS"):
    """patch: changes the DSP program's source; scene: options for the player instead of a film's"""
    if a.affine: shutil.copy(d / "src/ps1_dsp.asm", d / "ps1.asm")
    else: tool(sys.executable, "-B", HERE / "mkdsp.py", d / "src/ps1_dsp.asm", d / "model.inc", d / "ps1.asm")
    if patch: patch(d / "ps1.asm")
    for f in ("src/ioequ.inc", "tools/asm56k/ASM56000.EXE", "tools/asm56k/CLDLOD.EXE", "tools/asm56k/DOS4GW.EXE"): shutil.copy(source() / f, d)
    (d / "BUILD.BAT").write_bytes(b"ASM56000.EXE -q -a -bps1.cld -z -lps1.lst ps1.asm > asm.txt\r\nCLDLOD.EXE ps1.cld > ps1.lod\r\nexit\r\n")
    subprocess.run([E("DOSBOX", "dosbox"), "-exit", str(d / "BUILD.BAT")], env=dict(os.environ, SDL_VIDEODRIVER="dummy"), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=90)
    lod = next((f for f in d.iterdir() if f.name.lower() == "ps1.lod" and f.stat().st_size), None)
    if not lod: sys.exit("the DSP program did not assemble, see %s" % (d / "asm.txt"))
    print(tool(sys.executable, "-B", source() / "tools/make_ps1_demo.py", "dsp", lod, d / "scene_dsp.bin", d / "scene_dsp.i").strip())
    n = re.search(r"(?m)^SAMPLES\D*(\d+)", (d / "scene.i").read_text())[1]
    tool(TREX / "tools/vasm/vasmm68k_mot.exe", d / "src/ps1_demo.s", "-quiet", "-Felf", "-m68030", "-I.", "-I%s" % d, "-I%s" % (d / "src"),
         "-DSCENE", *(scene or [*(["-DPS1_DUMP=1"] if a.dump else []), "-DPS1_BENCH=" + n]), "-o", d / "bench.o", cwd=source())
    tool(TREX / "tools/vlink/vlink.exe", d / "bench.o", TREX / "TREX/m68030/build/ssi_dma4.o", "-tos-fastload", "-b", "ataritos", "-s", "-e", "start", "-o", d / name)


def run(d, a):
    c = d / "run"; shutil.rmtree(c, ignore_errors=True); c.mkdir(); shutil.copy(d / "FILM.TOS", c / "B.TOS")
    vbls = int(700 + a.pictures * (24 if a.dump else getattr(a, "blanks", 9)))
    t = time.time()
    subprocess.run([HATARI, "--machine", "falcon", "--cpulevel", "3", "--cpuclock", "16", "--cpu-exact", "true", "--mmu", "false", "--videl-contention", "true",
                    "--fpu", "none", "--dsp", "emu", "--memsize", str(a.memory), "--ttram", "0", "--monitor", "rgb", "--tos", TOS, "--fast-boot", "true",
                    "--patch-tos", "true", "--fast-forward", "true", "--sound", "off", "--confirm-quit", "off", "--alert-level", "fatal", "--run-vbls", str(vbls),
                    "--harddrive", str(c), "--auto", "C:\\B.TOS"], cwd=c, env=dict(os.environ, SDL_VIDEODRIVER="offscreen", SDL_AUDIODRIVER="dummy"),
                   stdin=subprocess.DEVNULL, stdout=open(c / "hatari.log", "w"), stderr=subprocess.STDOUT, timeout=600)
    if not (c / "PS1STAT.RES").exists(): sys.exit("the film did not reach its end in %d blanks, see %s" % (vbls, c / "hatari.log"))
    import numpy as np
    s = np.frombuffer((c / "PS1STAT.RES").read_bytes(), ">i4").reshape(-1, 6) / 38.4; s = s[s[:, 4] != 0]; ms = s.sum(1)
    print("%s: %d pictures, %.1f ms each, %.1f a second, slowest %.0f ms; drawing %.1f, upload %.1f (Hatari took %.0f s)" % (
        d.name, len(s), ms.mean(), 1000 / ms.mean(), ms.max(), s[:, 4].mean(), s[:, 1].mean(), time.time() - t))


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("name"); p.add_argument("--level", type=int, default=1); p.add_argument("--pictures", type=int, default=200)
    p.add_argument("--start", help="tile the walk starts from; level 1 knows its own"); p.add_argument("--set", type=int, default=8, help="pictures that share a set of walls")
    p.add_argument("--reach", type=float, default=13.6, help="tiles"); p.add_argument("--bend", type=float, default=99, help="cut tiles whose edges bend by more pixels")
    p.add_argument("--memory", type=int, default=14); p.add_argument("--film", help="take the film of another NAME")
    for f in ("tables", "affine", "dump", "run", "check"): p.add_argument("--" + f, action="store_true")
    a = p.parse_args(); a.dump |= a.check
    d = OUT / a.name; shutil.rmtree(d, ignore_errors=True); d.mkdir(parents=True)
    prepare(d, a.affine)
    if a.film:
        for f in ("scene.bin", "scene.i", "model.inc", "scene.pkl"): shutil.copy(OUT / a.film / f, d)
    else: film(d, a)
    program(d, a)
    if a.run or a.check: run(d, a)
    if a.check:
        env = dict(os.environ, LEVEL=str(a.level), PICS=str(a.pictures), PYTHONPATH=os.pathsep.join(map(str, (d / "src", source() / "tools", source() / "tools/ps1ref"))))
        print(tool(sys.executable, "-B", HERE / "check.py", d, env=env).strip())
