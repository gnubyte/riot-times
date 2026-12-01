class_name IconArt
extends RefCounted
# Hand-authored pixel art for every item icon plus HUD status glyphs.
# Sprites are painted 64x64 with a limited palette, dark outline and drop
# shadow, mounted on a small riveted backplate so the whole inventory reads
# as one set. Food and drink get the most love: recognizable, tasty, wasteland.

const S := 64
const OUT := Color(0.09, 0.06, 0.045, 1.0)

static var _cache := {}
static var _sprite_cache := {}
static var _status_cache := {}

static func icon(id: String) -> Texture2D:
	if _cache.has(id):
		return _cache[id]
	var tex: ImageTexture
	if _snap.has(id):
		tex = ImageTexture.create_from_image(_snap[id])
	else:
		var raw := _sprite(id, 0)
		var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		_backplate(img)
		_silhouette(img, raw, 2, 3, Color(0, 0, 0, 0.45))
		# blend, not blit: a blit copies the sprite's transparent pixels too and wipes the plate
		img.blend_rect(raw, Rect2i(Vector2i.ZERO, Vector2i(S, S)), Vector2i.ZERO)
		# mipmaps keep the art clean when a list row shows it at ~26 px
		# (controls opt in with TEXTURE_FILTER_LINEAR_WITH_MIPMAPS; big views stay NEAREST)
		img.generate_mipmaps()
		tex = ImageTexture.create_from_image(img)
	_cache[id] = tex
	return tex

# True once `id` shows the baked render (a wide, lit image, no backplate) instead of
# the square pixel sprite; layouts give those a wider slot.
static func is_render(id: String) -> bool:
	return _snap.has(id)

# Spec-sheet image: the weapon render, or for everything else the pixel sprite doubled
# with Scale2x, so the big view keeps the hand-painted shapes with smoothed edges
# instead of blowing them up into blocks.
static var _hero_cache := {}
static func hero(id: String) -> Texture2D:
	if _snap.has(id):
		return icon(id)
	if _hero_cache.has(id):
		return _hero_cache[id]
	# the bare sprite (no backplate): the frame's rarity glow shows round it
	var src := (eat_frame(id, 0) as ImageTexture).get_image()
	var tex := ImageTexture.create_from_image(_scale2x(src))
	_hero_cache[id] = tex
	return tex

# Scale2x (EPX): doubles pixel art, rounding off stair-stepped diagonals.
static func _scale2x(src_img: Image) -> Image:
	var s := src_img.duplicate() as Image
	s.clear_mipmaps()
	s.convert(Image.FORMAT_RGBA8)
	var w := s.get_width()
	var h := s.get_height()
	var d := s.get_data()
	var out := PackedByteArray()
	out.resize(w * h * 16)
	for y in h:
		for x in w:
			var p := d.decode_u32((y * w + x) * 4)
			var a := d.decode_u32((maxi(y - 1, 0) * w + x) * 4)
			var b := d.decode_u32((y * w + mini(x + 1, w - 1)) * 4)
			var c := d.decode_u32((y * w + maxi(x - 1, 0)) * 4)
			var e := d.decode_u32((mini(y + 1, h - 1) * w + x) * 4)
			var o := (y * 2 * w * 2 + x * 2) * 4
			out.encode_u32(o, a if (c == a and c != e and a != b) else p)
			out.encode_u32(o + 4, b if (a == b and a != c and b != e) else p)
			o += w * 2 * 4
			out.encode_u32(o, c if (e == c and e != b and c != a) else p)
			out.encode_u32(o + 4, e if (b == e and b != a and e != c) else p)
	return Image.create_from_data(w * 2, h * 2, false, Image.FORMAT_RGBA8, out)

# Flat white mask of an item's sprite cropped to its opaque bounds. The HUD tints it
# like a spray-painted stencil, so it stays clean at any scale (mipmapped, linear).
static var _sil_cache := {}
static func silhouette(id: String) -> Texture2D:
	if _snap_sil.has(id):
		return _snap_sil[id]
	if _sil_cache.has(id):
		return _sil_cache[id]
	var raw := _sprite(id, 0)
	var used := raw.get_used_rect()
	var img := Image.create(maxi(1, used.size.x), maxi(1, used.size.y), false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	for y in used.size.y:
		for x in used.size.x:
			if raw.get_pixel(used.position.x + x, used.position.y + y).a > 0.5:
				img.set_pixel(x, y, Color(1, 1, 1, 1))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_sil_cache[id] = tex
	return tex

# ================================================================
# weapon renders
# ================================================================
# The guns as they look in your hands: each first-person model (Viewmodels.build, the
# same prototype the game equips, built with the normal projection the way GunDump's
# sheets are) is shot once in an orthographic profile in an off-screen SubViewport
# while the loading screen is up, hands hidden, under a warm key, a cool rim and a
# dusty bounce. That gives the menus a lit hero image and the HUD a crisp silhouette
# for its spray stencil. Textures already handed out are swapped in place (the same
# ImageTexture), and the pixel sprites stand in until then, or when no bake ran.
const SNAP_IDS := ["pistol", "revolver", "smg", "ar", "shotgun", "dmr", "sniper", "lmg", "crossbow"]
const SNAP_MELEE := ["knife", "machete", "wrench", "bat", "axe", "sledge"]
const SNAP_W := 320              # hero image (rendered at 2x, then downsampled)
const SNAP_H := 128
const SIL_W := 256               # HUD stencil (shown at ~126 x 40)
const SIL_H := 84
static var _snap := {}           # id -> Image, lit render on transparent
static var _snap_sil := {}       # id -> ImageTexture, white silhouette with a sprayed edge
static var _bake_state := 0      # 0 idle, 1 running, 2 done

static func bake_running() -> bool:
	return _bake_state == 1

static func bake_weapons(tree: SceneTree) -> void:
	if _bake_state != 0 or tree == null or tree.root == null:
		return
	_bake_state = 1
	# never add to the root while it is still setting up its own children
	await tree.process_frame
	var vp := SubViewport.new()
	vp.size = Vector2i(SNAP_W * 2, SNAP_H * 2)
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	tree.root.add_child(vp)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.background_color = Color(0, 0, 0, 0)
	# a dusty sky the steel can reflect (not drawn: the background stays clear)
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.42, 0.44, 0.4)
	sm.sky_horizon_color = Color(0.74, 0.68, 0.55)
	sm.ground_bottom_color = Color(0.16, 0.14, 0.11)
	sm.ground_horizon_color = Color(0.5, 0.45, 0.36)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.75
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	vp.add_child(we)
	# camera on the gun's left (-X), the side the player sees; the image is mirrored after
	env.tonemap_exposure = 1.15
	for l in [[Color(1.0, 0.92, 0.8), 2.0, Vector3(-1.0, 1.25, 0.45)],      # warm key, high over the shoulder
			[Color(0.6, 0.76, 1.0), 1.4, Vector3(0.9, 0.55, -0.9)],      # cool rim from behind
			[Color(0.86, 0.62, 0.4), 0.5, Vector3(-0.5, -1.0, 0.1)]]:    # dusty bounce from below
		var dl := DirectionalLight3D.new()
		dl.light_color = l[0]
		dl.light_energy = l[1]
		vp.add_child(dl)
		dl.look_at_from_position(l[2], Vector3.ZERO, Vector3.UP if absf((l[2] as Vector3).normalized().y) < 0.95 else Vector3.BACK)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.near = 0.05
	cam.far = 20.0
	vp.add_child(cam)
	cam.current = true
	for id in SNAP_IDS + SNAP_MELEE:
		if not is_instance_valid(vp):
			break
		var prev := Viewmodels.fov_on
		Viewmodels.fov_on = false
		var e := {"id": id, "rarity": 0, "level": 1}
		var m: Node3D = Viewmodels.build(e) if id in SNAP_IDS else Viewmodels.build_melee(e)
		Viewmodels.fov_on = prev
		# no hands, and no hanging rags: they read as a stray tail at icon size
		for n in m.find_children("*", "Node3D", true, false):
			var nm := String(n.name)
			if nm in ["RH", "LH", "LHP"] or nm.begins_with("Dangle") or nm.begins_with("Tail"):
				(n as Node3D).visible = false
		vp.add_child(m)
		var box := AABB()
		var first := true
		for mi in m.find_children("*", "MeshInstance3D", true, false):
			var gi := mi as MeshInstance3D
			if gi.mesh == null or not gi.is_visible_in_tree():
				continue
			var bb: AABB = gi.global_transform * gi.get_aabb()
			box = bb if first else box.merge(bb)
			first = false
		var c := box.get_center()
		cam.size = maxf(box.size.y * 1.08, box.size.z * 1.05 / (float(SNAP_W) / float(SNAP_H)))
		cam.look_at_from_position(c + Vector3(-3.0, 0.0, 0.0), c, Vector3.UP)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		await tree.process_frame
		await RenderingServer.frame_post_draw
		if not is_instance_valid(vp):
			break
		var shot := vp.get_texture().get_image()
		m.queue_free()
		if shot == null or shot.is_empty():
			continue
		shot.convert(Image.FORMAT_RGBA8)
		shot.flip_x()                 # muzzle to the right, like every other weapon icon
		_store_snap(id, shot)
	if is_instance_valid(vp):
		vp.queue_free()
	_bake_state = 2

# Crop a 2x render to the gun, fit it into the hero frame and the stencil, and swap
# both into any texture already handed out.
static func _store_snap(id: String, shot: Image) -> void:
	var used := shot.get_used_rect()
	if used.size.x < 8 or used.size.y < 4:
		return
	var src := shot.get_region(used.grow(2).intersection(Rect2i(Vector2i.ZERO, shot.get_size())))
	# hero: fit 94% of the frame, Lanczos down from 2x
	var hero := _grade_render(_fit(src, SNAP_W, SNAP_H, 0.96))
	hero.generate_mipmaps()
	_snap[id] = hero
	if _cache.has(id):
		(_cache[id] as ImageTexture).set_image(hero)
	# stencil: hard mask from the alpha, then a faint overspray halo and grit
	var mask := Image.create(src.get_width(), src.get_height(), false, Image.FORMAT_RGBA8)
	for y in src.get_height():
		for x in src.get_width():
			mask.set_pixel(x, y, Color(1, 1, 1, 1.0 if src.get_pixel(x, y).a > 0.45 else 0.0))
	var sil := _fit(mask, SIL_W, SIL_H, 0.96)
	var halo := sil.duplicate() as Image
	halo.resize(int(SIL_W / 6.0), int(SIL_H / 6.0), Image.INTERPOLATE_BILINEAR)
	halo.resize(SIL_W, SIL_H, Image.INTERPOLATE_BILINEAR)
	for y in SIL_H:
		for x in SIL_W:
			var a := sil.get_pixel(x, y).a
			var grit := _hash(x, y, 91)
			if a > 0.5:
				a *= 0.82 + 0.18 * grit             # uneven coat
			else:
				var o := halo.get_pixel(x, y).a
				a = maxf(a, o * 0.35 * (1.0 if grit > 0.55 else 0.25))
			sil.set_pixel(x, y, Color(1, 1, 1, a))
	sil.generate_mipmaps()
	var st := ImageTexture.create_from_image(sil)
	_snap_sil[id] = st
	if _sil_cache.has(id):
		(_sil_cache[id] as ImageTexture).set_image(sil)

# Icon grade for a weapon render so it reads at list size: lifted midtones, a warm rim
# light along the top edges (light from above), and a 1 px dark keyline round the
# outline so the gun separates from any chip or tray behind it.
static func _grade_render(img: Image) -> Image:
	var w := img.get_width()
	var h := img.get_height()
	var src := img.duplicate() as Image
	var rim := Color(1.0, 0.86, 0.62)
	for y in h:
		for x in w:
			var c := src.get_pixel(x, y)
			if c.a < 0.04:
				# keyline: a transparent pixel touching the gun
				var near := 0.0
				for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q: Vector2i = Vector2i(x, y) + o
					if q.x >= 0 and q.y >= 0 and q.x < w and q.y < h:
						near = maxf(near, src.get_pixel(q.x, q.y).a)
				if near > 0.3:
					img.set_pixel(x, y, Color(0.035, 0.03, 0.025, 0.8 * near))
				continue
			var r := pow(c.r, 0.82) * 1.1
			var g := pow(c.g, 0.82) * 1.1
			var b := pow(c.b, 0.82) * 1.1
			# rim: open space a few px above (and a little to the left) = a lit top edge
			var above := 1.0
			if y >= 3:
				above = src.get_pixel(x, y - 3).a
				if x >= 2:
					above = minf(above, src.get_pixel(x - 2, y - 3).a)
			var k := clampf(1.0 - above, 0.0, 1.0) * 0.38
			r = lerpf(r, rim.r, k)
			g = lerpf(g, rim.g, k)
			b = lerpf(b, rim.b, k)
			img.set_pixel(x, y, Color(clampf(r, 0.0, 1.0), clampf(g, 0.0, 1.0), clampf(b, 0.0, 1.0), c.a))
	return img

# Scale an image to fit `fill` of a w x h canvas (aspect kept), centred on transparent.
static func _fit(src: Image, w: int, h: int, fill: float) -> Image:
	var k := minf(w * fill / src.get_width(), h * fill / src.get_height())
	var sw := maxi(1, int(round(src.get_width() * k)))
	var sh := maxi(1, int(round(src.get_height() * k)))
	var s := src.duplicate() as Image
	s.resize(sw, sh, Image.INTERPOLATE_LANCZOS)
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	out.blit_rect(s, Rect2i(Vector2i.ZERO, Vector2i(sw, sh)), Vector2i(int((w - sw) * 0.5), int((h - sh) * 0.5)))
	return out

# Raw sprite (no backplate) for the eat/drink animation frames.
static func eat_frame(id: String, bites: int) -> Texture2D:
	var key := "%s|%d" % [id, bites]
	if _sprite_cache.has(key):
		return _sprite_cache[key]
	var raw := _sprite(id, bites)
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	img.blit_rect(raw, Rect2i(Vector2i.ZERO, Vector2i(S, S)), Vector2i.ZERO)
	var tex := ImageTexture.create_from_image(img)
	_sprite_cache[key] = tex
	return tex

static func status_icon(name: String) -> Texture2D:
	if _status_cache.has(name):
		return _status_cache[name]
	var img := Image.create(20, 20, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	_status_paint(img, name)
	_outline(img, OUT)
	var tex := ImageTexture.create_from_image(img)
	_status_cache[name] = tex
	return tex

# ================================================================
# raster helpers
# ================================================================
static func _px(img: Image, x: int, y: int, c: Color) -> void:
	if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
		img.set_pixel(x, y, c)

static func _r(img: Image, x0: int, y0: int, x1: int, y1: int, c: Color) -> void:
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			_px(img, x, y, c)

static func _ell(img: Image, cx: float, cy: float, rx: float, ry: float, c: Color) -> void:
	for y in range(int(cy - ry), int(cy + ry) + 2):
		for x in range(int(cx - rx), int(cx + rx) + 2):
			var dx := (x - cx) / rx
			var dy := (y - cy) / ry
			if dx * dx + dy * dy <= 1.02:
				_px(img, x, y, c)

static func _ell_o(img: Image, cx: float, cy: float, rx: float, ry: float, c: Color) -> void:
	for y in range(int(cy - ry), int(cy + ry) + 2):
		for x in range(int(cx - rx), int(cx + rx) + 2):
			var dx := (x - cx) / rx
			var dy := (y - cy) / ry
			var v := dx * dx + dy * dy
			if v <= 1.02 and v >= 0.62:
				_px(img, x, y, c)

static func _ln(img: Image, x0: float, y0: float, x1: float, y1: float, c: Color, t := 1.0) -> void:
	var steps := maxi(int(Vector2(x1 - x0, y1 - y0).length() * 2.0), 1)
	for i in steps + 1:
		var f := float(i) / float(steps)
		var x := lerpf(x0, x1, f)
		var y := lerpf(y0, y1, f)
		if t <= 1.0:
			_px(img, int(x), int(y), c)
		else:
			_r(img, int(x - (t - 1.0) / 2.0), int(y - (t - 1.0) / 2.0), int(x + t / 2.0), int(y + t / 2.0), c)

static func _tri(img: Image, p0: Vector2, p1: Vector2, p2: Vector2, c: Color) -> void:
	var ymin := int(mini(mini(p0.y, p1.y), p2.y))
	var ymax := int(maxi(maxi(p0.y, p1.y), p2.y))
	for y in range(ymin, ymax + 1):
		var xs: Array[float] = []
		for edge in [[p0, p1], [p1, p2], [p2, p0]]:
			var a: Vector2 = edge[0]
			var b: Vector2 = edge[1]
			if (a.y <= y and b.y > y) or (b.y <= y and a.y > y):
				xs.append(lerpf(a.x, b.x, float(y - a.y) / float(b.y - a.y)))
		if xs.size() >= 2:
			xs.sort()
			for x in range(int(xs[0]), int(xs[xs.size() - 1]) + 1):
				_px(img, x, y, c)

static func _rrect(img: Image, x0: int, y0: int, x1: int, y1: int, r: int, c: Color) -> void:
	_r(img, x0 + r, y0, x1 - r, y1, c)
	_r(img, x0, y0 + r, x1, y1 - r, c)
	for dy in range(-r, r + 1):
		var k := sqrt(maxf(0.0, r * r - dy * dy))
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy <= r * r:
				_px(img, x0 + r + dx, y0 + r + dy, c)
				_px(img, x1 - r + dx, y1 - r + dy, c)

# Add a 1px dark outline around every opaque cluster.
static func _outline(img: Image, col: Color) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var marks: Array[Vector2i] = []
	for y in h:
		for x in w:
			if img.get_pixel(x, y).a < 0.5:
				if (x > 0 and img.get_pixel(x - 1, y).a > 0.5) or (x < w - 1 and img.get_pixel(x + 1, y).a > 0.5) \
						or (y > 0 and img.get_pixel(x, y - 1).a > 0.5) or (y < h - 1 and img.get_pixel(x, y + 1).a > 0.5):
					marks.append(Vector2i(x, y))
	for m in marks:
		img.set_pixel(m.x, m.y, col)

# Blit a flat silhouette of src (any alpha) in one color.
static func _silhouette(dst: Image, src: Image, ox: int, oy: int, col: Color) -> void:
	for y in src.get_height():
		for x in src.get_width():
			if src.get_pixel(x, y).a > 0.4:
				_px(dst, x + ox, y + oy, col)

static func _glow(img: Image, cx: float, cy: float, r: float, col: Color) -> void:
	for y in range(int(cy - r), int(cy + r) + 2):
		for x in range(int(cx - r), int(cx + r) + 2):
			var d := Vector2(x - cx, y - cy).length() / r
			if d < 1.0:
				var a := pow(1.0 - d, 2.0) * col.a
				var old := img.get_pixel(x, y)
				if old.a < 0.05:
					_px(img, x, y, Color(col.r, col.g, col.b, a))

static func _steam(img: Image, x: float, y0: int, y1: int, col: Color) -> void:
	var yy := y0
	var t := 0.0
	while yy > y1:
		# 2px-wide plume so steam survives small sizes
		_px(img, int(x + sin(t) * 3.0), yy, col)
		_px(img, int(x + sin(t) * 3.0) + 1, yy, col)
		_px(img, int(x + sin(t) * 3.0) + 1, yy - 1, Color(col.r, col.g, col.b, col.a * 0.5))
		t += 0.55
		yy -= 1

# Riveted mounting plate every icon sits on.
static func _backplate(img: Image) -> void:
	# mid-tone primer steel: dark gear (gun metal, leather, black cloth) reads on it at row size
	_rrect(img, 2, 2, 61, 61, 6, Color(0.13, 0.12, 0.1, 0.97))
	_rrect(img, 3, 3, 60, 60, 5, Color(0.25, 0.235, 0.2, 0.97))
	# top inner light, bottom inner shade
	for x in range(5, 59):
		img.set_pixel(x, 3, Color(0.46, 0.42, 0.34, 0.6))
		img.set_pixel(x, 60, Color(0.05, 0.04, 0.03, 0.55))
	for y in range(5, 59):
		img.set_pixel(3, y, Color(0.42, 0.38, 0.3, 0.45))
		img.set_pixel(60, y, Color(0.05, 0.04, 0.03, 0.55))
	# corner rivets
	for corner in [[7, 7], [56, 7], [7, 56], [56, 56]]:
		var cx: int = corner[0]
		var cy: int = corner[1]
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				if dx * dx + dy * dy <= 3:
					_px(img, cx + dx, cy + dy, Color(0.38, 0.36, 0.33, 1.0))
		_px(img, cx - 1, cy - 1, Color(0.6, 0.57, 0.5, 1.0))

# ================================================================
# sprite dispatch
# ================================================================
static func _sprite(id: String, bites: int) -> Image:
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var t := ""
	if ItemDB.ITEMS.has(id):
		t = String(ItemDB.ITEMS[id].get("type", ""))
	elif ItemDB.WEAPONS.has(id):
		t = "weapon"
	elif ItemDB.MELEE.has(id):
		t = "melee"
	elif ItemDB.ARMOR.has(id):
		t = "armor"
	match id:
		# food
		"beans": _beans(img)
		"jerky": _jerky(img)
		"mre": _mre(img)
		"chips": _chips(img)
		"apple": _apple(img)
		"berries": _berries(img)
		"raw_meat": _meat(img, false)
		"cooked_meat": _meat(img, true)
		"raw_fish": _fish(img, false, false)
		"cooked_fish": _fish(img, true, false)
		"glow_carp": _fish(img, false, true)
		"stew": _stew(img)
		# drinks
		"dirty_water": _bottle(img, Color(0.30, 0.29, 0.16), Color(0.5, 0.48, 0.4), true)
		"clean_water": _bottle(img, Color(0.30, 0.58, 0.85), Color(0.2, 0.4, 0.7), false)
		"soda": _soda(img)
		"pine_tea": _tea(img)
		"blood_pack": _blood_pack(img)
		# meds & cures
		"bandage": _bandage(img)
		"medkit": _medkit(img)
		"painkillers": _painkillers(img)
		"antibiotics": _antibiotics(img)
		"rad_flush": _vial(img, Color(0.3, 0.6, 0.9), true)
		"antiviral": _syringe(img)
		"lazarus": _vial(img, Color(1.0, 0.85, 0.3), false)
		"silverleaf_tincture": _flask(img, Color(0.75, 0.9, 0.95))
		"sanguine_serum": _flask(img, Color(0.62, 0.06, 0.08))
		# throwables
		"frag": _frag(img)
		"molotov": _molotov(img)
		"noisemaker": _noisemaker(img)
		# materials & tools
		"scrap": _scrap(img)
		"cloth": _cloth(img)
		"weapon_parts": _parts(img)
		"silverleaf": _herb(img)
		"pine_needles": _pine(img)
		"fuel_can": _jerrycan(img)
		"fishing_rod": _rod(img)
		"campfire_kit": _campkit(img)
		# valuables & notes & currency
		"gold_ring": _ring(img)
		"old_watch": _watch(img)
		"vinyl": _vinyl(img)
		"shards": _crystals(img)
		"note_g9", "note_mall", "note_wolf": _note(img)
		_:
			match t:
				"weapon": _weapon(img, id)
				"melee": _melee_w(img, id)
				"armor": _armor_w(img, id)
				"ammo": _ammo(img, id)
				"med", "cure": _pillbottle(img)
				"throwable": _frag(img)
				"valuable": _crystals(img)
				"note": _note(img)
				_: _crate(img)
	if bites > 0:
		_bite(img, bites)
	_outline(img, OUT)
	return img

# Take chunky bites out of the top-right (eat animation).
static func _bite(img: Image, bites: int) -> void:
	var spots := [Vector2(47, 16), Vector2(20, 20), Vector2(36, 9)]
	for i in bites:
		var c: Vector2 = spots[i]
		for y in range(int(c.y - 9), int(c.y + 9)):
			for x in range(int(c.x - 9), int(c.x + 9)):
				var d := Vector2(x - c.x, y - c.y).length()
				if d < 8.0:
					img.set_pixel(x, y, Color(0, 0, 0, 0))

# ================================================================
# food painters
# ================================================================
const STEEL := Color(0.55, 0.56, 0.58)
const STEEL_HI := Color(0.74, 0.75, 0.78)
const STEEL_LO := Color(0.31, 0.32, 0.36)
const CREAM := Color(0.91, 0.86, 0.72)
const WOOD := Color(0.44, 0.29, 0.15)

static func _beans(img: Image) -> void:
	# tin body
	_r(img, 20, 14, 44, 52, STEEL)
	_r(img, 21, 14, 23, 52, STEEL_HI)
	_r(img, 41, 14, 43, 52, STEEL_LO)
	# top + bottom rims
	_ell(img, 32, 14, 12, 4, STEEL_HI)
	_ell(img, 32, 14, 9, 3, Color(0.24, 0.25, 0.28))
	_ell(img, 32, 52, 12, 4, STEEL_LO)
	_ln(img, 30, 14, 37, 13, STEEL_HI) # pull tab
	# paper label
	_r(img, 20, 24, 44, 41, Color(0.66, 0.24, 0.13))
	_r(img, 20, 24, 44, 25, CREAM)
	_r(img, 20, 40, 44, 41, CREAM)
	_r(img, 20, 24, 21, 41, Color(1.0, 0.96, 0.85)) # left edge highlight
	_ell(img, 32, 32, 9, 6, CREAM)
	_ell(img, 29, 31, 3, 2, Color(0.84, 0.66, 0.42)) # beans
	_ell(img, 35, 33, 3, 2, Color(0.84, 0.66, 0.42))
	_ell(img, 32, 35, 3, 2, Color(0.84, 0.66, 0.42))
	_px(img, 29, 30, Color(0.95, 0.8, 0.6))
	_px(img, 35, 32, Color(0.95, 0.8, 0.6))

static func _jerky(img: Image) -> void:
	var dark := Color(0.28, 0.09, 0.05)
	var base := Color(0.50, 0.20, 0.10)
	var fiber := Color(0.66, 0.38, 0.20)
	var sheen := Color(0.80, 0.52, 0.30)
	# three overlapping strips laid diagonally
	for k in 3:
		var x0 := 13.0 + k * 4.0
		var y0 := 44.0 - k * 4.0
		var x1 := 50.0
		var y1 := 18.0 + k * 10.0
		_ln(img, x0, y0, x1, y1, base, 7.0)
		_ln(img, x0 + 3.0, y0 - 3.0, x1 - 4.0, y1 + 3.0, sheen, 2.0) # leathery sheen
		_ln(img, x0 + 5.0, y0 - 2.0, x1 - 6.0, y1 + 5.0, fiber, 1.0) # fiber streak
		_px(img, int(x0) - 2, int(y0) + 2, dark) # torn ends
		_px(img, int(x0) - 1, int(y0) + 3, dark)
		_px(img, int(x1) + 1, int(y1) - 1, dark)
	# salt speckles
	for p in [[24, 27], [39, 20], [31, 39], [45, 33]]:
		_px(img, int(p[0]), int(p[1]), Color(0.92, 0.89, 0.82))

static func _mre(img: Image) -> void:
	var olive := Color(0.42, 0.40, 0.23)
	var olive_hi := Color(0.56, 0.53, 0.31)
	var olive_lo := Color(0.27, 0.26, 0.15)
	_rrect(img, 16, 12, 48, 54, 4, olive)
	_r(img, 17, 13, 47, 14, olive_hi)
	_r(img, 16, 12, 48, 19, olive_lo) # crimp band
	_r(img, 16, 20, 48, 21, Color(0.33, 0.31, 0.18))
	_ell(img, 24, 15, 2, 2, STEEL) # press studs
	_ell(img, 40, 15, 2, 2, STEEL)
	_r(img, 16, 22, 17, 52, olive_hi) # rim light down the left edge
	_r(img, 45, 22, 47, 53, olive_lo)
	# label patch
	_rrect(img, 22, 27, 42, 45, 2, Color(0.74, 0.66, 0.47))
	_rrect(img, 23, 28, 41, 44, 2, Color(0.84, 0.78, 0.6))
	_tri(img, Vector2(32, 30), Vector2(37, 35), Vector2(32, 40), Color(0.32, 0.26, 0.13)) # star mark
	_tri(img, Vector2(32, 30), Vector2(27, 35), Vector2(32, 40), Color(0.32, 0.26, 0.13))
	_r(img, 26, 42, 38, 43, Color(0.5, 0.44, 0.3))
	_r(img, 29, 42, 35, 43, Color(0.66, 0.6, 0.44))
	# crinkle creases bottom-right — flexible packaging, not a card
	_ln(img, 38, 46, 44, 50, Color(0.22, 0.21, 0.12), 1.0)
	_ln(img, 42, 45, 46, 48, Color(0.22, 0.21, 0.12), 1.0)

static func _chips(img: Image) -> void:
	var red := Color(0.76, 0.17, 0.11)
	# bag: wider at the bottom
	for y in range(14, 53):
		var k := float(y - 14) / 39.0
		var x0 := int(lerpf(23.0, 16.0, k))
		var x1 := int(lerpf(41.0, 48.0, k))
		for x in range(x0, x1 + 1):
			var c := red
			if x < x0 + 3:
				c = Color(0.9, 0.35, 0.25) # left crease light
			if x > x1 - 3:
				c = Color(0.55, 0.10, 0.07)
			if y > 48:
				c = c.darkened(0.2)
			_px(img, x, y, c)
	# crimped top
	_r(img, 22, 10, 42, 14, Color(0.68, 0.70, 0.74))
	for x in range(23, 42, 3):
		_r(img, x, 10, x + 1, 14, Color(0.5, 0.52, 0.56))
	# flash + chip
	_ell(img, 32, 33, 11, 9, CREAM)
	_ell(img, 32, 33, 8, 6, Color(0.97, 0.94, 0.86))
	_ell(img, 32, 33, 4, 4, Color(0.96, 0.8, 0.3)) # chip
	_ell(img, 30, 31, 1, 1, Color(1.0, 0.95, 0.7))

static func _apple(img: Image) -> void:
	var red := Color(0.78, 0.14, 0.12)
	_ell(img, 32, 36, 15, 15, red)
	# shading
	for y in range(24, 50):
		for x in range(38, 50):
			var d := Vector2(x - 32, y - 36).length()
			if d < 14.5:
				_px(img, x, y, Color(0.58, 0.08, 0.07))
	_ell(img, 25, 29, 4, 5, Color(0.95, 0.42, 0.35)) # highlight
	_px(img, 24, 28, Color(1.0, 0.75, 0.65))
	_px(img, 31, 22, Color(0.4, 0.06, 0.05)) # dimple
	_ln(img, 32, 21, 34, 11, Color(0.35, 0.2, 0.08), 2.0) # stem
	_ell(img, 39, 14, 4, 2, Color(0.28, 0.52, 0.2)) # leaf
	_px(img, 37, 13, Color(0.4, 0.7, 0.3))

static func _berries(img: Image) -> void:
	var purple := Color(0.40, 0.19, 0.52)
	var purple_hi := Color(0.66, 0.47, 0.85)
	var purple_lo := Color(0.26, 0.11, 0.36)
	_ell(img, 31, 14, 3, 1.5, Color(0.28, 0.5, 0.22)) # leaves
	_ell(img, 36, 15, 3, 1.5, Color(0.24, 0.46, 0.2))
	_ln(img, 33, 16, 33, 22, Color(0.3, 0.4, 0.2))
	var hl := 0
	for b in [[24, 27], [33, 24], [42, 28], [27, 37], [38, 37], [32, 47]]:
		var bx: int = int(b[0])
		var by: int = int(b[1])
		_ell(img, bx, by, 6, 6, purple)
		_ell(img, bx + 2, by + 3, 3, 2, purple_lo)
		if hl < 3: # specular only on the top three, unified light
			_ell(img, bx - 2, by - 2, 1.5, 1.5, purple_hi)
			hl += 1
	# front berry lightest (ripe)
	_ell(img, 32, 47, 1.5, 1.5, Color(0.85, 0.75, 0.95))

static func _meat(img: Image, cooked: bool) -> void:
	var bone := Color(0.93, 0.90, 0.84)
	if cooked:
		# smaller rounded steak, browned crust + grill marks
		var meat := Color(0.46, 0.23, 0.09)
		var meat_hi := Color(0.66, 0.38, 0.15)
		_ell(img, 30, 38, 14, 11, meat)
		_ell(img, 30, 30, 13, 4, Color(0.82, 0.66, 0.38)) # crust top
		_ell(img, 30, 33, 10, 2, meat)
		for k in 3: # evenly spaced grill marks
			_ln(img, 19 + k * 8, 46, 25 + k * 8, 31, Color(0.20, 0.08, 0.03), 2.0)
		_ln(img, 23, 38, 38, 35, meat_hi, 2.0) # juicy sheen
		_ln(img, 42, 41, 51, 37, bone, 4.0)
		_ell(img, 43, 40, 2.5, 2.5, bone)
		_ell(img, 51, 37, 2.5, 2.5, bone)
	else:
		# bigger pink slab, thin fat rind, T-bone knobs, marbling inside
		var pink := Color(0.76, 0.22, 0.20)
		var pink_hi := Color(0.92, 0.5, 0.42)
		_ell(img, 30, 36, 17, 14, pink)
		_ell(img, 30, 24, 16, 3.5, Color(0.93, 0.88, 0.78)) # thin fat rind
		_ell(img, 30, 28, 15, 3, pink)
		_ln(img, 38, 32, 50, 26, bone, 5.0) # prominent T-bone
		_ell(img, 39, 31, 3.5, 3.5, bone)
		_ell(img, 50, 26, 3, 3, bone)
		_ell(img, 49, 25, 1, 1, Color(1, 1, 0.95))
		_ln(img, 20, 32, 34, 29, pink_hi, 2.0) # sheen
		_ln(img, 21, 40, 31, 37, Color(0.93, 0.72, 0.68), 1.0) # marbling
		_ln(img, 27, 44, 37, 41, Color(0.93, 0.72, 0.68), 1.0)
		_ln(img, 33, 34, 40, 38, Color(0.93, 0.72, 0.68), 1.0)

static func _fish(img: Image, cooked: bool, glow: bool) -> void:
	var body := Color(0.45, 0.53, 0.60) # raw
	var back := Color(0.28, 0.36, 0.45)
	var belly := Color(0.66, 0.72, 0.78)
	if cooked:
		body = Color(0.72, 0.48, 0.20)
		back = Color(0.5, 0.3, 0.12)
		belly = Color(0.88, 0.68, 0.38)
	elif glow:
		body = Color(0.42, 0.92, 0.5)
		back = Color(0.10, 0.42, 0.24)
		belly = Color(0.75, 1.0, 0.78)
	if glow:
		_glow(img, 30, 34, 26, Color(0.4, 1.0, 0.5, 0.4))
	# tail: two-lobed fork with a notch
	_tri(img, Vector2(42, 34), Vector2(57, 22), Vector2(57, 46), back)
	_tri(img, Vector2(44, 34), Vector2(57, 28), Vector2(57, 40), Color(0, 0, 0, 0))
	# body
	_ell(img, 29, 35, 17, 11, body)
	_ell(img, 29, 28, 16, 5, back) # back
	_ell(img, 30, 41, 14, 4, belly) # belly
	# fins
	_tri(img, Vector2(26, 24), Vector2(32, 16), Vector2(34, 25), back)
	_tri(img, Vector2(26, 44), Vector2(30, 52), Vector2(34, 44), back)
	# eye + gill + pectoral fin + mouth notch
	_ell(img, 18, 33, 2.5, 2.5, Color(0.95, 0.95, 0.9))
	_ell(img, 18, 33, 1.2, 1.2, Color(0.05, 0.05, 0.08))
	_ln(img, 24, 28, 23, 40, Color(0.2, 0.25, 0.3), 1.0)
	_tri(img, Vector2(27, 37), Vector2(33, 42), Vector2(29, 44), back)
	_px(img, 13, 37, Color(0.1, 0.12, 0.15))
	_px(img, 13, 38, Color(0.1, 0.12, 0.15))
	if cooked: # roast marks
		for k in 3:
			_ln(img, 18 + k * 9, 27, 22 + k * 9, 43, Color(0.35, 0.18, 0.06), 2.0)
	if glow: # speckles + bubbles
		for p in [[28, 30], [36, 34], [24, 38], [40, 28]]:
			_px(img, int(p[0]), int(p[1]), Color(0.8, 1.0, 0.85))
		for b in [[50, 12, 2], [55, 18, 3], [46, 8, 1]]:
			_ell_o(img, float(b[0]), float(b[1]), float(b[2]), float(b[2]), Color(0.6, 1.0, 0.7, 0.6))
	if cooked: # horizontal skewer behind, short handle
		_ln(img, 8, 30, 54, 30, Color(0.45, 0.29, 0.14), 3.0)
		_r(img, 8, 27, 13, 33, WOOD)
		_px(img, 53, 29, Color(0.3, 0.18, 0.08))
		_steam(img, 46, 16, 8, Color(1, 1, 1, 0.35))
		_steam(img, 22, 15, 8, Color(1, 1, 1, 0.3))

static func _stew(img: Image) -> void:
	_steam(img, 26, 18, 6, Color(1, 1, 1, 0.35))
	_steam(img, 38, 20, 8, Color(1, 1, 1, 0.3))
	# bowl
	_ell(img, 32, 36, 18, 6, Color(0.62, 0.32, 0.17)) # rim
	_ell(img, 32, 36, 15, 4.5, Color(0.44, 0.28, 0.11)) # broth
	for y in range(36, 54): # bowl body
		var k := float(y - 36) / 18.0
		var rx := int(lerpf(18.0, 12.0, k))
		for x in range(32 - rx, 32 + rx + 1):
			var c := Color(0.56, 0.28, 0.15)
			if y < 40:
				c = Color(0.66, 0.36, 0.19)
			if x > 32 + rx - 4:
				c = c.darkened(0.25)
			_px(img, x, y, c)
	_ell(img, 32, 54, 12, 3, Color(0.35, 0.16, 0.08))
	_ln(img, 20, 42, 26, 44, Color(0.8, 0.5, 0.3), 2.0) # highlight
	# chunks in the stew — high contrast, breaking the rim silhouette
	_r(img, 23, 32, 27, 36, Color(1.0, 0.5, 0.1)) # carrot
	_r(img, 35, 31, 39, 35, Color(0.88, 0.84, 0.66)) # potato
	_r(img, 29, 35, 33, 39, Color(0.32, 0.16, 0.09)) # meat
	for h in [[26, 30], [32, 29], [38, 30]]: # herb flecks
		_px(img, int(h[0]), int(h[1]), Color(0.4, 0.7, 0.3))

# ================================================================
# drink painters
# ================================================================
static func _bottle(img: Image, liquid: Color, cap: Color, murky: bool) -> void:
	# neck + cap
	_r(img, 26, 6, 38, 11, cap)
	_r(img, 26, 6, 38, 7, cap.lightened(0.25))
	_r(img, 27, 11, 37, 18, Color(0.75, 0.8, 0.85, 0.55)) # glass neck
	# body
	_rrect(img, 23, 18, 41, 54, 5, Color(0.75, 0.8, 0.85, 0.35))
	# liquid fill
	var top := 26
	for y in range(top, 54):
		for x in range(25, 40):
			var c := liquid
			if y == top:
				c = liquid.lightened(0.35)
			if x < 28:
				c = liquid.lightened(0.2)
			if x > 37:
				c = liquid.darkened(0.25)
			_px(img, x, y, Color(c.r, c.g, c.b, 0.9))
	if murky:
		for s in [[28, 50], [33, 52], [36, 49], [30, 47]]: # sediment
			_ell(img, float(s[0]), float(s[1]), 1.5, 1, liquid.darkened(0.45))
	else:
		_ln(img, 28, 24, 28, 50, Color(1, 1, 1, 0.35), 1.0) # glass shine
		_ln(img, 26, 24, 26, 50, liquid.lightened(0.45), 1.0) # left highlight stripe
	# label
	_r(img, 23, 34, 41, 42, CREAM)
	_r(img, 23, 34, 41, 35, Color(0.7, 0.6, 0.45))
	_ln(img, 26, 38, 38, 38, Color(0.45, 0.4, 0.3))
	_ell(img, 32, 40, 2, 1.5, cap)

static func _soda(img: Image) -> void:
	var red := Color(0.78, 0.14, 0.11)
	_r(img, 22, 16, 42, 52, red)
	_ell(img, 32, 16, 10, 3, Color(0.78, 0.78, 0.82)) # top
	_ell(img, 32, 16, 7, 2, Color(0.55, 0.55, 0.6))
	_ln(img, 29, 16, 36, 16, Color(0.85, 0.85, 0.9)) # tab
	_ell(img, 32, 52, 10, 3, Color(0.5, 0.08, 0.06))
	# bold white band across the top quarter, one emblem shape
	_r(img, 23, 19, 41, 28, Color(0.96, 0.93, 0.86))
	_ln(img, 23, 19, 41, 19, Color(1, 1, 1))
	_ell(img, 32, 36, 7, 7, Color(0.98, 0.8, 0.25))
	_ell(img, 32, 36, 2, 2, Color(1.0, 0.97, 0.9))
	for p in [[27, 44], [37, 44]]: # fizz dots
		_px(img, int(p[0]), int(p[1]), Color(1, 1, 1))
	_r(img, 23, 17, 25, 51, Color(1, 0.5, 0.4, 0.3)) # can highlight
	_r(img, 39, 17, 41, 51, Color(0.4, 0.02, 0.02))

static func _tea(img: Image) -> void:
	_steam(img, 28, 24, 12, Color(1, 1, 1, 0.4))
	_steam(img, 35, 24, 14, Color(1, 1, 1, 0.3))
	# enamel mug
	_rrect(img, 17, 26, 44, 52, 3, Color(0.42, 0.46, 0.52))
	_r(img, 18, 27, 43, 28, Color(0.58, 0.62, 0.68))
	_r(img, 41, 29, 43, 51, Color(0.28, 0.30, 0.35))
	_rrect(img, 17, 26, 44, 28, 3, Color(0.55, 0.58, 0.64))
	_ell(img, 30, 27, 12, 3.5, Color(0.55, 0.36, 0.14)) # tea
	_ell(img, 30, 27, 9, 2, Color(0.68, 0.47, 0.2))
	_px(img, 44, 28, CREAM) # enamel chip
	# handle: thick ring on the right side
	for t in 2:
		_ell_o(img, 49, 39, 5 - t, 7 - t, Color(0.42, 0.46, 0.52))
	# pine sprig across the rim — two bold clusters
	_ln(img, 20, 24, 40, 20, Color(0.25, 0.5, 0.25), 2.0)
	for k in 2:
		_ln(img, 25 + k * 9, 23 - k, 28 + k * 9, 19 - k, Color(0.35, 0.6, 0.3), 2.0)

static func _blood_pack(img: Image) -> void:
	# hanging tab
	_r(img, 29, 8, 35, 14, Color(0.7, 0.72, 0.75))
	_ell(img, 32, 10, 1.5, 1.5, Color(0.2, 0.2, 0.22))
	# bag
	_rrect(img, 20, 14, 44, 52, 7, Color(0.85, 0.88, 0.9, 0.30))
	_r(img, 21, 20, 43, 51, Color(0.55, 0.04, 0.06, 0.95)) # blood
	_r(img, 21, 20, 23, 51, Color(0.72, 0.1, 0.1, 0.95))
	_r(img, 21, 20, 43, 21, Color(0.8, 0.18, 0.16, 0.95))
	# label
	_r(img, 24, 28, 40, 36, Color(0.92, 0.9, 0.86))
	_r(img, 31, 29, 33, 35, Color(0.85, 0.1, 0.1))
	_r(img, 28, 31, 36, 33, Color(0.85, 0.1, 0.1))
	# tube — thick with a joint collar where it meets the bag
	_r(img, 30, 51, 35, 55, Color(0.6, 0.62, 0.66))
	_ln(img, 33, 53, 47, 58, Color(0.8, 0.82, 0.85), 3.0)
	_r(img, 45, 56, 51, 61, Color(0.3, 0.3, 0.33))

# ================================================================
# meds & cures
# ================================================================
static func _bandage(img: Image) -> void:
	# unrolled tail
	_ln(img, 40, 42, 55, 50, CREAM, 6.0)
	for k in 3:
		_px(img, 53 + k, 47 - k, Color(0.8, 0.76, 0.64))
	# roll
	_ell(img, 29, 33, 14, 14, CREAM)
	_ell(img, 29, 33, 7, 7, Color(0.78, 0.74, 0.62))
	_ell(img, 29, 33, 4, 4, Color(0, 0, 0, 0))
	_ln(img, 18, 26, 40, 24, Color(1, 1, 0.95), 2.0)
	# red cross stamp
	_r(img, 27, 27, 31, 39, Color(0.85, 0.15, 0.12))
	_r(img, 22, 31, 36, 35, Color(0.85, 0.15, 0.12))

static func _medkit(img: Image) -> void:
	var olive := Color(0.32, 0.37, 0.24)
	_rrect(img, 14, 24, 50, 52, 3, olive)
	_r(img, 15, 25, 49, 27, olive.lightened(0.18))
	_r(img, 14, 33, 50, 34, olive.darkened(0.3)) # lid seam
	_ell_o(img, 32, 24, 7, 3, olive.darkened(0.2)) # handle
	_r(img, 29, 20, 35, 24, Color(0.25, 0.3, 0.18))
	_r(img, 30, 30, 34, 33, STEEL) # latch
	# red cross
	_r(img, 29, 37, 35, 49, Color(0.86, 0.12, 0.1))
	_r(img, 24, 41, 40, 45, Color(0.86, 0.12, 0.1))
	_px(img, 26, 39, Color(1, 0.5, 0.4))

static func _painkillers(img: Image) -> void:
	_rrect(img, 24, 20, 40, 54, 3, Color(0.78, 0.58, 0.18))
	_r(img, 23, 14, 41, 20, Color(0.92, 0.9, 0.86))
	_r(img, 23, 14, 41, 15, Color(1, 1, 1))
	_r(img, 25, 32, 39, 44, CREAM)
	_ell(img, 32, 38, 3, 3, Color(0.85, 0.1, 0.1))
	_r(img, 25, 32, 39, 33, Color(0.7, 0.6, 0.45))
	_r(img, 26, 21, 27, 53, Color(0.9, 0.72, 0.3))
	# loose pills
	_ell(img, 20, 50, 4, 3, Color(0.95, 0.93, 0.88))
	_ln(img, 17, 50, 23, 50, Color(0.7, 0.68, 0.62))
	_ell(img, 45, 52, 4, 3, Color(0.9, 0.4, 0.35))
	_ln(img, 42, 52, 48, 52, Color(0.65, 0.28, 0.25))

static func _antibiotics(img: Image) -> void:
	_rrect(img, 15, 22, 49, 46, 3, Color(0.72, 0.74, 0.78))
	_rrect(img, 17, 24, 47, 44, 2, Color(0.8, 0.82, 0.85))
	_r(img, 15, 22, 49, 23, Color(0.85, 0.86, 0.9))
	_r(img, 15, 45, 49, 46, Color(0.5, 0.52, 0.56))
	for cy in 2:
		for cx in 2:
			var x := 23 + cx * 10
			var y := 30 + cy * 9
			_ell(img, x, y, 4, 3.5, Color(0.92, 0.94, 0.96))
			_ell(img, x - 1, y - 1, 1.5, 1, Color(1, 1, 1))
			_ell(img, x + 1, y + 1, 2, 1.5, Color(0.7, 0.72, 0.76))
	_r(img, 15, 48, 49, 49, Color(0.7, 0.2, 0.15)) # tear strip

static func _vial(img: Image, liquid: Color, rads := false) -> void:
	_r(img, 26, 10, 38, 18, Color(0.25, 0.25, 0.28)) # cap
	_r(img, 26, 10, 38, 11, Color(0.4, 0.4, 0.44))
	_rrect(img, 24, 18, 40, 53, 4, Color(0.8, 0.85, 0.9, 0.35)) # glass
	_rrect(img, 25, 19, 39, 52, 4, Color(0.55, 0.62, 0.7, 0.5)) # glass outline body
	var top := 24
	for y in range(top, 51):
		for x in range(27, 38):
			var c := liquid
			if y == top:
				c = liquid.lightened(0.4)
			if x < 30:
				c = liquid.lightened(0.2)
			_px(img, x, y, Color(c.r, c.g, c.b, 0.92))
	_ln(img, 29, 22, 29, 50, Color(1, 1, 1, 0.35))
	if rads:
		# bolder trefoil: wider blades, bigger hub
		_ell(img, 32, 37, 8, 8, Color(1.0, 0.85, 0.1))
		_ell(img, 32, 37, 2.5, 2.5, Color(0.1, 0.08, 0.05))
		for a in 3:
			var ang := -PI / 2.0 + a * TAU / 3.0
			_tri(img, Vector2(32, 37), Vector2(32 + cos(ang - 0.6) * 8, 37 + sin(ang - 0.6) * 8), Vector2(32 + cos(ang + 0.6) * 8, 37 + sin(ang + 0.6) * 8), Color(0.1, 0.08, 0.05))

static func _syringe(img: Image) -> void:
	_ln(img, 10, 54, 18, 46, STEEL_HI, 1.0) # needle
	# barrel
	_ln(img, 18, 46, 44, 20, Color(0.85, 0.88, 0.9, 0.8), 8.0)
	_ln(img, 19, 45, 43, 21, Color(0.4, 0.9, 0.5, 0.9), 5.0) # liquid
	_ln(img, 44, 20, 52, 12, Color(0.3, 0.3, 0.33), 4.0) # plunger
	_r(img, 49, 9, 56, 16, Color(0.3, 0.3, 0.33)) # flange
	_r(img, 50, 10, 55, 15, Color(0.45, 0.45, 0.5))
	# graduation ticks
	for k in 3:
		_ln(img, 26 + k * 6, 40 - k * 6, 29 + k * 6, 43 - k * 6, Color(0.2, 0.2, 0.25), 1.0)
	_ln(img, 21, 42, 25, 38, Color(1, 1, 1, 0.5), 1.0) # shine

static func _flask(img: Image, liquid: Color) -> void:
	if liquid.g > liquid.r: # silverleaf: pale glow
		_glow(img, 32, 40, 22, Color(0.7, 0.9, 0.9, 0.3))
	_rrect(img, 28, 12, 36, 26, 2, Color(0.8, 0.85, 0.9, 0.4)) # neck
	_r(img, 27, 9, 37, 13, Color(0.5, 0.36, 0.2)) # cork
	_r(img, 27, 9, 37, 10, Color(0.62, 0.46, 0.26))
	_ell(img, 32, 40, 14, 14, Color(0.82, 0.86, 0.9, 0.35)) # bulb
	_ell(img, 32, 41, 11, 11, Color(liquid.r, liquid.g, liquid.b, 0.9))
	_ell(img, 28, 36, 3, 4, Color(liquid.r, liquid.g, liquid.b, 1.0).lightened(0.3))
	_ln(img, 23, 32, 25, 34, Color(1, 1, 1, 0.4), 1.0)
	if liquid.g > liquid.r:
		_ell(img, 32, 40, 5, 2, Color(0.55, 0.85, 0.7)) # leaf
		_ell(img, 34, 41, 2, 1, Color(0.7, 1.0, 0.8))
	else:
		_r(img, 29, 36, 35, 38, Color(0.9, 0.88, 0.84)) # label
		_r(img, 31, 34, 33, 40, Color(0.8, 0.08, 0.08))
		_r(img, 28, 36, 36, 38, Color(0.8, 0.08, 0.08))

# ================================================================
# throwables
# ================================================================
static func _frag(img: Image) -> void:
	var olive := Color(0.32, 0.36, 0.22)
	_ell(img, 32, 36, 13, 14, olive)
	_ell(img, 28, 31, 4, 5, olive.lightened(0.2))
	_r(img, 28, 18, 36, 24, olive.darkened(0.15))
	_r(img, 29, 16, 35, 19, Color(0.25, 0.28, 0.18))
	# crosshatch
	for k in 4:
		_ln(img, 21 + k * 6, 26, 25 + k * 6, 48, olive.darkened(0.3), 1.0)
		_ln(img, 21 + k * 6, 48, 25 + k * 6, 26, olive.darkened(0.3), 1.0)
	# spoon lever
	_ln(img, 36, 20, 50, 26, STEEL, 3.0)
	_ell(img, 50, 27, 2, 3, STEEL_HI)
	# pin ring
	_ell_o(img, 24, 18, 4, 4, Color(0.95, 0.8, 0.25))
	_ln(img, 27, 19, 30, 22, Color(0.95, 0.8, 0.25), 1.0)

static func _molotov(img: Image) -> void:
	# bottle
	_rrect(img, 25, 24, 39, 54, 4, Color(0.3, 0.45, 0.25, 0.9))
	_r(img, 26, 25, 38, 26, Color(0.45, 0.62, 0.38, 0.9))
	_r(img, 28, 30, 36, 52, Color(0.2, 0.32, 0.16, 0.95)) # liquid
	_r(img, 28, 30, 30, 52, Color(0.32, 0.48, 0.26, 0.95))
	_r(img, 29, 16, 35, 24, Color(0.42, 0.58, 0.35, 0.85)) # neck
	_ln(img, 31, 18, 33, 28, Color(1, 1, 1, 0.3), 1.0)
	# rag wick
	_ln(img, 32, 17, 31, 8, CREAM, 4.0)
	for k in 3:
		_px(img, 29 + k * 2, 6 + (k % 2), Color(0.85, 0.8, 0.68))
	# flame
	_ell(img, 31, 6, 3, 4, Color(1.0, 0.62, 0.1))
	_ell(img, 31, 6, 1.5, 2, Color(1.0, 0.92, 0.5))

static func _noisemaker(img: Image) -> void:
	_rrect(img, 17, 26, 47, 52, 3, Color(0.62, 0.53, 0.34))
	_r(img, 18, 27, 46, 29, Color(0.75, 0.66, 0.45))
	_r(img, 17, 26, 47, 27, Color(0.75, 0.66, 0.45))
	_ln(img, 44, 22, 54, 10, STEEL, 2.0) # antenna
	_ell(img, 54, 10, 1.5, 1.5, Color(1, 0.2, 0.15)) # red tip
	for cy in 3: # speaker grill
		for cx in 3:
			_ell(img, 25 + cx * 5, 34 + cy * 5, 1.2, 1.2, Color(0.3, 0.24, 0.14))
	_r(img, 38, 32, 45, 44, Color(0.2, 0.18, 0.12)) # screen
	_r(img, 39, 34, 43, 40, Color(0.9, 0.55, 0.1))
	for k in 3:
		_r(img, 39, 34 + k * 3, 41 + k, 35 + k * 3, Color(0.2, 0.18, 0.12))
	_r(img, 20, 47, 44, 50, Color(0.5, 0.42, 0.26)) # base plate

# ================================================================
# materials & tools
# ================================================================
static func _scrap(img: Image) -> void:
	_rrect(img, 26, 32, 52, 52, 2, Color(0.36, 0.35, 0.34))
	_r(img, 27, 33, 51, 34, Color(0.5, 0.48, 0.46))
	_ln(img, 30, 42, 48, 48, Color(0.55, 0.28, 0.12), 3.0) # rust patch
	_rrect(img, 12, 14, 40, 38, 2, Color(0.46, 0.46, 0.45))
	_r(img, 13, 15, 39, 16, Color(0.62, 0.61, 0.58))
	_r(img, 12, 32, 40, 38, Color(0.28, 0.27, 0.27))
	_ln(img, 18, 24, 34, 20, Color(0.6, 0.32, 0.14), 2.0)
	_ell(img, 17, 19, 1.5, 1.5, STEEL_HI) # bolts
	_ell(img, 35, 33, 1.5, 1.5, STEEL_HI)
	_ln(img, 20, 30, 32, 28, STEEL_LO, 1.0)

static func _cloth(img: Image) -> void:
	_rrect(img, 14, 34, 50, 52, 3, Color(0.5, 0.4, 0.3))
	_rrect(img, 17, 24, 47, 40, 3, Color(0.6, 0.5, 0.39))
	_rrect(img, 20, 15, 44, 30, 3, Color(0.68, 0.58, 0.45))
	_ln(img, 20, 22, 44, 22, Color(0.42, 0.34, 0.26)) # fold seams
	_ln(img, 17, 32, 47, 32, Color(0.38, 0.3, 0.23))
	_ln(img, 23, 17, 25, 29, Color(0.42, 0.34, 0.26))
	_r(img, 14, 50, 50, 52, Color(0.3, 0.23, 0.17)) # grounding shadow
	_r(img, 24, 27, 28, 29, Color(0.8, 0.72, 0.6)) # patch
	_r(img, 24, 27, 28, 28, Color(0.9, 0.84, 0.72))

static func _parts(img: Image) -> void:
	# gear
	var cx := 26
	var cy := 38
	_ell(img, cx, cy, 9, 9, STEEL)
	_ell(img, cx, cy, 4, 4, Color(0, 0, 0, 0))
	for k in 8:
		var a := k * TAU / 8.0
		var tx := int(cx + cos(a) * 10.0)
		var ty := int(cy + sin(a) * 10.0)
		_r(img, tx - 1, ty - 1, tx + 1, ty + 1, STEEL_HI)
	_ell(img, cx - 3, cy - 3, 2, 2, Color(0.7, 0.7, 0.72))
	# spring
	for k in 5:
		_ln(img, 42, 22 + k * 6, 52, 25 + k * 6, Color(0.75, 0.76, 0.8), 2.0)
	# firing pin
	_r(img, 40, 48, 52, 52, STEEL_LO)
	_r(img, 41, 49, 51, 51, STEEL)

static func _herb(img: Image) -> void:
	_glow(img, 30, 30, 20, Color(0.7, 0.95, 0.8, 0.3))
	_ln(img, 32, 54, 29, 14, Color(0.35, 0.55, 0.35), 2.0)
	for k in 5:
		var y := 18 + k * 7
		var dir := -1 if k % 2 == 0 else 1
		_ell(img, 29 + dir * 6, y, 5, 2, Color(0.72, 0.95, 0.82))
		_ell(img, 29 + dir * 9, y - 1, 2, 1, Color(0.85, 1.0, 0.9))
	_ell(img, 29, 12, 3, 3, Color(0.85, 1.0, 0.9))
	_px(img, 28, 11, Color(1, 1, 1))

static func _pine(img: Image) -> void:
	_ln(img, 14, 50, 50, 18, Color(0.28, 0.17, 0.08), 4.0) # dark branch
	_ln(img, 14, 50, 50, 18, Color(0.4, 0.26, 0.13), 2.0)
	for k in 5:
		var t := 0.18 + k * 0.15
		var bx := int(lerpf(16.0, 48.0, t))
		var by := int(lerpf(46.0, 20.0, t))
		_px(img, bx - 6, by - 2, Color(0.1, 0.2, 0.1)) # dark base under each cluster
		_ln(img, bx, by, bx - 7, by - 2, Color(0.22, 0.5, 0.22), 2.0)
		_ln(img, bx, by, bx + 3, by + 4, Color(0.3, 0.6, 0.3), 2.0)

static func _jerrycan(img: Image) -> void:
	var red := Color(0.62, 0.15, 0.1)
	_rrect(img, 16, 18, 48, 54, 3, red)
	_r(img, 17, 19, 47, 21, Color(0.78, 0.24, 0.16))
	_r(img, 16, 50, 48, 54, Color(0.42, 0.08, 0.06))
	# X emboss
	_ln(img, 20, 28, 44, 48, red.lightened(0.22), 4.0)
	_ln(img, 20, 48, 44, 28, red.darkened(0.25), 4.0)
	# handle slot
	_rrect(img, 22, 18, 42, 26, 2, Color(0.35, 0.08, 0.06))
	_rrect(img, 24, 20, 40, 24, 2, Color(0.12, 0.05, 0.04))
	# cap + sticker
	_r(img, 41, 14, 47, 19, Color(0.85, 0.75, 0.2))
	_r(img, 42, 15, 46, 18, Color(0.95, 0.85, 0.3))
	_r(img, 20, 33, 26, 38, CREAM)
	_px(img, 22, 35, Color(0.6, 0.5, 0.3))

static func _rod(img: Image) -> void:
	_ln(img, 12, 54, 54, 10, Color(0.5, 0.33, 0.16), 2.0)
	_ln(img, 12, 54, 54, 10, Color(0.65, 0.45, 0.22), 1.0)
	# reel
	_ell(img, 25, 42, 5, 5, Color(0.3, 0.32, 0.36))
	_ell(img, 25, 42, 3, 3, Color(0.5, 0.52, 0.58))
	_ln(img, 25, 42, 30, 38, Color(0.7, 0.72, 0.78), 2.0)
	_ln(img, 21, 45, 17, 49, Color(0.2, 0.2, 0.24), 2.0) # reel foot
	# line + hook
	_ln(img, 54, 10, 50, 40, Color(0.95, 0.95, 0.95), 1.0)
	_ell_o(img, 50, 44, 3, 3, Color(0.95, 0.95, 0.95))
	_ell(img, 50, 47, 3, 1, Color(0, 0, 0, 0))
	_ell(img, 50, 42, 2, 2, Color(0.9, 0.2, 0.15)) # lure

static func _campkit(img: Image) -> void:
	# stones ring
	for k in 6:
		var a := k * TAU / 6.0
		_ell(img, 32 + cos(a) * 16.0, 46 + sin(a) * 6.0, 4, 3, Color(0.48, 0.46, 0.44))
	_ell(img, 32 + cos(0.5) * 16.0 - 1, 45 + sin(0.5) * 6.0 - 1, 1.5, 1, Color(0.62, 0.6, 0.56))
	# logs
	_ln(img, 20, 48, 44, 42, Color(0.42, 0.27, 0.13), 5.0)
	_ln(img, 20, 42, 44, 48, Color(0.5, 0.33, 0.17), 5.0)
	_ell(img, 44, 42, 2, 2, Color(0.66, 0.5, 0.3))
	_ell(img, 20, 48, 2, 2, Color(0.66, 0.5, 0.3))
	# kindling + starter flame silhouette
	_ln(img, 28, 44, 36, 38, Color(0.55, 0.4, 0.2), 2.0)
	_tri(img, Vector2(32, 26), Vector2(36, 40), Vector2(28, 40), Color(0.9, 0.5, 0.1))
	_tri(img, Vector2(32, 31), Vector2(35, 40), Vector2(29, 40), Color(1.0, 0.8, 0.3))

# ================================================================
# valuables
# ================================================================
static func _ring(img: Image) -> void:
	_ell_o(img, 32, 36, 11, 11, Color(1.0, 0.8, 0.28))
	_ell_o(img, 32, 36, 10, 10, Color(1.0, 0.8, 0.28))
	_ell_o(img, 32, 36, 8, 8, Color(0.75, 0.55, 0.15))
	_ln(img, 24, 28, 27, 25, Color(1, 1, 0.9), 2.0) # shine
	_ell(img, 32, 22, 3, 3, Color(0.9, 0.92, 1.0)) # gem
	_tri(img, Vector2(32, 18), Vector2(35, 22), Vector2(32, 25), Color(1, 1, 1))

static func _watch(img: Image) -> void:
	_ell(img, 32, 36, 13, 13, STEEL)
	_ell(img, 32, 36, 11, 11, Color(0.92, 0.88, 0.78))
	_ell(img, 30, 34, 3, 3, Color(1, 1, 0.95)) # face shine
	for k in 4: # ticks
		var a := k * TAU / 4.0
		_px(img, int(32 + cos(a) * 9.0), int(36 + sin(a) * 9.0), Color(0.3, 0.28, 0.24))
	_ln(img, 32, 36, 32, 29, Color(0.15, 0.14, 0.12), 1.0) # minute ~41
	_ln(img, 32, 36, 27, 39, Color(0.15, 0.14, 0.12), 2.0) # hour ~9
	_ell(img, 32, 36, 1, 1, Color(0.4, 0.38, 0.34))
	_r(img, 44, 34, 47, 38, STEEL_HI) # crown
	for k in 5: # chain
		_ell_o(img, 18 + k * 3, 14 - k * 2, 1.5, 1.5, Color(0.8, 0.8, 0.75))

static func _vinyl(img: Image) -> void:
	_ell(img, 32, 34, 16, 16, Color(0.09, 0.09, 0.10))
	_ell_o(img, 32, 34, 13, 13, Color(0.16, 0.16, 0.18))
	_ell_o(img, 32, 34, 10, 10, Color(0.16, 0.16, 0.18))
	_ell(img, 32, 34, 6, 6, Color(0.86, 0.62, 0.2))
	_ell(img, 32, 34, 1.5, 1.5, Color(0.09, 0.09, 0.10))
	_ln(img, 21, 25, 27, 19, Color(1, 1, 1, 0.25), 2.0) # sheen
	_ln(img, 43, 44, 45, 42, Color(1, 1, 1, 0.18), 1.0)
	_ell(img, 30, 32, 1, 1, Color(1, 0.9, 0.6))

static func _crystals(img: Image) -> void:
	_glow(img, 32, 42, 20, Color(0.45, 1.0, 0.55, 0.3))
	var green := Color(0.45, 0.95, 0.5)
	_tri(img, Vector2(32, 8), Vector2(24, 50), Vector2(40, 50), green)
	_tri(img, Vector2(32, 8), Vector2(24, 50), Vector2(29, 50), Color(0.7, 1.0, 0.75))
	_tri(img, Vector2(18, 24), Vector2(12, 50), Vector2(24, 50), green.darkened(0.15))
	_tri(img, Vector2(46, 30), Vector2(41, 50), Vector2(52, 50), green.darkened(0.1))
	_tri(img, Vector2(46, 30), Vector2(41, 50), Vector2(45, 50), Color(0.65, 1.0, 0.7))
	_ln(img, 32, 10, 32, 48, Color(0.8, 1.0, 0.85), 1.0)
	for p in [[28, 20], [36, 30], [30, 40]]:
		_px(img, int(p[0]), int(p[1]), Color(1, 1, 1))

static func _note(img: Image) -> void:
	_r(img, 16, 12, 48, 52, Color(0.88, 0.84, 0.70))
	_r(img, 16, 12, 17, 52, Color(0.78, 0.74, 0.6))
	_r(img, 16, 12, 48, 13, Color(0.94, 0.9, 0.78))
	# folded corner
	_tri(img, Vector2(48, 12), Vector2(48, 22), Vector2(48, 12), Color(0, 0, 0, 0))
	for k in 10:
		_r(img, 38 + k, 12 + k, 39 + k, 13 + k, Color(0.7, 0.66, 0.52))
	_tri(img, Vector2(48, 12), Vector2(38, 22), Vector2(48, 22), Color(0.72, 0.68, 0.55))
	# scribbles — staggered dashes with gaps
	for k in 4:
		var y := 21 + k * 7
		_ln(img, 21, y, 28, y, Color(0.4, 0.36, 0.3))
		_ln(img, 31, y, 39 if k % 2 == 0 else 35, y, Color(0.4, 0.36, 0.3))
	_ln(img, 21, 47, 29, 47, Color(0.4, 0.36, 0.3))
	# stamp — clear of the text block
	_ell_o(img, 42, 44, 5, 4, Color(0.75, 0.2, 0.15))
	_ln(img, 21, 18, 40, 17, Color(0.3, 0.27, 0.22), 2.0) # title line

static func _crate(img: Image) -> void:
	_rrect(img, 12, 18, 52, 50, 2, Color(0.42, 0.32, 0.18))
	_r(img, 13, 19, 51, 21, Color(0.55, 0.43, 0.25))
	_r(img, 13, 44, 51, 49, Color(0.3, 0.22, 0.12))
	_ln(img, 12, 18, 52, 50, Color(0.35, 0.26, 0.14), 3.0)
	_ln(img, 12, 50, 52, 18, Color(0.35, 0.26, 0.14), 3.0)
	_ell(img, 16, 22, 1.5, 1.5, STEEL_HI)
	_ell(img, 48, 46, 1.5, 1.5, STEEL_HI)

# ================================================================
# weapons / melee / armor (silhouettes with tone + accents)
# ================================================================
# Firearms are side views, muzzle right: shaded gunmetal (lit top edge, dark
# underside), wood or polymer furniture, real sights and magazines, and the
# scavenger touches — tape wraps, cloth repairs, rust bloom.
const GUN_D := Color(0.17, 0.18, 0.2)
const GUN_M := Color(0.31, 0.32, 0.35)
const GUN_L := Color(0.49, 0.5, 0.54)
const WOOD_D := Color(0.3, 0.17, 0.08)
const WOOD_M := Color(0.47, 0.28, 0.12)
const WOOD_L := Color(0.62, 0.4, 0.18)
const POLY := Color(0.15, 0.15, 0.14)
const OD := Color(0.31, 0.34, 0.19)
const TAPE := Color(0.62, 0.58, 0.46)
const RUSTC := Color(0.55, 0.26, 0.1)
const GLASS := Color(0.55, 0.86, 0.96)

# shaded strip: highlight along the top, shadow along the bottom
static func _sh(img: Image, x0: int, y0: int, x1: int, y1: int, c: Color) -> void:
	_r(img, x0, y0, x1, y1, c)
	_r(img, x0, y0, x1, y0, c.lightened(0.3))
	if y1 - y0 >= 2:
		_r(img, x0, y1, x1, y1, c.darkened(0.42))

static func _quad(img: Image, a: Vector2, b: Vector2, c: Vector2, d: Vector2, col: Color) -> void:
	_tri(img, a, b, c, col)
	_tri(img, a, c, d, col)

static func _hash(x: int, y: int, s: int) -> float:
	var n := (x * 374761393 + y * 668265263 + s * 982451653) & 0x7fffffff
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7fffffff
	return float((n ^ (n >> 16)) & 0xffff) / 65535.0

# deterministic rust / wear specks over pixels already painted inside the rect
static func _wear(img: Image, x0: int, y0: int, x1: int, y1: int, col: Color, density: float, seed: int) -> void:
	for y in range(maxi(y0, 0), mini(y1, S - 1) + 1):
		for x in range(maxi(x0, 0), mini(x1, S - 1) + 1):
			if img.get_pixel(x, y).a > 0.5 and _hash(x, y, seed) < density:
				img.set_pixel(x, y, col)

static func _guard(img: Image, x0: int, y0: int, x1: int, y1: int) -> void:
	_ln(img, x0, y0, x0 + 1, y1, GUN_D, 1.0)
	_ln(img, x0 + 1, y1, x1, y1, GUN_D, 1.0)
	_ln(img, x1, y1, x1, y0, GUN_D, 1.0)
	_px(img, x0 + 2, y0 + 1, GUN_L)          # trigger blade

static func _weapon(img: Image, id: String) -> void:
	match id:
		"pistol":
			_sh(img, 17, 20, 46, 27, GUN_M)                       # slide
			for k in 4:
				_r(img, 19 + k * 2, 21, 19 + k * 2, 25, GUN_D)       # rear serrations
			_r(img, 34, 22, 38, 23, GUN_D)                        # ejection port
			_r(img, 18, 18, 20, 19, GUN_D)                        # rear sight
			_r(img, 43, 18, 44, 19, GUN_D)                        # front sight
			_r(img, 46, 22, 48, 25, GUN_D)                        # muzzle
			_r(img, 22, 27, 45, 30, GUN_D)                        # frame
			_r(img, 38, 28, 45, 28, GUN_M)                        # rail
			_quad(img, Vector2(21, 30), Vector2(31, 30), Vector2(28, 47), Vector2(17, 46), POLY)
			_wear(img, 18, 32, 29, 45, POLY.lightened(0.14), 0.3, 3)   # stippled grip
			_r(img, 17, 45, 28, 47, GUN_M)                        # mag base
			_guard(img, 31, 30, 37, 35)
			_wear(img, 17, 20, 46, 27, RUSTC, 0.05, 5)
		"revolver":
			_sh(img, 31, 21, 56, 26, GUN_L)                       # barrel
			_r(img, 31, 20, 55, 20, GUN_M)                        # top rib
			_r(img, 53, 18, 54, 19, GUN_D)                        # front sight
			_r(img, 31, 26, 50, 27, GUN_M)                        # ejector housing
			_sh(img, 22, 19, 31, 31, GUN_M)                       # cylinder
			for k in 3:
				_r(img, 24 + k * 3, 21, 24 + k * 3, 29, GUN_D)       # flutes
			_r(img, 17, 22, 22, 31, GUN_M)                        # frame
			_r(img, 15, 18, 18, 22, GUN_D)                        # hammer spur
			_quad(img, Vector2(17, 30), Vector2(25, 31), Vector2(22, 47), Vector2(12, 45), WOOD_M)
			_ln(img, 18, 32, 14, 44, WOOD_L, 1.0)
			_ln(img, 22, 33, 20, 45, WOOD_D, 1.0)
			_ell(img, 18, 38, 1.2, 1.2, GUN_L)                    # grip screw
			_guard(img, 25, 31, 30, 36)
			_wear(img, 31, 20, 56, 27, RUSTC, 0.04, 9)
		"smg":
			_ln(img, 4, 24, 18, 24, GUN_D, 2.0)                    # wire stock
			_ln(img, 4, 33, 18, 30, GUN_D, 2.0)
			_r(img, 3, 23, 5, 34, GUN_D)
			_sh(img, 18, 21, 44, 31, GUN_M)                       # stamped receiver
			for k in 5:
				_r(img, 21 + k * 4, 23, 22 + k * 4, 24, GUN_D)       # vents
			_r(img, 30, 21, 32, 31, TAPE)                         # tape wrap
			_r(img, 30, 21, 32, 21, TAPE.lightened(0.2))
			_r(img, 36, 18, 38, 20, GUN_D)                        # cocking knob
			_r(img, 20, 19, 22, 20, GUN_D)                        # rear sight
			_r(img, 41, 19, 42, 20, GUN_D)                        # front sight
			_sh(img, 44, 23, 54, 28, GUN_D)                       # barrel shroud
			for k in 4:
				_px(img, 46 + k * 2, 25, GUN_M)
			_quad(img, Vector2(24, 31), Vector2(31, 31), Vector2(30, 49), Vector2(23, 49), GUN_D)   # mag in grip
			_r(img, 25, 33, 25, 46, GUN_M)
			_r(img, 22, 48, 31, 50, GUN_M)
			_r(img, 38, 31, 41, 37, POLY)                         # front strap
			_guard(img, 31, 31, 36, 35)
		"ar":
			_quad(img, Vector2(4, 25), Vector2(17, 25), Vector2(17, 31), Vector2(4, 36), WOOD_M)   # stock
			_r(img, 4, 25, 17, 25, WOOD_L)
			_ln(img, 6, 29, 15, 28, WOOD_D, 1.0)
			_r(img, 3, 25, 4, 36, POLY)                           # butt pad
			_sh(img, 17, 24, 36, 31, GUN_M)                       # receiver
			_r(img, 18, 22, 35, 23, GUN_L)                        # top cover
			_r(img, 26, 26, 30, 27, GUN_D)                        # ejection port
			_r(img, 33, 20, 34, 21, GUN_D)                        # rear sight
			_sh(img, 37, 25, 48, 30, WOOD_M)                      # handguard
			_r(img, 37, 23, 50, 24, GUN_D)                        # gas tube
			_r(img, 41, 25, 42, 30, TAPE)                         # tape wrap
			_sh(img, 48, 26, 57, 28, GUN_D)                       # barrel
			_r(img, 52, 21, 53, 25, GUN_D)                        # front sight post
			_r(img, 57, 25, 60, 29, GUN_D)                        # muzzle brake
			_px(img, 58, 27, GUN_L)
			_quad(img, Vector2(21, 31), Vector2(26, 31), Vector2(24, 41), Vector2(19, 41), POLY)   # grip
			_guard(img, 26, 31, 29, 34)
			_quad(img, Vector2(29, 31), Vector2(35, 31), Vector2(38, 43), Vector2(32, 45), GUN_D)   # banana mag
			_ln(img, 30, 32, 33, 44, GUN_M, 1.0)
			_wear(img, 17, 22, 36, 31, RUSTC, 0.07, 11)
		"shotgun":
			_quad(img, Vector2(2, 26), Vector2(18, 25), Vector2(18, 31), Vector2(2, 35), WOOD_M)   # stock
			_r(img, 2, 26, 18, 26, WOOD_L)
			_ln(img, 5, 30, 14, 28, WOOD_D, 1.0)
			_tri(img, Vector2(13, 31), Vector2(19, 31), Vector2(12, 38), WOOD_M)   # wrist
			_r(img, 1, 26, 2, 35, Color(0.12, 0.1, 0.08))          # recoil pad
			_r(img, 8, 26, 10, 32, TAPE)                          # tape repair
			_sh(img, 18, 23, 31, 31, GUN_M)                       # receiver
			_r(img, 22, 25, 27, 26, GUN_D)
			_sh(img, 31, 23, 60, 26, GUN_L)                       # barrel
			_r(img, 31, 27, 52, 29, GUN_D)                        # magazine tube
			_px(img, 59, 22, Color(0.92, 0.86, 0.6))               # bead
			_sh(img, 34, 26, 47, 31, WOOD_M)                      # pump
			for k in 6:
				_r(img, 35 + k * 2, 27, 35 + k * 2, 30, WOOD_D)
			_guard(img, 20, 31, 25, 34)
			_wear(img, 31, 23, 60, 29, RUSTC, 0.08, 7)
		"dmr":
			_quad(img, Vector2(3, 24), Vector2(16, 25), Vector2(16, 31), Vector2(3, 37), POLY)   # stock
			_r(img, 6, 22, 13, 24, POLY)                          # cheek riser
			_r(img, 2, 24, 3, 37, GUN_D)
			_sh(img, 16, 24, 34, 31, GUN_M)                       # receiver
			_r(img, 16, 22, 34, 23, GUN_D)                        # rail
			_sh(img, 19, 16, 33, 20, GUN_D)                       # scope
			_r(img, 31, 15, 35, 21, GUN_D)
			_r(img, 17, 16, 19, 20, GUN_D)
			_px(img, 35, 17, GLASS)
			_px(img, 35, 18, GLASS.darkened(0.35))
			_r(img, 22, 20, 23, 21, GUN_M)
			_r(img, 29, 20, 30, 21, GUN_M)
			_sh(img, 34, 24, 47, 30, OD)                          # olive handguard
			_sh(img, 47, 26, 60, 28, GUN_D)                       # barrel
			_r(img, 58, 25, 61, 29, GUN_D)                        # flash hider
			_r(img, 26, 31, 31, 40, GUN_D)                        # box mag
			_r(img, 27, 32, 27, 39, GUN_M)
			_quad(img, Vector2(19, 31), Vector2(24, 31), Vector2(22, 40), Vector2(17, 40), POLY)
			_wear(img, 34, 24, 47, 30, OD.darkened(0.3), 0.12, 13)
		"sniper":
			_quad(img, Vector2(2, 25), Vector2(14, 27), Vector2(14, 33), Vector2(2, 38), WOOD_M)   # butt
			_r(img, 1, 25, 2, 38, Color(0.12, 0.1, 0.08))
			_r(img, 14, 28, 44, 33, WOOD_M)                       # stock body / forend
			_r(img, 14, 28, 44, 28, WOOD_L)
			_r(img, 14, 33, 44, 33, WOOD_D)
			_ln(img, 26, 31, 42, 30, WOOD_D, 1.0)
			_tri(img, Vector2(14, 33), Vector2(20, 33), Vector2(14, 38), WOOD_M)   # wrist
			_sh(img, 20, 25, 34, 28, GUN_M)                       # action
			_sh(img, 34, 26, 61, 27, GUN_D)                       # long barrel
			_r(img, 48, 25, 51, 28, TAPE)                         # cloth wrap
			_ln(img, 24, 28, 22, 33, GUN_L, 1.0)                   # bolt handle
			_ell(img, 22, 33, 1.3, 1.3, GUN_L)
			_sh(img, 19, 17, 37, 21, GUN_D)                       # scope tube
			_r(img, 35, 15, 40, 23, GUN_D)                        # objective bell
			_r(img, 16, 16, 19, 22, GUN_D)                        # eyepiece
			_px(img, 40, 17, GLASS)
			_px(img, 40, 18, GLASS)
			_px(img, 40, 19, GLASS.darkened(0.35))
			_r(img, 23, 22, 24, 24, GUN_M)                        # rings
			_r(img, 31, 22, 32, 24, GUN_M)
			_wear(img, 14, 28, 44, 33, WOOD_D, 0.06, 17)
		"lmg":
			_quad(img, Vector2(2, 23), Vector2(14, 24), Vector2(14, 32), Vector2(2, 36), POLY)   # stock
			_r(img, 1, 23, 2, 36, GUN_D)
			_sh(img, 14, 22, 40, 32, GUN_M)                       # receiver
			_r(img, 16, 20, 38, 21, GUN_D)                        # feed cover
			_ln(img, 24, 20, 26, 16, GUN_D, 1.5)                   # carry handle
			_ln(img, 26, 16, 34, 16, GUN_D, 1.5)
			_ln(img, 34, 16, 36, 20, GUN_D, 1.5)
			_sh(img, 40, 23, 52, 30, GUN_D)                       # heat shield
			for k in 4:
				_r(img, 42 + k * 3, 25, 43 + k * 3, 27, Color(0.04, 0.04, 0.04))
			_sh(img, 52, 25, 60, 27, GUN_D)                       # barrel
			_r(img, 59, 24, 61, 28, GUN_D)
			_rrect(img, 20, 32, 34, 45, 1, OD)                    # ammo box
			_r(img, 20, 32, 34, 32, OD.lightened(0.25))
			_r(img, 22, 37, 32, 38, OD.darkened(0.3))
			for k in 4:
				_r(img, 34 + k, 31 - k, 35 + k, 32 - k, Color(0.85, 0.68, 0.25))   # belt
			_quad(img, Vector2(14, 32), Vector2(19, 32), Vector2(17, 41), Vector2(12, 41), POLY)
			_ln(img, 50, 30, 45, 44, GUN_D, 1.5)                   # bipod
			_ln(img, 50, 30, 55, 44, GUN_D, 1.5)
			_wear(img, 14, 22, 40, 32, RUSTC, 0.06, 19)
		"crossbow":
			_ln(img, 6, 37, 40, 31, WOOD_M, 4.0)                   # stock
			_ln(img, 6, 36, 40, 30, WOOD_L, 1.0)
			_quad(img, Vector2(16, 35), Vector2(21, 34), Vector2(19, 43), Vector2(14, 43), POLY)
			_r(img, 22, 29, 46, 31, GUN_M)                        # rail
			_ln(img, 46, 30, 45, 18, GUN_L, 2.0)                   # limbs
			_ln(img, 45, 18, 41, 10, GUN_L, 2.0)
			_ln(img, 46, 31, 45, 43, GUN_L, 2.0)
			_ln(img, 45, 43, 41, 51, GUN_L, 2.0)
			_ln(img, 41, 10, 24, 30, Color(0.86, 0.85, 0.77), 1.0) # string
			_ln(img, 41, 51, 24, 31, Color(0.86, 0.85, 0.77), 1.0)
			_ln(img, 24, 28, 56, 28, Color(0.62, 0.44, 0.22), 1.0) # loaded bolt
			_tri(img, Vector2(56, 26), Vector2(60, 28), Vector2(56, 30), GUN_L)
			_r(img, 30, 25, 34, 27, GUN_D)                        # dot sight
			_px(img, 34, 26, Color(0.9, 0.3, 0.2))
		_:
			_sh(img, 6, 26, 58, 32, GUN_M)

static func _melee_w(img: Image, id: String) -> void:
	match id:
		"knife":
			_ln(img, 13, 51, 25, 39, POLY, 4.0)                    # grip
			for k in 3:
				_ln(img, 16 + k * 3, 50 - k * 3, 14 + k * 3, 47 - k * 3, POLY.lightened(0.2), 1.0)
			_ln(img, 22, 36, 29, 43, GUN_M, 2.0)                   # guard
			_tri(img, Vector2(26, 37), Vector2(48, 14), Vector2(30, 41), Color(0.66, 0.68, 0.73))   # blade
			_ln(img, 27, 37, 47, 15, Color(0.86, 0.88, 0.92), 1.0) # edge glint
			_ln(img, 30, 37, 42, 24, Color(0.45, 0.47, 0.52), 1.0) # fuller
		"machete":
			_ln(img, 10, 54, 22, 42, WOOD_M, 4.0)                  # grip
			_ell(img, 14, 50, 1.0, 1.0, GUN_L)
			_ell(img, 19, 45, 1.0, 1.0, GUN_L)
			_ln(img, 20, 39, 26, 45, GUN_D, 2.0)
			_quad(img, Vector2(23, 40), Vector2(53, 8), Vector2(58, 10), Vector2(27, 45), Color(0.62, 0.63, 0.66))   # long blade
			_ln(img, 26, 44, 57, 10, Color(0.85, 0.86, 0.88), 1.0)
			_wear(img, 23, 8, 58, 45, RUSTC, 0.12, 23)
		"axe":
			_ln(img, 14, 54, 44, 14, WOOD_M, 4.0)                  # haft
			_ln(img, 15, 52, 43, 15, WOOD_L, 1.0)
			_r(img, 16, 46, 20, 50, TAPE)                         # grip tape
			_quad(img, Vector2(38, 14), Vector2(52, 6), Vector2(57, 22), Vector2(44, 26), Color(0.42, 0.42, 0.45))   # head
			_ln(img, 52, 6, 57, 22, Color(0.82, 0.83, 0.86), 1.0)  # honed edge
			_quad(img, Vector2(38, 14), Vector2(44, 12), Vector2(46, 22), Vector2(42, 26), Color(0.62, 0.17, 0.11))   # red paint
			_wear(img, 38, 6, 57, 26, RUSTC, 0.12, 29)
		"sledge":
			_ln(img, 12, 54, 42, 16, WOOD_M, 4.0)
			_ln(img, 13, 52, 41, 17, WOOD_L, 1.0)
			_r(img, 14, 47, 19, 52, TAPE)
			_rrect(img, 32, 8, 56, 23, 2, GUN_M)                  # head
			_r(img, 33, 9, 55, 10, GUN_L)
			_r(img, 32, 20, 56, 23, GUN_D)
			_r(img, 32, 8, 34, 23, GUN_D)                         # struck faces
			_r(img, 54, 8, 56, 23, GUN_D)
			_wear(img, 32, 8, 56, 23, RUSTC, 0.1, 31)
		"bat":
			_ln(img, 12, 54, 44, 16, WOOD_M, 4.0)
			_ln(img, 38, 22, 49, 10, WOOD_M, 7.0)                  # barrel end
			_ln(img, 37, 21, 47, 10, WOOD_L, 1.0)
			_r(img, 13, 47, 18, 52, TAPE)                         # taped handle
			for k in 4:                                           # nails driven through
				var nx := 40 + k * 3
				var ny := 20 - k * 3
				_ln(img, nx, ny, nx - 4, ny - 4, GUN_L, 1.0)
				_ln(img, nx + 2, ny + 2, nx + 6, ny + 6, GUN_L, 1.0)
			_wear(img, 36, 8, 50, 24, Color(0.45, 0.06, 0.04), 0.1, 37)   # old blood
		"wrench":
			_ln(img, 14, 52, 42, 22, GUN_M, 4.0)                   # handle
			_ln(img, 15, 50, 41, 21, GUN_L, 1.0)
			_ell(img, 14, 51, 3.0, 3.0, GUN_M)                     # hang hole
			_ell(img, 14, 51, 1.2, 1.2, Color(0, 0, 0, 0))
			_quad(img, Vector2(38, 20), Vector2(46, 12), Vector2(52, 17), Vector2(44, 26), GUN_M)   # head
			_r(img, 47, 6, 50, 14, GUN_M)                         # fixed jaw
			_r(img, 52, 12, 55, 19, GUN_M)                        # sliding jaw
			_r(img, 40, 19, 44, 21, GUN_D)                        # adjuster worm
			_wear(img, 14, 6, 55, 52, RUSTC, 0.06, 41)
		_:
			_ln(img, 12, 52, 50, 12, WOOD, 4.0)

static func _armor_w(img: Image, id: String) -> void:
	var slot: String = ItemDB.ARMOR.get(id, {}).get("slot", "body")
	match id:
		"gas_mask":
			_ell(img, 32, 32, 13, 14, Color(0.35, 0.38, 0.33))
			_ell(img, 32, 26, 13, 7, Color(0.28, 0.3, 0.26))
			_ell(img, 26, 28, 4, 3, Color(0.6, 0.75, 0.7)) # lenses
			_ell(img, 38, 28, 4, 3, Color(0.6, 0.75, 0.7))
			_ell(img, 26, 28, 1.5, 1.5, Color(0.2, 0.25, 0.3))
			_ell(img, 38, 28, 1.5, 1.5, Color(0.2, 0.25, 0.3))
			_ell(img, 32, 40, 4, 5, Color(0.25, 0.27, 0.23)) # filter
			_ell(img, 32, 39, 2, 2, Color(0.45, 0.47, 0.42))
			_ln(img, 20, 40, 12, 46, Color(0.28, 0.3, 0.26), 2.0) # straps
			_ln(img, 44, 40, 52, 46, Color(0.28, 0.3, 0.26), 2.0)
		"beanie":
			var kn := Color(0.45, 0.32, 0.2)
			_ell(img, 32, 34, 14, 12, kn)
			_ell(img, 28, 30, 8, 7, kn.lightened(0.12))
			_r(img, 18, 34, 46, 42, kn)
			for x in range(19, 46, 3):                  # rib knit
				_ln(img, x, 25, x, 42, kn.darkened(0.2))
			_r(img, 18, 37, 46, 44, Color(0.55, 0.42, 0.28))
			_r(img, 18, 37, 46, 37, Color(0.68, 0.54, 0.38))
			_ell(img, 32, 21, 4, 3, Color(0.6, 0.47, 0.32)) # pompom
			_wear(img, 18, 20, 46, 44, kn.darkened(0.35), 0.06, 11)
		"hood":
			var hc := Color(0.3, 0.27, 0.21)
			_tri(img, Vector2(16, 52), Vector2(32, 9), Vector2(48, 52), hc)
			_tri(img, Vector2(32, 9), Vector2(48, 52), Vector2(38, 52), hc.darkened(0.3))
			_tri(img, Vector2(16, 52), Vector2(32, 9), Vector2(22, 52), hc.lightened(0.15))
			_ell(img, 32, 36, 9, 11, Color(0.05, 0.04, 0.03))
			_ell_o(img, 32, 36, 10, 12, hc.lightened(0.25))  # rolled rim of the opening
			_ln(img, 32, 10, 32, 24, hc.darkened(0.45))       # centre seam
			_wear(img, 16, 10, 48, 52, hc.darkened(0.4), 0.05, 13)
		"scrap_helmet":
			var rs := Color(0.48, 0.3, 0.16)
			_ell(img, 32, 32, 16, 15, rs)
			_r(img, 16, 32, 48, 44, rs)
			_ell(img, 27, 26, 7, 6, rs.lightened(0.2))
			_r(img, 40, 24, 47, 44, rs.darkened(0.25))
			_r(img, 14, 42, 50, 46, Color(0.36, 0.34, 0.3))    # welded brim strip
			_r(img, 14, 42, 50, 42, Color(0.55, 0.52, 0.46))
			_r(img, 20, 33, 44, 37, Color(0.08, 0.07, 0.06))   # visor slit
			_ln(img, 32, 18, 32, 32, Color(0.3, 0.2, 0.12), 2.0) # weld seam
			for p in [[19, 44], [26, 44], [38, 44], [45, 44], [30, 21], [34, 27]]:
				_px(img, int(p[0]), int(p[1]), Color(0.72, 0.68, 0.58))
			_wear(img, 16, 16, 48, 46, Color(0.62, 0.36, 0.14), 0.1, 17)
			_wear(img, 16, 16, 48, 46, Color(0.28, 0.16, 0.08), 0.07, 19)
		"military_helmet":
			var od := Color(0.33, 0.36, 0.22)
			_ell(img, 32, 33, 18, 16, od)
			_r(img, 12, 38, 52, 42, od.darkened(0.2))         # flared brim
			_ell(img, 26, 26, 8, 6, od.lightened(0.18))
			_ell(img, 42, 34, 6, 7, od.darkened(0.22))
			for k in 5:                                       # net cover
				_ln(img, 16 + k * 7, 20, 22 + k * 6, 38, od.darkened(0.35))
			_ln(img, 16, 28, 48, 28, od.darkened(0.35))
			_r(img, 26, 24, 38, 27, Color(0.2, 0.2, 0.16))    # goggle band
			_ln(img, 16, 42, 22, 52, Color(0.2, 0.18, 0.12), 2.0) # chin strap
			_ln(img, 48, 42, 42, 52, Color(0.2, 0.18, 0.12), 2.0)
			_wear(img, 12, 16, 52, 42, od.lightened(0.3), 0.04, 23)
		"jacket":
			# washed-out, grimy denim: grey-blue, faded at the seams, dirt at the hem
			_coat(img, Color(0.3, 0.35, 0.42), Color(0.66, 0.52, 0.34), "buttons", 29)
			# chest pockets with pointed flaps, copper snaps
			for px in [22, 36]:
				_r(img, px, 24, px + 5, 31, Color(0.27, 0.32, 0.38))
				_tri(img, Vector2(px, 23), Vector2(px + 6, 23), Vector2(px + 3, 27), Color(0.37, 0.42, 0.48))
				_px(img, px + 3, 25, Color(0.62, 0.44, 0.26))
			_r(img, 18, 49, 46, 52, Color(0.25, 0.29, 0.34))   # waistband
			_dash(img, 19, 50, 45, 50, Color(0.62, 0.5, 0.33))
			_wear(img, 18, 14, 46, 30, Color(0.47, 0.5, 0.52), 0.05, 33)     # bleached wear on the chest
			_wear(img, 9, 40, 55, 52, Color(0.3, 0.25, 0.18), 0.12, 35)      # ground-in dirt round the hem and cuffs
		"parka":
			_coat(img, Color(0.38, 0.42, 0.27), Color(0.55, 0.58, 0.4), "zip", 31)
			for y in [24, 32, 40]:                             # quilting
				_ln(img, 19, y, 45, y, Color(0.27, 0.3, 0.19))
				_ln(img, 19, y + 1, 45, y + 1, Color(0.47, 0.52, 0.34))
			# fur-trimmed hood ruff round the collar
			for k in 40:
				var a := PI * (0.95 + float(k) / 40.0 * 1.1)
				var fx := 32.0 + cos(a) * 11.0
				var fy := 13.0 + sin(a) * 6.0
				_ell(img, fx, fy, 2.5, 2.5, Color(0.72, 0.62, 0.46).darkened(_hash(k, 3, 5) * 0.3))
			_r(img, 23, 42, 28, 47, Color(0.3, 0.33, 0.21))
			_r(img, 36, 42, 41, 47, Color(0.3, 0.33, 0.21))
		"leather":
			_coat(img, Color(0.22, 0.14, 0.1), Color(0.45, 0.32, 0.22), "asym", 37)
			# road-worn sheen and shoulder studs
			_ln(img, 21, 16, 21, 46, Color(0.46, 0.34, 0.26))
			_ln(img, 12, 26, 15, 44, Color(0.42, 0.31, 0.24))
			for p in [[21, 15], [24, 14], [40, 14], [43, 15]]:
				_px(img, int(p[0]), int(p[1]), Color(0.82, 0.8, 0.74))
			_r(img, 18, 47, 46, 49, Color(0.15, 0.1, 0.07))   # belt
			_r(img, 39, 46, 43, 50, Color(0.7, 0.68, 0.6))
			_r(img, 40, 47, 42, 49, Color(0.15, 0.1, 0.07))
		"scrap_armor":
			_coat(img, Color(0.28, 0.2, 0.14), Color(0.42, 0.32, 0.22), "none", 41, true)
			# riveted sheet-metal plates strapped over the vest
			var plates := [[20, 17, 31, 30, Color(0.5, 0.33, 0.18)], [33, 17, 44, 30, Color(0.44, 0.45, 0.42)], [21, 32, 43, 44, Color(0.52, 0.36, 0.2)]]
			for pl in plates:
				var pc: Color = pl[4]
				var x0: int = pl[0]
				var y0: int = pl[1]
				var x1: int = pl[2]
				var y1: int = pl[3]
				_r(img, x0, y0, x1, y1, pc)
				_r(img, x0, y0, x1, y0, pc.lightened(0.3))
				_r(img, x0, y1, x1, y1, pc.darkened(0.45))
				for c in [Vector2i(x0 + 1, y0 + 2), Vector2i(x1 - 1, y0 + 2), Vector2i(x0 + 1, y1 - 2), Vector2i(x1 - 1, y1 - 2)]:
					_px(img, c.x, c.y, Color(0.8, 0.76, 0.66))
			_wear(img, 20, 17, 44, 44, Color(0.62, 0.34, 0.12), 0.1, 43)
			_ln(img, 18, 37, 46, 37, Color(0.16, 0.11, 0.07), 2.0)    # strap
		"riot_armor":
			var pl := Color(0.17, 0.18, 0.2)
			_coat(img, Color(0.12, 0.12, 0.13), Color(0.3, 0.3, 0.32), "none", 47)
			_rrect(img, 20, 16, 44, 40, 5, pl)                 # moulded chest plate
			_rrect(img, 21, 17, 43, 22, 3, pl.lightened(0.25))
			_r(img, 42, 20, 43, 38, pl.darkened(0.4))
			_ell(img, 17, 19, 7, 6, pl.lightened(0.1))         # pauldrons
			_ell(img, 47, 19, 7, 6, pl.darkened(0.1))
			_ell(img, 15, 17, 3, 2, pl.lightened(0.4))
			_r(img, 20, 28, 44, 31, Color(0.78, 0.66, 0.18))   # hazard stripe
			for x in range(21, 44, 4):
				_ln(img, x, 31, x + 3, 28, Color(0.1, 0.1, 0.1))
			_rrect(img, 22, 42, 42, 50, 3, pl)                 # groin plate
			_ln(img, 23, 43, 41, 43, pl.lightened(0.3))
			_wear(img, 12, 14, 52, 50, Color(0.34, 0.34, 0.36), 0.025, 49)
		"military_vest":
			var od := Color(0.36, 0.37, 0.24)
			_coat(img, Color(0.25, 0.26, 0.18), Color(0.3, 0.31, 0.22), "none", 53, true)
			_rrect(img, 19, 16, 45, 48, 3, od)
			_r(img, 19, 16, 45, 17, od.lightened(0.25))
			_r(img, 44, 18, 45, 48, od.darkened(0.35))
			for y in range(20, 30, 3):                         # MOLLE webbing
				_ln(img, 20, y, 44, y, od.darkened(0.3))
			for k in 3:                                        # mag pouches with flaps
				var mx := 21 + k * 8
				_r(img, mx, 31, mx + 6, 44, od.darkened(0.12))
				_r(img, mx, 31, mx + 6, 33, od.lightened(0.15))
				_px(img, mx + 3, 34, Color(0.12, 0.12, 0.1))
				_r(img, mx + 6, 34, mx + 6, 44, od.darkened(0.4))
			_r(img, 23, 21, 31, 24, Color(0.62, 0.58, 0.44))   # name tape
			_wear(img, 19, 16, 45, 48, od.darkened(0.4), 0.05, 59)
		"satchel":
			var lt := Color(0.46, 0.29, 0.15)
			_ln(img, 18, 30, 24, 10, lt.darkened(0.3), 3.0)    # shoulder strap arcing up
			_ln(img, 24, 10, 40, 10, lt.darkened(0.3), 3.0)
			_ln(img, 40, 10, 46, 30, lt.darkened(0.3), 3.0)
			_rrect(img, 14, 26, 50, 52, 4, lt)
			_r(img, 44, 28, 50, 52, lt.darkened(0.3))
			_r(img, 15, 27, 16, 50, lt.lightened(0.25))
			_rrect(img, 14, 24, 50, 40, 4, lt.lightened(0.08))  # flap
			_r(img, 14, 39, 50, 40, lt.darkened(0.45))
			_dash(img, 17, 37, 47, 37, Color(0.82, 0.68, 0.46))
			_dash(img, 17, 27, 47, 27, Color(0.82, 0.68, 0.46))
			_r(img, 29, 34, 35, 44, Color(0.2, 0.13, 0.08))    # buckle strap
			_r(img, 28, 40, 36, 44, Color(0.7, 0.66, 0.56))
			_r(img, 30, 41, 34, 43, Color(0.2, 0.13, 0.08))
			_wear(img, 14, 24, 50, 52, lt.darkened(0.4), 0.07, 61)
		"hiking_pack":
			var hp := Color(0.56, 0.32, 0.18)      # sun-faded canvas, not safety orange
			_rrect(img, 17, 14, 47, 54, 6, hp)
			_r(img, 41, 16, 47, 52, hp.darkened(0.3))
			_r(img, 18, 18, 19, 50, hp.lightened(0.25))
			_rrect(img, 17, 12, 47, 22, 5, hp.darkened(0.12))  # top lid
			_r(img, 17, 21, 47, 22, hp.darkened(0.45))
			_ell(img, 32, 9, 15, 4, Color(0.3, 0.42, 0.36))     # bedroll
			_ln(img, 22, 6, 22, 12, Color(0.15, 0.12, 0.1), 2.0)
			_ln(img, 42, 6, 42, 12, Color(0.15, 0.12, 0.1), 2.0)
			_rrect(img, 22, 34, 42, 50, 3, hp.darkened(0.15)) # front pocket
			_dash(img, 23, 36, 41, 36, Color(0.95, 0.75, 0.5))
			_ln(img, 24, 22, 24, 34, Color(0.18, 0.16, 0.14), 2.0)  # compression straps
			_ln(img, 40, 22, 40, 34, Color(0.18, 0.16, 0.14), 2.0)
			_r(img, 13, 30, 16, 48, Color(0.55, 0.56, 0.58))    # frame rail
			_wear(img, 17, 12, 47, 54, hp.darkened(0.4), 0.05, 67)
		"military_pack":
			var od := Color(0.33, 0.35, 0.22)
			_rrect(img, 15, 12, 49, 55, 5, od)
			_r(img, 43, 14, 49, 53, od.darkened(0.3))
			_r(img, 16, 16, 17, 52, od.lightened(0.25))
			_rrect(img, 15, 11, 49, 22, 4, od.lightened(0.08))
			_r(img, 15, 21, 49, 22, od.darkened(0.45))
			for y in range(26, 36, 3):                         # MOLLE rows
				_ln(img, 20, y, 44, y, od.darkened(0.3))
			_rrect(img, 9, 30, 16, 50, 2, od.darkened(0.1))    # side pouches
			_rrect(img, 48, 30, 55, 50, 2, od.darkened(0.32))
			_rrect(img, 21, 38, 43, 52, 3, od.darkened(0.12))
			_r(img, 21, 38, 43, 39, od.lightened(0.15))
			_r(img, 30, 39, 34, 45, Color(0.12, 0.12, 0.1))     # buckle
			_r(img, 23, 15, 30, 18, Color(0.62, 0.58, 0.44))
			_wear(img, 9, 11, 55, 55, od.darkened(0.4), 0.05, 71)
		_:
			match slot:
				"head":
					_ell(img, 32, 30, 13, 12, Color(0.4, 0.42, 0.38))
					_r(img, 19, 30, 45, 46, Color(0.36, 0.38, 0.34))
					_r(img, 22, 34, 28, 44, Color(0.15, 0.16, 0.14))
					_r(img, 36, 34, 42, 44, Color(0.15, 0.16, 0.14))
				"back":
					_rrect(img, 16, 16, 48, 52, 6, Color(0.36, 0.33, 0.24))
					_rrect(img, 20, 20, 44, 40, 4, Color(0.42, 0.39, 0.28))
				_:
					_coat(img, Color(0.4, 0.38, 0.32), Color(0.6, 0.56, 0.46), "zip", 73)

# 1px stitching: every other pixel along a seam.
static func _dash(img: Image, x0: float, y0: float, x1: float, y1: float, c: Color) -> void:
	var n := maxi(int(Vector2(x1 - x0, y1 - y0).length()), 1)
	for i in range(0, n + 1, 2):
		var f := float(i) / float(n)
		_px(img, int(lerpf(x0, x1, f)), int(lerpf(y0, y1, f)), c)

# A garment seen from the front, lit from the upper left: sleeves angled off the
# shoulders (or a vest's arm holes), body with a lit left edge and a shaded right
# third, collar flaps, a dark neck opening, the front closure (buttons, zip or an
# off-centre biker zip), cuffs, a hem, contrast stitching down every seam, wear specks.
static func _coat(img: Image, base: Color, stitch: Color, closure: String, seed: int, sleeveless := false) -> void:
	var hi := base.lightened(0.22)
	var lo := base.darkened(0.3)
	var dk := base.darkened(0.55)
	if not sleeveless:
		# sleeves: the far (right) one in shade
		_quad(img, Vector2(20, 13), Vector2(25, 19), Vector2(17, 48), Vector2(9, 46), base.darkened(0.08))
		_quad(img, Vector2(44, 13), Vector2(39, 19), Vector2(47, 48), Vector2(55, 46), lo)
		_ln(img, 19, 14, 9, 45, hi)                                  # rim light up the near sleeve
		_quad(img, Vector2(9, 43), Vector2(17, 45), Vector2(17, 49), Vector2(9, 47), dk)   # cuffs
		_quad(img, Vector2(55, 43), Vector2(47, 45), Vector2(47, 49), Vector2(55, 47), dk.darkened(0.2))
		_ln(img, 23, 19, 15, 44, lo.darkened(0.15))                   # sleeve inner crease
		_dash(img, 20, 16, 11, 44, stitch)
		_dash(img, 44, 16, 53, 44, stitch.darkened(0.3))
	_quad(img, Vector2(19, 12), Vector2(45, 12), Vector2(46, 52), Vector2(18, 52), base)
	_quad(img, Vector2(37, 12), Vector2(45, 12), Vector2(46, 52), Vector2(38, 52), lo)  # shaded side
	_ln(img, 19, 13, 18, 51, hi)
	if sleeveless:
		_ell(img, 18, 20, 3, 7, Color(0, 0, 0, 0))                   # arm holes cut in
		_ell(img, 46, 20, 3, 7, Color(0, 0, 0, 0))
	_r(img, 18, 50, 46, 52, dk)                                       # hem
	_dash(img, 19, 49, 45, 49, stitch)
	# neck opening and collar flaps
	_ell(img, 32, 12, 6, 4, Color(0.06, 0.05, 0.04))
	_tri(img, Vector2(25, 10), Vector2(32, 13), Vector2(28, 21), hi)
	_tri(img, Vector2(39, 10), Vector2(32, 13), Vector2(36, 21), base.darkened(0.12))
	_ln(img, 25, 10, 28, 21, dk)
	_ln(img, 39, 10, 36, 21, dk)
	match closure:
		"buttons":
			_ln(img, 32, 16, 32, 49, dk)
			for y in range(19, 48, 7):
				_px(img, 33, y, Color(0.8, 0.52, 0.26))
				_px(img, 34, y, Color(0.55, 0.32, 0.14))
			_dash(img, 30, 17, 30, 48, stitch)
		"zip":
			_ln(img, 32, 16, 32, 50, Color(0.12, 0.12, 0.12))
			for y in range(17, 50, 2):
				_px(img, 31 + (y % 4) / 2, y, Color(0.62, 0.62, 0.6))
			_r(img, 31, 20, 33, 22, Color(0.78, 0.78, 0.74))           # pull
		"asym":
			_ln(img, 36, 14, 28, 50, Color(0.08, 0.06, 0.05), 2.0)
			for k in 9:
				var y := 16 + k * 4
				_px(img, int(lerpf(36.0, 28.0, float(y - 14) / 36.0)) + 1, y, Color(0.75, 0.74, 0.7))
			_r(img, 34, 18, 36, 21, Color(0.85, 0.84, 0.8))
			_tri(img, Vector2(25, 10), Vector2(36, 14), Vector2(24, 26), hi)   # wide lapel
	_wear(img, 9, 10, 55, 52, dk, 0.045, seed)
	_wear(img, 9, 10, 55, 52, hi, 0.012, seed + 1)

static func _ammo(img: Image, id: String) -> void:
	var brass := Color(0.85, 0.68, 0.25)
	var tip := Color(0.45, 0.45, 0.5)
	match id:
		"ammo_12g":
			for k in 3: # red shells, brass base
				var x := 18 + k * 11
				_r(img, x, 14, x + 7, 40, Color(0.75, 0.16, 0.1))
				_r(img, x, 14, x + 7, 18, Color(0.88, 0.3, 0.2))
				_r(img, x - 1, 40, x + 8, 50, brass)
				_r(img, x - 1, 40, x + 8, 42, brass.lightened(0.25))
				_r(img, x + 1, 20, x + 2, 38, Color(0.9, 0.45, 0.35))
		"bolts":
			for k in 2:
				var y := 20 + k * 17
				_ln(img, 10, y + 6, 50, y - 4, Color(0.62, 0.44, 0.22), 2.0) # shaft
				_ln(img, 10, y + 6, 50, y - 4, Color(0.75, 0.56, 0.3), 1.0) # shaft core
				_tri(img, Vector2(50, y - 4), Vector2(58, y - 7), Vector2(52, y + 1), STEEL_HI) # head
				_ln(img, 12, y + 5, 16, y - 2, Color(0.8, 0.7, 0.5), 2.0) # fletch
				_ln(img, 16, y + 5, 20, y - 2, Color(0.8, 0.7, 0.5), 2.0)
		"ammo_44":
			for k in 3:
				var x := 20 + k * 10
				_r(img, x, 18, x + 6, 44, brass)
				_r(img, x, 12, x + 6, 18, tip)
				_r(img, x, 12, x + 6, 13, Color(0.6, 0.6, 0.66))
				_r(img, x + 1, 20, x + 2, 42, brass.lightened(0.3))
				_r(img, x - 1, 44, x + 7, 46, Color(0.6, 0.45, 0.15))
		"ammo_308":
			for k in 2:
				var x := 20 + k * 16
				_r(img, x, 16, x + 7, 46, brass)
				_r(img, x, 10, x + 7, 16, tip)
				_r(img, x + 1, 18, x + 2, 44, brass.lightened(0.3))
				_r(img, x - 1, 46, x + 8, 48, Color(0.6, 0.45, 0.15))
				_ln(img, x + 3, 12, x + 3, 15, Color(0.6, 0.6, 0.66), 1.0)
		_:
			for k in 4:
				var x := 16 + k * 9
				_r(img, x, 20, x + 5, 44, brass)
				_r(img, x, 15, x + 5, 20, tip)
				_r(img, x + 1, 22, x + 2, 42, brass.lightened(0.3))
				_r(img, x - 1, 44, x + 6, 45, Color(0.6, 0.45, 0.15))

static func _pillbottle(img: Image) -> void:
	_rrect(img, 22, 20, 42, 52, 3, Color(0.75, 0.75, 0.78))
	_r(img, 21, 13, 43, 20, Color(0.9, 0.9, 0.92))
	_r(img, 23, 30, 41, 42, CREAM)
	_r(img, 28, 34, 36, 38, Color(0.85, 0.15, 0.12))

# ================================================================
# HUD status glyphs (20x20)
# ================================================================
static func _status_paint(img: Image, name: String) -> void:
	match name:
		"food": # drumstick
			_ell(img, 9, 8, 5, 4, Color(0.72, 0.4, 0.18))
			_ell(img, 8, 7, 2, 1.5, Color(0.9, 0.6, 0.3))
			_ln(img, 12, 11, 16, 15, Color(0.92, 0.9, 0.85), 2.0)
			_ell(img, 16, 15, 1.5, 1.5, Color(0.95, 0.94, 0.9))
		"water":
			_tri(img, Vector2(10, 2), Vector2(14, 9), Vector2(6, 9), Color(0.4, 0.68, 0.9))
			_ell(img, 10, 12, 5, 5, Color(0.4, 0.68, 0.9))
			_ell(img, 10, 13, 3, 3, Color(0.6, 0.82, 0.95))
			_px(img, 8, 10, Color(0.85, 0.95, 1.0))
		"blood":
			_tri(img, Vector2(10, 2), Vector2(14, 9), Vector2(6, 9), Color(0.7, 0.08, 0.1))
			_ell(img, 10, 12, 5, 5, Color(0.7, 0.08, 0.1))
			_ell(img, 10, 13, 2.5, 2.5, Color(0.88, 0.15, 0.15))
		"temp":
			_r(img, 8, 3, 11, 13, Color(0.85, 0.85, 0.9))
			_ell(img, 10, 15, 4, 4, Color(0.9, 0.2, 0.15))
			_r(img, 9, 9, 10, 13, Color(0.9, 0.2, 0.15))
			_px(img, 13, 5, Color(0.4, 0.4, 0.45))
			_px(img, 13, 8, Color(0.4, 0.4, 0.45))
		"weight":
			_rrect(img, 4, 6, 16, 18, 3, Color(0.55, 0.42, 0.25))
			_r(img, 4, 6, 16, 8, Color(0.68, 0.55, 0.34))
			_r(img, 6, 10, 9, 15, Color(0.45, 0.34, 0.2))
			_r(img, 11, 10, 14, 15, Color(0.45, 0.34, 0.2))
			_r(img, 2, 8, 4, 14, Color(0.4, 0.3, 0.18))
			_r(img, 16, 8, 18, 14, Color(0.4, 0.3, 0.18))
		"sick":
			_ell(img, 10, 8, 7, 6, Color(0.92, 0.92, 0.88))
			_r(img, 5, 12, 15, 16, Color(0.92, 0.92, 0.88))
			_ell(img, 7, 8, 2, 2, Color(0.1, 0.1, 0.12))
			_ell(img, 13, 8, 2, 2, Color(0.1, 0.1, 0.12))
			_r(img, 8, 12, 9, 15, Color(0.1, 0.1, 0.12))
			_r(img, 11, 12, 12, 15, Color(0.1, 0.1, 0.12))
		"curse":
			_ell_o(img, 10, 10, 8, 5, Color(0.9, 0.3, 0.5))
			_ell(img, 10, 10, 4, 4, Color(0.5, 0.9, 0.4))
			_ell(img, 10, 10, 1.5, 1.5, Color(0.05, 0.1, 0.05))
		"wet":
			for k in 3:
				var x := 4.0 + k * 6.0
				var y := 6.0 + (k % 2) * 4.0
				_tri(img, Vector2(x, y), Vector2(x + 2.5, y + 4), Vector2(x - 2.5, y + 4), Color(0.4, 0.68, 0.9))
				_ell(img, x, y + 5.5, 2.5, 2.5, Color(0.4, 0.68, 0.9))
		"tough":
			_tri(img, Vector2(10, 2), Vector2(17, 5), Vector2(16, 12), Color(0.85, 0.7, 0.2))
			_tri(img, Vector2(10, 2), Vector2(16, 12), Vector2(10, 18), Color(0.85, 0.7, 0.2))
			_tri(img, Vector2(10, 2), Vector2(10, 18), Vector2(4, 12), Color(0.85, 0.7, 0.2))
			_tri(img, Vector2(10, 2), Vector2(4, 12), Vector2(3, 5), Color(0.85, 0.7, 0.2))
			_r(img, 8, 7, 12, 9, Color(0.95, 0.9, 0.5))
			_r(img, 9, 5, 11, 12, Color(0.95, 0.9, 0.5))
