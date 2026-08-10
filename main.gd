extends Node3D
## Test world: street grid, parked cars to weave, cone slalom, chase cam, HUD.

const BikeScript := preload("res://bike.gd")

const GROUND_SHADER := """
shader_type spatial;
void fragment() {
	vec2 wp = (UV - 0.5) * 500.0;
	vec2 g = abs(fract(wp / 5.0) - 0.5);
	float line = smoothstep(0.44, 0.5, max(g.x, g.y));
	float street = smoothstep(9.0, 7.5, abs(wp.x));
	vec3 base = mix(vec3(0.16, 0.16, 0.17), vec3(0.10, 0.10, 0.11), street);
	ALBEDO = mix(base, vec3(0.32, 0.32, 0.34), line * 0.5);
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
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
const TERRAIN := [
	{"kind": "roll", "x": 0.0, "hw": 4.0, "z0": -180.0, "z1": -198.0, "amp": 0.4, "wave": 6.0},
	{"kind": "ramp", "x": 0.0, "hw": 2.0, "z_base": -203.0, "z_lip": -206.5, "h": 0.7},
	{"kind": "ramp", "x": 0.0, "hw": 2.5, "z_base": -215.0, "z_lip": -220.0, "h": 1.2},
	{"kind": "ramp", "x": 0.0, "hw": 3.0, "z_base": -230.0, "z_lip": -234.5, "h": 2.0},  # kicker
	{"kind": "ramp", "x": 0.0, "hw": 4.0, "z_base": -246.0, "z_lip": -240.0, "h": 1.8},  # landing, 5.5 m gap
]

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
var _traffic_rng := RandomNumberGenerator.new()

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
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var skym := ProceduralSkyMaterial.new()
	skym.sky_top_color = Color(0.3, 0.5, 0.8)
	skym.sky_horizon_color = Color(0.75, 0.78, 0.85)
	skym.ground_bottom_color = Color(0.2, 0.18, 0.16)
	skym.ground_horizon_color = Color(0.65, 0.65, 0.68)
	sky.sky_material = skym
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.6
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	add_child(sun)

	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(500, 500)
	ground.mesh = pm
	var sh := Shader.new()
	sh.code = GROUND_SHADER
	var sm := ShaderMaterial.new()
	sm.shader = sh
	ground.material_override = sm
	add_child(ground)

	var obstacles: Array[AABB] = []
	_build_cars(obstacles)
	_obstacles = obstacles
	_build_traffic()
	_build_buildings()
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
	cam.position = _cam_pos + (right * sin(_shake_phase * 47.0)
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
		Input.start_joy_vibration(0, d * RUMBLE_WEAK_MAX, _rumble_pulse, 0.08)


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


func _build_buildings() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for side: float in [-1.0, 1.0]:
		var z := 20.0
		while z > -260.0:
			var w := rng.randf_range(8.0, 14.0)
			var h := rng.randf_range(8.0, 26.0)
			z -= w * 0.5
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(10, h, w)
			mi.mesh = bm
			mi.position = Vector3(side * 20.0, h * 0.5, z)
			var shade := rng.randf_range(0.25, 0.5)
			mi.material_override = _mat(Color(shade, shade, shade * 1.05))
			add_child(mi)
			z -= w * 0.5 + rng.randf_range(2.0, 6.0)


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
	var deck := _mat(Color(0.45, 0.33, 0.2))
	deck.cull_mode = BaseMaterial3D.CULL_DISABLED  # roller strip is a single-sided sweep
	for f in TERRAIN:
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
