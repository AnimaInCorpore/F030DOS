/* What UW2.EXE meets around the processor: DOS, BIOS, VGA, EMS, timer, keyboard, mouse.
 * Time is counted in instructions, so a run repeats exactly.
 * Target artefact: no DOS counterpart. */
#include "pc.h"
#include <string.h>
#include <stdlib.h>
#include <ctype.h>
#include <dirent.h>
#include <sys/stat.h>
#include <direct.h>

#define R16(n) (*(u16 *)&R.r[n])
#define R8L(n) (*(u8 *)&R.r[n])
#define R8H(n) (((u8 *)&R.r[n])[1])

double ips = 25e6;
u64 next_event = 0;
u8 vga[4][0x10000], dac[768], crtc[32], seq[8], gfx[16], attr[32];
u8 latch[4]; u32 vga_odd;            /* where the program used more of the VGA than rt/video.s does */
static u8 crtc_i, seq_i, gfx_i, attr_i, attr_ff, dac_r, dac_w, dac_c, dac_rc, vmode = 3, misc;
int logging;                        /* print DOS calls */

/* ---- time ---------------------------------------------------------------------- */
static double t_next; static u32 divisor = 65536;
static u16 pit_latch; static u8 pit_ff;
static int pending, inservice;
u32 tick_count;                     /* IRQ0s raised */
int manual_time;                    /* 1: IRQ0 only when the script asks */

static double seconds(void) { return R.count / ips; }
int irq_hold;                       /* 1: interrupts wait */
int irq_pending(void) {
    if (!pending || irq_hold) return -1;
    for (int k = 0; k < 8; k++) {
        if (inservice >> k & 1) return -1;
        if (pending >> k & 1) { pending &= ~(1 << k); inservice |= 1 << k; return 8 + k; }
    }
    return -1;
}
static double sb_done; static double sb_next(void);
/* keys and mouse moves wait for their time, in instructions */
typedef struct { u64 when; int kind, a, b, c; } Ev;
static Ev evq[65536]; static int evn, evi;
static u8 kbd_data, kbd_q[256]; static u8 kq_r, kq_w; static u8 kbd_full;
static int mx = 160, my = 100, mbut, mdx, mdy, mickx, micky;
int mouse_calls;
void pc_event(u64 when, int kind, int a, int b, int c) {
    if (evi == evn) evi = evn = 0;
    if (evn < 65536) evq[evn++] = (Ev){when, kind, a, b, c};
    next_event = 0;
}
static void kbd_feed(void) { if (!kbd_full && kq_r != kq_w) { kbd_data = kbd_q[kq_r++]; kbd_full = 1; pending |= 2; } }
void hw_poll(void) {
    double period = ips * divisor / 1193182.0;
    if (!manual_time) {
        while (R.count >= t_next) { pending |= 1; tick_count++; t_next += period; if (t_next < R.count) t_next = R.count + period; }
    }
    while (evi < evn && evq[evi].when <= R.count) {
        Ev *e = &evq[evi++];
        if (e->kind == 0) kbd_q[kq_w++] = e->a;
        else if (e->kind == 1) { mdx += e->a - mx; mdy += e->b - my; mx = e->a; my = e->b; mbut = e->c; }
        else if (e->kind == 2) { mdx += e->a; mdy += e->b; }
        else if (e->kind == 3) mbut = e->a;
    }
    kbd_feed();
    if (sb_next() && R.count >= sb_next()) { sb_done = 0; pending |= 0x80; }
    u64 n = manual_time ? R.count + 100000 : (u64)t_next + 1;
    if (evi < evn && evq[evi].when < n) n = evq[evi].when;
    if (kq_r != kq_w && n > R.count + 2000) n = R.count + 2000;
    if (sb_next() && sb_next() + 1 < n) n = (u64)sb_next() + 1;
    next_event = n;
}
void pc_tick(void) { pending |= 1; tick_count++; }

/* ---- VGA ----------------------------------------------------------------------- */
u8 vga_read(u32 a) {
    a &= 0xFFFF;
    if (seq[4] & 8) return vga[a & 3][a & 0xFFFC];
    for (int p = 0; p < 4; p++) latch[p] = vga[p][a];
    if (gfx[5] & 8) { u8 v = 0xFF; for (int p = 0; p < 4; p++) if (gfx[7] >> p & 1) v &= ~(latch[p] ^ ((gfx[2] >> p & 1) ? 0xFF : 0)); return v; }
    return latch[gfx[4] & 3];
}
void vga_write(u32 a, u8 v) {
    a &= 0xFFFF;
    if (seq[4] & 8) { if (seq[2] >> (a & 3) & 1) { vga[a & 3][a & 0xFFFC] = v; if (dirty_on) dirt_vga(a & 0xFFFC, a & 3); } return; }
    int wm = gfx[5] & 3;
    if (own[R.at] && (wm > 1 || (!wm && (gfx[1] & 15 || gfx[3] || ((gfx[8] + 1) & 0xFE))))) vga_odd = R.at;
    if (dirty_on) for (int p = 0; p < 4; p++) if (seq[2] >> p & 1) dirt_vga(a, p);
    if (wm == 0 && (gfx[3] & 7)) { int r = gfx[3] & 7; v = v >> r | v << (8 - r); }
    for (int p = 0; p < 4; p++) {
        if (!(seq[2] >> p & 1)) continue;
        u8 d;
        if (wm == 1) { vga[p][a] = latch[p]; continue; }
        if (wm == 0) d = (gfx[1] >> p & 1) ? ((gfx[0] >> p & 1) ? 0xFF : 0) : v;
        else if (wm == 2) d = (v >> p & 1) ? 0xFF : 0;
        else { d = (gfx[0] >> p & 1) ? 0xFF : 0; u8 m = gfx[8] & v; vga[p][a] = (d & m) | (latch[p] & ~m); continue; }
        switch (gfx[3] >> 3 & 3) { case 1: d &= latch[p]; break; case 2: d |= latch[p]; break; case 3: d ^= latch[p]; }
        vga[p][a] = (d & gfx[8]) | (latch[p] & ~gfx[8]);
    }
}
static void vga_mode(int m) {
    vmode = m & 0x7F;
    memset(seq, 0, sizeof seq); memset(gfx, 0, sizeof gfx); memset(crtc, 0, sizeof crtc);
    seq[2] = 15; seq[4] = vmode == 0x13 ? 0x0E : 6; gfx[8] = 0xFF; gfx[5] = 0x40; crtc[0x13] = 0x28; crtc[0x18] = 0xFF; crtc[7] = 0x1F; crtc[9] = 0x41;
    crtc[0x14] = 0x40; crtc[0x17] = 0xA3;
    for (int k = 0; k < 16; k++) attr[k] = k;
    if (!(m & 0x80)) memset(vga, 0, sizeof vga);
}
/* scan line and place in the retrace, 449 lines at 70.086 Hz */
static u8 status1(void) {
    double f = seconds() * 70.0863; f -= (u64)f;
    double line = f * 449, h = line - (int)line;
    attr_ff = 0;
    return ((line >= 412 && line < 414) ? 8 : 0) | ((line >= 400 || h > 0.8) ? 1 : 0);
}

/* ---- a Sound Blaster at 220h, IRQ 7, DMA channel 1 ---------------------------------- */
typedef struct { u32 ms, rate, addr, len, at; } Pcm;
Pcm sb_log[1 << 16]; u32 sb_n; u8 sb_pcm[1 << 24]; u32 sb_npcm;     /* the blocks it played, and their bytes */
static u8 sb_rst, sb_q[4], sb_nq, sb_cmd, sb_par[2], sb_np, sb_tc, dma_ff, dma_page; static u16 dma_addr, dma_cnt;
static double sb_left;       /* when the block ends; what a pause has left of it */
static double sb_next(void) { return sb_done; }
static void sb_start(u32 len) {
    u32 rate = 1000000 / (256 - sb_tc), a = dma_page << 16 | dma_addr;
    sb_done = R.count + ips * len / rate; sb_left = 0; next_event = 0;
    if (sb_n < 1 << 16) { sb_log[sb_n] = (Pcm){(u32)(R.count / ips * 1000), rate, a, len, sb_npcm}; sb_n++; }
    for (u32 k = 0; k < len && sb_npcm < sizeof sb_pcm; k++) sb_pcm[sb_npcm++] = mem[(a + k) & 0xFFFFF];
}
static void sb_put(u8 v) {
    static const u8 need[16] = {[0x1] = 2, [0x4] = 1, [0x8] = 2};
    if (sb_np) { sb_par[--sb_np] = v; if (sb_np) return; }
    else { sb_cmd = v; sb_np = v == 0x10 ? 1 : v == 0x48 ? 2 : need[v >> 4]; if (sb_np) return; }
    switch (sb_cmd) {
    case 0x40: sb_tc = sb_par[0]; break;
    case 0x14: sb_start((sb_par[1] | sb_par[0] << 8) + 1); break;
    case 0x80: { double n = (sb_par[1] | sb_par[0] << 8) + 1; sb_done = R.count + ips * n * (256 - sb_tc) / 1e6; next_event = 0; break; }
    case 0xD0: if (sb_done) { sb_left = sb_done - R.count; sb_done = 0; } break;
    case 0xD4: if (sb_left) { sb_done = R.count + sb_left; sb_left = 0; next_event = 0; } break;
    }
}

/* ---- ports --------------------------------------------------------------------- */
u32 opl_log[1 << 20][2]; u32 opl_n; static u8 opl_i;
static u8 opl_t; static double opl_start;
u8 port_in(u16 p) {
    switch (p) {
    case 0x20: case 0x21: case 0xA0: case 0xA1: return 0;
    case 0x40: { double per = ips * divisor / 1193182.0, left = (t_next - R.count) / per; if (left < 0) left = 0; if (left > 1) left = 1;
        u16 v = (u16)(left * (divisor - 1)); if (!pit_ff) pit_latch = v; pit_ff ^= 1; return pit_ff ? (u8)pit_latch : pit_latch >> 8; }
    case 0x60: { u8 v = kbd_data; kbd_full = 0; if (kq_r != kq_w) next_event = 0; return v; }
    case 0x61: return 0x20;
    case 0x64: return kbd_full ? 1 : 0;
    case 0x201: return 0xFF;            /* no joystick card */
    case 0x22A: return sb_nq ? sb_q[--sb_nq] : 0xFF;
    case 0x22C: return 0x7F;
    case 0x22E: return sb_nq ? 0xFF : 0x7F;
    case 0x3C0: return attr_i; case 0x3C1: return attr[attr_i & 31];
    case 0x3C2: return 0x10; case 0x3CC: return misc;
    case 0x3C4: return seq_i; case 0x3C5: return seq[seq_i & 7];
    case 0x3C7: return 0; case 0x3C8: return dac_w;
    case 0x3C9: { u8 v = dac[dac_r * 3 + dac_rc]; if (++dac_rc == 3) { dac_rc = 0; dac_r++; } return v; }
    case 0x3CE: return gfx_i; case 0x3CF: return gfx[gfx_i & 15];
    case 0x3D4: return crtc_i; case 0x3D5: return crtc[crtc_i & 31];
    case 0x3DA: return status1();
    case 0x388: { R.count += (u64)(ips * 1e-6); u8 v = 6;  /* the bus takes its time */ if (opl_t & 1 && !(opl_t & 0x40) && seconds() - opl_start > 80e-6) v |= 0xC0; if (opl_t & 2 && !(opl_t & 0x20) && seconds() - opl_start > 320e-6) v |= 0xA0; return v; }
    case 0x389: return 0;
    }
    return 0xFF;
}
/* palette and page writes, for a script that compares pictures */
u32 dac_writes, page_writes;
void port_out(u16 p, u8 v) {
    static u8 pit_w; static u16 pit_v;
    switch (p) {
    case 0x20: if (v == 0x20) inservice &= inservice - 1; else if ((v & 0xF8) == 0x60) inservice &= ~(1 << (v & 7)); next_event = 0; return;
    case 0x226: if (v) sb_rst = 1; else if (sb_rst) { sb_rst = 0; sb_nq = 1; sb_q[0] = 0xAA; sb_np = 0; sb_done = sb_left = 0; } return;
    case 0x22C: sb_put(v); return;
    case 0x0C: dma_ff = 0; return;
    case 0x02: dma_addr = dma_ff ? (dma_addr & 0xFF) | v << 8 : (dma_addr & 0xFF00) | v; dma_ff ^= 1; return;
    case 0x03: dma_cnt = dma_ff ? (dma_cnt & 0xFF) | v << 8 : (dma_cnt & 0xFF00) | v; dma_ff ^= 1; return;
    case 0x83: dma_page = v; return;
    case 0x43: if ((v & 0xC0) == 0) pit_w = pit_ff = 0; return;
    case 0x40: if (!pit_w) { pit_v = v; pit_w = 1; } else { pit_v |= v << 8; pit_w = 0; divisor = pit_v ? pit_v : 65536; t_next = R.count + ips * divisor / 1193182.0; next_event = 0; } return;
    case 0x60: kbd_data = 0xFA; kbd_full = 1; return;    /* a command to the keyboard: acknowledged */
    case 0x3C0: if (!attr_ff) attr_i = v; else attr[attr_i & 31] = v; attr_ff ^= 1; return;
    case 0x3C2: misc = v; return;
    case 0x3C4: seq_i = v; return; case 0x3C5: seq[seq_i & 7] = v; return;
    case 0x3C7: dac_r = v; dac_rc = 0; return; case 0x3C8: dac_w = v; dac_c = 0; return;
    case 0x3C9: dac[dac_w * 3 + dac_c] = v & 63; dac_writes++; if (++dac_c == 3) { dac_c = 0; dac_w++; } return;
    case 0x3CE: gfx_i = v; return; case 0x3CF: gfx[gfx_i & 15] = v; return;
    case 0x3D4: crtc_i = v; return; case 0x3D5: crtc[crtc_i & 31] = v; page_writes++; return;
    case 0x388: opl_i = v; return;
    case 0x389: if (opl_i == 4) { if (v & 0x80) opl_t = 0; else { opl_t = v; opl_start = seconds(); } }
        if (opl_n < 1 << 20) { opl_log[opl_n][0] = (u32)(seconds() * 1000); opl_log[opl_n++][1] = opl_i << 8 | v; } return;
    }
}

/* ---- EMS ----------------------------------------------------------------------- */
#define EMSPAGES 256
static u8 ems[EMSPAGES][0x4000]; u8 *ems_slot[4]; u8 *ems_bytes(void) { return ems[0]; }
static u32 emsorg[EMSPAGES][0x4000];
u32 *ems_org(u32 a) { u8 *p = ems_slot[(a >> 14) & 3]; return p ? &emsorg[(p - ems[0]) >> 14][a & 0x3FFF] : 0; }
int ems_slot_page(int s) { return s < 0 || s > 3 || !ems_slot[s] ? -99 : (int)((ems_slot[s] - ems[0]) >> 14); }
static s16 ems_owner[EMSPAGES]; static u8 ems_used[64];
static int ems_page(int h, int n) { for (int k = 0; k < EMSPAGES; k++) if (ems_owner[k] == h && n-- == 0) return k; return -1; }
static int ems_free(void) { int n = 0; for (int k = 0; k < EMSPAGES; k++) n += ems_owner[k] < 0; return n; }
static struct { u8 *slot[4]; } ems_saved[64];
u32 ems_maps;
static int int67(void) {
    int f = R8H(AX);
    if (logging) printf("EMS ax=%04x bx=%04x cx=%04x dx=%04x at %x\n", R16(AX), R16(BX), R16(CX), R16(DX), R.at);
    switch (f) {
    case 0x40: R8H(AX) = 0; break;
    case 0x41: R8H(AX) = 0; R16(BX) = 0xE000; break;
    case 0x42: R8H(AX) = 0; R16(BX) = ems_free(); R16(DX) = EMSPAGES; break;
    case 0x43: { int n = R16(BX), h; if (n > ems_free()) { R8H(AX) = 0x88; break; } for (h = 1; h < 64 && ems_used[h]; h++); ems_used[h] = 1; for (int k = 0; k < EMSPAGES && n; k++) if (ems_owner[k] < 0) { ems_owner[k] = h; n--; } R16(DX) = h; R8H(AX) = 0; break; }
    case 0x44: { int s = R8L(AX) & 3; ems_maps++; if (R16(BX) == 0xFFFF) ems_slot[s] = 0; else { int p = ems_page(R16(DX), R16(BX)); if (p < 0) { R8H(AX) = 0x8A; break; } ems_slot[s] = ems[p]; } R8H(AX) = 0; break; }
    case 0x45: for (int k = 0; k < EMSPAGES; k++) if (ems_owner[k] == R16(DX)) ems_owner[k] = -1; ems_used[R16(DX) & 63] = 0; R8H(AX) = 0; break;
    case 0x46: R16(AX) = 0x0040; break;
    case 0x47: memcpy(ems_saved[R16(DX) & 63].slot, ems_slot, sizeof ems_slot); R8H(AX) = 0; break;
    case 0x48: memcpy(ems_slot, ems_saved[R16(DX) & 63].slot, sizeof ems_slot); R8H(AX) = 0; break;
    case 0x50: { u32 t = LIN(R.s[DS], R16(SI)); for (int k = 0; k < R16(CX); k++) { int lp = rb(t) | rb(t + 1) << 8, pp = rb(t + 2) | rb(t + 3) << 8; t += 4; ems_maps++; if (lp == 0xFFFF) ems_slot[pp & 3] = 0; else { int p = ems_page(R16(DX), lp); if (p < 0) { R8H(AX) = 0x8A; return 1; } ems_slot[pp & 3] = ems[p]; } } R8H(AX) = 0; break; }
    case 0x53: R8H(AX) = 0; break;
    default: fail("EMS function %02x at %x", f, R.at);
    }
    return 1;
}

/* ---- DOS ----------------------------------------------------------------------- */
#define SEG0 0x1000                 /* the PSP */
#define TOP  0xA000
static char root[260], cwd[128];
typedef struct { FILE *f; int dev; u32 exe; char name[80]; } Fh;
/* fuzz.py puts all of this memory back after a call: files opened meanwhile are closed then, and none before */
int fuzzing; FILE *fuzz_files[256]; int nfuzz_files;
void fuzz_back(void) { while (nfuzz_files) fclose(fuzz_files[--nfuzz_files]); }
static Fh fh[64];
static struct { u16 seg, size; u8 used; } mcb[256]; static int nmcb;
static u32 dta;
static u32 blk_psp;
static void str(char *d, u32 a, int n) { int k; for (k = 0; k < n - 1 && (d[k] = rb(a + k)); k++); d[k] = 0; }
static void hostpath(char *d, const char *p) {
    char t[256]; int n = 0;
    if (p[0] && p[1] == ':') p += 2;
    if (*p == '\\' || *p == '/') p++; else if (cwd[0]) n = sprintf(t, "%s/", cwd);
    while (*p && n < 250) { t[n++] = *p == '\\' ? '/' : *p; p++; }
    while (n && (t[n - 1] == '/' || t[n - 1] == '.')) n--;
    t[n] = 0;
    sprintf(d, "%s/%s", root, t);
}
static int cferr(int e) { R.cf = 1; R16(AX) = e; return 1; }
static int match(const char *pat, const char *s) {
    char a[16], b[16]; const char *in[2] = {pat, s}; char *out[2] = {a, b};
    for (int q = 0; q < 2; q++) {
        const char *p = in[q]; char *o = out[q]; memset(o, ' ', 11); int k = 0;
        for (; *p && *p != '.' && k < 8; p++) { if (*p == '*') { while (k < 8) o[k++] = '?'; } else o[k++] = toupper((u8)*p); }
        while (*p && *p != '.') p++;
        if (*p == '.') { p++; for (k = 8; *p && k < 11; p++) { if (*p == '*') { while (k < 11) o[k++] = '?'; } else o[k++] = toupper((u8)*p); } }
    }
    for (int k = 0; k < 11; k++) if (a[k] != '?' && a[k] != b[k]) return 0;
    return 1;
}
static struct { char name[14]; u32 size; u8 at; } found[512]; static int nfound;
static int cmpf(const void *a, const void *b) { return strcmp(a, b); }
static int findnext(int k) {
    if (k >= nfound) return cferr(18);
    wb(dta + 0x0D, k & 255); wb(dta + 0x0E, k >> 8);
    wb(dta + 0x15, found[k].at); wb(dta + 0x16, 0); wb(dta + 0x17, 0x60); wb(dta + 0x18, 0x21); wb(dta + 0x19, 0x1A);
    for (int j = 0; j < 4; j++) wb(dta + 0x1A + j, found[k].size >> (8 * j));
    for (int j = 0; j < 13; j++) wb(dta + 0x1E + j, found[k].name[j]);
    R.cf = 0; R16(AX) = 0; return 1;
}
static int findfirst(const char *p, int attrs) {
    char h[400]; hostpath(h, p);
    char *s = strrchr(h, '/'); char pat[64]; snprintf(pat, sizeof pat, "%s", s + 1); *s = 0;
    DIR *d = opendir(h); nfound = 0;
    if (!d) return cferr(3);
    struct dirent *e;
    while ((e = readdir(d))) {
        if (e->d_name[0] == '.' || strlen(e->d_name) > 12 || !match(pat, e->d_name) || nfound >= 512) continue;
        char q[700]; struct stat st; snprintf(q, sizeof q, "%s/%s", h, e->d_name); stat(q, &st);
        int dir = S_ISDIR(st.st_mode); if (dir && !(attrs & 16)) continue;
        memset(found[nfound].name, 0, 14); for (int k = 0; e->d_name[k]; k++) found[nfound].name[k] = toupper((u8)e->d_name[k]);
        found[nfound].size = dir ? 0 : (u32)st.st_size; found[nfound].at = dir ? 16 : 32; nfound++;
    }
    closedir(d); qsort(found, nfound, sizeof found[0], cmpf);
    return findnext(0);
}
static void coalesce(void) { for (int k = 0; k + 1 < nmcb;) if (!mcb[k].used && !mcb[k + 1].used) { mcb[k].size += mcb[k + 1].size; memmove(mcb + k + 1, mcb + k + 2, (nmcb - k - 2) * sizeof mcb[0]); nmcb--; } else k++; }
static int alloc(void) {
    int want = R16(BX), big = 0; coalesce();
    for (int k = 0; k < nmcb; k++) if (!mcb[k].used) {
        if (mcb[k].size > want) {
            memmove(mcb + k + 2, mcb + k + 1, (nmcb - k - 1) * sizeof mcb[0]); nmcb++;
            mcb[k + 1].seg = mcb[k].seg + want + 1; mcb[k + 1].size = mcb[k].size - want - 1; mcb[k + 1].used = 0;
            mcb[k].size = want; mcb[k].used = 1; R.cf = 0; R16(AX) = mcb[k].seg; return 1;
        }
        if (mcb[k].size > big) big = mcb[k].size - 1;
    }
    R16(BX) = big; return cferr(8);
}
static int resize(void) {
    int k; for (k = 0; k < nmcb && mcb[k].seg != R.s[ES]; k++);
    if (k == nmcb) return cferr(9);
    int want = R16(BX); mcb[k].used = 0; coalesce(); for (k = 0; mcb[k].seg != R.s[ES]; k++);
    int have = mcb[k].size; mcb[k].used = 1;
    if (want > have) { R16(BX) = have; return cferr(8); }
    if (want < have) { memmove(mcb + k + 2, mcb + k + 1, (nmcb - k - 1) * sizeof mcb[0]); nmcb++; mcb[k + 1].seg = mcb[k].seg + want + 1; mcb[k + 1].size = have - want - 1; mcb[k + 1].used = 0; mcb[k].size = want; }
    R.cf = 0; return 1;
}
static void clock_now(int *h, int *m, int *s, int *c) { double t = 12 * 3600 + seconds(); *h = (int)(t / 3600) % 24; *m = (int)(t / 60) % 60; *s = (int)t % 60; *c = (int)((t - (int)t) * 100); }
static int openfile(const char *p, const char *mode, int create) {
    int h; for (h = 5; h < 64 && (fh[h].f || fh[h].dev); h++);
    char q[400]; const char *b = strrchr(p, '\\'); b = b ? b + 1 : p;
    snprintf(fh[h].name, sizeof fh[h].name, "%s", p); fh[h].exe = 0;
    if (!_stricmp(b, "EMMXXXX0")) { fh[h].dev = 2; R.cf = 0; R16(AX) = h; return 1; }
    if (!_stricmp(b, "NUL") || !_stricmp(b, "CON")) { fh[h].dev = 1; R.cf = 0; R16(AX) = h; return 1; }
    hostpath(q, p);
    struct stat st; if (!create && (stat(q, &st) || S_ISDIR(st.st_mode))) { if (logging) printf("DOS open %s: not there\n", p); return cferr(2); }
    fh[h].f = fopen(q, mode); if (!fh[h].f) return cferr(create ? 3 : 5);
    if (fuzzing && nfuzz_files < 256) fuzz_files[nfuzz_files++] = fh[h].f;
    fh[h].exe = !_stricmp(b, "UW2.EXE");
    if (logging) printf("DOS open %s -> %d at %x\n", p, h, R.at);
    R.cf = 0; R16(AX) = h; return 1;
}
static int int21(void) {
    int f = R8H(AX); char p[256], q[400], q2[400]; u32 dsdx = LIN(R.s[DS], R16(DX)); Fh *h = &fh[R16(BX) & 63];
    if (logging > 1) printf("DOS ax=%04x bx=%04x cx=%04x dx=%04x ds=%04x at %x\n", R16(AX), R16(BX), R16(CX), R16(DX), R.s[DS], R.at);
    switch (f) {
    case 0x02: fputc(R8L(DX), stdout); return 1;
    case 0x09: for (u32 a = dsdx; rb(a) != '$'; a++) fputc(rb(a), stdout); return 1;
    case 0x0E: R8L(AX) = 26; return 1;
    case 0x19: R8L(AX) = 2; return 1;
    case 0x1A: dta = dsdx; return 1;
    case 0x25: { u32 v = R8L(AX) * 4; wb(v, R16(DX)); wb(v + 1, R16(DX) >> 8); wb(v + 2, R.s[DS]); wb(v + 3, R.s[DS] >> 8); return 1; }
    case 0x2A: R16(CX) = 1993; R16(DX) = 0x0101; R8L(AX) = 5; return 1;
    case 0x2B: case 0x2D: R8L(AX) = 0; return 1;
    case 0x2C: { int a, b, c, d; clock_now(&a, &b, &c, &d); R16(CX) = a << 8 | b; R16(DX) = c << 8 | d; return 1; }
    case 0x2F: R.s[ES] = dta >> 4; R16(BX) = dta & 15; return 1;
    case 0x30: R16(AX) = 0x1606; R16(BX) = R16(CX) = 0; return 1;
    case 0x33: R8L(DX) = 0; return 1;
    case 0x35: { u32 v = R8L(AX) * 4; R16(BX) = *(u16 *)(mem + v); R.s[ES] = *(u16 *)(mem + v + 2); return 1; }
    case 0x36: R16(AX) = 32; R16(BX) = 20000; R16(CX) = 512; R16(DX) = 40000; return 1;
    case 0x39: str(p, dsdx, 256); hostpath(q, p); if (_mkdir(q)) return cferr(5); R.cf = 0; return 1;
    case 0x3A: str(p, dsdx, 256); hostpath(q, p); if (_rmdir(q)) return cferr(5); R.cf = 0; return 1;
    case 0x3B: { str(p, dsdx, 256); hostpath(q, p); struct stat st; if (stat(q, &st) || !S_ISDIR(st.st_mode)) return cferr(3); strcpy(cwd, q + strlen(root) + 1); R.cf = 0; return 1; }
    case 0x3C: str(p, dsdx, 256); return openfile(p, "w+b", 1);
    case 0x3D: str(p, dsdx, 256); return openfile(p, (R8L(AX) & 3) ? "r+b" : "rb", 0);
    case 0x3E: if (h->f) fuzzing ? fflush(h->f) : fclose(h->f); memset(h, 0, sizeof *h); R.cf = 0; return 1;
    case 0x3F: {
        if (!h->f) { if (h->dev || R16(BX) < 5) { R16(AX) = 0; R.cf = 0; return 1; } return cferr(6); }
        u32 at = ftell(h->f), n = 0; int c; static u8 buf[65536];
        n = (u32)fread(buf, 1, R16(CX), h->f);
        for (u32 k = 0; k < n; k++) { u32 a = LIN(R.s[DS], (u16)(R16(DX) + k)); wb(a, buf[k]); u32 *o = a < 0xA0000 ? &org[a] : ems_org(a); if (a < 0xA0000 || a >= 0xE0000) if (o) *o = h->exe ? at + k + 1 : 0; }
        (void)c; if (logging > 1) printf("DOS read %s %x+%x -> %04x:%04x\n", h->name, at, n, R.s[DS], R16(DX));
        R16(AX) = n; R.cf = 0; return 1; }
    case 0x40: {
        if (R16(BX) < 5) { for (int k = 0; k < R16(CX); k++) fputc(rb(dsdx + k), stdout); fflush(stdout); R16(AX) = R16(CX); R.cf = 0; return 1; }
        if (!h->f) { if (h->dev) { R16(AX) = R16(CX); R.cf = 0; return 1; } return cferr(6); }
        fseek(h->f, 0, SEEK_CUR);
        if (!R16(CX)) { fflush(h->f); _chsize(_fileno(h->f), ftell(h->f)); }
        for (int k = 0; k < R16(CX); k++) fputc(rb(LIN(R.s[DS], (u16)(R16(DX) + k))), h->f);
        fflush(h->f); fseek(h->f, 0, SEEK_CUR); R16(AX) = R16(CX); R.cf = 0; return 1; }
    case 0x41: str(p, dsdx, 256); hostpath(q, p); if (remove(q)) return cferr(2); R.cf = 0; return 1;
    case 0x42: { if (!h->f) return cferr(6); s32 o = (s32)((u32)R16(CX) << 16 | R16(DX)); fseek(h->f, o, R8L(AX)); u32 t = ftell(h->f); R16(AX) = (u16)t; R16(DX) = t >> 16; R.cf = 0; return 1; }
    case 0x43: { str(p, dsdx, 256); hostpath(q, p); struct stat st; if (stat(q, &st)) return cferr(2); if (!R8L(AX)) R16(CX) = S_ISDIR(st.st_mode) ? 16 : 32; R.cf = 0; return 1; }
    case 0x44: if (R8L(AX) == 0) { if (R16(BX) < 5) R16(DX) = 0x80D3; else if (h->dev) R16(DX) = 0x80C0; else if (h->f) R16(DX) = 2; else return cferr(6); R16(AX) = R16(DX); R.cf = 0; return 1; }
        if (R8L(AX) == 7) { R8L(AX) = 0xFF; R.cf = 0; return 1; } return cferr(1);
    case 0x47: { u32 a = LIN(R.s[DS], R16(SI)); for (int k = 0; k <= (int)strlen(cwd); k++) wb(a + k, cwd[k] == '/' ? '\\' : toupper((u8)cwd[k])); R.cf = 0; return 1; }
    case 0x48: return alloc();
    case 0x49: for (int k = 0; k < nmcb; k++) if (mcb[k].seg == R.s[ES]) { mcb[k].used = 0; R.cf = 0; return 1; } return cferr(9);
    case 0x4A: return resize();
    case 0x4C: R.stop = STOP_EXIT; R.info = R8L(AX); return 1;
    case 0x4E: str(p, dsdx, 256); return findfirst(p, R16(CX));
    case 0x4F: return findnext((rb(dta + 0x0D) | rb(dta + 0x0E) << 8) + 1);
    case 0x56: { char p2[256]; str(p, dsdx, 256); str(p2, LIN(R.s[ES], R16(DI)), 256); hostpath(q, p); hostpath(q2, p2); if (rename(q, q2)) return cferr(5); R.cf = 0; return 1; }
    case 0x57: R16(CX) = 0x6000; R16(DX) = 0x1A21; R.cf = 0; return 1;
    }
    fail("DOS function %04x at %x", R16(AX), R.at); return 1;
}

/* ---- BIOS and mouse ------------------------------------------------------------ */
static int int10(void) {
    switch (R8H(AX)) {
    case 0x00: vga_mode(R8L(AX)); return 1;
    case 0x0F: R16(AX) = 80 << 8 | vmode; R8H(BX) = 0; return 1;
    case 0x10: { u32 a = LIN(R.s[ES], R16(DX));
        switch (R8L(AX)) {
        case 0x02: for (int k = 0; k < 16; k++) attr[k] = rb(a + k); return 1;
        case 0x09: for (int k = 0; k < 17; k++) wb(a + k, k < 16 ? attr[k] : 0); return 1;
        case 0x10: dac[R16(BX) * 3] = R8H(DX); dac[R16(BX) * 3 + 1] = R8H(CX); dac[R16(BX) * 3 + 2] = R8L(CX); return 1;
        case 0x12: for (int k = 0; k < R16(CX) * 3; k++) dac[(R16(BX) * 3 + k) % 768] = rb(a + k) & 63; return 1;
        case 0x15: { int c = R8L(BX); R8H(DX) = dac[c * 3]; R8H(CX) = dac[c * 3 + 1]; R8L(CX) = dac[c * 3 + 2]; return 1; }
        case 0x17: for (int k = 0; k < R16(CX) * 3; k++) wb(a + k, dac[(R16(BX) * 3 + k) % 768]); return 1;
        } break; }
    case 0x01: case 0x02: case 0x05: case 0x06: case 0x0E: return 1;
    case 0x03: R16(DX) = 0; R16(CX) = 0x0607; return 1;
    case 0x12: R8L(BX) = 3; return 1;
    case 0x1A: R8L(AX) = 0x1A; R16(BX) = 8; return 1;
    }
    fail("INT 10h ax=%04x at %x", R16(AX), R.at); return 1;
}
static int int33(void) {
    mouse_calls++;
    switch (R16(AX)) {
    case 0: R16(AX) = 0xFFFF; R16(BX) = 2; mdx = mdy = 0; return 1;
    case 3: R16(BX) = mbut; R16(CX) = mx * 2; R16(DX) = my; return 1;
    case 0x0B: R16(CX) = mdx; R16(DX) = mdy; mdx = mdy = 0; return 1;
    }
    return 1;
}
int dos_int(int n) {
    switch (n) {
    case 0x08: (*(u32 *)(mem + 0x46C))++; if (dirty_on) for (int k = 0; k < 4; k++) dirt(0x46C + k); inservice &= ~1; next_event = 0; return 1;
    case 0x09: port_in(0x60); inservice &= ~2; next_event = 0; return 1;
    case 0x10: return int10();
    case 0x11: R16(AX) = 0x4021; return 1; case 0x12: R16(AX) = 640; return 1;
    case 0x16: if (R8H(AX) & 1) { R.zf = 1; return 1; } R16(AX) = 0; return 1;
    case 0x1A: { u32 t = (u32)(seconds() * 18.2065) + 786520; int a, b, c, d;
        if (R8H(AX) == 0) { R16(CX) = t >> 16; R16(DX) = (u16)t; R8L(AX) = 0; }
        else if (R8H(AX) == 2) { clock_now(&a, &b, &c, &d); R16(CX) = (a / 10 << 4 | a % 10) << 8 | (b / 10 << 4 | b % 10); R16(DX) = (c / 10 << 4 | c % 10) << 8; }
        else if (R8H(AX) == 4) { R16(CX) = 0x1993; R16(DX) = 0x0101; }
        R.cf = 0; return 1; }
    case 0x21: return int21();
    case 0x20: R.stop = STOP_EXIT; return 1;
    case 0x2F: return 1;
    case 0x33: return int33();
    case 0x67: return int67();
    }
    return 1;
}

/* ---- loading ------------------------------------------------------------------- */
void cpu_init(void);
int pc_load(const char *dir, const char *args) {
    cpu_init();
    memset(mem, 0, sizeof mem); memset(org, 0, sizeof org); memset(cov, 0, sizeof cov); memset(fh, 0, sizeof fh);
    memset(ems_owner, 0xFF, sizeof ems_owner); memset(ems_used, 0, sizeof ems_used); memset(ems_slot, 0, sizeof ems_slot);
    pending = inservice = evi = evn = kq_r = kq_w = kbd_full = 0; divisor = 65536; t_next = 0; next_event = 0; tick_count = opl_n = 0;
    mx = 160; my = 100; mbut = mdx = mdy = 0; dac_writes = page_writes = ems_maps = mouse_calls = 0; memset(dac, 0, sizeof dac);
    snprintf(root, sizeof root, "%s", dir); cwd[0] = 0; vga_mode(3);
    *(u16 *)(mem + 0x463) = 0x3D4;       /* where the BIOS says the CRTC is */
    for (int k = 0; k < 256; k++) { *(u16 *)(mem + k * 4) = k * 4; *(u16 *)(mem + k * 4 + 2) = 0xF000; u8 *b = mem + 0xF0000 + k * 4; b[0] = 0xCD; b[1] = k; b[2] = 0xCF; }
    *(u16 *)(mem + 0x67 * 4) = 0; *(u16 *)(mem + 0x67 * 4 + 2) = 0xF100; mem[0xF1000] = 0xCF; memcpy(mem + 0xF100A, "EMMXXXX0", 8);
    *(u16 *)(mem + 0x413) = 640; mem[0x449] = 3;
    /* environment, PSP, image */
    u32 env = 0x0F00 << 4; const char e[] = "COMSPEC=C:\\COMMAND.COM\0PATH=C:\\\0\0\1\0C:\\UW2.EXE"; memcpy(mem + env, e, sizeof e);
    u32 psp = SEG0 << 4; mem[psp] = 0xCD; mem[psp + 1] = 0x20; *(u16 *)(mem + psp + 2) = TOP; *(u16 *)(mem + psp + 0x2C) = 0x0F00;
    mem[psp + 0x80] = strlen(args); memcpy(mem + psp + 0x81, args, strlen(args)); mem[psp + 0x81 + strlen(args)] = 13;
    char q[400]; sprintf(q, "%s/UW2.EXE", dir); FILE *f = fopen(q, "rb"); if (!f) return -1;
    static u8 x[EXEMAX]; u32 n = (u32)fread(x, 1, EXEMAX, f); fclose(f); if (n < 512) return -1;
    u16 *h = (u16 *)x; u32 img = h[4] * 16, end = (h[2] - 1) * 512 + h[1]; u32 base = (SEG0 + 0x10) << 4;
    for (u32 k = img; k < end; k++) { mem[base + k - img] = x[k]; org[base + k - img] = k + 1; }
    for (int k = 0; k < h[3]; k++) { u16 *r = (u16 *)(x + h[12] + 4 * k); *(u16 *)(mem + base + r[1] * 16 + r[0]) += SEG0 + 0x10; }
    R.s[CS] = h[11] + SEG0 + 0x10; R.ip = h[10]; R.s[SS] = h[7] + SEG0 + 0x10; R16(SP) = h[8]; R.s[DS] = R.s[ES] = SEG0; R.intf = 1;
    dta = psp + 0x80; nmcb = 1; mcb[0].seg = SEG0; mcb[0].size = TOP - SEG0; mcb[0].used = 1; (void)blk_psp;
    return 0;
}
