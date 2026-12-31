# Audio: the game's files, its drivers and what became of them

Status: `RESOLVED` for the shipped setting, Sound Blaster with FM music: on the Falcon the game's own two drivers run translated, the
music on F030OPL2's synthesizer. How, and what was compared, is in [translation.md](translation.md#sound). `TBD` for every other card.
Measured 2026-12-31 on the reference PC of `translate/` with the unpatched files.

## Files (unpatched base tree)

| Item | Files |
|---|---|
| Music | 18 Miles XMIDI files, `game/SOUND/ST1_GR1.XMI` .. `ST9_GR4.XMI`: nine songs in two arrangements. The game adds the ending by the word at +0x32 of its settings (`0x69C47`); with the FM driver it is `GR1` |
| Repeats | songs 1, 5 and 6 have one pair of the XMIDI controllers 116 and 117 (a loop and its end), the others no controller from 110 to 120 |
| Timbres | `game/EXE/STDPATCH.AD`, 4,662 bytes, a Miles library for FM: header entries `{patch u8, bank u8, offset u32}`. `GM1.BNK` and `GM2.BNK` (23,907 and 24,273 bytes) are for other cards |
| Effects and speech | `game/SOUND/`: 10 `*.VOC` and 15 `*.WAR`. **Both are Creative Voice files**, 8 bits, 22 at 10,989 Hz (time constant 0xA5) and 3 at 8,000 Hz (0x83) |
| Drivers | Miles AIL32 `.DLL`s, LX files of one object: `A32SBFM.DLL` (FM music) and `A32SBDG.DLL` (effects) are the shipped choice |

## `SOUND.CFG`

59 bytes, written by the game's `SOUND.EXE`: ten bytes for music and ten for effects (port, IRQ, DMA, type), the two switches at +0x14, then the
drivers' names. In the byte at +0x14 bit 0 is set when effects are wanted, and bit 3 when there is to be no music: 1 is both and as shipped, 0 music only, 9 effects only, 8 neither.

## At run time

- The library's timer interrupt (`0x651F3`) keeps 17 slots with a period in microseconds each. The last one stands for the PC's own clock: 18.2 times a
  second it calls the old INT 8. With sound the game's timer runs at 120 interrupts a second, without at 100.
- The FM driver writes a register at `+0x13B6`: port 0x228 or 0x388, a wait, the value, a longer wait.
- The effects' driver plays blocks of up to 9,000 bytes from two buffers in DOS memory by DMA, one command 0x14 each, and gives the next one at the card's interrupt.
- **Speech lasts as long as the picture beside it.** After the credits `016.WAR` is fed once for each picture of an animation without any wait, and
  stopped after the last one. A fast PC goes on after half a second; the Falcon and the reference PC slowed down to 1.6 million instructions a second play seconds of it.

## Open

- Other cards: Roland MT-32, General MIDI, Gravis, Pro Audio Spectrum, Tandy, the PC's speaker.
- F030OPL2 is not exact to the chip: envelopes and vibrato go in steps of 32 frames. It has never been compared with a real OPL2, and neither has this port.
