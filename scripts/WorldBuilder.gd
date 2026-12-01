class_name WorldBuilder
extends RefCounted
# Static-geometry batcher. Every box/cylinder is merged into one mesh per
# (material, 64 m chunk, size class) and gets a collision shape on a per-chunk
# StaticBody3D. Thousands of props become a few dozen draw calls.
# Materials are triplanar (no UVs needed) and tinted per box via vertex color.

const CHUNK := 64.0
var root: Node3D
var mats := {}
var batches := {}
var bodies := {}
var lights := 0
var breakables := {}
# Interior mode: geometry goes into finer-grained batches that cast no shadows and
# are culled with distance (room walls, furniture, ducts are never seen from afar).
var interior := false
const CHUNK_I := 32.0   # key|chunk -> {"key", "items": [[Breakable, Transform3D, Color]]}

# face normal, U, V with N = U x V; corners wound clockwise for Godot front faces
const FACES := [
	[Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)],
	[Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)],
	[Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)],
	[Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)],
	[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
	[Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0)],
]

const MAT_DEFS := {
	"concrete": ["concrete", 0.9, 0.0, 0.22],
	"plaster": ["plaster", 0.92, 0.0, 0.3],
	"brick": ["brick", 0.9, 0.0, 0.278],
	"asphalt": ["asphalt", 0.95, 0.0, 0.16],
	"cobble": ["cobble", 0.9, 0.0, 0.3],
	"tile": ["tile", 0.35, 0.0, 0.35],
	"wood": ["wood", 0.85, 0.0, 0.4],
	"rusty": ["rusty_metal", 0.75, 0.5, 0.35],
	"corrugated": ["corrugated", 0.7, 0.55, 0.35],
	"metal": ["rusty_metal", 0.4, 0.85, 0.5],
	"windows": ["windows", 0.3, 0.4, 0.06],
	"sandbag": ["sandbag", 0.95, 0.0, 0.6],
	"chain": ["chain", 0.6, 0.7, 0.8],
	"dust": ["dust", 0.95, 0.0, 0.12],
	"grass": ["grass", 0.95, 0.0, 0.1],
	"bark": ["bark", 0.95, 0.0, 0.6],
	"leaves": ["leaves", 0.9, 0.0, 0.8],
	"rock": ["rock", 0.9, 0.0, 0.18],
	"carpet": ["carpet", 0.97, 0.0, 0.45],
	"linoleum": ["linoleum", 0.5, 0.0, 0.42],
	"parquet": ["parquet", 0.55, 0.0, 0.4],
	"wallpaper": ["wallpaper", 0.85, 0.0, 1.5],
	"terrazzo": ["terrazzo", 0.3, 0.0, 1.1],
	"ceiling": ["ceiling_tile", 0.95, 0.0, 0.42],
	"grate": ["grate", 0.5, 0.75, 0.9],
	"rubber": ["", 0.95, 0.0, 1.0],
	"paint": ["", 0.6, 0.2, 1.0],
}

# Weathering per surface (see Shaders.surface_shader): macro drift, second-scale
# detail blend (only for surfaces with no regular pattern), ground grime, rain
# streaks, settled dust, fine grain, paint fade.
const SURF := {
	"concrete": {"macro": 0.34, "grime": 0.7, "streak": 0.65, "dust": 0.35, "normal": 1.3},
	"plaster": {"macro": 0.3, "detail": 0.5, "grime": 0.8, "streak": 0.7, "dust": 0.25},
	"brick": {"macro": 0.36, "grime": 0.75, "streak": 0.6, "dust": 0.2, "normal": 1.5},
	"asphalt": {"macro": 0.3, "detail": 0.6, "grime": 0.0, "streak": 0.0, "dust": 0.55, "grain": 0.1},
	"cobble": {"macro": 0.3, "grime": 0.2, "streak": 0.0, "dust": 0.35},
	"tile": {"macro": 0.3, "grime": 0.75, "streak": 0.65, "dust": 0.3, "grain": 0.06},
	"wood": {"macro": 0.3, "grime": 0.55, "streak": 0.45, "dust": 0.2},
	"rusty": {"macro": 0.3, "detail": 0.45, "grime": 0.5, "streak": 0.55, "dust": 0.3},
	"corrugated": {"macro": 0.32, "grime": 0.6, "streak": 0.7, "dust": 0.2, "normal": 1.6},
	"metal": {"macro": 0.25, "detail": 0.45, "grime": 0.35, "streak": 0.4, "dust": 0.25},
	"sandbag": {"macro": 0.25, "grime": 0.6, "streak": 0.2, "dust": 0.3},
	"dust": {"macro": 0.3, "detail": 0.5, "grime": 0.0, "streak": 0.0, "dust": 0.0},
	"grass": {"macro": 0.3, "detail": 0.5, "grime": 0.0, "streak": 0.0, "dust": 0.0},
	"bark": {"macro": 0.25, "grime": 0.3, "streak": 0.0, "dust": 0.0},
	"leaves": {"macro": 0.3, "grime": 0.0, "streak": 0.0, "dust": 0.0},
	"rock": {"macro": 0.3, "detail": 0.5, "grime": 0.3, "streak": 0.35, "dust": 0.3},
	"carpet": {"macro": 0.22, "grime": 0.3, "streak": 0.0, "dust": 0.3},
	"linoleum": {"macro": 0.32, "grime": 0.6, "streak": 0.3, "dust": 0.5},
	"parquet": {"macro": 0.2, "grime": 0.3, "streak": 0.0, "dust": 0.3},
	"wallpaper": {"macro": 0.25, "grime": 0.5, "streak": 0.6, "dust": 0.0},
	"terrazzo": {"macro": 0.2, "grime": 0.5, "streak": 0.4, "dust": 0.3},
	"ceiling": {"macro": 0.22, "grime": 0.0, "streak": 0.3, "dust": 0.0},
	"grate": {"macro": 0.2, "grime": 0.3, "streak": 0.3, "dust": 0.1},
	"rubber": {"macro": 0.2, "grime": 0.35, "streak": 0.1, "dust": 0.4, "grain": 0.2},
	"paint": {"macro": 0.22, "grime": 0.4, "streak": 0.3, "dust": 0.3, "grain": 0.14, "fade": 0.7},
}

func _init(r: Node3D) -> void:
	root = r

func material(key: String) -> Material:
	if mats.has(key):
		return mats[key]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	if key.begins_with("neon_") or key.begins_with("glow_"):
		var c := _glow_color(key)
		m.albedo_color = c
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 3.2 if key.begins_with("neon_") else 1.6
		m.roughness = 0.3
		m.vertex_color_use_as_albedo = false
	elif key == "glass":
		m.albedo_color = Color(0.5, 0.65, 0.7, 0.28)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = 0.05
		m.metallic = 0.3
		m.vertex_color_use_as_albedo = false
	elif key == "glass_tint":
		# stained / dirty glass, tinted per instance: dark and reflective rather than
		# milky, so intact panes read as glass and not as paper
		m.albedo_color = Color(0.42, 0.44, 0.44, 0.62)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = 0.1
		m.metallic = 0.55
		m.emission_enabled = true
		m.emission = Color(0.03, 0.03, 0.028)
	elif key == "water":
		return Shaders.water_material(false)
	elif key == "puddle":
		# standing water: near-black, mirror smooth, picks up the sky and the lamps
		m.albedo_color = Color(0.12, 0.12, 0.1)
		m.roughness = 0.03
		m.metallic = 0.85
		m.metallic_specular = 0.8
		m.vertex_color_use_as_albedo = false
	elif key != "windows" and key != "chain":
		# every ordinary surface: the weathered world shader
		var sd: Array = MAT_DEFS.get(key, MAT_DEFS["concrete"])
		var sm := Shaders.surface_material(String(sd[0]), float(sd[1]), float(sd[2]), float(sd[3]), SURF.get(key, SURF["concrete"]))
		mats[key] = sm
		return sm
	else:
		var d: Array = MAT_DEFS.get(key, MAT_DEFS["concrete"])
		if d[0] != "":
			m.albedo_texture = Proc.tex(d[0])
			var nm := Proc.normal_tex(d[0])
			if nm != null:
				m.normal_enabled = true
				m.normal_texture = nm
				m.normal_scale = 1.2
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_scale = Vector3.ONE * float(d[3])
			m.uv1_triplanar_sharpness = 4.0
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m.roughness = d[1]
		m.metallic = d[2]
		var rt: Texture2D = Proc.rough_tex(d[0]) if d[0] != "" else null
		if rt != null:
			# per-pixel roughness: stains, rust and cracks catch light differently
			m.roughness_texture = rt
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			m.roughness = clampf(float(d[1]) + 0.1, 0.0, 1.0)
		if key == "windows":
			m.emission_enabled = true
			m.emission_texture = Proc.tex("windows_emit")
			m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			m.emission = Color(1.0, 0.75, 0.45)
			m.emission_energy_multiplier = 0.9
			m.roughness = 1.0
			m.metallic = 0.25
		if key == "chain":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.5
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mats[key] = m
	return m

func _glow_color(key: String) -> Color:
	match key.trim_prefix("neon_").trim_prefix("glow_"):
		"pink": return Color(1.0, 0.2, 0.7)
		"cyan": return Color(0.2, 0.9, 1.0)
		"purple": return Color(0.6, 0.25, 1.0)
		"yellow": return Color(1.0, 0.85, 0.25)
		"green": return Color(0.3, 1.0, 0.45)
		"red": return Color(1.0, 0.12, 0.1)
		"orange": return Color(1.0, 0.5, 0.15)
		"white": return Color(1.0, 0.97, 0.9)
		"blue": return Color(0.3, 0.45, 1.0)
	return Color(1, 1, 1)

func _batch(key: String, origin: Vector3, small: bool) -> Dictionary:
	var ch := CHUNK_I if interior else CHUNK
	var cx := int(floor(origin.x / ch))
	var cz := int(floor(origin.z / ch))
	var cy := int(floor(origin.y / 27.0)) if interior else 0
	# indoors small props and structure share one batch per cell: it all shares one
	# visibility range anyway, and splitting them doubled the draw calls downtown
	if interior:
		small = false
	var bk := "%s|%d|%d|%d|%s%s" % [key, cx, cz, cy, "s" if small else "b", "i" if interior else ""]
	if not batches.has(bk):
		batches[bk] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "i": PackedInt32Array(), "key": key, "small": small, "interior": interior}
	return batches[bk]

func _body(origin: Vector3, layer: int) -> StaticBody3D:
	var cx := int(floor(origin.x / CHUNK))
	var cz := int(floor(origin.z / CHUNK))
	var k := "%d|%d|%d" % [cx, cz, layer]
	if not bodies.has(k):
		var sb := StaticBody3D.new()
		sb.collision_layer = layer
		sb.collision_mask = 0
		sb.add_to_group("navsrc")
		root.add_child(sb)
		bodies[k] = sb
	return bodies[k]

# ---------- primitives ----------
func box(size: Vector3, pos: Vector3, key := "concrete", rot := Vector3.ZERO, collide := true, tint := Color(1, 1, 1), layer := 2) -> void:
	var xf := Transform3D(Basis.from_euler(rot), pos)
	add_box_mesh(size, xf, key, tint)
	if collide:
		add_box_col(size, xf, layer)

func add_box_mesh(size: Vector3, xf: Transform3D, key: String, tint := Color(1, 1, 1)) -> void:
	var small := size.x * size.y * size.z < 1.5 and maxf(size.x, maxf(size.y, size.z)) < 3.0
	var b := _batch(key, xf.origin, small)
	var hs := size * 0.5
	var v: PackedVector3Array = b.v
	var n: PackedVector3Array = b.n
	var c: PackedColorArray = b.c
	var idx: PackedInt32Array = b.i
	for f in FACES:
		var N: Vector3 = f[0]
		var U: Vector3 = f[1]
		var V: Vector3 = f[2]
		var base := v.size()
		var wn := (xf.basis * N).normalized()
		for s in [[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]:
			var local: Vector3 = (N + U * float(s[0]) + V * float(s[1])) * hs
			v.append(xf * local)
			n.append(wn)
			c.append(tint)
		idx.append(base); idx.append(base + 2); idx.append(base + 1)
		idx.append(base); idx.append(base + 3); idx.append(base + 2)
	b.v = v
	b.n = n
	b.c = c
	b.i = idx

func add_box_col(size: Vector3, xf: Transform3D, layer := 2) -> void:
	var sb := _body(xf.origin, layer)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.transform = xf
	sb.add_child(cs)

func cyl(r: float, h: float, pos: Vector3, key := "concrete", collide := true, tint := Color(1, 1, 1), segs := 10, rot := Vector3.ZERO, r_top := -1.0) -> void:
	var xf := Transform3D(Basis.from_euler(rot), pos)
	var rt := r if r_top < 0.0 else r_top
	var small := r < 0.6 and h < 3.0
	var b := _batch(key, pos, small)
	var v: PackedVector3Array = b.v
	var n: PackedVector3Array = b.n
	var c: PackedColorArray = b.c
	var idx: PackedInt32Array = b.i
	var hh := h * 0.5
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var p0b := Vector3(cos(a0) * r, -hh, sin(a0) * r)
		var p1b := Vector3(cos(a1) * r, -hh, sin(a1) * r)
		var p0t := Vector3(cos(a0) * rt, hh, sin(a0) * rt)
		var p1t := Vector3(cos(a1) * rt, hh, sin(a1) * rt)
		var nn := (xf.basis * Vector3(cos((a0 + a1) * 0.5), 0, sin((a0 + a1) * 0.5))).normalized()
		var base := v.size()
		for p in [p0b, p1b, p1t, p0t]:
			v.append(xf * p)
			n.append(nn)
			c.append(tint)
		idx.append(base); idx.append(base + 1); idx.append(base + 2)
		idx.append(base); idx.append(base + 2); idx.append(base + 3)
		# caps
		var up := (xf.basis * Vector3.UP).normalized()
		var cb := v.size()
		v.append(xf * Vector3(0, hh, 0)); v.append(xf * p0t); v.append(xf * p1t)
		for k in 3:
			n.append(up)
			c.append(tint)
		idx.append(cb); idx.append(cb + 1); idx.append(cb + 2)
		var cb2 := v.size()
		v.append(xf * Vector3(0, -hh, 0)); v.append(xf * p1b); v.append(xf * p0b)
		for k in 3:
			n.append(-up)
			c.append(tint)
		idx.append(cb2); idx.append(cb2 + 1); idx.append(cb2 + 2)
	b.v = v
	b.n = n
	b.c = c
	b.i = idx
	if collide:
		var sb := _body(pos, 2)
		var cs := CollisionShape3D.new()
		var sh := CylinderShape3D.new()
		sh.radius = maxf(r, rt)
		sh.height = h
		cs.shape = sh
		cs.transform = xf
		sb.add_child(cs)

# A sloped walkable ramp (visual steps optional) from p0 (bottom) to p1 (top).
func ramp(p0: Vector3, p1: Vector3, width: float, key := "concrete", steps := true, tint := Color(1, 1, 1)) -> void:
	var d := p1 - p0
	var flat := Vector2(d.x, d.z).length()
	var yaw := atan2(-d.x, -d.z)
	var pitch := atan2(d.y, flat)
	var mid := (p0 + p1) * 0.5
	var len := d.length()
	var xf := Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0)), mid)
	add_box_col(Vector3(width, 0.2, len), xf)
	if steps:
		var n_steps := int(maxf(2.0, absf(d.y) / 0.22))
		for i in n_steps:
			var t := (i + 0.5) / n_steps
			var sp := p0.lerp(p1, t)
			var sx := Transform3D(Basis.from_euler(Vector3(0, yaw, 0)), sp + Vector3(0, -absf(d.y) / n_steps * 0.5, 0))
			add_box_mesh(Vector3(width, absf(d.y) / n_steps, flat / n_steps + 0.02), sx, key, tint)
	else:
		add_box_mesh(Vector3(width, 0.2, len), xf, key, tint)

# Wall segment with an opening (door/storefront). Axis "x" runs along X.
func wall(a: Vector3, b2: Vector3, height: float, thick: float, key: String, tint := Color(1, 1, 1), openings: Array = []) -> void:
	var dir := b2 - a
	var length := Vector2(dir.x, dir.z).length()
	var yaw := atan2(dir.x, dir.z)
	var basis := Basis.from_euler(Vector3(0, yaw, 0))
	var cuts := openings.duplicate()
	cuts.sort_custom(func(p, q): return p[0] < q[0])
	var cursor := 0.0
	for o in cuts:
		var s: float = o[0] - o[1] * 0.5
		var e: float = o[0] + o[1] * 0.5
		var oh: float = o[2] if o.size() > 2 else height
		if s > cursor:
			_wall_piece(a, basis, cursor, s, 0.0, height, thick, key, tint)
		if oh < height:
			_wall_piece(a, basis, s, e, oh, height, thick, key, tint)
		cursor = e
	if cursor < length:
		_wall_piece(a, basis, cursor, length, 0.0, height, thick, key, tint)

func _wall_piece(a: Vector3, basis: Basis, s: float, e: float, y0: float, y1: float, thick: float, key: String, tint: Color) -> void:
	var len := e - s
	if len <= 0.01 or y1 - y0 <= 0.01:
		return
	var center := a + basis * Vector3(0, (y0 + y1) * 0.5, (s + e) * 0.5)
	var xf := Transform3D(basis, center)
	var size := Vector3(thick, y1 - y0, len)
	add_box_mesh(size, xf, key, tint)
	add_box_col(size, xf)

# ---------- occlusion: big solid boxes hide whatever is behind them ----------
func occluder(size: Vector3, pos: Vector3, rot := Vector3.ZERO) -> void:
	var oi := OccluderInstance3D.new()
	var bo := BoxOccluder3D.new()
	bo.size = size
	oi.occluder = bo
	root.add_child(oi)
	oi.position = pos
	oi.rotation = rot

# ---------- lights (budgeted) ----------
func light(pos: Vector3, col: Color, rng := 8.0, energy := 1.5, shadow := false) -> OmniLight3D:
	lights += 1
	var l := OmniLight3D.new()
	l.light_color = col
	l.omni_range = rng
	l.light_energy = energy
	l.shadow_enabled = shadow
	l.distance_fade_enabled = true
	l.distance_fade_begin = 55.0
	l.distance_fade_length = 20.0
	root.add_child(l)
	l.position = pos
	return l

# Lit signs still running off scavenged power: World._process makes them buzz and drop out.
# Each entry: {"l": [Label3D], "on": Color, "off": Color, "light": OmniLight3D|null, "base": float, "t": float, "lit": bool}
var signs: Array = []

# A shop / building sign, weathered: condensed poster or stencil lettering on a rusted
# backing panel held off the wall on brackets, rust running down from the letters, and
# usually one letter lost (gone, or hanging crooked off its last screw). Most dead signs
# are sun-faded paint lit like any surface; a lit one flickers, and one in three of the
# signs asked to glow has finally died too. Billboards (size >= 300) bring their own board.
func neon_text(text: String, pos: Vector3, yaw: float, col_key: String, size := 160, with_light := true, dead := false) -> Label3D:
	var r := RandomNumberGenerator.new()
	r.seed = text.hash() ^ int(absf(pos.x * 131.0 + pos.z * 17.0 + pos.y * 7.0))
	var c := _glow_color(col_key)
	if not dead and r.randf() < 0.33:
		dead = true
	var px := 0.005
	var font: Font = WastelandArt.font_display() if (size >= 110 or r.randf() < 0.4) else WastelandArt.font_stencil()
	var basis := Basis.from_euler(Vector3(0, yaw, 0))
	var fwd := basis.z
	var right := basis.x
	var wtot := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x * px
	var hgt := float(size) * px
	# which letter the weather took: -1 none; "gone" leaves a gap, else it hangs crooked
	var letters: Array[int] = []
	for i in text.length():
		if text[i] != " " and text.unicode_at(i) < 128:
			letters.append(i)
	var lost := -1
	var gone := false
	if letters.size() >= 4 and r.randf() < 0.7:
		lost = letters[r.randi_range(1, letters.size() - 1)]
		gone = r.randf() < 0.45
	var paint := c.lerp(Color(c.r * 0.3 + c.g * 0.5 + c.b * 0.2, c.r * 0.3 + c.g * 0.5 + c.b * 0.2, c.r * 0.3 + c.g * 0.5 + c.b * 0.2), 0.5).darkened(0.5)
	paint = paint.lerp(Color(0.36, 0.28, 0.2), 0.25)
	var on_col := Color(c.r * 2.2, c.g * 2.2, c.b * 2.2)
	var off_col := Color(c.r * 0.1, c.g * 0.1, c.b * 0.1)
	var parts: Array = []       # [text, x offset (m), crooked]
	if lost < 0:
		parts.append([text, 0.0, false])
	else:
		var pre := text.substr(0, lost)
		var ch := text.substr(lost, 1)
		var post := text.substr(lost + 1)
		var wpre := font.get_string_size(pre, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x * px if pre != "" else 0.0
		var wch := font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x * px
		if pre != "":
			parts.append([pre, 0.0, false])
		if not gone:
			parts.append([ch, wpre, true])
		if post != "":
			parts.append([post, wpre + wch, false])
	var labels: Array = []
	var first: Label3D = null
	for p in parts:
		var l := Label3D.new()
		l.text = String(p[0])
		l.font = font
		l.font_size = size
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		l.outline_size = maxi(4, size / 14)
		l.outline_modulate = Color(0.04, 0.03, 0.025, 0.85)
		l.double_sided = false
		l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		l.visibility_range_end = 120.0 if size >= 150 else 75.0
		var off := -wtot * 0.5 + float(p[1])
		var lp := pos + right * off
		var rot := Vector3(0, yaw, 0)
		if bool(p[2]):
			# swung round on its last screw, sagging below the line
			var tilt := r.randf_range(0.25, 0.55) * (1.0 if r.randf() < 0.5 else -1.0)
			rot.z = tilt
			lp += Vector3(0, -hgt * r.randf_range(0.12, 0.28), 0) + fwd * 0.02
		l.position = lp
		l.rotation = rot
		if dead or bool(p[2]):
			# no power for years (and the crooked letter's tube is long broken): faded paint
			l.modulate = paint
			l.shaded = true
		else:
			l.modulate = on_col
			labels.append(l)
		root.add_child(l)
		if first == null:
			first = l
	if size < 300:
		# backing panel off the wall on two brackets, rust bleeding down from the letters
		var pw := wtot + hgt * 0.9
		var ph := hgt * 1.25
		var pc := pos - fwd * 0.09
		var ptint := Color(0.3, 0.27, 0.24).lerp(c, 0.08).darkened(r.randf_range(0.0, 0.3))
		add_box_mesh(Vector3(pw, ph, 0.06), Transform3D(basis.rotated(fwd, r.randf_range(-0.025, 0.025)), pc), "rusty", ptint)
		add_box_mesh(Vector3(pw + 0.08, 0.05, 0.1), Transform3D(basis, pc + Vector3(0, ph * 0.5, 0)), "metal", Color(0.22, 0.2, 0.19))
		add_box_mesh(Vector3(pw + 0.08, 0.05, 0.1), Transform3D(basis, pc - Vector3(0, ph * 0.5, 0)), "metal", Color(0.22, 0.2, 0.19))
		for s in [-1.0, 1.0]:
			add_box_mesh(Vector3(0.06, 0.06, 0.34), Transform3D(basis, pc + right * (pw * 0.4 * s) + Vector3(0, ph * 0.5 + 0.06, 0) - fwd * 0.14), "rusty", Color(0.3, 0.24, 0.2))
		for k in r.randi_range(2, 4):
			var sl := ph * r.randf_range(0.35, 0.9)
			add_box_mesh(Vector3(r.randf_range(0.03, 0.09), sl, 0.004), Transform3D(basis, pc + right * r.randf_range(-pw * 0.45, pw * 0.45) + Vector3(0, ph * 0.5 - sl * 0.5 - r.randf_range(0.0, ph * 0.2), 0) + fwd * 0.032), "paint", Color(0.2, 0.1, 0.05))
	var lamp: OmniLight3D = null
	if with_light and not dead:
		# held well out from the wall with a short, steep falloff: the old 9 m light shone
		# straight through the facade and stained the rooms behind it (shadowless lights)
		lamp = light(pos + fwd * 2.6, c, 5.6, 2.6)
		lamp.omni_attenuation = 1.6
	if not labels.is_empty():
		signs.append({"l": labels, "on": on_col, "off": off_col, "light": lamp, "base": 2.6, "t": r.randf_range(0.5, 6.0), "lit": true, "bad": r.randf_range(0.15, 1.0)})
	return first

# ---------- breakables (glass, grates, boards) ----------
# Collision lives on its own Breakable body; the visual joins a shared MultiMesh.
func breakable(kind: String, size: Vector3, xf: Transform3D, key: String, tint := Color(1, 1, 1)) -> Breakable:
	var bk := Breakable.new().setup(kind, size)
	bk.transform = xf
	root.add_child(bk)
	var cx := int(floor(xf.origin.x / CHUNK))
	var cz := int(floor(xf.origin.z / CHUNK))
	var gk := "%s|%d|%d" % [key, cx, cz]
	if not breakables.has(gk):
		breakables[gk] = {"key": key, "items": []}
	breakables[gk].items.append([bk, Transform3D(xf.basis * Basis.from_scale(size), xf.origin), tint])
	return bk

func _commit_breakables() -> void:
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE
	for gk in breakables:
		var g: Dictionary = breakables[gk]
		var items: Array = g.items
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = cube
		mm.instance_count = items.size()
		for i in items.size():
			mm.set_instance_transform(i, items[i][1])
			mm.set_instance_color(i, items[i][2])
			var bk: Breakable = items[i][0]
			bk.mm = mm
			bk.idx = i
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = material(g.key)
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 190.0
		root.add_child(mmi)
	breakables.clear()

# ---------- commit ----------
func commit() -> void:
	_commit_breakables()
	if OS.get_environment("RT_DEBUG_FPS") == "1":
		var nb := {"interior_s": 0, "interior_b": 0, "small": 0, "big": 0}
		var keys := {}
		for bk2 in batches:
			var bd: Dictionary = batches[bk2]
			var cat := ("interior_" + ("s" if bd.small else "b")) if bd.get("interior", false) else ("small" if bd.small else "big")
			nb[cat] += 1
			keys[bd.key] = int(keys.get(bd.key, 0)) + 1
		print("RTBATCH ", nb, " labels=", root.find_children("*", "Label3D", true, false).size(), " lights=", lights)
		print("RTBATCH keys ", keys)
	for bk in batches:
		var b: Dictionary = batches[bk]
		if (b.v as PackedVector3Array).is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = b.v
		arrays[Mesh.ARRAY_NORMAL] = b.n
		arrays[Mesh.ARRAY_COLOR] = b.c
		arrays[Mesh.ARRAY_INDEX] = b.i
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		am.surface_set_material(0, material(b.key))
		var mi := MeshInstance3D.new()
		mi.mesh = am
		if b.get("interior", false):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 72.0
			mi.visibility_range_end_margin = 8.0
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		elif b.small:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 115.0
			mi.visibility_range_end_margin = 20.0
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if String(b.key).begins_with("neon_") or b.key == "glass":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	batches.clear()
