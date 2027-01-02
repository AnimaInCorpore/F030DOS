/* PANZER.EXE on the reference PC and its translation on a 68030, side by side.
 *
 * Both run from one event to the next: the entry of a function, an INT, a port, a call into the display driver.
 * At each the sequence must agree, the registers that are still needed must agree, and every byte that either side
 * wrote must be the same.  What the translation does not contain (DOS, the driver) is run by the reference alone and
 * its effects are copied over.  Interrupts, the timer's and the sound card's, come at events and not by the clock.  What
 * the sound library's timer calls and the effects driver's handler run on both sides in the same way, from event to
 * event; the library's own handler, which rt/falcon/host.s stands for, is the reference's alone.
 * Shape after games/uw2/translate/pc/lock.c.  Target artefact: no DOS counterpart. */
#include "pc.h"
#include <setjmp.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include "m68k.h"

#define HOST 0x1000000
u8 host[HOST + 8];
u32 TOP, memtop_l;                  /* the byte with the linear address L is at TOP - 1 - L */
u32 plo, phi, vhi;                  /* the translation, its variables behind it */
u8 tkind[HOST / 2]; u32 taddr[HOST / 2];                /* by address: 1 a function begins, 2 the reference alone, 3 a block, 4 the end of what is written by hand */
u8 xkind[VMAX], xlen[VMAX]; u32 xneed[VMAX];            /* by vaddr: the same, the instruction's length, registers needed */
u8 own[VMAX];                       /* instructions that are in the translation */
u8 whole[VMAX];                     /* a function that is one step: its calls are no events */
u32 host_of[VMAX];                  /* the address of an event or a block in the translation */
u8 nocmp[MEMSIZE];                  /* where the translation has jumps in the sound drivers */
/* DOS: 0x651F3, the sound library's timer interrupt: it calls what is due at 652A0h, on a stack of its own */
#define AIL_CALLS 0x652A0
#define AIL_BACK 0x652A6
#define AIL_STACK 0x1E77A8
#define AIL_TOP 0x1E7BA8
static const u32 HANDLER[3] = {0x78654, 0x786AC, 0x7872B};      /* the effects driver's (drivers.py) */
u32 stack_lo, stack_hi;             /* linear; never compared */
u32 tdirty[DIRTYMAX], ntdirty, tseen[MEMSIZE], tgen = 1, tdirty_at[MEMSIZE];
char lerr[1024];
u64 events, tcount, nests, nest_events, ticked;         /* nests: parts of interrupts run on both sides */
u32 trail[256], ntrail, tick_every = 400;
extern u32 dirty_at[];
u32 pcs[65536]; u16 npcs;            /* the last instructions of the 68030 */
u32 ecount[VMAX];                  /* how often both sides came to an event */
u32 lwatch;                         /* report the translation's writes to this linear address */

static inline s32 guest(u32 a) { u32 l = TOP - 1 - a; return l < memtop_l ? (s32)l : -1; }
static inline u32 hostof(u32 l) { return TOP - 1 - l; }

static int bad; static u32 strayed;
unsigned int m68k_read_memory_8(unsigned int a) { if (a >= HOST) { bad = 1; strayed = a; return 0; } return host[a]; }
unsigned int m68k_read_memory_16(unsigned int a) { if (a >= HOST - 1) { bad = 1; strayed = a; return 0; } return host[a] << 8 | host[a + 1]; }
unsigned int m68k_read_memory_32(unsigned int a) { if (a >= HOST - 3) { bad = 1; strayed = a; return 0; } return __builtin_bswap32(*(u32 *)(host + a)); }
unsigned int m68k_read_disassembler_8(unsigned int a) { return m68k_read_memory_8(a); }
unsigned int m68k_read_disassembler_16(unsigned int a) { return m68k_read_memory_16(a); }
unsigned int m68k_read_disassembler_32(unsigned int a) { return m68k_read_memory_32(a); }
static inline void put(u32 a, u8 v) {
    if (a >= HOST) { bad = 2; strayed = a; return; }
    s32 i = guest(a);
    if (i < 0) { if (a >= plo && a - phi >= vhi - phi) { bad = 4; strayed = a; return; } host[a] = v; return; }     /* below the translation: its stack */
    if (i - 0xA0000 < 0x10000u) { bad = 3; strayed = a; return; }
    host[a] = v;
    if (lwatch && i == (s32)lwatch) fprintf(stderr, "event %llu: translation %x = %02x at pc %x\n", (unsigned long long)events, i, v, m68k_get_reg(0, M68K_REG_PPC));
    tdirty_at[i] = m68k_get_reg(0, M68K_REG_PPC);
    if (tseen[i] != tgen) { tseen[i] = tgen; if (ntdirty < DIRTYMAX) tdirty[ntdirty++] = i; }
}
void m68k_write_memory_8(unsigned int a, unsigned int v) { put(a, v); }
void m68k_write_memory_16(unsigned int a, unsigned int v) { put(a, v >> 8), put(a + 1, v); }
void m68k_write_memory_32(unsigned int a, unsigned int v) { put(a, v >> 24), put(a + 1, v >> 16), put(a + 2, v >> 8), put(a + 3, v); }

#ifdef BLOCKS
u8 ran[HOST / 2];                   /* the 68030 has been there */
#endif
static jmp_buf out; static u32 skip, deaf, deaf_a7; u32 back;       /* deaf: no events until it comes back to there */
void lock_hook(unsigned int pc) {
    tcount++; pcs[npcs++] = pc;
#ifdef BLOCKS
    if (pc < HOST) ran[pc >> 1] = 1;
#endif
    if (back && pc == back && !bad) longjmp(out, 1);
    if (deaf && pc == deaf && m68k_get_reg(0, M68K_REG_A7) == deaf_a7 && !bad) { deaf = 0; longjmp(out, 1); }
#ifdef BLOCKS
    if (pc < HOST && host[pc] >= 0xF0) bad = 5;     /* Musashi passes over some of these */
#endif
    if (pc < plo || pc >= phi || bad) {
        if (guest(pc) >= 0 && !bad && host[pc] == 0x4E && host[pc + 1] == 0xF9) return;     /* a jump on the way to a function called by its address */
        longjmp(out, 2);
    }
    if (!deaf && tkind[pc >> 1] && pc != skip) longjmp(out, 1);
    skip = 0;
}
void lock_exit(int n) { bad = 5; strayed = 0; longjmp(out, 2); }      /* Musashi meets what the 68030 does not have */
#define T(r) m68k_get_reg(0, M68K_REG_##r)
#define TS(r, v) m68k_set_reg(M68K_REG_##r, v)
#define TS_(r, v) m68k_set_reg(r, v)
static u32 r32(u32 a) { return __builtin_bswap32(*(u32 *)(host + a)); }
static void w32(u32 a, u32 v) { *(u32 *)(host + a) = __builtin_bswap32(v); }
static int lfail(const char *f, ...) { va_list v; va_start(v, f); vsnprintf(lerr, sizeof lerr, f, v); va_end(v); return -1; }
static void copy_over(void) { for (u32 k = 0; k < ndirty; k++) if (dirty[k] < memtop_l) host[hostof(dirty[k])] = mem[dirty[k]]; dirty_clear(); }

/* the registers: d0-d5, a4 = TOP - ebp, a6 = TOP - esp */
static const int GPR[8] = {M68K_REG_D0, M68K_REG_D2, M68K_REG_D3, M68K_REG_D1, M68K_REG_A6, M68K_REG_A4, M68K_REG_D4, M68K_REG_D5};
static const char *NAME[8] = {"eax", "ecx", "edx", "ebx", "esp", "ebp", "esi", "edi"};
static u32 treg(int k) { u32 v = m68k_get_reg(0, GPR[k]); return k == SP || k == BP ? TOP - v : v; }
static void tset(int k, u32 v) { m68k_set_reg(GPR[k], k == SP || k == BP ? TOP - v : v); }
static int regs_same(u32 need, u32 at, const char *when) {
    for (int k = 0; k < 8; k++) {
        if (k == SP) continue;
        u32 m = (need >> 3 * k & 1 ? 0xFF : 0) | (need >> 3 * k & 2 ? 0xFF00 : 0) | (need >> 3 * k & 4 ? 0xFFFF0000u : 0);
        if ((treg(k) ^ R.r[k]) & m) return lfail("%s %x: %s is %x in the translation, not %x (of which %x counts)", when, at, NAME[k], treg(k), R.r[k], m);
    }
    return 0;
}

/* ---- the reference --------------------------------------------------------------- */
extern int brkmask, manual_time, poll_now; void pc_tick(void); int irq_due(void);
static int nested, brknow = 1; static u32 end_ip, end_sp;       /* an interrupt's part on both sides, and where it ends */
static int nest(u32 ip, u32 sp);
/* A timer interrupt, and the sound card's if there is one, start to end; keys and mouse come with it.  both: the
 * translation is at the same place and does its part, too. */
static int tick(int both) {
    if (!R.intf || nested) return 0;
    u32 sp = R.r[SP], ip = R.ip; int bm = brkmask;
    poll_now = 1; pc_tick(); next_event = 0;
    for (int n = 0; n < 3000000; n++) {
        int call = both && pc_at() == AIL_CALLS && R.r[SI] < 0x40;      /* the seventeenth hands on to the PC's clock */
        brkmask = both ? 4 : 0;
        int r = pc_run(1);
        if (r == STOP_ERROR) return lfail("reference: %s", err);
        poll_now = 0;
        if (call && nest(code_l(AIL_BACK), R.r[SP] + 4) < 0) return -1;
        if (r == STOP_BREAK && nest(ip, sp) < 0) return -1;
        if (R.r[SP] == sp && R.ip == ip && !irq_due()) { brkmask = bm; return 1; }
    }
    return lfail("the interrupt at %x did not return", pc_at());
}
u32 starve = 20000;                 /* instructions without an event: it waits for the timer */
static int ref_native(void) {       /* the reference alone: the instruction it stands at, to the one behind it */
    u32 at = pc_at(), sp = R.r[SP], to = R.ip + xlen[at];
    brkmask = 0;
    for (u32 n = 0, k = 0;; n++) {
        int r = pc_run(1);
        if (r == STOP_ERROR) return lfail("reference: %s", err);
        if (r == STOP_EXIT) return lfail("the program ended with %d", R.info);
        if (R.ip == to && R.r[SP] == sp) break;
        if (n == 2000000) { n = 0; if (tick(0) < 0) return -1; brkmask = 0; if (++k > 200) return lfail("what is called at %x does not come back", at); }
    }
    brkmask = brknow;
    return 0;
}
u32 pend[DIRTYMAX]; static u32 npend;   /* written by interrupts while the reference waited */
static u32 keep[DIRTYMAX], keepat[DIRTYMAX];
static int ref_next(void) {
    npend = 0; u32 nkeep = 0;
    for (int n = 0;; n++) {
        int r = pc_run(starve);
        if (r == STOP_BREAK) break;
        if (r == STOP_ERROR) return lfail("reference: %s", err);
        if (r == STOP_EXIT) return lfail("the program ended with %d", R.info);
        if (n % 10 != 9 && n < 10) continue;
        for (u32 k = 0; k < ndirty; k++) { keep[nkeep] = dirty[k]; keepat[nkeep++] = dirty_at[dirty[k]]; }
        dirty_clear();
        if (nested) return lfail("the interrupt waits for ever at %x", pc_at());
        if (tick(0) < 0) return -1;
        memcpy(pend + npend, dirty, ndirty * 4); npend += ndirty; dirty_clear();
        if (n > 200000 || npend > DIRTYMAX / 2 || nkeep + 0x40000 > DIRTYMAX) return lfail("the reference waits for ever at %x", pc_at());
    }
    for (u32 k = 0; k < nkeep; k++) { if (ndirty < DIRTYMAX) dirty[ndirty++] = keep[k]; dirty_at[keep[k]] = keepat[k]; }
    return 0;
}
/* ---- the translation ------------------------------------------------------------- */
static int t_run(u64 n) {           /* 1 event, 0 limit, <0 error */
    u64 end = tcount + n; int r = setjmp(out);
    if (r == 1) return 1;
    if (r == 2) {
        const char *w = bad == 1 ? "reads from" : bad == 2 ? "writes to" : bad == 3 ? "writes to video memory," : bad == 4 ? "writes to nobody's memory," : bad == 5 ? "no instruction, bad" : "ran away to";
        return lfail("68030: %s %x at pc %x, before that %x", w, bad ? strayed : T(PC), T(PPC), pcs[(u16)(npcs - 3)]);
    }
    while (tcount < end) m68k_execute(2000);
    return 0;
}
/* both through the whole function at whose entry they are.  1: the reference is at its next event already */
static int through_it(void) {
    u32 to = *(u32 *)(mem + R.r[SP]), sp = R.r[SP] + 4, a7 = T(A7), at = pc_at();
    brkmask = 0;
    for (u32 n = 0; R.ip != to || R.r[SP] != sp; n++) {
        int r = pc_run(1);
        if (r == STOP_ERROR) return lfail("reference: %s", err);
        if (R.r[SP] < stack_lo + 0x100 && R.r[SP] > AIL_TOP) stack_lo = R.r[SP] - 0x100;
        if (n == 50000000) return lfail("the reference does not come back from %x", at);
    }
    brkmask = brknow;
    deaf = r32(a7); deaf_a7 = a7 + 4; skip = T(PC);
    for (int n = 0;; n++) {
        int r = t_run(3000000);
        if (r < 0) return -1;
        if (r == 1) break;
        if (n == 30) return lfail("the translation does not come back from %x, pc %x", at, T(PC));
    }
    return xkind[pc_at()] != 0;
}
static int t_next(void) {
    skip = T(PC);
    for (int n = 0;; n++) {
        int r = t_run(3000000);
        if (r < 0) return -1;
        if (r == 1) break;
        if (!npend && n < 30) continue;
        if (!npend) return lfail("the translation does not reach the next event after %x, pc %x", trail[(ntrail - 1) & 255], T(PC));
        for (u32 k = 0; k < npend; k++) if (pend[k] < memtop_l) host[hostof(pend[k])] = mem[pend[k]];
        npend = 0;
    }
    for (u32 k = 0; k < npend; k++) if (pend[k] < memtop_l) host[hostof(pend[k])] = mem[pend[k]];
    npend = 0;
    return 0;
}
u64 compared;                       /* bytes: so that a harness that looks at nothing shows */
static int comparable(u32 i) { return i < memtop_l && !(i >= stack_lo && i <= stack_hi) && !nocmp[i] && i - AIL_STACK >= AIL_TOP - AIL_STACK; }
u32 mism[4];
static int compare(void) {
    if (R.r[SP] < stack_lo + 0x100 && R.r[SP] > AIL_TOP) stack_lo = R.r[SP] - 0x100;    /* every function's entry is an event: the stack's lowest place */
    if (!host[phi + 3] != !R.intf) return lfail("interrupts are %s in the translation at %x, not in the reference", host[phi + 3] ? "on" : "off", pc_at());
    for (u32 k = 0; k < ndirty; k++) { u32 i = dirty[k];
        if (!comparable(i) || !own[dirty_at[i]]) continue;
        compared++;
        if (mem[i] != host[hostof(i)]) { mism[0] = i; mism[1] = dirty_at[i]; mism[2] = tdirty_at[i]; return lfail("memory %x: reference %02x written at %x, translation %02x, last written at pc %x", i, mem[i], dirty_at[i], host[hostof(i)], tdirty_at[i]); } }
    for (u32 k = 0; k < ntdirty; k++) { u32 i = tdirty[k];
        if (!comparable(i)) continue;
        if (mem[i] != host[hostof(i)]) { mism[0] = i; mism[1] = dirty_at[i]; mism[2] = tdirty_at[i]; return lfail("memory %x: translation %02x written at pc %x, reference %02x, last written at %x", i, host[hostof(i)], tdirty_at[i], mem[i], dirty_at[i]); } }
    dirty_clear(); ntdirty = 0; tgen++;
    return 0;
}
/* both at the entry of the function whose translation begins at pc */
static u32 start_a3;
void lock_start(u32 pc, u32 a3) {
    start_a3 = a3;
    static int init; if (!init) { m68k_init(); m68k_set_cpu_type(M68K_CPU_TYPE_68030); init = 1; }
    for (u32 i = 0; i < memtop_l; i++) host[hostof(i)] = mem[i];
    w32(0, 0xF000); w32(4, pc); w32(0xF000, 0x5550); m68k_pulse_reset();
    TS(SR, 0x2300); TS(A7, 0xF000); TS(A5, TOP); TS(A3, a3); TS(PC, pc);
    for (int k = 0; k < 8; k++) tset(k, R.r[k]);
    TS(A6, TOP - R.r[SP] - 4);
    manual_time = 1; dirty_on = 1; dirty_clear(); ntdirty = 0; tgen++; events = 0; ntrail = 0; nested = 0; back = 0; brknow = 1; nests = nest_events = ticked = 0;
    for (int k = 0; k < 3; k++) brk[HANDLER[k]] |= 4;
    bad = 0; brkmask = 1; lerr[0] = 0; npend = 0; deaf = 0;
    stack_lo = R.r[SP] - 0x100;
}
static int one(void) {              /* from this event to the next.  1: the interrupt's part ends here; -1: something differs */
    u32 at = pc_at(), pc = T(PC); u8 k = xkind[at];
    trail[ntrail++ & 255] = at; ecount[at]++; events++;
    if (k == 2) {
        u32 r0[8]; memcpy(r0, R.r, sizeof r0);
        if (regs_same(xneed[at], at, "at") < 0) return -1;
        if (treg(SP) != R.r[SP]) return lfail("at %x: esp is %x in the translation, not %x", at, treg(SP), R.r[SP]);
        if (ref_native() < 0) return -1;
        copy_over();
        for (int j = 0; j < 8; j++) if (j != SP && (R.r[j] != r0[j] || j == AX)) tset(j, R.r[j]);
        TS(SR, (T(SR) & 0xFF00) | R.cf | R.of << 1 | R.zf << 2 | R.sf << 3 | R.cf << 4);
        TS(PC, pc + 6);
        TS(D6, 0xBAD0BAD1), TS(D7, 0xBAD2BAD3), TS(A0, 0xBAD4BAD5), TS(A1, 0xBAD6BAD7), TS(A2, 0xBAD8BAD9);   /* scratch: the Falcon's side may use them */
        host[phi] = R.s[ES] >> 8; host[phi + 1] = (u8)R.s[ES];                  /* rt_es */
        if (xkind[pc_at()]) {   /* the reference is at its next event already */
            if (tkind[T(PC) >> 1] && taddr[T(PC) >> 1] == pc_at()) return 0;
            npend = 0;
        } else if (ref_next() < 0) return -1;
    } else {
        int r = k == 1 && whole[at] ? through_it() : 0;
        if (r < 0) return -1;
        if (!r && ref_next() < 0) return -1;
        if (r && tkind[T(PC) >> 1]) goto there;
    }
    if (t_next() < 0) return -1;
there:
    at = pc_at(); pc = T(PC);
    if (nested) {
        int a = R.ip == end_ip && R.r[SP] == end_sp, b = pc == back;
        if (a != b) return lfail("the interrupt's part ends in the %s alone: the reference is at %x, the translation at pc %x", a ? "reference" : "translation", at, pc);
        if (a) {
            if (code_v(end_ip) != AIL_BACK) host[phi + 3] = R.intf ? 0xFF : 0;      /* IRET gets it back; there is none here */
            return compare() < 0 ? -1 : 1;
        }
    }
    if (taddr[pc >> 1] != at) return lfail("order: the reference comes to %x, the translation to %x (pc %x)", at, taddr[pc >> 1], pc);
    if (compare() < 0) return -1;
    if (xkind[at] == 4) tset(CX, R.r[CX]), tset(DX, R.r[DX]);       /* the end of what is written by hand: left undefined */
    if (xkind[at] & 1) {
        if (xkind[at] == 1 && treg(SP) - 4 != R.r[SP]) return lfail("entry of %x: esp is %x in the translation, not %x", at, treg(SP) - 4, R.r[SP]);
        if (regs_same(xneed[at], at, "entry of") < 0) return -1;
    }
    return 0;
}
#define NBACK 0x8000u               /* where the translation comes back to from one: nothing is there */
static int nest(u32 ip, u32 sp) {
    static const int ALL[] = {M68K_REG_D0, M68K_REG_D1, M68K_REG_D2, M68K_REG_D3, M68K_REG_D4, M68K_REG_D5, M68K_REG_D6, M68K_REG_D7,
        M68K_REG_A0, M68K_REG_A1, M68K_REG_A2, M68K_REG_A3, M68K_REG_A4, M68K_REG_A5, M68K_REG_A6, M68K_REG_A7, M68K_REG_SR, M68K_REG_PC};
    u32 keep[18], vars = r32(phi), at = pc_at(), e = code_v(ip), a7 = T(A7); u64 e0 = events; int r;
    if (xkind[at] != 1) return lfail("the interrupt calls %x, which is no function here", at);
    for (int k = 0; k < 18; k++) keep[k] = m68k_get_reg(0, ALL[k]);
    copy_over();                    /* what the handler has done before */
    host[phi] = R.s[ES] >> 8; host[phi + 1] = (u8)R.s[ES]; host[phi + 2] = R.df ? 0xFF : 0; host[phi + 3] = R.intf ? 0xFF : 0;
    TS(A5, TOP); TS(A3, start_a3);                          /* what is written by hand has other things there */
    for (int k = 0; k < 8; k++) tset(k, R.r[k]);
    TS(A6, TOP - R.r[SP] - 4); TS(A7, a7 - 4); w32(a7 - 4, NBACK); TS(PC, host_of[at]);
    TS(D6, 0xBAD0BAD1), TS(D7, 0xBAD2BAD3), TS(A0, 0xBAD4BAD5), TS(A1, 0xBAD6BAD7), TS(A2, 0xBAD8BAD9);
    nested = 1; back = NBACK; end_ip = ip; end_sp = sp; brk[e] |= 2; brkmask = brknow = 3;
    while (!(r = one())) if (events - e0 > 2000000) return lfail("the interrupt's part at %x does not end", at);
    nested = 0; back = 0; brk[e] &= ~2; brknow = 1; nests++; nest_events += events - e0; events = e0;
    for (int k = 0; k < 18; k++) TS_(ALL[k], keep[k]);
    w32(phi, vars);
    return r < 0 ? -1 : 0;
}
int lock_run(u64 n) {               /* 0: went n events; -1: something differs (lerr) */
    while (n--) {
        if (tick_every && events % tick_every == tick_every - 1) { int r = tick(1); if (r < 0) return -1; ticked += r; copy_over(); }
        if (one() < 0) return -1;
    }
    return 0;
}
u32 t_reg(int k) { return m68k_get_reg(0, k); }
/* One call of a whole function from where the reference is, with the same memory on both sides: 0, or -1 (lerr).  need: three bits for each register that somebody reads behind it.  ground.py */
int lock_call(u32 v, u32 need) {
    u32 sp = R.r[SP] -= 4, ip = R.ip;
    *(u32 *)(mem + sp) = ip; R.ip = code_l(v); R.at = v; *(u32 *)(host + hostof(sp) - 3) = __builtin_bswap32(ip);
    dirty_clear(); ntdirty = 0; tgen++; dirty_on = 1; bad = 0; lerr[0] = 0; brkmask = 0; brknow = 0; manual_time = 1; stack_lo = sp - 0x100;
    for (int k = 0; k < 8; k++) tset(k, R.r[k]);
    TS(A6, TOP - sp - 4); TS(A5, TOP); TS(A3, start_a3); TS(A7, 0xF000); w32(0xF000, NBACK); TS(PC, host_of[v]);
    TS(D6, 0xBAD0BAD1), TS(D7, 0xBAD2BAD3), TS(A0, 0xBAD4BAD5), TS(A1, 0xBAD6BAD7), TS(A2, 0xBAD8BAD9);
    if (through_it() < 0) return -1;
    if (T(A3) != start_a3 || T(A5) != TOP) return lfail("a3 or a5 is %x, %x", T(A3), T(A5));
    if (treg(SP) != R.r[SP]) return lfail("esp is %x in the translation, not %x", treg(SP), R.r[SP]);
    if (regs_same(need, v, "after") < 0) return -1;
    return compare();
}
#ifdef BLOCKS
#include "blocks.h"
#endif
