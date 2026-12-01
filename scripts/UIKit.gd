class_name UIKit
extends RefCounted
# Shared building blocks for the in-game menus (tab menu and stations, settings,
# pause, death screen, dialogs) so they all read as the same scrapyard hardware
# as the title screen: welded shader plates, sprayed stencil titles, masking-tape
# section labels, label-maker tags, keycap hints, folder tabs, segmented gauges.
# Presentation only; nothing here knows about game state.

const BONE := Color(0.92, 0.87, 0.76)
const DIM := Color(0.66, 0.62, 0.54)
const FAINT := Color(0.47, 0.45, 0.4)
const TOX := Color(0.62, 0.97, 0.3)
const AMBER := Color(0.98, 0.72, 0.2)
const RED := Color(0.9, 0.27, 0.17)
const INK := Color(0.07, 0.055, 0.04)

static var _paint: ShaderMaterial
static var _sh_dim: Shader

# ---------------------------------------------------------------- plates
# Turn a PanelContainer into a welded scrap plate (WastelandArt.menu_shader).
# The shader is fed through the panel's own StyleBoxFlat, so children are untouched
# and the plate follows the panel as it resizes.
# opts: head (header band px), seams, hazard (strip px), accent, danger, seed, pad, pad_top, pad_bottom
static func plate(pc: PanelContainer, opts := {}) -> ShaderMaterial:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.WHITE
	sb.anti_aliasing = false
	sb.set_expand_margin_all(24)          # room for the drop shadow
	var pad := float(opts.get("pad", 26.0))
	var hz := float(opts.get("hazard", 0.0))
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = float(opts.get("pad_top", 18.0))
	sb.content_margin_bottom = float(opts.get("pad_bottom", 22.0)) + (hz + 10.0 if hz > 0.0 else 0.0)
	pc.add_theme_stylebox_override("panel", sb)
	var m := ShaderMaterial.new()
	m.shader = WastelandArt.menu_shader()
	m.set_shader_parameter("seed", float(opts.get("seed", 0.37)))
	m.set_shader_parameter("head", float(opts.get("head", 0.0)))
	m.set_shader_parameter("seams", float(opts.get("seams", 2)))
	m.set_shader_parameter("hazard", hz)
	m.set_shader_parameter("accent", float(opts.get("accent", 1.0)))
	m.set_shader_parameter("danger", float(opts.get("danger", 0.0)))
	m.set_shader_parameter("sz", pc.size)
	pc.material = m
	pc.resized.connect(func(): m.set_shader_parameter("sz", pc.size))
	return m

# Full-screen scrim behind a menu: dims and cools the world, heavy vignette, grain.
static func scrim(strength := 0.8) -> ColorRect:
	if _sh_dim == null:
		_sh_dim = Shader.new()
		_sh_dim.code = """
shader_type canvas_item;
uniform float strength = 0.8;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void fragment() {
	vec2 c = UV - 0.5;
	float v = smoothstep(0.15, 0.85, length(c * vec2(1.0, 1.25)));
	float a = strength + (1.0 - strength) * v * 0.9;
	vec3 col = mix(vec3(0.028, 0.026, 0.022), vec3(0.008, 0.008, 0.006), v);
	col += (hash(FRAGCOORD.xy + fract(TIME) * 61.0) - 0.5) * 0.018;
	a -= 0.03 * step(0.5, fract(FRAGCOORD.y * 0.5));
	COLOR = vec4(col, clamp(a, 0.0, 1.0));
}
"""
	var r := ColorRect.new()
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m := ShaderMaterial.new()
	m.shader = _sh_dim
	m.set_shader_parameter("strength", strength)
	r.material = m
	return r

# Dark recessed tray for lists and readouts.
static func well(pad_x := 10.0, pad_y := 8.0) -> PanelContainer:
	var pc := PanelContainer.new()
	var sb: StyleBoxTexture = UITheme.sb_inset.duplicate()
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	pc.add_theme_stylebox_override("panel", sb)
	return pc

# ---------------------------------------------------------------- lettering
static func paint_mat() -> ShaderMaterial:
	if _paint == null:
		_paint = ShaderMaterial.new()
		_paint.shader = WastelandArt.paint_shader()
		_paint.set_shader_parameter("wear", 0.36)
	return _paint

# Sprayed stencil title: heavy poster face, hard outline, chipped paint.
static func title(text: String, size := 30, col := BONE, chipped := true) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", WastelandArt.font_display())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0.03, 0.022, 0.016, 0.92))
	l.add_theme_constant_override("outline_size", maxi(4, size / 6))
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", maxi(2, size / 14))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if chipped:
		l.material = paint_mat()
	return l

# Condensed, letter-spaced caps: labels, column heads, readouts.
static func stencil(text: String, size := 15, col := DIM) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", WastelandArt.font_header())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.015, 0.8))
	l.add_theme_constant_override("outline_size", 3)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

static func body(text: String, size := 16, col := BONE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

# Section label: a torn strip of masking tape, lettered in dark ink.
static func tape(text: String, size := 15) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UITheme.sb_header)
	pc.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", WastelandArt.font_header())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", INK)
	l.add_theme_color_override("font_shadow_color", Color(1, 1, 1, 0.18))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(l)
	return pc

# Section header for menus: bone stencil on a rust-steel tag with a hazard end
# (UIArt.section_texture), the same hardware as the title and pause slabs.
static var _sb_section: StyleBoxTexture
static func section(text: String, size := 15) -> PanelContainer:
	if _sb_section == null:
		_sb_section = StyleBoxTexture.new()
		_sb_section.texture = UIArt.section_texture()
		_sb_section.texture_margin_left = 26
		_sb_section.texture_margin_right = 12
		_sb_section.texture_margin_top = 7
		_sb_section.texture_margin_bottom = 9
		_sb_section.content_margin_left = 32
		_sb_section.content_margin_right = 16
		_sb_section.content_margin_top = 3
		_sb_section.content_margin_bottom = 6
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _sb_section)
	pc.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", WastelandArt.font_header())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", BONE)
	l.add_theme_color_override("font_outline_color", Color(0.02, 0.015, 0.01, 0.9))
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(l)
	return pc

# Embossed label-maker tag. tint colours the tape, fg the raised letters.
static func tag(text: String, fg := BONE, tint := Color(1, 1, 1), size := 13) -> PanelContainer:
	var pc := PanelContainer.new()
	var sb: StyleBoxTexture = UITheme.sb_tag.duplicate()
	sb.modulate_color = tint
	pc.add_theme_stylebox_override("panel", sb)
	pc.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", WastelandArt.font_header())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", fg)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(l)
	return pc

# Keycap with a glyph on it ("E", "Tab", "LB").
static func key(glyph: String, size := 14) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UITheme.sb_key)
	pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := Label.new()
	l.text = glyph
	l.add_theme_font_override("font", WastelandArt.font_header())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color(0.08, 0.07, 0.06))
	l.add_theme_color_override("font_shadow_color", Color(1, 1, 1, 0.3))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(size * 0.9, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(l)
	return pc

# "[key] what it does" pairs laid out in a row. pairs: [[glyph, text], ...]
static func hints(pairs: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in pairs.size():
		var pr: Array = pairs[i]
		for g in String(pr[0]).split("/", false):
			row.add_child(key(g.strip_edges()))
		var l := stencil(String(pr[1]), 14, DIM)
		row.add_child(l)
		if i < pairs.size() - 1:
			var gap := Control.new()
			gap.custom_minimum_size = Vector2(14, 0)
			row.add_child(gap)
	return row

# Folder tab. Call set_tab(b, on) to flip it.
static func tab(text: String, on: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_override("font", WastelandArt.font_header())
	b.add_theme_font_size_override("font_size", 19)
	b.add_theme_constant_override("outline_size", 4)
	b.custom_minimum_size = Vector2(0, 44)
	set_tab(b, on)
	return b

static func set_tab(b: Button, on: bool) -> void:
	var st: Dictionary = UITheme.sb_tab
	b.add_theme_stylebox_override("normal", st.on if on else st.off)
	b.add_theme_stylebox_override("hover", st.on if on else st.hover)
	b.add_theme_stylebox_override("pressed", st.on)
	b.add_theme_stylebox_override("hover_pressed", st.on)
	b.add_theme_stylebox_override("disabled", st.off)
	b.add_theme_stylebox_override("focus", UITheme.sb_row.focus)
	var col := Color(0.93, 1.0, 0.8) if on else DIM
	for c in ["font_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, col)
	b.add_theme_color_override("font_hover_color", col if on else BONE)
	b.modulate = Color.WHITE

# Thin scored divider with a catch-light under it.
static func rule() -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, 3)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var a := ColorRect.new()
	a.color = Color(0, 0, 0, 0.65)
	a.set_anchors_preset(Control.PRESET_TOP_WIDE)
	a.offset_bottom = 2
	a.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(a)
	var b := ColorRect.new()
	b.color = Color(1, 1, 1, 0.07)
	b.set_anchors_preset(Control.PRESET_TOP_WIDE)
	b.offset_top = 2
	b.offset_bottom = 3
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(b)
	return c

# Item icon in a recessed frame with corner brackets and a rarity glow behind it.
# w > 0 makes a wide frame (weapon renders); smooth renders draw filtered, pixel art
# stays crisp.
static func icon_frame(tex: Texture2D, px: float, glow_col: Color, w := 0.0, smooth := false) -> Control:
	var hold := well(0.0, 0.0)
	hold.custom_minimum_size = Vector2(w if w > 0.0 else px, px)
	hold.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var inner := Control.new()
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hold.add_child(inner)
	var glow := TextureRect.new()
	glow.texture = UIArt.glow_texture()
	# saturated rarities glow; common (bone/white) only warms the tray a little
	glow.modulate = Color(glow_col.r, glow_col.g, glow_col.b, 0.18 + 0.55 * glow_col.s)
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(glow)
	var ic := TextureRect.new()
	ic.texture = tex
	ic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if smooth else CanvasItem.TEXTURE_FILTER_NEAREST
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(ic)
	var br := Brackets.new()
	br.col = Color(glow_col.r, glow_col.g, glow_col.b, 0.9)
	br.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
	br.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(br)
	return hold

# ---------------------------------------------------------------- drawn widgets
# Four corner brackets.
class Brackets extends Control:
	var col := Color(0.62, 0.97, 0.3, 0.9)
	var arm := 10.0
	func _draw() -> void:
		var s := size
		for c in [[Vector2(0, 0), 1, 1], [Vector2(s.x, 0), -1, 1], [Vector2(0, s.y), 1, -1], [Vector2(s.x, s.y), -1, -1]]:
			var p: Vector2 = c[0]
			draw_line(p, p + Vector2(arm * int(c[1]), 0), col, 2.0)
			draw_line(p, p + Vector2(0, arm * int(c[2])), col, 2.0)

# Segmented gauge: `value` 0..1 lit in `col`; `delta` (signed, 0..1 units) shows a
# comparison chunk in green (better) or red (worse) past / before the fill.
class StatBar extends Control:
	var value := 0.5
	var delta := 0.0
	var col := Color(0.62, 0.97, 0.3)
	var segs := 20
	func _init() -> void:
		custom_minimum_size = Vector2(160, 12)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var s := size
		draw_rect(Rect2(Vector2.ZERO, s), Color(0.0, 0.0, 0.0, 0.55))
		var w := (s.x - 2.0) / segs
		var lit := int(round(clampf(value, 0.0, 1.0) * segs))
		var other := int(round(clampf(value - delta, 0.0, 1.0) * segs))
		for i in segs:
			var r := Rect2(1.0 + i * w, 2.0, w - 2.0, s.y - 4.0)
			var c := Color(0.16, 0.16, 0.145)
			if i < mini(lit, other):
				c = col
			elif i < lit:
				c = Color(0.45, 1.0, 0.45)            # gained over the compared item
			elif i < other:
				c = Color(0.9, 0.27, 0.17, 0.85)      # lost
			draw_rect(r, c)
			if i < maxi(lit, other):
				draw_rect(Rect2(r.position, Vector2(r.size.x, 1.0)), Color(1, 1, 1, 0.28))

# Square lamps for ranks / progress: `on` of `total` lit.
class Pips extends Control:
	var on := 0
	var total := 3
	var col := Color(0.62, 0.97, 0.3)
	var px := 11.0
	var avail := false           # the next socket can be bought now: it glows
	func _init(p_on := 0, p_total := 3, p_col := Color(0.62, 0.97, 0.3), p_px := 11.0) -> void:
		on = p_on
		total = p_total
		col = p_col
		px = p_px
		custom_minimum_size = Vector2(total * (px + 4.0), px + 2.0)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		for i in total:
			var r := Rect2(i * (px + 4.0), (size.y - px) * 0.5, px, px)
			var inner := r.grow(-2.0)
			if i < on:
				draw_rect(r.grow(1.0), Color(col.r, col.g, col.b, 0.25))
				draw_rect(r, Color(0.01, 0.01, 0.008))
				draw_rect(inner, col)
				draw_rect(Rect2(inner.position, Vector2(inner.size.x, 2.0)), Color(1, 1, 1, 0.45))
			elif i == on and avail:
				# the next rank, ready to buy: a toxic rim around a faintly lit well
				draw_rect(r.grow(1.0), Color(0.62, 0.97, 0.3, 0.35))
				draw_rect(r, Color(0.62, 0.97, 0.3, 0.95))
				draw_rect(r.grow(-1.5), Color(0.1, 0.18, 0.05))
			else:
				# an empty socket: a lit rim around a dark well, so the max rank reads
				draw_rect(r, Color(0.36, 0.35, 0.31, 0.9))
				draw_rect(r.grow(-1.0), Color(0.02, 0.02, 0.018))
				draw_rect(Rect2(inner.position + Vector2(0, inner.size.y - 1.0), Vector2(inner.size.x, 1.0)), Color(1, 1, 1, 0.06))
