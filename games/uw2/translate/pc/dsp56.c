/* The Falcon's DSP for tests: the core of the neighbouring Hatari, without the rest of it, the
 * codec's clock, and what the 68030 does with the faces' stream (rt/faces.s).
 * Links with Hatari's dsp_core.c, dsp_cpu.c and dsp_disasm.c, GPL-2.0 or later; see dsp.py.
 * Target artefact: no DOS counterpart. */
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <stdarg.h>
#include "dsp_core.h"
#include "dsp_cpu.h"
#include "log.h"

/* ---- what the core wants from the emulator ---- */
uint64_t LogTraceFlags; int ExceptionDebugMask; FILE *TraceFile;
char d5_err[256];
void DSP_SsiTransmit_SC1(void) {}
void DSP_SsiTransmit_SC2(uint32_t v) {}
void DebugUI(int reason) { if (!d5_err[0]) sprintf(d5_err, "stopped at %04x", dsp_core.pc); dsp_core.running = 0; }
void Log_Printf(LOGTYPE t, const char *f, ...) { va_list a; if (d5_err[0]) return; va_start(a, f); vsnprintf(d5_err, sizeof d5_err, f, a); va_end(a); }
void Log_Trace(const char *f, ...) {}
void Log_ResetMsgRepeat(void) {}
_Bool Profile_DspAddressData(uint16_t a, float *p, uint64_t *n, uint64_t *c, uint16_t *d) { return 0; }
extern uint16_t dsp56k_disasm(int mode, FILE *f); extern const char *dsp56k_getInstructionText(void);

/* ---- */
uint64_t d5_clocks;                             /* 32.084988 MHz */
uint64_t d5_at[65536], d5_n[65536];             /* clocks and instructions at an address */
int32_t d5_sound[1 << 22]; uint32_t d5_sounds;  /* what the codec got */
int d5_deepest; uint16_t d5_stack[16];           /* most of the hardware stack in use, and who */
int d5_missed;                                  /* the host read a word that was not there */
FILE *d5_trace; uint32_t d5_tracing;
uint16_t d5_trail[64], d5_miss[64]; uint32_t d5_trails;     /* the last instructions, and those before the first miss */
static int ssi_left, ssi_right;
static void no_interrupt(int set) {}

void d5_open(void)
{
    dsp_core_init(no_interrupt); dsp_core_reset();
    d5_clocks = 0; d5_sounds = 0; d5_missed = 0; d5_err[0] = 0; ssi_left = 326; ssi_right = 0;
    memset(d5_at, 0, sizeof d5_at); memset(d5_n, 0, sizeof d5_n);
    dsp_core.registers[DSP_REG_OMR] = 2; dsp_core.running = 1;
}
/* space 0 X, 1 Y, 2 P */
static uint32_t *place(int s, uint32_t a)
{
    if (s == 0 && a >= 0xffc0) return &dsp_core.periph[0][a - 0xffc0];
    if (a < (s == 2 ? 0x200u : 0x100u)) return &dsp_core.ramint[s][a];
    return &dsp_core.ramext[s == 0 ? (a & 0x3fff) | 0x4000 : s == 1 ? a & 0x3fff : a & 0x7fff];
}
uint32_t d5_peek(int s, uint32_t a) { return *place(s, a) & 0xffffff; }
void d5_poke(int s, uint32_t a, uint32_t v) { *place(s, a) = v & 0xffffff; }
uint32_t d5_pc(void) { return dsp_core.pc; }
uint32_t d5_reg(int n) { return dsp_core.registers[n]; }

static inline void one(void)
{
    uint16_t pc = dsp_core.pc;
    if (d5_tracing) { d5_tracing--; dsp56k_disasm(1, d5_trace ? d5_trace : stdout); fprintf(d5_trace ? d5_trace : stdout, "%s", dsp56k_getInstructionText()); }
    d5_trail[d5_trails++ & 63] = pc;
    dsp56k_execute_instruction();
    int c = dsp_core.instr_cycle;
    d5_clocks += c; d5_at[pc] += c; d5_n[pc]++;
    int sp = dsp_core.registers[DSP_REG_SP] & 63;
    if (sp > d5_deepest) { d5_deepest = sp; for (int k = 0; k < 16; k++) d5_stack[k] = dsp_core.stack[0][k]; d5_stack[0] = pc; }
    if ((ssi_left -= c) <= 0) {                 /* 49170 frames a second, two words each */
        ssi_left += 326;
        if (dsp_core.ssi.crb_te) {
            dsp_core_ssi_Receive_SC2(ssi_right ^= 1);
            dsp_core_ssi_Receive_SCK();
            if (d5_sounds < sizeof d5_sound / 4) d5_sound[d5_sounds++] = dsp_core.ssi.transmit_value;
        }
    }
}
int d5_run(int64_t clocks)
{
    uint64_t end = d5_clocks + clocks;
    while (d5_clocks < end && dsp_core.running) one();
    return dsp_core.running;
}
/* the host port as the 68030 sees it */
uint32_t d5_read(int a)
{
    if (a == 7 && !(dsp_core.hostport[2] & 1) && !d5_missed++)
        for (int k = 0; k < 64; k++) d5_miss[k] = d5_trail[d5_trails + k & 63];
    return dsp_core_read_host(a);
}
void d5_write(int a, uint32_t v) { dsp_core_write_host(a, v); }
static uint32_t word(int clocks) { uint32_t v; d5_run(clocks); v = d5_read(6) << 8; return v | d5_read(7); }
int d5_send(const uint32_t *w, int n, int clocks)
{
    for (int i = 0; i < n; i++) {
        d5_run(clocks);
        for (int k = 0; !(dsp_core.hostport[2] & 2); k++) { if (k > 100000 || !dsp_core.running) return -1; one(); }
        d5_write(5, w[i] >> 16 & 255); d5_write(6, w[i] >> 8 & 255); d5_write(7, w[i] & 255);
    }
    return 0;
}
int d5_reply(void)                              /* a word, with waiting for it */
{
    for (int k = 0; !(dsp_core.hostport[2] & 1); k++) { if (k > 1000000 || !dsp_core.running) return -1; one(); }
    uint32_t v = d5_read(5) << 16; v |= d5_read(6) << 8; return v | d5_read(7);
}
/* one packet, if there is one: 1, and the pixels in a page of 320 a line; d5_done counts faces */
int d5_seen; uint32_t d5_done, d5_pixels, d5_entries;
int d5_take(uint16_t *page, int clocks)
{
    if ((dsp_core.hostport[2] >> 3 & 1) == d5_seen) return 0;
    d5_seen ^= 1;
    for (;;) {
        int d = (int16_t)(word(clocks) - 0x40C8), b = word(clocks); uint32_t p = word(clocks);
        d5_entries++;
        if (d == 218) return 1;
        if (d == 216) { d5_done++; continue; }
        int black = d >= 208 - 72 - 124 && d <= 208;     /* as many black ones */
        if (black) d -= 208;
        if (d > 0 || d < -72 - 124 || p >= 320 * 128) { sprintf(d5_err, "entry %d %d %u", d, b, p); return -1; }
        int col = d <= -72, n = col ? 32 * b + (-72 - d) / 4 : 16 * b - d / 4;
        for (; n > 0; n--) { if (p >= 320 * 128) { sprintf(d5_err, "place %u", p); return -1; } page[p] = black ? 0 : word(clocks); p += col ? -320 : 1; d5_pixels++; }
        if (dsp_core.running == 0) return -1;
    }
}
