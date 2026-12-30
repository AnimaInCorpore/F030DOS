/* Between main.c and glue.c. */
extern int logic_verbose, logic_level_over, logic_unexpected;
extern void load_pig(void);
extern void preload_walls(void);
extern int fvi_original(fvi_query *fq, fvi_info *hit);
extern int walls_mode;			/* walls.c */
extern unsigned int walls_count[5];
extern void walls_make(void);
extern int rays_mode;			/* rays.c */
extern unsigned int rays_count[8];
