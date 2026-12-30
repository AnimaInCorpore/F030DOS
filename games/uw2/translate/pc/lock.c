/* The program on the reference PC and its translation on a 68030, side by side.
 *
 * Both run from one event to the next: the entry of a function, an INT, IN or OUT.  At
 * each the sequence must agree and every byte either side wrote must be the same.  What
 * the translation does not contain (hand-written modules, DOS) is run by the reference
 * only and its effects are copied over, as are those of the timer's interrupts, which are
 * given at events and not by the clock.  Target artefact: no DOS counterpart. */
#include "pc.h"
#include <setjmp.h>
#include <stdlib.h>
#include <string.h>
#include "m68k.h"

#define HOST 0x1400000
u8 host[HOST];
u32 GTOP, EMSTOP, EMSD;             /* where the PC's memory, its EMS pages and rt_emsd lie */
u32 VARES, VARDS;                   /* g_es, g_ds */
u8 xkind[EXEMAX];                   /* by file offset: 1 function, 2 native, 3 one instruction, 4 a native both sides have */
u8 tkind[HOST / 2]; u32 taddr[HOST / 2];
u32 stack_lo, stack_hi;             /* linear; never compared */
#define CB_HI 0x210E                /* the engine calls compiled code on a small stack in the middle of its data: 0x2515B */
u32 cb_lo = CB_HI;
u32 tdirty[DIRTYMAX], ntdirty, tseen[NIDX], tgen = 1;
u32 tdirty_at[NIDX];
u32 VSTATE, VPLANE, VLATCH, VEBP, VGS, VGSB, VRAM;      /* v_state ... of rt/video.s, g_ebp, g_gs, g_gsb */
u16 expss[EXEMAX], expds[EXEMAX];   /* the segments a function counts on */
char lerr[1024];
u64 events, tcount; u32 trail[256], ntrail, tick_every = 400;
extern int ems_slot_page(int s); extern u32 dirty_at[];

static inline s32 guest(u32 a) {    /* host address -> index of a compared byte */
    u32 l = GTOP - a; if (l < MEMSIZE) return l;
    l = EMSTOP - a; if (l < 0x400000) return MEMSIZE + l;
    l = a - VRAM; if (l < 0x40000) return VIDX + l;
    return -1;
}
static inline u32 hostof(u32 i) { return i < MEMSIZE ? GTOP - i : i < VIDX ? EMSTOP - (i - MEMSIZE) : VRAM + i - VIDX; }
static u8 refbyte(u32 i) { extern u8 *ems_bytes(void); return i < MEMSIZE ? mem[i] : i < VIDX ? ems_bytes()[i - MEMSIZE] : vga[(i - VIDX) & 3][(i - VIDX) >> 2]; }
static const char *kindof(u32 i) { return i < MEMSIZE ? "memory" : i < VIDX ? "EMS" : "video"; }

static int bad;
/* the Falcon's host port, if a test has a DSP (dsp.py): the clocks an access takes, and what it does */
unsigned (*port_read)(int); void (*port_write)(int, unsigned); int (*port_run)(long long); int port_clocks = 28;     /* the 68030 takes 31 from header to header word, 36 from pixel to pixel */
static inline int port(unsigned a) { return port_read && a - 0xFFFFA200u < 8; }
unsigned int m68k_read_memory_8(unsigned int a) { if (port(a)) { port_run(port_clocks); return port_read(a & 7); } if (a >= HOST) { bad = 1; return 0; } return host[a]; }
unsigned int m68k_read_memory_16(unsigned int a) { if (port(a)) { port_run(port_clocks); unsigned v = port_read(a & 7) << 8; return v | port_read((a & 7) + 1); } if (a >= HOST - 1) { bad = 1; return 0; } return host[a] << 8 | host[a + 1]; }
unsigned int m68k_read_memory_32(unsigned int a) { if (a >= HOST - 3) { bad = 1; return 0; } return __builtin_bswap32(*(u32 *)(host + a)); }
unsigned int m68k_read_disassembler_8(unsigned int a) { return m68k_read_memory_8(a); }
unsigned int m68k_read_disassembler_16(unsigned int a) { return m68k_read_memory_16(a); }
unsigned int m68k_read_disassembler_32(unsigned int a) { return m68k_read_memory_32(a); }
u32 HOSTVMAP;                       /* from here on lies what only the test has: VMAP, the 16-bit page, the pictures' pool */
u32 plo, phi;
static inline int nobodys(u32 a) { return !(a >= 0x8000 && a < phi) && a < HOSTVMAP; }     /* below the program: the 68030's stack */
u32 strayed;
u32 watch;                          /* a guest address whose writes the translation is asked to report */
u32 pcs[65536]; u16 npcs;            /* the last instructions */
u32 hwatch;                         /* the same by the 68030's address */
static inline void put(u32 a, u8 v) {
    if (a >= HOST) { bad = 2; return; }
    host[a] = v;
    s32 i = guest(a);
    if (hwatch && a == hwatch) fprintf(stderr, "event %u: %x = %02x at pc %x, the last %x\n", (u32)tcount, a, v, m68k_get_reg(0, M68K_REG_PPC), pcs[(u16)(npcs - 30)]);
    if (watch && i == (s32)watch) fprintf(stderr, "event %u: %05x = %02x at pc %x\n", (u32)tcount, i, v, m68k_get_reg(0, M68K_REG_PPC));
    if (i >= 0xA0000 && i < 0xC0000) { bad = 3; return; }
    if (i < 0 && nobodys(a)) { bad = 4; strayed = a; return; }
    if (i >= 0) { tdirty_at[i] = m68k_get_reg(0, M68K_REG_PPC); if (tseen[i] != tgen) { tseen[i] = tgen; if (ntdirty < DIRTYMAX) tdirty[ntdirty++] = i; } }
}
static int out_port(u32 a, u32 v, int n) {
    if (!port(a)) return 0;
    port_run(port_clocks);
    while (n--) port_write(a++ & 7, v >> 8 * n & 255);
    return 1;
}
void m68k_write_memory_8(unsigned int a, unsigned int v) { if (!out_port(a, v, 1)) put(a, v); }
void m68k_write_memory_16(unsigned int a, unsigned int v) { if (!out_port(a, v, 2)) put(a, v >> 8), put(a + 1, v); }
void m68k_write_memory_32(unsigned int a, unsigned int v) { if (!out_port(a, v, 4)) put(a, v >> 24), put(a + 1, v >> 16), put(a + 2, v >> 8), put(a + 3, v); }

static jmp_buf out; static u32 skip, back; u32 thit;
void lock_hook(unsigned int pc) {
    tcount++; pcs[npcs++] = pc;
    if (pc < plo || pc >= phi || bad) longjmp(out, 2);
    if (back) { if (pc == back) longjmp(out, 1); return; }
    if (tkind[pc >> 1] && pc != skip) { thit = pc; longjmp(out, 1); }
    skip = 0;
}
#define T(r) m68k_get_reg(0, M68K_REG_##r)
#define TS(r, v) m68k_set_reg(M68K_REG_##r, v)
static void w32(u32 a, u32 v) { *(u32 *)(host + a) = __builtin_bswap32(v); }
static void w16(u32 a, u16 v) { *(u16 *)(host + a) = __builtin_bswap16(v); }
static u32 r32(u32 a) { return __builtin_bswap32(*(u32 *)(host + a)); }

static int lfail(const char *f, ...) { __builtin_va_list v; __builtin_va_start(v, f); vsnprintf(lerr, sizeof lerr, f, v); __builtin_va_end(v); return -1; }

static void emsd(void) { for (int s = 0; s < 4; s++) { int p = ems_slot_page(s); w32(EMSD + 4 * s, p < 0 ? 0 : GTOP - EMSTOP + (u32)p * 0x4000 - 0xE0000 - s * 0x4000); } }
static u32 segbase(u16 s) {         /* what the SEGA macro makes of a segment */
    u32 l = s << 4; if (l >= 0xE0000 && l < 0xF0000) l += r32(EMSD + 4 * ((l >> 14) & 3)); return GTOP - 0x7FFF - l;
}
/* what the reference wrote goes to the translation */
static void copy_over(void) { for (u32 k = 0; k < ndirty; k++) host[hostof(dirty[k])] = refbyte(dirty[k]); dirty_clear(); }
#define R16(n) ((u16)R.r[n])
static u32 r0[8]; static u16 gs0, es0, ds0;     /* registers before a routine of the reference ran */
static const int GPR[6][2] = {{M68K_REG_D0, AX}, {M68K_REG_D1, BX}, {M68K_REG_D2, CX}, {M68K_REG_D3, DX}, {M68K_REG_D4, SI}, {M68K_REG_D5, DI}};
static void vga_over(void) {
    w16(VSTATE, ((gfx[5] & 3) == 1 || !gfx[8]) << 4 | (seq[2] & 15)); w16(VPLANE, gfx[4] & 3);
    for (int p = 0; p < 4; p++) host[VLATCH + p] = latch[p];
}
static void regs_all(void) {        /* what a hand-written routine changed: also the upper halves, BP and GS */
    for (int k = 0; k < 6; k++) if ((R.r[GPR[k][1]] ^ r0[GPR[k][1]]) >> 16) m68k_set_reg(GPR[k][0], R.r[GPR[k][1]]);
    if (R.r[BP] != r0[BP]) w32(VEBP, R.r[BP]);
    if (R.s[GS] != gs0) { w16(VGS, R.s[GS]); w32(VGSB, GTOP - 0x7FFF - (R.s[GS] << 4)); }
}
static void setlow(int k, u16 v) { m68k_set_reg(GPR[k][0], (m68k_get_reg(0, GPR[k][0]) & 0xFFFF0000u) | v); }
static void regs_over(void) {       /* everything, to begin with */
    vga_over();
    for (int k = 0; k < 6; k++) setlow(k, R16(GPR[k][1]));
    emsd();
    TS(A2, segbase(R.s[DS])); TS(A3, segbase(R.s[ES])); w16(VARES, R.s[ES]); w16(VARDS, R.s[DS]);
    TS(SR, (T(SR) & 0xFF00) | R.cf | R.of << 1 | R.zf << 2 | R.sf << 3 | R.cf << 4);
}
enum { A = 1, B = 2, C = 4, D = 8, S = 16, I = 32, E = 64, DD = 128 };      /* as in GPR, then ES and DS */
/* What an interrupt gives back beside AX. */
static int int_gives(void) {
    int ah = R16(AX) >> 8;
    switch (mem[LIN(R.s[CS], R.ip + 1)]) {
    case 0x10: return ah == 15 ? B : ah == 0x1A ? B : 0;
    case 0x1A: return C | D;
    case 0x33: return R16(AX) == 0 ? B : R16(AX) == 3 || R16(AX) == 5 || R16(AX) == 6 ? B | C | D : R16(AX) == 11 ? C | D : 0;
    case 0x67: return ah == 0x41 ? B : ah == 0x42 ? B | D : ah == 0x43 ? D : 0;
    case 0x21: return ah == 0x2A || ah == 0x2C ? C | D : ah == 0x2F || ah == 0x35 ? B | E : ah == 0x30 ? B | C : ah == 0x36 ? B | C | D : ah == 0x42 ? D : ah == 0x43 ? C : ah == 0x44 ? D : ah == 0x48 ? B : ah == 0x57 ? C | D : 0;
    }
    return 0;
}
/* What it looks at. */
static int int_needs(void) {
    int ah = R16(AX) >> 8;
    switch (mem[LIN(R.s[CS], R.ip + 1)]) {
    case 0x10: return A | B | C | D;
    case 0x16: case 0x1A: return A;
    case 0x33: switch (R16(AX)) { case 0: case 1: case 2: case 3: case 11: return A; case 5: case 6: return A | B; case 4: case 7: case 8: case 15: return A | C | D; } return 255;
    case 0x67: return ah == 0x50 ? A | C | D | S | DD : ah == 0x44 ? A | B | D : ah == 0x43 ? A | B : A | D;
    case 0x21: switch (ah) {
        case 0x02: return A | D;
        case 0x09: case 0x1A: case 0x25: case 0x39: case 0x3A: case 0x3B: case 0x3D: case 0x41: return A | D | DD;
        case 0x3E: case 0x57: return A | B;
        case 0x3C: case 0x43: case 0x4E: return A | C | D | DD;
        case 0x3F: case 0x40: return A | B | C | D | DD;
        case 0x42: return A | B | C | D;
        case 0x44: return A | B;
        case 0x47: return A | D | S | DD;
        case 0x49: return A | E;
        case 0x4A: return A | B | E;
        case 0x48: return A | B;
        case 0x56: return A | D | DD | I | E;
        case 0x0E: case 0x36: return A | D;
        case 0x19: case 0x2A: case 0x2C: case 0x2F: case 0x30: case 0x33: case 0x35: case 0x4C: case 0x4F: case 0x58: case 0x59: return A;
        } }
    return 255;
}
/* Before the reference does what the translation has by hand (kind 2 and 3): is all there that it will
 * look at?  An INT and a near routine may look at every register; a far one gets its arguments on the stack. */
static int gives, compiled;         /* a function of the C compiler's: arguments on the stack */
static int regs_in(int k, int size, u32 at) {
    compiled = k == 2 && (size == 4 || at == 0x135E1 || at == 0x1410E);
    gives = compiled ? A | D : k == 3 ? A | (mem[LIN(R.s[CS], R.ip)] == 0xCD ? int_gives() : 0) : 0;
    memcpy(r0, R.r, sizeof r0); gs0 = R.s[GS]; es0 = R.s[ES]; ds0 = R.s[DS];
    if (k == 3 ? mem[LIN(R.s[CS], R.ip)] != 0xCD : compiled) return 0;
    int need = k == 3 ? int_needs() : 255;
    for (int n = 0; n < 6; n++) if (need >> n & 1 && (m68k_get_reg(0, GPR[n][0]) ^ R.r[GPR[n][1]]) & 0xFFFF)
        return lfail("at %x register %d is %04x in the translation, not %04x", at, n, m68k_get_reg(0, GPR[n][0]) & 0xFFFF, R16(GPR[n][1]));
    u16 es = r32(VARES - 2), ds = r32(VARDS - 2);
    if (need & 64 && es != R.s[ES]) return lfail("at %x g_es is %04x, not %04x", at, es, R.s[ES]);
    if (need & 128 && ds != R.s[DS]) return lfail("at %x g_ds is %04x, not %04x", at, ds, R.s[DS]);
    if (k == 2 && T(A2) != segbase(ds)) return lfail("at %x a2 does not belong to %04x", at, ds);
    if (k == 2 && T(A3) != segbase(es)) return lfail("at %x a3 does not belong to %04x", at, es);
    return 0;
}
/* Afterwards: only what it changed.  To set the rest right, too, would hide what the translation leaves
 * undone (g_ds at 0x22BC8 did not exist for days).  What a far function may destroy holds rubbish. */
static void regs_out(int k, int size) {
    vga_over();
    for (int n = 0; n < 6; n++) if (gives >> n & 1 || (R.r[GPR[n][1]] ^ r0[GPR[n][1]]) & 0xFFFF) setlow(n, R16(GPR[n][1]));
    emsd();
    if (gives & E || R.s[ES] != es0) { TS(A3, segbase(R.s[ES])); w16(VARES, R.s[ES]); }
    if (R.s[DS] != ds0) { TS(A2, segbase(R.s[DS])); w16(VARDS, R.s[DS]); }
    if (compiled) {
        setlow(1, 0xDEAD); setlow(2, 0xDEAD); TS(A3, 0x7F000001); w16(VARES, 0xDEAD);
    }
    TS(SR, (T(SR) & 0xFF00) | R.cf | R.of << 1 | R.zf << 2 | R.sf << 3 | R.cf << 4);
    if (compiled) TS(SR, T(SR) ^ 0x1F);
}

/* ---- the reference --------------------------------------------------------------- */
static u32 sp_of(void) { return R16(SP); }
void pc_event(u64 when, int kind, int a, int b, int c);
static int keycode = -1;
static int tick(void) {             /* one timer interrupt, or one from the keyboard, start to end */
    if (!R.intf) return 0;
    u32 sp = sp_of(), at = pc_at(), ip = R.ip; int bm = brkmask; u32 ss = sp_stop; brkmask = 0; sp_stop = 0;
    if (keycode >= 0) pc_event(R.count, 0, keycode, 0, 0); else pc_tick();
    for (int n = 0; n < 3000000; n++) {
        if (pc_run(1) == STOP_ERROR) return lfail("reference: %s", err);
        if (n && sp_of() == sp && pc_at() == at && R.ip == ip) { brkmask = bm; sp_stop = ss; return 1; }
    }
    return lfail("the interrupt at %x did not return", at);
}
#define STARVE 400000
static int in_native; u32 inside[DIRTYMAX]; static u32 ninside;    /* what interrupts wrote during a routine of kind 4 */
static int ref_native(void) {       /* run a function or instruction the translation lacks */
    u32 k = xkind[pc_at()], at = pc_at();
    if (k == 3) {
        u32 sp = sp_of(); u16 cs = R.s[CS], ip = R.ip;
        brkmask = 0; int r = pc_run(1); brkmask = 1;
        if (r == STOP_ERROR) return lfail("reference: %s", err);
        if (r == STOP_EXIT) return lfail("the program ended");
        for (int n = 0; R.s[CS] != cs || R.ip == ip || (u16)(R.ip - ip) > 8 || sp_of() != sp; n++) {     /* back at `ip`: an interrupt came first */
            brkmask = 0; r = pc_run(1); brkmask = 1;
            if (r == STOP_ERROR || n > 10000000) return lfail("reference inside INT at %x: %s", at, err);
        }
        return 0;
    }
    sp_stop = sp_of(); brkmask = 0;
    for (int n = 0;; n++) {
        int r = pc_run(STARVE);
        if (r == STOP_BREAK) break;
        if (r == STOP_ERROR) return lfail("reference: %s", err);
        if (r == STOP_EXIT) return lfail("the program ended");
        u32 s = sp_stop, d = ndirty; sp_stop = 0; if (tick() < 0) return -1; sp_stop = s;
        if (in_native) while (d < ndirty && ninside < DIRTYMAX) inside[ninside++] = dirty[d++];
        if (n > 3000) return lfail("native %x does not come back", at);
    }
    sp_stop = 0; brkmask = 1;
    return 0;
}
u32 pend[DIRTYMAX]; static u32 npend;   /* written by interrupts while the reference waited */
u32 keep[DIRTYMAX];
static int ref_next(void) {
    npend = 0;
    extern u32 keep[]; u32 nkeep = 0;
    for (int n = 0;; n++) {
        int r = pc_run(STARVE);
        if (r == STOP_BREAK) break;
        if (r == STOP_ERROR) return lfail("reference: %s", err);
        if (r == STOP_EXIT) return lfail("the program ended");
        /* no event for long: it waits for the timer */
        memcpy(keep + nkeep, dirty, ndirty * 4); nkeep += ndirty; dirty_clear();
        if (tick() < 0) return -1;
        memcpy(pend + npend, dirty, ndirty * 4); npend += ndirty; dirty_clear();
        if (n > 20000 || npend > DIRTYMAX / 2 || nkeep > DIRTYMAX / 2) return lfail("the reference waits for ever at %x", pc_at());
    }
    for (u32 k = 0; k < nkeep; k++) { extern u32 dirty_at[]; u32 a = dirty_at[keep[k]]; if (ndirty < DIRTYMAX) dirty[ndirty++] = keep[k]; dirty_at[keep[k]] = a; }
    return 0;
}
static int t_run(u64 n) {           /* 1 event, 0 limit, <0 error */
    u64 end = tcount + n; int r = setjmp(out);
    if (r == 1) return 1;
    if (r == 2 && bad == 4) return lfail("68030: writes to %x, which is nobody's memory, at %x", strayed, T(PPC));
    if (r == 2) return lfail("68030: %s at %x", bad == 3 ? "video memory written as if it were memory" : bad ? "address out of memory" : "ran away", T(PPC));
    while (tcount < end) m68k_execute(2000);
    return 0;
}
static int t_next(void) {
    skip = T(PC);
    int waited = 0;
    for (int n = 0;; n++) {
        int r = t_run(1500000);
        if (r < 0) return -1;
        if (r == 1) break;
        if (!npend && n < 100) continue;
        if (!npend) return lfail("the translation does not reach the next event after %x, pc %x", trail[(ntrail - 1) & 255], T(PC));
        for (u32 k = 0; k < npend; k++) host[hostof(pend[k])] = refbyte(pend[k]);
        npend = 0;
        (void)waited;
    }
    for (u32 k = 0; k < npend; k++) host[hostof(pend[k])] = refbyte(pend[k]);
    npend = 0;
    return 0;
}
u8 ignore[MEMSIZE];
static int comparable(u32 i) { return !(i < MEMSIZE && ignore[i]) && !(i >= stack_lo && i <= stack_hi) && !(i >= 0xA0000 && i < 0xC0000) && i >= 0x500
    && !(i >= 0x76180 + cb_lo && i < 0x76180 + CB_HI) && !(i >= 0x70E80 + 0x71A && i < 0x70E80 + 0xC2C)
    && !(i >= 0x473C0 + 0x4C00 && i < 0x473C0 + 0x5548) && !(i >= 0x70E80 + 0x300 && i < 0x70E80 + 0x510); }      /* stacks of the drawing module and the engine */
u32 mism[4];
static int everything;              /* also what code outside the translation wrote; 2: but not outside the program, as
                                     * the sound card's driver, which an interrupt may call at any time */
static int compare(void) {
    if (R.s[SS] == 0x7618 && sp_of() < CB_HI && sp_of() - 0x40 < cb_lo) cb_lo = sp_of() - 0x40;
    for (u32 k = 0; k < ndirty; k++) { u32 i = dirty[k];
        if (!comparable(i) || (!own[dirty_at[i]] && !everything) || (everything == 2 && !dirty_at[i])) continue;
        if (refbyte(i) != host[hostof(i)]) { mism[0] = i; mism[1] = dirty_at[i]; mism[2] = tdirty_at[i]; return lfail("%s %x: reference %02x written at %x, translation %02x written at pc %x", kindof(i), i, refbyte(i), dirty_at[i], host[hostof(i)], tdirty_at[i]); } }
    for (u32 k = 0; k < ntdirty; k++) { u32 i = tdirty[k];
        if (!comparable(i)) continue;
        if (refbyte(i) != host[hostof(i)]) { mism[0] = i; mism[1] = dirty_at[i]; mism[2] = tdirty_at[i]; return lfail("%s %x: translation %02x written at pc %x, reference %02x written at %x", kindof(i), i, host[hostof(i)], tdirty_at[i], refbyte(i), dirty_at[i]); } }
    dirty_clear(); ntdirty = 0; tgen++;
    return 0;
}

static u32 mainsp;
/* start: both at the entry of `at` */
void lock_start(u32 pc, u32 a4, u32 a6, u32 a7) {
    static int init; if (!init) { m68k_init(); m68k_set_cpu_type(M68K_CPU_TYPE_68030); init = 1; }
    for (u32 i = 0; i < NIDX; i++) host[hostof(i)] = refbyte(i);
    w32(0, a7); w32(4, pc); w32(a7, plo); m68k_pulse_reset(); mainsp = a7;     /* main()'s return: over */
    TS(SR, 0x2700); TS(A7, a7); TS(A4, a4); TS(A6, a6); TS(A5, 0); TS(PC, pc);
    regs_over();
    manual_time = 1; dirty_on = 1; dirty_clear(); ntdirty = 0; tgen++; events = 0; ntrail = 0; bad = 0; brkmask = 1; lerr[0] = 0;
    stack_lo = stack_hi - 0x900; vga_odd = 0;
}
/* The reference is at the entry of the far function whose translation begins at `pc`: both run
 * it to its return, from the same memory.  For the sound driver, which the game calls at any time. */
extern int irq_hold; extern u64 next_event; extern u32 opl_log[][2], opl_n; u32 OPLRING;
int shadow(u32 pc, int result) {
    u32 sp = sp_of(), top = (R.s[SS] << 4) + sp, n0 = opl_n, a6, n; u16 ip = mem[top] | mem[top + 1] << 8, cs = mem[top + 2] | mem[top + 3] << 8;
    copy_over(); regs_over(); ntdirty = 0; tgen++; bad = 0; lerr[0] = 0;
    TS(A4, GTOP - 0x76180 - 0x7FFF); TS(A5, 0); TS(A6, a6 = GTOP + 1 - (top + 4)); w32(0xF000, plo); TS(A7, 0xF000); TS(PC, pc);
    w32(OPLRING, 0);
    stack_hi = top + 3; stack_lo = top - 0x600;
    irq_hold = 1;
    for (n = 0;; n++) {
        if (pc_run(1) == STOP_ERROR) return lfail("reference: %s", err);
        if (R.s[CS] == cs && R.ip == ip && sp_of() == (u16)(sp + 4)) break;
        if (n > 20000000) return lfail("the reference does not return");
    }
    irq_hold = 0; next_event = 0;
    back = plo; int r = t_run(20000000); back = 0;
    if (r < 0) return -1;
    if (r != 1 || T(A7) != 0xF004 || T(A6) != a6) return lfail("the translation does not return: %d, a7 %x, a6 %x not %x", r, T(A7), T(A6), a6);
    u32 k = r32(OPLRING);
    for (n = 0; n < k && n0 + n < opl_n; n++) { u32 v = host[OPLRING + 4 + n * 2] << 8 | host[OPLRING + 5 + n * 2];
        if (v != opl_log[n0 + n][1]) return lfail("register write %u: %04x, not %04x", n, v, opl_log[n0 + n][1]); }
    if (k != opl_n - n0) return lfail("%u register writes, not %u", k, opl_n - n0);
    if (result && (T(D0) ^ R.r[AX]) & 0xFFFF) return lfail("returns %x, not %x", T(D0) & 0xFFFF, R16(AX));
    if (result > 1 && (T(D3) ^ R.r[DX]) & 0xFFFF) return lfail("returns %x:, not %x:", T(D3) & 0xFFFF, R16(DX));
    everything = 1; r = compare(); everything = 0;
    return r < 0 ? -1 : (int)k;
}
/* a scancode arrives now; between two calls of lock_run */
int lock_key(int scan) { keycode = scan; int r = tick(); keycode = -1; if (r < 0) return r; copy_over(); emsd(); return r; }
/* locals that are read unset: the reference gets the byte the translation uses (emit.py, UNSET) */
struct { u32 at; s32 off; u32 val; } unsetfix[64]; u32 nunsetfix;
static void unset_fix(u32 at) { for (u32 k = 0; k < nunsetfix; k++) if (unsetfix[k].at == at) mem[LIN(R.s[SS], sp_of() - 2 + unsetfix[k].off)] = unsetfix[k].val; }
/* For tests: both stand at the entry of a far function.  Have them call another one first, at cs:ip and
 * at `pc`, with `n` words as arguments, [bp+6] first, and go on as if nothing had been. */
int calling; int call_ax, call_dx, call_d0, call_d3;         /* lock_run() sees to the end of it; and what the translation returns */
static struct { Regs r; u32 d[16], sr, here, at, sp, func; int n; u8 es[2]; } cl;
int lock_call(u32 cs, u32 ip, u32 pc, u16 *arg, int n) {
    u32 top = R.s[SS] << 4, sp = sp_of(); int k;
    if (calling) return lfail("one call at a time");
    cl.r = R; cl.sr = T(SR); cl.here = T(PC); cl.at = pc_at(); cl.n = n; cl.func = taddr[pc >> 1];
    for (k = 0; k < 16; k++) cl.d[k] = m68k_get_reg(0, M68K_REG_D0 + k);
    memcpy(cl.es, host + VARES, 2);
    #define PUSH(v) (sp -= 2, mem[top + sp] = (v) & 255, mem[top + sp + 1] = (v) >> 8, host[GTOP - top - sp] = (v) & 255, host[GTOP - top - sp - 1] = (v) >> 8)
    for (k = n - 1; k >= 0; k--) PUSH(arg[k]);
    cl.sp = sp;
    PUSH(R.s[CS]); PUSH(R.ip);
    R.r[SP] = (R.r[SP] & 0xFFFF0000u) | sp; R.s[CS] = cs; R.ip = ip;
    TS(A6, cl.d[14] + 4 + 2 * n); TS(A7, cl.d[15] - 4); w32(cl.d[15] - 4, cl.here); TS(PC, pc);
    if (pc_at() != cl.func && ref_next() < 0) return -1;
    if (pc_at() != cl.func) return lfail("call: the reference comes to %x, not to %x", pc_at(), cl.func);
    for (k = 0; k < (int)npend; k++) host[hostof(pend[k])] = refbyte(pend[k]);
    npend = 0; calling = 1;
    return 0;
}
static int call_end(void) {
    if (T(PC) != cl.here || T(A7) != cl.d[15] || T(A6) != cl.d[14] + 4 + 2 * cl.n) return lfail("call: %x comes back to pc %x, a6 %x, a7 %x", cl.func, T(PC), T(A6), T(A7));
    call_ax = R16(AX); call_dx = R16(DX); call_d0 = T(D0) & 0xFFFF; call_d3 = T(D3) & 0xFFFF; calling = 0;
    cl.r.count = R.count; cl.r.at = R.at; cl.r.stop = R.stop; cl.r.info = R.info; cl.r.intf = R.intf; R = cl.r;
    for (int k = 0; k < 16; k++) m68k_set_reg(M68K_REG_D0 + k, cl.d[k]);
    memcpy(host + VARES, cl.es, 2); regs_over(); TS(SR, cl.sr); dirty_clear(); ntdirty = 0; tgen++;
    return 0;
}
/* for fuzz.py: the arguments of some of the calls of each function that has a number in sampleof */
u16 sampleof[EXEMAX], samples[4096][24][12]; u32 nsamples[4096];
static void sample(u32 at) {
    static u32 seed = 1; u32 i = sampleof[at], n = nsamples[i]++, k = n; seed = seed * 1103515245 + 12345;
    if (n >= 24 && (k = (seed >> 8) % (n < 4000 ? n : 4000)) >= 24) return;
    for (int j = 0; j < 12; j++) { u32 a = LIN(R.s[SS], sp_of() + 4 + 2 * j); samples[i][k][j] = mem[a] | mem[a + 1] << 8; }
}
/* 0: went `n` events; -1: something differs (lerr) */
int lock_run(u64 n) {
    while (n--) {
        if (calling && pc_at() == cl.at && sp_of() == cl.sp && call_end() < 0) return -1;
        /* both stand at the same event */
        u32 at = pc_at(), pc = T(PC); u8 k = xkind[at];
        trail[ntrail++ & 255] = at;
        u32 low = (R.s[SS] << 4) + sp_of(); if (low < stack_lo + 0x800 && low > stack_hi - 0x8000) stack_lo = low - 0x800;
        if (tick_every && events % tick_every == tick_every - 1) { if (tick() < 0) return -1; copy_over(); emsd(); }
        events++;
        if (k == 1) unset_fix(at);
        if (sampleof[at]) sample(at);
        /* 0x17994 stores a creature's way in groups of four steps.  Those behind its end are made of
         * what lies far before the table DGROUP:0xBA, and never used: let both sides see the same.
         * DGROUP:0-2 is the end of the last overlay's stub, which DOS changes when it loads that overlay.
         * strcpy (0x13DB1) reads there, too: Esc at a typed question copies the answer from a null pointer (0x96B33). */
        if (at == 0x13DB1 && !(refbyte((R.s[SS] << 4) + sp_of() + 6) | refbyte((R.s[SS] << 4) + sp_of() + 7)))
            for (u32 a = 0x76180; a < 0x76183; a++) host[hostof(a)] = refbyte(a);
        if (at == 0x17994) for (u32 a = 0x76180 + 0xFCBE; a < 0x76180 + 0x10003; a++) { u32 b = a < 0x86180 ? a : a - 0x10000; host[hostof(b)] = refbyte(b); }
        if (R.s[SS] == 0x7618 && sp_of() < 0x8C74 && sp_of() > CB_HI) return lfail("DOS: the program's stack runs into its data at %x", at);
        if (vga_odd) return lfail("the VGA in another mode at %x", vga_odd);
        if (expss[at] && expss[at] != R.s[SS]) return lfail("stack segment %x at %x, not %x", R.s[SS], at, expss[at]);
        if (expds[at] && expds[at] != R.s[DS]) return lfail("data segment %x at %x, not %x", R.s[DS], at, expds[at]);
        if (k == 4) {               /* each runs its own to the return */
            u32 sp = sp_of(), a7 = T(A7), a6 = T(A6), size = tkind[pc >> 1] >> 4;
            memcpy(r0, R.r, sizeof r0); in_native = 1; ninside = 0;
            if (ref_native() < 0) return -1;
            in_native = 0;
            for (u32 k = 0; k < ninside; k++) host[hostof(inside[k])] = refbyte(inside[k]);
            back = r32(a7); int r = t_run(20000000); back = 0;
            if (r < 0) return -1;
            if (r != 1 || T(A7) != a7 + 4) return lfail("native %x does not come back in the translation", at);
            if ((u32)(a6 - T(A6)) != (u16)(sp_of() - sp - size)) return lfail("native %x takes other arguments off: %d", at, a6 - T(A6));
            u32 st = VSTATE ? r32(VSTATE) : 0; u8 la[4]; memcpy(la, host + VLATCH, 4); vga_over();
            if (st != r32(VSTATE)) return lfail("native %x leaves the VGA as %08x, not %08x", at, st, r32(VSTATE));
            if (memcmp(la, host + VLATCH, 4)) return lfail("native %x leaves another latch", at);
            if (size == 4 && at >= 0x11514 && at != 0x8160F /* returns nothing */ && ((T(D0) ^ R.r[AX]) & 0xFFFF)) return lfail("native %x returns %x, not %x", at, T(D0) & 0xFFFF, R16(AX));
            everything = 2; r = compare(); everything = 0; if (r < 0) return -1;
            if (xkind[pc_at()] && brk[pc_at()] & 1) { if (tkind[T(PC) >> 1] && taddr[T(PC) >> 1] == pc_at()) continue; npend = 0; }
            else if (ref_next() < 0) return -1;
        } else if (k == 2 || k == 3) {
            u32 sp = sp_of(), size = tkind[pc >> 1] >> 4;
            if (regs_in(k, size, at) < 0) return -1;
            if (ref_native() < 0) return -1;
            copy_over(); regs_out(k, size);
            if (k == 2 && size == 2) regs_all();
            if (k == 2) {           /* the callee's return, and arguments it took off */
                u32 a7 = T(A7), ret = r32(a7), gone = sp_of() - sp - (tkind[pc >> 1] >> 4);
                TS(A7, a7 + 4); TS(PC, ret); TS(A6, T(A6) - gone);
            } else TS(PC, pc + 6);
            if (k == 3) { u8 op = host[pc]; (void)op; TS(D7, (T(D7) & 0xFFFF0000u) | R16(AX)); }
            if (xkind[pc_at()] && brk[pc_at()] & 1) {       /* the reference is at its next event already */
                if (tkind[T(PC) >> 1] && taddr[T(PC) >> 1] == pc_at()) { if (compare() < 0) return -1; continue; }
                npend = 0;
            } else if (ref_next() < 0) return -1;
        } else if (ref_next() < 0) return -1;
        if (pc_at() == 0x1184C) {   /* exit() by 0x8A1F1: "Underworld can no longer run.  Error code XXXX." */
            u32 sp = LIN(R.s[SS], sp_of()), to = LIN(mem[sp + 2] | mem[sp + 3] << 8, mem[sp] | mem[sp + 1] << 8);
            if (org[to] - 1 == 0x8A279) {
                if (t_next() < 0) return -1;
                if (taddr[T(PC) >> 1] != 0x1184C) return lfail("order: the reference comes to exit(), the translation to %x", taddr[T(PC) >> 1]);
                if (compare() < 0) return -1;
                const u8 *c = mem + LIN(R.s[SS], R16(BP) - 0x26);
                return lfail("DOS: error code %c%c%c%c ends the program", c[0], c[1], c[2], c[3]);
            }
        }
        if (pc_at() == 0x1184C && !calling) {       /* exit(), where the start-up code goes after main() */
            back = plo; int r = t_run(20000000); back = 0;
            if (r < 0) return -1;
            if (T(A7) != mainsp + 4) return lfail("main() returns with a7 %x", T(A7));
            if ((T(D0) ^ mem[LIN(R.s[SS], sp_of() + 4)]) & 0xFF) return lfail("main() returns %x", T(D0) & 0xFFFF);
            return compare() < 0 ? -1 : 2;
        }
        if (t_next() < 0) return -1;
        at = pc_at();
        if (taddr[T(PC) >> 1] != at) return lfail("order: the reference comes to %x, the translation to %x (pc %x)", at, taddr[T(PC) >> 1], T(PC));
        if (compare() < 0) return -1;
    }
    return 0;
}
/* on to the entry of `at`: 1; not within `max` events: 0 */
int lock_until(u32 at, u64 max) {
    while (max--) { int r = lock_run(1); if (r) return r; if (!calling && pc_at() == at) return 1; }
    return 0;
}
/* All that no comparison looks at made the same, but for the stack in use: a wrong pointer finds the same there */
void lock_even(void) {
    extern u8 *even_host; extern u32 even_top, even_ems; even_host = host; even_top = GTOP; even_ems = EMSTOP;
    u32 sp = (R.s[SS] << 4) + sp_of();
    for (u32 i = 0; i < VIDX; i++) if (i < 0xA0000 ? i < sp || i > stack_hi + 0x400 : i >= 0x100000) host[hostof(i)] = refbyte(i);
    dirty_clear(); ntdirty = 0; tgen++;
}
void lock_fresh(void) { dirty_clear(); ntdirty = 0; tgen++; }       /* after the memory was put back */
/* 1: the call has come back, and nothing has run since; 0: not within `max` events */
int lock_through(int max) {
    for (;; max--) {
        if (calling && pc_at() == cl.at && sp_of() == cl.sp) return call_end() < 0 ? -1 : 1;
        if (max <= 0) return 0;
        int r = lock_run(1); if (r) return r;
    }
}
u32 t_reg(int k) { return m68k_get_reg(0, k); }
