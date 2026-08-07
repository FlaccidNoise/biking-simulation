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
const MAX_CRANK_TORQUE := 80.0    # N.m per foot, mid-stroke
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
var foot_down := false             # a foot is planted (very low speed balance save)
var message := ""
var message_t := 0.0
var obstacles: Array[AABB] = []

var _prev_rt := 0.0
var _prev_lt := 0.0
var _crash_timer := 0.0
var _wobble_t := 0.0

# attachment nodes (visuals hang off these)
var chassis: Node3D
var leg_l: Node3D
var leg_r: Node3D

# rigged model (Bellanger bicycle, CC-BY 3.0): parts are skeleton bones
var _skel: Skeleton3D
var _b_steer := -1
var _b_crank := -1
var _b_wf := -1
var _b_wr := -1
var _wheel_angle := 0.0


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
	var torque_r := rt * maxf(0.3, sin(crank_phase)) * MAX_CRANK_TORQUE * leg_factor  # 0.3 floor: forgiving of mistimed mashes
	var torque_l := lt * maxf(0.3, sin(crank_phase + PI)) * MAX_CRANK_TORQUE * leg_factor
	var crank_torque := torque_r + torque_l
	if (rt > 0.7 and _prev_rt <= 0.7 and torque_r > 5.0) \
			or (lt > 0.7 and _prev_lt <= 0.7 and torque_l > 5.0):
		crank_torque += 30.0 * leg_factor  # launch kick on a fresh hard pull
		lean_vel += (1.0 if torque_r > torque_l else -1.0) * 0.2 * leg_factor  # sprint rock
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
	var fishtail := randf_range(-1.0, 1.0) * agility * 0.25 if skid else 0.0  # visual yaw noise, not grip-checked

	# friction circle: cornering + braking share grip
	var lat_a := yaw_rate * speed
	var grip := MU * GRAV * (0.55 if skid else 1.0)
	var total_a := sqrt(lat_a * lat_a + accel * accel)
	if total_a > grip * 1.18 and speed > 3.0:
		_crash("SLIDEOUT — asked for more grip than the tires have")
		return
	elif total_a > grip:
		speed *= 1.0 - clampf((total_a - grip) / grip, 0.0, 0.4) * 2.0 * dt
	yaw -= (yaw_rate + fishtail) * dt

	var lean_eq := atan(lat_a / GRAV)
	var spring := lerpf(5.0, 16.0, agility)   # self-stability grows with speed
	var damp := lerpf(2.5, 7.0, agility)
	var topple := (1.0 - agility) * 12.0 * (0.35 + 0.65 * clampf(speed / 1.5, 0.0, 1.0))  # softer at launch
	_wobble_t += dt
	var wobble := sin(_wobble_t * 7.3) * sin(_wobble_t * 3.1) * (1.0 - agility) * 3.5 * clampf(speed * 2.0, 0.3, 1.0)
	var rock := (torque_r - torque_l) / MAX_CRANK_TORQUE * 0.5
	var balance := (1.0 - agility) * 12.0 * steer_in  # steer into the fall
	var lean_acc := spring * (lean_eq - lean) - damp * lean_vel \
		+ topple * sin(lean) + wobble + rock - balance
	# feet-down save: below ~4 km/h a planted foot catches big leans
	foot_down = false
	var feet := 1.0 - clampf(speed / 1.2, 0.0, 1.0)
	if feet > 0.0 and absf(lean) > 0.25:
		foot_down = true
		lean_acc += -(lean - 0.25 * signf(lean)) * 60.0 * feet - lean_vel * 10.0 * feet
	lean_vel += lean_acc * dt
	lean += lean_vel * dt

	if absf(lean) > 1.1:
		_crash("WENT DOWN — buried it past the point of no return")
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


func _build_visuals() -> void:
	chassis = Node3D.new()
	add_child(chassis)

	# rigged bike model: front is +Z in model space, physics forward is -Z -> flip
	var inst: Node3D = load("res://assets/clint-bellanger-bicycle-rigged.glb").instantiate()
	inst.rotation.y = PI
	inst.scale = Vector3.ONE * 1.42  # model wheel r=0.246 -> 0.35
	chassis.add_child(inst)
	_skel = inst.find_child("Skeleton3D", true, false)
	_b_steer = _skel.find_bone("Steering")
	_b_crank = _skel.find_bone("CrankArm")
	_b_wf = _skel.find_bone("WheelFront")
	_b_wr = _skel.find_bone("WheelBack")

	# rider (primitives, tuned by eye for the scaled model)
	var hoodie := Color(0.2, 0.35, 0.7)
	var pants := Color(0.16, 0.16, 0.2)
	_strut(chassis, Vector3(0, 1.06, 0.28), Vector3(0, 1.48, -0.06), 0.16, hoodie)  # torso
	var head := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.11
	sm.height = 0.22
	head.mesh = sm
	head.position = Vector3(0, 1.62, -0.14)
	head.material_override = _mat(Color(0.85, 0.68, 0.58))
	chassis.add_child(head)
	_strut(chassis, Vector3(0.15, 1.45, -0.02), Vector3(0.26, 1.12, -0.50), 0.045, hoodie)   # arm R
	_strut(chassis, Vector3(-0.15, 1.45, -0.02), Vector3(-0.26, 1.12, -0.50), 0.045, hoodie) # arm L
	leg_r = Node3D.new()
	leg_r.position = Vector3(0.10, 1.06, 0.28)
	chassis.add_child(leg_r)
	_box(leg_r, Vector3(0.08, 0.5, 0.09), Vector3(0, -0.25, 0), pants)
	leg_l = Node3D.new()
	leg_l.position = Vector3(-0.10, 1.06, 0.28)
	chassis.add_child(leg_l)
	_box(leg_l, Vector3(0.08, 0.5, 0.09), Vector3(0, -0.25, 0), pants)
	_update_visuals(0.0)


func _update_visuals(dt: float) -> void:
	chassis.rotation.z = -lean
	_wheel_angle += speed / WHEEL_R * dt
	# bones: right-multiplying rest by a local-axis quat rotates about the bone's own axis
	_skel.set_bone_pose_rotation(_b_steer, Quaternion(Vector3(0, 1, 0), steer))
	_skel.set_bone_pose_rotation(_b_wf, Quaternion(Vector3(1, 0, 0), _wheel_angle))
	_skel.set_bone_pose_rotation(_b_wr, Quaternion(Vector3(1, 0, 0), _wheel_angle))
	_skel.set_bone_pose_rotation(_b_crank, Quaternion(Vector3(1, 0, 0), -crank_phase))
	leg_r.rotation.x = -0.55 - sin(crank_phase) * 0.4
	leg_l.rotation.x = -0.55 - sin(crank_phase + PI) * 0.4
