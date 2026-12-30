# Descent level 1 fly-through benchmark for the Falcon030.
# The tools are F030Arcade's, and one source file is F030TREX's: both lie next to
# F030DOS; override as needed.
TREX    ?= $(abspath ../../../../F030TREX)
ARCADE  ?= $(abspath ../../../../F030Arcade)
VASM    ?= $(ARCADE)/third_party/vasm/vasmm68k_mot
VLINK   ?= $(ARCADE)/third_party/vlink/vlink
ASM56K  ?= $(ARCADE)/third_party/asm56k
# Windows, from an MSYS2 UCRT64 shell (which need not set OS)
ifneq ($(filter MINGW% MSYS%,$(shell uname -s)),)
DOSBOX  ?= dosbox --noprimaryconf --set output=texture
HATARI  ?= $(ARCADE)/third_party/hatari/build-ucrt64/src/hatari.exe
else
DOSBOX  ?= /opt/homebrew/bin/dosbox
HATARI  ?= $(ARCADE)/third_party/hatari/build/src/hatari
endif
TOS     ?= $(ARCADE)/third_party/tos/tos402.img
PYTHON  ?= PYTHONDONTWRITEBYTECODE=1 python3

BUILD   := ../build
DISK    := $(BUILD)/disk
GAME    := $(BUILD)/game

all: $(DISK)/BENCH.TOS $(DISK)/DSP.LOD data

data: $(DISK)/LEVEL.DSP
$(DISK)/LEVEL.DSP: ../tools/convert.py ../tools/scene.py $(GAME)/DESCENT.HOG $(GAME)/DESCENT.PIG
	$(PYTHON) ../tools/convert.py $(GAME)/DESCENT.HOG $(GAME)/DESCENT.PIG $(DISK)

$(GAME)/DESCENT.HOG $(GAME)/DESCENT.PIG:
	@mkdir -p $(GAME)
	rm -f $(GAME)/DESCENT.HOG $(GAME)/DESCENT.PIG
	$(PYTHON) ../tools/isols.py ../assets/DescentAnniversaryEdition.iso $(GAME) DESCENT/DESCENT.HOG DESCENT/DESCENT.PIG

# the sound DMA's claim and release are F030TREX's (read there, built here)
$(BUILD)/ssi_dma.o: $(TREX)/TREX/m68030/ssi_dma.s $(TREX)/src/xbios.s
	@mkdir -p $(BUILD)
	$(VASM) -quiet -Felf -m68030 -DTREX_SSI_TRACKS4 -I$(TREX) -o $@ $<

$(DISK)/BENCH.TOS: bench.s $(BUILD)/ssi_dma.o
	@mkdir -p $(BUILD) $(DISK)
	$(VASM) -quiet -Felf -m68030 -o $(BUILD)/bench.o bench.s
	$(VLINK) $(BUILD)/bench.o $(BUILD)/ssi_dma.o -tos-fastload -b ataritos -s -e start -o $@

$(DISK)/DSP.LOD: dsp.asm
	@mkdir -p $(BUILD)/dsp $(DISK)
	rm -f $(BUILD)/dsp/DSP.LOD $(BUILD)/dsp/DSP.CLD
	cp dsp.asm $(ASM56K)/ASM56000.EXE $(ASM56K)/CLDLOD.EXE $(ASM56K)/DOS4GW.EXE $(BUILD)/dsp/
	printf 'ASM56000.EXE -q -a -bdsp.cld -z -ldsp.lst dsp.asm > asm.txt\r\nCLDLOD.EXE dsp.cld > dsp.lod\r\nexit\r\n' > $(BUILD)/dsp/BUILD.BAT
	cd $(BUILD)/dsp && SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy $(DOSBOX) -exit BUILD.BAT >dosbox.log 2>&1
	@grep -q '^0 *Errors' $(BUILD)/dsp/DSP.LST || { grep -B3 '\*\*\*\*' $(BUILD)/dsp/DSP.LST; exit 1; }
	@# the program's memory is Y's, too: it must end below WORK, Y:$$0d00
	@awk '/^_DATA P 0040/{f=1;next} /^_/{f=0} f{n+=NF} END{if (64+n > 3328) {print "DSP program too long"; exit 1}}' $(BUILD)/dsp/DSP.LOD
	cp $(BUILD)/dsp/DSP.LOD $@

check: all
	$(PYTHON) run.py --check --hatari $(HATARI) --tos $(TOS)

run: all
	$(PYTHON) run.py --hatari $(HATARI) --tos $(TOS)

# the level as it is played, with the light that moves (needs what ../logic does)
fight: all
	$(MAKE) -C ../logic
	$(PYTHON) ../tools/light.py $(GAME) $(BUILD)/logic/pc/logic.exe $(DISK) $(BUILD)/fight
	cd ../logic && $(PYTHON) run.py --hatari $(HATARI) --tos $(TOS) --light $(BUILD)/fight/game
	$(PYTHON) fight.py --hatari $(HATARI) --tos $(TOS)

# all of it in one flight, in a window; SLOW=1: at the speed the game would have, 2: half
# of it (twice the pictures, the ship moves half as far in each), up to 4
SLOW ?= 2
show: all
	$(MAKE) -C ../logic
	$(PYTHON) ../tools/light.py $(GAME) $(BUILD)/logic/pc/logic.exe $(DISK) $(BUILD)/show --parts 1 --count 1200 --slow $(SLOW)
	cd ../logic && $(PYTHON) run.py --hatari $(HATARI) --tos $(TOS) --light $(BUILD)/show/game
	$(PYTHON) fight.py --hatari $(HATARI) --tos $(TOS) --show $(BUILD)/show/1_all --slow $(SLOW)

# the folder for a real Falcon, and its own runs tried here: what that leaves
# in build/falcon/expected is what `run.py --read` holds a Falcon's against
PACKAGE := $(BUILD)/falcon/DESCBNCH

falcon: all
	$(PYTHON) run.py --package $(PACKAGE)

rehearse: falcon
	$(PYTHON) run.py --rehearse $(PACKAGE) --hatari $(HATARI) --tos $(TOS)

.PHONY: all data check run fight show falcon rehearse
