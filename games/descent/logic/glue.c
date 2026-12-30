/* What stands around the game logic here: its tables read from DESCENT.PIG
 * and a level from DESCENT.HOG (little-endian, packed as Watcom C did),
 * globals of files that are left out, and drawing, sound and network that do
 * nothing. */
#include <stdarg.h>
#include "types.h"
#include "inferno.h"
#include "game.h"
#include "gr.h"
#include "textures.h"
#include "bm.h"
#include "object.h"
#include "segment.h"
#include "wall.h"
#include "switch.h"
#include "fuelcen.h"
#include "robot.h"
#include "weapon.h"
#include "powerup.h"
#include "polyobj.h"
#include "vclip.h"
#include "effects.h"
#include "player.h"
#include "piggy.h"
#include "sounds.h"
#include "gauges.h"
#include "cntrlcen.h"
#include "cfile.h"
#include "controls.h"
#include "kconfig.h"
#include "multi.h"
#include "network.h"
#include "fvi.h"
#include "render.h"
#include "logic.h"

/* ---- globals of BM.C, GAME.C, GAMESEQ.C, MENU.C ... --------------------- */

ubyte Sounds[MAX_SOUNDS], AltSounds[MAX_SOUNDS];
int Num_total_object_types;
byte ObjType[MAX_OBJTYPE], ObjId[MAX_OBJTYPE];
fix ObjStrength[MAX_OBJTYPE];
int Dying_modelnums[MAX_POLYGON_MODELS], Dead_modelnums[MAX_POLYGON_MODELS];
player_ship only_player_ship, *Player_ship = &only_player_ship;
int Num_tmaps, First_multi_bitmap_num = -1;
tmap_info TmapInfo[MAX_TEXTURES];
bitmap_index ObjBitmaps[MAX_OBJ_BITMAPS];
ushort ObjBitmapPtrs[MAX_OBJ_BITMAPS];
grs_bitmap GameBitmaps[MAX_BITMAP_FILES];
int exit_modelnum, destroyed_exit_modelnum;
object *Viewer;
int N_render_segs;			/* the cells in view, for the moving light: main.c */
short Render_list[MAX_RENDER_SEGS];
int piggy_page_flushed;

int Game_mode = GM_NORMAL, Game_suspended, Cockpit_mode, Cheats_enabled, Endlevel_sequence;
int Newdemo_state, Player_num, N_players = 1, Auto_leveling_on = 1, Max_debris_objects = 10;
int Current_level_num = 1, PaletteRedAdd, PaletteGreenAdd, PaletteBlueAdd;
int Global_laser_firing_count, Global_missile_firing_count;
int Max_linear_depth, Max_linear_depth_objects, Interpolation_method, highest_texture_num;
int Gr_scanline_darkening_level;
fix RealFrameTime, Fusion_charge;
char Current_level_name[36];
char *Text_string[1024];
player Players[MAX_PLAYERS];
control_info Controls;
short Ordered_rendered_object_list[MAX_RENDERED_OBJECTS];
char visited[MAX_SEGMENTS];
ubyte gr_palette[256 * 3];
grs_canvas *grd_curcanv;
int Net_create_loc, Net_create_objnums[MAX_NET_CREATE_OBJECTS];
int Network_laser_gun, Network_laser_fired, Network_laser_level, Network_laser_flags;
short Network_laser_track;
struct netgame_info Netgame;

/* ---- files -------------------------------------------------------------- */

void Error(char *format, ...)
{
	va_list ap;
	FILE *f = fopen("ERROR.TXT", "w");
	va_start(ap, format);
	vfprintf(f, format, ap);
	va_end(ap);
	fprintf(f, "\n");
	fclose(f);
	exit(1);
}

void logic_int3(char *what, char *file, int line)
{
	logic_int3s++;
	if (logic_verbose)
		printf("%s:%d: %s\n", file, line, what);
}

static FILE *hog;
static CFILE one;		/* the only file open at a time */
static long hog_start, hog_size, hog_at;

static unsigned int le32(const ubyte *p)
{
	return p[0] | p[1] << 8 | p[2] << 16 | (unsigned int)p[3] << 24;
}

CFILE *cfopen(char *filename, char *mode)
{
	char name[14];
	ubyte size[4];
	if (!hog)
		hog = fopen("DESCENT.HOG", "rb");
	if (!hog)
		Error("DESCENT.HOG is missing");
	fseek(hog, 3, SEEK_SET);
	while (fread(name, 13, 1, hog) == 1 && fread(size, 4, 1, hog) == 1) {
		name[13] = 0;
		if (!stricmp(name, filename)) {
			hog_start = ftell(hog);
			hog_size = le32(size);
			hog_at = 0;
			return &one;
		}
		fseek(hog, le32(size), SEEK_CUR);
	}
	return NULL;
}

void cfclose(CFILE *f) { }
int cfilelength(CFILE *f) { return hog_size; }
int cftell(CFILE *f) { return hog_at; }

int cfseek(CFILE *f, long offset, int where)
{
	hog_at = offset + (where == SEEK_CUR ? hog_at : where == SEEK_END ? hog_size : 0);
	return fseek(hog, hog_start + hog_at, SEEK_SET);
}

/* Elements of 2 and 4 bytes are numbers, of 12 vectors: into the machine's
 * byte order.  Structures go through load_struct. */
size_t cfread(void *to, size_t size, size_t n, CFILE *f)
{
	size_t got = fread(to, size, n, hog), i;
	hog_at += got * size;
#ifdef __mc68000__
	if (size == 2) {
		ushort *p = to;
		for (i = 0; i < got; i++, p++)
			*p = *p >> 8 | *p << 8;
	} else if (size == 4 || size == 12) {
		unsigned int *p = to;
		for (i = got * size / 4; i; i--, p++)
			*p = le32((ubyte *)p);
	}
#endif
	return got;
}

int cfgetc(CFILE *f)
{
	hog_at++;
	return fgetc(hog);
}

/* ---- packed structures -------------------------------------------------- */

#ifdef __mc68000__
#define ALIGN_MOST 2
#else
#define ALIGN_MOST 8
#endif

/* One structure from packed little-endian bytes into the compiler's layout.
 * layout: b, s, i, p (a pointer; 4 bytes in the file, left out here), each
 * with a count ahead. */
static const ubyte *unpack(void *to, size_t size, const char *layout, const ubyte *from)
{
	size_t at = 0;
	while (*layout) {
		int n = 0, bytes, align;
		while (*layout >= '0' && *layout <= '9')
			n = 10 * n + *layout++ - '0';
		if (!n)
			n = 1;
		bytes = *layout == 'b' ? 1 : *layout == 's' ? 2 : *layout == 'i' ? 4 : (int)sizeof(void *);
		align = bytes < ALIGN_MOST ? bytes : ALIGN_MOST;
		at = (at + align - 1) / align * align;
		for (; n; n--, at += bytes) {
			ubyte *p = (ubyte *)to + at;
			switch (*layout) {
				case 'b': *p = from[0]; from += 1; break;
				case 's': *(ushort *)p = from[0] | from[1] << 8; from += 2; break;
				case 'i': *(unsigned int *)p = le32(from); from += 4; break;
				case 'p': *(void **)p = NULL; from += 4; break;
				default: Error("layout");
			}
		}
		layout++;
	}
	if (at > size || at + 8 <= size)
		Error("a structure of %d bytes, not %d", (int)size, (int)at);
	return from;
}

int load_struct(void *to, int size, char *layout, int bytes, void *f)
{
	ubyte buffer[512];
	if (bytes > (int)sizeof buffer || fread(buffer, bytes, 1, hog) != 1)
		return 0;
	hog_at += bytes;
	if (unpack(to, size, layout, buffer) != buffer + bytes)
		Error("a structure of %d bytes in the file does not fit \"%s\"", bytes, layout);
	return 1;
}

/* ---- DESCENT.PIG -------------------------------------------------------- */

static ubyte *pig, *pig_headers, *pig_data;
static const ubyte *at;
static ubyte *pixels[MAX_BITMAP_FILES];

#define NUMBER(x) at = unpack(&(x), sizeof(x), "i", at)
#define TABLE(t, n, layout) do { int i_; for (i_ = 0; i_ < (n); i_++) \
	at = unpack(&(t)[i_], sizeof((t)[0]), layout, at); } while (0)

#define VCLIP_LAYOUT "4is30si"		/* and eclip begins with one */

void load_pig(void)
{
	static bitmap_index gauges[MAX_GAUGE_BMS], cockpits[N_COCKPIT_BITMAPS];
	FILE *f = fopen("DESCENT.PIG", "rb");
	long size;
	int i, n, bitmaps, sounds;

	if (!f)
		Error("DESCENT.PIG is missing");
	fseek(f, 0, SEEK_END);
	size = ftell(f);
	fseek(f, 0, SEEK_SET);
	pig = malloc(size);
	if (!pig || fread(pig, size, 1, f) != 1)
		Error("DESCENT.PIG: %ld bytes do not load", size);
	fclose(f);

	/* the order is bm_read_all's (BM.C) */
	at = pig + 4;
	NUMBER(NumTextures);
	TABLE(Textures, MAX_TEXTURES, "s");
	TABLE(TmapInfo, MAX_TEXTURES, "14b3i");
	TABLE(Sounds, MAX_SOUNDS, "b");
	TABLE(AltSounds, MAX_SOUNDS, "b");
	NUMBER(Num_vclips);
	TABLE(Vclip, VCLIP_MAXNUM, VCLIP_LAYOUT);
	NUMBER(Num_effects);
	TABLE(Effects, MAX_EFFECTS, VCLIP_LAYOUT "2i2s9i");
	NUMBER(Num_wall_anims);
	TABLE(WallAnims, MAX_WALL_ANIMS, "i24s14b");
	NUMBER(N_robot_types);
	TABLE(Robot_info, MAX_ROBOT_TYPES, "26i8b5s4b5i35i16b90si");
	NUMBER(N_robot_joints);
	TABLE(Robot_joints, MAX_ROBOT_JOINTS, "4s");
	NUMBER(N_weapon_types);
	TABLE(Weapon_info, MAX_WEAPON_TYPES, "5bsbsbs10b2is20is");
	NUMBER(N_powerup_types);
	TABLE(Powerup_info, MAX_POWERUP_TYPES, "4i");
	NUMBER(N_polygon_models);
	TABLE(Polygon_models, N_polygon_models, "2ip110i10b67ibsb");
	for (i = 0; i < N_polygon_models; i++) {
		Polygon_models[i].model_data = (ubyte *)at;	/* for the renderer: not converted */
		at += Polygon_models[i].model_data_size;
	}
	TABLE(gauges, MAX_GAUGE_BMS, "s");
	TABLE(Dying_modelnums, MAX_POLYGON_MODELS, "i");
	TABLE(Dead_modelnums, MAX_POLYGON_MODELS, "i");
	TABLE(ObjBitmaps, MAX_OBJ_BITMAPS, "s");
	TABLE(ObjBitmapPtrs, MAX_OBJ_BITMAPS, "s");
	at = unpack(&only_player_ship, sizeof only_player_ship, "33i", at);
	NUMBER(n);
	TABLE(cockpits, N_COCKPIT_BITMAPS, "s");
	TABLE(Sounds, MAX_SOUNDS, "b");
	TABLE(AltSounds, MAX_SOUNDS, "b");
	NUMBER(Num_total_object_types);
	TABLE(ObjType, MAX_OBJTYPE, "b");
	TABLE(ObjId, MAX_OBJTYPE, "b");
	TABLE(ObjStrength, MAX_OBJTYPE, "i");
	NUMBER(First_multi_bitmap_num);
	NUMBER(N_controlcen_guns);
	TABLE(controlcen_gun_points, MAX_CONTROLCEN_GUNS, "3i");
	TABLE(controlcen_gun_dirs, MAX_CONTROLCEN_GUNS, "3i");
	NUMBER(exit_modelnum);
	NUMBER(destroyed_exit_modelnum);
	at += 2 * MAX_BITMAP_FILES;	/* GameBitmapXlat, for machines short of memory */
	if (at != pig + le32(pig))
		Error("DESCENT.PIG: the tables end at %ld, not %ld", (long)(at - pig), (long)le32(pig));

	NUMBER(bitmaps);
	NUMBER(sounds);
	pig_headers = (ubyte *)at;
	pig_data = pig_headers + 17 * bitmaps + 20 * sounds;
	for (i = 0; i < bitmaps; i++) {
		ubyte *h = pig_headers + 17 * i;
		grs_bitmap *b = &GameBitmaps[i + 1];	/* 0 is the engine's "bogus" one */
		b->bm_w = b->bm_rowsize = h[9] + (h[8] & 128 ? 256 : 0);
		b->bm_h = h[10];
		b->bm_flags = (h[11] & ~BM_FLAG_PAGED_OUT) | BM_FLAG_RLE;	/* so that rle_expand_texture is asked */
		b->avg_color = h[12];
		b->bm_data = pig_data + le32(h + 13);
	}
}

void piggy_bitmap_page_in(bitmap_index b) { }

/* the pixels of a bitmap, unpacked once */
grs_bitmap *rle_expand_texture(grs_bitmap *b)
{
	static grs_bitmap out;
	int i = b - GameBitmaps, y;
	out = *b;
	out.bm_flags &= ~BM_FLAG_RLE;
	if (!pixels[i]) {
		ubyte *p = b->bm_data, *q, *row, *end, *to;
		to = pixels[i] = malloc(b->bm_w * b->bm_h);
		if (!to)
			Error("no memory for a bitmap");
		if (!(pig_headers[17 * (i - 1) + 11] & BM_FLAG_RLE))
			memcpy(to, p, b->bm_w * b->bm_h);
		else {
			q = p + 4 + b->bm_h;
			for (y = 0; y < b->bm_h; y++, to += b->bm_w) {
				end = q + p[4 + y];
				row = to;
				while (q < end) {
					int c = *q++, n = 1;
					if ((c & 0xe0) == 0xe0) {
						n = c & 31;
						if (!n)
							break;
						c = *q++;
					}
					while (n-- && row < to + b->bm_w)
						*row++ = c;
				}
				q = end;
			}
		}
	}
	out.bm_data = pixels[i];
	return &out;
}

/* two textures on one another, made once */
grs_bitmap *texmerge_get_cached_bitmap(int t1, int t2)
{
	static struct { int t1, t2; ubyte *data; } made[1024];
	static int n;
	static grs_bitmap out;
	ubyte *base, *top, *to;
	int i, x, y;

	out = GameBitmaps[Textures[t1].index];
	out.bm_flags &= ~BM_FLAG_RLE;
	for (i = 0; i < n; i++)
		if (made[i].t1 == t1 && made[i].t2 == t2)
			break;
	if (i == n) {
		if (n == 1024)
			Error("too many textures on doors");
		base = rle_expand_texture(&GameBitmaps[Textures[t1].index])->bm_data;
		top = rle_expand_texture(&GameBitmaps[Textures[t2 & 0x3fff].index])->bm_data;
		to = malloc(4096);
		if (!to)
			Error("no memory for a texture");
		made[n].t1 = t1;
		made[n].t2 = t2;
		made[n++].data = to;
		for (y = 0; y < 64; y++)
			for (x = 0; x < 64; x++) {
				int sx = x, sy = y, c;
				switch ((t2 >> 14) & 3) {
					case 1: sx = 63 - y; sy = x; break;
					case 2: sx = 63 - x; sy = 63 - y; break;
					case 3: sx = y; sy = 63 - x; break;
				}
				c = top[64 * sy + sx];
				to[64 * y + x] = c == 255 ? base[64 * y + x] : c == 254 ? 255 : c;
			}
	}
	out.bm_data = made[i].data;
	return &out;
}

/* The game pages textures in at the start of a level; so do we, or the first
 * shot at a door would be charged with it.  A door's frames change under way. */
void preload_walls(void)
{
	int s, i, k;
	for (s = 0; s <= Highest_segment_index; s++)
		for (i = 0; i < 6; i++) {
			side *d = &Segments[s].sides[i];
			if (d->wall_num == -1)
				continue;
			rle_expand_texture(&GameBitmaps[Textures[d->tmap_num].index]);
			if (d->tmap_num2)
				texmerge_get_cached_bitmap(d->tmap_num, d->tmap_num2);
			if ((k = Walls[d->wall_num].clip_num) != -1) {
				wclip *c = &WallAnims[k];
				for (k = 0; k < c->num_frames; k++)
					if (c->flags & WCF_TMAP1)
						rle_expand_texture(&GameBitmaps[Textures[c->frames[k]].index]);
					else
						texmerge_get_cached_bitmap(d->tmap_num, c->frames[k]);
			}
		}
}

/* ---- FVI timed ---------------------------------------------------------- */

int find_vector_intersection(fvi_query *fq, fvi_info *hit)
{
	int r;
	PROFILE(P_FVI, r = rays_find(fq, hit));
	return r;
}

/* ---- not here ----------------------------------------------------------- */

bitmap_index multi_player_textures[MAX_NUM_NET_PLAYERS][N_PLAYER_SHIP_TEXTURES];
