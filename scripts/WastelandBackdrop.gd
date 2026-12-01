class_name WastelandBackdrop
extends ColorRect
# The living wasteland behind the title and creator screens: one shader
# (WastelandArt.sky_shader) fed with smoothed mouse parallax, a cursor light,
# a "hot" glow level the owner can drive, and lightning strikes with thunder.
# Oversized by a margin so screen shake never reveals an edge.

var mat: ShaderMaterial
var hot := 0.0          # owner sets the target (0..1); the shader glow eases toward it
var lightning := true
var _hot := 0.0
var _par := Vector2.ZERO
var _bolt_t := 5.0

func _init(cloud_x := 0.22, scrim_l := 0.42, scrim_r := 1.0) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	offset_left = -24
	offset_top = -24
	offset_right = 24
	offset_bottom = 24
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mat = ShaderMaterial.new()
	mat.shader = WastelandArt.sky_shader()
	mat.set_shader_parameter("rect_size", Vector2(1648, 948))
	mat.set_shader_parameter("cloud_x", cloud_x)
	mat.set_shader_parameter("scrim_l", scrim_l)
	mat.set_shader_parameter("scrim_r", scrim_r)
	material = mat
	resized.connect(func(): mat.set_shader_parameter("rect_size", size))

func set_blast(v: float) -> void:
	mat.set_shader_parameter("blast", v)

func _process(delta: float) -> void:
	var vp := get_viewport_rect().size
	var mouse := get_viewport().get_mouse_position()
	var tgt := Vector2.ZERO
	if vp.x > 1.0:
		tgt = ((mouse / vp - Vector2(0.5, 0.5)) * 2.0).clamp(Vector2(-1, -1), Vector2(1, 1))
	_par = _par.lerp(tgt, 1.0 - exp(-delta * 2.5))
	_hot = lerpf(_hot, hot, 1.0 - exp(-delta * 2.0))
	mat.set_shader_parameter("par", _par)
	mat.set_shader_parameter("cursor", get_local_mouse_position())
	mat.set_shader_parameter("hot", _hot)
	if lightning:
		_bolt_t -= delta
		if _bolt_t <= 0.0:
			_bolt_t = randf_range(7.0, 15.0)
			_strike()

func _strike() -> void:
	var seq := create_tween()
	var setf := func(v: float): mat.set_shader_parameter("flash", v)
	seq.tween_method(setf, 0.0, 1.0, 0.04)
	seq.tween_method(setf, 1.0, 0.15, 0.09)
	seq.tween_method(setf, 0.15, 0.75, 0.05)
	seq.tween_method(setf, 0.75, 0.0, 0.6).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	mat.set_shader_parameter("bolt_x", randf_range(-0.2, 0.75))
	mat.set_shader_parameter("bolt_seed", randf() * 100.0)
	get_tree().create_timer(randf_range(0.5, 1.3)).timeout.connect(func():
		if is_inside_tree():
			SFX.play("slam", -21.0, 0.42)
			SFX.play("explosion", -30.0, 0.35))
