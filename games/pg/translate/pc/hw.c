/* What PANZER.EXE meets around the processor: DOS/4GW's DOS and DPMI calls, BIOS, VESA, timer, keys, mouse.
 * Time is counted in instructions, so a run repeats exactly.
 * Target artefact: no DOS counterpart. */
#include "pc.h"
#include <string.h>
#include <stdlib.h>
#include <ctype.h>
#include <dirent.h>
#include <sys/stat.h>
#include <direct.h>
#include <io.h>

#define R16(n) (*(u16 *)&R.r[n])
#define R8L(n) (*(u8 *)&R.r[n])
#define R8H(n) (((u8 *)&R.r[n])[1])

double ips = 20e6;
u64 next_event = 0;
u8 vram[VRAMSIZE], dac[768]; u32 bank;
static u8 dac_r, dac_w, dac_c, dac_rc; int vmode = 3;
int logging;                        /* print DOS calls: 1 files, 2 all */

/* ---- selectors ------------------------------------------------------------------- */
#define SEL_CS 0x168
#define SEL_DS 0x170
#define SEL_PSP 0x28
#define SEL_ENV 0x30
#define SEL_NEW 0x200               /* the first one given out */
static u32 selbase[0x2000]; static int nsel;
void setseg(int s, u16 sel) {
    R.s[s] = sel;
    if (sel == SEL_CS || sel == SEL_DS || sel < 4) R.base[s] = 0;
    else if (sel == 0x40) R.base[s] = 0x400;      /* DOS/4GW has one for the BIOS's data */
    else if (sel == SEL_PSP || sel == SEL_ENV || (sel >= SEL_NEW && sel < SEL_NEW + 8 * nsel)) R.base[s] = selbase[sel >> 3];
    else fail("selector %x in segment register %d at %x", sel, s, R.at);
}

/* ---- time ------------------------------------------------------------------------ */
static double t_next; u32 divisor = 65536;
static int pending, inservice;
u32 tick_count;                     /* IRQ0s raised */
int manual_time, poll_now;          /* 1: IRQ0 only when the script asks, and keys and mouse with it */
u32 memtop = 0x800000;              /* what DOS/4GW has to give away ends here */
int irq_hold;                       /* 1: interrupts wait */
static double seconds(void) { return R.count / ips; }
int irq_pending(void) {
    if (!pending || irq_hold) return -1;
    for (int k = 0; k < 8; k++) {
        if (inservice >> k & 1) return -1;
        if (pending >> k & 1) { pending &= ~(1 << k); inservice |= 1 << k; return 8 + k; }
    }
    return -1;
}
int irq_due(void) {                 /* would irq_pending() give one? */
    for (int k = 0; k < 8 && pending && !irq_hold; k++) { if (inservice >> k & 1) return 0; if (pending >> k & 1) return 1; }
    return 0;
}
/* keys and mouse moves wait for their time, in instructions */
typedef struct { u64 when; int kind, a, b, c; } Ev;
static Ev evq[65536]; static int evn, evi;
static u16 kq[256]; static u8 kq_r, kq_w; static int k_second = -1;      /* scan << 8 | ascii */
static int mx, my, mbut, m_x0, m_x1, m_y0, m_y1; int mouse_calls, key_calls;
void pc_event(u64 when, int kind, int a, int b, int c) {
    if (evi == evn) evi = evn = 0;
    if (evn < 65536) evq[evn++] = (Ev){when, kind, a, b, c};
    next_event = 0;
}
/* The game's own mouse handler is 18 bytes in real mode (object 2 at 297Ch, put into DOS memory by v 4985Ch):
 * buttons, x and y to 0:4F0h.  Here it is written, not executed. */
static int m_mask;
static void mouse_tell(void) { if (m_mask) { ww(0x4F0, mbut); ww(0x4F2, mx); ww(0x4F4, my); } }
static int clampi(int v, int a, int b) { return v < a ? a : v > b ? b : v; }
static double sb_done; static void sb_due(void);
void hw_poll(void) {
    double period = ips * divisor / 1193182.0;
    if (!manual_time)
        while (R.count >= t_next) { pending |= 1; tick_count++; t_next += period; if (t_next < R.count) t_next = R.count + period; }
    while (evi < evn && evq[evi].when <= R.count && (!manual_time || poll_now)) {
        Ev *e = &evq[evi++];
        if (e->kind == 0) kq[kq_w++] = e->a;
        else if (e->kind == 1) { mx = clampi(e->a, m_x0, m_x1); my = clampi(e->b, m_y0, m_y1); if (e->c >= 0) mbut = e->c; mouse_tell(); }
        else if (e->kind == 3) { mbut = e->a; mouse_tell(); }
    }
    if (sb_done && R.count >= sb_done && (!manual_time || poll_now)) sb_due();
    u64 n = manual_time ? R.count + 100000 : (u64)t_next + 1;
    if (!manual_time && sb_done && sb_done + 1 < n) n = (u64)sb_done + 1;
    if (!manual_time && evi < evn && evq[evi].when < n) n = evq[evi].when;
    next_event = n;
}
void pc_tick(void) { pending |= 1; tick_count++; }

/* ---- the card of the shipped SOUND.CFG: a Sound Blaster at 220h, IRQ 5, DMA channel 1 -------------- */
typedef struct { u64 count; u32 rate, addr, len, at, tick; } Pcm;
Pcm sb_log[1 << 16]; u32 sb_n; u8 sb_pcm[1 << 25]; u32 sb_npcm;      /* the blocks it played, and their bytes */
u64 opl_when[1 << 20]; u32 opl_tick[1 << 20]; u16 opl_log[1 << 20]; u32 opl_n, served; static u8 opl_i, opl_t; static double opl_start;  /* register << 8 | value */
static u8 sb_rst, sb_q[4], sb_nq, sb_cmd, sb_par[2], sb_np, sb_tc, dma_ff, dma_page; static u16 dma_addr, dma_cnt;
static double sb_left;              /* what a pause has left of the block */
static u8 sb_busy;                  /* while a block plays the card is busy now and then: a pause waits to see it */
static void sb_due(void) { sb_done = 0; pending |= 1 << 5; }
static void sb_start(u32 len) {
    u32 rate = 1000000 / (256 - sb_tc), a = dma_page << 16 | dma_addr;
    sb_done = R.count + ips * len / rate; sb_left = 0; next_event = 0;
    if (sb_n < 1 << 16) sb_log[sb_n++] = (Pcm){R.count, rate, a, len, sb_npcm, served};
    for (u32 k = 0; k < len && sb_npcm < sizeof sb_pcm; k++) sb_pcm[sb_npcm++] = mem[(a + k) & 0xFFFFFF];
}
static void sb_put(u8 v) {
    static const u8 need[16] = {[0x1] = 2, [0x4] = 1, [0x8] = 2};
    if (sb_np) { sb_par[--sb_np] = v; if (sb_np) return; }
    else { sb_cmd = v; sb_np = v == 0x10 ? 1 : v == 0x48 ? 2 : need[v >> 4]; if (sb_np) return; }
    switch (sb_cmd) {
    case 0x40: sb_tc = sb_par[0]; return;
    case 0x14: sb_start((sb_par[1] | sb_par[0] << 8) + 1); return;
    case 0xD0: if (sb_done) { sb_left = sb_done - R.count; sb_done = 0; } return;
    case 0xD4: if (sb_left) { sb_done = R.count + sb_left; sb_left = 0; next_event = 0; } return;
    case 0xD1: case 0xD3: return;
    case 0xE1: sb_nq = 2; sb_q[1] = 2; sb_q[0] = 1; return;       /* its version: 2.1 */
    }
    if (logging) printf("SB command %02x at %x\n", sb_cmd, R.at);
}
static u8 opl_status(void) {
    R.count += (u64)(ips * 1e-6);     /* the bus takes its time */
    double t = seconds() - opl_start; u8 v = 6;
    if (opl_t & 1 && !(opl_t & 0x40) && t > 80e-6) v |= 0xC0;
    if (opl_t & 2 && !(opl_t & 0x20) && t > 320e-6) v |= 0xA0;
    return v;
}
static void opl_put(u8 v) {
    if (opl_i == 4) { if (v & 0x80) opl_t = 0; else { opl_t = v; opl_start = seconds(); } }
    if (opl_n < 1 << 20) { opl_when[opl_n] = R.count; opl_tick[opl_n] = served; opl_log[opl_n++] = opl_i << 8 | v; }
}

/* ---- ports ----------------------------------------------------------------------- */
/* 640x480: 525 lines at 59.94 Hz, the retrace in lines 490 and 491 */
static u8 status1(void) {
    double f = seconds() * 59.94; f -= (u64)f;
    double line = f * 525, h = line - (int)line;
    return ((line >= 490 && line < 492) ? 8 : 0) | ((line >= 480 || h > 0.8) ? 1 : 0);
}
u32 dac_writes, odd_ports, odd_port;
static u8 pit_w; static u16 pit_v;
u8 port_in(u16 p) {
    switch (p) {
    case 0x20: case 0x21: case 0xA0: case 0xA1: return 0;
    case 0x3CC: return 0xE3;            /* colour: the CRTC is at 3D4h */
    case 0x3C9: { u8 v = dac[dac_r * 3 + dac_rc]; if (++dac_rc == 3) { dac_rc = 0; dac_r++; } return v; }
    case 0x3DA: return status1();
    case 0x22A: return sb_nq ? sb_q[--sb_nq] : 0xFF;
    case 0x22C: return sb_done && (sb_busy ^= 1) ? 0xFF : 0x7F;
    case 0x22E: return sb_nq ? 0xFF : 0x7F;
    case 0x388: case 0x228: return opl_status();
    case 0x389: case 0x229: return 0;
    }
    odd_ports++; odd_port = p;
    if (logging) printf("IN %x at %x\n", p, R.at);
    return 0xFF;
}
void port_out(u16 p, u8 v) {
    switch (p) {
    case 0x20: if (v == 0x20) inservice &= inservice - 1; else if ((v & 0xF8) == 0x60) inservice &= ~(1 << (v & 7)); next_event = 0; return;
    case 0x43: if ((v & 0xC0) == 0) pit_w = 0; return;
    case 0x40: if (!pit_w) { pit_v = v; pit_w = 1; } else { pit_v |= v << 8; pit_w = 0; divisor = pit_v ? pit_v : 65536; t_next = R.count + ips * divisor / 1193182.0; next_event = 0; } return;
    case 0x21: return;
    case 0x226: if (v) sb_rst = 1; else if (sb_rst) { sb_rst = 0; sb_nq = 1; sb_q[0] = 0xAA; sb_np = 0; sb_done = sb_left = 0; } return;
    case 0x22C: sb_put(v); return;
    case 0x0A: case 0x0B: return;       /* the mask, the mode: a block from memory */
    case 0x0C: dma_ff = 0; return;
    case 0x02: dma_addr = dma_ff ? (dma_addr & 0xFF) | v << 8 : (dma_addr & 0xFF00) | v; dma_ff ^= 1; return;
    case 0x03: dma_cnt = dma_ff ? (dma_cnt & 0xFF) | v << 8 : (dma_cnt & 0xFF00) | v; dma_ff ^= 1; return;
    case 0x83: dma_page = v; return;
    case 0x388: case 0x228: opl_i = v; return;
    case 0x389: case 0x229: opl_put(v); return;
    case 0x3C7: dac_r = v; dac_rc = 0; return; case 0x3C8: dac_w = v; dac_c = 0; return;
    case 0x3C9: dac[dac_w * 3 + dac_c] = v & 63; dac_writes++; if (++dac_c == 3) { dac_c = 0; dac_w++; } return;
    }
    odd_ports++; odd_port = p;
    if (logging) printf("OUT %x,%02x at %x\n", p, v, R.at);
}

/* ---- memory ---------------------------------------------------------------------- */
#define DOSLOW 0x20000              /* conventional memory given out by DPMI 100h */
static u32 lowtop, hightop, heaptop;
static struct { u32 at, size; } blk[4096]; static int nblk;
u32 mem_used(void) { return hightop - heaptop; }

/* ---- DOS ------------------------------------------------------------------------- */
#define PSP 0x1000
#define ENV 0x1200
static char root[260], cwd[128];
typedef struct { FILE *f; int dev; char name[80]; } Fh;
static Fh fh[64];
static u32 dta;
static void str(char *d, u32 a, int n) { int k; for (k = 0; k < n - 1 && (d[k] = rb(a + k)); k++); d[k] = 0; }
static void hostpath(char *d, const char *p) {
    char t[400]; int n = 0;
    if (p[0] && p[1] == ':') p += 2;
    if (*p == '\\' || *p == '/') p++; else if (cwd[0]) n = sprintf(t, "%s/", cwd);
    while (*p && n < 380) {
        if (p[0] == '.' && (p[1] == '\\' || p[1] == '/')) { p += 2; continue; }
        if (p[0] == '.' && p[1] == '.') { p += 2; if (*p == '\\' || *p == '/') p++; if (n) n--; while (n && t[n - 1] != '/') n--; continue; }
        while (*p && *p != '\\' && *p != '/' && n < 380) t[n++] = *p++;
        if (*p) { t[n++] = '/'; p++; }
    }
    while (n && (t[n - 1] == '/' || t[n - 1] == '.')) n--;
    t[n] = 0;
    sprintf(d, "%s/%s", root, t);
}
static int cferr(int e) { R.cf = 1; R.r[AX] = e; return 1; }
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
    wb(dta + 0x15, found[k].at); ww(dta + 0x16, 0x6000); ww(dta + 0x18, 0x1D21);
    wd(dta + 0x1A, found[k].size);
    for (int j = 0; j < 13; j++) wb(dta + 0x1E + j, found[k].name[j]);
    R.cf = 0; R.r[AX] = 0; return 1;
}
static int findfirst(const char *p, int attrs) {
    char h[700]; hostpath(h, p);
    char *s = strrchr(h, '/'); char pat[64]; snprintf(pat, sizeof pat, "%s", s + 1); *s = 0;
    DIR *d = opendir(h); nfound = 0;
    if (!d) return cferr(3);
    struct dirent *e;
    while ((e = readdir(d))) {
        if (e->d_name[0] == '.' || strlen(e->d_name) > 12 || !match(pat, e->d_name) || nfound >= 512) continue;
        char q[1000]; struct stat st; snprintf(q, sizeof q, "%s/%s", h, e->d_name); stat(q, &st);
        int dir = S_ISDIR(st.st_mode); if (dir && !(attrs & 16)) continue;
        memset(found[nfound].name, 0, 14); for (int k = 0; e->d_name[k]; k++) found[nfound].name[k] = toupper((u8)e->d_name[k]);
        found[nfound].size = dir ? 0 : (u32)st.st_size; found[nfound].at = dir ? 16 : 32; nfound++;
    }
    closedir(d); qsort(found, nfound, sizeof found[0], cmpf);
    return findnext(0);
}
static void clock_now(int *h, int *m, int *s, int *c) { double t = 12 * 3600 + seconds(); *h = (int)(t / 3600) % 24; *m = (int)(t / 60) % 60; *s = (int)t % 60; *c = (int)((t - (int)t) * 100); }
/* files opened, for the comparison with the oracle's list */
char opens[1 << 16]; u32 nopens;
static int openfile(const char *p, const char *mode, int create) {
    int h; for (h = 5; h < 64 && (fh[h].f || fh[h].dev); h++);
    char q[700]; const char *b = strrchr(p, '\\'); b = b ? b + 1 : p;
    if (h == 64) return cferr(4);
    snprintf(fh[h].name, sizeof fh[h].name, "%s", p);
    if (!_stricmp(b, "NUL") || !_stricmp(b, "CON")) { fh[h].dev = 1; R.cf = 0; R.r[AX] = h; return 1; }
    hostpath(q, p);
    struct stat st; int no = !create && (stat(q, &st) || S_ISDIR(st.st_mode));
    if (nopens < sizeof opens - 100) nopens += sprintf(opens + nopens, "%s%s\n", no ? "!" : create ? "+" : "", p);
    if (logging) printf("DOS open %s%s at %x\n", p, no ? ": not there" : "", R.at);
    if (no) return cferr(2);
    fh[h].f = fopen(q, mode); if (!fh[h].f) return cferr(create ? 3 : 5);
    R.cf = 0; R.r[AX] = h; return 1;
}
static int getkey(void) {               /* as INT 21h gives it: two bytes for the keys without a character */
    if (k_second >= 0) { int v = k_second; k_second = -1; return v; }
    if (kq_r == kq_w) return -1;
    u16 k = kq[kq_r++]; if (!(k & 255) || (k & 255) == 0xE0) { k_second = k >> 8; return 0; }
    return k & 255;
}
static int int21(void) {
    int f = R8H(AX); char p[256], q[700], q2[700]; u32 dsdx = R.base[DS] + R.r[DX]; Fh *h = &fh[R16(BX) & 63];
    if (logging > 1 && f != 0x0B) printf("DOS eax=%x ebx=%x ecx=%x edx=%x at %x\n", R.r[AX], R.r[BX], R.r[CX], R.r[DX], R.at);
    switch (f) {
    case 0x02: fputc(R8L(DX), stdout); return 1;
    case 0x07: case 0x08: { int k = getkey(); if (k < 0) { R.ip -= 2; R.count += 1000; return 1; } R8L(AX) = k; return 1; }
    case 0x06: { if (R8L(DX) != 0xFF) { fputc(R8L(DX), stdout); return 1; } int k = getkey(); R.zf = k < 0; R8L(AX) = k < 0 ? 0 : k; return 1; }
    case 0x09: for (u32 a = dsdx; rb(a) != '$' && !R.stop; a++) fputc(rb(a), stdout); return 1;
    case 0x0B: key_calls++; R8L(AX) = k_second >= 0 || kq_r != kq_w ? 0xFF : 0; return 1;
    case 0x0C: kq_r = kq_w; k_second = -1; R8L(AX) = 0; return 1;
    case 0x0E: R8L(AX) = 26; return 1;
    case 0x19: R8L(AX) = 2; return 1;
    case 0x1A: dta = dsdx; return 1;
    case 0x25: ivt[R8L(AX)].sel = R.s[DS]; ivt[R8L(AX)].off = R.r[DX]; if (logging) printf("vector %02x -> %x:%x at %x\n", R8L(AX), R.s[DS], R.r[DX], R.at); return 1;
    case 0x2A: R16(CX) = 1994; R16(DX) = 0x0901; R8L(AX) = 4; return 1;
    case 0x2C: { int a, b, c, d; clock_now(&a, &b, &c, &d); R16(CX) = a << 8 | b; R16(DX) = c << 8 | d; return 1; }
    case 0x2F: setseg(ES, SEL_DS); R.r[BX] = dta; return 1;
    case 0x30: R.r[AX] = 0x1606; R.r[BX] = R.r[CX] = 0; return 1;
    case 0x33: R8L(DX) = 0; return 1;
    case 0x35: { int n = R8L(AX); setseg(ES, ivt[n].sel); R.r[BX] = ivt[n].off; return 1; }
    case 0x36: R16(AX) = 32; R16(BX) = 20000; R16(CX) = 512; R16(DX) = 40000; return 1;
    case 0x39: str(p, dsdx, 256); hostpath(q, p); if (_mkdir(q)) return cferr(5); R.cf = 0; return 1;
    case 0x3B: { str(p, dsdx, 256); hostpath(q, p); struct stat st; if (stat(q, &st) || !S_ISDIR(st.st_mode)) return cferr(3); snprintf(cwd, sizeof cwd, "%s", q + strlen(root) + 1); R.cf = 0; return 1; }
    case 0x3C: str(p, dsdx, 256); return openfile(p, "w+b", 1);
    case 0x3D: str(p, dsdx, 256); return openfile(p, (R8L(AX) & 3) ? "r+b" : "rb", 0);
    case 0x3E: if (h->f) fclose(h->f); memset(h, 0, sizeof *h); R.cf = 0; return 1;
    case 0x3F: {
        if (!h->f) { if (h->dev || R16(BX) < 5) { R.r[AX] = 0; R.cf = 0; return 1; } return cferr(6); }
        u32 n = R.r[CX], done = 0; static u8 buf[65536];
        while (done < n && !R.stop) { u32 g = n - done > sizeof buf ? sizeof buf : n - done; g = (u32)fread(buf, 1, g, h->f); if (!g) break; for (u32 k = 0; k < g; k++) wb(dsdx + done + k, buf[k]); done += g; }
        if (logging > 1) printf("DOS read %s %x of %x -> %x\n", h->name, done, n, dsdx);
        R.r[AX] = done; R.cf = 0; return 1; }
    case 0x40: {
        if (R16(BX) < 5) { for (u32 k = 0; k < R.r[CX]; k++) fputc(rb(dsdx + k), stdout); fflush(stdout); R.r[AX] = R.r[CX]; R.cf = 0; return 1; }
        if (!h->f) { if (h->dev) { R.r[AX] = R.r[CX]; R.cf = 0; return 1; } return cferr(6); }
        fseek(h->f, 0, SEEK_CUR);
        if (!R.r[CX]) { fflush(h->f); _chsize(_fileno(h->f), ftell(h->f)); }
        for (u32 k = 0; k < R.r[CX]; k++) fputc(rb(dsdx + k), h->f);
        fflush(h->f); fseek(h->f, 0, SEEK_CUR); R.r[AX] = R.r[CX]; R.cf = 0; return 1; }
    case 0x41: str(p, dsdx, 256); hostpath(q, p); if (remove(q)) return cferr(2); R.cf = 0; return 1;
    case 0x42: { if (!h->f) return cferr(6); s32 o = (s32)((u32)R16(CX) << 16 | R16(DX)); fseek(h->f, o, R8L(AX)); u32 t = ftell(h->f); R.r[AX] = (u16)t; R.r[DX] = t >> 16; R.cf = 0; return 1; }
    case 0x43: { str(p, dsdx, 256); hostpath(q, p); struct stat st; if (stat(q, &st)) return cferr(2); if (!R8L(AX)) R16(CX) = S_ISDIR(st.st_mode) ? 16 : 32; R.cf = 0; return 1; }
    case 0x44: if (R8L(AX) == 0) { if (R16(BX) < 5) R.r[DX] = 0x80D3; else if (h->dev) R.r[DX] = 0x80C0; else if (h->f) R.r[DX] = 2; else return cferr(6); R16(AX) = R16(DX); R.cf = 0; return 1; } return cferr(1);
    case 0x47: { u32 a = R.base[DS] + R.r[SI]; for (int k = 0; k <= (int)strlen(cwd); k++) wb(a + k, cwd[k] == '/' ? '\\' : toupper((u8)cwd[k])); R.cf = 0; return 1; }
    case 0x4C: R.stop = STOP_EXIT; R.info = R8L(AX); return 1;
    case 0x4E: str(p, dsdx, 256); if (logging) printf("DOS find %s\n", p); return findfirst(p, R16(CX));
    case 0x4F: return findnext(rw(dta + 0x0D) + 1);
    case 0x56: { char p2[256]; str(p, dsdx, 256); str(p2, R.base[ES] + R.r[DI], 256); hostpath(q, p); hostpath(q2, p2); if (rename(q, q2)) return cferr(5); R.cf = 0; return 1; }
    case 0x57: R16(CX) = 0x6000; R16(DX) = 0x1D21; R.cf = 0; return 1;
    case 0xFF: if (R16(DX) == 0x78) { R.r[AX] = 0x4734FFFF; setseg(GS, 0); return 1; } break;     /* DOS/4GW: here it is, without a selector in GS */
    }
    fail("DOS function %x (ebx %x ecx %x edx %x) at %x", R.r[AX], R.r[BX], R.r[CX], R.r[DX], R.at); return 1;
}

/* ---- DPMI ------------------------------------------------------------------------ */
static int int10(void); static int int33(void);
static int int31(void) {
    u16 f = R16(AX);
    if (logging) printf("DPMI %04x ebx=%x ecx=%x edx=%x edi=%x at %x\n", f, R.r[BX], R.r[CX], R.r[DX], R.r[DI], R.at);
    R.cf = 0;
    switch (f) {
    case 0x0006: { u16 s = R16(BX); u32 b = s == SEL_PSP || s == SEL_ENV || s >= SEL_NEW ? selbase[(s >> 3) & 0x1FFF] : 0; R16(CX) = b >> 16; R16(DX) = (u16)b; return 1; }
    case 0x0100: { u32 n = R16(BX) * 16; if (lowtop + n > 0x9F000) { R.cf = 1; R16(AX) = 8; R16(BX) = (0x9F000 - lowtop) >> 4; return 1; }
        u16 s = SEL_NEW + 8 * nsel++; selbase[s >> 3] = lowtop; R16(AX) = lowtop >> 4; R16(DX) = s; lowtop += n; return 1; }
    case 0x0101: return 1;
    case 0x0200: { u32 v = rd((u32)R8L(BX) * 4); R16(CX) = v >> 16; R16(DX) = (u16)v; return 1; }
    case 0x0201: ww((u32)R8L(BX) * 4, R16(DX)); ww((u32)R8L(BX) * 4 + 2, R16(CX)); return 1;
    case 0x0202: R16(CX) = SEL_CS; R.r[DX] = STUBS; return 1;
    case 0x0203: return 1;
    case 0x0204: { int n = R8L(BX); R16(CX) = ivt[n].sel; R.r[DX] = ivt[n].off; return 1; }
    case 0x0205: { int n = R8L(BX); ivt[n].sel = R16(CX); ivt[n].off = R.r[DX]; return 1; }
    case 0x0300: {                      /* an interrupt in real mode, registers in ES:EDI */
        u32 a = R.base[ES] + R.r[DI]; int n = R8L(BX); if (n != 0x10 && n != 0x33) { fail("real mode INT %x at %x", n, R.at); return 1; }
        Regs k = R; R.r[DI] = rd(a); R.r[SI] = rd(a + 4); R.r[BX] = rd(a + 16); R.r[DX] = rd(a + 20); R.r[CX] = rd(a + 24); R.r[AX] = rd(a + 28);
        R.base[ES] = rw(a + 34) << 4; R.base[DS] = rw(a + 36) << 4;
        if (n == 0x10) int10(); else int33();
        u32 v[8]; memcpy(v, R.r, sizeof v); u32 st = R.stop; k.count = R.count; R = k; R.stop = st;
        wd(a, v[DI]); wd(a + 4, v[SI]); wd(a + 16, v[BX]); wd(a + 20, v[DX]); wd(a + 24, v[CX]); wd(a + 28, v[AX]); return 1; }
    case 0x0303: R16(CX) = 0xF000; R16(DX) = 0xFFF0; return 1;     /* a way back from real mode, for Ctrl-C: nobody takes it */
    case 0x0304: return 1;
    case 0x0400: R16(AX) = 0x005A; R16(BX) = 5; R8L(CX) = 3; R16(DX) = 0x0870; return 1;
    case 0x0500: { u32 a = R.base[ES] + R.r[DI], n = heaptop < hightop ? hightop - heaptop : 0; for (int k = 0; k < 12; k++) wd(a + 4 * k, 0xFFFFFFFF); wd(a, n); wd(a + 4, n >> 12); wd(a + 8, n >> 12); wd(a + 16, memtop >> 12); wd(a + 20, n >> 12); wd(a + 24, memtop >> 12); return 1; }
    case 0x0501: { u32 n = ((u32)R16(BX) << 16 | R16(CX)) + 0xFFF & ~0xFFFu; if (heaptop + n > hightop || nblk == 4096) { R.cf = 1; R16(AX) = 0x8013; return 1; }
        blk[nblk].at = heaptop; blk[nblk].size = n; R16(BX) = heaptop >> 16; R16(CX) = (u16)heaptop; R16(SI) = 0; R16(DI) = ++nblk; heaptop += n; return 1; }
    case 0x0502: { u32 k = R16(DI); if (k && k == (u32)nblk) { heaptop = blk[--nblk].at; } return 1; }
    case 0x0600: case 0x0601: return 1;
    case 0x0800: R.cf = 1; return 1;
    }
    fail("DPMI function %04x at %x", f, R.at); return 1;
}

/* ---- BIOS and mouse -------------------------------------------------------------- */
u32 bank_sets;
static int int10(void) {
    switch (R16(AX)) {
    case 0x4F00: { u32 a = R.base[ES] + R16(DI); memcpy(mem + a, "VESA", 4); ww(a + 4, 0x0102); wd(a + 6, 0); wd(a + 10, 0); wd(a + 14, 0); ww(a + 18, VRAMSIZE >> 16); R16(AX) = 0x4F; return 1; }
    case 0x4F01: { u32 a = R.base[ES] + R16(DI); if ((R16(CX) & 0x1FF) != 0x101) { R16(AX) = 0x14F; return 1; }
        for (int k = 0; k < 256; k++) wb(a + k, 0);
        ww(a, 0x1B); wb(a + 2, 7); wb(a + 3, 0); ww(a + 4, 64); ww(a + 6, 64); ww(a + 8, 0xA000); ww(a + 16, 640); ww(a + 18, 640); ww(a + 20, 480);
        wb(a + 22, 8); wb(a + 23, 16); wb(a + 24, 1); wb(a + 25, 8); wb(a + 26, 1); wb(a + 27, 4); wb(a + 30, 1); R16(AX) = 0x4F; return 1; }
    case 0x4F02: vmode = R16(BX); bank = 0; memset(vram, 0, sizeof vram); if (dirty_on) for (u32 k = 0; k < 307200; k++) dirt(MEMSIZE + k); if (logging) printf("VESA mode %x\n", vmode); R16(AX) = 0x4F; return 1;
    case 0x4F03: R16(BX) = vmode; R16(AX) = 0x4F; return 1;
    case 0x4F05: if (R8H(BX) == 0) { bank = R16(DX) & 15; bank_sets++; } else R16(DX) = bank; R16(AX) = 0x4F; return 1;
    }
    switch (R8H(AX)) {
    case 0x00: vmode = R8L(AX) & 0x7F; if (logging) printf("mode %x\n", vmode); return 1;
    case 0x0F: R16(AX) = 80 << 8 | (vmode & 0x7F); R8H(BX) = 0; return 1;
    case 0x01: case 0x02: case 0x05: case 0x0E: return 1;
    case 0x03: R16(DX) = 0; R16(CX) = 0x0607; return 1;
    case 0x10: if (R8L(AX) == 0x10) { u8 *q = dac + 3 * R8L(BX); q[0] = R8H(DX) & 63; q[1] = R8H(CX) & 63; q[2] = R8L(CX) & 63; }
        else if (R8L(AX) == 0x12) for (u32 k = 0, n = R16(CX) * 3u, a = R.base[ES] + R.r[DX]; k < n; k++) dac[(R8L(BX) * 3u + k) % 768] = rb(a + k) & 63;
        return 1;
    case 0x1A: R8L(AX) = 0x1A; R16(BX) = 8; return 1;
    case 0x12: case 0x6F: case 0x70: case 0x5F: case 0x1B: case 0x11: case 0x0B: return 1;      /* asks for some maker's card: not this one */
    }
    fail("INT 10h ax=%04x at %x", R16(AX), R.at); return 1;
}
static int int33(void) {
    mouse_calls++;
    if (logging > 1 && R16(AX) != 3) printf("mouse %x bx=%x cx=%x dx=%x at %x\n", R16(AX), R16(BX), R16(CX), R16(DX), R.at);
    switch (R16(AX)) {
    case 0: R16(AX) = 0xFFFF; R16(BX) = 2; m_x0 = m_y0 = 0; m_x1 = 639; m_y1 = 199; return 1;
    case 1: case 2: case 0x0F: case 0x13: case 0x1A: return 1;
    case 3: R16(BX) = mbut; R16(CX) = mx; R16(DX) = my; return 1;
    case 4: mx = clampi(R16(CX), m_x0, m_x1); my = clampi(R16(DX), m_y0, m_y1); return 1;
    case 7: m_x0 = R16(CX); m_x1 = R16(DX); mx = clampi(mx, m_x0, m_x1); return 1;
    case 8: m_y0 = R16(CX); m_y1 = R16(DX); my = clampi(my, m_y0, m_y1); return 1;
    case 0x0C: m_mask = R16(CX); return 1;
    case 0x21: R16(AX) = 0xFFFF; R16(BX) = 2; return 1;
    }
    fail("mouse function %x at %x", R16(AX), R.at); return 1;
}
struct { u32 at, n, ax; u64 count; } asked[4096]; u32 nasked, ask_on;     /* what the program asks for, and where */
static void ask(int n) {
    u32 ax = n == 0x21 ? R16(AX) & 0xFF00 : R16(AX);
    if (n == 0x21 && (ax == 0x4400 || ax == 0x4200)) ax = R16(AX);
    for (u32 k = 0; k < nasked; k++) if (asked[k].at == R.at && asked[k].n == (u32)n && asked[k].ax == ax) { asked[k].count++; return; }
    if (nasked < 4096) { asked[nasked].at = R.at; asked[nasked].n = n; asked[nasked].ax = ax; asked[nasked++].count = 1; }
}
int dos_int(int n) {
    if (ask_on) ask(n);
    switch (n) {
    case 0x08: wd(0x46C, rd(0x46C) + 1); inservice &= ~1; next_event = 0; return 1;
    case 0x10: return int10();
    case 0x11: R16(AX) = 0x4021; return 1; case 0x12: R16(AX) = 640; return 1;
    case 0x16: { int f = R8H(AX) & 0xEF; if (f == 1) { key_calls++; R.zf = kq_r == kq_w; if (!R.zf) R16(AX) = kq[kq_r]; } else if (f == 0) { if (kq_r == kq_w) { R.ip -= 2; R.count += 1000; } else R16(AX) = kq[kq_r++]; } else if (f == 2) R8L(AX) = 0; else fail("INT 16h ax=%04x at %x", R16(AX), R.at); return 1; }
    case 0x1A: { u32 t = (u32)(seconds() * 18.2065) + 786520; if (R8H(AX) == 0) { R16(CX) = t >> 16; R16(DX) = (u16)t; R8L(AX) = 0; } R.cf = 0; return 1; }
    case 0x21: return int21();
    case 0x31: return int31();
    case 0x33: return int33();
    case 0x1B: case 0x1C: case 0x23: case 0x24: case 0x2F: return 1;
    }
    fail("INT %02x eax=%x at %x", n, R.r[AX], R.at); return 1;
}

/* ---- loading --------------------------------------------------------------------- */
/* image: both objects with their fixups applied for CODE and DATA (image.py) */
int pc_load(const char *dir, const u8 *code, u32 ncode, const u8 *data, u32 ndata, u32 vdata, u32 entry, u32 stack, const char *args) {
    cpu_init();
    memset(mem, 0, sizeof mem);
    for (int k = 0; k < 64; k++) if (fh[k].f) fclose(fh[k].f);
    memset(fh, 0, sizeof fh); memset(vram, 0, sizeof vram); memset(dac, 0, sizeof dac);
    pending = inservice = evi = evn = kq_r = kq_w = 0; k_second = -1; divisor = 65536; t_next = 0; next_event = 0; tick_count = 0;
    mx = 320 * 8; my = 240 * 8; mbut = 0; m_mask = 0; mouse_calls = key_calls = 0; vmode = 3; bank = 0; nopens = 0; dac_writes = 0; irq_hold = 0; nsel = 0; nblk = 0;
    sb_n = sb_npcm = opl_n = served = 0; opl_i = opl_t = 0; sb_rst = sb_nq = sb_np = sb_tc = dma_ff = 0; sb_done = sb_left = 0; sb_busy = 0;
    snprintf(root, sizeof root, "%s", dir); strcpy(cwd, "PG/EXE");
    memcpy(mem + CODE, code, ncode); memcpy(mem + DATA, data, ndata);
    for (int k = 0; k < 256; k++) { u8 *b = mem + STUBS + k * 4; b[0] = 0xCD; b[1] = k; b[2] = 0xCF; ivt[k].sel = SEL_CS; ivt[k].off = STUBS + k * 4; }
    for (int k = 0; k < 256; k++) wd(k * 4, 0xF0000000u | k * 4);
    mem[0x449] = 3; ww(0x413, 640); ww(0x463, 0x3D4); ww(0x44A, 80); ww(0x44C, 4096); mem[0x484] = 24; ww(0x485, 16); mem[0x487] = 0x60; mem[0x488] = 9; mem[0x489] = 0x11; mem[0x48A] = 8;
    const char e[] = "COMSPEC=C:\\COMMAND.COM\0PATH=C:\\DOS\0\0\1\0C:\\PG\\EXE\\PANZER.EXE"; memcpy(mem + ENV, e, sizeof e);
    selbase[SEL_PSP >> 3] = PSP; selbase[SEL_ENV >> 3] = ENV;
    mem[PSP] = 0xCD; mem[PSP + 1] = 0x20; *(u16 *)(mem + PSP + 0x2C) = SEL_ENV;
    mem[PSP + 0x80] = (u8)strlen(args); memcpy(mem + PSP + 0x81, args, strlen(args)); mem[PSP + 0x81 + strlen(args)] = 13;
    dta = PSP + 0x80; lowtop = DOSLOW;
    heaptop = (DATA + vdata + 0xFFF) & ~0xFFFu; hightop = memtop;
    setseg(CS, SEL_CS); setseg(SS, SEL_DS); setseg(DS, SEL_DS); setseg(ES, SEL_PSP); setseg(FS, 0); setseg(GS, 0);
    R.ip = entry; R.r[SP] = stack; R.intf = 1;
    return 0;
}

int files_open(void) { int n = 0; for (int k = 0; k < 64; k++) n += fh[k].f != 0; return n; }
#define P(x) {&x, sizeof x}
struct part hw_state[] = {P(ips), P(next_event), P(vram), P(dac), P(bank), P(dac_r), P(dac_w), P(dac_c), P(dac_rc), P(vmode), P(selbase), P(nsel),
    P(t_next), P(divisor), P(pending), P(inservice), P(tick_count), P(evq), P(evn), P(evi), P(kq), P(kq_r), P(kq_w), P(k_second),
    P(mx), P(my), P(mbut), P(m_x0), P(m_x1), P(m_y0), P(m_y1), P(m_mask), P(pit_w), P(pit_v), P(lowtop), P(hightop), P(heaptop), P(blk), P(nblk),
    P(cwd), P(dta), P(found), P(nfound), P(sb_done), P(sb_left), P(sb_rst), P(sb_q), P(sb_nq), P(sb_cmd), P(sb_par), P(sb_np), P(sb_tc), P(sb_busy),
    P(dma_ff), P(dma_page), P(dma_addr), P(dma_cnt), P(opl_i), P(opl_t), P(opl_start), {0, 0}};
