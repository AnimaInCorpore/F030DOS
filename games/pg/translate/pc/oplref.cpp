/* What the music sounds like on an Ad Lib: a log of register writes through F030OPL2's exact model of the chip
 * (tools/opl/opl-kernel.h there, GPL-3.0; it is only used for this test).  compare.py builds and runs it.
 *     oplref WRITES.bin SOUND.raw      WRITES: three longs each, sample of 49716 a second, register, value;
 *                                      the last with register -1 is the end.  SOUND: 16 bits, one channel
 * Target artefact: no DOS counterpart. */
#include <stdio.h>
#include "opl-kernel.h"

int main(int argc, char **argv) {
    FILE *in = argc == 3 ? fopen(argv[1], "rb") : 0, *out = in ? fopen(argv[2], "wb") : 0;
    if (!out) return 1;
    static OplKernel::Chip chip;
    OplKernel::reset(&chip, 9);
    int32_t w[3], now = 0;
    while (fread(w, 4, 3, in) == 3) {
        for (; now < w[0]; now++) {
            int16_t l, r;
            OplKernel::generate(&chip, &l, &r);
            fwrite(&l, 2, 1, out);
        }
        if (w[1] < 0) break;
        OplKernel::writeRegister(&chip, (uint16_t)w[1], (uint8_t)w[2]);
    }
    return fclose(out) != 0;
}
