extends SceneTree
## Headless city check: godot --headless --path . --script res://tools/test_city.gd
## Builds the real world and audits the geometry the ride depends on: the two
## corridors the older suites assume are empty, a rideable path down every
## declared alley and cross street, and the camera's building clip.

const ALLEY_MIN := 3.0     # narrowest clear band an alley run may offer
const CROSS_MIN := 3.0     # ... and a cross street, past the parked-car row
const CROSS_CITY := 10.0   # width the cross streets keep once the city is ignored
const STEP := 1.0          # corridor sampling pitch

var _world: Node3D
var _fails := 0


func _check(ok: bool, label: String, detail: String) -> void:
	print("%s  %-44s %s" % ["PASS" if ok else "FAIL", label, detail])
	if not ok:
		_fails += 1


## Widest clear run across a corridor at one point along it. axis 0 measures the
## band in x at a fixed z, axis 1 measures z at a fixed x.
func _free_band(cx: float, cz: float, axis: int, half: float, boxes: Array) -> float:
	var cut := []
	for b: AABB in boxes:
		if axis == 0:
			if cz < b.position.z or cz > b.end.z:
				continue
			cut.append([b.position.x - cx, b.end.x - cx])
		else:
			if cx < b.position.x or cx > b.end.x:
				continue
			cut.append([b.position.z - cz, b.end.z - cz])
	cut.sort_custom(func(p, q): return p[0] < q[0])
	var best := 0.0
	var edge := -half
	for c: Array in cut:
		if c[1] < -half or c[0] > half:
			continue
		best = maxf(best, minf(c[0], half) - edge)
		edge = maxf(edge, minf(c[1], half))
	return maxf(best, half - edge)


## Narrowest band anywhere along a corridor, with the z (or x) it happens at.
func _scan(at: float, lo: float, hi: float, axis: int, half: float, boxes: Array) -> Array:
	var worst := INF
	var where := 0.0
	var s := lo
	while s <= hi:
		var w: float = _free_band(at, s, 0, half, boxes) if axis == 0 \
			else _free_band(s, at, 1, half, boxes)
		if w < worst:
			worst = w
			where = s
		s += STEP
	return [worst, where]


func _overlaps(b: AABB, hx: float, z_hi: float, z_lo: float) -> bool:
	return b.position.x < hx and b.end.x > -hx and b.position.z < z_hi and b.end.z > z_lo


func _inside(p: Vector3, boxes: Array) -> int:
	for i in boxes.size():
		var b: AABB = boxes[i]
		if p.x > b.position.x and p.x < b.end.x and p.z > b.position.z and p.z < b.end.z \
				and p.y > b.position.y and p.y < b.end.y:
			return i
	return -1


func _count_meshes(n: Node) -> int:
	var c := 1 if n is MeshInstance3D else 0
	for k in n.get_children():
		c += _count_meshes(k)
	return c


func _init() -> void:
	_world = load("res://main.gd").new()
	root.add_child(_world)
	if _world.bike == null:  # _ready deferred in SceneTree harness
		_world._ready()

	var obs: Array = _world._obstacles
	var city_i0: int = _world._city_i0
	var traffic_i0: int = _world._traffic_i0
	var n_traffic: int = _world._traffic.size()
	var buildings: Array = _world._buildings

	var city := []
	for i in range(city_i0, obs.size()):
		city.append(obs[i])
	# traffic moves, so it is never a corridor blocker — everything else is
	var static_boxes := []
	for i in obs.size():
		if i < traffic_i0 or i >= traffic_i0 + n_traffic:
			static_boxes.append(obs[i])

	print("--- layout: %d obstacles (%d street, %d traffic, %d city), %d buildings, %d meshes ---"
		% [obs.size(), traffic_i0, n_traffic, city.size(), buildings.size(),
			_count_meshes(_world)])
	_check(city_i0 == traffic_i0 + n_traffic, "city appended above the traffic block",
		"city_i0 = %d, traffic %d..%d" % [city_i0, traffic_i0, traffic_i0 + n_traffic - 1])

	# ---------- the two protected corridors ----------
	var hit := 0
	var worst_x := INF
	for b: AABB in city:
		if _overlaps(b, _world.KEEP_X, _world.KEEP_Z_HI, _world.KEEP_Z_LO):
			hit += 1
			worst_x = minf(worst_x, minf(absf(b.position.x), absf(b.end.x)))
	_check(hit == 0, "main street corridor clear of the city",
		"%d of %d city boxes inside |x|<%.0f, z %.0f..%.0f"
			% [hit, city.size(), _world.KEEP_X, _world.KEEP_Z_HI, _world.KEEP_Z_LO])

	hit = 0
	for b: AABB in city:
		if _overlaps(b, _world.STRIP_X, _world.STRIP_Z_HI, _world.STRIP_Z_LO):
			hit += 1
	_check(hit == 0, "stunt strip clear of the city",
		"%d of %d city boxes inside |x|<%.0f, z %.0f..%.0f"
			% [hit, city.size(), _world.STRIP_X, _world.STRIP_Z_HI, _world.STRIP_Z_LO])

	# nearest city box to the centre line, over the whole run the bike rides
	var near := INF
	for b: AABB in city:
		if b.position.z > _world.CITY_Z_HI or b.end.z < _world.STRIP_Z_LO:
			continue
		near = minf(near, minf(absf(b.position.x), absf(b.end.x)))
	print("  nearest city box to x=0 over the ridden run: %.2f m" % near)

	# ---------- alleys ----------
	print("--- alley runs (min clear band, limit %.1f m) ---" % ALLEY_MIN)
	var alley_worst := INF
	for a: Dictionary in _world.ALLEYS:
		var axis: int = 0 if a["axis"] == "z" else 1
		var r := _scan(a["at"], a["lo"], a["hi"], axis, _world.ALLEY_HW, static_boxes)
		alley_worst = minf(alley_worst, r[0])
		print("  %s-run at %7.1f  span %8.1f..%8.1f   min band %5.2f m at %8.1f"
			% [a["axis"], a["at"], a["lo"], a["hi"], r[0], r[1]])
	_check(alley_worst >= ALLEY_MIN, "every alley keeps a rideable lane",
		"min band %.2f m (limit %.1f)" % [alley_worst, ALLEY_MIN])

	# ---------- cross streets ----------
	print("--- cross streets (min clear band, limit %.1f m) ---" % CROSS_MIN)
	var cross_worst := INF
	var cross_city := INF
	for cz: float in _world.CROSSES:
		var r := _scan(cz, -_world.CITY_X, _world.CITY_X, 1, _world.CROSS_HW, static_boxes)
		var rc := _scan(cz, -_world.CITY_X, _world.CITY_X, 1, _world.CROSS_HW, city)
		cross_worst = minf(cross_worst, r[0])
		cross_city = minf(cross_city, rc[0])
		print("  z=%7.1f   min band %5.2f m at x=%7.1f   (city only: %5.2f m)"
			% [cz, r[0], r[1], rc[0]])
	_check(cross_worst >= CROSS_MIN, "every cross street has a way through",
		"min band %.2f m (limit %.1f)" % [cross_worst, CROSS_MIN])
	_check(cross_city >= CROSS_CITY, "the city never narrows a cross street",
		"min band %.2f m (limit %.1f)" % [cross_city, CROSS_CITY])

	# ---------- camera occlusion ----------
	# aim the rig at the middle of a building from the street it fronts: the clip
	# has to land back outside every box, on the same ray, short of the target.
	print("--- camera clip ---")
	var tested := 0
	var stuck := 0
	var off_ray := 0.0
	var overshoot := 0
	for i in mini(buildings.size(), 40):
		var b: AABB = buildings[i]
		var mid: Vector3 = b.position + b.size * 0.5
		var ax := clampf(roundf(mid.x / 48.0), -1.0, 1.0) * 48.0
		var pivot := Vector3(ax, 1.4, mid.z)
		var want := Vector3(mid.x, 2.0, mid.z)
		if _inside(want, buildings) < 0:
			continue
		tested += 1
		var got: Vector3 = _world.camera_clip(pivot, want)
		if _inside(got, buildings) >= 0:
			stuck += 1
			print("  STUCK building %d: pivot %v -> %v still inside" % [i, pivot, got])
		if (got - pivot).length() > (want - pivot).length() + 0.001:
			overshoot += 1
		off_ray = maxf(off_ray, (got - pivot).cross(want - pivot).length())
	_check(tested >= 10 and stuck == 0, "clip pulls the camera out of buildings",
		"%d cases, %d still inside" % [tested, stuck])
	_check(overshoot == 0 and off_ray < 1e-3, "clip stays on the rig's ray, never past it",
		"%d overshoots, max off-ray %.6f m" % [overshoot, off_ray])

	# a clear line down the middle of the avenue must come back untouched
	var open_pivot := Vector3(0, 1.4, -50.0)
	var open_want := Vector3(0, 3.6, -43.0)
	var open_got: Vector3 = _world.camera_clip(open_pivot, open_want)
	_check(open_got.distance_to(open_want) < 1e-6, "clear line of sight is left alone",
		"%v -> %v" % [open_want, open_got])

	# and a pivot with a building squarely behind it clips short of the wall
	var b0: AABB = buildings[0]
	var mid0: Vector3 = b0.position + b0.size * 0.5
	var ax0 := clampf(roundf(mid0.x / 48.0), -1.0, 1.0) * 48.0
	var far := Vector3(mid0.x + (mid0.x - ax0), 2.0, mid0.z)
	var far_got: Vector3 = _world.camera_clip(Vector3(ax0, 1.4, mid0.z), far)
	_check(_inside(far_got, buildings) < 0, "a shot straight through a block is stopped",
		"%v -> %v (target %v)" % [Vector3(ax0, 1.4, mid0.z), far_got, far])

	print("=== %s (%d failed) ===" % ["ALL PASS" if _fails == 0 else "FAILURES", _fails])
	quit(_fails)
