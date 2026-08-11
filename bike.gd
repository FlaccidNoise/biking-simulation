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
const GEAR_RATIO := 4.0
const CRANK_INERTIA := 0.35
const MAX_CRANK_TORQUE := 22.0    # drive scale per foot at mid-stroke, full legs. The
                                  # per-stroke kicks below carry the launch the held
                                  # trigger used to, so this pays out less than it did
const MAX_CADENCE := 12.6         # rad/s the legs can push (~120 rpm)
const CADENCE_FADE := 3.0         # torque holds up through mid cadence, folds near the top
const PEDAL_FLOOR := 0.24         # credit for a slightly early or late pull
const MASH_FLOOR := 0.05          # what's left of that floor with both triggers buried
const UPSTROKE_FIGHT := 0.70      # how hard a leg on the up-stroke pushes back
const AUTO_PEDAL_SHAPE := 0.48    # steady stroke the accessibility toggle pays out — held
                                  # against MAX_CRANK_TORQUE so auto-pedal keeps its numbers
const STROKE_EDGE := 0.35         # trigger value a fresh press crosses to land a stroke
const STROKE_SNAP := 0.70         # rise across the history window that reads as a full stab
const STROKE_SOFT := 0.40         # share of the kick the laziest squeeze keeps
const STROKE_KICK := 1.50         # m/s a sharp, well-timed stamp adds from a standstill
const STROKE_IDEAL := 0.80        # crank angle past top dead centre a stroke wants to land on
const STROKE_ARC := 1.20          # rad either side of that still paying in full
const STROKE_TAPER := 1.20        # rad of fade past the arc, down to STROKE_LATE
const STROKE_LATE := 0.30         # share of the kick a badly mistimed stroke keeps
const STROKE_FADE_FULL := 3.0     # m/s below which a stroke pays out in full
const STROKE_FADE_END := 6.5      # m/s past which strokes add nothing — the top end is the drivetrain's
const STROKE_ROCK := 0.30         # lean kick a full-strength stroke throws in
const STROKE_PULSE_FALL := 9.0    # per-second decay of the `stroke` pulse
const CDA := 0.40
const RHO := 1.225
const CRR := 0.006
const BRAKE_FRONT := 7.0          # m/s^2 demand at full pull
const BRAKE_REAR := 4.0
const MU := 1.1                   # tire grip
const BRAKE_KINETIC := 0.7        # grip a locked wheel keeps once it stops rolling
const SLIDE_RISE := 0.25          # s a locked rear takes to work up to a full slide
const SLIDE_FALL := 0.35          # s the tires take to hook back up
const SLIDE_GRIP := 0.68          # lateral grip left at full slide — a sliding rear still
                                  # carries weight, and at 0.55 the lateral budget was so
                                  # thin that counter-steering out of a slide could not be
                                  # done: swinging the bars back crossed the same demand
                                  # that caused the slide. Only bites while _slide > 0.
const DRIFT_GAIN := 0.40          # share of the asked-for turn a broken-away rear adds back
const DRIFT_LEAN := 0.35          # how much of the bank the loose rear amplifies too
const DRIFT_RISE := 0.25          # s for the rear to step out to that angle
const DRIFT_FALL := 0.15          # s to tuck back in once the tires hook up
const DRIFT_CATCH := 2.2          # counter-steer unwinds the drift this many times faster
const DRIFT_WAG_AMP := 0.16       # share of the drift the onset wiggle rides on top of
const DRIFT_WAG_HZ := 4.5         # rad/s of that wiggle
const DRIFT_WAG_FALL := 3.2       # per-second decay, so the wag is gone once the arc settles
const GRIP_CRASH := 1.55          # multiple of grip that ends the slide in a crash
const SCRUB_RATE := 3.0           # how fast speed bleeds once past grip
const HANDLING := 1.0             # scales peak turn authority — upgrade hook
const STEER_LAT_BUDGET := 10.0    # m/s^2 of cornering the bars alone may ask for
const MAX_STEER_LOW := 0.55       # rad of lock available at walking pace
const STEER_RISE := 0.22          # s from centre to full deflection
const STEER_RETURN := 0.10        # s back to centre
const LEAN_CARVE := 0.55          # share of the lean's turn the tires actually carve
const STAND_SPEED := 1.2          # m/s under which the self-centring spring fades out —
                                  # nothing holds a stopped bike upright but the rider
const FOOT_SPEED := 1.5           # m/s under which a foot can still reach the road
const FOOT_PEDAL_FREE := 0.35     # trigger level past which that foot is busy pedalling
const FOOT_FREE_T := 0.50         # s clear of the pedals before a foot can reach the road
const FOOT_LEAN_ON := 0.12        # rad of lean that sends a foot down
const FOOT_LEAN_OFF := 0.06       # rad it has to come back inside before the foot lifts
const FOOT_MIN_T := 0.30          # s a dab stays planted regardless — no flicker
const FOOT_PUSH := 60.0           # how hard the planted leg shoves back toward upright
const FOOT_DAMP := 10.0           # and how much of the roll rate it eats
const FOOT_SCRUB := 0.30          # m/s a dab costs, once, on the frame the foot lands
const FOOT_BLEND := 8.0           # per-second ease of the leg-out pose, both directions
const FOOT_SWING := 0.50          # rad the planted leg swings away from the frame
const FOOT_EXTEND := -0.10        # rad of hip pitch with the leg straightened down
const WALL_BACKOFF := 0.8         # m shoved clear of a face too steep to ride
const AIR_AUTHORITY := 0.3        # fraction of turn rate you keep off the ground
const AIR_DRAG_MULT := 0.5        # tucked in the air
const AIR_FALL_G := 1.7           # snappier arc past the apex
const JUMP_HOLD_MAX := 0.5        # preload cap
const JUMP_POP_MIN := 2.2         # m/s vertical on a tap
const JUMP_POP_MAX := 5.0         # m/s at full preload
const NOSE_DIP_POP := 1.2         # extra m/s for front brake held through the preload
const COYOTE := 0.1
const JUMP_BUFFER := 0.15
const CRASH_TIME := 0.9           # topple-then-respawn duration
const CRASH_SKIP_T := 0.3         # s before a button press can skip the rest
const LAND_CONE := 0.9            # rad of pitch mismatch the tires forgive
const LAND_FREE := 0.6            # mismatch under this costs nothing — the slope projection
                                  # already absorbs the fall, so only sloppy landings scrub
const LAND_ROLL := 0.75           # rad of lean on touchdown
const LAND_VN_MAX := 8.0          # m/s into the surface before it's a case
const LAND_KEEP_MIN := 0.75       # speed kept on the sloppiest legal landing
const MAX_GRADE := 1.5            # steeper than this in one step is a wall, not a slope

# --- suspension (visual only: reads sim state, never writes it) ---
const SUS_TRAVEL_F := 0.085       # m of fork stroke, full droop to bottom-out
const SUS_TRAVEL_R := 0.070       # the rear triangle gives less than the fork does
const SUS_SAG := 0.28             # share of travel the bike sits on doing nothing
const SUS_HZ_F := 3.4             # spring rate, written as the frequency you see
const SUS_HZ_R := 3.8
const SUS_ZETA_C := 0.35          # compression damping — soft, so the stroke shows
const SUS_ZETA_R := 0.55          # rebound damping — one overshoot, then it settles
const SUS_XFER := 0.71            # share of travel spent per g of weight transfer
const SUS_SQUAT := 2.5            # chain pull squats the rear past the transfer alone
const SUS_LAND_SHARE := 0.55      # share of impact vy that becomes stroke velocity
const SUS_LAND_MAX := 2.6         # m/s of stroke — a 1.2 m drop already bottoms it out
const SUS_PRELOAD := 0.80         # share of travel a full crouch squats onto
const SUS_PRELOAD_BF := 0.20      # extra front squat when the front brake is in the preload
const SUS_RIDER_DROP := 0.120     # m the rider folds down on top of the fork's stroke —
                                  # 85 mm of fork can't account for the preload dip alone
const SUS_RIDER_HZ := 1.6         # limbs are slower and softer than the springs
const SUS_RIDER_ZETA := 1.0       # and they do not bounce back — arms and knees just extend
const PITCH_OMEGA := 10.0         # rad/s of the visual pitch spring
const PITCH_ZETA := 0.90          # touchdown re-orientation settles instead of snapping

# --- rider secondary motion (visual only: reads sim state, never writes it) ---
# The rider is not bolted to the frame. He hangs off the bars with 90 kg of his own
# inertia, so every accel the frame takes, he takes a beat later and a beat further.
const RIDER_HIP := Vector3(0.0, 1.00, 0.72)   # saddle, in chassis space: he turns about this
const ARM_SHOULDER := Vector3(0.14, 1.40, 0.36)  # right side; the left mirrors in x
const ARM_HAND := Vector3(0.22, 1.00, 0.14)      # grip — stays on the bars, on the frame
const RIDER_HZ := 2.5             # limbs: slower than the springs, quicker than the crouch
const RIDER_ZETA := 0.90          # one soft overshoot and he is still again
const RIDER_PITCH_A := 0.045      # rad of hip fold per m/s^2 — brakes fold him over the bars
const RIDER_PITCH_MAX := 0.30     # rad the accel term may ask for either way
const RIDER_LAND_FOLD := 2.00     # rad/s of forward fold per m/s of impact speed
const RIDER_LAND_MAX := 14.0      # rad/s cap: a big drop folds him, it does not somersault him
const RIDER_STROKE_KICK := 0.04   # rad of pitch-back a full stroke stamps into the shoulders
const RIDER_ROLL_LEAN := 0.18     # share of the bank he takes back out — the head seeks vertical
const RIDER_ROLL_FLICK := 0.016   # rad of counter-dip per rad/s the bars are moving. The bars
                                  # return 2.2x faster than they turn, so this is a target the
                                  # spring chases, not an impulse — a flick that lands in one
                                  # frame on the way back would throw him off the bike
const RIDER_ROLL_DIP := 0.075     # rad that dip may reach, either way

enum { RIDING, CRASHED }

var speed := 0.0
var yaw := 0.0
var lean := 0.0                   # + = leaning right
var lean_vel := 0.0
var steer := 0.0                  # + = steering right
var steer_cmd := 0.0              # slew-limited rider input behind `steer`
var auto_pedal := false           # accessibility: hold a trigger, skip the timing
var crank_phase := 0.0            # 0 = right pedal at top
var crank_speed := 0.0
var cadence := 0.0                # smoothed, for HUD
var stroke := 0.0                 # kick strength on the frame a pedal is stamped, decays fast
var state := RIDING
var skid := false
var _slide := 0.0                 # 0..1 how far a locked rear has broken away
var _drift := 0.0                 # rad/s of extra yaw the stepped-out rear is adding
var _slide_t := 0.0               # s since this slide started, for the onset wag
var danger := 0.0                  # 0..1 crash-risk telegraph, max of near-threshold signals
var foot_down := false             # a foot is planted (very low speed balance save)
var message := ""
var message_t := 0.0
var obstacles: Array[AABB] = []
var ground := Callable()          # world-supplied: (Vector3) -> {h: float, normal: Vector3}

var vy := 0.0                     # vertical velocity
var airborne := false
var crouch := 0.0                 # 0..1 preload compression, for visuals

var _prev_rt := 0.0
var _prev_lt := 0.0
var _rt_hist := PackedFloat32Array([0.0, 0.0, 0.0])  # 3 frames of trigger, read for press speed
var _lt_hist := PackedFloat32Array([0.0, 0.0, 0.0])
var _hist_i := 0
var _prev_auto := false
var _crash_timer := 0.0
var _wobble_t := 0.0
var _preload_t := 0.0
var _preload_bf := 0.0            # strongest front brake seen during the preload
var _pop := 0.0                   # buffered impulse waiting for touchdown
var _jump_buf := 0.0
var _coyote := 0.0
var _pitch := 0.0
var _pitch_v := 0.0
var _foot_idle := 0.0             # s since a trigger was last held down
var _foot_t := 0.0                # s the current dab has been planted
var _foot_side := 0.0             # -1 left, +1 right, 0 while both feet are up
var _foot_bl := 0.0               # 0..1 leg-out blend, left and right, eased both ways
var _foot_br := 0.0

# suspension state: compression in metres, 0 = full droop. Nothing here feeds the
# sim — it reads speed / accel / crouch / vy and moves the frame against the wheels.
var _sus_f := SUS_TRAVEL_F * SUS_SAG
var _sus_r := SUS_TRAVEL_R * SUS_SAG
var _sus_fv := 0.0
var _sus_rv := 0.0
var _rider := 0.0                 # extra drop the rider's knees and elbows take
var _rider_v := 0.0
var _long_a := 0.0                # last frame's longitudinal accel, for weight transfer
var _land_vy := 0.0               # impact speed parked for the stroke to pick up

# rider state: radians off the frame at the hip. Same deal — reads the sim, writes nothing.
var _rp := 0.0                    # pitch, + = shoulders back
var _rp_v := 0.0
var _rr := 0.0                    # roll, + = head held out of the turn, toward vertical
var _rr_v := 0.0
var _steer_prev := 0.0            # last frame's bars, for the counter-steer dip

# attachment nodes (visuals hang off these)
var chassis: Node3D
var leg_l: Node3D
var leg_r: Node3D
var _rider_p: Node3D              # torso + head + arms, pivoting at the saddle
var _arm_r: MeshInstance3D
var _arm_l: MeshInstance3D
var _arm_len := 0.0               # shoulder-to-grip at rest, so the strut can be re-scaled

# bike model pivots (aeron-old-bike, CC-BY 3.0): plain nodes we rotate
var _steer_pivot: Node3D
var _wheel_f: Node3D
var _wheel_r: Node3D
var _crank_p: Node3D
var _wheel_angle := 0.0
var _wf_rest_y := 0.0             # wheel pivot heights at rest, and how far fore/aft of
var _wr_rest_y := 0.0             # the chassis origin the axles sit, so the suspension
var _wf_z := 0.0                  # can be undone at each axle and the tires stay planted
var _wr_z := 0.0


func _ready() -> void:
	if chassis == null:
		_build_visuals()


func forward_dir() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


func _ground(pos: Vector3) -> Dictionary:
	return ground.call(pos) if ground.is_valid() else {"h": 0.0, "normal": Vector3.UP}


func reset_to(pos: Vector3) -> void:
	position = pos
	position.y = _ground(pos)["h"]
	yaw = 0.0
	speed = 0.0
	lean = 0.0
	lean_vel = 0.0
	steer = 0.0
	steer_cmd = 0.0
	crank_speed = 0.0
	cadence = 0.0
	stroke = 0.0
	vy = 0.0
	airborne = false
	crouch = 0.0
	_preload_t = 0.0
	_preload_bf = 0.0
	_jump_buf = 0.0
	_coyote = 0.0
	_pitch = 0.0
	_pitch_v = 0.0
	_slide = 0.0
	_drift = 0.0
	_slide_t = 0.0
	danger = 0.0
	foot_down = false
	_foot_idle = 0.0
	_foot_t = 0.0
	_foot_side = 0.0
	_foot_bl = 0.0
	_foot_br = 0.0
	state = RIDING
	_sus_f = SUS_TRAVEL_F * SUS_SAG
	_sus_r = SUS_TRAVEL_R * SUS_SAG
	_sus_fv = 0.0
	_sus_rv = 0.0
	_rider = 0.0
	_rider_v = 0.0
	_long_a = 0.0
	_land_vy = 0.0
	_rp = 0.0
	_rp_v = 0.0
	_rr = 0.0
	_rr_v = 0.0
	_steer_prev = 0.0
	rotation.y = yaw
	chassis.rotation.z = 0.0
	chassis.rotation.x = 0.0
	chassis.position.y = 0.0
	_rider_p.rotation = Vector3.ZERO
	_aim_arm(_arm_r, 1.0)
	_aim_arm(_arm_l, -1.0)
	_wheel_f.position.y = _wf_rest_y
	_wheel_r.position.y = _wr_rest_y
	_flash("Back on the bike")


func _physics_process(dt: float) -> void:
	if message_t > 0.0:
		message_t -= dt
		if message_t <= 0.0:
			message = ""

	var auto_held := Input.is_action_pressed("auto_pedal")
	if auto_held and not _prev_auto:
		auto_pedal = not auto_pedal
		_flash("AUTO-PEDAL ON" if auto_pedal else "AUTO-PEDAL OFF")
	_prev_auto = auto_held

	if state == CRASHED:
		_crash_timer -= dt
		lean = move_toward(lean, 1.45 * (signf(lean) if lean != 0.0 else 1.0), 6.0 * dt)
		chassis.rotation.z = -lean
		speed = move_toward(speed, 0.0, 8.0 * dt)
		position += forward_dir() * speed * dt
		var crash_h: float = _ground(position)["h"]
		vy -= GRAV * dt
		position.y = maxf(position.y + vy * dt, crash_h)
		if position.y <= crash_h:
			vy = 0.0
		var skip_ready := CRASH_TIME - _crash_timer > CRASH_SKIP_T
		var skip_input := Input.is_action_pressed("jump") \
			or Input.get_action_strength("pedal_right") > 0.5 \
			or Input.get_action_strength("pedal_left") > 0.5
		if _crash_timer <= 0.0 or (skip_ready and skip_input):
			reset_to(position)
		return

	var rt := Input.get_action_strength("pedal_right")
	var lt := Input.get_action_strength("pedal_left")
	var bf := Input.get_action_strength("brake_front")
	var br := Input.get_action_strength("brake_rear")
	var steer_in := Input.get_axis("steer_left", "steer_right")

	# ---------- ground / jump ----------
	var fwd := forward_dir()
	var gnd := _ground(position)
	var gn: Vector3 = gnd["normal"]
	var grade := -(gn.x * fwd.x + gn.z * fwd.z) / maxf(gn.y, 0.05)  # rise per metre forward
	_coyote = maxf(_coyote - dt, 0.0)
	_jump_buf = maxf(_jump_buf - dt, 0.0)
	if Input.is_action_pressed("jump"):
		if not airborne or _coyote > 0.0:
			_preload_t = minf(_preload_t + dt, JUMP_HOLD_MAX)
			_preload_bf = maxf(_preload_bf, bf)
	elif _preload_t > 0.0:
		var charge := _preload_t / JUMP_HOLD_MAX
		_pop = lerpf(JUMP_POP_MIN, JUMP_POP_MAX, charge) + _preload_bf * charge * NOSE_DIP_POP
		_jump_buf = JUMP_BUFFER
		_preload_t = 0.0
		_preload_bf = 0.0
	crouch = _preload_t / JUMP_HOLD_MAX
	if _jump_buf > 0.0 and (not airborne or _coyote > 0.0):
		vy = maxf(vy, 0.0) + _pop
		airborne = true
		_jump_buf = 0.0
		_coyote = 0.0

	# ---------- drivetrain ----------
	var wheel_crank := speed / WHEEL_R / GEAR_RATIO  # crank speed if clutch engaged
	var leg_factor := 1.0 - pow(clampf(crank_speed / MAX_CADENCE, 0.0, 1.0), CADENCE_FADE)
	var torque_r := 0.0
	var torque_l := 0.0
	if auto_pedal:
		var steady := maxf(rt, lt) * AUTO_PEDAL_SHAPE * 0.5 * MAX_CRANK_TORQUE * leg_factor
		torque_r = steady
		torque_l = steady
	else:
		# burying both triggers puts both legs on the pedals at once: the mistiming
		# credit collapses and each up-stroke leg shoves back against the other
		var fl := lerpf(PEDAL_FLOOR, MASH_FLOOR, minf(rt, lt))
		torque_r = rt * _pedal_shape(sin(crank_phase), fl) * MAX_CRANK_TORQUE * leg_factor
		torque_l = lt * _pedal_shape(sin(crank_phase + PI), fl) * MAX_CRANK_TORQUE * leg_factor
	var crank_torque := maxf(torque_r + torque_l, 0.0)

	# A fresh press is a discrete stamp on the pedal, worth a speed kick on top of
	# the torque the held trigger pays out. Stab it and the kick is full; squeeze it
	# and most of the kick is gone. Mistime it and the crank is not there to take it.
	# Holding a trigger down gives one stroke and nothing after, so speed above
	# STROKE_FADE_END is the drivetrain's alone and the sprint numbers stand.
	stroke = move_toward(stroke, 0.0, STROKE_PULSE_FALL * dt)
	var kick := 0.0
	var kick_side := 0.0
	if not auto_pedal and not airborne:
		# a stamp needs somewhere to go: buried triggers mean both feet are already
		# loading the cranks, the same jam the drivetrain pays out at MASH_FLOOR for
		var pay := clampf((STROKE_FADE_END - speed) / (STROKE_FADE_END - STROKE_FADE_FULL), 0.0, 1.0) \
			* (1.0 - minf(rt, lt))
		# both feet at once is still one stamp, so the kicks compete rather than stack
		if rt >= STROKE_EDGE and _prev_rt < STROKE_EDGE:
			kick = STROKE_KICK * _stroke_sharp(_rt_hist, rt) * _stroke_ready(crank_phase) * pay
			kick_side = kick
		if lt >= STROKE_EDGE and _prev_lt < STROKE_EDGE:
			var kl := STROKE_KICK * _stroke_sharp(_lt_hist, lt) * _stroke_ready(crank_phase + PI) * pay
			if kl > kick:
				kick = kl
				kick_side = -kl
		if kick > 0.0:
			stroke = maxf(stroke, kick)
			lean_vel += kick_side / STROKE_KICK * STROKE_ROCK  # the bike rocks under the stamp
	_rt_hist[_hist_i] = rt
	_lt_hist[_hist_i] = lt
	_hist_i = (_hist_i + 1) % _rt_hist.size()
	_prev_rt = rt
	_prev_lt = lt
	var drive_force := 0.0
	if not airborne and crank_torque > 0.0:
		crank_speed = wheel_crank  # pedalling forward keeps the chain taut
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
	var endo_frac := 0.0
	if speed > 0.05 and not airborne:
		var rear_demand := br * BRAKE_REAR
		var front_demand := bf * BRAKE_FRONT
		var total_demand := front_demand + rear_demand
		var endo_thresh := GRAV * CG_FRONT_DIST / COM_HEIGHT
		endo_frac = clampf((total_demand / endo_thresh - 0.75) / 0.25, 0.0, 1.0)
		if total_demand > endo_thresh and speed > 2.0:
			_crash("ENDO — over the bars!")
			return
		# Weight transfer follows the decel the tires DELIVER, not the demand. A
		# locked rear delivers little, so it stays loaded; driving the transfer off
		# the demand unloaded it as though the demand had landed and the stop never
		# ended. Damped iteration, because the kinetic step makes the plain fixed
		# point oscillate between locked and rolling.
		var decel := total_demand
		for i in 4:
			decel = 0.5 * (decel + _brake_delivered(decel, front_demand, rear_demand))
		brake_decel = _brake_delivered(decel, front_demand, rear_demand)
		var rear_frac := _rear_frac(decel)
		if rear_demand > MU * rear_frac * GRAV and rear_demand > 0.1:
			skid = true  # rear locks: less decel, less lateral grip
		var front_avail := MU * (1.0 - rear_frac) * GRAV
		var lat_now := absf(speed * tan(steer) / WHEELBASE * speed)
		if front_demand + lat_now * 0.6 > front_avail * 1.15 and speed > 3.0:
			_crash("WASHOUT — front tire let go")
			return
	_slide = move_toward(_slide, 1.0 if skid else 0.0, dt / (SLIDE_RISE if skid else SLIDE_FALL))
	_slide_t = _slide_t + dt if _slide > 0.0 else 0.0

	# ---------- longitudinal ----------
	var drag := 0.5 * RHO * CDA * speed * absf(speed) * (AIR_DRAG_MULT if airborne else 1.0)
	var roll := 0.0 if airborne else CRR * MASS * GRAV * signf(speed)
	var accel := (drive_force - drag - roll) / MASS - brake_decel
	_long_a = accel  # read by the suspension for weight transfer, before the grade term:
	                 # a slope tips the whole bike, it does not load one end
	if not airborne:
		accel -= GRAV * grade / sqrt(1.0 + grade * grade)  # climbs bleed speed, descents pay it back
	speed = maxf(speed + accel * dt, 0.0) + kick

	# ---------- steering / lean ----------
	# Slew the raw input first. A keyboard tap is a step function, and a step
	# straight into the friction circle at speed is an instant slideout.
	if steer_in * steer_cmd < 0.0:
		steer_cmd = move_toward(steer_cmd, 0.0, dt / STEER_RETURN)  # unwind before crossing over
	else:
		var slew := STEER_RISE if absf(steer_in) > absf(steer_cmd) else STEER_RETURN
		steer_cmd = move_toward(steer_cmd, steer_in, dt / slew)

	var agility := clampf(speed / 6.0, 0.0, 1.0)
	# the bars may only ask for a fixed lateral budget, so lock shrinks as speed^2
	var max_steer := HANDLING * minf(MAX_STEER_LOW,
		atan(STEER_LAT_BUDGET * WHEELBASE / maxf(speed * speed, 1.0)))
	steer = move_toward(steer, steer_cmd * max_steer, (5.0 + 6.0 * agility) * dt)
	var yaw_steer := speed * tan(steer) / WHEELBASE
	var lean_eq := atan(yaw_steer * speed / GRAV)

	# self-stability grows with speed, and below STAND_SPEED it goes away entirely:
	# a bike rolling at walking pace still steers itself upright, a parked one does not
	var spring := lerpf(5.0, 16.0, agility) * clampf(speed / STAND_SPEED, 0.0, 1.0)
	var damp := lerpf(2.5, 7.0, agility)
	var topple := 0.0 if airborne else (1.0 - agility) * 12.0 * (0.35 + 0.65 * clampf(speed / 1.5, 0.0, 1.0))  # softer at launch
	_wobble_t += dt
	var wobble := 0.0 if airborne else sin(_wobble_t * 7.3) * sin(_wobble_t * 3.1) * (1.0 - agility) * 3.5 * clampf(speed * 2.0, 0.3, 1.0)
	var rock := (torque_r - torque_l) / MAX_CRANK_TORQUE * 0.5
	var balance := (1.0 - agility) * 12.0 * steer_cmd  # steer into the fall
	var lean_acc := spring * (lean_eq - lean) - damp * lean_vel \
		+ topple * sin(lean) + wobble + rock - balance
	# feet-down save: with the spring gone the bike genuinely topples, so the rider
	# dabs a foot on the low side. It stays down for FOOT_MIN_T and until the lean is
	# back inside FOOT_LEAN_OFF — a dab that flickers frame to frame is not a dab.
	# A foot on a pedal cannot reach the road either, so launching out of a standstill
	# commits you to steering out of the lean instead of dabbing your way up to speed.
	_foot_idle = 0.0 if maxf(rt, lt) > FOOT_PEDAL_FREE else _foot_idle + dt
	var can_foot := not airborne and speed < FOOT_SPEED and _foot_idle > FOOT_FREE_T
	if foot_down:
		_foot_t += dt
		if not can_foot or (_foot_t >= FOOT_MIN_T and absf(lean) < FOOT_LEAN_OFF):
			foot_down = false
	elif can_foot and absf(lean) > FOOT_LEAN_ON:
		foot_down = true
		_foot_t = 0.0
		_foot_side = signf(lean)
		speed = maxf(speed - FOOT_SCRUB, 0.0)  # a dab costs momentum
	if foot_down:
		lean_acc += -lean * FOOT_PUSH - lean_vel * FOOT_DAMP
	lean_vel += lean_acc * dt
	lean += lean_vel * dt

	var lean_frac := clampf((absf(lean) / 1.1 - 0.7) / 0.3, 0.0, 1.0) if not airborne else 0.0
	if not airborne and absf(lean) > 1.1:
		_crash("WENT DOWN — buried it past the point of no return")
		return

	# banking carves the turn beyond what the bars allow, but the same lean buys
	# less yaw the faster you go — speed costs handling
	var yaw_rate := yaw_steer + LEAN_CARVE * GRAV * tan(lean) / maxf(speed, 4.0)

	# A rear that has broken away does not invent a direction — it amplifies the turn
	# already being asked for, so a straight-line lock stays straight and a lock mid-corner
	# swings the tail wide. The rear steps out over DRIFT_RISE, tucks back in faster than
	# that on its own, and faster again if the bars are turned against it. The onset wag is
	# a decaying sine off the slide clock, not noise: same slide, same wag, every time.
	var drift_want := _slide * DRIFT_GAIN \
		* (yaw_steer + DRIFT_LEAN * GRAV * tan(lean) / maxf(speed, 4.0))
	var tau := DRIFT_RISE
	if steer * _drift < 0.0:
		tau = DRIFT_RISE / DRIFT_CATCH
	elif absf(drift_want) < absf(_drift):
		tau = DRIFT_FALL
	_drift = lerpf(_drift, drift_want, clampf(dt / tau, 0.0, 1.0))
	var drift := _drift + sin(_slide_t * DRIFT_WAG_HZ) * exp(-_slide_t * DRIFT_WAG_FALL) \
		* DRIFT_WAG_AMP * absf(drift_want)

	var grip_frac := 0.0
	if airborne:
		yaw_rate *= AIR_AUTHORITY
		drift *= AIR_AUTHORITY  # no tire, no tail-out — whatever is left just coasts
	else:
		# friction circle: cornering + braking share grip
		var lat_a := (yaw_rate + drift) * speed
		var grip := MU * GRAV * lerpf(1.0, SLIDE_GRIP, _slide)
		var grip_cap := grip * GRIP_CRASH
		var total_a := sqrt(lat_a * lat_a + accel * accel)
		grip_frac = clampf((total_a - grip) / (grip_cap - grip), 0.0, 1.0)
		# A rear part-way into a slide is heading for SLIDE_GRIP, and that crash
		# threshold drops faster than the telegraph can climb toward it — read the
		# warning part-way against where the grip is going, weighted by how far
		# gone the slide is. At _slide 0 and 1 the two readings agree, so this only
		# fills in the transient.
		var slid := MU * GRAV * SLIDE_GRIP
		grip_frac = lerpf(grip_frac,
			clampf((total_a - slid) / (slid * (GRIP_CRASH - 1.0)), 0.0, 1.0), _slide)
		if total_a > grip_cap and speed > 3.0:
			_crash("SLIDEOUT — asked for more grip than the tires have")
			return
		elif total_a > grip:
			speed *= 1.0 - clampf((total_a - grip) / grip, 0.0, GRIP_CRASH - 1.0) * SCRUB_RATE * dt
	yaw -= (yaw_rate + drift) * dt

	# ---------- move ----------
	rotation.y = yaw
	var prev_y := position.y
	position += forward_dir() * speed * dt
	if position.y < 1.5:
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

	# ---------- vertical ----------
	var land := _ground(position)
	var lh: float = land["h"]
	var land_frac := 0.0
	if airborne:
		vy -= GRAV * (AIR_FALL_G if vy < 0.0 else 1.0) * dt
		position.y += vy * dt
		# predicted landing mismatch: approximated with the current ground sample, not a forward sim
		var mismatch_now := absf(atan2(vy, maxf(speed, 2.0)) - atan(grade))
		land_frac = clampf((mismatch_now / LAND_CONE - 0.6) / 0.4, 0.0, 1.0)
		if position.y <= lh and not _touchdown(land):
			return
	elif prev_y + vy * dt - 0.5 * GRAV * dt * dt > lh:
		# ground fell away faster than gravity can pull us onto it
		airborne = true
		_coyote = COYOTE
		position.y = prev_y + vy * dt
		vy -= GRAV * dt
	elif lh - prev_y > speed * dt * MAX_GRADE + 0.05:
		# a step that steep is the face of a lip, not a slope you can ride up
		if speed > 3.0:
			_crash("SLAMMED — straight into the lip")
			return
		speed = 0.0
		vy = 0.0
		position -= forward_dir() * WALL_BACKOFF  # off the face, or you wedge there
		position.y = _ground(position)["h"]
		_flash("Too steep to ride up")
	else:
		vy = (lh - prev_y) / dt
		position.y = lh

	var pitch_to := atan2(vy, maxf(speed, 2.0)) if airborne else atan(grade) - 0.14 * crouch * _preload_bf
	# a spring, not a lerp: touchdown swings the target 25 deg in one frame and the
	# lerp handed the whole first slice of that straight to the screen
	_pitch_v += (-PITCH_OMEGA * PITCH_OMEGA * (_pitch - pitch_to)
		- 2.0 * PITCH_ZETA * PITCH_OMEGA * _pitch_v) * dt
	_pitch += _pitch_v * dt
	danger = maxf(maxf(grip_frac, endo_frac), maxf(lean_frac, land_frac))
	_update_visuals(dt)


## Share of the load the rear wheel still carries under `a` m/s^2 of braking.
func _rear_frac(a: float) -> float:
	return clampf((WHEELBASE - CG_FRONT_DIST) / WHEELBASE
		- a * COM_HEIGHT / (GRAV * WHEELBASE), 0.0, 1.0)


## Decel the tires deliver with the weight sitting where `a` m/s^2 puts it.
## A rear asked for more than its share locks and falls back to kinetic grip.
func _brake_delivered(a: float, front_demand: float, rear_demand: float) -> float:
	var rf := _rear_frac(a)
	var rear_cap := MU * rf * GRAV
	var rear := rear_demand if rear_demand <= rear_cap else rear_cap * BRAKE_KINETIC
	return minf(front_demand, MU * (1.0 - rf) * GRAV) + rear


## Drive multiplier for one pedal. `s` is the sine of that pedal's crank angle,
## positive through the down-stroke. `fl` is the mistiming credit — past it the
## leg is shoving the crank backwards and the stroke goes negative.
func _pedal_shape(s: float, fl: float) -> float:
	return maxf(s, fl + minf(s, 0.0) * UPSTROKE_FIGHT)


## How hard the rider stabbed a trigger, from its rise across the history window.
## A keyboard key steps 0 -> 1 in one frame; an analog squeeze crawls up over many.
func _stroke_sharp(hist: PackedFloat32Array, now: float) -> float:
	var lo := now
	for v in hist:
		lo = minf(lo, v)
	return lerpf(STROKE_SOFT, 1.0, clampf((now - lo) / STROKE_SNAP, 0.0, 1.0))


## Kick credit for stamping on a pedal sitting at crank angle `a`: full through the
## power stroke and the moment before it, down to STROKE_LATE round the back.
func _stroke_ready(a: float) -> float:
	var off := absf(wrapf(a - STROKE_IDEAL, -PI, PI))
	return lerpf(STROKE_LATE, 1.0, clampf((STROKE_ARC + STROKE_TAPER - off) / STROKE_TAPER, 0.0, 1.0))


## Resolve a landing: crash if out of shape, else redirect velocity along the slope.
func _touchdown(land: Dictionary) -> bool:
	var n: Vector3 = land["normal"]
	var fwd := forward_dir()
	var grade := -(n.x * fwd.x + n.z * fwd.z) / maxf(n.y, 0.05)
	var v := fwd * speed + Vector3(0, vy, 0)
	var mismatch := absf(atan2(vy, maxf(speed, 2.0)) - atan(grade))
	if speed > 6.0 and (mismatch > LAND_CONE or absf(lean) > LAND_ROLL or -v.dot(n) > LAND_VN_MAX):
		_crash("CASED IT — landed way out of shape")
		return false
	var down_slope := (fwd - n * fwd.dot(n)).normalized()
	var align := clampf(1.0 - (mismatch - LAND_FREE) / (LAND_CONE - LAND_FREE), 0.0, 1.0)
	speed = maxf(v.dot(down_slope) * lerpf(LAND_KEEP_MIN, 1.0, align), 0.0)
	position.y = land["h"]
	_land_vy = vy  # the sim deletes the drop here; the suspension still owes it a stroke
	vy = 0.0
	airborne = false
	lean_vel *= 0.5
	return true


func _crash(kind: String) -> void:
	state = CRASHED
	_crash_timer = CRASH_TIME
	skid = false
	foot_down = false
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


func _mirror(v: Vector3) -> Vector3:
	return Vector3(-v.x, v.y, v.z)


# --- bike model assembly (aeron-old-bike, CC-BY 3.0, separate mesh nodes) ---
# model: front = -Z, wheel r=0.347, wheelbase 1.10 — matches physics as-is

func _reparent_keep(n: Node3D, new_parent: Node3D) -> void:
	var gt := n.global_transform
	n.get_parent().remove_child(n)
	new_parent.add_child(n)
	n.global_transform = gt


func _pivot_at_global(parent: Node3D, gpos: Vector3) -> Node3D:
	var p := Node3D.new()
	parent.add_child(p)
	p.global_position = gpos
	return p


func _mesh_center(inst: Node3D, node_name: String) -> Vector3:
	var mi: MeshInstance3D = inst.find_child(node_name, true, false)
	return mi.global_transform * mi.get_aabb().get_center()


func _build_visuals() -> void:
	chassis = Node3D.new()
	add_child(chassis)

	var inst: Node3D = load("res://assets/aeron-old-bike.glb").instantiate()
	chassis.add_child(inst)

	# steering assembly: handlebar + front wheel around the head tube
	var helm_c := _mesh_center(inst, "Helm")
	_steer_pivot = _pivot_at_global(inst, Vector3(inst.global_position.x, 0.78, helm_c.z))
	_reparent_keep(inst.find_child("Helm", true, false), _steer_pivot)
	_wheel_f = _pivot_at_global(_steer_pivot, _mesh_center(inst, "Wheel_a"))
	_reparent_keep(inst.find_child("Wheel_a", true, false), _wheel_f)
	# rear wheel
	_wheel_r = _pivot_at_global(inst, _mesh_center(inst, "Wheel_b"))
	_reparent_keep(inst.find_child("Wheel_b", true, false), _wheel_r)
	# crank: midpoint between the two pedals
	var crank_center := (_mesh_center(inst, "Pedal_a") + _mesh_center(inst, "Pedal_b")) * 0.5
	crank_center.x = inst.global_position.x
	_crank_p = _pivot_at_global(inst, crank_center)
	for pn in ["Pedal_a", "Pedal_b", "Pedal_c"]:
		_reparent_keep(inst.find_child(pn, true, false), _crank_p)
	# model front is +Z; physics forward is -Z — flip last so pivots come along
	inst.rotation.y = PI

	# rider (primitives, tuned by eye for this frame; front = -Z). Torso, head and arms
	# hang off a pivot at the saddle so the whole upper body can pitch and roll against
	# the frame; the legs stay on the chassis, since they are tied to the cranks.
	# Everything below is written in chassis space and offset onto the pivot, so the
	# rest pose is the pose it always was.
	var hoodie := Color(0.2, 0.35, 0.7)
	var pants := Color(0.16, 0.16, 0.2)
	_rider_p = Node3D.new()
	_rider_p.position = RIDER_HIP
	chassis.add_child(_rider_p)
	_strut(_rider_p, Vector3(0, 1.02, 0.78) - RIDER_HIP, Vector3(0, 1.42, 0.35) - RIDER_HIP,
		0.16, hoodie)  # torso
	var head := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.11
	sm.height = 0.22
	head.mesh = sm
	head.position = Vector3(0, 1.53, 0.28) - RIDER_HIP
	head.material_override = _mat(Color(0.85, 0.68, 0.58))
	_rider_p.add_child(head)
	_arm_len = ARM_SHOULDER.distance_to(ARM_HAND)
	_arm_r = _strut(_rider_p, ARM_SHOULDER - RIDER_HIP, ARM_HAND - RIDER_HIP, 0.045, hoodie)
	_arm_l = _strut(_rider_p, _mirror(ARM_SHOULDER) - RIDER_HIP, _mirror(ARM_HAND) - RIDER_HIP,
		0.045, hoodie)
	leg_r = Node3D.new()
	leg_r.position = Vector3(0.10, 1.00, 0.76)
	chassis.add_child(leg_r)
	_box(leg_r, Vector3(0.08, 0.5, 0.09), Vector3(0, -0.25, 0), pants)
	leg_l = Node3D.new()
	leg_l.position = Vector3(-0.10, 1.00, 0.76)
	chassis.add_child(leg_l)
	_box(leg_l, Vector3(0.08, 0.5, 0.09), Vector3(0, -0.25, 0), pants)

	# rest pose for the wheels, plus each axle's z in chassis space. Everything
	# between chassis and the pivots turns about Y only, so a local y offset on a
	# pivot lands as the same offset in chassis space — bar the 180 deg flip on z.
	_wf_rest_y = _wheel_f.position.y
	_wr_rest_y = _wheel_r.position.y
	_wf_z = -(_steer_pivot.position.z + _wheel_f.position.z)
	_wr_z = -_wheel_r.position.z
	_update_visuals(0.0)
	_update_visuals(0.0)


## One spring-damper step for a wheel, in metres of compression. Damping is
## asymmetric: soft going in so the stroke is visible, firm coming out so the frame
## does not pogo. Both ends of the travel are hard stops.
func _sus_step(x: float, v: float, target: float, hz: float, travel: float, dt: float,
		zeta_out := SUS_ZETA_R) -> Vector2:
	var w := TAU * hz
	var zeta := SUS_ZETA_C if v > 0.0 else zeta_out
	v += (-w * w * (x - target) - 2.0 * zeta * w * v) * dt
	x += v * dt
	if x <= 0.0:
		x = 0.0
		v = maxf(v, 0.0)   # topped out against the droop stop
	elif x >= travel:
		x = travel
		v = minf(v, 0.0)   # bottomed: the rest of the hit goes straight into the frame
	return Vector2(x, v)


## Move the springs one frame. Reads the sim, writes nothing back to it.
func _update_suspension(dt: float) -> void:
	if dt <= 0.0:
		return
	var tf := 0.0
	var tr := 0.0
	var rider_to := 0.0
	if not airborne:
		# the same weight transfer the brake model runs on, read back off the frame's
		# accel: braking loads the front, drive loads the rear
		var xfer := clampf(-_long_a * COM_HEIGHT / (GRAV * WHEELBASE), -0.6, 0.6)
		if xfer < 0.0:
			xfer *= SUS_SQUAT
		tf = SUS_TRAVEL_F * (SUS_SAG + xfer * SUS_XFER)
		tr = SUS_TRAVEL_R * (SUS_SAG - xfer * SUS_XFER)
		# preload sits on both ends, harder on the front when the front brake came in
		# with it — that is the nose dip the pop bonus is paying for
		var pre := crouch * SUS_PRELOAD
		tf = maxf(tf, SUS_TRAVEL_F * (pre + crouch * _preload_bf * SUS_PRELOAD_BF))
		tr = maxf(tr, SUS_TRAVEL_R * pre)
		tf = clampf(tf, 0.0, SUS_TRAVEL_F)
		tr = clampf(tr, 0.0, SUS_TRAVEL_R)
		rider_to = SUS_RIDER_DROP * crouch
	# airborne: nothing is holding the wheels up, so both springs run out to droop
	var s := _sus_step(_sus_f, _sus_fv, tf, SUS_HZ_F, SUS_TRAVEL_F, dt)
	_sus_f = s.x
	_sus_fv = s.y
	s = _sus_step(_sus_r, _sus_rv, tr, SUS_HZ_R, SUS_TRAVEL_R, dt)
	_sus_r = s.x
	_sus_rv = s.y
	s = _sus_step(_rider, _rider_v, rider_to, SUS_RIDER_HZ, SUS_RIDER_DROP, dt, SUS_RIDER_ZETA)
	_rider = s.x
	_rider_v = s.y
	if _land_vy < 0.0:
		# fed in at the end of the frame on purpose: the frame the sim snaps to the
		# ground already shows the whole drop, and a stroke on top of it lands twice
		var kick := minf(-_land_vy * SUS_LAND_SHARE, SUS_LAND_MAX)
		_sus_fv += kick
		_sus_rv += kick
		_land_vy = 0.0


## One spring-damper step on a rider joint, in radians. Same shape as the wheels',
## without the stops: limbs run out of authority, not out of travel.
func _rider_step(x: float, v: float, target: float, dt: float) -> Vector2:
	var w := TAU * RIDER_HZ
	v += (-w * w * (x - target) - 2.0 * RIDER_ZETA * w * v) * dt
	return Vector2(x + v * dt, v)


## Re-hang one arm between its shoulder, which rides on the rider, and its grip on the
## bars, which does not move. `mirror` is +1 for the right arm, -1 for the left. A rigid
## strut would let go of the bars the moment he folds, so the arm swings and stretches.
func _aim_arm(arm: MeshInstance3D, mirror: float) -> void:
	var shoulder := Vector3(ARM_SHOULDER.x * mirror, ARM_SHOULDER.y, ARM_SHOULDER.z) - RIDER_HIP
	var hand: Vector3 = _rider_p.transform.affine_inverse() \
		* Vector3(ARM_HAND.x * mirror, ARM_HAND.y, ARM_HAND.z)
	var d := hand - shoulder
	arm.position = (shoulder + hand) * 0.5
	arm.basis = Basis(Quaternion(Vector3.UP, d.normalized())) \
		* Basis.from_scale(Vector3(1.0, d.length() / _arm_len, 1.0))


## Move the rider one frame. Reads the sim, writes nothing back to it. `land_vy` is the
## touchdown speed read before the suspension eats it, so both get the same frame.
func _update_rider(dt: float, land_vy: float) -> void:
	if dt <= 0.0:
		return
	# the accel the frame takes, he takes at the hip: brakes fold him over the bars,
	# drive rocks him back off them, and each pedal stamp stands him up a little further
	var pitch_to := clampf(_long_a * RIDER_PITCH_A, -RIDER_PITCH_MAX, RIDER_PITCH_MAX) \
		+ stroke * RIDER_STROKE_KICK
	if land_vy < 0.0:
		_rp_v -= minf(-land_vy * RIDER_LAND_FOLD, RIDER_LAND_MAX)
	var s := _rider_step(_rp, _rp_v, pitch_to, dt)
	_rp = s.x
	_rp_v = s.y
	# the bike banks under him and he pays part of it back, so the head stays nearer
	# vertical than the frame does. Flicking the bars throws him the other way first —
	# the frame rolls the moment the bars move, 40 kg of torso does not.
	var flick := clampf((steer_cmd - _steer_prev) / dt * RIDER_ROLL_FLICK,
		-RIDER_ROLL_DIP, RIDER_ROLL_DIP)
	_steer_prev = steer_cmd
	s = _rider_step(_rr, _rr_v, lean * RIDER_ROLL_LEAN + flick, dt)
	_rr = s.x
	_rr_v = s.y
	_rider_p.rotation.x = _rp
	_rider_p.rotation.z = _rr
	_aim_arm(_arm_r, 1.0)
	_aim_arm(_arm_l, -1.0)


func _update_visuals(dt: float) -> void:
	var land_vy := _land_vy   # the suspension clears this below; the rider is owed it too
	_update_suspension(dt)
	_update_rider(dt, land_vy)
	# front compressed more than rear = nose down, and nose down is negative here:
	# airborne _pitch is atan2(vy, speed), so climbing reads positive
	var sus_pitch := -atan((_sus_f - _sus_r) / WHEELBASE)
	var ch_y := SUS_SAG * (SUS_TRAVEL_F + SUS_TRAVEL_R) * 0.5 \
		- (_sus_f + _sus_r) * 0.5 - _rider
	chassis.rotation.z = -lean
	chassis.rotation.x = _pitch + sus_pitch
	chassis.position.y = ch_y
	# The tires are on the road; only the frame travels. Undo at each axle the height
	# the frame's own stroke just added, so the travel reads against the wheels.
	# _pitch stays in — that is the bike lying along the ground, wheels and all.
	_wheel_f.position.y = _wf_rest_y - ch_y + _wf_z * sus_pitch
	_wheel_r.position.y = _wr_rest_y - ch_y + _wr_z * sus_pitch
	_wheel_angle += speed / WHEEL_R * dt
	_steer_pivot.rotation.y = steer
	_wheel_f.rotation.x = _wheel_angle
	_wheel_r.rotation.x = _wheel_angle
	_crank_p.rotation.x = -crank_phase
	# the planted side leaves the cranks and reaches for the road; the other leg keeps
	# pedalling. Both blends ease, so nothing about the dab lands in a single frame.
	_foot_br = move_toward(_foot_br, 1.0 if foot_down and _foot_side > 0.0 else 0.0, FOOT_BLEND * dt)
	_foot_bl = move_toward(_foot_bl, 1.0 if foot_down and _foot_side < 0.0 else 0.0, FOOT_BLEND * dt)
	leg_r.rotation.x = lerpf(-0.55 - sin(crank_phase) * 0.4, FOOT_EXTEND, _foot_br)
	leg_l.rotation.x = lerpf(-0.55 - sin(crank_phase + PI) * 0.4, FOOT_EXTEND, _foot_bl)
	leg_r.rotation.z = FOOT_SWING * _foot_br
	leg_l.rotation.z = -FOOT_SWING * _foot_bl
