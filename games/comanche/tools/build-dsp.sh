#!/bin/bash
# Assemble the two DSP programs src/terrdsp.s includes, src/dsp/terrain.asm (the
# terrain kernel) and src/dsp/tosmem.asm (keeps TOS's DSP loader), into
# build/dsp/<name>.bin: the 512 words of P memory Dsp_ExecBoot loads, three
# bytes each. tools/build-run.sh calls this.
#
# ASM56000 is a DOS4GW program, so it runs under DOSBox and needs 8.3 names.
# DOSBox Staging installs outside PATH on Windows, hence the explicit default;
# override with DOSBOX=... when needed.
set -e

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"

PROGRAMS="terrain tosmem"
BUILD="$ROOT/build/dsp"
# Starting DOSBox takes seconds; the program build comes here every time.
CURRENT=1
for name in $PROGRAMS; do
    [ -f "src/dsp/$name.asm" ] || { echo "error: src/dsp/$name.asm not found" >&2; exit 1; }
    [ "$BUILD/$name.bin" -nt "src/dsp/$name.asm" ] \
        && [ "$BUILD/$name.bin" -nt tools/build-dsp.sh ] || CURRENT=0
done
if [ "$CURRENT" = 1 ]; then
    echo "DSP programs: build/dsp is up to date"
    exit 0
fi

DOSBOX=${DOSBOX:-$(command -v dosbox-x || command -v dosbox-staging || command -v dosbox || true)}
if [ -z "$DOSBOX" ]; then
    DOSBOX="$ROOT/tools/toolchain/dosbox/dosbox.exe"
fi
[ -x "$DOSBOX" ] || { echo "error: no dosbox found (set DOSBOX=...)" >&2; exit 1; }

F030ARCADE_ROOT=${F030ARCADE_ROOT:-"$ROOT/../F030Arcade"}
if [ -z "${ASM56K:-}" ]; then
    ASM56K="$ROOT/tools/toolchain/asm56k"
    [ -d "$ASM56K" ] || ASM56K="$F030ARCADE_ROOT/third_party/asm56k"
fi
[ -d "$ASM56K" ] || { echo "error: asm56k not found at $ASM56K (set ASM56K=...)" >&2; exit 1; }

rm -rf "$BUILD"
mkdir -p "$BUILD"

for name in $PROGRAMS; do cp "src/dsp/$name.asm" "$BUILD/$name.asm"; done
cp "$ASM56K/ASM56000.EXE" "$ASM56K/CLDLOD.EXE" "$ASM56K/DOS4GW.EXE" "$BUILD/"

{
    echo "@ECHO OFF"
    for name in $PROGRAMS; do
        echo "ASM56000.EXE -q -a -b$name.CLD -z -l$name.LST $name.ASM"
        echo "CLDLOD.EXE $name.CLD > $name.LOD"
    done
    echo "EXIT"
} > "$BUILD/BUILD.BAT"

case "$(basename -- "$DOSBOX")" in
    dosbox-x*)
        # DOSBox-X has a headless SDL path on macOS, while DOSBox Staging's
        # texture output aborts before mounting the build directory when no
        # OpenGL display is available. Keep the command-line override usable
        # for either emulator family.
        SDL_VIDEODRIVER=${SDL_VIDEODRIVER:-dummy} "$DOSBOX" \
            -nogui -nomenu -noautoexec -fastlaunch -exit \
            -c "mount c $BUILD" -c "c:" -c "BUILD.BAT" \
            >/dev/null 2>&1 || true
        ;;
    *)
        "$DOSBOX" --noprimaryconf --set output=texture "$BUILD/BUILD.BAT" >/dev/null 2>&1 || true
        ;;
esac

PYTHON=${PYTHON:-$(command -v python3 || command -v python)}
[ -n "$PYTHON" ] || { echo "error: no python interpreter found" >&2; exit 1; }
# DOS writes upper-case names; a case-sensitive host sees them as they are.
output() { find "$BUILD" -maxdepth 1 -iname "$1" | head -1; }

for name in $PROGRAMS; do
    LOD=$(output "$name.lod")
    LST=$(output "$name.lst")
    if [ -z "$LOD" ] || [ ! -s "$LOD" ]; then
        echo "error: no $name.lod produced - assembler errors follow" >&2
        [ -z "$LST" ] || sed -n '/^ *[0-9]* *[0-9]* *E /p;/error/Ip' "$LST" | head -30 >&2
        exit 1
    fi

    # ASM56000 still emits a .cld after errors, so trust its summary line.
    ERRORS=$(sed -n 's/^\([0-9][0-9]*\)[[:space:]][[:space:]]*Errors[[:space:]]*$/\1/p' "$LST" | tail -1)
    if [ "${ERRORS:-1}" != "0" ]; then
        echo "$name.asm: assembler reported ${ERRORS:-?} error(s):" >&2
        grep -nE "^[[:space:]]*[0-9]+[[:space:]]+.*\*\*\*|ERROR:" "$LST" | head -30 >&2
        exit 1
    fi

    # The boot image holds internal P memory and nothing else.
    "$PYTHON" - "$name" "$LOD" "$BUILD/$name.bin" <<'EOF' || exit 1
import sys
BOOT_WORDS = 512
name, source, target = sys.argv[1:]
memory, address = {}, None
for line in open(source):
    words = line.split()
    if not words:
        continue
    if words[0] == "_DATA":
        if words[1] != "P":
            sys.exit(f"error: {name}.asm initialises {words[1]} memory, which the boot image cannot carry")
        address = int(words[2], 16)
    elif words[0].startswith("_"):
        address = None
    elif address is not None:
        for word in words:
            memory[address] = int(word, 16)
            address += 1
top = max(memory) + 1
if top > BOOT_WORDS:
    sys.exit(f"error: {name}.asm needs {top} words of P memory; the boot image holds {BOOT_WORDS}")
with open(target, "wb") as image:
    for i in range(BOOT_WORDS):
        image.write(memory.get(i, 0).to_bytes(3, "big"))
print(f"DSP {name}: {top} of {BOOT_WORDS} P words")
EOF
done
