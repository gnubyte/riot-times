class_name Wasteland
extends RefCounted
# Fills the open land between locations so travel tells a story: a crashed airliner,
# an overrun military checkpoint, an evacuation bus convoy, burnt farmsteads, a field
# of crosses, a pylon line marching across the hills, plus scattered dead trees, rock
# outcrops, craters, rubble, drums, body bags and corpse piles. Smoke columns rise
# from the worst sites so they read from far away.

static var rng := RandomNumberGenerator.new()
static var placed: Array = []   # [kind, origin] of each set piece (debug / screenshots)

static func build(w: World, b: WorldBuilder, atmo: Atmosphere) -> void:
	rng.seed = 6661
	placed.clear()
	_set_pieces(w, b, atmo)
	_pylons(w, b)
	_scatter(w, b)
	_city_smoke(atmo)
	_ground_cover(w)
	commit_tufts(w)
	_scatter_litter(w)
	commit_litter(w, b)

# ---------------- ground cover ----------------
# Dead grass and bare scrub as instanced slivers (no textures, no alpha): cheap enough
# to carpet the wastes, culled by distance per 72 m chunk. Other builders add their own
# weeds through tuft(); commit_tufts() turns the lot into MultiMeshes.
static var tufts: Array = []      # [kind, Transform3D, Color]

static func tuft(p: Vector3, r: RandomNumberGenerator, s := 1.0, kind := 0) -> void:
	var k := r.randf()
	var col := Color(0.62, 0.55, 0.33)
	if k > 0.8:
		col = Color(0.36, 0.28, 0.18)
	elif k > 0.5:
		col = Color(0.42, 0.43, 0.24)
	if kind == 1:
		col = Color(0.36, 0.3, 0.24)
	col = col.darkened(r.randf_range(0.0, 0.25))
	var bas := Basis.from_euler(Vector3(r.randf_range(-0.12, 0.12), r.randf() * TAU, r.randf_range(-0.12, 0.12))).scaled(Vector3(s, s * r.randf_range(0.7, 1.4), s))
	tufts.append([kind, Transform3D(bas, p), col])

static func _blade(st: SurfaceTool, a: Vector3, c: Vector3, side: Vector3, t0: float, t1: float) -> void:
	for v in [[a - side, t0], [a + side, t0], [c, t1]]:
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(0.5, float(v[1])))
		st.add_vertex(v[0])

# A clump of creeper leaves in local space: leaves fan out in the XY plane and stand a
# little off it along +Z (the wall's outward normal). UV.y runs base -> tip for the sway.
static func _ivy_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := RandomNumberGenerator.new()
	r.seed = 9091
	for i in 13:
		var a := r.randf() * TAU
		var dir := Vector3(cos(a), sin(a), 0)
		var side := Vector3(-sin(a), cos(a), 0)
		var base := Vector3(r.randf_range(-0.17, 0.17), r.randf_range(-0.17, 0.17), r.randf_range(0.0, 0.03))
		var ln := r.randf_range(0.07, 0.13)
		var wd := ln * r.randf_range(0.42, 0.55)
		var lift := Vector3(0, 0, r.randf_range(0.02, 0.07))
		# a lobed, pointed leaf folded along its vein: the edge points dip back towards
		# the wall, the vein stands proud, so it never reads as a flat square card
		var vein := base + dir * ln * 0.5 + lift * 0.8 + Vector3(0, 0, 0.012)
		var tip := base + dir * ln + lift
		var rim: Array[Vector3] = [base, base + dir * ln * 0.3 + side * wd * 0.75 + lift * 0.3, base + dir * ln * 0.66 + side * wd * 0.55 + lift * 0.6, tip, base + dir * ln * 0.66 - side * wd * 0.5 + lift * 0.6, base + dir * ln * 0.3 - side * wd * 0.8 + lift * 0.3]
		var nrm := Vector3(0, 0, 1).lerp(-dir * 0.3 + Vector3(0, 0, 1), 0.5).normalized()
		var shade := r.randf_range(0.6, 1.0)
		for k in rim.size():
			var p0: Vector3 = rim[k]
			var p1: Vector3 = rim[(k + 1) % rim.size()]
			var t0 := p0.distance_to(base) / ln
			var t1 := p1.distance_to(base) / ln
			for v in [[vein, 0.5, 1.0], [p1, t1, 0.72], [p0, t0, 0.72]]:
				st.set_normal(nrm)
				st.set_uv(Vector2(0.5, float(v[1])))
				var kk: float = float(v[2]) * shade
				st.set_color(Color(kk, kk, kk))
				st.add_vertex(v[0])
	return st.commit()

static func _ivy_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled, diffuse_burley;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float s = sin(TIME * 1.7 + wp.x * 0.9 + wp.y * 1.3 + wp.z * 0.7);
	VERTEX.z += s * 0.012 * UV.y;
	VERTEX.x += s * 0.008 * UV.y;
}
void fragment() {
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
	BACKLIGHT = COLOR.rgb * 0.35;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	return m

static func _tuft_mesh(scrub: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := RandomNumberGenerator.new()
	r.seed = 77 if scrub else 55
	for i in (7 if scrub else 9):
		var a := r.randf() * TAU
		var dir := Vector3(cos(a), 0, sin(a))
		var base := dir * r.randf_range(0.0, 0.1)
		var h := r.randf_range(0.26, 0.6) * (1.5 if scrub else 1.0)
		var lean := dir * r.randf_range(0.06, 0.3) * (1.5 if scrub else 1.0)
		var side := Vector3(-sin(a), 0, cos(a)) * (0.011 if scrub else 0.02)
		var tip := base + lean + Vector3(0, h, 0)
		if scrub:
			# a twig: thin, kinked, with a side shoot
			var mid := base + lean * 0.5 + Vector3(0, h * 0.55, 0) + side * r.randf_range(-5.0, 5.0)
			_blade(st, base, mid + side * 0.6, side, 0.0, 0.5)
			_blade(st, mid, tip, side * 0.8, 0.5, 1.0)
			var shoot := mid + Vector3(r.randf_range(-0.22, 0.22), r.randf_range(0.08, 0.26), r.randf_range(-0.22, 0.22))
			_blade(st, mid, shoot, side * 0.7, 0.5, 0.9)
		else:
			_blade(st, base, tip, side, 0.0, 1.0)
	return st.commit()

static func _tuft_material(scrub: bool) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform vec3 base_col : source_color = vec3(0.2, 0.17, 0.11);
uniform float sway = 1.0;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = UV.y;
	float s = sin(TIME * 1.2 + wp.x * 0.31 + wp.z * 0.23) * 0.6 + sin(TIME * 2.7 + wp.x * 1.1 - wp.z * 0.7) * 0.25;
	VERTEX.x += s * 0.05 * t * t * sway;
	VERTEX.z += s * 0.02 * t * t * sway;
}
void fragment() {
	// lit as part of the ground whichever side faces the camera
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ALBEDO = mix(base_col, COLOR.rgb, smoothstep(0.0, 0.7, UV.y));
	ROUGHNESS = 1.0;
	SPECULAR = 0.05;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("sway", 0.5 if scrub else 1.0)
	return m

static func commit_tufts(w: World) -> void:
	if tufts.is_empty() or Combat.low_fx():
		tufts.clear()
		return
	var cs := 72.0
	var groups := {}
	for t in tufts:
		var xf: Transform3D = t[1]
		var key := "%d|%d|%d" % [int(t[0]), int(floor(xf.origin.x / cs)), int(floor(xf.origin.z / cs))]
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(t)
	var meshes := [_tuft_mesh(false), _tuft_mesh(true), _ivy_mesh()]
	var mats := [_tuft_material(false), _tuft_material(true), _ivy_material()]
	for key in groups:
		var items: Array = groups[key]
		var kind := int(items[0][0])
		var centre := Vector3.ZERO
		for it in items:
			centre += (it[1] as Transform3D).origin
		centre /= float(items.size())
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = meshes[kind]
		mm.instance_count = items.size()
		for i in items.size():
			var ixf: Transform3D = items[i][1]
			ixf.origin -= centre
			mm.set_instance_transform(i, ixf)
			mm.set_instance_color(i, items[i][2])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mats[kind]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 150.0 if kind == 2 else 100.0
		mmi.visibility_range_end_margin = 14.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		w.add_child(mmi)
		mmi.position = centre
	tufts.clear()

static func _ground_cover(w: World) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 4711
	var cell := 9.0
	var x := -300.0
	while x < 300.0:
		var z := -300.0
		while z < 300.0:
			var cx := x + r.randf_range(0.0, cell)
			var cz := z + r.randf_range(0.0, cell)
			var dens := r.randf()
			z += cell
			var zone := w.zone_at(Vector3(cx, 0, cz))
			if zone != "wild" and zone != "forest":
				continue
			if absf(cx - World.HAVEN.x) < 38.0 and absf(cz - World.HAVEN.z) < 38.0:
				continue
			var rd := w.road_dist(cx, cz)
			if rd < 6.5:
				continue
			var fw := w._forest_w(cx, cz)
			# verges and the old forest floor are scruffy, the open flats nearly bare
			if dens > 0.34 + fw * 0.5 + (0.3 if rd < 13.0 else 0.0):
				continue
			var n := r.randi_range(4, 9) + int(fw * 6.0)
			for i in n:
				var a := r.randf() * TAU
				var d := sqrt(r.randf()) * 5.5
				var px := cx + cos(a) * d
				var pz := cz + sin(a) * d
				if rd < 12.0 and w.road_dist(px, pz) < 5.7:
					continue
				var y := w.ground_y(px, pz)
				if y < World.WATER_Y + 0.3:
					continue
				if absf(w.ground_y(px + 1.5, pz) - y) > 1.0 or absf(w.ground_y(px, pz + 1.5) - y) > 1.0:
					continue
				var scrub := r.randf() < 0.2
				tuft(Vector3(px, y - 0.03, pz), r, r.randf_range(1.2, 2.6) if scrub else r.randf_range(0.8, 1.7), 1 if scrub else 0)
		x += cell

# ---------------- helpers ----------------
static func _free(w: World, x: float, z: float, pad := 12.0) -> bool:
	if absf(x) > 262.0 or absf(z) > 262.0:
		return false
	var p := Vector3(x, 0, z)
	if w.zone_at(p) != "wild":
		return false
	if w.road_dist(x, z) < 9.0:
		return false
	if w.river_dist(x, z) < 19.0:
		return false
	for poi in w.pois:
		if Vector2(x - poi.pos.x, z - poi.pos.z).length() < float(poi.r) + pad:
			return false
	return true

static func _y(w: World, x: float, z: float) -> float:
	return w.height(x, z)

# Euler rotation that points a Y-axis cylinder along `dir`.
static func _along(dir: Vector3) -> Vector3:
	var d := dir.normalized()
	if d.is_equal_approx(Vector3.UP) or d.is_equal_approx(Vector3.DOWN):
		return Vector3.ZERO if d.y > 0.0 else Vector3(PI, 0, 0)
	return Basis(Quaternion(Vector3.UP, d)).get_euler()

static func _dead_tree(w: World, b: WorldBuilder, x: float, z: float, s := 1.0) -> void:
	var y := _y(w, x, z)
	var lean := Vector3(rng.randf_range(-0.12, 0.12), rng.randf() * TAU, rng.randf_range(-0.12, 0.12))
	var h := rng.randf_range(4.0, 7.5) * s
	var basis := Basis.from_euler(lean)
	b.cyl(0.24 * s, h, Vector3(x, y + h * 0.5 - 0.2, z), "bark", true, Color(0.35, 0.32, 0.3), 7, lean, 0.09 * s)
	for i in rng.randi_range(3, 6):
		var t := rng.randf_range(0.45, 0.9)
		var at := Vector3(x, y - 0.2, z) + basis * Vector3(0, h * t, 0)
		var yaw := rng.randf() * TAU
		var pitch := rng.randf_range(0.6, 1.2)
		var bl := rng.randf_range(1.2, 2.6) * s * (1.2 - t)
		var dir := Basis.from_euler(Vector3(0, yaw, 0)) * Basis.from_euler(Vector3(pitch, 0, 0)) * Vector3.UP
		b.cyl(0.07 * s, bl, at + dir * bl * 0.5, "bark", false, Color(0.33, 0.3, 0.28), 5, _along(dir), 0.025 * s)

static func _rock(w: World, b: WorldBuilder, x: float, z: float, s := 1.0) -> void:
	var y := _y(w, x, z)
	for i in rng.randi_range(2, 4):
		var sz := Vector3(rng.randf_range(1.2, 3.2), rng.randf_range(0.8, 2.4), rng.randf_range(1.2, 3.0)) * s
		var off := Vector3(rng.randf_range(-1.5, 1.5), sz.y * 0.3 - 0.3, rng.randf_range(-1.5, 1.5)) * s
		b.box(sz, Vector3(x, y, z) + off, "rock", Vector3(rng.randf_range(-0.3, 0.3), rng.randf() * TAU, rng.randf_range(-0.3, 0.3)), true, Color(0.62, 0.6, 0.52))

static func _rubble(w: World, b: WorldBuilder, x: float, z: float, s := 1.0, key := "concrete") -> void:
	var y := _y(w, x, z)
	for i in rng.randi_range(5, 10):
		var sz := Vector3(rng.randf_range(0.3, 1.4), rng.randf_range(0.2, 0.7), rng.randf_range(0.3, 1.2)) * s
		b.box(sz, Vector3(x + rng.randf_range(-2.0, 2.0) * s, y + sz.y * 0.3, z + rng.randf_range(-2.0, 2.0) * s), key, Vector3(rng.randf_range(-0.5, 0.5), rng.randf() * TAU, rng.randf_range(-0.5, 0.5)), false, Color(0.7, 0.68, 0.62))
	# rebar
	for i in 3:
		b.cyl(0.02, rng.randf_range(0.8, 1.6), Vector3(x + rng.randf_range(-1.0, 1.0), y + 0.5, z + rng.randf_range(-1.0, 1.0)), "rusty", false, Color(0.4, 0.25, 0.18), 4, Vector3(rng.randf_range(-0.8, 0.8), 0, rng.randf_range(-0.8, 0.8)))

static func _crater(w: World, b: WorldBuilder, x: float, z: float, r: float) -> void:
	var y := _y(w, x, z)
	b.cyl(r, 0.06, Vector3(x, y + 0.02, z), "dust", false, Color(0.18, 0.17, 0.15), 14)
	b.cyl(r * 0.6, 0.07, Vector3(x, y + 0.03, z), "dust", false, Color(0.08, 0.08, 0.07), 12)
	for i in 10:
		var a := TAU * i / 10.0 + rng.randf_range(-0.2, 0.2)
		var sz := Vector3(rng.randf_range(0.6, 1.4), rng.randf_range(0.2, 0.45), rng.randf_range(0.4, 0.9))
		b.box(sz, Vector3(x + cos(a) * r, y + 0.1, z + sin(a) * r), "dust", Vector3(0.3, -a, 0), false, Color(0.5, 0.45, 0.38))

static func _drum(b: WorldBuilder, p: Vector3, tipped := false, col := Color(0.42, 0.2, 0.12)) -> void:
	if tipped:
		b.cyl(0.3, 0.88, p + Vector3(0, 0.3, 0), "rusty", true, col, 10, Vector3(PI / 2.0, rng.randf() * TAU, 0))
	else:
		b.cyl(0.3, 0.88, p + Vector3(0, 0.44, 0), "rusty", true, col, 10)
		b.cyl(0.31, 0.03, p + Vector3(0, 0.3, 0), "metal", false, col.darkened(0.3), 10)

static func _body_bag(b: WorldBuilder, p: Vector3, yaw: float) -> void:
	b.box(Vector3(0.55, 0.28, 1.8), p + Vector3(0, 0.14, 0), "rubber", Vector3(0, yaw, 0), false, Color(0.08, 0.09, 0.08))
	b.box(Vector3(0.5, 0.3, 0.5), p + Basis(Vector3.UP, yaw) * Vector3(0, 0.15, -0.65), "rubber", Vector3(0, yaw, 0), false, Color(0.06, 0.07, 0.06))

static func _corpse(b: WorldBuilder, p: Vector3, yaw: float) -> void:
	var bas := Basis(Vector3.UP, yaw)
	var cloth: Color = [Color(0.3, 0.32, 0.38), Color(0.4, 0.2, 0.15), Color(0.3, 0.3, 0.22)][rng.randi() % 3]
	b.box(Vector3(0.45, 0.2, 0.7), p + bas * Vector3(0, 0.12, 0), "plaster", Vector3(0, yaw, 0), false, cloth)
	b.box(Vector3(0.22, 0.2, 0.24), p + bas * Vector3(0, 0.12, -0.5), "plaster", Vector3(0, yaw + 0.3, 0), false, Color(0.45, 0.48, 0.38))
	for s in [-1.0, 1.0]:
		b.box(Vector3(0.14, 0.14, 0.8), p + bas * Vector3(s * 0.13, 0.08, 0.72), "plaster", Vector3(0, yaw + s * 0.15, 0), false, cloth.darkened(0.3))
		b.box(Vector3(0.11, 0.11, 0.6), p + bas * Vector3(s * 0.4, 0.08, -0.15), "plaster", Vector3(0, yaw + s * 1.1, 0), false, Color(0.42, 0.45, 0.36))
	b.box(Vector3(1.2, 0.02, 1.0), p + bas * Vector3(0.1, 0.015, -0.2), "paint", Vector3(0, yaw, 0), false, Color(0.2, 0.02, 0.02))

static func _barricade(b: WorldBuilder, p: Vector3, yaw: float) -> void:
	var bas := Basis(Vector3.UP, yaw)
	for s in [-1.0, 1.0]:
		b.box(Vector3(0.1, 1.0, 0.8), p + bas * Vector3(s * 1.0, 0.5, 0), "wood", Vector3(0, yaw, s * 0.2), false, Color(0.5, 0.42, 0.32))
	b.box(Vector3(2.6, 0.3, 0.06), p + bas * Vector3(0, 0.85, 0), "paint", Vector3(0, yaw, 0.05), true, Color(0.8, 0.65, 0.1))
	b.box(Vector3(2.6, 0.3, 0.06), p + bas * Vector3(0, 0.45, 0), "paint", Vector3(0, yaw, -0.04), false, Color(0.75, 0.15, 0.1))

static func _cross(b: WorldBuilder, p: Vector3, yaw: float) -> void:
	var lean := Vector3(rng.randf_range(-0.12, 0.12), yaw, rng.randf_range(-0.12, 0.12))
	var bas := Basis.from_euler(lean)
	b.box(Vector3(0.1, 1.5, 0.08), p + bas * Vector3(0, 0.6, 0), "wood", lean, false, Color(0.45, 0.38, 0.3))
	b.box(Vector3(0.7, 0.1, 0.08), p + bas * Vector3(0, 1.0, 0), "wood", lean, false, Color(0.45, 0.38, 0.3))
	b.box(Vector3(0.5, 0.15, 1.6), p + Basis(Vector3.UP, yaw) * Vector3(0, 0.05, 0.9), "dust", Vector3(0, yaw, 0), false, Color(0.35, 0.3, 0.24))

static func _sign(b: WorldBuilder, p: Vector3, yaw: float, text: String, col := Color(0.85, 0.82, 0.75)) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 140
	l.outline_size = 0
	l.modulate = Color(0.12, 0.02, 0.02)
	l.shaded = true
	l.position = p
	l.rotation.y = yaw
	l.visibility_range_end = 110.0
	l.double_sided = false
	b.root.add_child(l)
	b.box(Vector3(0.08, 0.08, 0.08), p, "paint", Vector3.ZERO, false, col)

# ---------------- set pieces ----------------
static func _set_pieces(w: World, b: WorldBuilder, atmo: Atmosphere) -> void:
	var cands := [Vector2(70, 98), Vector2(-78, 92), Vector2(180, 30), Vector2(65, 238), Vector2(-95, 232),
		Vector2(170, 245), Vector2(-60, -250), Vector2(75, -252), Vector2(240, 210), Vector2(-150, 250),
		Vector2(235, -40), Vector2(140, 60), Vector2(-20, 245), Vector2(200, 165), Vector2(-120, 60)]
	var kinds := ["crash", "checkpoint", "convoy", "farm", "graves", "farm", "checkpoint", "convoy", "crash_small", "graves", "farm", "camp", "convoy", "camp", "farm"]
	for i in cands.size():
		var c: Vector2 = cands[i]
		if not _free(w, c.x, c.y, 18.0):
			# nudge around until we find open ground
			var ok := false
			for k in 10:
				var t := c + Vector2(rng.randf_range(-35, 35), rng.randf_range(-35, 35))
				if _free(w, t.x, t.y, 18.0):
					c = t
					ok = true
					break
			if not ok:
				continue
		var o := Vector3(c.x, _y(w, c.x, c.y), c.y)
		var yaw := rng.randf() * TAU
		placed.append([kinds[i], o])
		match kinds[i]:
			"crash": _airliner(w, b, atmo, o, yaw, true)
			"crash_small": _airliner(w, b, atmo, o, yaw, false)
			"checkpoint": _checkpoint(w, b, atmo, o, yaw)
			"convoy": _convoy(w, b, o, yaw)
			"farm": _farm(w, b, atmo, o, yaw)
			"graves": _graves(w, b, o, yaw)
			"camp": _camp(w, b, o, yaw)

static func _airliner(w: World, b: WorldBuilder, atmo: Atmosphere, o: Vector3, yaw: float, full: bool) -> void:
	var hull := Color(0.62, 0.62, 0.6)
	var burnt := Color(0.12, 0.11, 0.1)
	var len := 22.0 if full else 11.0
	# fuselage lying in a scorched trench, nose buried
	var rot := Vector3(0.0, yaw, PI / 2.0 + 0.05)
	var bas := Basis(Vector3.UP, yaw)
	b.cyl(2.4, len, o + Vector3(0, 1.9, 0), "metal", true, hull, 16, Vector3(0, yaw + PI / 2.0, PI / 2.0 + 0.05))
	b.cyl(2.45, len * 0.35, o + bas * Vector3(len * 0.3, 1.9, 0), "metal", false, burnt, 16, Vector3(0, yaw + PI / 2.0, PI / 2.0 + 0.05))
	# torn end shows a dark interior ring
	b.cyl(2.2, 0.2, o + bas * Vector3(len * 0.5 + 0.05, 1.9, 0), "metal", false, Color(0.04, 0.04, 0.04), 16, Vector3(0, yaw + PI / 2.0, PI / 2.0))
	# window strip
	for i in int(len / 1.2):
		for s in [-1.0, 1.0]:
			b.box(Vector3(0.35, 0.45, 0.05), o + bas * Vector3(-len * 0.45 + i * 1.2, 2.6, s * 2.36), "paint", Vector3(0, yaw, 0), false, Color(0.06, 0.07, 0.08))
	# airline stripe
	for s in [-1.0, 1.0]:
		b.box(Vector3(len * 0.9, 0.3, 0.05), o + bas * Vector3(0, 2.1, s * 2.4), "paint", Vector3(0, yaw, 0), false, Color(0.55, 0.12, 0.1))
	# wing snapped and dug in
	b.box(Vector3(5.0, 0.4, 16.0), o + bas * Vector3(-2.0, 0.7, 9.0), "metal", Vector3(0.12, yaw, -0.08), true, hull.darkened(0.15))
	b.cyl(1.1, 3.6, o + bas * Vector3(-1.6, 0.4, 6.0), "metal", true, burnt, 12, Vector3(0, yaw + PI / 2.0, PI / 2.0))   # engine
	b.cyl(0.8, 0.1, o + bas * Vector3(-3.45, 0.4, 6.0), "metal", false, Color(0.03, 0.03, 0.03), 12, Vector3(0, yaw + PI / 2.0, PI / 2.0))
	if full:
		# tail section broken off further back
		var t := o + bas * Vector3(len * 0.5 + 12.0, 0, 3.0)
		t.y = _y(w, t.x, t.z)
		b.cyl(2.0, 7.0, t + Vector3(0, 1.7, 0), "metal", true, hull, 14, Vector3(0, yaw + PI / 2.0 + 0.4, PI / 2.0 - 0.08))
		b.box(Vector3(4.5, 6.0, 0.35), t + Basis(Vector3.UP, yaw + 0.4) * Vector3(2.0, 5.0, 0), "metal", Vector3(0, yaw + 0.4, 0.4), true, hull)
		b.box(Vector3(1.0, 2.0, 0.37), t + Basis(Vector3.UP, yaw + 0.4) * Vector3(2.4, 5.6, 0), "paint", Vector3(0, yaw + 0.4, 0.4), false, Color(0.55, 0.12, 0.1))
		# debris trail and luggage
		for i in 26:
			var d := o + bas * Vector3(rng.randf_range(-len, len + 18.0), 0, rng.randf_range(-9, 9))
			d.y = _y(w, d.x, d.z)
			if rng.randf() < 0.5:
				b.box(Vector3(rng.randf_range(0.5, 2.5), rng.randf_range(0.05, 0.4), rng.randf_range(0.5, 2.0)), d + Vector3(0, 0.15, 0), "metal", Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * TAU, rng.randf_range(-0.4, 0.4)), false, hull.darkened(rng.randf_range(0.0, 0.8)))
			else:
				var lc: Color = [Color(0.2, 0.25, 0.4), Color(0.5, 0.15, 0.12), Color(0.15, 0.15, 0.15), Color(0.4, 0.35, 0.2)][rng.randi() % 4]
				b.box(Vector3(0.45, 0.25, 0.65), d + Vector3(0, 0.13, 0), "plaster", Vector3(0, rng.randf() * TAU, rng.randf_range(-0.2, 0.2)), false, lc)
		for i in 6:
			var cp := o + bas * Vector3(rng.randf_range(-len * 0.4, len * 0.6), 0, rng.randf_range(-7, 7))
			cp.y = _y(w, cp.x, cp.z)
			_body_bag(b, cp, rng.randf() * TAU)
		w.container("crate", o + bas * Vector3(len * 0.5 + 1.5, 0.2, 0.5), yaw, "wild")
		w.container("crate", o + bas * Vector3(-3.0, 0.2, -4.0), yaw, "wild")
	_crater(w, b, o.x, o.z, 9.0 if full else 6.0)
	w.burning_barrel(o + bas * Vector3(len * 0.35, 0, -3.5))
	atmo.smoke_column(o + bas * Vector3(len * 0.3, 3.5, 0), 55.0 if full else 35.0)

static func _checkpoint(w: World, b: WorldBuilder, atmo: Atmosphere, o: Vector3, yaw: float) -> void:
	var bas := Basis(Vector3.UP, yaw)
	var olive := Color(0.32, 0.36, 0.24)
	# sandbag horseshoe walls
	for i in 9:
		var a := -PI * 0.6 + i * PI * 1.2 / 8.0
		var p := o + bas * Vector3(sin(a) * 7.0, 0, cos(a) * 7.0)
		p.y = _y(w, p.x, p.z)
		b.box(Vector3(2.6, 1.2, 0.9), p + Vector3(0, 0.55, 0), "sandbag", Vector3(0, yaw + a, 0), true, Color(0.7, 0.62, 0.45))
	# burnt-out tank with drooping barrel
	var t := o + bas * Vector3(-4.0, 0, -2.0)
	var tb := Basis(Vector3.UP, yaw + 0.5)
	b.box(Vector3(3.4, 1.2, 6.6), t + Vector3(0, 0.95, 0), "metal", Vector3(0, yaw + 0.5, 0.06), true, olive.darkened(0.45))
	for s in [-1.0, 1.0]:
		b.box(Vector3(0.7, 1.0, 7.0), t + tb * Vector3(s * 1.95, 0.55, 0), "rubber", Vector3(0, yaw + 0.5, 0), true, Color(0.1, 0.1, 0.09))
		for k in 5:
			b.cyl(0.42, 0.72, t + tb * Vector3(s * 1.95, 0.5, -2.6 + k * 1.3), "metal", false, Color(0.15, 0.14, 0.12), 8, Vector3(0, yaw + 0.5, PI / 2.0))
	b.box(Vector3(2.4, 0.9, 2.8), t + tb * Vector3(0, 1.95, 0.3), "metal", Vector3(0, yaw + 0.9, 0.12), true, olive.darkened(0.55))
	b.cyl(0.13, 4.2, t + tb * Vector3(0.6, 1.7, -2.4), "metal", false, olive.darkened(0.6), 8, Vector3(0.4 - PI / 2.0, yaw + 0.9, 0))
	# hesco barriers, razor wire, warning signs
	for i in 4:
		var p := o + bas * Vector3(-6.0 + i * 4.0, 0, 9.0)
		p.y = _y(w, p.x, p.z)
		b.box(Vector3(1.5, 1.6, 1.5), p + Vector3(0, 0.8, 0), "chain", Vector3(0, yaw, 0), true, Color(0.75, 0.7, 0.55))
		b.box(Vector3(1.4, 1.5, 1.4), p + Vector3(0, 0.75, 0), "dust", Vector3(0, yaw, 0), false, Color(0.55, 0.48, 0.36))
	for i in 6:
		var p := o + bas * Vector3(-10.0 + i * 4.0, 0, 11.5)
		p.y = _y(w, p.x, p.z)
		b.cyl(0.35, 3.8, p + Vector3(0, 0.35, 0), "chain", false, Color(0.6, 0.6, 0.6), 8, Vector3(0, yaw + PI / 2.0, PI / 2.0))
	_barricade(b, o + bas * Vector3(6.0, 0, 8.5), yaw)
	_sign(b, o + bas * Vector3(0, 2.2, 9.8) + Vector3(0, _y(w, o.x, o.z) - o.y, 0), yaw + PI, "QUARANTINE\nTURN BACK")
	# the soldiers who held it
	for i in 5:
		var p := o + bas * Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-5, 6))
		p.y = _y(w, p.x, p.z)
		if i < 3:
			_body_bag(b, p, rng.randf() * TAU)
		else:
			_corpse(b, p, rng.randf() * TAU)
	for i in 4:
		var p := o + bas * Vector3(rng.randf_range(-4, 5), 0, rng.randf_range(-4, 4))
		p.y = _y(w, p.x, p.z)
		_drum(b, p, rng.randf() < 0.5, olive)
	w.container("military", o + bas * Vector3(3.0, 0.2, 2.0), yaw, "wild")
	w.burning_barrel(o + bas * Vector3(2.0, 0, -3.0))
	atmo.smoke_column(t + Vector3(0, 2.5, 0), 40.0)
	w.spawn_monster("walker", o + bas * Vector3(2, 0.4, 14), -1, {})
	w.spawn_monster("walker", o + bas * Vector3(-3, 0.4, 15), -1, {})

static func _convoy(w: World, b: WorldBuilder, o: Vector3, yaw: float) -> void:
	# evacuation buses and cars, abandoned bumper to bumper
	var bas := Basis(Vector3.UP, yaw)
	for i in 3:
		var p := o + bas * Vector3(rng.randf_range(-0.8, 0.8), 0, -14.0 + i * 13.0)
		p.y = _y(w, p.x, p.z)
		var by := yaw + rng.randf_range(-0.25, 0.25)
		var tipped := i == 1
		var bb := Basis.from_euler(Vector3(0, by, PI / 2.0 - 0.1 if tipped else 0.0))
		var lift := 1.35 if tipped else 1.7
		var col := Color(0.75, 0.6, 0.12) if i != 2 else Color(0.18, 0.22, 0.3)
		var xf := Transform3D(bb, p + Vector3(0, lift, 0))
		b.add_box_mesh(Vector3(2.5, 2.6, 11.0), xf, "rusty", col)
		b.add_box_col(Vector3(2.5, 2.6, 11.0), xf)
		for k in 8:
			for s in [-1.0, 1.0]:
				b.add_box_mesh(Vector3(0.06, 0.9, 1.0), xf * Transform3D(Basis(), Vector3(s * 1.26, 0.55, -4.5 + k * 1.25)), "windows", Color(0.35, 0.38, 0.42))
		b.add_box_mesh(Vector3(2.3, 1.0, 0.06), xf * Transform3D(Basis(), Vector3(0, 0.55, -5.51)), "windows", Color(0.35, 0.38, 0.42))
		if not tipped:
			for wz in [-3.8, 3.6]:
				for s in [-1.0, 1.0]:
					b.cyl(0.55, 0.35, p + bb * Vector3(s * 1.15, 0.55 - lift + 1.15, wz), "rubber", false, Color(0.07, 0.07, 0.07), 10, Vector3(0, by, PI / 2.0))
		var r2 := RandomNumberGenerator.new()
		r2.seed = int(p.x * 31.0 + p.z)
		w.car_wreck(o + bas * Vector3(4.2, 0, -10.0 + i * 11.0) + Vector3(0, _y(w, o.x, o.z) - o.y, 0), yaw + rng.randf_range(-0.6, 0.6), r2, 3, i == 2)
	# luggage and belongings spilled out
	for i in 18:
		var d := o + bas * Vector3(rng.randf_range(-4, 7), 0, rng.randf_range(-18, 18))
		d.y = _y(w, d.x, d.z)
		var lc: Color = [Color(0.2, 0.25, 0.4), Color(0.5, 0.15, 0.12), Color(0.15, 0.15, 0.15), Color(0.4, 0.35, 0.2), Color(0.6, 0.55, 0.45)][rng.randi() % 5]
		b.box(Vector3(rng.randf_range(0.3, 0.6), rng.randf_range(0.2, 0.35), rng.randf_range(0.4, 0.7)), d + Vector3(0, 0.13, 0), "plaster", Vector3(0, rng.randf() * TAU, rng.randf_range(-0.3, 0.3)), false, lc)
	for i in 4:
		var d := o + bas * Vector3(rng.randf_range(-3, 6), 0, rng.randf_range(-16, 16))
		d.y = _y(w, d.x, d.z)
		_corpse(b, d, rng.randf() * TAU)
	_sign(b, o + bas * Vector3(-3.0, 2.6, 0) + Vector3(0, 0.5, 0), yaw - PI / 2.0, "EVAC ROUTE\nCLOSED")
	b.box(Vector3(0.12, 3.0, 0.12), o + bas * Vector3(-3.0, 1.5, 0), "metal", Vector3.ZERO, false, Color(0.4, 0.4, 0.4))
	w.container("car_trunk", o + bas * Vector3(2.5, 0.2, 2.0), yaw, "wild")
	for i in 3:
		w.spawn_monster("walker", o + bas * Vector3(rng.randf_range(-3, 6), 0.4, rng.randf_range(-12, 12)), -1, {})

static func _farm(w: World, b: WorldBuilder, atmo: Atmosphere, o: Vector3, yaw: float) -> void:
	# burnt farmhouse shell: brick walls with window holes, collapsed roof beams
	var bas := Basis(Vector3.UP, yaw)
	var hw := 5.0
	var hd := 4.0
	var hy := o.y - 0.3
	var corners := [Vector3(-hw, 0, -hd), Vector3(hw, 0, -hd), Vector3(hw, 0, hd), Vector3(-hw, 0, hd)]
	for i in 4:
		var a: Vector3 = o + bas * corners[i]
		var c: Vector3 = o + bas * corners[(i + 1) % 4]
		a.y = hy
		c.y = hy
		var len := a.distance_to(c)
		var holes := [[len * 0.3, 1.0, 1.2], [len * 0.7, 1.0, 1.2]] if i % 2 == 0 else [[len * 0.5, 0.0, 2.1]]
		var hgt := rng.randf_range(2.4, 3.6) if i != 2 else 1.4      # one wall half collapsed
		b.wall(a, c, hgt, 0.3, "brick", Color(0.55, 0.42, 0.36), holes)
	# soot band and charred beams
	for i in 5:
		var p := o + bas * Vector3(-hw + 1.0 + i * 2.0, 0, rng.randf_range(-1.5, 1.5))
		b.box(Vector3(0.22, 0.22, hd * 2.2), Vector3(p.x, hy + rng.randf_range(0.4, 2.8), p.z), "wood", Vector3(rng.randf_range(-0.5, 0.5), yaw, rng.randf_range(-0.3, 0.3)), false, Color(0.12, 0.1, 0.09))
	_rubble(w, b, o.x, o.z, 1.2, "brick")
	b.box(Vector3(1.2, 6.0, 1.2), o + bas * Vector3(hw - 1.0, 3.0 - 0.3, hd - 0.8), "brick", Vector3(0, yaw, 0), true, Color(0.45, 0.35, 0.3))   # chimney stands
	# barn: corrugated sheds leaning, silo
	var barn := o + bas * Vector3(14.0, 0, 3.0)
	barn.y = _y(w, barn.x, barn.z)
	b.box(Vector3(7.0, 4.0, 0.15), barn + Basis(Vector3.UP, yaw) * Vector3(0, 2.0, -4.0), "corrugated", Vector3(0, yaw, 0.08), true, Color(0.55, 0.25, 0.18))
	b.box(Vector3(7.0, 4.0, 0.15), barn + Basis(Vector3.UP, yaw) * Vector3(0, 2.0, 4.0), "corrugated", Vector3(0, yaw, -0.05), true, Color(0.55, 0.25, 0.18))
	b.box(Vector3(0.15, 4.0, 8.0), barn + Basis(Vector3.UP, yaw) * Vector3(3.5, 2.0, 0), "corrugated", Vector3(0, yaw, 0), true, Color(0.5, 0.23, 0.17))
	b.box(Vector3(7.6, 0.12, 5.0), barn + Basis(Vector3.UP, yaw) * Vector3(0, 3.0, 1.5), "corrugated", Vector3(0.35, yaw, 0.1), false, Color(0.45, 0.42, 0.38))
	var silo := o + bas * Vector3(-12.0, 0, 6.0)
	silo.y = _y(w, silo.x, silo.z)
	b.cyl(2.2, 11.0, silo + Vector3(0, 5.4, 0), "corrugated", true, Color(0.6, 0.6, 0.58), 14)
	b.cyl(2.3, 1.2, silo + Vector3(0, 11.4, 0), "metal", false, Color(0.4, 0.35, 0.3), 14, Vector3.ZERO, 0.4)
	# fence posts, hay bales, dead tree in the yard, tractor wreck
	for i in 14:
		var p := o + bas * Vector3(-16.0 + i * 2.6, 0, -10.0)
		p.y = _y(w, p.x, p.z)
		if rng.randf() < 0.8:
			b.box(Vector3(0.14, 1.3, 0.14), p + Vector3(0, 0.6, 0), "wood", Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.2, 0.2)), false, Color(0.4, 0.34, 0.27))
	for i in 5:
		var p := o + bas * Vector3(rng.randf_range(8, 18), 0, rng.randf_range(-8, -5))
		p.y = _y(w, p.x, p.z)
		b.cyl(0.7, 1.2, p + Vector3(0, 0.7, 0), "grass", true, Color(0.72, 0.62, 0.3), 10, Vector3(0, rng.randf() * TAU, PI / 2.0))
	var tp := o + bas * Vector3(6.0, 0, -6.5)
	tp.y = _y(w, tp.x, tp.z)
	b.box(Vector3(1.4, 1.2, 2.6), tp + Vector3(0, 1.0, 0), "rusty", Vector3(0, yaw + 0.7, 0), true, Color(0.5, 0.18, 0.1))
	b.cyl(0.85, 0.5, tp + Basis(Vector3.UP, yaw + 0.7) * Vector3(0.95, 0.85, 0.9), "rubber", false, Color(0.08, 0.08, 0.08), 10, Vector3(0, yaw + 0.7, PI / 2.0))
	b.cyl(0.85, 0.5, tp + Basis(Vector3.UP, yaw + 0.7) * Vector3(-0.95, 0.85, 0.9), "rubber", false, Color(0.08, 0.08, 0.08), 10, Vector3(0, yaw + 0.7, PI / 2.0))
	_dead_tree(w, b, o.x + 9.0, o.z - 12.0, 1.3)
	w.container("locker", o + bas * Vector3(-3.5, 0.0, 2.8) + Vector3(0, hy - o.y + 0.3, 0), yaw, "wild")
	if rng.randf() < 0.6:
		atmo.smoke_column(o + Vector3(0, 2.0, 0), 28.0)
		w.burning_barrel(o + bas * Vector3(1.0, 0, 0) + Vector3(0, hy - o.y, 0))
	w.spawn_monster("walker", o + bas * Vector3(10, 0.4, -2), -1, {})

static func _graves(w: World, b: WorldBuilder, o: Vector3, yaw: float) -> void:
	# field of hasty crosses around a mass grave trench
	var bas := Basis(Vector3.UP, yaw)
	for r in 5:
		for c in 8:
			if rng.randf() < 0.15:
				continue
			var p := o + bas * Vector3(-10.0 + c * 2.8 + rng.randf_range(-0.4, 0.4), 0, -8.0 + r * 3.6)
			p.y = _y(w, p.x, p.z)
			_cross(b, p, yaw + rng.randf_range(-0.15, 0.15))
	var trench := o + bas * Vector3(0, 0, 12.0)
	trench.y = _y(w, trench.x, trench.z)
	b.box(Vector3(14.0, 0.1, 4.0), trench + Vector3(0, 0.02, 0), "dust", Vector3(0, yaw, 0), false, Color(0.12, 0.1, 0.08))
	b.box(Vector3(15.0, 1.0, 1.2), trench + bas * Vector3(0, 0.4, 2.6), "dust", Vector3(0, yaw, 0), true, Color(0.42, 0.36, 0.28))
	for i in 7:
		_body_bag(b, trench + bas * Vector3(-6.0 + i * 2.0, 0.02, rng.randf_range(-1.0, 1.0)), yaw + PI / 2.0 + rng.randf_range(-0.3, 0.3))
	b.box(Vector3(0.12, 0.12, 1.6), trench + bas * Vector3(7.5, 0.6, 1.0), "wood", Vector3(0.8, yaw, 0.2), false, Color(0.4, 0.33, 0.25))   # abandoned shovel
	_sign(b, o + bas * Vector3(0, 2.4, -11.0) + Vector3(0, 0.3, 0), yaw + PI, "FORGIVE US")
	b.box(Vector3(2.8, 1.2, 0.1), o + bas * Vector3(0, 2.4, -10.95) + Vector3(0, 0.3, 0), "wood", Vector3(0, yaw, 0), false, Color(0.75, 0.7, 0.6))
	for s in [-1.0, 1.0]:
		b.box(Vector3(0.12, 3.0, 0.12), o + bas * Vector3(s * 1.2, 1.5, -10.9), "wood", Vector3(0, yaw, 0), false, Color(0.4, 0.33, 0.25))
	_dead_tree(w, b, o.x - 12.0, o.z + 4.0, 1.4)
	_dead_tree(w, b, o.x + 13.0, o.z - 6.0, 1.1)
	w.spawn_monster("walker", trench + Vector3(1, 0.4, 0), -1, {})

static func _camp(w: World, b: WorldBuilder, o: Vector3, yaw: float) -> void:
	# a survivor camp that didn't make it: torn tents, cold fire, a last message
	var bas := Basis(Vector3.UP, yaw)
	var tcols := [Color(0.3, 0.4, 0.25), Color(0.55, 0.3, 0.12), Color(0.2, 0.3, 0.45)]
	for i in 3:
		var a := TAU * i / 3.0
		var p := o + bas * Vector3(cos(a) * 5.0, 0, sin(a) * 5.0)
		p.y = _y(w, p.x, p.z)
		var ty := yaw + a + PI / 2.0
		for s in [-1.0, 1.0]:
			b.box(Vector3(2.6, 0.06, 1.7), p + Basis(Vector3.UP, ty) * Vector3(0, 0.75, s * 0.6), "sandbag", Vector3(s * 0.85, ty, 0), false, tcols[i])
	b.cyl(0.8, 0.12, o + Vector3(0, 0.06, 0), "dust", false, Color(0.08, 0.07, 0.06), 10)
	for i in 6:
		var a := TAU * i / 6.0
		b.box(Vector3(0.3, 0.2, 0.3), o + Vector3(cos(a) * 0.85, 0.1, sin(a) * 0.85), "rock", Vector3(0, a, 0), false, Color(0.5, 0.48, 0.44))
	for i in 3:
		b.cyl(0.05, 1.0, o + Vector3(rng.randf_range(-0.3, 0.3), 0.15, rng.randf_range(-0.3, 0.3)), "wood", false, Color(0.08, 0.07, 0.06), 5, Vector3(PI / 2.0, rng.randf() * TAU, 0))
	_sign(b, o + bas * Vector3(0, 1.6, -7.5) + Vector3(0, 0.2, 0), yaw + PI, "HAVEN IS\nNORTH")
	b.box(Vector3(2.0, 1.0, 0.08), o + bas * Vector3(0, 1.6, -7.45) + Vector3(0, 0.2, 0), "wood", Vector3(0, yaw, 0), false, Color(0.7, 0.62, 0.5))
	b.box(Vector3(0.1, 1.8, 0.1), o + bas * Vector3(0, 0.9, -7.4), "wood", Vector3(0, yaw, 0), false, Color(0.4, 0.33, 0.25))
	for i in 3:
		var p := o + bas * Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6))
		p.y = _y(w, p.x, p.z)
		_corpse(b, p, rng.randf() * TAU)
	w.container("stash", o + bas * Vector3(2.0, 0.1, 1.5), yaw, "wild")

# ---------------- pylon line ----------------
static func _pylons(w: World, b: WorldBuilder) -> void:
	# a high-voltage line crossing the map; some towers buckled, wires sagging or cut
	var path := [Vector2(-255, 75), Vector2(-150, 85), Vector2(-60, 70), Vector2(60, 72), Vector2(160, 40), Vector2(255, 10)]
	var prev := Vector3.INF
	var prev_ok := false
	for i in range(path.size() - 1):
		var a: Vector2 = path[i]
		var c: Vector2 = path[i + 1]
		var n := int(a.distance_to(c) / 45.0)
		for k in n:
			var p2 := a.lerp(c, float(k) / n)
			var ok := absf(p2.x) < 262.0 and w.zone_at(Vector3(p2.x, 0, p2.y)) != "downtown" and w.road_dist(p2.x, p2.y) > 6.0
			var top := Vector3.INF
			if ok:
				var yaw := atan2(c.x - a.x, c.y - a.y)
				var bent := rng.randf() < 0.18
				top = _pylon(w, b, Vector3(p2.x, _y(w, p2.x, p2.y), p2.y), yaw, bent)
				if bent:
					top = Vector3.INF
			if prev != Vector3.INF and top != Vector3.INF and prev_ok:
				_wire(b, prev, top)
			prev = top
			prev_ok = top != Vector3.INF

static func _pylon(w: World, b: WorldBuilder, p: Vector3, yaw: float, bent: bool) -> Vector3:
	var h := 18.0
	var steel := Color(0.4, 0.4, 0.38)
	var lean := Vector3(0.0, yaw, 0.45 if bent else 0.0)
	var bas := Basis.from_euler(lean)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var foot := Vector3(sx * 2.2, 0, sz * 2.2)
			var head := Vector3(sx * 0.6, h, sz * 0.6)
			var mid := (foot + head) * 0.5
			var dir := (head - foot).normalized()
			b.cyl(0.12, foot.distance_to(head), p + bas * mid, "metal", false, steel, 4, _along(bas * dir))
	for k in 5:
		var y := 2.5 + k * 3.2
		var wdt := lerpf(4.4, 1.2, y / h)
		for s in [-1.0, 1.0]:
			b.box(Vector3(wdt, 0.1, 0.1), p + bas * Vector3(0, y, s * wdt * 0.5), "metal", lean + Vector3(0, 0, 0.0), false, steel)
			b.box(Vector3(0.1, 0.1, wdt), p + bas * Vector3(s * wdt * 0.5, y, 0), "metal", lean, false, steel)
		b.box(Vector3(wdt * 1.4, 0.08, 0.08), p + bas * Vector3(0, y + 1.6, wdt * 0.5), "metal", lean + Vector3(0, 0, 0.5), false, steel)
	b.box(Vector3(9.0, 0.3, 0.3), p + bas * Vector3(0, h - 2.0, 0), "metal", Basis.from_euler(lean).rotated(Vector3.UP, PI / 2.0).get_euler(), false, steel)
	b.box(Vector3(1.6, 1.6, 1.6), p + Vector3(0, 0.3, 0), "concrete", Vector3.ZERO, true, Color(0.6, 0.6, 0.58))
	return p + bas * Vector3(0, h - 2.0, 0) + Basis(Vector3.UP, yaw) * Vector3(4.2, -0.4, 0)

static func _wire(b: WorldBuilder, a: Vector3, c: Vector3) -> void:
	var segs := 8
	var sag := a.distance_to(c) * 0.06
	var last := a
	for i in range(1, segs + 1):
		var t := float(i) / segs
		var p := a.lerp(c, t) - Vector3(0, sin(t * PI) * sag, 0)
		var mid := (last + p) * 0.5
		var dir := (p - last)
		b.cyl(0.03, dir.length(), mid, "rubber", false, Color(0.05, 0.05, 0.05), 3, _along(dir))
		last = p

# ---------------- scatter ----------------
static func _scatter(w: World, b: WorldBuilder) -> void:
	var cell := 16.0
	var x := -258.0
	while x < 258.0:
		var z := -258.0
		while z < 258.0:
			var px := x + rng.randf_range(0, cell)
			var pz := z + rng.randf_range(0, cell)
			var roll := rng.randf()
			if roll < 0.62 and _free(w, px, pz, 6.0):
				var k := rng.randf()
				if k < 0.3:
					_dead_tree(w, b, px, pz, rng.randf_range(0.8, 1.3))
				elif k < 0.45:
					_rock(w, b, px, pz, rng.randf_range(0.6, 1.4))
				elif k < 0.55:
					_rubble(w, b, px, pz, rng.randf_range(0.7, 1.2))
				elif k < 0.62:
					_crater(w, b, px, pz, rng.randf_range(2.5, 5.0))
				elif k < 0.7:
					var p := Vector3(px, _y(w, px, pz), pz)
					for i in rng.randi_range(1, 4):
						_drum(b, p + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5)), rng.randf() < 0.4, [Color(0.42, 0.2, 0.12), Color(0.25, 0.35, 0.2), Color(0.5, 0.45, 0.1)][rng.randi() % 3])
				elif k < 0.76:
					var p2 := Vector3(px, _y(w, px, pz), pz)
					var r2 := RandomNumberGenerator.new()
					r2.seed = int(px * 17.0 + pz * 3.0)
					w.car_wreck(p2, rng.randf() * TAU, r2, 3, rng.randf() < 0.5)
				elif k < 0.82:
					_corpse(b, Vector3(px, _y(w, px, pz), pz), rng.randf() * TAU)
				elif k < 0.88:
					# telephone pole, leaning
					var lean := Vector3(rng.randf_range(-0.25, 0.25), rng.randf() * TAU, rng.randf_range(-0.25, 0.25))
					var y := _y(w, px, pz)
					b.cyl(0.14, 7.5, Vector3(px, y + 3.6, pz), "wood", true, Color(0.35, 0.28, 0.22), 6, lean)
					b.box(Vector3(1.6, 0.12, 0.12), Vector3(px, y, pz) + Basis.from_euler(lean) * Vector3(0, 6.8, 0), "wood", lean, false, Color(0.35, 0.28, 0.22))
				elif k < 0.93:
					# tire pile
					var y2 := _y(w, px, pz)
					for i in rng.randi_range(3, 7):
						b.cyl(0.45, 0.28, Vector3(px + rng.randf_range(-0.8, 0.8), y2 + 0.15 + (i % 3) * 0.26, pz + rng.randf_range(-0.8, 0.8)), "rubber", i == 0, Color(0.07, 0.07, 0.07), 10, Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.2, 0.2)))
				else:
					_barricade(b, Vector3(px, _y(w, px, pz), pz), rng.randf() * TAU)
			z += cell
		x += cell

static func _city_smoke(atmo: Atmosphere) -> void:
	# fires still burning in the city and at the base: visible landmarks on the skyline
	for p in [Vector3(-95, 30, -150), Vector3(110, 25, -30), Vector3(40, 40, -190), Vector3(230, 5, -190), Vector3(-130, 10, 0)]:
		atmo.smoke_column(p, 70.0)

# =====================================================================
# Dressing kit. Cosmetic set dressing shared by every location. Each call
# takes its own RandomNumberGenerator so gameplay placement streams (loot,
# monsters, wrecks) never shift, and everything goes through the batcher.
# =====================================================================
const TARP_COLS := [Color(0.16, 0.26, 0.42), Color(0.3, 0.34, 0.2), Color(0.55, 0.3, 0.12), Color(0.42, 0.4, 0.36), Color(0.5, 0.14, 0.1)]
const DRUM_COLS := [Color(0.5, 0.2, 0.12), Color(0.2, 0.3, 0.4), Color(0.62, 0.5, 0.12), Color(0.3, 0.36, 0.26), Color(0.45, 0.44, 0.42)]
const BONE := Color(0.78, 0.74, 0.62)

static func tyre_stack(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, n := 4, collide := false) -> void:
	for i in n:
		var at := p + Vector3(r.randf_range(-0.06, 0.06), 0.11 + i * 0.22, r.randf_range(-0.06, 0.06))
		var rot := Vector3(r.randf_range(-0.05, 0.05), r.randf() * TAU, r.randf_range(-0.05, 0.05))
		b.cyl(0.36, 0.22, at, "rubber", false, Color(0.06, 0.06, 0.06), 10, rot)
		b.cyl(0.2, 0.225, at, "rubber", false, Color(0.015, 0.015, 0.015), 8, rot)
	if collide:
		b.add_box_col(Vector3(0.66, n * 0.22, 0.66), Transform3D(Basis(), p + Vector3(0, n * 0.11, 0)))

static func tyre_flat(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3) -> void:
	var rot := Vector3(r.randf_range(-0.1, 0.1), r.randf() * TAU, r.randf_range(-0.1, 0.1))
	b.cyl(0.36, 0.22, p + Vector3(0, 0.11, 0), "rubber", false, Color(0.06, 0.06, 0.06), 10, rot)
	b.cyl(0.2, 0.225, p + Vector3(0, 0.11, 0), "rubber", false, Color(0.015, 0.015, 0.015), 8, rot)

static func pallet(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, yaw: float, lean := 0.0) -> void:
	var bas := Basis.from_euler(Vector3(lean, yaw, 0))
	var rot := Vector3(lean, yaw, 0)
	var tint := Color(0.52, 0.45, 0.36).darkened(r.randf_range(0.0, 0.3))
	var o := p + (bas * Vector3(0, 0.5, 0) if lean != 0.0 else Vector3.ZERO)
	for i in 5:
		if r.randf() < 0.9:
			b.box(Vector3(1.2, 0.022, 0.11), o + bas * Vector3(0, 0.135, -0.44 + i * 0.22), "wood", rot, false, tint)
	for i in 3:
		b.box(Vector3(0.1, 0.09, 1.0), o + bas * Vector3(-0.5 + i * 0.5, 0.075, 0), "wood", rot, false, tint.darkened(0.15))
		b.box(Vector3(1.2, 0.02, 0.1), o + bas * Vector3(0, 0.02, -0.44 + i * 0.44), "wood", rot, false, tint.darkened(0.1))

static func crate(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, yaw: float, s := 0.7, collide := false) -> void:
	var rot := Vector3(0, yaw, 0)
	var bas := Basis(Vector3.UP, yaw)
	var tint := Color(0.5, 0.42, 0.3).darkened(r.randf_range(0.0, 0.25))
	b.box(Vector3(s, s * 0.8, s), p + Vector3(0, s * 0.4, 0), "wood", rot, collide, tint)
	for sy in [0.12, 0.68]:
		b.box(Vector3(s + 0.04, s * 0.09, s + 0.04), p + Vector3(0, s * sy, 0), "wood", rot, false, tint.darkened(0.3))
	for sx in [-1.0, 1.0]:
		b.box(Vector3(0.04, s * 0.8, s * 0.1), p + bas * Vector3(sx * s * 0.51, s * 0.4, 0), "wood", rot, false, tint.darkened(0.3))
	# lid plank seams, a steel strap and a faded stencil patch
	for k in [-1.0, 1.0]:
		b.box(Vector3(s * 1.0, 0.012, 0.018), p + bas * Vector3(0, s * 0.8 + 0.004, k * s * 0.17), "wood", rot, false, tint.darkened(0.6))
	b.box(Vector3(0.05, s * 0.81, s + 0.014), p + bas * Vector3(s * 0.3, s * 0.4, 0), "rusty", rot, false, Color(0.32, 0.26, 0.22))
	var hsh := int(absf(p.x * 7.0 + p.z * 3.0 + p.y * 11.0) * 10.0)   # no extra rolls: callers' sequences stay put
	if hsh % 10 < 7:
		b.box(Vector3(s * 0.4, s * 0.14, 0.008), p + bas * Vector3(-s * 0.08, s * 0.45, s * 0.5 + 0.004), "paint", rot, false, [Color(0.62, 0.58, 0.46), Color(0.55, 0.2, 0.12), Color(0.2, 0.22, 0.2)][hsh % 3])

static func crate_stack(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, yaw: float, collide := false) -> void:
	var bas := Basis(Vector3.UP, yaw)
	var s := r.randf_range(0.6, 0.85)
	crate(b, r, p, yaw + r.randf_range(-0.1, 0.1), s, collide)
	if r.randf() < 0.7:
		crate(b, r, p + bas * Vector3(s + 0.08, 0, r.randf_range(-0.1, 0.1)), yaw + r.randf_range(-0.2, 0.2), s * r.randf_range(0.8, 1.0), collide)
	if r.randf() < 0.6:
		crate(b, r, p + Vector3(0, s * 0.8, 0) + bas * Vector3(r.randf_range(0.0, 0.3), 0, 0), yaw + r.randf_range(-0.4, 0.4), s * 0.8, false)

static func drum_cluster(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, n := 3, collide := false) -> void:
	for i in n:
		var at := p + Vector3(r.randf_range(-0.9, 0.9), 0, r.randf_range(-0.9, 0.9))
		var col: Color = DRUM_COLS[r.randi() % DRUM_COLS.size()]
		if r.randf() < 0.28:
			b.cyl(0.29, 0.88, at + Vector3(0, 0.29, 0), "rusty", false, col, 10, Vector3(PI / 2.0, r.randf() * TAU, 0))
			if r.randf() < 0.35:
				# something sour leaked out and never dried
				b.cyl(r.randf_range(0.5, 0.9), 0.02, at + Vector3(r.randf_range(-0.4, 0.4), 0.015, r.randf_range(-0.4, 0.4)), "glow_green", false, Color(1, 1, 1), 9)
		else:
			b.cyl(0.29, 0.88, at + Vector3(0, 0.44, 0), "rusty", collide, col, 10)
			for ry in [0.3, 0.6]:
				b.cyl(0.3, 0.035, at + Vector3(0, ry, 0), "rusty", false, col.darkened(0.3), 10)
			b.cyl(0.25, 0.02, at + Vector3(0, 0.885, 0), "rusty", false, col.darkened(0.45), 10)

# A sheet stretched between four poles (awning / windbreak), sagging to one side.
static func tarp(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, yaw: float, size := Vector2(3.0, 2.4), h := 2.2) -> void:
	var bas := Basis(Vector3.UP, yaw)
	var col: Color = TARP_COLS[r.randi() % TARP_COLS.size()]
	var sag := r.randf_range(0.12, 0.3) * (1.0 if r.randf() < 0.5 else -1.0)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var ph: float = h + sx * sag * size.x * 0.5
			b.cyl(0.04, ph, p + bas * Vector3(sx * size.x * 0.5, ph * 0.5, sz * size.y * 0.5), "wood", false, Color(0.4, 0.33, 0.26), 5, Vector3(r.randf_range(-0.04, 0.04), 0, r.randf_range(-0.04, 0.04)))
	b.box(Vector3(size.x + 0.3, 0.03, size.y + 0.3), p + Vector3(0, h, 0), "sandbag", Vector3(0, yaw, sag), false, col)
	# a torn strip hanging off one edge
	b.box(Vector3(0.03, r.randf_range(0.4, 0.9), size.y * r.randf_range(0.3, 0.7)), p + bas * Vector3(-size.x * 0.5 - 0.1, h - sag * size.x * 0.5 - 0.3, r.randf_range(-0.3, 0.3)), "sandbag", Vector3(0, yaw, r.randf_range(-0.1, 0.1)), false, col.darkened(0.15))

static func tent(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, yaw: float) -> void:
	var bas := Basis(Vector3.UP, yaw)
	var col: Color = TARP_COLS[r.randi() % TARP_COLS.size()]
	for s in [-1.0, 1.0]:
		b.box(Vector3(2.6, 0.04, 1.75), p + bas * Vector3(0, 0.72, s * 0.62), "sandbag", Vector3(s * 0.85, yaw, 0), false, col.darkened(0.1 if s > 0.0 else 0.0))
	b.cyl(0.03, 2.7, p + Vector3(0, 1.38, 0), "wood", false, Color(0.38, 0.3, 0.24), 5, Vector3(0, yaw, PI / 2.0))
	b.box(Vector3(1.7, 0.08, 0.6), p + bas * Vector3(0.1, 0.05, 0), "carpet", Vector3(0, yaw, 0), false, Color(0.36, 0.3, 0.24))

static func jersey(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, yaw: float, collide := true, tipped := false) -> void:
	var rot := Vector3(0, yaw, 1.35 if tipped else 0.0)
	var bas := Basis.from_euler(rot)
	var o := p + (Vector3(0, 0.28, 0) if tipped else Vector3.ZERO)
	var tint := Color(0.7, 0.69, 0.65).darkened(r.randf_range(0.0, 0.2))
	b.box(Vector3(0.6, 0.24, 3.0), o + bas * Vector3(0, 0.12, 0), "concrete", rot, false, tint)
	b.box(Vector3(0.4, 0.4, 3.0), o + bas * Vector3(0, 0.42, 0), "concrete", rot, false, tint)
	b.box(Vector3(0.22, 0.26, 3.0), o + bas * Vector3(0, 0.72, 0), "concrete", rot, false, tint.lightened(0.05))
	if r.randf() < 0.5:
		# what is left of the hazard paint
		for k in 3:
			b.box(Vector3(0.41, 0.2, 0.3), o + bas * Vector3(0, 0.44, -1.0 + k * 1.0), "paint", rot, false, Color(0.7, 0.52, 0.1))
	if collide:
		b.add_box_col(Vector3(0.6, 0.85, 3.0), Transform3D(Basis(Vector3.UP, yaw), p + Vector3(0, 0.42, 0)))

static func sandbags(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, yaw: float, length := 3.0, rows := 3, collide := true) -> void:
	var bas := Basis(Vector3.UP, yaw)
	var n := int(length / 0.72)
	for row in rows:
		for i in n - (row % 2):
			var x := -length * 0.5 + 0.36 + i * 0.72 + (0.36 if row % 2 == 1 else 0.0)
			b.box(Vector3(0.7, 0.24, 0.4), p + bas * Vector3(x, 0.12 + row * 0.23, r.randf_range(-0.03, 0.03)), "sandbag", Vector3(r.randf_range(-0.05, 0.05), yaw + r.randf_range(-0.08, 0.08), 0), false, Color(0.8, 0.74, 0.58).darkened(r.randf_range(0.0, 0.25)))
	if collide:
		b.add_box_col(Vector3(length, rows * 0.23, 0.45), Transform3D(bas, p + Vector3(0, rows * 0.115, 0)))

# Wind-blown litter along a line: paper, cardboard, cans, bottles, plastic.
static func trash_drift(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, yaw: float, length := 4.0, width := 0.9, n := 10) -> void:
	var bas := Basis(Vector3.UP, yaw)
	var papers := [Color(0.7, 0.68, 0.6), Color(0.56, 0.54, 0.5), Color(0.62, 0.5, 0.34), Color(0.5, 0.28, 0.22), Color(0.3, 0.38, 0.46), Color(0.64, 0.6, 0.3)]
	for i in n:
		var at := p + bas * Vector3(r.randf_range(-length * 0.5, length * 0.5), 0.0, r.randf_range(-width * 0.5, width * 0.5))
		var k := r.randf()
		var col: Color = papers[r.randi() % papers.size()]
		if k < 0.55:
			b.box(Vector3(r.randf_range(0.18, 0.42), 0.012, r.randf_range(0.14, 0.3)), at + Vector3(0, 0.012 + r.randf() * 0.02, 0), "paint", Vector3(r.randf_range(-0.25, 0.25), r.randf() * TAU, r.randf_range(-0.25, 0.25)), false, col)
		elif k < 0.75:
			b.box(Vector3(r.randf_range(0.3, 0.6), r.randf_range(0.03, 0.2), r.randf_range(0.25, 0.5)), at + Vector3(0, 0.06, 0), "wood", Vector3(r.randf_range(-0.2, 0.2), r.randf() * TAU, 0), false, Color(0.62, 0.5, 0.36))
		elif k < 0.9:
			b.cyl(0.035, 0.12, at + Vector3(0, 0.035, 0), "rusty", false, Color(0.6, 0.56, 0.5), 6, Vector3(PI / 2.0, r.randf() * TAU, 0))
		else:
			b.cyl(0.04, 0.24, at + Vector3(0, 0.04, 0), "glass_tint", false, Color(0.3, 0.42, 0.24), 6, Vector3(PI / 2.0, r.randf() * TAU, 0))

static func scrap_pile(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, s := 1.0, collide := false) -> void:
	for i in r.randi_range(6, 10):
		var k := r.randf()
		var at := p + Vector3(r.randf_range(-1.1, 1.1) * s, r.randf_range(0.05, 0.6) * s, r.randf_range(-1.1, 1.1) * s)
		var rot := Vector3(r.randf_range(-0.7, 0.7), r.randf() * TAU, r.randf_range(-0.7, 0.7))
		if k < 0.45:
			b.box(Vector3(r.randf_range(0.6, 1.6) * s, 0.04, r.randf_range(0.5, 1.1) * s), at, "corrugated", rot, false, Color.from_hsv(r.randf_range(0.02, 0.1), r.randf_range(0.2, 0.5), r.randf_range(0.35, 0.6)))
		elif k < 0.75:
			b.cyl(r.randf_range(0.03, 0.07), r.randf_range(1.0, 2.4) * s, at, "rusty", false, Color(0.4, 0.32, 0.26), 5, rot)
		else:
			b.box(Vector3(r.randf_range(0.3, 0.7), r.randf_range(0.2, 0.5), r.randf_range(0.3, 0.7)) * s, at, "rusty", rot, false, Color(0.38, 0.36, 0.34))
	if collide:
		b.add_box_col(Vector3(1.8 * s, 0.7 * s, 1.8 * s), Transform3D(Basis(), p + Vector3(0, 0.35 * s, 0)))

static func rubble_heap(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, s := 1.0, key := "concrete", tint := Color(0.62, 0.6, 0.56)) -> void:
	for i in r.randi_range(7, 12):
		var sz := Vector3(r.randf_range(0.25, 1.1), r.randf_range(0.15, 0.5), r.randf_range(0.25, 0.9)) * s
		var d := r.randf() * 1.6 * s
		var a := r.randf() * TAU
		b.box(sz, p + Vector3(cos(a) * d, sz.y * 0.35 + maxf(0.0, 0.5 * s - d * 0.35), sin(a) * d), key, Vector3(r.randf_range(-0.5, 0.5), r.randf() * TAU, r.randf_range(-0.5, 0.5)), false, tint.darkened(r.randf_range(0.0, 0.25)))
	for i in 3:
		b.cyl(0.018, r.randf_range(0.7, 1.5) * s, p + Vector3(r.randf_range(-0.8, 0.8) * s, 0.5 * s, r.randf_range(-0.8, 0.8) * s), "rusty", false, Color(0.4, 0.24, 0.16), 4, Vector3(r.randf_range(-0.9, 0.9), 0, r.randf_range(-0.9, 0.9)))
	# dust skirt so the pile sits in the ground instead of on it
	b.cyl(2.0 * s, 0.03, p + Vector3(0, 0.015, 0), "dust", false, Color(0.5, 0.47, 0.42), 9)

static func skeleton(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, yaw: float) -> void:
	var bas := Basis(Vector3.UP, yaw)
	var c := BONE.darkened(r.randf_range(0.0, 0.2))
	b.box(Vector3(0.17, 0.16, 0.2), p + bas * Vector3(r.randf_range(-0.1, 0.1), 0.08, -0.62), "plaster", Vector3(r.randf_range(-0.3, 0.3), yaw + r.randf_range(-0.6, 0.6), 0), false, c)
	b.box(Vector3(0.05, 0.05, 0.5), p + bas * Vector3(0, 0.04, -0.25), "plaster", Vector3(0, yaw, 0), false, c)
	for i in 4:
		b.box(Vector3(0.36 - i * 0.03, 0.035, 0.035), p + bas * Vector3(0, 0.07, -0.42 + i * 0.09), "plaster", Vector3(0, yaw + r.randf_range(-0.1, 0.1), 0), false, c)
	b.box(Vector3(0.3, 0.07, 0.14), p + bas * Vector3(0, 0.05, 0.04), "plaster", Vector3(0, yaw, 0), false, c)
	for s in [-1.0, 1.0]:
		var la: float = float(s) * r.randf_range(0.05, 0.5)
		b.box(Vector3(0.05, 0.05, 0.44), p + bas * Vector3(s * 0.12 + sin(la) * 0.22, 0.03, 0.3), "plaster", Vector3(0, yaw + la, 0), false, c)
		b.box(Vector3(0.04, 0.04, 0.4), p + bas * Vector3(s * 0.12 + sin(la) * 0.5, 0.03, 0.7), "plaster", Vector3(0, yaw + la * 0.5, 0), false, c)
		var aa: float = float(s) * r.randf_range(0.4, 1.4)
		b.box(Vector3(0.04, 0.04, 0.32), p + bas * Vector3(s * 0.2 + sin(aa) * 0.16, 0.03, -0.36 + cos(aa) * 0.16), "plaster", Vector3(0, yaw + aa, 0), false, c)
	# rags of whatever they were wearing
	if r.randf() < 0.7:
		b.box(Vector3(0.5, 0.02, 0.6), p + bas * Vector3(0.05, 0.012, -0.1), "carpet", Vector3(0, yaw + 0.2, 0), false, Color(0.2, 0.2, 0.22).lerp(Color(0.3, 0.16, 0.12), r.randf()))

# A sagging line between two points (power line, rope, clothesline).
static func cable(b: WorldBuilder, a: Vector3, c: Vector3, sag := 0.08, radius := 0.02, segs := 7, col := Color(0.04, 0.04, 0.04)) -> void:
	var drop := a.distance_to(c) * sag
	var last := a
	for i in range(1, segs + 1):
		var t := float(i) / segs
		var p := a.lerp(c, t) - Vector3(0, sin(t * PI) * drop, 0)
		var dir := p - last
		b.cyl(radius, dir.length(), (last + p) * 0.5, "rubber", false, col, 3, _along(dir))
		last = p

# Scavenged bulbs strung on a wire. Emissive only: no real lights are spent on them.
static func string_lights(b: WorldBuilder, r: RandomNumberGenerator, a: Vector3, c: Vector3, sag := 0.1) -> void:
	cable(b, a, c, sag, 0.012, 8)
	var n := int(a.distance_to(c) / 1.3)
	var drop := a.distance_to(c) * sag
	for i in range(1, n):
		if r.randf() < 0.2:
			continue
		var t := float(i) / n
		var p := a.lerp(c, t) - Vector3(0, sin(t * PI) * drop + 0.07, 0)
		b.box(Vector3(0.07, 0.09, 0.07), p, "glow_orange" if r.randf() < 0.7 else "glow_yellow", Vector3.ZERO, false)

# Laundry / rag line.
static func rag_line(b: WorldBuilder, r: RandomNumberGenerator, a: Vector3, c: Vector3) -> void:
	cable(b, a, c, 0.06, 0.012, 6, Color(0.3, 0.27, 0.22))
	var d := c - a
	var yaw := atan2(d.x, d.z) + PI * 0.5
	var n := int(d.length() / 0.8)
	for i in range(1, n):
		if r.randf() < 0.35:
			continue
		var t := float(i) / n
		var hh := r.randf_range(0.35, 0.8)
		var p := a.lerp(c, t) - Vector3(0, sin(t * PI) * d.length() * 0.06 + hh * 0.5, 0)
		b.box(Vector3(r.randf_range(0.3, 0.6), hh, 0.02), p, "sandbag", Vector3(r.randf_range(-0.12, 0.12), yaw, 0), false, Color.from_hsv(r.randf(), r.randf_range(0.1, 0.4), r.randf_range(0.3, 0.6)))

# Scavenger paint: an X, an arrow or a tally on a vertical face. `n` is the outward normal.
static func paint_mark(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, n: Vector3, kind := -1, s := 1.0) -> void:
	var yaw := atan2(n.x, n.z)
	var o := p + n * 0.02
	var col: Color = [Color(0.72, 0.7, 0.62), Color(0.62, 0.1, 0.07), Color(0.75, 0.56, 0.1), Color(0.08, 0.08, 0.08)][r.randi() % 4]
	var k := kind if kind >= 0 else r.randi() % 4
	var bas := Basis(Vector3.UP, yaw)
	match k:
		0:
			for a in [0.785, -0.785]:
				b.box(Vector3(1.3 * s, 0.13 * s, 0.02), o, "paint", (bas * Basis(Vector3(0, 0, 1), a)).get_euler(), false, col)
		1:
			var dirx := 1.0 if r.randf() < 0.5 else -1.0
			b.box(Vector3(1.4 * s, 0.13 * s, 0.02), o, "paint", Vector3(0, yaw, 0), false, col)
			for a in [0.7, -0.7]:
				b.box(Vector3(0.5 * s, 0.13 * s, 0.02), o + bas * Vector3(dirx * 0.55 * s, sin(a) * 0.16 * s, 0), "paint", (bas * Basis(Vector3(0, 0, 1), -a * dirx)).get_euler(), false, col)
		2:
			var cnt := r.randi_range(3, 9)
			for i in cnt:
				if i % 5 == 4:
					b.box(Vector3(0.62 * s, 0.07 * s, 0.02), o + bas * Vector3((i - 2.5 - cnt * 0.5) * 0.14 * s, 0, 0), "paint", (bas * Basis(Vector3(0, 0, 1), 0.5)).get_euler(), false, col)
				else:
					b.box(Vector3(0.07 * s, 0.42 * s, 0.02), o + bas * Vector3((i - cnt * 0.5) * 0.14 * s, r.randf_range(-0.03, 0.03), 0), "paint", (bas * Basis(Vector3(0, 0, 1), r.randf_range(-0.1, 0.1))).get_euler(), false, col)
		_:
			# a ring with a slash: keep out
			for i in 8:
				var a2 := TAU * i / 8.0
				b.box(Vector3(0.36 * s, 0.11 * s, 0.02), o + bas * Vector3(cos(a2) * 0.45 * s, sin(a2) * 0.45 * s, 0), "paint", (bas * Basis(Vector3(0, 0, 1), a2 + PI * 0.5)).get_euler(), false, col)
			b.box(Vector3(0.9 * s, 0.11 * s, 0.02), o, "paint", (bas * Basis(Vector3(0, 0, 1), 0.785)).get_euler(), false, col)
	# a drip or two running off it
	for i in 2:
		b.box(Vector3(0.035 * s, r.randf_range(0.2, 0.7) * s, 0.02), o + bas * Vector3(r.randf_range(-0.5, 0.5) * s, -0.4 * s, 0), "paint", Vector3(0, yaw, 0), false, col)

# Dead creeper climbing a wall: overlapping leaf mats and bare stems. `n` is the outward normal.
static func creeper(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, n: Vector3, width := 3.0, height := 5.0) -> void:
	var yaw := atan2(n.x, n.z)
	var bas := Basis(Vector3.UP, yaw)
	var dead := r.randf() < 0.5
	# a few stems wander up the wall; small leaf clumps hang off them, thinning with height
	for s in r.randi_range(2, 4):
		var x := r.randf_range(-width * 0.35, width * 0.35)
		var top := height * r.randf_range(0.45, 1.0)
		var y := 0.0
		while y < top:
			var step := r.randf_range(0.35, 0.6)
			var nx := x + r.randf_range(-0.28, 0.28)
			var seg := Vector3(nx - x, step, 0)
			b.box(Vector3(0.035, seg.length() + 0.04, 0.035), p + n * 0.03 + bas * Vector3((x + nx) * 0.5, y + step * 0.5, 0), "bark", (bas * Basis(Vector3(0, 0, 1), -atan2(seg.x, seg.y))).get_euler(), false, Color(0.28, 0.24, 0.2))
			var thin := 1.0 - y / top
			# leaf clumps (instanced, see _ivy_mesh): thick low down, thinning with height
			var clumps := r.randi_range(3, 6) if r.randf() < 0.4 + thin * 0.55 else 0
			for q in clumps:
				# linear albedo: dark, dusty olive; dead runs go a dry rust-brown
				var col := Color(0.045, 0.06, 0.025).lerp(Color(0.085, 0.095, 0.045), r.randf())
				if dead or r.randf() < 0.3:
					col = Color(0.12, 0.06, 0.025).lerp(Color(0.16, 0.1, 0.045), r.randf())
				col = col.darkened(r.randf_range(0.0, 0.3))
				var at := p + n * 0.04 + bas * Vector3(nx + r.randf_range(-0.45, 0.45), y + r.randf_range(-0.1, 0.5), 0)
				var ib := (bas * Basis(Vector3(0, 0, 1), r.randf() * TAU)).scaled(Vector3.ONE * r.randf_range(0.7, 1.35) * (0.75 + thin * 0.45))
				tufts.append([2, Transform3D(ib, at), col])
			x = nx
			y += step

# ---------------- ground litter ----------------
# Small stuff lying on the open ground, close to the player: gravel and stones, flakes of
# rusted sheet, paper and cardboard, cans, dead branches and fallen logs. All instanced
# (one MultiMesh per kind per 40 m chunk, short visibility ranges, no shadows except the
# logs), drawn with the same weathered world materials as everything else.
const LIT_ROCK := 0
const LIT_SCRAP := 1
const LIT_PAPER := 2
const LIT_CAN := 3
const LIT_BRANCH := 4
const LIT_LOG := 5
const LIT_MAT := ["rock", "rusty", "paint", "metal", "bark", "bark"]
const LIT_RANGE := [70.0, 55.0, 45.0, 40.0, 70.0, 130.0]
static var litter: Array = []     # [kind, Transform3D, Color]

static func litter_add(kind: int, xf: Transform3D, col: Color) -> void:
	litter.append([kind, xf, col])

# vertex colour darkens towards the underside: cheap contact shade for shadowless props
static func _ao(st: SurfaceTool, y: float, lo: float, hi: float) -> void:
	var k := clampf((y - lo) / maxf(0.001, hi - lo), 0.0, 1.0)
	var v := lerpf(0.45, 1.0, k)
	st.set_color(Color(v, v, v))

static func _rock_mesh() -> ArrayMesh:
	# a lumpy, flat-bottomed icosphere (one subdivision), faceted
	var t := (1.0 + sqrt(5.0)) * 0.5
	var vs: Array[Vector3] = [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0), Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t), Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	var fs: Array = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
	var mid := {}
	var f2: Array = []
	for f in fs:
		var m: Array[int] = []
		for e in [[f[0], f[1]], [f[1], f[2]], [f[2], f[0]]]:
			var key := "%d_%d" % [mini(e[0], e[1]), maxi(e[0], e[1])]
			if not mid.has(key):
				vs.append((vs[e[0]] + vs[e[1]]) * 0.5)
				mid[key] = vs.size() - 1
			m.append(int(mid[key]))
		f2.append([f[0], m[0], m[2]])
		f2.append([f[1], m[1], m[0]])
		f2.append([f[2], m[2], m[1]])
		f2.append([m[0], m[1], m[2]])
	var r := RandomNumberGenerator.new()
	r.seed = 3131
	var pv: Array[Vector3] = []
	for v in vs:
		var d := v.normalized()
		var p := d * r.randf_range(0.8, 1.12) * Vector3(1.0, 0.62, 0.85)
		p.y = maxf(p.y, -0.18)
		pv.append(p * 0.5)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for f in f2:
		var a: Vector3 = pv[f[0]]
		var b2: Vector3 = pv[f[1]]
		var c: Vector3 = pv[f[2]]
		var n := (c - a).cross(b2 - a).normalized()
		if n.dot(a + b2 + c) < 0.0:
			n = -n
			var tmp := b2
			b2 = c
			c = tmp
		# Godot front faces wind clockwise seen from outside: (b2-a)x(c-a) = -n
		for p in [a, b2, c]:
			st.set_normal(n)
			_ao(st, p.y, -0.1, 0.25)
			st.add_vertex(p)
	return st.commit()

static func _quad2(st: SurfaceTool, a: Vector3, b2: Vector3, c: Vector3, d: Vector3, lo: float, hi: float) -> void:
	# both sides, so thin sheets never vanish edge-on
	var n := (b2 - a).cross(d - a).normalized()
	for tri in [[a, b2, c, n], [a, c, d, n], [a, c, b2, -n], [a, d, c, -n]]:
		for i in 3:
			st.set_normal(tri[3])
			_ao(st, (tri[i] as Vector3).y, lo, hi)
			st.add_vertex(tri[i])

static func _scrap_mesh() -> ArrayMesh:
	# a torn, bent flake of sheet metal: two panels folded along a crease
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_quad2(st, Vector3(-0.5, 0.02, -0.3), Vector3(0.05, 0.02, -0.36), Vector3(0.0, 0.03, 0.34), Vector3(-0.42, 0.01, 0.22), -0.02, 0.2)
	_quad2(st, Vector3(0.05, 0.02, -0.36), Vector3(0.46, 0.16, -0.22), Vector3(0.38, 0.2, 0.18), Vector3(0.0, 0.03, 0.34), -0.02, 0.2)
	return st.commit()

static func _paper_mesh() -> ArrayMesh:
	# a crumpled sheet: a low tent of creased panels
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c := Vector3(0.02, 0.035, -0.01)
	var rim: Array[Vector3] = [Vector3(-0.15, 0.005, -0.11), Vector3(0.0, 0.02, -0.14), Vector3(0.14, 0.01, -0.12), Vector3(0.16, 0.004, 0.1), Vector3(-0.13, 0.008, 0.12)]
	for i in rim.size():
		var a := rim[i]
		var b2 := rim[(i + 1) % rim.size()]
		var n := (b2 - a).cross(c - a).normalized()
		if n.y < 0.0:
			n = -n
		for tri in [[a, c, b2, n], [a, b2, c, -n]]:
			for k in 3:
				st.set_normal(tri[3])
				_ao(st, (tri[k] as Vector3).y, -0.03, 0.05)
				st.add_vertex(tri[k])
	return st.commit()

static func _tube(st: SurfaceTool, a: Vector3, c: Vector3, r0: float, r1: float, sides: int, caps: bool) -> void:
	var ax := (c - a).normalized()
	var u := ax.cross(Vector3.UP if absf(ax.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := ax.cross(u)
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		var q: Array[Vector3] = [a + d0 * r0, a + d1 * r0, c + d1 * r1, c + d0 * r1]
		var nn: Array[Vector3] = [d0, d1, d1, d0]
		# wind so the face points outward (Godot: clockwise front faces)
		var fn := (q[1] - q[0]).cross(q[2] - q[0])
		var order: Array = [0, 2, 1, 0, 3, 2] if fn.dot(d0 + d1) > 0.0 else [0, 1, 2, 0, 2, 3]
		for k in order:
			st.set_normal(nn[k])
			_ao(st, q[k].y, -0.05, maxf(r0, r1) * 1.6)
			st.add_vertex(q[k])
		if caps:
			for e in [[a, d0 * r0, d1 * r0, -ax], [c, d1 * r1, d0 * r1, ax]]:
				var o: Vector3 = e[0]
				var tri: Array[Vector3] = [o, o + (e[1] as Vector3), o + (e[2] as Vector3)]
				var cn := (tri[1] - tri[0]).cross(tri[2] - tri[0])
				if cn.dot(e[3]) > 0.0:
					tri = [o, o + (e[2] as Vector3), o + (e[1] as Vector3)]
				for p in tri:
					st.set_normal(e[3])
					st.set_color(Color(0.8, 0.7, 0.55))   # pale cut end
					st.add_vertex(p)

static func _can_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# lying on its side, a little crushed
	_tube(st, Vector3(-0.06, 0.032, 0), Vector3(0.06, 0.028, 0.005), 0.033, 0.03, 7, true)
	return st.commit()

static func _branch_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a := Vector3(-0.8, 0.04, 0)
	var m := Vector3(0.1, 0.05, 0.08)
	var e := Vector3(0.9, 0.07, -0.05)
	_tube(st, a, m, 0.045, 0.035, 5, false)
	_tube(st, m, e, 0.035, 0.012, 5, false)
	_tube(st, m, m + Vector3(0.35, 0.12, 0.42), 0.022, 0.008, 4, false)
	_tube(st, a + Vector3(0.4, 0, 0), a + Vector3(0.75, 0.15, -0.3), 0.02, 0.008, 4, false)
	return st.commit()

static func _log_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# a fallen trunk half sunk into the litter, with snapped-off limbs
	_tube(st, Vector3(-1.6, 0.14, 0), Vector3(1.6, 0.11, 0.06), 0.24, 0.17, 8, true)
	_tube(st, Vector3(0.4, 0.2, 0.1), Vector3(0.75, 0.55, 0.55), 0.06, 0.035, 5, true)
	_tube(st, Vector3(-0.7, 0.18, -0.12), Vector3(-0.95, 0.25, -0.6), 0.05, 0.03, 5, true)
	return st.commit()

static func _lit_ok(w: World, x: float, z: float) -> bool:
	for poi in w.pois:
		if Vector2(x - poi.pos.x, z - poi.pos.z).length() < float(poi.r) * 0.85:
			return false
	return true

# Haven's yard: keep off the paths, the buildings and the campfire ring
const HAVEN_KEEP := [Rect2(-3.4, -36, 6.8, 72), Rect2(-36, -3.4, 72, 6.8), Rect2(15, -30, 14, 14), Rect2(-29, -30, 14, 14), Rect2(-29, 13, 14, 14), Rect2(14, 15, 16, 14), Rect2(-6, -3, 12, 12), Rect2(-11, 8, 6, 6), Rect2(-8, 27, 12, 6), Rect2(27, 27, 6, 6), Rect2(20, -4, 9, 11), Rect2(4, -31, 7, 6)]
static func _haven_ok(x: float, z: float) -> bool:
	var lx := x - World.HAVEN.x
	var lz := z - World.HAVEN.z
	if absf(lx) > 33.5 or absf(lz) > 33.5:
		return false
	for rc in HAVEN_KEEP:
		if (rc as Rect2).has_point(Vector2(lx, lz)):
			return false
	return true

static func _scatter_litter(w: World) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 8123
	var wtex := Shaders.weather_tex()
	var wt: Image = wtex.get_image() if wtex != null else null
	if wt != null and wt.is_compressed():
		wt = null
	var cell := 4.0
	var x := -296.0
	while x < 296.0:
		var z := -296.0
		while z < 296.0:
			var cx := x + cell * 0.5
			var cz := z + cell * 0.5
			z += cell
			var zone := w.zone_at(Vector3(cx, 0, cz))
			var haven := zone == "haven"
			if not (haven or zone == "wild" or zone == "forest" or zone == "raider"):
				continue
			if zone == "raider" and Vector2(cx - World.RAIDERS.x, cz - World.RAIDERS.z).length() < 38.0:
				continue
			var rd := w.road_dist(cx, cz)
			var fw := w._forest_w(cx, cz)
			# clumping: gravel beds and junk drifts, sparse between
			var clump := 0.5
			if wt != null:
				var px := posmod(int(cx * 2.5), wt.get_width())
				var pz := posmod(int(cz * 2.5), wt.get_height())
				clump = wt.get_pixel(px, pz).r
			var verge := 1.0 if rd < 16.0 else 0.0
			var n_rock := int(r.randf() * (1.6 + clump * clump * 16.0) * (0.8 if haven else 1.0) * (0.9 if fw > 0.5 else 1.0))
			var n_junk := int(r.randf() * (0.9 + verge * 2.0 + (2.2 if haven else 0.0) + (0.8 if zone == "raider" else 0.0)) * (0.4 if fw > 0.5 else 1.0) + 0.15)
			var n_wood := int(r.randf() * fw * 4.0) if not haven else 0
			for i in n_rock + n_junk + n_wood:
				var lx := cx + r.randf_range(-cell * 0.5, cell * 0.5)
				var lz := cz + r.randf_range(-cell * 0.5, cell * 0.5)
				if haven:
					if not _haven_ok(lx, lz):
						continue
				elif not _lit_ok(w, lx, lz):
					continue
				var kind := LIT_ROCK
				if i >= n_rock + n_junk:
					kind = LIT_LOG if r.randf() < 0.08 else LIT_BRANCH
				elif i >= n_rock:
					var k := r.randf()
					kind = LIT_SCRAP if k < 0.4 else (LIT_PAPER if k < 0.78 else LIT_CAN)
				if not haven and rd < (5.4 if kind != LIT_PAPER else 4.0):
					continue
				var y := World.HAVEN.y + 0.06 if haven else w.ground_y(lx, lz)
				if not haven and y < World.WATER_Y + 0.2:
					continue
				var yaw := r.randf() * TAU
				var s := 1.0
				var col := Color(1, 1, 1)
				var tilt := Vector3.ZERO
				var sy := 1.0
				match kind:
					LIT_ROCK:
						s = r.randf_range(0.12, 0.42) if r.randf() < 0.82 else r.randf_range(0.5, 1.1)
						col = Color(0.62, 0.58, 0.52).darkened(r.randf_range(0.0, 0.35))
						if fw > 0.5:
							col = col.lerp(Color(0.36, 0.38, 0.26), 0.35)   # mossy
						tilt = Vector3(r.randf_range(-0.3, 0.3), 0, r.randf_range(-0.3, 0.3))
						sy = r.randf_range(0.6, 1.25)
						y -= s * 0.1
					LIT_SCRAP:
						s = r.randf_range(0.5, 1.3)
						col = [Color(0.55, 0.36, 0.25), Color(0.42, 0.4, 0.36), Color(0.5, 0.3, 0.2), Color(0.32, 0.36, 0.32)][r.randi() % 4]
						tilt = Vector3(r.randf_range(-0.1, 0.1), 0, r.randf_range(-0.1, 0.1))
					LIT_PAPER:
						s = r.randf_range(0.7, 1.6)
						col = [Color(0.66, 0.62, 0.52), Color(0.55, 0.45, 0.32), Color(0.45, 0.4, 0.34), Color(0.6, 0.56, 0.5)][r.randi() % 4]
					LIT_CAN:
						s = r.randf_range(0.9, 1.3)
						col = ([Color(0.5, 0.18, 0.12), Color(0.56, 0.54, 0.5), Color(0.2, 0.3, 0.36), Color(0.55, 0.45, 0.15)][r.randi() % 4] as Color).darkened(r.randf_range(0.1, 0.4))
					LIT_BRANCH:
						s = r.randf_range(0.7, 1.5)
						col = Color(0.42, 0.36, 0.3).darkened(r.randf_range(0.0, 0.3))
					LIT_LOG:
						s = r.randf_range(0.8, 1.3)
						col = Color(0.46, 0.4, 0.34).darkened(r.randf_range(0.0, 0.25))
						# follow the slope along the trunk
						var ax := Vector3(cos(yaw), 0, -sin(yaw)) * 1.5
						var gx := w.ground_y(lx + ax.x, lz + ax.z) - w.ground_y(lx - ax.x, lz - ax.z)
						tilt = Vector3(0, 0, atan2(gx, 3.0 * s))
						y -= 0.06
				var bas := Basis.from_euler(Vector3(0, yaw, 0)) * Basis.from_euler(tilt)
				bas = bas.scaled(Vector3(s, s * sy, s))
				litter_add(kind, Transform3D(bas, Vector3(lx, y, lz)), col)
		x += cell

static func commit_litter(w: World, b: WorldBuilder) -> void:
	if litter.is_empty() or Combat.low_fx():
		litter.clear()
		return
	var cs := 40.0
	var groups := {}
	for t in litter:
		var xf: Transform3D = t[1]
		var key := "%d|%d|%d" % [int(t[0]), int(floor(xf.origin.x / cs)), int(floor(xf.origin.z / cs))]
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(t)
	var meshes := [_rock_mesh(), _scrap_mesh(), _paper_mesh(), _can_mesh(), _branch_mesh(), _log_mesh()]
	for key in groups:
		var items: Array = groups[key]
		var kind := int(items[0][0])
		var centre := Vector3.ZERO
		for it in items:
			centre += (it[1] as Transform3D).origin
		centre /= float(items.size())
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = meshes[kind]
		mm.instance_count = items.size()
		for i in items.size():
			var ixf: Transform3D = items[i][1]
			ixf.origin -= centre
			mm.set_instance_transform(i, ixf)
			mm.set_instance_color(i, items[i][2])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = b.material(String(LIT_MAT[kind]))
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind == LIT_LOG else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = float(LIT_RANGE[kind])
		mmi.visibility_range_end_margin = 10.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		w.add_child(mmi)
		mmi.position = centre
	if OS.get_environment("RT_DEBUG_FPS") == "1":
		print("RTLITTER items=", litter.size(), " groups=", groups.size())
	litter.clear()
