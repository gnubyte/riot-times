extends Control
# The pause-the-world menu: JOURNAL (the roads through the wasteland: what to do next,
# where, what it pays, which road is tracked), INVENTORY (weight, rarity, compare,
# equip/use/drop), SKILLS (three trees + the curse branch), SURVIVOR (stats, conditions, memorial),
# BOUNTIES. Also hosts Haven/camp stations: trader, workbench, cooking, stash, board.
# Fully controller-navigable: LB/RB switch tabs, A selects, B closes.
#
# Presentation: one welded scrap plate (UIKit.plate) with a recessed header band
# carrying the sprayed title, folder tabs and instrument readouts; lists live in
# dark wells as manifest rows with rarity stripes; section labels are strips of
# masking tape; the detail pane is a spec sheet with segmented stat gauges.

class_name GameMenu

const TABS := ["JOURNAL", "INVENTORY", "SKILLS", "SURVIVOR", "BOUNTIES"]
const TAB_JOURNAL := 0
const TAB_INVENTORY := 1
const RECIPES := [
	{name="Grilled Steak", out="cooked_meat", n=1, inp={"raw_meat": 1}, xp=10},
	{name="Fire-Roasted Fish", out="cooked_fish", n=1, inp={"raw_fish": 1}, xp=10},
	{name="Clean Water", out="clean_water", n=1, inp={"dirty_water": 1}, xp=5},
	{name="Wasteland Stew", out="stew", n=1, inp={"raw_meat": 1, "beans": 1, "dirty_water": 1}, xp=25},
	{name="Pine Needle Tea", out="pine_tea", n=1, inp={"pine_needles": 2, "clean_water": 1}, xp=10},
	{name="Silverleaf Tincture", out="silverleaf_tincture", n=1, inp={"silverleaf": 2, "clean_water": 1}, xp=60},
	{name="Smoked Glowing Carp", out="cooked_fish", n=3, inp={"glow_carp": 1}, xp=20},
]
const BONE := UIKit.BONE
const DIM := UIKit.DIM
const FAINT := UIKit.FAINT
const TOX := UIKit.TOX
const AMBER := UIKit.AMBER
const RED := UIKit.RED

var hud: GameHUD
var tab_i := TAB_INVENTORY
var station := ""
var station_node: Node = null
var sel := {}
var scrim: ColorRect
var frame: Control          # full-rect holder the open/close motion is played on
var panel: PanelContainer
var title: Label
var tab_row: HBoxContainer
var info_box: HBoxContainer
var body: HBoxContainer
var sub: VBoxContainer       # full-width strip under the columns (station item card)
var foot: HBoxContainer
var _stock: Array = []
var _stock_day := -1
var _first_focus: Control = null
# The two-column stations (stash, trader) open on the far column (the stash's contents, Mags'
# stock), not on the first thing in the survivor's pack: that row is their rifle's ammo, and one
# careless accept used to bank or sell it. After a transfer the cursor stays where it was.
var _side := "right"
var _side_i := 0
var _bank_ask := ""          # ammo for a gun in hand asks twice before it leaves the pack
var _fresh := true           # nothing done yet since the station opened

func _pick_focus(left_rows: Array, right_rows: Array) -> void:
	var rows := left_rows
	if (_side == "right" and not right_rows.is_empty()) or left_rows.is_empty():
		rows = right_rows
	if not rows.is_empty():
		_first_focus = rows[clampi(_side_i, 0, rows.size() - 1)]
var _tw: Tween
var _body_tw: Tween
var _closing := false
var _row_sb := {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = 0
	offset_top = 0
	offset_right = 0
	offset_bottom = 0
	theme = UITheme.theme
	visible = false
	scrim = UIKit.scrim(0.8)
	add_child(scrim)
	panel = PanelContainer.new()
	panel.custom_minimum_size = Vector2(1240, 760)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -620
	panel.offset_top = -380
	panel.offset_right = 620
	panel.offset_bottom = 380
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_plate_mat = UIKit.plate(panel, {"head": 78.0, "seams": 3, "seed": 0.37, "pad": 28.0, "pad_top": 14.0, "pad_bottom": 26.0})
	# the motion plays on a holder: tweening the anchored panel itself would bake a
	# transient layout size into its offsets
	frame = Control.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(frame)
	frame.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 22)
	head.custom_minimum_size = Vector2(0, 60)
	v.add_child(head)
	title = UIKit.title("", 36, BONE)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title)
	tab_row = HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 4)
	tab_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_row.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(tab_row)
	info_box = HBoxContainer.new()
	info_box.add_theme_constant_override("separation", 22)
	info_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(info_box)
	body = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 18)
	v.add_child(body)
	sub = VBoxContainer.new()
	v.add_child(sub)
	foot = HBoxContainer.new()
	foot.custom_minimum_size = Vector2(0, 40)
	v.add_child(foot)
	body.sort_children.connect(_fit_seams)
	GameData.journey_changed.connect(_on_journey_changed)

# A step was finished or another road was pinned while the Journal is showing.
func _on_journey_changed() -> void:
	if visible and not _closing and station == "" and tab_i == TAB_JOURNAL:
		_rebuild()

# Welds go in the gaps between the page's columns, so no seam runs through a list;
# single-column pages keep the plate's evenly spaced panels.
var _plate_mat: ShaderMaterial
func _fit_seams() -> void:
	if _plate_mat == null:
		return
	var cols: Array[Control] = []
	for c in body.get_children():
		if c is Control and (c as Control).visible:
			cols.append(c as Control)
	var px := panel.get_global_rect().position.x
	var at := Vector4(-1.0, -1.0, -1.0, -1.0)
	var n := 0
	for i in range(mini(cols.size() - 1, 4)):
		at[n] = (cols[i].get_global_rect().end.x + cols[i + 1].get_global_rect().position.x) * 0.5 - px
		n += 1
	_plate_mat.set_shader_parameter("seam_at", at)
	_plate_mat.set_shader_parameter("seams", float(n + 1) if n > 0 else 3.0)

func _unhandled_input(event: InputEvent) -> void:
	if not visible or _closing:
		if event.is_action_pressed("menu") and GameData.alive and hud != null and hud.player != null and hud.player.in_vehicle == null and not get_tree().paused:
			get_viewport().set_input_as_handled()
			open_tabs()
		return
	if event.is_action_pressed("menu") or event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		close()
	elif station == "" and event.is_action_pressed("tab_next"):
		get_viewport().set_input_as_handled()
		tab_i = (tab_i + 1) % TABS.size()
		_forced_from = -1
		SFX.play("ui", -12.0, 1.1)
		_rebuild()
	elif station == "" and event.is_action_pressed("tab_prev"):
		get_viewport().set_input_as_handled()
		tab_i = (tab_i + TABS.size() - 1) % TABS.size()
		_forced_from = -1
		SFX.play("ui", -12.0, 1.0)
		_rebuild()

# Opens on the tab it was left on (Inventory to begin with), except when the Journal has
# news this survivor has not seen: a new Day One step, or the roads have just opened
# ("pick a road"). Inventory is then one tab press away, and the next open goes back to
# the tab the player was using.
func open_tabs() -> void:
	station = ""
	station_node = null
	if OS.get_environment("RT_UI_SHOW") == "":      # dev shots pick their own tab
		if _journal_news():
			if tab_i != TAB_JOURNAL:
				_forced_from = tab_i
			tab_i = TAB_JOURNAL
		elif _forced_from >= 0:
			if tab_i == TAB_JOURNAL:
				tab_i = _forced_from
			_forced_from = -1
	_open()

# Straight to the Journal (for the HUD's "pick a road" prompt).
func open_journal() -> void:
	station = ""
	station_node = null
	tab_i = TAB_JOURNAL
	_open()

func open_station(kind: String, node: Node) -> void:
	_side = "right"
	_side_i = 0
	_bank_ask = ""
	_fresh = true
	station = kind
	station_node = node
	_open()

func _open() -> void:
	_closing = false
	visible = true
	get_tree().paused = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	sel = {}
	SFX.play("ui", -8.0, 0.9)
	_rebuild()
	# the plate drops into place: a short heavy slide, no bounce
	if _tw and _tw.is_valid():
		_tw.kill()
	frame.position = Vector2(0, -26)
	frame.modulate = Color(1, 1, 1, 0.0)
	scrim.modulate.a = 0.0
	_tw = create_tween()
	_tw.set_parallel(true)
	_tw.tween_property(scrim, "modulate:a", 1.0, 0.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tw.tween_property(frame, "position:y", 0.0, 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tw.tween_property(frame, "modulate:a", 1.0, 0.14)

func close() -> void:
	if not visible or _closing:
		return
	get_tree().paused = false
	if GameData.alive:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	SFX.play("ui", -10.0, 0.75)
	# short fade so the world doesn't pop back in; input is live again immediately
	_closing = true
	if _tw and _tw.is_valid():
		_tw.kill()
	_tw = create_tween()
	_tw.set_parallel(true)
	_tw.tween_property(scrim, "modulate:a", 0.0, 0.12)
	_tw.tween_property(frame, "modulate:a", 0.0, 0.1)
	_tw.tween_property(frame, "position:y", 14.0, 0.12).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_tw.chain().tween_callback(func():
		visible = false
		_closing = false)

# ---------------- helpers ----------------
func _clear(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()

func _label(parent: Node, text: String, size := 16, col := BONE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l

# Condensed caps caption (column heads, readout names).
func _cap(parent: Node, text: String, size := 14, col := FAINT) -> Label:
	var l := UIKit.stencil(text, size, col)
	parent.add_child(l)
	return l

# Big sprayed sub-title inside a pane.
func _heading(parent: Node, text: String, size := 26, col := BONE) -> Label:
	var l := UIKit.title(text, size, col, false)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l

# Section label on a strip of masking tape.
func _header(parent: Node, text: String) -> void:
	var holder := MarginContainer.new()
	holder.add_theme_constant_override("margin_top", 5 if parent.get_child_count() > 0 else 0)
	holder.add_theme_constant_override("margin_bottom", 1)
	parent.add_child(holder)
	holder.add_child(UIKit.section(text.to_upper()))

# Instrument readout in the header band: small caption over a value.
func _readout(caption: String, value: String, col := BONE) -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", -3)
	info_box.add_child(vb)
	_cap(vb, caption, 13, FAINT)
	var val := UIKit.stencil(value, 19, col)
	vb.add_child(val)

func _row_styles(right_pad: float, left_pad := 0.0) -> Dictionary:
	var key := int(ceil(right_pad / 24.0)) * 24
	var lkey := "%d_%d" % [key, int(left_pad)]
	if not _row_sb.has(lkey):
		var d := {}
		for st in ["normal", "hover", "pressed", "disabled", "focus"]:
			var sb: StyleBoxTexture = (UITheme.sb_row[st] as StyleBoxTexture).duplicate()
			# the rusted strip tiles along long rows instead of smearing its rust
			if st != "focus":     # (the focus ring's inner glow would repeat as stripes)
				sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
			sb.content_margin_right = 14.0 + key
			if left_pad > 0.0:
				sb.content_margin_left = left_pad
			d[st] = sb
		_row_sb[lkey] = d
	return _row_sb[lkey]

# Icon slot at the left of a manifest row: one width for every row so the names line
# up; weapon renders fill it on a pale chip, square sprites sit centred in it.
const ROW_ICON := Vector2(92, 40)
const ROW_H := 48.0
func _row_icon(b: Button, id: String) -> void:
	var slot := Control.new()
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.anchor_top = 0.5
	slot.anchor_bottom = 0.5
	slot.offset_left = 13.0
	slot.offset_right = 13.0 + ROW_ICON.x
	slot.offset_top = -ROW_ICON.y * 0.5
	slot.offset_bottom = ROW_ICON.y * 0.5
	b.add_child(slot)
	if IconArt.is_render(id):
		var chip := Panel.new()
		var sb := StyleBoxFlat.new()
		# a dark recessed slot: the graded render's rim light and keyline carry the gun
		sb.bg_color = Color(0.16, 0.15, 0.128, 0.92)
		sb.border_color = Color(0.36, 0.33, 0.27, 0.55)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(2)
		chip.add_theme_stylebox_override("panel", sb)
		chip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(chip)
	var ic := TextureRect.new()
	ic.texture = ItemDB.icon(id)
	ic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ic.offset_left = 1
	ic.offset_right = -1
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(ic)
	b.set_meta("icon_slot", ic)

# Manifest row: the workhorse list entry. `right` is a right-aligned readout
# (count, level, price); the callback fires on press. `left` reserves room for an
# icon slot (_row_icon).
func _button(parent: Node, text: String, cb: Callable, col := BONE, min_w := 0.0, right := "", right_col := DIM, left := 0.0) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.add_theme_font_override("font", WastelandArt.font_stencil())
	b.add_theme_font_size_override("font_size", 18)
	b.add_theme_constant_override("outline_size", 3)
	b.add_theme_color_override("font_color", col)
	b.add_theme_color_override("font_hover_color", col.lightened(0.3))
	b.add_theme_color_override("font_focus_color", col.lightened(0.3))
	b.add_theme_color_override("font_pressed_color", col.lightened(0.45))
	b.add_theme_color_override("font_disabled_color", Color(col.r, col.g, col.b, 0.38))
	b.add_theme_color_override("icon_disabled_color", Color(1, 1, 1, 0.4))
	b.custom_minimum_size = Vector2(min_w, ROW_H if left > 0.0 else 38.0)
	b.focus_mode = Control.FOCUS_ALL
	var est := 0.0
	if right != "":
		est = right.length() * 8.5 + 10.0
	var st := _row_styles(est, left)
	b.add_theme_stylebox_override("normal", st.normal)
	b.add_theme_stylebox_override("hover", st.hover)
	b.add_theme_stylebox_override("pressed", st.pressed)
	b.add_theme_stylebox_override("hover_pressed", st.pressed)
	b.add_theme_stylebox_override("disabled", st.disabled)
	b.add_theme_stylebox_override("focus", st.focus)
	b.pressed.connect(func():
		SFX.play("click", -10.0)
		cb.call())
	b.focus_entered.connect(func(): SFX.play("ui", -22.0, 1.5))
	if right != "":
		var rl := UIKit.stencil(right, 15, right_col)
		rl.name = "Right"
		rl.anchor_left = 1.0
		rl.anchor_right = 1.0
		rl.anchor_top = 0.0
		rl.anchor_bottom = 1.0
		rl.offset_left = -est - 14.0
		rl.offset_right = -12.0
		rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		b.add_child(rl)
	parent.add_child(b)
	if _first_focus == null:
		_first_focus = b
	return b

# Coloured stripe down a row's left edge (item rarity / state).
func _stripe(b: Button, col: Color) -> ColorRect:
	var s := ColorRect.new()
	s.color = col
	s.anchor_bottom = 1.0
	s.offset_left = 1
	s.offset_right = 5
	s.offset_top = 2
	s.offset_bottom = -2
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(s)
	return s

# The row whose spec sheet is showing wears a toxic stripe and a pointer notch.
var _sel_mark: Control = null
var _sel_row: Button = null
func _mark_row(b: Button) -> void:
	if _sel_mark != null and is_instance_valid(_sel_mark):
		_sel_mark.queue_free()
	if _sel_row != null and is_instance_valid(_sel_row):
		_sel_row.focus_neighbor_right = NodePath()    # its actions are about to be replaced
	_sel_row = b
	var m := Control.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(m)
	var s := ColorRect.new()
	s.color = TOX
	s.anchor_bottom = 1.0
	s.offset_left = 1
	s.offset_right = 6
	s.offset_top = 1
	s.offset_bottom = -1
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(s)
	var glow := ColorRect.new()
	glow.color = Color(TOX.r, TOX.g, TOX.b, 0.07)
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glow.offset_left = 6
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(glow)
	_sel_mark = m

# Spec sheets follow controller / keyboard focus: moving through a list turns the
# page on the right without a press (a click focuses too). The pane is refilled in
# place, so focus and scroll position never jump.
var _detail: VBoxContainer = null
var _detail_fill := Callable()
func _preview(entry: Dictionary, b: Button) -> void:
	if _closing or _detail == null or not is_instance_valid(_detail) or sel == entry:
		return
	sel = entry
	_mark_row(b)
	if _detail_fill.is_valid():
		_detail_fill.call()

# Controller path: right from the shown row enters its action buttons; left from any
# action returns to that row (not whichever row happens to sit level with it).
func _link_detail() -> void:
	if _sel_row == null or not is_instance_valid(_sel_row) or _detail == null:
		return
	var acts := _detail.find_children("*", "Button", true, false)
	if acts.is_empty():
		_sel_row.focus_neighbor_right = NodePath()
		return
	_sel_row.focus_neighbor_right = _sel_row.get_path_to(acts[0])
	for a in acts:
		# only the leftmost button of each action row; the rest keep walking along their row
		if (a as Node).get_index() == 0:
			(a as Button).focus_neighbor_left = (a as Button).get_path_to(_sel_row)

func _refill_detail() -> VBoxContainer:
	_clear(_detail)
	_detail.modulate.a = 0.35
	var tw := _detail.create_tween()
	tw.tween_property(_detail, "modulate:a", 1.0, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	return _detail

# Row for an inventory entry: icon, name in rarity colour, stripe, count / level /
# equipped slot on the right (plus `extra`, e.g. a price).
func _entry_row(parent: Node, e: Dictionary, cb: Callable, min_w := 0.0, extra := "", extra_col := DIM) -> Button:
	var parts: Array = []
	var uid := int(e.get("uid", 0))
	if uid != 0:
		for s in GameData.equipped:
			if int(GameData.equipped[s]) == uid:
				parts.append("◆ %s" % String(s).to_upper())
	var cnt := int(e.get("count", 1))
	if cnt > 1:
		parts.append("×%d" % cnt)
	if ItemDB.is_unique(e.id):
		parts.append("LV %d" % int(e.get("level", 1)))
	if extra != "":
		parts.append(extra)
	var equipped := uid != 0 and GameData.is_equipped(uid)
	var rcol := extra_col if extra != "" else (TOX if equipped else DIM)
	var b := _button(parent, ItemDB.display_name(e), cb, _entry_color(e), min_w, "   ".join(parts), rcol, ROW_ICON.x + 24.0)
	_row_icon(b, String(e.id))
	var rc := _entry_color(e)
	_stripe(b, rc if ItemDB.is_unique(e.id) else Color(0.3, 0.3, 0.27, 0.8))
	return b

# Action slab (EQUIP, USE, BUY, UPGRADE, DROP...): the title / pause screen's rusted
# slab hardware, sized to its words. The first action of a row is the primary one
# (lit hazard block); `set_dead` greys one out that can't be used yet.
func _action(parent: Node, text: String, cb: Callable, col := BONE) -> Button:
	var fs := 21
	var tw := WastelandArt.font_display().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var first := parent.get_child_count() == 0
	var b := SlabButton.new(text, Vector2(maxf(150.0, tw + 74.0), 46), {"font_size": fs, "heavy": false,
		"primary": first and not (col.r > 0.95 and col.g < 0.6), "color": col, "seed": float(text.hash() % 997) / 199.0, "pitch": 1.15})
	b.activated.connect(cb)
	parent.add_child(b)
	if _first_focus == null:
		_first_focus = b
	return b

# Holder for a row of action slabs: room around them for the slab's glow, its hover
# scale and the sparks.
func _slab_row(row: HBoxContainer) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 6)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)
	m.add_child(row)
	return m

# List in a dark recessed tray. Returns the VBox to fill.
func _scroll(parent: Node, w: float) -> VBoxContainer:
	var tray := UIKit.well(8.0, 8.0)
	tray.custom_minimum_size = Vector2(w, 0)
	tray.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(tray)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	tray.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 3)
	sc.add_child(v)
	return v

func _col(parent: Node, w: float) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(w, 0)
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 8)
	parent.add_child(v)
	return v

# Detail pane: no tray, but scrolls if a long spec sheet ever outgrows the plate.
func _pane(parent: Node, w: float) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(w, 0)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	parent.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	sc.add_child(v)
	return v

# Column inside its own tray (cards for skills, bounties, the memorial).
func _card(parent: Node, w: float, expand := true) -> VBoxContainer:
	var tray := UIKit.well(14.0, 12.0)
	tray.custom_minimum_size = Vector2(w, 0)
	if expand:
		tray.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(tray)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	tray.add_child(v)
	return v

# Placeholder for a pane with nothing to show: a stencilled empty tray, not a void.
func _empty_sheet(parent: Node, head: String, text: String) -> void:
	var tray := UIKit.well(18.0, 16.0)
	tray.custom_minimum_size = Vector2(0, 132)
	parent.add_child(tray)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	tray.add_child(row)
	var ic := TextureRect.new()
	ic.texture = ItemDB.icon("crate")
	ic.custom_minimum_size = Vector2(64, 64)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	ic.modulate = Color(0.55, 0.55, 0.5, 0.55)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_theme_constant_override("separation", 4)
	row.add_child(col)
	col.add_child(UIKit.title(head, 26, FAINT, false))
	_label(col, text, 15, DIM)

func _tags(parent: Node) -> HFlowContainer:
	# wraps onto a second line instead of pushing the pane wider
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 5)
	parent.add_child(row)
	return row

# "NAME  [gauge]  value" line for the spec sheet. delta is in gauge units (0..1).
func _stat(parent: GridContainer, caption: String, value: float, text: String, delta := 0.0, col := Color(0.84, 0.8, 0.68), w := 220.0) -> void:
	_cap(parent, caption, 14, DIM)
	var bar := UIKit.StatBar.new()
	bar.value = value
	bar.delta = delta
	bar.col = col
	bar.custom_minimum_size = Vector2(w, 12)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(bar)
	var val := UIKit.stencil(text, 15, BONE)
	parent.add_child(val)

func _worn(e: Dictionary) -> bool:
	var uid := int(e.get("uid", 0))
	return uid != 0 and GameData.is_equipped(uid)

func _entry_color(e: Dictionary) -> Color:
	if ItemDB.is_unique(e.id):
		return ItemDB.rarity_color(int(e.get("rarity", 0)))
	return BONE

# ---------------- build ----------------
func _rebuild() -> void:
	_clear(tab_row)
	_clear(body)
	_clear(sub)
	_clear(info_box)
	_clear(foot)
	_first_focus = null
	_detail = null
	_detail_fill = Callable()
	_sel_mark = null
	_sel_row = null
	_strip_name = null
	_bench_card = null
	_strip_row = null
	var d := GameData.derived()
	_readout("LOAD", "%.1f / %.0f KG%s" % [float(d.weight), float(d.carry), "  OVER" if d.encumbered else ""], RED if d.encumbered else BONE)
	_readout("GLOWSHARDS", "✦ %d" % GameData.shards, Color(0.78, 1.0, 0.5))
	_readout("SKILL POINTS", str(GameData.skill_points), TOX if GameData.skill_points > 0 else DIM)
	var pad := GameData.input_mode == "pad"
	var hint_pairs: Array = []
	if station != "":
		title.text = {"trader": "MAGS' TRADING POST", "workbench": "WORKBENCH", "stove": "COOKING", "campfire": "CAMPFIRE", "stash": "HAVEN STASH", "board": "BOUNTY BOARD"}.get(station, station.to_upper())
		match station:
			"trader": _trader()
			"workbench": _workbench()
			"stove", "campfire": _cooking()
			"stash": _stash()
			"board": _board()
	else:
		title.text = GameData.char_name.to_upper()
		for i in TABS.size():
			var idx := i
			var tb := UIKit.tab(TABS[i], i == tab_i)
			tb.focus_mode = Control.FOCUS_NONE
			tb.pressed.connect(func():
				tab_i = idx
				_forced_from = -1
				SFX.play("ui", -12.0, 1.1)
				_rebuild())
			tab_row.add_child(tb)
		match tab_i:
			0: _journal()
			1: _inventory()
			2: _skills()
			3: _survivor()
			4: _bounties()
		hint_pairs.append(["LB/RB" if pad else "Z/X", "SWITCH TABS"])
	hint_pairs.append(["A" if pad else "Click", "SELECT"])
	hint_pairs.append(["B" if pad else "Esc/Tab", "CLOSE"])
	foot.add_child(UIKit.hints(hint_pairs))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(gap)
	# a BACK slab for the mouse (pads use B); never takes focus, so lists keep it
	var back := SlabButton.new("BACK", Vector2(150, 40), {"font_size": 22, "heavy": false, "seed": 3.3})
	back.focus_mode = Control.FOCUS_NONE
	back.mouse_entered.connect(func(): back._hover(true))
	back.mouse_exited.connect(func(): back._hover(false))
	back.activated.connect(close)
	foot.add_child(back)
	if _first_focus != null:
		_first_focus.call_deferred("grab_focus")
	# content swap fade — reads as a page turn, not a hard cut
	if _body_tw and _body_tw.is_valid():
		_body_tw.kill()
	body.modulate.a = 0.0
	_body_tw = create_tween()
	_body_tw.tween_property(body, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

# ---------------- journal ----------------
# The roads through the wasteland (Journey.gd): Day One while it is open, then THE HUNT,
# THE SALVAGE, THE CURE and HAVEN. Left: one card per road (name, tagline, step lamps,
# the step it is on). Right: the focused road's sheet: what to do now, where, what it
# pays, the TRACK slab and the whole ladder (walked steps struck out, the ones ahead
# blacked out down to their place).
const STATION_NAMES := {"stash": "HAVEN  ·  THE STASH", "board": "HAVEN  ·  BOUNTY BOARD", "trader": "HAVEN  ·  MAGS' TRADING POST",
	"stove": "HAVEN  ·  THE STOVE", "bed": "HAVEN  ·  YOUR BUNK", "workbench": "HAVEN  ·  THE WORKBENCH",
	"grave": "YOUR LAST GRAVE", "": "ANYWHERE IN THE VALLEY"}
# steps whose marker follows the nearest of something: [the Journal's WHERE line, the ladder's short tag]
const MOVING_NAMES := {"@undead": ["The nearest of the dead", "THE NEAREST DEAD"],
	"@container": ["An unopened container on new ground", "UNOPENED CONTAINERS"],
	"@night": ["Whatever hunts tonight", "WHATEVER HUNTS TONIGHT"],
	"dock": ["Silver Lake dock", "SILVER LAKE DOCK"], "lakeshore": ["Silver Lake shore", "SILVER LAKE SHORE"],
	"beast": ["Split-Tusk's den, past Last Chance Gas", "SPLIT-TUSK'S DEN"]}
# only used when no world is loaded (previews): the live titles come from World.pois
const POI_FALLBACK := {"haven": "HAVEN", "gas": "LAST CHANCE GAS", "pinewood": "PINEWOOD", "scrapjaw": "SCRAPJAW YARD",
	"mall": "GALLERIA UNDER", "halberd": "CAMP HALBERD", "plaza": "DOWNTOWN PLAZA", "blacksite": "BLACK SITE HALBERD",
	"cabins": "PINEWOOD CABINS", "lake": "SILVER LAKE", "cryo": "THE CRYO VAULT", "grave": "YOUR LAST BODY"}
const REWARD_WORDS := {"@weapon": "a weapon", "@weapon_rare": "a rare weapon", "@weapon_epic": "an epic weapon",
	"@armor": "armor", "@melee": "a melee weapon", "@weapon_up": "a better gun", "@armor_up": "better armor",
	"@pack_up": "a bigger pack", "@melee_up": "a heavier melee weapon"}
const REWARD_PICS := {"@weapon": "ar", "@weapon_rare": "dmr", "@weapon_epic": "lmg", "@melee": "machete", "@armor": "jacket",
	"@weapon_up": "smg", "@armor_up": "leather", "@pack_up": "hiking_pack", "@melee_up": "axe"}
var _jsel := ""              # the road whose sheet is showing
var _forced_from := -1       # tab to go back to after the Journal opened itself with news

# The Journal has something this survivor has not seen: a new Day One step, or the
# roads have just opened ("pick a road").
func _journal_news() -> bool:
	if GameData.world.is_empty() or not GameData.alive:
		return false
	var seen: Dictionary = GameData.stats.get("journal_seen", {})
	if not Journey.dayone_done():
		return int(seen.get("step", -1)) != int(Journey.state("dayone").get("step", 0))
	return not bool(seen.get("roads", false))

# Where a step happens, in the world's own words.
func _place_name(at: String, short := false) -> String:
	if MOVING_NAMES.has(at):
		return String((MOVING_NAMES[at] as Array)[1 if short else 0])
	if at.begins_with("@"):
		return "THE NEAREST ONE"
	if STATION_NAMES.has(at):
		return String(STATION_NAMES[at])
	if is_inside_tree():
		var w: Node = get_tree().get_first_node_in_group("world_root")
		if w != null and w.get("pois") is Array:
			var ps: Array = w.get("pois")
			for p: Dictionary in ps:
				if String(p.get("id", "")) == at:
					return String(p.get("title", at)).to_upper()
	return String(POI_FALLBACK.get(at, at.to_upper()))

# "+250 XP  ·  50 ✦  ·  a rare weapon"
func _reward_words(s: Dictionary) -> String:
	var parts: Array = []
	if int(s.get("xp", 0)) > 0:
		parts.append("+%d XP" % int(s.xp))
	if int(s.get("shards", 0)) > 0:
		parts.append("%d ✦" % int(s.shards))
	var rw := String(s.get("reward", ""))
	if rw != "":
		parts.append(String(REWARD_WORDS[rw]) if REWARD_WORDS.has(rw) else String(ItemDB.get_def(rw).get("name", rw)))
	return "  ·  ".join(parts)

# Steps walked on a road (all of them once it is finished).
func _road_at(tid: String) -> int:
	var n := Journey.steps(tid).size()
	if Journey.current(tid).is_empty():
		return n
	return mini(int(Journey.state(tid).get("step", 0)), n)

func _step_prog(tid: String, s: Dictionary) -> int:
	var p := int(Journey.state(tid).get("prog", 0))
	if String(s.get("stat", "")) == "level":
		p = maxi(p, GameData.level)
	return mini(p, int(s.get("goal", 1)))

func _journal() -> void:
	var ids: Array = Journey.track_ids()
	if _jsel == "" or not ids.has(_jsel):
		_jsel = Journey.pinned()
		if _jsel == "" or not ids.has(_jsel):
			_jsel = String(ids[0])
	# the first look at the Journal after Day One: the roads have just opened
	var seen: Dictionary = GameData.stats.get("journal_seen", {})
	var pick := Journey.dayone_done() and not bool(seen.get("roads", false)) and not Journey.pinned().is_empty()
	GameData.stats["journal_seen"] = {"step": int(Journey.state("dayone").get("step", 0)), "roads": Journey.dayone_done()}
	var left := _col(body, 500)
	# standing: steps walked across the four roads
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 12)
	left.add_child(srow)
	var rn := Journey.renown()
	var rt := Journey.total_steps()
	var cap := UIKit.stencil("RENOWN", 17, FAINT)
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	srow.add_child(cap)
	srow.add_child(UIKit.title("%d / %d" % [rn, rt], 30, AMBER if rn < rt else TOX, false))
	var rbar := UIKit.StatBar.new()
	rbar.segs = maxi(1, rt)
	rbar.value = float(rn) / maxf(1.0, float(rt))
	rbar.col = AMBER if rn < rt else TOX
	rbar.custom_minimum_size = Vector2(0, 14)
	rbar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rbar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	srow.add_child(rbar)
	if pick:
		_pick_call(left)
	else:
		var idea := _label(left, "Four roads cross the valley. Walk any of them, in any order. XP lands on the spot; shards and gear earned outside the walls are paid when you walk back into Haven.", 14, DIM)
		idea.add_theme_constant_override("line_spacing", -2)
	_owed_plate(left)
	var list := _scroll(left, 500)
	for tid: String in ids:
		_road_card(list, tid)
	_detail = _pane(body, 660)
	_detail_fill = _journal_detail
	_journal_detail()

# "PICK A ROAD": the call to action on the first Journal after Day One.
func _pick_call(parent: Node) -> void:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.2, 0.15, 0.04, 0.82)
	sb.border_color = AMBER
	sb.border_width_left = 5
	sb.content_margin_left = 16
	sb.content_margin_right = 12
	sb.content_margin_top = 4
	sb.content_margin_bottom = 7
	pc.add_theme_stylebox_override("panel", sb)
	parent.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -2)
	pc.add_child(v)
	var h := UIKit.title("PICK A ROAD", 34, Color(1.0, 0.86, 0.45), false)
	v.add_child(h)
	var pin := String(Journey.META[Journey.pinned()].name)
	var t := _label(v, "The wasteland is open. Four roads, any order, all of them count at once. %s is tracked for now: choose a road below and press TRACK THIS ROAD to follow another." % pin, 14, BONE)
	t.add_theme_constant_override("line_spacing", -2)
	# the heading breathes so the eye lands on it first
	h.pivot_offset = Vector2(0, 20)
	var tw := h.create_tween().set_loops()
	tw.tween_property(h, "modulate", Color(1.25, 1.2, 1.0), 0.6).set_trans(Tween.TRANS_SINE)
	tw.tween_property(h, "modulate", Color(0.85, 0.85, 0.85), 0.6).set_trans(Tween.TRANS_SINE)

# What Haven is holding for the survivor (Journey.owed()): a pay slip under the standing.
func _owed_plate(parent: Node) -> void:
	if Journey.owed_count() <= 0:
		return
	var o: Dictionary = Journey.owed()
	var green := Color(0.6, 1.0, 0.62)
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.16, 0.06, 0.82)
	sb.border_color = green
	sb.border_width_left = 5
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 5
	sb.content_margin_bottom = 6
	pc.add_theme_stylebox_override("panel", sb)
	parent.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	pc.add_child(v)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	var ic := GameHUD.PinIcon.new()
	ic.kind = 2
	ic.col = green
	ic.custom_minimum_size = Vector2(18, 20)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var cap := UIKit.stencil("HAVEN OWES YOU %d" % Journey.owed_count(), 19, green.lightened(0.15))
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(cap)
	row.add_child(UIKit.stencil("PAID AT THE GATE", 13, Color(0.62, 0.8, 0.6)))
	var parts: Array = []
	if int(o.get("shards", 0)) > 0:
		parts.append("%d ✦ shards" % int(o.shards))
	for rw: String in (o.get("rewards", []) as Array):
		parts.append(Journey.reward_words(rw))
	var t := _label(v, "Waiting for you: %s. Walk back into Haven and it is yours. Die out there and it waits for the next survivor." % ",  ".join(parts), 14, BONE)
	t.add_theme_constant_override("line_spacing", -2)

# One road in the list: a focusable rusted row carrying the road's own lettering.
func _road_card(parent: Node, tid: String) -> void:
	var m: Dictionary = Journey.META[tid]
	var rc: Color = m.color
	var ss: Array = Journey.steps(tid)
	var cur: Dictionary = Journey.current(tid)
	var at := _road_at(tid)
	var ended := cur.is_empty()
	var b := _button(parent, "", func() -> void: _journal_enter(), rc)
	b.custom_minimum_size = Vector2(0, 84)
	b.focus_entered.connect(_journal_preview.bind(tid, b))
	_stripe(b, rc if not ended else Color(rc.r, rc.g, rc.b, 0.45))
	if tid == _jsel:
		_first_focus = b
		_mark_row(b)
	var mc := MarginContainer.new()
	mc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mc.add_theme_constant_override("margin_left", 18)
	mc.add_theme_constant_override("margin_right", 14)
	mc.add_theme_constant_override("margin_top", 5)
	mc.add_theme_constant_override("margin_bottom", 8)
	mc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(mc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mc.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(top)
	var nm := UIKit.title(String(m.name), 23, rc if not ended else rc.darkened(0.25), false)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nm)
	var pips := UIKit.Pips.new(at, ss.size(), rc, 10.0)
	pips.avail = not ended
	top.add_child(pips)
	if ended:
		top.add_child(UIKit.tag("ROAD'S END", Color(1.0, 0.9, 0.82), Color(1.7, 0.55, 0.42)))
	elif Journey.pinned() == tid:
		top.add_child(UIKit.tag("TRACKING", Color(0.06, 0.08, 0.03), Color(4.2, 6.6, 2.0)))
	var tagl := UIKit.body(String(m.tag), 13, DIM)
	tagl.autowrap_mode = TextServer.AUTOWRAP_OFF
	tagl.clip_text = true
	tagl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(tagl)
	var now := HBoxContainer.new()
	now.add_theme_constant_override("separation", 10)
	now.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(now)
	var txt := UIKit.stencil("Nothing left to prove here." if ended else String(cur.text), 16, DIM if ended else BONE)
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt.clip_text = true
	txt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	now.add_child(txt)
	if not ended:
		now.add_child(UIKit.stencil("%d / %d" % [_step_prog(tid, cur), int(cur.goal)], 16, rc))

# Moving through the roads turns the sheet on the right (focus follows pad, keys and clicks).
func _journal_preview(tid: String, b: Button) -> void:
	if _closing or _detail == null or not is_instance_valid(_detail) or _jsel == tid:
		return
	_jsel = tid
	_mark_row(b)
	_journal_detail()

# A / Enter / click on a road steps into its sheet: onto the TRACK slab when there is one.
func _journal_enter() -> void:
	if _detail == null or not is_instance_valid(_detail):
		return
	var acts := _detail.find_children("*", "Button", true, false)
	if not acts.is_empty():
		(acts[0] as Button).grab_focus()

func _journal_detail() -> void:
	var right := _refill_detail()
	var tid := _jsel
	if not Journey.META.has(tid):
		return
	var m: Dictionary = Journey.META[tid]
	var rc: Color = m.color
	var ss: Array = Journey.steps(tid)
	var cur: Dictionary = Journey.current(tid)
	var at := _road_at(tid)
	var ended := cur.is_empty()
	var pinned := Journey.pinned() == tid
	var dayone_open := not Journey.dayone_done()
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 18)
	right.add_child(head)
	var nm := UIKit.title(String(m.name), 36, rc, false)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(nm)
	if ended:
		var st := _stamp("ROAD'S END", Color(0.95, 0.42, 0.3), 24, deg_to_rad(-5.0))
		st.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(st)
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(10, 0)
		head.add_child(gap)
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 14)
	right.add_child(trow)
	var tagl := _label(trow, String(m.tag), 16, Color(0.82, 0.78, 0.68))
	tagl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tg := HBoxContainer.new()
	tg.add_theme_constant_override("separation", 6)
	tg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	trow.add_child(tg)
	if pinned:
		tg.add_child(UIKit.tag("TRACKING", Color(0.06, 0.08, 0.03), Color(4.2, 6.6, 2.0)))
	tg.add_child(UIKit.tag("%d OF %d STEPS WALKED" % [at, ss.size()], BONE))
	if tid == "dayone":
		tg.add_child(UIKit.tag("THIS SURVIVOR ONLY", DIM))
	if not ended:
		_header(right, "NOW  ·  STEP %d" % (at + 1))
		_heading(right, String(cur.text).to_upper(), 25, BONE)
		var goal := int(cur.goal)
		var prog := _step_prog(tid, cur)
		var prow := HBoxContainer.new()
		prow.add_theme_constant_override("separation", 12)
		right.add_child(prow)
		var bar := UIKit.StatBar.new()
		bar.segs = clampi(goal, 1, 20)
		bar.value = clampf(float(prog) / maxf(1.0, float(goal)), 0.0, 1.0)
		bar.col = rc
		bar.custom_minimum_size = Vector2(maxf(46.0, minf(420.0, bar.segs * 30.0)), 14)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		prow.add_child(bar)
		prow.add_child(UIKit.stencil("%d / %d" % [prog, goal], 18, rc))
		_label(right, Journey.hint_for(tid, cur), 15, Color(0.82, 0.78, 0.68))
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 16)
		grid.add_theme_constant_override("v_separation", 3)
		right.add_child(grid)
		_cap(grid, "WHERE", 14, FAINT).custom_minimum_size = Vector2(72, 0)
		_cap(grid, _place_name(String(cur.get("at", ""))), 17, BONE)
		_cap(grid, "PAYS", 14, FAINT)
		var pay := HBoxContainer.new()
		pay.add_theme_constant_override("separation", 10)
		grid.add_child(pay)
		_cap(pay, _reward_words(cur).to_upper(), 17, Color(0.78, 1.0, 0.5))
		var rw := String(cur.get("reward", ""))
		if rw != "":
			var pic := String(REWARD_PICS.get(rw, rw))
			var ic := TextureRect.new()
			ic.texture = ItemDB.icon(pic)
			ic.custom_minimum_size = Vector2(66, 28) if IconArt.is_render(pic) else Vector2(28, 28)
			ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			pay.add_child(ic)
		# tracking: one road at a time feeds the HUD line, the compass and the beacon
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 16)
		right.add_child(_slab_row(row))
		var note := ""
		if tid == "dayone":
			note = "Day One is tracked until it is finished: it can't be unpinned while it is open. The roads below are already counting."
		elif dayone_open:
			var dead := _action(row, "TRACK THIS ROAD", func() -> void: pass)
			(dead as SlabButton).set_dead(true)
			note = "Day One can't be unpinned while it is open. Finish it, then track any road. This one still counts what you do."
		elif pinned:
			note = "Your HUD, compass and beacon point at this step. Track another road any time; nothing is lost."
		else:
			_action(row, "TRACK THIS ROAD", func() -> void: Journey.pin(tid))
			note = "Points the HUD, compass and beacon here. The other roads keep counting."
		var nl := _label(row, note, 14, TOX if (pinned and tid != "dayone") else DIM)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	else:
		_label(right, "Every step of this road is walked. What it paid is yours; what it changed stays changed for whoever comes after you.", 15, DIM)
	# the whole ladder
	_header(right, "THE ROAD")
	var ladder := VBoxContainer.new()
	ladder.add_theme_constant_override("separation", 1)
	right.add_child(ladder)
	for i in ss.size():
		var s: Dictionary = ss[i]
		var lr := HBoxContainer.new()
		lr.add_theme_constant_override("separation", 10)
		ladder.add_child(lr)
		var num := UIKit.stencil("%d" % (i + 1), 14, FAINT)
		num.custom_minimum_size = Vector2(14, 0)
		lr.add_child(num)
		if i < at:
			lr.add_child(Tick.new(rc.darkened(0.1)))
			var sl := Strike.new()
			sl.text = String(s.text)
			sl.add_theme_font_override("font", WastelandArt.font_header())
			sl.add_theme_font_size_override("font_size", 15)
			sl.add_theme_color_override("font_color", FAINT)
			sl.clip_text = true
			sl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lr.add_child(sl)
			lr.add_child(UIKit.stencil("DONE", 13, rc.darkened(0.2)))
		elif i == at:
			var arrow := UIKit.stencil("▸", 16, TOX)
			arrow.custom_minimum_size = Vector2(16, 0)
			lr.add_child(arrow)
			var cl := UIKit.stencil(String(s.text), 16, BONE)
			cl.clip_text = true
			cl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			cl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lr.add_child(cl)
			lr.add_child(UIKit.stencil("%d / %d" % [_step_prog(tid, s), int(s.goal)], 15, rc))
		else:
			var lock := UIKit.stencil("○", 15, FAINT)
			lock.custom_minimum_size = Vector2(16, 0)
			lr.add_child(lock)
			lr.add_child(Redact.new(String(s.text)))
			var where := String(s.get("at", ""))
			lr.add_child(UIKit.stencil("SOMEWHERE OUT THERE" if where == "" else _place_name(where, true), 13, FAINT))
	_link_detail()

# A painted tick for a walked step.
class Tick extends Control:
	var col := Color.WHITE
	func _init(c := Color.WHITE) -> void:
		col = c
		custom_minimum_size = Vector2(16, 14)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var c := size * 0.5
		draw_polyline(PackedVector2Array([c + Vector2(-6, 0), c + Vector2(-2, 4), c + Vector2(6, -5)]), col, 2.5)

# A walked step: the line is scored out.
class Strike extends Label:
	func _draw() -> void:
		var f := get_theme_font("font")
		var w := minf(size.x, f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, get_theme_font_size("font_size")).x)
		var y := size.y * 0.56
		draw_line(Vector2(0, y), Vector2(w + 2.0, y), Color(0.62, 0.59, 0.52, 0.9), 1.5)

# A step still ahead: the sentence blacked out word by word, so the length of the
# road shows without the spoilers.
class Redact extends Control:
	var words := PackedInt32Array()
	func _init(text := "") -> void:
		for w in text.split(" ", false):
			words.append(w.length())
		custom_minimum_size = Vector2(60, 13)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var x := 0.0
		for n in words:
			var w := float(n) * 7.0 + 3.0
			if x + w > size.x:
				break
			draw_rect(Rect2(x, 1.0, w, size.y - 2.0), Color(0.02, 0.02, 0.016, 0.82))
			draw_rect(Rect2(x, 1.0, w, 1.0), Color(1, 1, 1, 0.05))
			draw_rect(Rect2(x, size.y - 2.0, w, 1.0), Color(0.36, 0.35, 0.31, 0.35))
			x += w + 6.0

# ---------------- inventory ----------------
const CATS := [["WEAPONS", ["weapon"]], ["MELEE", ["melee"]], ["ARMOR & PACKS", ["armor"]], ["AMMO", ["ammo"]],
	["MEDS & CURES", ["med", "cure"]], ["FOOD & DRINK", ["food", "drink"]], ["THROWABLES", ["throwable"]],
	["TOOLS & MATERIALS", ["tool", "material"]], ["VALUABLES & NOTES", ["valuable", "note"]]]

func _inventory() -> void:
	var left := _scroll(body, 500)
	for cat in CATS:
		var items := GameData.inventory.filter(func(e): return ItemDB.item_type(e.id) in cat[1])
		if items.is_empty():
			continue
		_header(left, cat[0])
		for e in items:
			var entry: Dictionary = e
			var b := _entry_row(left, entry, func():
				sel = entry
				_rebuild())
			b.focus_entered.connect(_preview.bind(entry, b))
			if sel == entry:
				_first_focus = b
				_mark_row(b)
	if GameData.inventory.is_empty():
		_label(left, "Empty. Go scavenge.", 16, DIM)
	_detail = _pane(body, 660)
	_detail_fill = _inv_detail
	_inv_detail()

func _inv_detail() -> void:
	var right := _refill_detail()
	if sel.is_empty() or not GameData.inventory.has(sel):
		_empty_sheet(right, "NOTHING SELECTED", "Pick an item to inspect it." if not GameData.inventory.is_empty() else "Your pack is empty. Scavenge the ruins, loot the dead.")
		_equip_summary(right)
		return
	_spec_sheet(right, sel, true)
	var t := ItemDB.item_type(sel.id)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	right.add_child(_slab_row(row))
	var e2 := sel
	match t:
		"weapon":
			_action(row, "EQUIP PRIMARY", func(): GameData.equip(int(e2.uid), "primary"); _rebuild())
			_action(row, "EQUIP SECONDARY", func(): GameData.equip(int(e2.uid), "secondary"); _rebuild())
		"melee", "armor":
			if GameData.is_equipped(int(e2.uid)):
				_action(row, "UNEQUIP", func():
					for s in GameData.equipped:
						if int(GameData.equipped[s]) == int(e2.uid):
							GameData.unequip(s)
					_rebuild())
			else:
				_action(row, "EQUIP", func(): GameData.equip(int(e2.uid)); _rebuild())
		"food", "drink", "med", "cure":
			_action(row, "USE", func():
				var id: String = e2.id
				if float(ItemDB.get_def(id).get("use_time", 0.0)) > 0.0:
					close()
					hud.player.request_use(id)
				else:
					GameData.use_item(id)
					if not GameData.inventory.has(e2):
						sel = {}
					_rebuild())
		"throwable":
			_action(row, "SET AS THROWABLE", func(): GameData.throwable = e2.id; GameData.touch(); _rebuild())
		"tool":
			if e2.id == "campfire_kit":
				_action(row, "BUILD CAMPFIRE", func(): close(); hud.player.place_campfire())
		"note":
			_action(row, "READ", func(): close(); GameData.banner(ItemDB.get_def(e2.id).name, ItemDB.get_def(e2.id).desc, Color(0.9, 0.85, 0.7)))
	if t != "note":
		_action(row, "DROP" if int(e2.get("count", 1)) <= 1 else "DROP ALL", func(): _drop(e2); sel = {}; _rebuild(), Color(1.0, 0.5, 0.38))
	right.add_child(UIKit.rule())
	_equip_summary(right)
	_link_detail()

# The detail lockup: framed icon on a rarity glow, sprayed name, tags, gauges, notes.
func _spec_sheet(parent: Node, e: Dictionary, compare: bool) -> void:
	var rc := _entry_color(e)
	var t := ItemDB.item_type(e.id)
	var def := ItemDB.get_def(e.id)
	var lock := HBoxContainer.new()
	lock.add_theme_constant_override("separation", 16)
	parent.add_child(lock)
	# weapons show the gun itself (the baked render, filtered, in a wide frame); everything
	# else its sprite, Scale2x-doubled to 128 px inside the frame
	var wide := IconArt.is_render(String(e.id))
	var frame := UIKit.icon_frame(ItemDB.hero(String(e.id)), 132.0 if wide else 144.0, rc, 300.0 if wide else 0.0, wide)
	lock.add_child(frame)
	UIFX.pop_in(frame, 0.02, 0.18)
	var tcol := VBoxContainer.new()
	tcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tcol.add_theme_constant_override("separation", 4)
	lock.add_child(tcol)
	_heading(tcol, ItemDB.display_name(e).to_upper(), 30, rc)
	var tg := _tags(tcol)
	tg.add_child(UIKit.tag(String(def.get("name", t)).to_upper() if ItemDB.is_unique(e.id) else t.to_upper(), BONE))
	if ItemDB.is_unique(e.id):
		tg.add_child(UIKit.tag(String(ItemDB.RARITY_NAMES[int(e.get("rarity", 0))]).to_upper(), rc))
		tg.add_child(UIKit.tag("LV %d" % int(e.get("level", 1)), BONE))
	for s in GameData.equipped:
		if int(e.get("uid", 0)) != 0 and int(GameData.equipped[s]) == int(e.uid):
			tg.add_child(UIKit.tag("EQUIPPED · %s" % String(s).to_upper(), Color(0.06, 0.08, 0.03), Color(4.2, 6.6, 2.0)))
	if int(e.get("count", 1)) > 1:
		tg.add_child(UIKit.tag("×%d" % int(e.count), BONE))
	tg.add_child(UIKit.tag("%.2f KG" % ItemDB.weight_of(e), DIM))
	tg.add_child(UIKit.tag("%d ✦" % ItemDB.value_of(e), Color(0.78, 1.0, 0.5)))
	var desc := String(def.get("desc", ""))
	if desc != "":
		_label(tcol, desc, 15, Color(0.82, 0.78, 0.68))
	var cs := _consume_stats(e)
	if cs != "":
		_label(tcol, cs, 15, Color(0.74, 0.95, 0.55))
	# gauges
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 0)
	if t == "weapon":
		var a := ItemDB.weapon_stats(e)
		var o := {}
		var cur := GameData.active_weapon()
		if compare and not cur.is_empty() and int(cur.uid) != int(e.uid):
			o = ItemDB.weapon_stats(cur)
		var g := func(s: Dictionary) -> Array:
			return [float(s.dmg) * int(s.pellets) / 160.0, float(s.rpm) / 900.0, float(s.mag) / 40.0,
				1.0 - (float(s.rv) + float(s.rh) * 0.5) / 7.0, 1.0 - (float(s.ads_time) - 0.1) / 0.35, sqrt(float(s.r1) / 250.0)]
		var va: Array = g.call(a)
		var vo: Array = g.call(o) if not o.is_empty() else va
		var pel := (" ×%d" % int(a.pellets)) if int(a.pellets) > 1 else ""
		var texts := ["%.0f%s" % [float(a.dmg), pel], "%d RPM" % int(a.rpm), "%d  %s" % [int(a.mag), String(ItemDB.get_def(a.ammo).get("name", "")).to_upper()],
			"%.1f KICK" % (float(a.rv) + float(a.rh) * 0.5), "%.2fs AIM" % float(a.ads_time), "%d m" % int(a.r1)]
		var names := ["DAMAGE", "FIRE RATE", "MAGAZINE", "STABILITY", "HANDLING", "RANGE"]
		for i in names.size():
			_stat(grid, names[i], clampf(va[i], 0.03, 1.0), texts[i], clampf(va[i], 0.0, 1.0) - clampf(vo[i], 0.0, 1.0))
		parent.add_child(grid)
		var extra := "%s   ·   RELOAD %.1fs   ·   NOISE %dm%s" % [String(a.mode).to_upper(), float(a.reload), int(a.noise), "  (SUPPRESSED)" if a.get("suppressed", false) else ""]
		if not o.is_empty():
			extra += "      VS %s:  GREEN GAIN / RED LOSS" % ItemDB.display_name(cur).to_upper()
		_cap(parent, extra, 13, DIM)
	elif t == "melee":
		var m := ItemDB.melee_stats(e)
		_stat(grid, "DAMAGE", clampf(float(m.dmg) / 120.0, 0.03, 1.0), "%.0f" % float(m.dmg))
		_stat(grid, "SPEED", clampf(1.0 - float(m.time) / 1.3, 0.03, 1.0), "%.2fs SWING" % float(m.time))
		_stat(grid, "CLEAVE", clampf(float(m.cleave) / 4.0, 0.03, 1.0), "HITS %d" % int(m.cleave))
		_stat(grid, "STEALTH", clampf(float(m.stealth) / 4.0, 0.03, 1.0), "×%.1f" % float(m.stealth))
		parent.add_child(grid)
	elif t == "armor":
		var ar := ItemDB.armor_stats(e)
		if float(ar.get("carry", 0.0)) > 0.0:
			_stat(grid, "CARRY", clampf(float(ar.carry) / 30.0, 0.03, 1.0), "+%.0f KG" % float(ar.carry))
		else:
			_stat(grid, "ARMOR", clampf(float(ar.armor) / 40.0, 0.03, 1.0), "%.0f" % float(ar.armor))
			_stat(grid, "WARMTH", clampf(float(ar.warmth) / 30.0, 0.03, 1.0), "+%.0f" % float(ar.warmth), 0.0, AMBER)
		parent.add_child(grid)
		if ar.get("gas", false):
			_label(parent, "Filters toxic gas.", 14, TOX)
		if ar.get("sun", false):
			_label(parent, "Shields a vampire from the sun.", 14, AMBER)
	else:
		grid.queue_free()
	# perks
	for p in e.get("perks", []):
		if ItemDB.PERKS.has(p):
			_label(parent, "▸ %s — %s" % [String(ItemDB.PERKS[p].prefix).to_upper(), ItemDB.PERKS[p].desc], 15, Color(0.78, 1.0, 0.55))
		else:
			for k in ItemDB.LEGENDARY:
				if ItemDB.LEGENDARY[k].perk == p:
					_label(parent, "★ %s" % ItemDB.LEGENDARY[k].desc, 15, Color(1.0, 0.72, 0.25))
					break

# One-line effect summary for consumables ("" for everything else).
func _consume_stats(e: Dictionary) -> String:
	var def := ItemDB.get_def(e.id)
	var t: String = def.get("type", "")
	if not t in ["food", "drink", "med", "cure"]:
		return ""
	var parts: Array = []
	if float(def.get("hunger", 0.0)) != 0.0:
		parts.append("Hunger %s%d" % ["+" if float(def.hunger) > 0 else "", int(absf(float(def.hunger)))])
	if float(def.get("thirst", 0.0)) != 0.0:
		parts.append("Thirst %s%d" % ["+" if float(def.thirst) > 0 else "", int(absf(float(def.thirst)))])
	if float(def.get("hp", 0.0)) > 0.0:
		parts.append("Health +%d" % int(float(def.hp)))
	if float(def.get("warm", 0.0)) > 0.0:
		parts.append("Warmth +%d" % int(float(def.warm)))
	if float(def.get("blood", 0.0)) > 0.0:
		parts.append("Blood +%d" % int(float(def.blood)))
	if float(def.get("rads", 0.0)) > 0.0:
		parts.append("Rads +%d" % int(float(def.rads)))
	if float(def.get("poison", 0.0)) > 0.0:
		parts.append("%d%% food poisoning risk" % int(float(def.poison) * 100.0))
	if float(def.get("use_time", 0.0)) > 0.0:
		parts.append("takes %.1fs" % float(def.use_time))
	return "   ·   ".join(parts)

# The loadout: six slot cards plus the derived protection line.
func _equip_summary(parent: Node) -> void:
	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 22)
	parent.add_child(hrow)
	hrow.add_child(UIKit.section("LOADOUT"))
	var d := GameData.derived()
	for pr in [["ARMOR", "%.0f  (%.0f%% DR)" % [float(d.armor), float(d.dr) * 100.0]], ["WARMTH", "+%.0f" % float(d.warmth)], ["CARRY", "%.0f KG" % float(d.carry)]]:
		var hb2 := HBoxContainer.new()
		hb2.add_theme_constant_override("separation", 7)
		hb2.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hrow.add_child(hb2)
		_cap(hb2, pr[0], 13, FAINT)
		_cap(hb2, pr[1], 15, BONE)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	parent.add_child(grid)
	for s in ["primary", "secondary", "melee", "head", "body", "back"]:
		var e := GameData.weapon(s)
		var card := UIKit.well(10.0, 4.0)
		card.custom_minimum_size = Vector2(204, 46)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(card)
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 8)
		card.add_child(hb)
		if not e.is_empty():
			var ic := TextureRect.new()
			ic.texture = ItemDB.icon(e)
			ic.custom_minimum_size = Vector2(64, 30) if IconArt.is_render(String(e.id)) else Vector2(36, 36)
			ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			hb.add_child(ic)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", -4)
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(vb)
		_cap(vb, s.to_upper() + ("   LV %d" % int(e.get("level", 1)) if not e.is_empty() else ""), 13, FAINT)
		var nm := UIKit.stencil(ItemDB.display_name(e) if not e.is_empty() else "— EMPTY —", 16, _entry_color(e) if not e.is_empty() else FAINT)
		nm.clip_text = true
		nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		vb.add_child(nm)

func _drop(e: Dictionary) -> void:
	var p := hud.player
	var removed := {}
	if ItemDB.is_unique(e.id):
		removed = GameData.remove_uid(int(e.uid))
	else:
		removed = {"id": e.id, "count": int(e.count)}
		GameData.remove_item(e.id, int(e.count))
	if removed.is_empty():
		return
	var lp := LootPickup.new()
	lp.entry = removed
	p.world.add_child(lp)
	lp.global_position = p.global_position + (-p.global_transform.basis.z) * 1.2 + Vector3(0, 1.0, 0)
	lp.linear_velocity = -p.global_transform.basis.z * 2.0

# ---------------- skills ----------------
const SKILL_ICONS := {"steady_hands": "ar", "quick_draw": "pistol", "deadeye": "sniper", "deep_pockets": "ammo_556",
	"adrenaline": "antiviral", "bullet_ballet": "smg", "iron_gut": "beans", "thick_skin": "riot_armor",
	"second_wind": "bandage", "cardio": "soda", "antibodies": "antibiotics", "last_stand": "medkit",
	"pack_mule": "military_pack", "light_step": "noisemaker", "lucky_find": "gold_ring", "grease_monkey": "fuel_can",
	"camp_chef": "stew", "silent_killer": "knife", "pack_hunter": "raw_meat", "thick_hide": "leather",
	"blood_thirst": "blood_pack", "night_walker": "sanguine_serum", "hollow_heart": "rad_flush", "grave_strength": "sledge"}

func _skills() -> void:
	var with_curse := GameData.curse != ""
	for tree in ["gunslinger", "survivor", "scavenger", "curse"]:
		if tree == "curse" and not with_curse:
			continue
		var w := 262.0 if with_curse else 350.0
		var tray := UIKit.well(12.0, 10.0)
		tray.custom_minimum_size = Vector2(w + 24.0, 0)
		tray.size_flags_vertical = Control.SIZE_EXPAND_FILL
		tray.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body.add_child(tray)
		var sc := ScrollContainer.new()
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.follow_focus = true
		tray.add_child(sc)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 4)
		sc.add_child(col)
		var td: Dictionary = Skills.TREES[tree]
		var tc: Color = td.color
		_heading(col, String(td.name).to_upper(), 24, tc.lightened(0.15))
		_label(col, td.desc, 13, DIM)
		col.add_child(UIKit.rule())
		for sid in Skills.in_tree(tree):
			var sd: Dictionary = Skills.SKILLS[sid]
			if tree == "curse" and sd.get("curse", "") != GameData.curse:
				continue
			var rank := GameData.skill_rank(sid)
			var s2: String = sid
			var can := GameData.can_learn(sid)
			var b := _button(col, sd.name, func():
				if GameData.learn(s2):
					SFX.play("skill", -6.0)
					_rebuild(), tc.lightened(0.3) if rank > 0 else BONE, 0.0, "", DIM, 50.0)
			b.disabled = not can
			b.tooltip_text = sd.desc
			_stripe(b, tc if rank > 0 else Color(0.3, 0.3, 0.27, 0.8))
			# the skill's picture, out of the item art
			var ic := TextureRect.new()
			ic.texture = ItemDB.icon(String(SKILL_ICONS.get(sid, "crate")))
			ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			ic.anchor_top = 0.5
			ic.anchor_bottom = 0.5
			ic.offset_left = 11
			ic.offset_right = 45
			ic.offset_top = -14
			ic.offset_bottom = 14
			ic.modulate = Color(1, 1, 1, 1.0 if (can or rank > 0) else 0.45)
			ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(ic)
			# a rank you can buy right now says so, and its socket glows
			if can:
				var plus := UIKit.stencil("+1", 16, TOX)
				plus.anchor_left = 1.0
				plus.anchor_right = 1.0
				plus.anchor_top = 0.5
				plus.anchor_bottom = 0.5
				plus.offset_left = -int(sd.max) * 15.0 - 46.0
				plus.offset_right = -int(sd.max) * 15.0 - 16.0
				plus.offset_top = -11
				plus.offset_bottom = 11
				plus.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				b.add_child(plus)
			var pips := UIKit.Pips.new(rank, int(sd.max), tc.lightened(0.2), 11.0)
			pips.avail = can
			pips.anchor_left = 1.0
			pips.anchor_right = 1.0
			pips.anchor_top = 0.5
			pips.anchor_bottom = 0.5
			pips.offset_left = -int(sd.max) * 15.0 - 10.0
			pips.offset_right = -10.0
			pips.offset_top = -7.0
			pips.offset_bottom = 7.0
			b.add_child(pips)
			var dl := _label(col, sd.desc, 13, Color(0.7, 0.67, 0.6) if (can or rank > 0) else FAINT)
			dl.add_theme_constant_override("line_spacing", -2)

# ---------------- survivor ----------------
func _survivor() -> void:
	var left := _pane(body, 600)
	var bg: Dictionary = GameData.BACKGROUNDS.get(GameData.background, {})
	# the intake mugshot next to the name: the same figure the creator built
	var idrow := HBoxContainer.new()
	idrow.add_theme_constant_override("separation", 16)
	left.add_child(idrow)
	idrow.add_child(_mugshot(Vector2(148, 168)))
	var idc := VBoxContainer.new()
	idc.add_theme_constant_override("separation", 6)
	idc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	idrow.add_child(idc)
	_heading(idc, GameData.char_name.to_upper(), 32, BONE)
	var tg := _tags(idc)
	tg.add_child(UIKit.tag(String(bg.get("name", "Survivor")).to_upper(), BONE))
	tg.add_child(UIKit.tag("LEVEL %d" % GameData.level, Color(0.06, 0.08, 0.03), Color(4.2, 6.6, 2.0)))
	tg.add_child(UIKit.tag("DAY %d" % GameData.day(), BONE))
	_label(idc, bg.get("desc", ""), 15, DIM)
	var xrow := HBoxContainer.new()
	xrow.add_theme_constant_override("separation", 10)
	idc.add_child(xrow)
	_cap(xrow, "XP", 14, FAINT)
	var xb := ProgressBar.new()
	xb.show_percentage = false
	xb.max_value = maxf(1.0, GameData.xp_needed())
	xb.value = GameData.xp
	xb.custom_minimum_size = Vector2(250, 16)
	xb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	xrow.add_child(xb)
	_cap(xrow, "%d / %d" % [GameData.xp, GameData.xp_needed()], 14, BONE)
	var d := GameData.derived()
	_header(left, "VITALS & HANDLING")
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 2)
	left.add_child(grid)
	for pr in [["HEALTH", "%d / %d" % [int(GameData.hp), int(GameData.hp_max())]], ["ARMOR", "%.0f%%" % (float(d.dr) * 100.0)],
			["MOVE SPEED", "%.1f m/s" % float(d.move_speed)], ["RECOIL", "×%.2f" % float(d.recoil_mul)],
			["HANDLING", "×%.2f" % float(d.handling_mul)], ["HEADSHOTS", "×%.2f" % float(d.head_mul)],
			["NOISE", "×%.2f" % float(d.noise_mul)], ["CARRY", "%.1f / %.0f kg" % [float(d.weight), float(d.carry)]],
			["WARMTH", "+%.0f" % float(d.warmth)], ["LOOT LUCK", "+%.0f%%" % (float(d.luck) * 100.0)]]:
		_cap(grid, pr[0], 13, FAINT).custom_minimum_size = Vector2(110, 0)
		_cap(grid, pr[1], 16, BONE).custom_minimum_size = Vector2(150, 0)
	_header(left, "CONDITIONS")
	var bt := GameData.body_temp
	_label(left, "Body temperature %.1f°C" % bt, 15, Color(0.55, 0.8, 1.0) if bt < 35.5 else (Color(1.0, 0.6, 0.3) if bt > 38.5 else BONE))
	if GameData.poison > 0.0:
		_label(left, "Food poisoning (%d%%)" % int(GameData.poison), 15, Color(0.7, 0.95, 0.35))
	if GameData.curse != "":
		_label(left, "%s — %s" % [GameData.CURSE_NAMES[GameData.curse], "TURNED (%s form)" % GameData.form if GameData.turned else "%d%% to turning" % int(GameData.curse_progress)], 15, Color(0.95, 0.4, 0.5))
	if GameData.rads > 0.0:
		_label(left, "Radiation %d" % int(GameData.rads), 15, Color(0.6, 1.0, 0.55))
	_header(left, "RECORD")
	var rg := GridContainer.new()
	rg.columns = 4
	rg.add_theme_constant_override("h_separation", 18)
	rg.add_theme_constant_override("v_separation", 2)
	left.add_child(rg)
	for pr in [["KILLS", str(int(GameData.stats.get("kills", 0)))], ["UNDEAD", str(int(GameData.stats.get("undead", 0)))],
			["HEADSHOTS", str(int(GameData.stats.get("headshots", 0)))], ["LOOTED", str(int(GameData.stats.get("looted", 0)))],
			["DAYS ALIVE", str(maxi(0, GameData.day() - int(GameData.stats.get("start_day", GameData.day()))))]]:
		_cap(rg, pr[0], 13, FAINT).custom_minimum_size = Vector2(110, 0)
		_cap(rg, pr[1], 16, BONE).custom_minimum_size = Vector2(150, 0)
	# the fallen, one stamped dog tag each, newest first
	var right := _scroll(body, 520)
	_header(right, "MEMORIAL WALL")
	var mem: Array = GameData.world.get("memorial", [])
	if mem.is_empty():
		_empty_sheet(right, "NO NAMES YET", "No one has died here. Yet.")
	var wall := GridContainer.new()
	wall.columns = 2
	wall.add_theme_constant_override("h_separation", 12)
	wall.add_theme_constant_override("v_separation", 12)
	right.add_child(wall)
	for i in range(mem.size() - 1, -1, -1):
		var m: Dictionary = mem[i]
		var dt := DogTag.new()
		dt.seed = i
		dt.lines = [String(m.get("name", "?")).to_upper(),
			"%s  ·  LV %d" % [String(GameData.BACKGROUNDS.get(m.get("background", ""), {}).get("name", "")).to_upper(), int(m.get("level", 1))],
			"%d DAYS  ·  %d KILLS" % [int(m.get("days", 0)), int(m.get("kills", 0))],
			("ROSE AS " + String(GameData.CURSE_NAMES.get(m.get("curse", ""), "")).to_upper()) if String(m.get("curse", "")) != "" else ("† " + String(m.get("cause", "?")).to_upper())]
		dt.custom_minimum_size = Vector2(236, 118)
		wall.add_child(dt)
	# what this world has cost so far
	_header(right, "HAVEN LEDGER")
	var days := 0
	var kills := 0
	var best_d := 0
	var best_k := 0
	for m in mem:
		days += int(m.get("days", 0))
		kills += int(m.get("kills", 0))
		best_d = maxi(best_d, int(m.get("days", 0)))
		best_k = maxi(best_k, int(m.get("kills", 0)))
	var lg := GridContainer.new()
	lg.columns = 2
	lg.add_theme_constant_override("h_separation", 18)
	lg.add_theme_constant_override("v_separation", 4)
	right.add_child(lg)
	for pr in [["WORLD DAY", str(GameData.day())], ["SURVIVORS LOST", str(mem.size())], ["DAYS LIVED, ALL OF THEM", str(days)],
			["THE DEAD THEY TOOK WITH THEM", str(kills)], ["LONGEST RUN", "%d DAYS" % best_d], ["MOST KILLS", str(best_k)]]:
		_cap(lg, pr[0], 14, FAINT).custom_minimum_size = Vector2(250, 0)
		_cap(lg, pr[1], 17, BONE)

# A small booking photo of the survivor: the creator's figure in its own little
# viewport, three-quarter on, lit like the intake board (only drawn while shown).
func _mugshot(sz: Vector2) -> Control:
	var frame := UIKit.well(4.0, 4.0)
	frame.custom_minimum_size = sz
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var vc := SubViewportContainer.new()
	vc.stretch = true
	vc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(vc)
	var vp := SubViewport.new()
	vp.size = Vector2i(int(sz.x - 8), int(sz.y - 8))
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	vc.add_child(vp)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.075, 0.072, 0.062)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.52, 0.52, 0.5)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	vp.add_child(we)
	for l in [[Vector3(-32, 38, 0), Color(1.0, 0.94, 0.86), 1.5], [Vector3(-9, 158, 0), Color(0.62, 0.78, 1.0), 1.9]]:
		var dl := DirectionalLight3D.new()
		dl.rotation_degrees = l[0]
		dl.light_color = l[1]
		dl.light_energy = l[2]
		vp.add_child(dl)
	var cam := Camera3D.new()
	cam.fov = 30.0
	vp.add_child(cam)
	cam.look_at_from_position(Vector3(0.0, 1.5, 1.95), Vector3(0.0, 1.45, 0.0), Vector3.UP)
	var fig := Node3D.new()
	fig.rotation.y = -0.45
	vp.add_child(fig)
	var lk := {"skin": 0, "hair": 0, "head": 0, "build": 0}
	if typeof(GameData.look) == TYPE_DICTIONARY:
		lk.merge(GameData.look, true)
	CharacterCreator.build_figure(fig, lk, GameData.background, "human")
	# booking-board height lines over the photo
	var lines := UIKit.Brackets.new()
	lines.col = Color(0.95, 0.85, 0.6, 0.5)
	lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(lines)
	return frame

# ---------------- bounties ----------------
func _bounties() -> void:
	var col := _pane(body, 1180)
	_label(col, "Bounties are repeatable side jobs: do them anywhere, claim the pay at Haven's board, and new ones go up. The roads in your Journal are the long way through.", 15, DIM)
	_bounties_into(col)

# Bounties are paper notices taped to the steel: typed in ink, a red reward stamp, a
# segmented progress strip, the reward pictured, and a rubber stamp once complete.
const INK := Color(0.16, 0.11, 0.07)
const INK_RED := Color(0.62, 0.1, 0.06)
static var _sb_paper: StyleBoxTexture
func _paper_box() -> StyleBoxTexture:
	if _sb_paper == null:
		_sb_paper = StyleBoxTexture.new()
		_sb_paper.texture = UIArt.paper_texture()
		_sb_paper.set_texture_margin_all(14)
		_sb_paper.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
		_sb_paper.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
		_sb_paper.content_margin_left = 20
		_sb_paper.content_margin_right = 18
		_sb_paper.content_margin_top = 22
		_sb_paper.content_margin_bottom = 16
	return _sb_paper

func _ink(text: String, size: int, col := INK, font: Font = null) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font if font != null else WastelandArt.font_body())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

# A rubber stamp: ink border and lettering, slightly turned.
func _stamp(text: String, col: Color, size: int, ang: float) -> PanelContainer:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col.r, col.g, col.b, 0.06)
	sb.border_color = Color(col.r, col.g, col.b, 0.85)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 1
	sb.content_margin_bottom = 2
	pc.add_theme_stylebox_override("panel", sb)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := _ink(text, size, Color(col.r, col.g, col.b, 0.9), WastelandArt.font_header())
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	pc.add_child(l)
	pc.rotation = ang
	pc.resized.connect(func(): pc.pivot_offset = pc.size * 0.5)
	return pc

func _notice(parent: Node, q: Dictionary, qd: Dictionary, i: int) -> void:
	var done: bool = q.done
	var hold := Control.new()
	hold.custom_minimum_size = Vector2(368, 300)
	hold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(hold)
	var paper := PanelContainer.new()
	paper.add_theme_stylebox_override("panel", _paper_box())
	paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	paper.offset_top = 8
	paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# every notice hangs a little crooked
	paper.rotation = deg_to_rad([-2.2, 1.6, -1.0, 2.6, -1.8][i % 5])
	paper.resized.connect(func(): paper.pivot_offset = paper.size * 0.5)
	hold.add_child(paper)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	paper.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	v.add_child(top)
	var kind := _ink("BOUNTY  ·  HAVEN BOARD", 13, Color(INK.r, INK.g, INK.b, 0.7), WastelandArt.font_header())
	kind.autowrap_mode = TextServer.AUTOWRAP_OFF
	kind.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(kind)
	top.add_child(_stamp("%d XP" % int(qd.xp), INK_RED, 15, deg_to_rad(-6.0)))
	var nm := _ink(String(qd.name).to_upper(), 27, INK, WastelandArt.font_display())
	v.add_child(nm)
	v.add_child(_ink(String(qd.desc), 16, Color(0.22, 0.16, 0.1)))
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sp)
	# progress: one segment per step (up to 20)
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 10)
	v.add_child(prow)
	var bar := UIKit.StatBar.new()
	bar.segs = clampi(int(qd.goal), 1, 20)
	bar.value = clampf(float(q.progress) / maxf(1.0, float(qd.goal)), 0.0, 1.0)
	bar.col = Color(0.3, 0.55, 0.12) if not done else Color(0.45, 0.8, 0.2)
	bar.custom_minimum_size = Vector2(0, 14)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prow.add_child(bar)
	var cnt := _ink("%d / %d" % [mini(int(q.progress), int(qd.goal)), int(qd.goal)], 17, INK, WastelandArt.font_header())
	cnt.autowrap_mode = TextServer.AUTOWRAP_OFF
	prow.add_child(cnt)
	# the reward, pictured
	var rrow := HBoxContainer.new()
	rrow.add_theme_constant_override("separation", 10)
	v.add_child(rrow)
	var rl := _ink("REWARD", 13, Color(INK.r, INK.g, INK.b, 0.7), WastelandArt.font_header())
	rl.autowrap_mode = TextServer.AUTOWRAP_OFF
	rl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rrow.add_child(rl)
	var rid := String(qd.get("reward", ""))
	var pic := String({"@weapon": "ar", "@weapon_rare": "dmr", "@weapon_epic": "lmg", "@melee": "machete", "@armor": "jacket"}.get(rid, rid))
	if pic != "":
		var ic := TextureRect.new()
		ic.texture = ItemDB.icon(String(pic))
		ic.custom_minimum_size = Vector2(76, 34) if IconArt.is_render(String(pic)) else Vector2(36, 36)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		rrow.add_child(ic)
	var what := "GEAR" if rid.begins_with("@") else String(ItemDB.get_def(rid).get("name", "")).to_upper()
	var rt := _ink("%s%s" % [("%d ✦   ·   " % int(qd.get("shards", 0))) if int(qd.get("shards", 0)) > 0 else "", what], 15, INK, WastelandArt.font_header())
	rt.autowrap_mode = TextServer.AUTOWRAP_OFF
	rt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rrow.add_child(rt)
	# masking tape holding it up
	var tape := TextureRect.new()
	tape.texture = UIArt.tape_texture()
	tape.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tape.stretch_mode = TextureRect.STRETCH_SCALE
	tape.size = Vector2(96, 26)
	tape.position = Vector2(368 * 0.5 - 48, -2)
	tape.pivot_offset = Vector2(48, 13)
	tape.rotation = deg_to_rad([3.0, -4.0, 2.0, -2.5, 4.0][i % 5])
	tape.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hold.add_child(tape)
	if done:
		var st := _stamp("COMPLETE  ·  CLAIM AT HAVEN", Color(0.2, 0.5, 0.08), 20, deg_to_rad(-12.0))
		hold.add_child(st)
		st.position = Vector2(46, 128)

func _bounties_into(col: Node) -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 22)
	grid.add_theme_constant_override("v_separation", 22)
	col.add_child(grid)
	var i := 0
	for q in GameData.world.get("quests", []):
		var qd := GameData.quest_def(q.id)
		if qd.is_empty():
			continue
		_notice(grid, q, qd, i)
		i += 1
	if i == 0:
		_empty_sheet(col, "NO BOUNTIES POSTED", "Check the board at Haven: new notices go up when old ones are claimed.")
	# the rest of the board: Haven's own scraps of paper, pinned up between the jobs
	var notes := HBoxContainer.new()
	notes.add_theme_constant_override("separation", 26)
	col.add_child(notes)
	for k in HAVEN_NOTES.size():
		var nt: Array = HAVEN_NOTES[k]
		var sc := PanelContainer.new()
		sc.add_theme_stylebox_override("panel", _paper_box())
		sc.custom_minimum_size = Vector2(350, 0)
		sc.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		sc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sc.rotation = deg_to_rad([2.4, -1.6, 1.2][k % 3])
		sc.resized.connect(func(): sc.pivot_offset = sc.size * 0.5)
		sc.self_modulate = Color(0.92, 0.9, 0.84)
		notes.add_child(sc)
		var nv := VBoxContainer.new()
		nv.add_theme_constant_override("separation", 4)
		sc.add_child(nv)
		var h := _ink(String(nt[0]), 19, INK_RED if k == 0 else INK, WastelandArt.font_display())
		nv.add_child(h)
		nv.add_child(_ink(String(nt[1]), 15, Color(0.24, 0.17, 0.1)))

const HAVEN_NOTES := [
	["HAVEN RULES", "1. No shooting inside the walls.\n2. Every third night they come. Be on the wall.\n3. What you leave in the stash outlives you."],
	["MAGS BUYS", "Weapon parts, scrap, rings, watches, records.\nFair prices. Mostly fair. Don't haggle."],
	["MISSING", "Rusty. Three legs, one ear, answers to \"food\".\nLast seen chasing a runner toward the freeway."],
]

# ---------------- stations ----------------
func _board() -> void:
	var col := _pane(body, 1180)
	var done := 0
	for q in GameData.world.get("quests", []):
		if q.done:
			done += 1
	_bounties_into(col)
	if done > 0:
		var row := HBoxContainer.new()
		col.add_child(_slab_row(row))
		_action(row, "CLAIM %d COMPLETED BOUNT%s" % [done, "Y" if done == 1 else "IES"], func():
			var n := GameData.claim_quests()
			GameData.banner("BOUNTIES CLAIMED", "%d reward%s collected. New bounties posted." % [n, "" if n == 1 else "s"], Color(0.55, 1.0, 0.6))
			_rebuild(), Color(0.72, 1.0, 0.5))
	else:
		_label(col, "Nothing to claim yet.", 15, FAINT)

# Mags' shelf, restocked each day. The first two rows are her STEP UPS: a gun and a piece of
# armor one notch above what this survivor is carrying, priced within a pay-out or two, so there
# is always something worth saving for that can actually be reached. The rest is the day's roll
# (dearer), the consumables, and ammunition by the pack at a price that makes shards matter.
func _roll_stock() -> void:
	if _stock_day == GameData.day() and not _stock.is_empty():
		# a step-up the survivor has since out-geared is swapped for one that is a step up again
		# (one that was bought is gone until tomorrow)
		for i in _stock.size():
			var old: Dictionary = _stock[i]
			if old.get("deal", false) and not GameData.is_upgrade(old):
				_stock[i] = _deal_gun() if ItemDB.item_type(String(old.id)) == "weapon" else _deal_armor()
		_stock_cure()
		return
	_stock_day = GameData.day()
	_stock.clear()
	var lvl := clampi(GameData.level, 1, 14)
	_stock.append(_deal_gun())
	_stock.append(_deal_armor())
	for i in 2:
		_stock.append(ItemDB.roll_weapon("", lvl, ItemDB.roll_rarity(lvl, 0.3)))
	_stock.append(ItemDB.roll_melee("", lvl, ItemDB.roll_rarity(lvl)))
	_stock.append(ItemDB.roll_armor("", lvl, ItemDB.roll_rarity(lvl)))
	_stock.append(ItemDB.roll_armor(["satchel", "hiking_pack", "military_pack"][mini(2, lvl / 4)], lvl, 1))
	for id in ["bandage", "medkit", "antibiotics", "clean_water", "beans", "frag", "molotov", "noisemaker", "fuel_can", "campfire_kit", "antiviral", "silverleaf_tincture", "sanguine_serum", "fishing_rod", "rad_flush"]:
		_stock.append({"id": id, "count": 1})
	for a in ItemDB.AMMO_PACK:
		_stock.append({"id": a, "count": int(ItemDB.AMMO_PACK[a][1])})
	_stock_cure()

# Step up 1: the survivor's own class of gun, a grade better and a level up.
func _deal_gun() -> Dictionary:
	var lvl := clampi(GameData.level, 1, 14)
	var cur := GameData.weapon("primary")
	var gun := ItemDB.roll_weapon(String(cur.get("id", "")), maxi(lvl, int(cur.get("level", 1))) + 1, clampi(int(cur.get("rarity", 0)) + 1, 1, 4))
	gun["deal"] = true
	return gun

# Step up 2: the next body armor up (or, with the best already on, a helmet).
func _deal_armor() -> Dictionary:
	var lvl := clampi(GameData.level, 1, 14)
	var arm := GameData._ladder_up(["jacket", "leather", "scrap_armor", "military_vest", "riot_armor"], "body", lvl)
	if not GameData.is_upgrade(arm):
		arm = GameData._ladder_up(["hood", "scrap_helmet", "military_helmet"], "head", lvl)
	arm["deal"] = true
	return arm

# A survivor who walks in carrying a curse finds its cure at the top of the shelf, and the first
# Antiviral Shot Mags ever hands over in this world is on the house.
func _stock_cure() -> void:
	var cid := GameData.cure_item()
	if cid == "" or cid == "lazarus":
		return
	var row := {}
	for s: Dictionary in _stock:
		if String(s.id) == cid:
			row = s
	if row.is_empty():
		row = {"id": cid, "count": 1}
	else:
		_stock.erase(row)
	if cid == "antiviral" and not GameData.world.get("mags_cure_given", false):
		row["free"] = true
	_stock.push_front(row)

func _price(e: Dictionary) -> int:
	return ItemDB.buy_price(e, GameData.level)

func _trader() -> void:
	_roll_stock()
	_focus_strip()
	var left_rows: Array = []
	var right_rows: Array = []
	var left := _scroll(body, 580)
	(left.get_parent().get_parent() as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header(left, "YOUR PACK  ·  SELL AT HALF VALUE")
	for e in GameData.inventory:
		var entry: Dictionary = e
		# (stackables carry uid 0, which an empty gear slot also holds: only real uids count)
		if ItemDB.item_type(entry.id) == "note" or _worn(entry):
			continue
		var cnt := int(entry.get("count", 1))
		var sell_n := cnt if ItemDB.item_type(entry.id) in ["ammo", "material"] else 1
		var gets := ItemDB.sell_price(entry, sell_n)
		var trophy: bool = ItemDB.get_def(String(entry.id)).get("trophy", false)
		var idx := left_rows.size()
		var live := GameData.is_live_ammo(String(entry.id))
		var asking := live and _bank_ask == String(entry.id)
		var sell := func():
			_side = "left"
			_side_i = idx
			_fresh = false
			if live and _bank_ask != String(entry.id):
				_bank_ask = String(entry.id)      # the rounds your own gun fires: say it twice
				SFX.play("ui", -8.0, 0.7)
				_rebuild()
				return
			_bank_ask = ""
			if ItemDB.is_unique(entry.id):
				GameData.remove_uid(int(entry.uid))
			else:
				GameData.remove_item(entry.id, sell_n)
			GameData.shards += gets
			Journey.event("sell", 1)      # one per sale (a whole stack of ammo or scrap is one piece)
			if trophy:
				Journey.event("sell_trophy", sell_n)
			SFX.play("pickup", -6.0, 0.8)
			GameData.touch()
			_rebuild()
		var tag := "%s+%d ✦%s" % ["TROPHY  " if trophy else "", gets, "" if sell_n == 1 else " ALL"]
		var sb := _entry_row(left, entry, sell, 0.0, "YOUR GUN'S AMMO: AGAIN TO SELL" if asking else tag, RED if asking else Color(0.78, 1.0, 0.5))
		sb.tooltip_text = ItemDB.describe(entry)
		var verb := "SELL  +%d ✦" % gets if sell_n == 1 else "SELL ALL  +%d ✦" % gets
		sb.focus_entered.connect(_strip_show.bind(entry, verb, true))
		sb.mouse_entered.connect(_strip_show.bind(entry, verb, true))
		left_rows.append(sb)
	var right := _scroll(body, 580)
	(right.get_parent().get_parent() as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header(right, "MAGS' STOCK  ·  RESTOCKS DAILY")
	# a body still lying out there: Mags' runner will bring its pack home, for a cut
	var gi := Journey.grave_info()
	if not gi.is_empty():
		var can_pay: bool = gi.fee_from_body or GameData.shards >= int(gi.fee)
		_cap(right, ("%s'S PACK LIES IN %s  ·  LV %d GROUND  ·  %d M OUT" % [String(gi.name).to_upper(), gi.zone_name, int(gi.zone_level), int(gi.dist)]), 13, Color(0.6, 1.0, 0.7))
		var grow := HBoxContainer.new()
		right.add_child(_slab_row(grow))
		var gtext := ("HAVE IT HAULED TO THE STASH  ·  MAGS KEEPS THE %d ✦ ON THE BODY" % int(gi.shards)) if gi.fee_from_body else ("HAVE IT HAULED TO THE STASH  ·  %d ✦" % int(gi.fee))
		var gb := _action(grow, gtext, func():
			if Journey.fetch_grave():
				_rebuild()
			else:
				GameData.game_message("Not enough Glowshards.", Color(0.37, 0.97, 0.28)), Color(0.6, 1.0, 0.7))
		if not can_pay and gb is SlabButton:
			(gb as SlabButton).set_dead(true)
	for e in _stock:
		var item: Dictionary = e
		var price := _price(item)
		var afford := GameData.shards >= price
		var ridx := right_rows.size()
		var deal: bool = item.get("deal", false)
		var free: bool = item.get("free", false)
		var buy := func():
			_side = "right"
			_side_i = ridx
			_fresh = false
			_bank_ask = ""
			if GameData.shards < price:
				GameData.game_message("Not enough Glowshards.", Color(0.37, 0.97, 0.28))
				return
			GameData.shards -= price
			_stock.erase(item)
			var got: Dictionary = item.duplicate(true)
			got.erase("deal")
			got.erase("free")
			if ItemDB.is_unique(String(got.id)):
				got["paid"] = price
			if free:
				GameData.world["mags_cure_given"] = true
				GameData.game_message("Mags: \"First one is on the house. The next one is not.\"", Color(0.6, 1.0, 0.62))
			if ItemDB.item_type(String(got.id)) == "weapon":
				GameData.give_gun(got)      # a gun off Mags' shelf comes with a pack of what it fires
			else:
				GameData.add_entry(got)
			if price > 0:
				Journey.event("spend", price)
			SFX.play("pickup", -4.0, 1.1)
			_rebuild()
		var ptag := "%d ✦" % price
		if free:
			ptag = "ON THE HOUSE"
		elif deal:
			ptag = "▲ STEP UP   %d ✦" % price
		var b := _entry_row(right, item, buy, 0.0, ptag, (Color(0.6, 1.0, 0.62) if (deal or free) else AMBER) if afford else Color(0.9, 0.35, 0.25))
		b.disabled = not afford
		if not afford:
			(b.get_meta("icon_slot") as CanvasItem).modulate = Color(0.78, 0.75, 0.7, 0.78)
		b.tooltip_text = ItemDB.describe(item)
		var bverb := "TAKE IT  ·  FREE" if free else "BUY  %d ✦" % price
		b.focus_entered.connect(_strip_show.bind(item, bverb, afford))
		b.mouse_entered.connect(_strip_show.bind(item, bverb, afford))
		right_rows.append(b)
	# open on the first thing the survivor can afford (a greyed-out gun is a poor place to start)
	if _fresh and _side == "right":
		for k in right_rows.size():
			if not (right_rows[k] as Button).disabled:
				_side_i = k
				break
	_pick_focus(left_rows, right_rows)

# Material chip on label-maker tape: icon, name, and have / need, green when there is
# enough and red when short (just the count when nothing is being asked of it).
func _cost_chip(parent: Node, icon_id: String, cap: String, have: int, need: int) -> void:
	var ok := need < 0 or have >= need
	var pc := PanelContainer.new()
	var sb: StyleBoxTexture = UITheme.sb_tag.duplicate()
	sb.modulate_color = Color(1, 1, 1) if need < 0 else (Color(0.85, 1.15, 0.75) if ok else Color(1.35, 0.78, 0.68))
	sb.content_margin_left = 6
	sb.content_margin_right = 10
	sb.content_margin_top = 3
	sb.content_margin_bottom = 4
	pc.add_theme_stylebox_override("panel", sb)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(pc)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 7)
	pc.add_child(hb)
	var ic := TextureRect.new()
	ic.texture = ItemDB.icon(icon_id)
	ic.custom_minimum_size = Vector2(24, 24)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(ic)
	var c := UIKit.stencil(cap, 14, DIM)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(c)
	var val := UIKit.stencil(("%d" % have) if need < 0 else ("%d / %d" % [have, need]), 17, BONE if need < 0 else (TOX if ok else RED.lightened(0.25)))
	val.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(val)

func _upgrade_cost(e: Dictionary) -> Dictionary:
	var lvl := int(e.get("level", 1))
	return {"scrap": 3 + lvl * 2, "weapon_parts": 1 + lvl / 3, "shards": 12 * lvl}

func _workbench() -> void:
	var lcol := _col(body, 520)
	var left := _scroll(lcol, 520)
	# under the gear list: the piece on the bench, big (fills what was an empty tray)
	_bench_card = _card(lcol, 520, false)
	_bench_card.custom_minimum_size = Vector2(0, 248)
	_header(left, "YOUR GEAR")
	for e in GameData.inventory:
		var entry: Dictionary = e
		if not ItemDB.is_unique(entry.id):
			continue
		var b := _entry_row(left, entry, func():
			sel = entry
			_rebuild())
		b.focus_entered.connect(_preview.bind(entry, b))
		if sel == entry:
			_first_focus = b
			_mark_row(b)
	_detail = _pane(body, 640)
	_detail_fill = _wb_detail
	_wb_detail()

var _bench_card: VBoxContainer = null
func _bench_show(has_sel: bool) -> void:
	if _bench_card == null or not is_instance_valid(_bench_card):
		return
	_clear(_bench_card)
	_header(_bench_card, "ON THE BENCH")
	if not has_sel:
		_label(_bench_card, "Nothing clamped in the vice.", 15, FAINT)
		return
	var id := String(sel.id)
	var wide := IconArt.is_render(id)
	var fr := UIKit.icon_frame(ItemDB.hero(id), 190.0, _entry_color(sel), 488.0, wide)
	fr.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_bench_card.add_child(fr)

func _wb_detail() -> void:
	var right := _refill_detail()
	var has_sel := not sel.is_empty() and GameData.inventory.has(sel) and ItemDB.is_unique(sel.id)
	_bench_show(has_sel)
	var cost := _upgrade_cost(sel) if has_sel else {}
	# the bench's stock: what you have, and against an upgrade what it needs (green / red)
	var mats := HFlowContainer.new()
	mats.add_theme_constant_override("h_separation", 10)
	mats.add_theme_constant_override("v_separation", 6)
	right.add_child(mats)
	_cost_chip(mats, "scrap", "SCRAP", GameData.count_item("scrap"), int(cost.get("scrap", -1)))
	_cost_chip(mats, "weapon_parts", "PARTS", GameData.count_item("weapon_parts"), int(cost.get("weapon_parts", -1)))
	_cost_chip(mats, "shards", "GLOWSHARDS", GameData.shards, int(cost.get("shards", -1)))
	right.add_child(UIKit.rule())
	if not has_sel:
		_empty_sheet(right, "BENCH IS CLEAR", "Pick a weapon, melee weapon or armor piece to upgrade its level or break it down for parts.")
		return
	_spec_sheet(right, sel, false)
	var cap := GameData.level + 2
	var lvl := int(sel.get("level", 1))
	var short: PackedStringArray = []
	if GameData.count_item("scrap") < int(cost.scrap):
		short.append("%d MORE SCRAP" % (int(cost.scrap) - GameData.count_item("scrap")))
	if GameData.count_item("weapon_parts") < int(cost.weapon_parts):
		var np := int(cost.weapon_parts) - GameData.count_item("weapon_parts")
		short.append("%d MORE PART%s" % [np, "" if np == 1 else "S"])
	if GameData.shards < int(cost.shards):
		short.append("%d MORE ✦" % (int(cost.shards) - GameData.shards))
	var can := lvl < cap and short.is_empty()
	var e2 := sel
	# what the next level buys, on the same gauges: current fill plus the gain in green
	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 14)
	right.add_child(hrow)
	hrow.add_child(UIKit.section("UPGRADE  ·  LV %d  →  %d" % [lvl, lvl + 1]))
	var nxt := sel.duplicate()
	nxt["level"] = lvl + 1
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 0)
	right.add_child(grid)
	match ItemDB.item_type(sel.id):
		"weapon":
			var a: Dictionary = ItemDB.weapon_stats(sel)
			var b: Dictionary = ItemDB.weapon_stats(nxt)
			var ka := float(a.dmg) * int(a.pellets) / 160.0
			var kb := float(b.dmg) * int(b.pellets) / 160.0
			_stat(grid, "DAMAGE", clampf(kb, 0.03, 1.0), "%.0f  →  %.0f" % [float(a.dmg), float(b.dmg)], clampf(kb, 0.0, 1.0) - clampf(ka, 0.0, 1.0))
		"melee":
			var ma: Dictionary = ItemDB.melee_stats(sel)
			var mb: Dictionary = ItemDB.melee_stats(nxt)
			_stat(grid, "DAMAGE", clampf(float(mb.dmg) / 120.0, 0.03, 1.0), "%.0f  →  %.0f" % [float(ma.dmg), float(mb.dmg)], clampf(float(mb.dmg) / 120.0, 0.0, 1.0) - clampf(float(ma.dmg) / 120.0, 0.0, 1.0))
		"armor":
			var aa: Dictionary = ItemDB.armor_stats(sel)
			var ab: Dictionary = ItemDB.armor_stats(nxt)
			if float(aa.get("carry", 0.0)) > 0.0 and float(aa.get("armor", 0.0)) <= 0.0:
				_stat(grid, "CARRY", clampf(float(ab.carry) / 30.0, 0.03, 1.0), "+%.0f  →  +%.0f KG" % [float(aa.carry), float(ab.carry)], clampf(float(ab.carry) / 30.0, 0.0, 1.0) - clampf(float(aa.carry) / 30.0, 0.0, 1.0))
			else:
				_stat(grid, "ARMOR", clampf(float(ab.armor) / 40.0, 0.03, 1.0), "%.1f  →  %.1f" % [float(aa.armor), float(ab.armor)], clampf(float(ab.armor) / 40.0, 0.0, 1.0) - clampf(float(aa.armor) / 40.0, 0.0, 1.0))
	# why the slab is dead, in words
	if lvl >= cap:
		_cap(right, "MAXED FOR NOW  ·  UPGRADES GO UP TO YOUR LEVEL + 2 (LV %d)" % cap, 14, AMBER)
	elif not short.is_empty():
		_cap(right, "NEED  " + "  ·  ".join(short), 14, RED.lightened(0.2))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	right.add_child(_slab_row(row))
	var up := _action(row, "UPGRADE TO LV %d" % (lvl + 1), func():
		GameData.remove_item("scrap", int(cost.scrap))
		GameData.remove_item("weapon_parts", int(cost.weapon_parts))
		GameData.shards -= int(cost.shards)
		e2["level"] = int(e2.level) + 1
		Journey.event("upgrade")
		GameData.add_xp(30)
		SFX.play("skill", -4.0)
		GameData.touch()
		GameData.inventory_changed.emit()
		_rebuild(), Color(0.72, 1.0, 0.5))
	(up as SlabButton).set_dead(not can)
	if not GameData.is_equipped(int(sel.uid)):
		_action(row, "DISMANTLE  ·  +%d SCRAP, +%d PARTS" % [3 + int(sel.get("rarity", 0)) * 2, 1 + int(sel.get("rarity", 0))], func():
			var r := int(e2.get("rarity", 0))
			GameData.remove_uid(int(e2.uid))
			GameData.add_item("scrap", 3 + r * 2)
			GameData.add_item("weapon_parts", 1 + r)
			sel = {}
			SFX.play("equip", -4.0, 0.7)
			_rebuild(), Color(1.0, 0.5, 0.38))
	right.add_child(UIKit.rule())
	_equip_summary(right)
	_link_detail()

func _cooking() -> void:
	_focus_strip()
	var col := _scroll(body, 1160)
	(col.get_parent().get_parent() as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(col, "Cook over the fire. Cooked food is safe and stronger; warm drinks fight the cold.", 15, DIM)
	_header(col, "RECIPES")
	for r in RECIPES:
		var rec: Dictionary = r
		var have := true
		var parts := []
		for id in rec.inp:
			var need := int(rec.inp[id])
			var got := GameData.count_item(id)
			parts.append("%s %d/%d" % [ItemDB.get_def(id).name, got, need])
			if got < need:
				have = false
		var b: Button
		var row_ref: Array = []      # lambdas capture by value: the row is filled in below
		var cook := func():
			if not have:
				return
			if not row_ref.is_empty():
				_cook_burst(row_ref[0] as Control)
			for id in rec.inp:
				GameData.remove_item(id, int(rec.inp[id]))
			GameData.add_entry({"id": rec.out, "count": int(rec.n)})
			GameData.add_xp(int(rec.xp))
			GameData.progress("cook")
			Journey.event("cook_" + String(rec.out))
			SFX.play("sizzle", -4.0)
			_rebuild()
		b = _button(col, "%s  ×%d" % [rec.name, int(rec.n)], cook, Color(1.0, 0.85, 0.6), 0.0, ("USES  " if have else "NEEDS  ") + ",  ".join(parts), Color(0.74, 0.95, 0.55) if have else Color(0.9, 0.4, 0.3), ROW_ICON.x + 24.0)
		row_ref.append(b)
		_row_icon(b, String(rec.out))
		b.disabled = not have
		if not have:
			(b.get_meta("icon_slot") as CanvasItem).modulate = Color(0.78, 0.75, 0.7, 0.78)
		_stripe(b, AMBER if have else Color(0.3, 0.3, 0.27, 0.8))
		var out := {"id": rec.out, "count": int(rec.n)}
		b.focus_entered.connect(_strip_show.bind(out, "COOK", have))
		b.mouse_entered.connect(_strip_show.bind(out, "COOK", have))

# Steam puff over the row that just cooked.
func _cook_burst(at: Control) -> void:
	var rect := at.get_global_rect()
	for i in 6:
		var dot := ColorRect.new()
		dot.color = Color(1, 1, 1, 0.7)
		dot.size = Vector2(5, 5)
		dot.position = rect.position + Vector2(randf() * maxf(rect.size.x - 6.0, 1.0), rect.size.y * 0.3)
		add_child(dot)
		var tw := dot.create_tween()
		tw.tween_interval(i * 0.045)
		tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(dot, "position:y", dot.position.y - 30.0, 0.6)
		tw.parallel().tween_property(dot, "position:x", dot.position.x + randf_range(-14.0, 14.0), 0.6)
		tw.parallel().tween_property(dot, "modulate:a", 0.0, 0.6)
		tw.tween_callback(dot.queue_free)

# Station item card under the two lists: what the focused (or hovered) row is, in
# words — controller players get no tooltips.
# Station item card under the two lists: a compact spec sheet for the focused (or
# hovered) row, so controller players get what tooltips would say: the picture, tags,
# a line of text and, for gear, gauges against what you carry in that slot.
var _strip_row: HBoxContainer
var _strip_name: Label
var _strip_for := {}
func _focus_strip() -> void:
	var tray := UIKit.well(14.0, 8.0)
	tray.custom_minimum_size = Vector2(0, 118)
	sub.add_child(tray)
	_strip_row = HBoxContainer.new()
	_strip_row.add_theme_constant_override("separation", 16)
	tray.add_child(_strip_row)
	_strip_name = UIKit.stencil("", 19, BONE)
	_strip_for = {}
	_strip_row.add_child(_strip_name)
	_strip_name.text = "MOVE ALONG A LIST TO INSPECT AN ITEM"
	_strip_name.add_theme_color_override("font_color", FAINT)
	_strip_name.size_flags_vertical = Control.SIZE_SHRINK_CENTER

func _strip_show(e: Dictionary, verb := "", live := true) -> void:
	if _strip_row == null or not is_instance_valid(_strip_row) or e == _strip_for:
		return
	_strip_for = e
	_clear(_strip_row)
	var id := String(e.id)
	var rc := _entry_color(e)
	var wide := IconArt.is_render(id)
	_strip_row.add_child(UIKit.icon_frame(ItemDB.hero(id), 100.0, rc, 226.0 if wide else 0.0, wide))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_strip_row.add_child(col)
	var cnt := int(e.get("count", 1))
	_strip_name = UIKit.stencil(ItemDB.display_name(e).to_upper() + ("   ×%d" % cnt if cnt > 1 else ""), 20, rc)
	col.add_child(_strip_name)
	var tg := _tags(col)
	var t := ItemDB.item_type(id)
	tg.add_child(UIKit.tag(t.to_upper(), BONE, Color(1, 1, 1), 13))
	if ItemDB.is_unique(id):
		tg.add_child(UIKit.tag(String(ItemDB.RARITY_NAMES[int(e.get("rarity", 0))]).to_upper(), rc, Color(1, 1, 1), 13))
		tg.add_child(UIKit.tag("LV %d" % int(e.get("level", 1)), BONE, Color(1, 1, 1), 13))
	tg.add_child(UIKit.tag("%.2f KG" % ItemDB.weight_of(e), DIM, Color(1, 1, 1), 13))
	var bits: PackedStringArray = []
	var cs := _consume_stats(e)
	if cs != "":
		bits.append(cs)
	var desc := String(ItemDB.get_def(id).get("desc", ""))
	if desc != "":
		bits.append(desc)
	for p in e.get("perks", []):
		if ItemDB.PERKS.has(p):
			bits.append("%s: %s" % [String(ItemDB.PERKS[p].prefix).to_upper(), ItemDB.PERKS[p].desc])
	var txt := _label(col, "   ·   ".join(bits), 14, Color(0.8, 0.76, 0.66))
	txt.max_lines_visible = 2
	txt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# gauges against what you carry in that slot (green gain / red loss)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 0)
	grid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	match t:
		"weapon":
			var a := ItemDB.weapon_stats(e)
			var cur := GameData.active_weapon()
			var o: Dictionary = ItemDB.weapon_stats(cur) if not cur.is_empty() and int(cur.get("uid", -1)) != int(e.get("uid", -2)) else a
			var gv := func(s: Dictionary) -> Array:
				return [float(s.dmg) * int(s.pellets) / 160.0, float(s.rpm) / 900.0, float(s.mag) / 40.0, sqrt(float(s.r1) / 250.0)]
			var va: Array = gv.call(a)
			var vo: Array = gv.call(o)
			var names := ["DAMAGE", "FIRE RATE", "MAGAZINE", "RANGE"]
			var texts := ["%.0f%s" % [float(a.dmg), (" ×%d" % int(a.pellets)) if int(a.pellets) > 1 else ""], "%d" % int(a.rpm), "%d" % int(a.mag), "%d m" % int(a.r1)]
			for i in 4:
				_stat(grid, names[i], clampf(va[i], 0.03, 1.0), texts[i], clampf(va[i], 0.0, 1.0) - clampf(vo[i], 0.0, 1.0), Color(0.84, 0.8, 0.68), 150.0)
		"melee":
			var m := ItemDB.melee_stats(e)
			var cm := GameData.melee_weapon()
			var om: Dictionary = ItemDB.melee_stats(cm) if not cm.is_empty() else m
			_stat(grid, "DAMAGE", clampf(float(m.dmg) / 120.0, 0.03, 1.0), "%.0f" % float(m.dmg), clampf(float(m.dmg) / 120.0, 0.0, 1.0) - clampf(float(om.dmg) / 120.0, 0.0, 1.0), Color(0.84, 0.8, 0.68), 150.0)
			_stat(grid, "SPEED", clampf(1.0 - float(m.time) / 1.3, 0.03, 1.0), "%.2fs" % float(m.time), (1.0 - float(m.time) / 1.3) - (1.0 - float(om.time) / 1.3), Color(0.84, 0.8, 0.68), 150.0)
		"armor":
			var ar := ItemDB.armor_stats(e)
			if float(ar.get("carry", 0.0)) > 0.0:
				_stat(grid, "CARRY", clampf(float(ar.carry) / 30.0, 0.03, 1.0), "+%.0f KG" % float(ar.carry), 0.0, Color(0.84, 0.8, 0.68), 150.0)
			else:
				_stat(grid, "ARMOR", clampf(float(ar.armor) / 40.0, 0.03, 1.0), "%.0f" % float(ar.armor), 0.0, Color(0.84, 0.8, 0.68), 150.0)
				_stat(grid, "WARMTH", clampf(float(ar.warmth) / 30.0, 0.03, 1.0), "+%.0f" % float(ar.warmth), 0.0, AMBER, 150.0)
	if grid.get_child_count() > 0:
		_strip_row.add_child(grid)
	else:
		grid.queue_free()
	# what you already carry of it, and the deal pressing the row makes, on a slab
	var have := VBoxContainer.new()
	have.add_theme_constant_override("separation", -2)
	have.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	have.custom_minimum_size = Vector2(96, 0)
	_strip_row.add_child(have)
	_cap(have, "IN PACK", 13, FAINT)
	var own := GameData.count_item(id) if not ItemDB.is_unique(id) else GameData.inventory.filter(func(x): return String(x.id) == id).size()
	have.add_child(UIKit.stencil("×%d" % own, 22, BONE if own > 0 else FAINT))
	if verb != "":
		var fs := 22
		var tw := WastelandArt.font_display().get_string_size(verb, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var hold := MarginContainer.new()
		hold.add_theme_constant_override("margin_right", 10)
		hold.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_strip_row.add_child(hold)
		var sl := SlabButton.new(verb, Vector2(maxf(170.0, tw + 78.0), 50), {"font_size": fs, "heavy": false, "primary": live, "seed": 1.7, "pitch": 1.1})
		# a read-out of what pressing the row does, not a second button: the strip follows
		# the mouse over the lists, so it must never act on whatever row it last crossed
		sl.focus_mode = Control.FOCUS_NONE
		sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sl.set_dead(not live)
		hold.add_child(sl)
		if live:
			sl._apply(0.55)      # warm, without the hover's sounds and sparks

func _stash() -> void:
	var stash: Array = GameData.world.get("stash", [])
	_focus_strip()
	var left_rows: Array = []
	var right_rows: Array = []
	var left := _scroll(body, 580)
	(left.get_parent().get_parent() as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header(left, "YOUR PACK  →  STASH")
	# THE SALVAGE's "bank 5 finds" is on: say what a find is, and tag the rows that are one
	var banking := Journey.dayone_done() and String(Journey.current("salvage").get("stat", "")) == "stash_put"
	var find_col: Color = Journey.META["salvage"].color
	if banking:
		_cap(left, "A FIND IS SOMETHING YOU BROUGHT BACK: NOT YOUR STARTING KIT, NOT AMMO FOR YOUR GUNS.", 13, find_col)
	for e in GameData.inventory:
		var entry: Dictionary = e
		if _worn(entry):
			continue
		var idx := left_rows.size()
		var live := GameData.is_live_ammo(String(entry.id))
		var asking := live and _bank_ask == String(entry.id)
		var find := GameData.is_find(entry)
		var extra := "YOUR GUN'S AMMO: AGAIN TO BANK" if asking else ("FIND" if banking and find else "")
		var pb := _entry_row(left, entry, func():
			_side = "left"
			_side_i = idx
			_fresh = false
			if live and _bank_ask != String(entry.id):
				_bank_ask = String(entry.id)      # the rounds your own gun fires: say it twice
				SFX.play("ui", -8.0, 0.7)
				_rebuild()
				return
			_bank_ask = ""
			var moved := {}
			if ItemDB.is_unique(entry.id):
				moved = GameData.remove_uid(int(entry.uid))
			else:
				moved = {"id": entry.id, "count": int(entry.count)}
				GameData.remove_item(entry.id, int(entry.count))
			if not moved.is_empty():
				var merged := false
				if not ItemDB.is_unique(moved.id):
					for s in stash:
						if s.id == moved.id:
							s["count"] = int(s.count) + int(moved.count)
							merged = true
				if not merged:
					stash.append(moved)
				GameData.world["stash"] = stash
				if find:
					Journey.event("stash_put", 1)      # one per find banked, whatever the stack
				GameData.save_world()
			_rebuild(), 0.0, extra, RED if asking else find_col)
		pb.focus_entered.connect(_strip_show.bind(entry))
		pb.mouse_entered.connect(_strip_show.bind(entry))
		left_rows.append(pb)
	var right := _scroll(body, 580)
	(right.get_parent().get_parent() as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header(right, "HAVEN STASH  →  PACK   ·   SURVIVES DEATH")
	var take_all: Button = null
	var gift := not Journey.dayone_done() and not stash.is_empty()
	if not stash.is_empty():
		if gift:
			_cap(right, "LEFT BY THE LAST ONES THROUGH. IT IS YOURS: TAKE IT ALL.", 14, AMBER)
		var arow := HBoxContainer.new()
		right.add_child(_slab_row(arow))
		take_all = _action(arow, "TAKE ALL", func():
			for g in stash.duplicate():
				GameData.add_entry(g, true)
			stash.clear()
			GameData.world["stash"] = stash
			GameData.save_world()
			SFX.play("pickup", -4.0, 1.0)
			_side = "left"
			_side_i = 0
			_fresh = false
			_bank_ask = ""
			_rebuild())
	for e in stash:
		var entry2: Dictionary = e
		var ridx := right_rows.size()
		var sb2 := _entry_row(right, entry2, func():
			_side = "right"
			_side_i = ridx
			_fresh = false
			_bank_ask = ""
			stash.erase(entry2)
			GameData.world["stash"] = stash
			GameData.add_entry(entry2, true)
			GameData.save_world()
			_rebuild())
		sb2.focus_entered.connect(_strip_show.bind(entry2))
		sb2.mouse_entered.connect(_strip_show.bind(entry2))
		right_rows.append(sb2)
	if stash.is_empty():
		_empty_sheet(right, "STASH IS EMPTY", "Whatever you leave here outlives you.")
	_pick_focus(left_rows, right_rows)
	# Day One's gift: the first thing under the cursor is TAKE ALL
	if gift and _fresh and take_all != null:
		_first_focus = take_all

# A stamped steel dog tag on its ball chain: rounded, notched, punched, the lines
# embossed (a dark lower edge and a lit upper one) with a little wear.
class DogTag extends Control:
	var lines: Array = []
	var seed := 0
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var r := Rect2(Vector2(22, 4), size - Vector2(26, 8))
		var h := float(seed % 5) / 5.0
		# ball chain trailing off the punched hole
		for i in 7:
			draw_circle(Vector2(4 + i * 3.2, r.position.y + r.size.y * 0.5 + sin(i * 0.9 + h * 6.0) * 2.0), 1.6, Color(0.55, 0.54, 0.5))
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(16)
		sb.bg_color = Color(0.5, 0.5, 0.47).lerp(Color(0.42, 0.4, 0.35), h)
		sb.border_color = Color(0.2, 0.2, 0.18)
		sb.set_border_width_all(2)
		sb.shadow_color = Color(0, 0, 0, 0.5)
		sb.shadow_size = 4
		sb.shadow_offset = Vector2(2, 3)
		sb.anti_aliasing = true
		draw_style_box(sb, r)
		# a lit upper bevel and the rolled inner rim
		var inner := StyleBoxFlat.new()
		inner.set_corner_radius_all(12)
		inner.bg_color = Color(0, 0, 0, 0)
		inner.border_color = Color(1, 1, 1, 0.12)
		inner.set_border_width_all(1)
		inner.anti_aliasing = true
		draw_style_box(inner, r.grow(-5))
		draw_circle(Vector2(r.position.x + 14, r.position.y + r.size.y * 0.5), 5.0, Color(0.06, 0.06, 0.055))
		draw_circle(Vector2(r.position.x + 14, r.position.y + r.size.y * 0.5), 5.0, Color(0.7, 0.7, 0.66), false, 1.0, true)
		# scratches
		for i in 5:
			var a := Vector2(r.position.x + 30 + fposmod(i * 47.0 + h * 90.0, r.size.x - 50.0), r.position.y + 10 + fposmod(i * 29.0 + h * 40.0, r.size.y - 20.0))
			draw_line(a, a + Vector2(18, -4 + i), Color(1, 1, 1, 0.1), 1.0)
		var f := WastelandArt.font_header()
		var y := r.position.y + 26.0
		for i in lines.size():
			var fs := 17 if i == 0 else 14
			var p := Vector2(r.position.x + 28, y)
			draw_string(f, p + Vector2(0, 1), String(lines[i]), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 40, fs, Color(1, 1, 1, 0.28))
			draw_string(f, p - Vector2(0, 1), String(lines[i]), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 40, fs, Color(0, 0, 0, 0.55))
			draw_string(f, p, String(lines[i]), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 40, fs, Color(0.2, 0.2, 0.18))
			y += 24.0 if i == 0 else 21.0
