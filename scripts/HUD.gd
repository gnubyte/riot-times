extends CanvasLayer
# In-game HUD: post-process (damage, cold, sickness, curses), dynamic reticle
# with hit / kill markers and a reload ring, damage direction chevrons, vitals drum
# + status chips, weapon/ammo can, compass with POIs, bounty tracker, pickup feed,
# banners, interact prompt with hold bar, vehicle gauges, sniper scope, noise
# meter, and the permadeath screen.
#
# Type is the same as the menus: Impact numerals, condensed Bahnschrift stencils
# with a hard outline so everything stays readable over any piece of the world.
# Every moving part eases with frame-rate independent smoothing.

class_name GameHUD

const BONE := UIKit.BONE
const TOX := UIKit.TOX
const AMBER := UIKit.AMBER
const RED := UIKit.RED
# Fixed slots under the reticle (px below screen centre), so the ammo call-out, the
# interact prompt and the centre toast never stack onto each other: the call-out rides
# the spread but stops at WARN_MAX; the prompt sits at PROMPT_Y (or a gap below the
# call-out); the toast has its own slot at MSG_Y, below the prompt plate.
const WARN_MAX := 56.0
const PROMPT_Y := 84.0
const MSG_Y := 158.0

var player: Player = null
var world: World = null
var root: Control
var fx: ColorRect
var fx_mat: ShaderMaterial
var bleed: ColorRect
var bleed_mat: ShaderMaterial
var cross: Reticle
var xp_pop: Label
var arcs: Array = []
var barrel: ToxicBarrel
var can: AmmoCan
var hp_label: Label
var hp_max_lbl: Label
var chips: HFlowContainer
var noise_meter: NoiseMeter
var level_lbl: Label
var xp_bar: ProgressBar
var wpn_name: Label
var wpn_sub: Label
var wpn_mode: Label
var wpn_sil: TextureRect
var _sil_id := ""
var ammo_lbl: Label
var reserve_lbl: Label
var gear_lbl: Label
var compass: CompassStrip
var compass_plate: RustPlate
var quest_plate: RustPlate
var banner_plate: RustPlate
var prompt_plate: RustPlate
var car_plate: RustPlate
var clock_lbl: Label
var zone_lbl: Label
var zone_tape: PanelContainer
var poi_tag: PanelContainer
var poi_tag_icon: PinIcon
var poi_tag_lbl: Label
var _poi_named := ""
var _poi_dist := -1
var _poi_a := 0.0
var _zone_t := 0.0
var _zone_tw: Tween
var _pause_look := false
var quest_box: VBoxContainer
var feed: VBoxContainer
var banner_title: Label
var banner_sub: Label
var banner_tween: Tween
var _reload_hold := 0.0
var _banner_q: Array = []     # pending [title, sub, col]: big notices play one at a time
var _banner_busy := 0.0       # seconds until the current notice has cleared
var _banner_cur: Array = []   # the notice on screen now [title, sub, col]
var _banner_age := 0.0        # ... and how long it has been up
var _finale_t := -1.0         # Day One's finale played: seconds until the Journal opens (< 0: idle)
var _combat_t := 0.0          # >0 while shooting or being hit: notices shrink and hurry
var msg: Label
var msg_row: HBoxContainer
var msg_plate: RustPlate
var msg_icon: MsgIcon
var msg_tween: Tween
var prompt: Label
var prompt_row: HBoxContainer
var prompt_key: PanelContainer
var _prompt_glyph := ""
var hold_bar: ProgressBar
var car_box: VBoxContainer
var car_speed: Label
var car_fuel: UIKit.StatBar
var car_hull: UIKit.StatBar
var scope: Control
var death: Control
var menu: GameMenu = null
var dmg_pulse := 0.0
var flash_k := 0.0
var flash_col := Color(0, 0, 0)
var _last_zone := ""
var _chip_t := 0.0
var _prompt_a := 0.0
var _prompt_w := 300.0
var _prompt_y := -1.0
var _car_a := 0.0
var _beat_t := 0.0
var _ammo_shown := -1
var _hp_shown := -1.0
var _gear_t := 0.0
var _dev_prompt := ""        # DEV ONLY: RT_UI_SHOW=prompt:<text> pins an interact prompt
var _dev_near := false       # DEV ONLY: RT_UI_SHOW=near gives moving ("@...") steps a target 330 m off
var _dev_car := false        # DEV ONLY: RT_UI_SHOW=car shows the vehicle gauges with fake readings
# the pinned Journey step (top-right, above the bounties) and its compass marker
const OBJ_W := 340.0
const JOBS_W := 292.0
const OWED_COL := Color(0.6, 1.0, 0.62)
var obj_root: Control
var obj_inner: Control
var obj_plate: RustPlate
var obj_strip: ColorRect
var obj_box: VBoxContainer
var obj_icon: PinIcon
var obj_road: Label
var obj_count: Label
var obj_arrow: DirArrow
var obj_dist: Label
var obj_text: Label
var obj_prog_row: HBoxContainer
var obj_bar: UIKit.StatBar
var obj_prog: Label
var obj_hint: Label
var obj_keys: HBoxContainer
var obj_key: PanelContainer
var obj_key2: PanelContainer
var obj_near: Label
var obj_owed: HBoxContainer
var obj_owed_lbl: Label
var obj_stamp: Label
var obj_flash: ColorRect
var _obj: Dictionary = {}        # Journey.objective() as last shown
var _obj_key := ""               # "track:index" of the step on the plate
var _obj_pos := Vector3.INF      # where it points (INF: nowhere)
var _obj_t := 0.0                # distance / position refresh clock
var _obj_hold := false           # a completion flourish is playing: the plate keeps the old step
var _obj_tw: Tween
var _obj_h := 0.0
var _obj_dist_shown := ""
var _obj_glyph := ""
var _owed_shown := 0
var _jobs_y := -1.0
# the first notice of a new survivor: arrival + first step folded into one banner
var _intro_goal: Array = []      # held Journey greeting [title, sub, col]
var _intro_arrive: Array = []    # held arrival notice [title, sub, col]
var _intro_wait := -1.0
var _intro_quiet := 0.0
# reward moments (none of them waits in the banner queue): the level-up burst and the skill-point
# chip, the big card for a Rare-or-better find, milestone ticks by the tracker, the boss bar
const BOSS_W := 560.0
var find_card: Control = null
var _find_pending: Dictionary = {}
var lvl_title: Label
var lvl_sub: HBoxContainer
var lvl_tw: Tween
var skill_chip: PanelContainer
var skill_chip_lbl: Label
var skill_chip_key: PanelContainer
var _skill_pts := -1
var tick_tag: Label
var _tick_boost := false
var boss_root: Control
var boss_name: Label
var boss_pips: Label
var boss_fill: ColorRect
var boss_lag: ColorRect
var _boss: Variant = null        # the boss (or named thing) fighting the survivor; may be freed under us
var _boss_t := 0.0
var _boss_a := 0.0
var _boss_k := 1.0
var _boss_lag_k := 1.0
var _boss_hold := 0.0
var _boss_sig := ""
var _dev_boss := false           # DEV ONLY: RT_UI_SHOW=bossbar shows the bar for the nearest boss, engaged or not
var _shards_shown := -1.0
var _cure_sig := ""
var _pay_n := 0
var _pay_sub := ""
var _pay_chunk := -1
var _pay_chunks := 1
var _pay_tw: Tween
var glint: ColorRect
var _glint_tw: Tween

func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("hud")
	_build()
	GameData.message_shown.connect(_on_message)
	GameData.banner_shown.connect(_on_banner)
	GameData.damage_taken.connect(_on_damage)
	GameData.died.connect(_on_died)
	GameData.item_picked.connect(_on_pick)
	GameData.item_used.connect(_on_item_used)
	GameData.leveled_up.connect(_level_up)
	GameData.feat_shown.connect(_on_feat)
	GameData.journey_tick.connect(_on_journey_tick)
	GameData.curse_changed.connect(func(_c): _refresh_quests())
	GameData.xp_gained.connect(_on_xp)
	GameData.quests_changed.connect(_refresh_quests)
	GameData.journey_changed.connect(_refresh_objective)
	menu = GameMenu.new()
	menu.hud = self
	add_child(menu)
	_refresh_quests()
	_refresh_objective()
	if player != null:
		player.hit_confirmed.connect(on_hit)
		player.weapon_fired.connect(func(): cross.fired())
	_dev_show(OS.get_environment("RT_UI_SHOW"))

# Stations (trader, workbench, stove, stash, board) look the HUD up by its "hud"
# group and ask it to open their screen.
func open_station(kind: String, node: Node) -> void:
	if menu != null:
		menu.open_station(kind, node)

# DEV ONLY (screenshot runs; inert unless the env var is set):
# RT_UI_SHOW=pause|death|tab:N|station:KIND|banner|hurt|feed|sel[:id]|hit[:head|kill]|reload|
# statuses|loot|equip:<id>|prompt[:text]|car|keys:down,right,...|snap[:secs], parts joined with
# "+", shows that piece of UI a moment after play starts (RT_UI_SHOW_AT seconds).
func _dev_show(what: String) -> void:
	if what == "":
		return
	# the HUD exists while the world is still building: wait until play has started
	for i in 600:
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			break
		await get_tree().create_timer(0.1).timeout
	await get_tree().create_timer(float(OS.get_environment("RT_UI_SHOW_AT")) if OS.get_environment("RT_UI_SHOW_AT") != "" else 1.2).timeout
	if not is_inside_tree():
		return
	for part in what.split("+", false):
		var a := part.split(":")
		match a[0]:
			"pause":
				var ev := InputEventAction.new()
				ev.action = "pause"
				ev.pressed = true
				Input.parse_input_event(ev)
			"death":
				GameData._god = false
				GameData.take_damage(9999.0, "a dev switch")
			"tab":
				menu.tab_i = int(a[1]) if a.size() > 1 else 0
				menu.open_tabs()
			"sel":
				menu.open_tabs()
				var want := a[1] if a.size() > 1 else ""
				for e in GameData.inventory:
					if want == "" or String(e.id) == want:
						menu.sel = e
						break
				menu._rebuild()
			"station":
				menu.open_station(a[1] if a.size() > 1 else "trader", null)
			"banner":
				_on_banner("THE CHAIRMAN AWAKENS", "The board meeting has been called to order.", Color(0.95, 0.68, 0.16))
			"hurt":
				GameData.hp = GameData.hp_max() * 0.22
				_on_damage(18.0, "dev", player.global_position + Vector3(4, 0, 3))
				_on_message("Out of 5.56 Rounds.", Color(1, 0.55, 0.4))
			"feed":
				_on_pick({"id": "beans", "count": 2})
				_on_pick({"id": "ammo_556", "count": 30})
				_on_pick(ItemDB.roll_weapon("shotgun", 3, 3))
				_on_xp(40)
				on_hit({"kill": true, "head": true})
			"snap":
				# Main only auto-captures while playing: grab paused / dead screens here, then quit
				await get_tree().create_timer(float(a[1]) if a.size() > 1 else 1.0).timeout
				await RenderingServer.frame_post_draw
				var dir := OS.get_environment("RT_DEBUG_SHOT_DIR")
				if dir != "":
					get_viewport().get_texture().get_image().save_png("%s/snap.png" % dir)
				get_tree().quit()
			"hit":
				on_hit({"head": a.size() > 1 and a[1] == "head", "kill": a.size() > 1 and a[1] == "kill"})
			"prompt":
				_dev_prompt = a[1] if a.size() > 1 else "[E] Trade with Mags"
			"equip":
				# equip:<weapon id> puts that gun (from loot) in the primary slot
				for e in GameData.inventory:
					if String(e.id) == (a[1] if a.size() > 1 else "shotgun") and ItemDB.is_unique(String(e.id)):
						GameData.equip(int(e.uid), "primary")
						break
			"car":
				_dev_car = true
			"journey":
				# journey[:secs] feeds the pinned step one tick of progress every few seconds
				_dev_journey(float(a[1]) if a.size() > 1 else 3.0)
			"under":
				# under[:station[:stat[:n]]] opens a station screen, fires a Journey event beneath it
				# and closes it again, saving under_0..3.png (menu up, banner, later, later still)
				var ust := a[1] if a.size() > 1 else "stove"
				menu.open_station(ust, null)
				await get_tree().create_timer(1.0).timeout
				Journey.event(a[2] if a.size() > 2 else "cook", int(a[3]) if a.size() > 3 else 1)
				await get_tree().create_timer(1.5).timeout
				await _dev_snap("under_0")
				menu.close()
				await get_tree().create_timer(1.2).timeout
				await _dev_snap("under_1")
				await get_tree().create_timer(4.2).timeout
				await _dev_snap("under_2")
				await get_tree().create_timer(4.0).timeout
				await _dev_snap("under_3")
			"near":
				_dev_near = true
			"levelup":
				GameData.add_xp(GameData.xp_needed() - GameData.xp)
			"rare":
				# rare[:rarity[:class]]: a find of that rarity lands in the pack
				GameData.add_entry(ItemDB.roll_weapon(a[2] if a.size() > 2 else "smg", 3, int(a[1]) if a.size() > 1 else 2))
			"feat":
				GameData.feat("FIRST BLOOD: RUNNER", String(GameData.BESTIARY["runner"]), Color(0.95, 0.38, 0.28), 30)
				GameData.feat("THREE IN A ROW", "", Color(0.95, 0.72, 0.3), 15)
			"tick":
				# tick[:stat[:n]]: Day One done, THE HUNT pinned, a third of its first step
				Journey.state("dayone")["done"] = true
				Journey.pin("hunt")
				Journey.event(a[1] if a.size() > 1 else "kill_undead", int(a[2]) if a.size() > 2 else 5)
			"infect":
				Journey.state("dayone")["done"] = true
				GameData.infect(a[1] if a.size() > 1 else "rot", 22.0)
			"bossbar":
				_dev_boss = true
			"owe":
				# owe[:shards]: Haven is holding pay (the tracker chip; walk in to see it paid)
				Journey.owed()["shards"] = int(a[1]) if a.size() > 1 else 110
				(Journey.owed()["rewards"] as Array).append("@weapon")
				GameData.journey_changed.emit()
			"home":
				# home[:secs]: the survivor walks through Haven's gate (after secs)
				await get_tree().create_timer(float(a[1]) if a.size() > 1 else 3.0).timeout
				Journey.event("zone_haven")
			"roads":
				# skip Day One: the four roads are open
				Journey.state("dayone")["done"] = true
				GameData.journey_changed.emit()
			"cycle":
				_dev_cycle(float(a[1]) if a.size() > 1 else 2.5)
			"keys":
				# replay menu navigation, e.g. keys:down,down,right,left,tab_next (0.4 s apart)
				await get_tree().create_timer(0.5).timeout
				for k in (a[1] if a.size() > 1 else "").split(",", false):
					var kev := InputEventAction.new()
					kev.action = k if (k.begins_with("ui_") or k.begins_with("tab_")) else "ui_" + k
					kev.pressed = true
					Input.parse_input_event(kev)
					await get_tree().create_timer(0.05).timeout
					var kup := InputEventAction.new()
					kup.action = kev.action
					kup.pressed = false
					Input.parse_input_event(kup)
					await get_tree().create_timer(0.35).timeout
			"reload":
				GameData.active_weapon()["ammo"] = 3
				player._try_reload()
			"statuses":
				GameData.poison = 30.0
				GameData.body_temp = 34.6
				GameData.buffs["tough"] = 30.0
				GameData.hunger = 18.0
			"loot":
				GameData.add_entry(ItemDB.roll_weapon("shotgun", 3, 3), true)
				GameData.add_entry(ItemDB.roll_weapon("sniper", 4, 4), true)
				GameData.add_entry(ItemDB.roll_armor("", 2, 2), true)
				for id in ["medkit", "beans", "cooked_meat", "clean_water", "molotov", "scrap", "weapon_parts", "raw_meat", "dirty_water", "gold_ring"]:
					GameData.add_item(id, 2)
				GameData.shards += 240

func _dev_snap(fname: String) -> void:
	await RenderingServer.frame_post_draw
	var dir := OS.get_environment("RT_DEBUG_SHOT_DIR")
	if dir != "":
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, fname])

func _dev_journey(every: float) -> void:
	while is_inside_tree():
		await get_tree().create_timer(every).timeout
		var cur := Journey.current(Journey.pinned())
		if cur.is_empty():
			return
		Journey.event(String(cur.stat), 1)

func _dev_cycle(every: float) -> void:
	while is_inside_tree():
		await get_tree().create_timer(every).timeout
		Journey.cycle_pin()

# ---------------- label helpers ----------------
# Condensed stencil with a hard outline: the HUD's everyday lettering.
func _lbl(parent: Node, size := 16, col := Color(0.92, 0.9, 0.84), align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", WastelandArt.font_stencil())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.015, 0.9))
	l.add_theme_constant_override("outline_size", 5 if size >= 15 else 4)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

# Letter-spaced caps for things painted on hardware (drum, can, plates).
func _stencil(parent: Node, size: int, col: Color) -> Label:
	var l := _lbl(parent, size, col)
	l.add_theme_font_override("font", WastelandArt.font_header())
	return l

# Heavy poster numerals / titles.
func _big(parent: Node, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := _lbl(parent, size, col, align)
	l.add_theme_font_override("font", WastelandArt.font_display())
	l.add_theme_constant_override("outline_size", maxi(5, size / 7))
	l.add_theme_constant_override("shadow_offset_y", maxi(2, size / 16))
	return l

# Readable sentence text (banner subtitles, the death card).
func _body(parent: Node, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.015, 0.85))
	l.add_theme_constant_override("outline_size", 4)
	l.horizontal_alignment = align
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

# Pin a fixed-size control (already in the tree) at an anchor preset + offset.
func _anchor(c: Control, preset: int, off: Vector2) -> void:
	var sz := c.size          # read first: moving offset_left resizes the control
	c.set_anchors_preset(preset)
	c.offset_left = off.x
	c.offset_top = off.y
	c.offset_right = off.x + sz.x
	c.offset_bottom = off.y + sz.y

# Anchor a control that is already in the tree: offsets are relative to the anchor.
func _place(c: Control, preset: int, x: float, y: float, w: float) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = x
	c.offset_top = y
	c.offset_right = x + w
	c.offset_bottom = y + 10.0
	c.grow_vertical = Control.GROW_DIRECTION_END

func _bar(parent: Node, size: Vector2, col: Color, bg := Color(0, 0, 0, 0.55)) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = size
	b.show_percentage = false
	b.max_value = 100.0
	var f := StyleBoxFlat.new()
	f.bg_color = col
	f.border_width_top = 1
	f.border_color = col.lightened(0.4)
	b.add_theme_stylebox_override("fill", f)
	var g := StyleBoxFlat.new()
	g.bg_color = bg
	g.border_color = Color(0, 0, 0, 0.7)
	g.set_border_width_all(1)
	b.add_theme_stylebox_override("background", g)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(b)
	return b

func _build() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 0
	root.offset_top = 0
	root.offset_right = 0
	root.offset_bottom = 0
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.theme
	add_child(root)
	fx = ColorRect.new()
	fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx_mat = Shaders.postfx_material()
	fx.material = fx_mat
	root.add_child(fx)
	# low health: a ragged dried-blood border that throbs with the heartbeat
	bleed = ColorRect.new()
	bleed.set_anchors_preset(Control.PRESET_FULL_RECT)
	bleed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bleed_mat = ShaderMaterial.new()
	bleed_mat.shader = _bleed_shader()
	bleed.material = bleed_mat
	bleed.visible = false
	root.add_child(bleed)
	# scope overlay
	scope = Control.new()
	scope.set_anchors_preset(Control.PRESET_FULL_RECT)
	scope.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scope.visible = false
	root.add_child(scope)
	var ring := TextureRect.new()
	ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	ring.texture = _scope_tex()
	ring.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ring.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scope.add_child(ring)
	for side in 4:
		var r := ColorRect.new()
		r.color = Color(0, 0, 0)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		scope.add_child(r)
		r.set_meta("side", side)
	# reticle: crosshair, hit / kill markers and the reload ring, one drawn control
	cross = Reticle.new()
	cross.set_anchors_preset(Control.PRESET_CENTER)
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cross)
	# XP pops ride just right of the reticle, clear of the ammo call-out and prompts
	xp_pop = _stencil(root, 19, Color(0.82, 1.0, 0.5))
	_place(xp_pop, Control.PRESET_CENTER, 34, -30, 160)
	xp_pop.modulate.a = 0.0
	# damage direction: slim dried-blood slivers on a ring 0.4 of the screen height out
	# from the reticle (out by the edge, never on the aim area); hits from about the same
	# side merge into one, and there are never more than two
	for i in 2:
		var arc := TextureRect.new()
		arc.texture = UIArt.blood_wedge_texture()
		arc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		arc.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		root.add_child(arc)
		arc.set_anchors_preset(Control.PRESET_CENTER)
		arc.visible = false
		arcs.append({"node": arc, "t": 0.0, "from": Vector3.ZERO, "bearing": 0.0, "k": 0.0})
	# vitals (bottom-left): a rusted drum, stats stenciled on it
	barrel = ToxicBarrel.new()
	root.add_child(barrel)
	barrel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	barrel.offset_left = 6
	barrel.offset_top = -ToxicBarrel.SIZE.y - 2
	barrel.offset_right = 6 + ToxicBarrel.SIZE.x
	barrel.offset_bottom = -2
	var hp_row := HBoxContainer.new()
	hp_row.add_theme_constant_override("separation", 7)
	hp_row.position = Vector2(72, 10)
	hp_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	barrel.add_child(hp_row)
	hp_label = _big(hp_row, 38, Color(0.92, 0.95, 0.8))
	hp_max_lbl = _stencil(hp_row, 15, Color(0.7, 0.74, 0.58))
	hp_max_lbl.size_flags_vertical = Control.SIZE_SHRINK_END
	noise_meter = NoiseMeter.new()
	noise_meter.position = Vector2(198, 22)
	barrel.add_child(noise_meter)
	level_lbl = _stencil(barrel, 16, Color(0.78, 1.0, 0.5))
	level_lbl.position = Vector2(246, 27)
	level_lbl.size = Vector2(126, 22)
	level_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	chips = HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 5)
	chips.add_theme_constant_override("v_separation", 4)
	chips.position = Vector2(68, 102)
	chips.size = Vector2(310, 60)
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	barrel.add_child(chips)
	xp_bar = _bar(root, Vector2(0, 3), Color(0.6, 0.95, 0.25), Color(0, 0, 0, 0.45))
	xp_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	xp_bar.offset_top = -3
	# weapon (bottom-right): a rusted ammo can
	can = AmmoCan.new()
	root.add_child(can)
	can.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	can.offset_left = -AmmoCan.SIZE.x - 2
	can.offset_top = -AmmoCan.SIZE.y - 2
	can.offset_right = -2
	can.offset_bottom = -2
	wpn_name = _stencil(can, 20, Color(1, 1, 1))
	wpn_name.position = Vector2(30, 22)
	wpn_name.size = Vector2(340, 26)
	wpn_name.clip_text = true
	# the weapon itself, sprayed on the can's side panel as a stencil
	wpn_sil = TextureRect.new()
	wpn_sil.position = Vector2(30, 57)
	wpn_sil.size = Vector2(126, 40)
	wpn_sil.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wpn_sil.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	wpn_sil.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	wpn_sil.modulate = Color(0.86, 0.84, 0.72, 0.78)
	wpn_sil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	can.add_child(wpn_sil)
	wpn_sub = _stencil(can, 14, Color(0.74, 0.78, 0.62))
	wpn_sub.position = Vector2(30, 98)
	wpn_sub.size = Vector2(130, 18)
	wpn_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wpn_sub.clip_text = true
	# fire mode lit in the corner of the display glass, like an LCD flag
	wpn_mode = _stencil(can, 14, Color(0.55, 0.85, 0.3, 0.9))
	wpn_mode.position = Vector2(172, 60)
	wpn_mode.size = Vector2(100, 16)
	wpn_mode.add_theme_constant_override("outline_size", 2)
	var am := HBoxContainer.new()
	am.alignment = BoxContainer.ALIGNMENT_END
	am.add_theme_constant_override("separation", 8)
	am.position = Vector2(170, 54)
	am.size = Vector2(208, 66)
	am.mouse_filter = Control.MOUSE_FILTER_IGNORE
	can.add_child(am)
	ammo_lbl = _big(am, 54, Color(0.78, 1.0, 0.48), HORIZONTAL_ALIGNMENT_RIGHT)
	ammo_lbl.add_theme_color_override("font_outline_color", Color(0.01, 0.04, 0.01, 0.95))
	ammo_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	reserve_lbl = _stencil(am, 21, Color(0.56, 0.76, 0.4))
	reserve_lbl.size_flags_vertical = Control.SIZE_SHRINK_END
	gear_lbl = _stencil(can, 14, Color(0.86, 0.86, 0.76))
	gear_lbl.position = Vector2(32, 160)
	gear_lbl.size = Vector2(352, 20)
	gear_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# compass + clock (top-center): rusted strip with a toxic glass readout. Inside the
	# glass, pins ride an upper lane and the cardinals sit on the tick scale below them.
	compass_plate = RustPlate.new(Vector2(680, 70), Rect2(40, 5, 600, 36), 26.0, 0.0)
	root.add_child(compass_plate)
	_anchor(compass_plate, Control.PRESET_CENTER_TOP, Vector2(-340, 6))
	compass = CompassStrip.new()
	root.add_child(compass)
	compass.custom_minimum_size = Vector2(600, 36)
	compass.size = Vector2(600, 36)
	_anchor(compass, Control.PRESET_CENTER_TOP, Vector2(-300, 11))
	clock_lbl = _stencil(root, 15, Color(0.9, 0.9, 0.76))
	clock_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(clock_lbl, Control.PRESET_CENTER_TOP, -200, 49, 400)
	# one slot hangs under the compass: the named POI's tag, or the zone name on a strip of
	# tape when you cross into a new zone
	poi_tag = PanelContainer.new()
	poi_tag.add_theme_stylebox_override("panel", UITheme.sb_tag)
	poi_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(poi_tag)
	poi_tag.set_anchors_preset(Control.PRESET_CENTER_TOP)
	poi_tag.grow_horizontal = Control.GROW_DIRECTION_BOTH
	poi_tag.offset_left = 0
	poi_tag.offset_right = 0
	poi_tag.offset_top = 82
	poi_tag.offset_bottom = 82
	var ptr := HBoxContainer.new()
	ptr.add_theme_constant_override("separation", 6)
	ptr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	poi_tag.add_child(ptr)
	poi_tag_icon = PinIcon.new()
	poi_tag_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ptr.add_child(poi_tag_icon)
	poi_tag_lbl = UIKit.stencil("", 15, BONE)
	poi_tag_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	poi_tag_lbl.add_theme_constant_override("shadow_offset_y", 1)
	ptr.add_child(poi_tag_lbl)
	poi_tag.modulate.a = 0.0
	zone_tape = UIKit.tape("", 19)
	root.add_child(zone_tape)
	zone_tape.set_anchors_preset(Control.PRESET_CENTER_TOP)
	zone_tape.grow_horizontal = Control.GROW_DIRECTION_BOTH
	zone_tape.offset_left = 0
	zone_tape.offset_right = 0
	zone_tape.offset_top = 80
	zone_tape.offset_bottom = 80
	zone_tape.modulate.a = 0.0
	zone_lbl = zone_tape.get_child(0) as Label
	# the pinned Journey step (top-right): the one thing to do next
	_build_objective()
	# bounties hang under it on a smaller, darker plate: side jobs next to the main road
	quest_plate = RustPlate.new(Vector2(JOBS_W, 80), Rect2(), 0.0, 0.0)
	quest_plate.art.modulate = Color(0.66, 0.66, 0.63)
	root.add_child(quest_plate)
	_anchor(quest_plate, Control.PRESET_TOP_RIGHT, Vector2(-JOBS_W - 8.0, 8))
	quest_box = VBoxContainer.new()
	quest_box.add_theme_constant_override("separation", 0)
	quest_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(quest_box)
	quest_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	quest_box.offset_left = -JOBS_W + 8.0
	quest_box.offset_right = -24.0
	quest_box.offset_top = 16.0
	quest_box.offset_bottom = 26.0
	# pickup feed (left)
	feed = VBoxContainer.new()
	feed.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	feed.position = Vector2(24, -60)
	feed.custom_minimum_size = Vector2(440, 0)
	feed.add_theme_constant_override("separation", 3)
	feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(feed)
	# banner + message
	banner_plate = RustPlate.new(Vector2(840, 122), Rect2(34, 10, 772, 100), 26.0, 0.0)
	root.add_child(banner_plate)
	_anchor(banner_plate, Control.PRESET_CENTER_TOP, Vector2(-420, 134))
	banner_plate.modulate.a = 0.0
	banner_title = _big(root, 50, Color(0.66, 0.97, 0.36), HORIZONTAL_ALIGNMENT_CENTER)
	banner_title.material = UIKit.paint_mat()
	_place(banner_title, Control.PRESET_CENTER_TOP, -500, 144, 1000)
	banner_title.modulate.a = 0.0
	banner_sub = _body(root, 19, Color(0.93, 0.9, 0.82), HORIZONTAL_ALIGNMENT_CENTER)
	_place(banner_sub, Control.PRESET_CENTER_TOP, -370, 208, 740)
	banner_sub.modulate.a = 0.0
	# centre messages on a slim plate with a lamp: amber for warnings, dried red for danger
	msg_plate = RustPlate.new(Vector2(320, 42), Rect2(), 0.0, 0.0)
	root.add_child(msg_plate)
	msg_plate.modulate.a = 0.0
	msg_row = HBoxContainer.new()
	msg_row.alignment = BoxContainer.ALIGNMENT_CENTER
	msg_row.add_theme_constant_override("separation", 10)
	msg_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(msg_row)
	_place(msg_row, Control.PRESET_CENTER, -450, MSG_Y + 8.0, 900)
	msg_icon = MsgIcon.new()
	msg_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	msg_row.add_child(msg_icon)
	msg = _lbl(msg_row, 20, Color(1, 1, 1))
	msg.add_theme_constant_override("outline_size", 6)
	msg.add_theme_color_override("font_outline_color", Color(0.01, 0.01, 0.008, 0.95))
	msg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	msg_row.modulate.a = 0.0
	# interact prompt: a keycap for the button, the action stencilled beside it
	prompt_plate = RustPlate.new(Vector2(300, 52), Rect2(), 0.0, 0.0)
	root.add_child(prompt_plate)
	prompt_plate.modulate.a = 0.0
	prompt_row = HBoxContainer.new()
	prompt_row.alignment = BoxContainer.ALIGNMENT_CENTER
	prompt_row.add_theme_constant_override("separation", 10)
	prompt_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(prompt_row)
	_place(prompt_row, Control.PRESET_CENTER, -350, 72, 700)
	prompt_key = UIKit.key("E", 15)
	prompt_row.add_child(prompt_key)
	prompt = _stencil(prompt_row, 19, Color(0.9, 0.97, 0.72))
	prompt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prompt_row.modulate.a = 0.0
	hold_bar = _bar(root, Vector2(140, 5), Color(0.6, 0.95, 0.25))
	_place(hold_bar, Control.PRESET_CENTER, -70, 100, 140)
	hold_bar.visible = false
	# vehicle gauges on a rusted plate: speed in the glass, segmented fuel / hull gauges
	car_plate = RustPlate.new(Vector2(340, 150), Rect2(26, 8, 288, 46), 22.0, 0.0)
	root.add_child(car_plate)
	_anchor(car_plate, Control.PRESET_CENTER_BOTTOM, Vector2(-170, -160))
	car_plate.visible = false
	car_box = VBoxContainer.new()
	car_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	car_box.position = Vector2(-140, -154)
	car_box.custom_minimum_size = Vector2(280, 0)
	car_box.add_theme_constant_override("separation", 3)
	car_box.visible = false
	root.add_child(car_box)
	car_speed = _big(car_box, 38, Color(0.78, 1.0, 0.48), HORIZONTAL_ALIGNMENT_CENTER)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 2)
	car_box.add_child(gap)
	car_fuel = _gauge_row("FUEL", AMBER)
	car_hull = _gauge_row("HULL", Color(0.55, 0.95, 0.25))
	_lbl(car_box, 14, Color(0.78, 0.8, 0.68), HORIZONTAL_ALIGNMENT_CENTER).text = "%s exit · %s horn · %s lights · %s handbrake" % [InputSetup.glyph("interact"), InputSetup.glyph("horn"), InputSetup.glyph("flashlight"), InputSetup.glyph("jump")]
	_build_moments()
	_build_death()

# The pieces of the reward moments: the level-up burst (low in the view, above the XP bar), the
# "skill point to spend" chip over the vitals drum, the milestone tag beside the tracker and the
# boss bar under the compass.
func _build_moments() -> void:
	# a soft wash of colour over the view for the good moments (the post-process flash is for
	# being hurt: it is far too strong for a reward)
	glint = ColorRect.new()
	glint.set_anchors_preset(Control.PRESET_FULL_RECT)
	glint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glint.color = Color(1, 1, 1, 0)
	root.add_child(glint)
	root.move_child(glint, 2)
	lvl_title = _big(root, 66, Color(0.72, 1.0, 0.36), HORIZONTAL_ALIGNMENT_CENTER)
	lvl_title.material = UIKit.paint_mat()
	_place(lvl_title, Control.PRESET_CENTER_BOTTOM, -400, -318, 800)
	lvl_title.modulate.a = 0.0
	lvl_sub = HBoxContainer.new()
	lvl_sub.alignment = BoxContainer.ALIGNMENT_CENTER
	lvl_sub.add_theme_constant_override("separation", 10)
	lvl_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(lvl_sub)
	_place(lvl_sub, Control.PRESET_CENTER_BOTTOM, -400, -232, 800)
	lvl_sub.modulate.a = 0.0
	skill_chip = PanelContainer.new()
	skill_chip.add_theme_stylebox_override("panel", UITheme.sb_tag)
	skill_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(skill_chip)
	skill_chip.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	skill_chip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	skill_chip.offset_left = 16.0
	skill_chip.offset_top = -ToxicBarrel.SIZE.y - 8.0
	skill_chip.offset_bottom = -ToxicBarrel.SIZE.y - 8.0
	var sr := HBoxContainer.new()
	sr.add_theme_constant_override("separation", 7)
	sr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	skill_chip.add_child(sr)
	skill_chip_lbl = UIKit.stencil("", 15, Color(0.8, 1.0, 0.46))
	skill_chip_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	skill_chip_lbl.add_theme_constant_override("shadow_offset_y", 1)
	sr.add_child(skill_chip_lbl)
	skill_chip_key = UIKit.key("Tab", 13)
	sr.add_child(skill_chip_key)
	skill_chip.visible = false
	# milestone tag: slides out of the tracker's left edge
	tick_tag = _stencil(obj_root, 18, BONE)
	tick_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tick_tag.position = Vector2(-98, 10)
	tick_tag.size = Vector2(90, 24)
	tick_tag.modulate.a = 0.0
	# boss bar
	boss_root = Control.new()
	boss_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_root.size = Vector2(BOSS_W, 50)
	root.add_child(boss_root)
	_anchor(boss_root, Control.PRESET_CENTER_TOP, Vector2(-BOSS_W * 0.5, 82))
	var bp := RustPlate.new(Vector2(BOSS_W, 50), Rect2(), 0.0, 0.0)
	bp.art.modulate = Color(0.62, 0.56, 0.54)
	boss_root.add_child(bp)
	var hr := HBoxContainer.new()
	hr.alignment = BoxContainer.ALIGNMENT_CENTER
	hr.add_theme_constant_override("separation", 12)
	hr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hr.position = Vector2(0, 4)
	hr.size = Vector2(BOSS_W, 24)
	boss_root.add_child(hr)
	boss_name = _stencil(hr, 20, Color(1.0, 0.88, 0.8))
	boss_pips = _stencil(hr, 15, Color(1.0, 0.46, 0.34))
	boss_pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var back := ColorRect.new()
	back.color = Color(0.035, 0.02, 0.02, 0.92)
	back.position = Vector2(24, 31)
	back.size = Vector2(BOSS_W - 48.0, 10)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_root.add_child(back)
	boss_lag = ColorRect.new()
	boss_lag.color = Color(0.98, 0.84, 0.6)
	boss_lag.position = Vector2(25, 32)
	boss_lag.size = Vector2(BOSS_W - 50.0, 8)
	boss_lag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_root.add_child(boss_lag)
	boss_fill = ColorRect.new()
	boss_fill.color = Color(0.8, 0.15, 0.11)
	boss_fill.position = Vector2(25, 32)
	boss_fill.size = Vector2(BOSS_W - 50.0, 8)
	boss_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_root.add_child(boss_fill)
	# quarter notches
	for q in 3:
		var nt := ColorRect.new()
		nt.color = Color(0.03, 0.02, 0.02, 0.85)
		nt.position = Vector2(25.0 + (BOSS_W - 50.0) * (q + 1) * 0.25 - 1.0, 31)
		nt.size = Vector2(2, 10)
		nt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		boss_root.add_child(nt)
	boss_root.modulate.a = 0.0
	boss_root.visible = false

func _glint(col: Color, a: float, dur: float) -> void:
	glint.color = Color(col.r, col.g, col.b, a)
	if _glint_tw and _glint_tw.is_valid():
		_glint_tw.kill()
	_glint_tw = create_tween()
	_glint_tw.tween_property(glint, "color:a", 0.0, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

# ---------------- level-up ----------------
# Levelling up is a moment of its own: the level slams in low in the view the instant it happens
# (never queued behind other notices), the XP bar flares, the level readout thumps, and it says
# what was earned and where to spend it. The chip over the drum stays until the points are spent.
func _level_up(l: int) -> void:
	var pts := 2 if l % 5 == 0 else 1
	lvl_title.text = "LEVEL %d" % l
	for c in lvl_sub.get_children():
		lvl_sub.remove_child(c)
		c.queue_free()
	var a := _stencil(lvl_sub, 22, Color(0.96, 0.94, 0.84))
	a.text = "+%d SKILL POINT%s" % [pts, "" if pts == 1 else "S"]
	a.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lvl_sub.add_child(UIKit.key(InputSetup.glyph("menu"), 15))
	var b := _stencil(lvl_sub, 22, Color(0.78, 1.0, 0.45))
	b.text = "SPEND IT IN SKILLS" if pts == 1 else "SPEND THEM IN SKILLS"
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_glint(Color(0.62, 1.0, 0.3), 0.16, 0.7)
	if lvl_tw and lvl_tw.is_valid():
		lvl_tw.kill()
	lvl_title.pivot_offset = Vector2(400, 44)
	lvl_title.scale = Vector2(1.8, 1.8)
	lvl_title.modulate.a = 0.0
	lvl_sub.modulate.a = 0.0
	xp_bar.offset_top = -12.0
	level_lbl.pivot_offset = Vector2(level_lbl.size.x, level_lbl.size.y * 0.5)
	level_lbl.scale = Vector2(1.6, 1.6)
	lvl_tw = create_tween()
	lvl_tw.set_parallel(true)
	lvl_tw.tween_property(lvl_title, "modulate:a", 1.0, 0.1)
	lvl_tw.tween_property(lvl_title, "scale", Vector2.ONE, 0.34).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	lvl_tw.tween_property(lvl_sub, "modulate:a", 1.0, 0.2).set_delay(0.22)
	lvl_tw.tween_property(level_lbl, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	lvl_tw.tween_callback(func(): SFX.play("skill", -5.0, 1.5)).set_delay(0.28)
	lvl_tw.tween_property(xp_bar, "offset_top", -3.0, 0.6).set_delay(1.4).set_trans(Tween.TRANS_SINE)
	lvl_tw.tween_property(lvl_title, "modulate:a", 0.0, 0.5).set_delay(2.8).set_trans(Tween.TRANS_SINE)
	lvl_tw.tween_property(lvl_sub, "modulate:a", 0.0, 0.5).set_delay(3.1).set_trans(Tween.TRANS_SINE)

# "SKILL POINT TO SPEND": there until it is spent (a survivor's very first point waits until they
# have found their feet: level 2, or Day One behind them).
func _update_skill_chip() -> void:
	var n := GameData.skill_points
	var show := n > 0 and GameData.alive and (GameData.level >= 2 or Journey.dayone_done())
	if show != skill_chip.visible:
		skill_chip.visible = show
	if not show:
		_skill_pts = -1
		return
	if n != _skill_pts:
		_skill_pts = n
		skill_chip_lbl.text = "▲ %d SKILL POINT%s TO SPEND" % [n, "" if n == 1 else "S"]
		(skill_chip_key.get_child(0) as Label).text = InputSetup.glyph("menu")
	skill_chip.modulate.a = 0.78 + 0.22 * sin(Time.get_ticks_msec() * 0.004)

# ---------------- feats, ticks, finds ----------------
# A feat (first blood, a streak, new ground): a strip of its own colour in the pickup feed, its
# line of field notes under it. It never waits behind a banner.
func _on_feat(title: String, sub: String, col: Color, xp: int) -> void:
	# (wrapped by hand: an autowrapping label inside a bare panel takes its height from a width of
	# nothing and the strip comes out half a screen tall)
	var wrapped := _wrap(sub, WastelandArt.font_stencil(), 14, 396.0)
	var lines := 0 if sub == "" else wrapped.count("\n") + 1
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(440, 31 + lines * 18)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed.add_child(holder)
	var strip := PanelContainer.new()
	var sb: StyleBoxTexture = UITheme.sb_tag.duplicate()
	sb.content_margin_left = 4
	sb.content_margin_right = 12
	sb.content_margin_top = 3
	sb.content_margin_bottom = 4
	strip.add_theme_stylebox_override("panel", sb)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(strip)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_child(row)
	var edge := ColorRect.new()
	edge.color = Color(col.r, col.g, col.b, 0.95)
	edge.custom_minimum_size = Vector2(5, 0)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(edge)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(box)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(top)
	var tl := _stencil(top, 18, col.lightened(0.15))
	tl.add_theme_constant_override("outline_size", 4)
	tl.text = "★ " + title
	if xp > 0:
		var xl := _stencil(top, 15, Color(0.82, 1.0, 0.5))
		xl.text = "+%d XP" % xp
		xl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if sub != "":
		var sl := _lbl(box, 14, Color(0.9, 0.87, 0.78))
		sl.add_theme_constant_override("outline_size", 3)
		sl.add_theme_constant_override("line_spacing", -1)
		sl.text = wrapped
	strip.position.x = -36.0
	strip.modulate.a = 0.0
	var tw := strip.create_tween()
	tw.tween_property(strip, "position:x", 0.0, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(strip, "modulate:a", 1.0, 0.14)
	tw.tween_interval(4.6 + lines * 0.8)
	tw.tween_property(strip, "modulate:a", 0.0, 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(holder.queue_free)
	SFX.play("skill", -9.0, 0.9)
	_feed_trim()

# Break a sentence into lines no wider than `w` (word wrap, for labels that must not autowrap).
func _wrap(text: String, f: Font, size: int, w: float) -> String:
	var out := ""
	var line := ""
	for word in text.split(" ", false):
		var t := word if line == "" else line + " " + word
		if line != "" and f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > w:
			out += line + "\n"
			line = word
		else:
			line = t
	return out + line

func _feed_trim() -> void:
	while feed.get_child_count() > 6:
		var old := feed.get_child(0)
		feed.remove_child(old)
		old.queue_free()

# A milestone inside a counted step: a chime, the count and the XP pop out of the tracker's edge
# and the plate flashes harder than for a plain point of progress. A road that is not the one on
# the plate says so in the feed instead.
func _on_journey_tick(tid: String, prog: int, goal: int, xp: int) -> void:
	SFX.play("pickup", -5.0, 1.5)
	var m: Dictionary = Journey.META.get(tid, {})
	var col: Color = m.get("color", BONE)
	if _obj.is_empty() or String(_obj.get("track", "")) != tid or not obj_root.visible:
		_on_feat("%s  %d / %d" % [String(m.get("name", tid.to_upper())), prog, goal], "", col, xp)
		return
	_tick_boost = true
	tick_tag.text = "+%d XP" % xp
	tick_tag.add_theme_color_override("font_color", col.lightened(0.25))
	tick_tag.modulate.a = 0.0
	tick_tag.position.x = -60.0
	var tw := tick_tag.create_tween()
	tw.tween_property(tick_tag, "position:x", -98.0, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(tick_tag, "modulate:a", 1.0, 0.12)
	tw.tween_interval(2.2)
	tw.tween_property(tick_tag, "modulate:a", 0.0, 0.5)

# A Rare-or-better find gets a card of its own, in its rarity's colour, over the feed: the piece
# large, its name, grade and what it does, and whether it beats what the survivor is holding.
# Epic and up also raise a (short) banner.
func _find_show(e: Dictionary) -> void:
	# found under a station screen or the tab menu (a reward handed over at the stove, a buy at
	# Mags'): the card waits until the screen is down, like the banners do
	if _banner_held():
		_find_pending = e
		return
	if find_card != null and is_instance_valid(find_card):
		find_card.queue_free()
	var id := String(e.get("id", ""))
	var r := clampi(int(e.get("rarity", 0)), 0, 4)
	var col := ItemDB.rarity_color(r)
	var card := Control.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.size = Vector2(452, 118)
	root.add_child(card)
	_anchor(card, Control.PRESET_CENTER_LEFT, Vector2(20, -196))
	find_card = card
	var plate := RustPlate.new(Vector2(452, 118), Rect2(), 0.0, 0.0)
	plate.art.modulate = Color(0.5, 0.5, 0.5).lerp(col, 0.35)
	card.add_child(plate)
	var edge := ColorRect.new()
	edge.color = col
	edge.position = Vector2(8, 9)
	edge.size = Vector2(5, 100)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(edge)
	var wide := IconArt.is_render(id)
	var fr := UIKit.icon_frame(ItemDB.hero(id), 92.0, col, 150.0 if wide else 0.0, wide)
	fr.position = Vector2(20, 13)
	fr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(fr)
	var tx := 20.0 + (150.0 if wide else 92.0) + 12.0
	var box := VBoxContainer.new()
	box.position = Vector2(tx, 10)
	box.size = Vector2(452.0 - tx - 12.0, 98)
	box.add_theme_constant_override("separation", 1)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(box)
	var head := _stencil(box, 14, col.lightened(0.2))
	head.text = "%s FIND" % String(ItemDB.RARITY_NAMES[r]).to_upper()
	# the name is set as large as fits the card (a "Featherweight Hand Cannon .44" steps down)
	var ntext := ItemDB.display_name(e).to_upper()
	var nsize := 25
	while nsize > 15 and WastelandArt.font_display().get_string_size(ntext, HORIZONTAL_ALIGNMENT_LEFT, -1, nsize).x > 452.0 - tx - 16.0:
		nsize -= 1
	var nm := _big(box, nsize, col.lightened(0.12))
	nm.text = ntext
	nm.clip_text = true
	nm.custom_minimum_size = Vector2(452.0 - tx - 12.0, 0)
	var meta := _stencil(box, 14, Color(0.86, 0.84, 0.76))
	var up := GameData.is_upgrade(e)
	meta.text = "LV %d  ·  %s" % [int(e.get("level", 1)), String(ItemDB.get_def(id).get("name", id)).to_upper()]
	var line := ""
	for p in e.get("perks", []):
		if ItemDB.PERKS.has(p):
			line = String(ItemDB.PERKS[p].desc)
			break
	if r >= 4 and ItemDB.LEGENDARY.has(id):
		line = String(ItemDB.LEGENDARY[id].desc)
	var foot := _lbl(box, 14, Color(0.72, 1.0, 0.5) if up else Color(0.84, 0.82, 0.74))
	foot.add_theme_constant_override("outline_size", 3)
	foot.clip_text = true
	foot.custom_minimum_size = Vector2(452.0 - tx - 12.0, 0)
	foot.text = ("▲ BETTER THAN YOURS   " if up else "") + line
	card.pivot_offset = Vector2(0, 59)
	card.scale = Vector2(1.18, 1.18)
	card.modulate.a = 0.0
	card.position.x -= 60.0
	var tw := card.create_tween()
	tw.set_parallel(true)
	tw.tween_property(card, "modulate:a", 1.0, 0.12)
	tw.tween_property(card, "position:x", card.position.x + 60.0, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "modulate:a", 0.0, 0.6).set_delay(5.2 if r >= 3 else 4.2).set_trans(Tween.TRANS_SINE)
	tw.chain().tween_callback(card.queue_free)
	_glint(col, 0.1 + 0.03 * r, 0.6)
	if r >= 3:
		SFX.play("legendary", -3.0, 1.0 if r >= 4 else 1.15)
		_queue_banner("%s FIND" % String(ItemDB.RARITY_NAMES[r]).to_upper(), ItemDB.display_name(e), col)
	else:
		SFX.play("skill", -3.0, 1.26)

# ---------------- boss bar ----------------
# A boss (or anything with a name of its own: a Revenant, Old Split-Tusk) that is fighting the
# survivor gets a named bar under the compass: its health, the damage just done trailing behind in
# bone, and one pip per phase if the monster has `phases` (the filled ones are `phase`).
func _find_boss() -> Variant:
	var best: Variant = null
	var bd := 200.0 if _dev_boss else 85.0
	for n in get_tree().get_nodes_in_group("monsters"):
		var d: Variant = n.get("def")
		if not (d is Dictionary) or not (n is Node3D):
			continue
		var named: bool = bool((d as Dictionary).get("boss", false)) or String(n.get("display_name")) != String((d as Dictionary).get("name", ""))
		if not named or bool(n.get("dead")):
			continue
		if not _dev_boss and (bool(n.get("dormant")) or n.get("target") != player):
			continue
		# a real boss outranks anything merely named (a Board Member, a Revenant) that is nearer
		var dist := (n as Node3D).global_position.distance_to(player.global_position) * (1.0 if (d as Dictionary).get("boss", false) else 3.0)
		if dist < bd:
			bd = dist
			best = n
	return best

func _update_boss(delta: float) -> void:
	_boss_t -= delta
	if _boss_t <= 0.0:
		_boss_t = 0.25
		var was: Variant = _boss
		_boss = _find_boss()
		if _boss == null and was != null and is_instance_valid(was) and bool(was.get("dead")):
			_boss_k = 0.0      # it went down: the bar empties before it leaves
	var b: Variant = _boss
	var live: bool = b != null and is_instance_valid(b) and not bool(b.get("dead"))
	if live:
		_boss_hold = 2.2
		var k := clampf(float(b.get("hp")) / maxf(1.0, float(b.get("hp_max"))), 0.0, 1.0)
		var ph: Variant = b.get("phase")
		var phs: Variant = b.get("phases")
		var pn := int(phs) if (phs is int or phs is float) else 0
		var pc := int(ph) if (ph is int or ph is float) else 0
		var sig := "%s|%d|%d" % [String(b.get("display_name")), pn, pc]
		if sig != _boss_sig:
			if _boss_sig.get_slice("|", 0) != String(b.get("display_name")):
				_boss_lag_k = k
			_boss_sig = sig
			boss_name.text = String(b.get("display_name")).to_upper()
			var pips := ""
			for i in pn:
				pips += "◆" if i < pc else "◇"
			boss_pips.text = pips
			boss_pips.visible = pn > 1
		_boss_k = k
	else:
		_boss = null
		_boss_hold -= delta
	_boss_lag_k = maxf(_boss_k, _boss_lag_k - delta * 0.3)
	var want := 1.0 if (live or _boss_hold > 0.0) else 0.0
	_boss_a = move_toward(_boss_a, want, delta * 5.0)
	var vis := _boss_a > 0.01
	if vis != boss_root.visible:
		boss_root.visible = vis
		if not vis:
			_boss_sig = ""
	if not vis:
		return
	boss_root.modulate.a = _boss_a
	boss_fill.size.x = (BOSS_W - 50.0) * _boss_k
	boss_lag.size.x = (BOSS_W - 50.0) * _boss_lag_k
	# the compass's POI tag shares this slot: it steps aside for the fight
	poi_tag.modulate.a *= 1.0 - _boss_a

# ---------------- Haven's pay-out ----------------
# The shards count up in the notice, with a coin for every chunk: a big pay-out rings longer.
func _pay_count(n: int, sub: String) -> void:
	_pay_n = n
	_pay_sub = sub
	_pay_chunk = -1
	_pay_chunks = clampi(int(ceil(n / 25.0)), 2, 16)
	banner_sub.text = sub.replace("%d shards" % n, "0 shards")
	if _pay_tw and _pay_tw.is_valid():
		_pay_tw.kill()
	_pay_tw = create_tween()
	_pay_tw.tween_method(_pay_step, 0.0, 1.0, clampf(n / 110.0, 0.5, 2.2)).set_delay(0.3)

func _pay_step(k: float) -> void:
	banner_sub.text = _pay_sub.replace("%d shards" % _pay_n, "%d shards" % int(round(_pay_n * k)))
	var c := mini(int(floor(k * _pay_chunks)), _pay_chunks - 1)
	if c != _pay_chunk:
		_pay_chunk = c
		SFX.play("pickup", -8.0, 1.25 + 0.05 * c)

# The objective tracker: road name in its colour + step count, bearing arrow + distance,
# the step itself, a segmented count when the step wants more than one, the one-line hint
# and (once Day One is done) the keycap that switches road. Everything rides obj_inner so
# the whole plate can slide.
func _build_objective() -> void:
	obj_root = Control.new()
	obj_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	obj_root.size = Vector2(OBJ_W, 100)
	root.add_child(obj_root)
	_anchor(obj_root, Control.PRESET_TOP_RIGHT, Vector2(-OBJ_W - 8.0, 8))
	obj_root.visible = false
	obj_inner = Control.new()
	obj_inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	obj_inner.size = Vector2(OBJ_W, 100)
	obj_root.add_child(obj_inner)
	obj_plate = RustPlate.new(Vector2(OBJ_W, 100), Rect2(), 0.0, 0.0)
	obj_plate.art.modulate = Color(0.8, 0.8, 0.77)
	obj_inner.add_child(obj_plate)
	# a painted stripe in the road's colour down the left edge
	obj_strip = ColorRect.new()
	obj_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	obj_strip.position = Vector2(9, 10)
	obj_strip.size = Vector2(4, 80)
	obj_inner.add_child(obj_strip)
	obj_box = VBoxContainer.new()
	obj_box.position = Vector2(22, 9)
	obj_box.custom_minimum_size = Vector2(OBJ_W - 40.0, 0)
	obj_box.size = Vector2(OBJ_W - 40.0, 10)
	obj_box.add_theme_constant_override("separation", 1)
	obj_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	obj_inner.add_child(obj_box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	obj_box.add_child(head)
	obj_icon = PinIcon.new()
	obj_icon.kind = 3
	obj_icon.custom_minimum_size = Vector2(16, 20)
	obj_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(obj_icon)
	obj_road = _stencil(head, 17, BONE)
	obj_count = _stencil(head, 15, Color(0.74, 0.72, 0.64))
	obj_count.size_flags_vertical = Control.SIZE_SHRINK_END
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(sp)
	# moving targets ("@undead"...): the marker follows the nearest one, and says so
	obj_near = _stencil(head, 12, Color(0.74, 0.72, 0.64))
	obj_near.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	obj_near.visible = false
	obj_arrow = DirArrow.new()
	obj_arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(obj_arrow)
	obj_dist = _stencil(head, 16, BONE)
	obj_text = _lbl(obj_box, 19, Color(0.96, 0.94, 0.86))
	obj_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	obj_text.custom_minimum_size = Vector2(OBJ_W - 40.0, 0)
	obj_text.add_theme_constant_override("line_spacing", -2)
	obj_prog_row = HBoxContainer.new()
	obj_prog_row.add_theme_constant_override("separation", 10)
	obj_prog_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	obj_box.add_child(obj_prog_row)
	obj_bar = UIKit.StatBar.new()
	obj_bar.custom_minimum_size = Vector2(210, 11)
	obj_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	obj_prog_row.add_child(obj_bar)
	obj_prog = _stencil(obj_prog_row, 16, BONE)
	obj_hint = _body(obj_box, 15, Color(0.8, 0.78, 0.69))
	obj_hint.add_theme_constant_override("outline_size", 3)
	obj_hint.add_theme_constant_override("line_spacing", -1)
	obj_hint.custom_minimum_size = Vector2(OBJ_W - 40.0, 0)
	# pay waiting behind the walls: a reason to turn for home
	obj_owed = HBoxContainer.new()
	obj_owed.add_theme_constant_override("separation", 6)
	obj_owed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	obj_owed.visible = false
	obj_box.add_child(obj_owed)
	var home := PinIcon.new()
	home.kind = 2
	home.col = OWED_COL
	home.custom_minimum_size = Vector2(16, 18)
	home.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	obj_owed.add_child(home)
	obj_owed_lbl = _stencil(obj_owed, 15, OWED_COL.lightened(0.1))
	obj_owed_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	obj_keys = HBoxContainer.new()
	obj_keys.add_theme_constant_override("separation", 6)
	obj_keys.mouse_filter = Control.MOUSE_FILTER_IGNORE
	obj_box.add_child(obj_keys)
	obj_key = UIKit.key("J", 14)
	obj_keys.add_child(obj_key)
	var kl := _stencil(obj_keys, 13, Color(0.76, 0.74, 0.66))
	kl.text = "NEXT ROAD"
	kl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# ... and the Journal, where all four roads are laid out
	var kgap := Control.new()
	kgap.custom_minimum_size = Vector2(8, 0)
	kgap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	obj_keys.add_child(kgap)
	obj_key2 = UIKit.key("Tab", 14)
	obj_keys.add_child(obj_key2)
	var kl2 := _stencil(obj_keys, 13, Color(0.76, 0.74, 0.66))
	kl2.text = "JOURNAL"
	kl2.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# the flourish: a flash of the road's colour and a DONE stamp slapped across the plate
	obj_flash = ColorRect.new()
	obj_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	obj_flash.color = Color(1, 1, 1, 0)
	obj_inner.add_child(obj_flash)
	obj_stamp = _big(obj_inner, 40, BONE, HORIZONTAL_ALIGNMENT_CENTER)
	obj_stamp.material = UIKit.paint_mat()
	obj_stamp.text = "DONE"
	obj_stamp.size = Vector2(OBJ_W, 50)
	obj_stamp.rotation = deg_to_rad(-7.0)
	obj_stamp.visible = false

# Fill the plate from a Journey.objective() dictionary (done: show it finished).
func _fill_objective(o: Dictionary, done := false) -> void:
	var col: Color = o.color
	obj_strip.color = col
	obj_icon.col = col
	obj_icon.queue_redraw()
	obj_arrow.col = col
	obj_arrow.queue_redraw()
	obj_road.text = String(o.name)
	obj_road.add_theme_color_override("font_color", col.lightened(0.1))
	obj_count.text = "%d/%d" % [int(o.index), int(o.count)]
	obj_text.text = String(o.text)
	var goal := int(o.goal)
	var prog := goal if done else int(o.prog)
	obj_prog_row.visible = goal > 1
	if goal > 1:
		obj_bar.segs = mini(goal, 15)
		obj_bar.col = col
		obj_bar.value = clampf(float(prog) / float(goal), 0.0, 1.0)
		obj_bar.delta = 0.0
		obj_bar.queue_redraw()
		obj_prog.text = "%d / %d" % [prog, goal]
	obj_hint.text = _obj_hint_for(o)
	obj_hint.visible = obj_hint.text != ""
	obj_dist.add_theme_color_override("font_color", col.lightened(0.25))
	var owed := maxi(int(o.get("owed", 0)), Journey.owed_count()) if not GameData.world.is_empty() else 0
	obj_owed.visible = owed > 0
	if owed > 0:
		# what, not how many things: "60 ✦ + 1 ITEM"
		var ow := Journey.owed()
		var osh := int(ow.get("shards", 0))
		var oit := (ow.get("rewards", []) as Array).size()
		var parts: Array = []
		if osh > 0:
			parts.append("%d ✦" % osh)
		if oit > 0:
			parts.append("%d ITEM%s" % [oit, "" if oit == 1 else "S"])
		obj_owed_lbl.text = "HAVEN OWES YOU " + " + ".join(parts)
	elif _owed_shown > 0 and obj_root.visible and not done:
		# paid: the plate blinks green as the chip goes
		obj_flash.color = Color(OWED_COL.r, OWED_COL.g, OWED_COL.b, 0.45)
		obj_inner.create_tween().tween_property(obj_flash, "color:a", 0.0, 0.7)
	if not done:
		_owed_shown = owed
	# the road switch only exists once Day One is done and there is another road to switch to
	if not done:
		var roads := 0
		if Journey.dayone_done():
			for tid: String in Journey.ROADS:
				if not Journey.current(tid).is_empty():
					roads += 1
		obj_keys.visible = roads > 1
		_obj_glyph = ""

# The hint under a step: its hint_near once the survivor has arrived (within 25 m of the place:
# "take the buggy and follow the road" is no help at the door), its hint_day while the sun is up
# (a night hunt at noon says to wait for dark), otherwise the plain one.
func _obj_hint_for(o: Dictionary) -> String:
	var near := String(o.get("hint_near", ""))
	if near != "" and world != null and player != null and is_instance_valid(player):
		var op := world.objective_pos(String(o.get("at", "")))
		if op != Vector3.INF and Vector2(op.x - player.global_position.x, op.z - player.global_position.z).length() < 25.0:
			return near
	var day := String(o.get("hint_day", ""))
	if day != "" and not GameData.world.is_empty() and not GameData.is_night():
		return day
	return String(o.get("hint", ""))

# journey_changed: same step -> the count moves (with a tick); a finished step -> stamp it,
# then slide the next one in; a different road pinned -> just slide.
func _refresh_objective() -> void:
	if obj_root == null:
		return
	var o: Dictionary = {}
	if not GameData.world.is_empty() and GameData.alive:
		o = Journey.objective()
	var key := "" if o.is_empty() else "%s:%d" % [String(o.track), int(o.index)]
	var prev := _obj
	_obj = o
	_obj_t = 0.0
	if key == _obj_key:
		if not o.is_empty() and not _obj_hold:
			_fill_objective(o)
			if int(o.prog) > int(prev.get("prog", 0)):
				_obj_tick()
		return
	_obj_key = key
	if _obj_hold:
		return          # the flourish that is playing picks the newest step up when it lands
	var finished := false
	if not prev.is_empty():
		var pt := String(prev.track)
		finished = (pt == "dayone" and Journey.dayone_done()) or int(Journey.state(pt).get("step", 0)) >= int(prev.index)
	if finished and obj_root.visible:
		_obj_flourish(prev)
	else:
		_obj_swap(not prev.is_empty())

# A point of progress: the count thumps and the plate blinks in the road's colour.
func _obj_tick() -> void:
	obj_prog.pivot_offset = obj_prog.size * 0.5
	obj_prog.scale = Vector2(1.5, 1.5)
	var c: Color = _obj.color
	# a milestone (a third of the way, two thirds) hits harder than a plain point
	var boost := _tick_boost
	_tick_boost = false
	if boost:
		obj_prog.scale = Vector2(2.0, 2.0)
	obj_flash.color = Color(c.r, c.g, c.b, 0.6 if boost else 0.22)
	var tw := obj_inner.create_tween().set_parallel(true)
	tw.tween_property(obj_prog, "scale", Vector2.ONE, 0.45 if boost else 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(obj_flash, "color:a", 0.0, 0.8 if boost else 0.35)

# The step on the plate is done: fill its count, flash, slam the stamp down, hold a beat,
# then the plate slides away and comes back carrying the next step.
func _obj_flourish(prev: Dictionary) -> void:
	_obj_hold = true
	_fill_objective(prev, true)
	var c: Color = prev.color
	obj_flash.color = Color(c.r, c.g, c.b, 0.6)
	obj_stamp.add_theme_color_override("font_color", c.lightened(0.2))
	obj_stamp.visible = true
	obj_stamp.modulate.a = 0.0
	obj_stamp.pivot_offset = obj_stamp.size * 0.5
	obj_stamp.position = Vector2(0, maxf(4.0, _obj_h * 0.5 - 25.0))
	obj_stamp.scale = Vector2(2.6, 2.6)
	if _obj_tw and _obj_tw.is_valid():
		_obj_tw.kill()
	obj_inner.position = Vector2.ZERO
	obj_inner.modulate.a = 1.0
	_obj_tw = create_tween()
	_obj_tw.set_parallel(true)
	_obj_tw.tween_property(obj_flash, "color:a", 0.0, 0.5).set_trans(Tween.TRANS_SINE)
	_obj_tw.tween_property(obj_stamp, "modulate:a", 1.0, 0.08)
	_obj_tw.tween_property(obj_stamp, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_obj_tw.tween_property(obj_box, "modulate:a", 0.4, 0.2)
	# a small recoil of the whole plate when the stamp lands
	_obj_tw.tween_property(obj_inner, "position:y", 5.0, 0.07).set_delay(0.14)
	_obj_tw.tween_property(obj_inner, "position:y", 0.0, 0.22).set_delay(0.21).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_obj_tw.tween_property(obj_inner, "position:x", OBJ_W * 0.35, 0.2).set_delay(1.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_obj_tw.tween_property(obj_inner, "modulate:a", 0.0, 0.2).set_delay(1.45)
	_obj_tw.chain().tween_callback(func():
		_obj_hold = false
		_obj_swap(false))

# Put the current step on the plate and slide it in from the right (or hide the plate when
# every road is walked).
func _obj_swap(slide_out: bool) -> void:
	if _obj_tw and _obj_tw.is_valid():
		_obj_tw.kill()
	obj_stamp.visible = false
	obj_box.modulate.a = 1.0
	obj_inner.position.y = 0.0
	if _obj.is_empty():
		obj_root.visible = false
		_obj_pos = Vector3.INF
		return
	var was := obj_root.visible and slide_out
	obj_root.visible = true
	if not was:
		obj_inner.modulate.a = 0.0
	_obj_tw = create_tween()
	if was:
		_obj_tw.tween_property(obj_inner, "modulate:a", 0.0, 0.1)
	_obj_tw.tween_callback(func():
		_fill_objective(_obj)
		_obj_t = 0.0
		obj_inner.position.x = OBJ_W * 0.3
		var c: Color = _obj.color
		obj_flash.color = Color(c.r, c.g, c.b, 0.3))
	_obj_tw.tween_property(obj_inner, "position:x", 0.0, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_obj_tw.parallel().tween_property(obj_inner, "modulate:a", 1.0, 0.18)
	_obj_tw.parallel().tween_property(obj_flash, "color:a", 0.0, 0.5)

# Per frame: plate height follows its text, the bounties hang under it, the distance and
# bearing arrow follow the player (the text only when the reading changes).
func _update_objective(delta: float) -> void:
	var show := not _obj.is_empty() or _obj_hold
	if show:
		var h := obj_box.get_combined_minimum_size().y + 20.0
		if absf(h - _obj_h) > 0.5:
			_obj_h = h
			obj_plate.set_plate_size(Vector2(OBJ_W, h))
			obj_strip.size.y = h - 20.0
			obj_flash.position = Vector2(4, 4)
			obj_flash.size = Vector2(OBJ_W - 8.0, h - 8.0)
		if obj_keys.visible:
			var g := InputSetup.glyph("cycle_road")
			if g != _obj_glyph:
				_obj_glyph = g
				(obj_key.get_child(0) as Label).text = g
				(obj_key2.get_child(0) as Label).text = InputSetup.glyph("menu")
	# side jobs sit under the objective (or at the top when there is none)
	var jy := (8.0 + _obj_h + 4.0) if obj_root.visible else 8.0
	var qh := quest_box.get_combined_minimum_size().y + 20.0
	if absf(jy - _jobs_y) > 0.5 or absf(quest_plate.size.y - qh) > 1.0:
		_jobs_y = jy
		quest_plate.set_plate_size(Vector2(JOBS_W, qh))
		_anchor(quest_plate, Control.PRESET_TOP_RIGHT, Vector2(-JOBS_W - 8.0, jy))
		quest_box.offset_top = jy + 9.0
		quest_box.offset_bottom = jy + 9.0 + qh - 20.0
	if _obj.is_empty() or _obj_hold or world == null:
		return
	_obj_t -= delta
	if _obj_t <= 0.0:
		_obj_t = 0.5
		_obj_pos = world.objective_pos(String(_obj.at))
		if _dev_near and String(_obj.at).begins_with("@"):
			_obj_pos = player.global_position + Vector3(310.0, 0.0, -120.0)
		if String(_obj.get("hint_near", "")) != "" or String(_obj.get("hint_day", "")) != "":
			var ht := _obj_hint_for(_obj)
			if ht != obj_hint.text:
				obj_hint.text = ht
	var txt := ""
	var has := _obj_pos != Vector3.INF
	var moving := String(_obj.at).begins_with("@")
	var near := ""
	if moving:
		near = "NEAREST" if has else "NONE NEARBY"
		if has and String(_obj.at) == "@container":
			near = "UNSEARCHED"
		elif has and String(_obj.at) == "@night" and world.night_fallback:
			near = "PINEWOOD"
	if near != obj_near.text:
		obj_near.text = near
		obj_near.visible = near != ""
	if has:
		var to := _obj_pos - player.global_position
		var d := Vector2(to.x, to.z).length()
		if d < 7.0 and not moving:
			txt = "HERE"
			has = false
		else:
			txt = "%d M" % (int(round(d / 5.0)) * 5 if d < 100.0 else int(round(d / 10.0)) * 10)
			var yaw := player.global_rotation.y
			if player.in_vehicle != null:
				yaw = (player.in_vehicle as Vehicle).cam.global_rotation.y
			var ang := wrapf(atan2(to.x, -to.z) + yaw, -PI, PI)
			if absf(ang - obj_arrow.ang) > 0.03:
				obj_arrow.ang = ang
				obj_arrow.queue_redraw()
	obj_arrow.visible = has
	if txt != _obj_dist_shown:
		_obj_dist_shown = txt
		obj_dist.text = txt

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("cycle_road") and not event.is_echo():
		if GameData.is_captured() and GameData.alive and not get_tree().paused and not (menu != null and menu.visible):
			Journey.cycle_pin()

# "FUEL [segments] 42%" row for the vehicle plate. The readout label rides as meta.
func _gauge_row(cap: String, col: Color) -> UIKit.StatBar:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	car_box.add_child(row)
	var c := _stencil(row, 14, Color(0.82, 0.82, 0.72))
	c.text = cap
	c.custom_minimum_size = Vector2(40, 0)
	var g := UIKit.StatBar.new()
	g.col = col
	g.segs = 18
	g.value = -1.0        # forces the first reading through
	g.custom_minimum_size = Vector2(186, 12)
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(g)
	var val := _stencil(row, 14, BONE)
	val.custom_minimum_size = Vector2(40, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	g.set_meta("readout", val)
	return g

static var _sh_bleed: Shader
static func _bleed_shader() -> Shader:
	if _sh_bleed != null:
		return _sh_bleed
	_sh_bleed = Shader.new()
	_sh_bleed.code = """
shader_type canvas_item;
uniform float amt = 0.0;     // 0..1: how close to death
uniform float beat = 0.0;    // heartbeat pulse
uniform float hit = 0.0;     // fresh damage
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	vec2 uv = UV;
	// distance to the nearest screen edge (wider band at the sides), torn by noise
	float e = min(min(uv.x, 1.0 - uv.x) * 1.5, min(uv.y, 1.0 - uv.y));
	float n = vnoise(uv * vec2(14.0, 9.0)) * 0.6 + vnoise(uv * vec2(40.0, 28.0)) * 0.4;
	float s = sqrt(amt);
	float reach = 0.03 + 0.1 * s + 0.04 * beat * s + 0.08 * hit;
	float d = e - (n - 0.5) * 0.09;
	float edge = smoothstep(reach, reach * 0.3, d);          // the torn, crusted band
	float haze = smoothstep(reach * 2.6, 0.0, d) * 0.35;     // soft bleed inward
	vec3 col = mix(vec3(0.2, 0.0, 0.0), vec3(0.48, 0.05, 0.02), n);
	float a = (edge * 0.9 + haze) * (0.75 * s + 0.35 * beat * s + 0.55 * hit);
	COLOR = vec4(col, clamp(a, 0.0, 0.85));
}
"""
	return _sh_bleed

func _scope_tex() -> Texture2D:
	var s := 512
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var d := Vector2(x - s * 0.5, y - s * 0.5).length() / (s * 0.5)
			var a := clampf((d - 0.92) / 0.03, 0.0, 1.0)
			var line := (absi(x - s / 2) < 1 or absi(y - s / 2) < 1) and d < 0.9 and d > 0.03
			var thick := (absi(x - s / 2) < 3 and d > 0.45 and d < 0.9) or (absi(y - s / 2) < 3 and d > 0.45 and d < 0.9)
			if line or thick:
				a = 1.0
			img.set_pixel(x, y, Color(0, 0, 0, a))
	return ImageTexture.create_from_image(img)

func _build_death() -> void:
	death = Control.new()
	death.set_anchors_preset(Control.PRESET_FULL_RECT)
	death.visible = false
	root.add_child(death)
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.07, 0.0, 0.0, 0.8)
	death.add_child(bg)

func _show_death(cause: String) -> void:
	for c in death.get_children():
		if c is PanelContainer:
			c.queue_free()
	# a blood-rusted plate with a hazard strip: the last notice this survivor gets
	var pc := PanelContainer.new()
	pc.anchor_left = 0.5
	pc.anchor_top = 0.5
	pc.anchor_right = 0.5
	pc.anchor_bottom = 0.5
	pc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pc.grow_vertical = Control.GROW_DIRECTION_BOTH
	pc.custom_minimum_size = Vector2(700, 0)
	# one welded panel: a centred card gets no seam running down its middle
	UIKit.plate(pc, {"seams": 1, "hazard": 12.0, "danger": 0.9, "seed": 0.71, "pad": 40.0, "pad_top": 26.0, "pad_bottom": 24.0, "accent": 0.0})
	death.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	pc.add_child(v)
	var t := UIKit.title("YOU DIED", 84, Color(0.9, 0.2, 0.13))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	v.add_child(UIKit.rule())
	var mem: Array = GameData.world.get("memorial", [])
	var last: Dictionary = mem.back() if not mem.is_empty() else {}
	var who := UIKit.stencil("%s  ·  %s  ·  LEVEL %d" % [String(last.get("name", GameData.char_name)).to_upper(),
		String(GameData.BACKGROUNDS.get(last.get("background", "drifter"), {}).get("name", "Survivor")).to_upper(), int(last.get("level", 1))], 22, BONE)
	who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(who)
	var s := _body(v, 19, Color(0.93, 0.88, 0.8), HORIZONTAL_ALIGNMENT_CENTER)
	s.custom_minimum_size = Vector2(600, 0)
	s.text = "Killed by %s after %d day%s and %d kills." % [cause,
		int(last.get("days", 0)), "" if int(last.get("days", 0)) == 1 else "s", int(last.get("kills", 0))]
	var s2 := _body(v, 16, Color(0.8, 0.76, 0.68), HORIZONTAL_ALIGNMENT_CENTER)
	s2.custom_minimum_size = Vector2(600, 0)
	var curse: String = last.get("curse", "")
	if curse != "":
		s2.text = "You died carrying %s. Your body will rise. Kill what you became to get your gear back." % GameData.CURSE_NAMES.get(curse, curse)
		s2.add_theme_color_override("font_color", Color(0.95, 0.5, 0.55))
	else:
		s2.text = "Your body and everything you carried lie where you fell. Haven remembers you."
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	v.add_child(gap)
	# the same rusted slab the title and pause menus use, energized: the only way on
	var b1 := SlabButton.new("NEW SURVIVOR", Vector2(400, 60), {"primary": true, "font_size": 30, "seed": 0.44})
	b1.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b1.activated.connect(func(): GameData.show_title.emit())
	v.add_child(b1)
	# the last notice this survivor gets stands alone: no banner across its top edge
	if banner_tween != null and banner_tween.is_valid():
		banner_tween.kill()
	_banner_q.clear()
	_banner_busy = 0.0
	for n in [banner_plate, banner_title, banner_sub]:
		if n != null:
			(n as CanvasItem).modulate.a = 0.0
	death.visible = true
	# timed sequence: red closes in, the plate slams down, the record fades up, button last
	for c in [who, s, s2, b1]:
		(c as Control).modulate.a = 0.0
	var bg: ColorRect = death.get_child(0)
	bg.color = Color(0.07, 0.0, 0.0, 0.0)
	pc.modulate.a = 0.0
	pc.resized.connect(func(): pc.pivot_offset = pc.size * 0.5)
	var tw := create_tween()
	tw.tween_property(bg, "color:a", 0.8, 0.45)
	tw.parallel().tween_property(pc, "scale", Vector2.ONE, 0.26).from(Vector2(1.35, 1.35)).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_IN).set_delay(0.1)
	tw.parallel().tween_property(pc, "modulate:a", 1.0, 0.18).set_delay(0.1)
	tw.tween_callback(func():
		SFX.play("slam", -8.0, 0.8)
		flash_screen(Color(0.6, 0.04, 0.0, 0.35), 0.5))
	tw.tween_interval(0.3)
	tw.tween_property(who, "modulate:a", 1.0, 0.3)
	tw.parallel().tween_property(s, "modulate:a", 1.0, 0.35).set_delay(0.12)
	tw.parallel().tween_property(s2, "modulate:a", 1.0, 0.35).set_delay(0.24)
	tw.tween_property(b1, "modulate:a", 1.0, 0.3).set_delay(0.15)
	tw.tween_callback(func(): b1.grab_focus())

# ================= events =================
func _on_message(text: String, col: Color) -> void:
	# an empty message clears the line: fade out, never show an empty plate
	if text.strip_edges() == "":
		if msg_tween:
			msg_tween.kill()
		msg_tween = create_tween().set_parallel(true)
		msg_tween.tween_property(msg_row, "modulate:a", 0.0, 0.2)
		msg_tween.tween_property(msg_plate, "modulate:a", 0.0, 0.25)
		return
	msg.text = text
	# the call's colour only tints the lettering: dim or cool calls (night warnings) are
	# lifted towards bone so they read on the plate
	var lum := col.r * 0.3 + col.g * 0.59 + col.b * 0.11
	msg.add_theme_color_override("font_color", col.lerp(Color(0.97, 0.94, 0.86), 0.7 if lum < 0.82 else 0.3))
	# red-ish calls are danger, amber-ish warnings, the rest plain notices
	var kind := 0
	if col.r > 0.75 and col.g < 0.62 and col.b < 0.55:
		kind = 2
	elif col.r > 0.8 and col.g >= 0.62 and col.b < 0.5:
		kind = 1
	msg_icon.kind = kind
	msg_icon.queue_redraw()
	# darkened plates: the lettering, not the rust, carries the message
	msg_plate.art.modulate = [Color(0.55, 0.55, 0.52), Color(0.72, 0.64, 0.5), Color(0.85, 0.47, 0.4)][kind]
	var w := msg.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 16.0 + 10.0 + 44.0
	w = clampf(w, 180.0, 900.0)
	msg_plate.set_plate_size(Vector2(w, 42))
	_anchor(msg_plate, Control.PRESET_CENTER, Vector2(-w * 0.5, MSG_Y))
	if msg_tween:
		msg_tween.kill()
	msg_tween = create_tween()
	msg_tween.set_parallel(true)
	msg_tween.tween_property(msg_row, "modulate:a", 1.0, 0.1)
	msg_tween.tween_property(msg_plate, "modulate:a", 1.0, 0.1)
	msg_tween.tween_property(msg_row, "modulate:a", 0.0, 0.6).set_trans(Tween.TRANS_SINE).set_delay(2.7)
	msg_tween.tween_property(msg_plate, "modulate:a", 0.0, 0.7).set_trans(Tween.TRANS_SINE).set_delay(2.7)

# Big centre-top notices queue (never cut each other off or stack back to back) and
# hold ~2.5 s; mid-fight they come up smaller and shorter so the upper view stays clear.
func _on_banner(title: String, sub: String, col: Color) -> void:
	if _intro_fold(title, sub, col):
		return
	_queue_banner(title, sub, col)

# A new survivor's first seconds raise three notices at once (the arrival, Day One's first
# step, "HAVEN discovered"). They are folded into one: the road's name over who steps out
# and the first thing to do, so the player reads one plate and knows where to go.
func _intro_fold(title: String, sub: String, col: Color) -> bool:
	if sub.contains("steps out of the bunkhouse"):
		_intro_arrive = [title, sub, col]
		if _intro_wait < 0.0:
			_intro_wait = 0.3
		_intro_quiet = 8.0
		return true
	if GameData.world.is_empty():
		return false
	# Journey.begin()'s greeting: the pinned step, untouched, announced before or as play starts
	var o := Journey.objective()
	if not o.is_empty() and title == String(o.name) and sub == String(o.text):
		_intro_goal = [title, sub, col]
		if _intro_wait < 0.0:
			_intro_wait = 0.3
		_intro_quiet = 8.0
		return true
	# home ground is not a find: the XP still pops by the reticle
	if _intro_quiet > 0.0 and sub.begins_with("Discovered") and title.to_upper() == "HAVEN":
		return true
	return false

func _tick_intro(delta: float) -> void:
	_intro_quiet = maxf(0.0, _intro_quiet - delta)
	if _intro_wait < 0.0 or not GameData.is_captured():
		return
	_intro_wait -= delta
	if _intro_wait >= 0.0:
		return
	_intro_wait = -1.0
	_intro_quiet = 6.0
	var g := _intro_goal
	var ar := _intro_arrive
	_intro_goal = []
	_intro_arrive = []
	if g.is_empty() and not ar.is_empty():
		_queue_banner(String(ar[0]), String(ar[1]), ar[2] as Color)
	elif ar.is_empty() and not g.is_empty():
		_queue_banner(String(g[0]), String(g[1]), g[2] as Color)
	elif not g.is_empty():
		var who := String(ar[1])
		var cut := who.find(". Day ")
		if cut > 0:
			who = who.substr(0, cut + 1)
		_queue_banner(String(g[0]), "%s  First: %s." % [who, String(g[1])], g[2] as Color)

func _queue_banner(title: String, sub: String, col: Color) -> void:
	for q in _banner_q:
		if String(q[0]) == title:
			return
	# the tab menu and the station screens cover the whole view: a notice raised under one
	# (a step finished by pressing COOK, by opening the stash...) waits until it closes
	var held := _banner_held()
	if _banner_busy > 0.0 or held:
		# Haven's pay-out goes to the head of the line and is never crowded out
		if title == "HAVEN PAYS OUT":
			_banner_q.push_front([title, sub, col])
		elif _banner_q.size() < (5 if held else 3):
			_banner_q.append([title, sub, col])
		return
	_play_banner(title, sub, col)

func _banner_held() -> bool:
	return menu != null and menu.visible

func _tick_banner(delta: float) -> void:
	_combat_t = maxf(0.0, _combat_t - delta)
	_tick_intro(delta)
	if _banner_held():
		# a notice that had barely come up when the menu dropped over it plays again afterwards
		if _banner_busy > 0.0 and not _banner_cur.is_empty() and _banner_age < 1.3:
			if banner_tween != null and banner_tween.is_valid():
				banner_tween.kill()
			for n in [banner_plate, banner_title, banner_sub]:
				(n as CanvasItem).modulate.a = 0.0
			_banner_q.push_front(_banner_cur)
			_banner_cur = []
			_banner_busy = 0.0
		_banner_age += delta
		_banner_busy = maxf(0.0, _banner_busy - delta)
		return
	_banner_age += delta
	_tick_finale(delta)
	if _banner_busy > 0.0:
		_banner_busy = maxf(0.0, _banner_busy - delta)
	elif not _banner_q.is_empty():
		var q: Array = _banner_q.pop_front()
		_play_banner(String(q[0]), String(q[1]), q[2] as Color)

# Day One's finale is a moment, not a line of text: once "THE WASTELAND IS OPEN" has been read,
# the Journal opens (once) on the four roads so the player picks one.
func _tick_finale(delta: float) -> void:
	if _finale_t < 0.0:
		return
	_finale_t -= delta
	if _finale_t > 0.0:
		return
	# not mid-fight, not from the driver's seat, not over the pause or death screens: wait it out
	if _combat_t > 0.0 or not GameData.alive or not GameData.is_captured() or get_tree().paused or player == null or player.in_vehicle != null:
		_finale_t = 0.0
		return
	_finale_t = -1.0
	if Journey.dayone_done() and not bool((GameData.stats.get("journal_seen", {}) as Dictionary).get("roads", false)):
		menu.open_journal()

func _play_banner(title: String, sub: String, col: Color) -> void:
	var fight := _combat_t > 0.0
	var pay_n := 0
	var hold := 1.9 if fight else 2.5
	var s := 0.66 if fight else 1.0
	if title == "THE WASTELAND IS OPEN":
		hold = 3.2
		s = 1.0
		_finale_t = hold + 0.5
	elif title == "HAVEN PAYS OUT":
		# sized to what is being paid: a few shards is a small plate and a couple of coins, a
		# real haul (150 or more, or gear with it) is the full plate, a flash and a long count
		var rx := RegEx.create_from_string("(\\d+) shards")
		var rm := rx.search(sub)
		pay_n = int(rm.get_string(1)) if rm != null else 0
		var big := pay_n >= 150 or sub.contains(",")
		hold = 3.6 if big else 2.4
		s = 1.08 if big else 0.8
		if big:
			_glint(Color(0.6, 1.0, 0.5), 0.12, 0.7)
	_banner_busy = hold + 0.75
	_banner_cur = [title, sub, col]
	_banner_age = 0.0
	# scaled about the plate's top centre, so the small fight version tucks up under the compass
	banner_plate.pivot_offset = Vector2(420, 0)
	banner_plate.scale = Vector2(s, s)
	banner_sub.pivot_offset = Vector2(370, -74)
	banner_sub.scale = Vector2(s, s)
	banner_title.text = title.to_upper()
	banner_title.add_theme_color_override("font_color", col.lightened(0.12))
	banner_sub.text = sub
	banner_title.modulate.a = 0.0
	banner_sub.modulate.a = 0.0
	banner_title.pivot_offset = Vector2(500, -10)
	banner_title.scale = Vector2(1.14, 1.14) * s
	if banner_tween:
		banner_tween.kill()
	banner_tween = create_tween()
	banner_tween.set_parallel(true)
	# plate and title come up together (an empty plate never shows), the title settling in scale
	banner_tween.tween_property(banner_plate, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_SINE)
	banner_tween.tween_property(banner_title, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_SINE)
	banner_tween.tween_property(banner_title, "scale", Vector2(s, s), 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	banner_tween.tween_property(banner_sub, "modulate:a", 1.0, 0.22).set_delay(0.04)
	# hold, then letters out first and the plate after them (explicit delays: a chained
	# interval followed by set_parallel would start the fade with the hold)
	banner_tween.tween_property(banner_title, "modulate:a", 0.0, 0.45).set_trans(Tween.TRANS_SINE).set_delay(hold)
	banner_tween.tween_property(banner_sub, "modulate:a", 0.0, 0.4).set_trans(Tween.TRANS_SINE).set_delay(hold)
	# the plate goes with its lettering (a bare slab never hangs on its own), sliding up as it goes
	banner_tween.tween_property(banner_plate, "modulate:a", 0.0, 0.45).set_trans(Tween.TRANS_SINE).set_delay(hold)
	if pay_n > 0:
		_pay_count(pay_n, sub)

func _on_damage(amount: float, _src: String, from: Vector3) -> void:
	dmg_pulse = minf(1.0, dmg_pulse + amount / 25.0)
	_combat_t = 5.0
	if from == Vector3.INF or player == null:
		return
	var to := from - player.global_position
	var bearing := atan2(to.x, -to.z)
	# a hit within ~45 degrees of a live marker feeds that one (it grows and darkens)
	# instead of starting a new sliver; at most two markers at once
	var pick = null
	var best := deg_to_rad(45.0)
	for a in arcs:
		var d := absf(wrapf(bearing - float(a.bearing), -PI, PI))
		if float(a.t) > 0.0 and d < best:
			best = d
			pick = a
	if pick == null:
		pick = arcs[0]
		for a in arcs:
			if float(a.t) < float(pick.t):
				pick = a
		pick.k = 0.0
	pick.k = minf(1.0, float(pick.k) + 0.25 + amount / 40.0)
	pick.t = 1.0
	pick.from = from
	pick.bearing = bearing

func _on_died(cause: String) -> void:
	if menu != null:
		menu.close()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var t := create_tween()
	t.tween_interval(1.6)
	t.tween_callback(func(): _show_death(cause))

# Pickup feed: icon + name on a dark strip, slides in from the left, fades out.
func _on_pick(e: Dictionary) -> void:
	var id: String = e.get("id", "")
	var unique := ItemDB.is_unique(id)
	var col: Color = ItemDB.rarity_color(int(e.get("rarity", 0))) if unique else Color(0.95, 0.92, 0.82)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(440, 28)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed.add_child(holder)
	# a strip of label-maker tape with the rarity painted down its edge
	var strip := PanelContainer.new()
	var sb: StyleBoxTexture = UITheme.sb_tag.duplicate()
	sb.content_margin_left = 4
	sb.content_margin_right = 12
	sb.content_margin_top = 2
	sb.content_margin_bottom = 3
	strip.add_theme_stylebox_override("panel", sb)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(strip)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_child(row)
	var edge := ColorRect.new()
	edge.color = Color(col.r, col.g, col.b, 0.92) if unique else Color(0.62, 0.6, 0.52, 0.7)
	edge.custom_minimum_size = Vector2(4, 0)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(edge)
	var ic := TextureRect.new()
	ic.texture = ItemDB.icon(e)
	ic.custom_minimum_size = Vector2(54, 24) if IconArt.is_render(id) else Vector2(26, 26)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(ic)
	var l := _lbl(row, 17, col)
	l.add_theme_constant_override("outline_size", 4)
	var cnt := int(e.get("count", 1))
	var t := ItemDB.display_name(e)
	if cnt > 1:
		t += "  ×%d" % cnt
	l.text = t
	if unique:
		var tag := _stencil(row, 14, Color(0.78, 0.76, 0.68))
		tag.text = "LV %d  %s" % [int(e.get("level", 1)), String(ItemDB.RARITY_NAMES[int(e.get("rarity", 0))]).to_upper()]
		tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if GameData.is_upgrade(e):
			var upl := _stencil(row, 14, Color(0.72, 1.0, 0.5))
			upl.text = "▲ UPGRADE"
			upl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if int(e.get("rarity", 0)) >= 2:
			_find_show(e)
	strip.position.x = -36.0
	strip.modulate.a = 0.0
	var tw := strip.create_tween()
	tw.tween_property(strip, "position:x", 0.0, 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(strip, "modulate:a", 1.0, 0.14)
	tw.tween_interval(3.4)
	tw.tween_property(strip, "modulate:a", 0.0, 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(holder.queue_free)
	_feed_trim()

# ---------------- timed consume feedback ----------------
# The item pops in big, bites disappear in step with the chomp SFX, then the
# stat flashes stagger in — the "well timed" eating moment.
func _on_item_used(id: String) -> void:
	var def := ItemDB.get_def(id)
	var t: String = def.get("type", "")
	if not t in ["food", "drink", "med", "cure"]:
		return
	if def.is_empty():
		return
	# big item icon, center-bottom
	var icon := TextureRect.new()
	icon.texture = IconArt.eat_frame(id, 0)
	icon.custom_minimum_size = Vector2(120, 120)
	icon.size = Vector2(120, 120)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.set_anchors_preset(Control.PRESET_CENTER)
	icon.position = Vector2(-60, 96)
	icon.pivot_offset = Vector2(60, 60)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(icon)
	icon.scale = Vector2(0.6, 0.6)
	icon.modulate.a = 0.0
	var tw := icon.create_tween()
	tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(icon, "scale", Vector2.ONE, 0.16)
	tw.parallel().tween_property(icon, "modulate:a", 1.0, 0.1)
	# bite steps timed to extra chomps (the first chomp already played in use_item)
	tw.tween_interval(0.16)
	tw.tween_callback(func():
		icon.texture = IconArt.eat_frame(id, 1)
		if t in ["food", "drink"]:
			SFX.play("eat" if t == "food" else "drink", -8.0, 1.15)
		icon.scale = Vector2(1.06, 1.06))
	tw.tween_interval(0.18)
	tw.tween_callback(func():
		icon.texture = IconArt.eat_frame(id, 2)
		if t in ["food", "drink"]:
			SFX.play("eat" if t == "food" else "drink", -9.0, 0.95))
	tw.tween_interval(0.16)
	tw.parallel().tween_property(icon, "position:y", 58.0, 0.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(icon, "modulate:a", 0.0, 0.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(icon.queue_free)
	# staggered stat flashes above the vitals drum
	var lines: Array = []
	if GameData.form == "vampire" and float(def.get("blood", 0.0)) > 0.0:
		lines.append(["+%d BLOOD" % int(float(def.get("blood", 0.0))), Color(0.9, 0.2, 0.24)])
	else:
		if float(def.get("hunger", 0.0)) != 0.0:
			lines.append(["%s%d FOOD" % ["+" if float(def.hunger) > 0 else "", int(float(def.hunger))], Color(0.97, 0.76, 0.36)])
		if float(def.get("thirst", 0.0)) != 0.0:
			lines.append(["%s%d WATER" % ["+" if float(def.thirst) > 0 else "", int(float(def.thirst))], Color(0.5, 0.78, 1.0)])
		if float(def.get("hp", 0.0)) > 0.0:
			lines.append(["+%d HP" % int(float(def.hp)), Color(0.5, 0.97, 0.48)])
		if float(def.get("warm", 0.0)) > 0.0:
			lines.append(["WARM +%d°" % int(float(def.warm)), Color(1.0, 0.62, 0.32)])
		if float(def.get("rads", 0.0)) > 0.0:
			lines.append(["+%d RADS" % int(float(def.rads)), Color(0.5, 1.0, 0.58)])
		if def.has("stamina"):
			lines.append(["ENERGIZED", Color(0.92, 0.92, 0.45)])
	if float(def.get("warm", 0.0)) > 0.0:
		flash_screen(Color(1.0, 0.75, 0.35, 0.35), 0.7)
	var base_y := -ToxicBarrel.SIZE.y - (66.0 if skill_chip.visible else 34.0)
	for i in mini(lines.size(), 5):
		var line: Array = lines[i]
		var l := _stencil(root, 22, line[1])
		l.text = line[0]
		l.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		l.position = Vector2(40, base_y - i * 28)
		l.pivot_offset = Vector2(0, 12)
		l.modulate.a = 0.0
		var lt := l.create_tween()
		lt.tween_interval(0.5 + i * 0.13)
		lt.tween_property(l, "modulate:a", 1.0, 0.08)
		lt.parallel().tween_property(l, "scale", Vector2(1.0, 1.0), 0.14).from(Vector2(0.8, 0.8)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		lt.tween_interval(0.9)
		lt.tween_property(l, "modulate:a", 0.0, 0.45)
		lt.parallel().tween_property(l, "position:y", base_y - 12.0 - i * 28, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		lt.tween_callback(l.queue_free)

var _xp_tw: Tween
var _xp_sum := 0
func _on_xp(amount: int) -> void:
	# rapid gains stack into one rising number instead of flickering
	_xp_sum = (_xp_sum if xp_pop.modulate.a > 0.05 else 0) + amount
	xp_pop.text = "+%d XP" % _xp_sum
	xp_pop.modulate.a = 1.0
	xp_pop.pivot_offset = Vector2(0, 12)
	xp_pop.scale = Vector2(1.25, 1.25)
	xp_pop.offset_top = -30.0
	xp_pop.offset_bottom = -20.0
	if _xp_tw and _xp_tw.is_valid():
		_xp_tw.kill()
	_xp_tw = xp_pop.create_tween()
	_xp_tw.tween_property(xp_pop, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_xp_tw.tween_interval(0.7)
	_xp_tw.tween_property(xp_pop, "modulate:a", 0.0, 0.45).set_trans(Tween.TRANS_SINE)
	_xp_tw.parallel().tween_property(xp_pop, "offset_top", -40.0, 0.45).set_trans(Tween.TRANS_SINE)
	_xp_tw.parallel().tween_property(xp_pop, "offset_bottom", -30.0, 0.45).set_trans(Tween.TRANS_SINE)

func on_hit(info: Dictionary) -> void:
	_combat_t = 5.0
	cross.hit(bool(info.get("head", false)), bool(info.get("kill", false)), float(info.get("dmg", 0.0)))

func _refresh_quests() -> void:
	if quest_box == null:
		return
	for c in quest_box.get_children():
		quest_box.remove_child(c)
		c.queue_free()
	# a curse in the blood is a job of its own, at the top of the plate until it is cured (or it
	# wins): what it is, how long is left, what cures it and where to get that
	if GameData.curse != "" and not GameData.turned and GameData.alive:
		var cred := Color(1.0, 0.42, 0.46)
		var cid := GameData.cure_item()
		var ch := _stencil(quest_box, 15, cred)
		ch.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		ch.text = "INFECTED  ·  %s  %d%%" % [String(GameData.CURSE_NAMES[GameData.curse]), int(GameData.curse_progress)]
		var c1 := _stencil(quest_box, 14, Color(0.96, 0.92, 0.84))
		c1.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		c1.text = "%s  ·  ~%d MIN LEFT" % [String(ItemDB.get_def(cid).get("name", "?")).to_upper(), GameData.curse_minutes_left()]
		var c2 := _stencil(quest_box, 13, Color(0.72, 1.0, 0.5) if GameData.count_item(cid) > 0 else Color(0.95, 0.76, 0.4))
		c2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		if GameData.count_item(cid) > 0:
			c2.text = "IN YOUR PACK: USE IT"
		else:
			c2.text = String({"rot": "MAGS HAS ONE  ·  OR A PHARMACY", "wolf": "BREW SILVERLEAF  ·  OR MAGS", "vampire": "MAGS  ·  OR A LAB CABINET"}.get(GameData.curse, ""))
		var cgap := Control.new()
		cgap.custom_minimum_size = Vector2(0, 6)
		cgap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		quest_box.add_child(cgap)
	var h := _stencil(quest_box, 13, Color(0.7, 0.82, 0.5))
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.text = "SIDE JOBS  ·  BOUNTIES"
	for q in GameData.world.get("quests", []):
		var qd := GameData.quest_def(q.id)
		if qd.is_empty():
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.alignment = BoxContainer.ALIGNMENT_END
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		quest_box.add_child(row)
		var done: bool = q.done
		var l := _lbl(row, 14, Color(0.72, 1.0, 0.5) if done else Color(0.84, 0.81, 0.73))
		l.text = String(qd.name)
		var r := _stencil(row, 13, Color(0.72, 1.0, 0.5) if done else Color(0.9, 0.72, 0.34))
		r.text = "CLAIM AT HAVEN" if done else "%d/%d" % [mini(int(q.progress), int(qd.goal)), int(qd.goal)]
		r.custom_minimum_size = Vector2(34, 0)
		r.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

func flash_screen(col: Color, dur: float) -> void:
	flash_col = col
	flash_k = 1.0
	var t := create_tween()
	t.tween_property(self, "flash_k", 0.0, dur)

# ================= per frame =================
func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	var captured := GameData.is_captured()
	var menu_open := menu != null and menu.visible
	var k := 1.0 - exp(-delta * 14.0)
	# under the pause screen the passing notices step aside; its scrim dims the rest
	var pause_look := get_tree().paused and not menu_open and not death.visible
	if pause_look != _pause_look:
		_pause_look = pause_look
		for n in [banner_plate, banner_title, banner_sub, zone_tape, msg_plate, msg_row, feed]:
			(n as CanvasItem).visible = not pause_look
	_tick_banner(delta)
	_update_fx(delta)
	_update_crosshair(captured and not menu_open, delta)
	_update_vitals(delta)
	_update_weapon()
	_update_compass()
	_update_boss(delta)
	_update_skill_chip()
	if not _find_pending.is_empty() and not menu_open:
		var fp := _find_pending
		_find_pending = {}
		_find_show(fp)
	_update_arcs(delta)
	# interact prompt: text swaps instantly, the plate and letters fade
	var want := (_dev_prompt if _dev_prompt != "" else player.interact_text) if not menu_open else ""
	if want != "":
		# "[E]  Trade" -> keycap "E" + "Trade"; anything else is shown as plain text
		var glyph := ""
		var txt := want
		var ci := want.find("]")
		if want.begins_with("[") and ci > 1:
			glyph = want.substr(1, ci - 1)
			txt = want.substr(ci + 1).strip_edges()
		if txt != prompt.text or glyph != _prompt_glyph:
			prompt.text = txt
			_prompt_glyph = glyph
			prompt_key.visible = glyph != ""
			(prompt_key.get_child(0) as Label).text = glyph
			var tw := prompt.get_theme_font("font").get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x
			if glyph != "":
				tw += WastelandArt.font_header().get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 28.0
			_prompt_w = clampf(tw + 52.0, 160.0, 700.0)
			prompt_plate.set_plate_size(Vector2(_prompt_w, 50))
			_prompt_y = -1.0
	_prompt_a = lerpf(_prompt_a, 1.0 if want != "" else 0.0, k)
	prompt_row.modulate.a = _prompt_a
	prompt_plate.modulate.a = _prompt_a
	# the prompt sits under the reticle and steps down when the ammo call-out needs the room
	if _prompt_a > 0.01 or hold_bar.visible:
		var py := PROMPT_Y
		var wb := cross.warn_bottom()
		if wb > 0.0:
			py = maxf(py, wb + 14.0)
		var ny := py if _prompt_y < 0.0 else lerpf(_prompt_y, py, k)
		if absf(ny - _prompt_y) > 0.2:
			_prompt_y = ny
			_anchor(prompt_plate, Control.PRESET_CENTER, Vector2(-_prompt_w * 0.5, ny))
			prompt_row.offset_top = ny + 12.0
			prompt_row.offset_bottom = ny + 22.0
			hold_bar.offset_top = ny + 40.0
			hold_bar.offset_bottom = ny + 45.0
	# XP pops ride right of the reticle, clear of a wide pellet ring
	if xp_pop.modulate.a > 0.01:
		var xl := maxf(34.0, cross.extent() + 12.0)
		if absf(xp_pop.offset_left - xl) > 0.5:
			xp_pop.offset_left = xl
			xp_pop.offset_right = xl + 160.0
	_update_objective(delta)
	var hp := player.interact_hold_progress()
	hold_bar.visible = hp > 0.0
	hold_bar.value = hp * 100.0
	var v = player.in_vehicle
	var info: Dictionary = {}
	if v != null:
		info = v.hud_info()
	elif _dev_car:
		info = {"speed": 64.0, "fuel": 12.0, "hp": 0.62}
	_car_a = lerpf(_car_a, 1.0 if not info.is_empty() else 0.0, k)
	car_box.visible = _car_a > 0.02
	car_plate.visible = _car_a > 0.02
	car_box.modulate.a = _car_a
	car_plate.modulate.a = _car_a
	if not info.is_empty():
		car_speed.text = "%d km/h" % int(info.speed)
		for pr in [[car_fuel, clampf(float(info.fuel) / 100.0, 0.0, 1.0)], [car_hull, clampf(float(info.hp), 0.0, 1.0)]]:
			var g: UIKit.StatBar = pr[0]
			var kf: float = pr[1]
			if absf(g.value - kf) > 0.002:
				g.value = kf
				g.queue_redraw()
				(g.get_meta("readout") as Label).text = "%d%%" % int(round(kf * 100.0))
				(g.get_meta("readout") as Label).add_theme_color_override("font_color", RED.lightened(0.2) if kf < 0.2 else BONE)
		car_plate.set_alert(1.0 if float(info.fuel) < 15.0 or float(info.hp) < 0.25 else 0.0)
	scope.visible = player.scoped() and not menu_open
	if scope.visible:
		_layout_scope()
	if world != null and world.zone_name != _last_zone:
		_last_zone = world.zone_name
		var names := {"haven": "HAVEN — SAFE", "wild": "THE WASTES", "forest": "PINEWOOD", "downtown": "DOWNTOWN", "mall": "GALLERIA UNDER", "sublevel": "SERVICE LEVEL", "raider": "SCRAPJAW TERRITORY", "military": "CAMP HALBERD", "lab": "BLACK SITE"}
		# the zone name drops in under the compass on a strip of stencilled tape
		zone_lbl.text = "%s   ·   LV %d" % [names.get(_last_zone, _last_zone.to_upper()), World.ZONE_LEVEL.get(_last_zone, 1)]
		zone_lbl.add_theme_color_override("font_color", Color(0.06, 0.2, 0.03) if _last_zone == "haven" else UIKit.INK)
		_zone_t = 3.6
		if _zone_tw and _zone_tw.is_valid():
			_zone_tw.kill()
		zone_tape.offset_top = 66.0
		zone_tape.offset_bottom = 66.0
		zone_tape.modulate.a = 0.0
		_zone_tw = zone_tape.create_tween()
		_zone_tw.set_parallel(true)
		_zone_tw.tween_property(zone_tape, "offset_top", 80.0, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_zone_tw.tween_property(zone_tape, "offset_bottom", 80.0, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_zone_tw.tween_property(zone_tape, "modulate:a", 1.0, 0.18)
		_zone_tw.chain().tween_interval(2.6)
		_zone_tw.chain().tween_property(zone_tape, "modulate:a", 0.0, 0.7).set_trans(Tween.TRANS_SINE)
	_zone_t = maxf(0.0, _zone_t - delta)

func _layout_scope() -> void:
	var vp := root.get_viewport_rect().size
	var side := minf(vp.x, vp.y)
	var x0 := (vp.x - side) * 0.5
	for c in scope.get_children():
		if c is ColorRect:
			var r := c as ColorRect
			match int(r.get_meta("side")):
				0: r.position = Vector2(0, 0); r.size = Vector2(x0 + 1, vp.y)
				1: r.position = Vector2(x0 + side - 1, 0); r.size = Vector2(x0 + 2, vp.y)
				_: r.size = Vector2.ZERO

func _update_fx(delta: float) -> void:
	dmg_pulse = maxf(0.0, dmg_pulse - delta * 1.6)
	var hp_k := GameData.hp / maxf(1.0, GameData.hp_max())
	var low := clampf((0.45 - hp_k) / 0.45, 0.0, 1.0)
	var cold := clampf((36.0 - GameData.body_temp) / 2.5, 0.0, 1.0)
	var sick := clampf(GameData.poison / 60.0, 0.0, 1.0)
	# low health: the red closes in on a heartbeat that quickens as you bleed out
	var beat := 0.0
	if low > 0.0 and GameData.alive:
		_beat_t += delta * (1.1 + low * 1.3)
		var ph := fposmod(_beat_t, 1.0)
		beat = exp(-pow((ph - 0.08) / 0.05, 2.0)) + 0.6 * exp(-pow((ph - 0.3) / 0.06, 2.0))
	var bleed_on := (low > 0.0 and GameData.alive) or dmg_pulse > 0.02
	bleed.visible = bleed_on
	if bleed_on:
		bleed_mat.set_shader_parameter("amt", low if GameData.alive else 0.0)
		bleed_mat.set_shader_parameter("beat", beat)
		bleed_mat.set_shader_parameter("hit", dmg_pulse)
	# the readout throbs with the same heartbeat
	hp_label.pivot_offset = hp_label.size * Vector2(0.5, 0.6)
	hp_label.scale = Vector2.ONE * (1.0 + beat * low * 0.07)
	fx_mat.set_shader_parameter("vignette", 0.35 + low * 0.4 + beat * low * 0.12 + (0.3 if player.scoped() else 0.0))
	fx_mat.set_shader_parameter("desat", low * 0.7 + (0.35 if GameData.form == "zombie" else 0.0))
	fx_mat.set_shader_parameter("red", low * 0.5 + beat * low * 0.5 + dmg_pulse * 0.5)
	fx_mat.set_shader_parameter("aberration", dmg_pulse * 1.2 + low * 0.3 + beat * low * 0.35 + sick * 0.6)
	fx_mat.set_shader_parameter("frost", cold * 0.8)
	fx_mat.set_shader_parameter("wobble", sick + (0.4 if GameData.curse == "rot" and GameData.curse_progress > 70.0 and not GameData.turned else 0.0))
	var tint := Color(1, 1, 1)
	var tint_amt := 0.0
	var lift := 0.0
	match GameData.form:
		"wolf":
			tint = Color(1.0, 0.7, 0.4); tint_amt = 0.35; lift = 0.18
		"vampire":
			tint = Color(1.0, 0.45, 0.5); tint_amt = 0.3 if GameData.is_night() else 0.15
			lift = 0.25 if GameData.is_night() else 0.0
		"zombie":
			tint = Color(0.7, 0.95, 0.6); tint_amt = 0.35
	if sick > 0.0:
		tint = tint.lerp(Color(0.75, 1.0, 0.55), sick * 0.5)
		tint_amt = maxf(tint_amt, sick * 0.3)
	if GameData.burning_sun and GameData.form == "vampire":
		tint = Color(1.0, 0.6, 0.3)
		tint_amt = 0.5
	fx_mat.set_shader_parameter("tint", tint)
	fx_mat.set_shader_parameter("tint_amt", tint_amt)
	fx_mat.set_shader_parameter("lift", lift)
	fx_mat.set_shader_parameter("flash", flash_k)
	fx_mat.set_shader_parameter("flash_color", flash_col)

func _update_crosshair(show: bool, delta: float) -> void:
	var gun := player.vm_mode == "gun" and not player.wstats.is_empty()
	var vis := show and player.in_vehicle == null and not player.scoped() and GameData.alive
	var k := 1.0 - exp(-delta * 26.0)
	var ads := player.ads_t
	var vp := root.get_viewport_rect().size
	var px := tan(deg_to_rad(player.current_spread())) / tan(deg_to_rad(player.cam.fov * 0.5)) * vp.y * 0.5
	var sprint = player.get("sprint_blend")
	var sprint_k := clampf(float(sprint), 0.0, 1.0) if sprint != null else 0.0
	# a shell-by-shell reload drops to "ready" between shells (and autofire can cut in), so the
	# RELOAD call stays down for a beat after the last shell instead of flashing between them
	if player.act == "reload" or bool(player.get("_auto_reload")):
		_reload_hold = 0.35
	else:
		_reload_hold = maxf(0.0, _reload_hold - delta)
	var reloading := _reload_hold > 0.0
	var wid := String(player.winst.get("id", "")) if gun else ""
	# the shape follows the weapon class; a new shape eases in instead of popping
	var st := "melee" if player.vm_mode == "melee" else "dot"
	if gun:
		st = {"pistol": "pistol", "revolver": "pistol", "smg": "smg", "shotgun": "shotgun", "sniper": "sniper",
			"lmg": "lmg", "crossbow": "bow"}.get(wid, "rifle")
	if st != cross.style:
		cross.style = st
		cross.alpha = 0.0
	cross.gap = lerpf(cross.gap, clampf(px, 4.0, 170.0) if gun else 6.0, k)
	# the ticks fold away while aiming, sprinting or reloading; the markers never hide
	var lines_a := 0.0
	if vis:
		lines_a = clampf(1.0 - ads * 1.7, 0.0, 1.0) * (1.0 - sprint_k * 0.85) * (0.25 if reloading else 1.0) if gun else 0.9
	cross.alpha = lerpf(cross.alpha, lines_a, k)
	cross.dot_alpha = lerpf(cross.dot_alpha, (1.0 if (ads < 0.5 or not gun) else 0.0) if vis else 0.0, k)
	var hot: bool = player.aim_assist.target != null and GameData.input_mode == "pad" and gun
	cross.tint = cross.tint.lerp(Color(1.0, 0.72, 0.55) if hot else Color(1, 1, 1), k)
	var ap := player.act_progress()
	cross.reload = ap if (vis and ap >= 0.0 and player.act in ["reload", "use"]) else -1.0
	cross.master = 1.0 if (show and player.in_vehicle == null and GameData.alive) else 0.0
	# ammo call-out under the reticle: amber when the mag runs low, red when it's dry
	cross.warn = 0
	if reloading:
		cross._warn_a = 0.0     # the reload ring is the answer: drop the call at once, no fade
	if gun and vis and not reloading and player.act != "swap_in" and player.act != "swap_out":
		var ammo := int(player.winst.get("ammo", 0))
		var mag := player._mag_size()
		if ammo <= 0:
			cross.warn = 2
			cross.warn_text = "RELOAD  [%s]" % InputSetup.glyph("reload") if player._reserve() > 0 else "NO AMMO"
		elif mag >= 4 and ammo <= mag / 4:
			cross.warn = 1
			cross.warn_text = "LOW AMMO"
	cross.tick(delta)

func _chip(text: String, col: Color, icon_name := "") -> void:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.015, 0.02, 0.014, 0.78)
	sb.border_color = Color(col.r, col.g, col.b, 0.75)
	sb.set_border_width_all(0)
	sb.border_width_left = 2
	sb.content_margin_left = 5
	sb.content_margin_right = 6
	sb.content_margin_top = 0
	sb.content_margin_bottom = 1
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chips.add_child(p)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(row)
	if icon_name != "":
		var ic := TextureRect.new()
		ic.texture = IconArt.status_icon(icon_name)
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.custom_minimum_size = Vector2(15, 15)
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(ic)
	var l := _stencil(row, 14, col)
	l.add_theme_constant_override("outline_size", 3)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.text = text
	# pulse when the reading changes vs the last refresh
	var idx := chips.get_child_count() - 1
	if _chip_old.has(idx) and String(_chip_old[idx]) != text:
		p.pivot_offset = p.size * 0.5
		p.scale = Vector2(1.16, 1.16)
		var tw := p.create_tween()
		tw.tween_property(p, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_chip_prev[idx] = text

var _chip_prev := {}
var _chip_old := {}
var _chip_sig := ""

# Colour override only when it changes: every override call re-themes the label.
func _set_col(l: Control, col: Color) -> void:
	if l.get_meta("_col", Color(-1, -1, -1)) != col:
		l.set_meta("_col", col)
		l.add_theme_color_override("font_color", col)

func _update_vitals(delta: float) -> void:
	var mx := GameData.hp_max()
	barrel.set_vitals(GameData.hp / maxf(1.0, mx), player.stamina / Player.STAMINA_MAX)
	# the number rolls toward the real value instead of snapping
	if _hp_shown < 0.0:
		_hp_shown = GameData.hp
	_hp_shown = lerpf(_hp_shown, GameData.hp, 1.0 - exp(-delta * 12.0))
	if absf(_hp_shown - GameData.hp) < 0.5:
		_hp_shown = GameData.hp
	hp_label.text = str(int(ceil(_hp_shown)))
	hp_max_lbl.text = "/ %d" % int(mx)
	var low := GameData.hp <= mx * 0.3
	_set_col(hp_label, Color(1.0, 0.36, 0.26) if low else Color(0.92, 0.95, 0.8))
	# shards roll up to what was just paid instead of snapping
	if _shards_shown < 0.0 or absf(GameData.shards - _shards_shown) > 5000.0:
		_shards_shown = GameData.shards
	_shards_shown = move_toward(_shards_shown, GameData.shards, maxf(30.0, absf(GameData.shards - _shards_shown) * 2.2) * delta)
	level_lbl.text = "LV %d    ✦ %d" % [GameData.level, int(round(_shards_shown))]
	xp_bar.max_value = maxf(1.0, GameData.xp_needed())
	xp_bar.value = lerpf(xp_bar.value, GameData.xp, 1.0 - exp(-delta * 8.0))
	noise_meter.set_level(Hearing.player_noise, delta)
	_chip_t -= delta
	if _chip_t > 0.0:
		return
	_chip_t = 0.3
	# work out the chip line first; the controls are only rebuilt when it reads differently
	var spec: Array = []
	if GameData.form == "vampire":
		spec.append(["BLOOD %d" % int(GameData.blood), Color(0.95, 0.24, 0.28) if GameData.blood > 25.0 else Color(1.0, 0.4, 0.3), "blood"])
	elif GameData.form != "zombie":
		spec.append(["FOOD %d" % int(GameData.hunger), Color(0.97, 0.78, 0.38) if GameData.hunger > 25.0 else Color(1.0, 0.36, 0.3), "food"])
		spec.append(["WATER %d" % int(GameData.thirst), Color(0.5, 0.78, 1.0) if GameData.thirst > 25.0 else Color(1.0, 0.36, 0.3), "water"])
	var bt := GameData.body_temp
	var tc := Color(0.84, 0.92, 0.86)
	var tt := "%.1f°" % bt
	if bt < 35.5:
		tc = Color(0.58, 0.82, 1.0)
		tt += " COLD" if bt > 34.0 else " FREEZING"
	elif bt > 38.5:
		tc = Color(1.0, 0.58, 0.32)
		tt += " HOT"
	spec.append([tt, tc, "temp"])
	var d := GameData.derived()
	spec.append(["%.1f/%.0f KG" % [float(d.weight), float(d.carry)], Color(1.0, 0.4, 0.3) if d.encumbered else Color(0.8, 0.8, 0.76), "weight"])
	if GameData.poison > 0.0:
		spec.append(["SICK", Color(0.68, 0.97, 0.32), "sick"])
	if GameData.curse != "":
		var cn: String = {"rot": "ROT", "wolf": "WOLF", "vampire": "VAMPIRE"}[GameData.curse]
		if GameData.turned:
			spec.append(["%s · TURNED" % cn, Color(0.95, 0.34, 0.48), "curse"])
		else:
			spec.append(["%s %d%%" % [cn, int(GameData.curse_progress)], Color(0.95, 0.38, 0.52), "curse"])
	if player.wet:
		spec.append(["WET", Color(0.55, 0.74, 1.0), "wet"])
	if GameData.buffs.has("tough"):
		spec.append(["TOUGH", Color(0.92, 0.92, 0.52), "tough"])
	# the cure job on the side-jobs plate follows the curse (its percentage, the minutes left)
	var csig := ""
	if GameData.curse != "" and not GameData.turned:
		csig = "%s|%d|%d|%d" % [GameData.curse, int(GameData.curse_progress), GameData.curse_minutes_left(), GameData.count_item(GameData.cure_item())]
	if csig != _cure_sig:
		_cure_sig = csig
		_refresh_quests()
	var sig := str(spec)
	if sig == _chip_sig:
		return
	_chip_sig = sig
	for c in chips.get_children():
		c.queue_free()
		chips.remove_child(c)
	_chip_old = _chip_prev.duplicate()
	_chip_prev.clear()
	for s in spec:
		_chip(s[0], s[1], s[2])

func _update_weapon() -> void:
	var e := player.winst
	if player.vm_mode == "melee" or e.is_empty():
		var m := GameData.melee_weapon()
		var rc: Color = ItemDB.rarity_color(int(m.get("rarity", 0)))
		wpn_name.text = ItemDB.display_name(m).to_upper()
		_set_col(wpn_name, rc)
		wpn_sub.text = "LV %d  %s" % [int(m.get("level", 1)), String(ItemDB.RARITY_NAMES[int(m.get("rarity", 0))]).to_upper()]
		wpn_mode.text = "MELEE  ·  %s SWING" % InputSetup.glyph("fire")
		_set_sil(String(m.get("id", "")))
		ammo_lbl.text = "--"
		_set_col(ammo_lbl, Color(0.56, 0.76, 0.4))
		reserve_lbl.text = ""
		can.set_weapon(0, 0, rc, true)
		_ammo_shown = -1
	else:
		var rc2: Color = ItemDB.rarity_color(int(e.get("rarity", 0)))
		wpn_name.text = ItemDB.display_name(e).to_upper()
		_set_col(wpn_name, rc2)
		wpn_sub.text = "LV %d  %s" % [int(e.get("level", 1)), String(ItemDB.RARITY_NAMES[int(e.get("rarity", 0))]).to_upper()]
		wpn_mode.text = String(player.wstats.get("mode", "")).to_upper()
		_set_sil(String(e.get("id", "")))
		var ammo := int(e.get("ammo", 0))
		ammo_lbl.text = str(ammo)
		var mag := player._mag_size()
		_set_col(ammo_lbl, Color(1.0, 0.4, 0.3) if ammo <= mag / 4 else Color(0.78, 1.0, 0.48))
		reserve_lbl.text = "/ %d" % player._reserve()
		var ak := String(player.wstats.get("ammo", ""))
		can.set_weapon(ammo, mag, rc2, false, 1 if ak == "ammo_12g" else (2 if ak == "bolts" else 0))
		# the count kicks when a round leaves or a fresh magazine lands
		if _ammo_shown >= 0 and ammo != _ammo_shown:
			ammo_lbl.pivot_offset = ammo_lbl.size * Vector2(1.0, 0.6)
			ammo_lbl.scale = Vector2(1.1, 1.1) if ammo < _ammo_shown else Vector2(1.22, 1.22)
		_ammo_shown = ammo
	ammo_lbl.scale = ammo_lbl.scale.lerp(Vector2.ONE, 1.0 - exp(-get_process_delta_time() * 18.0))
	var ap := player.act_progress()
	can.set_action(ap if ap >= 0.0 and player.act in ["reload", "use"] else -1.0)
	# the gear line counts through the pack: a few times a second is plenty
	_gear_t -= get_process_delta_time()
	if _gear_t <= 0.0:
		_gear_t = 0.25
		var heals := GameData.count_item("bandage") + GameData.count_item("medkit")
		gear_lbl.text = "%s  %s ×%d      %s  HEAL ×%d" % [InputSetup.glyph("throw"), ItemDB.get_def(GameData.throwable).get("name", "").to_upper(), GameData.count_item(GameData.throwable), InputSetup.glyph("heal"), heals]

func _set_sil(id: String) -> void:
	if id == _sil_id:
		return
	_sil_id = id
	wpn_sil.texture = IconArt.silhouette(id) if id != "" else null
	# a fresh stencil sprays on: quick fade and a small settle
	wpn_sil.pivot_offset = wpn_sil.size * 0.5
	wpn_sil.scale = Vector2(1.08, 1.08)
	wpn_sil.self_modulate.a = 0.0
	var tw := wpn_sil.create_tween().set_parallel(true)
	tw.tween_property(wpn_sil, "self_modulate:a", 1.0, 0.18)
	tw.tween_property(wpn_sil, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _update_compass() -> void:
	var yaw := player.global_rotation.y
	if player.in_vehicle != null:
		yaw = (player.in_vehicle as Vehicle).cam.global_rotation.y
	var heading := fposmod(-rad_to_deg(yaw), 360.0)
	compass_plate.set_heading(heading)
	var cards: Array = []
	for pr in [[0, "N"], [45, "NE"], [90, "E"], [135, "SE"], [180, "S"], [225, "SW"], [270, "W"], [315, "NW"]]:
		var dx := _compass_x(float(pr[0]), heading)
		if dx > -900.0:
			cards.append([dx, pr[1], int(pr[0])])
	# pins: [x, kind (0 unknown, 1 known, 2 haven), priority, colour]; the POI nearest the
	# heading is "named" and gets the tag under the strip
	var pins: Array = []
	var named := ""
	var named_title := ""
	var named_d := 0.0
	var named_known := false
	if world != null:
		var best := 10.0
		for poi in world.pois:
			var to: Vector3 = (poi.pos as Vector3) - player.global_position
			var dist := to.length()
			if dist >= 600.0:
				continue
			var bearing := fposmod(rad_to_deg(atan2(to.x, -to.z)), 360.0)
			var off := absf(wrapf(bearing - heading, -180.0, 180.0))
			var known := GameData.discovered.has(poi.id)
			if off < best and dist > 25.0:
				best = off
				named = poi.id
				named_title = String(poi.title)
				named_d = dist
				named_known = known
			var px := _compass_x(bearing, heading)
			if px > -900.0:
				pins.append([px, 1 if known else 0, 2 if known else 1, Color(1.0, 0.76, 0.3) if known else Color(0.78, 0.78, 0.72), String(poi.id)])
		var hv := World.HAVEN - player.global_position
		if hv.length() > 30.0:
			var hx := _compass_x(fposmod(rad_to_deg(atan2(hv.x, -hv.z)), 360.0), heading)
			if hx > -900.0:
				pins.append([hx, 2, 3, Color(0.55, 1.0, 0.62), "haven"])
	for p in pins:
		if String(p[4]) == named:
			p[2] = 4
	# the pinned step's marker: always on the strip, shoved to the edge with an arrow when
	# the place is off to the side or behind
	compass.obj_x = -1.0
	if _obj_pos != Vector3.INF and not _obj.is_empty() and not _obj_hold:
		var ov := _obj_pos - player.global_position
		if Vector2(ov.x, ov.z).length() > 7.0:
			var od := wrapf(fposmod(rad_to_deg(atan2(ov.x, -ov.z)), 360.0) - heading, -180.0, 180.0)
			compass.obj_x = clampf(300.0 + od / 75.0 * 300.0, 22.0, 578.0)
			compass.obj_edge = 0 if absf(od) <= 69.5 else (-1 if od < 0.0 else 1)
			compass.obj_col = _obj.color
	compass.set_marks(cards, pins)
	_update_poi_tag(named, named_title, named_d, named_known)
	var t := GameData.time_of_day()
	var hh := int(t)
	var mm := int((t - hh) * 60.0)
	var night := GameData.is_night()
	var phase := "NIGHT" if night else ("DAWN" if t < 7.5 else ("DUSK" if t >= 18.0 else "DAYLIGHT"))
	var ct := "DAY %d  ·  %02d:%02d  ·  %s" % [GameData.day(), hh, mm, phase]
	var cc := Color(0.62, 0.78, 1.0) if night else Color(0.92, 0.9, 0.76)
	if GameData.is_siege_night() and t > 18.0:
		ct += "  ·  SIEGE NIGHT"
		cc = Color(1.0, 0.42, 0.3)
	clock_lbl.text = ct          # one assignment: the label only re-shapes when the minute turns
	_set_col(clock_lbl, cc)

# Strip x (0..600) of a bearing, or -999 when it is off the 150 degree window.
func _compass_x(bearing: float, heading: float) -> float:
	var diff := wrapf(bearing - heading, -180.0, 180.0)
	if absf(diff) > 74.0:
		return -999.0
	return 300.0 + diff / 75.0 * 300.0

# The tag under the compass: the POI you are facing, its distance in 10 m steps. It
# yields the slot to the zone tape while that is up.
func _update_poi_tag(id: String, title: String, dist: float, known: bool) -> void:
	var k := 1.0 - exp(-get_process_delta_time() * 10.0)
	var want := id != "" and _zone_t <= 0.0 and not _pause_look
	if id != "":
		var d10 := int(round(dist / 10.0)) * 10
		if id != _poi_named or d10 != _poi_dist:
			_poi_named = id
			_poi_dist = d10
			poi_tag_lbl.text = "%s  ·  %d M" % [title.to_upper(), d10]
			poi_tag_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.5) if known else BONE)
			poi_tag_icon.kind = 1 if known else 0
			poi_tag_icon.col = Color(1.0, 0.76, 0.3) if known else Color(0.78, 0.78, 0.72)
			poi_tag_icon.queue_redraw()
	_poi_a = lerpf(_poi_a, 1.0 if want else 0.0, k)
	poi_tag.modulate.a = _poi_a
	poi_tag.visible = _poi_a > 0.02

func _update_arcs(delta: float) -> void:
	var ring := root.get_viewport_rect().size.y * 0.40
	for a in arcs:
		var n: TextureRect = a.node
		if float(a.t) <= 0.0:
			n.visible = false
			continue
		a.t = maxf(0.0, float(a.t) - delta)
		var to: Vector3 = (a.from as Vector3) - player.global_position
		var local := player.global_transform.basis.inverse() * to
		var ang := atan2(local.x, -local.z)
		# punches in from a little further out, bright and large, then settles, dries and fades
		var fresh := clampf((float(a.t) - 0.75) / 0.25, 0.0, 1.0)
		var k := float(a.k)
		var r := ring * (1.0 + fresh * 0.07)
		var sz := n.texture.get_size()
		var c := Vector2(sin(ang), -cos(ang)) * r
		n.offset_left = c.x - sz.x * 0.5
		n.offset_top = c.y - sz.y * 0.5
		n.offset_right = c.x + sz.x * 0.5
		n.offset_bottom = c.y + sz.y * 0.5
		n.pivot_offset = sz * 0.5
		n.rotation = ang
		n.scale = Vector2.ONE * (0.78 + 0.22 * k) * (1.0 + fresh * 0.12)
		# fresh it reads plainly; it settles to a translucent stain and is gone in a second
		n.modulate = Color(1.0 + fresh * 0.4, 1.0 + fresh * 0.15, 1.0 + fresh * 0.1, clampf(float(a.t) * 1.6, 0.0, 1.0) * (0.5 + 0.18 * k + 0.32 * fresh))
		n.visible = true

# ================= drawn widgets =================
# Crosshair + hit / kill markers + reload ring + ammo warning, one drawn control.
# The shape follows the weapon class and the gap is the real cone (current_spread)
# plus a short kick per shot. All state is eased by the HUD and stepped with
# tick(); nothing here snaps.
class Reticle extends Control:
	var style := "rifle"          # rifle | lmg | smg | pistol | shotgun | sniper | bow | melee | dot
	var gap := 8.0
	var alpha := 0.0
	var dot_alpha := 0.0
	var master := 1.0
	var tint := Color(1, 1, 1)
	var reload := -1.0
	var warn := 0                 # 0 none · 1 low ammo · 2 empty
	var warn_text := ""
	var _warn_a := 0.0
	var _warn_y := 44.0           # top of the ammo call-out, eased to clear the shape above it
	var _kick := 0.0
	var _reload_a := 0.0
	var _reload_k := 0.0
	var _hit_t := 0.0
	var _hit_dur := 0.28
	var _hit_col := Color(1, 1, 1)
	var _hit_dmg := 0.0
	var _kill := false
	var _head := false
	var _master_a := 0.0
	const OUT := Color(0.0, 0.0, 0.0, 0.72)
	const WHITE := Color(0.96, 0.95, 0.9)

	# each shot throws the ticks out a little; tick() reels them back in
	func fired() -> void:
		_kick = minf(_kick + 5.0, 12.0)

	func hit(head: bool, kill: bool, dmg := 0.0) -> void:
		# a kill always wins over a body hit landing in the same frame
		if _hit_t > 0.0 and _kill and not kill:
			return
		_hit_t = 1.0
		_kill = kill
		_head = head
		_hit_dmg = dmg
		_hit_dur = 0.55 if kill else (0.36 if head else 0.26)
		_hit_col = Color(0.97, 0.22, 0.13) if kill else (Color(1.0, 0.8, 0.24) if head else WHITE)

	func tick(delta: float) -> void:
		_hit_t = maxf(0.0, _hit_t - delta / _hit_dur)
		var k := 1.0 - exp(-delta * 18.0)
		_master_a = lerpf(_master_a, master, k)
		_reload_a = lerpf(_reload_a, 1.0 if reload >= 0.0 else 0.0, k)
		if reload >= 0.0:
			_reload_k = reload if _reload_k > reload + 0.02 else lerpf(_reload_k, reload, 1.0 - exp(-delta * 30.0))
		_kick *= exp(-delta * 15.0)
		_warn_a = lerpf(_warn_a, 1.0 if warn > 0 else 0.0, 1.0 - exp(-delta * 10.0))
		_warn_y = lerpf(_warn_y, clampf(extent() + 11.0, 30.0, WARN_MAX), 1.0 - exp(-delta * 12.0))
		queue_redraw()

	# How far from the centre the current shape reaches (px), so text placed around the
	# reticle (ammo call-out, prompt, XP pops) can ride clear of a wide pellet ring.
	func extent() -> float:
		var g := gap + _kick
		match style:
			"shotgun": return g + 7.0
			"sniper": return g + 3.0
			"pistol": return g + 10.0
			"smg", "lmg": return g + 12.0
			"bow": return g + 18.0
			"melee": return 9.0
			"dot": return 3.0
		return g + 11.0

	# Bottom edge of the ammo call-out below the centre, or 0 while it is hidden.
	func warn_bottom() -> float:
		return _warn_y + 19.0 if _warn_a * _master_a > 0.05 and warn_text != "" else 0.0

	func _o(c: Color) -> Color:
		return Color(OUT.r, OUT.g, OUT.b, OUT.a * c.a)

	# axis-aligned tick: pixel-crisp rect with a 1 px dark rim
	func _bar(r: Rect2, col: Color) -> void:
		draw_rect(r.grow(1.0), _o(col))
		draw_rect(r, col)

	func _seg(a: Vector2, b: Vector2, w: float, col: Color) -> void:
		draw_line(a, b, _o(col), w + 2.0, true)
		draw_line(a, b, col, w, true)

	func _arc(r: float, a0: float, a1: float, w: float, col: Color, n := 24) -> void:
		draw_arc(Vector2.ZERO, r, a0, a1, n, _o(col), w + 2.0, true)
		draw_arc(Vector2.ZERO, r, a0, a1, n, col, w, true)

	func _draw() -> void:
		var a := alpha * _master_a
		var col := Color(tint.r * WHITE.r, tint.g * WHITE.g, tint.b * WHITE.b, 0.94 * a)
		var g: float = round(gap + _kick)
		if a > 0.01:
			match style:
				"shotgun":
					# four arcs hugging the pellet circle, side ticks on its rim
					var r := g + 4.0
					for i in 4:
						var mid := PI * 0.25 + i * PI * 0.5
						_arc(r, mid - 0.42, mid + 0.42, 2.0, col, 10)
					_bar(Rect2(-r - 6.0, -1.0, 5.0, 2.0), col)
					_bar(Rect2(r + 1.0, -1.0, 5.0, 2.0), col)
				"sniper":
					# hip-firing a bolt gun: just the cone, faint
					_arc(g + 2.0, 0.0, TAU, 1.0, Color(col.r, col.g, col.b, col.a * 0.6), 40)
				"pistol":
					# open-top sight picture: left, right and a post below
					_bar(Rect2(-g - 9.0, -1.0, 9.0, 2.0), col)
					_bar(Rect2(g, -1.0, 9.0, 2.0), col)
					_bar(Rect2(-1.0, g, 2.0, 9.0), col)
				"smg":
					# short ticks plus corner brackets riding the spray
					_bar(Rect2(-g - 6.0, -1.0, 6.0, 2.0), col)
					_bar(Rect2(g, -1.0, 6.0, 2.0), col)
					_bar(Rect2(-1.0, -g - 6.0, 2.0, 6.0), col)
					_bar(Rect2(-1.0, g, 2.0, 6.0), col)
					var c := g * 0.72 + 5.0
					for sx in [-1.0, 1.0]:
						for sy in [-1.0, 1.0]:
							var p := Vector2(sx * c, sy * c)
							_seg(p, p - Vector2(sx * 4.0, 0.0), 1.5, Color(col.r, col.g, col.b, col.a * 0.7))
							_seg(p, p - Vector2(0.0, sy * 4.0), 1.5, Color(col.r, col.g, col.b, col.a * 0.7))
				"bow":
					# side ticks and a drop ladder for the bolt's arc
					_bar(Rect2(-g - 10.0, -1.0, 10.0, 2.0), col)
					_bar(Rect2(g, -1.0, 10.0, 2.0), col)
					for i in 3:
						var hw := 6.0 - i * 1.5
						_bar(Rect2(-hw, g + 3.0 + i * 6.0, hw * 2.0, 2.0), Color(col.r, col.g, col.b, col.a * (1.0 - i * 0.25)))
				"melee":
					# a small open diamond: where the swing lands
					var r2 := 7.0
					for i in 4:
						var a0 := i * PI * 0.5
						var p0 := Vector2(cos(a0), sin(a0)) * r2
						var p1 := Vector2(cos(a0 + PI * 0.5), sin(a0 + PI * 0.5)) * r2
						_seg(p0.lerp(p1, 0.18), p0.lerp(p1, 0.82), 1.6, col)
				"dot":
					pass
				_:
					# rifles: four ticks; the LMG's are long and chunky
					var heavy := style == "lmg"
					var ln := 12.0 if heavy else 10.0
					var w := 3.0 if heavy else 2.0
					var o := -1.0
					_bar(Rect2(-g - ln, o, ln, w), col)
					_bar(Rect2(g, o, ln, w), col)
					_bar(Rect2(o, -g - ln, w, ln), col)
					_bar(Rect2(o, g, w, ln), col)
		var da := dot_alpha * _master_a
		if da > 0.01:
			_bar(Rect2(-1.0, -1.0, 2.0, 2.0), Color(col.r, col.g, col.b, 0.96 * da))
		# reload / use ring: a dark track with notches, filling clockwise from the top
		if _reload_a > 0.01:
			var ra := _reload_a * _master_a
			var rr := 26.0
			draw_arc(Vector2.ZERO, rr, 0.0, TAU, 56, Color(0.02, 0.02, 0.015, 0.6 * ra), 6.0, true)
			draw_arc(Vector2.ZERO, rr, -PI * 0.5, -PI * 0.5 + TAU * clampf(_reload_k, 0.0, 1.0), 56, Color(0.62, 0.97, 0.3, ra), 3.0, true)
			for i in 8:
				var an := -PI * 0.5 + i * TAU / 8.0
				var dn := Vector2(cos(an), sin(an))
				draw_line(dn * (rr - 3.0), dn * (rr + 3.0), Color(0.0, 0.0, 0.0, 0.7 * ra), 1.0)
			var head_a := -PI * 0.5 + TAU * clampf(_reload_k, 0.0, 1.0)
			draw_circle(Vector2(cos(head_a), sin(head_a)) * rr, 2.6, Color(0.85, 1.0, 0.6, ra))
		# hit marker: snaps in wide, closes, fades; heads ring gold, kills burst red
		if _hit_t > 0.0:
			var t := 1.0 - _hit_t
			var pop := exp(-t * 10.0)
			var fade := clampf(_hit_t / 0.4, 0.0, 1.0)
			var r0 := 7.0 + pop * 7.0 + (2.0 if _kill else 0.0)
			var ln2 := (12.0 if _kill else (9.0 if _head else 7.0)) + clampf(_hit_dmg / 45.0, 0.0, 3.0)
			# kills strike white-hot for a beat, then cool to red
			var hc := _hit_col.lerp(Color(1.0, 0.95, 0.85), pop * 0.7 if _kill else 0.0)
			hc.a = fade
			for i in 4:
				var ang := PI * 0.25 + i * PI * 0.5
				var d := Vector2(cos(ang), sin(ang))
				_seg(d * r0, d * (r0 + ln2), 3.0 if _kill else 2.0, hc)
			if _kill:
				var rb := 18.0 + t * 34.0
				var ba := clampf(1.0 - t * 1.5, 0.0, 1.0)
				for i in 4:
					var d2 := Vector2(cos(i * PI * 0.5), sin(i * PI * 0.5))
					_seg(d2 * rb, d2 * (rb + 7.0), 2.0, Color(1.0, 0.32, 0.18, ba))
				draw_arc(Vector2.ZERO, 12.0 + t * 26.0, 0.0, TAU, 40, Color(1.0, 0.3, 0.16, ba * 0.45), 2.0, true)
			elif _head:
				draw_arc(Vector2.ZERO, r0 + ln2 + 4.0, 0.0, TAU, 32, Color(1.0, 0.82, 0.25, fade * pop), 1.5, true)
		# ammo warning under the reticle
		var wa := _warn_a * _master_a
		if wa > 0.01 and warn_text != "":
			var f := WastelandArt.font_header()
			var fs := 15
			var tw := f.get_string_size(warn_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var pos := Vector2(round(-tw * 0.5), round(_warn_y + f.get_ascent(fs)))
			var wc := Color(1.0, 0.36, 0.24) if warn == 2 else Color(0.98, 0.72, 0.2)
			var pulse := (0.7 + 0.3 * sin(Time.get_ticks_msec() * 0.011)) if warn == 2 else 1.0
			# a dark slot behind the letters so the call reads over fire and muzzle flash
			var plate := Rect2(-tw * 0.5 - 9.0, _warn_y - 2.0, tw + 18.0, f.get_height(fs) + 4.0)
			draw_rect(plate, Color(0.015, 0.014, 0.01, 0.62 * wa))
			draw_rect(Rect2(plate.position.x, plate.end.y - 2.0, plate.size.x, 2.0), Color(wc.r, wc.g, wc.b, 0.55 * wa))
			draw_string_outline(f, pos, warn_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0.0, 0.0, 0.0, 0.85 * wa))
			draw_string(f, pos, warn_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(wc.r, wc.g, wc.b, wa * pulse))

# Compass pins, drawn rather than typed so every icon has the same size and weight:
# kind 0 an unexplored POI (hollow diamond), 1 a discovered one (filled), 2 Haven
# (a little shelter). r is the half-size in px.
static func draw_pin(ci: CanvasItem, c: Vector2, kind: int, col: Color, a: float, r: float) -> void:
	var dark := Color(0.01, 0.02, 0.01, 0.92 * a)
	var cc := Color(col.r, col.g, col.b, a)
	if kind == 3:
		draw_objective(ci, c, col, a, r, 99)      # the bare pin, no lamp (plate header)
		return
	var pts: PackedVector2Array
	if kind == 2:
		pts = PackedVector2Array([c + Vector2(0, -r * 1.2), c + Vector2(r * 1.1, -r * 0.12), c + Vector2(r * 0.78, -r * 0.12),
			c + Vector2(r * 0.78, r * 0.95), c + Vector2(-r * 0.78, r * 0.95), c + Vector2(-r * 0.78, -r * 0.12), c + Vector2(-r * 1.1, -r * 0.12)])
	else:
		pts = PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)])
	var loop := pts.duplicate()
	loop.append(pts[0])
	if kind == 0:
		ci.draw_polyline(loop, dark, 4.2, true)
		ci.draw_polyline(loop, cc, 1.8, true)
		return
	ci.draw_polyline(loop, dark, 3.6, true)
	ci.draw_colored_polygon(pts, cc)
	if kind == 2:
		ci.draw_rect(Rect2(c + Vector2(-r * 0.24, r * 0.22), Vector2(r * 0.48, r * 0.73)), dark)          # doorway
	else:
		ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.62), c + Vector2(r * 0.5, -r * 0.06), c + Vector2(-r * 0.1, -r * 0.06)]), Color(1, 1, 1, 0.35 * a))

# The objective marker: a map pin (round head, point down) with a dark eye, in the road's
# colour. edge -1 / +1 adds chevrons pointing off that end of the compass.
static func draw_objective(ci: CanvasItem, c: Vector2, col: Color, a: float, r: float, edge: int) -> void:
	var dark := Color(0.01, 0.02, 0.01, 0.95 * a)
	var cc := Color(col.r, col.g, col.b, a)
	var hc := c + Vector2(0, -r * 0.35)
	var pts := PackedVector2Array()
	for i in 11:
		var t := deg_to_rad(145.0 + 250.0 * float(i) / 10.0)
		pts.append(hc + Vector2(cos(t), sin(t)) * r)
	pts.append(c + Vector2(0, r * 1.45))
	var loop := pts.duplicate()
	loop.append(pts[0])
	if edge != 99:
		ci.draw_circle(hc, r + 4.5, Color(col.r, col.g, col.b, 0.16 * a))      # a faint lamp behind it
	ci.draw_polyline(loop, dark, 4.0, true)
	ci.draw_colored_polygon(pts, cc)
	ci.draw_circle(hc, r * 0.42, dark)
	ci.draw_arc(hc, r * 0.72, deg_to_rad(200.0), deg_to_rad(290.0), 6, Color(1, 1, 1, 0.45 * a), 1.2, true)
	if absi(edge) == 1:
		var e := float(edge)
		for k in 2:
			var bx := c.x + e * (r + 4.0 + 5.0 * k)
			var ch := PackedVector2Array([Vector2(bx, c.y - 5.0), Vector2(bx + e * 4.5, c.y), Vector2(bx, c.y + 5.0)])
			ci.draw_polyline(ch, dark, 4.6, true)
			ci.draw_polyline(ch, cc, 2.2, true)

# Compass glass contents. Pins ride the upper lane, cardinals sit on the tick scale
# under them (RustPlate draws the ticks and the needle). Placement is by priority:
# the POI you face, then Haven, discovered, unexplored; a pin closer than 16 px to
# one already placed folds into it and shows as a count.
class CompassStrip extends Control:
	const PIN_Y := 12.0
	const CARD_Y := 28.0           # cardinal baseline, just above the 45 degree ticks
	var cards: Array = []          # [x, text, deg]
	var pins: Array = []           # placed: [x, kind, col, count, named]
	var obj_x := -1.0              # the Journey marker (< 0: none); it outranks every pin
	var obj_edge := 0              # -1 / +1: the place is off that end of the strip
	var obj_col := Color(1, 1, 1)

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true

	func set_marks(c: Array, raw: Array) -> void:
		cards = c
		raw.sort_custom(func(a, b):
			if int(a[2]) != int(b[2]):
				return int(a[2]) > int(b[2])
			return absf(float(a[0]) - 300.0) < absf(float(b[0]) - 300.0))
		pins.clear()
		for p in raw:
			# the objective marker owns its stretch of the lane
			if obj_x >= 0.0 and absf(float(p[0]) - obj_x) < (34.0 if obj_edge != 0 else 20.0):
				continue
			var merged := false
			for q in pins:
				if absf(float(q[0]) - float(p[0])) < 22.0:
					q[3] = int(q[3]) + 1
					merged = true
					break
			if not merged:
				pins.append([float(p[0]), int(p[1]), p[3], 1, int(p[2]) >= 4])
		queue_redraw()

	# marks dim toward the ends of the strip
	func _edge_a(x: float) -> float:
		return clampf(1.15 - absf(x - 300.0) / 300.0, 0.25, 1.0)

	func _draw() -> void:
		var f := WastelandArt.font_header()
		for c in cards:
			var x: float = c[0]
			var deg: int = c[2]
			var main := deg % 90 == 0
			var fs := 16 if main else 14
			var col := Color(0.74, 1.0, 0.42) if deg == 0 else (Color(0.93, 0.94, 0.84) if main else Color(0.72, 0.76, 0.64))
			var a := _edge_a(x)
			var w := f.get_string_size(c[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var pos := Vector2(round(x - w * 0.5), CARD_Y)
			draw_string_outline(f, pos, c[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0.01, 0.02, 0.01, 0.9 * a))
			draw_string(f, pos, c[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col.r, col.g, col.b, a))
		for p in pins:
			var x2: float = round(float(p[0]))
			var a2 := _edge_a(x2)
			GameHUD.draw_pin(self, Vector2(x2, PIN_Y), int(p[1]), p[2], a2, 6.5 if bool(p[4]) else 5.2)
			if int(p[3]) > 1:
				var t := str(int(p[3]))
				var tp := Vector2(x2 + 5.0, PIN_Y - 1.0)    # a superscript count on the pin's shoulder
				draw_string_outline(f, tp, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 3, Color(0.0, 0.0, 0.0, 0.9 * a2))
				draw_string(f, tp, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.93, 0.9, 0.8, a2))
		if obj_x >= 0.0:
			GameHUD.draw_objective(self, Vector2(round(obj_x), PIN_Y - 1.0), obj_col, 1.0, 7.2, obj_edge)

# Bearing arrow on the objective plate: points where the place is, relative to where you
# face (0 = dead ahead = up).
class DirArrow extends Control:
	var ang := 0.0
	var col := Color(1, 1, 1)
	func _init() -> void:
		custom_minimum_size = Vector2(18, 18)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var c := size * 0.5
		var pts := PackedVector2Array()
		for p: Vector2 in [Vector2(0, -8), Vector2(6.5, 6), Vector2(0, 2.5), Vector2(-6.5, 6)]:
			pts.append(c + p.rotated(ang))
		var loop := pts.duplicate()
		loop.append(pts[0])
		draw_polyline(loop, Color(0.01, 0.02, 0.01, 0.92), 3.6, true)
		draw_colored_polygon(pts, col.lightened(0.15))

# The same pin, standing alone (on the tag under the compass).
class PinIcon extends Control:
	var kind := 1
	var col := Color(1.0, 0.76, 0.3)
	func _init() -> void:
		custom_minimum_size = Vector2(16, 16)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		GameHUD.draw_pin(self, size * 0.5, kind, col, 1.0, 6.0)

# Lamp on the message plate: a toxic chevron for notices, an amber warning triangle,
# a dried-red disc for danger, each with its mark knocked out in dark ink.
class MsgIcon extends Control:
	var kind := 0
	func _init() -> void:
		custom_minimum_size = Vector2(18, 18)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var c := size * 0.5
		var ink := Color(0.05, 0.03, 0.02)
		match kind:
			1:
				var tri := PackedVector2Array([c + Vector2(0, -8.5), c + Vector2(9, 7.5), c + Vector2(-9, 7.5)])
				var loop := tri.duplicate()
				loop.append(tri[0])
				draw_polyline(loop, Color(0, 0, 0, 0.9), 3.0, true)
				draw_colored_polygon(tri, Color(0.98, 0.72, 0.2))
				draw_rect(Rect2(c + Vector2(-1.2, -3.5), Vector2(2.4, 6.0)), ink)
				draw_rect(Rect2(c + Vector2(-1.2, 4.0), Vector2(2.4, 2.2)), ink)
			2:
				draw_circle(c, 9.2, Color(0, 0, 0, 0.9))
				draw_circle(c, 8.0, Color(0.72, 0.1, 0.05))
				draw_circle(c + Vector2(-2, -2), 3.0, Color(1, 0.5, 0.4, 0.25))
				draw_rect(Rect2(c + Vector2(-1.3, -5.0), Vector2(2.6, 6.5)), ink)
				draw_rect(Rect2(c + Vector2(-1.3, 3.0), Vector2(2.6, 2.4)), ink)
			_:
				draw_polyline(PackedVector2Array([c + Vector2(-4, -6), c + Vector2(3, 0), c + Vector2(-4, 6)]), Color(0, 0, 0, 0.9), 5.0, true)
				draw_polyline(PackedVector2Array([c + Vector2(-4, -6), c + Vector2(3, 0), c + Vector2(-4, 6)]), Color(0.62, 0.97, 0.3), 2.4, true)

# Six-step noise gauge with a tiny caption: how far your racket carries.
class NoiseMeter extends Control:
	var level := 0.0
	func _init() -> void:
		custom_minimum_size = Vector2(80, 24)
		size = Vector2(80, 24)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_level(noise: float, delta: float) -> void:
		var target := clampf(noise / 90.0, 0.0, 1.0)
		# jumps up fast, bleeds off slowly: reads as a VU meter
		level = lerpf(level, target, 1.0 - exp(-delta * (30.0 if target > level else 4.0)))
		queue_redraw()

	func _draw() -> void:
		var font := WastelandArt.font_header()
		draw_string_outline(font, Vector2(0, 10), "NOISE", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 3, Color(0.02, 0.02, 0.015, 0.9))
		draw_string(font, Vector2(0, 10), "NOISE", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.78, 0.82, 0.7))
		var lit := int(ceil(level * 6.0 - 0.02))
		for i in 6:
			var r := Rect2(i * 12.0, 13.0, 10.0, 9.0)
			draw_rect(r.grow(1.0), Color(0, 0, 0, 0.75))
			var c := Color(0.16, 0.18, 0.15)
			if i < lit:
				# quiet bone -> amber -> loud red: the dead can hear the right end
				c = Color(0.86, 0.84, 0.72).lerp(Color(0.98, 0.72, 0.2), clampf(i / 3.0, 0.0, 1.0)) if i < 4 else Color(1.0, 0.32, 0.2)
			draw_rect(r, c)
			if i < lit:
				draw_rect(Rect2(r.position, Vector2(r.size.x, 2.0)), Color(1, 1, 1, 0.35))
