class_name MonsterBodies
extends RefCounted
# Procedural creature bodies on an articulated rig.
#   humanoids:  hips > torso > spine > head (+jaw) / arm > fore,   hips > leg > shin
#   quadrupeds: body > head + four legs (+ tail)
# Every pivot owns ONE vertex-painted mesh (colour + roughness in COLOR, emission + metal in
# UV), all drawn with one shared shader, so a whole creature is about a dozen draws. A body is
# built once per (body, variant) and then instanced by duplicating the prototype, so spawning
# a horde costs node copies, not mesh generation.
# build() returns a dict of pivots + pose data for the animator in Monster.gd.
#
# Rotation conventions (everything faces -Z): a pivot whose mass hangs DOWN (arm, fore, leg,
# shin) swings forward with +x; a pivot whose mass stands UP (torso, spine, head) bends
# forward with -x. Elbows flex with +x, knees with -x, +y turns left.

const VARIANTS := {"zombie": 8, "zombie_lean": 5, "zombie_big": 3, "zombie_thin": 3, "zombie_fat": 3, "giant": 1,
	"gaunt": 1, "wolf": 3, "vampire": 3, "raider": 5, "raider_boss": 1, "guard": 3, "psycho": 5, "psycho_bomber": 3,
	"exec": 4, "chairman": 1, "mech": 2, "boar": 3, "deer": 3}

const C_BLOOD := Color(0.11, 0.035, 0.026)
const C_GORE := Color(0.17, 0.045, 0.035)
const C_FLESH := Color(0.28, 0.1, 0.085)
const C_BONE := Color(0.64, 0.6, 0.5)
const C_TOOTH := Color(0.31, 0.28, 0.2)
const C_DARK := Color(0.035, 0.025, 0.025)

const SHADER := "
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float glow_mul = 1.0;
// after dark: glints flicker, silhouettes pick up a faint cold rim, skin and gore look wetter
uniform float flicker = 0.0;
uniform vec3 rim_col = vec3(0.0);
uniform float wet_k = 0.0;
// a floor under the lighting, so a body in deep shade still shows its form instead of going flat black
uniform float amb_floor = 0.1;
instance uniform vec3 tint = vec3(1.0, 1.0, 1.0);
// hit flash: brightens the body's own colours and lights a warm edge, so the detail survives the blink
instance uniform float hit_k = 0.0;
varying vec3 lp;
varying vec3 ln;
void vertex() {
	lp = VERTEX;
	ln = NORMAL;
}
float tri(vec3 p, vec3 w, float s) {
	return texture(noise_tex, p.zy * s).r * w.x + texture(noise_tex, p.xz * s).r * w.y + texture(noise_tex, p.xy * s).r * w.z;
}
void fragment() {
	vec3 w = abs(normalize(ln));
	w = w * w;
	w /= (w.x + w.y + w.z);
	// every instance gets its own blotches: the tint doubles as a pattern seed
	vec3 sp = lp + tint * 5.3;
	float n1 = tri(sp, w, 4.2);
	float n2 = tri(sp + vec3(0.37, 0.11, 0.73), w, 12.0);
	vec3 base = pow(COLOR.rgb, vec3(2.2));
	float blot = smoothstep(0.3, 0.72, n1);
	// UV.x > 0 is emission; UV.x < 0 is decay: -1 dead skin (bruising + veins), -0.5 grime
	float glow = max(UV.x, 0.0);
	float rot = clamp(-UV.x, 0.0, 1.0);
	float mott = mix(mix(0.74, 1.04, blot) * mix(0.84, 1.08, n2), 1.0, min(glow, 1.0));
	vec3 col = base * mott;
	float wet = 0.0;
	if (rot > 0.0) {
		float n3 = tri(sp * 0.8 + vec3(1.7, 0.3, 2.1), w, 2.3);
		float patch = smoothstep(0.5, 0.78, n3) * rot;
		float skin = step(0.75, rot);
		// dead skin bruises green-grey in some places, purple-brown in others; cloth just gets filthy
		vec3 bruise = mix(vec3(0.54, 0.56, 0.45), vec3(0.56, 0.44, 0.46), smoothstep(0.4, 0.62, n1));
		col = mix(col, col * mix(vec3(0.56, 0.5, 0.42), bruise, skin), patch);
		// old blood soaked into cloth and spattered over hide and plate, dried nearly black
		float soak = smoothstep(0.66, 0.8, n1) * smoothstep(0.5, 0.66, n3) * (1.0 - skin);
		col = mix(col, vec3(0.032, 0.015, 0.011), soak * 0.6);
		// a net of dark veins under the dead skin, and the odd weeping sore where the rot is worst
		float vein = (1.0 - smoothstep(0.0, 0.045, abs(n2 - 0.5))) * skin * (0.45 + 0.55 * patch);
		col *= 1.0 - vein * vec3(0.3, 0.36, 0.22);
		float sore = smoothstep(0.88, 0.94, n3) * skin;
		col = mix(col, vec3(0.035, 0.012, 0.009), sore * 0.85);
		wet = sore;
		// living skin (rot 0.66 exactly: raiders and psychos): flushed and sallow patches, pores, ground-in
		// dirt, faint veins, pale scar ridges, crude faded ink and a sheen of sweat, never clean plastic
		// heavy fabric (rot 0.56: coats): long hanging folds, a coarse weave, worn shiny-pale ridges
		float wool = 1.0 - step(0.015, abs(rot - 0.56));
		if (wool > 0.0) {
			float fold = tri(sp * vec3(5.0, 0.35, 5.0) + vec3(0.3, 1.9, 0.8), w, 3.0);
			float weave = tri(sp + vec3(2.2, 0.5, 1.4), w, 48.0);
			col *= mix(0.62, 1.18, smoothstep(0.25, 0.75, fold)) * mix(0.88, 1.06, weave);
			float worn = smoothstep(0.68, 0.8, fold) * smoothstep(0.45, 0.7, n1);
			col = mix(col, col * vec3(1.5, 1.45, 1.4) + vec3(0.012), worn * 0.6);
		}
		float live = 1.0 - step(0.02, abs(rot - 0.66));
		if (live > 0.0) {
			float n4 = tri(sp * 1.9 + vec3(0.9, 2.2, 0.4), w, 7.0);
			float n5 = tri(sp + vec3(3.1, 1.3, 0.2), w, 31.0);
			col *= mix(vec3(1.1, 0.9, 0.84), vec3(0.9, 0.95, 0.8), smoothstep(0.32, 0.68, n4));
			col *= mix(0.8, 1.08, n5);
			float dirt = smoothstep(0.5, 0.74, n3 * 0.55 + n5 * 0.25 + n1 * 0.3);
			col = mix(col, col * vec3(0.42, 0.37, 0.3), dirt * 0.75);
			float vn = (1.0 - smoothstep(0.0, 0.028, abs(n4 - 0.5))) * (1.0 - dirt) * 0.6;
			col *= 1.0 - vn * vec3(0.16, 0.1, 0.0);
			float scar = (1.0 - smoothstep(0.0, 0.02, abs(n2 - 0.6))) * smoothstep(0.58, 0.7, n3);
			col = mix(col, col * vec3(1.45, 1.12, 1.05) + vec3(0.03, 0.01, 0.01), scar * 0.8);
			float inkm = smoothstep(0.58, 0.64, tri(sp * 0.6 + vec3(5.1, 0.7, 3.3), w, 1.6));
			float ink = inkm * (1.0 - smoothstep(0.0, 0.05, abs(n4 - 0.46))) + inkm * smoothstep(0.62, 0.66, n2) * 0.7;
			col = mix(col, vec3(0.018, 0.03, 0.034), clamp(ink, 0.0, 1.0) * 0.72);
			wet = max(wet, smoothstep(0.62, 0.8, n4) * (1.0 - dirt) * 0.42);
		}
	}
	// fully rough paints are fur and hair: streak them along the pivot's long axis
	float furry = step(0.995, COLOR.a);
	if (furry > 0.0) {
		float streak = tri(sp * vec3(11.0, 1.4, 11.0), w, 4.0);
		col *= mix(0.74, 1.14, smoothstep(0.28, 0.72, streak));
	}
	ALBEDO = col * tint;
	vec3 wn = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	ALBEDO *= mix(mix(0.74, 1.0, smoothstep(-0.7, 0.5, wn.y)), 1.0, min(glow, 1.0));
	float r0 = COLOR.a + (n2 - 0.5) * 0.22 + (1.0 - blot) * 0.08 - wet * 0.5;
	ROUGHNESS = clamp(r0 - wet_k * (1.0 - furry) * 0.3, 0.04, 1.0);
	SPECULAR = mix(0.22, 0.5, UV.y) + wet_k * 0.15 * (1.0 - furry);
	METALLIC = UV.y;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.6);
	float fl = 1.0 + flicker * (0.45 * sin(TIME * 5.3 + tint.x * 61.0 + tint.z * 23.0) + 0.25 * sin(TIME * 13.1 + tint.y * 37.0));
	EMISSION = base * glow * glow_mul * fl + (rim_col * fres + ALBEDO * amb_floor * mix(0.8, 1.0, smoothstep(-0.5, 0.5, wn.y))) * (1.0 - min(glow, 1.0));
	EMISSION += (ALBEDO * 0.85 + vec3(0.5, 0.2, 0.13) * (0.25 + fres * 1.6)) * hit_k;
}
"

static var _cache := {}
static var _protos := {}
static var _b := {}
static var _trig := {}
static var _smat: ShaderMaterial = null
static var _nmat: ShaderMaterial = null
static var _uid := 0
static var _hooked := false
static var _scale_hint := 1.0

# Prototypes live outside the scene tree: free them when the game closes.
static func _hook_cleanup() -> void:
	if _hooked:
		return
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		_hooked = true
		(ml as SceneTree).root.tree_exiting.connect(_free_protos)

static func _free_protos() -> void:
	for k in _protos:
		var r = _protos[k].root
		if is_instance_valid(r):
			(r as Node).free()
	_protos.clear()
	_smat = null
	_nmat = null
	_dark = -1.0
	_hooked = false

# ================= legacy helpers (vehicles, props) =================
static func m(col: Color, rough := 0.85, emit := 0.0, metal := 0.0) -> StandardMaterial3D:
	var k := "%s_%.2f_%.2f_%.2f" % [col.to_html(), rough, emit, metal]
	if _cache.has(k):
		return _cache[k]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = metal
	if emit > 0.0:
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = emit
	_cache[k] = mat
	return mat

static func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, parts: Dictionary, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	parts.meshes.append(mi)
	return mi

static func _sph(parent: Node3D, r: float, pos: Vector3, mat: Material, parts: Dictionary) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 10
	sm.rings = 6
	mi.mesh = sm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if r < 0.05 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	parts.meshes.append(mi)
	return mi

# Merge sibling MeshInstance3Ds that share a material into one mesh, recursively per
# pivot, so animated limbs stay separate. Returns every mesh left under `node`.
static func merge_children(node: Node3D, keep: Array = []) -> Array:
	var out := []
	var groups := {}
	for c in node.get_children():
		if c is MeshInstance3D and c.get_child_count() == 0 and not (c in keep) and (c as MeshInstance3D).mesh is PrimitiveMesh:
			var mat: Material = (c as MeshInstance3D).material_override
			if not groups.has(mat):
				groups[mat] = []
			groups[mat].append(c)
		elif c is MeshInstance3D:
			out.append(c)
		elif c is Node3D:
			out.append_array(merge_children(c, keep))
	for mat in groups:
		var list: Array = groups[mat]
		if list.size() < 2:
			out.append(list[0])
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for mi in list:
			st.append_from((mi as MeshInstance3D).mesh, 0, (mi as MeshInstance3D).transform)
		var merged := MeshInstance3D.new()
		merged.mesh = st.commit()
		merged.material_override = mat
		node.add_child(merged)
		for mi in list:
			node.remove_child(mi)
			mi.free()
		out.append(merged)
	return out

# ================= public =================
# dev previews (MonDump) pin the variant; -1 = random as normal
static var force_variant := -1

static func build(body: String, rng: RandomNumberGenerator) -> Dictionary:
	var nvar: int = VARIANTS.get(body, 3)
	var vi := rng.randi() % nvar
	if force_variant >= 0:
		vi = force_variant % nvar
	var key := "%s#%d" % [body, vi]
	if not _protos.has(key):
		_build_proto(body, key)
	return _instance(_protos[key], rng)

static func _build_proto(body: String, key: String) -> void:
	_hook_cleanup()
	var r := RandomNumberGenerator.new()
	r.seed = hash(key)
	_b.clear()
	var proto := _make(body, r)
	_finish(proto)
	for e in proto.get("glints", []):
		(e as GeometryInstance3D).material_override = glint_mat()
	pose_rest(proto)
	_protos[key] = proto

# A relaxed standing pose, for bodies nobody animates (shop NPCs) and as the animator's start.
static func pose_rest(parts: Dictionary) -> void:
	if parts.get("quad", false):
		return
	var ps: Dictionary = parts.get("pose", {})
	var lean: float = ps.get("lean", 0.05)
	var hunch: float = ps.get("hunch", 0.1)
	(parts.torso as Node3D).rotation.x = -lean
	(parts.spine as Node3D).rotation = Vector3(-hunch, 0, float(ps.get("tilt", 0.0)))
	(parts.head as Node3D).rotation = Vector3(float(ps.get("head_x", 0.0)) + (lean + hunch) * 0.6, 0, float(ps.get("head_z", 0.0)))
	var th: float = ps.get("thigh", 0.0)
	var kn: float = ps.get("shin", -0.06)
	var mm: Dictionary = parts.get("m", {})
	var fy := float(mm.get("fy", mm.get("sn", 0.415)))
	var fz := float(mm.get("fz", 0.0))
	(parts.hips as Node3D).position.y = float(mm.get("th", 0.435)) * cos(th) + fy * cos(th + kn) + fz * sin(th + kn) + 0.12
	# hanging arms fall plumb however far the spine bends; held weapons stay where they are held
	var hang := 0.0 if String(ps.get("style", "")) in ["gunner", "mech"] else (lean + hunch) * 0.92
	for sfx in ["l", "r"]:
		(parts["arm_" + sfx] as Node3D).rotation = ps.get("arm_" + sfx, Vector3(0.08, 0, 0)) + Vector3(hang, 0, 0)
		(parts["fore_" + sfx] as Node3D).rotation.x = float(ps.get("elb_" + sfx, 0.25))
		(parts["leg_" + sfx] as Node3D).rotation.x = th
		(parts["shin_" + sfx] as Node3D).rotation.x = kn
	if parts.has("jaw"):
		(parts.jaw as Node3D).rotation.x = -float(ps.get("jaw_rest", float(ps.get("jaw", 0.2)) * 0.5))
	aim_rams(parts)

static func _instance(proto: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var src: Node3D = proto.root
	var root := src.duplicate() as Node3D
	var out := {}
	for k in proto:
		var val = proto[k]
		if val is Node:
			out[k] = root if val == src else root.get_node(src.get_path_to(val))
		elif val is Array and not (val as Array).is_empty() and (val as Array)[0] is Node:
			var arr := []
			for n in val:
				arr.append(root.get_node(src.get_path_to(n)))
			out[k] = arr
		elif val is Array and not (val as Array).is_empty() and (val as Array)[0] is Array and not ((val as Array)[0] as Array).is_empty() and ((val as Array)[0] as Array)[0] is Node:
			var arr2 := []
			for sub in val:
				var s2 := []
				for n in sub:
					s2.append(root.get_node(src.get_path_to(n)))
				arr2.append(s2)
			out[k] = arr2
		elif val is Array or val is Dictionary:
			out[k] = val.duplicate()
		else:
			out[k] = val
	var v := rng.randf_range(0.84, 1.06)
	var tint := Vector3(v * rng.randf_range(0.95, 1.05), v, v * rng.randf_range(0.94, 1.04))
	for mi in out.meshes:
		(mi as GeometryInstance3D).set_instance_shader_parameter("tint", tint)
	return out

# How big each body ends up in the world (Monster.DEFS scale), so big ones get rounder meshes.
const WORLD_SCALE := {"zombie_big": 1.3, "giant": 2.5, "gaunt": 1.6, "raider_boss": 1.25, "chairman": 1.45, "mech": 2.1}

static func _make(body: String, rng: RandomNumberGenerator) -> Dictionary:
	_scale_hint = float(WORLD_SCALE.get(body, 1.0))
	match body:
		"zombie": return _zombie(rng, "walker")
		"zombie_lean": return _zombie(rng, "runner")
		"zombie_big": return _brute(rng)
		"zombie_thin": return _screamer(rng)
		"zombie_fat": return _bloater(rng)
		"giant": return _goliath(rng)
		"gaunt": return _gaunt(rng)
		"wolf": return _wolfman(rng)
		"vampire": return _vampire(rng)
		"raider", "raider_boss", "guard": return _raider(rng, body)
		"psycho": return _psycho(rng, false)
		"psycho_bomber": return _psycho(rng, true)
		"exec": return _exec(rng, false)
		"chairman": return _exec(rng, true)
		"mech": return _mech(rng)
		"boar": return _quad(rng, "boar")
		"deer": return _quad(rng, "deer")
	return _zombie(rng, "walker")

# ================= vertex-painted mesh builder =================
class Bld:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var u := PackedVector2Array()
	var i := PackedInt32Array()

# A paint: [Color(rgb, roughness), Vector2(emission, metallic)].
static func P(col: Color, rough := 0.85, emit := 0.0, metal := 0.0) -> Array:
	return [Color(col.r, col.g, col.b, rough), Vector2(emit, metal)]

# A decaying paint: rot 1.0 is dead skin (bruising, veins, sores), 0.5 is grime on cloth or hide.
static func PR(col: Color, rough := 0.85, rot := 1.0, metal := 0.0) -> Array:
	return [Color(col.r, col.g, col.b, rough), Vector2(-rot, metal)]

# The glints in the sockets: the same paint, but their light follows the dark. Next to nothing by
# day, burning and flickering after nightfall so a crowd still shows its eyes at range.
static func glint_mat() -> ShaderMaterial:
	if _nmat == null:
		_nmat = _skin_mat().duplicate() as ShaderMaterial
		_nmat.set_shader_parameter("glow_mul", 0.08)
	return _nmat

# kept for old callers: the glint material, whatever the hour
static func night_eye_mat() -> ShaderMaterial:
	return glint_mat()

static var _light_ms := -100000
static var _dark := -1.0

# 0 at noon, 1 in the dead of night (the world's own day curve).
static func darkness() -> float:
	var t := GameData.time_of_day()
	if t < 5.0 or t > 21.0:
		return 1.0
	if t < 7.5:
		return 1.0 - smoothstep(5.0, 7.5, t)
	if t > 18.5:
		return smoothstep(18.5, 21.0, t)
	return 0.0

# Called by every creature as it animates; only does work twice a second, for all of them at once.
static func update_light() -> void:
	var now := Time.get_ticks_msec()
	if now - _light_ms < 500 or _smat == null:
		return
	_light_ms = now
	var d := darkness()
	if absf(d - _dark) < 0.01:
		return
	_dark = d
	var g := glint_mat()
	g.set_shader_parameter("glow_mul", lerpf(0.08, 3.2, d * d))
	g.set_shader_parameter("flicker", d)
	# a cold moonlit edge after dark (a faint neutral one by day, for bodies standing in shade) so a
	# silhouette always separates from the street behind it without anything appearing to glow
	var rim := Color(0.016, 0.017, 0.018).lerp(Color(0.038, 0.056, 0.092), d)
	_smat.set_shader_parameter("rim_col", Vector3(rim.r, rim.g, rim.b))
	_smat.set_shader_parameter("wet_k", 0.6 * d)
	_smat.set_shader_parameter("amb_floor", lerpf(0.1, 0.06, d))
	g.set_shader_parameter("rim_col", Vector3(rim.r, rim.g, rim.b))

# Build every body prototype ahead of time, a few milliseconds' worth per call, so the first walker,
# boss or summon to turn up mid-fight costs no mesh generation. Returns true once all are built.
static func prewarm(budget_ms := 6.0) -> bool:
	var t0 := Time.get_ticks_usec()
	for body in VARIANTS:
		for v in int(VARIANTS[body]):
			var key := "%s#%d" % [body, v]
			if _protos.has(key):
				continue
			_build_proto(body, key)
			if (Time.get_ticks_usec() - t0) * 0.001 > budget_ms:
				return false
	return true

static func _skin_mat() -> ShaderMaterial:
	if _smat != null:
		return _smat
	var sh := Shader.new()
	sh.code = SHADER
	_smat = ShaderMaterial.new()
	_smat.shader = sh
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.03
	noise.fractal_octaves = 3
	noise.seed = 7
	var img := noise.get_seamless_image(128, 128)
	img.generate_mipmaps()
	_smat.set_shader_parameter("noise_tex", ImageTexture.create_from_image(img))
	return _smat

static func _pivot(parent: Node3D, pos: Vector3, nm := "") -> Node3D:
	var n := Node3D.new()
	_uid += 1
	n.name = nm if nm != "" else "p%d" % _uid
	n.position = pos
	parent.add_child(n)
	return n

# A mesh node that is its own pivot (eyes, saw blades, sparks: things the game toggles or spins).
static func _mnode(parent: Node3D, pos: Vector3, nm: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	_uid += 1
	mi.name = "%s%d" % [nm, _uid]
	mi.position = pos
	parent.add_child(mi)
	return mi

static func _bd(p: Node3D) -> Bld:
	if not _b.has(p):
		_b[p] = Bld.new()
	return _b[p]

static func _cs(sides: int) -> PackedVector2Array:
	if _trig.has(sides):
		return _trig[sides]
	var a := PackedVector2Array()
	for k in sides:
		a.append(Vector2(cos(TAU * k / sides), sin(TAU * k / sides)))
	_trig[sides] = a
	return a

# Indexed triangle, wound so the face points the way its vertex normals do.
static func _t(bd: Bld, a: int, b: int, c: int) -> void:
	var va := bd.v[a]
	var cr := (bd.v[b] - va).cross(bd.v[c] - va)
	if cr.length_squared() < 1e-16:
		return
	if cr.dot(bd.n[a] + bd.n[b] + bd.n[c]) > 0.0:
		bd.i.append(a)
		bd.i.append(c)
		bd.i.append(b)
	else:
		bd.i.append(a)
		bd.i.append(b)
		bd.i.append(c)

static func _finish(parts: Dictionary) -> void:
	var meshes := []
	for p in _b:
		var bd: Bld = _b[p]
		if bd.i.is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = bd.v
		arr[Mesh.ARRAY_NORMAL] = bd.n
		arr[Mesh.ARRAY_COLOR] = bd.c
		arr[Mesh.ARRAY_TEX_UV] = bd.u
		arr[Mesh.ARRAY_INDEX] = bd.i
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi: MeshInstance3D
		if p is MeshInstance3D:
			mi = p
		else:
			mi = MeshInstance3D.new()
			mi.name = "M"
			(p as Node3D).add_child(mi)
		mi.mesh = am
		mi.material_override = _skin_mat()
		mi.visibility_range_end = 140.0
		meshes.append(mi)
	_b.clear()
	parts.meshes = meshes

# ---- primitives (all in the pivot's local space) ----
# Tapered capsule from a to b: limbs, fingers, necks, bones, cables.
static func seg(p: Node3D, a: Vector3, b: Vector3, ra: float, rb: float, pa: Array, pb: Array = [], sides := 7, flat := 1.0) -> void:
	var bd := _bd(p)
	var d := b - a
	var ln := d.length()
	if ln < 0.00001:
		d = Vector3(0, 0.00001, 0)
	var y := d.normalized()
	var ref := Vector3.BACK if absf(y.z) < 0.9 else Vector3.RIGHT
	var x := ref.cross(y).normalized()
	var z := x.cross(y)
	if pb.is_empty():
		pb = pa
	var ca: Color = pa[0]
	var cb: Color = pb[0]
	var ua: Vector2 = pa[1]
	var ub: Vector2 = pb[1]
	var rings: Array
	if sides <= 5:
		rings = [[-ra, 0.0, -1.0, 0.0], [0.0, ra, 0.0, 0.0], [ln, rb, 0.0, 1.0], [ln + rb, 0.0, 1.0, 1.0]]
	else:
		rings = [[-ra, 0.0, -1.0, 0.0], [-ra * 0.7071, ra * 0.7071, -0.7071, 0.0], [0.0, ra, 0.0, 0.0],
			[ln, rb, 0.0, 1.0], [ln + rb * 0.7071, rb * 0.7071, 0.7071, 1.0], [ln + rb, 0.0, 1.0, 1.0]]
	var cs := _cs(sides)
	var base := bd.v.size()
	for r in rings:
		var off: float = r[0]
		var rad: float = r[1]
		var ny: float = r[2]
		var t: float = r[3]
		var nr := sqrt(maxf(0.0, 1.0 - ny * ny))
		var col := ca.lerp(cb, t)
		var uv := ua.lerp(ub, t)
		var c := a + y * off
		for k in sides:
			var dir := x * cs[k].x + z * cs[k].y
			bd.v.append(c + (x * cs[k].x + z * (cs[k].y * flat)) * rad)
			bd.n.append((dir * nr + y * ny).normalized())
			bd.c.append(col)
			bd.u.append(uv)
	for j in rings.size() - 1:
		for k in sides:
			var k2 := (k + 1) % sides
			var i0 := base + j * sides + k
			var i1 := base + j * sides + k2
			var i2 := base + (j + 1) * sides + k2
			var i3 := base + (j + 1) * sides + k
			_t(bd, i0, i1, i2)
			_t(bd, i0, i2, i3)

# Ellipsoid: skulls, rib cages, bellies, muscles, boils. lump > 0 makes it tumorous.
static func ell(p: Node3D, c: Vector3, r: Vector3, pa: Array, rot := Vector3.ZERO, segs := 9, rings := 5, lump := 0.0) -> void:
	var bd := _bd(p)
	# big masses get more facets so their outlines stay round up close
	var big := maxf(r.x, maxf(r.y, r.z)) * _scale_hint
	if big > 0.085:
		segs = maxi(segs, 11 if big < 0.13 else 14)
		rings = maxi(rings, 6 if big < 0.13 else 8)
	var bs := Basis.from_euler(rot) if rot != Vector3.ZERO else Basis.IDENTITY
	var col: Color = pa[0]
	var uv: Vector2 = pa[1]
	var inv := Vector3(1.0 / maxf(r.x, 0.0001), 1.0 / maxf(r.y, 0.0001), 1.0 / maxf(r.z, 0.0001))
	var cs := _cs(segs)
	var base := bd.v.size()
	for j in rings + 1:
		var phi := PI * j / rings
		var sy := cos(phi)
		var sr := sin(phi)
		for k in segs:
			var u := Vector3(cs[k].x * sr, sy, cs[k].y * sr)
			var q := u
			if lump > 0.0:
				q *= 1.0 + lump * sin(k * 2.1 + phi * 3.0 + c.x * 31.0) * sin(phi * 4.0 + c.y * 17.0 + k)
			bd.v.append(c + bs * (q * r))
			bd.n.append((bs * (u * inv)).normalized())
			bd.c.append(col)
			bd.u.append(uv)
	for j in rings:
		for k in segs:
			var k2 := (k + 1) % segs
			var i0 := base + j * segs + k
			var i1 := base + j * segs + k2
			var i2 := base + (j + 1) * segs + k2
			var i3 := base + (j + 1) * segs + k
			_t(bd, i0, i1, i2)
			_t(bd, i0, i2, i3)

static func _fq(bd: Bld, bs: Basis, pos: Vector3, a: Vector3, b: Vector3, c: Vector3, d: Vector3, pa: Array) -> void:
	var wa := pos + bs * a
	var wb := pos + bs * b
	var wc := pos + bs * c
	var wd := pos + bs * d
	var n := (wb - wa).cross(wc - wa)
	if n.length_squared() < 1e-16:
		n = (wc - wa).cross(wd - wa)
		if n.length_squared() < 1e-16:
			return
	n = n.normalized()
	if n.dot((wa + wb + wc + wd) * 0.25 - pos) < 0.0:
		n = -n
	var base := bd.v.size()
	for w in [wa, wb, wc, wd]:
		bd.v.append(w)
		bd.n.append(n)
		bd.c.append(pa[0])
		bd.u.append(pa[1])
	_t(bd, base, base + 1, base + 2)
	_t(bd, base, base + 2, base + 3)

# Flat-shaded box, optionally chamfered so plate edges catch the light.
static func bx(p: Node3D, size: Vector3, pos: Vector3, pa: Array, rot := Vector3.ZERO, bev := 0.0) -> void:
	var bd := _bd(p)
	var bs := Basis.from_euler(rot) if rot != Vector3.ZERO else Basis.IDENTITY
	var h := size * 0.5
	var b := clampf(bev, 0.0, minf(h.x, minf(h.y, h.z)) * 0.9)
	var hx := Vector3(h.x, h.y - b, h.z - b)
	var hy := Vector3(h.x - b, h.y, h.z - b)
	var hz := Vector3(h.x - b, h.y - b, h.z)
	for s: float in [-1.0, 1.0]:
		_fq(bd, bs, pos, Vector3(s, -1, -1) * hx, Vector3(s, 1, -1) * hx, Vector3(s, 1, 1) * hx, Vector3(s, -1, 1) * hx, pa)
		_fq(bd, bs, pos, Vector3(-1, s, -1) * hy, Vector3(1, s, -1) * hy, Vector3(1, s, 1) * hy, Vector3(-1, s, 1) * hy, pa)
		_fq(bd, bs, pos, Vector3(-1, -1, s) * hz, Vector3(1, -1, s) * hz, Vector3(1, 1, s) * hz, Vector3(-1, 1, s) * hz, pa)
	if b <= 0.0:
		return
	for sa: float in [-1.0, 1.0]:
		for sb: float in [-1.0, 1.0]:
			_fq(bd, bs, pos, Vector3(sa, sb, -1) * hx, Vector3(sa, sb, 1) * hx, Vector3(sa, sb, 1) * hy, Vector3(sa, sb, -1) * hy, pa)
			_fq(bd, bs, pos, Vector3(sa, -1, sb) * hx, Vector3(sa, 1, sb) * hx, Vector3(sa, 1, sb) * hz, Vector3(sa, -1, sb) * hz, pa)
			_fq(bd, bs, pos, Vector3(-1, sa, sb) * hy, Vector3(1, sa, sb) * hy, Vector3(1, sa, sb) * hz, Vector3(-1, sa, sb) * hz, pa)
			for sc: float in [-1.0, 1.0]:
				var k := Vector3(sa, sb, sc)
				_fq(bd, bs, pos, k * hx, k * hy, k * hz, k * hz, pa)

# Flat-capped cylinder / cone frustum: pistons, barrels, horns, claws (rb = 0).
static func cy(p: Node3D, a: Vector3, b: Vector3, ra: float, rb: float, pa: Array, sides := 8, caps := true, pb: Array = []) -> void:
	var bd := _bd(p)
	var d := b - a
	if d.length() < 0.00001:
		return
	var y := d.normalized()
	var ref := Vector3.BACK if absf(y.z) < 0.9 else Vector3.RIGHT
	var x := ref.cross(y).normalized()
	var z := x.cross(y)
	if pb.is_empty():
		pb = pa
	var cs := _cs(sides)
	var slope := (ra - rb) / d.length()
	var base := bd.v.size()
	for k in sides:
		var dir := x * cs[k].x + z * cs[k].y
		var nn := (dir + y * slope).normalized()
		bd.v.append(a + dir * ra)
		bd.n.append(nn)
		bd.c.append(pa[0])
		bd.u.append(pa[1])
		bd.v.append(b + dir * rb)
		bd.n.append(nn)
		bd.c.append(pb[0])
		bd.u.append(pb[1])
	for k in sides:
		var k2 := (k + 1) % sides
		_t(bd, base + k * 2, base + k2 * 2, base + k2 * 2 + 1)
		_t(bd, base + k * 2, base + k2 * 2 + 1, base + k * 2 + 1)
	if not caps:
		return
	for e in 2:
		var c := a if e == 0 else b
		var r := ra if e == 0 else rb
		if r < 0.0005:
			continue
		var nrm := -y if e == 0 else y
		var pp: Array = pa if e == 0 else pb
		var cb := bd.v.size()
		bd.v.append(c)
		bd.n.append(nrm)
		bd.c.append(pp[0])
		bd.u.append(pp[1])
		for k in sides:
			bd.v.append(c + (x * cs[k].x + z * cs[k].y) * r)
			bd.n.append(nrm)
			bd.c.append(pp[0])
			bd.u.append(pp[1])
		for k in sides:
			_t(bd, cb, cb + 1 + k, cb + 1 + (k + 1) % sides)

# Flat quad (two-sided by default): torn cloth, ears, coat tails, fins.
static func qd(p: Node3D, a: Vector3, b: Vector3, c: Vector3, d: Vector3, pa: Array, two := true) -> void:
	var bd := _bd(p)
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-16:
		n = (c - a).cross(d - a)
		if n.length_squared() < 1e-16:
			return
	n = n.normalized()
	for s: float in ([1.0, -1.0] if two else [1.0]):
		var base := bd.v.size()
		for w in [a, b, c, d]:
			bd.v.append(w)
			bd.n.append(n * s)
			bd.c.append(pa[0])
			bd.u.append(pa[1])
		_t(bd, base, base + 1, base + 2)
		_t(bd, base, base + 2, base + 3)

# A chain of capsules through points: cables, intestines, chains, tails.
static func rope(p: Node3D, pts: Array, r0: float, r1: float, pa: Array, sides := 5) -> void:
	for i in pts.size() - 1:
		var t0 := float(i) / (pts.size() - 1)
		var t1 := float(i + 1) / (pts.size() - 1)
		seg(p, pts[i], pts[i + 1], lerpf(r0, r1, t0), lerpf(r0, r1, t1), pa, [], sides)

# Ragged strips hanging off an elliptical hem: torn shirts, trouser legs, loincloths.
static func _strips(p: Node3D, c: Vector3, rx: float, rz: float, n: int, l0: float, l1: float, w: float, pa: Array, rng: RandomNumberGenerator, a0 := 0.0, a1 := TAU) -> void:
	for i in n:
		var th := lerpf(a0, a1, (i + rng.randf_range(0.1, 0.9)) / n)
		var hw := w * rng.randf_range(0.5, 1.0) / maxf(0.05, (rx + rz) * 0.5) * 0.5
		var ln := rng.randf_range(l0, l1)
		var out := rng.randf_range(0.98, 1.1)
		var ta := c + Vector3(cos(th - hw) * rx, 0, sin(th - hw) * rz)
		var tb := c + Vector3(cos(th + hw) * rx, 0, sin(th + hw) * rz)
		var mid := c + Vector3(cos(th) * rx * out, -ln, sin(th) * rz * out)
		var sk := (tb - ta) * rng.randf_range(0.1, 0.35)
		qd(p, ta, tb, mid + sk, mid - sk, pa)

# ================= rig =================
static func _rig(o: Dictionary) -> Dictionary:
	var parts := {"meshes": [], "quad": false, "eyes": []}
	var g: float = o.get("g", 1.0)
	var sw: float = o.get("sw", 1.0)
	var al: float = o.get("arm", 1.0)
	var ll: float = o.get("leg", 1.0)
	var th := 0.435 * ll
	var sn := 0.415 * ll
	var ua := 0.3 * al
	var fa := 0.27 * al
	var hy := th + sn + 0.1
	var root := Node3D.new()
	root.name = "Body"
	parts.root = root
	# the figure is modelled as a unit human and scaled as a whole
	var fig := _pivot(root, Vector3.ZERO, "fig")
	fig.scale = Vector3.ONE * float(o.get("h", 1.0))
	var hips := _pivot(fig, Vector3(0, hy, 0), "hips")
	var torso := _pivot(hips, Vector3(0, 0.05, 0), "torso")
	var spine := _pivot(torso, Vector3(0, 0.25, 0), "spine")
	var head := _pivot(spine, Vector3(0, float(o.get("neck_y", 0.4)), float(o.get("neck_z", -0.01))), "head")
	parts.hips = hips
	parts.hips_y = hy
	parts.torso = torso
	parts.spine = spine
	parts.head = head
	var sx := (0.1 + 0.085 * g) * sw
	for side: float in [-1.0, 1.0]:
		var sfx := "l" if side < 0.0 else "r"
		var arm := _pivot(spine, Vector3(side * sx, 0.3, 0), "arm_" + sfx)
		parts["arm_" + sfx] = arm
		parts["fore_" + sfx] = _pivot(arm, Vector3(0, -ua, 0), "fore")
		var leg := _pivot(hips, Vector3(side * 0.095 * g, -0.02, 0), "leg_" + sfx)
		parts["leg_" + sfx] = leg
		parts["shin_" + sfx] = _pivot(leg, Vector3(0, -th, 0), "shin")
	var hs: float = o.get("head", 1.0)
	parts.m = {"g": g, "sw": sw, "ua": ua, "fa": fa, "th": th, "sn": sn, "sx": sx, "hs": hs, "h": float(o.get("h", 1.0))}
	parts.head_center = Vector3(0, 0.135 * hs, -0.01)
	parts.head_r = 0.17 * hs
	parts.pose = {}
	return parts

# ================= anatomy kit =================
static func _k_torso(parts: Dictionary, sk: Array, o: Dictionary = {}) -> void:
	var m: Dictionary = parts.m
	var g: float = m.g
	var sx: float = m.sx
	var t: Node3D = parts.torso
	var s: Node3D = parts.spine
	var belly: float = o.get("belly", 1.0)
	var chest: float = o.get("chest", 1.0)
	ell(t, Vector3(0, -0.04, 0.005), Vector3(0.15 * g, 0.1, 0.105 * g), sk)
	# the abdomen runs on up under the rib cage, so the waist never pinches like a mannequin's
	seg(t, Vector3(0, -0.01, 0.006), Vector3(0, 0.27, -0.002), 0.13 * g * maxf(belly, 0.82), 0.145 * g * chest, sk, [], 12, 0.74)
	ell(t, Vector3(0, 0.1, -0.004 - 0.05 * maxf(0.0, belly - 1.0) * g), Vector3(0.132 * g * belly, 0.15, 0.098 * g * belly), sk)
	ell(s, Vector3(0, 0.15, -0.005), Vector3(0.165 * g * chest, 0.19, 0.118 * g * chest), sk, Vector3(-0.08, 0, 0), 10, 6)
	ell(s, Vector3(0, 0.287, 0.008), Vector3(sx + 0.012, 0.066, 0.09 * g), sk)
	for side: float in [-1.0, 1.0]:
		seg(s, Vector3(side * (sx - 0.05), 0.305, 0.02), Vector3(side * 0.02, 0.385, 0.004), 0.048, 0.04, sk, [], 6)
		# trapezius sloping off the neck, the blades and lats under the back, the slab of the pectoral
		ell(s, Vector3(side * 0.07 * g, 0.335, 0.03), Vector3(0.075 * g, 0.036, 0.055 * g), sk, Vector3(0, 0, side * 0.42), 7, 4)
		ell(s, Vector3(side * 0.085 * g, 0.17, 0.055 * g * chest), Vector3(0.07 * g, 0.13, 0.055 * g * chest), sk, Vector3(0, 0, side * -0.12), 7, 4)
		ell(s, Vector3(side * 0.066 * g, 0.215, -0.08 * g * chest), Vector3(0.064 * g, 0.05, 0.028 * g * chest), sk, Vector3(0.12, 0, side * 0.12), 7, 4)
	var rb: Array = o.get("rib", sk)
	if o.get("ribs", false):
		# a starved rib cage pressing out through the skin: each rib a flat band following the
		# chest wall, sloping down toward the breastbone and sinking away into the flank
		var crx := 0.165 * g * chest
		var crz := 0.118 * g * chest
		var ths := [0.3, 0.75, 1.2, 1.62]
		for side: float in [-1.0, 1.0]:
			for i in 5:
				var yb := 0.06 + i * 0.038
				var pts := []
				for k in ths.size():
					var th: float = ths[k]
					var y := yb - 0.034 * (1.62 - th) / 1.32
					var f := sqrt(maxf(0.05, 1.0 - pow((y - 0.15) / 0.19, 2.0))) * lerpf(0.995, 0.97, k / 3.0)
					pts.append(Vector3(side * sin(th) * crx * f, y, -0.005 - cos(th) * crz * f))
				for k in 3:
					seg(s, pts[k], pts[k + 1], lerpf(0.0074, 0.0026, k / 3.0), lerpf(0.0074, 0.0026, (k + 1) / 3.0), rb, [], 5, 0.55)
		# the collarbones, sunk in the skin: out from the notch, bowing forward, then rising back to
		# the point of the shoulder
		var shc := Vector3(0, 0.287, 0.008)
		var shr := Vector3(sx + 0.012, 0.066, 0.09 * g)
		for side: float in [-1.0, 1.0]:
			var pts2 := []
			for k in 3:
				var xx := side * lerpf(0.02, sx - 0.03, k / 2.0)
				var yy := lerpf(0.318, 0.336, k / 2.0)
				var zf := minf(_ell_front(shc, shr, xx, yy), _ell_front(Vector3(0, 0.15, -0.005), Vector3(crx, 0.19, crz), xx, yy))
				pts2.append(Vector3(xx, yy, zf + 0.0035 - (0.003 if k == 1 else 0.0)))
			seg(s, pts2[0], pts2[1], 0.0064, 0.006, rb, [], 5, 0.75)
			seg(s, pts2[1], pts2[2], 0.006, 0.0052, rb, [], 5, 0.75)
	if o.get("backbone", false):
		for i in 9:
			var yy := -0.2 + i * 0.062
			var nd: Node3D = s if yy >= 0.0 else t
			ell(nd, Vector3(0, yy if yy >= 0.0 else yy + 0.25, 0.104 * g * (chest if yy >= 0.0 else 1.0) + 0.006), Vector3(0.016, 0.022, 0.018), rb, Vector3.ZERO, 5, 3)
		for side: float in [-1.0, 1.0]:
			ell(s, Vector3(side * 0.085 * g, 0.2, 0.1 * g * chest), Vector3(0.05, 0.07, 0.022), rb, Vector3(0, 0, side * 0.3), 6, 4)

static func _k_arm(parts: Dictionary, side: float, up: Array, lo: Array, o: Dictionary = {}) -> void:
	var m: Dictionary = parts.m
	var ua: float = m.ua
	var fa: float = m.fa
	var r: float = o.get("r", 1.0)
	var rf: float = o.get("rf", r)
	var sfx := "l" if side < 0.0 else "r"
	var arm: Node3D = parts["arm_" + sfx]
	var fore: Node3D = parts["fore_" + sfx]
	# the deltoid capping the shoulder, biceps and triceps swelling the upper third, the limb then
	# thinning to the elbow; the joint itself stays buried in the overlap of the two segments, so a
	# bent arm shows a point of bone behind, not a ball. The forearm swells just below the elbow
	# and runs thin into the wrist.
	var re := maxf(r, rf)
	ell(arm, Vector3(side * 0.008, -0.036, 0), Vector3(0.049, 0.082, 0.05) * r, up, Vector3(0, 0, side * 0.12), 10, 6)
	seg(arm, Vector3(0, -0.03, 0), Vector3(0, -ua + 0.006, 0), 0.04 * r, 0.026 * r, up, [], 10)
	ell(arm, Vector3(0, -ua * 0.46, -0.011 * r), Vector3(0.03, 0.088, 0.028) * r, up, Vector3.ZERO, 8, 5)
	ell(arm, Vector3(side * 0.004, -ua * 0.38, 0.012 * r), Vector3(0.033, 0.105, 0.03) * r, up, Vector3.ZERO, 8, 5)
	ell(fore, Vector3(0, 0.003, 0.013 * re), Vector3(0.013, 0.017, 0.012) * re, lo, Vector3.ZERO, 6, 4)
	if not o.get("stump", false):
		var le: Array = o.get("lo_end", [])
		seg(fore, Vector3(0, 0.012, 0), Vector3(0, -fa, 0), 0.028 * re, 0.0175 * rf, lo, le, 10, 0.8)
		ell(fore, Vector3(side * 0.006, -fa * 0.25, -0.004), Vector3(0.032, 0.09, 0.028) * rf, lo, Vector3.ZERO, 8, 5)

# Fingers hook toward +z, so a hanging hand curls back and a reaching hand claws downward.
# curl > 1 draws the fingers in toward the palm.
static func _k_hand(fore: Node3D, side: float, y0: float, sk: Array, sc := 1.0, tip: Array = [], claw := 0.0, nail: Array = [], curl := 1.0) -> void:
	ell(fore, Vector3(0, y0 - 0.042 * sc, 0.002), Vector3(0.03, 0.044, 0.015) * sc, sk, Vector3.ZERO, 7, 4)
	for i in 4:
		var fx := (-0.0225 + i * 0.015) * sc
		var a := Vector3(fx, y0 - 0.075 * sc, 0.002)
		var k1 := 0.32 * curl
		var k2 := k1 + 0.62 * curl
		var l1 := (0.044 + (0.005 if i == 1 or i == 2 else 0.0)) * sc
		var b := a + Vector3(fx * 0.3, -cos(k1) * l1, sin(k1) * l1)
		var c := b + Vector3(fx * 0.1, -cos(k2) * 0.034 * sc, sin(k2) * 0.034 * sc)
		seg(fore, a, b, 0.0084 * sc, 0.0074 * sc, sk, [], 4)
		seg(fore, b, c, 0.0074 * sc, 0.006 * sc, sk, tip, 4)
		if claw > 0.0:
			cy(fore, c, c + Vector3(0, -0.4, 0.9).normalized() * claw * sc, 0.0065 * sc, 0.0, nail if not nail.is_empty() else tip, 4, false)
	var ta := Vector3(-side * 0.026 * sc, y0 - 0.028 * sc, 0.0)
	var tb := Vector3(-side * 0.048 * sc, y0 - 0.072 * sc, 0.014 * sc)
	seg(fore, ta, tb, 0.0095 * sc, 0.0075 * sc, sk, tip, 4)
	if claw > 0.0:
		cy(fore, tb, tb + Vector3(-side * 0.3, -0.6, 0.7).normalized() * claw * sc, 0.007 * sc, 0.0, nail if not nail.is_empty() else tip, 4, false)

static func _k_leg(parts: Dictionary, side: float, up: Array, lo: Array, o: Dictionary = {}) -> void:
	var m: Dictionary = parts.m
	var th: float = m.th
	var sn: float = m.sn
	var r: float = o.get("r", 1.0)
	var rl: float = o.get("rl", r)
	var sfx := "l" if side < 0.0 else "r"
	var leg: Node3D = parts["leg_" + sfx]
	var shin: Node3D = parts["shin_" + sfx]
	# thigh: full at the hip, running down to a lean knee; the joint is the overlap of thigh and
	# shin with only the kneecap standing proud of it, then a calf high on the shin and a thin ankle
	var rk := maxf(r, rl)
	seg(leg, Vector3(0, -0.01, 0.004), Vector3(0, -th + 0.008, 0), 0.079 * r, 0.043 * r, up, [], 10)
	ell(leg, Vector3(side * 0.006, -0.18, -0.023), Vector3(0.05, 0.15, 0.047) * r, up, Vector3.ZERO, 8, 5)
	ell(leg, Vector3(side * 0.012, -0.055, 0.03), Vector3(0.069, 0.1, 0.068) * r, up, Vector3.ZERO, 8, 5)
	ell(leg, Vector3(-side * 0.022, -0.12, 0.004), Vector3(0.04, 0.13, 0.044) * r, up, Vector3.ZERO, 7, 4)
	ell(shin, Vector3(0, 0.004, -0.032 * rk), Vector3(0.022, 0.026, 0.014) * rk, lo, Vector3.ZERO, 6, 4)
	var le: Array = o.get("lo_end", [])
	seg(shin, Vector3(0, 0.016, 0.002), Vector3(0, -sn, 0.008), 0.04 * rk, 0.021 * rl, lo, le, 10)
	ell(shin, Vector3(0, -0.12, 0.028), Vector3(0.034, 0.1, 0.036) * rl, lo, Vector3.ZERO, 8, 5)

static func _k_foot(shin: Node3D, y0: float, pa: Array, kind := "bare", sole: Array = [], sc := 1.0) -> void:
	if kind == "bare":
		ell(shin, Vector3(0, y0 - 0.066, -0.045 * sc), Vector3(0.04, 0.03, 0.1) * sc, pa, Vector3.ZERO, 8, 4)
		ell(shin, Vector3(0, y0 - 0.05, 0.03), Vector3(0.03, 0.042, 0.036) * sc, pa, Vector3.ZERO, 6, 4)
		for i in 3:
			ell(shin, Vector3((-0.024 + i * 0.024) * sc, y0 - 0.076, -0.135 * sc), Vector3(0.012, 0.012, 0.022) * sc, pa, Vector3.ZERO, 5, 3)
	else:
		seg(shin, Vector3(0, y0 + 0.08, 0.006), Vector3(0, y0 - 0.03, 0.006), 0.041 * sc, 0.045 * sc, pa, [], 7)
		ell(shin, Vector3(0, y0 - 0.058, -0.04 * sc), Vector3(0.05, 0.04, 0.115) * sc, pa, Vector3.ZERO, 8, 4)
		bx(shin, Vector3(0.1, 0.022, 0.25) * sc, Vector3(0, y0 - 0.089, -0.035 * sc), sole if not sole.is_empty() else pa, Vector3.ZERO, 0.006)

# ---- the sculpted head ----
# One shell for the whole head, cast out from a point inside it: cranium, face and the back of
# the skull blended into one smooth form, then carved. A low brow ridge over sunken sockets,
# cheekbones over hollow cheeks, the bridge of the nose and the hole where the rest of it rotted
# away, a shrunken lip over receding gums. The shading is painted into the vertex colours, so the
# sockets stay dark pits at any range; scalp, thinning hair, bald patches and scabs live on it too.
const HEAD_C := Vector3(0, 0.13, 0.0)

static func _smax(a: float, b: float, k: float) -> float:
	var h := maxf(k - absf(a - b), 0.0) / k
	return maxf(a, b) + h * h * k * 0.25

# A smooth cosine bump: 1 at c, falling to 0 at the edge of the ellipsoid (c, r).
static func _bmp(p: Vector3, c: Vector3, r: Vector3) -> float:
	var q := ((p - c) / r).length()
	return 0.0 if q >= 1.0 else 0.5 + 0.5 * cos(PI * q)

static func _head_r(d: Vector3, ells: Array) -> float:
	var r := 0.0
	for e in ells:
		var rr: Vector3 = e[1]
		var p: Vector3 = (HEAD_C - (e[0] as Vector3)) / rr
		var q := d / rr
		var a := q.dot(q)
		var b := p.dot(q)
		var disc := b * b - a * (p.dot(p) - 1.0)
		if disc > 0.0:
			r = _smax(r, (-b + sqrt(disc)) / a, 0.014)
	return r

# The head surface along direction d (unit-head space): [position, colour + roughness, uv].
static func _head_eval(d: Vector3, H: Dictionary) -> Array:
	var b := HEAD_C + d * _head_r(d, H.ells)
	var x := b.x
	var y := b.y
	var skin: Color = H.skin
	var col := skin
	var rough: float = H.rough
	var rot := 1.0
	var disp := 0.0
	var front := smoothstep(-0.02, -0.066, b.z)
	var ey: float = H.ey
	var lid_s: float = H.lid
	for s: float in [-1.0, 1.0]:
		# the socket: an oval pit tipped down at its outer corner, shadow painted in from a bruised
		# rim to near black, and a slack lid sagging half over one eye
		var ex := x - s * 0.031
		var dy := y - ey
		var tc := cos(s * 0.2)
		var ts := sin(s * 0.2)
		var rx := (ex * tc + dy * ts) / (0.0185 * float(H.sock_k))
		var ry := (dy * tc - ex * ts) / (0.0135 * float(H.sock_k))
		var q := sqrt(rx * rx + ry * ry)
		var sb := (0.5 + 0.5 * cos(PI * q) if q < 1.0 else 0.0) * front
		if sb > 0.0:
			var lid := smoothstep(-0.3, 0.2, ry) if s == lid_s else 0.0
			disp -= float(H.eye_d) * sb * (1.0 - 0.72 * lid)
			var shade := sb * (1.0 - 0.9 * lid)
			col = col.lerp(H.sock, smoothstep(float(H.sock_a), 0.42 + float(H.sock_a), shade))
			col = col.lerp(H.pit, smoothstep(0.42 + float(H.sock_a), 0.88 + float(H.sock_a) * 0.3, shade))
			if lid > 0.0:
				col = col.lerp(skin.lerp(H.sock, 0.4), lid * smoothstep(0.0, 0.3, sb))
				col = col.lerp(H.pit, clampf(1.0 - absf(ry + 0.1) / 0.11, 0.0, 1.0) * sb * 0.85)
			rough = lerpf(rough, 0.42, sb)
			rot *= 1.0 - sb
		var ring := smoothstep(1.75, 1.0, q) * (1.0 - sb) * front
		col = col.lerp(col * (H.bruise as Color), ring * 0.6)
		# a low brow ridge, cheekbones standing out over hollow cheeks, sunken temples
		var bw := _bmp(b, Vector3(s * 0.029, ey + 0.017, -0.085), Vector3(0.028 * float(H.brow_w), 0.0095 * float(H.brow_w), 0.03))
		disp += float(H.brow) * bw
		col = col.lerp(col * 1.07, bw)
		var cb := _bmp(b, Vector3(s * 0.048, 0.12, -0.07), Vector3(0.02, 0.011, 0.03))
		disp += 0.0058 * cb
		col = col.lerp(col * 1.06, cb)
		var hol := _bmp(b, Vector3(s * 0.044, 0.096, -0.066), Vector3(0.018, 0.016, 0.032))
		disp -= float(H.hollow) * hol
		col = col.lerp(col * 0.62, hol * 0.85)
		var tem := _bmp(b, Vector3(s * 0.072, 0.15, -0.028), Vector3(0.014, 0.024, 0.032))
		disp -= 0.006 * tem
		col = col.lerp(col * 0.75, tem)
	# the forehead slopes back off the brow instead of doming up like a child's, the skull narrows
	# at the temples, and the bone of the cheek runs back toward the ear
	disp -= float(H.slope) * _bmp(b, Vector3(0, 0.205, -0.075), Vector3(0.065, 0.035, 0.04))
	for s3: float in [-1.0, 1.0]:
		disp -= 0.004 * _bmp(b, Vector3(s3 * 0.074, 0.178, -0.01), Vector3(0.02, 0.035, 0.05))
		var zy := _bmp(b, Vector3(s3 * 0.064, 0.118, -0.035), Vector3(0.012, 0.007, 0.03))
		disp += 0.0035 * zy
		col = col.lerp(col * 1.05, zy)
		var ja := _bmp(b, Vector3(s3 * 0.058, 0.097, -0.03), Vector3(0.014, 0.014, 0.03))
		disp -= 0.004 * ja
		col = col.lerp(col * 0.7, ja * 0.7)
	match String(H.nose):
		"hole":
			# the nose rotted off: a ridge of bone, and below it a ragged black cavity
			disp += 0.005 * _bmp(b, Vector3(0, ey - 0.002, -0.095), Vector3(0.0075, 0.018, 0.03))
			var cav := maxf(_bmp(b, Vector3(-0.005, 0.113, -0.1), Vector3(0.0075, 0.012, 0.03)), _bmp(b, Vector3(0.005, 0.113, -0.1), Vector3(0.0075, 0.012, 0.03)))
			disp -= 0.013 * cav
			col = col.lerp(H.gore, smoothstep(0.0, 0.22, cav) * 0.7)
			col = col.lerp(H.pit, smoothstep(0.22, 0.6, cav))
			rot *= 1.0 - cav
		"stub":
			# what is left of it: swollen, the tip gone dark, the nostrils open
			disp += 0.011 * _bmp(b, Vector3(0, 0.126, -0.1), Vector3(0.0095, 0.022, 0.03))
			var tip := _bmp(b, Vector3(0, 0.111, -0.105), Vector3(0.011, 0.0085, 0.03))
			disp += 0.005 * tip
			col = col.lerp(col * Color(0.78, 0.6, 0.6), tip * 0.8)
			for s2: float in [-1.0, 1.0]:
				var ns := _bmp(b, Vector3(s2 * 0.0056, 0.106, -0.105), Vector3(0.0038, 0.003, 0.03))
				disp -= 0.004 * ns
				col = col.lerp(H.pit, ns)
	# a thin shrunken lip, drawn back further on one side, the gums showing under it, and the mouth
	# curling in behind them
	var snarl: float = H.snarl
	var mx := smoothstep(0.031, 0.02, absf(x))
	var lb := _bmp(b, Vector3(0, 0.0925, -0.1), Vector3(0.028, 0.0065, 0.03))
	disp += 0.002 * lb
	col = col.lerp(H.lip, smoothstep(0.08, 0.5, lb))
	var my := 0.0895 + 0.004 * snarl * smoothstep(0.0, 0.025, x * signf(snarl + 0.0001))
	var mo := smoothstep(my, my - 0.006, y) * front * mx
	disp -= 0.012 * mo
	col = col.lerp(H.gum, smoothstep(0.0, 0.22, mo) * (1.0 - smoothstep(0.35, 0.6, mo)))
	col = col.lerp(H.mouth, smoothstep(0.35, 0.6, mo))
	rough = lerpf(rough, 0.45, smoothstep(0.0, 0.3, mo))
	rot *= 1.0 - smoothstep(0.0, 0.2, mo)
	for torn: float in H.tears:
		# a cheek torn open back toward the hinge: raw meat round the molars
		var tr := _bmp(b, Vector3(torn * 0.045, 0.093, -0.074), Vector3(0.022, 0.017, 0.035))
		disp -= 0.007 * tr
		col = col.lerp(C_FLESH, smoothstep(0.04, 0.22, tr))
		col = col.lerp(H.gore, smoothstep(0.22, 0.5, tr))
		col = col.lerp(H.pit, smoothstep(0.7, 0.95, tr) * 0.6)
		rough = lerpf(rough, 0.38, smoothstep(0.1, 0.4, tr))
		rot *= 1.0 - smoothstep(0.04, 0.3, tr)
	for sp in H.spots:
		# rot: bruising, green-grey blotches, the odd weeping sore
		var w := _bmp(b, sp[0], Vector3(sp[1], sp[1], 0.03))
		if w <= 0.0:
			continue
		match int(sp[2]):
			0: col = col.lerp(col * Color(0.66, 0.53, 0.56), w * 0.85)
			1: col = col.lerp(col * Color(0.72, 0.78, 0.62), w * 0.85)
			2:
				disp -= 0.0015 * w
				col = col.lerp(H.gore, smoothstep(0.2, 0.6, w))
				col = col.lerp(H.pit, smoothstep(0.75, 1.0, w) * 0.7)
				rough = lerpf(rough, 0.35, w)
				rot *= 1.0 - w
			_:
				# skin torn away: the meat under it showing, a ragged pale edge round it
				disp -= 0.0022 * smoothstep(0.3, 0.7, w)
				col = col.lerp(skin.lightened(0.12), smoothstep(0.05, 0.2, w) * (1.0 - smoothstep(0.25, 0.4, w)))
				col = col.lerp(C_FLESH, smoothstep(0.3, 0.55, w))
				col = col.lerp(H.gore, smoothstep(0.6, 0.9, w))
				rough = lerpf(rough, 0.4, smoothstep(0.3, 0.6, w))
				rot *= 1.0 - smoothstep(0.2, 0.5, w)
	var bl: float = H.blood
	if bl > 0.0:
		# what it has been eating, dried round the mouth and down from one corner
		var sm := _bmp(b, Vector3(H.bx, 0.09, -0.1), Vector3(0.038, 0.024, 0.045))
		sm = maxf(sm, _bmp(b, Vector3(H.bx + 0.024 * signf(H.bx + 0.001), 0.075, -0.09), Vector3(0.012, 0.03, 0.045)))
		sm = clampf(sm * (0.7 + 0.55 * sin(x * 410.0 + y * 260.0 + float(H.seed))), 0.0, 1.0) * (1.0 - mo)
		col = col.lerp(H.blood_c, sm * bl)
		rough = lerpf(rough, 0.6, sm * bl)
	var dent_w := 0.0
	var crown := smoothstep(0.14, 0.2, y) * float(H.knock)
	if crown > 0.0:
		# a skull that has been knocked about: low swellings and flats so the dome never reads as a ball
		var sd: float = H.seed
		disp += 0.0042 * crown * sin(d.x * 7.0 + sd) * sin(d.z * 6.0 - sd * 1.3 + d.y * 4.0)
		disp += 0.0022 * crown * sin(d.x * 17.0 - sd * 2.0) * sin(d.y * 13.0 + d.z * 11.0 + sd)
	for dn in H.dents:
		var dc: Vector3 = dn[0]
		var w3 := _bmp(b, dc, dn[1])
		if w3 <= 0.0:
			continue
		if int(dn[2]) == 0:
			# caved in: the scalp split and peeled back off a pale, cracked plate of bone
			dent_w = maxf(dent_w, w3)
			disp -= 0.008 * smoothstep(0.0, 0.75, w3) - 0.0016 * smoothstep(0.05, 0.25, w3) * (1.0 - smoothstep(0.3, 0.5, w3))
			col = col.lerp(C_FLESH, smoothstep(0.08, 0.22, w3))
			col = col.lerp(H.gore, smoothstep(0.22, 0.4, w3))
			col = col.lerp(C_BONE.darkened(0.3), smoothstep(0.45, 0.62, w3))
			var crack := 1.0 - smoothstep(0.0, 0.2, absf(sin((b.x - dc.x) * 240.0 + (b.y - dc.y) * 90.0 + (b.z - dc.z) * 170.0)))
			col = col.lerp(H.pit, crack * smoothstep(0.5, 0.8, w3) * 0.85)
			rough = lerpf(rough, 0.5, w3)
			rot *= 1.0 - smoothstep(0.1, 0.4, w3)
		else:
			# a swelling under the scalp, bruised dark and tight
			disp += 0.006 * w3
			col = col.lerp(col * (H.bruise as Color) * 0.78, smoothstep(0.0, 0.6, w3) * 0.8)
			rough = lerpf(rough, 0.55, w3)
	var hair_c = H.hair
	if hair_c != null:
		# hair from a ragged, receding line back over the scalp, torn out down to raw scalp in patches
		var az := absf(atan2(b.x, -b.z))
		var sgn := atan2(b.x, -b.z)
		var hl := 0.192 - 0.105 * smoothstep(0.55, 2.4, az) + 0.008 * sin(sgn * 9.0 + float(H.seed)) + 0.005 * sin(sgn * 23.0 - float(H.seed))
		var hw := smoothstep(hl - 0.004, hl + 0.012, y) * (1.0 - smoothstep(0.08, 0.35, dent_w))
		for bp in H.bald:
			var w2 := _bmp(b, bp[0], bp[1])
			hw *= 1.0 - smoothstep(0.15, 0.55, w2)
			if bp[2] and w2 > 0.0:
				disp += 0.0018 * smoothstep(0.3, 0.8, w2)
				col = col.lerp(H.scab, smoothstep(0.35, 0.75, w2))
				rough = lerpf(rough, 0.55, w2)
		if int(H.hair_style) == 1:
			hw *= smoothstep(0.32, 0.55, 0.5 + 0.5 * sin(sgn * 7.0 + y * 90.0 + float(H.seed)) * cos(sgn * 3.0 - y * 41.0))
		if hw > 0.0:
			# lank and greasy, darker at the roots, lying in clumps
			var sd2 := float(H.seed) * 3.0
			var clump := 0.5 + 0.5 * sin(b.x * 97.0 + b.y * 41.0 + sd2) * sin(b.z * 83.0 - b.y * 57.0 + sd2 * 0.7)
			disp += (0.0022 + 0.0016 * clump) * hw
			var hc: Color = (hair_c as Color).darkened(0.2 * (1.0 - clump))
			col = col.lerp(hc, smoothstep(0.15, 0.7, hw))
			col = col.lerp(skin.darkened(0.2), (1.0 - smoothstep(0.15, 0.4, clump)) * 0.2 * hw)
			rough = lerpf(rough, 0.75, smoothstep(0.6, 0.9, hw))
			rot *= 1.0 - hw
	var pos := b + d * disp
	return [pos, Color(col.r, col.g, col.b, rough), Vector2(-rot * float(H.rotk), 0.0)]

static func _k_head(parts: Dictionary, H: Dictionary) -> void:
	var hs: float = parts.m.hs
	var bd := _bd(parts.head)
	var nu := 38
	var nv := 30
	var pts := []
	for j in nv:
		var w := 2.0 * j / (nv - 1) - 1.0
		var phi := clampf(PI * 0.5 + PI * 0.5 * (0.45 * w + 0.55 * w * w * w), 0.0, PI)
		for i in nu:
			var s := 2.0 * i / nu - 1.0
			var th := PI * (0.4 * s + 0.6 * s * s * s)
			pts.append(_head_eval(Vector3(sin(phi) * sin(th), cos(phi), -sin(phi) * cos(th)), H))
	var base := bd.v.size()
	for j in nv:
		for i in nu:
			var e: Array = pts[j * nu + i]
			var p: Vector3 = e[0]
			var du: Vector3 = (pts[j * nu + (i + 1) % nu][0] as Vector3) - (pts[j * nu + (i + nu - 1) % nu][0] as Vector3)
			var dv: Vector3 = (pts[mini(j + 1, nv - 1) * nu + i][0] as Vector3) - (pts[maxi(j - 1, 0) * nu + i][0] as Vector3)
			var nrm := du.cross(dv)
			var out := p - HEAD_C
			if nrm.length_squared() < 1e-14:
				nrm = out
			nrm = nrm.normalized()
			if nrm.dot(out) < 0.0:
				nrm = -nrm
			bd.v.append(p * hs)
			bd.n.append(nrm)
			bd.c.append(e[1])
			bd.u.append(e[2])
	for j in nv - 1:
		for i in nu:
			var i2 := (i + 1) % nu
			_t(bd, base + j * nu + i, base + j * nu + i2, base + (j + 1) * nu + i2)
			_t(bd, base + j * nu + i, base + (j + 1) * nu + i2, base + (j + 1) * nu + i)

static func _c3(pa: Array) -> Color:
	var c: Color = pa[0]
	return Color(c.r, c.g, c.b, 1.0)

# A teeth row along an arch: small, stained, uneven, some gone, most rotted dark. Never a clean row.
static func _k_teeth(p: Node3D, n: int, c: Vector3, r: float, up: bool, a0: float, tooth: Array, hs: float, seed: float, gap: int, fang := 0.0) -> void:
	var tc: Color = tooth[0]
	var t2 := [Color(tc.r * 0.62, tc.g * 0.54, tc.b * 0.42, 0.65), tooth[1]]
	var t3 := [Color(tc.r * 0.3, tc.g * 0.24, tc.b * 0.18, 0.7), tooth[1]]
	for i in n:
		var h := absf(sin((i + 1) * 12.9898 + seed * 4.1)) * 43758.5453
		h -= floorf(h)
		if i == gap or (fang <= 0.0 and h < 0.22):
			continue
		var a := (float(i) / maxf(1.0, n - 1.0) - 0.5) * 2.0 * a0 + (h - 0.5) * 0.06
		var tl := 0.0042 + 0.0042 * h
		var tp: Array = tooth if h > 0.68 else (t2 if h > 0.4 else t3)
		var at := c + Vector3(sin(a) * r, 0, -cos(a) * r)
		if fang > 0.0 and (i == 2 or i == n - 3):
			cy(p, at * hs, (at + Vector3(0, -fang if not up else fang, -0.002)) * hs, 0.0042 * hs, 0.0, tooth, 5, false)
			continue
		var ctr := at + Vector3(0, (tl * 0.5) if up else (-tl * 0.5), 0)
		bx(p, Vector3(0.0031 + 0.0013 * h, tl, 0.0036) * hs, ctr * hs, tp, Vector3((h - 0.5) * 0.5, -a, (h - 0.5) * 0.7))

# A dead face on the sculpted head shell, then teeth, gums and a hinged jaw.
static func _k_skull(parts: Dictionary, sk: Array, o: Dictionary = {}) -> void:
	var m: Dictionary = parts.m
	var hs: float = m.hs
	var head: Node3D = parts.head
	var rng: RandomNumberGenerator = o.get("rng", null)
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.seed = 11
	var dark: Array = o.get("dark", P(C_DARK, 0.95))
	var tooth: Array = o.get("tooth", P(C_TOOTH, 0.55))
	var nk: float = o.get("neck", 1.0)
	var jl: float = o.get("jaw_len", 1.0)
	var ear: float = o.get("ears", 1.0)
	var sock: Array = o.get("sock", dark)
	var lip: Array = o.get("lip", sock)
	var gum: Array = o.get("gum", P(Color(0.15, 0.058, 0.05), 0.45))
	var gore: Array = o.get("gore", P(C_GORE, 0.42))
	var rotting: bool = o.get("rotting", true)
	seg(head, Vector3(0, -0.05, 0.014), Vector3(0, 0.07 * hs, 0.006), 0.047 * nk, 0.041 * nk, sk, [], 9)
	for side: float in [-1.0, 1.0]:
		# the cords of the neck standing out under the skin, running up behind the jaw
		seg(head, Vector3(side * 0.02 * nk, -0.045, -0.026 * nk), Vector3(side * 0.034 * nk, 0.055 * hs, -0.004), 0.0072 * nk, 0.0062 * nk, sk, [], 6)
	var nt: int = o.get("teeth", 7)
	var gap: int = o.get("gap", -1)
	var tears := []
	if rotting and nt > 0 and rng.randf() < float(o.get("tear", 0.6)):
		tears.append(-1.0 if rng.randf() < 0.5 else 1.0)
		if o.get("tear_both", false):
			tears.append(-float(tears[0]))
	var skc: Color = sk[0]
	var spots := []
	if rotting:
		for i in rng.randi_range(3, 6):
			var a := rng.randf_range(-1.2, 1.2)
			var yy := rng.randf_range(0.1, 0.21)
			spots.append([HEAD_C + Vector3(sin(a), (yy - HEAD_C.y) / 0.09, -cos(a)).normalized() * 0.095, rng.randf_range(0.007, 0.02), rng.randi() % 4])
	var hair = o.get("hair", null)
	var bald := []
	if hair != null:
		for i in rng.randi_range(2, 4) if rotting else rng.randi_range(1, 3):
			var a2 := rng.randf_range(-2.6, 2.6)
			var yb := rng.randf_range(0.17, 0.235)
			var cc := HEAD_C + Vector3(sin(a2), (yb - HEAD_C.y) / 0.09, -cos(a2) * 1.05).normalized() * 0.108
			bald.append([cc, Vector3.ONE * rng.randf_range(0.022, 0.04), rng.randf() < (0.85 if rotting else 0.6)])
	for i in int(o.get("splits", 0)):
		# frozen skin split open down to the dark meat under it
		var a4 := rng.randf_range(-1.0, 1.0)
		spots.append([HEAD_C + Vector3(sin(a4), rng.randf_range(-0.3, 0.6), -cos(a4)).normalized() * 0.095, rng.randf_range(0.006, 0.012), 3])
	if rotting and hair == null and rng.randf() < 0.5:
		# the scalp split open
		spots.append([HEAD_C + Vector3(rng.randf_range(-0.3, 0.3), 0.85, rng.randf_range(-0.2, 0.5)).normalized() * 0.104, rng.randf_range(0.018, 0.028), 2])
	# the undead get a lower, narrower vault (the head stops reading as a baby's or a doll's), a longer
	# hollow face under it and a knocked-about, dented skull
	var ells: Array = o.get("ells", [[Vector3(0, 0.146, 0.026), Vector3(0.069, 0.075, 0.089)], [Vector3(0, 0.1, -0.044), Vector3(0.057, 0.064, 0.057)], [Vector3(0, 0.133, 0.045), Vector3(0.063, 0.066, 0.07)]] if rotting else
		[[Vector3(0, 0.15, 0.024), Vector3(0.074, 0.083, 0.092)], [Vector3(0, 0.104, -0.044), Vector3(0.061, 0.06, 0.057)], [Vector3(0, 0.135, 0.045), Vector3(0.066, 0.07, 0.072)]])
	var dents := []
	if rotting:
		var dside := -1.0 if rng.randf() < 0.5 else 1.0
		if rng.randf() < float(o.get("dent", 0.75)):
			# the skull stove in on one side, bone showing through the split scalp
			var a5 := dside * rng.randf_range(0.7, 2.0)
			var dir5 := Vector3(sin(a5), rng.randf_range(0.45, 0.85), -cos(a5)).normalized()
			var r5 := rng.randf_range(0.02, 0.03)
			dents.append([HEAD_C + dir5 * _head_r(dir5, ells), Vector3(r5, r5 * rng.randf_range(0.75, 1.0), r5), 0])
		for i in rng.randi_range(1, 2):
			var a6 := -dside * rng.randf_range(0.3, 2.4)
			var dir6 := Vector3(sin(a6), rng.randf_range(0.3, 0.9), -cos(a6)).normalized()
			var r6 := rng.randf_range(0.016, 0.026)
			dents.append([HEAD_C + dir6 * _head_r(dir6, ells), Vector3.ONE * r6, 1])
	var zk := 1.0 if rotting else 0.0
	if rotting and hair == null:
		# a bare scalp shows everything: sores and flayed patches over the crown
		for i in rng.randi_range(2, 3):
			var a7 := rng.randf_range(-2.4, 2.4)
			var dir7 := Vector3(sin(a7), rng.randf_range(0.5, 1.1), -cos(a7)).normalized()
			spots.append([HEAD_C + dir7 * _head_r(dir7, ells), rng.randf_range(0.012, 0.022), 2 + rng.randi() % 2])
	var H := {"ells": ells, "dents": dents, "knock": zk * (1.4 if hair == null else 1.0), "sock_k": 1.0 - 0.13 * zk, "sock_a": 0.2 * zk, "brow_w": 1.0 + 0.25 * zk, "slope": 0.005 + 0.004 * zk,
		"skin": Color(skc.r, skc.g, skc.b), "rough": skc.a, "rotk": maxf(0.0, -(sk[1] as Vector2).x),
		"sock": _c3(sock), "pit": _c3(dark), "bruise": o.get("bruise", Color(0.8, 0.66, 0.72)), "lip": _c3(lip), "gum": _c3(gum),
		"mouth": _c3(dark), "gore": _c3(gore), "blood_c": C_BLOOD, "scab": Color(0.15, 0.07, 0.05),
		"ey": 0.1425, "eye_d": float(o.get("eye_d", 0.012)) + 0.003 + 0.003 * zk, "brow": float(o.get("brow", 0.0042)) + 0.0013 + 0.0035 * zk, "hollow": float(o.get("hollow", 0.006)) + 0.002 + 0.004 * zk,
		"snarl": (rng.randf_range(0.4, 1.0) * (-1.0 if rng.randf() < 0.5 else 1.0)) if rotting else 0.0,
		"lid": float(o.get("lid", 0.0)), "nose": String(o.get("nose", "hole")), "tears": tears,
		"blood": float(o.get("blood", rng.randf_range(0.5, 1.0) if (rotting and rng.randf() < 0.75) else 0.0)),
		"bx": rng.randf_range(-0.012, 0.012), "spots": spots, "hair": hair, "hair_style": int(o.get("hair_style", 1)), "bald": bald, "seed": rng.randf() * 10.0}
	_k_head(parts, H)
	parts.shell = true
	# what is left of the eyes, deep in the pits: dull and dark, or clouded milky and blind
	var eye_c := []
	var blind: float = o.get("blind", 0.0)
	for side: float in [-1.0, 1.0]:
		var dir := (Vector3(side * 0.031, 0.1425, -0.09) - HEAD_C).normalized()
		var bot: Vector3 = _head_eval(dir, H)[0]
		var er := 0.0086
		var sink := 0.0038
		if o.get("eyeballs", true):
			var ep: Array = P(Color(0.33, 0.34, 0.31), 0.55) if side == blind else o.get("eyeball", P(Color(0.2, 0.18, 0.13), 0.6))
			ell(head, (bot - dir * sink) * hs, Vector3.ONE * er * hs, ep, Vector3.ZERO, 8, 5)
		eye_c.append(bot + dir * (er - sink + 0.0004))
	parts.eye_c = eye_c
	parts.blind = blind
	if ear > 0.0:
		for side: float in [-1.0, 1.0]:
			if rotting and rng.randf() < float(o.get("ear_loss", 0.4)):
				# torn off: a ragged stump
				ell(head, Vector3(side * 0.074, 0.13, 0.012) * hs, Vector3(0.006, 0.011, 0.009) * hs, P(C_GORE.darkened(0.35), 0.45), Vector3.ZERO, 5, 3, 0.3)
				ell(head, Vector3(side * 0.0775, 0.13, 0.012) * hs, Vector3(0.0025, 0.004, 0.0035) * hs, dark, Vector3.ZERO, 5, 3)
			else:
				ell(head, Vector3(side * 0.081, 0.132, 0.012) * hs, Vector3(0.0075, 0.022 * ear, 0.014 * ear) * hs, sk, Vector3(0, 0, side * 0.12), 6, 4)
				ell(head, Vector3(side * 0.0855, 0.13, 0.008) * hs, Vector3(0.003, 0.012 * ear, 0.007 * ear) * hs, sock, Vector3(0, 0, side * 0.12), 5, 3)
	var fang: float = o.get("fang", 0.0)
	var tseed := float(gap) * 1.7 + jl * 3.1 + rng.randf() * 5.0
	# the inside of the mouth, the gum line, and the teeth hanging from it
	ell(head, Vector3(0, 0.082, -0.062) * hs, Vector3(0.03, 0.01, 0.03) * hs, dark, Vector3.ZERO, 8, 4)
	if nt > 0:
		ell(head, Vector3(0, 0.0902, -0.0626) * hs, Vector3(0.0336, 0.004, 0.0336) * hs, gum, Vector3.ZERO, 12, 4)
		_k_teeth(head, nt + 1, Vector3(0, 0.0875, -0.0626), 0.0335, false, 0.62, tooth, hs, tseed, gap, fang)
	for ts: float in tears:
		# through the tear: back teeth in their raw gum, strings of muscle still hanging on
		for i in 3:
			var a := ts * (0.72 + i * 0.15)
			var at := Vector3(sin(a) * 0.0325, 0.0858, -0.0626 - cos(a) * 0.0325)
			bx(head, Vector3(0.0042, 0.0055, 0.005) * hs, at * hs, [Color(0.2, 0.17, 0.12, 0.6), Vector2.ZERO], Vector3(0, -a, 0))
		ell(head, Vector3(ts * 0.028, 0.0905, -0.084) * hs, Vector3(0.008, 0.004, 0.012) * hs, gum, Vector3(0, ts * 0.6, 0), 6, 3)
		for i in 2:
			seg(head, Vector3(ts * (0.036 + i * 0.007), 0.099, -0.077 + i * 0.008) * hs, Vector3(ts * (0.034 + i * 0.008), 0.084, -0.076 + i * 0.009) * hs, 0.0018 * hs, 0.0013 * hs, gore, [], 4)
	var jaw: Node3D = head
	var jo := Vector3(0, 0.094, 0.0) * hs
	if o.get("jaw", true):
		jaw = _pivot(head, jo, "jaw")
		jo = Vector3.ZERO
		parts.jaw = jaw
	# the lower face, one bowl hung off the hinge; cheek flesh rises from it into the face so an
	# open mouth never shows a slot down the side of the head
	_k_jaw_shell(jaw, jo, hs, jl, sk, _c3(lip), float(H.blood), float(H.bx), tears)
	for side: float in [-1.0, 1.0]:
		if not tears.has(side):
			ell(jaw, jo + Vector3(side * 0.043, 0.0, -0.03 * jl) * hs, Vector3(0.009, 0.024, 0.026 * jl) * hs, sk, Vector3.ZERO, 7, 4)
	ell(jaw, jo + Vector3(0, -0.019, -0.043 * jl) * hs, Vector3(0.027, 0.0075, 0.031 * jl) * hs, P(Color(0.13, 0.055, 0.06), 0.4), Vector3.ZERO, 8, 4)
	if nt > 0:
		ell(jaw, jo + Vector3(0, -0.0222, -0.05 * jl) * hs, Vector3(0.0302, 0.0042, 0.0302 * jl) * hs, gum, Vector3.ZERO, 12, 4)
		_k_teeth(jaw, nt, jo / hs + Vector3(0, -0.0236, -0.05 * jl), 0.0285, true, 0.56, tooth, hs, tseed + 3.3, gap + 2, fang * 0.6)

# The lower face as one bowl hung off the hinge: the chin, the body of the jaw and its angles rising
# back to the hinge, the lower lip along the rim, blood dried down the chin, shadow under the jaw.
static func _k_jaw_shell(jaw: Node3D, jo: Vector3, hs: float, jl: float, sk: Array, lip: Color, blood: float, bxp: float, tears: Array) -> void:
	var bd := _bd(jaw)
	var skc: Color = sk[0]
	var skin := Color(skc.r, skc.g, skc.b)
	var rotk := maxf(0.0, -(sk[1] as Vector2).x)
	var nt := 17
	var ne := 7
	var pts := []
	for j in ne:
		var e := PI * 0.5 * j / (ne - 1)
		for i in nt:
			var th := lerpf(-1.95, 1.95, float(i) / (nt - 1))
			var at := absf(th)
			var yr := -0.026 + 0.027 * smoothstep(0.9, 1.9, at)
			var ry := 0.03 + 0.008 * smoothstep(1.0, 1.9, at)
			var rx := 0.054 * (0.76 + 0.24 * smoothstep(0.3, 1.5, at))
			var p := Vector3(sin(th) * rx * cos(e), yr - sin(e) * ry, -0.035 * jl - cos(th) * 0.05 * jl * cos(e))
			p.z -= 0.007 * smoothstep(0.5, 0.0, at) * sin(e * 2.0)
			var col := skin
			var rgh := skc.a
			var rt := 1.0
			col = col.lerp(lip, smoothstep(0.28, 0.06, e) * smoothstep(0.8, 0.45, at))
			if blood > 0.0:
				var bm := clampf((1.0 - absf(sin(th) * rx - bxp) / 0.024) * smoothstep(0.05, 0.4, e) * smoothstep(1.35, 0.7, e), 0.0, 1.0)
				bm *= 0.75 + 0.35 * sin(th * 23.0 + e * 11.0)
				col = col.lerp(C_BLOOD, clampf(bm, 0.0, 1.0) * blood * 0.92)
				rgh = lerpf(rgh, 0.62, clampf(bm, 0.0, 1.0) * blood)
			col = col.lerp(col * 0.74, smoothstep(0.9, 1.5, e))
			for ts: float in tears:
				var tw := smoothstep(0.5, 0.9, th * ts) * smoothstep(0.55, 0.1, e)
				col = col.lerp(C_GORE, tw)
				rt *= 1.0 - tw
			pts.append([p, Color(col.r, col.g, col.b, rgh), Vector2(-rt * rotk, 0.0)])
	var base := bd.v.size()
	var ctr := Vector3(0, -0.012, -0.03 * jl)
	for j in ne:
		for i in nt:
			var e2: Array = pts[j * nt + i]
			var p2: Vector3 = e2[0]
			var du: Vector3 = (pts[j * nt + mini(i + 1, nt - 1)][0] as Vector3) - (pts[j * nt + maxi(i - 1, 0)][0] as Vector3)
			var dv: Vector3 = (pts[mini(j + 1, ne - 1) * nt + i][0] as Vector3) - (pts[maxi(j - 1, 0) * nt + i][0] as Vector3)
			var nrm := du.cross(dv)
			var out := p2 - ctr
			nrm = nrm.normalized() if nrm.length_squared() > 1e-14 else out.normalized()
			if nrm.dot(out) < 0.0:
				nrm = -nrm
			bd.v.append(jo + p2 * hs)
			bd.n.append(nrm)
			bd.c.append(e2[1])
			bd.u.append(e2[2])
	for j in ne - 1:
		for i in nt - 1:
			_t(bd, base + j * nt + i, base + j * nt + i + 1, base + (j + 1) * nt + i + 1)
			_t(bd, base + j * nt + i, base + (j + 1) * nt + i + 1, base + (j + 1) * nt + i)

# Small dim glints set back in the sockets. One mesh so the game can swap its material.
# `dead` = -1/1 clouds that side's eye over: a milky blind eye with no light in it.
# Small dim glints set back in the sockets. One mesh so the game can swap its material; on a
# sculpted head they sit on the eyeballs it made, and a blind eye gets no glint at all.
static func _k_eyes(parts: Dictionary, col: Color, energy: float, r := 0.0021, spread := 0.031, y := 0.1408, z := -0.0862, split := false, dead := 0.0) -> void:
	var m: Dictionary = parts.m
	var hs: float = m.hs
	var head: Node3D = parts.head
	var pa := P(col, 0.3, energy)
	var milk := P(Color(0.5, 0.51, 0.46), 0.25)
	if not parts.has("glints"):
		parts.glints = []
	var ec: Array = parts.get("eye_c", [])
	var on_shell := ec.size() == 2 and y == 0.1408
	if on_shell:
		r *= 0.8
		dead = float(parts.get("blind", dead))
	if split:
		for side: float in [-1.0, 1.0]:
			var at: Vector3 = (ec[0 if side < 0.0 else 1] as Vector3) if on_shell else Vector3(side * spread, y, z)
			var e1 := _mnode(head, at * hs, "eye")
			ell(e1, Vector3.ZERO, Vector3.ONE * r * hs, pa, Vector3.ZERO, 6, 4)
			e1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parts.eyes.append(e1)
			parts.glints.append(e1)
		return
	var mid: Vector3 = ((ec[0] as Vector3) + (ec[1] as Vector3)) * 0.5 if on_shell else Vector3(0, y, z)
	var e := _mnode(head, mid * hs, "eyes")
	parts.glints.append(e)
	for side: float in [-1.0, 1.0]:
		var off: Vector3 = ((ec[0 if side < 0.0 else 1] as Vector3) - mid) if on_shell else Vector3(side * spread, 0, 0)
		if side == dead:
			if not on_shell:
				ell(e, (off + Vector3(0, 0, 0.0028)) * hs, Vector3(0.0072, 0.006, 0.003) * hs, milk, Vector3.ZERO, 6, 4)
		else:
			ell(e, off * hs, Vector3.ONE * r * hs, pa, Vector3.ZERO, 6, 4)
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parts.eyes.append(e)

static func _k_hair(parts: Dictionary, rng: RandomNumberGenerator, col: Color, style: int, gore: Array = []) -> void:
	var m: Dictionary = parts.m
	var hs: float = m.hs
	var head: Node3D = parts.head
	var hp := P(col, 1.0)
	var shell: bool = parts.get("shell", false)
	match style:
		0:
			# bald, scalp split open (a sculpted head has it painted on already)
			if not shell and not gore.is_empty() and rng.randf() < 0.45:
				var sc0 := Vector3(rng.randf_range(-0.035, 0.035), 0.238, rng.randf_range(0.0, 0.05)) * hs
				var sr := rng.randf() * 3.0
				ell(head, sc0, Vector3(0.03, 0.01, 0.038) * hs, gore, Vector3(0, sr, 0), 6, 3, 0.3)
				ell(head, sc0 + Vector3(0, 0.003, 0) * hs, Vector3(0.016, 0.009, 0.024) * hs, P(C_DARK, 0.5), Vector3(0, sr, 0), 5, 3)
		1, 2:
			# the scalp is painted on the shell; what hangs off it is thin, greasy and clumped, a few
			# strands together, lank down the back and the sides and, when it is long, over the face
			if not shell:
				ell(head, Vector3(0, 0.176, 0.03) * hs, Vector3(0.083, 0.07, 0.093) * hs, hp, Vector3(-0.2, 0, 0), 9, 5, 0.08)
			var nclump := 5 if style == 1 else 8
			# strands hang the way gravity takes them with the head the way it carries it at rest
			var down := Vector3.DOWN
			var ps: Dictionary = parts.get("pose", {})
			if not ps.is_empty():
				var ln0: float = ps.get("lean", 0.05)
				var hn0: float = ps.get("hunch", 0.1)
				var rb := Basis.from_euler(Vector3(-ln0, 0, 0)) * Basis.from_euler(Vector3(-hn0, 0, float(ps.get("tilt", 0.0)))) * Basis.from_euler(Vector3(float(ps.get("head_x", 0.0)) + (ln0 + hn0) * 0.6, 0, float(ps.get("head_z", 0.0))))
				down = (rb.inverse() * Vector3.DOWN).normalized()
			for i in nclump:
				var a := rng.randf_range(-2.7, 2.7)
				if style == 2 and i < 2:
					a = rng.randf_range(0.55, 0.95) * (-1.0 if i == 0 else 1.0)
				elif absf(a) < 1.0:
					a = signf(a + 0.001) * rng.randf_range(1.0, 2.7)
				var ln := rng.randf_range(0.035, 0.08) if style == 1 else rng.randf_range(0.07, 0.16)
				var y0 := 0.19 if absf(a) < 1.2 else 0.175
				var outw := Vector3(sin(a), 0, -cos(a))
				for k in rng.randi_range(1, 2):
					var a2 := a + rng.randf_range(-0.08, 0.08)
					var dr := Vector3(sin(a2), (y0 - HEAD_C.y) / 0.095, -cos(a2)).normalized()
					var r0 := HEAD_C + dr * 0.104
					# lying along the skull first, then hanging free
					var r1 := HEAD_C + Vector3(sin(a2), (y0 - 0.032 - HEAD_C.y) / 0.095, -cos(a2)).normalized() * 0.107
					var r2 := r1 + outw * 0.003 + down * ln * 0.5 + Vector3(rng.randf_range(-0.004, 0.004), 0, rng.randf_range(-0.003, 0.003))
					var r3 := r2 + outw * rng.randf_range(-0.003, 0.005) + down * ln * 0.5 + Vector3(rng.randf_range(-0.01, 0.01), 0, rng.randf_range(-0.005, 0.005))
					# a matted clump, not a wire: a flat greasy hank thinning to a few strands at the end
					var cw := rng.randf_range(0.0032, 0.0046)
					seg(head, r0 * hs, r1 * hs, cw * hs, cw * 0.9 * hs, hp, [], 5, 0.38)
					seg(head, r1 * hs, r2 * hs, cw * 0.9 * hs, cw * 0.55 * hs, hp, [], 5, 0.38)
					seg(head, r2 * hs, r3 * hs, cw * 0.55 * hs, 0.0008 * hs, hp, [], 5, 0.45)
		3:
			# mohawk of stiff spikes
			for i in 6:
				var z := 0.09 - i * 0.034
				cy(head, Vector3(0, 0.225, z) * hs, Vector3(rng.randf_range(-0.01, 0.01), 0.3 + rng.randf_range(0.0, 0.05), z + 0.02) * hs, 0.016 * hs, 0.0, hp, 5, false)

# ---- wounds ----
# A torn hole: ragged raw rim, a dark wet core, old blood run down from it.
static func _w_patch(p: Node3D, c: Vector3, r: Vector3, gore: Array, dark: Array, rot := Vector3.ZERO) -> void:
	var out := Vector3(0, 0, -1).rotated(Vector3.UP, rot.y)
	ell(p, c, r * 1.12, P(C_FLESH, 0.5), rot, 7, 4, 0.3)
	ell(p, c + out * r.z * 0.2, r * Vector3(0.85, 0.85, 1.0), gore, rot, 7, 4, 0.2)
	ell(p, c + out * r.z * 0.45, r * Vector3(0.48, 0.5, 0.9), dark, rot, 6, 3, 0.15)
	for i in 2:
		var dx := (i - 0.5) * r.x * 0.9
		var d0 := c + Vector3(dx, -r.y * 0.6, 0) + out * r.z * 0.1
		ell(p, d0 + Vector3(0, -r.y * (0.7 + i * 0.4), 0), Vector3(r.x * 0.18, r.y * (0.9 + i * 0.5), r.z * 0.5), P(C_BLOOD, 0.6), rot, 5, 3)

static func _w_ribs(parts: Dictionary, side: float, gore: Array, dark: Array, bone: Array) -> void:
	var m: Dictionary = parts.m
	var g: float = m.g
	var s: Node3D = parts.spine
	# the flesh of one flank chewed away down to the cage: ribs showing across a dark cavity
	var cx := side * 0.09 * g
	var rr := Vector3(0, -side * 0.5, 0)
	ell(s, Vector3(cx, 0.13, -0.08 * g), Vector3(0.068, 0.09, 0.042) * g, P(C_FLESH, 0.5), rr, 8, 4, 0.28)
	ell(s, Vector3(cx, 0.13, -0.086 * g), Vector3(0.06, 0.08, 0.04) * g, gore, rr, 8, 4, 0.2)
	ell(s, Vector3(cx, 0.13, -0.094 * g), Vector3(0.046, 0.066, 0.034) * g, dark, rr, 7, 4, 0.1)
	for i in 4:
		var y := 0.075 + i * 0.036
		seg(s, Vector3(cx - side * 0.05 * g, y + 0.01, -0.124 * g), Vector3(cx + side * 0.055 * g, y - 0.008, -0.096 * g), 0.0075, 0.0068, bone, [], 4)
	ell(s, Vector3(cx + side * 0.02, 0.05, -0.1 * g), Vector3(0.015, 0.05, 0.012) * g, P(C_BLOOD, 0.6), rr, 5, 3)

static func _w_guts(parts: Dictionary, gore: Array, rng: RandomNumberGenerator) -> void:
	var m: Dictionary = parts.m
	var g: float = m.g
	var t: Node3D = parts.torso
	var pink := P(Color(0.26, 0.1, 0.09), 0.3)
	ell(t, Vector3(0.02, 0.08, -0.09 * g), Vector3(0.07, 0.06, 0.035) * g, gore, Vector3.ZERO, 7, 4, 0.15)
	ell(t, Vector3(0.02, 0.08, -0.105 * g), Vector3(0.045, 0.04, 0.025) * g, P(C_DARK, 0.6), Vector3.ZERO, 6, 3)
	var pts := [Vector3(0.03, 0.09, -0.11 * g)]
	for i in 4:
		pts.append(Vector3(rng.randf_range(-0.05, 0.05), 0.06 - i * 0.05, -0.118 * g - rng.randf_range(0.0, 0.02)))
	rope(t, pts, 0.014, 0.011, pink, 5)

static func _w_impaled(parts: Dictionary, rng: RandomNumberGenerator) -> void:
	var s: Node3D = parts.spine
	var rust := P(Color(0.3, 0.19, 0.13), 0.8, 0.0, 0.5)
	var c := Vector3(rng.randf_range(-0.08, 0.08), rng.randf_range(0.08, 0.22), 0.0)
	var d := Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(-0.25, 0.35), 1.0).normalized()
	cy(s, c - d * rng.randf_range(0.22, 0.4), c + d * rng.randf_range(0.2, 0.45), 0.009, 0.009, rust, 5)

# ================= undead =================
static func _undead_paints(rng: RandomNumberGenerator, skins: Array) -> Dictionary:
	var sc: Color = skins[rng.randi() % skins.size()]
	# no two dead the same shade: drift toward grey-green, livid or ashen
	sc = sc.lerp([Color(0.3, 0.33, 0.3), Color(0.38, 0.31, 0.33), Color(0.35, 0.34, 0.32)][rng.randi() % 3], rng.randf_range(0.0, 0.4))
	return {"c": sc, "sk": PR(sc, 0.8), "ext": PR(sc.darkened(0.5).lerp(Color(0.16, 0.1, 0.12), 0.35), 0.85),
		"rib": PR(sc.lightened(0.05), 0.75), "blood": P(C_BLOOD, 0.75), "gore": P(C_GORE, 0.42), "bone": P(C_BONE, 0.6),
		"sock": P(sc.darkened(0.72).lerp(Color(0.1, 0.04, 0.05), 0.5), 0.9),
		"lip": PR(sc.darkened(0.55).lerp(Color(0.18, 0.07, 0.08), 0.4), 0.6),
		"dark": P(C_DARK, 0.95), "tooth": P(C_TOOTH, 0.5)}

# dead skin: grey-green, jaundiced, livid, mottled. Muted, never healthy, never candy.
const SKINS := [Color(0.36, 0.38, 0.32), Color(0.41, 0.39, 0.36), Color(0.34, 0.31, 0.33), Color(0.39, 0.37, 0.32), Color(0.28, 0.3, 0.26), Color(0.38, 0.34, 0.33)]
const TOPS := [Color(0.25, 0.28, 0.34), Color(0.4, 0.36, 0.27), Color(0.33, 0.2, 0.16), Color(0.3, 0.33, 0.25), Color(0.55, 0.52, 0.46), Color(0.13, 0.13, 0.14), Color(0.44, 0.31, 0.2), Color(0.42, 0.47, 0.5)]
const BOTTOMS := [Color(0.2, 0.23, 0.3), Color(0.3, 0.27, 0.21), Color(0.14, 0.14, 0.15), Color(0.37, 0.33, 0.26)]

# Cloth over the abdomen kit piece, so whatever covers the trunk covers the waist as well.
static func _k_wrap(parts: Dictionary, cl: Array, belly := 1.0, chest := 1.0, pad := 0.007) -> void:
	var g: float = parts.m.g
	seg(parts.torso, Vector3(0, -0.01, 0.006), Vector3(0, 0.27, -0.002), 0.13 * g * maxf(belly, 0.82) + pad, 0.145 * g * chest + pad, cl, [], 12, 0.76)

# The front (most -z) of an axis-aligned ellipsoid at (x, y); off its edge, its rim.
static func _ell_front(c: Vector3, r: Vector3, x: float, y: float) -> float:
	var q := 1.0 - pow((x - c.x) / r.x, 2.0) - pow((y - c.y) / r.y, 2.0)
	return c.z - r.z * sqrt(maxf(q, 0.04))

# A point on an axis-aligned ellipsoid's surface: azimuth a (0 = front, -z), at height y.
static func _on_ell(c: Vector3, r: Vector3, a: float, y: float, out := 1.0) -> Vector3:
	var f := sqrt(maxf(0.0, 1.0 - pow((y - c.y) / r.y, 2.0))) * out
	return Vector3(c.x + sin(a) * r.x * f, y, c.z - cos(a) * r.z * f)

static func _k_shirt(parts: Dictionary, cl: Array, rng: RandomNumberGenerator, belly: float, torn: bool, skin: Array = []) -> void:
	var m: Dictionary = parts.m
	var g: float = m.g
	var sx: float = m.sx
	var s: Node3D = parts.spine
	var t: Node3D = parts.torso
	var cc := Vector3(0, 0.15, -0.005)
	var cr := Vector3(0.173 * g, 0.197, 0.126 * g)
	# loose, sagging cloth: lumpy so the trunk never reads as one clean cylinder
	ell(s, cc, cr, cl, Vector3(-0.08, 0, 0), 10, 6, 0.045)
	ell(s, Vector3(0, 0.287, 0.008), Vector3(sx + 0.02, 0.071, 0.097 * g), cl)
	var bc := Vector3(0, 0.1, -0.004 - 0.05 * maxf(0.0, belly - 1.0) * g)
	var br := Vector3(0.139 * g * belly, 0.156, 0.105 * g * belly)
	ell(t, bc, br, cl, Vector3.ZERO, 9, 5, 0.06)
	_k_wrap(parts, cl, belly)
	_strips(t, Vector3(0, -0.01, 0), 0.152 * g, 0.11 * g, 9 if torn else 8, 0.04, 0.2 if torn else 0.17, 0.08, cl, rng)
	var c0: Color = cl[0]
	var rim := [Color(c0.r * 0.55, c0.g * 0.52, c0.b * 0.5, 1.0), cl[1]]
	var ridge := [Color(minf(1.0, c0.r * 1.12), minf(1.0, c0.g * 1.12), minf(1.0, c0.b * 1.1), c0.a), cl[1]]
	# folds: creases dragging down off the shoulders and across the chest, cloth bunched at the waist,
	# and the seams down the flanks, so the fabric hangs instead of being painted on
	for i in rng.randi_range(4, 6):
		var a := rng.randf_range(-1.1, 1.1)
		var y0 := rng.randf_range(0.2, 0.3)
		var y1 := y0 - rng.randf_range(0.08, 0.16)
		var da := rng.randf_range(-0.35, 0.35)
		seg(s, _on_ell(cc, cr, a, y0, 1.012), _on_ell(cc, cr, a + da, y1, 1.012), 0.007, 0.003, ridge if i % 2 == 0 else rim, [], 5, 0.4)
	for i in rng.randi_range(2, 3):
		var a := rng.randf_range(-1.3, 1.3)
		var y2 := rng.randf_range(0.02, 0.08)
		seg(t, _on_ell(bc, br, a - 0.35, y2 + 0.01, 1.02), _on_ell(bc, br, a + 0.35, y2 - 0.012, 1.02), 0.008, 0.008, ridge, [], 5, 0.45)
	for sd: float in [-1.0, 1.0]:
		seg(s, _on_ell(cc, cr, sd * PI * 0.5, 0.29, 1.01), _on_ell(cc, cr, sd * PI * 0.5, 0.0, 1.01), 0.004, 0.004, rim, [], 4, 0.5)
		seg(t, _on_ell(bc, br, sd * PI * 0.5, 0.2, 1.012), _on_ell(bc, br, sd * PI * 0.5, -0.03, 1.012), 0.004, 0.004, rim, [], 4, 0.5)
	# a torn flap hanging off the hem on one side, and the collar ripped down at the neck
	var fs := -1.0 if rng.randf() < 0.5 else 1.0
	var fa0 := fs * rng.randf_range(0.5, 1.3)
	var h0 := _on_ell(bc, br, fa0 - 0.25, -0.01, 1.03)
	var h1 := _on_ell(bc, br, fa0 + 0.25, -0.01, 1.03)
	var hd := Vector3(sin(fa0), 0, -cos(fa0)) * 0.03 + Vector3(0, -rng.randf_range(0.12, 0.2), 0)
	qd(t, h0, h1, h1 + hd + Vector3(0, 0.04, 0), h0 + hd, cl)
	qd(s, _on_ell(cc, cr, -0.3, 0.33, 1.0), _on_ell(cc, cr, 0.3, 0.33, 1.0), _on_ell(cc, cr, 0.1, 0.26, 1.03), _on_ell(cc, cr, -0.15, 0.25, 1.03), rim)
	if torn and not skin.is_empty():
		# ripped through in places: dead skin showing in ragged holes, sunk in shadow under the cloth,
		# the ribs pressing through the bigger ones on the chest, the cloth frayed dark round them
		var sc0: Color = skin[0]
		var deep := [Color(sc0.r * 0.6, sc0.g * 0.58, sc0.b * 0.58, sc0.a), skin[1]]
		var ribc := [Color(minf(1.0, sc0.r * 1.08), minf(1.0, sc0.g * 1.06), minf(1.0, sc0.b * 1.04), sc0.a), skin[1]]
		for i in rng.randi_range(3, 5):
			var a := rng.randf_range(-2.3, 2.3)
			var on_chest := rng.randf() < 0.6
			var nd: Node3D = s if on_chest else t
			var y := rng.randf_range(0.06, 0.24) if on_chest else rng.randf_range(0.02, 0.16)
			var ec: Vector3 = cc if on_chest else bc
			var er: Vector3 = cr if on_chest else br
			var p := _on_ell(ec, er, a, y, 1.0)
			var hr := Vector3(rng.randf_range(0.024, 0.048), rng.randf_range(0.026, 0.052), 0.006)
			var rr := Vector3(0, -a, rng.randf_range(-0.6, 0.6))
			var outn := Vector3(sin(a), 0, -cos(a))
			ell(nd, p, hr * Vector3(1.25, 1.2, 1.0), rim, rr, 7, 3, 0.3)
			ell(nd, p + outn * 0.0015, hr, deep, rr, 7, 3, 0.2)
			if on_chest and hr.y > 0.034:
				for k in 2:
					var yk := y + (float(k) - 0.5) * hr.y * 0.8
					seg(nd, _on_ell(ec, er, a - hr.x * 4.0, yk + 0.006, 1.004) + outn * 0.004, _on_ell(ec, er, a + hr.x * 4.0, yk - 0.006, 1.004) + outn * 0.004, 0.0048, 0.0048, ribc, [], 5, 0.55)

static func _zombie(rng: RandomNumberGenerator, kind: String) -> Dictionary:
	var runner := kind == "runner"
	var c := _undead_paints(rng, SKINS)
	var sk: Array = c.sk
	var tc: Color = (TOPS[rng.randi() % TOPS.size()] as Color).darkened(rng.randf_range(0.05, 0.3))
	# filthy and sun-faded: whatever colour it was, it has gone most of the way to dirt
	var top := PR(tc.lerp(Color(0.29, 0.27, 0.23), 0.42), 0.95, 0.5)
	var pant := PR((BOTTOMS[rng.randi() % BOTTOMS.size()] as Color).darkened(rng.randf_range(0.0, 0.25)), 0.95, 0.5)
	var shoe := P(Color(0.09, 0.08, 0.07), 0.8)
	var g := rng.randf_range(0.8, 0.9) if runner else rng.randf_range(0.92, 1.12)
	var parts := _rig({"h": rng.randf_range(0.97, 1.04), "g": g, "sw": rng.randf_range(0.94, 1.06), "arm": 1.1 if runner else 1.04, "head": rng.randf_range(0.9, 0.95)})
	parts.kind = kind
	var m: Dictionary = parts.m
	var fa: float = m.fa
	var sn: float = m.sn
	var s: Node3D = parts.spine
	var t: Node3D = parts.torso
	var thin := runner or rng.randf() < 0.3
	var shirt := not runner and rng.randf() < 0.8
	var belly := 0.8 if thin else rng.randf_range(0.95, 1.2)
	_k_torso(parts, sk, {"belly": belly, "ribs": thin and not shirt, "rib": c.rib, "backbone": thin and not shirt})
	if shirt:
		_k_shirt(parts, top, rng, belly, rng.randf() < 0.8, sk)
	ell(t, Vector3(0, -0.04, 0.005), Vector3(0.156 * g, 0.106, 0.111 * g), pant)
	var lost := -1.0 if (not runner and rng.randf() < 0.14) else 0.0
	for side: float in [-1.0, 1.0]:
		var sfx := "l" if side < 0.0 else "r"
		var fore: Node3D = parts["fore_" + sfx]
		var sleeve := rng.randi_range(0, 2) if shirt else 0
		var up: Array = top if sleeve >= 1 else sk
		var lo: Array = top if sleeve == 2 else sk
		var stump := side == lost
		_k_arm(parts, side, up, lo, {"r": 1.1 if sleeve >= 1 else (0.84 if thin else 1.0), "rf": 1.08 if sleeve == 2 else (0.84 if thin else 1.0),
			"lo_end": [] if sleeve == 2 else c.ext, "stump": stump})
		if stump:
			ell(fore, Vector3(0, -0.03, 0), Vector3(0.035, 0.03, 0.035), c.gore, Vector3.ZERO, 6, 4, 0.2)
			seg(fore, Vector3(0, -0.03, 0), Vector3(0.01, -0.11, 0.005), 0.011, 0.008, c.bone, [], 4)
		else:
			_k_hand(fore, side, -fa, sk, 1.05, c.ext, 0.02 if runner else 0.0)
			if rng.randf() < 0.3:
				ell(fore, Vector3(0, -fa * rng.randf_range(0.3, 0.7), -0.012), Vector3(0.03, 0.05, 0.026), c.gore, Vector3.ZERO, 6, 4, 0.15)
		if sleeve == 1:
			_strips(fore, Vector3(0, 0.02, 0), 0.046, 0.046, 5, 0.03, 0.1, 0.05, top, rng)
		elif sleeve == 2:
			# sleeve shoved up and bunched over the elbow, frayed at the cuff
			ell(fore, Vector3(0, -0.02, 0.004), Vector3(0.038, 0.03, 0.036), top, Vector3.ZERO, 7, 4, 0.2)
			_strips(fore, Vector3(0, -fa * 0.72, 0), 0.03, 0.03, 4, 0.02, 0.06, 0.04, top, rng)
		var plen := rng.randi_range(1, 2) if not runner else rng.randi_range(0, 1)
		var shin: Node3D = parts["shin_" + sfx]
		_k_leg(parts, side, pant, pant if plen == 2 else sk, {"r": 1.06, "rl": 1.12 if plen == 2 else (0.85 if thin else 0.95), "lo_end": [] if plen == 2 else c.ext})
		if plen < 2:
			_strips(shin, Vector3(0, 0.03 if plen == 1 else 0.09, 0), 0.055, 0.058, 6, 0.04, 0.16 if plen == 1 else 0.07, 0.06, pant, rng)
		if plen == 2 and rng.randf() < 0.65:
			_k_foot(shin, -sn, shoe, "boot")
		else:
			_k_foot(shin, -sn, c.ext, "bare")
		if rng.randf() < 0.25:
			ell(shin, Vector3(0, -sn * 0.5, -0.02), Vector3(0.035, 0.07, 0.03), c.gore, Vector3.ZERO, 6, 4, 0.15)
	var lid := (-1.0 if rng.randf() < 0.5 else 1.0) if rng.randf() < 0.4 else 0.0
	var blind := (-1.0 if rng.randf() < 0.5 else 1.0) if (not runner and rng.randf() < 0.3) else 0.0
	var hstyle := rng.randi_range(0, 2)
	var hcol: Color = [Color(0.08, 0.07, 0.06), Color(0.2, 0.16, 0.12), Color(0.33, 0.31, 0.29)][rng.randi() % 3]
	_k_skull(parts, sk, {"rng": rng, "dark": c.dark, "sock": c.sock, "lip": c.lip, "tooth": c.tooth, "gore": c.gore, "nose": "hole" if rng.randf() < 0.55 else "stub", "gap": rng.randi_range(0, 9), "neck": 0.85 if thin else 1.0,
		"lid": lid, "blind": blind, "hair": hcol if hstyle > 0 else null, "hair_style": hstyle, "eye_d": 0.013 if runner else 0.012, "blood": rng.randf_range(0.6, 1.0) if (runner or rng.randf() < 0.7) else 0.0})
	_k_eyes(parts, Color(0.85, 0.45, 0.22) if runner else Color(0.7, 0.64, 0.46), 0.9 if runner else 0.5, 0.0021, 0.031, 0.1408, -0.0862, false, blind)
	# what it has been eating, run down the chest in streaks
	if runner or rng.randf() < 0.7:
		var cc := Vector3(0, 0.15, -0.005)
		var cr := Vector3(0.165 * g, 0.19, 0.118 * g) * (Vector3(1.05, 1.0, 1.07) if shirt else Vector3.ONE)
		for i in rng.randi_range(2, 3):
			var a := rng.randf_range(-0.35, 0.35)
			var y0 := rng.randf_range(0.23, 0.29)
			var ln := rng.randf_range(0.06, 0.14)
			var p0 := _on_ell(cc, cr, a, y0, 1.0)
			var p1 := _on_ell(cc, cr, a + rng.randf_range(-0.08, 0.08), y0 - ln, 1.0)
			seg(s, p0, p1, rng.randf_range(0.007, 0.012), 0.004, c.blood, [], 4, 0.4)
	match rng.randi() % 6:
		0: _w_ribs(parts, -1.0 if rng.randf() < 0.5 else 1.0, c.gore, c.dark, c.bone)
		1: _w_guts(parts, c.gore, rng)
		2: _w_impaled(parts, rng)
		3: _w_patch(s, Vector3(rng.randf_range(-0.1, 0.1) * g, rng.randf_range(0.05, 0.25), 0.1 * g), Vector3(0.06, 0.07, 0.03), c.gore, c.dark, Vector3(0, PI, 0))
	var ls := -1.0 if rng.randf() < 0.5 else 1.0
	if runner:
		# coiled: crouched low over bent knees, weight forward on the toes, hands out and clawed
		parts.pose = {"style": "runner", "hunch": 0.4, "thigh": 0.3, "shin": -0.54, "lean": 0.26, "lean_run": 0.3, "head_x": 0.08, "head_z": rng.randf_range(-0.15, 0.15), "tilt": rng.randf_range(-0.08, 0.08),
			"limp": 0.0, "stride": 1.1, "knee": 1.05, "step": 0.7, "bob": 0.04, "sway": 0.05, "jaw": 0.55,
			"arm_l": Vector3(0.22, 0, -0.2), "arm_r": Vector3(0.14, 0, 0.22), "elb_l": 0.85, "elb_r": 1.0, "reach_l": 1.25, "reach_r": 1.1, "lead": ls, "atk": 2.2}
	else:
		# slumped: spine curled, head hanging off to one side, one shoulder dropped, and now and
		# then one arm still half raised toward something it wanted
		var droop := -1.0 if rng.randf() < 0.5 else 1.0
		var hz := rng.randf_range(0.18, 0.45) * (-1.0 if rng.randf() < 0.5 else 1.0)
		var al := Vector3(rng.randf_range(-0.05, 0.2), 0, rng.randf_range(-0.14, -0.04) - (0.08 if droop < 0.0 else 0.0))
		var ar := Vector3(rng.randf_range(-0.05, 0.22), 0, rng.randf_range(0.04, 0.14) + (0.08 if droop > 0.0 else 0.0))
		var el := rng.randf_range(0.15, 0.55)
		var er := rng.randf_range(0.15, 0.55)
		if rng.randf() < 0.35:
			if rng.randf() < 0.5:
				al = Vector3(rng.randf_range(0.55, 0.85), 0, rng.randf_range(-0.05, 0.12))
				el = rng.randf_range(0.6, 1.0)
			else:
				ar = Vector3(rng.randf_range(0.55, 0.85), 0, rng.randf_range(-0.12, 0.05))
				er = rng.randf_range(0.6, 1.0)
		parts.pose = {"style": "shamble", "hunch": rng.randf_range(0.36, 0.62), "thigh": 0.12, "shin": -0.3, "lean": rng.randf_range(0.06, 0.18), "lean_run": 0.16,
			"head_x": rng.randf_range(-0.3, -0.08), "head_z": hz, "tilt": droop * rng.randf_range(0.06, 0.16),
			"limp": rng.randf_range(0.0, 0.7), "limp_side": ls, "stride": 1.0, "knee": 0.7, "step": 0.36, "bob": 0.03, "sway": 0.1, "jaw": rng.randf_range(0.28, 0.5),
			"arm_l": al, "arm_r": ar, "elb_l": el, "elb_r": er, "reach_l": rng.randf_range(1.0, 1.35), "reach_r": rng.randf_range(0.9, 1.3), "lead": -1.0 if rng.randf() < 0.5 else 1.0, "atk": 2.3,
			"ws": rng.randf_range(0.8, 1.3)}
	_k_hair(parts, rng, hcol, hstyle, c.gore)
	return parts

static func _brute(rng: RandomNumberGenerator) -> Dictionary:
	var c := _undead_paints(rng, [Color(0.39, 0.4, 0.36), Color(0.45, 0.42, 0.39), Color(0.37, 0.35, 0.36)])
	var sk: Array = c.sk
	var muscle := P(Color(0.2, 0.065, 0.055), 0.4)
	var vest := PR(Color(0.13, 0.14, 0.15), 0.75, 0.5)
	var plate := PR(Color(0.2, 0.21, 0.22), 0.75, 0.5, 0.25)
	var strap := P(Color(0.07, 0.07, 0.07), 0.8)
	var pant := PR(Color(0.12, 0.13, 0.15), 0.95, 0.5)
	var boot := P(Color(0.07, 0.065, 0.06), 0.8)
	var parts := _rig({"h": 1.0, "g": 1.42, "sw": 1.3, "arm": 1.22, "leg": 0.9, "head": 1.0, "neck_y": 0.3, "neck_z": -0.1})
	parts.kind = "brute"
	var m: Dictionary = parts.m
	var g: float = m.g
	var sx: float = m.sx
	var fa: float = m.fa
	var sn: float = m.sn
	var s: Node3D = parts.spine
	var t: Node3D = parts.torso
	_k_torso(parts, sk, {"belly": 1.12, "chest": 1.12})
	# slabs of swollen muscle across the back and shoulders, a hump the head hangs in front of
	ell(s, Vector3(0, 0.335, 0.06 * g), Vector3(0.15 * g, 0.095, 0.1 * g), sk, Vector3(0.3, 0, 0), 9, 5, 0.05)
	for side: float in [-1.0, 1.0]:
		ell(s, Vector3(side * 0.13 * g, 0.3, 0.025), Vector3(0.11, 0.075, 0.085) * g, sk, Vector3(0, 0, side * -0.38), 8, 5, 0.06)
		ell(s, Vector3(side * 0.09 * g, 0.2, 0.1 * g), Vector3(0.08, 0.13, 0.05) * g, sk, Vector3.ZERO, 7, 4)
		ell(s, Vector3(side * 0.085 * g, 0.21, -0.1 * g), Vector3(0.085, 0.07, 0.04) * g, sk, Vector3.ZERO, 7, 4)
	ell(t, Vector3(0, -0.04, 0.005), Vector3(0.158 * g, 0.108, 0.113 * g), pant)
	_strips(t, Vector3(0, -0.03, 0), 0.158 * g, 0.115 * g, 9, 0.05, 0.16, 0.09, pant, rng)
	# what is left of a riot vest: split down one side, plates hanging off the straps
	var torn := -1.0 if rng.randf() < 0.5 else 1.0
	# the vest burst off the swelling long ago: rags of it round the ribs and one strap over the shoulder
	_strips(s, Vector3(-torn * 0.04 * g, 0.0, -0.02), 0.15 * g, 0.12 * g, 5, 0.04, 0.12, 0.08, vest, rng, PI * 1.1, PI * 1.9)
	# the one strap left, snapped: from the top of the shoulder a hand-span down the chest
	var spts := []
	for k in 4:
		var yy := lerpf(0.31, 0.22, k / 3.0)
		var xx := -torn * lerpf(0.07, 0.085, k / 3.0) * g
		spts.append(Vector3(xx, yy, _brute_front(g, xx, yy) - 0.014))
	rope(s, spts, 0.012, 0.012, strap, 4)
	# a flayed patch on the other side of the chest, lying on it rather than buried in it
	var wx := torn * 0.1 * g
	var wz := _brute_front(g, wx, 0.15)
	var wr := Vector3(0.05, 0.065, 0.02) * g
	ell(s, Vector3(wx, 0.15, wz + wr.z * 0.5), wr * Vector3(1.15, 1.15, 1.0), PR(C_FLESH.darkened(0.25), 0.6, 0.5), Vector3.ZERO, 7, 4, 0.3)
	ell(s, Vector3(wx, 0.15, wz + wr.z * 0.35), wr * Vector3(0.8, 0.85, 1.0), PR(C_GORE.darkened(0.1), 0.5, 0.5), Vector3.ZERO, 7, 4, 0.25)
	ell(s, Vector3(wx, 0.152, wz + wr.z * 0.25), wr * Vector3(0.4, 0.45, 0.9), c.dark, Vector3.ZERO, 6, 3, 0.15)
	for i in 5:
		var a := Vector3(torn * rng.randf_range(0.1, 0.2) * g, 0.3 + rng.randf_range(-0.02, 0.06), rng.randf_range(-0.02, 0.09))
		cy(s, a, a + Vector3(torn * rng.randf_range(0.2, 0.6), 1.0, rng.randf_range(0.0, 0.5)).normalized() * rng.randf_range(0.05, 0.11), 0.016, 0.0, c.bone, 5, false)
	for side: float in [-1.0, 1.0]:
		var sfx := "l" if side < 0.0 else "r"
		var fore: Node3D = parts["fore_" + sfx]
		var arm: Node3D = parts["arm_" + sfx]
		var big := side == torn
		_k_arm(parts, side, sk, sk, {"r": 1.75 if big else 1.55, "rf": 2.1 if big else 1.6, "lo_end": c.ext})
		ell(arm, Vector3(0, -0.16, -0.012), Vector3(0.06, 0.1, 0.055) * (1.2 if big else 1.0), sk, Vector3.ZERO, 7, 4)
		_k_hand(fore, side, -fa, sk, 1.75 if big else 1.5, c.ext, 0.025)
		if big:
			ell(fore, Vector3(0, -0.1, -0.02), Vector3(0.055, 0.09, 0.05), muscle, Vector3.ZERO, 7, 4, 0.12)
			for i in 4:
				var b := Vector3(side * rng.randf_range(0.0, 0.05), -rng.randf_range(0.04, 0.26), -0.03)
				cy(fore, b, b + Vector3(side * 0.5, -0.2, -1.0).normalized() * rng.randf_range(0.04, 0.085), 0.014, 0.0, c.bone, 5, false)
		var shin: Node3D = parts["shin_" + sfx]
		_k_leg(parts, side, pant, pant, {"r": 1.45, "rl": 1.4})
		_k_foot(shin, -sn, boot, "boot", [], 1.35)
		bx(shin, Vector3(0.1, 0.11, 0.03), Vector3(0, -0.02, -0.062), plate, Vector3(0.1, 0, 0), 0.008)
	_k_skull(parts, sk, {"rng": rng, "dark": c.dark, "sock": c.sock, "lip": c.lip, "tooth": c.tooth, "gore": c.gore, "nose": "hole", "neck": 1.7, "teeth": 8, "ears": 0.8, "gap": rng.randi_range(0, 7),
		"brow": 0.006, "hollow": 0.004, "blood": 0.9, "tear": 0.5, "dent": 1.0})
	_k_eyes(parts, Color(0.7, 0.6, 0.4), 0.4)
	var head: Node3D = parts.head
	var dark_c: Array = c.dark
	var hs: float = m.hs
	# half a riot helmet, visor snapped off
	if rng.randf() < 0.3:
		# knocked askew and split, so the dented scalp shows under one side
		var helm := PR(Color(0.26, 0.27, 0.25), 0.7, 0.5, 0.2)
		ell(head, Vector3(-torn * 0.012, 0.188, 0.024) * hs, Vector3(0.082, 0.06, 0.098) * hs, helm, Vector3(-0.22, 0, torn * 0.34), 9, 5, 0.07)
		seg(head, Vector3(-torn * 0.03, 0.24, -0.06) * hs, Vector3(torn * 0.01, 0.235, 0.07) * hs, 0.004 * hs, 0.003 * hs, dark_c, [], 4, 0.5)
		bx(head, Vector3(0.012, 0.05, 0.11) * hs, Vector3(torn * 0.088, 0.13, -0.02) * hs, plate, Vector3.ZERO, 0.003)
		qd(head, Vector3(-torn * 0.084, 0.178, -0.06) * hs, Vector3(-torn * 0.092, 0.172, -0.098) * hs, Vector3(-torn * 0.1, 0.112, -0.09) * hs, Vector3(-torn * 0.09, 0.12, -0.055) * hs, P(Color(0.16, 0.19, 0.19), 0.18, 0.0, 0.3))
	parts.pose = {"style": "brute", "hunch": 0.58, "thigh": 0.24, "shin": -0.46, "splay": 0.1, "lean": 0.16, "lean_run": 0.22, "head_x": 0.0, "head_z": rng.randf_range(-0.12, 0.12), "tilt": torn * -0.1,
		"limp": 0.15, "limp_side": -torn, "stride": 1.0, "knee": 0.75, "step": 0.5, "bob": 0.045, "sway": 0.13, "jaw": 0.3,
		"arm_l": Vector3(0.32, 0, -0.32), "arm_r": Vector3(0.32, 0, 0.32), "elb_l": 0.55, "elb_r": 0.5, "reach_l": 0.9, "reach_r": 0.85, "lead": torn, "atk": 2.5}
	return parts

# The front of the brute's chest wall (spine space) at (x, y): the chest, pectorals and slabs over them.
static func _brute_front(g: float, x: float, y: float) -> float:
	var z := _ell_front(Vector3(0, 0.15, -0.005), Vector3(0.165 * g * 1.12, 0.19, 0.118 * g * 1.12) * 1.02, x, y)
	for side: float in [-1.0, 1.0]:
		var pc := Vector3(side * 0.066 * g, 0.215, -0.08 * g * 1.12)
		var pr := Vector3(0.064 * g, 0.05, 0.028 * g * 1.12)
		if absf(x - pc.x) < pr.x and absf(y - pc.y) < pr.y:
			z = minf(z, _ell_front(pc, pr, x, y))
		var bc := Vector3(side * 0.085 * g, 0.21, -0.1 * g)
		var br := Vector3(0.085, 0.07, 0.04) * g
		if absf(x - bc.x) < br.x and absf(y - bc.y) < br.y:
			z = minf(z, _ell_front(bc, br, x, y))
	return z

static func _screamer(rng: RandomNumberGenerator) -> Dictionary:
	var c := _undead_paints(rng, [Color(0.56, 0.54, 0.5), Color(0.52, 0.53, 0.48), Color(0.57, 0.52, 0.48)])
	var sk: Array = c.sk
	var gown := PR(Color(0.42, 0.46, 0.42).darkened(rng.randf_range(0.0, 0.25)), 0.95, 0.5)
	var parts := _rig({"h": 1.06, "g": 0.76, "sw": 0.92, "arm": 1.2, "leg": 1.04, "neck_y": 0.42, "neck_z": -0.085})
	parts.kind = "screamer"
	var m: Dictionary = parts.m
	var g: float = m.g
	var fa: float = m.fa
	var sn: float = m.sn
	var s: Node3D = parts.spine
	var t: Node3D = parts.torso
	_k_torso(parts, sk, {"belly": 0.66, "chest": 0.95, "ribs": true, "rib": c.rib, "backbone": true})
	# hip bones standing out under the skin
	for side: float in [-1.0, 1.0]:
		ell(t, Vector3(side * 0.1 * g, 0.03, -0.05 * g), Vector3(0.04, 0.035, 0.03), c.rib, Vector3(0, 0, side * 0.5), 6, 3)
	# hospital gown: a bib hanging off the neck, open at the back
	qd(s, Vector3(-0.1 * g, 0.34, -0.1 * g), Vector3(0.1 * g, 0.34, -0.1 * g), Vector3(0.16 * g, 0.1, -0.135 * g), Vector3(-0.16 * g, 0.1, -0.135 * g), gown)
	_strips(s, Vector3(0, 0.1, -0.02), 0.165 * g, 0.118 * g, 6, 0.2, 0.52, 0.11, gown, rng, PI * 1.12, PI * 1.88)
	for side: float in [-1.0, 1.0]:
		seg(s, Vector3(side * 0.09 * g, 0.34, -0.09 * g), Vector3(side * 0.04, 0.39, 0.05), 0.006, 0.006, gown, [], 4)
	for side: float in [-1.0, 1.0]:
		var sfx := "l" if side < 0.0 else "r"
		var fore: Node3D = parts["fore_" + sfx]
		_k_arm(parts, side, sk, sk, {"r": 0.7, "rf": 0.66, "lo_end": c.ext})
		_k_hand(fore, side, -fa, sk, 1.15, c.ext, 0.03, [], 1.9)
		var shin: Node3D = parts["shin_" + sfx]
		_k_leg(parts, side, sk, sk, {"r": 0.72, "rl": 0.68, "lo_end": c.ext})
		_k_foot(shin, -sn, c.ext, "bare")
	ell(t, Vector3(0, -0.04, 0.005), Vector3(0.152 * g, 0.09, 0.108 * g), gown)
	# a long jaw hanging off its hinges, both cheeks torn back so it can open far too wide
	_k_skull(parts, sk, {"rng": rng, "dark": c.dark, "sock": c.sock, "lip": c.gore, "tooth": c.tooth, "gore": c.gore, "nose": "hole", "neck": 0.72, "jaw_len": 1.5, "teeth": 9, "gap": rng.randi_range(0, 8),
		"tear": 1.0, "tear_both": true, "eye_d": 0.014, "hollow": 0.009, "brow": 0.005, "blood": 0.7, "hair": Color(0.16, 0.14, 0.12), "hair_style": 1})
	_k_eyes(parts, Color(0.72, 0.68, 0.55), 0.35)
	var head: Node3D = parts.head
	var jaw: Node3D = parts.jaw
	# the throat it screams with: swollen and veined down the front of the neck, not a ball
	ell(head, Vector3(0, 0.0, -0.028), Vector3(0.031, 0.062, 0.027), PR((c.c as Color).lerp(Color(0.32, 0.18, 0.2), 0.5), 0.6), Vector3(0.25, 0, 0), 9, 6, 0.12)
	for side: float in [-1.0, 1.0]:
		# strings of torn cheek still joining the jaw to the skull
		seg(jaw, Vector3(side * 0.046, 0.008, -0.02), Vector3(side * 0.041, -0.03, -0.055), 0.0035, 0.0025, c.gore, [], 4)
		seg(head, Vector3(side * 0.045, 0.092, -0.06), Vector3(side * 0.046, 0.066, -0.066), 0.003, 0.002, c.gore, [], 4)
	ell(jaw, Vector3(0, -0.019, -0.05), Vector3(0.026, 0.01, 0.05), P(Color(0.16, 0.04, 0.05), 0.35), Vector3.ZERO, 6, 3)
	# emaciated and folded over itself: hunched hard, the head thrust out ahead of the chest, the jaw
	# hanging open even at rest, arms held a little forward with the fingers curled
	parts.pose = {"style": "shamble", "hunch": 0.66, "lean": 0.1, "thigh": 0.14, "shin": -0.32, "lean_run": 0.2, "head_x": 0.36, "head_z": rng.randf_range(-0.25, 0.25), "tilt": rng.randf_range(-0.1, 0.1),
		"limp": rng.randf_range(0.0, 0.3), "limp_side": 1.0, "stride": 1.0, "knee": 0.85, "step": 0.42, "bob": 0.03, "sway": 0.08, "jaw": 1.0, "jaw_rest": 0.85, "jaw_max": 1.4,
		"arm_l": Vector3(0.3, 0, -0.08), "arm_r": Vector3(0.36, 0, 0.1), "elb_l": 0.62, "elb_r": 0.75, "reach_l": 1.15, "reach_r": 1.0, "lead": 1.0, "atk": 2.2, "ws": 0.6}
	_k_hair(parts, rng, Color(0.16, 0.14, 0.12), 2)
	return parts

# A distended gut: one sagging pear of stretched skin, lumpy, bruised and veined, its lowest point
# hanging forward over the groin. Never a ring round the waist.
static func _gut_pt(th: float, psi: float, G: Dictionary) -> Vector3:
	var lo := (1.0 - cos(psi)) * 0.5
	var sd: float = G.seed
	var rr := sin(psi) * (1.0 + float(G.pear) * lo)
	var lump := 1.0 + float(G.lump) * (sin(th * 3.0 + psi * 5.0 + sd) * sin(th * 2.0 - psi * 3.0 + sd * 1.7) + 0.5 * sin(th * 5.0 + psi * 2.0 - sd))
	var fr := lerpf(0.5, 1.0 + float(G.fwd), smoothstep(-0.6, 0.7, cos(th)))
	rr *= 1.0 + _gut_fold(th, psi, G)
	var c: Vector3 = G.c
	var r: Vector3 = G.r
	return Vector3(c.x + sin(th) * r.x * rr * lump, c.y + r.y * cos(psi) - float(G.drop) * lo * lo, c.z - float(G.sag) * lo * lo - cos(th) * r.z * rr * lump * fr)

# The sag: two deep creases across the lower gut where it folds over itself, the roll of fat above
# each one bulging out over it, both running a little crooked. Negative in a crease.
static func _gut_fold(th: float, psi: float, G: Dictionary) -> float:
	var k := float(G.get("folds", 0.0))
	if k <= 0.0:
		return 0.0
	var sd: float = G.seed
	var mask := 0.3 + 0.7 * smoothstep(-0.4, 0.6, cos(th))
	var d := 0.0
	for pk: float in [1.82, 2.32]:
		var c := pk + 0.07 * sin(th * 2.0 + sd + pk * 3.0)
		d += -0.12 * exp(-pow((psi - c) / 0.065, 2.0)) + 0.06 * exp(-pow((psi - c + 0.17) / 0.12, 2.0))
	return d * mask * k

static func _gut_n(th: float, psi: float, G: Dictionary) -> Vector3:
	var n := (_gut_pt(th + 0.02, psi, G) - _gut_pt(th - 0.02, psi, G)).cross(_gut_pt(th, psi + 0.02, G) - _gut_pt(th, psi - 0.02, G))
	var out := _gut_pt(th, psi, G) - (G.c as Vector3)
	n = n.normalized() if n.length_squared() > 1e-14 else out.normalized()
	return n if n.dot(out) > 0.0 else -n

static func _k_gut(p: Node3D, G: Dictionary, skin: Color, bruise: Color, rough: float, rotk: float) -> void:
	var bd := _bd(p)
	var nu := 22
	var nv := 27
	var sd: float = G.seed
	var base := bd.v.size()
	for j in nv:
		var psi := PI * j / (nv - 1)
		for i in nu:
			var th := TAU * i / nu
			bd.v.append(_gut_pt(th, psi, G))
			bd.n.append(_gut_n(th, psi, G))
			# purple-grey bruising where the skin is closest to going, paler where it is stretched tightest
			var bm := smoothstep(0.38, 0.86, 0.5 + 0.5 * sin(th * 2.3 + psi * 3.1 + sd * 2.0) * sin(th * 1.3 - psi * 4.7 + sd))
			var col := skin.lerp(skin * bruise, bm).lerp(skin.lightened(0.1), smoothstep(0.3, 1.0, cos(th)) * 0.3 * (1.0 - bm))
			# the creases are dark and sour, the skin stretched over the roll above them paler
			var fd := _gut_fold(th, psi, G)
			col = col.darkened(clampf(-fd * 5.5, 0.0, 0.7)).lerp(Color(0.2, 0.15, 0.08), clampf(-fd * 3.0, 0.0, 0.3))
			col = col.lightened(clampf(fd * 2.0, 0.0, 0.1))
			bd.c.append(Color(col.r, col.g, col.b, rough))
			bd.u.append(Vector2(-rotk, 0.0))
	for j in nv - 1:
		for i in nu:
			var i2 := (i + 1) % nu
			_t(bd, base + j * nu + i, base + j * nu + i2, base + (j + 1) * nu + i2)
			_t(bd, base + j * nu + i, base + (j + 1) * nu + i2, base + (j + 1) * nu + i)

# A pustule: swollen tight and grey-yellow, or burst into a dark crater inside a raised pale rim.
static func _k_boil(p: Node3D, at: Vector3, nrm: Vector3, r: float, burst: bool, boil: Array, pus: Array, crater: Array, rim: Array, seep: Array) -> void:
	if burst:
		ell(p, at + nrm * r * 0.05, Vector3.ONE * r * 1.15, rim, Vector3.ZERO, 7, 4, 0.2)
		ell(p, at + nrm * r * 0.62, Vector3.ONE * r * 0.72, crater, Vector3.ZERO, 6, 4)
		ell(p, at + nrm * r * 0.3 + Vector3(0, -r * 1.4, 0), Vector3(r * 0.3, r * 0.9, r * 0.3), seep, Vector3.ZERO, 5, 3)
	else:
		ell(p, at + nrm * r * 0.25, Vector3.ONE * r, boil, Vector3.ZERO, 7, 4, 0.22)
		if r > 0.013:
			ell(p, at + nrm * r * 0.95, Vector3.ONE * r * 0.36, pus, Vector3.ZERO, 5, 3)

static func _bloater(rng: RandomNumberGenerator) -> Dictionary:
	var c := _undead_paints(rng, [Color(0.5, 0.5, 0.43), Color(0.47, 0.45, 0.43), Color(0.52, 0.47, 0.41)])
	var sk: Array = c.sk
	# stretched skin over the gut: paler and veinier, bruised purple-grey where it is about to go
	var tautc := (c.c as Color).lerp(Color(0.6, 0.57, 0.56), 0.35)
	var boil := P(Color(0.47, 0.43, 0.29), 0.35)
	var pus := P(Color(0.55, 0.48, 0.22), 0.2)
	var crater := P(Color(0.07, 0.04, 0.025), 0.45)
	var split := P(Color(0.19, 0.035, 0.03), 0.16)
	var lipp := PR(tautc.lightened(0.1), 0.5, 0.6)
	var seep := P(Color(0.36, 0.31, 0.12), 0.18)
	var mark := PR(tautc.lerp(Color(0.6, 0.47, 0.5), 0.45), 0.5, 0.3)
	var pant := PR(Color(0.22, 0.21, 0.19).darkened(rng.randf_range(0.0, 0.25)), 0.95, 0.5)
	var parts := _rig({"h": 0.98, "g": 1.62, "sw": 0.9, "arm": 0.92, "leg": 0.9, "head": 0.94, "neck_y": 0.33, "neck_z": -0.04})
	parts.kind = "bloater"
	var m: Dictionary = parts.m
	var g: float = m.g
	var fa: float = m.fa
	var sn: float = m.sn
	var s: Node3D = parts.spine
	var t: Node3D = parts.torso
	_k_torso(parts, sk, {"belly": 1.2, "chest": 1.05})
	# the gut: one swollen sagging mass, its weight hanging forward over the groin
	var G := {"c": Vector3(0, 0.05, -0.04 * g), "r": Vector3(0.17 * g, 0.2, 0.165 * g), "pear": 0.32, "lump": 0.035, "fwd": 0.12, "sag": 0.07, "drop": 0.06, "folds": 1.0, "seed": rng.randf() * 6.0}
	_k_gut(t, G, tautc, Color(0.78, 0.66, 0.76), 0.55, 1.0)
	# the back and flanks behind it, rolls of fat sliding off them, the breasts sagging onto it
	ell(t, Vector3(0, 0.02, 0.03 * g), Vector3(0.175 * g, 0.16, 0.12 * g), sk, Vector3.ZERO, 10, 6)
	for side: float in [-1.0, 1.0]:
		ell(s, Vector3(side * 0.078 * g, 0.17, -0.088 * g), Vector3(0.072 * g, 0.075, 0.05 * g), sk, Vector3(-0.45, 0, 0), 8, 5)
		ell(t, Vector3(side * 0.16 * g, 0.12, -0.01), Vector3(0.05 * g, 0.06, 0.1 * g), sk, Vector3(0, 0, side * 0.3), 7, 4, 0.05)
	ell(s, Vector3(0, 0.36, -0.005), Vector3(0.105, 0.065, 0.095), sk, Vector3.ZERO, 8, 4)
	# the skin is splitting under the pressure: long ragged tears down one flank, wet and dark red
	# inside, the edges pale and raised, something sour weeping out of the bottom of them
	var fs := -1.0 if rng.randf() < 0.5 else 1.0
	for i in rng.randi_range(2, 4):
		var th0 := fs * rng.randf_range(0.45, 1.3)
		var ps0 := rng.randf_range(0.95, 1.45)
		var ps1 := ps0 + rng.randf_range(0.45, 0.85)
		var mid_l := []
		var lip_a := []
		var lip_b := []
		for k in 4:
			var u := k / 3.0
			var th := th0 + sin(u * 3.0 + i * 1.7) * 0.07
			var ps := lerpf(ps0, ps1, u)
			var p0 := _gut_pt(th, ps, G)
			var nn := _gut_n(th, ps, G)
			var across := (_gut_pt(th + 0.03, ps, G) - _gut_pt(th - 0.03, ps, G)).normalized()
			var w := 0.006 + 0.011 * sin(u * PI)
			mid_l.append(p0 + nn * 0.001)
			lip_a.append(p0 + across * (w + 0.003) + nn * 0.0035)
			lip_b.append(p0 - across * (w + 0.003) + nn * 0.0035)
		rope(t, mid_l, 0.007, 0.009, split, 4)
		rope(t, lip_a, 0.004, 0.0035, lipp, 4)
		rope(t, lip_b, 0.004, 0.0035, lipp, 4)
		var pe := _gut_pt(th0, ps1 + 0.1, G)
		ell(t, pe + _gut_n(th0, ps1 + 0.1, G) * 0.002, Vector3(0.005, 0.03, 0.004), seep, Vector3.ZERO, 5, 3)
	# stretch marks across the lower flanks
	for fan in 4:
		var thf := (-1.0 if fan % 2 == 0 else 1.0) * rng.randf_range(0.7, 1.4)
		var psf := rng.randf_range(1.3, 2.0)
		var tw := rng.randf_range(-0.6, 0.6)
		for i in 4:
			var thm := thf + (i - 1.5) * 0.07
			var psm := psf + rng.randf_range(-0.05, 0.05)
			ell(t, _gut_pt(thm, psm, G) + _gut_n(thm, psm, G) * -0.0004, Vector3(0.0032, rng.randf_range(0.035, 0.06), 0.0022), mark, Vector3(0, -thm, tw + rng.randf_range(-0.15, 0.15)), 5, 3)
	# pustules in clusters, some swollen tight, some burst
	for cl in 4:
		var cth := rng.randf_range(-1.3, 1.3)
		var cps := rng.randf_range(0.9, 2.1)
		for k in rng.randi_range(5, 9):
			var th2 := cth + rng.randf_range(-0.2, 0.2)
			var ps2 := cps + rng.randf_range(-0.18, 0.18)
			_k_boil(t, _gut_pt(th2, ps2, G), _gut_n(th2, ps2, G), rng.randf_range(0.009, 0.026) * (1.4 if k == 0 else 1.0), rng.randf() < 0.35, boil, pus, crater, lipp, seep)
	var bs := -fs
	for k in 5:
		var a3 := bs * rng.randf_range(0.3, 1.1)
		var bp := _on_ell(Vector3(0, 0.17, -0.005), Vector3(0.17 * g, 0.19, 0.12 * g), a3, rng.randf_range(0.2, 0.32), 1.0)
		_k_boil(s, bp, Vector3(sin(a3), 0.3, -cos(a3)).normalized(), rng.randf_range(0.008, 0.018), rng.randf() < 0.4, boil, pus, crater, lipp, seep)
	# what is left of the trousers: the seat and the waistband at the back, the gut hiding the rest
	ell(t, Vector3(0, -0.06, 0.03), Vector3(0.165 * g, 0.085, 0.11 * g), pant)
	_strips(t, Vector3(0, -0.1, 0.03), 0.16 * g, 0.105 * g, 6, 0.05, 0.14, 0.1, pant, rng, PI * 0.12, PI * 0.88)
	for side: float in [-1.0, 1.0]:
		var sfx := "l" if side < 0.0 else "r"
		var fore: Node3D = parts["fore_" + sfx]
		var arm: Node3D = parts["arm_" + sfx]
		_k_arm(parts, side, sk, sk, {"r": 1.62, "rf": 1.5, "lo_end": c.ext})
		_k_hand(fore, side, -fa, sk, 1.2, c.ext)
		if side == bs:
			for k in 3:
				_k_boil(arm, Vector3(side * 0.05, -0.06 - k * 0.05, rng.randf_range(-0.02, 0.02)), Vector3(side, 0, 0), rng.randf_range(0.008, 0.015), k == 1, boil, pus, crater, lipp, seep)
		var shin: Node3D = parts["shin_" + sfx]
		_k_leg(parts, side, pant, sk, {"r": 1.7, "rl": 1.55, "lo_end": c.ext})
		_strips(shin, Vector3(0, 0.05, 0), 0.075, 0.078, 6, 0.04, 0.14, 0.07, pant, rng)
		_k_foot(shin, -sn, c.ext, "bare", [], 1.3)
	var bstyle := 0 if rng.randf() < 0.6 else 1
	_k_skull(parts, sk, {"rng": rng, "dark": c.dark, "sock": c.sock, "lip": c.lip, "tooth": c.tooth, "gore": c.gore, "nose": "stub", "neck": 1.6, "teeth": 6, "ears": 0.7, "gap": rng.randi_range(0, 5),
		"hollow": 0.0, "eye_d": 0.01, "hair": Color(0.2, 0.18, 0.14) if bstyle == 1 else null, "hair_style": 1})
	_k_eyes(parts, Color(0.66, 0.62, 0.42), 0.3)
	var head: Node3D = parts.head
	# jowls and a goitre swallowing the jawline
	for side: float in [-1.0, 1.0]:
		ell(head, Vector3(side * 0.055, 0.08, -0.03), Vector3(0.035, 0.04, 0.045), sk, Vector3.ZERO, 7, 4)
	ell(head, Vector3(0.03, 0.02, -0.04), Vector3(0.05, 0.045, 0.045), PR(tautc, 0.55), Vector3.ZERO, 7, 4, 0.15)
	ell(head, Vector3(0.045, 0.03, -0.075), Vector3.ONE * 0.012, pus, Vector3.ZERO, 5, 3)
	ell(parts.jaw, Vector3(0, -0.043, -0.07), Vector3(0.03, 0.02, 0.02), P(Color(0.3, 0.27, 0.12), 0.25), Vector3.ZERO, 6, 3)
	# leaning back under the weight of the gut, legs braced wide, arms held off the sides of it
	parts.pose = {"style": "shamble", "hunch": 0.16, "lean": -0.15, "thigh": 0.12, "shin": -0.26, "splay": 0.14, "lean_run": 0.05, "head_x": -0.08, "head_z": rng.randf_range(-0.25, 0.25), "tilt": rng.randf_range(-0.06, 0.06),
		"limp": 0.1, "limp_side": 1.0, "stride": 0.9, "knee": 0.5, "step": 0.3, "bob": 0.03, "sway": 0.17, "jaw": 0.35,
		"arm_l": Vector3(0.12, 0, -0.46), "arm_r": Vector3(0.1, 0, 0.46), "elb_l": 0.45, "elb_r": 0.5, "reach_l": 0.75, "reach_r": 0.7, "lead": 1.0, "atk": 1.8, "ws": 0.7}
	_k_hair(parts, rng, Color(0.2, 0.18, 0.14), bstyle)
	return parts

static func _goliath(rng: RandomNumberGenerator) -> Dictionary:
	var c := _undead_paints(rng, [Color(0.4, 0.4, 0.37)])
	c.bone = P(Color(0.5, 0.46, 0.37), 0.6)
	var sk: Array = c.sk
	var muscle := P(Color(0.2, 0.06, 0.05), 0.4)
	var core := P(Color(0.55, 0.42, 0.15), 0.3, 0.35)
	var iron := P(Color(0.17, 0.15, 0.14), 0.6, 0.0, 0.7)
	var tarp := PR(Color(0.24, 0.25, 0.2), 0.95, 0.5)
	var parts := _rig({"h": 1.0, "g": 1.34, "sw": 1.42, "arm": 1.32, "leg": 0.92, "head": 0.86, "neck_y": 0.3, "neck_z": -0.11})
	parts.kind = "goliath"
	var m: Dictionary = parts.m
	var g: float = m.g
	var fa: float = m.fa
	var sn: float = m.sn
	var s: Node3D = parts.spine
	var t: Node3D = parts.torso
	_k_torso(parts, sk, {"belly": 1.05, "chest": 1.2, "backbone": true, "rib": c.rib})
	ell(s, Vector3(0, 0.34, 0.07 * g), Vector3(0.16 * g, 0.1, 0.11 * g), sk, Vector3(0.3, 0, 0), 9, 5, 0.07)
	for side: float in [-1.0, 1.0]:
		ell(s, Vector3(side * 0.14 * g, 0.3, 0.03), Vector3(0.12, 0.085, 0.095) * g, sk, Vector3(0, 0, side * -0.4), 8, 5, 0.07)
		ell(s, Vector3(side * 0.09 * g, 0.2, 0.11 * g), Vector3(0.09, 0.14, 0.055) * g, sk, Vector3.ZERO, 7, 4)
	# a ridge of bone erupting down the spine
	for i in 8:
		var y := -0.02 + i * 0.05
		var ln := 0.06 + 0.07 * sin(PI * i / 7.0)
		cy(s, Vector3(0, y, 0.12 * g * 1.2), Vector3(rng.randf_range(-0.02, 0.02), y + ln * 0.5, 0.12 * g * 1.2 + ln), 0.022, 0.0, c.bone, 5, false)
	# the chest has burst: ribs splayed around a festering wound, something sick glowing deep in it
	ell(s, Vector3(-0.07 * g, 0.15, -0.098 * g * 1.2), Vector3(0.08, 0.1, 0.045) * g, P(C_FLESH, 0.5), Vector3(0, 0.4, 0), 8, 5, 0.25)
	ell(s, Vector3(-0.07 * g, 0.15, -0.104 * g * 1.2), Vector3(0.068, 0.088, 0.042) * g, muscle, Vector3(0, 0.4, 0), 8, 5, 0.18)
	ell(s, Vector3(-0.07 * g, 0.15, -0.112 * g * 1.2), Vector3(0.05, 0.066, 0.036) * g, P(C_DARK, 0.4), Vector3(0, 0.4, 0), 7, 4, 0.15)
	ell(s, Vector3(-0.07 * g, 0.15, -0.115 * g * 1.2), Vector3(0.024, 0.03, 0.03) * g, core, Vector3(0, 0.4, 0), 6, 4, 0.2)
	for i in 5:
		var ry := 0.06 + i * 0.042
		seg(s, Vector3(-0.15 * g, ry, -0.1 * g), Vector3(-0.1 * g - 0.03, ry + 0.02, -0.19 * g - 0.03 * sin(i * 1.3)), 0.012, 0.007, c.bone, [], 4)
		seg(s, Vector3(0.005, ry, -0.14 * g), Vector3(-0.04 * g, ry + 0.02, -0.2 * g - 0.03 * cos(i * 1.7)), 0.012, 0.007, c.bone, [], 4)
	# tumours, half sunk in the flesh in clusters, not balls stuck on it
	var ta0 := rng.randf_range(-2.4, 2.4)
	for i in 7:
		var a := ta0 + rng.randf_range(-0.7, 0.7)
		var rr2 := rng.randf_range(0.025, 0.055)
		ell(s, Vector3(sin(a) * 0.185 * g, rng.randf_range(0.12, 0.34), -cos(a) * 0.125 * g), Vector3(rr2 * 1.2, rr2 * 0.8, rr2 * 0.7), sk, Vector3(0, -a, rng.randf_range(-0.6, 0.6)), 7, 4, 0.35)
	ell(t, Vector3(0, -0.04, 0.005), Vector3(0.158 * g, 0.1, 0.113 * g), tarp)
	_strips(t, Vector3(0, -0.04, 0), 0.158 * g, 0.115 * g, 10, 0.1, 0.3, 0.1, tarp, rng)
	for side: float in [-1.0, 1.0]:
		var sfx := "l" if side < 0.0 else "r"
		var fore: Node3D = parts["fore_" + sfx]
		var arm: Node3D = parts["arm_" + sfx]
		var club := side > 0.0
		_k_arm(parts, side, sk, sk, {"r": 1.9 if club else 1.5, "rf": 2.6 if club else 1.5, "lo_end": c.ext})
		# muscle swollen in long slabs down the arm, the skin splitting over it in raw tears
		ell(arm, Vector3(side * 0.01, -0.16, -0.014), Vector3(0.056, 0.15, 0.054) * (1.25 if club else 1.0), sk, Vector3(0, 0, side * 0.08), 8, 5, 0.04)
		ell(arm, Vector3(side * 0.03, -0.1, 0.02), Vector3(0.05, 0.13, 0.05) * (1.2 if club else 1.0), sk, Vector3(0, 0, side * -0.12), 8, 5, 0.04)
		for k in 2:
			var tp := Vector3(side * (0.045 + k * 0.012) * (1.25 if club else 1.0), -0.1 - k * 0.09, -0.03 + k * 0.05)
			ell(arm, tp, Vector3(0.012, 0.05, 0.014), P(C_FLESH, 0.45), Vector3(0, 0, side * 0.2), 6, 3, 0.2)
			ell(arm, tp + Vector3(side * 0.003, 0, 0), Vector3(0.007, 0.04, 0.012), muscle, Vector3(0, 0, side * 0.2), 5, 3)
		if club:
			# the right arm has grown into a knotted club of bone and scar
			ell(fore, Vector3(0, -fa - 0.05, 0.0), Vector3(0.085, 0.11, 0.08), sk, Vector3.ZERO, 9, 5, 0.18)
			ell(fore, Vector3(0, -fa * 0.5, -0.02), Vector3(0.07, 0.12, 0.06), muscle, Vector3.ZERO, 7, 4, 0.12)
			for i in 7:
				var b := Vector3(rng.randf_range(-0.05, 0.05), -fa - rng.randf_range(-0.05, 0.12), rng.randf_range(-0.05, 0.05))
				cy(fore, b, b + Vector3(b.x * 8.0, -0.6, b.z * 8.0).normalized() * rng.randf_range(0.05, 0.1), 0.02, 0.0, c.bone, 5, false)
		else:
			_k_hand(fore, side, -fa, sk, 1.6, c.ext, 0.03)
			# a shackle and a length of the chain that once held it
			cy(fore, Vector3(0, -fa + 0.05, 0), Vector3(0, -fa + 0.01, 0), 0.048, 0.048, iron, 8)
			rope(fore, [Vector3(0.045, -fa + 0.03, 0), Vector3(0.06, -fa - 0.06, 0.01), Vector3(0.05, -fa - 0.15, 0.0), Vector3(0.065, -fa - 0.24, 0.02)], 0.012, 0.012, iron, 4)
		var shin: Node3D = parts["shin_" + sfx]
		_k_leg(parts, side, sk, sk, {"r": 1.5, "rl": 1.45, "lo_end": c.ext})
		_k_foot(shin, -sn, c.ext, "bare", [], 1.4)
	_k_skull(parts, sk, {"rng": rng, "dark": c.dark, "sock": c.sock, "lip": c.lip, "tooth": c.tooth, "gore": c.gore, "nose": "hole", "neck": 1.9, "teeth": 8, "jaw_len": 1.25, "ears": 0.6, "gap": 3,
		"brow": 0.007, "eye_d": 0.014, "blood": 1.0, "tear": 1.0})
	_k_eyes(parts, Color(0.85, 0.6, 0.28), 1.0, 0.0026)
	var jaw: Node3D = parts.jaw
	for side: float in [-1.0, 1.0]:
		# tusks of overgrown bone pushing up out of the jaw
		cy(jaw, Vector3(side * 0.028, -0.035, -0.09), Vector3(side * 0.034, 0.012, -0.1), 0.007, 0.0, c.tooth, 5, false)
	ell(jaw, Vector3(0, -0.055, -0.088), Vector3(0.04, 0.024, 0.024), c.blood, Vector3.ZERO, 6, 3)
	parts.head_mesh = parts.head
	parts.pose = {"style": "brute", "hunch": 0.6, "thigh": 0.26, "shin": -0.48, "splay": 0.1, "lean": 0.18, "lean_run": 0.18, "head_x": 0.04, "head_z": 0.1, "tilt": 0.12,
		"limp": 0.2, "limp_side": -1.0, "stride": 1.0, "knee": 0.7, "step": 0.5, "bob": 0.05, "sway": 0.14, "jaw": 0.4,
		"arm_l": Vector3(0.3, 0, -0.3), "arm_r": Vector3(0.4, 0, 0.35), "elb_l": 0.45, "elb_r": 0.35, "reach_l": 0.75, "reach_r": 0.85, "lead": 1.0, "atk": 2.6}
	return parts

# The Gaunt: blind, bone-white, far too long in the limb. It hunts by sound.
static func _gaunt(_rng: RandomNumberGenerator) -> Dictionary:
	var sk := PR(Color(0.6, 0.59, 0.56), 0.5, 0.8)
	var rib := PR(Color(0.66, 0.65, 0.61), 0.5, 0.8)
	var ext := PR(Color(0.28, 0.25, 0.26), 0.6)
	var dark := P(C_DARK, 0.95)
	var gore := P(C_BLOOD, 0.45)
	var tooth := P(Color(0.78, 0.74, 0.62), 0.35)
	var parts := _rig({"h": 1.2, "g": 0.66, "sw": 0.95, "arm": 1.85, "leg": 1.3, "head": 0.95, "neck_y": 0.44, "neck_z": -0.03})
	parts.kind = "gaunt"
	var m: Dictionary = parts.m
	var g: float = m.g
	var fa: float = m.fa
	var sn: float = m.sn
	var t: Node3D = parts.torso
	_k_torso(parts, sk, {"belly": 0.6, "chest": 1.0, "ribs": true, "rib": rib, "backbone": true})
	for side: float in [-1.0, 1.0]:
		ell(t, Vector3(side * 0.1 * g, 0.02, -0.04 * g), Vector3(0.045, 0.04, 0.035), rib, Vector3(0, 0, side * 0.5), 6, 3)
		var sfx := "l" if side < 0.0 else "r"
		var fore: Node3D = parts["fore_" + sfx]
		_k_arm(parts, side, sk, sk, {"r": 0.62, "rf": 0.56, "lo_end": ext})
		# three long hooked fingers
		ell(fore, Vector3(0, -fa - 0.04, 0.002), Vector3(0.026, 0.045, 0.014), ext, Vector3.ZERO, 6, 4)
		for i in 3:
			var fx := -0.018 + i * 0.018
			var a := Vector3(fx, -fa - 0.07, 0.002)
			var b := Vector3(fx * 1.6, -fa - 0.17, 0.02)
			var c2 := Vector3(fx * 1.9, -fa - 0.25, 0.07)
			seg(fore, a, b, 0.008, 0.007, ext, [], 4)
			seg(fore, b, c2, 0.007, 0.005, ext, [], 4)
			cy(fore, c2, c2 + Vector3(0, -0.03, 0.06), 0.006, 0.0, tooth, 4, false)
		var shin: Node3D = parts["shin_" + sfx]
		_k_leg(parts, side, sk, sk, {"r": 0.62, "rl": 0.58, "lo_end": ext})
		ell(shin, Vector3(0, -sn - 0.066, -0.06), Vector3(0.03, 0.026, 0.13), ext, Vector3.ZERO, 7, 4)
		for i in 3:
			cy(shin, Vector3(-0.018 + i * 0.018, -sn - 0.07, -0.17), Vector3(-0.02 + i * 0.02, -sn - 0.085, -0.22), 0.007, 0.0, tooth, 4, false)
	# head: a long eyeless skull, skin grown over the sockets, a mouth that opens too far
	var head: Node3D = parts.head
	seg(head, Vector3(0, -0.05, 0.014), Vector3(0, 0.07, 0.0), 0.032, 0.03, sk, [], 7)
	for side: float in [-1.0, 1.0]:
		seg(head, Vector3(side * 0.018, -0.055, -0.03), Vector3(side * 0.05, 0.09, 0.02), 0.009, 0.008, rib, [], 4)
	ell(head, Vector3(0, 0.15, 0.04), Vector3(0.072, 0.082, 0.13), sk, Vector3(0.25, 0, 0), 10, 6)
	ell(head, Vector3(0, 0.12, -0.05), Vector3(0.058, 0.055, 0.07), sk, Vector3.ZERO, 9, 5)
	ell(head, Vector3(0, 0.16, -0.085), Vector3(0.06, 0.02, 0.03), rib, Vector3.ZERO, 8, 4)
	for side: float in [-1.0, 1.0]:
		# shallow dents where the eyes were
		ell(head, Vector3(side * 0.03, 0.14, -0.098), Vector3(0.016, 0.012, 0.008), P(Color(0.45, 0.43, 0.42), 0.6), Vector3.ZERO, 6, 3)
		ell(head, Vector3(side * 0.008, 0.113, -0.117), Vector3(0.004, 0.011, 0.004), dark, Vector3.ZERO, 4, 3)
		# great ragged ears, cupped forward: thin veined membranes of skin with a gristle rim
		var e0 := Vector3(side * 0.068, 0.13, 0.02)
		var eu := Vector3(side * 0.5, 0.82, 0.28).normalized()
		var en := Vector3(side * 0.4, 0.0, -1.0).normalized()
		_membrane(head, e0, eu, en.cross(eu).normalized(), 0.17, 0.06, 0.022, sk, PR(Color(0.42, 0.36, 0.36), 0.5, 0.8), rib, side)
	ell(head, Vector3(0, 0.09, -0.07), Vector3(0.048, 0.014, 0.05), dark, Vector3.ZERO, 7, 3)
	for i in 11:
		var a2 := (i / 10.0 - 0.5) * 2.0
		var tp := Vector3(sin(a2) * 0.05, 0.088, -0.07 - cos(a2) * 0.05)
		cy(head, tp, tp + Vector3(0, -0.022 - 0.014 * absf(sin(i * 1.7)), -0.004), 0.0045, 0.0, tooth, 4, false)
	var jaw := _pivot(head, Vector3(0, 0.095, 0.0), "jaw")
	parts.jaw = jaw
	for side: float in [-1.0, 1.0]:
		seg(jaw, Vector3(side * 0.058, 0.0, 0.012), Vector3(side * 0.03, -0.05, -0.1), 0.012, 0.011, sk, [], 5)
	ell(jaw, Vector3(0, -0.05, -0.108), Vector3(0.03, 0.015, 0.02), sk, Vector3.ZERO, 7, 4)
	ell(jaw, Vector3(0, -0.036, -0.06), Vector3(0.04, 0.01, 0.055), P(Color(0.2, 0.03, 0.04), 0.4), Vector3.ZERO, 7, 3)
	for i in 10:
		var a3 := (i / 9.0 - 0.5) * 1.8
		var bp := Vector3(sin(a3) * 0.042, -0.038, -0.065 - cos(a3) * 0.048)
		cy(jaw, bp, bp + Vector3(0, 0.02 + 0.012 * absf(sin(i * 2.3)), -0.003), 0.0045, 0.0, tooth, 4, false)
	ell(jaw, Vector3(0, -0.06, -0.1), Vector3(0.03, 0.02, 0.02), gore, Vector3.ZERO, 6, 3)
	parts.head_mesh = head
	parts.head_center = Vector3(0, 0.14, 0.0)
	parts.pose = {"style": "gaunt", "hunch": 0.25, "lean": 0.1, "head_x": 0.0, "stride": 1.0, "knee": 0.8, "step": 0.9, "bob": 0.03, "sway": 0.05, "jaw": 0.5, "jaw_max": 1.3,
		"arm_l": Vector3(0.1, 0, -0.15), "arm_r": Vector3(0.1, 0, 0.15), "elb_l": 0.3, "elb_r": 0.3, "atk": 2.4}
	return parts

# A thin curved membrane (ears, webbing): a leaf of skin from base along `up`, `w` wide across
# `across`, cupped toward its front by `cup`; the front and back faces painted apart, veins
# fanning out from the root and a thicker rim of gristle along the outer edge.
static func _membrane(p: Node3D, base: Vector3, up: Vector3, across: Vector3, h: float, w: float, cup: float, front: Array, back: Array, rim: Array, side := 1.0) -> void:
	var bd := _bd(p)
	var nrm0 := up.cross(across).normalized() * side
	var nu := 6
	var nv := 5
	var pts := []
	for j in nu:
		var u := float(j) / (nu - 1)
		var ww := w * sin(PI * (0.12 + 0.88 * u)) * (1.0 - u * 0.3) + w * 0.12 * (1.0 - u)
		for i in nv:
			var v := float(i) / (nv - 1) * 2.0 - 1.0
			pts.append(base + up * h * u + across * ww * v - nrm0 * cup * (1.0 - v * v) * (0.4 + u) + nrm0 * 0.012 * sin(u * 7.0 + v * 2.0) * u)
	for face: float in [1.0, -1.0]:
		var b0 := bd.v.size()
		for j in nu:
			for i in nv:
				var du: Vector3 = (pts[mini(j + 1, nu - 1) * nv + i] as Vector3) - (pts[maxi(j - 1, 0) * nv + i] as Vector3)
				var dv: Vector3 = (pts[j * nv + mini(i + 1, nv - 1)] as Vector3) - (pts[j * nv + maxi(i - 1, 0)] as Vector3)
				var n := du.cross(dv)
				n = n.normalized() if n.length_squared() > 1e-14 else nrm0
				if n.dot(nrm0) < 0.0:
					n = -n
				bd.v.append(pts[j * nv + i])
				bd.n.append(-n * face)
				var pa: Array = front if face > 0.0 else back
				bd.c.append(pa[0])
				bd.u.append(pa[1])
		for j in nu - 1:
			for i in nv - 1:
				_t(bd, b0 + j * nv + i, b0 + j * nv + i + 1, b0 + (j + 1) * nv + i + 1)
				_t(bd, b0 + j * nv + i, b0 + (j + 1) * nv + i + 1, b0 + (j + 1) * nv + i)
	var vein := [Color((front[0] as Color).r * 0.6, (front[0] as Color).g * 0.45, (front[0] as Color).b * 0.5, 0.6), front[1]]
	for k in 3:
		var tgt: Vector3 = pts[(nu - 1 - (k % 2)) * nv + 1 + k]
		seg(p, base + up * h * 0.08, tgt.lerp(base, 0.12) - nrm0 * 0.002, 0.0022, 0.001, vein, [], 3)
	var edge := []
	for j in nu:
		edge.append(pts[j * nv + nv - 1])
	rope(p, edge, 0.0045, 0.0015, rim, 4)

# ================= beasts =================
# Fur as ragged tufts lying along the body: each tuft is a tapered card rooted on the
# ellipsoid (c, r), flowing along `bias` and lifting off the skin by `lift` (hackles lift high).
static func _fur(p: Node3D, c: Vector3, r: Vector3, n: int, ln: float, fur: Array, tipc: Array, rng: RandomNumberGenerator, bias := Vector3.ZERO, lift := 0.35, clump := 0.0) -> void:
	var bd := _bd(p)
	var flow := bias.normalized() if bias.length() > 0.01 else Vector3(0, -1, 0.3).normalized()
	var ir := Vector3(1.0 / maxf(r.x, 0.001), 1.0 / maxf(r.y, 0.001), 1.0 / maxf(r.z, 0.001))
	for i in n:
		var u := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 1), rng.randf_range(-1, 1)).normalized()
		var a := c + u * r
		var nrm := (u * ir).normalized()
		var d := flow - nrm * flow.dot(nrm)
		if d.length() < 0.05:
			d = nrm.cross(Vector3.RIGHT)
		d = (d.normalized() + nrm * lift * rng.randf_range(0.5, 1.5)).normalized()
		var sd := d.cross(nrm).normalized()
		var sd2 := d.cross(sd).normalized()
		var ll := ln * rng.randf_range(0.55, 1.1)
		var w := ll * rng.randf_range(0.45, 0.65) * (1.0 - 0.15 * clump)
		var b0 := a - d * 0.008 - nrm * (0.004 + 0.006 * clump)
		var tip := b0 + d * ll + sd * rng.randf_range(-0.2, 0.2) * ll
		var root_c: Color = tipc[0]
		var tip_c: Color = (fur[0] as Color).lightened(0.1)
		tip_c.a = (fur[0] as Color).a
		if clump > 0.0:
			# a matted clump rather than a spike: broad, blunt, lying close along the coat and sagging
			# toward the tip, shaded with the coat's own normal so it never flashes pale off the body
			tip -= nrm * ll * 0.16 * clump
			var mid := b0.lerp(tip, 0.5) + nrm * ll * 0.025
			var wm := w * 0.5
			var wt := w * (0.1 + 0.1 * clump)
			var mid_c := root_c.lerp(fur[0] as Color, 0.6)
			mid_c.a = tip_c.a
			var rows := [[b0 - sd * w * 0.5, b0 + sd * w * 0.5, root_c], [mid - sd * wm, mid + sd * wm, mid_c], [tip - sd * wt, tip + sd * wt, tip_c.darkened(0.08)]]
			for s2: float in [1.0, -1.0]:
				var base := bd.v.size()
				for row in rows:
					for k in 2:
						bd.v.append(row[k])
						bd.n.append(nrm)
						bd.c.append(row[2])
						bd.u.append(fur[1])
				for k in 2:
					var o := base + k * 2
					if s2 > 0.0:
						_t(bd, o, o + 1, o + 3)
						_t(bd, o, o + 3, o + 2)
					else:
						_t(bd, o, o + 3, o + 1)
						_t(bd, o, o + 2, o + 3)
			continue
		# a tapered tuft seen from any side: two cards crossed along it, dark at the root where it
		# grows out of the coat, catching the light toward the tip
		var cards := [[b0 - sd * w * 0.5, b0 + sd * w * 0.5, tip + sd * w * 0.12, tip - sd * w * 0.08],
			[b0 - sd2 * w * 0.32, b0 + sd2 * w * 0.32, tip + sd2 * w * 0.08, tip - sd2 * w * 0.06]]
		for quad in cards:
			for s2: float in [1.0, -1.0]:
				var base := bd.v.size()
				for k in 4:
					bd.v.append(quad[k])
					bd.n.append((nrm * 0.7 + d * 0.3).normalized() * s2)
					bd.c.append(root_c if k < 2 else tip_c)
					bd.u.append(fur[1])
				_t(bd, base, base + 1, base + 2)
				_t(bd, base, base + 2, base + 3)

static func _wolfman(rng: RandomNumberGenerator) -> Dictionary:
	var fc: Color = [Color(0.19, 0.16, 0.13), Color(0.25, 0.24, 0.22), Color(0.14, 0.13, 0.12)][rng.randi() % 3]
	var fur := PR(fc, 1.0, 0.5)
	var tipc := P(fc.darkened(0.28), 1.0)
	var pale := P(fc.lightened(0.18).lerp(Color(0.42, 0.37, 0.31), 0.25), 1.0)
	var under := PR(fc.lightened(0.08).lerp(Color(0.36, 0.3, 0.25), 0.2), 1.0, 0.5)
	var skinp := PR(Color(0.16, 0.12, 0.11), 0.7)
	var claw := P(Color(0.74, 0.7, 0.6), 0.35)
	var tooth := P(Color(0.8, 0.77, 0.66), 0.3)
	var dark := P(C_DARK, 0.9)
	var gore := P(C_BLOOD, 0.45)
	var parts := _rig({"h": 1.16, "g": 1.18, "sw": 1.25, "arm": 1.2, "leg": 1.0, "head": 1.05, "neck_y": 0.375, "neck_z": -0.07})
	parts.kind = "wolf"
	var m: Dictionary = parts.m
	var g: float = m.g
	var fa: float = m.fa
	var sn: float = m.sn
	var s: Node3D = parts.spine
	var t: Node3D = parts.torso
	_k_torso(parts, fur, {"belly": 0.78, "chest": 1.22})
	ell(s, Vector3(0, 0.13, -0.085 * g), Vector3(0.11, 0.14, 0.06) * g, under, Vector3(-0.1, 0, 0), 8, 5)
	ell(t, Vector3(0, 0.08, -0.06 * g), Vector3(0.085, 0.12, 0.05) * g, under, Vector3.ZERO, 7, 4)
	for side: float in [-1.0, 1.0]:
		ell(s, Vector3(side * 0.13 * g, 0.31, 0.035), Vector3(0.095, 0.085, 0.095) * g, fur, Vector3(0, 0, side * -0.5), 8, 5, 0.05)
	# the hunched mass of a beast's shoulders: a slab of muscle and fur behind the neck that the head
	# hangs forward from
	ell(s, Vector3(0, 0.3, 0.075 * g), Vector3(0.16 * g, 0.115, 0.105 * g), fur, Vector3(0.55, 0, 0), 9, 5, 0.06)
	for side: float in [-1.0, 1.0]:
		ell(s, Vector3(side * 0.1 * g, 0.26, 0.06 * g), Vector3(0.09, 0.12, 0.08) * g, fur, Vector3(0.3, 0, side * -0.3), 8, 5, 0.05)
	# hackles: a ragged mane over the neck and shoulders, on its own pivot so it can bristle up when
	# the thing is hunting
	var hk := _pivot(s, Vector3(0, 0.33, 0.06), "hackles")
	_fur(hk, Vector3(0, 0.02, 0.0), Vector3(0.19 * g, 0.07, 0.1), 68, 0.156, fur, tipc, rng, Vector3(0, 0.45, 1.0), 0.5, 1.0)
	parts.hackles = hk
	_fur(s, Vector3(0, 0.18, 0.12 * g), Vector3(0.11 * g, 0.17, 0.03), 31, 0.117, fur, tipc, rng, Vector3(0, -0.3, 1.0), 0.45, 1.0)
	_fur(t, Vector3(0, 0.06, 0.1 * g), Vector3(0.1 * g, 0.12, 0.03), 17, 0.098, fur, tipc, rng, Vector3(0, -0.6, 1.0), 0.25, 1.0)
	# the coat over the chest and flanks hangs shaggy and matted
	_fur(s, Vector3(0, 0.2, -0.1 * g), Vector3(0.14 * g, 0.13, 0.05), 37, 0.098, under, pale, rng, Vector3(0, -1.0, -0.2), 0.2, 1.0)
	for side: float in [-1.0, 1.0]:
		_fur(s, Vector3(side * 0.15 * g, 0.12, 0.0), Vector3(0.035, 0.13, 0.1 * g), 20, 0.098, fur, tipc, rng, Vector3(side * 0.2, -1.0, 0.3), 0.2, 1.0)
		_fur(t, Vector3(side * 0.12 * g, 0.06, 0.0), Vector3(0.03, 0.1, 0.09 * g), 10, 0.091, fur, tipc, rng, Vector3(side * 0.2, -1.0, 0.2), 0.2, 1.0)
	for side: float in [-1.0, 1.0]:
		var sfx := "l" if side < 0.0 else "r"
		var fore: Node3D = parts["fore_" + sfx]
		var arm: Node3D = parts["arm_" + sfx]
		_k_arm(parts, side, fur, fur, {"r": 1.4, "rf": 1.25, "lo_end": skinp})
		_fur(fore, Vector3(0, -0.1, 0.03), Vector3(0.035, 0.1, 0.03), 15, 0.104, fur, tipc, rng, Vector3(0, -0.4, 1.0), 0.35, 1.0)
		_fur(arm, Vector3(side * 0.03, -0.08, 0.02), Vector3(0.06, 0.11, 0.055), 24, 0.098, fur, tipc, rng, Vector3(side * 0.3, -0.8, 0.5), 0.25, 1.0)
		_k_hand(fore, side, -fa, skinp, 1.45, [], 0.06, claw)
		# a canine hind leg: the thigh angled forward, the shank swept far back to a hock high off the
		# ground, then a long near-vertical foot standing up on the toes. Modelled in the stance the
		# rig holds it in (thigh 0.45, knee -0.85) and carried into the shin's own frame.
		var leg: Node3D = parts["leg_" + sfx]
		var shin: Node3D = parts["shin_" + sfx]
		var th: float = m.th
		var W := Basis.from_euler(Vector3(0.4, 0, 0))
		var hock := W * Vector3(0, -0.165, 0.25)
		var paw := W * Vector3(0, -0.487, 0.202)
		var fwd := W * Vector3(0, 0, -1)
		var dn := W * Vector3(0, -1, 0)
		seg(leg, Vector3(0, -0.01, 0.01), Vector3(0, -th + 0.015, 0), 0.1, 0.06, fur, [], 9)
		# a heavy canine ham behind the thigh bone, and the calf bunched high on the shank
		ell(leg, Vector3(0, -0.12, 0.045), Vector3(0.085, 0.17, 0.11), fur, Vector3(0.15, 0, 0), 9, 5)
		ell(shin, hock * 0.25 + Vector3(0, 0.0, 0.035), Vector3(0.05, 0.085, 0.055), fur, Vector3(-0.7, 0, 0), 7, 4)
		ell(shin, Vector3(0, 0.0, -0.008), Vector3(0.048, 0.05, 0.05), fur, Vector3.ZERO, 7, 4)
		seg(shin, Vector3(0, 0.01, 0.0), hock, 0.058, 0.03, fur, [], 8)
		ell(shin, hock * 0.4 + Vector3(0, 0, 0.02), Vector3(0.042, 0.1, 0.046), fur, Vector3(-0.55, 0, 0), 7, 4)
		ell(shin, hock + W * Vector3(0, 0.012, 0.022), Vector3(0.02, 0.028, 0.02), skinp, Vector3.ZERO, 6, 4)
		seg(shin, hock, paw, 0.034, 0.025, fur, skinp, 7)
		_fur(shin, hock * 0.45 + Vector3(0, 0, 0.04), Vector3(0.03, 0.09, 0.03), 14, 0.091, fur, tipc, rng, Vector3(0, -0.4, 1.0), 0.35, 1.0)
		_fur(leg, Vector3(0, -0.12, 0.04), Vector3(0.075, 0.14, 0.085), 24, 0.098, fur, tipc, rng, Vector3(0, -1.0, 0.4), 0.2, 1.0)
		# up on the toes: a heavy pad, the toes splayed forward, claws dug into the ground
		ell(shin, paw + dn * 0.014 + fwd * 0.03, Vector3(0.04, 0.024, 0.06), skinp, Vector3(0.4, 0, 0), 7, 4)
		for i in 3:
			var tb2 := paw + dn * 0.02 + fwd * 0.07 + Vector3(-0.024 + i * 0.024, 0, 0)
			cy(shin, tb2, tb2 + fwd * 0.05 + dn * 0.025 + Vector3((i - 1) * 0.008, 0, 0), 0.009, 0.0, claw, 4, false)
		m.fy = 0.446
		m.fz = -0.015
	# head: long muzzle, heavy brow, torn ears, a jaw full of fangs
	var head: Node3D = parts.head
	var hs: float = m.hs
	seg(head, Vector3(0, -0.05, 0.02), Vector3(0, 0.07, 0.01) * hs, 0.075, 0.062, fur, [], 8)
	_fur(head, Vector3(0, 0.01, 0.03), Vector3(0.075, 0.06, 0.06), 34, 0.13, fur, tipc, rng, Vector3(0, -0.3, 1.0), 0.5, 1.0)
	ell(head, Vector3(0, 0.15, 0.02) * hs, Vector3(0.082, 0.078, 0.095) * hs, fur, Vector3.ZERO, 10, 6)
	_fur(head, Vector3(0, 0.17, 0.04) * hs, Vector3(0.07, 0.06, 0.08) * hs, 10, 0.06, fur, tipc, rng, Vector3(0, 0.1, 1.0), 0.3, 1.0)
	# a long, heavy muzzle: wide at the root, flat across the top
	seg(head, Vector3(0, 0.125, -0.06) * hs, Vector3(0, 0.1, -0.245) * hs, 0.056 * hs, 0.03 * hs, fur, [], 8, 0.85)
	ell(head, Vector3(0, 0.168, -0.07) * hs, Vector3(0.07, 0.022, 0.035) * hs, tipc, Vector3(0.3, 0, 0), 8, 4)
	ell(head, Vector3(0, 0.108, -0.277) * hs, Vector3(0.021, 0.016, 0.015) * hs, dark, Vector3.ZERO, 6, 4)
	for side: float in [-1.0, 1.0]:
		ell(head, Vector3(side * 0.034, 0.15, -0.088) * hs, Vector3(0.017, 0.011, 0.012) * hs, dark, Vector3(0, 0, side * 0.35), 6, 3)
		# ruffs of fur swept back off the cheeks
		_fur(head, Vector3(side * 0.06, 0.11, -0.04) * hs, Vector3(0.02, 0.03, 0.04) * hs, 5, 0.07, fur, tipc, rng, Vector3(side * 0.6, -0.2, 1.0), 0.3, 1.0)
		# ears: flattened back, ragged, one notched
		var e0 := Vector3(side * 0.055, 0.2, 0.03) * hs
		var tip := e0 + Vector3(side * 0.04, 0.085, 0.05) * hs
		qd(head, e0 + Vector3(0, 0.0, -0.028) * hs, e0 + Vector3(side * 0.01, -0.01, 0.03) * hs, tip, tip + Vector3(0, -0.01, -0.012) * hs, fur)
		qd(head, e0 + Vector3(side * -0.004, 0.006, -0.018) * hs, e0 + Vector3(side * 0.004, -0.002, 0.018) * hs, tip - Vector3(side * 0.008, 0.02, 0.008) * hs, tip - Vector3(side * 0.008, 0.026, 0.016) * hs, skinp)
		# upper lip curled off the canines
		ell(head, Vector3(side * 0.032, 0.09, -0.175) * hs, Vector3(0.012, 0.012, 0.075) * hs, skinp, Vector3.ZERO, 5, 3)
		cy(head, Vector3(side * 0.024, 0.088, -0.238) * hs, Vector3(side * 0.026, 0.05, -0.242) * hs, 0.007 * hs, 0.0, tooth, 5, false)
		for i in 4:
			cy(head, Vector3(side * 0.031, 0.086, -0.205 + i * 0.032) * hs, Vector3(side * 0.032, 0.066, -0.205 + i * 0.032) * hs, 0.005 * hs, 0.0, tooth, 4, false)
	var jaw := _pivot(head, Vector3(0, 0.092, -0.03) * hs, "jaw")
	parts.jaw = jaw
	seg(jaw, Vector3(0, -0.015, -0.01) * hs, Vector3(0, -0.03, -0.205) * hs, 0.036 * hs, 0.02 * hs, fur, [], 7, 0.6)
	ell(jaw, Vector3(0, -0.012, -0.11) * hs, Vector3(0.022, 0.006, 0.088) * hs, P(Color(0.3, 0.06, 0.07), 0.35), Vector3.ZERO, 6, 3)
	for side: float in [-1.0, 1.0]:
		cy(jaw, Vector3(side * 0.018, -0.018, -0.2) * hs, Vector3(side * 0.02, 0.016, -0.204) * hs, 0.006 * hs, 0.0, tooth, 5, false)
		for i in 4:
			cy(jaw, Vector3(side * 0.022, -0.014, -0.17 + i * 0.03) * hs, Vector3(side * 0.023, 0.004, -0.17 + i * 0.03) * hs, 0.0045 * hs, 0.0, tooth, 4, false)
	ell(jaw, Vector3(0, -0.035, -0.18) * hs, Vector3(0.02, 0.012, 0.03) * hs, gore, Vector3.ZERO, 5, 3)
	# eyeshine: the one place a werewolf glows, and only a little
	_k_eyes(parts, Color(0.95, 0.6, 0.14), 1.1, 0.0036, 0.034, 0.149, -0.099)
	var tail := _pivot(parts.hips, Vector3(0, 0.02, 0.1), "tail")
	rope(tail, [Vector3(0, 0, 0), Vector3(0, -0.08, 0.16), Vector3(0, -0.22, 0.28), Vector3(0, -0.4, 0.36)], 0.045, 0.02, fur, 6)
	_fur(tail, Vector3(0, -0.2, 0.26), Vector3(0.035, 0.17, 0.11), 51, 0.078, fur, tipc, rng, Vector3(0, -0.7, 0.6), 0.12, 1.0)
	parts.tail = tail
	parts.head_mesh = head
	parts.pose = {"style": "wolf", "hunch": 0.5, "lean": 0.22, "lean_run": 0.2, "head_x": 0.05, "stride": 1.05, "knee": 0.8, "step": 0.8, "bob": 0.04, "sway": 0.06, "jaw": 0.45, "jaw_max": 1.0,
		"thigh": 0.45, "shin": -0.85, "ws": 0.5,
		"arm_l": Vector3(0.4, 0, -0.38), "arm_r": Vector3(0.4, 0, 0.38), "elb_l": 0.85, "elb_r": 0.85, "reach_l": 1.0, "reach_r": 1.0, "atk": 2.2}
	return parts

static func _vampire(rng: RandomNumberGenerator) -> Dictionary:
	var sk := PR(Color(0.38, 0.37, 0.4), 0.62, 0.8)
	var ext := PR(Color(0.27, 0.25, 0.29), 0.55)
	var nail := P(Color(0.1, 0.07, 0.08), 0.35)
	var cc: Color = [Color(0.19, 0.175, 0.18), Color(0.19, 0.11, 0.1), Color(0.16, 0.17, 0.2)][rng.randi() % 3]
	# heavy wool (rot 0.56: the shader folds, wears and weaves it)
	var coat := PR(cc, 0.85, 0.56)
	# the lining gone the colour of old blood, the hem caked in road dirt
	var lining := PR(cc.lerp(Color(0.36, 0.05, 0.05), 0.7), 0.55, 0.5)
	var mud := PR(cc.lerp(Color(0.2, 0.17, 0.12), 0.6), 0.95, 0.5)
	var pant := PR(Color(0.08, 0.08, 0.085), 0.9, 0.5)
	var dark := P(C_DARK, 0.95)
	var blood := P(C_GORE, 0.3)
	var tooth := P(Color(0.64, 0.6, 0.5), 0.3)
	var parts := _rig({"h": 1.07, "g": 0.86, "sw": 1.02, "arm": 1.14, "leg": 1.04, "neck_y": 0.41})
	parts.kind = "vampire"
	var m: Dictionary = parts.m
	var g: float = m.g
	var sx: float = m.sx
	var fa: float = m.fa
	var sn: float = m.sn
	var s: Node3D = parts.spine
	var t: Node3D = parts.torso
	_k_torso(parts, sk, {"belly": 0.74, "chest": 0.94})
	# a rotted greatcoat: shoulders and back intact, front hanging open over the ribs
	ell(s, Vector3(0, 0.15, 0.02), Vector3(0.175 * g, 0.2, 0.12 * g), coat, Vector3(-0.05, 0, 0), 10, 6)
	ell(s, Vector3(0, 0.29, 0.012), Vector3(sx + 0.03, 0.072, 0.1 * g), coat)
	for side: float in [-1.0, 1.0]:
		# lapels and the tall, torn collar
		qd(s, Vector3(side * 0.05, 0.36, -0.08 * g), Vector3(side * 0.15 * g, 0.3, -0.07 * g), Vector3(side * 0.17 * g, 0.02, -0.1 * g), Vector3(side * 0.07, 0.04, -0.13 * g), coat)
		qd(s, Vector3(side * 0.06, 0.34, -0.085 * g), Vector3(side * 0.1, 0.3, -0.1 * g), Vector3(side * 0.085, 0.14, -0.125 * g), Vector3(side * 0.06, 0.2, -0.12 * g), lining)
		qd(s, Vector3(side * 0.035, 0.36, 0.07), Vector3(side * 0.12, 0.35, 0.02), Vector3(side * 0.14, 0.47 + rng.randf_range(-0.03, 0.03), 0.03), Vector3(side * 0.04, 0.5, 0.09), coat)
	qd(s, Vector3(-0.04, 0.36, 0.07), Vector3(0.04, 0.36, 0.07), Vector3(0.04, 0.5, 0.09), Vector3(-0.04, 0.5, 0.09), coat)
	ell(t, Vector3(0, 0.08, 0.02), Vector3(0.14 * g, 0.16, 0.1 * g), coat)
	ell(t, Vector3(0, -0.04, 0.005), Vector3(0.156 * g, 0.105, 0.111 * g), pant)
	# coat tails in ribbons down to the shins, the lowest of them stiff with mud
	_strips(t, Vector3(0, 0.0, 0.01), 0.16 * g, 0.12 * g, 11, 0.35, 0.8, 0.12, coat, rng, PI * 0.06, PI * 0.94)
	_strips(t, Vector3(0, -0.4, 0.02), 0.17 * g, 0.13 * g, 8, 0.1, 0.3, 0.1, mud, rng, PI * 0.1, PI * 0.9)
	_strips(t, Vector3(0, 0.0, 0.0), 0.16 * g, 0.12 * g, 5, 0.25, 0.6, 0.09, coat, rng, PI * 1.03, PI * 1.32)
	_strips(t, Vector3(0, 0.0, 0.0), 0.16 * g, 0.12 * g, 5, 0.25, 0.6, 0.09, coat, rng, PI * 1.68, PI * 1.97)
	# moth-eaten and torn: ragged holes through the back of the coat
	for i in rng.randi_range(2, 4):
		var ha := rng.randf_range(2.2, 4.1)
		var hp := _on_ell(Vector3(0, 0.15, 0.02), Vector3(0.175 * g, 0.2, 0.12 * g), ha, rng.randf_range(0.04, 0.26), 1.0)
		ell(s, hp + Vector3(sin(ha), 0, -cos(ha)) * 0.002, Vector3(rng.randf_range(0.018, 0.035), rng.randf_range(0.02, 0.04), 0.006), PR(Color(0.06, 0.05, 0.05), 0.9, 0.5), Vector3(0, -ha, rng.randf_range(-0.6, 0.6)), 7, 3, 0.25)
	for side: float in [-1.0, 1.0]:
		var sfx := "l" if side < 0.0 else "r"
		var fore: Node3D = parts["fore_" + sfx]
		_k_arm(parts, side, coat, coat, {"r": 0.95, "rf": 0.9})
		_strips(fore, Vector3(0, -fa + 0.04, 0), 0.03, 0.03, 5, 0.03, 0.1, 0.04, coat, rng)
		# long spider fingers
		ell(fore, Vector3(0, -fa - 0.042, 0.002), Vector3(0.028, 0.046, 0.013), sk, Vector3.ZERO, 7, 4)
		for i in 4:
			var fx := -0.022 + i * 0.0147
			var a := Vector3(fx, -fa - 0.075, 0.002)
			var b := Vector3(fx * 1.5, -fa - 0.14, 0.014)
			var c2 := Vector3(fx * 1.75, -fa - 0.2, 0.05)
			seg(fore, a, b, 0.0075, 0.0065, sk, [], 4)
			seg(fore, b, c2, 0.0065, 0.005, sk, ext, 4)
			cy(fore, c2, c2 + Vector3(0, -0.02, 0.04), 0.0055, 0.0, nail, 4, false)
		seg(fore, Vector3(-side * 0.025, -fa - 0.03, 0.0), Vector3(-side * 0.05, -fa - 0.09, 0.016), 0.009, 0.006, sk, ext, 4)
		var shin: Node3D = parts["shin_" + sfx]
		_k_leg(parts, side, pant, pant, {"r": 0.92, "rl": 0.95})
		_strips(shin, Vector3(0, -sn + 0.08, 0), 0.04, 0.04, 5, 0.03, 0.09, 0.05, pant, rng)
		_k_foot(shin, -sn, ext, "bare")
	# thin dark hair dragged back off a high, bare forehead, painted on the head shell
	_k_skull(parts, sk, {"rng": rng, "dark": dark, "sock": P(Color(0.12, 0.08, 0.1), 0.8), "lip": P(Color(0.16, 0.06, 0.07), 0.4), "tooth": tooth, "gore": blood, "nose": "stub", "neck": 0.8, "teeth": 8, "fang": 0.045, "ears": 0.0, "gap": -1,
		"eyeball": P(Color(0.22, 0.05, 0.05), 0.25), "rotting": false, "blood": 0.85, "hollow": 0.008, "eye_d": 0.011, "hair": Color(0.07, 0.065, 0.065), "hair_style": 2, "bruise": Color(0.75, 0.68, 0.78)})
	var head: Node3D = parts.head
	for side: float in [-1.0, 1.0]:
		var e0 := Vector3(side * 0.078, 0.125, 0.012)
		qd(head, e0, e0 + Vector3(side * 0.012, 0.03, -0.012), e0 + Vector3(side * 0.045, 0.1, 0.03), e0 + Vector3(side * 0.006, 0.04, 0.03), sk)
	# deep-set red embers and a chin slick with someone else's blood
	_k_eyes(parts, Color(0.95, 0.12, 0.07), 1.7, 0.0032)
	ell(parts.jaw, Vector3(0, -0.05, -0.074), Vector3(0.03, 0.02, 0.018), blood, Vector3.ZERO, 6, 3)
	seg(head, Vector3(0.004, 0.04, -0.05), Vector3(-0.003, -0.03, -0.042), 0.01, 0.006, blood, [], 4, 0.5)
	var vc := Vector3(0, 0.15, -0.005)
	var vr := Vector3(0.165 * g * 0.94, 0.19, 0.118 * g * 0.94)
	for i in 3:
		var a := (i - 1) * 0.18 + rng.randf_range(-0.05, 0.05)
		seg(s, _on_ell(vc, vr, a, 0.3, 1.0), _on_ell(vc, vr, a * 1.2, 0.3 - rng.randf_range(0.08, 0.17), 1.0), 0.009, 0.004, blood, [], 4, 0.4)
	parts.pose = {"style": "vamp", "hunch": 0.3, "thigh": 0.12, "shin": -0.26, "lean": 0.1, "lean_run": 0.3, "head_x": -0.05, "head_z": rng.randf_range(-0.12, 0.12), "stride": 1.0, "knee": 0.9, "step": 0.75, "bob": 0.015, "sway": 0.03,
		"jaw": 0.3, "jaw_max": 0.9, "arm_l": Vector3(0.22, 0, -0.22), "arm_r": Vector3(0.2, 0, 0.24), "elb_l": 0.8, "elb_r": 0.95, "reach_l": 1.0, "reach_r": 1.0, "atk": 2.0}
	return parts

# ================= the living =================
# sun-cooked, filthy and underfed: nobody out here has a healthy colour
const HUMAN_SKINS := [Color(0.5, 0.39, 0.31), Color(0.42, 0.31, 0.24), Color(0.31, 0.24, 0.19), Color(0.54, 0.45, 0.37)]

# A bare human head with no face to speak of: something always covers it.
static func _k_head_plain(parts: Dictionary, sk: Array) -> void:
	var m: Dictionary = parts.m
	var hs: float = m.hs
	var head: Node3D = parts.head
	seg(head, Vector3(0, -0.05, 0.014), Vector3(0, 0.06 * hs, 0.006), 0.05, 0.045, sk, [], 7)
	ell(head, Vector3(0, 0.152, 0.012) * hs, Vector3(0.08, 0.09, 0.097) * hs, sk, Vector3.ZERO, 10, 6)
	ell(head, Vector3(0, 0.105, -0.036) * hs, Vector3(0.062, 0.066, 0.064) * hs, sk, Vector3.ZERO, 9, 5)
	for side: float in [-1.0, 1.0]:
		ell(head, Vector3(side * 0.083, 0.132, 0.01) * hs, Vector3(0.008, 0.022, 0.014) * hs, sk, Vector3.ZERO, 5, 3)

# Scrap rifle held in the right hand. Gun space: -z is the barrel, +y is up.
static func _scrap_gun(parts: Dictionary, rng: RandomNumberGenerator, style: String) -> void:
	var m: Dictionary = parts.m
	var fa: float = m.fa
	var fore: Node3D = parts.fore_r
	var gun := _pivot(fore, Vector3(0.0, -fa - 0.05, -0.035), "gun")
	gun.rotation.x = -PI * 0.5
	var steel := P(Color(0.16, 0.16, 0.17), 0.5, 0.0, 0.75)
	var worn := P(Color(0.3, 0.29, 0.28), 0.45, 0.0, 0.8)
	var rust := P(Color(0.32, 0.19, 0.12), 0.85, 0.0, 0.4)
	var wood := P(Color(0.26, 0.17, 0.1), 0.8)
	var tape := P(Color(0.36, 0.35, 0.3), 0.9)
	var brass := P(Color(0.6, 0.47, 0.2), 0.4, 0.0, 0.8)
	var ln := 0.0
	match style:
		"lmg":
			# King Gnasher's belt-fed monster
			bx(gun, Vector3(0.075, 0.11, 0.42), Vector3(0, 0.035, -0.1), steel, Vector3.ZERO, 0.01)
			bx(gun, Vector3(0.08, 0.02, 0.26), Vector3(0, 0.1, -0.1), worn, Vector3.ZERO, 0.005)
			bx(gun, Vector3(0.05, 0.09, 0.26), Vector3(0, 0.02, 0.24), wood, Vector3(0.06, 0, 0), 0.012)
			bx(gun, Vector3(0.056, 0.1, 0.02), Vector3(0, 0.012, 0.375), steel, Vector3(0.06, 0, 0), 0.004)
			bx(gun, Vector3(0.04, 0.11, 0.05), Vector3(0, -0.06, 0.02), wood, Vector3(0.3, 0, 0), 0.01)
			cy(gun, Vector3(0, 0.045, -0.3), Vector3(0, 0.045, -0.62), 0.036, 0.036, steel, 10)
			for i in 6:
				cy(gun, Vector3(0, 0.045, -0.34 - i * 0.045), Vector3(0, 0.045, -0.352 - i * 0.045), 0.04, 0.04, rust, 10)
			cy(gun, Vector3(0, 0.045, -0.62), Vector3(0, 0.045, -0.9), 0.019, 0.019, worn, 8)
			cy(gun, Vector3(0, 0.045, -0.9), Vector3(0, 0.045, -0.97), 0.03, 0.026, steel, 8)
			bx(gun, Vector3(0.14, 0.13, 0.16), Vector3(-0.1, -0.05, -0.12), P(Color(0.3, 0.32, 0.22), 0.7, 0.0, 0.3), Vector3.ZERO, 0.012)
			for i in 7:
				cy(gun, Vector3(-0.1 + i * 0.014, 0.02 + sin(i * 0.5) * 0.03, -0.14), Vector3(-0.1 + i * 0.014, 0.02 + sin(i * 0.5) * 0.03, -0.09), 0.006, 0.006, brass, 5)
			for side: float in [-1.0, 1.0]:
				seg(gun, Vector3(0, 0.0, -0.6), Vector3(side * 0.09, -0.2, -0.68), 0.008, 0.008, steel, [], 4)
			cy(gun, Vector3(0, 0.1, -0.2), Vector3(0, 0.16, -0.2), 0.008, 0.008, steel, 5)
			bx(gun, Vector3(0.02, 0.016, 0.14), Vector3(0, 0.165, -0.16), steel, Vector3.ZERO, 0.004)
			ln = 0.97
		"clean":
			# Haven issue: maintained, plain
			bx(gun, Vector3(0.045, 0.075, 0.26), Vector3(0, 0.03, -0.05), steel, Vector3.ZERO, 0.008)
			bx(gun, Vector3(0.04, 0.06, 0.22), Vector3(0, 0.02, 0.2), P(Color(0.2, 0.22, 0.17), 0.8), Vector3(0.05, 0, 0), 0.01)
			bx(gun, Vector3(0.044, 0.07, 0.016), Vector3(0, 0.013, 0.315), steel, Vector3(0.05, 0, 0), 0.004)
			bx(gun, Vector3(0.034, 0.095, 0.042), Vector3(0, -0.055, 0.02), P(Color(0.1, 0.1, 0.1), 0.8), Vector3(0.3, 0, 0), 0.008)
			bx(gun, Vector3(0.028, 0.12, 0.05), Vector3(0, -0.06, -0.09), steel, Vector3(-0.2, 0, 0), 0.006)
			cy(gun, Vector3(0, 0.035, -0.18), Vector3(0, 0.035, -0.42), 0.027, 0.027, P(Color(0.2, 0.22, 0.17), 0.8), 8)
			cy(gun, Vector3(0, 0.035, -0.42), Vector3(0, 0.035, -0.6), 0.011, 0.011, steel, 6)
			cy(gun, Vector3(0, 0.035, -0.6), Vector3(0, 0.035, -0.65), 0.016, 0.016, steel, 6)
			bx(gun, Vector3(0.022, 0.012, 0.2), Vector3(0, 0.074, -0.04), steel, Vector3.ZERO, 0.003)
			cy(gun, Vector3(0, 0.096, 0.0), Vector3(0, 0.096, -0.1), 0.014, 0.014, steel, 7)
			ln = 0.65
		_:
			# Scrapjaw pipe rifle: no two alike, all of them held together with tape and spite
			bx(gun, Vector3(0.05, 0.08, 0.28), Vector3(0, 0.03, -0.05), worn if rng.randf() < 0.5 else rust, Vector3.ZERO, 0.008)
			bx(gun, Vector3(0.052, 0.03, 0.1), Vector3(0, 0.05, -0.02), steel, Vector3.ZERO, 0.004)
			bx(gun, Vector3(0.036, 0.07, 0.24), Vector3(0, 0.01, 0.21), wood, Vector3(0.1, 0, 0), 0.012)
			ell(gun, Vector3(0, 0.005, 0.25), Vector3(0.026, 0.045, 0.05), tape, Vector3(0.1, 0, 0), 7, 4)
			bx(gun, Vector3(0.034, 0.1, 0.045), Vector3(0, -0.055, 0.02), tape, Vector3(0.3, 0, 0), 0.008)
			bx(gun, Vector3(0.026, 0.1, 0.05), Vector3(0, -0.055, -0.09), rust, Vector3(-0.15, 0, 0), 0.006)
			bx(gun, Vector3(0.026, 0.07, 0.048), Vector3(0, -0.13, -0.115), rust, Vector3(-0.42, 0, 0), 0.006)
			cy(gun, Vector3(0, 0.035, -0.18), Vector3(0, 0.035, -0.4), 0.03, 0.028, wood, 8)
			for i in 3:
				cy(gun, Vector3(0, 0.035, -0.22 - i * 0.07), Vector3(0, 0.035, -0.235 - i * 0.07), 0.033, 0.033, tape if i != 1 else steel, 8)
			cy(gun, Vector3(0, 0.035, -0.4), Vector3(0, 0.035, -0.64), 0.013, 0.013, steel, 6)
			cy(gun, Vector3(0, 0.035, -0.6), Vector3(0, 0.035, -0.68), 0.021, 0.021, rust, 7)
			bx(gun, Vector3(0.008, 0.03, 0.01), Vector3(0, 0.062, -0.58), steel)
			if rng.randf() < 0.5:
				qd(gun, Vector3(0, 0.012, -0.46), Vector3(0, 0.012, -0.76), Vector3(0, -0.006, -0.79), Vector3(0, -0.03, -0.46), worn)
			ln = 0.68
	parts.muzzle = _pivot(gun, Vector3(0, 0.035 if style != "lmg" else 0.045, -ln), "muzzle")

static func _raider(rng: RandomNumberGenerator, body: String) -> Dictionary:
	var boss := body == "raider_boss"
	var guard := body == "guard"
	var sc: Color = HUMAN_SKINS[rng.randi() % HUMAN_SKINS.size()]
	var sk := PR(sc, 0.74, 0.66)
	var grime := PR(sc.darkened(0.45), 0.8, 0.5)
	var leather := PR([Color(0.2, 0.14, 0.09), Color(0.13, 0.12, 0.11), Color(0.25, 0.19, 0.13)][rng.randi() % 3], 0.75, 0.5)
	var pant := PR([Color(0.17, 0.18, 0.2), Color(0.24, 0.21, 0.15), Color(0.12, 0.12, 0.12)][rng.randi() % 3], 0.92, 0.5)
	var boot := P(Color(0.08, 0.07, 0.06), 0.8)
	var steel := P(Color(0.3, 0.29, 0.28), 0.5, 0.0, 0.75)
	var rust := PR(Color(0.33, 0.2, 0.13), 0.85, 0.5, 0.35)
	var rubber := P(Color(0.06, 0.06, 0.06), 0.9)
	var bone := P(C_BONE, 0.6)
	var blood := P(C_BLOOD, 0.55)
	var dark := P(C_DARK, 0.95)
	var slit := P(Color(0.85, 0.42, 0.14), 0.4, 0.55)
	var gg := 1.36 if boss else 1.0
	var parts := _rig({"h": 1.08 if boss else rng.randf_range(0.98, 1.03), "g": gg, "sw": 1.25 if boss else 1.08, "arm": 1.05 if boss else 1.0})
	parts.kind = body
	var m: Dictionary = parts.m
	var g: float = m.g
	var sx: float = m.sx
	var fa: float = m.fa
	var sn: float = m.sn
	var hs: float = m.hs
	var s: Node3D = parts.spine
	var t: Node3D = parts.torso
	var head: Node3D = parts.head
	if guard:
		var fat := PR(Color(0.25, 0.27, 0.2), 0.9, 0.5)
		var vest := PR(Color(0.16, 0.18, 0.14), 0.8, 0.5)
		var web := PR(Color(0.2, 0.19, 0.14), 0.85, 0.5)
		pant = PR(Color(0.22, 0.23, 0.18), 0.92, 0.5)
		_k_torso(parts, fat, {"belly": 1.02, "chest": 1.04})
		# plate carrier, mag pouches, a radio, a rolled poncho
		bx(s, Vector3(0.28, 0.27, 0.05), Vector3(0, 0.14, -0.118), vest, Vector3(-0.08, 0, 0), 0.014)
		bx(s, Vector3(0.3, 0.3, 0.05), Vector3(0, 0.15, 0.118), vest, Vector3(0.05, 0, 0), 0.014)
		for i in 3:
			bx(s, Vector3(0.07, 0.11, 0.04), Vector3(-0.085 + i * 0.085, 0.07, -0.158), web, Vector3(-0.08, 0, 0), 0.008)
		bx(s, Vector3(0.05, 0.09, 0.035), Vector3(0.1, 0.25, -0.14), P(Color(0.08, 0.08, 0.08), 0.6), Vector3(-0.08, 0, 0), 0.006)
		cy(s, Vector3(0.115, 0.29, -0.14), Vector3(0.12, 0.4, -0.13), 0.004, 0.004, P(Color(0.08, 0.08, 0.08), 0.6), 4)
		for side: float in [-1.0, 1.0]:
			bx(s, Vector3(0.055, 0.03, 0.26), Vector3(side * 0.085, 0.31, 0.0), vest, Vector3(0, 0, side * -0.2), 0.008)
		cy(s, Vector3(-0.14, 0.03, 0.15), Vector3(0.14, 0.03, 0.15), 0.045, 0.045, P(Color(0.25, 0.26, 0.2), 0.9), 8)
		ell(t, Vector3(0, -0.04, 0.005), Vector3(0.156 * g, 0.106, 0.111 * g), pant)
		bx(t, Vector3(0.32, 0.045, 0.24), Vector3(0, 0.03, 0), web, Vector3.ZERO, 0.01)
		bx(t, Vector3(0.07, 0.1, 0.05), Vector3(0.17, -0.02, 0.0), web, Vector3.ZERO, 0.01)
		for side: float in [-1.0, 1.0]:
			var sfx := "l" if side < 0.0 else "r"
			var fore: Node3D = parts["fore_" + sfx]
			_k_arm(parts, side, fat, fat, {"r": 1.12, "rf": 1.08})
			_k_hand(fore, side, -fa, P(Color(0.12, 0.12, 0.1), 0.8), 1.08)
			var shin: Node3D = parts["shin_" + sfx]
			_k_leg(parts, side, pant, pant, {"r": 1.1, "rl": 1.15})
			bx(shin, Vector3(0.09, 0.1, 0.03), Vector3(0, -0.01, -0.058), vest, Vector3(0.1, 0, 0), 0.01)
			_k_foot(shin, -sn, boot, "boot")
		# helmet, goggles and a shemagh: the face stays the wearer's business
		_k_head_plain(parts, sk)
		ell(head, Vector3(0, 0.178, 0.014) * hs, Vector3(0.092, 0.078, 0.108) * hs, P(Color(0.22, 0.25, 0.17), 0.75), Vector3(-0.08, 0, 0), 10, 5)
		bx(head, Vector3(0.19, 0.012, 0.03) * hs, Vector3(0, 0.148, -0.085) * hs, P(Color(0.22, 0.25, 0.17), 0.75), Vector3(-0.2, 0, 0), 0.004)
		bx(head, Vector3(0.13, 0.04, 0.03) * hs, Vector3(0, 0.138, -0.09) * hs, P(Color(0.07, 0.07, 0.07), 0.6), Vector3.ZERO, 0.01)
		for side: float in [-1.0, 1.0]:
			ell(head, Vector3(side * 0.032, 0.138, -0.103) * hs, Vector3(0.024, 0.017, 0.008) * hs, P(Color(0.2, 0.16, 0.1), 0.1, 0.0, 0.6), Vector3.ZERO, 7, 3)
		var scarf := P([Color(0.4, 0.36, 0.26), Color(0.3, 0.2, 0.16), Color(0.28, 0.3, 0.24)][rng.randi() % 3], 0.95)
		ell(head, Vector3(0, 0.085, -0.03) * hs, Vector3(0.07, 0.05, 0.075) * hs, scarf, Vector3.ZERO, 9, 5)
		ell(head, Vector3(0, 0.02, 0.0), Vector3(0.085, 0.05, 0.085), scarf, Vector3.ZERO, 9, 5, 0.08)
		_strips(head, Vector3(0, 0.0, 0), 0.08, 0.08, 4, 0.06, 0.14, 0.07, scarf, rng, PI * 1.2, PI * 1.8)
		_scrap_gun(parts, rng, "clean")
		# low ready: feet apart, knees soft, the muzzle down across the body
		parts.pose = {"style": "gunner", "thigh": 0.14, "shin": -0.3, "splay": 0.09, "hunch": 0.1, "lean": 0.06, "lean_run": 0.15, "stride": 1.0, "knee": 0.95, "step": 0.7, "bob": 0.025, "sway": 0.03,
			"arm_l": Vector3(0.62, 0, 0.52), "arm_r": Vector3(0.28, 0, -0.08), "elb_l": 0.95, "elb_r": 0.85, "ws": 0.7,
			"aim_l": Vector3(1.05, 0, 0.5), "aim_r": Vector3(0.75, 0, -0.18), "aim_el": 0.6, "aim_er": 0.82}
		return parts
	# ---- Scrapjaws ----
	_k_torso(parts, sk, {"belly": 1.15 if boss else 0.98, "chest": 1.1 if boss else 1.0})
	ell(t, Vector3(0, -0.04, 0.005), Vector3(0.156 * g, 0.106, 0.111 * g), pant)
	bx(t, Vector3(0.31 * g, 0.045, 0.23 * g), Vector3(0, 0.03, 0), leather, Vector3.ZERO, 0.01)
	bx(t, Vector3(0.06, 0.055, 0.02), Vector3(0, 0.03, -0.118 * g), steel, Vector3.ZERO, 0.006)
	# vest of stitched leather, torn off at the shoulders
	ell(s, Vector3(0, 0.14, -0.003), Vector3(0.172 * g, 0.185, 0.125 * g), leather, Vector3(-0.08, 0, 0), 10, 6)
	_strips(s, Vector3(0, 0.0, 0), 0.165 * g, 0.12 * g, 7, 0.03, 0.12, 0.08, leather, rng)
	# a road sign bolted on as a breastplate
	# a road sign bolted on as a breastplate: sun-bleached, rust eating in from the bolt holes
	var signc: Array = [PR(Color(0.42, 0.36, 0.14), 0.65, 0.5, 0.4), PR(Color(0.32, 0.12, 0.09), 0.65, 0.5, 0.4), PR(Color(0.3, 0.32, 0.33), 0.6, 0.5, 0.5)][rng.randi() % 3]
	var sz := -0.135 * g * (1.1 if boss else 1.0)
	var srot := Vector3(-0.1, 0, rng.randf_range(-0.2, 0.2))
	bx(s, Vector3(0.22 * g, 0.2, 0.012), Vector3(0.01, 0.16, sz), signc, srot, 0.004)
	bx(s, Vector3(0.2 * g, 0.022, 0.004), Vector3(0.01, 0.16, sz - 0.007), P(Color(0.6, 0.58, 0.5), 0.7), srot)
	for i in 4:
		var bp := Vector3((-0.085 + (i % 2) * 0.17) * g, 0.085 + (i / 2) * 0.15, sz - 0.007)
		ell(s, bp, Vector3.ONE * 0.008, steel, Vector3.ZERO, 5, 3)
		ell(s, bp + Vector3(rng.randf_range(-0.01, 0.01), -0.012, 0.002), Vector3(rng.randf_range(0.012, 0.022), rng.randf_range(0.015, 0.03), 0.004), rust, Vector3(0, 0, rng.randf_range(-0.5, 0.5)), 6, 3, 0.2)
	# bandolier
	bx(s, Vector3(0.05, 0.5, 0.26 * g), Vector3(0, 0.14, 0), P(Color(0.1, 0.09, 0.07), 0.8), Vector3(0, 0, 0.6), 0.008)
	for i in 5:
		cy(s, Vector3(-0.1 + i * 0.045, 0.08 + i * 0.062, -0.135 * g - 0.01), Vector3(-0.1 + i * 0.045 + 0.02, 0.08 + i * 0.062 + 0.03, -0.135 * g - 0.01), 0.008, 0.008, P(Color(0.36, 0.1, 0.07), 0.5), 5)
	var padside := -1.0 if rng.randf() < 0.5 else 1.0
	for side: float in [-1.0, 1.0]:
		var sfx := "l" if side < 0.0 else "r"
		var fore: Node3D = parts["fore_" + sfx]
		var arm: Node3D = parts["arm_" + sfx]
		_k_arm(parts, side, sk, sk, {"r": 1.25 if boss else 1.05, "rf": 1.2 if boss else 1.0, "lo_end": grime})
		_k_hand(fore, side, -fa, grime, 1.25 if boss else 1.08)
		if boss or side == padside:
			# a slab of tyre tread for a pauldron, studded with nails
			for i in 3:
				bx(arm, Vector3(0.13, 0.035, 0.15) * (1.2 if boss else 1.0), Vector3(side * (0.02 + i * 0.012), 0.045 - i * 0.04, 0), rubber, Vector3(0, 0, side * (-0.25 - i * 0.3)), 0.01)
			for i in (7 if boss else 3):
				var a := Vector3(side * rng.randf_range(0.02, 0.07), 0.06, rng.randf_range(-0.06, 0.06))
				cy(arm, a, a + Vector3(side * 0.5, 1.0, rng.randf_range(-0.3, 0.3)).normalized() * (0.1 if boss else 0.06), 0.009, 0.0, steel, 5, false)
		else:
			seg(arm, Vector3(0, -0.12, 0), Vector3(0, -0.15, 0), 0.05, 0.05, P(Color(0.4, 0.1, 0.08), 0.9), [], 7)
		# wrist wraps
		seg(fore, Vector3(0, -fa + 0.09, 0), Vector3(0, -fa + 0.01, 0), 0.034 * (1.2 if boss else 1.0), 0.03 * (1.2 if boss else 1.0), leather, [], 7)
		var shin: Node3D = parts["shin_" + sfx]
		_k_leg(parts, side, pant, pant, {"r": 1.3 if boss else 1.1, "rl": 1.3 if boss else 1.14})
		_k_foot(shin, -sn, boot, "boot", [], 1.2 if boss else 1.0)
		if boss or rng.randf() < 0.6:
			bx(shin, Vector3(0.09, 0.11, 0.03), Vector3(0, -0.01, -0.06 * (1.25 if boss else 1.0)), rust, Vector3(0.1, 0, 0), 0.01)
		if rng.randf() < 0.5:
			bx(parts["leg_" + sfx], Vector3(0.07, 0.1, 0.05), Vector3(side * 0.07, -0.2, 0.0), leather, Vector3.ZERO, 0.012)
	_k_head_plain(parts, sk)
	# the Scrapjaw: a hinged steel jaw of welded teeth strapped over the mouth
	var jawp := P(Color(0.36, 0.34, 0.32), 0.45, 0.0, 0.8)
	var mask := rng.randi() % 4 if not boss else 4
	bx(head, Vector3(0.13, 0.05, 0.03) * hs, Vector3(0, 0.07, -0.094) * hs, jawp, Vector3(0.15, 0, 0), 0.008)
	for side: float in [-1.0, 1.0]:
		bx(head, Vector3(0.014, 0.045, 0.1) * hs, Vector3(side * 0.07, 0.075, -0.045) * hs, jawp, Vector3(0.15, 0, 0), 0.004)
	for i in 6:
		var tx := (-0.05 + i * 0.02) * hs
		cy(head, Vector3(tx, 0.09, -0.108) * hs, Vector3(tx + 0.004, 0.118 + 0.008 * (i % 2), -0.112) * hs, 0.0075 * hs, 0.0, jawp, 4, false)
	match mask:
		0:
			# welding mask
			bx(head, Vector3(0.15, 0.13, 0.02) * hs, Vector3(0, 0.16, -0.1) * hs, P(Color(0.14, 0.14, 0.15), 0.55, 0.0, 0.7), Vector3(-0.08, 0, 0), 0.008)
			bx(head, Vector3(0.09, 0.024, 0.008) * hs, Vector3(0, 0.15, -0.113) * hs, P(Color(0.1, 0.08, 0.05), 0.12, 0.0, 0.5), Vector3(-0.08, 0, 0))
			for side: float in [-1.0, 1.0]:
				bx(head, Vector3(0.02, 0.1, 0.09) * hs, Vector3(side * 0.08, 0.16, -0.06) * hs, P(Color(0.14, 0.14, 0.15), 0.55, 0.0, 0.7), Vector3.ZERO, 0.006)
		1:
			# sacking hood, rope at the throat, two ragged holes
			ell(head, Vector3(0, 0.16, 0.012) * hs, Vector3(0.088, 0.1, 0.105) * hs, PR(Color(0.36, 0.32, 0.25), 1.0, 0.5), Vector3.ZERO, 10, 6, 0.04)
			for side: float in [-1.0, 1.0]:
				ell(head, Vector3(side * 0.034, 0.15, -0.092) * hs, Vector3(0.017, 0.013, 0.012) * hs, dark, Vector3(0, 0, side * 0.3), 6, 3)
			cy(head, Vector3(0, 0.045, 0.0), Vector3(0, 0.03, 0.0), 0.062, 0.062, P(Color(0.3, 0.26, 0.2), 1.0), 8, false)
		2:
			# gas mask: fogged lenses, a canister hanging off the cheek
			ell(head, Vector3(0, 0.135, -0.05) * hs, Vector3(0.068, 0.07, 0.065) * hs, rubber, Vector3.ZERO, 9, 5)
			for side: float in [-1.0, 1.0]:
				cy(head, Vector3(side * 0.033, 0.152, -0.1) * hs, Vector3(side * 0.036, 0.152, -0.118) * hs, 0.022 * hs, 0.022 * hs, steel, 8)
				ell(head, Vector3(side * 0.036, 0.152, -0.118) * hs, Vector3(0.018, 0.018, 0.004) * hs, P(Color(0.16, 0.14, 0.08), 0.1, 0.0, 0.6), Vector3.ZERO, 7, 3)
			cy(head, Vector3(-0.05, 0.09, -0.09) * hs, Vector3(-0.1, 0.06, -0.12) * hs, 0.03 * hs, 0.03 * hs, P(Color(0.22, 0.24, 0.18), 0.6, 0.0, 0.4), 8)
			for i in 3:
				bx(head, Vector3(0.19, 0.012, 0.012) * hs, Vector3(0, 0.12 + i * 0.045, 0.02) * hs, rubber, Vector3(0, 0, 0))
		3:
			# hockey mask painted with a handprint
			ell(head, Vector3(0, 0.14, -0.055) * hs, Vector3(0.066, 0.075, 0.058) * hs, PR(Color(0.5, 0.47, 0.4), 0.5, 0.5), Vector3.ZERO, 9, 5)
			for side: float in [-1.0, 1.0]:
				ell(head, Vector3(side * 0.03, 0.152, -0.104) * hs, Vector3(0.016, 0.012, 0.01) * hs, dark, Vector3(0, 0, side * 0.25), 6, 3)
			ell(head, Vector3(0.012, 0.185, -0.088) * hs, Vector3(0.03, 0.025, 0.014) * hs, blood, Vector3.ZERO, 6, 3, 0.2)
			for i in 4:
				ell(head, Vector3(-0.02 + i * 0.012, 0.11, -0.108) * hs, Vector3.ONE * 0.004 * hs, dark, Vector3.ZERO, 4, 3)
		4:
			# King Gnasher: a boiler-plate helm whose whole front is a bear trap
			ell(head, Vector3(0, 0.165, 0.012) * hs, Vector3(0.1, 0.1, 0.112) * hs, P(Color(0.2, 0.19, 0.18), 0.5, 0.0, 0.75), Vector3.ZERO, 10, 6)
			bx(head, Vector3(0.17, 0.03, 0.05) * hs, Vector3(0, 0.15, -0.1) * hs, jawp, Vector3(-0.1, 0, 0), 0.008)
			for i in 8:
				var tx2 := (-0.07 + i * 0.02) * hs
				cy(head, Vector3(tx2, 0.14, -0.12) * hs, Vector3(tx2, 0.1, -0.128) * hs, 0.009 * hs, 0.0, jawp, 4, false)
			bx(head, Vector3(0.1, 0.014, 0.008) * hs, Vector3(0, 0.168, -0.114) * hs, dark, Vector3(-0.1, 0, 0))
			for i in 5:
				cy(head, Vector3(0, 0.25, 0.08 - i * 0.04) * hs, Vector3(0, 0.36 - absf(i - 2) * 0.02, 0.1 - i * 0.04) * hs, 0.02 * hs, 0.0, rust, 5, false)
			for side: float in [-1.0, 1.0]:
				cy(head, Vector3(side * 0.09, 0.2, 0.0) * hs, Vector3(side * 0.2, 0.3, 0.02) * hs, 0.022 * hs, 0.0, bone, 6, false)
	if mask != 1 and mask != 4:
		if rng.randf() < 0.5:
			_k_hair(parts, rng, [Color(0.38, 0.11, 0.08), Color(0.08, 0.07, 0.06), Color(0.3, 0.26, 0.12)][rng.randi() % 3], 3)
		else:
			ell(head, Vector3(0, 0.2, 0.03) * hs, Vector3(0.084, 0.06, 0.09) * hs, PR(Color(0.26, 0.12, 0.1), 0.95, 0.5), Vector3.ZERO, 8, 4)
	if mask == 0 or mask == 4:
		var e := _mnode(head, Vector3(0, 0.15 if mask == 0 else 0.168, -0.118 if mask == 0 else -0.119) * hs, "eyes")
		for side: float in [-1.0, 1.0]:
			ell(e, Vector3(side * 0.027 * hs, 0, 0), Vector3(0.012, 0.004, 0.003) * hs, slit, Vector3.ZERO, 5, 3)
		e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parts.eyes.append(e)
	if boss:
		# trophies: a fur collar, chains, skulls on the belt
		_fur(s, Vector3(0, 0.34, 0.02), Vector3(0.22 * g, 0.04, 0.12), 28, 0.09, P(Color(0.22, 0.18, 0.14), 1.0), P(Color(0.1, 0.08, 0.07), 1.0), rng, Vector3(0, 0.3, 0.3))
		rope(s, [Vector3(-0.2, 0.3, -0.1), Vector3(-0.08, 0.12, -0.2), Vector3(0.08, 0.1, -0.2), Vector3(0.2, 0.3, -0.1)], 0.012, 0.012, steel, 4)
		for i in 3:
			var bxp := Vector3(-0.16 + i * 0.16, -0.06, -0.16)
			ell(t, bxp, Vector3(0.045, 0.05, 0.05), bone, Vector3.ZERO, 7, 4)
			for side: float in [-1.0, 1.0]:
				ell(t, bxp + Vector3(side * 0.018, 0.008, -0.04), Vector3(0.012, 0.012, 0.01), dark, Vector3.ZERO, 5, 3)
			seg(t, bxp + Vector3(0, 0.05, 0), Vector3(bxp.x, 0.03, -0.14), 0.004, 0.004, steel, [], 4)
		_scrap_gun(parts, rng, "lmg")
	else:
		# a scavenger's load on its back that breaks the outline at range: a jerry can, a bedroll,
		# a whip aerial flying a rag; or a rack of rebar spikes
		if rng.randf() < 0.55:
			bx(s, Vector3(0.2, 0.26, 0.09), Vector3(0.0, 0.15, 0.17 * g), P(Color(0.22, 0.25, 0.17), 0.7, 0.0, 0.3), Vector3(0.05, 0, rng.randf_range(-0.1, 0.1)), 0.012)
			cy(s, Vector3(-0.15, 0.31, 0.15 * g), Vector3(0.15, 0.31, 0.15 * g), 0.05, 0.05, PR(Color(0.3, 0.27, 0.2), 0.95, 0.5), 8)
			var at2 := Vector3(0.08, 0.29, 0.2 * g)
			cy(s, at2, at2 + Vector3(0.04, 0.75, 0.06), 0.004, 0.002, steel, 4)
			qd(s, at2 + Vector3(0.036, 0.68, 0.055), at2 + Vector3(0.04, 0.75, 0.06), at2 + Vector3(0.04, 0.72, 0.28), at2 + Vector3(0.036, 0.62, 0.25), PR([Color(0.4, 0.08, 0.06), Color(0.3, 0.3, 0.25)][rng.randi() % 2], 0.95, 0.5))
		else:
			for i in 4:
				var rb2 := Vector3(rng.randf_range(-0.1, 0.1), 0.2, 0.14 * g)
				cy(s, rb2, rb2 + Vector3(rng.randf_range(-0.15, 0.15), 1.0, rng.randf_range(0.05, 0.3)).normalized() * rng.randf_range(0.25, 0.45), 0.008, 0.002, rust, 5, false)
		_scrap_gun(parts, rng, "scrap")
	# low ready: feet planted wide, knees bent, hunched over the gun with the muzzle down
	parts.pose = {"style": "gunner", "thigh": 0.17, "shin": -0.36, "splay": 0.11, "hunch": 0.2 if not boss else 0.26, "lean": 0.1, "lean_run": 0.2, "head_z": rng.randf_range(-0.1, 0.1), "stride": 1.0, "knee": 0.95, "step": 0.7, "bob": 0.03, "sway": 0.04,
		"arm_l": Vector3(0.62, 0, 0.52), "arm_r": Vector3(0.3, 0, -0.08), "elb_l": 0.95, "elb_r": 0.85, "ws": 0.8,
		"aim_l": Vector3(1.05, 0, 0.5), "aim_r": Vector3(0.75, 0, -0.18), "aim_el": 0.6, "aim_er": 0.82}
	return parts

# Wasteland lunatics: shirtless war-painted maniacs or escaped asylum inmates still in
# their straitjackets. Bombers wear a dynamite vest with a fizzing fuse.
static func _psycho(rng: RandomNumberGenerator, bomber: bool) -> Dictionary:
	var sc: Color = (HUMAN_SKINS + [Color(0.58, 0.52, 0.47)])[rng.randi() % 5]
	var sk := PR(sc, 0.74, 0.66)
	var grime := PR(sc.darkened(0.5), 0.8, 0.5)
	var scar := P(sc.lerp(Color(0.42, 0.2, 0.19), 0.5), 0.6)
	var jacket := not bomber and rng.randf() < 0.45
	var canvas := PR(Color(0.5, 0.48, 0.41).darkened(rng.randf_range(0.0, 0.3)), 0.95, 0.5)
	var pant := PR([Color(0.17, 0.18, 0.2), Color(0.24, 0.21, 0.15), Color(0.12, 0.12, 0.12), Color(0.4, 0.38, 0.33)][rng.randi() % 4], 0.92, 0.5)
	var boot := P(Color(0.08, 0.07, 0.06), 0.8)
	var steel := P(Color(0.32, 0.31, 0.3), 0.45, 0.0, 0.8)
	var rust := P(Color(0.33, 0.2, 0.13), 0.85, 0.0, 0.35)
	var strap := P(Color(0.09, 0.08, 0.07), 0.75)
	var blood := P(C_BLOOD, 0.5)
	var dark := P(C_DARK, 0.95)
	var paint := PR([Color(0.3, 0.07, 0.05), Color(0.5, 0.48, 0.43), Color(0.1, 0.1, 0.1)][rng.randi() % 3], 0.8, 0.5)
	var parts := _rig({"h": rng.randf_range(0.96, 1.03), "g": rng.randf_range(0.84, 0.96), "sw": 1.02, "arm": 1.05})
	parts.kind = "psycho_bomber" if bomber else "psycho"
	var m: Dictionary = parts.m
	var g: float = m.g
	var fa: float = m.fa
	var sn: float = m.sn
	var hs: float = m.hs
	var s: Node3D = parts.spine
	var t: Node3D = parts.torso
	var head: Node3D = parts.head
	_k_torso(parts, sk, {"belly": 0.82, "ribs": not jacket, "rib": PR(sc.lightened(0.04), 0.74, 0.66)})
	ell(t, Vector3(0, -0.04, 0.005), Vector3(0.156 * g, 0.106, 0.111 * g), pant)
	if jacket:
		ell(s, Vector3(0, 0.15, -0.005), Vector3(0.175 * g, 0.198, 0.128 * g), canvas, Vector3(-0.08, 0, 0), 10, 6)
		ell(s, Vector3(0, 0.287, 0.008), Vector3(float(m.sx) + 0.02, 0.071, 0.097 * g), canvas)
		ell(t, Vector3(0, 0.1, -0.004), Vector3(0.14 * g, 0.156, 0.106 * g), canvas)
		_k_wrap(parts, canvas, 0.82)
		for i in 3:
			bx(s if i > 0 else t, Vector3(0.36 * g, 0.03, 0.27 * g), Vector3(0, (0.02 + (i - 1) * 0.14) if i > 0 else 0.14, 0), strap, Vector3.ZERO, 0.006)
			bx(s if i > 0 else t, Vector3(0.035, 0.045, 0.02), Vector3(0.07, (0.02 + (i - 1) * 0.14) if i > 0 else 0.14, -0.132 * g), steel, Vector3.ZERO, 0.005)
		_strips(t, Vector3(0, -0.01, 0), 0.152 * g, 0.11 * g, 7, 0.04, 0.14, 0.08, canvas, rng)
	else:
		# war paint dragged across the chest by hand, old scars, a bandolier of trophies
		var pc := Vector3(0, 0.15, -0.005)
		var pr := Vector3(0.165 * g, 0.19, 0.118 * g) * 1.004
		for i in 3:
			var y0 := 0.08 + i * 0.075 + rng.randf_range(-0.015, 0.015)
			var sl := rng.randf_range(-0.03, 0.03)
			var a0 := rng.randf_range(-0.9, -0.6)
			var a1 := rng.randf_range(0.6, 0.9)
			for k in 3:
				var u0 := lerpf(a0, a1, k / 3.0)
				var u1 := lerpf(a0, a1, (k + 1) / 3.0)
				seg(s, _on_ell(pc, pr, u0, y0 + sl * u0), _on_ell(pc, pr, u1, y0 + sl * u1), 0.011 - k * 0.001, 0.01 - k * 0.001, paint, [], 4, 0.25)
		for i in 4:
			ell(s, Vector3(rng.randf_range(-0.12, 0.12) * g, rng.randf_range(0.03, 0.3), -0.112 * g), Vector3(0.008, rng.randf_range(0.03, 0.07), 0.01), scar, Vector3(0, 0, rng.randf_range(-0.9, 0.9)), 5, 3)
		bx(s, Vector3(0.045, 0.5, 0.26 * g), Vector3(0, 0.14, 0), strap, Vector3(0, 0, -0.6), 0.008)
		ell(s, Vector3(rng.randf_range(-0.08, 0.08), 0.16, -0.11 * g), Vector3(0.05, 0.07, 0.025), blood, Vector3.ZERO, 6, 3, 0.2)
	for side: float in [-1.0, 1.0]:
		var sfx := "l" if side < 0.0 else "r"
		var fore: Node3D = parts["fore_" + sfx]
		_k_arm(parts, side, canvas if jacket else sk, canvas if jacket else sk, {"r": 1.1 if jacket else 0.96, "rf": 1.08 if jacket else 0.94, "lo_end": [] if jacket else grime})
		_k_hand(fore, side, -fa, grime, 1.06)
		if jacket:
			# the restraint sleeves, torn free, buckles still swinging
			_strips(fore, Vector3(0, -fa + 0.03, 0), 0.036, 0.036, 4, 0.12, 0.3, 0.05, canvas, rng)
			bx(fore, Vector3(0.03, 0.04, 0.012), Vector3(0, -fa - 0.02, -0.035), steel, Vector3.ZERO, 0.004)
		else:
			seg(fore, Vector3(0, -fa + 0.1, 0), Vector3(0, -fa + 0.01, 0), 0.034, 0.03, strap, [], 7)
			for i in 3:
				var a := Vector3(side * 0.03, -fa + 0.03 + i * 0.03, 0.0)
				cy(fore, a, a + Vector3(side * 0.05, 0.0, 0.0), 0.006, 0.0, steel, 4, false)
		var shin: Node3D = parts["shin_" + sfx]
		_k_leg(parts, side, pant, pant, {"r": 1.05, "rl": 1.1})
		_strips(shin, Vector3(0, -sn + 0.12, 0), 0.045, 0.045, 5, 0.03, 0.08, 0.05, pant, rng)
		if rng.randf() < 0.75:
			_k_foot(shin, -sn, boot, "boot")
		else:
			_k_foot(shin, -sn, grime, "bare")
	# what it wears over its face: a mask welded up out of scrap plate, a sack with the eyes cut
	# out, or a cracked hockey mask, always with the eyes slit uneven
	_k_head_plain(parts, sk)
	var mk := rng.randi() % 3
	var rustp := PR(Color(0.33, 0.21, 0.14), 0.75, 0.5, 0.5)
	var platep := PR(Color(0.3, 0.29, 0.27), 0.55, 0.5, 0.7)
	var weld := P(Color(0.2, 0.18, 0.16), 0.5, 0.0, 0.6)
	var ez := -0.112
	match mk:
		0:
			# three plates beaten roughly to the face and welded where they meet, rivets, a grille
			var tilt2 := rng.randf_range(-0.12, 0.12)
			bx(head, Vector3(0.15, 0.06, 0.016) * hs, Vector3(0, 0.178, -0.1) * hs, platep, Vector3(-0.32, 0, tilt2), 0.004)
			for s5: float in [-1.0, 1.0]:
				bx(head, Vector3(0.075, 0.1, 0.016) * hs, Vector3(s5 * 0.036, 0.118, -0.1) * hs, rustp if s5 > 0.0 else platep, Vector3(0.05, s5 * -0.35, s5 * 0.05), 0.004)
				bx(head, Vector3(0.016, 0.12, 0.08) * hs, Vector3(s5 * 0.075, 0.14, -0.06) * hs, platep, Vector3(0, s5 * 0.25, 0), 0.003)
			for i in 7:
				ell(head, Vector3(-0.003 + rng.randf_range(-0.003, 0.003), 0.08 + i * 0.012, -0.114) * hs, Vector3(0.0045, 0.006, 0.003) * hs, weld, Vector3.ZERO, 4, 3)
			for i in 5:
				ell(head, Vector3(-0.06 + i * 0.03, 0.198, -0.098) * hs, Vector3.ONE * 0.0045 * hs, weld, Vector3.ZERO, 4, 3)
			for i in 4:
				bx(head, Vector3(0.004, 0.026, 0.006) * hs, Vector3(-0.018 + i * 0.012, 0.09, -0.116) * hs, P(C_DARK, 0.9))
			bx(head, Vector3(0.034, 0.007, 0.006) * hs, Vector3(-0.032, 0.153, -0.118) * hs, P(C_DARK, 0.95), Vector3(0, 0, 0.18))
			bx(head, Vector3(0.026, 0.009, 0.006) * hs, Vector3(0.031, 0.148, -0.118) * hs, P(C_DARK, 0.95), Vector3(0, 0, -0.25))
			ez = -0.1225
		1:
			# a filthy sack pulled over the head, rope at the throat, the eye holes hacked out
			var sack := PR(Color(0.4, 0.35, 0.26).darkened(rng.randf_range(0.0, 0.3)), 1.0, 0.5)
			ell(head, Vector3(0, 0.158, 0.008) * hs, Vector3(0.088, 0.1, 0.104) * hs, sack, Vector3.ZERO, 12, 7, 0.06)
			cy(head, Vector3(0, 0.048, 0.0), Vector3(0, 0.03, 0.0), 0.06, 0.062, P(Color(0.3, 0.26, 0.2), 1.0), 8, false)
			_strips(head, Vector3(0, 0.04, 0.0), 0.07, 0.07, 6, 0.03, 0.07, 0.06, sack, rng)
			ell(head, Vector3(-0.033, 0.152, -0.096) * hs, Vector3(0.017, 0.012, 0.012) * hs, dark, Vector3(0, 0, 0.35), 6, 3)
			ell(head, Vector3(0.031, 0.146, -0.097) * hs, Vector3(0.013, 0.015, 0.012) * hs, dark, Vector3(0, 0, -0.2), 6, 3)
			for i in 5:
				bx(head, Vector3(0.003, 0.02, 0.004) * hs, Vector3(-0.024 + i * 0.012, 0.096, -0.1) * hs, P(Color(0.12, 0.08, 0.06), 0.9), Vector3(0, 0, rng.randf_range(-0.5, 0.5)))
			ell(head, Vector3(rng.randf_range(-0.03, 0.03), 0.12, -0.095) * hs, Vector3(0.03, 0.04, 0.012) * hs, blood, Vector3.ZERO, 6, 3, 0.25)
			ez = -0.1095
		_:
			# a hockey mask gone yellow, cracked across, a bloody handprint dragged over it
			var hk := PR(Color(0.5, 0.47, 0.4), 0.45, 0.5)
			ell(head, Vector3(0, 0.138, -0.058) * hs, Vector3(0.064, 0.082, 0.052) * hs, hk, Vector3(-0.08, 0, 0), 11, 6)
			ell(head, Vector3(-0.031, 0.15, -0.106) * hs, Vector3(0.016, 0.01, 0.01) * hs, dark, Vector3(0, 0, 0.25), 6, 3)
			ell(head, Vector3(0.031, 0.15, -0.106) * hs, Vector3(0.016, 0.01, 0.01) * hs, dark, Vector3(0, 0, -0.25), 6, 3)
			for i in 6:
				ell(head, Vector3(-0.02 + (i % 3) * 0.02, 0.1 + (i / 3) * 0.016, -0.107) * hs, Vector3.ONE * 0.0038 * hs, dark, Vector3.ZERO, 4, 3)
			seg(head, Vector3(-0.045, 0.19, -0.088) * hs, Vector3(0.02, 0.12, -0.11) * hs, 0.0016 * hs, 0.0012 * hs, P(C_DARK, 0.8), [], 3)
			ell(head, Vector3(0.018, 0.168, -0.1) * hs, Vector3(0.028, 0.03, 0.012) * hs, blood, Vector3(0, 0, 0.4), 6, 3, 0.3)
			ez = -0.1172
	if mk != 1:
		for i in 3:
			bx(head, Vector3(0.19, 0.012, 0.012) * hs, Vector3(0, 0.1 + i * 0.05, 0.03) * hs, strap)
	var ey := _mnode(head, Vector3(0, 0.15, ez) * hs, "eyes")
	# wet, staring eyes catching the light behind the holes
	ell(ey, Vector3(-0.031 * hs, 0.003, 0), Vector3.ONE * 0.0035 * hs, P(Color(0.75, 0.6, 0.45), 0.2, 0.3), Vector3.ZERO, 5, 3)
	ell(ey, Vector3(0.03 * hs, -0.003, 0), Vector3.ONE * 0.0035 * hs, P(Color(0.75, 0.6, 0.45), 0.2, 0.3), Vector3.ZERO, 5, 3)
	ey.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parts.eyes.append(ey)
	if mk == 1:
		pass
	elif rng.randf() < 0.5:
		_k_hair(parts, rng, [Color(0.3, 0.08, 0.06), Color(0.22, 0.25, 0.12), Color(0.08, 0.07, 0.06)][rng.randi() % 3], 3)
	else:
		for i in 5:
			var a2 := Vector3(rng.randf_range(-0.06, 0.06), 0.22, rng.randf_range(-0.05, 0.07)) * hs
			cy(head, a2, a2 + Vector3(a2.x * 2.0, 0.1, a2.z).normalized() * rng.randf_range(0.05, 0.1), 0.006, 0.0, steel, 4, false)
	# shapes that still read across a street: a spiked plate on one shoulder, and on some a pole
	# lashed to the back flying rags and a trophy
	var sp_side := -1.0 if rng.randf() < 0.5 else 1.0
	var arm_sp: Node3D = parts["arm_" + ("l" if sp_side < 0.0 else "r")]
	bx(arm_sp, Vector3(0.12, 0.03, 0.14), Vector3(sp_side * 0.02, 0.05, 0), rustp, Vector3(0, 0, sp_side * -0.35), 0.006)
	bx(arm_sp, Vector3(0.1, 0.03, 0.12), Vector3(sp_side * 0.045, 0.01, 0), platep, Vector3(0, 0, sp_side * -0.7), 0.006)
	for i in 4:
		var sa := Vector3(sp_side * rng.randf_range(0.0, 0.05), 0.065, rng.randf_range(-0.05, 0.05))
		cy(arm_sp, sa, sa + Vector3(sp_side * 0.45, 1.0, rng.randf_range(-0.2, 0.2)).normalized() * rng.randf_range(0.07, 0.12), 0.009, 0.0, steel, 4, false)
	if not bomber and rng.randf() < 0.6:
		var pole_top := Vector3(-sp_side * 0.08, 0.95, 0.14)
		cy(s, Vector3(-sp_side * 0.06, -0.02, 0.13), pole_top, 0.01, 0.008, P(Color(0.25, 0.2, 0.15), 0.85, 0.0, 0.2), 5)
		qd(s, pole_top + Vector3(0, -0.03, 0), pole_top + Vector3(0, -0.28, 0), pole_top + Vector3(-sp_side * 0.02, -0.33, 0.22), pole_top + Vector3(-sp_side * 0.01, -0.02, 0.25), PR(Color(0.3, 0.1, 0.08), 0.95, 0.5))
		ell(s, pole_top + Vector3(0, -0.05, -0.02), Vector3(0.045, 0.05, 0.05), P(C_BONE, 0.6), Vector3.ZERO, 7, 4)
		for s6: float in [-1.0, 1.0]:
			ell(s, pole_top + Vector3(s6 * 0.017, -0.045, -0.06), Vector3(0.012, 0.012, 0.01), dark, Vector3.ZERO, 5, 3)
	var fore_r: Node3D = parts.fore_r
	var fore_l: Node3D = parts.fore_l
	if bomber:
		var tnt := PR(Color(0.42, 0.1, 0.07), 0.75, 0.5)
		var tape := P(Color(0.42, 0.4, 0.28), 0.85)
		for i in 9:
			var a3 := -1.35 + i * 0.34
			cy(s, Vector3(sin(a3) * 0.185 * g, 0.0, -cos(a3) * 0.13 * g - 0.01), Vector3(sin(a3) * 0.185 * g, 0.22, -cos(a3) * 0.135 * g - 0.01), 0.028, 0.028, tnt, 7)
		for y in [0.045, 0.165]:
			cy(s, Vector3(0, y, -0.005), Vector3(0, y + 0.03, -0.005), 0.2 * g, 0.2 * g, tape, 12, false)
		bx(s, Vector3(0.1, 0.07, 0.035), Vector3(0, 0.28, -0.125 * g), P(Color(0.12, 0.12, 0.13), 0.5, 0.0, 0.4), Vector3(-0.1, 0, 0), 0.006)
		bx(s, Vector3(0.05, 0.018, 0.006), Vector3(0, 0.29, -0.147 * g), P(Color(1.0, 0.12, 0.06), 0.4, 1.5), Vector3(-0.1, 0, 0))
		var wires := [P(Color(0.5, 0.1, 0.1), 0.6), P(Color(0.1, 0.25, 0.5), 0.6), P(Color(0.55, 0.5, 0.1), 0.6)]
		for i in 3:
			rope(s, [Vector3(-0.03 + i * 0.03, 0.25, -0.14 * g), Vector3(-0.08 + i * 0.08, 0.2, -0.17 * g), Vector3(-0.12 + i * 0.12, 0.12, -0.15 * g)], 0.004, 0.004, wires[i], 4)
		for fr: Node3D in [fore_l, fore_r]:
			cy(fr, Vector3(0, -fa - 0.05, -0.1), Vector3(0, -fa - 0.05, 0.14), 0.026, 0.026, tnt, 7)
			cy(fr, Vector3(0, -fa - 0.05, -0.1), Vector3(0, -fa - 0.04, -0.17), 0.004, 0.004, strap, 4)
		var spark := _mnode(fore_r, Vector3(0, -fa - 0.04, -0.17), "fuse")
		ell(spark, Vector3.ZERO, Vector3.ONE * 0.022, P(Color(1.0, 0.7, 0.2), 0.3, 6.0), Vector3.ZERO, 6, 4)
		spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parts.fuse = spark
		parts.pose = {"style": "bomber", "hunch": 0.2, "thigh": 0.2, "shin": -0.4, "lean": 0.12, "lean_run": 0.3, "head_z": rng.randf_range(-0.3, 0.3), "stride": 1.1, "knee": 1.2, "step": 0.7, "bob": 0.04, "sway": 0.06,
			"arm_l": Vector3(0.3, 0, -0.26), "arm_r": Vector3(0.35, 0, 0.24), "elb_l": 0.75, "elb_r": 0.85, "atk": 2.6}
		return parts
	# weapon: handle runs along -z of the fist, so it levels out when the arm comes up
	var wp := _pivot(fore_r, Vector3(0, -fa - 0.05, 0.0), "wp")
	wp.rotation.x = -0.3
	var wood := P(Color(0.24, 0.16, 0.1), 0.8)
	var two := false
	match rng.randi() % 3:
		0:
			# a circular saw on a pole
			cy(wp, Vector3(0, 0, 0.14), Vector3(0, 0, -0.6), 0.016, 0.016, wood, 6)
			bx(wp, Vector3(0.06, 0.07, 0.14), Vector3(0, 0, -0.52), rust, Vector3.ZERO, 0.01)
			for i in 2:
				cy(wp, Vector3(0, 0, -0.1 - i * 0.2), Vector3(0, 0, -0.13 - i * 0.2), 0.02, 0.02, strap, 6)
			var saw := _mnode(wp, Vector3(0.04, 0, -0.6), "saw")
			saw.rotation.z = PI / 2.0
			cy(saw, Vector3(0, -0.004, 0), Vector3(0, 0.004, 0), 0.15, 0.15, steel, 14)
			cy(saw, Vector3(0, -0.008, 0), Vector3(0, 0.008, 0), 0.035, 0.035, rust, 8)
			for i in 14:
				var a4 := TAU * i / 14.0
				var p1 := Vector3(cos(a4) * 0.148, 0, sin(a4) * 0.148)
				var p2 := Vector3(cos(a4 + 0.3) * 0.148, 0, sin(a4 + 0.3) * 0.148)
				var p3 := Vector3(cos(a4 + 0.05) * 0.178, 0, sin(a4 + 0.05) * 0.178)
				qd(saw, p1, p2, p3, p3, steel)
			parts.saw = saw
		1:
			# machete, edge dark with use
			cy(wp, Vector3(0, 0, 0.07), Vector3(0, 0, -0.07), 0.017, 0.017, strap, 6)
			bx(wp, Vector3(0.05, 0.012, 0.016), Vector3(0, 0.0, -0.075), steel)
			qd(wp, Vector3(0, 0.022, -0.08), Vector3(0, 0.035, -0.56), Vector3(0, -0.02, -0.62), Vector3(0, -0.028, -0.08), steel)
			qd(wp, Vector3(0.002, -0.004, -0.2), Vector3(0.002, 0.0, -0.58), Vector3(0.002, -0.021, -0.615), Vector3(0.002, -0.027, -0.2), blood)
			qd(wp, Vector3(-0.002, -0.004, -0.2), Vector3(-0.002, 0.0, -0.58), Vector3(-0.002, -0.021, -0.615), Vector3(-0.002, -0.027, -0.2), blood)
		_:
			# a meat hook in each fist
			two = true
			for fr: Node3D in [fore_l, fore_r]:
				var hk: Node3D = wp if fr == fore_r else _pivot(fr, Vector3(0, -fa - 0.05, 0.0), "wp")
				hk.rotation.x = -0.3
				cy(hk, Vector3(-0.04, 0, 0.0), Vector3(0.04, 0, 0.0), 0.014, 0.014, wood, 6)
				rope(hk, [Vector3(0, 0, 0), Vector3(0, 0.0, -0.16), Vector3(0, -0.04, -0.24), Vector3(0, -0.11, -0.25), Vector3(0, -0.15, -0.2), Vector3(0, -0.16, -0.15)], 0.009, 0.004, steel, 5)
	parts.pose = {"style": "psycho", "hunch": 0.22, "thigh": 0.2, "shin": -0.4, "lean": 0.12, "lean_run": 0.3, "head_z": rng.randf_range(-0.35, 0.35), "tilt": rng.randf_range(-0.1, 0.1), "stride": 1.1, "knee": 1.2, "step": 0.7, "bob": 0.04, "sway": 0.07,
		"arm_l": Vector3(0.2, 0, -0.21), "arm_r": Vector3(0.24, 0, 0.2), "elb_l": 0.55, "elb_r": 0.6, "two": two, "atk": 2.5}
	return parts

# ================= the frozen board =================
# Illuminati executives, cryo-preserved since before the fall: frost-bitten grey skin,
# charcoal suits gone stiff with rime, a gold all-seeing-eye pendant that fires a beam.
static func _exec(rng: RandomNumberGenerator, chairman: bool) -> Dictionary:
	var sc := Color(0.46, 0.5, 0.55).lerp(Color(0.54, 0.54, 0.57), rng.randf())
	var sk := PR(sc, 0.4, 0.8)
	var bite := P(Color(0.1, 0.1, 0.14), 0.5)
	var suit_c: Color = [Color(0.13, 0.14, 0.16), Color(0.17, 0.17, 0.18), Color(0.1, 0.11, 0.14), Color(0.2, 0.19, 0.18)][rng.randi() % 4]
	if chairman:
		suit_c = Color(0.055, 0.055, 0.065)
	var suit := PR(suit_c, 0.75, 0.5)
	var lapel := P(suit_c.lightened(0.07), 0.6)
	var shirt := PR(Color(0.47, 0.48, 0.46), 0.7, 0.5)
	var tie := P([Color(0.3, 0.06, 0.06), Color(0.1, 0.12, 0.22), Color(0.32, 0.27, 0.1)][rng.randi() % 3], 0.4)
	var shoes := P(Color(0.035, 0.035, 0.04), 0.25, 0.0, 0.2)
	var gold := P(Color(0.6, 0.48, 0.22), 0.35, 0.0, 0.85)
	# rime: grey and crusted, not snow; the ice clouded and dirty
	var frost := PR(Color(0.45, 0.49, 0.52), 0.55, 0.4)
	var ice := P(Color(0.4, 0.47, 0.52), 0.3, 0.0, 0.1)
	var stain := PR(Color(0.2, 0.12, 0.08), 0.85, 0.5)
	var dark := P(C_DARK, 0.95)
	var parts := _rig({"h": 1.03, "g": 0.94, "sw": 1.06})
	parts.kind = "chairman" if chairman else "exec"
	var m: Dictionary = parts.m
	var g: float = m.g
	var sx: float = m.sx
	var fa: float = m.fa
	var sn: float = m.sn
	var hs: float = m.hs
	var s: Node3D = parts.spine
	var t: Node3D = parts.torso
	var head: Node3D = parts.head
	_k_torso(parts, shirt, {"belly": 0.95})
	# jacket: buttoned low, lapels, padded shoulders, the shirt and tie showing in the V
	ell(s, Vector3(0, 0.14, 0.006), Vector3(0.176 * g, 0.2, 0.128 * g), suit, Vector3(-0.04, 0, 0), 10, 6)
	ell(s, Vector3(0, 0.29, 0.012), Vector3(sx + 0.035, 0.07, 0.1 * g), suit)
	ell(t, Vector3(0, 0.09, 0.002), Vector3(0.142 * g, 0.17, 0.108 * g), suit)
	ell(t, Vector3(0, -0.04, 0.005), Vector3(0.156 * g, 0.105, 0.111 * g), suit)
	_k_wrap(parts, suit, 0.95, 1.0, 0.01)
	qd(s, Vector3(-0.05, 0.34, -0.085 * g), Vector3(0.05, 0.34, -0.085 * g), Vector3(0.012, 0.1, -0.136 * g), Vector3(-0.012, 0.1, -0.136 * g), shirt, false)
	bx(s, Vector3(0.032, 0.2, 0.008), Vector3(0, 0.2, -0.128 * g), tie, Vector3(-0.2, 0, 0), 0.002)
	bx(s, Vector3(0.04, 0.035, 0.016), Vector3(0, 0.318, -0.098 * g), tie, Vector3(-0.2, 0, 0), 0.004)
	for side: float in [-1.0, 1.0]:
		qd(s, Vector3(side * 0.045, 0.36, -0.08 * g), Vector3(side * 0.12, 0.32, -0.09 * g), Vector3(side * 0.09, 0.2, -0.13 * g), Vector3(side * 0.012, 0.09, -0.14 * g), lapel, false)
		qd(s, Vector3(side * 0.03, 0.37, -0.07 * g), Vector3(side * 0.065, 0.35, -0.085 * g), Vector3(side * 0.04, 0.32, -0.1 * g), Vector3(side * 0.012, 0.33, -0.1 * g), shirt, false)
	bx(s, Vector3(0.05, 0.022, 0.008), Vector3(-0.1, 0.25, -0.127 * g), shirt, Vector3(-0.1, 0, 0))
	# one button left of three, something old and brown dried down the shirt front
	ell(t, Vector3(0, 0.1 + float(rng.randi() % 2) * 0.08, -0.108 * g), Vector3.ONE * 0.008, gold, Vector3.ZERO, 5, 3)
	ell(s, Vector3(rng.randf_range(-0.012, 0.012), 0.22, -0.131 * g), Vector3(0.014, 0.06, 0.005), stain, Vector3(-0.2, 0, rng.randf_range(-0.3, 0.3)), 6, 3, 0.2)
	# all-seeing-eye pendant
	var pendant := _pivot(s, Vector3(0, 0.08, -0.14 * g), "pendant")
	parts.pendant = pendant
	qd(pendant, Vector3(-0.045, -0.03, 0), Vector3(0.045, -0.03, 0), Vector3(0, 0.048, 0), Vector3(0, 0.048, 0), gold)
	bx(pendant, Vector3(0.1, 0.008, 0.012), Vector3(0, -0.032, 0), gold)
	for side: float in [-1.0, 1.0]:
		seg(pendant, Vector3(0, 0.048, 0), Vector3(side * 0.07, 0.27, 0.03), 0.003, 0.003, gold, [], 4)
	var pe := _mnode(pendant, Vector3(0, -0.004, -0.006), "eye")
	ell(pe, Vector3.ZERO, Vector3(0.011, 0.007, 0.005), P(Color(0.55, 0.85, 0.95), 0.3, 1.2), Vector3.ZERO, 6, 4)
	pe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parts.eyes.append(pe)
	for side: float in [-1.0, 1.0]:
		var sfx := "l" if side < 0.0 else "r"
		var fore: Node3D = parts["fore_" + sfx]
		var arm: Node3D = parts["arm_" + sfx]
		_k_arm(parts, side, suit, suit, {"r": 1.15, "rf": 1.12})
		seg(fore, Vector3(0, -fa + 0.035, 0), Vector3(0, -fa - 0.005, 0), 0.031, 0.031, shirt, [], 7)
		_strips(fore, Vector3(0, -fa + 0.04, 0), 0.034, 0.034, 5, 0.015, 0.05, 0.035, suit, rng)
		# frostbitten black to the knuckle, the split fingertips showing bone
		_k_hand(fore, side, -fa, sk, 1.0, bite, 0.012, P(C_BONE, 0.5))
		# icicles off the elbows and cuffs, rime on the shoulders
		for i in 3:
			var a := Vector3(rng.randf_range(-0.03, 0.03), -fa + 0.02, rng.randf_range(-0.02, 0.03))
			cy(fore, a, a + Vector3(0, -rng.randf_range(0.05, 0.13), 0), 0.011, 0.0, ice, 5, false)
		cy(fore, Vector3(0, 0.0, 0.03), Vector3(0, -rng.randf_range(0.07, 0.14), 0.04), 0.013, 0.0, ice, 5, false)
		for i in 4:
			ell(s, Vector3(side * rng.randf_range(0.08, sx + 0.03), 0.345, rng.randf_range(-0.05, 0.07)), Vector3(rng.randf_range(0.03, 0.06), 0.014, rng.randf_range(0.03, 0.06)), frost, Vector3(0, rng.randf() * PI, 0), 6, 3, 0.3)
		ell(arm, Vector3(side * 0.01, 0.045, 0.0), Vector3(0.05, 0.016, 0.05), frost, Vector3.ZERO, 6, 3, 0.3)
		var shin: Node3D = parts["shin_" + sfx]
		_k_leg(parts, side, suit, suit, {"r": 1.08, "rl": 1.14})
		_k_foot(shin, -sn, shoes, "boot")
	# head: a frozen death mask. Silver hair, rimmed spectacles, lips gone blue-black
	var hairc: Color = [Color(0.46, 0.46, 0.48), Color(0.6, 0.6, 0.62), Color(0.16, 0.15, 0.15)][rng.randi() % 3]
	_k_skull(parts, sk, {"rng": rng, "dark": dark, "sock": P(Color(0.2, 0.22, 0.3), 0.6), "lip": P(Color(0.14, 0.15, 0.22), 0.5), "tooth": P(Color(0.5, 0.52, 0.5), 0.4), "nose": "stub", "teeth": 0, "neck": 0.95, "jaw": false,
		"eyeball": P(Color(0.45, 0.52, 0.56), 0.15), "rotting": false, "blood": 0.0, "eye_d": 0.01, "hollow": 0.007, "hair": hairc, "hair_style": 1, "bruise": Color(0.7, 0.76, 0.86), "splits": rng.randi_range(2, 4)})
	ell(head, Vector3(0, 0.116, -0.108) * hs, Vector3(0.012, 0.01, 0.01) * hs, bite, Vector3.ZERO, 5, 3)
	seg(head, Vector3(-0.07, 0.15, -0.085) * hs, Vector3(0.07, 0.15, -0.085) * hs, 0.003, 0.003, gold, [], 4)
	var lens_side := -1.0 if rng.randf() < 0.5 else 1.0
	for side: float in [-1.0, 1.0]:
		# one lens frosted solid, the other knocked out of its frame
		if side == lens_side:
			ell(head, Vector3(side * 0.032, 0.146, -0.103) * hs, Vector3(0.023, 0.018, 0.004) * hs, P(Color(0.46, 0.55, 0.6), 0.3, 0.0, 0.2), Vector3.ZERO, 7, 3)
		for k in 6:
			var a0 := TAU * k / 6.0
			var a1 := TAU * (k + 1) / 6.0
			seg(head, Vector3(side * 0.032 + cos(a0) * 0.024, 0.146 + sin(a0) * 0.019, -0.104) * hs, Vector3(side * 0.032 + cos(a1) * 0.024, 0.146 + sin(a1) * 0.019, -0.104) * hs, 0.0022, 0.0022, gold, [], 4)
		seg(head, Vector3(side * 0.07, 0.15, -0.085) * hs, Vector3(side * 0.084, 0.145, 0.01) * hs, 0.003, 0.003, gold, [], 4)
	_k_eyes(parts, Color(0.55, 0.85, 0.95), 1.0, 0.0024, 0.031, 0.1408, -0.0862, true)
	for i in 5:
		ell(head, Vector3(rng.randf_range(-0.07, 0.07), 0.235, rng.randf_range(-0.06, 0.08)) * hs, Vector3(0.03, 0.01, 0.03) * hs, frost, Vector3(0, rng.randf() * PI, 0), 6, 3, 0.3)
	for i in 3:
		cy(head, Vector3(-0.03 + i * 0.03, 0.05, -0.085) * hs, Vector3(-0.03 + i * 0.03, 0.05 - rng.randf_range(0.03, 0.07), -0.085) * hs, 0.008, 0.0, ice, 5, false)
	var fore_l: Node3D = parts.fore_l
	var fore_r: Node3D = parts.fore_r
	if chairman:
		# a top hat gone grey with dust, the crown caved in on one side and knocked askew, the brim
		# torn; monocle, tailcoat, cane, and the pyramid crown floating over it all
		var hatp := PR(Color(0.075, 0.072, 0.075), 0.85, 0.6)
		var hb := Basis.from_euler(Vector3(0.0, 0.0, 0.09))
		cy(head, Vector3(0, 0.215, 0.015) * hs, Vector3(0, 0.228, 0.015) * hs, 0.15 * hs, 0.15 * hs, hatp, 14)
		cy(head, Vector3(0, 0.228, 0.015) * hs, (Vector3(0, 0.228, 0.015) + hb * Vector3(0, 0.205, 0)) * hs, 0.095 * hs, 0.1 * hs, hatp, 14)
		cy(head, Vector3(0, 0.23, 0.015) * hs, Vector3(0, 0.262, 0.015) * hs, 0.098 * hs, 0.098 * hs, PR(Color(0.16, 0.05, 0.05), 0.9, 0.6), 14, false)
		ell(head, Vector3(0.07, 0.36, 0.02) * hs, Vector3(0.035, 0.05, 0.045) * hs, PR(Color(0.04, 0.04, 0.045), 0.9, 0.5), Vector3(0, 0, 0.3), 7, 4)
		qd(head, Vector3(-0.15, 0.222, 0.0) * hs, Vector3(-0.12, 0.222, -0.09) * hs, Vector3(-0.16, 0.19, -0.1) * hs, Vector3(-0.19, 0.2, -0.02) * hs, hatp)
		cy(head, Vector3(0.032, 0.146, -0.1) * hs, Vector3(0.032, 0.146, -0.106) * hs, 0.027 * hs, 0.027 * hs, gold, 10)
		rope(head, [Vector3(0.058, 0.14, -0.1) * hs, Vector3(0.075, 0.07, -0.08) * hs, Vector3(0.06, -0.02, -0.07)], 0.002, 0.002, gold, 4)
		_strips(t, Vector3(0, 0.0, 0.01), 0.16 * g, 0.12 * g, 6, 0.5, 0.75, 0.16, suit, rng, PI * 0.15, PI * 0.85)
		var cane := _pivot(fore_r, Vector3(0, -fa - 0.05, -0.02), "cane")
		cy(cane, Vector3(0, 0.07, 0), Vector3(0, -0.72, 0), 0.012, 0.01, P(Color(0.05, 0.05, 0.055), 0.3), 6)
		ell(cane, Vector3(0, 0.09, 0), Vector3.ONE * 0.032, gold, Vector3.ZERO, 7, 4)
		cy(cane, Vector3(0, -0.72, 0), Vector3(0, -0.78, 0), 0.011, 0.004, gold, 6)
		var crown := _pivot(head, Vector3(0, 0.78, 0), "crown")
		parts.crown = crown
		parts.crown_y = 0.78
		# the pyramid: tarnished, dented, cracked through, half its light dead, hanging in the air on
		# lengths of chain that end in nothing
		var tgold := PR(Color(0.42, 0.33, 0.15), 0.5, 0.5, 0.75)
		cy(crown, Vector3(0, -0.11, 0), Vector3(0.012, 0.13, 0.008), 0.19, 0.0, tgold, 4, true)
		ell(crown, Vector3(0.07, -0.02, -0.07), Vector3(0.05, 0.035, 0.012), PR(Color(0.3, 0.23, 0.1), 0.6, 0.5, 0.6), Vector3(0.4, 0.78, 0), 6, 3)
		for i in 3:
			var c0 := Vector3(rng.randf_range(-0.08, 0.08), rng.randf_range(-0.08, 0.06), 0.0)
			bx(crown, Vector3(0.004, rng.randf_range(0.06, 0.12), 0.004), c0 + Vector3(0, 0, -0.094 + c0.y * 0.3), P(C_DARK, 0.9), Vector3(0.6, 0, rng.randf_range(-0.6, 0.6)))
		for k in 4:
			var q0 := Vector3(cos(PI * 0.5 * k), 0, sin(PI * 0.5 * k)) * 0.15
			var q1 := Vector3(cos(PI * 0.5 * (k + 1)), 0, sin(PI * 0.5 * (k + 1))) * 0.15
			var lit := k % 2 == 0
			bx(crown, Vector3(q0.distance_to(q1), 0.012, 0.012), (q0 + q1) * 0.5 + Vector3(0, -0.12, 0), P(Color(0.6, 0.9, 1.0), 0.3, 1.2) if lit else P(Color(0.1, 0.12, 0.13), 0.4, 0.0, 0.5), Vector3(0, -atan2(q1.z - q0.z, q1.x - q0.x), 0))
			var corner := q0 * 1.2
			rope(crown, [corner + Vector3(0, -0.11, 0), corner * 0.95 + Vector3(0, -0.22, 0.01), corner * 0.9 + Vector3(0, -0.34 - k * 0.03, 0.0)], 0.006, 0.006, P(Color(0.2, 0.18, 0.15), 0.6, 0.0, 0.8), 4)
		var ce := _mnode(crown, Vector3(0, -0.02, -0.09), "eye")
		ell(ce, Vector3.ZERO, Vector3(0.04, 0.022, 0.012), P(Color(0.55, 0.9, 1.0), 0.3, 2.0), Vector3(-0.5, 0, 0), 7, 4)
		ce.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parts.eyes.append(ce)
		var halo := OmniLight3D.new()
		halo.name = "halo"
		halo.light_color = Color(1.0, 0.85, 0.45)
		halo.omni_range = 5.0
		halo.light_energy = 1.2
		crown.add_child(halo)
	else:
		# briefcase full of something classified, frozen to the glove
		var brief := _pivot(fore_l, Vector3(0, -fa - 0.1, 0), "brief")
		bx(brief, Vector3(0.085, 0.28, 0.38), Vector3(0, -0.17, 0), P(Color(0.17, 0.1, 0.06), 0.45), Vector3.ZERO, 0.015)
		bx(brief, Vector3(0.03, 0.03, 0.12), Vector3(0, -0.01, 0), gold, Vector3.ZERO, 0.008)
		for z: float in [-0.12, 0.12]:
			bx(brief, Vector3(0.09, 0.03, 0.035), Vector3(0, -0.05, z), gold, Vector3.ZERO, 0.005)
		for i in 3:
			cy(brief, Vector3(0, -0.31, -0.14 + i * 0.13), Vector3(0, -0.31 - rng.randf_range(0.04, 0.1), -0.14 + i * 0.13), 0.012, 0.0, ice, 5, false)
		ell(brief, Vector3(0, -0.03, 0.05), Vector3(0.05, 0.02, 0.08), frost, Vector3.ZERO, 6, 3, 0.3)
		if rng.randf() < 0.5:
			cy(fore_r, Vector3(0, -fa + 0.03, 0), Vector3(0, -fa + 0.015, 0), 0.034, 0.034, gold, 8)
	# stooped with age and the cold, the shoulders frozen crooked: one hitched up with its arm locked
	# bent at the elbow, the other hanging dead straight
	var fz := -1.0 if rng.randf() < 0.5 else 1.0
	var al := Vector3(0.12, 0, -0.2) if fz < 0.0 else Vector3(0.02, 0, -0.04)
	var ar := Vector3(0.12, 0, 0.2) if fz > 0.0 else Vector3(0.02, 0, 0.04)
	parts.pose = {"style": "exec", "hunch": 0.24 if chairman else 0.34, "lean": 0.08, "lean_run": 0.08, "head_x": -0.02, "head_z": rng.randf_range(-0.16, 0.16), "tilt": fz * rng.randf_range(0.08, 0.14), "stride": 0.9, "knee": 0.5, "step": 0.4, "bob": 0.012, "sway": 0.03,
		"thigh": 0.06, "shin": -0.14, "arm_l": al, "arm_r": ar, "elb_l": 0.7 if fz < 0.0 else 0.08, "elb_r": 0.7 if fz > 0.0 else 0.08, "atk": 1.9, "ws": 0.45}
	return parts

# ================= grey Sentinel =================
# A pre-fall security walker, still on patrol: slab armour over a hydraulic frame, a slit
# sensor head sunk between the shoulders, an autocannon for a right arm, a riot shield on
# the left, exhaust stacks and rocket pods on the back.
static func _piston(p: Node3D, a: Vector3, b: Vector3, r: float, body: Array, rod: Array) -> void:
	var mid := a.lerp(b, 0.55)
	cy(p, a, mid, r, r, body, 7)
	cy(p, mid, b, r * 0.5, r * 0.5, rod, 6)
	ell(p, a, Vector3.ONE * r * 1.25, body, Vector3.ZERO, 6, 4)
	ell(p, b, Vector3.ONE * r * 1.0, body, Vector3.ZERO, 6, 4)

# A hydraulic ram across a joint: the barrel rides the upper pivot, the rod the lower one, and
# aim_rams() keeps them pointed at each other, so the rod slides in and out as the joint works.
static func _ram(parts: Dictionary, upper: Node3D, lower: Node3D, a: Vector3, b: Vector3, r: float, body: Array, rod: Array) -> void:
	var rc := _pivot(upper, a, "ram")
	var rr := _pivot(lower, b, "rod")
	var ln := ((lower.transform * b) - a).length()
	cy(rc, Vector3.ZERO, Vector3(0, 0, -ln * 0.62), r, r, body, 8)
	cy(rc, Vector3(0, 0, -ln * 0.62), Vector3(0, 0, -ln * 0.66), r * 1.25, r * 1.25, body, 8)
	ell(rc, Vector3.ZERO, Vector3.ONE * r * 1.35, body, Vector3.ZERO, 6, 4)
	cy(rr, Vector3.ZERO, Vector3(0, 0, -ln * 0.72), r * 0.5, r * 0.5, rod, 6)
	ell(rr, Vector3.ZERO, Vector3.ONE * r * 1.1, body, Vector3.ZERO, 6, 4)
	if not parts.has("rams"):
		parts.rams = []
	parts.rams.append([rc, rr, lower])

static func aim_rams(parts: Dictionary) -> void:
	for r in parts.get("rams", []):
		var rc: Node3D = r[0]
		var rr: Node3D = r[1]
		var lo: Node3D = r[2]
		var d := lo.transform * rr.position - rc.position
		if d.length_squared() > 1e-6:
			rc.basis = Basis.looking_at(d, Vector3.RIGHT)
		var back := lo.transform.affine_inverse() * rc.position - rr.position
		if back.length_squared() > 1e-6:
			rr.basis = Basis.looking_at(back, Vector3.RIGHT)

static func _mech(rng: RandomNumberGenerator) -> Dictionary:
	var shade := rng.randf_range(-0.04, 0.04)
	var armor := P(Color(0.4 + shade, 0.42 + shade, 0.43 + shade), 0.5, 0.0, 0.55)
	var armor2 := P(Color(0.27 + shade, 0.29 + shade, 0.3 + shade), 0.55, 0.0, 0.6)
	var frame := P(Color(0.09, 0.09, 0.1), 0.5, 0.0, 0.8)
	var rod := P(Color(0.62, 0.63, 0.66), 0.2, 0.0, 1.0)
	# the hazard paint long since chipped and sun-faded to a dirty ochre
	var hazard := PR(Color(0.42, 0.33, 0.13), 0.75, 0.5, 0.2)
	var rust := P(Color(0.34, 0.2, 0.12), 0.9, 0.0, 0.25)
	var streak := P(Color(0.27, 0.15, 0.09), 0.92, 0.0, 0.15)
	var scrap := PR(Color(0.3, 0.28, 0.24), 0.7, 0.5, 0.45)
	var soot := P(Color(0.04, 0.04, 0.04), 0.9)
	var stencil := P(Color(0.66, 0.66, 0.62), 0.6, 0.0, 0.2)
	var cable := P(Color(0.07, 0.07, 0.07), 0.7)
	var sensor := P(Color(1.0, 0.22, 0.06), 0.3, 4.5)
	var parts := _rig({"h": 1.0, "g": 1.3, "sw": 1.45, "arm": 1.04, "leg": 1.0, "neck_y": 0.34, "neck_z": -0.06})
	parts.kind = "mech"
	var m: Dictionary = parts.m
	var sx: float = m.sx
	var ua: float = m.ua
	var fa: float = m.fa
	var th: float = m.th
	var sn: float = m.sn
	var s: Node3D = parts.spine
	var t: Node3D = parts.torso
	var head: Node3D = parts.head
	# pelvis block, hip actuators, skirt plates, a turret ring for a waist
	bx(t, Vector3(0.3, 0.15, 0.22), Vector3(0, -0.04, 0), frame, Vector3.ZERO, 0.02)
	cy(t, Vector3(-0.2, -0.07, 0), Vector3(0.2, -0.07, 0), 0.062, 0.062, armor2, 10)
	bx(t, Vector3(0.17, 0.2, 0.035), Vector3(0, -0.07, -0.13), armor, Vector3(0.2, 0, 0), 0.012)
	bx(t, Vector3(0.1, 0.05, 0.04), Vector3(0, -0.02, -0.15), hazard, Vector3(0.2, 0, 0), 0.008)
	bx(t, Vector3(0.2, 0.18, 0.035), Vector3(0, -0.07, 0.13), armor2, Vector3(-0.2, 0, 0), 0.012)
	for side: float in [-1.0, 1.0]:
		bx(t, Vector3(0.035, 0.2, 0.22), Vector3(side * 0.2, -0.09, 0), armor, Vector3(0, 0, side * 0.18), 0.012)
	cy(t, Vector3(0, 0.04, 0), Vector3(0, 0.1, 0), 0.13, 0.13, frame, 12)
	cy(t, Vector3(0, 0.1, 0), Vector3(0, 0.22, 0), 0.1, 0.11, armor2, 12)
	for side: float in [-1.0, 1.0]:
		_piston(t, Vector3(side * 0.13, 0.02, -0.05), Vector3(side * 0.15, 0.27, -0.09), 0.02, frame, rod)
		_piston(t, Vector3(side * 0.12, 0.02, 0.08), Vector3(side * 0.13, 0.27, 0.11), 0.018, frame, rod)
	# hull: sloped glacis, hatch with a vision slit, grilles, top deck
	bx(s, Vector3(0.54, 0.3, 0.36), Vector3(0, 0.18, 0), armor, Vector3.ZERO, 0.03)
	bx(s, Vector3(0.44, 0.22, 0.06), Vector3(0, 0.2, -0.19), armor, Vector3(0.28, 0, 0), 0.015)
	bx(s, Vector3(0.44, 0.14, 0.06), Vector3(0, 0.06, -0.175), armor2, Vector3(-0.35, 0, 0), 0.015)
	bx(s, Vector3(0.2, 0.15, 0.03), Vector3(0, 0.2, -0.225), armor2, Vector3(0.28, 0, 0), 0.01)
	bx(s, Vector3(0.13, 0.02, 0.012), Vector3(0, 0.23, -0.248), soot, Vector3(0.28, 0, 0))
	for side: float in [-1.0, 1.0]:
		bx(s, Vector3(0.1, 0.11, 0.02), Vector3(side * 0.165, 0.2, -0.212), soot, Vector3(0.28, 0, 0))
		for k in 4:
			bx(s, Vector3(0.1, 0.008, 0.016), Vector3(side * 0.165, 0.163 + k * 0.026, -0.214 + k * 0.007), armor2, Vector3(0.6, 0, 0))
	bx(s, Vector3(0.62, 0.07, 0.4), Vector3(0, 0.345, 0.01), armor, Vector3.ZERO, 0.02)
	bx(s, Vector3(0.63, 0.03, 0.41), Vector3(0, 0.3, 0.01), hazard, Vector3.ZERO, 0.008)
	bx(s, Vector3(0.1, 0.035, 0.008), Vector3(-0.17, 0.09, -0.199), stencil, Vector3(-0.35, 0, 0))
	bx(s, Vector3(0.035, 0.035, 0.008), Vector3(-0.09, 0.09, -0.199), stencil, Vector3(-0.35, 0, 0))
	# wear: rust blooms, impact pocks, scorch
	for i in 7:
		var rp := Vector3(rng.randf_range(-0.25, 0.25), rng.randf_range(0.05, 0.33), -0.182)
		ell(s, rp, Vector3(rng.randf_range(0.02, 0.05), rng.randf_range(0.03, 0.09), 0.02), rust, Vector3(0.28, 0, 0), 6, 3, 0.2)
	for i in 5:
		ell(s, Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(0.1, 0.3), -0.2), Vector3.ONE * rng.randf_range(0.01, 0.018), soot, Vector3.ZERO, 5, 3)
	# rust bleeding down from every seam and bolt, a scrap plate welded over an old breach
	for i in 9:
		var sx2 := rng.randf_range(-0.26, 0.26)
		var top := rng.randf_range(0.2, 0.33)
		var ln2 := rng.randf_range(0.06, 0.16)
		ell(s, Vector3(sx2, top - ln2 * 0.5, -0.183 - 0.08 * (top - ln2 * 0.5 - 0.06)), Vector3(rng.randf_range(0.006, 0.012), ln2 * 0.5, 0.004), streak, Vector3(0.28, 0, 0), 5, 3)
	var pside := -1.0 if rng.randf() < 0.5 else 1.0
	bx(s, Vector3(0.17, 0.13, 0.02), Vector3(pside * 0.13, 0.13, -0.21), scrap, Vector3(0.28 - 0.1, pside * 0.12, rng.randf_range(-0.15, 0.15)), 0.004)
	for k in 6:
		ell(s, Vector3(pside * 0.13 + (k % 3 - 1) * 0.07, 0.13 + (k / 3 - 0.5) * 0.1, -0.223), Vector3.ONE * 0.008, frame, Vector3.ZERO, 5, 3)
	# loose cable bundles sagging between the hull and the hips
	for side: float in [-1.0, 1.0]:
		rope(s, [Vector3(side * 0.22, 0.04, 0.12), Vector3(side * 0.25, -0.06, 0.15), Vector3(side * 0.2, -0.13, 0.12), Vector3(side * 0.15, -0.12, 0.06)], 0.011, 0.011, cable, 5)
		rope(s, [Vector3(side * 0.2, 0.02, 0.15), Vector3(side * 0.23, -0.1, 0.18), Vector3(side * 0.16, -0.15, 0.15)], 0.007, 0.007, P(Color(0.25, 0.08, 0.06), 0.6), 4)
	# backpack: engine block, radiator fins, twin exhaust stacks, rocket pods
	bx(s, Vector3(0.44, 0.34, 0.16), Vector3(0, 0.2, 0.25), armor2, Vector3.ZERO, 0.02)
	for k in 6:
		bx(s, Vector3(0.3, 0.012, 0.03), Vector3(0, 0.08 + k * 0.045, 0.338), frame, Vector3.ZERO)
	for side: float in [-1.0, 1.0]:
		cy(s, Vector3(side * 0.17, 0.3, 0.3), Vector3(side * 0.19, 0.6, 0.34), 0.035, 0.03, rust, 8)
		cy(s, Vector3(side * 0.19, 0.6, 0.34), Vector3(side * 0.195, 0.62, 0.345), 0.036, 0.036, soot, 8)
		bx(s, Vector3(0.17, 0.15, 0.24), Vector3(side * 0.4, 0.47, 0.1), armor, Vector3(-0.12, 0, 0), 0.015)
		bx(s, Vector3(0.175, 0.03, 0.245), Vector3(side * 0.4, 0.41, 0.1), hazard, Vector3(-0.12, 0, 0), 0.006)
		for r in 2:
			for cc in 2:
				cy(s, Vector3(side * 0.4 - 0.04 + cc * 0.08, 0.455 + r * 0.065, -0.012 - r * 0.008), Vector3(side * 0.4 - 0.04 + cc * 0.08, 0.455 + r * 0.065, -0.03 - r * 0.008), 0.026, 0.026, soot, 8)
		rope(s, [Vector3(side * 0.18, 0.3, 0.2), Vector3(side * 0.3, 0.42, 0.12), Vector3(side * 0.36, 0.36, 0.02), Vector3(side * sx, 0.31, 0.04)], 0.016, 0.016, cable, 5)
	rope(s, [Vector3(0.1, 0.36, 0.2), Vector3(0.05, 0.42, 0.08), Vector3(0.03, 0.4, 0.0)], 0.012, 0.012, cable, 5)
	# sensor head: an armoured wedge sunk between the shoulders, one burning slit
	cy(head, Vector3(0, -0.05, 0.02), Vector3(0, 0.03, 0.01), 0.06, 0.06, frame, 10)
	bx(head, Vector3(0.2, 0.13, 0.2), Vector3(0, 0.09, 0.0), armor, Vector3.ZERO, 0.02)
	bx(head, Vector3(0.21, 0.05, 0.12), Vector3(0, 0.13, -0.07), armor, Vector3(-0.35, 0, 0), 0.012)
	bx(head, Vector3(0.18, 0.05, 0.08), Vector3(0, 0.045, -0.09), armor2, Vector3(0.3, 0, 0), 0.012)
	bx(head, Vector3(0.16, 0.03, 0.02), Vector3(0, 0.09, -0.108), soot, Vector3.ZERO)
	for side: float in [-1.0, 1.0]:
		cy(head, Vector3(side * 0.1, 0.09, -0.02), Vector3(side * 0.13, 0.09, -0.02), 0.035, 0.035, armor2, 8)
		cy(head, Vector3(side * 0.115, 0.09, -0.05), Vector3(side * 0.115, 0.09, -0.12), 0.012, 0.012, frame, 6)
	seg(head, Vector3(-0.08, 0.15, 0.07), Vector3(-0.1, 0.42, 0.11), 0.004, 0.002, frame, [], 4)
	bx(head, Vector3(0.05, 0.05, 0.06), Vector3(0.06, 0.18, 0.04), armor2, Vector3.ZERO, 0.01)
	var visor := _mnode(head, Vector3(0, 0.09, -0.118), "eyes")
	bx(visor, Vector3(0.1, 0.014, 0.008), Vector3(-0.012, 0, 0), sensor)
	bx(visor, Vector3(0.022, 0.022, 0.008), Vector3(0.058, 0, 0), sensor)
	visor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parts.eyes.append(visor)
	parts.head_mesh = head
	parts.head_center = Vector3(0, 0.09, 0)
	parts.head_r = 0.14
	for side: float in [-1.0, 1.0]:
		var sfx := "l" if side < 0.0 else "r"
		var arm: Node3D = parts["arm_" + sfx]
		var fore: Node3D = parts["fore_" + sfx]
		# shoulder: ball joint under a layered pauldron
		ell(arm, Vector3.ZERO, Vector3.ONE * 0.085, frame, Vector3.ZERO, 8, 5)
		bx(arm, Vector3(0.24, 0.07, 0.3), Vector3(side * 0.04, 0.08, 0), armor, Vector3(0, 0, side * -0.2), 0.02)
		bx(arm, Vector3(0.07, 0.2, 0.3), Vector3(side * 0.13, -0.01, 0), armor, Vector3(0, 0, side * -0.12), 0.02)
		bx(arm, Vector3(0.075, 0.035, 0.305), Vector3(side * 0.135, -0.07, 0), hazard, Vector3(0, 0, side * -0.12), 0.008)
		cy(arm, Vector3(0, -0.06, 0), Vector3(0, -ua + 0.03, 0), 0.045, 0.045, frame, 8)
		bx(arm, Vector3(0.12, 0.17, 0.13), Vector3(0, -0.17, 0), armor2, Vector3.ZERO, 0.015)
		_piston(arm, Vector3(0, -0.05, 0.065), Vector3(0, -ua + 0.01, 0.07), 0.016, frame, rod)
		_ram(parts, arm, fore, Vector3(side * 0.07, -0.11, 0.06), Vector3(side * 0.07, -0.12, 0.05), 0.019, frame, rod)
		cy(fore, Vector3(-0.075, 0, 0), Vector3(0.075, 0, 0), 0.055, 0.055, frame, 10)
		ell(arm, Vector3(side * 0.06, 0.1, -0.06), Vector3(0.04, 0.02, 0.05), rust, Vector3.ZERO, 6, 3, 0.2)
		if side > 0.0:
			# right forearm: a twin-barrel autocannon with its ammunition box
			bx(fore, Vector3(0.15, 0.3, 0.17), Vector3(0, -0.17, 0), armor, Vector3.ZERO, 0.02)
			bx(fore, Vector3(0.155, 0.04, 0.175), Vector3(0, -0.07, 0), armor2, Vector3.ZERO, 0.008)
			bx(fore, Vector3(0.09, 0.2, 0.1), Vector3(0.1, -0.16, 0.02), P(Color(0.25, 0.28, 0.2), 0.7, 0.0, 0.3), Vector3.ZERO, 0.012)
			rope(fore, [Vector3(0.1, -0.06, 0.02), Vector3(0.11, 0.02, 0.06), Vector3(0.06, 0.08, 0.08)], 0.02, 0.02, P(Color(0.5, 0.4, 0.18), 0.4, 0.0, 0.8), 5)
			for k: float in [-1.0, 1.0]:
				cy(fore, Vector3(k * 0.032, -0.3, -0.01), Vector3(k * 0.032, -0.68, -0.01), 0.02, 0.02, frame, 8)
				cy(fore, Vector3(k * 0.032, -0.62, -0.01), Vector3(k * 0.032, -0.7, -0.01), 0.028, 0.028, soot, 8)
			bx(fore, Vector3(0.11, 0.05, 0.06), Vector3(0, -0.45, -0.01), frame, Vector3.ZERO, 0.01)
			bx(fore, Vector3(0.11, 0.07, 0.07), Vector3(0, -0.32, -0.01), armor2, Vector3.ZERO, 0.012)
			var mz := _pivot(fore, Vector3(0, -0.7, -0.01), "muzzle")
			parts.muzzle = mz
		else:
			# left forearm: a three-fingered gripper behind a slab riot shield
			bx(fore, Vector3(0.13, 0.28, 0.14), Vector3(0, -0.16, 0), armor, Vector3.ZERO, 0.02)
			bx(fore, Vector3(0.135, 0.04, 0.145), Vector3(0, -0.07, 0), armor2, Vector3.ZERO, 0.008)
			bx(fore, Vector3(0.11, 0.09, 0.11), Vector3(0, -0.34, 0), frame, Vector3.ZERO, 0.015)
			for k in 3:
				bx(fore, Vector3(0.028, 0.1, 0.03), Vector3(-0.04 + k * 0.04, -0.42, 0.02), frame, Vector3(-0.4, 0, 0), 0.008)
			bx(fore, Vector3(0.04, 0.62, 0.36), Vector3(-0.13, -0.24, -0.02), armor, Vector3(0, 0, 0.04), 0.018)
			bx(fore, Vector3(0.012, 0.07, 0.2), Vector3(-0.155, -0.07, -0.02), soot, Vector3(0, 0, 0.04))
			for k in 4:
				bx(fore, Vector3(0.012, 0.035, 0.2), Vector3(-0.155, -0.36 - k * 0.045, -0.02), hazard if k % 2 == 0 else soot, Vector3(0.5, 0, 0.04))
			for k in 4:
				ell(fore, Vector3(-0.155, -0.0 - (k / 2) * 0.48, -0.16 + (k % 2) * 0.28), Vector3.ONE * 0.014, frame, Vector3.ZERO, 5, 3)
			ell(fore, Vector3(-0.155, -0.22, 0.06), Vector3(0.012, 0.08, 0.05), rust, Vector3.ZERO, 6, 3, 0.2)
			bx(fore, Vector3(0.08, 0.04, 0.04), Vector3(-0.08, -0.14, 0.0), frame, Vector3.ZERO, 0.008)
		var leg: Node3D = parts["leg_" + sfx]
		var shin: Node3D = parts["shin_" + sfx]
		cy(leg, Vector3(-0.07, 0, 0), Vector3(0.07, 0, 0), 0.07, 0.07, frame, 10)
		cy(leg, Vector3(0, -0.04, 0), Vector3(0, -th + 0.04, 0), 0.055, 0.05, frame, 8)
		bx(leg, Vector3(0.17, 0.3, 0.07), Vector3(0, -0.2, -0.075), armor, Vector3(0.05, 0, 0), 0.02)
		bx(leg, Vector3(0.05, 0.26, 0.14), Vector3(side * 0.085, -0.2, 0.0), armor2, Vector3.ZERO, 0.012)
		_piston(leg, Vector3(0, -0.03, 0.075), Vector3(0, -th + 0.02, 0.085), 0.022, frame, rod)
		_ram(parts, leg, shin, Vector3(side * 0.095, -0.16, 0.05), Vector3(side * 0.1, -0.16, 0.06), 0.024, frame, rod)
		cy(shin, Vector3(-0.085, 0, 0), Vector3(0.085, 0, 0), 0.06, 0.06, frame, 10)
		bx(shin, Vector3(0.15, 0.13, 0.06), Vector3(0, 0.0, -0.085), armor, Vector3(-0.25, 0, 0), 0.02)
		bx(shin, Vector3(0.19, 0.36, 0.2), Vector3(0, -0.25, 0.0), armor, Vector3.ZERO, 0.025)
		bx(shin, Vector3(0.195, 0.04, 0.205), Vector3(0, -0.12, 0.0), hazard, Vector3.ZERO, 0.008)
		for k in 4:
			bx(shin, Vector3(0.13, 0.012, 0.03), Vector3(0, -0.2 - k * 0.04, 0.108), frame)
		_piston(shin, Vector3(side * 0.07, -0.05, 0.09), Vector3(side * 0.07, -sn + 0.0, 0.1), 0.018, frame, rod)
		ell(shin, Vector3(side * 0.05, -0.3, -0.1), Vector3(0.04, 0.07, 0.015), rust, Vector3.ZERO, 6, 3, 0.2)
		# foot: ankle block, splayed toe plates, heel spur
		bx(shin, Vector3(0.14, 0.08, 0.16), Vector3(0, -sn - 0.02, 0.0), frame, Vector3.ZERO, 0.015)
		bx(shin, Vector3(0.21, 0.05, 0.3), Vector3(0, -sn - 0.07, -0.06), armor2, Vector3.ZERO, 0.015)
		for k: float in [-1.0, 1.0]:
			bx(shin, Vector3(0.09, 0.05, 0.17), Vector3(k * 0.06, -sn - 0.062, -0.24), armor, Vector3(0.12, k * -0.25, 0), 0.015)
		bx(shin, Vector3(0.09, 0.06, 0.14), Vector3(0, -sn - 0.06, 0.15), armor, Vector3(-0.3, 0, 0), 0.015)
	parts.pose = {"style": "mech", "hunch": 0.06, "thigh": 0.12, "shin": -0.24, "splay": 0.06, "lean": 0.04, "lean_run": 0.1, "stride": 1.0, "knee": 0.7, "step": 0.6, "bob": 0.04, "sway": 0.05,
		"arm_l": Vector3(0.45, 0, 0.2), "arm_r": Vector3(0.5, 0, -0.05), "elb_l": 1.0, "elb_r": 0.7,
		"aim_l": Vector3(0.55, 0, 0.25), "aim_r": Vector3(0.95, 0, -0.1), "aim_el": 1.05, "aim_er": 0.55}
	return parts

# ================= wildlife =================
static func _quad(rng: RandomNumberGenerator, kind: String) -> Dictionary:
	var parts := {"meshes": [], "quad": true, "eyes": [], "kind": kind}
	var root := Node3D.new()
	root.name = "Body"
	parts.root = root
	var boar := kind == "boar"
	var col := (Color(0.23, 0.18, 0.15) if boar else Color(0.42, 0.31, 0.21)).darkened(rng.randf_range(0.0, 0.2))
	var hide := PR(col, 1.0, 0.5)
	var under := PR(col.lightened(0.12), 1.0, 0.5)
	var darkc := P(col.darkened(0.55), 0.9)
	var hoof := P(Color(0.07, 0.06, 0.05), 0.6)
	var gore := P(C_GORE, 0.3)
	var bone := P(C_BONE, 0.5)
	var leg_h := 0.46 if boar else 0.88
	var bl := 1.0 if boar else 1.1
	var body := _pivot(root, Vector3(0, leg_h + (0.22 if boar else 0.2), 0), "body")
	parts.torso = body
	parts.hips = body
	parts.hips_y = body.position.y
	var head: Node3D
	if boar:
		# a barrel of muscle under a bristling hump, mange and sores down one flank
		ell(body, Vector3(0, 0.0, 0.05), Vector3(0.25, 0.25, 0.5), hide, Vector3.ZERO, 12, 7, 0.03)
		ell(body, Vector3(0, 0.1, -0.25), Vector3(0.24, 0.26, 0.3), hide, Vector3(0.3, 0, 0), 11, 6)
		ell(body, Vector3(0, -0.1, 0.05), Vector3(0.2, 0.17, 0.4), under, Vector3.ZERO, 10, 5)
		ell(body, Vector3(0, -0.02, 0.42), Vector3(0.2, 0.2, 0.2), hide, Vector3.ZERO, 9, 5)
		for i in 16:
			var z := -0.5 + i * 0.055
			var hh := 0.1 * sin(PI * clampf((i + 1.0) / 13.0, 0.0, 1.0)) + 0.04
			cy(body, Vector3(rng.randf_range(-0.03, 0.03), 0.25 + 0.08 * maxf(0.0, -z), z), Vector3(rng.randf_range(-0.04, 0.04), 0.27 + 0.08 * maxf(0.0, -z) + hh, z + 0.06), 0.02, 0.0, darkc, 4, false)
		var fs := -1.0 if rng.randf() < 0.5 else 1.0
		ell(body, Vector3(fs * 0.2, 0.02, 0.1), Vector3(0.06, 0.11, 0.16), gore, Vector3.ZERO, 8, 4, 0.15)
		for i in 4:
			seg(body, Vector3(fs * 0.235, 0.1, 0.0 + i * 0.065), Vector3(fs * 0.25, -0.06, 0.02 + i * 0.065), 0.01, 0.01, bone, [], 4)
		for i in 5:
			ell(body, Vector3(-fs * 0.22 * rng.randf_range(0.8, 1.0), rng.randf_range(-0.05, 0.15), rng.randf_range(-0.3, 0.35)), Vector3.ONE * rng.randf_range(0.025, 0.05), P(Color(0.4, 0.28, 0.24), 0.5), Vector3.ZERO, 6, 4, 0.2)
		rope(body, [Vector3(0, 0.08, 0.6), Vector3(0, 0.12, 0.68), Vector3(0.02, 0.04, 0.72)], 0.014, 0.006, hide, 4)
		head = _pivot(body, Vector3(0, 0.08, -0.5), "head")
		ell(head, Vector3(0, -0.02, -0.1), Vector3(0.16, 0.17, 0.2), hide, Vector3(0.25, 0, 0), 10, 6)
		seg(head, Vector3(0, -0.07, -0.2), Vector3(0, -0.12, -0.42), 0.1, 0.07, hide, [], 8)
		cy(head, Vector3(0, -0.12, -0.42), Vector3(0, -0.125, -0.455), 0.066, 0.06, P(Color(0.3, 0.2, 0.19), 0.5), 8)
		for side: float in [-1.0, 1.0]:
			ell(head, Vector3(side * 0.022, -0.125, -0.457), Vector3(0.012, 0.016, 0.006), darkc, Vector3.ZERO, 5, 3)
			# tusks curling up past the snout
			rope(head, [Vector3(side * 0.07, -0.15, -0.33), Vector3(side * 0.11, -0.12, -0.39), Vector3(side * 0.115, -0.04, -0.41), Vector3(side * 0.09, 0.02, -0.39)], 0.018, 0.004, bone, 5)
			ell(head, Vector3(side * 0.11, 0.04, -0.2), Vector3(0.014, 0.011, 0.012), darkc, Vector3.ZERO, 5, 3)
			qd(head, Vector3(side * 0.1, 0.1, -0.06), Vector3(side * 0.15, 0.08, -0.04), Vector3(side * 0.2, 0.19, -0.08), Vector3(side * 0.13, 0.2, -0.09), hide)
		ell(head, Vector3(0, -0.18, -0.3), Vector3(0.06, 0.03, 0.1), darkc, Vector3.ZERO, 7, 3)
		var be := _mnode(head, Vector3(0, 0.04, -0.212), "eyes")
		for side: float in [-1.0, 1.0]:
			ell(be, Vector3(side * 0.114, 0, 0), Vector3.ONE * 0.006, P(Color(0.6, 0.36, 0.22), 0.2, 0.3), Vector3.ZERO, 5, 3)
		be.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parts.eyes.append(be)
		parts.head_center = Vector3(0, -0.04, -0.2)
	else:
		# deer: lean, ribby, patches of bare hide where the fur has come away
		ell(body, Vector3(0, 0.0, 0.0), Vector3(0.17, 0.2, 0.52), hide, Vector3.ZERO, 11, 7)
		ell(body, Vector3(0, 0.03, -0.3), Vector3(0.17, 0.22, 0.25), hide, Vector3(0.2, 0, 0), 10, 6)
		ell(body, Vector3(0, -0.08, 0.05), Vector3(0.13, 0.13, 0.42), under, Vector3.ZERO, 9, 5)
		ell(body, Vector3(0, 0.02, 0.38), Vector3(0.17, 0.2, 0.2), hide, Vector3.ZERO, 9, 5)
		for side: float in [-1.0, 1.0]:
			for i in 5:
				seg(body, Vector3(side * 0.13, 0.12, -0.12 + i * 0.07), Vector3(side * 0.158, -0.08, -0.1 + i * 0.07), 0.01, 0.01, P(col.lightened(0.05), 0.95), [], 4)
		for i in 4:
			ell(body, Vector3((-1.0 if i % 2 == 0 else 1.0) * 0.16, rng.randf_range(-0.05, 0.12), rng.randf_range(-0.35, 0.4)), Vector3(0.03, rng.randf_range(0.04, 0.08), rng.randf_range(0.05, 0.1)), P(Color(0.36, 0.25, 0.23), 0.6), Vector3.ZERO, 6, 3, 0.15)
		qd(body, Vector3(-0.04, 0.12, 0.55), Vector3(0.04, 0.12, 0.55), Vector3(0.03, 0.0, 0.63), Vector3(-0.03, 0.0, 0.63), P(Color(0.7, 0.68, 0.62), 0.95))
		head = _pivot(body, Vector3(0, 0.14, -0.46), "head")
		seg(head, Vector3(0, -0.04, 0.06), Vector3(0, 0.38, -0.12), 0.09, 0.055, hide, [], 8)
		ell(head, Vector3(0, 0.44, -0.16), Vector3(0.07, 0.075, 0.1), hide, Vector3(0.3, 0, 0), 9, 5)
		seg(head, Vector3(0, 0.42, -0.2), Vector3(0, 0.36, -0.36), 0.05, 0.032, hide, [], 7)
		ell(head, Vector3(0, 0.36, -0.385), Vector3(0.024, 0.02, 0.016), darkc, Vector3.ZERO, 6, 3)
		# the bones showing through a starved hide: spine, shoulder blades, hips
		ell(body, Vector3(0, 0.185, 0.05), Vector3(0.03, 0.022, 0.42), hide, Vector3.ZERO, 7, 4)
		for side: float in [-1.0, 1.0]:
			ell(body, Vector3(side * 0.118, 0.12, 0.36), Vector3(0.035, 0.03, 0.045), hide, Vector3.ZERO, 6, 4)
			ell(body, Vector3(side * 0.13, 0.1, -0.33), Vector3(0.03, 0.1, 0.07), hide, Vector3(0.3, 0, 0), 6, 4)
		for side: float in [-1.0, 1.0]:
			# ears: cupped, pale inside, one of them torn
			var eb := Vector3(side * 0.05, 0.475, -0.1)
			var eu2 := Vector3(side * 0.85, 0.42, 0.25).normalized()
			_membrane(head, eb, eu2, Vector3(0, 0.3, -1.0).cross(eu2).normalized() * side, 0.1 if side < 0.0 else 0.075, 0.033, 0.012, P(col.lightened(0.2).lerp(Color(0.5, 0.4, 0.36), 0.3), 0.95), hide, darkc, side)
			ell(head, Vector3(side * 0.063, 0.455, -0.2), Vector3(0.012, 0.012, 0.014), darkc, Vector3.ZERO, 5, 3)
			# antlers: one side always grows wrong
			var k := 1.0 if side < 0.0 else rng.randf_range(0.5, 0.8)
			var a0 := Vector3(side * 0.035, 0.5, -0.12)
			var a1 := a0 + Vector3(side * 0.1, 0.16, 0.03) * k
			var a2 := a1 + Vector3(side * 0.07, 0.18, -0.04) * k
			rope(head, [a0, a1, a2], 0.016, 0.006, bone, 5)
			seg(head, a1, a1 + Vector3(side * -0.02, 0.13, -0.09) * k, 0.011, 0.004, bone, [], 4)
			seg(head, a0.lerp(a1, 0.5), a0.lerp(a1, 0.5) + Vector3(side * 0.02, 0.07, -0.1) * k, 0.01, 0.004, bone, [], 4)
			if side > 0.0:
				seg(head, a2, a2 + Vector3(side * 0.09, -0.05, 0.05), 0.008, 0.003, bone, [], 4)
		parts.head_center = Vector3(0, 0.43, -0.2)
	parts.head = head
	parts.head_mesh = head
	parts.head_r = 0.18
	var legs := []
	var lows := []
	var lr := 0.055 if boar else 0.036
	for i in 4:
		var fx := -1.0 if i % 2 == 0 else 1.0
		var front := i < 2
		var leg := _pivot(body, Vector3(fx * (0.16 if boar else 0.11), -0.08, (-bl * 0.36) if front else (bl * 0.36)), "leg%d" % i)
		var top := leg_h + 0.14
		# the lower leg hinges at the knee of a foreleg (pointing forward) or the hock of a hind leg
		# (pointing back), so it can fold through the stride and when the animal goes down
		var jt := Vector3(0, -top * 0.52, -0.015 if front else 0.08)
		if front:
			ell(leg, Vector3(0, -0.03, 0.0), Vector3(lr * 1.9, top * 0.3, lr * 2.4), hide, Vector3.ZERO, 8, 5)
			var elb := Vector3(0, -top * 0.3, 0.028)
			seg(leg, Vector3(0, -0.05, 0.01), elb, lr * 1.3, lr * 0.95, hide, [], 7)
			seg(leg, elb, jt, lr * 0.95, lr * 0.66, hide, [], 7)
			ell(leg, jt, Vector3.ONE * lr * 0.7, hide, Vector3.ZERO, 5, 3)
		else:
			# the haunch, the stifle forward, the gaskin swept back to a bony hock
			ell(leg, Vector3(0, -0.04, 0.01), Vector3(lr * 2.1, top * 0.34, lr * 2.8), hide, Vector3.ZERO, 8, 5)
			var stifle := Vector3(0, -top * 0.27, -0.06)
			seg(leg, Vector3(0, -0.06, 0.0), stifle, lr * 1.45, lr * 1.0, hide, [], 7)
			seg(leg, stifle, jt, lr * 0.95, lr * 0.6, hide, [], 7)
			ell(leg, jt + Vector3(0, 0.012, 0.02), Vector3(lr * 0.5, lr * 0.9, lr * 0.6), darkc, Vector3.ZERO, 5, 3)
		var lo := _pivot(leg, jt, "low")
		# the cannon straight down to the fetlock, a short pastern, a split hoof
		var fet := Vector3(0, -top * 0.4, 0.012 if front else -0.008)
		seg(lo, Vector3.ZERO, fet, lr * 0.6, lr * 0.46, hide, darkc, 6)
		ell(lo, fet, Vector3.ONE * lr * 0.6, darkc, Vector3.ZERO, 5, 3)
		var hf := Vector3(0, -top * 0.48 + 0.03, fet.z - 0.025)
		seg(lo, fet, hf, lr * 0.48, lr * 0.52, darkc, [], 6)
		for k: float in [-1.0, 1.0]:
			ell(lo, hf + Vector3(k * lr * 0.36, -0.018, -0.012), Vector3(lr * 0.34, lr * 0.55, lr * 0.75), hoof, Vector3(0.2, 0, 0), 6, 3)
		legs.append(leg)
		lows.append(lo)
	parts.legs = legs
	parts.legs_lo = lows
	return parts

# ================= pose library =================
# Named poses the brains ask for by name and weight (Monster.set_pose / play_pose / start_attack).
# Monster._animate_biped loads its working pose into one shared PoseVars, calls pose_biped() for
# every active pose, and reads it back just before the hit reactions and the final easing, so a
# pose here is plain arithmetic on the same variables the animator uses. Conventions: lean > 0
# pitches the trunk forward; th_* > 0 swings a thigh forward; kn_* < 0 folds a knee; an arm's x
# is 0 hanging, PI/2 straight out in front of the chest, PI overhead; its z opens the LEFT arm
# outward with a negative value and the RIGHT arm with a positive one; el / er > 0 fold the
# elbow; head_x > 0 tips the head back, head_z > 0 cocks it to the left, tilt > 0 leans the
# shoulders left. To add a pose: add a case below (and its name to POSES), then look at it with
#   RT_MON=walker RT_MON_POSE=<name> ... res://scenes/MonDump.tscn   (see scenes/MonDump.gd)
const POSES := ["crawl", "dead", "rise", "feed", "grab_wind", "grab", "bite", "stunned", "stumble", "crouch",
	"pound", "slump", "vomit", "inhale", "forearm",
	"lean_l", "lean_r", "peek", "howl", "roar", "charge", "taunt", "sniff", "listen", "limp", "shield", "panic", "point", "groan",
	"reload", "throw", "stim", "carve", "warm", "overhead", "fuse"]
const POSES_QUAD := ["charge", "graze", "bolt", "alert", "paw", "root", "scan", "bound", "snort", "stunned"]
const POSES_BEAST := ["coil", "cloak"]      # bipeds too (the werewolf's and the vampire's own)

class PoseVars:
	# in and out: the working pose
	var lean := 0.0
	var hunch := 0.0
	var tilt := 0.0
	var twist := 0.0
	var hip_roll := 0.0
	var hip_y := 0.0
	var head_x := 0.0
	var head_y := 0.0
	var head_z := 0.0
	var jaw := 0.0
	var th_l := 0.0
	var th_r := 0.0
	var kn_l := 0.0
	var kn_r := 0.0
	var al := Vector3.ZERO
	var ar := Vector3.ZERO
	var el := 0.0
	var er := 0.0
	var look := 1.0        # 0 stops the head tracking the thing it hunts
	var ground := 0.0      # 0..1: the hips lie at ground_y instead of standing on the legs
	var ground_y := 0.0
	var arm_rate := 14.0
	# in only
	var t := 0.0           # the body clock
	var sl := 0.0          # sin / cos of the gait phase
	var cl := 0.0
	var mv := 0.0          # 0 standing .. 1 moving
	var run := 0.0         # 0 .. 1 of top speed
	var bend := 0.0        # lean + hunch before any pose
	var hang := 0.0        # the arm angle that hangs plumb
	var jaw_max := 0.8
	var seed := 0.0
	# quadrupeds
	var q_head_x := 0.0    # head pitch (negative = down)
	var q_head_y := 0.0
	var q_body_x := 0.0
	var q_body_y := 0.0
	var q_fore := 0.0      # extra swing on the left foreleg (pawing)

static var pv := PoseVars.new()

static func pose_biped(pose_name: String, w: float, p: PoseVars) -> void:
	match pose_name:
		"crawl":
			# prone, dragging itself along on its forearms, legs trailing
			p.lean = lerpf(p.lean, 1.42, w)
			p.hunch = lerpf(p.hunch, -0.12, w)
			p.th_l = lerpf(p.th_l, -1.36, w)
			p.th_r = lerpf(p.th_r, -1.3, w)
			p.kn_l = lerpf(p.kn_l, -0.12 - 0.3 * maxf(0.0, p.sl) * p.mv, w)
			p.kn_r = lerpf(p.kn_r, -0.25 - 0.3 * maxf(0.0, -p.sl) * p.mv, w)
			p.al = p.al.lerp(Vector3(2.72 + 0.34 * p.sl * p.mv, 0, -0.3), w)
			p.ar = p.ar.lerp(Vector3(2.72 - 0.34 * p.sl * p.mv, 0, 0.3), w)
			p.el = lerpf(p.el, 0.55 + 0.4 * maxf(0.0, -p.sl) * p.mv, w)
			p.er = lerpf(p.er, 0.55 + 0.4 * maxf(0.0, p.sl) * p.mv, w)
			p.hip_roll += 0.14 * p.sl * p.mv * w
			p.twist = lerpf(p.twist, 0.12 * p.sl * p.mv, w)
			p.head_x += 0.12 * w
			p.hip_y = lerpf(p.hip_y, 0.0, w)
			p.ground = maxf(p.ground, w)
			p.ground_y = 0.17
		"dead":
			# face down among the bodies: one arm up by the head, the other at its side
			p.lean = lerpf(p.lean, 1.5, w)
			p.hunch = lerpf(p.hunch, 0.02, w)
			p.tilt = lerpf(p.tilt, 0.06, w)
			p.th_l = lerpf(p.th_l, -1.44, w)
			p.th_r = lerpf(p.th_r, -1.2, w)
			p.kn_l = lerpf(p.kn_l, -0.08, w)
			p.kn_r = lerpf(p.kn_r, -0.55, w)
			p.al = p.al.lerp(Vector3(2.85, 0, -0.55), w)
			p.ar = p.ar.lerp(Vector3(0.3, 0, 0.42), w)
			p.el = lerpf(p.el, 0.7, w)
			p.er = lerpf(p.er, 0.15, w)
			p.head_x -= 0.86 * w
			p.head_z = lerpf(p.head_z, 0.5, w)
			p.jaw = lerpf(p.jaw, 0.12, w)
			p.hip_roll = lerpf(p.hip_roll, 0.0, w)
			p.twist = lerpf(p.twist, 0.0, w)
			p.hip_y = lerpf(p.hip_y, 0.0, w)
			p.look = minf(p.look, 1.0 - w)
			p.ground = maxf(p.ground, w)
			p.ground_y = 0.15
		"rise":
			# pushing itself up: hands planted, one knee under it
			p.lean = lerpf(p.lean, 0.85, w)
			p.hunch = lerpf(p.hunch, 0.35, w)
			p.th_l = lerpf(p.th_l, 1.3, w)
			p.kn_l = lerpf(p.kn_l, -1.55, w)
			p.th_r = lerpf(p.th_r, 0.05, w)
			p.kn_r = lerpf(p.kn_r, -1.6, w)
			p.al = p.al.lerp(Vector3(1.35, 0, -0.3), w)
			p.ar = p.ar.lerp(Vector3(1.3, 0, 0.3), w)
			p.el = lerpf(p.el, 0.25, w)
			p.er = lerpf(p.er, 0.3, w)
			p.head_x += 0.2 * w
		"feed":
			# on its knees over a carcass, both hands in it, the head tearing
			p.lean = lerpf(p.lean, 0.95, w)
			p.hunch = lerpf(p.hunch, 0.55, w)
			p.th_l = lerpf(p.th_l, 0.42, w)
			p.th_r = lerpf(p.th_r, 0.3, w)
			p.kn_l = lerpf(p.kn_l, -1.95, w)
			p.kn_r = lerpf(p.kn_r, -1.85, w)
			p.al = p.al.lerp(Vector3(1.0 + 0.22 * sin(p.t * 5.1 + p.seed), 0, -0.08), w)
			p.ar = p.ar.lerp(Vector3(1.1 + 0.22 * sin(p.t * 4.3 + p.seed + 1.0), 0, 0.1), w)
			p.el = lerpf(p.el, 0.5 + 0.3 * sin(p.t * 5.1 + p.seed + 0.6), w)
			p.er = lerpf(p.er, 0.45 + 0.3 * sin(p.t * 4.3 + p.seed + 1.7), w)
			p.head_x -= (0.55 + 0.16 * sin(p.t * 7.0 + p.seed)) * w
			p.head_z += 0.18 * sin(p.t * 3.1 + p.seed) * w
			p.jaw = lerpf(p.jaw, p.jaw_max * (0.35 + 0.45 * absf(sin(p.t * 6.0 + p.seed))), w)
			p.hip_roll = lerpf(p.hip_roll, 0.0, w)
			p.look = minf(p.look, 1.0 - 0.85 * w)
			p.arm_rate = 20.0
		"grab_wind":
			# the tell before a grab: both arms flung up and wide, the head drawn back, the jaw open
			p.al = p.al.lerp(Vector3(1.95 + p.bend * 0.7, 0, -0.62), w)
			p.ar = p.ar.lerp(Vector3(2.0 + p.bend * 0.7, 0, 0.58), w)
			p.el = lerpf(p.el, 0.4, w)
			p.er = lerpf(p.er, 0.45, w)
			p.lean -= 0.24 * w
			p.head_x += 0.38 * w
			p.jaw = lerpf(p.jaw, p.jaw_max, w)
			p.kn_l -= 0.3 * w
			p.kn_r -= 0.3 * w
			p.th_l += 0.14 * w
			p.th_r += 0.14 * w
			p.arm_rate = 20.0
		"grab":
			# it has hold: both hands clamped on, pulling itself in, the head working to bite
			var chew := maxf(0.0, sin(p.t * 5.5 + p.seed))
			p.al = p.al.lerp(Vector3(1.32 + p.bend * 0.75, 0, 0.2), w)
			p.ar = p.ar.lerp(Vector3(1.28 + p.bend * 0.75, 0, -0.18), w)
			p.el = lerpf(p.el, 0.95, w)
			p.er = lerpf(p.er, 0.9, w)
			p.lean += 0.26 * w
			p.head_x -= (0.1 + 0.22 * chew) * w
			p.head_z += 0.2 * sin(p.t * 2.7 + p.seed) * w
			p.jaw = lerpf(p.jaw, p.jaw_max * (0.45 + 0.55 * absf(sin(p.t * 5.5 + p.seed))), w)
			p.kn_l -= 0.2 * w
			p.kn_r -= 0.2 * w
			p.arm_rate = 24.0
		"pound":
			# hammering on something in front of it: the fists come down one after the other
			var pa := sin(p.t * 5.2 + p.seed)
			var up_l := maxf(0.0, pa)
			var up_r := maxf(0.0, -pa)
			p.al = p.al.lerp(Vector3(1.25 + 1.45 * up_l + p.bend * 0.5, 0, -0.22), w)
			p.ar = p.ar.lerp(Vector3(1.25 + 1.45 * up_r + p.bend * 0.5, 0, 0.22), w)
			p.el = lerpf(p.el, 0.5 + 0.7 * up_l, w)
			p.er = lerpf(p.er, 0.5 + 0.7 * up_r, w)
			p.lean += (0.22 - 0.16 * absf(pa)) * w
			p.twist += 0.16 * pa * w
			p.head_x -= 0.12 * w
			p.kn_l -= 0.22 * w
			p.kn_r -= 0.22 * w
			p.th_l += 0.12 * w
			p.th_r += 0.12 * w
			p.look = minf(p.look, 1.0 - 0.8 * w)
			p.arm_rate = 26.0
		"slump":
			# sat on the ground, legs out, folded over its gut, the chest heaving
			var wz := sin(p.t * 1.5 + p.seed)
			p.th_l = lerpf(p.th_l, 1.5, w)
			p.th_r = lerpf(p.th_r, 1.38, w)
			p.kn_l = lerpf(p.kn_l, -0.12, w)
			p.kn_r = lerpf(p.kn_r, -0.3, w)
			p.lean = lerpf(p.lean, 0.3 + 0.06 * wz, w)
			p.hunch = lerpf(p.hunch, 0.5 + 0.07 * wz, w)
			p.tilt = lerpf(p.tilt, 0.08, w)
			p.head_x -= (0.5 - 0.1 * wz) * w
			p.head_z += 0.2 * w
			p.al = p.al.lerp(Vector3(0.5, 0, -0.42), w)
			p.ar = p.ar.lerp(Vector3(0.42, 0, 0.46), w)
			p.el = lerpf(p.el, 0.25, w)
			p.er = lerpf(p.er, 0.3, w)
			p.jaw = lerpf(p.jaw, p.jaw_max * (0.35 + 0.25 * maxf(0.0, wz)), w)
			p.hip_roll = lerpf(p.hip_roll, 0.0, w)
			p.twist = lerpf(p.twist, 0.0, w)
			p.look = minf(p.look, 1.0 - 0.9 * w)
		"vomit":
			# doubled forward, hands to the gut, the head thrust out and the jaw unhinged
			p.lean += 0.52 * w
			p.hunch += 0.3 * w
			p.head_x += 0.34 * w
			p.jaw = lerpf(p.jaw, p.jaw_max, w)
			p.al = p.al.lerp(Vector3(0.75, 0, 0.42), w)
			p.ar = p.ar.lerp(Vector3(0.75, 0, -0.42), w)
			p.el = lerpf(p.el, 1.35, w)
			p.er = lerpf(p.er, 1.35, w)
			p.kn_l -= 0.3 * w
			p.kn_r -= 0.3 * w
			p.th_l += 0.16 * w
			p.th_r += 0.16 * w
		"forearm":
			# the left forearm held across the face like a bar, the head tucked down behind it
			p.al = p.al.lerp(Vector3(1.3 + p.bend * 0.6, 0, 1.0), w)
			p.el = lerpf(p.el, 2.0, w)
			p.head_x -= 0.3 * w
			p.lean += 0.14 * w
			p.hunch += 0.1 * w
		"inhale":
			# drawing a breath to scream: leaning back, chest swelling, shoulders rising, mouth wide
			p.lean -= 0.28 * w
			p.hunch -= 0.3 * w
			p.head_x += (0.3 + 0.03 * sin(p.t * 31.0)) * w
			p.jaw = lerpf(p.jaw, p.jaw_max * 0.8, w)
			p.al = p.al.lerp(Vector3(-0.25 + p.hang * 0.4, 0, -0.5), w)
			p.el = lerpf(p.el, 0.55, w)
		"bite":
			# the head drives in and the jaw shuts
			p.head_x -= 0.5 * w
			p.lean += 0.18 * w
			p.jaw = lerpf(p.jaw, 0.04, w)
		"stunned":
			# reeling on its feet: head lolling, arms dead, knees going
			p.lean = lerpf(p.lean, -0.06 + 0.14 * sin(p.t * 2.1 + p.seed), w)
			p.tilt += 0.2 * sin(p.t * 1.7 + p.seed) * w
			p.head_x -= 0.45 * w
			p.head_z += 0.38 * sin(p.t * 1.3 + p.seed) * w
			p.al = p.al.lerp(Vector3(p.hang + 0.05, 0, -0.16), w)
			p.ar = p.ar.lerp(Vector3(p.hang + 0.02, 0, 0.14), w)
			p.el = lerpf(p.el, 0.15, w)
			p.er = lerpf(p.er, 0.2, w)
			p.th_l += 0.26 * w
			p.th_r += 0.2 * w
			p.kn_l -= 0.52 * w
			p.kn_r -= 0.44 * w
			p.hip_roll += 0.08 * sin(p.t * 1.9 + p.seed) * w
			p.jaw = lerpf(p.jaw, p.jaw_max * 0.5, w)
			p.look = minf(p.look, 1.0 - w)
		"stumble":
			# pitched forward off balance, arms thrown out to catch itself
			p.lean += 0.55 * w
			p.th_l += 0.5 * w
			p.kn_l -= 0.6 * w
			p.th_r -= 0.2 * w
			p.al = p.al.lerp(Vector3(1.0 + p.bend * 0.5, 0, -0.6), w)
			p.ar = p.ar.lerp(Vector3(0.8 + p.bend * 0.5, 0, 0.62), w)
			p.el = lerpf(p.el, 0.5, w)
			p.er = lerpf(p.er, 0.4, w)
			p.head_x += 0.15 * w
		"crouch":
			# crouch-walk: hips low over bent knees, trunk forward (the gait carries on underneath)
			p.th_l += 0.78 * w
			p.th_r += 0.78 * w
			p.kn_l -= 1.32 * w
			p.kn_r -= 1.32 * w
			p.lean += 0.34 * w
			p.hunch += 0.14 * w
		"lean_l", "lean_r":
			# shoulders out past the edge of cover, hips left behind it
			var sd := 1.0 if pose_name == "lean_l" else -1.0
			p.tilt += 0.42 * sd * w
			p.hip_roll -= 0.12 * sd * w
			p.head_z -= 0.16 * sd * w
			p.twist += 0.14 * sd * w
		"peek":
			# up from a crouch just far enough to see over
			p.th_l += 0.42 * w
			p.th_r += 0.42 * w
			p.kn_l -= 0.72 * w
			p.kn_r -= 0.72 * w
			p.lean += 0.28 * w
			p.hunch += 0.1 * w
			p.head_x += 0.22 * w
		"howl":
			# head thrown right back, chest out, arms down and open
			p.lean -= 0.3 * w
			p.hunch -= 0.36 * w
			p.head_x += 0.85 * w
			p.jaw = lerpf(p.jaw, p.jaw_max, w)
			p.al = p.al.lerp(Vector3(-0.3 + p.hang * 0.3, 0, -0.38), w)
			p.ar = p.ar.lerp(Vector3(-0.3 + p.hang * 0.3, 0, 0.38), w)
			p.el = lerpf(p.el, 0.42, w)
			p.er = lerpf(p.er, 0.42, w)
			p.look = minf(p.look, 1.0 - 0.8 * w)
		"roar":
			# squared up: arms wide and flexed, head thrust forward, shaking with it
			p.lean += 0.2 * w
			p.hunch -= 0.2 * w
			p.al = p.al.lerp(Vector3(0.5 + p.bend * 0.6, 0, -0.92), w)
			p.ar = p.ar.lerp(Vector3(0.5 + p.bend * 0.6, 0, 0.92), w)
			p.el = lerpf(p.el, 1.1, w)
			p.er = lerpf(p.er, 1.1, w)
			p.head_x += (0.16 + 0.04 * sin(p.t * 38.0)) * w
			p.jaw = lerpf(p.jaw, p.jaw_max, w)
			p.th_l += 0.2 * w
			p.th_r += 0.2 * w
			p.kn_l -= 0.42 * w
			p.kn_r -= 0.42 * w
		"charge":
			# head down, one shoulder leading, arms tucked and pumping
			p.lean += 0.62 * w
			p.hunch += 0.25 * w
			p.head_x -= 0.9 * w
			p.al = p.al.lerp(Vector3(0.6 - 0.5 * p.sl + p.bend * 0.5, 0, -0.2), w)
			p.ar = p.ar.lerp(Vector3(0.95 + 0.5 * p.sl + p.bend * 0.5, 0, 0.1), w)
			p.el = lerpf(p.el, 1.5, w)
			p.er = lerpf(p.er, 1.3, w)
			p.twist += 0.18 * w
			p.arm_rate = 22.0
		"taunt":
			# one hand out, beckoning; the other loose and wide
			p.ar = p.ar.lerp(Vector3(1.45 + p.bend * 0.7 + 0.12 * sin(p.t * 6.0), 0, 0.3), w)
			p.er = lerpf(p.er, 1.15 + 0.55 * sin(p.t * 6.0), w)
			p.al = p.al.lerp(Vector3(0.3 + p.hang, 0, -0.55), w)
			p.el = lerpf(p.el, 0.3, w)
			p.lean -= 0.1 * w
			p.head_z += 0.22 * w
			p.head_x += 0.1 * w
			p.arm_rate = 20.0
		"sniff":
			# nose up and working, the head swinging slowly side to side
			p.head_x += (0.3 + 0.07 * sin(p.t * 9.0)) * w
			p.head_y += 0.5 * sin(p.t * 1.6 + p.seed) * w
			p.lean += 0.12 * w
			p.hunch -= 0.1 * w
			p.jaw = lerpf(p.jaw, 0.06, w)
			p.look = minf(p.look, 1.0 - 0.7 * w)
		"listen":
			# dead still, the head cocked to one side
			p.head_z += 0.42 * w
			p.head_y += 0.3 * w
			p.head_x += 0.08 * w
			p.jaw = lerpf(p.jaw, 0.1, w)
		"limp":
			# favouring the right leg: it barely lifts, the body drops onto it, a hand to the thigh
			p.th_r = lerpf(p.th_r, p.th_r * 0.4, w)
			p.kn_r = lerpf(p.kn_r, p.kn_r * 0.3 - 0.1, w)
			p.hip_y -= 0.05 * w * p.mv * maxf(0.0, p.sl)
			p.hip_roll -= 0.08 * w * p.mv * maxf(0.0, p.sl)
			p.tilt -= 0.09 * w
			p.lean += 0.08 * w
			p.ar = p.ar.lerp(Vector3(0.36 + p.hang, 0, -0.08), w)
			p.er = lerpf(p.er, 0.5, w)
		"coil":
			# gathered to spring: hips right down, trunk forward, arms drawn back, the head low and out
			p.th_l += 1.05 * w
			p.th_r += 0.95 * w
			p.kn_l -= 1.7 * w
			p.kn_r -= 1.6 * w
			p.lean += 0.55 * w
			p.hunch += 0.2 * w
			p.head_x += 0.45 * w
			p.al = p.al.lerp(Vector3(-0.7, 0, -0.45), w)
			p.ar = p.ar.lerp(Vector3(-0.7, 0, 0.45), w)
			p.el = lerpf(p.el, 0.9, w)
			p.er = lerpf(p.er, 0.9, w)
			p.jaw = lerpf(p.jaw, p.jaw_max * 0.7, w)
		"cloak":
			# dead still and bolt upright, the arms folded across the chest, the chin down
			p.lean = lerpf(p.lean, -0.02, w)
			p.hunch = lerpf(p.hunch, 0.04, w)
			p.al = p.al.lerp(Vector3(0.95, 0, 0.62), w)
			p.ar = p.ar.lerp(Vector3(0.95, 0, -0.62), w)
			p.el = lerpf(p.el, 1.9, w)
			p.er = lerpf(p.er, 1.9, w)
			p.head_x -= 0.2 * w
			p.jaw = lerpf(p.jaw, 0.0, w)
		"shield":
			# a forearm up across the face
			p.al = p.al.lerp(Vector3(1.9 + p.bend * 0.6, 0, 0.55), w)
			p.el = lerpf(p.el, 1.7, w)
			p.head_x -= 0.15 * w
			p.lean += 0.1 * w
		"panic":
			# both hands up
			p.al = p.al.lerp(Vector3(2.7 + p.bend * 0.5, 0, -0.5), w)
			p.ar = p.ar.lerp(Vector3(2.7 + p.bend * 0.5, 0, 0.5), w)
			p.el = lerpf(p.el, 0.5, w)
			p.er = lerpf(p.er, 0.5, w)
			p.lean -= 0.15 * w
			p.head_x += 0.1 * w
		"point":
			# one arm levelled at what it has seen
			p.ar = p.ar.lerp(Vector3(1.55 + p.bend * 0.85, 0, 0.04), w)
			p.er = lerpf(p.er, 0.05, w)
			p.lean -= 0.06 * w
			p.jaw = lerpf(p.jaw, p.jaw_max, w)
		# ---- raiders (BrainRaider.gd) ----
		"reload":
			# the rifle dropped to the chest, the off hand working a magazine, eyes down on it
			p.ar = p.ar.lerp(Vector3(0.75 + p.bend, 0, -0.1), w)
			p.er = lerpf(p.er, 1.5, w)
			p.al = p.al.lerp(Vector3(0.9 + p.bend + 0.14 * sin(p.t * 9.0), 0, 0.2), w)
			p.el = lerpf(p.el, 1.7 + 0.2 * sin(p.t * 9.0), w)
			p.head_x -= 0.32 * w
			p.look = minf(p.look, 1.0 - 0.8 * w)
			p.arm_rate = 20.0
		"throw":
			# the bottle cocked back behind the head, the other arm out along the line of the throw
			p.ar = p.ar.lerp(Vector3(2.9 + p.bend * 0.5, 0, 0.5), w)
			p.er = lerpf(p.er, 1.3, w)
			p.al = p.al.lerp(Vector3(1.35 + p.bend, 0, -0.15), w)
			p.el = lerpf(p.el, 0.2, w)
			p.lean -= 0.2 * w
			p.twist += 0.35 * w
			p.arm_rate = 20.0
		"stim":
			# one hand jabbing a needle into the neck, head wrenched over, the other arm hanging
			p.al = p.al.lerp(Vector3(2.0 + p.bend * 0.5, 0, 0.35), w)
			p.el = lerpf(p.el, 2.2, w)
			p.ar = p.ar.lerp(Vector3(0.3 + p.hang, 0, 0.1), w)
			p.er = lerpf(p.er, 0.4, w)
			p.head_z -= 0.28 * w
			p.head_x -= 0.15 * w
			p.look = minf(p.look, 1.0 - w)
		"carve":
			# hunched over both hands, whittling at something
			p.al = p.al.lerp(Vector3(0.85 + p.bend + 0.06 * sin(p.t * 7.0), 0, 0.2), w)
			p.ar = p.ar.lerp(Vector3(0.9 + p.bend - 0.1 * sin(p.t * 7.0), 0, -0.2), w)
			p.el = lerpf(p.el, 1.45, w)
			p.er = lerpf(p.er, 1.5 + 0.22 * sin(p.t * 7.0), w)
			p.head_x -= 0.45 * w
			p.hunch += 0.2 * w
			p.look = minf(p.look, 1.0 - w)
		"warm":
			# both hands held out low over a fire
			p.al = p.al.lerp(Vector3(1.05 + p.bend + 0.04 * sin(p.t * 1.3), 0, 0.06), w)
			p.ar = p.ar.lerp(Vector3(1.0 + p.bend - 0.04 * sin(p.t * 1.1), 0, -0.06), w)
			p.el = lerpf(p.el, 0.5, w)
			p.er = lerpf(p.er, 0.55, w)
			p.hunch += 0.1 * w
			p.head_x -= 0.18 * w
			p.look = minf(p.look, 1.0 - 0.8 * w)
		"overhead":
			# both arms right up, back arched, knees tucked: the top of a leap, about to come down
			p.ar = p.ar.lerp(Vector3(2.95 + p.bend * 0.5, 0, 0.2), w)
			p.al = p.al.lerp(Vector3(2.8 + p.bend * 0.5, 0, -0.1), w)
			p.er = lerpf(p.er, 0.9, w)
			p.el = lerpf(p.el, 0.9, w)
			p.lean -= 0.25 * w
			p.head_x += 0.15 * w
			p.th_l += 0.5 * w
			p.th_r += 0.3 * w
			p.kn_l -= 0.9 * w
			p.kn_r -= 0.6 * w
			p.arm_rate = 24.0
		"fuse":
			# bent over the vest, both hands at the chest striking the fuse
			p.al = p.al.lerp(Vector3(1.25 + p.bend, 0, 0.4), w)
			p.ar = p.ar.lerp(Vector3(1.2 + p.bend, 0, -0.38), w)
			p.el = lerpf(p.el, 1.9, w)
			p.er = lerpf(p.er, 1.95 + 0.25 * sin(p.t * 18.0), w)
			p.head_x -= 0.5 * w
			p.hunch += 0.25 * w
			p.look = minf(p.look, 1.0 - w)
		"groan":
			# the head rolls back and the jaw drops: a walker calling
			p.head_x += 0.42 * w
			p.head_z += 0.12 * sin(p.t * 2.2 + p.seed) * w
			p.hunch -= 0.14 * w
			p.jaw = lerpf(p.jaw, p.jaw_max * (0.85 + 0.15 * sin(p.t * 9.0)), w)
			p.al = p.al.lerp(Vector3(0.25 + p.hang, 0, -0.2), w * 0.6)
			p.ar = p.ar.lerp(Vector3(0.25 + p.hang, 0, 0.2), w * 0.6)

static func pose_quad(pose_name: String, w: float, p: PoseVars) -> void:
	match pose_name:
		"charge":
			# head right down, shoulders driving
			p.q_head_x -= 0.6 * w
			p.q_body_x += 0.07 * w
		"graze":
			p.q_head_x -= 1.15 * w
		"bolt":
			# neck stretched, body flat out
			p.q_head_x += 0.28 * w
			p.q_body_x -= 0.05 * w
		"alert":
			# head high and still
			p.q_head_x += 0.4 * w
			p.q_head_y = lerpf(p.q_head_y, 0.0, w)
		"paw":
			# head low, a forefoot raking the ground
			p.q_head_x -= 0.32 * w
			p.q_fore += 0.55 * maxf(0.0, sin(p.t * 7.0)) * w
		"root":
			# snout in the dirt, working from side to side
			p.q_head_x -= (0.62 + 0.1 * sin(p.t * 5.5 + p.seed)) * w
			p.q_head_y += 0.3 * sin(p.t * 1.9 + p.seed) * w
			p.q_body_x += 0.05 * w
		"scan":
			# the watcher: head high, turning slowly from one side to the other
			p.q_head_x += 0.42 * w
			p.q_head_y = lerpf(p.q_head_y, 0.75 * sin(p.t * 0.55 + p.seed), w)
		"bound":
			# the body rocks through each spring
			p.q_body_x += 0.16 * sin(p.t * 10.5) * w
			p.q_head_x += 0.12 * w
		"snort":
			# the head tossed up
			p.q_head_x += 0.6 * w
			p.q_body_x -= 0.06 * w
		"stunned":
			# head hanging and swaying, the body rocking on splayed legs
			p.q_head_x -= 0.5 * w
			p.q_head_y = lerpf(p.q_head_y, 0.5 * sin(p.t * 2.3 + p.seed), w)
			p.q_body_x += 0.05 * sin(p.t * 3.1) * w
