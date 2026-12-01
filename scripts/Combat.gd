class_name Combat
extends RefCounted
# Shared combat juice & area damage: tracers, impacts, blood, Borderlands-style
# damage numbers, explosions, molotov fire, bloater gas, shell casings, muzzle light.

static var _shells := 0
static var _decals: Array = []

static func world() -> Node3D:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	return tree.get_first_node_in_group("world_root") as Node3D

static func low_fx() -> bool:
	return UITheme.settings.get("quality", "high") == "low" or OS.get_environment("RT_NO_PARTICLES") == "1"

static func _unshaded(col: Color, add := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if add:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = col
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

# ---------- fx shaders ----------
# Camera-facing sprite for particles. streak=1 lays the quad along the particle's Y axis (its
# velocity, with align_y) so droplets and sparks read as streaks. Sprites fade out inside
# near_fade metres of the camera and never grow past max_screen of the view at their depth, so a
# spray that reaches the lens thins out instead of washing the screen.
const _SPRITE_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, world_vertex_coords, %s;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float streak = 0.0;
uniform vec2 quad = vec2(1.0, 1.0);
uniform vec2 near_fade = vec2(0.45, 1.5);
uniform float max_screen = 0.05;
uniform float energy = 1.0;
varying float v_fade;
void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	vec3 tc = INV_VIEW_MATRIX[3].xyz - c;
	float d = max(length(tc), 0.001);
	float s = length(MODEL_MATRIX[0].xyz);
	float cap = min(1.0, d * max_screen / max(s, 0.00001));
	vec3 ax = INV_VIEW_MATRIX[1].xyz;
	vec3 sd = INV_VIEW_MATRIX[0].xyz;
	if (streak > 0.5) {
		vec3 a = MODEL_MATRIX[1].xyz;
		if (length(a) > 0.00001) {
			ax = normalize(a);
			vec3 cr = cross(ax, tc / d);
			if (length(cr) > 0.001) { sd = normalize(cr); }
		}
	}
	vec2 lq = vec2(UV.x - 0.5, 0.5 - UV.y) * quad;
	VERTEX = c + (sd * lq.x + ax * lq.y) * s * cap;
	v_fade = smoothstep(near_fade.x, near_fade.y, d);
}
void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = COLOR.rgb * t.rgb * energy;
	ALPHA = clamp(COLOR.a * t.a * v_fade, 0.0, 1.0);
}
"""

# Soft, noise-eroded puff whose colour runs with the particle's age: white-hot core -> orange ->
# sooty smoke (heat 1), or plain smoke/dust (heat 0). flame=1 makes a tall tongue that stands on
# the world-up axis and licks upward.
const _PUFF_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, world_vertex_coords, %s;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float heat = 1.0;
uniform float cool = 2.4;
uniform vec3 hot_col : source_color = vec3(1.0, 0.8, 0.45);
uniform vec3 mid_col : source_color = vec3(0.95, 0.3, 0.05);
uniform vec3 smoke_col : source_color = vec3(0.15, 0.13, 0.12);
uniform float glow = 3.0;
uniform float flame = 0.0;
uniform vec2 quad = vec2(1.0, 1.0);
uniform vec2 near_fade = vec2(0.5, 1.8);
uniform float max_screen = 0.6;
varying float v_age;
varying float v_fade;
varying vec2 v_rnd;
void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	vec3 tc = INV_VIEW_MATRIX[3].xyz - c;
	float d = max(length(tc), 0.001);
	float s = length(MODEL_MATRIX[0].xyz);
	float cap = min(1.0, d * max_screen / max(s, 0.00001));
	vec3 ax = INV_VIEW_MATRIX[1].xyz;
	vec3 sd = INV_VIEW_MATRIX[0].xyz;
	if (flame > 0.5) {
		ax = vec3(0.0, 1.0, 0.0);
		vec3 cr = cross(ax, tc / d);
		if (length(cr) > 0.001) { sd = normalize(cr); }
	}
	vec2 lq = vec2(UV.x - 0.5, 0.5 - UV.y) * quad;
	VERTEX = c + (sd * lq.x + ax * lq.y) * s * cap;
	v_fade = smoothstep(near_fade.x, near_fade.y, d);
	v_age = clamp(INSTANCE_CUSTOM.y / max(INSTANCE_CUSTOM.w, 0.001), 0.0, 1.0);
	float id = float(INSTANCE_ID);
	v_rnd = vec2(fract(id * 0.6180339), fract(id * 0.3772 + 0.13));
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float h = 1.0 - UV.y;
	float r = length(p);
	float rise = 0.12;
	if (flame > 0.5) {
		float wdt = mix(0.9, 0.1, pow(clamp(h, 0.0, 1.0), 0.85));
		r = length(vec2(p.x / max(wdt, 0.05), p.y * 0.85 + 0.1));
		rise = 1.1;
	}
	float base_fade = mix(1.0, smoothstep(0.0, 0.2, h), flame);
	float n = texture(noise, UV * 0.55 + v_rnd + vec2(0.0, TIME * rise)).r * 0.62
		+ texture(noise, UV * 1.45 - v_rnd + vec2(0.0, TIME * rise * 0.6)).r * 0.38;
	float er = mix(0.06, 0.62, v_age) * (1.0 - flame * 0.45);
	float body = (1.0 - r) + (n - 0.5) * 0.95;
	float a = smoothstep(er, er + 0.3, body);
	float ht = heat - v_age * cool + (n - 0.5) * 0.5 + (1.0 - r) * 0.3;
	if (flame > 0.5) {
		ht = heat - h * 0.95 - v_age * 0.5 + (n - 0.5) * 0.6;
	}
	ht = clamp(ht, 0.0, 1.0);
	vec3 fire = mix(mid_col, hot_col, smoothstep(0.45, 1.0, ht));
	vec3 col = mix(smoke_col * (0.7 + 0.6 * (1.0 - UV.y)), fire * (1.0 + ht * glow), smoothstep(0.06, 0.4, ht));
	ALBEDO = col * COLOR.rgb;
	ALPHA = clamp(a * base_fade * COLOR.a * v_fade, 0.0, 1.0);
}
"""

# A ribbon that always faces the camera and is never thinner than `px` pixels, brightest at the
# head and tapering off behind it.
const _TRACER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, world_vertex_coords, blend_add;
instance uniform vec4 tint = vec4(1.0, 0.8, 0.45, 1.0);
instance uniform float px = 2.0;
void vertex() {
	vec3 ax = MODEL_MATRIX[1].xyz;
	vec2 lq = vec2(UV.x - 0.5, 0.5 - UV.y);
	vec3 base = MODEL_MATRIX[3].xyz + ax * lq.y;
	vec3 tc = INV_VIEW_MATRIX[3].xyz - base;
	float d = max(length(tc), 0.001);
	vec3 cr = cross(normalize(ax), tc / d);
	vec3 sd = length(cr) > 0.0001 ? normalize(cr) : INV_VIEW_MATRIX[0].xyz;
	// px pixels on a ~900-line view
	float w = max(0.012, px * 2.0 * d / (PROJECTION_MATRIX[1][1] * 900.0));
	VERTEX = base + sd * lq.x * w * 2.0;
}
void fragment() {
	float head = 1.0 - UV.y;
	float x = abs(UV.x * 2.0 - 1.0);
	float core = 1.0 - x * x;
	float a = (0.25 + 0.75 * pow(head, 1.3)) * core;
	float tip = smoothstep(0.82, 1.0, head);
	ALBEDO = (tint.rgb * (1.0 + 2.5 * tip) + vec3(1.0, 0.95, 0.85) * tip * core * 1.5) * tint.a;
	ALPHA = clamp(a * tint.a, 0.0, 1.0);
}
"""

const _RING_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform vec3 col : source_color = vec3(0.5, 0.44, 0.36);
uniform float fade = 1.0;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ring = smoothstep(0.5, 0.88, r) * (1.0 - smoothstep(0.88, 1.0, r));
	float n = texture(noise, UV * 1.7).r;
	float hot = smoothstep(0.8, 0.95, r) * (1.0 - smoothstep(0.95, 1.0, r));
	ALBEDO = col + vec3(1.0, 0.6, 0.25) * hot * fade * fade * 1.5;
	ALPHA = clamp(ring * (0.35 + n * 0.65) * fade, 0.0, 1.0);
}
"""

static var _shaders := {}
static var _mats := {}

static func _shader(key: String, code: String) -> Shader:
	if not _shaders.has(key):
		var sh := Shader.new()
		sh.code = code
		_shaders[key] = sh
	return _shaders[key]

static var _fx_noise: ImageTexture = null

# Smooth tileable cloud noise for the fire and smoke shaders (built once, synchronously).
static func _noise() -> Texture2D:
	if _fx_noise == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.035
		n.fractal_octaves = 4
		n.seed = 11
		var img := n.get_seamless_image(128, 128)
		img.convert(Image.FORMAT_L8)
		img.generate_mipmaps()
		_fx_noise = ImageTexture.create_from_image(img)
	return _fx_noise

# Particle sprite material (cached by its look).
static func sprite_mat(add: bool, streak: bool, near: Vector2 = Vector2(0.45, 1.5), max_screen := 0.05, energy := 1.0, quad := Vector2.ONE) -> ShaderMaterial:
	var k := "spr_%d_%d_%s_%.3f_%.2f_%s" % [int(add), int(streak), str(near), max_screen, energy, str(quad)]
	if _mats.has(k):
		return _mats[k]
	var m := ShaderMaterial.new()
	m.shader = _shader("spr_add" if add else "spr_mix", _SPRITE_CODE % ("blend_add" if add else "blend_mix"))
	m.set_shader_parameter("tex", Proc.particle_soft(Color(1, 1, 1, 1)))
	m.set_shader_parameter("streak", 1.0 if streak else 0.0)
	m.set_shader_parameter("near_fade", near)
	m.set_shader_parameter("max_screen", max_screen)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("quad", quad)
	_mats[k] = m
	return m

# Puff material: opts heat, cool, glow, flame, hot, mid, smoke, near, max_screen, add.
static func puff_mat(key: String, opts := {}) -> ShaderMaterial:
	if _mats.has("puff_" + key):
		return _mats["puff_" + key]
	var add: bool = opts.get("add", false)
	var m := ShaderMaterial.new()
	m.shader = _shader("puff_add" if add else "puff_mix", _PUFF_CODE % ("blend_add" if add else "blend_mix"))
	m.set_shader_parameter("noise", _noise())
	m.set_shader_parameter("heat", float(opts.get("heat", 1.0)))
	m.set_shader_parameter("cool", float(opts.get("cool", 2.4)))
	m.set_shader_parameter("glow", float(opts.get("glow", 3.0)))
	m.set_shader_parameter("flame", float(opts.get("flame", 0.0)))
	m.set_shader_parameter("hot_col", opts.get("hot", Color(1.0, 0.8, 0.45)))
	m.set_shader_parameter("mid_col", opts.get("mid", Color(0.95, 0.3, 0.05)))
	m.set_shader_parameter("smoke_col", opts.get("smoke", Color(0.15, 0.13, 0.12)))
	m.set_shader_parameter("near_fade", opts.get("near", Vector2(0.5, 1.8)))
	m.set_shader_parameter("max_screen", float(opts.get("max_screen", 0.6)))
	m.set_shader_parameter("quad", opts.get("quad", Vector2.ONE))
	_mats["puff_" + key] = m
	return m

static func _ramp(stops: Array) -> GradientTexture1D:
	# stops: [[offset, alpha], ...] on white
	var key := "ramp" + str(stops)
	if _mats.has(key):
		return _mats[key]
	var g := Gradient.new()
	g.offsets = PackedFloat32Array()
	g.colors = PackedColorArray()
	for s: Array in stops:
		g.add_point(float(s[0]), Color(1, 1, 1, float(s[1])))
	var t := GradientTexture1D.new()
	t.gradient = g
	_mats[key] = t
	return t

static func _curve(a: float, b: float, c := -1.0) -> CurveTexture:
	var key := "curve_%.3f_%.3f_%.3f" % [a, b, c]
	if _mats.has(key):
		return _mats[key]
	var cv := Curve.new()
	cv.max_value = maxf(maxf(a, b), maxf(c, 1.0))
	cv.add_point(Vector2(0, a))
	if c >= 0.0:
		cv.add_point(Vector2(0.3, b))
		cv.add_point(Vector2(1, c))
	else:
		cv.add_point(Vector2(1, b))
	var t := CurveTexture.new()
	t.curve = cv
	_mats[key] = t
	return t

# One-off emitter. o: amount, life, dir, spread, v (Vector2 min/max), grav, scale (Vector2), damp,
# sphere, box (Vector3), ring (Vector2 radius/inner), radial (Vector2), color, ramp, curve, align,
# one_shot, explosive, aabb, quad (Vector2), mesh.
static func _emitter(o: Dictionary) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	if o.has("box"):
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = o.box
	elif o.has("ring"):
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		pm.emission_ring_axis = Vector3.UP
		pm.emission_ring_height = 0.05
		pm.emission_ring_radius = (o.ring as Vector2).x
		pm.emission_ring_inner_radius = (o.ring as Vector2).y
	else:
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = float(o.get("sphere", 0.05))
	pm.direction = o.get("dir", Vector3.UP)
	pm.spread = float(o.get("spread", 45.0))
	pm.gravity = Vector3(0, float(o.get("grav", -9.8)), 0)
	var v: Vector2 = o.get("v", Vector2(1, 2))
	pm.initial_velocity_min = v.x
	pm.initial_velocity_max = v.y
	if o.has("radial"):
		pm.radial_velocity_min = (o.radial as Vector2).x
		pm.radial_velocity_max = (o.radial as Vector2).y
	if o.has("damp"):
		pm.damping_min = float(o.damp) * 0.7
		pm.damping_max = float(o.damp)
	var sc: Vector2 = o.get("scale", Vector2(0.1, 0.2))
	pm.scale_min = sc.x
	pm.scale_max = sc.y
	if o.has("curve"):
		pm.scale_curve = o.curve
	pm.color = o.get("color", Color(1, 1, 1, 1))
	pm.color_ramp = o.get("ramp", _ramp([[0.0, 1.0], [1.0, 0.0]]))
	if o.get("align", false):
		pm.particle_flag_align_y = true
	if o.get("spin", false):
		pm.angle_min = -180.0
		pm.angle_max = 180.0
		pm.angular_velocity_min = -360.0
		pm.angular_velocity_max = 360.0
	p.process_material = pm
	if o.has("mesh"):
		p.draw_pass_1 = o.mesh
	else:
		var q := QuadMesh.new()
		q.size = Vector2(1, 1)   # the shader sizes the quad (its "quad" uniform)
		q.material = o.mat
		p.draw_pass_1 = q
	p.amount = int(o.get("amount", 8))
	p.lifetime = float(o.get("life", 0.6))
	p.one_shot = o.get("one_shot", true)
	p.explosiveness = float(o.get("explosive", 0.95))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bb := float(o.get("aabb", 6.0))
	p.visibility_aabb = AABB(Vector3.ONE * -bb, Vector3.ONE * bb * 2.0)
	return p

# Fire-and-forget emitter in the world (explosions, fire: rare enough not to need pooling).
static func _spawn(parent: Node3D, pos: Vector3, o: Dictionary) -> GPUParticles3D:
	var p := _emitter(o)
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	if p.one_shot:
		parent.get_tree().create_timer(p.lifetime + 0.4).timeout.connect(p.queue_free)
	return p

# ---------- pooling (per-shot effects reuse their nodes instead of allocating each shot) ----------
static var _pool := {}           # kind -> Array of [node, busy_until_msec]

static func _pooled(w: Node3D, kind: String, life: float, cap: int, build: Callable) -> Node:
	var now := Time.get_ticks_msec()
	var list: Array = _pool.get(kind, [])
	var live: Array = []
	for e: Array in list:
		if is_instance_valid(e[0]) and (e[0] as Node).get_parent() == w:
			live.append(e)
	_pool[kind] = live
	var pick: Array = []
	for e: Array in live:
		if now >= int(e[1]):
			pick = e
			break
	if pick.is_empty():
		if live.size() < cap:
			var n: Node = build.call()
			w.add_child(n)
			pick = [n, 0]
			live.append(pick)
		else:
			pick = live[0]
			for e: Array in live:
				if int(e[1]) < int(pick[1]):
					pick = e
	pick[1] = now + int((life + 0.35) * 1000.0)
	return pick[0]

# A pooled one-shot particle burst. The node keeps its own process material; per-call values are
# set on it before restart(), so nothing is built per shot once the pool is warm.
static func _pooled_burst(w: Node3D, kind: String, cap: int, o: Dictionary, pos: Vector3, n: int) -> void:
	var life := float(o.get("life", 0.6))
	var p := _pooled(w, kind, life, cap, func() -> Node: return _emitter(o)) as GPUParticles3D
	var pm := p.process_material as ParticleProcessMaterial
	pm.direction = o.get("dir", Vector3.UP)
	pm.spread = float(o.get("spread", 45.0))
	pm.gravity = Vector3(0, float(o.get("grav", -9.8)), 0)
	var v: Vector2 = o.get("v", Vector2(1, 2))
	pm.initial_velocity_min = v.x
	pm.initial_velocity_max = v.y
	var sc: Vector2 = o.get("scale", Vector2(0.1, 0.2))
	pm.scale_min = sc.x
	pm.scale_max = sc.y
	pm.color = o.get("color", Color(1, 1, 1, 1))
	p.lifetime = life
	p.amount_ratio = clampf(float(n) / float(maxi(1, p.amount)), 0.0, 1.0)
	p.global_position = pos
	p.restart()

# Bullet streak that actually travels (~420 m/s). Automatic fire alternates a faint streak with a
# hot tracer round every third shot; single shots are always hot. Pooled ribbons, never < 2 px.
static var _tracers: Array = []
static var _tracer_i := 0
static var _tracer_n := 0
static var _tracer_last := 0
static var _tracer_mat: ShaderMaterial = null

static func tracer(from: Vector3, to: Vector3, col := Color(1.0, 0.85, 0.5)) -> void:
	var w := world()
	if w == null:
		return
	var dir := to - from
	var length := dir.length()
	if length < 1.0:
		return
	dir /= length
	var now := Time.get_ticks_msec()
	_tracer_n = _tracer_n + 1 if now - _tracer_last < 180 else 0
	_tracer_last = now
	var hot := _tracer_n % 3 == 0
	var streak := minf(length * (0.6 if hot else 0.45), 9.0 if hot else 5.0)
	if _tracer_mat == null:
		_tracer_mat = ShaderMaterial.new()
		_tracer_mat.shader = _shader("tracer", _TRACER_CODE)
	_tracers = _tracers.filter(func(c) -> bool: return is_instance_valid(c) and (c as Node).get_parent() == w)
	var mi: MeshInstance3D = null
	if _tracers.size() < 16:
		mi = MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(1, 1)
		mi.mesh = q
		mi.material_override = _tracer_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 2.0
		w.add_child(mi)
		_tracers.append(mi)
	else:
		_tracer_i = (_tracer_i + 1) % _tracers.size()
		mi = _tracers[_tracer_i]
	if mi.has_meta("tw"):
		var old = mi.get_meta("tw")
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	mi.visible = true
	var boost := 2.6 if hot else 1.6
	mi.set_instance_shader_parameter("tint", Color(col.r * boost, col.g * boost, col.b * boost * 0.9, 1.0 if hot else 0.6))
	mi.set_instance_shader_parameter("px", 3.0 if hot else 1.7)
	var side := dir.cross(Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT).normalized()
	var side2 := side.cross(dir) * 0.05
	side *= 0.05
	# Seen from behind the gun a bullet is nearly end-on, so a streak that has already left the
	# muzzle shrinks to a dot by the crosshair. The tail stays at the muzzle for the first two
	# frames while the head runs out, which draws the line from the gun into the target.
	var hold := 0.05 if hot else 0.034
	var total := hold + maxf(0.0, length - streak) / 420.0
	var step := func(tt: float) -> void:
		var hd := minf(length, 420.0 * tt + 0.5)
		var td := 0.0 if tt < hold else minf(length - 0.05, maxf(0.0, hd - streak))
		td = maxf(td, hd - (streak if tt >= hold else length))
		mi.global_transform = Transform3D(Basis(side, dir * maxf(0.05, hd - td), side2), from + dir * (hd + td) * 0.5)
	step.call(0.0)
	var t := mi.create_tween()
	t.tween_method(step, 0.0, total, total)
	t.tween_callback(func() -> void: mi.visible = false)
	mi.set_meta("tw", t)

static func surface_of(col: Object) -> String:
	if col == null:
		return "dirt"
	if col is Node:
		var n := col as Node
		if n.is_in_group("terrain"):
			return "dirt"
		if n.is_in_group("vehicle") or n.is_in_group("metal"):
			return "metal"
	return "concrete"

# Generic pooled puff of soft sprites (impacts, breakables). Emissive colours (sparks) add.
static func _burst(w: Node3D, pos: Vector3, dir: Vector3, col: Color, amount: int, speed: float, size: float, life: float, grav := -9.8, spread := 55.0) -> void:
	var hot := col.r + col.g > 1.2
	var spark := hot and size <= 0.05
	var o := {"amount": 32, "life": life, "dir": dir, "spread": spread, "grav": grav, "v": Vector2(speed * 0.4, speed),
		"scale": Vector2(size * 0.5, size), "color": col, "align": spark, "explosive": 0.95,
		"mat": sprite_mat(hot, spark, Vector2(0.3, 0.9), 0.08, 2.2 if hot else 1.0, Vector2(0.45, 1.6) if spark else Vector2.ONE)}
	_pooled_burst(w, "burst_%d%d" % [int(hot), int(spark)], 28, o, pos, amount)

static func impact(pos: Vector3, normal: Vector3, surface := "concrete") -> void:
	var w := world()
	if w == null:
		return
	if not low_fx():
		match surface:
			"metal":
				_burst(w, pos, normal, Color(1.0, 0.75, 0.35), 10, 5.0, 0.04, 0.35, -12.0, 40.0)
			"dirt":
				_burst(w, pos, normal, Color(0.55, 0.45, 0.32), 9, 2.2, 0.18, 0.7, -6.0, 35.0)
			_:
				_burst(w, pos, normal, Color(0.6, 0.58, 0.55), 8, 2.6, 0.12, 0.55, -7.0, 40.0)
				_burst(w, pos, normal, Color(1.0, 0.8, 0.45), 4, 4.0, 0.03, 0.2, -12.0, 30.0)
	_decal(w, pos, normal)
	SFX.play_3d("hit_metal" if surface == "metal" else "hit_dirt", pos, -12.0, randf_range(0.85, 1.15), 30.0)

static var _decal_mat: StandardMaterial3D = null
static var _splat_mat: StandardMaterial3D = null

static func _decal(w: Node3D, pos: Vector3, normal: Vector3, splat := false) -> void:
	var mi: MeshInstance3D = null
	while _decals.size() >= 60 and mi == null:
		var old = _decals.pop_front()
		if is_instance_valid(old) and (old as Node).get_parent() == w:
			mi = old
		elif is_instance_valid(old):
			(old as Node).queue_free()
	if mi == null:
		mi = MeshInstance3D.new()
		mi.mesh = QuadMesh.new()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		w.add_child(mi)
	if _decal_mat == null:
		_decal_mat = StandardMaterial3D.new()
		_decal_mat.albedo_texture = Proc.particle_soft(Color(0.04, 0.035, 0.03, 1.0))
		_decal_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_decal_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_splat_mat = StandardMaterial3D.new()
		_splat_mat.albedo_texture = _splat_tex()
		_splat_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_splat_mat.roughness = 0.25
		_splat_mat.metallic_specular = 0.7
	var sz := randf_range(0.3, 0.6) if splat else 0.09
	(mi.mesh as QuadMesh).size = Vector2(sz, sz)
	mi.material_override = _splat_mat if splat else _decal_mat
	var up := Vector3.UP if absf(normal.y) < 0.95 else Vector3.RIGHT
	mi.look_at_from_position(pos + normal * (0.015 if splat else 0.012), pos - normal, up)
	if splat:
		mi.rotate_object_local(Vector3.BACK, randf() * TAU)
	_decals.append(mi)

static var _splat: Texture2D = null
static func _splat_tex() -> Texture2D:
	if _splat != null:
		return _splat
	var s := 96
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var blobs: Array = [[Vector2(0.5, 0.5), 0.26]]
	for i in 12:
		var a := rng.randf() * TAU
		var r := rng.randf_range(0.12, 0.42)
		blobs.append([Vector2(0.5, 0.5) + Vector2(cos(a), sin(a)) * r, rng.randf_range(0.02, 0.09)])
	for y in s:
		for x in s:
			var p := Vector2(x + 0.5, y + 0.5) / s
			var f := 0.0
			for b: Array in blobs:
				f += pow(float(b[1]), 2.0) / maxf(0.0001, p.distance_squared_to(b[0]))
			var a2 := smoothstep(0.7, 1.1, f)
			img.set_pixel(x, y, Color(0.2, 0.015, 0.012, a2 * 0.92))
	_splat = ImageTexture.create_from_image(img)
	return _splat

# Hits spray small dark droplets and streaks that fall, with a thin mist and a little back-splash.
# Nothing is allowed to bloom near the lens: sprites fade inside ~1.5 m of the camera and are capped
# in on-screen size, and a frame's worth of pellet hits shares one budget.
static var _blood_frame := -1
static var _blood_n := 0

static func blood(pos: Vector3, dir: Vector3, col := Color(0.5, 0.04, 0.04), amount := 12) -> void:
	var w := world()
	if w == null or low_fx():
		return
	var f := Engine.get_process_frames()
	if f != _blood_frame:
		_blood_frame = f
		_blood_n = 0
	_blood_n += 1
	if _blood_n > 3:
		return
	var dk := Color(col.r * 0.75, col.g * 0.7, col.b * 0.7, 1.0)
	# dir points back at the shooter on hits (UP for deaths/bursts): the exit spray goes out the far
	# side, and only a weak back-splash comes toward the camera.
	var hit := absf(dir.y) < 0.8
	var out := (-dir + Vector3.UP * 0.35).normalized() if hit else dir
	var drops := {"amount": 24, "life": 0.7, "dir": out, "spread": 42.0, "grav": -13.0, "v": Vector2(1.8, 4.6),
		"scale": Vector2(0.1, 0.18), "color": dk, "align": true,
		"ramp": _ramp([[0.0, 1.0], [0.75, 0.9], [1.0, 0.0]]),
		"mat": sprite_mat(false, true, Vector2(0.4, 1.1), 0.06, 1.0, Vector2(0.35, 1.6))}
	_pooled_burst(w, "blood_drops", 24, drops, pos, mini(amount + 8, 24))
	if hit:
		var back := drops.duplicate()
		back.dir = (dir * 0.6 + Vector3.UP * 0.8).normalized()
		back.v = Vector2(1.0, 2.4)
		back.spread = 60.0
		_pooled_burst(w, "blood_drops", 24, back, pos, 9)
	var mist := {"amount": 4, "life": 0.38, "dir": out, "spread": 60.0, "grav": -1.5, "v": Vector2(0.2, 0.7),
		"scale": Vector2(0.28, 0.45), "color": Color(dk.r, dk.g, dk.b, 0.5), "explosive": 1.0,
		"curve": _curve(0.6, 1.4), "ramp": _ramp([[0.0, 1.0], [1.0, 0.0]]),
		"mat": sprite_mat(false, false, Vector2(0.35, 1.1), 0.08)}
	_pooled_burst(w, "blood_mist", 14, mist, pos, 4)
	if amount >= 10 and randf() < 0.55:
		var q := PhysicsRayQueryParameters3D.create(pos, pos + Vector3.DOWN * 2.6, 1)
		var r := w.get_world_3d().direct_space_state.intersect_ray(q)
		if not r.is_empty():
			_decal(w, (r.position as Vector3) + (r.normal as Vector3) * 0.002 + Vector3(randf_range(-0.3, 0.3), 0, randf_range(-0.3, 0.3)), r.normal, true)

# Floating combat text. White = normal, yellow & big = critical (headshot),
# red = killing blow, element tints for fire/silver.
# Live numbers, newest last: {label, pos, value, head, kill, ms, start, up, right, span, side}
static var _dmg_live: Array = []
const DMG_FOLD_DIST := 1.2
const DMG_FOLD_MS := 500

static func _dmg_color(head: bool, kill: bool, element: String) -> Color:
	var col := Color(1, 1, 1)
	if element == "fire":
		col = Color(1.0, 0.55, 0.2)
	elif element == "silver":
		col = Color(0.75, 0.9, 1.0)
	if head:
		col = Color(1.0, 0.85, 0.15)
	if kill:
		col = Color(1.0, 0.3, 0.22) if not head else Color(1.0, 0.55, 0.1)
	return col

# The tag rides as a child of its number, offset in label pixels, so it stays stacked above the
# number at any range instead of sliding into it the way a world-space offset does far away.
static func _dmg_tag(l: Label3D, text: String) -> void:
	var c := Label3D.new()
	c.name = "Tag"
	c.text = text
	c.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	c.no_depth_test = true
	c.fixed_size = true
	c.pixel_size = l.pixel_size
	c.font_size = 30
	c.outline_size = 10
	c.outline_modulate = Color(0.05, 0.02, 0.0, 0.9)
	c.modulate = Color(1.0, 0.95, 0.4)
	c.render_priority = 21
	c.outline_render_priority = 19
	c.offset = Vector2(0.0, float(l.font_size) * 0.5 + 19.0)
	l.add_child(c)
	var t := c.create_tween()
	t.set_parallel(true)
	t.tween_property(c, "modulate:a", 0.0, 0.35).set_delay(0.6)
	t.tween_property(c, "outline_modulate:a", 0.0, 0.35).set_delay(0.6)
	c.set_meta("tw", t)

static func damage_number(pos: Vector3, value: float, head := false, kill := false, element := "", note := "") -> void:
	if not UITheme.settings.get("damage_numbers", true):
		return
	var w := world()
	if w == null:
		return
	# Pellets landing together and hits in quick succession on one target (automatic fire) fold
	# into the live number there: it counts up, pops again and lives on, instead of a new number
	# printing over the last one.
	var now := Time.get_ticks_msec()
	_dmg_live = _dmg_live.filter(func(r: Dictionary) -> bool: return is_instance_valid(r.label) and now - int(r.ms) < 1100)
	var vcam := w.get_viewport().get_camera_3d()
	var vh := w.get_viewport().get_visible_rect().size.y
	if note == "":
		for i in range(_dmg_live.size() - 1, -1, -1):
			var r: Dictionary = _dmg_live[i]
			if now - int(r.ms) > DMG_FOLD_MS or r.has("note"):
				continue
			var rp: Vector3 = r.pos
			var close := rp.distance_to(pos) <= DMG_FOLD_DIST
			# a big target (a goliath's head and gut sit metres apart) still reads as one number
			if not close and vcam != null and not vcam.is_position_behind(rp) and not vcam.is_position_behind(pos):
				close = vcam.unproject_position(rp).distance_to(vcam.unproject_position(pos)) < vh * 0.12
			if not close:
				continue
			_dmg_fold(r, value, head, kill, element, now)
			return
	var l := Label3D.new()
	l.text = str(int(round(value)))
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0011
	l.font_size = 52 if not head else 72
	l.outline_size = 16
	l.outline_modulate = Color(0.05, 0.02, 0.0, 0.9)
	l.modulate = _dmg_color(head, kill, element)
	l.render_priority = 20
	l.outline_render_priority = 19
	w.add_child(l)
	# Placed in screen terms (a fraction of the view at the hit's depth): up and off to one side of
	# the hit, so the number never sits on the crosshair or covers the thing being shot, and it
	# drifts the same on-screen distance at 2 m as at 60 m.
	var right := Vector3.RIGHT
	var up := Vector3.UP
	var span := 6.0
	var cam := w.get_viewport().get_camera_3d()
	if cam != null:
		var cx := cam.global_transform
		right = cx.basis.x
		up = cx.basis.y
		var depth := maxf(0.6, -(cx.affine_inverse() * pos).z)
		span = 2.0 * depth * tan(deg_to_rad(cam.fov) * 0.5)
	var side := 1.0 if randf() < 0.65 else -1.0
	var start := pos + right * span * side * randf_range(0.05, 0.075) + up * span * randf_range(0.025, 0.05)
	# A number that didn't fold (another part of a big target, a different note) but would print
	# on top of a live one stacks above it instead.
	if cam != null:
		for _k in 4:
			var sp := cam.unproject_position(start)
			var clash := false
			for r: Dictionary in _dmg_live:
				var ol: Label3D = r.label
				if cam.is_position_behind(ol.global_position):
					continue
				var op := cam.unproject_position(ol.global_position)
				if absf(op.x - sp.x) < vh * 0.11 and absf(op.y - sp.y) < vh * 0.06:
					clash = true
					break
			if not clash:
				break
			start += up * span * 0.065
	l.global_position = start
	var rec := {"label": l, "pos": pos, "value": value, "head": head, "kill": kill, "ms": Time.get_ticks_msec(), "start": start,
		"up": up, "right": right, "span": span, "side": side}
	if note != "":
		rec["note"] = note
	_dmg_anim(rec, start, 1.8)
	var tag := note
	if tag == "" and head:
		tag = "CRITICAL!"
	if tag != "":
		_dmg_tag(l, tag)
	_dmg_live.append(rec)

# (Re)start a number's pop, drift and fade from `from`.
static func _dmg_anim(r: Dictionary, from: Vector3, pop: float) -> void:
	var l: Label3D = r.label
	if l.has_meta("tw"):
		var old = l.get_meta("tw")
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	var up: Vector3 = r.up
	var right: Vector3 = r.right
	var span: float = r.span
	var side: float = r.side
	l.global_position = from
	l.scale = Vector3.ONE * pop
	l.modulate.a = 1.0
	l.outline_modulate.a = 0.9
	var t := l.create_tween()
	t.set_parallel(true)
	t.tween_property(l, "scale", Vector3.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(l, "global_position", from + up * span * 0.07 + right * span * side * 0.015, 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	t.tween_property(l, "modulate:a", 0.0, 0.35).set_delay(0.55)
	t.tween_property(l, "outline_modulate:a", 0.0, 0.35).set_delay(0.55)
	t.chain().tween_callback(l.queue_free)
	l.set_meta("tw", t)

# Add a hit into a live number: count up to the new total, re-pop, and give it a fresh life.
# It slides back toward where it started rather than marching up the screen under sustained fire.
static func _dmg_fold(r: Dictionary, value: float, head: bool, kill: bool, element: String, now: int) -> void:
	var l: Label3D = r.label
	var old_v: float = r.value
	r.value = old_v + value
	r.ms = now
	var was_head: bool = r.head
	r.head = was_head or head
	r.kill = bool(r.kill) or kill
	var start: Vector3 = r.start
	l.modulate = _dmg_color(r.head, r.kill, element)
	_dmg_anim(r, start.lerp(l.global_position, 0.35), 1.35)
	var target: float = r.value
	var ct := l.create_tween()
	ct.tween_method(func(v: float) -> void:
		if is_instance_valid(l):
			l.text = str(int(round(v))), old_v, target, 0.12)
	if r.head and not was_head:
		l.font_size = 72
	var tag := l.get_node_or_null("Tag") as Label3D
	if r.head and tag == null:
		_dmg_tag(l, "CRITICAL!")
	elif tag != null:
		# keep the CRITICAL tag alive as long as the number it sits on
		for tw in [tag.get_meta("tw", null)]:
			if tw is Tween and (tw as Tween).is_valid():
				(tw as Tween).kill()
		tag.modulate.a = 1.0
		tag.outline_modulate.a = 0.9
		var tt := tag.create_tween()
		tt.set_parallel(true)
		tt.tween_property(tag, "modulate:a", 0.0, 0.35).set_delay(0.6)
		tt.tween_property(tag, "outline_modulate:a", 0.0, 0.35).set_delay(0.6)
		tag.set_meta("tw", tt)

# Pooled flash lights (a ring of OmniLights per world, no node churn on automatic fire). They skip
# the viewmodel layer (the gun has its own fill light), and a flash right at the camera — a muzzle —
# is dimmed when a wall sits within a metre or so of the bore, so point-blank fire doesn't white out.
static var _lights: Array = []
static var _light_i := 0

static func flash_light(pos: Vector3, col: Color, rng := 6.0, energy := 2.5, dur := 0.06) -> void:
	var w := world()
	if w == null:
		return
	var cam := w.get_viewport().get_camera_3d()
	var muzzle := cam != null and cam.global_position.distance_to(pos) < 2.5
	var spec := 0.5
	var decay := 1.0
	if muzzle:
		# The shooter's own flash: a short, warm, mostly-white pop with a tight reach. A big saturated
		# light here paints every monster in arm's reach flat yellow-orange (plastic mannequins), so
		# small arms reach ~3.5 m, the colour is pulled toward a warm white, specular is low and the
		# falloff is soft at the near end so point-blank skin doesn't clip to a solid colour.
		col = col.lerp(Color(1.0, 0.9, 0.78), 0.55)
		rng = clampf(rng * 0.55, 2.5, 4.2)
		energy = minf(energy * 0.32, 1.2)
		dur = minf(dur, 0.035)
		spec = 0.15
		decay = 0.6
		# sit the light back at the shooter's hands rather than out at the bore, so a monster
		# right on the barrel isn't a few cm from the source
		pos = cam.global_position + (pos - cam.global_position) * 0.55
	if muzzle:
		var fwd := -cam.global_transform.basis.z
		var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position + fwd * 1.8, 1)
		var hit := w.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			var hd := cam.global_position.distance_to(hit.position)
			var k := clampf((hd - 0.25) / 1.5, 0.12, 1.0)
			energy *= k
			rng *= lerpf(0.5, 1.0, k)
			# keep the light off the wall's face so it doesn't burn a hot spot into it
			pos = cam.global_position + fwd * minf(cam.global_position.distance_to(pos), maxf(0.1, hd * 0.5))
		# tight spaces: every close wall or ceiling around the shooter takes a share off, so a
		# corridor doesn't flare up wall to wall on each shot
		var space := w.get_world_3d().direct_space_state
		var b := cam.global_transform.basis
		for side: Vector3 in [b.x, -b.x, Vector3.UP]:
			var sq := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position + side * 1.6, 1)
			if not space.intersect_ray(sq).is_empty():
				energy *= 0.72
	_lights = _lights.filter(func(c) -> bool: return is_instance_valid(c) and (c as Node).get_parent() == w)
	var l: OmniLight3D = null
	if _lights.size() < 6:
		l = OmniLight3D.new()
		l.shadow_enabled = false
		l.light_cull_mask = 0xFFFFF & ~Viewmodels.VM_LAYER
		w.add_child(l)
		_lights.append(l)
	else:
		_light_i = (_light_i + 1) % _lights.size()
		l = _lights[_light_i]
	if l.has_meta("tw"):
		var old = l.get_meta("tw")
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	l.visible = true
	l.light_color = col
	l.omni_range = rng
	l.light_energy = energy
	l.light_specular = spec
	l.omni_attenuation = decay
	l.global_position = pos
	var t := l.create_tween()
	# hold a frame at full strength, then fall off: a 1-frame pop is easy to miss entirely
	t.tween_interval(minf(0.016, dur * 0.3))
	t.tween_property(l, "light_energy", 0.0, dur).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	t.tween_callback(func() -> void: l.visible = false)
	l.set_meta("tw", t)

# A small grey puff left hanging at the muzzle (throttled so automatics don't stack emitters).
static var _smoke_last := 0

static func muzzle_smoke(pos: Vector3, fwd: Vector3, kick := 0.5) -> void:
	var w := world()
	if w == null or low_fx():
		return
	var now := Time.get_ticks_msec()
	if now - _smoke_last < 70:
		return
	_smoke_last = now
	var o := {"amount": 4, "life": 0.9, "dir": (fwd + Vector3.UP * 0.35).normalized(), "spread": 25.0, "grav": 0.35,
		"v": Vector2(0.25, 0.8), "scale": Vector2(0.06, 0.12) * clampf(0.7 + kick * 0.4, 0.7, 1.6),
		"color": Color(0.62, 0.6, 0.56, 0.3), "explosive": 1.0, "curve": _curve(0.6, 2.6),
		"mat": puff_mat("muzzle", {"heat": 0.0, "smoke": Color(0.62, 0.6, 0.56), "near": Vector2(0.25, 0.7), "max_screen": 0.2})}
	_pooled_burst(w, "muzzle_smoke", 12, o, pos + fwd * 0.08, 3)

static var _casing_meshes := {}

# Spent case shapes: straight pistol brass, bottlenecked rifle brass, a shotgun hull on a brass head.
static func _casing(kind: String) -> Array:
	if _casing_meshes.has(kind):
		return _casing_meshes[kind]
	var parts: Array = []
	var brass := Viewmodels.mat("casing_brass", Color(0.62, 0.45, 0.17), 1.0, 0.32)
	match kind:
		"shotgun":
			parts.append([Viewmodels._lathe_mesh([0.0, 0.0, 0.0, 0.0108, -0.004, 0.0108, -0.004, 0.0101, -0.014, 0.0101, -0.014, 0.0], 8, 30.0), brass])
			parts.append([Viewmodels._lathe_mesh([-0.014, 0.0101, -0.062, 0.0101, -0.064, 0.0088, -0.064, 0.0], 8, 30.0), Viewmodels.mat("casing_hull", Color(0.4, 0.05, 0.035), 0.0, 0.6)])
		"rifle":
			parts.append([Viewmodels._lathe_mesh([0.0, 0.0, 0.0, 0.0062, -0.002, 0.0062, -0.0025, 0.0056, -0.003, 0.006, -0.033, 0.0058, -0.037, 0.0042, -0.045, 0.004, -0.045, 0.0], 7, 40.0), brass])
		_:
			parts.append([Viewmodels._lathe_mesh([0.0, 0.0, 0.0, 0.0052, -0.0015, 0.0052, -0.002, 0.0048, -0.0025, 0.005, -0.019, 0.0049, -0.019, 0.0], 7, 40.0), brass])
	_casing_meshes[kind] = parts
	return parts

static func shell(pos: Vector3, vel: Vector3, red := false, kind := "") -> void:
	if _shells >= 26 or low_fx():
		return
	var w := world()
	if w == null:
		return
	_shells += 1
	var rb := RigidBody3D.new()
	if kind == "":
		kind = "shotgun" if red else "pistol"
	for part in _casing(kind):
		var mi := MeshInstance3D.new()
		mi.mesh = part[0]
		mi.material_override = part[1]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position.z = 0.012 if kind == "shotgun" else 0.0
		rb.add_child(mi)
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.014
	cs.shape = sh
	rb.add_child(cs)
	rb.collision_layer = 16
	rb.collision_mask = 1 | 2
	rb.mass = 0.02
	rb.contact_monitor = true
	rb.max_contacts_reported = 1
	var pinged := [false]
	rb.body_entered.connect(func(_b):
		if not pinged[0] and is_instance_valid(rb):
			pinged[0] = true
			SFX.play_3d("hit_metal", rb.global_position, -26.0, randf_range(1.6, 2.2), 12.0))
	w.add_child(rb)
	rb.global_position = pos
	rb.linear_velocity = vel
	rb.angular_velocity = Vector3(randf_range(-25, 25), randf_range(-25, 25), randf_range(-25, 25))
	w.get_tree().create_timer(3.5).timeout.connect(func():
		_shells -= 1
		if is_instance_valid(rb):
			rb.queue_free())

# ---------- area damage ----------
static func explode(pos: Vector3, radius: float, dmg: float, owner: Node, opts := {}) -> void:
	var w := world()
	if w == null:
		return
	var small: bool = opts.get("small", false)
	var tree := w.get_tree()
	Breakable.blast(tree, pos, radius * 0.8)
	for m in tree.get_nodes_in_group("monsters"):
		if not m.is_targetable():
			continue
		var c: Vector3 = m.aim_point(false)
		var d := c.distance_to(pos)
		if d > radius:
			continue
		var k := pow(1.0 - d / radius, 0.7)
		var info := {"dmg": dmg * k, "pos": c, "dir": (c - pos).normalized(), "element": opts.get("element", ""),
			"source": "player" if owner is Player else "explosion", "weapon": "explosion", "head_mul": 1.0,
			"force": (18.0 if not small else 6.0) * k, "explosive": true, "attacker": owner}
		var res: Dictionary = m.take_hit(info)
		m.knockback((c - pos).normalized() + Vector3.UP * 0.4, (12.0 if not small else 4.0) * k)
		if owner is Player and not res.is_empty():
			(owner as Player)._on_hit_result(res, c, m)
	var player := tree.get_first_node_in_group("player") as Player
	if player != null and not player.dead and not (opts.get("no_self", false) and owner == player):
		var pd := (player.global_position + Vector3(0, 1, 0)).distance_to(pos)
		if pd < radius and player.in_vehicle == null:
			GameData.take_damage(dmg * pow(1.0 - pd / radius, 0.8) * 0.55, "an explosion", pos)
		if pd < radius * 4.0:
			player.trauma = minf(1.0, player.trauma + (1.0 - pd / (radius * 4.0)) * (0.9 if not small else 0.35))
	for v in tree.get_nodes_in_group("vehicle"):
		var vd: float = (v as Node3D).global_position.distance_to(pos)
		if vd < radius:
			v.take_hit({"dmg": dmg * (1.0 - vd / radius), "pos": pos, "dir": Vector3.UP})
	var space := w.get_world_3d().direct_space_state
	var shape := SphereShape3D.new()
	shape.radius = radius
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis(), pos)
	q.collision_mask = 8 | 16
	for r in space.intersect_shape(q, 32):
		var b = r.collider
		if b is RigidBody3D:
			var dir: Vector3 = ((b as RigidBody3D).global_position - pos)
			(b as RigidBody3D).apply_central_impulse(dir.normalized() * (8.0 if not small else 2.0) + Vector3.UP * 3.0)
	# visuals: a soft noisy fireball that swells and chars into smoke, a ground shockwave and dust
	# skirt, flung debris and sparks, a scorch mark, and a big short light.
	var ground := pos + Vector3.DOWN * 0.3
	var gq := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.3, pos + Vector3.DOWN * 3.0, 1)
	var gh := space.intersect_ray(gq)
	var on_ground := not gh.is_empty()
	if on_ground:
		ground = gh.position
	flash_light(pos + Vector3(0, 0.8, 0), Color(1.0, 0.62, 0.3), radius * 3.2, 12.0 if not small else 5.0, 0.35)
	_explosion_fx(w, pos, ground, on_ground, radius, small)
	SFX.play_3d("explosion", pos, 2.0 if not small else -8.0, randf_range(0.9, 1.1) * (1.0 if not small else 1.5), 160.0)
	Hearing.emit_noise(pos, 90.0 if not small else 35.0, "explosion", owner is Player)

static func _explosion_fx(w: Node3D, pos: Vector3, ground: Vector3, on_ground: bool, radius: float, small: bool) -> void:
	var r := radius * (0.55 if not small else 0.4)
	var fire_m := puff_mat("fireball", {"heat": 1.25, "cool": 3.0, "glow": 3.5, "near": Vector2(0.6, 2.2), "max_screen": 0.7})
	var smoke_m := puff_mat("boom_smoke", {"heat": 0.25, "cool": 3.0, "glow": 1.5, "smoke": Color(0.13, 0.115, 0.1), "near": Vector2(0.8, 2.5), "max_screen": 0.8})
	var dust_m := puff_mat("dust", {"heat": 0.0, "smoke": Color(0.5, 0.43, 0.33), "near": Vector2(0.8, 2.5), "max_screen": 0.8})
	# white-hot core: a quick additive pop so the first frame reads as a blast, not a ball
	_spawn(w, pos, {"amount": 1 if small else 2, "life": 0.14, "spread": 0.0, "grav": 0.0, "v": Vector2(0, 0),
		"scale": Vector2(r * 1.6, r * 2.0), "color": Color(1.0, 0.85, 0.6, 1.0), "explosive": 1.0, "curve": _curve(0.5, 1.2),
		"mat": sprite_mat(true, false, Vector2(0.6, 2.0), 0.9, 3.0), "aabb": radius * 2.0})
	_spawn(w, pos + Vector3.UP * r * 0.35, {"amount": 14 if not small else 6, "life": 1.15 if not small else 0.7, "dir": Vector3.UP, "spread": 180.0,
		"grav": 2.0, "v": Vector2(r * 1.4, r * 3.0), "damp": r * 4.5, "sphere": r * 0.25,
		"scale": Vector2(r * 0.8, r * 1.3), "curve": _curve(0.45, 1.0, 1.25), "explosive": 1.0,
		"ramp": _ramp([[0.0, 1.0], [0.7, 0.85], [1.0, 0.0]]), "mat": fire_m, "aabb": radius * 3.0})
	if low_fx():
		return
	# rolling smoke that rises out of the fireball and lingers
	_spawn(w, pos + Vector3.UP * r * 0.3, {"amount": 10 if not small else 4, "life": 3.4 if not small else 1.8, "dir": Vector3.UP, "spread": 50.0,
		"grav": 0.9, "v": Vector2(0.6, r * 1.2), "damp": 0.8, "sphere": r * 0.45,
		"scale": Vector2(r * 0.9, r * 1.4), "curve": _curve(0.5, 1.2, 2.0), "explosive": 0.8,
		"ramp": _ramp([[0.0, 0.0], [0.12, 0.75], [0.6, 0.45], [1.0, 0.0]]), "mat": smoke_m, "aabb": radius * 4.0})
	# sparks and burning bits on long streaks
	_spawn(w, pos, {"amount": 26 if not small else 10, "life": 0.9, "dir": Vector3.UP, "spread": 85.0, "grav": -11.0,
		"v": Vector2(radius * 1.2, radius * 2.6), "scale": Vector2(0.05, 0.1), "color": Color(1.0, 0.62, 0.25),
		"align": true, "mat": sprite_mat(true, true, Vector2(0.3, 1.0), 0.04, 2.6, Vector2(0.3, 1.8)), "aabb": radius * 4.0})
	# chunks of dirt and scrap: lit, tumbling, falling
	var chunk := BoxMesh.new()
	chunk.size = Vector3(0.07, 0.05, 0.06)
	if not _mats.has("debris"):
		var dm := StandardMaterial3D.new()
		dm.albedo_color = Color(0.16, 0.13, 0.1)
		dm.roughness = 0.95
		dm.vertex_color_use_as_albedo = false
		_mats["debris"] = dm
	chunk.material = _mats["debris"]
	_spawn(w, pos, {"amount": 14 if not small else 5, "life": 1.4, "dir": Vector3.UP, "spread": 70.0, "grav": -14.0,
		"v": Vector2(radius * 0.8, radius * 1.9), "scale": Vector2(0.6, 1.6), "mesh": chunk, "spin": true,
		"ramp": _ramp([[0.0, 1.0], [1.0, 1.0]]), "aabb": radius * 4.0})
	if not on_ground:
		return
	# dust skirt blown out along the ground
	_spawn(w, ground + Vector3.UP * 0.25, {"amount": 16 if not small else 7, "life": 1.6, "dir": Vector3.UP, "spread": 10.0,
		"grav": 0.2, "v": Vector2(0.0, 0.4), "radial": Vector2(radius * 1.0, radius * 1.8), "damp": radius * 1.1,
		"ring": Vector2(r * 0.4, r * 0.1), "scale": Vector2(r * 0.5, r * 0.8), "curve": _curve(0.6, 1.6), "explosive": 1.0,
		"ramp": _ramp([[0.0, 0.0], [0.08, 0.7], [1.0, 0.0]]), "mat": dust_m, "aabb": radius * 3.0})
	# shockwave ring racing across the ground
	var ring := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2, 2)
	ring.mesh = pm
	var rm := ShaderMaterial.new()
	rm.shader = _shader("ring", _RING_CODE)
	rm.set_shader_parameter("noise", _noise())
	ring.material_override = rm
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w.add_child(ring)
	ring.global_position = ground + Vector3.UP * 0.08
	ring.scale = Vector3.ONE * 0.3
	var t := ring.create_tween().set_parallel(true)
	t.tween_property(ring, "scale", Vector3.ONE * radius * (1.5 if not small else 1.1), 0.45).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	t.tween_method(func(v: float) -> void: rm.set_shader_parameter("fade", v), 1.0, 0.0, 0.5).set_ease(Tween.EASE_IN)
	t.chain().tween_callback(ring.queue_free)
	scorch(w, ground, radius * (0.7 if not small else 0.8))

# A burned patch projected onto whatever is underfoot (pooled: the oldest one is reused).
static var _scorches: Array = []
static var _scorch: Texture2D = null

static func scorch(w: Node3D, at: Vector3, size: float) -> void:
	if _scorch == null:
		var s := 128
		var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
		var nz := (_noise() as ImageTexture).get_image()
		for y in s:
			for x in s:
				var p := Vector2(x + 0.5, y + 0.5) / s * 2.0 - Vector2.ONE
				var n := nz.get_pixel(x % nz.get_width(), y % nz.get_height()).r
				var n2 := nz.get_pixel((x * 3) % nz.get_width(), (y * 3) % nz.get_height()).r
				var e := 1.0 - p.length() + (n - 0.5) * 0.5 + (n2 - 0.5) * 0.2
				var a := smoothstep(0.0, 0.45, e)
				var c := lerpf(0.05, 0.11, n2)
				img.set_pixel(x, y, Color(c, c * 0.9, c * 0.8, a * 0.9))
		img.generate_mipmaps()
		_scorch = ImageTexture.create_from_image(img)
	_scorches = _scorches.filter(func(c) -> bool: return is_instance_valid(c) and (c as Node).get_parent() == w)
	var d: Decal = null
	if _scorches.size() < 8:
		d = Decal.new()
		d.texture_albedo = _scorch
		d.cull_mask = 0xFFFFF & ~Viewmodels.VM_LAYER
		w.add_child(d)
		_scorches.append(d)
	else:
		d = _scorches.pop_front()
		_scorches.append(d)
	if d.has_meta("tw"):
		var old = d.get_meta("tw")
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
	d.size = Vector3(size, 1.6, size)
	d.global_position = at
	d.rotation = Vector3(0, randf() * TAU, 0)
	d.modulate = Color(1, 1, 1, 1)
	var t := d.create_tween()
	t.tween_interval(40.0)
	t.tween_property(d, "modulate:a", 0.0, 6.0)
	d.set_meta("tw", t)

static func fire_zone(pos: Vector3, radius: float, dur: float, owner: Node) -> void:
	var w := world()
	if w == null:
		return
	var z := FireZone.new()
	z.radius = radius
	z.life = dur
	z.owner_node = owner
	w.add_child(z)
	z.global_position = pos
	if not low_fx():
		_fire_fx(w, z, radius, dur)
	Hearing.emit_noise(pos, 25.0, "fire", owner is Player)

# Molotov fire: tall licking flame tongues, embers, a smoke column and a scorch mark. Replaces the
# zone's own round particle blobs.
static func _fire_fx(w: Node3D, z: Node3D, radius: float, dur: float) -> void:
	for c in z.get_children():
		if c is GPUParticles3D:
			c.queue_free()
	var flame_m := puff_mat("flame", {"heat": 1.15, "glow": 2.6, "flame": 1.0, "add": true, "quad": Vector2(0.6, 1.45), "hot": Color(1.0, 0.85, 0.5), "mid": Color(0.9, 0.28, 0.04),
		"smoke": Color(0.0, 0.0, 0.0), "near": Vector2(0.4, 1.4), "max_screen": 0.7})
	var smoke_m := puff_mat("fire_smoke", {"heat": 0.0, "smoke": Color(0.1, 0.09, 0.085), "near": Vector2(0.8, 2.5), "max_screen": 0.8})
	var ems: Array = []
	ems.append(_spawn(z, z.global_position + Vector3.UP * 0.45, {"amount": 30, "life": 0.75, "dir": Vector3.UP, "spread": 12.0, "grav": 1.5,
		"v": Vector2(0.6, 1.5), "box": Vector3(radius * 0.65, 0.05, radius * 0.65), "scale": Vector2(1.0, 1.75),
		"curve": _curve(0.5, 1.0, 0.25), "explosive": 0.0, "one_shot": false,
		"ramp": _ramp([[0.0, 0.0], [0.15, 1.0], [0.7, 0.8], [1.0, 0.0]]), "mat": flame_m, "aabb": radius * 2.0}))
	ems.append(_spawn(z, z.global_position + Vector3.UP * 0.4, {"amount": 22, "life": 1.6, "dir": Vector3.UP, "spread": 30.0, "grav": 0.6,
		"v": Vector2(1.2, 3.0), "box": Vector3(radius * 0.6, 0.1, radius * 0.6), "scale": Vector2(0.025, 0.05),
		"color": Color(1.0, 0.6, 0.22), "align": true, "explosive": 0.0, "one_shot": false,
		"mat": sprite_mat(true, true, Vector2(0.3, 1.0), 0.03, 2.8, Vector2(0.5, 1.4)), "aabb": radius * 3.0}))
	ems.append(_spawn(z, z.global_position + Vector3.UP * 1.4, {"amount": 10, "life": 3.0, "dir": Vector3.UP, "spread": 18.0, "grav": 0.5,
		"v": Vector2(0.6, 1.3), "box": Vector3(radius * 0.4, 0.2, radius * 0.4), "scale": Vector2(1.5, 2.4), "curve": _curve(0.5, 1.0, 1.8),
		"color": Color(1, 1, 1, 0.5), "explosive": 0.0, "one_shot": false,
		"ramp": _ramp([[0.0, 0.0], [0.15, 1.0], [1.0, 0.0]]), "mat": smoke_m, "aabb": radius * 4.0}))
	z.get_tree().create_timer(maxf(0.1, dur - 0.8)).timeout.connect(func() -> void:
		for e in ems:
			if is_instance_valid(e):
				(e as GPUParticles3D).emitting = false)
	var q := PhysicsRayQueryParameters3D.create(z.global_position + Vector3.UP * 0.5, z.global_position + Vector3.DOWN * 2.0, 1)
	var hit := w.get_world_3d().direct_space_state.intersect_ray(q)
	scorch(w, hit.position if not hit.is_empty() else z.global_position, radius * 1.5)

static func gas_cloud(pos: Vector3, radius: float, dur: float) -> void:
	var w := world()
	if w == null:
		return
	var z := FireZone.new()
	z.radius = radius
	z.life = dur
	z.gas = true
	w.add_child(z)
	z.global_position = pos
