class_name Buildings
extends RefCounted
# Explorable multi-storey buildings. Every building is generated floor by floor from a
# shared skeleton so the shafts line up through the whole height:
#   - a switchback stair core at the -X end (two lanes, landings at both ends)
#   - an abandoned elevator shaft beside it (pried doors, a service ladder, the car
#     either crushed at the bottom or jammed between floors with loot inside)
#   - a central corridor with rooms on both sides, furnished per building style
#   - an AC duct along the corridor ceiling you can crawl through (crouch), with
#     drop grates over the corridor, ending in a vertical vent shaft at the +X end
#     whose hidden ladder links every floor's duct and the roof
#   - window bays that are intact glass (shoot / melee / sprint through), already
#     smashed, or boarded up (break the boards)
#   - hidden loot on every floor (duct dead ends, boarded rooms, closets, the lift car)
# Tall towers stay explorable for their lower floors; above that the stair is choked
# with rubble and the facade continues as a sealed shell.
# Coordinates inside a building are local: centre at the origin, ground at y = 0,
# X along the long side. Ctx.T maps local -> world.

const FH := 4.2            # floor-to-floor height
const SLAB := 0.3
const GROUND := 0.12       # ground-floor top (one curb above the street)
const EXT := 0.35          # exterior wall thickness
const PART := 0.14         # partition thickness
const CORR := 1.4          # corridor half width
const CORE_L := 12.2       # stair core length along X
const LANE := 2.0          # stair lane width
const RAMP0 := 2.4         # landing length (ramp starts this far into the core)
const RAMP_L := 7.4
const SILL := 0.9
const HEAD := 2.9
const DOOR_W := 2.0
const DOOR_H := 2.4
const DUCT_Y := 2.45       # duct floor above floor level -> 1.45 m crawl height
const DUCT_HW := 0.8
const VENT := 1.7          # vent shaft size
const LIFT_W := 2.6
const LIFT_Z0 := -4.0

static var rng := RandomNumberGenerator.new()
static var drng := RandomNumberGenerator.new()   # cosmetic detail only, so layout rolls never shift

class Ctx:
	var w: World
	var b: WorldBuilder
	var T: Transform3D
	var yaw := 0.0
	var spec: Dictionary
	var W := 20.0
	var D := 16.0
	var hw := 10.0
	var hd := 8.0
	var ix0 := 0.0
	var ix1 := 0.0
	var iz0 := 0.0
	var iz1 := 0.0
	var cx0 := 0.0
	var cx1 := 0.0
	var xv0 := 0.0
	var floors := 3
	var roof := true          # roof reachable (stairs continue up)
	var style := "office"
	var lvl := 5
	var facade := "brick"
	var ftint := Color(1, 1, 1)
	var wall_key := "plaster"
	var wall_tint := Color(0.8, 0.78, 0.72)
	var ceil_key := "ceiling"
	var holes: Array = []     # per slab index: extra collapse holes [Rect2]
	var lift_car := 0         # floor index the jammed car hangs below; 0 = crushed at the bottom
	var lift_open: Array = []
	var bays := {}            # "face|j" -> Array of bay dicts
	var fire_escape := ""
	var fe_a := 0.0
	var portals: Array = []
	var roof_gaps: Array = []
	var info := {}

# ============================================================ helpers
static func fy(j: int) -> float:
	return GROUND + j * FH

static func _wp(c: Ctx, p: Vector3) -> Vector3:
	return c.T * p

static func _box(c: Ctx, size: Vector3, p: Vector3, key: String, tint := Color(1, 1, 1), collide := true, rot := Vector3.ZERO) -> void:
	var xf := c.T * Transform3D(Basis.from_euler(rot), p)
	c.b.add_box_mesh(size, xf, key, tint)
	if collide:
		c.b.add_box_col(size, xf)

static func _cyl(c: Ctx, r: float, h: float, p: Vector3, key: String, tint := Color(1, 1, 1), collide := false, segs := 8, rot := Vector3.ZERO) -> void:
	var e := (Basis(Vector3.UP, c.yaw) * Basis.from_euler(rot)).get_euler()
	c.b.cyl(r, h, c.T * p, key, collide, tint, segs, e)

static func _brk(c: Ctx, kind: String, size: Vector3, p: Vector3, key: String, tint := Color(1, 1, 1)) -> void:
	c.b.breakable(kind, size, c.T * Transform3D(Basis(), p), key, tint)

static func _cont(c: Ctx, kind: String, p: Vector3, yaw := 0.0, bonus := 0) -> void:
	c.w.container(kind, c.T * p, yaw + c.yaw, "", c.lvl + bonus)

static func _mon(c: Ctx, kind: String, p: Vector3, leash := 9.0, extra := {}) -> void:
	var o := {"leash": leash}
	o.merge(extra)
	c.w.spawn_lazy(kind, c.T * (p + Vector3(0, 0.3, 0)), c.lvl, o)

static func _ladder(c: Ctx, box: AABB, vent := false) -> void:
	c.w.add_ladder(c.T * box, vent)

static func _light(c: Ctx, p: Vector3, col: Color, rng_m := 9.0, energy := 0.9, flicker := false) -> void:
	var l := c.b.light(c.T * p, col, rng_m, energy)
	if flicker:
		c.w._flicker.append({"l": l, "base": energy})

static func _label(c: Ctx, text: String, p: Vector3, yaw: float, col: Color, size := 64, vis := 40.0) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.outline_size = 0
	l.modulate = col
	# paint, not neon: lit by the scene, so it fades into the dark at night
	l.shaded = true
	l.double_sided = false
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.visibility_range_end = vis
	l.position = c.T * p
	l.rotation.y = yaw + c.yaw
	c.b.root.add_child(l)

# A wall running along X (axis "x", fixed z) or along Z (axis "z", fixed x).
# holes: [[a0, a1, y0, y1], ...] in local coordinates along the wall / above `y`.
static func _wall(c: Ctx, axis: String, a0: float, a1: float, fixed: float, y: float, h: float, t: float, key: String, tint: Color, holes: Array = [], collide := true) -> void:
	var hs := holes.duplicate()
	hs.sort_custom(func(p, q): return p[0] < q[0])
	var cur := a0
	for ho in hs:
		var s: float = clampf(ho[0], a0, a1)
		var e: float = clampf(ho[1], a0, a1)
		if e <= s:
			continue
		if s > cur:
			_wall_piece(c, axis, cur, s, fixed, y, 0.0, h, t, key, tint, collide)
		if ho[2] > 0.0:
			_wall_piece(c, axis, s, e, fixed, y, 0.0, ho[2], t, key, tint, collide)
		if ho[3] < h:
			_wall_piece(c, axis, s, e, fixed, y, ho[3], h, t, key, tint, collide)
		cur = maxf(cur, e)
	if cur < a1:
		_wall_piece(c, axis, cur, a1, fixed, y, 0.0, h, t, key, tint, collide)

static func _wall_piece(c: Ctx, axis: String, s: float, e: float, fixed: float, y: float, y0: float, y1: float, t: float, key: String, tint: Color, collide: bool) -> void:
	if e - s < 0.02 or y1 - y0 < 0.02:
		return
	var mid := (s + e) * 0.5
	var ym := y + (y0 + y1) * 0.5
	if axis == "x":
		_box(c, Vector3(e - s, y1 - y0, t), Vector3(mid, ym, fixed), key, tint, collide)
	else:
		_box(c, Vector3(t, y1 - y0, e - s), Vector3(fixed, ym, mid), key, tint, collide)

# Rect minus holes -> list of rects (sweep over the X breakpoints).
static func _rects_minus(r: Rect2, holes: Array) -> Array:
	var xs := [r.position.x, r.end.x]
	var hs: Array = []
	for ho in holes:
		var hr: Rect2 = ho
		hr = hr.intersection(r)
		if hr.size.x <= 0.01 or hr.size.y <= 0.01:
			continue
		hs.append(hr)
		xs.append(hr.position.x)
		xs.append(hr.end.x)
	xs.sort()
	var out: Array = []
	for i in xs.size() - 1:
		var xa: float = xs[i]
		var xb: float = xs[i + 1]
		if xb - xa < 0.01:
			continue
		var cov: Array = []
		for hr in hs:
			if hr.position.x <= xa + 0.001 and hr.end.x >= xb - 0.001:
				cov.append([hr.position.y, hr.end.y])
		cov.sort_custom(func(p, q): return p[0] < q[0])
		var zc := r.position.y
		for iv in cov:
			if iv[0] > zc + 0.01:
				out.append(Rect2(xa, zc, xb - xa, iv[0] - zc))
			zc = maxf(zc, iv[1])
		if r.end.y > zc + 0.01:
			out.append(Rect2(xa, zc, xb - xa, r.end.y - zc))
	return out

static func _slab_rects(c: Ctx, rects: Array, y_top: float, thick: float, key: String, tint: Color, collide := true) -> void:
	for rr in rects:
		var r: Rect2 = rr
		_box(c, Vector3(r.size.x, thick, r.size.y), Vector3(r.get_center().x, y_top - thick * 0.5, r.get_center().y), key, tint, collide)

# ============================================================ entry point
# spec keys: pos (Vector3), w, d, yaw, floors, shell (extra sealed height, 0 = roof
# access), style, facade, facade_tint, name, sign_col, fire_escape ("+z"/"-z"),
# fe_a, portals [{side, a, floor}], roof_gaps [{side, a, w}], lean, seed, roof_props
static func make(w: World, b: WorldBuilder, spec: Dictionary) -> Dictionary:
	var c := Ctx.new()
	c.w = w
	c.b = b
	c.spec = spec
	var pos: Vector3 = spec.pos
	rng.seed = int(spec.get("seed", int(pos.x * 131.0 + pos.z * 17.0) + 7))
	drng.seed = rng.seed ^ 0x5bd1
	c.yaw = float(spec.get("yaw", 0.0))
	c.W = maxf(20.0, float(spec.get("w", 24.0)))
	c.D = maxf(15.0, float(spec.get("d", 16.0)))
	c.hw = c.W * 0.5
	c.hd = c.D * 0.5
	c.ix0 = -c.hw + EXT
	c.ix1 = c.hw - EXT
	c.iz0 = -c.hd + EXT
	c.iz1 = c.hd - EXT
	c.cx0 = c.ix0
	c.cx1 = c.ix0 + CORE_L
	c.xv0 = c.ix1 - VENT
	c.floors = maxi(1, int(spec.get("floors", 3)))
	c.roof = float(spec.get("shell", 0.0)) <= 0.0
	c.style = String(spec.get("style", "office"))
	c.facade = String(spec.get("facade", "brick"))
	c.ftint = spec.get("facade_tint", Color(0.8, 0.76, 0.7))
	c.fire_escape = String(spec.get("fire_escape", ""))
	c.fe_a = float(spec.get("fe_a", c.cx1 + 3.0))
	c.portals = spec.get("portals", [])
	c.roof_gaps = spec.get("roof_gaps", []).duplicate()
	var y0 := w.height(pos.x, pos.z)
	c.T = Transform3D(Basis(Vector3.UP, c.yaw), Vector3(pos.x, y0, pos.z))
	c.lvl = w.zone_level(pos)
	_style_setup(c)
	# per-building randomness that must agree across floors
	c.lift_car = rng.randi_range(1, maxi(1, c.floors - 2)) if c.floors >= 3 and rng.randf() < 0.6 else 0
	for j in c.floors + 1:
		c.lift_open.append(rng.randf() < 0.72 or j == c.lift_car + 1)
		var hl: Array = []
		if j >= 1 and j < c.floors and rng.randf() < 0.22:
			# a collapsed patch of floor somewhere in the rooms
			var hx := rng.randf_range(c.cx1 + 2.0, c.ix1 - 4.0)
			var hz := rng.randf_range(CORR + 1.0, c.iz1 - 3.2) * (1.0 if rng.randf() < 0.5 else -1.0)
			hl.append(Rect2(hx, hz if hz > 0.0 else hz - 2.2, 2.4, 2.2))
		c.holes.append(hl)
	if c.lift_car > 0:
		c.lift_open[c.lift_car] = false
	if c.lift_car == 0:
		c.lift_open[0] = false
	if c.fire_escape != "" and c.roof:
		c.roof_gaps.append({"side": c.fire_escape, "a": c.fe_a + 1.55, "w": 1.3})
	# ---- build
	_ground(c)
	for j in c.floors:
		_floor(c, j)
	c.b.interior = true
	_stairs(c)
	_lift(c)
	_vent_shaft(c)
	c.b.interior = false
	if c.roof:
		_roof(c)
	else:
		_shell(c)
	if c.fire_escape != "":
		_fire_escape(c)
	_exterior(c)
	c.b.interior = false
	c.info["T"] = c.T
	c.info["roof_y"] = y0 + fy(c.floors)
	c.info["top_y"] = y0 + fy(c.floors) + float(spec.get("shell", 0.0))
	return c.info

# World-space floor-level point on an exterior face (for skybridges / planks).
static func portal_point(w: World, spec: Dictionary, side: String, a: float, floor_j: int) -> Vector3:
	var pos: Vector3 = spec.pos
	var y0 := w.height(pos.x, pos.z)
	var T := Transform3D(Basis(Vector3.UP, float(spec.get("yaw", 0.0))), Vector3(pos.x, y0, pos.z))
	var hw := maxf(20.0, float(spec.get("w", 24.0))) * 0.5
	var hd := maxf(15.0, float(spec.get("d", 16.0))) * 0.5
	var p := Vector3.ZERO
	match side:
		"+z": p = Vector3(a, fy(floor_j), hd)
		"-z": p = Vector3(a, fy(floor_j), -hd)
		"+x": p = Vector3(hw, fy(floor_j), a)
		_: p = Vector3(-hw, fy(floor_j), a)
	return T * p

static func _style_setup(c: Ctx) -> void:
	match c.style:
		"apartment":
			c.wall_key = "wallpaper"
			c.wall_tint = Color.from_hsv(rng.randf_range(0.05, 0.15), 0.25, rng.randf_range(0.7, 0.85))
			c.ceil_key = "plaster"
		"hotel":
			c.wall_key = "wallpaper"
			c.wall_tint = Color.from_hsv(rng.randf_range(0.95, 1.05), 0.3, 0.72)
		"hospital":
			c.wall_key = "tile"
			c.wall_tint = Color(0.78, 0.86, 0.84)
		"police":
			c.wall_key = "plaster"
			c.wall_tint = Color(0.62, 0.66, 0.7)
			c.ceil_key = "concrete"
		"shop":
			c.wall_key = "plaster"
			c.wall_tint = Color(0.82, 0.8, 0.74)
		_:
			c.wall_key = "plaster"
			c.wall_tint = Color(0.78, 0.78, 0.76)

# ============================================================ floors
static func _stair_hole(j: int) -> Rect2:
	# slab j is cut over the lane of the ramp that arrives at it (ramp j-1)
	var lane := (j - 1) % 2
	return Rect2(0, CORR + lane * LANE, RAMP_L, LANE)

static func _slab_holes(c: Ctx, j: int) -> Array:
	var hs: Array = []
	var top_ramp := c.floors if c.roof else c.floors - 1
	if j >= 1 and j <= top_ramp:
		var sh := _stair_hole(j)
		sh.position.x = c.cx0 + RAMP0
		hs.append(sh)
	if j >= 1 and j < c.floors:
		hs.append(Rect2(c.cx0, LIFT_Z0, LIFT_W, -CORR - LIFT_Z0))
	if j >= 1 and (j < c.floors or c.roof):
		hs.append(Rect2(c.xv0, -VENT * 0.5, VENT, VENT))
	if j < c.holes.size():
		hs.append_array(c.holes[j])
	return hs

static func _ground(c: Ctx) -> void:
	# raised ground slab, a skirt down into the terrain so slopes never show a gap
	_box(c, Vector3(c.W, 0.6, c.D), Vector3(0, GROUND - 0.3, 0), "concrete", Color(0.55, 0.54, 0.52))
	_box(c, Vector3(c.W + 0.2, 2.0, c.D + 0.2), Vector3(0, -1.1, 0), c.facade, c.ftint.darkened(0.25), false)

static func _floor(c: Ctx, j: int) -> void:
	var y := fy(j)
	var hgt := FH - SLAB
	# --- structure: slab (j >= 1; the ground slab is built separately) + ceiling below it
	c.b.interior = false
	if j >= 1:
		var rects := _rects_minus(Rect2(-c.hw, -c.hd, c.W, c.D), _slab_holes(c, j))
		_slab_rects(c, rects, y - 0.02, SLAB - 0.02, "concrete", Color(0.58, 0.57, 0.55))
	c.b.interior = true
	# ceiling of this floor (underside of the slab above)
	var above := _rects_minus(Rect2(c.ix0, c.iz0, c.ix1 - c.ix0, c.iz1 - c.iz0), _slab_holes(c, j + 1))
	_slab_rects(c, above, y + hgt + 0.0, 0.03, c.ceil_key, Color(0.85, 0.84, 0.8) if c.ceil_key != "concrete" else Color(0.5, 0.5, 0.5), false)
	# --- layout
	var rooms := _layout(c, j)
	var holes := _slab_holes(c, j) if j >= 1 else []
	# corridor + core floors
	var corr_key := "terrazzo" if c.style in ["office", "hotel"] else ("linoleum" if c.style in ["hospital", "police"] else "concrete")
	var corr_t := Color(0.8, 0.78, 0.74) if corr_key != "concrete" else Color(0.55, 0.54, 0.52)
	_slab_rects(c, _rects_minus(Rect2(c.cx1, -CORR, c.ix1 - c.cx1, CORR * 2.0), holes), y + 0.015, 0.035, corr_key, corr_t, false)
	_slab_rects(c, _rects_minus(Rect2(c.cx0, -CORR, CORE_L, CORR * 2.0), holes), y + 0.015, 0.035, corr_key, corr_t, false)
	for rm in rooms:
		_slab_rects(c, _rects_minus(rm.rect, holes), y + 0.015, 0.035, _floor_key(rm.type), _floor_tint(c, rm.type), false)
		_furnish(c, rm, j)
	_core_walls(c, j)
	_duct(c, j)
	c.b.interior = false
	_ext_walls(c, j)
	c.b.interior = true
	_floor_dressing(c, j, rooms)
	_floor_population(c, j, rooms)
	# debris under collapse holes in the slab above
	if j + 1 < c.holes.size():
		for hr in c.holes[j + 1]:
			var r: Rect2 = hr
			for k in 7:
				var p := Vector3(r.get_center().x + rng.randf_range(-1.6, 1.6), y + 0.2, r.get_center().y + rng.randf_range(-1.6, 1.6))
				_box(c, Vector3(rng.randf_range(0.4, 1.4), rng.randf_range(0.2, 0.6), rng.randf_range(0.4, 1.2)), p, "concrete", Color(0.55, 0.54, 0.5), k < 2, Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * PI, rng.randf_range(-0.4, 0.4)))
			# hanging rebar from the broken edge
			for k in 5:
				var e := Vector3(r.position.x + rng.randf() * r.size.x, y + hgt, r.position.y + (0.0 if k % 2 == 0 else r.size.y))
				_box(c, Vector3(0.03, rng.randf_range(0.6, 1.4), 0.03), e + Vector3(0, -0.5, 0), "rusty", Color(0.4, 0.3, 0.22), false, Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.5, 0.5)))

static func _floor_key(t: String) -> String:
	match t:
		"office", "meeting", "hotelroom", "bedroom", "living", "bullpen":
			return "carpet"
		"kitchen", "breakroom", "ward", "exam", "pharmacy", "morgue", "cells", "armory", "evidence":
			return "linoleum"
		"restroom", "bath":
			return "tile"
		"lobby", "store":
			return "terrazzo"
		"study", "dining":
			return "parquet"
	return "concrete"

static func _floor_tint(c: Ctx, t: String) -> Color:
	match _floor_key(t):
		"carpet":
			var hues := [0.02, 0.58, 0.32, 0.08, 0.95]
			return Color.from_hsv(hues[(int(c.spec.get("seed", 3)) + t.length()) % hues.size()], 0.32, 0.55)
		"linoleum":
			return Color(0.78, 0.8, 0.74) if c.style != "police" else Color(0.66, 0.68, 0.72)
		"parquet":
			return Color(0.95, 0.9, 0.85)
		"tile":
			return Color(0.85, 0.88, 0.88)
	return Color(0.62, 0.6, 0.58)

# Splits the floor into rooms: the +z and -z sides of the corridor beyond the core,
# plus the utility room / janitor closet / back closet inside the core zone.
static func _layout(c: Ctx, j: int) -> Array:
	var rooms: Array = []
	var y := fy(j)
	var hgt := FH - SLAB
	for side in [1.0, -1.0]:
		var xs: Array = [c.cx1]
		while xs.back() + 4.5 < c.ix1:
			var wd := rng.randf_range(4.5, 7.5)
			if c.ix1 - (xs.back() + wd) < 4.0:
				wd = c.ix1 - xs.back()
			xs.append(minf(xs.back() + wd, c.ix1))
		if xs.back() < c.ix1:
			xs[xs.size() - 1] = c.ix1
		var doors: Array = []
		var lobby_x := (c.cx1 + c.ix1) * 0.5
		for i in xs.size() - 1:
			var xa: float = xs[i]
			var xb: float = xs[i + 1]
			var rect := Rect2(xa, CORR, xb - xa, c.iz1 - CORR) if side > 0.0 else Rect2(xa, c.iz0, xb - xa, -CORR - c.iz0)
			var t := _room_type(c, j, side, i)
			var is_lobby: bool = j == 0 and side > 0.0 and xa <= lobby_x and xb >= lobby_x
			if is_lobby:
				t = "lobby"
			var boarded: bool = not is_lobby and rng.randf() < 0.14
			var rm := {"rect": rect, "type": t, "side": side, "boarded": boarded, "lobby": is_lobby}
			rooms.append(rm)
			# door from the corridor
			var dw := 3.0 if is_lobby else DOOR_W
			var dc := clampf(rng.randf_range(xa + 1.2, xb - 1.2), xa + dw * 0.5 + 0.2, xb - dw * 0.5 - 0.2)
			rm["door"] = dc
			doors.append([dc - dw * 0.5, dc + dw * 0.5, 0.0, DOOR_H])
			var zf: float = CORR * side
			if boarded:
				_brk(c, "boards", Vector3(dw, DOOR_H, 0.08), Vector3(dc, y + DOOR_H * 0.5, zf), "wood", Color(0.55, 0.45, 0.33))
				_label(c, ["KEEP OUT", "DEAD INSIDE", "DO NOT OPEN", "X"][rng.randi() % 4], Vector3(dc, y + 1.7, zf + side * -0.06), 0.0 if side < 0.0 else PI, Color(0.5, 0.05, 0.03), 48, 18.0)
			elif not is_lobby and rng.randf() < 0.55:
				# the door itself, hanging open
				var hinge := Vector3(dc - dw * 0.5, y + 1.05, zf + side * 0.08)
				var ang: float = rng.randf_range(1.0, 1.9) * side
				var dp := hinge + Basis(Vector3.UP, -ang) * Vector3(dw * 0.47, 0, 0)
				_box(c, Vector3(dw * 0.92, 2.1, 0.05), dp, "wood", Color(0.5, 0.42, 0.34), false, Vector3(0, -ang, 0))
			# partition to the next room
			if i < xs.size() - 2:
				var pz0 := CORR if side > 0.0 else c.iz0
				var pz1 := c.iz1 if side > 0.0 else -CORR
				var r := rng.randf()
				if r < 0.18 and not boarded:
					pass   # knocked-through, open plan
				else:
					var ph: Array = []
					if r < 0.45 and not boarded and not rooms[rooms.size() - 1].boarded:
						var zc := (pz0 + pz1) * 0.5
						ph.append([zc - DOOR_W * 0.5, zc + DOOR_W * 0.5, 0.0, DOOR_H])
					_wall(c, "z", pz0, pz1, xb, y, hgt, PART, c.wall_key, c.wall_tint, ph)
		_wall(c, "x", c.cx1, c.ix1, CORR * side, y, hgt, PART, c.wall_key, c.wall_tint.darkened(0.05), doors)
	# core zone rooms (-z side): utility room, janitor closet behind the lift
	rooms.append({"rect": Rect2(c.cx0 + LIFT_W, c.iz0, CORE_L - LIFT_W, -CORR - c.iz0), "type": "utility", "side": -1.0, "boarded": false, "lobby": false, "door": c.cx0 + 6.8})
	if LIFT_Z0 - c.iz0 >= 1.6:
		rooms.append({"rect": Rect2(c.cx0, c.iz0, LIFT_W, LIFT_Z0 - c.iz0), "type": "closet", "side": -1.0, "boarded": false, "lobby": false, "door": 0.0})
	if c.iz1 - (CORR + LANE * 2.0) >= 1.4:
		rooms.append({"rect": Rect2(c.cx0, CORR + LANE * 2.0, CORE_L, c.iz1 - CORR - LANE * 2.0), "type": "closet", "side": 1.0, "boarded": false, "lobby": false, "door": 0.0})
	return rooms

static func _room_type(c: Ctx, j: int, side: float, i: int) -> String:
	var pick: Array = []
	match c.style:
		"office": pick = ["office", "office", "office", "meeting", "breakroom", "storage", "restroom"]
		"apartment": pick = ["living", "bedroom", "kitchen", "bedroom", "bath", "dining"]
		"hotel": pick = ["hotelroom", "hotelroom", "hotelroom", "hotelroom", "storage", "bath"]
		"hospital":
			pick = ["ward", "ward", "exam", "pharmacy", "storage"] if j > 0 else ["exam", "pharmacy", "ward", "morgue"]
		"police":
			pick = ["bullpen", "bullpen", "cells", "evidence"] if j == 0 else ["bullpen", "armory", "evidence", "office"]
		"shop":
			pick = ["store", "store", "storage"] if j == 0 else ["living", "bedroom", "kitchen", "storage"]
		_: pick = ["office", "storage"]
	return pick[rng.randi() % pick.size()]

# ============================================================ walls
static func _core_walls(c: Ctx, j: int) -> void:
	var y := fy(j)
	var hgt := FH - SLAB
	var ct := Color(0.6, 0.6, 0.58)
	# stair core (+z side of the corridor)
	var l1 := [c.cx0 + 0.1, c.cx0 + RAMP0 - 0.1, 0.0, DOOR_H]
	var l2 := [c.cx0 + RAMP0 + RAMP_L + 0.1, c.cx1 - 0.1, 0.0, DOOR_H]
	_wall(c, "x", c.cx0, c.cx1, CORR, y, hgt, 0.2, "concrete", ct, [l1, l2])
	var zb := CORR + LANE * 2.0
	if c.iz1 - zb > 0.5:
		_wall(c, "x", c.cx0, c.cx1, zb, y, hgt, 0.2, "concrete", ct, [l2])
	_wall(c, "z", CORR, c.iz1, c.cx1, y, hgt, 0.2, "concrete", ct)
	# lane divider + railing at the open end of the stair hole
	_box(c, Vector3(RAMP_L, hgt, 0.12), Vector3(c.cx0 + RAMP0 + RAMP_L * 0.5, y + hgt * 0.5, CORR + LANE), "concrete", ct)
	if j >= 1:
		var lane := (j - 1) % 2
		var rx := c.cx0 + RAMP0 if lane == 0 else c.cx0 + RAMP0 + RAMP_L
		_box(c, Vector3(0.08, 1.05, LANE), Vector3(rx, y + 0.52, CORR + lane * LANE + LANE * 0.5), "metal", Color(0.3, 0.3, 0.32))
	var stair_sign := Color(0.9, 0.85, 0.7)
	_label(c, "%d" % (j + 1), Vector3(c.cx0 + RAMP0 * 0.5, y + 2.2, CORR - 0.11), PI, stair_sign, 90, 25.0)
	# lift shaft + doors on the corridor side
	var lift_door := [c.cx0 + 0.6, c.cx0 + 2.0, 0.0, 2.3]
	var util_door := [c.cx0 + 6.0, c.cx0 + 8.0, 0.0, DOOR_H]
	_wall(c, "x", c.cx0, c.cx1, -CORR, y, hgt, 0.2, "concrete", ct, [lift_door, util_door])
	_wall(c, "z", LIFT_Z0, -CORR, c.cx0 + LIFT_W, y, hgt, 0.2, "concrete", ct)
	_wall(c, "x", c.cx0, c.cx0 + LIFT_W, LIFT_Z0, y, hgt, 0.2, "concrete", ct)
	if not c.lift_open[j]:
		# closed (or jammed) doors, dented
		for s in [-1.0, 1.0]:
			_box(c, Vector3(0.68, 2.3, 0.06), Vector3(c.cx0 + 1.3 + s * 0.35, y + 1.15, -CORR - 0.02), "metal", Color(0.55, 0.56, 0.58), true, Vector3(0, 0, s * rng.randf_range(0.0, 0.03)))
	else:
		for s in [-1.0, 1.0]:
			_box(c, Vector3(0.12, 2.3, 0.06), Vector3(c.cx0 + 1.3 + s * 0.78, y + 1.15, -CORR - 0.14), "metal", Color(0.55, 0.56, 0.58), false)
		_label(c, ["DANGER - NO CAR", "SHAFT", "OUT OF ORDER"][rng.randi() % 3], Vector3(c.cx0 + 1.3, y + 2.55, -CORR + 0.11), 0.0, Color(0.85, 0.7, 0.1), 40, 18.0)
	# janitor closet door (from the utility room) and the far wall of the core zone
	if LIFT_Z0 - c.iz0 >= 1.6:
		var zc := (c.iz0 + LIFT_Z0) * 0.5
		_wall(c, "z", c.iz0, LIFT_Z0, c.cx0 + LIFT_W, y, hgt, PART, c.wall_key, c.wall_tint, [[zc - 0.7, zc + 0.7, 0.0, DOOR_H]])
	_wall(c, "z", c.iz0, -CORR, c.cx1, y, hgt, 0.2, "concrete", ct)

static func _duct(c: Ctx, j: int) -> void:
	var y := fy(j)
	var x0 := c.cx1 + 0.12
	var x1 := c.xv0
	var top := y + FH - SLAB
	var dy := y + DUCT_Y
	var mt := Color(0.62, 0.64, 0.66)
	var g1 := x0 + (x1 - x0) * 0.38
	var g2 := x0 + (x1 - x0) * 0.78
	# floor plate with two drop grates
	var cur := x0
	for g in [g1, g2]:
		_box(c, Vector3(g - 0.6 - cur, 0.06, DUCT_HW * 2.0), Vector3((cur + g - 0.6) * 0.5, dy - 0.03, 0), "metal", mt)
		_brk(c, "grate", Vector3(1.2, 0.05, DUCT_HW * 2.0 - 0.1), Vector3(g, dy - 0.03, 0), "grate", Color(0.7, 0.7, 0.72))
		cur = g + 0.6
	_box(c, Vector3(x1 - cur, 0.06, DUCT_HW * 2.0), Vector3((cur + x1) * 0.5, dy - 0.03, 0), "metal", mt)
	# sides + dead-end cap; hangers
	for s in [-1.0, 1.0]:
		_box(c, Vector3(x1 - x0, top - dy, 0.06), Vector3((x0 + x1) * 0.5, (dy + top) * 0.5, s * DUCT_HW), "metal", mt)
	_box(c, Vector3(0.06, top - dy, DUCT_HW * 2.0), Vector3(x0, (dy + top) * 0.5, 0), "metal", mt)
	var x := x0 + 1.5
	while x < x1:
		_box(c, Vector3(0.05, 0.12, DUCT_HW * 2.2), Vector3(x, dy - 0.1, 0), "metal", mt.darkened(0.2), false)
		x += 2.5
	# corridor lights hang under the duct
	var lx := x0 + 2.0
	while lx < x1 - 1.0:
		var live := rng.randf() < 0.12
		_box(c, Vector3(1.2, 0.06, 0.25), Vector3(lx, dy - 0.25, rng.randf_range(-0.4, 0.4) * 0.0), "glow_white" if live else "metal", Color(0.4, 0.4, 0.4), false, Vector3(0, 0, 0.0 if rng.randf() < 0.7 else rng.randf_range(0.2, 0.6)))
		lx += rng.randf_range(4.0, 6.0)

static func _ext_walls(c: Ctx, j: int) -> void:
	for face in ["+z", "-z", "+x", "-x"]:
		_facade_face(c, face, j)

static func _face_geo(c: Ctx, face: String) -> Dictionary:
	match face:
		"+z": return {"axis": "x", "a0": -c.hw, "a1": c.hw, "fixed": c.hd - EXT * 0.5, "out": 1.0}
		"-z": return {"axis": "x", "a0": -c.hw, "a1": c.hw, "fixed": -c.hd + EXT * 0.5, "out": -1.0}
		"+x": return {"axis": "z", "a0": -c.hd, "a1": c.hd, "fixed": c.hw - EXT * 0.5, "out": 1.0}
	return {"axis": "z", "a0": -c.hd, "a1": c.hd, "fixed": -c.hw + EXT * 0.5, "out": -1.0}

static func _fp(g: Dictionary, a: float, y: float, off := 0.0) -> Vector3:
	var f: float = g.fixed + off * float(g.out)
	return Vector3(a, y, f) if g.axis == "x" else Vector3(f, y, a)

static func _fs(g: Dictionary, along: float, h: float, t: float) -> Vector3:
	return Vector3(along, h, t) if g.axis == "x" else Vector3(t, h, along)

static func _facade_face(c: Ctx, face: String, j: int) -> void:
	var g := _face_geo(c, face)
	var y := fy(j)
	var hgt := FH - SLAB
	var a0: float = g.a0
	var a1: float = g.a1
	var length := a1 - a0
	var n := maxi(2, roundi(length / 3.2))
	var bw := length / n
	var shop := c.style == "shop" and j == 0
	var sill := 0.35 if shop else SILL
	var openings: Array = []
	var bays: Array = []
	var door_bays := {}
	if j == 0:
		# main entrance on +z near the lobby, a back door on -z
		var ax := (c.cx1 + c.ix1) * 0.5
		if face == "+z" or face == "-z":
			var bi := clampi(int((ax - a0) / bw), 0, n - 1)
			door_bays[bi] = true
			if shop and face == "+z":
				door_bays[clampi(bi + 2, 0, n - 1)] = true
	for p in c.portals:
		if p.side == face and int(p.floor) == j:
			door_bays[clampi(int((float(p.a) - a0) / bw), 0, n - 1)] = true
	for i in n:
		var s := a0 + i * bw
		var e := s + bw
		var mid := (s + e) * 0.5
		var state := "window"
		# shafts against the wall stay solid
		if face == "+x" and absf(mid) < VENT * 0.5 + bw * 0.5:
			state = "solid"
		if face == "-x" and mid > LIFT_Z0 - bw * 0.5 and mid < -CORR + bw * 0.5:
			state = "solid"
		if door_bays.has(i):
			state = "door"
		var bay := {"s": s, "e": e, "mid": mid, "state": state, "treat": ""}
		if state == "window":
			var r := rng.randf()
			var fe_side := face == c.fire_escape and j >= 1 and mid > c.fe_a - 2.2 and mid < c.fe_a + 1.2
			if fe_side:
				bay.treat = "glass" if r < 0.4 else "open"
			elif shop:
				bay.treat = "glass" if r < 0.45 else ("boards" if r < 0.7 else "open")
			elif r < 0.36:
				bay.treat = "glass"
			elif r < 0.52:
				bay.treat = "boards"
			elif r < 0.68:
				bay.treat = "shards"
			else:
				bay.treat = "open"
			openings.append([s + 0.35, e - 0.35, sill, HEAD])
		elif state == "door":
			openings.append([mid - 1.25, mid + 1.25, 0.0, HEAD])
		bays.append(bay)
	c.bays["%s|%d" % [face, j]] = bays
	# piers + sill/head strips (overlaps merge visually: same material)
	var t := EXT
	var key := c.facade
	var tint := c.ftint
	if j == 0 and c.style in ["shop", "hotel", "office"]:
		key = "concrete" if c.style != "shop" else "tile"
		tint = Color(0.44, 0.43, 0.42) if c.style != "shop" else Color(0.32, 0.3, 0.3)
	var cur := a0
	for o in openings:
		if o[0] > cur:
			_wall_piece(c, g.axis, cur, o[0], g.fixed, y, 0.0, HEAD, t, key, tint, true)
		cur = o[1]
	if cur < a1:
		_wall_piece(c, g.axis, cur, a1, g.fixed, y, 0.0, HEAD, t, key, tint, true)
	_wall_piece(c, g.axis, a0, a1, g.fixed, y, HEAD, hgt, t, key, tint, true)
	var sc := a0
	for o in openings:
		if o[2] <= 0.0:
			_wall_piece(c, g.axis, sc, o[0], g.fixed, y, 0.0, sill, t, key, tint, true)
			sc = o[1]
	_wall_piece(c, g.axis, sc, a1, g.fixed, y, 0.0, sill, t, key, tint, true)
	# a string course at every floor line, and a dark plinth along the street
	var fmid := (a0 + a1) * 0.5
	if j >= 1:
		_box(c, _fs(g, length + 0.24, 0.26, 0.14), _fp(g, fmid, y - 0.04, 0.2), key, tint.lightened(0.08), false)
	else:
		var pc := a0
		for o in openings:
			if o[2] <= 0.0:
				if o[0] - pc > 0.2:
					_box(c, _fs(g, o[0] - pc, 0.42, 0.06), _fp(g, (pc + o[0]) * 0.5, y + 0.21, 0.2), "concrete", tint.darkened(0.45), false)
				pc = o[1]
		if a1 - pc > 0.2:
			_box(c, _fs(g, a1 - pc, 0.42, 0.06), _fp(g, (pc + a1) * 0.5, y + 0.21, 0.2), "concrete", tint.darkened(0.45), false)
	# window treatments
	for bay in bays:
		if bay.state != "window":
			continue
		var w_len: float = (bay.e - bay.s) - 0.7
		var cy := y + (sill + HEAD) * 0.5
		var hh := HEAD - sill
		match String(bay.treat):
			"glass":
				_brk(c, "glass", _fs(g, w_len, hh, 0.05), _fp(g, bay.mid, cy), "glass_tint", Color(0.55, 0.62, 0.62) if c.style != "shop" else Color(0.6, 0.66, 0.7))
			"boards":
				_brk(c, "boards", _fs(g, w_len, hh, 0.07), _fp(g, bay.mid, cy, 0.12), "wood", Color.from_hsv(0.08, 0.35, rng.randf_range(0.42, 0.6)))
				for k in 3:
					_box(c, _fs(g, w_len + 0.3, 0.22, 0.04), _fp(g, bay.mid, y + sill + 0.3 + k * 0.75, 0.2), "wood", Color(0.48, 0.38, 0.28), false, Vector3(0, 0, rng.randf_range(-0.12, 0.12)) if g.axis == "x" else Vector3(rng.randf_range(-0.12, 0.12), 0, 0))
			"shards":
				for k in 3:
					var sa: float = bay.s + 0.4 + rng.randf() * w_len
					_box(c, _fs(g, rng.randf_range(0.15, 0.4), rng.randf_range(0.2, 0.6), 0.02), _fp(g, sa, y + (sill + 0.15 if k < 2 else HEAD - 0.2)), "glass_tint", Color(0.5, 0.6, 0.6), false, Vector3(0, 0, rng.randf_range(-0.6, 0.6)) if g.axis == "x" else Vector3(rng.randf_range(-0.6, 0.6), 0, 0))
		# window frame inset in the reveal (some blown-out ones lost theirs), glazing bars
		# on intact panes, and a drawn blind or curtain behind some of them
		var tr := String(bay.treat)
		var fa0: float = bay.s + 0.35
		var fa1: float = bay.e - 0.35
		var fcol := Color(0.3, 0.29, 0.27).darkened(drng.randf_range(0.0, 0.3)) if c.style in ["office", "hotel"] else Color(0.42, 0.34, 0.26).darkened(drng.randf_range(0.0, 0.35))
		if tr != "open" or drng.randf() < 0.45:
			_box(c, _fs(g, 0.1, hh, 0.16), _fp(g, fa0 + 0.05, cy, 0.04), "rusty", fcol, false)
			_box(c, _fs(g, 0.1, hh, 0.16), _fp(g, fa1 - 0.05, cy, 0.04), "rusty", fcol, false)
			_box(c, _fs(g, w_len, 0.1, 0.16), _fp(g, bay.mid, y + HEAD - 0.05, 0.04), "rusty", fcol, false)
			_box(c, _fs(g, w_len, 0.08, 0.18), _fp(g, bay.mid, y + sill + 0.04, 0.04), "rusty", fcol, false)
		if tr == "glass" or tr == "shards":
			_box(c, _fs(g, 0.06, hh, 0.1), _fp(g, bay.mid, cy, 0.04), "rusty", fcol, false)
			_box(c, _fs(g, w_len, 0.06, 0.1), _fp(g, bay.mid, y + sill + hh * 0.68, 0.04), "rusty", fcol, false)
		if tr == "glass" and drng.randf() < 0.6:
			var cw := w_len * drng.randf_range(0.3, 0.95)
			var ch := hh * drng.randf_range(0.35, 0.95)
			var ccol: Color = [Color(0.5, 0.2, 0.15), Color(0.55, 0.48, 0.3), Color(0.4, 0.42, 0.38), Color(0.6, 0.58, 0.52), Color(0.25, 0.3, 0.35)][drng.randi() % 5]
			var ca: float = bay.mid + drng.randf_range(-1.0, 1.0) * (w_len - cw) * 0.5
			_box(c, _fs(g, cw, ch, 0.03), _fp(g, ca, y + HEAD - 0.06 - ch * 0.5, -0.26), "carpet", ccol.darkened(drng.randf_range(0.1, 0.4)), false)
		# sill ledge outside
		_box(c, _fs(g, w_len + 0.2, 0.07, 0.25), _fp(g, bay.mid, y + sill - 0.03, 0.22), "concrete", c.ftint.lightened(0.15), false)
		# a rusty AC box under some windows
		if j >= 1 and rng.randf() < 0.12 and String(bay.treat) != "boards":
			_box(c, _fs(g, 0.75, 0.5, 0.55), _fp(g, bay.mid, y + sill - 0.35, 0.45), "rusty", Color(0.7, 0.68, 0.62), false)

# ============================================================ stairs, lift, vents
static func _stairs(c: Ctx) -> void:
	var nr := c.floors if c.roof else c.floors - 1
	var ct := Color(0.62, 0.61, 0.58)
	for k in nr:
		var lane := k % 2
		var zc := CORR + lane * LANE + LANE * 0.5
		var xa := c.cx0 + RAMP0
		var xb := xa + RAMP_L
		if lane == 0:
			c.b.ramp(_wp(c, Vector3(xa, fy(k), zc)), _wp(c, Vector3(xb, fy(k + 1), zc)), LANE - 0.15, "concrete", true, ct)
		else:
			c.b.ramp(_wp(c, Vector3(xb, fy(k), zc)), _wp(c, Vector3(xa, fy(k + 1), zc)), LANE - 0.15, "concrete", true, ct)
		# handrail along the outer wall
		_box(c, Vector3(RAMP_L, 0.05, 0.05), Vector3((xa + xb) * 0.5, (fy(k) + fy(k + 1)) * 0.5 + 0.95, CORR + 0.12 if lane == 0 else CORR + LANE * 2.0 - 0.12), "metal", Color(0.3, 0.3, 0.3), false, Vector3(0, 0, atan2(FH, RAMP_L) * (1.0 if lane == 0 else -1.0)))
	if not c.roof:
		# the way up is choked with rubble
		var y := fy(c.floors - 1)
		var lane2 := (c.floors - 1) % 2
		var lx := c.cx0 + RAMP0 + (1.5 if lane2 == 0 else RAMP_L - 1.5)
		for k in 9:
			_box(c, Vector3(rng.randf_range(0.5, 1.5), rng.randf_range(0.3, 1.0), rng.randf_range(0.5, 1.3)), Vector3(lx + rng.randf_range(-1.4, 1.4), y + 0.3 + (k / 3) * 0.45, CORR + lane2 * LANE + LANE * 0.5 + rng.randf_range(-0.7, 0.7)), "concrete", Color(0.58, 0.56, 0.52), k < 5, Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * PI, rng.randf_range(-0.4, 0.4)))
		_label(c, "COLLAPSED", Vector3(c.cx0 + RAMP0 + RAMP_L * 0.5, y + 2.0, CORR + LANE - 0.08), PI, Color(0.6, 0.1, 0.05), 50, 15.0)

static func _lift(c: Ctx) -> void:
	var top := fy(c.floors) - SLAB
	var x0 := c.cx0
	var z0 := LIFT_Z0
	var z1 := -CORR
	# service ladder on the exterior-wall side
	var lx := x0 + 0.12
	_box(c, Vector3(0.05, top - GROUND, 0.05), Vector3(lx, (top + GROUND) * 0.5, z0 + 0.6), "rusty", Color(0.45, 0.35, 0.25), false)
	_box(c, Vector3(0.05, top - GROUND, 0.05), Vector3(lx, (top + GROUND) * 0.5, z0 + 1.1), "rusty", Color(0.45, 0.35, 0.25), false)
	var ry := GROUND + 0.3
	while ry < top:
		_box(c, Vector3(0.04, 0.04, 0.55), Vector3(lx, ry, z0 + 0.85), "rusty", Color(0.45, 0.35, 0.25), false)
		ry += 0.35
	_ladder(c, AABB(Vector3(x0, GROUND - 0.2, z0), Vector3(1.3, top - GROUND + 1.2, z1 - z0 + 0.1)))
	# counterweight rails + cables
	for s in [-1.0, 1.0]:
		_box(c, Vector3(0.08, top - GROUND, 0.08), Vector3(x0 + LIFT_W - 0.25, (top + GROUND) * 0.5, (z0 + z1) * 0.5 + s * 0.9), "metal", Color(0.3, 0.3, 0.32), false)
	# the car
	var car_y := GROUND if c.lift_car == 0 else fy(c.lift_car) + 0.9
	var ch := 1.7 if c.lift_car == 0 else 2.5
	var cx0 := x0 + 1.15
	var cx1 := x0 + LIFT_W - 0.1
	var cz0 := z0 + 0.1
	var cz1 := z1 - 0.1
	var mt := Color(0.5, 0.48, 0.45)
	var ccx := (cx0 + cx1) * 0.5
	var ccz := (cz0 + cz1) * 0.5
	if c.lift_car > 0:
		_box(c, Vector3(cx1 - cx0, 0.12, cz1 - cz0), Vector3(ccx, car_y - 0.06, ccz), "metal", mt)
	# roof with an open hatch
	_box(c, Vector3(cx1 - cx0, 0.1, (cz1 - cz0) * 0.45), Vector3(ccx, car_y + ch, cz0 + (cz1 - cz0) * 0.225), "metal", mt, true, Vector3(0.0, 0, 0.08 if c.lift_car == 0 else 0.0))
	_box(c, Vector3((cx1 - cx0) * 0.35, 0.1, (cz1 - cz0) * 0.55), Vector3(cx1 - (cx1 - cx0) * 0.175, car_y + ch, cz1 - (cz1 - cz0) * 0.275), "metal", mt)
	_box(c, Vector3(0.06, ch, cz1 - cz0), Vector3(cx1, car_y + ch * 0.5, ccz), "metal", mt.darkened(0.1))
	_box(c, Vector3(cx1 - cx0, ch, 0.06), Vector3(ccx, car_y + ch * 0.5, cz0), "metal", mt.darkened(0.1))
	_box(c, Vector3(cx1 - cx0, ch, 0.06), Vector3(ccx, car_y + ch * 0.5, cz1), "metal", Color(0.6, 0.58, 0.55))
	_box(c, Vector3(0.6, 0.06, 0.6), Vector3(ccx, car_y + 0.05, ccz), "paint", Color(0.2, 0.02, 0.02), false)
	_box(c, Vector3(0.25, 0.25, 0.1), Vector3(ccx, car_y + ch - 0.3, cz0 + 0.08), "glow_red", Color(1, 1, 1), false)
	_cyl(c, 0.025, top - car_y - ch, Vector3(ccx, (top + car_y + ch) * 0.5, ccz), "metal", Color(0.25, 0.25, 0.25))
	# what's inside
	_cont(c, ["military", "weapons", "ammo_box"][rng.randi() % 3], Vector3(ccx + 0.1, car_y + 0.02, ccz), PI * 0.5, 2)
	if rng.randf() < 0.5:
		Wasteland._corpse(c.b, _wp(c, Vector3(ccx - 0.1, car_y + 0.02, ccz)), rng.randf() * TAU)
	if c.lift_car > 0 and rng.randf() < 0.5:
		_mon(c, "walker", Vector3(ccx, car_y, ccz - 0.3), 1.5, {"dormant": true})

static func _vent_shaft(c: Ctx) -> void:
	var top_j := c.floors if c.roof else c.floors - 1
	var mt := Color(0.58, 0.6, 0.62)
	for j in top_j + 1:
		if j >= c.floors:
			break
		var y := fy(j)
		var hgt := FH - SLAB
		var grate := [-0.65, 0.65, 0.0, 1.45]
		var duct := [-DUCT_HW + 0.1, DUCT_HW - 0.1, DUCT_Y, hgt]
		_wall(c, "z", -VENT * 0.5, VENT * 0.5, c.xv0, y, hgt, 0.08, "metal", mt, [grate, duct])
		for s in [-1.0, 1.0]:
			_box(c, Vector3(VENT, hgt, 0.08), Vector3(c.xv0 + VENT * 0.5, y + hgt * 0.5, s * VENT * 0.5), "metal", mt)
		_brk(c, "grate", Vector3(0.05, 1.4, 1.25), Vector3(c.xv0 - 0.02, y + 0.72, 0), "grate", Color(0.62, 0.62, 0.6))
		_label(c, "AC-%d" % (j + 1), Vector3(c.xv0 - 0.06, y + 1.75, 0), -PI * 0.5, Color(0.75, 0.75, 0.7), 32, 10.0)
	# rungs on the outer wall + the climb volume (crawl stance)
	var top := fy(top_j) + (1.4 if c.roof else -SLAB)
	var rx := c.ix1 - 0.1
	var ry := GROUND + 0.3
	while ry < top:
		_box(c, Vector3(0.04, 0.04, 0.6), Vector3(rx, ry, 0), "rusty", Color(0.5, 0.4, 0.3), false)
		ry += 0.38
	_ladder(c, AABB(Vector3(c.xv0 + 0.05, GROUND - 0.1, -VENT * 0.5), Vector3(VENT - 0.05, top - GROUND + 1.2, VENT)), true)
	c.info["vent"] = _wp(c, Vector3(c.xv0 - 0.8, GROUND, 0))

# ============================================================ furnishing
static func _furnish(c: Ctx, rm: Dictionary, j: int) -> void:
	var r: Rect2 = rm.rect
	var y := fy(j)
	var side: float = rm.side
	# keep a strip clear along the corridor wall so doors stay usable
	var inner := r.grow(-0.5)
	if side > 0.0:
		inner = Rect2(inner.position.x, inner.position.y + 1.2, inner.size.x, maxf(0.5, inner.size.y - 1.2))
	else:
		inner = Rect2(inner.position.x, inner.position.y, inner.size.x, maxf(0.5, inner.size.y - 1.2))
	var ic := inner.get_center()
	var face := PI if side > 0.0 else 0.0     # yaw that faces the corridor
	var boarded: bool = rm.boarded
	var bonus := 1 if boarded else 0
	match String(rm.type):
		"office":
			var cols := maxi(1, int(inner.size.x / 2.6))
			var rows := maxi(1, int(inner.size.y / 2.4))
			for ix in cols:
				for iz in rows:
					var p := Vector3(inner.position.x + (ix + 0.5) * inner.size.x / cols, y, inner.position.y + (iz + 0.5) * inner.size.y / rows)
					_desk(c, p, rng.randf_range(-0.1, 0.1) + (PI * 0.5 if rng.randf() < 0.1 else 0.0), rng.randf() < 0.15)
			if rng.randf() < 0.5:
				_cont(c, "locker", Vector3(inner.end.x - 0.4, y, ic.y), -PI * 0.5, bonus)
			_cabinet(c, Vector3(inner.position.x + 0.3, y, inner.end.y - 0.3), PI * 0.5)
		"meeting":
			_box(c, Vector3(minf(5.0, inner.size.x - 1.0), 0.08, 1.4), Vector3(ic.x, y + 0.76, ic.y), "wood", Color(0.45, 0.32, 0.22))
			_box(c, Vector3(minf(4.6, inner.size.x - 1.4), 0.7, 0.6), Vector3(ic.x, y + 0.36, ic.y), "wood", Color(0.35, 0.25, 0.18), true)
			for k in 6:
				_chair(c, Vector3(ic.x - 1.8 + (k % 3) * 1.8, y, ic.y + (1.1 if k < 3 else -1.1)), (0.0 if k < 3 else PI) + rng.randf_range(-0.4, 0.4), rng.randf() < 0.25)
			_box(c, Vector3(0.05, 1.2, 2.0), Vector3(inner.position.x + 0.05, y + 1.6, ic.y), "plaster", Color(0.92, 0.92, 0.92), false)
		"breakroom", "kitchen":
			var cl := minf(inner.size.x, 4.5)
			_box(c, Vector3(cl, 0.92, 0.65), Vector3(inner.position.x + cl * 0.5, y + 0.46, inner.end.y - 0.32 if side > 0.0 else inner.position.y + 0.32), "wood", Color(0.7, 0.66, 0.6))
			_box(c, Vector3(cl, 0.04, 0.68), Vector3(inner.position.x + cl * 0.5, y + 0.94, inner.end.y - 0.32 if side > 0.0 else inner.position.y + 0.32), "tile", Color(0.85, 0.85, 0.82), false)
			_cont(c, "fridge", Vector3(minf(inner.end.x - 0.45, inner.position.x + cl + 0.45), y, inner.end.y - 0.4 if side > 0.0 else inner.position.y + 0.4), face, bonus)
			_table(c, Vector3(ic.x, y, ic.y), rng.randf() < 0.3)
		"storage", "utility", "evidence":
			var n := maxi(1, int(inner.size.x / 2.2))
			for k in n:
				var sp := Vector3(inner.position.x + (k + 0.5) * inner.size.x / n, y, ic.y)
				_shelf(c, sp, PI * 0.5 * float(rng.randi() % 2))
			if rng.randf() < 0.65:
				_cont(c, ["crate", "toolbox", "crate"][rng.randi() % 3], Vector3(inner.end.x - 0.6, y, inner.position.y + 0.6), rng.randf() * TAU, bonus)
			if rm.type == "utility":
				_cyl(c, 0.45, 1.6, Vector3(inner.end.x - 0.7, y + 0.8, inner.end.y - 0.7), "rusty", Color(0.5, 0.45, 0.4), true, 10)
				_box(c, Vector3(0.6, 1.4, 0.3), Vector3(inner.position.x + 0.4, y + 1.2, inner.position.y + 0.1), "metal", Color(0.4, 0.42, 0.4), false)
		"restroom", "bath":
			var n2 := maxi(1, int(inner.size.x / 1.3))
			for k in n2:
				var sx := inner.position.x + (k + 0.5) * inner.size.x / n2
				var bz := inner.end.y - 0.35 if side > 0.0 else inner.position.y + 0.35
				_box(c, Vector3(0.45, 0.42, 0.6), Vector3(sx, y + 0.21, bz), "tile", Color(0.9, 0.9, 0.88), false)
				if rm.type == "restroom":
					_box(c, Vector3(0.04, 1.9, 1.4), Vector3(sx + inner.size.x / n2 * 0.5, y + 1.05, bz + (-0.6 if side > 0.0 else 0.6)), "metal", Color(0.5, 0.55, 0.6), false)
			_box(c, Vector3(1.6, 0.85, 0.5), Vector3(ic.x, y + 0.42, inner.position.y + 0.25 if side > 0.0 else inner.end.y - 0.25), "tile", Color(0.85, 0.85, 0.82), false)
			if rng.randf() < 0.4:
				_cont(c, "pharmacy", Vector3(inner.position.x + 0.3, y, ic.y), PI * 0.5, bonus)
		"living", "dining":
			_box(c, Vector3(2.2, 0.45, 0.9), Vector3(ic.x, y + 0.23, inner.end.y - 0.5 if side > 0.0 else inner.position.y + 0.5), "carpet", Color.from_hsv(rng.randf(), 0.35, 0.45))
			_box(c, Vector3(2.2, 0.5, 0.25), Vector3(ic.x, y + 0.6, inner.end.y - 0.12 if side > 0.0 else inner.position.y + 0.12), "carpet", Color.from_hsv(rng.randf(), 0.35, 0.4), false)
			_box(c, Vector3(2.6, 0.02, 1.8), Vector3(ic.x, y + 0.05, ic.y), "carpet", Color.from_hsv(rng.randf(), 0.4, 0.4), false)
			_table(c, Vector3(ic.x, y, ic.y), rng.randf() < 0.3)
			_box(c, Vector3(1.0, 0.6, 0.08), Vector3(ic.x, y + 1.1, inner.position.y + 0.1 if side > 0.0 else inner.end.y - 0.1), "metal", Color(0.08, 0.08, 0.1), false)
			if rng.randf() < 0.5:
				_cont(c, ["cabin", "crate"][rng.randi() % 2], Vector3(inner.end.x - 0.6, y, ic.y), PI * 0.5, bonus)
		"bedroom", "hotelroom":
			var bx := inner.position.x + 1.2
			var bz := ic.y
			# bed: a frame on legs, a sagging stained mattress, pillows, a blanket thrown back
			# and hanging over the side, and a panelled headboard between two posts
			var _keep_rolls := rng.randf() + rng.randf()   # the old bed's two rolls: keep the room sequence
			var fw := Color(0.45, 0.36, 0.28).darkened(drng.randf_range(0.0, 0.25))
			_box(c, Vector3(2.0, 0.2, 1.6), Vector3(bx, y + 0.24, bz), "wood", fw)
			for lx in [-0.92, 0.92]:
				for lz in [-0.72, 0.72]:
					_box(c, Vector3(0.08, 0.16, 0.08), Vector3(bx + lx, y + 0.07, bz + lz), "wood", fw.darkened(0.2), false)
			_box(c, Vector3(1.92, 0.2, 1.5), Vector3(bx + 0.02, y + 0.44, bz), "carpet", Color(0.78, 0.74, 0.62).darkened(drng.randf_range(0.1, 0.35)), false)
			_box(c, Vector3(1.94, 0.05, 1.52), Vector3(bx + 0.02, y + 0.36, bz), "carpet", Color(0.42, 0.36, 0.3), false)
			for pz in [-0.36, 0.36]:
				_box(c, Vector3(0.42, 0.13, 0.62), Vector3(bx - 0.7, y + 0.6, bz + pz), "carpet", Color(0.85, 0.83, 0.76).darkened(drng.randf_range(0.1, 0.4)), false, Vector3(drng.randf_range(-0.12, 0.12), drng.randf_range(-0.2, 0.2), 0.18))
			var bcol := Color.from_hsv(drng.randf(), drng.randf_range(0.25, 0.5), drng.randf_range(0.3, 0.5))
			var bl := drng.randf_range(0.9, 1.25)
			_box(c, Vector3(bl, 0.07, 1.58), Vector3(bx + 0.98 - bl * 0.5, y + 0.575, bz + 0.03), "carpet", bcol, false, Vector3(drng.randf_range(-0.04, 0.04), 0, 0))
			_box(c, Vector3(0.22, 0.08, 1.4), Vector3(bx + 0.94 - bl, y + 0.6, bz + 0.05), "carpet", bcol.darkened(0.15), false, Vector3(0, 0.1, 0.25))
			_box(c, Vector3(bl * 0.8, 0.42, 0.05), Vector3(bx + 0.95 - bl * 0.45, y + 0.38, bz + 0.81), "carpet", bcol.darkened(0.1), false, Vector3(0.12, 0, 0))
			_box(c, Vector3(0.08, 0.72, 1.4), Vector3(inner.position.x + 0.16, y + 0.66, bz), "wood", Color(0.4, 0.3, 0.22), false)
			_box(c, Vector3(0.04, 0.5, 1.2), Vector3(inner.position.x + 0.21, y + 0.68, bz), "wood", Color(0.34, 0.25, 0.18), false)
			for hz in [-0.76, 0.76]:
				_box(c, Vector3(0.1, 1.08, 0.1), Vector3(inner.position.x + 0.16, y + 0.54, bz + hz), "wood", Color(0.36, 0.27, 0.2), false)
			if rng.randf() < 0.3:
				_box(c, Vector3(0.9, 0.01, 0.5), Vector3(bx + 0.3, y + 0.545, bz - 0.2), "paint", Color(0.25, 0.03, 0.02), false)
			_box(c, Vector3(0.5, 0.55, 0.45), Vector3(bx - 0.3, y + 0.28, bz + 1.1), "wood", Color(0.5, 0.38, 0.28), false)
			if rm.type == "hotelroom":
				_box(c, Vector3(0.7, 0.45, 0.35), Vector3(inner.end.x - 0.5, y + 0.23, inner.position.y + 0.4), "rubber", Color.from_hsv(rng.randf(), 0.5, 0.35), false, Vector3(0, rng.randf(), 0))
				_box(c, Vector3(1.4, 0.75, 0.5), Vector3(inner.end.x - 0.8, y + 0.38, ic.y), "wood", Color(0.42, 0.3, 0.2))
			if rng.randf() < 0.55:
				_cont(c, ["clothing", "locker", "cabin"][rng.randi() % 3], Vector3(inner.end.x - 0.5, y, inner.end.y - 0.4 if side > 0.0 else inner.position.y + 0.4), face, bonus)
		"ward":
			var nb := maxi(1, int(inner.size.x / 2.0))
			for k in nb:
				var bp := Vector3(inner.position.x + (k + 0.5) * inner.size.x / nb, y, inner.end.y - 1.2 if side > 0.0 else inner.position.y + 1.2)
				_hospital_bed(c, bp, rng.randf_range(-0.15, 0.15), rng.randf() < 0.3)
			if rng.randf() < 0.6:
				_cont(c, "pharmacy", Vector3(inner.end.x - 0.3, y, ic.y), -PI * 0.5, bonus)
		"exam":
			_hospital_bed(c, Vector3(ic.x, y, ic.y), PI * 0.5, false)
			_cont(c, "lab" if rng.randf() < 0.5 else "pharmacy", Vector3(inner.position.x + 0.3, y, ic.y), PI * 0.5, bonus)
			_cyl(c, 0.02, 1.8, Vector3(ic.x + 1.0, y + 0.9, ic.y + 0.6), "metal", Color(0.7, 0.7, 0.7))
		"pharmacy":
			var np := maxi(1, int(inner.size.x / 1.5))
			for k in np:
				_cont(c, "pharmacy", Vector3(inner.position.x + (k + 0.5) * inner.size.x / np, y, inner.end.y - 0.3 if side > 0.0 else inner.position.y + 0.3), face, bonus)
			_box(c, Vector3(inner.size.x * 0.7, 1.05, 0.7), Vector3(ic.x, y + 0.52, ic.y - side * 0.4), "wood", Color(0.85, 0.86, 0.88))
		"morgue":
			for k in 6:
				_box(c, Vector3(0.75, 0.6, 1.0), Vector3(inner.position.x + 0.45 + (k % 3) * 0.8, y + 0.35 + (k / 3) * 0.65, inner.end.y - 0.5 if side > 0.0 else inner.position.y + 0.5), "metal", Color(0.65, 0.67, 0.7))
			for k in 2:
				var gp := Vector3(ic.x + k * 1.4 - 0.7, y, ic.y)
				_box(c, Vector3(0.7, 0.06, 1.9), gp + Vector3(0, 0.85, 0), "metal", Color(0.7, 0.72, 0.74))
				Wasteland._body_bag(c.b, _wp(c, gp + Vector3(0, 0.88, 0)), c.yaw + rng.randf_range(-0.1, 0.1))
			_cont(c, "lab", Vector3(inner.end.x - 0.4, y, ic.y), -PI * 0.5, 1 + bonus)
		"bullpen":
			var cols2 := maxi(1, int(inner.size.x / 2.6))
			for ix in cols2:
				_desk(c, Vector3(inner.position.x + (ix + 0.5) * inner.size.x / cols2, y, ic.y), rng.randf_range(-0.2, 0.2), rng.randf() < 0.2)
			_cont(c, "locker", Vector3(inner.end.x - 0.4, y, ic.y), -PI * 0.5, bonus)
		"cells":
			var ncell := maxi(1, int(inner.size.x / 2.2))
			for k in ncell:
				var xx := inner.position.x + (k + 1) * inner.size.x / ncell
				if k < ncell - 1:
					_box(c, Vector3(0.12, FH - SLAB, inner.size.y), Vector3(xx, y + (FH - SLAB) * 0.5, ic.y), "concrete", Color(0.55, 0.56, 0.58))
				# bars on the front of each cell (door bars swung open on some)
				var fz := inner.position.y + 0.1 if side > 0.0 else inner.end.y - 0.1
				var x_a := inner.position.x + k * inner.size.x / ncell
				var cw := inner.size.x / ncell
				var open := rng.randf() < 0.5
				var bxx := x_a + 0.1
				while bxx < x_a + cw - 0.05:
					if not (open and bxx > x_a + cw * 0.35 and bxx < x_a + cw * 0.75):
						_box(c, Vector3(0.04, 2.6, 0.04), Vector3(bxx, y + 1.3, fz), "metal", Color(0.3, 0.3, 0.32), true)
					bxx += 0.16
				_box(c, Vector3(cw, 0.06, 0.06), Vector3(x_a + cw * 0.5, y + 2.6, fz), "metal", Color(0.3, 0.3, 0.32), false)
				_box(c, Vector3(0.7, 0.4, 1.8), Vector3(x_a + 0.5, y + 0.2, ic.y), "metal", Color(0.45, 0.45, 0.45), false)
				if rng.randf() < 0.4:
					_mon(c, "walker", Vector3(x_a + cw * 0.5, y, ic.y), 1.2)
		"armory":
			for k in 3:
				_cont(c, ["weapons", "ammo_box", "military"][k], Vector3(inner.position.x + 0.8 + k * 1.6, y, inner.end.y - 0.5 if side > 0.0 else inner.position.y + 0.5), face, 1 + bonus)
			for k in 6:
				_box(c, Vector3(0.08, 1.1, 0.25), Vector3(inner.end.x - 0.15, y + 1.4, inner.position.y + 0.5 + k * 0.4), "metal", Color(0.15, 0.15, 0.15), false)
		"store":
			var rows2 := maxi(1, int(inner.size.y / 2.2))
			for k in rows2:
				_cont(c, "supermarket", Vector3(ic.x, y, inner.position.y + (k + 0.5) * inner.size.y / rows2), 0.0, bonus)
			_cont(c, "register", Vector3(inner.position.x + 0.8, y, ic.y), PI * 0.5, bonus)
		"lobby":
			_box(c, Vector3(minf(4.0, inner.size.x - 1.0), 1.1, 0.8), Vector3(ic.x, y + 0.55, ic.y), "wood" if c.style != "hospital" else "plaster", Color(0.4, 0.3, 0.22) if c.style != "hospital" else Color(0.85, 0.87, 0.88))
			for k in 4:
				_chair(c, Vector3(inner.position.x + 0.8 + k * 0.9, y, inner.end.y - 0.6), PI, rng.randf() < 0.3)
			_cyl(c, 0.35, 0.8, Vector3(inner.end.x - 0.6, y + 0.4, inner.end.y - 0.6), "tile", Color(0.5, 0.45, 0.4), true, 8)
			_cyl(c, 0.05, 1.6, Vector3(inner.end.x - 0.6, y + 1.5, inner.end.y - 0.6), "bark", Color(0.4, 0.33, 0.25))
			if c.spec.has("name"):
				_label(c, String(c.spec.name), Vector3(ic.x, y + 2.4, r.position.y + 0.1 if side < 0.0 else r.end.y - 0.12), PI if side > 0.0 else 0.0, Color(0.85, 0.8, 0.6), 70, 30.0)
			_cont(c, "register", Vector3(ic.x + 1.0, y, ic.y + 0.9 * side), face)
		"closet":
			if rng.randf() < 0.5:
				_cont(c, ["crate", "toolbox", "locker", "ammo_box"][rng.randi() % 4], Vector3(ic.x, y, ic.y), rng.randf() * TAU, 1)
			for k in 3:
				_box(c, Vector3(0.4, 0.4, 0.4), Vector3(r.position.x + 0.4 + rng.randf() * (r.size.x - 0.8), y + 0.2 + (k % 2) * 0.4, r.get_center().y), "wood", Color(0.55, 0.45, 0.32), false, Vector3(0, rng.randf(), 0))
	# boarded rooms hide a second, better cache
	if boarded:
		_cont(c, ["weapons", "military", "ammo_box", "cabin"][rng.randi() % 4], Vector3(inner.end.x - 0.7, y, inner.position.y + 0.7 if side < 0.0 else inner.end.y - 0.7), rng.randf() * TAU, 2)

static func _desk(c: Ctx, p: Vector3, yaw: float, toppled: bool) -> void:
	var wt := Color(0.5, 0.4, 0.3)
	if toppled:
		_box(c, Vector3(1.5, 0.75, 0.05), p + Vector3(0, 0.4, 0), "wood", wt, true, Vector3(0, yaw, 0))
	else:
		_box(c, Vector3(1.5, 0.05, 0.75), p + Vector3(0, 0.74, 0), "wood", wt, false, Vector3(0, yaw, 0))
		_box(c, Vector3(1.4, 0.7, 0.7), p + Vector3(0, 0.36, 0), "wood", wt.darkened(0.25), true, Vector3(0, yaw, 0))
		if rng.randf() < 0.7:
			_box(c, Vector3(0.5, 0.35, 0.05), p + Basis(Vector3.UP, yaw) * Vector3(0, 0.95, -0.15), "metal", Color(0.1, 0.1, 0.12), false, Vector3(0, yaw, rng.randf_range(-0.05, 0.05)))
		for k in rng.randi_range(0, 3):
			_box(c, Vector3(0.21, 0.01, 0.29), p + Vector3(rng.randf_range(-0.6, 0.6), 0.77, rng.randf_range(-0.3, 0.3)), "plaster", Color(0.92, 0.9, 0.85), false, Vector3(0, rng.randf() * PI, 0))
	_chair(c, p + Basis(Vector3.UP, yaw) * Vector3(0, 0, 0.75), yaw, rng.randf() < 0.3)

static func _chair(c: Ctx, p: Vector3, yaw: float, toppled: bool) -> void:
	var ct := Color(0.18, 0.18, 0.2)
	if toppled:
		_box(c, Vector3(0.5, 0.08, 0.5), p + Vector3(0, 0.25, 0), "rubber", ct, false, Vector3(PI * 0.5, yaw, 0))
		_box(c, Vector3(0.5, 0.5, 0.06), p + Vector3(0, 0.05, 0.25), "rubber", ct, false, Vector3(0, yaw, 0))
	else:
		_box(c, Vector3(0.5, 0.08, 0.5), p + Vector3(0, 0.48, 0), "rubber", ct, false, Vector3(0, yaw, 0))
		_box(c, Vector3(0.5, 0.55, 0.06), p + Basis(Vector3.UP, yaw) * Vector3(0, 0.78, 0.24), "rubber", ct, false, Vector3(0, yaw, 0))
		_box(c, Vector3(0.05, 0.45, 0.05), p + Vector3(0, 0.22, 0), "metal", Color(0.3, 0.3, 0.3), false)

static func _table(c: Ctx, p: Vector3, toppled: bool) -> void:
	if toppled:
		_box(c, Vector3(1.2, 0.05, 0.8), p + Vector3(0, 0.4, 0), "wood", Color(0.5, 0.38, 0.27), true, Vector3(PI * 0.5, rng.randf() * PI, 0))
	else:
		_box(c, Vector3(1.2, 0.05, 0.8), p + Vector3(0, 0.74, 0), "wood", Color(0.5, 0.38, 0.27), true)
		for s in [Vector3(-0.5, 0, -0.32), Vector3(0.5, 0, -0.32), Vector3(-0.5, 0, 0.32), Vector3(0.5, 0, 0.32)]:
			_box(c, Vector3(0.05, 0.72, 0.05), p + s + Vector3(0, 0.36, 0), "wood", Color(0.4, 0.3, 0.22), false)

static func _shelf(c: Ctx, p: Vector3, yaw: float) -> void:
	_box(c, Vector3(1.8, 2.0, 0.5), p + Vector3(0, 1.0, 0), "metal", Color(0.45, 0.47, 0.5), true, Vector3(0, yaw, 0))
	for k in rng.randi_range(2, 6):
		_box(c, Vector3(0.35, 0.3, 0.35), p + Basis(Vector3.UP, yaw) * Vector3(rng.randf_range(-0.7, 0.7), 0.25 + (k % 3) * 0.66, 0.0) + Vector3(0, 0.0, 0), "wood", Color(0.62, 0.5, 0.36), false, Vector3(0, yaw + rng.randf_range(-0.3, 0.3), 0))

static func _cabinet(c: Ctx, p: Vector3, yaw: float) -> void:
	_box(c, Vector3(0.5, 1.3, 0.6), p + Vector3(0, 0.65, 0), "metal", Color(0.5, 0.52, 0.5), true, Vector3(0, yaw, 0))

static func _hospital_bed(c: Ctx, p: Vector3, yaw: float, body: bool) -> void:
	_box(c, Vector3(0.95, 0.12, 2.0), p + Vector3(0, 0.6, 0), "metal", Color(0.75, 0.77, 0.78), true, Vector3(0, yaw, 0))
	_box(c, Vector3(0.9, 0.12, 1.9), p + Vector3(0, 0.72, 0), "carpet", Color(0.82, 0.84, 0.85), false, Vector3(0, yaw, 0))
	_box(c, Vector3(0.95, 0.5, 0.05), p + Basis(Vector3.UP, yaw) * Vector3(0, 0.85, -0.98), "metal", Color(0.7, 0.72, 0.74), false, Vector3(0, yaw, 0))
	if body:
		Wasteland._corpse(c.b, _wp(c, p + Vector3(0, 0.74, 0)), c.yaw + yaw)
	# privacy curtain on a rail
	_box(c, Vector3(0.03, 1.8, 2.1), p + Basis(Vector3.UP, yaw) * Vector3(0.75, 1.5, 0), "carpet", Color(0.55, 0.68, 0.66), false, Vector3(0, yaw, 0))
	_cyl(c, 0.02, 1.9, p + Basis(Vector3.UP, yaw) * Vector3(-0.65, 0.95, -0.7), "metal", Color(0.7, 0.7, 0.7))

# ============================================================ atmosphere, monsters, loot
static func _floor_dressing(c: Ctx, j: int, rooms: Array) -> void:
	var y := fy(j)
	# litter + debris along the corridor
	for k in rng.randi_range(4, 9):
		var p := Vector3(rng.randf_range(c.cx1 + 0.5, c.xv0 - 0.5), y + 0.06, rng.randf_range(-CORR + 0.3, CORR - 0.3))
		var r := rng.randf()
		if r < 0.5:
			_box(c, Vector3(0.21, 0.01, 0.29), p, "plaster", Color(0.9, 0.88, 0.82), false, Vector3(0, rng.randf() * PI, 0))
		elif r < 0.8:
			_box(c, Vector3(rng.randf_range(0.2, 0.6), rng.randf_range(0.1, 0.3), rng.randf_range(0.2, 0.5)), p, "concrete", Color(0.6, 0.58, 0.55), false, Vector3(rng.randf(), rng.randf() * PI, rng.randf()))
		else:
			_box(c, Vector3(0.6, 0.6, 0.012), p + Vector3(0, 0.1, 0), "ceiling", Color(0.8, 0.8, 0.76), false, Vector3(PI * 0.5 + rng.randf_range(-0.3, 0.3), rng.randf() * PI, 0))
	# blood trail / smears
	if rng.randf() < 0.45:
		var bx := rng.randf_range(c.cx1 + 1.0, c.xv0 - 3.0)
		for k in rng.randi_range(3, 7):
			_box(c, Vector3(rng.randf_range(0.3, 0.8), 0.012, rng.randf_range(0.2, 0.5)), Vector3(bx + k * 0.7, y + 0.045, rng.randf_range(-0.5, 0.5)), "paint", Color(0.22, 0.02, 0.02), false, Vector3(0, rng.randf() * PI, 0))
	if rng.randf() < 0.25:
		Wasteland._corpse(c.b, _wp(c, Vector3(rng.randf_range(c.cx1 + 1.0, c.xv0 - 1.0), y + 0.04, rng.randf_range(-0.6, 0.6))), rng.randf() * TAU)
	# graffiti
	if rng.randf() < 0.4:
		var msgs := ["THEY HEAR YOU", "VENTS ARE SAFE", "NO WAY OUT", "STAY QUIET", "GOD LEFT", "LOOT IN THE SHAFT", "DON'T TAKE THE LIFT", "FLOOR %d CLEAR?" % (j + 1), "RUN", "MOM I'M SORRY"]
		var gx := rng.randf_range(c.cx1 + 2.0, c.xv0 - 2.0)
		var gs := 1.0 if rng.randf() < 0.5 else -1.0
		_label(c, msgs[rng.randi() % msgs.size()], Vector3(gx, y + 1.5, gs * (CORR - 0.09)), PI if gs > 0.0 else 0.0, [Color(0.6, 0.05, 0.03), Color(0.1, 0.1, 0.1), Color(0.75, 0.6, 0.1)][rng.randi() % 3], 56, 22.0)
	# water stains / mould on the corridor walls
	for k in 2:
		var mx := rng.randf_range(c.cx1 + 1.0, c.xv0 - 1.0)
		var ms := 1.0 if k == 0 else -1.0
		_box(c, Vector3(rng.randf_range(0.8, 2.0), rng.randf_range(0.6, 1.8), 0.01), Vector3(mx, y + 2.6, ms * (CORR - 0.08)), "plaster", Color(0.3, 0.32, 0.22), false)
	# hanging cables from the ceiling
	for k in rng.randi_range(1, 3):
		var hx := rng.randf_range(c.cx1 + 1.0, c.xv0 - 1.0)
		_box(c, Vector3(0.02, rng.randf_range(0.6, 1.5), 0.02), Vector3(hx, y + DUCT_Y - 0.6, rng.randf_range(-1.1, 1.1)), "rubber", Color(0.1, 0.1, 0.1), false, Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)))
	# room clutter
	for rm in rooms:
		var r: Rect2 = rm.rect
		if r.size.x < 2.0:
			continue
		for k in rng.randi_range(1, 4):
			var p := Vector3(r.position.x + rng.randf_range(0.4, r.size.x - 0.4), y + 0.06, r.position.y + rng.randf_range(0.4, r.size.y - 0.4))
			_box(c, Vector3(0.21, 0.01, 0.29), p, "plaster", Color(0.88, 0.86, 0.8), false, Vector3(0, rng.randf() * PI, 0))
		if rng.randf() < 0.2:
			Wasteland._corpse(c.b, _wp(c, Vector3(r.get_center().x + rng.randf_range(-1, 1), y + 0.04, r.get_center().y)), rng.randf() * TAU)
		if rng.randf() < 0.15 and not rm.lobby:
			# survivor barricade: sandbags at a window
			var wz := r.end.y - 0.6 if rm.side > 0.0 else r.position.y + 0.6
			for k in 4:
				_box(c, Vector3(0.75, 0.36, 0.42), Vector3(r.get_center().x - 1.1 + k * 0.75, y + 0.18 + (k % 2) * 0.0, wz), "sandbag", Color(0.8, 0.76, 0.62), true)
	# one live (flickering) light on some floors, a cold blue or sick yellow
	if rng.randf() < 0.45:
		var lp := Vector3(rng.randf_range(c.cx1 + 2.0, c.xv0 - 2.0), y + DUCT_Y - 0.4, 0)
		_light(c, lp, Color(0.75, 0.85, 1.0) if rng.randf() < 0.5 else Color(1.0, 0.85, 0.55), 10.0, rng.randf_range(0.5, 0.9), true)

static func _floor_population(c: Ctx, j: int, rooms: Array) -> void:
	var y := fy(j)
	var area := c.W * c.D
	var n := clampi(int(area / 220.0) + rng.randi_range(0, 1), 1, 4)
	for k in n:
		var kind := "walker"
		var r := rng.randf()
		if r < 0.28:
			kind = "runner"
		elif r < 0.33 and j >= 2:
			kind = "brute"
		elif r < 0.36:
			kind = "screamer"
		elif r < 0.39 and c.style in ["hospital", "police"]:
			kind = "bloater"
		var p := Vector3.ZERO
		if rng.randf() < 0.45 or rooms.is_empty():
			p = Vector3(rng.randf_range(c.cx1 + 1.0, c.xv0 - 1.0), y, rng.randf_range(-0.6, 0.6))
		else:
			var rm: Dictionary = rooms[rng.randi() % rooms.size()]
			var rr: Rect2 = rm.rect
			if rm.boarded or rr.size.x < 2.0 or rr.size.y < 2.0:
				continue
			p = Vector3(rr.get_center().x + rng.randf_range(-0.8, 0.8), y, rr.get_center().y)
		_mon(c, kind, p, 9.0)
	# hidden cache for this floor: the duct dead end, or the janitor closet
	if j % 2 == 0 or rng.randf() < 0.5:
		_cont(c, ["ammo_box", "military", "weapons", "cabin"][rng.randi() % 4], Vector3(c.cx1 + 0.95, y + DUCT_Y, 0.0), PI * 0.5, 2)
	else:
		_cont(c, ["ammo_box", "toolbox", "military"][rng.randi() % 3], Vector3(c.cx0 + 1.3, y, (c.iz0 + LIFT_Z0) * 0.5 if LIFT_Z0 - c.iz0 >= 1.6 else -CORR - 2.0), 0.0, 2)

# ============================================================ roof, shell
static func _roof(c: Ctx) -> void:
	var y := fy(c.floors)
	var holes := _slab_holes(c, c.floors)
	var rects := _rects_minus(Rect2(-c.hw, -c.hd, c.W, c.D), holes)
	_slab_rects(c, rects, y - 0.02, SLAB - 0.02, "concrete", Color(0.55, 0.54, 0.52))
	_slab_rects(c, _rects_minus(Rect2(-c.hw + 0.3, -c.hd + 0.3, c.W - 0.6, c.D - 0.6), holes), y + 0.01, 0.03, "asphalt", Color(0.42, 0.42, 0.44), false)
	# parapet with gaps (planks, fire escape)
	for face in ["+z", "-z", "+x", "-x"]:
		var g := _face_geo(c, face)
		var gaps: Array = []
		for gp in c.roof_gaps:
			if gp.side == face:
				var gw: float = gp.get("w", 1.6)
				gaps.append([float(gp.a) - gw * 0.5, float(gp.a) + gw * 0.5, 0.0, 1.2])
		_wall(c, g.axis, g.a0, g.a1, float(g.fixed) + float(g.out) * 0.0, y, 1.1, 0.3, c.facade, c.ftint.darkened(0.08), gaps)
		_box(c, _fs(g, float(g.a1) - float(g.a0) + 0.2, 0.12, 0.45), _fp(g, (float(g.a0) + float(g.a1)) * 0.5, y + 1.16, 0.05), "concrete", c.ftint.lightened(0.1), false)
	# stair bulkhead
	var lane := (c.floors - 1) % 2
	var arrive_hi := lane == 0
	var bh := 3.0
	var ct := Color(0.6, 0.59, 0.56)
	var zb := CORR + LANE * 2.0
	var door := [c.cx0 + RAMP0 + RAMP_L + 0.1, c.cx1 - 0.1, 0.0, DOOR_H] if arrive_hi else [c.cx0 + 0.1, c.cx0 + RAMP0 - 0.1, 0.0, DOOR_H]
	_wall(c, "x", c.cx0, c.cx1, CORR, y, bh, 0.2, "concrete", ct, [door])
	_wall(c, "x", c.cx0, c.cx1, zb, y, bh, 0.2, "concrete", ct)
	_wall(c, "z", CORR, zb, c.cx0 + 0.1, y, bh, 0.2, "concrete", ct)
	_wall(c, "z", CORR, zb, c.cx1, y, bh, 0.2, "concrete", ct)
	_box(c, Vector3(CORE_L + 0.2, 0.25, LANE * 2.0 + 0.4), Vector3(c.cx0 + CORE_L * 0.5, y + bh + 0.12, CORR + LANE), "concrete", ct.darkened(0.1))
	_box(c, Vector3(RAMP_L, bh, 0.12), Vector3(c.cx0 + RAMP0 + RAMP_L * 0.5, y + bh * 0.5, CORR + LANE), "concrete", ct)
	var rx := c.cx0 + RAMP0 if lane == 0 else c.cx0 + RAMP0 + RAMP_L
	_box(c, Vector3(0.08, 1.05, LANE), Vector3(rx, y + 0.52, CORR + lane * LANE + LANE * 0.5), "metal", Color(0.3, 0.3, 0.32))
	_label(c, "ROOF", Vector3(c.cx0 + CORE_L * 0.5, y + 2.6, CORR - 0.11), PI, Color(0.85, 0.85, 0.75), 60, 20.0)
	# lift machine room
	_box(c, Vector3(LIFT_W + 0.4, 2.2, -CORR - LIFT_Z0 + 0.4), Vector3(c.cx0 + LIFT_W * 0.5, y + 1.1, (LIFT_Z0 - CORR) * 0.5), "concrete", ct)
	# vent hood over the shaft: open toward the roof
	var mt := Color(0.55, 0.57, 0.6)
	for s in [-1.0, 1.0]:
		_box(c, Vector3(VENT, 1.6, 0.08), Vector3(c.xv0 + VENT * 0.5, y + 0.8, s * VENT * 0.5), "metal", mt)
	_box(c, Vector3(VENT + 0.3, 0.08, VENT + 0.3), Vector3(c.xv0 + VENT * 0.5, y + 1.64, 0), "metal", mt)
	_box(c, Vector3(0.08, 1.6, VENT), Vector3(c.ix1 + 0.04, y + 0.8, 0), "metal", mt)
	# props
	var props: Array = c.spec.get("roof_props", ["ac", "tank"] if rng.randf() < 0.5 else ["ac", "dish", "camp"])
	var area_r := Rect2(c.cx1 + 1.0, -c.hd + 1.0, c.xv0 - c.cx1 - 2.5, c.D - 2.0)
	for pr in props:
		var p := Vector3(area_r.position.x + rng.randf() * area_r.size.x, y, area_r.position.y + rng.randf() * area_r.size.y)
		if absf(p.z) < 1.4:
			p.z += 2.5 * signf(p.z + 0.01)
		match String(pr):
			"ac":
				for k in rng.randi_range(2, 4):
					var ap := Vector3(area_r.position.x + rng.randf() * area_r.size.x, y, area_r.position.y + rng.randf() * area_r.size.y)
					_box(c, Vector3(1.6, 1.1, 1.2), ap + Vector3(0, 0.55, 0), "corrugated", Color(0.62, 0.62, 0.6), true)
					_cyl(c, 0.45, 0.05, ap + Vector3(0, 1.13, 0), "metal", Color(0.2, 0.2, 0.2), false, 10)
			"tank":
				_cyl(c, 1.5, 3.0, p + Vector3(0, 3.6, 0), "wood", Color(0.45, 0.36, 0.28), true, 12)
				_cyl(c, 1.55, 0.6, p + Vector3(0, 5.4, 0), "metal", Color(0.3, 0.3, 0.3), false, 12, Vector3.ZERO)
				for s in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(-1, 0, 1), Vector3(1, 0, 1)]:
					_box(c, Vector3(0.15, 2.1, 0.15), p + s * 0.9 + Vector3(0, 1.05, 0), "rusty", Color(0.4, 0.32, 0.25), true)
			"dish":
				_box(c, Vector3(0.12, 1.4, 0.12), p + Vector3(0, 0.7, 0), "metal", Color(0.5, 0.5, 0.5), false)
				_cyl(c, 0.9, 0.1, p + Vector3(0, 1.5, 0), "metal", Color(0.75, 0.75, 0.72), false, 12, Vector3(0.9, rng.randf() * TAU, 0))
			"antenna":
				_box(c, Vector3(0.2, 9.0, 0.2), p + Vector3(0, 4.5, 0), "metal", Color(0.4, 0.4, 0.42), false)
				var bl := c.b.light(_wp(c, p + Vector3(0, 9.1, 0)), Color(1.0, 0.1, 0.05), 5.0, 1.8)
				bl.distance_fade_enabled = false
				c.w._flicker.append({"l": bl, "base": 1.8})
			"camp":
				_box(c, Vector3(2.4, 0.04, 2.0), p + Vector3(0, 1.3, 0), "carpet", Color(0.3, 0.38, 0.5), false, Vector3(0.0, rng.randf(), 0.25))
				_box(c, Vector3(0.8, 0.12, 1.9), p + Vector3(0.3, 0.07, 0), "carpet", Color(0.35, 0.3, 0.2), false)
				_cont(c, ["crate", "cabin", "ammo_box"][rng.randi() % 3], p + Vector3(-1.2, 0, 0.5), rng.randf() * TAU, 1)
				for k in 6:
					_box(c, Vector3(0.75, 0.36, 0.42), p + Vector3(-1.5 + k * 0.6, 0.18, -1.6), "sandbag", Color(0.8, 0.76, 0.62), true)
			"billboard":
				var bp := Vector3(0, y, c.hd - 1.0)
				for s in [-4.0, 4.0]:
					_box(c, Vector3(0.25, 6.0, 0.25), bp + Vector3(s, 3.0, 0), "rusty", Color(0.35, 0.3, 0.25), true)
				_box(c, Vector3(11.0, 4.0, 0.2), bp + Vector3(0, 5.2, 0), "metal", Color(0.12, 0.1, 0.12), true)
				_label(c, String(c.spec.get("billboard", "REPENT")), bp + Vector3(0, 5.3, 0.12), 0.0, Color(0.95, 0.85, 0.7), 260, 220.0)
	if rng.randf() < 0.35:
		_mon(c, "runner", Vector3(area_r.get_center().x, y, area_r.get_center().y), 12.0)
	_roof_clutter(c)

static func _shell(c: Ctx) -> void:
	var y := fy(c.floors)
	# a closed slab over the last explorable floor
	_box(c, Vector3(c.W, SLAB, c.D), Vector3(0, y - SLAB * 0.5 - 0.02, 0), "concrete", Color(0.55, 0.54, 0.52))
	var sh: float = c.spec.get("shell", 20.0)
	var glass: Color = [Color(0.55, 0.7, 0.85), Color(0.6, 0.62, 0.66), Color(0.75, 0.6, 0.45), Color(0.5, 0.65, 0.6)][rng.randi() % 4]
	var lean: bool = c.spec.get("lean", false)
	var straight := sh * (0.6 if lean else 1.0)
	_box(c, Vector3(c.W, straight, c.D), Vector3(0, y + straight * 0.5, 0), "windows", glass)
	c.b.occluder(Vector3(c.W - 0.4, straight - 0.4, c.D - 0.4), c.T * Vector3(0, y + straight * 0.5, 0), Vector3(0, c.yaw, 0))
	var k := 1
	while k * FH * 3.0 < straight:
		_box(c, Vector3(c.W + 0.4, 0.5, c.D + 0.4), Vector3(0, y + k * FH * 3.0, 0), "concrete", c.ftint, false)
		k += 1
	var top := y + straight
	if lean:
		var lh := sh - straight
		var ang := rng.randf_range(0.1, 0.16) * (1.0 if rng.randf() < 0.5 else -1.0)
		var pivot := Vector3(c.hw * signf(ang), top, 0)
		var basis := Basis(Vector3(0, 0, 1), ang)
		var center := pivot + basis * Vector3(-c.hw * signf(ang), lh * 0.5, 0)
		_box(c, Vector3(c.W, lh, c.D), center, "windows", glass.darkened(0.1), true, Vector3(0, 0, ang))
		for i in 10:
			_box(c, Vector3(rng.randf_range(1, 3), rng.randf_range(0.5, 2), rng.randf_range(1, 3)), Vector3(rng.randf_range(-c.hw, c.hw), top + rng.randf_range(-1, 1), rng.randf_range(-c.hd, c.hd)), "concrete", c.ftint, false, Vector3(rng.randf(), rng.randf(), rng.randf()))
		top = center.y + lh * 0.5
	else:
		_box(c, Vector3(c.W + 0.4, 1.0, c.D + 0.4), Vector3(0, top + 0.5, 0), "concrete", c.ftint)
		_box(c, Vector3(4, 3, 4), Vector3(c.hw * 0.4, top + 2.5, -c.hd * 0.3), "concrete", c.ftint)
		_box(c, Vector3(0.3, 12.0, 0.3), Vector3(-c.hw * 0.5, top + 7.0, c.hd * 0.3), "metal", Color(0.5, 0.5, 0.5), false)
		var beacon := c.b.light(_wp(c, Vector3(-c.hw * 0.5, top + 13.2, c.hd * 0.3)), Color(1.0, 0.1, 0.05), 6.0, 2.0)
		beacon.distance_fade_enabled = false
		c.w._flicker.append({"l": beacon, "base": 2.0})
		_box(c, Vector3(0.3, 0.3, 0.3), Vector3(-c.hw * 0.5, top + 13.1, c.hd * 0.3), "neon_red", Color(1, 1, 1), false)
	c.info["shell_top"] = top

# ============================================================ fire escape
static func _fire_escape(c: Ctx) -> void:
	var face := c.fire_escape
	var out := 1.0 if face == "+z" else -1.0
	var zf := c.hd * out
	var a := c.fe_a
	var mt := Color(0.25, 0.22, 0.2)
	var top_j := c.floors - 1
	var lad_x0 := a + 1.0
	var lad_x1 := a + 2.1
	for j in range(1, top_j + 1):
		var y := fy(j)
		# grating platform with a hatch hole over the ladder end
		_box(c, Vector3(lad_x0 - (a - 2.2), 0.07, 1.3), Vector3((a - 2.2 + lad_x0) * 0.5, y - 0.05, zf + out * 0.68), "grate", mt)
		_box(c, Vector3(0.05, 1.0, 1.3), Vector3(a - 2.2, y + 0.5, zf + out * 0.68), "metal", mt)
		_box(c, Vector3(4.3, 0.05, 0.05), Vector3(a - 0.05, y + 1.0, zf + out * 1.32), "metal", mt)
		_box(c, Vector3(4.3, 0.05, 0.05), Vector3(a - 0.05, y + 0.5, zf + out * 1.32), "metal", mt)
		_box(c, Vector3(4.3, 1.0, 0.05), Vector3(a - 0.05, y + 0.5, zf + out * 1.33), "chain", Color(0.4, 0.38, 0.35), true)
		# brackets
		for s in [a - 1.8, a + 1.8]:
			_box(c, Vector3(0.06, 0.06, 1.5), Vector3(s, y - 0.4, zf + out * 0.6), "metal", mt, false, Vector3(out * 0.5, 0, 0))
	# one continuous ladder from the street to the top platform (or the roof)
	var top := fy(top_j) + 1.2
	if c.roof:
		top = fy(c.floors) + 1.3
	for s in [lad_x0 + 0.15, lad_x1 - 0.15]:
		_box(c, Vector3(0.05, top - 0.4, 0.05), Vector3(s, (top + 0.4) * 0.5, zf + out * 0.45), "metal", mt, false)
	var ry := 0.6
	while ry < top:
		_box(c, Vector3(lad_x1 - lad_x0 - 0.3, 0.04, 0.04), Vector3((lad_x0 + lad_x1) * 0.5, ry, zf + out * 0.45), "metal", mt, false)
		ry += 0.33
	var zmin := minf(zf, zf + out * 1.3)
	_ladder(c, AABB(Vector3(lad_x0, 0.0, zmin), Vector3(lad_x1 - lad_x0, top + 1.0, 1.3)))

# ============================================================ exterior dressing
static func _exterior(c: Ctx) -> void:
	var top := fy(c.floors)
	# floor ledges + corner quoins + cornice
	for j in range(1, c.floors + 1):
		var y := fy(j)
		for face in ["+z", "-z", "+x", "-x"]:
			var g := _face_geo(c, face)
			_box(c, _fs(g, float(g.a1) - float(g.a0) + 0.3, 0.22, 0.12), _fp(g, (float(g.a0) + float(g.a1)) * 0.5, y - SLAB * 0.5, EXT * 0.5 + 0.06), "concrete", c.ftint.lightened(0.12), false)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(c, Vector3(0.5, top, 0.5), Vector3(sx * (c.hw - 0.2), top * 0.5, sz * (c.hd - 0.2)), c.facade, c.ftint.darkened(0.12), false)
	# name sign / neon
	if c.spec.has("name"):
		var sc: String = c.spec.get("sign_col", "white")
		# most signs died with the grid; a few still buzz off some scavenged battery
		var lit := rng.randf() < 0.6
		var hs := absf(sin(c.T.origin.x * 3.17 + c.T.origin.z * 1.31) * 9137.0)
		var dead := not lit or hs - floorf(hs) < 0.45
		var nt := c.b.neon_text(String(c.spec.name), _wp(c, Vector3((c.cx1 + c.ix1) * 0.5, fy(1) - 0.58, c.hd + 0.25)), c.yaw, sc, int(c.spec.get("sign_size", 110)), lit, dead)
		nt.visibility_range_end = 160.0
	if c.style == "shop" or c.spec.get("awning", false):
		var ax := (c.cx1 + c.ix1) * 0.5
		var at := Color.from_hsv(rng.randf(), 0.55, 0.5)
		_box(c, Vector3(c.ix1 - c.cx1, 0.06, 1.8), Vector3(ax, HEAD + 0.35, c.hd + 0.85), "carpet", at, false, Vector3(-0.3, 0, 0))
		for k in 3:
			_box(c, Vector3(0.04, 0.04, 1.8), Vector3(c.cx1 + (k + 0.5) * (c.ix1 - c.cx1) / 3.0, HEAD + 0.3, c.hd + 0.85), "metal", Color(0.3, 0.3, 0.3), false, Vector3(-0.3, 0, 0))
	# drainpipe
	_box(c, Vector3(0.14, top, 0.14), Vector3(c.hw - 0.6, top * 0.5, c.hd + 0.08), "rusty", Color(0.4, 0.35, 0.3), false)
	# doorstep under each ground-floor door + a light over the entrance
	for face in ["+z", "-z"]:
		var bays: Array = c.bays.get("%s|0" % face, [])
		var g := _face_geo(c, face)
		for bay in bays:
			if bay.state == "door":
				_box(c, _fs(g, 2.8, 0.12, 1.0), _fp(g, bay.mid, GROUND - 0.06, EXT * 0.5 + 0.5), "concrete", Color(0.6, 0.58, 0.55), false)
				_box(c, _fs(g, 2.8, 0.08, 0.9), _fp(g, bay.mid, HEAD + 0.25, EXT * 0.5 + 0.45), "metal", Color(0.3, 0.3, 0.32), false)
	_decay(c)
	# graffiti on the street face
	if rng.randf() < 0.6:
		var tags := ["THE DEAD WALK", "EVAC ->", "HELP", "NO MORE", "INFECTED", "QUARANTINE", "SAFE ZONE GONE", "ROT", "LIARS"]
		_label(c, tags[rng.randi() % tags.size()], Vector3(rng.randf_range(c.cx0 + 2.0, c.ix1 - 2.0), 1.3, c.hd + 0.03), 0.0, [Color(0.75, 0.1, 0.05), Color(0.1, 0.5, 0.75), Color(0.85, 0.75, 0.1), Color(0.95, 0.95, 0.9)][rng.randi() % 4], 90, 45.0)

# Weathering on the outside of a building: soot over burnt-out windows, dead creeper
# climbing from the pavement, scavenger paint by the doors, rubble shed at the foot of
# the walls. Cosmetic, with its own RNG so the interior layout stream is untouched.
static func _decay(c: Ctx) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = int(c.T.origin.x * 13.0 + c.T.origin.z * 7.0) + c.floors * 101
	var top := fy(c.floors)
	var soot := Color(0.03, 0.028, 0.026)
	for face in ["+z", "-z", "+x", "-x"]:
		var g := _face_geo(c, face)
		var a0: float = g.a0
		var a1: float = g.a1
		var nl := Vector3(0, 0, float(g.out)) if g.axis == "x" else Vector3(float(g.out), 0, 0)
		var nw := (c.T.basis * nl).normalized()
		var surf := EXT * 0.5 + 0.03
		# fire went through some of the open windows and licked up the wall
		for j in c.floors:
			var bays: Array = c.bays.get("%s|%d" % [face, j], [])
			for bay in bays:
				if bay.state != "window" or String(bay.treat) != "open" or r.randf() > 0.2:
					continue
				var bw: float = float(bay.e) - float(bay.s) - 0.7
				var y := fy(j)
				_box(c, _fs(g, bw * 1.05, 1.5, 0.03), _fp(g, bay.mid, y + HEAD + 0.6, surf), "rubber", soot, false)
				_box(c, _fs(g, bw * 0.7, 1.4, 0.03), _fp(g, float(bay.mid) + r.randf_range(-0.3, 0.3), y + HEAD + 1.9, surf + 0.005), "rubber", soot.lightened(0.03), false)
				_box(c, _fs(g, bw * 0.35, 1.2, 0.03), _fp(g, float(bay.mid) + r.randf_range(-0.4, 0.4), y + HEAD + 3.0, surf + 0.01), "rubber", soot.lightened(0.05), false)
		# creeper, mostly dead, working its way up from the pavement
		if r.randf() < 0.45:
			var ca := r.randf_range(a0 + 2.5, a1 - 2.5)
			Wasteland.creeper(c.b, r, _wp(c, _fp(g, ca, 0.1, EXT * 0.5)), nw, r.randf_range(2.5, 6.0), minf(top - 0.5, r.randf_range(3.5, 11.0)))
		# marks left by whoever cleared the place: X, arrow, tally, keep-out
		if r.randf() < 0.5 and c.style != "shop":
			# small, at hand height, on the band under the sills (never across a doorway)
			var pa := r.randf_range(a0 + 1.5, a1 - 1.5)
			var bays0: Array = c.bays.get("%s|0" % face, [])
			var ok := true
			for bay in bays0:
				if bay.state == "door" and pa > float(bay.s) - 0.5 and pa < float(bay.e) + 0.5:
					ok = false
			if ok:
				Wasteland.paint_mark(c.b, r, _wp(c, _fp(g, pa, GROUND + 0.47, EXT * 0.5)), nw, -1, r.randf_range(0.45, 0.6))
		if c.floors >= 2 and r.randf() < 0.22:
			# big, sprayed from a truck roof onto the band above the ground-floor windows
			Wasteland.paint_mark(c.b, r, _wp(c, _fp(g, r.randf_range(a0 + 2.5, a1 - 2.5), GROUND + HEAD + 1.05, EXT * 0.5)), nw, -1, r.randf_range(0.95, 1.3))
		# masonry shed at the foot of the wall
		for k in r.randi_range(0, 2):
			var ra := r.randf_range(a0 + 1.0, a1 - 1.0)
			var rp := _wp(c, _fp(g, ra, GROUND, EXT * 0.5 + r.randf_range(0.5, 1.3)))
			Wasteland.rubble_heap(c.b, r, rp, r.randf_range(0.4, 0.75), c.facade if c.facade != "plaster" else "concrete", c.ftint)
	# the shell of a tall tower: blown-out bays and long burn scars break up the glass
	if not c.roof:
		var sh: float = c.spec.get("shell", 20.0)
		if not c.spec.get("lean", false):
			for face in ["+z", "-z", "+x", "-x"]:
				var g2 := _face_geo(c, face)
				var len2: float = float(g2.a1) - float(g2.a0)
				for k in r.randi_range(2, 5):
					var sa := r.randf_range(float(g2.a0) + 2.0, float(g2.a1) - 2.0)
					var sy := top + r.randf_range(2.0, maxf(3.0, sh - 4.0))
					var sw := snappedf(r.randf_range(2.0, minf(9.0, len2 * 0.5)), 1.6)
					var shh := snappedf(r.randf_range(2.0, 6.0), 2.1)
					# the bay itself: black, a floor edge showing through
					_box(c, _fs(g2, sw, shh, 0.04), _fp(g2, sa, sy, EXT * 0.5 + 0.03), "rubber", Color(0.02, 0.02, 0.022), false)
					_box(c, _fs(g2, sw + 0.3, 0.3, 0.3), _fp(g2, sa, sy - shh * 0.5, EXT * 0.5 + 0.05), "concrete", c.ftint.darkened(0.25), false)
					# and the scorch running up from it
					if r.randf() < 0.7:
						_box(c, _fs(g2, sw * 0.8, r.randf_range(2.0, 6.0), 0.03), _fp(g2, sa + r.randf_range(-0.5, 0.5), sy + shh * 0.5 + 1.4, EXT * 0.5 + 0.025), "rubber", soot.lightened(0.02), false)

# Roof clutter: aerials on guy wires, vent stacks, a ragged parapet line.
static func _roof_clutter(c: Ctx) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = int(c.T.origin.x * 29.0 - c.T.origin.z * 3.0) + c.floors * 57
	var y := fy(c.floors)
	var x0 := c.cx1 + 1.5
	var x1 := c.xv0 - 2.0
	for k in r.randi_range(1, 3):
		var p := Vector3(r.randf_range(x0, x1), y, r.randf_range(-c.hd + 1.2, c.hd - 1.2))
		var h := r.randf_range(3.0, 6.5)
		var lean := Vector3(r.randf_range(-0.08, 0.08), 0, r.randf_range(-0.08, 0.08))
		_box(c, Vector3(0.05, h, 0.05), p + Vector3(0, h * 0.5, 0), "metal", Color(0.36, 0.36, 0.38), false, lean)
		for q in r.randi_range(2, 4):
			_box(c, Vector3(r.randf_range(0.6, 1.4), 0.03, 0.03), p + Vector3(0, h - 0.3 - q * 0.35, 0), "metal", Color(0.36, 0.36, 0.38), false, Vector3(0, r.randf() * PI, 0))
		Wasteland.cable(c.b, _wp(c, p + Vector3(0, h * 0.8, 0)), _wp(c, p + Vector3(r.randf_range(1.5, 2.5) * (1.0 if r.randf() < 0.5 else -1.0), 0.05, r.randf_range(-1.5, 1.5))), 0.01, 0.012, 2, Color(0.2, 0.2, 0.2))
	for k in r.randi_range(2, 5):
		var vp := Vector3(r.randf_range(x0, x1), y, r.randf_range(-c.hd + 1.0, c.hd - 1.0))
		_cyl(c, 0.14, r.randf_range(0.5, 1.3), vp + Vector3(0, 0.4, 0), "rusty", Color(0.42, 0.4, 0.38), false, 7)
		if r.randf() < 0.5:
			_cyl(c, 0.2, 0.08, vp + Vector3(0, 1.05, 0), "rusty", Color(0.3, 0.28, 0.26), false, 7)
	# bits of the parapet coping knocked loose, rubble where they landed
	for k in r.randi_range(2, 5):
		var along := r.randf_range(-c.hw + 1.0, c.hw - 1.0)
		var sz := c.hd - 0.15
		if r.randf() < 0.5:
			sz = -sz
		_box(c, Vector3(r.randf_range(0.4, 0.9), 0.14, 0.4), Vector3(along, y + 1.28, sz), "concrete", c.ftint.darkened(0.1), false, Vector3(r.randf_range(-0.3, 0.3), r.randf(), r.randf_range(-0.3, 0.3)))
		_box(c, Vector3(r.randf_range(0.3, 0.6), 0.2, 0.35), Vector3(along + r.randf_range(-0.5, 0.5), y + 0.12, sz - signf(sz) * 0.7), c.facade if c.facade != "plaster" else "concrete", c.ftint.darkened(0.15), false, Vector3(r.randf(), r.randf(), r.randf()))

# ============================================================ links between buildings
# Enclosed glass skybridge between two floor-level portal points (axis aligned).
static func skybridge(w: World, b: WorldBuilder, p0: Vector3, p1: Vector3, broken := false) -> void:
	var c := Ctx.new()
	c.w = w
	c.b = b
	var d := p1 - p0
	var along_x := absf(d.x) > absf(d.z)
	c.yaw = 0.0 if along_x else PI * 0.5
	var mid := (p0 + p1) * 0.5
	c.T = Transform3D(Basis(Vector3.UP, c.yaw), Vector3(mid.x, minf(p0.y, p1.y), mid.z))
	var length := Vector2(d.x, d.z).length()
	var hl := length * 0.5
	var wd := 3.0
	var hh := 3.0
	var ft := Color(0.5, 0.5, 0.52)
	if broken:
		# a gap mid-span with a single plank across
		_box(c, Vector3(hl - 1.6, 0.3, wd), Vector3(-hl * 0.5 - 0.8, -0.15, 0), "concrete", ft)
		_box(c, Vector3(hl - 1.6, 0.3, wd), Vector3(hl * 0.5 + 0.8, -0.15, 0), "concrete", ft)
		_box(c, Vector3(4.0, 0.08, 0.35), Vector3(0, 0.0, 0.4), "wood", Color(0.5, 0.4, 0.3))
	else:
		_box(c, Vector3(length, 0.3, wd), Vector3(0, -0.15, 0), "concrete", ft)
		_box(c, Vector3(length, 0.02, wd - 0.3), Vector3(0, 0.01, 0), "linoleum", Color(0.7, 0.7, 0.68), false)
	_box(c, Vector3(length, 0.25, wd + 0.2), Vector3(0, hh + 0.12, 0), "metal", Color(0.4, 0.42, 0.45))
	for s in [-1.0, 1.0]:
		_box(c, Vector3(length, 0.9, 0.12), Vector3(0, 0.45, s * wd * 0.5), "metal", Color(0.4, 0.42, 0.45))
		var x := -hl
		var bw := 2.4
		while x < hl - 0.1:
			var e := minf(hl, x + bw)
			_box(c, Vector3(0.12, hh - 0.9, 0.14), Vector3(x, 0.9 + (hh - 0.9) * 0.5, s * wd * 0.5), "metal", Color(0.35, 0.37, 0.4))
			if rng.randf() < 0.55:
				_brk(c, "glass", Vector3(e - x - 0.12, hh - 0.95, 0.04), Vector3((x + e) * 0.5, 0.9 + (hh - 0.9) * 0.5, s * wd * 0.5), "glass_tint", Color(0.5, 0.65, 0.68))
			x = e
	# support struts from below
	for s in [-hl * 0.5, hl * 0.5]:
		_box(c, Vector3(0.25, 0.25, 4.0), Vector3(s, -1.6, 0), "metal", Color(0.35, 0.35, 0.37), false, Vector3(0.7, 0, 0))

# Planks laid between two roof parapet gaps.
static func planks(b: WorldBuilder, p0: Vector3, p1: Vector3) -> void:
	var d := p1 - p0
	var flat := Vector2(d.x, d.z).length()
	var yaw := atan2(d.x, d.z)
	var pitch := -atan2(d.y, flat)
	var mid := (p0 + p1) * 0.5
	var basis := Basis.from_euler(Vector3(pitch, yaw, 0))
	for k in 3:
		var off := basis * Vector3((k - 1) * 0.34, 0, 0)
		b.box(Vector3(0.3, 0.07, d.length() + 1.2), mid + off + Vector3(0, 0.05, 0), "wood", Vector3(pitch, yaw, rng.randf_range(-0.02, 0.02)), true, Color.from_hsv(0.08, 0.35, rng.randf_range(0.42, 0.58)))
