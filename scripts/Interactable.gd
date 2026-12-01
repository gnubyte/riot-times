extends StaticBody3D
# Things you press [interact] on. Containers roll zone-leveled loot and pop it out
# as physics pickups; Haven stations open their panels; graves give back a dead
# survivor's gear; herbs, notes, beds and campfires do what they say.

class_name Interactable

const CONTAINER_TITLES := {
	"crate": "Supply Crate", "locker": "Locker", "fridge": "Fridge", "dumpster": "Dumpster",
	"car_trunk": "Car Trunk", "weapons": "Weapons Crate", "military": "Military Crate",
	"pharmacy": "Medicine Cabinet", "clothing": "Clothing Rack", "supermarket": "Shelf",
	"register": "Cash Register", "toolbox": "Toolbox", "lab": "Lab Cabinet", "raider": "Scrapjaw Stash",
	"ammo_box": "Ammo Can", "cabin": "Old Chest",
}
const STATIONS := {
	"trader": "Trade with Mags", "workbench": "Use Workbench", "stove": "Cook", "campfire": "Cook at Campfire",
	"bed": "Sleep", "stash": "Open Haven Stash", "board": "Bounty Board",
}

const SLEEP_FROM := 17.5      # the bunk sleeps till morning from this hour on
const NO_GEAR := ["fridge", "register", "supermarket", "pharmacy", "lab", "ammo_box"]      # kinds the pity timer never pays gear into
var kind := "crate"
var level := 1
var zone := ""
var looted := false
var title := ""
var data := {}
var _lid: Node3D = null
var _label: Label3D = null
var _respawn_t := 0.0

func setup(k: String, lvl := 1, opts := {}) -> Interactable:
	kind = k
	level = lvl
	zone = opts.get("zone", "")
	data = opts.get("data", {})
	title = CONTAINER_TITLES.get(k, STATIONS.get(k, k.capitalize()))
	return self

func is_container() -> bool:
	return CONTAINER_TITLES.has(kind)

func _ready() -> void:
	if kind == "grave" and data.get("fetched", false):
		queue_free()      # Mags' runner already brought this one home (Journey.fetch_grave)
		return
	add_to_group("interactable")
	# _process only runs the herb regrow timer (interact() turns it on); ~1000 containers
	# ticking an empty _process every frame cost ~1 ms downtown
	set_process(false)
	collision_layer = 2 | 8
	collision_mask = 0
	var size := _build()
	var keep: Array = []
	if _lid != null:
		keep.append(_lid)
	for m in MonsterBodies.merge_children(self, keep):
		(m as GeometryInstance3D).visibility_range_end = 75.0
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	col.shape = bs
	col.position = Vector3(0, size.y * 0.5, 0)
	add_child(col)
	if kind in ["trader", "workbench", "stove", "bed", "stash", "board", "grave"]:
		_label = Label3D.new()
		_label.text = title if kind != "grave" else "Grave of %s" % data.get("name", "a survivor")
		_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_label.font_size = 30
		_label.outline_size = 8
		_label.modulate = Color(1.0, 0.85, 0.5) if kind != "grave" else Color(0.6, 1.0, 0.7)
		_label.position = Vector3(0, size.y + 0.45, 0)
		_label.visibility_range_end = 14.0
		add_child(_label)

func prompt() -> String:
	if kind == "grave":
		return ("Take the rest of %s's belongings" if data.get("picked", false) else "Recover %s's belongings") % data.get("name", "the dead")
	if kind == "bed":
		var bt := GameData.time_of_day()
		return "Sleep till morning" if (bt >= SLEEP_FROM or bt < 6.0) else "Rest for 3 hours"
	if kind == "herb":
		return "Harvest Silverleaf" if not looted else ""
	if kind == "note":
		return "Read %s" % ItemDB.get_def(data.get("note", "note_mall")).get("name", "note")
	if is_container():
		return ("Search %s" % title) if not looted else "%s (empty)" % title
	return STATIONS.get(kind, title)

func interact(p: Node) -> void:
	if is_container():
		_open_container()
		return
	match kind:
		"grave":
			Journey.event("grave_looted")      # (before the grave empties: the step is still standing)
			_open_grave()
		"herb":
			if looted:
				return
			looted = true
			GameData.add_entry({"id": "silverleaf", "count": 1})
			GameData.progress("silverleaf")
			GameData.add_xp(20)
			SFX.play("pickup", -6.0, 0.8)
			visible = false
			_respawn_t = 600.0
			set_process(true)
		"note":
			var nid: String = data.get("note", "note_mall")
			if GameData.count_item(nid) == 0:
				GameData.add_entry({"id": nid, "count": 1})
				if nid != "note_g9":
					Journey.event(nid)
				if nid == "note_g9":
					GameData.progress("note_g9")
					GameData.add_xp(250)
			GameData.banner(ItemDB.get_def(nid).name, ItemDB.get_def(nid).desc, Color(0.9, 0.85, 0.7))
		"bed":
			_sleep()
		_:
			var hud = get_tree().get_first_node_in_group("hud")
			if hud != null:
				hud.open_station(kind, self)
				Journey.event("use_" + kind)

func _process(delta: float) -> void:
	if kind == "herb" and looted:
		_respawn_t -= delta
		if _respawn_t <= 0.0:
			looted = false
			visible = true
			set_process(false)

func _open_container() -> void:
	if looted:
		GameData.game_message("Already picked clean.", Color(0.7, 0.7, 0.7))
		return
	looted = true
	var luck := float(GameData.derived().luck) + (0.15 if GameData.is_night() else 0.0)
	var items := ItemDB.roll_container(kind, level, luck, GameData.owned_ammo_types())
	GameData.stats["looted"] = int(GameData.stats.get("looted", 0)) + 1
	# the rising floor: every container counts towards the next guaranteed Uncommon and Rare, and
	# one that could plausibly hold gear (not a fridge or a till) pays it out
	var pity: Dictionary = GameData.stats.get("pity", {})
	items.append_array(ItemDB.pity_roll(pity, items, level, luck, not (kind in NO_GEAR)))
	GameData.stats["pity"] = pity
	# the Rot: a medicine cabinet opened by an infected survivor who has no shot always holds one
	if kind in ["pharmacy", "lab"] and GameData.curse == "rot" and not GameData.turned and GameData.count_item("antiviral") == 0:
		var has_shot := false
		for ie: Dictionary in items:
			has_shot = has_shot or String(ie.get("id", "")) == "antiviral"
		if not has_shot:
			items.append({"id": "antiviral", "count": 1})
	# something sure in it on top of the roll (the mini-mart's meat, water and scrap)
	for be in data.get("bonus", []):
		items.append((be as Dictionary).duplicate())
	if zone == "mall":
		GameData.progress("loot_mall")
	# the roads and the side jobs count every crate, and some count where or when it was opened
	Journey.event("loot")
	if GameData.is_night():
		Journey.event("loot_night")
	var wr := get_tree().get_first_node_in_group("world_root")
	if wr != null and wr.has_method("zone_at"):
		var zz := String(wr.call("zone_at", global_position))
		if zz != "mall":
			Journey.event("loot_" + zz)
	# Day One's "search the mini-mart" counts only what is inside the mart, not the roadside
	if zone == "gas":
		if wr != null and wr.has_method("mart_search"):
			wr.call("mart_search", items)
		Journey.event("loot_gas")
	SFX.play_3d("open", global_position, -4.0, randf_range(0.9, 1.1), 20.0)
	Hearing.emit_noise(global_position, 6.0, "player", true)
	if items.is_empty():
		GameData.game_message("Nothing useful. The wasteland gives nothing today.", Color(0.7, 0.7, 0.7))
	_pop(items)
	if _lid != null:
		var t := create_tween()
		t.tween_property(_lid, "rotation:x", -1.4, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for c in get_children():
		if c is MeshInstance3D and c != _lid:
			var mi := c as MeshInstance3D
			if mi.material_override is StandardMaterial3D:
				var m := (mi.material_override as StandardMaterial3D).duplicate() as StandardMaterial3D
				m.albedo_color = m.albedo_color.darkened(0.35)
				mi.material_override = m
			elif mi.material_override is ShaderMaterial:
				var sm := (mi.material_override as ShaderMaterial).duplicate() as ShaderMaterial
				var tc: Variant = sm.get_shader_parameter("tint")
				sm.set_shader_parameter("tint", (tc as Color).darkened(0.35) if tc is Color else Color(0.65, 0.65, 0.65))
				mi.material_override = sm
	GameData.add_xp(4)

func _pop(items: Array) -> void:
	var parent := get_parent()
	var up := global_position + Vector3(0, 1.0, 0)
	var fwd := -global_transform.basis.z
	var i := 0
	for e in items:
		var lp := LootPickup.new()
		lp.entry = e
		parent.add_child(lp)
		lp.global_position = up + Vector3(randf_range(-0.2, 0.2), i * 0.12, randf_range(-0.2, 0.2))
		lp.linear_velocity = fwd * randf_range(1.2, 2.4) + Vector3(randf_range(-1.2, 1.2), randf_range(2.5, 4.0), randf_range(-1.2, 1.2))
		lp.angular_velocity = Vector3(randf_range(-4, 4), randf_range(-4, 4), randf_range(-4, 4))
		i += 1

# A grave hands over what the survivor can use and carry, best first, instead of throwing a whole
# second kit on the ground (the next survivor already has the starter rifle, and a pack 50 kg over
# its limit walks at half speed). The first time: the shards, then everything that fits except
# gear that is no better than what is worn. What stays, stays on the body: come back for it
# (the second time takes anything that fits) or have Mags haul it to the stash. Inside Haven's
# walls the rest goes straight to the stash.
func _open_grave() -> void:
	var who := String(data.get("name", "The dead"))
	var sh := int(data.get("shards", 0))
	if sh > 0:
		GameData.add_entry({"id": "shards", "count": sh})
		data["shards"] = 0
	var again: bool = data.get("picked", false)
	var items: Array = (data.get("items", []) as Array).duplicate(true)
	var scored: Array = []
	for it: Dictionary in items:
		var id := String(it.get("id", ""))
		if not ItemDB.exists(id):
			continue
		var w := maxf(0.02, ItemDB.weight_of(it))
		var sc := float(ItemDB.value_of(it)) * (1.0 if ItemDB.is_unique(id) else float(int(it.get("count", 1)))) / w
		var gear := ItemDB.is_unique(id)
		if gear and GameData.is_upgrade(it):
			sc += 100000.0
		elif GameData.is_live_ammo(id):
			sc += 50000.0
		elif ItemDB.item_type(id) in ["med", "cure"]:
			sc += 20000.0
		scored.append([sc, it, gear])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
	var d := GameData.derived()
	var budget := float(d.carry) - float(d.weight)
	var took := 0
	var took_kg := 0.0
	var left: Array = []
	for row: Array in scored:
		var it: Dictionary = row[1]
		var id := String(it.id)
		var w := ItemDB.weight_of(it)
		if bool(row[2]):
			if (again or GameData.is_upgrade(it)) and w <= budget + 0.001:
				GameData.add_entry(it)
				budget -= w
				took += 1
				took_kg += w
			else:
				left.append(it)
			continue
		var n := int(it.get("count", 1))
		var unit := w / maxf(1.0, float(n))
		var fit := n if w <= budget + 0.001 else (int(floor(budget / unit)) if unit > 0.0 else n)
		fit = clampi(fit, 0, n)
		if fit > 0:
			GameData.add_entry({"id": id, "count": fit}, true)
			budget -= unit * fit
			took += 1
			took_kg += unit * fit
		if fit < n:
			left.append({"id": id, "count": n - fit})
	var wr := get_tree().get_first_node_in_group("world_root")
	var at_home: bool = World.in_walls(global_position)
	if at_home and not left.is_empty():
		var stash: Array = GameData.world.get("stash", [])
		for it: Dictionary in left:
			Journey.stash_add(stash, it)
		GameData.world["stash"] = stash
	var sub := "%s's gear is yours now." % who
	if not left.is_empty():
		sub = "Took %d thing%s (%.0f kg). %d left on the body: too heavy, or no better than yours. Come back for it, or have Mags haul it to the stash." % [took, "" if took == 1 else "s", took_kg, left.size()]
		if at_home:
			sub = "Took %d thing%s (%.0f kg). The other %d went into the Haven stash." % [took, "" if took == 1 else "s", took_kg, left.size()]
	GameData.banner("REMEMBERED", sub, Color(0.6, 1.0, 0.7))
	SFX.play("quest", -6.0, 0.8)
	if left.is_empty() or at_home:
		GameData.remove_grave(int(data.get("gid", -1)))
		GameData.save_world()
		queue_free()
		return
	# the grave stays, holding what was left (data is the entry in GameData.world.graves)
	data["items"] = left
	data["picked"] = true
	if _label != null:
		_label.text = "What is left of %s" % who
	GameData.save_world()
	if wr != null:
		GameData.journey_changed.emit()

func _sleep() -> void:
	var p := get_tree().get_first_node_in_group("player") as Player
	var world := get_tree().get_first_node_in_group("world_root")
	var director := get_tree().get_first_node_in_group("director")
	if director != null and director.call("hostiles_near", global_position, 30.0) > 0:
		GameData.game_message("You can't sleep with the dead this close.", Color(1, 0.5, 0.4))
		return
	# a siege is not something you sleep through: from the evening warning until it breaks
	if director != null and director.has_method("siege_blocks_sleep"):
		var why := String(director.call("siege_blocks_sleep"))
		if why != "":
			GameData.game_message(why, Color(1, 0.5, 0.4))
			SFX.play("bell", -10.0)
			return
	# from dusk on, the bunk sleeps through to 07:00 (so "sleep till morning" is there for a survivor
	# who would otherwise walk out into the dark); earlier in the day it is a three-hour rest
	var t := GameData.time_of_day()
	var through_night := t >= SLEEP_FROM or t < 6.0
	var hours := 8.0
	if t >= SLEEP_FROM:
		hours = (24.0 - t) + 7.0
	elif t < 6.0:
		hours = 7.0 - t
	else:
		hours = 3.0
	if director != null:
		director.call("skip_hours", hours)
	GameData.heal(60.0)
	GameData.hunger = maxf(5.0, GameData.hunger - minf(hours, 10.0) * 2.5)
	GameData.thirst = maxf(5.0, GameData.thirst - minf(hours, 10.0) * 3.0)
	GameData.body_temp = 37.0
	GameData.autosave()
	GameData.banner("YOU SLEEP", "%d hours pass. Game saved." % int(hours), Color(0.75, 0.8, 1.0))
	Journey.event("sleep")
	if through_night:
		Journey.event("sleep_night")      # HAVEN's road: a nap in daylight is not a night in the bunk
	if p != null and world != null:
		world.call("fade_flash", Color(0, 0, 0), 1.2)

# ---------------- visuals ----------------
static var _mcache := {}
# Containers and stations wear the same weathered world material as the streets (macro
# drift, grime climbing from the ground, dust on the tops), tinted per material.
const _TEX_UV := {"wood": 0.45, "rusty_metal": 0.4, "corrugated": 0.4, "bark": 0.6, "rock": 0.5}
const _TEX_SURF := {"wood": "wood", "rusty_metal": "rusty", "corrugated": "corrugated", "bark": "bark", "rock": "rock"}
func _mat(c: Color, metal := 0.0, rough := 0.85, tex := "") -> Material:
	var key := "%s|%.2f|%.2f|%s" % [c.to_html(), metal, rough, tex]
	if _mcache.has(key):
		return _mcache[key]
	var sk: String = _TEX_SURF.get(tex, "paint")
	var opts: Dictionary = WorldBuilder.SURF.get(sk, {"macro": 0.25, "grime": 0.55, "streak": 0.4, "dust": 0.3})
	var m := Shaders.surface_material(tex, rough, metal, float(_TEX_UV.get(tex, 0.4)), opts)
	m.set_shader_parameter("tint", c)
	_mcache[key] = m
	return m

# Vertex-coloured multi-part meshes: one material, one draw, many tinted pieces.
func _vb(st: SurfaceTool, size: Vector3, pos: Vector3, col: Color, rot := Vector3.ZERO) -> void:
	var xf := Transform3D(Basis.from_euler(rot), pos)
	var hs := size * 0.5
	for f in WorldBuilder.FACES:
		var N: Vector3 = f[0]
		var U: Vector3 = f[1]
		var V: Vector3 = f[2]
		var wn := (xf.basis * N).normalized()
		var q: Array[Vector3] = []
		for sg in [[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]:
			q.append(xf * ((N + U * float(sg[0]) + V * float(sg[1])) * hs))
		for k in [0, 2, 1, 0, 3, 2]:
			st.set_normal(wn)
			st.set_color(col)
			st.add_vertex(q[k])

func _vst() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

func _vcommit(st: SurfaceTool, m: Material, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = m
	(parent if parent != null else self).add_child(mi)
	return mi

# plank-built crate: slats with gaps, corner battens, two steel straps, a stencil patch
func _crate_body(st: SurfaceTool, sz: Vector3, wood: Color, rr: RandomNumberGenerator) -> void:
	var hx := sz.x * 0.5
	var hz := sz.z * 0.5
	_vb(st, Vector3(sz.x - 0.06, sz.y - 0.02, sz.z - 0.06), Vector3(0, sz.y * 0.5, 0), wood.darkened(0.55))
	var rows := 3
	var ph := sz.y / rows
	for i in rows:
		var y := ph * (i + 0.5)
		for side in [[Vector3(0, 0, hz - 0.02), Vector3(sz.x - 0.1, ph - 0.03, 0.03)], [Vector3(0, 0, -hz + 0.02), Vector3(sz.x - 0.1, ph - 0.03, 0.03)], [Vector3(hx - 0.02, 0, 0), Vector3(0.03, ph - 0.03, sz.z - 0.1)], [Vector3(-hx + 0.02, 0, 0), Vector3(0.03, ph - 0.03, sz.z - 0.1)]]:
			_vb(st, side[1], (side[0] as Vector3) + Vector3(0, y, 0), wood.darkened(rr.randf_range(0.0, 0.3)).lerp(Color(0.5, 0.48, 0.42), rr.randf_range(0.0, 0.25)), Vector3(0, 0, rr.randf_range(-0.015, 0.015)))
	for cx in [-1.0, 1.0]:
		for cz in [-1.0, 1.0]:
			_vb(st, Vector3(0.08, sz.y, 0.08), Vector3(cx * (hx - 0.03), sz.y * 0.5, cz * (hz - 0.03)), wood.darkened(0.25))
	var strap := Color(0.2, 0.19, 0.18).lerp(Color(0.4, 0.22, 0.12), rr.randf())
	for sx in [-0.28, 0.28]:
		_vb(st, Vector3(0.05, sz.y + 0.01, sz.z + 0.012), Vector3(sx * sz.x / 0.9, sz.y * 0.5, 0), strap)
	# stencil: a pale painted patch with dark block letters on the front
	var py := sz.y * 0.55
	_vb(st, Vector3(sz.x * 0.36, 0.12, 0.006), Vector3(0, py, hz + 0.003), Color(0.62, 0.58, 0.46))
	for k in 4:
		if rr.randf() < 0.85:
			_vb(st, Vector3(0.045, 0.08, 0.008), Vector3(-sz.x * 0.12 + k * sz.x * 0.08, py, hz + 0.005), Color(0.12, 0.1, 0.08))

func _new_mat(c: Color, metal := 0.0, rough := 0.85, tex := "") -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = rough
	if tex != "":
		m.albedo_texture = Proc.tex(tex)
		m.uv1_triplanar = true
		m.uv1_scale = Vector3(1.5, 1.5, 1.5)
	return m

# Campfire flames: soft licking particles over the coals and a few sparks lifting off.
func _fire_fx() -> void:
	if Combat.low_fx():
		var f := _b(Vector3(0.2, 0.3, 0.2), Vector3(0, 0.3, 0), _new_mat(Color(1.0, 0.55, 0.15), 0.0, 1.0))
		(f.material_override as StandardMaterial3D).emission_enabled = true
		(f.material_override as StandardMaterial3D).emission = Color(1.0, 0.5, 0.1)
		(f.material_override as StandardMaterial3D).emission_energy_multiplier = 3.0
		return
	for spark in [false, true]:
		var p := GPUParticles3D.new()
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.06 if spark else 0.16
		pm.direction = Vector3.UP
		pm.spread = 25.0 if spark else 12.0
		pm.gravity = Vector3(0.15, 0.5 if spark else 0.9, 0.05)
		pm.initial_velocity_min = 0.5 if spark else 0.35
		pm.initial_velocity_max = 1.3 if spark else 0.8
		pm.turbulence_enabled = spark
		pm.turbulence_noise_strength = 1.2
		pm.scale_min = 0.015 if spark else 0.2
		pm.scale_max = 0.03 if spark else 0.38
		var sc := Curve.new()
		sc.add_point(Vector2(0, 1.0 if spark else 0.7))
		sc.add_point(Vector2(1, 0.3 if spark else 0.15))
		var sct := CurveTexture.new()
		sct.curve = sc
		pm.scale_curve = sct
		var ramp := Gradient.new()
		ramp.set_color(0, Color(1.0, 0.85, 0.45, 1.0))
		ramp.add_point(0.45, Color(1.0, 0.42, 0.08, 0.85))
		ramp.set_color(ramp.get_point_count() - 1, Color(0.5, 0.08, 0.02, 0.0))
		var rt := GradientTexture1D.new()
		rt.gradient = ramp
		pm.color_ramp = rt
		p.process_material = pm
		var q := Proc.particle_quad(Proc.particle_soft(Color(1, 1, 1, 1)), true, 1.0)
		var qm := q.material as StandardMaterial3D
		qm.no_depth_test = false
		qm.emission = Color(1.0, 0.5, 0.15)
		qm.emission_energy_multiplier = 1.4 if spark else 1.6
		p.draw_pass_1 = q
		p.amount = 7 if spark else 22
		p.lifetime = 1.1 if spark else 0.7
		p.position = Vector3(0, 0.12, 0)
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.visibility_aabb = AABB(Vector3(-1, -0.5, -1), Vector3(2, 4, 2))
		add_child(p)

func _b(size: Vector3, pos: Vector3, m: Material, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	(parent if parent != null else self).add_child(mi)
	return mi

func _build() -> Vector3:
	match kind:
		"crate", "cabin":
			var rr := RandomNumberGenerator.new()
			rr.seed = int(absf(global_position.x * 13.0 + global_position.z * 7.0 + global_position.y * 3.0))
			var wc := (Color(0.62, 0.5, 0.36) if kind == "crate" else Color(0.48, 0.36, 0.26)).darkened(rr.randf_range(0.0, 0.25))
			var wood := _mat(Color(1, 1, 1), 0.0, 0.9, "wood")
			var st := _vst()
			_crate_body(st, Vector3(0.9, 0.56, 0.9), wc, rr)
			_vcommit(st, wood)
			_lid = Node3D.new()
			_lid.position = Vector3(0, 0.56, 0.45)
			add_child(_lid)
			var ls := _vst()
			for k in 3:
				_vb(ls, Vector3(0.92, 0.04, 0.29), Vector3(0, 0.03, -0.45 + (k - 1) * 0.305), wc.darkened(rr.randf_range(0.0, 0.3)), Vector3(0, 0, rr.randf_range(-0.01, 0.01)))
			for bx in [-0.32, 0.32]:
				_vb(ls, Vector3(0.08, 0.03, 0.9), Vector3(bx, 0.065, -0.45), wc.darkened(0.3))
			_vcommit(ls, wood, _lid)
			return Vector3(0.9, 0.65, 0.9)
		"locker", "stash":
			var rr2 := RandomNumberGenerator.new()
			rr2.seed = int(absf(global_position.x * 11.0 + global_position.z * 5.0))
			var bc := (Color(0.4, 0.43, 0.4) if kind == "locker" else Color(0.5, 0.4, 0.24)).darkened(rr2.randf_range(0.0, 0.3))
			var st2 := _vst()
			_vb(st2, Vector3(0.8, 1.84, 0.6), Vector3(0, 0.98, 0), bc)
			_vb(st2, Vector3(0.82, 0.06, 0.62), Vector3(0, 1.91, 0), bc.darkened(0.2))
			_vb(st2, Vector3(0.78, 0.1, 0.58), Vector3(0, 0.05, 0), Color(0.16, 0.15, 0.14))
			# door: seam, louvres top and bottom, handles, scuffs and rust weeping down
			_vb(st2, Vector3(0.012, 1.7, 0.012), Vector3(0, 0.98, -0.301), Color(0.08, 0.08, 0.08))
			for dx in [-0.2, 0.2]:
				for i in 4:
					_vb(st2, Vector3(0.24, 0.018, 0.012), Vector3(dx, 1.7 - i * 0.05, -0.302), Color(0.06, 0.06, 0.06))
					_vb(st2, Vector3(0.24, 0.018, 0.012), Vector3(dx, 0.42 - i * 0.05, -0.302), Color(0.06, 0.06, 0.06))
				_vb(st2, Vector3(0.03, 0.14, 0.03), Vector3(dx * 0.35, 1.05, -0.315), Color(0.55, 0.55, 0.52))
			for i in 3:
				var rx := rr2.randf_range(-0.32, 0.32)
				var rh := rr2.randf_range(0.2, 0.7)
				_vb(st2, Vector3(rr2.randf_range(0.04, 0.12), rh, 0.006), Vector3(rx, rr2.randf_range(0.5, 1.6) - rh * 0.5, -0.303), Color(0.42, 0.22, 0.1).darkened(rr2.randf_range(0.0, 0.4)))
			_vb(st2, Vector3(0.36, 0.3, 0.02), Vector3(rr2.randf_range(-0.15, 0.15), rr2.randf_range(0.6, 1.3), -0.3), bc.darkened(0.12), Vector3(rr2.randf_range(-0.15, 0.15), rr2.randf_range(-0.2, 0.2), 0))
			_vcommit(st2, _mat(Color(1, 1, 1), 0.55, 0.55, "corrugated"))
			return Vector3(0.8, 1.9, 0.6)
		"fridge":
			var st3 := _vst()
			var fc := Color(0.78, 0.76, 0.68)
			_vb(st3, Vector3(0.8, 1.66, 0.72), Vector3(0, 0.87, 0), fc)
			_vb(st3, Vector3(0.76, 0.06, 0.7), Vector3(0, 0.03, 0), Color(0.14, 0.13, 0.12))
			_vb(st3, Vector3(0.78, 1.0, 0.04), Vector3(0, 1.17, -0.37), fc.darkened(0.06))
			_vb(st3, Vector3(0.78, 0.6, 0.04), Vector3(0, 0.38, -0.37), fc.darkened(0.1))
			_vb(st3, Vector3(0.04, 0.42, 0.05), Vector3(0.3, 1.05, -0.41), Color(0.45, 0.45, 0.44))
			_vb(st3, Vector3(0.04, 0.22, 0.05), Vector3(0.3, 0.55, -0.41), Color(0.45, 0.45, 0.44))
			_vb(st3, Vector3(0.7, 0.18, 0.006), Vector3(0, 0.12, -0.392), Color(0.4, 0.24, 0.12))
			_vcommit(st3, _mat(Color(1, 1, 1), 0.25, 0.45))
			return Vector3(0.8, 1.7, 0.75)
		"dumpster":
			var rr3 := RandomNumberGenerator.new()
			rr3.seed = int(absf(global_position.x * 3.0 + global_position.z * 17.0))
			var dcs: Array[Color] = [Color(0.24, 0.36, 0.26), Color(0.32, 0.3, 0.26), Color(0.42, 0.3, 0.18)]
			var dc: Color = dcs[rr3.randi() % 3]
			var st4 := _vst()
			_vb(st4, Vector3(1.8, 0.95, 1.0), Vector3(0, 0.62, 0), dc)
			_vb(st4, Vector3(1.86, 0.08, 1.06), Vector3(0, 1.08, 0), dc.darkened(0.25))
			for i in 5:
				var rxp := -0.72 + i * 0.36
				for zz in [-0.515, 0.515]:
					_vb(st4, Vector3(0.07, 0.9, 0.04), Vector3(rxp, 0.62, zz), dc.darkened(0.15))
			for wx in [-0.7, 0.7]:
				for wz in [-0.35, 0.35]:
					_vb(st4, Vector3(0.1, 0.16, 0.16), Vector3(wx, 0.08, wz), Color(0.06, 0.06, 0.06))
			for i in 4:
				_vb(st4, Vector3(rr3.randf_range(0.2, 0.5), rr3.randf_range(0.15, 0.5), 0.01), Vector3(rr3.randf_range(-0.7, 0.7), rr3.randf_range(0.3, 0.8), -0.52 if i % 2 == 0 else 0.52), Color(0.4, 0.2, 0.09).darkened(rr3.randf_range(0.0, 0.4)))
			_vcommit(st4, _mat(Color(1, 1, 1), 0.45, 0.65, "rusty_metal"))
			_lid = Node3D.new()
			_lid.position = Vector3(0, 1.12, 0.5)
			add_child(_lid)
			var st5 := _vst()
			_vb(st5, Vector3(0.88, 0.05, 1.04), Vector3(-0.45, 0.025, -0.5), Color(0.12, 0.12, 0.12), Vector3(0, 0, 0.02))
			_vb(st5, Vector3(0.88, 0.05, 1.04), Vector3(0.45, 0.025, -0.5), Color(0.14, 0.13, 0.12), Vector3(0, 0, -0.02))
			_vcommit(st5, _mat(Color(1, 1, 1), 0.2, 0.8), _lid)
			return Vector3(1.8, 1.1, 1.0)
		"car_trunk":
			return Vector3(1.6, 0.9, 0.6)
		"weapons", "military", "ammo_box":
			var sz := Vector3(1.3, 0.55, 0.7) if kind != "ammo_box" else Vector3(0.55, 0.38, 0.32)
			var oc := Color(0.33, 0.37, 0.25)
			var mtex := "rusty_metal" if kind == "weapons" else ""
			var st6 := _vst()
			_vb(st6, sz - Vector3(0, 0.04, 0), Vector3(0, (sz.y - 0.04) * 0.5, 0), oc)
			# ribs, end handles, latches and a stencil band
			for rx2 in [-0.36, 0.0, 0.36]:
				_vb(st6, Vector3(0.05, sz.y - 0.06, sz.z + 0.02), Vector3(rx2 * sz.x, (sz.y - 0.04) * 0.5, 0), oc.darkened(0.15))
			for hx in [-1.0, 1.0]:
				_vb(st6, Vector3(0.03, 0.05, sz.z * 0.4), Vector3(hx * (sz.x * 0.5 + 0.03), sz.y * 0.6, 0), Color(0.12, 0.12, 0.11))
				_vb(st6, Vector3(0.07, 0.08, 0.03), Vector3(hx * sz.x * 0.25, sz.y - 0.08, -sz.z * 0.5 - 0.015), Color(0.5, 0.5, 0.48))
			_vb(st6, Vector3(sz.x * 0.5, 0.05, 0.008), Vector3(0, sz.y * 0.42, -sz.z * 0.5 - 0.004), Color(0.8, 0.7, 0.25))
			_vb(st6, Vector3(sz.x * 0.3, 0.03, 0.009), Vector3(-sz.x * 0.05, sz.y * 0.3, -sz.z * 0.5 - 0.005), Color(0.7, 0.68, 0.6))
			_vcommit(st6, _mat(Color(1, 1, 1), 0.3, 0.7, mtex))
			_lid = Node3D.new()
			_lid.position = Vector3(0, sz.y - 0.04, sz.z * 0.5)
			add_child(_lid)
			var st7 := _vst()
			_vb(st7, Vector3(sz.x + 0.02, 0.06, sz.z + 0.02), Vector3(0, 0.03, -sz.z * 0.5), oc.darkened(0.05))
			_vb(st7, Vector3(sz.x * 0.8, 0.02, sz.z * 0.6), Vector3(0, 0.07, -sz.z * 0.5), oc.darkened(0.2))
			_vcommit(st7, _mat(Color(1, 1, 1), 0.3, 0.7, mtex), _lid)
			return sz
		"pharmacy", "lab":
			_b(Vector3(1.2, 1.8, 0.45), Vector3(0, 0.9, 0), _mat(Color(0.9, 0.92, 0.94) if kind == "pharmacy" else Color(0.6, 0.65, 0.68), 0.4, 0.4))
			_b(Vector3(0.3, 0.08, 0.02), Vector3(0, 1.4, -0.235), _mat(Color(0.9, 0.1, 0.1)))
			_b(Vector3(0.08, 0.3, 0.02), Vector3(0, 1.4, -0.235), _mat(Color(0.9, 0.1, 0.1)))
			return Vector3(1.2, 1.8, 0.45)
		"clothing":
			_b(Vector3(1.5, 0.05, 0.05), Vector3(0, 1.6, 0), _mat(Color(0.7, 0.7, 0.7), 0.8, 0.3))
			for i in 6:
				_b(Vector3(0.2, 0.7, 0.4), Vector3(-0.6 + i * 0.24, 1.2, 0), _mat(Color.from_hsv(float(randi() % 6) / 6.0, 0.5, 0.6)))
			return Vector3(1.5, 1.7, 0.5)
		"supermarket":
			var shelf := _mat(Color(0.55, 0.57, 0.6), 0.6, 0.5)
			_b(Vector3(2.2, 1.9, 0.7), Vector3(0, 0.95, 0), shelf)
			for y in 3:
				for x in 7:
					if randf() < 0.55:
						_b(Vector3(0.2, 0.28, 0.25), Vector3(-0.9 + x * 0.3, 0.45 + y * 0.6, -0.25), _mat(Color.from_hsv(float(randi() % 6) / 6.0, 0.6, 0.75)))
			return Vector3(2.2, 1.9, 0.7)
		"register":
			_b(Vector3(1.2, 1.0, 0.6), Vector3(0, 0.5, 0), _mat(Color(0.3, 0.28, 0.3), 0.2, 0.6))
			_b(Vector3(0.4, 0.25, 0.35), Vector3(0, 1.12, 0), _mat(Color(0.15, 0.15, 0.17), 0.5, 0.4))
			return Vector3(1.2, 1.25, 0.6)
		"toolbox":
			_b(Vector3(0.7, 0.35, 0.35), Vector3(0, 0.175, 0), _mat(Color(0.75, 0.12, 0.08), 0.5, 0.5))
			return Vector3(0.7, 0.35, 0.35)
		"raider":
			var scrap := _mat(Color(0.5, 0.35, 0.2), 0.5, 0.7, "rusty_metal")
			_b(Vector3(1.2, 0.7, 0.8), Vector3(0, 0.35, 0), scrap)
			for i in 4:
				_b(Vector3(0.04, 0.25, 0.04), Vector3(-0.45 + i * 0.3, 0.82, 0), _mat(Color(0.7, 0.7, 0.7), 0.8, 0.3))
			return Vector3(1.2, 0.7, 0.8)
		"trader":
			var wood2 := _mat(Color(0.5, 0.36, 0.22), 0.0, 0.9, "wood")
			_b(Vector3(2.6, 1.05, 0.7), Vector3(0, 0.52, 0), wood2)
			var npc := MonsterBodies.build("guard", RandomNumberGenerator.new())
			var nroot: Node3D = npc.root
			nroot.position = Vector3(0, 0, 0.9)
			nroot.rotation.y = PI
			add_child(nroot)
			var sign := Label3D.new()
			sign.text = "TRADE"
			sign.font_size = 120
			sign.modulate = Color(2.0, 1.4, 0.3)
			sign.outline_size = 0
			sign.position = Vector3(0, 2.6, 0.9)
			sign.rotation.y = PI
			add_child(sign)
			return Vector3(2.6, 1.05, 0.7)
		"workbench":
			var wood3 := _mat(Color(0.55, 0.4, 0.26), 0.0, 0.9, "wood")
			_b(Vector3(2.0, 0.12, 0.9), Vector3(0, 0.95, 0), wood3)
			for x in [-0.9, 0.9]:
				for z in [-0.38, 0.38]:
					_b(Vector3(0.1, 0.9, 0.1), Vector3(x, 0.45, z), wood3)
			_b(Vector3(0.25, 0.2, 0.2), Vector3(-0.6, 1.1, 0), _mat(Color(0.3, 0.3, 0.32), 0.8, 0.4))
			_b(Vector3(0.6, 0.05, 0.1), Vector3(0.3, 1.04, 0.1), _mat(Color(0.6, 0.15, 0.1), 0.6, 0.5))
			return Vector3(2.0, 1.05, 0.9)
		"stove", "campfire":
			if kind == "stove":
				Viewmodels.cyl(self, 0.4, 0.9, Vector3(0, 0.45, 0), _mat(Color(0.25, 0.22, 0.2), 0.6, 0.7, "rusty_metal"), false)
				Viewmodels.cyl(self, 0.22, 0.2, Vector3(0, 1.0, 0), _mat(Color(0.5, 0.5, 0.52), 0.8, 0.4), false)
			else:
				# a ring of blackened stones round a bed of ash, logs stacked in a teepee
				var rr := RandomNumberGenerator.new()
				rr.seed = int(absf(global_position.x * 7.0 + global_position.z * 3.0)) + 11
				for i in 10:
					var a := TAU * i / 10.0 + rr.randf_range(-0.15, 0.15)
					var s := rr.randf_range(0.16, 0.27)
					_b(Vector3(s * 1.2, s * 0.7, s), Vector3(cos(a) * 0.5, s * 0.3, sin(a) * 0.5), _mat(Color(0.3, 0.29, 0.27).darkened(rr.randf_range(0.0, 0.4)), 0.0, 0.95, "rock")).rotation = Vector3(rr.randf_range(-0.3, 0.3), a, rr.randf_range(-0.3, 0.3))
				_b(Vector3(0.85, 0.03, 0.85), Vector3(0, 0.015, 0), _mat(Color(0.05, 0.045, 0.04), 0.0, 1.0)).rotation.y = 0.4
				var log_m := _mat(Color(0.12, 0.08, 0.05), 0.0, 0.95, "bark")
				for i in 5:
					var a2 := TAU * i / 5.0 + 0.3
					var lg := _b(Vector3(0.09, 0.62, 0.09), Vector3(cos(a2) * 0.16, 0.22, sin(a2) * 0.16), log_m)
					lg.rotation = Vector3(cos(a2 + PI * 0.5) * 0.55, 0, sin(a2 + PI * 0.5) * 0.55)
				# coals: the only part of it that glows by day
				var coal := _new_mat(Color(0.3, 0.08, 0.02), 0.0, 1.0)
				coal.emission_enabled = true
				coal.emission = Color(1.0, 0.32, 0.06)
				coal.emission_energy_multiplier = 2.2
				for i in 6:
					_b(Vector3(rr.randf_range(0.08, 0.16), 0.05, rr.randf_range(0.06, 0.12)), Vector3(rr.randf_range(-0.18, 0.18), 0.04, rr.randf_range(-0.18, 0.18)), coal).rotation.y = rr.randf() * TAU
			if kind == "stove":
				var flame := _b(Vector3(0.22, 0.06, 0.22), Vector3(0, 0.92, 0), _new_mat(Color(1.0, 0.55, 0.15), 0.0, 1.0))
				(flame.material_override as StandardMaterial3D).emission_enabled = true
				(flame.material_override as StandardMaterial3D).emission = Color(1.0, 0.45, 0.1)
				(flame.material_override as StandardMaterial3D).emission_energy_multiplier = 3.0
			else:
				_fire_fx()
			var l := OmniLight3D.new()
			l.light_color = Color(1.0, 0.55, 0.2)
			l.omni_range = 9.0
			l.light_energy = 2.0
			l.position.y = 0.8
			l.shadow_enabled = kind == "campfire"
			add_child(l)
			add_to_group("fires")
			return Vector3(0.9, 0.9, 0.9) if kind == "stove" else Vector3(1.0, 0.3, 1.0)
		"bed":
			_b(Vector3(0.9, 0.4, 2.0), Vector3(0, 0.2, 0), _mat(Color(0.35, 0.33, 0.28), 0.0, 0.9))
			_b(Vector3(0.85, 0.12, 1.9), Vector3(0, 0.46, 0), _mat(Color(0.5, 0.2, 0.18), 0.0, 1.0))
			_b(Vector3(0.6, 0.1, 0.35), Vector3(0, 0.55, 0.75), _mat(Color(0.85, 0.82, 0.75), 0.0, 1.0))
			return Vector3(0.9, 0.6, 2.0)
		"board":
			_b(Vector3(1.8, 1.2, 0.08), Vector3(0, 1.6, 0), _mat(Color(0.55, 0.4, 0.25), 0.0, 0.9, "wood"))
			for x in [-0.8, 0.8]:
				_b(Vector3(0.1, 2.2, 0.1), Vector3(x, 1.1, 0), _mat(Color(0.4, 0.28, 0.18)))
			for i in 5:
				_b(Vector3(0.3, 0.35, 0.01), Vector3(-0.6 + i * 0.3, 1.6 + randf_range(-0.3, 0.3), -0.05), _mat(Color(0.92, 0.9, 0.8)))
			return Vector3(1.8, 2.2, 0.3)
		"grave":
			var stone := _mat(Color(0.5, 0.5, 0.5), 0.0, 0.9)
			_b(Vector3(0.1, 1.2, 0.1), Vector3(0, 0.6, 0.3), stone)
			_b(Vector3(0.6, 0.1, 0.1), Vector3(0, 0.95, 0.3), stone)
			_b(Vector3(0.5, 0.4, 0.35), Vector3(0, 0.2, -0.2), _mat(Color(0.35, 0.3, 0.2)))
			var gl := OmniLight3D.new()
			gl.light_color = Color(0.4, 1.0, 0.6)
			gl.omni_range = 5.0
			gl.light_energy = 1.2
			gl.position.y = 1.0
			add_child(gl)
			return Vector3(0.7, 1.2, 0.8)
		"herb":
			var leaf := _new_mat(Color(0.75, 0.95, 0.9), 0.0, 0.5)
			leaf.emission_enabled = true
			leaf.emission = Color(0.6, 1.0, 0.95)
			leaf.emission_energy_multiplier = 1.4
			for i in 6:
				var a2 := TAU * i / 6.0
				_b(Vector3(0.05, 0.35, 0.12), Vector3(cos(a2) * 0.1, 0.17, sin(a2) * 0.1), leaf).rotation = Vector3(cos(a2) * 0.4, a2, sin(a2) * 0.4)
			return Vector3(0.4, 0.4, 0.4)
		"note":
			_b(Vector3(0.3, 0.02, 0.4), Vector3(0, 0.01, 0), _mat(Color(0.92, 0.88, 0.72)))
			var gl2 := OmniLight3D.new()
			gl2.light_color = Color(1.0, 0.9, 0.6)
			gl2.omni_range = 2.0
			gl2.light_energy = 0.8
			gl2.position.y = 0.3
			add_child(gl2)
			# (the hit box is much taller than the sheet: the prompt comes up for anyone looking at
			# the table top, not only for a crosshair resting on 2 cm of paper)
			return Vector3(0.7, 0.55, 0.8)
	_b(Vector3(0.8, 0.6, 0.8), Vector3(0, 0.3, 0), _mat(Color(0.5, 0.5, 0.5)))
	return Vector3(0.8, 0.6, 0.8)
