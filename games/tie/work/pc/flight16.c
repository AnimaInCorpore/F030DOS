/* The flight's DSP program in the DSP of the neighbouring Hatari, without the rest of
 * the machine: work/flight16_dsp.py builds this with Hatari's dsp_core.c, dsp_cpu.c
 * and dsp_disasm.c (GPL-2.0 or later) and calls it.
 *
 *     flight16 PROGRAM CASES [HOST [PROFILE]]
 *
 * PROGRAM: flight16.bin.  CASES, longs: where in X the borders and the records of edges are; then
 * 1, how many, words to send; 4, a frame: the DSP
 * has to say that its edges have no room; or 3, a frame, how many pictures without
 * lines were left out - space may be missing then, and the borders are others -, how many
 * edges it has, how many answers, for each both surfaces - object, component, face - and 1 if the
 * second is nearer; both borders as they are afterwards; 320 * 189 pixels: 0 none,
 * else a kind << 24: 1 a colour, 2 from the back buffer, 3 and 4 a ramp << 16 and half
 * a shade, for which 3 may be one off.  HOST: how many
 * of the DSP's clocks the host takes for a word.
 * Target artefact: no DOS counterpart. */
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "dsp_core.h"
#include "dsp_cpu.h"
#include "log.h"

uint64_t LogTraceFlags; int ExceptionDebugMask; FILE *TraceFile;
static char said[256];
void DSP_SsiTransmit_SC1(void) {}
void DSP_SsiTransmit_SC2(uint32_t v) {}
void DebugUI(int reason) { if (!said[0]) sprintf(said, "stopped at %04x", dsp_core.pc); dsp_core.running = 0; }
void Log_Printf(LOGTYPE t, const char *f, ...) { va_list a; if (said[0]) return; va_start(a, f); vsnprintf(said, sizeof said, f, a); va_end(a); }
void Log_Trace(const char *f, ...) {}
void Log_ResetMsgRepeat(void) {}
_Bool Profile_DspAddressData(uint16_t a, float *p, uint64_t *n, uint64_t *c, uint16_t *d) { return 0; }

enum { W = 320, H = 189, END = 0xffff00, ASK = 0xfffe00, AGAIN = 0xfffd00 };
static uint64_t clocks, at[65536], times[65536];
static int host = 32, deepest, frame = -1, trail[64], trails;
static void no_interrupt(int set) {}
/* what was done since the last run of the picture, for FLIGHT56_TRACE="frame x y" */
typedef struct { uint32_t pc, r[64]; } step;
static step *steps; static long nsteps; static int want[3] = { -1 };
static void one(void)
{
    uint16_t pc = dsp_core.pc;
    if (steps && nsteps < 400000) { steps[nsteps].pc = pc; memcpy(steps[nsteps++].r, dsp_core.registers, 256); }
    if (pc != trail[(trails - 1) & 63]) trail[trails++ & 63] = pc;
    dsp56k_execute_instruction();
    clocks += dsp_core.instr_cycle; at[pc] += dsp_core.instr_cycle; times[pc]++;
    int sp = dsp_core.registers[DSP_REG_SP] & 63;
    if (sp > deepest) deepest = sp;
}
static void die(const char *why)
{
    printf("frame %d: %s %s pc %04x sp %d; before that", frame, why, said, dsp_core.pc, dsp_core.registers[DSP_REG_SP]);
    for (int i = 40; i; i--) printf(" %04x", trail[(trails - i) & 63]);
    printf("\nr");
    for (int i = 0; i < 8; i++) printf(" %04x", dsp_core.registers[DSP_REG_R0 + i]);
    printf("\n");
    exit(2);
}
static void until(int bit)
{
    uint64_t end = clocks + 40000000;
    while (!(dsp_core.hostport[2] & bit)) { if (clocks > end || !dsp_core.running) die(bit == 1 ? "no answer" : "nothing taken"); one(); }
}
static void pass(int n) { uint64_t end = clocks + n; while (clocks < end && dsp_core.running) one(); }
static void send(uint32_t v)
{
    until(2);
    dsp_core_write_host(5, v >> 16 & 255); dsp_core_write_host(6, v >> 8 & 255); dsp_core_write_host(7, v & 255);
}
static uint32_t take(void)
{
    pass(host); until(1);
    uint32_t v = dsp_core_read_host(5) << 16 | dsp_core_read_host(6) << 8;
    return v | dsp_core_read_host(7);
}
static uint32_t *load(const char *name, long *n, int width)
{
    FILE *f = fopen(name, "rb");
    if (!f) { printf("no %s\n", name); exit(2); }
    fseek(f, 0, SEEK_END); long size = ftell(f); rewind(f);
    uint8_t *b = malloc(size); if (fread(b, 1, size, f) != size) exit(2); fclose(f);
    uint32_t *w = malloc(size / width * 4);
    *n = size / width;
    for (long i = 0; i < *n; i++) w[i] = width == 3 ? b[3 * i] << 16 | b[3 * i + 1] << 8 | b[3 * i + 2] : ((uint32_t *)b)[i];
    return w;
}
static void trace(void)
{
    static const struct { const char *n; int r; } show[] = { { "x1", DSP_REG_X1 }, { "x0", DSP_REG_X0 }, { "y1", DSP_REG_Y1 }, { "y0", DSP_REG_Y0 },
        { "a2", DSP_REG_A2 }, { "a1", DSP_REG_A1 }, { "a0", DSP_REG_A0 }, { "b2", DSP_REG_B2 }, { "b1", DSP_REG_B1 }, { "b0", DSP_REG_B0 } };
    for (long i = 0; i < nsteps; i++) {
        printf("@%04x", steps[i].pc);
        for (int k = 0; k < 10; k++) if (!i || steps[i].r[show[k].r] != steps[i - 1].r[show[k].r]) printf(" %s=%x", show[k].n, steps[i].r[show[k].r]);
        for (int k = 0; k < 16; k++) if (!i || steps[i].r[DSP_REG_R0 + k] != steps[i - 1].r[DSP_REG_R0 + k]) printf(" %c%d=%x", k < 8 ? 'r' : 'n', k & 7, steps[i].r[DSP_REG_R0 + k]);
        printf("\n");
    }
    exit(0);
}
static uint32_t seen[H][W];
static int off, twice;
static void put(int place, int n, uint32_t c)
{
    for (; n--; place++) {
        if (place < 0 || place >= W * H) die("a pixel outside the window");
        uint32_t *p = &seen[place / W][place % W];
        if (*p) twice++;
        *p = c + 1;
    }
}
/* what a pixel is, as the cases have it: 0 right, 1 one shade off, 2 wrong */
static int judge(uint32_t is, uint32_t v)
{
    int kind = v >> 24, c = is - 1;
    if (!kind || !is) return kind || is ? 2 : 0;
    if (kind < 3) return c == (kind == 2 ? -2 : (int)(v & 0xffff)) ? 0 : 2;
    int d = c - (0x1000 + 32 * (v >> 16 & 255) + (v & 255));
    return !d ? 0 : kind == 3 && (d == 1 || d == -1) ? 1 : 2;
}
int main(int argc, char **argv)
{
    long np, nc, i, bad = 0, n = 0, one_off = 0, shaded = 0;
    uint32_t *p = load(argv[1], &np, 3), *c = load(argv[2], &nc, 4);
    if (getenv("FLIGHT56_TRACE") && sscanf(getenv("FLIGHT56_TRACE"), "%d %d %d", want, want + 1, want + 2) == 3) steps = malloc(400000 * sizeof *steps);
    int again = 0, more = 0, less = 0, borders = c[0], records = c[1];
    int all_of_it = getenv("FLIGHT56_ALL") != 0;
    if (argc > 3) host = atoi(argv[3]);
    dsp_core_init(no_interrupt); dsp_core_reset();
    dsp_core.registers[DSP_REG_OMR] = 2;
    for (i = 0; i < 512; i++) dsp_core.ramint[2][i] = p[i];
    dsp_core.running = 1;
    if (take() != 0x464c59) die("it does not say what it is");
    for (; i < np; i++) send(p[i]);
    uint64_t begin = 0, most = 0, all = 0, drawing = 0;
    memset(at, 0, sizeof at); memset(times, 0, sizeof times);
    for (i = 2; i < nc;) {
        if (c[i] == 1) {
            long k = c[i + 1];
            if (c[i + 2] == 0x800000) { begin = clocks; }       /* a picture begins */
            if (c[i + 2] == 0x800008 && getenv("FLIGHT56_EDGES")) {
                until(2); pass(2000);                           /* what the scan will find on each line */
                uint32_t *x = dsp_core.ramext + 0x4000, *y = dsp_core.ramext;
                for (int row = 0; row < H; row++) for (int r = x[0x740 + row]; r; r = x[r])
                    printf("  line %d + %d: x %.2f %+.3f light %d %+d rest %x %x; %x %x %x\n", row, y[r], ((int)(x[r + 2] << 8) >> 8) / 256.0,
                        ((int)(x[r + 1] << 8) >> 8) / 256.0, (int)(y[r + 2] << 8) >> 16, (int)(y[r + 1] << 8) >> 16, x[r + 3], y[r + 3], x[r + 4], y[r + 4], x[r + 5]);
            }
            for (i += 2; k--; i++) send(c[i]);
            continue;
        }
        frame = c[i + 1];
        if (c[i] == 4) {
            if (take() != AGAIN) die("it draws without room for the edges");
            i += 2; again++;
            continue;
        }
        int left = c[i + 2], edges = c[i + 3], answers = c[i + 4], words = 0, runs = 0, asked = 0;
        uint32_t *known = c + i + 5, *after = known + 7 * answers, *is = after + 2 * H;
        uint64_t set = clocks;
        memset(seen, 0, sizeof seen); twice = 0;
        for (;;) {
            uint32_t v = take(); words++;
            if (v == AGAIN) die("no room for the edges");
            if (v == END) { int d = (int)(take() - records) / 6 - edges; if (d > more) more = d; if (d < less) less = d; break; }
            if (v == ASK) {
                uint32_t q[6]; int k, best = -1;
                for (k = 0; k < 6; k++) q[k] = take();
                for (k = 0; k < answers; k++) {
                    if (!memcmp(q, known + 7 * k, 24)) best = known[7 * k + 6];
                    else if (!memcmp(q, known + 7 * k + 3, 12) && !memcmp(q + 3, known + 7 * k, 12)) best = !known[7 * k + 6];
                }
                if (best < 0) { printf("frame %d: which is nearer, %x %d %d or %x %d %d?\n", frame, q[0], q[1], q[2], q[3], q[4], q[5]); best = 0; bad++; }
                send(best); asked++;
                continue;
            }
            int pieces = v & 255, place = v >> 8, begins = place;
            runs++;
            if (!pieces) { put(place, take(), -2); words++; continue; }
            while (pieces--) {
                uint32_t w = take(); words++;
                put(place, w >> 16, w & 0xffff); place += w >> 16;
            }
            if (frame == want[0] && begins <= 320 * want[2] + want[1] && place > 320 * want[2] + want[1]) trace();
            nsteps = 0;
        }
        until(1 << 1);
        uint64_t took = clocks - begin;
        all += took; drawing += clocks - set; if (took > most) most = took;
        int wrong = 0, wx = 0, wy = 0, border = 0, close = 0;
        for (int y = H; y--;) for (int x = W; x--;) {
            int k = judge(seen[y][x], is[y * W + x]);
            if (is[y * W + x] >> 24 == 3) shaded++;
            if (k == 2 && left && !seen[y][x] && is[y * W + x] == 0x10000fb) k = 0;
            if (k == 2) { wrong++; wx = x; wy = y; } else close += k;
        }
        if (!left) for (int k = 0; k < 2 * H; k++) if (dsp_core.ramext[borders + (k < H ? k : k - H + 192) + 0x4000] != (after[k] & 0xffffff)) border++;
        one_off += close; n++;
        if (all_of_it || wrong || border || twice) {
            if (wrong || border || twice) bad++;
            if (all_of_it || bad <= 12) printf("frame %d: %d wrong, first %d,%d: %x for %x; %d borders, %d twice, %d one off; %.2f ms and %.2f, %d runs, %d words, asked %d\n",
                frame, wrong, wx, wy, seen[wy][wx], is[wy * W + wx], border, twice, close, (set - begin) / 32085.0, (clocks - set) / 32085.0, runs, words, asked);
        }
        if (border && getenv("FLIGHT56_DIFF")) for (int k = 0; k < 2 * H; k++) {
            uint32_t v = dsp_core.ramext[borders + (k < H ? k : k - H + 192) + 0x4000];
            if (v != (after[k] & 0xffffff)) printf("  %s border of line %d: %x for %x\n", k < H ? "left" : "right", k % H, v, after[k]);
        }
        if (getenv("FLIGHT56_SURFACES")) for (int k = atoi(getenv("FLIGHT56_SURFACES")); k < (int)dsp_core.ramint[0][0x1d]; k += 7)
            printf("  surface %x %d\n", dsp_core.ramext[0x4000 + k + 1], dsp_core.ramext[0x4000 + k + 6]);
        if (wrong && getenv("FLIGHT56_DIFF")) for (int y = 0, k = 0; y < H; y++) for (int x = 0; x < W; x++)
            if (judge(seen[y][x], is[y * W + x]) == 2 && k++ < atoi(getenv("FLIGHT56_DIFF"))) printf("  %d,%d: %x for %x\n", x, y, seen[y][x], is[y * W + x]);
        i = is + W * H - c;
    }
    if (dsp_core.running == 0 || said[0]) printf("the DSP says: %s\n", said);
    printf("%ld of %ld pictures differ; %.2f %% of shaded pixels one off; mean %.2f ms, the scan %.2f of it, longest %.2f; stack %d; %d to %d edges more than in DOS; %d frames without room\n",
           bad, n, 100.0 * one_off / (shaded ? shaded : 1), all / 32085.0 / n, drawing / 32085.0 / n, most / 32085.0, deepest, less, more, again);
    if (argc > 4) {
        FILE *f = fopen(argv[4], "w");
        for (int a = 0; a < 65536; a++) if (times[a]) fprintf(f, "%04x %llu %llu\n", a, (unsigned long long)at[a], (unsigned long long)times[a]);
        fclose(f);
    }
    return bad || said[0] ? 1 : 0;
}
