# Descent's own game logic, timed on the Falcon030.  See README.md.
BUILD   := ../build/logic
GAME    := ../build/game
SOURCE  ?= ../assets/descent-src
ARCADE  ?= $(abspath ../../../../F030Arcade)
PYTHON  ?= PYTHONDONTWRITEBYTECODE=1 python3
CC      := gcc
# Windows, from an MSYS2 UCRT64 shell (which need not set OS)
ifneq ($(filter MINGW% MSYS%,$(shell uname -s)),)
CROSS   ?= C:/msys64/mingw64/bin/m68k-atari-mintelf-
HATARI  ?= $(ARCADE)/third_party/hatari/build-ucrt64/src/hatari.exe
export TMP := C:/msys64/tmp
export TEMP := C:/msys64/tmp
else
CROSS   ?= m68k-atari-mintelf-
HATARI  ?= $(ARCADE)/third_party/hatari/build/src/hatari
endif
TOS     ?= $(ARCADE)/third_party/tos/tos402.img
# another compiler setting beside it: make OPT=-O2 OUT=O2; run.py --build O2
OPT     ?= -O3
OUT     ?= falcon

# Watcom C: 32-bit int and long, unsigned char, arithmetic that wraps.  RELEASE
# and NDEBUG as the game was sold; no NETWORK, EDITOR.  -w: the original has
# several hundred harmless warnings; the two that matter are errors.
FLAGS   := -std=gnu89 -fcommon -funsigned-char -fwrapv -fno-strict-aliasing -w \
           -Werror=implicit-function-declaration -Werror=int-conversion \
           -DRELEASE -DNDEBUG -DNMONO -include maths.h -I. -I$(BUILD)/src $(X)
FALCON   = -m68030 -msoft-float $(OPT) $(CAREFUL) -fomit-frame-pointer

GAMEC   := object physics fvi ai aipath collide gameseg laser fireball wall switch fuelcen cntrlcen \
           weapon powerup morph robot effects vclip hostage gamemine gamesave polyobj controls mglobal lighting
OWN     := maths walls rays glue stubs main
PC      := $(patsubst %,$(BUILD)/pc/%.o,$(GAMEC) $(OWN))
M68K    := $(patsubst %,$(BUILD)/$(OUT)/%.o,$(GAMEC) $(OWN) falcon)

all: $(BUILD)/pc/logic.exe $(BUILD)/$(OUT)/LOGIC.TOS

$(BUILD)/src/.done: prepare.py
	$(PYTHON) prepare.py $(SOURCE) $(BUILD)/src
	@touch $@

$(PC) $(M68K): $(BUILD)/src/.done maths.h walls.h logic.h Makefile

$(BUILD)/pc/%.o: $(BUILD)/src/%.c
	@mkdir -p $(@D)
	$(CC) -O2 -g $(FLAGS) -c -o $@ $<
$(BUILD)/pc/%.o: %.c
	@mkdir -p $(@D)
	$(CC) -O2 -g $(FLAGS) -c -o $@ $<
$(BUILD)/$(OUT)/%.o: $(BUILD)/src/%.c
	@mkdir -p $(@D)
	$(CROSS)gcc $(FALCON) $(FLAGS) -c -o $@ $<
$(BUILD)/$(OUT)/%.o: %.c
	@mkdir -p $(@D)
	$(CROSS)gcc $(FALCON) $(FLAGS) -c -o $@ $<
$(BUILD)/$(OUT)/%.o: %.S
	@mkdir -p $(@D)
	$(CROSS)gcc -m68030 -c -o $@ $<

$(patsubst %,$(BUILD)/src/%.c,$(GAMEC)): $(BUILD)/src/.done ;

$(BUILD)/pc/logic.exe: $(PC)
	$(CC) -o $@ $^
# where the compiler gets an address wrong (misread.py looks for it)
$(BUILD)/$(OUT)/ai.o: CAREFUL := -fno-auto-inc-dec

# the 68000's libraries: those for the 68020 and up want an FPU
$(BUILD)/$(OUT)/LOGIC.TOS: $(M68K)
	$(PYTHON) misread.py $(CROSS)objdump $^
	$(CROSS)gcc -m68000 -msoft-float -o $@ $^

run: all
	$(PYTHON) run.py --hatari $(HATARI) --tos $(TOS)

.PHONY: all run
