class_name Shaders
extends RefCounted
# Code-generated shaders: water (toxic or lake), and the full-screen post-process
# that sells damage, cold, sickness, night vision and the curses.

static func water_material(toxic := true) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D noise_tex : source_color;
uniform vec4 deep_color : source_color = vec4(0.06, 0.18, 0.08, 1.0);
uniform vec4 glow_color : source_color = vec4(0.35, 0.9, 0.25, 1.0);
uniform float glow = 1.0;
uniform float alpha = 0.92;
// the sky it mirrors (World.update_lighting feeds the live palette in)
uniform vec4 sky_hor : source_color = vec4(0.6, 0.6, 0.42, 1.0);
uniform vec4 sky_zen : source_color = vec4(0.25, 0.26, 0.2, 1.0);
uniform float sheen = 0.0;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += (sin(w.x * 0.9 + TIME * 1.3) + cos(w.z * 0.8 + TIME * 1.1)) * 0.04;
}

void fragment() {
	vec3 w = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 uv = w.xz * 0.06;
	float n1 = texture(noise_tex, uv + TIME * vec2(0.02, 0.05)).r;
	float n2 = texture(noise_tex, uv * 2.3 - TIME * vec2(0.04, 0.03)).r;
	float n = (n1 + n2) * 0.5;
	vec3 col = mix(deep_color.rgb, glow_color.rgb, n * n * 1.6);
	float swirl = sin(uv.x * 5.0 + uv.y * 3.0 + TIME + n1 * 6.0);
	col += glow_color.rgb * 0.2 * smoothstep(0.6, 1.0, swirl);
	ALBEDO = col * 0.5;
	EMISSION = col * (0.25 + n * 0.8) * glow;
	if (sheen > 0.0) {
		// wind ripples tilt the normal; the surface mirrors the sky, strongest at grazing angles
		float T = TIME;
		float rx = sin(w.x * 1.3 + w.z * 0.4 + T * 1.1) * 0.5 + sin(w.x * 0.7 - w.z * 1.9 + T * 0.8) * 0.35 + sin(w.x * 3.1 + w.z * 2.3 + T * 1.7) * 0.15;
		float rz = sin(w.z * 1.1 - w.x * 0.5 + T * 0.9) * 0.5 + sin(w.z * 0.6 + w.x * 1.7 + T * 1.2) * 0.35 + sin(w.z * 2.9 - w.x * 2.6 + T * 1.5) * 0.15;
		float fade_r = 1.0 - smoothstep(8.0, 70.0, length(VERTEX)) * 0.7;
		// small wind chop up close: breaks the sky's reflection into ripples and glints
		float near_r = 1.0 - smoothstep(4.0, 32.0, length(VERTEX));
		float cx = sin(w.x * 6.3 + w.z * 2.2 + T * 2.9) * 0.6 + sin(w.x * 9.7 - w.z * 5.1 + T * 3.7) * 0.4;
		float cz = sin(w.z * 5.7 - w.x * 2.8 + T * 2.4) * 0.6 + sin(w.z * 11.3 + w.x * 4.4 + T * 4.1) * 0.4;
		rx += cx * 0.55 * near_r;
		rz += cz * 0.55 * near_r;
		vec3 nw = normalize(vec3((rx + (n1 - 0.5) * 0.4) * 0.07 * fade_r, 1.0, (rz + (n2 - 0.5) * 0.4) * 0.07 * fade_r));
		NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
		vec3 rv = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
		float fres = 0.04 + 0.96 * pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 5.0);
		vec3 sky = mix(sky_hor.rgb, sky_zen.rgb, smoothstep(0.0, 0.45, rv.y));
		// the far shore and its tree line mirrored as a dark band along the horizon,
		// so open water never reads as a sheet of sky-coloured ground
		float az = atan(rv.z, rv.x);
		float ridge = 0.05 + texture(noise_tex, vec2(az * 0.32, 0.37)).r * 0.07 + texture(noise_tex, vec2(az * 2.1, 0.71)).r * 0.035;
		float shore = 1.0 - smoothstep(ridge - 0.02, ridge + 0.02, rv.y);
		sky = mix(sky, sky_zen.rgb * vec3(0.16, 0.15, 0.13), shore * 0.9);
		EMISSION += sky * fres * sheen;
		ALBEDO *= 1.0 - fres * 0.6;
	}
	ROUGHNESS = 0.08;
	SPECULAR = 0.8;
	ALPHA = alpha;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("noise_tex", Proc.noise_tile(256))
	if not toxic:
		# the lake and the river: murky, silted, an oily olive sheen off the sky
		m.set_shader_parameter("deep_color", Color(0.03, 0.04, 0.028))
		m.set_shader_parameter("glow_color", Color(0.13, 0.15, 0.09))
		m.set_shader_parameter("glow", 0.08)
		m.set_shader_parameter("alpha", 0.94)
		m.set_shader_parameter("sheen", 0.85)
		sky_waters.append(m)
	return m

# Lake / river / fountain water materials, so World can feed them the current sky.
static var sky_waters: Array[ShaderMaterial] = []

# ---------------------------------------------------------------------------
# World surface shader: world-space triplanar PBR (same mapping the old
# StandardMaterial3D used) plus the weathering that makes it read as a ruin:
#   - macro value / hue drift so no two walls match and tiling never shows
#   - a second, rotated sample scale for noise-like surfaces
#   - dirt climbing up from the ground (uses the baked terrain height map)
#   - rain streaks running down vertical faces, dust settled on flat tops
#   - a fine grain pass so surfaces still hold up at arm's length
# Tint comes in per vertex / per instance through COLOR, exactly as before.
static var terrain_tex: Texture2D = null      # R = terrain height, set by World._terrain()
static var terrain_half := 340.0
static var terrain_cells := 170.0

# Bakes the terrain height grid ((cells + 1)^2 floats, row-major) into a texture the
# surface shader reads to know how far above the ground a fragment is.
static func set_terrain(hmap: PackedFloat32Array, cells: int, half: float) -> void:
	var img := Image.create_from_data(cells + 1, cells + 1, false, Image.FORMAT_RF, hmap.to_byte_array())
	img.convert(Image.FORMAT_RH)
	terrain_tex = ImageTexture.create_from_image(img)
	terrain_half = half
	terrain_cells = float(cells)
static var _surface_shader: Shader = null
static var _weather_tex: Texture2D = null

static func weather_tex() -> Texture2D:
	if _weather_tex != null:
		return _weather_tex
	# R: soft fbm (macro drift), G: stretched streak noise, B: fine grain
	var s := 256
	var a := FastNoiseLite.new()
	a.seed = 901
	a.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	a.fractal_octaves = 4
	a.frequency = 0.012
	var ia := a.get_seamless_image(s, s, false, false, 0.1, true)
	var bn := FastNoiseLite.new()
	bn.seed = 902
	bn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	bn.fractal_octaves = 3
	bn.frequency = 0.05
	var ib := bn.get_seamless_image(s, s, false, false, 0.1, true)
	var c := FastNoiseLite.new()
	c.seed = 903
	c.noise_type = FastNoiseLite.TYPE_CELLULAR
	c.fractal_type = FastNoiseLite.FRACTAL_FBM
	c.fractal_octaves = 2
	c.frequency = 0.11
	var ic := c.get_seamless_image(s, s, false, false, 0.1, true)
	ia.convert(Image.FORMAT_L8)
	ib.convert(Image.FORMAT_L8)
	ic.convert(Image.FORMAT_L8)
	var da := ia.get_data()
	var db := ib.get_data()
	var dc := ic.get_data()
	var out := PackedByteArray()
	out.resize(s * s * 3)
	for i in s * s:
		out[i * 3] = da[i]
		out[i * 3 + 1] = db[i]
		out[i * 3 + 2] = dc[i]
	var img := Image.create_from_data(s, s, false, Image.FORMAT_RGB8, out)
	img.generate_mipmaps()
	_weather_tex = ImageTexture.create_from_image(img)
	return _weather_tex

static func surface_shader() -> Shader:
	if _surface_shader != null:
		return _surface_shader
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D weather_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D terrain_tex : filter_linear, repeat_disable;
uniform float terrain_half = 340.0;
uniform float terrain_cells = 170.0;
uniform float uv_scale = 0.3;
uniform float roughness = 0.9;
uniform float metallic = 0.0;
uniform float normal_depth = 1.2;
uniform float use_tex = 1.0;
uniform float macro_amt = 0.3;
uniform float detail_mix = 0.0;
uniform float grime = 0.6;
uniform float streak = 0.5;
uniform float dust = 0.3;
uniform float grain = 0.12;
uniform float fade = 0.0;            // chips paint down to the dirt underneath
uniform vec3 grime_col : source_color = vec3(0.15, 0.12, 0.09);
uniform vec3 dust_col : source_color = vec3(0.44, 0.38, 0.29);
uniform vec4 tint : source_color = vec4(1.0);   // per-material tint (containers); world batches leave it white
varying vec3 wp;
varying vec3 wn;
varying vec3 tw;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
	vec3 an = abs(NORMAL);
	TANGENT = normalize(vec3(0.0, 0.0, -1.0) * an.x + vec3(1.0, 0.0, 0.0) * an.y + vec3(1.0, 0.0, 0.0) * an.z);
	BINORMAL = normalize(vec3(0.0, 1.0, 0.0) * an.x + vec3(0.0, 0.0, -1.0) * an.y + vec3(0.0, 1.0, 0.0) * an.z);
	tw = pow(abs(wn), vec3(4.0));
	tw /= (tw.x + tw.y + tw.z);
}

vec3 tri_a(vec3 p, vec3 w) {
	return texture(albedo_tex, p.xy).rgb * w.z + texture(albedo_tex, p.xz).rgb * w.y + texture(albedo_tex, p.zy * vec2(-1.0, 1.0)).rgb * w.x;
}
vec3 tri_n(vec3 p, vec3 w) {
	return texture(normal_tex, p.xy).rgb * w.z + texture(normal_tex, p.xz).rgb * w.y + texture(normal_tex, p.zy * vec2(-1.0, 1.0)).rgb * w.x;
}
float tri_r(vec3 p, vec3 w) {
	return texture(rough_tex, p.xy).r * w.z + texture(rough_tex, p.xz).r * w.y + texture(rough_tex, p.zy * vec2(-1.0, 1.0)).r * w.x;
}

void fragment() {
	vec3 p = wp * uv_scale * vec3(1.0, -1.0, 1.0);
	// horizontal coordinate along the face, for streaks that run straight down
	float side = mix(wp.x, wp.z, step(tw.z, tw.x));
	float m1 = texture(weather_tex, wp.xz * 0.011 + wp.y * 0.017).r;
	float m2 = texture(weather_tex, wp.xz * 0.047 + wp.y * 0.061 + 0.37).r;
	float fine = texture(weather_tex, (wp.xz + wp.y * 0.73) * 0.61).b;
	vec3 a = vec3(1.0);
	float r = 1.0;
	if (use_tex > 0.5) {
		a = tri_a(p, tw);
		r = tri_r(p, tw);
		if (detail_mix > 0.0) {
			vec3 p2 = p * 0.43 + vec3(0.31, 0.17, 0.59);
			vec3 a2 = tri_a(p2, tw);
			a = mix(a, a2, smoothstep(0.38, 0.62, m2) * detail_mix);
		}
		NORMAL_MAP = tri_n(p, tw);
		NORMAL_MAP_DEPTH = normal_depth;
	}
	// untextured paint and rubber take their tint as the colour itself: authored in
	// sRGB, so decode it (otherwise every painted prop turns pastel)
	a *= use_tex > 0.5 ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2));
	a *= tint.rgb;
	// macro drift: value and a little warm/cool hue
	float mv = (m1 - 0.5) * 1.5 + (m2 - 0.5) * 0.7;
	a *= 1.0 + mv * macro_amt;
	a = mix(a, a * vec3(1.07, 0.99, 0.88), clamp(m1 * 1.4 - 0.2, 0.0, 1.0) * macro_amt);
	// fine grain keeps close-ups from going soft
	a *= 1.0 + (fine - 0.5) * grain * 2.0;
	float wall = 1.0 - smoothstep(0.55, 0.85, abs(wn.y));
	// painted markings wear through
	if (fade > 0.0) {
		float chip = smoothstep(0.62 - fade * 0.5, 0.7 - fade * 0.3, fine * 0.6 + m2 * 0.5);
		a = mix(a, grime_col * 1.6, chip * fade);
		r = mix(r, 1.0, chip * fade);
	}
	// rain streaks down vertical faces
	float sk = texture(weather_tex, vec2(side * 0.19, wp.y * 0.013)).g;
	float sk2 = texture(weather_tex, vec2(side * 0.53 + 0.4, wp.y * 0.03)).g;
	float st = smoothstep(0.52, 0.8, sk * 0.65 + sk2 * 0.45) * wall * streak;
	a = mix(a, a * vec3(0.6, 0.52, 0.43), st * 0.8);
	r = mix(r, min(1.0, r + 0.15), st);
	// dirt climbing from the ground line
	vec2 tuv = ((wp.xz + terrain_half) / (terrain_half * 2.0) * terrain_cells + 0.5) / (terrain_cells + 1.0);
	float hgt = wp.y - texture(terrain_tex, tuv).r;
	float gl = smoothstep(2.3, 0.05, hgt + (m2 - 0.5) * 1.6 + (fine - 0.5) * 0.5) * step(-1.5, hgt);
	float gk = gl * wall * grime;
	a = mix(a, mix(a * 0.62, grime_col * 2.2, 0.35), gk * 0.85);
	r = mix(r, 1.0, gk * 0.6);
	// dust settled on anything facing up
	float up = smoothstep(0.6, 0.95, wn.y);
	float dk = up * dust * smoothstep(0.3, 0.75, m2 * 0.6 + fine * 0.55);
	a = mix(a, dust_col, dk * 0.55);
	r = mix(r, 1.0, dk * 0.5);
	ALBEDO = a;
	ROUGHNESS = clamp(r * roughness, 0.04, 1.0);
	METALLIC = metallic * (1.0 - gk * 0.7) * (1.0 - dk * 0.6);
}
"""
	_surface_shader = sh
	return sh

# opts: macro, detail, grime, streak, dust, grain, fade, normal
static func surface_material(tex_key: String, rough: float, metal: float, uv: float, opts := {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = surface_shader()
	if tex_key != "":
		m.set_shader_parameter("albedo_tex", Proc.tex(tex_key))
		var nm := Proc.normal_tex(tex_key)
		if nm != null:
			m.set_shader_parameter("normal_tex", nm)
		var rt := Proc.rough_tex(tex_key)
		if rt != null:
			m.set_shader_parameter("rough_tex", rt)
			rough = clampf(rough + 0.1, 0.0, 1.0)
		m.set_shader_parameter("use_tex", 1.0)
	else:
		m.set_shader_parameter("use_tex", 0.0)
	m.set_shader_parameter("weather_tex", weather_tex())
	if terrain_tex != null:
		m.set_shader_parameter("terrain_tex", terrain_tex)
	m.set_shader_parameter("terrain_half", terrain_half)
	m.set_shader_parameter("terrain_cells", terrain_cells)
	m.set_shader_parameter("uv_scale", uv)
	m.set_shader_parameter("roughness", rough)
	m.set_shader_parameter("metallic", metal)
	m.set_shader_parameter("normal_depth", float(opts.get("normal", 1.2)))
	m.set_shader_parameter("macro_amt", float(opts.get("macro", 0.3)))
	m.set_shader_parameter("detail_mix", float(opts.get("detail", 0.0)))
	m.set_shader_parameter("grime", float(opts.get("grime", 0.6)))
	m.set_shader_parameter("streak", float(opts.get("streak", 0.5)))
	m.set_shader_parameter("dust", float(opts.get("dust", 0.3)))
	m.set_shader_parameter("grain", float(opts.get("grain", 0.12)))
	m.set_shader_parameter("fade", float(opts.get("fade", 0.0)))
	return m

static func postfx_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float vignette = 0.25;
uniform float desat = 0.0;
uniform float red = 0.0;
uniform float aberration = 0.0;
uniform vec4 tint : source_color = vec4(1.0);
uniform float tint_amt = 0.0;
uniform float frost = 0.0;
uniform float wobble = 0.0;
uniform float grain = 0.04;
uniform float lift = 0.0;
uniform float flash = 0.0;
uniform vec4 flash_color : source_color = vec4(0.0);

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - 0.5;
	float d = length(c);
	if (wobble > 0.0) {
		uv += vec2(sin(uv.y * 14.0 + TIME * 2.3), cos(uv.x * 11.0 + TIME * 1.9)) * 0.004 * wobble;
	}
	vec3 col;
	if (aberration > 0.001) {
		vec2 off = c * aberration * 0.018;
		col.r = texture(screen_tex, uv + off).r;
		col.g = texture(screen_tex, uv).g;
		col.b = texture(screen_tex, uv - off).b;
	} else {
		col = texture(screen_tex, uv).rgb;
	}
	col += lift * (1.0 - col) * 0.5 + lift * 0.05;
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, vec3(l), clamp(desat, 0.0, 1.0));
	col = mix(col, col * tint.rgb * 1.4, clamp(tint_amt, 0.0, 1.0));
	float vig = smoothstep(0.32, 0.85, d);
	col *= 1.0 - vig * vignette;
	col = mix(col, vec3(0.55, 0.0, 0.02), vig * red);
	col = mix(col, vec3(0.75, 0.88, 1.0), smoothstep(0.38, 0.8, d) * frost * (0.7 + 0.3 * hash(floor(uv * 180.0))));
	col += (hash(uv * 900.0 + TIME) - 0.5) * grain;
	col = mix(col, flash_color.rgb, flash);
	COLOR = vec4(col, 1.0);
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	return m
