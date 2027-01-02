/* A small deterministic PC for Z_TIE__.EXE: the reference that the translation is compared
 * with.  It runs the player's unchanged program, which it loads itself, in flat 32-bit mode,
 * and answers for DOS, DOS/4GW, the VGA, timer, keyboard and mouse.  Target artefact: no
 * DOS counterpart. */
#ifndef PC_H
#define PC_H
#include <stdint.h>
#include <stdio.h>

typedef uint8_t u8; typedef uint16_t u16; typedef uint32_t u32; typedef uint64_t u64;
typedef int8_t s8; typedef int16_t s16; typedef int32_t s32; typedef int64_t s64;

enum { EAX, ECX, EDX, EBX, ESP, EBP, ESI, EDI };
enum { ES, CS, SS, DS, FS, GS };

typedef struct {
    u32 r[8];
    u32 ip;
    u32 sb[6];              /* the bases of the segments */
    u16 s[6];
    u8 cf, pf, af, zf, sf, of, df, intf;
    u64 count;              /* instructions executed; a repeated string instruction counts each time */
    u32 at;                 /* where the instruction began */
    u32 stop;               /* why pc_run came back */
} Regs;

enum { STOP_LIMIT = 0, STOP_BREAK = 1, STOP_EXIT = 2, STOP_ERROR = 3 };

#define MEMSIZE 0x1000000                       /* 16 MB */
#define SHIFT   0x100000                        /* the program lies this much above its link addresses */
#define CODE0   0x110000                        /* its two objects */
#define CODE1   0x1BB000
#define DATA0   0x1C0000
#define DATA1   0x207000
#define HEAP0   0x220000                        /* what DPMI gives out */
#define CODED   0x240000                        /* the lists by address reach over the sound drivers, too, which lie at the heap's beginning */
#define PSP     0x10000
#define ENV     0x10800
#define DTA     (PSP + 0x80)
#define LOWMEM  0x20000                         /* what DOS gives out below 640 KB */

extern Regs R;
extern u8 mem[MEMSIZE + 16];
extern u8 brk[CODED];                           /* bits: stop at this address */
extern u32 cnt[CODED];                          /* how often each instruction ran */
extern char err[1024];

extern u32 drv[2][2];                           /* the code of the sound drivers that are translated: from, to (drivers.py) */
static inline int is_code(u32 a) { return a >= CODE0 && a < CODE1 || a - drv[0][0] < drv[0][1] - drv[0][0] || a - drv[1][0] < drv[1][1] - drv[1][0]; }
void fail(const char *f, ...);
void dos_int(int n);
u8 port_in(u16 p); void port_out(u16 p, u8 v);
void hw_poll(void);
extern u64 next_event;
int irq_pending(void);
void irq(int vec);                              /* begin an interrupt */
u32 pc_run(u64 n);
void pc_event(u64 when, int kind, int a, int b, int c);
extern int manual_time;                         /* the harness gives the interrupts */
void pc_tick(void);
extern u32 handle_code[];                       /* translated code pointers: see lock.c */
extern u32 (*pointer)(u32);                            /* what an indirect call or jump leads to */

#define DIRTYMAX 0x400000
extern u32 dirty[DIRTYMAX], ndirty, dirty_at[MEMSIZE]; extern int dirty_on;
void dirty_clear(void);
void dirt_range(u32 a, u32 n);                  /* DOS wrote there */
void cpu_init(void);
#endif
