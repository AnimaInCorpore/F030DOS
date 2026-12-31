/* The DSP program for the CD's whole pictures in the DSP of the neighbouring Hatari,
 * without the rest of the machine: work/stream_dsp.py builds this with Hatari's
 * dsp_core.c, dsp_cpu.c and dsp_disasm.c (GPL-2.0 or later) and calls it.
 *
 *     stream56 PROGRAM CASES [HOST [ROW [PROFILE]]]
 *
 * PROGRAM: stream.bin.  CASES: see work/stream_dsp.mjs.  HOST: how many of the DSP's
 * clocks the host takes for a word; ROW: for the planes of sixteen
 * pixels, to write eight that come in planes, for a tile, and to write sixteen that come
 * in planes, as 410,108,340,48.  Target artefact: no DOS counterpart. */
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

enum { W = 320, H = 200, CHUNK = 128, TAIL = 144 };
static uint64_t clocks, at[65536], times[65536];
static int host = 34, row, half, tile, whole, deepest, late, full, picture;
static uint8_t page[H][W];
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
    printf("picture %d: %s: %s pc %04x\n", picture, why, said, dsp_core.pc);
    exit(2);
}
static int flags(void) { return dsp_core.hostport[2]; }
static void until(int bit)
{
    uint64_t end = clocks + 4000000;
    while (!(flags() & bit)) { if (clocks > end || !dsp_core.running) die(bit == 1 ? "no answer" : "nothing taken"); one(); }
}
static void pass(int n) { uint64_t end = clocks + n; while (clocks < end && dsp_core.running) one(); }
static void put(uint32_t v)
{
    dsp_core_write_host(5, v >> 16 & 255); dsp_core_write_host(6, v >> 8 & 255); dsp_core_write_host(7, v & 255);
}
static uint32_t get(void) { uint32_t v = dsp_core_read_host(6) << 8; return v | dsp_core_read_host(7); }
static uint32_t take(void)
{
    pass(host);
    if (!(flags() & 1)) { late++; until(1); }
    return get();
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
static uint32_t size;
static uint8_t *data;
static int sent, in;
static uint64_t idle;
static void feed(void)
{
    in = flags() & 16;
    for (int k = 0; k < CHUNK; k++) {
        uint32_t o = 2 * (sent * CHUNK + k), a = o < size ? data[o] : 0, b = o + 1 < size ? data[o + 1] : 0;
        pass(host);
        if (!(flags() & 2)) { full++; until(2); }
        dsp_core_write_host(6, a); dsp_core_write_host(7, b);
    }
    sent++;
    idle = clocks;
}
int main(int argc, char **argv)
{
    long np, nc, i, bad = 0;
    uint32_t *p = load(argv[1], &np, 3), *c = load(argv[2], &nc, 4);
    if (argc > 3) host = atoi(argv[3]);
    if (argc > 4) sscanf(argv[4], "%d,%d,%d,%d", &row, &half, &tile, &whole);
    dsp_core_init(no_interrupt); dsp_core_reset();
    dsp_core.registers[DSP_REG_OMR] = 2;
    for (i = 0; i < 512; i++) dsp_core.ramint[2][i] = p[i];
    dsp_core.running = 1;
    until(1);
    if ((dsp_core_read_host(5) << 16 | get()) != 0x544945) die("it does not say what it is");
    for (; i < np; i++) { until(2); put(p[i]); }
    until(2); put(0);
    in = flags() & 16;
    int out = flags() & 8, count = *c++, words = 0;
    pass(200000);
    memset(at, 0, sizeof at); memset(times, 0, sizeof times);
    uint64_t all = 0, most = 0; int which = 0, waits = 0;
    for (picture = 0; picture < count; picture++) {
        size = *c++;
        data = (uint8_t *)c;
        c += size + 3 >> 2;
        int chunks = (size + TAIL + 2 * CHUNK - 1) / (2 * CHUNK), end = 0;
        sent = 0;
        uint64_t begin = idle = clocks;
        while (!end) {
            if ((flags() & 16) != in && sent < chunks) feed();
            else if ((flags() & 8) != out) {
                out = flags() & 8;
                take(); take();
                words += 2;
              for (;;) {
                uint32_t where = take();
                words++;
                if (where == 0xfffe) break;
                if (end) die("a tile behind the end");
                if (where == 0xffff) { end = 1; continue; }
                if ((flags() & 16) != in && sent < chunks) feed();
                int planes = where & 1;
                where &= ~1u;
                if (where >= H * W || where % 16 || where / 320 % 8) die("a tile that is none");
                uint32_t mask = take();
                words++;
                if (!mask) die("no lines");
                pass(tile);
                for (int y = where / 320, x = where % 320, n = 0; n < 8; n++, y++) {
                    int left = mask >> n & 1, right = mask >> 8 + n & 1;
                    if (left && right && !planes) {
                        for (int k = 0; k < 8; k++, words++) {
                            uint32_t v = take();
                            page[y][x + k] = v >> 8;
                            page[y][x + 8 + k] = v;
                        }
                        pass(row);
                    } else if (left && right) {
                        uint32_t v[8];
                        for (int k = 0; k < 8; k++, words++) v[k] = take();
                        for (int b = 0; b < 16; b++) {
                            int c = 0;
                            for (int k = 0; k < 8; k++) c |= (v[k] >> 15 - b & 1) << k;
                            page[y][x + b] = c;
                        }
                        pass(whole);
                    } else for (int side = 0; side < 2; side++) if (side ? right : left) {
                        uint8_t plane[8];
                        for (int k = 0; k < 8; k += 2, words++) { uint32_t v = take(); plane[k] = v >> 8; plane[k + 1] = v; }
                        for (int b = 0; b < 8; b++) {
                            int v = 0;
                            for (int k = 0; k < 8; k++) v |= (plane[k] >> 7 - b & 1) << k;
                            page[y][x + 8 * side + b] = v;
                        }
                        pass(half);
                    }
                }
              }
                idle = clocks;
            } else {
                one();
                waits += dsp_core.instr_cycle;
                if (clocks > idle + 4000000 || !dsp_core.running) die("nothing comes");
            }
        }
        if (sent != chunks) die("it did not take all bytes");
        uint64_t took = clocks - begin;
        all += took; if (took > most) most = took, which = picture;
        int wrong = 0, first = -1;
        for (int t = 0; t < 500; t++) {
            uint32_t h = 0x811C9DC5;
            for (int k = 0; k < 128; k++) h = (h ^ page[t / 20 * 8 + k / 16][t % 20 * 16 + k % 16]) * 0x01000193u;
            if (h != c[t]) { if (!wrong++) first = t; }
        }
        c += 500;
        if (wrong && ++bad <= 5) printf("picture %d: %d tiles wrong, the first at %d,%d\n", picture, wrong, first % 20 * 16, first / 20 * 8);
        if (getenv("STREAM56_ALL")) printf("time %d %.2f %u\n", picture, took / 32085.0, size);
    }
    if (dsp_core.running == 0 || said[0]) printf("the DSP says: %s\n", said);
    printf("%ld of %d pictures wrong; mean %.1f ms, longest %.1f (%d), %.0f %% of it waiting; %d words each, %d late, %d too early; stack %d",
           bad, count, all / 32085.0 / count, most / 32085.0, which, 100.0 * waits / all, words / count, late, full, deepest);
    if (argc > 5) {
        FILE *f = fopen(argv[5], "w");
        for (int a = 0; a < 65536; a++) if (times[a]) fprintf(f, "%04x %llu %llu\n", a, (unsigned long long)at[a], (unsigned long long)times[a]);
        fclose(f);
    }
    return bad || said[0] ? 1 : 0;
}
