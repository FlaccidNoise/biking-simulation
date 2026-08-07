extends Node3D
## Core bike physics: trigger-pedal drivetrain, dual brakes with weight
## transfer, steer-to-balance lean model. Visuals are attached to chassis /
## fork / spinners / crank nodes so an asset swap only touches _build_visuals.

signal crashed(kind: String)

const GRAV := 9.81
const MASS := 90.0
const WHEEL_R := 0.35
const WHEELBASE := 1.05
const COM_HEIGHT := 1.05
const CG_FRONT_DIST := 0.58       # horizontal dist, front contact patch -> under-CoM
const GEAR_RATIO := 2.6
const CRANK_INERTIA := 0.12
const MAX_CRANK_TORQUE := 45.0    # N.m per foot, mid-stroke
const MAX_CADENCE := 13.0         # rad/s the legs can push (~125 rpm)
const CDA := 0.45
const RHO := 1.225
const CRR := 0.006
const BRAKE_FRONT := 7.0          # m/s^2 demand at full pull
const BRAKE_REAR := 4.0
const MU := 0.9                   # tire grip

enum { RIDING, CRASHED }

var speed := 0.0
var yaw := 0.0
var lean := 0.0                   # + = leaning right
var lean_vel := 0.0
var steer := 0.0                  # + = steering right
var crank_phase := 0.0            # 0 = right pedal at top
var crank_speed := 0.0
var cadence := 0.0                # smoothed, for HUD
var state := RIDING
var skid := false
var message := ""
var message_t := 0.0
var obstacles: Array[AABB] = []

var _prev_rt := 0.0
var _prev_lt := 0.0
var _crash_timer := 0.0
var _wobble_t := 0.0

# attachment nodes (visuals hang off these)
var chassis: Node3D
var fork: Node3D
var front_spinner: Node3D
var rear_spinner: Node3D
var crank: Node3D
var leg_l: Node3D
var leg_r: Node3D


func _ready() -> void:
	if chassis == null:
		_build_visuals()
	_build_visuals()


func forward_dir() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


func reset_to(pos: Vector3) -> void:
	position = pos
	yaw = 0.0
	speed = 0.0
	lean = 0.0
	lean_vel = 0.0
	steer = 0.0
	crank_speed = 0.0
	cadence = 0.0
	state = RIDING
	rotation.y = yaw
	chassis.rotation.z = 0.0
	_flash("Back on the bike")


func _physics_process(dt: float) -> void:
	if message_t > 0.0:
		message_t -= dt
		if message_t <= 0.0:
			message = ""

	if state == CRASHED:
		_crash_timer -= dt
		lean = move_toward(lean, 1.45 * (signf(lean) if lean != 0.0 else 1.0), 3.0 * dt)
		chassis.rotation.z = -lean
		speed = move_toward(speed, 0.0, 4.0 * dt)
		position += forward_dir() * speed * dt
		if _crash_timer <= 0.0:
			reset_to(position)
		return

	var rt := Input.get_action_strength("pedal_right")
	var lt := Input.get_action_strength("pedal_left")
	var bf := Input.get_action_strength("brake_front")
	var br := Input.get_action_strength("brake_rear")
	var steer_in := Input.get_axis("steer_left", "steer_right")

	# ---------- drivetrain ----------
	var wheel_crank := speed / WHEEL_R / GEAR_RATIO  # crank speed if clutch engaged
	var leg_factor := clampf(1.0 - crank_speed / MAX_CADENCE, 0.0, 1.0)
	var torque_r := rt * maxf(0.15, sin(crank_phase)) * MAX_CRANK_TORQUE * leg_factor  # 0.15 floor: no dead spot at top/bottom
	var torque_l := lt * maxf(0.15, sin(crank_phase + PI)) * MAX_CRANK_TORQUE * leg_factor
	var crank_torque := torque_r + torque_l
	if (rt > 0.7 and _prev_rt <= 0.7 and torque_r > 5.0) \
			or (lt > 0.7 and _prev_lt <= 0.7 and torque_l > 5.0):
		crank_torque += 15.0 * leg_factor  # launch kick on a fresh hard pull
		lean_vel += (1.0 if torque_r > torque_l else -1.0) * 0.35 * leg_factor  # sprint rock
	_prev_rt = rt
	_prev_lt = lt
	var drive_force := 0.0
	if crank_torque > 0.0 and crank_speed >= wheel_crank - 0.01:
		crank_speed = wheel_crank  # clutch locked to wheel
		drive_force = crank_torque * GEAR_RATIO / WHEEL_R
	else:  # freewheeling: legs spin the cranks up freely
		crank_speed += crank_torque / CRANK_INERTIA * dt
		crank_speed = clampf(crank_speed, 0.0, MAX_CADENCE * 1.1)
		if crank_torque <= 0.0:
			crank_speed = move_toward(crank_speed, 0.0, 3.0 * dt)
	cadence = lerpf(cadence, crank_speed, 1.0 - exp(-8.0 * dt))
	crank_phase = fmod(crank_phase + crank_speed * dt, TAU)

	# ---------- brakes (weight transfer, lockup, endo) ----------
	skid = false
	var brake_decel := 0.0
	if speed > 0.05:
		var rear_demand := br * BRAKE_REAR
		var front_demand := bf * BRAKE_FRONT
		var total_demand := front_demand + rear_demand
		# quasi-static weight transfer: braking unloads the rear wheel
		var rear_frac := clampf((WHEELBASE - CG_FRONT_DIST) / WHEELBASE \
			- total_demand * COM_HEIGHT / (GRAV * WHEELBASE), 0.0, 1.0)
		if total_demand > GRAV * CG_FRONT_DIST / COM_HEIGHT and speed > 2.0:
			_crash("ENDO — over the bars!")
			return
		var rear_avail := MU * rear_frac * GRAV
		if rear_demand > rear_avail and rear_demand > 0.1:
			skid = true  # rear locks: less decel, less lateral grip
			rear_demand = rear_avail * 0.7
		var front_avail := MU * (1.0 - rear_frac) * GRAV
		var lat_now := absf(speed * tan(steer) / WHEELBASE * speed)
		if front_demand + lat_now * 0.6 > front_avail * 1.15 and speed > 3.0:
			_crash("WASHOUT — front tire let go")
			return
		brake_decel = front_demand + rear_demand

	# ---------- longitudinal ----------
	var drag := 0.5 * RHO * CDA * speed * absf(speed)
	var roll := CRR * MASS * GRAV * signf(speed)
	var accel := (drive_force - drag - roll) / MASS - brake_decel
	speed = maxf(speed + accel * dt, 0.0)

	# ---------- steering / lean ----------
	var agility := clampf(speed / 6.0, 0.0, 1.0)
	var max_steer := lerpf(0.6, 0.09, clampf(speed / 11.0, 0.0, 1.0))
	steer = move_toward(steer, steer_in * max_steer, (5.0 + 6.0 * agility) * dt)
	var yaw_rate := speed * tan(steer) / WHEELBASE
	if skid:
		yaw_rate += randf_range(-1.0, 1.0) * agility * 0.8  # fishtail

	# friction circle: cornering + braking share grip
	var lat_a := yaw_rate * speed
	var grip := MU * GRAV * (0.55 if skid else 1.0)
	var total_a := sqrt(lat_a * lat_a + accel * accel)
	if total_a > grip * 1.18 and speed > 3.0:
		_crash("SLIDEOUT — asked for more grip than the tires have")
		return
	elif total_a > grip:
		speed *= 1.0 - clampf((total_a - grip) / grip, 0.0, 0.4) * 2.0 * dt
	yaw -= yaw_rate * dt

	var lean_eq := atan(lat_a / GRAV)
	var spring := lerpf(2.5, 16.0, agility)
	var damp := lerpf(1.2, 7.0, agility)
	var topple := (1.0 - agility) * 16.0 * (0.35 + 0.65 * clampf(speed / 1.5, 0.0, 1.0))  # softer at launch (foot push-off)
	_wobble_t += dt
	var wobble := sin(_wobble_t * 7.3) * sin(_wobble_t * 3.1) * (1.0 - agility) * 6.0 * clampf(speed * 2.0, 0.3, 1.0)  # small even at standstill: track-stands need correction
	var rock := (torque_r - torque_l) / MAX_CRANK_TORQUE * 0.8
	var balance := (1.0 - agility) * 9.0 * steer_in  # steer into the fall
	var lean_acc := spring * (lean_eq - lean) - damp * lean_vel \
		+ topple * sin(lean) + wobble + rock - balance
	lean_vel += lean_acc * dt
	lean += lean_vel * dt

	if absf(lean) > 1.1:
		_crash("SLIDEOUT — buried the edge of the tire")
		return
	if absf(lean) > 0.9 and speed <= 3.0:
		_crash("TOPPLED — keep your balance at low speed")
		return

	# ---------- move ----------
	rotation.y = yaw
	position += forward_dir() * speed * dt
	for box in obstacles:
		var cx := clampf(position.x, box.position.x, box.end.x)
		var cz := clampf(position.z, box.position.z, box.end.z)
		var dx := position.x - cx
		var dz := position.z - cz
		var d2 := dx * dx + dz * dz
		if d2 < 0.36:
			if speed > 3.0:
				_crash("CRASH — clipped a car")
				return
			var d := sqrt(maxf(d2, 0.0001))
			position.x = cx + dx / d * 0.6
			position.z = cz + dz / d * 0.6
			speed = 0.0

	_update_visuals(dt)


func _crash(kind: String) -> void:
	state = CRASHED
	_crash_timer = 1.8
	skid = false
	_flash(kind)
	crashed.emit(kind)


func _flash(msg: String) -> void:
	message = msg
	message_t = 2.2


# ============================ visuals ============================

var _mats := {}

func _mat(color: Color) -> StandardMaterial3D:
	if not _mats.has(color):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.7
		_mats[color] = m
	return _mats[color]


func _box(parent: Node3D, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = _mat(color)
	parent.add_child(mi)
	return mi


func _strut(parent: Node3D, from: Vector3, to: Vector3, thick: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = thick
	cm.bottom_radius = thick
	cm.height = from.distance_to(to)
	mi.mesh = cm
	mi.position = (from + to) * 0.5
	mi.basis = Basis(Quaternion(Vector3.UP, (to - from).normalized()))
	mi.material_override = _mat(color)
	parent.add_child(mi)
	return mi


func _wheel(parent: Node3D) -> Node3D:
	var spinner := Node3D.new()
	parent.add_child(spinner)
	var tire := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.outer_radius = WHEEL_R
	tm.inner_radius = WHEEL_R - 0.05
	tire.mesh = tm
	tire.rotation.y = PI * 0.5
	tire.material_override = _mat(Color(0.09, 0.09, 0.1))
	spinner.add_child(tire)
	var hub := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.02
	hm.bottom_radius = 0.02
	hm.height = 0.07
	hub.mesh = hm
	hub.rotation.z = PI * 0.5
	hub.material_override = _mat(Color(0.6, 0.6, 0.62))
	spinner.add_child(hub)
	for i in 4:
		var spoke := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.005, WHEEL_R * 1.85, 0.005)
		spoke.mesh = sm
		spoke.rotation.x = i * PI * 0.25
		spoke.material_override = _mat(Color(0.55, 0.55, 0.58))
		spinner.add_child(spoke)
	return spinner


func _build_visuals() -> void:
	var frame_col := Color(0.7, 0.15, 0.12)
	var dark := Color(0.15, 0.15, 0.17)
	chassis = Node3D.new()
	add_child(chassis)

	var rear_axle := Vector3(0, WHEEL_R, 0.55)
	var front_axle := Vector3(0, WHEEL_R, -0.50)
	var bb := Vector3(0, 0.30, 0.12)          # bottom bracket
	var seat_top := Vector3(0, 0.95, 0.35)
	var head_top := Vector3(0, 0.98, -0.44)

	rear_spinner = _wheel(chassis)
	rear_spinner.position = rear_axle
	_strut(chassis, bb, seat_top, 0.025, frame_col)                 # seat tube
	_strut(chassis, bb, head_top + Vector3(0, -0.12, 0), 0.03, frame_col)  # down tube
	_strut(chassis, seat_top, head_top, 0.025, frame_col)           # top tube
	_strut(chassis, bb + Vector3(0.04, 0, 0), rear_axle + Vector3(0.04, 0, 0), 0.015, frame_col)
	_strut(chassis, bb + Vector3(-0.04, 0, 0), rear_axle + Vector3(-0.04, 0, 0), 0.015, frame_col)
	_box(chassis, Vector3(0.22, 0.05, 0.24), seat_top + Vector3(0, 0.04, 0.02), dark)  # saddle

	fork = Node3D.new()
	fork.position = head_top
	chassis.add_child(fork)
	_strut(fork, Vector3.ZERO, front_axle - head_top + Vector3(0, 0, -0.02), 0.02, dark)
	front_spinner = _wheel(fork)
	front_spinner.position = front_axle - head_top
	# handlebar
	var bar := MeshInstance3D.new()
	var barm := CylinderMesh.new()
	barm.top_radius = 0.015
	barm.bottom_radius = 0.015
	barm.height = 0.56
	bar.mesh = barm
	bar.rotation.z = PI * 0.5
	bar.position = Vector3(0, 0.05, -0.02)
	bar.material_override = _mat(dark)
	fork.add_child(bar)

	# crank + pedals
	crank = Node3D.new()
	crank.position = bb
	chassis.add_child(crank)
	_box(crank, Vector3(0.03, 0.17, 0.03), Vector3(0.09, 0.085, 0), dark)
	_box(crank, Vector3(0.03, 0.17, 0.03), Vector3(-0.09, -0.085, 0), dark)
	_box(crank, Vector3(0.1, 0.02, 0.14), Vector3(0.09, 0.18, 0), dark)   # pedal R
	_box(crank, Vector3(0.1, 0.02, 0.14), Vector3(-0.09, -0.18, 0), dark) # pedal L

	# rider
	var hoodie := Color(0.2, 0.35, 0.7)
	var pants := Color(0.16, 0.16, 0.2)
	_strut(chassis, Vector3(0, 1.02, 0.30), Vector3(0, 1.45, -0.02), 0.15, hoodie)  # torso
	var head := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.11
	sm.height = 0.22
	head.mesh = sm
	head.position = Vector3(0, 1.58, -0.10)
	head.material_override = _mat(Color(0.85, 0.68, 0.58))
	chassis.add_child(head)
	_strut(chassis, Vector3(0.15, 1.42, 0.0), Vector3(0.27, 1.03, -0.46), 0.045, hoodie)   # arm R
	_strut(chassis, Vector3(-0.15, 1.42, 0.0), Vector3(-0.27, 1.03, -0.46), 0.045, hoodie) # arm L
	leg_r = Node3D.new()
	leg_r.position = Vector3(0.10, 1.02, 0.27)
	chassis.add_child(leg_r)
	_box(leg_r, Vector3(0.08, 0.46, 0.09), Vector3(0, -0.23, 0), pants)
	leg_l = Node3D.new()
	leg_l.position = Vector3(-0.10, 1.02, 0.27)
	chassis.add_child(leg_l)
	_box(leg_l, Vector3(0.08, 0.46, 0.09), Vector3(0, -0.23, 0), pants)
	_update_visuals(0.0)


func _update_visuals(dt: float) -> void:
	chassis.rotation.z = -lean
	fork.rotation.y = steer
	var wspin := speed / WHEEL_R * dt
	front_spinner.rotation.x += wspin
	rear_spinner.rotation.x += wspin
	crank.rotation.x = -crank_phase
	leg_r.rotation.x = -0.55 - sin(crank_phase) * 0.4
	leg_l.rotation.x = -0.55 - sin(crank_phase + PI) * 0.4
