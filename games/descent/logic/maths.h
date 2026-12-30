/* What Descent's x86 assembly (FIX.ASM, VECMAT.ASM and inline pragmas) did, for
 * the 68030 and, in plain C, for the PC.  Included ahead of every file.
 * Results are the original's, bit for bit, also where a square root is off by
 * one; only a divide overflow, which stopped the original, goes on here (as the
 * 68030's DIVS.L does: the low half of the dividend stays) and is counted on
 * the PC. */
#ifndef LOGIC_MATHS_H
#define LOGIC_MATHS_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Watcom's rand(), and a sort of our own: both machines must do the same */
extern int logic_rand(void);
extern void logic_srand(unsigned int seed);
extern void logic_sort(void *base, size_t n, size_t size, int (*cmp)(const void *, const void *));
#undef RAND_MAX
#define RAND_MAX 32767
#undef rand
#undef srand
#undef qsort
#define rand logic_rand
#define srand logic_srand
#define qsort logic_sort
#undef min
#undef max
#define min(a,b) (((a)<(b))?(a):(b))
#define max(a,b) (((a)>(b))?(a):(b))
#define stackavail() 65536
#define stricmp strcasecmp
extern int strcasecmp(const char *, const char *);

extern int logic_overflows;		/* PC only */
extern int logic_int3s;			/* "cannot happen" that did */
extern void logic_int3(char *what, char *file, int line);
extern int load_struct(void *to, int size, char *layout, int bytes, void *f);

/* timed parts; see glue.c */
enum { P_AI, P_PHYSICS, P_WEAPON, P_FVI, P_PARTS };
extern int logic_profile;
extern unsigned int logic_time[P_PARTS], logic_count[P_PARTS];
extern unsigned int gettime(void);
#define PROFILE(part, call) do { \
	logic_count[part]++; \
	if (logic_profile) { \
		unsigned int t_ = gettime(); \
		call; \
		logic_time[part] += gettime() - t_; \
	} else { call; } \
} while (0)

#ifdef __mc68000__

/* h:l = a * b */
#define QMUL(h,l,a,b) __asm__ ("muls%.l %3,%0:%1" : "=d" (h), "=d" (l) : "1" (a), "dmi" (b) : "cc")
#define QADD(h,l,h2,l2) __asm__ ("add%.l %5,%1\n\taddx%.l %4,%0" : "=d" (h), "=d" (l) : "0" (h), "1" (l), "d" (h2), "d" (l2) : "cc")
#define QSUB(h,l,h2,l2) __asm__ ("sub%.l %5,%1\n\tsubx%.l %4,%0" : "=d" (h), "=d" (l) : "0" (h), "1" (l), "d" (h2), "d" (l2) : "cc")
/* l = h:l >> 16 */
#define QFIX(h,l) __asm__ ("move%.w %1,%0\n\tswap %0" : "=d" (l) : "d" (h), "0" (l) : "cc")
/* l = h:l / d */
#define QDIV(h,l,d) __asm__ ("divs%.l %4,%0:%1" : "=d" (h), "=d" (l) : "0" (h), "1" (l), "dmi" (d) : "cc")

#else

#define QPAIR(h,l) (((long long)(h) << 32) | (unsigned int)(l))
#define QSET(h,l,q) do { long long q_ = (q); (h) = (int)(q_ >> 32); (l) = (int)q_; } while (0)
#define QMUL(h,l,a,b) QSET(h, l, (long long)(a) * (b))
#define QADD(h,l,h2,l2) QSET(h, l, QPAIR(h, l) + QPAIR(h2, l2))
#define QSUB(h,l,h2,l2) QSET(h, l, QPAIR(h, l) - QPAIR(h2, l2))
#define QFIX(h,l) ((l) = (int)(QPAIR(h, l) >> 16))
#define QDIV(h,l,d) do { \
	long long n_ = QPAIR(h, l), r_; \
	if ((d) == 0) { fprintf(stderr, "division by zero, %s:%d\n", __FILE__, __LINE__); abort(); } \
	r_ = n_ / (d); \
	if (r_ != (int)r_) logic_overflows++; else { (h) = (int)(n_ % (d)); (l) = (int)r_; } \
} while (0)

#endif

static __inline__ int fixmul(int a, int b)
{
	int h, l;
	QMUL(h, l, a, b);
	QFIX(h, l);
	return l;
}

static __inline__ int fixdiv(int a, int b)
{
	int h = a >> 16, l = (int)((unsigned int)a << 16);
	QDIV(h, l, b);
	return l;
}

static __inline__ int fixmuldiv(int a, int b, int c)
{
	int h, l;
	QMUL(h, l, a, b);
	QDIV(h, l, c);
	return l;
}

#endif
