extends RigidBody3D
# A dropped item: a small physics prop built per item type (ammo tin, food can, med kit, cloth
# bundle, weapon case, glowing shard...), a rarity-colored light beam (Uncommon+ gear), a small
# stencil name tag up close, and auto-pickup for ammo, bolts and Glowshards.

class_name LootPickup

var entry := {}
var freeze_on_spawn := false
var taken := false
var _label: Label3D
var _check_t := 0.0
var _age := 0.0
var _auto := false
var _col := Color(1, 1, 1)
var _top := 0.2              # height of the prop's top, the tag floats just above it
var _grounded := false       # first physics tick pulls a drop launched at chest height down
var _lbl_a := 0.0            # eased label alpha
var _lbl_want := 0.0         # set by the shared ranking pass
var _lbl_lift := 0.0         # extra height when another label sits close by
static var _rank_ms := 0
static var _mats := {}
static var _meshes := {}
const LABEL_MAX := 2         # only the nearest couple of drops carry a name tag
const LABEL_NEAR := 2.5      # full strength inside this, gone by LABEL_FAR
const LABEL_FAR := 4.5
const LABEL_CONE := 0.16     # radians around the crosshair where a tag is dimmed out of the fight

func _ready() -> void:
	add_to_group("loot")
	collision_layer = 8
	collision_mask = 1 | 2
	mass = 1.5
	angular_damp = 2.0
	linear_damp = 0.4
	var id: String = entry.get("id", "scrap")
	var t := ItemDB.item_type(id)
	_auto = t == "ammo" or t == "currency"
	var r := int(entry.get("rarity", 0))
	var col: Color = ItemDB.rarity_color(r) if ItemDB.is_unique(id) else Color(0.92, 0.84, 0.6)
	_col = col
	var size := _build_prop(id, t, col)
	_top = size.y
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position.y = size.y * 0.5
	add_child(cs)
	if ItemDB.is_unique(id) and r >= 1:
		_beam(col, r)
	_label = Label3D.new()
	var nm := ItemDB.display_name(entry)
	if nm.length() > 22:
		nm = nm.substr(0, 21) + "."
	var cnt := int(entry.get("count", 1))
	if cnt > 1:
		nm += " x%d" % cnt
	if ItemDB.is_unique(id):
		nm += "  LV%d" % int(entry.get("level", 1))
	_label.text = nm.to_upper()
	_label.font = WastelandArt.font_header()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	# a fixed on-screen size (about 13 px caps), so a tag never balloons across the view up close
	_label.fixed_size = true
	_label.pixel_size = 0.0009
	_label.font_size = 28
	_label.outline_size = 7
	_label.modulate = Color(col.r, col.g, col.b, 0.0)
	_label.outline_modulate = Color(0.02, 0.02, 0.015, 0.0)
	_label.position = Vector3(0, _top + 0.16, 0)
	_label.visibility_range_end = LABEL_FAR + 1.0
	_label.visible = false
	_label.no_depth_test = false
	_label.render_priority = 4
	add_child(_label)
	if freeze_on_spawn:
		freeze = true
		_grounded = true

# ---------------------------------------------------------------- props
# Shared materials and meshes (a drop is 2-5 small mesh instances; nothing is rebuilt per drop).
static func _mat(key: String) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	var c := Color(0.5, 0.48, 0.42)
	var rough := 0.8
	var metal := 0.0
	var glow := Color(0, 0, 0)
	match key:
		"olive": c = Color(0.27, 0.29, 0.17); rough = 0.65; metal = 0.35
		"olive_dark": c = Color(0.16, 0.17, 0.11); rough = 0.6; metal = 0.4
		"stencil": c = Color(0.78, 0.66, 0.3); rough = 0.8
		"tin": c = Color(0.58, 0.56, 0.52); rough = 0.42; metal = 0.75
		"rust": c = Color(0.38, 0.2, 0.11); rough = 0.9; metal = 0.25
		"label_red": c = Color(0.6, 0.16, 0.1); rough = 0.85
		"label_bean": c = Color(0.72, 0.52, 0.24); rough = 0.85
		"bag": c = Color(0.82, 0.62, 0.12); rough = 0.35; metal = 0.3
		"bag_band": c = Color(0.62, 0.12, 0.08); rough = 0.4; metal = 0.2
		"meat": c = Color(0.44, 0.17, 0.12); rough = 0.55
		"jerky": c = Color(0.3, 0.16, 0.08); rough = 0.75
		"fruit": c = Color(0.55, 0.1, 0.07); rough = 0.45
		"paper": c = Color(0.74, 0.7, 0.6); rough = 0.95
		"mre": c = Color(0.42, 0.34, 0.22); rough = 0.85
		"glass": c = Color(0.36, 0.48, 0.44); rough = 0.12; metal = 0.1
		"cap": c = Color(0.82, 0.8, 0.74); rough = 0.5
		"pill": c = Color(0.78, 0.42, 0.1); rough = 0.3
		"blood": c = Color(0.4, 0.03, 0.04); rough = 0.25
		"medwhite": c = Color(0.78, 0.77, 0.72); rough = 0.6
		"medred": c = Color(0.68, 0.06, 0.05); rough = 0.6
		"bandage": c = Color(0.82, 0.78, 0.7); rough = 0.95
		"serum": c = Color(0.3, 0.75, 0.4); rough = 0.15; glow = Color(0.2, 0.7, 0.3)
		"cloth": c = Color(0.5, 0.42, 0.32); rough = 1.0
		"cloth2": c = Color(0.33, 0.3, 0.26); rough = 1.0
		"twine": c = Color(0.62, 0.52, 0.32); rough = 1.0
		"plant": c = Color(0.3, 0.42, 0.26); rough = 0.9
		"fuel": c = Color(0.58, 0.1, 0.06); rough = 0.5; metal = 0.4
		"gun": c = Color(0.14, 0.14, 0.15); rough = 0.45; metal = 0.6
		"case": c = Color(0.12, 0.13, 0.12); rough = 0.7; metal = 0.1
		"latch": c = Color(0.55, 0.55, 0.52); rough = 0.35; metal = 0.85
		"wood": c = Color(0.36, 0.24, 0.14); rough = 0.85
		"grip": c = Color(0.08, 0.08, 0.08); rough = 0.9
		"vest": c = Color(0.3, 0.3, 0.24); rough = 0.95
		"vest_plate": c = Color(0.2, 0.21, 0.18); rough = 0.7; metal = 0.3
		"gold": c = Color(0.85, 0.65, 0.25); rough = 0.25; metal = 1.0
		"vinyl": c = Color(0.05, 0.05, 0.05); rough = 0.3
		"shard": c = Color(0.3, 0.95, 0.45); rough = 0.2; glow = Color(0.25, 1.0, 0.4)
		"crate": c = Color(0.4, 0.33, 0.22); rough = 0.9
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if glow != Color(0, 0, 0):
		m.emission_enabled = true
		m.emission = glow
		m.emission_energy_multiplier = 1.6
	if key == "glass" or key == "serum":
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = 0.75
	_mats[key] = m
	return m

static func _mesh(key: String) -> Mesh:
	if _meshes.has(key):
		return _meshes[key]
	var me: Mesh = null
	var p := key.split(":")
	var a := p[1].split_floats(",")
	match p[0]:
		"box":
			var b := BoxMesh.new()
			b.size = Vector3(a[0], a[1], a[2])
			me = b
		"cyl":
			var c := CylinderMesh.new()
			c.top_radius = a[0]
			c.bottom_radius = a[1]
			c.height = a[2]
			c.radial_segments = int(a[3])
			c.rings = 1
			me = c
		"sph":
			var s := SphereMesh.new()
			s.radius = a[0]
			s.height = a[0] * 2.0
			s.radial_segments = 10
			s.rings = 6
			me = s
		"prism":
			var pr := PrismMesh.new()
			pr.size = Vector3(a[0], a[1], a[2])
			me = pr
	_meshes[key] = me
	return me

func _part(mesh_key: String, mat_key: String, pos: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh(mesh_key)
	mi.material_override = _mat(mat_key)
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	add_child(mi)
	return mi

func _rarity_strip(col: Color, size: Vector3) -> void:
	var stripe := MeshInstance3D.new()
	var sb := BoxMesh.new()
	sb.size = Vector3(size.x + 0.008, 0.022, size.z * 0.5)
	stripe.mesh = sb
	var sm := StandardMaterial3D.new()
	sm.albedo_color = col
	sm.emission_enabled = true
	sm.emission = col
	sm.emission_energy_multiplier = 1.2
	stripe.material_override = sm
	stripe.position.y = size.y * 0.62
	add_child(stripe)

# Builds the prop on the body's origin (which sits at the prop's base) and returns its bounds.
func _build_prop(id: String, t: String, col: Color) -> Vector3:
	match t:
		"ammo":
			if id == "bolts":
				for i in 3:
					var x := (i - 1) * 0.028
					_part("cyl:0.007,0.007,0.34,5", "wood", Vector3(x, 0.012, 0.0), Vector3(PI * 0.5, 0, 0))
					_part("prism:0.022,0.04,0.004", "latch", Vector3(x, 0.012, -0.18), Vector3(-PI * 0.5, 0, 0))
				_part("box:0.09,0.03,0.03", "twine", Vector3(0, 0.014, 0.04))
				return Vector3(0.1, 0.03, 0.38)
			_part("box:0.26,0.13,0.12", "olive", Vector3(0, 0.065, 0))
			_part("box:0.27,0.025,0.13", "olive_dark", Vector3(0, 0.138, 0))
			_part("box:0.09,0.012,0.03", "latch", Vector3(0, 0.156, 0))
			_part("box:0.14,0.035,0.002", "stencil", Vector3(0.0, 0.07, 0.061))
			return Vector3(0.27, 0.16, 0.13)
		"food":
			match id:
				"chips":
					_part("box:0.17,0.05,0.23", "bag", Vector3(0, 0.025, 0), Vector3.ZERO, Vector3(1, 1, 1))
					_part("box:0.172,0.052,0.06", "bag_band", Vector3(0, 0.025, 0.02))
					_part("box:0.17,0.012,0.02", "bag_band", Vector3(0, 0.026, -0.12))
					return Vector3(0.17, 0.05, 0.25)
				"apple", "berries":
					_part("sph:0.045", "fruit" if id == "apple" else "plant", Vector3(0, 0.045, 0))
					return Vector3(0.09, 0.09, 0.09)
				"raw_meat", "cooked_meat", "raw_fish", "cooked_fish", "glow_carp", "jerky":
					var mk := "jerky" if id in ["jerky", "cooked_meat", "cooked_fish"] else "meat"
					_part("sph:0.08", mk, Vector3(0, 0.03, 0), Vector3(0, 0.4, 0), Vector3(1.0, 0.38, 1.5))
					_part("cyl:0.01,0.01,0.07,5", "bandage", Vector3(0.0, 0.03, -0.12), Vector3(PI * 0.5, 0, 0))
					return Vector3(0.16, 0.06, 0.26)
				"mre":
					_part("box:0.14,0.04,0.22", "mre", Vector3(0, 0.02, 0))
					_part("box:0.08,0.002,0.1", "paper", Vector3(0, 0.041, 0.02))
					return Vector3(0.14, 0.045, 0.22)
				_:
					_part("cyl:0.048,0.048,0.11,12", "tin", Vector3(0, 0.055, 0))
					_part("cyl:0.05,0.05,0.07,12", "label_bean" if id != "stew" else "label_red", Vector3(0, 0.055, 0))
					_part("cyl:0.044,0.044,0.004,12", "rust", Vector3(0, 0.111, 0))
					return Vector3(0.1, 0.115, 0.1)
		"drink":
			match id:
				"soda":
					_part("cyl:0.033,0.033,0.12,10", "label_red", Vector3(0, 0.06, 0))
					_part("cyl:0.028,0.033,0.01,10", "tin", Vector3(0, 0.124, 0))
					return Vector3(0.07, 0.13, 0.07)
				"blood_pack":
					_part("box:0.12,0.03,0.17", "blood", Vector3(0, 0.015, 0))
					_part("cyl:0.006,0.006,0.1,5", "glass", Vector3(0, 0.02, -0.12), Vector3(PI * 0.5, 0, 0))
					return Vector3(0.12, 0.035, 0.22)
				_:
					var cap := "rust" if id == "dirty_water" else "cap"
					_part("cyl:0.042,0.045,0.19,10", "glass", Vector3(0, 0.095, 0))
					_part("cyl:0.018,0.04,0.05,10", "glass", Vector3(0, 0.215, 0))
					_part("cyl:0.02,0.02,0.02,8", cap, Vector3(0, 0.25, 0))
					_part("cyl:0.046,0.046,0.06,10", "paper", Vector3(0, 0.09, 0))
					return Vector3(0.09, 0.26, 0.09)
		"med", "cure":
			match id:
				"bandage":
					_part("cyl:0.04,0.04,0.07,10", "bandage", Vector3(0, 0.04, 0), Vector3(0, 0, PI * 0.5))
					_part("box:0.05,0.004,0.06", "bandage", Vector3(0.0, 0.003, 0.05))
					return Vector3(0.08, 0.08, 0.12)
				"painkillers", "antibiotics", "rad_flush":
					_part("cyl:0.027,0.027,0.08,10", "pill" if id != "rad_flush" else "stencil", Vector3(0, 0.04, 0))
					_part("cyl:0.029,0.029,0.022,10", "cap", Vector3(0, 0.09, 0))
					return Vector3(0.06, 0.1, 0.06)
				"medkit":
					_part("box:0.26,0.11,0.18", "medwhite", Vector3(0, 0.055, 0))
					_part("box:0.1,0.004,0.03", "medred", Vector3(0, 0.112, 0))
					_part("box:0.03,0.004,0.1", "medred", Vector3(0, 0.112, 0))
					_part("box:0.1,0.022,0.02", "grip", Vector3(0, 0.12, -0.07))
					_part("box:0.262,0.02,0.182", "rust", Vector3(0, 0.012, 0))
					return Vector3(0.26, 0.13, 0.18)
				_:
					# serums and shots: a glowing vial with a cap and a needle guard
					_part("cyl:0.018,0.018,0.12,8", "serum", Vector3(0, 0.018, 0), Vector3(PI * 0.5, 0, 0))
					_part("cyl:0.02,0.02,0.025,8", "cap", Vector3(0, 0.018, 0.07), Vector3(PI * 0.5, 0, 0))
					_part("cyl:0.006,0.006,0.05,5", "latch", Vector3(0, 0.018, -0.085), Vector3(PI * 0.5, 0, 0))
					return Vector3(0.05, 0.04, 0.22)
		"currency":
			_part("prism:0.07,0.16,0.06", "shard", Vector3(0, 0.08, 0), Vector3(0, 0, 0.12))
			_part("prism:0.05,0.1,0.04", "shard", Vector3(0.05, 0.05, 0.02), Vector3(0.2, 0.6, -0.45))
			_part("prism:0.04,0.08,0.035", "shard", Vector3(-0.045, 0.04, -0.02), Vector3(-0.2, 1.2, 0.5))
			return Vector3(0.16, 0.16, 0.1)
		"material":
			match id:
				"cloth":
					_part("sph:0.1", "cloth", Vector3(0, 0.05, 0), Vector3(0, 0.3, 0), Vector3(1.3, 0.5, 0.95))
					_part("sph:0.07", "cloth2", Vector3(0.05, 0.08, 0.02), Vector3(0.3, 1.0, 0), Vector3(1.2, 0.45, 0.9))
					_part("cyl:0.088,0.088,0.022,10", "twine", Vector3(0, 0.05, 0), Vector3(0, 0, PI * 0.5), Vector3(1, 1, 0.55))
					return Vector3(0.26, 0.11, 0.2)
				"scrap", "weapon_parts":
					_part("box:0.2,0.012,0.14", "rust", Vector3(0, 0.02, 0), Vector3(0.15, 0.3, 0.1))
					_part("box:0.14,0.012,0.1", "tin", Vector3(0.03, 0.04, -0.02), Vector3(-0.3, -0.5, 0.2))
					_part("cyl:0.012,0.012,0.16,6", "gun" if id == "weapon_parts" else "rust", Vector3(-0.03, 0.035, 0.03), Vector3(PI * 0.5, 0.7, 0))
					if id == "weapon_parts":
						_part("box:0.05,0.04,0.08", "gun", Vector3(0.05, 0.04, 0.04), Vector3(0, 0.4, 0))
					return Vector3(0.22, 0.06, 0.18)
				"fuel_can":
					_part("box:0.22,0.28,0.1", "fuel", Vector3(0, 0.14, 0))
					_part("box:0.1,0.03,0.04", "fuel", Vector3(-0.03, 0.3, 0))
					_part("cyl:0.016,0.016,0.05,6", "latch", Vector3(0.08, 0.3, 0), Vector3(0, 0, -0.5))
					_part("box:0.18,0.03,0.105", "rust", Vector3(0, 0.14, 0))
					return Vector3(0.22, 0.32, 0.1)
				_:
					_part("sph:0.07", "plant", Vector3(0, 0.035, 0), Vector3.ZERO, Vector3(1.4, 0.5, 1.0))
					_part("cyl:0.03,0.03,0.02,8", "twine", Vector3(0, 0.035, 0), Vector3(0, 0, PI * 0.5))
					return Vector3(0.2, 0.07, 0.14)
		"throwable":
			match id:
				"molotov":
					_part("cyl:0.04,0.042,0.16,10", "glass", Vector3(0, 0.08, 0))
					_part("cyl:0.016,0.034,0.05,10", "glass", Vector3(0, 0.185, 0))
					_part("sph:0.03", "cloth", Vector3(0.01, 0.225, 0), Vector3.ZERO, Vector3(0.8, 1.4, 0.8))
					return Vector3(0.09, 0.25, 0.09)
				"noisemaker":
					_part("box:0.09,0.06,0.06", "tin", Vector3(0, 0.03, 0))
					_part("cyl:0.012,0.012,0.04,6", "label_red", Vector3(0.0, 0.08, 0.0))
					return Vector3(0.09, 0.1, 0.06)
				_:
					_part("sph:0.042", "olive", Vector3(0, 0.045, 0), Vector3.ZERO, Vector3(1, 1.2, 1))
					_part("cyl:0.016,0.016,0.03,6", "latch", Vector3(0, 0.105, 0))
					_part("box:0.012,0.06,0.016", "olive_dark", Vector3(0.035, 0.075, 0), Vector3(0, 0, -0.2))
					return Vector3(0.09, 0.12, 0.09)
		"weapon":
			# a hard case: dark shell, a rim, two latches and a carry handle
			_part("box:0.2,0.09,0.72", "case", Vector3(0, 0.045, 0))
			_part("box:0.205,0.012,0.725", "olive_dark", Vector3(0, 0.06, 0))
			for z in [-0.2, 0.2]:
				_part("box:0.03,0.03,0.04", "latch", Vector3(0.102, 0.06, z))
			_part("box:0.02,0.02,0.12", "grip", Vector3(0.11, 0.08, 0.0))
			_rarity_strip(col, Vector3(0.2, 0.09, 0.72))
			return Vector3(0.2, 0.1, 0.72)
		"melee":
			_part("cyl:0.016,0.018,0.5,8", "wood", Vector3(0, 0.02, 0.06), Vector3(PI * 0.5, 0, 0))
			_part("cyl:0.02,0.02,0.12,8", "grip", Vector3(0, 0.02, 0.26), Vector3(PI * 0.5, 0, 0))
			_part("box:0.14,0.04,0.09", "rust", Vector3(0.02, 0.025, -0.22))
			_rarity_strip(col, Vector3(0.05, 0.03, 0.2))
			return Vector3(0.16, 0.05, 0.66)
		"armor":
			_part("box:0.36,0.07,0.3", "vest", Vector3(0, 0.035, 0))
			_part("box:0.24,0.03,0.2", "vest_plate", Vector3(0, 0.08, 0.0))
			for x in [-0.12, 0.12]:
				_part("box:0.05,0.012,0.32", "grip", Vector3(x, 0.072, 0))
			_rarity_strip(col, Vector3(0.36, 0.08, 0.3))
			return Vector3(0.36, 0.1, 0.3)
		"valuable":
			match id:
				"vinyl":
					_part("cyl:0.15,0.15,0.006,16", "vinyl", Vector3(0, 0.004, 0))
					_part("cyl:0.05,0.05,0.007,10", "label_red", Vector3(0, 0.005, 0))
					return Vector3(0.3, 0.02, 0.3)
				_:
					_part("box:0.08,0.04,0.08", "paper", Vector3(0, 0.02, 0))
					_part("cyl:0.025,0.025,0.012,10", "gold", Vector3(0, 0.046, 0))
					return Vector3(0.08, 0.055, 0.08)
		"note":
			_part("box:0.15,0.006,0.21", "paper", Vector3(0, 0.003, 0), Vector3(0, 0.3, 0))
			_part("box:0.14,0.006,0.2", "paper", Vector3(0.01, 0.009, 0.01), Vector3(0.03, -0.1, 0.02))
			return Vector3(0.18, 0.02, 0.24)
	# tools, junk and anything else: a small battered crate
	_part("box:0.22,0.14,0.18", "crate", Vector3(0, 0.07, 0))
	_part("box:0.225,0.025,0.185", "rust", Vector3(0, 0.1, 0))
	return Vector3(0.22, 0.14, 0.18)

func _beam(col: Color, r: int) -> void:
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	# uncommon and rare loot get a short, faint marker; only epic and up throw a tall beam
	cm.top_radius = 0.015
	cm.bottom_radius = 0.05
	cm.height = [0.0, 1.1, 2.3, 3.4, 4.4][clampi(r, 0, 4)]
	cm.radial_segments = 6
	beam.mesh = cm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(col.r, col.g, col.b, [0.0, 0.18, 0.36, 0.46, 0.58][clampi(r, 0, 4)])
	beam.material_override = m
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.position.y = cm.height * 0.5
	beam.top_level = true
	add_child(beam)
	beam.set_meta("h", cm.height * 0.5)
	set_meta("beam", beam)
	if r >= 2:
		var l := OmniLight3D.new()
		l.light_color = col
		l.omni_range = 4.0 if r >= 3 else 2.6
		l.light_energy = 1.2 if r >= 3 else 0.8
		l.position.y = 0.5
		add_child(l)

# One shared pass (a few times a second, whichever drop gets there first): rank drops by
# distance to the player, give the nearest LABEL_MAX a tag, lift the second when the two
# sit close together so the names never print over each other, and dim any tag sitting
# near the crosshair so names never print across the thing being shot.
static func _rank_labels(tree: SceneTree) -> void:
	# measured from the camera that is looking at them (the player's eyes in play)
	var cam := tree.root.get_viewport().get_camera_3d()
	if cam == null:
		return
	var pp := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var near: Array = []
	for n in tree.get_nodes_in_group("loot"):
		var lp := n as LootPickup
		if lp == null or lp.taken:
			continue
		lp._lbl_want = 0.0
		lp._lbl_lift = 0.0
		var d := lp.global_position.distance_to(pp)
		if d < LABEL_FAR:
			near.append([d, lp])
	near.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	for k in mini(LABEL_MAX, near.size()):
		var lp: LootPickup = near[k][1]
		var d: float = near[k][0]
		var to := (lp.global_position + Vector3(0, lp._top + 0.16, 0) - pp).normalized()
		var ang := acos(clampf(to.dot(fwd), -1.0, 1.0))
		var cone := lerpf(0.3, 1.0, smoothstep(LABEL_CONE * 0.5, LABEL_CONE, ang))
		lp._lbl_want = (1.0 - smoothstep(LABEL_NEAR, LABEL_FAR, d)) * (1.0 if k == 0 else 0.75) * cone
		if k > 0 and lp.global_position.distance_to((near[0][1] as LootPickup).global_position) < 1.0:
			lp._lbl_lift = 0.12

# A drop thrown out of a body or a crate at chest height comes down to the floor first, so it
# hops along the ground instead of popping up past the player's face.
func _ground_spawn() -> void:
	_grounded = true
	var from := global_position
	# a Rare or better announces itself as it hits the floor (here, not in _ready: the drop has
	# its place in the world by now): a bright two-note chime, the full fanfare for Epic and up
	var r := int(entry.get("rarity", 0))
	if r >= 2 and ItemDB.is_unique(String(entry.get("id", ""))):
		if r >= 3:
			SFX.play_3d("legendary", from, 0.0, 1.0 if r >= 4 else 1.15, 60.0)
		else:
			SFX.play_3d("skill", from, -1.0, 1.26, 30.0)
	var q := PhysicsRayQueryParameters3D.create(from + Vector3.UP * 0.1, from + Vector3.DOWN * 3.0, 1)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var gy: float = (hit.position as Vector3).y
		if from.y - gy > 0.35:
			global_position = Vector3(from.x, gy + 0.3, from.z)
	var v := linear_velocity
	linear_velocity = Vector3(v.x * 0.6, minf(v.y, 1.6), v.z * 0.6)

func _physics_process(delta: float) -> void:
	if not _grounded:
		_ground_spawn()
	_age += delta
	var now := Time.get_ticks_msec()
	if now - _rank_ms > 150 or now < _rank_ms:
		_rank_ms = now
		_rank_labels(get_tree())
	if _label != null:
		_lbl_a = move_toward(_lbl_a, _lbl_want, delta * 4.0)
		_label.visible = _lbl_a > 0.01
		if _label.visible:
			_label.modulate.a = _lbl_a
			_label.outline_modulate = Color(0.02, 0.02, 0.015, _lbl_a * 0.9)
			# the tag floats over the prop's spot, upright, however the prop has tumbled
			_label.global_position = _label.global_position.lerp(global_position + Vector3(0, _top + 0.16 + _lbl_lift, 0), minf(1.0, delta * 10.0))
	if has_meta("beam"):
		var b: MeshInstance3D = get_meta("beam")
		b.global_position = global_position + Vector3(0, float(b.get_meta("h")), 0)
		b.global_rotation = Vector3.ZERO
	if _age > 480.0:
		queue_free()
		return
	if not _auto:
		return
	_check_t -= delta
	if _check_t > 0.0:
		return
	_check_t = 0.2
	var p := get_tree().get_first_node_in_group("player") as Player
	if p != null and not p.dead and p.in_vehicle == null and p.global_position.distance_to(global_position) < 1.6:
		interact(p)

func prompt() -> String:
	var nm := ItemDB.display_name(entry)
	var cnt := int(entry.get("count", 1))
	if cnt > 1:
		nm += " x%d" % cnt
	var w := ItemDB.weight_of(entry)
	return "Take %s  (%.1f kg)" % [nm, w] if w >= 0.05 else "Take %s" % nm

func interact(_p: Node) -> void:
	if taken:
		return
	taken = true
	GameData.add_entry(entry)
	var id: String = entry.get("id", "")
	if id == "silverleaf":
		GameData.progress("silverleaf", int(entry.get("count", 1)))
	elif id == "note_g9":
		GameData.progress("note_g9")
	if ItemDB.item_type(id) == "note" and id != "note_g9":
		Journey.event(id)
	if ItemDB.item_type(id) == "note":
		GameData.banner(ItemDB.get_def(id).name, ItemDB.get_def(id).desc, Color(0.9, 0.85, 0.7))
	SFX.play("pickup", -6.0, randf_range(1.0, 1.25))
	queue_free()
