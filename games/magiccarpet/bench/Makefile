# Magic Carpet's landscape drawn by code that the DSP writes: a measurement.
# Tools and two source files come from F030Arcade and F030TREX next to F030DOS.
TREX    ?= $(abspath ../../../../F030TREX)
ARCADE  ?= $(abspath ../../../../F030Arcade)
VASM    ?= $(ARCADE)/third_party/vasm/vasmm68k_mot
VLINK   ?= $(ARCADE)/third_party/vlink/vlink
ASM56K  ?= $(ARCADE)/third_party/asm56k
DOSBOX  ?= /opt/homebrew/bin/dosbox
# the level is recorded over its HTTP interface: 0.83 or later
STAGING ?= $(DOSBOX)
HATARI  ?= $(ARCADE)/third_party/hatari/build/src/hatari
TOS     ?= $(ARCADE)/third_party/tos/tos402.img
PYTHON  ?= PYTHONDONTWRITEBYTECODE=1 python3

DISC    ?= ../assets/Magic Carpet (1994)(Electronic Arts).iso
LEVEL   ?= 1
ZOOM    ?= 2
BUILD   := ../build/land$(LEVEL)
GAME    := ../game/cd1994
RUN     := $(PYTHON) run.py --build $(BUILD) --hatari $(HATARI) --tos $(TOS)
ASM     := $(VASM) -quiet -Felf -m68030 -I$(TREX) -I$(BUILD)
LINK     = $(VLINK) $(1) $(BUILD)/ssi_dma.o -tos-fastload -b ataritos -s -e start -o $(2)

all: $(BUILD)/disk/LAND.TOS $(BUILD)/disk/LAND.DAT

$(GAME)/CARPET.EXE:
	$(PYTHON) data.py unpack "$(DISC)" $(GAME)
$(BUILD)/level.mem: $(GAME)/CARPET.EXE
	$(PYTHON) data.py record $(STAGING) "$(DISC)" $(GAME) $(BUILD) $(LEVEL)
$(BUILD)/LAND.DAT: data.py land.py $(BUILD)/level.mem
	$(PYTHON) data.py build $(BUILD)
$(BUILD)/disk/LAND.DAT: $(BUILD)/LAND.DAT
	@mkdir -p $(BUILD)/disk
	cp $< $@

$(BUILD)/land_dsp.bin: dsp.asm data.py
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

$(BUILD)/disk/LAND.TOS: land.s $(BUILD)/land_dsp.bin $(BUILD)/ssi_dma.o
	@mkdir -p $(BUILD)/disk
	$(ASM) -o $(BUILD)/land.o land.s
	$(call LINK,$(BUILD)/land.o,$@)
$(BUILD)/TEST.TOS: land.s $(BUILD)/land_dsp.bin $(BUILD)/ssi_dma.o
	$(ASM) -DTEST -o $(BUILD)/test.o land.s
	$(call LINK,$(BUILD)/test.o,$@)

# the model against the original's screen, then the Falcon's pictures against the model
check: all $(BUILD)/TEST.TOS
	$(RUN) check
# 300 pictures of a flight, timed
time: all $(BUILD)/TEST.TOS
	$(RUN) time
show: all
	$(RUN) --zoom $(ZOOM) show

.PHONY: all check time show
