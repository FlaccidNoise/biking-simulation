extends SceneTree
## Headless feel check for the speed / steering retune, on flat default ground:
##   godot --headless --path . --script res://tools/test_tune.gd
## Prints numbers rather than asserting — read them against the tuning targets.

const DT := 1.0 / 60.0
const CHIRP_ON := 0.6  # mirrors main.gd: danger crossing that fires the telegraph
const JAB_PRESS := 12  # frames a launch jab holds the trigger
const JAB_GAP := 6     # frames of release between jabs

var _bike: Node3D


func _clear() -> void:
	for a in ["pedal_left", "pedal_right", "brake_front", "brake_rear",
			"steer_left", "steer_right", "jump", "auto_pedal"]:
		Input.action_release(a)


func _fresh() -> void:
	_clear()
	_bike.reset_to(Vector3.ZERO)
	_bike._physics_process(DT)    # one released frame, so a trigger still held from the
	_bike.reset_to(Vector3.ZERO)  # last run cannot read as a fresh press on frame one
	_bike.crank_phase = 0.7  # off the dead spot, as a real crank almost always is


## Skilled rider: pushes whichever pedal is on its down-stroke.
func _alternate() -> void:
	var right := sin(_bike.crank_phase) > 0.0
	Input.action_press("pedal_right" if right else "pedal_left", 1.0)
	Input.action_release("pedal_left" if right else "pedal_right")


## Unskilled rider: fixed-rate alternation, blind to the crank.
func _mash(t: float, hz: float) -> void:
	var right := int(t * hz * 2.0) % 2 == 0
	Input.action_press("pedal_right" if right else "pedal_left", 1.0)
	Input.action_release("pedal_left" if right else "pedal_right")


## Steer-into-the-fall only works while the low-speed balance term has authority
## (agility saturates at 6 m/s). Above that the bike self-centres and the same
## reflex just banks it into a permanent turn, so the rider lets go.
func _balance() -> void:
	Input.action_release("steer_left")
	Input.action_release("steer_right")
	if _bike.speed > 6.0:
		return
	var want: float = _bike.lean * 1.2 + _bike.lean_vel * 0.2
	if want > 0.04:
		Input.action_press("steer_right", clampf(want, 0.0, 0.6))
	elif want < -0.04:
		Input.action_press("steer_left", clampf(-want, 0.0, 0.6))


## Run `secs` of a pedalling style, balancing throughout. Returns speed marks and
## the number of per-stroke kicks the drivetrain paid out along the way.
func _sprint(style: String, secs: float) -> Dictionary:
	_fresh()
	var marks := {}
	var t := 0.0
	var t40 := -1.0
	var strokes := 0
	var pulse := 0.0
	for i in int(secs / DT):
		t += DT
		match style:
			"alt": _alternate()
			"both":
				Input.action_press("pedal_right", 1.0)
				Input.action_press("pedal_left", 1.0)
			"auto": Input.action_press("pedal_right", 1.0)
			_: _mash(t, float(style))
		_balance()
		_bike._physics_process(DT)
		strokes += 1 if _bike.stroke > pulse + 1e-6 else 0
		pulse = _bike.stroke
		if t40 < 0.0 and _bike.speed * 3.6 >= 40.0:
			t40 = t
		for m in [2, 4, 6, 8, 10]:
			if absf(t - m) < DT * 0.5:
				marks[m] = _bike.speed
	marks["top"] = _bike.speed
	marks["t40"] = t40
	marks["state"] = _bike.state
	marks["strokes"] = strokes
	return marks


func _sprint_line(tag: String, m: Dictionary, ref: float) -> void:
	var pct := "" if ref <= 0.0 else "  (%3.0f%% of alternating)" % [m["top"] / ref * 100.0]
	var t40: float = m["t40"]
	print("  %-14s 2s=%5.1f  4s=%5.1f  6s=%5.1f  8s=%5.1f  10s=%5.1f  top=%5.1f km/h  t@40=%s  strokes=%3d  state=%d%s"
		% [tag, m[2] * 3.6, m[4] * 3.6, m[6] * 3.6, m[8] * 3.6, m[10] * 3.6, m["top"] * 3.6,
			("never" if t40 < 0.0 else "%.1fs" % t40), m["strokes"], m["state"], pct])


## Standstill launch: three alternating stamps on the pedals. Each press ramps the
## trigger 0 -> 1 over `ramp` frames then holds it for the rest of JAB_PRESS, so a
## 1-frame ramp is a keyboard jab and a full-length one is a lazy analog squeeze.
## Reports km/h at the end of the third press.
func _jab_launch(ramp: int) -> Dictionary:
	_fresh()
	var strokes := 0
	var pulse := 0.0
	var peak := 0.0
	for j in 3:
		var act := "pedal_right" if j % 2 == 0 else "pedal_left"
		for f in JAB_PRESS:
			Input.action_press(act, minf(float(f + 1) / ramp, 1.0))
			_bike._physics_process(DT)
			if _bike.stroke > pulse + 1e-6:
				strokes += 1
				peak = maxf(peak, _bike.stroke)
			pulse = _bike.stroke
		if j < 2:
			Input.action_release(act)
			for f in JAB_GAP:
				_bike._physics_process(DT)
				pulse = _bike.stroke
	var out := {"kmh": _bike.speed * 3.6, "strokes": strokes, "peak": peak}
	_clear()
	return out


## Slam full steer from centre at `kmh` and hold. Reports the first 0.4 s, then
## what a sustained hold does.
func _steer_slam(kmh: float) -> void:
	_fresh()
	_bike.speed = kmh / 3.6
	Input.action_press("steer_right", 1.0)
	var peak_d := 0.0
	var chirped := false
	var v04 := 0.0
	var state04 := 0
	var frames := 0
	for i in int(3.0 / DT):
		_bike._physics_process(DT)
		frames += 1
		peak_d = maxf(peak_d, _bike.danger)
		chirped = chirped or _bike.danger > CHIRP_ON
		if frames == int(0.4 / DT):
			v04 = _bike.speed
			state04 = _bike.state
		if _bike.state != 0:
			break
	var held := frames * DT
	print("  %4.0f km/h  first 0.4s: v=%5.1f km/h  state=%d  |  peak_danger=%.2f  chirp=%s  survived=%.2fs %s"
		% [kmh, v04 * 3.6, state04, peak_d, chirped, held,
			("(still up at 3s, v=%.1f km/h)" % (_bike.speed * 3.6)) if _bike.state == 0 else "-> " + _bike.message])
	_clear()


func _brake_stop(bf: float, br: float, kmh: float) -> void:
	_fresh()
	_bike.speed = kmh / 3.6
	var z0: float = _bike.position.z
	Input.action_press("brake_front", bf)
	Input.action_press("brake_rear", br)
	var t := 0.0
	for i in int(20.0 / DT):
		t += DT
		_bike._physics_process(DT)
		if _bike.state != 0 or _bike.speed < 0.1:
			break
	print("  front=%.2f rear=%.2f  ->  %6.1f m in %4.1f s  skid=%s  state=%d %s"
		% [bf, br, absf(_bike.position.z - z0), t, _bike.skid, _bike.state, _bike.message])
	_clear()


func _init() -> void:
	_bike = load("res://bike.gd").new()
	root.add_child(_bike)
	if _bike.chassis == null:  # _ready is deferred in a SceneTree harness
		_bike._build_visuals()

	print("=== 1. sprint speed curves (flat, rider balancing) ===")
	var alt := _sprint("alt", 20.0)
	var top: float = alt["top"]
	_sprint_line("alternating", alt, 0.0)
	var both := _sprint("both", 20.0)
	_sprint_line("hold both", both, top)
	_sprint_line("mash 1.5 Hz", _sprint("1.5", 20.0), top)
	_sprint_line("mash 2.5 Hz", _sprint("2.5", 20.0), top)
	_sprint_line("mash 3.0 Hz", _sprint("3.0", 20.0), top)
	var spam := _sprint("6.0", 20.0)
	_sprint_line("mash 6.0 Hz", spam, top)

	print("=== 1b. per-stroke impulses (targets: top 53-56, t@40 5.4-6.2, hold-both <=70%) ===")
	var sharp := _jab_launch(1)
	var lazy := _jab_launch(JAB_PRESS)
	print("  standstill, 3 sharp jabs   -> %5.1f km/h  (target 14-16)  strokes=%d  peak kick=%.2f m/s"
		% [sharp["kmh"], sharp["strokes"], sharp["peak"]])
	print("  standstill, 3 lazy squeezes-> %5.1f km/h  (target  8-10)  strokes=%d  peak kick=%.2f m/s"
		% [lazy["kmh"], lazy["strokes"], lazy["peak"]])
	_fresh()
	var held := 0
	var held_pulse := 0.0
	for i in int(3.0 / DT):
		Input.action_press("pedal_right", 1.0)
		_bike._physics_process(DT)
		held += 1 if _bike.stroke > held_pulse + 1e-6 else 0
		held_pulse = _bike.stroke
	_clear()
	print("  hold one trigger 3s: strokes=%d (must be 1 — a held trigger has one rising edge)" % [held])
	print("  hold both 20s: strokes=%d (must be 0 — both feet buried is the jam, not a stamp)"
		% [both["strokes"]])
	_fresh()
	_bike.speed = 5.0
	_bike.airborne = true
	_bike.position.y = 3.0
	var air_v: float = _bike.speed
	_bike._physics_process(DT)
	Input.action_press("pedal_right", 1.0)
	_bike._physics_process(DT)
	_clear()
	print("  fresh press while airborne: dv=%+.3f m/s (must not be positive — no kick off the ground)"
		% [_bike.speed - air_v])
	print("  alternating top %.1f km/h, t@40 %.1fs;  hold both %.0f%% of it;  6 Hz spam top %.1f km/h"
		% [top * 3.6, alt["t40"], both["top"] / top * 100.0, spam["top"] * 3.6])

	print("=== 2. auto-pedal toggle ===")
	Input.action_press("auto_pedal", 1.0)
	_bike._physics_process(DT)
	Input.action_release("auto_pedal")
	print("  after 1 press: auto_pedal=%s  msg=%s" % [_bike.auto_pedal, _bike.message])
	_sprint_line("auto, 1 trigger", _sprint("auto", 20.0), top)
	_sprint_line("auto, both", _sprint("both", 20.0), top)
	Input.action_press("auto_pedal", 1.0)
	_bike._physics_process(DT)
	Input.action_release("auto_pedal")
	print("  after 2nd press: auto_pedal=%s  msg=%s" % [_bike.auto_pedal, _bike.message])

	print("=== 3. keyboard-style instant full steer (must scrub + chirp, not crash) ===")
	for kmh: float in [25.0, 35.0, 45.0, 55.0]:
		_steer_slam(kmh)

	print("=== 4. steer slew: frames to reach full deflection and back ===")
	_fresh()
	Input.action_press("steer_right", 1.0)
	var rise := 0
	while _bike.steer_cmd < 0.999 and rise < 120:
		_bike._physics_process(DT)
		rise += 1
	Input.action_release("steer_right")
	var fall := 0
	while _bike.steer_cmd > 0.001 and fall < 120:
		_bike._physics_process(DT)
		fall += 1
	print("  centre->full %.3fs   full->centre %.3fs   (targets 0.22 / 0.10)" % [rise * DT, fall * DT])

	print("=== 5. braking from 50 km/h ===")
	for probe: Array in [[0.0, 1.0], [0.5, 0.5], [0.77, 0.0], [1.0, 0.0], [1.0, 1.0]]:
		_brake_stop(probe[0], probe[1], 50.0)

	print("=== 6. wall pushback: roll slowly into a 1 m step ===")
	_fresh()
	_bike.ground = func(p: Vector3) -> Dictionary:
		return {"h": 1.0 if p.z <= -20.0 else 0.0, "normal": Vector3.UP}
	_bike.position = Vector3(0, 0, -19.0)
	_bike.speed = 2.0
	var hit_z := _bike.position.z
	for i in int(3.0 / DT):
		_balance()
		_bike._physics_process(DT)
		if _bike.speed < 0.01:
			hit_z = _bike.position.z
			break
	print("  stopped at z=%.2f (face at -20.00), y=%.2f, state=%d, msg=%s"
		% [hit_z, _bike.position.y, _bike.state, _bike.message])
	# turn away from the face and ride off: a wedged bike would sit pinned at v=0
	_bike.yaw = PI * 0.5
	var stall := 0
	var worst_stall := 0
	var crashes := 0
	for i in int(4.0 / DT):
		_alternate()
		_balance()
		_bike._physics_process(DT)
		crashes += 1 if _bike.state != 0 else 0
		stall = stall + 1 if _bike.speed < 0.05 else 0
		worst_stall = maxi(worst_stall, stall)
	print("  turned away, 4s of pedalling: pos=(%.2f, %.2f, %.2f) v=%.1f km/h  longest stall=%.2fs  crash frames=%d"
		% [_bike.position.x, _bike.position.y, _bike.position.z, _bike.speed * 3.6,
			worst_stall * DT, crashes])
	# and the head-on case: pedal straight back at it, which should slam, not wedge
	_fresh()
	_bike.position = Vector3(0, 0, -19.0)
	stall = 0
	worst_stall = 0
	for i in int(4.0 / DT):
		_alternate()
		_balance()
		_bike._physics_process(DT)
		stall = stall + 1 if _bike.speed < 0.05 and _bike.state == 0 else 0
		worst_stall = maxi(worst_stall, stall)
	print("  head-on into the face, 4s:  longest stall=%.2fs  state=%d  msg=%s"
		% [worst_stall * DT, _bike.state, _bike.message])
	_clear()
	_bike.reset_to(Vector3.ZERO)
	print("  restart from that state: pos=(%.2f, %.2f, %.2f) v=%.1f state=%d"
		% [_bike.position.x, _bike.position.y, _bike.position.z, _bike.speed, _bike.state])
	quit()
