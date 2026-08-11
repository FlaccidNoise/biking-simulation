extends Node3D
## City world: a street grid around the original avenue, parked cars to weave,
## cone slalom, stunt strip, chase cam with building occlusion, HUD.

const BikeScript := preload("res://bike.gd")

# Paves the whole grid from world position: road, kerb, and the block interiors
# the buildings sit on. Reads the same avenue/cross spacing as AVENUES/CROSSES —
# change one and the other has to follow.
const GROUND_SHADER := """
shader_type spatial;

const float AVE_HW = 9.0;
const float CROSS_HW = 7.0;
const float WALK = 4.0;

float h21(vec2 p) {
	return fract(sin(dot(floor(p), vec2(41.3, 289.1))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x),
		mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}

// 1 inside [lo, hi], edges softened by w so nothing crawls at a distance
float band(float v, float lo, float hi, float w) {
	return smoothstep(lo - w, lo + w, v) * smoothstep(hi + w, hi - w, v);
}

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float w = fwidth(wp.x) + fwidth(wp.z) + 0.004;

	// distance to the nearest avenue (x = 0, +/-48) and cross street (z = -30, -90, -150)
	float ad = abs(wp.x - clamp(round(wp.x / 48.0), -1.0, 1.0) * 48.0);
	float cd = abs(wp.z - (clamp(round((wp.z + 30.0) / 60.0), -2.0, 0.0) * 60.0 - 30.0));
	float on_ave = band(ad, -1.0, AVE_HW, w);
	float on_cross = band(cd, -1.0, CROSS_HW, w);
	float road = max(on_ave, on_cross);
	float walk = clamp(max(band(ad, -1.0, AVE_HW + WALK, w),
		band(cd, -1.0, CROSS_HW + WALK, w)) - road, 0.0, 1.0);

	float grain = vnoise(wp.xz * 0.7) * 0.6 + vnoise(wp.xz * 3.1) * 0.4;
	vec3 col = mix(vec3(0.125, 0.125, 0.130), vec3(0.160, 0.155, 0.155), grain);
	vec3 tar = mix(vec3(0.095, 0.095, 0.105), vec3(0.130, 0.130, 0.140), grain);
	vec3 kerb = mix(vec3(0.40, 0.395, 0.385), vec3(0.47, 0.465, 0.45), grain);

	vec2 sg = abs(fract(wp.xz / 2.5) - 0.5);
	kerb = mix(kerb, kerb * 0.72, smoothstep(0.44, 0.5, max(sg.x, sg.y)) * 0.8);

	// gutter shadow just inside the kerb line
	tar = mix(tar, tar * 0.62, max(band(ad, AVE_HW - 0.55, AVE_HW, w),
		band(cd, CROSS_HW - 0.55, CROSS_HW, w)));

	col = mix(col, tar, road);
	col = mix(col, kerb, walk);

	// markings stop inside the junction box, the way real ones do
	float open_ave = on_ave * (1.0 - on_cross);
	float open_cross = on_cross * (1.0 - on_ave);
	float yellow = (band(ad, 0.10, 0.30, w) + band(ad, 0.44, 0.64, w)) * open_ave
		+ band(cd, 0.10, 0.30, w) * open_cross * step(0.45, fract(wp.x / 7.0));
	float white = band(ad, 3.30, 3.52, w) * open_ave * step(0.45, fract(wp.z / 7.0))
		+ band(ad, AVE_HW - 1.25, AVE_HW - 1.05, w) * open_ave
		+ band(cd, CROSS_HW - 1.25, CROSS_HW - 1.05, w) * open_cross;
	// crosswalk ladders, laid just clear of each junction
	white += band(cd, CROSS_HW + 0.4, CROSS_HW + 2.7, w) * band(ad, -1.0, AVE_HW - 0.7, w)
		* step(0.45, fract(ad / 1.3));
	col = mix(col, vec3(0.70, 0.58, 0.15), clamp(yellow, 0.0, 1.0) * road * 0.85);
	col = mix(col, vec3(0.66, 0.66, 0.63), clamp(white, 0.0, 1.0) * road * 0.85);

	// dust flats past the last block, so the city reads as having an edge
	float out_city = clamp(max(max(abs(wp.x) - 82.0, wp.z - 42.0), -270.0 - wp.z) / 45.0, 0.0, 1.0);
	col = mix(col, mix(vec3(0.30, 0.27, 0.22), vec3(0.37, 0.33, 0.27), grain), out_city);

	ALBEDO = col;
	ROUGHNESS = mix(0.93, 0.76, road);
	SPECULAR = mix(0.2, 0.38, road);
}
"""

# Every building is this one shared material on a scaled unit cube. The window
# grid is derived from the model matrix — scale for the facade size, translation
# for the per-building seed — so no lot needs its own material or mesh.
const FACADE_SHADER := """
shader_type spatial;

const float FLOOR_H = 3.6;
const float WIN_PITCH = 2.7;

varying vec3 v_loc;
varying vec3 v_size;
varying vec3 v_nrm;
varying vec2 v_id;

void vertex() {
	v_loc = VERTEX;
	v_size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz),
		length(MODEL_MATRIX[2].xyz));
	v_nrm = NORMAL;
	v_id = MODEL_MATRIX[3].xz;
}

float h21(vec2 p) {
	return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453);
}

void fragment() {
	vec3 n = abs(normalize(v_nrm));
	float side = 1.0 - step(0.5, n.y);            // 0 on the roof, 1 on every wall
	vec3 m = v_loc * v_size;
	float y = m.y + v_size.y * 0.5;               // metres above the pavement
	float u = mix(m.x, m.z, step(0.5, n.x));      // metres along the facade
	vec2 id = floor(v_id);
	float seed = h21(id * 0.37 + vec2(3.1, 7.7));

	vec3 tone = vec3(0.44, 0.42, 0.39);
	tone = mix(tone, vec3(0.30, 0.30, 0.33), step(0.38, seed));
	tone = mix(tone, vec3(0.40, 0.30, 0.26), step(0.72, seed));
	tone *= 0.85 + 0.30 * h21(id * 1.7 + vec2(11.3, 2.9));

	float fl = floor(y / FLOOR_H);
	float cl = floor(u / WIN_PITCH);
	vec2 c = vec2(fract(u / WIN_PITCH), fract(y / FLOOR_H));
	float au = fwidth(u) / WIN_PITCH + 0.004;
	float av = fwidth(y) / FLOOR_H + 0.004;
	float ground = step(y, FLOOR_H);
	// Only some ground bays are glazed. A continuous glass band round every lot
	// reads as one lit stripe wrapping the whole city, and puts shopfronts down
	// the service alleys where there should be brick.
	float shop_on = step(0.45, h21(vec2(cl, 91.0) + id * 0.31));

	float pane = smoothstep(0.20 - au, 0.20 + au, c.x) * smoothstep(0.80 + au, 0.80 - au, c.x)
		* smoothstep(0.32 - av, 0.32 + av, c.y) * smoothstep(0.86 + av, 0.86 - av, c.y);
	float shop = smoothstep(0.12 - au, 0.12 + au, c.x) * smoothstep(0.88 + au, 0.88 - au, c.x)
		* smoothstep(0.18 - av, 0.18 + av, c.y) * smoothstep(0.70 + av, 0.70 - av, c.y)
		* shop_on;
	float glass = mix(pane, shop, ground) * side;
	// floor line keeps the storey rhythm readable when the windows are dark
	float groove = smoothstep(0.055, 0.0, c.y) * side * (1.0 - ground);

	float lit = step(0.74, h21(vec2(cl, fl) + id * 0.11));

	vec3 alb = mix(tone, vec3(0.09, 0.10, 0.13), glass);
	alb = mix(alb, tone * 0.68, groove);
	alb *= 1.0 - 0.35 * smoothstep(2.5, 0.0, y) * side;   // street grime up the base
	alb = mix(alb * 0.55, alb, side);                     // tar-and-gravel roof

	// It is still daylight, so lit rooms are an accent, not a light source. The
	// upper panes are small enough to carry some bloom; a shopfront is a whole
	// storey of glass, so the same energy there washes the street out.
	ALBEDO = alb;
	EMISSION = vec3(1.0, 0.80, 0.52) * glass * mix(lit * 1.35, 0.20, ground);
	ROUGHNESS = mix(0.88, 0.14, glass);
	SPECULAR = mix(0.25, 0.6, glass);
}
"""

const VIGNETTE_SHADER := """
shader_type canvas_item;
uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform float danger : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	// aspect-correct, then normalise so r = 1 at the corners on any viewport
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec2 d = (SCREEN_UV - vec2(0.5)) * vec2(aspect, 1.0);
	float r = length(d) / length(vec2(0.5 * aspect, 0.5));
	vec3 col = mix(vec3(0.0), vec3(0.35, 0.02, 0.02), danger);
	COLOR = vec4(col, smoothstep(0.45, 1.0, r) * strength);
}
"""

# Radial smear from screen centre. Pulsed only — always-on blur reads as mud, not speed.
const RADIAL_BLUR_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float amount : hint_range(0.0, 1.0) = 0.0;
const float MAX_OFFSET = 0.055;
void fragment() {
	vec2 dir = SCREEN_UV - vec2(0.5);
	vec3 acc = vec3(0.0);
	for (int i = 0; i < 8; i++) {
		acc += textureLod(screen_texture, SCREEN_UV - dir * (float(i) / 7.0 * amount * MAX_OFFSET), 0.0).rgb;
	}
	COLOR = vec4(acc * 0.125, smoothstep(0.10, 0.55, length(dir)) * amount);
}
"""

# --- camera feel. FOV is the primary speed cue; distance and vignette only trim it. ---
const CAM_SPEED_REF := 16.0       # m/s the speed cues normalise to (flat sprint top ~15.2)
const FOV_BASE := 72.0
const FOV_KICK := 16.0
const FOV_TAU_WIDEN := 0.12       # asymmetric: opens fast, eases shut
const FOV_TAU_NARROW := 0.35
const CAM_DIST_REST := 7.0
const CAM_DIST_FAST := 5.2        # tightens with speed — never pull back against the FOV kick
const CAM_RISE_REST := 2.6
const CAM_RISE_FAST := 2.15
const CAM_LEAD_REST := 2.0
const CAM_LEAD_FAST := 5.0
const CAM_LEAD_TURN := 2.2        # metres of lateral lead per rad/s of yaw
const BLUR_PULSE := 0.25
const BLUR_SPEED_MIN := 10.0
const SHAKE_DECAY := 0.3
const SHAKE_LAND_MAX := 0.12      # m, at LAND_VN_MAX sink rate
const SHAKE_SKID := 0.045
const STREAK_SPEED_MIN := 11.0
const STREAK_MAX := 36
# With a city around the street the chase rig ends up inside walls. There are no
# physics bodies, so the clip is a manual segment test against the building
# boxes only — props and cars are too small to be worth hiding behind.
const CAM_CLIP_MARGIN := 0.4      # stand-off from the face we hit
const CAM_CLIP_MIN := 1.3         # never closer than this, or look_at degenerates
const CAM_CLIP_IN := 0.03         # snap in before the wall covers the bike ...
const CAM_CLIP_OUT := 0.5         # ... and drift back out once it is clear
const RUMBLE_WEAK_MAX := 0.6      # weak motor at danger = 1
const RUMBLE_PULSE_DECAY := 0.25  # s for a rumble spike to fade

# --- audio. Tire and wind are the bed; everything else is an event on top. ---
const SILENT_DB := -80.0
const TIRE_LEVEL := 0.55          # linear, reached at TIRE_SPEED_REF
const TIRE_SPEED_REF := 15.0
const TIRE_PITCH_RISE := 0.25
const TIRE_TAU := 0.08            # leaving the ground fades the tire, never cuts it
const WIND_LEVEL := 0.5
const WIND_AIR_MULT := 1.25       # nothing between you and it up there
const SKID_LEVEL := 0.6
const SKID_ATTACK := 0.02
const SKID_RELEASE := 0.15
const TICK_LEVEL := 0.35
const TICK_PER_M := 2.5           # freewheel pawl ticks per metre rolled
const TICK_COAST_GAP := 0.5       # rad/s the wheel must lead the cranks by. crank_speed trails
                                  # speed by a physics step, so a sprint shows a gap up to 0.11;
                                  # coasting passes 0.4 within 0.1 s. Anything tighter ticks
                                  # through the sprint.
const CHIRP_LEVEL := 0.7
const CHIRP_ON := 0.6             # danger crossing that fires the telegraph
const CHIRP_OFF := 0.4            # ... and the one that rearms it
const THUD_LEVEL := 0.8
const POP_LEVEL := 0.5
const POP_VY_MIN := 1.5           # vertical kick that means a jump, not a ramp launch
const CRASH_LEVEL := 0.9
const PASSBY_LEVEL := 0.75

# --- traffic. Same-direction lanes run slower than the bike so overtaking is the
# verb; oncoming lanes are there for the whoosh. Three invariants keep it fair:
# a lane never packs tighter than TRAFFIC_HEADWAY, spawns on one side stay
# TRAFFIC_STAGGER apart in z so the pair is never abreast, and nothing crosses
# TRAFFIC_Z_LO into the stunt strip. Lane half-width is 0.85 and the bike clips
# at 0.6, so the centre line stays ridable with all four lanes occupied.
const TRAFFIC_Z_HI := 25.0        # same-direction entry / oncoming exit
const TRAFFIC_Z_LO := -172.0      # oncoming entry / same-direction exit; strip starts at -176
const TRAFFIC_CAR := Vector3(1.7, 1.4, 4.2)
const TRAFFIC_HEADWAY := 18.0
const TRAFFIC_STAGGER := 10.0
const TRAFFIC_COUNT := 10
const TRAFFIC_FILL := 150.0       # depth the opening grid is spread over, short of the zone end
# x=4.25 puts the outer flank at 5.1, flush with the inner face of the parked
# row at 6.0 — half a car further out and the two meshes interpenetrate.
const TRAFFIC_LANES := [
	{"x": 2.5, "dir": -1.0, "pair": 1, "v0": 5.0, "v1": 8.0},
	{"x": 4.25, "dir": -1.0, "pair": 0, "v0": 5.0, "v1": 8.0},
	{"x": -2.5, "dir": 1.0, "pair": 3, "v0": 8.0, "v1": 12.0},
	{"x": -4.25, "dir": 1.0, "pair": 2, "v0": 8.0, "v1": 12.0},
]
const PASSBY_NEAR := 1.3          # m from the car body, measured off the AABB
const PASSBY_REARM := 3.0
const PASSBY_REL_SPEED := 5.0
const PASSBY_RUMBLE := 0.25

# Rideable street furniture, past the cone slalom (which ends at z=-176).
# "ramp" is a linear wedge, h=0 at z_base rising to h at z_lip; "roll" is a
# sine field. Rider travels -Z, so it meets the higher z first.
const DECK_COL := Color(0.45, 0.33, 0.2)
const CONCRETE_COL := Color(0.46, 0.45, 0.43)
const TERRAIN := [
	{"kind": "roll", "x": 0.0, "hw": 4.0, "z0": -180.0, "z1": -198.0, "amp": 0.4, "wave": 6.0},
	{"kind": "ramp", "x": 0.0, "hw": 2.0, "z_base": -203.0, "z_lip": -206.5, "h": 0.7},
	{"kind": "ramp", "x": 0.0, "hw": 2.5, "z_base": -215.0, "z_lip": -220.0, "h": 1.2},
	{"kind": "ramp", "x": 0.0, "hw": 3.0, "z_base": -230.0, "z_lip": -234.5, "h": 2.0},  # kicker
	{"kind": "ramp", "x": 0.0, "hw": 4.0, "z_base": -246.0, "z_lip": -240.0, "h": 1.8},  # landing, 5.5 m gap
	# Alley stunts. Both sit in the mid-block service alleys, well clear of the
	# x = 0 features above, so ground_height answers for the street exactly as
	# it did before. Appending here is safe only while that stays true.
	{"kind": "ramp", "x": 24.0, "hw": 1.9, "z_base": -102.0, "z_lip": -105.4, "h": 0.95},   # plank off a dumpster
	{"kind": "ramp", "x": -24.0, "hw": 2.0, "z_base": -70.0, "z_lip": -74.5, "h": 1.35,
		"col": CONCRETE_COL},                                                              # loading dock
]

# --- city. Avenues run along Z, cross streets along X, and the original street
# is Avenue A at x = 0. Blocks fill the quadrants; a service alley splits each
# inner block down its length. Two corridors are the tested contract and no lot,
# prop or lamp is ever placed inside them: KEEP (the main street, where the
# parked cars and cones live) and STRIP (the stunt run).
const AVENUES := [-48.0, 0.0, 48.0]
const CROSSES := [-30.0, -90.0, -150.0]
const AVE_HW := 9.0               # asphalt half-width; kerb line sits here
const CROSS_HW := 7.0
const WALK := 4.0                 # sidewalk depth, so a block edge is HW + WALK out
const ALLEY_HW := 2.5
const CITY_X := 74.0
const CITY_Z_HI := 34.0
const CITY_Z_LO := -262.0
const KEEP_X := 7.0
const KEEP_Z_HI := 30.0
const KEEP_Z_LO := -176.0
const STRIP_X := 8.0
const STRIP_Z_HI := -178.0
const STRIP_Z_LO := -250.0
# Block bands, [outer, inner] in x and [high, low] in z. The gaps between them
# are exactly the streets above plus their sidewalks.
const BLOCK_X := [[-74.0, -61.0], [-35.0, -13.0], [13.0, 35.0], [61.0, 74.0]]
const BLOCK_Z := [[34.0, -19.0], [-41.0, -79.0], [-101.0, -139.0], [-161.0, -262.0]]
# axis "z" runs along Z at x = at; axis "x" runs along X at z = at. lo/hi bound
# the run on the other axis.
const ALLEYS := [
	{"axis": "z", "at": -24.0, "lo": -262.0, "hi": 34.0},
	{"axis": "z", "at": 24.0, "lo": -262.0, "hi": 34.0},
	{"axis": "x", "at": -60.0, "lo": -35.0, "hi": -13.0},
	{"axis": "x", "at": -60.0, "lo": 13.0, "hi": 35.0},
	{"axis": "x", "at": -120.0, "lo": 13.0, "hi": 35.0},
	{"axis": "x", "at": -200.0, "lo": -35.0, "hi": -13.0},
	{"axis": "x", "at": -200.0, "lo": 13.0, "hi": 35.0},
]
const LOT_DEPTH := [9.0, 17.0]    # frontage along the strip
const LOT_GAP := [0.5, 2.4]       # light well between neighbours
const LOT_VACANT := 0.08
const BLD_H := [8.0, 22.0]
const BLD_TOWER_H := [24.0, 35.0]
const BLD_TOWER_P := 0.16
const BLD_INSET := 1.6            # max setback off the alley side
const AWNING_P := 0.45
const AWNING_COLS := [Color(0.55, 0.15, 0.13), Color(0.14, 0.32, 0.28),
	Color(0.20, 0.24, 0.44), Color(0.52, 0.40, 0.12)]
const LAMP_SPACING_AVE := 18.0
const LAMP_SPACING_CROSS := 24.0
const LAMP_H := 4.6
const PROP_MARGIN := 0.9          # kerb props must clear every street by this much
const SHELTERS := [[10.9, -12.0, -1.0], [-10.9, -68.0, 1.0],
	[10.9, -128.0, -1.0], [-10.9, -196.0, 1.0]]

var bike: Node3D
var cam: Camera3D
var start_pos := Vector3(0, 0, 10)

var vignette_rect: ColorRect
var vignette_mat: ShaderMaterial
var blur_rect: ColorRect
var blur_mat: ShaderMaterial
var streaks: GPUParticles3D

var _cam_pos := Vector3.ZERO      # chase position before shake is added
var _cam_lead := Vector3.ZERO     # damped look-ahead offset from the bike
var _yaw_rate := 0.0
var _prev_yaw := 0.0
var _prev_vy := 0.0               # last frame's vy — bike zeroes it on touchdown
var _was_airborne := false
var _blur_t := 0.0
var _shake := 0.0
var _shake_phase := 0.0
var _rumble_pulse := 0.0          # strong-motor spike, decays
var _prev_danger := 0.0

var snd_tire: AudioStreamPlayer
var snd_wind: AudioStreamPlayer
var snd_skid: AudioStreamPlayer
var snd_tick: AudioStreamPlayer
var snd_chirp: AudioStreamPlayer
var snd_thud: AudioStreamPlayer
var snd_crash: AudioStreamPlayer
var snd_pop: AudioStreamPlayer
var snd_passby: AudioStreamPlayer

var _obstacles: Array[AABB] = []  # shared with the bike by reference
var _traffic := []                # {mesh, lane, z, v, v_now, armed}
var _traffic_i0 := 0              # first traffic entry in _obstacles; parked cars sit below it
var _city_i0 := 0                 # first city entry; everything above it is the original street
var _traffic_rng := RandomNumberGenerator.new()

var _buildings: Array[AABB] = []  # camera blockers — buildings only, at full height
var _cam_clip := CAM_DIST_REST    # damped chase distance after the occlusion test
var _unit_box: BoxMesh            # one cube, scaled per instance, for the whole city

var _tire_gain := 0.0
var _wind_gain := 0.0
var _skid_gain := 0.0
var _tick_t := 0.0                # countdown to the next freewheel click
var _chirp_armed := true

var speed_label: Label
var cadence_label: Label
var msg_label: Label
var phase_marker: ColorRect
var lean_tick: ColorRect
var l_fill: ColorRect
var r_fill: ColorRect
var rear_light: ColorRect
var front_light: ColorRect


func _ready() -> void:
	if bike != null:
		return  # the SceneTree harnesses call _ready themselves; building twice duplicates the world
	# Late afternoon: the sun sits low and ahead down Avenue A, so the east block
	# fronts are lit, the west ones are in shade, and every building throws a
	# shadow across the road. That contrast is what makes the blockout read.
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var skym := ProceduralSkyMaterial.new()
	skym.sky_top_color = Color(0.18, 0.34, 0.62)
	skym.sky_horizon_color = Color(0.86, 0.76, 0.62)
	skym.sky_curve = 0.12
	skym.ground_bottom_color = Color(0.20, 0.18, 0.16)
	skym.ground_horizon_color = Color(0.62, 0.55, 0.46)
	skym.sun_angle_max = 6.0
	skym.sun_curve = 0.08
	sky.sky_material = skym
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.46
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 0.95
	e.tonemap_white = 6.0
	e.ssao_enabled = true
	e.ssao_radius = 2.5
	e.ssao_intensity = 2.2
	e.ssao_power = 1.4
	e.ssao_light_affect = 0.15
	e.glow_enabled = true
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	e.glow_intensity = 0.42
	e.glow_bloom = 0.05
	e.glow_hdr_threshold = 1.25   # only the lamp heads and lit panes clear this
	e.set("glow_levels/3", 1.0)
	e.set("glow_levels/5", 0.5)
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_light_color = Color(0.66, 0.68, 0.78)
	e.fog_sun_scatter = 0.2
	e.fog_density = 0.20        # enough to sort the skyline into planes, no more
	e.fog_aerial_perspective = 0.1
	e.fog_sky_affect = 0.1
	e.fog_depth_begin = 120.0
	e.fog_depth_end = 540.0
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-29, 128, 0)
	sun.light_color = Color(1.0, 0.86, 0.68)
	sun.light_energy = 1.35
	sun.light_angular_distance = 0.8   # softens the shadow edge with distance
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 190.0
	sun.directional_shadow_split_1 = 0.06
	sun.directional_shadow_split_2 = 0.16
	sun.directional_shadow_split_3 = 0.42
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.9
	add_child(sun)

	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(700, 700)   # the city runs to z = -262; 500 stopped short
	ground.mesh = pm
	var sh := Shader.new()
	sh.code = GROUND_SHADER
	var sm := ShaderMaterial.new()
	sm.shader = sh
	ground.material_override = sm
	add_child(ground)

	# Order is load-bearing: parked cars, then traffic, then the city. The bike
	# and the traffic tests index _obstacles by _traffic_i0, so nothing may be
	# inserted ahead of the traffic block.
	var obstacles: Array[AABB] = []
	_build_cars(obstacles)
	_obstacles = obstacles
	_build_traffic()
	_build_city()
	_build_cones()
	_build_terrain()

	bike = BikeScript.new()
	bike.obstacles = obstacles
	bike.ground = ground_height
	bike.position = start_pos
	add_child(bike)
	bike.crashed.connect(_on_bike_crashed)

	cam = Camera3D.new()
	cam.fov = FOV_BASE
	cam.position = start_pos + Vector3(0, CAM_RISE_REST + 1.4, CAM_DIST_REST)
	add_child(cam)
	_cam_pos = cam.position
	_build_streaks()

	blur_rect = _fx_layer(-2, RADIAL_BLUR_SHADER)
	blur_mat = blur_rect.material as ShaderMaterial
	vignette_rect = _fx_layer(-1, VIGNETTE_SHADER)
	vignette_mat = vignette_rect.material as ShaderMaterial

	_build_hud()
	_build_audio()


func _process(dt: float) -> void:
	if Input.is_action_just_pressed("restart"):
		bike.reset_to(start_pos)
		_cam_pos = start_pos + Vector3(0, CAM_RISE_REST + 1.4, CAM_DIST_REST)  # don't fly back
		_cam_clip = CAM_DIST_REST

	_update_camera(dt)
	_update_audio(dt)
	_update_rumble(dt)

	# HUD
	speed_label.text = "%3.0f km/h" % (bike.speed * 3.6)
	cadence_label.text = "%3.0f rpm%s%s" % [bike.cadence * 60.0 / TAU, "  SKID" if bike.skid else "", "  FOOT DOWN" if bike.foot_down else ""]
	phase_marker.position.x = 320.0 * bike.crank_phase / TAU
	lean_tick.position.x = 640.0 + clampf(bike.lean / 1.1, -1.0, 1.0) * 150.0
	lean_tick.color = Color(1, 1, 0.2).lerp(Color(1, 0.15, 0.1), bike.danger)
	l_fill.size.y = 60.0 * Input.get_action_strength("pedal_left")
	r_fill.size.y = 60.0 * Input.get_action_strength("pedal_right")
	l_fill.position.y = 60.0 - l_fill.size.y
	r_fill.position.y = 60.0 - r_fill.size.y
	rear_light.color = Color(1, 0.2, 0.1) if Input.get_action_strength("brake_rear") > 0.1 else Color(0.3, 0.12, 0.1)
	front_light.color = Color(1, 0.2, 0.1) if Input.get_action_strength("brake_front") > 0.1 else Color(0.3, 0.12, 0.1)
	msg_label.text = bike.message
	msg_label.modulate.a = clampf(bike.message_t, 0.0, 1.0)


func _physics_process(dt: float) -> void:
	_update_traffic(dt)


func _update_camera(dt: float) -> void:
	var speed: float = bike.speed
	var fast := clampf(speed / CAM_SPEED_REF, 0.0, 1.0)
	var fwd: Vector3 = bike.forward_dir()
	var right := fwd.cross(Vector3.UP)

	# +ve = turning right; bike.gd subtracts the turn rate from yaw
	var d_yaw := -wrapf(bike.yaw - _prev_yaw, -PI, PI) / maxf(dt, 0.0001)
	_prev_yaw = bike.yaw
	_yaw_rate = lerpf(_yaw_rate, d_yaw, 1.0 - exp(-8.0 * dt))

	var fov_to := FOV_BASE + FOV_KICK * fast
	var fov_tau := FOV_TAU_WIDEN if fov_to > cam.fov else FOV_TAU_NARROW
	cam.fov = lerpf(cam.fov, fov_to, 1.0 - exp(-dt / fov_tau))

	# rig tightens with speed; y damped slower so jumps don't pogo the frame
	var pivot: Vector3 = bike.position + Vector3(0, 1.4, 0)
	var desired := pivot - fwd * lerpf(CAM_DIST_REST, CAM_DIST_FAST, fast) \
		+ Vector3(0, lerpf(CAM_RISE_REST, CAM_RISE_FAST, fast), 0)
	var kxz := 1.0 - exp(-5.0 * dt)
	_cam_pos.x = lerpf(_cam_pos.x, desired.x, kxz)
	_cam_pos.z = lerpf(_cam_pos.z, desired.z, kxz)
	_cam_pos.y = lerpf(_cam_pos.y, desired.y, 1.0 - exp(-2.5 * dt))
	_cam_pos.y = maxf(_cam_pos.y, ground_height(_cam_pos)["h"] + 0.8)

	# terrain punctuation: blur pulse on both air transitions, shake and thud on
	# touchdown, pop on the way up. Lives here because this is the only place
	# that holds the transition and the sink rate that came with it.
	if bike.airborne != _was_airborne:
		if speed > BLUR_SPEED_MIN:
			_blur_t = BLUR_PULSE
		if bike.airborne:
			if bike.vy > POP_VY_MIN:
				snd_pop.play()  # a jump, not a ramp launch
		else:
			var sink := clampf(absf(_prev_vy) / 8.0, 0.0, 1.0)
			_shake = maxf(_shake, sink * SHAKE_LAND_MAX)
			_rumble_pulse = maxf(_rumble_pulse, 0.3)
			snd_thud.volume_db = _db(THUD_LEVEL * maxf(sink, 0.2))
			snd_thud.play()
		_was_airborne = bike.airborne
	_prev_vy = bike.vy
	if bike.skid:
		_shake = maxf(_shake, SHAKE_SKID)
	_shake = maxf(_shake - dt * SHAKE_LAND_MAX / SHAKE_DECAY, 0.0)
	_shake_phase += dt

	# Occlusion: slide along the same ray the rig already chose, so the framing
	# never swings — only the distance changes. Snapping in has to beat the wall
	# arriving; easing out has to be slow enough that a lamp post edge or a
	# doorway gap does not pump the camera.
	var reach := _cam_pos.distance_to(pivot)
	var want := camera_clip(pivot, _cam_pos).distance_to(pivot)
	_cam_clip = lerpf(_cam_clip, want,
		1.0 - exp(-dt / (CAM_CLIP_IN if want < _cam_clip else CAM_CLIP_OUT)))
	var base := _cam_pos
	if reach > 0.001:
		base = pivot + (_cam_pos - pivot) / reach * clampf(_cam_clip, CAM_CLIP_MIN, reach)
	cam.position = base + (right * sin(_shake_phase * 47.0)
		+ Vector3.UP * sin(_shake_phase * 31.0 + 1.7)) * _shake

	# look down the road and into the turn, damped so it never snaps
	var lead := fwd * lerpf(CAM_LEAD_REST, CAM_LEAD_FAST, fast) \
		+ right * clampf(_yaw_rate * CAM_LEAD_TURN, -3.0, 3.0)
	_cam_lead = _cam_lead.lerp(lead, 1.0 - exp(-6.0 * dt))
	cam.look_at(pivot + _cam_lead)

	var vig := smoothstep(8.0, CAM_SPEED_REF, speed) * 0.5
	vignette_rect.visible = vig > 0.003
	if vignette_rect.visible:
		vignette_mat.set_shader_parameter("strength", vig)
		vignette_mat.set_shader_parameter("danger", bike.danger)

	_blur_t = maxf(_blur_t - dt, 0.0)
	blur_rect.visible = _blur_t > 0.0  # hidden = no screen copy
	if blur_rect.visible:
		var b := _blur_t / BLUR_PULSE
		blur_mat.set_shader_parameter("amount", b * b)

	streaks.emitting = speed > STREAK_SPEED_MIN
	if streaks.emitting:
		streaks.amount_ratio = clampf((speed - STREAK_SPEED_MIN) / 5.0, 0.15, 1.0)


## Weak motor ramps with danger; strong motor is a decaying pulse fed by crash,
## touchdown, and crossing into the red.
func _update_rumble(dt: float) -> void:
	var d: float = bike.danger
	if d > 0.85 and _prev_danger <= 0.85:
		_rumble_pulse = maxf(_rumble_pulse, 0.6)
	_prev_danger = d
	_rumble_pulse = maxf(_rumble_pulse - dt / RUMBLE_PULSE_DECAY, 0.0)
	if not Input.get_connected_joypads().is_empty():
		var weak := maxf(d * RUMBLE_WEAK_MAX, bike.stroke / BikeScript.STROKE_KICK * 0.35)
		Input.start_joy_vibration(0, weak, _rumble_pulse, 0.08)


## Speed drives the bed; the rest fire on state changes. Gains ramp in linear
## amplitude and convert once at the end — ramping decibels crawls at the quiet
## end and lurches at the loud end.
func _update_audio(dt: float) -> void:
	var speed: float = bike.speed
	var fast := clampf(speed / CAM_SPEED_REF, 0.0, 1.0)

	var tire_to := 0.0 if bike.airborne else TIRE_LEVEL * clampf(speed / TIRE_SPEED_REF, 0.0, 1.0)
	_tire_gain = lerpf(_tire_gain, tire_to, 1.0 - exp(-dt / TIRE_TAU))
	snd_tire.volume_db = _db(_tire_gain)
	snd_tire.pitch_scale = 1.0 + TIRE_PITCH_RISE * fast

	var wind_to := WIND_LEVEL * fast * fast * (WIND_AIR_MULT if bike.airborne else 1.0)
	_wind_gain = lerpf(_wind_gain, wind_to, 1.0 - exp(-4.0 * dt))
	snd_wind.volume_db = _db(_wind_gain)

	var skid_to := SKID_LEVEL * clampf(speed / 6.0, 0.0, 1.0) if bike.skid else 0.0
	var skid_tau := SKID_ATTACK if skid_to > _skid_gain else SKID_RELEASE
	_skid_gain = lerpf(_skid_gain, skid_to, 1.0 - exp(-dt / skid_tau))
	snd_skid.volume_db = _db(_skid_gain)

	# freewheel pawls: the wheel has to be outrunning the cranks
	var wheel_crank: float = speed / BikeScript.WHEEL_R / BikeScript.GEAR_RATIO
	_tick_t -= dt
	if speed > 1.0 and bike.crank_speed < wheel_crank - TICK_COAST_GAP:
		if _tick_t <= 0.0:
			_tick_t = 1.0 / clampf(speed * TICK_PER_M, 4.0, 45.0)
			snd_tick.volume_db = _db(TICK_LEVEL * clampf(speed / 8.0, 0.35, 1.0))
			snd_tick.play()
	else:
		_tick_t = 0.0

	if bike.danger > CHIRP_ON and _chirp_armed:
		_chirp_armed = false
		snd_chirp.play()
	elif bike.danger < CHIRP_OFF:
		_chirp_armed = true


func _on_bike_crashed(_kind: String) -> void:
	_rumble_pulse = 1.0
	snd_crash.play()


## The three beds run from boot and are mixed with volume alone, so none of them
## has to restart mid-ride and none can be caught part-way through a loop.
func _build_audio() -> void:
	snd_tire = _player("tire_loop", true)
	snd_wind = _player("wind_loop", true)
	snd_skid = _player("skid_loop", true)
	snd_tick = _player("freewheel", false)
	snd_chirp = _player("chirp", false)
	snd_thud = _player("thud", false)
	snd_crash = _player("crash", false)
	snd_pop = _player("pop", false)
	snd_passby = _player("passby", false)
	snd_chirp.volume_db = _db(CHIRP_LEVEL)
	snd_crash.volume_db = _db(CRASH_LEVEL)
	snd_pop.volume_db = _db(POP_LEVEL)
	snd_passby.volume_db = _db(PASSBY_LEVEL)


func _player(file: String, bed: bool) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = load("res://assets/audio/%s.wav" % file)
	p.volume_db = SILENT_DB
	p.autoplay = bed
	add_child(p)
	return p


func _db(gain: float) -> float:
	return linear_to_db(gain) if gain > 0.0001 else SILENT_DB


## Full-rect shader pass on its own CanvasLayer. Negative order keeps it under the HUD.
func _fx_layer(order: int, code: String) -> ColorRect:
	var layer := CanvasLayer.new()
	layer.layer = order
	add_child(layer)
	var sh := Shader.new()
	sh.code = code
	var sm := ShaderMaterial.new()
	sm.shader = sh
	var r := ColorRect.new()
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.material = sm
	r.visible = false
	layer.add_child(r)
	return r


## Thin quads streaming past the lens edges, parented to the camera.
func _build_streaks() -> void:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3(0, 0, 1)
	pm.emission_ring_height = 1.0
	pm.emission_ring_radius = 5.0
	pm.emission_ring_inner_radius = 2.6   # hollow centre: streaks only near the FOV edge
	pm.direction = Vector3(0, 0, 1)
	pm.spread = 6.0
	pm.initial_velocity_min = 26.0
	pm.initial_velocity_max = 40.0
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.6
	pm.scale_max = 1.4

	var qm := QuadMesh.new()
	qm.size = Vector2(0.03, 1.1)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1, 1, 1, 0.22)
	qm.material = mat

	streaks = GPUParticles3D.new()
	streaks.process_material = pm
	streaks.draw_pass_1 = qm
	streaks.amount = STREAK_MAX
	streaks.lifetime = 0.55
	streaks.local_coords = true
	streaks.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	streaks.draw_order = GPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	streaks.visibility_aabb = AABB(Vector3(-7, -7, -2), Vector3(14, 14, 28))
	streaks.position = Vector3(0, 0, -13.0)  # spawn ring ahead, flows back past the lens
	streaks.emitting = false
	cam.add_child(streaks)


func _build_cars(obstacles: Array[AABB]) -> void:
	var car_cols := [Color(0.5, 0.5, 0.55), Color(0.6, 0.25, 0.2), Color(0.2, 0.3, 0.55), Color(0.55, 0.5, 0.3)]
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for side: float in [-1.0, 1.0]:
		var z := 0.0
		while z > -240.0:
			z -= rng.randf_range(8.0, 16.0)
			if rng.randf() < 0.3:
				continue  # gap
			var x := side * 6.0
			var size := Vector3(1.8, 1.4, 4.4)
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = size
			mi.mesh = bm
			mi.position = Vector3(x, size.y * 0.5, z)
			mi.material_override = _mat(car_cols[rng.randi() % car_cols.size()])
			add_child(mi)
			obstacles.append(AABB(Vector3(x - size.x / 2, 0, z - size.z / 2), size))


## True when z is TRAFFIC_HEADWAY clear of every other car in the lane and
## TRAFFIC_STAGGER clear of the other lane on the same side. The second test is
## what guarantees a diagonal gap: a side is never blocked across both lanes.
func _traffic_slot_free(lane: int, self_i: int, z: float) -> bool:
	var pair: int = TRAFFIC_LANES[lane]["pair"]
	for i in _traffic.size():
		if i == self_i:
			continue
		var c: Dictionary = _traffic[i]
		var gap := absf(c["z"] - z)
		if c["lane"] == lane and gap < TRAFFIC_HEADWAY:
			return false
		if c["lane"] == pair and gap < TRAFFIC_STAGGER:
			return false
	return true


## Re-entry z for a recycled car. The search always steps +Z, which is out the
## back for the same-direction lanes and further up the street for the oncoming
## ones — either way it moves away from the stunt strip, never toward it.
func _traffic_entry(lane: int, self_i: int) -> float:
	var base: float = TRAFFIC_Z_HI if TRAFFIC_LANES[lane]["dir"] < 0.0 else TRAFFIC_Z_LO
	for k in 16:
		var z := base + k * TRAFFIC_STAGGER
		if _traffic_slot_free(lane, self_i, z):
			return z
	return base + 16 * TRAFFIC_STAGGER


func _build_traffic() -> void:
	_traffic_rng.seed = 20260810
	var cols := [Color(0.5, 0.5, 0.55), Color(0.6, 0.25, 0.2), Color(0.2, 0.3, 0.55),
		Color(0.55, 0.5, 0.3), Color(0.7, 0.7, 0.72)]
	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.albedo_color = Color(1, 0.97, 0.85)
	lamp_mat.emission_enabled = true
	lamp_mat.emission = Color(1, 0.95, 0.75)
	lamp_mat.emission_energy_multiplier = 4.0
	_traffic_i0 = _obstacles.size()
	for i in TRAFFIC_COUNT:
		var lane: int = i % TRAFFIC_LANES.size()
		var lc: Dictionary = TRAFFIC_LANES[lane]
		var dir: float = lc["dir"]
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = TRAFFIC_CAR
		mi.mesh = bm
		mi.material_override = _mat(cols[_traffic_rng.randi() % cols.size()])
		if dir > 0.0:
			# headlights: at 100 m the box is a few pixels, but the pair of bright
			# dots reads as "coming at you" long before the shape does
			for sx: float in [-0.55, 0.55]:
				var lamp := MeshInstance3D.new()
				var lb := BoxMesh.new()
				lb.size = Vector3(0.34, 0.2, 0.12)
				lamp.mesh = lb
				lamp.position = Vector3(sx, -0.2, TRAFFIC_CAR.z * 0.5)
				lamp.material_override = lamp_mat
				mi.add_child(lamp)
		add_child(mi)

		# opening grid: one lane's cars are evenly spread over TRAFFIC_FILL with
		# enough jitter to look unplanned but not enough to break the headway
		var in_lane: int = ceili(float(TRAFFIC_COUNT - lane) / TRAFFIC_LANES.size())
		var slot: float = (i / TRAFFIC_LANES.size() + 0.5 + _traffic_rng.randf_range(-0.25, 0.25)) \
			* TRAFFIC_FILL / in_lane
		var base: float = TRAFFIC_Z_HI if dir < 0.0 else TRAFFIC_Z_LO
		var z := base + dir * slot
		_traffic.append({"mesh": mi, "lane": lane, "z": z, "v": 0.0, "v_now": 0.0, "armed": true})
		for _k in 3:  # nudge deeper until the stagger clears; bounded so it stays short of the strip
			if _traffic_slot_free(lane, i, z):
				break
			z += dir * TRAFFIC_STAGGER
		var c: Dictionary = _traffic[i]
		c["z"] = z
		c["v"] = _traffic_rng.randf_range(lc["v0"], lc["v1"])
		c["v_now"] = c["v"]
		_obstacles.append(AABB())
		_traffic_place(i)


## Write a car's mesh and its AABB entry from its lane and z. One source for both
## so collision can never drift off the thing you are looking at.
func _traffic_place(i: int) -> void:
	var c: Dictionary = _traffic[i]
	var x: float = TRAFFIC_LANES[c["lane"]]["x"]
	var z: float = c["z"]
	c["mesh"].position = Vector3(x, TRAFFIC_CAR.y * 0.5, z)
	_obstacles[_traffic_i0 + i] = AABB(
		Vector3(x - TRAFFIC_CAR.x * 0.5, 0.0, z - TRAFFIC_CAR.z * 0.5), TRAFFIC_CAR)


func _update_traffic(dt: float) -> void:
	var bp: Vector3 = bike.position
	var bv: Vector3 = bike.forward_dir() * bike.speed
	var riding: bool = bike.state == BikeScript.RIDING

	# Pass one reads the frame the bike already survived: its collision test ran
	# against these same boxes, so anything still inside PASSBY_NEAR here missed.
	for i in _traffic.size():
		var c: Dictionary = _traffic[i]
		var box: AABB = _obstacles[_traffic_i0 + i]
		var dx: float = bp.x - clampf(bp.x, box.position.x, box.end.x)
		var dz: float = bp.z - clampf(bp.z, box.position.z, box.end.z)
		var d := sqrt(dx * dx + dz * dz)
		if d > PASSBY_REARM:
			c["armed"] = true
		elif c["armed"] and d < PASSBY_NEAR and riding:
			var car_v := Vector3(0, 0, TRAFFIC_LANES[c["lane"]]["dir"] * c["v_now"])
			if (bv - car_v).length() > PASSBY_REL_SPEED:
				c["armed"] = false
				snd_passby.pitch_scale = randf_range(0.9, 1.1)
				snd_passby.play()
				_rumble_pulse = maxf(_rumble_pulse, PASSBY_RUMBLE)

		# car-following: a faster car takes the speed of the one it is closing on
		# rather than stacking into it, so a lane can never compact into a wall
		var v: float = c["v"]
		var lead_gap := INF
		var lead_v := 0.0
		for j in _traffic.size():
			var o: Dictionary = _traffic[j]
			if j == i or o["lane"] != c["lane"]:
				continue
			var g: float = (o["z"] - c["z"]) * TRAFFIC_LANES[c["lane"]]["dir"]
			if g > 0.0 and g < lead_gap:
				lead_gap = g
				lead_v = o["v_now"]
		if lead_gap < INF:
			v = minf(v, lead_v + maxf(lead_gap - TRAFFIC_HEADWAY, 0.0) / dt)
		c["v_now"] = v

	for i in _traffic.size():
		var c: Dictionary = _traffic[i]
		var dir: float = TRAFFIC_LANES[c["lane"]]["dir"]
		c["z"] += dir * c["v_now"] * dt
		var exit_z: float = TRAFFIC_Z_LO if dir < 0.0 else TRAFFIC_Z_HI
		if (c["z"] - exit_z) * dir > 0.0:
			c["z"] = _traffic_entry(c["lane"], i)
			var lc: Dictionary = TRAFFIC_LANES[c["lane"]]
			c["v"] = _traffic_rng.randf_range(lc["v0"], lc["v1"])
			c["v_now"] = c["v"]
			c["armed"] = true
		_traffic_place(i)


## Distance from x to the nearest avenue centreline. A lot fronts whichever end
## of its strip this comes out smaller on.
func _avenue_dist(x: float) -> float:
	var d := INF
	for ax: float in AVENUES:
		d = minf(d, absf(x - ax))
	return d


## True when a footprint reaches into either corridor the tests hold clear.
## Every city placement goes through this — it is the one rule that keeps the
## original street and the stunt run rideable.
func _reserved(x0: float, x1: float, z_hi: float, z_lo: float) -> bool:
	if x0 < KEEP_X and x1 > -KEEP_X and z_lo < KEEP_Z_HI and z_hi > KEEP_Z_LO:
		return true
	return x0 < STRIP_X and x1 > -STRIP_X and z_lo < STRIP_Z_HI and z_hi > STRIP_Z_LO


## True when a prop clears every street's asphalt by PROP_MARGIN. Dropping the
## slots that fail is what empties the junctions and keeps cross-street furniture
## out of Avenue A.
func _clear_of_streets(x: float, z: float) -> bool:
	for ax: float in AVENUES:
		if absf(x - ax) < AVE_HW + PROP_MARGIN:
			return false
	for cz: float in CROSSES:
		if absf(z - cz) < CROSS_HW + PROP_MARGIN:
			return false
	return true


## True at an alley crossing. A dumpster dropped in one would leave neither run
## the 3 m of clear ground the city test demands, so nothing is placed there.
func _at_alley_crossing(x: float, z: float) -> bool:
	for a: Dictionary in ALLEYS:
		if a["axis"] != "x" or a["hi"] < x or a["lo"] > x:
			continue
		if absf(z - a["at"]) < ALLEY_HW + 2.0:
			return true
	return false


## Keeps props off an alley ramp and out of the ground it launches you over.
func _near_terrain(x: float, z: float) -> bool:
	for f: Dictionary in TERRAIN:
		if f["kind"] != "ramp" or absf(x - f["x"]) > f["hw"] + 2.0:
			continue
		if z < f["z_base"] + 4.0 and z > f["z_lip"] - 16.0:
			return true
	return false


## One scaled cube. `solid` makes it something the bike clips on; the whole city
## is built out of this call and the shared unit mesh behind it.
func _city_box(pos: Vector3, size: Vector3, mat: Material, solid: bool, shadow: bool) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _unit_box
	mi.material_override = mat
	mi.position = pos
	mi.scale = size
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	if solid:
		_obstacles.append(AABB(pos - size * 0.5, size))


func _build_city() -> void:
	_city_i0 = _obstacles.size()
	_unit_box = BoxMesh.new()
	_unit_box.size = Vector3.ONE

	var facade := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = FACADE_SHADER
	facade.shader = sh

	var rng := RandomNumberGenerator.new()
	rng.seed = 20260811
	for bx: Array in BLOCK_X:
		for bz: Array in BLOCK_Z:
			_build_block(bx, bz, facade, rng)
	_build_furniture(rng)
	_build_alley_props(rng)


## A block is split lengthways by its service alley, then each strip is filled
## with lots wherever a cross-alley does not cut it.
func _build_block(bx: Array, bz: Array, facade: ShaderMaterial, rng: RandomNumberGenerator) -> void:
	var strips := [[bx[0], bx[1]]]
	for a: Dictionary in ALLEYS:
		if a["axis"] != "z" or a["at"] <= bx[0] or a["at"] >= bx[1]:
			continue
		if a["hi"] <= bz[1] or a["lo"] >= bz[0]:
			continue
		strips = [[bx[0], a["at"] - ALLEY_HW], [a["at"] + ALLEY_HW, bx[1]]]
	for s: Array in strips:
		for run: Array in _lot_runs(s[0], s[1], bz[0], bz[1]):
			_fill_lots(s[0], s[1], run[0], run[1], facade, rng)


## The z spans of a strip that no cross-alley eats into, high z first.
func _lot_runs(x0: float, x1: float, z_hi: float, z_lo: float) -> Array:
	var cuts := []
	for a: Dictionary in ALLEYS:
		if a["axis"] != "x" or a["hi"] <= x0 or a["lo"] >= x1:
			continue
		if a["at"] >= z_hi or a["at"] <= z_lo:
			continue
		cuts.append(a["at"])
	cuts.sort()
	cuts.reverse()
	var runs := []
	var top := z_hi
	for c: float in cuts:
		if top - (c + ALLEY_HW) > 8.0:
			runs.append([top, c + ALLEY_HW])
		top = c - ALLEY_HW
	if top - z_lo > 8.0:
		runs.append([top, z_lo])
	return runs


func _fill_lots(x0: float, x1: float, z_hi: float, z_lo: float,
		facade: ShaderMaterial, rng: RandomNumberGenerator) -> void:
	var front_x := x0
	var front_n := -1.0               # outward normal of the street-facing wall
	if _avenue_dist(x1) < _avenue_dist(x0):
		front_x = x1
		front_n = 1.0
	var z := z_hi
	while z - z_lo > 8.0:
		var d := minf(rng.randf_range(LOT_DEPTH[0], LOT_DEPTH[1]), z - z_lo)
		if rng.randf() > LOT_VACANT:
			# the setback comes off the alley side, so the frontage stays on the lot line
			var inset := rng.randf_range(0.0, BLD_INSET)
			var lx0 := x0 + (inset if front_n > 0.0 else 0.0)
			var lx1 := x1 - (inset if front_n < 0.0 else 0.0)
			var h: float = rng.randf_range(BLD_TOWER_H[0], BLD_TOWER_H[1]) \
				if rng.randf() < BLD_TOWER_P else rng.randf_range(BLD_H[0], BLD_H[1])
			if not _reserved(lx0, lx1, z, z - d):
				_build_lot(lx0, lx1, z, z - d, h, front_x, front_n,
					rng.randf() < AWNING_P, AWNING_COLS[rng.randi() % AWNING_COLS.size()], facade)
		z -= d + rng.randf_range(LOT_GAP[0], LOT_GAP[1])


## One building. Only the tower is solid: the plinth overhangs by less than the
## bike's clip radius, and the awning hangs above head height.
func _build_lot(x0: float, x1: float, z_hi: float, z_lo: float, h: float,
		front_x: float, front_n: float, awning: bool, awning_col: Color,
		facade: ShaderMaterial) -> void:
	var size := Vector3(x1 - x0, h, z_hi - z_lo)
	var pos := Vector3((x0 + x1) * 0.5, h * 0.5, (z_hi + z_lo) * 0.5)
	_city_box(pos, size, facade, true, true)
	_buildings.append(AABB(pos - size * 0.5, size))
	_city_box(Vector3(pos.x, 0.45, pos.z), Vector3(size.x + 0.5, 0.9, size.z + 0.5),
		_mat(Color(0.26, 0.25, 0.24)), false, false)
	if awning:
		_city_box(Vector3(front_x + front_n * 0.65, 2.75, pos.z),
			Vector3(1.3, 0.16, size.z * 0.7), _mat(awning_col), false, false)


## Lamp posts down every kerb, with hydrants and planters rotating through the
## spare slots. A slot that lands inside another street is dropped whole.
func _build_furniture(rng: RandomNumberGenerator) -> void:
	var post := _mat(Color(0.17, 0.17, 0.18))
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(1.0, 0.96, 0.84)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.86, 0.62)
	glow.emission_energy_multiplier = 6.0
	var hydrant := _mat(Color(0.62, 0.16, 0.12))
	var planter := _mat(Color(0.34, 0.33, 0.30))
	var leaf := _mat(Color(0.20, 0.34, 0.16))

	var slots := []   # [centreline point, outward unit, street half-width]
	for ax: float in AVENUES:
		for i in int((CITY_Z_HI - CITY_Z_LO) / LAMP_SPACING_AVE):
			var z := CITY_Z_HI - (i + 0.5) * LAMP_SPACING_AVE
			for s: float in [-1.0, 1.0]:
				slots.append([Vector3(ax, 0, z), Vector3(s, 0, 0), AVE_HW])
	for cz: float in CROSSES:
		for i in int(2.0 * CITY_X / LAMP_SPACING_CROSS):
			var x := -CITY_X + (i + 0.5) * LAMP_SPACING_CROSS
			for s: float in [-1.0, 1.0]:
				slots.append([Vector3(x, 0, cz), Vector3(0, 0, s), CROSS_HW])

	for k in slots.size():
		var c: Vector3 = slots[k][0]
		var out: Vector3 = slots[k][1]
		var hw: float = slots[k][2]
		var p := c + out * (hw + 1.4)
		if not _clear_of_streets(p.x, p.z):
			continue
		var across := Vector3(absf(out.x), 0.0, absf(out.z))  # out over the road
		var along := Vector3(absf(out.z), 0.0, absf(out.x))   # down it
		_city_box(Vector3(p.x, LAMP_H * 0.5, p.z), Vector3(0.16, LAMP_H, 0.16), post, true, false)
		var head := p - out * 0.8
		_city_box(Vector3((p.x + head.x) * 0.5, LAMP_H + 0.02, (p.z + head.z) * 0.5),
			Vector3(0.1, 0.1, 0.1) + across * 0.8, post, false, false)
		_city_box(Vector3(head.x, LAMP_H - 0.14, head.z),
			Vector3(0.36, 0.22, 0.36) + along * 0.5, glow, false, false)

		if k % 5 == 1:
			var q := c + out * (hw + 1.0)
			_city_box(Vector3(q.x, 0.34, q.z), Vector3(0.30, 0.68, 0.30), hydrant, true, false)
		elif k % 5 == 3:
			var q := c + out * (hw + 2.6)
			_city_box(Vector3(q.x, 0.32, q.z), Vector3(1.3, 0.64, 1.3), planter, true, false)
			_city_box(Vector3(q.x, 0.95, q.z), Vector3(1.0, 0.7, 1.0), leaf, false, false)

	# bus shelters, hand-placed down Avenue A where the camera spends its time
	var pane := _mat(Color(0.30, 0.34, 0.36))
	var roof := _mat(Color(0.22, 0.22, 0.24))
	for sh: Array in SHELTERS:
		var x: float = sh[0]
		var z: float = sh[1]
		var n: float = sh[2]          # points at the road
		_city_box(Vector3(x - n * 1.05, 1.25, z), Vector3(0.14, 2.5, 4.2), pane, true, false)
		_city_box(Vector3(x, 2.62, z), Vector3(2.4, 0.14, 4.6), roof, false, true)
		for e: float in [-1.0, 1.0]:
			_city_box(Vector3(x + n * 1.05, 1.25, z + e * 2.0),
				Vector3(0.12, 2.5, 0.12), post, true, false)


## Alley dressing. Dumpsters sit flush to one wall, so the ride-through lane
## stays wider than the 3 m the city test demands, and the two alley stunts get
## the props that explain them.
func _build_alley_props(rng: RandomNumberGenerator) -> void:
	var bin := _mat(Color(0.18, 0.32, 0.26))
	for a: Dictionary in ALLEYS:
		if a["axis"] != "z":
			continue
		var z: float = a["hi"] - 16.0
		while z > a["lo"] + 12.0:
			var size := Vector3(1.24, 1.25, 2.0)
			var s := 1.0 if rng.randf() < 0.5 else -1.0
			var x: float = a["at"] + s * (ALLEY_HW - size.x * 0.5)
			if rng.randf() < 0.55 and _clear_of_streets(x, z) \
					and not _at_alley_crossing(x, z) and not _near_terrain(x, z):
				_city_box(Vector3(x, size.y * 0.5, z), size, bin, true, false)
			z -= rng.randf_range(20.0, 34.0)

	# the plank's dumpster, tucked under its lip, and the dock's roller shutter.
	# Neither is solid: you ride over the first and the wall behind the second is
	# already an obstacle.
	_city_box(Vector3(24.0, 0.4, -105.4), Vector3(1.7, 0.8, 0.9), bin, false, false)
	_city_box(Vector3(-26.4, 1.6, -72.0), Vector3(0.16, 3.2, 4.0),
		_mat(Color(0.38, 0.36, 0.30)), false, false)


## Nearest point on the pivot-to-desired segment that is not inside a building,
## stood off by CAM_CLIP_MARGIN. Returns `desired` when the line is clear.
func camera_clip(pivot: Vector3, desired: Vector3) -> Vector3:
	var d := desired - pivot
	var reach := d.length()
	if reach < 0.001:
		return desired
	var span := AABB(pivot, Vector3.ZERO).expand(desired).grow(0.01)
	var t := 1.0
	for box: AABB in _buildings:
		if not box.intersects(span):
			continue
		var hit := _seg_box_t(pivot, d, box)
		if hit >= 0.0 and hit < t:
			t = hit
	if t >= 1.0:
		return desired
	return pivot + d / reach * clampf(reach * t - CAM_CLIP_MARGIN, CAM_CLIP_MIN, reach)


## Slab test. Returns the fraction along `from + d` where the segment first
## enters `box`, or -1 when it never does. Starting inside returns 0.
func _seg_box_t(from: Vector3, d: Vector3, box: AABB) -> float:
	var t0 := 0.0
	var t1 := 1.0
	for a in 3:
		if absf(d[a]) < 1e-6:
			if from[a] < box.position[a] or from[a] > box.end[a]:
				return -1.0
			continue
		var lo := (box.position[a] - from[a]) / d[a]
		var hi := (box.end[a] - from[a]) / d[a]
		if lo > hi:
			var swap := lo
			lo = hi
			hi = swap
		t0 = maxf(t0, lo)
		t1 = minf(t1, hi)
		if t0 > t1:
			return -1.0
	return t0


func _build_cones() -> void:
	var orange := _mat(Color(0.95, 0.4, 0.05))
	for i in 24:
		var z := -15.0 - i * 7.0
		var x := sin(z * 0.12) * 3.2
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.04
		cm.bottom_radius = 0.16
		cm.height = 0.5
		mi.mesh = cm
		mi.position = Vector3(x, 0.25, z)
		mi.material_override = orange
		add_child(mi)


## Analytic terrain sample. Returns {h: ground height, normal: unit surface normal}.
func ground_height(pos: Vector3) -> Dictionary:
	for f in TERRAIN:
		if absf(pos.x - f["x"]) > f["hw"]:
			continue
		if f["kind"] == "ramp":
			var span: float = f["z_lip"] - f["z_base"]
			var t: float = (pos.z - f["z_base"]) / span
			if t < 0.0 or t > 1.0:
				continue
			return {"h": t * f["h"], "normal": Vector3(0.0, 1.0, -f["h"] / span).normalized()}
		if pos.z > f["z0"] or pos.z < f["z1"]:
			continue
		var u: float = (f["z0"] - pos.z) / f["wave"]
		var a: float = f["amp"] * 0.5
		return {
			"h": a * (1.0 - cos(TAU * u)),
			"normal": Vector3(0.0, 1.0, a * TAU * sin(TAU * u) / f["wave"]).normalized(),
		}
	return {"h": 0.0, "normal": Vector3.UP}


func _build_terrain() -> void:
	for f in TERRAIN:
		var deck := _mat(f.get("col", DECK_COL))
		deck.cull_mode = BaseMaterial3D.CULL_DISABLED  # roller strip is a single-sided sweep
		var mi := MeshInstance3D.new()
		mi.material_override = deck
		if f["kind"] == "ramp":
			var span: float = f["z_lip"] - f["z_base"]
			var prism := PrismMesh.new()
			prism.size = Vector3(absf(span), f["h"], f["hw"] * 2.0)
			prism.left_to_right = 1.0  # apex to +X, then yawed onto the lip end
			mi.mesh = prism
			mi.position = Vector3(f["x"], f["h"] * 0.5, (f["z_base"] + f["z_lip"]) * 0.5)
			mi.rotation.y = -PI * 0.5 * signf(span)
		else:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var steps := 96
			for i in steps:
				var za: float = lerpf(f["z0"], f["z1"], float(i) / steps)
				var zb: float = lerpf(f["z0"], f["z1"], float(i + 1) / steps)
				var ha: float = ground_height(Vector3(f["x"], 0.0, za))["h"]
				var hb: float = ground_height(Vector3(f["x"], 0.0, zb))["h"]
				var xl: float = f["x"] - f["hw"]
				var xr: float = f["x"] + f["hw"]
				st.set_normal(ground_height(Vector3(f["x"], 0.0, (za + zb) * 0.5))["normal"])
				for v in [Vector3(xl, ha, za), Vector3(xr, ha, za), Vector3(xr, hb, zb),
						Vector3(xl, ha, za), Vector3(xr, hb, zb), Vector3(xl, hb, zb)]:
					st.add_vertex(v)
			mi.mesh = st.commit()
		add_child(mi)


var _mats := {}

func _mat(color: Color) -> StandardMaterial3D:
	if not _mats.has(color):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.85
		_mats[color] = m
	return _mats[color]


func _hud_label(parent: Control, pos: Vector2, size: int) -> Label:
	var l := Label.new()
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	parent.add_child(l)
	return l


func _hud_rect(parent: Control, pos: Vector2, size: Vector2, color: Color) -> ColorRect:
	var r := ColorRect.new()
	r.position = pos
	r.size = size
	r.color = color
	parent.add_child(r)
	return r


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)

	speed_label = _hud_label(root, Vector2(1080, 20), 48)
	cadence_label = _hud_label(root, Vector2(1080, 80), 28)

	# crank phase bar: left half = L stroke, right half = R stroke
	var bar := _hud_rect(root, Vector2(480, 660), Vector2(328, 22), Color(0, 0, 0, 0.5))
	_hud_rect(bar, Vector2(4, 4), Vector2(160, 14), Color(0.3, 0.5, 1, 0.45))
	_hud_rect(bar, Vector2(164, 4), Vector2(160, 14), Color(1, 0.4, 0.3, 0.45))
	phase_marker = _hud_rect(bar, Vector2(0, 0), Vector2(8, 22), Color(1, 1, 1))

	# trigger fill bars
	_hud_rect(root, Vector2(420, 590), Vector2(18, 60), Color(0, 0, 0, 0.5))
	_hud_rect(root, Vector2(850, 590), Vector2(18, 60), Color(0, 0, 0, 0.5))
	l_fill = _hud_rect(root, Vector2(420, 590), Vector2(18, 0), Color(0.3, 0.5, 1))
	r_fill = _hud_rect(root, Vector2(850, 590), Vector2(18, 0), Color(1, 0.4, 0.3))

	# brake lights
	_hud_label(root, Vector2(380, 560), 18).text = "LB rear"
	_hud_label(root, Vector2(860, 560), 18).text = "RB front"
	rear_light = _hud_rect(root, Vector2(400, 560), Vector2(16, 16), Color(0.3, 0.12, 0.1))
	front_light = _hud_rect(root, Vector2(866, 560), Vector2(16, 16), Color(0.3, 0.12, 0.1))

	# lean meter
	_hud_rect(root, Vector2(480, 620), Vector2(328, 10), Color(0, 0, 0, 0.5))
	lean_tick = _hud_rect(root, Vector2(640, 616), Vector2(8, 18), Color(1, 1, 0.2))

	msg_label = _hud_label(root, Vector2(340, 180), 40)
	msg_label.size = Vector2(600, 60)
	msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var help := _hud_label(root, Vector2(20, 640), 16)
	help.text = "LT/RT pedal (L/R arrows)  ·  LB rear / RB front brake (Z/X)  ·  stick steer (A/D)  ·  hold A / Space to preload, release to jump  ·  P / D-pad up auto-pedal  ·  R restart"
	help.modulate = Color(1, 1, 1, 0.7)
