class_name CityBlocks
extends RefCounted
# Downtown above ground: the street grid (asphalt, lane paint, crosswalks, raised
# sidewalks with curbs), every explorable building, the links between them
# (skybridges, roof planks), the one-of-a-kind landmarks (St. Agnes church, the Ash
# River cannery, KRIOT radio mast, Precinct 9, Mercy General, Hotel Lucerne), the
# broken elevated freeway, the riverfront, and the junk of a city that ran out of
# time: wrecks, pileups, lamps, hydrants, bus stops, trash, barricades and bodies.

static var rng := RandomNumberGenerator.new()

# avenue x positions (run along z) and cross-street z positions (run along x)
const AVES := [-150.0, -100.0, -50.0, 50.0, 100.0, 150.0]
const XSTREETS := [25.0, -20.0, -140.0, -190.0]
const STREET_HW := 7.0
const COLS := [[-143.0, -107.0], [-93.0, -57.0], [-43.0, -7.0], [7.0, 43.0], [57.0, 93.0], [107.0, 143.0]]
const ROWS := [[32.0, 58.0], [-13.0, 18.0], [-73.0, -27.0], [-133.0, -87.0], [-183.0, -147.0], [-233.0, -197.0]]
const FREEWAY_Z := -190.0
const FREEWAY_Y := 9.0

static func build(w: World, b: WorldBuilder) -> void:
	rng.seed = 5150
	_streets(w, b)
	_sidewalks(w, b)
	_buildings(w, b)
	_church(w, b, Vector3(125, 0, -52))
	_cannery(w, b, Vector3(125, 0, 45))
	_freeway(w, b)
	_riverfront(w, b)
	_street_props(w, b)
	_wrecks(w, b)
	_rubble_lots(w, b)
	_street_residents(w)
	_dress(w, b)

# ============================================================ decay
# Years of nobody sweeping: litter and rubble in the gutters, sand against the kerbs,
# bones where people fell, half-finished roadblocks, dead power lines sagging overhead.
# Cosmetic and on its own RNG, so nothing gameplay-relevant moves.
static func _dress(w: World, b: WorldBuilder) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 90210
	for rv in _blocks():
		var rr: Rect2 = rv
		var edges := [
			[Vector3(rr.position.x, 0, rr.position.y), Vector3(1, 0, 0), rr.size.x, Vector3(0, 0, -1)],
			[Vector3(rr.position.x, 0, rr.end.y), Vector3(1, 0, 0), rr.size.x, Vector3(0, 0, 1)],
			[Vector3(rr.position.x, 0, rr.position.y), Vector3(0, 0, 1), rr.size.y, Vector3(-1, 0, 0)],
			[Vector3(rr.end.x, 0, rr.position.y), Vector3(0, 0, 1), rr.size.y, Vector3(1, 0, 0)],
		]
		for e in edges:
			var o: Vector3 = e[0]
			var d: Vector3 = e[1]
			var ln: float = e[2]
			var out: Vector3 = e[3]
			var yawx := atan2(-d.z, d.x)
			var t := r.randf_range(1.0, 5.0)
			while t < ln - 1.0:
				var k := r.randf()
				var gutter := o + d * t + out * r.randf_range(0.35, 0.9) + Vector3(0, 0.065, 0)
				if k < 0.36:
					Wasteland.trash_drift(b, r, gutter, yawx, r.randf_range(2.5, 6.0), 1.0, r.randi_range(6, 12))
				elif k < 0.5:
					# sand and grit banked against the kerb
					b.box(Vector3(r.randf_range(2.0, 5.5), 0.1, r.randf_range(0.7, 1.5)), o + d * t + out * 0.5 + Vector3(0, 0.05, 0), "dust", Vector3(r.randf_range(-0.03, 0.03), yawx, 0), false, Color(0.56, 0.5, 0.4).darkened(r.randf_range(0.0, 0.2)))
				elif k < 0.6:
					Wasteland.rubble_heap(b, r, o + d * t + out * r.randf_range(0.2, 1.2) + Vector3(0, 0.06, 0), r.randf_range(0.5, 0.9))
				elif k < 0.67:
					Wasteland.skeleton(b, r, o + d * t - out * r.randf_range(0.5, 2.2) + Vector3(0, 0.125, 0), r.randf() * TAU)
				elif k < 0.72:
					Wasteland.tyre_flat(b, r, gutter + out * 0.4)
				elif k < 0.76:
					Wasteland.scrap_pile(b, r, o + d * t - out * 0.9 + Vector3(0, 0.12, 0), r.randf_range(0.5, 0.8))
				t += r.randf_range(4.0, 10.0)
			# the pavement itself: damp stains, cracks, slabs heaved out of true
			var st := r.randf_range(1.0, 5.0)
			while st < ln - 1.0:
				var sp := o + d * st - out * r.randf_range(0.5, 2.8) + Vector3(0, 0.123, 0)
				var kk := r.randf()
				if kk < 0.4:
					var sr := r.randf_range(0.5, 1.4)
					b.cyl(sr, 0.004, sp, "dust", false, Color(0.26, 0.24, 0.21), 7, Vector3(0, r.randf() * TAU, 0))
					b.cyl(sr * 0.7, 0.004, sp + Vector3(r.randf_range(-0.5, 0.5) * sr, 0.002, r.randf_range(-0.5, 0.5) * sr), "dust", false, Color(0.2, 0.185, 0.16), 6, Vector3(0, r.randf() * TAU, 0))
				elif kk < 0.76:
					var cyaw := r.randf() * PI
					var cl := r.randf_range(1.0, 3.2)
					b.box(Vector3(0.035, 0.004, cl), sp, "rubber", Vector3(0, cyaw, 0), false, Color(0.05, 0.05, 0.05))
					b.box(Vector3(0.03, 0.004, cl * 0.5), sp + Basis(Vector3.UP, cyaw) * Vector3(0, 0, cl * 0.5) + Basis(Vector3.UP, cyaw + 0.8) * Vector3(0, 0, cl * 0.25), "rubber", Vector3(0, cyaw + 0.8, 0), false, Color(0.05, 0.05, 0.05))
				else:
					b.box(Vector3(r.randf_range(0.9, 1.6), 0.07, r.randf_range(0.9, 1.6)), sp + Vector3(0, 0.015, 0), "concrete", Vector3(r.randf_range(-0.08, 0.08), yawx + r.randf_range(-0.1, 0.1), r.randf_range(-0.08, 0.08)), false, Color(0.6, 0.59, 0.56))
				st += r.randf_range(2.5, 7.0)
			# weeds: thick in the gutter, thinner in the pavement joints
			var wt := r.randf_range(0.5, 2.0)
			while wt < ln - 0.5:
				for q in r.randi_range(1, 3):
					Wasteland.tuft(o + d * (wt + r.randf_range(-0.4, 0.4)) + out * r.randf_range(0.05, 0.35) + Vector3(0, 0.05, 0), r, r.randf_range(0.5, 1.0), 1 if r.randf() < 0.12 else 0)
				if r.randf() < 0.45:
					Wasteland.tuft(o + d * (wt + r.randf_range(-1.0, 1.0)) - out * r.randf_range(0.2, 3.0) + Vector3(0, 0.11, 0), r, r.randf_range(0.4, 0.8))
				wt += r.randf_range(1.5, 5.0)
	# ---- dead power lines: leaning poles along two cross streets and two avenues
	var pole_c := Color(0.36, 0.3, 0.25)
	for run in [[true, 25.0], [true, -140.0], [false, -100.0], [false, 100.0]]:
		var along_x: bool = run[0]
		var fixed: float = float(run[1]) + STREET_HW + 0.7
		var prev := Vector3.INF
		var s := -152.0 if along_x else -228.0
		var e2 := 152.0 if along_x else 22.0
		while s < e2:
			var skip := _near_ave(s, 9.5) if along_x else _near_xstreet(s, 9.5)
			var p := Vector3(s, 0.12, fixed) if along_x else Vector3(fixed, 0.12, s)
			if along_x and absf(s) < 46.0 and fixed > -112.0 and fixed < -28.0:
				skip = true
			if skip or r.randf() < 0.12:
				prev = Vector3.INF
				s += 22.0
				continue
			var lean := Vector3(r.randf_range(-0.09, 0.09), r.randf() * 0.3, r.randf_range(-0.09, 0.09))
			if r.randf() < 0.15:
				lean.x = r.randf_range(0.18, 0.3) * (1.0 if r.randf() < 0.5 else -1.0)
			var pb := Basis.from_euler(lean)
			b.cyl(0.13, 9.0, p + pb * Vector3(0, 4.5, 0), "wood", false, pole_c, 6, lean, 0.09)
			b.add_box_col(Vector3(0.28, 9.0, 0.28), Transform3D(pb, p + pb * Vector3(0, 4.5, 0)))
			var arm_rot := (pb * Basis(Vector3.UP, 0.0 if along_x else PI * 0.5)).get_euler()
			b.box(Vector3(0.1, 0.1, 2.0), p + pb * Vector3(0, 8.3, 0), "wood", arm_rot, false, pole_c)
			b.box(Vector3(0.1, 0.1, 1.4), p + pb * Vector3(0, 7.6, 0), "wood", arm_rot, false, pole_c)
			b.cyl(0.2, 0.5, p + pb * Vector3(0.25, 7.0, 0), "rusty", false, Color(0.4, 0.4, 0.4), 7, lean)
			var top := p + pb * Vector3(0, 8.35, 0)
			var side := Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0)
			if prev != Vector3.INF:
				for off in [-0.9, 0.9]:
					if r.randf() < 0.8:
						Wasteland.cable(b, prev + side * float(off), top + side * float(off), r.randf_range(0.03, 0.08), 0.02, 6)
					else:
						# a snapped line hanging off the last pole
						Wasteland.cable(b, prev + side * float(off), prev + side * float(off) + (top - prev) * 0.25 - Vector3(0, 6.5, 0), 0.02, 0.02, 4)
			# a service drop sagging toward the block
			if r.randf() < 0.6:
				Wasteland.cable(b, top - Vector3(0, 0.8, 0), top + side * r.randf_range(5.0, 8.0) - Vector3(0, r.randf_range(2.0, 4.5), 0), 0.12, 0.015, 5)
			prev = top
			s += 22.0
	# ---- roadblocks somebody started and nobody finished: half the street stays open
	for rb in [[Vector3(-75, 0, 25), true], [Vector3(75, 0, -20), true], [Vector3(-125, 0, -140), true], [Vector3(25, 0, -190), true],
			[Vector3(100, 0, -165), false], [Vector3(-50, 0, -110), false], [Vector3(150, 0, 0), false], [Vector3(-150, 0, -60), false]]:
		var c: Vector3 = rb[0]
		var ew: bool = rb[1]
		var by := 0.0 if ew else PI * 0.5
		var bas := Basis(Vector3.UP, by)
		var half := 1.0 if r.randf() < 0.5 else -1.0
		Wasteland.jersey(b, r, c + bas * Vector3(0, 0.06, half * 5.2), by + r.randf_range(-0.08, 0.08))
		Wasteland.jersey(b, r, c + bas * Vector3(r.randf_range(-0.4, 0.4), 0.06, half * 2.0), by + r.randf_range(-0.15, 0.15))
		Wasteland.jersey(b, r, c + bas * Vector3(2.2, 0.06, half * -1.6), by + 0.7, false, true)
		Wasteland.sandbags(b, r, c + bas * Vector3(-1.4, 0.06, half * 3.6), by + PI * 0.5, 3.6, 3)
		Wasteland.tyre_stack(b, r, c + bas * Vector3(0.9, 0.06, half * 6.4), r.randi_range(2, 4), true)
		Wasteland.drum_cluster(b, r, c + bas * Vector3(-2.6, 0.06, half * 5.6), 2, true)
		Wasteland.trash_drift(b, r, c + bas * Vector3(-0.8, 0.07, half * 3.0), by + PI * 0.5, 6.0, 1.4, 12)
		Wasteland.skeleton(b, r, c + bas * Vector3(-2.4, 0.07, half * 2.2), r.randf() * TAU)
		b.box(Vector3(0.06, 1.2, 1.6), c + bas * Vector3(0.3, 1.15, half * 3.6), "wood", Vector3(0, by, 0.06), false, Color(0.6, 0.52, 0.4))
		Wasteland.paint_mark(b, r, c + bas * Vector3(0.34, 1.15, half * 3.6), bas * Vector3(1, 0, 0), r.randi() % 4, 0.9)
	# whoever holds the barricades keeps a fire going in a drum: the only light down
	# here after dark
	for k in [0, 2, 4, 6]:
		var rc: Vector3 = [Vector3(-75, 0, 25), Vector3(-125, 0, -140), Vector3(100, 0, -165), Vector3(150, 0, 0)][k / 2]
		var ew2: bool = k < 4
		var bas2 := Basis(Vector3.UP, 0.0 if ew2 else PI * 0.5)
		w.burning_barrel(rc + bas2 * Vector3(-3.6, 0.06, 7.6))

static func _blocks() -> Array:
	var out: Array = []
	for ci in COLS.size():
		for ri in ROWS.size():
			if (ci == 2 or ci == 3) and (ri == 2 or ri == 3):
				continue   # the plaza core
			out.append(Rect2(COLS[ci][0], ROWS[ri][0], COLS[ci][1] - COLS[ci][0], ROWS[ri][1] - ROWS[ri][0]))
	out.append(Rect2(-43, -133, 86, 20))   # strip between the plaza and the south street
	return out

# ============================================================ streets
static func _streets(w: World, b: WorldBuilder) -> void:
	var at := Color(0.6, 0.6, 0.6)
	# base asphalt over the whole grid (never over the plaza / mall holes)
	b.box(Vector3(320, 0.08, 120), Vector3(0, 0.02, -170), "asphalt", Vector3.ZERO, false, at)
	b.box(Vector3(320, 0.08, 90), Vector3(0, 0.02, 15), "asphalt", Vector3.ZERO, false, at)
	b.box(Vector3(120, 0.08, 80), Vector3(-100, 0.02, -70), "asphalt", Vector3.ZERO, false, at)
	b.box(Vector3(120, 0.08, 80), Vector3(100, 0.02, -70), "asphalt", Vector3.ZERO, false, at)
	var paint := Color(0.78, 0.7, 0.44)
	var white := Color(0.8, 0.79, 0.75)
	# dashed centre lines
	for ax in AVES:
		var z := -235.0
		while z < 30.0:
			if not _near_xstreet(z, 9.0):
				b.box(Vector3(0.18, 0.02, 3.0), Vector3(ax, 0.07, z), "paint", Vector3.ZERO, false, paint)
			z += 7.0
	for zs in XSTREETS:
		var x := -158.0
		while x < 158.0:
			if not _near_ave(x, 9.0):
				b.box(Vector3(3.0, 0.02, 0.18), Vector3(x, 0.07, zs), "paint", Vector3.ZERO, false, paint)
			x += 7.0
	# x = 0 north avenue + south avenue; z = -80 side streets
	for z in range(-14, 26, 7):
		b.box(Vector3(0.18, 0.02, 3.0), Vector3(0, 0.07, z), "paint", Vector3.ZERO, false, paint)
	for z in range(-232, -146, 7):
		if not _near_xstreet(z, 9.0):
			b.box(Vector3(0.18, 0.02, 3.0), Vector3(0, 0.07, z), "paint", Vector3.ZERO, false, paint)
	for x in range(-150, 151, 7):
		if absf(x) > 52.0 and not _near_ave(x, 9.0):
			b.box(Vector3(3.0, 0.02, 0.18), Vector3(x, 0.07, -80), "paint", Vector3.ZERO, false, paint)
	# crosswalks at every intersection
	var avs := AVES.duplicate()
	avs.append(0.0)
	var xss := XSTREETS.duplicate()
	xss.append(-80.0)
	for ax in avs:
		for zs in xss:
			if ax == 0.0 and zs > -100.0 and zs < -30.0:
				continue
			if absf(ax) < 1.0 and zs == -80.0:
				continue
			for k in 6:
				var o := -4.4 + k * 1.75
				b.box(Vector3(0.9, 0.02, 3.0), Vector3(ax + o, 0.07, zs + STREET_HW + 2.0), "paint", Vector3.ZERO, false, white)
				b.box(Vector3(0.9, 0.02, 3.0), Vector3(ax + o, 0.07, zs - STREET_HW - 2.0), "paint", Vector3.ZERO, false, white)
				b.box(Vector3(3.0, 0.02, 0.9), Vector3(ax + STREET_HW + 2.0, 0.07, zs + o), "paint", Vector3.ZERO, false, white)
				b.box(Vector3(3.0, 0.02, 0.9), Vector3(ax - STREET_HW - 2.0, 0.07, zs + o), "paint", Vector3.ZERO, false, white)
	# potholes, cracks, manholes
	for i in 70:
		var p := _street_point()
		var r := rng.randf()
		if r < 0.45:
			b.box(Vector3(rng.randf_range(0.6, 1.8), 0.02, rng.randf_range(0.5, 1.4)), p + Vector3(0, 0.065, 0), "asphalt", Vector3(0, rng.randf() * PI, 0), false, Color(0.25, 0.25, 0.26))
		elif r < 0.8:
			b.box(Vector3(rng.randf_range(2.0, 5.0), 0.015, 0.06), p + Vector3(0, 0.066, 0), "paint", Vector3(0, rng.randf() * PI, 0), false, Color(0.12, 0.12, 0.12))
		else:
			b.cyl(0.45, 0.03, p + Vector3(0, 0.07, 0), "rusty", false, Color(0.25, 0.22, 0.2), 12)
			if rng.randf() < 0.35:
				_steam(w, p)

static func _near_xstreet(z: float, r: float) -> bool:
	for zs in XSTREETS:
		if absf(z - zs) < r:
			return true
	return absf(z + 80.0) < r

static func _near_ave(x: float, r: float) -> bool:
	for ax in AVES:
		if absf(x - ax) < r:
			return true
	return absf(x) < r

static func _street_point() -> Vector3:
	if rng.randf() < 0.5:
		var ax: float = AVES[rng.randi() % AVES.size()]
		return Vector3(ax + rng.randf_range(-5.5, 5.5), 0, rng.randf_range(-235, 30))
	var zs: float = XSTREETS[rng.randi() % XSTREETS.size()]
	return Vector3(rng.randf_range(-155, 155), 0, zs + rng.randf_range(-5.5, 5.5))

static func _steam(w: World, p: Vector3) -> void:
	if Combat.low_fx():
		return
	var ps := GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.3
	pm.direction = Vector3.UP
	pm.spread = 12.0
	pm.gravity = Vector3(0.3, 0.8, 0)
	pm.initial_velocity_min = 0.8
	pm.initial_velocity_max = 1.6
	pm.scale_min = 0.8
	pm.scale_max = 1.8
	pm.color = Color(0.75, 0.78, 0.7, 0.25)
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0.35))
	ramp.set_color(1, Color(1, 1, 1, 0))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	ps.process_material = pm
	ps.draw_pass_1 = Proc.particle_quad(Proc.particle_soft(Color(1, 1, 1, 1)), false)
	ps.amount = 10
	ps.lifetime = 3.0
	ps.visibility_range_end = 70.0
	w.add_child(ps)
	ps.position = p + Vector3(0, 0.1, 0)

# ============================================================ sidewalks
static func _sidewalks(w: World, b: WorldBuilder) -> void:
	var st := Color(0.66, 0.65, 0.62)
	var curb := Color(0.75, 0.74, 0.7)
	for r in _blocks():
		var rr: Rect2 = r
		var c := rr.get_center()
		b.box(Vector3(rr.size.x, 0.12, rr.size.y), Vector3(c.x, 0.06, c.y), "concrete", Vector3.ZERO, true, st)
		b.box(Vector3(rr.size.x + 0.1, 0.16, 0.28), Vector3(c.x, 0.07, rr.position.y), "concrete", Vector3.ZERO, false, curb)
		b.box(Vector3(rr.size.x + 0.1, 0.16, 0.28), Vector3(c.x, 0.07, rr.end.y), "concrete", Vector3.ZERO, false, curb)
		b.box(Vector3(0.28, 0.16, rr.size.y + 0.1), Vector3(rr.position.x, 0.07, c.y), "concrete", Vector3.ZERO, false, curb)
		b.box(Vector3(0.28, 0.16, rr.size.y + 0.1), Vector3(rr.end.x, 0.07, c.y), "concrete", Vector3.ZERO, false, curb)
		# slab joints
		var x := rr.position.x + 2.5
		while x < rr.end.x:
			b.box(Vector3(0.03, 0.01, 2.8), Vector3(x, 0.125, rr.position.y + 1.5), "paint", Vector3.ZERO, false, Color(0.4, 0.4, 0.38))
			b.box(Vector3(0.03, 0.01, 2.8), Vector3(x, 0.125, rr.end.y - 1.5), "paint", Vector3.ZERO, false, Color(0.4, 0.4, 0.38))
			x += 2.5

# ============================================================ buildings
static func _spec(pos: Vector3, wd: float, dp: float, floors: int, style: String, extra := {}) -> Dictionary:
	var facades := ["brick", "brick", "plaster", "concrete"]
	var tints := [Color(0.78, 0.6, 0.5), Color(0.7, 0.66, 0.6), Color(0.62, 0.6, 0.58), Color(0.8, 0.74, 0.62), Color(0.55, 0.5, 0.48)]
	var s := {"pos": pos, "w": wd, "d": dp, "floors": floors, "style": style,
		"facade": facades[rng.randi() % facades.size()], "facade_tint": tints[rng.randi() % tints.size()],
		"seed": int(pos.x * 37.0 - pos.z * 11.0) + floors}
	s.merge(extra, true)
	return s

static func _buildings(w: World, b: WorldBuilder) -> void:
	# ---- row 1: the riverfront
	var r1 := 43.0
	var riverside := _spec(Vector3(-125, 0, r1), 30, 16, 4, "apartment", {"yaw": PI, "name": "RIVERSIDE APTS", "sign_col": "orange", "fire_escape": "+z", "fe_a": 10.0, "roof_props": ["tank", "camp"]})
	Buildings.make(w, b, riverside)
	var precinct := _spec(Vector3(-75, 0, r1), 30, 17, 3, "police", {"yaw": PI, "name": "PRECINCT 9", "sign_col": "blue", "facade": "concrete", "facade_tint": Color(0.6, 0.62, 0.64), "roof_props": ["antenna", "ac"]})
	Buildings.make(w, b, precinct)
	_precinct_yard(w, b, Vector3(-75, 0, r1 - 8.5 - 4.0))
	Buildings.make(w, b, _spec(Vector3(-25, 0, r1), 30, 16, 2, "shop", {"yaw": PI, "name": "LUCKY MART", "sign_col": "green"}))
	var radio := _spec(Vector3(20, 0, r1), 22, 15, 2, "office", {"yaw": PI, "name": "KRIOT 101.5", "sign_col": "red", "roof_props": ["dish", "antenna"]})
	Buildings.make(w, b, radio)
	_radio_mast(w, b, Vector3(37.5, 0, r1))
	Buildings.make(w, b, _spec(Vector3(75, 0, r1), 30, 16, 3, "shop", {"yaw": PI, "name": "PAWN & GUN", "sign_col": "red", "fire_escape": "-z", "fe_a": 6.0}))
	# ---- row 2
	var r2 := 2.5
	Buildings.make(w, b, _spec(Vector3(-125, 0, r2), 30, 22, 5, "apartment", {"fire_escape": "+z", "fe_a": 1.0, "roof_props": ["tank", "ac"]}))
	Buildings.make(w, b, _spec(Vector3(-75, 0, r2), 30, 20, 4, "office", {"name": "DELMONT INSURANCE", "sign_col": "cyan", "shell": 24.0, "facade": "concrete"}))
	var lucerne := _spec(Vector3(-25, 0, r2), 30, 24, 5, "hotel", {"name": "HOTEL LUCERNE", "sign_col": "pink", "sign_size": 140, "shell": 46.0, "lean": true, "facade": "plaster", "facade_tint": Color(0.82, 0.74, 0.62),
		"portals": [{"side": "+x", "a": 3.4, "floor": 3}]})
	Buildings.make(w, b, lucerne)
	var halcyon := _spec(Vector3(25, 0, r2), 30, 24, 5, "office", {"name": "HALCYON", "sign_col": "cyan", "shell": 32.0, "facade": "concrete", "facade_tint": Color(0.66, 0.68, 0.7),
		"portals": [{"side": "-x", "a": 3.4, "floor": 3}]})
	Buildings.make(w, b, halcyon)
	Buildings.skybridge(w, b, Buildings.portal_point(w, lucerne, "+x", 3.4, 3), Buildings.portal_point(w, halcyon, "-x", 3.4, 3))
	Buildings.make(w, b, _spec(Vector3(75, 0, r2), 30, 20, 4, "apartment", {"fire_escape": "+z", "fe_a": -1.0}))
	var mercy := _spec(Vector3(125, 0, r2), 32, 25, 4, "hospital", {"name": "MERCY GENERAL", "sign_col": "red", "facade": "concrete", "facade_tint": Color(0.82, 0.82, 0.8), "roof_props": ["ac", "antenna"]})
	Buildings.make(w, b, mercy)
	_hospital_yard(w, b, Vector3(125, 0, r2 + 12.5 + 2.5))
	# ---- row 3: an office + apartment pair joined by a skybridge and roof planks
	var a3 := _spec(Vector3(-125, 0, -61), 30, 17, 4, "office", {"portals": [{"side": "+z", "a": 6.0, "floor": 2}], "roof_gaps": [{"side": "+z", "a": -4.0, "w": 1.4}]})
	var b3 := _spec(Vector3(-125, 0, -38), 30, 17, 4, "apartment", {"portals": [{"side": "-z", "a": 6.0, "floor": 2}], "roof_gaps": [{"side": "-z", "a": -4.0, "w": 1.4}], "fire_escape": "+z", "fe_a": 2.0})
	Buildings.make(w, b, a3)
	Buildings.make(w, b, b3)
	Buildings.skybridge(w, b, Buildings.portal_point(w, a3, "+z", 6.0, 2), Buildings.portal_point(w, b3, "-z", 6.0, 2))
	Buildings.planks(b, Buildings.portal_point(w, a3, "+z", -4.0, 4) + Vector3(0, 0, 0.2), Buildings.portal_point(w, b3, "-z", -4.0, 4) - Vector3(0, 0, 0.2))
	# ---- row 4
	Buildings.make(w, b, _spec(Vector3(-125, 0, -110), 30, 30, 5, "office", {"name": "ASHFORD TOWER", "sign_col": "yellow", "shell": 56.0, "facade": "concrete"}))
	var a4 := _spec(Vector3(-75, 0, -121), 30, 17, 3, "apartment", {"roof_gaps": [{"side": "+z", "a": 3.0, "w": 1.4}]})
	var b4 := _spec(Vector3(-75, 0, -98), 30, 17, 3, "apartment", {"roof_gaps": [{"side": "-z", "a": 3.0, "w": 1.4}], "fire_escape": "+z", "fe_a": -2.0})
	Buildings.make(w, b, a4)
	Buildings.make(w, b, b4)
	Buildings.planks(b, Buildings.portal_point(w, a4, "+z", 3.0, 3) + Vector3(0, 0, 0.2), Buildings.portal_point(w, b4, "-z", 3.0, 3) - Vector3(0, 0, 0.2))
	Buildings.make(w, b, _spec(Vector3(75, 0, -110), 30, 24, 4, "apartment", {"fire_escape": "+z", "fe_a": 0.0, "roof_props": ["camp", "dish"]}))
	Buildings.make(w, b, _spec(Vector3(125, 0, -110), 30, 26, 4, "office", {"name": "PAWN", "sign_col": "purple", "shell": 20.0}))
	# ---- the Galleria twin offices on the plaza's south edge, two skybridges (one broken)
	var gw := _spec(Vector3(-23, 0, -123), 36, 15, 4, "office", {"name": "GALLERIA OFFICES", "sign_col": "cyan", "shell": 60.0, "facade": "concrete", "facade_tint": Color(0.68, 0.7, 0.72), "yaw": PI,
		"portals": [{"side": "-x", "a": 3.0, "floor": 2}, {"side": "-x", "a": 3.0, "floor": 3}]})
	var ge := _spec(Vector3(23, 0, -123), 36, 15, 4, "office", {"shell": 70.0, "facade": "concrete", "facade_tint": Color(0.68, 0.7, 0.72), "yaw": PI,
		"portals": [{"side": "+x", "a": 3.0, "floor": 2}, {"side": "+x", "a": 3.0, "floor": 3}]})
	var ginfo: Dictionary = Buildings.make(w, b, gw)
	Buildings.make(w, b, ge)
	Buildings.skybridge(w, b, Buildings.portal_point(w, gw, "-x", 3.0, 2), Buildings.portal_point(w, ge, "+x", 3.0, 2))
	Buildings.skybridge(w, b, Buildings.portal_point(w, gw, "-x", 3.0, 3), Buildings.portal_point(w, ge, "+x", 3.0, 3), true)
	# the billboard that used to sell the mall, now facing the plaza
	var bb := Vector3(23, float(ginfo.get("roof_y", 17.0)) + 22.0, -115.3)
	b.box(Vector3(26, 10, 0.4), bb, "metal", Vector3.ZERO, false, Color(0.12, 0.1, 0.14))
	b.neon_text("GALLERIA UNDER", bb + Vector3(0, 2.0, 0.3), 0.0, "cyan", 420, false)
	b.neon_text("60 STORES  ·  NEON FOOD COURT  ·  OPEN 24/7", bb + Vector3(0, -2.4, 0.3), 0.0, "pink", 150, false)
	b.light(bb + Vector3(0, 0, 6), Color(0.5, 0.8, 1.0), 30.0, 2.0)
	# ---- row 5 (under the freeway's shadow)
	Buildings.make(w, b, _spec(Vector3(-125, 0, -165), 30, 26, 4, "apartment", {"fire_escape": "+z", "fe_a": 0.0}))
	Buildings.make(w, b, _spec(Vector3(-75, 0, -165), 30, 20, 2, "hotel", {"name": "MOTEL 9", "sign_col": "red", "facade": "plaster", "facade_tint": Color(0.75, 0.68, 0.55), "roof_props": ["billboard"], "billboard": "VACANCY"}))
	Buildings.make(w, b, _spec(Vector3(-25, 0, -165), 30, 26, 4, "office", {"shell": 30.0, "facade": "concrete"}))
	Buildings.make(w, b, _spec(Vector3(25, 0, -165), 30, 20, 3, "shop", {"name": "LIQUOR", "sign_col": "yellow"}))
	Buildings.make(w, b, _spec(Vector3(75, 0, -165), 30, 26, 3, "office", {"name": "BAR", "sign_col": "pink", "shell": 15.0}))
	Buildings.make(w, b, _spec(Vector3(125, 0, -165), 30, 24, 5, "apartment", {"fire_escape": "+z", "fe_a": 3.0, "roof_props": ["tank", "billboard"], "billboard": "THE END IS HERE"}))
	# ---- row 6: the southern edge, half of it already rubble
	Buildings.make(w, b, _spec(Vector3(-75, 0, -215), 30, 18, 2, "shop", {"name": "DINER", "sign_col": "cyan"}))
	Buildings.make(w, b, _spec(Vector3(25, 0, -215), 30, 18, 3, "apartment", {"fire_escape": "+z", "fe_a": -3.0}))
	Buildings.make(w, b, _spec(Vector3(75, 0, -215), 32, 24, 2, "office", {"name": "LINCOLN HIGH", "sign_col": "yellow", "facade": "brick", "facade_tint": Color(0.72, 0.5, 0.42)}))

# ---------------- landmark extras ----------------
static func _precinct_yard(w: World, b: WorldBuilder, o: Vector3) -> void:
	# squad cars nosed in as a barricade, jersey barriers, sandbags, spotlight
	for i in 3:
		var p := o + Vector3(-8 + i * 8.0, 0, -6.0 + (i % 2) * 1.5)
		var r := RandomNumberGenerator.new()
		r.seed = i + 900
		w.car_wreck(p, PI * 0.5 + rng.randf_range(-0.3, 0.3), r, 5)
		b.box(Vector3(1.2, 0.18, 0.3), p + Vector3(0, 1.55, 0), "neon_blue" if i % 2 == 0 else "neon_red", Vector3(0, PI * 0.5, 0), false)
	for i in 6:
		b.box(Vector3(3.0, 0.9, 0.6), o + Vector3(-13 + i * 5.2, 0.45, -9.5), "concrete", Vector3(0, rng.randf_range(-0.15, 0.15), 0), true, Color(0.75, 0.74, 0.7))
	for i in 8:
		b.box(Vector3(0.75, 0.36, 0.42), o + Vector3(-3 + (i % 4) * 0.75, 0.18 + (i / 4) * 0.36, -2.0), "sandbag", Vector3.ZERO, true, Color(0.8, 0.76, 0.62))
	b.cyl(0.3, 0.5, o + Vector3(0, 1.1, -2.0), "metal", false, Color(0.2, 0.2, 0.2), 10, Vector3(0.6, 0, 0))
	w.container("ammo_box", o + Vector3(1.5, 0.12, -1.0), 0.3)
	Wasteland._corpse(b, o + Vector3(4, 0.12, -4), 1.2)
	Wasteland._corpse(b, o + Vector3(-5, 0.12, -7), 2.6)

static func _hospital_yard(w: World, b: WorldBuilder, o: Vector3) -> void:
	# ambulances, a triage tent full of body bags, and a big red cross
	for i in 2:
		var p := o + Vector3(-6 + i * 9.0, 0, 3.5)
		var yaw := rng.randf_range(-0.3, 0.3) + PI * 0.5
		b.box(Vector3(2.2, 2.4, 5.6), p + Vector3(0, 1.5, 0), "plaster", Vector3(0, yaw, 0.03), true, Color(0.9, 0.9, 0.88))
		b.box(Vector3(2.25, 0.35, 5.65), p + Vector3(0, 1.6, 0), "paint", Vector3(0, yaw, 0.03), false, Color(0.8, 0.1, 0.08))
		b.box(Vector3(1.2, 0.15, 0.3), p + Vector3(0, 2.8, 0), "neon_red", Vector3(0, yaw, 0), false)
		for wx in [-1.0, 1.0]:
			for wz in [-1.8, 1.8]:
				b.cyl(0.4, 0.3, p + Basis(Vector3.UP, yaw) * Vector3(wx, 0.4, wz), "rubber", false, Color(0.07, 0.07, 0.07), 8, Vector3(0, yaw, PI * 0.5))
	var tp := o + Vector3(10, 0, 6)
	b.box(Vector3(6, 0.05, 5), tp + Vector3(0, 2.6, 0), "carpet", Vector3(0, 0, 0.0), false, Color(0.75, 0.72, 0.62))
	for s in [Vector3(-2.9, 0, -2.4), Vector3(2.9, 0, -2.4), Vector3(-2.9, 0, 2.4), Vector3(2.9, 0, 2.4)]:
		b.box(Vector3(0.08, 2.6, 0.08), tp + s + Vector3(0, 1.3, 0), "metal", Vector3.ZERO, false, Color(0.5, 0.5, 0.5))
	for i in 6:
		Wasteland._body_bag(b, tp + Vector3(-2.2 + (i % 3) * 2.0, 0.12, -1.2 + (i / 3) * 2.4), PI * 0.5 + rng.randf_range(-0.2, 0.2))
	w.container("pharmacy", tp + Vector3(2.5, 0.12, 2.0), PI)
	b.box(Vector3(0.6, 3.0, 0.3), o + Vector3(0, 9.5, -2.2), "glow_red", Vector3.ZERO, false)
	b.box(Vector3(3.0, 0.6, 0.3), o + Vector3(0, 9.5, -2.2), "glow_red", Vector3.ZERO, false)

static func _radio_mast(w: World, b: WorldBuilder, o: Vector3) -> void:
	# a 42 m lattice mast; the maintenance ladder inside goes to two platforms
	var h := 42.0
	var mt := Color(0.62, 0.2, 0.15)
	var hs := 1.1
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			b.box(Vector3(0.16, h, 0.16), o + Vector3(sx * hs, h * 0.5, sz * hs), "metal", Vector3.ZERO, true, mt if int(sx + sz) % 4 == 0 else Color(0.85, 0.85, 0.82))
	var y := 1.5
	var k := 0
	while y < h:
		var tint := mt if k % 2 == 0 else Color(0.85, 0.85, 0.82)
		for sz in [-1.0, 1.0]:
			b.box(Vector3(hs * 2.0, 0.08, 0.08), o + Vector3(0, y, sz * hs), "metal", Vector3(0, 0, 0.7 if k % 2 == 0 else -0.7), false, tint)
		for sx in [-1.0, 1.0]:
			b.box(Vector3(0.08, 0.08, hs * 2.0), o + Vector3(sx * hs, y, 0), "metal", Vector3(0.7 if k % 2 == 0 else -0.7, 0, 0), false, tint)
		y += 2.2
		k += 1
	# ladder + platforms
	var ry := 0.5
	while ry < h - 1.0:
		b.box(Vector3(0.5, 0.04, 0.04), o + Vector3(0, ry, -hs + 0.25), "metal", Vector3.ZERO, false, Color(0.4, 0.4, 0.4))
		ry += 0.35
	w.add_ladder(AABB(o + Vector3(-0.7, 0.0, -hs + 0.05), Vector3(1.4, h - 1.2, 1.2)))
	for py in [18.0, 36.0]:
		b.box(Vector3(3.6, 0.08, 3.6), o + Vector3(0, py, 1.2), "grate", Vector3.ZERO, true, Color(0.3, 0.3, 0.3))
		b.box(Vector3(3.6, 0.08, 1.0), o + Vector3(0, py, -1.65), "grate", Vector3.ZERO, true, Color(0.3, 0.3, 0.3))
		for s in [-1.8, 1.8]:
			b.box(Vector3(0.06, 1.0, 4.7), o + Vector3(s, py + 0.5, 0.2), "metal", Vector3.ZERO, true, Color(0.3, 0.3, 0.3))
		b.box(Vector3(3.6, 1.0, 0.06), o + Vector3(0, py + 0.5, 3.0), "metal", Vector3.ZERO, true, Color(0.3, 0.3, 0.3))
	w.container("military", o + Vector3(0.6, 36.05, 1.8), 0.3, "", 8)
	w.container("ammo_box", o + Vector3(-0.8, 18.05, 1.6), 1.0, "", 6)
	for d in 4:
		b.cyl(0.9, 0.12, o + Vector3(0, 28.0 + d * 2.5, 0) + Basis(Vector3.UP, d * PI * 0.5) * Vector3(0, 0, 1.3), "metal", false, Color(0.8, 0.8, 0.78), 12, Vector3(PI * 0.5, d * PI * 0.5, 0))
	var bl := b.light(o + Vector3(0, h + 0.4, 0), Color(1.0, 0.1, 0.05), 8.0, 2.4)
	bl.distance_fade_enabled = false
	w._flicker.append({"l": bl, "base": 2.4})
	b.box(Vector3(0.4, 0.4, 0.4), o + Vector3(0, h + 0.2, 0), "neon_red", Vector3.ZERO, false)
	w.add_poi("kriot", "KRIOT MAST", o + Vector3(0, 18, 0), 12.0, 120)

# ============================================================ St. Agnes
static func _church(w: World, b: WorldBuilder, o: Vector3) -> void:
	var hw := 9.0
	var hd := 16.0
	var wh := 11.0
	var stone := Color(0.62, 0.6, 0.57)
	var t := 0.6
	var y0 := 0.12
	b.box(Vector3(hw * 2.0, 0.5, hd * 2.0), o + Vector3(0, y0 - 0.25, 0), "cobble", Vector3.ZERO, true, Color(0.55, 0.53, 0.5))
	# walls with tall pointed windows (stained glass, some smashed) and a big front door
	for side in [-1.0, 1.0]:
		var x: float = o.x + side * (hw - t * 0.5)
		var holes: Array = []
		for k in 5:
			var zc := -hd + 4.0 + k * 6.0
			holes.append([zc - 1.0, zc + 1.0, 2.5, 8.5])
		var hs := holes.duplicate()
		hs.sort_custom(func(p, q): return p[0] < q[0])
		var cur := -hd
		for ho in hs:
			b.box(Vector3(t, wh, ho[0] - cur), Vector3(x, y0 + wh * 0.5, o.z + (cur + ho[0]) * 0.5), "brick", Vector3.ZERO, true, stone)
			b.box(Vector3(t, 2.5, 2.0), Vector3(x, y0 + 1.25, o.z + (ho[0] + ho[1]) * 0.5), "brick", Vector3.ZERO, true, stone)
			b.box(Vector3(t, wh - 8.5, 2.0), Vector3(x, y0 + 8.5 + (wh - 8.5) * 0.5, o.z + (ho[0] + ho[1]) * 0.5), "brick", Vector3.ZERO, true, stone)
			if rng.randf() < 0.6:
				var col := Color.from_hsv(rng.randf(), 0.75, 0.8)
				b.breakable("glass", Vector3(0.06, 6.0, 2.0), Transform3D(Basis(), Vector3(x, y0 + 5.5, o.z + (ho[0] + ho[1]) * 0.5)), "glass_tint", col)
			cur = ho[1]
		b.box(Vector3(t, wh, hd - cur), Vector3(x, y0 + wh * 0.5, o.z + (cur + hd) * 0.5), "brick", Vector3.ZERO, true, stone)
	for side in [-1.0, 1.0]:
		var z: float = o.z + side * (hd - t * 0.5)
		if side > 0.0:
			b.box(Vector3(hw - 1.6, wh, t), Vector3(o.x - (hw + 1.6) * 0.5, y0 + wh * 0.5, z), "brick", Vector3.ZERO, true, stone)
			b.box(Vector3(hw - 1.6, wh, t), Vector3(o.x + (hw + 1.6) * 0.5, y0 + wh * 0.5, z), "brick", Vector3.ZERO, true, stone)
			b.box(Vector3(3.2, wh - 4.2, t), Vector3(o.x, y0 + 4.2 + (wh - 4.2) * 0.5, z), "brick", Vector3.ZERO, true, stone)
			# rose window
			b.breakable("glass", Vector3(3.0, 3.0, 0.06), Transform3D(Basis(), Vector3(o.x, y0 + 8.0, z + 0.05)), "glass_tint", Color(0.8, 0.25, 0.3))
			b.box(Vector3(1.4, 4.0, 0.08), Vector3(o.x - 1.2, y0 + 2.0, z + 1.2), "wood", Vector3(0, 0.9, 0), false, Color(0.38, 0.25, 0.16))
		else:
			b.box(Vector3(hw * 2.0, wh, t), Vector3(o.x, y0 + wh * 0.5, z), "brick", Vector3.ZERO, true, stone)
	# gable roof with a collapsed hole near the altar
	var pitch := 0.62
	var rl := hw / cos(pitch) + 0.6
	for side in [-1.0, 1.0]:
		var rc := Vector3(o.x + side * hw * 0.5, y0 + wh + tan(pitch) * hw * 0.5, 0)
		b.box(Vector3(rl, 0.3, 23.6), Vector3(rc.x, rc.y, o.z + 4.2), "corrugated", Vector3(0, 0, -side * pitch), true, Color(0.35, 0.3, 0.28))
		if side < 0.0:
			b.box(Vector3(rl, 0.3, 9.0), Vector3(rc.x, rc.y, o.z - 11.5), "corrugated", Vector3(0, 0, -side * pitch), true, Color(0.35, 0.3, 0.28))
	var gable_h := tan(pitch) * hw
	for side in [-1.0, 1.0]:
		for k in 4:
			b.box(Vector3(hw * 2.0 * (1.0 - k / 4.0), gable_h / 4.0, t), Vector3(o.x, y0 + wh + (k + 0.5) * gable_h / 4.0, o.z + side * (hd - t * 0.5)), "brick", Vector3.ZERO, false, stone)
	# god-rays through the hole
	var sl := SpotLight3D.new()
	sl.light_color = Color(0.85, 0.9, 1.0)
	sl.light_energy = 1.8
	sl.spot_range = 18.0
	sl.spot_angle = 30.0
	sl.rotation.x = -PI * 0.5
	w.add_child(sl)
	sl.position = Vector3(o.x + 4.5, y0 + wh + 3.0, o.z - hd + 5.0)
	for k in 10:
		b.box(Vector3(rng.randf_range(0.6, 2.0), rng.randf_range(0.2, 0.6), rng.randf_range(0.6, 1.6)), Vector3(o.x + 4.0 + rng.randf_range(-2.5, 2.5), y0 + 0.3, o.z - hd + 5.0 + rng.randf_range(-3, 3)), "corrugated" if k % 2 == 0 else "wood", Vector3(rng.randf_range(-0.5, 0.5), rng.randf() * PI, rng.randf_range(-0.5, 0.5)), k < 3, Color(0.4, 0.33, 0.28))
	# interior: pews, aisle carpet, altar, candles, a congregation that never left
	b.box(Vector3(2.4, 0.02, hd * 2.0 - 4.0), o + Vector3(0, y0 + 0.01, 1.0), "carpet", Vector3.ZERO, false, Color(0.45, 0.08, 0.08))
	for row in 8:
		for side in [-1.0, 1.0]:
			var pp := o + Vector3(side * 4.4, y0, hd - 6.0 - row * 2.6)
			var rot := rng.randf_range(-0.08, 0.08) + (0.6 if rng.randf() < 0.12 else 0.0)
			b.box(Vector3(5.0, 0.45, 0.6), pp + Vector3(0, 0.45, 0), "wood", Vector3(0, rot, 0), true, Color(0.4, 0.28, 0.18))
			b.box(Vector3(5.0, 0.6, 0.08), pp + Vector3(0, 0.9, -0.3), "wood", Vector3(0, rot, 0), false, Color(0.36, 0.25, 0.16))
	var ap := o + Vector3(0, y0, -hd + 3.5)
	b.box(Vector3(10, 0.6, 5), ap + Vector3(0, 0.3, -0.5), "tile", Vector3.ZERO, true, Color(0.75, 0.72, 0.68))
	b.box(Vector3(3.0, 1.1, 1.2), ap + Vector3(0, 1.15, -0.5), "tile", Vector3.ZERO, true, Color(0.85, 0.83, 0.78))
	b.box(Vector3(0.3, 4.0, 0.3), ap + Vector3(0, 3.0, -2.7), "wood", Vector3.ZERO, false, Color(0.35, 0.22, 0.14))
	b.box(Vector3(2.2, 0.3, 0.3), ap + Vector3(0, 4.0, -2.7), "wood", Vector3.ZERO, false, Color(0.35, 0.22, 0.14))
	for k in 10:
		var cp := ap + Vector3(-1.4 + k * 0.3, 1.75, -0.5 + rng.randf_range(-0.3, 0.3))
		b.cyl(0.04, rng.randf_range(0.15, 0.4), cp, "plaster", false, Color(0.9, 0.86, 0.75), 6)
		if k % 3 == 0:
			b.box(Vector3(0.04, 0.06, 0.04), cp + Vector3(0, 0.25, 0), "glow_orange", Vector3.ZERO, false)
	var cl := b.light(ap + Vector3(0, 2.4, 0.8), Color(1.0, 0.6, 0.25), 9.0, 1.4)
	w._flicker.append({"l": cl, "base": 1.4})
	w.container("cabin", ap + Vector3(2.5, 0.6, -0.5), PI, "", 7)
	b.neon_text("ST. AGNES", Vector3(o.x, y0 + 4.8, o.z + hd + 0.05), 0.0, "white", 80, false)
	# bell tower: a ladder inside to the belfry - the best sniper perch downtown
	var tc := o + Vector3(hw - 3.0, 0, hd + 3.0)
	var th := 28.0
	var ts := 3.0
	var bf := y0 + th - 6.0
	var wtop := bf + 1.1 - y0
	for s in [-1.0, 1.0]:
		b.box(Vector3(ts * 2.0, wtop, 0.5), Vector3(tc.x, y0 + wtop * 0.5, tc.z + s * (ts - 0.25)), "brick", Vector3.ZERO, true, stone.darkened(0.05))
	b.box(Vector3(0.5, wtop, ts * 2.0), Vector3(tc.x + ts - 0.25, y0 + wtop * 0.5, tc.z), "brick", Vector3.ZERO, true, stone.darkened(0.05))
	b.box(Vector3(0.5, wtop - 3.0, ts * 2.0), Vector3(tc.x - ts + 0.25, y0 + 3.0 + (wtop - 3.0) * 0.5, tc.z), "brick", Vector3.ZERO, true, stone.darkened(0.05))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			b.box(Vector3(0.7, th - wtop, 0.7), Vector3(tc.x + sx * (ts - 0.35), y0 + wtop + (th - wtop) * 0.5, tc.z + sz * (ts - 0.35)), "brick", Vector3.ZERO, true, stone.darkened(0.05))
	b.box(Vector3(ts * 2.0 - 1.0, 0.25, ts * 2.0 - 2.0), Vector3(tc.x, bf, tc.z - 0.5), "wood", Vector3.ZERO, true, Color(0.4, 0.3, 0.2))
	# open arches at the belfry (cut by replacing the top of the walls with posts)
	b.box(Vector3(ts * 2.0 + 0.4, 0.5, ts * 2.0 + 0.4), Vector3(tc.x, y0 + th + 0.25, tc.z), "brick", Vector3.ZERO, true, stone)
	b.cyl(0.05, 6.0, Vector3(tc.x, y0 + th + 3.5, tc.z), "metal", false, Color(0.3, 0.3, 0.3), 6)
	b.box(Vector3(1.6, 0.1, 0.1), Vector3(tc.x, y0 + th + 5.5, tc.z), "metal", Vector3.ZERO, false, Color(0.3, 0.3, 0.3))
	b.cyl(0.8, 1.2, Vector3(tc.x, bf + 3.6, tc.z), "metal", false, Color(0.55, 0.45, 0.2), 12, Vector3.ZERO)
	var ry := 0.6
	while ry < bf + 0.5:
		b.box(Vector3(0.04, 0.04, 0.6), Vector3(tc.x - ts + 0.6, ry, tc.z + 1.6), "rusty", Vector3.ZERO, false, Color(0.4, 0.3, 0.2))
		ry += 0.35
	w.add_ladder(AABB(Vector3(tc.x - ts + 0.5, 0.0, tc.z + 1.0), Vector3(1.2, bf + 1.4, 1.5)))
	w.container("military", Vector3(tc.x + 1.0, bf + 0.12, tc.z - 1.0), 0.0, "", 8)
	for k in 4:
		b.box(Vector3(0.75, 0.36, 0.42), Vector3(tc.x - 1.2 + k * 0.75, bf + 0.3, tc.z - ts + 0.9), "sandbag", Vector3.ZERO, true, Color(0.8, 0.76, 0.62))
	# graveyard out the back
	for k in 14:
		var gp := Vector3(o.x - hw + 1.0 + (k % 7) * 2.6, 0.12, o.z - hd - 3.0 - (k / 7) * 2.4)
		b.box(Vector3(0.7, rng.randf_range(0.7, 1.1), 0.18), gp + Vector3(0, 0.45, 0), "concrete", Vector3(rng.randf_range(-0.15, 0.15), 0, rng.randf_range(-0.2, 0.2)), true, Color(0.5, 0.5, 0.48))
	# the congregation
	for k in 7:
		var mp := o + Vector3((-4.4 if k % 2 == 0 else 4.4) + rng.randf_range(-1.5, 1.5), y0 + 0.3, hd - 7.0 - k * 2.6 - 1.2)
		w.spawn_lazy("walker", mp, 6, {"dormant": true, "leash": 18.0})
	w.spawn_lazy("brute", o + Vector3(0, y0 + 0.9, -hd + 4.0), 7, {"leash": 10.0, "name": "The Deacon"})
	w.add_poi("church", "ST. AGNES", o, 22.0, 150)

# ============================================================ the cannery
static func _cannery(w: World, b: WorldBuilder, o: Vector3) -> void:
	var hw := 16.0
	var hd := 10.0
	var h := 11.0
	var t := 0.3
	var y0 := 0.12
	var corr := Color(0.55, 0.5, 0.44)
	b.box(Vector3(hw * 2.0, 0.4, hd * 2.0), o + Vector3(0, y0 - 0.2, 0), "concrete", Vector3.ZERO, true, Color(0.5, 0.5, 0.48))
	# walls: roll-up door openings on the street side (-z), a side door, high window strips
	var doors_s := [[-10.0, -5.0], [3.0, 8.0]]
	var cur := -hw
	for d in doors_s:
		b.box(Vector3(d[0] - cur, h, t), Vector3(o.x + (cur + d[0]) * 0.5, y0 + h * 0.5, o.z - hd + t * 0.5), "corrugated", Vector3.ZERO, true, corr)
		b.box(Vector3(d[1] - d[0], h - 4.5, t), Vector3(o.x + (d[0] + d[1]) * 0.5, y0 + 4.5 + (h - 4.5) * 0.5, o.z - hd + t * 0.5), "corrugated", Vector3.ZERO, true, corr)
		# half-raised shutter
		b.box(Vector3(d[1] - d[0], 1.2, 0.08), Vector3(o.x + (d[0] + d[1]) * 0.5, y0 + 3.9, o.z - hd - 0.1), "corrugated", Vector3.ZERO, false, Color(0.45, 0.4, 0.35))
		cur = d[1]
	b.box(Vector3(hw - cur, h, t), Vector3(o.x + (cur + hw) * 0.5, y0 + h * 0.5, o.z - hd + t * 0.5), "corrugated", Vector3.ZERO, true, corr)
	b.box(Vector3(hw * 2.0, h, t), Vector3(o.x, y0 + h * 0.5, o.z + hd - t * 0.5), "corrugated", Vector3.ZERO, true, corr)
	for side in [-1.0, 1.0]:
		var x: float = o.x + side * (hw - t * 0.5)
		if side > 0.0:
			b.box(Vector3(t, h, hd * 2.0 - 6.0), Vector3(x, y0 + h * 0.5, o.z - 3.0), "corrugated", Vector3.ZERO, true, corr)
			b.box(Vector3(t, h - 2.6, 2.0), Vector3(x, y0 + 2.6 + (h - 2.6) * 0.5, o.z + hd - 5.0), "corrugated", Vector3.ZERO, true, corr)
			b.box(Vector3(t, h, 4.0), Vector3(x, y0 + h * 0.5, o.z + hd - 2.0), "corrugated", Vector3.ZERO, true, corr)
		else:
			b.box(Vector3(t, h, hd * 2.0), Vector3(x, y0 + h * 0.5, o.z), "corrugated", Vector3.ZERO, true, corr)
	b.neon_text("ASH RIVER CANNERY", Vector3(o.x, y0 + 8.5, o.z - hd - 0.05), PI, "orange", 120, false)
	# sawtooth roof with skylights (glass panes break)
	for k in 4:
		var rx := o.x - hw + 4.0 + k * 8.0
		b.box(Vector3(8.2, 0.25, hd * 2.0), Vector3(rx, y0 + h + 1.2, o.z), "corrugated", Vector3(0, 0, 0.3), true, Color(0.4, 0.36, 0.32))
		b.box(Vector3(0.1, 2.4, hd * 2.0 - 1.0), Vector3(rx + 4.0, y0 + h + 1.2, o.z), "metal", Vector3.ZERO, false, Color(0.3, 0.3, 0.3))
		for z in [-6.0, 0.0, 6.0]:
			if rng.randf() < 0.65:
				b.breakable("glass", Vector3(0.05, 2.2, 5.6), Transform3D(Basis(), Vector3(rx + 4.0, y0 + h + 1.2, o.z + z)), "glass_tint", Color(0.55, 0.6, 0.5))
	# hall: conveyors, vats, pallets, a forklift
	for k in 2:
		var cz := o.z - 2.0 + k * 5.0
		b.box(Vector3(22.0, 0.25, 1.2), Vector3(o.x - 2.0, y0 + 1.0, cz), "rubber", Vector3.ZERO, true, Color(0.15, 0.15, 0.15))
		for x in range(-12, 10, 3):
			b.box(Vector3(0.12, 1.0, 1.2), Vector3(o.x + x, y0 + 0.5, cz), "metal", Vector3.ZERO, false, Color(0.4, 0.42, 0.45))
		for x in range(-12, 9, 2):
			if rng.randf() < 0.6:
				b.cyl(0.12, 0.18, Vector3(o.x + x + rng.randf(), y0 + 1.22, cz + rng.randf_range(-0.3, 0.3)), "metal", false, Color(0.7, 0.6, 0.4), 8)
	for k in 3:
		var vp := Vector3(o.x + 11.5, y0, o.z - 6.0 + k * 4.5)
		b.cyl(1.6, 4.2, vp + Vector3(0, 2.1 + 0.6, 0), "metal", true, Color(0.62, 0.64, 0.66), 14)
		for s in [Vector3(-1.1, 0, -1.1), Vector3(1.1, 0, -1.1), Vector3(-1.1, 0, 1.1), Vector3(1.1, 0, 1.1)]:
			b.box(Vector3(0.12, 0.6, 0.12), vp + s + Vector3(0, 0.3, 0), "metal", Vector3.ZERO, false, Color(0.4, 0.4, 0.4))
	for k in 8:
		var pp := Vector3(o.x - 13.0 + (k % 4) * 2.2, y0, o.z + 6.0 + (k / 4) * 2.0)
		b.box(Vector3(1.6, 0.15, 1.2), pp + Vector3(0, 0.08, 0), "wood", Vector3.ZERO, true, Color(0.55, 0.45, 0.32))
		for s in rng.randi_range(1, 3):
			b.box(Vector3(1.4, 0.6, 1.0), pp + Vector3(0, 0.45 + s * 0.6 - 0.6, 0), "wood", Vector3(0, rng.randf_range(-0.1, 0.1), 0), true, Color(0.62, 0.5, 0.36))
	b.box(Vector3(1.4, 1.4, 2.6), Vector3(o.x - 4.0, y0 + 0.9, o.z - 6.5), "paint", Vector3(0, 0.4, 0), true, Color(0.8, 0.6, 0.1))
	b.box(Vector3(0.1, 2.6, 1.2), Vector3(o.x - 4.2, y0 + 1.5, o.z - 8.0), "metal", Vector3(0, 0.4, 0), false, Color(0.2, 0.2, 0.2))
	# mezzanine office along the back wall, metal stairs up, a catwalk across the hall
	var my := y0 + 4.5
	b.box(Vector3(hw * 2.0 - 0.6, 0.3, 4.5), Vector3(o.x, my - 0.15, o.z + hd - 2.55), "concrete", Vector3.ZERO, true, Color(0.5, 0.5, 0.48))
	b.box(Vector3(2.0, 1.0, 0.06), Vector3(o.x - 14.4, my + 0.5, o.z + hd - 4.8), "chain", Vector3.ZERO, true, Color(0.4, 0.4, 0.4))
	b.box(Vector3(hw * 2.0 - 5.6, 1.0, 0.06), Vector3(o.x + 2.5, my + 0.5, o.z + hd - 4.8), "chain", Vector3.ZERO, true, Color(0.4, 0.4, 0.4))
	b.ramp(Vector3(o.x - 12.0, y0, o.z + hd - 13.5), Vector3(o.x - 12.0, my, o.z + hd - 4.85), 1.6, "metal", true, Color(0.4, 0.4, 0.42))
	# office box on the mezzanine
	b.box(Vector3(8.0, 3.0, 0.15), Vector3(o.x + 6.0, my + 1.5, o.z + hd - 4.6), "windows", Vector3.ZERO, true, Color(0.5, 0.55, 0.6))
	b.box(Vector3(0.15, 3.0, 4.2), Vector3(o.x + 2.0, my + 1.5, o.z + hd - 2.6), "plaster", Vector3.ZERO, true, Color(0.7, 0.68, 0.62))
	b.box(Vector3(8.2, 0.15, 4.4), Vector3(o.x + 6.0, my + 3.05, o.z + hd - 2.6), "concrete", Vector3.ZERO, true, Color(0.55, 0.55, 0.52))
	w.container("locker", Vector3(o.x + 9.0, my, o.z + hd - 1.0), PI, "", 6)
	w.container("toolbox", Vector3(o.x - 6.0, my, o.z + hd - 1.2), 0.2, "", 6)
	var cy := y0 + 7.6
	b.box(Vector3(1.4, 0.08, hd * 2.0 - 4.6), Vector3(o.x - 2.0, cy, o.z - 2.3), "grate", Vector3.ZERO, true, Color(0.3, 0.3, 0.3))
	for s in [-0.7, 0.7]:
		b.box(Vector3(0.05, 1.0, hd * 2.0 - 4.6), Vector3(o.x - 2.0 + s, cy + 0.5, o.z - 2.3), "metal", Vector3.ZERO, true, Color(0.3, 0.3, 0.3))
	# ladder from the mezzanine roof to the catwalk, and from the catwalk to a roof hatch
	w.add_ladder(AABB(Vector3(o.x - 2.7, my, o.z + hd - 4.65), Vector3(1.4, cy - my + 1.2, 1.0)))
	var ry := my + 0.3
	while ry < cy + 0.9:
		b.box(Vector3(0.6, 0.04, 0.04), Vector3(o.x - 2.0, ry, o.z + hd - 4.0), "rusty", Vector3.ZERO, false, Color(0.4, 0.3, 0.2))
		ry += 0.33
	w.container("military", Vector3(o.x - 2.0, cy + 0.04, o.z - 6.0), PI * 0.5, "", 8)
	# monsters
	for k in 5:
		w.spawn_lazy("walker" if k % 3 != 0 else "runner", o + Vector3(rng.randf_range(-12, 10), y0 + 0.3, rng.randf_range(-7, 3)), 6, {"leash": 14.0})
	w.spawn_lazy("bloater", o + Vector3(8, y0 + 0.3, 2), 6, {"leash": 8.0})
	var lt := b.light(o + Vector3(-6, y0 + 9.0, 0), Color(1.0, 0.8, 0.5), 14.0, 1.0)
	w._flicker.append({"l": lt, "base": 1.0})
	w.add_poi("cannery", "ASH RIVER CANNERY", o, 18.0, 120)

# ============================================================ elevated freeway
static func _freeway(w: World, b: WorldBuilder) -> void:
	var y := FREEWAY_Y
	var z := FREEWAY_Z
	var wd := 16.0
	var ct := Color(0.6, 0.59, 0.56)
	var sections := [[-178.0, 8.0], [28.0, 136.0]]
	for s in sections:
		var x0: float = s[0]
		var x1: float = s[1]
		var cx := (x0 + x1) * 0.5
		var ln := x1 - x0
		b.box(Vector3(ln, 1.0, wd), Vector3(cx, y - 0.5, z), "concrete", Vector3.ZERO, true, ct)
		b.box(Vector3(ln, 0.04, wd - 1.2), Vector3(cx, y + 0.02, z), "asphalt", Vector3.ZERO, false, Color(0.7, 0.7, 0.7))
		b.occluder(Vector3(ln - 1.0, 0.8, wd - 1.0), Vector3(cx, y - 0.5, z))
		for side in [-1.0, 1.0]:
			b.box(Vector3(ln, 1.0, 0.5), Vector3(cx, y + 0.5, z + side * (wd * 0.5 - 0.25)), "concrete", Vector3.ZERO, true, ct.lightened(0.05))
		var x := x0 + 2.0
		while x < x1 - 2.0:
			b.box(Vector3(3.0, 0.02, 0.15), Vector3(x, y + 0.05, z), "paint", Vector3.ZERO, false, Color(0.85, 0.85, 0.82))
			x += 8.0
		# broken edges: rebar sticking out of the snapped ends
		for e in [x0, x1]:
			if absf(e + 178.0) < 1.0:
				continue
			for k in 12:
				b.box(Vector3(rng.randf_range(0.8, 2.2), 0.04, 0.04), Vector3(e + (0.8 if e == x0 else -0.8) * 0.0 + (rng.randf_range(0.2, 1.0) * (-1.0 if e == x0 else 1.0)), y - rng.randf_range(0.2, 0.9), z + rng.randf_range(-7, 7)), "rusty", Vector3(0, rng.randf_range(-0.3, 0.3), rng.randf_range(-0.4, 0.4)), false, Color(0.4, 0.3, 0.22))
	# pillars with T caps
	var px := -170.0
	while px < 136.0:
		if px < 6.0 or px > 30.0:
			b.cyl(1.1, y - 1.0, Vector3(px, (y - 1.0) * 0.5, z), "concrete", true, ct.darkened(0.08), 12)
			b.box(Vector3(2.6, 1.2, wd - 2.0), Vector3(px, y - 1.6, z), "concrete", Vector3.ZERO, true, ct.darkened(0.04))
		px += 24.0
	# the west ramp descends into the hills
	var wy := w.height(-238.0, z)
	b.ramp(Vector3(-238.0, wy - 0.1, z), Vector3(-178.0, y - 0.05, z), wd - 1.0, "asphalt", false, Color(0.7, 0.7, 0.7))
	for side in [-1.0, 1.0]:
		var p0 := Vector3(-238.0, wy, z + side * (wd * 0.5 - 0.25))
		var p1 := Vector3(-178.0, y, z + side * (wd * 0.5 - 0.25))
		var mid := (p0 + p1) * 0.5
		b.box(Vector3(p0.distance_to(p1), 1.0, 0.5), mid + Vector3(0, 0.5, 0), "concrete", Vector3(0, 0, atan2(p1.y - p0.y, p1.x - p0.x)), true, ct)
	# the mid-span collapse: a fallen deck slab you can drive up, and a broken east end
	b.ramp(Vector3(6.0, 0.1, z), Vector3(30.0, y - 0.1, z), wd - 4.0, "asphalt", false, Color(0.62, 0.62, 0.62))
	b.box(Vector3(26.0, 1.0, wd - 3.0), Vector3(18.0, y * 0.5 - 0.7, z), "concrete", Vector3(0, 0, atan2(y - 0.2, 24.0)), false, ct.darkened(0.1))
	b.ramp(Vector3(158.0, 0.1, z + 2.0), Vector3(136.0, y - 0.1, z), wd - 5.0, "asphalt", false, Color(0.6, 0.6, 0.6))
	b.box(Vector3(24.0, 1.0, wd - 4.0), Vector3(147.0, y * 0.5 - 0.7, z + 1.0), "concrete", Vector3(0, 0.05, -atan2(y - 0.2, 22.0)), false, ct.darkened(0.12))
	for k in 16:
		b.box(Vector3(rng.randf_range(1.0, 3.0), rng.randf_range(0.5, 1.4), rng.randf_range(1.0, 3.0)), Vector3(rng.randf_range(4.0, 32.0) if k < 8 else rng.randf_range(136.0, 162.0), 0.4, z + rng.randf_range(-9, 9)), "concrete", Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * PI, rng.randf_range(-0.4, 0.4)), true, ct.darkened(0.1))
	# green signs, lamps, the jam that never cleared
	for sx in [-120.0, 70.0]:
		b.box(Vector3(0.3, 6.0, 0.3), Vector3(sx, y + 3.0, z - wd * 0.5 + 0.3), "metal", Vector3.ZERO, true, Color(0.4, 0.4, 0.42))
		b.box(Vector3(0.3, 6.0, 0.3), Vector3(sx, y + 3.0, z + wd * 0.5 - 0.3), "metal", Vector3.ZERO, true, Color(0.4, 0.4, 0.42))
		b.box(Vector3(0.3, 0.3, wd), Vector3(sx, y + 6.0, z), "metal", Vector3.ZERO, false, Color(0.4, 0.4, 0.42))
		b.box(Vector3(0.12, 2.0, 6.0), Vector3(sx, y + 4.8, z - 3.0), "paint", Vector3.ZERO, false, Color(0.1, 0.38, 0.2))
		var lbl := Label3D.new()
		lbl.text = "I-9  DOWNTOWN\nEXIT 12" if sx < 0.0 else "I-9 EAST\nCLOSED"
		lbl.font_size = 70
		lbl.outline_size = 0
		lbl.modulate = Color(0.95, 0.95, 0.9)
		lbl.position = Vector3(sx - 0.08, y + 4.8, z - 3.0)
		lbl.rotation.y = -PI * 0.5
		lbl.visibility_range_end = 120.0
		w.add_child(lbl)
	var lr := RandomNumberGenerator.new()
	lr.seed = 4419
	var lx := -170.0
	while lx < 132.0:
		if lx < 4.0 or lx > 32.0:
			var bent := rng.randf() < 0.25
			b.box(Vector3(0.2, 7.0, 0.2), Vector3(lx, y + 3.5, z), "metal", Vector3(rng.randf_range(-0.3, 0.3) if bent else 0.0, 0, 0), true, Color(0.35, 0.35, 0.37))
			b.box(Vector3(0.25, 0.15, 5.0), Vector3(lx, y + 7.0, z), "metal", Vector3.ZERO, false, Color(0.35, 0.35, 0.37))
			# hooded lamp heads on the arms (one usually snapped and hanging), a base plate,
			# and on some a rusted lane sign bent half off its brackets
			b.box(Vector3(0.6, 0.08, 0.6), Vector3(lx, y + 0.04, z), "metal", Vector3.ZERO, false, Color(0.3, 0.3, 0.31))
			for sz2 in [-2.45, 2.45]:
				if lr.randf() < 0.75:
					b.box(Vector3(0.38, 0.16, 0.7), Vector3(lx, y + 6.9, z + sz2), "metal", Vector3(0, 0, 0.0), false, Color(0.26, 0.26, 0.27))
					b.box(Vector3(0.3, 0.03, 0.55), Vector3(lx, y + 6.81, z + sz2), "glass_tint", Vector3.ZERO, false, Color(0.6, 0.58, 0.5))
				else:
					b.box(Vector3(0.38, 0.7, 0.16), Vector3(lx + 0.05, y + 6.5, z + sz2 * 0.98), "metal", Vector3(lr.randf_range(-0.3, 0.3), 0, lr.randf_range(-0.2, 0.2)), false, Color(0.26, 0.26, 0.27))
			if lr.randf() < 0.8:
				var sgz := lr.randf_range(-1.2, 1.2)
				var sag := lr.randf_range(0.15, 0.5) * (1.0 if lr.randf() < 0.5 else -1.0)
				var scol: Color = [Color(0.16, 0.34, 0.2), Color(0.32, 0.3, 0.26), Color(0.42, 0.26, 0.16)][lr.randi() % 3]
				b.box(Vector3(0.06, 1.3, 2.6), Vector3(lx - 0.16, y + 6.1, z + sgz), "rusty", Vector3(sag, 0, lr.randf_range(-0.12, 0.12)), false, scol)
				b.box(Vector3(0.07, 0.07, 2.2), Vector3(lx - 0.17, y + 6.25, z + sgz), "paint", Vector3(sag, 0, 0), false, Color(0.75, 0.73, 0.66))
				b.box(Vector3(0.07, 0.07, 1.4), Vector3(lx - 0.17, y + 5.95, z + sgz - 0.3), "paint", Vector3(sag, 0, 0), false, Color(0.7, 0.68, 0.6))
				for bz in [-0.9, 0.9]:
					b.box(Vector3(0.05, 0.5, 0.05), Vector3(lx - 0.1, y + 6.8, z + sgz + bz), "rusty", Vector3.ZERO, false, Color(0.3, 0.24, 0.2))
		lx += 30.0
	var r2 := RandomNumberGenerator.new()
	r2.seed = 77
	var cx2 := -170.0
	while cx2 < 132.0:
		if cx2 < 2.0 or cx2 > 34.0:
			for lane in [-5.0, -1.8, 1.8, 5.0]:
				if rng.randf() < 0.35:
					w.car_wreck(Vector3(cx2 + rng.randf_range(-3, 3), y, z + lane), PI * 0.5 * (1.0 if lane > 0.0 else -1.0) + rng.randf_range(-0.25, 0.25), r2, 5, rng.randf() < 0.15)
		cx2 += 9.0
	# a jack-knifed tanker
	b.cyl(1.4, 9.0, Vector3(-60.0, y + 1.45, z + 2.0), "metal", true, Color(0.75, 0.75, 0.72), 14, Vector3(0, 0, PI * 0.5))
	b.box(Vector3(2.4, 2.6, 3.0), Vector3(-53.5, y + 1.5, z + 4.0), "rusty", Vector3(0, 0.8, 0), true, Color(0.6, 0.15, 0.1))
	w.container("military", Vector3(-62.0, y, z - 2.0), 0.4, "", 7)
	for k in 6:
		w.spawn_lazy("walker" if k % 3 else "runner", Vector3(rng.randf_range(-160, 120), y + 0.3, z + rng.randf_range(-6, 6)), 5, {"leash": 20.0})
	w.add_poi("freeway", "I-9 OVERPASS", Vector3(-60, y, z), 20.0, 120)

# ============================================================ riverfront
static func _riverfront(w: World, b: WorldBuilder) -> void:
	var z := 59.5
	var mt := Color(0.25, 0.25, 0.27)
	var x := -158.0
	while x < 158.0:
		if absf(x) > 8.0:
			b.box(Vector3(0.1, 1.1, 0.1), Vector3(x, 0.67, z), "metal", Vector3.ZERO, false, mt)
			b.box(Vector3(2.5, 0.06, 0.06), Vector3(x + 1.25, 1.15, z), "metal", Vector3.ZERO, true, mt)
			b.box(Vector3(2.5, 0.06, 0.06), Vector3(x + 1.25, 0.65, z), "metal", Vector3.ZERO, false, mt)
		x += 2.5
	b.box(Vector3(316, 0.12, 3.0), Vector3(0, 0.06, z - 1.0), "concrete", Vector3.ZERO, true, Color(0.62, 0.6, 0.57))
	for k in 10:
		var bx := -140.0 + k * 30.0
		if absf(bx) < 12.0:
			continue
		b.box(Vector3(1.8, 0.08, 0.5), Vector3(bx, 0.55, z - 1.5), "wood", Vector3.ZERO, true, Color(0.45, 0.35, 0.25))
		b.box(Vector3(1.8, 0.5, 0.06), Vector3(bx, 0.85, z - 1.75), "wood", Vector3.ZERO, false, Color(0.45, 0.35, 0.25))
	# a small fishing pier with steps to the water
	var pz := 60.0
	b.box(Vector3(3.0, 0.2, 9.0), Vector3(62.0, 0.0, pz + 4.5), "wood", Vector3.ZERO, true, Color(0.5, 0.4, 0.3))
	for k in 4:
		b.box(Vector3(0.25, 3.0, 0.25), Vector3(60.7 + (k % 2) * 2.6, -1.4, pz + 2.0 + (k / 2) * 6.0), "wood", Vector3.ZERO, false, Color(0.35, 0.28, 0.2))
	w.container("toolbox", Vector3(62.5, 0.1, pz + 7.5), 1.2)

# ============================================================ street furniture
static func _street_props(w: World, b: WorldBuilder) -> void:
	var live_lamps := 0
	for r in _blocks():
		var rr: Rect2 = r
		var edges := [
			[Vector3(rr.position.x, 0.12, rr.position.y + 0.7), Vector3(1, 0, 0), rr.size.x],
			[Vector3(rr.position.x, 0.12, rr.end.y - 0.7), Vector3(1, 0, 0), rr.size.x],
			[Vector3(rr.position.x + 0.7, 0.12, rr.position.y), Vector3(0, 0, 1), rr.size.y],
			[Vector3(rr.end.x - 0.7, 0.12, rr.position.y), Vector3(0, 0, 1), rr.size.y],
		]
		for ei in edges.size():
			var e: Array = edges[ei]
			var o: Vector3 = e[0]
			var d: Vector3 = e[1]
			var ln: float = e[2]
			var out := Vector3(-d.z, 0, d.x) * (-1.0 if ei % 2 == 0 else 1.0)
			if ei >= 2:
				out = Vector3(-1, 0, 0) if ei == 2 else Vector3(1, 0, 0)
			else:
				out = Vector3(0, 0, -1) if ei == 0 else Vector3(0, 0, 1)
			var yaw := atan2(out.x, out.z)
			# lamps every ~16 m
			var t := 4.0
			while t < ln - 2.0:
				var p := o + d * t
				var fallen := rng.randf() < 0.15
				var live := not fallen and live_lamps < 10 and rng.randf() < 0.07
				_lamp(w, b, p, yaw, fallen, live)
				if live:
					live_lamps += 1
				t += 16.0
			# random curbside furniture
			t = 2.5
			while t < ln - 2.0:
				var p2 := o + d * t + out * -0.2
				var k := rng.randf()
				if k < 0.12:
					b.cyl(0.18, 0.7, p2 + Vector3(0, 0.35, 0), "paint", true, Color(0.75, 0.15, 0.1), 8)
					b.cyl(0.22, 0.1, p2 + Vector3(0, 0.75, 0), "paint", false, Color(0.75, 0.15, 0.1), 8)
				elif k < 0.26:
					b.cyl(0.3, 0.9, p2 + Vector3(0, 0.45, 0), "rusty", true, Color(0.25, 0.3, 0.25), 10)
					for s in rng.randi_range(0, 3):
						b.box(Vector3(0.5, 0.4, 0.45), p2 + Vector3(rng.randf_range(-0.8, 0.8), 0.2, rng.randf_range(-0.8, 0.8)), "rubber", Vector3(0, rng.randf() * PI, rng.randf_range(-0.2, 0.2)), false, Color(0.08, 0.1, 0.08))
				elif k < 0.34:
					b.box(Vector3(1.8, 0.08, 0.45), p2 + Vector3(0, 0.45, 0), "wood", Vector3(0, yaw + PI * 0.5, 0), true, Color(0.45, 0.35, 0.25))
					b.box(Vector3(1.8, 0.45, 0.06), p2 + Vector3(0, 0.75, 0) - out * 0.22, "wood", Vector3(0, yaw + PI * 0.5, 0), false, Color(0.45, 0.35, 0.25))
				elif k < 0.4:
					b.box(Vector3(0.5, 1.1, 0.45), p2 + Vector3(0, 0.55, 0), "paint", Vector3(0, yaw, 0), true, Color(0.15, 0.25, 0.55))
				elif k < 0.46:
					b.box(Vector3(0.45, 1.0, 0.4), p2 + Vector3(0, 0.5, 0), "paint", Vector3(0, yaw, 0), true, [Color(0.75, 0.6, 0.1), Color(0.6, 0.12, 0.1), Color(0.2, 0.4, 0.6)][rng.randi() % 3])
				elif k < 0.5:
					# dead tree in a sidewalk grate
					b.box(Vector3(1.2, 0.02, 1.2), p2 + Vector3(0, 0.13, 0), "rusty", Vector3.ZERO, false, Color(0.2, 0.18, 0.16))
					var lean := Vector3(rng.randf_range(-0.15, 0.15), 0, rng.randf_range(-0.15, 0.15))
					b.cyl(0.14, 4.5, p2 + Vector3(0, 2.25, 0), "bark", true, Color(0.35, 0.3, 0.27), 6, lean, 0.06)
					for kk in 4:
						var bd := Basis.from_euler(Vector3(rng.randf_range(0.6, 1.1), rng.randf() * TAU, 0)) * Vector3.UP
						b.cyl(0.04, 1.4, p2 + Vector3(0, 3.2 + kk * 0.3, 0) + bd * 0.7, "bark", false, Color(0.33, 0.3, 0.27), 4, Wasteland._along(bd), 0.015)
				elif k < 0.53:
					# parking meters
					for m in 3:
						var mp := p2 + d * (m * 2.4)
						b.box(Vector3(0.06, 1.1, 0.06), mp + Vector3(0, 0.55, 0), "metal", Vector3.ZERO, false, Color(0.3, 0.3, 0.3))
						b.box(Vector3(0.2, 0.3, 0.15), mp + Vector3(0, 1.2, 0), "metal", Vector3(0, yaw, 0.0 if rng.randf() < 0.7 else 0.5), false, Color(0.4, 0.42, 0.45))
				elif k < 0.55:
					_bus_stop(w, b, p2 - out * 0.6, yaw)
				elif k < 0.565:
					# phone booth
					b.box(Vector3(1.0, 2.3, 1.0), p2 + Vector3(0, 1.15, 0) - out * 0.5, "metal", Vector3(0, yaw, 0.05), true, Color(0.55, 0.12, 0.1))
				elif k < 0.6:
					# shopping cart
					b.box(Vector3(0.6, 0.5, 0.9), p2 + Vector3(0, 0.6, 0), "chain", Vector3(0, rng.randf() * PI, 0), false, Color(0.6, 0.6, 0.62))
				elif k < 0.66:
					# litter: newspapers, cardboard, a suitcase
					for s in rng.randi_range(2, 5):
						b.box(Vector3(rng.randf_range(0.3, 0.7), 0.02 if s % 2 == 0 else 0.3, rng.randf_range(0.3, 0.6)), p2 + Vector3(rng.randf_range(-1, 1), 0.02, rng.randf_range(-1, 1)), "plaster" if s % 2 == 0 else "wood", Vector3(0, rng.randf() * PI, 0), false, Color(0.82, 0.8, 0.72) if s % 2 == 0 else Color(0.6, 0.48, 0.32))
				elif k < 0.68:
					Wasteland._corpse(b, p2 - out * 1.0, rng.randf() * TAU)
				t += rng.randf_range(3.0, 7.0)
	# traffic lights at intersections (some knocked down) + stop signs
	var avs := AVES.duplicate()
	avs.append(0.0)
	var xss := XSTREETS.duplicate()
	xss.append(-80.0)
	for ax in avs:
		for zs in xss:
			if absf(ax) < 1.0 and zs > -150.0 and zs < -10.0:
				continue
			if absf(ax) < 60.0 and absf(zs + 80.0) < 1.0:
				continue
			if rng.randf() < 0.6:
				_traffic_light(b, Vector3(ax + STREET_HW + 0.8, 0.12, zs + STREET_HW + 0.8), -PI * 0.25 + PI, rng.randf() < 0.2)
			if rng.randf() < 0.5:
				_traffic_light(b, Vector3(ax - STREET_HW - 0.8, 0.12, zs - STREET_HW - 0.8), -PI * 0.25, rng.randf() < 0.2)
			if rng.randf() < 0.3:
				var sp := Vector3(ax - STREET_HW - 0.8, 0.12, zs + STREET_HW + 0.8)
				b.box(Vector3(0.07, 2.4, 0.07), sp + Vector3(0, 1.2, 0), "metal", Vector3.ZERO, false, Color(0.5, 0.5, 0.5))
				b.cyl(0.38, 0.04, sp + Vector3(0, 2.3, 0.05), "paint", false, Color(0.75, 0.1, 0.08), 8, Vector3(PI * 0.5, 0, 0))

static func _lamp(w: World, b: WorldBuilder, p: Vector3, yaw: float, fallen: bool, live: bool) -> void:
	var mt := Color(0.32, 0.33, 0.35)
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	if fallen:
		var d := Vector3(fwd.x, 0, fwd.z).rotated(Vector3.UP, rng.randf_range(-0.6, 0.6))
		b.cyl(0.11, 7.0, p + d * 3.5 + Vector3(0, 0.2, 0), "metal", true, mt, 6, Wasteland._along(d))
		b.box(Vector3(0.5, 0.2, 0.3), p + d * 7.0 + Vector3(0, 0.15, 0), "metal", Vector3(0, atan2(d.x, d.z), 0), false, mt)
		return
	b.cyl(0.11, 7.2, p + Vector3(0, 3.6, 0), "metal", true, mt, 6, Vector3(rng.randf_range(-0.03, 0.03), 0, rng.randf_range(-0.03, 0.03)))
	b.box(Vector3(0.12, 0.12, 1.8), p + Vector3(0, 7.15, 0) + fwd * 0.8, "metal", Vector3(0, yaw, 0), false, mt)
	b.box(Vector3(0.45, 0.14, 0.7), p + Vector3(0, 7.05, 0) + fwd * 1.6, "glow_yellow" if live else "metal", Vector3(0, yaw, 0), false, Color(0.25, 0.25, 0.27))
	if live:
		var l := b.light(p + Vector3(0, 6.6, 0) + fwd * 1.6, Color(1.0, 0.75, 0.45), 14.0, 1.6)
		w._flicker.append({"l": l, "base": 1.6})

static func _traffic_light(b: WorldBuilder, p: Vector3, yaw: float, down: bool) -> void:
	var mt := Color(0.28, 0.3, 0.28)
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	if down:
		b.cyl(0.12, 6.0, p + fwd * 3.0 + Vector3(0, 0.2, 0), "metal", true, mt, 6, Wasteland._along(fwd))
		b.box(Vector3(0.4, 1.1, 0.35), p + fwd * 6.2 + Vector3(0, 0.25, 0), "metal", Vector3(PI * 0.5, yaw, 0), false, Color(0.15, 0.15, 0.12))
		return
	b.cyl(0.13, 6.2, p + Vector3(0, 3.1, 0), "metal", true, mt, 6)
	b.box(Vector3(0.14, 0.14, 5.0), p + Vector3(0, 6.0, 0) + fwd * 2.5, "metal", Vector3(0, yaw, 0), false, mt)
	var hp := p + Vector3(0, 5.3, 0) + fwd * 4.6
	b.box(Vector3(0.4, 1.1, 0.35), hp, "metal", Vector3(0, yaw, rng.randf_range(-0.2, 0.2)), false, Color(0.15, 0.15, 0.12))
	b.box(Vector3(0.18, 0.18, 0.05), hp + Vector3(0, 0.33, 0) - fwd * 0.0, "glow_red" if rng.randf() < 0.2 else "metal", Vector3(0, yaw, 0), false, Color(0.25, 0.08, 0.06))

static func _bus_stop(w: World, b: WorldBuilder, p: Vector3, yaw: float) -> void:
	var mt := Color(0.3, 0.32, 0.35)
	var bas := Basis(Vector3.UP, yaw)
	b.box(Vector3(3.2, 0.08, 1.4), p + Vector3(0, 2.4, 0), "metal", Vector3(0, yaw, 0), true, mt)
	for s in [-1.5, 1.5]:
		b.box(Vector3(0.08, 2.4, 0.08), p + bas * Vector3(s, 1.2, -0.6), "metal", Vector3(0, yaw, 0), false, mt)
	b.box(Vector3(3.2, 1.8, 0.04), p + bas * Vector3(0, 1.3, -0.65), "glass_tint", Vector3(0, yaw, 0), false, Color(0.5, 0.6, 0.62))
	b.box(Vector3(2.4, 0.08, 0.45), p + bas * Vector3(0, 0.5, -0.35), "metal", Vector3(0, yaw, 0), true, mt)
	b.box(Vector3(0.9, 1.6, 0.05), p + bas * Vector3(1.6, 1.4, 0), "paint", Vector3(0, yaw + PI * 0.5, 0), false, Color(0.75, 0.7, 0.55))

# ============================================================ wrecks
static func _wrecks(w: World, b: WorldBuilder) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 31337
	# cars along every street, nose to tail in places
	for i in 70:
		var p := _street_point()
		if _near_freeway_ramp(p):
			continue
		var along_z := false
		for ax in AVES:
			if absf(p.x - ax) < 6.0:
				along_z = true
		var yaw := (0.0 if along_z else PI * 0.5) + (PI if rng.randf() < 0.5 else 0.0) + rng.randf_range(-0.35, 0.35)
		w.car_wreck(p, yaw, r, 5, rng.randf() < 0.2)
	# pileups at a few intersections
	for c in [Vector3(-100, 0, 25), Vector3(50, 0, -20), Vector3(-50, 0, -140), Vector3(100, 0, -190), Vector3(150, 0, -80)]:
		for k in rng.randi_range(3, 5):
			w.car_wreck(c + Vector3(rng.randf_range(-5, 5), 0, rng.randf_range(-5, 5)), rng.randf() * TAU, r, 5, rng.randf() < 0.35)
		b.box(Vector3(3.0, 0.9, 0.6), c + Vector3(6.5, 0.45, 2.0), "concrete", Vector3(0, rng.randf() * PI, 0), true, Color(0.75, 0.74, 0.7))
	# buses
	for bp in [[Vector3(-50, 0, 8), 0.15], [Vector3(100, 0, -60), -0.1], [Vector3(-150, 0, -110), 0.3], [Vector3(0, 0, -215), 1.4]]:
		var pos: Vector3 = bp[0]
		var yaw: float = bp[1]
		b.box(Vector3(2.6, 2.4, 11.0), pos + Vector3(0, 1.6, 0), "rusty", Vector3(0, yaw, 0.04), true, Color(0.75, 0.6, 0.25))
		b.box(Vector3(2.65, 0.9, 10.0), pos + Vector3(0, 2.2, 0), "windows", Vector3(0, yaw, 0.04), false, Color(0.3, 0.35, 0.4))
		w.container("crate", pos + Basis(Vector3.UP, yaw) * Vector3(2.0, 0, 0), yaw)
	# taxis and police cruisers
	for i in 8:
		var p2 := _street_point()
		if _near_freeway_ramp(p2):
			continue
		var yaw2 := rng.randf() * TAU
		w.car_wreck(p2, yaw2, r, 5)
		var police := i % 3 == 0
		b.box(Vector3(1.0 if police else 0.6, 0.18, 0.3), p2 + Vector3(0, 1.55, 0), ("neon_blue" if police else "paint"), Vector3(0, yaw2 + PI * 0.5, 0), false, Color(0.85, 0.75, 0.1))
	# military checkpoint on the north avenue + barricades
	var cp := Vector3(0, 0.12, 48)
	for k in 7:
		if k == 3:
			continue
		b.box(Vector3(3.0, 0.9, 0.6), cp + Vector3(-9 + k * 3.0 + (1.0 if k > 3 else -1.0), 0.45, 0), "concrete", Vector3(0, rng.randf_range(-0.1, 0.1), 0), true, Color(0.72, 0.71, 0.67))
	for k in 10:
		b.box(Vector3(0.75, 0.36, 0.42), cp + Vector3(-11 + (k % 5) * 0.75, 0.18 + (k / 5) * 0.36, 1.2), "sandbag", Vector3.ZERO, true, Color(0.8, 0.76, 0.62))
	b.box(Vector3(2.4, 1.6, 4.6), cp + Vector3(7.0, 1.0, 2.5), "rusty", Vector3(0, 0.3, 0), true, Color(0.25, 0.28, 0.2))
	b.box(Vector3(1.8, 0.7, 1.8), cp + Vector3(7.0, 2.1, 2.3), "rusty", Vector3(0, 0.3, 0), false, Color(0.22, 0.25, 0.18))
	Wasteland._sign(b, cp + Vector3(0, 1.6, -0.35), PI, "QUARANTINE ZONE")
	w.container("military", cp + Vector3(-9.0, 0, 2.0), 0.0)
	for p3 in [Vector3(-100, 0.12, -20), Vector3(50, 0.12, -140), Vector3(-150, 0.12, -190), Vector3(100, 0.12, 25)]:
		Wasteland._barricade(b, p3 + Vector3(0, 0, 3), rng.randf() * PI)
		w.burning_barrel(p3 + Vector3(4, 0, -3))

static func _near_freeway_ramp(p: Vector3) -> bool:
	return absf(p.z - FREEWAY_Z) < 10.0 and (p.x < -170.0 or (p.x > 2.0 and p.x < 34.0) or p.x > 132.0)

# ============================================================ empty lots
static func _rubble_lots(w: World, b: WorldBuilder) -> void:
	# the blocks with nothing standing: a collapsed building you can climb, burnt cars
	for c in [Vector3(-125, 0, -215), Vector3(-25, 0, -215), Vector3(125, 0, -215)]:
		var r := RandomNumberGenerator.new()
		r.seed = int(c.x)
		# a stepped rubble mound with the stump of two floors
		for k in 22:
			var p: Vector3 = c + Vector3(rng.randf_range(-12, 12), 0, rng.randf_range(-10, 10))
			var hgt: float = rng.randf_range(0.6, 2.4) * (1.0 - p.distance_to(c) / 18.0) * 2.0
			b.box(Vector3(rng.randf_range(2, 5), maxf(0.4, hgt), rng.randf_range(2, 4)), p + Vector3(0, maxf(0.2, hgt * 0.5), 0), "concrete", Vector3(rng.randf_range(-0.2, 0.2), rng.randf() * PI, rng.randf_range(-0.2, 0.2)), true, Color(0.58, 0.56, 0.52))
		for k in 3:
			var cp: Vector3 = c + Vector3(-10 + k * 9.0, 0, 9.0)
			b.box(Vector3(0.6, 8.0 - k * 2.0, 0.6), cp + Vector3(0, 4.0 - k, 0), "concrete", Vector3.ZERO, true, Color(0.6, 0.58, 0.55))
		b.box(Vector3(10.0, 0.3, 6.0), c + Vector3(-5, 4.0, 7.0), "concrete", Vector3(0.0, 0.0, 0.18), true, Color(0.55, 0.54, 0.5))
		for k in 6:
			b.box(Vector3(0.04, rng.randf_range(1.0, 2.5), 0.04), c + Vector3(rng.randf_range(-6, 4), 4.5, rng.randf_range(4, 10)), "rusty", Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6)), false, Color(0.4, 0.3, 0.22))
		w.car_wreck(c + Vector3(8, 0, -6), rng.randf() * TAU, r, 4, true)
		w.container("crate", c + Vector3(-4, 4.2, 6.5), 0.4)
		Wasteland._corpse(b, c + Vector3(3, 0.1, -8), rng.randf() * TAU)

# ============================================================ residents on the streets
static func _street_residents(w: World) -> void:
	for i in 26:
		var p := _street_point()
		if _near_freeway_ramp(p):
			continue
		var k := "walker"
		if i % 5 == 0:
			k = "runner"
		if i == 13:
			k = "screamer"
		if i == 21:
			k = "bloater"
		w.spawn_monster(k, p + Vector3(0, 0.4, 0), 5)
