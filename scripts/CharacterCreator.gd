extends Control
# Character creator: background pick, appearance options, name, live 3D preview.
# Same wasteland dressing as the title: the living backdrop behind, the preview
# hung on a scrap-metal intake board (mugshot height chart, stenciled subject
# tag), hot-metal heading and SlabButtons for every choice.

class_name CharacterCreator

signal done(cfg: Dictionary)
signal back

var species := "human"
var look := {"skin": 0, "hair": 0, "head": 0, "build": 0, "voice": 0}
var name_edit: LineEdit
var preview: SubViewport
var preview_root: Node3D
var model: Node3D
var spin_angle := 0.0
var stat_preview_label: Label
var stage: Control
var sky: WastelandBackdrop
var board: Control
var board_mat: ShaderMaterial
var subject_lbl: Label
var _shake := 0.0
var _leaving := false

const SPECIES_INFO := {
	"human": {"str": 5, "per": 5, "agl": 5, "end": 5, "cha": 6, "int": 5, "lck": 5, "hp": 100, "note": "Jack of all trades. +1 CHA"},
	"ghoul": {"str": 6, "per": 5, "agl": 5, "end": 7, "cha": 2, "int": 5, "lck": 5, "hp": 90, "note": "Rad-proof, sturdy, hideous. Raw mutant meat is free food."},
	"robot": {"str": 7, "per": 5, "agl": 4, "end": 5, "cha": 3, "int": 6, "lck": 5, "hp": 130, "note": "No hunger, no pain, no charm. Runs on fusion cores."},
}
const SKIN_NAMES := {
	"human": ["Dust-Pale", "Sun-Burnt", "Deep Brown", "Ashen", "Freckled"],
	"ghoul": ["Glow-Green", "Charred", "Moldy", "Mottled", "Radioactive"],
	"robot": ["Brushed Steel", "Rusted", "Chrome", "Camouflage", "Warning Yellow"],
}
const HAIR_NAMES := ["Bald", "Mohawk", "Shaggy", "Buzzcut", "Topknot", "Crazy"]
const HEAD_NAMES := ["Angular", "Round", "Long", "Boxy"]
const BUILD_NAMES := ["Lean", "Average", "Hulking"]
const BONE := Color(0.92, 0.87, 0.76)
const RUST := Color(0.9, 0.55, 0.18)
const BOARD := Vector2(600, 870)

func _ready() -> void:
	theme = UITheme.theme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage = Control.new()
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	sky = WastelandBackdrop.new(-0.02, 0.5, 0.35)
	stage.add_child(sky)
	_build_board()
	_build_form()
	SFX.ambience("amb_day", -22.0)
	_pick_bg(background, true)
	_intro()

# ---------------------------------------------------------------- intake board
func _build_board() -> void:
	board = Control.new()
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.size = BOARD
	board.position = Vector2(60, -14)
	board.pivot_offset = Vector2(BOARD.x * 0.5, 0)
	stage.add_child(board)
	var plate := ColorRect.new()
	plate.size = BOARD
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board_mat = ShaderMaterial.new()
	board_mat.shader = WastelandArt.plate_shader()
	board_mat.set_shader_parameter("sz", BOARD)
	board_mat.set_shader_parameter("top", 86.0)
	plate.material = board_mat
	board.add_child(plate)
	var head := _stencil("SURVIVOR INTAKE  ·  HAVEN CHECKPOINT", 20, Color(0.95, 0.82, 0.58))
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.position = Vector2(20, 118)
	head.size = Vector2(BOARD.x - 40, 28)
	board.add_child(head)
	# recessed photo well
	var well := Panel.new()
	var wsb := StyleBoxFlat.new()
	wsb.bg_color = Color(0.02, 0.012, 0.01)
	wsb.border_color = Color(0.05, 0.03, 0.02)
	wsb.set_border_width_all(6)
	wsb.shadow_color = Color(0, 0, 0, 0.6)
	wsb.shadow_size = 8
	well.add_theme_stylebox_override("panel", wsb)
	well.position = Vector2(44, 156)
	well.size = Vector2(512, 540)
	well.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.add_child(well)
	var vc := SubViewportContainer.new()
	vc.stretch = true
	vc.position = Vector2(50, 162)
	vc.size = Vector2(500, 528)
	vc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.add_child(vc)
	preview = SubViewport.new()
	preview.size = Vector2i(500, 528)
	preview.transparent_bg = false
	preview.msaa_3d = Viewport.MSAA_4X
	vc.add_child(preview)
	_build_preview_scene()
	var chart := HeightChart.new()
	chart.font = WastelandArt.font_stencil()
	chart.position = vc.position
	chart.size = vc.size
	chart.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.add_child(chart)
	# subject tag
	var tag := PanelContainer.new()
	tag.add_theme_stylebox_override("panel", TitleScreen.tag_style())
	tag.position = Vector2(44, 708)
	tag.custom_minimum_size = Vector2(512, 0)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.add_child(tag)
	subject_lbl = Label.new()
	subject_lbl.add_theme_font_override("font", WastelandArt.font_display())
	subject_lbl.add_theme_font_size_override("font_size", 30)
	subject_lbl.add_theme_color_override("font_color", Color(1.0, 0.8, 0.4))
	subject_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_child(subject_lbl)

func _build_preview_scene() -> void:
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.4, 3.05)
	cam.rotation_degrees = Vector3(-7, 0, 0)
	cam.fov = 48
	preview.add_child(cam)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	# a booking-photo setup: neutral key, cool rim, a warm bounce off the drum lid, so the
	# kit keeps its own colours instead of going one orange clay
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.07, 0.068, 0.058)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.52, 0.52, 0.5)
	env.ambient_light_energy = 0.3
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.ssao_enabled = true
	env.fog_enabled = true
	env.fog_light_color = Color(0.12, 0.12, 0.1)
	env.fog_density = 0.035
	we.environment = env
	preview.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-32, 38, 0)
	key.light_color = Color(1.0, 0.94, 0.86)
	key.light_energy = 1.85
	key.shadow_blur = 1.5
	key.shadow_enabled = true
	preview.add_child(key)
	# cool rim from behind; directional so it never splashes the back wall
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-9, 158, 0)   # low, so it rims the silhouette instead of lighting boot tops
	rim.light_color = Color(0.62, 0.78, 1.0)
	rim.light_energy = 2.0
	rim.light_cull_mask = 1   # mannequin only; the set pieces live on layer 2
	preview.add_child(rim)
	var fill := OmniLight3D.new()
	# warm bounce coming up off the lit drum lid in front of the subject
	fill.position = Vector3(0.25, 0.05, 1.1)
	fill.light_color = Color(0.95, 0.66, 0.4)
	fill.light_energy = 0.75
	fill.omni_range = 3.2
	fill.light_cull_mask = 1
	preview.add_child(fill)
	var floor_mi := MeshInstance3D.new()
	var fm := CylinderMesh.new()
	fm.height = 0.12
	fm.top_radius = 1.25
	fm.bottom_radius = 1.32
	floor_mi.mesh = fm
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(0.2, 0.19, 0.16)
	fmat.metallic = 0.55
	fmat.roughness = 0.62
	floor_mi.material_override = fmat
	floor_mi.position = Vector3(0, -0.06, 0)
	floor_mi.layers = 2
	preview.add_child(floor_mi)
	# hazard ring painted round the drum lid
	var ring := MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 1.17
	rm.outer_radius = 1.22
	ring.mesh = rm
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.55, 0.36, 0.08)
	rmat.roughness = 0.9
	rmat.emission_enabled = true
	rmat.emission = Color(0.8, 0.42, 0.08)
	rmat.emission_energy_multiplier = 0.25
	ring.material_override = rmat
	ring.scale = Vector3(1, 0.15, 1)
	ring.position = Vector3(0, 0.0, 0)
	ring.layers = 2
	preview.add_child(ring)
	var back_wall := MeshInstance3D.new()
	var bm := PlaneMesh.new()
	bm.size = Vector2(8, 5)
	back_wall.mesh = bm
	back_wall.rotation_degrees = Vector3(90, 0, 0)
	back_wall.position = Vector3(0, 2.0, -1.6)
	back_wall.layers = 2
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.11, 0.105, 0.09)
	bmat.roughness = 1.0
	back_wall.material_override = bmat
	preview.add_child(back_wall)
	preview_root = Node3D.new()
	preview_root.scale = Vector3.ONE * 1.16   # frame the figure like a mugshot: boots to crown fill the chart
	preview.add_child(preview_root)

# ---------------------------------------------------------------- form
func _build_form() -> void:
	# a smoked-glass scrim behind the form so the rust headings never sit on the bright sky
	var scrim := Panel.new()
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = Color(0.03, 0.022, 0.015, 0.62)
	ssb.set_corner_radius_all(6)
	ssb.shadow_color = Color(0.02, 0.015, 0.01, 0.45)
	ssb.shadow_size = 28
	scrim.add_theme_stylebox_override("panel", ssb)
	scrim.position = Vector2(712, 118)
	scrim.size = Vector2(852, 670)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(scrim)
	var col := VBoxContainer.new()
	col.position = Vector2(740, 26)
	col.custom_minimum_size = Vector2(800, 0)
	col.add_theme_constant_override("separation", 10)
	stage.add_child(col)
	var t := TitleScreen.metal_label("WHO SURVIVES THIS TIME?", 64)
	t.custom_minimum_size = Vector2(800, 84)
	col.add_child(t)
	var warn := _stencil("One life. When this survivor dies they're gone for good —\nbut their body, their gear and Haven's stash stay in the world.", 19, BONE)
	col.add_child(warn)
	var fallen: int = GameData.world.get("memorial", []).size()
	if fallen > 0:
		var mem := _stencil("%d survivor%s already on the memorial wall." % [fallen, "" if fallen == 1 else "s"], 19, Color(0.86, 0.68, 0.5))
		col.add_child(mem)
	col.add_child(_gap(4))
	# name
	var nrow := HBoxContainer.new()
	nrow.add_theme_constant_override("separation", 16)
	col.add_child(nrow)
	var nl := _section("NAME")
	nl.custom_minimum_size = Vector2(150, 0)
	nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nrow.add_child(nl)
	name_edit = LineEdit.new()
	name_edit.text = ["Rook", "Mara", "Jonah", "Ash", "Nova", "Cutter", "Wren", "Dutch"][randi() % 8]
	name_edit.custom_minimum_size = Vector2(420, 52)
	name_edit.max_length = 18
	name_edit.add_theme_font_override("font", WastelandArt.font_display())
	name_edit.add_theme_font_size_override("font_size", 30)
	name_edit.add_theme_color_override("font_color", Color(1.0, 0.82, 0.42))
	name_edit.add_theme_color_override("caret_color", Color(1.0, 0.7, 0.2))
	name_edit.add_theme_color_override("selection_color", Color(0.9, 0.45, 0.1, 0.5))
	name_edit.add_theme_stylebox_override("normal", _field_style(false))
	name_edit.add_theme_stylebox_override("focus", _field_style(true))
	name_edit.text_changed.connect(func(_s):
		SFX.play("click", -20.0, randf_range(1.6, 2.2))
		_update_subject())
	nrow.add_child(name_edit)
	var dice := SlabButton.new("?", Vector2(56, 52), {"compact": true, "font_size": 30})
	dice.tooltip_text = "Random name"
	dice.activated.connect(func():
		name_edit.text = ["Rook", "Mara", "Jonah", "Ash", "Nova", "Cutter", "Wren", "Dutch", "Rust", "Vex", "Moss", "Gage", "Sable", "Tallow"][randi() % 14]
		_update_subject())
	nrow.add_child(dice)
	# background
	col.add_child(_section("BACKGROUND"))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 22)
	grid.add_theme_constant_override("v_separation", 14)
	col.add_child(grid)
	var i := 0
	for bg in ["soldier", "medic", "mechanic", "hunter", "drifter"]:
		var b := SlabButton.new(String(GameData.BACKGROUNDS[bg].name).to_upper(), Vector2(244, 54),
			{"font_size": 26, "heavy": false, "seed": 1.3 + i * 0.77, "pitch": 1.0 + i * 0.06})
		b.activated.connect(_pick_bg.bind(bg))
		grid.add_child(b)
		species_buttons[bg] = b
		i += 1
	var dossier := PanelContainer.new()
	var dsb := TitleScreen.tag_style()
	dsb.content_margin_top = 10
	dsb.content_margin_bottom = 10
	dsb.content_margin_right = 18
	dossier.add_theme_stylebox_override("panel", dsb)
	dossier.custom_minimum_size = Vector2(780, 96)
	col.add_child(dossier)
	stat_preview_label = Label.new()
	stat_preview_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stat_preview_label.add_theme_font_override("font", WastelandArt.font_stencil())
	stat_preview_label.add_theme_font_size_override("font_size", 19)
	stat_preview_label.add_theme_color_override("font_color", BONE)
	stat_preview_label.add_theme_constant_override("line_spacing", 2)
	dossier.add_child(stat_preview_label)
	# appearance, two columns
	col.add_child(_section("APPEARANCE"))
	var ap := GridContainer.new()
	ap.columns = 2
	ap.add_theme_constant_override("h_separation", 34)
	ap.add_theme_constant_override("v_separation", 8)
	col.add_child(ap)
	_choice_row(ap, "SKIN TONE", "skin")
	_choice_row(ap, "HAIR", "hair")
	_choice_row(ap, "HEAD", "head")
	_choice_row(ap, "BUILD", "build")
	col.add_child(_gap(6))
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 26)
	col.add_child(btn_row)
	var b_back := SlabButton.new("BACK", Vector2(220, 62), {"font_size": 28, "seed": 4.1})
	b_back.activated.connect(func(): back.emit())
	btn_row.add_child(b_back)
	var b_go := SlabButton.new("ENTER THE WASTELAND", Vector2(520, 66), {"primary": true, "font_size": 34, "seed": 2.2})
	b_go.pressed.connect(func(): _shake = 12.0)
	b_go.activated.connect(_confirm)
	btn_row.add_child(b_go)
	b_go.call_deferred("grab_focus")
	_update_subject()

var species_buttons := {}
var choice_buttons := {}

func _stencil(s: String, fs: int, c: Color) -> Label:
	var l := Label.new()
	l.text = s
	l.add_theme_font_override("font", WastelandArt.font_stencil())
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", c)
	l.add_theme_color_override("font_outline_color", Color(0.03, 0.02, 0.01, 0.85))
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

# Section heading: rust stencil with a short hazard tick before it.
func _section(s: String) -> Label:
	var l := _stencil("//  " + s, 24, RUST.lightened(0.12))
	l.add_theme_constant_override("outline_size", 6)
	return l

func _gap(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

func _field_style(focus: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.02, 0.015, 0.9)
	sb.border_color = Color(1.0, 0.6, 0.18) if focus else Color(0.45, 0.25, 0.12)
	sb.set_border_width_all(2)
	sb.border_width_bottom = 4
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	if focus:
		sb.shadow_color = Color(1.0, 0.45, 0.1, 0.35)
		sb.shadow_size = 10
	return sb

func _update_subject() -> void:
	if subject_lbl:
		var n := name_edit.text.strip_edges()
		subject_lbl.text = "SUBJECT:  %s   ·   %s" % [(n if n != "" else "UNKNOWN").to_upper(), String(GameData.BACKGROUNDS[background].name).to_upper()]

func _choice_row(parent: Container, label: String, key: String) -> void:
	var cell := VBoxContainer.new()
	cell.add_theme_constant_override("separation", 4)
	parent.add_child(cell)
	cell.add_child(_stencil(label, 19, Color(0.86, 0.76, 0.6)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	cell.add_child(row)
	var b_left := SlabButton.new("<", Vector2(52, 46), {"compact": true, "font_size": 28})
	b_left.activated.connect(_cycle.bind(key, -1))
	row.add_child(b_left)
	var val := Label.new()
	val.custom_minimum_size = Vector2(250, 46)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	val.add_theme_font_override("font", WastelandArt.font_display())
	val.add_theme_font_size_override("font_size", 26)
	val.add_theme_color_override("font_color", BONE)
	val.add_theme_color_override("font_outline_color", Color(0.02, 0.01, 0.0, 0.9))
	val.add_theme_constant_override("outline_size", 5)
	val.add_theme_stylebox_override("normal", _field_style(false))
	val.name = "VAL"
	row.add_child(val)
	var b_right := SlabButton.new(">", Vector2(52, 46), {"compact": true, "font_size": 28})
	b_right.activated.connect(_cycle.bind(key, 1))
	row.add_child(b_right)
	choice_buttons[key] = val
	_update_choice_label(key)

func _max_for(key: String) -> int:
	match key:
		"skin": return 5
		"hair": return HAIR_NAMES.size()
		"head": return HEAD_NAMES.size()
		"build": return BUILD_NAMES.size()
	return 1

func _cycle(key: String, dir: int) -> void:
	look[key] = posmod(int(look[key]) + dir, _max_for(key))
	_update_choice_label(key)
	var val: Label = choice_buttons[key]
	val.pivot_offset = val.size * 0.5
	val.scale = Vector2(1.12, 1.12)
	val.add_theme_color_override("font_color", Color(1.0, 0.8, 0.36))
	var t := val.create_tween().set_parallel(true)
	t.tween_property(val, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_method(func(c: Color): val.add_theme_color_override("font_color", c), Color(1.0, 0.8, 0.36), BONE, 0.4)
	_rebuild_model()
	_kick_model()

func _update_choice_label(key: String) -> void:
	var val: Label = choice_buttons[key]
	match key:
		"skin":
			var names: Array = SKIN_NAMES[species]
			val.text = names[int(look[key]) % names.size()]
		"hair": val.text = HAIR_NAMES[int(look[key])]
		"head": val.text = HEAD_NAMES[int(look[key])]
		"build": val.text = BUILD_NAMES[int(look[key])]

var background := "drifter"
const KITS := {
	"soldier": "Kit: Scrap AR + 60 rounds, sidearm, knife, frag, bandages, jacket.",
	"medic": "Kit: Rattler 9 + ammo, knife, medkit, 4 bandages, antibiotics, jacket.",
	"mechanic": "Kit: Boomstick + shells, sidearm, pipe wrench, scrap, weapon parts, road leathers.",
	"hunter": "Kit: Whisper Crossbow + bolts, sidearm, sharp knife, fishing rod, campfire kit, jacket.",
	"drifter": "Kit: Hand Cannon .44, sidearm, machete, jerky, soda, beanie, satchel.",
}

func _pick_bg(bg: String, quiet := false) -> void:
	background = bg
	species = "human"
	for k in species_buttons:
		(species_buttons[k] as SlabButton).selected = (k == bg)
	var info: Dictionary = GameData.BACKGROUNDS[bg]
	stat_preview_label.text = "%s\n%s" % [String(info.desc), KITS[bg]]
	_update_choice_label("skin")
	_update_subject()
	last_sig = ""
	_rebuild_model()
	if not quiet:
		_kick_model()
		var flash := stat_preview_label.create_tween()
		stat_preview_label.modulate = Color(1.4, 1.2, 0.9)
		flash.tween_property(stat_preview_label, "modulate", Color.WHITE, 0.35)

# The mannequin hops a little when something about it changes.
func _kick_model() -> void:
	if model == null:
		return
	model.scale = Vector3(1.06, 0.94, 1.06)
	var t := model.create_tween()
	t.tween_property(model, "scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

func _intro() -> void:
	var rest := board.position
	board.position = rest + Vector2(0, -900)
	var t := create_tween()
	t.tween_property(board, "position", rest, 0.75).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	get_tree().create_timer(0.3).timeout.connect(func():
		if is_inside_tree():
			SFX.play("slam", -16.0, 1.25)
			_shake = 7.0)
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.25)

# ---------- model ----------
var last_sig := ""
func _rebuild_model() -> void:
	var sig := species + "|" + str(look)
	if sig == last_sig: return
	last_sig = sig
	for c in preview_root.get_children():
		c.queue_free()
	if model: model.queue_free()
	model = Node3D.new()
	preview_root.add_child(model)
	_build_mannequin(model)

func skin_color() -> Color:
	return skin_of(species, look)

# Human tones are the ones the first-person hands wear (Viewmodels.SKIN_TONES), so the
# Sun-Burnt or Deep Brown you pick here is the skin you see on the gun.
static func skin_of(sp: String, lk: Dictionary) -> Color:
	var i := int(lk.get("skin", 0))
	match sp:
		"ghoul":
			return [Color(0.45, 0.62, 0.3), Color(0.288, 0.332, 0.279), Color(0.5, 0.55, 0.35), Color(0.55, 0.45, 0.4), Color(0.6, 0.8, 0.3)][posmod(i, 5)]
		"robot":
			return [Color(0.7, 0.72, 0.75), Color(0.45, 0.3, 0.2), Color(0.85, 0.87, 0.9), Color(0.35, 0.45, 0.3), Color(0.85, 0.7, 0.2)][posmod(i, 5)]
	return Viewmodels.SKIN_TONES[clampi(i, 0, Viewmodels.SKIN_TONES.size() - 1)]

# Smooth primitives for the intake figure (no boxy limbs).
static func _part(parent: Node, mesh: Mesh, pos: Vector3, mat: Material, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot
	mi.scale = scl
	parent.add_child(mi)
	return mi

static func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = maxf(h, r * 2.0)
	m.radial_segments = 16
	m.rings = 6
	return m

static func _cylinder(rt: float, rb: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = rt
	m.bottom_radius = rb
	m.height = h
	m.radial_segments = 20
	m.rings = 1
	return m

static func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 20
	m.rings = 12
	return m

# An open coat or cloak: a flared conical shell with the front cut away, so it hangs
# off the shoulders over the shirt instead of reading as a dress.
static func _open_coat(rt: float, rb: float, h: float, gap_deg: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 22
	var a0 := deg_to_rad(90.0 + gap_deg * 0.5)
	var a1 := deg_to_rad(450.0 - gap_deg * 0.5)
	var slope := (rb - rt) / h
	for i in segs:
		var t0 := lerpf(a0, a1, float(i) / segs)
		var t1 := lerpf(a0, a1, float(i + 1) / segs)
		var q := [Vector3(cos(t0) * rt, h * 0.5, sin(t0) * rt), Vector3(cos(t1) * rt, h * 0.5, sin(t1) * rt),
			Vector3(cos(t1) * rb, -h * 0.5, sin(t1) * rb), Vector3(cos(t0) * rb, -h * 0.5, sin(t0) * rb)]
		var n0 := Vector3(cos(t0), slope, sin(t0)).normalized()
		var n1 := Vector3(cos(t1), slope, sin(t1)).normalized()
		var ns := [n0, n1, n1, n0]
		for k in [0, 2, 1, 0, 3, 2]:      # clockwise seen from outside: Godot's front face
			st.set_normal(ns[k])
			st.add_vertex(q[k])
	return st.commit()

static func _torus(ri: float, ro: float) -> TorusMesh:
	var m := TorusMesh.new()
	m.inner_radius = ri
	m.outer_radius = ro
	m.rings = 20
	m.ring_segments = 8
	return m

# Worn kit surfaces, one small shader for the whole figure: blotchy fade, grime that
# gathers in patches and rises from the boots, a fine weave on cloth, creases on
# leather, scratches on metal, warmth variation on skin (world space, so every part
# of the figure shares the same dirt).
const KIT_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 base : source_color = vec3(0.5);
uniform float rough = 0.85;
uniform float metal = 0.0;
uniform float kind = 0.0;      // 0 cloth, 1 leather, 2 metal, 3 skin
uniform float face = 0.0;      // 1 on the head shell: stubble, eye shadow, grime in head space
uniform vec3 stubble : source_color = vec3(0.12, 0.1, 0.08);
varying vec3 wp;
varying vec3 lp;
float h3(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float n3(vec3 x) {
	vec3 i = floor(x); vec3 f = fract(x); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h3(i), h3(i + vec3(1.0, 0.0, 0.0)), f.x), mix(h3(i + vec3(0.0, 1.0, 0.0)), h3(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(h3(i + vec3(0.0, 0.0, 1.0)), h3(i + vec3(1.0, 0.0, 1.0)), f.x), mix(h3(i + vec3(0.0, 1.0, 1.0)), h3(i + vec3(1.0, 1.0, 1.0)), f.x), f.y), f.z);
}
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	lp = VERTEX;
}
void fragment() {
	vec3 c = base;
	c *= 0.84 + 0.22 * n3(wp * 5.0) + 0.08 * (n3(wp * 40.0) - 0.5);
	float g = smoothstep(0.45, 0.85, n3(wp * 3.1 + 11.0)) * 0.6 + smoothstep(0.55, 0.05, wp.y) * 0.55;
	if (kind > 2.5) g *= 0.3;
	c = mix(c, vec3(0.16, 0.13, 0.09), clamp(g, 0.0, 0.8) * ((kind > 1.5 && kind < 2.5) ? 0.45 : 0.62));
	if (kind < 0.5) {
		c *= 0.95 + 0.06 * sin(wp.x * 320.0 + wp.z * 320.0) * sin(wp.y * 320.0);
		// folds: soft bands that wander with the noise, deeper in the creases
		float fold = sin(wp.y * 40.0 + n3(wp * 3.0) * 12.0 + wp.x * 14.0);
		c *= 0.93 + 0.06 * fold - 0.09 * smoothstep(0.8, 0.99, -fold) * n3(wp * 6.0 + 2.0);
		// worn, sun-faded scuffs and a few frayed scratches
		c = mix(c, c * 1.22 + vec3(0.025, 0.02, 0.012), smoothstep(0.68, 0.84, n3(wp * 13.0 + 7.0)) * 0.4);
		c *= 1.0 - 0.18 * step(0.94, n3(vec3(wp.x * 90.0, wp.y * 12.0, wp.z * 90.0)));
	} else if (kind < 1.5) {
		c *= 1.0 - 0.3 * smoothstep(0.62, 0.72, n3(vec3(wp.x * 30.0, wp.y * 90.0, wp.z * 30.0)));
	} else if (kind < 2.5) {
		c += 0.12 * step(0.92, n3(vec3(wp.x * 120.0, wp.y * 8.0, wp.z * 120.0)));
	} else {
		c *= 0.9 + 0.16 * n3(wp * 18.0) + 0.06 * (n3(wp * 90.0) - 0.5);
		// weathered: sun-reddened blotches, a dusty dull cast, smudged grime
		c = mix(c, c * vec3(1.1, 0.88, 0.84), smoothstep(0.45, 0.8, n3(wp * 7.0 + 3.0)) * 0.55);
		c = mix(c, c * vec3(0.86, 0.78, 0.68), 0.3);
		c = mix(c, vec3(0.2, 0.15, 0.1), smoothstep(0.6, 0.78, n3(wp * 9.0 + 21.0)) * 0.32);
		if (face > 0.5) {
			// stubble on the jaw, chin and upper lip; dark under the brow and round the eyes
			float jaw = smoothstep(-0.005, -0.04, lp.y) * smoothstep(-0.02, 0.04, lp.z);
			float lipz = smoothstep(-0.03, -0.045, lp.y) * smoothstep(-0.05, -0.055, lp.y);
			float dots = step(0.45, h3(floor(lp * 2400.0)));
			c = mix(c, stubble, clamp(jaw + lipz * 0.6, 0.0, 1.0) * (0.24 + 0.24 * dots));
			float ex = abs(lp.x) - 0.034;
			float eye = exp(-(ex * ex) / 0.00045 - pow(lp.y - 0.008, 2.0) / 0.00022);
			c *= 1.0 - 0.32 * eye;
			c *= 1.0 - 0.15 * exp(-pow(lp.y + 0.006, 2.0) / 0.00012) * smoothstep(0.012, 0.03, abs(lp.x));   // cheek hollow under the eyes
			c *= 1.0 - 0.12 * exp(-pow(lp.y - 0.045, 2.0) / 0.00004) * smoothstep(0.03, 0.0, abs(lp.x) - 0.03);  // forehead crease
		}
	}
	// old dried stains on the cloth and leather, and a soft occlusion toward the
	// silhouette so the forms turn instead of reading as flat cut-outs
	if (kind < 1.5) {
		float st = smoothstep(0.8, 0.86, n3(wp * 11.0 + 41.0)) * smoothstep(0.55, 0.8, n3(wp * 2.3 + 5.0));
		c = mix(c, vec3(0.13, 0.05, 0.035), st * 0.45);
	}
	c *= 0.74 + 0.26 * clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = c;
	ROUGHNESS = clamp(rough + g * 0.1, 0.0, 1.0);
	METALLIC = metal;
	SPECULAR = kind > 2.5 ? 0.22 : 0.45;
}
"""
static var _sh_kit: Shader
static func _cmat(c: Color, rough := 0.85, metal := 0.0, kind := -1) -> ShaderMaterial:
	if _sh_kit == null:
		_sh_kit = Shader.new()
		_sh_kit.code = KIT_SHADER
	var m := ShaderMaterial.new()
	m.shader = _sh_kit
	m.set_shader_parameter("base", c)
	m.set_shader_parameter("rough", rough)
	m.set_shader_parameter("metal", metal)
	m.set_shader_parameter("kind", float(kind if kind >= 0 else (2 if metal > 0.5 else (1 if rough < 0.62 else 0))))
	return m

func _build_mannequin(root: Node3D) -> void:
	build_figure(root, look, background, species)

# ---- lofted meshes for the intake figure: tapered limbs and shaped shells, smooth normals ----
class Mb:
	var v := PackedVector3Array()
	var o := PackedVector3Array()    # outward hint per vertex (winds every face outward)
	var i := PackedInt32Array()

	func ring(c: Vector3, x: Vector3, z: Vector3, rx: float, rzf: float, rzb: float, sides: int, hc: Vector3) -> int:
		var start := v.size()
		for k in sides:
			var th := TAU * k / sides
			var cx := sin(th)
			var cz := cos(th)
			var p := c + x * (cx * rx) + z * (cz * (rzf if cz > 0.0 else rzb))
			v.append(p)
			var h := p - hc
			o.append(h if h.length_squared() > 1e-12 else c - hc)
		return start

	func join(a: int, b: int, sides: int) -> void:
		for k in sides:
			var k2 := (k + 1) % sides
			tri(a + k, a + k2, b + k2)
			tri(a + k, b + k2, b + k)

	func tri(a: int, b: int, c: int) -> void:
		var cr := (v[b] - v[a]).cross(v[c] - v[a])
		if cr.length_squared() < 1e-16:
			return
		if cr.dot(o[a] + o[b] + o[c]) > 0.0:
			i.append(a); i.append(c); i.append(b)
		else:
			i.append(a); i.append(b); i.append(c)

	func commit() -> ArrayMesh:
		var n := PackedVector3Array()
		n.resize(v.size())
		for t in range(0, i.size(), 3):
			var a := i[t]
			var b := i[t + 1]
			var c := i[t + 2]
			var fn := (v[c] - v[a]).cross(v[b] - v[a])
			n[a] += fn
			n[b] += fn
			n[c] += fn
		for k in n.size():
			n[k] = n[k].normalized() if n[k].length_squared() > 1e-20 else o[k].normalized()
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_INDEX] = i
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		return am

# A smooth tube through pts with a radius per point and rounded ends: limbs that taper
# through knee, calf and wrist, fingers, straps (flat < 1 squashes it along `ref`).
static func _tube(pts: Array, radii: Array, flat := 1.0, ref := Vector3.BACK, sides := 12, caps := true) -> ArrayMesh:
	var mb := Mb.new()
	var n := pts.size()
	var prev := -1
	var fr: Array = []
	for j in n:
		var p: Vector3 = pts[j]
		var t: Vector3 = ((pts[mini(j + 1, n - 1)] as Vector3) - (pts[maxi(j - 1, 0)] as Vector3)).normalized()
		var rf := ref if absf(t.dot(ref)) < 0.9 else (Vector3.UP if absf(t.y) < 0.9 else Vector3.RIGHT)
		var x := rf.cross(t).normalized()
		var z := x.cross(t).normalized()
		fr.append([p, t, x, z, float(radii[j])])
	var phis: Array = [0.0, 0.7, 1.15] if caps else []
	# start cap
	for ph in phis:
		var f: Array = fr[0]
		var r: float = f[4]
		var c: Vector3 = (f[0] as Vector3) - (f[1] as Vector3) * (r * cos(ph))
		var s := mb.ring(c, f[2], f[3], r * sin(ph), r * sin(ph) * flat, r * sin(ph) * flat, sides, f[0])
		if prev >= 0:
			mb.join(prev, s, sides)
		prev = s
	for f in fr:
		var r: float = f[4]
		var s := mb.ring(f[0], f[2], f[3], r, r * flat, r * flat, sides, f[0])
		if prev >= 0:
			mb.join(prev, s, sides)
		prev = s
	for k in phis.size():
		var ph: float = phis[phis.size() - 1 - k]
		var f: Array = fr[n - 1]
		var r: float = f[4]
		var c: Vector3 = (f[0] as Vector3) + (f[1] as Vector3) * (r * cos(ph))
		var s := mb.ring(c, f[2], f[3], r * sin(ph), r * sin(ph) * flat, r * sin(ph) * flat, sides, f[0])
		mb.join(prev, s, sides)
		prev = s
	return mb.commit()

# A body shell stacked from horizontal rows [y, rx, front z radius, back z radius, z offset]:
# chest that sits forward of the shoulder blades, a skull that is deeper behind than in
# front, a jaw that narrows to the chin. A row with rx 0 closes it.
static func _shell(rows: Array, sides := 20) -> ArrayMesh:
	var mb := Mb.new()
	var prev := -1
	for j in rows.size():
		var r: Array = rows[j]
		var c := Vector3(0.0, r[0], r[4])
		var hc := c
		if j == 0:
			hc = c + Vector3(0, 0.01, 0)
		elif j == rows.size() - 1:
			hc = c - Vector3(0, 0.01, 0)
		var s := mb.ring(c, Vector3.RIGHT, Vector3.BACK, r[1], r[2], r[3], sides, hc)
		if prev >= 0:
			mb.join(prev, s, sides)
		prev = s
	return mb.commit()

# Rows scaled outward (a layer worn over the one below) and shifted in y.
static func _grow(rows: Array, add: float, sx := 1.0, sz := 1.0, dy := 0.0) -> Array:
	var out: Array = []
	for r in rows:
		var rx: float = r[1]
		out.append([float(r[0]) + dy, (rx + add) * sx if rx > 0.0 else 0.0, (float(r[2]) + add) * sz, (float(r[3]) + add) * sz, r[4]])
	return out

# Rows between y0 and y1 (interpolated at both ends): bands, collars, plate carriers.
static func _band(rows: Array, y0: float, y1: float, add: float, steps := 2) -> Array:
	var out: Array = []
	for k in steps + 1:
		var y := lerpf(y0, y1, float(k) / steps)
		var r := _row_at(rows, y)
		out.append([y, r[1] + add, r[2] + add, r[3] + add, r[4]])
	return out

static func _row_at(rows: Array, y: float) -> Array:
	for j in rows.size() - 1:
		var a: Array = rows[j]
		var b: Array = rows[j + 1]
		if y >= float(a[0]) and y <= float(b[0]):
			var t := (y - float(a[0])) / maxf(0.0001, float(b[0]) - float(a[0]))
			return [y, lerpf(a[1], b[1], t), lerpf(a[2], b[2], t), lerpf(a[3], b[3], t), lerpf(a[4], b[4], t)]
	var e: Array = rows[0] if y < float(rows[0][0]) else rows[rows.size() - 1]
	return [y, e[1], e[2], e[3], e[4]]

# The front (dir 1) or back (dir -1) surface z of a shell at height y, x across.
static func _surf_z(rows: Array, y: float, x: float, dir := 1.0) -> float:
	var r := _row_at(rows, y)
	var rx: float = maxf(0.001, r[1])
	var k := sqrt(maxf(0.0, 1.0 - (x / rx) * (x / rx)))
	return float(r[4]) + dir * k * float(r[2] if dir > 0.0 else r[3])

# Head rows in head space (centre at 0, about 0.25 m crown to chin). jaw widens the
# lower face (angular and boxy heads carry a heavier jaw).
static func _head_rows(jaw: float) -> Array:
	var rows: Array = [
		[-0.128, 0.0, 0.0, 0.0, 0.055],
		[-0.12, 0.028, 0.022, 0.028, 0.052],
		[-0.1, 0.054, 0.045, 0.055, 0.032],
		[-0.066, 0.072, 0.066, 0.078, 0.013],
		[-0.025, 0.082, 0.084, 0.092, 0.005],
		[0.015, 0.085, 0.089, 0.1, 0.001],
		[0.055, 0.086, 0.086, 0.106, -0.008],
		[0.095, 0.077, 0.068, 0.098, -0.018],
		[0.128, 0.054, 0.042, 0.07, -0.024],
		[0.146, 0.0, 0.0, 0.0, -0.026],
	]
	for r in rows:
		if float(r[0]) < -0.03:
			r[1] = float(r[1]) * jaw
	return rows

# A hair cap off the head rows from lo up: full at the sides and back, but its front is
# pulled inside the skull below the forehead so the hairline sits at the brow line
# rather than over the eyes.
static func _hair_rows(hrows: Array, lo: float) -> Array:
	var out: Array = []
	for r in hrows:
		var y := float(r[0])
		if y < lo:
			continue
		var q: Array = r.duplicate()
		q[2] = float(r[2]) * lerpf(0.15, 1.0, smoothstep(lo, 0.065, y))
		out.append(q)
	return out

static func _mesh(parent: Node, mesh: Mesh, mat: Material, pos := Vector3.ZERO, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	return _part(parent, mesh, pos, mat, rot, scl)

# A scavenger in their kit, built like a person rather than a mannequin: tapered limbs
# (thigh to knee to calf, deltoid to elbow to wrist), a shell torso with a chest and
# shoulder blades, layered clothing (shirt, carrier or coat, collar or scarf), straps that
# follow the body, pouches, gloves, laced boots, and a sculpted head: brow ridge, sunk
# eyes with lids, a nose with nostrils, lips, cheekbones, ears. Static so the survivor
# page can hang the same figure in its mugshot.
static func build_figure(root: Node3D, look: Dictionary, background: String, species := "human") -> void:
	var skin_c := skin_of(species, look)
	var skin := _cmat(skin_c, 0.62, 0.6 if species == "robot" else 0.0, 2 if species == "robot" else 3)
	var pal: Array = {
		"soldier": [Color(0.27, 0.3, 0.2), Color(0.22, 0.23, 0.18)],
		"medic": [Color(0.6, 0.61, 0.58), Color(0.24, 0.26, 0.3)],
		"mechanic": [Color(0.36, 0.22, 0.13), Color(0.2, 0.25, 0.32)],
		"hunter": [Color(0.3, 0.28, 0.2), Color(0.28, 0.24, 0.18)],
		"drifter": [Color(0.38, 0.33, 0.28), Color(0.27, 0.24, 0.21)],
	}.get(background, [Color(0.3, 0.3, 0.26), Color(0.24, 0.24, 0.22)])
	var top := _cmat(pal[0], 0.86)
	var top_dk := _cmat((pal[0] as Color).darkened(0.28), 0.88)
	var pants := _cmat(pal[1], 0.9)
	var pants_dk := _cmat((pal[1] as Color).darkened(0.25), 0.9)
	var leather := _cmat(Color(0.17, 0.115, 0.08), 0.55)
	var leather_lt := _cmat(Color(0.3, 0.2, 0.12), 0.6)
	var steel := _cmat(Color(0.5, 0.5, 0.48), 0.35, 0.75)
	var rubber := _cmat(Color(0.05, 0.05, 0.045), 0.92, 0.0, 1)
	var webbing := _cmat(Color(0.2, 0.19, 0.14), 0.9)
	var bw: float = [0.92, 1.0, 1.18][clampi(int(look.get("build", 1)), 0, 2)]
	var zs := 0.78 + 0.22 * bw
	var hidx := clampi(int(look.get("head", 0)), 0, 3)
	# ---------------- legs and boots ----------------
	for sx in [-1.0, 1.0]:
		var lx: float = sx * 0.107 * bw
		_mesh(root, _tube([Vector3(sx * 0.086 * bw, 0.99, 0.0), Vector3(sx * 0.094 * bw, 0.8, 0.006), Vector3(sx * 0.1 * bw, 0.6, 0.012),
			Vector3(sx * 0.103 * bw, 0.5, 0.014), Vector3(sx * 0.105 * bw, 0.38, 0.0), Vector3(lx, 0.24, -0.006)],
			[0.1 * bw, 0.09 * bw, 0.072 * bw, 0.067 * bw, 0.069 * bw, 0.058 * bw], 1.0, Vector3.BACK, 14), pants)
		# boot: shaft, foot, a cleated sole, a padded cuff, laces up the front
		_mesh(root, _tube([Vector3(lx, 0.27, -0.008), Vector3(lx, 0.15, -0.012), Vector3(lx, 0.075, -0.004)], [0.066 * bw, 0.063 * bw, 0.062 * bw], 1.0, Vector3.BACK, 14, false), leather)
		_mesh(root, _tube([Vector3(lx, 0.08, -0.045), Vector3(lx, 0.075, 0.05), Vector3(lx, 0.058, 0.14), Vector3(lx, 0.046, 0.18)],
			[0.058 * bw, 0.057 * bw, 0.048 * bw, 0.034 * bw], 0.74, Vector3.UP, 14), leather)
		_mesh(root, _tube([Vector3(lx, 0.022, -0.06), Vector3(lx, 0.022, 0.05), Vector3(lx, 0.024, 0.19)], [0.064 * bw, 0.066 * bw, 0.05 * bw], 0.3, Vector3.UP, 14), rubber)
		_mesh(root, _tube([Vector3(lx, 0.285, -0.008), Vector3(lx, 0.255, -0.008)], [0.071 * bw, 0.071 * bw], 1.0, Vector3.BACK, 14), leather_lt)
		for k in 4:
			var ly := 0.1 + k * 0.042
			_part(root, BoxMesh.new(), Vector3(lx, ly, 0.054 * bw + 0.012 - k * 0.002), webbing, Vector3(-18 if k == 0 else -4, 0, 0), Vector3(0.05 * bw, 0.007, 0.012))
		# cargo pocket on the outer thigh, a flap over it
		if background in ["soldier", "mechanic", "hunter"]:
			var px: float = sx * (0.096 * bw + 0.085 * bw)
			_part(root, BoxMesh.new(), Vector3(px, 0.72, 0.012), pants_dk, Vector3(0, 0, sx * 2.0), Vector3(0.028, 0.13, 0.1))
			_part(root, BoxMesh.new(), Vector3(px + sx * 0.004, 0.79, 0.012), pants_dk, Vector3(0, 0, sx * 2.0), Vector3(0.03, 0.03, 0.106))
		if background == "soldier":
			_part(root, _sphere(0.05), Vector3(sx * 0.103 * bw, 0.51, 0.067 * bw + 0.008), rubber, Vector3.ZERO, Vector3(1.05 * bw, 1.25, 0.55))   # knee pad
			_mesh(root, _tube([Vector3(sx * 0.103 * bw - 0.06 * bw, 0.5, 0.02), Vector3(sx * 0.103 * bw, 0.5, 0.074 * bw), Vector3(sx * 0.103 * bw + 0.06 * bw, 0.5, 0.02)], [0.01, 0.01, 0.01], 0.35, Vector3.UP, 6, false), webbing)
	# ---------------- pelvis, belt ----------------
	var hip_rows: Array = []
	for r in [[0.84, 0.06, 0.05, 0.05, 0.0], [0.9, 0.15, 0.09, 0.108, 0.0], [0.98, 0.168, 0.098, 0.114, 0.0], [1.06, 0.162, 0.098, 0.104, 0.004], [1.12, 0.152, 0.096, 0.098, 0.006]]:
		hip_rows.append([r[0], float(r[1]) * bw, float(r[2]) * zs, float(r[3]) * zs, r[4]])
	_mesh(root, _shell(hip_rows), pants)
	_mesh(root, _shell(_band(hip_rows, 1.045, 1.095, 0.007)), leather)
	_part(root, BoxMesh.new(), Vector3(0, 1.07, _surf_z(hip_rows, 1.07, 0.0) + 0.008), steel, Vector3.ZERO, Vector3(0.056, 0.042, 0.012))   # buckle
	for sx in [-1.0, 1.0]:
		var bx: float = sx * 0.13 * bw
		_part(root, BoxMesh.new(), Vector3(bx, 1.03, _surf_z(hip_rows, 1.03, bx) + 0.018), webbing, Vector3(0, sx * 26.0, 0), Vector3(0.07, 0.085, 0.04))   # belt pouch
		_part(root, BoxMesh.new(), Vector3(bx, 1.072, _surf_z(hip_rows, 1.07, bx) + 0.02), webbing, Vector3(-8, sx * 26.0, 0), Vector3(0.074, 0.022, 0.046))   # its flap
	# ---------------- torso (shirt) ----------------
	var t_rows: Array = []
	for r in [[0.99, 0.15, 0.09, 0.1, 0.0], [1.1, 0.147, 0.092, 0.095, 0.005], [1.2, 0.157, 0.1, 0.096, 0.01], [1.3, 0.174, 0.116, 0.101, 0.012],
			[1.4, 0.187, 0.122, 0.106, 0.01], [1.48, 0.19, 0.11, 0.106, 0.0], [1.54, 0.166, 0.086, 0.092, -0.005], [1.585, 0.1, 0.062, 0.066, -0.005], [1.605, 0.058, 0.05, 0.05, -0.005]]:
		t_rows.append([r[0], float(r[1]) * bw, float(r[2]) * zs, float(r[3]) * zs, r[4]])
	_mesh(root, _shell(t_rows), skin if species == "robot" else top)
	# shirt placket and a breast pocket for the shirted ones
	if background in ["mechanic", "drifter", "hunter"]:
		_mesh(root, _tube([Vector3(0, 1.56, _surf_z(t_rows, 1.56, 0.0) + 0.002), Vector3(0, 1.4, _surf_z(t_rows, 1.4, 0.0) + 0.002), Vector3(0, 1.16, _surf_z(t_rows, 1.16, 0.0) + 0.002)], [0.012, 0.012, 0.012], 0.25, Vector3.BACK, 6, false), top_dk)
		for k in 4:
			var by := 1.5 - k * 0.1
			_part(root, _sphere(0.006), Vector3(0, by, _surf_z(t_rows, by, 0.0) + 0.006), _cmat(Color(0.7, 0.66, 0.58), 0.5), Vector3.ZERO, Vector3(1, 1, 0.5))
		var pkx := 0.085 * bw
		_part(root, BoxMesh.new(), Vector3(pkx, 1.4, _surf_z(t_rows, 1.4, pkx) + 0.004), top_dk, Vector3(0, 22, 0), Vector3(0.07, 0.075, 0.008))
	# ---------------- arms and hands ----------------
	var full_sleeve := background in ["soldier", "medic", "mechanic", "drifter"]
	var sleeve := top
	if background == "drifter":
		sleeve = _cmat(Color(0.47, 0.39, 0.27), 0.92)   # the duster's own sleeves
	var glove: Material = null
	match background:
		"soldier": glove = _cmat(Color(0.16, 0.16, 0.13), 0.75)
		"mechanic": glove = _cmat(Color(0.34, 0.24, 0.14), 0.7)
		"medic": glove = _cmat(Color(0.3, 0.46, 0.58), 0.38)
	for sx in [-1.0, 1.0]:
		var sh := Vector3(sx * 0.186 * bw, 1.478, -0.006)
		var el := Vector3(sx * 0.236 * bw, 1.22, -0.012)
		var wr := Vector3(sx * 0.262 * bw, 0.955, 0.028)
		var up_pts := [sh + Vector3(-sx * 0.006, 0.012, 0), Vector3(sx * 0.206 * bw, 1.42, -0.01), Vector3(sx * 0.222 * bw, 1.32, -0.012), el]
		var up_r := [0.06 * bw, 0.054 * bw, 0.048 * bw, 0.042 * bw]
		var lo_pts := [el, Vector3(sx * 0.246 * bw, 1.12, 0.004), Vector3(sx * 0.256 * bw, 1.03, 0.02), wr]
		var lo_r := [0.045 * bw, 0.046 * bw, 0.038 * bw, 0.031 * bw]
		var grow := 1.08 if full_sleeve else 1.05
		_part(root, _sphere(0.056 * bw), sh - Vector3(sx * 0.01, 0.006, 0), sleeve, Vector3.ZERO, Vector3(0.95, 0.8, 0.92))   # deltoid under the sleeve
		_mesh(root, _tube(up_pts, up_r.map(func(r): return float(r) * grow), 1.0, Vector3.BACK, 14), sleeve)
		if full_sleeve:
			_mesh(root, _tube(lo_pts, lo_r.map(func(r): return float(r) * 1.1), 1.0, Vector3.BACK, 14), sleeve)
			_mesh(root, _tube([wr + Vector3(0, 0.045, -0.004), wr + Vector3(0, 0.012, 0.0)], [0.04 * bw, 0.04 * bw], 1.0, Vector3.BACK, 14), top_dk if background != "drifter" else _cmat(Color(0.36, 0.29, 0.19), 0.92))   # cuff
		else:
			_mesh(root, _tube(lo_pts, lo_r, 1.0, Vector3.BACK, 12), skin)
			_mesh(root, _tube([el + Vector3(0, 0.03, 0), el - Vector3(0, 0.02, 0)], [0.056 * bw, 0.056 * bw], 1.0, Vector3.BACK, 14), top_dk)   # sleeve rolled to the elbow
			if background == "hunter":   # leather bracer laced over the forearm
				_mesh(root, _tube([lo_pts[1] + Vector3(0, -0.01, 0), wr + Vector3(0, 0.02, 0)], [0.05 * bw, 0.039 * bw], 1.0, Vector3.BACK, 12), leather_lt)
		# hand: a flattened palm, fingers curled in, a thumb along the front
		var hm: Material = glove if glove != null else skin
		var kn := Vector3(sx * 0.263 * bw, 0.865, 0.04)
		_mesh(root, _tube([wr, Vector3(sx * 0.266 * bw, 0.905, 0.035), kn], [0.031, 0.037, 0.034], 0.52, Vector3.RIGHT, 12), hm)
		_mesh(root, _tube([kn, Vector3(sx * 0.259 * bw, 0.828, 0.05), Vector3(sx * 0.25 * bw, 0.805, 0.043)], [0.032, 0.028, 0.022], 0.56,
			Vector3.RIGHT, 12), skin if background == "hunter" else hm)
		_mesh(root, _tube([Vector3(sx * 0.255 * bw, 0.925, 0.055), Vector3(sx * 0.246 * bw, 0.888, 0.071), Vector3(sx * 0.24 * bw, 0.866, 0.074)], [0.014, 0.012, 0.01], 1.0, Vector3.BACK, 8), skin if background == "hunter" else hm)
		if background == "drifter":   # rag wrapped over the knuckles
			_mesh(root, _tube([kn + Vector3(0, 0.022, -0.004), kn - Vector3(0, 0.006, 0)], [0.036, 0.036], 0.58, Vector3.RIGHT, 12), _cmat(Color(0.5, 0.45, 0.36), 0.95))
		if glove != null and background != "medic":
			_mesh(root, _tube([wr + Vector3(0, 0.028, 0), wr - Vector3(0, 0.004, 0)], [0.036, 0.036], 1.0, Vector3.BACK, 12), hm)   # gauntlet cuff
	# ---------------- neck and head ----------------
	_mesh(root, _tube([Vector3(0, 1.55, -0.006), Vector3(0, 1.64, -0.002), Vector3(0, 1.71, 0.002)], [0.058, 0.052, 0.05], 1.0, Vector3.BACK, 14), skin)
	var hs: Vector3 = [Vector3(0.95, 1.08, 1.0), Vector3(1.05, 1.0, 1.04), Vector3(0.92, 1.16, 0.98), Vector3(1.07, 1.02, 1.02)][hidx]
	var jaw: float = [1.1, 0.95, 1.0, 1.18][hidx]
	var head := Node3D.new()
	head.position = Vector3(0, 1.79, 0.012)
	head.scale = hs
	root.add_child(head)
	var hrows := _head_rows(jaw)
	# the head shell gets the face pass (stubble, eye shadow) in its own material
	var face_skin := _cmat(skin_c, 0.72, 0.6 if species == "robot" else 0.0, 2 if species == "robot" else 3)
	if species != "robot":
		face_skin.set_shader_parameter("face", 1.0)
	_mesh(head, _shell(hrows, 22), face_skin)
	var socket := _cmat(skin_c.darkened(0.55), 0.8, 0.0, 3)
	var lid := _cmat(skin_c.darkened(0.08), 0.62, 0.0, 3)
	var lip := _cmat(skin_c.lerp(Color(0.5, 0.2, 0.18), 0.35).darkened(0.12), 0.55, 0.0, 3)
	var hair_c: Color = [Color(0.1, 0.08, 0.06), Color(0.62, 0.14, 0.08), Color(0.17, 0.12, 0.08), Color(0.08, 0.07, 0.06), Color(0.13, 0.095, 0.065), Color(0.2, 0.17, 0.12)][clampi(int(look.get("hair", 0)), 0, 5)]
	var brow_hair := _cmat(hair_c.darkened(0.1) if int(look.get("hair", 0)) != 1 else Color(0.14, 0.1, 0.07), 0.9)
	face_skin.set_shader_parameter("stubble", (hair_c if int(look.get("hair", 0)) != 1 else Color(0.3, 0.12, 0.07)).lerp(skin_c, 0.3))
	var robot := species == "robot"
	var eye_white := _cmat(Color(0.66, 0.62, 0.56), 0.3)
	var iris := _cmat(Color(0.06, 0.05, 0.04) if not robot else Color(1, 0.15, 0.1), 0.25)
	for sx in [-1.0, 1.0]:
		var ex: float = sx * 0.034
		_part(head, _sphere(0.021), Vector3(ex, 0.014, _surf_z(hrows, 0.014, ex) - 0.012), socket, Vector3.ZERO, Vector3(1.0, 0.62, 0.55))   # shadowed socket
		_part(head, _sphere(0.0115), Vector3(ex, 0.013, _surf_z(hrows, 0.013, ex) - 0.009), eye_white)
		_part(head, _sphere(0.0064), Vector3(ex + sx * 0.001, 0.013, _surf_z(hrows, 0.013, ex) + 0.0012), iris, Vector3.ZERO, Vector3(1, 1, 0.6))
		# heavy upper lid and a thin lower one
		_mesh(head, _tube([Vector3(sx * 0.021, 0.021, _surf_z(hrows, 0.021, 0.021) - 0.002), Vector3(ex, 0.0245, _surf_z(hrows, 0.0245, ex) + 0.0012), Vector3(sx * 0.048, 0.019, _surf_z(hrows, 0.019, 0.048) - 0.003)],
			[0.0042, 0.005, 0.0038], 1.0, Vector3.BACK, 8), lid)
		_mesh(head, _tube([Vector3(sx * 0.023, 0.005, _surf_z(hrows, 0.005, 0.023) - 0.003), Vector3(ex, 0.003, _surf_z(hrows, 0.003, ex) - 0.0012), Vector3(sx * 0.046, 0.006, _surf_z(hrows, 0.006, 0.046) - 0.004)],
			[0.003, 0.0034, 0.0028], 1.0, Vector3.BACK, 8), lid)
		# brow ridge with the eyebrow on it
		var bp := [Vector3(sx * 0.008, 0.036, _surf_z(hrows, 0.036, 0.008) + 0.002), Vector3(sx * 0.032, 0.038, _surf_z(hrows, 0.038, 0.032) + 0.003), Vector3(sx * 0.057, 0.031, _surf_z(hrows, 0.031, 0.057) + 0.002)]
		_mesh(head, _tube(bp, [0.009, 0.0105, 0.008], 0.55, Vector3.BACK, 10), skin)
		_mesh(head, _tube(bp.map(func(p): return (p as Vector3) + Vector3(0, 0.006, 0.004)), [0.0035, 0.0045, 0.003], 0.6, Vector3.BACK, 6), brow_hair)
		# cheekbone, nostril wing, ear
		var cx: float = sx * 0.05
		_part(head, _sphere(0.022), Vector3(cx, -0.008, _surf_z(hrows, -0.008, cx) - 0.019), skin, Vector3(0, sx * 20.0, 0), Vector3(1.0, 0.6, 0.8))
		_part(head, _sphere(0.0105), Vector3(sx * 0.0125, -0.035, _surf_z(hrows, -0.035, 0.0) + 0.012), skin, Vector3.ZERO, Vector3(0.9, 0.78, 1.0))
		_part(head, _sphere(0.03), Vector3(sx * 0.084, -0.004, -0.012), skin, Vector3(0, sx * -18.0, 0), Vector3(0.36, 1.0, 0.7))
		_part(head, _sphere(0.018), Vector3(sx * 0.09, -0.004, -0.008), socket, Vector3(0, sx * -18.0, 0), Vector3(0.3, 0.9, 0.6))
	# nose: bridge, a tip with some weight, the septum under it
	var nz := _surf_z(hrows, 0.0, 0.0)
	_mesh(head, _tube([Vector3(0, 0.03, _surf_z(hrows, 0.03, 0.0) - 0.002), Vector3(0, 0.0, nz + 0.01), Vector3(0, -0.028, nz + 0.024), Vector3(0, -0.04, nz + 0.012)],
		[0.0085, 0.0105, 0.0145, 0.008], 0.95, Vector3.BACK, 10), skin)
	# mouth set hard: upper lip, lower lip, the line between
	var mz := _surf_z(hrows, -0.062, 0.0)
	_mesh(head, _tube([Vector3(-0.026, -0.061, mz - 0.006), Vector3(-0.011, -0.058, mz + 0.003), Vector3(0, -0.059, mz + 0.005), Vector3(0.011, -0.058, mz + 0.003), Vector3(0.026, -0.061, mz - 0.006)],
		[0.003, 0.0055, 0.0055, 0.0055, 0.003], 0.8, Vector3.UP, 8), lip)
	_mesh(head, _tube([Vector3(-0.022, -0.069, mz - 0.007), Vector3(0, -0.071, mz + 0.002), Vector3(0.022, -0.069, mz - 0.007)], [0.004, 0.0065, 0.004], 0.8, Vector3.UP, 8), lip)
	_mesh(head, _tube([Vector3(-0.027, -0.0645, mz - 0.004), Vector3(0, -0.0645, mz + 0.006), Vector3(0.027, -0.0645, mz - 0.004)], [0.0018, 0.0022, 0.0018], 1.0, Vector3.UP, 6), socket)
	# grit: a scar for the soldier
	if background == "soldier" and not robot:
		_mesh(head, _tube([Vector3(0.05, 0.02, _surf_z(hrows, 0.02, 0.05) + 0.001), Vector3(0.058, -0.03, _surf_z(hrows, -0.03, 0.058) + 0.001)], [0.0022, 0.0022], 1.0, Vector3.BACK, 6), _cmat(skin_c.lerp(Color(0.6, 0.35, 0.32), 0.5), 0.5, 0.0, 3))
	# ---------------- hair ----------------
	var cap_rows := _hair_rows(hrows, -0.02)
	var hair := _cmat(hair_c, 0.92)
	var hstyle := clampi(int(look.get("hair", 0)), 0, 5)
	var cap_tilt := Vector3.ZERO
	match hstyle:
		1:   # mohawk: sides shaved to stubble, a stiff dyed fin from brow to nape
			_mesh(head, _shell(_grow(cap_rows, 0.0025), 22), _cmat(skin_c.lerp(Color(0.1, 0.08, 0.06), 0.5), 0.9, 0.0, 3), Vector3(0, 0.002, 0), cap_tilt)
			_mesh(head, _tube([Vector3(0, 0.09, 0.07), Vector3(0, 0.135, 0.035), Vector3(0, 0.158, -0.022), Vector3(0, 0.142, -0.075), Vector3(0, 0.096, -0.108)],
				[0.026, 0.038, 0.044, 0.036, 0.022], 0.28, Vector3.RIGHT, 12), hair)
		2:   # shaggy: a thick mop down to the ears, loose locks at the sides and nape
			_mesh(head, _shell(_grow(_hair_rows(hrows, -0.045), 0.011), 22), hair, Vector3(0, 0.004, -0.004))
			for k in 7:
				var a := lerpf(1.25, TAU - 1.25, float(k) / 6.0)   # sides and nape only, never over the face
				var d := Vector3(sin(a), 0.0, cos(a))
				var p0 := Vector3(d.x * 0.085, 0.03, d.z * 0.1 - 0.01)
				_mesh(head, _tube([p0, p0 + Vector3(d.x * 0.012, -0.045, d.z * 0.012), p0 + Vector3(d.x * 0.006, -0.075, d.z * 0.02)], [0.016, 0.012, 0.004], 0.5, d, 8), hair)
		3:   # buzzcut
			_mesh(head, _shell(_grow(cap_rows, 0.003), 22), hair, Vector3(0, 0.002, 0), cap_tilt)
		4:   # topknot: tight sides, a bun tied at the crown
			_mesh(head, _shell(_grow(cap_rows, 0.004), 22), hair, Vector3(0, 0.002, 0), cap_tilt)
			_part(head, _sphere(0.036), Vector3(0, 0.155, -0.055), hair, Vector3(30, 0, 0), Vector3(1.0, 0.85, 1.0))
			_mesh(head, _tube([Vector3(0, 0.13, -0.05), Vector3(0, 0.142, -0.054)], [0.02, 0.02], 1.0, Vector3.BACK, 10), leather)
		5:   # wild spikes, bleached and dyed
			_mesh(head, _shell(_grow(cap_rows, 0.004), 22), _cmat(Color(0.22, 0.18, 0.12), 0.92), Vector3(0, 0.002, 0), cap_tilt)
			var cols := [Color(0.86, 0.82, 0.55), Color(0.2, 0.62, 0.6), Color(0.85, 0.42, 0.12)]
			for i in 9:
				var a := float(i) / 9.0 * TAU
				var tilt := 0.55 if i % 2 == 0 else 0.9
				var d := Vector3(cos(a) * sin(tilt), cos(tilt), sin(a) * sin(tilt) - 0.15).normalized()
				var p0 := Vector3(d.x * 0.075, 0.07 + d.y * 0.07, d.z * 0.085 - 0.015)
				_mesh(head, _tube([p0, p0 + d * 0.1], [0.02, 0.003], 1.0, Vector3.BACK, 8, false), _cmat(cols[i % 3], 0.85))
		_:
			pass
	# ---------------- background kit ----------------
	match background:
		"soldier":
			# plate carrier over the shirt: front and back plates, shoulder straps, three
			# mag pouches with flaps, a name tape, a radio on the left shoulder strap
			var pc := _cmat(Color(0.3, 0.29, 0.2), 0.9)
			var pc_dk := _cmat(Color(0.23, 0.22, 0.15), 0.9)
			var cr := _band(t_rows, 1.15, 1.47, 0.02, 4)
			for r in cr:
				r[2] = float(r[2]) + 0.012
			_mesh(root, _shell(cr), pc)
			_mesh(root, _shell(_band(t_rows, 1.15, 1.19, 0.026)), pc_dk)   # cummerbund edge
			for sx in [-1.0, 1.0]:
				var spx: float = sx * 0.105 * bw
				_mesh(root, _tube([Vector3(spx, 1.45, _surf_z(t_rows, 1.45, spx) + 0.02), Vector3(sx * 0.115 * bw, 1.555, 0.03), Vector3(sx * 0.115 * bw, 1.565, -0.03), Vector3(spx, 1.45, _surf_z(t_rows, 1.45, spx, -1.0) - 0.02)],
					[0.026, 0.026, 0.026, 0.026], 0.3, Vector3.UP, 8), pc)
			for k in 3:
				var mx: float = (k - 1) * 0.085 * bw
				var mz2 := _surf_z(cr, 1.25, mx)
				_part(root, BoxMesh.new(), Vector3(mx, 1.245, mz2 + 0.02), pc_dk, Vector3(0, -mx * 140.0, 0), Vector3(0.072, 0.115, 0.045))
				_part(root, BoxMesh.new(), Vector3(mx, 1.3, mz2 + 0.025), pc, Vector3(-10, -mx * 140.0, 0), Vector3(0.077, 0.03, 0.05))
			_part(root, BoxMesh.new(), Vector3(0.06 * bw, 1.4, _surf_z(cr, 1.4, 0.06 * bw) + 0.004), _cmat(Color(0.5, 0.47, 0.34), 0.9), Vector3(0, -12, 0), Vector3(0.09, 0.026, 0.006))   # name tape
			_part(root, BoxMesh.new(), Vector3(-0.1 * bw, 1.42, _surf_z(cr, 1.42, -0.1 * bw) + 0.025), rubber, Vector3(0, 20, 0), Vector3(0.04, 0.09, 0.03))   # radio
			_mesh(root, _tube([Vector3(-0.112 * bw, 1.465, _surf_z(cr, 1.42, -0.1 * bw) + 0.03), Vector3(-0.12 * bw, 1.56, _surf_z(cr, 1.42, -0.1 * bw) + 0.01)], [0.005, 0.003], 1.0, Vector3.BACK, 6, false), rubber)   # its antenna
			# high mandarin collar
			_mesh(root, _shell(_band(t_rows, 1.57, 1.615, 0.016)), top_dk)
		"medic", "mechanic":
			# pack on the back, straps over the shoulders following the chest
			var pack := _cmat((pal[1] as Color).darkened(0.12) if background == "medic" else Color(0.26, 0.22, 0.15), 0.9)
			var bz := _surf_z(t_rows, 1.33, 0.0, -1.0)
			_part(root, BoxMesh.new(), Vector3(0, 1.33, bz - 0.06), pack, Vector3.ZERO, Vector3(0.3 * bw, 0.36, 0.12))
			_part(root, BoxMesh.new(), Vector3(0, 1.25, bz - 0.125), pack, Vector3(4, 0, 0), Vector3(0.24 * bw, 0.15, 0.04))   # front pocket
			_part(root, _cylinder(0.05, 0.05, 0.32 * bw), Vector3(0, 1.545, bz - 0.06), _cmat(Color(0.3, 0.3, 0.24), 0.95), Vector3(0, 0, 90))   # bedroll
			for sx in [-1.0, 1.0]:
				var spx: float = sx * 0.1 * bw
				var pts := [Vector3(spx, 1.22, _surf_z(t_rows, 1.22, spx) + 0.006), Vector3(spx, 1.38, _surf_z(t_rows, 1.38, spx) + 0.007),
					Vector3(sx * 0.11 * bw, 1.5, _surf_z(t_rows, 1.5, sx * 0.11 * bw) + 0.008), Vector3(sx * 0.115 * bw, 1.565, 0.02), Vector3(sx * 0.115 * bw, 1.56, -0.04), Vector3(spx, 1.47, bz - 0.01)]
				_mesh(root, _tube(pts, [0.02, 0.021, 0.021, 0.021, 0.021, 0.02], 0.28, Vector3.BACK, 8), webbing)
				_part(root, BoxMesh.new(), Vector3(spx, 1.3, _surf_z(t_rows, 1.3, spx) + 0.012), steel, Vector3.ZERO, Vector3(0.034, 0.014, 0.006))   # strap buckle
			_mesh(root, _tube([Vector3(-0.1 * bw, 1.36, _surf_z(t_rows, 1.36, -0.1 * bw) + 0.01), Vector3(0.1 * bw, 1.36, _surf_z(t_rows, 1.36, 0.1 * bw) + 0.01)], [0.011, 0.011], 0.3, Vector3.BACK, 6), webbing)   # sternum strap
			# turned-down collar
			_part(root, _torus(0.05, 0.085), Vector3(0, 1.585, -0.004), top_dk, Vector3(8, 0, 0), Vector3(1.08 * bw, 1.4, 0.95))
	match background:
		"medic":
			var px := -0.085 * bw
			var pz := _surf_z(t_rows, 1.43, px) + 0.004
			_part(root, BoxMesh.new(), Vector3(px, 1.43, pz), _cmat(Color(0.9, 0.88, 0.84)), Vector3(0, -24, 0), Vector3(0.075, 0.075, 0.006))
			_part(root, BoxMesh.new(), Vector3(px, 1.43, pz + 0.004), _cmat(Color(0.72, 0.08, 0.06)), Vector3(0, -24, 0), Vector3(0.056, 0.017, 0.004))
			_part(root, BoxMesh.new(), Vector3(px, 1.43, pz + 0.004), _cmat(Color(0.72, 0.08, 0.06)), Vector3(0, -24, 0), Vector3(0.017, 0.056, 0.004))
			_mesh(root, _tube([Vector3(-0.21 * bw, 1.42, -0.01), Vector3(-0.218 * bw, 1.37, -0.012)], [0.064 * bw, 0.06 * bw], 1.0, Vector3.BACK, 14, false), _cmat(Color(0.82, 0.12, 0.08)))   # armband
			_part(root, BoxMesh.new(), Vector3(0.16 * bw, 1.0, _surf_z(hip_rows, 1.0, 0.16 * bw) + 0.03), _cmat(Color(0.55, 0.53, 0.46)), Vector3(0, 40, 0), Vector3(0.11, 0.11, 0.07))   # med pouch
			_part(root, BoxMesh.new(), Vector3(0.16 * bw, 1.0, _surf_z(hip_rows, 1.0, 0.16 * bw) + 0.066), _cmat(Color(0.72, 0.08, 0.06)), Vector3(0, 40, 0), Vector3(0.04, 0.012, 0.004))
		"mechanic":
			# welding goggles pushed up on the forehead
			_mesh(head, _shell(_band(hrows, 0.062, 0.084, 0.004)), leather)
			for sx in [-1.0, 1.0]:
				var gx: float = sx * 0.036
				var gz := _surf_z(hrows, 0.074, gx)
				_part(head, _cylinder(0.023, 0.025, 0.026), Vector3(gx, 0.074, gz + 0.01), steel, Vector3(90, 0, 0))
				_part(head, _cylinder(0.018, 0.018, 0.004), Vector3(gx, 0.074, gz + 0.024), _cmat(Color(0.5, 0.75, 0.3), 0.1, 0.4), Vector3(90, 0, 0))
			# wrench and rag on the hip, grease on the coveralls
			_part(root, BoxMesh.new(), Vector3(0.19 * bw, 0.93, 0.05), steel, Vector3(0, 0, 12), Vector3(0.026, 0.22, 0.012))
			_part(root, _torus(0.012, 0.026), Vector3(0.205 * bw, 0.83, 0.05), steel, Vector3(90, 0, 12))
			_mesh(root, _tube([Vector3(-0.16 * bw, 1.0, 0.07), Vector3(-0.172 * bw, 0.9, 0.08), Vector3(-0.168 * bw, 0.82, 0.075)], [0.022, 0.026, 0.018], 0.35, Vector3.BACK, 8), _cmat(Color(0.55, 0.18, 0.1), 0.95))
		"hunter":
			var cloak := _cmat(Color(0.18, 0.22, 0.15), 0.95)
			_part(root, _open_coat(0.235 * bw, 0.33 * bw, 0.95, 74.0), Vector3(0, 1.03, -0.02), cloak, Vector3.ZERO, Vector3(1, 1, 0.72))   # cloak, open at the front
			_part(root, _sphere(0.14), Vector3(0, 1.62, -0.09), cloak, Vector3(-10, 0, 0), Vector3(1.0, 0.62, 0.72))   # hood down, bunched at the nape
			_part(root, _torus(0.05, 0.09), Vector3(0, 1.59, -0.006), cloak, Vector3(10, 0, 0), Vector3(1.1 * bw, 1.5, 1.0))   # cowl
			# quiver across the back, arrows standing out of it, its strap across the chest
			_part(root, _cylinder(0.045, 0.038, 0.55), Vector3(0.09, 1.36, -0.17), leather, Vector3(0, 0, -22))
			for k in 4:
				var ax := 0.09 + 0.09 + k * 0.012
				_part(root, _cylinder(0.003, 0.003, 0.16), Vector3(ax, 1.68 + k * 0.006, -0.17 + (k % 2) * 0.012), _cmat(Color(0.45, 0.36, 0.22)), Vector3(0, 0, -22))
				_part(root, BoxMesh.new(), Vector3(ax + 0.03, 1.75 + k * 0.006, -0.17 + (k % 2) * 0.012), _cmat(Color(0.7, 0.66, 0.55)), Vector3(0, 0, -22), Vector3(0.004, 0.05, 0.016))
			_mesh(root, _tube([Vector3(0.12 * bw, 1.53, _surf_z(t_rows, 1.53, 0.12 * bw) + 0.004), Vector3(0.0, 1.36, _surf_z(t_rows, 1.36, 0.0) + 0.006), Vector3(-0.13 * bw, 1.17, _surf_z(t_rows, 1.17, -0.13 * bw) + 0.006)], [0.013, 0.013, 0.013], 0.3, Vector3.BACK, 8), leather)
			_part(root, BoxMesh.new(), Vector3(-0.16 * bw, 0.98, _surf_z(hip_rows, 0.98, -0.16 * bw) + 0.01), leather, Vector3(0, -40, -6), Vector3(0.03, 0.2, 0.035))   # knife sheath
		"drifter":
			# duster hanging open over the shirt, lapels turned back
			var coat := _cmat(Color(0.47, 0.39, 0.27), 0.92)
			_part(root, _open_coat(0.222 * bw, 0.31 * bw, 0.92, 56.0), Vector3(0, 1.04, 0.0), coat, Vector3.ZERO, Vector3(1, 1, 0.7))
			for sx in [-1.0, 1.0]:
				var lpx: float = sx * 0.085 * bw
				_part(root, BoxMesh.new(), Vector3(lpx, 1.44, _surf_z(t_rows, 1.44, lpx) + 0.008), _cmat(Color(0.38, 0.31, 0.21), 0.92), Vector3(-6, sx * 14.0, sx * -24.0), Vector3(0.06, 0.17, 0.014))
			# knit beanie with a turned-up brim
			var bn := _grow(cap_rows, 0.012)
			_mesh(head, _shell(bn, 22), _cmat(Color(0.36, 0.24, 0.15), 0.95), Vector3(0, 0.012, -0.004), Vector3(-8, 0, 0))
			_mesh(head, _shell(_band(hrows, 0.012, 0.042, 0.016)), _cmat(Color(0.42, 0.29, 0.18), 0.95), Vector3(0, 0.0, -0.004), Vector3(-8, 0, 0))
			# satchel on the hip, its strap across the chest
			_part(root, BoxMesh.new(), Vector3(-0.21 * bw, 0.97, 0.07), leather, Vector3(0, -20, -6), Vector3(0.17, 0.14, 0.07))
			_part(root, BoxMesh.new(), Vector3(-0.205 * bw, 1.025, 0.1), leather_lt, Vector3(-14, -20, -6), Vector3(0.175, 0.06, 0.012))   # its flap
			_mesh(root, _tube([Vector3(0.13 * bw, 1.55, 0.0), Vector3(0.1 * bw, 1.48, _surf_z(t_rows, 1.48, 0.1 * bw) + 0.008), Vector3(0.0, 1.34, _surf_z(t_rows, 1.34, 0.0) + 0.009),
				Vector3(-0.12 * bw, 1.16, _surf_z(t_rows, 1.16, -0.12 * bw) + 0.01), Vector3(-0.2 * bw, 1.02, 0.08)], [0.016, 0.016, 0.016, 0.016, 0.016], 0.28, Vector3.BACK, 8), leather)
			# a faded red scarf wound twice round the neck, one tail hanging
			var scarf := _cmat(Color(0.46, 0.15, 0.09), 0.95)
			_part(root, _torus(0.054, 0.098), Vector3(0, 1.6, 0.008), scarf, Vector3(10, 0, 0), Vector3(1.02, 2.0, 0.98))
			_part(root, _torus(0.05, 0.088), Vector3(0, 1.645, 0.006), scarf, Vector3(16, 20, 0), Vector3(1.0, 1.5, 0.96))
			_mesh(root, _tube([Vector3(0.04, 1.58, _surf_z(t_rows, 1.56, 0.04) + 0.03), Vector3(0.06, 1.48, _surf_z(t_rows, 1.48, 0.06) + 0.02), Vector3(0.07, 1.38, _surf_z(t_rows, 1.38, 0.07) + 0.018)],
				[0.032, 0.03, 0.028], 0.25, Vector3.BACK, 10), scarf)
	if species == "robot":
		_part(root, _sphere(0.05), Vector3(0, 1.36, _surf_z(t_rows, 1.36, 0.0)), _cmat(Color(0.2, 0.9, 1.0), 0.3), Vector3.ZERO, Vector3.ONE)


func _process(delta: float) -> void:
	spin_angle += delta * 0.8
	if model:
		# a three-quarter turntable that sways round the booking pose, and a slow breath
		model.rotation.y = -0.5 + sin(spin_angle * 0.6) * 0.5
	if preview_root:
		var br := sin(Time.get_ticks_msec() * 0.0024)
		preview_root.scale = Vector3(1.16, 1.16 * (1.0 + 0.0045 * br), 1.16 * (1.0 + 0.003 * br))
	board_mat.set_shader_parameter("cur", board.get_local_mouse_position())
	board.rotation = sin(Time.get_ticks_msec() * 0.0006) * 0.004
	_shake = TitleScreen.shake(stage, _shake, delta)

func _confirm() -> void:
	if _leaving:
		return
	_leaving = true
	var pname := name_edit.text.strip_edges()
	if pname == "":
		pname = "Nobody"
	GameData.start_new(pname, background, look)
	SFX.play("levelup", -6.0)
	SFX.play("explosion", -16.0, 0.7)
	var t := create_tween()
	t.tween_method(sky.set_blast, 0.0, 1.0, 0.35).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	t.tween_callback(func(): done.emit(look))

# Mugshot height lines over the intake photo.
class HeightChart extends Control:
	var font: Font
	func _draw() -> void:
		var marks := ["7'", "6'", "5'", "4'", "3'", "2'"]
		for i in marks.size():
			var y := 46.0 + i * 74.0
			var major := Color(0.95, 0.85, 0.65, 0.22)
			draw_line(Vector2(0, y), Vector2(size.x, y), major, 2.0)
			for k in 3:
				var yy := y + (k + 1) * 18.5
				draw_line(Vector2(0, yy), Vector2(18, yy), Color(0.95, 0.85, 0.65, 0.16), 1.0)
				draw_line(Vector2(size.x - 18, yy), Vector2(size.x, yy), Color(0.95, 0.85, 0.65, 0.16), 1.0)
			if font:
				draw_string(font, Vector2(8, y - 6), marks[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1.0, 0.85, 0.6, 0.55))
				draw_string(font, Vector2(size.x - 34, y - 6), marks[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1.0, 0.85, 0.6, 0.55))
		# corner brackets
		var c := Color(1.0, 0.65, 0.2, 0.7)
		var l := 26.0
		for p in [Vector2(10, 10), Vector2(size.x - 10, 10), Vector2(10, size.y - 10), Vector2(size.x - 10, size.y - 10)]:
			var sx := 1.0 if p.x < size.x * 0.5 else -1.0
			var sy := 1.0 if p.y < size.y * 0.5 else -1.0
			draw_line(p, p + Vector2(l * sx, 0), c, 3.0)
			draw_line(p, p + Vector2(0, l * sy), c, 3.0)
		var blink := 0.55 + 0.45 * float(int(Time.get_ticks_msec() / 600) % 2)
		draw_circle(Vector2(24, size.y - 24), 6.0, Color(1.0, 0.25, 0.1, blink))
		if font:
			draw_string(font, Vector2(36, size.y - 17), "REC", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1.0, 0.6, 0.4, 0.7))

	func _process(_d: float) -> void:
		queue_redraw()
