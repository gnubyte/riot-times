class_name SlabButton
extends Button
# A rusted steel slab button (WastelandArt.slab_shader). On hover or focus the
# hazard block crawls open, the text slides along and heats up, the lamp and the
# indicator line light and a few sparks spit off; pressing flashes it, racks a
# bolt and throws a shower of sparks, then emits `activated` a beat later so the
# feedback is seen before the screen changes. `selected` keeps the energized
# look for toggle groups. Compact slabs (arrows) drop the hazard block and lamp.

signal activated

const M := 14.0
const SKEW := 0.22
const BONE := Color(0.92, 0.87, 0.76)
const HOT := Color(1.0, 0.8, 0.36)

var label: Label
var detail: Label
var mat: ShaderMaterial
var compact := false
var heavy := true
var selected := false: set = set_selected
var h := 0.0
var _tw: Tween
var _busy := false
var _haz0 := 22.0
var _haz1 := 46.0
var _pitch := 1.0
var base_col := BONE

# opts: primary, detail, font_size, compact, seed, heavy, pitch, color (lettering)
func _init(txt: String, sz: Vector2, opts := {}) -> void:
	compact = bool(opts.get("compact", false))
	base_col = opts.get("color", BONE)
	heavy = bool(opts.get("heavy", not compact))
	_pitch = float(opts.get("pitch", 1.0))
	if compact:
		_haz0 = 0.0
		_haz1 = 0.0
	elif sz.x < 300.0:
		_haz0 = 12.0
		_haz1 = 20.0
	flat = true
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = sz
	size = sz
	pivot_offset = sz * 0.5
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	resized.connect(func(): pivot_offset = size * 0.5)
	var empty := StyleBoxEmpty.new()
	for s in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
		add_theme_stylebox_override(s, empty)
	var art := ColorRect.new()
	art.show_behind_parent = true
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.position = Vector2(-M, -M)
	art.size = sz + Vector2(M, M) * 2.0
	mat = ShaderMaterial.new()
	mat.shader = WastelandArt.slab_shader()
	mat.set_shader_parameter("sz", art.size)
	mat.set_shader_parameter("seed", float(opts.get("seed", randf() * 5.0)))
	mat.set_shader_parameter("primary", 1.0 if bool(opts.get("primary", false)) else 0.0)
	mat.set_shader_parameter("haz0", _haz0)
	mat.set_shader_parameter("haz1", _haz1)
	mat.set_shader_parameter("lamp_en", 0.0 if compact or sz.x < 300.0 else 1.0)
	art.material = mat
	add_child(art)
	label = Label.new()
	label.text = txt
	label.add_theme_font_override("font", WastelandArt.font_display())
	label.add_theme_font_size_override("font_size", int(opts.get("font_size", 30)))
	label.add_theme_color_override("font_color", base_col)
	label.add_theme_color_override("font_outline_color", Color(0.03, 0.02, 0.01, 0.95))
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	label.add_theme_constant_override("shadow_offset_y", 3)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if compact:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.position = Vector2.ZERO
		label.size = sz
	else:
		label.position = Vector2(_text_x(0.0), 0)
		label.size = Vector2(sz.x - _text_x(0.0) - 10, sz.y)
	add_child(label)
	var det := String(opts.get("detail", ""))
	if det != "":
		detail = Label.new()
		detail.text = det.to_upper()
		detail.add_theme_font_override("font", WastelandArt.font_stencil())
		detail.add_theme_font_size_override("font_size", 17)
		detail.add_theme_color_override("font_color", Color(0.75, 0.95, 0.5, 0.9))
		detail.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.01, 0.9))
		detail.add_theme_constant_override("outline_size", 4)
		detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		detail.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		detail.position = Vector2(sz.x - 300, 0)
		detail.size = Vector2(250, sz.y)
		detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(detail)
	mouse_entered.connect(func():
		if not _busy:
			grab_focus())
	focus_entered.connect(_hover.bind(true))
	focus_exited.connect(_hover.bind(false))
	button_down.connect(func():
		var t := create_tween()
		t.tween_property(self, "scale", Vector2(0.97, 0.94), 0.06))
	pressed.connect(_activate)

func _text_x(v: float) -> float:
	return custom_minimum_size.y * 0.5 * SKEW + _haz0 + _haz1 * v + (20.0 if _haz0 > 0.0 else 12.0)

# The chosen slab of a toggle group gets marks focus never uses: a steady toxic
# underline, a lit notch in the clipped corner, a steadily lit lamp and toxic-tinted
# lettering. Focus keeps the moving parts (hazard block opening, amber heat, sweep,
# scale, sparks), so the cursor and the choice never look alike.
const CHOSEN := Color(0.8, 1.0, 0.56)
func set_selected(v: bool) -> void:
	selected = v
	if mat:
		mat.set_shader_parameter("chosen", 1.0 if v else 0.0)
		_apply(h)

func _apply(v: float) -> void:
	h = v
	mat.set_shader_parameter("hover", v)
	if not compact:
		label.position.x = _text_x(v)
	label.add_theme_color_override("font_color", (CHOSEN if selected else base_col).lerp(HOT, v))
	if detail:
		detail.modulate.a = 0.65 + 0.35 * v

# A slab that can't be used right now (not enough scrap, say): the steel goes cold and
# grey; focus still lands on it (so the reason beside it gets read) but it only
# half-lights, with no sparks or sounds.
func set_dead(v: bool) -> void:
	disabled = v
	modulate = Color(0.58, 0.56, 0.53, 0.82) if v else Color.WHITE
	mouse_default_cursor_shape = Control.CURSOR_ARROW if v else Control.CURSOR_POINTING_HAND

func _hover(on: bool) -> void:
	if _tw and _tw.is_valid():
		_tw.kill()
	_tw = create_tween().set_parallel(true)
	if disabled:
		_tw.tween_method(_apply, h, 0.3 if on else 0.0, 0.2)
		return
	_tw.tween_method(_apply, h, 1.0 if on else 0.0, 0.22 if on else 0.3) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tw.tween_property(self, "scale", Vector2(1.035, 1.035) if on else Vector2.ONE, 0.18) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if on:
		mat.set_shader_parameter("sweep", 0.0)
		_tw.tween_method(func(v: float): mat.set_shader_parameter("sweep", v), 0.0, 1.0, 0.5)
		SFX.play("ui", -15.0, 0.9 * _pitch)
		if not compact:
			SFX.play("mag_in", -24.0, 1.25)
			sparks(5, 0.5)

func _activate() -> void:
	if _busy:
		return
	_busy = true
	if heavy:
		SFX.play("bolt", -7.0)
		SFX.play("click", -10.0, 0.8)
	else:
		SFX.play("mag_in", -14.0, 1.4 * _pitch)
		SFX.play("click", -14.0, 1.2)
	var t := create_tween()
	t.tween_method(func(v: float): mat.set_shader_parameter("press", v), 1.0, 0.0, 0.4)
	var s := create_tween()
	s.tween_property(self, "scale", Vector2(1.06, 1.06), 0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	s.tween_property(self, "scale", Vector2(1.035, 1.035) if has_focus() else Vector2.ONE, 0.2).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	sparks(30 if heavy else 10, 1.0 if heavy else 0.5)
	await get_tree().create_timer(0.18 if heavy else 0.02).timeout
	_busy = false
	activated.emit()

# Grinder sparks off the hazard block's edge (or the slab's middle when compact).
func sparks(n: int, power: float) -> void:
	var p := CPUParticles2D.new()
	if compact:
		p.position = size * 0.5
	else:
		p.position = Vector2(size.y * 0.5 * SKEW + _haz0 + _haz1 * h, size.y * 0.5 + randf_range(-10, 10))
	p.amount = n
	p.one_shot = true
	p.explosiveness = 0.95
	p.lifetime = 0.45 + 0.35 * power
	p.direction = Vector2(-0.6, -1.0)
	p.spread = 180.0 if compact else 70.0
	p.initial_velocity_min = 140.0 * power + 60.0
	p.initial_velocity_max = 460.0 * power + 90.0
	p.gravity = Vector2(0, 1100)
	p.damping_min = 20.0
	p.damping_max = 60.0
	p.scale_amount_min = 2.5
	p.scale_amount_max = 5.0
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.95, 0.7, 1.0))
	ramp.add_point(0.35, Color(1.0, 0.6, 0.15, 1.0))
	ramp.set_color(ramp.get_point_count() - 1, Color(0.8, 0.15, 0.02, 0.0))
	p.color_ramp = ramp
	p.z_index = 5
	add_child(p)
	p.emitting = true
	get_tree().create_timer(1.6).timeout.connect(p.queue_free)
