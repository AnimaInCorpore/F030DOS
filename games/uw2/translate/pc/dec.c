/* Two register decoders for the DSP's synthesiser on one 68030: the same register writes in, and are
 * the events the same?  opl.py builds this and runs it (python translate/opl.py check).
 *     dec OLD.bin NEW.bin WRITES.bin       WRITES: longs frame, register, value; register -1: the period from `frame`
 * An image begins with the addresses of its begin, write, take, overflow and wire.
 * Target artefact: no DOS counterpart. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "m68k.h"
typedef unsigned int u32; typedef unsigned char u8;
static u8 mem[0x400000];
static int over;
#define BACK 0x1000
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
static unsigned long long spent[2];
static u32 call(int k, u32 pc, u32 d0, u32 d1, u32 d2, u32 a0) {
    static const int kept[] = { M68K_REG_D3, M68K_REG_D4, M68K_REG_D5, M68K_REG_A2, M68K_REG_A3, M68K_REG_A4, M68K_REG_A5, M68K_REG_A6 };
    for (int i = 0; i < 8; i++) m68k_set_reg(kept[i], 0x5A5A0000 + i * 0x1111);
    m68k_set_reg(M68K_REG_SR, 0x2700); m68k_set_reg(M68K_REG_A7, 0x8000); w32(0x8000, BACK);
    m68k_set_reg(M68K_REG_D0, d0); m68k_set_reg(M68K_REG_D1, d1); m68k_set_reg(M68K_REG_D2, d2); m68k_set_reg(M68K_REG_A0, a0); m68k_set_reg(M68K_REG_PC, pc);
    over = 0;
    for (int n = 0; !over; n++) { spent[k] += m68k_execute(100000); if (n > 100) { printf("no return from %06x\n", pc); exit(2); } }
    if (m68k_get_reg(0, M68K_REG_A7) != 0x8004) { printf("stack %x after %06x\n", m68k_get_reg(0, M68K_REG_A7), pc); exit(2); }
    for (int i = 0; i < 8; i++) if (m68k_get_reg(0, kept[i]) != 0x5A5A0000 + i * 0x1111) { printf("register %d changed by %06x\n", kept[i], pc); exit(2); }
    return m68k_get_reg(0, M68K_REG_D0);
}
int main(int c, char **v) {
    static const u32 at[2] = { 0x20000, 0x120000 };
    u32 in[2][5], n = 0, events = 0, periods = 0, writes = 0, full = 0;
    for (int k = 0; k < 2; k++) {
        FILE *f = fopen(v[1 + k], "rb"); if (!f || !fread(mem + at[k], 1, 0x100000, f)) return 2; fclose(f);
        for (int i = 0; i < 5; i++) in[k][i] = r32(at[k] + 4 * i);
    }
    m68k_init(); m68k_set_cpu_type(M68K_CPU_TYPE_68030); mem[BACK] = 0x4E; mem[BACK + 1] = 0x71; mem[BACK + 2] = 0x4E; mem[BACK + 3] = 0x71;
    FILE *f = fopen(v[3], "rb"); int w[3];
    for (int k = 0; k < 2; k++) call(k, in[k][0], 0, 0, 0, 0);
    spent[0] = spent[1] = 0;
    for (; fread(w, 4, 3, f) == 3; n++) {
        if (w[1] >= 0) { writes++; for (int k = 0; k < 2; k++) call(k, in[k][1], w[0], w[1], w[2], 0); continue; }
        u32 e[2];
        for (int k = 0; k < 2; k++) e[k] = call(k, in[k][2], w[0], w[0] + 768, 256, in[k][4]);
        for (u32 i = 0; i < e[0] * 2 && i < e[1] * 2; i++) if (r32(in[0][4] + 4 * i) != r32(in[1][4] + 4 * i)) {
            printf("line %u, period %u, event %u: %08x, not %08x\n", n, periods, i / 2, r32(in[1][4] + 4 * i), r32(in[0][4] + 4 * i)); return 1; }
        if (e[0] != e[1]) { printf("line %u, period %u: %u events, not %u\n", n, periods, e[1], e[0]); return 1; }
        u32 a = r32(in[0][3]) >> 16, b = r32(in[1][3]) >> 16;
        if (a != b) { printf("period %u: overflow %u, not %u\n", periods, b, a); return 1; }
        events += e[0]; periods++; full = a;
    }
    printf("%u writes, %u periods, %u events the same%s; %llu clocks instead of %llu\n", writes, periods, events, full ? ", some lost" : "", spent[1], spent[0]);
    return 0;
}
