"""Copy the released Descent source's game logic to a work folder, in lower case
and with the few changes that GCC and a big-endian machine need.

usage: python3 prepare.py SOURCE OUTDIR

The source stays the player's own download; nothing of it is in this
repository but the lines quoted below to be replaced.
"""
import os
import re
import sys

LOGIC = """object physics fvi ai aipath collide gameseg laser fireball wall switch
fuelcen cntrlcen weapon powerup morph robot effects vclip hostage gamemine
gamesave polyobj controls mglobal lighting""".split()
DIRS = "MAIN INCLUDES FIX VECMAT 3D 2D BIOS CFILE MEM MISC IFF TEXMAP PAL UI PSLIB".split()

# Structures the original reads in one go: from packed little-endian bytes
# into the compiler's own layout (load_struct in glue.c)
def struct_read(variable, size, layout):
    old = "cfread(&%s, %s,1,LoadFile)" % (variable, size)
    return old, 'load_struct(&%s, sizeof(%s), "%s", %s, LoadFile)' % (variable, variable, layout, size)


# file: (old, new) pairs; each old text must be there exactly once
CHANGES = {
    "fix.h": [("typedef long fix;", "typedef int fix;")],                   # 32 bits everywhere
    "types.h": [("typedef unsigned long ulong;", "#define ulong unsigned int")],
    "timer.h": [("void _far * function", "void * function")],
    # as in the game as sold: assertions gone; "cannot happen" is counted
    "error.h": [("//#define Int3() ((void)0)\nvoid Int3();\n#endif", """#endif
#undef Assert
#ifdef LOGIC_ASSERT
#define Assert(e) ((e) ? (void)0 : logic_int3(#e, __FILE__, __LINE__))
#else
#define Assert(e) ((void)0)
#endif
#define Int3() logic_int3("Int3", __FILE__, __LINE__)""")],
    "gamesave.c": [
        ("cfread(&N_save_pof_names,2,1,LoadFile);", "N_save_pof_names = read_short(LoadFile);"),    # 2 bytes into an int
        ("cfread( &game_top_fileinfo, sizeof(game_top_fileinfo), 1, LoadFile)",
         'load_struct(&game_top_fileinfo, sizeof(game_top_fileinfo), "2si", 8, LoadFile)'),
        ("cfread(&Walls[i], game_fileinfo.walls_sizeof, 1,LoadFile)",
         'load_struct(&Walls[i], sizeof(Walls[i]), "4i6bs", game_fileinfo.walls_sizeof, LoadFile)'),
        struct_read("ActiveDoors[i]", "game_fileinfo.doors_sizeof", "i4si"),
        struct_read("ControlCenterTriggers", "game_fileinfo.control_sizeof", "21s"),
        struct_read("RobotCenters[i]", "game_fileinfo.matcen_sizeof", "3i2s"),
    ],
    # the wall check, replaced by walls.c, and the search for a cell, by rays.c;
    # the originals stay callable
    "gameseg.c": [
        ("segmasks get_seg_masks(vms_vector *checkp,int segnum,fix rad)\n{",
         "segmasks original_seg_masks(vms_vector *checkp,int segnum,fix rad)\n{"),
        ("ubyte get_side_dists(vms_vector *checkp,int segnum,fix *side_dists)\n{",
         "extern ubyte get_side_dists(vms_vector *checkp,int segnum,fix *side_dists);\n"
         "ubyte original_side_dists(vms_vector *checkp,int segnum,fix *side_dists)\n{"),
        ("int trace_segs(vms_vector *p0,int oldsegnum)\n{",
         "extern int trace_segs(vms_vector *p0,int oldsegnum);\nint original_trace_segs(vms_vector *p0,int oldsegnum)\n{"),
        ("\t\t\tvalidate_segment(&Segments[s]);\n\n\t#ifdef EDITOR\n\t{",
         "\t\t\tvalidate_segment(&Segments[s]);\n\t{ extern void walls_make(void); walls_make(); }\n\n\t#ifdef EDITOR\n\t{"),
    ],
    # timed parts (PROFILE in maths.h)
    "fvi.c": [("int find_vector_intersection(fvi_query *fq,fvi_info *hit_data)\n{",
               "int fvi_original(fvi_query *fq,fvi_info *hit_data)\n{")],
    "object.c": [
        ("do_ai_frame(obj);", "PROFILE(P_AI, do_ai_frame(obj));"),
        ("Laser_do_weapon_sequence(obj);", "PROFILE(P_WEAPON, Laser_do_weapon_sequence(obj));"),
        ("do_physics_sim(obj);", "PROFILE(P_PHYSICS, do_physics_sim(obj));"),
    ],
}

TABLES = [("sin_table", "short"), ("asin_table", "short"), ("acos_table", "short"), ("guess_table", "unsigned char")]


def lower_includes(m):
    return m.group(1) + m.group(2).lower().replace("\\", "/") + m.group(3)


def convert(text):
    text = text.replace("\r\n", "\n").replace("\r", "\n").replace("\x1a", "")
    text = re.sub(r'(^[ \t]*#[ \t]*include[ \t]*["<])([^">\n]*)([">])', lower_includes, text, flags=re.M)
    text = re.sub(r'^[ \t]*#include ("editor/editor.h"|<(dos|io|conio|bios|direct|i86|graph)\.h>)[^\n]*$', "", text, flags=re.M)
    # Watcom's calling conventions and warnings, continued lines and all
    text = re.sub(r"^[ \t]*#[ \t]*pragma\b(?:[^\n]*\\\n)*[^\n]*\n", lambda m: "\n" * m.group(0).count("\n"), text, flags=re.M)
    return text


def tables(asm):
    """The numbers of FIX.ASM: a quarter wave more of the sine is the cosine, so
    cos_table, which follows sin_table, stays part of it."""
    values, name = {}, None
    for line in asm.splitlines():
        m = re.match(r"(\w+)?\s+d[wb]\s+(?:(\d+) dup \((\d+)\)|(-?\d+))\s*(?:;|$)", line)
        if m:
            name = m.group(1) or name
            if m.group(1) == "cos_table":
                assert len(values["sin_table"]) == 64
                name = "sin_table"
            values.setdefault(name, []).extend([int(m.group(3))] * int(m.group(2)) if m.group(2) else [int(m.group(4))])
        elif line.strip() and not line.strip().startswith(";"):
            name = None
    sizes = [len(values[n]) for n, _ in TABLES]
    assert sizes == [64 + 257, 258, 258, 256], sizes
    return "/* made by prepare.py from FIX.ASM */\n" + "".join(
        "static const %s %s[] = {%s};\n" % (t, n, ",".join(map(str, values[n]))) for n, t in TABLES)


def write(path, text):
    if not os.path.exists(path) or open(path, encoding="latin1", newline="").read() != text:
        open(path, "w", encoding="latin1", newline="").write(text)


def main():
    source, out = sys.argv[1:3]
    os.makedirs(out, exist_ok=True)
    done = set()
    for d in DIRS:
        for name in sorted(os.listdir(os.path.join(source, d))):
            low = name.lower()
            base, ext = os.path.splitext(low)
            if ext != ".h" and not (ext == ".c" and d == "MAIN" and base in LOGIC):
                continue
            if low in done:         # MAIN's comes first
                continue
            done.add(low)
            text = convert(open(os.path.join(source, d, name), encoding="latin1", newline="").read())
            for old, new in CHANGES.get(low, ()):
                if text.count(old) != 1:
                    sys.exit("%s: found %d times: %s" % (low, text.count(old), old))
                text = text.replace(old, new)
            write(os.path.join(out, low), text)
    missing = [f for f in LOGIC if f + ".c" not in done]
    assert not missing, missing
    write(os.path.join(out, "tables.h"), tables(convert(open(os.path.join(source, "FIX", "FIX.ASM"), encoding="latin1", newline="").read())))


if __name__ == "__main__":
    main()
