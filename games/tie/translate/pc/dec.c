/* The register decoder of the Falcon build on a 68030: are its events those of the reference (opl.cpp)?
 *     dec DEC.bin WRITES PERIODS EVENTS WAITING      WRITES: longs sample, register, value; PERIODS: what `opl` made of them
 * DEC.bin begins with the addresses of the decoder's begin, write, take, overflow, a place for the events, count, and first.
 * translate/opl.py builds this and runs it.  Target artefact: no DOS counterpart. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "m68k.h"
typedef unsigned int u32; typedef unsigned char u8;
static u8 mem[0x400000];
static int over;
#define BACK 0x1000
#define ORG 0x20000
void lock_hook(unsigned pc) { if (pc == BACK) { over = 1; m68k_end_timeslice(); } }
static u32 r32(u32 a) { a &= 0x3FFFFF; return mem[a] << 24 | mem[a + 1] << 16 | mem[a + 2] << 8 | mem[a + 3]; }
static void w32(u32 a, u32 v) { mem[a] = v >> 24; mem[a + 1] = v >> 16; mem[a + 2] = v >> 8; mem[a + 3] = v; }
static void bad(u32 a) { printf("an access to %08x at %06x\n", a, m68k_get_reg(0, M68K_REG_PPC)); exit(2); }
#define IN(a, n) if ((a) > sizeof mem - (n) || (a) < 0x800) bad(a)
unsigned m68k_read_memory_8(unsigned a) { IN(a, 1); return mem[a]; }
unsigned m68k_read_memory_16(unsigned a) { IN(a, 2); return mem[a] << 8 | mem[a + 1]; }
unsigned m68k_read_memory_32(unsigned a) { IN(a, 4); return r32(a); }
void m68k_write_memory_8(unsigned a, unsigned v) { IN(a, 1); mem[a] = v; }
void m68k_write_memory_16(unsigned a, unsigned v) { IN(a, 2); mem[a] = v >> 8; mem[a + 1] = v; }
void m68k_write_memory_32(unsigned a, unsigned v) { IN(a, 4); w32(a, v); }
unsigned m68k_read_disassembler_8(unsigned a) { return mem[a & 0x3FFFFF]; }
unsigned m68k_read_disassembler_16(unsigned a) { return r32(a) >> 16; }
unsigned m68k_read_disassembler_32(unsigned a) { return r32(a); }
static unsigned long long spent;
static u32 call(u32 pc, u32 d0, u32 d1, u32 d2, u32 a0) {
    static const int kept[] = { M68K_REG_D3, M68K_REG_D4, M68K_REG_D5, M68K_REG_A2, M68K_REG_A3, M68K_REG_A4, M68K_REG_A5, M68K_REG_A6 };
    u32 took = 0;
    for (int i = 0; i < 8; i++) m68k_set_reg(kept[i], 0x5A5A0000 + i * 0x1111);
    m68k_set_reg(M68K_REG_SR, 0x2700); m68k_set_reg(M68K_REG_A7, 0x8000); w32(0x8000, BACK);
    m68k_set_reg(M68K_REG_D0, d0); m68k_set_reg(M68K_REG_D1, d1); m68k_set_reg(M68K_REG_D2, d2); m68k_set_reg(M68K_REG_A0, a0); m68k_set_reg(M68K_REG_PC, pc);
    over = 0;
    for (int n = 0; !over; n++) { took += m68k_execute(1000000); if (n > 100) { printf("no return from %06x\n", pc); exit(2); } }
    spent += took;
    if (m68k_get_reg(0, M68K_REG_A7) != 0x8004) { printf("stack %x after %06x\n", m68k_get_reg(0, M68K_REG_A7), pc); exit(2); }
    for (int i = 0; i < 8; i++) if (m68k_get_reg(0, kept[i]) != 0x5A5A0000 + i * 0x1111) { printf("register %d changed by %06x\n", kept[i], pc); exit(2); }
    return m68k_get_reg(0, M68K_REG_D0);
}
int main(int c, char **v) {
    u32 in[7], events = 0, periods = 0, writes = 0, want[2], start = 0;
    if (c != 6) return 2;
    u32 most = atoi(v[4]), most_waiting = atoi(v[5]), full = 0;
    FILE *f = fopen(v[1], "rb"); if (!f || !fread(mem + ORG, 1, 0x100000, f)) return 2; fclose(f);
    for (int i = 0; i < 7; i++) in[i] = r32(ORG + 4 * i);
    m68k_init(); m68k_set_cpu_type(M68K_CPU_TYPE_68030);
    for (int i = 0; i < 4; i += 2) { mem[BACK + i] = 0x4E; mem[BACK + i + 1] = 0x71; }
    f = fopen(v[2], "rb"); FILE *p = fopen(v[3], "rb"); if (!f || !p) return 2;
    int w[3], more = fread(w, 4, 3, f) == 3; u32 n;
    call(in[0], 0, 0, 0, 0); w32(in[5], 0); w32(in[6], 0);       /* the channels as they are in the DSP at first */
    spent = 0;
    for (; fread(&n, 4, 1, p) == 1; start += 768, periods++) {
        for (; more && w[0] < (int)start + 768; more = fread(w, 4, 3, f) == 3) if (w[1] >= 0) { writes++; call(in[1], w[0], w[1] | 0x5A5A0000, w[2] | 0x5A5A5A00, 0); }
        if (r32(in[5]) - r32(in[6]) >= most_waiting) { full = 1; break; }      /* the reference has no end */
        u32 e = call(in[2], start, start + 768, most, in[4]);
        for (u32 i = 0; i < n; i++) {
            if (fread(want, 4, 2, p) != 2) return 2;
            if (i < e && (r32(in[4] + 8 * i) != want[0] || r32(in[4] + 8 * i + 4) != want[1])) {
                printf("period %u, event %u: %06x %06x, not %06x %06x\n", periods, i, r32(in[4] + 8 * i), r32(in[4] + 8 * i + 4), want[0], want[1]); return 1; }
        }
        if (e != n) { printf("period %u: %u events, not %u\n", periods, e, n); return 1; }
        fseek(p, 384 * 4, SEEK_CUR);
        events += n;
    }
    printf("%u writes, %u periods, %u events the same, %s; %.0f clocks a period\n", writes, periods, events, full ? "then more waited than there is room for" : r32(in[3]) >> 16 ? "some late" : "none late", (double)spent / periods);
    return 0;
}
