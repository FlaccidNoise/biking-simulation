extends SceneTree
## Headless traffic check: godot --headless --path . --script res://tools/test_traffic.gd
## Steps the real _update_traffic for 60 s, then rides the real bike physics
## through it. Asserts the fairness invariants rather than eyeballing them.

const SECONDS := 60
const Z_FLOOR := -175.5    # stunt strip starts at -180; nothing may reach here
const HEADWAY_MIN := 15.0  # _update_traffic aims for 18; this is the alarm line
const CLIP_RADIUS := 0.7   # bike.gd crashes at 0.6 — anything further out is a ghost

var _world: Node3D
var _bike: Node3D
var _fails := 0


func _check(ok: bool, label: String, detail: String) -> void:
	print("%s  %-42s %s" % ["PASS" if ok else "FAIL", label, detail])
	if not ok:
		_fails += 1


func _balance() -> void:
	Input.action_release("steer_left")
	Input.action_release("steer_right")
	if _bike.lean > 0.04:
		Input.action_press("steer_right", clampf(_bike.lean * 1.2, 0.0, 0.6))
	elif _bike.lean < -0.04:
		Input.action_press("steer_left", clampf(-_bike.lean * 1.2, 0.0, 0.6))


## Shortest XZ distance from p to a box, the same measure bike.gd clips on.
func _box_dist(p: Vector3, box: AABB) -> float:
	var dx: float = p.x - clampf(p.x, box.position.x, box.end.x)
	var dz: float = p.z - clampf(p.z, box.position.z, box.end.z)
	return sqrt(dx * dx + dz * dz)


func _init() -> void:
	_world = load("res://main.gd").new()
	root.add_child(_world)
	if _world.bike == null:  # _ready deferred in SceneTree harness
		_world._ready()
	_bike = _world.bike
	if _bike.chassis == null:
		_bike._build_visuals()

	var traffic: Array = _world._traffic
	var lanes: Array = _world.TRAFFIC_LANES
	var i0: int = _world._traffic_i0
	print("--- layout: %d cars, %d lanes, obstacles[%d..%d] ---"
		% [traffic.size(), lanes.size(), i0, i0 + traffic.size() - 1])
	for i in traffic.size():
		var c: Dictionary = traffic[i]
		print("  car %2d  lane %d  x=%5.2f  dir=%+.0f  z=%8.2f  v=%4.1f m/s"
			% [i, c["lane"], lanes[c["lane"]]["x"], lanes[c["lane"]]["dir"], c["z"], c["v"]])

	# spawn stagger: no two cars in the paired lanes on one side share a z band,
	# so a side always offers a diagonal line through
	var stagger_min := INF
	for i in traffic.size():
		for j in range(i + 1, traffic.size()):
			if lanes[traffic[i]["lane"]]["pair"] == traffic[j]["lane"]:
				stagger_min = minf(stagger_min, absf(traffic[i]["z"] - traffic[j]["z"]))
	_check(stagger_min >= _world.TRAFFIC_STAGGER, "spawn stagger across paired lanes",
		"min |dz| = %.2f m (limit %.1f)" % [stagger_min, _world.TRAFFIC_STAGGER])

	# ---------- 60 s of traffic, bike parked ----------
	var dt := 1.0 / 60.0
	var z_min := INF
	var z_min_aabb := INF
	var head_min := INF
	var head_lane := -1
	var mesh_err := 0.0
	var in_zone_min := traffic.size()
	var in_zone_max := 0
	var recycles := 0
	var prev_z := []
	for c: Dictionary in traffic:
		prev_z.append(c["z"])

	for _f in SECONDS * 60:
		_world._update_traffic(dt)
		var in_zone := 0
		for i in traffic.size():
			var c: Dictionary = traffic[i]
			var box: AABB = _world._obstacles[i0 + i]
			z_min = minf(z_min, c["z"])
			z_min_aabb = minf(z_min_aabb, box.position.z)
			if c["z"] <= _world.TRAFFIC_Z_HI and c["z"] >= _world.TRAFFIC_Z_LO:
				in_zone += 1
			if absf(c["z"] - prev_z[i]) > 20.0:
				recycles += 1
			prev_z[i] = c["z"]
			# AABB has to track the mesh exactly or collision lies about what you see
			var centre: Vector3 = box.position + box.size * 0.5
			mesh_err = maxf(mesh_err, (centre - c["mesh"].position).length())
			for j in range(i + 1, traffic.size()):
				var o: Dictionary = traffic[j]
				if o["lane"] != c["lane"]:
					continue
				var gap := absf(o["z"] - c["z"])
				if gap < head_min:
					head_min = gap
					head_lane = c["lane"]
		in_zone_min = mini(in_zone_min, in_zone)
		in_zone_max = maxi(in_zone_max, in_zone)

	print("--- %d s of traffic (%d recycles) ---" % [SECONDS, recycles])
	_check(z_min_aabb >= Z_FLOOR, "no car reaches the stunt strip",
		"min car z = %.2f, min AABB z = %.2f (floor %.1f)" % [z_min, z_min_aabb, Z_FLOOR])
	_check(head_min >= HEADWAY_MIN, "per-lane headway holds",
		"min gap = %.2f m in lane %d (limit %.1f)" % [head_min, head_lane, HEADWAY_MIN])
	_check(traffic.size() == _world.TRAFFIC_COUNT and in_zone_min >= _world.TRAFFIC_COUNT - 2,
		"active car count stable",
		"total %d, in zone %d..%d" % [traffic.size(), in_zone_min, in_zone_max])
	_check(mesh_err < 1e-4, "AABB centres track the meshes",
		"max offset = %.9f m" % mesh_err)

	# ---------- scripted weave through the gauntlet ----------
	# x and yaw are pinned to a weave path so the run tests collision, not the
	# balance model; speed is held at 9 m/s so every clip is a real clip.
	_bike.reset_to(_world.start_pos)
	var t := 0.0
	var crashes := 0
	var ghosts := 0
	var worst := 0.0
	var near_min := INF
	for _f in 60 * 60:
		t += dt
		_bike.speed = 9.0
		_bike.position.x = sin(t * 1.5) * 3.2
		_bike.yaw = 0.0
		_balance()
		_world._update_traffic(dt)
		_bike._physics_process(dt)
		if _bike.state == 0:
			var d := INF
			for box: AABB in _world._obstacles:
				d = minf(d, _box_dist(_bike.position, box))
			near_min = minf(near_min, d)
		elif _bike.message.begins_with("CRASH"):
			var d := INF
			for box: AABB in _world._obstacles:
				d = minf(d, _box_dist(_bike.position, box))
			crashes += 1
			worst = maxf(worst, d)
			if d > CLIP_RADIUS:
				ghosts += 1
				print("  GHOST at z=%.1f x=%.2f  nearest box %.2f m" % [_bike.position.z, _bike.position.x, d])
			_bike.reset_to(_bike.position)
		if _bike.position.z < _world.TRAFFIC_Z_LO:
			break
	print("--- weave run: reached z=%.1f, %d car clips, closest miss %.2f m ---"
		% [_bike.position.z, crashes, near_min])
	_check(ghosts == 0, "car clips are real contacts",
		"%d/%d beyond %.1f m (worst %.2f m)" % [ghosts, crashes, CLIP_RADIUS, worst])

	print("=== %s (%d failed) ===" % ["ALL PASS" if _fails == 0 else "FAILURES", _fails])
	quit(_fails)
