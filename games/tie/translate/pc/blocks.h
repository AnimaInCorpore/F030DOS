/* Every block of the program and of its translation from the same state, chosen at random.
 *
 * The translator leaves nothing pending between blocks: at each label all registers, the stack pointer and
 * the flags that are still read are the PC's (emit.py, enter and leave).  So a run may begin at any of them,
 * with any registers and any memory, and the two have to agree again at the next one.  A run that the PC
 * cannot make (it reads outside of the memory, divides by 0, writes into the code) says nothing and is thrown away.
 * Part of lock.c with -DBLOCKS; translate/blocks.py.  Target artefact: no DOS counterpart. */
u8 pm[MEMSIZE + 16], ph[HOST];                  /* the memory that every run begins with, and the 68030's */
u32 host_of[CODED]; s32 depth_of[CODED], frame_of[CODED]; u8 needs[CODED];
u8 after_call[CODED], insn[CODED], proved[CODED];
u8 dead_of[CODED];                             /* registers that nobody reads any more from there on */
static Regs r0;
u32 pops_of[CODED], tried[CODED], good[CODED], sp0;
#define PAIRS (1 << 17)
u64 pair[PAIRS];                                /* where an indirect jump may lead */
u32 rlog[512][2], nrlog; int rlog_on;           /* what the reference has read or written: address, size */
u32 below;                                      /* it has read below the stack pointer, where the return addresses of the two differ.  (Watcom loads a word at -4 as the upper half of a long at -6: that is no such read) */
u64 segments; u32 discards; char bdiff[64][512]; u32 nbdiff, bdiff_at[64];
#define RETX CODE0                              /* the caller; the 68030's */
#define BACK 0x13ECBA6                          /* no number that the game has */
/* A walk through a table (emit.py, walk_code) leaves the index it computed as it is, if nobody reads it any more.  Then
 * (dead_of) this register alone may differ until it has a new value: if somebody read it, something else would differ. */
static u32 stale; u32 walks[1024][3], nwalks;   /* registers, one bit each; where: from, to, which */
#define NONE (-0x7FFFFFFF)
#define CHK (0x8B2EE + SHIFT)                   /* Watcom's test for a stack overflow, which the translation leaves out */

static u64 rs;
static u32 rnd(void) { rs ^= rs << 13; rs ^= rs >> 7; rs ^= rs << 17; return (u32)(rs >> 16); }
static u32 near;                                /* where the run began: the numbers that the code there compares with */
static u32 pick1(void) {
    u32 v = rnd();
    if (!(rnd() & 3)) {
        u8 *p = pm + near + v % 100; v = rnd(); u32 w = (v & 3) == 0 ? *(u32 *)p : (v & 3) == 1 ? *(u16 *)p : (v & 3) == 2 ? *p : (u32)(s8)*p;
        return w + (v >> 2 & 3 ? 0 : v >> 4 & 1 ? 1 : -1) + (v >> 5 & 7 ? 0 : v & 0xFFFF0000);
    }
    switch (rnd() & 15) {
    case 0: case 1: return v & 3;
    case 2: return v & 31;
    case 3: return v & 255;
    case 4: return v % 120 * 0x58;
    case 5: return v & 0xFFFF;
    case 6: return v;
    case 7: return -(v & 255);
    case 8: case 9: return DATA0 + v % (DATA1 - DATA0 - 0x1000);
    case 10: return (DATA0 + v % (DATA1 - DATA0 - 0x1000)) & ~3u;
    case 11: return 0xE38BC + SHIFT + v % 120 * 0x58;
    case 12: return HEAP0 + (v & 0x3FFFFF);
    case 13: return 0x80000000u >> (v & 31) | (v >> 8 & 1);
    default: { u32 w = *(u32 *)(pm + DATA0 + (v % (DATA1 - DATA0 - 0x1000) & ~3u)); return w; }
    }
}
static u32 was[16], nwas;
static u32 pick(void) {                         /* now and then a number that there was already, or its neighbour: many blocks compare two */
    u32 v = rnd();
    if (!(v & 7)) { u32 w = was[v >> 3 & 15]; return v >> 7 & 3 ? w : v >> 9 & 1 ? w + 1 : w - 1; }
    return was[nwas++ & 15] = pick1();
}
static u32 und[1 << 20], nund;
static void undo(void) {
    for (u32 k = 0; k < nund; k++) { u32 i = und[k]; mem[i] = pm[i]; host[TOP - 1 - i] = ph[TOP - 1 - i]; }
    nund = 0;
}
static void remember(void) {
    for (u32 k = 0; k < ndirty && nund < 1 << 20; k++) und[nund++] = dirty[k];
    for (u32 k = 0; k < ntdirty && nund < 1 << 20; k++) und[nund++] = tdirty[k];
    dirty_clear(); ntdirty = 0; tgen++;
}
static void give(u32 a, int n, u32 v) {         /* to both */
    for (int k = 0; k < n; k++, a++) { mem[a] = host[TOP - 1 - a] = v >> 8 * k; if (nund < 1 << 20) und[nund++] = a; }
}
static u32 flags_at(void) { return R.cf | R.of << 1 | R.zf << 2 | R.sf << 3; }        /* as the 68030 has them: C V Z N */
static void scramble(void) {                    /* what the translation may not rely on */
    TS(D7, pick()); for (int k = 0; k < 4; k++) m68k_set_reg(M68K_REG_A0 + k, rnd());
}
static void sync(u32 pc, u32 need, int entry) {
    u32 v[7]; for (int k = 0; k < 7; k++) v[k] = m68k_get_reg(0, GPR[k][0]);
    regs_over(); for (int k = 0; k < 7; k++) if (stale >> k & 1) m68k_set_reg(GPR[k][0], v[k]);
    scramble();
    TS(A6, TOP - R.r[ESP] - 4 * entry); TS(PC, pc);
    TS(SR, 0x2700 | (flags_at() & need | rnd() & ~need & 15) | (rnd() & 1) << 4);
}
static int is_stop(u32 a) { return !is_code(a) || a == RETX || host_of[a]; }
static int segs;                                /* pieces of this run */
static u32 seg[1 << 16], nseg;                  /* the instructions since the two last agreed */
static u32 left_by;                             /* the last of them */
static int ref_step(void) {                     /* the reference to its next stop; 0: it cannot */
    u32 wrote = ndirty;
    do {
        u32 l = R.ip; u8 *p = mem + l;
        if (!is_code(l) || !insn[l] || nseg >= 20000) return 0;
        while (*p == 0x66 || *p == 0x2E) p++;
        if ((*p == 0xF2 || *p == 0xF3) && (R.r[ECX] > 5000 && !(*p == 0xF2 && p[1] == 0xAE) || !R.r[ECX] && !nseg && !segs)) return 0;      /* too long, but for the search for the end of a text; of length 0 it leaves the flags of what came before */
        seg[nseg++] = left_by = l;
        u32 ecx = R.r[ECX]; pc_run(1);
        if (*p == 0xF2 && ecx - R.r[ECX] > 50000) return 0;
        for (; wrote < ndirty; wrote++) if (is_code(dirty[wrote])) return 0;    /* the drivers' code: cpu.c guards the program's only */
        if (R.ip == CHK) { R.ip = *(u32 *)(mem + R.r[ESP]); R.r[ESP] += 8; }
        memcpy(R.s, r0.s, sizeof R.s); memcpy(R.sb, r0.sb, sizeof R.sb);        /* flat: a selector from the random memory is none */
        if (R.stop == STOP_ERROR || R.stop == STOP_EXIT) { R.stop = 0; return 0; }
        if (*p == 0xFF && (p[1] >> 3 & 7) == 4) {                               /* a jump through a table: past its end anything is there */
            u64 key = (u64)l << 32 | R.ip; u32 h = (u32)(key * 0x9E3779B97F4A7C15ull >> 47);
            while (pair[h] && pair[h] != key) h = (h + 1) & (PAIRS - 1);
            if (!pair[h]) return 0;
        }
        if ((*p == 0xC3 || *p == 0xC2) && R.ip != RETX) return 0;               /* from a stack that nobody has called with */
        if (*p == 0xFF && (p[1] >> 3 & 7) == 2 && (is_code(R.ip) ? !xkind[R.ip] : R.ip >= plo && R.ip < phi)) return 0;      /* a pointer into the middle of a function */
    } while (!is_stop(R.ip));
    return 1;
}
static const char *agree(int entry, u32 need, u32 *other) { /* at the same place: is all the same?  other: which registers are not */
    static char w[200]; u32 esp = R.r[ESP]; *other = 0;
    if (entry) for (int k = 0; k < 4; k++) host[TOP - 1 - esp - k] = mem[esp + k];
    if ((!entry || R.ip == RETX) && T(A7) != (R.ip == RETX ? 0x1300000 : 0x1300000 - 4)) { snprintf(w, sizeof w, "a7 is %x", T(A7)); return w; }
    if (T(A6) != TOP - esp - 4 * entry) { snprintf(w, sizeof w, "a6 is %x, not %x", T(A6), TOP - esp - 4 * entry); return w; }
    for (int s = 0; s < 2; s++) for (u32 k = 0; k < (s ? ntdirty : ndirty); k++) {
        u32 i = s ? tdirty[k] : dirty[k];
        if (mem[i] != host[TOP - 1 - i] && !(i < esp && i >= esp - 0x8000)) { snprintf(w, sizeof w, "byte %x is %x, not %x (%s %x)", i, host[TOP - 1 - i], mem[i], s ? "written at pc" : "written at", s ? tdirty_at[i] : dirty_at[i]); return w; }
    }
    if ((T(SR) ^ flags_at()) & need) { snprintf(w, sizeof w, "the flags CVZN are %x, not %x, of %x", T(SR) & 15, flags_at(), need); return w; }
    for (int k = 0; k < 7; k++) { u32 v = m68k_get_reg(0, GPR[k][0]); if (v != R.r[GPR[k][1]]) { *other |= 1 << k; snprintf(w, sizeof w, "%s is %x, not %x", NAME[k], v, R.r[GPR[k][1]]); } }
    return *other ? w : 0;
}
static u64 lets;                                /* at these blocks of the run a register may differ */
static int asks;                                /* that is all that was wrong at this block */
static int trial(u32 at) {                      /* 1 one block or more agreed, 0 nothing said, -1 a difference */
    static u32 mut[512][2], nmut, mut_at;
    if (mut_at == at && nrlog && !lets) { nmut = nrlog; memcpy(mut, rlog, nmut * sizeof *mut); }
    else if (mut_at != at) nmut = 0;
    mut_at = at; nrlog = 0; rlog_on = 0;
    remember(); undo(); stale = 0; near = at; asks = -1; below = 0; nwas = 0; memset(was, 0, sizeof was);
    memcpy(R.s, r0.s, sizeof R.s); memcpy(R.sb, r0.sb, sizeof R.sb);
    R.r[ESP] = sp0 - 4 * (rnd() % (rnd() & 1 ? 4 : 0x1600));
    for (int k = 0; k < 7; k++) R.r[GPR[k][1]] = pick();
    u32 esp = R.r[ESP]; int entry = xkind[at] != 0; s32 d = depth_of[at];
    for (int k = 0; k < 128; k++) give(esp + 4 * k, 4, pick());
    if (d != NONE && d >= 0 && d < 0x4000) give(esp + d, 4, RETX);
    if (d != NONE && frame_of[at] != NONE) R.r[EBP] = esp + d - frame_of[at];
    else if (rnd() & 3) R.r[EBP] = esp + (rnd() & 3 ? 0x100 : 0) + 4 * (rnd() % 40);     /* most often high enough for its variables */
    if (nmut && rnd() % 3) for (u32 k = 0; k < nmut; k++) if (!(rnd() & 3)) {
        u32 a = mut[k][0]; if (a + 4 > MEMSIZE - 8 || is_code(a) || d != NONE && a >= esp + d - 3 && a < esp + d + 4) continue;
        give(a, mut[k][1], pick());
    }
    u32 f = rnd(); R.cf = f & 1; R.of = f >> 1 & 1; R.zf = f >> 2 & 1; R.sf = f >> 3 & 1; R.pf = f >> 4 & 1; R.af = 0; R.df = 0; R.intf = 0;
    R.ip = at; R.stop = 0;
    TS(A7, 0x1300000 - 4); w32(0x1300000 - 4, BACK); TS(A5, TOP);
    sync(host_of[at], needs[at], entry);
    int n = 0, spent = 0;
    for (; n < 40 && spent < 60000; n++) {
        nseg = 0; segs = n; bad = 0; back = 0; outside = 0; rlog_on = 1;
        int can = ref_step(); rlog_on = 0;
        if (!can) return n > 0;
        skip = T(PC); int empty = is_code(R.ip) && host_of[R.ip] == skip;       /* a block without any code on the 68030 */
        int r = t_run(400000); spent += nseg;
        u32 to = r < 0 ? 0 : outside ? T(PC) == BACK ? RETX : T(PC) : taddr[T(PC) >> 1];
        if (r < 0) for (int more = 0; more < 4; more++) if (R.ip == RETX || !is_code(R.ip) || xkind[R.ip] || !ref_step()) { if (R.ip != RETX && is_code(R.ip) && !xkind[R.ip]) return n > 0; break; }      /* nor can the PC */
        const char *w = r < 0 ? lerr : r == 0 ? "the 68030 does not come to a label" : "";
        if (r > 0) for (int more = 0;; more++) {                               /* it may have passed some labels: empty blocks, a walk through a table */
            int e = is_code(R.ip) && xkind[R.ip] || !is_code(R.ip);
            if (R.ip == to) {
                u32 other; w = agree(e, is_code(to) ? needs[to] : 0, &other);
                if (!w || other && !(other & ~stale) && !e) { stale = other; w = 0; break; }
                if (other && !e && !(other & ~(dead_of[to] | stale))) {
                    if (lets >> n & 1) {
                        u32 k = 0; while (k < nwalks && !(walks[k][0] == seg[0] && walks[k][1] == to && walks[k][2] == other)) k++;
                        if (k == nwalks && nwalks < 1024) { walks[k][0] = seg[0]; walks[k][1] = to; walks[nwalks++][2] = other; }
                        stale = other; w = 0; break;
                    }
                    asks = n;
                }
            }
            if (more > 400 || R.ip == RETX || !is_code(R.ip) || !ref_step()) {
                if (empty && !more) return n > 0; if (R.ip != to && !*w) w = "another way"; break; }
        }
        if (w) {
            if (below) return n > 0;            /* what it has read there is no difference */
            if (asks == n) return -2;
            if (nbdiff < 64) { bdiff_at[nbdiff] = at; snprintf(bdiff[nbdiff++], 512, "%x, block %d: from %x to %x, the 68030 (pc %x) to %x: %s", at - SHIFT, n, seg[0] - SHIFT, R.ip - SHIFT, T(PC), to - SHIFT, w); }
            return -1;
        }
        for (u32 k = 0; k < nseg; k++) proved[seg[k]] = 1;
        segments++; remember();
        if (to == RETX) return 1;
        int e = !is_code(to) || xkind[to];
        if (e) {                                /* a function: it comes back at once, with anything in the registers */
            u32 ra = *(u32 *)(mem + R.r[ESP]);
            if (!is_code(ra) || !after_call[ra] || ra <= left_by || ra > left_by + 8) return 1;        /* jumped to, not called */
            if (is_code(to) && pops_of[to] && (left_by - drv[0][0] < drv[0][1] - drv[0][0] || left_by - drv[1][0] < drv[1][1] - drv[1][0])) return 1;       /* the drivers call none that takes its arguments away */
            u32 h = r32(T(A7)); if (h < plo || h >= phi) { if (nbdiff < 64) { bdiff_at[nbdiff] = at; snprintf(bdiff[nbdiff++], 512, "%x: called from %x, and the 68030 jumps", at - SHIFT, left_by - SHIFT); } return -1; }
            TS(A7, T(A7) + 4);
            R.r[ESP] += 4 + (is_code(to) ? pops_of[to] : 0); R.ip = ra;
            stale = 0; R.r[EAX] = pick();
            for (int k = 1; k < 6; k++) if (!(rnd() & 3)) R.r[GPR[k][1]] = pick();
            f = rnd(); R.cf = f & 1; R.of = f >> 1 & 1; R.zf = f >> 2 & 1; R.sf = f >> 3 & 1;
            sync(h, 15, 0);
        } else sync(host_of[to], needs[to], 0);
    }
    return 1;
}
/* every address of `at`: up to `most` runs, until `enough` of them have said something */
u32 blocks(const u32 *at, u32 n, u32 most, u32 enough, u64 seed) {
    u32 differ = 0;
    next_event = ~0ull; dirty_on = 1; brkmask = 0; sp_stop = 0; pointer = mapped;
    for (u32 k = 0; k < n; k++) {
        int bads = 0;
        for (u32 j = 0; j < most && good[at[k]] < enough; j++) {
            int r; lets = 0;
            u32 again = nrlog; static u32 kept[512][2]; memcpy(kept, rlog, sizeof kept);
            for (;;) {                          /* the same run once more, if it may go on */
                rs = (seed << 40 ^ (u64)at[k] << 8 ^ j) * 0x9E3779B97F4A7C15ull | 1; rnd(); rnd();
                r = trial(at[k]);
                if (r != -2) break;
                lets |= 1ull << asks; nrlog = again; memcpy(rlog, kept, sizeof kept);
            }
            tried[at[k]]++;
            if (r > 0) good[at[k]]++; else if (!r) discards++; else if (++bads == 2) break;
        }
        differ += bads > 0;
    }
    remember(); undo();
    return differ;
}
void blocks_begin(void) {                       /* the state now is what every run begins with */
    for (u32 i = 0; i < MEMSIZE; i++) host[TOP - 1 - i] = mem[i];
    r0 = R; r0.s[GS] = 0x20;                    /* as main() finds it, and as the translation says */
    memcpy(pm, mem, sizeof pm); memcpy(ph, host, HOST); dirty_clear(); ntdirty = 0; tgen++; nund = 0;
}
