extends SceneTree
## Headless physics sanity check: godot --headless --path . --script res://test_sim.gd

var _bike: Node3D

func _rider_balance() -> void:
	# simulated rider: steer into the fall, gentle like a human. Only below
	# 6 m/s, where the balance term still has authority — above that the bike
	# self-centres and the same reflex banks it into a permanent turn.
	Input.action_release("steer_left")
	Input.action_release("steer_right")
	if _bike.speed > 6.0:
		return
	var want: float = _bike.lean * 1.2 + _bike.lean_vel * 0.2
	if want > 0.04:
		Input.action_press("steer_right", clampf(want, 0.0, 0.6))
	elif want < -0.04:
		Input.action_press("steer_left", clampf(-want, 0.0, 0.6))

## Skilled rider: pushes whichever pedal is on its down-stroke. Fixed-rate
## mashing is covered in test_tune.gd.
func _pedal_mash(_t: float) -> void:
	var right := sin(_bike.crank_phase) > 0.0
	Input.action_press("pedal_right" if right else "pedal_left", 1.0)
	Input.action_release("pedal_left" if right else "pedal_right")

func _coast() -> void:
	Input.action_release("pedal_right")
	Input.action_release("pedal_left")

func _init() -> void:
	_bike = load("res://bike.gd").new()
	root.add_child(_bike)
	if _bike.chassis == null:  # _ready deferred in SceneTree harness
		_bike._build_visuals()
	var dt := 1.0 / 60.0
	var t := 0.0

	print("--- sprint: crank-synced alternation + rider balance ---")
	for i in 60 * 20:
		t += dt
		_pedal_mash(t)
		_rider_balance()
		_bike._physics_process(dt)
		if i % 300 == 299:
			print("t=%4.1f  v=%5.1f km/h  cadence=%4.0f rpm  lean=%5.2f  state=%d" % [t, _bike.speed * 3.6, _bike.cadence * 60.0 / TAU, _bike.lean, _bike.state])
	_coast()

	print("--- coast 5s ---")
	for i in 60 * 5:
		t += dt
		_rider_balance()
		_bike._physics_process(dt)
	print("t=%4.1f  v=%5.1f km/h" % [t, _bike.speed * 3.6])

	print("--- full rear brake (expect skid, no crash) ---")
	Input.action_press("brake_rear", 1.0)
	for i in 60 * 5:
		t += dt
		_rider_balance()
		_bike._physics_process(dt)
		if i % 60 == 59:
			print("t=%4.1f  v=%5.1f km/h  skid=%s  msg=%s" % [t, _bike.speed * 3.6, _bike.skid, _bike.message])
	Input.action_release("brake_rear")

	print("--- sprint, then full front brake (expect ENDO) ---")
	for i in 60 * 15:
		t += dt
		_pedal_mash(t)
		_rider_balance()
		_bike._physics_process(dt)
	_coast()
	Input.action_release("steer_left")
	Input.action_release("steer_right")
	Input.action_press("brake_front", 1.0)
	print("before brake: state=%d v=%.1f km/h" % [_bike.state, _bike.speed * 3.6])
	_bike._physics_process(dt)
	print("v=%5.1f km/h  state=%d  msg=%s" % [_bike.speed * 3.6, _bike.state, _bike.message])
	Input.action_release("brake_front")

	print("--- standstill, no rider input (expect FOOT DOWN save, no crash) ---")
	Input.action_release("steer_left")
	Input.action_release("steer_right")
	_bike.reset_to(Vector3.ZERO)
	var max_lean := 0.0
	var saw_foot := false
	for i in 60 * 8:
		t += dt
		_bike._physics_process(dt)
		max_lean = maxf(max_lean, absf(_bike.lean))
		saw_foot = saw_foot or _bike.foot_down
	print("state=%d (0=still riding)  max_lean=%.2f  foot_down_seen=%s" % [_bike.state, max_lean, saw_foot])
	quit()
