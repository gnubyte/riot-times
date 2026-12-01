extends Node
# DEV ONLY — weapon art preview. Renders every first-person weapon to PNG sheets
# without building the world: a side profile, the hip view and the aimed view,
# plus animation strips once a ViewRig is driving the model.
#
#   Godot_v4.7.2-stable_win64_console.exe --path . res://scenes/GunDump.tscn
#   RT_GUN_OUT=<dir>   output folder (default user://gundump)
#   RT_GUN_IDS=ar,smg  which weapons (default: all guns)
#   RT_GUN_VIEW=side,fp,ads,anim:reload,anim:fire,...   which sheets (default side,fp)
#   RT_GUN_RARITY=3  RT_GUN_PERKS=hushed
# Never shipped (excluded from export).

const GUNS := ["pistol", "revolver", "smg", "ar", "shotgun", "dmr", "sniper", "lmg", "crossbow"]
const MELEE := ["fists", "knife", "machete", "wrench", "bat", "axe", "sledge", "claws", "vamp_claws", "rot_fists"]
const ITEMS := ["frag", "molotov", "noisemaker", "bandage", "syringe"]
const SIZE := Vector2i(1600, 900)

var out_dir := "user://gundump"
var vp: SubViewport
var cam: Camera3D
var stage: Node3D
var rig_root: Node3D
var env: Environment
var cover_on := false             # RT_GUN_COVER=1: print how much of each hip frame hides under the HUD ammo can

func _ready() -> void:
	if OS.get_environment("RT_GUN_OUT") != "":
		out_dir = OS.get_environment("RT_GUN_OUT")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var ids: Array = GUNS.duplicate()
	if OS.get_environment("RT_GUN_IDS") != "":
		ids = Array(OS.get_environment("RT_GUN_IDS").split(","))
	var views: Array = ["side", "fp"]
	if OS.get_environment("RT_GUN_VIEW") != "":
		views = Array(OS.get_environment("RT_GUN_VIEW").split(","))
	_build_stage()
	if OS.get_environment("RT_GUN_BENCH") != "":
		await _bench(ids)
		_clear()
		Viewmodels.release()
		get_tree().quit()
		return
	if views.has("sheet") or views.has("adssheet"):
		# first-person contact sheets: four weapons per image
		for v in views:
			if v != "sheet" and v != "adssheet":
				continue
			for c in range(0, ids.size(), 4):
				await _sheet(ids.slice(c, c + 4), v == "adssheet", c / 4)
		views.erase("sheet")
		views.erase("adssheet")
	for id in ids:
		for v in views:
			if String(v).begins_with("anim:"):
				await _anim(String(id), String(v).substr(5))
			else:
				await _render(String(id), String(v))
	print("GUNDUMP DONE")
	_clear()
	Viewmodels.release()
	get_tree().quit()

func _entry(id: String) -> Dictionary:
	var e := {"id": id, "rarity": OS.get_environment("RT_GUN_RARITY").to_int(), "level": 1, "ammo": 5, "uid": 7}
	if OS.get_environment("RT_GUN_PERKS") != "":
		e["perks"] = Array(OS.get_environment("RT_GUN_PERKS").split(","))
	return e

func _model(id: String) -> Node3D:
	var m: Node3D
	if GUNS.has(id):
		m = Viewmodels.build(_entry(id))
	elif MELEE.has(id):
		m = Viewmodels.build_melee(_entry(id))
	else:
		m = Viewmodels.build_item(id)
	# RT_GUN_HIDE=LH,Gun/RH: hide parts to inspect what is behind them
	if OS.get_environment("RT_GUN_HIDE") != "":
		for p in OS.get_environment("RT_GUN_HIDE").split(","):
			var n := m.get_node_or_null(p if p.contains("/") else "Gun/" + p) as Node3D
			if n != null:
				n.visible = false
	return m

func _build_stage() -> void:
	vp = SubViewport.new()
	vp.size = SIZE
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	cover_on = OS.get_environment("RT_GUN_COVER") != ""
	var we := WorldEnvironment.new()
	env = Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.45, 0.47, 0.42)
	sm.sky_horizon_color = Color(0.72, 0.68, 0.55)
	sm.ground_bottom_color = Color(0.18, 0.16, 0.13)
	sm.ground_horizon_color = Color(0.5, 0.46, 0.38)
	sky.sky_material = sm
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -35, 0)
	sun.light_energy = 1.5
	sun.light_color = Color(1.0, 0.93, 0.82)
	sun.shadow_enabled = true
	vp.add_child(sun)
	stage = Node3D.new()
	vp.add_child(stage)
	# a floor and a far wall so first-person shots have something behind the gun
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	floor_mi.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.3, 0.27, 0.22)
	fm.roughness = 0.95
	floor_mi.material_override = fm
	floor_mi.position = Vector3(0, -1.62, 0)
	stage.add_child(floor_mi)
	var wall := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(30, 8, 1)
	wall.mesh = bm
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.36, 0.33, 0.29)
	wm.roughness = 0.9
	wall.material_override = wm
	wall.position = Vector3(0, 2.0, -16)
	stage.add_child(wall)
	cam = Camera3D.new()
	cam.near = 0.02
	cam.far = 200.0
	vp.add_child(cam)
	cam.current = true
	rig_root = Node3D.new()
	cam.add_child(rig_root)

func _clear() -> void:
	for c in rig_root.get_children():
		c.queue_free()
	for c in stage.get_children():
		if c.is_in_group("gd_model"):
			c.queue_free()

func _snap() -> Image:
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return vp.get_texture().get_image()

# Share of the weapon + hands that sits under the HUD ammo can (bottom-right, x >= 1174 and
# y >= 700 of 1600x900): renders the frame again on a transparent background and counts pixels.
func _cover(tag: String) -> void:
	var hidden: Array = []
	for c in stage.get_children():
		if (c as Node3D).visible and not c.is_in_group("gd_model"):
			hidden.append(c)
			(c as Node3D).visible = false
	var bg := env.background_mode
	env.background_mode = Environment.BG_CLEAR_COLOR
	vp.transparent_bg = true
	var img: Image = await _snap()
	vp.transparent_bg = false
	env.background_mode = bg
	for c in hidden:
		(c as Node3D).visible = true
	img.convert(Image.FORMAT_RGBA8)
	img.resize(SIZE.x / 2, SIZE.y / 2, Image.INTERPOLATE_NEAREST)
	var w := img.get_width()
	var h := img.get_height()
	var data := img.get_data()
	var total := 0
	var under := 0
	var low := 0
	for y in h:
		var row := y * w * 4
		for x in w:
			if data[row + x * 4 + 3] > 24:
				total += 1
				if x >= 587 and y >= 350:
					under += 1
				if y >= 350:
					low += 1
	print("GUNCOVER %s under_can=%.1f%% below_can_top=%.1f%% px=%d" % [tag, 100.0 * under / maxf(1.0, total), 100.0 * low / maxf(1.0, total), total])

func _save(img: Image, name: String) -> void:
	var p := "%s/%s.png" % [out_dir, name]
	img.save_png(p)
	print("gundump ", ProjectSettings.globalize_path(p))

func _sheet(ids: Array, ads: bool, n: int) -> void:
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.fov = 80.0
	cam.global_transform = Transform3D(Basis(), Vector3.ZERO)
	rig_root.scale = Vector3.ONE * 0.35
	var sheet := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	for i in ids.size():
		_clear()
		await get_tree().process_frame
		var m := _model(String(ids[i]))
		rig_root.add_child(m)
		m.position = m.get_meta("hip", Vector3(0.17, -0.15, -0.36))
		m.rotation = m.get_meta("hip_rot", Vector3.ZERO)
		var sight := m.get_node_or_null("Gun/Sight") as Node3D
		if ads and sight != null:
			m.rotation = Vector3.ZERO
			m.position = -sight.position + Vector3(0, 0, -float(m.get_meta("ads_dist", 0.2)))
		Viewmodels.aim_arms(m, m.transform)
		var img: Image = await _snap()
		img.convert(Image.FORMAT_RGBA8)
		img.resize(SIZE.x / 2, SIZE.y / 2, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(img, Rect2i(0, 0, SIZE.x / 2, SIZE.y / 2), Vector2i((i % 2) * SIZE.x / 2, (i / 2) * SIZE.y / 2))
	_save(sheet, "%s_%d" % ["ads" if ads else "fp", n])

# CPU cost of one ViewRig tick per weapon (prints usec/tick).
func _bench(ids: Array) -> void:
	for path in ["res://scripts/Player.gd", "res://scripts/Main.gd", "res://scripts/ViewRig.gd", "res://scripts/Viewmodels.gd", "res://scripts/SFX.gd",
			"res://scripts/Vehicle.gd", "res://scripts/Throwable.gd", "res://scripts/Projectile.gd", "res://scripts/Combat.gd"]:
		var sc: Script = load(path)
		print("GUNLOAD %s %s" % [path, "ok" if sc != null and sc.can_instantiate() else "FAILED"])
	for id in ids:
		var b0 := Time.get_ticks_usec()
		var first := _model(String(id))
		var b1 := Time.get_ticks_usec()
		var again := _model(String(id))
		var b2 := Time.get_ticks_usec()
		var e3 := _entry(String(id))
		e3["rarity"] = 3
		var other: Node3D = Viewmodels.build(e3) if GUNS.has(id) else (Viewmodels.build_melee(e3) if MELEE.has(id) else Viewmodels.build_item(String(id)))
		var b3 := Time.get_ticks_usec()
		print("GUNBUILD %s first=%.1fms instance=%.2fms new_rarity=%.1fms meshes=%d" % [id, (b1 - b0) / 1000.0, (b2 - b1) / 1000.0, (b3 - b2) / 1000.0, again.find_children("*", "MeshInstance3D", true, false).size()])
		other.free()
		first.free()
		again.free()
		_clear()
		await get_tree().process_frame
		rig_root.scale = Vector3.ONE
		var rig := ViewRig.new()
		rig.scale = Vector3.ONE * 0.35
		rig_root.add_child(rig)
		rig.set_model(_model(String(id)), "gun" if GUNS.has(id) else "melee", true)
		var n := 2000
		var t0 := Time.get_ticks_usec()
		for i in n:
			var st := _anim_state("walk", i / 144.0, 1.0, 5)
			st["look"] = Vector2(sin(i * 0.1) * 0.01, cos(i * 0.07) * 0.006)
			rig.tick(1.0 / 144.0, st)
		var us := float(Time.get_ticks_usec() - t0) / n
		var t1 := Time.get_ticks_usec()
		for i in n:
			var st2 := _anim_state("reload", i / 144.0, 2.0, 0)
			rig.tick(1.0 / 144.0, st2)
		var us2 := float(Time.get_ticks_usec() - t1) / n
		print("GUNBENCH %s walk=%.1fus reload=%.1fus meshes=%d" % [id, us, us2, rig.find_children("*", "MeshInstance3D", true, false).size()])

# 3x3 strip of one action played through a real ViewRig at 120 Hz.
# seq: fire | cycle | reload | reload_empty | ads | sprint | walk | swap | melee | melee2 | throw | use | idle
func _anim(id: String, seq: String) -> void:
	_clear()
	await get_tree().process_frame
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.fov = 80.0
	cam.global_transform = Transform3D(Basis(), Vector3.ZERO)
	rig_root.scale = Vector3.ONE
	var rig := ViewRig.new()
	rig.scale = Vector3.ONE * 0.35
	rig_root.add_child(rig)
	var e := _entry(id)
	var is_gun := GUNS.has(id)
	var mode := "gun" if is_gun else ("melee" if MELEE.has(id) else "item")
	rig.set_model(_model(id), mode, true)
	var ws: Dictionary = ItemDB.weapon_stats(e) if is_gun else {}
	var ms: Dictionary = ItemDB.melee_stats(e) if MELEE.has(id) else {}
	var dur := 0.6
	match seq:
		"reload": dur = float(ws.get("reload", 1.0)) + (0.25 if ws.get("shell_reload", false) else 0.0)
		"reload_empty": dur = float(ws.get("reload_empty", ws.get("reload", 1.0)))
		"fire": dur = 0.45
		"cycle": dur = 60.0 / float(ws.get("rpm", 60.0))
		"ads": dur = float(ws.get("ads_time", 0.2)) * 1.6
		"sprint", "walk": dur = 0.9
		"swap": dur = float(ws.get("swap", 0.35))
		"melee", "melee2": dur = float(ms.get("time", 0.5))
		"throw": dur = 0.5
		"use": dur = 1.2
	if seq == "melee2":
		rig.begin_melee()
	var dt := 1.0 / 120.0
	if id == "crossbow" and seq.begins_with("reload"):
		for i in 40:
			rig.tick(dt, _anim_state("idle", 0.0, 1.0, 0))
	var frames := 9
	var sheet := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	var t := 0.0
	var fired := 0
	var period := 60.0 / float(ws.get("rpm", 600.0))
	for f in frames:
		var target := dur * float(f) / float(frames - 1)
		while t < target - 0.0001:
			if seq == "fire" or seq == "cycle":
				var want := 1 if (seq == "cycle" or String(ws.get("mode", "")) != "auto") else int(floor(minf(t, 0.3) / period)) + 1
				if t >= 0.02 and fired < want:
					fired += 1
					rig.fire(float(ws.get("kick", 0.5)), 0.0)
			var ammo := 0 if seq == "reload_empty" or (id == "crossbow" and seq.begins_with("reload")) else 5
			var st := _anim_state(seq, t, dur, ammo)
			if seq.begins_with("melee"):
				st["melee"] = ms
				st["data"] = {"id": id}
			if seq == "swap" and t >= dur * 0.45 and t - dt < dur * 0.45:
				rig.set_model(_model(id), mode, false, dur * 0.55)
			rig.tick(dt, st)
			t += dt
		var img: Image = await _snap()
		img.convert(Image.FORMAT_RGBA8)
		img.resize(SIZE.x / 3, SIZE.y / 3, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(img, Rect2i(0, 0, SIZE.x / 3, SIZE.y / 3), Vector2i((f % 3) * SIZE.x / 3, (f / 3) * SIZE.y / 3))
	_save(sheet, "%s_anim_%s" % [id, seq])

func _anim_state(seq: String, t: float, dur: float, ammo: int) -> Dictionary:
	var st := {"ads": 0.0, "sprint": 0.0, "act": "ready", "k": 0.0, "data": {}, "look": Vector2.ZERO, "vel": Vector3.ZERO,
		"on_floor": true, "crouch": false, "bob": 0.0, "bob_amt": 0.0, "cyc": -1.0, "ammo": ammo, "cold": 0.0, "melee": {}, "low": 0.0}
	var k := clampf(t / maxf(dur, 0.001), 0.0, 1.0)
	match seq:
		"reload", "reload_empty":
			st["act"] = "reload"
			st["k"] = k
			st["data"] = {"empty": seq == "reload_empty"}
		"cycle":
			st["cyc"] = k
		"ads":
			st["ads"] = clampf(t / (dur / 1.6), 0.0, 1.0)
		"sprint", "walk":
			var spd := 7.0 if seq == "sprint" else 4.0
			st["sprint"] = clampf(t / 0.2, 0.0, 1.0) if seq == "sprint" else 0.0
			st["bob"] = t * spd * 0.55 * PI
			st["bob_amt"] = clampf(spd / 6.0, 0.0, 1.4)
			st["vel"] = Vector3(0, 0, -spd)
		"swap":
			if k < 0.45:
				st["act"] = "swap_out"
				st["k"] = k / 0.45
			else:
				st["act"] = "swap_in"
				st["k"] = (k - 0.45) / 0.55
		"melee", "melee2":
			st["act"] = "melee"
			st["k"] = k
		"throw":
			st["act"] = "throw"
			st["k"] = k
		"use":
			st["act"] = "use"
			st["k"] = k
	return st

func _render(id: String, view: String) -> void:
	_clear()
	await get_tree().process_frame
	if view == "hands":
		# close orthographic looks at each hand: from the shooter's eye (as at the hip) and from the outside
		Viewmodels.fov_on = false
		var hs := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
		var slot := 0
		for hn in ["RH", "LH"]:
			for k in 2:
				_clear()
				await get_tree().process_frame
				var m := _model(id)
				m.add_to_group("gd_model")
				stage.add_child(m)
				m.position = Vector3(0, 40, 0)
				var h := m.find_child(hn, true, false) as Node3D
				if h == null or not h.visible:
					slot += 1
					continue
				var c := h.global_position + h.global_basis * Vector3(0, 0.005, 0.0)
				cam.projection = Camera3D.PROJECTION_ORTHOGONAL
				cam.size = 0.16
				var sx := 1.0 if hn == "RH" else -1.0
				var d := Vector3(-0.2, 0.35, 0.9) if k == 0 else Vector3(sx, 0.15, 0.1)
				cam.look_at_from_position(c + d.normalized() * 2.0, c, Vector3.UP)
				Viewmodels.aim_arms(m, Transform3D(cam.global_basis, cam.global_position).affine_inverse() * m.global_transform)
				var img: Image = await _snap()
				img.convert(Image.FORMAT_RGBA8)
				img.resize(SIZE.x / 2, SIZE.y / 2, Image.INTERPOLATE_LANCZOS)
				hs.blit_rect(img, Rect2i(0, 0, SIZE.x / 2, SIZE.y / 2), Vector2i((slot % 2) * SIZE.x / 2, (slot / 2) * SIZE.y / 2))
				slot += 1
		Viewmodels.fov_on = true
		_save(hs, "%s_hands" % id)
		return
	if view == "side":
		# two orthographic profiles: the left side the player sees, and a 3/4 from the rear
		Viewmodels.fov_on = false
		var sheet := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
		for k in 2:
			_clear()
			await get_tree().process_frame
			var m := _model(id)
			m.add_to_group("gd_model")
			stage.add_child(m)
			m.position = Vector3(0, 40, 0)
			var mid := Vector3(0, 40.0, -0.16)
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.size = 0.62 if k == 0 else 0.7
			var from := mid + (Vector3(-2, 0.0, 0) if k == 0 else Vector3(-1.3, 0.75, 1.5))
			cam.look_at_from_position(from, mid, Vector3.UP)
			var img: Image = await _snap()
			img.convert(Image.FORMAT_RGBA8)
			var half := Rect2i(0, SIZE.y / 4, SIZE.x, SIZE.y / 2)
			sheet.blit_rect(img, half, Vector2i(0, k * SIZE.y / 2))
		Viewmodels.fov_on = true
		_save(sheet, "%s_side" % id)
		return
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.fov = 80.0
	cam.global_transform = Transform3D(Basis(), Vector3.ZERO)
	rig_root.scale = Vector3.ONE * 0.35
	var m2 := _model(id)
	rig_root.add_child(m2)
	var hip: Vector3 = m2.get_meta("hip", Vector3(0.17, -0.15, -0.36))
	if view == "fp":
		var poses: Array = [[hip, m2.get_meta("hip_rot", Vector3.ZERO)]]
		if OS.get_environment("RT_GUN_HIP") != "":
			# pose candidates: "x,y,z,rx,ry,rz|..." rendered as a 2x2 comparison sheet
			poses.clear()
			for chunk in OS.get_environment("RT_GUN_HIP").split("|"):
				var f := chunk.split_floats(",")
				poses.append([Vector3(f[0], f[1], f[2]), Vector3(f[3], f[4], f[5])])
		if poses.size() == 1:
			m2.position = poses[0][0]
			m2.rotation = poses[0][1]
			Viewmodels.aim_arms(m2, m2.transform)
			_save(await _snap(), "%s_fp" % id)
			if cover_on:
				await _cover(id)
		else:
			var sheet := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
			for i in poses.size():
				m2.position = poses[i][0]
				m2.rotation = poses[i][1]
				Viewmodels.aim_arms(m2, m2.transform)
				if cover_on:
					await _cover("%s#%d" % [id, i])
				var img: Image = await _snap()
				img.convert(Image.FORMAT_RGBA8)
				img.resize(SIZE.x / 2, SIZE.y / 2, Image.INTERPOLATE_LANCZOS)
				sheet.blit_rect(img, Rect2i(0, 0, SIZE.x / 2, SIZE.y / 2), Vector2i((i % 2) * SIZE.x / 2, (i / 2) * SIZE.y / 2))
			_save(sheet, "%s_fp" % id)
	elif view == "ads":
		var sight := m2.get_node_or_null("Gun/Sight") as Node3D
		if sight != null:
			m2.position = -sight.position + Vector3(0, 0, -float(m2.get_meta("ads_dist", 0.2)))
		Viewmodels.aim_arms(m2, m2.transform)
		_save(await _snap(), "%s_ads" % id)
