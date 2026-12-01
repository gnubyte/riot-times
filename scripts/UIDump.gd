extends Node
# DEV ONLY — art preview generator. Renders contact sheets of IconArt icons,
# UIArt chrome textures and themed mock menus to PNGs under user://uidump/,
# prints the global paths and quits. Never shipped (excluded from export).
#
#   Godot_v4.7.2-stable_win64_console.exe --path . res://scenes/UIDump.tscn

const OUT_DIR := "user://uidump"
const FOOD := ["beans", "jerky", "mre", "chips", "apple", "berries", "raw_meat", "cooked_meat",
	"raw_fish", "cooked_fish", "glow_carp", "stew"]
const DRINKS := ["dirty_water", "clean_water", "soda", "pine_tea", "blood_pack"]
const REST := ["bandage", "medkit", "painkillers", "antibiotics", "rad_flush", "antiviral", "lazarus",
	"silverleaf_tincture", "sanguine_serum", "frag", "molotov", "noisemaker", "scrap", "cloth",
	"weapon_parts", "silverleaf", "pine_needles", "fuel_can", "fishing_rod", "campfire_kit",
	"gold_ring", "old_watch", "vinyl", "shards", "note_g9", "ammo_9mm", "ammo_12g", "bolts"]
const TROPHIES := ["trophy_tusk", "trophy_antler", "trophy_pelt", "trophy_splittusk"]
const STATUS := ["food", "water", "blood", "temp", "weight", "sick", "curse", "wet", "tough"]
const WEAPONS := ["pistol", "revolver", "smg", "ar", "shotgun", "dmr", "sniper", "lmg", "crossbow", "knife", "machete", "axe", "sledge", "bat", "wrench"]
const ARMOR := ["beanie", "hood", "scrap_helmet", "military_helmet", "gas_mask", "jacket", "parka", "leather", "scrap_armor", "riot_armor", "military_vest", "satchel", "hiking_pack", "military_pack"]

var _out := OUT_DIR

func _ready() -> void:
	if OS.get_environment("RT_UIDUMP_OUT") != "":
		_out = OS.get_environment("RT_UIDUMP_OUT")
	DirAccess.make_dir_recursive_absolute(_out)
	# RT_UIDUMP=screens renders the REAL front-end screens (title, creator, settings,
	# loading, theme gallery) into the window and saves each; no saves are touched.
	if OS.get_environment("RT_UIDUMP") == "screens":
		await _screens()
		while IconArt.bake_running():
			await get_tree().process_frame
		Viewmodels.release()
		print("UIDUMP DONE")
		get_tree().quit()
		return
	# RT_UIDUMP=journal renders the tab menu's JOURNAL in its main states (see _journal_shots)
	if OS.get_environment("RT_UIDUMP") == "journal":
		await _journal_shots()
		print("UIDUMP DONE")
		get_tree().quit()
		return
	# RT_UIDUMP=guns bakes the weapon renders the loading screen makes and sheets them
	if OS.get_environment("RT_UIDUMP") == "guns":
		var t0 := Time.get_ticks_msec()
		IconArt.bake_weapons(get_tree())
		while IconArt.bake_running():
			await get_tree().process_frame
		print("uidump bake %d ms" % (Time.get_ticks_msec() - t0))
		await _sheet("icons_weapons_baked.png", "WEAPON RENDERS (baked from the viewmodels)", IconArt.SNAP_IDS + IconArt.SNAP_MELEE, 4)
		await _sil_sheet()
		Viewmodels.release()
		print("UIDUMP DONE")
		get_tree().quit()
		return
	# RT_UIDUMP=trophies: the hunter's trophies (painted in ItemDB with IconArt's brushes)
	if OS.get_environment("RT_UIDUMP") == "trophies":
		await _sheet("icons_trophies.png", "TROPHIES", TROPHIES, 4)
		print("UIDUMP DONE")
		get_tree().quit()
		return
	# RT_UIDUMP=icons: just the food (reference) and armor sheets
	if OS.get_environment("RT_UIDUMP") == "icons":
		await _sheet("icons_food.png", "FOOD — hand-painted 64px", FOOD, 6)
		await _sheet("icons_armor.png", "ARMOR & PACKS", ARMOR, 7)
		print("UIDUMP DONE")
		get_tree().quit()
		return
	_sheet("icons_food.png", "FOOD — hand-painted 64px", FOOD, 6)
	_sheet("icons_drink.png", "DRINKS", DRINKS, 5)
	_sheet("icons_rest.png", "MEDS · CURES · GEAR · MATERIALS · VALUABLES", REST, 6)
	_sheet("icons_trophies.png", "TROPHIES", TROPHIES, 4)
	_sheet("icons_status.png", "HUD STATUS GLYPHS", STATUS, 5)
	_sheet("icons_weapons.png", "WEAPONS & MELEE", WEAPONS, 5)
	_sheet("icons_armor.png", "ARMOR & PACKS", ARMOR, 4)
	await _chrome_sheet()
	await _backdrop_sheet()
	await _mock_title()
	await _mock_inventory()
	print("UIDUMP DONE")
	get_tree().quit()

# ---------- viewport snapshot helper ----------
func _snap(size: Vector2i, fname: String, build: Callable) -> void:
	var vp := SubViewport.new()
	vp.size = size
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UITheme.theme
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.06, 0.055, 0.05)
	root.add_child(bg)
	vp.add_child(root)
	build.call(root)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.save_png("%s/%s" % [_out, fname])
	print("uidump ", ProjectSettings.globalize_path("%s/%s" % [_out, fname]))
	vp.queue_free()
	await get_tree().process_frame

# ---------- real screens, captured from the window ----------
func _grab(fname: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s" % [_out, fname])
	print("uidump ", ProjectSettings.globalize_path("%s/%s" % [_out, fname]))

func _screens() -> void:
	InputSetup.setup()
	var want := OS.get_environment("RT_UIDUMP_SCREENS")
	var list: Array = Array(want.split(",", false)) if want != "" else ["title", "creator", "settings", "loading", "gallery"]
	var nop := func() -> void: pass
	for s in list:
		var node: Node = null
		var wait := 1.2
		var bg_pick := ""
		var main_stub: Node = null
		if String(s) == "confirm":
			# Main's abandon-survivor dialog over the title (Main itself stays out of the tree)
			main_stub = load("res://scripts/Main.gd").new()
		if String(s).begins_with("creator:"):
			bg_pick = String(s).get_slice(":", 1)
			s = "creator"
		match String(s):
			"title", "confirm":
				node = TitleScreen.new({"continue": nop, "continue_detail": "Rook, Lv 4 Soldier", "new": nop,
					"settings": nop, "quit": nop, "stats": "WORLD DAY 12   ·   3 FALLEN   ·   2 GRAVES", "intro": false})
			"creator":
				var holder := Control.new()
				holder.set_anchors_preset(Control.PRESET_FULL_RECT)
				holder.theme = UITheme.theme
				holder.add_child(CharacterCreator.new())
				node = holder
				wait = 1.6
			"settings", "settings_video", "settings_perf", "settings_audio":
				node = SettingsMenu.new()
			"loading":
				var ls := LoadingScreen.new()
				node = ls
			"gallery":
				node = _gallery()
				wait = 0.4
		if node == null:
			continue
		add_child(node)
		if main_stub != null:
			main_stub.set("title_ui", node)
			main_stub.call("_confirm_abandon")
		if bg_pick != "":
			# creator:<background>[:<hair>:<head>:<build>] previews one kit / look
			var cc := node.get_child(0) as CharacterCreator
			var parts := String(bg_pick).split("|")
			if cc != null:
				var keys := ["hair", "head", "build"]
				for i in range(1, parts.size()):
					cc.look[keys[i - 1]] = int(parts[i])
				cc.call("_pick_bg", parts[0], true)
				s = "creator_" + "_".join(parts)
		if node is LoadingScreen:
			(node as LoadingScreen).set_progress(0.62)
		if node is SettingsMenu and String(s) != "settings":
			await get_tree().process_frame
			var idx: int = {"settings_video": 0, "settings_perf": 1, "settings_audio": 2}[String(s)]
			if node.has_method("show_tab"):
				node.call("show_tab", idx)
		await get_tree().create_timer(wait).timeout
		await _grab("screen_%s.png" % String(s))
		if main_stub != null:
			main_stub.free()
		node.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame

# Every themed control in one place, on a real menu plate.
func _gallery() -> Control:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UITheme.theme
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.2, 0.2, 0.16)
	root.add_child(bg)
	var pc := PanelContainer.new()
	pc.position = Vector2(60, 40)
	pc.custom_minimum_size = Vector2(1480, 820)
	root.add_child(pc)
	UIKit.plate(pc, {"head": 74.0, "seams": 3, "hazard": 12.0})
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	pc.add_child(v)
	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 16)
	v.add_child(hrow)
	hrow.add_child(UIKit.title("THEME GALLERY 0123456789", 40))
	for i in 3:
		hrow.add_child(UIKit.tab(["INVENTORY", "SKILLS", "SURVIVOR"][i], i == 0))
	var krow := HBoxContainer.new()
	krow.add_theme_constant_override("separation", 14)
	v.add_child(krow)
	krow.add_child(UIKit.tape("WEAPONS"))
	krow.add_child(UIKit.tape("FOOD & DRINK"))
	krow.add_child(UIKit.tag("PRIMARY"))
	krow.add_child(UIKit.tag("LV 3  RARE", Color(0.45, 0.7, 1.0)))
	krow.add_child(UIKit.tag("DANGER", Color(1, 0.9, 0.85), Color(1.6, 0.5, 0.4)))
	krow.add_child(UIKit.stencil("CONDENSED STENCIL LABEL 42 / 110", 16, UIKit.BONE))
	krow.add_child(UIKit.Pips.new(2, 5))
	var sbar := UIKit.StatBar.new()
	sbar.value = 0.6
	sbar.delta = 0.15
	sbar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	krow.add_child(sbar)
	v.add_child(UIKit.hints([["LB/RB", "SWITCH TABS"], ["A", "SELECT"], ["Esc", "CLOSE"]]))
	var inner := PanelContainer.new()
	inner.custom_minimum_size = Vector2(420, 70)
	inner.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(inner)
	var il := Label.new()
	il.text = "Default theme PanelContainer (painted 9-slice plate)"
	inner.add_child(il)
	var body := Label.new()
	body.text = "Body text: Smoky. Almost civilized. Every gunshot is heard for 60 meters. ✦ 25  ◆ ◇ ⌂ ☾ ☀ ⚠ ✔ ✝ ● ○ ▸ → × · —"
	v.add_child(body)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	v.add_child(row)
	for t in ["NORMAL", "FOCUSED", "DISABLED", "TOGGLED"]:
		var b := Button.new()
		b.text = t
		b.custom_minimum_size = Vector2(200, 48)
		b.disabled = t == "DISABLED"
		if t == "TOGGLED":
			b.toggle_mode = true
			b.button_pressed = true
		row.add_child(b)
		if t == "FOCUSED":
			b.call_deferred("grab_focus")
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 16)
	v.add_child(row2)
	var sl := HSlider.new()
	sl.custom_minimum_size = Vector2(360, 28)
	sl.value = 62
	row2.add_child(sl)
	var cb := CheckBox.new()
	cb.text = "Check on"
	cb.button_pressed = true
	row2.add_child(cb)
	var cb2 := CheckBox.new()
	cb2.text = "Check off"
	row2.add_child(cb2)
	var ob := OptionButton.new()
	ob.add_item("1920x1080")
	ob.add_item("1600x900")
	ob.custom_minimum_size = Vector2(240, 44)
	row2.add_child(ob)
	var le := LineEdit.new()
	le.text = "Line edit"
	le.custom_minimum_size = Vector2(220, 44)
	row2.add_child(le)
	var pb := ProgressBar.new()
	pb.show_percentage = false
	pb.value = 62
	pb.custom_minimum_size = Vector2(620, 26)
	v.add_child(pb)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 3)
	v.add_child(rows)
	for i in 4:
		var rb := Button.new()
		rb.text = ["Scrap AR  Lv1   [PRIMARY]", "Rattler 9  Lv1", "Canned Beans  ×2", "Bandage  ×2"][i]
		rb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		rb.custom_minimum_size = Vector2(520, 0)
		rb.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		rb.icon = ItemDB.icon(["pistol", "pistol", "beans", "bandage"][i])
		rb.add_theme_constant_override("icon_max_width", 28)
		for st in ["normal", "hover", "pressed", "focus"]:
			rb.add_theme_stylebox_override(st, UITheme.sb_row[st])
		rows.add_child(rb)
	return root

func _title_label(parent: Node, s: String) -> Label:
	var l := Label.new()
	l.text = s
	l.add_theme_font_size_override("font_size", 30)
	l.add_theme_color_override("font_color", Color(0.95, 0.8, 0.5))
	parent.add_child(l)
	return l

func _sheet(fname: String, title: String, ids: Array, cols: int) -> void:
	var rows := ceili(float(ids.size()) / float(cols))
	var size := Vector2i(maxi(1280, 48 + cols * 300), 90 + rows * 300)
	var build := func(root: Control) -> void:
		var head := _title_label(root, title)
		head.position = Vector2(24, 14)
		var grid := GridContainer.new()
		grid.columns = cols
		grid.position = Vector2(24, 66)
		grid.add_theme_constant_override("h_separation", 24)
		grid.add_theme_constant_override("v_separation", 20)
		root.add_child(grid)
		for id in ids:
			var cell := VBoxContainer.new()
			cell.add_theme_constant_override("separation", 6)
			grid.add_child(cell)
			var ic := TextureRect.new()
			ic.texture = IconArt.status_icon(String(id)) if STATUS.has(id) else ItemDB.icon(String(id))
			ic.custom_minimum_size = Vector2(256, 256)
			ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			cell.add_child(ic)
			var cap := Label.new()
			cap.text = String(id)
			cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cap.add_theme_font_size_override("font_size", 20)
			cap.add_theme_color_override("font_color", Color(0.78, 0.74, 0.66))
			cap.custom_minimum_size = Vector2(256, 0)
			cell.add_child(cap)
	await _snap(size, fname, build)

# ---- HUD spray stencils on can paint ----
func _sil_sheet() -> void:
	var build := func(root: Control) -> void:
		(root.get_child(0) as ColorRect).color = Color(0.17, 0.2, 0.11)
		_title_label(root, "AMMO CAN STENCILS").position = Vector2(24, 14)
		var grid := GridContainer.new()
		grid.columns = 6
		grid.position = Vector2(24, 66)
		grid.add_theme_constant_override("h_separation", 24)
		grid.add_theme_constant_override("v_separation", 18)
		root.add_child(grid)
		for id in IconArt.SNAP_IDS + IconArt.SNAP_MELEE:
			var ic := TextureRect.new()
			ic.texture = IconArt.silhouette(String(id))
			ic.custom_minimum_size = Vector2(252, 80)
			ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			ic.modulate = Color(0.86, 0.84, 0.72, 0.78)
			grid.add_child(ic)
			var sm := TextureRect.new()
			sm.texture = IconArt.silhouette(String(id))
			sm.custom_minimum_size = Vector2(126, 40)
			sm.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			sm.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			sm.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			sm.modulate = Color(0.86, 0.84, 0.72, 0.78)
			sm.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			grid.add_child(sm)
			var cap := Label.new()
			cap.text = String(id)
			grid.add_child(cap)
	await _snap(Vector2i(1100, 900), "stencils.png", build)

# ---- chrome / theme swatches ----
func _chrome_sheet() -> void:
	var build := func(root: Control) -> void:
		_title_label(root, "THEME CHROME").position = Vector2(24, 14)
		var row := HBoxContainer.new()
		row.position = Vector2(24, 66)
		row.add_theme_constant_override("separation", 22)
		root.add_child(row)
		for pair in [["panel", "panel", "PanelContainer"], ["normal", "normal", "Button"],
				["hover", "hover", "Button"], ["pressed", "pressed", "Button"],
				["disabled", "disabled", "Button"], ["focus", "focus", "Button"]]:
			var cell := VBoxContainer.new()
			cell.add_theme_constant_override("separation", 8)
			row.add_child(cell)
			var holder := PanelContainer.new()
			holder.custom_minimum_size = Vector2(180, 110)
			cell.add_child(holder)
			var kind := String(pair[0])
			if kind != "panel":
				if kind == "focus":
					var fb := Button.new()
					fb.text = "FOCUSED"
					fb.custom_minimum_size = Vector2(140, 70)
					holder.add_child(fb)
					fb.grab_focus()
				else:
					var lbl := Label.new()
					lbl.text = "hovered" if kind == "hover" else ("OFF" if kind == "disabled" else " ")
					lbl.custom_minimum_size = Vector2(140, 70)
					lbl.add_theme_stylebox_override("normal", UITheme.theme.get_stylebox(String(pair[1]), "Button"))
					holder.add_child(lbl)
			var cap := Label.new()
			cap.text = kind
			cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cap.add_theme_color_override("font_color", Color(0.8, 0.76, 0.66))
			cell.add_child(cap)
		var row2 := HBoxContainer.new()
		row2.position = Vector2(24, 240)
		row2.add_theme_constant_override("separation", 22)
		root.add_child(row2)
		for pair in [["inset well", "normal", "LineEdit"], ["slider area", "grabber_area", "HSlider"]]:
			var cell2 := VBoxContainer.new()
			cell2.add_theme_constant_override("separation", 8)
			row2.add_child(cell2)
			var lbl2 := Label.new()
			lbl2.text = "    text    "
			lbl2.custom_minimum_size = Vector2(320, 52)
			lbl2.add_theme_stylebox_override("normal", UITheme.theme.get_stylebox(String(pair[1]), String(pair[2])))
			cell2.add_child(lbl2)
			var cap2 := Label.new()
			cap2.text = String(pair[0])
			cap2.add_theme_color_override("font_color", Color(0.8, 0.76, 0.66))
			cell2.add_child(cap2)
		var hz := TextureRect.new()
		hz.texture = UIArt.hazard_texture()
		hz.stretch_mode = TextureRect.STRETCH_TILE
		hz.custom_minimum_size = Vector2(620, 24)
		hz.position = Vector2(24, 380)
		root.add_child(hz)
		var hzcap := Label.new()
		hzcap.text = "hazard strip"
		hzcap.add_theme_color_override("font_color", Color(0.8, 0.76, 0.66))
		hzcap.position = Vector2(660, 382)
		root.add_child(hzcap)
		var pb := ProgressBar.new()
		pb.show_percentage = false
		pb.value = 62
		pb.custom_minimum_size = Vector2(620, 38)
		pb.position = Vector2(24, 430)
		root.add_child(pb)
		var pbcap := Label.new()
		pbcap.text = "progress bar"
		pbcap.add_theme_color_override("font_color", Color(0.8, 0.76, 0.66))
		pbcap.position = Vector2(660, 436)
		root.add_child(pbcap)
	await _snap(Vector2i(1280, 640), "chrome.png", build)

# ---- backdrop composite (real layer stack, like the menus use) ----
func _backdrop_sheet() -> void:
	var build := func(root: Control) -> void:
		var sky := TextureRect.new()
		sky.set_anchors_preset(Control.PRESET_FULL_RECT)
		sky.texture = UIArt.sky_texture()
		sky.stretch_mode = TextureRect.STRETCH_SCALE
		root.add_child(sky)
		var line := TextureRect.new()
		line.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		line.offset_top = -260
		line.texture = UIArt.skyline_texture(960, 260, 0)
		line.stretch_mode = TextureRect.STRETCH_SCALE
		root.add_child(line)
		var lights := TextureRect.new()
		lights.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		lights.offset_top = -260
		lights.texture = UIArt.skyline_lights_texture(960, 260, 0)
		lights.stretch_mode = TextureRect.STRETCH_SCALE
		root.add_child(lights)
		var fg := TextureRect.new()
		fg.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		fg.texture = UIArt.foreground_texture(960, 170)
		fg.stretch_mode = TextureRect.STRETCH_SCALE
		root.add_child(fg)
		var vig := TextureRect.new()
		vig.set_anchors_preset(Control.PRESET_FULL_RECT)
		vig.texture = UIArt.vignette_texture()
		vig.stretch_mode = TextureRect.STRETCH_SCALE
		root.add_child(vig)
	await _snap(Vector2i(960, 540), "backdrop.png", build)

# ---- themed mock menus ----
func _mock_title() -> void:
	var build := func(root: Control) -> void:
		var sky := TextureRect.new()
		sky.set_anchors_preset(Control.PRESET_FULL_RECT)
		sky.texture = UIArt.sky_texture()
		sky.stretch_mode = TextureRect.STRETCH_SCALE
		root.add_child(sky)
		var line := TextureRect.new()
		line.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		line.offset_top = -240
		line.texture = UIArt.skyline_texture(960, 240, 0)
		line.stretch_mode = TextureRect.STRETCH_SCALE
		root.add_child(line)
		var lights := TextureRect.new()
		lights.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		lights.offset_top = -240
		lights.texture = UIArt.skyline_lights_texture(960, 240, 0)
		lights.stretch_mode = TextureRect.STRETCH_SCALE
		root.add_child(lights)
		var fg := TextureRect.new()
		fg.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		fg.texture = UIArt.foreground_texture(960, 150)
		fg.stretch_mode = TextureRect.STRETCH_SCALE
		root.add_child(fg)
		var box := VBoxContainer.new()
		box.set_anchors_preset(Control.PRESET_CENTER)
		box.position = Vector2(-260, -310)
		box.custom_minimum_size = Vector2(520, 0)
		box.add_theme_constant_override("separation", 10)
		root.add_child(box)
		var t := Label.new()
		t.text = "RIOT TIMES"
		t.add_theme_font_size_override("font_size", 84)
		t.add_theme_color_override("font_color", Color(0.96, 0.68, 0.2))
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(t)
		var sub := Label.new()
		sub.text = "— survive the dead · loot the ruins · one life —"
		sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(sub)
		for txt in ["CONTINUE — Rook, Lv 4 Soldier", "NEW SURVIVOR", "SETTINGS", "QUIT"]:
			var b := Button.new()
			b.text = txt
			b.custom_minimum_size = Vector2(480, 52)
			box.add_child(b)
	await _snap(Vector2i(960, 540), "mock_title.png", build)

func _mock_inventory() -> void:
	var build := func(root: Control) -> void:
		var dim := ColorRect.new()
		dim.set_anchors_preset(Control.PRESET_FULL_RECT)
		dim.color = Color(0.02, 0.015, 0.01, 0.82)
		root.add_child(dim)
		var panel := PanelContainer.new()
		panel.set_anchors_preset(Control.PRESET_CENTER)
		panel.custom_minimum_size = Vector2(1180, 680)
		panel.position = Vector2(-590, -340)
		root.add_child(panel)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 10)
		panel.add_child(v)
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 14)
		v.add_child(head)
		var title := Label.new()
		title.text = "INVENTORY"
		title.add_theme_font_size_override("font_size", 26)
		title.custom_minimum_size = Vector2(260, 0)
		head.add_child(title)
		var tabs := HBoxContainer.new()
		tabs.add_theme_constant_override("separation", 6)
		head.add_child(tabs)
		for i in 4:
			var tb := Button.new()
			tb.text = ["INVENTORY", "SKILLS", "SURVIVOR", "BOUNTIES"][i]
			tb.toggle_mode = true
			tb.button_pressed = i == 0
			tabs.add_child(tb)
		var body := HBoxContainer.new()
		body.add_theme_constant_override("separation", 16)
		body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(body)
		var left := VBoxContainer.new()
		left.custom_minimum_size = Vector2(500, 0)
		body.add_child(left)
		var cat := Label.new()
		cat.text = "FOOD & DRINK"
		cat.add_theme_font_size_override("font_size", 14)
		left.add_child(cat)
		var ids := FOOD + DRINKS
		for i in mini(11, ids.size()):
			var b := Button.new()
			b.text = String(ItemDB.get_def(ids[i]).get("name", ids[i]))
			b.icon = ItemDB.icon(ids[i])
			b.expand_icon = false
			b.add_theme_constant_override("icon_max_width", 34)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			left.add_child(b)
		var right := VBoxContainer.new()
		right.custom_minimum_size = Vector2(620, 0)
		right.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(right)
		var dtitle := Label.new()
		dtitle.text = "Grilled Steak"
		dtitle.add_theme_font_size_override("font_size", 26)
		dtitle.add_theme_color_override("font_color", Color(0.4, 0.9, 0.45))
		right.add_child(dtitle)
		var det := HBoxContainer.new()
		det.add_theme_constant_override("separation", 16)
		right.add_child(det)
		var big := TextureRect.new()
		big.texture = ItemDB.icon("cooked_meat")
		big.custom_minimum_size = Vector2(128, 128)
		big.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		big.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		det.add_child(big)
		var dtext := Label.new()
		dtext.text = "Smoky. Almost civilized.\n\nHunger +45   Health +6\nWeight 0.40 kg   Value 18"
		dtext.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dtext.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		det.add_child(dtext)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		right.add_child(row)
		for txt in ["USE", "DROP"]:
			var ab := Button.new()
			ab.text = txt
			row.add_child(ab)
		var hint := Label.new()
		hint.text = "LB/RB or Z/X: switch tabs   ·   A/click: select   ·   B/Esc/Tab: close"
		hint.add_theme_font_size_override("font_size", 13)
		v.add_child(hint)
	await _snap(Vector2i(1280, 760), "mock_inventory.png", build)

# ---- the tab menu's JOURNAL (the real GameMenu, no world, nothing saved) ----
#   RT_UIDUMP=journal [RT_UIDUMP_SCREENS=fresh,mid,mid_hunt,mid_track,again,done,bounties,pick,owed,owed_cure]
# pick: the first Journal after Day One ("PICK A ROAD"); owed / owed_cure: pay waiting at Haven,
# on roads whose step points at a moving target or a named spot.
# States are written straight into GameData in memory: a fresh survivor on Day One step 1,
# mid-game (Day One done, each road part-walked, THE SALVAGE tracked; mid_hunt looks at a
# road that is not tracked, so the TRACK slab shows; mid_track then presses that slab), a second survivor's Day One, every
# road finished, and the BOUNTIES tab.
func _journal_shots() -> void:
	InputSetup.setup()
	var want := OS.get_environment("RT_UIDUMP_SCREENS")
	var list: Array = Array(want.split(",", false)) if want != "" else ["fresh", "mid", "mid_hunt", "mid_track", "again", "done", "bounties"]
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.2, 0.2, 0.16)
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(bg)
	GameData.char_name = "Rook"
	GameData.alive = true
	GameData.inventory = []
	GameData.level = 6
	GameData.shards = 140
	var menu := GameMenu.new()
	layer.add_child(menu)
	for s in list:
		GameData.world = GameData._default_world()
		GameData.stats = {"kills": 0, "headshots": 0, "undead": 0, "looted": 0, "days": 0}
		GameData._refill_quests()
		menu.set("_jsel", "")
		menu.tab_i = GameMenu.TAB_JOURNAL
		match String(s):
			"fresh":
				pass
			"again":
				GameData.world["memorial"] = [{"name": "Rook", "level": 4, "days": 3, "kills": 41, "cause": "a brute"}]
				GameData.world["graves"] = [{"gid": 1, "pos": [10, 0, 10]}]
				Journey.state("hunt")["step"] = 2
				Journey.state("hunt")["prog"] = 3
			"mid", "mid_hunt", "mid_track", "bounties":
				GameData.stats["dayone"] = {"step": 6, "prog": 0, "done": true, "kind": "first"}
				Journey.state("hunt")["step"] = 2
				Journey.state("hunt")["prog"] = 6
				Journey.state("salvage")["step"] = 4
				Journey.state("salvage")["prog"] = 2
				Journey.state("cure")["step"] = 1
				Journey.state("cure")["prog"] = 1
				Journey.state("haven")["step"] = 5
				GameData.world["journey"]["pin"] = "salvage"
				if String(s) in ["mid_hunt", "mid_track"]:
					menu.set("_jsel", "hunt")
				if String(s) == "bounties":
					GameData.stats["journal_seen"] = {"step": 6, "roads": true}     # no Journal news: the tab stays put
					menu.tab_i = GameMenu.TABS.find("BOUNTIES")
			"pick":
				GameData.stats["dayone"] = {"step": 6, "prog": 0, "done": true, "kind": "first"}
			"owed", "owed_cure":
				GameData.stats["dayone"] = {"step": 6, "prog": 0, "done": true, "kind": "first"}
				GameData.stats["journal_seen"] = {"step": 6, "roads": true}
				Journey.state("hunt")["step"] = 6
				Journey.state("hunt")["prog"] = 2
				Journey.state("salvage")["prog"] = 4
				Journey.state("cure")["step"] = 1
				Journey.state("haven")["step"] = 2
				Journey.owed()["shards"] = 310
				Journey.owed()["rewards"] = ["@weapon_rare", "@armor", "stew"]
				GameData.world["journey"]["pin"] = "hunt"
				menu.set("_jsel", "hunt" if String(s) == "owed" else "cure")
			"done":
				GameData.stats["dayone"] = {"step": 6, "prog": 0, "done": true, "kind": "first"}
				for tid: String in Journey.ROADS:
					Journey.state(tid)["step"] = Journey.steps(tid).size()
					Journey.state(tid)["done"] = true
		menu.open_tabs()
		await get_tree().create_timer(0.9).timeout
		if String(s) == "mid_track":
			# press the focused road (steps onto its TRACK slab), then the slab itself
			var det: Node = menu.get("_detail")
			var acts: Array = det.find_children("*", "SlabButton", true, false)
			print("uidump track slabs=%d pinned=%s" % [acts.size(), Journey.pinned()])
			if not acts.is_empty():
				(acts[0] as SlabButton).activated.emit()
			await get_tree().create_timer(0.6).timeout
			print("uidump after track pinned=%s focus=%s" % [Journey.pinned(), get_viewport().gui_get_focus_owner()])
		await _grab("journal_%s.png" % String(s))
	get_tree().paused = false
	menu.queue_free()
	await get_tree().process_frame
