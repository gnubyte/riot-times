class_name PoiWilds
extends RefCounted
# PINEWOOD (forest, lake + dock, cabins, ranger tower, silverleaf, wildlife),
# SCRAPJAW YARD (raider camp + King Gnasher's throne) and the highway GAS STATION.

static var rng := RandomNumberGenerator.new()

static func build(w: World, b: WorldBuilder) -> void:
	rng.seed = 1312
	_forest(w, b)
	_lake(w, b)
	_cabins(w, b)
	_raider_camp(w, b)
	_gas_station(w, b)
	_beast_den(w, b)
	_north_road(w, b)
	_cryo_vault(w, b)
	w.add_poi("pinewood", "PINEWOOD", World.FOREST, 60.0, 120)
	w.add_poi("lake", "SILVER LAKE", World.LAKE, World.LAKE_R + 8.0, 120)
	w.add_poi("scrapjaw", "SCRAPJAW YARD", World.RAIDERS, 34.0, 200)
	w.add_poi("gas", "LAST CHANCE GAS", World.GAS, 16.0, 60)

# ---------------- forest ----------------
static func _forest(w: World, b: WorldBuilder) -> void:
	var trunks: Array[Transform3D] = []
	var crowns: Array[Transform3D] = []
	var crown_cols: Array[Color] = []
	_snags.clear()
	_crown_var.clear()
	var body := StaticBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	body.add_to_group("navsrc")
	w.add_child(body)
	var placed: Array[Vector2] = []
	var tries := 0
	while trunks.size() < 650 and tries < 9000:
		tries += 1
		var x := rng.randf_range(-325.0, -95.0)
		var z := rng.randf_range(-230.0, 230.0)
		var fw := w._forest_w(x, z)
		if rng.randf() > fw * 1.15:
			continue
		if w.road_dist(x, z) < 8.0 or Vector2(x - World.LAKE.x, z - World.LAKE.z).length() < World.LAKE_R + 7.0:
			continue
		if Vector2(x - World.HAVEN.x, z - World.HAVEN.z).length() < 60.0:
			continue
		var p2 := Vector2(x, z)
		var ok := true
		for q in placed:
			if q.distance_squared_to(p2) < 16.0:
				ok = false
				break
		if not ok:
			continue
		if _too_steep(w, x, z):
			continue
		placed.append(p2)
		_add_tree(w, body, trunks, crowns, crown_cols, x, z, false)
	# a sparse line of dead trees across the wastes
	for i in 60:
		var x2 := rng.randf_range(-280.0, 280.0)
		var z2 := rng.randf_range(-280.0, 280.0)
		if w._forest_w(x2, z2) > 0.1 or w.road_dist(x2, z2) < 10.0 or w.zone_at(Vector3(x2, 0, z2)) in ["haven", "downtown", "military", "raider"]:
			continue
		if _too_steep(w, x2, z2):
			continue
		_add_tree(w, body, trunks, crowns, crown_cols, x2, z2, true)
	_multimesh(w, trunks, _trunk_mesh(), b.material("bark"), [])
	# three crown shapes so no two neighbours share a silhouette
	for v in 3:
		var xs: Array[Transform3D] = []
		var cs: Array[Color] = []
		for i in crowns.size():
			if _crown_var[i] == v:
				xs.append(crowns[i])
				cs.append(crown_cols[i])
		if not xs.is_empty():
			_multimesh(w, xs, _crown_mesh(v), b.material("leaves"), cs)
	# dead snags: a broken trunk with bare, crooked limbs
	for v in 2:
		var xs2: Array[Transform3D] = []
		for i in _snags.size():
			if i % 2 == v:
				xs2.append(_snags[i])
		if not xs2.is_empty():
			_multimesh(w, xs2, _snag_mesh(v), b.material("bark"), [])
	_snags.clear()
	# boulders
	for i in 70:
		var bx := rng.randf_range(-320.0, -90.0)
		var bz := rng.randf_range(-220.0, 220.0)
		if w.road_dist(bx, bz) < 9.0 or Vector2(bx - World.LAKE.x, bz - World.LAKE.z).length() < World.LAKE_R + 3.0:
			continue
		var s := rng.randf_range(0.8, 3.2)
		b.box(Vector3(s * 1.3, s, s * 1.1), Vector3(bx, w.height(bx, bz) + s * 0.3, bz), "rock", Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * PI, rng.randf_range(-0.4, 0.4)), true, Color(0.75, 0.75, 0.72))
	# ranger lookout
	var rp := Vector3(-185, 0, -95)
	rp.y = w.height(rp.x, rp.z)
	for lx in [-2.0, 2.0]:
		for lz in [-2.0, 2.0]:
			b.box(Vector3(0.35, 9.5, 0.35), rp + Vector3(lx, 4.75, lz), "wood", Vector3.ZERO, true, Color(0.55, 0.42, 0.3))
	b.box(Vector3(5.0, 0.3, 5.0), rp + Vector3(0, 9.4, 0), "wood", Vector3.ZERO, true, Color(0.6, 0.48, 0.34))
	b.box(Vector3(5.6, 0.25, 5.6), rp + Vector3(0, 12.0, 0), "wood", Vector3(0.05, 0, 0), true, Color(0.45, 0.32, 0.22))
	for k in 3:
		var off: Vector3 = [Vector3(2.5, 0, 0), Vector3(-2.5, 0, 0), Vector3(0, 0, -2.5)][k]
		b.box(Vector3(0.1, 1.0, 5.0) if k < 2 else Vector3(5.0, 1.0, 0.1), rp + off + Vector3(0, 10.0, 0), "wood", Vector3.ZERO, true, Color(0.55, 0.42, 0.3))
	b.ramp(rp + Vector3(-3.4, 0, 8.0), rp + Vector3(-3.4, 4.7, 2.6), 1.4, "wood", true, Color(0.55, 0.42, 0.3))
	b.box(Vector3(2.0, 0.25, 2.0), rp + Vector3(-3.4, 4.6, 1.6), "wood", Vector3.ZERO, true, Color(0.55, 0.42, 0.3))
	b.ramp(rp + Vector3(-1.5, 4.7, 1.6), rp + Vector3(-1.5, 9.4, -1.8), 1.3, "wood", true, Color(0.55, 0.42, 0.3))
	w.container("ammo_box", rp + Vector3(1.2, 9.55, -1.2), 0.0, "", 5)
	w.container("crate", rp + Vector3(1.2, 9.55, 1.2), 0.0, "", 5)
	w.add_poi("lookout", "RANGER LOOKOUT", rp, 10.0, 80)
	# wildlife
	for i in 8:
		var dp := Vector3(rng.randf_range(-290, -120), 0, rng.randf_range(-180, 180))
		dp.y = w.height(dp.x, dp.z) + 0.3
		w.spawn_monster("deer", dp, 3, {"leash": 60.0})
	for i in 5:
		var bp := Vector3(rng.randf_range(-280, -130), 0, rng.randf_range(-150, 150))
		bp.y = w.height(bp.x, bp.z) + 0.3
		w.spawn_monster("boar", bp, 4, {"leash": 40.0})
	# silverleaf
	var shore: Array[Vector3] = []
	for i in 12:
		var a := rng.randf() * TAU
		var r := World.LAKE_R + rng.randf_range(2.0, 14.0)
		var hp := Vector3(World.LAKE.x + cos(a) * r, 0, World.LAKE.z + sin(a) * r)
		if i >= 8:
			hp = Vector3(rng.randf_range(-260, -150), 0, rng.randf_range(-120, 60))
		hp.y = w.height(hp.x, hp.z)
		var herb := Interactable.new().setup("herb", 1)
		w.add_child(herb)
		herb.global_position = hp
		if i < 8:
			shore.append(hp)
	# "lakeshore" (THE CURE's silverleaf step) is the plant on the shore with the most others
	# round it: the marker stands on a patch of them at the water's edge, not out in the lake
	var best_n := -1
	for hp2 in shore:
		var n := 0
		for o in shore:
			if o.distance_to(hp2) < 30.0:
				n += 1
		# of equally good patches, the one a survivor walking in from Haven reaches first
		if n > best_n or (n == best_n and hp2.x > (w.spots["lakeshore"] as Vector3).x):
			best_n = n
			w.spots["lakeshore"] = hp2

static var _snags: Array[Transform3D] = []
static var _crown_var: Array[int] = []

# Nothing grows out of a cliff face: reject ground steeper than ~35 degrees (sampled 1 m
# either side on both axes; tan 35 = 0.7).
static func _too_steep(w: World, x: float, z: float) -> bool:
	var gx := (w.height(x + 1.0, z) - w.height(x - 1.0, z)) * 0.5
	var gz := (w.height(x, z + 1.0) - w.height(x, z - 1.0)) * 0.5
	return gx * gx + gz * gz > 0.49

static func _add_tree(w: World, body: StaticBody3D, trunks: Array[Transform3D], crowns: Array[Transform3D], cols: Array[Color], x: float, z: float, dead: bool) -> void:
	var y := w.height(x, z)
	var s := rng.randf_range(0.8, 1.5)
	var h := 9.0 * s
	var basis := Basis.from_euler(Vector3(rng.randf_range(-0.04, 0.04), rng.randf() * TAU, rng.randf_range(-0.04, 0.04)))
	# cosmetic variety from the position, so the placement stream is untouched
	var hsh := absf(sin(x * 12.9898 + z * 78.233) * 43758.5453)
	var v0 := hsh - floorf(hsh)
	var v1 := fposmod(v0 * 7.31, 1.0)
	var v2 := fposmod(v0 * 13.7 + v1 * 3.1, 1.0)
	if dead or v0 <= 0.12:
		# a dead snag: bare limbs (its own mesh, the collision below is unchanged)
		_snags.append(Transform3D(basis.scaled(Vector3(s, s, s)), Vector3(x, y - 0.3, z)))
	else:
		trunks.append(Transform3D(basis.scaled(Vector3(s, s, s)), Vector3(x, y + h * 0.5 - 0.3, z)))
		# most pines hang on, dark and dusty; a third are dying rust-brown, a few are grey
		var tint := Color(0.5, 0.58, 0.46).darkened(v1 * 0.3)
		if v0 > 0.7:
			tint = Color(0.95, 0.56, 0.3).darkened(v1 * 0.35)
		elif v0 > 0.6:
			tint = Color(0.66, 0.64, 0.56).darkened(v1 * 0.3)
		crowns.append(Transform3D(basis.rotated(Vector3.UP, v2 * TAU).scaled(Vector3(s, s * (1.08 + v1 * 0.25), s)), Vector3(x, y + h * 0.6, z)))
		cols.append(tint)
		_crown_var.append(int(v2 * 3.0) % 3)
	var col := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.3 * s
	cyl.height = h
	col.shape = cyl
	col.position = Vector3(x, y + h * 0.5, z)
	body.add_child(col)

static func _trunk_mesh() -> Mesh:
	var cm := CylinderMesh.new()
	cm.top_radius = 0.12
	cm.bottom_radius = 0.32
	cm.height = 9.0
	cm.radial_segments = 7
	cm.rings = 1
	return cm

# A ragged pine crown: six drooping skirts of boughs stacked up the trunk, each a
# star of uneven spokes with the odd broken bough, so the silhouette is torn instead of
# a cone. Darker underneath, toward the trunk and low down where the light never gets.
static func _crown_mesh(variant := 0) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := RandomNumberGenerator.new()
	r.seed = 4242 + variant * 977
	var tiers := 6
	var n := 14
	for ti in tiers:
		var k := float(ti) / float(tiers - 1)
		var y0 := lerpf(-2.9, 1.85, k) + r.randf_range(-0.18, 0.18)
		var rad := lerpf(2.75, 0.7, pow(k, 0.85)) * r.randf_range(0.82, 1.12)
		var apex := Vector3(r.randf_range(-0.12, 0.12), y0 + lerpf(1.45, 1.1, k), r.randf_range(-0.12, 0.12))
		var shade := lerpf(0.62, 1.0, k)
		var ring: Array[Vector3] = []
		var a0 := r.randf() * TAU
		for i in n:
			var a := a0 + TAU * i / n + r.randf_range(-0.1, 0.1)
			var tip := i % 2 == 0
			var rr := rad * (1.0 if tip else 0.5) * r.randf_range(0.7, 1.15)
			if tip and r.randf() < 0.2:
				rr *= r.randf_range(0.35, 0.6)
			var droop := (0.6 if tip else 0.08) * r.randf_range(0.5, 1.3) * (1.0 - k * 0.45)
			ring.append(Vector3(cos(a) * rr, y0 - droop, sin(a) * rr))
		var under := Vector3(0, y0 + 0.45, 0)
		for i in n:
			var p0 := ring[i]
			var p1 := ring[(i + 1) % n]
			# top skin
			var nrm := (p1 - apex).cross(p0 - apex).normalized()
			if nrm.y < 0.0:
				nrm = -nrm
			var soft := (nrm + ((p0 + p1) * 0.5 - Vector3(0, y0, 0)).normalized() * 0.7).normalized()
			var rim_c := Color(shade, shade, shade)
			st.set_normal(soft)
			st.set_color(Color(0.4 * shade, 0.4 * shade, 0.4 * shade))
			st.add_vertex(apex)
			st.set_normal(soft)
			st.set_color(rim_c)
			st.add_vertex(p0)
			st.set_normal(soft)
			st.set_color(rim_c)
			st.add_vertex(p1)
			# shadowed underside
			st.set_normal(Vector3(0, -1, 0))
			st.set_color(Color(0.12, 0.12, 0.12))
			st.add_vertex(under)
			st.set_normal(Vector3(0, -1, 0))
			st.set_color(Color(0.36 * shade, 0.36 * shade, 0.36 * shade))
			st.add_vertex(p1)
			st.set_normal(Vector3(0, -1, 0))
			st.set_color(Color(0.36 * shade, 0.36 * shade, 0.36 * shade))
			st.add_vertex(p0)
	return st.commit()

# A dead snag in local space, base at the origin: a tapered trunk (variant 1 snapped
# off short and jagged) with bare limbs reaching up and out, some forked.
static func _snag_mesh(variant := 0) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := RandomNumberGenerator.new()
	r.seed = 7151 + variant * 313
	var h := 9.0 if variant == 0 else 5.2
	var top_r := 0.07 if variant == 0 else 0.2
	_limb(st, Vector3.ZERO, Vector3(r.randf_range(-0.3, 0.3), h, r.randf_range(-0.3, 0.3)), 0.32, top_r, 7)
	if variant == 1:
		# the break: a few splinters standing off the stump
		for i in 4:
			var a := TAU * i / 4.0 + r.randf_range(-0.4, 0.4)
			var b0 := Vector3(cos(a) * 0.12, h - 0.1, sin(a) * 0.12)
			_limb(st, b0, b0 + Vector3(cos(a) * 0.08, r.randf_range(0.4, 1.1), sin(a) * 0.08), 0.06, 0.008, 3)
	var limbs := 9 if variant == 0 else 4
	for i in limbs:
		var t := r.randf_range(0.35, 0.92)
		var at := Vector3(0, h * t, 0)
		var a2 := r.randf() * TAU
		var up := r.randf_range(0.35, 1.1)
		var dir := Vector3(cos(a2), up, sin(a2)).normalized()
		var bl := r.randf_range(1.2, 3.0) * (1.25 - t)
		var e := at + dir * bl
		_limb(st, at, e, 0.09 * (1.2 - t), 0.015, 5)
		if r.randf() < 0.55:
			var d2 := (dir + Vector3(r.randf_range(-0.6, 0.6), 0.5, r.randf_range(-0.6, 0.6))).normalized()
			var m := at.lerp(e, r.randf_range(0.4, 0.7))
			_limb(st, m, m + d2 * bl * 0.5, 0.035, 0.008, 4)
	st.generate_normals()
	return st.commit()

# A tapered prism from a to c (radius ra -> rc) with `sides` faces.
static func _limb(st: SurfaceTool, a: Vector3, c: Vector3, ra: float, rc: float, sides: int) -> void:
	var ax := (c - a).normalized()
	var ref := Vector3.UP if absf(ax.y) < 0.95 else Vector3.RIGHT
	var u := ax.cross(ref).normalized()
	var v := ax.cross(u).normalized()
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		var q0 := a + d0 * ra
		var q1 := a + d1 * ra
		var q2 := c + d1 * rc
		var q3 := c + d0 * rc
		for p in [q0, q2, q1, q0, q3, q2]:
			st.add_vertex(p)

static func _multimesh(w: World, xfs: Array[Transform3D], mesh: Mesh, mat: Material, cols: Array[Color]) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not cols.is_empty()
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
		if mm.use_colors:
			mm.set_instance_color(i, cols[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	w.add_child(mmi)

# ---------------- lake ----------------
static func _lake(w: World, b: WorldBuilder) -> void:
	var water := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = World.LAKE_R + 6.0
	cm.bottom_radius = World.LAKE_R + 6.0
	cm.height = 0.05
	cm.radial_segments = 40
	water.mesh = cm
	water.material_override = Shaders.water_material(false)
	w.add_child(water)
	water.position = Vector3(World.LAKE.x, World.WATER_Y, World.LAKE.z)
	# dock on the south shore
	var d0 := Vector3(World.LAKE.x + 4, 0, World.LAKE.z + World.LAKE_R + 4)
	d0.y = w.height(d0.x, d0.z) + 0.25
	for i in 8:
		b.box(Vector3(2.6, 0.12, 1.4), Vector3(d0.x, maxf(World.WATER_Y + 0.35, d0.y - i * 0.05), d0.z - i * 1.45), "wood", Vector3(0, rng.randf_range(-0.02, 0.02), 0), true, Color(0.6, 0.48, 0.34))
		if i % 2 == 0:
			for sx in [-1.2, 1.2]:
				b.box(Vector3(0.2, 2.2, 0.2), Vector3(d0.x + sx, World.WATER_Y - 0.5, d0.z - i * 1.45), "wood", Vector3.ZERO, false, Color(0.4, 0.3, 0.22))
	var sign := Label3D.new()
	sign.text = "GOOD FISHING\nface the water to cast"
	sign.font_size = 36
	sign.outline_size = 6
	sign.modulate = Color(0.85, 0.95, 1.0)
	sign.position = d0 + Vector3(1.6, 1.4, 1.0)
	w.add_child(sign)
	w.container("toolbox", d0 + Vector3(-1.8, 0.0, 1.5), 0.0, "", 3)
	# somebody left a rod on the dock, so HAVEN's fishing step never hangs on a 15% drop
	var rod := LootPickup.new()
	rod.entry = {"id": "fishing_rod", "count": 1}
	rod.freeze_on_spawn = true
	w.add_child(rod)
	rod.global_position = Vector3(d0.x + 0.5, d0.y + 0.1, d0.z - 1.0)
	w.spots["dock"] = Vector3(d0.x, d0.y, d0.z - 1.0)      # HAVEN's fishing step points here

static func _cabin(w: World, b: WorldBuilder, p: Vector3, yaw: float, extra: String) -> void:
	p.y = w.height(p.x, p.z)
	var basis := Basis.from_euler(Vector3(0, yaw, 0))
	var logs := Color(0.55, 0.4, 0.27)
	var corners := [Vector3(-4, 0, -3), Vector3(4, 0, -3), Vector3(4, 0, 3), Vector3(-4, 0, 3)]
	for i in 4:
		var a: Vector3 = p + basis * corners[i]
		var e: Vector3 = p + basis * corners[(i + 1) % 4]
		var openings := []
		if i == 2:
			openings = [[4.0, 1.4, 2.3]]
		elif i == 0:
			openings = [[4.0, 1.4, 1.0]]
		b.wall(a, e, 3.0, 0.35, "wood", logs, openings)
	b.box(Vector3(9.2, 0.25, 4.2), p + basis * Vector3(0, 3.55, -1.6), "wood", Vector3(0.45, yaw, 0), true, Color(0.35, 0.25, 0.18))
	b.box(Vector3(9.2, 0.25, 4.2), p + basis * Vector3(0, 3.55, 1.6), "wood", Vector3(-0.45, yaw, 0), true, Color(0.35, 0.25, 0.18))
	b.box(Vector3(8, 0.15, 6), p + Vector3(0, 0.07, 0), "wood", Vector3(0, yaw, 0), true, Color(0.5, 0.38, 0.26))
	# a plank ramp from the door sill down to the ground: the cabins stand on sloping forest floor,
	# and without it the floor was a ledge of up to half a metre in the doorway that nothing could
	# walk over (the Hunter's Journal cabin could only be entered with a jump, and never by a bot
	# or a monster following the navmesh)
	var sill: Vector3 = p + basis * Vector3(0, 0, 3.1)
	sill.y = p.y + 0.145
	var foot: Vector3 = p + basis * Vector3(0, 0, 5.9)
	foot.y = w.height(foot.x, foot.z) - 0.04
	var rise := sill.y - foot.y
	var run := 2.8
	b.box(Vector3(1.9, 0.1, sqrt(run * run + rise * rise) + 0.25), (sill + foot) * 0.5 - Vector3(0, 0.05, 0), "wood", Vector3(atan2(rise, run), yaw, 0), true, Color(0.46, 0.35, 0.24))
	w.container("cabin", p + basis * Vector3(-2.5, 0, -1.8), yaw, "", 4)
	if extra == "stove":
		w.container("stove", p + basis * Vector3(2.8, 0, -1.8), yaw)
	elif extra == "bed":
		w.container("fridge", p + basis * Vector3(3.0, 0, -2.0), yaw)
	b.light(p + Vector3(0, 2.5, 0), Color(1.0, 0.7, 0.4), 6.0, 0.6)

static func _cabins(w: World, b: WorldBuilder) -> void:
	_cabin(w, b, Vector3(-175, 0, 70), 0.3, "stove")
	_cabin(w, b, Vector3(-235, 0, -55), -0.6, "bed")
	_cabin(w, b, Vector3(-206, 0, 160), 2.6, "stove")
	_cabin(w, b, Vector3(-280, 0, 10), 1.4, "")
	# THE CURE starts here: the Hunter's Journal lies open on a table in the cabin the road's
	# marker points at (the one south of Silver Lake), every time, not just as a lucky drop
	var cp := Vector3(-206, 0, 160)
	cp.y = w.height(cp.x, cp.z)
	var cb := Basis.from_euler(Vector3(0, 2.6, 0))
	var tp := cp + cb * Vector3(-2.4, 0.15, 1.6)
	b.box(Vector3(1.3, 0.07, 0.8), tp + Vector3(0, 0.78, 0), "wood", Vector3(0, 2.6, 0), true, Color(0.5, 0.38, 0.27))
	for lx in [-0.55, 0.55]:
		for lz in [-0.3, 0.3]:
			b.box(Vector3(0.07, 0.76, 0.07), tp + cb * Vector3(lx, 0.38, lz), "wood", Vector3(0, 2.6, 0), false, Color(0.4, 0.3, 0.22))
	var note := Interactable.new().setup("note", 1, {"data": {"note": "note_wolf"}})
	w.add_child(note)
	note.global_position = tp + Vector3(0, 0.82, 0)
	note.rotation.y = 2.9
	w.add_poi("cabins", "PINEWOOD CABINS", Vector3(-206, 0, 160), 14.0, 60)

# ---------------- Old Split-Tusk's den ----------------
# THE HUNT's second step: a named boar dens in the scrub east of Last Chance Gas, a trip of its own
# (not Pinewood, where THE CURE starts, and not downtown). Journey puts the beast here when the
# step comes up; this is only the place: a wallow of churned mud, a wrecked car it has been
# rubbing its tusks on, and what is left of the last few things that came too close.
static func _beast_den(w: World, b: WorldBuilder) -> void:
	var c := Vector3(160, 0, 214)
	c.y = w.height(c.x, c.z)
	w.spots["beast_den"] = c
	w.spots["beast"] = c
	var rng := RandomNumberGenerator.new()
	rng.seed = 7741
	b.box(Vector3(5.5, 0.12, 4.5), c + Vector3(0, 0.02, 0), "rock", Vector3(0, 0.4, 0), false, Color(0.2, 0.15, 0.1))
	for i in 9:
		var a := rng.randf() * TAU
		var r := rng.randf_range(1.5, 6.0)
		var bp := c + Vector3(cos(a) * r, 0, sin(a) * r)
		bp.y = w.height(bp.x, bp.z)
		# ribs and long bones
		b.box(Vector3(rng.randf_range(0.5, 1.1), 0.07, 0.08), bp + Vector3(0, 0.05, 0), "rock", Vector3(rng.randf_range(-0.2, 0.2), rng.randf() * TAU, 0), false, Color(0.86, 0.82, 0.7))
	for i in 3:
		var a2 := 0.9 + i * 2.1
		var sp := c + Vector3(cos(a2) * 4.2, 0, sin(a2) * 4.2)
		sp.y = w.height(sp.x, sp.z)
		b.box(Vector3(1.6, rng.randf_range(0.7, 1.2), 1.3), sp + Vector3(0, 0.3, 0), "rock", Vector3(rng.randf_range(-0.2, 0.2), rng.randf() * TAU, rng.randf_range(-0.2, 0.2)), true, Color(0.42, 0.4, 0.36))
	for cc: Array in [["car_trunk", Vector3(-5.5, 0, 2.5), 0.7], ["crate", Vector3(4.8, 0, -3.6), 2.2]]:
		var cp2: Vector3 = c + (cc[1] as Vector3)
		cp2.y = w.height(cp2.x, cp2.z)
		w.container(String(cc[0]), cp2, float(cc[2]), "", 4)

# ---------------- Scrapjaw Yard ----------------
static func _raider_camp(w: World, b: WorldBuilder) -> void:
	var c := World.RAIDERS
	var tints := [Color(0.6, 0.35, 0.2), Color(0.35, 0.5, 0.5), Color(0.75, 0.6, 0.2), Color(0.5, 0.48, 0.45), Color(0.55, 0.2, 0.15)]
	# ring wall of scrap, gap facing west (toward the road)
	var segs := 22
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var mid := (a0 + a1) * 0.5
		if absf(wrapf(mid - PI, -PI, PI)) < 0.32:
			continue
		var r := 30.0 + rng.randf_range(-1.5, 1.5)
		var p0 := c + Vector3(cos(a0) * r, 0, sin(a0) * r)
		var p1 := c + Vector3(cos(a1) * r, 0, sin(a1) * r)
		var hh := rng.randf_range(3.5, 5.5)
		var tint: Color = tints[rng.randi() % tints.size()]
		b.box(Vector3(0.35, hh, p0.distance_to(p1) + 0.6), (p0 + p1) * 0.5 + Vector3(0, hh * 0.5, 0), "corrugated", Vector3(rng.randf_range(-0.06, 0.06), -mid, rng.randf_range(-0.05, 0.05)), true, tint)
		if i % 3 == 0:
			for k in 3:
				b.box(Vector3(0.12, 1.4, 0.12), (p0 + p1) * 0.5 + Vector3(0, hh + 0.4, 0) + Vector3(cos(mid), 0, sin(mid)) * (k - 1) * 0.5, "rusty", Vector3(rng.randf_range(-0.4, 0.4), 0, rng.randf_range(-0.4, 0.4)), false)
	# gate arch with sign
	var gate := c + Vector3(-31, 0, 0)
	for side in [-1.0, 1.0]:
		b.box(Vector3(0.8, 7.0, 0.8), gate + Vector3(0, 3.5, side * 5.0), "rusty", Vector3.ZERO, true, Color(0.5, 0.35, 0.25))
	b.box(Vector3(0.6, 1.4, 11.0), gate + Vector3(0, 7.0, 0), "corrugated", Vector3.ZERO, false, Color(0.4, 0.3, 0.2))
	b.neon_text("SCRAPJAW YARD", gate + Vector3(-0.4, 7.0, 0), -PI * 0.5, "orange", 140)
	for k in 5:
		b.box(Vector3(0.1, 0.1, 0.1), gate + Vector3(-0.5, 6.0 - k * 0.15, -3 + k * 1.5), "plaster", Vector3.ZERO, false, Color(0.95, 0.92, 0.85))
	# stacked car walls inside
	for i in 6:
		var a := rng.randf() * TAU
		var r2 := rng.randf_range(10.0, 22.0)
		w.car_wreck(c + Vector3(cos(a) * r2, 0, sin(a) * r2), a, rng, 7, true)
	# towers with gunners
	for tp in [c + Vector3(-24, 0, -14), c + Vector3(-24, 0, 14), c + Vector3(18, 0, -20)]:
		for lx in [-1.5, 1.5]:
			for lz in [-1.5, 1.5]:
				b.box(Vector3(0.35, 6.0, 0.35), tp + Vector3(lx, 3.0, lz), "rusty", Vector3.ZERO, true, Color(0.45, 0.35, 0.28))
		b.box(Vector3(3.8, 0.3, 3.8), tp + Vector3(0, 6.0, 0), "corrugated", Vector3.ZERO, true, Color(0.55, 0.4, 0.25))
		for k in 4:
			var off: Vector3 = [Vector3(1.9, 0, 0), Vector3(-1.9, 0, 0), Vector3(0, 0, 1.9), Vector3(0, 0, -1.9)][k]
			b.box(Vector3(0.1, 1.1, 3.8) if k < 2 else Vector3(3.8, 1.1, 0.1), tp + off + Vector3(0, 6.7, 0), "corrugated", Vector3.ZERO, true, Color(0.5, 0.42, 0.3))
		w.spawn_monster("raider", tp + Vector3(0, 6.5, 0), 7, {"leash": 3.0})
	# throne
	var th := c + Vector3(22, 0, 0)
	b.box(Vector3(7, 1.3, 7), th + Vector3(0, 0.65, 0), "rusty", Vector3.ZERO, true, Color(0.45, 0.32, 0.22))
	b.box(Vector3(2.0, 0.6, 2.0), th + Vector3(0.5, 1.6, 0), "metal", Vector3.ZERO, true, Color(0.5, 0.45, 0.3))
	b.box(Vector3(0.5, 3.5, 2.4), th + Vector3(1.6, 3.0, 0), "metal", Vector3.ZERO, true, Color(0.5, 0.45, 0.3))
	for k in 7:
		b.box(Vector3(0.12, 1.4, 0.12), th + Vector3(1.6, 5.2, -1.2 + k * 0.4), "metal", Vector3(0, 0, rng.randf_range(-0.3, 0.3)), false, Color(0.75, 0.7, 0.55))
	for k in 6:
		b.box(Vector3(0.25, 0.25, 0.25), th + Vector3(rng.randf_range(-3, 3), 1.42, rng.randf_range(-3, 3)), "plaster", Vector3(0, rng.randf(), 0), false, Color(0.95, 0.92, 0.85))
	b.neon_text("KING", th + Vector3(1.4, 6.3, 0), -PI * 0.5, "red", 90)
	w.spawn_monster("gnasher", th + Vector3(-1.0, 1.6, 0), 9, {"leash": 12.0, "name": "King Gnasher"})
	w.container("weapons", th + Vector3(2.8, 1.3, 2.5), 0.0, "", 9)
	# camp clutter, fires, tents, cages, stashes
	for bp in [c + Vector3(-12, 0, 0), c + Vector3(5, 0, 12), c + Vector3(5, 0, -12), c + Vector3(14, 0, 6), c + Vector3(-5, 0, -18), c + Vector3(-18, 0, 8)]:
		w.burning_barrel(bp)
	for tp2 in [c + Vector3(-8, 0, 16), c + Vector3(8, 0, -17), c + Vector3(-14, 0, -12)]:
		b.box(Vector3(4.0, 0.15, 3.0), tp2 + Vector3(-1.0, 1.4, 0), "corrugated", Vector3(0, 0, 0.75), true, Color(0.55, 0.45, 0.3))
		b.box(Vector3(4.0, 0.15, 3.0), tp2 + Vector3(1.0, 1.4, 0), "corrugated", Vector3(0, 0, -0.75), true, Color(0.5, 0.4, 0.28))
	for cg in [c + Vector3(-2, 0, 22), c + Vector3(12, 0, 18)]:
		for k in 8:
			var a2 := TAU * k / 8.0
			b.box(Vector3(0.08, 2.4, 0.08), cg + Vector3(cos(a2) * 1.2, 1.2, sin(a2) * 1.2), "rusty", Vector3.ZERO, true, Color(0.4, 0.35, 0.3))
		b.box(Vector3(2.6, 0.1, 2.6), cg + Vector3(0, 2.4, 0), "rusty", Vector3.ZERO, false)
	for sp in [c + Vector3(-15, 0, -4), c + Vector3(10, 0, 15), c + Vector3(16, 0, -10), c + Vector3(-4, 0, 9)]:
		w.container("raider", sp, rng.randf() * TAU, "", 7)
	w.container("ammo_box", c + Vector3(0, 0, -6), 0.4, "", 7)
	w.container("ammo_box", c + Vector3(-9, 0, 4), 1.4, "", 7)
	for i in 3:
		w.spawn_monster("raider", c + Vector3(rng.randf_range(-15, 10), 0.4, rng.randf_range(-15, 15)), 7, {"leash": 20.0})
	for i in 4:
		w.spawn_monster("psycho", c + Vector3(rng.randf_range(-15, 10), 0.4, rng.randf_range(-15, 15)), 7, {"leash": 25.0})
	for i in 2:
		w.spawn_monster("psycho_bomber", c + Vector3(rng.randf_range(-15, 10), 0.4, rng.randf_range(-15, 15)), 7, {"leash": 25.0})
	b.box(Vector3(64, 0.05, 64), c + Vector3(0, 0.02, 0), "dust", Vector3.ZERO, false, Color(0.75, 0.62, 0.48))

# ---------------- gas station ----------------
# ---------------- the cryo vault ----------------
# A pre-fall Illuminati cold-storage bunker cracked open in the wastes. The board is
# still inside, frozen solid in a glacier that spilled out across the dirt.
const CRYO := Vector3(178, 0, 10)

static func _cryo_vault(w: World, b: WorldBuilder) -> void:
	var c := Vector3(CRYO.x, w.height(CRYO.x, CRYO.z), CRYO.z)
	var ice := Color(0.72, 0.86, 0.98)
	var frost := Color(0.9, 0.95, 1.0)
	# glacier sheet + scattered spires
	b.cyl(17.0, 0.12, c + Vector3(0, 0.04, 0), "concrete", false, frost, 24)
	b.cyl(11.0, 0.14, c + Vector3(2, 0.08, -1), "concrete", false, ice, 20)
	for k in 22:
		var a := rng.randf() * TAU
		var r := rng.randf_range(6.0, 16.0)
		var sp := c + Vector3(cos(a) * r, 0, sin(a) * r)
		sp.y = w.height(sp.x, sp.z)
		var hgt := rng.randf_range(1.2, 4.8)
		b.cyl(rng.randf_range(0.3, 0.9), hgt, sp + Vector3(0, hgt * 0.45, 0), "concrete", true, ice.lerp(frost, rng.randf()), 6, Vector3(rng.randf_range(-0.25, 0.25), 0, rng.randf_range(-0.25, 0.25)), 0.0)
	# the bunker: a heavy concrete block, its blast door blown out, frost pouring out
	var bk := c + Vector3(-6, 0, -6)
	b.box(Vector3(10, 4.2, 7), bk + Vector3(0, 2.1, 0), "concrete", Vector3(0, 0.35, 0), true, Color(0.62, 0.64, 0.66))
	b.box(Vector3(10.6, 0.5, 7.6), bk + Vector3(0, 4.45, 0), "concrete", Vector3(0, 0.35, 0), true, Color(0.5, 0.52, 0.55))
	var door := bk + Basis.from_euler(Vector3(0, 0.35, 0)) * Vector3(0, 0, 3.6)
	b.box(Vector3(3.0, 3.0, 0.3), door + Vector3(0, 1.5, 0.05), "metal", Vector3(0, 0.35, 0), false, Color(0.12, 0.14, 0.18))
	b.box(Vector3(2.8, 0.3, 3.2), door + Vector3(1.8, 0.2, 2.6), "rusty", Vector3(0.1, 0.9, 0.05), true, Color(0.45, 0.42, 0.4))   # blown door
	b.box(Vector3(2.4, 0.5, 0.12), door + Vector3(0, 3.5, 0.2), "metal", Vector3(0, 0.35, 0), false, Color(0.75, 0.6, 0.2))   # gold plaque
	b.box(Vector3(0.9, 0.8, 0.13), door + Vector3(0, 3.5, 0.24), "neon_green", Vector3(0, 0.35, 0), false)
	# toppled cryo pods
	for k in 4:
		var pp := c + Vector3(rng.randf_range(-3, 9), 0, rng.randf_range(-2, 9))
		pp.y = w.height(pp.x, pp.z)
		var yaw := rng.randf() * TAU
		b.cyl(0.65, 2.3, pp + Vector3(0, 0.6, 0), "metal", true, Color(0.55, 0.6, 0.66), 12, Vector3(PI / 2.0, yaw, 0))
		b.cyl(0.55, 1.4, pp + Vector3(0, 0.75, 0), "concrete", false, ice, 12, Vector3(PI / 2.0, yaw, 0))
	w.container("lab", c + Vector3(-2, 0, -2), 0.6, "", 9)
	w.container("lab", c + Vector3(-9, 0, -1), 2.2, "", 9)
	var l := b.light(c + Vector3(0, 3.0, 0), Color(0.55, 0.78, 1.0), 22.0, 1.4)
	w._flicker.append({"l": l, "base": 1.4})
	# the board
	for k in 4:
		var a2 := TAU * k / 4.0 + 0.4
		var ep := c + Vector3(cos(a2) * 6.5 + 1.0, 0, sin(a2) * 6.5 + 1.0)
		ep.y = w.height(ep.x, ep.z) + 0.3
		w.spawn_monster("exec", ep, 8, {"frozen": true, "leash": 30.0, "name": "Board Member"})
	var cp := c + Vector3(1.0, 0, 1.0)
	cp.y = w.height(cp.x, cp.z) + 0.3
	w.spawn_monster("chairman", cp, 9, {"frozen": true, "leash": 40.0, "name": "The Chairman"})
	w.add_poi("cryo", "THE CRYO VAULT", c, 20.0, 220)

# The inside of the mini-mart, so Day One's first search is a looted shop and not a bare room:
# lino, a counter with the till at its end and a cigarette rack behind it, a row of dead drink
# coolers along the back wall (one door hanging, one tube still lit), a gondola pulled over by
# the window, an empty rack by the door, a "PAY BEFORE YOU PUMP" board hanging by one chain,
# planks over the storefront, litter, tins, and a drag mark down the back aisle. All batched
# boxes; only the counter, coolers, rack and fallen gondola are solid. Kept clear of the six
# containers and of the spots the ambush uses (Director._mart_inside).
static func _mart_dressing(w: World, b: WorldBuilder, m: Vector3) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 7711
	# lino, worn through to the slab in patches
	b.box(Vector3(11.7, 0.03, 9.7), m + Vector3(0, 0.115, 0), "plaster", Vector3.ZERO, false, Color(0.4, 0.44, 0.4))
	for i in 14:
		var tp := m + Vector3(r.randf_range(-5.2, 5.2), 0.132, r.randf_range(-4.2, 4.2))
		var worn := r.randf() < 0.5
		b.box(Vector3(r.randf_range(0.8, 1.9), 0.006, r.randf_range(0.8, 1.9)), tp, "concrete" if worn else "plaster", Vector3(0, r.randf_range(-0.1, 0.1), 0), false,
			Color(0.5, 0.49, 0.46) if worn else Color(0.3, 0.33, 0.3).lerp(Color(0.5, 0.5, 0.42), r.randf()))
	# the counter: the till stands at its north end, the clerk's side is against the west wall
	b.box(Vector3(0.8, 1.0, 2.6), m + Vector3(-4.3, 0.5, -0.4), "wood", Vector3.ZERO, true, Color(0.42, 0.33, 0.25))
	b.box(Vector3(0.96, 0.06, 2.76), m + Vector3(-4.3, 1.03, -0.4), "metal", Vector3.ZERO, false, Color(0.55, 0.56, 0.55))
	b.box(Vector3(0.05, 0.5, 2.4), m + Vector3(-3.88, 0.55, -0.4), "rusty", Vector3.ZERO, false, Color(0.6, 0.2, 0.15))
	b.box(Vector3(0.3, 0.22, 0.4), m + Vector3(-4.35, 1.17, 0.3), "plaster", Vector3(0, 0.3, 0), false, Color(0.8, 0.78, 0.7))
	b.box(Vector3(0.22, 0.3, 0.22), m + Vector3(-4.2, 1.21, -0.9), "metal", Vector3(0, -0.4, 0), false, Color(0.7, 0.2, 0.15))
	# cigarette rack behind it, mostly cleaned out
	b.box(Vector3(0.22, 1.3, 2.3), m + Vector3(-5.72, 1.75, -0.4), "metal", Vector3.ZERO, false, Color(0.22, 0.22, 0.23))
	for row in 3:
		for k in 9:
			if r.randf() < 0.62:
				continue
			b.box(Vector3(0.1, 0.16, 0.12), m + Vector3(-5.58, 1.32 + row * 0.4, -1.4 + k * 0.25), "plaster", Vector3(0, 0, r.randf_range(-0.2, 0.2)), false,
				[Color(0.75, 0.2, 0.15), Color(0.85, 0.82, 0.7), Color(0.2, 0.35, 0.6), Color(0.8, 0.65, 0.2)][r.randi() % 4])
	# drink coolers along the back wall
	for k in 3:
		var cx := -2.9 + k * 1.3
		b.box(Vector3(1.24, 2.1, 0.7), m + Vector3(cx, 1.05, 4.48), "metal", Vector3.ZERO, true, Color(0.2, 0.22, 0.24))
		b.box(Vector3(1.06, 1.7, 0.03), m + Vector3(cx, 1.1, 4.115), "metal", Vector3.ZERO, false, Color(0.07, 0.09, 0.1))
		for sh in 3:
			b.box(Vector3(1.0, 0.03, 0.03), m + Vector3(cx, 0.6 + sh * 0.5, 4.1), "metal", Vector3.ZERO, false, Color(0.5, 0.52, 0.52))
		if k != 1:
			b.box(Vector3(1.1, 0.045, 0.03), m + Vector3(cx, 0.2, 4.09), "metal", Vector3.ZERO, false, Color(0.45, 0.46, 0.46))
			b.box(Vector3(1.1, 0.045, 0.03), m + Vector3(cx, 2.0, 4.09), "metal", Vector3.ZERO, false, Color(0.45, 0.46, 0.46))
	b.box(Vector3(0.96, 0.06, 0.05), m + Vector3(-2.9, 1.93, 4.09), "glow_white", Vector3.ZERO, false)
	var cool := b.light(m + Vector3(-2.9, 1.6, 3.7), Color(0.7, 0.9, 1.0), 4.5, 0.7)
	w._flicker.append({"l": cool, "base": 0.7})
	b.box(Vector3(0.04, 1.7, 0.62), m + Vector3(-1.05, 1.1, 3.82), "metal", Vector3(0, 0.35, 0), false, Color(0.3, 0.33, 0.35))
	# a gondola pulled over inside the storefront, what was on it across the floor
	b.box(Vector3(2.3, 0.55, 0.5), m + Vector3(2.7, 0.28, -2.7), "metal", Vector3(0, 0.3, 0), true, Color(0.5, 0.5, 0.48))
	b.box(Vector3(2.3, 0.04, 1.3), m + Vector3(2.55, 0.16, -2.15), "metal", Vector3(0.12, 0.3, 0), false, Color(0.42, 0.42, 0.4))
	b.box(Vector3(2.3, 0.04, 0.5), m + Vector3(2.62, 0.4, -2.45), "metal", Vector3(0.5, 0.3, 0), false, Color(0.46, 0.46, 0.44))
	for i in 9:
		var cp := m + Vector3(1.6 + r.randf_range(-1.6, 1.8), 0.19, -1.6 + r.randf_range(-0.9, 1.3))
		b.cyl(0.045, 0.12, cp, "metal", false, [Color(0.7, 0.25, 0.2), Color(0.75, 0.7, 0.55), Color(0.3, 0.45, 0.3)][r.randi() % 3], 6, Vector3(PI * 0.5, r.randf() * TAU, 0))
	# an empty wire rack on the wall between the door and the window
	b.box(Vector3(1.8, 1.6, 0.4), m + Vector3(-0.9, 0.8, -4.62), "metal", Vector3.ZERO, true, Color(0.3, 0.31, 0.32))
	for sh in 3:
		b.box(Vector3(1.84, 0.03, 0.46), m + Vector3(-0.9, 0.45 + sh * 0.5, -4.6), "metal", Vector3.ZERO, false, Color(0.55, 0.55, 0.53))
	# the board over the counter, hanging by the one chain it has left
	var bp := m + Vector3(-2.6, 2.55, -1.2)
	b.box(Vector3(1.9, 0.5, 0.05), bp, "wood", Vector3(0, 0, 0.3), false, Color(0.55, 0.5, 0.4))
	b.box(Vector3(0.02, 0.85, 0.02), bp + Vector3(0.85, 0.86, 0), "metal", Vector3.ZERO, false, Color(0.3, 0.3, 0.3))
	b.box(Vector3(0.02, 0.5, 0.02), bp + Vector3(-0.95, 0.1, 0), "metal", Vector3(0, 0, 0.25), false, Color(0.3, 0.3, 0.3))
	var pay := Label3D.new()
	pay.text = "PAY BEFORE\nYOU PUMP"
	pay.font = WastelandArt.font_stencil()
	pay.font_size = 40
	pay.outline_size = 0
	pay.modulate = Color(0.3, 0.06, 0.04)
	pay.shaded = true
	pay.double_sided = false
	pay.visibility_range_end = 30.0
	pay.position = bp + Vector3(0, 0, -0.03)
	pay.rotation = Vector3(0, PI, -0.3)
	w.add_child(pay)
	# planks across the top of the smashed storefront, one hanging
	b.box(Vector3(4.3, 0.2, 0.04), m + Vector3(2.5, 2.06, -5.2), "wood", Vector3(0, 0, 0.012), false, Color(0.5, 0.42, 0.32))
	b.box(Vector3(0.18, 1.5, 0.04), m + Vector3(0.72, 1.36, -5.2), "wood", Vector3(0, 0, 0.14), false, Color(0.46, 0.39, 0.3))
	b.box(Vector3(0.18, 1.1, 0.04), m + Vector3(4.3, 1.6, -5.2), "wood", Vector3(0, 0, -0.1), false, Color(0.52, 0.44, 0.33))
	for i in 7:
		b.box(Vector3(r.randf_range(0.06, 0.16), 0.02, r.randf_range(0.05, 0.12)), m + Vector3(r.randf_range(0.6, 4.4), 0.14, r.randf_range(-4.7, -3.9)), "glass_tint", Vector3(0, r.randf() * TAU, 0), false, Color(0.55, 0.65, 0.66))
	# a ceiling panel down, litter everywhere
	b.box(Vector3(1.2, 0.03, 0.6), m + Vector3(-2.4, 0.2, 2.5), "plaster", Vector3(0.22, 0.5, 0), false, Color(0.7, 0.68, 0.62))
	for i in 26:
		var lp := m + Vector3(r.randf_range(-5.4, 5.4), 0.138, r.randf_range(-4.5, 4.4))
		b.box(Vector3(r.randf_range(0.14, 0.42), 0.008, r.randf_range(0.1, 0.3)), lp, "plaster", Vector3(0, r.randf() * TAU, 0), false,
			[Color(0.78, 0.75, 0.66), Color(0.55, 0.45, 0.32), Color(0.7, 0.22, 0.16), Color(0.6, 0.62, 0.55), Color(0.25, 0.32, 0.5)][r.randi() % 5].darkened(r.randf_range(0.0, 0.3)))
	for i in 3:
		b.box(Vector3(0.5, 0.34, 0.4), m + Vector3(r.randf_range(-5.3, -3.2), 0.3, r.randf_range(2.0, 3.3)), "wood", Vector3(0, r.randf() * TAU, r.randf_range(-0.1, 0.1)), false, Color(0.55, 0.45, 0.32))
	# something was dragged down the back aisle
	b.box(Vector3(2.6, 0.006, 0.5), m + Vector3(1.6, 0.136, 3.4), "rubber", Vector3(0, 0.06, 0), false, Color(0.2, 0.035, 0.03))
	b.cyl(0.55, 0.006, m + Vector3(3.1, 0.137, 3.5), "rubber", false, Color(0.17, 0.03, 0.025), 9)

# THE NORTH ROAD: a jam of wrecks between Haven's north gate and downtown, on the south bank and
# out along Ash Bridge (deck z 56..96, top at 0.5), with something to open in it and a small pack
# of the dead wandering through. The gas station is east; this is where the Salvage and the Hunt
# lead first, the other way, with downtown's edge just over the river. One lane is left clear
# all the way so the buggy still gets through.
const BRIDGE_Y := 0.54
static func _north_road(w: World, b: WorldBuilder) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 9041
	# [x, z, yaw, burnt]: three on the bank (none in the mouth of the bridge ramp: walking round
	# one there leads off the road and down the bank), two on the bridge (hard against the kerb:
	# no pocket between a wreck and the rail to get wedged in)
	for e: Array in [[-5.2, 114.0, 0.25, false], [5.4, 107.5, PI - 0.3, false], [-6.8, 104.5, 0.5, true], [3.9, 90.0, -0.06, false], [-3.9, 82.0, PI + 0.05, false]]:
		var x := float(e[0])
		var z := float(e[1])
		w.car_wreck(Vector3(x, BRIDGE_Y if z < 96.0 else w.height(x, z), z), float(e[2]), r, 3, bool(e[3]))
	for e: Array in [["crate", 5.4, 112.6, -0.3], ["crate", -6.1, 110.0, 0.5], ["toolbox", 6.1, 103.5, -0.4], ["ammo_box", -4.6, 102.2, 0.2],
			["crate", -3.4, 90.5, 1.2], ["toolbox", 3.9, 79.5, PI * 0.5], ["crate", -4.1, 72.0, 0.9], ["crate", 4.0, 66.0, -0.4], ["toolbox", -4.1, 60.5, 0.3]]:
		var cx := float(e[1])
		var cz := float(e[2])
		w.container(String(e[0]), Vector3(cx, BRIDGE_Y if cz < 96.0 else w.height(cx, cz), cz), float(e[3]), "", 3)
	# luggage and dropped barriers, so it reads as people who did not get out
	for i in 9:
		var lx := r.randf_range(-6.2, 6.2)
		var lz := r.randf_range(60.0, 116.0)
		if lz < 101.0:
			lx = clampf(lx, -4.4, 4.4)
			if lz > 96.0:
				continue      # (the ramp)
		var ly := BRIDGE_Y if lz < 96.0 else w.height(lx, lz)
		b.box(Vector3(r.randf_range(0.4, 0.7), r.randf_range(0.2, 0.34), r.randf_range(0.3, 0.45)), Vector3(lx, ly + 0.16, lz), "wood" if r.randf() < 0.4 else "plaster", Vector3(0, r.randf() * TAU, r.randf_range(-0.2, 0.2)), false,
			[Color(0.5, 0.2, 0.16), Color(0.25, 0.3, 0.4), Color(0.55, 0.48, 0.36), Color(0.2, 0.2, 0.2)][r.randi() % 4])
	for sx in [-3.6, 3.8]:
		b.box(Vector3(1.9, 0.75, 0.42), Vector3(sx, w.height(sx, 117.0) + 0.38, 117.0 + sx * 0.25), "concrete", Vector3(0, sx * 0.1, 0), true, Color(0.62, 0.6, 0.56))
	# the pack keeps to the far half of the bridge: the guards on Haven's north gate reach 58 m,
	# and anything nearer than z = 72 is shot from the towers before the survivor gets to it
	PoiHaven._sign(w, b, Vector3(5.2, w.height(5.2, 122.5) + 1.9, 122.5), 0.12, "NORTH ROAD\nASH BRIDGE  -  DOWNTOWN\nTHE DEAD OWN IT", Color(0.32, 0.05, 0.03), 44, true)
	for e: Array in [["walker", -2.4, 69.0], ["walker", 2.6, 65.0], ["walker", -1.6, 61.0], ["walker", 1.8, 58.0], ["runner", 0.0, 63.0]]:
		var mx := float(e[1])
		var mz := float(e[2])
		w.spawn_monster(String(e[0]), Vector3(mx, maxf(w.height(mx, mz), BRIDGE_Y) + 0.8, mz), 3, {"leash": 30.0})

static func _gas_station(w: World, b: WorldBuilder) -> void:
	var g := World.GAS
	b.box(Vector3(34, 0.1, 26), g + Vector3(0, 0.05, 0), "concrete", Vector3.ZERO, true, Color(0.65, 0.64, 0.6))
	for px in [-6.0, 6.0]:
		for pz in [-3.5, 3.5]:
			b.box(Vector3(0.4, 5.0, 0.4), g + Vector3(px - 5, 2.5, pz - 6), "metal", Vector3.ZERO, true, Color(0.7, 0.7, 0.72))
	b.box(Vector3(14, 0.6, 9), g + Vector3(-5, 5.3, -6), "metal", Vector3.ZERO, true, Color(0.8, 0.25, 0.2))
	# soffit: stained panels, a few gone, a couple of tubes still buzzing, others hanging
	var dr := RandomNumberGenerator.new()
	dr.seed = 5150
	for ix in 7:
		for iz in 4:
			if dr.randf() < 0.14:
				continue
			var pp := g + Vector3(-5 - 6.0 + ix * 2.0, 4.98, -6 - 3.375 + iz * 2.25)
			b.box(Vector3(1.96, 0.04, 2.2), pp, "metal", Vector3(dr.randf_range(-0.03, 0.03), 0, dr.randf_range(-0.03, 0.03)), false, Color(0.5, 0.48, 0.44).darkened(dr.randf_range(0.0, 0.35)))
	for k in 6:
		var tp := g + Vector3(-10.5 + k * 2.2, 4.9, -6 + dr.randf_range(-2.5, 2.5))
		var live := k == 1 or k == 4
		var hang := 0.0 if live or dr.randf() < 0.5 else dr.randf_range(0.3, 0.9)
		b.box(Vector3(1.3, 0.07, 0.12), tp + Vector3(0, -0.06, 0), "glow_white" if live else "metal", Vector3(0, 0, hang), false, Color(0.62, 0.62, 0.6))
	var tube := b.light(g + Vector3(-5, 4.4, -6), Color(0.86, 0.95, 0.88), 11.0, 0.9)
	w._flicker.append({"l": tube, "base": 0.9})
	for k in 3:
		b.box(Vector3(0.8, 1.6, 0.6), g + Vector3(-10 + k * 5, 0.8, -6), "metal", Vector3.ZERO, true, Color(0.85, 0.82, 0.75))
	# mini-mart
	var m := g + Vector3(8, 0, 4)
	var mt := Color(0.82, 0.78, 0.7)
	b.wall(m + Vector3(-6, 0, -5), m + Vector3(6, 0, -5), 3.6, 0.3, "plaster", mt, [[3.0, 1.6, 2.4], [8.5, 4.0, 2.2]])
	b.wall(m + Vector3(-6, 0, 5), m + Vector3(6, 0, 5), 3.6, 0.3, "plaster", mt)
	b.wall(m + Vector3(-6, 0, -5), m + Vector3(-6, 0, 5), 3.6, 0.3, "plaster", mt)
	b.wall(m + Vector3(6, 0, -5), m + Vector3(6, 0, 5), 3.6, 0.3, "plaster", mt)
	b.box(Vector3(12.6, 0.3, 10.6), m + Vector3(0, 3.75, 0), "concrete", Vector3.ZERO, true, Color(0.5, 0.5, 0.5))
	# Day One's first run ends in here: six things to open (zone "gas": only these count for
	# "search the mini-mart"), each with something sure in it on top of what it rolls, so the
	# haul is worth carrying home: meat and water for the stove, scrap for the bench.
	w.container("supermarket", m + Vector3(-1, 0, 1.5), 0.0, "gas", 3, {"bonus": [{"id": "dirty_water", "count": 1}]})
	w.container("supermarket", m + Vector3(3, 0, 1.5), 0.0, "gas", 3, {"bonus": [{"id": "beans", "count": 1}]})
	w.container("fridge", m + Vector3(5.2, 0, -2), -PI * 0.5, "gas", 3, {"bonus": [{"id": "raw_meat", "count": 1}]})
	w.container("register", m + Vector3(-4, 0, -2.5), PI * 0.5, "gas", 3)
	w.container("toolbox", m + Vector3(-5, 0, 4), 0.0, "gas", 3, {"bonus": [{"id": "scrap", "count": 3}]})
	w.container("crate", m + Vector3(4.6, 0, 3.9), 0.6, "gas", 3, {"bonus": [{"id": "scrap", "count": 2}, {"id": "dirty_water", "count": 1}]})
	_mart_dressing(w, b, m)
	b.neon_text("LAST CHANCE GAS", g + Vector3(-5, 6.4, -1.4), 0.0, "red", 80)
	b.light(m + Vector3(0, 3.0, 0), Color(0.85, 0.95, 1.0), 9.0, 0.8)
	# the way in, made obvious from the pumps and the road: the doorway is framed in a strip of
	# green tube that still works, with a lamp over it and a painted board beside it
	var door := m + Vector3(-3, 0, -5)
	for sx in [-0.95, 0.95]:
		b.box(Vector3(0.09, 2.5, 0.09), door + Vector3(sx, 1.25, -0.22), "neon_green", Vector3.ZERO, false)
	b.box(Vector3(2.0, 0.09, 0.09), door + Vector3(0, 2.52, -0.22), "neon_green", Vector3.ZERO, false)
	b.light(door + Vector3(0, 2.2, -1.2), Color(0.45, 1.0, 0.55), 7.0, 1.3)
	b.box(Vector3(2.4, 0.03, 1.5), door + Vector3(0, 0.12, -1.1), "rusty", Vector3(0, 0.04, 0), false, Color(0.5, 0.2, 0.14))
	var mart_sign := Label3D.new()
	mart_sign.text = "MINI-MART\nFOOD  -  TOOLS  -  COLD DRINKS"
	mart_sign.font = WastelandArt.font_stencil()
	mart_sign.font_size = 56
	mart_sign.outline_size = 10
	mart_sign.modulate = Color(0.95, 0.9, 0.7)
	mart_sign.outline_modulate = Color(0.12, 0.08, 0.05)
	mart_sign.position = door + Vector3(0, 3.1, -0.2)
	mart_sign.rotation.y = PI
	w.add_child(mart_sign)
	w.car_wreck(g + Vector3(-9, 0, 4), 1.4, rng, 3)
	for i in 3:
		var wp := g + Vector3(rng.randf_range(-12, 12), 0.3, rng.randf_range(-10, 10))
		# not inside the car parked by the pumps (World._spawn_vehicles): one of the three used to
		# spawn wedged in its body and stood there in "chase" for ever
		if Vector2(wp.x - (g.x + 6.0), wp.z - (g.z - 8.0)).length() < 4.0:
			wp += Vector3(-6.0, 0, 3.0)
		w.spawn_monster("walker", wp, 3)
