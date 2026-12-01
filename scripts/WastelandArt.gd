class_name WastelandArt
extends RefCounted
# Shared art for the wasteland-themed screens (title, creator): display fonts and
# the canvas shaders — the living backdrop, the hanging scrap-metal plate, the
# rusted slab buttons and the hot-metal title lettering. Shaders compile once and
# are cached.

static var _sh_sky: Shader
static var _sh_plate: Shader
static var _sh_slab: Shader
static var _sh_metal: Shader
static var _sh_menu: Shader
static var _sh_paint: Shader
static var _fonts := {}

# ---------------------------------------------------------------- fonts
# No font files ship with the game: every face is a SystemFont with a fallback
# chain of fonts that come with Windows (then common Linux/macOS ones), and the
# engine's built-in font behind that, so symbols and other platforms still render.
# Faces are built once and shared (one glyph cache per face).
static func _sys(key: String, names: Array, weight: int, stretch: int, spacing := 0) -> Font:
	if _fonts.has(key):
		return _fonts[key]
	var f := SystemFont.new()
	f.font_names = PackedStringArray(names)
	f.font_weight = weight
	f.font_stretch = stretch
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	f.hinting = TextServer.HINTING_LIGHT
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_ONE_QUARTER
	f.allow_system_fallback = true
	if ThemeDB.fallback_font != null:
		f.fallbacks = [ThemeDB.fallback_font]
	var out: Font = f
	if spacing != 0:
		var fv := FontVariation.new()
		fv.base_font = f
		fv.spacing_glyph = spacing
		out = fv
	_fonts[key] = out
	return out

# Heavy poster face: titles, big numerals.
static func font_display() -> Font:
	return _sys("display", ["Impact", "Haettenschweiler", "Anton", "Bebas Neue", "Oswald", "Arial Black", "DejaVu Sans"], 700, 100)

# Condensed industrial face: labels, buttons, HUD stencils.
static func font_stencil() -> Font:
	return _sys("stencil", ["Bahnschrift", "DIN Condensed", "Arial Narrow", "Roboto Condensed", "DejaVu Sans Condensed", "Segoe UI"], 600, 75)

# Same face, letter-spaced: headers and tags.
static func font_header() -> Font:
	return _sys("header", ["Bahnschrift", "DIN Condensed", "Arial Narrow", "Roboto Condensed", "DejaVu Sans Condensed", "Segoe UI"], 700, 80, 1)

# Readable body text (DIN-like, regular width).
static func font_body() -> Font:
	return _sys("body", ["Bahnschrift", "Segoe UI", "DIN Alternate", "Roboto", "Noto Sans", "DejaVu Sans", "Arial"], 400, 92)

# Fixed-width numerals for readouts and tables.
static func font_mono() -> Font:
	return _sys("mono", ["Consolas", "Cascadia Mono", "Lucida Console", "Menlo", "DejaVu Sans Mono", "Courier New"], 700, 100)

# ---------------------------------------------------------------- shaders
const _NOISE := """
float hash12(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
vec2 hash22(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973)); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.xx + p3.yz) * p3.zy); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x), mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5; mat2 m = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6));
	for (int i = 0; i < 5; i++) { v += a * vnoise(p); p = m * p; a *= 0.5; }
	return v;
}
float fbm3(vec2 p) {
	float v = 0.0; float a = 0.5; mat2 m = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6));
	for (int i = 0; i < 3; i++) { v += a * vnoise(p); p = m * p; a *= 0.5; }
	return v;
}
float sdBox(vec2 p, vec2 b) { vec2 d = abs(p) - b; return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0); }
mat2 rot(float a) { float c = cos(a); float s = sin(a); return mat2(vec2(c, s), vec2(-s, c)); }
float smin(float a, float b, float k) { float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0); return mix(b, a, h) - k * h * (1.0 - h); }
"""

static func sky_shader() -> Shader:
	if _sh_sky:
		return _sh_sky
	_sh_sky = Shader.new()
	_sh_sky.code = "shader_type canvas_item;\n" + _NOISE + """
uniform vec2 rect_size = vec2(1600.0, 900.0);
uniform vec2 par = vec2(0.0);
uniform vec2 cursor = vec2(-9999.0);
uniform float flash = 0.0;
uniform float blast = 0.0;
uniform float hot = 0.0;
uniform float bolt_x = 0.3;
uniform float bolt_seed = 0.0;
uniform float cloud_x = 0.22;
uniform float scrim_l = 0.42;
uniform float scrim_r = 1.0;
uniform float olive = 1.0;        // 1: graded to the world's dust-olive and amber; 0: raw nuclear orange

const float HY = 0.36;

float dune_h(float x) {
	float h = 0.085 + 0.045 * sin(x * 2.1 + 0.7) + 0.035 * fbm3(vec2(x * 2.6, 4.0));
	h -= 0.075 * exp(-pow((x - 0.30) * 3.2, 2.0));
	return h;
}

// rusted Mad Max wreck, local coords (q units)
float car_sdf(vec2 p) {
	float body = sdBox(p - vec2(0.0, 0.013), vec2(0.082, 0.011)) - 0.003;
	float hood = sdBox((p - vec2(-0.055, 0.026)) * rot(-0.12), vec2(0.03, 0.004));
	float cab = sdBox((p - vec2(0.012, 0.033)) * rot(0.0), vec2(0.034, 0.011)) - 0.002;
	float win = sdBox(p - vec2(0.012, 0.034), vec2(0.026, 0.006));
	cab = max(cab, -win);
	float w1 = length(p - vec2(-0.052, 0.0)) - 0.014;
	float w2 = length(p - vec2(0.055, -0.004)) - 0.013;
	float pipe1 = sdBox((p - vec2(0.072, 0.045)) * rot(-0.25), vec2(0.0022, 0.022));
	float pipe2 = sdBox((p - vec2(0.064, 0.042)) * rot(-0.15), vec2(0.0022, 0.018));
	float blade = sdBox((p - vec2(-0.09, 0.006)) * rot(0.5), vec2(0.004, 0.016));
	float d = min(body, min(hood, cab));
	d = min(d, min(w1, w2));
	d = min(d, min(pipe1, min(pipe2, blade)));
	return d;
}

float tri_sdf(vec2 p, float r) {
	const float k = 1.7320508;
	p.x = abs(p.x) - r;
	p.y = p.y + r / k;
	if (p.x + k * p.y > 0.0) p = vec2(p.x - k * p.y, -k * p.x - p.y) / 2.0;
	p.x -= clamp(p.x, -2.0 * r, 0.0);
	return -length(p) * sign(p.y);
}

// leaning warning sign on a pole; returns sdf, trefoil cut-out shines through
float sign_sdf(vec2 p) {
	vec2 pp = p * rot(0.16);
	float pole = sdBox(pp - vec2(0.0, 0.06), vec2(0.0028, 0.06));
	vec2 sp = pp - vec2(0.0, 0.13);
	float tri = tri_sdf(vec2(sp.x, -sp.y), 0.034);
	// trefoil hole
	float r = length(sp - vec2(0.0, 0.004));
	float a = atan(sp.y - 0.004, sp.x);
	float blade = step(0.5, fract(a * 0.477465 + 0.25)) * step(0.006, r) * step(r, 0.018);
	float hub = step(r, 0.004);
	float hole = max(blade, hub);
	tri = max(tri, hole > 0.5 ? 0.002 : -1.0);
	return min(pole, tri);
}

void fragment() {
	float t = TIME;
	float asp = rect_size.x / rect_size.y;
	vec2 uv = UV;
	vec2 q = vec2((uv.x - 0.5) * asp, 1.0 - uv.y);
	float px = 1.0 / rect_size.y;

	// heat shimmer along the horizon
	float shim = exp(-abs(q.y - HY) * 28.0);
	q.x += sin(q.y * 240.0 + t * 6.5) * 0.0011 * shim;

	// ---------------- sky ----------------
	vec2 qs = q + par * vec2(0.012, 0.006);
	float sy = clamp((qs.y - HY) / (1.0 - HY), 0.0, 1.0);
	vec3 col = mix(vec3(1.0, 0.56, 0.2), vec3(0.66, 0.22, 0.08), smoothstep(0.0, 0.32, sy));
	col = mix(col, vec3(0.15, 0.06, 0.05), smoothstep(0.28, 1.0, sy));

	vec2 cb = vec2(cloud_x * asp, HY);            // cloud base
	vec2 cc = cb + vec2(0.0, 0.34);             // cap centre
	float pulse = 0.88 + 0.12 * sin(t * 0.9) + 0.06 * sin(t * 2.3) + hot * 0.22;
	float halo = exp(-length((qs - cb - vec2(0.0, 0.2)) * vec2(0.85, 0.7)) * 3.0);
	col += vec3(1.0, 0.42, 0.1) * halo * 0.5 * pulse;
	col += vec3(0.55, 0.8, 0.18) * exp(-max(qs.y - HY, 0.0) * 22.0) * 0.12;

	// smog deck, lit from below by the blast
	vec2 cp = qs * vec2(1.05, 3.1) + vec2(t * 0.011, 0.0);
	float warp = fbm(cp * 0.6 + vec2(0.0, t * 0.008));
	float cl = fbm(cp + warp * 1.5);
	float deck = smoothstep(0.4, 0.76, cl) * smoothstep(HY + 0.1, 0.92, qs.y);
	float under = clamp(halo * 2.3, 0.0, 1.0);
	vec3 cloudc = mix(vec3(0.085, 0.04, 0.035), vec3(0.9, 0.38, 0.1), under * (0.55 + 0.45 * (1.0 - cl)) * pulse);
	cloudc += vec3(0.25, 0.4, 0.06) * smoothstep(0.62, 0.82, fbm3(cp * 1.8 - t * 0.015)) * 0.35;
	// lightning lights the clouds from inside
	float bolt_glow = exp(-abs(qs.x - bolt_x * asp * 0.5) * 2.5);
	cloudc += vec3(0.85, 0.85, 1.0) * flash * (0.25 + cl) * (0.4 + bolt_glow);
	col = mix(col, cloudc, deck * 0.93);
	col += vec3(0.8, 0.8, 0.95) * flash * 0.08 * sy;

	// lightning bolt
	if (flash > 0.05) {
		float by = qs.y;
		float bx = bolt_x * asp * 0.5 + (fbm3(vec2(by * 9.0, bolt_seed)) - 0.5) * 0.12 + (vnoise(vec2(by * 60.0, bolt_seed)) - 0.5) * 0.015;
		float bm = exp(-abs(qs.x - bx) / (0.0016 + 0.002 * (1.0 - flash))) * smoothstep(HY + 0.02, 0.62, by) * step(by, 0.95);
		col += vec3(0.9, 0.9, 1.0) * bm * flash * 1.6 + vec3(0.5, 0.5, 0.8) * exp(-abs(qs.x - bx) * 40.0) * flash * 0.25 * step(HY, by);
	}

	// low haze streaks
	float streak = fbm3(vec2(qs.x * 1.4 - t * 0.02, qs.y * 24.0));
	col = mix(col, vec3(1.0, 0.6, 0.25), smoothstep(0.55, 0.8, streak) * 0.22 * (1.0 - sy));

	// ---------------- mushroom cloud ----------------
	{
		vec2 r = qs - cb;
		float tt = t * 0.05;
		float sh = r.y;
		float wob = sin(sh * 13.0 + t * 0.35) * 0.005 + (fbm3(vec2(sh * 6.0, t * 0.05)) - 0.5) * 0.012;
		float sx = r.x + wob;
		float stemw = 0.03 + 0.035 * exp(-sh * 24.0) + 0.022 * smoothstep(0.18, 0.31, sh);
		float dStem = max(abs(sx) - stemw, max(-sh, sh - 0.34));
		vec2 rc = (qs - cc);
		vec2 rcn = rc / vec2(0.21, 0.115);
		if (rcn.y < 0.0) rcn.y *= 1.75;
		float dCap = (length(rcn) - 1.0) * 0.1;
		float dBase = (length((qs - cb - vec2(0.0, 0.004)) / vec2(0.26, 0.03)) - 1.0) * 0.03;
		vec2 rr = (qs - cb - vec2(0.0, 0.2)) / vec2(0.075, 0.011);
		float dRing = (length(rr) - 1.0) * 0.011;
		float d = smin(dStem, dCap, 0.05);
		d = min(d, dBase);
		d = smin(d, dRing, 0.01);
		// billows roll up the outside of the cap and down the stem
		vec2 nq = r * 11.0;
		// billows climb the cap's outside and sink down the stem: blend two scrolls
		float up_w = smoothstep(0.2, 0.3, sh) * smoothstep(-0.5, 0.4, rcn.y);
		float bn = mix(fbm(nq + vec2(0.0, tt * 3.5)), fbm(nq + vec2(3.7, -tt * 2.5)), up_w);
		float bn2 = fbm3(nq * 2.3 - vec2(0.0, tt * 4.0));
		d += (bn - 0.5) * 0.075 + (bn2 - 0.5) * 0.025;
		float dens = smoothstep(0.008, -0.01, d);
		float depth = smoothstep(0.0, -0.06, d);
		float hCap = exp(-length((qs - cc - vec2(0.0, -0.035)) * vec2(4.2, 8.5)));
		float hStem = exp(-abs(sx) * 38.0) * (0.25 + 0.75 * smoothstep(0.05, 0.3, sh)) * smoothstep(0.37, 0.24, sh);
		float hBase = exp(-length((qs - cb) * vec2(6.0, 30.0)));
		float heat = (hCap * 0.95 + hStem * 0.4 + hBase * 0.75) * (0.35 + 1.1 * bn * bn) * pulse;
		heat = min(heat, 1.25);
		vec3 smoke = vec3(0.085, 0.04, 0.03) * (0.45 + 1.2 * bn);
		float underlit = smoothstep(0.35, -0.7, rcn.y) * smoothstep(-2.0, -1.0, rcn.y);
		smoke += vec3(0.85, 0.32, 0.07) * (depth * 0.25 + underlit * 0.35) * pulse * (0.5 + bn);
		smoke += vec3(0.6, 0.3, 0.15) * smoothstep(0.2, 1.0, rcn.y) * (bn2 * 0.15);
		vec3 fire = mix(vec3(0.8, 0.18, 0.03), vec3(1.0, 0.8, 0.4), clamp(heat - 0.6, 0.0, 1.0)) * heat * 1.5;
		vec3 ccol = smoke + fire;
		ccol += vec3(0.5, 1.0, 0.25) * exp(-abs(dRing) * 260.0) * 0.35 * pulse;   // radioactive collar
		ccol += vec3(0.85, 0.85, 1.0) * flash * 0.15;
		col = mix(col, ccol, dens);
	}

	// ---------------- buttes ----------------
	vec2 qm = q + par * vec2(0.022, 0.008);
	float mh = HY + 0.008
		+ 0.055 * smoothstep(0.47, 0.55, vnoise(vec2(qm.x * 2.4 + 3.0, 0.5)))
		+ 0.028 * smoothstep(0.5, 0.58, vnoise(vec2(qm.x * 5.5 + 11.0, 1.5)))
		+ (vnoise(vec2(qm.x * 44.0, 0.0)) - 0.5) * 0.004;
	float mesa = smoothstep(mh + px * 1.5, mh - px * 1.5, qm.y);
	vec3 mcol = mix(col, vec3(0.32, 0.12, 0.055), 0.6) + vec3(1.0, 0.45, 0.1) * halo * 0.15;
	mcol *= 0.85 + 0.15 * vnoise(qm * vec2(30.0, 90.0));
	col = mix(col, mcol, mesa);

	// ---------------- ruined skyline ----------------
	vec2 qc = q + par * vec2(0.04, 0.012);
	float bw = 0.026;
	float id = floor(qc.x / bw);
	float fx = fract(qc.x / bw);
	float cluster = smoothstep(0.38, 0.62, vnoise(vec2(qc.x * 1.7 + 5.0, 2.0)));
	float present = step(0.3, hash12(vec2(id, 7.0))) * cluster;
	float bh = (0.018 + 0.1 * pow(hash12(vec2(id, 3.0)), 1.7)) * present;
	float broken = step(0.5, hash12(vec2(id, 9.0)));
	bh += broken * (fx - 0.5) * (hash12(vec2(id, 4.0)) - 0.5) * 0.07;
	bh -= broken * step(0.62, vnoise(vec2(fx * 7.0, id))) * 0.01;
	float gap = smoothstep(0.04, 0.09, fx) * smoothstep(0.98 - hash12(vec2(id, 5.0)) * 0.3, 0.93 - hash12(vec2(id, 5.0)) * 0.3, fx);
	float top = HY + bh;
	float bld = gap * smoothstep(top + px, top - px, qc.y) * step(HY - 0.03, qc.y) * step(0.001, present);
	// antenna / rebar on some roofs
	float ant = step(0.86, hash12(vec2(id, 11.0))) * smoothstep(0.012, 0.0, abs(fx - 0.5) - 0.02) * step(qc.y, top + 0.03) * step(top, qc.y) * present;
	ant *= smoothstep(px * 2.0, 0.0, abs(fx - 0.5) * bw - 0.0006);
	vec3 bcol = mix(vec3(0.05, 0.025, 0.02), col, 0.28);
	bcol += vec3(1.0, 0.45, 0.12) * smoothstep(top - 0.004, top, qc.y) * 0.25 * halo * 2.0;
	vec2 wg = vec2(fx * 7.0, (qc.y - HY) / 0.0075);
	vec2 wid = floor(wg);
	float wl = step(0.93, hash12(wid + id * 17.0)) * step(0.25, fract(wg.x)) * step(fract(wg.x), 0.7) * step(0.3, fract(wg.y)) * step(fract(wg.y), 0.75);
	float flick = 0.6 + 0.4 * sin(t * (2.0 + hash12(wid) * 6.0) + hash12(wid + 3.0) * 30.0);
	vec3 wcol = mix(vec3(0.45, 0.95, 0.2), vec3(1.0, 0.65, 0.2), step(0.5, hash12(wid + 9.0)));
	bcol += wcol * wl * flick * 0.8 * step(qc.y, top - 0.006);
	col = mix(col, bcol, max(bld, ant));

	// ---------------- desert floor + highway ----------------
	float below = smoothstep(HY + px, HY - px, q.y);
	if (below > 0.0) {
		float gd = clamp((HY - q.y) / HY, 0.0, 1.0);
		vec2 qg = q + vec2(par.x * 0.06 * gd, 0.0);
		float z = 0.05 / max(HY - qg.y, 0.002);
		vec3 ground = mix(vec3(0.62, 0.28, 0.1), vec3(0.1, 0.045, 0.03), pow(gd, 0.55));
		float tex = fbm3(vec2(qg.x * z * 9.0, z * 7.0));
		ground *= mix(1.0, 0.75 + 0.5 * tex, smoothstep(0.0, 0.25, gd));
		float rip = sin(z * 26.0 + qg.x * z * 2.0 + fbm3(vec2(qg.x * z * 2.5, z * 0.7)) * 9.0);
		ground *= 1.0 + 0.12 * rip * smoothstep(0.08, 0.4, gd);
		ground += vec3(0.9, 0.42, 0.12) * smoothstep(0.7, 1.0, rip) * 0.05 * (1.0 - gd);
		ground += vec3(1.0, 0.42, 0.1) * exp(-length((qg - cb) * vec2(1.4, 5.0)) * 2.2) * 0.35 * pulse;
		// road to the vanishing point
		float vx = 0.0;
		float rowc = vx + (HY - qg.y) * 0.95;
		float w = (HY - qg.y) * 1.05 + 0.0015;
		float dx = qg.x - rowc;
		float road = smoothstep(w + px * 2.0, w - px * 2.0, abs(dx));
		float rz = fract(z * 2.2);
		vec3 asphalt = vec3(0.055, 0.045, 0.04) * (0.75 + 0.6 * tex) + vec3(0.55, 0.22, 0.07) * pow(1.0 - gd, 3.0) * 0.35;
		float crack = smoothstep(0.02, 0.0, abs(vnoise(vec2(dx / w * 6.0, z * 3.0)) - 0.5)) * gd;
		asphalt *= 1.0 - crack * 0.6;
		float patchv = fbm3(vec2(dx / w * 1.5 + 9.0, z * 0.6));
		asphalt *= 0.8 + 0.45 * smoothstep(0.35, 0.7, patchv);
		float tracks = smoothstep(0.05, 0.0, abs(abs(dx / w) - 0.42)) * 0.25 * smoothstep(0.1, 0.5, gd);
		asphalt *= 1.0 - tracks;
		asphalt += vec3(0.7, 0.3, 0.1) * exp(-length((qg - cb) * vec2(1.6, 5.0)) * 2.0) * 0.12 * (1.0 - gd);
		float dash = smoothstep(w * 0.03, w * 0.018, abs(dx)) * step(0.55, rz);
		float edgel = smoothstep(w * 0.02, w * 0.008, abs(abs(dx) - w * 0.88));
		float wear = smoothstep(0.35, 0.65, fbm3(vec2(dx / w * 3.0, z * 1.5)));
		asphalt = mix(asphalt, vec3(0.75, 0.55, 0.14), dash * (1.0 - wear) * 0.8);
		asphalt = mix(asphalt, vec3(0.55, 0.5, 0.42), edgel * (1.0 - wear) * 0.45);
		float sand = smoothstep(0.5, 0.75, fbm3(vec2(dx / w * 2.0 + 1.0, z * 0.8))) * smoothstep(0.6, 1.0, abs(dx) / w);
		asphalt = mix(asphalt, ground, sand * 0.85);
		ground = mix(ground, asphalt, road);
		col = mix(col, ground, below);
	}

	// ---------------- foreground dunes, wreck, sign ----------------
	vec2 qp = q + par * vec2(0.05, 0.014);
	float csc = 1.25;
	vec2 cpos = vec2(0.47, 0.252);
	col *= 1.0 - 0.55 * exp(-pow(length((qp - cpos - vec2(0.0, -0.016)) / vec2(0.13, 0.009)), 2.0));
	vec2 lp = (qp - cpos) * rot(0.07) / csc;
	float cd = car_sdf(lp) * csc;
	float cm = smoothstep(px * 1.2, -px * 1.2, cd);
	float cd2 = car_sdf(lp - vec2(-0.0025, -0.0025)) * csc;
	float crim = cm * smoothstep(0.0, 0.002, cd2);
	vec3 carc = vec3(0.045, 0.022, 0.016) + vec3(1.0, 0.48, 0.14) * crim * 0.7;
	col = mix(col, carc, cm);

	float ssc = 1.7;
	vec2 spos = vec2(-0.05, 0.225);
	float sd = sign_sdf((qp - spos) / ssc) * ssc;
	float sm = smoothstep(px * 1.2, -px * 1.2, sd);
	float sd2 = sign_sdf((qp - spos - vec2(-0.003, -0.003)) / ssc) * ssc;
	float srim = sm * smoothstep(0.0, 0.002, sd2);
	col = mix(col, vec3(0.05, 0.025, 0.018) + vec3(1.0, 0.48, 0.14) * srim * 0.65, sm);

	vec2 qf = q + par * vec2(0.075, 0.02);
	float dh = dune_h(qf.x);
	float dm = smoothstep(dh + px * 1.5, dh - px * 1.5, qf.y);
	vec3 dcol = mix(vec3(0.07, 0.03, 0.02), vec3(0.2, 0.08, 0.035), smoothstep(dh - 0.08, dh, qf.y));
	dcol += vec3(1.0, 0.5, 0.15) * smoothstep(dh - 0.008, dh, qf.y) * 0.4;
	dcol *= 0.85 + 0.25 * vnoise(vec2(qf.x * 80.0, qf.y * 30.0));
	col = mix(col, dcol, dm);

	// ---------------- blowing dust ----------------
	float dust = fbm(vec2(q.x * 1.1 - t * 0.075, q.y * 3.2 + sin(q.x * 1.7 + t * 0.12) * 0.25));
	float dmask = smoothstep(0.45, 0.85, dust) * (0.15 + 0.5 * exp(-abs(q.y - HY + 0.04) * 6.0));
	col = mix(col, vec3(0.9, 0.48, 0.2) * (0.6 + halo * 0.8), dmask * 0.32);
	float sheet = fbm3(vec2(q.x * 4.0 - t * 0.5, q.y * 30.0));
	col += vec3(0.9, 0.5, 0.2) * smoothstep(0.62, 0.85, sheet) * 0.06 * smoothstep(0.3, 0.0, q.y);

	// ---------------- cursor light ----------------
	vec2 fpx = uv * rect_size;
	float cdist = length(fpx - cursor);
	float clight = exp(-cdist / 230.0);
	col += vec3(1.0, 0.62, 0.3) * clight * 0.085;

	// ---------------- ash + embers ----------------
	vec2 sp = uv * vec2(asp, 1.0);
	vec3 parts = vec3(0.0);
	for (int i = 0; i < 3; i++) {
		float fi = float(i);
		float sc = 13.0 + fi * 10.0;
		vec2 g = sp * sc + vec2(-t * (0.5 + fi * 0.35), -t * (0.35 + fi * 0.2)) * -1.0 + par * (1.5 + fi * 2.5);
		g.x += sin(g.y * 0.6 + t * 0.7 + fi) * 0.4;
		vec2 gid = floor(g);
		vec2 f = fract(g) - 0.5;
		vec2 o = hash22(gid + fi * 13.1) - 0.5;
		float h = hash12(gid + 7.0 + fi * 3.3);
		float d = length(f - o * 0.7);
		float s = 0.03 + 0.035 * h;
		float m = smoothstep(s, s * 0.25, d) * step(0.6, h);
		parts += vec3(0.78, 0.7, 0.64) * m * (0.22 + 0.2 * fi) * (1.0 + clight * 2.0);
	}
	for (int i = 0; i < 2; i++) {
		float fi = float(i);
		float sc = 8.0 + fi * 7.0;
		vec2 g = sp * sc + vec2(-t * (0.25 + fi * 0.2), t * (0.9 + fi * 0.5)) + par * (2.0 + fi * 3.0);
		g.x += sin(g.y * 0.9 + t * 1.3 + fi * 2.0) * 0.35;
		vec2 gid = floor(g);
		vec2 f = fract(g) - 0.5;
		vec2 o = hash22(gid + 31.0 + fi * 5.7) - 0.5;
		float h = hash12(gid + 19.0 + fi);
		float d = length(f - o * 0.6);
		float s = 0.035 + 0.03 * h;
		float fl = 0.55 + 0.45 * sin(t * (6.0 + h * 9.0) + h * 40.0);
		float m = (smoothstep(s, 0.0, d) + exp(-d * d / (s * s * 9.0)) * 0.35) * step(0.84, h) * fl;
		parts += vec3(1.0, 0.5, 0.12) * m * (0.75 + fi * 0.3) * (0.4 + 0.6 * smoothstep(0.1, 0.9, uv.y)) * (1.0 + clight * 1.5);
	}
	col += parts;

	// ---------------- grade ----------------
	// dust-olive and amber, like the world outside the menus: warm oranges swing toward
	// khaki and amber and the shadows toward olive-brown; greens (the toxic accents:
	// the blast collar, lit windows) are left alone
	{
		float warm = clamp((col.r - col.g) / max(col.r, 0.02) * 2.2, 0.0, 1.0) * olive;
		vec3 g = vec3(col.r * 0.85 + col.g * 0.15, col.r * 0.45 + col.g * 0.6, col.r * 0.05 + col.g * 0.1 + col.b * 0.85);
		float lum = dot(g, vec3(0.299, 0.587, 0.114));
		g = mix(g, lum * vec3(0.95, 1.0, 0.72), 0.35);
		col = mix(col, g, warm);
	}
	col += vec3(0.85, 0.85, 1.0) * flash * 0.05;
	// scrim behind the menu column for legibility
	col *= mix(scrim_l, 1.0, smoothstep(0.02, 0.52, uv.x)) * mix(scrim_r, 1.0, smoothstep(0.98, 0.5, uv.x));
	float vig = smoothstep(1.3, 0.3, length((uv - vec2(0.55, 0.45)) * vec2(asp * 0.75, 1.0)));
	col *= mix(0.3, 1.0, vig);
	col = col / (1.0 + col * 0.22) * 1.18;
	col = mix(vec3(dot(col, vec3(0.299, 0.587, 0.114))), col, 1.08);
	col += (hash12(fpx + fract(t * 7.0) * 311.0) - 0.5) * 0.045;
	col *= 0.975 + 0.025 * sin(fpx.y * 3.14159);
	col = mix(col, vec3(1.0, 0.97, 0.9), clamp(blast, 0.0, 1.0));
	COLOR = vec4(col, 1.0);
}
"""
	return _sh_sky

static func plate_shader() -> Shader:
	if _sh_plate:
		return _sh_plate
	_sh_plate = Shader.new()
	_sh_plate.code = "shader_type canvas_item;\n" + _NOISE + """
uniform vec2 sz = vec2(700.0, 330.0);
uniform vec2 cur = vec2(-999.0);
uniform float top = 86.0;
uniform float hot = 0.0;

float link_mask(vec2 p, float xc, float y1) {
	if (p.y > y1) return 0.0;
	float k = floor(p.y / 16.0);
	float f = fract(p.y / 16.0);
	vec2 lp = vec2(p.x - xc, (f - 0.5) * 16.0);
	float m;
	if (mod(k, 2.0) < 0.5) {
		float e = length(lp / vec2(6.5, 9.0));
		m = smoothstep(0.32, 0.18, abs(e - 0.72));
	} else {
		m = smoothstep(2.8, 1.6, abs(lp.x)) * step(abs(lp.y), 9.5);
	}
	return m;
}

void fragment() {
	vec2 p = UV * sz;
	vec2 lo = vec2(12.0, top);
	vec2 hi = sz - vec2(12.0, 14.0);
	vec2 c = (lo + hi) * 0.5;
	vec2 hs = (hi - lo) * 0.5;
	vec2 lp = p - c;
	float d = sdBox(lp, hs);
	d = max(d, (abs(lp.x) + abs(lp.y) - (hs.x + hs.y - 30.0)) * 0.7071);
	d += (vnoise(p * 0.11) - 0.5) * 3.5 + (vnoise(p * 0.45) - 0.5) * 1.2;
	float holes = 1e3;
	for (int i = 0; i < 6; i++) {
		vec2 hp = lo + vec2(30.0, 20.0) + hash22(vec2(float(i) * 1.7, 3.7)) * (hi - lo - vec2(60.0, 40.0));
		float r = 2.5 + hash12(vec2(float(i), 9.1)) * 3.5;
		holes = min(holes, length(p - hp) - r);
	}
	float plate = smoothstep(1.0, -1.0, d) * smoothstep(-0.8, 0.8, holes);
	float shadow = smoothstep(7.0, -5.0, sdBox(p - c - vec2(4.0, 6.0), hs)) * 0.55;

	float pw = (hi.x - lo.x) / 3.0;
	float pid = clamp(floor((p.x - lo.x) / pw), 0.0, 2.0);
	vec3 paint = pid < 0.5 ? vec3(0.17, 0.15, 0.12) : (pid < 1.5 ? vec3(0.2, 0.18, 0.11) : vec3(0.14, 0.135, 0.13));
	float br = vnoise(vec2(p.x * 0.02 + pid * 7.0, p.y * 0.7));
	vec3 col = paint * (0.75 + 0.45 * br);
	float rn = fbm(p * 0.018 + pid * 4.3);
	float drip = vnoise(vec2(p.x * 0.09, p.y * 0.006 - pid));
	float rust = smoothstep(0.5, 0.74, rn + drip * 0.22 + smoothstep(-34.0, 0.0, d) * 0.18);
	vec3 rc = mix(vec3(0.26, 0.09, 0.035), vec3(0.62, 0.27, 0.08), fbm3(p * 0.07));
	col = mix(col, rc, rust);
	col *= 0.88 + 0.24 * vnoise(p * 0.9);
	float scratch = step(0.94, vnoise(vec2(p.x * 0.25 + p.y * 0.6, p.y * 0.04 - p.x * 0.01)));
	col += scratch * 0.07 * (1.0 - rust);

	// welded seams
	for (int i = 1; i < 3; i++) {
		float sxp = lo.x + pw * float(i) + (vnoise(vec2(p.y * 0.05, float(i))) - 0.5) * 4.0;
		float sd = abs(p.x - sxp);
		float bead = 0.5 + 0.5 * sin(p.y * 1.4 + vnoise(vec2(p.y * 0.3, float(i))) * 5.0);
		col *= 1.0 - 0.55 * smoothstep(2.0, 0.0, abs(sd - 5.0));
		col = mix(col, vec3(0.34, 0.29, 0.24) * (0.55 + 0.6 * bead), smoothstep(4.0, 1.5, sd));
		col += vec3(0.6, 0.3, 0.12) * smoothstep(9.0, 4.0, sd) * 0.08;
	}

	// hazard band along the bottom
	float hb = smoothstep(hi.y - 36.0, hi.y - 35.0, p.y) * step(p.y, hi.y - 9.0);
	float stripe = step(0.5, fract((p.x + p.y) / 30.0));
	vec3 hz = mix(vec3(0.045, 0.035, 0.03), vec3(0.88, 0.62, 0.12), stripe) * (0.7 + 0.35 * br);
	float worn = smoothstep(0.45, 0.72, fbm3(p * 0.045 + 7.0));
	col = mix(col, hz, hb * (1.0 - worn) * 0.95);

	// bolts
	for (int i = 0; i < 4; i++) {
		for (int j = 0; j < 2; j++) {
			float bx = i == 0 ? lo.x + 34.0 : (i == 3 ? hi.x - 34.0 : lo.x + pw * float(i) + (i == 1 ? -16.0 : 16.0));
			float by = j == 0 ? lo.y + 18.0 : hi.y - 50.0;
			vec2 bp = vec2(bx, by);
			vec2 dv = p - bp;
			float r = length(dv);
			col = mix(col, col * 0.5, smoothstep(9.5, 6.0, r));
			col = mix(col, mix(vec3(0.42, 0.25, 0.12), vec3(0.85, 0.7, 0.55), clamp(0.5 + dot(dv / 6.0, vec2(0.6, -0.7)), 0.0, 1.0)) * 0.7, smoothstep(6.0, 5.0, r));
			col = mix(col, rc * 0.8, exp(-abs(dv.x) / 2.2) * step(0.0, dv.y) * exp(-dv.y / 36.0) * step(7.0, r) * 0.7);
		}
	}

	// bevel and rim light from the blast (upper right)
	vec2 n = normalize(lp / hs + 1e-4);
	float rim = smoothstep(-7.0, -1.0, d);
	float lit = clamp(dot(n, normalize(vec2(1.0, -0.55))), 0.0, 1.0);
	col += vec3(1.0, 0.5, 0.15) * rim * (0.1 + 0.65 * lit);
	col *= 1.0 - 0.5 * rim * (1.0 - lit);
	col += vec3(1.0, 0.55, 0.2) * smoothstep(2.5, 0.0, holes) * 0.7;
	col += vec3(0.95, 0.42, 0.1) * smoothstep(0.0, 1.0, (p.x - lo.x) / (hi.x - lo.x)) * 0.07 * (1.0 + hot);
	float cl = exp(-length(p - cur) / 170.0);
	col += vec3(1.0, 0.72, 0.42) * cl * 0.2 * (0.4 + br);

	// chains up out of frame
	float ch = max(link_mask(p, lo.x + 92.0, lo.y + 12.0), link_mask(p, hi.x - 92.0, lo.y + 12.0));
	float chx = min(abs(p.x - lo.x - 92.0), abs(p.x - hi.x + 92.0));
	vec3 chc = vec3(0.2, 0.16, 0.13) * (0.7 + 0.5 * smoothstep(6.0, 0.0, chx)) + vec3(0.9, 0.45, 0.15) * 0.12;

	vec3 outc = mix(chc, col, plate);
	float a = max(plate, ch);
	outc = mix(vec3(0.0), outc, a / max(a + shadow * (1.0 - a), 1e-4));
	COLOR = vec4(outc, max(a, shadow));
}
"""
	return _sh_plate

static func slab_shader() -> Shader:
	if _sh_slab:
		return _sh_slab
	_sh_slab = Shader.new()
	_sh_slab.code = "shader_type canvas_item;\n" + _NOISE + """
uniform vec2 sz = vec2(508.0, 92.0);
uniform float hover = 0.0;
uniform float press = 0.0;
uniform float sweep = 0.0;
uniform float primary = 0.0;
uniform float seed = 0.0;
uniform float haz0 = 22.0;
uniform float haz1 = 46.0;
uniform float lamp_en = 1.0;
uniform float chosen = 0.0;       // the picked slab of a toggle group (steady marks, no motion)
const float M = 14.0;
const float SKEW = 0.22;

void fragment() {
	float t = TIME;
	vec2 p = UV * sz;
	vec2 hs = (sz - vec2(M * 2.0)) * 0.5;
	vec2 lp = p - sz * 0.5;
	lp.x += lp.y * SKEW;
	float hx = hs.x - hs.y * SKEW;
	float d = sdBox(lp, vec2(hx, hs.y));
	// clipped top-right corner
	float chamf = min(16.0, hs.y * 0.5);
	d = max(d, (lp.x - (hx - chamf)) + (-lp.y - (hs.y - chamf)));
	d += (vnoise(p * 0.3 + seed * 50.0) - 0.5) * 1.2;
	float body = smoothstep(1.0, -1.0, d);
	float sdw = smoothstep(7.0, -3.0, sdBox(lp - vec2(4.0, 5.0), vec2(hx, hs.y)));

	vec2 np = p + seed * 137.0;
	float brushed = vnoise(vec2(np.x * 0.025, np.y * 0.7));
	float rust = smoothstep(0.52, 0.78, fbm(np * 0.03) + smoothstep(-10.0, 0.0, d) * 0.15);
	vec3 steel = vec3(0.135, 0.125, 0.115) * (0.78 + 0.45 * brushed);
	vec3 rustc = mix(vec3(0.3, 0.11, 0.04), vec3(0.55, 0.24, 0.08), fbm3(np * 0.09));
	vec3 col = mix(steel, rustc, rust * 0.8);
	col *= 0.88 + 0.22 * vnoise(np * 0.7);
	col = mix(col, col * vec3(1.35, 1.12, 0.92) + vec3(0.07, 0.035, 0.0), hover);

	float ty = (lp.y + hs.y) / (2.0 * hs.y);
	col *= 1.0 + 0.3 * smoothstep(0.14, 0.0, ty) - 0.4 * smoothstep(0.78, 1.0, ty);

	// hazard block, grows with hover and crawls
	float lx = lp.x + hx;
	float hw = haz0 + haz1 * hover;
	float hz_on = step(0.5, hw);
	float haz = smoothstep(hw + 0.8, hw - 0.8, lx) * hz_on;
	float stripe = smoothstep(0.47, 0.53, fract((lp.x - lp.y) / 18.0 + t * 0.9 * hover));
	vec3 yel = mix(vec3(0.8, 0.56, 0.1), vec3(1.0, 0.72, 0.12), max(primary, hover));
	vec3 hazc = mix(vec3(0.05, 0.04, 0.03), yel, stripe) * (0.7 + 0.35 * brushed);
	float worn = smoothstep(0.55, 0.78, fbm3(np * 0.06 + 3.0));
	col = mix(col, hazc, haz * (1.0 - worn * 0.7));
	col *= 1.0 - 0.65 * smoothstep(3.5, 0.5, abs(lx - hw - 2.5)) * body * hz_on;

	// glowing indicator line along the bottom, runs out on hover
	float barlen = 14.0 + (2.0 * hx - hw - 70.0) * hover;
	float bar = smoothstep(2.2, 1.0, abs(ty - 0.86) * 2.0 * hs.y) * step(hw + 10.0, lx) * smoothstep(hw + 10.0 + barlen, hw + 8.0 + barlen, lx);
	vec3 tox = vec3(0.55, 1.0, 0.22);
	col += tox * bar * (0.35 + 0.9 * hover + primary * 0.3) * lamp_en;
	// chosen: a steady toxic underline the whole length and a lit notch in the clipped corner
	float uline = smoothstep(2.0, 0.8, abs(ty - 0.87) * 2.0 * hs.y) * step(hw + 8.0, lx) * step(lx, 2.0 * hx - chamf - 6.0);
	col = mix(col, tox * 1.15, uline * chosen * 0.9);
	float notch = smoothstep(1.0, -1.0, (lp.x - (hx - chamf - 4.0)) + (-lp.y - (hs.y - chamf - 4.0)) - 4.0) * smoothstep(-1.0, 1.0, (lp.x - (hx - chamf - 4.0)) + (-lp.y - (hs.y - chamf - 4.0)) + 4.0);
	col = mix(col, tox * 1.2, notch * chosen * body);

	// lamp
	vec2 lamp_p = lp - vec2(hx - 30.0, 0.0);
	float lr = length(lamp_p);
	float lamp_on = max(max(hover, chosen), primary * (0.45 + 0.35 * sin(t * 3.2)));
	col = mix(col, vec3(0.32, 0.27, 0.22) * (0.7 + 0.5 * clamp(-lamp_p.y / 9.0, 0.0, 1.0)), smoothstep(9.5, 8.5, lr) * lamp_en);
	vec3 lampc = mix(vec3(0.08, 0.11, 0.04), vec3(0.75, 1.0, 0.45), lamp_on);
	col = mix(col, lampc, smoothstep(6.5, 5.5, lr) * lamp_en);
	col += vec3(1.0) * smoothstep(2.5, 0.0, length(lamp_p - vec2(-2.0, -2.5))) * 0.35 * (0.3 + lamp_on) * lamp_en;
	col += tox * exp(-lr / 11.0) * lamp_on * 0.45 * lamp_en;

	// rivets
	for (int i = 0; i < 2; i++) {
		vec2 rp = vec2(hw + 18.0 + float(i) * (2.0 * hx - hw - 70.0), 0.0);
		vec2 rv = vec2(lx, lp.y) - vec2(rp.x, -hs.y + 9.0);
		float rr = length(rv);
		col = mix(col, vec3(0.4, 0.33, 0.27) * (0.7 + 0.5 * clamp(-rv.y / 3.0, 0.0, 1.0)), smoothstep(3.2, 2.2, rr) * step(lx, 2.0 * hx - 46.0) * lamp_en);
	}

	// edge light + sweep shine + press flash
	float edge = smoothstep(-3.5, -0.8, d) * body;
	col += vec3(1.0, 0.55, 0.2) * edge * (0.12 + 0.6 * hover + 0.3 * primary);
	float swp = sweep * (2.0 * hx + 260.0) - 130.0;
	float shine = exp(-pow((lx + lp.y * 0.7 - swp) / 16.0, 2.0)) * (1.0 - sweep);
	col += vec3(1.0, 0.88, 0.65) * shine * 0.45 * body;
	col += vec3(1.0, 0.7, 0.32) * press * 0.55;
	float scr = step(0.975, vnoise(vec2(np.x * 0.4 + np.y * 1.7, np.y * 0.08)));
	col += scr * 0.1 * (1.0 - haz);

	// outer glow
	float outside = max(d, 0.0);
	vec3 gcol = mix(vec3(1.0, 0.5, 0.14), tox, 0.25);
	float glow = exp(-outside / 6.0) * smoothstep(13.0, 5.0, outside) * (hover * 0.85 + press * 0.6) * (1.0 - body);
	vec3 rgb = mix(gcol, col, body);
	float a = max(body, max(glow * 0.75, sdw * 0.5 * (1.0 - body)));
	rgb = mix(vec3(0.0), rgb, clamp((body + glow) / max(a, 1e-4), 0.0, 1.0));
	COLOR = vec4(rgb, a);
}
"""
	return _sh_slab

static func metal_shader() -> Shader:
	if _sh_metal:
		return _sh_metal
	_sh_metal = Shader.new()
	_sh_metal.code = "shader_type canvas_item;\n" + _NOISE + """
uniform float y0 = 100.0;
uniform float y1 = 200.0;
uniform float wid = 700.0;
varying vec2 lp;

void vertex() { lp = VERTEX; }

void fragment() {
	vec4 c = COLOR;
	float fill = smoothstep(0.3, 0.7, c.r);
	float g = clamp((lp.y - y0) / (y1 - y0), 0.0, 1.0);
	vec3 topc = vec3(1.0, 0.95, 0.7);
	vec3 midc = vec3(1.0, 0.58, 0.13);
	vec3 botc = vec3(0.58, 0.14, 0.04);
	vec3 m = g < 0.48 ? mix(topc, midc, g / 0.48) : mix(midc * 0.8, botc, (g - 0.48) / 0.52);
	m += vec3(1.0, 0.92, 0.7) * smoothstep(0.035, 0.0, abs(g - 0.5)) * 0.4;
	float br = vnoise(vec2(lp.x * 0.03, lp.y * 0.8));
	m *= 0.84 + 0.26 * br;
	float grime = smoothstep(0.6, 0.82, fbm(lp * 0.028));
	m = mix(m, vec3(0.32, 0.1, 0.035), grime * 0.6);
	float s = step(0.93, vnoise(vec2(lp.x * 0.3 + lp.y * 0.9, lp.y * 0.05 + lp.x * 0.02)));
	m += s * 0.16;
	float chip = smoothstep(0.76, 0.8, fbm(lp * 0.055 + 3.0));
	float gp = fract(TIME / 6.0) * 2.6 - 0.8;
	float glint = exp(-pow((lp.x / wid - gp + g * 0.18) * 16.0, 2.0));
	m += vec3(1.0, 0.95, 0.82) * glint * 0.7 * (1.0 - grime);
	vec3 outline = vec3(0.07, 0.035, 0.02) + vec3(0.25, 0.08, 0.02) * (1.0 - g) * (1.0 - fill);
	vec3 rgb = mix(outline, m, fill);
	float a = c.a * (1.0 - chip * fill * 0.9);
	COLOR = vec4(rgb, a);
}
"""
	return _sh_metal

# Big menu plate, same scrapyard steel as the title sign and the slab buttons but
# calmer in the middle so text sits on it: welded sub-panels in mismatched paint,
# rust creeping in from the edges and bleeding under the bolts, a hand-cut outline
# with two clipped corners, a recessed header band with a toxic indicator line,
# an optional worn hazard strip, bevel and drop shadow. Drawn through the owner's
# own StyleBoxFlat (see UIKit.plate), so VERTEX is in the control's local pixels.
static func menu_shader() -> Shader:
	if _sh_menu:
		return _sh_menu
	_sh_menu = Shader.new()
	_sh_menu.code = "shader_type canvas_item;\n" + _NOISE + """
uniform vec2 sz = vec2(800.0, 600.0);
uniform float seed = 0.0;
uniform float head = 0.0;       // header band height in px (0 = none)
uniform float seams = 2.0;      // welded sub-panels across
uniform float hazard = 0.0;     // hazard strip height along the bottom (0 = none)
uniform float accent = 1.0;     // toxic line under the header
uniform float danger = 0.0;     // 0 steel .. 1 dried-blood plate
uniform float dim = 1.0;        // overall brightness
uniform vec4 seam_at = vec4(-1.0);  // x > 0: weld positions in px (menus put them in the column gaps)
varying vec2 lp;

void vertex() { lp = VERTEX; }

float seam_pos(int i, float pw) {
	if (seam_at.x > 0.0) {
		if (i == 1) return seam_at.x;
		if (i == 2) return seam_at.y;
		if (i == 3) return seam_at.z;
		return seam_at.w;
	}
	return pw * float(i);
}

void fragment() {
	vec2 p = lp;
	vec2 hs = sz * 0.5;
	vec2 q = p - hs;
	float d = sdBox(q, hs);
	float ch = min(20.0, min(hs.x, hs.y) * 0.5);
	d = max(d, (-q.x - q.y - (hs.x + hs.y - ch)) * 0.7071);
	d = max(d, (q.x + q.y - (hs.x + hs.y - ch)) * 0.7071);
	d += (vnoise(p * 0.16 + seed * 31.0) - 0.5) * 1.6 + (vnoise(p * 0.6 + seed) - 0.5) * 0.6;
	float plate = smoothstep(0.8, -0.8, d);
	float shadow = smoothstep(16.0, -8.0, sdBox(q - vec2(5.0, 9.0), hs)) * 0.62;

	vec2 np = p + seed * 211.0;
	float pw = sz.x / max(seams, 1.0);
	float pid = 0.0;
	for (int i = 1; i < 5; i++) {
		if (float(i) > seams - 0.5) break;
		pid += step(seam_pos(i, pw), p.x);
	}
	float ph = hash12(vec2(pid, seed * 7.0 + 1.3));
	// mismatched paint per welded panel: gunmetal, olive drab, blue-grey primer
	vec3 paint = ph < 0.34 ? vec3(0.112, 0.112, 0.106) : (ph < 0.67 ? vec3(0.122, 0.128, 0.098) : vec3(0.098, 0.106, 0.112));
	paint = mix(paint, vec3(0.17, 0.085, 0.07), danger);
	float br = vnoise(vec2(np.x * 0.018 + pid * 7.0, np.y * 0.65));
	vec3 col = paint * (0.8 + 0.38 * br);
	// big soft repaint blotches
	col *= 0.9 + 0.2 * smoothstep(0.42, 0.6, fbm3(np * 0.006 + 9.0));
	float edge_in = smoothstep(-70.0, 0.0, d);
	float rn = fbm(np * 0.016 + pid * 4.3);
	float drip = vnoise(vec2(np.x * 0.085, np.y * 0.006 - pid));
	float rust = smoothstep(0.64, 0.84, rn * 0.8 + drip * 0.2 + edge_in * 0.42);
	vec3 rc = mix(vec3(0.24, 0.085, 0.03), vec3(0.56, 0.25, 0.075), fbm3(np * 0.07));
	col = mix(col, rc, rust * (0.45 + 0.5 * edge_in));
	col *= 0.9 + 0.2 * vnoise(np * 0.85);
	float scratch = step(0.955, vnoise(vec2(np.x * 0.22 + np.y * 0.55, np.y * 0.035 - np.x * 0.012)));
	col += scratch * 0.055 * (1.0 - rust);

	// header band: recessed darker strip with a lip
	if (head > 0.5) {
		float inb = step(p.y, head);
		col = mix(col, col * 0.62 + vec3(0.004, 0.006, 0.004), inb);
		float lip = p.y - head;
		col *= 1.0 - 0.7 * smoothstep(2.2, 0.0, abs(lip));
		col += vec3(0.5, 0.48, 0.42) * smoothstep(1.4, 0.0, abs(lip - 2.6)) * 0.22;
		// toxic indicator line riding the lip, with a hot core at the left
		float tl = smoothstep(1.6, 0.2, abs(lip + 2.5)) * step(26.0, p.x) * step(p.x, sz.x - 26.0);
		float run = 0.55 + 0.45 * smoothstep(0.75, 0.0, p.x / sz.x);
		col = mix(col, vec3(0.55, 1.0, 0.24) * run, tl * accent * 0.9);
		col += vec3(0.45, 0.9, 0.2) * exp(-abs(lip + 2.5) / 7.0) * 0.07 * accent * step(p.y, head + 14.0);
	}

	// welded seams between sub-panels
	for (int i = 1; i < 5; i++) {
		if (float(i) > seams - 0.5) break;
		float sxp = seam_pos(i, pw) + (vnoise(vec2(p.y * 0.05, float(i) + seed)) - 0.5) * 4.0;
		float sd = abs(p.x - sxp);
		float bead = 0.5 + 0.5 * sin(p.y * 1.4 + vnoise(vec2(p.y * 0.3, float(i))) * 5.0);
		col *= 1.0 - 0.5 * smoothstep(2.0, 0.0, abs(sd - 5.0));
		col = mix(col, vec3(0.3, 0.27, 0.23) * (0.5 + 0.6 * bead), smoothstep(3.6, 1.4, sd));
		col = mix(col, rc * 0.75, smoothstep(13.0, 4.0, sd) * 0.22);
	}

	// worn hazard strip along the bottom
	if (hazard > 0.5) {
		float y0 = sz.y - 12.0 - hazard;
		float hb = step(y0, p.y) * step(p.y, y0 + hazard) * step(14.0, p.x) * step(p.x, sz.x - 26.0);
		float stripe = step(0.5, fract((p.x + p.y) / 26.0));
		vec3 hz = mix(vec3(0.045, 0.035, 0.03), vec3(0.86, 0.62, 0.12), stripe) * (0.7 + 0.35 * br);
		float worn = smoothstep(0.42, 0.7, fbm3(np * 0.045 + 7.0));
		col = mix(col, hz, hb * (1.0 - worn) * 0.95);
		col *= 1.0 - 0.5 * hb * smoothstep(2.0, 0.0, min(abs(p.y - y0), abs(p.y - y0 - hazard)));
	}

	// bolts: corners and both sides of every seam, top and bottom
	for (int i = 0; i < 12; i++) {
		float fi = float(i);
		float k = floor(fi * 0.5);                  // column index
		if (k > seams + 0.5) break;
		bool ends = k < 0.5 || k > seams - 0.5;
		if (ends && mod(fi, 2.0) > 0.5) continue;       // one bolt per outer corner, two per seam
		float bx = k < 0.5 ? 26.0 : (k > seams - 0.5 ? sz.x - 26.0 : seam_pos(int(k), pw) + (mod(fi, 2.0) < 0.5 ? -15.0 : 15.0));
		for (int j = 0; j < 2; j++) {
			float by = j == 0 ? (head > 0.5 ? head * 0.5 : 16.0) : sz.y - 16.0 - (hazard > 0.5 ? hazard + 8.0 : 0.0);
			vec2 dv = p - vec2(bx, by);
			float r = length(dv);
			col = mix(col, col * 0.45, smoothstep(8.5, 5.4, r));
			vec3 boltc = mix(vec3(0.2, 0.17, 0.14), vec3(0.62, 0.58, 0.5), clamp(0.5 + dot(dv / 5.0, vec2(-0.6, -0.7)), 0.0, 1.0));
			col = mix(col, boltc, smoothstep(5.2, 4.2, r));
			col *= 1.0 - 0.5 * smoothstep(1.2, 0.4, abs(dv.x + dv.y) * 0.7) * step(r, 3.4);     // slot
			col = mix(col, rc * 0.8, exp(-abs(dv.x) / 2.0) * step(0.0, dv.y) * exp(-dv.y / 30.0) * step(6.0, r) * 0.55);
		}
	}

	// bevel: cool key light from the upper left, shade lower right
	vec2 n = normalize(q / hs + 1e-4);
	float rim = smoothstep(-5.0, -0.8, d);
	float lit = clamp(dot(n, normalize(vec2(-0.7, -0.75))), 0.0, 1.0);
	col += vec3(0.62, 0.6, 0.52) * rim * (0.05 + 0.5 * lit);
	col *= 1.0 - 0.55 * rim * (1.0 - lit);
	col *= dim;
	col = mix(col, col * vec3(1.25, 0.7, 0.62), danger * 0.5);

	float a = max(plate, shadow);
	vec3 outc = mix(vec3(0.0), col, plate / max(a, 1e-4));
	COLOR = vec4(outc, a);
}
"""
	return _sh_menu

# Sprayed-on stencil paint: the glyphs keep their theme colour but noise chips
# flakes out of them (outline and shadow included), heavier toward the bottom.
static func paint_shader() -> Shader:
	if _sh_paint:
		return _sh_paint
	_sh_paint = Shader.new()
	_sh_paint.code = "shader_type canvas_item;\n" + _NOISE + """
uniform float wear = 0.5;
varying vec2 lp;

void vertex() { lp = VERTEX; }

void fragment() {
	vec4 c = COLOR;
	float n = fbm(lp * 0.085 + 3.0);
	float chip = smoothstep(0.7 - wear * 0.12, 0.76 - wear * 0.12, n);
	float speck = step(0.93 - wear * 0.08, vnoise(lp * 1.3));
	float streak = step(0.965, vnoise(vec2(lp.x * 0.5 + lp.y * 0.9, lp.y * 0.06)));
	float keep = (1.0 - chip * 0.8) * (1.0 - speck * 0.45) * (1.0 - streak * 0.6);
	float fill = smoothstep(0.25, 0.4, max(c.r, max(c.g, c.b)));
	c.rgb *= 0.9 + 0.2 * vnoise(vec2(lp.x * 0.05, lp.y * 0.9));
	// where the paint flaked off, the dark undercoat shows instead of a hole
	vec3 under = c.rgb * 0.22;
	COLOR = vec4(mix(c.rgb, mix(under, c.rgb, keep), fill), c.a);
}
"""
	return _sh_paint
