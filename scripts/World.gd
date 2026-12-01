extends Node3D
# The wasteland. Builds terrain, roads and every point of interest (Haven, Downtown +
# the Galleria mall, Camp Halberd + Black Site, Pinewood & the lake, Scrapjaw Yard,
# the gas station), then runs day/night lighting, temperature, zones, discovery,
# graves & revenants, vehicles, fishing, campfires and navmesh baking.

class_name World

static var nav_ready := false

const HALF := 340.0
const HAVEN := Vector3(0, 0, 165)
const PLAZA := Vector3(0, 0, -70)
const PLAZA_RECT := Rect2(-40, -110, 80, 80)        # x, z, w, d (surface slab over the mall)
const MALL_RECT := Rect2(-60, -120, 120, 80)
const MALL_Y := -12.0
const MILITARY := Vector3(215, 0, -215)
const LAB_Y := -14.0
const RAIDERS := Vector3(235, 0, 105)
const FOREST := Vector3(-205, 0, -10)
const LAKE := Vector3(-245, 0, 120)
const LAKE_R := 36.0
const WATER_Y := -1.1
const GAS := Vector3(110, 0, 182)
const ZONE_LEVEL := {"haven": 1, "wild": 3, "forest": 4, "downtown": 5, "mall": 7, "sublevel": 9, "raider": 7, "military": 10, "lab": 12}

# the Ash River: comes out of the western mountains, feeds Silver Lake, runs along
# downtown's riverfront and cuts a gorge through the eastern range
const RIVER := [
	Vector2(-350, 170), Vector2(-300, 148), Vector2(-268, 130), Vector2(-245, 120), Vector2(-212, 108),
	Vector2(-170, 90), Vector2(-110, 81), Vector2(-50, 78), Vector2(0, 76), Vector2(60, 73),
	Vector2(120, 64), Vector2(175, 52), Vector2(240, 32), Vector2(300, 18), Vector2(350, 12),
]
const RIVER_BED := -3.6
# rolling hills (x, z, radius, height)
const HILLS := [
	[-250.0, -150.0, 62.0, 30.0], [-200.0, 205.0, 55.0, 24.0], [205.0, -75.0, 55.0, 26.0],
	[125.0, 250.0, 50.0, 18.0], [-120.0, -275.0, 60.0, 34.0], [60.0, -285.0, 55.0, 30.0],
]
# lone flat-topped buttes standing out in front of the mesa wall (x, z, radius, height)
const BUTTES := [
	[-150.0, 266.0, 15.0, 30.0], [172.0, 262.0, 13.0, 26.0], [276.0, -12.0, 15.0, 34.0], [-274.0, 42.0, 13.0, 27.0],
	[-262.0, -236.0, 18.0, 38.0], [-22.0, -272.0, 15.0, 30.0], [278.0, -108.0, 14.0, 28.0], [122.0, -266.0, 13.0, 26.0],
]

# road polylines (x, z)
const ROADS := [
	[Vector2(0, 132), Vector2(0, 40)],
	[Vector2(37, 165), Vector2(110, 165), Vector2(205, 112)],
	[Vector2(-37, 165), Vector2(-120, 125), Vector2(-185, 45)],
	[Vector2(118, -60), Vector2(190, -150), Vector2(178, -205)],
]

var b: WorldBuilder
var player: Player = null
var hud: GameHUD = null
var director: Director = null
var sun: DirectionalLight3D
var env: Environment
var sky_mat: ShaderMaterial
var atmo: Atmosphere
var pois: Array = []
var _covered_t := 0.0
var _covered := false
var _poi_t := 0.0
var bobber: MeshInstance3D = null
var _nav_pending := 0
var _flicker: Array = []
var _flick_t := 0.0
var _built := false
var zone_name := ""
var home := false         # the survivor is inside Haven's walls (the safe zone reaches further out)
var spots := {}           # named places a Journey step can point at: "dock", "lakeshore"
var ladders: Array = []   # [AABB, kind] - kind 1 ladder, 2 vent shaft (crawl)
# Building residents only exist while the player is near: spawned inside LAZY_IN,
# put back to sleep beyond LAZY_OUT (unless chasing). The dead stay dead.
const LAZY_IN := 34.0      # horizontal metres
const LAZY_OUT := 52.0
const LAZY_DY := 9.0       # about two floors up or down
var lazy: Array = []      # {kind, pos, level, opts, mon, dead}
var _lazy_t := 0.0

func _ready() -> void:
	add_to_group("world_root")
	nav_ready = false
	Monster.corpses.clear()

# Builds in steps so the loading screen can animate. Await this.
func build(progress: Callable) -> void:
	b = WorldBuilder.new(self)
	Wasteland.tufts.clear()
	_environment()
	atmo = Atmosphere.new()
	add_child(atmo)
	atmo.setup(self)
	await _step(progress, 0.08)
	_terrain()
	_river()
	await _step(progress, 0.22)
	_roads()
	PoiHaven.build(self, b)
	await _step(progress, 0.32)
	PoiDowntown.build(self, b)
	await _step(progress, 0.52)
	PoiMilitary.build(self, b)
	await _step(progress, 0.62)
	PoiWilds.build(self, b)
	await _step(progress, 0.68)
	Wasteland.build(self, b, atmo)
	await _step(progress, 0.74)
	b.commit()
	await _step(progress, 0.8)
	_spawn_graves()
	_spawn_vehicles()
	_build_player()
	director = Director.new()
	director.world = self
	add_child(director)
	await _step(progress, 0.88)
	_bake_nav()
	_built = true
	update_lighting(0.0)

func _step(progress: Callable, v: float) -> void:
	if progress.is_valid():
		progress.call(v)
	await get_tree().process_frame

# ================= terrain =================
func road_dist(x: float, z: float) -> float:
	var best := 9999.0
	var p := Vector2(x, z)
	for r in ROADS:
		for i in range(r.size() - 1):
			var a: Vector2 = r[i]
			var c: Vector2 = r[i + 1]
			var ab := c - a
			var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
			best = minf(best, p.distance_to(a + ab * t))
	return best

func river_dist(x: float, z: float) -> float:
	var best := 9999.0
	var p := Vector2(x, z)
	for i in range(RIVER.size() - 1):
		var a: Vector2 = RIVER[i]
		var c: Vector2 = RIVER[i + 1]
		var ab := c - a
		var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best

static func _smooth(e0: float, e1: float, x: float) -> float:
	var t := clampf((x - e0) / (e1 - e0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

func height(x: float, z: float) -> float:
	var h := sin(x * 0.021) * cos(z * 0.017) * 4.4 + sin(x * 0.047 + 1.3) * sin(z * 0.039) * 2.0 + sin(x * 0.11) * cos(z * 0.13) * 0.45
	var fd := Vector2(x - FOREST.x, z - FOREST.z).length()
	h += clampf(1.0 - fd / 170.0, 0.0, 1.0) * sin(x * 0.035 + 0.7) * cos(z * 0.03) * 5.5
	# foothills, then eroded mesa country walling in the valley: stepped caprock benches
	# with steep scarps, long flat-topped ridgelines and a few lone buttes standing out
	# in front, all broad enough (tens of metres) that the 4 m terrain grid holds them
	var edge := maxf(absf(x), absf(z))
	var crag := sin(x * 0.083 + z * 0.041) * cos(z * 0.077 - x * 0.033)
	var ridge := 0.5 + 0.5 * sin(x * 0.017 + cos(z * 0.013) * 1.7) * cos(z * 0.015 - sin(x * 0.011) * 1.3)
	h += _smooth(236.0, 296.0, edge) * (5.0 + ridge * 7.0 + crag * 1.2)
	if edge > 256.0:
		var rim := _smooth(256.0, 336.0, edge)
		var m1 := 0.5 + 0.5 * sin(x * 0.0131 + sin(z * 0.0093) * 2.1) * cos(z * 0.0117 - sin(x * 0.0081) * 1.7)
		var m2 := 0.5 + 0.5 * sin(x * 0.029 + z * 0.017 + 1.3) * cos(z * 0.031 - x * 0.011)
		var mass := clampf(m1 * 0.55 + m2 * 0.35 + rim * 0.75 - 0.42 + crag * 0.025, 0.0, 1.0)
		# terrace: flat benches, the scarp between them takes the last third of each step
		var st := mass * 3.0
		var fl := floorf(st)
		var terr := (fl + _smooth(0.8, 0.95, st - fl)) / 3.0
		h += rim * (terr * 60.0 + rim * 7.0) + rim * crag * 1.5
	for bt in BUTTES:
		var bd := Vector2(x - bt[0], z - bt[1]).length()
		var br: float = bt[2]
		if bd < br + 24.0:
			var bh: float = bt[3]
			h += bh * (0.78 * (1.0 - _smooth(br, br + 6.0, bd + crag * 1.5)) + 0.22 * (1.0 - _smooth(br, br + 24.0, bd)))
	for hl in HILLS:
		var hd := Vector2(x - hl[0], z - hl[1]).length()
		if hd < hl[2]:
			h += hl[3] * (0.5 + 0.5 * cos(PI * hd / hl[2])) * (0.85 + crag * 0.15)
	var flat := 0.0
	flat = maxf(flat, 1.0 - _smooth(55.0, 85.0, Vector2(x - HAVEN.x, z - HAVEN.z).length()))
	var dx := maxf(0.0, maxf(-150.0 - x, x - 150.0))
	var dz := maxf(0.0, maxf(-225.0 - z, z - 50.0))
	flat = maxf(flat, 1.0 - _smooth(0.0, 35.0, Vector2(dx, dz).length()))
	flat = maxf(flat, 1.0 - _smooth(80.0, 110.0, Vector2(x - MILITARY.x, z - MILITARY.z).length()))
	flat = maxf(flat, 1.0 - _smooth(50.0, 75.0, Vector2(x - RAIDERS.x, z - RAIDERS.z).length()))
	flat = maxf(flat, 1.0 - _smooth(28.0, 50.0, Vector2(x - GAS.x, z - GAS.z).length()))
	flat = maxf(flat, 1.0 - _smooth(7.0, 22.0, road_dist(x, z)))
	h = lerpf(h, 0.0, flat)
	var ld := Vector2(x - LAKE.x, z - LAKE.z).length()
	if ld < LAKE_R + 16.0:
		h = lerpf(h, -3.2, 1.0 - _smooth(LAKE_R - 8.0, LAKE_R + 16.0, ld))
	var rd := river_dist(x, z)
	if rd < 17.0:
		h = lerpf(h, RIVER_BED, 1.0 - _smooth(4.5, 17.0, rd))
	return h

# Height of the rendered terrain mesh at a point (the analytic height() only matches
# it at the 4 m grid vertices). Use this to sit small dressing exactly on the ground.
var _hmap := PackedFloat32Array()
var _hn := 0
func ground_y(x: float, z: float) -> float:
	if _hn == 0:
		return height(x, z)
	var fx := clampf((x + HALF) / 4.0, 0.0, float(_hn) - 0.001)
	var fz := clampf((z + HALF) / 4.0, 0.0, float(_hn) - 0.001)
	var xi := int(fx)
	var zi := int(fz)
	var tx := fx - xi
	var tz := fz - zi
	var w1 := _hn + 1
	var h00 := _hmap[zi * w1 + xi]
	var h10 := _hmap[zi * w1 + xi + 1]
	var h01 := _hmap[(zi + 1) * w1 + xi]
	var h11 := _hmap[(zi + 1) * w1 + xi + 1]
	# each cell is split along the (0,0)-(1,1) diagonal
	if tx > tz:
		return h00 + (h10 - h00) * tx + (h11 - h10) * tz
	return h00 + (h11 - h01) * tx + (h01 - h00) * tz

func _forest_w(x: float, z: float) -> float:
	var fd := Vector2(x - FOREST.x, z - FOREST.z).length()
	var lk := clampf(1.0 - (Vector2(x - LAKE.x, z - LAKE.z).length() - LAKE_R - 10.0) / 45.0, 0.0, 1.0)
	return maxf(clampf(1.0 - (fd - 120.0) / 80.0, 0.0, 1.0), lk)

# Terrain cells cut out where something is built below ground level (plaza slab over
# the mall, the bunker stairwell). A cell is cut only if it lies fully inside a hole.
const HOLES := [Rect2(-40, -110, 80, 80), Rect2(200, -200, 8, 12)]
func _cell_cut(cx: float, cz: float, half_cell: float) -> bool:
	var cell := Rect2(cx - half_cell, cz - half_cell, half_cell * 2.0, half_cell * 2.0)
	for h in HOLES:
		if (h as Rect2).encloses(cell):
			return true
	return false

func _terrain() -> void:
	var cell := 4.0
	var n := int(HALF * 2.0 / cell)
	var hmap := PackedFloat32Array()
	hmap.resize((n + 1) * (n + 1))
	for zi in n + 1:
		for xi in n + 1:
			hmap[zi * (n + 1) + xi] = height(-HALF + xi * cell, -HALF + zi * cell)
	Shaders.set_terrain(hmap, n, HALF)
	_hmap = hmap
	_hn = n
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group("terrain")
	body.add_to_group("navsrc")
	add_child(body)
	var mat := _terrain_material()
	var chunks := 5
	var per := n / chunks
	for cz in chunks:
		for cx in chunks:
			var verts := PackedVector3Array()
			var norms := PackedVector3Array()
			var cols := PackedColorArray()
			var idx := PackedInt32Array()
			var faces := PackedVector3Array()
			var x0 := cx * per
			var z0 := cz * per
			var x1 := n if cx == chunks - 1 else x0 + per
			var z1 := n if cz == chunks - 1 else z0 + per
			var w := x1 - x0 + 1
			for zi in range(z0, z1 + 1):
				for xi in range(x0, x1 + 1):
					var wx := -HALF + xi * cell
					var wz := -HALF + zi * cell
					var hh: float = hmap[zi * (n + 1) + xi]
					verts.append(Vector3(wx, hh, wz))
					var hl: float = hmap[zi * (n + 1) + maxi(0, xi - 1)]
					var hr: float = hmap[zi * (n + 1) + mini(n, xi + 1)]
					var hd: float = hmap[maxi(0, zi - 1) * (n + 1) + xi]
					var hu: float = hmap[mini(n, zi + 1) * (n + 1) + xi]
					norms.append(Vector3(hl - hr, 2.0 * cell, hd - hu).normalized())
					var fw := _forest_w(wx, wz)
					var road := 1.0 - _smooth(5.0, 12.0, road_dist(wx, wz))
					cols.append(Color(fw, 1.0 - road * 0.35, road, 1.0))
			for zi in range(z1 - z0):
				for xi in range(x1 - x0):
					var cxw := -HALF + (x0 + xi + 0.5) * cell
					var czw := -HALF + (z0 + zi + 0.5) * cell
					if _cell_cut(cxw, czw, cell * 0.5):
						continue
					var a := zi * w + xi
					idx.append(a); idx.append(a + 1); idx.append(a + w + 1)
					idx.append(a); idx.append(a + w + 1); idx.append(a + w)
					faces.append(verts[a]); faces.append(verts[a + 1]); faces.append(verts[a + w + 1])
					faces.append(verts[a]); faces.append(verts[a + w + 1]); faces.append(verts[a + w])
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = verts
			arrays[Mesh.ARRAY_NORMAL] = norms
			arrays[Mesh.ARRAY_COLOR] = cols
			arrays[Mesh.ARRAY_INDEX] = idx
			var am := ArrayMesh.new()
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			am.surface_set_material(0, mat)
			var mi := MeshInstance3D.new()
			mi.mesh = am
			add_child(mi)
			var cs := CollisionShape3D.new()
			var sh := ConcavePolygonShape3D.new()
			sh.set_faces(faces)
			cs.shape = sh
			body.add_child(cs)

func _terrain_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode diffuse_burley;
uniform sampler2D dust_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D weather_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D dust_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float water_y = -1.1;
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
vec3 tri(sampler2D t, vec3 p, vec3 w) {
	return texture(t, p.zy).rgb * w.x + texture(t, p.xz).rgb * w.y + texture(t, p.xy).rgb * w.z;
}
vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}
// distance to the nearest edge of a jittered cell grid: dried-mud crack lines
float crack_edge(vec2 p) {
	vec2 n = floor(p);
	vec2 f = fract(p);
	vec2 mr = vec2(0.0);
	vec2 mg = vec2(0.0);
	float md = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 r = g + hash2(n + g) * 0.85 - f;
			float d = dot(r, r);
			if (d < md) { md = d; mr = r; mg = g; }
		}
	}
	md = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = mg + vec2(float(i), float(j));
			vec2 r = g + hash2(n + g) * 0.85 - f;
			if (dot(mr - r, mr - r) > 0.00001) {
				md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
			}
		}
	}
	return md;
}
void fragment() {
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float far_k = smoothstep(45.0, 170.0, dist);
	vec2 uv = wpos.xz * 0.13;
	vec3 wx = texture(weather_tex, wpos.xz * 0.0031).rgb;
	vec3 wm = texture(weather_tex, wpos.xz * 0.019 + 0.3).rgb;
	vec3 wf = texture(weather_tex, wpos.xz * 0.21).rgb;
	float big = wx.r;
	float mid = wm.r;
	// break up tiling: two rotated scales up close, one huge soft sample far away
	vec2 uv2 = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8)) * uv * 0.61 + 0.37;
	float bl = smoothstep(0.35, 0.65, mid);
	vec3 d = mix(texture(dust_tex, uv).rgb, texture(dust_tex, uv2).rgb, bl);
	d = mix(d, texture(dust_tex, uv * 0.085).rgb, far_k * 0.75);
	vec3 g = mix(texture(grass_tex, uv * 0.7).rgb, texture(grass_tex, uv2 * 0.9).rgb, bl);
	g = mix(g, texture(grass_tex, uv * 0.075).rgb, far_k * 0.75);
	vec3 r = texture(road_tex, uv * 0.5).rgb;
	// bare ochre earth in the open, dead grass where the forest was and in drifts
	d *= vec3(0.74, 0.7, 0.64);
	float tuft = smoothstep(0.47, 0.76, wm.g * 0.55 + wx.g * 0.55);
	float f = smoothstep(0.15, 0.85, COLOR.r + (big - 0.5) * 0.5 + (mid - 0.5) * 0.25);
	f = max(f, tuft * 0.8);
	vec3 col = mix(d, g * 0.92, f);
	// stony ground: gravel beds and wash-outs where the topsoil blew away
	float grav = smoothstep(0.6, 0.82, texture(weather_tex, wpos.xz * 0.0105 + vec2(0.73, 0.11)).r * 0.75 + wf.b * 0.35) * (1.0 - f * 0.8);
	vec3 gr = texture(rock_tex, wpos.xz * 0.42).rgb * vec3(0.78, 0.76, 0.72);
	col = mix(col, gr, grav * 0.75);
	// damp, darker soil collecting in the hollows
	float damp = smoothstep(0.55, 0.8, (1.0 - wx.r) * 0.6 + wm.b * 0.5) * (1.0 - grav);
	col *= 1.0 - damp * 0.28;
	// scorched ground and pale ash drifts
	float burn = smoothstep(0.66, 0.86, texture(weather_tex, wpos.xz * 0.0057 + 0.61).r * 0.7 + wm.b * 0.35);
	col = mix(col, col * vec3(0.3, 0.29, 0.29), burn * 0.8);
	float ash = smoothstep(0.62, 0.85, texture(weather_tex, wpos.xz * 0.0083 + 0.17).g * 0.75 + wf.r * 0.3);
	col = mix(col, vec3(0.4, 0.39, 0.36), ash * 0.4 * (1.0 - f * 0.6));
	// old forest floor: dark humus and needle drifts in patches, so it is not one flat wash
	float hum = COLOR.r * smoothstep(0.22, 0.62, wm.r * 0.6 + wf.g * 0.5);
	col = mix(col, col * vec3(0.46, 0.4, 0.32), hum * 0.85);
	col = mix(col, vec3(0.3, 0.2, 0.12), COLOR.r * smoothstep(0.62, 0.8, wf.r * 0.7 + wm.g * 0.4) * 0.35);
	// dried mud pans on the open flats: pale plates split by dark cracks (near only)
	float pan = smoothstep(0.56, 0.7, texture(weather_tex, wpos.xz * 0.0071 + vec2(0.42, 0.19)).g * 0.8 + wf.r * 0.3) * (1.0 - f) * (1.0 - grav) * (1.0 - smoothstep(60.0, 85.0, dist));
	if (pan > 0.01) {
		float ce = crack_edge(wpos.xz * 0.62 + wm.rg * 1.5);
		float ce2 = crack_edge(wpos.xz * 1.9 + 3.1);
		float lines = 1.0 - smoothstep(0.015, 0.06, ce);
		float fine_l = (1.0 - smoothstep(0.01, 0.04, ce2)) * 0.5;
		col = mix(col, col * vec3(1.12, 1.08, 1.0) + vec3(0.03, 0.025, 0.015), pan * 0.6);
		col *= 1.0 - max(lines, fine_l) * pan * 0.62;
	}
	// fine grit up close so the ground never reads as one soft blur
	float grit = texture(weather_tex, wpos.xz * 0.93 + 0.21).b * 0.6 + texture(weather_tex, wpos.xz * 2.7 + 0.6).b * 0.4;
	col *= 1.0 + (grit - 0.5) * (0.42 + COLOR.r * 0.2) * (1.0 - far_k);
	// road bed with a ragged edge
	float road = smoothstep(0.3, 0.9, COLOR.b + (wm.b - 0.5) * 0.35 + (wf.b - 0.5) * 0.25);
	col = mix(col, r * 0.8, road);
	// slopes turn to rock (triplanar so cliffs don't smear)
	float slope = 1.0 - wnrm.y;
	float rk = smoothstep(0.2, 0.4, slope + (mid - 0.5) * 0.15);
	vec3 w = pow(abs(wnrm), vec3(4.0)); w /= (w.x + w.y + w.z);
	vec3 rp = wpos * 0.16;
	vec3 rock = mix(tri(rock_tex, rp, w), tri(rock_tex, rp * 0.13, w), far_k * 0.7);
	// strata bands on the cliffs
	float strata = texture(weather_tex, vec2(wpos.x * 0.004 + wpos.z * 0.003, wpos.y * 0.035)).g;
	rock *= mix(vec3(0.62, 0.56, 0.5), vec3(1.0, 0.94, 0.84), strata);
	// erosion gullies running straight down the fall line, scree fans at their feet
	vec2 contour = normalize(vec2(-wnrm.z, wnrm.x) + vec2(0.0001, 0.0));
	float hc = dot(wpos.xz, contour);
	float gul = texture(weather_tex, vec2(hc * 0.045, wpos.y * 0.0035 + 0.27)).g * 0.65 + texture(weather_tex, vec2(hc * 0.13 + 0.5, wpos.y * 0.009)).g * 0.35;
	float gk = smoothstep(0.5, 0.78, gul) * rk;
	rock *= 1.0 - gk * 0.42;
	rock = mix(rock, rock * vec3(1.08, 1.0, 0.9), smoothstep(0.35, 0.15, gul) * 0.5);
	// mesa scarps: warm sandstone in bands, streaked dark with desert varnish down the fall line
	rock *= mix(vec3(0.86, 0.74, 0.62), vec3(0.96, 0.84, 0.7), smoothstep(8.0, 70.0, wpos.y));
	rock *= 1.0 - smoothstep(0.45, 0.8, gul) * smoothstep(6.0, 30.0, wpos.y) * 0.3;
	col = mix(col, rock, rk);
	col *= 0.76 + big * 0.38 + (mid - 0.5) * 0.14;
	col *= 1.0 + (wf.b - 0.5) * 0.14;
	// wet mud where the ground dips to the waterline
	float wet = smoothstep(water_y + 1.5, water_y + 0.1, wpos.y + (mid - 0.5) * 0.6);
	col = mix(col, col * vec3(0.4, 0.38, 0.34), wet);
	ALBEDO = col;
	ROUGHNESS = mix(mix(mix(0.95, 0.93, f), 0.8, max(rk, road * 0.5)), 0.3, wet * 0.8);
	vec3 nd = mix(texture(dust_n, uv).rgb, texture(grass_n, uv * 0.7).rgb, f);
	vec3 nr = tri(rock_n, rp, w);
	NORMAL_MAP = mix(nd, nr, rk);
	NORMAL_MAP_DEPTH = mix(0.7, 1.7, rk) * (1.0 - far_k * 0.6);
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("dust_tex", Proc.tex("dust"))
	m.set_shader_parameter("grass_tex", Proc.tex("grass"))
	m.set_shader_parameter("road_tex", Proc.tex("asphalt"))
	m.set_shader_parameter("weather_tex", Shaders.weather_tex())
	m.set_shader_parameter("dust_n", Proc.normal_tex("dust"))
	m.set_shader_parameter("grass_n", Proc.normal_tex("grass"))
	m.set_shader_parameter("rock_tex", Proc.tex("rock"))
	m.set_shader_parameter("rock_n", Proc.normal_tex("rock"))
	m.set_shader_parameter("water_y", WATER_Y)
	return m

func _roads() -> void:
	var edge_white := Color(0.78, 0.77, 0.72)
	var lane_yellow := Color(0.78, 0.7, 0.44)
	for r in ROADS:
		for i in range(r.size() - 1):
			var a: Vector2 = r[i]
			var c: Vector2 = r[i + 1]
			var d := c - a
			var length := d.length()
			var steps := int(ceil(length / 12.0))
			var yaw := atan2(d.x, d.y)
			var along := Vector3(d.x, 0, d.y).normalized()
			var side := Vector3(along.z, 0, -along.x)
			# dressing has its own stream so wreck placement below never shifts
			var dr := RandomNumberGenerator.new()
			dr.seed = int(a.x * 31 + a.y * 17) + 99
			for s in steps:
				var t0 := float(s) / steps
				var t1 := float(s + 1) / steps
				var p0 := a + d * t0
				var p1 := a + d * t1
				var mid := (p0 + p1) * 0.5
				if river_dist(mid.x, mid.y) < 19.0:
					continue
				var y := height(mid.x, mid.y)
				var seg := p0.distance_to(p1)
				var o := Vector3(mid.x, y, mid.y)
				b.box(Vector3(10.0, 0.12, seg + 0.4), o + Vector3(0, 0.03, 0), "asphalt", Vector3(0, yaw, 0), false, Color(0.9, 0.9, 0.9))
				# faded centre dashes, some long gone
				if s % 2 == 0 and dr.randf() < 0.78:
					b.box(Vector3(0.18, 0.02, dr.randf_range(1.6, 3.0)), o + Vector3(0, 0.125, 0), "paint", Vector3(0, yaw, 0), false, lane_yellow)
				# broken edge lines
				for sx in [-1.0, 1.0]:
					if dr.randf() < 0.62:
						var ll := seg * dr.randf_range(0.35, 1.0)
						b.box(Vector3(0.14, 0.02, ll), o + side * (sx * 4.55) + along * dr.randf_range(-1.5, 1.5) + Vector3(0, 0.125, 0), "paint", Vector3(0, yaw, 0), false, edge_white)
					# the shoulder crumbling away
					if dr.randf() < 0.55:
						for k in dr.randi_range(1, 3):
							var cp: Vector3 = o + side * (float(sx) * dr.randf_range(4.9, 5.8)) + along * dr.randf_range(-seg * 0.5, seg * 0.5)
							b.box(Vector3(dr.randf_range(0.5, 1.6), 0.1, dr.randf_range(0.5, 1.8)), cp + Vector3(0, 0.03, 0), "asphalt", Vector3(dr.randf_range(-0.08, 0.08), dr.randf() * PI, dr.randf_range(-0.08, 0.08)), false, Color(0.8, 0.8, 0.8))
				# cracks, tar patches, potholes, drifted dirt
				for k in dr.randi_range(1, 3):
					var cp2 := o + side * dr.randf_range(-4.2, 4.2) + along * dr.randf_range(-seg * 0.5, seg * 0.5)
					var cy := yaw + dr.randf_range(-0.5, 0.5) + (PI * 0.5 if dr.randf() < 0.35 else 0.0)
					var cl := dr.randf_range(1.5, 5.0)
					b.box(Vector3(0.05, 0.02, cl), cp2 + Vector3(0, 0.105, 0), "rubber", Vector3(0, cy, 0), false, Color(0.05, 0.05, 0.05))
					if dr.randf() < 0.5:
						var br := Basis(Vector3.UP, cy) * Vector3(0, 0, cl * 0.5)
						b.box(Vector3(0.04, 0.02, cl * 0.5), cp2 + br + Basis(Vector3.UP, cy + 0.7) * Vector3(0, 0.105, cl * 0.25), "rubber", Vector3(0, cy + 0.7, 0), false, Color(0.05, 0.05, 0.05))
				if dr.randf() < 0.3:
					var tp := o + side * dr.randf_range(-3.2, 3.2) + along * dr.randf_range(-seg * 0.4, seg * 0.4)
					b.box(Vector3(dr.randf_range(1.2, 2.8), 0.02, dr.randf_range(1.5, 4.0)), tp + Vector3(0, 0.095, 0), "asphalt", Vector3(0, yaw + dr.randf_range(-0.06, 0.06), 0), false, Color(0.42, 0.42, 0.43))
				if dr.randf() < 0.22:
					var hp := o + side * dr.randf_range(-3.6, 3.6) + along * dr.randf_range(-seg * 0.4, seg * 0.4)
					var hr := dr.randf_range(0.45, 1.1)
					b.cyl(hr, 0.02, hp + Vector3(0, 0.135, 0), "dust", false, Color(0.34, 0.3, 0.25), 9)
					b.cyl(hr * 0.62, 0.02, hp + Vector3(dr.randf_range(-0.1, 0.1), 0.145, dr.randf_range(-0.1, 0.1)), "dust", false, Color(0.2, 0.18, 0.15), 8)
					for q in 4:
						var qa := dr.randf() * TAU
						b.box(Vector3(dr.randf_range(0.15, 0.4), 0.1, dr.randf_range(0.12, 0.3)), hp + Vector3(cos(qa) * hr * 1.05, 0.13, sin(qa) * hr * 1.05), "asphalt", Vector3(dr.randf_range(-0.4, 0.4), qa, dr.randf_range(-0.4, 0.4)), false, Color(0.75, 0.75, 0.75))
				if dr.randf() < 0.35:
					# sand blown across the lanes
					var sp := o + side * dr.randf_range(-4.0, 4.0)
					b.box(Vector3(dr.randf_range(2.5, 6.0), 0.02, dr.randf_range(1.0, 3.0)), sp + Vector3(0, 0.115, 0), "dust", Vector3(0, yaw + dr.randf_range(0.5, 1.2), 0), false, Color(0.62, 0.55, 0.44))
				if dr.randf() < 0.24:
					# an oil stain where something bled out its sump
					var op := o + side * dr.randf_range(-3.0, 3.0) + along * dr.randf_range(-seg * 0.4, seg * 0.4)
					for q in 3:
						b.cyl(dr.randf_range(0.35, 0.9), 0.01, op + Vector3(dr.randf_range(-0.5, 0.5), 0.112 + q * 0.001, dr.randf_range(-0.5, 0.5)), "rubber", false, Color(0.14, 0.13, 0.12), 9)
			# wrecks along the way
			var rng := RandomNumberGenerator.new()
			rng.seed = int(a.x * 13 + a.y * 7)
			for k in int(length / 45.0):
				var t := rng.randf_range(0.1, 0.9)
				var pp := a + d * t
				var side_o := rng.randf_range(-3.5, 3.5)
				var perp := Vector2(-d.y, d.x).normalized()
				pp += perp * side_o
				if river_dist(pp.x, pp.y) < 22.0:
					continue
				car_wreck(Vector3(pp.x, height(pp.x, pp.y), pp.y), atan2(d.x, d.y) + rng.randf_range(-0.6, 0.6), rng, 3)

	_bridges()

# ================= river & bridges =================
func _river() -> void:
	# a continuous strip at water level, mitred at the bends; skipped inside the lake
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	var half := 14.0
	var n := RIVER.size()
	for i in n:
		var a: Vector2 = RIVER[maxi(0, i - 1)]
		var c: Vector2 = RIVER[mini(n - 1, i + 1)]
		var dir := (c - a).normalized()
		var perp := Vector2(-dir.y, dir.x)
		var p: Vector2 = RIVER[i]
		verts.append(Vector3(p.x + perp.x * half, WATER_Y - 0.05, p.y + perp.y * half))
		verts.append(Vector3(p.x - perp.x * half, WATER_Y - 0.05, p.y - perp.y * half))
		norms.append(Vector3.UP)
		norms.append(Vector3.UP)
	for i in n - 1:
		var mid: Vector2 = (RIVER[i] + RIVER[i + 1]) * 0.5
		if mid.distance_to(Vector2(LAKE.x, LAKE.z)) < LAKE_R - 4.0:
			continue
		var k := i * 2
		idx.append(k); idx.append(k + 2); idx.append(k + 1)
		idx.append(k + 1); idx.append(k + 2); idx.append(k + 3)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	mi.material_override = Shaders.water_material(false)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# banks: boulders, reeds, dead trees leaning over the water, drifting drums
	var rng := RandomNumberGenerator.new()
	rng.seed = 4471
	for i in n - 1:
		var a: Vector2 = RIVER[i]
		var c: Vector2 = RIVER[i + 1]
		var seg := c - a
		var count := int(seg.length() / 6.0)
		for k in count:
			var t := rng.randf()
			var along := a + seg * t
			var perp := Vector2(-seg.y, seg.x).normalized() * (1.0 if rng.randf() < 0.5 else -1.0)
			var bp := along + perp * rng.randf_range(9.5, 15.0)
			if bp.distance_to(Vector2(LAKE.x, LAKE.z)) < LAKE_R + 4.0 or road_dist(bp.x, bp.y) < 14.0:
				continue
			if maxf(absf(bp.x), absf(bp.y)) > 330.0:
				continue
			var y := height(bp.x, bp.y)
			var r := rng.randf()
			if r < 0.4:
				var sz := rng.randf_range(0.6, 2.2)
				b.box(Vector3(sz * 1.3, sz * 0.8, sz), Vector3(bp.x, y + sz * 0.2, bp.y), "rock", Vector3(rng.randf_range(-0.3, 0.3), rng.randf() * TAU, rng.randf_range(-0.3, 0.3)), sz > 1.2, Color(0.5, 0.48, 0.45))
			elif r < 0.8:
				for q in rng.randi_range(4, 9):
					var rp := Vector3(bp.x + rng.randf_range(-1.2, 1.2), y, bp.y + rng.randf_range(-1.2, 1.2))
					var rh := rng.randf_range(0.6, 1.5)
					b.box(Vector3(0.04, rh, 0.04), rp + Vector3(0, rh * 0.5, 0), "leaves", Vector3(rng.randf_range(-0.25, 0.25), 0, rng.randf_range(-0.25, 0.25)), false, Color(0.45, 0.42, 0.25))
			elif r < 0.9:
				var lean := Vector3(rng.randf_range(-0.6, 0.6), rng.randf() * TAU, rng.randf_range(-0.6, 0.6))
				b.cyl(0.2, 5.0, Vector3(bp.x, y + 2.0, bp.y), "bark", true, Color(0.33, 0.3, 0.27), 6, lean, 0.08)
			else:
				var wp := along + perp * rng.randf_range(0.0, 6.0)
				b.cyl(0.3, 0.88, Vector3(wp.x, WATER_Y + 0.05, wp.y), "rusty", false, Color(0.4, 0.3, 0.15), 8, Vector3(PI * 0.5, rng.randf() * TAU, 0))

func _bridges() -> void:
	_bridge(Vector2(0, 76), Vector2(0, -1))
	_bridge(Vector2(-150.8, 87.1), Vector2(-65, -80).normalized())

func _bridge(c: Vector2, dir: Vector2) -> void:
	var yaw := atan2(dir.x, dir.y)
	var basis := Basis(Vector3.UP, yaw)
	var o := Vector3(c.x, 0, c.y)
	var length := 40.0
	var width := 11.0
	var conc := Color(0.62, 0.6, 0.57)
	var top := 0.5
	# deck + asphalt + lane paint
	b.box(Vector3(width, 0.7, length), o + Vector3(0, top - 0.35, 0), "concrete", Vector3(0, yaw, 0), true, conc)
	b.box(Vector3(width - 1.6, 0.04, length), o + Vector3(0, top + 0.02, 0), "asphalt", Vector3(0, yaw, 0), false, Color(0.8, 0.8, 0.8))
	for i in 6:
		b.box(Vector3(0.18, 0.05, 3.0), o + basis * Vector3(0, top + 0.05, -length * 0.5 + 3.5 + i * 6.6), "paint", Vector3(0, yaw, 0), false, Color(0.78, 0.7, 0.44))
	for sx in [-1.0, 1.0]:
		b.box(Vector3(0.8, 0.35, length), o + basis * Vector3(sx * (width * 0.5 - 0.4), top + 0.17, 0), "concrete", Vector3(0, yaw, 0), true, conc.lightened(0.05))
		# railing posts + rails, one section torn away
		for k in 11:
			var z := -length * 0.5 + 2.0 + k * 3.6
			if sx > 0.0 and k in [6, 7]:
				continue
			b.box(Vector3(0.12, 1.0, 0.12), o + basis * Vector3(sx * (width * 0.5 - 0.2), top + 0.85, z), "metal", Vector3(0, yaw, 0), false, Color(0.35, 0.33, 0.3))
		b.box(Vector3(0.1, 0.1, length * 0.42), o + basis * Vector3(sx * (width * 0.5 - 0.2), top + 1.3, -length * 0.25), "metal", Vector3(0, yaw, 0), true, Color(0.4, 0.36, 0.3))
		var l2 := length * 0.42 if sx < 0.0 else length * 0.16
		b.box(Vector3(0.1, 0.1, l2), o + basis * Vector3(sx * (width * 0.5 - 0.2), top + 1.3, length * (0.25 if sx < 0.0 else 0.4)), "metal", Vector3(0, yaw, 0), true, Color(0.4, 0.36, 0.3))
		# dead lamps
		for z2 in [-12.0, 12.0]:
			var lp := o + basis * Vector3(sx * (width * 0.5 - 0.3), top, z2)
			b.box(Vector3(0.18, 6.5, 0.18), lp + Vector3(0, 3.25, 0), "metal", Vector3(0, yaw, 0.04 * sx), true, Color(0.3, 0.3, 0.32))
			b.box(Vector3(1.6, 0.14, 0.3), lp + basis * Vector3(-sx * 0.75, 6.4, 0), "metal", Vector3(0, yaw, 0), false, Color(0.3, 0.3, 0.32))
	# piers and approach ramps
	for z in [-9.0, 9.0]:
		for sx in [-3.0, 3.0]:
			b.cyl(0.9, 5.0, o + basis * Vector3(sx, top - 3.2, z), "concrete", true, conc.darkened(0.15), 10)
	for e in [-1.0, 1.0]:
		var p_end := o + basis * Vector3(0, 0, e * length * 0.5)
		var p_out := o + basis * Vector3(0, 0, e * (length * 0.5 + 5.0))
		p_out.y = height(p_out.x, p_out.z)
		b.ramp(p_out + Vector3(0, -0.05, 0), Vector3(p_end.x, top - 0.08, p_end.z), width - 1.0, "asphalt", false, Color(0.75, 0.75, 0.75))
	# a wreck left mid-span
	var rng := RandomNumberGenerator.new()
	rng.seed = int(c.x * 7.0 + c.y)
	car_wreck(o + basis * Vector3(-2.3, top, 4.0), yaw + 0.25, rng, 3)

# ---------- shared prop helpers (used by POIs) ----------
func car_wreck(pos: Vector3, yaw: float, rng: RandomNumberGenerator, level := 3, burnt := false) -> void:
	var cols := [Color(0.55, 0.15, 0.12), Color(0.2, 0.3, 0.45), Color(0.6, 0.55, 0.45), Color(0.25, 0.4, 0.3), Color(0.7, 0.68, 0.6), Color(0.15, 0.15, 0.17)]
	var c: Color = cols[rng.randi() % cols.size()]
	if burnt:
		c = Color(0.16, 0.13, 0.11)
	var roll := rng.randf_range(-0.04, 0.04)
	# everything cosmetic draws from its own stream so loot placement stays put
	var v := RandomNumberGenerator.new()
	v.seed = int(pos.x * 53.0 + pos.z * 29.0) + (7 if burnt else 0)
	var kind := v.randi() % 5                     # 0-2 sedan, 3 pickup, 4 van
	# sun-bleached, sanded down by the wind
	var grey := c.r * 0.3 + c.g * 0.5 + c.b * 0.2
	c = c.lerp(Color(grey, grey, grey), v.randf_range(0.25, 0.55)).lerp(Color(0.5, 0.36, 0.26), v.randf_range(0.1, 0.35))
	var dark := c.darkened(0.55)
	# missing wheels drop that corner onto the axle
	var wheels := [true, true, true, true]
	var pitch := 0.0
	for k in 4:
		if v.randf() < (0.5 if burnt else 0.28):
			wheels[k] = false
	var front_gone := (0 if wheels[0] else 1) + (0 if wheels[1] else 1)
	var rear_gone := (0 if wheels[2] else 1) + (0 if wheels[3] else 1)
	pitch = (rear_gone - front_gone) * 0.035
	roll += ((0 if wheels[0] else 1) + (0 if wheels[2] else 1) - (0 if wheels[1] else 1) - (0 if wheels[3] else 1)) * 0.03
	var drop := 0.06 * (front_gone + rear_gone)
	var basis := Basis.from_euler(Vector3(pitch, yaw, roll))
	var xf := Transform3D(basis, pos + Vector3(0, 0.34 - drop, 0))
	b.add_box_col(Vector3(1.9, 1.3, 4.3), Transform3D(Basis.from_euler(Vector3(0, yaw, 0)), pos + Vector3(0, 0.75, 0)))
	var glass := Color(0.32, 0.37, 0.4)
	var panel := func(size: Vector3, at: Vector3, tint: Color, rot := Vector3.ZERO, key := "rusty") -> void:
		b.add_box_mesh(size, xf * Transform3D(Basis.from_euler(rot), at), key, tint)
	# sills + lower body, nose and tail a touch narrower
	panel.call(Vector3(1.82, 0.46, 2.5), Vector3(0, 0.38, 0.05), c)
	panel.call(Vector3(1.74, 0.42, 0.95), Vector3(0, 0.4, -1.66), c.darkened(0.06))
	panel.call(Vector3(1.74, 0.42, 0.95), Vector3(0, 0.4, 1.7), c.darkened(0.04))
	panel.call(Vector3(1.6, 0.1, 3.9), Vector3(0, 0.12, 0), Color(0.07, 0.065, 0.06))                   # underbody
	# bumpers: one often hangs off
	var fb_rot := Vector3(0, 0, 0.0)
	var fb_at := Vector3(0, 0.26, -2.17)
	if v.randf() < 0.3:
		fb_rot = Vector3(0, v.randf_range(-0.12, 0.12), v.randf_range(0.15, 0.3))
		fb_at += Vector3(0, -0.1, -0.05)
	if v.randf() < 0.85:
		panel.call(Vector3(1.84, 0.16, 0.14), fb_at, dark, fb_rot)
	if v.randf() < 0.8:
		panel.call(Vector3(1.84, 0.16, 0.14), Vector3(0, 0.26, 2.2), dark)
	# lamps
	for sx in [-1.0, 1.0]:
		if v.randf() < 0.75:
			panel.call(Vector3(0.34, 0.13, 0.05), Vector3(sx * 0.62, 0.46, -2.14), Color(0.62, 0.6, 0.5) if not burnt else Color(0.08, 0.08, 0.08), Vector3.ZERO, "paint")
		panel.call(Vector3(0.3, 0.12, 0.05), Vector3(sx * 0.66, 0.5, 2.18), Color(0.4, 0.06, 0.05) if not burnt else Color(0.08, 0.07, 0.07), Vector3.ZERO, "paint")
	panel.call(Vector3(0.9, 0.16, 0.04), Vector3(0, 0.44, -2.145), Color(0.05, 0.05, 0.05), Vector3.ZERO, "rubber")   # grille
	# hood: shut, sprung, or gone with the engine bay gaping
	var hood := v.randf()
	var hood_c: Color = c
	if v.randf() >= 0.8:
		hood_c = (cols[v.randi() % cols.size()] as Color).lerp(Color(0.4, 0.33, 0.27), 0.5)
	if burnt:
		hood_c = c
	if hood < 0.6:
		panel.call(Vector3(1.66, 0.07, 1.12), Vector3(0, 0.64, -1.55), hood_c.lightened(0.04), Vector3(0.04, 0, 0))
	elif hood < 0.85:
		panel.call(Vector3(1.66, 0.07, 1.12), Vector3(0, 0.98, -1.2), hood_c, Vector3(0.85, 0, 0))
		panel.call(Vector3(1.4, 0.26, 0.8), Vector3(0, 0.5, -1.6), Color(0.09, 0.085, 0.08))
	else:
		panel.call(Vector3(1.4, 0.26, 0.8), Vector3(0, 0.5, -1.6), Color(0.09, 0.085, 0.08))
		panel.call(Vector3(0.5, 0.2, 0.45), Vector3(0.2, 0.62, -1.6), Color(0.2, 0.17, 0.15))
	# cabin
	var roof_y := 1.12
	var cab_z0 := -0.85
	var cab_z1 := 1.25
	match kind:
		3:
			cab_z1 = 0.15
		4:
			roof_y = 1.5
			cab_z1 = 2.1
	var cab_len := cab_z1 - cab_z0
	var cab_mid := (cab_z0 + cab_z1) * 0.5
	var crush := v.randf_range(0.0, 0.12) if v.randf() < 0.25 else 0.0
	panel.call(Vector3(1.56, 0.07, cab_len - 0.5), Vector3(0, roof_y - crush, cab_mid + 0.1), c.lightened(0.05), Vector3(0, 0, crush * 0.6))
	var pil_h := roof_y - 0.6
	for sx in [-1.0, 1.0]:
		# raked A pillar, upright B, raked C
		panel.call(Vector3(0.07, pil_h + 0.12, 0.08), Vector3(sx * 0.8, 0.6 + pil_h * 0.5, cab_z0 + 0.2), c, Vector3(-0.42, 0, 0))
		panel.call(Vector3(0.07, pil_h, 0.1), Vector3(sx * 0.82, 0.6 + pil_h * 0.5, cab_mid + 0.05), c)
		panel.call(Vector3(0.07, pil_h + 0.1, 0.09), Vector3(sx * 0.8, 0.6 + pil_h * 0.5, cab_z1 - 0.12), c, Vector3(0.3 if kind < 3 else 0.0, 0, 0))
		# doors: skin below the glass line, sometimes left hanging open
		var open := v.randf() < 0.22
		if open:
			var ang: float = float(sx) * v.randf_range(0.5, 1.1)
			panel.call(Vector3(0.07, 0.5, 0.98), Vector3(sx * 0.91, 0.42, cab_z0 + 0.25) + Basis(Vector3.UP, -ang) * Vector3(0, 0, 0.49), c.darkened(0.05), Vector3(0, -ang, 0))
			panel.call(Vector3(1.3, 0.3, 0.9), Vector3(sx * 0.2, 0.4, cab_z0 + 0.7), Color(0.1, 0.09, 0.08))      # dark interior
		else:
			panel.call(Vector3(0.05, 0.02, 0.9), Vector3(sx * 0.915, 0.58, cab_z0 + 0.7), dark)
		# side glass, mostly smashed out
		if not burnt and v.randf() < 0.4:
			panel.call(Vector3(0.03, pil_h - 0.08, cab_len * 0.4), Vector3(sx * 0.8, 0.6 + pil_h * 0.5, cab_mid - cab_len * 0.22), glass, Vector3.ZERO, "glass_tint")
	# windscreen + rear glass
	if not burnt and v.randf() < 0.6:
		panel.call(Vector3(1.48, pil_h + 0.1, 0.03), Vector3(0, 0.6 + pil_h * 0.5, cab_z0 + 0.2), glass, Vector3(-0.42, 0, 0), "glass_tint")
	if not burnt and kind < 3 and v.randf() < 0.45:
		panel.call(Vector3(1.48, pil_h + 0.08, 0.03), Vector3(0, 0.6 + pil_h * 0.5, cab_z1 - 0.12), glass, Vector3(0.3, 0, 0), "glass_tint")
	# seats seen through the gaps
	panel.call(Vector3(1.3, 0.5, 0.16), Vector3(0, 0.62, cab_z0 + 0.95), Color(0.12, 0.1, 0.09) if burnt else Color(0.22, 0.19, 0.16), Vector3(-0.15, 0, 0), "rubber")
	# tail: boot lid, pickup bed or van box
	match kind:
		3:
			for sx in [-1.0, 1.0]:
				panel.call(Vector3(0.07, 0.36, 1.9), Vector3(sx * 0.86, 0.72, 1.2), c)
			panel.call(Vector3(1.7, 0.36, 0.07), Vector3(0, 0.72, 2.14), c.darkened(0.05), Vector3(v.randf_range(0.0, 1.3) if v.randf() < 0.4 else 0.0, 0, 0))
			if v.randf() < 0.6:
				for k in v.randi_range(1, 3):
					panel.call(Vector3(v.randf_range(0.4, 0.7), v.randf_range(0.25, 0.45), v.randf_range(0.4, 0.8)), Vector3(v.randf_range(-0.4, 0.4), 0.8, v.randf_range(0.6, 1.7)), Color(0.42, 0.34, 0.25), Vector3(0, v.randf(), 0), "wood")
		4:
			for sx in [-1.0, 1.0]:
				panel.call(Vector3(0.07, roof_y - 0.6, 1.3), Vector3(sx * 0.86, 0.6 + (roof_y - 0.6) * 0.5, 1.45), c.darkened(0.03))
			panel.call(Vector3(1.7, roof_y - 0.6, 0.07), Vector3(0, 0.6 + (roof_y - 0.6) * 0.5, 2.12), c.darkened(0.08), Vector3(0, v.randf_range(0.3, 0.9) if v.randf() < 0.35 else 0.0, 0))
		_:
			var boot := v.randf()
			if boot < 0.7:
				panel.call(Vector3(1.66, 0.07, 0.86), Vector3(0, 0.64, 1.72), c.lightened(0.03))
			else:
				panel.call(Vector3(1.66, 0.07, 0.86), Vector3(0, 0.98, 1.42), c, Vector3(-0.9, 0, 0))
				panel.call(Vector3(1.4, 0.2, 0.7), Vector3(0, 0.5, 1.72), Color(0.08, 0.075, 0.07))
	# wheels: tyre + hub, or a bare brake drum where one was taken
	var wi := 0
	for wz in [-1.38, 1.4]:
		for wx in [-0.84, 0.84]:
			var wp := xf * Vector3(wx, 0.0, wz)
			var wrot := (basis * Basis.from_euler(Vector3(0, 0, PI / 2.0))).get_euler()
			if wheels[wi]:
				var flat := 0.05 if v.randf() < 0.5 else 0.0
				if burnt:
					b.cyl(0.24, 0.2, wp + Vector3(0, 0.0, 0), "rusty", false, Color(0.2, 0.15, 0.12), 8, wrot)
				else:
					b.cyl(0.34, 0.24, wp + Vector3(0, -flat * 0.5, 0), "rubber", false, Color(0.06, 0.06, 0.06), 10, wrot)
					b.cyl(0.19, 0.26, wp + Vector3(0, -flat * 0.5, 0), "rusty", false, Color(0.42, 0.38, 0.34), 8, wrot)
			else:
				b.cyl(0.13, 0.16, wp, "rusty", false, Color(0.25, 0.18, 0.14), 6, wrot)
			wi += 1
	# what the wind left: a sand drift against one side, glass crumbs, a loose tyre
	if v.randf() < 0.6:
		var sx2 := 1.0 if v.randf() < 0.5 else -1.0
		b.add_box_mesh(Vector3(0.9, 0.3, 3.4), Transform3D(Basis.from_euler(Vector3(0, yaw, sx2 * 0.32)), pos + Basis(Vector3.UP, yaw) * Vector3(sx2 * 1.1, 0.02, 0.1)), "dust", Color(0.6, 0.53, 0.42))
	if not burnt and v.randf() < 0.4:
		for k in 5:
			b.add_box_mesh(Vector3(0.12, 0.02, 0.1), Transform3D(Basis(Vector3.UP, v.randf() * TAU), pos + Basis(Vector3.UP, yaw) * Vector3(v.randf_range(-1.6, 1.6), 0.03, v.randf_range(-1.5, 0.5))), "glass_tint", Color(0.55, 0.65, 0.66))
	if burnt:
		# scorch ring on the ground
		b.cyl(2.9, 0.02, pos + Vector3(0, 0.02, 0), "rubber", false, Color(0.035, 0.03, 0.03), 12)
	elif v.randf() < 0.25:
		b.cyl(0.34, 0.24, pos + Basis(Vector3.UP, yaw) * Vector3(v.randf_range(1.4, 2.2) * (1.0 if v.randf() < 0.5 else -1.0), 0.12, v.randf_range(-1.5, 1.5)), "rubber", false, Color(0.06, 0.06, 0.06), 10)
	if rng.randf() < 0.55:
		var trunk := Interactable.new().setup("car_trunk", level)
		add_child(trunk)
		trunk.global_position = pos + Basis.from_euler(Vector3(0, yaw, 0)) * Vector3(0, 0.2, 2.25)
		trunk.rotation.y = yaw

func burning_barrel(pos: Vector3) -> void:
	b.cyl(0.32, 0.9, pos + Vector3(0, 0.45, 0), "rusty", true, Color(0.5, 0.35, 0.25), 10)
	var l := b.light(pos + Vector3(0, 1.3, 0), Color(1.0, 0.5, 0.15), 9.0, 2.2)
	_flicker.append({"l": l, "base": 2.2})
	var fire := Node3D.new()
	fire.add_to_group("fires")
	add_child(fire)
	fire.position = pos
	if not Combat.low_fx():
		var p := GPUParticles3D.new()
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.22
		pm.direction = Vector3.UP
		pm.spread = 15.0
		pm.gravity = Vector3(0, 1.5, 0)
		pm.initial_velocity_min = 0.6
		pm.initial_velocity_max = 1.4
		pm.scale_min = 0.18
		pm.scale_max = 0.4
		pm.color = Color(1.0, 0.55, 0.15)
		var ramp := Gradient.new()
		ramp.set_color(0, Color(1, 1, 1, 1))
		ramp.set_color(1, Color(1, 0.3, 0.1, 0))
		var rt := GradientTexture1D.new()
		rt.gradient = ramp
		pm.color_ramp = rt
		p.process_material = pm
		p.draw_pass_1 = Proc.particle_quad(Proc.particle_soft(Color(1, 1, 1, 1)))
		p.amount = 16
		p.lifetime = 0.8
		p.position.y = 1.0
		fire.add_child(p)

func container(kind: String, pos: Vector3, yaw := 0.0, zone := "", lvl := -1, data := {}) -> Interactable:
	var lv := lvl if lvl > 0 else zone_level(pos)
	var it := Interactable.new().setup(kind, lv, {"zone": zone, "data": data})
	add_child(it)
	it.global_position = pos
	it.rotation.y = yaw
	return it

func spawn_lazy(kind: String, pos: Vector3, level := -1, opts := {}) -> void:
	lazy.append({"kind": kind, "pos": pos, "level": level, "opts": opts, "mon": null, "dead": false})

func _lazy_tick() -> void:
	var pp := player.global_position
	for e in lazy:
		if e.dead:
			continue
		# (untyped: a resident freed elsewhere is a dead reference, and assigning one to a typed
		# variable is an error that aborted the whole tick)
		var mv = e.mon
		if mv != null:
			if not is_instance_valid(mv) or mv.dead:
				e.dead = true
				e.mon = null
			else:
				var m: Monster = mv
				var mp := m.global_position
				var far := Vector2(mp.x - pp.x, mp.z - pp.z).length() > LAZY_OUT or absf(mp.y - pp.y) > LAZY_DY + 5.0
				if far and not m.is_engaged():
					m.queue_free()
					e.mon = null
		else:
			var ep: Vector3 = e.pos
			if Vector2(ep.x - pp.x, ep.z - pp.z).length() < LAZY_IN and absf(ep.y - pp.y) < LAZY_DY:
				e.mon = spawn_monster(e.kind, e.pos, e.level, e.opts)

func spawn_monster(kind: String, pos: Vector3, level := -1, opts := {}) -> Monster:
	var m := Monster.new()
	m.setup(kind, pos, level if level > 0 else zone_level(pos), opts)
	add_child(m)
	Director.dress(m, opts)      # facing, what its brain already believes, its role in a composition
	return m

func add_ladder(box: AABB, vent := false) -> void:
	ladders.append([box, 2 if vent else 1])

func ladder_at(p: Vector3) -> int:
	for l in ladders:
		if (l[0] as AABB).has_point(p):
			return int(l[1])
	return 0

func add_poi(id: String, title: String, pos: Vector3, r: float, xp := 120) -> void:
	pois.append({"id": id, "title": title, "pos": pos, "r": r, "xp": xp})

# Where a Journey step points: a POI id, a Haven station kind ("stash", "board", "trader", "stove",
# "bed", "workbench"), "grave" (the newest grave), a named spot ("dock", "lakeshore"), a moving
# target ("@undead", "@night", "@container": the nearest one to the survivor, looked up about
# once a second) or "" for anywhere. Vector3.INF when there is nowhere to point.
var _station_pos := {}
var _dyn_pos := {}        # "@id" -> [msec it was looked up, Vector3]
func objective_pos(at: String) -> Vector3:
	if at == "":
		return Vector3.INF
	if at.begins_with("@"):
		var now := Time.get_ticks_msec()
		var c: Array = _dyn_pos.get(at, [])
		if c.is_empty() or now - int(c[0]) > 1000:
			c = [now, _nearest_target(at)]
			_dyn_pos[at] = c
		return c[1]
	if spots.has(at):
		return spots[at]
	for p in pois:
		if String(p.id) == at:
			return p.pos
	if at == "grave":
		var graves: Array = GameData.world.get("graves", [])
		if graves.is_empty():
			return Vector3.INF
		var g: Array = (graves.back() as Dictionary).get("pos", [0, 0, 0])
		return Vector3(float(g[0]), float(g[1]), float(g[2]))
	if not _station_pos.has(at):
		var best := Vector3.INF
		for n in get_tree().get_nodes_in_group("interactable"):
			if n is Interactable and String((n as Interactable).kind) == at:
				var np := (n as Node3D).global_position
				if best == Vector3.INF or np.distance_to(HAVEN) < best.distance_to(HAVEN):
					best = np
		if best == Vector3.INF:
			return best      # not built yet (or no such station): look again next time
		_station_pos[at] = best
	return _station_pos[at]

# Where the survivor has been: 20 m squares of the surface they have walked or driven out of
# (kept with the survivor, GameData.stats["seen"]). The square they are standing in does not count
# until they leave it, so a marker never turns away from the thing they are walking up to.
const SEEN_CELL := 20.0
var _seen_cell := ""
static func _seen_key(p: Vector3) -> String:
	return "%d_%d" % [floori(p.x / SEEN_CELL), floori(p.z / SEEN_CELL)]

func _seen_tick() -> void:
	var pp := player.global_position
	if player.in_vehicle != null:
		pp = (player.in_vehicle as Node3D).global_position
	if pp.y < -3.0:
		return
	var k := _seen_key(pp)
	if k == _seen_cell:
		return
	if _seen_cell != "":
		var seen: Dictionary = GameData.stats.get("seen", {})
		seen[_seen_cell] = 1
		GameData.stats["seen"] = seen
	_seen_cell = k

func been_near(p: Vector3) -> bool:
	return (GameData.stats.get("seen", {}) as Dictionary).has(_seen_key(p))

# What a moving step points at. "@undead": a living undead (bosses excepted, and the ones not
# woken yet count too), the nearest. "@container": a container nobody has opened, outside Haven
# and not at Last Chance Gas (Day One has been there), and ground the survivor has not covered
# counts as much nearer than ground they have: the marker leads somewhere new instead of back down
# the road they know. The dead standing on known ground a way off are passed over the same way.
# "@night": a living werewolf or vampire; with none about, Pinewood, where they come out
# (night_fallback says so). Something a floor above or below counts as much further away.
const KNOWN_GROUND := 110.0
var night_fallback := false
func _nearest_target(at: String) -> Vector3:
	if player == null or not is_instance_valid(player):
		return Vector3.INF
	var pp := player.global_position
	var best := Vector3.INF
	var bd := 1e12
	if at == "@container":
		for n in get_tree().get_nodes_in_group("interactable"):
			var it := n as Interactable
			if it == null or it.looted or not it.is_container():
				continue
			var ip := it.global_position
			if String(it.zone) == "gas" or Vector2(ip.x - GAS.x, ip.z - GAS.z).length() < 34.0:
				continue
			var d := _target_dist(pp, ip) + (KNOWN_GROUND if been_near(ip) else 0.0)
			if d < bd and zone_at(ip) != "haven":
				bd = d
				best = ip
		return best
	var undead := at == "@undead"
	for n in get_tree().get_nodes_in_group("monsters"):
		var m := n as Monster
		if m == null or m.dead:
			continue
		if undead and (m.faction != "undead" or m.def.get("boss", false)):
			continue
		if not undead and not (m.kind in ["werewolf", "vampire"]):
			continue
		var d2 := _target_dist(pp, m.global_position)
		if undead and d2 > 45.0 and been_near(m.global_position):
			d2 += KNOWN_GROUND
		if d2 < bd:
			bd = d2
			best = m.global_position
	if undead:
		for e in lazy:
			if e.dead or e.mon != null:
				continue
			var df: Dictionary = Monster.DEFS.get(String(e.kind), {})
			if String(df.get("faction", "")) != "undead" or df.get("boss", false):
				continue
			var d3 := _target_dist(pp, e.pos)
			if d3 < bd:
				bd = d3
				best = e.pos
	else:
		night_fallback = best == Vector3.INF
		if night_fallback:
			best = objective_pos("pinewood")
	return best

# Haven's wall has three gates and no way through anywhere else: from inside it, how far a thing
# outside is is the walk by the nearest gate, not the line through the scrap (the south wall has
# no gate, so what lies south of Haven is the far side of the valley to somebody at the stove).
const GATES := [Vector3(0, 0, 130), Vector3(-35, 0, 165), Vector3(35, 0, 165)]
static func _target_dist(a: Vector3, b2: Vector3) -> float:
	var dy := absf(a.y - b2.y)
	var flat := Vector2(a.x - b2.x, a.z - b2.z).length()
	if in_walls(a) != in_walls(b2):
		flat = 1e9
		for g: Vector3 in GATES:
			flat = minf(flat, Vector2(a.x - g.x, a.z - g.z).length() + Vector2(g.x - b2.x, g.z - b2.z).length())
	return flat + (dy * 6.0 if dy > 5.0 else 0.0)

# Inside Haven's walls (the square of scrap wall, gates at +-35 m): where "home" is.
static func in_walls(p: Vector3) -> bool:
	return absf(p.x - HAVEN.x) < 34.0 and absf(p.z - HAVEN.z) < 34.0 and p.y > -3.0

# ---- the first run: Last Chance Gas mini-mart ----
# Every container in the mart reports here as it is opened (Interactable, zone "gas"), with the
# loot it is about to throw out. The first three opened are guaranteed to hold something to cook
# and some scrap between them (so Day One's "cook what you brought back" is always true), and the
# third one makes enough noise to bring a small pack round the back: once per survivor.
var _mart_n := 0
var _mart_cook := false
var _mart_scrap := false
func mart_search(items: Array) -> void:
	_mart_n += 1
	for e in items:
		var id := String((e as Dictionary).get("id", ""))
		if GameData.COOKABLE.has(id):
			_mart_cook = true
		elif id == "scrap":
			_mart_scrap = true
	if _mart_n != 3:
		return
	if not _mart_cook:
		items.append({"id": "dirty_water", "count": 2})
	if not _mart_scrap:
		items.append({"id": "scrap", "count": 3})
	if director != null:
		director.ambush_gas()

# ---- the beacon: where the pinned Journey step is, drawn in the world ----
# Far places get a tall soft pillar of light in the road's colour (it widens with distance so it
# reads from across the valley and fades out as you walk up to it); Haven's stations get a small
# spinning marker over them instead. One node, two meshes, no lights, no shadows, no per-frame
# script: the shaders do the fading. Rebuilt only when the Journey changes.
const BEACON_STATIONS := ["stash", "board", "trader", "stove", "bed", "workbench"]
const BEACON_H := 80.0
var _beacon: Node3D = null
var _beacon_pillar: MeshInstance3D = null
var _beacon_mark: MeshInstance3D = null
var beacon_at := ""        # what the beacon is on now ("" = hidden); read by tests

func _beacon_build() -> void:
	_beacon = Node3D.new()
	_beacon.name = "JourneyBeacon"
	add_child(_beacon)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = BEACON_H
	cyl.radial_segments = 12
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	var psh := Shader.new()
	psh.code = """shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0);
uniform float height = 80.0;
uniform float near0 = 10.0;
uniform float near1 = 30.0;
varying float v_h;
varying float v_near;
varying float v_far;
void vertex() {
	float d = length(MODEL_MATRIX[3].xz - CAMERA_POSITION_WORLD.xz);
	// wider with distance, so it holds about the same width on screen from across the valley
	VERTEX.xz *= clamp(d * 0.022, 0.7, 7.5);
	v_h = VERTEX.y / height + 0.5;
	v_near = smoothstep(near0, near1, d);
	v_far = smoothstep(90.0, 260.0, d);
}
void fragment() {
	float rim = abs(dot(normalize(NORMAL), normalize(VIEW)));
	// a hot core inside the soft column, a slow breath, and rings of light climbing it: smoke
	// columns do none of those, which is what picks the beacon out among them at range
	float core = pow(rim, 1.6) + pow(rim, 9.0) * (0.5 + 1.4 * v_far);
	float pulse = 0.8 + 0.2 * sin(TIME * 1.6);
	float climb = 0.72 + 0.28 * smoothstep(0.6, 1.0, sin(v_h * 30.0 - TIME * 2.4));
	float a = core * v_near * smoothstep(0.0, 0.05, v_h) * pow(1.0 - v_h, mix(1.3, 0.75, v_far));
	ALBEDO = tint.rgb * (1.0 + 0.8 * v_far);
	ALPHA = clamp(a * tint.a * pulse * climb * (1.0 + 0.9 * v_far), 0.0, 1.0);
}"""
	var pm := ShaderMaterial.new()
	pm.shader = psh
	pm.set_shader_parameter("height", BEACON_H)
	_beacon_pillar = MeshInstance3D.new()
	_beacon_pillar.mesh = cyl
	_beacon_pillar.material_override = pm
	_beacon_pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon_pillar.position.y = BEACON_H * 0.5 - 4.0
	_beacon_pillar.extra_cull_margin = 4.0
	_beacon.add_child(_beacon_pillar)
	# the station marker: a little four-sided dart pointing down at the thing to use
	var dart := CylinderMesh.new()
	dart.top_radius = 0.2
	dart.bottom_radius = 0.0
	dart.height = 0.42
	dart.radial_segments = 4
	dart.rings = 1
	var msh := Shader.new()
	msh.code = """shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0);
varying float v_near;
void vertex() {
	float c = cos(TIME * 1.6);
	float s = sin(TIME * 1.6);
	VERTEX.xz = mat2(vec2(c, s), vec2(-s, c)) * VERTEX.xz;
	VERTEX.y += sin(TIME * 2.4) * 0.07;
	v_near = smoothstep(1.6, 3.2, length(MODEL_MATRIX[3].xyz - CAMERA_POSITION_WORLD));
}
void fragment() {
	// faceted: the four sides catch a fixed key so it reads as a solid dart, not a blob
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	ALBEDO = tint.rgb * (0.75 + 0.55 * abs(n.x) + 0.25 * n.y);
	ALPHA = v_near * 0.92;
}"""
	var mm := ShaderMaterial.new()
	mm.shader = msh
	_beacon_mark = MeshInstance3D.new()
	_beacon_mark.mesh = dart
	_beacon_mark.material_override = mm
	_beacon_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon_mark.visibility_range_end = 90.0
	_beacon.add_child(_beacon_mark)
	_beacon.visible = false

# A step that points at something that moves ("@undead") is looked up again every second.
var _beacon_dyn := false
var _beacon_t := 0.0
func _beacon_update() -> void:
	if _beacon == null:
		_beacon_build()
	var o := Journey.objective() if GameData.alive else {}
	var at := String(o.get("at", ""))
	_beacon_dyn = at.begins_with("@")
	var pos := objective_pos(at) if at != "" else Vector3.INF
	if pos == Vector3.INF:
		_beacon.visible = false
		beacon_at = ""
		return
	if OS.get_environment("RT_DEBUG_JOURNEY") != "" and (at != beacon_at or not _beacon_dyn):
		print("RTBEACON ", at, " ", pos)
	beacon_at = at
	var col: Color = o.get("color", Color(1, 0.85, 0.5))
	var station := BEACON_STATIONS.has(at)
	_beacon.visible = true
	_beacon_pillar.visible = not station
	_beacon_mark.visible = station
	if station:
		_beacon.global_position = pos
		_beacon_mark.position = Vector3(0, 2.55, 0)
		(_beacon_mark.material_override as ShaderMaterial).set_shader_parameter("tint", col)
	else:
		_beacon.global_position = pos
		var pmat := _beacon_pillar.material_override as ShaderMaterial
		pmat.set_shader_parameter("tint", Color(col.r, col.g, col.b, 0.5))
		# a pillar standing on a monster a few steps away is noise: one that moves fades out sooner
		pmat.set_shader_parameter("near0", 16.0 if _beacon_dyn else 10.0)
		pmat.set_shader_parameter("near1", 38.0 if _beacon_dyn else 30.0)

# dev: RT_DEBUG_JOURNEY=use_stash,use_board,loot_gas:3 fires those Journey events once the
# survivor is in (walks Day One or a road without playing it); "pin:<road>" pins a road,
# "dayone:first|again|done" restarts or closes Day One.
func _debug_journey() -> void:
	for tok in OS.get_environment("RT_DEBUG_JOURNEY").split(",", false):
		var kv := tok.split(":")
		if kv[0] == "pin" and kv.size() > 1:
			Journey.pin(kv[1])
		elif kv[0] == "dayone" and kv.size() > 1:
			# "dayone:first" / "dayone:again" restart that chain, "dayone:done" closes it
			var d := Journey.state("dayone")
			d["step"] = 0
			d["prog"] = 0
			d["done"] = kv[1] == "done"
			if kv[1] != "done":
				d["kind"] = kv[1]
			GameData.journey_changed.emit()
		else:
			Journey.event(kv[0], kv[1].to_int() if kv.size() > 1 else 1)

# ================= zones & environment =================
func zone_at(p: Vector3) -> String:
	if p.y < -3.0:
		if Vector2(p.x - MILITARY.x, p.z - MILITARY.z).length() < 100.0:
			return "lab"
		if MALL_RECT.grow(6.0).has_point(Vector2(p.x, p.z)):
			return "sublevel" if p.y < MALL_Y - 2.5 else "mall"
	if Vector2(p.x - HAVEN.x, p.z - HAVEN.z).length() < 48.0 or in_walls(p):
		return "haven"
	if p.x > -150.0 and p.x < 150.0 and p.z > -225.0 and p.z < 50.0:
		return "downtown"
	if Vector2(p.x - MILITARY.x, p.z - MILITARY.z).length() < 80.0:
		return "military"
	if Vector2(p.x - RAIDERS.x, p.z - RAIDERS.z).length() < 55.0:
		return "raider"
	if _forest_w(p.x, p.z) > 0.3 or Vector2(p.x - LAKE.x, p.z - LAKE.z).length() < 70.0:
		return "forest"
	return "wild"

func zone_level(p: Vector3) -> int:
	return int(ZONE_LEVEL.get(zone_at(p), 3))

func daylight() -> float:
	var t := GameData.time_of_day()
	if t < 5.0 or t > 21.0:
		return 0.0
	if t < 7.5:
		return _smooth(5.0, 7.5, t)
	if t > 18.5:
		return 1.0 - _smooth(18.5, 21.0, t)
	return 1.0

func env_at(p: Vector3) -> Dictionary:
	var day_k := daylight()
	var zone := zone_at(p)
	var amb := lerpf(1.0, 18.0, day_k)
	if zone in ["mall", "sublevel", "lab"]:
		amb = 13.0
	elif zone == "forest":
		amb -= 2.5
	if p.y > 20.0:
		amb -= 4.0
	var fire := false
	for f in get_tree().get_nodes_in_group("fires"):
		if (f as Node3D).global_position.distance_to(p) < 4.5:
			fire = true
			break
	var wet := p.y < WATER_Y - 0.2 and (Vector2(p.x - LAKE.x, p.z - LAKE.z).length() < LAKE_R or river_dist(p.x, p.z) < 9.0)
	var underground := zone in ["mall", "sublevel", "lab"]
	return {"ambient": amb, "fire": fire, "wet": wet, "zone": zone,
		"sunlit": day_k > 0.35 and not underground and not _covered, "level": ZONE_LEVEL.get(zone, 3)}

func is_hard_floor(p: Vector3) -> bool:
	var z := zone_at(p)
	return z in ["downtown", "mall", "sublevel", "lab", "military"] or p.y > 1.0

func near_fire(p: Vector3) -> bool:
	return bool(env_at(p).fire)

# ================= lighting =================
func _sky_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """
shader_type sky;
// The sky is the toxic identity of the world: a low, dirty overcast with a sour
// yellow-green layer sitting on the horizon and a sun that only smoulders through.
uniform vec4 zenith_color : source_color = vec4(0.2, 0.21, 0.16, 1.0);
uniform vec4 horizon_color : source_color = vec4(0.62, 0.62, 0.42, 1.0);
uniform vec4 band_color : source_color = vec4(0.74, 0.72, 0.38, 1.0);
uniform vec4 glow_color : source_color = vec4(1.0, 0.86, 0.55, 1.0);
uniform vec4 ground_color : source_color = vec4(0.2, 0.19, 0.14, 1.0);
uniform vec4 cloud_dark : source_color = vec4(0.2, 0.2, 0.17, 1.0);
uniform vec4 cloud_lit : source_color = vec4(0.85, 0.8, 0.62, 1.0);
uniform vec4 ridge_color : source_color = vec4(0.45, 0.45, 0.33, 1.0);
uniform vec4 sun_tint : source_color = vec4(1.0, 0.9, 0.8, 1.0);
uniform float sky_energy_multiplier = 1.0;
uniform float night_k = 0.0;
uniform float cover = 0.5;
uniform float disk_energy = 9.0;
uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;
uniform float flash = 0.0;
uniform vec2 flash_dir = vec2(0.3, 0.8);

float hash(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }

float fbm_c(vec2 uv) {
	return texture(cloud_tex, uv).r * 0.56 + texture(cloud_tex, uv * 2.07 + 0.31).r * 0.29 + texture(cloud_tex, uv * 4.3 + 0.67).r * 0.15;
}

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	float hp = max(h, 0.0);
	vec3 L = LIGHT0_ENABLED ? LIGHT0_DIRECTION : vec3(0.0, 1.0, 0.0);
	float sd = dot(d, L);
	float sdp = max(sd, 0.0);
	// how much this bearing faces the light, ignoring elevation: the horizon burns on that side
	vec2 dh = normalize(d.xz + vec2(0.0001, 0.0));
	vec2 lh = normalize(L.xz + vec2(0.0001, 0.0));
	float az = dot(dh, lh) * 0.5 + 0.5;
	float k = 1.0 - exp(-hp * 3.4);
	vec3 col = mix(horizon_color.rgb, zenith_color.rgb, k);
	col *= 0.82 + az * az * 0.36;
	if (h < 0.0) {
		col = mix(horizon_color.rgb * 0.85, ground_color.rgb, smoothstep(0.0, 0.3, -h));
	}
	// light scattered through the smog round the sun (or the moon)
	col += glow_color.rgb * (pow(sdp, 9.0) * 0.2 + pow(sdp, 64.0) * 0.45 + pow(sdp, 900.0) * 1.2);
	float band = exp(-abs(h) * 10.0);
	if (h > 0.0 && !AT_CUBEMAP_PASS) {
		vec2 uv = d.xz / (h + 0.09) * 0.24;
		vec2 wind = vec2(TIME * 0.0026, TIME * 0.0011);
		vec2 warp = vec2(texture(cloud_tex, uv * 0.37 + wind * 0.4).r, texture(cloud_tex, uv * 0.37 + vec2(0.53, 0.29) - wind * 0.3).r) - 0.5;
		vec2 cuv = uv + wind + warp * 0.11;
		// ragged edges: fine noise eats into the thin parts of each bank
		float ero = texture(cloud_tex, cuv * 7.3 + wind * 3.0).r;
		float dens = clamp((fbm_c(cuv) - 0.5) * 2.1 + 0.5, 0.0, 1.0);
		dens = clamp(dens - (1.0 - ero) * 0.22 * (1.0 - dens) + ero * 0.06, 0.0, 1.0);
		// one tap toward the light: banks get a lit side and a heavy, shadowed belly
		float toward = clamp((fbm_c(cuv + lh * 0.04) - 0.5) * 2.1 + 0.5, 0.0, 1.0);
		// night: feathered edges (no moonlight to rim them, so a hard edge reads as a black cut-out)
		float cov = smoothstep(cover - 0.14 - night_k * 0.12, cover + 0.16 + night_k * 0.14, dens);
		float thick = smoothstep(cover, cover + 0.36, dens);
		float lit = clamp(0.5 + (dens - toward) * 3.0, 0.0, 1.0);
		vec3 ccol = mix(cloud_dark.rgb, cloud_lit.rgb, lit * (1.0 - thick * 0.7));
		ccol *= 0.75 + az * 0.4;
		// at night the banks are only ever a shade off the sky behind them
		ccol = mix(ccol, max(ccol, col * 1.15), night_k * 0.7);
		// thin edges blaze where the sun sits behind them
		ccol += glow_color.rgb * (pow(sdp, 7.0) * 1.1 + pow(sdp, 40.0) * 1.6) * (1.0 - thick * 0.85);
		// lightning lights the undersides from inside
		float fl = flash * exp(-length(d.xz / max(h, 0.05) * 0.25 - flash_dir) * 1.2);
		ccol += vec3(0.6, 0.85, 0.62) * fl * (0.4 + dens) * 3.0;
		// far banks melt into the toxic layer instead of ending on a line
		float fade = smoothstep(0.0, 0.2, h);
		col = mix(col, ccol, cov * fade * 0.95);
		col += vec3(0.3, 0.4, 0.35) * flash * 0.08;
		// a few stars through the gaps
		vec3 sp = floor(d * 380.0);
		float st = step(0.9975, hash(sp)) * night_k * (1.0 - cov) * smoothstep(0.05, 0.3, h);
		col += vec3(st) * (0.4 + hash(sp + 3.0) * 1.0);
		// the disk: dimmed to a smouldering coin wherever the overcast is thick
		float disk = smoothstep(0.99955, 0.99985, sd);
		col += sun_tint.rgb * disk * disk_energy * (1.0 - cov * 0.82);
	}
	// a far range beyond the valley wall, ragged and drowning in the haze
	float a = atan(d.z, d.x) / PI;
	float r1 = texture(cloud_tex, vec2(a * 1.0, 0.37)).r;
	float r2 = texture(cloud_tex, vec2(a * 3.0, 0.71)).r;
	float r3 = texture(cloud_tex, vec2(a * 11.0, 0.13)).r;
	float r4 = texture(cloud_tex, vec2(a * 29.0, 0.53)).r;
	float ridge = 0.035 + (1.0 - abs(r1 * 2.0 - 1.0)) * 0.07 + (1.0 - abs(r2 * 2.0 - 1.0)) * 0.035 + (r3 - 0.5) * 0.03 + (r4 - 0.5) * 0.012;
	float rm = smoothstep(ridge + 0.002, ridge - 0.002, h) * step(-0.02, h);
	col = mix(col, mix(ridge_color.rgb, band_color.rgb, smoothstep(ridge, -0.01, h) * 0.6), rm * 0.7);
	// the toxic layer: a sour band sitting on the horizon, hottest toward the light
	col = mix(col, band_color.rgb * (0.82 + az * 0.42 + pow(sdp, 4.0) * 0.5), band * 0.72);
	COLOR = col * sky_energy_multiplier;
}
"""
	return sh

# The grade, baked into a 3D LUT (display-referred, after the filmic tonemap): an
# S-curve that crushes the darks, cool shadows against warm highlights, rust, ochre
# and faded paint kept rich, the sour greens held back so the toxic tint belongs to
# the haze and the sky rather than to everything.
static func _grade(c: Vector3) -> Vector3:
	var l := c.x * 0.2126 + c.y * 0.7152 + c.z * 0.0722
	var s := l * l * (3.0 - 2.0 * l)
	var nl := maxf(0.0, (lerpf(l, s, 0.3) - 0.008) / 0.992)
	var o := c * (nl / l) if l > 0.0005 else Vector3.ZERO
	var sh := 1.0 - _smooth(0.0, 0.42, nl)
	var hi := _smooth(0.5, 1.0, nl)
	o *= Vector3.ONE.lerp(Vector3(0.9, 0.99, 1.1), sh * 0.6)
	o *= Vector3.ONE.lerp(Vector3(1.06, 1.0, 0.88), hi * 0.55)
	var col := Color(clampf(o.x, 0.0, 1.0), clampf(o.y, 0.0, 1.0), clampf(o.z, 0.0, 1.0))
	var hue := col.h
	var sat := col.s
	if hue < 0.13 or hue > 0.95:
		sat *= 1.14
	elif hue < 0.42:
		sat *= lerpf(1.0, 0.84, _smooth(0.13, 0.2, hue))
	else:
		sat *= 0.93
	col = Color.from_hsv(hue, clampf(sat, 0.0, 1.0), col.v)
	return Vector3(col.r, col.g, col.b)

func _grade_lut() -> Texture3D:
	var n := 33
	var slices: Array[Image] = []
	for bi in n:
		var data := PackedByteArray()
		data.resize(n * n * 4)
		for gi in n:
			for ri in n:
				var g := _grade(Vector3(ri, gi, bi) / float(n - 1))
				var o := (gi * n + ri) * 4
				data[o] = clampi(int(g.x * 255.0 + 0.5), 0, 255)
				data[o + 1] = clampi(int(g.y * 255.0 + 0.5), 0, 255)
				data[o + 2] = clampi(int(g.z * 255.0 + 0.5), 0, 255)
				data[o + 3] = 255
		slices.append(Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, data))
	var t := ImageTexture3D.new()
	t.create(Image.FORMAT_RGBA8, n, n, n, false, slices)
	return t

# Time-of-day keys: the whole look (sun, fill, sky, haze, exposure) is art-directed per
# hour and blended between keys. sun_e/amb_e are energies, fog_b/fog_e the haze ramp.
const _K_NIGHT := {"sun": Color(0.56, 0.68, 0.82), "sun_e": 0.4, "amb": Color(0.27, 0.34, 0.4), "amb_e": 1.15, "amb_sky": 0.2,
	"zen": Color(0.004, 0.007, 0.01), "hor": Color(0.02, 0.032, 0.032), "band": Color(0.03, 0.052, 0.03), "glow": Color(0.1, 0.13, 0.16),
	"cl_lit": Color(0.05, 0.062, 0.075), "cl_dark": Color(0.018, 0.024, 0.03), "ridge": Color(0.016, 0.024, 0.022), "ground": Color(0.01, 0.012, 0.01),
	"fog": Color(0.022, 0.032, 0.032), "fog_sun": 0.06, "fog_b": 12.0, "fog_e": 230.0, "fog_d": 0.95, "vol_d": 0.008, "exp": 1.8, "cover": 0.5, "disk": 1.6}
const _K_PREDAWN := {"sun": Color(0.55, 0.6, 0.85), "sun_e": 0.12, "amb": Color(0.3, 0.35, 0.44), "amb_e": 1.05, "amb_sky": 0.25,
	"zen": Color(0.02, 0.028, 0.036), "hor": Color(0.16, 0.15, 0.11), "band": Color(0.24, 0.24, 0.13), "glow": Color(0.3, 0.24, 0.14),
	"cl_lit": Color(0.13, 0.12, 0.11), "cl_dark": Color(0.025, 0.03, 0.035), "ridge": Color(0.07, 0.075, 0.07), "ground": Color(0.03, 0.03, 0.025),
	"fog": Color(0.1, 0.11, 0.1), "fog_sun": 0.15, "fog_b": 14.0, "fog_e": 300.0, "fog_d": 0.95, "vol_d": 0.01, "exp": 1.55, "cover": 0.52, "disk": 2.0}
const _K_DAWN := {"sun": Color(1.0, 0.58, 0.32), "sun_e": 1.9, "amb": Color(0.36, 0.43, 0.55), "amb_e": 1.5, "amb_sky": 0.26,
	"zen": Color(0.12, 0.12, 0.13), "hor": Color(0.58, 0.52, 0.34), "band": Color(0.74, 0.62, 0.32), "glow": Color(1.0, 0.6, 0.28),
	"cl_lit": Color(0.85, 0.52, 0.3), "cl_dark": Color(0.12, 0.1, 0.1), "ridge": Color(0.34, 0.29, 0.22), "ground": Color(0.13, 0.11, 0.08),
	"fog": Color(0.42, 0.4, 0.3), "fog_sun": 0.16, "fog_b": 22.0, "fog_e": 460.0, "fog_d": 0.9, "vol_d": 0.006, "exp": 1.05, "cover": 0.5, "disk": 7.0}
const _K_MORNING := {"sun": Color(1.0, 0.8, 0.58), "sun_e": 2.9, "amb": Color(0.42, 0.49, 0.56), "amb_e": 1.75, "amb_sky": 0.32,
	"zen": Color(0.24, 0.24, 0.19), "hor": Color(0.6, 0.6, 0.42), "band": Color(0.74, 0.7, 0.4), "glow": Color(1.0, 0.82, 0.52),
	"cl_lit": Color(0.62, 0.58, 0.44), "cl_dark": Color(0.15, 0.15, 0.13), "ridge": Color(0.42, 0.42, 0.31), "ground": Color(0.18, 0.17, 0.12),
	"fog": Color(0.48, 0.5, 0.36), "fog_sun": 0.07, "fog_b": 28.0, "fog_e": 560.0, "fog_d": 0.88, "vol_d": 0.0015, "exp": 1.0, "cover": 0.5, "disk": 9.0}
const _K_NOON := {"sun": Color(1.0, 0.88, 0.68), "sun_e": 3.1, "amb": Color(0.44, 0.51, 0.57), "amb_e": 1.85, "amb_sky": 0.32,
	"zen": Color(0.26, 0.27, 0.2), "hor": Color(0.64, 0.64, 0.43), "band": Color(0.76, 0.73, 0.4), "glow": Color(1.0, 0.88, 0.58),
	"cl_lit": Color(0.6, 0.58, 0.45), "cl_dark": Color(0.15, 0.155, 0.13), "ridge": Color(0.45, 0.46, 0.33), "ground": Color(0.2, 0.19, 0.14),
	"fog": Color(0.5, 0.52, 0.37), "fog_sun": 0.06, "fog_b": 30.0, "fog_e": 580.0, "fog_d": 0.88, "vol_d": 0.001, "exp": 1.0, "cover": 0.5, "disk": 10.0}
const _K_GOLDEN := {"sun": Color(1.0, 0.67, 0.4), "sun_e": 2.6, "amb": Color(0.32, 0.42, 0.6), "amb_e": 1.7, "amb_sky": 0.18,
	"zen": Color(0.15, 0.14, 0.12), "hor": Color(0.66, 0.56, 0.33), "band": Color(0.8, 0.66, 0.32), "glow": Color(1.0, 0.6, 0.26),
	"cl_lit": Color(0.9, 0.56, 0.3), "cl_dark": Color(0.15, 0.11, 0.1), "ridge": Color(0.4, 0.32, 0.23), "ground": Color(0.16, 0.12, 0.08),
	"fog": Color(0.44, 0.42, 0.34), "fog_sun": 0.16, "fog_b": 26.0, "fog_e": 520.0, "fog_d": 0.89, "vol_d": 0.002, "exp": 1.0, "cover": 0.5, "disk": 7.0}
const _K_SUNSET := {"sun": Color(1.0, 0.5, 0.3), "sun_e": 1.45, "amb": Color(0.25, 0.32, 0.54), "amb_e": 1.8, "amb_sky": 0.12,
	"zen": Color(0.06, 0.055, 0.07), "hor": Color(0.46, 0.3, 0.22), "band": Color(0.66, 0.38, 0.2), "glow": Color(1.0, 0.44, 0.2),
	"cl_lit": Color(0.7, 0.34, 0.22), "cl_dark": Color(0.07, 0.06, 0.08), "ridge": Color(0.22, 0.16, 0.13), "ground": Color(0.08, 0.06, 0.05),
	"fog": Color(0.24, 0.22, 0.23), "fog_sun": 0.13, "fog_b": 22.0, "fog_e": 440.0, "fog_d": 0.91, "vol_d": 0.004, "exp": 1.12, "cover": 0.5, "disk": 5.0}
const _K_DUSK := {"sun": Color(0.6, 0.5, 0.7), "sun_e": 0.1, "amb": Color(0.28, 0.32, 0.44), "amb_e": 1.1, "amb_sky": 0.25,
	"zen": Color(0.012, 0.016, 0.024), "hor": Color(0.09, 0.08, 0.08), "band": Color(0.15, 0.12, 0.08), "glow": Color(0.3, 0.16, 0.1),
	"cl_lit": Color(0.11, 0.08, 0.08), "cl_dark": Color(0.015, 0.016, 0.02), "ridge": Color(0.04, 0.04, 0.04), "ground": Color(0.02, 0.02, 0.018),
	"fog": Color(0.06, 0.06, 0.06), "fog_sun": 0.2, "fog_b": 14.0, "fog_e": 280.0, "fog_d": 0.95, "vol_d": 0.008, "exp": 1.6, "cover": 0.5, "disk": 2.0}
const _KEYS := [[0.0, _K_NIGHT], [4.7, _K_NIGHT], [5.7, _K_PREDAWN], [6.7, _K_DAWN], [8.6, _K_MORNING], [12.5, _K_NOON],
	[16.2, _K_NOON], [17.9, _K_GOLDEN], [19.3, _K_SUNSET], [20.4, _K_DUSK], [21.4, _K_NIGHT], [24.0, _K_NIGHT]]

static func _palette(t: float) -> Dictionary:
	var i := 0
	while i < _KEYS.size() - 2 and float(_KEYS[i + 1][0]) <= t:
		i += 1
	var t0: float = _KEYS[i][0]
	var t1: float = _KEYS[i + 1][0]
	var k := _smooth(0.0, 1.0, clampf((t - t0) / maxf(0.001, t1 - t0), 0.0, 1.0))
	var a: Dictionary = _KEYS[i][1]
	var c: Dictionary = _KEYS[i + 1][1]
	var out := {}
	for key in a:
		if a[key] is Color:
			out[key] = (a[key] as Color).lerp(c[key], k)
		else:
			out[key] = lerpf(float(a[key]), float(c[key]), k)
	return out

func _environment() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = _sky_shader()
	var cn := FastNoiseLite.new()
	cn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	cn.fractal_octaves = 5
	cn.frequency = 0.006
	var ct := NoiseTexture2D.new()
	ct.width = 512
	ct.height = 512
	ct.seamless = true
	ct.noise = cn
	sky_mat.set_shader_parameter("cloud_tex", ct)
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.sky = sky
	# ambient: a cold, fairly weak fill so shade reads cool and deep against the warm
	# sun, with only part of the sour sky bleeding in
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.3
	env.ambient_light_color = Color(0.44, 0.51, 0.57)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# filmic: AgX rolls the sun-blown highlights off instead of clipping them
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.tonemap_agx_white = 12.0
	env.tonemap_agx_contrast = 1.42
	# distance haze: clear up close, the valley drowns in it in layers further out
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 28.0
	env.fog_depth_end = 520.0
	env.fog_depth_curve = 0.78
	env.fog_density = 0.92
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 0.3
	env.fog_sun_scatter = 0.3
	# restrained glow: only lamps, fires, neon and the sun's core bloom
	env.glow_enabled = true
	env.glow_intensity = 0.38
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.25
	env.glow_hdr_scale = 1.6
	# a hot pixel (an eye, a bare bulb) blooms a little, never into a white ball
	env.glow_hdr_luminance_cap = 3.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.set("glow_levels/1", 0.35)
	env.set("glow_levels/2", 0.7)
	env.set("glow_levels/3", 0.3)
	env.set("glow_levels/4", 0.05)
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.0
	env.adjustment_saturation = 1.0
	env.adjustment_color_correction = _grade_lut()
	var q: String = UITheme.settings.get("quality", "high")
	env.ssao_enabled = q != "low"
	env.ssao_radius = 1.6
	env.ssao_intensity = 2.6
	env.ssao_power = 1.7
	env.ssao_detail = 0.6
	env.ssao_horizon = 0.06
	env.ssao_light_affect = 0.32
	env.ssil_enabled = q == "high"
	env.ssil_radius = 4.0
	env.ssil_intensity = 0.9
	env.ssr_enabled = q == "high"
	env.ssr_max_steps = 48
	env.ssr_fade_out = 1.5
	env.sdfgi_enabled = false
	# a thin volumetric layer: sun shafts, lamp pools at night; the rest is depth fog
	env.volumetric_fog_enabled = q == "high"
	env.volumetric_fog_density = 0.002
	env.volumetric_fog_length = 110.0
	env.volumetric_fog_anisotropy = 0.5
	env.volumetric_fog_ambient_inject = 0.12
	env.volumetric_fog_sky_affect = 0.0
	env.volumetric_fog_gi_inject = 0.0
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 140.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_split_1 = 0.16
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.85
	sun.light_angular_distance = 0.55
	sun.shadow_blur = 1.1
	sun.shadow_normal_bias = 1.2
	sun.light_specular = 0.8
	sun.light_volumetric_fog_energy = 1.0
	add_child(sun)

var _under_k := 0.0
var _adapt := 1.0
func update_lighting(delta: float) -> void:
	var t := GameData.time_of_day()
	var day_k := daylight()
	var under := 0.0
	if player != null and is_instance_valid(player):
		var z := zone_at(player.global_position)
		under = 0.75 if z == "mall" else (1.0 if z in ["sublevel", "lab"] else 0.0)
	_under_k = move_toward(_under_k, under, delta * 1.5) if delta > 0.0 else under
	var pal := _palette(t)
	# sun: rises in the east (+x), crosses the south (+z) low, sets in the west. It never
	# climbs high, so shadows rake all day. The moon takes over at night.
	var sun_up := t >= 5.5 and t <= 20.5
	var arc := clampf((t - 5.5) / 15.0, 0.0, 1.0) if sun_up else fmod((t + 24.0 - 20.5), 24.0) / 9.0
	var elev := sin(arc * PI) * deg_to_rad(38.0 if sun_up else 44.0) + deg_to_rad(3.0)
	var yaw := lerpf(deg_to_rad(105.0), deg_to_rad(-105.0), arc) if sun_up else lerpf(deg_to_rad(80.0), deg_to_rad(-60.0), arc)
	sun.rotation = Vector3(-elev, yaw, 0.0)
	# the light fades out as it nears the horizon so the sun/moon hand-over is invisible
	var horizon_k := _smooth(0.0, 0.09, sin(arc * PI))
	sun.light_color = pal.sun
	sun.light_energy = float(pal.sun_e) * horizon_k * (1.0 - _under_k)
	sun.shadow_enabled = _under_k < 0.9
	sky_mat.set_shader_parameter("zenith_color", pal.zen)
	sky_mat.set_shader_parameter("horizon_color", pal.hor)
	sky_mat.set_shader_parameter("band_color", pal.band)
	sky_mat.set_shader_parameter("glow_color", (pal.glow as Color) * lerpf(0.3, 1.0, horizon_k))
	sky_mat.set_shader_parameter("ground_color", pal.ground)
	sky_mat.set_shader_parameter("cloud_lit", pal.cl_lit)
	sky_mat.set_shader_parameter("cloud_dark", pal.cl_dark)
	sky_mat.set_shader_parameter("ridge_color", pal.ridge)
	for wm in Shaders.sky_waters:
		wm.set_shader_parameter("sky_hor", pal.hor)
		wm.set_shader_parameter("sky_zen", (pal.zen as Color).lerp(pal.hor, 0.35))
	sky_mat.set_shader_parameter("sun_tint", pal.sun)
	sky_mat.set_shader_parameter("disk_energy", float(pal.disk) * horizon_k)
	sky_mat.set_shader_parameter("cover", pal.cover)
	sky_mat.set_shader_parameter("sky_energy_multiplier", 1.0)
	sky_mat.set_shader_parameter("night_k", 1.0 - day_k)
	# fill light: cold and neutral by day, deep blue at night
	var amb := float(pal.amb_e) * (1.0 - _under_k * 0.6)
	if GameData.form == "vampire" or GameData.form == "wolf":
		amb = maxf(amb, 0.6)
	env.ambient_light_energy = amb
	env.ambient_light_color = pal.amb
	env.ambient_light_sky_contribution = float(pal.amb_sky) * (1.0 - _under_k * 0.7)
	# eyes adapt: indoors and underground the exposure opens up, so stepping back out
	# into the haze is bright for a moment
	var adapt_to := 1.0 + (0.3 if _covered else 0.0) + _under_k * 0.25
	_adapt = lerpf(_adapt, adapt_to, 1.0 - exp(-delta * 1.6)) if delta > 0.0 else adapt_to
	env.tonemap_exposure = float(pal.exp) * _adapt
	# the haze: near stays clear, distance stacks up in the toxic colour of the horizon
	env.fog_light_color = (pal.fog as Color).lerp(Color(0.02, 0.02, 0.025), _under_k)
	env.fog_sun_scatter = float(pal.fog_sun) * horizon_k * (1.0 - _under_k)
	env.fog_depth_begin = lerpf(float(pal.fog_b), 4.0, _under_k)
	env.fog_depth_end = lerpf(float(pal.fog_e), 110.0, _under_k)
	env.fog_density = lerpf(float(pal.fog_d), 0.9, _under_k)
	var fc: Color = pal.fog
	env.volumetric_fog_albedo = Color(fc.r, fc.g, fc.b).lerp(Color(0.8, 0.8, 0.72), 0.5)
	env.volumetric_fog_emission = Color(fc.r, fc.g, fc.b) * 0.02 * (1.0 - _under_k)
	env.volumetric_fog_density = lerpf(float(pal.vol_d), 0.013, _under_k)
	if b != null and b.mats.has("windows"):
		(b.mats["windows"] as StandardMaterial3D).emission_energy_multiplier = lerpf(1.5, 0.0, day_k)

# ================= runtime =================
func _process(delta: float) -> void:
	if not _built:
		return
	update_lighting(delta)
	# flickering lamps: ~20 Hz is plenty for a buzz, and only the ones near the player
	_flick_t -= delta
	if _flick_t <= 0.0:
		_flick_t = 0.05
		var cp := player.global_position if player != null and is_instance_valid(player) else Vector3.ZERO
		for f in _flicker:
			var fl := f.l as Light3D
			if is_instance_valid(fl) and fl.global_position.distance_squared_to(cp) < 5625.0:
				fl.light_energy = float(f.base) * randf_range(0.75, 1.15)
	_sign_flicker(delta)
	if player == null or not is_instance_valid(player):
		return
	_lazy_t -= delta
	if _lazy_t <= 0.0:
		_lazy_t = 0.4
		_lazy_tick()
		_seen_tick()
	_covered_t -= delta
	if _covered_t <= 0.0:
		_covered_t = 0.5
		var head := player.global_position + Vector3(0, 1.7, 0)
		var q := PhysicsRayQueryParameters3D.create(head, head + Vector3(0, 40, 0), 1 | 2)
		_covered = not get_world_3d().direct_space_state.intersect_ray(q).is_empty()
		# home: through the gate and inside the walls. That is the moment Haven pays what it owes
		# (Journey.collect) and "get your haul home" is done, not 13 m short of the gate.
		var hm := in_walls(player.global_position)
		if hm != home:
			home = hm
			if hm:
				Journey.event("zone_haven")
	if _beacon_dyn:
		_beacon_t -= delta
		if _beacon_t <= 0.0:
			_beacon_t = 1.0
			_beacon_update()
	_poi_t -= delta
	if _poi_t <= 0.0:
		_poi_t = 1.0
		var pp := player.global_position
		for p in pois:
			if (p.pos as Vector3).distance_to(pp) < float(p.r):
				GameData.discover(p.id, p.title, int(p.xp))
		var z := zone_at(pp)
		if z != zone_name and z != "haven":
			Journey.event("zone_" + z)      # "zone_haven" is fired by coming home, above
		zone_name = z
		match z:
			"mall", "sublevel": SFX.ambience("amb_mall", -16.0)
			"lab": SFX.ambience("amb_lab", -14.0)
			_: SFX.ambience("amb_night" if GameData.is_night() else "amb_day", -20.0)

# Lit signs on failing power: long steady stretches, then a stutter of drop-outs; the
# worse the sign ("bad"), the more often it stutters. Only touched on a state change.
func _sign_flicker(delta: float) -> void:
	if b == null:
		return
	for s in b.signs:
		s.t = float(s.t) - delta
		if float(s.t) > 0.0:
			continue
		var lit := not bool(s.lit)
		if not lit:
			s.t = randf_range(0.04, 0.16) if randf() < 0.8 else randf_range(0.4, 1.4)
		elif randf() < float(s.bad) * 0.5:
			s.t = randf_range(0.03, 0.12)    # stutter: back on just long enough to drop again
		else:
			s.t = randf_range(1.5, 9.0) / float(s.bad)
		s.lit = lit
		var col: Color = s.on if lit else s.off
		for l in s.l:
			(l as Label3D).modulate = col
		if s.light != null:
			(s.light as OmniLight3D).light_energy = float(s.base) if lit else 0.0

func _build_player() -> void:
	player = Player.new()
	add_child(player)
	if GameData.has_position and GameData.player_pos.y > -60.0:
		player.teleport(GameData.player_pos + Vector3(0, 0.3, 0), GameData.player_yaw)
	else:
		player.teleport(spawn_point(), SPAWN_YAW)
	var dbg := OS.get_environment("RT_DEBUG_SPAWN")
	match dbg:
		"plaza": player.teleport(Vector3(0, 0.5, -36), PI * 0.0)
		"mall": player.teleport(Vector3(-3, MALL_Y + 0.5, -66), 0.0)
		"atrium": player.teleport(Vector3(0, MALL_Y + 0.5, -66), 0.0)
		"sublevel": player.teleport(Vector3(-45, MALL_Y - 5.5, -108), 0.0)
		"military": player.teleport(MILITARY + Vector3(-60, 0.5, 0), -PI * 0.5)
		"lab": player.teleport(Vector3(MILITARY.x + 10, LAB_Y + 0.5, MILITARY.z - 10), 0.0)
		"raiders": player.teleport(RAIDERS + Vector3(-36, 0.5, 0), -PI * 0.5)   # yaw -PI/2 faces +x, into the yard
		"forest": player.teleport(LAKE + Vector3(0, 0.5, -LAKE_R - 6), -0.42)   # up the shore, into the old forest
		"downtown": player.teleport(Vector3(36, 0.5, 25), PI * 0.5)   # mid-street on z = 25, looking west down it
		"haven_gate": player.teleport(HAVEN + Vector3(-4, 0.4, -10), 0.35)
		"garage": player.teleport(Vector3(63, 7.4, -50), -0.6)
		"meridian": player.teleport(Vector3(-69, 20.4, -45), -1.2)
		"street": player.teleport(Vector3(-50, 0.5, 2.0), PI * 0.5)
		"hotel": player.teleport(Vector3(-25, 0.6, 20.0), 0.0)
		"corridor": player.teleport(Vector3(-20, 4.5, 2.5), PI * 0.5)
		"room": player.teleport(Vector3(-17, 4.5, 6.0), PI)
		"vent": player.teleport(Vector3(-16, 0.4, 2.5), -PI * 0.5)
		"stairs": player.teleport(Vector3(-38.6, 4.5, 4.4), -PI * 0.5)
		"skybridge": player.teleport(Vector3(-6.0, 12.9, 5.9), -PI * 0.5)
		"roof": player.teleport(Vector3(-120, 17.5, -55), PI * 0.25)
		"church": player.teleport(Vector3(125, 0.6, -25), 0.0)
		"cannery": player.teleport(Vector3(120, 0.6, 28), PI)
		"freeway": player.teleport(Vector3(-40, 9.5, -190), -PI * 0.5)
		"river": player.teleport(Vector3(0, 1.0, 50), 0.0)
		"hills": player.teleport(Vector3(-160, 3.0, -120), PI * 0.75)
		"gas": player.teleport(GAS + Vector3(-20, 0.5, 6), -1.3)
		"east_gate": player.teleport(HAVEN + Vector3(27, 0.4, -3.5), -PI * 0.5)
		"gas_road": player.teleport(HAVEN + Vector3(41, 0.5, 0), -PI * 0.5)
		"yard": player.teleport(HAVEN + Vector3(0, 0.4, 8), 0.0)
		"cabin": player.teleport(Vector3(-206, height(-206, 160) + 0.5, 160), 2.6 + PI * 0.5)
		"dock": player.teleport(Vector3(LAKE.x + 4, height(LAKE.x + 4, LAKE.z + LAKE_R + 7) + 0.6, LAKE.z + LAKE_R + 7), 0.0)
	if OS.get_environment("RT_DEBUG_SWARM") != "":
		# dev: a ring of hostile walkers/runners closing in (perf testing)
		var n := OS.get_environment("RT_DEBUG_SWARM").to_int()
		for i in n:
			var a := TAU * i / maxf(1.0, n)
			var sp := player.global_position + Vector3(cos(a), 0, sin(a)) * (9.0 + (i % 3) * 3.0)
			sp.y = height(sp.x, sp.z) + 0.4
			var m := spawn_monster("runner" if i % 3 == 0 else "walker", sp, 3, {"leash": 200.0})
			m._engage(player)
	if OS.get_environment("RT_DEBUG_ZOO") != "":
		# dev: a frozen line-up of every body type in front of the player
		var kinds := OS.get_environment("RT_DEBUG_ZOO").split(",")
		var fwd := -player.global_transform.basis.z
		var right := player.global_transform.basis.x
		for i in kinds.size():
			var p := player.global_position + fwd * 7.0 + right * (i - (kinds.size() - 1) * 0.5) * 3.2
			p.y = height(p.x, p.z) + 0.1
			var m := spawn_monster(kinds[i], p, 1, {"dormant": true})
			m.rotation.y = player.rotation.y + PI
			m.set_physics_process(false)
			m.state = "dormant"
	if OS.get_environment("RT_DEBUG_PITCH") != "":
		player.pitch = OS.get_environment("RT_DEBUG_PITCH").to_float()
	if OS.get_environment("RT_DEBUG_YAW") != "":
		player.rotation.y = OS.get_environment("RT_DEBUG_YAW").to_float()
	if OS.get_environment("RT_DEBUG_ENCOUNTER") != "":
		_debug_encounter.call_deferred()
	hud = GameHUD.new()
	hud.player = player
	hud.world = self
	add_child(hud)
	if not GameData.journey_changed.is_connected(_beacon_update):
		GameData.journey_changed.connect(_beacon_update)
	Journey.begin.call_deferred()
	if OS.get_environment("RT_DEBUG_JOURNEY") != "":
		_debug_journey.call_deferred()

# dev: RT_DEBUG_ENCOUNTER=<composition>[:<level>[:<metres>]] casts one of the Director's
# compositions (Director.ENCOUNTERS) in front of the survivor, side-on, 16 m off unless told
# otherwise: unaware and LIVE (RT_DEBUG_ZOO is the frozen line-up). Each member is logged.
func _debug_encounter() -> void:
	for i in 4:
		await get_tree().physics_frame
	var tok := OS.get_environment("RT_DEBUG_ENCOUNTER").split(":")
	var lvl := tok[1].to_int() if tok.size() > 1 and tok[1] != "" else -1
	var d := tok[2].to_float() if tok.size() > 2 else 16.0
	var at := player.global_position - player.global_transform.basis.z * d
	var mons := Director.enc_spawn(self, tok[0], at, player.rotation.y + PI * 0.5, lvl, {"props": true})
	for m in mons:
		print("ENC %s: %s L%d as %s at (%.1f, %.1f, %.1f)" % [tok[0], m.kind, m.level, Director.role_of(m), m.global_position.x, m.global_position.y, m.global_position.z])
	if mons.is_empty():
		print("ENC %s: nothing spawned. Compositions: %s" % [tok[0], ", ".join(Director.ENCOUNTERS)])

# A new survivor wakes by their bunk in Haven's bunkhouse, facing the stash and the door out to
# the yard (yaw 0 looks north, +yaw turns left/west).
const SPAWN_YAW := 0.95
func spawn_point() -> Vector3:
	return HAVEN + Vector3(21.5, 0.4, 22.5)

func nearest_loot(pos: Vector3, fwd: Vector3, r: float) -> Object:
	var best: Object = null
	var bd := r
	for l in get_tree().get_nodes_in_group("loot"):
		var lp := l as Node3D
		var to := lp.global_position - pos
		to.y *= 0.5
		var d := to.length()
		if d > bd:
			continue
		var flat := Vector3(to.x, 0, to.z)
		if d > 0.8 and flat.length() > 0.01 and fwd.dot(flat.normalized()) < 0.2:
			continue
		bd = d
		best = l
	return best

# ================= fishing & campfires =================
func fishing_spot(from: Vector3, dir: Vector3) -> Vector3:
	if dir.y > -0.04:
		return Vector3.INF
	var t := (WATER_Y - from.y) / dir.y
	if t <= 0.0 or t > 14.0:
		return Vector3.INF
	var p := from + dir * t
	if Vector2(p.x - LAKE.x, p.z - LAKE.z).length() < LAKE_R - 2.0 or (river_dist(p.x, p.z) < 7.5 and height(p.x, p.z) < WATER_Y - 0.6):
		return p
	return Vector3.INF

func show_bobber(p: Vector3) -> void:
	clear_bobber()
	bobber = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.06
	sm.height = 0.12
	bobber.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.2, 0.15)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.3, 0.2)
	m.emission_energy_multiplier = 1.5
	bobber.material_override = m
	add_child(bobber)
	bobber.global_position = p + Vector3(0, 0.04, 0)

func bob_bobber() -> void:
	if bobber != null and is_instance_valid(bobber):
		var t := bobber.create_tween()
		t.tween_property(bobber, "position:y", bobber.position.y - 0.12, 0.08)
		t.tween_property(bobber, "position:y", bobber.position.y, 0.2)

func clear_bobber() -> void:
	if bobber != null and is_instance_valid(bobber):
		bobber.queue_free()
	bobber = null

func spawn_campfire(p: Vector3) -> void:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 2, 0), p + Vector3(0, -6, 0), 1 | 2)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var pos := p if hit.is_empty() else (hit.position as Vector3)
	var it := Interactable.new().setup("campfire", 1)
	add_child(it)
	it.global_position = pos
	get_tree().create_timer(900.0).timeout.connect(func():
		if is_instance_valid(it):
			it.queue_free())

func fade_flash(col: Color, dur: float) -> void:
	if hud != null:
		hud.flash_screen(col, dur)

# ================= graves, revenants, vehicles =================
func _spawn_graves() -> void:
	for g in GameData.world.get("graves", []):
		var pa: Array = g.get("pos", [0, 0, 0])
		var pos := Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
		var curse: String = g.get("curse", "")
		if curse != "":
			var kind := "brute" if curse == "rot" else ("werewolf" if curse == "wolf" else "vampire")
			var lvl := maxi(int(g.get("level", 1)) + 2, zone_level(pos))
			var m := spawn_monster(kind, pos + Vector3(0, 0.5, 0), lvl, {"revenant": g, "name": "%s the Risen" % g.get("name", "Survivor"),
				"hp_mul": 2.2, "dmg_mul": 1.35, "xp_mul": 3.0, "leash": 25.0})
			m.died.connect(func(mm: Monster, _info: Dictionary):
				g["curse"] = ""
				g["pos"] = [mm.global_position.x, mm.global_position.y, mm.global_position.z]
				GameData.save_world()
				_place_grave(g, mm.global_position)
				GameData.banner("LAID TO REST", "%s won't rise again. Their gear is yours." % g.get("name", "Survivor"), Color(0.6, 1.0, 0.7)))
		else:
			_place_grave(g, pos)

func _place_grave(g: Dictionary, pos: Vector3) -> void:
	var it := Interactable.new().setup("grave", 1, {"data": g})
	add_child(it)
	it.global_position = pos

func _spawn_vehicles() -> void:
	var saved: Array = GameData.world.get("vehicles", [])
	if saved.is_empty():
		saved = [
			{"pos": [24.0, 0.8, 166.0], "yaw": PI * 0.5, "fuel": 60.0, "hp": 400.0, "color": 0},
			{"pos": [GAS.x + 6.0, 0.8, GAS.z - 8.0], "yaw": 1.2, "fuel": 25.0, "hp": 300.0, "color": 1},
			{"pos": [MILITARY.x - 30.0, 0.8, MILITARY.z], "yaw": -PI * 0.5, "fuel": 80.0, "hp": 500.0, "color": 2},
		]
	for i in saved.size():
		var s: Dictionary = saved[i]
		var v := Vehicle.new()
		v.index = i
		v.fuel = float(s.get("fuel", 50.0))
		v.hp = float(s.get("hp", 400.0))
		v.paint = int(s.get("color", 0))
		add_child(v)
		var pa: Array = s.get("pos", [0, 1, 0])
		v.global_position = Vector3(float(pa[0]), float(pa[1]) + 0.4, float(pa[2]))
		v.rotation.y = float(s.get("yaw", 0.0))

func save_vehicles() -> void:
	var out := []
	for v in get_tree().get_nodes_in_group("vehicle"):
		var vv := v as Vehicle
		out.append({"pos": [vv.global_position.x, vv.global_position.y, vv.global_position.z], "yaw": vv.rotation.y,
			"fuel": vv.fuel, "hp": vv.hp, "color": vv.paint})
	GameData.world["vehicles"] = out

# ================= navigation =================
func _bake_nav() -> void:
	var map := get_world_3d().navigation_map
	NavigationServer3D.map_set_cell_size(map, 0.3)
	NavigationServer3D.map_set_cell_height(map, 0.25)
	var boxes := [
		AABB(Vector3(-140, -26, -215), Vector3(280, 100, 265)),
		AABB(Vector3(-48, -3, 122), Vector3(96, 24, 92)),
		AABB(Vector3(160, -28, -270), Vector3(110, 60, 110)),
		AABB(Vector3(190, -3, 60), Vector3(90, 24, 90)),
		# the first run: the road east of Haven and Last Chance Gas. Without a mesh here, anything
		# chasing the survivor round the mini-mart was sent to the nearest island instead (Haven)
		AABB(Vector3(48, -3, 146), Vector3(100, 24, 68)),
	]
	_nav_pending = boxes.size()
	for bx in boxes:
		var nr := NavigationRegion3D.new()
		var nm := NavigationMesh.new()
		nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
		nm.geometry_collision_mask = 1 | 2
		nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
		nm.geometry_source_group_name = "navsrc"
		nm.filter_baking_aabb = bx
		nm.cell_size = 0.3
		nm.cell_height = 0.25
		nm.agent_radius = 0.6
		nm.agent_height = 1.75
		nm.agent_max_climb = 0.5
		nm.agent_max_slope = 46.0
		nm.region_min_size = 4.0
		nr.navigation_mesh = nm
		add_child(nr)
		nr.bake_finished.connect(func():
			_nav_pending -= 1
			if _nav_pending <= 0:
				nav_ready = true)
		if OS.get_environment("RT_NO_NAV") == "1":
			_nav_pending -= 1
			continue
		nr.bake_navigation_mesh(true)
