/* What Z_TIE__.EXE meets around the processor: DOS with DOS/4GW, BIOS, VGA in mode 13h,
 * timer, keyboard, mouse, a CD drive.  Time is counted in instructions, so a run repeats
 * exactly.  Target artefact: no DOS counterpart. */
#include "pc.h"
#include <ctype.h>
#include <direct.h>
#include <dirent.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#define R16(n) (*(u16 *)&R.r[n])
#define L8(n) (*(u8 *)&R.r[n])
#define H8(n) (((u8 *)&R.r[n])[1])

double ips = 25e6;                              /* instructions a second: DOSBox at 25,000 cycles */
u64 next_event;
int logging;                                    /* 1: files, memory; 2: every call */
u32 svc[4096][3]; int nsvc;                     /* which services were asked for: number << 16 | ax, where, how often */
void served_at(u32 what, u32 at) {
    int k; for (k = 0; k < nsvc && (svc[k][0] != what || svc[k][1] != at); k++);
    if (k == nsvc) { if (nsvc == 4096) return; nsvc++; svc[k][0] = what; svc[k][1] = at; svc[k][2] = 0; }
    svc[k][2]++;
}
static void served(u32 what) { served_at(what, R.at); }

/* ---- segments: everything is flat but these ------------------------------------- */
enum { SEL_CODE = 0x160, SEL_DATA = 0x168, SEL_PSP = 0x24, SEL_ENV = 0x2C, SEL_FLAT = 0x20 };
static u32 sel_base[0x10000 >> 3]; static u16 next_sel = 0x400;
u32 seg_base(u16 s) { return sel_base[s >> 3]; }
static u16 new_sel(u32 base) { u16 s = next_sel; next_sel += 8; sel_base[s >> 3] = base; return s | 7; }

/* ---- time and interrupts ---------------------------------------------------------- */
u32 vector[256][2];                             /* selector, offset */
static double t_next; static u32 divisor = 65536;
static int pending, inservice, pic_ask;
u32 tick_count;                                 /* timer interrupts raised */
int manual_time, irq_hold, irq_held;             /* all of them wait; these lines wait */
static double seconds(void) { return R.count / ips; }
int irq_pending(void) {
    int p = pending & ~irq_held;
    if (!p || irq_hold) return -1;
    for (int k = 0; k < 8; k++) {
        if (inservice >> k & 1) return -1;
        if (p >> k & 1) { pending &= ~(1 << k); inservice |= 1 << k; return 8 + k; }
    }
    return -1;
}
typedef struct { u64 when; int kind, a, b, c; } Ev;     /* 0: scancode, 1: mouse at a, b with buttons c, 2: moved by a, b, 3: buttons */
static Ev evq[65536]; static int evn, evi;
static u8 kbd_data, kbd_q[256], kq_r, kq_w, kbd_full;
int mx = 160, my = 100, mbut, mdx, mdy;
static u32 m_mask, m_handler; int joy_on, joy_x, joy_y, joy_b;
void pc_event(u64 when, int kind, int a, int b, int c) {
    if (evi == evn) evi = evn = 0;
    if (evn < 65536) evq[evn++] = (Ev){when, kind, a, b, c};
    next_event = 0;
}
static void kbd_feed(void) { if (!kbd_full && kq_r != kq_w) { kbd_data = kbd_q[kq_r++]; kbd_full = 1; pending |= 2; } }
static double sb_done; static void sb_due(void);
void hw_poll(void) {
    double period = ips * divisor / 1193182.0;
    if (!manual_time) while (R.count >= t_next) { pending |= 1; tick_count++; t_next += period; if (t_next < R.count) t_next = R.count + period; }
    while (evi < evn && evq[evi].when <= R.count) {
        Ev *e = &evq[evi++];
        if (e->kind == 0) kbd_q[kq_w++] = e->a;
        else if (e->kind == 1) { mdx += e->a - mx; mdy += e->b - my; mx = e->a; my = e->b; mbut = e->c; }
        else if (e->kind == 2) { mdx += e->a; mdy += e->b; }
        else if (e->kind == 3) mbut = e->a;
    }
    kbd_feed();
    if (sb_done && R.count >= sb_done) sb_due();
    u64 n = manual_time ? R.count + 100000 : (u64)t_next + 1;
    if (sb_done && sb_done + 1 < n) n = (u64)sb_done + 1;
    if (evi < evn && evq[evi].when < n) n = evq[evi].when;
    if (kq_r != kq_w && n > R.count + 2000) n = R.count + 2000;
    next_event = n;
}
void pc_tick(void) { pending |= 1; tick_count++; }
int irq_waits(void) { return pending; }

/* ---- the sound card, if the harness wants one: an Ad Lib and a Sound Blaster at 220h, IRQ 7, DMA channel 1 ----
 * sb_ver: its version, 1 or 2 (blocks that repeat by themselves), 3 a Pro (two channels). */
typedef struct { u64 count; u32 rate, addr, len, at, tick; } Pcm;       /* rate: bytes a second; bit 31: two channels */
Pcm sb_log[1 << 18]; u32 sb_n; u8 sb_pcm[1 << 26]; u32 sb_npcm;         /* the blocks it played, and their bytes */
u64 opl_when[1 << 20]; u32 opl_tick[1 << 20]; u16 opl_log[1 << 20]; u32 opl_n;  /* register << 8 | value */
int sound_on, sb_ver = 2; static u8 opl_i, opl_t; static double opl_start;
static u8 sb_rst, sb_q[4], sb_nq, sb_cmd, sb_par[2], sb_np, sb_tc, sb_auto, sb_mix[256], sb_mi, dma_ff, dma_page, dma_mode; static u16 dma_addr, dma_cnt, sb_block;
static u32 sb_at, sb_len; static double sb_left, sb_began;
static u32 sb_rate(void) { return 1000000 / (256 - sb_tc); }
static void sb_start(u32 len) {
    u32 rate = sb_rate(), a = dma_page << 16 | dma_addr;
    sb_began = R.count; sb_len = len; sb_done = R.count + ips * len / rate; sb_left = 0; next_event = 0;
    if (sb_n < 1 << 18) sb_log[sb_n++] = (Pcm){R.count, rate | (sb_ver == 3 && sb_mix[0x0E] & 2 ? 0x80000000u : 0), a + sb_at, len, sb_npcm, tick_count};
    for (u32 k = 0; k < len; k++) { if (sb_npcm < sizeof sb_pcm) sb_pcm[sb_npcm++] = mem[(a + sb_at) & 0xFFFFFF]; if (++sb_at > dma_cnt) sb_at = 0; }
}
static void sb_due(void) { sb_done = 0; pending |= 1 << 7; if (sb_auto) sb_start(sb_block + 1); }
static void sb_put(u8 v) {
    static const u8 need[16] = {[0x1] = 2, [0x4] = 1, [0x8] = 2, [0xE] = 0};
    if (sb_np) { sb_par[--sb_np] = v; if (sb_np) return; }
    else { sb_cmd = v; sb_np = v == 0x10 || v == 0xE0 || v == 0xE2 || v == 0xE4 ? 1 : v == 0x48 ? 2 : v == 0x1C ? 0 : need[v >> 4]; if (sb_np) return; }
    u16 two = sb_par[1] | sb_par[0] << 8;
    switch (sb_cmd) {
    case 0x10: return;
    case 0x40: sb_tc = sb_par[0]; return;
    case 0x14: sb_auto = 0; sb_start(two + 1); return;
    case 0x48: sb_block = two; return;
    case 0x1C: case 0x90: sb_auto = 1; sb_start(sb_block + 1); return;
    case 0x91: sb_auto = 0; sb_start(sb_block + 1); return;
    case 0xD0: if (sb_done) { sb_left = sb_done - R.count; sb_done = 0; } return;
    case 0xD4: if (sb_left) { sb_done = R.count + sb_left; sb_left = 0; next_event = 0; } return;
    case 0xDA: sb_auto = 0; return;
    case 0xD1: case 0xD3: return;
    case 0xE0: sb_nq = 1; sb_q[0] = ~sb_par[0]; return;
    case 0xE1: sb_nq = 2; sb_q[1] = sb_ver; sb_q[0] = sb_ver > 1; return;
    case 0xF2: pending |= 1 << 7; next_event = 0; return;
    }
    fail("SB command %02x at %x", sb_cmd, R.at);
}
static u8 opl_status(void) {
    double t = seconds() - opl_start; u8 v = 6;
    if (opl_t & 1 && !(opl_t & 0x40) && t > 80e-6) v |= 0xC0;
    if (opl_t & 2 && !(opl_t & 0x20) && t > 320e-6) v |= 0xA0;
    return v;
}
static void opl_put(u8 v) {
    if (opl_i == 4) { if (v & 0x80) opl_t = 0; else { opl_t = v; opl_start = seconds(); } }
    if (opl_n < 1 << 20) { opl_when[opl_n] = R.count; opl_tick[opl_n] = tick_count; opl_log[opl_n++] = opl_i << 8 | v; }
}
/* 1: the port is the card's */
static int card_in(u16 p, u8 *v) {
    u32 gone = sb_done ? (u32)((R.count - sb_began) * sb_rate() / ips) : 0;
    u32 now = (sb_at + dma_cnt + 1 - sb_len + gone) % (dma_cnt + 1u);
    switch (p) {
    case 0x388: case 0x228: case 0x220: *v = opl_status(); return 1;
    case 0x389: case 0x229: case 0x221: *v = 0; return 1;
    case 0x225: *v = sb_mix[sb_mi]; return 1;
    case 0x224: *v = sb_mi; return 1;
    case 0x226: case 0x227: *v = 0xFF; return 1;
    case 0x22A: *v = sb_nq ? sb_q[--sb_nq] : 0xFF; return 1;
    case 0x22C: *v = 0x7F; return 1;
    case 0x22E: case 0x22F: *v = sb_nq ? 0xFF : 0x7F; return 1;
    case 0x02: { u16 a = dma_addr + now; *v = dma_ff ? a >> 8 : a; dma_ff ^= 1; return 1; }
    case 0x03: { u16 a = dma_cnt - now; *v = dma_ff ? a >> 8 : a; dma_ff ^= 1; return 1; }
    case 0x08: *v = 0; return 1;
    }
    return 0;
}
static int card_out(u16 p, u8 v) {
    switch (p) {
    case 0x226: if (v) sb_rst = 1; else if (sb_rst) { sb_rst = 0; sb_nq = 1; sb_q[0] = 0xAA; sb_np = 0; sb_done = sb_left = 0; sb_auto = 0; } return 1;
    case 0x22C: sb_put(v); return 1;
    case 0x224: sb_mi = v; return 1;
    case 0x225: sb_mix[sb_mi] = v; return 1;
    case 0x0A: return 1;
    case 0x0B: dma_mode = v; return 1;
    case 0x0C: dma_ff = 0; return 1;
    case 0x02: dma_addr = dma_ff ? (dma_addr & 0xFF) | v << 8 : (dma_addr & 0xFF00) | v; dma_ff ^= 1; sb_at = 0; return 1;
    case 0x03: dma_cnt = dma_ff ? (dma_cnt & 0xFF) | v << 8 : (dma_cnt & 0xFF00) | v; dma_ff ^= 1; sb_at = 0; return 1;
    case 0x83: dma_page = v; return 1;
    case 0x388: case 0x228: case 0x220: opl_i = v; return 1;
    case 0x389: case 0x229: case 0x221: opl_put(v); return 1;
    }
    return 0;
}

/* ---- VGA: mode 13h is plain memory at A0000 ---------------------------------------- */
u8 dac[768]; int vmode = 3; u32 dac_writes, retraces;
static u8 seq_i, seq[8], gfx_i, gfx[16], crtc_i, crtc[32], attr_i, attr[32], attr_ff, dac_r, dac_w, dac_c, dac_rc, misc = 0x63;
/* VESA, if the harness wants a card that has it: mode 101h, 640 x 480 with 256 colours, through a window of
 * 64 KB at A0000.  What the other banks hold is in vram; the window's own bank is in mem.  With vesa_on = 2
 * the whole picture lies in memory from A0000 on, 640 bytes a line, for the program that lock.py has patched. */
u8 vram[0x100000]; int vesa_on, vesa, bank, pitch = 640;
static void vesa_bank(int b) {
    b &= 15; if (b == bank || vesa_on == 2) return;
    memcpy(vram + (bank << 16), mem + 0xA0000, 0x10000); bank = b;
    memcpy(mem + 0xA0000, vram + (bank << 16), 0x10000); dirt_range(0xA0000, 0x10000);
}
const u8 *vesa_page(void) { if (vesa_on == 2) return mem + 0xA0000; memcpy(vram + (bank << 16), mem + 0xA0000, 0x10000); return vram; }
static void vga_mode(int m) { vesa = 0; vmode = m & 0x7F; if (!(m & 0x80)) { memset(mem + 0xA0000, 0, 0x20000); dirt_range(0xA0000, 0x10000); } }
static u8 status1(void) {                       /* 449 lines at 70.086 Hz */
    double f = seconds() * 70.0863; f -= (u64)f;
    double line = f * 449, h = line - (int)line; attr_ff = 0;
    return (line >= 412 && line < 414 ? 8 : 0) | (line >= 400 || h > 0.8 ? 1 : 0);
}
static double joy_t;                            /* when the joystick's monoflops were started */
static int speaker;
u8 port_in(u16 p) {
    served(0x2000000 | p);
    if (sound_on) { u8 v; if (card_in(p, &v)) return v; }
    switch (p) {
    case 0x20: return pic_ask ? inservice : 0;                                 /* an IRQ 7 that is none is not in service: the sound driver looks */
    case 0x21: case 0xA0: case 0xA1: return 0;
    case 0x40: return (u8)(R.count * 1193182 / (u64)ips);
    case 0x42: return (u8)(0 - R.count * 1193182 / (u64)ips);
    case 0x60: { u8 v = kbd_data; kbd_full = 0; if (kq_r != kq_w) next_event = 0; return v; }
    case 0x61: return speaker;
    case 0x64: return kbd_full ? 1 : 0;
    case 0x201: { if (!joy_on) return 0xFF; double us = (seconds() - joy_t) * 1e6; return 0xF0 & ~(joy_b << 4) | (us < 24.2 + 11 * joy_x) | (us < 24.2 + 11 * joy_y) << 1; }
    case 0x3C1: return attr[attr_i & 31]; case 0x3C0: return attr_i; case 0x3CC: return misc;
    case 0x3C4: return seq_i; case 0x3C5: return seq[seq_i & 7];
    case 0x3C7: return 0; case 0x3C8: return dac_w;
    case 0x3C9: { u8 v = dac[dac_r * 3 + dac_rc]; if (++dac_rc == 3) { dac_rc = 0; dac_r++; } return v; }
    case 0x3CE: return gfx_i; case 0x3CF: return gfx[gfx_i & 15];
    case 0x3D4: return crtc_i; case 0x3D5: return crtc[crtc_i & 31];
    case 0x3DA: retraces++; return status1();
    }
    fail("port %x read at %x", p, R.at);
    return 0xFF;
}
void port_out(u16 p, u8 v) {
    static u8 pit_w; static u16 pit_v; served(0x3000000 | p);
    if (sound_on && card_out(p, v)) return;
    switch (p) {
    case 0x20: if (v & 8) pic_ask = (v & 3) == 3; else inservice &= inservice - 1; next_event = 0; return;
    case 0x21: case 0xA0: case 0xA1: return;
    case 0x43: if ((v & 0xC0) == 0) pit_w = 0; return;
    case 0x40: if (!pit_w) { pit_v = v; pit_w = 1; } else { pit_v |= v << 8; pit_w = 0; divisor = pit_v ? pit_v : 65536; t_next = R.count + ips * divisor / 1193182.0; next_event = 0; } return;
    case 0x42: return;
    case 0x61: speaker = v; return;
    case 0x201: joy_t = seconds(); return;
    case 0x3C0: if (!attr_ff) attr_i = v; else attr[attr_i & 31] = v; attr_ff ^= 1; return;
    case 0x3C2: misc = v; return;
    case 0x3C4: seq_i = v; return; case 0x3C5: seq[seq_i & 7] = v; return;
    case 0x3C6: return;
    case 0x3C7: dac_r = v; dac_rc = 0; return; case 0x3C8: dac_w = v; dac_c = 0; return;
    case 0x3C9: dac[dac_w * 3 + dac_c] = v & 63; dac_writes++; if (++dac_c == 3) { dac_c = 0; dac_w++; } return;
    case 0x3CE: gfx_i = v; return; case 0x3CF: gfx[gfx_i & 15] = v; return;
    case 0x3D4: crtc_i = v; return; case 0x3D5: crtc[crtc_i & 31] = v; if (vesa && (crtc_i & 31) == 0x13) pitch = v * 8; return;
    }
    fail("port %x written with %x at %x", p, v, R.at);
}

/* ---- keyboard: what the BIOS makes of the codes ------------------------------------- */
static const char plain[] = "\0\33" "1234567890-=\b\tqwertyuiop[]\r\0asdfghjkl;'`\0\\zxcvbnm,./\0*\0 ";
static const char shifted[] = "\0\33" "!@#$%^&*()_+\b\0QWERTYUIOP{}\r\0ASDFGHJKL:\"~\0|ZXCVBNM<>?\0*\0 ";
static void w8(u32 a, u8 v) { mem[a] = v; dirt_range(a, 1); }
/* the BIOS's ring at 40:1E, which programs also look into themselves */
static void w16(u32 a, u16 v) { memcpy(mem + a, &v, 2); dirt_range(a, 2); }
static int key_there(void) { return *(u16 *)(mem + 0x41A) != *(u16 *)(mem + 0x41C); }
static u16 key_next(void) { return *(u16 *)(mem + 0x400 + *(u16 *)(mem + 0x41A)); }
static u16 key_take(void) { u16 h = *(u16 *)(mem + 0x41A), v = key_next(); w16(0x41A, h < 0x3C ? h + 2 : 0x1E); return v; }
static void key_put(u16 v) { u16 t = *(u16 *)(mem + 0x41C), n = t < 0x3C ? t + 2 : 0x1E; if (n == *(u16 *)(mem + 0x41A)) return; w16(0x400 + t, v); w16(0x41C, n); }
static void bios_key(void) {
    u8 c = port_in(0x60), s = c & 0x7F; int up = c >> 7; static int ext;
    if (c == 0xE0) { ext = 1; return; }
    int bit = s == 0x2A ? 2 : s == 0x36 ? 1 : s == 0x1D ? 4 : s == 0x38 ? 8 : 0;
    if (bit) { w8(0x417, up ? mem[0x417] & ~bit : mem[0x417] | bit); ext = 0; return; }
    if (!up) {
        int f = mem[0x417], a = 0;
        if (s < sizeof plain - 1) a = (f & 3 ? shifted : plain)[s];
        if (s >= 0x47 && s <= 0x53 && !ext) { static const char pad[] = "789-456+1230."; if (f & 3) a = pad[s - 0x47]; }
        if (f & 4) a = a >= 'a' && a <= 'z' ? a - 96 : 0;
        if (f & 8) a = 0;
        int sc = s;
        if (s >= 0x3B && s <= 0x44) sc = f & 8 ? s + 45 : f & 4 ? s + 35 : f & 3 ? s + 25 : s;
        if (f & 8 && s >= 2 && s <= 13) sc = s + 118;
        key_put(sc << 8 | (u8)a);
    }
    ext = 0;
}

/* ---- DOS ------------------------------------------------------------------------ */
static char root[2][260], cwd[2][128]; static int drive;        /* C: and D: */
typedef struct { FILE *f; int dev; char name[80]; } Fh;
static Fh fh[64];
static u32 dta; static u8 half;                 /* a function key's second half */
static u32 heap = HEAP0; static struct { u32 at, n; } blocks[4096]; static int nblocks;
static u32 lowmem = LOWMEM, lowblock;
u32 heap_top(void) { return heap; }
static void str(char *d, u32 a, int n) { int k; for (k = 0; k < n - 1 && a + k < MEMSIZE && (d[k] = mem[a + k]); k++); d[k] = 0; }
static void put(u32 a, const void *p, u32 n) { if (a >= MEMSIZE || n > MEMSIZE - a) { fail("DOS writes to %x+%x", a, n); return; } memcpy(mem + a, p, n); dirt_range(a, n); }
static void hostpath(char *d, const char *p) {
    char t[256]; int n = 0, dr = drive;
    if (p[0] && p[1] == ':') { dr = toupper((u8)*p) - 'C'; p += 2; }
    if (dr < 0 || dr > 1) { sprintf(d, "?"); return; }
    if (*p == '\\' || *p == '/') p++; else if (cwd[dr][0]) n = sprintf(t, "%s/", cwd[dr]);
    while (*p && n < 250) { t[n++] = *p == '\\' ? '/' : *p; p++; }
    while (n && (t[n - 1] == '/' || t[n - 1] == '.')) n--;
    t[n] = 0;
    sprintf(d, "%s/%s", root[dr], t);
}
static void cferr(int e) { R.cf = 1; R16(EAX) = e; }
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
static struct { char name[14]; u32 size; u8 at; } found[1024]; static int nfound;
static int cmpf(const void *a, const void *b) { return strcmp(a, b); }
static void findnext(int k) {
    u8 b[43] = {0};
    if (k >= nfound) { cferr(18); return; }
    b[0x0D] = k; b[0x0E] = k >> 8; b[0x15] = found[k].at; b[0x17] = 0x60; b[0x18] = 0x21; b[0x19] = 0x1A;
    memcpy(b + 0x1A, &found[k].size, 4); memcpy(b + 0x1E, found[k].name, 13);
    put(dta, b, 43); R.cf = 0; R16(EAX) = 0;
}
static void findfirst(const char *p, int attrs) {
    char h[400]; hostpath(h, p);
    char *s = strrchr(h, '/'); if (!s) { cferr(3); return; }
    char pat[64]; snprintf(pat, sizeof pat, "%s", s + 1); *s = 0;
    DIR *d = opendir(h); nfound = 0;
    if (!d) { cferr(3); return; }
    struct dirent *e;
    while ((e = readdir(d))) {
        if (e->d_name[0] == '.' || strlen(e->d_name) > 12 || !match(pat, e->d_name) || nfound >= 1024) continue;
        char q[700]; struct stat st; snprintf(q, sizeof q, "%s/%s", h, e->d_name); stat(q, &st);
        int dir = S_ISDIR(st.st_mode); if (dir && !(attrs & 16)) continue;
        memset(found[nfound].name, 0, 14); for (int k = 0; e->d_name[k]; k++) found[nfound].name[k] = toupper((u8)e->d_name[k]);
        found[nfound].size = dir ? 0 : (u32)st.st_size; found[nfound].at = dir ? 16 : 32; nfound++;
    }
    closedir(d); qsort(found, nfound, sizeof found[0], cmpf);
    findnext(0);
}
static void clock_now(int *h, int *m, int *s, int *c) { double t = 12 * 3600 + seconds(); *h = (int)(t / 3600) % 24; *m = (int)(t / 60) % 60; *s = (int)t % 60; *c = (int)((t - (int)t) * 100); }
static void openfile(const char *p, const char *mode, int create) {
    int h; for (h = 5; h < 64 && (fh[h].f || fh[h].dev); h++);
    char q[400]; const char *b = strrchr(p, '\\'); b = b ? b + 1 : p;
    if (h == 64) { cferr(4); return; }
    snprintf(fh[h].name, sizeof fh[h].name, "%s", p);
    if (!_stricmp(b, "NUL") || !_stricmp(b, "CON")) { fh[h].dev = 1; R.cf = 0; R.r[EAX] = h; return; }
    hostpath(q, p);
    struct stat st; if (!create && (stat(q, &st) || S_ISDIR(st.st_mode))) { if (logging) printf("open %s: not there\n", p); cferr(2); return; }
    fh[h].f = fopen(q, mode); if (!fh[h].f) { cferr(create ? 3 : 5); return; }
    if (logging) printf("open %s -> %d at %x\n", p, h, R.at);
    R.cf = 0; R.r[EAX] = h;
}
static void int21(void) {
    int f = H8(EAX); char p[256], q[400], q2[400]; Fh *h = &fh[R16(EBX) & 63]; u32 dx = R.r[EDX];
    if (logging > 1) printf("DOS ax=%04x bx=%04x cx=%x dx=%x at %x\n", R16(EAX), R16(EBX), R.r[ECX], dx, R.at);
    switch (f) {
    case 0x02: fputc(L8(EDX), stdout); return;
    case 0x06: if (L8(EDX) != 0xFF) { fputc(L8(EDX), stdout); return; } R.zf = !key_there() && !half; if (R.zf) { L8(EAX) = 0; return; }   /* fall through */
    case 0x01: case 0x07: case 0x08:
        if (half) { L8(EAX) = half; half = 0; return; }
        if (!key_there()) { R.ip = R.at; R.intf = 1; return; }        /* waits: the instruction again */
        { u16 k = key_take(); L8(EAX) = (u8)k; if (!L8(EAX)) half = k >> 8; return; }
    case 0x09: for (u32 a = dx; a < MEMSIZE && mem[a] != '$'; a++) fputc(mem[a], stdout); return;
    case 0x0B: L8(EAX) = key_there() || half ? 0xFF : 0; return;
    case 0x0E: if (L8(EDX) == 2 || L8(EDX) == 3) drive = L8(EDX) - 2; L8(EAX) = 26; return;
    case 0x19: L8(EAX) = drive + 2; return;
    case 0x1A: dta = dx; return;
    case 0x25: vector[L8(EAX)][0] = R.s[DS]; vector[L8(EAX)][1] = dx; return;
    case 0x2A: R16(ECX) = 1994; R16(EDX) = 0x0712; L8(EAX) = 2; return;
    case 0x2C: { int a, b, c, d; clock_now(&a, &b, &c, &d); R16(ECX) = a << 8 | b; R16(EDX) = c << 8 | d; return; }
    case 0x2F: R.r[EBX] = dta; R.s[ES] = SEL_FLAT; R.sb[ES] = 0; return;
    case 0x30: R.r[EAX] = 0x0005; R16(EBX) = R16(ECX) = 0; return;
    case 0x33: if (L8(EAX) == 0) L8(EDX) = 0; return;
    case 0x35: R.r[EBX] = vector[L8(EAX)][1]; R.s[ES] = vector[L8(EAX)][0]; R.sb[ES] = 0; return;
    case 0x36: R16(EAX) = 32; R16(EBX) = 20000; R16(ECX) = 512; R16(EDX) = 40000; return;
    case 0x37: L8(EAX) = 0; L8(EDX) = '/'; return;
    case 0x39: str(p, dx, 256); hostpath(q, p); if (_mkdir(q)) cferr(5); else R.cf = 0; return;
    case 0x3A: str(p, dx, 256); hostpath(q, p); if (_rmdir(q)) cferr(5); else R.cf = 0; return;
    case 0x3B: { str(p, dx, 256); hostpath(q, p); struct stat st; if (stat(q, &st) || !S_ISDIR(st.st_mode)) { cferr(3); return; }
        int dr = p[0] && p[1] == ':' ? toupper((u8)p[0]) - 'C' : drive; const char *t = q + strlen(root[dr]); strcpy(cwd[dr], *t ? t + 1 : t); R.cf = 0; return; }
    case 0x3C: str(p, dx, 256); openfile(p, "w+b", 1); return;
    case 0x3D: str(p, dx, 256); openfile(p, L8(EAX) & 3 ? "r+b" : "rb", 0); return;
    case 0x3E: if (h->f) fclose(h->f); memset(h, 0, sizeof *h); R.cf = 0; return;
    case 0x3F: {
        if (!h->f) { if (h->dev || R16(EBX) < 5) { R.r[EAX] = 0; R.cf = 0; } else cferr(6); return; }
        u32 at = ftell(h->f), n = R.r[ECX]; if (dx >= MEMSIZE || n > MEMSIZE - dx) { fail("reads %x bytes to %x at %x", n, dx, R.at); return; }
        fseek(h->f, 0, SEEK_CUR); n = (u32)fread(mem + dx, 1, n, h->f); dirt_range(dx, n);
        if (logging > 1) printf("read %s %x+%x -> %x\n", h->name, at, n, dx);
        R.r[EAX] = n; R.cf = 0; return; }
    case 0x40: {
        if (R16(EBX) < 5) { for (u32 k = 0; k < R.r[ECX]; k++) fputc(mem[dx + k], stdout); fflush(stdout); R.r[EAX] = R.r[ECX]; R.cf = 0; return; }
        if (!h->f) { if (h->dev) { R.r[EAX] = R.r[ECX]; R.cf = 0; } else cferr(6); return; }
        fseek(h->f, 0, SEEK_CUR);
        if (!R.r[ECX]) { fflush(h->f); _chsize(_fileno(h->f), ftell(h->f)); }
        fwrite(mem + dx, 1, R.r[ECX], h->f); fflush(h->f); fseek(h->f, 0, SEEK_CUR); R.r[EAX] = R.r[ECX]; R.cf = 0; return; }
    case 0x41: str(p, dx, 256); hostpath(q, p); if (remove(q)) cferr(2); else R.cf = 0; return;
    case 0x42: { if (!h->f) { cferr(6); return; } s32 o = (s32)((u32)R16(ECX) << 16 | R16(EDX)); fseek(h->f, o, L8(EAX)); u32 t = ftell(h->f); R16(EAX) = (u16)t; R16(EDX) = t >> 16; R.cf = 0; return; }
    case 0x43: { str(p, dx, 256); hostpath(q, p); struct stat st; if (stat(q, &st)) { cferr(2); return; } if (!L8(EAX)) R16(ECX) = S_ISDIR(st.st_mode) ? 16 : 32; R.cf = 0; return; }
    case 0x44: if (L8(EAX) == 0) { if (R16(EBX) < 5) R16(EDX) = 0x80D3; else if (h->dev) R16(EDX) = 0x80C0; else if (h->f) R16(EDX) = 2; else { cferr(6); return; } R16(EAX) = R16(EDX); R.cf = 0; return; }
        if (L8(EAX) == 8) { R16(EAX) = L8(EBX) == 4; R.cf = 0; return; }        /* is the drive's medium fixed? */
        if (L8(EAX) == 9) { R16(EDX) = L8(EBX) == 4 ? 0x1000 : 0; R.cf = 0; return; }
        cferr(1); return;
    case 0x47: { u8 t[130]; int dr = L8(EDX) ? L8(EDX) - 3 : drive; if (dr < 0 || dr > 1) { cferr(15); return; } int n = (int)strlen(cwd[dr]); for (int k = 0; k <= n; k++) t[k] = cwd[dr][k] == '/' ? '\\' : toupper((u8)cwd[dr][k]); put(R.r[ESI], t, n + 1); R.cf = 0; return; }
    case 0x48: if (!vesa_on || lowmem + R16(EBX) * 16 > 0xA0000) { cferr(8); R16(EBX) = 0; return; }       /* the buffer for the VESA calls */
        R16(EAX) = lowmem >> 4; lowblock = lowmem; lowmem += R16(EBX) * 16; R.cf = 0; return;
    case 0x49: if (lowblock) { lowmem = lowblock; lowblock = 0; } R.cf = 0; return;
    case 0x4A: R.cf = 0; return;
    case 0x4B: { str(p, dx, 256); u32 a = *(u32 *)(mem + R.r[EBX] + 4); if (logging) printf("run %s %.*s\n", p, a < MEMSIZE - 200 ? mem[a] : 0, mem + a + 1); R.cf = 0; return; }
    case 0x4D: R16(EAX) = 0; R.cf = 0; return;
    case 0x4C: R.stop = STOP_EXIT; return;
    case 0x4E: str(p, dx, 256); findfirst(p, R16(ECX)); return;
    case 0x4F: findnext((mem[dta + 0x0D] | mem[dta + 0x0E] << 8) + 1); return;
    case 0x56: { char p2[256]; str(p, dx, 256); str(p2, R.r[EDI], 256); hostpath(q, p); hostpath(q2, p2); if (rename(q, q2)) cferr(5); else R.cf = 0; return; }
    case 0x57: if (!L8(EAX)) { R16(ECX) = 0x6000; R16(EDX) = 0x1A21; } R.cf = 0; return;
    case 0x58: if (!(L8(EAX) & 1)) R16(EAX) = 0; R.cf = 0; return;
    case 0xFF: if (R16(EDX) == 0x78) { R.r[EAX] = 0x4734FFFF; R.s[GS] = SEL_FLAT; R.sb[GS] = 0; return; } break;     /* DOS/4G is here */
    }
    fail("DOS function %04x at %x", R16(EAX), R.at);
}

/* ---- BIOS, mouse, CD and DPMI ------------------------------------------------------- */
static void int10_vesa(u32 es) {
    u8 b[256] = {0}; u32 at = es + R16(EDI);
    switch (L8(EAX)) {
    case 0: memcpy(b, "VESA\2\1", 6); *(u16 *)(b + 14) = 0xC0; *(u16 *)(b + 16) = es >> 4; *(u16 *)(b + 18) = 16;
        *(u16 *)(b + 0xC0) = 0x101; *(u16 *)(b + 0xC2) = 0xFFFF; put(at, b, 256); break;
    case 1: if (R16(ECX) != 0x101) { R16(EAX) = 0x014F; return; }
        *(u16 *)b = 0x1B; b[2] = 7; *(u16 *)(b + 4) = 64; *(u16 *)(b + 6) = 64; *(u16 *)(b + 8) = 0xA000; *(u16 *)(b + 16) = 640;
        *(u16 *)(b + 18) = 640; *(u16 *)(b + 20) = 480; b[22] = 8; b[23] = 16; b[24] = 1; b[25] = 8; b[26] = 1; b[27] = 4; b[30] = 1; put(at, b, 256); break;
    case 2: if ((R16(EBX) & 0x7FFF) == 0x13) { vga_mode(0x13); break; }
        if ((R16(EBX) & 0x7FFF) != 0x101) { R16(EAX) = 0x014F; return; }
        vesa = 1; vmode = 0x5F; bank = 0; pitch = 640; memset(vram, 0, sizeof vram); { u32 n = vesa_on == 2 ? 640 * 480 : 0x10000; memset(mem + 0xA0000, 0, n); dirt_range(0xA0000, n); } break;
    case 3: R16(EBX) = vesa ? 0x101 : vmode; break;
    case 5: if (H8(EBX)) R16(EDX) = bank; else vesa_bank(R16(EDX)); break;
    case 6: if (!L8(EBX)) pitch = R16(ECX); R16(EBX) = R16(ECX) = pitch; R16(EDX) = 0x100000 / pitch; break;
    case 7: if (H8(EBX)) R16(ECX) = R16(EDX) = 0; break;
    default: R16(EAX) = 0x014F; return;
    }
    R16(EAX) = 0x004F;
}
static void int10(u32 es) {
    switch (H8(EAX)) {
    case 0x00: vga_mode(L8(EAX)); return;
    case 0x0F: R16(EAX) = (vmode == 0x13 ? 40 : 80) << 8 | vmode; H8(EBX) = 0; return;
    case 0x01: case 0x02: case 0x05: case 0x06: case 0x07: case 0x0E: case 0x0B: return;
    case 0x03: R16(EDX) = 0; R16(ECX) = 0x0607; return;
    case 0x12: L8(EBX) = 3; return;
    case 0x1A: L8(EAX) = 0x1A; R16(EBX) = 8; return;
    case 0x4F: if (logging) printf("VESA %04x bx=%04x cx=%04x dx=%04x at %x\n", R16(EAX), R16(EBX), R16(ECX), R16(EDX), R.at);
        if (vesa_on) int10_vesa(es); else R16(EAX) = 0x014F; return;
    }
    fail("INT 10h ax=%04x at %x", R16(EAX), R.at);
}
static void int33(void) {
    switch (R16(EAX)) {
    case 0: case 0x21: R16(EAX) = 0xFFFF; R16(EBX) = 2; mdx = mdy = 0; return;
    case 3: R16(EBX) = mbut; R16(ECX) = mx * 2; R16(EDX) = my; return;
    case 4: mx = (s16)R16(ECX) / 2; my = (s16)R16(EDX); return;
    case 0x0B: R16(ECX) = mdx; R16(EDX) = mdy; mdx = mdy = 0; return;
    case 0x0C: m_mask = R16(ECX); m_handler = R.r[EDX]; return;
    case 1: case 2: case 7: case 8: case 0x0F: case 0x10: case 0x13: case 0x1A: case 0x1C: return;
    case 5: case 6: R16(EAX) = mbut; R16(EBX) = 0; R16(ECX) = mx * 2; R16(EDX) = my; return;
    case 0x15: R16(EBX) = 256; return;
    case 0x1B: R16(EBX) = R16(ECX) = R16(EDX) = 50; return;
    case 0x24: R16(EBX) = 0x0800; R16(ECX) = 0x0400; return;
    }
    fail("INT 33h ax=%04x at %x", R16(EAX), R.at);
}
/* the CD drive is D: */
static void int2f(u32 es) {
    switch (R16(EAX)) {
    case 0x1500: R16(EBX) = 1; R16(ECX) = 3; return;
    case 0x150B: if (R16(ECX) == 3) R16(EAX) = 1; else R16(EAX) = 0; R16(EBX) = 0xADAD; return;
    case 0x150C: R16(EBX) = 0x0217; return;
    case 0x150D: w8(es + R16(EBX), 3); return;
    case 0x1510: { u32 a = es + R16(EBX); if (logging) printf("CD request %02x at %x\n", mem[a + 2], R.at); w8(a + 3, 0); w8(a + 4, 1); return; }
    case 0x1600: case 0x4300: case 0x1686: case 0x1687: L8(EAX) = 0; return;
    }
    if (logging) printf("INT 2Fh ax=%04x at %x\n", R16(EAX), R.at);
}
static void bios(int n, u32 es, u32 ds);
static void int31(void) {
    if (logging > 1) printf("DPMI ax=%04x bx=%04x cx=%04x dx=%04x at %x\n", R16(EAX), R16(EBX), R16(ECX), R16(EDX), R.at);
    switch (R16(EAX)) {
    case 0x0000: R16(EAX) = new_sel(0); R.cf = 0; return;
    case 0x0002: R16(EAX) = new_sel(R16(EBX) << 4); R.cf = 0; return;
    case 0x0001: R.cf = 0; return;
    case 0x0006: { u32 b = seg_base(R16(EBX)); R16(ECX) = b >> 16; R16(EDX) = (u16)b; R.cf = 0; return; }
    case 0x0007: sel_base[R16(EBX) >> 3] = (u32)R16(ECX) << 16 | R16(EDX); R.cf = 0; return;
    case 0x0008: case 0x0009: R.cf = 0; return;
    case 0x000A: R16(EAX) = new_sel(seg_base(R16(EBX))); R.cf = 0; return;
    case 0x0100: { u32 n = R16(EBX) * 16; if (lowmem + n > 0xA0000) { R.cf = 1; R16(EAX) = 8; R16(EBX) = (0xA0000 - lowmem) >> 4; return; }
        R16(EAX) = lowmem >> 4; R16(EDX) = new_sel(lowmem); lowmem += n; if (logging) printf("low memory %x at %x\n", n, R.at); R.cf = 0; return; }
    case 0x0101: case 0x0102: R.cf = 0; return;
    case 0x0200: R16(ECX) = 0xF000; R16(EDX) = L8(EBX) * 4; R.cf = 0; return;
    case 0x0201: R.cf = 0; return;
    case 0x0204: R16(ECX) = vector[L8(EBX)][0]; R.r[EDX] = vector[L8(EBX)][1]; R.cf = 0; return;
    case 0x0205: vector[L8(EBX)][0] = R16(ECX); vector[L8(EBX)][1] = R.r[EDX]; R.cf = 0; return;
    case 0x0300: {                              /* a real mode interrupt: registers in a structure */
        static const u8 at[8] = {28, 24, 20, 16, 0xFF, 8, 4, 0}; u32 a = R.r[EDI] + R.sb[ES]; Regs k = R; int n = L8(EBX);
        for (int i = 0; i < 8; i++) if (at[i] != 0xFF) R.r[i] = *(u32 *)(mem + a + at[i]);
        u32 es = *(u16 *)(mem + a + 34) << 4, ds = *(u16 *)(mem + a + 36) << 4;
        if (logging > 1) printf("real mode INT %02x ax=%04x at %x\n", n, R16(EAX), R.at);
        bios(n, es, ds);
        u32 o[8]; for (int i = 0; i < 8; i++) if (at[i] != 0xFF) o[at[i] >> 2] = R.r[i];
        o[3] = *(u32 *)(mem + a + 12); u16 fl = R.cf | 2 | R.zf << 6 | 0x200;
        u32 stop = R.stop; R = k; if (stop) R.stop = stop;
        put(a, o, 32); put(a + 32, &fl, 2); R.cf = 0; return; }
    case 0x0400: R16(EAX) = 0x005A; R16(EBX) = 5; L8(ECX) = 4; R16(EDX) = 0x0870; R.cf = 0; return;
    case 0x0500: { u32 v[12]; memset(v, 0xFF, sizeof v); v[0] = MEMSIZE - heap - 0x10000; v[1] = v[2] = v[3] = v[4] = v[5] = v[6] = v[0] >> 12; put(R.r[EDI] + R.sb[ES], v, 48); R.cf = 0; return; }
    case 0x0501: { u32 n = ((u32)R16(EBX) << 16 | R16(ECX)) + 0xFFF & ~0xFFFu; if (heap + n > MEMSIZE - 0x1000) { R.cf = 1; R16(EAX) = 0x8013; return; }
        if (logging) printf("memory %x at %x\n", n, heap); R16(EBX) = heap >> 16; R16(ECX) = (u16)heap; R16(ESI) = heap >> 16; R16(EDI) = (u16)heap; if (nblocks < 4096) { blocks[nblocks].at = heap; blocks[nblocks++].n = n; } heap += n; R.cf = 0; return; }
    case 0x0502: { u32 a = (u32)R16(ESI) << 16 | R16(EDI); if (nblocks && blocks[nblocks - 1].at == a) { heap = a; nblocks--; } R.cf = 0; return; }
    case 0x0503: R.cf = 1; R16(EAX) = 0x8001; return;
    case 0x0600: case 0x0601: case 0x0602: case 0x0603: case 0x0702: case 0x0703: R.cf = 0; return;
    case 0x0800: R.cf = 0; return;
    case 0x0900: L8(EAX) = R.intf; R.intf = 0; R.cf = 0; return;
    case 0x0901: L8(EAX) = R.intf; R.intf = 1; R.cf = 0; return;
    case 0x0902: L8(EAX) = R.intf; R.cf = 0; return;
    }
    fail("DPMI ax=%04x at %x", R16(EAX), R.at);
}
static void bios(int n, u32 es, u32 ds) {
    (void)ds; served(0x1000000 | n << 16 | R16(EAX));
    switch (n) {
    case 0x10: int10(es); return;
    case 0x11: R16(EAX) = 0x4021; return;
    case 0x15: R.cf = 1; H8(EAX) = 0x86; return;
    case 0x16: switch (H8(EAX) & 0xEF) {
        case 0: if (!key_there()) { fail("INT 16h waits at %x", R.at); return; } R16(EAX) = key_take(); return;
        case 1: R.zf = !key_there(); if (!R.zf) R16(EAX) = key_next(); return;
        case 2: L8(EAX) = mem[0x417]; return; }
        break;
    case 0x1A: { u32 t = (u32)(seconds() * 18.2065) + 786520; if (H8(EAX) == 0) { R16(ECX) = t >> 16; R16(EDX) = (u16)t; L8(EAX) = 0; } R.cf = 0; return; }
    case 0x21: { u32 k = R.r[EDX]; R.r[EDX] = ds + R16(EDX); int f = H8(EAX); int21(); if (f != 0x2A && f != 0x2C && f != 0x42 && f != 0x36) R.r[EDX] = k; return; }
    case 0x2F: int2f(es); return;
    case 0x33: int33(); return;
    }
    fail("INT %02xh ax=%04x at %x", n, R16(EAX), R.at);
}
/* a far call to the BIOS's own handler of a vector: chained interrupts */
int bios_vector(u32 off, u16 sel) { (void)sel; return off >= 0xF0000 && off < 0xF0400 ? 0 : 0; }
void dos_int(int n) {
    served(n << 16 | (n == 0x21 && H8(EAX) != 0x44 ? R16(EAX) & 0xFF00 : R16(EAX)));
    switch (n) {
    case 0x21: int21(); return;
    case 0x31: int31(); return;
    case 0xE8: { u32 t = *(u32 *)(mem + 0x46C) + 1; put(0x46C, &t, 4); inservice &= ~1; next_event = 0; return; }       /* what lies behind vectors 8 and 9 */
    case 0xE9: bios_key(); inservice &= ~2; next_event = 0; return;
    }
    bios(n, R.sb[ES], R.sb[DS]);
}

/* ---- loading: the program at its place, relocated ------------------------------------ */
int pc_load(const char *c, const char *d, const char *args, const u8 *image, u32 entry, u32 esp) {
    cpu_init();
    memset(mem, 0, sizeof mem); memset(fh, 0, sizeof fh); memset(cwd, 0, sizeof cwd); memset(dac, 0, sizeof dac); memset(cnt, 0, sizeof cnt);
    pending = inservice = pic_ask = evi = evn = kq_r = kq_w = kbd_full = half = 0; divisor = 65536; t_next = 0; next_event = 0; tick_count = 0;
    sb_n = sb_npcm = opl_n = 0; opl_i = opl_t = 0; sb_rst = sb_nq = sb_np = sb_tc = sb_auto = dma_ff = 0; sb_done = sb_left = 0; sb_at = sb_len = dma_cnt = 0; memset(sb_mix, 0, sizeof sb_mix);
    mx = 160; my = 100; mbut = mdx = mdy = 0; heap = HEAP0; nblocks = 0; lowmem = LOWMEM; drive = 0; vmode = 3; vesa = bank = 0; pitch = 640; next_sel = 0x400;
    snprintf(root[0], 260, "%s", c); snprintf(root[1], 260, "%s", d); strcpy(cwd[0], "TIECD");
    memset(sel_base, 0, sizeof sel_base); sel_base[SEL_PSP >> 3] = PSP; sel_base[SEL_ENV >> 3] = ENV;
    for (int k = 0; k < 256; k++) { vector[k][0] = SEL_CODE; vector[k][1] = 0xF0000 + 4 * k; u8 *b = mem + 0xF0000 + 4 * k; b[0] = 0xCD; b[1] = k == 8 ? 0xE8 : k == 9 ? 0xE9 : k; b[2] = 0xCF; }
    *(u16 *)(mem + 0x413) = 640; *(u16 *)(mem + 0x41A) = *(u16 *)(mem + 0x41C) = 0x1E; *(u16 *)(mem + 0x480) = 0x1E; *(u16 *)(mem + 0x482) = 0x3E; *(u16 *)(mem + 0x463) = 0x3D4; mem[0x449] = 3;
    const char e[] = "COMSPEC=C:\\COMMAND.COM\0PATH=C:\\\0\0\1\0C:\\TIECD\\Z_TIE__.EXE"; memcpy(mem + ENV, e, sizeof e);
    *(u16 *)(mem + PSP) = 0x20CD; *(u16 *)(mem + PSP + 0x2C) = SEL_ENV; *(u32 *)(mem + PSP + 0x5C) = 0;
    int n = (int)strlen(args); mem[PSP + 0x80] = n; memcpy(mem + PSP + 0x81, args, n); mem[PSP + 0x81 + n] = 13;
    memcpy(mem + CODE0, image + (CODE0 - SHIFT), DATA1 - CODE0);
    R.s[CS] = SEL_CODE; R.s[DS] = R.s[SS] = SEL_DATA; R.s[ES] = SEL_PSP; R.sb[ES] = PSP; R.s[FS] = R.s[GS] = 0;
    R.ip = entry; R.r[ESP] = esp; R.intf = 1; dta = DTA;
    return 0;
}
