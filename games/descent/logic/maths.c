/* FIX.ASM and VECMAT.ASM for the 68030 and the PC; see maths.h. */
#include "types.h"
#include "fix.h"
#include "vecmat.h"
#include "tables.h"		/* made by prepare.py from FIX.ASM */

vms_vector vmd_zero_vector = ZERO_VECTOR;
vms_matrix vmd_identity_matrix = IDENTITY_MATRIX;
int logic_overflows, logic_int3s;

/* ---- FIX.ASM ------------------------------------------------------------ */

void fix_fastsincos(fix a, fix *s, fix *c)
{
	int i = (a >> 8) & 255;
	if (s) *s = sin_table[i] << 2;
	if (c) *c = sin_table[i + 64] << 2;
}

void fix_sincos(fix a, fix *s, fix *c)
{
	int i = (a >> 8) & 255, f = a & 255, v;
	if (s) { v = sin_table[i]; *s = (v + (((sin_table[i + 1] - v) * f) >> 8)) << 2; }
	i += 64;
	if (c) { v = sin_table[i]; *c = (v + (((sin_table[i + 1] - v) * f) >> 8)) << 2; }
}

fixang fix_acos(fix v)
{
	int a = v < 0 ? -v : v, i, r;
	if (a > 0x10000) a = 0x10000;
	i = a >> 8;
	r = acos_table[i];
	r += ((acos_table[i + 1] - r) * (a & 255)) >> 8;
	return v < 0 ? 0x8000 - r : r;
}

fixang fix_asin(fix v)
{
	int a = v < 0 ? -v : v, i, r;
	if (a > 0x10000) a = 0x10000;
	i = a >> 8;
	r = asin_table[i];
	r += ((asin_table[i + 1] - r) * (a & 255)) >> 8;
	return v < 0 ? -r : r;
}

/* 32 / 16 bits, unsigned; the average of two, with the carry */
#ifdef __mc68000__
#define DIV16(q,r,n,d) do { unsigned int t_; \
	__asm__ ("divu%.w %2,%0" : "=d" (t_) : "0" (n), "d" (d) : "cc"); \
	(q) = (ushort)t_; (r) = t_ >> 16; } while (0)
#define DIV32(q,r,h,l,d) __asm__ ("divu%.l %4,%1:%0" : "=d" (q), "=d" (r) : "0" (l), "1" (h), "d" (d) : "cc")
#define AVG32(a,b) __asm__ ("add%.l %2,%0\n\troxr%.l #1,%0" : "=d" (a) : "0" (a), "d" (b) : "cc")
#else
#define DIV16(q,r,n,d) do { unsigned int n_ = (n), d_ = (d); \
	if (n_ / d_ > 0xffff) { logic_overflows++; (q) = (ushort)n_; (r) = n_ >> 16; } \
	else { (q) = n_ / d_; (r) = n_ % d_; } } while (0)
#define DIV32(q,r,h,l,d) do { unsigned long long n_ = ((unsigned long long)(h) << 32) | (l); unsigned int d_ = (d); \
	if (n_ / d_ > 0xffffffffu) { logic_overflows++; (q) = (unsigned int)n_; (r) = (unsigned int)(n_ >> 32); } \
	else { (q) = (unsigned int)(n_ / d_); (r) = (unsigned int)(n_ % d_); } } while (0)
#define AVG32(a,b) ((a) = (unsigned int)(((unsigned long long)(a) + (b)) >> 1))
#endif

ushort long_sqrt(long v)
{
	unsigned int a = (unsigned int)v, b, q, r, old;
	if ((int)v <= 0)
		return 0;
	if (a >> 24)            b = guess_table[a >> 24] << 12;
	else if (a >> 16)       b = guess_table[a >> 16] << 8;
	else if (a >> 8)        b = guess_table[a >> 8] << 4;
	else                    b = guess_table[a];
	b = (ushort)b;
	DIV16(q, r, a, b); b = (b + q) >> 1;
	DIV16(q, r, a, b); b = (b + q) >> 1;
	for (;;) {
		DIV16(q, r, a, b);
		if (q == b)
			return q;
		old = b;
		b = (b + q) >> 1;
		if (b == q || b == old)
			return r ? b + 1 : b;
	}
}

ulong quad_sqrt(long low, long high)
{
	unsigned int l = (unsigned int)low, h = (unsigned int)high, b, q, r, old;
	if ((int)high < 0)
		return 0;
	if (h == 0 && (int)low >= 0)
		return long_sqrt(low);
	if (h >> 24)            b = (unsigned int)guess_table[h >> 24] << 28;
	else if (h >> 16)       b = (unsigned int)guess_table[h >> 16] << 24;
	else if (h >> 8)        b = (unsigned int)guess_table[h >> 8] << 20;
	else                    b = (unsigned int)guess_table[h] << 16;
	DIV32(q, r, h, l, b); AVG32(b, q);
	DIV32(q, r, h, l, b); AVG32(b, q);
	DIV32(q, r, h, l, b); AVG32(b, q);
	for (;;) {
		DIV32(q, r, h, l, b);
		if (q == b)
			return q;
		old = b;
		AVG32(b, q);
		if (b == q || b == old)
			return r ? b + 1 : b;
	}
}

fix fix_sqrt(fix a)
{
	return (fix)long_sqrt(a) << 8;
}

fixang fix_atan2(fix cos, fix sin)
{
	int h, l, h2, l2, m, a;
	QMUL(h, l, cos, cos);
	QMUL(h2, l2, sin, sin);
	QADD(h, l, h2, l2);
	m = quad_sqrt(l, h);
	if (abs(sin) < abs(cos) || abs(sin) == abs(cos)) {	/* sin is the smaller */
		if (m == 0)
			return sin;
		a = fix_asin(fixdiv(sin, m));
		return cos < 0 ? 0x8000 - a : a;
	}
	a = fix_acos(fixdiv(cos, m));
	return sin < 0 ? -a : a;
}

/* ---- FVI.C -------------------------------------------------------------- */

int oflow_check(fix a, fix b)
{
	int h, l;
	a = abs(a);
	b = abs(b);
	QMUL(h, l, a, b);
	return (h >> 15 & 0xffff) != 0;
}

/* ---- VECMAT.ASM --------------------------------------------------------- */

vms_vector *vm_vec_make(vms_vector *v, fix x, fix y, fix z)
{
	v->x = x; v->y = y; v->z = z;
	return v;
}

vms_vector *vm_vec_add(vms_vector *d, vms_vector *a, vms_vector *b)
{
	d->x = a->x + b->x; d->y = a->y + b->y; d->z = a->z + b->z;
	return d;
}

vms_vector *vm_vec_sub(vms_vector *d, vms_vector *a, vms_vector *b)
{
	d->x = a->x - b->x; d->y = a->y - b->y; d->z = a->z - b->z;
	return d;
}

vms_vector *vm_vec_add2(vms_vector *d, vms_vector *s)
{
	d->x += s->x; d->y += s->y; d->z += s->z;
	return d;
}

vms_vector *vm_vec_sub2(vms_vector *d, vms_vector *s)
{
	d->x -= s->x; d->y -= s->y; d->z -= s->z;
	return d;
}

vms_vector *vm_vec_avg(vms_vector *d, vms_vector *a, vms_vector *b)
{
	d->x = (a->x + b->x) >> 1; d->y = (a->y + b->y) >> 1; d->z = (a->z + b->z) >> 1;
	return d;
}

vms_vector *vm_vec_scale(vms_vector *d, fix s)
{
	d->x = fixmul(d->x, s); d->y = fixmul(d->y, s); d->z = fixmul(d->z, s);
	return d;
}

vms_vector *vm_vec_copy_scale(vms_vector *d, vms_vector *a, fix s)
{
	d->x = fixmul(a->x, s); d->y = fixmul(a->y, s); d->z = fixmul(a->z, s);
	return d;
}

vms_vector *vm_vec_scale_add(vms_vector *d, vms_vector *a, vms_vector *b, fix k)
{
	d->x = fixmul(b->x, k) + a->x; d->y = fixmul(b->y, k) + a->y; d->z = fixmul(b->z, k) + a->z;
	return d;
}

vms_vector *vm_vec_scale_add2(vms_vector *d, vms_vector *a, fix k)
{
	d->x += fixmul(a->x, k); d->y += fixmul(a->y, k); d->z += fixmul(a->z, k);
	return d;
}

vms_vector *vm_vec_scale2(vms_vector *d, fix n, fix m)
{
	if (m) {
		d->x = fixmuldiv(d->x, n, m); d->y = fixmuldiv(d->y, n, m); d->z = fixmuldiv(d->z, n, m);
	}
	return d;
}

/* h:l = (x y z) . (a b c) */
#define QDOT(h,l,x,y,z,a,b,c) do { int h_, l_; \
	QMUL(h, l, x, a); \
	QMUL(h_, l_, y, b); QADD(h, l, h_, l_); \
	QMUL(h_, l_, z, c); QADD(h, l, h_, l_); } while (0)

static __inline__ fix length(fix x, fix y, fix z)
{
	int h, l;
	QDOT(h, l, x, y, z, x, y, z);
	return quad_sqrt(l, h);
}

fix vm_vec_mag(vms_vector *v)
{
	return length(v->x, v->y, v->z);
}

fix vm_vec_dist(vms_vector *a, vms_vector *b)
{
	return length(a->x - b->x, a->y - b->y, a->z - b->z);
}

static __inline__ fix quick(fix a, fix b, fix c)
{
	fix t;
	if (a < 0) a = -a;
	if (b < 0) b = -b;
	if (c < 0) c = -c;
	if (a <= b) { t = a; a = b; b = t; }
	if (b <= c) {
		t = b; b = c; c = t;
		if (a <= b) { t = a; a = b; b = t; }
	}
	b = (b >> 2) + (c >> 3);
	return a + b + (b >> 1);
}

fix vm_vec_mag_quick(vms_vector *v)
{
	return quick(v->x, v->y, v->z);
}

fix vm_vec_dist_quick(vms_vector *a, vms_vector *b)
{
	/* in the order of the original, for ties */
	return quick(a->z - b->z, a->x - b->x, a->y - b->y);
}

static __inline__ fix divide(vms_vector *d, vms_vector *s, fix m)
{
	if (m) {
		d->x = fixdiv(s->x, m); d->y = fixdiv(s->y, m); d->z = fixdiv(s->z, m);
	}
	return m;
}

fix vm_vec_copy_normalize(vms_vector *d, vms_vector *s) { return divide(d, s, vm_vec_mag(s)); }
fix vm_vec_normalize(vms_vector *v) { return divide(v, v, vm_vec_mag(v)); }
fix vm_vec_copy_normalize_quick(vms_vector *d, vms_vector *s) { return divide(d, s, vm_vec_mag_quick(s)); }
fix vm_vec_normalize_quick(vms_vector *v) { return divide(v, v, vm_vec_mag_quick(v)); }

fix vm_vec_normalized_dir(vms_vector *d, vms_vector *end, vms_vector *start)
{
	vm_vec_sub(d, end, start);
	return divide(d, d, vm_vec_mag(d));
}

fix vm_vec_normalized_dir_quick(vms_vector *d, vms_vector *end, vms_vector *start)
{
	vm_vec_sub(d, end, start);
	return divide(d, d, vm_vec_mag_quick(d));
}

fix vm_vec_dotprod(vms_vector *a, vms_vector *b)
{
	int h, l;
	QDOT(h, l, a->x, a->y, a->z, b->x, b->y, b->z);
	QFIX(h, l);
	if (h >> 16 != l >> 31)			/* too much: the original saturates */
		return h < 0 ? -0x7fffffff : 0x7fffffff;
	return l;
}

fix vm_vec_dot(vms_vector *a, vms_vector *b)
{
	return vm_vec_dotprod(a, b);
}

vms_vector *vm_vec_crossprod(vms_vector *d, vms_vector *a, vms_vector *b)
{
	int h, l, h2, l2;
	QMUL(h, l, a->y, b->z); QMUL(h2, l2, a->z, b->y); QSUB(h, l, h2, l2); QFIX(h, l); d->x = l;
	QMUL(h, l, a->z, b->x); QMUL(h2, l2, a->x, b->z); QSUB(h, l, h2, l2); QFIX(h, l); d->y = l;
	QMUL(h, l, a->x, b->y); QMUL(h2, l2, a->y, b->x); QSUB(h, l, h2, l2); QFIX(h, l); d->z = l;
	return d;
}

vms_vector *vm_vec_cross(vms_vector *d, vms_vector *a, vms_vector *b)
{
	return vm_vec_crossprod(d, a, b);
}

/* of a size fit for a cross product */
static void check_vec(vms_vector *v)
{
	int b = abs(v->x) | abs(v->y) | abs(v->z), n = 0;
	if (b == 0)
		return;
	if (b & 0xfffc0000) {
		while (b & 0x00f00000) { n += 4; b >>= 4; }
		while (b & 0xfffc0000) { n += 2; b >>= 2; }
		v->x >>= n; v->y >>= n; v->z >>= n;
	} else if (!(b & 0xffff8000)) {
		while (!(b & 0xfffff000)) { n += 4; b <<= 4; }
		while (!(b & 0xffff8000)) { n += 2; b <<= 2; }
		v->x <<= n; v->y <<= n; v->z <<= n;
	}
}

vms_vector *vm_vec_perp(vms_vector *d, vms_vector *p0, vms_vector *p1, vms_vector *p2)
{
	vms_vector a, b;
	vm_vec_sub(&b, p2, p1);
	vm_vec_sub(&a, p1, p0);
	check_vec(&a);
	check_vec(&b);
	return vm_vec_crossprod(d, &a, &b);
}

vms_vector *vm_vec_normal(vms_vector *d, vms_vector *p0, vms_vector *p1, vms_vector *p2)
{
	vm_vec_perp(d, p0, p1, p2);
	vm_vec_normalize(d);
	return d;
}

static vms_matrix *sincos_2_matrix(vms_matrix *m, fix sinp, fix cosp, fix sinb, fix cosb, fix sinh, fix cosh)
{
	fix sbsh = fixmul(sinb, sinh), cbch = fixmul(cosb, cosh);
	fix cbsh = fixmul(cosb, sinh), sbch = fixmul(sinb, cosh);
	m->rvec.x = cbch + fixmul(sbsh, sinp);		/* m1 */
	m->uvec.z = sbsh + fixmul(cbch, sinp);		/* m8 */
	m->uvec.x = fixmul(cbsh, sinp) - sbch;		/* m2 */
	m->rvec.z = fixmul(sbch, sinp) - cbsh;		/* m7 */
	m->fvec.x = fixmul(sinh, cosp);			/* m3 */
	m->rvec.y = fixmul(sinb, cosp);			/* m4 */
	m->uvec.y = fixmul(cosb, cosp);			/* m5 */
	m->fvec.y = -sinp;				/* m6 */
	m->fvec.z = fixmul(cosh, cosp);			/* m9 */
	return m;
}

vms_matrix *vm_angles_2_matrix(vms_matrix *m, vms_angvec *a)
{
	fix sinp, cosp, sinb, cosb, sinh, cosh;
	fix_sincos(a->p, &sinp, &cosp);
	fix_sincos(a->b, &sinb, &cosb);
	fix_sincos(a->h, &sinh, &cosh);
	return sincos_2_matrix(m, sinp, cosp, sinb, cosb, sinh, cosh);
}

vms_matrix *vm_vec_ang_2_matrix(vms_matrix *m, vms_vector *v, fixang a)
{
	fix sinb, cosb, sinp, cosp;
	fix_sincos(a, &sinb, &cosb);
	sinp = -v->y;
	cosp = fix_sqrt(f1_0 - fixmul(sinp, sinp));
	return sincos_2_matrix(m, sinp, cosp, sinb, cosb, fixdiv(v->x, cosp), fixdiv(v->z, cosp));
}

vms_matrix *vm_vector_2_matrix(vms_matrix *m, vms_vector *f, vms_vector *u, vms_vector *r)
{
	vms_vector x, y, z;

	z = *f;
	if (u || r) {
		if (vm_vec_normalize(&z) == 0)
			goto forward;
		if (u) {
			y = *u;
			if (vm_vec_normalize(&y) == 0)
				goto forward;
			vm_vec_crossprod(&x, &y, &z);
			if (vm_vec_normalize(&x) == 0)
				goto forward;
			vm_vec_crossprod(&y, &z, &x);
		} else {
			x = *r;
			if (vm_vec_normalize(&x) == 0)
				goto forward;
			vm_vec_crossprod(&y, &z, &x);
			if (vm_vec_normalize(&y) == 0)
				goto forward;
			vm_vec_crossprod(&x, &y, &z);
		}
		m->rvec = x;
		m->uvec = y;
		m->fvec = z;
		return m;
	}
forward:
	if (vm_vec_normalize(&z) == 0)
		return m;
	m->fvec = z;
	if (z.x == 0 && z.z == 0) {			/* straight up or down */
		m->rvec.x = f1_0;
		m->uvec.z = z.y < 0 ? f1_0 : -f1_0;
		m->rvec.y = m->rvec.z = m->uvec.x = m->uvec.y = 0;
		return m;
	}
	x.x = z.z;
	x.y = 0;
	x.z = -z.x;
	vm_vec_normalize(&x);
	m->rvec = x;
	vm_vec_crossprod(&m->uvec, &z, &x);
	return m;
}

static __inline__ fix dot3(fix x, fix y, fix z, fix a, fix b, fix c)
{
	int h, l;
	QDOT(h, l, x, y, z, a, b, c);
	QFIX(h, l);
	return l;
}

vms_vector *vm_vec_rotate(vms_vector *d, vms_vector *s, vms_matrix *m)
{
	d->x = dot3(s->x, s->y, s->z, m->rvec.x, m->rvec.y, m->rvec.z);
	d->y = dot3(s->x, s->y, s->z, m->uvec.x, m->uvec.y, m->uvec.z);
	d->z = dot3(s->x, s->y, s->z, m->fvec.x, m->fvec.y, m->fvec.z);
	return d;
}

vms_matrix *vm_transpose_matrix(vms_matrix *m)
{
	fix t;
	t = m->uvec.x; m->uvec.x = m->rvec.y; m->rvec.y = t;
	t = m->fvec.x; m->fvec.x = m->rvec.z; m->rvec.z = t;
	t = m->fvec.y; m->fvec.y = m->uvec.z; m->uvec.z = t;
	return m;
}

vms_matrix *vm_copy_transpose_matrix(vms_matrix *d, vms_matrix *s)
{
	d->rvec.x = s->rvec.x; d->rvec.y = s->uvec.x; d->rvec.z = s->fvec.x;
	d->uvec.x = s->rvec.y; d->uvec.y = s->uvec.y; d->uvec.z = s->fvec.y;
	d->fvec.x = s->rvec.z; d->fvec.y = s->uvec.z; d->fvec.z = s->fvec.z;
	return d;
}

vms_matrix *vm_matrix_x_matrix(vms_matrix *d, vms_matrix *a, vms_matrix *b)
{
#define ROW(e,v) \
	d->rvec.e = dot3(a->rvec.e, a->uvec.e, a->fvec.e, b->rvec.x, b->rvec.y, b->rvec.z); \
	d->uvec.e = dot3(a->rvec.e, a->uvec.e, a->fvec.e, b->uvec.x, b->uvec.y, b->uvec.z); \
	d->fvec.e = dot3(a->rvec.e, a->uvec.e, a->fvec.e, b->fvec.x, b->fvec.y, b->fvec.z)
	ROW(x, 0);
	ROW(y, 0);
	ROW(z, 0);
	return d;
}

fixang vm_vec_delta_ang_norm(vms_vector *a, vms_vector *b, vms_vector *f)
{
	fixang r = fix_acos(vm_vec_dotprod(a, b));
	if (f) {
		vms_vector t;
		vm_vec_crossprod(&t, a, b);
		if (vm_vec_dotprod(&t, f) < 0)
			r = -r;
	}
	return r;
}

/* normalizes its arguments in place, as the original does */
fixang vm_vec_delta_ang(vms_vector *a, vms_vector *b, vms_vector *f)
{
	vm_vec_normalize(a);
	vm_vec_normalize(b);
	return vm_vec_delta_ang_norm(a, b, f);
}

fix vm_dist_to_plane(vms_vector *p, vms_vector *n, vms_vector *on)
{
	vms_vector t;
	vm_vec_sub(&t, p, on);
	return vm_vec_dotprod(&t, n);
}

vms_angvec *vm_extract_angles_vector(vms_angvec *a, vms_vector *v)
{
	vms_vector t;
	if (vm_vec_copy_normalize(&t, v) == 0)
		return a;
	a->b = 0;
	a->p = fix_asin(-t.y);
	a->h = (t.x | t.z) ? fix_atan2(t.z, t.x) : 0;
	return a;
}

/* ---- the C library's ---------------------------------------------------- */

static unsigned int seed = 1;

int logic_rand(void)
{
	seed = seed * 1103515245u + 12345u;
	return (seed >> 16) & 0x7fff;
}

void logic_srand(unsigned int s)
{
	seed = s;
}

void logic_sort(void *base, size_t n, size_t size, int (*cmp)(const void *, const void *))
{
	char *a = base, t[64];
	size_t i, j;
	for (i = 1; i < n; i++) {
		memcpy(t, a + i * size, size);
		for (j = i; j > 0 && cmp(a + (j - 1) * size, t) > 0; j--)
			memcpy(a + j * size, a + (j - 1) * size, size);
		memcpy(a + j * size, t, size);
	}
}
