extends SceneTree
## Headless terrain/jump check: godot --headless --path . --script res://tools/test_air.gd
## Drives the bike down the street with the real ground_height from main.gd.

var _bike: Node3D
var _world: Node3D

func _balance() -> void:
	Input.action_release("steer_left")
	Input.action_release("steer_right")
	if _bike.lean > 0.04:
		Input.action_press("steer_right", clampf(_bike.lean * 1.2, 0.0, 0.6))
	elif _bike.lean < -0.04:
		Input.action_press("steer_left", clampf(-_bike.lean * 1.2, 0.0, 0.6))

func _mash(t: float) -> void:
	var right := int(t * 3.0) % 2 == 0
	Input.action_press("pedal_right" if right else "pedal_left", 1.0)
	Input.action_release("pedal_left" if right else "pedal_right")

## Ride from z_from until the bike passes z_to (or times out). Returns a trace.
## x/yaw are pinned to the centre line so the run isolates the vertical model.
func _ride(z_to: float, limit: int) -> Dictionary:
	var dt := 1.0 / 60.0
	var peak_y := 0.0
	var air_frames := 0
	var v_min := 999.0
	var v_max := 0.0
	var t := 0.0
	for i in limit:
		t += dt
		_mash(t)
		_balance()
		_bike._physics_process(dt)
		_bike.position.x = 0.0
		_bike.yaw = 0.0
		peak_y = maxf(peak_y, _bike.position.y)
		air_frames += 1 if _bike.airborne else 0
		v_min = minf(v_min, _bike.speed)
		v_max = maxf(v_max, _bike.speed)
		if _bike.state != 0 or _bike.position.z <= z_to:
			break
	return {"z": _bike.position.z, "y": peak_y, "air": air_frames, "v": _bike.speed,
		"vmin": v_min, "vmax": v_max, "state": _bike.state, "msg": _bike.message}

func _line(tag: String, r: Dictionary) -> void:
	print("%-22s z=%7.1f  peak_y=%4.2f  air=%3d fr  v=%5.1f km/h (min %4.1f / max %4.1f)  state=%d  %s"
		% [tag, r["z"], r["y"], r["air"], r["v"] * 3.6, r["vmin"] * 3.6, r["vmax"] * 3.6, r["state"], r["msg"]])

func _init() -> void:
	_world = load("res://main.gd").new()
	root.add_child(_world)
	if _world.bike == null:  # _ready deferred in SceneTree harness
		_world._ready()
	_bike = _world.bike
	if _bike.chassis == null:
		_bike._build_visuals()

	print("--- ground_height samples ---")
	for z: float in [-100.0, -183.0, -186.0, -204.75, -206.4, -217.5, -232.0, -234.4, -237.0, -243.0, -245.9]:
		var g: Dictionary = _world.ground_height(Vector3(0, 0, z))
		print("  z=%7.1f  h=%5.2f  n=(%.2f, %.2f, %.2f)" % [z, g["h"], g["normal"].x, g["normal"].y, g["normal"].z])

	print("--- roll to the rollers (z -180) ---")
	_line("approach", _ride(-180.0, 60 * 120))
	print("--- rollers (z -180 .. -198) ---")
	_line("rollers", _ride(-198.0, 60 * 30))
	print("--- ramp A + ramp B (z -198 .. -226) ---")
	_line("small ramps", _ride(-226.0, 60 * 30))
	print("--- kicker + gap (z -226 .. -248) ---")
	_line("gap jump", _ride(-248.0, 60 * 30))

	print("--- preload jump on flat: tap vs full hold vs hold + front brake ---")
	var dt := 1.0 / 60.0
	for probe: Array in [[0.05, 0.0], [0.5, 0.0], [0.5, 0.5]]:
		_bike.reset_to(Vector3(0, 0, 0))
		for i in 60 * 6:  # get rolling
			_mash(i * dt)
			_balance()
			_bike._physics_process(dt)
			_bike.position.x = 0.0
		Input.action_release("pedal_left")
		Input.action_release("pedal_right")
		var entry: float = _bike.speed
		Input.action_press("jump", 1.0)
		Input.action_press("brake_front", probe[1])
		for i in int(probe[0] * 60.0):
			_balance()
			_bike._physics_process(dt)
			_bike.position.x = 0.0
		Input.action_release("jump")
		Input.action_release("brake_front")
		var peak := 0.0
		var air := 0
		for i in 60 * 3:
			_balance()
			_bike._physics_process(dt)
			_bike.position.x = 0.0
			peak = maxf(peak, _bike.position.y)
			air += 1 if _bike.airborne else 0
		print("  hold=%.2fs bf=%.1f  entry=%4.1f km/h  peak_y=%4.2f m  air=%3d fr  exit=%4.1f km/h  state=%d %s"
			% [probe[0], probe[1], entry * 3.6, peak, air, _bike.speed * 3.6, _bike.state, _bike.message])

	print("--- flat drop from 6 m onto flat (expect CASED IT) ---")
	_bike.reset_to(Vector3(0, 0, 0))
	_bike.speed = 11.0
	_bike.airborne = true
	_bike.position.y = 6.0
	for i in 60 * 3:
		_bike._physics_process(dt)
		if _bike.state != 0:
			break
	print("  state=%d  msg=%s" % [_bike.state, _bike.message])
	quit()
