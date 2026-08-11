extends SceneTree
## Feel probe: frame logs around touchdown, preload release, and braking, on
## flat default ground. Prints the one-frame visual deltas the player sees.
##   godot --headless --path . --script res://tools/probe_feel.gd

const DT := 1.0 / 60.0
var _bike: Node3D


func _row(i: int) -> String:
	return ("  f=%3d air=%d y=%6.3f vy=%6.2f v=%5.2f pitch=%6.2f chY=%6.3f crouch=%.2f"
		+ " sf=%5.3f sr=%5.3f wfHold=%+.3f wfRaw=%+.3f rPit=%+6.2f rRol=%+6.2f") % [
		i, int(_bike.airborne), _bike.position.y, _bike.vy, _bike.speed,
		rad_to_deg(_bike.chassis.rotation.x), _bike.chassis.position.y, _bike.crouch,
		_bike._sus_f, _bike._sus_r, _hold(), _raw(),
		rad_to_deg(_bike._rp), rad_to_deg(_bike._rr)]


## Front axle height change vs rest, small-angle. Only the suspension part of the
## pitch is counted — _pitch tips the wheels along with the frame, as it should.
## `_hold` is what the counter-offset delivers, `_raw` is where the axle would have
## gone without it — the amount of frame travel that used to sink into the road.
func _sus_pitch() -> float:
	return -atan((_bike._sus_f - _bike._sus_r) / 1.05)


func _hold() -> float:
	return _bike.chassis.position.y + _bike._wheel_f.position.y \
		- _bike._wf_z * _sus_pitch() - _bike._wf_rest_y


func _raw() -> float:
	return _bike.chassis.position.y - _bike._wf_z * _sus_pitch()


func _init() -> void:
	_bike = load("res://bike.gd").new()
	root.add_child(_bike)
	if _bike.chassis == null:  # _ready deferred in SceneTree harness
		_bike._build_visuals()

	print("--- landing: 1.2 m drop at 10 m/s ---")
	_bike.reset_to(Vector3.ZERO)
	_bike.speed = 10.0
	_bike.airborne = true
	_bike.position.y = 1.2
	var logs: Array[String] = []
	var td := -1
	var max_dpitch := 0.0
	var max_dy := 0.0
	var prev_pitch: float = _bike.chassis.rotation.x
	var prev_y: float = _bike.position.y + _bike.chassis.position.y
	var fold := 0.0
	var recover := -1
	for i in 180:
		var was_air: bool = _bike.airborne
		_bike._physics_process(DT)
		logs.append(_row(i))
		if td >= 0:
			fold = minf(fold, _bike._rp)
			if recover < 0 and fold < -0.02 and absf(_bike._rp) < 0.02:
				recover = i
		var vis_y: float = _bike.position.y + _bike.chassis.position.y
		var pitch: float = _bike.chassis.rotation.x
		if td < 0 and was_air and not _bike.airborne:
			td = i
		if td >= 0 and i <= td + 40:
			max_dpitch = maxf(max_dpitch, absf(pitch - prev_pitch))
			max_dy = maxf(max_dy, absf(vis_y - prev_y))
		prev_pitch = pitch
		prev_y = vis_y
	for i in range(maxi(td - 4, 0), mini(td + 20, logs.size())):
		print(logs[i])
	print("  touchdown f=%d  next 40 f: max 1-frame |dpitch|=%.2f deg  |d visY|=%.3f m"
		% [td, rad_to_deg(max_dpitch), max_dy])
	print("  rider fold peak=%.1f deg  back inside 1 deg after %.2f s"
		% [rad_to_deg(fold), (recover - td) * DT])

	print("--- preload 0.5 s at 8 m/s, then release ---")
	_bike.reset_to(Vector3.ZERO)
	_bike.speed = 8.0
	Input.action_press("jump", 1.0)
	for i in 30:
		_bike._physics_process(DT)
	print(_row(-1))
	Input.action_release("jump")
	for i in 8:
		_bike._physics_process(DT)
		print(_row(i))

	print("--- front brake 0.6 from 12 m/s: pitch response ---")
	_bike.reset_to(Vector3.ZERO)
	_bike.speed = 12.0
	Input.action_press("brake_front", 0.6)
	for i in 60:
		_bike._physics_process(DT)
		if i % 12 == 0:
			print(_row(i))
	Input.action_release("brake_front")

	print("--- auto-pedal launch 0->2 s: pitch response ---")
	_bike.reset_to(Vector3.ZERO)
	_bike.auto_pedal = true
	Input.action_press("pedal_right", 1.0)
	for i in 120:
		_bike._physics_process(DT)
		if i % 24 == 0:
			print(_row(i))
	Input.action_release("pedal_right")

	print("--- standstill 6 s, no input: track-stand dabs ---")
	_bike.reset_to(Vector3.ZERO)
	_bike.auto_pedal = false
	var dabs := 0
	var was_down := false
	var peak_lean := 0.0
	for i in 360:
		_bike._physics_process(DT)
		if _bike.foot_down and not was_down:
			dabs += 1
		was_down = _bike.foot_down
		peak_lean = maxf(peak_lean, absf(_bike.lean))
		if i % 30 == 0:
			print("  f=%3d lean=%+6.3f lean_vel=%+6.3f foot=%d blend=%.2f v=%5.2f rRol=%+6.2f" % [
				i, _bike.lean, _bike.lean_vel, int(_bike.foot_down),
				maxf(_bike._foot_bl, _bike._foot_br), _bike.speed, rad_to_deg(_bike._rr)])
	print("  dabs=%d  max|lean|=%.3f  state=%d" % [dabs, peak_lean, _bike.state])

	print("--- bar flick right at 10 m/s, 0.2 s, then centre: counter-steer dip ---")
	_bike.reset_to(Vector3.ZERO)
	_bike.speed = 10.0
	Input.action_press("steer_right", 1.0)
	var dip := 0.0
	var dip_f := 0
	for i in 60:
		if i == 12:
			Input.action_release("steer_right")
		_bike._physics_process(DT)
		if _bike._rr > dip:
			dip = _bike._rr
			dip_f = i
		if i % 6 == 0:
			print("  f=%3d steer_cmd=%+5.2f lean=%+6.3f rRol=%+6.2f rPit=%+6.2f" % [
				i, _bike.steer_cmd, _bike.lean, rad_to_deg(_bike._rr), rad_to_deg(_bike._rp)])
	print("  dip peak=%.2f deg at f=%d (%.2f s)" % [rad_to_deg(dip), dip_f, dip_f * DT])
	quit()
