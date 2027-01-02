/* The processor: what Z_TIE__.EXE uses of a 386 in flat 32-bit mode.  Anything else stops
 * with a message.  Target artefact: no DOS counterpart. */
#include "pc.h"
#include <math.h>
#include <stdarg.h>
#include <string.h>

Regs R;
u8 mem[MEMSIZE + 16];
u8 brk[CODED]; u32 drv[2][2];
u32 cnt[CODED];
u32 way[65536]; u16 nway;                       /* where jumps, calls and returns went */
char err[1024];
u32 (*pointer)(u32);

void fail(const char *f, ...) {
    va_list v; va_start(v, f);
    if (R.stop != STOP_ERROR) vsnprintf(err, sizeof err, f, v);
    va_end(v);
    R.stop = STOP_ERROR;
}

/* where indirect calls and jumps went: (site, target), each once */
#define NLOG 65536
u32 jlog[NLOG][2]; u32 njlog;
static void jrec(u32 from, u32 to) {
    u32 h = (from * 2654435761u ^ to * 40503u) & (NLOG - 1);
    while (jlog[h][0]) { if (jlog[h][0] == from && jlog[h][1] == to) return; h = (h + 1) & (NLOG - 1); }
    if (njlog < NLOG - 100) { jlog[h][0] = from; jlog[h][1] = to; njlog++; }
}

/* Every byte written, for the comparison with the translation, and who wrote it last. */
u32 dirty[DIRTYMAX], ndirty, dirty_at[MEMSIZE]; int dirty_on;
static u32 dirty_seen[MEMSIZE], dirty_gen = 1;
void dirty_clear(void) { ndirty = 0; dirty_gen++; }
/* Locals that a function reads before it wrote them hold what earlier calls left on the
 * stack, which the translation need not have.  unread counts them by instruction. */
static u8 unset[MEMSIZE + 16]; u32 unread[CODED]; u32 stack_top = 0;
static inline void dirt(u32 a, int n) {
    if (!dirty_on) return;
    while (n--) {
        dirty_at[a] = R.at; unset[a] = 0;
        if (dirty_seen[a] != dirty_gen) { dirty_seen[a] = dirty_gen; if (ndirty < DIRTYMAX) dirty[ndirty++] = a; }
        a++;
    }
}
void dirt_range(u32 a, u32 n) { if (a < MEMSIZE && n <= MEMSIZE - a) dirt(a, n); }
static void fresh(u32 lo, u32 n) { if (dirty_on && lo < MEMSIZE && n < 0x100000) memset(unset + lo, 1, n); }

#ifdef SEAM
/* translate/seam.py: a function that is to be written anew.  What does the rest of the program
 * read of what it has written, and what does it write over it?  translate/handover.py: undo what
 * the new one will not write, and see whether the program goes on as before. */
#define SEAMS 16384
u32 seam_at, seam_end, seam_sp, seam_back, seam_who[MEMSIZE + 16], seam_log[SEAMS][5]; int in_seam; u64 seam_calls;
u8 seam_keep[MEMSIZE + 16], seam_keeps[CODED], seam_undone[MEMSIZE + 16]; int seam_undo; static u32 seam_list[1 << 20], seam_n, seam_irq, seam_irqip;
static u8 seam_by[MEMSIZE + 16], seam_old[MEMSIZE + 16], seam_dead[MEMSIZE + 16];
static void seam_note(u32 kind, u32 a) {
    u32 who = seam_who[a], h = (R.at * 2654435761u ^ who * 40503u ^ kind) & (SEAMS - 1);
    for (int n = 0; n < SEAMS; n++, h = (h + 1) & (SEAMS - 1)) {
        u32 *l = seam_log[h];
        if (!l[0]) { l[0] = R.at; l[1] = who; l[2] = kind; l[4] = a; }
        if (l[0] == R.at && l[1] == who && l[2] == kind) { l[3]++; return; }
    }
}
static void seam_read(u32 a, int n) {
    if (in_seam || R.at == 0 || seam_undo == 2) return;
    if (seam_undo) { for (; n--; a++) if (seam_dead[a]) seam_note(4, a); return; }
    for (; n--; a++) if (seam_by[a]) seam_note(mem[a] != seam_old[a], a);
}
static void seam_write(u32 a, int n) {
    if (seam_undo == 2) return;                                                 /* only to stop its clock */
    if (seam_undo) {
        if (in_seam && !seam_irq && !(is_code(R.at) && seam_keeps[R.at])) for (; n--; a++)
            if (!seam_by[a] && !seam_keep[a] && seam_n < 1 << 20) { seam_by[a] = 1; seam_old[a] = mem[a]; seam_list[seam_n++] = a; seam_who[a] = R.at; }
        if (!in_seam) for (; n-- > 0; a++) seam_dead[a] = 0;
        return;
    }
    for (; n--; a++)
        if (in_seam) { if (!seam_by[a]) { seam_by[a] = 1; seam_old[a] = mem[a]; } seam_who[a] = R.at; }
        else {
            if (a >= 0xA0000 && a < 0xEB000) { if (!seam_by[a]) seam_who[a] = 0; seam_note(seam_by[a] ? 2 : 3, a); }
            seam_by[a] = 0;
        }
}
static void seam_step(void) {
    if (seam_irq && R.r[ESP] > seam_irq && R.ip == seam_irqip) seam_irq = 0;
    if (in_seam) {
        if (seam_undo) { if (R.ip == seam_end && !seam_irq) {
            while (seam_n) { u32 a = seam_list[--seam_n]; seam_by[a] = 0; if (mem[a] != seam_old[a]) { seam_undone[a] = seam_dead[a] = 1; mem[a] = seam_old[a]; } }
            in_seam = 0; }
        } else if (R.ip == seam_back && R.r[ESP] > seam_sp) {                   /* it uses esp for other things */
        in_seam = 0; memset(seam_by + seam_sp - 0x4000, 0, 0x4000); } }
    else if (R.ip == seam_at) { in_seam = 1; seam_calls++; if (!seam_undo) { seam_sp = R.r[ESP]; seam_back = *(u32 *)(mem + seam_sp); memset(seam_by, 0, sizeof seam_by); } }
}
#define SEAM_READ(n) seam_read(a, n);
u32 seam_colours[256];                          /* what is written to the VGA's memory outside of it */
#define SEAM_WRITE(n) if (a >= 0xA0000 && a < 0xEB000 && !in_seam) for (int j = 0; j < n; j++) seam_colours[(u32)v >> 8 * j & 255]++; seam_write(a, n);
#elif defined(BLOCKS)                           /* blocks.h: what was read may be another value the next time */
extern u32 rlog[512][2], nrlog, below; extern int rlog_on;
#define LOG(n) if (rlog_on && nrlog < 512) { rlog[nrlog][0] = a; rlog[nrlog++][1] = n; }
#define SEAM_READ(n) if (rlog_on) { LOG(n) if (R.r[ESP] - a - n < 0x8000) below = 1; }
#define SEAM_WRITE(n) LOG(n)
#else
#define SEAM_READ(n)
#define SEAM_WRITE(n)
#endif

u32 watch_lo = 1, watch_hi = 0; void (*watching)(u32 a, u32 v, int n);
static inline int ok(u32 a, const char *w) { if (a >= MEMSIZE - 4) { fail("%s of %x at %x", w, a, R.at); return 0; } return 1; }
static inline void look(u32 a, int n) { if (dirty_on && unset[a] | unset[a + n - 1] && is_code(R.at)) unread[R.at]++; }
static inline u8 rb(u32 a) { if (!ok(a, "read")) return 0; look(a, 1); SEAM_READ(1) return mem[a]; }
static inline u16 rw(u32 a) { if (!ok(a, "read")) return 0; look(a, 2); SEAM_READ(2) return *(u16 *)(mem + a); }
static inline u32 rd(u32 a) { if (!ok(a, "read")) return 0; look(a, 4); SEAM_READ(4) return *(u32 *)(mem + a); }
#define PUT(type, n) if (!ok(a, "write")) return; if (a >= CODE0 && a < CODE1 && a - 0x18B7B9 > 1) { fail("the code is written at %x", R.at); return; } \
    if (a >= watch_lo && a < watch_hi && watching) watching(a, v, n); SEAM_WRITE(n) *(type *)(mem + a) = v; dirt(a, n)
static inline void wb(u32 a, u8 v) { PUT(u8, 1); }
static inline void ww(u32 a, u16 v) { PUT(u16, 2); }
static inline void wd(u32 a, u32 v) { PUT(u32, 4); }

static int seg, osz, rep;                       /* one instruction's prefixes */
#define R16(n) (*(u16 *)&R.r[n])
static inline u8 *R8(int n) { return n < 4 ? (u8 *)&R.r[n] : (u8 *)&R.r[n - 4] + 1; }
static inline void push(u32 v) { R.r[ESP] -= 4; wd(R.r[ESP], v); }
static inline void pushz(u32 v) { if (osz) { R.r[ESP] -= 2; ww(R.r[ESP], (u16)v); } else push(v); }
static inline u32 pop(void) { u32 v = rd(R.r[ESP]); R.r[ESP] += 4; return v; }

static u8 par[256];
u32 getf(void) { return R.cf | 2 | R.pf << 2 | R.af << 4 | R.zf << 6 | R.sf << 7 | R.intf << 9 | R.df << 10 | R.of << 11; }
static void setf(u32 f) {
    R.cf = f & 1; R.pf = f >> 2 & 1; R.af = f >> 4 & 1; R.zf = f >> 6 & 1; R.sf = f >> 7 & 1;
    R.intf = f >> 9 & 1; R.df = f >> 10 & 1; R.of = f >> 11 & 1;
}

/* one instruction's decode state */
static inline u8 f8(void) { return mem[R.ip++]; }
static inline u16 f16(void) { u16 v = *(u16 *)(mem + R.ip); R.ip += 2; return v; }
static inline u32 f32(void) { u32 v = *(u32 *)(mem + R.ip); R.ip += 4; return v; }
static inline u32 fz(void) { return osz ? f16() : f32(); }

static int mod, reg, rm; static u32 ea;
static void modrm(void) {
    u8 m = f8(); mod = m >> 6; reg = m >> 3 & 7; rm = m & 7;
    if (mod == 3) return;
    int b = rm; u32 a = 0;
    if (b == 4) {
        u8 sb = f8(); int ix = sb >> 3 & 7; b = sb & 7;
        if (ix != 4) a = R.r[ix] << (sb >> 6);
        if (b == 5 && mod == 0) a += f32(); else a += R.r[b];
    } else if (b == 5 && mod == 0) a = f32();
    else a = R.r[b];
    if (mod == 1) a += (s8)f8(); else if (mod == 2) a += f32();
    ea = a + (seg >= 0 ? R.sb[seg] : 0);
}
static inline u8 g8(void) { return mod == 3 ? *R8(rm) : rb(ea); }
static inline void p8(u8 v) { if (mod == 3) *R8(rm) = v; else wb(ea, v); }
static inline u16 g16(void) { return mod == 3 ? R16(rm) : rw(ea); }
static inline void p16(u16 v) { if (mod == 3) R16(rm) = v; else ww(ea, v); }
static inline u32 g32(void) { return mod == 3 ? R.r[rm] : rd(ea); }
static inline void p32(u32 v) { if (mod == 3) R.r[rm] = v; else wd(ea, v); }
static inline u32 gz(void) { return osz ? g16() : g32(); }
static inline void pz(u32 v) { if (osz) p16((u16)v); else p32(v); }
static inline u32 rz(int n) { return osz ? R16(n) : R.r[n]; }
static inline void wz(int n, u32 v) { if (osz) R16(n) = (u16)v; else R.r[n] = v; }

/* n: 8, 16 or 32 bits */
static inline u32 mask(int n) { return n == 32 ? 0xFFFFFFFFu : (1u << n) - 1; }
static inline void szp(u32 v, int n) { v &= mask(n); R.zf = v == 0; R.sf = v >> (n - 1) & 1; R.pf = par[v & 255]; }
static u32 alu(int op, u32 a, u32 b, int n) {
    u64 t; u32 v, m = mask(n);
    a &= m; b &= m;
    switch (op) {
    case 0: case 2:
        t = (u64)a + b + (op == 2 ? R.cf : 0); v = (u32)t & m; R.cf = t >> n & 1; R.af = (a ^ b ^ v) >> 4 & 1;
        R.of = ((a ^ v) & (b ^ v)) >> (n - 1) & 1; break;
    case 5: case 3: case 7:
        t = (u64)a - b - (op == 3 ? R.cf : 0); v = (u32)t & m; R.cf = t >> n & 1; R.af = (a ^ b ^ v) >> 4 & 1;
        R.of = ((a ^ b) & (a ^ v)) >> (n - 1) & 1; break;
    case 1: v = a | b; goto lg;
    case 4: v = a & b; goto lg;
    default: v = a ^ b;
    lg: R.cf = R.of = R.af = 0;
    }
    szp(v, n);
    return v;
}
static u32 incdec(u32 a, int d, int n) { u8 c = R.cf; u32 v = alu(d > 0 ? 0 : 5, a, 1, n); R.cf = c; return v; }
static u32 shift(int op, u32 a, int c, int n) {
    u32 m = mask(n); a &= m; c &= 31;
    if (!c) return a;
    u32 v = a, top = 1u << (n - 1);
    switch (op) {
    case 0: c %= n; v = c ? (a << c | a >> (n - c)) & m : a; R.cf = v & 1; R.of = ((v & top) != 0) ^ R.cf; return v;
    case 1: c %= n; v = c ? (a >> c | a << (n - c)) & m : a; R.cf = (v & top) != 0; R.of = ((v ^ v << 1) & top) != 0; return v;
    case 2: for (c %= n + 1; c--;) { u8 t = (v & top) != 0; v = (v << 1 | R.cf) & m; R.cf = t; } R.of = ((v & top) != 0) ^ R.cf; return v;
    case 3: for (c %= n + 1; c--;) { u8 t = v & 1; R.of = ((v & top) != 0) ^ R.cf; v = v >> 1 | (R.cf ? top : 0); R.cf = t; } return v;
    case 4: case 6: R.cf = c <= n ? (u64)a << c >> n & 1 : 0; v = c < n ? (a << c) & m : 0; R.of = ((v & top) != 0) ^ R.cf; break;
    case 5: R.cf = c <= n ? a >> (c - 1) & 1 : 0; v = c < n ? a >> c : 0; R.of = (a & top) != 0; break;
    default: { s32 s = n == 8 ? (s8)a : n == 16 ? (s16)a : (s32)a; int k = c > n ? n : c; R.cf = s >> (k - 1) & 1; v = (u32)((s64)s >> k) & m; R.of = 0; }
    }
    szp(v, n); R.af = 0;
    return v;
}
static int cond(int c) {
    int v;
    switch (c >> 1) {
    case 0: v = R.of; break; case 1: v = R.cf; break; case 2: v = R.zf; break; case 3: v = R.cf | R.zf; break;
    case 4: v = R.sf; break; case 5: v = R.pf; break; case 6: v = R.sf != R.of; break;
    default: v = R.zf | (R.sf != R.of);
    }
    return v ^ (c & 1);
}
int divide_ok(u32 at);                          /* hw.c: does the program have a handler? */
static void divide(void) { fail("\"Divide error\" at %x", R.at); }
static void grp3(int n) {
    u32 a = n == 8 ? g8() : gz(), m = mask(n);
    switch (reg) {
    case 0: case 1: alu(4, a, n == 8 ? f8() : fz(), n); break;
    case 2: if (n == 8) p8(~a); else pz(~a & m); break;
    case 3: { u32 v = alu(5, 0, a, n); if (n == 8) p8(v); else pz(v); break; }
    case 4: if (n == 8) { R16(EAX) = (u8)R.r[EAX] * a; R.cf = R.of = R16(EAX) > 255; }
            else if (n == 16) { u32 t = R16(EAX) * a; R16(EAX) = (u16)t; R16(EDX) = t >> 16; R.cf = R.of = R16(EDX) != 0; }
            else { u64 t = (u64)R.r[EAX] * a; R.r[EAX] = (u32)t; R.r[EDX] = t >> 32; R.cf = R.of = R.r[EDX] != 0; }
            break;
    case 5: if (n == 8) { s16 t = (s8)R.r[EAX] * (s8)a; R16(EAX) = t; R.cf = R.of = t != (s8)t; }
            else if (n == 16) { s32 t = (s16)R16(EAX) * (s16)a; R16(EAX) = (u16)t; R16(EDX) = (u32)t >> 16; R.cf = R.of = t != (s16)t; }
            else { s64 t = (s64)(s32)R.r[EAX] * (s32)a; R.r[EAX] = (u32)t; R.r[EDX] = (u64)t >> 32; R.cf = R.of = t != (s32)t; }
            break;
    case 6: if (n == 8) { u32 d = R16(EAX); if (!a || d / a > 255) { divide(); return; } *R8(0) = d / a; *R8(4) = d % a; }
            else if (n == 16) { u32 d = (u32)R16(EDX) << 16 | R16(EAX); if (!a || d / a > 65535) { divide(); return; } R16(EAX) = d / a; R16(EDX) = d % a; }
            else { u64 d = (u64)R.r[EDX] << 32 | R.r[EAX]; if (!a || d / a > 0xFFFFFFFFu) { divide(); return; } R.r[EAX] = d / a; R.r[EDX] = d % a; }
            break;
    default: if (n == 8) { s32 d = (s16)R16(EAX), q; s8 b = (s8)a; q = b ? d / b : 999; if (q != (s8)q) { divide(); return; } *R8(0) = q; *R8(4) = d % b; }
            else if (n == 16) { s64 d = (s32)((u32)R16(EDX) << 16 | R16(EAX)), q; s16 b = (s16)a; q = b ? d / b : 99999; if (q != (s16)q) { divide(); return; } R16(EAX) = (u16)q; R16(EDX) = (u16)(d % b); }
            else { s64 d = (s64)((u64)R.r[EDX] << 32 | R.r[EAX]), q; s32 b = (s32)a; q = b && !(d == INT64_MIN && b == -1) ? d / b : INT64_MAX; if (q != (s32)q) { divide(); return; } R.r[EAX] = (u32)q; R.r[EDX] = (u32)(d % b); }
    }
}
static void strop(u8 op) {
    int n = op & 1 ? (osz ? 2 : 4) : 1, d = R.df ? -n : n;
    u32 sb = seg >= 0 ? R.sb[seg] : R.sb[DS], db = R.sb[ES];
    int isc = (op & 0xF6) == 0xA6;              /* cmps, scas */
    if (rep && R.r[ECX] == 0) return;
    for (;;) {
        u32 si = sb + R.r[ESI], di = db + R.r[EDI], v, w;
        switch (op & 0xFE) {
        case 0xA4: if (n == 1) wb(di, rb(si)); else if (n == 2) ww(di, rw(si)); else wd(di, rd(si)); R.r[ESI] += d; R.r[EDI] += d; break;
        case 0xA6: v = n == 1 ? rb(si) : n == 2 ? rw(si) : rd(si); w = n == 1 ? rb(di) : n == 2 ? rw(di) : rd(di);
            alu(7, v, w, n * 8); R.r[ESI] += d; R.r[EDI] += d; break;
        case 0xAA: if (n == 1) wb(di, (u8)R.r[EAX]); else if (n == 2) ww(di, R16(EAX)); else wd(di, R.r[EAX]); R.r[EDI] += d; break;
        case 0xAC: if (n == 1) *R8(0) = rb(si); else if (n == 2) R16(EAX) = rw(si); else R.r[EAX] = rd(si); R.r[ESI] += d; break;
        case 0xAE: v = n == 1 ? rb(di) : n == 2 ? rw(di) : rd(di); alu(7, R.r[EAX], v, n * 8); R.r[EDI] += d; break;
        default: fail("string instruction %02x at %x", op, R.at); return;
        }
        if (R.stop || !rep) return;
        R.count++;
        if (--R.r[ECX] == 0) return;
        if (isc && R.zf != (rep == 2)) return;  /* rep=2: repe, 1: repne */
    }
}

/* The coprocessor, as far as the C library looks for one and prints numbers. */
static double st[8]; static int top; static u16 fcw = 0x37F, fsw;
#define ST(k) st[(top + (k)) & 7]
static void fpu(u8 op) {
    if (mem[R.ip] >= 0xC0) {
        u8 b = f8(); int k = b & 7;
        switch (op << 8 | b) {
        case 0xDBE3: fcw = 0x37F; fsw = 0; top = 0; return;
        case 0xDBE2: fsw = 0; return;
        case 0xD9E8: top = (top - 1) & 7; ST(0) = 1; return;
        case 0xD9EE: top = (top - 1) & 7; ST(0) = 0; return;
        case 0xD9E0: ST(0) = -ST(0); return;
        case 0xD9FC: ST(0) = (fcw & 0xC00) == 0xC00 ? trunc(ST(0)) : nearbyint(ST(0)); return;
        case 0xDED9: { double a = ST(0), c = ST(1); top = (top + 2) & 7; fsw = (fsw & ~0x4500) | (a < c ? 0x100 : a == c ? 0x4000 : isnan(a) || isnan(c) ? 0x4500 : 0); return; }
        case 0xDFE0: R16(EAX) = (fsw & ~0x3800) | top << 11; return;
        }
        if (op == 0xD9 && b < 0xC8) { double v = ST(k); top = (top - 1) & 7; ST(0) = v; return; }
        if (op == 0xDE && b >= 0xF8) { ST(k) = ST(k) / ST(0); top = (top + 1) & 7; return; }
        if (op == 0xDE && b >= 0xC8 && b < 0xD0) { ST(k) *= ST(0); top = (top + 1) & 7; return; }
        fail("coprocessor %02x %02x at %x", op, b, R.at); return;
    }
    modrm();
    switch (op << 4 | reg) {
    case 0xD95: fcw = rw(ea); return;
    case 0xD97: ww(ea, fcw); return;
    case 0xDF0: top = (top - 1) & 7; ST(0) = (s16)rw(ea); return;
    case 0xDB0: top = (top - 1) & 7; ST(0) = (s32)rd(ea); return;
    case 0xDF5: top = (top - 1) & 7; ST(0) = (double)(s64)(rd(ea) | (u64)rd(ea + 4) << 32); return;
    case 0xDF7: { s64 v = (s64)ST(0); top = (top + 1) & 7; wd(ea, (u32)v); wd(ea + 4, v >> 32); return; }
    case 0xDB3: { s32 v = (s32)nearbyint(ST(0)); top = (top + 1) & 7; wd(ea, v); return; }
    case 0xD91: case 0xDC1: { double v; if (op == 0xDC) { u64 q = rd(ea) | (u64)rd(ea + 4) << 32; memcpy(&v, &q, 8); } else { float f; u32 q = rd(ea); memcpy(&f, &q, 4); v = f; } ST(0) *= v; return; }
    case 0xD81: { float f; u32 q = rd(ea); memcpy(&f, &q, 4); ST(0) *= f; return; }
    }
    fail("coprocessor %02x /%d at %x", op, reg, R.at);
}

static void setseg(int s, u16 v) { extern u32 seg_base(u16 sel); R.s[s] = v; R.sb[s] = seg_base(v); }
void irq(int vec) {                             /* a hardware interrupt through the program's vector */
    extern u32 vector[256][2];
#ifdef SEAM
    if (!seam_irq) { seam_irqip = R.ip; seam_irq = R.r[ESP] - 1; }
#endif
    u32 f = getf(); push(f); push(R.s[CS]); push(R.ip); R.intf = 0; R.ip = pointer ? pointer(vector[vec][1]) : vector[vec][1];
}
/* With the translation beside it, segments are only passed around: always the same ones, all flat. */
extern int brkmask; int flat_segs; static const u16 SEGC[6] = {0x168, 0x160, 0x168, 0x168, 0, 0x20}; static u16 segreal[MEMSIZE / 2];
static void pushseg(int s) { push(flat_segs ? SEGC[s] : R.s[s]); if (flat_segs) segreal[R.r[ESP] >> 1] = R.s[s] + 1; }
static void popseg(int s) { u32 a = R.r[ESP] >> 1; u16 v = (u16)pop(); if (flat_segs && segreal[a]) v = segreal[a] - 1, segreal[a] = 0; setseg(s, v); }
static int called_out;
static void went(u32 to) { way[nway++] = R.at; R.ip = to; }

static void step(void) {
    u32 at = R.at = R.ip;
    if (is_code(at)) cnt[at]++;
    else if (at >= MEMSIZE - 16) { fail("ran to %x from %x", at, way[(u16)(nway - 1)]); return; }
    seg = -1; osz = rep = 0;
    u8 op; int n;
again:
    op = f8();
    switch (op) {
    case 0x26: seg = ES; goto again; case 0x2E: seg = CS; goto again; case 0x36: seg = SS; goto again; case 0x3E: seg = DS; goto again;
    case 0x64: seg = FS; goto again; case 0x65: seg = GS; goto again;
    case 0x66: osz = 1; goto again;
    case 0xF0: goto again; case 0xF2: rep = 1; goto again; case 0xF3: rep = 2; goto again;
    }
    n = osz ? 16 : 32;
    if (op < 0x40 && (op & 7) < 6) {
        int k = op >> 3; u32 v;
        switch (op & 7) {
        case 0: modrm(); v = alu(k, g8(), *R8(reg), 8); if (k != 7) p8(v); break;
        case 1: modrm(); v = alu(k, gz(), rz(reg), n); if (k != 7) pz(v); break;
        case 2: modrm(); v = alu(k, *R8(reg), g8(), 8); if (k != 7) *R8(reg) = v; break;
        case 3: modrm(); v = alu(k, rz(reg), gz(), n); if (k != 7) wz(reg, v); break;
        case 4: v = alu(k, *R8(0), f8(), 8); if (k != 7) *R8(0) = v; break;
        default: v = alu(k, rz(EAX), fz(), n); if (k != 7) wz(EAX, v);
        }
        return;
    }
    switch (op) {
    case 0x06: case 0x0E: case 0x16: case 0x1E: if (osz) goto bad; pushseg(op >> 3); break;
    case 0x07: case 0x17: case 0x1F: if (osz) goto bad; popseg(op >> 3); break;
    case 0x40 ... 0x47: wz(op & 7, incdec(rz(op & 7), 1, n)); break;
    case 0x48 ... 0x4F: wz(op & 7, incdec(rz(op & 7), -1, n)); break;
    case 0x50 ... 0x57: pushz(R.r[op & 7]); break;
    case 0x58 ... 0x5F: if (osz) { u16 v = rw(R.r[ESP]); R.r[ESP] += 2; R16(op & 7) = v; break; } { u32 v = pop(); R.r[op & 7] = v; } break;
    case 0x60: { u32 s = R.r[ESP]; for (int k = 0; k < 8; k++) push(k == ESP ? s : R.r[k]); break; }
    case 0x61: for (int k = 7; k >= 0; k--) { u32 v = pop(); if (k != ESP) R.r[k] = v; } break;
    case 0x68: if (osz) goto bad; push(f32()); break;
    case 0x6A: if (osz) goto bad; push((s8)f8()); break;
    case 0x69: case 0x6B: { modrm(); s32 a = osz ? (s16)g16() : (s32)g32(), b = op == 0x6B ? (s8)f8() : osz ? (s16)f16() : (s32)f32(); s64 t = (s64)a * b; wz(reg, (u32)t); R.cf = R.of = osz ? t != (s16)t : t != (s32)t; break; }
    case 0xA4 ... 0xA7: case 0xAA ... 0xAF: strop(op); break;
    case 0x70 ... 0x7F: { s8 d = f8(); if (cond(op & 15)) went(R.ip + d); break; }
    case 0x80: { modrm(); u32 a = g8(), v = alu(reg, a, f8(), 8); if (reg != 7) p8(v); break; }
    case 0x81: case 0x83: { modrm(); u32 a = gz(), v = alu(reg, a, op == 0x83 ? (u32)(s8)f8() : fz(), n); if (reg != 7) pz(v); if (reg == 5 && mod == 3 && rm == ESP) fresh(v, a - v); break; }
    case 0x84: modrm(); alu(4, g8(), *R8(reg), 8); break;
    case 0x85: modrm(); alu(4, gz(), rz(reg), n); break;
    case 0x86: { modrm(); u8 v = g8(); p8(*R8(reg)); *R8(reg) = v; break; }
    case 0x87: { modrm(); u32 v = gz(); pz(rz(reg)); wz(reg, v); break; }
    case 0x88: modrm(); p8(*R8(reg)); break;
    case 0x89: modrm(); pz(rz(reg)); break;
    case 0x8A: modrm(); *R8(reg) = g8(); break;
    case 0x8B: modrm(); wz(reg, gz()); break;
    case 0x8C: { modrm(); u16 v = flat_segs && brkmask ? SEGC[reg] : R.s[reg]; if (mod == 3 && !osz) R.r[rm] = v; else p16(v); break; }
    case 0x8D: modrm(); wz(reg, ea); break;
    case 0x8E: modrm(); if (reg == CS || reg > 5) goto bad; setseg(reg, g16()); break;
    case 0x8F: { if (osz) goto bad; u32 v = pop(); modrm(); p32(v); break; }
    case 0x90 ... 0x97: { u32 v = rz(EAX); wz(EAX, rz(op & 7)); wz(op & 7, v); break; }
    case 0x98: if (osz) R16(EAX) = (s8)R.r[EAX]; else R.r[EAX] = (s16)R.r[EAX]; break;
    case 0x99: if (osz) R16(EDX) = (s16)R16(EAX) >> 15; else R.r[EDX] = (s32)R.r[EAX] >> 31; break;
    case 0x9B: break;
    case 0x9C: push(getf()); break;
    case 0x9D: setf(pop()); break;
    case 0x9E: { u8 a = *R8(4); R.cf = a & 1; R.pf = a >> 2 & 1; R.af = a >> 4 & 1; R.zf = a >> 6 & 1; R.sf = a >> 7; break; }
    case 0x9F: *R8(4) = (u8)getf(); break;
    case 0xA0 ... 0xA3: { u32 a = f32() + (seg >= 0 ? R.sb[seg] : 0);
        if (op == 0xA0) *R8(0) = rb(a); else if (op == 0xA2) wb(a, *R8(0));
        else if (op == 0xA1) { if (osz) R16(EAX) = rw(a); else R.r[EAX] = rd(a); }
        else if (osz) ww(a, R16(EAX)); else wd(a, R.r[EAX]);
        break; }
    case 0xA8: alu(4, *R8(0), f8(), 8); break;
    case 0xA9: alu(4, rz(EAX), fz(), n); break;
    case 0xB0 ... 0xB7: *R8(op & 7) = f8(); break;
    case 0xB8 ... 0xBF: wz(op & 7, fz()); break;
    case 0xC0: { modrm(); u8 v = g8(); p8(shift(reg, v, f8(), 8)); break; }
    case 0xC1: { modrm(); u32 v = gz(); pz(shift(reg, v, f8(), n)); break; }
    case 0xD0: modrm(); p8(shift(reg, g8(), 1, 8)); break;
    case 0xD1: modrm(); pz(shift(reg, gz(), 1, n)); break;
    case 0xD2: modrm(); p8(shift(reg, g8(), (u8)R.r[ECX], 8)); break;
    case 0xD3: modrm(); pz(shift(reg, gz(), (u8)R.r[ECX], n)); break;
    case 0xC2: { u16 k = f16(); went(pop()); R.r[ESP] += k; break; }
    case 0xC3: went(pop()); break;
    case 0xCB: { u32 o = pop(); if (pointer) o = pointer(o); setseg(CS, (u16)pop()); went(o); break; }
    case 0xC4: case 0xC5: modrm(); if (osz) goto bad; { u32 o = rd(ea); u16 s = rw(ea + 4); R.r[reg] = o; setseg(op == 0xC4 ? ES : DS, s); } break;
    case 0xC6: modrm(); p8(f8()); break;
    case 0xC7: modrm(); pz(fz()); break;
    case 0xC8: { u16 sz = f16(); if (f8() || osz) goto bad; push(R.r[EBP]); R.r[EBP] = R.r[ESP]; R.r[ESP] -= sz; fresh(R.r[ESP], sz); break; }
    case 0xC9: R.r[ESP] = R.r[EBP]; R.r[EBP] = pop(); break;
    case 0xCD: dos_int(f8()); break;
    case 0xCF: { u32 o = pop(); setseg(CS, (u16)pop()); setf(pop()); went(o); break; }
    case 0xD8 ... 0xDF: fpu(op); break;
    case 0xE2: { s8 d = f8(); if (--R.r[ECX]) went(R.ip + d); break; }
    case 0xE3: { s8 d = f8(); if (!R.r[ECX]) went(R.ip + d); break; }
    case 0xE4: *R8(0) = port_in(f8()); break;
    case 0xE6: port_out(f8(), *R8(0)); break;
    case 0xEC: *R8(0) = port_in(R16(EDX)); break;
    case 0xED: if (!osz) goto bad; R16(EAX) = port_in(R16(EDX)) | port_in(R16(EDX) + 1) << 8; break;
    case 0xEE: port_out(R16(EDX), *R8(0)); break;
    case 0xEF: if (!osz) goto bad; port_out(R16(EDX), *R8(0)); port_out(R16(EDX) + 1, *R8(4)); break;
    case 0xE8: { u32 d = f32(); push(R.ip); went(R.ip + d); break; }
    case 0xE9: { u32 d = f32(); went(R.ip + d); break; }
    case 0xEB: { s8 d = f8(); went(R.ip + d); break; }
    case 0xF5: R.cf ^= 1; break; case 0xF8: R.cf = 0; break; case 0xF9: R.cf = 1; break;
    case 0xFA: R.intf = 0; break; case 0xFB: R.intf = 1; break; case 0xFC: R.df = 0; break; case 0xFD: R.df = 1; break;
    case 0xF6: modrm(); grp3(8); break;
    case 0xF7: modrm(); grp3(n); break;
    case 0xFE: modrm(); if (reg > 1) goto bad; p8(incdec(g8(), reg ? -1 : 1, 8)); break;
    case 0xFF: {
        modrm(); u32 o;
        switch (reg) {
        case 0: pz(incdec(gz(), 1, n)); break;
        case 1: pz(incdec(gz(), -1, n)); break;
        case 2: o = g32(); if (pointer) o = pointer(o); push(R.ip); went(o); jrec(at, o); called_out = is_code(at) && !is_code(o); break;
        case 3: { o = rd(ea); u16 s = rw(ea + 4); extern int bios_vector(u32, u16); push(R.s[CS]); push(R.ip); if (bios_vector(o, s)) { R.ip = pop(); pop(); pop(); break; } if (pointer) o = pointer(o); setseg(CS, s); went(o); jrec(at, o); break; }
        case 4: o = g32(); if (pointer) o = pointer(o); went(o); jrec(at, o); break;
        case 6: push(g32()); break;
        default: goto bad;
        }
        break; }
    case 0x0F: {
        u8 o2 = f8();
        switch (o2) {
        case 0x01: modrm(); if (reg == 4) { p16(0x31); break; } if (reg == 1) { ww(ea, 0x7FF); wd(ea + 2, 0); break; } goto bad2;
        case 0x03: modrm(); R.r[reg] = 0xFFFFFFFF; g16(); R.zf = 1; break;     /* lsl */
        case 0x80 ... 0x8F: { u32 d = fz(); if (cond(o2 & 15)) went(R.ip + d); break; }
        case 0x90 ... 0x9F: modrm(); p8(cond(o2 & 15)); break;
        case 0xA0: pushseg(FS); break; case 0xA1: popseg(FS); break;
        case 0xA8: pushseg(GS); break; case 0xA9: popseg(GS); break;
        case 0xA4: case 0xA5: case 0xAC: case 0xAD: {
            modrm(); u32 a = gz(), b = rz(reg); int c = ((o2 & 1) ? (u8)R.r[ECX] : f8()) & 31; if (!c) break;
            u64 t; u32 v;
            if (o2 < 0xA8) { t = ((u64)a << n | b) << c; v = (u32)(t >> n) & mask(n); R.cf = (u64)a << c >> n & 1; }
            else { t = ((u64)b << n | a) >> (c - 1); R.cf = t & 1; v = (u32)(t >> 1) & mask(n); }
            szp(v, n); R.of = (a ^ v) >> (n - 1) & 1; pz(v); break; }
        case 0xAF: { modrm(); s64 a = osz ? (s16)R16(reg) : (s32)R.r[reg], b = osz ? (s16)g16() : (s32)g32(), t = a * b; wz(reg, (u32)t); R.cf = R.of = osz ? t != (s16)t : t != (s32)t; break; }
        case 0xB6: modrm(); wz(reg, g8()); break;
        case 0xB7: modrm(); wz(reg, g16()); break;
        case 0xBE: modrm(); wz(reg, (u32)(s8)g8()); break;
        case 0xBF: modrm(); wz(reg, (u32)(s16)g16()); break;
        case 0xBA: { modrm(); u32 a = gz(); int b = f8() & (n - 1); R.cf = a >> b & 1; if (reg == 5) pz(a | 1u << b); else if (reg == 6) pz(a & ~(1u << b)); else if (reg == 7) pz(a ^ 1u << b); break; }
        case 0xBC: { modrm(); u32 a = gz(); R.zf = !a; if (a) wz(reg, __builtin_ctz(a)); break; }
        case 0xBD: { modrm(); u32 a = gz(); R.zf = !a; if (a) wz(reg, 31 - __builtin_clz(a)); break; }
        case 0xB2: case 0xB4: case 0xB5: modrm(); { u32 o = rd(ea); u16 s = rw(ea + 4); R.r[reg] = o; setseg(o2 == 0xB2 ? SS : o2 == 0xB4 ? FS : GS, s); } break;
        default: bad2: fail("opcode 0f %02x at %x", o2, at); return;
        }
        break; }
    default: bad: fail("opcode %02x at %x", op, at);
    }
}

/* A breakpoint on the instruction where the run starts does not stop it, even if an interrupt comes first. */
int brkmask = 0xFF; u32 sp_stop;                /* sp_stop: also when the stack is above it */
int out_calls;                                  /* 1: also where a call through a pointer leaves the program */
u32 pc_run(u64 n) {
    u64 end = R.count + n; int first = 1; u32 here = R.ip;
    R.stop = STOP_LIMIT;
    while (R.count < end) {
        if (R.count >= next_event) hw_poll();
        if (R.intf) { int k = irq_pending(); if (k >= 0) irq(k); }
        u32 l = R.ip;
        if (!first && (is_code(l) ? brk[l] & brkmask : out_calls && brkmask && called_out)) { called_out = 0; return R.stop = STOP_BREAK; }
        if (!first && sp_stop && R.r[ESP] > sp_stop) return R.stop = STOP_BREAK;
        first = here != ~0u && l != here;       /* an interrupt's code: where the run started is still to come */
        if (!first) here = ~0u;
#ifdef SEAM
        seam_step();
        if (seam_undo && in_seam) R.count--;                                    /* it takes no time */
#endif
        step(); R.count++;
        if (R.stop) return R.stop;
    }
    return 0;
}
void cpu_init(void) { for (int k = 0; k < 256; k++) par[k] = !(__builtin_popcount(k) & 1); memset(&R, 0, sizeof R); nway = 0; }
