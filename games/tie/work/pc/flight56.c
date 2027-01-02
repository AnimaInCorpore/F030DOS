/* The flight's DSP program in the DSP of the neighbouring Hatari, without the rest
 * of the machine: work/flight_dsp.py builds this with Hatari's dsp_core.c, dsp_cpu.c
 * and dsp_disasm.c (GPL-2.0 or later) and calls it.
 *
 *     flight56 PROGRAM CASES [READ [WRITE [PROFILE]]]
 *
 * PROGRAM: flight.bin.  CASES: what work/flight_dsp.mjs writes.  READ, WRITE: how many
 * of the DSP's clocks the host takes for a word.  PROFILE: address, clocks, times.
 * Environment, to look for mistakes: FLIGHT56_ALL, each picture's time; FLIGHT56_DIFF,
 * so many pixels of each picture that differs; FLIGHT56_OUT, a file for all pixels,
 * what is and what should be; FLIGHT56_PICTURES, only so many; FLIGHT56_WATCH, an address:
 * the registers whenever it is reached, and FLIGHT56_SHOW, x:20,y:77: these words too;
 * FLIGHT56_STOP: at which time to stop there; FLIGHT56_GUARD: stop when this word of the
 * program changes; FLIGHT56_DUMP=pc,from,to,file: L memory whenever it comes there;
 * FLIGHT56_PINGS; FLIGHT56_SOUND: the synthesizer's periods, as translate/synth.py makes
 * them: as many as 15.6 ms have gone by go between two pictures, those that are left at the end; FLIGHT56_NEXT: a
 * program without it that takes PROGRAM's place as in the game when the resolution changes, after twenty of them.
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

enum { MOST_W = 640, MOST_H = 480, SPACE = 0xFB, MS = 32085, CODES = 0x1200, SAME = 92 };   /* SAME: the clocks that the host takes for a group of one colour */
static uint64_t clocks, at[65536], times[65536];
static long groups, same;
static int reads = 34, writes = 26, deepest;
static int watch = -1, stop;
static uint16_t trail[64]; static unsigned trailed;
static void no_interrupt(int set) {}
static void die(const char *why);
static uint32_t own[0x8000]; static int guard = -1;       /* the program as it was */
static int dump_at = -1, dump_from, dump_to; static FILE *dump_file;
static void one(void)
{
    uint16_t pc = dsp_core.pc;
    trail[trailed++ & 63] = pc;
    if (pc == watch) {
        static int came; if (++came == stop) die("watched");
        printf("%04x: isr %02x hsr %02x", pc, dsp_core.hostport[2], dsp_core.periph[DSP_SPACE_X][DSP_HOST_HSR]);
        for (int i = 0; i < 8; i++) printf(" r%d=%04x", i, dsp_core.registers[DSP_REG_R0 + i]);
        for (int i = 0; i < 4; i++) printf(" %s=%06x", (char *[]){"x0", "x1", "y0", "y1"}[i], dsp_core.registers[(int[]){DSP_REG_X0, DSP_REG_X1, DSP_REG_Y0, DSP_REG_Y1}[i]]);
        printf(" a=%02x:%06x:%06x b=%02x:%06x:%06x", dsp_core.registers[DSP_REG_A2], dsp_core.registers[DSP_REG_A1], dsp_core.registers[DSP_REG_A0], dsp_core.registers[DSP_REG_B2], dsp_core.registers[DSP_REG_B1], dsp_core.registers[DSP_REG_B0]);
        if (getenv("FLIGHT56_SHOW")) for (char *e = getenv("FLIGHT56_SHOW"); *e;) { int sp = *e++ == 'y', w = strtol(e + 1, &e, 16); if (*e) e++; printf(" %c:%04x=%06x", "xy"[sp], w, w < 256 ? dsp_core.ramint[sp][w] : dsp_core.ramext[sp ? w : w + 0x4000]); }
        printf("\n");
    }
    if (pc == dump_at) for (int a = dump_from; a < dump_to; a++) { uint32_t two[2] = {a < 256 ? dsp_core.ramint[0][a] : dsp_core.ramext[a + 0x4000], a < 256 ? dsp_core.ramint[1][a] : dsp_core.ramext[a]}; fwrite(two, 4, 2, dump_file); }
    dsp56k_execute_instruction();
    if (guard >= 0 && dsp_core.ramext[guard] != own[guard]) { dsp_core.pc = pc; die("it writes into itself"); }
    if (said[0]) die("stopped");
    clocks += dsp_core.instr_cycle; at[pc] += dsp_core.instr_cycle; times[pc]++;
    int sp = dsp_core.registers[DSP_REG_SP] & 63;
    if (sp > deepest) deepest = sp;
}
static int64_t frame = -1;
static uint64_t sent, asked[64], answered; static unsigned first, last;
static void die(const char *why)
{
    printf("[%llu sent, %llu answered, pings %u %u] ", (unsigned long long)sent, (unsigned long long)answered, first, last);
    printf("frame %lld: %s: %s pc %04x sp %x, came by", (long long)frame, why, said, dsp_core.pc, dsp_core.registers[DSP_REG_SP]);
    uint16_t last = 0;
    for (int i = 0; i < 64; i++) { uint16_t a = trail[trailed + i & 63]; if (a != (uint16_t)(last + 1)) printf(" %04x", a); last = a; }
    for (int i = 0; i < 8; i++) printf(" r%d=%04x", i, dsp_core.registers[DSP_REG_R0 + i]);
    printf("\n");
    for (int i = 0x200, k = 0; i < 0x4000 && k < 4; i++) if (own[i] && dsp_core.ramext[i] != own[i]) k++, printf("P:%04x is %06x, was %06x\n", i, dsp_core.ramext[i], own[i]);
    exit(2);
}
static void until(int bit)
{
    uint64_t end = clocks + 40000000;
    while (!(dsp_core.hostport[2] & bit)) { if (clocks > end || !dsp_core.running) die(bit == 1 ? "no answer" : "nothing taken"); one(); }
}
static void pass(int n) { uint64_t end = clocks + n; while (clocks < end && dsp_core.running) one(); }
static uint32_t word(void) { until(1); uint32_t v = dsp_core_read_host(5) << 16; v |= dsp_core_read_host(6) << 8; return v | dsp_core_read_host(7); }
static uint32_t take(void) { pass(reads); return word(); }

/* what is on its way to the DSP: as many words as have been sent since the last question that it has answered */
static uint32_t *sound; static long sounds, sound_at; static int due_from[64];     /* 0: the answer to a ping, or the samples from there on */
static uint64_t sound_time; static long periods, periods_bad, slowest;
static void heard(void);
static void send(uint32_t v);
static void played(int from)
{
    int k = 0, wrong = 0;
    for (; k < 384; k++) { uint32_t v = take(); if (v != sound[from + k] && wrong++ < (getenv("FLIGHT56_DIFF") ? atoi(getenv("FLIGHT56_DIFF")) : 1) && periods_bad < 6) printf("period %ld, sample %d: %06x for %06x\n", periods, k, v, sound[from + k]); }
    periods++; periods_bad += wrong != 0;
}
static void play(void)
{
    if (sound_at >= sounds) return;
    long k = sound[sound_at++];
    send(15); send(k);
    for (k *= 2; k--;) send(sound[sound_at++]);
    due_from[last & 63] = sound_at; asked[last++ & 63] = sent;
    sound_at += 384;
}
static void heard(void) { int from = due_from[first & 63]; due_from[first & 63] = 0; if (from) { answered = asked[first & 63]; played(from); first++; return; } if (getenv("FLIGHT56_PINGS")) printf("heard %u at sent %llu, r6 %04x r7 %04x\n", first, (unsigned long long)sent, dsp_core.registers[DSP_REG_R6], dsp_core.registers[DSP_REG_R7]); if (word()) die("not the answer to a ping"); answered = asked[first++ & 63]; }
static void send(uint32_t v)
{
    pass(writes);
    while (first != last && (dsp_core.hostport[2] & 1 || sent - answered >= 1000)) heard();
    until(2);
    dsp_core_write_host(5, v >> 16 & 255); dsp_core_write_host(6, v >> 8 & 255); dsp_core_write_host(7, v & 255);
    sent++;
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
    long np, nc, i, bad = 0, n = 0, over = 0;
    uint32_t *p = load(argv[1], &np, 3), *c = load(argv[2], &nc, 4);
    if (argc > 3) reads = atoi(argv[3]);
    if (argc > 4) writes = atoi(argv[4]);
    if (getenv("FLIGHT56_STOP")) stop = atoi(getenv("FLIGHT56_STOP"));
    if (getenv("FLIGHT56_WATCH")) watch = strtol(getenv("FLIGHT56_WATCH"), 0, 16);
    if (getenv("FLIGHT56_DUMP")) { static char name[200]; sscanf(getenv("FLIGHT56_DUMP"), "%x,%x,%x,%199s", &dump_at, &dump_from, &dump_to, name); dump_file = fopen(name, "wb"); }
    int diff = getenv("FLIGHT56_DIFF") ? atoi(getenv("FLIGHT56_DIFF")) : 0;
    dsp_core_init(no_interrupt); dsp_core_reset();
    dsp_core.registers[DSP_REG_OMR] = 2;
    for (i = 0; i < 512; i++) dsp_core.ramint[2][i] = p[i];
    dsp_core.running = 1;
    if (word() != 0x544945) die("it does not say what it is");
    while (i < np) send(p[i++]);          /* the rest of the program, blocks that it takes itself */
    send(0);
    pass(200);
    for (long k = 512; k < np;) {
        if (p[k + 1] == 2) for (uint32_t j = 0; j < p[k]; j++) own[p[k + 2] + j] = p[k + 3 + j];
        k += 3 + p[k];
    }
    if (getenv("FLIGHT56_GUARD")) guard = strtol(getenv("FLIGHT56_GUARD"), 0, 16);
    sent = 0;
    if (getenv("FLIGHT56_SOUND")) { sound = load(getenv("FLIGHT56_SOUND"), &sounds, 4); pass(20000); }
    if (getenv("FLIGHT56_NEXT")) {
        long nn; uint32_t *next = load(getenv("FLIGHT56_NEXT"), &nn, 3);
        send(17); for (int k = 0; k < 20; k++) play();
        send(18); while (first != last) heard();
        send(16); if (word() != 0x4F4B21) die("it does not want another program");
        send(512); send(2); send(0);
        for (long k = 0; k < 512; k++) send(next[k]);
        send(0); if (word() != 0x544945) die("the other program does not say what it is");
        for (long k = 512; k < nn; k++) send(next[k]);
        send(0);
        pass(20000);
        for (long k = 0; k < nn - 512;) { uint32_t *b = next + 512 + k; if (b[1] == 2) for (uint32_t j = 0; j < b[0]; j++) own[b[2] + j] = b[3 + j]; k += 3 + b[0]; }
    }
    memset(at, 0, sizeof at); memset(times, 0, sizeof times);
    static int seen[MOST_H][MOST_W]; static uint32_t none[1];
    uint32_t *q = none; long nq = 0;
    uint64_t begin = 0, most = 0, all = 0, waited = 0; long words = 0, asks = 0;
    for (i = 0; i < nc;) {
        if (c[i] == 1) {
            long k = c[i + 1];
            if (!begin) begin = clocks;
            for (i += 2; k--; i++) send(c[i]);
            continue;
        }
        if (c[i] == 4 || c[i] == 6) { send(c[i] == 4 ? 5 : 0x800000); asked[last++ & 63] = sent; i++; continue; }
        if (c[i] == 3) { nq = c[i + 1]; q = c + i + 2; i += 2 + 3 * nq; continue; }
        static int wrong; static uint64_t told, took, line_time; static uint32_t used; static int W;
        if (c[i] == 5) {                  /* a picture's lines, or a part of them */
            frame = c[i + 1]; W = c[i + 2];
            int y = c[i + 3], end = c[i + 4];
            i += 5;
            while (first != last) heard();
            told = clocks;
            used = take();
            if (used & 0x800000) { over++; wrong = 1 << 20; printf("frame %lld: no room, to %04x\n", (long long)frame, used & 0xFFFF); }
            else for (; y < end; y++) {
            for (int x = 0; x < W; x++) seen[y][x] = 256;
            for (;;) {
                uint32_t v = take(); words++;
                if (v & 0x800000) {
                    uint32_t v2 = take(); long k = 0;
                    asks++;
                    while (k < nq && (q[3 * k] != v || q[3 * k + 1] != v2)) k++;
                    if (k == nq) { printf("frame %lld line %d: asks %06x %06x\n", (long long)frame, y, v, v2); wrong += k = 0; }
                    until(2); dsp_core_write_host(5, 0); dsp_core_write_host(6, 0); dsp_core_write_host(7, nq ? q[3 * k + 2] : 0);
                    continue;
                }
                if (!v) break;
                int g = v >> 8, many = v & 255;
                if (g + many > (W + 15) / 16 || !many) die("a line that is too long");
                for (; many--; g++) {
                    uint32_t mask = take(), plane[8];
                    if (!(mask & 0xFFFF)) {         /* groups of one colour; the 68030 takes 16 bits */
                        int v = (take() & 0xFFFF) - CODES, n = v >> 10, colour = (v & 1023) / 2;
                        if (v < 0 || v & 1 || colour > 255 || !n || n > many + 1) die("groups of one colour that are none");
                        pass(n * SAME); words += 2; same += n; groups += n;
                        many -= n - 1;
                        for (int x = 16 * g; x < 16 * (g + n); x++) if (x < W) seen[y][x] = colour; else die("a pixel outside the window");
                        g += n - 1;
                        continue;
                    }
                    words += 9; groups++;
                    for (int k = 0; k < 8; k++) plane[k] = take();
                    for (int b = 0; b < 16; b++) {
                        int x = 16 * g + b, v = 0;
                        for (int k = 0; k < 8; k++) v |= (plane[k] >> 15 - b & 1) << k;
                        if (!(mask >> 15 - b & 1)) { if (v != SPACE) { if (x < W) seen[y][x] = 512 + v; } }
                        else if (x < W) seen[y][x] = v; else die("a pixel outside the window");
                    }
                }
            }
            }
            line_time += clocks - told;
            continue;
        }
        if (c[i] != 2) die("a case that is none");
        int H = c[i + 3], shown = 0;
        i += 4;
        took = clocks - begin; begin = 0;
        waited += line_time; all += took; if (took > most) most = took;
        int k = 0, wx = 0, wy = 0, were = 0, was = 0;
        FILE *both = getenv("FLIGHT56_OUT") ? fopen(getenv("FLIGHT56_OUT"), n ? "ab" : "wb") : 0;
        for (int x = 0, y = 0; y < H; i++) for (int r = c[i] >> 16, is = c[i] & 0xFFFF; r--;) {
            if (is < 256) shown++;
            if (both) { uint16_t two[2] = {seen[y][x], is}; fwrite(two, 2, 2, both); }
            if (seen[y][x] != is) {
                if (!wrong++) { wx = x; wy = y; were = is; was = seen[y][x]; }
                if (k++ < diff) printf("%d,%d: %d for %d\n", x, y, seen[y][x], is);
            }
            if (++x == W) x = 0, y++;
        }
        if (both) fclose(both);
        n++;
        if (getenv("FLIGHT56_PICTURES") && n == atoi(getenv("FLIGHT56_PICTURES"))) break;
        if (wrong && ++bad <= 6) printf("frame %lld: %d pixels of %d from %d,%d: %d for %d\n", (long long)frame, wrong, shown, wx, wy, was, were);
        if (getenv("FLIGHT56_ALL")) printf("time %lld %.2f %.2f to %04x %d\n", (long long)frame, (double)took / MS, (double)line_time / MS, used & 0xFFFF, shown);
        line_time = wrong = 0;
        if (sound) {                      /* between two pictures: what has been due since, and one in any case */
            static uint64_t last_time;
            uint64_t due = (clocks - last_time) * 49170 / (768 * 32084988LL);
            last_time = clocks;
            send(17);
            do play(); while (due-- > 1);
            send(18);
        }
    }
    while (first != last) heard();
    long before = periods;
    if (sound) send(17);
    for (long k; sound_at < sounds; slowest = k > slowest ? k : slowest, sound_time += k) { uint64_t t = clocks + 768 * 32084988LL / 49170; pass(t - clocks); play(); k = clocks; until(1); k = clocks - k; heard(); }
    if (sound) printf("%ld periods of sound, %ld wrong, at the end %.2f ms each, at most %.2f\n", periods, periods_bad, (double)sound_time / MS / (periods > before ? periods - before : 1), (double)slowest / MS);
    bad += periods_bad;
    if (!n) n = 1;
    if (dsp_core.running == 0 || said[0]) printf("the DSP says: %s\n", said);
    printf("%ld of %ld pictures differ, %ld without room; mean %.2f ms, from `scan` on %.2f, longest %.2f; %ld words back, %ld questions; stack %d; %ld groups of 16 pixels, %ld of them in one colour\n",
           bad, n, over, (double)all / MS / n, (double)waited / MS / n, (double)most / MS, words / n, asks, deepest, groups, same);
    if (argc > 5) {
        FILE *f = fopen(argv[5], "w");
        for (int a = 0; a < 65536; a++) if (times[a]) fprintf(f, "%04x %llu %llu\n", a, (unsigned long long)at[a], (unsigned long long)times[a]);
        fclose(f);
    }
    return bad || said[0] ? 1 : 0;
}
