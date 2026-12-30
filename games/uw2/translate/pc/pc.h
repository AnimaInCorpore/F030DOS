/* A small deterministic PC for UW2.EXE: the reference the translation is compared with.
 * It runs the player's unchanged program.  Target artefact: no DOS counterpart. */
#ifndef PC_H
#define PC_H
#include <stdint.h>
#include <stdio.h>

typedef uint8_t u8; typedef uint16_t u16; typedef uint32_t u32; typedef uint64_t u64;
typedef int8_t s8; typedef int16_t s16; typedef int32_t s32; typedef int64_t s64;

enum { AX, CX, DX, BX, SP, BP, SI, DI };
enum { ES, CS, SS, DS, FS, GS };

typedef struct {
    u32 r[8];
    u16 s[6];
    u16 ip;
    u8 cf, pf, af, zf, sf, of, df, intf;
    u64 count;              /* instructions executed */
    u32 at;                 /* file offset of the instruction at CS:IP, 0 = not from the program */
    u32 stop;               /* why pc_run came back */
    u32 info;
} Regs;

enum { STOP_LIMIT = 0, STOP_BREAK = 1, STOP_EXIT = 2, STOP_ERROR = 3 };

#define MEMSIZE 0x110000
#define EXEMAX  0x100000
#define VIDX    (MEMSIZE + 0x400000)    /* compared bytes: memory, EMS, video memory (4 * address + plane) */
#define NIDX    (VIDX + 0x40000)

extern Regs R;
extern u8 mem[MEMSIZE];
extern u32 org[MEMSIZE];            /* file offset + 1 each byte of memory was loaded from */
extern u8 brk[EXEMAX], cov[EXEMAX];
extern u8 vga[4][0x10000];
extern u8 dac[768];
extern u8 crtc[32], seq[8], gfx[16], attr[32];
extern char err[256];
extern double ips;
extern u64 now_ns(void);

u8 rb(u32 a); void wb(u32 a, u8 v);
static inline u16 rw_(u32 a);
void intr(int n);
int dos_int(int n);                 /* 1 = answered here */
u8 port_in(u16 p); void port_out(u16 p, u8 v);
void fail(const char *f, ...);
void hw_poll(void);
void dos_reset(void);
int load_exe(const char *path, const char *args);
#define DIRTYMAX 0x200000
extern u32 dirty[DIRTYMAX], ndirty; extern int dirty_on;
void dirt(u32 a); void dirt_vga(u32 a, int p); void dirty_clear(void); extern u8 latch[4]; extern u32 vga_odd;
extern int brkmask; extern u32 sp_stop; extern u8 own[EXEMAX];
u32 pc_at(void); u32 pc_run(u64 n); void pc_tick(void);
extern int manual_time;
#define LIN(s, o) (((u32)(s) << 4) + (u16)(o))
#endif
