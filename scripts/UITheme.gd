extends Node
# UITheme — global theme, font smoothing, audio buses and persisted settings.

var theme: Theme
var settings := {
	"master_volume": 1.0,
	"sfx_volume": 1.0,
	"window_mode": "windowed",     # windowed | borderless | fullscreen
	"resolution": "",               # "WxH" or "" = desktop
	"vsync": true,
	"fps_target": 0,               # 0 = unlocked, -1 = match the display, else 60/75/90/120
	"res_scale": 1.0,              # 3D render scale 0.5..1.0
	"quality": "high",             # low | medium | high (shadows/particles/AA)
	"mouse_sens": 1.0,
	"pad_sens": 1.0,
	"ads_mul": 0.85,               # aim-down-sights sensitivity (relative to zoom)
	"invert_y": false,
	"aim_assist": true,            # controller only
	"aa_strength": 1.0,
	"fov": 80.0,
	"vibration": true,
	"damage_numbers": true,
}

const SAVE_PATH := "user://ui_settings.cfg"

func _ready() -> void:
	_setup_buses()
	load_settings()
	theme = _build_theme()
	_apply_settings()

func _setup_buses() -> void:
	if AudioServer.get_bus_index("SFX") == -1:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.get_bus_count() - 1, "SFX")
	if AudioServer.get_bus_index("Music") == -1:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.get_bus_count() - 1, "Music")
	# send every SFX player (2D, 3D, ambience) to the SFX bus
	SFX.set_bus("SFX")

func master_volume(v: float) -> void:
	settings.master_volume = clampf(v, 0.0, 1.0)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001, settings.master_volume)))
	save_settings()

func sfx_volume(v: float) -> void:
	settings.sfx_volume = clampf(v, 0.0, 1.0)
	var idx := AudioServer.get_bus_index("SFX")
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(0.0001, settings.sfx_volume)))
	save_settings()

func set_setting(key: String, v) -> void:
	settings[key] = v
	save_settings()

func set_window_mode(m: String) -> void:
	settings.window_mode = m
	_apply_window()
	save_settings()

func set_resolution(res: String) -> void:
	settings.resolution = res
	_apply_window()
	save_settings()

func set_vsync(on: bool) -> void:
	settings.vsync = on
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if on else DisplayServer.VSYNC_DISABLED)
	save_settings()

func set_fps_target(fps: int) -> void:
	settings.fps_target = fps
	_apply_perf()
	save_settings()

# The real frame cap: -1 follows the monitor's refresh rate (144 Hz panels get 144).
func fps_cap() -> int:
	var t := int(settings.fps_target)
	if t < 0:
		return display_hz()
	return maxi(0, t)

func display_hz() -> int:
	var hz := DisplayServer.screen_get_refresh_rate()
	return int(round(hz)) if hz > 1.0 else 60

func set_res_scale(v: float) -> void:
	settings.res_scale = clampf(v, 0.5, 1.0)
	_apply_perf()
	save_settings()

func set_quality(q: String) -> void:
	settings.quality = q
	_apply_perf()
	save_settings()

func _apply_perf() -> void:
	Engine.max_fps = fps_cap()
	var root := get_tree().root if is_inside_tree() else null
	if root == null:
		return
	var scale := clampf(settings.res_scale, 0.5, 1.0)
	# dev tool: RT_DEBUG_SCALE forces supersampling (used to measure 4K pixel cost)
	var dev_scale := OS.get_environment("RT_DEBUG_SCALE").to_float()
	if dev_scale > 1.0:
		scale = dev_scale
	root.scaling_3d_scale = scale
	# FSR keeps 4K crisp even at reduced internal resolution
	root.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 0.99 else Viewport.SCALING_3D_MODE_BILINEAR
	match String(settings.quality):
		"low":
			root.msaa_3d = Viewport.MSAA_DISABLED
			root.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			root.use_debanding = false
		"medium":
			root.msaa_3d = Viewport.MSAA_DISABLED
			root.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		_:
			# No MSAA: in Godot 4.7 it turns the sculpted monster heads' tiny features into NaN
			# samples, which glow and SSAO smear into a white square over the head. SMAA covers edges.
			root.msaa_3d = Viewport.MSAA_DISABLED
			root.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA

func available_resolutions() -> Array[String]:
	var out: Array[String] = ["Desktop"]
	var seen := {}
	for r in [Vector2i(3840, 2160), Vector2i(2560, 1440), Vector2i(1920, 1080), Vector2i(1600, 900), Vector2i(1440, 900), Vector2i(1366, 768), Vector2i(1280, 720)]:
		var s := "%dx%d" % [r.x, r.y]
		if not seen.has(s):
			seen[s] = true
			out.append(s)
	return out

func _apply_window() -> void:
	var win := get_window()
	match settings.window_mode:
		"fullscreen":
			win.mode = Window.MODE_FULLSCREEN
		"borderless":
			win.mode = Window.MODE_WINDOWED
			win.borderless = true
			var scr := DisplayServer.screen_get_size()
			win.size = scr
			win.position = Vector2i.ZERO
		_:
			win.mode = Window.MODE_WINDOWED
			win.borderless = false
			if settings.resolution != "" and settings.resolution != "Desktop":
				var parts: Array = settings.resolution.split("x")
				if parts.size() == 2:
					win.size = Vector2i(int(parts[0]), int(parts[1]))

func _apply_settings() -> void:
	master_volume(settings.master_volume)
	sfx_volume(settings.sfx_volume)
	_apply_window()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if settings.vsync else DisplayServer.VSYNC_DISABLED)
	_apply_perf()

func save_settings() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings))

func load_settings() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) == TYPE_DICTIONARY:
		for k in data:
			if settings.has(k):
				settings[k] = data[k]

# ---------- theme ----------
# One scavenger identity for every menu: scrapyard-steel chrome painted by UIArt,
# Impact / Bahnschrift faces from WastelandArt (system fonts, no files shipped),
# bone text, toxic green as the only accent, amber for warnings, dried red for danger.
const BONE := Color(0.92, 0.87, 0.76)
const DIM := Color(0.66, 0.62, 0.54)
const FAINT := Color(0.47, 0.45, 0.4)
const TOX := Color(0.62, 0.97, 0.3)
const AMBER := Color(0.98, 0.72, 0.2)
const RED := Color(0.9, 0.27, 0.17)

func _tex_box(tex: Texture2D, margin: int, cm_x := 12.0, cm_y := 8.0) -> StyleBoxTexture:
	var s := StyleBoxTexture.new()
	s.texture = tex
	for side: int in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		s.set_texture_margin(side, margin)
	s.content_margin_left = cm_x
	s.content_margin_right = cm_x
	s.content_margin_top = cm_y
	s.content_margin_bottom = cm_y
	return s

func _build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = WastelandArt.font_body()
	t.default_font_size = 17
	t.set_color("font_color", "Label", BONE)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.6))
	t.set_constant("shadow_offset_x", "Label", 1)
	t.set_constant("shadow_offset_y", "Label", 1)
	t.set_font_size("font_size", "Label", 17)

	# BUTTON — clipped steel plates with a toxic indicator line
	var sbt := func(state: int) -> StyleBoxTexture:
		var s := _tex_box(UIArt.button_texture(state), 18, 20.0, 9.0)
		s.content_margin_bottom = 11.0   # the indicator line owns the bottom edge
		return s
	t.set_stylebox("normal", "Button", sbt.call(0))
	t.set_stylebox("hover", "Button", sbt.call(1))
	var sbp: StyleBoxTexture = sbt.call(2)
	sbp.content_margin_top = 11
	sbp.content_margin_bottom = 9
	t.set_stylebox("pressed", "Button", sbp)
	t.set_stylebox("hover_pressed", "Button", sbp)
	t.set_stylebox("disabled", "Button", sbt.call(3))
	var focus := _tex_box(UIArt.button_texture(4), 22, 20.0, 9.0)
	focus.set_expand_margin_all(4)
	t.set_stylebox("focus", "Button", focus)
	t.set_font("font", "Button", WastelandArt.font_header())
	t.set_font_size("font_size", "Button", 19)
	t.set_color("font_color", "Button", BONE)
	t.set_color("font_hover_color", "Button", Color(1.0, 0.97, 0.86))
	t.set_color("font_focus_color", "Button", Color(0.9, 1.0, 0.74))
	t.set_color("font_pressed_color", "Button", TOX)
	t.set_color("font_hover_pressed_color", "Button", TOX)
	t.set_color("font_disabled_color", "Button", Color(0.42, 0.41, 0.37))
	t.set_color("font_outline_color", "Button", Color(0.02, 0.02, 0.015, 0.85))
	t.set_constant("outline_size", "Button", 4)
	t.set_color("icon_normal_color", "Button", Color(1, 1, 1))
	t.set_constant("h_separation", "Button", 10)
	for cls in ["OptionButton", "MenuButton"]:
		for st in ["normal", "hover", "pressed", "disabled", "focus"]:
			t.set_stylebox(st, cls, t.get_stylebox(st, "Button"))
		t.set_font("font", cls, WastelandArt.font_header())
		t.set_font_size("font_size", cls, 18)
		t.set_color("font_color", cls, BONE)
		t.set_color("font_hover_color", cls, Color(1.0, 0.97, 0.86))
		t.set_color("font_focus_color", cls, Color(0.9, 1.0, 0.74))
		t.set_color("font_pressed_color", cls, TOX)

	# PANEL — riveted plate (hero panels swap this for the shader plate, see UIKit.plate)
	var panel := _tex_box(UIArt.plate_texture(), 40, 26.0, 22.0)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", panel)

	# dark recessed well (lists, readouts) — also exposed for menus
	sb_inset = _tex_box(UIArt.inset_texture(), 10, 12.0, 8.0)

	# section label: a strip of masking tape (dark ink goes on top of it)
	sb_header = _tex_box(UIArt.tape_texture(), 12, 18.0, 3.0)
	(sb_header as StyleBoxTexture).set_texture_margin(SIDE_TOP, 6)
	(sb_header as StyleBoxTexture).set_texture_margin(SIDE_BOTTOM, 8)
	sb_header.content_margin_top = 3
	sb_header.content_margin_bottom = 6
	# small embossed label-maker tag
	sb_tag = _tex_box(UIArt.label_texture(), 4, 7.0, 1.0)
	sb_tag.content_margin_bottom = 2
	# keycap for input hints
	sb_key = _tex_box(UIArt.keycap_texture(), 8, 8.0, 1.0)
	sb_key.content_margin_bottom = 6

	# PROGRESS — sludge in a recessed gauge
	var bg := _tex_box(UIArt.inset_texture(), 6, 0.0, 0.0)
	t.set_stylebox("background", "ProgressBar", bg)
	var fill := StyleBoxTexture.new()
	fill.texture = UIArt.sludge_fill_texture()
	fill.set_texture_margin(SIDE_TOP, 2)
	fill.set_texture_margin(SIDE_BOTTOM, 2)
	fill.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	fill.set_expand_margin_all(-2)              # the sludge sits inside the gauge lip
	t.set_stylebox("fill", "ProgressBar", fill)

	# LINE EDIT — inset well, toxic lip when focused
	var le: StyleBoxTexture = sb_inset.duplicate()
	le.content_margin_left = 14
	le.content_margin_right = 14
	t.set_stylebox("normal", "LineEdit", le)
	var lef := StyleBoxFlat.new()
	lef.bg_color = Color(0, 0, 0, 0)
	lef.border_color = TOX
	lef.set_border_width_all(2)
	lef.shadow_color = Color(TOX.r, TOX.g, TOX.b, 0.22)
	lef.shadow_size = 6
	t.set_stylebox("focus", "LineEdit", lef)
	t.set_color("font_color", "LineEdit", BONE)
	t.set_color("caret_color", "LineEdit", TOX)
	t.set_color("selection_color", "LineEdit", Color(TOX.r, TOX.g, TOX.b, 0.35))

	# HSLIDER — groove, sludge fill, steel knob
	var slot: StyleBoxTexture = _tex_box(UIArt.inset_texture(), 6, 0.0, 5.0)
	t.set_stylebox("slider", "HSlider", slot)
	# the filled part of a slider is the same sludge as the gauges
	var grab_area: StyleBoxTexture = fill.duplicate()
	grab_area.modulate_color = Color(0.86, 0.86, 0.86)
	t.set_stylebox("grabber_area", "HSlider", grab_area)
	var grab_area_hl: StyleBoxTexture = fill.duplicate()
	t.set_stylebox("grabber_area_highlight", "HSlider", grab_area_hl)
	t.set_icon("grabber", "HSlider", UIArt.grabber_texture(false))
	t.set_icon("grabber_highlight", "HSlider", UIArt.grabber_texture(true))
	t.set_icon("grabber_disabled", "HSlider", UIArt.grabber_texture(false))
	t.set_constant("center_grabber", "HSlider", 1)
	t.set_constant("grabber_offset", "HSlider", 0)

	# CHECKBOX — lamp in a socket
	for cls in ["CheckBox", "CheckButton"]:
		t.set_icon("checked", cls, UIArt.check_texture(true))
		t.set_icon("unchecked", cls, UIArt.check_texture(false))
		t.set_icon("checked_disabled", cls, UIArt.check_texture(true))
		t.set_icon("unchecked_disabled", cls, UIArt.check_texture(false))
		t.set_font("font", cls, WastelandArt.font_body())
		t.set_font_size("font_size", cls, 17)
		t.set_color("font_color", cls, BONE)
		t.set_color("font_hover_color", cls, Color(1.0, 0.97, 0.86))
		t.set_color("font_pressed_color", cls, BONE)
		t.set_color("font_focus_color", cls, Color(0.9, 1.0, 0.74))
		t.set_constant("h_separation", cls, 10)
		var cb_n := StyleBoxEmpty.new()
		cb_n.content_margin_left = 6
		cb_n.content_margin_right = 12
		cb_n.content_margin_top = 5
		cb_n.content_margin_bottom = 5
		for st in ["normal", "pressed", "hover", "hover_pressed", "disabled"]:
			t.set_stylebox(st, cls, cb_n)
		var cb_f := StyleBoxFlat.new()
		cb_f.bg_color = Color(TOX.r, TOX.g, TOX.b, 0.07)
		cb_f.border_color = Color(TOX.r, TOX.g, TOX.b, 0.9)
		cb_f.set_border_width_all(2)
		t.set_stylebox("focus", cls, cb_f)

	# SCROLLBARS — a worn track with a steel slug
	var sbg := StyleBoxFlat.new()
	sbg.bg_color = Color(0.03, 0.03, 0.027, 0.85)
	sbg.border_color = Color(0.0, 0.0, 0.0, 0.6)
	sbg.border_width_left = 1
	sbg.content_margin_left = 5
	sbg.content_margin_right = 5
	t.set_stylebox("scroll", "VScrollBar", sbg)
	t.set_stylebox("scroll", "HScrollBar", sbg)
	var sbgr := StyleBoxFlat.new()
	sbgr.bg_color = Color(0.3, 0.3, 0.27)
	sbgr.border_color = Color(0.55, 0.54, 0.47)
	sbgr.border_width_top = 1
	sbgr.border_width_left = 1
	t.set_stylebox("grabber", "VScrollBar", sbgr)
	t.set_stylebox("grabber", "HScrollBar", sbgr)
	var sbgr_h: StyleBoxFlat = sbgr.duplicate()
	sbgr_h.bg_color = Color(0.45, 0.72, 0.22)
	sbgr_h.border_color = Color(0.75, 1.0, 0.5)
	t.set_stylebox("grabber_highlight", "VScrollBar", sbgr_h)
	t.set_stylebox("grabber_highlight", "HScrollBar", sbgr_h)
	t.set_stylebox("grabber_pressed", "VScrollBar", sbgr_h)
	t.set_stylebox("grabber_pressed", "HScrollBar", sbgr_h)

	# SEPARATORS — a scored groove
	var sep := StyleBoxLine.new()
	sep.color = Color(0.0, 0.0, 0.0, 0.7)
	sep.thickness = 2
	sep.grow_begin = 0
	sep.grow_end = 0
	t.set_stylebox("separator", "HSeparator", sep)
	t.set_constant("separation", "HSeparator", 6)

	# POPUPS / TOOLTIPS
	var pop := _tex_box(UIArt.plate_texture(), 40, 10.0, 10.0)
	t.set_stylebox("panel", "PopupMenu", pop)
	var pop_h := StyleBoxFlat.new()
	pop_h.bg_color = Color(TOX.r, TOX.g, TOX.b, 0.16)
	pop_h.border_color = TOX
	pop_h.border_width_left = 3
	t.set_stylebox("hover", "PopupMenu", pop_h)
	t.set_font("font", "PopupMenu", WastelandArt.font_header())
	t.set_font_size("font_size", "PopupMenu", 17)
	t.set_color("font_color", "PopupMenu", BONE)
	t.set_color("font_hover_color", "PopupMenu", Color(0.9, 1.0, 0.74))
	t.set_constant("v_separation", "PopupMenu", 8)
	var tip := StyleBoxFlat.new()
	tip.bg_color = Color(0.05, 0.05, 0.045, 0.97)
	tip.border_color = Color(0.5, 0.48, 0.4)
	tip.set_border_width_all(1)
	tip.border_width_left = 4
	tip.set_content_margin_all(8)
	tip.content_margin_left = 12
	t.set_stylebox("panel", "TooltipPanel", tip)
	t.set_color("font_color", "TooltipLabel", BONE)
	t.set_font_size("font_size", "TooltipLabel", 15)

	# LIST ROWS — slim manifest strips (menus put these on their row buttons)
	sb_row = {}
	sb_row["normal"] = _tex_box(UIArt.row_texture(0), 6, 14.0, 6.0)
	sb_row["hover"] = _tex_box(UIArt.row_texture(1), 6, 14.0, 6.0)
	sb_row["pressed"] = _tex_box(UIArt.row_texture(2), 6, 14.0, 6.0)
	var row_d: StyleBoxTexture = _tex_box(UIArt.row_texture(0), 6, 14.0, 6.0)
	row_d.modulate_color = Color(0.7, 0.7, 0.7, 0.6)
	sb_row["disabled"] = row_d
	var row_f := _tex_box(UIArt.row_texture(3), 9, 14.0, 6.0)
	row_f.set_expand_margin_all(3)
	sb_row["focus"] = row_f

	# TABS
	sb_tab = {}
	sb_tab["off"] = _tex_box(UIArt.tab_texture(false), 14, 22.0, 9.0)
	sb_tab["hover"] = _tex_box(UIArt.tab_texture(false, true), 14, 22.0, 9.0)
	sb_tab["on"] = _tex_box(UIArt.tab_texture(true), 14, 22.0, 9.0)
	return t

# Shared extra styleboxes built with the theme (menus pick these up).
var sb_inset: StyleBoxTexture
var sb_header: StyleBox
var sb_tag: StyleBoxTexture
var sb_key: StyleBoxTexture
var sb_row: Dictionary
var sb_tab: Dictionary
