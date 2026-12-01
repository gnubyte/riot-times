extends CanvasLayer
# Settings screen: VIDEO (window mode, resolution, vsync), PERFORMANCE, AUDIO and
# CONTROLS tabs on a welded scrap plate (UIKit.plate) with folder tabs, masking-tape
# section labels and the shared steel controls from the theme.

class_name SettingsMenu

signal closed

var root: Control
var plate: PanelContainer
var video_box: VBoxContainer
var perf_box: VBoxContainer
var audio_box: VBoxContainer
var controls_box: VBoxContainer
var mode_buttons := {}
var fps_buttons := {}
var quality_buttons := {}
var res_scale_slider: HSlider
var res_option: OptionButton
var vsync_check: CheckBox
var master_slider: HSlider
var sfx_slider: HSlider
var on_change_cb: Callable = Callable()
var _tabs: Array[Button] = []
var _boxes: Array[Control] = []
var _plate_mat: ShaderMaterial

func _init(on_change: Callable = Callable()) -> void:
	layer = 20
	on_change_cb = on_change

func _ready() -> void:
	_build()
	_refresh_from_settings()
	# the plate drops in
	plate.modulate.a = 0.0
	var hold := plate.get_parent() as Control
	hold.position.y = -22.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(plate, "modulate:a", 1.0, 0.16)
	tw.tween_property(hold, "position:y", 0.0, 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _build() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 0
	root.offset_top = 0
	root.offset_right = 0
	root.offset_bottom = 0
	root.theme = UITheme.theme
	add_child(root)
	root.add_child(UIKit.scrim(0.86))

	var hold := Control.new()
	hold.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hold)
	var pc := PanelContainer.new()
	plate = pc
	pc.anchor_left = 0.5
	pc.anchor_top = 0.5
	pc.anchor_right = 0.5
	pc.anchor_bottom = 0.5
	pc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pc.grow_vertical = Control.GROW_DIRECTION_BOTH
	pc.custom_minimum_size = Vector2(860, 660)
	# no weld down the middle of the slider rows: one panel, or welds in the column gap of
	# two-column pages (see show_tab)
	_plate_mat = UIKit.plate(pc, {"head": 80.0, "seams": 1, "seed": 0.83, "pad": 30.0, "pad_top": 14.0, "pad_bottom": 26.0})
	hold.add_child(pc)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	pc.add_child(col)

	# header band: sprayed title + folder tabs sitting on the lip
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 26)
	head.custom_minimum_size = Vector2(0, 62)
	col.add_child(head)
	var title := UIKit.title("SETTINGS", 38)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	tabs.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(tabs)

	video_box = _page(col)
	perf_box = _page(col)
	audio_box = _page(col)
	controls_box = _page(col)
	controls_box.add_theme_constant_override("separation", 6)
	_boxes = [video_box, perf_box, audio_box, controls_box]
	var names := ["VIDEO", "PERFORMANCE", "AUDIO", "CONTROLS"]
	for i in names.size():
		var idx := i
		var tb := UIKit.tab(names[i], false)
		tb.pressed.connect(func():
			SFX.play("ui", -12.0, 1.1)
			show_tab(idx))
		tb.mouse_entered.connect(func(): SFX.play("ui", -18.0, 1.2))
		tabs.add_child(tb)
		_tabs.append(tb)
	_build_controls()

	# ---- video controls (left) and a live display readout card (right) ----
	var vl := _two_col(video_box)
	video_box = vl
	video_box.add_child(_section("WINDOW MODE"))
	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 10)
	video_box.add_child(modes)
	for pair in [["WINDOWED", "windowed"], ["BORDERLESS", "borderless"], ["FULLSCREEN", "fullscreen"]]:
		var b := _choice(String(pair[0]), 150)
		b.pressed.connect(_set_mode.bind(String(pair[1])))
		modes.add_child(b)
		mode_buttons[String(pair[1])] = b

	video_box.add_child(_section("RESOLUTION  ·  WINDOWED MODE"))
	res_option = OptionButton.new()
	res_option.custom_minimum_size = Vector2(300, 44)
	res_option.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	for r in UITheme.available_resolutions():
		res_option.add_item(r)
	res_option.item_selected.connect(func(i):
		UITheme.set_resolution(res_option.get_item_text(i))
		_notify_change())
	video_box.add_child(res_option)

	video_box.add_child(_section("V-SYNC"))
	vsync_check = CheckBox.new()
	vsync_check.text = "Enable V-Sync"
	vsync_check.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	vsync_check.toggled.connect(func(on):
		UITheme.set_vsync(on)
		_notify_change())
	video_box.add_child(vsync_check)
	_display_card(vl.get_parent())
	video_box = _boxes[0] as VBoxContainer

	# ---- performance controls ----
	perf_box.add_child(_section("FRAME RATE TARGET"))
	var fps_row := HBoxContainer.new()
	fps_row.add_theme_constant_override("separation", 10)
	perf_box.add_child(fps_row)
	for pair in [["60", 60], ["90", 90], ["120", 120], ["%d HZ" % UITheme.display_hz(), -1], ["UNLOCKED", 0]]:
		var fb := _choice(String(pair[0]), 122)
		if int(pair[1]) == -1:
			fb.tooltip_text = "Match the display's refresh rate"
		fb.pressed.connect(_set_fps.bind(int(pair[1])))
		fps_row.add_child(fb)
		fps_buttons[int(pair[1])] = fb
	perf_box.add_child(_section("3D RESOLUTION SCALE  ·  LOWER IS FASTER AT 4K"))
	res_scale_slider = _make_slider(UITheme.settings.res_scale)
	res_scale_slider.min_value = 0.5
	res_scale_slider.value_changed.connect(func(v):
		UITheme.set_res_scale(v)
		_notify_change())
	perf_box.add_child(_slider_row(res_scale_slider))
	perf_box.add_child(_section("QUALITY PRESET"))
	var q_row := HBoxContainer.new()
	q_row.add_theme_constant_override("separation", 10)
	perf_box.add_child(q_row)
	for pair in [["LOW", "low"], ["MEDIUM", "medium"], ["HIGH", "high"]]:
		var qb := _choice(String(pair[0]), 160)
		qb.pressed.connect(_set_quality.bind(String(pair[1])))
		q_row.add_child(qb)
		quality_buttons[String(pair[1])] = qb
	perf_box.add_child(_note("For 60–144 FPS at 4K: match the display (HZ) or UNLOCKED + scale 0.75–1.0.\nThe game upscales with FSR so it still looks sharp."))

	# ---- audio controls (left) and a speaker with a live level meter (right) ----
	var al := _two_col(audio_box)
	al.add_child(_section("MASTER VOLUME"))
	master_slider = _make_slider(UITheme.settings.master_volume)
	master_slider.custom_minimum_size = Vector2(340, 30)
	master_slider.value_changed.connect(func(v):
		UITheme.master_volume(v)
		_notify_change())
	al.add_child(_slider_row(master_slider))

	al.add_child(_section("EFFECTS VOLUME"))
	sfx_slider = _make_slider(UITheme.settings.sfx_volume)
	sfx_slider.custom_minimum_size = Vector2(340, 30)
	sfx_slider.value_changed.connect(func(v):
		UITheme.sfx_volume(v)
		_notify_change())
	al.add_child(_slider_row(sfx_slider))
	al.add_child(_note("Sounds play live as you slide.\nSettings are saved automatically."))
	_speaker_card(al.get_parent())

	# ---- footer ----
	col.add_child(UIKit.rule())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	col.add_child(row)
	# the same rusted slab as the title and pause screens
	var back := SlabButton.new("BACK", Vector2(220, 52), {"font_size": 26, "heavy": false, "seed": 2.7})
	back.activated.connect(_close)
	row.add_child(back)
	var pad := GameData.input_mode == "pad"
	var hint := UIKit.hints([["LB/RB" if pad else "Z/X", "SWITCH TABS"], ["Menu" if pad else "Esc", "BACK"]])
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(hint)
	show_tab(3)

# Two-column page: controls on the left (returned), a readout card on the right.
func _two_col(page: VBoxContainer) -> VBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 30)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(row)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	left.custom_minimum_size = Vector2(470, 0)
	row.add_child(left)
	return left

func _card_col(row: Node, title: String) -> VBoxContainer:
	var tray := UIKit.well(16.0, 12.0)
	tray.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tray.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(tray)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 9)
	tray.add_child(v)
	v.add_child(UIKit.section(title))
	return v

# What the game is running on right now; the frame rate reads live.
var _fps_lbl: Label
var _win_lbl: Label
var _live_t := 0.0
func _display_card(row: Node) -> void:
	var v := _card_col(row, "DISPLAY READOUT")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 7)
	v.add_child(grid)
	var scr := DisplayServer.screen_get_size()
	var hz := DisplayServer.screen_get_refresh_rate()
	var gpu := RenderingServer.get_video_adapter_name()
	for pr in [["SCREEN", "%d × %d%s" % [scr.x, scr.y, ("  ·  %d HZ" % int(round(hz))) if hz > 0.0 else ""]], ["WINDOW", "—"],
			["GPU", gpu.to_upper() if gpu != "" else "—"], ["API", "VULKAN %s" % RenderingServer.get_video_adapter_api_version()], ["FRAME RATE", "—"]]:
		var cap := UIKit.stencil(pr[0], 14, UIKit.FAINT)
		cap.custom_minimum_size = Vector2(92, 0)
		grid.add_child(cap)
		var val := UIKit.stencil(pr[1], 16, UIKit.BONE)
		val.custom_minimum_size = Vector2(180, 0)
		val.clip_text = true
		val.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		grid.add_child(val)
		if pr[0] == "WINDOW":
			_win_lbl = val
		elif pr[0] == "FRAME RATE":
			_fps_lbl = val
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sp)
	v.add_child(_note("Borderless keeps alt-tab instant.\nThe frame rate above is live."))

# A speaker grille whose cone pumps with the master bus, a level meter, a test shot.
var _vu: VUMeter
func _speaker_card(row: Node) -> void:
	var v := _card_col(row, "SPEAKER CHECK")
	var spk := Speaker.new()
	spk.custom_minimum_size = Vector2(0, 150)
	v.add_child(spk)
	_vu = VUMeter.new()
	_vu.speaker = spk
	_vu.custom_minimum_size = Vector2(0, 16)
	v.add_child(_vu)
	var test := Button.new()
	test.text = "FIRE A TEST SHOT"
	test.custom_minimum_size = Vector2(0, 44)
	test.pressed.connect(func(): SFX.play("shot_ar", -4.0))
	_button_fx(test)
	v.add_child(test)

func _process(delta: float) -> void:
	_live_t -= delta
	if _live_t <= 0.0 and _fps_lbl != null and is_instance_valid(_fps_lbl):
		_live_t = 0.5
		var ws := DisplayServer.window_get_size()
		_win_lbl.text = "%d × %d" % [ws.x, ws.y]
		_fps_lbl.text = "%d FPS" % int(Engine.get_frames_per_second())
	if _vu != null and is_instance_valid(_vu) and _vu.is_visible_in_tree():
		_vu.step(delta)

func _page(parent: Node) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.custom_minimum_size = Vector2(780, 400)
	v.visible = false
	parent.add_child(v)
	return v

# Switch pages (0 video, 1 performance, 2 audio, 3 controls).
var _cur := 3
func show_tab(idx: int) -> void:
	_cur = idx
	for k in _boxes.size():
		_boxes[k].visible = k == idx
		UIKit.set_tab(_tabs[k], k == idx)
	# the focus ring follows the open page, whichever way it was opened
	if not _tabs[idx].has_focus():
		_tabs[idx].call_deferred("grab_focus")
	var page := _boxes[idx]
	page.modulate.a = 0.0
	page.create_tween().tween_property(page, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

func _build_controls() -> void:
	var s: Dictionary = UITheme.settings
	controls_box.add_child(_section("LOOK & AIM"))
	_ctl_slider("MOUSE SENSITIVITY", "mouse_sens", 0.2, 3.0, float(s.mouse_sens))
	_ctl_slider("CONTROLLER LOOK SPEED", "pad_sens", 0.3, 2.5, float(s.pad_sens))
	_ctl_slider("AIM-DOWN-SIGHTS SENSITIVITY", "ads_mul", 0.4, 1.5, float(s.ads_mul))
	_ctl_slider("FIELD OF VIEW", "fov", 65.0, 105.0, float(s.fov), true)
	_ctl_slider("AIM ASSIST STRENGTH  ·  PAD", "aa_strength", 0.0, 1.5, float(s.aa_strength))
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 14)
	controls_box.add_child(row)
	for pair in [["Aim assist", "aim_assist"], ["Invert look Y", "invert_y"], ["Vibration", "vibration"], ["Damage numbers", "damage_numbers"]]:
		var cb := CheckBox.new()
		cb.text = pair[0]
		cb.button_pressed = bool(s[pair[1]])
		var key: String = pair[1]
		cb.toggled.connect(func(on):
			SFX.play("click", -14.0, 1.2 if on else 0.9)
			UITheme.set_setting(key, on)
			_notify_change())
		row.add_child(cb)
	# bindings as a table of keycaps: action, pad, keyboard & mouse
	controls_box.add_child(_section("BINDINGS"))
	var well := UIKit.well(14.0, 8.0)
	controls_box.add_child(well)
	var tbl := HBoxContainer.new()
	tbl.add_theme_constant_override("separation", 30)
	well.add_child(tbl)
	var rows := [["MOVE", "LS", "WASD"], ["SPRINT", "L3", "Shift"], ["JUMP", "A", "Space"], ["CROUCH · SLIDE", "B", "C"],
		["FIRE", "RT", "LMB"], ["AIM", "LT", "RMB"], ["RELOAD", "X", "R"], ["INTERACT", "Hold X", "E"],
		["SWAP", "Y", "Q/Wheel"], ["MELEE", "R3", "V"], ["THROW", "RB", "G"], ["HEAL", "LB", "H"],
		["LIGHT", "D-pad ↑", "F"], ["THROWABLE", "D-pad ↓", "T"], ["HORN", "D-pad ←", "B"], ["NEXT ROAD", "D-pad →", "J"],
		["MENU", "View", "Tab"], ["PAUSE", "Menu", "Esc"]]
	for half in 2:
		var g := GridContainer.new()
		g.columns = 3
		g.add_theme_constant_override("h_separation", 12)
		g.add_theme_constant_override("v_separation", 3)
		g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tbl.add_child(g)
		for c in [["ACTION", 120.0], ["PAD", 92.0], ["KB / MOUSE", 0.0]]:
			var hc := UIKit.stencil(c[0], 13, UIKit.FAINT)
			hc.custom_minimum_size = Vector2(c[1], 0)
			g.add_child(hc)
		for i in range(half * 9, half * 9 + 9):
			var r: Array = rows[i]
			var an := UIKit.stencil(r[0], 15, UIKit.BONE)
			an.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			g.add_child(an)
			for k in [1, 2]:
				var caps := HBoxContainer.new()
				caps.add_theme_constant_override("separation", 3)
				for gl in String(r[k]).split("/", false):
					caps.add_child(UIKit.key(gl.strip_edges(), 14))
				g.add_child(caps)

# One compact row: stencil caption, slider, value readout.
func _ctl_slider(title: String, key: String, lo: float, hi: float, cur: float, integer := false) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	controls_box.add_child(row)
	var cap := UIKit.stencil(title, 15, UIKit.BONE)
	cap.custom_minimum_size = Vector2(290, 0)
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(cap)
	var sl := HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = 1.0 if integer else 0.05
	sl.value = cur
	sl.custom_minimum_size = Vector2(360, 30)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sl)
	var val := _readout(("%d" % int(cur)) if integer else ("%.2f" % cur))
	row.add_child(val)
	sl.value_changed.connect(func(v):
		val.text = ("%d" % int(v)) if integer else ("%.2f" % v)
		UITheme.set_setting(key, v)
		_notify_change())

func _readout(text: String) -> Label:
	var val := Label.new()
	val.custom_minimum_size = Vector2(64, 0)
	val.text = text
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.add_theme_font_override("font", WastelandArt.font_header())
	val.add_theme_font_size_override("font_size", 17)
	val.add_theme_color_override("font_color", Color(0.78, 1.0, 0.5))
	return val

# Segmented option button (window mode, fps, quality): lit plate when chosen.
func _choice(text: String, w: float) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(w, 44)
	_button_fx(b)
	return b

func func_tab_active(b: Button, on: bool) -> void:
	b.set_pressed_no_signal(on)

func _close() -> void:
	closed.emit()
	queue_free()

func _make_slider(cur: float) -> HSlider:
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.01
	s.value = cur
	s.custom_minimum_size = Vector2(460, 30)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return s

func _slider_row(sl: HSlider) -> HBoxContainer:
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 14)
	hbox.add_child(sl)
	var pct := _readout("%d%%" % int(sl.value * 100))
	hbox.add_child(pct)
	sl.value_changed.connect(func(v):
		pct.text = "%d%%" % int(v * 100)
		SFX.play("ui", -18.0, 1.0 + v * 0.6))
	return hbox

# Section label on a rust-steel tag (UIKit.section).
func _section(t: String) -> Control:
	var holder := MarginContainer.new()
	holder.add_theme_constant_override("margin_top", 4)
	holder.add_child(UIKit.section(t))
	return holder

func _note(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", UIKit.DIM)
	return l

func _set_mode(m: String) -> void:
	UITheme.set_window_mode(m)
	_refresh_from_settings()
	_notify_change()

func _set_fps(fps: int) -> void:
	UITheme.set_fps_target(fps)
	_refresh_from_settings()
	_notify_change()

func _set_quality(q: String) -> void:
	UITheme.set_quality(q)
	_refresh_from_settings()
	_notify_change()

func _notify_change() -> void:
	if on_change_cb.is_valid():
		on_change_cb.call()

func _button_fx(b: Button) -> void:
	b.mouse_entered.connect(func(): SFX.play("ui", -14.0, 1.2))
	b.focus_entered.connect(func(): SFX.play("ui", -18.0, 1.35))
	b.pressed.connect(func(): SFX.play("click", -10.0))

func _refresh_from_settings() -> void:
	for m in mode_buttons:
		func_tab_active(mode_buttons[m], UITheme.settings.window_mode == m)
	for f in fps_buttons:
		func_tab_active(fps_buttons[f], int(UITheme.settings.fps_target) == int(f))
	for q in quality_buttons:
		func_tab_active(quality_buttons[q], String(UITheme.settings.quality) == String(q))
	var want: String = String(UITheme.settings.resolution)
	if want == "":
		want = "Desktop"
	for i in res_option.item_count:
		if res_option.get_item_text(i) == want:
			res_option.select(i)
			break
	vsync_check.set_pressed_no_signal(bool(UITheme.settings.vsync))
	master_slider.set_value_no_signal(UITheme.settings.master_volume)
	sfx_slider.set_value_no_signal(UITheme.settings.sfx_volume)

# Riveted speaker: perforated grille over a cone that pushes out with the level.
class Speaker extends Control:
	var level := 0.0
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.46
		draw_circle(c, r + 6.0, Color(0.03, 0.03, 0.025))
		draw_arc(c, r + 4.0, 0.0, TAU, 48, Color(0.42, 0.4, 0.34), 2.0, true)
		# the cone, lit from the top-left, swelling with the level
		var rc := r * (0.78 + 0.05 * level)
		draw_circle(c, rc, Color(0.1, 0.1, 0.09))
		draw_arc(c, rc * 0.62, 0.0, TAU, 40, Color(0.2, 0.2, 0.18), 3.0, true)
		draw_circle(c, rc * 0.24, Color(0.16, 0.17, 0.14).lerp(Color(0.62, 0.97, 0.3), level * 0.6))
		# grille holes
		var step := 9.0
		var y := -r
		while y <= r:
			var x := -r
			while x <= r:
				var p := Vector2(x + (step * 0.5 if int(round(y / step)) % 2 != 0 else 0.0), y)
				if p.length() < r - 3.0:
					draw_circle(c + p, 2.1, Color(0.0, 0.0, 0.0, 0.75))
					draw_circle(c + p + Vector2(-0.6, -0.6), 0.9, Color(1, 1, 1, 0.06))
				x += step
			y += step
		for a in [0.785, 2.356, 3.927, 5.498]:
			var bp := c + Vector2(cos(a), sin(a)) * (r + 1.0)
			draw_circle(bp, 3.2, Color(0.5, 0.48, 0.42))
			draw_circle(bp + Vector2(0.8, 0.8), 1.4, Color(0.15, 0.14, 0.12))

# Segmented level meter on the master bus: jumps up, bleeds off slowly.
class VUMeter extends Control:
	var level := 0.0
	var speaker: Speaker = null
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func step(delta: float) -> void:
		var db := maxf(AudioServer.get_bus_peak_volume_left_db(0, 0), AudioServer.get_bus_peak_volume_right_db(0, 0))
		var tgt := clampf((db + 48.0) / 48.0, 0.0, 1.0)
		level = lerpf(level, tgt, 1.0 - exp(-delta * (28.0 if tgt > level else 3.5)))
		queue_redraw()
		if speaker != null:
			speaker.level = level
			speaker.queue_redraw()
	func _draw() -> void:
		var n := 24
		var w := (size.x - 2.0) / n
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55))
		var lit := int(ceil(level * n - 0.05))
		for i in n:
			var col := Color(0.16, 0.16, 0.145)
			if i < lit:
				col = Color(0.62, 0.97, 0.3) if i < 16 else (Color(0.98, 0.72, 0.2) if i < 21 else Color(0.9, 0.27, 0.17))
			draw_rect(Rect2(1.0 + i * w, 2.0, w - 2.0, size.y - 4.0), col)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("tab_next") or event.is_action_pressed("tab_prev"):
		# shoulder buttons flip pages like the tab menu; focus rides along to the new tab
		var i := (_cur + (1 if event.is_action_pressed("tab_next") else -1) + _tabs.size()) % _tabs.size()
		SFX.play("ui", -12.0, 1.1)
		show_tab(i)
		_tabs[i].grab_focus()
		get_viewport().set_input_as_handled()
