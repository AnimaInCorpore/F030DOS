/* The processor: 8086/80186 and the part of the 386 the 3D engine uses, real mode.
 * Target artefact: no DOS counterpart. */
#include "pc.h"
#include <stdarg.h>
#include <string.h>

Regs R;
u8 mem[MEMSIZE];
u32 org[MEMSIZE];
u8 brk[EXEMAX], cov[EXEMAX];
u32 cnt[EXEMAX];                    /* how often each instruction ran */
u32 way[65536]; u16 nway;           /* the last instructions that did not follow the one before */
char err[256];

/* where indirect transfers went: (site, target), deduplicated */
#define NLOG 65536
u32 jlog[NLOG][2]; u32 njlog;
static void jrec(u32 from, u32 to) {
    u32 h = (from * 2654435761u ^ to * 40503u) & (NLOG - 1);
    while (jlog[h][0]) {
        if (jlog[h][0] == from && jlog[h][1] == to) return;
        h = (h + 1) & (NLOG - 1);
    }
    if (njlog < NLOG - 100) { jlog[h][0] = from; jlog[h][1] = to; njlog++; }
}

void fail(const char *f, ...) {
    va_list v; va_start(v, f);
    if (R.stop != STOP_ERROR) vsnprintf(err, sizeof err, f, v);
    va_end(v);
    R.stop = STOP_ERROR;
}

u8 vga_read(u32 a); void vga_write(u32 a, u8 v);
extern u8 *ems_slot[4];
extern int ems_slot_page(int s);
#define FRAME 0xE0000

/* Every byte written, for the comparison with the translation: memory by its address,
 * EMS by 0x110000 + page * 0x4000 + offset.  dirty_at keeps who wrote it last. */
u32 dirty[DIRTYMAX], ndirty, dirty_at[NIDX]; int dirty_on;
u32 dirty_seen[NIDX], dirty_gen = 1;
/* Locals a function reads before it wrote them: their value is what earlier calls left on the
 * stack, which the translation does not have.  unread counts them by instruction. */
static u8 unset[MEMSIZE]; u32 unread[EXEMAX];
static void fresh(u32 lo, u32 n) { if (dirty_on) memset(unset + lo, 1, n); }
static void dirt_index(u32 a) {
    dirty_at[a] = R.at;
    if (dirty_seen[a] == dirty_gen) return;
    dirty_seen[a] = dirty_gen;
    if (ndirty < DIRTYMAX) dirty[ndirty++] = a;
}
void dirt(u32 a) {
    unset[a] = 0;
    if (a >= FRAME && a < FRAME + 0x10000) { int p = ems_slot_page((a >> 14) & 3); if (p < 0) return; a = MEMSIZE + p * 0x4000 + (a & 0x3FFF); }
    dirt_index(a);
}
void dirt_vga(u32 a, int p) { dirt_index(VIDX + 4 * a + p); }
void dirty_clear(void) { ndirty = 0; dirty_gen++; }
u8 rb(u32 a) {
    if (a < 0xA0000) return mem[a];
    if (R.at) cov[R.at] |= a >= FRAME ? 2 : 4;       /* reads EMS or video memory */
    if (a < 0xB0000) return vga_read(a - 0xA0000);
    if (a >= FRAME && a < FRAME + 0x10000) { u8 *p = ems_slot[(a >> 14) & 3]; return p ? p[a & 0x3FFF] : 0xFF; }
    if (a >= MEMSIZE) { fail("read of %x", a); return 0; }
    return mem[a];
}
void wb(u32 a, u8 v) {
    if (dirty_on) dirt(a);
    if (a < 0xA0000) { mem[a] = v; return; }
    if (R.at) cov[R.at] |= a >= FRAME ? 8 : 16;      /* writes them */
    if (a < 0xB0000) { vga_write(a - 0xA0000, v); return; }
    if (a >= FRAME && a < FRAME + 0x10000) { u8 *p = ems_slot[(a >> 14) & 3]; if (p) p[a & 0x3FFF] = v; return; }
    if (a >= MEMSIZE) { fail("write of %x", a); return; }
    mem[a] = v;
}
extern u32 *ems_org(u32 a);
static inline u32 *org_at(u32 a) {
    return a < 0xA0000 ? &org[a] : a >= FRAME && a < FRAME + 0x10000 ? ems_org(a) : 0;
}
u32 ems_odd[EXEMAX]; u32 ems_use[EXEMAX][4];
extern int ems_slot_page(int s);
static void ems_note(int s, u16 o) {
    u32 a = LIN(R.s[s], o); if (a < FRAME || a >= FRAME + 0x10000 || !R.at) return;
    int k = (a >> 14) & 3, b = (int)(((u32)R.s[s] << 4) - FRAME) >> 14;
    ems_use[R.at][k]++;
    if (b < 0 || ems_slot_page(k) - ems_slot_page(b) != k - b) ems_odd[R.at]++;
}
/* For fuzz.py: does the program read a byte that is another one in the translation, though nothing was found
 * different?  Then it looks where nothing it could rely on lies, as with a wrong pointer.  The first such read */
u8 *even_host; u32 even_top, even_ems, nodd, odd_at, odd_a;
u8 passed[EXEMAX];       /* instructions that copied such a byte: what differs after them is not their doing */
static void odd(u32 a) {
    u32 i = a, h = even_top - a;
    if (a >= FRAME && a < FRAME + 0x10000) { int p = ems_slot_page((a >> 14) & 3); if (p < 0) return; i = MEMSIZE + p * 0x4000 + (a & 0x3FFF); h = even_ems - (i - MEMSIZE); }
    else if (a >= 0xA0000) return;
    if (dirty_seen[i] != dirty_gen && even_host[h] != (a < 0xA0000 ? mem[a] : ems_slot[(a >> 14) & 3][a & 0x3FFF]) && !nodd++) { odd_at = R.at; odd_a = a; }
}
static inline u16 rsw(int s, u16 o) {
    if (even_host && own[R.at] && !(s == SS && o == (u16)R.r[SP])) { odd(LIN(R.s[s], o)); odd(LIN(R.s[s], (u16)(o + 1))); }      /* not what it pops */
    if (R.s[s] >= 0xD000) ems_note(s, o);
    u32 a = LIN(R.s[s], o);
    if (a < 0x9FFFF && unset[a] | unset[a + 1] && own[R.at]) unread[R.at]++;
    if (a < 0x9FFFF && o != 0xFFFF) return *(u16 *)(mem + a);
    return rb(a) | rb(LIN(R.s[s], (u16)(o + 1))) << 8;
}
static inline void wsw(int s, u16 o, u16 v) {
    if (R.s[s] >= 0xD000) ems_note(s, o);
    u32 a = LIN(R.s[s], o);
    if (a < 0x9FFFF && o != 0xFFFF) { *(u16 *)(mem + a) = v; if (dirty_on) { dirt(a); dirt(a + 1); } return; }
    wb(a, (u8)v); wb(LIN(R.s[s], (u16)(o + 1)), v >> 8);
}
static inline u32 rsd(int s, u16 o) { return rsw(s, o) | (u32)rsw(s, o + 2) << 16; }
static inline void wsd(int s, u16 o, u32 v) { wsw(s, o, (u16)v); wsw(s, o + 2, v >> 16); }
static inline u8 rsb(int s, u16 o) { if (even_host && own[R.at]) odd(LIN(R.s[s], o)); if (unset[LIN(R.s[s], o)] && own[R.at]) unread[R.at]++; if (R.s[s] >= 0xD000) ems_note(s, o); return rb(LIN(R.s[s], o)); }
static inline void wsb(int s, u16 o, u8 v) { if (R.s[s] >= 0xD000) ems_note(s, o); wb(LIN(R.s[s], o), v); }

#define R16(n) (*(u16 *)&R.r[n])
static inline u8 *R8(int n) { return n < 4 ? (u8 *)&R.r[n] : (u8 *)&R.r[n - 4] + 1; }

static inline void push16(u16 v) { R16(SP) -= 2; wsw(SS, R16(SP), v); }
static inline u16 pop16(void) { u16 v = rsw(SS, R16(SP)); R16(SP) += 2; return v; }
static inline void push32(u32 v) { R16(SP) -= 4; wsd(SS, R16(SP), v); }
static inline u32 pop32(void) { u32 v = rsd(SS, R16(SP)); R16(SP) += 4; return v; }

static u8 par[256];
static u16 hif;
static u16 getf(void) {
    return R.cf | 2 | R.pf << 2 | R.af << 4 | R.zf << 6 | R.sf << 7 | R.intf << 9 | R.df << 10 | R.of << 11 | hif;       /* a 386 in real mode keeps bits 12 to 14 */
}
static void setf(u16 f) { hif = f & 0x7000;
    R.cf = f & 1; R.pf = f >> 2 & 1; R.af = f >> 4 & 1; R.zf = f >> 6 & 1; R.sf = f >> 7 & 1;
    R.intf = f >> 9 & 1; R.df = f >> 10 & 1; R.of = f >> 11 & 1;
}
u16 pc_flags(void) { return getf(); }

void intr(int n) {
    push16(getf()); push16(R.s[CS]); push16(R.ip);
    R.intf = 0;
    R.ip = *(u16 *)(mem + n * 4); R.s[CS] = *(u16 *)(mem + n * 4 + 2);
}

/* one instruction's decode state */
static int seg, osz, asz, rep;
static u32 pc0;
static inline u8 f8(void) { return rsb(CS, R.ip++); }
static inline u16 f16(void) { u16 v = rsw(CS, R.ip); R.ip += 2; return v; }
static inline u32 f32(void) { u32 v = f16(); return v | (u32)f16() << 16; }
static inline u32 fz(void) { return osz ? f32() : f16(); }

static int mod, reg, rm; static u16 ea; static u32 ea32; static int easeg, islea;
static void modrm(void) {
    u8 m = f8(); mod = m >> 6; reg = m >> 3 & 7; rm = m & 7;
    if (mod == 3) return;
    int ds = DS; u32 a;
    if (asz) {
        int b = rm;
        a = 0;
        if (b == 4) {
            u8 sb = f8(); int sc = sb >> 6, ix = sb >> 3 & 7; b = sb & 7;
            if (ix != 4) a = R.r[ix] << sc;
            if (b == 5 && mod == 0) a += f32(); else { a += R.r[b]; if (b == 4 || b == 5) ds = SS; }
        } else if (b == 5 && mod == 0) a = f32();
        else { a = R.r[b]; if (b == 5) ds = SS; }
        if (mod == 1) a += (s8)f8(); else if (mod == 2) a += f32();
        ea32 = a;
        if (a > 0xFFFF && !islea) fail("32-bit address %x at %x", a, R.at);
    } else {
        switch (rm) {
        case 0: a = R16(BX) + R16(SI); break;
        case 1: a = R16(BX) + R16(DI); break;
        case 2: a = R16(BP) + R16(SI); ds = SS; break;
        case 3: a = R16(BP) + R16(DI); ds = SS; break;
        case 4: a = R16(SI); break;
        case 5: a = R16(DI); break;
        case 6: if (mod == 0) a = f16(); else { a = R16(BP); ds = SS; } break;
        default: a = R16(BX);
        }
        if (mod == 1) a += (s8)f8(); else if (mod == 2) a += f16();
    }
    ea = (u16)a; easeg = seg >= 0 ? seg : ds;
}
static inline u8 g8(void) { return mod == 3 ? *R8(rm) : rsb(easeg, ea); }
static inline void p8(u8 v) { if (mod == 3) *R8(rm) = v; else wsb(easeg, ea, v); }
static inline u16 g16(void) { return mod == 3 ? R16(rm) : rsw(easeg, ea); }
static inline void p16(u16 v) { if (mod == 3) R16(rm) = v; else wsw(easeg, ea, v); }
static inline u32 g32(void) { return mod == 3 ? R.r[rm] : rsd(easeg, ea); }
static inline void p32(u32 v) { if (mod == 3) R.r[rm] = v; else wsd(easeg, ea, v); }
static inline u32 gz(void) { return osz ? g32() : g16(); }
static inline void pz(u32 v) { if (osz) p32(v); else p16((u16)v); }
static inline u32 rz(int n) { return osz ? R.r[n] : R16(n); }
static inline void wz(int n, u32 v) { if (osz) R.r[n] = v; else R16(n) = (u16)v; }

/* bits: 8, 16 or 32 */
static inline u32 mask(int b) { return b == 32 ? 0xFFFFFFFFu : (1u << b) - 1; }
static inline void szp(u32 v, int b) { v &= mask(b); R.zf = v == 0; R.sf = v >> (b - 1) & 1; R.pf = par[v & 255]; }
static u32 alu(int op, u32 a, u32 b, int n) {
    u64 t; u32 v, m = mask(n);
    a &= m; b &= m;
    switch (op) {
    case 0: case 2: {
        u32 c = op == 2 ? R.cf : 0;
        t = (u64)a + b + c; v = (u32)t & m; R.cf = t >> n & 1; R.af = (a ^ b ^ v) >> 4 & 1;
        R.of = ((a ^ v) & (b ^ v)) >> (n - 1) & 1; break; }
    case 5: case 3: case 7: {
        u32 c = op == 3 ? R.cf : 0;
        t = (u64)a - b - c; v = (u32)t & m; R.cf = t >> n & 1; R.af = (a ^ b ^ v) >> 4 & 1;
        R.of = ((a ^ b) & (a ^ v)) >> (n - 1) & 1; break; }
    case 1: v = a | b; goto lg;
    case 4: v = a & b; goto lg;
    default: v = a ^ b;
    lg: R.cf = R.of = R.af = 0;
    }
    szp(v, n);
    return v;
}
static u32 incdec(u32 a, int d, int n) {
    u8 c = R.cf; u32 v = alu(d > 0 ? 0 : 5, a, 1, n); R.cf = c; return v;
}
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
static void xfer(u16 cs, u16 ip) {           /* indirect or far: remember where it went */
    R.s[CS] = cs; R.ip = ip;
}
/* INT 0.  The 3D engine has its own handler while it works; the C library's ends the program. */
static void divide(void) {
    if (R.at < 0x93C0 || R.at >= 0x11520) { fail("\"Divide error\": DOS ends the program at %x", R.at); return; }
    R.ip = (u16)pc0; intr(0);
}
static void grp3(int n) {
    u32 a = n == 8 ? g8() : gz(); u32 m = mask(n);
    switch (reg) {
    case 0: case 1: alu(4, a, n == 8 ? f8() : fz(), n); break;
    case 2: if (n == 8) p8(~a); else pz(~a & m); break;
    case 3: { u32 v = alu(5, 0, a, n); if (n == 8) p8(v); else pz(v); break; }
    case 4: if (n == 8) { R16(AX) = (u8)R.r[AX] * a; R.cf = R.of = R16(AX) > 255; }
            else if (n == 16) { u32 t = R16(AX) * a; R16(AX) = (u16)t; R16(DX) = t >> 16; R.cf = R.of = R16(DX) != 0; }
            else { u64 t = (u64)R.r[AX] * a; R.r[AX] = (u32)t; R.r[DX] = t >> 32; R.cf = R.of = R.r[DX] != 0; }
            break;
    case 5: if (n == 8) { s16 t = (s8)R.r[AX] * (s8)a; R16(AX) = t; R.cf = R.of = t != (s8)t; }
            else if (n == 16) { s32 t = (s16)R16(AX) * (s16)a; R16(AX) = (u16)t; R16(DX) = (u32)t >> 16; R.cf = R.of = t != (s16)t; }
            else { s64 t = (s64)(s32)R.r[AX] * (s32)a; R.r[AX] = (u32)t; R.r[DX] = (u64)t >> 32; R.cf = R.of = t != (s32)t; }
            break;
    case 6: if (n == 8) { u32 d = R16(AX); if (!a || d / a > 255) { divide(); return; } *R8(0) = d / a; *R8(4) = d % a; }
            else if (n == 16) { u32 d = (u32)R16(DX) << 16 | R16(AX); if (!a || d / a > 65535) { divide(); return; } R16(AX) = d / a; R16(DX) = d % a; }
            else { u64 d = (u64)R.r[DX] << 32 | R.r[AX]; if (!a || d / a > 0xFFFFFFFFu) { divide(); return; } R.r[AX] = d / a; R.r[DX] = d % a; }
            break;
    default: if (n == 8) { s32 d = (s16)R16(AX), q; s8 b = (s8)a; q = b ? d / b : 999; if (q != (s8)q) { divide(); return; } *R8(0) = q; *R8(4) = d % b; }
            else if (n == 16) { s64 d = (s32)((u32)R16(DX) << 16 | R16(AX)), q; s16 b = (s16)a; q = b ? d / b : 99999; if (q != (s16)q) { divide(); return; } R16(AX) = (u16)q; R16(DX) = (u16)(d % b); }
            else { s64 d = (s64)((u64)R.r[DX] << 32 | R.r[AX]), q; s32 b = (s32)a; q = b && !(d == INT64_MIN && b == -1) ? d / b : INT64_MAX; if (q != (s32)q) { divide(); return; } R.r[AX] = (u32)q; R.r[DX] = (u32)(d % b); }
    }
}
static void strop(u8 op) {
    int n = op & 1 ? (osz ? 4 : 2) : 1, d = R.df ? -n : n, src = seg >= 0 ? seg : DS;
    int isc = (op & 0xF6) == 0xA6;       /* cmps, scas */
    if (rep && R16(CX) == 0) return;
    for (;;) {
        u16 si = R16(SI), di = R16(DI); u32 v, w;
        switch (op & 0xFE) {
        case 0xA4: {
            for (int k = 0; k < n; k++) {
                u32 a = LIN(R.s[src], (u16)(si + k)), b = LIN(R.s[ES], (u16)(di + k));
                if (R.s[src] >= 0xD000) ems_note(src, si + k);
                if (R.s[ES] >= 0xD000) ems_note(ES, di + k);
                if (even_host && own[R.at]) { u32 was = nodd, at = odd_at, oa = odd_a; odd(a); if (nodd != was) { passed[R.at] = 1; nodd = was; odd_at = at; odd_a = oa; } }
                wb(b, rb(a));
                u32 *oa = org_at(a), *ob = org_at(b);
                if (ob) *ob = oa ? *oa : 0;
            }
            R16(SI) += d; R16(DI) += d; break; }
        case 0xA6: v = n == 1 ? rsb(src, si) : n == 2 ? rsw(src, si) : rsd(src, si);
            w = n == 1 ? rsb(ES, di) : n == 2 ? rsw(ES, di) : rsd(ES, di);
            alu(7, v, w, n * 8); R16(SI) += d; R16(DI) += d; break;
        case 0xAA: if (n == 1) wsb(ES, di, (u8)R.r[AX]); else if (n == 2) wsw(ES, di, R16(AX)); else wsd(ES, di, R.r[AX]); R16(DI) += d; break;
        case 0xAC: if (n == 1) *R8(0) = rsb(src, si); else if (n == 2) R16(AX) = rsw(src, si); else R.r[AX] = rsd(src, si); R16(SI) += d; break;
        case 0xAE: v = n == 1 ? rsb(ES, di) : n == 2 ? rsw(ES, di) : rsd(ES, di); alu(7, R.r[AX], v, n * 8); R16(DI) += d; break;
        case 0x6C: wsb(ES, di, port_in(R16(DX))); R16(DI) += d; break;
        default: port_out(R16(DX), rsb(src, si)); R16(SI) += d; break;
        }
        if (!rep) return;
        R.count++;
        if (--R16(CX) == 0) return;
        if (isc && R.zf != (rep == 2)) return;   /* rep=2: repe, 1: repne */
    }
}

static void step(void) {
    static u32 lastat;
    u32 lin = LIN(R.s[CS], R.ip);
    u32 at = lin < MEMSIZE ? org[lin] : 0;
    R.at = at ? at - 1 : 0;
    if (at) { cov[at - 1] |= 1; cnt[at - 1]++; if (at - lastat > 7) way[nway++] = at - 1; lastat = at; }
    pc0 = R.ip; seg = -1; osz = asz = rep = 0;
    u8 op; int n;
again:
    op = f8();
    switch (op) {
    case 0x26: seg = ES; goto again; case 0x2E: seg = CS; goto again; case 0x36: seg = SS; goto again; case 0x3E: seg = DS; goto again;
    case 0x64: seg = FS; goto again; case 0x65: seg = GS; goto again;
    case 0x66: osz = 1; goto again; case 0x67: asz = 1; goto again;
    case 0xF0: goto again; case 0xF2: rep = 1; goto again; case 0xF3: rep = 2; goto again;
    }
    n = osz ? 32 : 16;
    if (op < 0x40 && (op & 7) < 6) {
        int k = op >> 3; u32 v;
        switch (op & 7) {
        case 0: modrm(); v = alu(k, g8(), *R8(reg), 8); if (k != 7) p8(v); break;
        case 1: modrm(); v = alu(k, gz(), rz(reg), n); if (k != 7) pz(v); break;
        case 2: modrm(); v = alu(k, *R8(reg), g8(), 8); if (k != 7) *R8(reg) = v; break;
        case 3: modrm(); v = alu(k, rz(reg), gz(), n); if (k != 7) wz(reg, v); break;
        case 4: v = alu(k, *R8(0), f8(), 8); if (k != 7) *R8(0) = v; break;
        default: v = alu(k, rz(AX), fz(), n); if (k != 7) wz(AX, v);
        }
        return;
    }
    switch (op) {
    case 0x06: case 0x0E: case 0x16: case 0x1E: if (osz) push32(R.s[op >> 3]); else push16(R.s[op >> 3]); break;
    case 0x07: case 0x17: case 0x1F: R.s[op >> 3] = osz ? (u16)pop32() : pop16(); break;
    case 0x27: { u8 a = *R8(0), c = R.cf; R.cf = 0; if ((a & 15) > 9 || R.af) { *R8(0) += 6; R.cf = c | (*R8(0) < 6); R.af = 1; } else R.af = 0; if (a > 0x99 || c) { *R8(0) += 0x60; R.cf = 1; } szp(*R8(0), 8); break; }
    case 0x2F: { u8 a = *R8(0), c = R.cf; R.cf = 0; if ((a & 15) > 9 || R.af) { R.cf = c | (*R8(0) < 6); *R8(0) -= 6; R.af = 1; } else R.af = 0; if (a > 0x99 || c) { *R8(0) -= 0x60; R.cf = 1; } szp(*R8(0), 8); break; }
    case 0x37: if ((R.r[AX] & 15) > 9 || R.af) { R16(AX) += 0x106; R.af = R.cf = 1; } else R.af = R.cf = 0; *R8(0) &= 15; break;
    case 0x3F: if ((R.r[AX] & 15) > 9 || R.af) { R16(AX) -= 0x106; R.af = R.cf = 1; } else R.af = R.cf = 0; *R8(0) &= 15; break;
    case 0x40 ... 0x47: wz(op & 7, incdec(rz(op & 7), 1, n)); break;
    case 0x48 ... 0x4F: wz(op & 7, incdec(rz(op & 7), -1, n)); if (op == 0x4C) fresh(LIN(R.s[SS], R16(SP)), 1); break;
    case 0x50 ... 0x57: if (osz) push32(R.r[op & 7]); else push16(R16(op & 7)); break;
    case 0x58 ... 0x5F: if (osz) R.r[op & 7] = pop32(); else { u16 v = pop16(); R16(op & 7) = v; } break;
    case 0x60: { u16 s = R16(SP); for (int k = 0; k < 8; k++) push16(k == SP ? s : R16(k)); break; }
    case 0x61: for (int k = 7; k >= 0; k--) { u16 v = pop16(); if (k != SP) R16(k) = v; } break;
    case 0x68: if (osz) push32(f32()); else push16(f16()); break;
    case 0x6A: if (osz) push32((s8)f8()); else push16((s8)f8()); break;
    case 0x69: case 0x6B: { modrm(); s32 a = osz ? (s32)g32() : (s16)g16(), b = op == 0x6B ? (s8)f8() : osz ? (s32)f32() : (s16)f16(); s64 t = (s64)a * b; wz(reg, (u32)t); R.cf = R.of = osz ? t != (s32)t : t != (s16)t; break; }
    case 0x6C ... 0x6F: case 0xA4 ... 0xA7: case 0xAA ... 0xAF: strop(op); break;
    case 0x70 ... 0x7F: { s8 d = f8(); if (cond(op & 15)) R.ip += d; break; }
    case 0x80: case 0x82: { modrm(); u32 a = g8(), v = alu(reg, a, f8(), 8); if (reg != 7) p8(v); break; }
    case 0x81: { modrm(); u32 a = gz(), v = alu(reg, a, fz(), n); if (reg != 7) pz(v); if (reg == 5 && mod == 3 && rm == 4) fresh(LIN(R.s[SS], v), (u16)(a - v)); break; }
    case 0x83: { modrm(); u32 a = gz(), v = alu(reg, a, (s8)f8(), n); if (reg != 7) pz(v); if (reg == 5 && mod == 3 && rm == 4) fresh(LIN(R.s[SS], v), (u16)(a - v)); break; }
    case 0x84: modrm(); alu(4, g8(), *R8(reg), 8); break;
    case 0x85: modrm(); alu(4, gz(), rz(reg), n); break;
    case 0x86: { modrm(); u8 v = g8(); p8(*R8(reg)); *R8(reg) = v; break; }
    case 0x87: { modrm(); u32 v = gz(); pz(rz(reg)); wz(reg, v); break; }
    case 0x88: modrm(); p8(*R8(reg)); break;
    case 0x89: modrm(); pz(rz(reg)); break;
    case 0x8A: modrm(); *R8(reg) = g8(); break;
    case 0x8B: modrm(); wz(reg, gz()); break;
    case 0x8C: modrm(); if (mod == 3 && osz) R.r[rm] = R.s[reg]; else p16(R.s[reg]); break;
    case 0x8D: islea = 1; modrm(); islea = 0; wz(reg, asz ? ea32 : ea); break;
    case 0x8E: modrm(); if (reg == CS || reg > 5) { fail("mov to segment %d at %x", reg, R.at); return; } R.s[reg] = g16(); break;
    case 0x8F: { u32 v = osz ? pop32() : pop16(); modrm(); pz(v); break; }
    case 0x90 ... 0x97: { u32 v = rz(AX); wz(AX, rz(op & 7)); wz(op & 7, v); break; }
    case 0x98: if (osz) R.r[AX] = (s16)R.r[AX]; else R16(AX) = (s8)R.r[AX]; break;
    case 0x99: if (osz) R.r[DX] = (s32)R.r[AX] >> 31; else R16(DX) = (s16)R16(AX) >> 15; break;
    case 0x9A: { u16 o = f16(), s = f16(); push16(R.s[CS]); push16(R.ip); R.s[CS] = s; R.ip = o; break; }
    case 0x9B: break;
    case 0x9C: push16(getf()); break;
    case 0x9D: setf(pop16()); break;
    case 0x9E: { u8 a = *R8(4); R.cf = a & 1; R.pf = a >> 2 & 1; R.af = a >> 4 & 1; R.zf = a >> 6 & 1; R.sf = a >> 7; break; }
    case 0x9F: *R8(4) = (u8)getf(); break;
    case 0xA0: *R8(0) = rsb(seg >= 0 ? seg : DS, asz ? (u16)f32() : f16()); break;
    case 0xA1: { u16 o = asz ? (u16)f32() : f16(); int s = seg >= 0 ? seg : DS; if (osz) R.r[AX] = rsd(s, o); else R16(AX) = rsw(s, o); break; }
    case 0xA2: wsb(seg >= 0 ? seg : DS, asz ? (u16)f32() : f16(), *R8(0)); break;
    case 0xA3: { u16 o = asz ? (u16)f32() : f16(); int s = seg >= 0 ? seg : DS; if (osz) wsd(s, o, R.r[AX]); else wsw(s, o, R16(AX)); break; }
    case 0xA8: alu(4, *R8(0), f8(), 8); break;
    case 0xA9: alu(4, rz(AX), fz(), n); break;
    case 0xB0 ... 0xB7: *R8(op & 7) = f8(); break;
    case 0xB8 ... 0xBF: wz(op & 7, fz()); break;
    case 0xC0: { modrm(); u8 v = g8(); p8(shift(reg, v, f8(), 8)); break; }
    case 0xC1: { modrm(); u32 v = gz(); pz(shift(reg, v, f8(), n)); break; }
    case 0xD0: { modrm(); p8(shift(reg, g8(), 1, 8)); break; }
    case 0xD1: { modrm(); pz(shift(reg, gz(), 1, n)); break; }
    case 0xD2: { modrm(); p8(shift(reg, g8(), (u8)R.r[CX], 8)); break; }
    case 0xD3: { modrm(); pz(shift(reg, gz(), (u8)R.r[CX], n)); break; }
    case 0xC2: { u16 k = f16(); R.ip = pop16(); R16(SP) += k; break; }
    case 0xC3: R.ip = pop16(); break;
    case 0xC4: case 0xC5: modrm(); if (osz) { fail("les 32 at %x", R.at); return; } { u16 o = rsw(easeg, ea), s = rsw(easeg, ea + 2); R16(reg) = o; R.s[op == 0xC4 ? ES : DS] = s; } break;
    case 0xC6: { modrm(); p8(f8()); break; }
    case 0xC7: { modrm(); pz(fz()); break; }
    case 0xC8: { u16 sz = f16(); u8 lv = f8(); if (lv) { fail("enter level at %x", R.at); return; } push16(R16(BP)); R16(BP) = R16(SP); R16(SP) -= sz; fresh(LIN(R.s[SS], R16(SP)), sz); break; }
    case 0xC9: R16(SP) = R16(BP); R16(BP) = pop16(); break;
    case 0xCA: { u16 k = f16(); u16 o = pop16(), s = pop16(); R16(SP) += k; xfer(s, o); break; }
    case 0xCB: { u16 o = pop16(), s = pop16(); xfer(s, o); break; }
    case 0xCC: intr(3); break;
    case 0xCD: { u8 k = f8(); if (!(*(u16 *)(mem + k * 4 + 2) >= 0xF000 && dos_int(k))) intr(k); break; }
    case 0xCF: { u16 o = pop16(), s = pop16(), f = pop16(); xfer(s, o); setf(f); break; }
    case 0xD4: { u8 b = f8(), a = *R8(0); *R8(4) = a / b; *R8(0) = a % b; szp(*R8(0), 8); break; }
    case 0xD5: { u8 b = f8(); u8 v = *R8(4) * b + *R8(0); R16(AX) = v; szp(v, 8); break; }
    case 0xD7: *R8(0) = rsb(seg >= 0 ? seg : DS, R16(BX) + *R8(0)); break;
    case 0xE0: case 0xE1: case 0xE2: { s8 d = f8(); R16(CX)--; if (R16(CX) && (op == 0xE2 || R.zf == (op == 0xE1))) R.ip += d; break; }
    case 0xE3: { s8 d = f8(); if (!R16(CX)) R.ip += d; break; }
    case 0xE4: *R8(0) = port_in(f8()); break;
    case 0xE5: { u8 p = f8(); R16(AX) = port_in(p) | port_in(p + 1) << 8; break; }
    case 0xE6: port_out(f8(), *R8(0)); break;
    case 0xE7: { u8 p = f8(); port_out(p, *R8(0)); port_out(p + 1, *R8(4)); break; }
    case 0xEC: *R8(0) = port_in(R16(DX)); break;
    case 0xED: R16(AX) = port_in(R16(DX)) | port_in(R16(DX) + 1) << 8; break;
    case 0xEE: port_out(R16(DX), *R8(0)); break;
    case 0xEF: port_out(R16(DX), *R8(0)); port_out(R16(DX) + 1, *R8(4)); break;
    case 0xE8: { u16 d = f16(); push16(R.ip); R.ip += d; break; }
    case 0xE9: { u16 d = f16(); R.ip += d; break; }
    case 0xEA: { u16 o = f16(), s = f16(); xfer(s, o); break; }
    case 0xEB: { s8 d = f8(); R.ip += d; break; }
    case 0xF5: R.cf ^= 1; break; case 0xF8: R.cf = 0; break; case 0xF9: R.cf = 1; break;
    case 0xFA: R.intf = 0; break; case 0xFB: R.intf = 1; break; case 0xFC: R.df = 0; break; case 0xFD: R.df = 1; break;
    case 0xF6: modrm(); grp3(8); break;
    case 0xF7: modrm(); grp3(n); break;
    case 0xFE: { modrm(); if (reg > 1) { fail("FE /%d at %x", reg, R.at); return; } p8(incdec(g8(), reg ? -1 : 1, 8)); break; }
    case 0xFF: {
        modrm(); u32 from = at; u16 o, s;
        switch (reg) {
        case 0: pz(incdec(gz(), 1, n)); break;
        case 1: pz(incdec(gz(), -1, n)); break;
        case 2: o = g16(); push16(R.ip); R.ip = o; break;
        case 3: o = rsw(easeg, ea); s = rsw(easeg, ea + 2); push16(R.s[CS]); push16(R.ip); R.s[CS] = s; R.ip = o; break;
        case 4: R.ip = g16(); break;
        case 5: o = rsw(easeg, ea); s = rsw(easeg, ea + 2); R.s[CS] = s; R.ip = o; break;
        case 6: if (osz) push32(g32()); else push16(g16()); break;
        default: fail("FF /7 at %x", R.at); return;
        }
        if (reg >= 2 && reg <= 5 && from) { u32 l = LIN(R.s[CS], R.ip); jrec(from - 1, l < MEMSIZE && org[l] ? org[l] - 1 : 0x80000000u | l); }
        break; }
    case 0x0F: {
        u8 o2 = f8();
        switch (o2) {
        case 0x80 ... 0x8F: { u32 d = fz(); if (cond(o2 & 15)) R.ip += (u16)d; break; }
        case 0x90 ... 0x9F: modrm(); p8(cond(o2 & 15)); break;
        case 0xA0: push16(R.s[FS]); break; case 0xA1: R.s[FS] = pop16(); break;
        case 0xA8: push16(R.s[GS]); break; case 0xA9: R.s[GS] = pop16(); break;
        case 0xA4: case 0xA5: case 0xAC: case 0xAD: {
            modrm(); u32 a = gz(), b = rz(reg); int c = ((o2 & 1) ? (u8)R.r[CX] : f8()) & 31; if (!c) break;
            u64 t; u32 v;
            if (o2 < 0xA8) { t = ((u64)a << n | b) << c; v = (u32)(t >> n) & mask(n); R.cf = (u64)a << c >> n & 1; }
            else { t = ((u64)b << n | a) >> (c - 1); R.cf = t & 1; v = (u32)(t >> 1) & mask(n); }
            szp(v, n); R.of = (a ^ v) >> (n - 1) & 1; pz(v); break; }
        case 0xAF: { modrm(); s64 a = osz ? (s32)R.r[reg] : (s16)R16(reg), b = osz ? (s32)g32() : (s16)g16(), t = a * b; wz(reg, (u32)t); R.cf = R.of = osz ? t != (s32)t : t != (s16)t; break; }
        case 0xB2: case 0xB4: case 0xB5: { modrm(); u16 o = rsw(easeg, ea), s = rsw(easeg, ea + 2); R16(reg) = o; R.s[o2 == 0xB2 ? SS : o2 == 0xB4 ? FS : GS] = s; break; }
        case 0xB6: { modrm(); wz(reg, g8()); break; }
        case 0xB7: { modrm(); wz(reg, g16()); break; }
        case 0xBE: { modrm(); wz(reg, (u32)(s8)g8()); break; }
        case 0xBF: { modrm(); wz(reg, (u32)(s16)g16()); break; }
        case 0xBA: { modrm(); u32 a = gz(); int b = f8() & (n - 1); R.cf = a >> b & 1; if (reg == 5) pz(a | 1u << b); else if (reg == 6) pz(a & ~(1u << b)); else if (reg == 7) pz(a ^ 1u << b); break; }
        case 0xA3: { modrm(); R.cf = gz() >> (rz(reg) & (n - 1)) & 1; break; }
        case 0xBC: { modrm(); u32 a = gz(); R.zf = !a; if (a) wz(reg, __builtin_ctz(a)); break; }
        case 0xBD: { modrm(); u32 a = gz(); R.zf = !a; if (a) wz(reg, 31 - __builtin_clz(a)); break; }
        default: fail("opcode 0f %02x at %x (%04x:%04x)", o2, R.at, R.s[CS], (u16)pc0); return;
        }
        break; }
    default: fail("opcode %02x at %x (%04x:%04x)", op, R.at, R.s[CS], (u16)pc0);
    }
}

int inhibit;
extern int irq_pending(void);
extern u64 next_event;
/* breakpoints are file offsets; the one the run starts on does not stop it, even if an interrupt comes first.  With sp_stop set
 * the run also stops when the stack is above it and code of `own` units runs again. */
int brkmask = 0xFF; u32 sp_stop; u8 own[EXEMAX];
u32 pc_at(void) { u32 l = LIN(R.s[CS], R.ip); u32 o = l < MEMSIZE ? org[l] : 0; return o ? o - 1 : 0; }
u32 pc_run(u64 n) {
    u64 end = R.count + n;
    R.stop = STOP_LIMIT;
    int first = 1; u32 here = LIN(R.s[CS], R.ip);
    while (R.count < end) {
        if (R.count >= next_event) hw_poll();
        if (R.intf) { int k = irq_pending(); if (k >= 0) intr(k); }
        u32 l = LIN(R.s[CS], R.ip);
        u32 o = l < MEMSIZE ? org[l] : 0;
        if (o && ((brk[o - 1] & brkmask) || (sp_stop && R16(SP) > sp_stop && own[o - 1])) && !first) { R.at = o - 1; R.stop = STOP_BREAK; return R.stop; }
        first = here != ~0u && l != here;       /* an interrupt's code: where the run started is still to come */
        if (!first) here = ~0u;
        step();
        R.count++;
        if (R.stop) return R.stop;
    }
    return 0;
}
void cpu_init(void) {
    for (int k = 0; k < 256; k++) par[k] = !(__builtin_popcount(k) & 1);
    memset(&R, 0, sizeof R);
}
