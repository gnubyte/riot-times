class_name PoiHaven
extends RefCounted
# HAVEN — the walled safe zone. Three gates (chokepoints when the horde comes),
# guard towers, trader, workbench, kitchen, bunkhouse + stash, bounty board, campfire.

static func build(w: World, b: WorldBuilder) -> void:
	var c := World.HAVEN
	var wall_tint := Color(0.75, 0.68, 0.6)
	var x0 := c.x - 35.0
	var x1 := c.x + 35.0
	var z0 := c.z - 35.0
	var z1 := c.z + 35.0
	# concrete footing + scrap walls with gate openings
	b.wall(Vector3(x0, 0, z0), Vector3(x1, 0, z0), 4.6, 0.7, "corrugated", wall_tint, [[35.0, 10.0]])
	b.wall(Vector3(x0, 0, z1), Vector3(x1, 0, z1), 4.6, 0.7, "corrugated", wall_tint)
	b.wall(Vector3(x0, 0, z0), Vector3(x0, 0, z1), 4.6, 0.7, "corrugated", wall_tint, [[35.0, 10.0]])
	b.wall(Vector3(x1, 0, z0), Vector3(x1, 0, z1), 4.6, 0.7, "corrugated", wall_tint, [[35.0, 10.0]])
	for p in [[Vector3(x0, 0, z0), Vector3(x1, 0, z0)], [Vector3(x0, 0, z1), Vector3(x1, 0, z1)], [Vector3(x0, 0, z0), Vector3(x0, 0, z1)], [Vector3(x1, 0, z0), Vector3(x1, 0, z1)]]:
		var a: Vector3 = p[0]
		var e: Vector3 = p[1]
		var length := a.distance_to(e)
		var dir := (e - a).normalized()
		var n := int(length / 2.2)
		for i in n:
			var t := (i + 0.5) / n
			var pos := a.lerp(e, t) + Vector3(0, 4.9, 0)
			b.box(Vector3(0.12, 0.9, 0.12), pos, "rusty", Vector3(randf_range(-0.3, 0.3), 0, randf_range(-0.3, 0.3)), false, Color(0.6, 0.55, 0.5))
		b.box(Vector3(0.9 if absf(dir.x) < 0.5 else length, 0.18, length if absf(dir.x) < 0.5 else 0.9), a.lerp(e, 0.5) + Vector3(0, 0.09, 0), "concrete", Vector3.ZERO, false, Color(0.7, 0.68, 0.64))
	# gates: frames, towers with guards, sandbags
	_gate(w, b, Vector3(c.x, 0, z0), 0.0)
	_gate(w, b, Vector3(x0, 0, c.z), PI * 0.5)
	_gate(w, b, Vector3(x1, 0, c.z), PI * 0.5)
	# ground: churned brown yard, the trodden paths packed pale with dust and duckboards
	# laid over the worst of the mud
	b.box(Vector3(70, 0.06, 70), Vector3(c.x, 0.03, c.z), "dust", Vector3.ZERO, false, Color(0.5, 0.45, 0.39))
	b.box(Vector3(6, 0.08, 70), Vector3(c.x, 0.05, c.z), "dust", Vector3.ZERO, false, Color(0.58, 0.55, 0.51))
	b.box(Vector3(70, 0.08, 6), Vector3(c.x, 0.05, c.z), "dust", Vector3.ZERO, false, Color(0.58, 0.55, 0.51))
	# trader shack (NE)
	var tpos := c + Vector3(22, 0, -23)
	_shack(b, tpos, Vector2(10, 8), Color(0.55, 0.42, 0.3), PI * 0.5)
	w.container("trader", tpos + Vector3(-2.2, 0, 0), PI * 0.5)
	b.neon_text("MAGS' TRADING POST", tpos + Vector3(-5.2, 4.1, 0), -PI * 0.5, "orange", 70)
	# workbench shed (NW)
	var wpos := c + Vector3(-22, 0, -23)
	_shack(b, wpos, Vector2(10, 8), Color(0.5, 0.45, 0.4), -PI * 0.5)
	w.container("workbench", wpos + Vector3(1.5, 0, 0), -PI * 0.5)
	w.container("toolbox", wpos + Vector3(2.5, 1.05, 2.2), 0.0, "", 1)
	# kitchen pavilion (SW)
	var kpos := c + Vector3(-22, 0, 20)
	for px in [-4.5, 4.5]:
		for pz in [-4.5, 4.5]:
			b.box(Vector3(0.3, 3.2, 0.3), kpos + Vector3(px, 1.6, pz), "wood", Vector3.ZERO, true, Color(0.7, 0.6, 0.5))
	b.box(Vector3(10.5, 0.25, 10.5), kpos + Vector3(0, 3.3, 0), "corrugated", Vector3(0, 0, 0.05), true, Color(0.6, 0.5, 0.42))
	w.container("stove", kpos + Vector3(0, 0, -2), 0.0)
	b.box(Vector3(3.0, 0.1, 1.2), kpos + Vector3(0, 0.95, 2.2), "wood", Vector3.ZERO, true, Color(0.75, 0.6, 0.45))
	b.box(Vector3(0.1, 0.9, 1.0), kpos + Vector3(-1.4, 0.45, 2.2), "wood", Vector3.ZERO, false)
	b.box(Vector3(0.1, 0.9, 1.0), kpos + Vector3(1.4, 0.45, 2.2), "wood", Vector3.ZERO, false)
	w.container("fridge", kpos + Vector3(3.8, 0, -3.5), 0.0, "", 1)
	# bunkhouse (SE) with bed + stash
	var bpos := c + Vector3(22, 0, 22)
	b.wall(bpos + Vector3(-6, 0, -5), bpos + Vector3(6, 0, -5), 3.4, 0.35, "wood", Color(0.62, 0.48, 0.36))
	b.wall(bpos + Vector3(-6, 0, 5), bpos + Vector3(6, 0, 5), 3.4, 0.35, "wood", Color(0.62, 0.48, 0.36))
	b.wall(bpos + Vector3(-6, 0, -5), bpos + Vector3(-6, 0, 5), 3.4, 0.35, "wood", Color(0.62, 0.48, 0.36), [[5.0, 1.8, 2.4]])
	b.wall(bpos + Vector3(6, 0, -5), bpos + Vector3(6, 0, 5), 3.4, 0.35, "wood", Color(0.62, 0.48, 0.36))
	b.box(Vector3(13, 0.3, 11), bpos + Vector3(0, 3.55, 0), "corrugated", Vector3(0.05, 0, 0), true, Color(0.55, 0.42, 0.35))
	w.container("bed", bpos + Vector3(2.5, 0, 0), 0.0)
	w.container("stash", bpos + Vector3(-4.6, 0, -3.6), PI * 0.5)
	b.light(bpos + Vector3(0, 2.8, 0), Color(1.0, 0.75, 0.45), 9.0, 1.2)
	# bounty board near the north gate
	w.container("board", c + Vector3(7, 0, -28), 0.0)
	# central campfire with log benches
	w.container("campfire", c + Vector3(0, 0, 3), 0.0)
	for i in 4:
		var a := TAU * i / 4.0 + 0.4
		# split log benches: a round trunk with its top adzed flat, chocked on two stumps
		var by := -a + PI * 0.5
		var bp := c + Vector3(cos(a) * 3.2, 0.0, 3 + sin(a) * 3.2)
		var ax := Vector3(cos(by), 0, -sin(by))
		b.add_box_col(Vector3(2.2, 0.45, 0.45), Transform3D(Basis(Vector3.UP, by), bp + Vector3(0, 0.22, 0)))
		b.cyl(0.21, 2.3, bp + Vector3(0, 0.3, 0), "bark", false, Color(0.55, 0.46, 0.38), 9, Wasteland._along(ax))
		b.box(Vector3(2.1, 0.04, 0.26), bp + Vector3(0, 0.5, 0), "wood", Vector3(0, by, 0), false, Color(0.62, 0.52, 0.4))
		for e in [-0.75, 0.75]:
			b.cyl(0.16, 0.24, bp + ax * e + Vector3(0, 0.12, 0), "bark", false, Color(0.45, 0.38, 0.3), 7)
	# well, garden, generator, floodlights
	b.cyl(1.0, 1.0, c + Vector3(-8, 0.5, 11), "rock", true, Color(0.7, 0.68, 0.64), 12)
	b.box(Vector3(0.15, 2.4, 0.15), c + Vector3(-8.9, 1.2, 11), "wood", Vector3.ZERO, false)
	b.box(Vector3(0.15, 2.4, 0.15), c + Vector3(-7.1, 1.2, 11), "wood", Vector3.ZERO, false)
	b.box(Vector3(2.2, 0.15, 0.15), c + Vector3(-8, 2.4, 11), "wood", Vector3.ZERO, false)
	for gx in 3:
		b.box(Vector3(2.5, 0.25, 4.0), c + Vector3(-6 + gx * 3.5, 0.12, 30), "dust", Vector3.ZERO, false, Color(0.45, 0.32, 0.22))
		for k in 4:
			b.box(Vector3(0.25, 0.5, 0.25), c + Vector3(-6 + gx * 3.5, 0.45, 28.6 + k * 0.9), "leaves", Vector3.ZERO, false, Color(0.7, 1.0, 0.6))
	b.box(Vector3(2.0, 1.4, 1.2), c + Vector3(30, 0.7, 30), "rusty", Vector3.ZERO, true, Color(0.5, 0.55, 0.4))
	for fp in [Vector3(-30, 0, -30), Vector3(30, 0, -30), Vector3(-30, 0, 30), Vector3(0, 0, 0) + Vector3(12, 0, 8)]:
		b.box(Vector3(0.2, 7.0, 0.2), c + fp + Vector3(0, 3.5, 0), "metal", Vector3.ZERO, true, Color(0.5, 0.5, 0.5))
		b.box(Vector3(0.8, 0.4, 0.5), c + fp + Vector3(0, 7.0, 0), "neon_white", Vector3.ZERO, false)
		b.light(c + fp + Vector3(0, 6.6, 0), Color(1.0, 0.92, 0.8), 22.0, 1.6, false)
	# parked buggy spot marker
	b.box(Vector3(4.5, 0.07, 7.0), c + Vector3(24, 0.04, 1), "asphalt", Vector3.ZERO, false, Color(0.6, 0.6, 0.6))
	# guards on the towers
	for gp in [Vector3(c.x - 7.5, 5.3, z0 - 2.0), Vector3(c.x + 7.5, 5.3, z0 - 2.0), Vector3(x0 - 2.0, 5.3, c.z + 7.5), Vector3(x1 + 2.0, 5.3, c.z - 7.5)]:
		w.spawn_monster("guard", gp, 6, {"name": "Haven Guard"})
	w.add_poi("haven", "HAVEN", c, 30.0, 40)
	_dress(w, b)

# Everything that makes Haven look lived in and cobbled together from scrap. Cosmetic:
# the walkways, gates and the spawn stay clear, and it draws from its own RNG.
static func _dress(w: World, b: WorldBuilder) -> void:
	var c := World.HAVEN
	var r := RandomNumberGenerator.new()
	r.seed = 7707
	# ---- duckboards down the middle of both paths: planks nailed across three runner
	# beams that sit on railway sleepers bedded into a strip of trodden mud
	for i in 108:
		var t := -33.0 + i * 0.62
		if r.randf() < 0.93:
			b.box(Vector3(r.randf_range(2.1, 2.4), 0.05, r.randf_range(0.62, 0.66)), c + Vector3(r.randf_range(-0.08, 0.08), 0.215 + r.randf_range(-0.008, 0.008), t), "wood", Vector3(0, r.randf_range(-0.03, 0.03), r.randf_range(-0.012, 0.012)), false, Color(0.46, 0.4, 0.33).darkened(r.randf_range(0.0, 0.35)))
		if r.randf() < 0.93 and absf(t) > 2.0:
			b.box(Vector3(r.randf_range(0.62, 0.66), 0.05, r.randf_range(2.1, 2.4)), c + Vector3(t, 0.215 + r.randf_range(-0.008, 0.008), r.randf_range(-0.08, 0.08)), "wood", Vector3(0, r.randf_range(-0.03, 0.03), 0), false, Color(0.46, 0.4, 0.33).darkened(r.randf_range(0.0, 0.35)))
	for s in [-0.85, 0.0, 0.85]:
		b.box(Vector3(0.16, 0.1, 68), c + Vector3(s, 0.14, 0), "wood", Vector3.ZERO, false, Color(0.4, 0.34, 0.26))
		b.box(Vector3(68, 0.1, 0.16), c + Vector3(0, 0.14, s), "wood", Vector3.ZERO, false, Color(0.4, 0.34, 0.26))
	for k in 23:
		var t2 := -33.0 + k * 3.0
		# sleepers stay tucked under the planks (2.1 m+), so no dark ends poke out
		b.box(Vector3(1.9, 0.1, 0.26), c + Vector3(0, 0.08, t2), "wood", Vector3(0, r.randf_range(-0.04, 0.04), 0), false, Color(0.38, 0.31, 0.24))
		if absf(t2) > 2.0:
			b.box(Vector3(0.26, 0.1, 1.9), c + Vector3(t2, 0.08, 0), "wood", Vector3(0, r.randf_range(-0.04, 0.04), 0), false, Color(0.38, 0.31, 0.24))
	b.box(Vector3(3.2, 0.02, 68), c + Vector3(0, 0.095, 0), "dust", Vector3.ZERO, false, Color(0.42, 0.35, 0.27))
	b.box(Vector3(68, 0.02, 3.2), c + Vector3(0, 0.094, 0), "dust", Vector3.ZERO, false, Color(0.42, 0.35, 0.27))
	# ---- the yard floor: churned mud wallows, gravel spread where it got too soft, and
	# oil-dark stains, so the sand between the buildings is not one flat colour
	var rp := RandomNumberGenerator.new()
	rp.seed = 7711
	for i in 46:
		var px := rp.randf_range(-33.0, 33.0)
		var pz := rp.randf_range(-33.0, 33.0)
		if not Wasteland._haven_ok(c.x + px, c.z + pz):
			continue
		var kind := rp.randf()
		var base := Color(0.3, 0.24, 0.18) if kind < 0.45 else (Color(0.56, 0.54, 0.5) if kind < 0.8 else Color(0.17, 0.15, 0.13))
		var key := "rock" if kind >= 0.45 and kind < 0.8 else "dust"
		var rr := rp.randf_range(0.8, 2.3) * (0.6 if kind >= 0.8 else 1.0)
		for k in 5:
			var o := Vector3(rp.randf_range(-1.0, 1.0), 0, rp.randf_range(-1.0, 1.0)) * rr * 0.7
			b.cyl(rr * rp.randf_range(0.45, 0.85), 0.02, c + Vector3(px, 0.062 + i * 0.0004 + k * 0.003, pz) + o, key, false, base.darkened(rp.randf_range(0.0, 0.2)), 16, Vector3(0, rp.randf() * TAU, 0))
	# ---- patchwork on the wall: every sheet a different find, braced from inside
	var sheet_cols := [Color(0.55, 0.26, 0.17), Color(0.3, 0.42, 0.42), Color(0.66, 0.54, 0.2), Color(0.62, 0.6, 0.55), Color(0.36, 0.3, 0.26), Color(0.48, 0.2, 0.14)]
	var walls := [
		[Vector3(-35, 0, -35), Vector3(1, 0, 0), Vector3(0, 0, 1), 35.0],     # north (gate at the middle)
		[Vector3(-35, 0, 35), Vector3(1, 0, 0), Vector3(0, 0, -1), -1.0],     # south (solid)
		[Vector3(-35, 0, -35), Vector3(0, 0, 1), Vector3(1, 0, 0), 35.0],     # west
		[Vector3(35, 0, -35), Vector3(0, 0, 1), Vector3(-1, 0, 0), 35.0],     # east
	]
	for wl in walls:
		var o: Vector3 = c + wl[0]
		var d: Vector3 = wl[1]
		var inn: Vector3 = wl[2]
		var gate: float = wl[3]
		var yaw := atan2(inn.x, inn.z)
		var t := 0.6
		while t < 69.0:
			var pw := r.randf_range(1.4, 2.8)
			var mid := t + pw * 0.5
			if gate < 0.0 or absf(mid - gate) > 6.4:
				for side in [1.0, -1.0]:
					if r.randf() < 0.72:
						var ph := r.randf_range(1.2, 2.6)
						var py := r.randf_range(0.2, 4.4 - ph)
						var k := r.randf()
						var key := "corrugated"
						var col: Color = sheet_cols[r.randi() % sheet_cols.size()]
						if k < 0.22:
							key = "wood"
							col = Color(0.62, 0.54, 0.42).darkened(r.randf_range(0.0, 0.3))
						elif k < 0.34:
							key = "rusty"
						b.box(Vector3(pw, ph, 0.05), o + d * mid + inn * (float(side) * 0.39) + Vector3(0, py + ph * 0.5, 0), key, Vector3(0, yaw, r.randf_range(-0.05, 0.05)), false, col.darkened(r.randf_range(0.0, 0.2)))
				# timber braces leaning on the inside
				if r.randf() < 0.3:
					b.box(Vector3(0.16, 4.6, 0.16), o + d * mid + inn * 1.5 + Vector3(0, 1.9, 0), "wood", (Basis(Vector3.UP, yaw) * Basis(Vector3(1, 0, 0), -0.55)).get_euler(), false, Color(0.42, 0.35, 0.28))
				# stakes and a coil of wire along the top
				if r.randf() < 0.5:
					b.cyl(0.22, pw, o + d * mid + Vector3(0, 4.82, 0), "chain", false, Color(0.5, 0.48, 0.46), 6, Wasteland._along(d))
				# paint on the outside: warnings for whoever walks up
				if r.randf() < 0.1:
					Wasteland.paint_mark(b, r, o + d * mid - inn * 0.42 + Vector3(0, r.randf_range(1.4, 2.6), 0), -inn, -1, 1.3)
			t += pw + r.randf_range(0.0, 0.5)
	# ---- outside: stake barricades, tyres and scrap heaped against the wall
	for i in 26:
		var side_i := i % 4
		var along := r.randf_range(-33.0, 33.0)
		if side_i != 1 and absf(along) < 9.0:
			continue
		var out := 37.4 + r.randf_range(0.0, 1.6)
		var p := c
		var face := 0.0
		match side_i:
			0:
				p += Vector3(along, 0, -out)
			1:
				p += Vector3(along, 0, out)
			2:
				p += Vector3(-out, 0, along)
				face = PI * 0.5
			_:
				p += Vector3(out, 0, along)
				face = PI * 0.5
		p.y = w.height(p.x, p.z)
		var k2 := r.randf()
		if k2 < 0.5:
			# cheval de frise: sharpened timbers crossed over a log
			b.cyl(0.11, 2.6, p + Vector3(0, 0.75, 0), "bark", false, Color(0.4, 0.33, 0.27), 6, Vector3(0, face, PI / 2.0))
			for q in 5:
				var qx := -1.0 + q * 0.5
				var bas := Basis(Vector3.UP, face)
				for tilt in [0.7, -0.7]:
					b.cyl(0.05, 2.1, p + bas * Vector3(qx, 0.75, 0), "wood", false, Color(0.46, 0.38, 0.3), 5, (bas * Basis(Vector3(0, 0, 1), 0.0) * Basis(Vector3(1, 0, 0), tilt)).get_euler(), 0.012)
			b.add_box_col(Vector3(2.6, 1.3, 1.4), Transform3D(Basis(Vector3.UP, face), p + Vector3(0, 0.65, 0)))
		elif k2 < 0.75:
			Wasteland.tyre_stack(b, r, p, r.randi_range(2, 5), true)
			if r.randf() < 0.6:
				Wasteland.tyre_flat(b, r, p + Vector3(r.randf_range(-1.2, 1.2), 0, r.randf_range(-1.2, 1.2)))
		else:
			Wasteland.scrap_pile(b, r, p, r.randf_range(0.8, 1.2), true)
	# ---- trader's corner (NE): stock piled outside, an awning, bulbs on a wire
	var tp := c + Vector3(22, 0, -23)
	Wasteland.crate_stack(b, r, tp + Vector3(6.6, 0, -3.0), 0.2, true)
	Wasteland.crate_stack(b, r, tp + Vector3(6.4, 0, 3.2), -0.3, true)
	Wasteland.drum_cluster(b, r, tp + Vector3(-6.5, 0, 3.0), 3, true)
	Wasteland.pallet(b, r, tp + Vector3(7.6, 0, 0.5), 0.3)
	Wasteland.pallet(b, r, tp + Vector3(-6.3, 0, -3.4), 1.2, 1.25)
	Wasteland.tarp(b, r, tp + Vector3(7.2, 0, 0), 0.0, Vector2(3.6, 6.0), 2.9)
	Wasteland.string_lights(b, r, tp + Vector3(5.4, 3.5, -4.2), c + Vector3(12, 6.6, 8), 0.07)
	# ---- workshop corner (NW): scrap, tyres, an engine on a stand, oil on the dirt
	var wp := c + Vector3(-22, 0, -23)
	Wasteland.scrap_pile(b, r, wp + Vector3(-7.0, 0, 3.4), 1.2, true)
	Wasteland.tyre_stack(b, r, wp + Vector3(-7.4, 0, -2.6), 5, true)
	Wasteland.tyre_stack(b, r, wp + Vector3(-6.6, 0, -3.4), 3, true)
	Wasteland.tyre_flat(b, r, wp + Vector3(-8.2, 0, -1.0))
	b.box(Vector3(0.9, 0.6, 0.7), wp + Vector3(6.4, 0.75, 2.6), "rusty", Vector3(0, 0.4, 0), true, Color(0.3, 0.28, 0.26))
	for s in [-1.0, 1.0]:
		b.box(Vector3(0.08, 0.5, 0.9), wp + Vector3(6.4 + float(s) * 0.4, 0.25, 2.6), "metal", Vector3(0, 0.4, 0), false, Color(0.4, 0.38, 0.36))
	b.cyl(1.3, 0.02, wp + Vector3(6.4, 0.07, 2.4), "rubber", false, Color(0.05, 0.045, 0.04), 10)
	Wasteland.drum_cluster(b, r, wp + Vector3(6.6, 0, -3.2), 2, true)
	Wasteland.string_lights(b, r, wp + Vector3(-5.4, 3.5, -4.2), c + Vector3(-30, 6.6, -30), 0.08)
	# ---- kitchen (SW): firewood, water drums, washing on a line
	var kp := c + Vector3(-22, 0, 20)
	for row in 3:
		for q in 6 - row:
			b.cyl(0.13, 1.0, kp + Vector3(-6.3, 0.14 + row * 0.24, -3.0 + q * 0.27 + row * 0.13), "bark", false, Color(0.46, 0.38, 0.3).darkened(r.randf_range(0.0, 0.25)), 6, Vector3(0, 0, PI / 2.0))
	b.add_box_col(Vector3(1.0, 0.75, 1.7), Transform3D(Basis(), kp + Vector3(-6.3, 0.37, -2.3)))
	Wasteland.drum_cluster(b, r, kp + Vector3(6.2, 0, 4.4), 3, true)
	Wasteland.rag_line(b, r, kp + Vector3(4.5, 2.6, 4.5), c + Vector3(-8.9, 2.3, 11))
	Wasteland.crate(b, r, kp + Vector3(-3.0, 0, 3.6), 0.3, 0.6, true)
	# ---- bunkhouse (SE): tents for those without a bunk, washing, a few crates
	var bp := c + Vector3(22, 0, 22)
	Wasteland.tent(b, r, c + Vector3(9.5, 0, 26.5), 0.25)
	Wasteland.tent(b, r, c + Vector3(10.2, 0, 30.6), -0.2)
	Wasteland.tent(b, r, c + Vector3(-12.5, 0, 6.0) + Vector3(-12, 0, -18), 1.1)
	Wasteland.rag_line(b, r, bp + Vector3(-6.2, 2.7, -5.0), c + Vector3(12, 2.6, 8))
	Wasteland.crate_stack(b, r, bp + Vector3(-7.4, 0, 3.6), 0.1, true)
	Wasteland.tarp(b, r, c + Vector3(27.5, 0, 9.5), PI * 0.5, Vector2(5.5, 4.6), 3.0)      # shade over the buggy bay
	Wasteland.tyre_stack(b, r, c + Vector3(29.6, 0, 6.0), 3, true)
	Wasteland.drum_cluster(b, r, c + Vector3(29.8, 0, 12.6), 2, true)
	# tyre ruts from the east gate to the bay
	for s in [-0.75, 0.75]:
		b.box(Vector3(11.0, 0.02, 0.28), c + Vector3(29.5, 0.105, 0.5 + float(s)), "rubber", Vector3(0, 0.06, 0), false, Color(0.22, 0.19, 0.16))
	# ---- the yard: cold ash round the fire, bulbs overhead, a scrap windmill for the genny
	b.cyl(1.7, 0.02, c + Vector3(0, 0.1, 3), "rubber", false, Color(0.03, 0.028, 0.025), 12)
	b.cyl(2.4, 0.02, c + Vector3(0.2, 0.095, 3.1), "dust", false, Color(0.2, 0.18, 0.16), 11)
	var hub := c + Vector3(12, 6.7, 8)
	Wasteland.string_lights(b, r, hub, c + Vector3(-30, 6.6, 30), 0.05)
	Wasteland.string_lights(b, r, hub, c + Vector3(30, 6.6, -30), 0.05)
	Wasteland.cable(b, hub, c + Vector3(30, 5.0, 30), 0.06)
	var mill := c + Vector3(31.5, 0, 26.5)
	for lx in [-0.7, 0.7]:
		for lz in [-0.7, 0.7]:
			b.box(Vector3(0.12, 10.0, 0.12), mill + Vector3(float(lx) * 0.6, 5.0, float(lz) * 0.6), "rusty", Vector3(float(lz) * -0.07, 0, float(lx) * 0.07), false, Color(0.42, 0.36, 0.3))
	for ty in [2.5, 5.0, 7.5]:
		for s in [-1.0, 1.0]:
			b.box(Vector3(1.3, 0.07, 0.07), mill + Vector3(0, ty, float(s) * 0.5), "rusty", Vector3(0, 0, 0.5 * float(s)), false, Color(0.4, 0.34, 0.28))
			b.box(Vector3(0.07, 0.07, 1.3), mill + Vector3(float(s) * 0.5, ty, 0), "rusty", Vector3(0.5 * float(s), 0, 0), false, Color(0.4, 0.34, 0.28))
	b.add_box_col(Vector3(1.4, 10.0, 1.4), Transform3D(Basis(), mill + Vector3(0, 5.0, 0)))
	b.box(Vector3(0.5, 0.5, 1.2), mill + Vector3(0, 10.2, 0), "rusty", Vector3(0, 0.6, 0), false, Color(0.36, 0.3, 0.26))
	for q in 5:
		var ba := TAU * q / 5.0 + 0.3
		var bl := Basis(Vector3.UP, 0.6) * Basis(Vector3(0, 0, 1), ba)
		b.box(Vector3(0.5, 2.4, 0.04), mill + Vector3(0, 10.2, 0) + Basis(Vector3.UP, 0.6) * Vector3(0, 0, 0.7) + bl * Vector3(0, 1.4, 0), "corrugated", (bl * Basis(Vector3.UP, 0.35)).get_euler(), false, Color(0.6, 0.56, 0.5).darkened(q * 0.06))
	b.box(Vector3(0.06, 1.1, 1.6), mill + Vector3(0, 10.2, 0) + Basis(Vector3.UP, 0.6) * Vector3(0, 0.3, -1.3), "corrugated", Vector3(0, 0.6, 0), false, Color(0.5, 0.22, 0.14))
	# ---- gate towers: faded banners and a row of trophies
	for gate in [[Vector3(0, 0, -35), 0.0], [Vector3(-35, 0, 0), PI * 0.5], [Vector3(35, 0, 0), PI * 0.5]]:
		var gp: Vector3 = c + gate[0]
		var gy: float = gate[1]
		var gb := Basis(Vector3.UP, gy)
		for side in [-1.0, 1.0]:
			b.box(Vector3(1.0, 2.6, 0.03), gp + gb * Vector3(float(side) * 5.6, 3.6, -0.5), "sandbag", Vector3(0, gy, r.randf_range(-0.04, 0.04)), false, Color(0.5, 0.14, 0.1) if r.randf() < 0.5 else Color(0.2, 0.26, 0.2))
			Wasteland.tyre_stack(b, r, gp + gb * Vector3(float(side) * 5.9, 0, -5.6), r.randi_range(2, 4), true)
		Wasteland.paint_mark(b, r, gp + gb * Vector3(-8.5, 2.0, -0.42), gb * Vector3(0, 0, -1), 3, 1.4)
	# ---- weeds along the foot of the wall, inside and out
	for i in 150:
		var side_w := i % 4
		var al := r.randf_range(-34.0, 34.0)
		if side_w != 1 and absf(al) < 6.0:
			continue
		var off := 34.3 - r.randf_range(0.0, 1.0) if r.randf() < 0.5 else 35.7 + r.randf_range(0.0, 2.5)
		var tp2 := c
		match side_w:
			0:
				tp2 += Vector3(al, 0, -off)
			1:
				tp2 += Vector3(al, 0, off)
			2:
				tp2 += Vector3(-off, 0, al)
			_:
				tp2 += Vector3(off, 0, al)
		tp2.y = 0.05 if off < 35.0 else w.ground_y(tp2.x, tp2.z) - 0.02
		Wasteland.tuft(tp2, r, r.randf_range(0.6, 1.3), 1 if r.randf() < 0.15 else 0)
	# ---- litter where the wind piles it: the south wall and the corners
	Wasteland.trash_drift(b, r, c + Vector3(-14, 0.08, 33.6), 0.0, 9.0, 1.0, 14)
	Wasteland.trash_drift(b, r, c + Vector3(16, 0.08, 33.6), 0.0, 8.0, 1.0, 12)
	Wasteland.trash_drift(b, r, c + Vector3(-33.6, 0.08, -14), PI * 0.5, 8.0, 1.0, 12)
	Wasteland.skeleton(b, r, c + Vector3(-41.0, w.height(c.x - 41.0, c.z + 20.0) + 0.02, 20.0), 0.8)
	Wasteland.skeleton(b, r, c + Vector3(12.0, w.height(c.x + 12.0, c.z - 44.0) + 0.02, -44.0), 2.1)
	_yard(b)
	_landmarks(w, b)

# The yard floor: mud churned up wherever people work, standing water that never dries,
# ruts from the gates, planks and grit trodden in. Flat overlays, no collision.
static func _yard(b: WorldBuilder) -> void:
	var c := World.HAVEN
	var r := RandomNumberGenerator.new()
	r.seed = 8808
	var mud := Color(0.3, 0.25, 0.2)
	var spots := [[Vector3(-8, 0, 11), 5.0], [Vector3(-22, 0, 20), 7.0], [Vector3(22, 0, -23), 6.5], [Vector3(-22, 0, -23), 6.0],
		[Vector3(0, 0, -29), 6.0], [Vector3(-29, 0, 0), 5.0], [Vector3(29, 0, 0), 6.0], [Vector3(24, 0, 6), 6.5],
		[Vector3(-12, 0, -8), 4.0], [Vector3(14, 0, 16), 4.5], [Vector3(-16, 0, 30), 4.0], [Vector3(6, 0, 22), 3.5]]
	var lift := 0.064
	for sp in spots:
		var at: Vector3 = sp[0]
		var rad: float = sp[1]
		for k in 4:
			var off := Vector3(r.randf_range(-1.0, 1.0), 0, r.randf_range(-1.0, 1.0)) * rad * 0.45
			lift += 0.0004
			b.cyl(rad * r.randf_range(0.35, 0.65), 0.02, c + at + off + Vector3(0, lift, 0), "dust", false, mud.darkened(r.randf_range(0.0, 0.3)), 9)
		# puddles: two or three overlapping pools in the lowest part of the mud
		for k in r.randi_range(1, 3):
			var pp := c + at + Vector3(r.randf_range(-0.4, 0.4), 0, r.randf_range(-0.4, 0.4)) * rad
			for q in 2:
				b.cyl(r.randf_range(0.45, 1.3), 0.012, pp + Vector3(r.randf_range(-0.6, 0.6), 0.09 + q * 0.001, r.randf_range(-0.6, 0.6)), "puddle", false, Color(1, 1, 1), 10)
	# ruts from the north gate down to the fire, and round the buggy bay
	for s in [-0.8, 0.8]:
		for k in 9:
			b.box(Vector3(0.32, 0.02, 3.2), c + Vector3(float(s) + sin(k * 0.7) * 0.25 + 1.8, 0.1, -32.0 + k * 3.0), "dust", Vector3(0, sin(k * 0.9) * 0.1, 0), false, Color(0.22, 0.19, 0.16))
	# grit and gravel trodden into the paths, a few boards sunk in the mud
	for i in 70:
		var gp := c + Vector3(r.randf_range(-33.0, 33.0), 0.1, r.randf_range(-33.0, 33.0))
		if r.randf() < 0.5:
			gp.x = c.x + r.randf_range(-2.8, 2.8)
		b.box(Vector3(r.randf_range(0.06, 0.18), 0.05, r.randf_range(0.05, 0.14)), gp, "rock", Vector3(r.randf_range(-0.3, 0.3), r.randf() * PI, 0), false, Color(0.45, 0.42, 0.38).darkened(r.randf_range(0.0, 0.4)))
	for i in 9:
		var bp := c + Vector3(r.randf_range(-30.0, 30.0), 0.085, r.randf_range(-30.0, 30.0))
		b.box(Vector3(r.randf_range(1.2, 2.6), 0.04, r.randf_range(0.2, 0.32)), bp, "wood", Vector3(r.randf_range(-0.04, 0.04), r.randf() * PI, 0), false, Color(0.34, 0.28, 0.22).darkened(r.randf_range(0.0, 0.3)))
	# tyre ruts from the east and west gates, sweeping round to the buggy bay
	for gx in [-1.0, 1.0]:
		for s in [-0.8, 0.8]:
			for k in 8:
				var rz := float(s) + sin(k * 0.6 + gx) * 0.35 + 2.9
				b.box(Vector3(3.0, 0.02, 0.3), c + Vector3(gx * (31.0 - k * 2.9), 0.1, rz), "dust", Vector3(0, sin(k * 0.8) * 0.12, 0), false, Color(0.21, 0.18, 0.15))
	# oil and fuel stains where engines have been worked on and drums have leaked
	for op in [Vector3(-14, 0, -24), Vector3(-17, 0, -21), Vector3(18, 0, 25), Vector3(26, 0, 12), Vector3(-26, 0, 8), Vector3(8, 0, -14)]:
		for k in 2:
			b.cyl(r.randf_range(0.5, 1.3), 0.008, c + op + Vector3(r.randf_range(-0.7, 0.7), 0.1 + k * 0.001, r.randf_range(-0.7, 0.7)), "puddle", false, Color(0.12, 0.1, 0.09), 9)
	# junk piles against the walls: tyres, drums, scrap sheet, crates under tarps
	var tarp_cols := [Color(0.25, 0.32, 0.38), Color(0.4, 0.36, 0.2), Color(0.32, 0.36, 0.26)]
	var piles := [[Vector3(-31.5, 0, -12), 0.0], [Vector3(31.5, 0, 22), PI], [Vector3(-10, 0, 31.5), PI * 0.5], [Vector3(14, 0, -31.5), -PI * 0.5], [Vector3(31.5, 0, -10), PI]]
	for pn in piles.size():
		var pp: Vector3 = c + piles[pn][0]
		var py: float = piles[pn][1]
		var bas := Basis.from_euler(Vector3(0, py, 0))
		# crate stack, a tarp thrown over the top and hanging down the front
		var cs := Vector3(1.2, 0.9, 1.0)
		b.box(cs, pp + bas * Vector3(0.4, 0.45, -1.2), "wood", Vector3(0, py + r.randf_range(-0.2, 0.2), 0), true, Color(0.4, 0.32, 0.22))
		b.box(cs, pp + bas * Vector3(0.4, 0.45, 0.1), "wood", Vector3(0, py + r.randf_range(-0.2, 0.2), 0), true, Color(0.36, 0.3, 0.22))
		b.box(cs * 0.9, pp + bas * Vector3(0.4, 1.32, -0.5), "wood", Vector3(0, py + r.randf_range(-0.3, 0.3), 0), true, Color(0.42, 0.34, 0.24))
		var tc: Color = tarp_cols[pn % tarp_cols.size()]
		b.box(Vector3(1.6, 0.03, 2.4), pp + bas * Vector3(0.45, 1.75, -0.55), "carpet", Vector3(r.randf_range(-0.08, 0.08), py, r.randf_range(-0.1, 0.1)), false, tc)
		b.box(Vector3(0.03, 1.1, 2.3), pp + bas * Vector3(1.25, 1.2, -0.55), "carpet", Vector3(0, py, 0.12), false, tc.darkened(0.15))
		# tyres stacked and one leaning, a drum, scrap sheet
		for k in 3:
			b.cyl(0.36, 0.22, pp + bas * Vector3(0.6, 0.11 + k * 0.22, 1.6), "rubber", true, Color(0.07, 0.07, 0.07), 10)
		b.cyl(0.36, 0.22, pp + bas * Vector3(1.0, 0.36, 2.4), "rubber", false, Color(0.08, 0.08, 0.08), 10, Vector3(0, py, 1.2))
		b.cyl(0.3, 0.9, pp + bas * Vector3(-0.1, 0.45, 2.3), "rusty", true, Color(0.4, 0.22, 0.14).darkened(r.randf() * 0.3), 10)
		b.box(Vector3(0.04, 1.4, 1.8), pp + bas * Vector3(-0.15, 0.68, -2.5), "corrugated", Vector3(0, py + 0.3, 0.25), false, Color(0.45, 0.38, 0.3))

# Things that break Haven's skyline and tell you people live here: a water tower, a
# stacked pair of shipping containers, a radio mast on guy wires, a firing step along
# the south wall, and hand-painted signs.
static func _landmarks(w: World, b: WorldBuilder) -> void:
	var c := World.HAVEN
	var r := RandomNumberGenerator.new()
	r.seed = 9919
	var rust := Color(0.42, 0.26, 0.17)
	# ---- water tower (SW corner)
	var wt := c + Vector3(-27.0, 0, 30.0)
	for lx in [-1.4, 1.4]:
		for lz in [-1.4, 1.4]:
			b.box(Vector3(0.22, 7.0, 0.22), wt + Vector3(float(lx) * 1.08, 3.5, float(lz) * 1.08), "rusty", Vector3(float(lz) * 0.035, 0, -float(lx) * 0.035), false, Color(0.36, 0.3, 0.26))
			b.add_box_col(Vector3(0.3, 7.0, 0.3), Transform3D(Basis(), wt + Vector3(float(lx) * 1.08, 3.5, float(lz) * 1.08)))
	for ty in [2.2, 4.6]:
		for s in [-1.0, 1.0]:
			b.box(Vector3(3.2, 0.07, 0.07), wt + Vector3(0, ty, float(s) * 1.45), "rusty", Vector3(0, 0, 0.62 * float(s)), false, Color(0.34, 0.28, 0.24))
			b.box(Vector3(0.07, 0.07, 3.2), wt + Vector3(float(s) * 1.45, ty, 0), "rusty", Vector3(0.62 * float(s), 0, 0), false, Color(0.34, 0.28, 0.24))
	b.box(Vector3(3.6, 0.18, 3.6), wt + Vector3(0, 7.05, 0), "wood", Vector3.ZERO, false, Color(0.4, 0.33, 0.26))
	b.cyl(1.75, 2.8, wt + Vector3(0, 8.55, 0), "corrugated", false, Color(0.48, 0.42, 0.34), 14)
	b.cyl(1.85, 0.7, wt + Vector3(0, 10.3, 0), "rusty", false, rust, 14, Vector3.ZERO, 0.25)
	for k in 3:
		b.cyl(1.79, 0.06, wt + Vector3(0, 7.6 + k * 0.95, 0), "rusty", false, Color(0.3, 0.24, 0.2), 14)
	# ladder up one leg, pipe and valve down to a trough
	for k in 18:
		b.box(Vector3(0.42, 0.04, 0.04), wt + Vector3(-1.55, 0.4 + k * 0.38, 1.25), "rusty", Vector3.ZERO, false, Color(0.32, 0.27, 0.24))
	for s in [-0.2, 0.2]:
		b.box(Vector3(0.04, 7.0, 0.04), wt + Vector3(-1.55 + s, 3.5, 1.25), "rusty", Vector3.ZERO, false, Color(0.32, 0.27, 0.24))
	b.cyl(0.07, 7.2, wt + Vector3(0.5, 3.6, 0.3), "rusty", false, Color(0.3, 0.25, 0.22), 6)
	b.box(Vector3(1.8, 0.45, 0.7), wt + Vector3(1.2, 0.22, 0.3), "rusty", Vector3(0, 0.2, 0), true, Color(0.3, 0.32, 0.3))
	b.box(Vector3(1.7, 0.02, 0.6), wt + Vector3(1.2, 0.4, 0.3), "puddle", Vector3(0, 0.2, 0), false)
	_sign(w, b, wt + Vector3(0, 8.6, -1.82), PI, "WATER\nBOIL IT", Color(0.08, 0.06, 0.05), 54)

	# ---- shipping containers, stacked against the south wall
	var cp := c + Vector3(-15.0, 0, 31.6)
	_container_box(b, r, cp, 0.0, Color(0.42, 0.14, 0.09), true)
	_container_box(b, r, cp + Vector3(0.6, 2.6, -0.15), -0.07, Color(0.2, 0.3, 0.34), true)
	Wasteland.paint_mark(b, r, cp + Vector3(-1.0, 1.4, -1.24), Vector3(0, 0, -1), 2, 1.0)
	# ---- radio mast on guy wires (east side, clear of the gate road)
	var mp := c + Vector3(29.0, 0, -12.0)
	var mh := 16.0
	for lx in [-1.0, 1.0]:
		for lz in [-1.0, 1.0]:
			b.cyl(0.05, mh, mp + Vector3(float(lx) * 0.3, mh * 0.5, float(lz) * 0.3), "metal", false, Color(0.36, 0.34, 0.32), 5)
	for k in int(mh / 1.6):
		var yy := 0.8 + k * 1.6
		b.box(Vector3(0.62, 0.035, 0.035), mp + Vector3(0, yy, 0.3), "metal", Vector3(0, 0, 0.6), false, Color(0.36, 0.34, 0.32))
		b.box(Vector3(0.035, 0.035, 0.62), mp + Vector3(0.3, yy + 0.8, 0), "metal", Vector3(0.6, 0, 0), false, Color(0.36, 0.34, 0.32))
	b.add_box_col(Vector3(0.8, mh, 0.8), Transform3D(Basis(), mp + Vector3(0, mh * 0.5, 0)))
	b.cyl(0.03, 4.0, mp + Vector3(0, mh + 2.0, 0), "metal", false, Color(0.3, 0.3, 0.3), 4)
	for k in 3:
		b.box(Vector3(1.6 - k * 0.4, 0.03, 0.03), mp + Vector3(0, mh + 1.0 + k * 0.9, 0), "metal", Vector3(0, k * 0.8, 0), false, Color(0.3, 0.3, 0.3))
	b.box(Vector3(0.9, 0.9, 0.1), mp + Vector3(0.2, mh - 3.0, 0.35), "metal", Vector3(0, 0.3, 0), false, Color(0.55, 0.55, 0.52))
	b.box(Vector3(0.1, 0.1, 0.1), mp + Vector3(0, mh + 4.0, 0), "glow_red", Vector3.ZERO, false)
	for a in [1.2, 2.9, 4.6]:
		var anchor := mp + Vector3(cos(a) * 6.5, 0.1, sin(a) * 6.5)
		Wasteland.cable(b, mp + Vector3(0, mh * 0.85, 0), anchor, 0.01, 0.012, 3, Color(0.25, 0.25, 0.25))
		b.box(Vector3(0.4, 0.3, 0.4), anchor, "concrete", Vector3(0, a, 0), false, Color(0.5, 0.48, 0.45))
	# a generator shack at its foot
	b.box(Vector3(1.6, 1.1, 1.0), mp + Vector3(-1.8, 0.55, 1.5), "rusty", Vector3(0, 0.3, 0), true, Color(0.38, 0.4, 0.3))
	Wasteland.cable(b, mp + Vector3(-1.8, 1.0, 1.5), mp + Vector3(0, 3.0, 0.3), 0.05, 0.015, 4)
	# ---- firing step along the inside of the south wall (east half)
	var z_wall := c.z + 35.0 - 1.3
	var x := c.x + 12.0
	while x < c.x + 32.5:
		for side in [-0.6, 0.6]:
			b.box(Vector3(0.14, 2.3, 0.14), Vector3(x, 1.15, z_wall + side), "wood", Vector3(r.randf_range(-0.02, 0.02), 0, r.randf_range(-0.02, 0.02)), true, Color(0.36, 0.3, 0.24))
		b.box(Vector3(0.1, 1.0, 0.1), Vector3(x, 2.85, z_wall - 0.6), "wood", Vector3.ZERO, false, Color(0.36, 0.3, 0.24))
		x += 2.4
	b.box(Vector3(20.6, 0.08, 1.5), Vector3(c.x + 22.2, 2.34, z_wall), "wood", Vector3.ZERO, true, Color(0.44, 0.36, 0.28))
	b.box(Vector3(20.6, 0.08, 0.1), Vector3(c.x + 22.2, 3.3, z_wall - 0.6), "wood", Vector3.ZERO, false, Color(0.38, 0.31, 0.25))
	for k in 6:
		Wasteland.sandbags(b, r, Vector3(c.x + 14.0 + k * 3.4, 2.38, z_wall + 0.45), 0.0, 1.5, 2, false)
	_quarters(b, r)
	# ---- hand-painted boards
	_sign(w, b, c + Vector3(-10.0, 1.9, -33.6), 0.0, "HAVEN RULES\nNO BITES\nNO THIEVES\nNO EXCEPTIONS", Color(0.32, 0.05, 0.03), 44, true)
	_sign(w, b, c + Vector3(12.8, 1.5, -15.6), -0.5, "MAGS'\nTRADE", Color(0.06, 0.05, 0.04), 56, true)
	_sign(w, b, c + Vector3(-33.6, 1.9, 9.5), PI * 0.5, "QUARANTINE\nAT THE GATE", Color(0.3, 0.05, 0.03), 44, true)
	# ---- the first run: Day One sends every new survivor out of the east gate to Last Chance
	# Gas. A board by the gate says so, another outside points down the road, and the first
	# stretch of that road has something to open (a taste of looting before the station).
	_sign(w, b, c + Vector3(33.4, 2.0, -11.5), -PI * 0.5, "EAST GATE\nLAST CHANCE GAS\n110 M  >>>", Color(0.06, 0.05, 0.04), 44, true)
	_sign(w, b, Vector3(c.x + 44.0, w.height(c.x + 44.0, c.z - 5.2) + 1.9, c.z - 5.2), -PI * 0.5, "GAS  FOOD  AMMO\nSTAY ON THE ROAD\n>>>", Color(0.32, 0.05, 0.03), 44, true)
	var rr := RandomNumberGenerator.new()
	rr.seed = 4117
	for sp: Vector3 in [Vector3(52.0, 0, 170.2), Vector3(69.0, 0, 159.6), Vector3(88.0, 0, 170.6)]:
		w.car_wreck(Vector3(sp.x, w.height(sp.x, sp.z), sp.z), rr.randf_range(-0.5, 0.5) + PI * 0.5, rr, 1)
	w.container("crate", Vector3(49.0, w.height(49.0, 171.6), 171.6), 0.4, "", 1)
	w.container("toolbox", Vector3(66.0, w.height(66.0, 158.8), 158.8), -0.3, "", 1)
	w.container("crate", Vector3(85.2, w.height(85.2, 171.8), 171.8), 1.1, "", 2)

# Life between the buildings, kept off the two cross paths and the gate roads.
static func _quarters(b: WorldBuilder, r: RandomNumberGenerator) -> void:
	var c := World.HAVEN
	# NE: a scavengers' market, stalls under tarps, junk laid out on trestles
	for st in [[Vector3(9.5, 0, -12.5), 0.15], [Vector3(14.5, 0, -8.0), -0.2], [Vector3(9.0, 0, -18.5), 0.05]]:
		var sp: Vector3 = c + st[0]
		var sy: float = st[1]
		var sb := Basis(Vector3.UP, sy)
		Wasteland.tarp(b, r, sp, sy, Vector2(3.4, 2.6), 2.3)
		b.box(Vector3(2.4, 0.08, 0.9), sp + sb * Vector3(0, 0.85, -0.3), "wood", Vector3(0, sy, 0), true, Color(0.5, 0.42, 0.33))
		for lx in [-1.0, 1.0]:
			b.box(Vector3(0.08, 0.82, 0.8), sp + sb * Vector3(float(lx) * 1.0, 0.41, -0.3), "wood", Vector3(0, sy, 0), false, Color(0.4, 0.33, 0.26))
		for k in 9:
			var gp := sp + sb * Vector3(r.randf_range(-1.05, 1.05), 0.89, -0.3 + r.randf_range(-0.35, 0.35))
			var gk := r.randf()
			if gk < 0.4:
				b.cyl(r.randf_range(0.04, 0.07), r.randf_range(0.1, 0.2), gp + Vector3(0, 0.07, 0), "rusty", false, Color.from_hsv(r.randf(), 0.35, 0.5), 7)
			elif gk < 0.7:
				b.box(Vector3(r.randf_range(0.15, 0.35), r.randf_range(0.08, 0.2), r.randf_range(0.12, 0.25)), gp + Vector3(0, 0.06, 0), "paint", Vector3(0, r.randf() * PI, 0), false, Color.from_hsv(r.randf(), r.randf_range(0.2, 0.5), r.randf_range(0.3, 0.6)))
			else:
				b.cyl(0.035, 0.26, gp + Vector3(0, 0.13, 0), "glass_tint", false, Color(0.3, 0.38, 0.24), 6)
		Wasteland.crate_stack(b, r, sp + sb * Vector3(1.6, 0, 0.6), sy + 0.4, false)
	# NW: where cars come to be stripped - a shell up on blocks, panels stacked, a hoist
	var hp := c + Vector3(-13.5, 0, -12.0)
	_hulk(b, r, hp, 0.35, Color(0.32, 0.36, 0.4))
	for lx in [-1.6, 1.6]:
		b.box(Vector3(0.12, 3.2, 0.12), hp + Basis(Vector3.UP, 0.35) * Vector3(float(lx), 1.55, 0.0), "rusty", Vector3(0, 0.35, float(lx) * -0.12), false, Color(0.34, 0.3, 0.27))
	b.box(Vector3(3.5, 0.12, 0.12), hp + Vector3(0, 3.1, 0), "rusty", Vector3(0, 0.35, 0), false, Color(0.34, 0.3, 0.27))
	Wasteland.cable(b, hp + Vector3(0, 3.05, 0), hp + Vector3(0, 1.4, 0), 0.0, 0.015, 2, Color(0.2, 0.2, 0.2))
	for k in 5:
		b.box(Vector3(1.4, 0.9, 0.04), hp + Vector3(-3.6 + k * 0.07, 0.48, 2.4), "corrugated", Vector3(0, 0.1, 0.25 - k * 0.05), false, Color.from_hsv(r.randf_range(0.0, 0.6), 0.35, r.randf_range(0.3, 0.55)))
	Wasteland.tyre_stack(b, r, hp + Vector3(3.4, 0, 1.8), 4, true)
	b.cyl(1.4, 0.02, hp + Vector3(0.3, 0.075, 0.2), "rubber", false, Color(0.03, 0.028, 0.025), 10)
	# SW: drying racks by the kitchen, a butchered carcass, firewood
	var kr := c + Vector3(-12.5, 0, 17.0)
	for k in 2:
		var rp := kr + Vector3(k * 3.2, 0, 0)
		for lx in [-1.2, 1.2]:
			b.box(Vector3(0.08, 1.9, 0.08), rp + Vector3(float(lx), 0.95, 0), "wood", Vector3(0, 0, float(lx) * 0.06), false, Color(0.38, 0.31, 0.24))
		b.box(Vector3(2.6, 0.06, 0.06), rp + Vector3(0, 1.85, 0), "wood", Vector3.ZERO, false, Color(0.38, 0.31, 0.24))
		for q in 4:
			b.box(Vector3(r.randf_range(0.35, 0.55), r.randf_range(0.5, 0.9), 0.03), rp + Vector3(-0.9 + q * 0.6, 1.4 - q % 2 * 0.1, 0), "carpet", Vector3(0, 0, r.randf_range(-0.08, 0.08)), false, [Color(0.36, 0.26, 0.18), Color(0.3, 0.24, 0.2), Color(0.42, 0.32, 0.24)][q % 3])
	b.box(Vector3(0.5, 0.8, 0.32), kr + Vector3(1.6, 1.3, 0.0), "rubber", Vector3(0, 0, 0.05), false, Color(0.3, 0.06, 0.04))
	# SE: the fuel store - drums behind a sandbag ring, pallets of salvage
	var fs := c + Vector3(13.0, 0, 13.5)
	for k in 5:
		var a := -0.6 + k * 0.55
		Wasteland.sandbags(b, r, fs + Vector3(cos(a) * 2.6, 0, sin(a) * 2.6), -a + PI * 0.5, 1.7, 3, true)
	Wasteland.drum_cluster(b, r, fs + Vector3(0.6, 0, 0.6), 5, true)
	Wasteland.pallet(b, r, fs + Vector3(-2.5, 0, -2.2), 0.4)
	Wasteland.pallet(b, r, fs + Vector3(-2.4, 0.15, -2.1), 0.9)
	b.box(Vector3(1.1, 0.04, 0.8), fs + Vector3(-0.8, 0.09, -1.4), "puddle", Vector3(0, 0.6, 0), false)

# A car shell stripped for parts and left up on cinder blocks. Cosmetic, no loot.
static func _hulk(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, yaw: float, col: Color) -> void:
	var bas := Basis(Vector3.UP, yaw)
	var y0 := 0.42
	for e in [[-0.8, -1.3], [0.8, -1.3], [-0.8, 1.3], [0.8, 1.3]]:
		b.box(Vector3(0.4, 0.3, 0.2), p + bas * Vector3(float(e[0]), 0.15, float(e[1])), "concrete", Vector3(0, yaw, 0), false, Color(0.52, 0.5, 0.47))
	b.box(Vector3(1.8, 0.5, 4.2), p + bas * Vector3(0, y0 + 0.25, 0), "rusty", Vector3(0, yaw, 0), true, col)
	b.box(Vector3(1.6, 0.08, 1.7), p + bas * Vector3(0, y0 + 1.05, 0.15), "rusty", Vector3(0, yaw, 0.04), false, col.lightened(0.05))
	for s in [-1.0, 1.0]:
		for z in [-0.75, 0.2, 1.0]:
			b.box(Vector3(0.07, 0.55, 0.08), p + bas * Vector3(float(s) * 0.78, y0 + 0.78, float(z)), "rusty", Vector3(0, yaw, 0), false, col.darkened(0.1))
	# the engine bay gutted, a dark hole where the hood was
	b.box(Vector3(1.4, 0.06, 1.0), p + bas * Vector3(0, y0 + 0.51, -1.55), "rubber", Vector3(0, yaw, 0), false, Color(0.03, 0.03, 0.03))
	for k in 3:
		b.cyl(0.13, 0.05, p + bas * Vector3(r.randf_range(-0.4, 0.4), y0 + 0.55, r.randf_range(-1.9, -1.2)), "rusty", false, Color(0.3, 0.26, 0.22), 7)

# A plywood board with painted text facing `yaw`, lit like any other surface.
static func _sign(w: World, b: WorldBuilder, p: Vector3, yaw: float, text: String, ink: Color, size := 48, posts := false) -> void:
	var bas := Basis(Vector3.UP, yaw)
	var lines := text.count("\n") + 1
	var bh := 0.28 + lines * 0.27
	b.box(Vector3(2.0, bh, 0.05), p, "wood", Vector3(0, yaw, 0.02), false, Color(0.62, 0.54, 0.42))
	if posts:
		for s in [-0.8, 0.8]:
			b.box(Vector3(0.09, p.y + bh * 0.4, 0.09), Vector3(p.x, (p.y + bh * 0.4) * 0.5, p.z) + bas * Vector3(float(s), 0, -0.06), "wood", Vector3(0, yaw, 0), false, Color(0.4, 0.33, 0.26))
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.outline_size = 0
	l.modulate = ink
	l.shaded = true
	l.double_sided = false
	l.visibility_range_end = 60.0
	w.add_child(l)
	l.position = p + bas * Vector3(0, 0, 0.035)
	l.rotation.y = yaw

# A 20 ft shipping container: corrugated skin, end doors with lock bars, a dented,
# rusting roof. Solid.
static func _container_box(b: WorldBuilder, r: RandomNumberGenerator, p: Vector3, yaw: float, col: Color, collide: bool) -> void:
	var bas := Basis(Vector3.UP, yaw)
	var L := 6.06
	var H := 2.59
	var W := 2.44
	b.box(Vector3(L, H, W), p + Vector3(0, H * 0.5, 0), "corrugated", Vector3(0, yaw, 0), collide, col.darkened(r.randf_range(0.0, 0.15)))
	for s in [-1.0, 1.0]:
		# corner posts and the door end
		for e in [-1.0, 1.0]:
			b.box(Vector3(0.16, H + 0.02, 0.16), p + bas * Vector3(float(e) * (L * 0.5 - 0.06), H * 0.5, float(s) * (W * 0.5 - 0.06)), "rusty", Vector3(0, yaw, 0), false, col.darkened(0.35))
		b.box(Vector3(L + 0.02, 0.14, 0.1), p + bas * Vector3(0, H - 0.06, float(s) * (W * 0.5 + 0.02)), "rusty", Vector3(0, yaw, 0), false, col.darkened(0.3))
		b.box(Vector3(L + 0.02, 0.16, 0.1), p + bas * Vector3(0, 0.08, float(s) * (W * 0.5 + 0.02)), "rusty", Vector3(0, yaw, 0), false, col.darkened(0.4))
	for k in 4:
		b.box(Vector3(0.05, H - 0.3, 0.05), p + bas * Vector3(L * 0.5 + 0.04, H * 0.5, -0.9 + k * 0.6), "metal", Vector3(0, yaw, 0), false, Color(0.32, 0.3, 0.28))

static func _gate(w: World, b: WorldBuilder, pos: Vector3, yaw: float) -> void:
	var basis := Basis.from_euler(Vector3(0, yaw, 0))
	for side in [-1.0, 1.0]:
		var tp := pos + basis * Vector3(side * 7.5, 0, -2.0)
		for lx in [-1.4, 1.4]:
			for lz in [-1.4, 1.4]:
				b.box(Vector3(0.3, 5.2, 0.3), tp + basis * Vector3(lx, 2.6, lz), "wood", Vector3(0, yaw, 0), true, Color(0.6, 0.5, 0.4))
		b.box(Vector3(3.4, 0.3, 3.4), tp + Vector3(0, 5.2, 0), "wood", Vector3(0, yaw, 0), true, Color(0.65, 0.55, 0.45))
		for k in 4:
			var off: Vector3 = [Vector3(1.6, 0, 0), Vector3(-1.6, 0, 0), Vector3(0, 0, 1.6), Vector3(0, 0, -1.6)][k]
			var sz := Vector3(0.12, 1.0, 3.4) if k < 2 else Vector3(3.4, 1.0, 0.12)
			b.box(sz, tp + basis * off + Vector3(0, 5.85, 0), "corrugated", Vector3(0, yaw, 0), true, Color(0.6, 0.55, 0.5))
		b.box(Vector3(3.8, 0.2, 3.8), tp + Vector3(0, 7.2, 0), "corrugated", Vector3(0, yaw, 0.08), false, Color(0.55, 0.45, 0.4))
		var l := b.light(tp + Vector3(0, 6.8, 0), Color(1.0, 0.8, 0.5), 16.0, 1.4)
		l.set_meta("tower", true)
		# sandbag nests outside the gate
		for i in 4:
			b.box(Vector3(0.7, 0.35, 0.4), pos + basis * Vector3(side * (6.0 + i * 0.7), 0.18, -4.5), "sandbag", Vector3(0, yaw, 0), true, Color(0.85, 0.8, 0.65))
			b.box(Vector3(0.7, 0.35, 0.4), pos + basis * Vector3(side * (6.0 + i * 0.7), 0.52, -4.5), "sandbag", Vector3(0, yaw + 0.05, 0), true, Color(0.85, 0.8, 0.65))
	# gate header sign
	b.box(Vector3(11.0, 1.0, 0.3), pos + basis * Vector3(0, 6.2, 0), "wood", Vector3(0, yaw, 0), false, Color(0.55, 0.42, 0.3))
	var lbl := Label3D.new()
	lbl.text = "HAVEN"
	lbl.font_size = 140
	lbl.outline_size = 14
	lbl.modulate = Color(0.95, 0.78, 0.32)
	lbl.shaded = true
	w.add_child(lbl)
	lbl.position = pos + basis * Vector3(0, 6.2, -0.2)
	lbl.rotation.y = yaw + PI
	var lbl2 := lbl.duplicate() as Label3D
	w.add_child(lbl2)
	lbl2.position = pos + basis * Vector3(0, 6.2, 0.2)
	lbl2.rotation.y = yaw

static func _shack(b: WorldBuilder, pos: Vector3, size: Vector2, tint: Color, open_yaw: float) -> void:
	# three walls + roof, open toward open_yaw
	var hx := size.x * 0.5
	var hz := size.y * 0.5
	var h := 3.4
	var openside := Vector3(sin(open_yaw), 0, cos(open_yaw))
	var walls := [
		[Vector3(-hx, 0, -hz), Vector3(hx, 0, -hz), Vector3(0, 0, -1)],
		[Vector3(-hx, 0, hz), Vector3(hx, 0, hz), Vector3(0, 0, 1)],
		[Vector3(-hx, 0, -hz), Vector3(-hx, 0, hz), Vector3(-1, 0, 0)],
		[Vector3(hx, 0, -hz), Vector3(hx, 0, hz), Vector3(1, 0, 0)],
	]
	for wl in walls:
		if (wl[2] as Vector3).dot(openside) > 0.7:
			continue
		b.wall(pos + wl[0], pos + wl[1], h, 0.3, "corrugated", tint)
	b.box(Vector3(size.x + 1.0, 0.25, size.y + 1.0), pos + Vector3(0, h + 0.15, 0), "corrugated", Vector3(0.04, 0, 0.03), true, tint.darkened(0.15))
	b.light(pos + Vector3(0, h - 0.4, 0), Color(1.0, 0.75, 0.45), 8.0, 1.0)
