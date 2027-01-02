// What the synthesizer in the DSP (rt/falcon/synth.asm) has to give: F030OPL2's host reference with the chip's register
// writes, in periods as the 68030 makes them, at half the rate.  translate/synth.py builds it with the neighbouring
// checkout's opl-practical.h, GPL-3.0.  Target artefact: no DOS counterpart.
//
//     opl WRITES CASES EVENTS        WRITES: three longs each: sample, register, value
//     CASES: for each period: how many events, two words each as the DSP gets them, 384 samples of 16 bits
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <vector>
#include "opl-practical-tables.h"
// An envelope that a key-off within a block has set below zero can stay there if its rate becomes lower with the next
// event: F030OPL2 then looks in front of its table.  Here that is no attenuation, like zero; opl.py has the same.
static struct { int32_t operator[](int i) const { return (int32_t)kOplGain[i < 0 ? 0 : i]; } } floored;
#define kOplGain floored
#include "opl-practical.h"
namespace P = OplPractical;
enum { PERIOD = 768, TAPS = 10 };

struct Pending : P::Sink {
    std::vector<P::Event> e;
    bool fresh = false;
    void write(uint32_t frame, uint16_t address, int32_t value) override { if (!fresh) e.push_back(P::Event{frame, address, value}); }
};
static void put(FILE *f, uint32_t v) { v &= 0xFFFFFF; fwrite(&v, 4, 1, f); }

// the same word where opl.py has put it
static uint32_t place(uint16_t a) {
    if (a >= 0x900) return a - 0x900 + 0x640;
    return a == 0x30 ? 0x2F : a;
}
static int32_t content(uint16_t a, int32_t v) {
    static const int32_t waves[4] = {0x2A40, 0x3040, 0x2E40, 0x3440};
    return a >= 0x400 && a < 0x900 && a % 32 == P::OP_WFBASE ? waves[v - 0x1000 >> 10] : v;
}
// as the DSP rounds: to the even one in the middle
static int64_t rounded(int64_t v) { int64_t r = v + 0x800000; if (!(r & 0xFFFFFF)) r &= ~0x1000000LL; return r >> 24; }

int main(int argc, char **argv) {
    if (argc != 4) return 2;
    const unsigned most = atoi(argv[3]);
    FILE *in = fopen(argv[1], "rb"), *out = fopen(argv[2], "wb");
    std::vector<int32_t> w;
    for (int32_t v; fread(&v, 4, 1, in) == 1;) w.push_back(v);
    static P::Decoder d; static P::Chip chip; static int32_t pcm[PERIOD + TAPS];
    Pending p;
    P::reset(&chip, 9);
    p.fresh = true; d.reset(&p, 9, 0); p.fresh = false;
    size_t at = 0; unsigned crowded = 0;
    for (uint32_t start = 0; at < w.size() || !p.e.empty(); start += PERIOD) {
        for (; at < w.size() && w[at] < (int64_t)start + PERIOD; at += 3)
            if (w[at + 1] >= 0) d.write(w[at], w[at + 1], w[at + 2]);
        d.flush();
        std::vector<P::Event> now, kept;
        for (auto &e : p.e) {
            bool due = e.frame < start + PERIOD;
            if (due && now.size() < most) { e.frame = e.frame < start ? 0 : e.frame - start; now.push_back(e); }
            else { kept.push_back(e); crowded += due; }
        }
        // a key and its trigger are one write of the chip: both now, or both later
        if (now.size() == most && !kept.empty() && kept[0].address >= P::kOpBase && kept[0].address % 32 == P::OP_TRIG && kept[0].address < 0x900) {
            kept.insert(kept.begin(), now.back()); now.pop_back();
            kept[0].frame += start;
        }
        p.e = kept;
        put(out, now.size());
        for (auto &e : now) { put(out, e.frame << 12 | place(e.address)); put(out, content(e.address, e.value)); }
        size_t k = 0;
        for (uint32_t block = 0; block < PERIOD; block += P::kBlockFrames) {
            const uint32_t limit = block + P::kBlockFrames;
            for (uint32_t f = block; f < limit;) {
                for (; k < now.size() && now[k].frame <= f; k++) P::poke(&chip, now[k].address, now[k].value);
                const uint32_t until = k < now.size() && now[k].frame < limit ? now[k].frame : limit;
                int32_t right[P::kBlockFrames];
                P::renderSpanStereo(&chip, nullptr, pcm + TAPS + f, right, until - f, f == block);
                for (uint32_t i = f; i < until; i++) pcm[TAPS + i] = P::clamp24(2 * (int64_t)pcm[TAPS + i]);      // the music has half of the range
                f = until;
            }
        }
        for (int i = 0; i < PERIOD / 2; i++) {
            static const int64_t taps[TAPS + 1] = {3, 0, -25, 0, 150, 256, 150, 0, -25, 0, 3};
            int64_t sum = 0;
            for (int j = 0; j <= TAPS; j++) sum += (int64_t)pcm[2 * i + j] * (taps[j] << 14) * 2;
            put(out, rounded((int64_t)P::clamp24(rounded(sum)) * 0x4000 * 2));
        }
        memmove(pcm, pcm + PERIOD, sizeof pcm[0] * TAPS);
    }
    fclose(out);
    printf("%u events were a period late\n", crowded);
    return 0;
}
