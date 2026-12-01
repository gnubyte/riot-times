extends Node
# Scene manager: TITLE -> CREATOR -> LOADING (world build) -> GAME, pause + settings.
# One life: CONTINUE resumes the living survivor; death sends you back here to start
# a new one in the same, persistent world.

enum Mode { TITLE, CREATOR, GAME, PAUSE, SETTINGS, LOADING }

var mode := Mode.TITLE
var title_ui: Control
var creator_ui: Control
var game_world: World = null
var creator: CharacterCreator = null
var pause_menu: Control = null
var settings_menu: SettingsMenu = null
var loading: LoadingScreen = null
var _fps_probe: Timer = null
var _shots := false
var _shot_t := 0.0
var _shot_n := 0
var _shot_every := 2.5
var _shot_dir := "user://shots"
var _quit_after := 0.0


# ---------- mouse capture ----------
# Windows drops the cursor clip on focus loss; re-grab only while actually playing.
func _want_mouse_capture() -> bool:
	if mode != Mode.GAME or get_tree().paused or settings_menu != null:
		return false
	if not GameData.alive:
		return false
	if game_world and game_world.hud:
		var hud: GameHUD = game_world.hud
		if (hud.menu != null and hud.menu.visible) or hud.death.visible:
			return false
	return true

func _process(delta: float) -> void:
	if _want_mouse_capture() and Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	if _shots and mode in [Mode.GAME, Mode.TITLE]:
		_shot_t -= delta
		if _shot_t <= 0.0:
			_shot_t = _shot_every
			_screenshot()
	if _quit_after > 0.0 and mode == Mode.GAME:
		_quit_after -= delta
		if _quit_after <= 0.0:
			get_tree().quit()

func _on_window_focus_entered() -> void:
	if _want_mouse_capture():
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_save_now()

# weapon prototypes live outside the tree; free them so shutdown is clean
func _exit_tree() -> void:
	Viewmodels.release()

func _save_now() -> void:
	if mode in [Mode.GAME, Mode.PAUSE] and GameData.alive and game_world != null:
		game_world.save_vehicles()
		GameData.autosave()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputSetup.setup()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	get_window().focus_entered.connect(_on_window_focus_entered)
	GameData.show_title.connect(_on_show_title)
	_shots = OS.get_environment("RT_DEBUG_SHOTS") == "1"
	if OS.get_environment("RT_DEBUG_SHOT_DIR") != "":
		_shot_dir = OS.get_environment("RT_DEBUG_SHOT_DIR")
	if OS.get_environment("RT_DEBUG_SHOT_EVERY") != "":
		_shot_every = maxf(0.02, OS.get_environment("RT_DEBUG_SHOT_EVERY").to_float())
	_quit_after = OS.get_environment("RT_DEBUG_QUIT_AFTER").to_float()
	if OS.get_environment("RT_DEBUG_FPS") == "1":
		_fps_probe = Timer.new()
		_fps_probe.wait_time = 2.0
		_fps_probe.autostart = true
		_fps_probe.timeout.connect(func():
			var chasing := 0
			for m in get_tree().get_nodes_in_group("monsters"):
				if m.state == "chase":
					chasing += 1
			print("RTFPS %.1f  draw=%d  objs=%d  proc=%.1fms  phys=%.1fms  mons=%d chase=%d nodes=%d" % [Engine.get_frames_per_second(),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				get_tree().get_nodes_in_group("monsters").size(), chasing, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))]))
		add_child(_fps_probe)
	_build_title()
	if OS.get_environment("RT_DEBUG_AUTOSTART") == "1":
		_clear_title()
		if GameData.has_survivor() and OS.get_environment("RT_DEBUG_FRESH") != "1":
			_start_game(true)
		else:
			GameData.start_new("Tester", OS.get_environment("RT_DEBUG_BG") if OS.get_environment("RT_DEBUG_BG") != "" else "soldier", {})
			_dev_loadout()
			if OS.get_environment("RT_DEBUG_TIME") != "":
				GameData.world["time"] = OS.get_environment("RT_DEBUG_TIME").to_float()
			_start_game(false)

# dev: RT_DEBUG_GUN=shotgun,revolver,machete starts holding those (guns fill primary then
# secondary, a melee id replaces the melee slot); RT_DEBUG_RARITY=0-4, RT_DEBUG_PERKS=hushed,...
func _dev_loadout() -> void:
	var ids := OS.get_environment("RT_DEBUG_GUN")
	if ids == "":
		return
	var rar := OS.get_environment("RT_DEBUG_RARITY").to_int()
	var slot := "primary"
	for gid in ids.split(","):
		if ItemDB.WEAPONS.has(gid):
			var w := ItemDB.roll_weapon(gid, 3, rar)
			if OS.get_environment("RT_DEBUG_PERKS") != "":
				w["perks"] = Array(OS.get_environment("RT_DEBUG_PERKS").split(","))
				w["ammo"] = int(ItemDB.weapon_stats(w).mag)
			GameData.add_entry(w, true)
			GameData.equip(int(w.uid), slot)
			GameData.add_item(String(ItemDB.WEAPONS[gid].ammo), 150)
			slot = "secondary"
		elif ItemDB.MELEE.has(gid):
			var m := ItemDB.roll_melee(gid, 3, rar)
			GameData.add_entry(m, true)
			GameData.equip(int(m.uid), "melee")
	if slot == "primary":
		# no gun in the list: go melee-only so autofire swings the melee weapon
		GameData.unequip("primary")
		GameData.unequip("secondary")
	GameData.active_slot = "primary"
	for t in ["frag", "molotov", "noisemaker"]:
		GameData.add_item(t, 2)

# Track the last device used so prompts and aim assist follow it.
func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.35):
		GameData.input_mode = "pad"
	elif event is InputEventKey or event is InputEventMouseButton or (event is InputEventMouseMotion and event.relative.length() > 3.0):
		GameData.input_mode = "kbm"

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if settings_menu != null:
			return
		if mode == Mode.GAME and not GameData.alive:
			return
		match mode:
			Mode.PAUSE: _resume()
			Mode.GAME: _pause()
			_: pass

# Center-anchor a control so it grows out from the screen center on all sides.
func _center_anchor(c: Control) -> void:
	c.anchor_left = 0.5
	c.anchor_top = 0.5
	c.anchor_right = 0.5
	c.anchor_bottom = 0.5
	c.grow_horizontal = Control.GROW_DIRECTION_BOTH
	c.grow_vertical = Control.GROW_DIRECTION_BOTH

func _mk_button(text: String, size := Vector2(360, 52)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = size
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_entered.connect(func(): SFX.play("ui", -14.0, 1.3))
	b.focus_entered.connect(func(): SFX.play("ui", -16.0, 1.4))
	b.pressed.connect(func(): SFX.play("click", -8.0))
	UIFX.bezzle(b)
	return b

# Primary action button: always carries the energized plate.
func _mk_primary_button(text: String, size := Vector2(500, 58)) -> Button:
	var b := _mk_button(text, size)
	var hot: StyleBoxTexture = UITheme.theme.get_stylebox("hover", "Button").duplicate()
	b.add_theme_stylebox_override("normal", hot)
	var glow: StyleBoxTexture = UITheme.theme.get_stylebox("focus", "Button").duplicate()
	b.add_theme_stylebox_override("hover", glow)
	return b

func _clear_title() -> void:
	if title_ui and is_instance_valid(title_ui):
		title_ui.queue_free()
	title_ui = null

# ---------------- TITLE ----------------
# Presentation lives in TitleScreen.gd; this only hands it the actions.
func _build_title(intro := true) -> void:
	mode = Mode.TITLE
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_clear_title()
	var has := GameData.has_survivor()
	var cont = null
	if has:
		cont = func():
			_clear_title()
			_start_game(true)
	var fallen: int = GameData.world.get("memorial", []).size()
	var graves: int = GameData.world.get("graves", []).size()
	title_ui = TitleScreen.new({
		"continue": cont,
		"continue_detail": _peek_survivor() if has else "",
		"new": func():
			if GameData.has_survivor():
				_confirm_abandon()
			else:
				_clear_title()
				_build_creator(),
		"settings": func(): _open_settings(func(): _build_title(false)),
		"quit": func(): get_tree().quit(),
		"stats": "WORLD DAY %d   ·   %d FALLEN   ·   %d GRAVES" % [GameData.day(), fallen, graves],
		"intro": intro,
	})
	add_child(title_ui)

func _peek_survivor() -> String:
	var f := FileAccess.open(GameData.SURVIVOR_PATH, FileAccess.READ)
	if f == null:
		return "survivor"
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY:
		return "survivor"
	return "%s, Lv %d %s" % [d.get("name", "?"), int(d.get("level", 1)), GameData.BACKGROUNDS.get(d.get("background", ""), {}).get("name", "")]

func _confirm_abandon() -> void:
	var dim := UIKit.scrim(0.78)
	title_ui.add_child(dim)
	var dlg := PanelContainer.new()
	_center_anchor(dlg)
	dlg.custom_minimum_size = Vector2(620, 0)
	UIKit.plate(dlg, {"seams": 1, "hazard": 12.0, "danger": 0.55, "seed": 0.66, "pad": 40.0, "pad_top": 22.0, "pad_bottom": 20.0, "accent": 0.0})
	title_ui.add_child(dlg)
	UIFX.slam_in(dlg, 0.2)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	dlg.add_child(v)
	var head := UIKit.title("ABANDON SURVIVOR?", 44, Color(0.95, 0.3, 0.2))
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(head)
	var l := Label.new()
	l.text = "%s walks into the wastes and is never seen again." % _peek_survivor()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(540, 0)
	v.add_child(l)
	# the title screen's own rusted slabs; the safe choice is the energized one
	var yes := SlabButton.new("ABANDON & START OVER", Vector2(520, 56), {"font_size": 26, "heavy": false, "seed": 0.71})
	yes.activated.connect(func():
		GameData.load_survivor()
		GameData.player_pos = World.HAVEN + Vector3(0, 0.5, 10)
		GameData.die("the open road")
		_clear_title()
		_build_creator())
	v.add_child(yes)
	var no := SlabButton.new("KEEP PLAYING THEM", Vector2(520, 56), {"font_size": 26, "heavy": false, "primary": true, "seed": 0.29})
	no.activated.connect(func():
		dim.queue_free()
		dlg.queue_free())
	v.add_child(no)
	no.call_deferred("grab_focus")

func _open_settings(on_close: Callable) -> void:
	_close_settings()
	settings_menu = SettingsMenu.new(on_close)
	settings_menu.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(settings_menu)
	settings_menu.closed.connect(func():
		settings_menu = null
		if game_world != null and game_world.player != null:
			game_world.player.apply_settings()
		if on_close.is_valid():
			on_close.call())

func _close_settings() -> void:
	if settings_menu:
		settings_menu.queue_free()
		settings_menu = null

func _on_show_title() -> void:
	_close_settings()
	_save_now()
	get_tree().paused = false
	Engine.time_scale = 1.0
	if loading:
		loading.queue_free()
		loading = null
	if pause_menu and is_instance_valid(pause_menu):
		pause_menu.queue_free()
		pause_menu = null
	if game_world:
		game_world.queue_free()
		game_world = null
	SFX.ambience("")
	SFX.engine_loop(false)
	if GameData.alive:
		_build_title()
	else:
		_build_creator()

# ---------------- CREATOR ----------------
func _build_creator() -> void:
	mode = Mode.CREATOR
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	creator_ui = Control.new()
	creator_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	creator_ui.theme = UITheme.theme
	add_child(creator_ui)
	creator = CharacterCreator.new()
	creator_ui.add_child(creator)
	creator.done.connect(func(_cfg):
		creator_ui.queue_free()
		creator = null
		_start_game(false))
	creator.back.connect(func():
		creator_ui.queue_free()
		creator = null
		_build_title())

func _start_game(load_save: bool) -> void:
	mode = Mode.LOADING
	get_tree().paused = false
	Engine.time_scale = 1.0
	loading = LoadingScreen.new()
	add_child(loading)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var t0 := Time.get_ticks_msec()
	await get_tree().process_frame
	if load_save:
		GameData.load_survivor()
	loading.set_progress(0.05)
	var names: Array = SFX.ALL + SFX.LOOPS
	for i in names.size():
		SFX.warm(names[i])
		if i % 6 == 0:
			loading.set_progress(0.05 + 0.12 * float(i) / names.size())
			await get_tree().process_frame
	# first-person weapons are heavy to build; do it here, one per frame, instead of on first equip
	var vms: Array = []
	for g in Viewmodels.GUN_IDS:
		vms.append(["gun", g])
		vms.append(["gun_hushed", g])
	for m in ["fists", "knife", "machete", "wrench", "bat", "axe", "sledge", "claws", "vamp_claws", "rot_fists"]:
		vms.append(["melee", m])
	for it in ["frag", "molotov", "noisemaker", "bandage", "syringe"]:
		vms.append(["item", it])
	for i in vms.size():
		Viewmodels.warm(vms[i][0], vms[i][1])
		loading.set_progress(0.17 + 0.08 * float(i) / vms.size())
		await get_tree().process_frame
	game_world = World.new()
	add_child(game_world)
	await game_world.build(func(p: float): loading.set_progress(0.25 + p * 0.75))
	var wait := 1.2 - (Time.get_ticks_msec() - t0) / 1000.0
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	# The first frames of a fresh world compile every visible material. Turn the camera once
	# all the way round while the loading screen still covers it, so that hitch happens here.
	var pl: Player = game_world.player if game_world != null else null
	if pl != null and is_instance_valid(pl):
		var yaw0 := pl.rotation.y
		for i in 8:
			pl.rotation.y = yaw0 + TAU * float(i) / 8.0
			await get_tree().process_frame
			await get_tree().process_frame
		pl.rotation.y = yaw0
	await get_tree().process_frame
	if loading:
		loading.finish_and_free()
		loading = null
	mode = Mode.GAME
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	_build_pause_menu()
	if not load_save:
		GameData.banner("HAVEN", "%s steps out of the bunkhouse. Day %d. Make it count." % [GameData.char_name, GameData.day()], Color(0.629, 0.97, 0.315))
	else:
		GameData.banner("WELCOME BACK", "Day %d, %02d:%02d." % [GameData.day(), int(GameData.time_of_day()), int(fmod(GameData.time_of_day(), 1.0) * 60.0)], Color(0.629, 0.97, 0.315))
	# dev: auto-open the tab menu for screenshot capture
	if OS.get_environment("RT_DEBUG_MENU") == "1" and game_world != null and game_world.hud != null:
		var mt := get_tree().create_timer(2.0)
		var open_menu := func() -> void:
			if game_world != null and game_world.hud != null and game_world.hud.menu != null and GameData.alive:
				game_world.hud.menu.open_tabs()
		mt.timeout.connect(open_menu)

# ---------------- PAUSE ----------------
func _build_pause_menu() -> void:
	if pause_menu and is_instance_valid(pause_menu):
		pause_menu.visible = false
		return
	pause_menu = Control.new()
	pause_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_menu.visible = false
	pause_menu.theme = UITheme.theme
	pause_menu.process_mode = Node.PROCESS_MODE_ALWAYS
	# its own canvas layer: above the HUD (10), under Settings (20) and Loading (30), so the
	# scrim dims the drum, the can and the compass exactly like the tab menu does
	var layer := CanvasLayer.new()
	layer.layer = 15
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	layer.add_child(pause_menu)
	pause_menu.tree_exiting.connect(func():
		if is_instance_valid(layer) and not layer.is_queued_for_deletion():
			layer.queue_free())
	# same hardware as the title screen: a welded plate with a hazard strip, slab buttons
	pause_menu.add_child(UIKit.scrim(0.74))
	var pc := PanelContainer.new()
	pc.name = "Plate"
	_center_anchor(pc)
	UIKit.plate(pc, {"head": 96.0, "seams": 1, "hazard": 12.0, "seed": 0.52, "pad": 44.0, "pad_top": 16.0, "pad_bottom": 18.0})
	pause_menu.add_child(pc)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	pc.add_child(box)
	var t := UIKit.title("PAUSED", 58)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.custom_minimum_size = Vector2(0, 74)
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_child(t)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	box.add_child(gap)
	var slab := func(text: String, i: int, primary := false) -> SlabButton:
		var b := SlabButton.new(text, Vector2(420, 58), {"primary": primary, "font_size": 28, "heavy": false, "seed": 0.31 + i * 0.57, "pitch": 1.0 + i * 0.07})
		box.add_child(b)
		return b
	var b_res: SlabButton = slab.call("RESUME", 0, true)
	b_res.name = "Resume"
	b_res.activated.connect(_resume)
	var b_set: SlabButton = slab.call("SETTINGS", 1)
	b_set.activated.connect(func():
		pause_menu.visible = false
		_open_settings(Callable(func():
			if mode == Mode.GAME or mode == Mode.PAUSE:
				_pause())))
	var b_title: SlabButton = slab.call("SAVE & QUIT TO TITLE", 2)
	b_title.activated.connect(func(): GameData.show_title.emit())
	var b_quit: SlabButton = slab.call("SAVE & QUIT GAME", 3)
	b_quit.activated.connect(func():
		_save_now()
		get_tree().quit())
	var hints := UIKit.hints([["Esc" if GameData.input_mode != "pad" else "Menu", "RESUME"]])
	hints.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(hints)

func _pause() -> void:
	mode = Mode.PAUSE
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	get_tree().paused = true
	_build_pause_menu()
	if pause_menu:
		pause_menu.visible = true
		var pc := pause_menu.find_child("Plate", true, false) as PanelContainer
		if pc:
			UIFX.slam_in(pc, 0.2)
			UIFX.cascade_fade(pc.get_child(0), 0.045)
		var r := pause_menu.find_child("Resume", true, false) as Button
		if r:
			r.call_deferred("grab_focus")

func _resume() -> void:
	mode = Mode.GAME
	if pause_menu:
		pause_menu.visible = false
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

# ---------------- dev: auto screenshots ----------------
func _screenshot() -> void:
	var img := get_viewport().get_texture().get_image()
	if img == null:
		return
	DirAccess.make_dir_recursive_absolute(_shot_dir)
	var p := "%s/shot_%02d.png" % [_shot_dir, _shot_n]
	img.save_png(p)
	var st := ""
	if game_world != null and game_world.hud != null and game_world.hud.menu != null:
		var m: GameMenu = game_world.hud.menu
		st = " menu_vis=%s menu_size=%s menu_anchors=%.1f,%.1f,%.1f,%.1f off=%d,%d,%d,%d root_size=%s vp=%s" % [str(m.visible), str(m.size), m.anchor_left, m.anchor_top, m.anchor_right, m.anchor_bottom, m.offset_left, m.offset_top, m.offset_right, m.offset_bottom, str(game_world.hud.root.size), str(m.get_viewport_rect().size)]
	print("RTSHOT ", ProjectSettings.globalize_path(p), st)
	_shot_n += 1
