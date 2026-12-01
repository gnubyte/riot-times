class_name TitleScreen
extends Control
# Main menu. WastelandBackdrop paints the living nuclear wasteland (mushroom
# cloud, smog deck, buttes, ruined skyline, dead highway, wreck, dust, ash,
# embers, mouse parallax, cursor light, lightning).
#
# The logo is a welded scrap-metal sign hanging on chains (it swings when you whip
# the mouse), the menu entries are SlabButtons, and a Geiger counter in the corner
# ticks faster the closer the cursor drifts to the blast.
#
# Main.gd passes the actions in; this file is presentation only.
#   cfg = {continue: Callable|null, continue_detail: String, new: Callable,
#          settings: Callable, quit: Callable, stats: String, intro: bool}

const BTN := Vector2(480, 64)
const BTN_GAP := 14.0
const CLOUD_UV := Vector2(0.72, 0.30) # where the shader puts the mushroom cap

var cfg: Dictionary
var stage: Control
var sky: WastelandBackdrop
var sign_root: Control
var plate: ColorRect
var plate_mat: ShaderMaterial
var title_lbl: Label
var menu: Control
var gauge: Gauge
var footer: Control
var ver_lbl: Label
var buttons: Array[SlabButton] = []

var _last_mouse := Vector2.ZERO
var _ang := 0.0
var _ang_v := 0.0
var _shake := 0.0
var _rad := 0.2
var _tick_acc := 0.0

func _init(config: Dictionary) -> void:
	cfg = config
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _ready() -> void:
	theme = UITheme.theme
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage = Control.new()
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	sky = WastelandBackdrop.new()
	stage.add_child(sky)
	_build_sign()
	_build_menu()
	_build_footer()
	_build_gauge()
	SFX.ambience("amb_day", -22.0)
	_intro(bool(cfg.get("intro", true)))
	_last_mouse = get_viewport().get_mouse_position()

# ---------------------------------------------------------------- build
# The hanging scrap-metal title sign. Static so other screens can hang their own.
static func make_sign(text: String, sub: String, sz: Vector2, font_size: int) -> Dictionary:
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.size = sz
	root.pivot_offset = Vector2(sz.x * 0.5, 0.0)
	var glow := TextureRect.new()
	glow.texture = UIArt.glow_texture(128)
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.position = Vector2(-120, 20)
	glow.size = Vector2(sz.x + 240, sz.y + 40)
	glow.modulate = Color(1.0, 0.6, 0.2, 0.32)
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(glow)
	var gt := glow.create_tween().set_loops()
	gt.tween_property(glow, "modulate:a", 0.42, 2.1).set_trans(Tween.TRANS_SINE)
	gt.tween_property(glow, "modulate:a", 0.24, 2.1).set_trans(Tween.TRANS_SINE)
	var pl := ColorRect.new()
	pl.size = sz
	pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pm := ShaderMaterial.new()
	pm.shader = WastelandArt.plate_shader()
	pm.set_shader_parameter("sz", sz)
	pm.set_shader_parameter("top", 86.0)
	pl.material = pm
	root.add_child(pl)
	var tl := metal_label(text, font_size)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tl.position = Vector2(10, 92)
	tl.size = Vector2(sz.x - 20, sz.y - 180)
	root.add_child(tl)
	var sl := Label.new()
	sl.text = sub
	sl.add_theme_font_override("font", WastelandArt.font_stencil())
	sl.add_theme_font_size_override("font_size", 21)
	sl.add_theme_color_override("font_color", Color(0.93, 0.84, 0.66))
	sl.add_theme_color_override("font_outline_color", Color(0.04, 0.02, 0.01, 0.9))
	sl.add_theme_constant_override("outline_size", 6)
	sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sl.position = Vector2(10, sz.y - 92)
	sl.size = Vector2(sz.x - 20, 30)
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(sl)
	return {"root": root, "plate": pl, "mat": pm, "title": tl}

# Big hot-metal lettering (Impact + WastelandArt.metal_shader).
static func metal_label(text: String, font_size: int) -> Label:
	var tl := Label.new()
	tl.text = text
	tl.add_theme_font_override("font", WastelandArt.font_display())
	tl.add_theme_font_size_override("font_size", font_size)
	tl.add_theme_color_override("font_color", Color.WHITE)
	tl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 1.0))
	tl.add_theme_constant_override("outline_size", maxi(6, font_size / 9))
	tl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.7))
	tl.add_theme_constant_override("shadow_offset_x", 0)
	tl.add_theme_constant_override("shadow_offset_y", maxi(3, font_size / 18))
	tl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mm := ShaderMaterial.new()
	mm.shader = WastelandArt.metal_shader()
	tl.material = mm
	# gradient spans the glyphs' cap height around the label's middle
	var fit := func():
		var c := tl.size.y * 0.5
		mm.set_shader_parameter("y0", c - font_size * 0.38)
		mm.set_shader_parameter("y1", c + font_size * 0.38)
		mm.set_shader_parameter("wid", maxf(tl.size.x, 1.0))
	tl.resized.connect(fit)
	fit.call()
	return tl

func _build_sign() -> void:
	var s := make_sign("RIOT TIMES", "SURVIVE THE DEAD  ·  LOOT THE RUINS  ·  ONE LIFE", Vector2(700, 330), 128)
	sign_root = s.root
	plate = s.plate
	plate_mat = s.mat
	title_lbl = s.title
	sign_root.position = Vector2(64, -18)
	stage.add_child(sign_root)

func _build_menu() -> void:
	menu = Control.new()
	menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.position = Vector2(118, 372)
	menu.size = Vector2(BTN.x, 4 * (BTN.y + BTN_GAP))
	stage.add_child(menu)
	var entries: Array = []
	if cfg.get("continue") != null:
		entries.append(["CONTINUE", String(cfg.get("continue_detail", "")), cfg.get("continue"), true])
	entries.append(["NEW SURVIVOR", "", cfg.get("new"), cfg.get("continue") == null])
	entries.append(["SETTINGS", "", cfg.get("settings"), false])
	entries.append(["QUIT", "", cfg.get("quit"), false])
	var y := 0.0
	for i in entries.size():
		var e: Array = entries[i]
		var b := SlabButton.new(String(e[0]), BTN, {"primary": bool(e[3]), "detail": String(e[1]),
			"font_size": 34 if bool(e[3]) else 30, "seed": 0.17 + i * 0.61, "pitch": 1.0 + i * 0.08})
		b.position = Vector2(0, y)
		b.set_meta("rest", b.position)
		var action = e[2]
		b.pressed.connect(func():
			_shake = 10.0
			sky.hot = 1.0)
		b.activated.connect(func():
			if action is Callable and (action as Callable).is_valid():
				(action as Callable).call())
		b.focus_entered.connect(func(): sky.hot = 1.0)
		b.focus_exited.connect(func(): sky.hot = 0.0)
		menu.add_child(b)
		buttons.append(b)
		y += BTN.y + BTN_GAP
	for i in buttons.size():
		var b := buttons[i]
		b.focus_neighbor_top = b.get_path_to(buttons[(i - 1 + buttons.size()) % buttons.size()])
		b.focus_neighbor_bottom = b.get_path_to(buttons[(i + 1) % buttons.size()])
		b.focus_neighbor_left = b.get_path()
		b.focus_neighbor_right = b.get_path()

func _build_footer() -> void:
	footer = VBoxContainer.new()
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	footer.position = Vector2(120, -96)
	footer.add_theme_constant_override("separation", 6)
	stage.add_child(footer)
	var tag := PanelContainer.new()
	tag.add_theme_stylebox_override("panel", tag_style())
	tag.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	footer.add_child(tag)
	var info := Label.new()
	info.text = String(cfg.get("stats", ""))
	info.add_theme_font_override("font", WastelandArt.font_stencil())
	info.add_theme_font_size_override("font_size", 19)
	info.add_theme_color_override("font_color", Color(0.95, 0.8, 0.55))
	tag.add_child(info)
	var hint := Label.new()
	hint.text = "Controller or keyboard & mouse  ·  controls live in Settings"
	hint.add_theme_font_override("font", WastelandArt.font_stencil())
	hint.add_theme_font_size_override("font_size", 15)
	hint.add_theme_color_override("font_color", Color(0.78, 0.68, 0.55, 0.8))
	hint.add_theme_color_override("font_outline_color", Color(0.03, 0.02, 0.01, 0.8))
	hint.add_theme_constant_override("outline_size", 4)
	footer.add_child(hint)

# Dark tag with a rust-orange edge, for small stenciled readouts.
static func tag_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.035, 0.025, 0.78)
	sb.border_color = Color(0.85, 0.55, 0.16, 0.85)
	sb.border_width_left = 4
	sb.content_margin_left = 14
	sb.content_margin_right = 16
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	return sb

func _build_gauge() -> void:
	gauge = Gauge.new()
	gauge.font = WastelandArt.font_stencil()
	gauge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	gauge.size = Gauge.SIZE
	gauge.position = Vector2(-Gauge.SIZE.x - 40, -Gauge.SIZE.y - 50)
	gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(gauge)
	var ver := Label.new()
	ver_lbl = ver
	ver.text = "v2.0  ·  the dead hear everything"
	ver.add_theme_font_override("font", WastelandArt.font_stencil())
	ver.add_theme_font_size_override("font_size", 14)
	ver.add_theme_color_override("font_color", Color(0.75, 0.62, 0.48, 0.75))
	ver.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.position = Vector2(-Gauge.SIZE.x - 40, -40)
	ver.size = Vector2(Gauge.SIZE.x, 20)
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stage.add_child(ver)

# ---------------------------------------------------------------- intro
func _intro(full: bool) -> void:
	var sign_rest := sign_root.position
	if full:
		sky.set_blast(1.0)
		var bt := create_tween()
		bt.tween_method(sky.set_blast, 1.0, 0.0, 2.2).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		SFX.play("explosion", -12.0, 0.55)
		_shake = 16.0
		sign_root.position = sign_rest + Vector2(0, -420)
		var st := create_tween()
		st.tween_interval(0.55)
		st.tween_property(sign_root, "position", sign_rest, 0.85).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		get_tree().create_timer(0.85).timeout.connect(func():
			if is_inside_tree():
				SFX.play("slam", -14.0, 1.2)
				SFX.play("crash", -22.0, 0.8)
				_shake = 9.0
				_ang_v = 0.9)
	else:
		modulate.a = 0.0
		create_tween().tween_property(self, "modulate:a", 1.0, 0.3)
	var base_delay := 1.05 if full else 0.05
	for i in buttons.size():
		var b := buttons[i]
		var rest: Vector2 = b.get_meta("rest")
		b.position = rest + Vector2(-640, 0)
		var t := b.create_tween()
		t.tween_interval(base_delay + i * 0.085)
		t.tween_property(b, "position", rest, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if full:
			t.tween_callback(func(): SFX.play("mag_out", -22.0, 1.1 + i * 0.06))
	for c in [footer, gauge, ver_lbl]:
		c.modulate.a = 0.0
		var ft := (c as Control).create_tween()
		ft.tween_interval(base_delay + 0.4)
		ft.tween_property(c, "modulate:a", 1.0, 0.6)
	if not buttons.is_empty():
		var first := buttons[0]
		get_tree().create_timer(base_delay + 0.35).timeout.connect(func():
			if is_instance_valid(first) and first.is_inside_tree() and get_viewport().gui_get_focus_owner() == null:
				first.grab_focus())

# ---------------------------------------------------------------- live
func _process(delta: float) -> void:
	var vp := get_viewport_rect().size
	var mouse := get_viewport().get_mouse_position()
	var mvel := (mouse - _last_mouse) / maxf(delta, 0.001)
	_last_mouse = mouse
	plate_mat.set_shader_parameter("cur", plate.get_local_mouse_position())
	plate_mat.set_shader_parameter("hot", sky.hot)
	_ang = swing(sign_root, _ang, delta, mvel)
	_shake = shake(stage, _shake, delta)
	_geiger(delta, mouse, vp)

var _swing_v := 0.0
# Hanging sign: damped spring kicked by horizontal mouse speed. Returns the new angle.
func swing(node: Control, ang: float, delta: float, mvel: Vector2) -> float:
	if _ang_v != 0.0:
		_swing_v += _ang_v
		_ang_v = 0.0
	var kick := clampf(mvel.x, -4000.0, 4000.0) * 0.00012
	_swing_v += (-26.0 * ang - 2.6 * _swing_v) * delta + kick * delta * 3.0
	ang = clampf(ang + _swing_v * delta, -0.09, 0.09)
	node.rotation = ang + sin(Time.get_ticks_msec() * 0.0007) * 0.006
	return ang

# Decaying random jitter on a container. Returns the new strength.
static func shake(node: Control, amt: float, delta: float) -> float:
	if amt > 0.05:
		node.position = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * amt
		return lerpf(amt, 0.0, 1.0 - exp(-delta * 9.0))
	if node.position != Vector2.ZERO:
		node.position = Vector2.ZERO
	return 0.0

func _geiger(delta: float, mouse: Vector2, vp: Vector2) -> void:
	var cloud := CLOUD_UV * vp
	var dist := mouse.distance_to(cloud) / maxf(vp.y, 1.0)
	var target := 0.12 + 0.75 * exp(-dist * 3.2) + 0.08 * sky.hot
	_rad = lerpf(_rad, target, 1.0 - exp(-delta * 1.5))
	gauge.val = _rad
	_tick_acc += delta * (1.0 + 26.0 * _rad * _rad) * randf_range(0.3, 1.7)
	if _tick_acc >= 1.0:
		_tick_acc = 0.0
		SFX.play("click", -27.0 + _rad * 6.0, randf_range(1.5, 2.3))
		gauge.lamp = 1.0

# ---------------------------------------------------------------- Geiger gauge
class Gauge extends Control:
	const SIZE := Vector2(250, 140)
	var val := 0.2
	var shown := 0.2
	var vel := 0.0
	var lamp := 0.0
	var font: Font

	func _process(delta: float) -> void:
		var f := 70.0 * (val - shown) - 8.0 * vel
		vel += f * delta
		shown += vel * delta + randf_range(-1.0, 1.0) * 0.012 * val
		shown = clampf(shown, 0.0, 1.05)
		lamp = maxf(0.0, lamp - delta * 7.0)
		queue_redraw()

	func _draw() -> void:
		var s := SIZE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.07, 0.05, 0.04, 0.82)
		sb.border_color = Color(0.36, 0.22, 0.12, 0.9)
		sb.set_border_width_all(3)
		sb.set_corner_radius_all(10)
		sb.shadow_color = Color(0, 0, 0, 0.45)
		sb.shadow_size = 10
		draw_style_box(sb, Rect2(Vector2.ZERO, s))
		# hazard header strip
		var hz := Rect2(Vector2(10, 9), Vector2(s.x - 20, 7))
		draw_rect(hz, Color(0.85, 0.6, 0.12, 0.8))
		var x := hz.position.x
		while x < hz.end.x:
			var poly := PackedVector2Array([Vector2(x, hz.end.y), Vector2(x + 6, hz.position.y),
				Vector2(minf(x + 12, hz.end.x), hz.position.y), Vector2(minf(x + 6, hz.end.x), hz.end.y)])
			draw_colored_polygon(poly, Color(0.06, 0.04, 0.03, 0.9))
			x += 14
		var c := Vector2(s.x * 0.4, s.y - 16)
		var r := 82.0
		var a0 := PI * 1.12
		var a1 := PI * 1.88
		# dial face
		var face := PackedVector2Array([c + Vector2(r + 6, 0)])
		for i in 33:
			var fa := PI + PI * i / 32.0
			face.append(c + Vector2(cos(fa), sin(fa)) * (r + 6))
		draw_colored_polygon(face, Color(0.13, 0.11, 0.08, 0.9))
		draw_arc(c, r + 6, PI, TAU, 40, Color(0.4, 0.27, 0.15, 0.9), 2.0)
		var zones := [[0.0, 0.5, Color(0.5, 0.9, 0.2)], [0.5, 0.78, Color(1.0, 0.7, 0.15)], [0.78, 1.0, Color(0.95, 0.2, 0.08)]]
		for z in zones:
			draw_arc(c, r - 8, lerpf(a0, a1, z[0]), lerpf(a0, a1, z[1]), 18, z[2], 6.0)
		for i in 11:
			var a := lerpf(a0, a1, i / 10.0)
			var dir := Vector2(cos(a), sin(a))
			var l := 14.0 if i % 5 == 0 else 8.0
			draw_line(c + dir * (r - 16 - l), c + dir * (r - 16), Color(0.9, 0.84, 0.7, 0.85), 2.0 if i % 5 == 0 else 1.2)
		if font:
			draw_string(font, c + Vector2(-26, -44), "RAD", HORIZONTAL_ALIGNMENT_CENTER, 52, 15, Color(0.9, 0.8, 0.6, 0.8))
		# needle
		var na := lerpf(a0, a1, clampf(shown, 0.0, 1.0))
		var nd := Vector2(cos(na), sin(na))
		draw_line(c + Vector2(2, 3), c + Vector2(2, 3) + nd * (r - 14), Color(0, 0, 0, 0.5), 3.0)
		draw_line(c, c + nd * (r - 14), Color(1.0, 0.35, 0.15), 2.5)
		draw_circle(c, 7, Color(0.3, 0.26, 0.2))
		draw_circle(c, 3.5, Color(0.75, 0.6, 0.4))
		# readout
		var rx := s.x - 64.0
		draw_rect(Rect2(Vector2(rx - 8, 30), Vector2(64, 30)), Color(0.02, 0.05, 0.02, 0.95))
		draw_rect(Rect2(Vector2(rx - 8, 30), Vector2(64, 30)), Color(0.35, 0.25, 0.14), false, 2.0)
		var col := Color(0.55, 1.0, 0.25) if shown < 0.5 else (Color(1.0, 0.75, 0.2) if shown < 0.78 else Color(1.0, 0.3, 0.12))
		if font:
			draw_string(font, Vector2(rx - 4, 53), "%04.1f" % (shown * 48.0), HORIZONTAL_ALIGNMENT_RIGHT, 52, 22, col)
			draw_string(font, Vector2(rx - 8, 78), "mSv/h", HORIZONTAL_ALIGNMENT_RIGHT, 64, 13, Color(0.8, 0.72, 0.58, 0.8))
		# click lamp
		var lp := Vector2(rx + 24, 104)
		draw_circle(lp, 13, Color(0.55, 1.0, 0.25, 0.25 * lamp))
		draw_circle(lp, 8, Color(0.12, 0.16, 0.08).lerp(Color(0.7, 1.0, 0.4), lamp))
		draw_arc(lp, 9, 0, TAU, 20, Color(0.4, 0.3, 0.2), 2.0)

