extends Node
# Headless gameplay smoke test. Run:
#   Godot_console.exe --headless --path . res://scenes/Test.tscn
# Drives the real game: builds the world, shoots, melees, reloads, slides, loots,
# cooks, gets cursed, drives, triggers a horde, dies (permadeath) and checks saves.

var passed := 0
var failed := 0
var main: Node

func check(name: String, ok: bool, detail := "") -> void:
	if ok:
		passed += 1
		print("SMOKETEST PASS: %s %s" % [name, detail])
	else:
		failed += 1
		print("SMOKETEST FAIL: %s %s" % [name, detail])

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

# The monster brain framework and its reference kind, the walker (scripts/MonsterBrain.gd,
# scripts/BrainUndead.gd): stages, awareness that takes time, stealth, knowledge instead of
# omniscience, calls between allies, the grab, the crawler, and the legacy path for other kinds.
func _brain_checks(w: World, p: Player) -> void:
	var hour: float = GameData.world.get("time", 12.0)
	GameData.world["time"] = 12.0
	var base := p.global_position
	for m in get_tree().get_nodes_in_group("monsters"):
		if (m as Monster).faction != "haven" and (m as Node3D).global_position.distance_to(base) < 60.0:
			m.queue_free()
	# Haven's tower guards reach this stretch of road: stand them down so they do not shoot the subjects
	var guards := get_tree().get_nodes_in_group("haven")
	for g in guards:
		g.set_physics_process(false)
	await frames(2)
	var north := Vector3(0, 0, -1)
	var at := func(off: Vector3) -> Vector3:
		var q := base + off
		return Vector3(q.x, w.height(q.x, q.z) + 0.3, q.z)
	p.look_at_yaw(base + north * 10.0)
	# --- a kind with a brain, a kind without
	var wa := w.spawn_monster("walker", at.call(north * 9.0), 1, {"idle": "stand"})
	wa.rotation.y = PI      # facing south, at the survivor
	# (phase 2 gave the runner its own brain: the legacy path is now reached by switching a kind
	# off the way RT_BRAIN_OFF=runner does)
	var off0 := MonsterBrain._off
	MonsterBrain._off = "runner"
	var ru := w.spawn_monster("runner", at.call(Vector3(40, 0, 0)), 1, {})
	MonsterBrain._off = off0
	check("brain: the walker has one, a kind switched off runs the legacy brain", wa.brain != null and ru.brain == null and wa.stage == "unaware" and ru.stage == "unaware" and wa.sense.has("sight"), "walker=%s runner=%s" % [str(wa.brain), str(ru.brain)])
	ru.queue_free()
	# --- awareness takes time: seen standing at 9 m it is not hunting at once, and is within seconds
	await frames(30)
	var early := wa.stage
	var took := 30
	while took < 420 and wa.stage != "hunting":
		await frames(6)
		took += 6
	check("brain: awareness takes time", early != "hunting" and wa.stage == "hunting" and wa.target == p and took >= 54, "after 0.5 s: %s, hunting after %.1f s" % [early, took / 60.0])
	wa.queue_free()
	await frames(2)
	# --- stealth: crouch-walking past an unaware walker at 6 m is not noticed; sprinting past is
	var wb := w.spawn_monster("walker", at.call(north * 6.0), 1, {"idle": "stand"})
	wb.rotation.y = PI
	p.global_position = at.call(Vector3(-6, 0, 0))
	p._set_stance("crouch")
	p.look_at_yaw(at.call(Vector3(6, 0, 0)))
	await frames(3)
	Input.action_press("move_forward")
	var peak := 0.0
	var crept := 0
	while crept < 420 and p.global_position.x < base.x + 5.5:
		await frames(2)
		crept += 2
		peak = maxf(peak, wb.awareness)
	Input.action_release("move_forward")
	var crept_x := p.global_position.x - base.x
	var crouch_ok := wb.stage == "unaware" and peak < float(wb.sense.sus) and crept_x > 4.0
	p._set_stance("stand")
	p.look_at_yaw(at.call(Vector3(-6, 0, 0)))
	await frames(3)
	Input.action_press("move_forward")
	Input.action_press("sprint")
	var ran := 0
	while ran < 240 and p.global_position.x > base.x - 5.5 and wb.stage == "unaware":
		await frames(2)
		ran += 2
	Input.action_release("move_forward")
	Input.action_release("sprint")
	await frames(30)
	check("brain: crouch-walking past at 6 m is not noticed, sprinting past is", crouch_ok and wb.stage != "unaware", "crept %.1f m: stage %s peak awareness %.2f; sprint: %s" % [crept_x, "unaware" if crouch_ok else "noticed", peak, wb.stage])
	# --- knowledge: it loses the survivor, goes to where it last saw them, mills about, gives up
	wb._engage(p)
	await frames(20)
	var seen_at := p.global_position
	p.global_position = at.call(Vector3(0, 0, 70))
	var went := 0
	while went < 900 and wb.stage != "searching":
		await frames(6)
		went += 6
	var search_ok := wb.stage == "searching" and wb.state == "chase" and wb.target == p and wb.known_pos.distance_to(seen_at) < 6.0 and wb.global_position.distance_to(seen_at) < 5.0 and not wb.sees_target
	var w_at := wb.global_position
	wb._search_t = 999.0
	await frames(120)      # (70 m off it thinks about once a second)
	check("brain: a hunter that loses the survivor goes to where it saw them, searches, gives up", search_ok and wb.stage == "unaware" and wb.target == null and wb.state == "wander", "searching after %.1f s, %.1f m from the last place seen; then %s" % [went / 60.0, w_at.distance_to(seen_at), wb.stage])
	wb.queue_free()
	p.global_position = base
	p.look_at_yaw(base + north * 10.0)
	await frames(3)
	# --- a groan draws a second walker that has not seen anything itself
	var w1 := w.spawn_monster("walker", at.call(north * 8.0), 1, {"idle": "stand"})
	w1.rotation.y = PI
	var w2 := w.spawn_monster("walker", at.call(north * 21.0), 1, {"idle": "stand"})
	w2.rotation.y = 0.0     # back turned, and too far to see a survivor standing still
	var drew := 0
	var alone := true
	while drew < 420 and w2.stage == "unaware":
		await frames(3)
		drew += 3
		if w1.stage == "unaware" and w2.stage != "unaware":
			alone = false
	check("brain: a groan draws a second walker", alone and w1.stage != "unaware" and w2.stage != "unaware" and w2.investigate_pos.distance_to(p.global_position) < 8.0, "first %s, second %s after %.1f s" % [w1.stage, w2.stage, drew / 60.0])
	w1.queue_free()
	w2.queue_free()
	await frames(2)
	# --- the grab: a wind-up tell, then held (slowed, bitten, a prompt), then a shove breaks it
	p.hold_immune_t = 0.0
	GameData.hp = GameData.hp_max()
	var wg := w.spawn_monster("walker", at.call(north * 1.5), 1, {"idle": "stand"})
	wg.rotation.y = PI
	await frames(2)
	wg._engage(p)
	var tell := 0
	var held_after := 0
	while held_after < 300 and p.held != wg:
		await get_tree().physics_frame
		held_after += 1
		if wg.windup > 0.0 and wg.windup_kind == "grab":
			tell += 1
	var hp_held := GameData.hp
	var slowed := p.held == wg and p.hold_slow < 0.5
	await frames(80)
	var prompt := p.interact_text
	var bitten := GameData.hp < hp_held and p.held == wg
	p._start_melee()
	var freed := p.held == null and wg.stagger > 0.0 and not p.can_be_held()
	check("brain: the walker's grab holds, bites and is shoved off", tell >= 30 and slowed and prompt.contains("SHOVE") and bitten and freed, "tell %d ticks, held after %.1f s, prompt '%s', hp %.0f -> %.0f, freed %s" % [tell, held_after / 60.0, prompt, hp_held, GameData.hp, str(freed)])
	# killing the holder lets go too
	if is_instance_valid(wg):
		wg.queue_free()
	await frames(50)
	p._end_act()
	p._restore_vm()
	p.hold_end()
	p.hold_immune_t = 0.0
	var wk := w.spawn_monster("walker", at.call(north * 1.5), 1, {"idle": "stand"})
	wk.rotation.y = PI
	await frames(2)
	wk._engage(p)
	var again := 0
	while again < 300 and p.held != wk:
		await get_tree().physics_frame
		again += 1
	var held2 := p.held == wk
	wk.take_hit({"dmg": 9999.0, "pos": wk.aim_point(false), "dir": north, "source": "player", "attacker": p})
	await frames(3)
	check("brain: a killed walker lets go", held2 and p.held == null, "held again %s" % str(held2))
	await frames(40)
	p._end_act()
	p._restore_vm()
	# --- the crawler: a crippled leg drops it; it stays alive, low and crawling
	var wc := w.spawn_monster("walker", at.call(north * 5.0), 1, {"idle": "stand"})
	await frames(4)
	wc.take_hit({"dmg": wc.hp_max * 0.4, "pos": wc.global_position + Vector3(0, 0.3, 0), "dir": north, "source": "player", "attacker": p, "head_mul": 1.5})
	await frames(70)
	check("brain: a leg-crippled walker becomes a crawler", is_instance_valid(wc) and not wc.dead and wc.desperate and bool(wc.mem.get("crawl", false)) and wc._low and wc.stage == "desperate" and wc.pose_k("crawl") > 0.5, "hp %.0f%% stage %s" % [wc.hp_frac() * 100.0 if is_instance_valid(wc) else 0.0, wc.stage if is_instance_valid(wc) else "?"])
	if is_instance_valid(wc):
		wc.queue_free()
	# --- kinds without a brain behave as before: a runner that sees the survivor chases at once
	var off1 := MonsterBrain._off
	MonsterBrain._off = "runner"
	var rl := w.spawn_monster("runner", at.call(north * 9.0), 1, {})
	MonsterBrain._off = off1
	rl.rotation.y = PI
	await frames(70)
	check("brain: a legacy kind still engages on sight", rl.brain == null and rl.state == "chase" and rl.target == p and rl.stage == "hunting", "%s / %s" % [rl.state, rl.stage])
	rl.queue_free()
	p.hold_end()
	p.hold_immune_t = 0.0
	GameData.hp = GameData.hp_max()
	GameData.world["time"] = hour
	for g in guards:
		if is_instance_valid(g):
			g.set_physics_process(true)
	await frames(2)

# The undead of phase 2 (scripts/BrainUndead.gd): the runner flanks, hits and runs, and tackles when
# it is nearly dead; the brute shields its head, charges and stuns itself on a wall; the screamer's
# inhale can be cut short and its call puts the dead in a frenzy; the bloater lobs gas, leaks from
# the belly, bursts when desperate and goes up when it is burned.
func _undead_checks(w: World, p: Player) -> void:
	var hour: float = GameData.world.get("time", 12.0)
	GameData.world["time"] = 12.0
	var god: bool = GameData._god
	GameData._god = true            # these read the brains' own counters, not the health bar
	var base := p.global_position
	for m in get_tree().get_nodes_in_group("monsters"):
		if (m as Monster).faction != "haven" and (m as Node3D).global_position.distance_to(base) < 70.0:
			m.queue_free()
	var guards := get_tree().get_nodes_in_group("haven")
	for g in guards:
		g.set_physics_process(false)
	await frames(2)
	var north := Vector3(0, 0, -1)
	var at := func(off: Vector3) -> Vector3:
		var q := base + off
		return Vector3(q.x, w.height(q.x, q.z) + 0.3, q.z)
	var settle := func() -> void:
		if p.stance != "stand":
			p._set_stance("stand")
		p.global_position = base
		p.velocity = Vector3.ZERO
		p.look_at_yaw(base + north * 10.0)
		p.hold_end()
		p.hold_immune_t = 0.0
		p.daze_t = 0.0
		p.daze_immune_t = 0.0
	var gas_near := func(pos: Vector3, r: float, min_radius: float) -> int:
		var n := 0
		for c in w.get_children():
			if c is FireZone and (c as FireZone).gas and (c as FireZone).radius >= min_radius and (c as Node3D).global_position.distance_to(pos) < r:
				n += 1
		return n
	var clear := func() -> void:
		for m in get_tree().get_nodes_in_group("monsters"):
			if (m as Monster).faction != "haven" and (m as Node3D).global_position.distance_to(base) < 70.0:
				m.queue_free()
		for c in w.get_children():
			if c is FireZone:
				c.queue_free()

	# ================= RUNNER =================
	# --- suspicious: it freezes dead still, then moves
	settle.call()
	p._set_stance("crouch")
	var rf := w.spawn_monster("runner", at.call(north * 13.0), 1, {})
	await frames(3)
	rf.notice(p.global_position)
	await frames(20)
	var froze := rf.stage == "suspicious" and rf.behaviour == "frozen"
	var still := 0.0
	for i in 50:
		await get_tree().physics_frame
		still = maxf(still, Vector2(rf.velocity.x, rf.velocity.z).length())
	var rf_at := rf.global_position
	await frames(120)
	check("undead: a suspicious runner freezes dead still, then goes to look", rf.brain != null and froze and still < 0.3 and rf.global_position.distance_to(rf_at) > 1.5, "frozen %s, top speed while frozen %.2f, then moved %.1f m (%s)" % [str(froze), still, rf.global_position.distance_to(rf_at), rf.behaviour])
	rf.queue_free()
	await frames(2)
	# --- hunting: round the side, one slash, away again
	settle.call()
	var ru := w.spawn_monster("runner", at.call(north * 16.0), 1, {})
	ru.rotation.y = PI
	await frames(2)
	ru._engage(p)
	var wide := 0.0
	var t := 0
	var slashed := false
	while t < 720 and not slashed:
		await get_tree().physics_frame
		t += 1
		if ru.global_position.distance_to(p.global_position) > 3.0:
			wide = maxf(wide, absf(ru.global_position.x - base.x))
		slashed = String(ru.mem.get("phase", "")) == "away"
	var far := 0.0
	var again := false
	for i in 95:
		await get_tree().physics_frame
		far = maxf(far, ru.global_position.distance_to(p.global_position))
		again = again or (ru.windup > 0.0 and ru.windup_kind == "melee")
	check("undead: the runner comes round the side, slashes once and backs off", slashed and wide > 2.5 and far > 4.5 and not again, "slashed after %.1f s, %.1f m off the straight line, then out to %.1f m, second slash inside 1.6 s: %s" % [t / 60.0, wide, far, str(again)])
	ru.queue_free()
	await frames(2)
	# --- desperate: a scream (the tell), a tackle, a short knock-down, and nothing follows for free
	settle.call()
	var rt := w.spawn_monster("runner", at.call(north * 10.0), 1, {})
	rt.rotation.y = PI
	await frames(2)
	rt._engage(p)
	rt.take_hit({"dmg": rt.hp_max * 0.7, "pos": rt.aim_point(false), "dir": north, "source": "player", "attacker": p, "head_mul": 1.0})
	var tell := 0
	t = 0
	while t < 480 and p.daze_t <= 0.0:
		await get_tree().physics_frame
		t += 1
		if rt.windup > 0.0 and rt.windup_kind == "tackle":
			tell += 1
	var down := p.daze_t > 0.0 and p.daze_dip > 0.5
	var down_len := p.daze_len
	var tumbled := rt.stagger > 0.5 and not p.can_be_held()
	await frames(int(down_len * 60.0) + 8)
	var up := p.daze_t <= 0.0
	var chained := p.daze(0.5, {"dip": 0.9})
	check("undead: a dying runner screams, tackles, and the knock-down is short and does not chain", rt.desperate and tell >= 40 and down and down_len <= 1.0 and tumbled and up and not chained, "tell %d ticks, down %s for %.2f s, runner staggered %s, up again %s, a second knock-down at once %s" % [tell, str(down), down_len, str(tumbled), str(up), str(chained)])
	rt.queue_free()
	await frames(2)
	# --- the counter: step aside and it goes down on its face
	settle.call()
	var rm := w.spawn_monster("runner", at.call(north * 12.0), 1, {})
	rm.rotation.y = PI
	await frames(2)
	rm._engage(p)
	rm.take_hit({"dmg": rm.hp_max * 0.7, "pos": rm.aim_point(false), "dir": north, "source": "player", "attacker": p, "head_mul": 1.0})
	t = 0
	var stepped := false
	while t < 480 and int(rm.mem.get("tk_miss", 0)) + int(rm.mem.get("tk_hit", 0)) == 0:
		await get_tree().physics_frame
		t += 1
		if not stepped and rm.mem.get("tk", false):
			stepped = true
			p.global_position = at.call(Vector3(5.5, 0, 0))
	check("undead: a sidestep makes the tackle miss and floors the runner", stepped and int(rm.mem.get("tk_miss", 0)) == 1 and int(rm.mem.get("tk_hit", 0)) == 0 and rm.stagger > 0.5 and p.daze_t <= 0.0, "missed %d hit %d stagger %.1f" % [int(rm.mem.get("tk_miss", 0)), int(rm.mem.get("tk_hit", 0)), rm.stagger])
	rm.queue_free()
	await frames(2)

	# ================= BRUTE =================
	# --- walking, the forearm turns frontal head shots aside (not ones from behind)
	settle.call()
	var bs := w.spawn_monster("brute", at.call(north * 6.5), 1, {"idle": "wander"})
	bs.rotation.y = PI
	await frames(2)
	bs._engage(p)
	t = 0
	while t < 180 and not bs.mem.get("shield", false):
		await get_tree().physics_frame
		t += 1
	await frames(30)
	var shielding: bool = bs.mem.get("shield", false)
	var front: Dictionary = bs.take_hit({"dmg": 40.0, "pos": bs.aim_point(true), "dir": north, "source": "player", "attacker": p, "head_mul": 1.5})
	var behind: Dictionary = bs.take_hit({"dmg": 40.0, "pos": bs.aim_point(true), "dir": -north, "source": "player", "attacker": p, "head_mul": 1.5})
	check("undead: a walking brute's forearm blocks head shots from the front", shielding and bool(front.get("head", false)) and float(front.dealt) < float(behind.dealt) * 0.3 and int(bs.mem.get("blocked", 0)) == 1 and bs.pose_k("forearm") > 0.4, "front %.1f, behind %.1f, blocked %d" % [float(front.get("dealt", 0.0)), float(behind.get("dealt", 0.0)), int(bs.mem.get("blocked", 0))])
	bs.queue_free()
	await frames(2)
	# --- the roar, the charge, and a hit that throws the survivor
	settle.call()
	var bc := w.spawn_monster("brute", at.call(north * 12.0), 1, {"idle": "wander"})
	bc.rotation.y = PI
	await frames(2)
	bc._engage(p)
	bc.special_cd = 0.0
	var roar := 0
	var charged := false
	t = 0
	while t < 600 and int(bc.mem.get("rams", 0)) == 0:
		await get_tree().physics_frame
		t += 1
		if bc.windup > 0.0 and bc.windup_kind == "roar":
			roar += 1
		charged = charged or bool(bc.mem.get("chg", false))
	var thrown := p.velocity.length() > 6.0 or not p.is_on_floor()
	check("undead: the brute roars, charges and throws the survivor", roar >= 55 and charged and int(bc.mem.get("rams", 0)) == 1 and thrown and not bc.mem.get("chg", false), "roar %d ticks, charged %s, rams %d, survivor speed %.1f" % [roar, str(charged), int(bc.mem.get("rams", 0)), p.velocity.length()])
	bc.queue_free()
	await frames(40)
	# --- the counter: a wall behind you and a step aside: it stuns itself, head open
	settle.call()
	var wall := StaticBody3D.new()
	wall.collision_layer = 2
	var wcs := CollisionShape3D.new()
	var wsh := BoxShape3D.new()
	wsh.size = Vector3(9.0, 4.0, 0.8)
	wcs.shape = wsh
	wall.add_child(wcs)
	w.add_child(wall)
	wall.global_position = at.call(Vector3(0, 0, 2.2)) + Vector3(0, 1.5, 0)
	var bw := w.spawn_monster("brute", at.call(north * 13.0), 1, {"idle": "wander"})
	bw.rotation.y = PI
	await frames(2)
	bw._engage(p)
	bw.special_cd = 0.0
	t = 0
	stepped = false
	while t < 600 and int(bw.mem.get("stuns", 0)) == 0 and int(bw.mem.get("rams", 0)) == 0:
		await get_tree().physics_frame
		t += 1
		if not stepped and bw.mem.get("chg", false) and bw.global_position.distance_to(p.global_position) < 7.0:
			stepped = true
			p.global_position = at.call(Vector3(6.0, 0, 0))
	var stunned := int(bw.mem.get("stuns", 0)) == 1 and bw.age_t < float(bw.mem.get("stun_t", 0.0))
	await frames(25)
	var reeling := bw.behaviour == "STUNNED" and bw.pose_k("stunned") > 0.4 and Vector2(bw.velocity.x, bw.velocity.z).length() < 1.0
	var open: Dictionary = bw.take_hit({"dmg": 40.0, "pos": bw.aim_point(true), "dir": bw.global_transform.basis.z, "source": "player", "attacker": p, "head_mul": 1.5})
	var stun_left := float(bw.mem.get("stun_t", 0.0)) - bw.age_t
	check("undead: a brute that charges into a wall is stunned with its head open", stepped and stunned and reeling and stun_left > 1.5 and float(open.get("dealt", 0.0)) > float(front.get("dealt", 0.0)) * 4.0, "stuns %d rams %d, reeling %s, %.1f s left, head shot %.1f (blocked one was %.1f)" % [int(bw.mem.get("stuns", 0)), int(bw.mem.get("rams", 0)), str(reeling), stun_left, float(open.get("dealt", 0.0)), float(front.get("dealt", 0.0))])
	bw.queue_free()
	wall.queue_free()
	await frames(2)

	# ================= SCREAMER =================
	# --- the inhale is the window: a long tell, then the call puts a walker in a frenzy
	settle.call()
	var sc := w.spawn_monster("screamer", at.call(north * 16.0), 1, {"idle": "watch"})
	sc.rotation.y = PI
	var sw := w.spawn_monster("walker", at.call(north * 27.0), 1, {"idle": "stand"})
	sw.rotation.y = 0.0
	await frames(2)
	sc.mem["_dir_cd"] = sc.age_t + 999.0       # (no reinforcements from the Director during the test)
	sc._engage(p)
	sc.special_cd = 0.0
	var inhale := 0
	t = 0
	while t < 400 and int(sc.mem.get("screams", 0)) == 0:
		await get_tree().physics_frame
		t += 1
		if sc.windup > 0.0 and sc.windup_kind == "call":
			inhale += 1
	t = 0
	while t < 150 and not BrainUndead.frenzied(sw):
		await get_tree().physics_frame
		t += 1
	check("undead: the screamer inhales for 1.5 s, then its call puts the dead in a frenzy", inhale >= 80 and int(sc.mem.get("screams", 0)) == 1 and BrainUndead.frenzied(sw) and sw.stage != "unaware", "inhale %d ticks, screams %d, walker frenzied %s and %s %.1f s after" % [inhale, int(sc.mem.get("screams", 0)), str(BrainUndead.frenzied(sw)), sw.stage, t / 60.0])
	sc.queue_free()
	sw.queue_free()
	await frames(2)
	# --- the counter: kill it while it inhales and nobody is called
	settle.call()
	var sk := w.spawn_monster("screamer", at.call(north * 16.0), 1, {"idle": "watch"})
	sk.rotation.y = PI
	var sw2 := w.spawn_monster("walker", at.call(north * 27.0), 1, {"idle": "stand"})
	sw2.rotation.y = 0.0
	await frames(2)
	sk.mem["_dir_cd"] = sk.age_t + 999.0
	sk._engage(p)
	sk.special_cd = 0.0
	t = 0
	while t < 300 and not (sk.windup > 0.0 and sk.windup_kind == "call" and sk.windup < 0.8):
		await get_tree().physics_frame
		t += 1
	var mid_inhale := sk.windup > 0.0 and sk.windup_kind == "call"
	sk.take_hit({"dmg": 9999.0, "pos": sk.aim_point(false), "dir": north, "source": "player", "attacker": p})
	await frames(150)
	check("undead: a screamer killed while it inhales calls nobody", mid_inhale and not BrainUndead.frenzied(sw2) and sw2.stage == "unaware", "killed mid-inhale %s, walker %s frenzied %s" % [str(mid_inhale), sw2.stage, str(BrainUndead.frenzied(sw2))])
	sw2.queue_free()
	await frames(2)
	# --- cornered: a point-blank shriek that leaves the survivor reeling, and it bolts
	settle.call()
	var ss := w.spawn_monster("screamer", at.call(north * 3.0), 1, {"idle": "watch"})
	ss.rotation.y = PI
	await frames(2)
	ss.mem["_dir_cd"] = ss.age_t + 999.0
	ss._engage(p)
	ss.special_cd = 6.0
	ss.special_cd2 = 0.0
	var gasp := 0
	t = 0
	while t < 300 and int(ss.mem.get("shrieks", 0)) == 0:
		await get_tree().physics_frame
		t += 1
		if ss.windup > 0.0 and ss.windup_kind == "shriek":
			gasp += 1
	var reeled := p.daze_t > 0.0 and p.daze_blur > 0.5 and p.daze_noads and p.daze_slow < 1.0 and p.daze_len <= 2.0
	await frames(70)
	check("undead: a cornered screamer shrieks point-blank and bolts", gasp >= 28 and reeled and ss.global_position.distance_to(p.global_position) > 6.0 and ss.windup <= 0.0, "gasp %d ticks, survivor reeling %s, then %.1f m off (%s)" % [gasp, str(reeled), ss.global_position.distance_to(p.global_position), ss.behaviour])
	ss.queue_free()
	await frames(2)

	# ================= BLOATER =================
	# --- the vomit: a tell, a lobbed glob, a gas pool where the survivor stood
	settle.call()
	clear.call()
	await frames(2)
	var bl := w.spawn_monster("bloater", at.call(north * 8.0), 1, {"idle": "wander"})
	bl.rotation.y = PI
	await frames(2)
	bl._engage(p)
	var heave := 0
	t = 0
	while t < 400 and int(bl.mem.get("vomits", 0)) == 0:
		await get_tree().physics_frame
		t += 1
		if bl.windup > 0.0 and bl.windup_kind == "vomit":
			heave += 1
	t = 0
	while t < 150 and int(gas_near.call(base, 4.0, 2.5)) == 0:
		await get_tree().physics_frame
		t += 1
	var pooled := int(gas_near.call(base, 4.0, 2.5))
	var kept := bl.global_position.distance_to(base) > 5.0
	check("undead: the bloater lobs a gas pool from range", heave >= 45 and int(bl.mem.get("vomits", 0)) == 1 and pooled >= 1 and kept, "heave %d ticks, pools at the survivor %d (%.1f s in the air), bloater still %.1f m off" % [heave, pooled, t / 60.0, bl.global_position.distance_to(base)])
	# --- a belly shot leaks
	var belly := bl.global_position + Vector3(0, 0.6 * 1.82 * float(bl.def.scale), 0)
	var leak0 := int(gas_near.call(bl.global_position, 2.5, 0.0))
	bl.take_hit({"dmg": 5.0, "pos": belly, "dir": north, "source": "player", "attacker": p, "head_mul": 1.5})
	await frames(3)
	check("undead: a bloater shot in the belly leaks gas", int(bl.mem.get("leaks", 0)) == 1 and int(gas_near.call(bl.global_position, 2.5, 0.0)) == leak0 + 1, "leaks %d" % int(bl.mem.get("leaks", 0)))
	# --- desperate: it comes in and bursts (after a tell), bigger than its death cloud
	bl.take_hit({"dmg": bl.hp - bl.hp_max * 0.25, "pos": bl.global_position + Vector3(0, 0.3, 0), "dir": north, "source": "player", "attacker": p, "head_mul": 1.0, "melee": true})
	var was_desperate := bl.desperate and not bl.dead
	var swell := 0
	var bl_at := bl.global_position
	t = 0
	while t < 600 and is_instance_valid(bl) and not bl.dead:
		bl_at = bl.global_position
		if bl.windup > 0.0 and bl.windup_kind == "pop":
			swell += 1
		await get_tree().physics_frame
		t += 1
	await frames(3)
	check("undead: a dying bloater waddles in and bursts", was_desperate and swell >= 45 and (not is_instance_valid(bl) or bl.dead) and bl_at.distance_to(base) < 3.5 and int(gas_near.call(bl_at, 2.0, 5.5)) == 1, "desperate %s, swell %d ticks, burst %.1f m from the survivor, big cloud %d" % [str(was_desperate), swell, bl_at.distance_to(base), int(gas_near.call(bl_at, 2.0, 5.5))])
	# --- fire: it detonates (and takes its neighbours with it) instead of leaving a cloud
	settle.call()
	clear.call()
	await frames(3)
	var bf := w.spawn_monster("bloater", at.call(north * 9.0), 1, {"idle": "wander"})
	var nb := w.spawn_monster("walker", at.call(north * 9.0 + Vector3(1.6, 0, 0)), 1, {"idle": "stand"})
	await frames(3)
	var bf_at := bf.global_position
	var nb_hp := nb.hp
	var kills0 := int(GameData.stats.get("kills", 0))
	bf.take_hit({"dmg": 3.0, "pos": bf.aim_point(false), "dir": north, "source": "player", "attacker": p, "head_mul": 1.0, "element": "fire"})
	await frames(4)
	var boomed := not is_instance_valid(bf) or bf.dead
	var nb_hurt := not is_instance_valid(nb) or nb.dead or nb.hp < nb_hp - 10.0
	check("undead: fire detonates a bloater: a blast, no cloud", boomed and nb_hurt and int(gas_near.call(bf_at, 4.0, 0.0)) == 0 and int(GameData.stats.get("kills", 0)) > kills0, "dead %s, the walker beside it hurt %s, clouds %d, kill counted %s" % [str(boomed), str(nb_hurt), int(gas_near.call(bf_at, 4.0, 0.0)), str(int(GameData.stats.get("kills", 0)) > kills0)])

	clear.call()
	settle.call()
	GameData._god = god
	GameData.hp = GameData.hp_max()
	GameData.world["time"] = hour
	for g in guards:
		if is_instance_valid(g):
			g.set_physics_process(true)
	await frames(3)

# The beasts and the wildlife (scripts/BrainBeast.gd): the deer sees and bolts, the boar bluffs and
# charges and lets a retreat go, the werewolf stalks, pounces on a turned back and will not come
# into firelight, the vampire strikes from behind, burns under a torch and flees to feed.
func _beast_checks(w: World, p: Player) -> void:
	var hour: float = GameData.world.get("time", 12.0)
	var god := GameData._god
	GameData._god = true
	GameData.world["time"] = 12.0
	var base := p.global_position
	for m in get_tree().get_nodes_in_group("monsters"):
		if (m as Monster).faction != "haven" and (m as Node3D).global_position.distance_to(base) < 70.0:
			m.queue_free()
	var guards := get_tree().get_nodes_in_group("haven")
	for g in guards:
		g.set_physics_process(false)
	await frames(2)
	var north := Vector3(0, 0, -1)
	var at := func(off: Vector3) -> Vector3:
		var q := base + off
		return Vector3(q.x, w.height(q.x, q.z) + 0.3, q.z)
	var home := func() -> void:
		p.global_position = at.call(Vector3.ZERO)
		p.velocity = Vector3.ZERO
		p._set_stance("stand")
		p.look_at_yaw(base + north * 10.0)
		p.pitch = 0.0
	home.call()
	# --- deer: a crouched, still hunter at 14 m is not seen; standing up, they are, and it bolts
	p._set_stance("crouch")
	var de := w.spawn_monster("deer", at.call(north * 14.0), 1, {"solo": true})
	de.rotation.y = PI
	await frames(150)
	var calm := de.stage == "unaware" and de.state == "wander"
	de.global_position = at.call(north * 14.0)      # (it has wandered: back to the range under test)
	de.home = de.global_position
	de.wander_to = de.global_position
	p._set_stance("stand")
	var seen_sus := false
	var took := 0
	while took < 480 and de.state != "flee":
		await frames(4)
		took += 4
		seen_sus = seen_sus or de.stage == "suspicious"
		if de.stage == "unaware" and de.global_position.distance_to(p.global_position) > 18.0:
			de.global_position = at.call(north * 14.0)      # (wandered out of the range under test)
	var d0 := de.global_position.distance_to(p.global_position)
	await frames(120)
	check("beast: the deer sees a standing hunter, freezes, then bolts (not a crouched one)", de.brain != null and calm and seen_sus and de.global_position.distance_to(p.global_position) > d0 + 8.0, "calm=%s sus=%s after %.1f s, ran %.1f m" % [calm, seen_sus, took / 60.0, de.global_position.distance_to(p.global_position) - d0])
	de.queue_free()
	var lead := w.spawn_monster("deer", at.call(north * 45.0), 1, {})
	await frames(6)
	var herd := 0
	for m in get_tree().get_nodes_in_group("wild"):
		if (m as Monster).kind == "deer" and not m.is_queued_for_deletion() and (m as Node3D).global_position.distance_to(lead.global_position) < 12.0:
			herd += 1
	check("beast: a deer brings a herd", herd >= 2 and herd <= 3, "%d" % herd)
	for m in get_tree().get_nodes_in_group("wild"):
		if (m as Node3D).global_position.distance_to(base) < 90.0:
			m.queue_free()
	await frames(2)
	# --- boar: warns, bluffs, then charges someone who stays; lets go someone who leaves
	var bo := w.spawn_monster("boar", at.call(north * 10.0), 1, {})
	bo.rotation.y = PI
	var b_sus := false
	var b_bluff := false
	var b_charge := false
	took = 0
	while took < 1200 and not b_charge:
		await frames(3)
		took += 3
		b_sus = b_sus or bo.stage == "suspicious"
		# (an unaware boar wanders its patch, and one that notices from outside its ground only
		# warns, as it should: keep it inside the 13 m under test until it has turned on them)
		if bo.state != "chase" and bo.global_position.distance_to(p.global_position) > 11.0:
			bo.global_position = at.call(north * 9.0)
			bo.velocity = Vector3.ZERO
			bo.home = bo.global_position
			bo.wander_to = bo.global_position
		var bm := String(bo.mem.get("mode", ""))
		b_bluff = b_bluff or bm == "bluff"
		b_charge = bm == "charge"
		if p.global_position.distance_to(base) > 3.0:
			home.call()
	check("beast: the boar warns, bluffs, then charges", bo.brain != null and b_sus and b_bluff and b_charge and bo.state == "chase", "sus=%s bluff=%s charge=%s after %.1f s" % [b_sus, b_bluff, b_charge, took / 60.0])
	p.global_position = at.call(Vector3(0, 0, 55))
	took = 0
	while took < 900 and bo.state == "chase":
		await frames(10)
		took += 10
	check("beast: an unhurt boar lets a retreat go", bo.state != "chase" and not bo.hurt_by_player, "%s after %.1f s" % [bo.state, took / 60.0])
	bo.queue_free()
	home.call()
	# --- werewolf (night): it stalks at range instead of closing, and that counts as engaged
	GameData.world["time"] = 23.0
	var wo := w.spawn_monster("werewolf", at.call(north * 24.0), 1, {})
	wo.rotation.y = PI
	await frames(3)
	wo._engage(p)
	var nearest := 99.0
	for i in 50:
		await frames(6)
		p.look_at_yaw(wo.global_position)
		nearest = minf(nearest, wo.global_position.distance_to(p.global_position))
	check("beast: the werewolf stalks at range, and stalking counts as engaged", wo.brain != null and wo.state == "chase" and wo.stalking and wo.is_engaged(p) and nearest > 11.0 and p.held == null, "nearest %.1f m, mode %s" % [nearest, str(wo.mem.get("mode", ""))])
	# firelight: with the survivor's back turned beside a fire it still does not come
	var fire := Node3D.new()
	fire.add_to_group("fires")
	w.add_child(fire)
	fire.global_position = p.global_position + Vector3(1.5, 0, 0)
	await frames(70)
	wo.mem["pcd"] = 0.0
	var rushed := false
	nearest = 99.0
	for i in 60:
		await frames(6)
		p.look_at_yaw(p.global_position * 2.0 - wo.global_position)
		rushed = rushed or String(wo.mem.get("mode", "")) in ["rush", "leap", "pin"]
		nearest = minf(nearest, wo.global_position.distance_to(p.global_position))
	check("beast: the werewolf will not enter firelight", not rushed and p.held == null and nearest > 9.0, "nearest %.1f m" % nearest)
	fire.remove_from_group("fires")
	fire.queue_free()
	await frames(70)
	# no fire: the turned back is the opening. It pounces and pins; a shove throws it off
	wo.mem["pcd"] = 0.0
	wo.mem["trace"] = ""
	var pre := "held=%s immune=%.1f ads=%.1f mantling=%s veh=%s" % [str(p.held), p.hold_immune_t, p.ads_t, str(p.mantling), str(p.in_vehicle)]
	took = 0
	while took < 900 and p.held != wo:
		await frames(3)
		took += 3
		p.look_at_yaw(p.global_position * 2.0 - wo.global_position)
	var pinned := p.held == wo and String(wo.mem.get("mode", "")) == "pin"
	p.hold_break()
	await frames(240)
	check("beast: the werewolf pounces on a turned back, pins, and bounds away when thrown off", pinned and p.held == null and wo.global_position.distance_to(p.global_position) > 8.0, "pinned=%s after %.1f s, then %.1f m off (%s open %.1f sees=%s pcd %.1f age %.1f lod %d) " % [pinned, took / 60.0, wo.global_position.distance_to(p.global_position), str(wo.mem.get("mode", "")), float(wo.mem.get("open_t", 0.0)), wo.sees_target, float(wo.mem.get("pcd", 0.0)), wo.age_t, wo.lod] + pre + " | " + String(wo.mem.get("trace", "")))
	wo.queue_free()
	p.hold_end()
	p.hold_immune_t = 0.0
	home.call()
	# --- vampire: mist to the blind side, then the torch burns it, then it flees to feed
	var va := w.spawn_monster("vampire", at.call(north * 16.0), 1, {"idle": "prowl"})
	await frames(3)
	va._engage(p)
	var behind := false
	took = 0
	while took < 900 and not behind:
		await frames(2)
		took += 2
		if String(va.mem.get("mode", "")) in ["combo", "bite"]:
			var to := va.global_position - p.global_position
			behind = to.length() < 4.0 and (-p.global_transform.basis.z).dot(to.normalized()) < 0.0
	check("beast: the vampire mists to the survivor's blind side", va.brain != null and behind, "after %.1f s" % (took / 60.0))
	p.hold_end()
	p.hold_immune_t = 0.0
	p.flashlight.visible = true
	var hp0 := va.hp
	var burnt := false
	took = 0
	while took < 1500 and not burnt:
		await frames(1)
		took += 1
		p.look_at_yaw(va.global_position)
		var dd := va.aim_point(false) - p.cam.global_position
		p.pitch = clampf(atan2(dd.y, Vector2(dd.x, dd.z).length()), -1.2, 1.2)
		p.hold_end()
		burnt = float(va.mem.get("light_cd", 0.0)) > 0.0 and va.stagger > 0.0
	check("beast: a torch held on the vampire burns and staggers it", burnt and va.hp < hp0, "after %.1f s, hp %.0f -> %.0f" % [took / 60.0, hp0, va.hp])
	p.flashlight.visible = false
	p.pitch = 0.0
	va.take_hit({"dmg": va.hp - va.hp_max * 0.22, "pos": Vector3.INF, "dir": north, "source": "player", "attacker": p, "melee": true})
	await frames(4)
	var fled: bool = va.mem.get("retreat", false) and va.state != "chase" and va.stalking
	var low := va.hp
	took = 0
	while took < 1800 and va.state != "chase":
		await frames(10)
		took += 10
	check("beast: a wounded vampire flees as mist, feeds, and comes back healed", fled and va.hp > low + va.hp_max * 0.3 and va.state == "chase" and va.target == p, "fled=%s hp %.0f -> %.0f after %.1f s" % [fled, low, va.hp, took / 60.0])
	va.queue_free()
	p.hold_end()
	p.hold_immune_t = 0.0
	home.call()
	GameData.hp = GameData.hp_max()
	GameData._god = god
	GameData.world["time"] = hour
	for g in guards:
		if is_instance_valid(g):
			g.set_physics_process(true)
	await frames(2)

# The raider brains (scripts/BrainRaider.gd): the gunner's cover, reload window, stim and rout; the
# psycho's leap (and the sidestep), rage and berserk; the bomber's fuse, legs, dropped charge, vest
# and dud; Haven's guard covering the gate without ever hurting the survivor.
func _raider_checks(w: World, p: Player) -> void:
	var hour: float = GameData.world.get("time", 12.0)
	GameData.world["time"] = 12.0
	var god: bool = GameData._god
	GameData._god = true
	var base := p.global_position
	for m in get_tree().get_nodes_in_group("monsters"):
		if (m as Monster).faction != "haven" and (m as Node3D).global_position.distance_to(base) < 70.0:
			m.queue_free()
	var guards := get_tree().get_nodes_in_group("haven")
	for g in guards:
		g.set_physics_process(false)
	await frames(2)
	var north := Vector3(0, 0, -1)
	var east := Vector3(1, 0, 0)
	var at := func(off: Vector3) -> Vector3:
		var q := base + off
		return Vector3(q.x, w.height(q.x, q.z) + 0.3, q.z)
	p.look_at_yaw(base + north * 10.0)
	var charges := func() -> Array:
		var out := []
		for c in w.get_children():
			if c is BrainRaider.Charge:
				out.append(c)
		return out
	# --- GUNNER: a low wall to fight from; it takes cover, ducks (a short body), peeks, and reloads
	var wall := StaticBody3D.new()
	wall.collision_layer = 2
	var wcs := CollisionShape3D.new()
	var wsh := BoxShape3D.new()
	wsh.size = Vector3(10.0, 1.2, 0.6)
	wcs.shape = wsh
	wall.add_child(wcs)
	w.add_child(wall)
	var wp: Vector3 = at.call(north * 10.0)
	wall.global_position = Vector3(wp.x, wp.y + 0.3, wp.z)
	var gn := w.spawn_monster("raider", at.call(north * 15.0 + east * 9.0), 1, {"idle": "post"})
	await frames(2)
	gn._engage(p)
	var gb = gn.brain
	var ducked := false
	var hidden := false
	var peeked := false
	var reloaded := false
	var dry_ok := true
	var fired := false
	var n := 0
	while n < 2700 and is_instance_valid(gn) and not gn.dead and not (ducked and peeked and reloaded and int(gn.mem.get("mag", 0)) == 12):
		await frames(2)
		n += 2
		var md := String(gn.mem.get("mode", ""))
		if gn.burst_left > 0:
			fired = true
		if md == "duck" and gn.mem.get("_duck", false) and (gn._col.shape as CapsuleShape3D).height < 1.3:
			ducked = true
			if not gb._exposed(gn, gn.global_position, p.global_position):
				hidden = true
		elif md == "peek":
			peeked = true
		elif md == "reload":
			reloaded = true
			if gn.burst_left > 0:
				dry_ok = false
	check("raider: the gunner fights from cover (ducks out of sight, peeks to fire)", ducked and hidden and peeked and fired, "ducked %s hidden %s peeked %s fired %s after %.1f s" % [str(ducked), str(hidden), str(peeked), str(fired), n / 60.0])
	check("raider: the gunner's reload is a window (no fire, then a full magazine)", reloaded and dry_ok and is_instance_valid(gn) and int(gn.mem.get("mag", 0)) == 12, "reloaded %s silent %s mag %s" % [str(reloaded), str(dry_ok), str(gn.mem.get("mag", -1)) if is_instance_valid(gn) else "-"])
	# --- wounded it falls back and stims; a hit wastes the stim
	gn.take_hit({"dmg": gn.hp - gn.hp_max * 0.3, "pos": gn.global_position + Vector3(0, 1.0, 0), "dir": north, "source": "player", "attacker": p, "melee": true})
	n = 0
	while n < 720 and String(gn.mem.get("mode", "")) != "stim":
		await frames(3)
		n += 3
	var stim := String(gn.mem.get("mode", "")) == "stim"
	var hp0 := gn.hp
	await frames(60)
	var healed := gn.hp > hp0 + 2.0
	gn.take_hit({"dmg": 1.0, "pos": gn.global_position + Vector3(0, 1.0, 0), "dir": north, "source": "player", "attacker": p, "melee": true})
	check("raider: a wounded gunner falls back and stims; a hit wastes it", gn.desperate and stim and healed and String(gn.mem.get("mode", "")) != "stim" and bool(gn.mem.get("stim_done", false)), "stim after %.1f s, hp %.0f -> %.0f, mode now %s" % [n / 60.0, hp0, gn.hp, str(gn.mem.get("mode", ""))])
	# --- the leader dies: the gunner breaks and runs
	var king := w.spawn_monster("gnasher", at.call(north * 30.0 + east * 30.0), 1, {})
	await frames(2)
	gn.mem["leader"] = king
	gb._leader(gn)
	king._die({"source": "test", "dir": Vector3.UP, "force": 1.0}, false)
	n = 0
	while n < 240 and not gn.mem.get("broke", false):
		await frames(3)
		n += 3
	await frames(20)
	check("raider: gunners break when the leader dies", bool(gn.mem.get("broke", false)) and gn.state == "flee", "broke %s after %.1f s, state %s" % [str(gn.mem.get("broke", false)), n / 60.0, gn.state])
	gn.queue_free()
	wall.queue_free()
	for m in get_tree().get_nodes_in_group("raider"):
		m.queue_free()
	await frames(2)
	# --- PSYCHO: the leap has a tell, lands a blow; stepping aside makes it miss and stumble
	GameData._god = false
	GameData.hp = GameData.hp_max()
	var ps := w.spawn_monster("psycho", at.call(north * 3.6), 1, {"idle": "laugh"})
	ps.rotation.y = PI
	await frames(2)
	ps._engage(p)
	var tell := 0
	var hp1 := GameData.hp
	n = 0
	while n < 300 and not ps.mem.get("leap_air", false):
		await frames(1)
		n += 1
		if ps.windup > 0.0 and ps.windup_kind == "leap":
			tell += 1
	var flew: bool = ps.mem.get("leap_air", false)
	await frames(45)
	var hurt := GameData.hp < hp1 - 1.0
	ps.queue_free()
	GameData.hp = GameData.hp_max()
	var ps2 := w.spawn_monster("psycho", at.call(north * 3.6), 1, {"idle": "laugh"})
	ps2.rotation.y = PI
	await frames(2)
	ps2._engage(p)
	n = 0
	while n < 300 and not (ps2.windup > 0.0 and ps2.windup_kind == "leap"):
		await frames(1)
		n += 1
	p.teleport(at.call(east * 8.0), 0.0)
	var hp2 := GameData.hp
	var stumbled := false
	var side_dbg := "coil after %d ticks" % n
	for i in 100:
		await frames(1)
		if ps2.stagger > 0.2 and not ps2.mem.get("leap_air", false):
			stumbled = true
		if i % 10 == 0:
			side_dbg += " [%s st %.2f air %s d %.1f]" % [ps2.behaviour, ps2.stagger, str(ps2.mem.get("leap_air", false)), ps2.global_position.distance_to(p.global_position)]
	check("raider: the psycho's leap has a tell and lands; a sidestep makes it miss and stumble", tell >= 15 and flew and hurt and stumbled and GameData.hp >= hp2 - 0.5, "tell %d ticks, flew %s, hit %s (hp %.0f -> %.0f), sidestep: stumbled %s hp %.0f -> %.0f %s" % [tell, str(flew), str(hurt), hp1, hp1 if not hurt else GameData.hp, str(stumbled), hp2, GameData.hp, side_dbg])
	ps2.queue_free()
	GameData._god = true
	p.teleport(base, 0.0)
	p.look_at_yaw(base + north * 10.0)
	await frames(2)
	# --- it gets faster each time it is hurt; under 30% it goes berserk, then collapses spent
	var ps3 := w.spawn_monster("psycho", at.call(north * 30.0), 1, {"idle": "laugh"})
	await frames(2)
	var pb = ps3.brain
	var s0: float = pb._speed(ps3)
	for i in 3:
		ps3.take_hit({"dmg": 4.0, "pos": ps3.global_position + Vector3(0, 1.0, 0), "dir": north, "source": "player", "attacker": p, "melee": true})
	var s1: float = pb._speed(ps3)
	ps3.take_hit({"dmg": ps3.hp - ps3.hp_max * 0.25, "pos": ps3.global_position + Vector3(0, 1.0, 0), "dir": north, "source": "player", "attacker": p, "melee": true})
	var roar := ps3.windup > 0.0 and ps3.windup_kind == "berserk"
	await frames(60)
	var bers: bool = pb._berserk(ps3)
	var s2: float = pb._speed(ps3)
	ps3.take_hit({"dmg": 1.0, "pos": ps3.global_position + Vector3(0, 1.0, 0), "dir": north, "source": "player", "attacker": p, "melee": true, "stun": true})
	var unstag := ps3.stagger <= 0.0
	ps3.mem["berserk_until"] = ps3.age_t + 0.2
	await frames(40)
	var spent := is_instance_valid(ps3) and ps3.age_t < float(ps3.mem.get("spent_until", 0.0)) and ps3.behaviour == "SPENT"
	check("raider: a hurt psycho speeds up, goes berserk under 30% (unstaggerable), then collapses", s1 > s0 * 1.1 and roar and bers and s2 >= float(ps3.def.run) * 1.99 and unstag and spent, "speed %.1f -> %.1f -> %.1f, roar %s berserk %s unstaggered %s spent %s" % [s0, s1, s2, str(roar), str(bers), str(unstag), str(spent)])
	ps3.queue_free()
	await frames(2)
	# --- BOMBER: lights the fuse on sight; a leg shot drops it to a crawl; killed, it drops a live charge
	var bo := w.spawn_monster("psycho_bomber", at.call(north * 34.0 + east * 6.0), 1, {})
	await frames(2)
	bo._engage(p)
	var lit_tell := 0
	n = 0
	while n < 200 and not bo.mem.get("armed", false):
		await frames(1)
		n += 1
		if bo.windup > 0.0 and bo.windup_kind == "light":
			lit_tell += 1
	var armed: bool = bo.mem.get("armed", false)
	bo.take_hit({"dmg": 3.0, "pos": bo.global_position + Vector3(0, 0.3, 0), "dir": north, "source": "player", "attacker": p})
	await frames(50)
	var crawl: bool = is_instance_valid(bo) and not bo.dead and bo.mem.get("crawl", false) and bo._low
	check("raider: the bomber lights its fuse (a tell), and a leg shot drops it to a crawl", lit_tell >= 40 and armed and crawl, "tell %d ticks, armed %s, crawling %s" % [lit_tell, str(armed), str(crawl)])
	bo.take_hit({"dmg": 99999.0, "pos": bo.aim_point(true), "dir": north, "source": "player", "attacker": p})
	await frames(2)
	var dropped: Array = charges.call()
	var live := dropped.size() == 1
	if live:
		(dropped[0] as BrainRaider.Charge).left = 0.25
	await frames(40)
	check("raider: a lit bomber killed off the vest drops its charge, which goes off on the fuse", live and (charges.call() as Array).is_empty(), "charge dropped %s, left after the fuse %d" % [str(live), (charges.call() as Array).size()])
	# --- a round in the vest sets it off at once; one killed before it lights is a dud
	var bo2 := w.spawn_monster("psycho_bomber", at.call(north * 40.0 - east * 10.0), 1, {})
	await frames(3)
	bo2.take_hit({"dmg": 1.0, "pos": (bo2.parts.torso as Node3D).to_global(Vector3(0, 0.15, -0.2)), "dir": north, "source": "player", "attacker": p})
	await frames(3)
	var vest := not is_instance_valid(bo2) or bo2.dead
	var bo3 := w.spawn_monster("psycho_bomber", at.call(north * 40.0 + east * 14.0), 1, {})
	await frames(3)
	bo3.take_hit({"dmg": 99999.0, "pos": bo3.aim_point(true), "dir": north, "source": "player", "attacker": p})
	await frames(3)
	check("raider: a round in the bomber's vest sets it off at once; an unlit one killed is a dud", vest and (not is_instance_valid(bo3) or bo3.dead) and (charges.call() as Array).is_empty(), "vest %s, charges after the dud %d" % [str(vest), (charges.call() as Array).size()])
	await frames(30)
	# --- HAVEN GUARD: shoots what is nearest the gate, past the survivor, without hurting them
	GameData._god = false
	GameData.hp = GameData.hp_max()
	var hp3 := GameData.hp
	var gd := w.spawn_monster("guard", at.call(north * -6.0), 6, {})
	gd.mem["gate"] = at.call(north * 20.0)
	gd.mem["face"] = 0.0      # looking north, up the road
	var wa := w.spawn_monster("walker", at.call(north * 8.0 + east * 5.0), 1, {"dormant": true, "hp_mul": 30.0})
	var wb := w.spawn_monster("walker", at.call(north * 14.0 - east * 5.0), 1, {"dormant": true, "hp_mul": 30.0})
	var focus := false
	var shot := false
	var on_player := false
	var gdbg := ""
	for i in 60:
		await frames(3)
		if i % 12 == 0:
			gdbg += " [%s/%s tgt %s vis %.2f]" % [gd.state, gd.stage, "wb" if gd.target == wb else ("wa" if gd.target == wa else str(gd.target)), gd._visibility(wb, gd.global_position.distance_to(wb.global_position)) if is_instance_valid(wb) else -1.0]
		if gd.target == wb:
			focus = true
			if gd.burst_left > 0:
				shot = true
		if gd.target is Player:
			on_player = true
	check("raider: Haven's guard shoots what is nearest the gate and never the survivor", gd.brain != null and focus and shot and not on_player and GameData.hp >= hp3 - 0.5, "focused the far walker %s, fired %s, hp %.0f -> %.0f%s" % [str(focus), str(shot), hp3, GameData.hp, gdbg])
	gd.queue_free()
	wa.queue_free()
	wb.queue_free()
	GameData._god = god
	GameData.hp = GameData.hp_max()
	GameData.world["time"] = hour
	p.hold_end()
	for g in guards:
		if is_instance_valid(g):
			g.set_physics_process(true)
	await frames(2)

# The bosses, the frozen board and the Sentinel (scripts/BrainBoss.gd): phases with a beat between
# them, each kind's signature move, and the window or weak point that answers it.
func _boss_checks(w: World, p: Player) -> void:
	var hour: float = GameData.world.get("time", 12.0)
	var god := GameData._god
	GameData._god = true
	GameData.world["time"] = 12.0
	var base := p.global_position
	var sweep := func() -> void:
		for m in get_tree().get_nodes_in_group("monsters"):
			if (m as Monster).faction != "haven" and (m as Node3D).global_position.distance_to(base) < 80.0:
				m.queue_free()
	sweep.call()
	var guards := get_tree().get_nodes_in_group("haven")
	for g in guards:
		g.set_physics_process(false)
	await frames(2)
	var north := Vector3(0, 0, -1)
	var at := func(off: Vector3) -> Vector3:
		var q := base + off
		return Vector3(q.x, w.height(q.x, q.z) + 0.3, q.z)
	var home := func() -> void:
		p.global_position = at.call(Vector3.ZERO)
		p.velocity = Vector3.ZERO
		p._set_stance("stand")
		p.look_at_yaw(base + north * 10.0)
	# a round into monster m travelling along `dir`, landing at `pos` (its chest when INF)
	var hit := func(m: Monster, dmg: float, dir: Vector3, pos := Vector3.INF) -> float:
		var res: Dictionary = m.take_hit({"dmg": dmg, "pos": pos if pos != Vector3.INF else m.aim_point(false), "dir": dir, "source": "player", "attacker": p, "head_mul": 1.0})
		return float(res.get("dealt", 0.0))
	home.call()
	# --- the Gaunt is blind: it does not see a survivor standing in front of it; noise brings it to
	#     the PLACE of the noise; a noisemaker pulls it off; under 30% it sees by its own shriek
	var ga := w.spawn_monster("gaunt", at.call(north * 9.0), 9, {})
	ga.rotation.y = PI
	await frames(120)
	var blind := ga.stage == "unaware" and ga.brain != null
	var spot: Vector3 = at.call(Vector3(14, 0, -9))
	for i in 4:
		Hearing.emit_noise(spot, 14.0, "player", true)
		await frames(2)
	var by_ear := ga.state == "chase" and ga.target == p and ga.known_pos.distance_to(spot) < 5.0 and not ga.sees_target
	check("boss: the Gaunt is blind and hunts the place of the noise", blind and by_ear, "blind=%s state=%s known %.1f m from the noise" % [str(blind), ga.state, ga.known_pos.distance_to(spot)])
	var lure: Vector3 = at.call(Vector3(-13, 0, -9))
	Hearing.emit_noise(lure, 30.0, "lure", false)
	await frames(2)
	check("boss: a noisemaker pulls the Gaunt off the survivor", ga.state == "chase" and ga.known_pos.distance_to(lure) < 5.0, "known %.1f m from the lure" % ga.known_pos.distance_to(lure))
	ga.hp = ga.hp_max * 0.28
	await frames(140)
	check("boss: the Gaunt's last phase sees by the echo", ga.phase == 2 and ga.phases == 2 and ga.desperate and bool(ga.brain.call("echo", ga)), "phase %d desperate=%s" % [ga.phase, str(ga.desperate)])
	ga.queue_free()
	await frames(2)
	# --- King Gnasher: a hit stops on the phase line, the beat between phases takes nothing, his
	#     cooling gun is the window, and the yard's raiders are his
	home.call()
	var kg := w.spawn_monster("gnasher", at.call(north * 18.0), 9, {})
	var ra := w.spawn_monster("raider", at.call(Vector3(6, 0, -18)), 5, {})
	await frames(30)
	kg.hp = kg.hp_max * 0.63
	hit.call(kg, 99999.0, north)
	var on_line := absf(kg.hp_frac() - 0.6) < 0.01 and kg.phase == 2 and kg.phases == 3
	var beat: float = hit.call(kg, 500.0, north)
	check("boss: Gnasher's phases stop on the line and the beat is immune", on_line and beat == 0.0 and not kg.dead, "hp %.0f%% phase %d/%d, a hit in the beat dealt %.0f" % [kg.hp_frac() * 100.0, kg.phase, kg.phases, beat])
	await frames(130)
	var plain: float = hit.call(kg, 100.0, north)
	kg.mem["act"] = "cool"
	kg.mem["act_t"] = kg.age_t + 5.0
	var open: float = hit.call(kg, 100.0, north)
	check("boss: Gnasher cooling his gun is the window", open > plain * 1.4 and plain > 0.0, "%.0f while cooling against %.0f" % [open, plain])
	check("boss: the yard's raiders follow Gnasher", ra.mem.get("leader", null) == kg)
	sweep.call()
	await frames(2)
	# --- the Frozen Executive: its shell cracks before it wakes; ice armour soaks small hits, a heavy
	#     one shatters it, and it grows back when left alone; under 30% its grab freezes, and a shove breaks it
	home.call()
	var ex := w.spawn_monster("exec", at.call(north * 11.0), 8, {"frozen": true})
	await frames(30)
	var cracking := ex.dormant and ex.mem.has("crack_t")
	await frames(150)
	check("boss: the Executive's shell cracks before it steps out", cracking and not ex.dormant and ex.state == "chase", "cracking=%s then dormant=%s state=%s" % [str(cracking), str(ex.dormant), ex.state])
	var soft: float = hit.call(ex, 10.0, north)
	hit.call(ex, 200.0, north)
	var bare: float = hit.call(ex, 10.0, north)
	ex.mem["ice_t"] = ex.age_t - 6.0
	await frames(25)
	check("boss: the Executive's ice armour soaks, shatters and re-forms", soft < bare * 0.5 and float(ex.mem.get("ice", 0.0)) > 0.0, "%.1f through the ice, %.1f bare, pool %.0f" % [soft, bare, float(ex.mem.get("ice", 0.0))])
	ex.hp = ex.hp_max * 0.25
	ex.special_cd = 30.0
	ex.special_cd2 = 30.0
	p.hold_immune_t = 0.0
	var held := false
	for i in 80:
		p.global_position = ex.global_position - ex.global_transform.basis.z * 1.5
		p.velocity = Vector3.ZERO
		await frames(6)
		if p.held == ex:
			held = true
			break
	var slow := p.hold_slow
	p.hold_break()
	check("boss: the desperate Executive freezes its catch, and a shove breaks the ice", held and slow < 0.1 and p.held == null and ex.desperate, "held=%s slow=%.2f" % [str(held), slow])
	sweep.call()
	await frames(2)
	# --- the Goliath: three phases; enraged, its back is the weak point and its front is not; a
	#     charge into a wall leaves it stunned and open
	home.call()
	var go := w.spawn_monster("goliath", at.call(north * 18.0), 8, {})
	await frames(3)
	go.rotation.y = PI
	go.phase = 3
	var front: float = hit.call(go, 100.0, north)
	var back: float = hit.call(go, 100.0, -north)
	go.brain.call("wall_stun", go, 3.0)
	var stun: float = hit.call(go, 100.0, north)
	check("boss: the enraged Goliath's back is its weak point, and a wall stuns it", go.phases == 3 and back > front * 2.5 and stun > front * 1.4 and bool(go.brain.call("stunned", go)), "front %.0f back %.0f stunned %.0f" % [front, back, stun])
	sweep.call()
	await frames(2)
	# --- the Grey Sentinel: dormant, only its scanner sees; the knees cripple it; the coolant pack is
	#     the weak point; under 30% it overclocks, and under 10% it counts down and blows
	home.call()
	var me := w.spawn_monster("mech", at.call(north * 15.0), 10, {"dormant": true})
	await frames(2)
	me.rotation.y = 0.0         # its back to the survivor, 15 m off (the old rule woke it at 23 m)
	await frames(60)
	Hearing.emit_noise(at.call(Vector3.ZERO), 40.0, "player", true)      # powered down it has no ears
	await frames(90)
	var slept := me.dormant
	me.rotation.y = PI          # now it faces them: the fan sweeps across where they stand
	var woke := false
	for i in 110:
		await frames(6)
		if not me.dormant:
			woke = true
			break
	check("boss: a dormant Sentinel sees only what its scanner sweeps", slept and woke and me.stage != "unaware", "behind it: dormant=%s; in the fan: woke=%s stage=%s (scanner t=%.1f)" % [str(slept), str(woke), me.stage, float((me.mem.scan as Node).get("t"))])
	var fwd := -me.global_transform.basis.z
	var m_front: float = hit.call(me, 100.0, -fwd)
	var m_back: float = hit.call(me, 100.0, fwd)
	hit.call(me, me.hp_max * 0.2, -fwd, me.global_position + Vector3(0, 0.6, 0))
	check("boss: the Sentinel's coolant pack and knees are its weak points", m_back > m_front * 1.6 and bool(me.mem.get("kneel", false)), "front %.0f back %.0f kneel=%s" % [m_front, m_back, str(me.mem.get("kneel", false))])
	me.hp = me.hp_max * 0.29
	await frames(240)
	var oc := me.phase == 2 and bool(me.mem.get("oc", false))
	me.hp = me.hp_max * 0.08
	await frames(40)
	var counting := me.mem.has("boom_t")
	for i in 80:
		await frames(6)
		if not is_instance_valid(me) or me.dead:
			break
	check("boss: the Sentinel overclocks, then self-destructs on a countdown", oc and counting and (not is_instance_valid(me) or me.dead), "overclock=%s countdown=%s" % [str(oc), str(counting)])
	sweep.call()
	await frames(2)
	# --- the Chairman: the pyramid is sealed until it opens to fire; his death shatters the board
	home.call()
	var ch := w.spawn_monster("chairman", at.call(north * 20.0), 9, {})
	var bm := w.spawn_monster("exec", at.call(Vector3(5, 0, -20)), 8, {})
	await frames(30)
	var crown: Vector3 = (ch.parts.crown as Node3D).global_position
	var sealed: float = hit.call(ch, 100.0, north, crown)
	ch.mem["open_t"] = ch.age_t + 5.0
	var eye: float = hit.call(ch, 100.0, north, crown)
	var body: float = hit.call(ch, 100.0, north)
	check("boss: the Chairman's pyramid is the weak point only while it is open", ch.phases == 3 and sealed < body * 0.5 and eye > body * 2.5, "sealed %.0f open %.0f body %.0f" % [sealed, eye, body])
	ch.phase = 3
	hit.call(ch, 9999999.0, north)
	await frames(110)
	check("boss: the Chairman's death shatters the board", (not is_instance_valid(ch) or ch.dead) and (not is_instance_valid(bm) or bm.dead))
	sweep.call()
	GameData._god = god
	GameData.hp = GameData.hp_max()
	GameData.world["time"] = hour
	p.hold_end()
	home.call()
	for g in guards:
		if is_instance_valid(g):
			g.set_physics_process(true)
	await frames(2)

# The Journey: Day One step by step, the roads, pay owed and paid at the gate, the pin, the
# beacon and its moving targets, the mini-mart run, the bunk, the stash gift, side jobs and saves.
func _journey_checks(w: World) -> void:
	await frames(45)      # the world's half-second tick has seen the survivor inside the walls
	var o := Journey.objective()
	var keys_ok := true
	for k in ["track", "name", "color", "text", "hint", "prog", "goal", "at", "index", "count"]:
		keys_ok = keys_ok and o.has(k)
	check("journey: objective fields", keys_ok and String(o.get("track", "")) == "dayone" and String(o.get("at", "")) == "stash" and int(o.get("index", 0)) == 1 and int(o.get("count", 0)) == Journey.DAYONE_FIRST.size(), str(o.get("text", "")))
	check("journey: beacon on the stash", w.beacon_at == "stash" and w.objective_pos("stash").distance_to(World.HAVEN) < 40.0, w.beacon_at)
	check("new world: the first day starts early", GameData.day() == 1 and GameData.time_of_day() >= 7.0 and GameData.time_of_day() < 7.6, "%.2f" % GameData.time_of_day())
	# the stash is not empty the first time anyone opens it
	var stash: Array = GameData.world.get("stash", [])
	var gift := {"melee": false, "ammo": 0, "bandage": 0, "food": 0}
	for e: Dictionary in stash:
		var id := String(e.id)
		if ItemDB.item_type(id) == "melee" and e.has("uid"):
			gift["melee"] = true
		elif id == String(ItemDB.WEAPONS[GameData.weapon("primary").id].ammo):
			gift["ammo"] = int(e.count)
		elif id == "bandage":
			gift["bandage"] = int(e.count)
		elif id == "beans":
			gift["food"] = int(e.count)
	check("stash: a new world's stash holds a gift", gift.melee and int(gift.ammo) > 0 and int(gift.bandage) == 2 and int(gift.food) == 1 and bool(GameData.world.get("stash_seeded", false)), str(gift))
	# every place a step names resolves to somewhere in the world (moving targets are checked below)
	var lost := []
	for tid: String in Journey.ROADS:
		for s: Dictionary in Journey.steps(tid):
			var at := String(s.at)
			if at != "" and not at.begins_with("@") and w.objective_pos(at) == Vector3.INF:
				lost.append(at)
	for s: Dictionary in Journey.DAYONE_FIRST:
		if w.objective_pos(String(s.at)) == Vector3.INF:
			lost.append(String(s.at))
	check("journey: every step's place resolves", lost.is_empty(), str(lost))
	# named spots: the dock is where the rod lies, the lakeshore is on dry land by the silverleaf
	var rod_d := 999.0
	for l in get_tree().get_nodes_in_group("loot"):
		if String((l as LootPickup).entry.get("id", "")) == "fishing_rod":
			rod_d = minf(rod_d, (l as Node3D).global_position.distance_to(w.objective_pos("dock")))
	var shore := w.objective_pos("lakeshore")
	var herbs_near := 0
	for n in get_tree().get_nodes_in_group("interactable"):
		if (n as Interactable).kind == "herb" and (n as Node3D).global_position.distance_to(shore) < 30.0:
			herbs_near += 1
	var shore_r := Vector2(shore.x - World.LAKE.x, shore.z - World.LAKE.z).length()
	check("journey: dock and lakeshore markers", rod_d < 3.0 and shore_r > World.LAKE_R and shore_r < World.LAKE_R + 16.0 and herbs_near >= 1, "rod %.1f m, shore %.1f m from centre, herbs %d" % [rod_d, shore_r, herbs_near])
	# moving targets: never inside Haven; a container not at Last Chance Gas and, of two, the one
	# on ground the survivor has not covered; the night hunt falls back on Pinewood
	var cpos := w.objective_pos("@container")
	var upos := w.objective_pos("@undead")
	w._dyn_pos.clear()
	var night_things := 0
	for mm in get_tree().get_nodes_in_group("monsters"):
		if (mm as Monster).kind in ["werewolf", "vampire"] and not (mm as Monster).dead:
			night_things += 1
	var night_p := w.objective_pos("@night")
	var none_ok := night_p != Vector3.INF and (night_things > 0 or (w.night_fallback and night_p.distance_to(w.objective_pos("pinewood")) < 1.0))
	var wolf := w.spawn_monster("werewolf", World.HAVEN + Vector3(0, 0.5, -70), 1, {"dormant": true})
	w._dyn_pos.clear()
	var npos := w.objective_pos("@night")
	var wolf_d := npos.distance_to(wolf.global_position) if npos != Vector3.INF else 999.0
	var wolf_real := not w.night_fallback
	wolf.queue_free()
	check("journey: moving targets resolve", cpos != Vector3.INF and w.zone_at(cpos) != "haven" and upos != Vector3.INF and none_ok and wolf_d < 3.0 and wolf_real, "container %s undead %s night %.1f" % [str(cpos), str(upos), wolf_d])
	# ground the survivor has covered counts as 110 m further away, and the gas station is never it
	var seen_keep: Dictionary = (GameData.stats.get("seen", {}) as Dictionary).duplicate()
	var seen_now: Dictionary = seen_keep.duplicate()
	seen_now[World._seen_key(cpos)] = 1
	GameData.stats["seen"] = seen_now
	w._dyn_pos.clear()
	var cpos2 := w.objective_pos("@container")
	GameData.stats["seen"] = seen_keep
	w._dyn_pos.clear()
	var gas_free := true
	for n in get_tree().get_nodes_in_group("interactable"):
		var gi := n as Interactable
		if gi.is_container() and gi.zone != "gas" and gi.global_position.distance_to(World.GAS) < 34.0:
			gas_free = gas_free and gi.global_position.distance_to(cpos) > 1.0 and gi.global_position.distance_to(cpos2) > 1.0
	check("journey: the container marker leads to new ground", cpos2 != Vector3.INF and World._seen_key(cpos2) != World._seen_key(cpos) and w.been_near(cpos) == false and cpos.distance_to(World.GAS) > 34.0 and cpos2.distance_to(World.GAS) > 34.0 and gas_free, "%s then %s" % [str(cpos), str(cpos2)])
	# home is inside the walls, not the wider safe zone
	check("haven: home is inside the walls", w.home and World.in_walls(World.HAVEN + Vector3(30, 0, 0)) and not World.in_walls(World.HAVEN + Vector3(40, 0, 0)) and w.zone_at(World.HAVEN + Vector3(40, 0, 0)) == "haven")
	# the first run is really there: the mart is stocked, loot on the way, the journal, a fuelled buggy
	var mart: Array[Interactable] = []
	var roadside: Interactable = null
	var on_road := 0
	var journal := false
	for n in get_tree().get_nodes_in_group("interactable"):
		var it := n as Interactable
		if it.is_container() and it.zone == "gas":
			mart.append(it)
		elif it.is_container() and it.global_position.distance_to(World.GAS) < 30.0:
			roadside = it
		if it.is_container() and it.global_position.x > 37.0 and it.global_position.x < 97.0 and absf(it.global_position.z - 165.0) < 12.0:
			on_road += 1
		if it.kind == "note" and String(it.data.get("note", "")) == "note_wolf" and it.global_position.distance_to(w.objective_pos("cabins")) < 14.0:
			journal = true
	var buggy := false
	for v in get_tree().get_nodes_in_group("vehicle"):
		var vv := v as Vehicle
		if vv.global_position.distance_to(World.HAVEN + Vector3(35, 0, 0)) < 16.0 and vv.fuel >= 40.0:
			buggy = true
	check("journey: first run is stocked", mart.size() >= 4 and roadside != null and on_road >= 3 and buggy, "mart=%d road=%d buggy=%s" % [mart.size(), on_road, str(buggy)])
	check("journey: journal placed in the cabin", journal)
	# the mini-mart: only what is inside counts, the haul can be cooked, the third one brings company
	var d1 := Journey.state("dayone")
	var gas_i := 0
	for i in Journey.DAYONE_FIRST.size():
		if String(Journey.DAYONE_FIRST[i].stat) == "loot_gas":
			gas_i = i
	d1["step"] = gas_i
	d1["prog"] = 0
	if roadside != null:
		roadside.interact(w.player)
	var outside_prog := int(d1.prog)
	mart[0].interact(w.player)
	mart[1].interact(w.player)
	var two := int(d1.prog)
	var quiet: bool = not GameData.stats.get("gas_ambush", false)
	# Day One's looting does not pre-fill the roads
	check("journey: the roads wait for Day One", int(Journey.state("salvage").prog) == 0 and int(Journey.state("salvage").step) == 0 and int(Journey.state("hunt").prog) == 0 and String(Journey.objective().get("hint_near", "")) != "", "salvage prog=%d" % int(Journey.state("salvage").prog))
	mart[2].interact(w.player)
	await frames(12)
	var cook_loot := 0
	var scrap_loot := 0
	for l in get_tree().get_nodes_in_group("loot"):
		var lp := l as LootPickup
		if lp.global_position.distance_to(World.GAS + Vector3(8, 0, 4)) < 12.0:
			if GameData.COOKABLE.has(String(lp.entry.get("id", ""))):
				cook_loot += 1
			elif String(lp.entry.get("id", "")) == "scrap":
				scrap_loot += 1
	check("mini-mart: only containers inside count", outside_prog == 0 and two == 2 and int(d1.step) == gas_i + 1, "outside=%d two=%d step=%d" % [outside_prog, two, int(d1.step)])
	check("mini-mart: the haul can be cooked", cook_loot >= 1 and scrap_loot >= 1, "cookable=%d scrap=%d" % [cook_loot, scrap_loot])
	var pack := 0
	var pack_lvl_ok := true
	for r: Array in w.director._rushers:
		var rm := r[0] as Monster
		if is_instance_valid(rm) and rm.state == "chase" and rm.target == w.player:
			pack += 1
			pack_lvl_ok = pack_lvl_ok and rm.level <= maxi(GameData.level, 1) and rm.global_position.distance_to(World.GAS) < 40.0
	var m_c := World.GAS + Vector3(8, 0, 4)
	var inside := 0
	for r: Array in w.director._rushers:
		var ip := (r[0] as Monster).global_position if is_instance_valid(r[0]) else Vector3.INF
		if absf(ip.x - m_c.x) < 5.8 and absf(ip.z - m_c.z) < 4.8:
			inside += 1
	check("mini-mart: the third container brings a pack", quiet and bool(GameData.stats.get("gas_ambush", false)) and pack == 5 and inside == 1 and pack_lvl_ok and w.director._gas_wave_t > 0.0, "pack=%d inside=%d" % [pack, inside])
	w.director.ambush_gas()
	await frames(6)
	check("mini-mart: the ambush happens once per survivor", w.director._rushers.size() == 5 and w.director._queue.is_empty(), "rushers=%d" % w.director._rushers.size())
	# the second wave comes for a survivor who stayed (and not for one who left)
	var away: bool = w.player.global_position.distance_to(World.GAS) > 45.0
	w.director._gas_wave_t = 0.01
	await frames(8)
	var after_far := w.director._rushers.size()
	var back := w.player.global_position
	w._covered_t = 5.0      # (the world's home check does not get to see this hop)
	w.player.global_position = m_c + Vector3(0, 0.3, 0)
	w.director._gas_wave_t = 0.01
	await frames(8)
	var after_near := w.director._rushers.size()
	w.player.global_position = back
	check("mini-mart: a second wave for a survivor who stays", away and after_far == 5 and after_near == 7 and w.director._gas_wave_t < 0.0, "far=%d near=%d" % [after_far, after_near])
	for r: Array in w.director._rushers:
		if is_instance_valid(r[0]):
			(r[0] as Node).queue_free()      # they would chase the test all the way home
	w.director._rushers.clear()
	d1["step"] = 0
	d1["prog"] = 0
	# Day One, one event at a time, driven from the step list
	var walked := true
	var sh0 := GameData.shards
	var pay := 0
	for s: Dictionary in Journey.DAYONE_FIRST:
		var cur := Journey.current("dayone")
		walked = walked and not cur.is_empty() and String(cur.stat) == String(s.stat)
		if int(s.goal) > 1:
			Journey.event(String(s.stat))
			walked = walked and int(Journey.state("dayone").prog) == 1 and int(Journey.objective().prog) == 1
			if String(s.stat) == "loot_gas":
				walked = walked and w.beacon_at == "gas"
			Journey.event(String(s.stat), int(s.goal) - 1)
		else:
			Journey.event(String(s.stat))
		pay += int(s.get("shards", 0))
	check("journey: day one walks step by step", walked and Journey.dayone_done() and not Journey.track_ids().has("dayone"), "step=%d" % int(Journey.state("dayone").step))
	check("journey: day one pays", GameData.shards == sh0 + pay and GameData.count_item("raw_meat") >= 1, "shards %d -> %d" % [sh0, GameData.shards])
	# the raw meat at the gate is a fallback: a survivor who brought something to cook gets none
	var home_i := 0
	for i in Journey.DAYONE_FIRST.size():
		if String(Journey.DAYONE_FIRST[i].stat) == "zone_haven":
			home_i = i
	var meat0 := GameData.count_item("raw_meat")
	d1["step"] = home_i
	d1["prog"] = 0
	d1["done"] = false
	Journey.event("zone_haven")
	var meat1 := GameData.count_item("raw_meat")
	d1["step"] = Journey.DAYONE_FIRST.size()
	d1["done"] = true
	GameData.journey_changed.emit()
	check("journey: no fallback meat when the haul is cookable", meat0 >= 1 and meat1 == meat0 and Journey.dayone_done(), "%d -> %d" % [meat0, meat1])
	# a reward gun comes with something to fire
	var ammo0 := {}
	for aid: String in ItemDB.AMMO_PACK:
		ammo0[aid] = GameData.count_item(aid)
	var guns0 := {}
	for e: Dictionary in GameData.inventory:
		if ItemDB.item_type(String(e.id)) == "weapon":
			guns0[int(e.uid)] = true
	GameData.grant_reward("@weapon")
	var new_gun := {}
	for e: Dictionary in GameData.inventory:
		if ItemDB.item_type(String(e.id)) == "weapon" and not guns0.has(int(e.uid)):
			new_gun = e
	var new_ammo := String(ItemDB.WEAPONS[new_gun.id].ammo) if not new_gun.is_empty() else ""
	check("reward gun comes with ammo", new_ammo != "" and GameData.count_item(new_ammo) > int(ammo0.get(new_ammo, 0)), "%s +%d %s" % [str(new_gun.get("id", "?")), GameData.count_item(new_ammo) - int(ammo0.get(new_ammo, 0)) if new_ammo != "" else 0, new_ammo])
	# the pin
	var first_pin := Journey.pinned()
	Journey.cycle_pin()
	var second_pin := Journey.pinned()
	Journey.pin("cure")
	var third_pin := Journey.pinned()
	Journey.pin("dayone")
	Journey.pin("nonsense")
	check("journey: pin and cycle_pin", first_pin == Journey.ROADS[0] and second_pin == Journey.ROADS[1] and third_pin == "cure" and Journey.pinned() == "cure" and w.beacon_at == String(Journey.STEPS["cure"][0].at), "%s %s %s" % [first_pin, second_pin, third_pin])
	# a road advances and, inside Haven, pays on the spot
	Journey.pin("salvage")
	var s0: Dictionary = Journey.STEPS["salvage"][0]
	var s1: Dictionary = Journey.STEPS["salvage"][1]
	var sh1 := GameData.shards
	Journey.state("salvage")["prog"] = 0
	Journey.event(String(s0.stat), int(s0.goal) - 1)
	var mid := int(Journey.objective().prog)
	Journey.event(String(s0.stat))
	var nxt := Journey.objective()
	check("journey: road advances and pays at home", w.home and mid == int(s0.goal) - 1 and int(Journey.state("salvage").step) == 1 and GameData.shards == sh1 + int(s0.shards) and int(nxt.index) == 2 and String(nxt.at) == String(s1.at) and Journey.owed_count() == 0, "prog=%d step=%d" % [mid, int(Journey.state("salvage").step)])
	# out in the valley the same thing is owed, and Haven pays it at the gate
	w.home = false
	var h0: Dictionary = Journey.STEPS["hunt"][0]
	var h1: Dictionary = Journey.STEPS["hunt"][1]
	var sh2 := GameData.shards
	var inv2 := GameData.inventory.size()
	var xp2 := GameData.xp + GameData.level * 100000
	Journey.event(String(h0.stat), int(h0.goal))
	Journey.event(String(h1.stat), int(h1.goal))
	var owed := Journey.owed().duplicate(true)
	var owed_sh := int(h0.get("shards", 0)) + int(h1.get("shards", 0))
	var owed_rw := []
	for hs: Dictionary in [h0, h1]:
		if String(hs.get("reward", "")) != "":
			owed_rw.append(String(hs.reward))
	check("journey: pay earned outside Haven is owed", int(Journey.state("hunt").step) == 2 and int(owed.shards) == owed_sh and (owed.rewards as Array) == owed_rw and GameData.shards == sh2 and GameData.inventory.size() == inv2 and GameData.xp + GameData.level * 100000 > xp2 and int(Journey.objective().get("owed", 0)) == Journey.owed_count() and Journey.owed_count() == 1 + owed_rw.size(), "owed=%s" % str(owed))
	w.home = true
	Journey.event("zone_haven")
	check("journey: Haven pays what it owes at the gate", GameData.shards == sh2 + owed_sh and GameData.inventory.size() >= inv2 + owed_rw.size() and Journey.owed_count() == 0 and int(Journey.owed().shards) == 0 and (Journey.owed().rewards as Array).is_empty(), "shards %d -> %d" % [sh2, GameData.shards])
	# the bunk: a nap is not a night, and nobody sleeps through a siege
	var bed: Interactable = null
	for n in get_tree().get_nodes_in_group("interactable"):
		if (n as Interactable).kind == "bed":
			bed = n as Interactable
	var hv := Journey.state("haven")
	var night_i := 0
	for i in Journey.STEPS["haven"].size():
		if String(Journey.STEPS["haven"][i].stat) == "sleep_night":
			night_i = i
	hv["step"] = night_i
	hv["prog"] = 0
	GameData.world["day"] = 1
	GameData.world["time"] = 12.0
	bed.interact(w.player)
	var nap_step := int(hv.step)
	var nap_t := GameData.time_of_day()
	GameData.world["time"] = 21.0
	bed.interact(w.player)
	check("haven: sleep_night needs the dark", nap_step == night_i and absf(nap_t - 15.0) < 0.2 and int(hv.step) == night_i + 1 and GameData.day() == 2 and absf(GameData.time_of_day() - 7.0) < 0.2, "nap step %d t=%.1f; night step %d day %d t=%.1f" % [nap_step, nap_t, int(hv.step), GameData.day(), GameData.time_of_day()])
	GameData.world["day"] = 3
	GameData.world["time"] = 20.0
	var why := w.director.siege_blocks_sleep()
	bed.interact(w.player)
	var held: bool = GameData.day() == 3 and absf(GameData.time_of_day() - 20.0) < 0.1
	GameData.world["time"] = 12.0
	var day_ok := w.director.siege_blocks_sleep() == ""
	GameData.world["day"] = 1
	check("haven: no sleeping through a siege night", why.contains("22:00") and held and day_ok, why)
	# the level step is set, not counted
	hv["step"] = Journey.steps("haven").size() - 1
	hv["prog"] = 0
	Journey.event_set("level", 4)
	var early := bool(hv.get("done", false))
	Journey.event_set("level", 10)
	check("journey: event_set(level) ends the road", not early and bool(Journey.state("haven").done) and Journey.current("haven").is_empty() and int(Journey.state("haven").step) == Journey.steps("haven").size(), "step=%d" % int(Journey.state("haven").step))
	# side jobs: none repeats a road step, they count the same events, they are claimed at the board
	var road_stats := {}
	for tid: String in Journey.ROADS:
		for s: Dictionary in Journey.STEPS[tid]:
			road_stats[String(s.stat)] = true
	var dupes := []
	for q in GameData.QUEST_POOL:
		if road_stats.has(String(q.stat)):
			dupes.append(String(q.id))
	check("side jobs: none repeats a road step", dupes.is_empty() and GameData.QUEST_POOL.size() >= 10 and GameData.QUEST_POOL.size() <= 12, str(dupes))
	var keep_q: Array = GameData.world.get("quests", [])
	check("side jobs: three on the board", keep_q.size() == 3)
	# the board does not offer a new survivor a job in a place that would kill them
	var lvl_keep := GameData.level
	var gated := true
	for lv in [1, 3]:
		GameData.level = lv
		for rep_i in 6:
			GameData.world["quests"] = []
			GameData._refill_quests()
			for q in GameData.world["quests"]:
				gated = gated and int(GameData.quest_def(String(q.id)).get("lvl", 1)) <= lv
			gated = gated and (GameData.world["quests"] as Array).size() == 3
	GameData.level = lvl_keep
	GameData.world["quests"] = keep_q
	check("side jobs: gated by level", gated and int(GameData.quest_def("yard_sale").get("lvl", 1)) > 3)
	# a find for the stash is not the starting kit and not ammo for a gun in hand
	var rifle_ammo := String(ItemDB.WEAPONS[GameData.weapon("primary").id].ammo)
	var kit_ids: Dictionary = (GameData.stats.get("kit", {}) as Dictionary).get("ids", {})
	check("stash: what counts as a find", GameData.is_live_ammo(rifle_ammo) and not GameData.is_find({"id": rifle_ammo, "count": 500}) and not GameData.is_find(GameData.weapon("primary"))
		and kit_ids.has("frag") and not GameData.is_find({"id": "frag", "count": int(kit_ids["frag"])}) and GameData.is_find({"id": "frag", "count": int(kit_ids["frag"]) + 1})
		and GameData.is_find({"id": "gold_ring", "count": 1}) and GameData.is_find(ItemDB.roll_weapon("smg", 2, 1)), str(kit_ids))
	GameData.world["quests"] = [{"id": "leg_breaker", "progress": 0, "done": false}]
	var lb := GameData.quest_def("leg_breaker")
	for i in int(lb.goal):
		GameData.register_kill("runner", "undead", false, 5)
	var job_done: bool = GameData.world["quests"][0].done
	var sh3 := GameData.shards
	var claimed := GameData.claim_quests()
	check("side jobs: counted and claimed", job_done and claimed == 1 and GameData.shards == sh3 + int(lb.shards) and (GameData.world["quests"] as Array).size() == 3, "claimed=%d" % claimed)
	# a board saved by an older version: jobs that no longer exist come down, the rest stay
	GameData.world["quests"] = [{"id": "thin_herd", "progress": 3, "done": false}, {"id": "headhunter", "progress": 2, "done": false}, {"id": "camp_cook", "progress": 5, "done": true}]
	GameData.save_world()
	GameData.load_world()
	var q2: Array = GameData.world.get("quests", [])
	var known := true
	var kept := false
	for q in q2:
		known = known and not GameData.quest_def(String(q.id)).is_empty()
		kept = kept or (String(q.id) == "headhunter" and int(q.progress) == 2)
	check("side jobs: unknown ids are dropped on load", q2.size() == 3 and known and kept and GameData.claim_quests() == 0, str(q2))
	# saves: the roads with the world, Day One with the survivor
	var renown0 := Journey.renown()
	GameData.save_survivor()
	GameData.world["journey"] = {}
	GameData.stats.erase("dayone")
	GameData.load_world()
	var loaded := GameData.load_survivor()
	check("journey: save and reload keeps progress", loaded and Journey.dayone_done() and int(Journey.state("salvage").step) == 1 and int(Journey.state("hunt").step) == 2 and bool(Journey.state("haven").done) and Journey.pinned() == "salvage" and Journey.renown() == renown0, "renown %d -> %d  hunt %d salvage %d cure %d haven %d" % [renown0, Journey.renown(), int(Journey.state("hunt").step), int(Journey.state("salvage").step), int(Journey.state("cure").step), int(Journey.state("haven").step)])
	# a save from before the Journey has neither key: both start clean
	var keep_j: Dictionary = GameData.world["journey"]
	var keep_d: Dictionary = GameData.stats["dayone"]
	GameData.world.erase("journey")
	GameData.stats.erase("dayone")
	var fresh := Journey.objective()
	check("journey: old saves start clean", not fresh.is_empty() and int(Journey.state("hunt").step) == 0 and GameData.world.has("journey") and GameData.stats.has("dayone"), str(fresh.get("text", "")))
	GameData.world["journey"] = keep_j
	GameData.stats["dayone"] = keep_d
	GameData.journey_changed.emit()
	await frames(2)
	_fun_checks(w)

# The loop's rewards: the rising loot floor, Mags' shelf, step-up rewards, milestone ticks, feats,
# curses held back until Day One is done, the Scrapjaw step, and the grave run's safe ways home.
func _fun_checks(w: World) -> void:
	# containers: whatever the dice do, an Uncommon by the 5th and a Rare by the 20th
	var worst_u := 0
	var worst_r := 0
	for trial in 20:
		var pity := {}
		var first_u := 99
		var first_r := 99
		for n in range(1, 31):
			for g: Dictionary in ItemDB.pity_roll(pity, [{"id": "beans", "count": 1}], 3):
				if int(g.rarity) >= 1:
					first_u = mini(first_u, n)
				if int(g.rarity) >= 2:
					first_r = mini(first_r, n)
		worst_u = maxi(worst_u, first_u)
		worst_r = maxi(worst_r, first_r)
	var held := {}
	for n in 12:
		ItemDB.pity_roll(held, [], 3, 0.0, false)      # a row of fridges and tills counts but never pays
	var paid := ItemDB.pity_roll(held, [], 3)
	check("loot: the floor rises", worst_u == 5 and worst_r >= 15 and worst_r <= 20 and paid.size() == 1 and int(paid[0].rarity) >= 1, "first uncommon by %d, first rare by %d" % [worst_u, worst_r])
	# Mags: a pack of rounds costs real shards, and two step-ups are always within reach
	var menu: GameMenu = w.hud.menu
	menu._stock.clear()
	menu._roll_stock()
	var deals := 0
	var deal_ok := true
	var ammo_log := ""
	var ammo_min := 999
	for s: Dictionary in menu._stock:
		if s.get("deal", false):
			deals += 1
			deal_ok = deal_ok and GameData.is_upgrade(s) and menu._price(s) <= 85 + 30 * GameData.level and menu._price(s) > ItemDB.sell_price(s.merged({"paid": menu._price(s)}))
			ammo_log += "%s r%d L%d %d/%d up=%s  " % [String(s.id), int(s.rarity), int(s.level), menu._price(s), ItemDB.sell_price(s), str(GameData.is_upgrade(s))]
		elif ItemDB.item_type(String(s.id)) == "ammo":
			ammo_min = mini(ammo_min, menu._price(s))
	check("trader: step-ups in reach, ammo priced by the pack", deals == 2 and deal_ok and ammo_min >= 15 and ItemDB.sell_price({"id": "ammo_9mm", "count": 40}, 40) < ItemDB.buy_price({"id": "ammo_9mm", "count": 40}), "deals=%d [%s] ammo from %d" % [deals, ammo_log, ammo_min])
	# the early roads pay gear that beats the kit
	var ups := true
	for tok: String in ["@weapon_up", "@armor_up", "@pack_up", "@melee_up"]:
		var before := {}
		for e: Dictionary in GameData.inventory:
			before[int(e.get("uid", 0))] = true
		GameData.grant_reward(tok)
		for e: Dictionary in GameData.inventory.duplicate():
			if ItemDB.is_unique(String(e.id)) and not before.has(int(e.uid)):
				ups = ups and int(e.rarity) >= 1 and GameData.is_upgrade(e)
				GameData.remove_uid(int(e.uid))
	check("rewards: step-ups beat the starting kit", ups and String(Journey.STEPS["salvage"][0].get("reward", "")) == "@weapon_up" and String(Journey.STEPS["hunt"][0].get("reward", "")) == "@armor_up")
	# a counted step ticks at each third; a feat for the first kill of a kind
	var ticks := []
	var feats := []
	var on_tick := func(tid: String, prog: int, goal: int, xp: int) -> void: ticks.append([tid, prog, goal, xp])
	var on_feat := func(title: String, _sub: String, _c: Color, _xp: int) -> void: feats.append(title)
	GameData.journey_tick.connect(on_tick)
	GameData.feat_shown.connect(on_feat)
	var hs := Journey.state("hunt")
	var hs_keep := hs.duplicate()
	hs["step"] = 0
	hs["prog"] = 0
	hs["done"] = false
	GameData.stats.erase("bestiary")
	GameData._streak_n = 0
	GameData._streak_ms = 0
	for i in 10:
		GameData.register_kill("walker", "undead", false, 5)
	var mid_prog := int(hs.prog)
	check("journey: milestones tick inside a step", ticks.size() == 2 and int(ticks[0][1]) == 5 and int(ticks[1][1]) == 10 and int(ticks[0][3]) > 0 and mid_prog == 10, str(ticks))
	check("feats: first blood and a streak", feats.has("FIRST BLOOD: WALKER") and feats.count("FIRST BLOOD: WALKER") == 1 and feats.has("THREE IN A ROW"), str(feats))
	# the Scrapjaw step counts raiders at the yard, not a psycho out in the wastes
	hs["step"] = 4
	hs["prog"] = 0
	var pos_keep := GameData.player_pos
	GameData.player_pos = World.HAVEN
	GameData.register_kill("psycho", "raider", false, 5)
	var far_prog := int(hs.prog)
	GameData.player_pos = World.RAIDERS + Vector3(60, 0, 0)
	GameData.register_kill("raider", "raider", false, 5)
	check("hunt: Scrapjaw kills count at the yard only", String(Journey.STEPS["hunt"][4].stat) == "kill_scrapjaw" and far_prog == 0 and int(hs.prog) == 1, "far=%d near=%d" % [far_prog, int(hs.prog)])
	GameData.player_pos = pos_keep
	for k in hs_keep:
		hs[k] = hs_keep[k]
	GameData.journey_tick.disconnect(on_tick)
	GameData.feat_shown.disconnect(on_feat)
	# no curse on Day One; afterwards the first one starts low and names its cure
	var d1 := Journey.state("dayone")
	GameData.cure_curse()
	d1["done"] = false
	GameData.infect("rot", 22.0)
	var clean := GameData.curse == ""
	d1["done"] = true
	GameData.stats.erase("curse_seen")
	GameData.infect("rot", 22.0)
	check("curses: none on Day One, the first one explained", clean and GameData.curse == "rot" and GameData.curse_progress <= 10.0 and GameData.curse_minutes_left() >= 15 and GameData.cure_item() == "antiviral" and ItemDB.buy_price({"id": "antiviral", "count": 1}) <= 120, "progress %.0f, %d min" % [GameData.curse_progress, GameData.curse_minutes_left()])
	GameData.cure_curse()
	# the grave run: at night the bunk comes first, the hint names the ground, Mags can haul it home
	var graves_keep: Array = GameData.world.get("graves", [])
	var stash_keep: Array = (GameData.world.get("stash", []) as Array).duplicate(true)
	var d_keep: Dictionary = GameData.stats["dayone"]
	var t_keep := GameData.time_of_day()
	GameData.world["graves"] = [{"pos": [-200.0, 0.0, 0.0], "name": "Old Timer", "level": 4, "curse": "", "items": [{"id": "beans", "count": 3}, ItemDB.roll_weapon("smg", 2, 1)], "shards": 90, "day": 1, "gid": 424242}]
	GameData.stats["dayone"] = {"step": 0, "prog": 0, "done": false, "kind": "again"}
	GameData.world["time"] = 21.0
	GameData.world["day"] = 1
	Journey.event("use_stash")
	var night_steps := Journey.steps("dayone").size()
	var night_cur := String(Journey.current("dayone").get("stat", ""))
	var gi := Journey.grave_info()
	var hint := String(Journey.objective().get("hint", ""))
	Journey.event("sleep_night")
	var after_sleep := Journey.objective()
	var sh_g := GameData.shards
	var fetched := Journey.fetch_grave()
	var in_stash := 0
	for s: Dictionary in GameData.world.get("stash", []):
		if String(s.id) == "smg" or String(s.id) == "beans":
			in_stash += 1
	check("grave run: sleep first at night, and Mags can haul it home", night_steps == 4 and night_cur == "sleep_night" and String(gi.get("zone", "")) == "forest" and String(after_sleep.get("at", "")) == "grave" and String(after_sleep.get("hint", "")).contains("PINEWOOD") and String(after_sleep.get("hint", "")).contains("LV 4")
		and fetched and (GameData.world.get("graves", []) as Array).is_empty() and in_stash >= 2 and GameData.shards == sh_g + int(Journey.DAYONE_AGAIN[2].shards) and String(Journey.current("dayone").get("stat", "")) == "cook", "steps=%d cur=%s zone=%s at=%s fetched=%s stash=%d shards=%d->%d now=%s hint=%s / %s" % [night_steps, night_cur, String(gi.get("zone", "")), String(after_sleep.get("at", "")), str(fetched), in_stash, sh_g, GameData.shards, String(Journey.current("dayone").get("stat", "")), hint, String(after_sleep.get("hint", ""))])
	# opening a grave by hand: the shards and what is useful come over, a twin of the rifle in hand stays
	var g2 := {"pos": [-200.0, 0.0, 0.0], "name": "Old Timer", "level": 1, "curse": "", "day": 1, "gid": 434343, "shards": 33,
		"items": [ItemDB.roll_weapon(String(GameData.weapon("primary").id), 1, 0), {"id": "bandage", "count": 2}, {"id": "fuel_can", "count": 40}]}
	GameData.world["graves"] = [g2]
	var gn := Interactable.new().setup("grave", 1, {"data": g2})
	w.add_child(gn)
	gn.global_position = Vector3(-200, 0, 0)
	var sh_o := GameData.shards
	# (with only the worn gear in the pack, whatever the tests above have piled into it)
	var inv_keep: Array = GameData.inventory
	var lean: Array = []
	for e: Dictionary in inv_keep:
		if int(e.get("uid", 0)) != 0 and GameData.is_equipped(int(e.uid)):
			lean.append(e)
	GameData.inventory = lean
	GameData.touch()
	var band0 := GameData.count_item("bandage")
	var load0 := float(GameData.derived().weight)
	gn.interact(w.player)
	var twin_left := false
	for it: Dictionary in g2.get("items", []):
		twin_left = twin_left or ItemDB.item_type(String(it.id)) == "weapon"
	check("grave: hands over what is useful and fits", GameData.shards == sh_o + 33 and GameData.count_item("bandage") == band0 + 2 and twin_left and float(GameData.derived().weight) <= maxf(load0 + 0.25, float(GameData.derived().carry)) + 0.01 and (GameData.world.get("graves", []) as Array).size() == 1 and gn.prompt().contains("rest of"), "left=%d load=%.1f/%.0f" % [(g2.get("items", []) as Array).size(), float(GameData.derived().weight), float(GameData.derived().carry)])
	GameData.inventory = inv_keep
	GameData.touch()
	gn.queue_free()
	GameData.world["graves"] = graves_keep
	GameData.world["stash"] = stash_keep
	GameData.stats["dayone"] = d_keep
	GameData.world["time"] = t_keep
	GameData.journey_changed.emit()

func _ready() -> void:
	print("SMOKETEST: begin")
	# isolate saves from a real player's world
	for p in [GameData.SURVIVOR_PATH, GameData.WORLD_PATH]:
		if FileAccess.file_exists(p):
			DirAccess.copy_absolute(ProjectSettings.globalize_path(p), ProjectSettings.globalize_path(p + ".bak"))
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	GameData.load_world()
	await get_tree().process_frame
	main = load("res://scenes/Main.tscn").instantiate()
	add_child(main)
	await frames(5)
	check("title ui", main.title_ui != null and is_instance_valid(main.title_ui))
	main._clear_title()
	GameData.start_new("Testee", "soldier", {})
	check("kit: soldier has AR + knife", GameData.weapon("primary").get("id", "") == "ar" and GameData.weapon("melee").get("id", "") == "knife")
	var t0 := Time.get_ticks_msec()
	await main._start_game(false)
	print("SMOKETEST: world built in %d ms" % (Time.get_ticks_msec() - t0))
	await frames(30)
	var w: World = main.game_world
	check("world", w != null)
	var p: Player = w.player
	GameData.force_captured = true
	var mons := get_tree().get_nodes_in_group("monsters").size()
	check("monsters placed", mons > 120, "count=%d" % mons)
	check("containers placed", get_tree().get_nodes_in_group("interactable").size() > 120, "count=%d" % get_tree().get_nodes_in_group("interactable").size())
	check("vehicles", get_tree().get_nodes_in_group("vehicle").size() == 3)
	check("pois", w.pois.size() >= 12, "count=%d" % w.pois.size())
	check("player at haven", p.global_position.distance_to(World.HAVEN) < 34.0 and w.zone_at(p.global_position) == "haven", str(p.global_position))
	check("player on ground", p.is_on_floor(), "y=%.2f" % p.global_position.y)
	await _journey_checks(w)
	# --- gunplay against a walker placed in front of us in an open field
	var gz := 108.0
	p.teleport(Vector3(0, w.height(0, gz) + 0.3, gz), 0.0)
	await frames(20)
	check("player grounded on the road", p.is_on_floor(), "y=%.2f" % p.global_position.y)
	var walker := w.spawn_monster("walker", Vector3(0, w.height(0, gz - 7.0) + 0.3, gz - 7.0), 1, {"idle": "stand"})
	await frames(5)
	var hp0 := walker.hp
	p.pitch = 0.0
	p.cam_pivot.rotation.x = 0.0
	var aim := walker.aim_point(false) - p.cam.global_position
	p.pitch = atan2(aim.y, Vector2(aim.x, aim.z).length())
	await frames(2)
	var ammo0 := int(p.winst.ammo)
	var xp0 := GameData.xp + GameData.level * 100000
	p.fire_cd = 0.0
	p._shoot()
	await frames(2)
	check("shot consumes ammo", int(p.winst.ammo) == ammo0 - 1)
	check("recoil kicks", p.recoil.x > 0.0, "recoil=%s" % str(p.recoil))
	var alive := is_instance_valid(walker)
	check("walker took damage", not alive or walker.hp < hp0 or walker.dead, "hp %.0f -> %.0f" % [hp0, walker.hp if alive else 0.0])
	for i in 8:
		if not is_instance_valid(walker) or walker.dead:
			break
		p.fire_cd = 0.0
		var aim2 := walker.aim_point(false) - p.cam.global_position
		p.pitch = atan2(aim2.y, Vector2(aim2.x, aim2.z).length())
		p.look_at_yaw(walker.global_position)
		await frames(2)
		p._shoot()
		await frames(2)
		if is_instance_valid(walker):
			print("SMOKETEST   shot %d walker hp %.0f dist %.1f" % [i, walker.hp, walker.global_position.distance_to(p.global_position)])
	check("walker killed", not is_instance_valid(walker) or walker.dead)
	check("kill xp", GameData.xp + GameData.level * 100000 > xp0)
	# --- monster brains: the framework and the walker
	await _brain_checks(w, p)
	await _raider_checks(w, p)
	await _beast_checks(w, p)
	await _undead_checks(w, p)
	await _boss_checks(w, p)
	# --- ADS zoom
	var fov0 := p.cam.fov
	p.ads_t = 1.0
	for i in 20:
		p._camera(1.0 / 60.0)
	check("ADS zooms FOV", p.cam.fov < fov0 - 5.0, "%.1f -> %.1f" % [fov0, p.cam.fov])
	p.ads_t = 0.0
	# --- reload
	p.winst["ammo"] = 3
	p._end_act()
	p._try_reload()
	check("reload started", p.act == "reload")
	await frames(int(p.act_dur * 60.0) + 10)
	check("reload filled mag", int(p.winst.ammo) == p._mag_size(), "ammo=%d" % int(p.winst.ammo))
	# --- swap
	p._swap_to("secondary")
	await frames(60)
	check("swap to secondary", GameData.active_slot == "secondary" and p.winst.get("id", "") == "pistol", GameData.active_slot)
	p._swap_to("primary")
	await frames(60)
	# --- melee
	var m2 := w.spawn_monster("walker", p.global_position - p.global_transform.basis.z * 1.6 + Vector3(0, 0.2, 0), 1, {"idle": "stand"})
	await frames(4)
	var mh := m2.hp
	p.pitch = -0.1
	p._start_melee()
	await frames(40)
	check("melee hits", not is_instance_valid(m2) or m2.hp < mh, "hp %.0f" % (m2.hp if is_instance_valid(m2) else -1.0))
	check("melee viewmodel restored", p.vm_mode == "gun")
	# (the walker would otherwise grab the survivor and slow the movement checks below)
	if is_instance_valid(m2):
		m2.queue_free()
	p.hold_end()
	# --- slide
	p.stance = "stand"
	p.sprinting = true
	p.velocity = -p.global_transform.basis.z * 8.0
	await frames(1)
	p.sprinting = true
	p._press_crouch()
	check("slide", p.stance == "slide")
	await frames(70)
	# --- containers & pickups
	var crate := w.container("crate", p.global_position + Vector3(2, -0.5, 0), 0.0, "", 3)
	await frames(2)
	var loot0 := get_tree().get_nodes_in_group("loot").size()
	crate.interact(p)
	await frames(2)
	check("container opens", crate.looted)
	var lp := LootPickup.new()
	lp.entry = {"id": "beans", "count": 3}
	w.add_child(lp)
	lp.global_position = p.global_position + Vector3(0, 1, 0)
	var b0 := GameData.count_item("beans")
	lp.interact(p)
	check("pickup adds item", GameData.count_item("beans") == b0 + 3)
	var gun := ItemDB.roll_weapon("shotgun", 5, 4)
	check("legendary shotgun named", ItemDB.display_name(gun) == "Meat Grinder", ItemDB.display_name(gun))
	check("weapon stats resolve", ItemDB.weapon_stats(gun).pellets == 13)
	# --- survival
	var h0 := GameData.hunger
	for i in 120:
		GameData.survival_tick(0.5, {"ambient": 0.0, "fire": false, "wet": false, "sprinting": true})
	check("hunger drains", GameData.hunger < h0, "%.1f -> %.1f" % [h0, GameData.hunger])
	check("cold drops body temp", GameData.body_temp < 37.0, "%.2f" % GameData.body_temp)
	GameData.add_item("raw_meat", 1)
	var menu: GameMenu = w.hud.menu
	menu.open_station("campfire", null)
	await get_tree().process_frame
	var cooked0 := GameData.count_item("cooked_meat")
	for r in GameMenu.RECIPES:
		if r.out == "cooked_meat":
			GameData.remove_item("raw_meat", 1)
			GameData.add_entry({"id": "cooked_meat", "count": 1})
	menu.close()
	check("cooking", GameData.count_item("cooked_meat") == cooked0 + 1)
	GameData.use_item("cooked_meat")
	# --- curses: wolf bite -> turn at night -> cure
	# a walker from the earlier fights may have bitten us (the Rot); start from a clean survivor
	if GameData.curse != "":
		GameData.cure_curse()
	GameData.infect("wolf", 100.0)
	GameData.curse_progress = 100.0
	GameData.world["time"] = 23.0
	GameData.survival_tick(0.1, {"ambient": 5.0})
	check("lycanthropy turns at night", GameData.turned and GameData.form == "wolf", GameData.form)
	await frames(2)
	check("wolf claws viewmodel", p.vm_mode == "melee")
	GameData.add_item("silverleaf_tincture", 1)
	GameData.use_item("silverleaf_tincture")
	check("tincture cures", GameData.curse == "" and GameData.form == "human")
	GameData.world["time"] = 12.0
	await frames(2)
	# --- vehicle
	var car: Vehicle = get_tree().get_nodes_in_group("vehicle")[0]
	var cp0 := car.global_position
	car.enter(p)
	check("enter vehicle", p.in_vehicle == car)
	Input.action_press("move_forward")
	await frames(150)
	Input.action_release("move_forward")
	var moved := car.global_position.distance_to(cp0)
	check("vehicle drives", moved > 3.0, "moved %.1fm fuel %.1f" % [moved, car.fuel])
	car.exit()
	await frames(2)
	check("exit vehicle", p.in_vehicle == null)
	# --- gaunt hears noise
	var gaunt: Monster = null
	for m in get_tree().get_nodes_in_group("monsters"):
		if m.kind == "gaunt" and m.dormant:
			gaunt = m
			break
	if gaunt != null:
		# a sleeping Gaunt sleeps through noise the survivor is nowhere near (a rocket up on the
		# parade ground), and wakes to it when they are on its floor within 60 m
		var far_ok: bool = not gaunt._player_close(60.0)
		Hearing.emit_noise(gaunt.global_position + Vector3(10, 0, 0), 40.0, "explosion", false)
		check("gaunt sleeps through noise far from the survivor", far_ok and gaunt.dormant, gaunt.state)
		var gback := p.global_position
		p.global_position = gaunt.global_position + Vector3(14, 0.3, 0)
		Hearing.emit_noise(gaunt.global_position + Vector3(10, 0, 0), 40.0, "player", false)
		check("gaunt wakes on noise", not gaunt.dormant and gaunt.state in ["investigate", "chase"], gaunt.state)
		gaunt.queue_free()
		p.global_position = gback
	else:
		check("gaunt exists", false)
	# --- director horde
	var before := get_tree().get_nodes_in_group("monsters").size()
	w.director.horde_rush()
	await frames(40)
	check("horde rush spawns", get_tree().get_nodes_in_group("monsters").size() > before + 8, "%d -> %d" % [before, get_tree().get_nodes_in_group("monsters").size()])
	# --- explosion
	var m3 := w.spawn_monster("walker", p.global_position + Vector3(4, 0.2, 0), 1, {})
	await frames(3)
	Combat.explode(m3.global_position, 5.0, 300.0, p)
	await frames(2)
	check("explosion kills", not is_instance_valid(m3) or m3.dead)
	# --- save / load round trip
	GameData.add_item("gold_ring", 2)
	check("save", GameData.save_survivor())
	var name0 := GameData.char_name
	GameData.inventory.clear()
	check("load", GameData.load_survivor() and GameData.char_name == name0 and GameData.count_item("gold_ring") == 2)
	# --- navmesh
	for i in 2400:
		if World.nav_ready:
			break
		await get_tree().physics_frame
	check("navmesh baked", World.nav_ready)
	# --- permadeath
	GameData.infect("rot", 100.0)
	GameData.curse_progress = 60.0
	var graves0: int = GameData.world.get("graves", []).size()
	GameData.take_damage(99999.0, "a test")
	await frames(3)
	check("death", not GameData.alive)
	check("grave recorded", GameData.world.get("graves", []).size() == graves0 + 1)
	check("memorial recorded", GameData.world.get("memorial", []).back().get("curse", "") == "rot")
	check("survivor save deleted", not GameData.has_survivor())
	# --- the next survivor: Day One is the short "again" chain, with the grave run in it
	var stash_n: int = (GameData.world.get("stash", []) as Array).size()
	GameData.start_new("Second", "drifter", {})
	var again := Journey.steps("dayone")
	check("journey: next survivor walks the grave chain", String(Journey.state("dayone").get("kind", "")) == "again" and again.size() == 3 and String(again[1].stat) == "grave_looted" and w.objective_pos("grave") != Vector3.INF, "steps=%d" % again.size())
	check("journey: roads outlive the survivor", int(Journey.state("salvage").step) >= 1 and bool(Journey.state("haven").done))
	check("stash: the gift is given once per world", bool(GameData.world.get("stash_seeded", false)) and (GameData.world.get("stash", []) as Array).size() == stash_n, "stash=%d" % (GameData.world.get("stash", []) as Array).size())
	print("SMOKETEST: done  passed=%d failed=%d" % [passed, failed])
	GameData.force_captured = false
	# restore the player's real saves
	for path in [GameData.SURVIVOR_PATH, GameData.WORLD_PATH]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		if FileAccess.file_exists(path + ".bak"):
			DirAccess.rename_absolute(ProjectSettings.globalize_path(path + ".bak"), ProjectSettings.globalize_path(path))
	get_tree().quit(0 if failed == 0 else 1)
