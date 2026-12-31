# Descent flight demo: F030TREX's code-writing DSP renderer on level 1.
# Tools and two source files come from F030Arcade and F030TREX next to F030DOS.
TREX    ?= $(abspath ../../../../F030TREX)
ARCADE  ?= $(abspath ../../../../F030Arcade)
VASM    ?= $(ARCADE)/third_party/vasm/vasmm68k_mot
VLINK   ?= $(ARCADE)/third_party/vlink/vlink
ASM56K  ?= $(ARCADE)/third_party/asm56k
ifneq ($(filter MINGW% MSYS%,$(shell uname -s)),)
DOSBOX  ?= dosbox --noprimaryconf --set output=texture
HATARI  ?= $(ARCADE)/third_party/hatari/build-ucrt64/src/hatari.exe
else
DOSBOX  ?= /opt/homebrew/bin/dosbox
HATARI  ?= $(ARCADE)/third_party/hatari/build/src/hatari
endif
TOS     ?= $(ARCADE)/third_party/tos/tos402.img
PYTHON  ?= PYTHONDONTWRITEBYTECODE=1 python3

# another level of the disc: make show LEVEL=level11, in a folder of its own
LEVEL   ?= level01
ZOOM    ?= 2
BUILD   := ../build/flight$(patsubst %,_%,$(filter-out level01,$(LEVEL)))
RUN     := $(PYTHON) run.py
GAME    := ../build/game
ASM     := $(VASM) -quiet -Felf -m68030 -I$(TREX) -I$(BUILD)
LINK     = $(VLINK) $(1) $(BUILD)/ssi_dma.o -tos-fastload -b ataritos -s -e start -o $(2)

all: $(BUILD)/disk/FLIGHT.TOS $(BUILD)/disk/FLIGHT.DAT

$(GAME)/DESCENT.HOG $(GAME)/DESCENT.PIG:
	@mkdir -p $(GAME)
	rm -f $(GAME)/DESCENT.HOG $(GAME)/DESCENT.PIG
	$(PYTHON) ../tools/isols.py ../assets/DescentAnniversaryEdition.iso $(GAME) DESCENT/DESCENT.HOG DESCENT/DESCENT.PIG

$(BUILD)/FLIGHT.DAT: data.py ../tools/convert.py ../tools/scene.py ../tools/refrender.py $(GAME)/DESCENT.HOG $(GAME)/DESCENT.PIG
	@mkdir -p $(BUILD)
	$(PYTHON) data.py build $(GAME) $(BUILD) $(LEVEL)
$(BUILD)/disk/FLIGHT.DAT: $(BUILD)/FLIGHT.DAT
	@mkdir -p $(BUILD)/disk
	cp $< $@

$(BUILD)/flight_dsp.bin: dsp.asm data.py
	@mkdir -p $(BUILD)/dsp
	rm -f $(BUILD)/dsp/DSP.LOD $(BUILD)/dsp/DSP.CLD
	cp dsp.asm $(ASM56K)/ASM56000.EXE $(ASM56K)/CLDLOD.EXE $(ASM56K)/DOS4GW.EXE $(BUILD)/dsp/
	printf 'ASM56000.EXE -q -a -bdsp.cld -z -ldsp.lst dsp.asm > asm.txt\r\nCLDLOD.EXE dsp.cld > dsp.lod\r\nexit\r\n' > $(BUILD)/dsp/BUILD.BAT
	cd $(BUILD)/dsp && SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy $(DOSBOX) -exit BUILD.BAT >dosbox.log 2>&1
	@grep -q '^0 *Errors' $(BUILD)/dsp/DSP.LST || { grep -B3 '\*\*\*\*' $(BUILD)/dsp/DSP.LST; exit 1; }
	$(PYTHON) data.py dsp $(BUILD)/dsp/DSP.LOD $(BUILD)

# the sound DMA's claim and release are F030TREX's (read there, built here)
$(BUILD)/ssi_dma.o: $(TREX)/TREX/m68030/ssi_dma.s $(TREX)/src/xbios.s
	@mkdir -p $(BUILD)
	$(VASM) -quiet -Felf -m68030 -DTREX_SSI_TRACKS4 -I$(TREX) -o $@ $<

$(BUILD)/disk/FLIGHT.TOS: flight.s $(BUILD)/flight_dsp.bin $(BUILD)/ssi_dma.o
	@mkdir -p $(BUILD)/disk
	$(ASM) -o $(BUILD)/flight.o flight.s
	$(call LINK,$(BUILD)/flight.o,$@)
$(BUILD)/TEST.TOS: flight.s $(BUILD)/flight_dsp.bin $(BUILD)/ssi_dma.o
	$(ASM) -DTEST -o $(BUILD)/test.o flight.s
	$(call LINK,$(BUILD)/test.o,$@)

# pictures of the way, of the tour and of places all over against the reference,
# then somebody playing with the keys
check: all $(BUILD)/TEST.TOS
	$(RUN) check --build $(BUILD) --hatari $(HATARI) --tos $(TOS)
	$(RUN) robot --build $(BUILD) --hatari $(HATARI) --tos $(TOS)
# the benchmark's 300 pictures, timed
time: all $(BUILD)/TEST.TOS
	$(RUN) time --build $(BUILD) --hatari $(HATARI) --tos $(TOS)
# fly
show: all
	$(RUN) show --build $(BUILD) --zoom $(ZOOM) --hatari $(HATARI) --tos $(TOS)

.PHONY: all check time show
