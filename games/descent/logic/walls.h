/* What is worked out once a level about the cells' walls: walls.c, rays.c. */
#ifndef LOGIC_WALLS_H
#define LOGIC_WALLS_H

#include "types.h"
#include "inferno.h"
#include "error.h"
#include "segment.h"
#include "gameseg.h"

struct face {
	short x, y, z;			/* normal >> 2 */
	short bit;			/* as in facemask: 1 << (2 * side + face) */
	int base;			/* S / 4096, see walls.c */
};
struct cell {
	vms_vector centre, box;
	short faces;
	short any, all;			/* sides crossed with one face, or only with both: 1 << (2 * side) */
	struct face face[12];
};

extern struct cell walls_cell[MAX_SEGMENTS];
extern short walls_lowest[MAX_SEGMENTS][6];	/* the vertex the original measures from */
extern ubyte walls_squeezed[0x556];	/* 1 << (2 * side) to 1 << side */

/* The faces crossed by a ball (low half) and by its centre (high half). */
extern unsigned int walls_crossed(vms_vector *p, int segnum, fix rad);

/* The sides for these faces. */
static __inline__ int walls_sides(struct cell *c, int faces)
{
	return walls_squeezed[((faces | faces >> 1) & c->any) | (faces & faces >> 1 & c->all)];
}

/* get_seg_masks(p, segnum, 0).centermask != 0 */
static __inline__ int walls_outside(vms_vector *p, int segnum)
{
	unsigned int bits = walls_crossed(p, segnum, 0);
	return bits && walls_sides(&walls_cell[segnum], bits >> 16);
}

extern void rays_make(void);		/* rays.c; at the end of walls_make */

#endif
