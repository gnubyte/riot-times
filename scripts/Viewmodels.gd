class_name Viewmodels
extends RefCounted
# Procedural first-person weapons, built from scrap.
#
# Every gun is assembled from real silhouettes rather than boxes: side profiles
# extruded with chamfers (plate), turned parts (lathe), swept wire/cord (tube),
# plus a surface shader that paints grain, rust, grime, scratches and bare-metal
# edge wear with no textures. Chamfers carry a vertex-colour mask so every edge
# catches a worn highlight.
#
# Rig contract (animated by ViewRig):
#   Gun            body; everything below hangs off it
#   Gun/Muzzle     barrel tip            Gun/Sight   point that sits on the screen centre in ADS
#   Gun/Eject      ejection port         Gun/Mag     the magazine (or shell / speedloader / belt box)
#   Gun/RH, Gun/LH trigger hand, support hand (each with an Arm child aimed at the elbow)
#   Gun/MagGrip    where LH holds the magazine      Gun/RackGrip  where a hand works the action
#   Gun/Slide|Bolt|Pump|Cover|Drum|Arrow|Dangle*  optional moving parts
# Root metas: hip, ads_dist, reload ("mag"|"shell"|"revolver"|"belt"|"bow"), cycle (node name),
#   cycle_dz, rack_hand ("L"|"R").
# Built at real-world scale; ViewRig scales the rig toward the eye so it never clips,
# and the shader gives it its own field of view so it never stretches.

const VM_FOV := 56.0
const VM_LAYER := 1 << 19         # render layer 20: only the viewmodel fill light touches it
const C_FLAT := Color(1, 1, 1)
const C_EDGE := Color(0, 1, 1)
const C_CAV := Color(1, 0, 1)

# surface kinds understood by the weapon shader
const K_METAL := 0
const K_POLY := 1
const K_WOOD := 2
const K_CLOTH := 3
const K_TAPE := 4
const K_LEATHER := 5
const K_SKIN := 6

static var _mats := {}
static var _meshes := {}
static var _proto := {}           # finished, merged models keyed by look; build() hands out duplicates
static var _shader: Shader = null
static var _glow_shader: Shader = null
static var _glass_shader: Shader = null
static var fov_on := true          # GunDump turns this off for orthographic sheets

const _VM_VERT := """
uniform float vm_fov = 56.0;
uniform float vm_depth = 0.6;
void vm_project(inout mat4 proj, in mat4 mv, in vec3 v, in vec2 vp, inout vec4 pos) {
	// POSITION must always be written once a shader touches it
	if (vm_fov > 1.0) {
		float f = 1.0 / tan(radians(vm_fov) * 0.5);
		proj[0][0] = f * vp.y / vp.x;
		proj[1][1] = sign(proj[1][1]) * f;
		pos = proj * mv * vec4(v, 1.0);
		// own near plane (the rig sits a hand's width from the eye), then pull depth toward the camera
		pos.z = mix(pos.z * 0.15, pos.w, vm_depth);
	} else {
		pos = proj * mv * vec4(v, 1.0);
	}
}
"""

const _SURF_CODE := """
shader_type spatial;
render_mode cull_back;
uniform vec3 base_col : source_color = vec3(0.12, 0.12, 0.13);
uniform vec3 wear_col : source_color = vec3(0.6, 0.58, 0.54);
uniform vec3 rust_col : source_color = vec3(0.21, 0.09, 0.036);
uniform float metal = 0.85;
uniform float rough = 0.5;
uniform float wear = 1.0;
uniform float rust = 0.25;
uniform float grime = 0.4;
uniform float freq = 55.0;
uniform float bump = 1.0;
uniform float glow = 0.0;
uniform float fill = 0.025;
uniform int kind = 0;
%s
varying vec3 lp;
varying vec3 ln;
varying float ws;

float h31(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.71, 0.113, 0.419));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}
float vn(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h31(i), h31(i + vec3(1, 0, 0)), f.x), mix(h31(i + vec3(0, 1, 0)), h31(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(h31(i + vec3(0, 0, 1)), h31(i + vec3(1, 0, 1)), f.x), mix(h31(i + vec3(0, 1, 1)), h31(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
float fbm(vec3 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 4; i++) {
		s += a * vn(p);
		p = p * 2.03 + vec3(1.7, 9.2, 3.1);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	lp = VERTEX;
	ln = NORMAL;
	ws = length(MODEL_MATRIX[0].xyz);
	vm_project(PROJECTION_MATRIX, MODELVIEW_MATRIX, VERTEX, VIEWPORT_SIZE, POSITION);
}

void fragment() {
	vec3 p = lp * freq;
	float edge = clamp(1.0 - COLOR.r, 0.0, 1.0);
	float cav = clamp(1.0 - COLOR.g, 0.0, 1.0);
	float n_lo = fbm(p * 0.33);
	float n_md = fbm(p);
	float n_hi = vn(p * 6.0);
	vec3 alb = base_col;
	float m = metal;
	float r = rough;
	float hgt = 0.0;
	float spc = 0.5;
	vec3 an = abs(ln);
	vec2 uv = an.x > an.y && an.x > an.z ? lp.zy : (an.y > an.z ? lp.xz : lp.xy);

	// worn edges favour the top and outside corners (hands and holsters rub there), not the undersides
	float up = mix(0.25, 1.0, smoothstep(-0.55, 0.6, ln.y));
	if (kind == 0) {
		// steel: blotchy finish, handling polish, scratches, rust in seams and runs, chipped edges
		alb *= 0.82 + 0.36 * n_md;
		float pol = smoothstep(0.55, 0.8, n_lo) * wear;
		alb = mix(alb, wear_col * 0.7, pol * 0.3);
		r = mix(r, r * 0.6, pol * 0.6);
		float sc = vn(vec3(p.x * 7.0 + n_md * 3.0, p.y * 7.0 + n_lo * 2.0, p.z * 0.45));
		sc = smoothstep(0.84, 0.9, sc) * wear * smoothstep(0.4, 0.7, n_lo);
		alb = mix(alb, wear_col, sc * 0.3);
		r = mix(r, 0.28, sc * 0.5);
		// rust gathers in cavities and on undersides and runs down in streaks
		float run = fbm(vec3(p.x * 1.4, p.y * 0.3, p.z * 1.4) + vec3(n_lo * 0.6));
		float under = 1.0 - smoothstep(-0.8, 0.2, ln.y);
		float rm = smoothstep(1.04 - rust * 0.85, 1.18 - rust * 0.85, run * 0.66 + n_lo * 0.42 + cav * 0.6 + under * 0.24);
		vec3 rc = rust_col * mix(0.55, 1.5, n_hi) * mix(0.8, 1.25, n_lo);
		alb = mix(alb, rc, rm);
		m = mix(m, 0.05, rm);
		r = mix(r, 0.96, rm);
		hgt += rm * (n_hi - 0.3) * 0.9 + n_hi * 0.12;
		// bare metal shows only where an edge is exposed, in chips rather than an outline
		float chip = smoothstep(0.4, 0.52, n_hi);
		float e = clamp(edge * wear * up * chip * smoothstep(0.5, 0.72, n_md * 0.55 + n_lo * 0.6), 0.0, 1.0) * (1.0 - rm * 0.8);
		alb = mix(alb, wear_col * (0.8 + 0.3 * n_hi), e * 0.7);
		m = mix(m, 1.0, e * step(0.3, metal));
		r = mix(r, 0.34, e);
	} else if (kind == 1) {
		// polymer / bakelite: stipple, swirls, pale scuffs on exposed edges
		float sw = fbm(vec3(p.x * 0.6, p.y * 0.6, p.z * 0.25) + n_lo * 2.0);
		alb *= 0.78 + 0.5 * sw;
		hgt += n_hi * 0.5;
		float scf = smoothstep(0.62, 0.8, n_md) * wear;
		alb = mix(alb, wear_col, scf * 0.25);
		r = mix(r, 0.95, scf * 0.5);
		float e = clamp(edge * wear * up * smoothstep(0.44, 0.7, n_md * 0.55 + n_lo * 0.6), 0.0, 1.0);
		alb = mix(alb, wear_col, e * 0.5);
		r = mix(r, 0.8, e);
		m = 0.0;
	} else if (kind == 2) {
		// wood: long grain, dark pores, oil-black handling, raw splintered edges
		// growth rings round a virtual log axis running along the part (z), only gently warped by
		// noise: long straight grain lines on every face instead of noise-contour swirls
		vec3 q = vec3(p.x * 2.4, p.y * 2.4, p.z * 0.2);
		float g = fbm(q + n_lo * 1.6);
		float rd = length(p.xy * 1.1 + vec2(31.0, 17.0)) + g * 2.2 + sin(p.z * 0.35) * 0.4;
		float rings = 0.5 + 0.5 * sin(rd * 9.0);
		rings = mix(0.5, rings, clamp(1.0 - fwidth(rd * 9.0) * 0.2, 0.0, 1.0));
		float pore = smoothstep(0.72, 0.9, vn(vec3(p.x * 9.0, p.y * 9.0, p.z * 0.7)));
		alb = base_col * mix(0.68, 1.06, smoothstep(0.25, 0.75, g)) * mix(0.74, 1.0, rings) * (1.0 - pore * 0.3);
		hgt += rings * 0.14 - pore * 0.35;
		// oiled and handled: a soft, even sheen, never glossy
		r = max(rough * mix(0.94, 1.04, rings), 0.62);
		spc = 0.32;
		float e = clamp(edge * wear * smoothstep(0.36, 0.66, n_md * 0.55 + n_lo * 0.6), 0.0, 1.0);
		alb = mix(alb, wear_col, e * 0.55);
		r = mix(r, 0.95, e);
		float dent = smoothstep(0.7, 0.78, n_md) * wear;
		alb *= 1.0 - dent * 0.35;
		m = 0.0;
	} else if (kind == 3) {
		// cloth: coarse weave, frayed fuzz, stains
		float wv = sin(uv.x * 1500.0) * sin(uv.y * 1500.0);
		float th = 0.5 + 0.5 * sin(uv.x * 1500.0 + sin(uv.y * 380.0) * 0.8);
		float aa = clamp(1.0 - fwidth(uv.x * 1500.0) * 0.45, 0.0, 1.0);
		wv *= aa;
		th = mix(0.5, th, aa);
		alb *= 0.74 + 0.12 * wv + 0.1 * th + 0.3 * n_md;
		float st = smoothstep(0.5, 0.75, n_lo);
		alb = mix(alb, alb * vec3(0.5, 0.42, 0.34), st * grime);
		hgt += wv * 0.5 + n_hi * 0.2;
		r = 1.0;
		m = 0.0;
		alb = mix(alb, wear_col, edge * 0.35 * wear);
	} else if (kind == 4) {
		// tape / rubber: wrinkles across the wrap, lifted grubby edges
		float wr = sin(uv.x * 900.0 + n_md * 9.0) * 0.5 + 0.5;
		alb *= 0.8 + 0.25 * n_md + 0.1 * wr;
		hgt += wr * 0.25 + n_hi * 0.15;
		r = rough * mix(0.85, 1.1, n_hi);
		alb = mix(alb, wear_col, edge * 0.4 * wear);
		m = metal;
	} else if (kind == 5) {
		// leather: soft creases running across the fingers and palm, pebble grain, shiny handling wear
		float cr = fbm(vec3(p.x * 3.0, p.y * 0.6, p.z * 3.0) + vec3(n_lo * 0.8));
		float crease = smoothstep(0.55, 0.75, cr);
		alb *= 0.84 + 0.26 * n_md - crease * 0.07;
		hgt += -crease * 0.55 + vn(p * 10.0) * 0.3 + n_hi * 0.1;
		r = mix(rough, rough * 0.6, smoothstep(0.5, 0.8, n_lo));
		alb = mix(alb, wear_col, edge * 0.6 * wear);
		m = 0.0;
	} else {
		// skin: mottled, grimy, slightly oily
		alb *= 0.88 + 0.2 * n_md;
		alb = mix(alb, alb * vec3(1.05, 0.9, 0.86), smoothstep(0.45, 0.8, n_lo) * 0.5);
		hgt += n_hi * 0.2;
		r = rough * mix(0.85, 1.05, n_hi);
		m = 0.0;
	}

	// grime gathers in cavities, on undersides and in low-frequency patches
	float gr = grime * (0.25 + 0.75 * n_lo) * (0.35 + cav * 0.9 + smoothstep(0.1, -0.9, ln.y) * 0.5);
	gr = clamp(gr, 0.0, 1.0);
	alb *= 1.0 - gr * 0.62;
	r = mix(r, 0.94, gr * 0.6);
	m *= 1.0 - gr * 0.5;
	// handling leaves roughness uneven everywhere; fine wasteland dust settles on upward faces of
	// hard parts and dulls them (not on skin or cloth)
	r *= mix(0.86, 1.12, n_md);
	if (kind <= 1 || kind == 4) {
		float dust = smoothstep(0.2, 0.95, ln.y) * smoothstep(0.35, 0.75, n_lo + n_hi * 0.15) * grime * (1.0 - edge * 0.7);
		alb = mix(alb, vec3(0.3, 0.26, 0.2), dust * 0.24);
		r = mix(r, 0.95, dust * 0.5);
		m *= 1.0 - dust * 0.6;
	}

	// derivative bump from the procedural height
	float hm = hgt * 0.00035 * bump * ws;
	vec3 dpx = dFdx(VERTEX);
	vec3 dpy = dFdy(VERTEX);
	vec3 r1 = cross(dpy, NORMAL);
	vec3 r2 = cross(NORMAL, dpx);
	float det = dot(dpx, r1);
	vec3 sg = sign(det) * (dFdx(hm) * r1 + dFdy(hm) * r2);
	NORMAL = normalize(abs(det) * NORMAL - sg);

	ALBEDO = alb;
	METALLIC = clamp(m, 0.0, 1.0);
	ROUGHNESS = clamp(r, 0.04, 1.0);
	SPECULAR = spc;
	// a small self-fill floor; bare metal has no diffuse to catch a dim light, so after dark it
	// would only show what the black sky reflects: give it a little more
	EMISSION = alb * fill * (1.0 + 1.6 * METALLIC) + base_col * glow;
}
"""

const _GLOW_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;
uniform vec4 col : source_color = vec4(1.0, 0.3, 0.15, 1.0);
uniform float energy = 4.0;
uniform sampler2D tex : source_color, hint_default_white;
%s
void vertex() {
	vm_project(PROJECTION_MATRIX, MODELVIEW_MATRIX, VERTEX, VIEWPORT_SIZE, POSITION);
}
void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = col.rgb * t.rgb * energy;
	ALPHA = col.a * t.a;
}
"""

const _TRAIL_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;
uniform vec4 col : source_color = vec4(0.9, 0.85, 0.75, 1.0);
%s
void vertex() {
	vm_project(PROJECTION_MATRIX, MODELVIEW_MATRIX, VERTEX, VIEWPORT_SIZE, POSITION);
}
void fragment() {
	// soft across the blade (UV.y), fading with age (COLOR.a)
	float across = 1.0 - abs(UV.y * 2.0 - 1.0);
	ALBEDO = col.rgb;
	ALPHA = col.a * COLOR.a * smoothstep(0.0, 0.6, across);
}
"""

static var _trail_shader: Shader = null
static func trail_mat() -> ShaderMaterial:
	var k := "trail_%d" % int(fov_on)
	if _mats.has(k):
		return _mats[k]
	if _trail_shader == null:
		_trail_shader = Shader.new()
		_trail_shader.code = _TRAIL_CODE % _VM_VERT
	var m := ShaderMaterial.new()
	m.shader = _trail_shader
	m.set_shader_parameter("vm_fov", _fov())
	_mats[k] = m
	return m

const _GLASS_CODE := """
shader_type spatial;
render_mode cull_disabled, depth_draw_never, specular_schlick_ggx;
uniform vec4 tint : source_color = vec4(0.1, 0.2, 0.25, 0.4);
uniform float dirt = 0.5;
%s
varying vec3 lp;
float h21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}
void vertex() {
	lp = VERTEX;
	vm_project(PROJECTION_MATRIX, MODELVIEW_MATRIX, VERTEX, VIEWPORT_SIZE, POSITION);
}
void fragment() {
	vec2 q = lp.xy * 900.0;
	float sp = step(0.985, h21(floor(q)));
	float smear = smoothstep(0.2, 0.9, sin(lp.x * 240.0 + lp.y * 170.0) * 0.5 + 0.5);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = tint.rgb + vec3(0.35, 0.33, 0.28) * (sp + smear * 0.12) * dirt;
	ALPHA = clamp(tint.a + fres * 0.5 + (sp * 0.5 + smear * 0.1) * dirt, 0.0, 1.0);
	METALLIC = 0.6;
	ROUGHNESS = 0.06;
}
"""

# ---------------- materials ----------------
# Plain StandardMaterial (world props, shell casings, thrown items in flight).
static func mat(key: String, col: Color, metal := 0.5, rough := 0.5, emit := 0.0) -> StandardMaterial3D:
	var k := "%s_%s_%.2f_%.2f_%.2f" % [key, col.to_html(), metal, rough, emit]
	if _mats.has(k):
		return _mats[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metal
	m.roughness = rough
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emit
	_mats[k] = m
	return m

static func _fov() -> float:
	return VM_FOV if fov_on else 0.0

# Weapon surface material. o: wear_col, rust_col, metal, rough, wear, rust, grime, freq, bump, glow
static func gm(key: String, kind: int, base: Color, o := {}) -> ShaderMaterial:
	var k := "gm_%s_%d" % [key, int(fov_on)]
	if _mats.has(k):
		return _mats[k]
	if _shader == null:
		_shader = Shader.new()
		_shader.code = _SURF_CODE % _VM_VERT
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("base_col", base)
	m.set_shader_parameter("vm_fov", _fov())
	for p in o:
		m.set_shader_parameter(p, o[p])
	_mats[k] = m
	return m

static func glow(col: Color, energy := 4.0, tex: Texture2D = null) -> ShaderMaterial:
	var k := "glow_%s_%.1f_%d_%d" % [col.to_html(), energy, tex.get_instance_id() if tex != null else 0, int(fov_on)]
	if _mats.has(k):
		return _mats[k]
	if _glow_shader == null:
		_glow_shader = Shader.new()
		_glow_shader.code = _GLOW_CODE % _VM_VERT
	var m := ShaderMaterial.new()
	m.shader = _glow_shader
	m.set_shader_parameter("col", col)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("vm_fov", _fov())
	if tex != null:
		m.set_shader_parameter("tex", tex)
	_mats[k] = m
	return m

static func _glass(tint := Color(0.08, 0.16, 0.22, 0.4), dirt := 0.5) -> ShaderMaterial:
	var k := "glass_%s_%.2f_%d" % [tint.to_html(), dirt, int(fov_on)]
	if _mats.has(k):
		return _mats[k]
	if _glass_shader == null:
		_glass_shader = Shader.new()
		_glass_shader.code = _GLASS_CODE % _VM_VERT
	var m := ShaderMaterial.new()
	m.shader = _glass_shader
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("dirt", dirt)
	m.set_shader_parameter("vm_fov", _fov())
	_mats[k] = m
	return m

# The wasteland palette. Nothing here is clean.
# Metal base colours are high enough that F0 (mix(0.04, albedo, metallic)) lands around 5-12%:
# above the black polymer, so steel catches the sky and the fill light; rust and grime darken it.
static func _steel() -> ShaderMaterial: return gm("steel", K_METAL, Color(0.31, 0.315, 0.325), {"metal": 0.85, "rough": 0.5, "rust": 0.3, "wear": 1.0})
static func _blued() -> ShaderMaterial: return gm("blued", K_METAL, Color(0.235, 0.245, 0.285), {"metal": 0.9, "rough": 0.4, "rust": 0.22, "wear": 1.1, "rust_col": Color(0.24, 0.1, 0.045)})
static func _park() -> ShaderMaterial: return gm("park", K_METAL, Color(0.28, 0.285, 0.275), {"metal": 0.75, "rough": 0.66, "rust": 0.26, "wear": 0.9, "wear_col": Color(0.5, 0.49, 0.46)})
static func _bare() -> ShaderMaterial: return gm("bare", K_METAL, Color(0.44, 0.43, 0.41), {"metal": 0.95, "rough": 0.42, "rust": 0.4, "wear": 0.6, "wear_col": Color(0.6, 0.59, 0.55), "rust_col": Color(0.2, 0.085, 0.035)})
static func _scrap() -> ShaderMaterial: return gm("scrap", K_METAL, Color(0.3, 0.27, 0.23), {"metal": 0.72, "rough": 0.66, "rust": 0.5, "wear": 0.8, "wear_col": Color(0.52, 0.5, 0.46), "rust_col": Color(0.2, 0.085, 0.035)})
static func _alu() -> ShaderMaterial: return gm("alu", K_METAL, Color(0.5, 0.5, 0.5), {"metal": 1.0, "rough": 0.36, "rust": 0.0, "wear": 0.5, "wear_col": Color(0.8, 0.8, 0.78), "grime": 0.5})
static func _brass() -> ShaderMaterial: return gm("brass", K_METAL, Color(0.6, 0.42, 0.14), {"metal": 1.0, "rough": 0.3, "rust": 0.12, "wear": 0.5, "wear_col": Color(0.9, 0.72, 0.36), "rust_col": Color(0.12, 0.2, 0.14), "grime": 0.35})
static func _paint(key: String, col: Color) -> ShaderMaterial: return gm("paint_" + key, K_METAL, col, {"metal": 0.15, "rough": 0.62, "rust": 0.34, "wear": 1.3, "wear_col": Color(0.5, 0.49, 0.46)})
static func _poly() -> ShaderMaterial: return gm("poly", K_POLY, Color(0.045, 0.045, 0.05), {"rough": 0.78, "wear_col": Color(0.3, 0.3, 0.3), "freq": 90.0, "grime": 0.3})
static func _bake() -> ShaderMaterial: return gm("bakelite", K_POLY, Color(0.15, 0.05, 0.022), {"rough": 0.42, "wear_col": Color(0.36, 0.2, 0.11), "freq": 45.0, "grime": 0.45, "bump": 0.5})
static func _tan() -> ShaderMaterial: return gm("tan", K_POLY, Color(0.36, 0.3, 0.2), {"rough": 0.8, "wear_col": Color(0.6, 0.55, 0.45), "freq": 90.0, "grime": 0.6})
static func _odg() -> ShaderMaterial: return gm("odg", K_POLY, Color(0.16, 0.19, 0.12), {"rough": 0.8, "wear_col": Color(0.42, 0.45, 0.36), "freq": 90.0, "grime": 0.55})
static func _wood() -> ShaderMaterial: return gm("wood", K_WOOD, Color(0.2, 0.095, 0.042), {"rough": 0.66, "wear_col": Color(0.36, 0.25, 0.14), "freq": 60.0, "grime": 0.5})
static func _pale_wood() -> ShaderMaterial: return gm("palewood", K_WOOD, Color(0.34, 0.24, 0.13), {"rough": 0.8, "wear_col": Color(0.5, 0.42, 0.28), "freq": 60.0, "grime": 0.6})
static func _cloth(key: String, col: Color, glow_amt := 0.0) -> ShaderMaterial: return gm("cloth_" + key, K_CLOTH, col, {"wear_col": col.lightened(0.3), "grime": 0.55, "glow": glow_amt, "freq": 50.0})
static func _tape() -> ShaderMaterial: return gm("tape", K_TAPE, Color(0.2, 0.205, 0.21), {"metal": 0.3, "rough": 0.52, "wear_col": Color(0.4, 0.4, 0.4), "grime": 0.5})
static func _etape() -> ShaderMaterial: return gm("etape", K_TAPE, Color(0.03, 0.03, 0.035), {"metal": 0.0, "rough": 0.45, "wear_col": Color(0.2, 0.2, 0.2), "grime": 0.3})
static func _rubber() -> ShaderMaterial: return gm("rubber", K_TAPE, Color(0.035, 0.035, 0.035), {"metal": 0.0, "rough": 0.92, "wear_col": Color(0.16, 0.16, 0.16), "grime": 0.5})
static func _leather() -> ShaderMaterial: return gm("leather", K_LEATHER, Color(0.2, 0.11, 0.06), {"rough": 0.7, "wear_col": Color(0.45, 0.32, 0.2), "grime": 0.5, "freq": 70.0})
static func _dark() -> ShaderMaterial: return gm("bore", K_TAPE, Color(0.004, 0.004, 0.005), {"metal": 0.0, "rough": 1.0, "grime": 0.0, "fill": 0.0, "wear": 0.0})
static func _shaft() -> ShaderMaterial: return gm("shaft", K_METAL, Color(0.27, 0.27, 0.28), {"metal": 0.75, "rough": 0.42, "rust": 0.12})
# vanes cut from an old oxide-red jerrycan: dull, chipped, not toy red
static func _fletch() -> ShaderMaterial: return gm("fletch", K_POLY, Color(0.3, 0.085, 0.055), {"rough": 0.8, "wear": 1.5, "wear_col": Color(0.5, 0.4, 0.32), "grime": 0.6})

# Survivor skin tones as the character creator names them (Dust-Pale, Sun-Burnt, Deep Brown,
# Ashen, Freckled), dulled for a life outdoors. The prototype is built with the default; each
# instance swaps in the survivor's own.
const SKIN_TONES := [Color(0.86, 0.72, 0.6), Color(0.76, 0.5, 0.36), Color(0.36, 0.23, 0.15), Color(0.7, 0.62, 0.55), Color(0.8, 0.6, 0.5)]

static func _skin(tone := Color(0.73, 0.53, 0.41)) -> ShaderMaterial:
	return gm("skin_" + tone.to_html(false), K_SKIN, tone * 0.56, {"rough": 0.6, "grime": 0.8, "freq": 70.0, "bump": 0.6})

static func _survivor_skin() -> ShaderMaterial:
	var look = GameData.look if GameData != null else {}
	if typeof(look) != TYPE_DICTIONARY or not look.has("skin"):
		return null
	var c: Color = SKIN_TONES[clampi(int(look["skin"]), 0, SKIN_TONES.size() - 1)]
	return _skin(c)

static func _sleeve() -> ShaderMaterial: return _cloth("sleeve", Color(0.13, 0.125, 0.095))
# fingerless work glove: near-black oiled leather scuffed brown at the knuckles, so it reads apart
# from the skin; the knuckle pad and cuff hem are a second, browner hide
static func _glove() -> ShaderMaterial: return gm("glove", K_LEATHER, Color(0.085, 0.064, 0.044), {"bump": 0.5, "rough": 0.88, "wear": 1.5, "wear_col": Color(0.3, 0.22, 0.14), "grime": 0.45, "freq": 80.0})
static func _glove_pad() -> ShaderMaterial: return gm("glove_pad", K_LEATHER, Color(0.17, 0.095, 0.05), {"bump": 0.5, "rough": 0.66, "wear": 1.2, "wear_col": Color(0.42, 0.3, 0.19), "grime": 0.55, "freq": 60.0})
static func _wrap() -> ShaderMaterial: return _cloth("wrap", Color(0.3, 0.26, 0.19))

# Rarity is a dyed rag: the tier colour knocked back toward khaki and dirtied, with only the
# top two tiers holding a faint glow so they still read after dark.
static func _rarity_mat(e: Dictionary) -> ShaderMaterial:
	var r := int(e.get("rarity", 0))
	var c: Color = ItemDB.rarity_color(r)
	c = c.lerp(Color(0.36, 0.33, 0.27), 0.45) * (0.56 if r < 3 else 0.62)
	if r == 0:
		c = Color(0.27, 0.24, 0.18)
	c.a = 1.0
	return gm("cloth_rar%d" % r, K_CLOTH, c, {"wear_col": c.lightened(0.22), "grime": 0.7, "glow": 0.0 if r < 3 else (0.05 if r == 3 else 0.12), "freq": 50.0})

# ---------------- mesh helpers ----------------
static func _mi(parent: Node3D, mesh: Mesh, m: Material, pos := Vector3.ZERO, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

# Oriented triangle: front face follows the shading normals, whatever the input winding.
static func _tri_c(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	var g := (b - a).cross(c - a)
	if g.length_squared() < 1e-18:
		return
	if g.dot(na + nb + nc) > 0.0:
		var tv := b; b = c; c = tv
		var tn := nb; nb = nc; nc = tn
		var tc := cb; cb = cc; cc = tc
	st.set_color(ca); st.set_normal(na); st.add_vertex(a)
	st.set_color(cb); st.set_normal(nb); st.add_vertex(b)
	st.set_color(cc); st.set_normal(nc); st.add_vertex(c)

static func _quad_c(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, na: Vector3, nb: Vector3, nc: Vector3, nd: Vector3, ca: Color, cb: Color, cc: Color, cd: Color) -> void:
	_tri_c(st, a, b, c, na, nb, nc, ca, cb, cc)
	_tri_c(st, a, c, d, na, nc, nd, ca, cc, cd)

static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col := C_FLAT) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-14:
		return
	if n.dot(a + b + c) > 0.0:
		var t := b
		b = c
		c = t
		n = -n
	var out := (-n).normalized()
	for v in [a, b, c]:
		st.set_color(col)
		st.set_normal(out)
		st.add_vertex(v)

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col := C_FLAT) -> void:
	_tri(st, a, b, c, col)
	_tri(st, a, c, d, col)

static func _bevel_mesh(size: Vector3, bev: float) -> ArrayMesh:
	var key := "%.4f_%.4f_%.4f_%.4f" % [size.x, size.y, size.z, bev]
	if _meshes.has(key):
		return _meshes[key]
	var h := size * 0.5
	var b := minf(bev, minf(h.x, minf(h.y, h.z)) * 0.9)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var px := func(sx: float, sy: float, sz: float) -> Vector3: return Vector3(sx * h.x, sy * (h.y - b), sz * (h.z - b))
	var py := func(sx: float, sy: float, sz: float) -> Vector3: return Vector3(sx * (h.x - b), sy * h.y, sz * (h.z - b))
	var pz := func(sx: float, sy: float, sz: float) -> Vector3: return Vector3(sx * (h.x - b), sy * (h.y - b), sz * h.z)
	for s in [-1.0, 1.0]:
		_quad(st, px.call(s, -1, -1), px.call(s, 1, -1), px.call(s, 1, 1), px.call(s, -1, 1))
		_quad(st, py.call(-1, s, -1), py.call(1, s, -1), py.call(1, s, 1), py.call(-1, s, 1))
		_quad(st, pz.call(-1, -1, s), pz.call(1, -1, s), pz.call(1, 1, s), pz.call(-1, 1, s))
	for sa in [-1.0, 1.0]:
		for sb in [-1.0, 1.0]:
			_quad(st, px.call(sa, sb, -1), px.call(sa, sb, 1), py.call(sa, sb, 1), py.call(sa, sb, -1), C_EDGE)
			_quad(st, px.call(sa, -1, sb), px.call(sa, 1, sb), pz.call(sa, 1, sb), pz.call(sa, -1, sb), C_EDGE)
			_quad(st, py.call(-1, sa, sb), py.call(1, sa, sb), pz.call(1, sa, sb), pz.call(-1, sa, sb), C_EDGE)
			for sc in [-1.0, 1.0]:
				_tri(st, px.call(sa, sb, sc), py.call(sa, sb, sc), pz.call(sa, sb, sc), C_EDGE)
	var m := st.commit()
	_meshes[key] = m
	return m

# Chamfered box. Bevel defaults to a fraction of the thinnest side.
static func box(parent: Node3D, size: Vector3, pos: Vector3, m: Material, rot := Vector3.ZERO, bevel := -1.0) -> MeshInstance3D:
	var bv := bevel if bevel >= 0.0 else minf(size.x, minf(size.y, size.z)) * 0.18
	var mesh: Mesh
	if bv <= 0.0005:
		var bm := BoxMesh.new()
		bm.size = size
		mesh = bm
	else:
		mesh = _bevel_mesh(size, bv)
	return _mi(parent, mesh, m, pos, rot)

static func cyl(parent: Node3D, r: float, length: float, pos: Vector3, m: Material, along_z := true, r2 := -1.0, segs := 16) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r if r2 < 0.0 else r2
	cm.height = length
	cm.radial_segments = segs
	cm.rings = 1
	return _mi(parent, cm, m, pos, Vector3(PI / 2.0, 0, 0) if along_z else Vector3.ZERO)

static func ball(parent: Node3D, r: float, pos: Vector3, m: Material, squash := Vector3.ONE) -> MeshInstance3D:
	var key := "ball_%.4f" % r
	if not _meshes.has(key):
		var sm := SphereMesh.new()
		sm.radius = r
		sm.height = r * 2.0
		sm.radial_segments = 12
		sm.rings = 6
		_meshes[key] = sm
	var mi := _mi(parent, _meshes[key], m, pos)
	mi.scale = squash
	return mi

# Capsule between two points (fingers, cord knots, padding rolls).
static func cap(parent: Node3D, a: Vector3, b: Vector3, r: float, m: Material) -> MeshInstance3D:
	var d := b - a
	var len := d.length()
	var key := "cap_%.4f_%.3f" % [r, len]
	if not _meshes.has(key):
		var cm := CapsuleMesh.new()
		cm.radius = r
		cm.height = len + r * 2.0
		cm.radial_segments = 10
		cm.rings = 4
		_meshes[key] = cm
	var mi := _mi(parent, _meshes[key], m, (a + b) * 0.5)
	if len > 0.00001:
		var y := d / len
		var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
		mi.basis = Basis(x, y, x.cross(y))
	return mi

# Side profile [z0, y0, z1, y1, ...] extruded across X with chamfered rims.
# Chamfers are marked as worn edges; near-collinear profile edges shade smooth.
static func plate(parent: Node3D, prof: Array, thick: float, m: Material, pos := Vector3.ZERO, bevel := 0.0025, smooth_deg := 34.0, rot := Vector3.ZERO) -> MeshInstance3D:
	var key := "pl_%d_%.4f_%.4f_%.0f" % [str(prof).hash(), thick, bevel, smooth_deg]
	if not _meshes.has(key):
		_meshes[key] = _plate_mesh(prof, thick, bevel, smooth_deg)
	return _mi(parent, _meshes[key], m, pos, rot)

static func _plate_mesh(pf: Array, thick: float, bevel: float, smooth_deg: float) -> ArrayMesh:
	var n := pf.size() / 2
	var P: Array[Vector2] = []
	for i in n:
		P.append(Vector2(pf[i * 2], pf[i * 2 + 1]))
	var area := 0.0
	for i in n:
		var a0 := P[i]
		var b0 := P[(i + 1) % n]
		area += a0.x * b0.y - b0.x * a0.y
	if area < 0.0:
		P.reverse()
	var h := thick * 0.5
	var b := minf(bevel, h * 0.9)
	var en: Array[Vector2] = []
	for i in n:
		var d := P[(i + 1) % n] - P[i]
		en.append(Vector2(d.y, -d.x).normalized())
	var cos_s := cos(deg_to_rad(smooth_deg))
	var vn_prev: Array[Vector2] = []     # normal used at vertex i by the edge arriving there
	var vn_next: Array[Vector2] = []     # normal used at vertex i by the edge leaving it
	for i in n:
		var n0 := en[(i - 1 + n) % n]
		var n1 := en[i]
		if n0.dot(n1) > cos_s:
			var av := (n0 + n1).normalized()
			vn_prev.append(av)
			vn_next.append(av)
		else:
			vn_prev.append(n0)
			vn_next.append(n1)
	# inset outline for the chamfer; shrink the bevel until it triangulates
	var Q: Array[Vector2] = []
	var tris := PackedInt32Array()
	var bb := b
	for attempt in 4:
		Q.clear()
		for i in n:
			var n0 := en[(i - 1 + n) % n]
			var n1 := en[i]
			var off := (n0 + n1) / maxf(1.0 + n0.dot(n1), 0.35)
			Q.append(P[i] - off * bb)
		tris = Geometry2D.triangulate_polygon(PackedVector2Array(Q))
		if not tris.is_empty():
			break
		bb = bb * 0.5 if attempt < 2 else 0.0
	b = bb
	var hw := h - b
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var X := Vector3.RIGHT
	for i in n:
		var j := (i + 1) % n
		var a := P[i]
		var c := P[j]
		var na := Vector3(0, vn_next[i].y, vn_next[i].x)
		var nc := Vector3(0, vn_prev[j].y, vn_prev[j].x)
		_quad_c(st, Vector3(-hw, a.y, a.x), Vector3(-hw, c.y, c.x), Vector3(hw, c.y, c.x), Vector3(hw, a.y, a.x), na, nc, nc, na, C_FLAT, C_FLAT, C_FLAT, C_FLAT)
		if b > 0.0:
			for s in [-1.0, 1.0]:
				var qa := Q[i]
				var qc := Q[j]
				var ca: Vector3 = (na + X * s).normalized()
				var cc: Vector3 = (nc + X * s).normalized()
				_quad_c(st, Vector3(s * hw, a.y, a.x), Vector3(s * hw, c.y, c.x), Vector3(s * h, qc.y, qc.x), Vector3(s * h, qa.y, qa.x), ca, cc, cc, ca, C_EDGE, C_EDGE, C_EDGE, C_EDGE)
	for s in [-1.0, 1.0]:
		var nn: Vector3 = X * s
		for t in range(0, tris.size(), 3):
			var p0 := Q[tris[t]]
			var p1 := Q[tris[t + 1]]
			var p2 := Q[tris[t + 2]]
			_tri_c(st, Vector3(s * h, p0.y, p0.x), Vector3(s * h, p1.y, p1.x), Vector3(s * h, p2.y, p2.x), nn, nn, nn, C_FLAT, C_FLAT, C_FLAT)
	return st.commit()

# Turned part: profile [z0, r0, z1, r1, ...] spun around the Z axis. Sharp outside
# corners are marked worn, inside corners collect grime.
static func lathe(parent: Node3D, prof: Array, m: Material, pos := Vector3.ZERO, segs := 14, smooth_deg := 30.0, rot := Vector3.ZERO) -> MeshInstance3D:
	var key := "la_%d_%d_%.0f" % [str(prof).hash(), segs, smooth_deg]
	if not _meshes.has(key):
		_meshes[key] = _lathe_mesh(prof, segs, smooth_deg)
	return _mi(parent, _meshes[key], m, pos, rot)

static func _lathe_mesh(pf: Array, segs: int, smooth_deg: float) -> ArrayMesh:
	var n := pf.size() / 2
	var P: Array[Vector2] = []
	for i in n:
		P.append(Vector2(pf[i * 2], pf[i * 2 + 1]))
	var s := 1.0 if P[n - 1].x >= P[0].x else -1.0
	var sn: Array[Vector2] = []
	for i in n - 1:
		var d := P[i + 1] - P[i]
		sn.append((Vector2(-d.y, d.x) * s).normalized())
	var cos_s := cos(deg_to_rad(smooth_deg))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const W := 0.0028
	for i in n - 1:
		var na := sn[i]
		var nb := sn[i]
		var ca := C_FLAT
		var cb := C_FLAT
		if i > 0:
			if sn[i - 1].dot(sn[i]) > cos_s:
				na = (sn[i - 1] + sn[i]).normalized()
			else:
				ca = C_EDGE if (P[i] - P[i - 1]).cross(P[i + 1] - P[i]) * s < 0.0 else C_CAV
		if i < n - 2:
			if sn[i + 1].dot(sn[i]) > cos_s:
				nb = (sn[i + 1] + sn[i]).normalized()
			else:
				cb = C_EDGE if (P[i + 1] - P[i]).cross(P[i + 2] - P[i + 1]) * s < 0.0 else C_CAV
		# ring stations along this segment: keep the wear gradient near the corners
		var len := (P[i + 1] - P[i]).length()
		var ts: Array = [0.0, 1.0]
		var cols: Array = [ca, cb]
		if len > W * 3.0 and (ca != C_FLAT or cb != C_FLAT):
			ts = [0.0, W / len, 1.0 - W / len, 1.0]
			cols = [ca, C_FLAT, C_FLAT, cb]
		for q in ts.size() - 1:
			var pa: Vector2 = P[i].lerp(P[i + 1], ts[q])
			var pb: Vector2 = P[i].lerp(P[i + 1], ts[q + 1])
			var nqa: Vector2 = na.lerp(nb, ts[q]).normalized()
			var nqb: Vector2 = na.lerp(nb, ts[q + 1]).normalized()
			for k in segs:
				var a0 := TAU * k / segs
				var a1 := TAU * (k + 1) / segs
				var c0 := Vector2(cos(a0), sin(a0))
				var c1 := Vector2(cos(a1), sin(a1))
				_quad_c(st,
					Vector3(c0.x * pa.y, c0.y * pa.y, pa.x), Vector3(c1.x * pa.y, c1.y * pa.y, pa.x),
					Vector3(c1.x * pb.y, c1.y * pb.y, pb.x), Vector3(c0.x * pb.y, c0.y * pb.y, pb.x),
					Vector3(c0.x * nqa.y, c0.y * nqa.y, nqa.x), Vector3(c1.x * nqa.y, c1.y * nqa.y, nqa.x),
					Vector3(c1.x * nqb.y, c1.y * nqb.y, nqb.x), Vector3(c0.x * nqb.y, c0.y * nqb.y, nqb.x),
					cols[q], cols[q], cols[q + 1], cols[q + 1])
	return st.commit()

# Round wire / cord / weld bead swept along a polyline. lump > 0 gives an uneven bead.
static func tube(parent: Node3D, pts: Array, r: float, m: Material, segs := 6, lump := 0.0, pos := Vector3.ZERO) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := pts.size()
	var rings: Array = []
	var nrm := Vector3.UP
	for i in n:
		var p: Vector3 = pts[i]
		var t: Vector3
		if i == 0:
			t = (pts[1] as Vector3) - p
		elif i == n - 1:
			t = p - (pts[n - 2] as Vector3)
		else:
			t = (pts[i + 1] as Vector3) - (pts[i - 1] as Vector3)
		t = t.normalized()
		if i == 0:
			nrm = t.cross(Vector3.RIGHT if absf(t.x) < 0.9 else Vector3.UP).normalized()
		else:
			nrm = (nrm - t * nrm.dot(t)).normalized()
		var bin := t.cross(nrm)
		var rr := r
		if lump > 0.0:
			rr *= 1.0 + lump * (fposmod(sin(float(i) * 12.9898 + p.z * 78.233 + p.y * 37.7) * 43758.5453, 1.0) - 0.4)
		var ring: Array = []
		for k in segs:
			var a := TAU * k / segs
			var dir := nrm * cos(a) + bin * sin(a)
			ring.append([p + dir * rr, dir])
		rings.append(ring)
	for i in n - 1:
		for k in segs:
			var k2 := (k + 1) % segs
			var a0: Array = rings[i][k]
			var a1: Array = rings[i][k2]
			var b0: Array = rings[i + 1][k]
			var b1: Array = rings[i + 1][k2]
			_quad_c(st, a0[0], a1[0], b1[0], b0[0], a0[1], a1[1], b1[1], b0[1], C_FLAT, C_FLAT, C_FLAT, C_FLAT)
	for e in [0, n - 1]:
		var c: Vector3 = pts[e]
		var out: Vector3 = ((pts[0] as Vector3) - (pts[1] as Vector3)).normalized() if e == 0 else ((pts[n - 1] as Vector3) - (pts[n - 2] as Vector3)).normalized()
		for k in segs:
			var k2 := (k + 1) % segs
			_tri_c(st, c, rings[e][k][0], rings[e][k2][0], out, out, out, C_FLAT, C_FLAT, C_FLAT)
	return _mi(parent, st.commit(), m, pos)

# Flat strap following a side-profile path [z0, y0, ...]: trigger guards, slings, bands.
static func strap(parent: Node3D, path: Array, th: float, width: float, m: Material, pos := Vector3.ZERO, bevel := 0.001) -> MeshInstance3D:
	var n := path.size() / 2
	var P: Array[Vector2] = []
	for i in n:
		P.append(Vector2(path[i * 2], path[i * 2 + 1]))
	var up: Array = []
	var dn: Array = []
	for i in n:
		var d: Vector2
		if i == 0:
			d = P[1] - P[0]
		elif i == n - 1:
			d = P[n - 1] - P[n - 2]
		else:
			d = (P[i + 1] - P[i]).normalized() + (P[i] - P[i - 1]).normalized()
		var nr := Vector2(-d.y, d.x).normalized() * th * 0.5
		up.append(P[i] + nr)
		dn.append(P[i] - nr)
	var prof: Array = []
	for v in up:
		prof.append((v as Vector2).x)
		prof.append((v as Vector2).y)
	dn.reverse()
	for v in dn:
		prof.append((v as Vector2).x)
		prof.append((v as Vector2).y)
	return plate(parent, prof, width, m, pos, bevel, 50.0)

# Wire wound around an oval section (wire-wrapped furniture, coil springs). sq < 1 squares the
# oval toward a rounded box so the wire hugs chamfered stock; `tail` twists the cut end off.
static func coil(parent: Node3D, z0: float, z1: float, rx: float, ry: float, turns: float, wr: float, m: Material, pos := Vector3.ZERO, sq := 1.0, tail := false) -> MeshInstance3D:
	var pts: Array = []
	var steps := int(turns * 12.0)
	var a := 0.0
	for i in steps + 1:
		var t := float(i) / steps
		a = t * turns * TAU
		var c := cos(a)
		var s := sin(a)
		pts.append(Vector3(signf(c) * pow(absf(c), sq) * rx, signf(s) * pow(absf(s), sq) * ry, lerpf(z0, z1, t)))
	if tail:
		# the cut end bent out and twisted round itself twice
		var last: Vector3 = pts[pts.size() - 1]
		var out := Vector3(cos(a), sin(a), 0.0)
		var side := Vector3(-sin(a), cos(a), 0.0)
		var dz := signf(z1 - z0)
		for k in 7:
			var u := float(k + 1) / 7.0
			pts.append(last + out * (0.0016 + u * 0.0055) + side * (sin(u * 9.0) * 0.0012) + Vector3(0, 0, dz * (u * 0.006 + cos(u * 9.0) * 0.0009)))
	return tube(parent, pts, wr, m, 5, 0.0, pos)

# Arc sample helper for curved profiles: points on a circle around (cz, cy).
static func _arc(cz: float, cy: float, r: float, a0: float, a1: float, steps: int, out: Array) -> void:
	for i in steps + 1:
		var a := lerpf(a0, a1, float(i) / steps)
		out.append(cz + cos(a) * r)
		out.append(cy + sin(a) * r)

static func _marker(parent: Node3D, nm: String, pos: Vector3, rot := Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.name = nm
	n.position = pos
	n.rotation = rot
	parent.add_child(n)
	return n

static func _node(parent: Node3D, nm: String, pos := Vector3.ZERO) -> Node3D:
	return _marker(parent, nm, pos)

# ---------------- hands & arms ----------------
const ELBOW_R := Vector3(0.36, -0.5, 0.06)
const ELBOW_L := Vector3(-0.2, -0.54, 0.0)

# Finger proportions, index to little: share of the wrap each one covers, thickness, drift
# along the grip toward the tip (a slight fan) and extra curl at the tip in degrees.
const FINGER_LEN := [0.9, 1.0, 0.95, 0.76]
const FINGER_R := [1.0, 1.05, 0.97, 0.85]
const FINGER_FAN := [0.003, 0.0008, -0.0016, -0.0045]
const FINGER_CURL := [0.0, 4.0, 3.0, 12.0]

# Joint chain -> sweep stations: a slimmer station mid-shaft and every inner joint rounded over
# three stations, so knuckles bend instead of folding.
static func _limb(J: Array, JR: Array, shaft := 0.95) -> Array:
	var P: Array = []
	var R: Array = []
	var n := J.size()
	for q in n:
		var p: Vector3 = J[q]
		var r: float = JR[q]
		if q > 0:
			P.append(((J[q - 1] as Vector3) + p) * 0.5)
			R.append((float(JR[q - 1]) + r) * 0.5 * shaft)
		if q == 0 or q == n - 1:
			P.append(p)
			R.append(r)
			continue
		var da := (J[q - 1] as Vector3) - p
		var db := (J[q + 1] as Vector3) - p
		var u := minf(r * 0.8, minf(da.length(), db.length()) * 0.3)
		var pa := p + da.normalized() * u
		var pb := p + db.normalized() * u
		P.append_array([pa, pa * 0.25 + p * 0.5 + pb * 0.25, pb])
		R.append_array([r * 0.98, r, r * 0.98])
	return [P, R]

# Tapered limb with an elliptical section swept along stations (fingers, thumbs, pads). The
# section is flattened (depth = width * flat) along `dep`, or by default along the direction away
# from the hand's Y axis (the gripped object), so fingers lie flat against what they hold.
# Rounded end when `tip`, rounded start when `cap0`; otherwise the ends stay open (buried).
static func _sweep(st: SurfaceTool, pts: Array, rads: Array, flat := 0.84, tip := true, segs := 8, cap0 := false, dep := Vector3.ZERO) -> void:
	var n := pts.size()
	var rings: Array = []
	var frames: Array = []
	var prev_w := Vector3.ZERO
	for i in n:
		var p: Vector3 = pts[i]
		var t: Vector3
		if i == 0:
			t = (pts[1] as Vector3) - p
		elif i == n - 1:
			t = p - (pts[n - 2] as Vector3)
		else:
			t = ((pts[i + 1] as Vector3) - p).normalized() + (p - (pts[i - 1] as Vector3)).normalized()
		t = t.normalized()
		var rad := dep if dep != Vector3.ZERO else Vector3(p.x, 0.0, p.z)
		var w := t.cross(rad.normalized()) if rad.length_squared() > 1e-8 else Vector3.ZERO
		if w.length_squared() < 0.04:
			w = t.cross(Vector3.UP if absf(t.y) < 0.9 else Vector3.RIGHT)
		w = w.normalized()
		if prev_w != Vector3.ZERO and w.dot(prev_w) < 0.0:
			w = -w
		prev_w = w
		var d := w.cross(t).normalized()
		frames.append([t, w, d])
		rings.append(_sweep_ring(p, t, w, d, rads[i], flat, 0.0, segs))
	if cap0:
		var f0: Array = frames[0]
		rings.push_front(_sweep_ring(pts[0], -(f0[0] as Vector3), f0[1], f0[2], rads[0], flat, 0.6, segs))
		rings.push_front(_sweep_ring(pts[0], -(f0[0] as Vector3), f0[1], f0[2], rads[0], flat, 1.1, segs))
	var fl: Array = frames[n - 1]
	if tip:
		for ph in [0.6, 1.1]:
			rings.append(_sweep_ring(pts[n - 1], fl[0], fl[1], fl[2], rads[n - 1], flat, ph, segs))
	for i in rings.size() - 1:
		for k in segs:
			var k2 := (k + 1) % segs
			var a0: Array = rings[i][k]
			var a1: Array = rings[i][k2]
			var b0: Array = rings[i + 1][k]
			var b1: Array = rings[i + 1][k2]
			_quad_c(st, a0[0], a1[0], b1[0], b0[0], a0[1], a1[1], b1[1], b0[1], C_FLAT, C_FLAT, C_FLAT, C_FLAT)
	var tl: Vector3 = fl[0]
	var tp: Vector3 = (pts[n - 1] as Vector3) + tl * (float(rads[n - 1]) * 0.9)
	var t0: Vector3 = -((frames[0] as Array)[0] as Vector3)
	var sp: Vector3 = (pts[0] as Vector3) + t0 * (float(rads[0]) * 0.9)
	var first: Array = rings[0]
	var end_ring: Array = rings[rings.size() - 1]
	for k in segs:
		var k2 := (k + 1) % segs
		if tip:
			_tri_c(st, end_ring[k][0], end_ring[k2][0], tp, end_ring[k][1], end_ring[k2][1], tl, C_FLAT, C_FLAT, C_FLAT)
		if cap0:
			_tri_c(st, first[k][0], first[k2][0], sp, first[k][1], first[k2][1], t0, C_FLAT, C_FLAT, C_FLAT)

# One ring of a sweep; ph > 0 slides it round a rounded end (0 = full section, PI/2 = the tip).
# _ring_sq < 1 squares the section off (a superellipse), used for fingers.
static var _ring_sq := 1.0
static func _sgp(v: float, e: float) -> float:
	return signf(v) * pow(absf(v), e)

static func _sweep_ring(p: Vector3, t: Vector3, w: Vector3, d: Vector3, r: float, flat: float, ph: float, segs: int) -> Array:
	var ring: Array = []
	var cr := cos(ph)
	var off := t * (sin(ph) * r * 0.9)
	var e := _ring_sq
	for k in segs:
		var a := TAU * (k + (0.5 if e < 1.0 else 0.0)) / segs
		var ca := cos(a)
		var sa := sin(a)
		var pc := _sgp(ca, e)
		var ps := _sgp(sa, e)
		var nc := _sgp(ca, 2.0 - e)
		var ns := _sgp(sa, 2.0 - e)
		ring.append([p + off + w * (pc * r * cr) + d * (ps * r * cr * flat), (w * (nc * cr) + d * (ns * cr / flat) + t * sin(ph)).normalized()])
	return ring

# Stations of a finger wrapped round a grip: knuckle, then the arc round the grip sampled finely
# so the pad touches the surface the whole way (a rounded-box path, since most grips are boxy
# plates), knuckle bumps at the two joints and a tapered, pressed-in tip.
static func _finger_arc(sx: float, gw: float, gd: float, y0: float, f: float, a0: float, a1: float, i: int, back: Vector3) -> Array:
	var ext := (a1 - a0) * float(FINGER_LEN[i])
	var a_end := a0 + ext + deg_to_rad(FINGER_CURL[i])
	var n := 11
	var P: Array = [back]
	var Rr: Array = [f * 0.96]
	for q in n:
		var u := float(q) / float(n - 1)
		var a := lerpf(a0, a_end, u)
		# joints at 46% and 77% of the wrap: a knuckle bulge each, slimmer bone between
		var j1 := exp(-pow((u - 0.0) / 0.07, 2.0)) * 0.1
		var j2 := exp(-pow((u - 0.46) / 0.07, 2.0)) * 0.08
		var j3 := exp(-pow((u - 0.77) / 0.06, 2.0)) * 0.06
		var r := f * (lerpf(1.0, 0.7, pow(u, 1.4)) * (0.9 + j1 + j2 + j3))
		if q == n - 1:
			r *= 0.92
		# offset so the flattened pad (depth r * 0.74) rests on the grip; the tip presses in a hair
		var off := r * 0.74 + (0.0004 if q < n - 1 else -0.0006) + (j2 + j3) * f * 0.5
		var c := _sgp(cos(a), 0.78)
		var s := _sgp(sin(a), 0.78)
		P.append(Vector3(sx * c * (gw + off), y0 + float(FINGER_FAN[i]) * u, -s * (gd + off)))
		Rr.append(r)
	return [P, Rr]

# Glove and skin meshes of one hand pose (fingers, thumb, heel pad, webbing, knuckle ridge).
static func _hand_meshes(sx: float, gw: float, gd: float, trigger: bool, wrap_deg: float, fr: float, o: Dictionary) -> Array:
	var stg := SurfaceTool.new()
	stg.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sts := SurfaceTool.new()
	sts.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stp := SurfaceTool.new()
	stp.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a0 := deg_to_rad(-28.0)
	var a1 := deg_to_rad(wrap_deg)
	var y := 0.03
	var bones: Array = []
	var pad: Array = []
	var pad_r: Array = []
	var wr_sum := Vector3.ZERO
	var kk_sum := Vector3.ZERO
	for i in 4:
		var f: float = fr * FINGER_R[i]
		if i > 0:
			# a hair of daylight between fingers so each one reads on its own
			y -= fr * (float(FINGER_R[i - 1]) + FINGER_R[i]) + 0.0013
		var R := gw + f * 0.78 + 0.0006
		var D := gd + f * 0.78 + 0.0006
		var k := Vector3(sx * cos(a0) * R, y, -sin(a0) * D)
		var back := k + Vector3(sx * 0.003, 0.0, 0.018)
		# metacarpal under the glove, wrist to knuckle: the back of the hand is four soft ridges
		# ending in a row of knuckles
		var wr := Vector3(sx * (gw + 0.0095), lerpf(y, -0.004, 0.42), 0.074)
		var kk := k + Vector3(-sx * 0.001, 0.0, 0.003)
		var bm := wr.lerp(kk, 0.55) + Vector3(sx * 0.0022, 0.0, 0.0)
		bones.append(bm)
		wr_sum += wr
		kk_sum += kk
		# broad and flat so the four ridges fuse into the back of the hand instead of four tubes
		var mp := _limb([wr, bm, kk], [f * 1.12, f * 1.3, f * 1.12], 1.0)
		_sweep(stg, mp[0], mp[1], 0.42, true, 8, true, Vector3(sx, 0.0, 0.0))
		# stitched knuckle pad: a raised strip of browner hide over the knuckle row
		var out := Vector3(kk.x, 0.0, kk.z).normalized()
		pad.append(bm.lerp(kk, 0.72) + out * (f * 0.95))
		pad_r.append(f * 1.05)
		var J: Array
		if i == 0 and trigger:
			# index finger laid along the frame, tip curled onto the trigger
			var ta := Vector3(sx * (gw + f * 0.8), y + 0.004, -gd - 0.022)
			var tb := Vector3(sx * 0.004, y + 0.001, -gd - 0.04)
			J = [back, k, ta, ta.lerp(tb, 0.5) + Vector3(sx * 0.0035, 0.0, -0.0045), tb]
		else:
			# three phalanges: long, middle, short
			var ext := (a1 - a0) * float(FINGER_LEN[i])
			var angs := [a0 + ext * 0.46, a0 + ext * 0.77, a0 + ext + deg_to_rad(FINGER_CURL[i])]
			J = [back, k]
			for q in 3:
				var a: float = angs[q]
				J.append(Vector3(sx * cos(a) * R, y + float(FINGER_FAN[i]) * (q + 1) / 3.0, -sin(a) * D))
		var sp: Array
		if i == 0 and trigger:
			sp = _limb(J, [f * 0.96, f, f * 0.88, f * 0.75, f * 0.6], 0.84)
		else:
			sp = _finger_arc(sx, gw, gd, y, f, a0, a1, i, back)
		# a squarer section with the pad flattened against the grip, so the fingers read as
		# fingers and not round tubes
		_ring_sq = 0.72
		_sweep(sts, sp[0], sp[1], 0.74, true)
		_ring_sq = 1.0
		# fingerless glove over the knuckle and half the first bone, ending in a rolled hem
		var tr0 := i == 0 and trigger
		var gk: Vector3 = k if tr0 else sp[0][1]
		var g2: Vector3 = J[2] if tr0 else sp[0][5]
		var g_end: Vector3 = gk.lerp(g2, 0.5)
		var gdir: Vector3 = (g2 - gk).normalized()
		var gp := _limb([back, gk, g_end], [f * 1.06, f * 1.1, f * 1.08])
		_ring_sq = 0.72
		_sweep(stg, gp[0], gp[1], 0.8, false)
		_sweep(stp, [g_end - gdir * 0.0016, g_end, g_end + gdir * 0.0016], [f * 1.1, f * 1.18, f * 1.08], 0.8, false, 8, false)
		_ring_sq = 1.0
	# thumb: metacarpal from the heel, two bones lying forward along the frame
	var ty: float = o.get("thumb_y", 0.0)
	var T: Array
	if String(o.get("thumb", "")) == "palm":
		# a support hand under a handgun: the thumb lies forward along the palm side, tucked in
		# against the frame under the trigger thumb, tip past the trigger guard
		var tin: float = o.get("thumb_in", 0.012)
		T = [Vector3(sx * (gw + 0.006), 0.022 + ty, gd * 0.7), Vector3(sx * (gw - tin * 0.45), 0.036 + ty, -gd * 0.1),
			Vector3(sx * (gw - tin * 0.8), 0.041 + ty, -gd * 0.6), Vector3(sx * (gw - tin), 0.043 + ty, -gd * 1.05)]
	else:
		# base of the thumb tucked behind the grip under the web, lying forward along the far side
		T = [Vector3(-sx * gw * 0.15, 0.014 + ty * 0.6, gd + 0.02), Vector3(-sx * (gw + 0.002), 0.038 + ty, gd * 0.55),
			Vector3(-sx * (gw + 0.005), 0.045 + ty, -gd * 0.2), Vector3(-sx * (gw + 0.002), 0.046 + ty, -gd * 0.8)]
	# thick at the base (the ball of the thumb), slim at the tip
	var tsk := _limb(T, [0.0112, 0.0082, 0.0074, 0.0058], 0.86)
	_sweep(sts, tsk[0], tsk[1], 0.74, true, 8, true)
	var tg_end: Vector3 = (T[1] as Vector3).lerp(T[2], 0.12)
	var tdir: Vector3 = ((T[2] as Vector3) - (T[1] as Vector3)).normalized()
	var tgl := _limb([T[0], T[1], tg_end], [0.0121, 0.009, 0.0081])
	_sweep(stg, tgl[0], tgl[1], 0.76, false, 8, true)
	_sweep(stp, [tg_end - tdir * 0.0016, tg_end, tg_end + tdir * 0.0016], [0.0087, 0.0095, 0.0084], 0.76, false, 8, false)
	# stitched hide patch over the thumb's knuckle, so the gloved thumb reads as a jointed thumb
	# and not one smooth mitten
	var tq: Array = []
	for u in [0.66, 0.86, 1.02]:
		var tp0: Vector3 = (T[0] as Vector3).lerp(T[1], u)
		var tout := Vector3(tp0.x, tp0.y * 0.3, tp0.z).normalized()
		tq.append(tp0 + tout * 0.0084)
	_sweep(stp, tq, [0.0056, 0.0068, 0.0058], 0.3, true, 8, true, Vector3(T[1].x, 0.0, T[1].z).normalized())
	# back of the hand: one broad, flat slab under the four ridges, so from behind the hand reads as
	# a hand and not a bundle of tubes
	var wc := wr_sum * 0.25
	var kc := kk_sum * 0.25
	var dn := Vector3(kc.x, 0.0, kc.z).normalized()
	var dpts := [wc - dn * 0.002, wc.lerp(kc, 0.5) - dn * (fr * 0.25), kc - dn * (fr * 0.5) + (wc - kc).normalized() * 0.003]
	_sweep(stg, dpts, [0.014, 0.0185, 0.02], 0.36, true, 10, true, dn)
	# hook-and-loop strap across the back of the wrist, browner hide with a seam either side
	var sc := wc.lerp(kc, 0.22) + dn * 0.0052
	_sweep(stp, [sc + Vector3(0.0, 0.016, 0.0), sc + Vector3(0.0, 0.0, -0.0006), sc + Vector3(0.0, -0.016, 0.0)], [0.0062, 0.0068, 0.0062], 0.3, true, 8, true, dn)
	# knuckle pad across the back of the hand, flattened against it
	_sweep(stp, pad, pad_r, 0.42, true, 8, true, Vector3(sx, 0.0, 0.25))
	# heel of the palm behind the grip, webbing from the index knuckle to the thumb
	var hp := _limb([Vector3(sx * gw * 0.5, 0.02, gd + 0.008), Vector3(sx * gw * 0.7, -0.008, gd + 0.01), Vector3(sx * (gw * 0.8), -0.034, gd + 0.008)], [0.0106, 0.0122, 0.0104])
	_sweep(stg, hp[0], hp[1], 0.58, true, 8, true, Vector3(0.0, 0.0, 1.0))
	# webbing: a thin wide fold from the index bone to the thumb's knuckle, so the thumb grows out
	# of the hand instead of out of the wrist
	var wa: Vector3 = (bones[0] as Vector3) + Vector3(-sx * 0.003, 0.004, 0.006)
	var wb: Vector3 = (T[0] as Vector3).lerp(T[1], 0.8)
	var wpl := _limb([wa, (wa + wb) * 0.5 + Vector3(0.0, 0.004, 0.002), wb], [0.011, 0.0125, 0.0095])
	_sweep(stg, wpl[0], wpl[1], 0.32, true, 7, true)
	return [stg.commit(), sts.commit(), stp.commit()]

# A gripping hand. Local frame: Y runs along the gripped object, the heel of the
# palm sits behind it (+Z), the palm on the `sx` side (+1 right hand, -1 left),
# fingers wrap round the front (-Z) to the far side. gw / gd are the half width
# and half depth of whatever is held. The forearm is its own node (Arm) so the
# rig can keep it pointed at the elbow while the hand moves.
# o: "thumb" = "palm" lays the thumb along the palm side (handgun support hand), "thumb_y" lifts
#    the thumb along the grip, "wrist" = material of the wrist strap (rarity cloth on handguns).
static func _hand(parent: Node3D, nm: String, pos: Vector3, bas: Basis, sx: float, gw := 0.015, gd := 0.022, trigger := false, wrap_deg := 205.0, o := {}) -> Node3D:
	var h := Node3D.new()
	h.name = nm
	h.transform = Transform3D(bas, pos)
	parent.add_child(h)
	var gl := _glove()
	var sk := _skin()
	var fr := 0.0076
	var key := "hand3_%d" % str([gw, gd, trigger, wrap_deg, sx, o.get("thumb", ""), o.get("thumb_y", 0.0), o.get("thumb_in", 0.0)]).hash()
	if not _meshes.has(key):
		_meshes[key] = _hand_meshes(sx, gw, gd, trigger, wrap_deg, fr, o)
	var hm: Array = _meshes[key]
	_mi(h, hm[0], gl)
	_mi(h, hm[1], sk)
	_mi(h, hm[2], _glove_pad())
	# wrist + forearm, built along +Z from the wrist
	var arm := Node3D.new()
	arm.name = "Arm"
	arm.position = Vector3(sx * (gw + 0.013), -0.006, 0.08)
	arm.set_meta("sx", sx)
	h.add_child(arm)
	lathe(arm, [-0.02, 0.0, -0.02, 0.022, -0.004, 0.029, 0.05, 0.031], sk, Vector3.ZERO, 12, 60.0)
	lathe(arm, [-0.012, 0.03, -0.008, 0.0345, 0.034, 0.0358, 0.042, 0.0335], gl, Vector3.ZERO, 12)   # glove cuff, under the wrap
	lathe(arm, [-0.016, 0.0318, -0.0145, 0.0362, -0.0085, 0.0366, -0.007, 0.0346], _glove_pad(), Vector3.ZERO, 12, 50.0)   # cuff hem
	var wm: Material = o.get("wrist", null)
	if wm != null:
		# a dyed rag knotted round the wrist instead of the strap
		lathe(arm, [0.0, 0.0366, 0.002, 0.0384, 0.02, 0.0392, 0.023, 0.0372], wm, Vector3.ZERO, 12, 30.0)
		_rag(arm, Vector3(0.0, 0.039, 0.012), wm, 7, 0.05, false)
	else:
		lathe(arm, [0.004, 0.0365, 0.004, 0.0378, 0.016, 0.0378, 0.016, 0.0365], _leather(), Vector3.ZERO, 12)
		box(arm, Vector3(0.014, 0.004, 0.016), Vector3(0, 0.038, 0.01), _bare(), Vector3.ZERO, 0.001)   # buckle
	_mi(arm, _arm_wrap_mesh(), _wrap())
	lathe(arm, [0.196, 0.038, 0.2, 0.052, 0.222, 0.054, 0.23, 0.048, 0.66, 0.066, 0.66, 0.0], _sleeve(), Vector3.ZERO, 12, 50.0)
	return h

# Cloth strip wound round the forearm from the elbow down to the wrist. Each turn lies over the
# one before it, so every raised edge faces the elbow (and the camera); the loose end flaps off
# the top of the wrist.
static func _arm_wrap_mesh() -> ArrayMesh:
	if _meshes.has("arm_wrap"):
		return _meshes["arm_wrap"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var z0 := 0.03
	var z1 := 0.205
	var pitch := 0.019
	var wd := 0.025
	var th := 0.0016
	var per := 14
	var steps := int(ceil((z1 - z0 - wd) / pitch * per))
	var prev: Array = []
	for i in steps + 1:
		var s := float(i) / per
		var a := s * TAU + PI * 0.5
		var zc := z0 + wd * 0.5 + s * pitch
		var jit := 1.0 + 0.03 * sin(s * 2.3 + 0.7) + 0.02 * sin(a * 2.0 + s)
		var c := Vector3(cos(a), sin(a), 0.0)
		var za := zc - wd * 0.5
		var zb := zc + wd * 0.5
		var ra := (0.0335 + za * 0.03) * jit
		var rb := (0.0335 + zb * 0.03) * jit + th
		var rmid := (ra + rb) * 0.5 + 0.0004
		var n_out := (c - Vector3(0, 0, (rb - ra) / wd)).normalized()
		var cur := [c * ra + Vector3(0, 0, za), c * rmid + Vector3(0, 0, zc), c * rb + Vector3(0, 0, zb), c * (rb - th * 0.85) + Vector3(0, 0, zb), n_out]
		if not prev.is_empty():
			var pn: Vector3 = prev[4]
			_quad_c(st, prev[0], prev[1], cur[1], cur[0], pn, pn, n_out, n_out, C_FLAT, C_FLAT, C_FLAT, C_FLAT)
			_quad_c(st, prev[1], prev[2], cur[2], cur[1], pn, pn, n_out, n_out, C_FLAT, C_EDGE, C_EDGE, C_FLAT)
			_quad_c(st, prev[2], prev[3], cur[3], cur[2], Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK, C_EDGE, C_EDGE, C_EDGE, C_EDGE)
		prev = cur
	# loose end: a short flap peeling off the top of the wrist, frayed
	var fa := PI * 0.5 - 0.3
	var cd := Vector3(cos(fa), sin(fa), 0.0)
	var tg := Vector3(-sin(fa), cos(fa), 0.0)
	var r0 := 0.0335 + (z0 + 0.012) * 0.03 + th
	var rows: Array = []
	for j in 4:
		var u := float(j) / 3.0
		var pc := cd * (r0 + u * u * 0.0065) + tg * (u * 0.026) + Vector3(0, 0, z0 + 0.012 - u * 0.004)
		var hw := 0.0085 * (1.0 - u * 0.3)
		rows.append([pc - Vector3(0, 0, hw), pc + Vector3(0, 0, hw)])
	for j in 3:
		for sgn in [1.0, -1.0]:
			var nn: Vector3 = cd * sgn
			_quad_c(st, rows[j][0], rows[j][1], rows[j + 1][1], rows[j + 1][0], nn, nn, nn, nn, C_FLAT, C_FLAT, C_EDGE, C_EDGE)
	for q in 3:
		var ea: Vector3 = (rows[3][0] as Vector3).lerp(rows[3][1], q / 3.0)
		var eb: Vector3 = (rows[3][0] as Vector3).lerp(rows[3][1], (q + 1) / 3.0)
		var tip: Vector3 = ea.lerp(eb, 0.5) + tg * (0.003 + 0.003 * ((q * 2) % 3))
		for sgn in [1.0, -1.0]:
			_tri_c(st, ea, eb, tip, cd * sgn, cd * sgn, cd * sgn, C_EDGE, C_EDGE, C_EDGE)
	var m := st.commit()
	_meshes["arm_wrap"] = m
	return m

# Merge unnamed sibling meshes that share a material and vertex format into one mesh, node by
# node, so every moving part (Mag, Bolt, Pump, hands, arms, dangles) keeps its own pieces but a
# whole gun draws in a few dozen calls instead of a couple of hundred.
static func _merge_static(node: Node3D) -> void:
	for c in node.get_children():
		if c is Node3D and not (c is MeshInstance3D):
			_merge_static(c)
	var groups := {}
	var order: Array = []
	for c in node.get_children():
		var mi := c as MeshInstance3D
		if mi == null or mi.mesh == null or mi.get_child_count() > 0 or not String(mi.name).begins_with("@"):
			continue
		if mi.mesh.get_surface_count() != 1 or mi.material_override == null or mi.basis.determinant() < 0.0:
			continue
		# SurfaceTool.append_from transforms normals by the basis, which is wrong for squashed parts
		var sc := mi.basis.get_scale()
		if absf(sc.x - sc.y) > 0.001 or absf(sc.y - sc.z) > 0.001:
			continue
		var fmt := -1                 # every PrimitiveMesh shares one layout (normals, uv, tangents)
		if mi.mesh is ArrayMesh:
			fmt = int((mi.mesh as ArrayMesh).surface_get_format(0)) & int(Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_COLOR | Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_TANGENT)
		var key := "%d_%d" % [mi.material_override.get_instance_id(), fmt]
		if not groups.has(key):
			groups[key] = []
			order.append(key)
		groups[key].append(mi)
	for key in order:
		var list: Array = groups[key]
		if list.size() < 2:
			continue
		var st := SurfaceTool.new()
		for m in list:
			var mi2 := m as MeshInstance3D
			st.append_from(mi2.mesh, 0, mi2.transform)
		var merged := MeshInstance3D.new()
		merged.mesh = st.commit()
		merged.material_override = (list[0] as MeshInstance3D).material_override
		merged.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for m in list:
			node.remove_child(m)
			(m as Node).free()
		node.add_child(merged)

static func _rel(node: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node3D = node
	while n != null and n != root:
		xf = n.transform * xf
		n = n.get_parent() as Node3D
	return xf

static func _arms_of(root: Node3D) -> Array:
	if not root.has_meta("arms"):
		root.set_meta("arms", root.find_children("Arm", "Node3D", true, false))
	return root.get_meta("arms")

# Point every forearm at its elbow. root_in_view: the model root's transform in view space.
static func aim_arms(root: Node3D, root_in_view: Transform3D) -> void:
	for a in _arms_of(root):
		var arm := a as Node3D
		if not is_instance_valid(arm):
			continue
		var hand := arm.get_parent() as Node3D
		var hx := root_in_view * _rel(hand, root)
		var wrist := hx * arm.position
		var elbow: Vector3 = arm.get_meta("elbow", ELBOW_R if float(arm.get_meta("sx", 1.0)) > 0.0 else ELBOW_L)
		var hb := hx.basis.orthonormalized()
		var z := (hb.inverse() * (elbow - wrist)).normalized()
		var up := Vector3.UP if absf(z.y) < 0.92 else Vector3.BACK
		var x := up.cross(z).normalized()
		arm.basis = Basis(x, z.cross(x), z)

# Basis for a hand cupping something that runs along the barrel: heel of the palm
# `heel_deg` round from straight down toward the shooter's left.
static func _cup(heel_deg: float, yaw := 0.0) -> Basis:
	var a := deg_to_rad(heel_deg)
	var z := Vector3(-sin(a), -cos(a), 0)
	var y := Vector3(0, 0, -1)
	var b := Basis(y.cross(z), y, z)
	return b * Basis(Vector3.BACK, yaw) if yaw != 0.0 else b

static func _grip(rake: float, roll := 0.0, yaw := 0.0) -> Basis:
	return Basis.from_euler(Vector3(-rake, yaw, roll))

# ---------------- detail kits ----------------
static func ring(parent: Node3D, ri: float, ro: float, z0: float, z1: float, m: Material, pos := Vector3.ZERO, segs := 14) -> void:
	lathe(parent, [z0, ri, z0, ro, z1, ro, z1, ri], m, pos, segs)
	_mi(parent, _flip_tube(ri, z0, z1, segs), m, pos)

static func _flip_tube(r: float, z0: float, z1: float, segs: int) -> ArrayMesh:
	var key := "ft_%.4f_%.4f_%.4f_%d" % [r, z0, z1, segs]
	if _meshes.has(key):
		return _meshes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in segs:
		var a0 := TAU * k / segs
		var a1 := TAU * (k + 1) / segs
		var c0 := Vector2(cos(a0), sin(a0))
		var c1 := Vector2(cos(a1), sin(a1))
		var n0 := Vector3(-c0.x, -c0.y, 0)
		var n1 := Vector3(-c1.x, -c1.y, 0)
		_quad_c(st, Vector3(c0.x * r, c0.y * r, z0), Vector3(c1.x * r, c1.y * r, z0), Vector3(c1.x * r, c1.y * r, z1), Vector3(c0.x * r, c0.y * r, z1), n0, n1, n1, n0, C_CAV, C_CAV, C_CAV, C_CAV)
	var m := st.commit()
	_meshes[key] = m
	return m

# Picatinny-ish rail: base strip + teeth.
static func _rail(p: Node3D, z0: float, z1: float, y: float, w: float, m: Material) -> void:
	var len := absf(z1 - z0)
	box(p, Vector3(w, 0.006, len), Vector3(0, y, (z0 + z1) * 0.5), m, Vector3.ZERO, 0.001)
	var n := int(len / 0.0105)
	for i in n:
		# sharp teeth: no worn rims, so the rail doesn't read as a bright ladder under a scope
		box(p, Vector3(w * 1.12, 0.005, 0.0055), Vector3(0, y + 0.005, minf(z0, z1) + 0.006 + i * 0.0105), m, Vector3.ZERO, 0.0)

# Bolt / rivet head on a side face.
static func _screw(p: Node3D, pos: Vector3, r := 0.0035, m: Material = null) -> void:
	var s := cyl(p, r, 0.003, pos, m if m != null else _bare(), false, r * 0.8, 6)
	s.rotation = Vector3(0, 0, PI / 2.0)

static func _trigger(p: Node3D, z: float, y: float, m: Material, len := 0.062, drop := 0.036) -> void:
	# strap guard: front leg, belly, rear leg; then the trigger blade
	strap(p, [z - len + 0.006, y, z - len, y - drop * 0.45, z - len + 0.01, y - drop, z - 0.012, y - drop, z, y - drop * 0.5, z + 0.002, y], 0.0035, 0.012, m)
	plate(p, [z - 0.024, y + 0.002, z - 0.018, y + 0.002, z - 0.021, y - drop * 0.42, z - 0.026, y - drop * 0.7, z - 0.03, y - drop * 0.68, z - 0.026, y - drop * 0.36], 0.006, _bare(), Vector3.ZERO, 0.001)

static func _serrations(p: Node3D, z0: float, count: int, h: float, y: float, w: float, pitch := 0.005, slant := 0.0) -> void:
	for i in count:
		for sx in [-1.0, 1.0]:
			box(p, Vector3(0.0016, h, pitch * 0.5), Vector3(sx * w * 0.5, y, z0 + i * pitch), _dark(), Vector3(slant, 0, 0), 0.0)

static func _bore(p: Node3D, z: float, y: float, r: float) -> void:
	cyl(p, r, 0.012, Vector3(0, y, z + 0.0055), _dark(), true, -1.0, 10)

# Slotted muzzle brake welded from pipe.
static func _brake(p: Node3D, z: float, y: float, r: float, m: Material = null) -> void:
	var mm: Material = m if m != null else _steel()
	lathe(p, [z + 0.012, r * 0.62, z + 0.008, r, z - 0.05, r, z - 0.056, r * 0.8, z - 0.056, r * 0.5], mm, Vector3(0, y, 0), 12)
	for i in 3:
		for sx in [-1.0, 1.0]:
			box(p, Vector3(0.004, r * 1.0, 0.008), Vector3(sx * r * 0.92, y, z - 0.008 - i * 0.014), _dark(), Vector3.ZERO, 0.0)
		box(p, Vector3(r * 0.9, 0.004, 0.008), Vector3(0, y + r * 0.92, z - 0.008 - i * 0.014), _dark(), Vector3.ZERO, 0.0)
	_bore(p, z - 0.056, y, r * 0.5)

# Wrap of tape / cloth round a box section.
static func _band(p: Node3D, half_w: float, half_h: float, z: float, y: float, len: float, m: Material, rot := Vector3.ZERO) -> void:
	box(p, Vector3(half_w * 2.0 + 0.0032, half_h * 2.0 + 0.0032, len), Vector3(0, y, z), m, rot, minf(half_w, half_h) * 0.45)

# Lumpy weld bead between two points.
static func _weld(p: Node3D, a: Vector3, b: Vector3, r := 0.0022) -> void:
	var pts: Array = []
	var n := maxi(2, int(a.distance_to(b) / 0.0035))
	for i in n + 1:
		pts.append(a.lerp(b, float(i) / n))
	tube(p, pts, r, _scrap(), 5, 0.9)

# Scratched tally marks on a side face (x = sx * half width).
static func _tally(p: Node3D, x: float, y: float, z: float, count: int) -> void:
	for i in count:
		var slash := i % 5 == 4
		box(p, Vector3(0.0008, 0.002 if slash else 0.012, 0.03 if slash else 0.0014), Vector3(x, y, z - i * 0.0045 + (0.008 if slash else 0.0)), _alu(), Vector3(0.5 if slash else 0.08 * sin(i * 3.1), 0, 0), 0.0)

# A strip of rag knotted on; the loose ends swing (ViewRig drives nodes named Dangle*).
# Each tail is a thin ribbon bent over four segments, twisted, with a frayed end.
static func _rag(p: Node3D, pos: Vector3, m: Material, idx := 0, len := 0.085, dangle := true) -> void:
	_mi(p, _knot_mesh(), m, pos)
	for k in 2:
		var piv := Node3D.new()
		piv.name = ("Dangle%d" if dangle else "Tail%d") % (idx * 2 + k)
		piv.position = pos + Vector3(0, -0.004, 0)
		piv.rotation = Vector3(0.12 - k * 0.3, 0, 0.1 - k * 0.16)
		piv.set_meta("len", len)
		p.add_child(piv)
		_mi(piv, _ribbon_mesh(len * (1.0 - k * 0.28), k), m)

static func _knot_mesh() -> ArrayMesh:
	if _meshes.has("rag_knot"):
		return _meshes["rag_knot"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_sweep(st, [Vector3(-0.0085, 0.0, 0.0), Vector3(-0.003, 0.0012, 0.001), Vector3(0.003, -0.0006, -0.001), Vector3(0.0085, 0.0, 0.0)], [0.004, 0.0068, 0.0062, 0.0038], 0.75, true, 7)
	var m := st.commit()
	_meshes["rag_knot"] = m
	return m

# Hanging cloth tail along -Y: ~0.8 mm thick, both faces, bent and twisted, ragged end.
static func _ribbon_mesh(l: float, var_k: int) -> ArrayMesh:
	var key := "ribbon_%.3f_%d" % [l, var_k]
	if _meshes.has(key):
		return _meshes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 4
	var sg := 1.0 if var_k == 0 else -1.0
	var cs: Array = []
	var acr: Array = []
	for j in n + 1:
		var u := float(j) / n
		var tw := (0.15 + 0.6 * u) * sg
		acr.append(Vector3(sin(tw), 0.0, cos(tw)))
		cs.append(Vector3(0.0025 * sin(u * 5.0 + var_k * 2.0) + u * u * 0.004 * sg, -l * u, 0.003 * sin(u * 3.7 + var_k) + u * 0.005))
	var rows: Array = []
	for j in n + 1:
		var tan: Vector3 = (cs[mini(j + 1, n)] as Vector3) - (cs[maxi(j - 1, 0)] as Vector3)
		var nrm: Vector3 = (acr[j] as Vector3).cross(tan).normalized()
		var hw := 0.0085 * (1.0 - 0.3 * float(j) / n)
		rows.append([(cs[j] as Vector3) - (acr[j] as Vector3) * hw, (cs[j] as Vector3) + (acr[j] as Vector3) * hw, nrm])
	for j in n:
		var ce := C_EDGE if j == n - 1 else C_FLAT
		for s in [1.0, -1.0]:
			var na: Vector3 = (rows[j][2] as Vector3) * s
			var nb: Vector3 = (rows[j + 1][2] as Vector3) * s
			var oa := na * 0.0004
			var ob := nb * 0.0004
			_quad_c(st, (rows[j][0] as Vector3) + oa, (rows[j][1] as Vector3) + oa, (rows[j + 1][1] as Vector3) + ob, (rows[j + 1][0] as Vector3) + ob, na, na, nb, nb, C_FLAT, C_FLAT, ce, ce)
	# frayed end: three ragged tongues
	for q in 3:
		var ea: Vector3 = (rows[n][0] as Vector3).lerp(rows[n][1], q / 3.0)
		var eb: Vector3 = (rows[n][0] as Vector3).lerp(rows[n][1], (q + 1) / 3.0)
		var tip: Vector3 = ea.lerp(eb, 0.5) + Vector3(0.0, -l * (0.05 + 0.045 * float((q * 2 + var_k) % 3)), 0.0)
		for s in [1.0, -1.0]:
			var nn: Vector3 = (rows[n][2] as Vector3) * s
			_tri_c(st, ea + nn * 0.0004, eb + nn * 0.0004, tip + nn * 0.0004, nn, nn, nn, C_EDGE, C_EDGE, C_EDGE)
	var m := st.commit()
	_meshes[key] = m
	return m

# Dog tag on a bead chain.
static func _charm(p: Node3D, pos: Vector3, idx: int, m: Material) -> void:
	var piv := Node3D.new()
	piv.name = "Dangle%d" % idx
	piv.position = pos
	piv.set_meta("len", 0.06)
	p.add_child(piv)
	tube(piv, [Vector3.ZERO, Vector3(0.001, -0.016, 0.001), Vector3(0, -0.034, 0)], 0.0011, _bare(), 4, 0.6)
	plate(piv, [-0.008, -0.034, 0.008, -0.034, 0.009, -0.058, 0.004, -0.064, -0.004, -0.064, -0.009, -0.058], 0.0016, m, Vector3.ZERO, 0.0005)

# Rifle round with a brass case. Lies along -Z.
static func _round(p: Node3D, pos: Vector3, len := 0.055, r := 0.0048, rot := Vector3.ZERO) -> MeshInstance3D:
	return lathe(p, [0.0, 0.0, 0.0, r * 1.05, -0.002, r * 1.05, -0.0025, r, -len * 0.62, r, -len * 0.7, r * 0.68, -len * 0.78, r * 0.66, -len, r * 0.2, -len, 0.0], _brass(), pos, 8, 40.0, rot)

# Shotshell: tarnished brass base, a sun-faded paper/plastic hull (old red, or olive green when
# tone == 1), scuffed and grubby, crimp at the end.
static func _shell(p: Node3D, pos: Vector3, rot := Vector3.ZERO, tone := 0) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	n.rotation = rot
	p.add_child(n)
	var br := gm("brass_old", K_METAL, Color(0.46, 0.33, 0.13), {"metal": 0.9, "rough": 0.5, "rust": 0.3, "wear": 0.8, "wear_col": Color(0.74, 0.58, 0.3), "rust_col": Color(0.1, 0.14, 0.1), "grime": 0.75})
	var hull := gm("hull_g", K_POLY, Color(0.12, 0.15, 0.085), {"rough": 0.86, "wear": 1.4, "wear_col": Color(0.36, 0.38, 0.28), "grime": 0.8}) if tone == 1 \
		else gm("hull", K_POLY, Color(0.25, 0.065, 0.045), {"rough": 0.86, "wear": 1.4, "wear_col": Color(0.46, 0.3, 0.24), "grime": 0.8})
	lathe(n, [0.0, 0.0, 0.0, 0.0094, -0.0026, 0.0094, -0.0026, 0.0088, -0.011, 0.0088], br, Vector3.ZERO, 10)
	lathe(n, [-0.011, 0.0087, -0.048, 0.0087, -0.051, 0.0072, -0.051, 0.0], hull, Vector3.ZERO, 10)
	return n

# Glowing reticle dot/ring that sits on the sight line.
static func _reticle(p: Node3D, pos: Vector3, ring_r := 0.0, col := Color(1.0, 0.22, 0.1)) -> void:
	if ring_r > 0.0:
		var tm := TorusMesh.new()
		tm.inner_radius = ring_r * 0.8
		tm.outer_radius = ring_r
		tm.rings = 20
		tm.ring_segments = 6
		_mi(p, tm, glow(col, 5.0), pos, Vector3(PI / 2.0, 0, 0))
	ball(p, 0.0009, pos, glow(col, 8.0))

# Scavenged tube red dot held on with hose clamps. Returns the sight-line height.
static func _reddot(gun: Node3D, z: float, y: float) -> float:
	var sy := y + 0.0225
	var c := Vector3(0, sy, 0)
	plate(gun, [z + 0.03, y - 0.002, z + 0.03, y + 0.004, z + 0.024, y + 0.008, z - 0.024, y + 0.008, z - 0.03, y + 0.004, z - 0.03, y - 0.002], 0.018, _scrap(), Vector3.ZERO, 0.002)
	ring(gun, 0.0128, 0.0158, z - 0.04, z + 0.04, _park(), c, 16)
	ring(gun, 0.0136, 0.0176, z - 0.05, z - 0.04, _park(), c, 16)
	ring(gun, 0.0136, 0.0172, z + 0.04, z + 0.047, _rubber(), c, 16)
	for cz in [z - 0.022, z + 0.022]:
		lathe(gun, [cz - 0.0035, 0.016, cz - 0.0035, 0.017, cz + 0.0035, 0.017, cz + 0.0035, 0.016], _bare(), c, 16)
		box(gun, Vector3(0.01, 0.006, 0.008), Vector3(0.016, sy + 0.007, cz), _bare(), Vector3(0, 0, -0.5), 0.002)
	lathe(gun, [-0.008, 0.0, -0.008, 0.0065, 0.0, 0.0065, 0.003, 0.005, 0.003, 0.0], _park(), Vector3(0.017, sy, z + 0.004), 10, 30.0, Vector3(0, PI / 2.0, 0))
	cyl(gun, 0.0128, 0.0012, Vector3(0, sy, z - 0.036), _glass(Color(0.3, 0.1, 0.06, 0.14), 0.5), true, -1.0, 16)
	cyl(gun, 0.0128, 0.0012, Vector3(0, sy, z + 0.036), _glass(Color(0.08, 0.14, 0.16, 0.08), 0.7), true, -1.0, 16)
	_reticle(gun, Vector3(0, sy, z - 0.035))
	return sy

# Open reflex window with a battered hood.
static func _reflex(gun: Node3D, z: float, y: float) -> float:
	var sy := y + 0.026
	box(gun, Vector3(0.03, 0.01, 0.046), Vector3(0, y + 0.005, z), _park(), Vector3.ZERO, 0.002)
	for sx in [-1.0, 1.0]:
		plate(gun, [z - 0.016, y + 0.008, z + 0.014, y + 0.008, z + 0.01, y + 0.03, z - 0.004, y + 0.046, z - 0.016, y + 0.046], 0.0035, _park(), Vector3(sx * 0.0152, 0, 0), 0.001)
	box(gun, Vector3(0.034, 0.004, 0.014), Vector3(0, y + 0.046, z - 0.009), _park(), Vector3.ZERO, 0.0012)
	box(gun, Vector3(0.027, 0.034, 0.0016), Vector3(0, y + 0.027, z - 0.013), _glass(Color(0.32, 0.16, 0.08, 0.14), 0.6), Vector3.ZERO, 0.0)
	box(gun, Vector3(0.009, 0.009, 0.014), Vector3(0.021, y + 0.012, z + 0.006), _etape(), Vector3.ZERO, 0.002)
	_reticle(gun, Vector3(0, sy, z - 0.0145))
	return sy

# Post front sight between two ears.
static func _front_post(p: Node3D, z: float, y: float, h: float, m: Material, pw := 0.0024) -> void:
	box(p, Vector3(0.018, 0.008, 0.016), Vector3(0, y + 0.004, z), m, Vector3.ZERO, 0.002)
	for sx in [-1.0, 1.0]:
		plate(p, [z - 0.007, y + 0.006, z + 0.007, y + 0.006, z + 0.004, y + h + 0.006, z - 0.004, y + h + 0.006], 0.0028, m, Vector3(sx * (0.0085 + pw - 0.0024), 0, 0), 0.0008)
	box(p, Vector3(pw, h - 0.002, 0.0024), Vector3(0, y + 0.006 + (h - 0.002) * 0.5, z), _bare(), Vector3.ZERO, 0.0004)
	if pw > 0.0024:
		# a dab of chipped white paint on the tip so it finds the eye in the notch
		box(p, Vector3(pw + 0.0004, 0.003, 0.0028), Vector3(0, y + h + 0.0025, z), _paint("postdot", Color(0.62, 0.6, 0.5)), Vector3.ZERO, 0.0)

static func _finish(root: Node3D) -> Node3D:
	_merge_static(root)
	var rm0 := _rarity_mat({"rarity": 0})
	var sk0 := _skin()
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mo := (n as MeshInstance3D).material_override
		if mo == rm0:
			n.set_meta("rar", true)
		elif mo == sk0:
			n.set_meta("skin", true)
	# the weapon has its own projection, so the engine's frustum test cannot be trusted;
	# it lives on its own render layer so only the viewmodel fill light touches it
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		(n as GeometryInstance3D).extra_cull_margin = 64.0
		(n as GeometryInstance3D).layers = VM_LAYER
	return root

# The crossbow's bolt for the world (in flight, stuck in walls): the same build as the loaded one.
static func world_bolt() -> Node3D:
	var prev := fov_on
	fov_on = false
	var root := Node3D.new()
	var shaft := _shaft()
	lathe(root, [0.2, 0.0, 0.2, 0.0042, -0.18, 0.0042], shaft, Vector3.ZERO, 8)
	lathe(root, [-0.18, 0.0046, -0.192, 0.0046, -0.192, 0.0], _steel(), Vector3.ZERO, 8)
	for k in 2:
		plate(root, [-0.188, 0.0, -0.224, 0.0, -0.192, 0.011], 0.0012, _bare(), Vector3.ZERO, 0.0, 34.0, Vector3(0, 0, k * PI / 2.0))
		plate(root, [-0.188, 0.0, -0.224, 0.0, -0.192, -0.011], 0.0012, _bare(), Vector3.ZERO, 0.0, 34.0, Vector3(0, 0, k * PI / 2.0))
	for k in 3:
		plate(root, [0.19, 0.004, 0.135, 0.004, 0.15, 0.015, 0.186, 0.015], 0.0012, _fletch(), Vector3.ZERO, 0.0, 34.0, Vector3(0, 0, TAU * k / 3.0))
	fov_on = prev
	for g in root.find_children("*", "GeometryInstance3D", true, false):
		(g as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return root

# A held item's model for use in the world (thrown grenades and bottles): normal projection,
# normal layer, casting shadows, no hand.
static func world_item(kind: String) -> Node3D:
	var prev := fov_on
	fov_on = false
	var n := build_item(kind)
	fov_on = prev
	var rh := n.get_node_or_null("RH")
	if rh != null:
		rh.free()
	for g in n.find_children("*", "GeometryInstance3D", true, false):
		(g as GeometryInstance3D).layers = 1
		(g as GeometryInstance3D).extra_cull_margin = 0.0
		(g as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return n

# A fresh copy of a finished prototype with its node references rebuilt.
static func _instance(proto: Node3D, e: Dictionary) -> Node3D:
	var root := proto.duplicate() as Node3D
	root.remove_meta("arms")
	var rm: Material = _rarity_mat(e) if int(e.get("rarity", 0)) != 0 else null
	var sk: Material = _survivor_skin()
	if rm != null or sk != null:
		for n in root.find_children("*", "MeshInstance3D", true, false):
			if rm != null and n.has_meta("rar"):
				(n as MeshInstance3D).material_override = rm
			elif sk != null and n.has_meta("skin"):
				(n as MeshInstance3D).material_override = sk
	var dangles: Array = []
	for n in root.find_children("Dangle*", "Node3D", true, false):
		n.set_meta("rest", (n as Node3D).rotation)
		dangles.append(n)
	root.set_meta("dangles", dangles)
	var hip: Vector3 = root.get_meta("hip", Vector3(0.17, -0.15, -0.36))
	aim_arms(root, Transform3D(Basis.from_euler(root.get_meta("hip_rot", Vector3.ZERO)), hip))
	return root

# ---------------- guns ----------------
const GUN_IDS := ["pistol", "revolver", "smg", "ar", "shotgun", "dmr", "sniper", "lmg", "crossbow"]

static func build(e: Dictionary) -> Node3D:
	var hushed: bool = "hushed" in e.get("perks", [])
	var key := "g_%s_%d_%d" % [e.get("id", "pistol"), int(hushed), int(fov_on)]
	if not _proto.has(key):
		_proto[key] = _build_gun({"id": e.get("id", "pistol"), "rarity": 0, "perks": ["hushed"] if hushed else []})
	return _instance(_proto[key], e)

# Build prototypes ahead of time (loading screen) so the first equip never hitches.
static func warm(kind: String, id: String) -> void:
	match kind:
		"gun": build({"id": id}).free()
		"gun_hushed": build({"id": id, "perks": ["hushed"]}).free()
		"melee": build_melee({"id": id}).free()
		_: build_item(id).free()

# Free the cached prototypes (they live outside the tree) before the engine shuts down.
static func release() -> void:
	for k in _proto:
		var n = _proto[k]
		if is_instance_valid(n):
			(n as Node).free()
	_proto.clear()

static func _build_gun(e: Dictionary) -> Node3D:
	var id: String = e.get("id", "pistol")
	var root := Node3D.new()
	root.name = "VM_" + id
	var gun := _node(root, "Gun")
	var mag := _node(gun, "Mag")
	var rm := _rarity_mat(e)
	match id:
		"pistol": _pistol(root, gun, mag, rm)
		"revolver": _revolver(root, gun, mag, rm)
		"smg": _smg(root, gun, mag, rm)
		"ar": _ar(root, gun, mag, rm)
		"shotgun": _shotgun(root, gun, mag, rm)
		"dmr": _rifle(root, gun, mag, rm, false)
		"sniper": _rifle(root, gun, mag, rm, true)
		"lmg": _lmg(root, gun, mag, rm)
		"crossbow": _crossbow(root, gun, mag, rm)
		_: _pistol(root, gun, mag, rm)
	if "hushed" in e.get("perks", []):
		_suppressor(gun)
	if mag.get_meta("reload_only", false):
		mag.visible = false
	return _finish(root)

# Oil-filter suppressor screwed on with a pipe adapter.
static func _suppressor(gun: Node3D) -> void:
	var muz := gun.get_node("Muzzle") as Node3D
	var p := muz.position
	# pipe nipple threaded onto the muzzle, a hex coupling, a worm-drive hose clamp
	lathe(gun, [0.02, 0.0105, 0.0, 0.0122, -0.016, 0.0122, -0.016, 0.0], _bare(), p, 12)
	lathe(gun, [-0.004, 0.0, -0.004, 0.0158, -0.012, 0.0158, -0.012, 0.0], _scrap(), p, 6, 30.0)
	ring(gun, 0.0122, 0.0137, 0.003, 0.011, _bare(), p, 14)
	box(gun, Vector3(0.0062, 0.0042, 0.009), p + Vector3(0.0, 0.0148, 0.007), _bare(), Vector3.ZERO, 0.001)
	# the oil filter: faded, rusting paint, one dented station, ribbed pleat seams
	var can := gm("filter", K_METAL, Color(0.34, 0.225, 0.1), {"metal": 0.2, "rough": 0.7, "rust": 0.62, "grime": 0.85, "wear": 1.5})
	lathe(gun, [-0.012, 0.0, -0.012, 0.026, -0.016, 0.03, -0.058, 0.03, -0.062, 0.0276, -0.07, 0.0274, -0.074, 0.03, -0.118, 0.03, -0.118, 0.0], can, p, 16)
	for z in [-0.03, -0.046, -0.084, -0.102]:
		lathe(gun, [z, 0.0303, z - 0.003, 0.0311, z - 0.006, 0.0303], _scrap(), p, 16, 10.0)
	# tape round the can, and soot at the muzzle end, darkest at the cap
	lathe(gun, [-0.086, 0.0301, -0.086, 0.0317, -0.11, 0.0317, -0.11, 0.0301], _tape(), p, 16)
	lathe(gun, [-0.118, 0.0, -0.118, 0.03, -0.132, 0.03, -0.132, 0.0], gm("soot1", K_METAL, Color(0.13, 0.1, 0.075), {"metal": 0.15, "rough": 0.85, "rust": 0.45, "grime": 0.8, "wear": 0.6}), p, 16)
	lathe(gun, [-0.132, 0.0, -0.132, 0.03, -0.14, 0.03, -0.146, 0.026, -0.146, 0.0], gm("soot", K_METAL, Color(0.035, 0.032, 0.03), {"metal": 0.1, "rough": 0.95, "rust": 0.2, "grime": 0.9, "wear": 0.4}), p, 16)
	_bore(gun, p.z - 0.146, p.y, 0.007)
	muz.position.z -= 0.15

# --- Scrap AR: an AK-pattern mongrel. Stamped receiver, wired-up wood, taped banana mag.
static func _ar(root: Node3D, gun: Node3D, mag: Node3D, rm: Material) -> void:
	var st := _park()
	var by := 0.03
	# receiver + ribbed top cover
	plate(gun, [0.075, 0.006, 0.078, 0.03, 0.06, 0.05, -0.2, 0.05, -0.205, 0.04, -0.205, 0.002, -0.14, -0.006, 0.0, -0.006, 0.05, 0.0], 0.034, st, Vector3.ZERO, 0.003)
	var cover := _paint("olive", Color(0.16, 0.18, 0.11))
	lathe(gun, [0.058, 0.0, 0.058, 0.0145, 0.05, 0.0168, -0.185, 0.0168, -0.195, 0.014, -0.195, 0.0], cover, Vector3(0, 0.046, 0), 14)
	for i in 3:
		lathe(gun, [-0.02 - i * 0.05, 0.017, -0.023 - i * 0.05, 0.0182, -0.03 - i * 0.05, 0.0182, -0.033 - i * 0.05, 0.017], cover, Vector3(0, 0.046, 0), 14, 10.0)
	box(gun, Vector3(0.026, 0.012, 0.03), Vector3(0, 0.056, -0.212), st, Vector3.ZERO, 0.003)                   # rear sight block
	box(gun, Vector3(0.0015, 0.014, 0.085), Vector3(0.0172, 0.036, -0.075), _dark(), Vector3.ZERO, 0.0)          # bolt slot
	for z in [-0.185, -0.16, 0.04, 0.062]:
		_screw(gun, Vector3(-0.0172, 0.012, z), 0.0034)
		_screw(gun, Vector3(-0.0172, 0.036, z), 0.0028)
	_weld(gun, Vector3(-0.0174, 0.002, -0.13), Vector3(-0.0174, 0.002, -0.02))
	# stamped stiffening rib along the flank, the mag-well dimple, a riveted trunnion strap
	plate(gun, [0.03, 0.023, -0.125, 0.023, -0.128, 0.0265, 0.027, 0.0265], 0.0362, st, Vector3.ZERO, 0.0011)
	plate(gun, [-0.083, 0.004, -0.118, 0.004, -0.122, 0.011, -0.118, 0.017, -0.083, 0.017, -0.079, 0.011], 0.0348, _scrap(), Vector3.ZERO, 0.0018)
	plate(gun, [-0.152, -0.004, -0.2, -0.004, -0.2, 0.044, -0.152, 0.044], 0.0356, _scrap(), Vector3.ZERO, 0.0012)
	for i in 3:
		_screw(gun, Vector3(-0.0181, 0.0 + i * 0.019, -0.172), 0.0024)
	_weld(gun, Vector3(-0.0181, 0.044, -0.152), Vector3(-0.0181, -0.004, -0.152), 0.0018)
	# reciprocating bolt handle: slot on the right, handle laid flat out to the right like an AK's
	# (clear of the optic), a hex nut run onto the threaded end for a knob
	var bolt := _node(gun, "Bolt", Vector3(0, 0, -0.135))
	box(bolt, Vector3(0.012, 0.012, 0.03), Vector3(0.02, 0.037, 0.0), _bare(), Vector3.ZERO, 0.003)
	tube(bolt, [Vector3(0.022, 0.04, 0.0), Vector3(0.031, 0.0405, 0.001), Vector3(0.04, 0.0395, 0.002)], 0.0036, _bare(), 6)
	lathe(bolt, [0.0, 0.0, 0.0, 0.0024, 0.011, 0.0024, 0.011, 0.0], _scrap(), Vector3(0.038, 0.0395, 0.002), 6, 30.0, Vector3(0, PI / 2.0, 0))       # threaded rod end
	lathe(bolt, [0.0, 0.0, 0.0, 0.0066, 0.007, 0.0066, 0.007, 0.0], _scrap(), Vector3(0.04, 0.0395, 0.002), 6, 30.0, Vector3(0, PI / 2.0, 0))       # hex nut
	lathe(bolt, [0.0, 0.0, 0.0, 0.0058, 0.0015, 0.0058, 0.0015, 0.0], _bare(), Vector3(0.0385, 0.0395, 0.002), 10, 30.0, Vector3(0, PI / 2.0, 0))   # washer
	# side-rail optic mount, bent from plate
	plate(gun, [-0.02, 0.012, -0.125, 0.012, -0.13, 0.02, -0.125, 0.03, -0.02, 0.03], 0.004, _scrap(), Vector3(-0.019, 0, 0), 0.001)
	plate(gun, [-0.036, 0.026, -0.108, 0.026, -0.108, 0.064, -0.098, 0.068, -0.046, 0.068, -0.036, 0.064], 0.005, _scrap(), Vector3(-0.0215, 0, 0), 0.0012)
	box(gun, Vector3(0.034, 0.004, 0.062), Vector3(-0.006, 0.066, -0.072), _scrap(), Vector3.ZERO, 0.0012)
	for z in [-0.045, -0.1]:
		_screw(gun, Vector3(-0.0245, 0.02, z), 0.004)
	var sy := _reddot(gun, -0.072, 0.067)
	# wood handguard: lower with palm swell, upper over the gas tube
	var wd := _wood()
	plate(gun, [-0.205, 0.004, -0.205, 0.036, -0.39, 0.034, -0.396, 0.026, -0.396, 0.008, -0.38, -0.004, -0.3, -0.013, -0.225, -0.007], 0.043, wd, Vector3.ZERO, 0.008)
	lathe(gun, [-0.21, 0.0, -0.21, 0.013, -0.216, 0.0158, -0.37, 0.0158, -0.376, 0.013, -0.376, 0.0], wd, Vector3(0, 0.05, 0), 12)
	for z in [-0.212, -0.374]:
		lathe(gun, [z + 0.005, 0.0164, z + 0.005, 0.0172, z - 0.005, 0.0172, z - 0.005, 0.0164], st, Vector3(0, 0.05, 0), 12)
	# wire wrap sized to the lower handguard it holds together, cut end twisted off
	coil(gun, -0.335, -0.373, 0.0232, 0.0222, 7.0, 0.0011, _bare(), Vector3(0, 0.0138, 0), 0.7, true)
	_band(gun, 0.0215, 0.022, -0.238, 0.014, 0.024, rm)
	# barrel, gas block, front sight, slant brake
	lathe(gun, [-0.2, 0.0088, -0.4, 0.0088, -0.4, 0.0078, -0.6, 0.0078], _blued(), Vector3(0, by, 0), 12)
	plate(gun, [-0.398, 0.02, -0.398, 0.058, -0.42, 0.06, -0.446, 0.046, -0.446, 0.02], 0.02, st, Vector3.ZERO, 0.003)
	lathe(gun, [-0.372, 0.006, -0.41, 0.006], _blued(), Vector3(0, 0.052, 0), 10)
	plate(gun, [-0.534, 0.02, -0.534, 0.043, -0.56, 0.043, -0.566, 0.02], 0.016, st, Vector3.ZERO, 0.003)
	_front_post(gun, -0.55, 0.041, 0.03, st)
	tube(gun, [Vector3(0, 0.014, -0.392), Vector3(0, 0.014, -0.6)], 0.0022, _bare(), 6)                           # cleaning rod
	_brake(gun, -0.6, by, 0.0118)
	tube(gun, [Vector3(-0.011, 0.03, -0.425), Vector3(-0.02, 0.026, -0.425), Vector3(-0.022, 0.016, -0.425), Vector3(-0.012, 0.012, -0.425)], 0.0016, _bare(), 5)   # sling loop
	_rag(gun, Vector3(-0.022, 0.021, -0.42), rm, 1, 0.07)        # dyed rag knotted through the sling loop
	# fire control, grip
	_trigger(gun, -0.008, -0.006, st, 0.072, 0.036)
	plate(gun, [-0.066, -0.006, -0.058, -0.006, -0.052, -0.032, -0.06, -0.034], 0.012, st, Vector3.ZERO, 0.0015)   # mag catch
	plate(gun, [-0.004, -0.004, 0.036, -0.004, 0.044, -0.03, 0.074, -0.1, 0.07, -0.112, 0.036, -0.112, 0.028, -0.1, 0.006, -0.04], 0.027, _bake(), Vector3.ZERO, 0.006)
	_band(gun, 0.0135, 0.021, 0.046, -0.07, 0.03, _etape(), Vector3(PI / 2.0 - 0.4, 0, 0))
	# stock: wood, steel butt, rag-wrapped wrist, kill tally
	plate(gun, [0.07, 0.032, 0.07, 0.002, 0.11, -0.012, 0.3, -0.046, 0.306, -0.04, 0.306, 0.02, 0.3, 0.026, 0.12, 0.036], 0.036, wd, Vector3.ZERO, 0.008)
	plate(gun, [0.303, -0.048, 0.31, -0.048, 0.31, 0.025, 0.303, 0.025], 0.037, st, Vector3.ZERO, 0.002)
	_band(gun, 0.018, 0.026, 0.15, 0.004, 0.05, _wrap(), Vector3(-0.17, 0, 0))
	_rag(gun, Vector3(-0.02, -0.004, 0.16), rm, 0, 0.09)
	_band(gun, 0.018, 0.036, 0.262, -0.008, 0.026, _tape(), Vector3(-0.1, 0, 0))
	_tally(gun, -0.0186, 0.012, 0.235, 8)
	# brass upholstery tacks hammered along the stock in a zigzag, and a chipped heel
	for i in 6:
		var tz := 0.112 + i * 0.019
		_screw(gun, Vector3(-0.0184, 0.019 - (tz - 0.1) * 0.15 + (0.006 if i % 2 == 1 else -0.003), tz), 0.0024, _brass())
	plate(gun, [0.285, -0.046, 0.3, -0.046, 0.3, -0.032], 0.0372, _dark(), Vector3.ZERO, 0.0)
	_charm(gun, Vector3(-0.012, 0.014, -0.428), 4, _bare())
	_marker(gun, "Muzzle", Vector3(0, by, -0.66))
	_marker(gun, "Sight", Vector3(0, sy, 0.0))
	_marker(gun, "Eject", Vector3(0.022, 0.04, -0.07))
	# banana magazine: rusty, ribbed, taped
	var cz := -0.288
	var cy := -0.006
	var body: Array = []
	_arc(cz, cy, 0.223, 0.05, -0.8, 8, body)
	_arc(cz, cy, 0.165, -0.8, 0.05, 8, body)
	plate(mag, body, 0.026, _scrap(), Vector3.ZERO, 0.003)
	for rr in [0.181, 0.201]:
		var rib: Array = []
		_arc(cz, cy, rr + 0.006, -0.06, -0.74, 7, rib)
		_arc(cz, cy, rr, -0.74, -0.06, 7, rib)
		plate(mag, rib, 0.0288, _scrap(), Vector3.ZERO, 0.0012)
	var floor_p: Array = []
	_arc(cz, cy, 0.227, -0.785, -0.84, 2, floor_p)
	_arc(cz, cy, 0.161, -0.84, -0.785, 2, floor_p)
	plate(mag, floor_p, 0.03, st, Vector3.ZERO, 0.002)
	var tp: Array = []
	_arc(cz, cy, 0.2245, -0.4, -0.53, 3, tp)
	_arc(cz, cy, 0.1635, -0.53, -0.4, 3, tp)
	plate(mag, tp, 0.0296, _tape(), Vector3.ZERO, 0.0015)
	_marker(gun, "MagGrip", Vector3(0.0, -0.092, -0.112)).basis = _grip(-0.45)
	# the left hand comes over the top, palm on the nut, fingers hooked in front of it
	_marker(gun, "RackGrip", Vector3(0.044, 0.0395, -0.133)).basis = Basis(Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1))
	_hand(gun, "RH", Vector3(0.0, -0.056, 0.036), _grip(0.4), 1.0, 0.0135, 0.021, true)
	_hand(gun, "LH", Vector3(0.0, 0.012, -0.3), _cup(42.0), -1.0, 0.0215, 0.023, false, 160.0)
	# hip carry: receiver and magazine sit left of and above the HUD ammo can (bottom-right)
	root.set_meta("hip", Vector3(0.13, -0.152, -0.36))
	root.set_meta("hip_rot", Vector3(0.035, 0.07, 0.05))
	root.set_meta("ads_dist", 0.09)
	root.set_meta("reload", "mag")
	root.set_meta("cycle", "Bolt")
	root.set_meta("cycle_dz", 0.075)
	root.set_meta("rack_hand", "L")
	root.set_meta("mag_out", Vector3(0.0, -0.3, -0.06))

# --- Rattler 9: a worn service automatic. Wood panels, taped grip, lanyard rag.
static func _pistol(root: Node3D, gun: Node3D, mag: Node3D, rm: Material) -> void:
	var st := _blued()
	var by := 0.04
	var slide := _node(gun, "Slide")
	# slide: full-width body up to the shoulders, a narrower top flat above them (so the top
	# edges read as cut chamfers, not a rounded box), the nose dropped and tapered in front
	plate(slide, [0.032, 0.024, 0.032, 0.049, -0.152, 0.049, -0.164, 0.044, -0.164, 0.024], 0.0245, st, Vector3.ZERO, 0.003)
	plate(slide, [0.03, 0.046, 0.03, 0.054, 0.026, 0.057, -0.12, 0.057, -0.15, 0.0545, -0.158, 0.0505, -0.158, 0.046], 0.0185, st, Vector3.ZERO, 0.0025)
	box(slide, Vector3(0.0062, 0.0018, 0.13), Vector3(0, 0.0578, -0.056), st, Vector3.ZERO, 0.0006)              # sight rib
	_serrations(slide, 0.003, 7, 0.022, 0.039, 0.0248, 0.0038, -0.22)
	_serrations(slide, -0.146, 4, 0.015, 0.035, 0.0248, 0.0038, 0.22)                                            # front serrations
	# lightening cut through the slide flank ahead of the port, the barrel dark behind it
	box(slide, Vector3(0.0252, 0.0055, 0.034), Vector3(0, 0.0365, -0.11), _dark(), Vector3.ZERO, 0.0)
	for sx in [-1.0, 1.0]:
		box(slide, Vector3(0.0012, 0.0016, 0.13), Vector3(sx * 0.0124, 0.0262, -0.065), _bare(), Vector3.ZERO, 0.0)   # worn rail edge
	box(slide, Vector3(0.0016, 0.011, 0.034), Vector3(0.0119, 0.049, -0.05), _dark(), Vector3.ZERO, 0.0)
	box(slide, Vector3(0.011, 0.0016, 0.034), Vector3(0.0045, 0.0569, -0.05), _dark(), Vector3.ZERO, 0.0)
	box(slide, Vector3(0.0105, 0.009, 0.032), Vector3(0.004, 0.0505, -0.05), _bare(), Vector3.ZERO, 0.001)      # barrel hood in the port
	for sx in [-1.0, 1.0]:
		box(slide, Vector3(0.006, 0.0085, 0.012), Vector3(sx * 0.007, 0.061, 0.02), st, Vector3.ZERO, 0.0012)       # rear notch
		box(slide, Vector3(0.0014, 0.0014, 0.0004), Vector3(sx * 0.0058, 0.0625, 0.0262), _paint("white", Color(0.75, 0.72, 0.62)), Vector3.ZERO, 0.0)
	plate(slide, [-0.148, 0.057, -0.151, 0.0652, -0.158, 0.0652, -0.16, 0.057], 0.0036, st, Vector3.ZERO, 0.0006)
	box(slide, Vector3(0.0016, 0.0016, 0.0004), Vector3(0, 0.0632, -0.1478), _paint("white", Color(0.75, 0.72, 0.62)), Vector3.ZERO, 0.0)
	ring(slide, 0.0075, 0.0108, -0.1655, -0.156, _bare(), Vector3(0, by, 0), 12)                                   # bushing
	lathe(slide, [-0.15, 0.0048, -0.1665, 0.0048, -0.1665, 0.0], st, Vector3(0, 0.029, 0), 8)                    # spring plug
	lathe(gun, [-0.02, 0.0072, -0.169, 0.0072, -0.169, 0.005], _bare(), Vector3(0, by, 0), 12)
	_bore(gun, -0.169, by, 0.0046)
	# frame, wood panels, taped lower grip
	plate(gun, [0.04, 0.024, 0.057, 0.031, 0.052, 0.012, 0.07, -0.088, 0.032, -0.098, 0.01, -0.012, -0.03, 0.002, -0.148, 0.002, -0.156, 0.01, -0.156, 0.024], 0.021, _park(), Vector3.ZERO, 0.003)
	plate(gun, [0.047, 0.004, 0.065, -0.082, 0.034, -0.09, 0.016, -0.012, 0.022, 0.004], 0.031, _wood(), Vector3.ZERO, 0.0045)
	# cracked dust cover patched with a welded scrap plate and two bolts
	plate(gun, [-0.062, 0.003, -0.118, 0.003, -0.124, 0.012, -0.116, 0.021, -0.066, 0.021], 0.0232, _scrap(), Vector3.ZERO, 0.0012)
	_weld(gun, Vector3(-0.0118, 0.0215, -0.064), Vector3(-0.0118, 0.0215, -0.116), 0.0016)
	_weld(gun, Vector3(-0.0118, 0.003, -0.064), Vector3(-0.0118, 0.0215, -0.064), 0.0016)
	for z in [-0.078, -0.104]:
		_screw(gun, Vector3(-0.0124, 0.012, z), 0.0026)
	for y in [-0.006, -0.07]:
		_screw(gun, Vector3(-0.0156, y, 0.034 - y * 0.2), 0.003)
	_band(gun, 0.0155, 0.0185, 0.0445, -0.056, 0.022, _etape(), Vector3(PI / 2.0 - 0.2, 0, 0))
	_trigger(gun, 0.01, 0.002, _park(), 0.05, 0.034)
	plate(gun, [0.033, 0.026, 0.04, 0.026, 0.046, 0.044, 0.05, 0.05, 0.046, 0.054, 0.04, 0.05, 0.034, 0.044], 0.007, st, Vector3.ZERO, 0.0015)    # hammer
	plate(gun, [-0.008, 0.012, -0.05, 0.013, -0.052, 0.019, -0.01, 0.022], 0.003, st, Vector3(-0.0115, 0, 0), 0.0008)   # slide stop
	plate(gun, [0.03, 0.022, 0.012, 0.022, 0.012, 0.027, 0.03, 0.03], 0.003, st, Vector3(-0.0115, 0, 0), 0.0008)        # safety
	tube(gun, [Vector3(-0.004, -0.096, 0.052), Vector3(-0.005, -0.108, 0.052), Vector3(0.005, -0.108, 0.052), Vector3(0.004, -0.096, 0.052)], 0.0014, _bare(), 5)
	_rag(gun, Vector3(0, -0.108, 0.052), rm, 0, 0.07)
	_tally(slide, -0.0124, 0.04, -0.07, 4)          # scratched into the slide, so they ride with it
	_marker(gun, "Muzzle", Vector3(0, by, -0.172))
	_marker(gun, "Sight", Vector3(0, 0.0652, 0.02))
	_marker(gun, "Eject", Vector3(0.014, 0.05, -0.05))
	# magazine
	plate(mag, [0.022, -0.008, 0.037, -0.008, 0.057, -0.09, 0.04, -0.096], 0.016, _bare(), Vector3.ZERO, 0.002)
	plate(mag, [0.03, -0.096, 0.067, -0.086, 0.07, -0.097, 0.033, -0.108], 0.025, _poly(), Vector3.ZERO, 0.003)
	_marker(gun, "MagGrip", Vector3(0.0, -0.085, 0.056)).basis = _grip(0.2)
	_marker(gun, "RackGrip", Vector3(0.0, 0.042, 0.016)).basis = Basis(Vector3.UP, -PI / 2.0) * Basis(Vector3.RIGHT, 0.5)
	# thumbs forward: the trigger thumb rides under the slide, the support thumb lies below it
	_hand(gun, "RH", Vector3(0.0, -0.04, 0.041), _grip(0.2), 1.0, 0.0155, 0.02, true, 205.0, {"wrist": rm, "thumb_y": 0.018})
	_hand(gun, "LH", Vector3(-0.002, -0.05, 0.038), _grip(0.2, 0.0, -0.12), -1.0, 0.026, 0.03, false, 185.0, {"thumb": "palm", "thumb_y": 0.017, "thumb_in": 0.004})
	root.set_meta("hip", Vector3(0.12, -0.13, -0.4))
	root.set_meta("hip_rot", Vector3(0.0, 0.03, 0.03))
	root.set_meta("ads_dist", 0.36)
	root.set_meta("reload", "mag")
	root.set_meta("mag_out", Vector3(0.0, -0.3, 0.06))
	root.set_meta("cycle", "Slide")
	root.set_meta("cycle_dz", 0.042)
	root.set_meta("slide_lock", true)
	root.set_meta("rack_hand", "L")

# --- Hand Cannon .44: heavy underlugged revolver, vented rib, cord-wrapped wood.
static func _revolver(root: Node3D, gun: Node3D, mag: Node3D, rm: Material) -> void:
	var st := _blued()
	var by := 0.045
	lathe(gun, [-0.058, 0.0098, -0.215, 0.0098, -0.215, 0.006], st, Vector3(0, by, 0), 14)
	plate(gun, [-0.058, 0.012, -0.058, 0.04, -0.2, 0.04, -0.213, 0.03, -0.213, 0.017, -0.2, 0.012], 0.0165, st, Vector3.ZERO, 0.004)
	plate(gun, [-0.056, 0.053, -0.056, 0.0595, -0.212, 0.0595, -0.214, 0.053], 0.009, st, Vector3.ZERO, 0.0015)
	for i in 5:
		for sx in [-1.0, 1.0]:
			box(gun, Vector3(0.0012, 0.0034, 0.018), Vector3(sx * 0.0048, 0.0545, -0.08 - i * 0.027), _dark(), Vector3.ZERO, 0.0)
	plate(gun, [-0.184, 0.0595, -0.197, 0.0712, -0.21, 0.0712, -0.21, 0.0595], 0.004, st, Vector3.ZERO, 0.0008)
	box(gun, Vector3(0.0042, 0.004, 0.0006), Vector3(0, 0.068, -0.1935), _paint("orange", Color(0.75, 0.25, 0.04)), Vector3(-0.85, 0, 0), 0.0)
	_bore(gun, -0.215, by, 0.0057)
	# frame in four pieces round the cylinder window
	plate(gun, [0.016, 0.058, 0.016, 0.0665, -0.058, 0.0665, -0.058, 0.058], 0.016, st, Vector3.ZERO, 0.002)
	plate(gun, [-0.008, 0.006, -0.008, 0.0665, 0.016, 0.0665, 0.03, 0.052, 0.037, 0.02, 0.03, 0.006], 0.03, st, Vector3.ZERO, 0.004)
	plate(gun, [-0.056, 0.004, -0.056, 0.06, -0.067, 0.06, -0.067, 0.004], 0.026, st, Vector3.ZERO, 0.003)
	plate(gun, [0.03, 0.008, -0.067, 0.008, -0.067, -0.002, -0.03, -0.006, 0.03, -0.006], 0.02, st, Vector3.ZERO, 0.003)
	for sx in [-1.0, 1.0]:
		box(gun, Vector3(0.0055, 0.006, 0.01), Vector3(sx * 0.0052, 0.0695, 0.01), st, Vector3.ZERO, 0.001)
	_screw(gun, Vector3(-0.0152, 0.016, 0.012), 0.0032)
	_screw(gun, Vector3(-0.0152, 0.04, 0.022), 0.0026)
	# cylinder on its crane; swings out to the left
	var drum := _node(gun, "Drum", Vector3(-0.011, 0.012, -0.032))
	var cyo := Vector3(0.011, 0.0195, 0)
	lathe(drum, [0.022, 0.0, 0.022, 0.0212, 0.0195, 0.0222, -0.0195, 0.0222, -0.022, 0.0212, -0.022, 0.0], _steel(), cyo, 18)
	for i in 6:
		var a := TAU * (i + 0.5) / 6.0
		box(drum, Vector3(0.009, 0.003, 0.026), cyo + Vector3(cos(a), sin(a), 0) * 0.0214 + Vector3(0, 0, -0.006), _dark(), Vector3(0, 0, a + PI / 2.0), 0.001)
		var b := TAU * i / 6.0 + PI / 2.0
		var cp := cyo + Vector3(cos(b), sin(b), 0) * 0.0135
		cyl(drum, 0.0064, 0.0016, cp + Vector3(0, 0, 0.0224), _brass(), true, -1.0, 10)
		cyl(drum, 0.002, 0.0018, cp + Vector3(0, 0, 0.0226), _bare(), true, -1.0, 6)
		cyl(drum, 0.0056, 0.001, cp + Vector3(0, 0, -0.0222), _dark(), true, -1.0, 10)
	plate(drum, [-0.024, -0.004, -0.024, 0.022, -0.03, 0.022, -0.03, -0.004], 0.008, st, Vector3(0.005, 0, 0), 0.0015)   # crane arm
	lathe(drum, [-0.022, 0.0032, -0.075, 0.0032, -0.075, 0.0], _bare(), cyo, 6)                                        # ejector rod
	var open_a := 1.35
	drum.set_meta("open", Vector3(0, 0, open_a))
	# hammer, trigger, grip
	plate(gun, [0.02, 0.05, 0.03, 0.063, 0.045, 0.076, 0.051, 0.071, 0.04, 0.057, 0.035, 0.04], 0.009, st, Vector3.ZERO, 0.0015)
	_trigger(gun, 0.012, -0.004, st, 0.054, 0.036)
	plate(gun, [0.03, 0.02, 0.05, 0.01, 0.07, -0.07, 0.072, -0.096, 0.036, -0.1, 0.022, -0.05, 0.012, -0.006], 0.02, st, Vector3.ZERO, 0.003)
	plate(gun, [0.035, 0.014, 0.053, 0.005, 0.075, -0.07, 0.078, -0.101, 0.032, -0.107, 0.018, -0.05, 0.017, -0.01], 0.034, _wood(), Vector3.ZERO, 0.009)
	_band(gun, 0.0175, 0.0225, 0.047, -0.058, 0.03, _leather(), Vector3(PI / 2.0 - 0.3, 0, 0))
	_screw(gun, Vector3(-0.0176, -0.03, 0.04), 0.004, _brass())
	tube(gun, [Vector3(-0.004, -0.102, 0.056), Vector3(-0.005, -0.114, 0.056), Vector3(0.005, -0.114, 0.056), Vector3(0.004, -0.102, 0.056)], 0.0014, _bare(), 5)
	_rag(gun, Vector3(0, -0.114, 0.056), rm, 0, 0.075)
	_tally(gun, -0.0086, 0.026, -0.1, 6)
	_marker(gun, "Muzzle", Vector3(0, by, -0.22))
	_marker(gun, "Sight", Vector3(0, 0.0712, 0.02))
	_marker(gun, "Eject", Vector3(-0.03, 0.03, 0.0))
	# speedloader: only seen in the left hand during the reload. Built where the open
	# cylinder's chambers are, so the rounds drop straight in.
	var c2 := Vector2(cyo.x, cyo.y).rotated(open_a)
	var lc := drum.position + Vector3(c2.x, c2.y, 0.0245)
	var loader := _node(mag, "Loader", lc)
	loader.rotation.z = open_a
	lathe(loader, [0.0, 0.0, 0.0, 0.0205, 0.008, 0.0205, 0.008, 0.007, 0.03, 0.007, 0.032, 0.009, 0.036, 0.009, 0.036, 0.0], _alu(), Vector3.ZERO, 12)
	for i in 6:
		var a2 := TAU * i / 6.0 + PI / 2.0
		_round(loader, Vector3(cos(a2), sin(a2), 0) * 0.0135, 0.04, 0.0054)
	mag.set_meta("reload_only", true)
	# a second left hand pinching the loader's knob; it takes over while the grip hand is out of frame
	var pinch := Transform3D(Basis(Vector3.RIGHT, PI / 2.0) * Basis(Vector3.UP, -0.35), lc + Vector3(0.002, -0.004, 0.034))
	_marker(gun, "MagGrip", pinch.origin).basis = pinch.basis
	_hand(gun, "LHP", pinch.origin, pinch.basis, -1.0, 0.0085, 0.0085, false, 215.0).visible = false
	_hand(gun, "RH", Vector3(0.0, -0.046, 0.046), _grip(0.3), 1.0, 0.017, 0.022, true, 205.0, {"wrist": rm, "thumb_y": 0.02})
	_hand(gun, "LH", Vector3(-0.002, -0.056, 0.042), _grip(0.3, 0.0, -0.12), -1.0, 0.028, 0.032, false, 185.0, {"thumb": "palm", "thumb_y": 0.017, "thumb_in": 0.006})
	root.set_meta("hip", Vector3(0.12, -0.135, -0.4))
	root.set_meta("hip_rot", Vector3(0.0, 0.03, 0.03))
	root.set_meta("ads_dist", 0.36)
	root.set_meta("reload", "revolver")
	root.set_meta("rack_hand", "L")

# --- Buzzbox SMG: exhaust-pipe receiver, side magazine, rebar stock. All welds.
static func _smg(root: Node3D, gun: Node3D, mag: Node3D, rm: Material) -> void:
	var st := _scrap()
	var by := 0.03
	lathe(gun, [0.078, 0.0, 0.078, 0.017, 0.07, 0.0215, 0.062, 0.0215, 0.062, 0.0195, -0.2, 0.0195, -0.2, 0.0], st, Vector3(0, by, 0), 14)
	_weld(gun, Vector3(-0.004, 0.0495, 0.05), Vector3(-0.004, 0.0495, -0.19), 0.002)
	box(gun, Vector3(0.0016, 0.0075, 0.115), Vector3(-0.0142, 0.0438, -0.06), _dark(), Vector3(0, 0, PI / 4.0), 0.0)        # cocking slot
	box(gun, Vector3(0.0016, 0.013, 0.04), Vector3(0.0196, 0.032, -0.09), _dark(), Vector3.ZERO, 0.0)                      # ejection port
	var bolt := _node(gun, "Bolt", Vector3(0, 0, -0.105))
	cap(bolt, Vector3(-0.013, 0.043, 0), Vector3(-0.027, 0.057, 0), 0.0045, _bare())
	# rod end built up with turns of electrical tape for a knob
	lathe(bolt, [0.0, 0.0, 0.0, 0.0056, 0.003, 0.0066, 0.009, 0.0064, 0.012, 0.0052, 0.012, 0.0], _etape(), Vector3(-0.0245, 0.0545, 0), 8, 40.0, Vector3(-PI / 4.0, -PI / 2.0, 0))
	# perforated jacket, barrel, crude flash cone
	ring(gun, 0.0135, 0.0168, -0.34, -0.2, _bare(), Vector3(0, by, 0), 12)
	for i in 5:
		for k in 6:
			var a := TAU * k / 6.0 + (0.5 if i % 2 == 1 else 0.0)
			box(gun, Vector3(0.0072, 0.0014, 0.0072), Vector3(cos(a) * 0.0164, by + sin(a) * 0.0164, -0.222 - i * 0.025), _dark(), Vector3(0, 0, a - PI / 2.0), 0.0)
	lathe(gun, [-0.2, 0.0075, -0.345, 0.0075, -0.35, 0.0095, -0.376, 0.0135, -0.376, 0.0085], _blued(), Vector3(0, by, 0), 12)
	_bore(gun, -0.376, by, 0.0085)
	# dyed rag knotted round the jacket just ahead of the receiver: plain at the hip, tucked under
	# the receiver's front edge in the sight picture
	lathe(gun, [-0.2, 0.0166, -0.202, 0.0182, -0.218, 0.0186, -0.22, 0.0168], rm, Vector3(0, by, 0), 12, 30.0)
	_rag(gun, Vector3(-0.0192, by + 0.004, -0.21), rm, 1, 0.06)
	_weld(gun, Vector3(0.012, by + 0.0122, -0.2), Vector3(-0.012, by + 0.0122, -0.2), 0.0024)
	# magazine well on the left, magazine sticking out
	plate(gun, [-0.172, 0.018, -0.168, 0.014, -0.132, 0.014, -0.128, 0.018, -0.128, 0.046, -0.172, 0.046], 0.034, st, Vector3(-0.03, 0, 0), 0.003)
	_weld(gun, Vector3(-0.0195, 0.047, -0.172), Vector3(-0.0195, 0.047, -0.128), 0.0022)
	var mb := _node(mag, "Body", Vector3(-0.047, 0.03, -0.15))
	mb.rotation.z = 0.1
	plate(mb, [-0.016, -0.0105, 0.016, -0.0105, 0.016, 0.0105, -0.016, 0.0105], 0.17, _park(), Vector3(-0.085, 0, 0), 0.002)
	for i in 3:
		plate(mb, [-0.0172, -0.0045, 0.0172, -0.0045, 0.0172, 0.0045, -0.0172, 0.0045], 0.004, _park(), Vector3(-0.04 - i * 0.045, 0, 0), 0.001)
	plate(mb, [-0.0185, -0.0125, 0.0185, -0.0125, 0.0185, 0.0125, -0.0185, 0.0125], 0.008, _bare(), Vector3(-0.172, 0, 0), 0.002)
	plate(mb, [-0.017, -0.0115, 0.017, -0.0115, 0.017, 0.0115, -0.017, 0.0115], 0.03, _tape(), Vector3(-0.11, 0, 0), 0.002)
	# trigger housing, pale wood grip
	plate(gun, [0.05, 0.014, 0.05, 0.003, 0.043, -0.004, -0.082, -0.004, -0.09, 0.004, -0.09, 0.014], 0.024, st, Vector3.ZERO, 0.003)
	_weld(gun, Vector3(-0.0122, 0.0135, 0.048), Vector3(-0.0122, 0.0135, -0.088), 0.0018)
	for z in [0.03, -0.035, -0.07]:
		_screw(gun, Vector3(-0.0122, 0.005, z), 0.0024)
	# hose clamps cinched round the pipe receiver, worm-screw housings on top
	for cz in [0.034, -0.186]:
		ring(gun, 0.0194, 0.0212, cz - 0.0045, cz + 0.0045, _bare(), Vector3(0, by, 0), 14)
		box(gun, Vector3(0.008, 0.006, 0.012), Vector3(-0.0095, by + 0.0185, cz), _bare(), Vector3(0, 0, 0.5), 0.0012)
		cyl(gun, 0.0022, 0.012, Vector3(-0.012, by + 0.0215, cz), _steel(), true, -1.0, 6)
	_trigger(gun, -0.012, -0.004, st, 0.06, 0.034)
	plate(gun, [0.0, -0.004, 0.038, -0.004, 0.06, -0.09, 0.052, -0.101, 0.022, -0.099, 0.004, -0.03], 0.028, _pale_wood(), Vector3.ZERO, 0.007)
	_band(gun, 0.014, 0.019, 0.034, -0.05, 0.02, _etape(), Vector3(PI / 2.0 - 0.28, 0, 0))
	_band(gun, 0.014, 0.019, 0.042, -0.08, 0.014, _etape(), Vector3(PI / 2.0 - 0.28, 0, 0))
	# rebar loop stock, tyre-rubber butt, cheek rag
	tube(gun, [Vector3(0, 0.04, 0.074), Vector3(0, 0.034, 0.18), Vector3(0, 0.03, 0.272), Vector3(0, -0.02, 0.28), Vector3(0, -0.07, 0.276), Vector3(0, -0.04, 0.17), Vector3(0, -0.006, 0.07)], 0.0052, st, 6, 0.35)
	plate(gun, [0.27, 0.046, 0.284, 0.046, 0.289, -0.082, 0.275, -0.082], 0.032, _rubber(), Vector3.ZERO, 0.004)
	cap(gun, Vector3(0, 0.037, 0.115), Vector3(0, 0.033, 0.22), 0.0115, rm)
	_rag(gun, Vector3(-0.008, 0.03, 0.225), rm, 0, 0.08)
	# washer peep, post front
	plate(gun, [-0.006, 0.048, 0.004, 0.048, 0.003, 0.058, -0.005, 0.058], 0.008, st, Vector3.ZERO, 0.001)
	ring(gun, 0.0062, 0.0098, -0.003, 0.0005, _bare(), Vector3(0, 0.0665, 0), 14)
	_front_post(gun, -0.325, 0.0465, 0.016, st)
	_marker(gun, "Muzzle", Vector3(0, by, -0.38))
	_marker(gun, "Sight", Vector3(0, 0.0665, 0.0))
	_marker(gun, "Eject", Vector3(0.022, 0.034, -0.09))
	# support hand Sten-style on the magazine root by the well: palm under it, heel toward the
	# shooter, fingers wrapped up over the top and round the front face. The reload keeps the
	# same grip, so the hand never re-wraps on the way out.
	var lhb := Basis(Vector3.BACK, 0.1) * Basis(Vector3.UP, PI / 2.0) * _cup(40.0)
	_marker(gun, "MagGrip", Vector3(-0.076, 0.026, -0.15)).basis = lhb
	_marker(gun, "RackGrip", Vector3(-0.03, 0.06, -0.105)).basis = Basis(Vector3.UP, -PI / 2.0)
	_hand(gun, "RH", Vector3(0.0, -0.05, 0.03), _grip(0.26), 1.0, 0.014, 0.02, true)
	_hand(gun, "LH", Vector3(-0.076, 0.026, -0.15), lhb, -1.0, 0.0172, 0.0118, false, 205.0)
	root.set_meta("hip", Vector3(0.135, -0.16, -0.34))
	root.set_meta("hip_rot", Vector3(0.03, 0.06, 0.08))
	root.set_meta("ads_dist", 0.075)
	root.set_meta("reload", "mag")
	root.set_meta("mag_out", Vector3(-0.22, -0.1, 0.03))
	root.set_meta("cycle", "Bolt")
	root.set_meta("cycle_dz", 0.085)
	root.set_meta("rack_hand", "L")

# --- Boomstick: pump gun with a heat shield, side saddle and a stock full of shells.
static func _shotgun(root: Node3D, gun: Node3D, mag: Node3D, rm: Material) -> void:
	var st := _blued()
	var wd := _wood()
	var by := 0.04
	lathe(gun, [-0.06, 0.0124, -0.54, 0.0124, -0.54, 0.0105], st, Vector3(0, by, 0), 14)
	lathe(gun, [-0.06, 0.0118, -0.452, 0.0118, -0.456, 0.0128, -0.47, 0.0128, -0.474, 0.01, -0.474, 0.0], st, Vector3(0, 0.0145, 0), 12)
	plate(gun, [-0.43, 0.002, -0.43, 0.054, -0.442, 0.054, -0.442, 0.002], 0.03, st, Vector3.ZERO, 0.004)
	# perforated heat shield bent from sheet
	ring(gun, 0.0132, 0.0152, -0.36, -0.09, _scrap(), Vector3(0, by, 0), 12)
	for i in 9:
		for k in [-1.0, 0.0, 1.0]:
			var a: float = PI / 2.0 + k * 0.75
			box(gun, Vector3(0.007, 0.0012, 0.014), Vector3(cos(a) * 0.015, by + sin(a) * 0.015, -0.11 - i * 0.028), _dark(), Vector3(0, 0, a - PI / 2.0), 0.0)
	ball(gun, 0.003, Vector3(0, by + 0.0145, -0.528), _brass())
	_bore(gun, -0.54, by, 0.0098)
	# dyed rag lashing barrel and magazine tube together ahead of the pump: in view at the hip,
	# behind the heat shield's nose in the sight picture
	# (plain cloth: the rarity dye lives on the stock, off the muzzle)
	_band(gun, 0.0126, 0.0249, -0.4, 0.0275, 0.02, _wrap())
	# raised sights so the sight line clears the receiver: a washer ghost ring bolted to the
	# back of the receiver and a welded-up post on the barrel band
	plate(gun, [0.03, 0.057, 0.05, 0.057, 0.05, 0.064, 0.044, 0.066, 0.036, 0.066, 0.03, 0.062], 0.016, _park(), Vector3.ZERO, 0.0015)
	for sx in [-1.0, 1.0]:
		plate(gun, [0.036, 0.062, 0.044, 0.062, 0.043, 0.074, 0.037, 0.074], 0.003, _park(), Vector3(sx * 0.0068, 0, 0), 0.0008)
	ring(gun, 0.0042, 0.0072, 0.038, 0.042, _bare(), Vector3(0, 0.0712, 0), 14)
	plate(gun, [-0.505, by + 0.0118, -0.495, by + 0.0118, -0.497, 0.0715, -0.503, 0.0715], 0.0028, _park(), Vector3.ZERO, 0.0006)
	box(gun, Vector3(0.0016, 0.0016, 0.0005), Vector3(0, 0.0712, -0.5032), _paint("orange", Color(0.75, 0.25, 0.04)), Vector3.ZERO, 0.0)
	ring(gun, 0.0118, 0.0136, -0.512, -0.488, _park(), Vector3(0, by, 0), 12)
	# receiver, ports
	plate(gun, [0.06, 0.004, 0.064, 0.03, 0.05, 0.058, -0.06, 0.058, -0.066, 0.05, -0.066, -0.004, 0.0, -0.006], 0.036, _park(), Vector3.ZERO, 0.004)
	box(gun, Vector3(0.0016, 0.018, 0.062), Vector3(0.0182, 0.04, -0.02), _dark(), Vector3.ZERO, 0.0)
	box(gun, Vector3(0.022, 0.0016, 0.06), Vector3(0, -0.0052, -0.03), _dark(), Vector3.ZERO, 0.0)
	_screw(gun, Vector3(-0.0182, 0.03, 0.04), 0.0036)
	_screw(gun, Vector3(-0.0182, 0.012, -0.05), 0.003)
	# side saddle with four spare shells, seated low so the hulls stay under the sight line
	box(gun, Vector3(0.005, 0.034, 0.118), Vector3(-0.0205, 0.014, -0.004), _poly(), Vector3.ZERO, 0.0015)
	for i in 4:
		_shell(gun, Vector3(-0.0315, -0.012 if i % 2 == 0 else 0.038, -0.046 + i * 0.028), Vector3(PI / 2.0 if i % 2 == 0 else -PI / 2.0, 0, 0), 1 if i == 2 else 0)
		box(gun, Vector3(0.022, 0.008, 0.021), Vector3(-0.0315, 0.014, -0.046 + i * 0.028), _rubber(), Vector3.ZERO, 0.003)
	# stock: wrist, comb, recoil pad, a stitched leather pad with a loop per shell
	plate(gun, [0.058, 0.048, 0.058, 0.004, 0.1, -0.008, 0.125, -0.012, 0.15, -0.04, 0.175, -0.05, 0.34, -0.088, 0.346, -0.082, 0.346, 0.018, 0.33, 0.03, 0.2, 0.03, 0.15, 0.024, 0.11, 0.034], 0.036, wd, Vector3.ZERO, 0.009)
	plate(gun, [0.343, -0.09, 0.357, -0.09, 0.357, 0.022, 0.343, 0.022], 0.037, _rubber(), Vector3.ZERO, 0.004)
	plate(gun, [0.214, 0.012, 0.31, 0.012, 0.318, -0.062, 0.222, -0.05], 0.003, _leather(), Vector3(-0.0192, 0, 0), 0.001)
	for i in 6:
		box(gun, Vector3(0.0012, 0.0008, 0.005), Vector3(-0.0209, 0.009, 0.222 + i * 0.016), _dark(), Vector3.ZERO, 0.0)
		box(gun, Vector3(0.0012, 0.0008, 0.005), Vector3(-0.0209, -0.051 - i * 0.0019, 0.228 + i * 0.016), _dark(), Vector3(-0.12, 0, 0), 0.0)
	for i in 3:
		# brass up, tipped back about 30 degrees so the hull sits inside the stock's outline
		var sp := Vector3(-0.0245, -0.013, 0.236 + i * 0.022)
		_shell(gun, sp, Vector3(-2.094, 0, 0), 1 if i == 1 else 0)
		box(gun, Vector3(0.006, 0.013, 0.015), sp + Vector3(0.0, -0.022, 0.0127), _leather(), Vector3(-0.52, 0, 0), 0.002)
	_band(gun, 0.018, 0.03, 0.205, -0.014, 0.03, _wrap(), Vector3(-0.2, 0, 0))
	_rag(gun, Vector3(-0.02, -0.02, 0.205), rm, 0, 0.085)
	_trigger(gun, 0.03, -0.004, st, 0.058, 0.034)
	# scavenged pistol grip bolted under the wrist: keeps the trigger hand low and out of the sights
	plate(gun, [0.03, -0.004, 0.07, -0.004, 0.078, -0.03, 0.108, -0.1, 0.104, -0.112, 0.07, -0.112, 0.062, -0.1, 0.04, -0.04], 0.027, _bake(), Vector3.ZERO, 0.006)
	_band(gun, 0.0135, 0.021, 0.08, -0.07, 0.03, _etape(), Vector3(PI / 2.0 - 0.36, 0, 0))
	_screw(gun, Vector3(-0.0136, -0.02, 0.06), 0.003)
	# pump: ribbed wood forend on bare action bars
	var pump := _node(gun, "Pump")
	var pf: Array = [-0.2, 0.0]
	pf.append_array([-0.2, 0.019, -0.205, 0.0215])
	for i in 7:
		var z := -0.21 - i * 0.018
		pf.append_array([z, 0.0215, z - 0.004, 0.0196, z - 0.008, 0.0196, z - 0.012, 0.0215])
	pf.append_array([-0.34, 0.0215, -0.345, 0.019, -0.345, 0.0])
	lathe(pump, pf, wd, Vector3(0, 0.0145, 0), 14, 25.0)
	for sx in [-1.0, 1.0]:
		box(pump, Vector3(0.003, 0.008, 0.15), Vector3(sx * 0.0135, 0.0145, -0.13), _bare(), Vector3.ZERO, 0.001)
	_band(pump, 0.0205, 0.0205, -0.325, 0.0145, 0.02, _tape())
	_marker(gun, "Muzzle", Vector3(0, by, -0.545))
	_marker(gun, "Sight", Vector3(0, 0.0712, 0.04))
	_marker(gun, "Eject", Vector3(0.022, 0.04, -0.02))
	# the shell the left hand thumbs into the loading port
	_shell(mag, Vector3(0, -0.012, -0.004))
	mag.set_meta("reload_only", true)
	_marker(gun, "MagGrip", Vector3(0.0, -0.03, 0.0)).basis = _cup(-10.0)
	_hand(gun, "RH", Vector3(0.0, -0.056, 0.07), _grip(0.4), 1.0, 0.0135, 0.021, true)
	_hand(gun, "LH", Vector3(0.0, 0.0145, -0.27), _cup(40.0), -1.0, 0.0205, 0.0205, false, 160.0)
	root.set_meta("hip", Vector3(0.125, -0.15, -0.38))
	root.set_meta("hip_rot", Vector3(0.035, 0.07, 0.08))
	root.set_meta("ads_dist", 0.17)
	root.set_meta("reload", "shell")
	root.set_meta("reload_pos", Vector3(-0.05, 0.07, 0.02))
	root.set_meta("reload_rot", Vector3(0.12, 0.22, -0.9))
	root.set_meta("cycle", "Pump")
	root.set_meta("cycle_dz", 0.095)
	root.set_meta("lh_follow", "Pump")
	root.set_meta("cycle_fire", "pump")

# Fat short prism scope you can actually look through. Returns the sight-line height.
static func _prism(gun: Node3D, z: float, y: float) -> float:
	var sy := y + 0.04
	var c := Vector3(0, sy, 0)
	ring(gun, 0.03, 0.0345, z - 0.11, z - 0.004, _park(), c, 20)
	ring(gun, 0.0225, 0.0345, z - 0.004, z + 0.002, _park(), c, 20)
	ring(gun, 0.0225, 0.029, z + 0.002, z + 0.016, _rubber(), c, 20)
	ring(gun, 0.031, 0.0362, z - 0.136, z - 0.11, _tape(), c, 20)                                            # taped sunshade
	for cz in [z - 0.085, z - 0.03]:
		lathe(gun, [cz - 0.006, 0.0348, cz - 0.006, 0.0366, cz + 0.006, 0.0366, cz + 0.006, 0.0348], _bare(), c, 20)
		plate(gun, [cz - 0.007, y - 0.002, cz + 0.007, y - 0.002, cz + 0.007, y + 0.012, cz - 0.007, y + 0.012], 0.024, _scrap(), Vector3.ZERO, 0.002)
		box(gun, Vector3(0.012, 0.007, 0.01), Vector3(0.034, sy + 0.012, cz), _bare(), Vector3(0, 0, -0.6), 0.002)
	cyl(gun, 0.0095, 0.016, Vector3(0, sy + 0.04, z - 0.058), _park(), false, -1.0, 10)
	cyl(gun, 0.0095, 0.016, Vector3(0.04, sy, z - 0.058), _park(), false, -1.0, 10).rotation = Vector3(0, 0, PI / 2.0)
	cyl(gun, 0.03, 0.0015, Vector3(0, sy, z - 0.106), _glass(Color(0.1, 0.2, 0.22, 0.1), 0.8), true, -1.0, 20)
	cyl(gun, 0.0225, 0.0015, Vector3(0, sy, z - 0.002), _glass(Color(0.06, 0.1, 0.12, 0.05), 0.5), true, -1.0, 20)
	# etched reticle: chevron, range ladder, stadia; only the chevron tip glows
	var rc := Color(1.0, 0.25, 0.1)
	var rz := z - 0.104
	for sx in [-1.0, 1.0]:
		box(gun, Vector3(0.0085, 0.001, 0.0003), Vector3(sx * 0.0034, sy - 0.003, rz), glow(rc, 5.0), Vector3(0, 0, sx * 0.75), 0.0)
		box(gun, Vector3(0.011, 0.0007, 0.0003), Vector3(sx * 0.02, sy, rz), _dark(), Vector3.ZERO, 0.0)
	for i in 3:
		box(gun, Vector3(0.006 - i * 0.0015, 0.0007, 0.0003), Vector3(0, sy - 0.011 - i * 0.0055, rz), _dark(), Vector3.ZERO, 0.0)
	box(gun, Vector3(0.0007, 0.014, 0.0003), Vector3(0, sy - 0.0225, rz), _dark(), Vector3.ZERO, 0.0)
	return sy

# --- Marksman DMR (skeleton-stocked semi-auto) and Longshot (bolt-action hunting rifle).
static func _rifle(root: Node3D, gun: Node3D, mag: Node3D, rm: Material, sniper: bool) -> void:
	if sniper:
		_longshot(root, gun, mag, rm)
		return
	var st := _park()
	var by := 0.03
	plate(gun, [0.08, 0.0, 0.08, 0.05, 0.062, 0.058, -0.22, 0.058, -0.232, 0.048, -0.232, 0.004, -0.1, -0.005, 0.0, -0.005], 0.036, st, Vector3.ZERO, 0.0035)
	box(gun, Vector3(0.0016, 0.016, 0.07), Vector3(0.0182, 0.038, -0.07), _dark(), Vector3.ZERO, 0.0)
	_rail(gun, -0.2, 0.012, 0.061, 0.02, st)        # stops under the eyepiece instead of running on under the eye
	for z in [-0.2, -0.12, 0.05]:
		_screw(gun, Vector3(-0.0182, 0.012, z), 0.0034)
	_weld(gun, Vector3(-0.0184, 0.05, -0.2), Vector3(-0.0184, 0.05, 0.04), 0.002)
	# forward charging handle on the left, G3 fashion
	lathe(gun, [-0.24, 0.0085, -0.42, 0.0085, -0.42, 0.0], st, Vector3(-0.004, 0.058, 0), 10)
	box(gun, Vector3(0.0016, 0.005, 0.12), Vector3(-0.0115, 0.0545, -0.33), _dark(), Vector3(0, 0, -0.6), 0.0)
	# handle angled down and out to the left so its knob (a drilled wooden ball) stays below the
	# prism's field of view
	var bolt := _node(gun, "Bolt", Vector3(0, 0, -0.38))
	cap(bolt, Vector3(-0.0105, 0.0525, 0), Vector3(-0.0265, 0.0375, 0), 0.0036, _bare())
	ball(bolt, 0.0078, Vector3(-0.0305, 0.034, 0), _wood())
	lathe(bolt, [0.0, 0.0, 0.0, 0.0019, 0.0012, 0.0019, 0.0012, 0.0], _dark(), Vector3(-0.0355, 0.0294, 0), 6, 30.0, Vector3(0.75, -PI / 2.0, 0))   # drilled hole
	var sy := _prism(gun, 0.0, 0.066)
	# wood forend with vents, wire and tape; long barrel, birdcage hider
	var wd := _wood()
	plate(gun, [-0.232, 0.002, -0.232, 0.044, -0.5, 0.04, -0.508, 0.03, -0.508, 0.008, -0.49, -0.006, -0.36, -0.014, -0.25, -0.008], 0.044, wd, Vector3.ZERO, 0.009)
	for i in 5:
		for sx in [-1.0, 1.0]:
			box(gun, Vector3(0.0016, 0.007, 0.024), Vector3(sx * 0.0222, 0.03, -0.29 - i * 0.04), _dark(), Vector3.ZERO, 0.0)
	coil(gun, -0.455, -0.493, 0.0234, 0.0249, 6.0, 0.0011, _bare(), Vector3(0, 0.01675, 0), 0.7, true)
	_band(gun, 0.022, 0.025, -0.262, 0.018, 0.024, rm)
	lathe(gun, [-0.232, 0.011, -0.5, 0.0102, -0.5, 0.0095, -0.69, 0.009], _blued(), Vector3(0, by, 0), 12)
	lathe(gun, [-0.676, 0.0098, -0.682, 0.0128, -0.75, 0.0128, -0.756, 0.011, -0.756, 0.0065], st, Vector3(0, by, 0), 12)
	for k in 5:
		var a := TAU * k / 5.0 + 0.3
		box(gun, Vector3(0.0045, 0.0014, 0.044), Vector3(cos(a) * 0.0126, by + sin(a) * 0.0126, -0.716), _dark(), Vector3(0, 0, a - PI / 2.0), 0.0)
	_bore(gun, -0.756, by, 0.0065)
	plate(gun, [-0.52, 0.02, -0.52, 0.046, -0.545, 0.046, -0.55, 0.02], 0.018, st, Vector3.ZERO, 0.003)
	tube(gun, [Vector3(-0.011, 0.03, -0.535), Vector3(-0.02, 0.026, -0.535), Vector3(-0.022, 0.016, -0.535), Vector3(-0.012, 0.012, -0.535)], 0.0016, _bare(), 5)
	_charm(gun, Vector3(-0.021, 0.02, -0.535), 4, _bare())
	_rag(gun, Vector3(-0.023, 0.022, -0.528), rm, 1, 0.07)
	# fire control, grip
	_trigger(gun, -0.008, -0.005, st, 0.066, 0.036)
	plate(gun, [-0.004, -0.004, 0.036, -0.004, 0.046, -0.03, 0.07, -0.098, 0.066, -0.11, 0.034, -0.11, 0.026, -0.098, 0.006, -0.04], 0.028, _bake(), Vector3.ZERO, 0.006)
	_band(gun, 0.014, 0.021, 0.046, -0.07, 0.03, _etape(), Vector3(PI / 2.0 - 0.36, 0, 0))
	# skeleton stock: two struts, tyre butt, cheek roll lashed on
	plate(gun, [0.08, 0.03, 0.08, 0.05, 0.335, 0.04, 0.335, 0.022], 0.022, st, Vector3.ZERO, 0.004)
	plate(gun, [0.058, -0.094, 0.068, -0.108, 0.335, -0.08, 0.335, -0.062], 0.016, st, Vector3.ZERO, 0.003)
	plate(gun, [0.332, 0.046, 0.348, 0.046, 0.353, -0.086, 0.332, -0.086], 0.034, _rubber(), Vector3.ZERO, 0.004)
	_weld(gun, Vector3(-0.011, 0.03, 0.082), Vector3(0.011, 0.03, 0.082), 0.0024)
	cap(gun, Vector3(0, 0.06, 0.13), Vector3(0, 0.056, 0.26), 0.0165, rm)
	for z in [0.15, 0.2, 0.245]:
		lathe(gun, [z - 0.003, 0.0168, z - 0.003, 0.0178, z + 0.003, 0.0178, z + 0.003, 0.0168], _etape(), Vector3(0, 0.058, 0), 10)
	_rag(gun, Vector3(-0.012, 0.044, 0.27), rm, 0, 0.09)
	_tally(gun, -0.0114, 0.04, 0.12, 5)
	_marker(gun, "Muzzle", Vector3(0, by, -0.76))
	_marker(gun, "Sight", Vector3(0, sy, 0.016))
	_marker(gun, "Eject", Vector3(0.022, 0.04, -0.07))
	# straight box magazine, taped
	plate(mag, [-0.068, 0.0, -0.132, 0.0, -0.143, -0.1, -0.078, -0.108], 0.028, _scrap(), Vector3.ZERO, 0.003)
	for y in [-0.03, -0.06]:
		plate(mag, [-0.07 + y * 0.1, y, -0.134 + y * 0.1, y, -0.1347 + y * 0.1, y - 0.006, -0.0707 + y * 0.1, y - 0.006], 0.0298, _scrap(), Vector3.ZERO, 0.001)
	plate(mag, [-0.076, -0.104, -0.146, -0.096, -0.147, -0.104, -0.077, -0.113], 0.032, st, Vector3.ZERO, 0.002)
	plate(mag, [-0.0725, -0.07, -0.1385, -0.063, -0.141, -0.088, -0.075, -0.095], 0.0305, _tape(), Vector3.ZERO, 0.0015)
	_marker(gun, "MagGrip", Vector3(0.0, -0.07, -0.108)).basis = _grip(-0.1)
	_marker(gun, "RackGrip", Vector3(-0.0305, 0.034, -0.38)).basis = Basis(Vector3.UP, -PI / 2.0)
	_hand(gun, "RH", Vector3(0.0, -0.056, 0.036), _grip(0.37), 1.0, 0.014, 0.021, true)
	_hand(gun, "LH", Vector3(0.0, 0.014, -0.34), _cup(42.0), -1.0, 0.022, 0.024, false, 160.0)
	# pushed out and down so the scope's eyepiece bell doesn't crowd the right of the view at the hip
	root.set_meta("hip", Vector3(0.125, -0.185, -0.42))
	root.set_meta("hip_rot", Vector3(0.03, 0.06, 0.06))
	root.set_meta("ads_dist", 0.1)
	root.set_meta("reload", "mag")
	root.set_meta("cycle", "Bolt")
	root.set_meta("cycle_dz", 0.1)
	root.set_meta("cycle_fire", "none")
	root.set_meta("rack_hand", "L")

static func _longshot(root: Node3D, gun: Node3D, mag: Node3D, rm: Material) -> void:
	var st := _blued()
	var wd := _wood()
	var by := 0.034
	# one-piece hunting stock
	plate(gun, [0.36, 0.02, 0.2, 0.032, 0.1, 0.014, 0.07, 0.02, -0.42, 0.02, -0.426, 0.01, -0.42, 0.0, -0.1, -0.022, 0.03, -0.022, 0.05, -0.07, 0.07, -0.09, 0.095, -0.09, 0.105, -0.07, 0.115, -0.04, 0.2, -0.052, 0.36, -0.09], 0.04, wd, Vector3.ZERO, 0.01)
	plate(gun, [0.357, -0.092, 0.372, -0.092, 0.372, 0.022, 0.357, 0.022], 0.041, _rubber(), Vector3.ZERO, 0.004)
	# leather cheek pad with spare rounds
	_band(gun, 0.02, 0.034, 0.235, -0.012, 0.11, _leather(), Vector3(-0.14, 0, 0))
	for i in 5:
		_round(gun, Vector3(-0.0245, 0.012 - i * 0.002, 0.195 + i * 0.019), 0.056, 0.0052, Vector3(-PI / 2.0, 0, 0))
		box(gun, Vector3(0.006, 0.014, 0.013), Vector3(-0.0245, -0.018 - i * 0.002, 0.195 + i * 0.019), _leather(), Vector3.ZERO, 0.002)
	# round action, bolt
	lathe(gun, [0.072, 0.0, 0.072, 0.012, 0.066, 0.016, -0.2, 0.016, -0.206, 0.0135], st, Vector3(0, by, 0), 14)
	box(gun, Vector3(0.0016, 0.012, 0.075), Vector3(0.0156, 0.04, -0.07), _dark(), Vector3.ZERO, 0.0)
	var bolt := _node(gun, "Bolt", Vector3(0, by, 0.03))
	lathe(bolt, [0.05, 0.0, 0.05, 0.0085, -0.07, 0.0085], _bare(), Vector3.ZERO, 10)
	lathe(bolt, [0.066, 0.0, 0.066, 0.009, 0.05, 0.0112, 0.044, 0.0112], st, Vector3.ZERO, 10)
	tube(bolt, [Vector3(0.008, 0.0, 0.02), Vector3(0.024, -0.004, 0.022), Vector3(0.04, -0.018, 0.024)], 0.0042, _bare(), 6)
	ball(bolt, 0.0098, Vector3(0.045, -0.023, 0.025), _poly())
	bolt.set_meta("lift", 1.05)
	# heavy barrel in burlap, big brake
	lathe(gun, [-0.2, 0.0132, -0.45, 0.0118, -0.78, 0.0106], st, Vector3(0, by, 0), 14)
	var burlap := _cloth("burlap", Color(0.24, 0.2, 0.13))
	var bz := -0.3
	var bi := 0
	while bz > -0.7:
		var r := 0.0138 - (bz + 0.3) * -0.004 + (0.0012 if bi % 2 == 0 else 0.0)
		lathe(gun, [bz + 0.016, r - 0.0012, bz + 0.012, r + 0.002, bz - 0.014, r + 0.0026, bz - 0.018, r - 0.0008], burlap, Vector3(0, by, 0), 10, 30.0)
		bz -= 0.03
		bi += 1
	for i in 3:
		# the middle strip is a dyed rag: rarity shows out on the barrel where the camera looks
		_rag(gun, Vector3(-0.0158, by - 0.005 + i * 0.002, -0.36 - i * 0.13), rm if i == 1 else burlap, 1 + i, 0.06 + i * 0.012)
	_brake(gun, -0.78, by, 0.0165)
	# long scope: sunshade, flipped cap, tape, turrets
	var sy := 0.094
	var c := Vector3(0, sy, 0)
	lathe(gun, [0.085, 0.0, 0.085, 0.018, 0.08, 0.0215, 0.048, 0.0215, 0.03, 0.0138, -0.2, 0.0138, -0.235, 0.0255, -0.3, 0.0255, -0.3, 0.022], st, c, 16, 40.0)
	lathe(gun, [-0.296, 0.0262, -0.3, 0.0275, -0.34, 0.0275, -0.34, 0.025], _tape(), c, 16)
	lathe(gun, [-0.04, 0.0142, -0.044, 0.0152, -0.11, 0.0152, -0.114, 0.0142], burlap, c, 12)
	cyl(gun, 0.0105, 0.02, Vector3(0, sy + 0.022, -0.075), st, false, -1.0, 10)
	cyl(gun, 0.0105, 0.02, Vector3(0.022, sy, -0.075), st, false, -1.0, 10).rotation = Vector3(0, 0, PI / 2.0)
	for cz in [-0.15, 0.0]:
		lathe(gun, [cz - 0.008, 0.0142, cz - 0.008, 0.0175, cz + 0.008, 0.0175, cz + 0.008, 0.0142], _park(), c, 12)
		plate(gun, [cz - 0.008, 0.048, cz + 0.008, 0.048, cz + 0.008, sy - 0.012, cz - 0.008, sy - 0.012], 0.016, _park(), Vector3.ZERO, 0.002)
	var lens := cyl(gun, 0.02, 0.002, Vector3(0, sy, 0.082), _glass(Color(0.04, 0.09, 0.12, 0.3), 0.5), true, -1.0, 16)
	lens.name = "Lens"
	cyl(gun, 0.0245, 0.002, Vector3(0, sy, -0.3), _glass(Color(0.1, 0.22, 0.26, 0.3), 0.9), true, -1.0, 16)
	# folded bipod, floorplate magazine
	for sx in [-1.0, 1.0]:
		tube(gun, [Vector3(sx * 0.012, 0.0, -0.4), Vector3(sx * 0.016, -0.006, -0.3), Vector3(sx * 0.018, -0.01, -0.18)], 0.0042, _park(), 6)
		ball(gun, 0.0065, Vector3(sx * 0.018, -0.01, -0.176), _rubber())
	box(gun, Vector3(0.036, 0.012, 0.03), Vector3(0, 0.0, -0.4), _park(), Vector3.ZERO, 0.003)
	_trigger(gun, 0.03, -0.022, st, 0.062, 0.03)
	_band(gun, 0.02, 0.022, 0.12, -0.012, 0.03, _wrap(), Vector3(-0.25, 0, 0))
	_rag(gun, Vector3(-0.022, -0.01, 0.122), rm, 0, 0.09)
	_tally(gun, -0.0206, 0.008, -0.2, 9)
	_marker(gun, "Muzzle", Vector3(0, by, -0.84))
	_marker(gun, "Sight", Vector3(0, sy, 0.1))
	_marker(gun, "Eject", Vector3(0.02, 0.04, -0.07))
	plate(mag, [-0.04, -0.02, -0.112, -0.02, -0.114, -0.052, -0.042, -0.056], 0.026, _park(), Vector3.ZERO, 0.003)
	plate(mag, [-0.044, -0.054, -0.116, -0.05, -0.116, -0.056, -0.044, -0.06], 0.03, st, Vector3.ZERO, 0.0015)
	_marker(gun, "MagGrip", Vector3(0.0, -0.05, -0.078)).basis = _cup(-5.0)
	_marker(gun, "RackGrip", Vector3(0.045, 0.011, 0.055)).basis = Basis(Vector3.BACK, -0.7) * Basis(Vector3.RIGHT, -0.6)
	_hand(gun, "RH", Vector3(0.0, -0.05, 0.078), _grip(0.42), 1.0, 0.018, 0.022, true)
	_hand(gun, "LH", Vector3(0.0, 0.004, -0.3), _cup(42.0), -1.0, 0.021, 0.02, false, 160.0)
	root.set_meta("hip", Vector3(0.125, -0.17, -0.36))
	root.set_meta("hip_rot", Vector3(0.035, 0.07, 0.08))
	# long and heavy: carried muzzle-down across the body when running, not swung flat
	root.set_meta("sprint_pos", Vector3(-0.035, 0.0, 0.045))
	root.set_meta("sprint_rot", Vector3(-0.42, 0.3, 0.26))
	root.set_meta("ads_dist", 0.06)
	root.set_meta("reload", "mag")
	root.set_meta("cycle", "Bolt")
	root.set_meta("cycle_dz", 0.075)
	root.set_meta("cycle_fire", "bolt")
	root.set_meta("rack_hand", "R")

# --- Chainsaw LMG: belt-fed slab with a roll-bar front handle and a can of ammo.
static func _lmg(root: Node3D, gun: Node3D, mag: Node3D, rm: Material) -> void:
	var st := _park()
	var by := 0.035
	plate(gun, [0.1, 0.0, 0.1, 0.06, 0.082, 0.07, -0.24, 0.07, -0.262, 0.05, -0.262, 0.0, -0.1, -0.01, 0.0, -0.01], 0.052, st, Vector3.ZERO, 0.004)
	for z in [-0.23, -0.15, -0.02, 0.07]:
		_screw(gun, Vector3(-0.0262, 0.012, z), 0.004)
		_screw(gun, Vector3(-0.0262, 0.052, z), 0.0034)
	_weld(gun, Vector3(-0.0264, 0.03, -0.2), Vector3(-0.0264, 0.03, 0.06), 0.0024)
	box(gun, Vector3(0.0016, 0.02, 0.07), Vector3(0.0262, 0.04, -0.09), _dark(), Vector3.ZERO, 0.0)
	# feed cover, hinged at the front; ladder sight rides on it
	var olive := _paint("olive", Color(0.16, 0.18, 0.11))
	var cover := _node(gun, "Cover", Vector3(0, 0.07, -0.2))
	plate(cover, [0.262, 0.0, 0.252, 0.02, 0.02, 0.02, 0.0, 0.0], 0.05, olive, Vector3.ZERO, 0.004)
	box(cover, Vector3(0.03, 0.006, 0.02), Vector3(0, 0.022, 0.24), st, Vector3.ZERO, 0.002)
	for sx in [-1.0, 1.0]:
		# ladder folded down to its battle setting: a short frame round the notch, so the sight
		# picture is notch and post, not an empty window
		plate(cover, [0.226, 0.02, 0.24, 0.02, 0.238, 0.039, 0.228, 0.039], 0.003, st, Vector3(sx * 0.0115, 0, 0), 0.0008)
		for k in 3:
			box(cover, Vector3(0.0012, 0.0008, 0.003), Vector3(sx * 0.0098, 0.031 + k * 0.0026, 0.2385), _bare(), Vector3.ZERO, 0.0)
	box(cover, Vector3(0.026, 0.004, 0.006), Vector3(0, 0.04, 0.233), st, Vector3.ZERO, 0.001)
	# slide on the ladder with a U-notch: the front post sits in it, shoulders on the sight line
	# (the slide's top edge is at gun y ~0.1 so the post tip shows in the notch)
	plate(cover, [-0.0105, 0.0, 0.0105, 0.0, 0.0105, 0.0085, 0.0021, 0.0085, 0.0021, 0.0035, -0.0021, 0.0035, -0.0021, 0.0085, -0.0105, 0.0085], 0.0022, _bare(), Vector3(0, 0.0215, 0.2335), 0.0005, 34.0, Vector3(0, PI / 2.0, 0))
	# the cover's top: hinge pin, rivet rows, a weld seam, a tape strip, a stencil
	lathe(cover, [-0.027, 0.0, -0.027, 0.0034, 0.027, 0.0034, 0.027, 0.0], _bare(), Vector3(0, 0.004, 0.004), 10, 30.0, Vector3(0, PI / 2.0, 0))
	for z in [0.045, 0.085, 0.125, 0.165, 0.205]:
		for sx in [-1.0, 1.0]:
			cyl(cover, 0.0022, 0.0016, Vector3(sx * 0.0195, 0.0206, z), _bare(), false, 0.0018, 6)
	_weld(cover, Vector3(-0.022, 0.0205, 0.104), Vector3(0.022, 0.0205, 0.107), 0.0018)
	box(cover, Vector3(0.052, 0.0014, 0.018), Vector3(0, 0.0205, 0.15), _tape(), Vector3(0, 0.06, 0), 0.0005)
	for i in 4:
		box(cover, Vector3(0.0035 if i != 2 else 0.0016, 0.0006, 0.009), Vector3(-0.009 + i * 0.006, 0.0204, 0.062), _paint("stencil", Color(0.6, 0.5, 0.12)), Vector3.ZERO, 0.0)
	# the cover's back face is what fills the lower sight picture: latch block and catch, rivets,
	# a weld along the lip, stencilled marks
	var face := Vector3(-0.4636, 0, 0)
	box(cover, Vector3(0.016, 0.0075, 0.01), Vector3(0, 0.0085, 0.2565), _scrap(), face, 0.0015)
	box(cover, Vector3(0.006, 0.0035, 0.012), Vector3(0, 0.0005, 0.2615), _scrap(), face, 0.001)
	for sx in [-1.0, 1.0]:
		cyl(cover, 0.0022, 0.0016, Vector3(sx * 0.0185, 0.007, 0.2585), _bare(), true, 0.0018, 6).rotation = Vector3(PI / 2.0 - 0.4636, 0, 0)
		box(cover, Vector3(0.0045 if sx < 0.0 else 0.0018, 0.0026, 0.0006), Vector3(sx * 0.0145, 0.0155, 0.2546), _paint("stencil", Color(0.6, 0.5, 0.12)), face, 0.0)
	_weld(cover, Vector3(-0.024, 0.0198, 0.2515), Vector3(0.024, 0.0198, 0.2525), 0.0016)
	cover.set_meta("open", Vector3(-0.72, 0, 0))
	box(gun, Vector3(0.044, 0.003, 0.17), Vector3(0, 0.0685, -0.1), _bare(), Vector3.ZERO, 0.001)               # feed tray
	# heavy finned barrel, gas tube, brake
	lathe(gun, [-0.262, 0.0165, -0.3, 0.0165, -0.3, 0.014, -0.72, 0.0128], _blued(), Vector3(0, by, 0), 14)
	for i in 9:
		var z := -0.31 - i * 0.013
		lathe(gun, [z + 0.003, 0.0145, z + 0.003, 0.0205, z - 0.003, 0.0205, z - 0.003, 0.0145], st, Vector3(0, by, 0), 14)
	lathe(gun, [-0.262, 0.0085, -0.56, 0.0085, -0.565, 0.006, -0.565, 0.0], st, Vector3(0, 0.008, 0), 10)
	plate(gun, [-0.545, 0.0, -0.545, 0.05, -0.565, 0.05, -0.572, 0.0], 0.024, st, Vector3.ZERO, 0.003)
	_brake(gun, -0.72, by, 0.019)
	# hooded front sight
	_front_post(gun, -0.69, 0.046, 0.05, st, 0.0052)
	# vented handguard, roll-bar handle with a hose grip
	plate(gun, [-0.262, -0.008, -0.262, 0.052, -0.5, 0.05, -0.51, 0.04, -0.51, 0.0, -0.49, -0.012, -0.3, -0.014], 0.056, _scrap(), Vector3.ZERO, 0.006)
	for i in 5:
		for sx in [-1.0, 1.0]:
			box(gun, Vector3(0.0016, 0.009, 0.026), Vector3(sx * 0.0282, 0.03, -0.3 - i * 0.042), _dark(), Vector3.ZERO, 0.0)
	# roll bar kept low so it crosses under the front post in the sight picture; the grip on its
	# upright is a dyed rag wound over hose
	tube(gun, [Vector3(-0.027, -0.004, -0.4), Vector3(-0.058, 0.0, -0.4), Vector3(-0.066, 0.024, -0.4), Vector3(-0.064, 0.056, -0.4), Vector3(-0.048, 0.07, -0.4), Vector3(0.0, 0.0745, -0.4), Vector3(0.044, 0.068, -0.4), Vector3(0.052, 0.046, -0.4), Vector3(0.028, 0.026, -0.4)], 0.0075, _bare(), 8)
	cap(gun, Vector3(-0.066, 0.008, -0.4), Vector3(-0.0652, 0.056, -0.4), 0.0102, _rubber())
	lathe(gun, [0.0, 0.0108, 0.003, 0.0124, 0.04, 0.0128, 0.043, 0.0110], rm, Vector3(-0.0658, 0.012, -0.4), 12, 30.0, Vector3(-PI / 2.0, 0, 0))
	_rag(gun, Vector3(0.036, 0.071, -0.4), rm, 1, 0.065)          # and a strip of it knotted on the bar's far corner
	_weld(gun, Vector3(-0.028, -0.008, -0.39), Vector3(-0.028, -0.008, -0.41), 0.003)
	# folded bipod
	for sx in [-1.0, 1.0]:
		tube(gun, [Vector3(sx * 0.014, -0.004, -0.555), Vector3(sx * 0.02, -0.02, -0.44), Vector3(sx * 0.022, -0.026, -0.32)], 0.0048, st, 6)
		box(gun, Vector3(0.012, 0.005, 0.03), Vector3(sx * 0.022, -0.028, -0.31), st, Vector3.ZERO, 0.002)
	# charging handle on the left
	box(gun, Vector3(0.0016, 0.006, 0.13), Vector3(-0.0264, 0.03, -0.11), _dark(), Vector3.ZERO, 0.0)
	var bolt := _node(gun, "Bolt", Vector3(0, 0, -0.16))
	cap(bolt, Vector3(-0.026, 0.03, 0), Vector3(-0.042, 0.03, 0), 0.0048, _bare())
	# T handle: a bar sleeved in a length of rubber hose, wired on at both ends
	cap(bolt, Vector3(-0.045, 0.019, 0), Vector3(-0.045, 0.041, 0), 0.0034, _bare())
	lathe(bolt, [0.0, 0.0, 0.0, 0.0058, 0.002, 0.0063, 0.02, 0.0063, 0.022, 0.0058, 0.022, 0.0], _rubber(), Vector3(-0.045, 0.019, 0), 10, 30.0, Vector3(-PI / 2.0, 0, 0))
	for wy in [0.0215, 0.0385]:
		lathe(bolt, [0.0, 0.0062, 0.0, 0.0068, 0.0016, 0.0068, 0.0016, 0.0062], _bare(), Vector3(-0.045, wy, 0), 10, 30.0, Vector3(-PI / 2.0, 0, 0))
	# grip, stock
	_trigger(gun, -0.004, -0.01, st, 0.07, 0.036)
	plate(gun, [0.0, -0.008, 0.04, -0.008, 0.05, -0.034, 0.078, -0.104, 0.074, -0.116, 0.038, -0.116, 0.03, -0.104, 0.008, -0.044], 0.03, _bake(), Vector3.ZERO, 0.007)
	_band(gun, 0.015, 0.022, 0.05, -0.074, 0.03, _etape(), Vector3(PI / 2.0 - 0.38, 0, 0))
	plate(gun, [0.098, 0.056, 0.098, 0.0, 0.14, -0.022, 0.32, -0.052, 0.332, -0.042, 0.332, 0.05, 0.3, 0.06], 0.04, _wood(), Vector3.ZERO, 0.009)
	plate(gun, [0.329, -0.054, 0.345, -0.054, 0.345, 0.052, 0.329, 0.052], 0.041, _rubber(), Vector3.ZERO, 0.004)
	_band(gun, 0.02, 0.04, 0.2, 0.012, 0.06, _wrap(), Vector3(-0.08, 0, 0))
	_rag(gun, Vector3(-0.022, 0.0, 0.2), rm, 0, 0.1)
	_tally(gun, -0.0206, 0.034, 0.29, 13)
	_charm(gun, Vector3(-0.029, 0.05, 0.075), 6, _bare())
	_marker(gun, "Muzzle", Vector3(0, by, -0.78))
	_marker(gun, "Sight", Vector3(0, 0.1, 0.04))
	_marker(gun, "Eject", Vector3(0.03, 0.04, -0.09))
	# ammo can hung on the left, belt climbing into the tray
	var can := _paint("can", Color(0.17, 0.2, 0.12))
	box(mag, Vector3(0.07, 0.092, 0.118), Vector3(-0.062, -0.052, -0.12), can, Vector3.ZERO, 0.005)
	box(mag, Vector3(0.074, 0.008, 0.122), Vector3(-0.062, -0.004, -0.12), can, Vector3.ZERO, 0.003)
	box(mag, Vector3(0.0012, 0.02, 0.08), Vector3(-0.0975, -0.05, -0.12), _paint("stencil", Color(0.6, 0.5, 0.12)), Vector3.ZERO, 0.0)
	box(mag, Vector3(0.006, 0.03, 0.014), Vector3(-0.099, -0.02, -0.16), _bare(), Vector3.ZERO, 0.002)
	tube(mag, [Vector3(-0.09, -0.002, -0.07), Vector3(-0.062, 0.022, -0.068), Vector3(-0.034, -0.002, -0.07)], 0.002, _bare(), 5)
	var belt := _node(mag, "Belt")
	var pitch := Vector3(0.0064, 0.0096, 0.0)
	for i in 9:
		var bp := Vector3(-0.07, 0.0, -0.092) + pitch * float(i)
		_round(belt, bp, 0.056, 0.0048)
		box(belt, Vector3(0.011, 0.004, 0.012), bp + Vector3(0.003, 0.0045, -0.02), _blued(), Vector3(0, 0, 0.98), 0.001)
	belt.set_meta("pitch", pitch)
	_marker(gun, "MagGrip", Vector3(-0.062, -0.06, -0.12)).basis = _cup(-30.0)
	_marker(gun, "RackGrip", Vector3(-0.045, 0.03, -0.16)).basis = Basis(Vector3.UP, -PI / 2.0) * Basis(Vector3.BACK, PI / 2.0)
	_marker(gun, "CoverGrip", Vector3(-0.01, 0.1, 0.03)).basis = Basis(Vector3.UP, -PI / 2.0) * Basis(Vector3.RIGHT, 0.9)
	_hand(gun, "RH", Vector3(0.0, -0.06, 0.04), _grip(0.38), 1.0, 0.015, 0.022, true)
	_hand(gun, "LH", Vector3(-0.065, 0.031, -0.4), _grip(0.0, 0.0, -0.35), -1.0, 0.0128, 0.0128, false, 230.0)
	root.set_meta("hip", Vector3(0.13, -0.175, -0.34))
	root.set_meta("hip_rot", Vector3(0.03, 0.06, 0.08))
	# heavy: runs with the muzzle dipped and less swing across the body
	root.set_meta("sprint_pos", Vector3(-0.03, -0.005, 0.04))
	root.set_meta("sprint_rot", Vector3(-0.4, 0.28, 0.24))
	root.set_meta("ads_dist", 0.1)
	root.set_meta("reload", "belt")
	# heavy gun: a shallow cant held low and out, so the raised cover and the hand on it stay off-centre
	root.set_meta("reload_pos", Vector3(0.01, -0.055, -0.05))
	root.set_meta("reload_rot", Vector3(0.06, 0.1, -0.32))
	root.set_meta("cycle", "Bolt")
	root.set_meta("cycle_dz", 0.1)
	root.set_meta("cycle_fire", "belt")
	root.set_meta("rack_hand", "L")

# --- Whisper Crossbow: leaf-spring prod on a rifle tiller, spare bolts taped alongside.
const BOW_NOCK_REST := -0.292
const BOW_NOCK_COCKED := -0.02
const BOW_TIP := Vector3(0.245, 0.0, 0.064)

static func _crossbow(root: Node3D, gun: Node3D, mag: Node3D, rm: Material) -> void:
	var st := _park()
	var wd := _wood()
	plate(gun, [0.3, 0.024, 0.3, -0.074, 0.13, -0.03, 0.1, -0.01, 0.07, -0.004, 0.07, 0.024], 0.034, wd, Vector3.ZERO, 0.009)
	plate(gun, [0.07, 0.03, 0.07, -0.004, -0.36, 0.0, -0.405, 0.012, -0.405, 0.03], 0.03, wd, Vector3.ZERO, 0.006)
	plate(gun, [0.297, -0.076, 0.31, -0.076, 0.31, 0.026, 0.297, 0.026], 0.035, _rubber(), Vector3.ZERO, 0.004)
	box(gun, Vector3(0.012, 0.003, 0.43), Vector3(0, 0.0312, -0.17), _bare(), Vector3.ZERO, 0.001)                # flight rail
	plate(gun, [0.03, 0.03, 0.03, 0.048, 0.0, 0.05, -0.014, 0.04, -0.014, 0.03], 0.022, st, Vector3.ZERO, 0.003)   # latch housing
	box(gun, Vector3(0.004, 0.012, 0.006), Vector3(0, 0.04, -0.018), _bare(), Vector3.ZERO, 0.001)
	_trigger(gun, 0.02, -0.004, st, 0.06, 0.034)
	plate(gun, [0.03, -0.004, 0.066, -0.004, 0.09, -0.09, 0.082, -0.1, 0.054, -0.098, 0.036, -0.03], 0.028, _bake(), Vector3.ZERO, 0.007)
	_band(gun, 0.0145, 0.019, 0.064, -0.055, 0.026, _etape(), Vector3(PI / 2.0 - 0.28, 0, 0))
	# riser, stirrup
	plate(gun, [-0.35, -0.006, -0.35, 0.036, -0.392, 0.036, -0.392, -0.006], 0.05, st, Vector3.ZERO, 0.004)
	for sx in [-1.0, 1.0]:
		_screw(gun, Vector3(sx * 0.0255, 0.016, -0.371), 0.0045)
	tube(gun, [Vector3(-0.022, 0.012, -0.392), Vector3(-0.036, 0.012, -0.43), Vector3(-0.026, 0.012, -0.47), Vector3(0.0, 0.012, -0.482), Vector3(0.026, 0.012, -0.47), Vector3(0.036, 0.012, -0.43), Vector3(0.022, 0.012, -0.392)], 0.004, st, 6, 0.3)
	# leaf-spring limbs, pulleys; strings are posed by pose_bow()
	var pts := [Vector2(0.0, 0.0), Vector2(0.085, 0.007), Vector2(0.168, 0.028), Vector2(0.245, 0.064)]
	for sx in [-1.0, 1.0]:
		var limb := _node(gun, "LimbR" if sx > 0.0 else "LimbL", Vector3(sx * 0.022, 0.016, -0.37))
		for i in 3:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var d := b - a
			var mid := (a + b) * 0.5
			var ang := atan2(-d.y, sx * d.x)
			# laminated leaf: a sheet-steel back over a hardwood core over a black glass-fibre belly,
			# thinning toward the tip
			var hgt := 0.03 - i * 0.0045
			var nrm := Vector3(sin(ang), 0.0, cos(ang))
			var c := Vector3(sx * mid.x, 0, mid.y)
			box(limb, Vector3(d.length() + 0.004, hgt, 0.0026 - i * 0.0003), c - nrm * 0.0027, _park(), Vector3(0, ang, 0), 0.0008)
			box(limb, Vector3(d.length() + 0.004, hgt - 0.0016, 0.0028 - i * 0.0004), c, _pale_wood(), Vector3(0, ang, 0), 0.0008)
			box(limb, Vector3(d.length() + 0.004, hgt, 0.0024 - i * 0.0003), c + nrm * 0.0026, _poly(), Vector3(0, ang, 0), 0.0008)
			if i < 2:
				# a shorter helper leaf clamped under the root, like a cart spring
				box(limb, Vector3(d.length() * (0.9 - i * 0.3), hgt - 0.004, 0.0034), c - nrm * 0.0062 - Vector3(sx * i * 0.02, 0, 0), _scrap(), Vector3(0, ang, 0), 0.0012)
		# overmoulded rubber tip cap over the leaf ends
		var tp := Vector3(sx * BOW_TIP.x, 0, BOW_TIP.z)
		var td: Vector2 = (pts[3] as Vector2) - (pts[2] as Vector2)
		box(limb, Vector3(0.022, 0.024, 0.011), tp - Vector3(sx * 0.009, 0, 0.003), _rubber(), Vector3(0, atan2(-td.y, sx * td.x), 0), 0.003)
		lathe(limb, [-0.005, 0.0, -0.005, 0.02, -0.003, 0.022, 0.003, 0.022, 0.005, 0.02, 0.005, 0.0], st, Vector3(sx * BOW_TIP.x, 0, BOW_TIP.z), 12, 30.0, Vector3(PI / 2.0, 0, 0))
		_band(limb, 0.014, 0.004, 0.004, 0.0, 0.03, _etape(), Vector3(0, PI / 2.0, 0))
		var s := box(gun, Vector3(0.0022, 0.0022, 1.0), Vector3.ZERO, gm("string", K_CLOTH, Color(0.5, 0.46, 0.36), {"grime": 0.3}), Vector3.ZERO, 0.0)
		s.name = "StringR" if sx > 0.0 else "StringL"
	# reflex on a welded riser
	plate(gun, [-0.03, 0.03, -0.03, 0.05, -0.09, 0.05, -0.1, 0.03], 0.016, st, Vector3.ZERO, 0.002)
	var sy := _reflex(gun, -0.06, 0.05)
	# spare bolts taped to the left side: cut-down stubs that end behind the support hand,
	# fletching to the rear, field points forward
	for i in 3:
		var qy := -0.002 + i * 0.011
		lathe(gun, [-0.132, 0.0, -0.124, 0.0035, 0.0, 0.0035], _shaft(), Vector3(-0.021, qy, 0.02), 6)
		lathe(gun, [-0.122, 0.0039, -0.13, 0.0039, -0.14, 0.0], _steel(), Vector3(-0.021, qy, 0.02), 6)
		for k in 2:
			plate(gun, [0.0, 0.0, -0.045, 0.0, -0.035, 0.009, -0.006, 0.009], 0.0012, _fletch(), Vector3(-0.021, qy, 0.018), 0.0, 34.0, Vector3(0, 0, k * 1.6))
	_band(gun, 0.021, 0.02, -0.075, 0.012, 0.022, _tape())
	_band(gun, 0.021, 0.02, -0.26, 0.012, 0.022, rm)
	_rag(gun, Vector3(-0.022, 0.004, -0.26), rm, 0, 0.08)
	# the bolt on the rail
	var arrow := _node(gun, "Arrow")
	lathe(arrow, [-0.02, 0.0, -0.02, 0.0042, -0.4, 0.0042], _shaft(), Vector3(0, 0.0375, 0), 8)
	lathe(arrow, [-0.4, 0.0046, -0.412, 0.0046, -0.412, 0.0], st, Vector3(0, 0.0375, 0), 8)
	for k in 2:
		plate(arrow, [-0.408, 0.0, -0.444, 0.0, -0.412, 0.011], 0.0012, _bare(), Vector3(0, 0.0375, 0), 0.0, 34.0, Vector3(0, 0, k * PI / 2.0))
		plate(arrow, [-0.408, 0.0, -0.444, 0.0, -0.412, -0.011], 0.0012, _bare(), Vector3(0, 0.0375, 0), 0.0, 34.0, Vector3(0, 0, k * PI / 2.0))
	for k in 3:
		plate(arrow, [-0.03, 0.004, -0.085, 0.004, -0.07, 0.015, -0.034, 0.015], 0.0012, _fletch(), Vector3(0, 0.0375, 0), 0.0, 34.0, Vector3(0, 0, TAU * k / 3.0))
	_marker(gun, "Muzzle", Vector3(0, 0.0375, -0.44))
	_marker(gun, "Sight", Vector3(0, sy, 0.02))
	_marker(gun, "MagGrip", Vector3(0.0, 0.04, -0.1)).basis = Basis(Vector3.UP, -PI / 2.0) * Basis(Vector3.RIGHT, 0.6)
	_marker(gun, "RackGrip", Vector3(-0.012, 0.04, BOW_NOCK_REST)).basis = Basis(Vector3.UP, -PI / 2.0) * Basis(Vector3.BACK, PI / 2.0)
	_hand(gun, "RH", Vector3(0.0, -0.05, 0.062), _grip(0.27), 1.0, 0.0145, 0.02, true)
	_hand(gun, "LH", Vector3(0.0, 0.014, -0.2), _cup(42.0), -1.0, 0.016, 0.018, false, 170.0)
	root.set_meta("hip", Vector3(0.14, -0.152, -0.35))
	root.set_meta("hip_rot", Vector3(0.03, 0.06, 0.07))
	root.set_meta("ads_dist", 0.14)
	root.set_meta("reload", "bow")
	# cocking pulls the hand back toward the eye: keep the bow low and right so the arm stays off-centre
	root.set_meta("reload_pos", Vector3(0.015, -0.035, -0.02))
	root.set_meta("reload_rot", Vector3(0.1, 0.08, -0.35))
	root.set_meta("rack_hand", "L")
	pose_bow(root, 1.0)

# Draw state of the crossbow: 0 = loosed, 1 = cocked on the latch.
static func pose_bow(root: Node3D, t: float) -> void:
	var gun := root.get_node_or_null("Gun") as Node3D
	if gun == null:
		return
	var nock := Vector3(0, 0.0375, lerpf(BOW_NOCK_REST, BOW_NOCK_COCKED, t))
	for sx in [-1.0, 1.0]:
		var limb := gun.get_node_or_null("LimbR" if sx > 0.0 else "LimbL") as Node3D
		var s := gun.get_node_or_null("StringR" if sx > 0.0 else "StringL") as Node3D
		if limb == null or s == null:
			continue
		limb.rotation.y = -sx * 0.2 * t
		var tip: Vector3 = limb.transform * Vector3(sx * BOW_TIP.x, 0.021, BOW_TIP.z + 0.02)
		var d := nock - tip
		var z := d.normalized()
		var x := Vector3.UP.cross(z).normalized()
		s.transform = Transform3D(Basis(x, z.cross(x), d), tip + d * 0.5)

# ---------------- melee ----------------
# freshly stoned edge: bright, fine-scratched, no rust
static func _honed() -> ShaderMaterial: return gm("honed", K_METAL, Color(0.6, 0.6, 0.6), {"metal": 1.0, "rough": 0.2, "rust": 0.0, "wear": 0.4, "wear_col": Color(0.85, 0.85, 0.83), "grime": 0.05, "fill": 0.06})
# ground bevel: bare steel, scratched, a little rust in the pits
static func _ground() -> ShaderMaterial: return gm("ground", K_METAL, Color(0.42, 0.42, 0.41), {"metal": 0.95, "rough": 0.34, "rust": 0.18, "wear": 0.9, "wear_col": Color(0.66, 0.65, 0.62), "rust_col": Color(0.2, 0.085, 0.035), "grime": 0.3})

static func _poly_at(pl: Array, u: float) -> Vector2:
	# point at a share u of a polyline's length
	var tot := 0.0
	for i in pl.size() - 1:
		tot += ((pl[i + 1] as Vector2) - (pl[i] as Vector2)).length()
	var want := u * tot
	for i in pl.size() - 1:
		var a: Vector2 = pl[i]
		var b: Vector2 = pl[i + 1]
		var l := (b - a).length()
		if want <= l or i == pl.size() - 2:
			return a.lerp(b, clampf(want / maxf(l, 1e-6), 0.0, 1.0))
		want -= l
	return pl[pl.size() - 1]

# A ground blade in the YZ plane: spine and edge polylines as (z, y) that meet at the tip. Flat
# faces (`body`, rusty) run from the spine to the grind line, a ground bevel takes it down to a
# thin bright honed strip at the edge. `notch` lists stations where the spine is chipped.
static func _blade(parent: Node3D, spine: Array, edge: Array, th: float, body: Material, grind := 0.45, n := 16, notch := []) -> void:
	var key := "blade_%d" % str([spine, edge, th, grind, n, notch]).hash()
	if not _meshes.has(key):
		var sb := SurfaceTool.new()
		sb.begin(Mesh.PRIMITIVE_TRIANGLES)
		var sg := SurfaceTool.new()
		sg.begin(Mesh.PRIMITIVE_TRIANGLES)
		var sh := SurfaceTool.new()
		sh.begin(Mesh.PRIMITIVE_TRIANGLES)
		var rows: Array = []
		for i in n + 1:
			var u := float(i) / float(n)
			var s := _poly_at(spine, u)
			var e := _poly_at(edge, u)
			if notch.has(i):
				s = s.lerp(e, 0.07)
			var g := e.lerp(s, grind)
			var h := e.lerp(s, 0.13)
			var t := th * 0.5 * (1.0 - pow(u, 6.0) * 0.6)
			rows.append([Vector3(0, s.y, s.x), Vector3(0, g.y, g.x), Vector3(0, h.y, h.x), Vector3(0, e.y, e.x), t])
		for i in n:
			var A: Array = rows[i]
			var B: Array = rows[i + 1]
			var ta: float = A[4]
			var tb: float = B[4]
			for sx in [-1.0, 1.0]:
				var X := Vector3(sx, 0, 0)
				# flat
				_quad_c(sb, (A[0] as Vector3) + X * ta, (A[1] as Vector3) + X * ta, (B[1] as Vector3) + X * tb, (B[0] as Vector3) + X * tb, X, X, X, X, C_FLAT, C_FLAT, C_FLAT, C_FLAT)
				# bevel
				var a0: Vector3 = (A[1] as Vector3) + X * ta
				var a1: Vector3 = (A[2] as Vector3) + X * (ta * 0.16)
				var b1: Vector3 = (B[2] as Vector3) + X * (tb * 0.16)
				var b0: Vector3 = (B[1] as Vector3) + X * tb
				var nb := (a1 - a0).cross(b0 - a0).normalized()
				if nb.x * sx < 0.0:
					nb = -nb
				_quad_c(sg, a0, a1, b1, b0, nb, nb, nb, nb, C_EDGE, C_FLAT, C_FLAT, C_EDGE)
				# honed strip
				var c0: Vector3 = A[3]
				var c1: Vector3 = B[3]
				var nh := (c0 - a1).cross(b1 - a1).normalized()
				if nh.x * sx < 0.0:
					nh = -nh
				_quad_c(sh, a1, c0, c1, b1, nh, nh, nh, nh, C_FLAT, C_FLAT, C_FLAT, C_FLAT)
			# spine
			var sd := ((B[0] as Vector3) - (A[0] as Vector3))
			var away := ((A[0] as Vector3) - (A[3] as Vector3)).normalized()
			var ns := (away - sd.normalized() * away.dot(sd.normalized())).normalized()
			_quad_c(sb, (A[0] as Vector3) + Vector3(ta, 0, 0), (A[0] as Vector3) - Vector3(ta, 0, 0), (B[0] as Vector3) - Vector3(tb, 0, 0), (B[0] as Vector3) + Vector3(tb, 0, 0), ns, ns, ns, ns, C_EDGE, C_EDGE, C_EDGE, C_EDGE)
		# heel cap where the blade meets the guard
		var R0: Array = rows[0]
		var t0: float = R0[4]
		var bk := ((R0[0] as Vector3) - ((rows[1] as Array)[0] as Vector3)).normalized()
		_quad_c(sb, (R0[0] as Vector3) + Vector3(t0, 0, 0), (R0[0] as Vector3) - Vector3(t0, 0, 0), (R0[3] as Vector3), (R0[3] as Vector3), bk, bk, bk, bk, C_EDGE, C_EDGE, C_EDGE, C_EDGE)
		_meshes[key] = [sb.commit(), sg.commit(), sh.commit()]
	var ms: Array = _meshes[key]
	_mi(parent, ms[0], body)
	_mi(parent, ms[1], _ground())
	_mi(parent, ms[2], _honed())

# Built pointing down -Z with the grip at the origin; ViewRig holds it up and swings it.
static func build_melee(e: Dictionary) -> Node3D:
	var key := "m_%s_%d" % [e.get("id", "fists"), int(fov_on)]
	if not _proto.has(key):
		_proto[key] = _build_melee({"id": e.get("id", "fists"), "rarity": 0})
	return _instance(_proto[key], e)

static func _build_melee(e: Dictionary) -> Node3D:
	var id: String = e.get("id", "fists")
	var root := Node3D.new()
	root.name = "VM_melee_" + id
	var swing := _node(root, "Swing")
	var rm := _rarity_mat(e)
	var hb := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	var gw := 0.014
	match id:
		"knife":
			plate(swing, [0.045, -0.014, 0.05, 0.0, 0.045, 0.014, -0.07, 0.013, -0.074, 0.0, -0.07, -0.013], 0.022, _poly(), Vector3.ZERO, 0.006)
			for i in 5:
				box(swing, Vector3(0.0235, 0.027, 0.004), Vector3(0, 0, 0.03 - i * 0.02), _etape(), Vector3.ZERO, 0.002)
			plate(swing, [-0.07, -0.024, -0.07, 0.02, -0.078, 0.02, -0.078, -0.024], 0.012, _bare(), Vector3.ZERO, 0.002)
			_blade(swing, [Vector2(-0.078, 0.016), Vector2(-0.2, 0.016), Vector2(-0.25, 0.0)],
				[Vector2(-0.078, -0.016), Vector2(-0.2, -0.016), Vector2(-0.235, -0.01), Vector2(-0.25, 0.0)], 0.005, _steel(), 0.5, 12, [9])
			for i in 6:
				box(swing, Vector3(0.005, 0.004, 0.005), Vector3(0, 0.0165, -0.09 - i * 0.012), _dark(), Vector3(0.6, 0, 0), 0.0)
			_rag(swing, Vector3(0, -0.014, 0.046), rm, 0, 0.06)
		"machete":
			plate(swing, [0.05, -0.016, 0.058, 0.0, 0.05, 0.016, -0.075, 0.014, -0.075, -0.014], 0.024, _wrap(), Vector3.ZERO, 0.007)
			_screw(swing, Vector3(-0.0122, 0, 0.044), 0.0035, _brass())
			# a ground blade: rusty flats, a scratched bevel and a bright stoned edge along the
			# bottom, the spine chipped where it has been used on more than brush
			_blade(swing, [Vector2(-0.075, 0.016), Vector2(-0.3, 0.03), Vector2(-0.47, 0.048), Vector2(-0.515, 0.03)],
				[Vector2(-0.075, -0.014), Vector2(-0.3, -0.02), Vector2(-0.5, -0.004), Vector2(-0.515, 0.03)], 0.0046, _scrap(), 0.42, 18, [5, 6, 11])
			# a brass guard plate and the grip bound in friction tape over the wood
			plate(swing, [-0.071, -0.019, -0.071, 0.021, -0.079, 0.021, -0.079, -0.019], 0.016, _brass(), Vector3.ZERO, 0.002)
			for z in [-0.066, 0.012]:
				_band(swing, 0.0112, 0.0138, z, 0.0, 0.012, _etape(), Vector3(0.14, 0, 0))
			_band(swing, 0.012, 0.0155, 0.048, 0.0, 0.008, rm)
			_rag(swing, Vector3(0, -0.016, 0.052), rm, 0, 0.07)
		"wrench":
			gw = 0.012
			plate(swing, [0.06, -0.013, 0.07, 0.0, 0.06, 0.013, -0.3, 0.011, -0.3, -0.011], 0.012, _paint("red", Color(0.42, 0.06, 0.04)), Vector3.ZERO, 0.003)
			plate(swing, [-0.3, -0.016, -0.3, 0.02, -0.33, 0.045, -0.4, 0.05, -0.41, 0.03, -0.37, 0.03, -0.355, 0.018, -0.355, -0.004, -0.4, -0.012, -0.405, -0.034, -0.36, -0.04, -0.32, -0.03], 0.016, _steel(), Vector3.ZERO, 0.003)
			lathe(swing, [-0.006, 0.0, -0.006, 0.009, 0.006, 0.009, 0.006, 0.0], _bare(), Vector3(0, 0.03, -0.326), 8, 30.0, Vector3(0, PI / 2.0, 0))
			_band(swing, 0.006, 0.013, 0.02, 0.0, 0.06, _etape())
			_band(swing, 0.006, 0.012, -0.08, 0.0, 0.02, rm)
		"bat":
			gw = 0.013
			lathe(swing, [0.07, 0.0, 0.07, 0.016, 0.062, 0.017, 0.055, 0.0125, -0.1, 0.0135, -0.4, 0.029, -0.6, 0.032, -0.615, 0.026, -0.62, 0.0], _pale_wood(), Vector3.ZERO, 12, 50.0)
			lathe(swing, [0.05, 0.0138, 0.046, 0.0148, -0.06, 0.0152, -0.064, 0.0142], _etape(), Vector3.ZERO, 12)
			for k in 9:
				var a := k * 2.4
				var z := -0.4 - k * 0.022
				var dir := Vector3(cos(a), sin(a), 0)
				tube(swing, [dir * 0.018 + Vector3(0, 0, z), dir * 0.062 + Vector3(0, 0, z - 0.004)], 0.0016, _bare(), 5)
				ball(swing, 0.0034, dir * 0.03 + Vector3(0, 0, z), _scrap())
			coil(swing, -0.42, -0.56, 0.0325, 0.0325, 4.0, 0.0014, _scrap())
			_rag(swing, Vector3(0, -0.016, 0.06), rm, 0, 0.07)
		"axe":
			gw = 0.012
			plate(swing, [0.1, -0.016, 0.11, 0.0, 0.1, 0.016, -0.2, 0.013, -0.52, 0.016, -0.6, 0.014, -0.6, -0.014, -0.52, -0.016, -0.2, -0.013], 0.024, _wood(), Vector3.ZERO, 0.007)
			plate(swing, [-0.51, 0.014, -0.5, 0.05, -0.47, 0.12, -0.52, 0.132, -0.6, 0.128, -0.635, 0.11, -0.6, 0.05, -0.59, 0.014, -0.6, -0.03, -0.51, -0.03], 0.018, _paint("red", Color(0.4, 0.05, 0.035)), Vector3.ZERO, 0.004)
			plate(swing, [-0.474, 0.118, -0.466, 0.14, -0.52, 0.152, -0.61, 0.148, -0.646, 0.122, -0.63, 0.108, -0.6, 0.126, -0.52, 0.13], 0.006, _ground(), Vector3.ZERO, 0.0025)
			# a bright stoned strip along the bit's very edge
			plate(swing, [-0.468, 0.137, -0.52, 0.149, -0.61, 0.145, -0.642, 0.121, -0.646, 0.124, -0.612, 0.149, -0.52, 0.153, -0.466, 0.141], 0.0025, _honed(), Vector3.ZERO, 0.0008)
			_band(swing, 0.012, 0.014, 0.04, 0.0, 0.07, _etape())
			_band(swing, 0.012, 0.015, -0.44, 0.0, 0.03, rm)
			_rag(swing, Vector3(-0.012, -0.012, -0.44), rm, 0, 0.08)
		"sledge":
			gw = 0.013
			lathe(swing, [0.1, 0.0, 0.1, 0.015, 0.09, 0.016, -0.2, 0.013, -0.74, 0.015, -0.74, 0.0], _wood(), Vector3.ZERO, 10, 50.0)
			# a big square drop-forged head, chamfered, both faces mushroomed and battered from use,
			# a steel wedge splitting the handle end and a welded collar where it enters the eye
			var hz := -0.722
			box(swing, Vector3(0.09, 0.244, 0.09), Vector3(0, 0, hz), _scrap(), Vector3.ZERO, 0.01)
			for sy in [-1.0, 1.0]:
				box(swing, Vector3(0.1, 0.02, 0.1), Vector3(0, sy * 0.128, hz), _steel(), Vector3(0.04 * sy, 0.0, 0.05), 0.008)    # striking face
				box(swing, Vector3(0.093, 0.006, 0.093), Vector3(0, sy * 0.11, hz), _bare(), Vector3.ZERO, 0.002)                  # forge flash
				for k in 3:
					var ca := k * 2.1 + (0.6 if sy > 0.0 else 0.0)
					box(swing, Vector3(0.012, 0.008, 0.006), Vector3(cos(ca) * 0.05, sy * 0.134, hz + sin(ca) * 0.05), _dark(), Vector3(0.3, ca, 0.2), 0.0)   # chips
			box(swing, Vector3(0.004, 0.034, 0.014), Vector3(0, 0, hz - 0.046), _bare(), Vector3.ZERO, 0.001)                              # wedge
			lathe(swing, [-0.666, 0.0168, -0.67, 0.021, -0.678, 0.021, -0.678, 0.0168], _bare(), Vector3.ZERO, 8, 20.0)
			_weld(swing, Vector3(-0.022, -0.02, hz + 0.046), Vector3(-0.022, 0.02, hz + 0.046), 0.002)
			_tally(swing, -0.0455, 0.0, hz + 0.01, 5)
			_band(swing, 0.0135, 0.0135, 0.03, 0.0, 0.09, _etape())
			_band(swing, 0.014, 0.014, -0.6, 0.0, 0.04, rm)
			coil(swing, -0.64, -0.67, 0.016, 0.016, 5.0, 0.0012, _bare())
		"claws":
			_claw_arm(swing, gm("fur", K_LEATHER, Color(0.1, 0.075, 0.05), {"rough": 0.95, "grime": 0.5, "bump": 2.0}), gm("claw", K_POLY, Color(0.4, 0.37, 0.3), {"rough": 0.3, "wear_col": Color(0.7, 0.66, 0.55)}), 0.06, true)
		"vamp_claws":
			_claw_arm(swing, gm("pale", K_SKIN, Color(0.55, 0.54, 0.58), {"rough": 0.5, "grime": 0.35}), gm("nail", K_POLY, Color(0.06, 0.02, 0.03), {"rough": 0.25, "wear_col": Color(0.3, 0.1, 0.12)}), 0.04, false)
		"rot_fists":
			_claw_arm(swing, gm("rotskin", K_SKIN, Color(0.24, 0.29, 0.19), {"rough": 0.8, "grime": 0.9, "bump": 1.6}), gm("bone", K_POLY, Color(0.5, 0.47, 0.38), {"rough": 0.6, "wear_col": Color(0.7, 0.68, 0.6)}), 0.022, false)
		_:
			gw = 0.008
	if id != "claws" and id != "vamp_claws" and id != "rot_fists":
		_hand(swing, "RH", Vector3(0, 0, 0.0), hb, 1.0, gw, gw + 0.002, false, 225.0 if id != "fists" else 250.0)
	root.set_meta("hip", Vector3(0.16, -0.13, -0.32))
	root.set_meta("melee", true)
	root.set_meta("melee_id", id)
	var blade := {"knife": Vector2(0.09, 0.25), "machete": Vector2(0.12, 0.5), "wrench": Vector2(0.26, 0.41), "bat": Vector2(0.3, 0.62),
		"axe": Vector2(0.48, 0.64), "sledge": Vector2(0.62, 0.82), "claws": Vector2(0.14, 0.24), "vamp_claws": Vector2(0.14, 0.22)}
	if blade.has(id):
		root.set_meta("trail", blade[id])
	return _finish(root)

# Monster forearm for the cursed forms: reaches forward, fingers spread, claws out.
static func _claw_arm(parent: Node3D, skin: Material, claw: Material, claw_len: float, fur: bool) -> void:
	var arm := _node(parent, "Arm")
	arm.set_meta("sx", 1.0)
	lathe(arm, [-0.07, 0.0, -0.07, 0.03, -0.03, 0.034, 0.1, 0.042, 0.3, 0.056, 0.6, 0.064, 0.6, 0.0], skin, Vector3.ZERO, 12, 60.0)
	ball(parent, 0.045, Vector3(0, 0.0, -0.085), skin, Vector3(1.0, 0.5, 1.05))
	if fur:
		for i in 14:
			var a := i * 2.1
			var z := 0.02 + i * 0.03
			var r := 0.036 + z * 0.045
			lathe(arm, [0.0, 0.012, -0.04, 0.0], skin, Vector3(cos(a) * r, sin(a) * r, z), 5, 60.0, Vector3(sin(a) * 0.5, -cos(a) * 0.5, 0))
	for k in 4:
		var x := -0.033 + k * 0.022
		var spread := (k - 1.5) * 0.12
		var k0 := Vector3(x, 0.006, -0.12)
		var k1 := k0 + Vector3(sin(spread) * 0.04, 0.004, -0.04)
		var k2 := k1 + Vector3(sin(spread) * 0.03, -0.012, -0.03)
		cap(parent, k0, k1, 0.0105, skin)
		cap(parent, k1, k2, 0.0092, skin)
		lathe(parent, [0.0, 0.0, 0.0, 0.0075, -claw_len * 0.5, 0.0055, -claw_len - 0.03, 0.0], claw, k2, 6, 60.0, Vector3(-0.5, spread, 0))
	var t0 := Vector3(0.042, -0.004, -0.07)
	var t1 := t0 + Vector3(0.022, -0.006, -0.035)
	cap(parent, t0, t1, 0.0115, skin)
	lathe(parent, [0.0, 0.0, 0.0, 0.0075, -claw_len * 0.5, 0.005, -claw_len - 0.02, 0.0], claw, t1, 6, 60.0, Vector3(-0.3, -0.5, 0))

# ---------------- held items ----------------
static func build_item(kind: String) -> Node3D:
	var key := "i_%s_%d" % [kind, int(fov_on)]
	if not _proto.has(key):
		_proto[key] = _build_item(kind)
	return _instance(_proto[key], {})

static func _build_item(kind: String) -> Node3D:
	var root := Node3D.new()
	root.name = "VM_item_" + kind
	var gw := 0.02
	match kind:
		"frag":
			gw = 0.027
			var body := gm("fragbody", K_METAL, Color(0.1, 0.13, 0.08), {"metal": 0.4, "rough": 0.6, "rust": 0.35, "wear": 1.2})
			var pf: Array = [0.0, 0.0]
			for i in 5:
				var t := (i + 0.5) / 5.0
				var r := sin(t * PI) * 0.014 + 0.02
				var z := -0.036 + i * 0.0145
				pf.append_array([z, r - 0.003, z + 0.002, r, z + 0.0125, r, z + 0.0145, r - 0.003])
			pf.append_array([0.0365, 0.0])
			var m := lathe(root, pf, body, Vector3.ZERO, 12, 25.0, Vector3(-PI / 2.0, 0, 0))
			m.position = Vector3(0, -0.0, 0)
			for k in 8:
				var a := TAU * k / 8.0
				box(root, Vector3(0.002, 0.07, 0.002), Vector3(cos(a) * 0.0335, 0.0, sin(a) * 0.0335), _dark(), Vector3.ZERO, 0.0)
			cyl(root, 0.009, 0.02, Vector3(0, 0.046, 0), _bare(), false, -1.0, 8)
			plate(root, [0.0, 0.052, 0.012, 0.056, 0.03, 0.02, 0.034, -0.02, 0.03, -0.022, 0.024, 0.016, 0.006, 0.046], 0.012, _bare(), Vector3.ZERO, 0.001, 34.0, Vector3(0, PI / 2.0, 0))
			var pin := TorusMesh.new()
			pin.inner_radius = 0.009
			pin.outer_radius = 0.0112
			pin.rings = 12
			pin.ring_segments = 5
			_mi(root, pin, _bare(), Vector3(-0.016, 0.05, 0), Vector3(0, 0, PI / 2.0))
		"molotov":
			gw = 0.026
			var glass := gm("bottle", K_POLY, Color(0.06, 0.12, 0.05), {"rough": 0.12, "wear_col": Color(0.2, 0.3, 0.16), "grime": 0.6})
			lathe(root, [-0.07, 0.0, -0.07, 0.026, -0.066, 0.03, 0.03, 0.03, 0.055, 0.014, 0.1, 0.0125, 0.104, 0.0145, 0.11, 0.0145, 0.11, 0.0], glass, Vector3.ZERO, 14, 40.0, Vector3(-PI / 2.0, 0, 0))
			lathe(root, [-0.04, 0.0305, -0.04, 0.031, 0.01, 0.031, 0.01, 0.0305], gm("label", K_CLOTH, Color(0.4, 0.34, 0.22), {"grime": 0.8}), Vector3.ZERO, 14, 30.0, Vector3(-PI / 2.0, 0, 0))
			var rag := _cloth("molrag", Color(0.36, 0.3, 0.2))
			lathe(root, [0.096, 0.0125, 0.1, 0.0165, 0.13, 0.014, 0.15, 0.008, 0.156, 0.0], rag, Vector3.ZERO, 8, 50.0, Vector3(-PI / 2.0, 0, 0))
			box(root, Vector3(0.002, 0.05, 0.018), Vector3(0.012, 0.09, 0.004), rag, Vector3(0.1, 0.3, -0.25), 0.0006)
			var flame := _node(root, "Flame", Vector3(0, 0.16, 0))
			for k in 3:
				lathe(flame, [-0.012, 0.0, -0.006, 0.011 - k * 0.002, 0.012, 0.009 - k * 0.002, 0.04 + k * 0.012, 0.0], glow(Color(1.0, 0.5 + k * 0.15, 0.08 + k * 0.1, 0.8), 3.0 + k), Vector3(k * 0.003 - 0.003, 0, 0), 7, 60.0, Vector3(-PI / 2.0, 0, 0))
		"noisemaker":
			gw = 0.03
			box(root, Vector3(0.062, 0.04, 0.085), Vector3.ZERO, _paint("hazard", Color(0.5, 0.38, 0.05)), Vector3.ZERO, 0.005)
			lathe(root, [0.0, 0.0, 0.0, 0.022, 0.004, 0.024, 0.008, 0.02, 0.008, 0.0], _bare(), Vector3(0, 0.02, -0.012), 12, 30.0, Vector3(-PI / 2.0, 0, 0))
			for k in 6:
				var a := TAU * k / 6.0
				box(root, Vector3(0.012, 0.001, 0.0025), Vector3(cos(a) * 0.01, 0.0285, -0.012 + sin(a) * 0.01), _dark(), Vector3(0, -a, 0), 0.0)
			ball(root, 0.0045, Vector3(0.02, 0.022, 0.03), glow(Color(1.0, 0.1, 0.06), 6.0))
			tube(root, [Vector3(-0.02, 0.02, 0.03), Vector3(-0.03, 0.036, 0.01), Vector3(-0.012, 0.03, -0.012)], 0.0014, _paint("wire", Color(0.5, 0.06, 0.04)), 5)
			tube(root, [Vector3(-0.014, 0.02, 0.034), Vector3(-0.034, 0.03, 0.03), Vector3(-0.032, 0.0, 0.01)], 0.0014, _paint("wire2", Color(0.05, 0.12, 0.4)), 5)
			_band(root, 0.031, 0.02, 0.012, 0.0, 0.018, _tape())
		"bandage":
			gw = 0.026
			var gauze := _cloth("gauze", Color(0.62, 0.58, 0.5))
			lathe(root, [-0.03, 0.006, -0.03, 0.03, -0.027, 0.032, 0.027, 0.032, 0.03, 0.03, 0.03, 0.006], gauze, Vector3.ZERO, 14, 30.0, Vector3(-PI / 2.0, 0, 0))
			box(root, Vector3(0.0022, 0.012, 0.03), Vector3(0.0322, 0.01, 0.0), _paint("stain", Color(0.3, 0.04, 0.03)), Vector3(0.1, 0, 0), 0.0)
			var strip := box(root, Vector3.ONE, Vector3.ZERO, gauze, Vector3.ZERO, 0.0)
			strip.name = "Strip"
			strip.visible = false
			var lh := _hand(root, "LH", Vector3.ZERO, Basis(), -1.0, 0.012, 0.014, false, 250.0)
			lh.visible = false
			var arm := lh.get_node("Arm") as Node3D
			for i in 5:
				var z := 0.035 + i * 0.019
				var r := 0.0352 + z * 0.03 + i * 0.0004
				var w := lathe(arm, [z - 0.011, r - 0.002, z - 0.009, r, z + 0.009, r, z + 0.011, r - 0.002], gauze, Vector3.ZERO, 12, 20.0, Vector3(0.0, 0.0, i * 0.7))
				w.name = "Wrap%d" % i
				w.rotation = Vector3(0.06 * (1.0 if i % 2 == 0 else -1.0), 0.0, 0.0)
			root.set_meta("use_style", "wrap")
		_:
			gw = 0.012
			var brl := gm("syrglass", K_POLY, Color(0.25, 0.3, 0.3), {"rough": 0.1, "wear_col": Color(0.5, 0.55, 0.55), "grime": 0.4})
			lathe(root, [-0.06, 0.0, -0.06, 0.0105, 0.045, 0.0105, 0.05, 0.004, 0.06, 0.003, 0.06, 0.0], brl, Vector3.ZERO, 10, 30.0, Vector3(-PI / 2.0, 0, 0))
			var dose := _node(root, "Dose", Vector3(0, 0.01, 0))
			lathe(dose, [-0.06, 0.0108, 0.0, 0.0108], glow(Color(0.2, 0.9, 0.45, 0.5), 1.4), Vector3.ZERO, 10, 30.0, Vector3(-PI / 2.0, 0, 0))
			lathe(root, [-0.062, 0.0, -0.062, 0.017, -0.058, 0.017, -0.058, 0.0], _bare(), Vector3.ZERO, 10, 30.0, Vector3(-PI / 2.0, 0, 0))
			var plunger := _node(root, "Plunger")
			lathe(plunger, [-0.11, 0.0, -0.11, 0.011, -0.106, 0.011, -0.106, 0.003, -0.06, 0.003], _bare(), Vector3.ZERO, 8, 30.0, Vector3(-PI / 2.0, 0, 0))
			lathe(plunger, [-0.061, 0.0, -0.061, 0.0098, -0.056, 0.0098, -0.056, 0.0], _rubber(), Vector3.ZERO, 10, 30.0, Vector3(-PI / 2.0, 0, 0))
			tube(root, [Vector3(0, 0.06, 0), Vector3(0, 0.105, 0)], 0.0008, _alu(), 4)
			_band(root, 0.0105, 0.0105, 0.0, 0.01, 0.012, _tape(), Vector3(PI / 2.0, 0, 0))
			var lh2 := _hand(root, "LH", Vector3.ZERO, Basis(), -1.0, 0.012, 0.014, false, 250.0)
			lh2.visible = false
			root.set_meta("use_style", "inject")
	_hand(root, "RH", Vector3(0, -0.006, 0.0), _grip(0.0), 1.0, gw, gw, false, 215.0)
	root.set_meta("hip", Vector3(0.14, -0.12, -0.3))
	root.set_meta("item", true)
	return _finish(root)
