/* A small deterministic PC for PANZER.EXE: the reference the translation is compared with.
 * It runs the player's unchanged program: a 386 in flat protected mode, with what DOS/4GW, DOS, the BIOS
 * and the hardware answer.  Shape after games/uw2/translate/pc.  Target artefact: no DOS counterpart. */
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
    u32 base[6];            /* what the selectors stand for */
    u16 s[6];
    u8 cf, pf, af, zf, sf, of, df, intf;
    u32 ip;                 /* linear, as CS is flat */
    u32 at;                 /* vaddr of the instruction at EIP (LE linear address), 0 = not from PANZER.EXE */
    u64 count;              /* instructions executed */
    u32 stop;               /* why pc_run came back */
    u32 info;
} Regs;

enum { STOP_LIMIT = 0, STOP_BREAK = 1, STOP_EXIT = 2, STOP_ERROR = 3 };

#define MEMSIZE 0x1000000
#define VRAMSIZE 0x100000
#define NIDX (MEMSIZE + VRAMSIZE)   /* compared bytes: memory, then video memory */
/* The placement the DOS oracle measured (analysis/executable.md): object 1 at 17D000h, object 2 at 1E0000h */
#define CODE 0x17D000
#define DATA 0x1E0000
#define V2L  0x16D000               /* linear = vaddr + V2L, in object 1 */
#define VMAX 0x80000                /* object 1 ends at vaddr 73000h */

extern Regs R;
extern u8 mem[MEMSIZE + 8];
extern u8 brk[VMAX], cov[VMAX];
extern u8 vram[VRAMSIZE];
extern u8 dac[768];
extern char err[256];
extern double ips;
extern u32 bank;

void fail(const char *f, ...);
u8 rb(u32 a); void wb(u32 a, u8 v);
u16 rw(u32 a); void ww(u32 a, u16 v);
u32 rd(u32 a); void wd(u32 a, u32 v);
void setseg(int s, u16 sel);
void intr(int n);
int dos_int(int n);                 /* 1 = answered here */
u8 port_in(u16 p); void port_out(u16 p, u8 v);
void hw_poll(void);
int irq_pending(void);
extern u64 next_event;
extern struct ivt { u16 sel; u32 off; } ivt[256];
#define STUBS 0xF0000               /* INT n's own place: CD n CF */
u32 pc_at(void); u32 pc_run(u64 n);
void cpu_init(void);

struct part { void *at; u64 size; };

#define DIRTYMAX 0x400000
extern u32 dirty[DIRTYMAX], ndirty; extern int dirty_on;
void dirt(u32 a); void dirty_clear(void);
#endif
