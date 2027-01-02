/* The program on the reference PC and its translation on a 68030, side by side.
 *
 * Both run from one event to the next: the entry of a function.  There the order must be the
 * same, the registers, the stack pointer, and every byte that either side wrote.  What the
 * translation lacks (natives.py: DOS, hardware, the sound card) is run by the reference only
 * and its effects are copied over, as are those of the interrupts, which are given at events
 * and not by the clock.  With sound the timer's calls the music's engine: that part runs on both
 * sides again, event by event, within the interrupt.  Target artefact: no DOS counterpart. */
#include "pc.h"
#include <setjmp.h>
#include <stdlib.h>
#include <string.h>
#include "m68k.h"

#define HOST 0x1400000
#define TOP  MEMSIZE                /* host address TOP - 1 - L is the PC's byte L */
u8 host[HOST];
u8 xkind[CODED];                    /* by address: 1 function, 2 native, 3 where the engine's tick returns to */
u8 tkind[HOST / 2]; u32 taddr[HOST / 2];
u32 tdirty[DIRTYMAX], ntdirty, tseen[MEMSIZE], tgen = 1, tdirty_at[MEMSIZE];
u32 plo, phi;                       /* where the translation lies */
u32 stack_lo, stack_hi;             /* the program's stack */
u64 events, tcount; u32 trail[256], ntrail, tick_every = 400;
char lerr[1024];
u32 watch;                          /* a PC address whose writes the translation reports */
u32 pcs[65536]; u16 npcs;
u64 calls_of[CODED];
/* the sound drivers, which the game loads itself: where their data points to functions, in the 68030's addresses;
 * begin, end and entry of each; the engine's tick */
u32 drvptr[1024][2], ndrvptr, module[2][3], etick;
#define LOADER 0x1B2284             /* returns where a driver is */
#define ENGINE module[0][0]

u64 within;                         /* events of the engine's ticks; `events` counts them too */
static int bad;
unsigned int m68k_read_memory_8(unsigned int a) { if (a >= HOST) { bad = 1; return 0; } return host[a]; }
unsigned int m68k_read_memory_16(unsigned int a) { if (a >= HOST - 1) { bad = 1; return 0; } return host[a] << 8 | host[a + 1]; }
unsigned int m68k_read_memory_32(unsigned int a) { if (a >= HOST - 3) { bad = 1; return 0; } return __builtin_bswap32(*(u32 *)(host + a)); }
unsigned int m68k_read_disassembler_8(unsigned int a) { return m68k_read_memory_8(a); }
unsigned int m68k_read_disassembler_16(unsigned int a) { return m68k_read_memory_16(a); }
unsigned int m68k_read_disassembler_32(unsigned int a) { return m68k_read_memory_32(a); }
#define T(r) m68k_get_reg(0, M68K_REG_##r)
#define TS(r, v) m68k_set_reg(M68K_REG_##r, v)
static inline void put1(u32 a, u8 v) {
    if (a >= TOP) { if (a >= HOST || a >= plo && a < phi) bad = 2; else host[a] = v; return; }
    host[a] = v;
    u32 i = TOP - 1 - a;
    if (watch && i == watch) fprintf(stderr, "event %u: %05x = %02x at pc %x\n", (u32)events, i, v, T(PPC));
    tdirty_at[i] = T(PPC);
    if (tseen[i] != tgen) { tseen[i] = tgen; if (ntdirty < DIRTYMAX) tdirty[ntdirty++] = i; }
}
void m68k_write_memory_8(unsigned int a, unsigned int v) { put1(a, v); }
void m68k_write_memory_16(unsigned int a, unsigned int v) { put1(a, v >> 8), put1(a + 1, v); }
void m68k_write_memory_32(unsigned int a, unsigned int v) { put1(a, v >> 24), put1(a + 1, v >> 16), put1(a + 2, v >> 8), put1(a + 3, v); }

void served_at(u32 what, u32 at);
static jmp_buf out; static u32 skip, back;
void lock_hook(unsigned int pc) {
    tcount++; pcs[npcs++] = pc;
    if (bad) longjmp(out, 2);
    if (pc < plo || pc >= phi) longjmp(out, 3);         /* a call through a pointer that leads out of the program */
    if (back) { if (pc == back) longjmp(out, 1); return; }
    if (tkind[pc >> 1] && pc != skip) longjmp(out, 1);
    skip = 0;
}
static void w32(u32 a, u32 v) { *(u32 *)(host + a) = __builtin_bswap32(v); }
static u32 r32(u32 a) { return __builtin_bswap32(*(u32 *)(host + a)); }
static int lfail(const char *f, ...) { __builtin_va_list v; __builtin_va_start(v, f); vsnprintf(lerr, sizeof lerr, f, v); __builtin_va_end(v); return -1; }
static u32 mapped(u32 v) { return v >= plo && v < phi && taddr[v >> 1] ? taddr[v >> 1] : v; }

static void copy_over(void) { for (u32 k = 0; k < ndirty; k++) host[TOP - 1 - dirty[k]] = mem[dirty[k]]; dirty_clear(); }
static const int GPR[7][2] = {{M68K_REG_D0, EAX}, {M68K_REG_D1, EBX}, {M68K_REG_D2, ECX}, {M68K_REG_D3, EDX}, {M68K_REG_D4, ESI}, {M68K_REG_D5, EDI}, {M68K_REG_D6, EBP}};
static const char *const NAME[7] = {"eax", "ebx", "ecx", "edx", "esi", "edi", "ebp"};
static void regs_over(void) { for (int k = 0; k < 7; k++) m68k_set_reg(GPR[k][0], R.r[GPR[k][1]]); }

/* ---- the reference --------------------------------------------------------------- */
static int keycode = -1; int last_keys;
int answer[16], answers;          /* scancodes for a DOS call that waits: ref_native gives them */
extern int brkmask, irq_held; extern u32 sp_stop; int irq_waits(void);
#define SB 0x80                     /* the sound card's interrupt comes only while the reference is alone */
static int is_event(void) { return is_code(R.ip) ? xkind[R.ip] : 0; }
static int engine_tick(void);
static int tick(int both) {         /* one interrupt, start to end; both: the translation stands at the same event */
    if (!R.intf) return 0;
    u32 sp = R.r[ESP], ip = R.ip; int bm = brkmask; u32 ss = sp_stop; brkmask = 0; sp_stop = 0; irq_held = 0;
    if (keycode >= 0) pc_event(R.count, 0, keycode, 0, 0); else pc_tick();
    next_event = 0;
    for (int n = 0; n < 30000000; n++) {
        if (pc_run(1) == STOP_ERROR) return lfail("reference: %s", err);
        if (both && etick && R.ip == taddr[etick >> 1]) { irq_held = SB; if (engine_tick() < 0) return -1; brkmask = 0; irq_held = 0; }
        if (n && R.r[ESP] == sp && R.ip == ip && !(irq_waits() & SB)) { brkmask = bm; sp_stop = ss; irq_held = SB; return 1; }
    }
    return lfail("the interrupt at %x did not return", ip);
}
#define STARVE 400000
static int ref_native(void) {       /* a function the translation lacks: to its return */
    u32 at = R.ip;
    sp_stop = R.r[ESP]; brkmask = 0; irq_held = 0;
    for (int n = 0;; n++) {
        int r = pc_run(STARVE);
        if (r == STOP_BREAK) break;
        if (r == STOP_ERROR) return lfail("reference: %s", err);
        if (r == STOP_EXIT) return lfail("the program ended");
        u32 s = sp_stop; sp_stop = 0;
        if (n && answers) { keycode = answer[0]; answers--; memmove(answer, answer + 1, sizeof answer - sizeof *answer); }    /* it waits for a key */
        int t = tick(0); keycode = -1; if (t < 0) return -1;
        sp_stop = s; brkmask = 0; irq_held = 0;
        if (n > 3000) return lfail("native %x does not come back", at);
    }
    sp_stop = 0; brkmask = 1; irq_held = SB;
    return 0;
}
static u32 pend[DIRTYMAX], npend, keep[DIRTYMAX];       /* written by interrupts while the reference waited; and before them */
static int ref_next(void) {
    npend = 0; u32 nkeep = 0;
    for (int n = 0;; n++) {
        int r = pc_run(STARVE);
        if (r == STOP_BREAK) break;
        if (r == STOP_ERROR) return lfail("reference: %s", err);
        if (r == STOP_EXIT) return lfail("the program ended");
        memcpy(keep + nkeep, dirty, ndirty * 4); nkeep += ndirty; dirty_clear();       /* no event for long: it waits for the timer */
        if (tick(0) < 0) return -1;
        memcpy(pend + npend, dirty, ndirty * 4); npend += ndirty; dirty_clear();
        if (n > 20000 || npend > DIRTYMAX / 2 || nkeep > DIRTYMAX / 2) return lfail("the reference waits for ever at %x", R.ip);
    }
    for (u32 k = 0; k < nkeep && ndirty < DIRTYMAX; k++) dirty[ndirty++] = keep[k];
    return 0;
}
static int outside;                 /* the translation is about to run at an address outside the program */
static int t_run(u64 n) {           /* 1 event, 0 limit, <0 error */
    u64 end = tcount + n; int r = setjmp(out);
    if (r == 1) return 1;
    if (r == 3) { outside = 1; return 1; }
    if (r == 2) return lfail("68030: %s at %x", bad == 2 ? "writes into the program" : "address out of memory", T(PPC));
    while (tcount < end) m68k_execute(2000);
    return 0;
}
static int t_next(void) {
    skip = T(PC); outside = 0;
    for (int n = 0;; n++) {
        int r = t_run(1500000);
        if (r < 0) return -1;
        if (r == 1) break;
        if (!npend && n < 100) continue;
        if (!npend) return lfail("the translation does not reach the next event after %x, pc %x", trail[(ntrail - 1) & 255], T(PC));
        for (u32 k = 0; k < npend; k++) host[TOP - 1 - pend[k]] = mem[pend[k]];
        npend = 0;
    }
    for (u32 k = 0; k < npend; k++) host[TOP - 1 - pend[k]] = mem[pend[k]];
    npend = 0;
    return 0;
}
u8 ignore[MEMSIZE];
u32 mism[4]; int stack_too = 1;
static int differs(u32 i) {
    if (mem[i] == host[TOP - 1 - i] || ignore[i]) return 0;
    u32 esp = R.r[ESP], lo = ENGINE + 0x7E64, hi = ENGINE + 0x8664;        /* the engine has its own stack */
    if (ndrvptr && esp > lo && esp <= hi) { if (i >= lo && i < esp) return 0; esp = *(u32 *)(mem + ENGINE + 0x7E5C); }
    else if (ndrvptr && i >= lo && i < hi && *(u32 *)(mem + ENGINE + 0x7E5C)) return 0;
    if (i >= stack_lo && i < stack_hi && (i < esp || !stack_too)) return 0;
    return 1;
}
static int compare(void) {
    u32 esp = R.r[ESP];
    for (int k = 0; k < 4; k++) host[TOP - 1 - esp - k] = mem[esp + k];         /* the hole where DOS has the return address */
    for (u32 k = 0; k < ndirty; k++) { u32 i = dirty[k];
        if (differs(i)) { mism[0] = i; return lfail("%x: reference %02x written at %x, translation %02x written at pc %x", i, mem[i], dirty_at[i], host[TOP - 1 - i], tdirty_at[i]); } }
    for (u32 k = 0; k < ntdirty; k++) { u32 i = tdirty[k];
        if (differs(i)) { mism[0] = i; return lfail("%x: translation %02x written at pc %x, reference %02x written at %x", i, host[TOP - 1 - i], tdirty_at[i], mem[i], dirty_at[i]); } }
    dirty_clear(); ntdirty = 0; tgen++;
    for (int k = 0; k < 7; k++) if (m68k_get_reg(0, GPR[k][0]) != R.r[GPR[k][1]]) return lfail("%s is %x in the translation, not %x", NAME[k], m68k_get_reg(0, GPR[k][0]), R.r[GPR[k][1]]);
    if (T(A6) != TOP - esp - 4) return lfail("the stack: a6 is %x, not %x", T(A6), TOP - esp - 4);
    return 0;
}
static u32 mainsp;
void lock_start(u32 pc, u32 a4, u32 a7) {
    static int init; if (!init) { m68k_init(); m68k_set_cpu_type(M68K_CPU_TYPE_68030); init = 1; }
    for (u32 i = 0; i < MEMSIZE; i++) host[TOP - 1 - i] = mem[i];
    static u8 low[8]; memcpy(low, host, 8);
    w32(0, a7); w32(4, pc); m68k_pulse_reset(); memcpy(host, low, 8);
    w32(a7, plo - 4); mainsp = a7;
    TS(SR, 0x2700); TS(A7, a7); TS(A4, a4); TS(A5, TOP); TS(A6, TOP - R.r[ESP] - 4); TS(PC, pc);
    regs_over();
    pointer = mapped;
    extern int flat_segs; flat_segs = 1;
    within = 0; manual_time = 1; irq_held = SB; dirty_on = 1; dirty_clear(); ntdirty = 0; tgen++; events = 0; ntrail = 0; bad = 0; brkmask = 1; lerr[0] = 0; npend = 0;
    stack_hi = R.r[ESP] + 0x100; stack_lo = stack_hi - 0x10000;
}
void lock_pointers(void) { pointer = mapped; }
/* a scancode arrives now; between two calls of lock_run */
int lock_key(int scan) { keycode = scan; int r = tick(1); keycode = -1; if (r < 0) return r; copy_over(); return r; }
extern u32 tick_count;
u32 sound[65536][8], nsound;                    /* calls of the sound driver: function, arguments, result, time */
static void loaded(void) {          /* the game has a driver in memory, its address in eax */
    for (int m = 0; m < 2; m++) if (R.r[EAX] == module[m][0]) {
        for (u32 k = 0; k < ndrvptr; k++) { u32 s = drvptr[k][0];
            if (s < module[m][0] || s >= module[m][1]) continue;
            *(u32 *)(mem + s) = drvptr[k][1]; w32(TOP - 4 - s, drvptr[k][1]); }
        R.r[EAX] = module[m][2];
        return;
    }
}
/* from one event to the next: 0, or 1 at the end of the engine's tick; -1: something differs (lerr) */
static int step_event(void) {
        u32 at = R.ip; int k = is_event();              /* both stand at the same event */
        trail[ntrail++ & 255] = at;
        events++;
        if (is_code(at)) calls_of[at]++;
        if (k == 1) { if (ref_next() < 0) return -1; }
        else {                      /* a native, or code outside the program */
            u32 sp = R.r[ESP];
            u32 fn = is_code(at) ? 0 : 0x4000000 | *(u32 *)(mem + sp + 4) & 0xFFFFFF;       /* the sound driver's function */
            if (ref_native() < 0) return -1;
            if (at == LOADER && ndrvptr) loaded();
            if (fn) {
                served_at(fn, R.r[EAX]);
                for (u32 j = 0; j < ndirty; j++) if (dirty[j] >= DATA0 && dirty[j] < DATA1 && dirty[j] < sp - 0x4000) served_at(0x5000000 | fn & 0xFF, dirty[j]);
                u32 *q = sound[nsound++ & 65535];
                for (int j = 0; j < 6; j++) q[j] = *(u32 *)(mem + sp + 4 + 4 * j);
                q[6] = R.r[EAX]; q[7] = tick_count;
            }
            copy_over(); regs_over();
            u32 a7 = T(A7), ret = r32(a7);
            TS(A7, a7 + 4); TS(PC, ret); TS(A6, TOP - R.r[ESP]);
            if (R.r[ESP] < sp + 4) return lfail("native %x returns with the stack %x, not %x", at, R.r[ESP], sp + 4);
            if (is_event()) {       /* returned to where a function begins */
                if (T(PC) < plo || T(PC) >= phi || taddr[T(PC) >> 1] != R.ip) return lfail("native %x returns to an event", at);
                TS(A6, TOP - R.r[ESP] - 4); return compare();
            }
            if (ref_next() < 0) return -1;
        }
        if (t_next() < 0) return -1;
        u32 to = outside ? T(PC) : taddr[T(PC) >> 1];
        if (is_event() == 3) {
            if (!outside || T(PC) != 4) return lfail("order: the reference ends the engine's tick, the translation comes to %x (pc %x)", to, T(PC));
            TS(A6, T(A6) - 4);
            return compare() < 0 ? -1 : 1;
        }
        if (to != R.ip) return lfail("order: the reference comes to %x, the translation to %x (pc %x)", R.ip, to, T(PC));
        return compare();
}
static int engine_tick(void) {      /* the reference stands at its first instruction */
    u32 keep68[18], sp = R.r[ESP], ret = *(u32 *)(mem + sp), a7; u64 e = events;
    copy_over();
    for (int k = 0; k < 18; k++) keep68[k] = m68k_get_reg(0, k);
    a7 = T(A7) - 4; w32(a7, 4); TS(A7, a7); TS(PC, etick); TS(A6, TOP - R.r[ESP] - 4); regs_over();
    brkmask = 1; brk[ret] |= 1; xkind[ret] = 3;
    int r; while (!(r = step_event()));
    brk[ret] &= ~1; xkind[ret] = 0;
    if (r < 0) return -1;
    for (int k = 0; k < 18; k++) if (k != 15) m68k_set_reg(k, keep68[k]);
    TS(A7, keep68[15]);
    /* what it has put away on the stack that it came to: the translation does not keep what nobody needs, so these leavings
     * can be others, and a message's text (84 bytes, 0x333A7) takes some along behind its end.  The Falcon's has its own stack */
    for (u32 a = sp - 1024; a < sp; a++) host[TOP - 1 - a] = mem[a];
    within += events - e;
    return 0;
}
/* 0: went `n` events; -1: something differs (lerr) */
int lock_run(u64 n) {
    while (n--) {
        if (tick_every && (events - within) % tick_every == tick_every - 1) { if (tick(1) < 0) return -1; copy_over(); }
        if (step_event() < 0) return -1;
    }
    return 0;
}
int lock_until(u32 at, u64 max) { while (max--) { int r = lock_run(1); if (r) return r; if (R.ip == at) return 1; } return 0; }
u32 t_reg(int k) { return m68k_get_reg(0, k); }
/* leaf.py: a 68030 routine at pc, alone, from its first instruction to its rts; the registers are set and read by the caller */
int lock_call(u32 pc, u64 most) {
    u32 sp = T(A7) - 4; w32(sp, 2); TS(A7, sp); TS(PC, pc); bad = 0; back = 1; outside = 0;
    int r = t_run(most); back = 0;
    return r == 1 && outside && T(PC) == 2 ? 0 : r < 0 ? -1 : 1;
}
void t_set(int k, u32 v) { m68k_set_reg(k, v); }
#ifdef BLOCKS
#include "blocks.h"
#endif
