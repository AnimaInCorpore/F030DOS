/* The Tech Room's DSP program in the DSP of the neighbouring Hatari, without the
 * rest of the machine: work/ship_dsp.py builds this with Hatari's dsp_core.c,
 * dsp_cpu.c and dsp_disasm.c (GPL-2.0 or later) and calls it.
 *
 *     ship56 PROGRAM CASES [HOST [PROFILE]]
 *
 * PROGRAM: ship.bin.  CASES, longs: 1, how many, words to send; or 2, ship, two
 * angles and 147 * 170 pixels, 256 where there is none: what the last picture has
 * to be.  HOST: how many of the DSP's clocks the host takes for a word.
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

enum { W = 147, H = 170, LEFT = 3 };
static uint64_t clocks, at[65536], times[65536];
static int host = 32, deepest;
static void no_interrupt(int set) {}
static void one(void)
{
    uint16_t pc = dsp_core.pc;
    dsp56k_execute_instruction();
    clocks += dsp_core.instr_cycle; at[pc] += dsp_core.instr_cycle; times[pc]++;
    int sp = dsp_core.registers[DSP_REG_SP] & 63;
    if (sp > deepest) deepest = sp;
}
static void die(const char *why)
{
    printf("%s: %s pc %04x\n", why, said, dsp_core.pc);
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
static int late;
static uint32_t take(int wait)
{
    if (wait) until(1);
    else { pass(host); if (!(dsp_core.hostport[2] & 1)) late++; until(1); }
    uint32_t v = dsp_core_read_host(6) << 8;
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
int main(int argc, char **argv)
{
    long np, nc, i, bad = 0, n = 0;
    uint32_t *p = load(argv[1], &np, 3), *c = load(argv[2], &nc, 4);
    if (argc > 3) host = atoi(argv[3]);
    dsp_core_init(no_interrupt); dsp_core_reset();
    dsp_core.registers[DSP_REG_OMR] = 2;
    for (i = 0; i < 512; i++) dsp_core.ramint[2][i] = p[i];
    dsp_core.running = 1;
    until(1);
    if ((dsp_core_read_host(5) << 16 | take(1)) != 0x544945) die("it does not say what it is");
    for (; i < np; i++) send(p[i]);
    static int seen[H][W];
    uint64_t begin = 0, most = 0, all = 0, answered = 0;
    memset(at, 0, sizeof at); memset(times, 0, sizeof times);
    for (i = 0; i < nc;) {
        if (c[i] == 1) {
            long k = c[i + 1];
            begin = clocks;
            for (i += 2; k--; i++) send(c[i]);
            continue;
        }
        int words = 0;
        for (int y = 0; y < H; y++) {
            for (int x = 0; x < W; x++) seen[y][x] = 256;
            uint32_t v = take(1); int g = v >> 8, many = v & 255;
            if (!y) answered += clocks - begin;
            words++;
            if (g + many > 10) die("a line that is too long");
            for (; many--; g++) {
                uint32_t mask = take(1), plane[8];
                words++;
                if (mask) for (int k = 0; k < 8; k++, words++) plane[k] = take(0);
                for (int b = 0; b < 16; b++) if (mask >> 15 - b & 1) {
                    int x = 16 * g + b - LEFT, v = 0;
                    if (x < 0 || x >= W) die("a pixel outside the window");
                    for (int k = 0; k < 8; k++) v |= (plane[k] >> 15 - b & 1) << k;
                    seen[y][x] = v;
                }
            }
        }
        uint64_t took = clocks - begin;
        all += took; if (took > most) most = took;
        int wrong = 0, wx = 0, wy = 0;
        for (int y = H; y--;) for (int x = W; x--;) if (seen[y][x] != (int)c[i + 4 + y * W + x]) { wrong++; wx = x; wy = y; }
        n++;
        if (wrong && getenv("SHIP56_DIFF")) for (int y = 0, k = 0; y < H; y++) for (int x = 0; x < W; x++) {
            int is = c[i + 4 + y * W + x];
            if (seen[y][x] != is && k++ < atoi(getenv("SHIP56_DIFF"))) printf("%d,%d: %d for %d\n", x, y, seen[y][x], is);
        }
        if (wrong && ++bad <= 12) printf("ship %u, %04x %04x: %d pixels from %d,%d: %d for %d\n", c[i + 1], c[i + 2], c[i + 3], wrong, wx, wy, seen[wy][wx], c[i + 4 + wy * W + wx]);
        if (getenv("SHIP56_ALL")) printf("time %u %.2f %d\n", c[i + 1], took / 32085.0, words);
        i += 4 + W * H;
    }
    if (dsp_core.running == 0 || said[0]) printf("the DSP says: %s\n", said);
    printf("%ld of %ld pictures differ; mean %.2f ms, first word after %.2f, longest %.2f; %d words late; stack %d\n",
           bad, n, all / 32085.0 / n, answered / 32085.0 / n, most / 32085.0, late, deepest);
    if (argc > 4) {
        FILE *f = fopen(argv[4], "w");
        for (int a = 0; a < 65536; a++) if (times[a]) fprintf(f, "%04x %llu %llu\n", a, (unsigned long long)at[a], (unsigned long long)times[a]);
        fclose(f);
    }
    return bad || said[0] ? 1 : 0;
}
