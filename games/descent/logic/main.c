/* Descent's game logic without its pictures: starts a level as the original
 * does, lets a simple pilot fly and fight through it, and times the original's
 * own step of the game, picture by picture.  LOGIC.CFG: see run.py. */
#include "types.h"
#include "inferno.h"
#include "game.h"
#include "object.h"
#include "segment.h"
#include "gameseg.h"
#include "wall.h"
#include "switch.h"
#include "fuelcen.h"
#include "robot.h"
#include "weapon.h"
#include "powerup.h"
#include "ai.h"
#include "laser.h"
#include "effects.h"
#include "fireball.h"
#include "cntrlcen.h"
#include "collide.h"
#include "physics.h"
#include "player.h"
#include "controls.h"
#include "kconfig.h"
#include "hostage.h"
#include "morph.h"
#include "gamesave.h"
#include "gameseq.h"
#include "fvi.h"
#include "render.h"
#include "lighting.h"
#include "text.h"
#include "cfile.h"
#include "logic.h"

#define MAX_PICTURES 4000

int logic_profile, logic_verbose, logic_level_over;
unsigned int logic_time[P_PARTS], logic_count[P_PARTS];

static struct {		/* RESULT.BIN: this, then a record for every picture */
	unsigned int magic, planned, done, level, difficulty, rate, profile;
	unsigned int overflows, int3s, unexpected, over_at, moved, segments, vertices, robots, left;
} head;
static struct record {
	unsigned int hash, time, objects, robots, segment, fighting;
	unsigned int part[P_PARTS], count[P_PARTS];
	unsigned int prepared;		/* the first one's: how long walls_make took */
	unsigned int light;		/* set_dynamic_light, with the file of what is in view */
} result[MAX_PICTURES];

static int picture;

/* ---- the machine -------------------------------------------------------- */

#ifdef __mc68000__
#include <osbind.h>
long _stksize = 256 * 1024L;

extern void video_open(void), video_close(void), caches_on(void);	/* falcon.S */

/* 38400 a second: Timer C counts down from 192, then the 200 Hz interrupt
 * comes; not between the two, or time goes back by 5 ms */
unsigned int gettime(void)
{
	unsigned int t, v;
	do {
		t = *(volatile unsigned int *)0x4ba;
		v = 192 - *(volatile unsigned char *)0xfffffa23;
	} while (*(volatile unsigned char *)0xfffffa0d & 0x20 || t != *(volatile unsigned int *)0x4ba);
	return t * 192 + v;
}
#else
#include <time.h>
unsigned int gettime(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return (unsigned int)(t.tv_sec * 1000000000ull + t.tv_nsec);
}
#endif

static void save(void)
{
	FILE *f = fopen("RESULT.BIN", "wb");
	head.done = picture;
	head.overflows = logic_overflows;
	head.int3s = logic_int3s;
	head.unexpected = logic_unexpected;
	fwrite(&head, sizeof head, 1, f);
	fwrite(result, sizeof result[0], picture, f);	/* run.py waits for all of it */
	fclose(f);
}

/* ---- starting a level (GAME.C, GAMESEQ.C) ------------------------------- */

static void start_level(int level)
{
	static char no_text[] = "";
	char name[16];
	int i, k = 0, start = 0;
	player *p = &Players[Player_num];

	for (i = 0; i < 1024; i++)
		Text_string[i] = no_text;

	init_objects();
	hostage_init();
	init_special_effects();
	init_ai_system();
	init_exploding_walls();

	p->lives = 3;
	Current_level_num = level;
	sprintf(name, "level%02d.rdl", level);
	if (load_level(name))
		Error("%s does not load", name);

	/* the first player is the one; the places of others go */
	for (i = 0; i <= Highest_object_index; i++)
		if (Objects[i].type == OBJ_PLAYER || Objects[i].type == OBJ_GHOST) {
			if (!k++) {
				start = i;
				Objects[i].type = OBJ_PLAYER;
				Objects[i].id = Player_num;
			}
		}
	for (i = 0; i <= Highest_object_index; i++)
		if (i != start && (Objects[i].type == OBJ_PLAYER || Objects[i].type == OBJ_GHOST || Objects[i].type == OBJ_COOP))
			obj_delete(i);
	p->objnum = start;
	ConsoleObject = Viewer = &Objects[start];

	p->energy = p->shields = i2f(100);
	p->secondary_ammo[0] = 2 + NDL - Difficulty_level;
	p->primary_weapon_flags = HAS_LASER_FLAG;
	p->secondary_weapon_flags = HAS_CONCUSSION_FLAG;
	p->killer_objnum = -1;
	p->level = level;
	p->homing_object_dist = -F1_0;
	Primary_weapon = Secondary_weapon = 0;

	Fuelcen_control_center_destroyed = 0;
	init_robots_for_level();
	init_ai_objects();
	init_morphs();
	init_all_matcens();
	reset_special_effects();

	reset_player_object();
	ConsoleObject->control_type = CT_FLYING;
	ConsoleObject->movement_type = MT_PHYSICS;
	disable_matcens();
	clear_transient_objects(0);
	ai_reset_all_paths();
	ai_init_boss_for_ship();

	for (i = 0; i <= Highest_object_index; i++)
		if (Objects[i].type == OBJ_ROBOT)
			Objects[i].shields = Robot_info[Objects[i].id].strength;
	init_controlcen_for_level();
	preload_walls();
}

/* ---- the pilot ---------------------------------------------------------- */

static signed char hop[MAX_SEGMENTS];	/* the side to leave by, towards the goal */
static short queue[MAX_SEGMENTS];
static int goal_seg = -1, goal_obj = -1, goal_sig, goal_age;
static int avoid_sig[8], avoid_until[8], avoid_n;
static int target_sig = -1, target_age, last_seg = -1, seg_age, map_age;

static int passable(int s, int side)
{
	int w = Segments[s].sides[side].wall_num;
	if (Segments[s].children[side] < 0)
		return 0;
	if (w == -1)
		return 1;
	switch (Walls[w].type) {
		case WALL_DOOR:	return !(Walls[w].flags & WALL_DOOR_LOCKED);
		case WALL_NORMAL:
		case WALL_CLOSED:	return 0;
	}
	return 1;
}

static int is_exit(int s, int side)
{
	int w = Segments[s].sides[side].wall_num;
	return w != -1 && Walls[w].trigger != -1 && Triggers[Walls[w].trigger].flags & TRIGGER_EXIT;
}

static int avoided(int signature)
{
	int i;
	for (i = 0; i < 8; i++)
		if (avoid_sig[i] == signature && avoid_until[i] > picture)
			return 1;
	return 0;
}

static void avoid(int signature, int seconds)
{
	avoid_sig[avoid_n] = signature;
	avoid_until[avoid_n] = picture + seconds * head.rate;
	avoid_n = (avoid_n + 1) & 7;
}

/* nearest segment, through doors, with a robot; else the reactor; else the exit */
static void choose_goal(void)
{
	static char seen[MAX_SEGMENTS];
	int a = 0, b = 0, i, o, way, reactor = -1, way_out = -1;

	memset(seen, 0, sizeof seen);
	queue[b++] = ConsoleObject->segnum;
	seen[ConsoleObject->segnum] = 1;
	goal_obj = goal_seg = -1;
	goal_age = 0;
	while (a < b) {
		int s = queue[a++];
		for (o = Segments[s].objects; o != -1; o = Objects[o].next) {
			if (Objects[o].type == OBJ_ROBOT && !avoided(Objects[o].signature)) {
				goal_obj = o;
				goal_sig = Objects[o].signature;
				goal_seg = s;
				return;
			}
			if (Objects[o].type == OBJ_CNTRLCEN && !Fuelcen_control_center_destroyed && !avoided(Objects[o].signature))
				reactor = o;
		}
		for (i = 0; i < 6; i++) {
			way = Segments[s].children[i];
			if (is_exit(s, i))
				way_out = s;
			if (passable(s, i) && !seen[way]) {
				seen[way] = 1;
				queue[b++] = way;
			}
		}
	}
	if (reactor != -1) {
		goal_obj = reactor;
		goal_sig = Objects[reactor].signature;
		goal_seg = Objects[reactor].segnum;
	} else if (way_out != -1)
		goal_seg = way_out;
	else	/* locked in: anywhere, so that it stays a flight */
		goal_seg = queue[(b - 1) * ((picture / 100) % 4 + 1) / 4];
}

static void map_to_goal(void)
{
	int a = 0, b = 0, i, k, s;
	memset(hop, -1, sizeof hop);
	queue[b++] = goal_seg;
	while (a < b) {
		int t = queue[a++];
		for (i = 0; i < 6; i++) {
			if ((s = Segments[t].children[i]) < 0 || s == goal_seg || hop[s] != -1)
				continue;
			k = find_connect_side(&Segments[t], &Segments[s]);
			if (k != -1 && passable(s, k)) {
				hop[s] = k;
				queue[b++] = s;
			}
		}
	}
	map_age = 0;
}

static fix limit(fix v, fix most)
{
	return v > most ? most : v < -most ? -most : v;
}

/* turn so that the direction comes ahead; returns how well it does already */
static fix steer(vms_vector *direction)
{
	vms_vector l;
	vm_vec_rotate(&l, direction, &ConsoleObject->orient);
	if (l.z < 0)
		l.x = l.x < 0 ? -F1_0 : F1_0;
	Controls.heading_time = limit(fixmul(2 * l.x, FrameTime), FrameTime);
	Controls.pitch_time = limit(fixmul(-2 * l.y, FrameTime), FrameTime);
	return l.z;
}

static void thrust(vms_vector *direction, fix how)
{
	vms_vector l;
	vm_vec_rotate(&l, direction, &ConsoleObject->orient);
	how = fixmul(how, FrameTime);
	Controls.sideways_thrust_time = fixmul(l.x, how);
	Controls.vertical_thrust_time = fixmul(l.y, how);
	Controls.forward_thrust_time = fixmul(l.z, how);
}

static void pilot(void)
{
	object *me = ConsoleObject, *target = NULL;
	int i, side, w, blocked = 0;
	fix d, best = i2f(150);
	vms_vector to, way;

	memset(&Controls, 0, sizeof Controls);
	/* someone to fight: the nearest in sight */
	for (i = 0; i <= Highest_object_index; i++) {
		object *o = &Objects[i];
		if ((o->type != OBJ_ROBOT && !(o->type == OBJ_CNTRLCEN && !Fuelcen_control_center_destroyed))
				|| o->flags & (OF_EXPLODING | OF_SHOULD_BE_DEAD) || avoided(o->signature))
			continue;
		d = vm_vec_dist_quick(&o->pos, &me->pos);
		if (d < best && object_to_object_visibility(me, o, FQ_TRANSWALL)) {
			best = d;
			target = o;
		}
	}
	if (target) {
		if (target->signature != target_sig) {
			target_sig = target->signature;
			target_age = 0;
		} else if (++target_age > 15 * (int)head.rate) {
			avoid(target_sig, 10);
			target_sig = -1;
		}
	}

	/* where to */
	goal_age++;
	if (goal_seg == -1 || goal_age > 60 * (int)head.rate || (goal_obj == -1 && me->segnum == goal_seg)
			|| (goal_obj != -1 && (Objects[goal_obj].signature != goal_sig || Objects[goal_obj].type == OBJ_NONE
				|| (Objects[goal_obj].type == OBJ_CNTRLCEN && Fuelcen_control_center_destroyed) || avoided(goal_sig)))) {
		if (goal_obj != -1 && goal_age > 60 * (int)head.rate)
			avoid(goal_sig, 60);
		if (goal_obj != -1 || goal_seg == -1 || !Fuelcen_control_center_destroyed || me->segnum != goal_seg)
			choose_goal();
		map_to_goal();
	}
	if (goal_obj != -1 && Objects[goal_obj].segnum != goal_seg) {
		goal_seg = Objects[goal_obj].segnum;
		map_to_goal();
	}
	if (++map_age > 10 * (int)head.rate)
		map_to_goal();

	side = hop[me->segnum];
	if (side != -1) {
		compute_center_point_on_side(&way, &Segments[me->segnum], side);
		w = Segments[me->segnum].sides[side].wall_num;
		blocked = w != -1 && ((Walls[w].type == WALL_BLASTABLE && !(Walls[w].flags & WALL_BLASTED))
			|| (Walls[w].type == WALL_DOOR && Walls[w].state == WALL_DOOR_CLOSED));
		if (!blocked && vm_vec_dist_quick(&way, &me->pos) < i2f(7))
			compute_segment_center(&way, &Segments[Segments[me->segnum].children[side]]);
	} else if (goal_obj != -1 && me->segnum == goal_seg)
		way = Objects[goal_obj].pos;
	else {
		compute_segment_center(&way, &Segments[me->segnum]);
		for (i = 0; i < 6; i++)
			if (is_exit(me->segnum, i)) {	/* out, and beyond */
				compute_center_point_on_side(&way, &Segments[me->segnum], i);
				if (Segments[me->segnum].children[i] >= 0 && vm_vec_dist_quick(&way, &me->pos) < i2f(7))
					compute_segment_center(&way, &Segments[Segments[me->segnum].children[i]]);
			}
	}

	/* a human would give up and back off; this one is put a segment further */
	if (me->segnum != last_seg || target) {
		last_seg = me->segnum;
		seg_age = 0;
	} else if (++seg_age > 12 * (int)head.rate && side != -1) {
		int next = Segments[me->segnum].children[side];
		compute_segment_center(&me->pos, &Segments[next]);
		obj_relink(me - Objects, next);
		head.moved++;
		seg_age = 0;
		if (logic_verbose)
			printf("%d: put into segment %d\n", picture, next);
	}

	vm_vec_sub(&way, &way, &me->pos);
	d = vm_vec_normalize_quick(&way);
	if (target) {
		vm_vec_sub(&to, &target->pos, &me->pos);
		vm_vec_normalize_quick(&to);
		if (steer(&to) > F1_0 * 15 / 16) {
			Controls.fire_primary_state = 1;
			if (picture % (4 * head.rate) == 0)
				Controls.fire_secondary_down_count = 1;
		}
		if (best > i2f(50))
			thrust(&way, F1_0);
		else	/* from side to side, as one under fire does */
			Controls.sideways_thrust_time = (picture / head.rate) & 2 ? FrameTime : -FrameTime;
	} else {
		if (steer(&way) > F1_0 * 7 / 8 && blocked)
			Controls.fire_primary_state = 1;
		thrust(&way, blocked ? F1_0 / 3 : d > i2f(10) ? F1_0 : F1_0 / 2);
	}
	result[picture].fighting = target != NULL;
}

/* What the pilot did, picture by picture: the PC writes it down, and the
 * Falcon, playing the same game to the bit, only repeats it.  So the pilot's
 * looking around costs no time there and is in nobody's way. */
static struct { int pitch, vertical, heading, sideways, forward, fire; } done[MAX_PICTURES];
static int replaying;

static void controls(void)
{
	Players[Player_num].flags |= PLAYER_FLAGS_INVULNERABLE | KEY_BLUE | KEY_RED | KEY_GOLD;
	Players[Player_num].energy = i2f(100);
	if (!replaying) {
		pilot();
		done[picture].pitch = Controls.pitch_time;
		done[picture].vertical = Controls.vertical_thrust_time;
		done[picture].heading = Controls.heading_time;
		done[picture].sideways = Controls.sideways_thrust_time;
		done[picture].forward = Controls.forward_thrust_time;
		done[picture].fire = Controls.fire_primary_state | Controls.fire_secondary_down_count << 1 | result[picture].fighting << 2;
		return;
	}
	memset(&Controls, 0, sizeof Controls);
	Controls.pitch_time = done[picture].pitch;
	Controls.vertical_thrust_time = done[picture].vertical;
	Controls.heading_time = done[picture].heading;
	Controls.sideways_thrust_time = done[picture].sideways;
	Controls.forward_thrust_time = done[picture].forward;
	Controls.fire_primary_state = done[picture].fire & 1;
	Controls.fire_secondary_down_count = done[picture].fire >> 1 & 1;
	result[picture].fighting = done[picture].fire >> 2;
}

static void load_controls(void)
{
	FILE *f = fopen("CONTROLS.TXT", "r");
	int i;
	if (!f)
		return;
	for (i = 0; i < MAX_PICTURES && fscanf(f, "%d %d %d %d %d %d", &done[i].pitch, &done[i].vertical, &done[i].heading,
			&done[i].sideways, &done[i].forward, &done[i].fire) == 6; i++)
		;
	fclose(f);
	replaying = 1;
}

static void save_controls(void)
{
	FILE *f = fopen("CONTROLS.TXT", "w");
	int i;
	for (i = 0; i < picture; i++)
		fprintf(f, "%d %d %d %d %d %d\n", done[i].pitch, done[i].vertical, done[i].heading, done[i].sideways,
			done[i].forward, done[i].fire);
	fclose(f);
}

/* ---- one step of the game: GameLoop (GAME.C) without the picture --------- */

static void grab_powerups(void)
{
	int n = Segments[ConsoleObject->segnum].objects;
	while (n != -1) {
		object *o = &Objects[n];
		if (o->type == OBJ_POWERUP && !(o->flags & OF_SHOULD_BE_DEAD)
				&& vm_vec_dist_quick(&o->pos, &ConsoleObject->pos) < 2 * (o->size + ConsoleObject->size)) {
			vms_vector p;
			vm_vec_avg(&p, &o->pos, &ConsoleObject->pos);
			collide_player_and_powerup(ConsoleObject, o, &p);
		}
		n = o->next;
	}
}

static void step(void)
{
	remove_obsolete_stuck_objects();
	do_controlcen_dead_frame();

	if (!(Next_missile_fire_time > GameTime && Next_missile_fire_time < GameTime + 5 * F1_0))
		Global_missile_firing_count += Weapon_info[Secondary_weapon_to_weapon_info[Secondary_weapon]].fire_count
			* (Controls.fire_secondary_state || Controls.fire_secondary_down_count);
	if (Global_missile_firing_count) {
		do_missile_firing();
		Global_missile_firing_count--;
	}
	if (Global_missile_firing_count < 0)
		Global_missile_firing_count = 0;

	GameTime += FrameTime;
	do_exploding_wall_frame();
	do_special_effects();
	wall_frame_process();
	triggers_frame_process();

	Players[Player_num].homing_object_dist = -1;
	object_move_all();
	grab_powerups();
	if (logic_level_over)
		return;
	fuelcen_update_all();
	do_ai_frame_all();

	if (!(Next_laser_fire_time > GameTime && Next_laser_fire_time < GameTime + 2 * F1_0))
		Global_laser_firing_count += Weapon_info[Primary_weapon_to_weapon_info[Primary_weapon]].fire_count
			* (Controls.fire_primary_state || Controls.fire_primary_down_count);
	if (Global_laser_firing_count)
		Global_laser_firing_count -= do_laser_firing_player();
	if (Global_laser_firing_count < 0)
		Global_laser_firing_count = 0;
}

/* ---- the state of the game in one number -------------------------------- */

static unsigned int hash;

static void add(unsigned int v)
{
	hash = (hash ^ v) * 16777619u;
	hash ^= hash >> 15;
}

static void add_vector(vms_vector *v)
{
	add(v->x);
	add(v->y);
	add(v->z);
}

static void look(void)
{
	struct record *r = &result[picture];
	int i;
	hash = 2166136261u;
	for (i = 0; i <= Highest_object_index; i++) {
		object *o = &Objects[i];
		add(o->type);
		if (o->type == OBJ_NONE)
			continue;
		add(o->signature);
		add(o->id | o->flags << 8 | (o->segnum & 0xffff) << 16);
		add_vector(&o->pos);
		add_vector(&o->orient.rvec);
		add_vector(&o->orient.uvec);
		add_vector(&o->orient.fvec);
		add(o->shields);
		add(o->lifeleft);
		if (o->movement_type == MT_PHYSICS) {
			add_vector(&o->mtype.phys_info.velocity);
			add_vector(&o->mtype.phys_info.rotvel);
		}
		r->objects++;
		r->robots += o->type == OBJ_ROBOT;
	}
	for (i = 0; i < Num_walls; i++)
		add(Walls[i].type | Walls[i].flags << 8 | Walls[i].state << 16);
	add(Players[Player_num].score);
	add(rand());		/* one more a picture than the game, here as there */
	r->hash = hash;
	r->segment = ConsoleObject->segnum;
}

static void dump(void)
{
	FILE *f = fopen("DUMP.TXT", "w");
	int i;
	for (i = 0; i <= Highest_object_index; i++) {
		object *o = &Objects[i];
		if (o->type == OBJ_NONE)
			continue;
		fprintf(f, "%d type %d id %d sig %d flags %d seg %d pos %d %d %d f %d %d %d shields %d life %d", i, o->type, o->id,
			o->signature, o->flags, o->segnum, (int)o->pos.x, (int)o->pos.y, (int)o->pos.z, (int)o->orient.fvec.x,
			(int)o->orient.fvec.y, (int)o->orient.fvec.z, (int)o->shields, (int)o->lifeleft);
		if (o->movement_type == MT_PHYSICS)
			fprintf(f, " v %d %d %d r %d %d %d", (int)o->mtype.phys_info.velocity.x, (int)o->mtype.phys_info.velocity.y,
				(int)o->mtype.phys_info.velocity.z, (int)o->mtype.phys_info.rotvel.x, (int)o->mtype.phys_info.rotvel.y,
				(int)o->mtype.phys_info.rotvel.z);
		fprintf(f, "\n");
	}
	fclose(f);
}

/* ---- the moving light, for tools/light.py -------------------------------- */

/* light_mode 1: CAMERA.TXT, after every step: the cell, 1 fighting | 2 the reactor
 * has gone up, where the player is, and what is right, up and ahead there.
 * 2: VIEW.BIN has the cells in view then (16 bits, high byte first: how many,
 * which); the original lights their corners as it does before drawing them, and
 * the PC writes what every vertex of the level has got to LIGHTS.BIN. */
static int light_mode;
static unsigned char *view, *view_end;

static void view_load(void)
{
	FILE *f = fopen("VIEW.BIN", "rb");
	long size;
	if (!f)
		Error("VIEW.BIN is missing");
	fseek(f, 0, SEEK_END);
	size = ftell(f);
	fseek(f, 0, SEEK_SET);
	view = malloc(size);
	if (!view || fread(view, 1, size, f) != size)
		Error("VIEW.BIN");
	view_end = view + size;
	fclose(f);
}

static void light(void)
{
	static FILE *f;
	vms_vector *v = &ConsoleObject->pos;
	unsigned int t;
	int i;

	if (light_mode == 1) {
		if (!f)
			f = fopen("CAMERA.TXT", "w");
		fprintf(f, "%d %d", ConsoleObject->segnum, result[picture].fighting | !!Fuelcen_control_center_destroyed << 1);
		for (i = 0; i < 4; i++, v = i == 1 ? &ConsoleObject->orient.rvec : i == 2 ? &ConsoleObject->orient.uvec : &ConsoleObject->orient.fvec)
			fprintf(f, " %d %d %d", (int)v->x, (int)v->y, (int)v->z);
		fprintf(f, "\n");
		fflush(f);
	} else if (light_mode == 2 && view < view_end) {
		N_render_segs = view[0] << 8 | view[1];
		for (i = 0, view += 2; i < N_render_segs; i++, view += 2)
			Render_list[i] = view[0] << 8 | view[1];
		t = gettime();
		set_dynamic_light();
		result[picture].light = gettime() - t;
#ifndef __mc68000__
		if (!f)
			f = fopen("LIGHTS.BIN", "wb");
		fwrite(Dynamic_light, sizeof Dynamic_light[0], Highest_vertex_index + 1, f);
		fflush(f);
#endif
	}
}

int main(void)
{
	int level = 1, difficulty = 1, frames = 300, rate = 5, dump_at = -1, i;
	FILE *f = fopen("LOGIC.CFG", "r");

	if (f) {
		if (fscanf(f, "%d %d %d %d %d %d %d %d %d %d", &level, &difficulty, &frames, &rate, &logic_profile, &dump_at, &walls_mode,
				&rays_mode, &logic_verbose, &light_mode) < 5)
			Error("LOGIC.CFG");
		fclose(f);
	}
	if (frames > MAX_PICTURES)
		frames = MAX_PICTURES;
	Difficulty_level = difficulty;
	FrameTime = RealFrameTime = F1_0 / rate;
	srand(1);
	load_controls();
	load_pig();
	start_level(level);
	if (light_mode == 2)
		view_load();
	head.magic = 0x444c4f47;
	head.planned = frames;
	head.level = level;
	head.difficulty = difficulty;
	head.rate = rate;
	head.profile = logic_profile;
	head.segments = Num_segments;
	head.vertices = Num_vertices;
	for (i = 0; i <= Highest_object_index; i++)
		head.robots += Objects[i].type == OBJ_ROBOT;
	printf("Level %d: %d segments, %d vertices, %d robots\n", level, Num_segments, Num_vertices, (int)head.robots);
	fflush(stdout);

#ifdef __mc68000__
	{ long old = Super(0L);
	video_open();
	caches_on();
#endif
	result[0].prepared = gettime();		/* once more, for the time it takes */
	walls_make();
	result[0].prepared = gettime() - result[0].prepared;
#ifdef __mc68000__
	Super(old);				/* run.py --profile counts from the last Super(0) on */
	old = Super(0L);
#endif
	for (; picture < frames && !logic_level_over; picture++) {
		struct record *r = &result[picture];
		unsigned int t;
		controls();
		memset(logic_time, 0, sizeof logic_time);
		memset(logic_count, 0, sizeof logic_count);
		t = gettime();
		step();
		r->time = gettime() - t;
		memcpy(r->part, logic_time, sizeof logic_time);
		memcpy(r->count, logic_count, sizeof logic_count);
		FrameCount++;
		look();
		light();
		if (picture == dump_at) {
			picture++;
			break;
		}
	}
#ifdef __mc68000__
	video_close();
	Super(old); }
#endif
	if (dump_at >= 0)
		dump();
	for (i = 0; i <= Highest_object_index; i++)
		head.left += Objects[i].type == OBJ_ROBOT;
	head.over_at = logic_level_over ? picture : 0;
	if (!replaying)
		save_controls();
	save();
	if (rays_mode == 2)
		printf("rays: %u rays, %u left to the original, %u faces, %u outside an edge, %u of them exactly, %u different answers; %u cells searched for, %u different\n",
			rays_count[0], rays_count[2], rays_count[3], rays_count[4], rays_count[5], rays_count[1], rays_count[6], rays_count[7]);
	if (walls_mode == 2)
		printf("walls: %u questions, %u clear by the box, %u of %u faces exactly, %u different answers\n", walls_count[0],
			walls_count[1], walls_count[3], walls_count[2], walls_count[4]);
	printf("%d pictures\n", picture);
	return 0;
}
