class_name TexGen
extends RefCounted
# Material texture generator: albedo + height (-> normal map) + roughness for every
# surface, built from native FastNoiseLite layers (value, cellular, ridged) and
# combined per pixel over raw byte arrays so 256px sets build in a blink.
# Results are cached to user://texcache so later launches just load PNGs.

const VERSION := 11
# Surfaces generated at 512 px (hero materials you walk right up to); the rest stay 256.
const HIRES := ["concrete", "plaster", "brick", "asphalt", "wood", "rusty_metal", "corrugated"]
const KEYS := ["concrete", "plaster", "brick", "asphalt", "cobble", "tile", "wood", "rusty_metal",
	"corrugated", "dust", "grass", "leaves", "bark", "rock", "sandbag", "gunmetal", "polymer", "fabric", "walnut", "rotskin", "rags",
	"carpet", "linoleum", "parquet", "wallpaper", "terrazzo", "ceiling_tile", "grate"]

static var _noise_cache := {}

static func has_key(key: String) -> bool:
	return key in KEYS

# Returns {"albedo": Image RGB8, "height": Image L8, "rough": Image L8}
static func make(key: String, size: int) -> Dictionary:
	var dir := "user://texcache_v%d" % VERSION
	var base := "%s/%s_%d" % [dir, key, size]
	if FileAccess.file_exists(base + "_a.png") and FileAccess.file_exists(base + "_h.png") and FileAccess.file_exists(base + "_r.png"):
		var a := Image.load_from_file(base + "_a.png")
		var h := Image.load_from_file(base + "_h.png")
		var r := Image.load_from_file(base + "_r.png")
		if a != null and h != null and r != null:
			h.convert(Image.FORMAT_L8)
			r.convert(Image.FORMAT_L8)
			a.convert(Image.FORMAT_RGB8)
			return {"albedo": a, "height": h, "rough": r}
	var out := _build(key, size)
	DirAccess.make_dir_recursive_absolute(dir)
	(out.albedo as Image).save_png(base + "_a.png")
	(out.height as Image).save_png(base + "_h.png")
	(out.rough as Image).save_png(base + "_r.png")
	return out

# ---------- noise layers (seamless, 0..1 bytes) ----------
static func _layer(size: int, seed: int, freq: float, kind := "fbm", octaves := 5, stretch := Vector2.ONE) -> PackedByteArray:
	var k := "%d_%d_%.4f_%s_%d_%s" % [size, seed, freq, kind, octaves, str(stretch)]
	if _noise_cache.has(k):
		return _noise_cache[k]
	var n := FastNoiseLite.new()
	n.seed = seed
	n.frequency = freq
	n.fractal_octaves = octaves
	match kind:
		"fbm":
			n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
			n.fractal_type = FastNoiseLite.FRACTAL_FBM
		"ridged":
			n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
			n.fractal_type = FastNoiseLite.FRACTAL_RIDGED
		"cell":
			n.noise_type = FastNoiseLite.TYPE_CELLULAR
			n.fractal_type = FastNoiseLite.FRACTAL_NONE
			n.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
			n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
			n.cellular_jitter = 0.9
		"cellid":
			n.noise_type = FastNoiseLite.TYPE_CELLULAR
			n.fractal_type = FastNoiseLite.FRACTAL_NONE
			n.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
			n.cellular_jitter = 0.9
		"celld":
			# distance to the nearest feature point: 0 at the dots (pores, pebbles, knots)
			n.noise_type = FastNoiseLite.TYPE_CELLULAR
			n.fractal_type = FastNoiseLite.FRACTAL_NONE
			n.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
			n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
			n.cellular_jitter = 0.9
		"white":
			n.noise_type = FastNoiseLite.TYPE_VALUE
			n.fractal_type = FastNoiseLite.FRACTAL_NONE
			n.frequency = 1.0
	var w := int(size * stretch.x)
	var h := int(size * stretch.y)
	var img := n.get_seamless_image(w, h, false, false, 0.1, true)
	if stretch != Vector2.ONE:
		img.resize(size, size, Image.INTERPOLATE_BILINEAR)
	img.convert(Image.FORMAT_L8)
	var data := img.get_data()
	_noise_cache[k] = data
	return data

static func _img(size: int, rgb: PackedByteArray, hgt: PackedByteArray, rgh: PackedByteArray) -> Dictionary:
	return {
		"albedo": Image.create_from_data(size, size, false, Image.FORMAT_RGB8, rgb),
		"height": Image.create_from_data(size, size, false, Image.FORMAT_L8, hgt),
		"rough": Image.create_from_data(size, size, false, Image.FORMAT_L8, rgh),
	}

static func _b(v: float) -> int:
	return clampi(int(v * 255.0), 0, 255)

# ---------- surfaces ----------
static func _build(key: String, s: int) -> Dictionary:
	var n := s * s
	var rgb := PackedByteArray()
	rgb.resize(n * 3)
	var hgt := PackedByteArray()
	hgt.resize(n)
	var rgh := PackedByteArray()
	rgh.resize(n)
	# fk keeps the feature count per tile the same whatever the resolution
	var fk := 256.0 / float(s)
	var big := _layer(s, 11, 0.012 * fk, "fbm", 4)
	var mid := _layer(s, 23, 0.04 * fk, "fbm", 5)
	var fine := _layer(s, 37, 0.25, "fbm", 2)
	var white := _layer(s, 5, 1.0, "white")
	match key:
		"concrete", "plaster":
			# cast concrete: cloudy grey, pores, hairline cracks, formwork seams and tie
			# holes. Plaster: painted stucco flaking back to the grey render underneath.
			var cracks := _layer(s, 71, 0.014 * fk, "ridged", 4)
			var cloud := _layer(s, 73, 0.007 * fk, "fbm", 3)
			var pore := _layer(s, 75, 0.42, "celld")
			var peel := _layer(s, 61, 0.02 * fk, "fbm", 5)
			var stip := _layer(s, 77, 0.33, "fbm", 2)
			var pw := s / 2
			var ph := s / 3
			var px1 := maxi(1, s / 256)
			var tie_r := float(s) / 256.0 * 2.2
			for y in s:
				var row := y / ph
				var ly := y % ph
				for x in s:
					var i := y * s + x
					var b := cloud[i] / 255.0
					var m := mid[i] / 255.0
					var f := fine[i] / 255.0
					var st := stip[i] / 255.0
					var crack := clampf((cracks[i] / 255.0 - 0.93) * 16.0, 0.0, 1.0)
					var pit := (1.0 - clampf(pore[i] / 255.0 * 7.0, 0.0, 1.0)) * clampf((m - 0.45) * 3.0, 0.0, 1.0) * 0.6
					var r := 0.0
					var gg := 0.0
					var bb := 0.0
					var h := 0.6 + (f - 0.5) * 0.12 + (st - 0.5) * 0.1
					var rough := 0.9 - (b - 0.5) * 0.12
					if key == "concrete":
						var lx := (x + (pw / 2 if row % 2 == 1 else 0)) % pw
						var seam := 1.0 if (ly < px1 * 2 or lx < px1 * 2) else 0.0
						var tdx := float(lx % (pw / 2) - pw / 4)
						var tdy := float(ly - ph / 2)
						var tie := 1.0 if tdx * tdx + tdy * tdy < tie_r * tie_r else 0.0
						var g := 0.52 + (b - 0.5) * 0.18 + (m - 0.5) * 0.07 + (f - 0.5) * 0.05 + (st - 0.5) * 0.04
						g *= 1.0 - seam * 0.2 - crack * 0.45 - pit * 0.3 - tie * 0.5
						# faint rust weep under the tie holes
						var weep := 0.0
						if absf(tdx) < tie_r and tdy > 0.0 and tdy < tie_r * 9.0:
							weep = (1.0 - tdy / (tie_r * 9.0)) * 0.22
						r = g * (1.0 + weep * 0.25)
						gg = g * (0.985 - weep * 0.12)
						bb = g * (0.95 - weep * 0.3)
						h -= seam * 0.25 + crack * 0.5 + pit * 0.35 + tie * 0.5
					else:
						var p := peel[i] / 255.0
						# the paint lets go in clusters (damp patches), not evenly everywhere
						var edge := 0.79 - clampf((b - 0.5) * 0.35, 0.0, 0.1)
						if p > edge:
							var u := 0.5 + (f - 0.5) * 0.12 + (st - 0.5) * 0.1
							r = u * 1.03
							gg = u * 0.98
							bb = u * 0.9
							h -= 0.22
							rough = 0.97
						else:
							# old paint, yellowed and dulled
							var paint := 0.72 + (b - 0.5) * 0.1 + (st - 0.5) * 0.05 + (m - 0.5) * 0.05
							var lip := clampf(1.0 - (edge - p) * 45.0, 0.0, 1.0)
							r = paint - lip * 0.2
							gg = paint * 0.96 - lip * 0.2
							bb = paint * 0.88 - lip * 0.19
							h += lip * 0.12
							rough = 0.8
						var k := 1.0 - crack * 0.5 - pit * 0.12
						r *= k
						gg *= k
						bb *= k
						h -= crack * 0.45
					rgb[i * 3] = _b(r)
					rgb[i * 3 + 1] = _b(gg)
					rgb[i * 3 + 2] = _b(bb)
					hgt[i] = _b(h)
					rgh[i] = _b(rough)
		"brick":
			# running bond at real proportions; every brick has its own clay tone, a few
			# are over-fired, pale with salts, spalled or simply missing
			var cols := 16
			var rows := 44
			var chip := _layer(s, 13, 0.07 * fk, "fbm", 3)
			var bwf := float(s) / cols
			var bhf := float(s) / rows
			var mort := maxf(1.0, bhf * 0.13)
			for y in s:
				var row := int(y / bhf)
				var by := y - row * bhf
				var off := bwf * 0.5 if row % 2 == 1 else 0.0
				for x in s:
					var i := y * s + x
					var xo := fposmod(x + off, float(s))
					var col := int(xo / bwf)
					var bx := xo - col * bwf
					var id := (col * 7919 + row * 104729 + 13) % 9973
					var tone := float(id % 97) / 97.0
					var kind := id % 29
					var m := mid[i] / 255.0
					var f := fine[i] / 255.0
					var ch := chip[i] / 255.0
					var ed := minf(minf(bx, bwf - bx), minf(by, bhf - by))
					var mortar := ed < mort or (ed < mort * 2.4 and ch > 0.62)
					var r: float
					var g: float
					var bb: float
					if kind == 0 and ed >= mort * 0.5:
						var dk := 0.06 + f * 0.05
						r = dk
						g = dk * 0.9
						bb = dk * 0.8
						hgt[i] = _b(0.04)
						rgh[i] = _b(1.0)
					elif mortar:
						var mv := 0.47 + f * 0.1 + (m - 0.5) * 0.1
						r = mv
						g = mv * 0.97
						bb = mv * 0.9
						hgt[i] = _b(0.2 + f * 0.1)
						rgh[i] = _b(0.97)
					else:
						var v := 0.82 + (m - 0.5) * 0.28 + (f - 0.5) * 0.2
						r = (0.47 + tone * 0.17) * v
						g = (0.245 + tone * 0.075) * v
						bb = (0.18 + tone * 0.045) * v
						if kind < 4:
							r *= 0.52
							g *= 0.58
							bb *= 0.68
						elif kind < 7:
							r = lerpf(r, 0.62, 0.42)
							g = lerpf(g, 0.53, 0.42)
							bb = lerpf(bb, 0.44, 0.42)
						# spalled faces: the fired skin gone, pale core showing
						var sp := clampf((ch - 0.66) * 6.0, 0.0, 1.0) * (1.0 if kind % 3 == 0 else 0.25)
						r = lerpf(r, 0.56, sp * 0.5)
						g = lerpf(g, 0.36, sp * 0.5)
						bb = lerpf(bb, 0.27, sp * 0.5)
						var bev := clampf(1.0 - (ed - mort) / (bhf * 0.2), 0.0, 1.0)
						hgt[i] = _b(0.64 + (f - 0.5) * 0.22 + (tone - 0.5) * 0.14 - bev * 0.22 - sp * 0.15)
						rgh[i] = _b(0.82 + (f - 0.5) * 0.14 + sp * 0.1)
					rgb[i * 3] = _b(r)
					rgb[i * 3 + 1] = _b(g)
					rgb[i * 3 + 2] = _b(bb)
		"asphalt":
			# old road surface: fine aggregate, long cracks, alligator-cracked patches,
			# shiny tar snakes where somebody once sealed them
			var cracks := _layer(s, 72, 0.012 * fk, "ridged", 4)
			var gator := _layer(s, 74, 0.05 * fk, "cell")
			var gmask := _layer(s, 76, 0.008 * fk, "fbm", 3)
			var agg := _layer(s, 19, 0.3, "celld")
			var tar := _layer(s, 78, 0.009 * fk, "ridged", 2)
			for i in n:
				var f := fine[i] / 255.0
				var b := big[i] / 255.0
				var m := mid[i] / 255.0
				var c := clampf((cracks[i] / 255.0 - 0.9) * 14.0, 0.0, 1.0)
				var gm := clampf((gmask[i] / 255.0 - 0.6) * 5.0, 0.0, 1.0)
				var ga := (1.0 - clampf(gator[i] / 255.0 * 12.0, 0.0, 1.0)) * gm
				var stone := 1.0 - clampf(agg[i] / 255.0 * 4.5, 0.0, 1.0)
				var tr := clampf((tar[i] / 255.0 - 0.955) * 40.0, 0.0, 1.0)
				var g := 0.27 + (b - 0.5) * 0.08 + (m - 0.5) * 0.05 + (f - 0.5) * 0.03 + stone * 0.08 * (0.3 + white[i] / 255.0 * 0.7)
				var crk := maxf(c, ga)
				g *= 1.0 - crk * 0.62
				g = lerpf(g, 0.06, tr * 0.85)
				rgb[i * 3] = _b(g)
				rgb[i * 3 + 1] = _b(g * 0.995)
				rgb[i * 3 + 2] = _b(g * 0.99)
				hgt[i] = _b(0.5 + stone * 0.2 + (f - 0.5) * 0.1 - crk * 0.5 + tr * 0.08)
				rgh[i] = _b(0.9 - tr * 0.5 - stone * 0.05)
		"cobble":
			# small worn setts with dirt packed into the joints
			var cell := _layer(s, 29, 0.2, "cell")
			var cid := _layer(s, 29, 0.2, "cellid")
			for i in n:
				var d := cell[i] / 255.0
				var id := cid[i] / 255.0
				var f := fine[i] / 255.0
				var m := mid[i] / 255.0
				var gap := clampf((d - 0.04) * 9.0, 0.0, 1.0)
				var dome := clampf(d * 2.2, 0.0, 1.0)
				var v := 0.4 + id * 0.16 + (f - 0.5) * 0.1 + (m - 0.5) * 0.1
				var r := v * 1.0
				var g := v * 0.97
				var bb := v * 0.92
				r = lerpf(0.2, r, gap)
				g = lerpf(0.16, g, gap)
				bb = lerpf(0.11, bb, gap)
				rgb[i * 3] = _b(r)
				rgb[i * 3 + 1] = _b(g)
				rgb[i * 3 + 2] = _b(bb)
				hgt[i] = _b(0.2 + sqrt(dome) * 0.6 + (f - 0.5) * 0.08)
				rgh[i] = _b(0.72 + (1.0 - gap) * 0.25 + (f - 0.5) * 0.1)
		"tile":
			var cell2 := s / 8
			var grime := _layer(s, 33, 0.05, "fbm", 4)
			for y in s:
				for x in s:
					var i := y * s + x
					var lx := x % cell2
					var ly := y % cell2
					var ed := mini(mini(lx, cell2 - lx), mini(ly, cell2 - ly))
					var grout := ed < 2
					var check := ((x / cell2) + (y / cell2)) % 2 == 0
					var f := fine[i] / 255.0
					var gm := grime[i] / 255.0
					# every tile fired a little differently; a few have popped off the wall
					var tid := (y / cell2) * 31 + (x / cell2) * 17
					var tv := float((tid * 7919 + 13) % 97) / 97.0
					var gone := white[(tid * 3 + 7) % n] > 244
					var base := (0.74 if check else 0.67) + (tv - 0.5) * 0.08
					var near := clampf(1.0 - float(ed) / 6.0, 0.0, 1.0)
					var v := base + (f - 0.5) * 0.05 - near * 0.16 * gm - clampf((gm - 0.5) * 0.9, 0.0, 0.38)
					var cracked := white[tid % n] > 232
					var h := 0.62 + (f - 0.5) * 0.04
					var rg := 0.18 + gm * 0.4
					if gone:
						# bare adhesive and the comb marks of the trowel
						v = 0.3 + (sin(float(x) * 1.7) * 0.5 + 0.5) * 0.05 + gm * 0.06
						h = 0.2
						rg = 0.95
					elif grout:
						v = 0.17 + gm * 0.08
						h = 0.15
						rg = 0.95
					elif cracked and absf(float(lx - ly)) < 1.2:
						v *= 0.4
					rgb[i * 3] = _b(v * (1.0 + gm * 0.04))
					rgb[i * 3 + 1] = _b(v * 0.98)
					rgb[i * 3 + 2] = _b(v * (0.95 - gm * 0.06))
					hgt[i] = _b(h)
					rgh[i] = _b(rg)
		"wood":
			# weathered boards: grain runs along each plank, sun-bleached silver patches,
			# knots, butt joints and rusty nail heads
			var grain := _layer(s, 41, 0.05 * fk, "fbm", 5, Vector2(3.0, 0.12))
			var knots := _layer(s, 43, 0.03 * fk, "celld")
			var planks := 12
			var pwf := float(s) / planks
			var px1 := maxi(1, s / 256)
			for y in s:
				for x in s:
					var i := y * s + x
					var plank := int(x / pwf)
					var px := x - plank * pwf
					var sy := (y + plank * 97) % s
					var si := sy * s + (x + plank * 37) % s
					var gr := grain[si] / 255.0
					var k := 1.0 - clampf(knots[si] / 255.0 * 6.5, 0.0, 1.0)
					var rings := 0.5 + 0.5 * sin(gr * 46.0 + k * 9.0)
					var tone := 0.8 + float((plank * 73) % 11) / 11.0 * 0.32
					var grey := clampf((big[i] / 255.0 - 0.38) * 1.8 + float((plank * 31) % 5) * 0.08, 0.0, 1.0)
					var v := (0.36 + rings * 0.1 + (fine[i] / 255.0 - 0.5) * 0.06) * tone * (1.0 - k * 0.45)
					var r := lerpf(v * 1.22, v * 1.02, grey)
					var g := lerpf(v * 0.92, v * 0.99, grey)
					var bb := lerpf(v * 0.6, v * 0.9, grey)
					var h := 0.5 + rings * 0.2 - k * 0.2
					var rough := 0.8 + grey * 0.18
					var jy := (plank * 151 + 40) % s
					var seam := px < px1 * 1.5 or absi(y - jy) < px1
					if seam:
						r *= 0.28
						g *= 0.28
						bb *= 0.28
						h = 0.08
					else:
						# two nails either side of the butt joint
						var ndx := px - pwf * 0.5
						var ndy := float(absi(y - jy)) - 5.0 * px1
						if ndx * ndx + ndy * ndy < 3.2 * px1 * px1:
							r = 0.2
							g = 0.12
							bb = 0.08
							h = 0.7
							rough = 0.6
						elif absf(ndx) < 1.2 * px1 and y > jy and y - jy < 26 * px1:
							# rust tear below the nail
							r *= 0.85
							g *= 0.72
							bb *= 0.6
					rgb[i * 3] = _b(r)
					rgb[i * 3 + 1] = _b(g)
					rgb[i * 3 + 2] = _b(bb)
					hgt[i] = _b(h)
					rgh[i] = _b(rough)
		"walnut":
			# continuous oiled gun-stock grain, no plank seams
			var wg := _layer(s, 47, 0.04, "fbm", 5, Vector2(0.12, 3.0))
			for i in n:
				var gr := wg[i] / 255.0
				var rings := 0.5 + 0.5 * sin(gr * 34.0)
				var fig := (mid[i] / 255.0 - 0.5) * 0.1
				var v := 0.24 + rings * 0.1 + fig + (fine[i] / 255.0 - 0.5) * 0.03
				rgb[i * 3] = _b(v * 1.2)
				rgb[i * 3 + 1] = _b(v * 0.82)
				rgb[i * 3 + 2] = _b(v * 0.56)
				hgt[i] = _b(0.5 + rings * 0.06)
				rgh[i] = _b(0.42 + rings * 0.12)
		"rusty_metal", "corrugated":
			# painted sheet steel going to rust: the paint is a pale neutral (tinted per
			# object), rust eats in from pits and seams and runs down in streaks
			var rust := _layer(s, 51, 0.02 * fk, "fbm", 5)
			var rust2 := _layer(s, 52, 0.09 * fk, "fbm", 3)
			var drip := _layer(s, 54, 0.045 * fk, "fbm", 3, Vector2(3.0, 0.2))
			var pits := _layer(s, 53, 0.3, "celld")
			var scratch := _layer(s, 57, 0.07 * fk, "ridged", 2, Vector2(0.2, 3.0))
			var corr := key == "corrugated"
			var ribs := 24.0
			var sheet := s / 2
			var px1 := maxi(1, s / 256)
			for y in s:
				var sy := y % sheet
				for x in s:
					var i := y * s + x
					var f := fine[i] / 255.0
					var m := mid[i] / 255.0
					var wn := white[i] / 255.0
					var rib := 0.0
					var lap := 0.0
					var bolt := 0.0
					if corr:
						rib = sin(float(x) / s * TAU * ribs)
						# sheets overlap in rows: a shadow line, rust gathering above it, bolts
						lap = clampf(1.0 - float(sy) / (10.0 * px1), 0.0, 1.0)
						var bx := float(x % (s / 6)) - float(s / 12)
						var bdy := float(sy) - 5.0 * px1
						if bx * bx + bdy * bdy < 5.0 * px1 * px1:
							bolt = 1.0
					var ru := rust[i] / 255.0 * 0.58 + rust2[i] / 255.0 * 0.24 + drip[i] / 255.0 * 0.26
					ru += lap * 0.16 - rib * 0.03 + bolt * 0.2
					var pit := 1.0 - clampf(pits[i] / 255.0 * 5.5, 0.0, 1.0)
					ru += pit * 0.07
					var thr := 0.6 if not corr else 0.58
					var t := clampf((ru - thr + (wn - 0.5) * 0.07) * 7.0, 0.0, 1.0)
					var sc := clampf((scratch[i] / 255.0 - 0.94) * 18.0, 0.0, 1.0)
					# paint
					var pv := 0.6 + (m - 0.5) * 0.12 + (f - 0.5) * 0.05
					var r := pv
					var g := pv * 1.0
					var bb := pv * 1.02
					# a darker primer halo where the paint is lifting around the rust
					var halo := clampf(1.0 - absf(ru - thr + 0.05) * 14.0, 0.0, 1.0)
					r *= 1.0 - halo * 0.25
					g *= 1.0 - halo * 0.28
					bb *= 1.0 - halo * 0.3
					# bare bright scratches
					r = lerpf(r, 0.72, sc * 0.6)
					g = lerpf(g, 0.72, sc * 0.6)
					bb = lerpf(bb, 0.74, sc * 0.6)
					var h := 0.6 - sc * 0.12
					var rough := 0.5 + (f - 0.5) * 0.12 - sc * 0.2
					if t > 0.0:
						var deep := clampf((ru - thr) * 3.0, 0.0, 1.0)
						var rr := lerpf(0.5, 0.27, deep) + (f - 0.5) * 0.12 + pit * -0.08
						var rg := lerpf(0.25, 0.12, deep) + (f - 0.5) * 0.06
						var rb := lerpf(0.1, 0.06, deep) + (f - 0.5) * 0.02
						r = lerpf(r, rr, t)
						g = lerpf(g, rg, t)
						bb = lerpf(bb, rb, t)
						h = lerpf(h, 0.44 + (f - 0.5) * 0.4 - pit * 0.25, t)
						rough = lerpf(rough, 0.97, t)
					h += rib * 0.28 - lap * 0.2 + bolt * 0.3
					var shade := 1.0 + rib * 0.07 - lap * 0.28
					if bolt > 0.0:
						shade = 0.55
					rgb[i * 3] = _b(r * shade)
					rgb[i * 3 + 1] = _b(g * shade)
					rgb[i * 3 + 2] = _b(bb * shade)
					hgt[i] = _b(h)
					rgh[i] = _b(rough)
		"gunmetal":
			var grust := _layer(s, 51, 0.025, "fbm", 5)
			var gscratch := _layer(s, 57, 0.08, "ridged", 2, Vector2(3.0, 0.2))
			for i in n:
				var ru := grust[i] / 255.0
				var f := fine[i] / 255.0
				var sc := clampf((gscratch[i] / 255.0 - 0.93) * 14.0, 0.0, 1.0)
				if ru > 0.95:
					var t := clampf((ru - 0.95) * 4.0, 0.0, 1.0)
					rgb[i * 3] = _b(0.36 + t * 0.12 + (f - 0.5) * 0.1)
					rgb[i * 3 + 1] = _b(0.18 + t * 0.04 + (f - 0.5) * 0.05)
					rgb[i * 3 + 2] = _b(0.08 + (f - 0.5) * 0.03)
					hgt[i] = _b(0.42 + (f - 0.5) * 0.4)
					rgh[i] = _b(0.95)
				else:
					var v := 0.2 + (f - 0.5) * 0.05 + (mid[i] / 255.0 - 0.5) * 0.04 + sc * 0.25
					rgb[i * 3] = _b(v)
					rgb[i * 3 + 1] = _b(v * 1.01)
					rgb[i * 3 + 2] = _b(v * 1.04)
					hgt[i] = _b(0.6 - sc * 0.1 + (f - 0.5) * 0.02)
					rgh[i] = _b(0.45 + (f - 0.5) * 0.12 - sc * 0.25)
		"rotskin":
			# mottled grey-green dead skin: veins, bruises, sores, dried blood
			var veins := _layer(s, 101, 0.03, "ridged", 4)
			var bruise := _layer(s, 103, 0.02, "fbm", 4)
			var sores := _layer(s, 107, 0.12, "cell")
			for i in n:
				var m := mid[i] / 255.0
				var f := fine[i] / 255.0
				var v := clampf((veins[i] / 255.0 - 0.82) * 6.0, 0.0, 1.0)
				var br := clampf((bruise[i] / 255.0 - 0.55) * 3.0, 0.0, 1.0)
				var so := 1.0 - clampf(sores[i] / 255.0 * 7.0, 0.0, 1.0)
				so *= 1.0 if big[i] / 255.0 > 0.62 else 0.0
				var r := 0.5 + (m - 0.5) * 0.16 + (f - 0.5) * 0.06
				var g := r * 1.02
				var bb := r * 0.86
				# veins: dark purple-green
				r = lerpf(r, 0.22, v * 0.6); g = lerpf(g, 0.28, v * 0.6); bb = lerpf(bb, 0.26, v * 0.6)
				# bruises: yellow-purple
				r = lerpf(r, 0.36, br * 0.5); g = lerpf(g, 0.3, br * 0.5); bb = lerpf(bb, 0.34, br * 0.5)
				# open sores: wet red
				r = lerpf(r, 0.38, so); g = lerpf(g, 0.05, so); bb = lerpf(bb, 0.05, so)
				rgb[i * 3] = _b(r)
				rgb[i * 3 + 1] = _b(g)
				rgb[i * 3 + 2] = _b(bb)
				hgt[i] = _b(0.5 + (f - 0.5) * 0.2 + v * 0.15 - so * 0.3)
				rgh[i] = _b(0.72 - so * 0.5 - v * 0.1)
		"rags":
			# stained, torn cloth (tinted per zombie): weave, grime, blood splats, holes
			var blood := _layer(s, 111, 0.03, "fbm", 5)
			var grime := _layer(s, 113, 0.015, "fbm", 4, Vector2(1.0, 0.4))
			var holes := _layer(s, 117, 0.06, "cell")
			for y in s:
				for x in s:
					var i := y * s + x
					var weave := (sin(x * 1.9) * 0.5 + 0.5) * (sin(y * 1.9 + PI * float((x / 2) % 2)) * 0.5 + 0.5)
					var f := fine[i] / 255.0
					var gr := clampf((grime[i] / 255.0 - 0.4) * 1.4, 0.0, 0.7)
					var bl := clampf((blood[i] / 255.0 - 0.64) * 5.0, 0.0, 1.0)
					var ho := 1.0 - clampf(holes[i] / 255.0 * 9.0, 0.0, 1.0)
					ho *= 1.0 if big[i] / 255.0 > 0.6 else 0.0
					var v := (0.78 + weave * 0.12 + (f - 0.5) * 0.1) * (1.0 - gr * 0.55)
					var r := v; var g := v; var bb := v
					r = lerpf(r, 0.3, bl); g = lerpf(g, 0.03, bl); bb = lerpf(bb, 0.03, bl)
					if ho > 0.5:
						r = 0.05; g = 0.04; bb = 0.04
					rgb[i * 3] = _b(r)
					rgb[i * 3 + 1] = _b(g)
					rgb[i * 3 + 2] = _b(bb)
					hgt[i] = _b(0.5 + weave * 0.15 - ho * 0.4)
					rgh[i] = _b(0.95 - bl * 0.4)
		"polymer":
			var stip := _layer(s, 81, 0.5, "cell")
			for i in n:
				var st := stip[i] / 255.0
				var f := fine[i] / 255.0
				var v := 0.11 + (f - 0.5) * 0.02 + st * 0.02
				rgb[i * 3] = _b(v)
				rgb[i * 3 + 1] = _b(v)
				rgb[i * 3 + 2] = _b(v * 1.05)
				hgt[i] = _b(0.4 + clampf(st * 1.5, 0.0, 0.5))
				rgh[i] = _b(0.72 + st * 0.15)
		"fabric", "sandbag":
			for y in s:
				for x in s:
					var i := y * s + x
					var weave := (sin(x * 1.6) * 0.5 + 0.5) * (sin(y * 1.6 + PI * float((x / 2) % 2)) * 0.5 + 0.5)
					var f := fine[i] / 255.0
					var m := mid[i] / 255.0
					var v := 0.5 + weave * 0.15 + (f - 0.5) * 0.1 + (m - 0.5) * 0.2
					if key == "sandbag":
						rgb[i * 3] = _b(v * 0.92)
						rgb[i * 3 + 1] = _b(v * 0.84)
						rgb[i * 3 + 2] = _b(v * 0.6)
					else:
						rgb[i * 3] = _b(v * 0.6)
						rgb[i * 3 + 1] = _b(v * 0.6)
						rgb[i * 3 + 2] = _b(v * 0.62)
					hgt[i] = _b(0.4 + weave * 0.4)
					rgh[i] = _b(0.95)
		"dust", "grass":
			var ripple := _layer(s, 63, 0.02, "fbm", 3, Vector2(2.5, 0.4))
			var pebble := _layer(s, 67, 0.16, "celld")
			var mudc := _layer(s, 65, 0.05, "cell")
			var mudm := _layer(s, 66, 0.012, "fbm", 3)
			var blade := _layer(s, 69, 0.4, "fbm", 2, Vector2(0.2, 4.0))
			var clump := _layer(s, 68, 0.03, "fbm", 4)
			for i in n:
				var b := big[i] / 255.0
				var m := mid[i] / 255.0
				var f := fine[i] / 255.0
				var rp := sin(ripple[i] / 255.0 * 30.0) * 0.5 + 0.5
				var pb := 1.0 - clampf(pebble[i] / 255.0 * 5.0, 0.0, 1.0)
				if key == "dust":
					# dry packed earth: wind ripples, stones, a dried-mud crack network
					var mc := (1.0 - clampf(mudc[i] / 255.0 * 11.0, 0.0, 1.0)) * clampf((mudm[i] / 255.0 - 0.45) * 4.0, 0.0, 1.0)
					var v := 0.5 + (b - 0.5) * 0.18 + (m - 0.5) * 0.12 + (f - 0.5) * 0.08 + rp * 0.03
					var r := v * 1.04
					var g := v * 0.9
					var bb := v * 0.7
					var sg := 0.34 + white[i] / 255.0 * 0.26
					r = lerpf(r, sg, pb * 0.8)
					g = lerpf(g, sg * 0.98, pb * 0.8)
					bb = lerpf(bb, sg * 0.93, pb * 0.8)
					var k := 1.0 - mc * 0.55
					rgb[i * 3] = _b(r * k)
					rgb[i * 3 + 1] = _b(g * k)
					rgb[i * 3 + 2] = _b(bb * k)
					hgt[i] = _b(0.45 + rp * 0.12 + pb * 0.4 - mc * 0.4 + (f - 0.5) * 0.15)
					rgh[i] = _b(0.94)
				else:
					# dead grass: matted straw, a few tired olive tufts, bare soil and grit
					# showing through where it has died right back. Ochre, not green.
					var bl := blade[i] / 255.0
					var cl := clump[i] / 255.0
					var dry := clampf((b - 0.5) * 1.1 + (m - 0.5) * 0.5 + 0.7, 0.0, 1.0)
					var gc := Color(0.36, 0.34, 0.2).lerp(Color(0.6, 0.49, 0.29), dry)
					var bare := clampf((0.36 - cl) * 3.2 + (m - 0.5) * 0.4, 0.0, 1.0)
					var soil := Color(0.33, 0.27, 0.19).lerp(Color(0.43, 0.39, 0.33), pb)
					gc = gc.lerp(soil, bare * 0.85)
					# blades: fine streaks with dark gaps between them, thinning over the soil
					var streak := clampf((bl - 0.35) * 2.4, 0.0, 1.0)
					var v2 := 0.66 + streak * 0.5 * (1.0 - bare * 0.7) + (f - 0.5) * 0.16 + (white[i] / 255.0 - 0.5) * 0.08
					rgb[i * 3] = _b(gc.r * v2)
					rgb[i * 3 + 1] = _b(gc.g * v2)
					rgb[i * 3 + 2] = _b(gc.b * v2)
					hgt[i] = _b(0.3 + streak * 0.55 * (1.0 - bare * 0.7) + pb * bare * 0.3)
					rgh[i] = _b(0.94)
		"leaves":
			# needle / leaf mass: fine drooping strokes with dark gaps between the sprays
			# and a scatter of dead brown tips. Dull, dusty green: nothing here is thriving.
			var strokes := _layer(s, 77, 0.3, "fbm", 2, Vector2(2.4, 0.3))
			var spray := _layer(s, 79, 0.06, "fbm", 4)
			var deadn := _layer(s, 81, 0.035, "fbm", 3)
			for i in n:
				var l := strokes[i] / 255.0
				var sp := spray[i] / 255.0
				var f := fine[i] / 255.0
				# gaps between sprays are shade, not holes: soft and only part-dark
				var gap := clampf((0.4 - sp) * 3.0, 0.0, 1.0) * clampf(1.2 - l, 0.0, 1.0)
				var v := (0.24 + l * 0.2 + (f - 0.5) * 0.1 + (sp - 0.5) * 0.08) * (1.0 - gap * 0.45)
				var dd := clampf((deadn[i] / 255.0 - 0.5) * 3.0, 0.0, 1.0) * (0.4 + l * 0.6)
				var r := lerpf(v * 0.7, v * 1.12, dd)
				var g := lerpf(v * 0.86, v * 0.84, dd)
				var bb := lerpf(v * 0.5, v * 0.46, dd)
				rgb[i * 3] = _b(r)
				rgb[i * 3 + 1] = _b(g)
				rgb[i * 3 + 2] = _b(bb)
				hgt[i] = _b(0.25 + l * 0.6 * (1.0 - gap))
				rgh[i] = _b(0.8)
		"bark":
			var fur := _layer(s, 79, 0.08, "ridged", 4, Vector2(0.3, 2.5))
			for i in n:
				var fu := fur[i] / 255.0
				var f := fine[i] / 255.0
				var v := 0.18 + fu * 0.16 + (f - 0.5) * 0.05
				rgb[i * 3] = _b(v * 1.1)
				rgb[i * 3 + 1] = _b(v * 0.88)
				rgb[i * 3 + 2] = _b(v * 0.68)
				hgt[i] = _b(fu)
				rgh[i] = _b(0.95)
		"rock":
			# weathered sedimentary rock: layered beds, a few long fractures and
			# blocky joints (not paving), pitting, rust-brown iron staining and dry lichen
			var strata := _layer(s, 87, 0.02, "fbm", 4, Vector2(3.0, 0.3))
			var joints := _layer(s, 83, 0.022, "cell")
			var frac := _layer(s, 89, 0.016, "ridged", 4)
			var stain := _layer(s, 93, 0.018, "fbm", 4)
			var lich := _layer(s, 91, 0.09, "fbm", 3)
			var pits := _layer(s, 95, 0.35, "celld")
			for i in n:
				var st := strata[i] / 255.0
				var f := fine[i] / 255.0
				var m := mid[i] / 255.0
				var bed := sin(st * 22.0 + m * 2.0) * 0.5 + 0.5
				var jt := (1.0 - clampf(joints[i] / 255.0 * 16.0, 0.0, 1.0)) * clampf((m - 0.42) * 3.0, 0.0, 1.0)
				var fr := clampf((frac[i] / 255.0 - 0.9) * 12.0, 0.0, 1.0)
				var crack := maxf(jt * 0.8, fr)
				var pit := 1.0 - clampf(pits[i] / 255.0 * 5.0, 0.0, 1.0)
				var v := 0.43 + (m - 0.5) * 0.2 + (bed - 0.5) * 0.12 + (f - 0.5) * 0.12 - pit * 0.06
				var r := v * 1.04
				var g := v * 0.99
				var bb := v * 0.9
				# iron staining bleeding down out of the beds
				var sn := clampf((stain[i] / 255.0 - 0.55) * 2.5, 0.0, 1.0) * (0.5 + bed * 0.5)
				r = lerpf(r, v * 1.18, sn * 0.6)
				g = lerpf(g, v * 0.9, sn * 0.6)
				bb = lerpf(bb, v * 0.68, sn * 0.6)
				# dry lichen crusts on the exposed faces
				var lk := clampf((lich[i] / 255.0 - 0.66) * 5.0, 0.0, 1.0) * (1.0 - crack)
				r = lerpf(r, 0.5, lk * 0.45)
				g = lerpf(g, 0.47, lk * 0.45)
				bb = lerpf(bb, 0.3, lk * 0.45)
				var k := 1.0 - crack * 0.6
				rgb[i * 3] = _b(r * k)
				rgb[i * 3 + 1] = _b(g * k)
				rgb[i * 3 + 2] = _b(bb * k)
				hgt[i] = _b(0.45 + (m - 0.5) * 0.3 + bed * 0.14 + (f - 0.5) * 0.14 - crack * 0.42 - pit * 0.12 + lk * 0.05)
				rgh[i] = _b(0.86 + (f - 0.5) * 0.1 + lk * 0.06)
		"carpet":
			var stain := _layer(s, 131, 0.02, "fbm", 4)
			var fuzz := _layer(s, 137, 0.5, "fbm", 2)
			var weave := _layer(s, 139, 0.12, "fbm", 2, Vector2(3.0, 0.4))
			for i in n:
				var fz := fuzz[i] / 255.0
				var st := clampf((stain[i] / 255.0 - 0.6) * 2.6, 0.0, 0.75)
				var wv := weave[i] / 255.0
				var v := (0.62 + (fz - 0.5) * 0.18 + (wv - 0.5) * 0.08 + (mid[i] / 255.0 - 0.5) * 0.1) * (1.0 - st * 0.6)
				rgb[i * 3] = _b(v * (1.0 - st * 0.05))
				rgb[i * 3 + 1] = _b(v * (0.98 - st * 0.12))
				rgb[i * 3 + 2] = _b(v * (0.96 - st * 0.2))
				hgt[i] = _b(0.5 + (fz - 0.5) * 0.5)
				rgh[i] = _b(0.97 - st * 0.25)
		"linoleum":
			var cs := s / 4
			var scuff := _layer(s, 141, 0.06, "fbm", 4, Vector2(2.5, 0.5))
			var grime := _layer(s, 143, 0.03, "fbm", 4)
			for y in s:
				for x in s:
					var i := y * s + x
					var lx := x % cs
					var ly := y % cs
					var ed := mini(mini(lx, cs - lx), mini(ly, cs - ly))
					var alt := ((x / cs) + (y / cs)) % 2 == 0
					var f := fine[i] / 255.0
					var g := grime[i] / 255.0
					var sc := clampf((scuff[i] / 255.0 - 0.7) * 3.0, 0.0, 0.5)
					var v := (0.72 if alt else 0.6) + (f - 0.5) * 0.06 + (mid[i] / 255.0 - 0.5) * 0.1
					v *= 1.0 - sc * 0.5 - clampf((g - 0.48) * 1.3, 0.0, 0.45)
					if ed < 1:
						v *= 0.55
					rgb[i * 3] = _b(v)
					rgb[i * 3 + 1] = _b(v * 0.98)
					rgb[i * 3 + 2] = _b(v * 0.93)
					hgt[i] = _b(0.3 if ed < 1 else 0.6 - sc * 0.2)
					rgh[i] = _b(0.45 + sc * 0.4 + g * 0.2)
		"parquet":
			var grain2 := _layer(s, 151, 0.05, "fbm", 5, Vector2(0.12, 3.0))
			var pw2 := s / 8
			var pl := s / 2
			for y in s:
				for x in s:
					var i := y * s + x
					var col_i := x / pw2
					var off := (col_i % 2) * (pl / 2)
					var row_i := (y + off) / pl
					var lx := x % pw2
					var ly := (y + off) % pl
					var id := col_i * 7919 + row_i * 104729
					var tone := float(id % 89) / 89.0
					var gr := grain2[i] / 255.0
					var seam := lx < 1 or ly < 1
					var v := 0.55 + tone * 0.2 + (gr - 0.5) * 0.35
					var wear := clampf((big[i] / 255.0 - 0.55) * 1.5, 0.0, 0.4)
					var r := v * 0.72 + wear * 0.15
					var gg := v * 0.5 + wear * 0.12
					var bb := v * 0.32 + wear * 0.1
					if seam:
						r *= 0.45; gg *= 0.45; bb *= 0.45
					rgb[i * 3] = _b(r)
					rgb[i * 3 + 1] = _b(gg)
					rgb[i * 3 + 2] = _b(bb)
					hgt[i] = _b(0.25 if seam else 0.6 + (gr - 0.5) * 0.2)
					rgh[i] = _b(0.5 + wear * 0.8 + (gr - 0.5) * 0.1)
		"wallpaper":
			var peel2 := _layer(s, 161, 0.025, "fbm", 4)
			var drip := _layer(s, 163, 0.04, "fbm", 4, Vector2(0.2, 2.5))
			for y in s:
				for x in s:
					var i := y * s + x
					var fx := float(x) / s
					var fy := float(y) / s
					# repeating damask-ish motif: stripes + diamonds
					var stripe := 0.5 + 0.5 * cos(fx * TAU * 8.0)
					var dia := absf(fmod(fx * 8.0 + 0.5, 1.0) - 0.5) + absf(fmod(fy * 8.0, 1.0) - 0.5)
					var motif := clampf(1.0 - absf(dia - 0.32) * 14.0, 0.0, 1.0)
					var p := peel2[i] / 255.0
					var dr := clampf((drip[i] / 255.0 - 0.6) * 2.0, 0.0, 0.6) * clampf(fy * 1.5, 0.0, 1.0)
					var f := fine[i] / 255.0
					var v := 0.8 + stripe * 0.06 - motif * 0.14 + (f - 0.5) * 0.04
					var r := v
					var gg := v * 0.96
					var bb := v * 0.86
					var h := 0.55 + motif * 0.04
					if p > 0.75:
						var pg := 0.62 + (f - 0.5) * 0.1
						r = pg; gg = pg * 0.97; bb = pg * 0.9
						h = 0.4
					elif p > 0.72:
						r *= 0.6; gg *= 0.6; bb *= 0.55
						h = 0.65
					var k := 1.0 - dr * 0.6
					rgb[i * 3] = _b(r * k)
					rgb[i * 3 + 1] = _b(gg * k * 0.97)
					rgb[i * 3 + 2] = _b(bb * k * 0.9)
					hgt[i] = _b(h)
					rgh[i] = _b(0.85 - dr * 0.2)
		"terrazzo":
			var chip2 := _layer(s, 171, 0.22, "cellid")
			var chipd := _layer(s, 171, 0.22, "cell")
			var crk := _layer(s, 173, 0.02, "ridged", 4)
			for i in n:
				var id := chip2[i] / 255.0
				var d := chipd[i] / 255.0
				var c := clampf((crk[i] / 255.0 - 0.9) * 10.0, 0.0, 1.0)
				var base := 0.7 + (mid[i] / 255.0 - 0.5) * 0.08
				var r := base
				var gg := base * 0.97
				var bb := base * 0.93
				if d > 0.12 and id > 0.55:
					var t := (id - 0.55) / 0.45
					r = 0.3 + t * 0.6; gg = 0.28 + t * 0.5; bb = 0.26 + t * 0.45
				var k := 1.0 - c * 0.5
				rgb[i * 3] = _b(r * k)
				rgb[i * 3 + 1] = _b(gg * k)
				rgb[i * 3 + 2] = _b(bb * k)
				hgt[i] = _b(0.6 - c * 0.4)
				rgh[i] = _b(0.3 + c * 0.4 + (fine[i] / 255.0) * 0.1)
		"ceiling_tile":
			var ts := s / 2
			var wst := _layer(s, 181, 0.03, "fbm", 4)
			for y in s:
				for x in s:
					var i := y * s + x
					var lx := x % ts
					var ly := y % ts
					var ed := mini(mini(lx, ts - lx), mini(ly, ts - ly))
					var pin := white[i] > 225
					var st := clampf((wst[i] / 255.0 - 0.62) * 2.5, 0.0, 0.7)
					var v := 0.82 + (fine[i] / 255.0 - 0.5) * 0.05
					if pin:
						v -= 0.18
					var r := v * (1.0 - st * 0.35)
					var gg := v * (1.0 - st * 0.45)
					var bb := v * (1.0 - st * 0.65)
					if ed < 2:
						r = 0.45; gg = 0.45; bb = 0.46
					rgb[i * 3] = _b(r)
					rgb[i * 3 + 1] = _b(gg)
					rgb[i * 3 + 2] = _b(bb)
					hgt[i] = _b(0.3 if ed < 2 else (0.5 if pin else 0.6))
					rgh[i] = _b(0.6 if ed < 2 else 0.95)
		"grate":
			for y in s:
				for x in s:
					var i := y * s + x
					var slat := (y % 16) < 9
					var frame := (x % 64) < 4
					var v := 0.5 + (fine[i] / 255.0 - 0.5) * 0.1 - clampf((big[i] / 255.0 - 0.6), 0.0, 0.3)
					if not slat and not frame:
						v = 0.04
					rgb[i * 3] = _b(v * 1.02)
					rgb[i * 3 + 1] = _b(v)
					rgb[i * 3 + 2] = _b(v * 0.96)
					hgt[i] = _b(0.8 if (slat or frame) else 0.0)
					rgh[i] = _b(0.5)
		"chain":
			for y in s:
				for x in s:
					var i := y * s + x
					var cx := float(x % 16) - 8.0
					var cy := float(y % 16) - 8.0
					var d := absf(absf(cx) + absf(cy) - 6.0)
					var wire := d < 1.3
					var v := 0.55 if wire else 0.0
					rgb[i * 3] = _b(v)
					rgb[i * 3 + 1] = _b(v)
					rgb[i * 3 + 2] = _b(v * 1.05)
					hgt[i] = _b(0.8 if wire else 0.0)
					rgh[i] = _b(0.4)
	return _img(s, rgb, hgt, rgh)
