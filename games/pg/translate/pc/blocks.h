/* Every block of the program and of its translation from the same state, chosen at random.
 *
 * At each label the translation owes the PC the registers and flags that are still read, the stack pointer and all of
 * the memory (emit.py).  So a run may begin at any of them, with any registers and any memory, and the two have to agree
 * again at the next one.  What need not agree is made different on purpose: dead registers, scratch registers, X.  A call
 * comes back at once, with anything in the registers that the function may change, and rubbish where its own things were.
 * A run that the PC cannot make (it reads outside of the memory, divides by 0) says nothing and is thrown away.
 * Before a run the PC goes there alone, up to three times, to learn what is read: that gets other values, or the run would
 * always go the same way.
 * Part of lock.c with -DBLOCKS; translate/blocks.py.  Shape after games/tie/translate/pc/blocks.h.
 * Target artefact: no DOS counterpart. */
u8 pm[MEMSIZE + 16], ph[HOST];                          /* the memory that every run begins with, and the 68030's */
s32 depth_of[VMAX], frame_of[VMAX], delta_of[VMAX];  /* of a label (its address: host_of): how far esp and ebp are under the return address; a6 = TOP - esp - delta */
u8 startable[VMAX], needf[VMAX], down[VMAX], proved[VMAX], quiet[VMAX]; /* quiet: it keeps registers, at places of its own */
u8 nsave[VMAX], savereg[VMAX][8], nkept[VMAX], keptreg[VMAX][8], through[VMAX];         /* of the function that a label is in; through: registers that must stay though nobody reads them, one bit each */
u32 cmust[VMAX], cclob[VMAX], cneed[VMAX], cpops[VMAX]; /* of a call or INT: what it certainly and what it perhaps changes, what is needed after it */
u8 iscode[VMAX];                                        /* a byte of an instruction */
u8 pointed[VMAX], tabled[VMAX]; u32 pushed[VMAX];       /* of a PUSHF: the flags that somebody gets back and reads, as the PC has them */
#define PAIRS (1 << 14)
u64 pair[PAIRS];                                        /* where a jump through a table may lead */
u32 tried[VMAX], good[VMAX], sp0; u64 segments, discards;
char bdiff[64][512]; u32 nbdiff;
u32 rlog[4096][3], nrlog; int rlog_on, refbad;           /* what the reference has read */
#define RETX 0xFF0u                                     /* the caller; the 68030's */
#define BACK 0x8000u
#define STACK7 0xE000u
extern int manual_time, irq_hold;
extern u32 dirty_seen[], dirty_gen;

static u32 ra, lowest;                                  /* where the return address is; the registers put away begin here */
void rlog_add(u32 a, int n, int w) {
    u32 sp = R.r[SP];
    if (a + n > memtop_l || a + n < a || a + n > 0xA0000 && a < 0xB0000) { refbad = 1; return; }
    if (a + n > CODE && a < CODE + NCODE && w) { refbad = 1; return; }
    if (code_v(a) || code_v(a + n - 1))                 /* there the 68030 has its jumps; the drivers also have data there */
        for (int k = 0; k < n; k++) if (w ? iscode[code_v(a + k)] : pm[a + k] != ph[TOP - 1 - a - k]) { refbad = 1; return; }
    if (a < sp && a + n > sp - 0x4000) { refbad = 1; return; }
    if (a + n > lowest && a < ra + 4 && !quiet[R.at]) { refbad = 1; return; }
    if (!w && nrlog < 4096) { rlog[nrlog][0] = a; rlog[nrlog][1] = n; rlog[nrlog++][2] = R.at; }
}

static u64 rs;
static u32 rnd(void) { rs ^= rs << 13; rs ^= rs >> 7; rs ^= rs << 17; return (u32)(rs >> 16); }
static u32 near;                                        /* where the run began: the numbers that the code there compares with */
u32 num[1 << 21], num_at[VMAX], here_at[VMAX]; u8 num_n[VMAX], here_n[VMAX];   /* here: of an instruction and the few behind it */
extern u32 passed[], jto[], went[2][VMAX];
static u32 pick1(void) {
    u32 v = rnd();
    if (num_n[code_v(near)] && !(rnd() & 3)) {          /* a number that the code from here on has in it, or its neighbour */
        u32 w = num[num_at[code_v(near)] + v % num_n[code_v(near)]]; v = rnd();
        return w + (v & 3 ? 0 : v & 4 ? 1 : -1) + (v >> 3 & 7 ? 0 : v & 0xFFFF0000);
    }
    if (!(rnd() & 7)) {
        u8 *p = pm + near + v % 100; v = rnd(); u32 w = (v & 3) == 0 ? *(u32 *)p : (v & 3) == 1 ? *(u16 *)p : (v & 3) == 2 ? *p : (u32)(s8)*p;
        return w + (v >> 2 & 3 ? 0 : v >> 4 & 1 ? 1 : -1) + (v >> 5 & 7 ? 0 : v & 0xFFFF0000);
    }
    switch (rnd() & 15) {
    case 0: case 1: return v & 3;
    case 2: return v & 31;
    case 3: return v & 255;
    case 4: return v % 700;
    case 5: return v & 0xFFFF;
    case 6: return v;
    case 7: return -(v & 255);
    case 8: case 9: return DATA + v % 0x90000;
    case 10: return (DATA + v % 0x90000) & ~3u;
    case 11: case 12: return 0x270000 + (v & 0x1FFFFF);
    case 13: return 0x80000000u >> (v & 31) | (v >> 8 & 1);
    default: return *(u32 *)(pm + DATA + (v % 0x90000 & ~3u));
    }
}
static u32 was[16], nwas;
static u32 pick(void) {                                 /* now and then a number that there was already, or its neighbour: many blocks compare two */
    u32 v = rnd();
    if (!(v & 7)) { u32 w = was[v >> 3 & 15]; return v >> 7 & 3 ? w : v >> 9 & 1 ? w + 1 : w - 1; }
    return was[nwas++ & 15] = pick1();
}
static u32 und[1 << 20], nund;
static void undo(void) {
    for (u32 k = 0; k < nund; k++) { u32 i = und[k]; if (i >= MEMSIZE) continue; mem[i] = pm[i]; host[TOP - 1 - i] = ph[TOP - 1 - i]; }
    nund = 0;
}
static void remember(void) {
    for (u32 k = 0; k < ndirty && nund < 1 << 20; k++) und[nund++] = dirty[k];
    for (u32 k = 0; k < ntdirty && nund < 1 << 20; k++) und[nund++] = tdirty[k];
    dirty_clear(); ntdirty = 0; tgen++;
}
static void give1(u32 a, u8 v, int which) {             /* which: 1 the PC, 2 the 68030, 3 both */
    if (which & 1) mem[a] = v;
    if (which & 2) host[TOP - 1 - a] = v;
    if (nund < 1 << 20) und[nund++] = a;
}
static void give(u32 a, int n, u32 v, int which) { for (int k = 0; k < n; k++) give1(a + k, v >> 8 * k, which); }
static u32 flags_at(void) { return R.cf | R.of << 1 | R.zf << 2 | R.sf << 3; }        /* as the 68030 has them: C V Z N */
static u32 bytes_of(u32 m) { return (m & 1 ? 0xFF : 0) | (m & 2 ? 0xFF00 : 0) | (m & 4 ? 0xFFFF0000u : 0); }
/* ebp as it was handed over last, on both sides.  At a call, a return and a jump to another function it is right, or neither side has touched it,
 * whether the original reads it later or not: came_back() takes that for granted, and a function's end in the translation takes the stack from it. */
static u32 bp_had, bp_got;
/* the 68030's registers: what is needed as on the PC, the rest anything; those of `stay` keep what they have, at the start the PC's */
static void hand(u32 need, u32 fl, u32 stay, int start) {
    for (int k = 0; k < 8; k++) {
        if (k == SP) continue;
        if (stay >> k & 1 && !start) continue;
        u32 m = stay >> k & 1 ? ~0u : bytes_of(need >> 3 * k & 7);
        tset(k, R.r[k] & m | rnd() & ~m);
    }
    TS(SR, T(SR) & 0xFF00 | flags_at() & fl | rnd() & ~fl & 15 | (rnd() & 1) << 4);
    bp_had = R.r[BP]; bp_got = treg(BP);
}
static void scratch(void) { TS(D6, pick()); TS(D7, pick()); TS(A0, rnd()); TS(A1, rnd()); TS(A2, rnd()); }

static u32 seg[1 << 14], nseg, left_by, a3;
/* the reference to its next stop; 0: it cannot */
static int inside;                                      /* how many calls deep it is in functions that no run stops in (build.py, PASSED) */
static int by_pointer;                                  /* the last instruction was a call or a jump through a pointer */
static int ref_step(void) {
    do {
        u32 l = R.ip, v = code_v(l); u8 *p = mem + l;
        if (!v || !own[v] || nseg >= 16000) return 0;
        if (*p == 0xCF) {                               /* IRET: who calls it here puts the rest back */
            seg[nseg++] = left_by = v; R.ip = *(u32 *)(mem + R.r[SP]); R.r[SP] += 4; by_pointer = 0;
            return R.ip == RETX;
        }
        while (*p == 0x66 || (*p & 0xE7) == 0x26) p++;                                    /* and the segments */
        int rep = *p == 0xF2 || *p == 0xF3;
        if (rep) {
            u8 q = p[1] == 0x66 ? p[2] : p[1];
            if (R.r[CX] > 3000 && (q & 0xFE) != 0xAE) return 0;
            if (!R.r[CX] && ((q & 0xF6) == 0xA6)) return 0;                             /* the flags stay as they were */
        }
        seg[nseg++] = left_by = v;
        u16 s[6]; u32 base[6]; memcpy(s, R.s, sizeof s); memcpy(base, R.base, sizeof base); u8 df = R.df;
        u32 cx = R.r[CX];
        refbad = 0; rlog_on = 1; pc_run(1); rlog_on = 0;
        if (rep && cx - R.r[CX] > 20000) return 0;                                      /* a search through half of the memory */
        memcpy(R.s, s, sizeof s); memcpy(R.base, base, sizeof base);                    /* flat: a selector from the random memory is none */
        if (R.stop == STOP_ERROR || R.stop == STOP_EXIT) { R.stop = 0; return 0; }
        if (refbad) return 0;
        if (*p == 0x9C) *(u32 *)(mem + R.r[SP]) &= 0x200 | pushed[v];                  /* the others do not count */
        if (*p == 0x9D) R.df = df;
        if (*p == 0xFF && (p[1] >> 3 & 7) == 4) {                                       /* a jump through a table: past its end anything is there */
            u64 key = (u64)v << 32 | code_v(R.ip); u32 h = (u32)(key * 0x9E3779B97F4A7C15ull >> 50);
            while (pair[h] && pair[h] != key) h = h + 1 & PAIRS - 1;
            if (!pair[h] && (tabled[v] || !pointed[code_v(R.ip)])) return 0;
        }
        if (*p == 0xE8 && !xkind[pc_at()]) inside++;
        if ((*p == 0xC3 || *p == 0xC2) && R.ip != RETX && !inside--) return 0;                /* from a stack that nobody has called with */
        if (*p == 0xFF && (p[1] >> 3 & 7) == 2 && !pointed[code_v(R.ip)]) return 0;
        by_pointer = *p == 0xFF && ((p[1] >> 3 & 7) == 2 || (p[1] >> 3 & 7) == 4 && !tabled[v]);
    } while (R.ip != RETX && !xkind[pc_at()]);
    return 1;
}
static char why[256];
static u32 put_away[8][2], nput;                        /* where the translation's prologue has the callers' registers, and what they are */
static const char *agree(u32 at) {
    u32 esp = R.r[SP]; int k = R.ip == RETX ? 0 : xkind[at], called = k == 1 && cpops[left_by] != ~0u;
    u32 want = TOP - esp - (k == 1 ? 4 : k == 3 ? delta_of[at] : 0), need, fl = 0;
    if (k != 4 && T(A7) != STACK7 + (k ? called ? -4 : 0 : 4)) { snprintf(why, sizeof why, "a7 is %x", T(A7)); return why; }
    need = !k ? xneed[left_by] : xneed[at];             /* of a ret: what its callers look at */
    if (k != 4 && T(A6) != want && (k != 3 || need & 7 << 3 * SP)) { snprintf(why, sizeof why, "a6 is %x, not %x", T(A6), want); return why; }
    /* what is written by hand (4) keeps neither the original's locals nor its arguments, which nobody reads any more */
    for (int s = 0; s < 2; s++) for (u32 j = 0; j < (s ? ntdirty : ndirty); j++) {
        u32 i = s ? tdirty[j] : dirty[j]; int only = s && dirty_seen[i] != dirty_gen;           /* a write that the PC has not made is wrong whatever it writes */
        if (mem[i] == host[TOP - 1 - i] && !only || i < esp && i >= esp - 0x4000 || i >= lowest && i < ra + 4 || k == 4 && i >= esp && i < ra + 64 || k == 1 && i - esp < 4) continue;
        if (mem[code_l(dirty_at[i])] == 0x60) continue;    /* PUSHA: only POPA reads it, and each side has its own order */
        if (only) { snprintf(why, sizeof why, "byte %x (esp%+d) is written at pc %x, not by the PC", i, (s32)(i - esp), tdirty_at[i]); return why; }
        snprintf(why, sizeof why, "byte %x (esp%+d) is %x, not %x (%s %x)", i, (s32)(i - esp), host[TOP - 1 - i], mem[i], s ? "written at pc" : "written at", s ? tdirty_at[i] : dirty_at[i]); return why;
    }
    if (k) { if (k == 2) need |= cneed[at]; else if (called) need |= cneed[left_by]; else fl = needf[at]; if (k == 1) fl = by_pointer ? 0 : needf[at]; }
    if (k == 4) need &= ~(63u << 3);                    /* ecx, edx */
    if (!host[phi + 3] != !R.intf) { snprintf(why, sizeof why, "interrupts are %s", R.intf ? "off, not on" : "on, not off"); return why; }
    if (k == 2 || k == 3 || called) for (u32 j = 0; j < nput; j++) if (put_away[j][0] >= esp && r32(TOP - put_away[j][0] - 4) != put_away[j][1]) {
        snprintf(why, sizeof why, "the saved register at esp%+d is %x, not %x", (s32)(put_away[j][0] - esp), r32(TOP - put_away[j][0] - 4), put_away[j][1]); return why; }
    if (k == 2) {                                       /* IN and OUT: which port */
        const u8 *p = mem + R.ip; if (*p == 0x66) p++;
        if ((*p & 0xF4) == 0xE4) { u32 port = *p & 8 ? R.r[DX] & 0xFFFF : p[1]; if ((T(D7) & (*p & 8 ? 0xFFFF : 0xFF)) != port) { snprintf(why, sizeof why, "port %x, not %x", T(D7) & 0xFFFF, port); return why; } }
    }
    if ((T(SR) ^ flags_at()) & fl) { snprintf(why, sizeof why, "the flags CVZN are %x, not %x, of %x", T(SR) & 15, flags_at(), fl); return why; }
    if (regs_same(need & 0xFFFFFF, at, "at") < 0) { snprintf(why, sizeof why, "%s", lerr); return why; }
    if (k != 3 && k != 4 && treg(BP) != R.r[BP] && !(treg(BP) == bp_got && R.r[BP] == bp_had)) { snprintf(why, sizeof why, "ebp is %x %s, not %x", treg(BP), called || k == 2 ? "at a call" : "when it returns", R.r[BP]); return why; }
    return 0;
}
/* What the nth call or INT of a run leaves in register k, if anything: the same whether the PC goes alone or not. */
static u64 of_run; static u32 seen[16];
static int result(u32 v, int n, int k, u32 *x) {
    u32 m = cmust[v] >> 3 * k & 7, c = cclob[v] >> 3 * k & 7;
    if (k == SP || !(m | c)) return 0;
    u64 keep = rs; rs = (of_run ^ (u64)(8 * n + k + 1) << 40) * 0x9E3779B97F4A7C15ull | 1; rnd(); rnd();
    int yes = m || rnd() & 1; u32 y = rnd();
    *x = y & 7 ? pick1() : seen[y >> 3 & 15];
    rs = keep; return yes;
}
/* what it leaves, on both sides */
static void came_back(u32 v, u32 stay, int n) {
    u32 x;
    for (int k = 0; k < 8; k++) if (result(v, n, k, &x)) R.r[k] = x, tset(k, x);
    for (u32 k = 1; k < 32; k++) give(R.r[SP] - 4 * k, 4, pick(), 3);        /* it had its own things below the stack pointer, */
    if (mem[R.ip] == 0x83 && mem[R.ip + 1] == 0xC4) for (int k = 0; k < mem[R.ip + 2]; k += 4) give(R.r[SP] + k, 4, pick(), 3);        /* and its arguments */
    tset(BP, R.r[BP]);                                  /* that one every function gives back */
    hand(cneed[v] | cmust[v] | 7 << 3 * BP, 0, stay, 0);
    u32 f = rnd(); R.cf = f & 1; R.of = f >> 1 & 1; R.zf = f >> 2 & 1; R.sf = f >> 3 & 1;
    TS(SR, T(SR) & 0xFF00 | flags_at() | R.cf << 4);
}
/* registers, flags, stack and some of the memory for a run from `at`, on both sides; from the same `rs` the same registers */
static u32 mut[4096][3], nmut;                          /* what is read on the way: it gets other values */
static u32 wmut[4096], nwmut;                           /* what is written: rubbish, or a write of what is there already is not missed */
static int may_change(u32 a) { return a + 4 <= memtop_l && !(a + 4 > CODE && a < CODE + NCODE) && !iscode[code_v(a)] && !iscode[code_v(a + 1)] && !iscode[code_v(a + 2)] && !iscode[code_v(a + 3)] && !(a + 4 > 0xA0000 && a < 0xB0000); }
/* rt/panes.s asks whether a picture is the map's before the original has looked at its size, which may be none.  With a picture at a random
 * address it then reads beyond the memory, where the original only would in the next block, and there the run would be thrown away: so here, too. */
u32 early_from, early_to, early;
u32 reads_at;                                           /* rt/ground.s: file_reads.  Other values in a shape have come from a file */
static void prepare(u32 at) {
    w32(reads_at, r32(reads_at) + 1);
    remember(); undo(); inside = 0; near = code_l(at); nwas = 0; memset(was, 0, sizeof was);
    s32 d = depth_of[at]; int entry = xkind[at] == 1;
    ra = sp0 - 4 * (rnd() % 64); lowest = ra - 4 * nsave[at];
    u32 esp = R.r[SP] = ra - d;
    for (int k = 0; k < 8; k++) if (k != SP) R.r[k] = pick();
    if (frame_of[at] >= 0) R.r[BP] = ra - frame_of[at];
    else if (rnd() & 1) R.r[BP] = esp + 4 * (rnd() % 60);
    u32 f = rnd(); R.cf = f & 1; R.of = f >> 1 & 1; R.zf = f >> 2 & 1; R.sf = f >> 3 & 1; R.pf = f >> 4 & 1; R.af = 0; R.intf = f >> 5 & 1;
    R.df = down[at] ? f >> 6 & 1 : 0; R.ip = code_l(at); R.stop = 0;
    for (int k = -64; k < 64; k++) give(esp + 4 * k, 4, pick(), 3);         /* below it, too: a value that is not pushed has to show */
    for (int k = -32; k < 32; k++) if (ra + 4 * k >= esp) give(ra + 4 * k, 4, pick(), 3);
    u64 keep = rs; rs = (rs ^ 0x5DEECE66Dull << 20) | 1; rnd(); rnd();      /* numbers of its own: the others stay the same from round to round */
    for (u32 k = 0; k < nwmut; k++) if (may_change(wmut[k])) give1(wmut[k], rnd(), 3);
    rs = keep;
    u32 rare = rnd() & 1 ? 1 : 3;
    for (u32 k = 0; k < nmut; k++) if (!(rnd() & rare)) {
        u32 a = mut[k][0]; if (!may_change(a)) continue;
        u32 near_by = k > 6 ? k - 1 - rnd() % 6 : k ? rnd() % k : 0;           /* now and then what was read just before: the two may be compared */
        give(a, mut[k][1], k && !(rnd() & 3) && mut[near_by][0] + 4 <= memtop_l ? *(u32 *)(mem + mut[near_by][0]) : pick(), 3);
        u32 w = mut[k][2], v = rnd();                   /* or what the instruction that reads it compares with */
        if (w < VMAX && here_n[w] && !(v & 3)) give(a, mut[k][1], num[here_at[w] + (v >> 8) % here_n[w]] + (v & 0x30 ? 0 : v & 0x40 ? 1 : -1), 3);
    }
    give(ra, 4, RETX, 1); give(ra, 4, rnd(), 2);        /* the 68030 has nothing there */
    nput = 0;
    u32 v[8]; memcpy(v, R.r, sizeof v);
    if (!entry) for (int j = 0; j < nsave[at]; j++) {   /* the registers put away: each side has them where it looks for them */
        int r = savereg[at][j]; v[r] = pick(); if (through[at] >> r & 1 && !(r == BP && frame_of[at] >= 0)) v[r] = R.r[r];
        give(ra - 4 * j - 4, 4, rnd(), 2); give(ra - 4 * j - 4, 4, v[r], 1);
    }
    for (int j = 0; j < nkept[at]; j++) {
        int r = keptreg[at][j]; u32 x = r == BP ? TOP - v[r] : v[r];
        if (!entry) give(ra - 4 * j - 4, 4, x, 2);
        put_away[nput][0] = ra - 4 * j - 4; put_away[nput++][1] = x;
    }
    memcpy(seen, was, sizeof seen);
}
static int trial(u32 at) {                              /* 1 one block or more agreed, 0 nothing said, -1 a difference */
    int entry = xkind[at] == 1; u32 stay = through[at]; u64 same = rs;
    nmut = nwmut = 0; prepare(at); of_run = same;
    /* The PC goes there alone first and shows what it reads; then with other values there, which may take it to where it
     * reads more. */
    for (u32 round = rnd() & 7 ? 1 + rnd() % 3 : 0; round; round--) {
        nrlog = 0;
        for (int n = 0, calls = 0; n < 16; n++) {
            nseg = 0; if (!ref_step() || R.ip == RETX) break;
            u32 v = pc_at(), k = xkind[v];
            if (k == 1) { if (cpops[left_by] == ~0u) break; R.ip = *(u32 *)(mem + R.r[SP]); R.r[SP] += 4 + cpops[left_by]; v = left_by; }
            else if (k == 2) R.ip += xlen[v], R.r[SP] += cpops[v];
            else if (k == 3) continue;
            else break;
            u32 x; for (int r = 0; r < 8; r++) if (result(v, calls, r, &x)) R.r[r] = x;
            calls++; if (xkind[pc_at()] && xkind[pc_at()] != 3) break;
        }
        nmut = nrlog; memcpy(mut, rlog, nmut * sizeof *mut);
        nwmut = ndirty < 4096 ? ndirty : 4096; memcpy(wmut, dirty, nwmut * sizeof *wmut);
        rs = same; prepare(at);
    }
    nrlog = 0; rlog_on = 0;
    host[phi + 2] = R.df ? 0xFF : 0; host[phi] = R.s[ES] >> 8; host[phi + 1] = (u8)R.s[ES]; host[phi + 3] = R.intf ? 0xFF : 0;
    m68k_set_reg(M68K_REG_SR, 0x2300);
    TS(A7, STACK7); w32(STACK7, BACK); TS(A5, TOP); TS(A3, a3); scratch(); back = BACK;
    hand(xneed[at], needf[at], stay, 1);
    TS(A6, TOP - R.r[SP] - (entry ? 4 : delta_of[at])); TS(PC, host_of[at]);
    int spent = 0, just = 0, calls = 0;                 /* just: it has come back from a call this moment */
    for (int n = 0; n < 40 && spent < 30000; n++) {
        nseg = 0; bad = 0; left_by = 0; by_pointer = 0;
        u32 from = pc_at(), pc = T(PC);
        if (!(just && xkind[from]) && !ref_step()) return n > 0;                /* a label may stand right behind the call */
        u32 to = pc_at(); int k = R.ip == RETX ? 0 : xkind[to];
        const char *w = 0;
        spent += nseg;
        if (!(host_of[to] == pc && (just && k > 1 || k == 3 && to > from))) {            /* or there is no code between the two on the 68030 */
            skip = pc;
            int r = t_run(400000);
            if (r < 0 && bad == 1 && T(PC) - early_from < early_to - early_from) { early++; return n > 0; }
            if (r < 0) w = lerr; else if (!r) w = "the 68030 does not come to a label";
            else if (T(PC) != (k ? host_of[to] : BACK)) { snprintf(why, sizeof why, "another way: %x", T(PC) == BACK ? RETX : taddr[T(PC) >> 1]); w = why; }
        }
        if (!w) w = agree(to);
        if (w) {
            if (nbdiff < 64) snprintf(bdiff[nbdiff++], 512, "%x, piece %d: from %x (last %x) to %x, the 68030 at %x: %s", at, n, seg[0], left_by, k ? to : 0, T(PC), w);
            return -1;
        }
        for (u32 j = 0; j < nseg; j++) proved[seg[j]] = 1;
        for (u32 j = 0; j < nseg; j++) if (jto[seg[j]]) went[(j + 1 < nseg ? seg[j + 1] : code_v(R.ip)) == jto[seg[j]]][seg[j]]++;
        passed[from]++; segments++; remember(); just = k == 1 || k == 2;
        if (!k) return 1;
        stay = through[at];                             /* still the same function */
        if (k == 1) {
            if (cpops[left_by] == ~0u) return 1;        /* jumped to, not called */
            TS(PC, r32(STACK7 - 4)); TS(A7, STACK7);
            R.ip = *(u32 *)(mem + R.r[SP]); R.r[SP] += 4 + cpops[left_by];
            TS(A6, TOP - R.r[SP]); scratch();
            came_back(left_by, stay, calls++);
        } else if (k == 2) {
            R.ip += xlen[to]; R.r[SP] += cpops[to]; TS(A6, TOP - R.r[SP]); TS(PC, T(PC) + 6); scratch();
            host[phi] = R.s[ES] >> 8; host[phi + 1] = (u8)R.s[ES];
            came_back(to, stay, calls++);
        } else {
            if (k == 4) tset(CX, R.r[CX]), tset(DX, R.r[DX]);
            if (startable[to]) { hand(xneed[to], needf[to], stay, 0); scratch(); }                 /* else it goes on with an address of the block before */
        }
    }
    return 1;
}
/* Every label of `at`: up to `most` runs, until `enough` of them have said something, and until the labels that can only
 * be reached from it (its kids) have been passed often enough, too. */
u32 passed[VMAX], kids[VMAX], kid_at[VMAX]; u8 kid_n[VMAX];
/* The same for the conditional jumps up to the next labels: each has to be taken and not to be taken, as the translation
 * may have something to do on one of the two ways only. */
u32 jto[VMAX], went[2][VMAX], ways[VMAX], way_at[VMAX]; u8 way_n[VMAX];
static int all_passed(u32 at, u32 enough) {
    for (u32 k = 0; k < kid_n[at]; k++) if (passed[kids[kid_at[at] + k]] < enough / 4) return 0;
    for (u32 k = 0; k < way_n[at]; k++) for (int t = 0; t < 2; t++) if (went[t][ways[way_at[at] + k]] < enough / 20) return 0;
    return 1;
}
u32 blocks(const u32 *at, u32 n, u32 most, u32 enough, u64 seed) {
    u32 differ = 0;
    for (u32 k = 0; k < n; k++) {
        int bads = 0; u32 seen = good[at[k]];
        for (u32 j = 0; j < most && (good[at[k]] - seen < enough || !all_passed(at[k], enough)); j++) {
            rs = (seed << 40 ^ (u64)at[k] << 16 ^ j) * 0x9E3779B97F4A7C15ull | 1; rnd(); rnd();
            int r = trial(at[k]);
            tried[at[k]]++;
            if (r > 0) good[at[k]]++; else if (!r) discards++; else if (++bads == 2) break;
        }
        differ += bads > 0;
    }
    remember(); undo();
    return differ;
}
void blocks_begin(u32 a) {                              /* the state now is what every run begins with; the translation is in `host` */
    memcpy(pm, mem, MEMSIZE); memcpy(ph, host, HOST); dirty_clear(); ntdirty = 0; tgen++; nund = 0;
    a3 = a; m68k_init(); m68k_set_cpu_type(M68K_CPU_TYPE_68030); w32(0, 0xF000); w32(4, plo + 8); m68k_pulse_reset();
    next_event = ~0ull; manual_time = 1; irq_hold = 1; dirty_on = 1; brkmask = 0; tick_every = 0;
}
