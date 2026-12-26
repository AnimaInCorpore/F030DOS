"""Build the walk through a level of Underworld II for the Falcon, and time or check it.

  build.py NAME [--level 0] [--size 256x240] [--tables] [--memory 14] [--play]   the program to walk with: WALK.TOS
           [--path N | --things N | --keys N] [--seed S] [--run] [--check]  a test of N pictures instead, along a
                                                              fixed way, of things, or with keys from a list

Target artefact: no DOS counterpart.  Everything goes to games/uw2/build/falcon/NAME, which git ignores: it holds
game data.  Takes the renderer from games/uw/falcon, whose build.py says what else it needs.
"""
import argparse, importlib.util, os, re, shutil, subprocess, sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("uw_build", HERE.parents[1] / "uw/falcon/build.py")
uw = importlib.util.module_from_spec(spec); spec.loader.exec_module(uw)
sys.path[:0] = [str(HERE), str(uw.source() / "tools"), str(uw.source() / "tools/ps1ref")]
OUT = HERE.parent / "build/falcon"
LIMITS = 1800, 1400                         # corners and triangles a picture


def patch_dsp(path):
    """The DSP takes other corners and triangles for every picture, in the order they are to be drawn in"""
    s = uw.text(path)
    inc = uw.text(HERE / "walk_dsp.inc")
    part = {m[1]: m[2] for m in re.finditer(r"(?ms)^;;; (\w+)\n(.*?)(?=^;;; |\Z)", inc)}
    i, j = s.index("\ncmd_picture\n") + 1, s.index("\n; Transmit ring.") + 1
    j = s.rindex("\n; ----", i, j) + 1
    s = s[:i] + s[j:]
    i, j = s.index("\ncmd_frame\n") + 1, s.index("\nvertex_reject\n") + 1
    old = s[i:j]
    a, b = old.index("\ttfr\tx0,a\tx:<kbytes,y0\n"), old.index("\n\tjclr\t", old.index("x:<kbytes,y0"))
    k = old.index("\tmovep\tx:<<m_hrx,x0", b); k = old.index("\n", k) + 1
    e = old.index("\nvertex_end\n") + 1
    vertex = old[a:b + 1] + "\tmove\tx:(r5)+,x0\t\t; z<<8 | y & $ff\n" + old[k:e]
    s = s[:i] + part["frame"] + part["picture"].replace("@VERTEX\n", vertex) + s[j:]
    s = uw.once(s, "\tmove\t#>$20,y0\n\tmove\t#>$200000,y1\n", part["texels"])
    # Triangles with see-through texels hide nothing: the 68030 keeps them until all others are drawn
    s = uw.once(s, "\tjclr\t#F_HOLE,x:<flags,large_solid\n\tjsr\t<hole_bands\nlarge_solid\n", "")
    i, j = s.index("\nhole_bands\n") + 1, s.index("\nROWSTEP") + 1; i = s.rindex("\n; See-through", 0, i) + 1; j = s.rindex("\n; Next row", i, j) + 1
    s = s[:i] + s[j:]
    s = uw.once(s, "\teor\ty0,b\n\tmove\tb1,y:(r0)\n", "\teor\ty0,b\n\tjset\t#F_HOLE,x:<flags,wl_seen\n\tmove\tb1,y:(r0)\nwl_seen\n")
    i = s.index("\tWLWORD\n", s.index("\nwl_wide\n")); s = s[:i] + "\tjset\t#F_HOLE,x:<flags,wl_through\n" + s[i:]
    i = s.index("\n; Starts left of the picture") + 1; s = s[:i] + part["through"] + s[i:]
    i = s.index("\tmove\ty:<vs,r6\n", s.index("\nwl_last\n")); s = s[:i] + "wl_joined\n" + s[i:]
    s = uw.once(s, "\tmove\t#>C_TRI<<16,b\n", part["code"])
    i = s.index("\tmove\tx:<kbias,y1\n", s.index("\nshade_words\n")); s = s[:i] + part["bias"] + s[s.index("\n", i) + 1:]
    s, n = re.subn(r"(?m)^(BANDS\s+equ\s+1\b.*)$", r"\1\nnvert\t\tequ\t$fd\t\t; Y: corners and triangles of this picture\nntri\t\tequ\t$fe", s); assert n == 1
    path.write_text(s, "latin-1", newline="\r\n")


def prepare(d):
    uw.prepare(d, False)
    src = d / "src"
    shutil.copy(HERE / "walk.s", src / "scene.s"); shutil.copy(HERE / "walk_things.s", src)
    p = src / "ps1_demo.s"; s = uw.text(p)
    for table in ("dc.l\t1,DSP_XUV,TRIANGLES*2,data+PD_UV\n", "dc.l\t2,DSP_YTRI,TRIANGLES*3,data+PD_TRI\n"): s = uw.once(s, "\t" + table, "")
    s = uw.once(s, "moveq\t#12-1,d5", "moveq\t#30-1,d5")       # steps of 10 ms in a picture at most
    s = uw.once(s, "\tmove.l\t#key_event,(a0)\n", "\tmove.l\t#key_event,(a0)\n\tbsr\tmouse_open\n")
    s = uw.once(s, "\nkeys_close\n", "\nkeys_close\n\tbsr\tmouse_close\n")
    s = uw.once(s, "cmpi.b\t#$39,d0", "cmpi.b\t#$7f,d0")       # the space bar is not for tests here
    p.write_text(s, "latin-1", newline="\n")


def play(d, a):
    c = d / "run"; c.mkdir(exist_ok=True); shutil.copy(d / "WALK.TOS", c)
    subprocess.run([uw.HATARI, "--machine", "falcon", "--cpulevel", "3", "--cpuclock", str(a.clock), "--cpu-exact", "true", "--mmu", "false", "--videl-contention", "true",
                    "--fpu", "none", "--dsp", "emu", "--memsize", str(a.memory), "--ttram", "0", "--monitor", "rgb", "--tos", uw.TOS, "--fast-boot", "true", "--patch-tos", "true",
                    "--sound", "off", "--statusbar", "false", "--drive-led", "false", *(["--fullscreen"] if a.full else ["--window", "--grab", "--zoom", str(a.zoom)]), "--confirm-quit", "off", "--harddrive", str(c), "--auto", "C:\\WALK.TOS"], cwd=c)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("name"); p.add_argument("--level", type=int, default=0, help="slot in LEV.ARK")
    p.add_argument("--memory", type=int, default=14); p.add_argument("--path", type=int, default=0); p.add_argument("--keys", type=int, default=0)
    p.add_argument("--things", type=int, default=0, help="so many pictures, each of one of the level's things")
    p.add_argument("--seed", type=int, default=1); p.add_argument("--steps", type=int, default=4, help="of 10 ms a picture, with keys")
    p.add_argument("--door", type=int, help="with --keys: start at that closed door, run into it, open it and go through")
    p.add_argument("--at", type=int, help="with --keys: start before the solid thing with that number and push against it")
    p.add_argument("--list", type=int, help="a picture whose corners and triangles go to run/WALK.LST")
    p.add_argument("--log", action="store_true", help="the program to walk with writes WALK.LOG when it ends")
    p.add_argument("--empty", action="store_true", help="nothing but the tiles: no items, creatures, doors")
    p.add_argument("--look", action="store_true", help="the test also looks up and down; with --keys the mouse does it, and turns")
    p.add_argument("--mouse", type=float, default=.25, help="degrees for each step of the mouse")
    p.add_argument("--size", default="176x112", help="of the picture: up to 256x240, in steps of 8")
    p.add_argument("--aspect", type=float, help="a pixel's height by its width; 1.2 at 176x112, else 1, as Hatari shows them")
    p.add_argument("--clock", type=int, default=16, help="MHz of the 68030 with --play; a Falcon has 16")
    p.add_argument("--zoom", type=float, default=2, help="of Hatari's window with --play")
    p.add_argument("--full", action="store_true", help="with --play: Hatari takes the whole screen; F11 changes that")
    p.add_argument("--play", action="store_true", help="start NAME's WALK.TOS in Hatari; builds it only if it is not there")
    for f in ("tables", "run", "check"): p.add_argument("--" + f, action="store_true")
    a = p.parse_args(); a.dump, a.affine, test = a.check, False, a.path or a.things or a.keys
    if (a.run or a.check) and not test: p.error("--run and --check need --path, --things or --keys")
    d = OUT / a.name; width, height = map(int, a.size.split("x"))
    if a.play and (d / "WALK.TOS").exists(): play(d, a); sys.exit()
    shutil.rmtree(d, ignore_errors=True); d.mkdir(parents=True)
    prepare(d)
    from make_ps1_demo import Blob, coverage
    from make_scene_demo import rgb565
    import level
    level.write(d, a.level, width, height, a.aspect or (1.2 if height == 112 else 1), not a.tables, test or 100, a.things, [4] if a.path else [0, 1, 2, 3, 4] if a.things else None, (a.keys or 1) * a.steps, a.seed, a.look, a.mouse, a.door if a.keys else None, a.at if a.keys else None, Blob, coverage, rgb565, LIMITS)
    a.pictures, a.blanks = test, 20
    options = ["-DSTAY", "-DLATER", *(["-DWALK_LOG"] if a.log else [])]
    if test: options = ["-DPS1_BENCH=%d" % test, "-DLATER", "-DWALK_LOG", *(["-DPS1_DUMP=1"] if a.dump else []), "-DWALK_KEYS" if a.keys else "-DWALK_PATH", "-DWALK_STEPS=%d" % a.steps, *(["-DWALK_LIST=%d" % a.list] if a.list is not None else [])]
    if a.empty: options.append("-DWALK_EMPTY")
    uw.program(d, a, patch_dsp, options, "FILM.TOS" if test else "WALK.TOS")
    if a.run or a.check: uw.run(d, a)
    if a.check:
        env = dict(os.environ, PYTHONPATH=os.pathsep.join(sys.path[:3]))
        print(uw.tool(sys.executable, "-B", HERE / "check.py", d, a.level, "keys" if a.keys else "path", a.steps, *(["empty"] if a.empty else []), env=env).strip())
    if a.play: play(d, a)
