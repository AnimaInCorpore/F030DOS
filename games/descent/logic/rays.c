/* What does something moving from p0 to p1 hit first?  The original
 * (find_vector_intersection and fvi_sub, FVI.C) with the same answers from less
 * work.  It walks from cell to cell in the same order, for the order decides.
 *
 *  - What does not change about a cell's faces is worked out once a level.
 *  - A point of contact outside an edge of the face: most are farther outside
 *    than the radius, seen in two dimensions.  In three they are no nearer, so
 *    no square root is needed to say that the edge is not touched.
 *  - A passage only has to be hit; where, only matters for a wall.
 *  - Distances, for the nearest of several hits, only when there are several.
 *  - Objects are first compared with the box around the whole way.
 *
 * What is rare or odd goes to the original's own functions.
 *
 * And trace_segs (GAMESEG.C), the search from neighbour to neighbour for the cell a
 * point is in: when it is in none of them, the original enters the same cells over
 * and over, 6,300 times in one step of level 7. */
#include "walls.h"
#include "fvi.h"
#include "object.h"
#include "wall.h"
#include "laser.h"
#include "robot.h"
#include "player.h"
#include "collide.h"
#include "logic.h"

#define MAX_SEGS_VISITED 100		/* FVI.C's */
#define IT_NONE 0
#define IT_FACE 1
#define IT_EDGE 2
#define SLACK	4096			/* 1/16 of a unit: far more than the original's rounding, */
#define LONGEST	(1000 * F1_0)		/* with edges up to this; */
#define THICKEST (30 * F1_0)		/* with radii up to this their product has 32 bits */

struct plate {				/* a face of a cell */
	vms_vector normal;
	int high, low;			/* normal . the lowest vertex, all 64 bits */
	short i, j;			/* the two axes it is looked at along, as offsets into a vector */
	short corners, face;
	vms_vector *corner[5];		/* the first one again at the end */
	fix reach[4];			/* the edges' lengths in i and j, or a little more */
};

int rays_mode = 1;			/* 0 the original, 1 this one, 2 both, compared */
unsigned int rays_count[8];		/* mode 2: rays, different answers, left to the original, faces, by an
					 * edge, exactly; cells searched for, different answers */
#ifdef __mc68000__
#define COUNT(i) ((void)0)
#else
#define COUNT(i) (rays_count[i]++)
#endif

static struct plate *plates;
static struct plate *first[MAX_SEGMENTS];
static byte place[MAX_SEGMENTS][12];	/* 2 * side + face to the plate */
static int usable;

extern int Physics_cheat_flag, disable_new_fvi_stuff;
extern int n_segs_visited, fvi_nest_count;
extern short segs_visited[MAX_SEGS_VISITED];
extern int fvi_hit_object, fvi_hit_seg, fvi_hit_side, fvi_hit_side_seg, fvi_hit_seg2;
extern vms_vector wall_norm;
extern int oflow_check(fix a, fix b);
extern int fvi_original(fvi_query *fq, fvi_info *hit_data);
extern int check_line_to_face(vms_vector *newp, vms_vector *p0, vms_vector *p1, segment *seg, int side, int facenum, int nv, fix rad);
extern int special_check_line_to_face(vms_vector *newp, vms_vector *p0, vms_vector *p1, segment *seg, int side, int facenum, int nv, fix rad);
extern int check_vector_to_sphere_1(vms_vector *intp, vms_vector *p0, vms_vector *p1, vms_vector *sphere_pos, fix sphere_rad);
extern int check_trans_wall(vms_vector *pnt, segment *seg, int sidenum, int facenum);
extern int obj_in_list(int objnum, int *obj_list);
extern int laser_are_related(int o1, int o2);
extern ulong quad_sqrt(long low, long high);
extern ubyte get_side_dists(vms_vector *checkp, int segnum, fix *side_dists);
extern int original_trace_segs(vms_vector *p0, int oldsegnum);

#define AT(v, offset) (*(fix *)((char *)(v) + (offset)))
/* h:l = a . b */
#define DOT(h, l, a, b) do { int h_, l_; \
	QMUL(h, l, (a)->x, (b)->x); \
	QMUL(h_, l_, (a)->y, (b)->y); QADD(h, l, h_, l_); \
	QMUL(h_, l_, (a)->z, (b)->z); QADD(h, l, h_, l_); } while (0)

/* ---- once a level ------------------------------------------------------- */

void rays_make(void)
{
	static short axes[3][2] = {{8, 4}, {0, 8}, {4, 0}};	/* ij_table, in bytes */
	struct plate *f;
	int s, side, n, k, total = 0;

	for (s = 0; s <= Highest_segment_index; s++)
		total += walls_cell[s].faces;
	free(plates);
	f = plates = malloc(total * sizeof *plates);
	usable = plates != NULL;
	for (s = 0; s < Num_vertices; s++)
		if (abs(Vertices[s].x) >> 29 || abs(Vertices[s].y) >> 29 || abs(Vertices[s].z) >> 29)
			usable = 0;
	if (!usable)
		return;
	for (s = 0; s <= Highest_segment_index; s++) {
		first[s] = f;
		for (side = 0; side < 6; side++) {
			int count, list[6];
			create_abs_vertex_lists(&count, list, s, side);
			for (n = 0; n < count; n++, f++) {
				vms_vector size;
				int biggest;
				place[s][2 * side + n] = f - first[s];
				f->normal = Segments[s].sides[side].normals[n];
				DOT(f->high, f->low, &f->normal, &Vertices[walls_lowest[s][side]]);
				f->corners = count == 1 ? 4 : 3;
				f->face = n;
				/* as check_point_to_face chooses them */
				size.x = abs(f->normal.x);
				size.y = abs(f->normal.y);
				size.z = abs(f->normal.z);
				if (size.x > size.y)
					biggest = size.x > size.z ? 0 : 2;
				else
					biggest = size.y > size.z ? 1 : 2;
				k = AT(&f->normal, 4 * biggest) <= 0;
				f->i = axes[biggest][k];
				f->j = axes[biggest][!k];
				for (k = 0; k < f->corners; k++)
					f->corner[k] = &Vertices[list[3 * n + k]];
				f->corner[k] = f->corner[0];
				for (k = 0; k < f->corners; k++) {
					fix a = abs(AT(f->corner[k + 1], f->i) - AT(f->corner[k], f->i));
					fix b = abs(AT(f->corner[k + 1], f->j) - AT(f->corner[k], f->j));
					/* long + 0.4143 short is never less than the length */
					f->reach[k] = max(a, b) + fixmul(min(a, b), 27152) + 2;
					if (f->reach[k] > LONGEST)
						usable = 0;
				}
			}
		}
	}
}

/* ---- one ray ------------------------------------------------------------ */

static struct {
	vms_vector *p0, *p1;
	vms_vector way;			/* p1 - p0 */
	vms_vector low, high;		/* the box around it */
	vms_vector direction;		/* if known: length >= 0 */
	fix length;
	fix rad;
	int objnum, *ignore, flags;
	object *obj;
	int robots;			/* it may hit: 0 no robots, 1 those with claws, 2 all */
	vms_vector *normal;		/* the wall hit last; NULL: wall_norm as it was */
	vms_vector known;		/* a point known to be in the cell known_seg */
	int known_seg;
} ray;

/* check_line_to_face without the point it is hit at; num / den of the way is.
 * -1: ask the original. */
static __inline__ int touches(struct plate *f, fix rad, fix *numerator, fix *denominator)
{
	vms_vector *p0 = ray.p0, **corner = f->corner;
	fix num, den, ci, cj, v0i, v0j, d;
	int h, l, i = f->i, j = f->j, n = f->corners;

	DOT(h, l, &f->normal, p0);
	QSUB(h, l, f->high, f->low);
	QFIX(h, l);
	num = l - rad;
	DOT(h, l, &f->normal, &ray.way);
	QFIX(h, l);
	den = -l;
	if (den <= 0)
		return den ? -1 : IT_NONE;
	if (num > den)
		return IT_NONE;
	if (-num > den) {
		fix k;
		if (-num >> 15 >= den)
			return IT_NONE;
		k = fixdiv(num, den);
		if (oflow_check(ray.way.x, k) || oflow_check(ray.way.y, k) || oflow_check(ray.way.z, k))
			return IT_NONE;
	}
	*numerator = num;
	*denominator = den;
	ci = AT(p0, i) + fixmuldiv(AT(&ray.way, i), num, den);
	cj = AT(p0, j) + fixmuldiv(AT(&ray.way, j), num, den);
	if (rad) {
		ci += fixmul(AT(&f->normal, i), -rad);
		cj += fixmul(AT(&f->normal, j), -rad);
	}
	v0i = AT(*corner, i);
	v0j = AT(*corner, j);
	corner++;
	do {
		fix v1i = AT(*corner, i), v1j = AT(*corner, j);
		d = fixmul(ci - v0i, v1j - v0j) - fixmul(cj - v0j, v1i - v0i);
		if (d < 0)
			goto outside;
		v0i = v1i;
		v0j = v1j;
		corner++;
	} while (--n);
	return IT_FACE;

outside:
	COUNT(4);
	if (fixmul(rad + SLACK, f->reach[f->corners - n]) < -d - 4)
		return IT_NONE;
	{
		vms_vector c, edge, from;
		fix edge_length;
		COUNT(5);
		c.x = p0->x + fixmuldiv(ray.way.x, num, den);
		c.y = p0->y + fixmuldiv(ray.way.y, num, den);
		c.z = p0->z + fixmuldiv(ray.way.z, num, den);
		if (rad)
			vm_vec_scale_add2(&c, &f->normal, -rad);
		vm_vec_sub(&from, &c, corner[-1]);
		edge_length = vm_vec_normalized_dir(&edge, corner[0], corner[-1]);
		d = vm_vec_dot(&edge, &from);
		if (d < 0 || d > edge_length)		/* its ends do not count */
			return IT_NONE;
		vm_vec_scale_add(&from, corner[-1], &edge, d);
		return vm_vec_dist(&c, &from) <= rad ? IT_EDGE : IT_NONE;
	}
}

/* check_vector_to_sphere_1 */
static fix sphere(vms_vector *hit, vms_vector *pos, fix rad)
{
	vms_vector w, off;
	fix along, dist, start;
	int h, l, h2, l2;

	if (ray.length < 0)
		ray.length = vm_vec_copy_normalize(&ray.direction, &ray.way);
	if (ray.length == 0)
		return check_vector_to_sphere_1(hit, ray.p0, ray.p1, pos, rad);
	vm_vec_sub(&w, pos, ray.p0);
	DOT(h, l, &ray.direction, &w);
	QFIX(h, l);
	along = l;
	if (along < 0 || along > ray.length + rad)
		return 0;
	off.x = fixmul(ray.direction.x, along) - w.x;
	off.y = fixmul(ray.direction.y, along) - w.y;
	off.z = fixmul(ray.direction.z, along) - w.z;
	DOT(h, l, &off, &off);
	QMUL(h2, l2, rad + 16, rad + 16);		/* the root may be off by one */
	if (h > h2)
		return 0;
	dist = quad_sqrt(l, h);
	if (dist >= rad)
		return 0;
	start = along - fix_sqrt(fixmul(rad, rad) - fixmul(dist, dist));
	if (start > ray.length || start < 0) {
		*hit = *ray.p0;
		return 1;
	}
	vm_vec_scale_add(hit, ray.p0, &ray.direction, start);
	return start;
}

/* fvi_sub's look at one object: the distance to it, or 0 */
static __inline__ fix object_hit(vms_vector *hit, object *o, int objnum)
{
	object *me = ray.obj;
	fix rad, size, far;

	if (o->flags & OF_SHOULD_BE_DEAD || o == me)
		return 0;
	if (o->type == OBJ_ROBOT && ray.robots < 2 && !(ray.robots && Robot_info[o->id].attack_type))
		return 0;
	if (CollisionResult[me->type][o->type] == RESULT_NOTHING && CollisionResult[o->type][me->type] == RESULT_NOTHING)
		return 0;
	/* The point nearest to it lies on the way or up to a radius behind its end,
	 * and it is less than a radius from there. */
	size = o->size;
	far = 2 * (size + ray.rad) + SLACK;
	if (o->pos.x - ray.high.x > far || ray.low.x - o->pos.x > far
			|| o->pos.y - ray.high.y > far || ray.low.y - o->pos.y > far
			|| o->pos.z - ray.high.z > far || ray.low.z - o->pos.z > far)
		return 0;
	if (ray.ignore && obj_in_list(objnum, ray.ignore))
		return 0;
	if (laser_are_related(objnum, ray.objnum))
		return 0;

	rad = ray.rad;
	if (me->type == OBJ_ROBOT && Robot_info[me->id].attack_type)
		rad = rad * 3 / 4;
	if (me->type == OBJ_PLAYER && (o->type == OBJ_PLAYER || (Game_mode & GM_MULTI_COOP && o->type == OBJ_WEAPON
			&& o->ctype.laser_info.parent_type == OBJ_PLAYER)))
		rad = ray.rad / 2;
	if (o->type == OBJ_ROBOT && Robot_info[o->id].attack_type)
		size = size * 3 / 4;
	if (o->type == OBJ_PLAYER && (me->type == OBJ_PLAYER || (Game_mode & GM_MULTI_COOP && me->type == OBJ_WEAPON
			&& me->ctype.laser_info.parent_type == OBJ_PLAYER)))
		size = size / 2;
	return sphere(hit, &o->pos, size + rad);
}

/* fvi_sub */
static int search(vms_vector *intp, int *ints, int startseg, int *seglist, int *n_segs, int entry_seg)
{
	segment *seg = &Segments[startseg];
	unsigned int bits;
	int endmask, startmask = -1, side, hit_type = HIT_NONE, hit_seg = -1, hit_none_seg = -1, hit_none_n_segs = 0;
	int hit_none_seglist[MAX_FVI_SEGS], nested = fvi_nest_count;
	vms_vector hit_point, closest;
	fix d, closest_d = -1;			/* -1: not worked out yet */
	byte *at;

	if (seglist)
		*seglist = startseg;
	*n_segs = 1;
	fvi_nest_count++;

	if (ray.flags & FQ_CHECK_OBJS) {
		int objnum;
		for (objnum = seg->objects; objnum != -1; objnum = Objects[objnum].next) {
			d = object_hit(&hit_point, &Objects[objnum], objnum);
			if (d && (hit_type == HIT_NONE || d < closest_d)) {
				fvi_hit_object = objnum;
				closest_d = d;
				closest = hit_point;
				hit_type = HIT_OBJECT;
			}
		}
	}
	/* from here on, also in the next cells */
	if (CollisionResult[ray.obj->type][OBJ_WALL] == RESULT_NOTHING)
		ray.rad = 0;

	bits = walls_crossed(ray.p1, startseg, ray.rad);
	if (!(bits >> 16) || !walls_sides(&walls_cell[startseg], bits >> 16))
		hit_none_seg = startseg;
	endmask = bits & 0xfff;

	for (side = 0, at = place[startseg]; endmask; endmask >>= 2, side++, at += 2) {
		int n;
		if (!(endmask & 3) || seg->children[side] == entry_seg)
			continue;
		for (n = 0; n < 2; n++) {
			struct plate *f;
			fix num, den;
			int kind, child, whole = 0, open;

			if (!(endmask >> n & 1))
				continue;
			f = first[startseg] + at[n];
			COUNT(3);
			if (!disable_new_fvi_stuff && startmask < 0)
				startmask = walls_crossed(ray.p0, startseg, ray.rad) & 0xfff;
			if (!disable_new_fvi_stuff && startmask >> (2 * side + n) & 1) {
				kind = special_check_line_to_face(&hit_point, ray.p0, ray.p1, seg, side, n, f->corners, ray.rad);
				whole = 1;
			} else {
				kind = touches(f, ray.rad, &num, &den);
				if (kind < 0) {
					kind = check_line_to_face(&hit_point, ray.p0, ray.p1, seg, side, n, f->corners, ray.rad);
					whole = 1;
				}
			}
			if (kind == IT_NONE)
				continue;

			child = seg->children[side];
			if (child >= 0 && seg->sides[side].wall_num == -1)
				open = 1;
			else {
				int wid = WALL_IS_DOORWAY(seg, side);
				if (!whole) {
					hit_point.x = ray.p0->x + fixmuldiv(ray.way.x, num, den);
					hit_point.y = ray.p0->y + fixmuldiv(ray.way.y, num, den);
					hit_point.z = ray.p0->z + fixmuldiv(ray.way.z, num, den);
				}
				open = wid & WID_FLY_FLAG || (wid == WID_TRANSPARENT_WALL && (ray.flags & FQ_TRANSWALL
					|| (ray.flags & FQ_TRANSPOINT && check_trans_wall(&hit_point, seg, side, n))));
			}
			if (open) {
				vms_vector sub_point, *save_normal = ray.normal;
				int sub_type, sub_seg, save_object = fvi_hit_object, i;
				int sub_seglist[MAX_FVI_SEGS], sub_n_segs;

				for (i = 0; i < n_segs_visited && child != segs_visited[i]; i++)
					;
				if (i != n_segs_visited)
					continue;
				segs_visited[n_segs_visited++] = child;
				if (n_segs_visited >= MAX_SEGS_VISITED)
					goto quit_looking;
				sub_type = search(&sub_point, &sub_seg, child, seglist ? sub_seglist : NULL, &sub_n_segs, startseg);
				if (sub_type == HIT_NONE) {
					ray.normal = save_normal;
					if (sub_seg != -1)
						hit_none_seg = sub_seg;
					if (seglist) {
						int ii;
						for (ii = 0; ii < sub_n_segs && ii < MAX_FVI_SEGS - 1; ii++)
							hit_none_seglist[ii] = sub_seglist[ii];
					}
					hit_none_n_segs = sub_n_segs;
					continue;
				}
				d = -1;
				if (hit_type != HIT_NONE) {
					if (closest_d < 0)
						closest_d = vm_vec_dist(&closest, ray.p0);
					d = vm_vec_dist(&sub_point, ray.p0);
					if (d >= closest_d) {
						ray.normal = save_normal;
						fvi_hit_object = save_object;
						continue;
					}
				}
				closest_d = d;
				closest = sub_point;
				hit_type = sub_type;
				if (sub_seg != -1)
					hit_seg = sub_seg;
				if (seglist) {
					int ii;			/* i, not ii, is the original's */
					for (ii = 0; i < sub_n_segs && *n_segs < MAX_FVI_SEGS - 1; )
						seglist[(*n_segs)++] = sub_seglist[ii++];
				}
				continue;
			}

			/* a wall: the nearest so far? */
			d = -1;
			if (hit_type != HIT_NONE) {
				if (closest_d < 0)
					closest_d = vm_vec_dist(&closest, ray.p0);
				d = vm_vec_dist(&hit_point, ray.p0);
				if (d >= closest_d)
					continue;
			}
			closest_d = d;
			closest = hit_point;
			hit_type = HIT_WALL;
			ray.normal = &f->normal;
			if (!walls_outside(&hit_point, startseg)) {
				hit_seg = startseg;
				ray.known = hit_point;
				ray.known_seg = startseg;
			} else
				fvi_hit_seg2 = startseg;
			fvi_hit_seg = hit_seg;
			fvi_hit_side = side;
			fvi_hit_side_seg = startseg;
		}
	}

quit_looking:
	if (hit_type == HIT_NONE) {
		*intp = *ray.p1;
		*ints = hit_none_seg;
		if (hit_none_seg != -1) {
			if (seglist) {
				int i;
				for (i = 0; i < hit_none_n_segs && *n_segs < MAX_FVI_SEGS - 1; )
					seglist[(*n_segs)++] = hit_none_seglist[i++];
			}
		} else if (nested)
			*n_segs = 0;
	} else {
		*intp = closest;
		if (hit_seg == -1)
			*ints = fvi_hit_seg2 != -1 ? fvi_hit_seg2 : hit_none_seg;
		else
			*ints = hit_seg;
	}
	return hit_type;
}

static int fast(fvi_query *fq, fvi_info *hit)
{
	int hit_type, hit_seg, hit_seg2 = -1, *seglist = fq->flags & FQ_GET_SEGLIST ? hit->seglist : NULL, i;
	vms_vector point;

	ray.p0 = fq->p0;
	ray.p1 = fq->p1;
	vm_vec_sub(&ray.way, ray.p1, ray.p0);
	if (!usable || (unsigned int)fq->rad > THICKEST || fq->thisobjnum < 0 || Physics_cheat_flag == 0xBADA55
			|| abs(ray.way.x) >> 29 || abs(ray.way.y) >> 29 || abs(ray.way.z) >> 29) {
		COUNT(2);
		return fvi_original(fq, hit);
	}

	fvi_hit_seg = fvi_hit_side = fvi_hit_object = -1;
	if (walls_outside(fq->p0, fq->startseg)) {
		hit->hit_type = HIT_BAD_P0;
		hit->hit_pnt = *fq->p0;
		hit->hit_seg = fq->startseg;
		hit->hit_side = hit->hit_object = 0;
		hit->hit_side_seg = -1;
		return HIT_BAD_P0;
	}

	if (ray.way.x < 0) { ray.low.x = ray.p1->x; ray.high.x = ray.p0->x; } else { ray.low.x = ray.p0->x; ray.high.x = ray.p1->x; }
	if (ray.way.y < 0) { ray.low.y = ray.p1->y; ray.high.y = ray.p0->y; } else { ray.low.y = ray.p0->y; ray.high.y = ray.p1->y; }
	if (ray.way.z < 0) { ray.low.z = ray.p1->z; ray.high.z = ray.p0->z; } else { ray.low.z = ray.p0->z; ray.high.z = ray.p1->z; }
	ray.length = -1;
	ray.rad = fq->rad;
	ray.objnum = fq->thisobjnum;
	ray.obj = &Objects[ray.objnum];
	ray.robots = ray.obj->type != OBJ_ROBOT ? 2 : Robot_info[ray.obj->id].attack_type != 0;
	ray.ignore = fq->ignore_obj_list;
	ray.flags = fq->flags;
	ray.normal = NULL;
	ray.known_seg = -1;
	segs_visited[0] = fq->startseg;
	n_segs_visited = 1;
	fvi_nest_count = 0;
	fvi_hit_seg2 = -1;

	hit_type = search(&point, &hit_seg2, fq->startseg, seglist, &hit->n_segs, -2);
	/* with nothing hit, p1 was found to be in that cell */
	if (hit_seg2 != -1 && (hit_type == HIT_NONE || (hit_seg2 == ray.known_seg && point.x == ray.known.x
			&& point.y == ray.known.y && point.z == ray.known.z) || !walls_outside(&point, hit_seg2)))
		hit_seg = hit_seg2;
	else
		hit_seg = find_point_seg(&point, fq->startseg);
	if (hit_type == HIT_WALL && hit_seg == -1)
		if (fvi_hit_seg2 != -1 && !walls_outside(&point, fvi_hit_seg2))
			hit_seg = fvi_hit_seg2;

	if (hit_seg == -1) {			/* once more, as a point */
		int new_seg = -1;
		vms_vector new_point;
		ray.rad = 0;
		search(&new_point, &new_seg, fq->startseg, seglist, &hit->n_segs, -2);
		if (new_seg != -1) {
			hit_seg = new_seg;
			point = new_point;
		}
	}
	if (hit_seg != -1 && seglist) {
		if (hit_seg != seglist[hit->n_segs - 1] && hit->n_segs < MAX_FVI_SEGS - 1)
			seglist[hit->n_segs++] = hit_seg;
		for (i = 0; i < hit->n_segs && i < MAX_FVI_SEGS - 1; i++)
			if (seglist[i] == hit_seg) {
				hit->n_segs = i + 1;
				break;
			}
	}
	if (ray.normal)
		wall_norm = *ray.normal;
	hit->hit_type = hit_type;
	hit->hit_pnt = point;
	hit->hit_seg = hit_seg;
	hit->hit_side = fvi_hit_side;
	hit->hit_side_seg = fvi_hit_side_seg;
	hit->hit_object = fvi_hit_object;
	hit->hit_wallnorm = wall_norm;
	return hit_type;
}

/* ---- the cell a point is in --------------------------------------------- */

static unsigned int failed[MAX_SEGMENTS], search_number;

static int trace(vms_vector *p, int segnum)
{
	segment *seg = &Segments[segnum];
	fix dists[6];
	int mask = get_side_dists(p, segnum, dists), i, best, found;

	if (!mask)
		return segnum;
	for (;;) {
		fix least = 0;
		best = -1;
		for (i = 0; i < 6; i++)
			if (mask >> i & 1 && seg->children[i] > -1 && dists[i] < least) {
				least = dists[i];
				best = i;
			}
		if (best < 0)
			break;
		dists[best] = 0;
		i = seg->children[best];
		if (failed[i] != search_number && (found = trace(p, i)) != -1)
			return found;
	}
	failed[segnum] = search_number;		/* for this point it would fail again */
	return -1;
}

int trace_segs(vms_vector *p, int segnum)
{
	static int inside;			/* the original calls this one for the next cell */
	int mine, theirs;

	if (rays_mode == 0 || inside)
		return original_trace_segs(p, segnum);
	search_number++;
	mine = trace(p, segnum);
	if (rays_mode == 2) {
		inside = 1;
		theirs = original_trace_segs(p, segnum);
		inside = 0;
		rays_count[6]++;
		rays_count[7] += mine != theirs;
	}
	return mine;
}

/* ---- both --------------------------------------------------------------- */

#define SAME(a, b) (memcmp(&(a), &(b), sizeof(a)) == 0)

int rays_find(fvi_query *fq, fvi_info *hit)
{
	static fvi_info mine;
	vms_vector old_norm = wall_norm, my_norm;
	int old_side_seg = fvi_hit_side_seg, mine_type, type, same, i;

	if (rays_mode == 0)
		return fvi_original(fq, hit);
	if (rays_mode == 1)
		return fast(fq, hit);
	mine_type = fast(fq, &mine);
	my_norm = wall_norm;
	wall_norm = old_norm;
	fvi_hit_side_seg = old_side_seg;
	type = fvi_original(fq, hit);
	same = type == mine_type && type == mine.hit_type && SAME(hit->hit_pnt, mine.hit_pnt) && hit->hit_seg == mine.hit_seg
		&& hit->hit_side == mine.hit_side && hit->hit_side_seg == mine.hit_side_seg && hit->hit_object == mine.hit_object;
	if (type != HIT_BAD_P0) {
		same = same && SAME(hit->hit_wallnorm, mine.hit_wallnorm) && SAME(wall_norm, my_norm) && hit->n_segs == mine.n_segs;
		if (fq->flags & FQ_GET_SEGLIST)
			for (i = 0; i < hit->n_segs; i++)
				same = same && hit->seglist[i] == mine.seglist[i];
	}
	rays_count[0]++;
	if (!same && rays_count[1]++ < 5)
		printf("ray %u differs: type %d %d, cell %d %d, side %d %d, object %d %d, cells %d %d, rad %d, flags %d\n", rays_count[0],
			type, mine_type, hit->hit_seg, mine.hit_seg, hit->hit_side, mine.hit_side, hit->hit_object, mine.hit_object,
			hit->n_segs, mine.n_segs, fq->rad, fq->flags);
	return type;
}
