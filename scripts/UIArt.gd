class_name UIArt
extends RefCounted
# Procedural 2D art for menus/loading/HUD chrome — painted into Images at startup.
# Everything shares the wasteland palette below. Backdrops: dusk sky, skyline
# silhouette + lit windows, near-ground foreground. Chrome: riveted plates,
# beveled buttons, inset wells, hazard strip.

const PAL := {
	"ink": Color(0.04, 0.03, 0.028),
	"ink2": Color(0.051, 0.059, 0.05),
	"panel": Color(0.089, 0.103, 0.086),
	"panel_hi": Color(0.174, 0.2, 0.168),
	"panel_lo": Color(0.045, 0.037, 0.032),
	"steel": Color(0.304, 0.35, 0.294),
	"steel_hi": Color(0.53, 0.51, 0.47),
	"steel_lo": Color(0.17, 0.17, 0.18),
	"rust": Color(0.55, 0.27, 0.11),
	"rust_hi": Color(0.76, 0.42, 0.17),
	"amber": Color(0.555, 0.951, 0.224),
	"gold": Color(0.636, 0.97, 0.35),
	"cream": Color(0.93, 0.88, 0.77),
	"text": Color(0.88, 0.85, 0.78),
	"danger": Color(0.92, 0.26, 0.14),
	"toxic": Color(0.65, 0.95, 0.3),
	"rad": Color(0.45, 1.0, 0.55),
	"water": Color(0.4, 0.68, 0.9),
	"blood": Color(0.66, 0.08, 0.1),
}

const BAYER := [0.0, 0.5, 0.125, 0.625, 0.75, 0.25, 0.875, 0.375, 0.1875, 0.6875, 0.0625, 0.5625, 0.9375, 0.4375, 0.8125, 0.3125]

static var _cache := {}

static func _cached(key: String, paint: Callable) -> Texture2D:
	if not _cache.has(key):
		_cache[key] = ImageTexture.create_from_image(paint.call())
	return _cache[key]

# ---------------- dusk sky ----------------
# Banded sunset with ordered-dither grain, sun with halo + retro slit lines,
# horizontal cloud banks lit from below, stars up top, dust haze at the bottom.
static func sky_texture(w := 960, h := 540) -> Texture2D:
	return _cached("sky%d,%d" % [w, h], func() -> Image: return _paint_sky(w, h))

static func _paint_sky(w: int, h: int) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var top := Color(0.025, 0.04, 0.03)
	var upper := Color(0.09, 0.15, 0.08)
	var mid := Color(0.34, 0.45, 0.15)
	var low := Color(0.7, 0.78, 0.28)
	var haze := Color(0.26, 0.32, 0.12)
	var sun := Vector2(w * 0.5, h * 0.66)
	var sun_r := h * 0.13
	# cloud banks: [y fraction, thickness px, x freq, phase, darkness, gate freq, gate phase]
	var banks := [
		[0.18, 14.0, 0.011, 1.7, 0.35, 0.004, 0.8], [0.27, 20.0, 0.007, 4.1, 0.45, 0.003, 3.1],
		[0.36, 12.0, 0.016, 0.4, 0.3, 0.005, 5.0], [0.47, 26.0, 0.006, 2.6, 0.5, 0.0025, 1.4], [0.57, 10.0, 0.013, 5.2, 0.25, 0.006, 2.2],
	]
	for y in h:
		var t := float(y) / float(h)
		var c: Color
		if t < 0.34:
			c = top.lerp(upper, t / 0.34)
		elif t < 0.56:
			c = upper.lerp(mid, (t - 0.34) / 0.22)
		elif t < 0.70:
			c = mid.lerp(low, (t - 0.56) / 0.14)
		else:
			c = low.lerp(haze, clampf((t - 0.70) / 0.30, 0.0, 1.0))
		for x in w:
			var px := c
			# cloud banks: darker mauve cores with amber-lit lower edge,
			# broken into patches by a gate sine so they aren't endless ribbons
			for b0 in banks:
				var by_f: float = float(h) * float(b0[0]) + sin(x * float(b0[2]) + float(b0[3])) * 26.0 + sin(x * float(b0[2]) * 2.7) * 9.0
				var thick: float = float(b0[1])
				var dark: float = float(b0[4]) * pow(clampf(sin(x * float(b0[5]) + float(b0[6])), 0.0, 1.0), 1.5)
				var d := absf(float(y) - by_f)
				if d < thick and dark > 0.02:
					var k := 1.0 - d / thick
					var shade := Color(0.05, 0.08, 0.05).lerp(Color(0.75, 0.88, 0.32), clampf((float(y) - by_f) / thick + 0.55, 0.0, 1.0) * 0.6)
					px = px.lerp(shade, k * dark)
			# sun halo + disc
			var sd := Vector2(x - sun.x, (y - sun.y) * 1.15).length()
			if sd < sun_r:
				px = Color(0.93, 1.0, 0.72)
			elif sd < sun_r * 2.6:
				var f := pow(1.0 - (sd - sun_r) / (sun_r * 1.6), 2.4) * 0.55
				px = px.lerp(Color(0.78, 0.95, 0.38), f)
			# retro slit lines through the sun disc: gaps widen below center
			var rel_y := float(y) - sun.y
			var slit_space := 9.0 + maxf(0.0, rel_y) * 0.4
			if sd < sun_r * 1.15 and rel_y > -sun_r and rel_y < sun_r and fmod(rel_y + 60.0, slit_space) < 3.5 and sd < sun_r * 1.02:
				px *= Color(0.5, 0.6, 0.4)
			# ordered dither grain
			var dth: float = (float(BAYER[(y & 3) * 4 + (x & 3)]) - 0.47) * 0.028
			px = Color(clampf(px.r + dth, 0, 1), clampf(px.g + dth, 0, 1), clampf(px.b + dth, 0, 1))
			# horizon light pool under the sun
			var hd := Vector2((x - sun.x) * 1.6, y - h * 1.02).length() / (h * 0.62)
			if hd < 1.0:
				px = px.lerp(Color(0.75, 0.9, 0.3), pow(1.0 - hd, 2.0) * 0.22)
			img.set_pixel(x, y, px)
	# stars in the dark band
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 150:
		var sx := rng.randi_range(0, w - 1)
		var sy := rng.randi_range(0, int(h * 0.24))
		var b := rng.randf_range(0.25, 1.0)
		var c2 := Color(0.85 + b * 0.15, 0.83 + b * 0.13, 0.78 + b * 0.2)
		img.set_pixel(sx, sy, c2)
		if rng.randf() < 0.06: # sparkles
			img.set_pixel(sx - 1, sy, Color(0.7, 0.66, 0.62))
			img.set_pixel(sx + 1, sy, Color(0.7, 0.66, 0.62))
			img.set_pixel(sx, sy - 1, Color(0.7, 0.66, 0.62))
			img.set_pixel(sx, sy + 1, Color(0.7, 0.66, 0.62))
	return img

# ---------------- skyline ----------------
# Deterministic building layout shared by the silhouette and its lit windows.
static func _skyline_rects(w: int, h: int, variant: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4211 + variant * 97
	var out := []
	var x := 0
	var base := h - 4
	while x < w:
		var bw := rng.randi_range(int(w * 0.025), int(w * 0.065))
		var bh := rng.randi_range(int(h * 0.22), int(h * 0.85))
		out.append({"x": x, "w": bw, "top": base - bh, "base": base,
			"style": rng.randi_range(0, 4), "antenna": rng.randf() < 0.22,
			"beacon": rng.randf() < 0.5})
		x += bw + rng.randi_range(2, int(w * 0.018))
	return out

# Black silhouette skyline with broken tops, antennas, bridge, dead trees.
static func skyline_texture(w := 960, h := 240, variant := 0) -> Texture2D:
	return _cached("sky%d,%d,%d" % [w, h, variant], func() -> Image: return _paint_skyline(w, h, variant))

static func _paint_skyline(w: int, h: int, variant: int) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var ink := Color(0.065, 0.048, 0.04, 1.0)
	var roof := Color(0.105, 0.121, 0.102, 1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42 + variant
	var rects := _skyline_rects(w, h, variant)
	for r0 in rects:
		var rx: int = int(r0.x)
		var rw: int = int(r0.w)
		var rtop: int = int(r0.top)
		var rbase: int = int(r0.base)
		for bx in range(rx, mini(w, rx + rw)):
			var top: int = rtop
			match int(r0.style):
				1: top = rtop + (0 if (bx % 8) < 4 else 13)
				2: top = rtop + abs((bx - rx) % 18 - 9)
				3: top = rtop if (bx % 13) > 2 else rtop + 24
				4: top = rtop if (bx % 29) < 3 else rtop + 6
			for y in range(clampi(top, 0, h), rbase):
				if rng.randf() < 0.985:
					img.set_pixel(bx, y, ink)
			img.set_pixel(bx, clampi(top, 0, h - 1), roof) # roofline catch-light
		if r0.antenna:
			var ax: int = clampi(rx + rw / 2, 0, w - 1)
			for y in range(maxi(0, rtop - 16), rtop):
				img.set_pixel(ax, y, ink)
	# bridge spanning center-right
	var deck := h - 4 - int(h * 0.26)
	for bx in range(int(w * 0.40), int(w * 0.80)):
		for y in range(deck, deck + 9):
			img.set_pixel(bx, y, ink)
		if bx % 90 < 16:
			for y in range(deck, h - 4):
				img.set_pixel(bx, y, ink)
	for bx in range(int(w * 0.44), int(w * 0.76)):
		var t := float(bx - int(w * 0.44)) / float(int(w * 0.76) - int(w * 0.44))
		var ay := deck + int(sin(t * PI) * h * 0.17)
		img.set_pixel(bx, ay, ink)
		img.set_pixel(bx, ay + 1, ink)
	# dead trees
	for i in 4:
		var tx := rng.randi_range(20, w - 20)
		var th := rng.randi_range(int(h * 0.2), int(h * 0.4))
		for y in range(h - 4 - th, h - 4):
			img.set_pixel(tx, y, ink)
			if rng.randf() < 0.3:
				img.set_pixel(tx + 1, y, ink)
		for b in 5:
			var by := h - 4 - th + rng.randi_range(0, int(th * 0.5))
			var bl := rng.randi_range(8, 34)
			var dir := 1 if b % 2 == 0 else -1
			for s in bl:
				img.set_pixel(clampi(tx + dir * s, 0, w - 1), clampi(by - s / 3 + rng.randi_range(-2, 2), 0, h - 1), ink)
	# water tower on left
	var wx := int(w * 0.12)
	for y in range(h - 4 - int(h * 0.5), h - 4):
		img.set_pixel(wx, y, ink); img.set_pixel(wx + 2, y, ink)
		img.set_pixel(wx + 26, y, ink); img.set_pixel(wx + 28, y, ink)
	for yy in range(h - 4 - int(h * 0.66), h - 4 - int(h * 0.5)):
		for xx in range(wx - 6, wx + 34):
			img.set_pixel(xx, yy, ink)
	return img

# Sparse lit windows matching the skyline layout (same seed) — overlay layer
# whose alpha/energy can be animated at runtime for flicker.
static func skyline_lights_texture(w := 960, h := 240, variant := 0) -> Texture2D:
	return _cached("skyli%d,%d,%d" % [w, h, variant], func() -> Image: return _paint_lights(w, h, variant))

static func _paint_lights(w: int, h: int, variant: int) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 991 + variant
	for r0 in _skyline_rects(w, h, variant):
		var cx: int = int(r0.x) + int(r0.w) / 2
		for wy in range(int(r0.top) + 5, int(r0.base) - 5, 9):
			for wx in range(int(r0.x) + 2, mini(w, int(r0.x) + int(r0.w) - 3), 7):
				if rng.randf() < 0.055:
					var warm := rng.randf()
					var col := Color(0.533, 0.97, 0.224) if warm < 0.75 else Color(0.75, 0.85, 1.0)
					var a := rng.randf_range(0.55, 0.95)
					col.a = a
					img.set_pixel(wx, wy, col)
					col.a = a * 0.5
					img.set_pixel(wx, wy + 1, col)
		if r0.antenna and r0.beacon:
			var col2 := Color(1.0, 0.22, 0.12, 0.95)
			img.set_pixel(cx, maxi(0, int(r0.top) - 16), col2)
			img.set_pixel(cx, maxi(0, int(r0.top) - 17), col2)
	return img

# Near-ground foreground: broken fence, dry grass, power pole, rubble.
static func foreground_texture(w := 960, h := 170) -> Texture2D:
	return _cached("fg%d,%d" % [w, h], func() -> Image: return _paint_foreground(w, h))

static func _paint_foreground(w: int, h: int) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var ink := Color(0.045, 0.04, 0.032, 1.0)
	var olive := Color(0.059, 0.068, 0.057, 1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	var ground := h - 10
	# uneven ground band
	for x in w:
		var gy := ground + int(sin(x * 0.05) * 3.0 + sin(x * 0.013) * 4.0)
		for y in range(gy, h):
			img.set_pixel(x, y, ink)
	# fence: posts + two sagging wires
	var px2 := 30
	while px2 < w:
		var ph := rng.randi_range(30, 52)
		for y in range(h - 14 - ph, h - 14):
			img.set_pixel(px2, y, ink)
			img.set_pixel(px2 + 1, y, ink)
		if rng.randf() < 0.35: # broken post
			for y in range(h - 14 - ph / 2, h - 14):
				img.set_pixel(px2, y, Color(0, 0, 0, 0))
		px2 += rng.randi_range(90, 150)
	for wire in 2:
		var wy0 := h - 14 - 44 + wire * 12
		for x in w:
			var sag := sin(float(x) / float(w) * PI) * 9.0
			var y := int(wy0 + sag)
			img.set_pixel(x, clampi(y, 0, h - 1), ink)
	# power pole right-of-center with sagging lines
	var pole := int(w * 0.74)
	for y in range(20, h):
		img.set_pixel(pole, y, ink); img.set_pixel(pole + 1, y, ink); img.set_pixel(pole + 2, y, ink)
	for xx in range(pole - 26, pole + 30):
		img.set_pixel(xx, 24, ink); img.set_pixel(xx, 25, ink)
		img.set_pixel(xx, 32, ink); img.set_pixel(xx, 33, ink)
	for anchor in [[pole - 24, 25], [pole + 28, 25], [pole - 24, 33], [pole + 28, 33]]:
		var ax: int = anchor[0]
		var ay: int = anchor[1]
		var dir := -1 if ax < pole else 1
		var x0 := ax
		while x0 > 0 and x0 < w:
			var span := absf(x0 - ax)
			var y := int(ay + span * span * 0.00016)
			if y > h - 12:
				break
			img.set_pixel(x0, y, ink)
			x0 += dir
	# dry grass tufts
	for i in 46:
		var gx := rng.randi_range(4, w - 4)
		var gh := rng.randi_range(7, 17)
		var n := rng.randi_range(3, 6)
		for b in n:
			var dx := rng.randi_range(-4, 4)
			var lean := dx * gh / 6
			for s in gh:
				var yy := h - 12 - s
				var xx := clampi(gx + dx + int(lean * s / gh), 0, w - 1)
				if yy >= 0:
					img.set_pixel(xx, yy, olive)
	# rubble mounds with rebar
	for i in 7:
		var mx := rng.randi_range(10, w - 10)
		var mw := rng.randi_range(16, 40)
		var mh := rng.randi_range(6, 12)
		for x in range(mx - mw / 2, mx + mw / 2):
			var k := 1.0 - absf(float(x - mx)) / (mw / 2.0)
			for y in range(h - 12 - int(mh * k), h - 12):
				img.set_pixel(clampi(x, 0, w - 1), y, ink)
		for r2 in rng.randi_range(1, 3): # rebar sticks
			var rx := mx + rng.randi_range(-6, 6)
			for y in range(h - 12 - mh - rng.randi_range(4, 9), h - 12 - mh):
				img.set_pixel(clampi(rx, 0, w - 1), y, olive)
	return img

# ---------------- overlays ----------------
# Grain / dust overlay with alpha.
static func grain_texture(alpha := 0.09) -> Texture2D:
	var key := "grain%0.2f" % alpha
	return _cached(key, func() -> Image:
		var s := 256
		var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
		for y in s:
			for x in s:
				var v := randf()
				var a := alpha if v < 0.5 else alpha * v * 0.4
				img.set_pixel(x, y, Color(1, 1, 1, a))
		return img)

# Subtle CRT scanlines tile.
static func scanline_texture(alpha := 0.05) -> Texture2D:
	var key := "scan%0.2f" % alpha
	return _cached(key, func() -> Image:
		var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		for y in 4:
			for x in 4:
				var a := alpha if y % 2 == 0 else 0.0
				img.set_pixel(x, y, Color(0, 0, 0, a))
		return img)

# Vignette (dark edges), transparent center.
static func vignette_texture(w := 960, h := 540) -> Texture2D:
	return _cached("vig%d,%d" % [w, h], func() -> Image:
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var center := Vector2(w * 0.5, h * 0.5)
		var maxd := center.length()
		for y in h:
			for x in w:
				var d := Vector2(x, y).distance_to(center) / maxd
				var a := pow(clampf(d, 0.0, 1.0), 2.3) * 0.74
				img.set_pixel(x, y, Color(0.02, 0.01, 0.01, a))
		return img)

# ---------------- emblem ----------------
# Rad-emblem drawn into a texture (circle + trefoil).
static func emblem_texture(size := 256, col := Color(0.555, 0.921, 0.175)) -> Texture2D:
	var key := "emb%d,%0.2f,%0.2f,%0.2f" % [size, col.r8, col.g8, col.b8]
	return _cached(key, func() -> Image: return _paint_emblem(size, col))

static func _paint_emblem(size: int, col: Color) -> Image:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := Vector2(size, size) * 0.5
	var R := size * 0.46
	for y in size:
		for x in size:
			var p := Vector2(x, y) - c
			var d := p.length() / R
			var ang := wrapf(p.angle(), 0, TAU)
			var px := Color(0, 0, 0, 0)
			if absf(d - 0.92) < 0.05:
				px = Color(col.r, col.g, col.b, 0.95)
			elif d < 0.42:
				if d > 0.3:
					px = Color(col.r, col.g, col.b, 0.95)
			elif d < 0.8:
				var rel := fposmod(ang - PI / 6.0, TAU * 2.0 / 3.0)
				if rel < PI * 2.0 / 3.0 * 0.58:
					px = Color(col.r, col.g, col.b, 0.9)
			img.set_pixel(x, y, px)
	return img

# Soft white radial glow — tint via modulate (item rarity glows, auras).
static func glow_texture(size := 128) -> Texture2D:
	return _cached("glow%d" % size, func() -> Image:
		var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		var c := Vector2(size, size) * 0.5
		for y in size:
			for x in size:
				var d := Vector2(x - c.x, y - c.y).length() / (size * 0.5)
				if d < 1.0:
					img.set_pixel(x, y, Color(1, 1, 1, pow(1.0 - d, 2.2) * 0.85))
		return img)

# Toothed gear ring around the emblem (loading spinner).
static func emblem_ring_texture(size := 256, col := Color(0.8, 0.6, 0.22)) -> Texture2D:
	var key := "embr%d,%0.2f,%0.2f,%0.2f" % [size, col.r8, col.g8, col.b8]
	return _cached(key, func() -> Image:
		var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		var c := Vector2(size, size) * 0.5
		var R := size * 0.5 - 2.0
		for y in size:
			for x in size:
				var p := Vector2(x + 0.5, y + 0.5) - c
				var d := p.length()
				var ang := p.angle()
				if d > R - 3.5 and d < R:
					var tooth := fposmod(ang, TAU / 14.0) / (TAU / 14.0)
					if tooth < 0.55 or d < R - 2.0:
						img.set_pixel(x, y, Color(col.r, col.g, col.b, 0.85))
		return img)

# ---------------- chrome (theme textures) ----------------
# Everything below is the scrapyard-steel kit the Theme is built from: brushed
# dark steel with a hard bevel, rust chewing the corners, slotted rivets, two
# clipped corners (the same cut the slab buttons have) and a toxic-green
# indicator line that lights up when a control is hot. All 9-slice safe: the
# brushed grain only varies down the plate, rust and rivets live in the corners.

const STEEL := Color(0.125, 0.128, 0.118)
const STEEL_HI := Color(0.4, 0.4, 0.36)
const STEEL_LO := Color(0.028, 0.026, 0.024)
const RUST_A := Color(0.25, 0.09, 0.035)
const RUST_B := Color(0.55, 0.25, 0.08)
const TOXIC := Color(0.6, 0.98, 0.26)
const HAZ := Color(0.88, 0.64, 0.14)

static func _h2(x: int, y: int, s: int) -> float:
	var n := (x * 374761393 + y * 668265263 + s * 1274126177) & 0x7fffffff
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7fffffff
	return float(n ^ (n >> 16) & 0xffff) / float(0x7fffffff)

static func _vn(x: float, y: float, s: int) -> float:
	var xi := int(floor(x))
	var yi := int(floor(y))
	var fx := x - xi
	var fy := y - yi
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	return lerpf(lerpf(_h2(xi, yi, s), _h2(xi + 1, yi, s), fx), lerpf(_h2(xi, yi + 1, s), _h2(xi + 1, yi + 1, s), fx), fy)

static func _fb(x: float, y: float, s: int) -> float:
	return _vn(x, y, s) * 0.55 + _vn(x * 2.1, y * 2.1, s + 7) * 0.3 + _vn(x * 4.3, y * 4.3, s + 13) * 0.15

static func _mul(c: Color, k: float) -> Color:
	return Color(clampf(c.r * k, 0, 1), clampf(c.g * k, 0, 1), clampf(c.b * k, 0, 1), c.a)

# Signed distance (negative inside) to a w×h plate whose top-right and
# bottom-left corners are clipped by `cut` px.
static func _plate_d(x: float, y: float, w: float, h: float, cut: float) -> float:
	var d := maxf(maxf(-x, x - (w - 1.0)), maxf(-y, y - (h - 1.0)))
	if cut > 0.0:
		d = maxf(d, (cut - ((w - 1.0 - x) + y)) * 0.7071)
		d = maxf(d, (cut - (x + (h - 1.0 - y))) * 0.7071)
	return d

# The shared steel painter. opts:
#   base Color, cut px, rust 0..1, rivets bool, glow Color (indicator line, alpha = strength),
#   pressed bool, flat bool (no bevel/grain: disabled), alpha, hi/lo bevel colours
static func _paint_steel(w: int, h: int, opts: Dictionary) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var base: Color = opts.get("base", STEEL)
	var cut := float(opts.get("cut", 0.0))
	var rust_amt := float(opts.get("rust", 0.6))
	var pressed := bool(opts.get("pressed", false))
	var flat := bool(opts.get("flat", false))
	var alpha := float(opts.get("alpha", 1.0))
	var glow: Color = opts.get("glow", Color(0, 0, 0, 0))
	var seed := int(opts.get("seed", 11))
	var hi: Color = opts.get("hi", STEEL_HI)
	var lo: Color = opts.get("lo", STEEL_LO)
	var line_y := h - 6
	for y in h:
		# brushed grain: one value per row, so stretching sideways never smears
		var streak := 0.86 + 0.26 * _vn(3.0, y * 0.55, seed) + 0.1 * (_h2(1, y, seed) - 0.5)
		var grad := 1.08 - 0.2 * float(y) / float(h - 1)
		for x in w:
			var d := _plate_d(x, y, w, h, cut)
			if d > 0.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var e := -d
			var c := base
			if not flat:
				c = _mul(c, streak * grad)
				var g := (_h2(x, y, seed + 3) - 0.5) * 0.035
				c = Color(clampf(c.r + g, 0, 1), clampf(c.g + g, 0, 1), clampf(c.b + g, 0, 1))
				# rust: only in the corner squares (9-slice keeps those unstretched)
				if rust_amt > 0.0:
					var cx: float = minf(x, w - 1 - x)
					var cy: float = minf(y, h - 1 - y)
					var corner := clampf(1.0 - (cx + cy) / 30.0, 0.0, 1.0)
					var rn := _fb(x * 0.16, y * 0.16, seed + 5) + corner * 0.42 * rust_amt
					if rn > 0.66:
						var k := clampf((rn - 0.66) / 0.14, 0.0, 1.0) * rust_amt
						c = c.lerp(RUST_A.lerp(RUST_B, _vn(x * 0.5, y * 0.5, seed + 9)), k)
			# pressed: shaded from the top, like something pushed in
			if pressed:
				c = _mul(c, 0.72 + 0.28 * clampf(float(y) / 9.0, 0.0, 1.0))
			# indicator line along the bottom
			if glow.a > 0.0 and x >= 14 and x < w - 14:
				if y == line_y or y == line_y + 1:
					c = c.lerp(Color(glow.r, glow.g, glow.b), glow.a)
				elif y == line_y - 1 or y == line_y + 2:
					c = c.lerp(Color(glow.r, glow.g, glow.b), glow.a * 0.25)
			elif x >= 14 and x < w - 14 and (y == line_y or y == line_y + 1) and not flat and opts.get("groove", false):
				c = _mul(c, 0.45)
			# bevel + outline
			if e < 1.0:
				c = Color(0.022, 0.02, 0.018)
			elif e < 2.2 and not flat:
				var top_left := (y <= 2 or x <= 2) or (cut > 0.0 and (w - 1 - x) + y < cut + 3.5)
				if pressed:
					c = lo if top_left else _mul(hi, 0.7)
				else:
					c = hi if top_left else lo
			elif e < 3.2 and not flat and not pressed and y <= 3:
				c = c.lerp(hi, 0.25)
			c.a = alpha
			img.set_pixel(x, y, c)
	if bool(opts.get("rivets", false)):
		var inset := int(opts.get("rivet_inset", 8))
		_rivet(img, inset, inset, flat)
		_rivet(img, w - 1 - inset, h - 1 - inset, flat)
		if cut <= 0.0 or bool(opts.get("four_rivets", false)):
			var ex := inset + (int(cut) / 2 if cut > 0.0 else 0)
			_rivet(img, w - 1 - ex, ex, flat)
			_rivet(img, ex, h - 1 - ex, flat)
	return img

# Slotted rivet head, lit from the upper left, with a rust stain bleeding down.
static func _rivet(img: Image, cx: int, cy: int, flat := false) -> void:
	for dy in range(-4, 5):
		for dx in range(-4, 5):
			var x := cx + dx
			var y := cy + dy
			if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
				continue
			var r := sqrt(float(dx * dx + dy * dy))
			var px := img.get_pixel(x, y)
			if px.a <= 0.0:
				continue
			if r <= 2.6:
				var lit := clampf(0.55 - (dx + dy) * 0.14, 0.0, 1.0)
				var c := Color(0.16, 0.15, 0.13).lerp(Color(0.66, 0.63, 0.55), lit)
				if absi(dx + dy) <= 0 and r < 2.4:
					c = Color(0.06, 0.055, 0.05)
				if flat:
					c = c.lerp(px, 0.6)
				c.a = px.a
				img.set_pixel(x, y, c)
			elif r <= 3.8:
				img.set_pixel(x, y, Color(px.r * 0.55, px.g * 0.55, px.b * 0.55, px.a))
	if not flat:
		for dy in range(4, 10):
			var y2 := cy + dy
			if y2 >= img.get_height() - 2:
				break
			var px2 := img.get_pixel(cx, y2)
			if px2.a > 0.0:
				img.set_pixel(cx, y2, px2.lerp(Color(RUST_B.r, RUST_B.g, RUST_B.b, px2.a), 0.5 * (1.0 - (dy - 4) / 6.0)))

# Riveted steel plate for generic panels. 9-slice margin 40.
static func plate_texture() -> Texture2D:
	return _cached("plate2", func() -> Image:
		return _paint_steel(128, 128, {"base": Color(0.105, 0.108, 0.1), "cut": 14.0, "rust": 0.9,
			"rivets": true, "rivet_inset": 12, "four_rivets": true, "alpha": 0.985, "seed": 21}))

# Button plates. state: 0 normal, 1 hover, 2 pressed, 3 disabled, 4 focus ring.
static func button_texture(state: int) -> Texture2D:
	return _cached("btn2_%d" % state, func() -> Image:
		match state:
			1:
				return _paint_steel(96, 64, {"base": Color(0.19, 0.195, 0.172), "cut": 9.0, "rust": 0.55, "rivets": true,
					"glow": Color(TOXIC.r, TOXIC.g, TOXIC.b, 0.85), "hi": Color(0.56, 0.58, 0.48), "seed": 31})
			2:
				return _paint_steel(96, 64, {"base": Color(0.085, 0.092, 0.078), "cut": 9.0, "rust": 0.4, "rivets": true,
					"glow": Color(TOXIC.r, TOXIC.g, TOXIC.b, 1.0), "pressed": true, "seed": 31})
			3:
				return _paint_steel(96, 64, {"base": Color(0.082, 0.082, 0.078), "cut": 9.0, "rust": 0.0, "rivets": true,
					"flat": true, "alpha": 0.8, "seed": 31})
			4:
				return _paint_ring(96, 64, 9.0, TOXIC, 4)
		return _paint_steel(96, 64, {"base": STEEL, "cut": 9.0, "rust": 0.6, "rivets": true, "groove": true, "seed": 31}))

# Focus ring: transparent plate with a bright 2px outline that follows the clipped
# shape plus a soft outer glow drawn `pad` px outside the control.
static func _paint_ring(w: int, h: int, cut: float, col: Color, pad: int) -> Image:
	var W := w + pad * 2
	var H := h + pad * 2
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	for y in H:
		for x in W:
			var d := _plate_d(x - pad, y - pad, w, h, cut)
			var a := 0.0
			if d <= 0.0 and d > -2.2:
				a = 1.0
			elif d > 0.0:
				a = clampf(1.0 - d / float(pad), 0.0, 1.0)
				a = a * a * 0.55
			elif d > -7.0:
				a = (1.0 - (-d - 2.2) / 4.8) * 0.16
			img.set_pixel(x, y, Color(col.r, col.g, col.b, clampf(a, 0.0, 1.0)))
	return img

static func ring_texture(w: int, h: int, cut: float, pad := 4) -> Texture2D:
	return _cached("ring%d,%d,%.0f,%d" % [w, h, cut, pad], func() -> Image: return _paint_ring(w, h, cut, TOXIC, pad))

# Dark recessed well (lists, text fields, readouts): hard shadow under the top
# and left lips, a thin catch-light on the bottom and right.
static func inset_texture() -> Texture2D:
	return _cached("inset2", func() -> Image:
		var s := 48
		var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
		for y in s:
			for x in s:
				var c := Color(0.036, 0.037, 0.033)
				var g := (_h2(x, y, 3) - 0.5) * 0.014
				c = Color(c.r + g, c.g + g, c.b + g)
				var sh := maxf(clampf(1.0 - y / 6.0, 0.0, 1.0), clampf(1.0 - x / 5.0, 0.0, 1.0) * 0.7)
				c = _mul(c, 1.0 - sh * 0.6)
				if y == 0 or x == 0:
					c = Color(0.008, 0.008, 0.007)
				elif y == s - 1 or x == s - 1:
					c = Color(0.21, 0.21, 0.185)
				elif y == s - 2 or x == s - 2:
					c = Color(0.06, 0.06, 0.054)
				c.a = 0.94
				img.set_pixel(x, y, c)
		return img)

# Manifest rows. state: 0 normal, 1 hover, 2 pressed, 3 focus ring.
static func row_texture(state: int) -> Texture2D:
	# Rusted steel strip (the title / pause slab's metal, toned down so text stays the
	# loudest thing): brushed grain, rust creeping in from the ends and the bottom lip,
	# scratches, a hard top bevel. The middle is periodic, so menus can tile it
	# (StyleBoxTexture TILE_FIT) instead of stretching the rust into smears.
	return _cached("row3_%d" % state, func() -> Image:
		var w := 268
		var h := 40
		if state == 3:
			return _paint_ring(64, 32, 0.0, TOXIC, 3)
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var base: Color = [Color(0.1, 0.098, 0.088), Color(0.17, 0.155, 0.128), Color(0.066, 0.064, 0.056)][state]
		var period := float(w - 12)
		for y in h:
			var streak := 0.9 + 0.2 * _vn(5.0, y * 0.7, 51)
			var ty := float(y) / float(h - 1)
			for x in w:
				var u := clampf(float(x - 6), 0.0, period - 1.0)
				var c: Color = _mul(base, streak * (1.07 - 0.16 * ty))
				var gr := (_h2(int(u), y, 52) - 0.5) * 0.02
				c = Color(c.r + gr, c.g + gr, c.b + gr)
				# rust: patchy everywhere a little, heavier along the bottom lip and the ends
				var endk := clampf(1.0 - minf(x, w - 1 - x) / 22.0, 0.0, 1.0)
				var rn := _fbp(u * 0.09, y * 0.16, 57, period * 0.09) + ty * ty * 0.22 + endk * 0.3
				if rn > 0.6:
					var k := clampf((rn - 0.6) / 0.22, 0.0, 1.0) * (0.75 if state != 1 else 0.85)
					var rc := RUST_A.lerp(RUST_B, _vnp(u * 0.3, y * 0.3, 59, period * 0.3) * 0.7)
					c = c.lerp(_mul(rc, 0.62 if state != 1 else 0.85), k)
				# fine scratches running along the strip
				if _h2(int(u / 3.0), y, 61) > 0.985:
					c = _mul(c, 1.45)
				if y == 0:
					c = _mul(c, 2.1) if state != 2 else _mul(c, 0.4)
				elif y == 1:
					c = _mul(c, 1.35) if state != 2 else _mul(c, 0.6)
				elif y >= h - 2:
					c = Color(0.018, 0.016, 0.014)
				if x == 0 or x == w - 1:
					c = _mul(c, 0.5)
				if state == 1 and x < 3:
					c = TOXIC
				c.a = 0.97 if state != 0 else 0.93
				img.set_pixel(x, y, c)
		return img)

# Periodic value noise / fbm (wraps every `p` units in x) for tileable strips.
static func _vnp(x: float, y: float, s: int, p: float) -> float:
	var pi := maxi(1, int(round(p)))
	var xi := int(floor(x))
	var yi := int(floor(y))
	var fx := x - xi
	var fy := y - yi
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	var x0 := posmod(xi, pi)
	var x1 := posmod(xi + 1, pi)
	return lerpf(lerpf(_h2(x0, yi, s), _h2(x1, yi, s), fx), lerpf(_h2(x0, yi + 1, s), _h2(x1, yi + 1, s), fx), fy)

static func _fbp(x: float, y: float, s: int, p: float) -> float:
	return _vnp(x, y, s, p) * 0.55 + _vnp(x * 2.0, y * 2.1, s + 7, p * 2.0) * 0.3 + _vnp(x * 4.0, y * 4.3, s + 13, p * 4.0) * 0.15

# Section header: a stencilled rust-steel tag with a worn hazard block on its left
# end and a clipped corner (the slab buttons' hardware, small). 9-slice: left 26,
# right 12, top/bottom 7.
static func section_texture() -> Texture2D:
	return _cached("section1", func() -> Image:
		var w := 128
		var h := 30
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		for y in h - 2:
			var streak := 0.88 + 0.24 * _vn(3.0, y * 0.6, 81)
			for x in w - 2:
				var d := _plate_d(x, y, w - 2, h - 2, 7.0)
				if d > 0.0:
					continue
				var e := -d
				var c := _mul(Color(0.16, 0.14, 0.115), streak * (1.12 - 0.25 * float(y) / float(h - 3)))
				var rn := _fb(x * 0.12, y * 0.2, 83) + clampf(1.0 - minf(x, w - 3 - x) / 18.0, 0.0, 1.0) * 0.3
				if rn > 0.56:
					c = c.lerp(RUST_A.lerp(RUST_B, _vn(x * 0.4, y * 0.4, 85)), clampf((rn - 0.56) / 0.2, 0.0, 1.0) * 0.85)
				# hazard block (x 3..20), paint chipped by the same rust
				if x >= 3 and x <= 20 and e >= 2.0:
					var stp := fposmod((x - y) / 7.0, 1.0) < 0.5
					var hz := HAZ if stp else Color(0.05, 0.04, 0.03)
					var chip := _fb(x * 0.3, y * 0.3, 87)
					if chip < 0.62:
						c = _mul(hz, 0.8 + 0.25 * streak)
				elif x == 21 or x == 22:
					c = _mul(c, 0.4)
				if e < 1.0:
					c = Color(0.02, 0.018, 0.015)
				elif e < 2.0:
					c = STEEL_HI if (y <= 2 or x <= 2) else STEEL_LO
				c.a = 1.0
				img.set_pixel(x, y, c)
		# drop shadow
		for y in range(2, h):
			for x in range(2, w):
				if img.get_pixel(x, y).a == 0.0 and img.get_pixel(x - 2, y - 2).a > 0.5:
					img.set_pixel(x, y, Color(0, 0, 0, 0.45))
		return img)

# Folder tabs with clipped top corners. active: lit steel with a toxic bar on top.
static func tab_texture(active: bool, hover := false) -> Texture2D:
	return _cached("tab%s%s" % [active, hover], func() -> Image:
		var w := 64
		var h := 48
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var base := Color(0.2, 0.205, 0.18) if active else (Color(0.13, 0.134, 0.12) if hover else Color(0.082, 0.084, 0.078))
		for y in h:
			var streak := 0.9 + 0.2 * _vn(2.0, y * 0.6, 71)
			for x in w:
				var cutd: float = minf(x + y, (w - 1 - x) + y) - 8.0
				if cutd < 0.0:
					img.set_pixel(x, y, Color(0, 0, 0, 0))
					continue
				var c := _mul(base, streak * (1.1 - 0.25 * float(y) / float(h - 1)))
				var e: float = minf(minf(x, w - 1 - x), minf(y, cutd * 0.7071))
				if e < 1.0:
					c = Color(0.022, 0.02, 0.018)
				elif e < 2.0:
					c = (STEEL_HI if active else _mul(STEEL_HI, 0.55)) if (y < 3 or cutd < 3.0 or x < 3) else STEEL_LO
				if active and y >= 2 and y <= 4 and x >= 9 and x < w - 9:
					c = TOXIC
				elif active and y == 5 and x >= 9 and x < w - 9:
					c = c.lerp(TOXIC, 0.3)
				if not active and y >= h - 3:
					c = _mul(c, 0.5)
				c.a = 1.0 if active else 0.92
				img.set_pixel(x, y, c)
		return img)

# Strip of masking tape with torn ends and a marker-ready face, for section labels.
static func tape_texture() -> Texture2D:
	return _cached("tape", func() -> Image:
		var w := 96
		var h := 28
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		for y in h:
			for x in w:
				# torn ends: jagged, different on each side
				var lx := 3.0 + _vn(1.0, y * 0.9, 91) * 5.0 + (_h2(0, y, 92) - 0.5) * 2.0
				var rx := w - 4.0 - _vn(9.0, y * 0.8, 93) * 5.0 - (_h2(1, y, 94) - 0.5) * 2.0
				var top := 2
				var bot := h - 5
				if x < lx or x > rx or y < top or y > bot:
					# soft drop shadow under the strip
					if y > bot and y <= bot + 3 and x > lx + 2.0 and x < rx + 1.0:
						img.set_pixel(x, y, Color(0, 0, 0, 0.32 * (1.0 - (y - bot - 1) / 3.0)))
					continue
				var c := Color(0.74, 0.67, 0.5)
				# paper fibres run along the strip; a pale worn band down the middle
				c = _mul(c, 0.9 + 0.14 * _vn(x * 0.07, y * 1.4, 95) + 0.05 * (_h2(x, y, 96) - 0.5))
				c = _mul(c, 1.0 - 0.1 * absf((y - top) / float(bot - top) - 0.45))
				# grime at the torn ends and edges
				var edge: float = minf(minf(x - lx, rx - x) / 9.0, 1.0)
				c = c.lerp(Color(0.36, 0.3, 0.2), (1.0 - edge) * 0.55)
				if y == top:
					c = _mul(c, 1.14)
				elif y == bot:
					c = _mul(c, 0.72)
				c.a = 0.97
				img.set_pixel(x, y, c)
		return img)

# Embossed label-maker strip (dark glossy tape) for small tags.
static func label_texture() -> Texture2D:
	return _cached("dymo", func() -> Image:
		var w := 32
		var h := 20
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		for y in h:
			for x in w:
				var c := Color(0.07, 0.07, 0.065)
				c = _mul(c, 1.25 - 0.45 * float(y) / float(h - 1))
				if y == 0:
					c = Color(0.3, 0.3, 0.27)
				elif y == 1:
					c = Color(0.15, 0.15, 0.135)
				elif y == h - 1:
					c = Color(0.01, 0.01, 0.01)
				if x == 0 or x == w - 1:
					c = _mul(c, 0.5)
				c.a = 0.96
				img.set_pixel(x, y, c)
		return img)

# Keycap for input hints.
static func keycap_texture() -> Texture2D:
	return _cached("keycap", func() -> Image:
		var s := 32
		var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		for y in s:
			for x in s:
				var cx: float = minf(x, s - 1 - x)
				var cy: float = minf(y, s - 1 - y)
				if cx + cy < 3:
					continue
				var c := Color(0.62, 0.6, 0.53)
				if y >= s - 6:
					c = Color(0.3, 0.29, 0.25)        # the skirt
				elif y <= 1 or x <= 1:
					c = Color(0.84, 0.82, 0.74)
				elif x >= s - 2:
					c = Color(0.42, 0.4, 0.35)
				c = _mul(c, 0.94 + 0.1 * _h2(x, y, 17))
				if cx == 0 or cy == 0 or cx + cy == 3:
					c = Color(0.05, 0.045, 0.04)
				c.a = 1.0
				img.set_pixel(x, y, c)
		return img)

# Checkbox: a recessed socket; on = a lit toxic lamp in it.
static func check_texture(on: bool) -> Texture2D:
	return _cached("chk%s" % on, func() -> Image:
		var s := 24
		var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		for y in s:
			for x in s:
				if x < 1 or y < 1 or x > s - 2 or y > s - 2:
					continue
				var c := Color(0.2, 0.2, 0.18)
				var e: float = minf(minf(x - 1, s - 2 - x), minf(y - 1, s - 2 - y))
				if e < 1.0:
					c = Color(0.02, 0.02, 0.018)
				elif e < 2.0:
					c = STEEL_HI if (x < 4 or y < 4) else STEEL_LO
				elif e < 4.0:
					c = Color(0.16, 0.16, 0.145)
				else:
					c = Color(0.03, 0.035, 0.03)
					if e < 5.0:
						c = Color(0.012, 0.012, 0.01)
					if on:
						var d := Vector2(x - (s - 1) * 0.5, y - (s - 1) * 0.5).length()
						c = TOXIC.lerp(Color(0.92, 1.0, 0.75), clampf(1.0 - Vector2(x - 9.0, y - 8.0).length() / 4.0, 0.0, 1.0))
						c = _mul(c, clampf(1.25 - d / 9.0, 0.55, 1.1))
				c.a = 1.0
				img.set_pixel(x, y, c)
		return img)

# Slider knob: a steel block with a toxic sight line.
static func grabber_texture(hot: bool) -> Texture2D:
	return _cached("grab%s" % hot, func() -> Image:
		var w := 18
		var h := 28
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		for y in h:
			for x in w:
				var cx: float = minf(x, w - 1 - x)
				var cy: float = minf(y, h - 1 - y)
				if cx + cy < 3:
					continue
				var c := _mul(Color(0.36, 0.36, 0.32) if not hot else Color(0.5, 0.52, 0.44), 1.15 - 0.4 * float(y) / float(h - 1))
				if cx == 0 or cy == 0 or cx + cy == 3:
					c = Color(0.03, 0.028, 0.025)
				elif cx == 1 or cy == 1:
					c = Color(0.72, 0.7, 0.62) if (x == 1 or y == 1) else Color(0.14, 0.14, 0.125)
				if (x == w / 2 or x == w / 2 - 1) and y >= 6 and y < h - 6:
					c = TOXIC if hot else _mul(TOXIC, 0.6)
				c.a = 1.0
				img.set_pixel(x, y, c)
		return img)

# Amber/black diagonal hazard strip, scuffed.
static func hazard_texture() -> Texture2D:
	return _cached("hazard2", func() -> Image:
		var img := Image.create(64, 24, false, Image.FORMAT_RGBA8)
		for y in 24:
			for x in 64:
				var s := fposmod(float(x + y), 16.0)
				var c := HAZ if s < 8.0 else Color(0.05, 0.04, 0.03)
				c = _mul(c, 0.82 + 0.3 * _vn(x * 0.2, y * 0.5, 41))
				if _fb(x * 0.11, y * 0.2, 43) > 0.68:
					c = c.lerp(Color(0.16, 0.13, 0.1), 0.7)         # paint worn through
				if y == 0 or y == 23:
					c = _mul(c, 0.5)
				elif y == 1:
					c = _mul(c, 1.2)
				c.a = 1.0
				img.set_pixel(x, y, c)
		return img)

# Progress fill: toxic sludge in a tube, lit from above, with faint diagonal
# pour-lines (tiles horizontally) and a dark lip so it sits inside its gauge.
static func sludge_fill_texture() -> Texture2D:
	return _cached("sludge_fill", func() -> Image:
		var w := 24
		var h := 16
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var base := Color(0.46, 0.86, 0.17)
		for y in h:
			for x in w:
				var v := float(y) / float(h - 1)
				var c := _mul(base, 1.18 - v * 0.55)
				if fposmod(float(x - y), 12.0) < 2.0:
					c = _mul(c, 0.86)                     # pour-lines
				c = _mul(c, 0.94 + 0.12 * _vn(x * 0.4, y * 0.3, 57))
				if y == 1:
					c = c.lerp(Color(0.9, 1.0, 0.75), 0.45)   # meniscus glint
				if y == 0 or y == h - 1:
					c = _mul(c, 0.45)
				c.a = 1.0
				img.set_pixel(x, y, c)
		return img)

# Bounty notice paper: sun-yellowed and foxed with stains, the edges browned and a
# little torn. Used as a 9-slice with a tiled middle (UITheme-style StyleBoxTexture).
static func paper_texture() -> Texture2D:
	return _cached("paper", func() -> Image:
		var w := 128
		var h := 160
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		for y in h:
			for x in w:
				var e := minf(minf(float(x), float(w - 1 - x)), minf(float(y), float(h - 1 - y)))
				var n := _fb(x * 0.05, y * 0.05, 101)
				var n2 := _vn(x * 0.45, y * 0.45, 103)
				var c := Color(0.8, 0.75, 0.6).lerp(Color(0.64, 0.57, 0.41), n * 0.65)
				c = _mul(c, 0.93 + 0.09 * n2)
				var st := _fb(x * 0.11 + 3.0, y * 0.11, 107)
				if st > 0.66:
					c = c.lerp(Color(0.5, 0.39, 0.23), minf(0.55, (st - 0.66) * 2.0))
				var tear := (_vn(x * 0.32, y * 0.32, 109) - 0.5) * 3.2
				c = c.lerp(Color(0.42, 0.33, 0.2), clampf(1.0 - (e + tear) / 9.0, 0.0, 0.55))
				c.a = clampf(e + tear - 0.4, 0.0, 1.0)
				img.set_pixel(x, y, c)
		return img)

# Damage direction marker: a torn smear of dried blood bent along the HUD's indicator
# ring (radius ~360 px, out toward the screen edge), a slim sliver thick in the middle with a blunt spike pointing out at the
# attacker, a ragged crusted outer edge with spatter past it, and an inner edge that
# feathers away so it never sits hard on the reticle. Painted in colour; the HUD only
# brightens it while fresh and fades it.
static func blood_wedge_texture() -> Texture2D:
	return _cached("blood_wedge", func() -> Image:
		var w := 216
		var h := 80
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		var r0 := 360.0                  # ring radius the arc is bent to
		var cy := r0 + 46.0              # virtual ring centre, below the image
		var span := 0.26                 # half the arc's angle (radians)
		var dried := Color(0.26, 0.02, 0.01)
		var wet := Color(0.56, 0.05, 0.02)
		var rim := Color(0.82, 0.15, 0.06)
		for y in h:
			for x in w:
				var dx := x + 0.5 - w * 0.5
				var dy := cy - (y + 0.5)
				var r := sqrt(dx * dx + dy * dy)
				var u := atan2(dx, dy) / span             # -1..1 along the arc
				if absf(u) >= 1.0:
					continue
				var taper := pow(1.0 - u * u, 0.65)
				var n1 := _fb(x * 0.075, y * 0.075, 71)
				var n2 := _vn(x * 0.42, y * 0.42, 73)
				var half := 7.5 * taper + 1.2
				var spike := pow(maxf(0.0, 1.0 - absf(u) / 0.2), 1.4) * 13.0
				var outer := r0 + half + spike + (n1 - 0.5) * 7.0 * taper    # torn, crusted edge
				var inner := r0 - half * 0.9 - 4.0
				var a := 0.0
				var col := dried
				if r <= outer and r >= inner - 6.0:
					a = clampf((outer - r) / 1.6, 0.0, 1.0) * smoothstep(inner - 6.0, inner + 6.0, r)
					var k := clampf((r - inner) / maxf(1.0, outer - inner), 0.0, 1.0)
					col = dried.lerp(wet, smoothstep(0.25, 0.85, k) * (0.6 + 0.4 * n1))
					# crust: a fresh rim just inside the torn edge, darker clots in the body
					col = col.lerp(rim, smoothstep(5.0, 1.0, outer - r) * 0.6)
					col = _mul(col, 0.72 + 0.4 * n2)
					if n2 > 0.76:
						col = _mul(col, 0.55)
					# three claw rakes torn through the smear, slanting across it
					var along := u * span * r0
					for ck in 3:
						var cd := absf(along - (ck - 1) * 18.0 - (r - r0) * 0.55)
						if cd < 1.8 and r > inner + 3.0:
							a *= lerpf(0.18, 1.0, cd / 1.8)
							col = _mul(col, 0.7)
				else:
					# spatter beyond the edge: a few hard droplets, thinning with distance
					var past := r - outer
					if past > 0.0 and past < 16.0 * taper + 3.0:
						var dn := _vn(x * 0.22, y * 0.22, 79)
						if dn > 0.78 + past * 0.007:
							a = 0.92
							col = wet.lerp(dried, _vn(x * 0.5, y * 0.5, 83) * 0.6)
				if a > 0.0:
					# a thin dark edge keeps it readable over bright sand
					img.set_pixel(x, y, Color(col.r, col.g, col.b, clampf(a, 0.0, 1.0) * 0.95))
		# 1 px soot outline around the smear for contrast on daylight scenes
		var out := img.duplicate() as Image
		for y in range(1, h - 1):
			for x in range(1, w - 1):
				if img.get_pixel(x, y).a < 0.3:
					var m := maxf(maxf(img.get_pixel(x - 1, y).a, img.get_pixel(x + 1, y).a), maxf(img.get_pixel(x, y - 1).a, img.get_pixel(x, y + 1).a))
					if m > 0.6:
						out.set_pixel(x, y, Color(0.06, 0.0, 0.0, 0.55))
		out.generate_mipmaps()
		return out)
