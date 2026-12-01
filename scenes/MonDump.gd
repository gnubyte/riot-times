extends Node3D
# DEV ONLY (temporary, monsters worker) - pose sheets of creature bodies without building the world.
#   RT_MON=walker,runner,...   kinds across the sheet
#   RT_MON_OUT=<dir>           where the PNGs go
#   RT_MON_ROWS=idle,walk,run,turn,chase,aim,wind,strike,hit,stagger,dead   one PNG per mode
#   RT_MON_VIEW=front|side|back|close
#   RT_MON_SEQ=<mode>:<n>:<dt>  instead: n frames, dt apart, of one mode (animation strip)
#   RT_MON_VAR=0,3,...         pin each kind's body variant (same order as RT_MON)
#   RT_MON_DEATH=back|face|side|twist   pin the death pose of the dead row
#   RT_MON_POSE=crawl,feed,...  instead of rows: one PNG per named pose from the brain pose library
#                               (MonsterBodies.POSES / POSES_QUAD; "all" = every one)
#   RT_MON_POSE_MOVE=1          ...while walking (crawl, crouch, limp, charge are gaits)
#   RT_MON_POSE_HUNT=1          ...while hunting the dummy in front of it

var kinds: PackedStringArray
var out_dir := ""
var view := "front"
var cam: Camera3D
var mons: Array = []
var mode := "idle"

func _ready() -> void:
	AudioServer.set_bus_mute(0, true)
	kinds = OS.get_environment("RT_MON").split(",", false)
	if kinds.is_empty():
		kinds = PackedStringArray(["walker"])
	out_dir = OS.get_environment("RT_MON_OUT")
	if out_dir == "":
		out_dir = "user://mondump"
	DirAccess.make_dir_recursive_absolute(out_dir)
	Monster.force_death = OS.get_environment("RT_MON_DEATH")   # back|face|side|twist
	if OS.get_environment("RT_MON_VIEW") != "":
		view = OS.get_environment("RT_MON_VIEW")
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.42, 0.43, 0.4)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.58, 0.6)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	if OS.get_environment("RT_MON_GLOW") == "1":
		# the game's own post stack, to catch anything that only blows up with it on
		env.glow_enabled = true
		env.glow_intensity = 0.38
		env.glow_hdr_threshold = 1.25
		env.glow_hdr_scale = 1.6
		env.glow_hdr_luminance_cap = 3.0
		env.ssr_enabled = true
		env.ssil_enabled = true
		env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-48.0), deg_to_rad(205.0), 0)
	sun.light_energy = 1.25
	sun.light_color = Color(1.0, 0.94, 0.84)
	sun.shadow_enabled = true
	add_child(sun)
	var floor_b := StaticBody3D.new()
	floor_b.collision_layer = 1
	var fs := CollisionShape3D.new()
	var fb := BoxShape3D.new()
	fb.size = Vector3(200, 1, 200)
	fs.shape = fb
	fs.position.y = -0.5
	floor_b.add_child(fs)
	var fm := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(200, 200)
	fm.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.29, 0.26)
	mat.roughness = 1.0
	fm.material_override = mat
	floor_b.add_child(fm)
	add_child(floor_b)
	cam = Camera3D.new()
	cam.fov = 30.0
	cam.current = true
	add_child(cam)
	await get_tree().process_frame
	var seq := OS.get_environment("RT_MON_SEQ")
	if seq != "":
		var sp := seq.split(":")
		mode = sp[0]
		_spawn()
		for i in int(sp[1]):
			await get_tree().create_timer(float(sp[2])).timeout
			await _shot("%s_%02d" % [mode, i])
	elif OS.get_environment("RT_MON_POSE") != "":
		var names := OS.get_environment("RT_MON_POSE").split(",", false)
		if names.size() == 1 and names[0] == "all":
			names = PackedStringArray(MonsterBodies.POSES_QUAD if Monster.DEFS[kinds[0]].body in ["boar", "deer"] else MonsterBodies.POSES)
		for pn in names:
			mode = "pose:" + pn
			_spawn()
			await get_tree().create_timer(1.3).timeout
			await _shot("pose_" + pn)
			_clear()
			await get_tree().process_frame
	else:
		var rows := OS.get_environment("RT_MON_ROWS")
		if rows == "":
			rows = "idle,chase,wind"
		for r in rows.split(",", false):
			mode = r
			_spawn()
			await get_tree().create_timer(1.6 if mode != "dead" else 2.6).timeout
			await _shot(mode)
			_clear()
			await get_tree().process_frame
	print("MONDUMP DONE")
	get_tree().quit()

func _clear() -> void:
	for e in mons:
		if is_instance_valid(e[0]):
			(e[0] as Node).queue_free()
		if is_instance_valid(e[1]):
			(e[1] as Node).queue_free()
	mons.clear()
	for c in get_children():
		if c is RigidBody3D:
			c.queue_free()

func _spawn() -> void:
	var maxs := 1.0
	for k in kinds:
		if Monster.DEFS.has(k):
			maxs = maxf(maxs, float(Monster.DEFS[k].scale))
	var gap := 1.25 * maxs + 0.25
	if view == "close":
		gap = 0.9 * maxs
	elif view == "face":
		gap = 0.5 * maxs
	var yaw := 0.45
	match view:
		"side": yaw = PI * 0.5
		"back": yaw = PI - 0.5
		"close": yaw = 0.3
		"face": yaw = 0.22
	if OS.get_environment("RT_MON_YAW") != "":
		yaw = float(OS.get_environment("RT_MON_YAW"))
	var vars := OS.get_environment("RT_MON_VAR").split(",", false)
	for i in kinds.size():
		MonsterBodies.force_variant = int(vars[i]) if i < vars.size() else -1
		var m := Monster.new()
		var pos := Vector3((i - (kinds.size() - 1) * 0.5) * gap, 0.0, 0.0)
		m.setup(kinds[i], pos, 1, {})
		add_child(m)
		m.set_physics_process(false)
		m.rotation.y = yaw            # models face -Z; the camera sits on -Z looking back
		m.state = "wander"
		var dummy := Node3D.new()
		add_child(dummy)
		dummy.global_position = pos + (-m.global_transform.basis.z) * 2.4 * float(m.def.scale)
		mons.append([m, dummy, -1])
	MonsterBodies.force_variant = -1
	var h := 1.95 * maxs
	var w := kinds.size() * gap
	var d := maxf(h * 0.6 / 0.268, w * 0.5 / 0.476 + 0.5)
	var look := Vector3(0, h * 0.5, 0)
	if view == "close":
		d = maxf(h * 0.28 / 0.268, w * 0.5 / 0.476)
		look = Vector3(0, h * 0.74, 0)
	elif view == "face":
		# heads only: find where they actually are once the rest pose has settled
		var hy := 0.0
		for e in mons:
			hy = maxf(hy, (e[0] as Monster).aim_point(true).y)
		d = maxf(0.16 * maxs / 0.268, w * 0.5 / 0.476)
		look = Vector3(0, hy - 0.02 * maxs, 0)
		cam.position = look + Vector3(0, 0.03, -d)
		cam.look_at(look)
		return
	if mode == "dead":
		look = Vector3(0, h * 0.25, 0)
	cam.position = look + Vector3(0, h * 0.12, -d)
	cam.look_at(look)

func _process(_delta: float) -> void:
	for e in mons:
		if not is_instance_valid(e[0]):
			continue
		var m: Monster = e[0]
		if m.dead:
			continue
		var fwd := -m.global_transform.basis.z
		if mode.begins_with("pose:"):
			m.set_pose(mode.substr(5))
			m.velocity = fwd * maxf(0.8, float(m.def.walk)) if OS.get_environment("RT_MON_POSE_MOVE") == "1" else Vector3.ZERO
			if OS.get_environment("RT_MON_POSE_HUNT") == "1":
				m.state = "chase"
				m.target = e[1]
				m.sees_target = true
			continue
		match mode:
			"idle":
				m.velocity = Vector3.ZERO
			"turn":
				# turning on the spot: the feet should shuffle round, not skate
				m.velocity = Vector3.ZERO
				m.rotation.y += _delta * 1.8
			"walk":
				m.velocity = fwd * maxf(0.8, float(m.def.walk))
			"run":
				m.velocity = fwd * float(m.def.run)
			"chase":
				m.state = "chase"
				m.target = e[1]
				m.velocity = fwd * float(m.def.run) * 0.7
			"aim":
				m.state = "chase"
				m.target = e[1]
				m.velocity = Vector3.ZERO
			"wind":
				m.state = "chase"
				m.target = e[1]
				m.velocity = Vector3.ZERO
				m.windup = maxf(0.22, float(m.def.rate) * 0.32) * 0.3
				m.windup_kind = _special(m)
			"strike":
				m.state = "chase"
				m.target = e[1]
				m.velocity = Vector3.ZERO
				m.windup = 0.0
				m._atk_t = 0.1
				m._atk_kind = "melee"
			"stagger":
				m.velocity = Vector3.ZERO
				m.stagger = 0.5
				m._fl = Vector3(0.35, 0.15, -0.2)
			"hit":
				# rounds from the camera: head, chest, left leg, right shoulder, in turn
				m.velocity = Vector3.ZERO
				var n := int(m._idle_t / 0.45)
				if n != int(e[2]):
					e[2] = n
					var s := float(m.def.scale)
					var b := m.global_transform.basis
					var spots := [m.aim_point(true), m.aim_point(false), m.global_position + b.x * -0.1 * s + Vector3.UP * 0.45 * s, m.global_position + b.x * 0.2 * s + Vector3.UP * 1.35 * s]
					var hp: Vector3 = spots[n % 4]
					m._hit_react((hp - cam.global_position).normalized(), 0.8, hp)
					m.flash_t = 0.07
			"dead":
				if m._idle_t > 0.4:
					m._die({"dir": (fwd if (e[1] as Node3D).get_index() % 2 == 0 else -fwd), "force": 3.0, "no_boom": true}, false)

func _special(m: Monster) -> String:
	if OS.get_environment("RT_MON_MELEE") == "1":
		return "melee"
	if m.def.get("screamer", false): return "scream"
	if m.def.get("bloater", false): return "pop"
	if m.kind == "goliath": return "slam"
	if m.def.get("eye_beam", false): return "beam"
	if m.def.get("bomber", false): return "boom"
	if m.def.get("mech", false): return "stomp"
	return "melee"

func _shot(tag: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var p := "%s/%s_%s.png" % [out_dir, view, tag]
	img.save_png(p)
	print("MONDUMP ", p)
