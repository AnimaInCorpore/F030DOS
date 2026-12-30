/* On which side of its cell's walls is a point?  The original (get_seg_masks and
 * get_side_dists, GAMESEG.C) works out everything about the walls anew for each
 * question; here that is done once, at the end of validate_segment_all, for they
 * never move after it.  The answers are the original's, always.
 *
 * A face of a wall is crossed when dist < -250, by a ball when dist - rad < -250,
 * where dist = ((point - vertex) . normal) >> 16.  In three steps:
 *
 * 1. Every cell has a box around its centre whose points are clear of all faces.
 * 2. Else a rough distance from 16-bit factors, the point's offset t from the
 *    cell's centre >> 10 and the normal n >> 2.  In units of dist / 16:
 *      exact   V = (S + n.t) / 4096, S being that product for the centre
 *      rough   v = (n >> 2).(t >> 10) + floor(S / 4096)
 *    Rounding takes less than 1024 off t and less than 4 off n, so with
 *    |n >> 2| <= 16384 and |t >> 10| <= 32768 the two are less than
 *    3 * (4 * 16384 * 1024 + 1024 * 4 * 32768 + 4 * 1024) / 4096 + 1 < DOUBT apart.
 * 3. If that leaves it open, or t is too large, the original's sum. */
#include "walls.h"

#define TOLERANCE	250		/* PLANE_DIST_TOLERANCE */
#define DOUBT		147472		/* 0.14 of a unit; a cell is some 20 across */
#define LARGE		(1 << 25)	/* 512 units */

int walls_mode = 1;			/* 0 the original, 1 this one, 2 both, compared */
unsigned int walls_count[5];		/* mode 2: questions, clear by box, faces, exact, different answers */

struct cell walls_cell[MAX_SEGMENTS];
short walls_lowest[MAX_SEGMENTS][6];
ubyte walls_squeezed[0x556];

extern segmasks original_seg_masks(vms_vector *checkp, int segnum, fix rad);
extern ubyte original_side_dists(vms_vector *checkp, int segnum, fix *side_dists);

static void make_cell(int segnum)
{
	struct cell *c = &walls_cell[segnum];
	struct face *f = c->face;
	segment *s = &Segments[segnum];
	vms_vector size, v;
	long long top = 1, bottom = 1;		/* the box is top / bottom of the cell */
	int i, k, n, list[6], count, lowest, longest;

	compute_segment_center(&c->centre, s);
	size.x = size.y = size.z = 0;
	for (i = 0; i < 8; i++) {
		vm_vec_sub(&v, &Vertices[s->verts[i]], &c->centre);
		size.x = max(size.x, abs(v.x));
		size.y = max(size.y, abs(v.y));
		size.z = max(size.z, abs(v.z));
	}
	longest = max(size.x, max(size.y, size.z));
	c->any = c->all = 0;
	for (i = 0; i < 6; i++) {
		vms_vector *normal = s->sides[i].normals;
		create_abs_vertex_lists(&count, list, segnum, i);
		if (count == 2) {
			lowest = min(list[0], list[2]);
			if ((list[4] < list[1] ? vm_dist_to_plane(&Vertices[list[4]], &normal[0], &Vertices[lowest])
					: vm_dist_to_plane(&Vertices[list[1]], &normal[1], &Vertices[lowest])) > TOLERANCE)
				c->any |= 1 << 2 * i;	/* it pokes out */
			else
				c->all |= 1 << 2 * i;
		} else {
			lowest = list[0];
			for (k = 1; k < 4; k++)
				lowest = min(lowest, list[k]);
			c->any |= 1 << 2 * i;
		}
		walls_lowest[segnum][i] = lowest;
		vm_vec_sub(&v, &c->centre, &Vertices[lowest]);
		for (n = 0; n < count; n++, normal++, f++) {
			long long sum = (long long)v.x * normal->x + (long long)v.y * normal->y + (long long)v.z * normal->z;
			long long reach = (long long)size.x * abs(normal->x) + (long long)size.y * abs(normal->y)
				+ (long long)size.z * abs(normal->z);
			int length = abs(normal->x) + abs(normal->y) + abs(normal->z);
			f->x = normal->x >> 2;
			f->y = normal->y >> 2;
			f->z = normal->z >> 2;
			f->bit = 1 << (2 * i + n);
			f->base = (int)(sum >> 12);
			/* So far may the box reach towards this face.  Less the
			 * radius on each axis it keeps a ball clear too, but for
			 * what a normal may be shorter than 1. */
			sum = (sum >> 16) + TOLERANCE - 4;
			if (length < F1_0)
				sum -= ((long long)longest * (F1_0 - length) >> 16) + 1;
			reach = (reach >> 16) + 1;
			if (sum * bottom < top * reach) {
				top = sum;
				bottom = reach;
			}
		}
	}
	c->faces = f - c->face;
	if (top <= 0)
		c->box.x = c->box.y = c->box.z = -1;
	else {
		c->box.x = (int)(size.x * top / bottom) - 1;
		c->box.y = (int)(size.y * top / bottom) - 1;
		c->box.z = (int)(size.z * top / bottom) - 1;
	}
}

void walls_make(void)
{
	int i, k;
	for (i = 0; i < 64; i++) {
		int spread = 0;
		for (k = 0; k < 6; k++)
			if (i & 1 << k)
				spread |= 1 << 2 * k;
		walls_squeezed[spread] = i;
	}
	for (i = 0; i <= Highest_segment_index; i++)
		make_cell(i);
	rays_make();
}

static fix distance(vms_vector *p, int segnum, int side, int face)
{
	return vm_dist_to_plane(p, &Segments[segnum].sides[side].normals[face], &Vertices[walls_lowest[segnum][side]]);
}

/* Faces crossed: by the ball in the low half, by its centre in the high one. */
static unsigned int exact(vms_vector *p, int segnum, int bit, fix rad)
{
	int i = 0;
	fix dist;
	while (!(bit >> i & 1))
		i++;
	dist = distance(p, segnum, i >> 1, i & 1);
	walls_count[3]++;
	return (dist < -TOLERANCE ? bit << 16 : 0) | (dist - rad < -TOLERANCE ? bit : 0);
}

/* The rough distance and the face's bit; f moves on to the next one.  GCC would
 * take 32-bit multiplications, 44 clocks instead of 28. */
#ifdef __mc68000__
#define ROUGH(f, a, b, d, v, which) do { int part_; \
	__asm__("move.w	(%0)+,%1\n\tmuls.w	%4,%1\n\tmove.w	(%0)+,%2\n\tmuls.w	%5,%2\n\tadd.l	%2,%1\n\t" \
		"move.w	(%0)+,%2\n\tmuls.w	%6,%2\n\tadd.l	%2,%1\n\tmove.w	(%0)+,%3\n\tadd.l	(%0)+,%1" \
		: "+a" (f), "=&d" (v), "=&d" (part_), "=&d" (which) : "d" (a), "d" (b), "d" (d), "m" (*(f)) : "cc"); } while (0)
#else
#define ROUGH(f, a, b, d, v, which) \
	((v) = (a) * (f)->x + (b) * (f)->y + (d) * (f)->z + (f)->base, (which) = (f)->bit, (f)++)
#endif

static __inline__ unsigned int crossed(vms_vector *p, int segnum, fix rad)
{
	struct cell *c = &walls_cell[segnum];
	struct face *f = c->face;
	int x = p->x - c->centre.x, y = p->y - c->centre.y, z = p->z - c->centre.z, n = c->faces;
	unsigned int bits = 0;

	if ((unsigned int)rad < LARGE) {
		fix most = c->box.x - rad;
		if (x <= most && -x <= most) {
			most = c->box.y - rad;
			if (y <= most && -y <= most) {
				most = c->box.z - rad;
				if (z <= most && -z <= most) {
					if (walls_mode == 2)
						walls_count[1]++;
					return 0;
				}
			}
		}
		if ((unsigned int)(x + LARGE) < 2 * LARGE && (unsigned int)(y + LARGE) < 2 * LARGE
				&& (unsigned int)(z + LARGE) < 2 * LARGE) {
			short a = x >> 10, b = y >> 10, d = z >> 10;
			int clear = 16 * (rad - TOLERANCE) + DOUBT, behind = -16 * TOLERANCE - DOUBT;
			do {
				int v;
				short bit;
				ROUGH(f, a, b, d, v, bit);
				if (v <= clear) {
					if (v < behind)
						bits |= bit << 16 | bit;
					else if (v > behind + 2 * DOUBT && v < clear - 2 * DOUBT)
						bits |= bit;
					else
						bits |= exact(p, segnum, bit, rad);
				}
			} while (--n);
			return bits;
		}
	}
	do {
		bits |= exact(p, segnum, f->bit, rad);
		f++;
	} while (--n);
	return bits;
}

unsigned int walls_crossed(vms_vector *p, int segnum, fix rad)
{
	return crossed(p, segnum, rad);
}

segmasks get_seg_masks(vms_vector *checkp, int segnum, fix rad)
{
	segmasks m;
	unsigned int bits;

	if (!walls_mode)
		return original_seg_masks(checkp, segnum, rad);
	bits = crossed(checkp, segnum, rad);
	m.facemask = m.sidemask = m.centermask = 0;
	if (bits) {
		m.facemask = bits & 0xfff;
		m.sidemask = walls_sides(&walls_cell[segnum], bits & 0xfff);
		if (bits >> 16)
			m.centermask = walls_sides(&walls_cell[segnum], bits >> 16);
	}
	if (walls_mode == 2) {
		segmasks o = original_seg_masks(checkp, segnum, rad);
		walls_count[0]++;
		walls_count[2] += walls_cell[segnum].faces;
		walls_count[4] += o.facemask != m.facemask || o.sidemask != m.sidemask || o.centermask != m.centermask;
	}
	return m;
}

ubyte get_side_dists(vms_vector *checkp, int segnum, fix *side_dists)
{
	unsigned int faces;
	int i;
	ubyte mask;

	if (!walls_mode)
		return original_side_dists(checkp, segnum, side_dists);
	faces = crossed(checkp, segnum, 0) >> 16;
	for (i = 0; i < 6; i++) {
		int two = faces >> 2 * i & 3;
		side_dists[i] = 0;
		if (two & 1)
			side_dists[i] += distance(checkp, segnum, i, 0);
		if (two & 2)
			side_dists[i] += distance(checkp, segnum, i, 1);
		if (two == 3)
			side_dists[i] /= 2;
	}
	mask = faces ? walls_sides(&walls_cell[segnum], faces) : 0;
	if (walls_mode == 2) {
		fix d[6];
		int same = original_side_dists(checkp, segnum, d) == mask;
		for (i = 0; i < 6; i++)
			same &= d[i] == side_dists[i];
		walls_count[0]++;
		walls_count[2] += walls_cell[segnum].faces;
		walls_count[4] += !same;
	}
	return mask;
}
