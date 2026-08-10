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
	_build_buildings()
	_build_cones()
	_build_terrain()

	bike = BikeScript.new()
	bike.obstacles = obstacles
	bike.ground = ground_height
	bike.position = start_pos
	add_child(bike)

	cam = Camera3D.new()
	cam.fov = 70.0
	cam.position = start_pos + Vector3(0, 3, 8)
	add_child(cam)

	_build_hud()


func _process(dt: float) -> void:
	if Input.is_action_just_pressed("restart"):
		bike.reset_to(start_pos)

	# chase cam
	var fwd: Vector3 = bike.forward_dir()
	var target: Vector3 = bike.position + Vector3(0, 1.4, 0)
	var desired := target - fwd * 7.0 + Vector3(0, 2.6, 0)
	cam.position = cam.position.lerp(desired, 1.0 - exp(-5.0 * dt))
	cam.look_at(target + fwd * 2.0)
	cam.fov = lerpf(cam.fov, 70.0 + minf(bike.speed, 22.0) * 0.9, 1.0 - exp(-3.0 * dt))

	# HUD
	speed_label.text = "%3.0f km/h" % (bike.speed * 3.6)
	cadence_label.text = "%3.0f rpm%s%s" % [bike.cadence * 60.0 / TAU, "  SKID" if bike.skid else "", "  FOOT DOWN" if bike.foot_down else ""]
	phase_marker.position.x = 320.0 * bike.crank_phase / TAU
	lean_tick.position.x = 640.0 + clampf(bike.lean / 1.1, -1.0, 1.0) * 150.0
	l_fill.size.y = 60.0 * Input.get_action_strength("pedal_left")
	r_fill.size.y = 60.0 * Input.get_action_strength("pedal_right")
	l_fill.position.y = 60.0 - l_fill.size.y
	r_fill.position.y = 60.0 - r_fill.size.y
	rear_light.color = Color(1, 0.2, 0.1) if Input.get_action_strength("brake_rear") > 0.1 else Color(0.3, 0.12, 0.1)
	front_light.color = Color(1, 0.2, 0.1) if Input.get_action_strength("brake_front") > 0.1 else Color(0.3, 0.12, 0.1)
	msg_label.text = bike.message
	msg_label.modulate.a = clampf(bike.message_t, 0.0, 1.0)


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
	help.text = "LT/RT pedal (L/R arrows)  ·  LB rear / RB front brake (Z/X)  ·  stick steer (A/D)  ·  hold A / Space to preload, release to jump  ·  R restart"
	help.modulate = Color(1, 1, 1, 0.7)
