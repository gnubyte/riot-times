extends Node3D
# DEV ONLY: the monster behaviour arena. A flat yard with a wall, crates, a wreck-sized block and a
# fire; the real Player driven by a script; monsters of chosen kinds at chosen ranges; a fixed
# observer camera; a text overlay and a log line twice a second; screenshot strips.
# Run (Git Bash), from the project folder or a snapshot of it:
#   RT_LAB_KINDS=walker RT_LAB_RANGE=12 RT_LAB_SCRIPT="stand:3,crouch:0:-3,shot:close" \
#     Godot_console.exe --path . --resolution 1280x720 res://scenes/BrainLab.tscn
#
# The yard: the survivor starts at (0, 10) facing -Z (north). Monster i spawns at
# (RT_LAB_X[i], 10 - RT_LAB_RANGE[i]). The wall runs x 5..11 at z 4 ("hide" goes behind it, at
# (8, 5.6)); crates at (-5, 2); a block at (-9, -4); the fire at (-4, 9).
#
#   RT_LAB_KINDS=walker,walker     kinds, in order (index 0, 1, ...)
#   RT_LAB_RANGE=12,16             metres north of the survivor's start, per monster (default 12)
#   RT_LAB_X=0,3                   metres east, per monster (default 0)
#   RT_LAB_FACE=toward|away|left|right, per monster (default toward the survivor)
#   RT_LAB_OPTS="idle=feed,idle=dead"   spawn options per monster, k=v joined by & (walker: idle=
#                                  wander|stand|feed|dead; any: dormant=1, hp_mul=2, leash=..)
#   RT_LAB_LEVEL=1                 monster level
#   RT_LAB_ENCOUNTER=<name>[:<level>]   instead of RT_LAB_KINDS: one of the Director's compositions
#                                  (Director.ENCOUNTERS: feeding_pack, hunting_pair, brute_door, roadblock,
#                                  ...), cast RT_LAB_RANGE north at RT_LAB_X, facing RT_LAB_ENC_YAW (rad,
#                                  default side-on); its members are monsters 0..n-1 in cast order
#   RT_LAB_TIME=13                 hour of day (22 = night)
#   RT_LAB_GOD=1                   the survivor takes no damage (default 1; 0 to see bites land)
#   RT_LAB_CAM=wide|close|top|fp   observer camera (close follows monster 0; fp = the survivor's eyes)
#   RT_LAB_OUT=<dir>               where PNGs go;  RT_LAB_SHOT_EVERY=<s> a strip frame every s seconds
#   RT_LAB_QUIT=<s>                quit after s seconds even if the script is still going (default 60)
#   RT_LAB_LABELS=0                no RT_DEBUG_BRAIN labels over the monsters (default on)
#   RT_LAB_SCRIPT=step,step,...    what the survivor does, in order:
#       stand:<s>  wait:<s>        stand (or just wait, keeping whatever stance) for s seconds
#       crouchstill:<s>            crouch and stay still
#       walk:<x>:<z>  crouch:<x>:<z>  sprint:<x>:<z>     go to a spot standing / crouch-walking / sprinting
#       hide                       crouch-walk behind the wall and stay crouched there
#       tp:<x>:<z>                 teleport
#       face:<x>:<z>  lookaway     turn to a spot / turn the back on monster 0
#       aim:<s>                    aim down sights at monster 0 for s seconds
#       reload                     empty most of the magazine and reload (waits for it)
#       shoot:<n>[:head|leg]       fire n aimed rounds at the nearest monster
#       melee                      swing (a shove when held)
#       light                      toggle the flashlight
#       hit:<i>:<dmg>[:leg|head]   damage monster i as if the survivor had shot it there
#       kill:<i>                   kill monster i
#       noise:<r>                  a survivor noise of radius r where they stand
#       until:<stage>:<timeout>[:<i>]   wait until monster i (default 0) is in a stage, or a behaviour word
#       held:<timeout>             wait until something has hold of the survivor
#       shot:<tag>                 save a named screenshot now
# The log: "LAB ..." twice a second, "LABSTEP ..." at each step, "BRAIN ..." on every stage change.

const START := Vector3(0, 0.3, 10)
const HIDE := Vector3(8, 0.3, 5.6)

var player: Player = null
var mons: Array = []
var cam: Camera3D = null
var cam_mode := "wide"
var out_dir := ""
var overlay: Label = null
var proxy: Node3D = null
var steps: PackedStringArray
var step_i := -1
var step_name := ""
var t := 0.0
var shot_n := 0
var _log_t := 0.0
var _strip_t := 0.0
var _strip_every := 0.0
var _move_to := Vector3.INF
var _move_mode := ""
var _aim_at: Monster = null
var home := false                 # (read by Journey when a kill pays out)
var zone_name := ""

func _ready() -> void:
	AudioServer.set_bus_mute(0, true)
	InputSetup.setup()
	add_to_group("world_root")
	out_dir = OS.get_environment("RT_LAB_OUT")
	if out_dir == "":
		out_dir = "user://brainlab"
	DirAccess.make_dir_recursive_absolute(out_dir)
	cam_mode = _env("RT_LAB_CAM", "wide")
	_strip_every = _env("RT_LAB_SHOT_EVERY", "0").to_float()
	if _env("RT_LAB_LABELS", "1") != "0":
		Monster.dbg_brain = true
	_build_yard()
	GameData.start_new("Lab Rat", "drifter", {})
	GameData.world["time"] = _env("RT_LAB_TIME", "13").to_float()
	GameData._god = _env("RT_LAB_GOD", "1") != "0"
	player = Player.new()
	add_child(player)
	player._autosave_t = 1.0e9      # the arena never writes a save
	player.teleport(START, 0.0)
	_build_proxy()
	cam = Camera3D.new()
	cam.fov = 50.0
	add_child(cam)
	if cam_mode != "fp":
		cam.current = true
		player.view_root.visible = false
	_place_cam()
	var layer := CanvasLayer.new()
	add_child(layer)
	overlay = Label.new()
	overlay.position = Vector2(12, 8)
	overlay.add_theme_font_size_override("font_size", 16)
	overlay.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	overlay.add_theme_constant_override("outline_size", 5)
	layer.add_child(overlay)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_spawn_monsters()
	steps = _env("RT_LAB_SCRIPT", "stand:8").split(",", false)
	_run()

func _env(k: String, d: String) -> String:
	var v := OS.get_environment(k)
	return v if v != "" else d

# ---- the world a Player and a Monster expect ----
func spawn_monster(kind: String, pos: Vector3, level := -1, opts := {}) -> Monster:
	var m := Monster.new()
	m.setup(kind, pos, maxi(1, level), opts)
	add_child(m)
	Director.dress(m, opts)
	return m

func nearest_loot(_pos: Vector3, _fwd: Vector3, _r: float) -> Object:
	return null

func fishing_spot(_from: Vector3, _fwd: Vector3) -> Vector3:
	return Vector3.INF

func zone_at(_p: Vector3) -> String:
	return "lab"

func _box(size: Vector3, pos: Vector3, col: Color, layer := 2) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = layer
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.95
	mi.material_override = mat
	b.add_child(mi)
	add_child(b)
	b.position = pos
	return b

func _build_yard() -> void:
	var night := _env("RT_LAB_TIME", "13").to_float() >= 20.0 or _env("RT_LAB_TIME", "13").to_float() < 6.0
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.06, 0.09) if night else Color(0.55, 0.6, 0.62)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.35, 0.42, 0.6) if night else Color(0.6, 0.62, 0.62)
	env.ambient_light_energy = 0.35 if night else 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-52.0), deg_to_rad(215.0), 0)
	sun.light_energy = 0.12 if night else 1.2
	sun.light_color = Color(0.6, 0.7, 1.0) if night else Color(1.0, 0.95, 0.86)
	sun.shadow_enabled = true
	add_child(sun)
	_box(Vector3(90, 1, 90), Vector3(0, -0.5, 0), Color(0.36, 0.33, 0.28), 1)
	# a grid of faint lines every 5 m so distances read in the strips
	for i in range(-8, 9):
		var a := _box(Vector3(0.05, 0.02, 80), Vector3(i * 5.0, 0.0, 0), Color(0.3, 0.27, 0.23), 0)
		(a.get_child(0) as CollisionShape3D).disabled = true
		var b := _box(Vector3(80, 0.02, 0.05), Vector3(0, 0.0, i * 5.0), Color(0.3, 0.27, 0.23), 0)
		(b.get_child(0) as CollisionShape3D).disabled = true
	_box(Vector3(6.0, 2.6, 0.4), Vector3(8, 1.3, 4), Color(0.5, 0.46, 0.4))            # the wall
	_box(Vector3(1.1, 1.1, 1.1), Vector3(-5, 0.55, 2), Color(0.45, 0.36, 0.22))       # crates
	_box(Vector3(1.1, 1.1, 1.1), Vector3(-6.2, 0.55, 2.1), Color(0.42, 0.34, 0.2))
	_box(Vector3(4.2, 1.4, 1.9), Vector3(-9, 0.7, -4), Color(0.3, 0.33, 0.36))        # a wreck-sized block
	if _env("RT_LAB_FIRE", "1") != "0":
		var fire := Node3D.new()
		fire.add_to_group("fires")
		add_child(fire)
		fire.position = Vector3(-4, 0, 9)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.55, 0.2)
		l.omni_range = 9.0
		l.light_energy = 2.5
		l.position.y = 0.8
		fire.add_child(l)
		var fm := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.05
		cm.bottom_radius = 0.35
		cm.height = 0.9
		fm.mesh = cm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 0.5, 0.1)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.45, 0.1)
		mat.emission_energy_multiplier = 3.0
		fm.material_override = mat
		fm.position.y = 0.45
		fire.add_child(fm)

# A stand-in body where the survivor is, so the strips show their place, facing and stance.
func _build_proxy() -> void:
	proxy = Node3D.new()
	add_child(proxy)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.15, 0.5, 1.0)
	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.3
	cm.height = 1.75
	body.mesh = cm
	body.material_override = mat
	body.position.y = 0.875
	body.name = "Body"
	proxy.add_child(body)
	var nose := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.1, 0.1, 0.7)
	nose.mesh = bm
	var m2 := StandardMaterial3D.new()
	m2.albedo_color = Color(1.0, 0.95, 0.3)
	nose.material_override = m2
	nose.position = Vector3(0, 1.4, -0.5)
	nose.name = "Nose"
	proxy.add_child(nose)
	proxy.visible = cam_mode != "fp"

func _spawn_monsters() -> void:
	var kinds := _env("RT_LAB_KINDS", "walker").split(",", false)
	var ranges := _env("RT_LAB_RANGE", "12").split(",", false)
	var xs := _env("RT_LAB_X", "0").split(",", false)
	var enc := _env("RT_LAB_ENCOUNTER", "")
	if enc != "":
		# one of the Director's compositions instead of a list of kinds: its cast becomes monsters 0..n-1
		var tok := enc.split(":")
		var at := Vector3(float(xs[0]), 0.0, START.z - float(ranges[0]))
		mons = Director.enc_spawn(self, tok[0], at, _env("RT_LAB_ENC_YAW", "1.5708").to_float(), tok[1].to_int() if tok.size() > 1 else _env("RT_LAB_LEVEL", "1").to_int(), {"props": true})
		for i in mons.size():
			var em: Monster = mons[i]
			print("LABSPAWN %d %s at (%.1f, %.1f) role=%s of %s" % [i, em.kind, em.global_position.x, em.global_position.z, Director.role_of(em), tok[0]])
		return
	var faces := _env("RT_LAB_FACE", "toward").split(",", false)
	var optl := _env("RT_LAB_OPTS", "").split(",", true)
	var lvl := _env("RT_LAB_LEVEL", "1").to_int()
	for i in kinds.size():
		var r := float(ranges[mini(i, ranges.size() - 1)])
		var x := float(xs[i]) if i < xs.size() else float(i) * 2.5
		var opts := {"leash": 80.0}
		if i < optl.size() and optl[i] != "":
			for kv in optl[i].split("&", false):
				var sp := kv.split("=")
				if sp.size() == 2:
					opts[sp[0]] = sp[1].to_float() if sp[1].is_valid_float() else sp[1]
		var pos := Vector3(x, 0.3, START.z - r)
		var m := spawn_monster(kinds[i], pos, lvl, opts)
		var face := faces[mini(i, faces.size() - 1)]
		var to := START - pos
		var yaw := atan2(-to.x, -to.z)
		match face:
			"away": yaw += PI
			"left": yaw += PI * 0.5
			"right": yaw -= PI * 0.5
		m.rotation.y = yaw
		mons.append(m)
		print("LABSPAWN %d %s at (%.1f, %.1f) range %.1f brain=%s opts=%s" % [i, kinds[i], pos.x, pos.z, r, "yes" if m.brain != null else "legacy", str(opts)])

func _mon(i: int) -> Monster:
	if i < 0 or i >= mons.size() or not is_instance_valid(mons[i]) or (mons[i] as Monster).dead:
		return null
	return mons[i]

func _nearest() -> Monster:
	var best: Monster = null
	var bd := INF
	for i in mons.size():
		var m := _mon(i)
		if m != null and m.global_position.distance_to(player.global_position) < bd:
			bd = m.global_position.distance_to(player.global_position)
			best = m
	return best

func _place_cam() -> void:
	match cam_mode:
		"top":
			cam.position = Vector3(0, 30, 2.0)
			cam.look_at(Vector3(0, 0, 1.9), Vector3(0, 0, -1))
		"wide":
			cam.position = Vector3(13, 9, 17)
			cam.look_at(Vector3(0, 0.8, 3))
		"close":
			pass
		"fp":
			pass

func _process(delta: float) -> void:
	if player == null:
		return
	t += delta
	proxy.global_position = player.global_position
	proxy.rotation.y = player.rotation.y
	var k := player.eye_h / Player.EYE_STAND
	(proxy.get_node("Body") as Node3D).scale.y = k
	(proxy.get_node("Body") as Node3D).position.y = 0.875 * k
	(proxy.get_node("Nose") as Node3D).position.y = 1.4 * k
	if cam_mode == "close":
		var m0 := _mon(0)
		var c := m0.global_position if m0 != null else player.global_position
		var mid := (c + player.global_position) * 0.5 if c.distance_to(player.global_position) < 8.0 else c
		# off to the side of the line between them, so neither hides the other
		var along := c - player.global_position
		along.y = 0.0
		var side := Vector3(-along.z, 0, along.x).normalized() if along.length() > 0.3 else Vector3(1, 0, 0)
		cam.position = cam.position.lerp(mid + side * 6.0 - along.normalized() * 1.5 + Vector3(0, 2.4, 0), 1.0 if t < 0.5 else 1.0 - exp(-4.0 * delta))
		cam.look_at(mid + Vector3(0, 0.9, 0))
	_log_t -= delta
	if _log_t <= 0.0:
		_log_t = 0.5
		_status(true)
	else:
		_status(false)
	if _strip_every > 0.0:
		_strip_t -= delta
		if _strip_t <= 0.0:
			_strip_t = _strip_every
			_shot("strip_%03d" % shot_n)

func _status(log: bool) -> void:
	var pp := player.global_position
	var sp := Vector2(player.velocity.x, player.velocity.z).length()
	var head := "t=%.1f  step=%s  survivor (%.1f, %.1f) %s%s spd=%.1f hp=%.0f%s%s" % [t, step_name, pp.x, pp.z, player.stance, " SPRINT" if player.sprinting else "", sp, GameData.hp, " ADS" if player.ads_t > 0.5 else "", " reload" if player.act == "reload" else ""]
	if player.held != null:
		head += "  HELD: " + player.interact_text
	var lines := [head]
	for i in mons.size():
		var m := _mon(i)
		if m == null:
			lines.append("#%d dead" % i)
			continue
		lines.append("#%d %s d=%.1f %s [%s] state=%s aw=%.2f hp=%.0f%% %s%s%s" % [i, m.kind, m.global_position.distance_to(pp), m.stage.to_upper(), m.behaviour, m.state, m.awareness, m.hp_frac() * 100.0, "sees " if m.sees_target else "", ("known %.1fs " % m.known_age()) if m.known_pos != Vector3.INF else "", "DESPERATE" if m.desperate else ""])
	overlay.text = "\n".join(lines)
	if log:
		print("LAB " + "  |  ".join(lines))

func _shot(tag: String) -> void:
	shot_n += 1
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var p := "%s/%s.png" % [out_dir, tag]
	img.save_png(p)

# ---- driving the survivor ----
func _physics_process(_delta: float) -> void:
	if player == null or player.dead:
		return
	if _aim_at != null and is_instance_valid(_aim_at) and not _aim_at.dead:
		_look(_aim_at.aim_point(false))
	if _move_to == Vector3.INF:
		return
	var pp := player.global_position
	var to := _move_to - pp
	to.y = 0.0
	if to.length() < 0.5:
		_stop()
		return
	if _aim_at == null:
		player.look_at_yaw(_move_to)
		player.pitch = 0.0
		Input.action_press("move_forward")
	else:
		# keep looking at the monster while moving: strafe / back-pedal toward the spot
		var loc := to.normalized() * player.global_transform.basis
		for a in ["move_forward", "move_back", "move_left", "move_right"]:
			Input.action_release(a)
		if loc.z < -0.3: Input.action_press("move_forward")
		if loc.z > 0.3: Input.action_press("move_back")
		if loc.x < -0.3: Input.action_press("move_left")
		if loc.x > 0.3: Input.action_press("move_right")
	if _move_mode == "sprint":
		Input.action_press("sprint")
	elif _move_mode == "crouch" and player.stance != "crouch":
		player._set_stance("crouch")

func _stop() -> void:
	_move_to = Vector3.INF
	for a in ["move_forward", "move_back", "move_left", "move_right", "sprint"]:
		Input.action_release(a)

func _look(p: Vector3) -> void:
	player.look_at_yaw(p)
	var d := p - player.cam.global_position
	player.pitch = clampf(atan2(d.y, Vector2(d.x, d.z).length()), -1.4, 1.4)

func _go(mode: String, to: Vector3, timeout := 30.0) -> void:
	if mode != "crouch" and player.stance == "crouch":
		player._set_stance("stand")
	_move_mode = mode
	_move_to = to
	var t0 := t
	while _move_to != Vector3.INF and t - t0 < timeout and not player.dead:
		await get_tree().physics_frame
	_stop()

func _wait(s: float) -> void:
	var t0 := t
	while t - t0 < s:
		await get_tree().physics_frame

func _run() -> void:
	var quit_at := _env("RT_LAB_QUIT", "60").to_float()
	get_tree().create_timer(quit_at).timeout.connect(_finish)
	for i in steps.size():
		step_i = i
		step_name = steps[i]
		var a := steps[i].split(":")
		print("LABSTEP %d %s  t=%.1f" % [i, steps[i], t])
		match a[0]:
			"stand":
				if player.stance == "crouch":
					player._set_stance("stand")
				await _wait(float(a[1]))
			"wait":
				await _wait(float(a[1]))
			"crouchstill":
				player._set_stance("crouch")
				await _wait(float(a[1]))
			"walk", "crouch", "sprint":
				await _go(a[0], Vector3(float(a[1]), 0.3, float(a[2])))
			"hide":
				await _go("crouch", HIDE)
				player._set_stance("crouch")
			"tp":
				player.teleport(Vector3(float(a[1]), 0.3, float(a[2])), player.rotation.y)
			"face":
				_look(Vector3(float(a[1]), 1.4, float(a[2])))
			"lookaway":
				var m0 := _mon(0)
				if m0 != null:
					var away := player.global_position * 2.0 - m0.global_position
					_look(Vector3(away.x, 1.4, away.z))
			"aim":
				_aim_at = _mon(0)
				Input.action_press("ads")
				await _wait(float(a[1]))
				Input.action_release("ads")
				_aim_at = null
			"reload":
				player.winst["ammo"] = 1
				player._end_act()
				player._try_reload()
				await _wait(0.2)
				while player.act == "reload":
					await get_tree().physics_frame
			"shoot":
				for n in int(a[1]):
					var m := _nearest()
					if m == null:
						break
					var part := a[2] if a.size() > 2 else "body"
					var at := m.aim_point(part == "head")
					if part == "leg":
						at = m.global_position + Vector3(0, 0.35 * float(m.def.scale), 0)
					_look(at)
					await get_tree().physics_frame
					await get_tree().physics_frame
					player.fire_cd = 0.0
					player.recoil = Vector2.ZERO
					if int(player.winst.get("ammo", 0)) <= 0:
						player.winst["ammo"] = player._mag_size()
					player._shoot()
					await _wait(0.25)
			"melee":
				var mm := _nearest()
				if mm != null:
					_look(mm.aim_point(false))
				player._start_melee()
				await _wait(0.6)
			"light":
				player.toggle_flashlight()
			"hit":
				var hm := _mon(int(a[1]))
				if hm != null:
					var part2 := a[3] if a.size() > 3 else "body"
					var hp2 := hm.aim_point(part2 == "head")
					if part2 == "leg":
						hp2 = hm.global_position + Vector3(0, 0.35 * float(hm.def.scale), 0)
					hm.take_hit({"dmg": float(a[2]), "pos": hp2, "dir": (hm.global_position - player.global_position).normalized(), "source": "player", "attacker": player, "head_mul": 1.5})
			"kill":
				var km := _mon(int(a[1]))
				if km != null:
					km.take_hit({"dmg": 99999.0, "pos": km.aim_point(false), "dir": Vector3.FORWARD, "source": "player", "attacker": player})
			"noise":
				Hearing.emit_noise(player.global_position, float(a[1]), "player", true)
			"until":
				var t0 := t
				var idx := int(a[3]) if a.size() > 3 else 0
				while t - t0 < float(a[2]):
					var um := _mon(idx)
					if um == null or um.stage == a[1] or um.behaviour.contains(a[1]):
						break
					await get_tree().physics_frame
				print("LABUNTIL %s after %.1fs" % [a[1], t - t0])
			"held":
				var t1 := t
				while t - t1 < float(a[1]) and player.held == null:
					await get_tree().physics_frame
				print("LABHELD %s after %.1fs" % ["yes" if player.held != null else "no", t - t1])
			"shot":
				_status(true)
				await _shot(a[1])
			_:
				print("LAB unknown step: ", steps[i])
	step_name = "(done)"
	await _wait(0.3)
	_finish()

func _finish() -> void:
	_status(true)
	print("LAB DONE t=%.1f" % t)
	_stop()
	get_tree().quit()
