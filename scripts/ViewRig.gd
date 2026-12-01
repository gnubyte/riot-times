class_name ViewRig
extends Node3D
# First-person weapon rig. Owns the viewmodel and all of its motion so the Player
# only reports what is happening (aiming, sprinting, reloading, a shot went off).
#
# Motion is layered:
#   base pose      hip <-> sights <-> sprint carry <-> reload cant, blended as rotations
#   springs        recoil, look lag, strafe lean, jump/land weight — all damped springs
#   procedural     footstep bob, breathing, cold shivers, dangling rags and tags
#   keyed actions  per-weapon reloads with the support hand actually moving the magazine,
#                  bolt / pump / slide cycling, draw and holster, melee arcs, throws
# Everything is integrated in fixed sub-steps so it feels the same at 40 fps and 240 fps.
# Sounds are requested through `cue` so they land on the frame the motion does.

signal cue(name: String)

const SUB := 1.0 / 240.0

# ---------------- damped spring ----------------
class Spring:
	var x := Vector3.ZERO
	var v := Vector3.ZERO
	var k := 180.0
	var d := 18.0
	func _init(stiff := 180.0, damp := 18.0) -> void:
		k = stiff
		d = damp
	func step(target: Vector3, dt: float) -> void:
		var t := dt
		while t > 0.0:
			var h := minf(t, ViewRig.SUB)
			v += ((target - x) * k - v * d) * h
			x += v * h
			t -= h
	func kick(dx: Vector3, dv: Vector3) -> void:
		x += dx
		v += dv
	func reset() -> void:
		x = Vector3.ZERO
		v = Vector3.ZERO

var model: Node3D = null
var mode := "gun"                # gun | melee | item
var gun: Node3D
var mag: Node3D
var lh: Node3D
var lhp: Node3D                  # optional pinch hand for small parts (revolver speedloader)
var rh: Node3D
var lh_rest := Transform3D.IDENTITY
var rh_rest := Transform3D.IDENTITY
var mag_grip := Transform3D.IDENTITY
var rack_grip := Transform3D.IDENTITY
var cycle_node: Node3D
var cycle_rest := Vector3.ZERO
var cycle_dz := 0.0
var hip := Vector3(0.17, -0.15, -0.36)
var hip_rot := Vector3.ZERO
var ads_pos := Vector3.ZERO
var flash: Node3D

# smoothed state
var s_ads := 0.0
var s_sprint := 0.0
var s_reload := 0.0
var s_crouch := 0.0
var s_air := 0.0
var s_move := 0.0
var s_lower := 0.0
var draw_t := 1.0                # 0 = just drawn (below the screen), 1 = up
var draw_time := 0.25
var holster := 0.0
var _k_prev := 0.0
var cyc := 0.0                   # per-shot action travel 0..1
var bow_t := 1.0
var bow_v := 0.0
var flash_t := 0.0
var swing_side := 1.0
var _bob := 0.0
var _time := 0.0
var _cues := {}                  # per-action cues: re-armed when the action changes
var _shot_cues := {"pump": true, "bolt": true, "eject": true}   # per-shot cues: re-armed only by fire()
var _settle := 1.0               # 0 -> 1 while the support hand / magazine ease back after a reload
var _lh_hold := Transform3D.IDENTITY
var _mag_hold := Transform3D.IDENTITY
var _mag_hold_vis := false
var _bow_loose := 0.0            # seconds the crossbow string stays loosed after a shot
var _act_prev := "ready"
var _was_reload_shell := false
var _shell_held := false
var _pump_end := 0.0
var _pump_cue_pending := false
var _look := Vector2.ZERO

var rec_pos := Spring.new(260.0, 22.0)
var rec_rot := Spring.new(210.0, 17.0)
# [stiffness, damping, roll bias, hip rise mul, rearward travel mul]
# crisp automatics snap back; the .44, shotgun and bolt gun flip hard, overshoot once and settle.
# Damping sits around 0.55-0.75 of critical: one clean overshoot, no wobble.
const RECOIL := {
	"pistol": [320.0, 26.0, 0.2, 1.0, 1.0], "revolver": [170.0, 15.0, 0.6, 1.2, 1.2], "smg": [400.0, 32.0, 0.1, 1.0, 1.0],
	"ar": [340.0, 25.5, 0.25, 2.0, 1.9], "shotgun": [190.0, 16.5, 0.45, 2.1, 2.0], "dmr": [250.0, 20.0, 0.3, 1.4, 1.45],
	"sniper": [170.0, 15.0, 0.35, 1.3, 1.5], "lmg": [300.0, 24.0, 0.2, 1.15, 1.2], "crossbow": [220.0, 16.0, 0.1, 1.0, 1.0],
}
var _rise_mul := 1.0
var _back_mul := 1.0
var _flash_frames := 0
var _flash_dur := 0.05
var sway_rot := Spring.new(90.0, 14.0)
var sway_pos := Spring.new(110.0, 16.0)
var move_s := Spring.new(70.0, 13.0)
var bump := Spring.new(320.0, 20.0)
var _dangle := []                # [{node, rest, a: Vector2, v: Vector2, len}]
var _out_model: Node3D = null    # the previous model, dropping out of frame while the new one comes up
var _out_t := 0.0
var _out_xf := Transform3D.IDENTITY
var _out_holder: Node3D = null
var _flash_scale := Vector3.ONE
var _roll_bias := 0.25
var _trail_mi: MeshInstance3D = null
var _trail_mesh: ImmediateMesh = null
var _trail_pts: Array = []       # [[base, tip, age]] in rig space, newest last
var _prev_root := Vector3.ZERO
var _prev_vel := Vector3.ZERO

# ---------------- easing & tracks ----------------
static func smooth(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

static func seg(k: float, a: float, b: float) -> float:
	return smooth((k - a) / maxf(0.0001, b - a))

static func out_back(t: float, s := 1.6) -> float:
	t = clampf(t, 0.0, 1.0) - 1.0
	return t * t * ((s + 1.0) * t + s) + 1.0

# keys: [[t, value], ...] — eased between keys, held outside them
static func trk(k: float, keys: Array) -> Variant:
	if k <= float(keys[0][0]):
		return keys[0][1]
	for i in range(1, keys.size()):
		if k <= float(keys[i][0]):
			var w := smooth((k - float(keys[i - 1][0])) / maxf(0.0001, float(keys[i][0]) - float(keys[i - 1][0])))
			var a = keys[i - 1][1]
			var b = keys[i][1]
			if a is Transform3D:
				return (a as Transform3D).interpolate_with(b, w)
			return lerp(a, b, w)
	return keys[keys.size() - 1][1]

static func xf(pos: Vector3, euler := Vector3.ZERO) -> Transform3D:
	return Transform3D(Basis.from_euler(euler), pos)

# ---------------- model ----------------
func set_model(node: Node3D, new_mode: String, instant := false, draw_secs := 0.25) -> void:
	if _out_model != null and is_instance_valid(_out_model):
		_out_model.queue_free()
	_out_model = null
	if model != null:
		remove_child(model)
		if instant:
			model.queue_free()
		else:
			# keep the old model a moment and drop it out of frame while the new one comes up
			if _out_holder == null:
				_out_holder = Node3D.new()
				_out_holder.name = "Outgoing"
				add_child(_out_holder)
			_out_holder.add_child(model)
			_out_model = model
			_out_xf = model.transform
			_out_t = 0.0
	model = node
	mode = new_mode
	add_child(model)
	gun = model.get_node_or_null("Gun") as Node3D
	mag = model.get_node_or_null("Gun/Mag") as Node3D
	lh = model.get_node_or_null("Gun/LH") as Node3D
	rh = model.get_node_or_null("Gun/RH") as Node3D
	lhp = model.get_node_or_null("Gun/LHP") as Node3D
	lh_rest = lh.transform if lh != null else Transform3D.IDENTITY
	rh_rest = rh.transform if rh != null else Transform3D.IDENTITY
	var mg := model.get_node_or_null("Gun/MagGrip") as Node3D
	mag_grip = mg.transform if mg != null else lh_rest
	var rg := model.get_node_or_null("Gun/RackGrip") as Node3D
	rack_grip = rg.transform if rg != null else lh_rest
	cycle_node = null
	if model.has_meta("cycle") and gun != null:
		cycle_node = gun.get_node_or_null(String(model.get_meta("cycle"))) as Node3D
	cycle_rest = cycle_node.position if cycle_node != null else Vector3.ZERO
	cycle_dz = float(model.get_meta("cycle_dz", 0.0))
	hip = model.get_meta("hip", Vector3(0.17, -0.15, -0.36))
	hip_rot = model.get_meta("hip_rot", Vector3.ZERO)
	var sight := model.get_node_or_null("Gun/Sight") as Node3D
	ads_pos = hip
	if sight != null:
		ads_pos = -sight.position + Vector3(0, 0, -float(model.get_meta("ads_dist", 0.2)))
	if flash != null and is_instance_valid(flash):
		flash.visible = false
	_dangle.clear()
	for n in model.get_meta("dangles", []):
		_dangle.append({"node": n, "rest": n.get_meta("rest", Vector3.ZERO), "a": Vector2.ZERO, "v": Vector2.ZERO, "len": float(n.get_meta("len", 0.08))})
	_build_flash()
	for sp in [rec_pos, rec_rot, sway_rot, sway_pos, move_s, bump]:
		sp.reset()
	var rc: Array = RECOIL.get(String(model.name).trim_prefix("VM_"), [260.0, 22.0, 0.25, 1.0, 1.0])
	rec_rot.k = rc[0]
	rec_rot.d = rc[1]
	rec_pos.k = rc[0] * 1.2
	rec_pos.d = rc[1] * 1.1
	_roll_bias = rc[2]
	_rise_mul = rc[3]
	_back_mul = rc[4]
	s_ads = 0.0
	s_reload = 0.0
	cyc = 0.0
	holster = 0.0
	_cues.clear()
	_shot_cues = {"pump": true, "bolt": true, "eject": true}
	_settle = 1.0
	_bow_loose = 0.0
	_pump_end = 0.0
	_pump_cue_pending = false
	_act_prev = "ready"
	draw_t = 1.0 if instant else 0.0
	draw_time = maxf(0.05, draw_secs)
	_k_prev = 0.0
	bow_t = 1.0
	bow_v = 0.0
	_pose(0.0)

func _build_flash() -> void:
	flash = null
	var muzzle := model.get_node_or_null("Gun/Muzzle") as Node3D
	if muzzle == null:
		return
	flash = Node3D.new()
	flash.visible = false
	muzzle.add_child(flash)
	var m := Viewmodels.glow(Color(1.0, 0.8, 0.5, 1.0), 3.2, _flash_tex())
	for i in 3:
		var mi := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(0.2, 0.2) if i == 0 else Vector2(0.11, 0.3)
		mi.mesh = qm
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 64.0
		mi.layers = Viewmodels.VM_LAYER
		if i == 1:
			mi.rotation = Vector3(-PI / 2.0, 0, 0)
			mi.position = Vector3(0, 0, -0.1)
		elif i == 2:
			mi.rotation = Vector3(-PI / 2.0, PI / 2.0, 0)
			mi.position = Vector3(0, 0, -0.1)
		flash.add_child(mi)

static var _ftex: Texture2D = null
static func _flash_tex() -> Texture2D:
	if _ftex != null:
		return _ftex
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var p := Vector2(x + 0.5, y + 0.5) / n * 2.0 - Vector2.ONE
			var r := p.length()
			var a := atan2(p.y, p.x)
			var spikes := pow(absf(cos(a * 2.5)), 6.0) * 0.55 + pow(absf(cos(a * 4.0 + 0.6)), 10.0) * 0.3
			var core := clampf(1.0 - r * 2.4, 0.0, 1.0)
			var body := clampf(1.0 - r / (0.42 + spikes * 0.55), 0.0, 1.0)
			var v := clampf(core * core * 1.4 + body * body * 0.9, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.72 + 0.28 * core, 0.35 + 0.65 * core, v))
	_ftex = ImageTexture.create_from_image(img)
	return _ftex

# ---------------- events ----------------
# kick ~0.3 (smg) .. 2.0 (sniper); ads 0..1
func fire(kick: float, ads: float, suppressed := false) -> void:
	# ADS keeps the sight picture: less flip and less shove than from the hip
	var a := 1.0 - ads * 0.55
	var back := minf(0.011 * kick + 0.004, 0.05) * lerpf(_back_mul, 1.0, ads * 0.7) * (1.0 - ads * 0.3)
	var rise := (0.02 * kick + 0.006) * lerpf(_rise_mul, 1.0, ads * 0.8)
	# most of the kick lands on the shot itself; the spring carries the rest and brings it home
	rec_pos.kick(Vector3(randf_range(-0.002, 0.002) * kick, 0.003 * kick * a, back * 1.2), Vector3(0, 0.15 * kick * a, back * 12.0))
	rec_rot.kick(Vector3(rise * 0.9 * a, randf_range(-0.004, 0.004) * kick, (_roll_bias * 0.008 + randf_range(-0.004, 0.004)) * kick),
		Vector3(rise * 12.0 * a, randf_range(-0.3, 0.3) * kick, (_roll_bias + randf_range(-0.3, 0.3)) * kick))
	s_reload = minf(s_reload, 0.3)
	_pump_end = 0.0
	_pump_cue_pending = false
	cyc = 1.0
	_shot_cues.clear()
	for d in _dangle:
		d.v += Vector2(randf_range(4.0, 9.0), randf_range(-5.0, 5.0)) * minf(1.5, 0.5 + kick)
	if model.get_meta("reload", "") == "bow":
		bow_v = -30.0
		_bow_loose = 0.45
	if flash != null and not suppressed:
		flash.visible = true
		# hold the flash for at least two rendered frames (and ~50 ms), fading through the second
		_flash_dur = clampf(0.04 + kick * 0.012, 0.045, 0.065)
		flash_t = _flash_dur
		_flash_frames = 2
		flash.rotation.z = randf() * TAU
		_flash_scale = Vector3.ONE * randf_range(0.75, 1.25) * clampf(0.7 + kick * 0.45, 0.7, 1.9)
		flash.scale = _flash_scale
		for i in range(1, flash.get_child_count()):
			(flash.get_child(i) as Node3D).scale = Vector3(1.0, randf_range(0.6, 1.4), 1.0)
		var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
		if cam != null:
			Combat.muzzle_smoke(screen_world("Gun/Muzzle", cam), -cam.global_transform.basis.z, kick)

# Shotgun: rack a shell into the chamber once the last shell of a reload is in.
func pump_after_reload() -> void:
	# wait for the support hand to get back to the pump (the 0.16 s settle), then rack it;
	# the sound goes with the stroke, not ahead of it
	_pump_end = 1.0 + 0.16 * 2.6
	_pump_cue_pending = true

# Throwables leave the hand: hide the held item, keep the hand.
func release_item() -> void:
	if model == null:
		return
	for c in model.get_children():
		if c is Node3D and c.name != "RH":
			(c as Node3D).visible = false

# Melee contact: the weapon jars back in the hand.
func impact(a := 1.0) -> void:
	bump.kick(Vector3.ZERO, Vector3(randf_range(-0.1, 0.1), 0.25, 0.7) * a)
	rec_rot.kick(Vector3.ZERO, Vector3(1.6, randf_range(-0.8, 0.8), randf_range(-1.2, 1.2)) * a)

func dry_fire() -> void:
	rec_rot.kick(Vector3(-0.004, 0, 0), Vector3(-0.3, 0, 0.2))

func land(impact: float) -> void:
	var a := clampf(impact / 12.0, 0.1, 1.0)
	bump.kick(Vector3.ZERO, Vector3(0, -0.9 * a, 0.15 * a))
	rec_rot.kick(Vector3.ZERO, Vector3(-1.6 * a, 0, randf_range(-0.6, 0.6) * a))

func jump() -> void:
	bump.kick(Vector3.ZERO, Vector3(0, -0.35, 0.05))
	rec_rot.kick(Vector3.ZERO, Vector3(0.5, 0, 0))

func flinch(amount: float) -> void:
	rec_rot.kick(Vector3.ZERO, Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.5, 1.5)) * amount)
	bump.kick(Vector3.ZERO, Vector3(randf_range(-0.2, 0.2), -0.25, 0.2) * amount)

func _cue(name: String) -> void:
	if not _cues.has(name):
		_cues[name] = true
		cue.emit(name)

func _shot_cue(name: String) -> void:
	if not _shot_cues.has(name):
		_shot_cues[name] = true
		cue.emit(name)

# Working a bolt by hand: grab the knob, lift, pull, push, lower, let go. t 0..1.
func _bolt_work(t: float) -> Array:
	var grab := seg(t, 0.12, 0.3) * (1.0 - seg(t, 0.8, 0.96))
	var lift := seg(t, 0.28, 0.38) * (1.0 - seg(t, 0.7, 0.8))
	var pull := seg(t, 0.38, 0.52) * (1.0 - seg(t, 0.56, 0.7))
	var rx := rh_rest
	if cycle_node != null:
		cycle_node.rotation.z = float(cycle_node.get_meta("lift", 1.0)) * lift
		cycle_node.position = cycle_rest + Vector3(0, 0, cycle_dz * pull)
		var knob := cycle_node.transform * Vector3(0.045, -0.023, 0.025)
		rx = rh_rest.interpolate_with(Transform3D(rack_grip.basis, knob), grab)
		rx.origin += Vector3(0.02, 0.02, 0.0) * sin(grab * PI)
	return [rx, pull]

# Where the muzzle appears on screen, as a world point (the rig has its own projection).
func screen_world(node_path: String, cam: Camera3D) -> Vector3:
	var n := model.get_node_or_null(node_path) as Node3D if model != null else null
	if n == null:
		return cam.global_position - cam.global_transform.basis.z * 0.6
	var cx := cam.get_camera_transform()
	var pv := cx.affine_inverse() * n.global_position
	var depth := maxf(0.02, -pv.z)
	var ratio := tan(deg_to_rad(cam.fov) * 0.5) / tan(deg_to_rad(Viewmodels.VM_FOV) * 0.5)
	var dist := depth / maxf(0.01, scale.x)
	return cx * Vector3(pv.x / depth * ratio * dist, pv.y / depth * ratio * dist, -dist)

# ---------------- per-frame ----------------
# st keys: ads, sprint, act, k, data, look (Vector2 yaw/pitch radians this frame), vel (local m/s),
#   on_floor, crouch, bob (phase), bob_amt, cyc (0..1 manual action progress, -1 if none), ammo,
#   cold, melee (stats), low (0..1 weapon lowered)
func tick(delta: float, st: Dictionary) -> void:
	if model == null:
		return
	delta = minf(delta, 0.1)
	_time += delta
	var act: String = st.get("act", "ready")
	var k: float = st.get("k", 0.0)
	if act != _act_prev or (act != "ready" and k < _k_prev - 0.25):
		# a new action (or the next shell of a shell-by-shell reload) re-arms the cues
		_cues.clear()
		_act_prev = act
	_k_prev = k
	var ads: float = st.get("ads", 0.0)
	s_ads = _approach(s_ads, ads, 28.0, delta)
	# the Player already eases sprint over the weapon's sprint-to-fire time; follow it closely so
	# the gun is up by the time a shot is allowed
	s_sprint = _approach(s_sprint, float(st.get("sprint", 0.0)), 24.0, delta)
	s_crouch = _approach(s_crouch, 1.0 if st.get("crouch", false) else 0.0, 8.0, delta)
	s_air = _approach(s_air, 0.0 if st.get("on_floor", true) else 1.0, 7.0, delta)
	s_lower = _approach(s_lower, float(st.get("low", 0.0)), 10.0, delta)
	var shell_style := String(model.get_meta("reload", "")) == "shell"
	var last_shell: bool = shell_style and bool(st.get("data", {}).get("last", false))
	var reloading: bool = act == "reload" and (k < 0.9 or shell_style) and not (last_shell and k >= 0.66)
	s_reload = _approach(s_reload, 1.0 if reloading else 0.0, (11.0 if shell_style else 7.5) if reloading else (22.0 if shell_style else 9.0), delta)
	if act == "swap_in":
		draw_t = k
	else:
		draw_t = minf(1.0, draw_t + delta / draw_time)
	holster = k if act == "swap_out" else _approach(holster, 0.0, 14.0, delta)
	cyc = maxf(0.0, cyc - delta * 9.0)
	_pump_end = maxf(0.0, _pump_end - delta * 2.6)
	if _pump_cue_pending and _pump_end < 0.88:
		_pump_cue_pending = false
		cue.emit("pump")
	if flash != null and flash.visible:
		flash_t -= delta
		_flash_frames -= 1
		if flash_t <= 0.0 and _flash_frames <= 0:
			flash.visible = false
		else:
			flash.scale = _flash_scale * (0.45 + 0.55 * sqrt(clampf(flash_t / _flash_dur, 0.0, 1.0)))
	if _out_model != null:
		_out_t += delta
		# fast start: the old model is half gone on the first frame instead of lingering under the new one
		var so := 1.0 - pow(1.0 - clampf(_out_t / 0.08, 0.0, 1.0), 3.0)
		if so >= 1.0 or not is_instance_valid(_out_model):
			if is_instance_valid(_out_model):
				_out_model.queue_free()
			_out_model = null
		else:
			_out_model.transform = Transform3D(_out_xf.basis * Basis.from_euler(Vector3(-0.9, 0.2, 0.5) * so), _out_xf.origin + Vector3(0.03, -0.3, 0.06) * so)
			Viewmodels.aim_arms(_out_model, _out_model.transform)

	# ---- look lag / strafe lean / weight ----
	var look: Vector2 = st.get("look", Vector2.ZERO)
	_look = _look.lerp(look / maxf(delta, 0.0001), 1.0 - exp(-30.0 * delta))
	var lk := _look.limit_length(9.0)
	var free := 1.0 - s_ads * 0.95
	sway_rot.step(Vector3(-lk.y * 0.011, -lk.x * 0.015, lk.x * 0.008) * free, delta)
	sway_pos.step(Vector3(lk.x * 0.0034, -lk.y * 0.0028, 0.0) * free, delta)
	var vel: Vector3 = st.get("vel", Vector3.ZERO)
	move_s.step(Vector3(clampf(vel.x, -7.0, 7.0), clampf(vel.y, -9.0, 9.0), clampf(vel.z, -7.0, 7.0)), delta)
	rec_pos.step(Vector3.ZERO, delta)
	rec_rot.step(Vector3.ZERO, delta)
	bump.step(Vector3.ZERO, delta)
	_pose(delta, st)
	_dangles(delta, vel)
	_trail(delta, act, k, st)

func _approach(v: float, target: float, rate: float, dt: float) -> float:
	return lerpf(v, target, 1.0 - exp(-rate * dt))

func _pose(delta: float, st := {}) -> void:
	var act: String = st.get("act", "ready")
	var k: float = st.get("k", 0.0)
	var e := smooth(s_ads)
	var pos := hip.lerp(ads_pos, e)
	var q := Quaternion.from_euler(hip_rot).slerp(Quaternion.IDENTITY, e)
	var free := 1.0 - e * 0.85
	var arc := sin(e * PI)
	pos += Vector3(0.004, -0.016, 0.012) * arc
	var add := Vector3(0.0, 0.0, 0.07 * arc)           # small additive euler (x pitch, y yaw, z roll)

	if mode == "gun":
		# sprint carry
		var sp := smooth(s_sprint) * (1.0 - e)
		if sp > 0.001:
			# carry across the body but keep about half the gun in frame
			var spos: Vector3 = model.get_meta("sprint_pos", Vector3(-0.05, 0.02, 0.05))
			var srot: Vector3 = model.get_meta("sprint_rot", Vector3(-0.22, 0.5, 0.35))
			pos += spos * sp
			q = q.slerp(Quaternion.from_euler(srot), sp)
		# reload cant
		var rl := smooth(s_reload)
		if rl > 0.001:
			var rp := _reload_pose(k if act == "reload" else 0.0)
			# racking after an empty mag: the gun comes most of the way back toward the hip, so the
			# support hand works the handle low beside the receiver instead of reaching over the view
			if act == "reload" and String(model.get_meta("reload", "mag")) == "mag" and bool(st.get("data", {}).get("empty", false)) 					and not model.get_meta("slide_lock", false) and String(model.get_meta("rack_hand", "L")) == "L":
				rp = rp.interpolate_with(Transform3D.IDENTITY, 0.6 * seg(k, 0.74, 0.84))
			pos = pos.lerp(hip + rp.origin, rl * e) + rp.origin * rl * (1.0 - e)
			q = q.slerp(rp.basis.get_rotation_quaternion(), rl)
		# working a bolt or pump by hand lifts and cants the gun so the action is in view
		var manual: float = st.get("cyc", -1.0)
		if manual >= 0.0 and act == "ready":
			var fm: String = model.get_meta("cycle_fire", "auto")
			if fm == "bolt":
				var w := sin(seg(manual, 0.04, 0.97) * PI)
				pos += Vector3(-0.13, 0.05, -0.03) * w * (1.0 - e * 0.5)
				add += Vector3(0.15, 0.35, 0.6) * w * (1.0 - e * 0.5)
			elif fm == "pump":
				# the gun rocks back and rolls its left side toward the eye so the forend's stroke
				# reads from the side instead of straight down the barrel
				var w2 := sin(seg(manual, 0.1, 0.62) * PI)
				var jerk := seg(manual, 0.15, 0.3) * (1.0 - seg(manual, 0.33, 0.5))
				pos += Vector3(-0.018, 0.022, 0.03) * w2 + Vector3(0.0, 0.004, 0.014) * jerk
				add += Vector3(0.08, 0.1, -0.3) * w2 + Vector3(0.03, 0.0, -0.05) * jerk
		# crouch tuck, lowered near walls
		var hip_only := 1.0 - e
		pos += Vector3(-0.012, 0.012, 0.012) * s_crouch * hip_only
		add.z += 0.05 * s_crouch * hip_only
		if s_lower > 0.001:
			pos += Vector3(-0.03, -0.05, 0.08) * s_lower * hip_only
			add += Vector3(-0.5, 0.45, 0.2) * s_lower * hip_only
		_gun_actions(act, k, st, delta)
	elif mode == "melee":
		var mp := _melee_pose(act, k, st)
		pos = mp.origin
		q = mp.basis.get_rotation_quaternion()
	else:
		var ip := _item_pose(act, k)
		pos = ip.origin
		q = ip.basis.get_rotation_quaternion()

	# draw / holster
	var dr := 1.0 - out_back(draw_t, 1.3)
	var down := dr + (1.0 - dr) * smooth(holster)
	if absf(dr) > 0.0005 or holster > 0.0005:
		pos += Vector3(0.03, -0.3, 0.06) * down
		add += Vector3(-0.9, 0.2, 0.5) * down

	# bob: figure-of-eight tied to the footstep phase
	var bob_amt: float = st.get("bob_amt", 0.0)
	var ph: float = st.get("bob", 0.0)
	var bm := bob_amt * lerpf(1.0, 0.12, e) * (1.0 + s_sprint * 0.5)
	pos += Vector3(cos(ph) * 0.0105, -(sin(ph) * sin(ph)) * 0.0095 + 0.004, 0.0) * bm
	add += Vector3(-cos(ph * 2.0) * 0.006, cos(ph) * 0.012, cos(ph) * 0.02) * bm
	# breathing + cold shivers
	var br := lerpf(1.0, 0.22, e)
	pos += Vector3(sin(_time * 0.9) * 0.0022, sin(_time * 1.8 + 0.6) * 0.0028, 0.0) * br
	add += Vector3(sin(_time * 1.8) * 0.004, sin(_time * 0.7) * 0.003, sin(_time * 1.1 + 1.0) * 0.004) * br
	var cold: float = st.get("cold", 0.0)
	if cold > 0.0:
		pos += Vector3(sin(_time * 47.0), sin(_time * 53.0 + 1.0), 0.0) * cold
	# springs
	var mv := move_s.x
	pos += Vector3(-mv.x * 0.0026, clampf(-mv.y * 0.0042, -0.03, 0.03), -mv.z * 0.0012) * free
	pos.y += s_air * 0.006 * (1.0 - e)
	add += Vector3(clampf(mv.y * 0.012, -0.12, 0.12), -mv.x * 0.004, -mv.x * 0.014) * free
	pos += sway_pos.x + rec_pos.x + bump.x
	add += sway_rot.x + rec_rot.x
	model.transform = Transform3D(Basis(q) * Basis.from_euler(add), pos)
	if mode == "item":
		_use_parts(act, k)
	Viewmodels.aim_arms(model, model.transform)

# ---------------- gun actions: hands, magazine, action parts ----------------
func _gun_actions(act: String, k: float, st: Dictionary, delta: float) -> void:
	var style: String = model.get_meta("reload", "mag")
	var lhx := lh_rest
	var rhx := rh_rest
	var magx := Transform3D.IDENTITY
	# per-shot travel: slams fully back, dwells ~40 ms at the rear, then runs home
	var cycle_k := smooth(minf(1.0, cyc * 1.6))
	var ammo: int = st.get("ammo", 1)
	var fmode: String = model.get_meta("cycle_fire", "auto")
	var manual: float = st.get("cyc", -1.0)

	# pump / bolt worked by hand after each shot
	if fmode == "pump":
		var p := 0.0
		if manual >= 0.0:
			p = seg(manual, 0.15, 0.3) * (1.0 - seg(manual, 0.33, 0.47))
			if manual > 0.15:
				_shot_cue("pump_back")
			if manual > 0.3:
				if not _shot_cues.has("eject"):
					bump.kick(Vector3.ZERO, Vector3(0, 0, 0.35))
				_shot_cue("eject")
			if manual > 0.44:
				if not _shot_cues.has("pump_fwd"):
					bump.kick(Vector3.ZERO, Vector3(0, 0.1, -0.4))
					rec_rot.kick(Vector3.ZERO, Vector3(0.25, 0, 0))
				_shot_cue("pump_fwd")
		p = maxf(p, sin(clampf(_pump_end, 0.0, 1.0) * PI))
		cycle_k = p
	elif fmode == "bolt":
		cycle_k = 0.0
		if manual >= 0.0 and act == "ready":
			var bw := _bolt_work(manual)
			rhx = bw[0]
			cycle_k = bw[1]
			if manual > 0.29:
				_shot_cue("bolt_up")
			if manual > 0.5:
				_shot_cue("bolt_back")
				_shot_cue("eject")
			if manual > 0.68:
				_shot_cue("bolt_fwd")
			if manual > 0.79:
				_shot_cue("bolt_down")
		elif cycle_node != null and act != "reload":
			cycle_node.rotation.z = 0.0
	elif fmode == "none" or fmode == "belt":
		cycle_k = 0.0
	if fmode == "belt":
		var belt := model.get_node_or_null("Gun/Mag/Belt") as Node3D
		if belt != null:
			belt.position = -(belt.get_meta("pitch", Vector3.ZERO) as Vector3) * cyc
	if model.get_meta("slide_lock", false) and ammo <= 0 and not (act == "reload" and k > 0.84):
		cycle_k = 1.0

	if act == "reload":
		match style:
			"mag":
				var empty: bool = st.get("data", {}).get("empty", false)
				var t := k / 0.76 if empty else k
				# the magazine clears the well along its own axis, then drops out of the bottom of the
				# frame (a screen-space drop, so the forearm never swings up across the view); the
				# fresh one rises from below, lines up just outside the well and is seated
				var out: Vector3 = model.get_meta("mag_out", Vector3(0.0, -0.3, 0.05))
				var od := out.normalized()
				var pull := mag_grip.translated(od * minf(out.length(), 0.075))
				pull.basis = mag_grip.basis * Basis.from_euler(Vector3(0.15, 0.0, 0.08))
				var away := pull.translated(_to_gun(MAG_DROP))
				away.basis = mag_grip.basis * Basis.from_euler(Vector3(0.55, 0.0, 0.3))
				var hover := mag_grip.translated(od * 0.03)
				var hand: Transform3D = trk(t, [[0.03, lh_rest], [0.17, mag_grip], [0.2, mag_grip], [0.27, pull], [0.38, away], [0.5, away], [0.6, pull], [0.655, hover], [0.7, mag_grip], [0.76, mag_grip], [0.94, lh_rest]])
				lhx = hand
				lhx.origin += Vector3(-0.03, -0.035, 0.02) * (sin(seg(t, 0.03, 0.17) * PI) + sin(seg(t, 0.76, 0.94) * PI))
				if t >= 0.2 and t < 0.7:
					magx = hand * mag_grip.affine_inverse()
				if t > 0.2:
					_cue("mag_out")
				if t > 0.69:
					if not _cues.has("mag_in"):
						bump.kick(Vector3.ZERO, Vector3(0, 0.5, 0.1))
						rec_rot.kick(Vector3.ZERO, Vector3(0.5, 0, 0.6))
					_cue("mag_in")
				if empty and k > 0.76:
					if String(model.get_meta("rack_hand", "L")) == "R" and cycle_node != null:
						var bw2 := _bolt_work((k - 0.76) / 0.24)
						rhx = bw2[0]
						cycle_k = maxf(cycle_k, bw2[1])
						if k > 0.83:
							if not _cues.has("bolt"):
								rec_rot.kick(Vector3.ZERO, Vector3(-0.6, 0, 0.7))
							_cue("bolt")
					elif model.get_meta("slide_lock", false):
						if k > 0.84:
							if not _cues.has("rack"):
								rec_rot.kick(Vector3.ZERO, Vector3(-0.9, 0, 0.5))
							_cue("rack")
					else:
						var rk := (k - 0.76) / 0.24
						var grab := seg(rk, 0.0, 0.3) * (1.0 - seg(rk, 0.66, 1.0))
						var rpull := seg(rk, 0.3, 0.5) * (1.0 - seg(rk, 0.55, 0.62))
						cycle_k = maxf(cycle_k, rpull)
						var rg := rack_grip.translated(Vector3(0, 0, cycle_dz * rpull))
						lhx = lh_rest.interpolate_with(rg, grab)
						lhx.origin += Vector3(-0.03, 0.03, 0.0) * sin(grab * PI) * (1.0 - rpull)
						if rk > 0.42:
							if not _cues.has("rack"):
								rec_rot.kick(Vector3.ZERO, Vector3(-0.7, 0, -0.8))
								bump.kick(Vector3.ZERO, Vector3(0, 0, 0.5))
							_cue("rack")
			"shell":
				# each shell: the hand comes up from just under the frame with a shell between thumb and
				# fingers, lines it up behind the loading port, thumbs it in and drops for the next one.
				# A new shell only shows up while the hand is out of view (or on the way, if it never left).
				var low := mag_grip.translated(_to_gun(SHELL_FETCH))
				low.basis = mag_grip.basis * Basis.from_euler(Vector3(0.45, 0.0, 0.2))
				var line_up := mag_grip.translated(Vector3(-0.012, -0.03, 0.03))
				var push := mag_grip.translated(Vector3(0, 0.012, -0.03))
				var last: bool = st.get("data", {}).get("last", false)
				var hand2: Transform3D = trk(k, [[0.0, low], [0.3, line_up], [0.42, mag_grip], [0.6, push], [0.66, push], [1.0, lh_rest if last else low]])
				lhx = lh_rest.interpolate_with(hand2, smooth(s_reload))
				if k >= 0.6:
					_shell_held = false
				elif not _shell_held and (_hand_hidden(lhx) or k > 0.2):
					_shell_held = true
				mag.visible = _shell_held
				# until it meets the port the shell pokes forward out of the fingertips so it reads
				var poke := Transform3D(Basis(), Vector3(0.0, 0.06, -0.01) * (1.0 - seg(k, 0.3, 0.42)))
				magx = (lhx * poke * mag_grip.affine_inverse()).translated(Vector3(0, 0, -0.05 * seg(k, 0.45, 0.6)))
				if k > 0.55:
					if not _cues.has("shell_in"):
						bump.kick(Vector3.ZERO, Vector3(0, 0.25, 0))
					_cue("shell_in")
			"revolver":
				var drum := gun.get_node_or_null("Drum") as Node3D
				var open := seg(k, 0.07, 0.15) * (1.0 - seg(k, 0.72, 0.78))
				if drum != null:
					drum.rotation = (drum.get_meta("open", Vector3.ZERO) as Vector3) * open
				# grip hand drops out of frame; the pinch hand brings the loader in, seats it, takes it away
				var hand_off := mag_grip.translated(_to_gun(MAG_DROP))
				lhx = trk(k, [[0.06, lh_rest], [0.27, hand_off], [0.76, hand_off], [0.94, lh_rest]])
				var feed := mag_grip.translated(Vector3(0, 0.004, 0.05))
				var px: Transform3D = trk(k, [[0.34, hand_off], [0.5, feed], [0.58, mag_grip], [0.66, mag_grip], [0.74, hand_off]])
				var pinching := k > 0.34 and k < 0.76 and lhp != null
				if lhp != null:
					lhp.visible = pinching
					lhp.transform = px
					# the loading arm comes in from the left side, not from behind the cylinder
					var parm := lhp.get_node_or_null("Arm") as Node3D
					if parm != null:
						parm.set_meta("elbow", REV_ELBOW)
				lh.visible = not pinching
				mag.visible = k > 0.36 and k < 0.66
				# the loader stays in the cylinder for a beat after the twist, then leaves empty
				magx = px * mag_grip.affine_inverse() if k < 0.6 else Transform3D.IDENTITY
				if k > 0.64 and k < 0.66:
					mag.visible = false
				if k > 0.1:
					_cue("cyl_open")
				if k > 0.22:
					_cue("eject_all")
				if k > 0.6:
					_cue("mag_in")
				if k > 0.75:
					if not _cues.has("cyl_close"):
						rec_rot.kick(Vector3.ZERO, Vector3(-0.4, 0, 1.4))
					_cue("cyl_close")
			"belt":
				var cover := gun.get_node_or_null("Cover") as Node3D
				var cg := (gun.get_node_or_null("CoverGrip") as Node3D).transform if gun.has_node("CoverGrip") else lh_rest
				var copen := seg(k, 0.12, 0.2) * (1.0 - seg(k, 0.76, 0.81))
				if cover != null:
					cover.rotation = (cover.get_meta("open", Vector3.ZERO) as Vector3) * copen
				var cover_rest := Transform3D(Basis(), cover.position) if cover != null else Transform3D.IDENTITY
				var cg_local := cover_rest.affine_inverse() * cg
				var cg_open := cg
				if cover != null:
					cg_open = Transform3D(Basis.from_euler(cover.get_meta("open", Vector3.ZERO)), cover.position) * cg_local
				var outb: Vector3 = model.get_meta("mag_out", Vector3(-0.12, -0.3, 0.05))
				var awayb := mag_grip.translated(outb)
				lhx = trk(k, [[0.02, lh_rest], [0.11, cg], [0.2, cg_open], [0.3, mag_grip], [0.31, mag_grip], [0.42, awayb], [0.56, awayb], [0.675, mag_grip], [0.7, mag_grip], [0.76, cg_open], [0.81, cg], [0.87, rack_grip], [0.9, rack_grip.translated(Vector3(0, 0, cycle_dz))], [0.905, rack_grip.translated(Vector3(0, 0, cycle_dz))], [0.925, rack_grip], [1.0, lh_rest]])
				if cover != null and ((k >= 0.11 and k <= 0.2) or (k >= 0.76 and k <= 0.81)):
					lhx = cover.transform * cg_local
				if k >= 0.31 and k < 0.675:
					magx = lhx * mag_grip.affine_inverse()
				cycle_k = seg(k, 0.87, 0.9) * (1.0 - seg(k, 0.905, 0.925))
				if k > 0.13:
					_cue("cover_open")
				if k > 0.31:
					_cue("mag_out")
				if k > 0.67:
					if not _cues.has("mag_in"):
						bump.kick(Vector3.ZERO, Vector3(0, 0.5, 0.0))
					_cue("mag_in")
				if k > 0.8:
					if not _cues.has("cover_close"):
						bump.kick(Vector3.ZERO, Vector3(0, -0.9, 0.0))
						rec_rot.kick(Vector3.ZERO, Vector3(-1.2, 0, 0.3))
					_cue("cover_close")
				if k > 0.9:
					if not _cues.has("rack"):
						rec_rot.kick(Vector3.ZERO, Vector3(-0.6, 0, -0.9))
					_cue("rack")
			"bow":
				var draw := seg(k, 0.16, 0.5)
				bow_t = maxf(bow_t, draw) if k > 0.16 else bow_t
				bow_v = 0.0
				var nock := Vector3(0, 0, (Viewmodels.BOW_NOCK_COCKED - Viewmodels.BOW_NOCK_REST) * bow_t)
				var on_string := rack_grip.translated(nock)
				var fetch := mag_grip.translated(Vector3(-0.12, -0.2, 0.12))
				lhx = trk(k, [[0.0, lh_rest], [0.15, rack_grip], [0.16, rack_grip], [0.5, rack_grip.translated(Vector3(0, 0, Viewmodels.BOW_NOCK_COCKED - Viewmodels.BOW_NOCK_REST))], [0.54, on_string], [0.66, fetch], [0.8, mag_grip], [0.84, mag_grip], [1.0, lh_rest]])
				var arrow := gun.get_node_or_null("Arrow") as Node3D
				if arrow != null:
					arrow.visible = k > 0.66
					arrow.position = (lhx * mag_grip.affine_inverse()).origin if k < 0.8 else Vector3.ZERO
				if k > 0.17:
					_cue("bow_draw")
				if k > 0.5:
					if not _cues.has("bow_latch"):
						bump.kick(Vector3.ZERO, Vector3(0, 0.3, 0.3))
					_cue("bow_latch")
				if k > 0.8:
					_cue("mag_in")
	else:
		# a reload that ended or was cut short: ease the hand and the magazine back from where they were
		if _settle < 1.0:
			_settle = minf(1.0, _settle + delta / (0.12 if style == "shell" else 0.16))
			var w := smooth(_settle)
			lhx = _lh_hold.interpolate_with(lhx, w)
			magx = _mag_hold.interpolate_with(magx, w)
		if lhp != null and lhp.visible:
			lhp.visible = false
			lh.visible = true
		if style == "revolver":
			var drum2 := gun.get_node_or_null("Drum") as Node3D
			if drum2 != null:
				drum2.rotation = drum2.rotation.lerp(Vector3.ZERO, 1.0 - exp(-20.0 * delta))
		if style == "belt":
			var cover2 := gun.get_node_or_null("Cover") as Node3D
			if cover2 != null:
				cover2.rotation = cover2.rotation.lerp(Vector3.ZERO, 1.0 - exp(-20.0 * delta))
		if mag != null and mag.get_meta("reload_only", false):
			# a shell that never went in stays in the hand until the hand is back on the pump
			if style == "shell" and _mag_hold_vis and _settle < 1.0:
				mag.visible = true
				magx = _mag_hold.interpolate_with(lhx * mag_grip.affine_inverse(), smooth(_settle))
			else:
				mag.visible = false
				_shell_held = false

	# crossbow string + loaded bolt follow the ammo state when not mid-reload
	if style == "bow":
		if act != "reload":
			_bow_loose = maxf(0.0, _bow_loose - delta)
			var want := 1.0 if ammo > 0 and _bow_loose <= 0.0 else 0.0
			if want < 0.5:
				bow_v += (-bow_t * 900.0 - bow_v * 14.0) * delta
				bow_t = clampf(bow_t + bow_v * delta, -0.06, 1.0)
			else:
				bow_t = _approach(bow_t, 1.0, 7.0, delta)
				bow_v = 0.0
			var arrow2 := gun.get_node_or_null("Arrow") as Node3D
			if arrow2 != null:
				arrow2.visible = ammo > 0 and bow_t > 0.92
				arrow2.position = Vector3.ZERO
		Viewmodels.pose_bow(model, bow_t)

	if act == "reload":
		_lh_hold = lhx
		_mag_hold = magx
		_mag_hold_vis = mag != null and mag.visible
		_settle = 0.0
	if cycle_node != null:
		cycle_node.position = cycle_rest + Vector3(0, 0, cycle_dz * cycle_k)
		if model.get_meta("lh_follow", "") != "" and act != "reload":
			lhx.origin += Vector3(0, 0, cycle_dz * cycle_k)
	if lh != null:
		lh.transform = lhx
	if rh != null:
		rh.transform = rhx
	if mag != null:
		mag.transform = magx

# Hand targets that must leave the frame are given in view space (rig units) and turned into the
# gun's frame, so they drop out of the bottom of the screen whatever the reload cant is.
const REV_ELBOW := Vector3(-0.42, -0.36, -0.22)
const MAG_DROP := Vector3(-0.05, -0.24, 0.07)
const SHELL_FETCH := Vector3(-0.04, -0.26, 0.07)

# true when a gun-space hand transform sits below the bottom of the frame
func _hand_hidden(hx: Transform3D) -> bool:
	var g := model.transform * (gun.transform if gun != null else Transform3D.IDENTITY)
	var p := g * hx.origin
	return p.z < 0.0 and p.y < p.z * 0.6

func _to_gun(v: Vector3) -> Vector3:
	var b := model.transform.basis.orthonormalized()
	if gun != null:
		b = b * gun.transform.basis
	return b.inverse() * v

# ---------------- reload poses ----------------
func _reload_pose(k: float) -> Transform3D:
	# a moderate cant: the well / port turns toward the eye while the muzzle stays near the crosshair
	var base := xf(model.get_meta("reload_pos", Vector3(-0.03, 0.025, 0.02)), model.get_meta("reload_rot", Vector3(0.14, 0.17, -0.5)))
	if String(model.get_meta("reload", "")) == "revolver":
		# open and cant, tip up to dump the empties, tip down and away to take the loader, close
		var cant := xf(Vector3(-0.05, 0.04, -0.03), Vector3(0.18, 0.22, -0.75))
		var up := xf(Vector3(-0.045, 0.065, -0.02), Vector3(0.52, 0.18, -0.45))
		var down := xf(Vector3(-0.02, 0.035, -0.04), Vector3(0.4, 0.15, -0.85))
		return trk(k, [[0.04, base], [0.12, cant], [0.2, up], [0.32, up], [0.42, down], [0.7, down], [0.8, cant]])
	return base

# ---------------- melee ----------------
# Poses are absolute in rig space: origin = the gripping hand, the weapon points down its -Z.
# Visible area at depth d is about |x| < 0.95 d, |y| < 0.53 d.
const SLASH := {
	"rest": [Vector3(0.16, -0.13, -0.32), Vector3(0.65, 0.45, -0.35)],
	"wind": [Vector3(0.17, 0.03, -0.3), Vector3(1.35, -0.45, -0.85)],
	"hit": [Vector3(-0.04, -0.08, -0.42), Vector3(0.15, 1.25, 0.9)],
	"follow": [Vector3(-0.2, -0.15, -0.34), Vector3(-0.4, 1.7, 1.3)],
	"wind2": [Vector3(-0.1, -0.01, -0.36), Vector3(1.3, 1.4, 0.8)],
	"hit2": [Vector3(0.12, -0.06, -0.44), Vector3(0.1, -1.2, -0.9)],
	"follow2": [Vector3(0.26, -0.16, -0.3), Vector3(-0.3, -1.6, -1.2)],
}
const CHOP := {
	"rest": [Vector3(0.17, -0.16, -0.3), Vector3(0.95, 0.35, -0.25)],
	"wind": [Vector3(0.1, 0.05, -0.24), Vector3(1.9, 0.1, -0.1)],
	# over the top: the hand drives up and forward so the head comes down through the top of the view
	"mid": [Vector3(0.08, 0.1, -0.42), Vector3(0.8, 0.2, -0.28)],
	# contact with the head below the eye line, haft angled down into the target (never end-on)
	"hit": [Vector3(0.03, -0.12, -0.46), Vector3(-0.38, 0.08, 0.06)],
	"follow": [Vector3(0.0, -0.2, -0.38), Vector3(-0.8, 0.05, 0.08)],
}
const JAB := {
	"rest": [Vector3(0.15, -0.12, -0.32), Vector3(0.3, 0.25, -0.1)],
	"wind": [Vector3(0.18, -0.13, -0.21), Vector3(0.45, 0.32, -0.45)],
	"hit": [Vector3(0.06, -0.07, -0.48), Vector3(-0.3, 0.4, 0.6)],
	"follow": [Vector3(0.08, -0.08, -0.42), Vector3(-0.2, 0.42, 0.62)],
	"wind2": [Vector3(0.13, -0.15, -0.2), Vector3(0.4, 0.5, 0.2)],
	"hit2": [Vector3(-0.03, -0.03, -0.5), Vector3(0.05, 0.25, -0.35)],
	"follow2": [Vector3(-0.02, -0.05, -0.46), Vector3(0.1, 0.3, -0.4)],
}

func _melee_style() -> String:
	var id := String(model.get_meta("melee_id", String(model.name).trim_prefix("VM_melee_")))
	if id in ["axe", "sledge"]:
		return "chop"
	if id in ["fists", "knife", "rot_fists"]:
		return "jab"
	return "slash"

func _mp(table: Dictionary, key: String) -> Transform3D:
	var e: Array = table[key]
	return xf(e[0], e[1])

func _melee_pose(act: String, k: float, st: Dictionary) -> Transform3D:
	var style := _melee_style()
	var table: Dictionary = CHOP if style == "chop" else (JAB if style == "jab" else SLASH)
	var rest := _mp(table, "rest")
	var carry := rest.translated(Vector3(-0.04, -0.07, 0.05))
	carry.basis = carry.basis * Basis.from_euler(Vector3(-0.35, 0.55, -0.3))
	rest = rest.interpolate_with(carry, smooth(s_sprint))
	if act != "melee":
		return rest
	var ms: Dictionary = st.get("melee", {})
	var ha := clampf(float(ms.get("hit_at", 0.4)), 0.2, 0.8)
	var back := swing_side < 0.0 and table.has("wind2")
	var wind := _mp(table, "wind2" if back else "wind")
	var hit := _mp(table, "hit2" if back else "hit")
	var follow := _mp(table, "follow2" if back else "follow")
	# wind-up eases in, the strike accelerates into contact, the follow-through bleeds off, then recover
	var sf := clampf(0.05 / maxf(0.01, float(ms.get("time", 0.5)) * ha), 0.5 if style == "chop" else 0.38, 0.85)
	var w_end := ha * (1.0 - sf)
	if k < w_end:
		return rest.interpolate_with(wind, smooth(k / w_end))
	if k < ha:
		var w := (k - w_end) / (ha - w_end)
		if table.has("mid") and not back:
			# a curved stroke (wind -> mid -> hit as one quadratic arc), accelerating into contact
			var u := w * (0.45 + 0.55 * w)
			var mid := _mp(table, "mid")
			return wind.interpolate_with(mid, u).interpolate_with(mid.interpolate_with(hit, u), u)
		return wind.interpolate_with(hit, w * w)
	var f_end := ha + (1.0 - ha) * 0.32
	if k < f_end:
		var w2 := (k - ha) / (f_end - ha)
		return hit.interpolate_with(follow, 1.0 - (1.0 - w2) * (1.0 - w2))
	var back_to := rest
	if st.get("stow", false) and k > 0.75:
		# a quick melee from a gun: start putting the weapon away before the gun comes back up
		var stowed := rest.translated(Vector3(0.03, -0.3, 0.06))
		stowed.basis = stowed.basis * Basis.from_euler(Vector3(-0.9, 0.2, 0.5))
		back_to = rest.interpolate_with(stowed, smooth((k - 0.75) / 0.25))
	return follow.interpolate_with(back_to, smooth((k - f_end) / (1.0 - f_end)))

func begin_melee() -> void:
	swing_side = -swing_side

# ---------------- healing: bandage wrap and injection ----------------
# The left forearm is presented in view space; the right hand works on it.
const HEAL_WRIST := Vector3(0.0, -0.135, -0.4)
const HEAL_ELBOW := Vector3(-0.3, -0.33, -0.2)

static func _frame(y: Vector3, z_hint: Vector3) -> Basis:
	var yy := y.normalized()
	var zz := (z_hint - yy * z_hint.dot(yy)).normalized()
	return Basis(yy.cross(zz), yy, zz)

func _heal_axis() -> Vector3:
	return (HEAL_ELBOW - HEAL_WRIST).normalized()

# left hand presented as a fist, forearm along the heal axis; `inner` turns the inner arm up
func _lh_present(k: float, inner := false) -> Transform3D:
	var a := _heal_axis()
	var b := _frame(Vector3.UP.cross(a), a)
	if inner:
		b = Basis(a, -1.2) * b
	var shown := Transform3D(b, HEAL_WRIST - a * 0.03)
	var hidden := shown.translated(Vector3(-0.08, -0.26, 0.08))
	return trk(k, [[0.0, hidden], [0.16, shown], [0.88, shown], [1.0, hidden]])

func _use_style() -> String:
	return String(model.get_meta("use_style", "")) if model != null else ""

func _use_root(k: float, rest: Transform3D) -> Transform3D:
	var a := _heal_axis()
	var u := (Vector3.UP - a * Vector3.UP.dot(a)).normalized()
	var v := a.cross(u)
	var c := HEAL_WRIST + a * 0.065
	if _use_style() == "wrap":
		var turns := 3.0
		var w := clampf((k - 0.2) / 0.6, 0.0, 1.0)
		var th := w * turns * TAU
		var r := 0.062
		var orbit := Transform3D(Basis(a, th) * _frame(a, Vector3.BACK), c + (u * cos(th) + v * sin(th)) * r)
		var start := Transform3D(_frame(a, Vector3.BACK), c + u * r)
		return trk(k, [[0.0, rest], [0.18, start], [0.2, orbit], [0.8, orbit], [0.9, rest.translated(Vector3(0.03, 0.02, 0.0))], [1.0, rest]]) if k < 0.2 or k > 0.8 else orbit
	if _use_style() == "inject":
		var site := c + a * 0.03 + u * 0.034
		var nd := -(u * 0.1 + Vector3(0.07, 0.0, 0.035)).normalized()
		var aimed := Transform3D(_frame(nd, Vector3.BACK), site - nd * 0.112)
		var inn := aimed.translated(nd * 0.012)
		return trk(k, [[0.0, rest], [0.2, aimed.translated(-nd * 0.05)], [0.3, aimed], [0.36, inn], [0.72, inn], [0.8, aimed.translated(-nd * 0.04)], [1.0, rest]])
	return rest

func _use_parts(act: String, k: float) -> void:
	var style := _use_style()
	var lhn := model.get_node_or_null("LH") as Node3D
	if style == "" or lhn == null:
		return
	var using := act == "use"
	lhn.visible = using
	var arm := lhn.get_node_or_null("Arm") as Node3D
	if arm != null:
		arm.set_meta("elbow", HEAL_ELBOW)
	if not using:
		return
	var lhv := _lh_present(k, style == "inject")
	lhn.transform = model.transform.affine_inverse() * lhv
	if style == "wrap":
		var shown := 0
		if k > 0.24:
			shown = clampi(int((k - 0.24) / 0.11) + 1, 0, 5)
		for i in 5:
			var wr := arm.get_node_or_null("Wrap%d" % i) as Node3D if arm != null else null
			if wr != null:
				wr.visible = i < shown
		var strip := model.get_node_or_null("Strip") as Node3D
		if strip != null:
			var winding := k > 0.2 and k < 0.82
			strip.visible = winding
			if winding:
				var a := _heal_axis()
				var u := (Vector3.UP - a * Vector3.UP.dot(a)).normalized()
				var v := a.cross(u)
				var th := clampf((k - 0.2) / 0.6, 0.0, 1.0) * 3.0 * TAU
				var c := HEAL_WRIST + a * 0.065
				var p0 := model.transform * Vector3.ZERO
				var p1 := c + (u * cos(th - 0.9) + v * sin(th - 0.9)) * 0.037
				var d := p1 - p0
				var z := d.normalized()
				var x := a.cross(z).normalized()
				var y := z.cross(x)
				var sv := Transform3D(Basis(x * 0.0016, y * 0.032, z * d.length()), p0 + d * 0.5)
				strip.transform = model.transform.affine_inverse() * sv
	elif style == "inject":
		var push := seg(k, 0.4, 0.68)
		var pl := model.get_node_or_null("Plunger") as Node3D
		if pl != null:
			pl.position = Vector3(0, 0.044 * push, 0)
		var dose := model.get_node_or_null("Dose") as Node3D
		if dose != null:
			dose.scale = Vector3(1.0, maxf(0.02, 1.0 - push), 1.0)

# ---------------- throwables / consumables ----------------
func _item_pose(act: String, k: float) -> Transform3D:
	var rest := xf(Vector3(0.14, -0.12, -0.3), Vector3(0.25, 0.3, -0.1))
	var carry := rest.translated(Vector3(-0.03, -0.06, 0.04))
	carry.basis = carry.basis * Basis.from_euler(Vector3(-0.3, 0.4, -0.2))
	rest = rest.interpolate_with(carry, smooth(s_sprint))
	if act == "throw":
		var back := xf(Vector3(0.15, 0.03, -0.26), Vector3(1.0, -0.3, -0.6))
		var release := xf(Vector3(0.04, 0.03, -0.46), Vector3(-0.3, 0.1, 0.1))
		var gone := xf(Vector3(-0.08, -0.22, -0.36), Vector3(-1.0, 0.2, 0.3))
		if k < 0.44:
			return trk(k, [[0.0, rest], [0.36, back], [0.44, back]])
		# one ease-out along a curve through the release point: fastest as the grenade leaves
		var w := clampf((k - 0.44) / 0.56, 0.0, 1.0)
		w = 1.0 - (1.0 - w) * (1.0 - w)
		var p := back.origin * (1.0 - w) * (1.0 - w) + release.origin * 2.0 * (1.0 - w) * w + gone.origin * w * w
		var qa := back.basis.get_rotation_quaternion().slerp(release.basis.get_rotation_quaternion(), w)
		var qb := release.basis.get_rotation_quaternion().slerp(gone.basis.get_rotation_quaternion(), w)
		return Transform3D(Basis(qa.slerp(qb, w)), p)
	if act == "use" and _use_style() != "":
		return _use_root(k, rest)
	if act == "use":
		var up := xf(Vector3(0.03, -0.08, -0.3), Vector3(0.4, 0.8, 0.3))
		var work := up.translated(Vector3(0.0, sin(k * PI * 6.0) * 0.012, cos(k * PI * 6.0) * 0.008))
		work.basis = work.basis * Basis.from_euler(Vector3(sin(k * PI * 6.0) * 0.1, 0, cos(k * PI * 3.0) * 0.12))
		return trk(k, [[0.0, rest], [0.14, up], [0.15, work], [0.86, work], [0.87, up], [1.0, rest]])
	return rest

# ---------------- melee swing smear ----------------
func _trail(delta: float, act: String, k: float, st: Dictionary) -> void:
	if _trail_mi == null:
		_trail_mesh = ImmediateMesh.new()
		_trail_mi = MeshInstance3D.new()
		_trail_mi.mesh = _trail_mesh
		_trail_mi.material_override = Viewmodels.trail_mat()
		(_trail_mi.material_override as ShaderMaterial).set_shader_parameter("col", Color(0.55, 0.5, 0.42, 1.0))
		_trail_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_trail_mi.extra_cull_margin = 64.0
		_trail_mi.layers = Viewmodels.VM_LAYER
		add_child(_trail_mi)
	for p in _trail_pts:
		p[2] += delta
	while not _trail_pts.is_empty() and float(_trail_pts[0][2]) > 0.06:
		_trail_pts.pop_front()
	var swing := model.get_node_or_null("Swing") as Node3D if model != null else null
	if mode == "melee" and act == "melee" and swing != null and model.has_meta("trail"):
		var ha := clampf(float(st.get("melee", {}).get("hit_at", 0.4)), 0.2, 0.8)
		if k > ha * 0.7 and k < ha + (1.0 - ha) * 0.3:
			var ext: Vector2 = model.get_meta("trail")
			var to_rig := global_transform.affine_inverse() * swing.global_transform
			_trail_pts.append([to_rig * Vector3(0, 0, -ext.x), to_rig * Vector3(0, 0, -ext.y), 0.0])
	_trail_mesh.clear_surfaces()
	if _trail_pts.size() < 2:
		return
	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for p in _trail_pts:
		var a := 1.0 - float(p[2]) / 0.06
		_trail_mesh.surface_set_color(Color(1, 1, 1, a * a * 0.14))
		_trail_mesh.surface_set_uv(Vector2(a, 0.0))
		_trail_mesh.surface_add_vertex(p[0])
		_trail_mesh.surface_set_color(Color(1, 1, 1, a * a * 0.14))
		_trail_mesh.surface_set_uv(Vector2(a, 1.0))
		_trail_mesh.surface_add_vertex(p[1])
	_trail_mesh.surface_end()

# ---------------- dangling rags and tags ----------------
func _dangles(delta: float, vel: Vector3) -> void:
	if _dangle.is_empty():
		return
	var root_p := model.position
	var rv := (root_p - _prev_root) / maxf(delta, 0.0001)
	_prev_root = root_p
	var acc := (rv - _prev_vel) / maxf(delta, 0.0001) * 0.06 + (vel - move_s.x) * 0.5
	_prev_vel = rv
	acc = acc.limit_length(60.0)
	for d in _dangle:
		var n := d.node as Node3D
		if not is_instance_valid(n):
			continue
		var a: Vector2 = d.a
		var v: Vector2 = d.v
		var w := 9.8 / maxf(0.03, float(d.len))
		var t := delta
		while t > 0.0:
			var h := minf(t, SUB)
			v += (Vector2(-acc.z, acc.x) * 0.35 - a * w - v * 3.2) * h
			a += v * h
			t -= h
		a = a.limit_length(1.3)
		d.a = a
		d.v = v
		var rest: Vector3 = d.rest
		# keep the strip hanging toward the ground whatever the gun is doing
		var up_local := (model.basis.inverse() * Vector3.UP)
		n.rotation = rest + Vector3(a.x - up_local.z * 0.9, 0.0, a.y + up_local.x * 0.9)
