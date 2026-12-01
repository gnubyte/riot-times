class_name BrainBeast
extends MonsterBrain
# The beasts' and the wildlife's brains. One class per kind; register() is the only place a kind is
# switched on. How to write one: the guide at the top of MonsterBrain.gd; the worked example:
# BrainUndead.Walker.
#   werewolf "the stalker"   circles outside the light and pounces on the survivor who looks away
#   vampire  "the mist"      blinks to the blind side, slashes, and is gone before the reply
#   boar     "the gore"      bluffs, then a straight charge it cannot steer: a tree stops it cold
#   deer     "the bolt"      a herd with one head always up; it sees you now, and runs

static func register(reg: Dictionary) -> void:
	reg["werewolf"] = Werewolf.new()
	reg["vampire"] = Vampire.new()
	reg["boar"] = Boar.new()
	reg["deer"] = Deer.new()

# ---------------- shared bits ----------------
static func dir_flat(from: Vector3, to: Vector3) -> Vector3:
	var d := to - from
	d.y = 0.0
	return d.normalized() if d.length() > 0.01 else Vector3.ZERO

# The ground under a point (Vector3.INF where there is none within reach): one ray.
static func ground_at(m: Monster, at: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 3.0, at + Vector3.DOWN * 6.0, 1 | 2)
	var hit := m.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return Vector3.INF
	return hit.position

# Is something solid on the straight line between two points at chest height? One ray.
static func blocked(m: Monster, a: Vector3, b: Vector3, h := 0.9) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a + Vector3.UP * h, b + Vector3.UP * h, 1 | 2)
	return not m.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

# A burning molotov pool is not in the "fires" group, but it crackles: a brain that swallows the
# "fire" noise and notes where it came from knows about it for as long as a pool burns.
static func note_fire(m: Monster, pos: Vector3) -> void:
	m.mem["fire_pos"] = pos
	m.mem["fire_t"] = m.age_t + 9.0

static func firelit(m: Monster, pos: Vector3, r := 7.0) -> bool:
	if MonsterBrain.near_fire(pos, r):
		return true
	if m.age_t < float(m.mem.get("fire_t", -1.0)):
		var fp: Vector3 = m.mem.get("fire_pos", Vector3.INF)
		return fp != Vector3.INF and fp.distance_to(pos) < r + 0.5
	return false

# What something kneels over to feed: a cheap heap parked in the world (top_level, so it stays put).
static var _carcass_mats: Array = []

static func carcass(m: Monster, at: Vector3) -> Node3D:
	var c = m.mem.get("carcass", null)
	if c != null and is_instance_valid(c):
		return c
	if _carcass_mats.is_empty():
		_carcass_mats = [MonsterBodies.m(Color(0.22, 0.04, 0.04), 0.5), MonsterBodies.m(Color(0.34, 0.28, 0.2), 0.9)]
	var root := Node3D.new()
	root.top_level = true
	var pool := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.7
	pm.bottom_radius = 0.75
	pm.height = 0.012
	pm.radial_segments = 10
	pool.mesh = pm
	pool.material_override = _carcass_mats[0]
	pool.position.y = 0.012
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(pool)
	var trunk := MeshInstance3D.new()
	var tm := CapsuleMesh.new()
	tm.radius = 0.2
	tm.height = 1.0
	tm.radial_segments = 8
	tm.rings = 3
	trunk.mesh = tm
	trunk.material_override = _carcass_mats[1]
	trunk.rotation = Vector3(0, 0.3, PI * 0.5)
	trunk.position = Vector3(0, 0.16, 0)
	trunk.scale = Vector3(1.0, 1.0, 0.75)
	root.add_child(trunk)
	m.add_child(root)
	root.global_position = at + Vector3(0, 0.02, 0)
	m.mem["carcass"] = root
	return root

# Leave what it was eating where it lies when the eater dies or is freed.
static func drop_carcass(m: Monster) -> void:
	var c = m.mem.get("carcass", null)
	if c == null or not is_instance_valid(c):
		return
	var w := m.get_parent()
	var at: Vector3 = (c as Node3D).global_position
	m.remove_child(c)
	if w != null:
		w.add_child(c)
		(c as Node3D).top_level = false
		(c as Node3D).global_position = at
		var tw := (c as Node3D).create_tween()
		tw.tween_interval(60.0)
		tw.tween_callback(c.queue_free)
	else:
		c.queue_free()

# ==================================================================================================
# WEREWOLF: "the stalker".
#   unaware     by day: asleep at its den (m.home), curled on the ground; it wakes if someone comes
#               close (closer if they creep). By night: lopes through the trees, stops to sniff, and
#               howls now and then: the howl carries 130 m, so it is heard before it is seen
#   suspicious  goes SILENT. Closes to about 20 m of the place and stands there, low, watching: eyes
#               at the edge of the light
#   hunting     a howl (the tell that the hunt is on; a second wolf within 70 m answers and joins),
#               then it STALKS: circles at 15-25 m, ducks behind cover when it is watched, and
#               will not come into firelight. It POUNCES when the survivor turns their back, reloads,
#               sprints, or aims down sights at something else: a run in, a coiled snarl (0.5 s: the
#               tell), then a leap in a straight line. Landed, it PINS them (melee throws it off;
#               enough lead does too), bites, then bounds away and circles again
#   searching   casts about the last place, nose down
#   desperate   under 35%: if the survivor stands in firelight it flees to its den, heals, and comes
#               back (once); otherwise it stops stalking and fights to the death in a frenzy
# counters: watch it (it will not rush someone looking at it), keep a torch on it, stand by a fire,
#           sidestep the leap (it cannot steer in the air: it lands sprawling), shoot it as it runs
#           in (a solid hit turns it away).
# mem keys: act (sleep | lope), mode (stalk | cover | rush | leap | pin | bound), dir, goal, open_t,
#           pcd (age at which it may pounce again), anger, commit, howl_until, rise_t, stare_until,
#           cover, cover_until, leap_t, bite_t, grip, bound_until, retreat, fled, frenzy, den,
#           fire_pos, fire_t
# ==================================================================================================
class Werewolf extends MonsterBrain:
	const R_FAR := 24.0            # the circle it keeps at first..
	const R_NEAR := 16.0           # ..and once it has grown bold
	const PIN_MAX := 2.6
	const PIN_BITE := 0.85
	const HOWL_R := 70.0

	func senses(_m: Monster) -> Dictionary:
		return {"sharp": 1.1, "sus": 0.3, "grace": 3.0, "search": 12.0, "desperate": 0.35}

	func setup(m: Monster) -> void:
		m.mem["den"] = m.home
		m.mem["mode"] = "stalk"
		m.mem["dir"] = 1.0 if m.rng.randf() < 0.5 else -1.0
		m.mem["_howl"] = m.rng.randf_range(4.0, 20.0)
		m.mem["pcd"] = 0.0
		m.mem["act"] = "lope" if (GameData.is_night() or m.horde or bool(m._opts.get("rush", false))) else "sleep"

	# It has your scent inside a dozen metres, whatever is in the way.
	func can_see(m: Monster, t: Node3D, d: float) -> bool:
		if t is Player and d < 12.0:
			return true
		if t is Player and m.stalking and d < 36.0 and (t as Player).in_vehicle == null:
			# out on the circle it runs side-on to them, but its eyes never leave them
			return m.los_to(t as Player)
		return super.can_see(m, t, d)

	func heard(m: Monster, pos: Vector3, nkind: String, _dist: float) -> bool:
		if nkind == "fire":
			BrainBeast.note_fire(m, pos)
			return true
		return false

	# ---------------- think: everything with a ray or a scan in it ----------------
	func think(m: Monster, dt: float) -> void:
		var p := player(m)
		if m.mem.get("retreat", false):
			_retreat_think(m, dt, p)
			return
		if m.stage == "unaware":
			var night := GameData.is_night()
			if not (m.horde or m.dormant):
				m.mem["act"] = "lope" if night else "sleep"
			if night and m.lod <= 1 and not m.dormant and every(m, "_howl", m.rng.randf_range(30.0, 55.0)):
				# far off in the trees: you hear it before you ever see it
				SFX.play_3d("wolf_howl", m.global_position + Vector3.UP * 2.0, -3.0, m.rng.randf_range(0.82, 0.98), 130.0)
				m.mem["howl_until"] = m.age_t + 2.4
			return
		if p == null or m.target != p or m.state != "chase":
			return
		var mode := String(m.mem.get("mode", "stalk"))
		if mode != "stalk" and mode != "cover":
			return
		var d := flat(m.global_position, p.global_position)
		# the opening: a back turned, a reload, a sprint, sights on something else
		var watched := looking_at(m, p, 40.0)
		var opening := facing_away(m, p) or reloading(p) or sprinting(p) or not watched or (p.ads_t > 0.5 and not looking_at(m, p, 16.0))
		var ot := float(m.mem.get("open_t", 0.0))
		ot = ot + dt if opening else maxf(0.0, ot - dt * 1.5)
		m.mem["open_t"] = ot
		var lit := p.flashlight.visible and looking_at(m, p, 16.0) and d < 34.0
		var commit: bool = m.mem.get("commit", false)
		if (ot >= 0.55 or commit) and m.age_t >= float(m.mem.get("pcd", 0.0)) and d > 5.0 and d < 30.0 and (not lit or commit) \
				and not BrainBeast.firelit(m, p.global_position, 7.5) and m.sees_target and not in_vehicle(p):
			m.mem["mode"] = "rush"
			m.mem["commit"] = false
			m.mem["open_t"] = 0.0
			m.mem["rush_t"] = m.age_t
			return
		# watched: slip behind something, wait, come round the other side
		if mode == "stalk" and (lit or aiming_at(m, p, 12.0)) and m.sees_target and every(m, "_cov", 3.5):
			var c := find_cover(m, p.global_position + Vector3.UP * 0.2, 10.0)
			if c != Vector3.INF and flat(c, p.global_position) > 9.0 and not BrainBeast.firelit(m, c):
				m.mem["cover"] = c
				m.mem["mode"] = "cover"
				m.mem["cover_until"] = m.age_t + m.rng.randf_range(3.0, 4.5)

	# ---------------- unaware ----------------
	func idle(m: Monster, delta: float) -> void:
		if m.mem.get("retreat", false):
			_retreat_idle(m, delta)
			return
		if String(m.mem.get("act", "lope")) == "sleep":
			var den: Vector3 = m.mem.get("den", m.home)
			if flat(m.global_position, den) > 2.5:
				m.behaviour = "going to ground"
				m.move_to(den, float(m.def.walk) * 1.5, delta)
				return
			m.behaviour = "asleep"
			m.set_pose("dead")
			m.set_low(m.pose_k("dead") > 0.6)
			m.sense_mul = 0.0
			m.mute = true
			m.mem["asleep"] = true
			m.hold(delta)
			if every(m, "_wake_chk", 0.3):
				var p := player(m)
				if p != null and not p.dead and m._hostile_to_player():
					var r := 4.0 if crouched(p) else (13.0 if sprinting(p) else 8.0)
					if dist(m, p) < r:
						m.awareness = maxf(m.awareness, 0.6)
						m.notice(p.global_position)
			return
		if _rising(m, delta):
			return
		m.mute = false
		if m.age_t < float(m.mem.get("howl_until", 0.0)):
			m.behaviour = "howling"
			m.set_pose("howl")
			m.hold(delta)
			return
		m.clear_pose("howl")
		# lope a way, stop, nose to the wind
		if m.wander_to != Vector3.INF and flat(m.global_position, m.wander_to) > 1.4:
			m.behaviour = "loping"
			m.clear_pose("sniff")
			m.move_to(m.wander_to, float(m.def.walk) * 1.7, delta)
		else:
			m.behaviour = "sniffing the air"
			m.set_pose("sniff")
			m.hold(delta)

	# ---------------- suspicious ----------------
	func noticed(m: Monster) -> void:
		m.mute = true                      # the tell is the silence

	func suspicious(m: Monster, delta: float) -> void:
		if _rising(m, delta):
			return
		var at := m.investigate_pos
		if at == Vector3.INF:
			m.hold(delta)
			return
		if flat(m.global_position, at) > 22.0:
			m.behaviour = "closing, silent"
			m.set_pose("crouch", 0.5)
			m.move_to(at, float(m.def.walk) * 1.6, delta)
		else:
			m.behaviour = "watching from the dark"
			m.set_pose("crouch", 0.8)
			m.hold(delta, at, 4.0)

	# ---------------- hunting ----------------
	func spotted(m: Monster) -> void:
		m.mute = false
		m.mem["mode"] = "stalk"
		m.mem["open_t"] = 0.0
		m.mem["pcd"] = m.age_t + 3.5
		if m.horde or not (m.target is Player):
			return
		# (Monster._engage plays the howl itself)
		m.mem["howl_until"] = m.age_t + 1.5
		if every(m, "_call_cd", 20.0):
			m.call_allies("howl", HOWL_R, m.known_pos)

	func ally_called(m: Monster, c: Dictionary) -> void:
		if String(c.kind) != "howl":
			super.ally_called(m, c)
			return
		if m.mem.get("retreat", false):
			return
		var p := player(m)
		if p == null or p.dead or not m._hostile_to_player():
			return
		if m.stage == "unaware" or m.stage == "suspicious" or m.stage == "searching":
			# the second wolf: it answers, comes, and takes the other side of the circle
			_wake(m)
			SFX.play_3d("wolf_howl", m.global_position + Vector3.UP * 2.0, -2.0, m.rng.randf_range(1.0, 1.15), 120.0)
			m.mem["_call_cd"] = m.age_t + 20.0
			var from = c.get("from", null)
			if from != null and is_instance_valid(from):
				m.mem["dir"] = -float((from as Monster).mem.get("dir", 1.0))
			m._engage(p)
			m.known_pos = c.pos
			m.sees_target = false

	func hunt(m: Monster, delta: float) -> void:
		if _rising(m, delta):
			return
		var p := m.target as Player
		if p == null or m.horde or in_vehicle(p) or m.mem.get("frenzy", false):
			# raiders, vehicles, hordes, and the frenzy: straight in, the old way (leaps and claws)
			m.stalking = false
			m.behaviour = "frenzy" if m.mem.get("frenzy", false) else "attacking"
			m.legacy_chase(delta)
			return
		var gp := m.global_position
		var tp := p.global_position
		var d := flat(gp, tp)
		var mode := String(m.mem.get("mode", "stalk"))
		if m.age_t < float(m.mem.get("howl_until", 0.0)) and mode == "stalk":
			m.behaviour = "howling"
			m.set_pose("howl")
			m.hold(delta, tp, 3.0)
			return
		m.clear_pose("howl")
		m.stalking = mode == "stalk" or mode == "cover"
		match mode:
			"pin":
				_pinning(m, delta, p)
			"leap":
				_leaping(m, p)
			"rush":
				m.clear_pose("crouch")
				if BrainBeast.firelit(m, tp, 7.5) or (aiming_at(m, p, 9.0) and d > 12.0 and m.age_t - float(m.mem.get("rush_t", 0.0)) > 0.4):
					# they turned and put their sights on it, or stepped into the firelight: it peels off
					_bound_away(m, p, 4.0)
					return
				if d < 8.5 and m.is_on_floor() and absf(tp.y - gp.y) < 3.0:
					m.behaviour = "coiling to spring"
					m.start_attack("pounce", 0.5, -1.0, "coil")
					SFX.play_3d("wolf_snarl", gp + Vector3.UP * 1.4, 2.0, m.rng.randf_range(0.95, 1.1), 60.0)
				else:
					m.behaviour = "rushing in"
					m.move_to(tp, float(m.def.run), delta)
					if m.age_t - float(m.mem.get("rush_t", 0.0)) > 6.0:
						_bound_away(m, p, 3.0)
			"bound":
				m.behaviour = "bounding away"
				var g: Vector3 = m.mem.get("goal", gp)
				m.move_to(g, float(m.def.run), delta)
				if m.age_t >= float(m.mem.get("bound_until", 0.0)) or flat(gp, g) < 2.0:
					m.mem["mode"] = "stalk"
					m.mem["_orb"] = 0.0
			"cover":
				var c: Vector3 = m.mem.get("cover", Vector3.INF)
				if c == Vector3.INF or m.age_t >= float(m.mem.get("cover_until", 0.0)) or d < 7.0:
					m.mem["mode"] = "stalk"
					m.mem["dir"] = -float(m.mem.get("dir", 1.0))
					m.mem["_orb"] = 0.0
				elif flat(gp, c) > 1.3:
					m.behaviour = "slipping out of sight"
					m.set_pose("crouch", 0.5)
					m.move_to(c, float(m.def.run) * 0.7, delta)
				else:
					m.behaviour = "behind cover"
					m.set_pose("crouch", 0.9)
					m.hold(delta, tp, 4.0)
			_:
				_stalk(m, delta, p, d)

	func _stalk(m: Monster, delta: float, p: Player, d: float) -> void:
		var gp := m.global_position
		var c := m.chase_goal()
		# cornered or crowded: a snap at whoever walked up to it, then away
		if d < float(m.def.reach) + 0.2 and m.sees_target:
			m.hold(delta, p.global_position, 10.0)
			if m.attack_cd <= 0.0:
				m.behaviour = "snapping"
				m.start_attack("melee", 0.3, float(m.def.rate) + 0.3)
				SFX.play_3d("wolf_snarl", gp + Vector3.UP * 1.6, -2.0, m.rng.randf_range(0.9, 1.1), 40.0)
			return
		if d < 6.0 and m.attack_cd > 0.0:
			_bound_away(m, p, 2.0)
			return
		var lit := BrainBeast.firelit(m, p.global_position, 7.5)
		# it grows bolder the longer the hunt runs; a fire or a torch on it pushes it back out
		var r := lerpf(R_FAR, R_NEAR, clampf(m.fight_t / 40.0, 0.0, 1.0))
		if lit:
			r = maxf(r, 17.0)
		if m.age_t < float(m.mem.get("stare_until", 0.0)):
			m.behaviour = "kept off by the fire" if lit else "watching you"
			m.set_pose("crouch", 0.8)
			m.hold(delta, c, 5.0)
			return
		if every(m, "_stare", m.rng.randf_range(6.0, 10.0)):
			m.mem["stare_until"] = m.age_t + m.rng.randf_range(1.4, 2.4)
			if m.lod == 0:
				SFX.play_3d("wolf_snarl", gp + Vector3.UP * 1.2, -11.0, 0.62, 45.0)
			if m.rng.randf() < 0.3:
				m.mem["dir"] = -float(m.mem.get("dir", 1.0))
		if every(m, "_orb", 0.6):
			var off := gp - c
			off.y = 0.0
			var a := atan2(off.z, off.x) if off.length() > 0.5 else m.rng.randf() * TAU
			var step := clampf(7.0 / r, 0.25, 0.6) * float(m.mem.get("dir", 1.0))
			var g := c + Vector3(cos(a + step), 0, sin(a + step)) * r
			if BrainBeast.firelit(m, g, 8.0):
				# never through the firelight: back the way it came
				m.mem["dir"] = -float(m.mem.get("dir", 1.0))
				g = c + Vector3(cos(a - step), 0, sin(a - step)) * maxf(r, 17.0)
			g.y = gp.y
			m.mem["goal"] = g
		var goal: Vector3 = m.mem.get("goal", gp)
		m.behaviour = "circling the firelight" if lit else "stalking"
		m.set_pose("crouch", 0.35)
		# out wide it lopes; when it has to make up ground it runs
		var off_r := absf(flat(gp, c) - r)
		m.move_to(goal, float(m.def.run) * (0.85 if off_r > 6.0 else 0.56), delta)

	func strike(m: Monster, attack: String) -> bool:
		if attack != "pounce":
			return false
		var p := m.target as Player
		if p == null or not is_instance_valid(p) or p.dead:
			m.mem["mode"] = "stalk"
			return true
		# the leap goes where they stood when it left the ground: step aside
		var to := p.global_position - m.global_position
		to.y = 0.0
		var d := to.length()
		m.velocity = to.normalized() * clampf(d * 1.95, 9.0, 17.0) + Vector3.UP * 6.2
		m.mem["mode"] = "leap"
		m.mem["leap_t"] = m.age_t
		m.behaviour = "pouncing"
		return true

	func _leaping(m: Monster, p: Player) -> void:
		var gp := m.global_position
		var tp := p.global_position
		m.behaviour = "pouncing"
		if flat(gp, tp) < 1.75 and absf(tp.y - gp.y) < 2.2:
			_land_on(m, p)
			return
		if (m.is_on_floor() and m.age_t - float(m.mem.get("leap_t", 0.0)) > 0.25) or m.age_t - float(m.mem.get("leap_t", 0.0)) > 1.6:
			# it came down on nothing and sprawls: the opening for whoever stepped aside
			m.behaviour = "missed"
			m.play_pose("stumble", 0.7)
			m.stagger = maxf(m.stagger, 0.7)
			_bound_away(m, p, 5.0)

	func _land_on(m: Monster, p: Player) -> void:
		m.velocity = Vector3.ZERO
		GameData.take_damage(m.dmg * 0.5, m.display_name, m.global_position, String(m.def.get("bite", "")))
		p.trauma = minf(1.0, p.trauma + 0.5)
		SFX.play_3d("wolf_snarl", m.global_position + Vector3.UP * 1.2, 2.0, 0.85, 50.0)
		if p.hold_begin(m, {"slow": 0.06, "prompt": "THROW IT OFF", "max": PIN_MAX}):
			m.mem["mode"] = "pin"
			m.mem["bite_t"] = 0.7
			m.mem["grip"] = m.hp_max * 0.05
			m.behaviour = "pinning you"
		else:
			_bound_away(m, p, 4.0)

	func _pinning(m: Monster, delta: float, p: Player) -> void:
		if not p.held_by(m):
			_bound_away(m, p, m.rng.randf_range(6.0, 9.0))
			return
		m.behaviour = "pinning you"
		m.set_pose("grab")
		var tp := p.global_position
		if flat(m.global_position, tp) > 1.1:
			m.move_to(tp, 3.0, delta)
		else:
			m.hold(delta, tp, 10.0)
		var bt := float(m.mem.get("bite_t", 0.7)) - delta
		if bt <= 0.0:
			bt = PIN_BITE
			m.play_pose("bite", 0.3)
			GameData.take_damage(m.dmg * 0.4, m.display_name, m.global_position)
			SFX.play_3d("bite", m.global_position + Vector3.UP * 1.2, -1.0, m.rng.randf_range(0.8, 0.95), 25.0)
			p.trauma = minf(1.0, p.trauma + 0.3)
		m.mem["bite_t"] = bt

	# Off to a point out on the circle, at a run; it may not pounce again for `cd` seconds.
	func _bound_away(m: Monster, p: Player, cd: float) -> void:
		if Monster.dbg_brain or m.mem.has("trace"):
			# (dev: why it broke off, for RT_DEBUG_BRAIN and the smoke test)
			m.mem["trace"] = (String(m.mem.get("trace", "")) + "%s@%.1f/cd%.1f d%.1f " % [String(m.mem.get("mode", "")), m.age_t, cd, flat(m.global_position, p.global_position)]).right(160)
		p.hold_end(m)
		m.cancel_attack()
		m.clear_pose("grab")
		var away := BrainBeast.dir_flat(p.global_position, m.global_position)
		if away == Vector3.ZERO:
			away = m.global_transform.basis.z
		away = away.rotated(Vector3.UP, m.rng.randf_range(-0.6, 0.6))
		var g := p.global_position + away * 21.0
		if BrainBeast.firelit(m, g, 8.0):
			g = p.global_position - away * 21.0
		g.y = m.global_position.y
		m.mem["goal"] = g
		m.mem["mode"] = "bound"
		m.mem["bound_until"] = m.age_t + 2.6
		m.mem["pcd"] = m.age_t + cd
		m.mem["open_t"] = 0.0
		m.mem["dir"] = -float(m.mem.get("dir", 1.0))
		m.attack_cd = maxf(m.attack_cd, 0.8)

	func hurt(m: Monster, info: Dictionary, amount: float, _part: String) -> void:
		_wake(m)
		var from_player: bool = info.get("source", "") == "player"
		if m.mem.get("retreat", false) and from_player:
			# run down and shot while it flees: it turns and fights
			_end_retreat(m)
			m.mem["frenzy"] = true
			return
		if not from_player or m.mem.get("frenzy", false):
			return
		var mode := String(m.mem.get("mode", "stalk"))
		var p := m.target as Player
		match mode:
			"pin":
				m.mem["grip"] = float(m.mem.get("grip", 0.0)) - amount
				if float(m.mem.grip) <= 0.0 and p != null:
					p.hold_end(m)
					m.stagger = maxf(m.stagger, 0.35)
			"rush":
				if amount >= m.hp_max * 0.05 and p != null:
					# a solid hit as it comes in turns it away
					SFX.play_3d("wolf_snarl", m.global_position + Vector3.UP * 1.4, 0.0, 1.5, 50.0)
					_bound_away(m, p, 4.5)
			"stalk", "cover":
				# shot at out on the circle: it will not sit and take it. Enough of that and it comes
				m.mem["anger"] = float(m.mem.get("anger", 0.0)) + amount / maxf(1.0, m.hp_max)
				if float(m.mem.anger) >= 0.18:
					m.mem["anger"] = 0.0
					m.mem["commit"] = true
				m.mem["stare_until"] = 0.0
				m.mem["_cov"] = 0.0

	# ---------------- searching ----------------
	func lost(m: Monster) -> void:
		m.stalking = false

	func search(m: Monster, delta: float) -> void:
		if _rising(m, delta):
			return
		m.behaviour = "casting about"
		m.set_pose("sniff", 0.7)
		mill(m, delta, 8.0, float(m.def.walk) * 1.6)

	func calmed(m: Monster) -> void:
		m.stalking = bool(m.mem.get("retreat", false))
		m.mute = false
		m.mem["mode"] = "stalk"
		if not m.mem.get("retreat", false):
			m.sense_mul = 1.0

	func far(m: Monster, delta: float) -> void:
		m.move_to(m.chase_goal(), float(m.def.run) * 0.7, delta)

	# ---------------- desperate ----------------
	func desperate(m: Monster) -> void:
		var p := player(m)
		if p != null:
			p.hold_end(m)
		m.cancel_attack()
		if p != null and m.target == p and not m.mem.get("fled", false) and not m.horde and BrainBeast.firelit(m, p.global_position, 8.0):
			# they have the fire: it breaks off for its den, and will be back
			m.mem["fled"] = true
			m.mem["retreat"] = true
			var den: Vector3 = m.mem.get("den", m.home)
			if flat(den, p.global_position) < 40.0:
				var away := BrainBeast.dir_flat(p.global_position, m.global_position)
				if away == Vector3.ZERO:
					away = Vector3(1, 0, 0)
				den = p.global_position + away * 55.0
				den.y = m.global_position.y
				m.mem["den"] = den
			SFX.play_3d("wolf_snarl", m.global_position + Vector3.UP * 1.4, 0.0, 1.6, 60.0)
			m.give_up()
			m.sense_mul = 0.0
			m.stalking = true
			m.wander_to = den
			m.behaviour = "fleeing to its den"
			return
		m.mem["frenzy"] = true
		m.stalking = false
		m.play_pose("howl", 0.9)
		SFX.play_3d("wolf_howl", m.global_position + Vector3.UP * 2.0, 2.0, 1.25, 120.0)
		m.special_cd = minf(m.special_cd, 1.0)

	func _retreat_think(m: Monster, dt: float, p: Player) -> void:
		var den: Vector3 = m.mem.get("den", m.home)
		m.wander_to = den
		m.stalking = true
		var there := flat(m.global_position, den) < 4.0
		if there or m._pd > 60.0:
			m.hp = minf(m.hp_max, m.hp + m.hp_max * 0.05 * dt)
		if m.hp_frac() >= 0.85:
			# healed: it comes back for them
			_end_retreat(m)
			m.desperate = false
			m._stage_update()
			if p != null and not p.dead and m._hostile_to_player() and dist(m, p) < 160.0:
				m._engage(p)
				m.sees_target = false

	func _retreat_idle(m: Monster, delta: float) -> void:
		var den: Vector3 = m.mem.get("den", m.home)
		if flat(m.global_position, den) > 3.0:
			m.behaviour = "fleeing to its den"
			m.move_to(den, float(m.def.run), delta)
		else:
			m.behaviour = "licking its wounds"
			m.set_pose("crouch", 1.0)
			m.hold(delta)

	func _end_retreat(m: Monster) -> void:
		m.mem["retreat"] = false
		m.sense_mul = 1.0
		m.stalking = false
		m.mem["mode"] = "stalk"

	func died(m: Monster) -> void:
		var p := player(m)
		if p != null:
			p.hold_end(m)
		m.stalking = false

	# ---------------- shared bits ----------------
	func _wake(m: Monster) -> void:
		if m.mem.get("asleep", false):
			m.mem["asleep"] = false
			m.mem["act"] = "lope"
			m.mem["rise_t"] = m.age_t + 1.0
			m.set_low(false)
			m.sense_mul = 1.0

	# Asleep, it has to get up first: a second on the ground the survivor can use.
	func _rising(m: Monster, delta: float) -> bool:
		_wake(m)
		if m.age_t < float(m.mem.get("rise_t", 0.0)):
			m.behaviour = "getting up"
			m.play_pose("rise", 0.15)
			m.hold(delta, m.known_pos if m.state == "chase" else m.investigate_pos, 2.0)
			return true
		return false

# ==================================================================================================
# VAMPIRE: "the mist".
#   unaware     roosts dead still, wrapped in its own arms, or kneels feeding on a kill, or prowls
#   suspicious  VANISHES: a dark burst, and it is standing somewhere else a dozen metres off the
#               place, watching. Every few seconds it is somewhere else again
#   hunting     blinks to the survivor's BLIND SIDE (the hiss behind you is the tell: you have about
#               0.7 s), a combo of two or three fast slashes, then mist again before the reply. From
#               behind it may go for the throat instead: a long wind-up, then a held DRAIN bite that
#               heals it until a melee blow breaks its grip. Between strikes it drifts at range
#   searching   blinks about the last place
#   desperate   under 30%: turns to mist and flees in hops (a trail of dark bursts to follow) to a
#               deer or a carcass, feeds, heals, and comes back. Once; after that it fights faster
# counters: turn on the hiss; back to a wall leaves it no blind side to land on; a flashlight held
#           on it for 1.5 s burns and staggers it (it throws an arm over its face as it builds);
#           fire hurts it badly and drives it off; kill it while it feeds.
# mem keys: act (roost | feed | prowl), mode (lurk | combo | bite), n, combo_end, bcd, light, lit,
#           hold, bite_t, bite_n, grip, sus_t, away, retreat, fed, feed_at, prey, carcass, rise_t
# ==================================================================================================
class Vampire extends MonsterBrain:
	const SLASH_WIND := 0.26
	const SLASH_DMG := 0.45         # x its normal hit, two or three times
	const ARRIVE := 0.45            # from the hiss behind you to the first wind-up
	const BITE_WIND := 0.75
	const DRAIN_EVERY := 0.7
	const DRAIN_DMG := 0.4
	const LIGHT_BURN := 1.5         # seconds of torch on it

	func senses(_m: Monster) -> Dictionary:
		return {"sharp": 0.75, "sus": 0.3, "grace": 1.5, "search": 9.0, "desperate": 0.3}

	func setup(m: Monster) -> void:
		var o := m._opts
		var act := String(o.get("idle", ""))
		if act == "":
			act = "prowl"
			if not (m.horde or o.get("rush", false) or o.has("goto") or m.dormant):
				var r := m.rng.randf()
				if r < 0.3:
					act = "feed"
				elif r < 0.65:
					act = "roost"
		m.mem["act"] = act
		m.mem["mode"] = "lurk"
		m.mem["bcd"] = 0.0
		m.mem["light"] = 0.0

	func heard(m: Monster, pos: Vector3, nkind: String, _dist: float) -> bool:
		if nkind == "fire":
			BrainBeast.note_fire(m, pos)
			return true
		return false

	# ---------------- think ----------------
	func think(m: Monster, dt: float) -> void:
		var p := player(m)
		if m.mem.get("retreat", false):
			_retreat_think(m, dt, p)
			return
		if p == null or p.dead or m.stage == "unaware":
			m.mem["light"] = 0.0
			return
		# the torch: held on it, it burns
		var d := dist(m, p)
		# (once burnt it is past caring about the torch for a few seconds: the light buys a stagger, not a kill)
		var lit := p.flashlight.visible and d < 22.0 and m.age_t >= float(m.mem.get("light_cd", 0.0)) and looking_at(m, p, 11.0) and (m.sees_target if m.state == "chase" else m.los_to(p))
		var l := float(m.mem.get("light", 0.0))
		l = l + dt if lit else maxf(0.0, l - dt * 0.6)
		m.mem["lit"] = lit
		if lit and m.lod == 0 and every(m, "_sizzle", 0.6):
			SFX.play_3d("sizzle", m.global_position + Vector3.UP * 1.5, -6.0, m.rng.randf_range(0.9, 1.2), 30.0)
		if m.stage == "suspicious" and lit:
			m.mem["sus_t"] = 0.0             # it will not stand in the beam
		if l >= LIGHT_BURN:
			l = 0.0
			m.mem["light"] = 0.0
			_burnt(m, p)
			return
		m.mem["light"] = l

	func _burnt(m: Monster, p: Player) -> void:
		p.hold_end(m)
		m.mem["hold"] = false
		m.cancel_attack()
		m.mem["mode"] = "lurk"
		m.mem["away"] = true
		m.mem["bcd"] = m.age_t + 2.0
		m.mem["light_cd"] = m.age_t + 7.0
		m.mem["lit"] = false
		m.stagger = maxf(m.stagger, 1.2)
		m.play_pose("stunned", 1.2)
		SFX.play_3d("vamp_hiss", m.global_position + Vector3.UP * 1.6, 3.0, 1.35, 60.0)
		SFX.play_3d("sizzle", m.global_position + Vector3.UP * 1.5, 2.0, 0.8, 50.0)
		Combat.flash_light(m.global_position + Vector3.UP * 1.4, Color(1.0, 0.8, 0.5), 5.0, 3.0, 0.25)
		m.ignite(0.6, p)
		m.take_hit({"dmg": m.hp_max * 0.05, "pos": Vector3.INF, "dir": BrainBeast.dir_flat(p.global_position, m.global_position), "source": "player", "attacker": p, "melee": true})

	# ---------------- unaware ----------------
	func idle(m: Monster, delta: float) -> void:
		if m.mem.get("retreat", false):
			_retreat_idle(m, delta)
			return
		match String(m.mem.get("act", "prowl")):
			"feed":
				m.behaviour = "feeding"
				var c := BrainBeast.carcass(m, m.global_position - m.global_transform.basis.z * 0.75)
				m.set_pose("feed")
				m.sense_mul = 0.4
				m.mute = true
				m.hold(delta, c.global_position, 3.0)
				if every(m, "_chew", m.rng.randf_range(2.5, 4.5)):
					SFX.play_3d("bite", m.global_position + Vector3.UP * 0.5, -10.0, m.rng.randf_range(0.6, 0.8), 18.0)
			"roost":
				m.behaviour = "roosting"
				m.set_pose("cloak")
				m.sense_mul = 0.7
				m.mute = true
				m.hold(delta)
			_:
				m.behaviour = "prowling"
				m.mute = false
				m.wander_step(delta)

	# ---------------- suspicious ----------------
	func noticed(m: Monster) -> void:
		m.mem["sus_t"] = m.age_t + 0.6
		if m.lod == 0:
			SFX.play_3d("vamp_hiss", m.global_position + Vector3.UP * 1.6, -8.0, 0.8, 30.0)

	func suspicious(m: Monster, delta: float) -> void:
		if _rising(m, delta):
			return
		var at := m.investigate_pos
		if at == Vector3.INF:
			m.hold(delta)
			return
		if m.age_t >= float(m.mem.get("sus_t", 0.0)):
			# gone: and standing somewhere else, off to one side of the place, watching it
			m.mem["sus_t"] = m.age_t + m.rng.randf_range(3.5, 5.0)
			var base := BrainBeast.dir_flat(at, m.global_position)
			if base == Vector3.ZERO:
				base = Vector3(1, 0, 0)
			for i in 3:
				var dir := base.rotated(Vector3.UP, m.rng.randf_range(0.7, 1.6) * (1.0 if m.rng.randf() < 0.5 else -1.0))
				if _mist(m, at + dir * m.rng.randf_range(15.0, 19.0), at, true):
					break
		m.behaviour = "watching from the dark"
		m.set_pose("cloak", 0.8)
		m.hold(delta, at, 6.0)

	# ---------------- hunting ----------------
	func spotted(m: Monster) -> void:
		m.mute = false
		m.mem["mode"] = "lurk"
		m.mem["bcd"] = m.age_t + 0.8
		if m.lod == 0:
			SFX.play_3d("vamp_hiss", m.global_position + Vector3.UP * 1.6, 0.0, 1.0, 45.0)

	func hunt(m: Monster, delta: float) -> void:
		if _rising(m, delta):
			return
		var p := m.target as Player
		if p == null or m.horde or in_vehicle(p):
			m.behaviour = "attacking"
			m.legacy_chase(delta)        # the old blink, claws and drain
			return
		if m.mem.get("hold", false):
			_draining(m, delta, p)
			return
		var gp := m.global_position
		var tp := p.global_position
		var d := flat(gp, tp)
		var l := float(m.mem.get("light", 0.0))
		if l > 0.25 and m.mem.get("lit", false):
			m.set_pose("shield", clampf(l / 0.8, 0.3, 1.0))
		else:
			m.clear_pose("shield")
		if m.mem.get("away", false) or (on_fire(m) and every(m, "_fire_away", 1.5)):
			# burnt, or on fire: gone, and it keeps away a while
			m.mem["away"] = false
			_mist_away(m, p)
			m.mem["mode"] = "lurk"
			m.mem["bcd"] = maxf(float(m.mem.get("bcd", 0.0)), m.age_t + 2.0)
			return
		match String(m.mem.get("mode", "lurk")):
			"combo":
				m.behaviour = "slashing"
				var n := int(m.mem.get("n", 0))
				if n <= 0 or m.age_t > float(m.mem.get("combo_end", 0.0)):
					_break_off(m, p)
					return
				if d > float(m.def.reach) + 0.3:
					m.move_to(tp, float(m.def.run), delta)
				else:
					m.hold(delta, tp, 12.0)
					if m.attack_cd <= 0.0:
						m.start_attack("slash", SLASH_WIND, SLASH_WIND + 0.12)
						SFX.play_3d("swing", gp + Vector3.UP * 1.5, -4.0, m.rng.randf_range(1.1, 1.3), 25.0)
			"bite":
				# (the wind-up is running; if it was knocked out of it, back to the dark)
				if m.windup <= 0.0:
					_break_off(m, p)
			_:
				_lurk(m, delta, p, d)

	func _lurk(m: Monster, delta: float, p: Player, d: float) -> void:
		var gp := m.global_position
		var tp := p.global_position
		var knows := m.sees_target or m.lost_t <= float(m.sense.grace)
		if knows and m.age_t >= float(m.mem.get("bcd", 0.0)) and d < 34.0 and not m.mem.get("lit", false) and absf(tp.y - gp.y) < 6.0:
			if _strike_from_behind(m, p):
				return
			m.mem["bcd"] = m.age_t + 0.7
		if not knows:
			m.behaviour = "to where it saw you"
			var kg := m.chase_goal()
			if flat(gp, kg) > 2.0:
				m.move_to(kg, float(m.def.run), delta)
			else:
				m.hold(delta)
			return
		if d < float(m.def.reach) + 0.2:
			# walked up to: a slash, then gone
			m.hold(delta, tp, 12.0)
			if m.attack_cd <= 0.0:
				m.mem["mode"] = "combo"
				m.mem["n"] = 1
				m.mem["combo_end"] = m.age_t + 1.2
			return
		# between strikes it drifts sideways out at range, never straight in
		m.behaviour = "drifting, watching"
		if every(m, "_drift", 0.7):
			var off := gp - tp
			off.y = 0.0
			var a := atan2(off.z, off.x) + 0.5 * float(m.mem.get("side", 1.0))
			var g := tp + Vector3(cos(a), 0, sin(a)) * 11.0
			g.y = gp.y
			m.mem["goal"] = g
			if m.rng.randf() < 0.12:
				m.mem["side"] = -float(m.mem.get("side", 1.0))
		m.move_to(m.mem.get("goal", gp), float(m.def.walk) * 1.5, delta)

	# Mist to a spot at the survivor's back. The arrival hiss is the tell.
	func _strike_from_behind(m: Monster, p: Player) -> bool:
		var tp := p.global_position
		var back := p.global_transform.basis.z
		back.y = 0.0
		back = back.normalized()
		var side := back.cross(Vector3.UP)
		var ok := false
		for s: float in [0.0, 0.8, -0.8, 1.6, -1.6]:
			var dest := tp + (back * cos(s) + side * sin(s)) * 2.1
			if BrainBeast.firelit(m, dest, 3.0):
				continue
			if _mist(m, dest, tp, false):
				ok = true
				break
		if not ok:
			return false
		m.attack_cd = ARRIVE
		m.mem["combo_end"] = m.age_t + 2.6
		var des: bool = m.desperate
		if p.can_be_held() and facing_away(m, p) and m.rng.randf() < 0.4 and every(m, "_bite_cd", 9.0):
			# the throat: slower, and it shows
			m.mem["mode"] = "bite"
			m.behaviour = "going for the throat"
			m.start_attack("bite", BITE_WIND + ARRIVE * 0.5, 1.0, "grab_wind")
			SFX.play_3d("vamp_hiss", m.global_position + Vector3.UP * 1.6, 3.0, 0.7, 40.0)
		else:
			m.mem["mode"] = "combo"
			m.mem["n"] = 3 if (des or m.rng.randf() < 0.5) else 2
		return true

	func strike(m: Monster, attack: String) -> bool:
		if attack != "slash" and attack != "bite":
			return false
		var p := m.target as Player
		if p == null or not is_instance_valid(p) or p.dead:
			return true
		var to := p.global_position - m.global_position
		var fl := Vector2(to.x, to.z).length()
		var fwd := -m.global_transform.basis.z
		var inside := fl <= float(m.def.reach) + 0.6 and absf(to.y) < 2.5 and (fl < 0.4 or fwd.dot(Vector3(to.x, 0, to.z).normalized()) >= 0.2)
		if attack == "slash":
			var n := int(m.mem.get("n", 1))
			m.mem["n"] = n - 1
			if inside:
				# the first cut of a combo carries the curse; the rest only bleed
				var first: bool = not m.mem.get("cut", false)
				m.mem["cut"] = true
				GameData.take_damage(m.dmg * SLASH_DMG, m.display_name, m.global_position, String(m.def.get("bite", "")) if first else "")
				m.hp = minf(m.hp_max, m.hp + m.dmg * SLASH_DMG * float(m.def.get("drain", 0.5)))
				p.trauma = minf(1.0, p.trauma + 0.2)
				SFX.play_3d("melee_hit", m.global_position + Vector3.UP * 1.4, -3.0, m.rng.randf_range(1.1, 1.3), 25.0)
			return true
		# the bite: only on a back that is still turned
		var got := false
		if inside and facing_away(m, p):
			got = p.hold_begin(m, {"slow": 0.18, "prompt": "BREAK ITS GRIP", "max": 3.2})
		if got:
			m.mem["hold"] = true
			m.mem["bite_t"] = 0.45
			m.mem["bite_n"] = 0
			m.mem["grip"] = m.hp_max * 0.08
			m.behaviour = "draining you"
			SFX.play_3d("bite", m.global_position + Vector3.UP * 1.5, 0.0, 0.7, 30.0)
		else:
			# teeth on nothing: it staggers past, wide open for a moment
			m.behaviour = "missed"
			m.play_pose("stumble", 0.5)
			m.stagger = maxf(m.stagger, 0.55)
			m.mem["away"] = true
			m.mem["mode"] = "lurk"
		return true

	func _draining(m: Monster, delta: float, p: Player) -> void:
		if not p.held_by(m):
			m.mem["hold"] = false
			m.clear_pose("grab")
			_break_off(m, p)
			return
		m.behaviour = "draining you"
		m.set_pose("grab")
		var tp := p.global_position
		if flat(m.global_position, tp) > 1.1:
			m.move_to(tp, float(m.def.run), delta)
		else:
			m.hold(delta, tp, 10.0)
		var bt := float(m.mem.get("bite_t", DRAIN_EVERY)) - delta
		if bt <= 0.0:
			bt = DRAIN_EVERY
			var n := int(m.mem.get("bite_n", 0))
			m.mem["bite_n"] = n + 1
			m.play_pose("bite", 0.3)
			var took := GameData.take_damage(m.dmg * DRAIN_DMG, m.display_name, m.global_position, String(m.def.get("bite", "")) if n == 0 else "")
			m.hp = minf(m.hp_max, m.hp + maxf(took, m.dmg * DRAIN_DMG * 0.5) * 2.0)
			SFX.play_3d("drink", m.global_position + Vector3.UP * 1.5, -2.0, m.rng.randf_range(0.7, 0.85), 25.0)
			Combat.blood(p.global_position + Vector3.UP * 1.4, Vector3.UP, Color(0.45, 0.04, 0.04), 6)
			p.trauma = minf(1.0, p.trauma + 0.2)
		m.mem["bite_t"] = bt

	# The combo is spent: mist again, out to range, before the reply.
	func _break_off(m: Monster, p: Player) -> void:
		m.mem["mode"] = "lurk"
		m.mem["cut"] = false
		m.mem["bcd"] = m.age_t + (m.rng.randf_range(1.6, 2.2) if m.desperate else m.rng.randf_range(2.6, 3.8))
		_mist_away(m, p)

	func _mist_away(m: Monster, p: Player) -> void:
		var tp := p.global_position
		# somewhere they are not looking
		var back := p.global_transform.basis.z
		back.y = 0.0
		back = back.normalized()
		for i in 4:
			var dir := back.rotated(Vector3.UP, m.rng.randf_range(-1.3, 1.3))
			var dest := tp + dir * m.rng.randf_range(11.0, 15.0)
			if BrainBeast.firelit(m, dest, 6.0):
				continue
			if _mist(m, dest, tp, true):
				return

	# Turn to mist and be at `dest` (false when there is no ground there, or a wall in the way of
	# what it means to do next). The burst, the flash and the two sounds are the legacy blink's.
	func _mist(m: Monster, dest: Vector3, face: Vector3, far_ok: bool) -> bool:
		var g := BrainBeast.ground_at(m, dest + Vector3.UP * 0.5)
		if g == Vector3.INF or absf(g.y - face.y) > 3.5:
			return false
		if not far_ok and BrainBeast.blocked(m, g, face, 1.0):
			return false
		var from := m.global_position
		Combat.flash_light(from + Vector3.UP, Color(0.7, 0.1, 0.2), 6.0, 3.0, 0.3)
		Combat.blood(from + Vector3.UP, Vector3.UP, Color(0.15, 0.02, 0.05), 16)
		SFX.play_3d("blink", from + Vector3.UP, 0.0, 1.0, 40.0)
		m.global_position = g + Vector3.UP * 0.1
		m.velocity = Vector3.ZERO
		m.path = PackedVector3Array()
		m._face(face - m.global_position, 1.0)
		Combat.blood(m.global_position + Vector3.UP, Vector3.UP, Color(0.15, 0.02, 0.05), 10)
		SFX.play_3d("vamp_hiss", m.global_position + Vector3.UP * 1.5, 1.0, m.rng.randf_range(0.95, 1.1), 40.0)
		return true

	func hurt(m: Monster, info: Dictionary, amount: float, _part: String) -> void:
		var from_player: bool = info.get("source", "") == "player"
		if m.mem.get("retreat", false) and from_player:
			# caught feeding: it has to fight
			_end_retreat(m)
			return
		if m.mem.get("hold", false) and from_player:
			m.mem["grip"] = float(m.mem.get("grip", 0.0)) - amount
			if float(m.mem.grip) <= 0.0:
				var p := m.target as Player
				if p != null and is_instance_valid(p):
					p.hold_end(m)
				m.stagger = maxf(m.stagger, 0.4)
		elif String(info.get("element", "")) == "fire":
			m.mem["away"] = true

	# ---------------- searching ----------------
	func search(m: Monster, delta: float) -> void:
		if _rising(m, delta):
			return
		m.behaviour = "hunting the dark"
		m.set_pose("cloak", 0.5)
		if m.known_pos != Vector3.INF and every(m, "_sblink", 3.0):
			var a := m.rng.randf() * TAU
			_mist(m, m.known_pos + Vector3(cos(a), 0, sin(a)) * m.rng.randf_range(3.0, 7.0), m.known_pos, true)
		m.hold(delta)
		m.rotation.y += delta * 0.9

	func calmed(m: Monster) -> void:
		m.mem["mode"] = "lurk"
		m.mem["hold"] = false
		if not m.mem.get("retreat", false):
			m.sense_mul = 1.0
			m.mem["act"] = "prowl"

	# ---------------- desperate ----------------
	func desperate(m: Monster) -> void:
		var p := player(m)
		if p != null:
			p.hold_end(m)
		m.mem["hold"] = false
		m.cancel_attack()
		SFX.play_3d("vamp_hiss", m.global_position + Vector3.UP * 1.6, 3.0, 1.4, 60.0)
		if m.mem.get("fed", false) or m.horde or not (m.target is Player):
			return
		m.mem["fed"] = true
		m.mem["retreat"] = true
		m.mem["feed_at"] = Vector3.INF
		m.mem["prey"] = null
		m.mem["_hop"] = 0.0
		m.give_up()
		m.sense_mul = 0.0
		m.stalking = true
		m.wander_to = m.global_position
		m.behaviour = "fleeing as mist"

	func _retreat_think(m: Monster, dt: float, p: Player) -> void:
		m.stalking = true
		m.wander_to = m.global_position
		var at: Vector3 = m.mem.get("feed_at", Vector3.INF)
		var prey = m.mem.get("prey", null)
		if at == Vector3.INF:
			# a deer if there is one about, else whatever lies dead a way off
			var best: Monster = null
			var bd := 70.0
			for n in m._group("wild"):
				if is_instance_valid(n) and not (n as Monster).dead and (n as Monster).kind == "deer":
					var dd := m.global_position.distance_to((n as Node3D).global_position)
					if dd < bd:
						bd = dd
						best = n
			if best != null:
				prey = best
				m.mem["prey"] = best
				at = best.global_position
			else:
				var away := BrainBeast.dir_flat(p.global_position, m.global_position) if p != null else Vector3(1, 0, 0)
				if away == Vector3.ZERO:
					away = Vector3(1, 0, 0)
				for i in 5:
					var q := m.global_position + away.rotated(Vector3.UP, m.rng.randf_range(-0.7, 0.7)) * m.rng.randf_range(28.0, 38.0)
					var g := BrainBeast.ground_at(m, q)
					if g != Vector3.INF:
						at = g
						break
				if at == Vector3.INF:
					at = m.global_position
			m.mem["feed_at"] = at
		if prey != null and is_instance_valid(prey) and not (prey as Monster).dead:
			at = (prey as Monster).global_position
			m.mem["feed_at"] = at
		var gap := flat(m.global_position, at)
		if gap > 2.2:
			# the mist goes in hops: each one leaves a burst to follow
			if every(m, "_hop", 0.9):
				var step := BrainBeast.dir_flat(m.global_position, at) * minf(gap - 1.0, 11.0)
				if not _mist(m, m.global_position + step, at, true):
					m.mem["feed_at"] = m.global_position
			return
		if prey != null and is_instance_valid(prey) and not (prey as Monster).dead:
			(prey as Monster).take_hit({"dmg": 99999.0, "pos": Vector3.INF, "dir": Vector3.DOWN, "source": "monster", "attacker": m, "melee": true})
			m.mem["prey"] = null
		m.mem["feeding"] = true
		m.hp = minf(m.hp_max, m.hp + m.hp_max * 0.045 * dt)
		if m.hp_frac() >= 0.8:
			# fed: it comes back
			_end_retreat(m)
			if p != null and not p.dead and m._hostile_to_player() and dist(m, p) < 120.0:
				m._engage(p)
				m.sees_target = false
				m.mem["bcd"] = m.age_t + 1.0

	func _retreat_idle(m: Monster, delta: float) -> void:
		if m.mem.get("feeding", false):
			m.behaviour = "feeding to heal"
			var c := BrainBeast.carcass(m, m.global_position - m.global_transform.basis.z * 0.75)
			m.set_pose("feed")
			m.hold(delta, c.global_position, 3.0)
			if every(m, "_chew", 1.4):
				SFX.play_3d("drink", m.global_position + Vector3.UP * 0.6, -4.0, m.rng.randf_range(0.6, 0.8), 28.0)
		else:
			m.behaviour = "fleeing as mist"
			m.hold(delta)

	func _end_retreat(m: Monster) -> void:
		m.mem["retreat"] = false
		m.mem["feeding"] = false
		m.sense_mul = 1.0
		m.stalking = false
		m.mem["mode"] = "lurk"
		m.clear_pose("feed")

	func died(m: Monster) -> void:
		var p := player(m)
		if p != null:
			p.hold_end(m)
		m.stalking = false
		BrainBeast.drop_carcass(m)

	# Kneeling over a kill, it has to get up first.
	func _rising(m: Monster, delta: float) -> bool:
		var act := String(m.mem.get("act", "prowl"))
		if act == "feed" or act == "roost":
			m.mem["act"] = "prowl"
			m.sense_mul = 1.0
			m.mute = false
			if act == "feed":
				m.mem["rise_t"] = m.age_t + 0.6
		if m.age_t < float(m.mem.get("rise_t", 0.0)):
			m.behaviour = "getting up"
			m.play_pose("rise", 0.15)
			m.hold(delta, m.known_pos if m.state == "chase" else m.investigate_pos, 3.0)
			return true
		return false

# ==================================================================================================
# The wildlife sees for itself: Monster's own perception only runs for things hostile to the
# survivor, and a deer or an unprovoked boar is not. `watch` builds mem.aw from sight at think rate
# (one ray, and only inside its reach) and remembers where the threat was.
# ==================================================================================================
class Wild extends MonsterBrain:
	func watch(m: Monster, p: Player, dt: float, mul: float) -> float:
		var aw := float(m.mem.get("aw", 0.0))
		var gain := 0.0
		if p != null and not p.dead and GameData.form == "human":
			var d := dist(m, p)
			if d < float(m.sense.sight) * 1.6:
				gain = sight_gain(m, p, d) * mul
		if gain > 0.0:
			aw = minf(1.2, aw + gain * dt)
			m.mem["threat"] = p.global_position
			m.mem["seen_t"] = m.age_t
		else:
			aw = maxf(0.0, aw - float(m.sense.forget) * dt)
		m.mem["aw"] = aw
		return gain

	# Shots, blasts and engines, as against footsteps and rustling.
	func loud(nkind: String) -> bool:
		return nkind == "explosion" or nkind == "gunfire" or nkind == "vehicle" or nkind == "scream" or (nkind == "player" and Hearing.player_noise >= 18.0)

# ==================================================================================================
# MUTANT BOAR: "the gore".
#   unaware     roots in the dirt, head down, wandering its patch
#   suspicious  head up and a snort (the tell), then it squares up and paws the ground. It does not
#               come over: it is warning you off. Back away and it goes back to rooting
#   hunting     stay inside its ground (13 m) for a couple of seconds and it turns on you:
#               one or two BLUFF charges that pull up short, then the real thing: it paws and
#               squeals (0.85 s), then a flat-out CHARGE in a straight line that it can barely
#               steer. It overshoots, skids, wheels round and comes again. Anything solid in its
#               line (a tree, a rock, a wall, a wreck) stops it cold: STUNNED for 2.4 s
#   desperate   under 35%: it bolts (and is gone), or, cornered, shot again as it runs, or a named
#               old beast, it turns relentless: no bluffs, shorter tells, faster wheels
# counters: back off while it is still warning; sidestep the charge at the last moment; put a tree
#           between you and it; shoot it while it wheels or lies stunned.
# mem keys: aw, threat, seen_t, warn_t, hit (the survivor really has hurt it), mode (face | bluff |
#           charge | wheel), bluffs, dir, from, ct, cmax, gored, wheel_until, bolt, bolt_t, relent
# ==================================================================================================
class Boar extends Wild:
	const TERRITORY := 13.0
	const BACK_OFF := 24.0          # past this an unhurt boar lets it go
	const CHARGE_WIND := 0.85
	const CHARGE_SPD := 1.3         # x its run
	const TURN := 0.42              # rad / s it can bend a charge
	const STUN := 2.4

	func senses(_m: Monster) -> Dictionary:
		return {"sharp": 0.9, "sus": 0.3, "forget": 0.25, "grace": 2.5, "search": 5.0, "desperate": 0.35, "alert_sight": 1.8}

	func setup(m: Monster) -> void:
		m.mem["aw"] = 0.0
		m.mem["mode"] = "face"
		m.mem["boss"] = float(m._opts.get("hp_mul", 1.0)) >= 2.0

	func heard(m: Monster, pos: Vector3, nkind: String, dist_: float) -> bool:
		if m.state == "chase" or m.state == "flee" or m.dormant:
			return true
		if nkind == "fire" or nkind == "lure":
			return true
		var aw := float(m.mem.get("aw", 0.0))
		aw = maxf(aw, 0.6) if (loud(nkind) and dist_ < 40.0) else minf(1.0, aw + 0.2)
		m.mem["aw"] = aw
		m.mem["threat"] = pos
		if aw >= float(m.sense.sus) and m.stage == "unaware":
			m.notice(m.global_position)
		return true

	func ally_called(_m: Monster, _c: Dictionary) -> void:
		pass                               # the deer's alarms are nothing to a boar

	func think(m: Monster, dt: float) -> void:
		var p := player(m)
		if m.state == "flee":
			if m.mem.get("bolt", false) and p != null:
				# keep going until it is well clear
				var bt := float(m.mem.get("bolt_t", 0.0)) + dt
				m.mem["bolt_t"] = bt
				if dist(m, p) < 50.0 and bt < 14.0:
					m.state_t = minf(m.state_t, 3.0)
					m._flee(p.global_position)
					m.state_t = 3.0
			return
		if m.state == "chase" or m.dormant:
			return
		var gain := watch(m, p, dt, 1.0)
		var aw := float(m.mem.get("aw", 0.0))
		if m.stage == "unaware":
			m.awareness = aw
			m.mem["warn_t"] = 0.0
			if aw >= float(m.sense.sus):
				m.notice(m.global_position)
			return
		# warning them off: it holds its ground for as long as they are about
		m.awareness = aw if aw < 0.12 else maxf(aw, float(m.sense.sus) + 0.02)
		m.state_t = minf(m.state_t, 4.0)
		if p == null or p.dead:
			return
		var d := dist(m, p)
		var wt := float(m.mem.get("warn_t", 0.0))
		if gain > 0.0 and d < TERRITORY:
			wt += dt
		else:
			wt = maxf(0.0, wt - dt * 0.5)
		m.mem["warn_t"] = wt
		if wt >= 2.2 or (gain > 0.0 and d < 5.0):
			_provoke(m, p, m.rng.randi_range(1, 2))

	# It has had enough of them: from here Monster treats it as hostile (the flag the old brain set
	# when the survivor shot it), until it calms down again.
	func _provoke(m: Monster, p: Player, bluffs: int) -> void:
		m.hurt_by_player = true
		m.mem["bluffs"] = bluffs
		m.mem["mode"] = "face"
		m.attack_cd = 0.5
		m._engage(p)

	# ---------------- unaware ----------------
	func idle(m: Monster, delta: float) -> void:
		m.wander_step(delta)
		if Vector2(m.velocity.x, m.velocity.z).length() < 0.3:
			m.behaviour = "rooting"
			m.set_pose("root")
			if m.lod == 0 and every(m, "_grunt", m.rng.randf_range(7.0, 14.0)):
				SFX.play_3d("boar_grunt", m.global_position + Vector3.UP * 0.5, -12.0, m.rng.randf_range(0.9, 1.1), 22.0)
		else:
			m.behaviour = "trotting"
			m.clear_pose("root")

	# ---------------- suspicious ----------------
	func noticed(m: Monster) -> void:
		m.mem["sus_t"] = m.age_t + 0.9
		m.play_pose("snort", 0.5)
		SFX.play_3d("boar_grunt", m.global_position + Vector3.UP * 0.6, -2.0, 1.3, 40.0)

	func suspicious(m: Monster, delta: float) -> void:
		var th: Vector3 = m.mem.get("threat", Vector3.INF)
		m.hold(delta, th, 5.0)
		if m.age_t < float(m.mem.get("sus_t", 0.0)):
			m.behaviour = "head up"
			m.set_pose("alert")
		else:
			m.behaviour = "pawing the ground"
			m.clear_pose("alert")
			m.set_pose("paw")
			if m.lod == 0 and every(m, "_grunt", 1.6):
				SFX.play_3d("boar_grunt", m.global_position + Vector3.UP * 0.6, -5.0, m.rng.randf_range(0.8, 0.95), 35.0)

	# ---------------- hunting ----------------
	func spotted(m: Monster) -> void:
		m.mem["mode"] = "face"
		m.attack_cd = maxf(m.attack_cd, 0.4)

	func hunt(m: Monster, delta: float) -> void:
		if m.state == "flee":
			m.behaviour = "bolting"
			m.set_pose("bolt")
			m.move_to(m.investigate_pos, float(m.def.run), delta)
			return
		var p := m.target as Player
		if p == null or in_vehicle(p) or m.horde:
			m.behaviour = "attacking"
			m.legacy_chase(delta)
			return
		var gp := m.global_position
		var tp := p.global_position
		var d := flat(gp, tp)
		var relent: bool = m.mem.get("relent", false)
		match String(m.mem.get("mode", "face")):
			"bluff":
				_running(m, delta, p, false)
			"charge":
				_running(m, delta, p, true)
			"wheel":
				m.behaviour = "wheeling round"
				m.clear_pose("charge")
				m.hold(delta, tp, 7.0 if relent else 4.5)
				if m.age_t >= float(m.mem.get("wheel_until", 0.0)):
					m.mem["mode"] = "face"
					m.attack_cd = minf(m.attack_cd, 0.15)
			_:
				m.clear_pose("charge")
				if not (m.sees_target or m.lost_t <= float(m.sense.grace)):
					m.behaviour = "looking for you"
					var kg := m.chase_goal()
					if flat(gp, kg) > 2.0:
						m.move_to(kg, float(m.def.run) * 0.6, delta)
					else:
						m.hold(delta)
					return
				if not relent and not m.mem.get("hit", false) and d > BACK_OFF:
					# they left its ground: that is all it wanted
					m.mem["aw"] = 0.2
					m.give_up()
					return
				if d > 24.0:
					m.behaviour = "coming on"
					m.move_to(tp, float(m.def.run) * 0.6, delta)
					return
				m.hold(delta, tp, 8.0)
				m.set_pose("paw", 0.7)
				m.behaviour = "squaring up"
				if m.attack_cd > 0.0:
					return
				if d <= float(m.def.reach) and absf(tp.y - gp.y) < 2.0:
					# right on top of it: a toss of the tusks
					m.behaviour = "goring"
					m.start_attack("melee", 0.35, float(m.def.rate))
					SFX.play_3d("boar_grunt", gp + Vector3.UP * 0.6, 0.0, 1.2, 40.0)
				elif int(m.mem.get("bluffs", 0)) > 0 and not relent and d > 6.5:
					m.behaviour = "bluffing"
					m.start_attack("bluff", 0.55, -1.0, "paw")
					SFX.play_3d("boar_grunt", gp + Vector3.UP * 0.6, 0.0, 1.05, 45.0)
				else:
					# the real one: the squeal and the pawing are the warning
					m.behaviour = "about to charge"
					m.start_attack("charge", CHARGE_WIND * (0.6 if relent else 1.0), -1.0, "paw")
					SFX.play_3d("boar_grunt", gp + Vector3.UP * 0.6, 4.0, 0.72, 60.0)

	func strike(m: Monster, attack: String) -> bool:
		if attack != "bluff" and attack != "charge":
			return false
		var p := m.target as Player
		if p == null or not is_instance_valid(p):
			m.mem["mode"] = "face"
			return true
		var dir := BrainBeast.dir_flat(m.global_position, p.global_position)
		if dir == Vector3.ZERO:
			dir = -m.global_transform.basis.z
		m.mem["dir"] = dir
		m.mem["from"] = m.global_position
		m.mem["ct"] = 0.0
		m.mem["gored"] = false
		var d := flat(m.global_position, p.global_position)
		if attack == "bluff":
			m.mem["mode"] = "bluff"
			m.mem["bluffs"] = int(m.mem.get("bluffs", 1)) - 1
			m.mem["cmax"] = clampf((d - 4.5) / (float(m.def.run) * 0.9), 0.3, 0.75)
		else:
			m.mem["mode"] = "charge"
			m.mem["cmax"] = d / (float(m.def.run) * CHARGE_SPD) + 1.1
		return true

	# A bluff or a charge: flat out along the line it set off on.
	func _running(m: Monster, delta: float, p: Player, real: bool) -> void:
		var gp := m.global_position
		var tp := p.global_position
		var dir: Vector3 = m.mem.get("dir", -m.global_transform.basis.z)
		var spd := float(m.def.run) * (CHARGE_SPD if real else 0.9)
		var t := float(m.mem.get("ct", 0.0)) + delta
		m.mem["ct"] = t
		var to := tp - gp
		to.y = 0.0
		var ahead := to.dot(dir)
		m.set_pose("charge")
		if not real:
			m.behaviour = "bluff charge"
			if t >= float(m.mem.get("cmax", 0.5)) or to.length() < 4.5:
				# pulls up short in a spray of dirt and tosses its head
				m.mem["mode"] = "face"
				m.clear_pose("charge")
				m.play_pose("snort", 0.6)
				m.attack_cd = 1.2
				m.velocity.x *= 0.3
				m.velocity.z *= 0.3
				Combat.impact(gp + Vector3.UP * 0.1, Vector3.UP, "dirt")
				SFX.play_3d("boar_grunt", gp + Vector3.UP * 0.6, -1.0, 1.35, 40.0)
				return
		else:
			m.behaviour = "CHARGING"
			# it can bend the line a little while they are still in front of it, not once it is past
			if ahead > 1.5:
				var want := to.normalized()
				var ang := dir.signed_angle_to(want, Vector3.UP)
				dir = dir.rotated(Vector3.UP, clampf(ang, -TURN * delta, TURN * delta))
				m.mem["dir"] = dir
			# something solid in the line stops it cold
			if t > 0.3 and _hit_solid(m, dir, spd):
				_stunned(m, dir)
				return
			if not m.mem.get("gored", false) and to.length() < 1.5 and ahead > -0.4 and absf(tp.y - gp.y) < 1.8:
				m.mem["gored"] = true
				m._atk_t = 0.0
				GameData.take_damage(m.dmg * 1.5, m.display_name, gp)
				var side := dir.cross(Vector3.UP)
				if side.dot(to) < 0.0:
					side = -side
				p.velocity += dir * 5.0 + side * 5.0 + Vector3.UP * 4.0
				p.trauma = minf(1.0, p.trauma + 0.6)
				SFX.play_3d("melee_hit", gp + Vector3.UP * 0.6, 2.0, 0.8, 40.0)
				m.mem["skip_t"] = t + 0.45
			if ahead < -5.0 or t >= float(m.mem.get("cmax", 2.0)):
				# overshot: it skids round to find them again
				m.mem["mode"] = "wheel"
				m.mem["wheel_until"] = m.age_t + (0.55 if m.mem.get("relent", false) else 1.0)
				m.attack_cd = 0.0
				Combat.impact(gp + Vector3.UP * 0.1, Vector3.UP, "dirt")
				return
		m.velocity.x = dir.x * spd
		m.velocity.z = dir.z * spd
		m._face(dir, delta * 12.0)

	# Did the last slide run it into something that is not a body? (reads the slide, no ray)
	func _hit_solid(m: Monster, dir: Vector3, spd: float) -> bool:
		if float(m.mem.get("ct", 0.0)) < float(m.mem.get("skip_t", 0.0)):
			return false
		if Vector2(m.velocity.x, m.velocity.z).length() > spd * 0.45:
			return false
		for i in m.get_slide_collision_count():
			var c := m.get_slide_collision(i)
			if c.get_normal().dot(dir) < -0.55 and not (c.get_collider() is CharacterBody3D):
				return true
		return false

	func _stunned(m: Monster, dir: Vector3) -> void:
		m.mem["mode"] = "face"
		m.clear_pose("charge")
		m.play_pose("stunned", STUN)
		m.stagger = maxf(m.stagger, STUN)
		m.attack_cd = STUN + 0.6
		m.velocity = -dir * 1.5
		m.behaviour = "STUNNED"
		var at := m.global_position + dir * 0.6 + Vector3.UP * 0.5
		Combat.impact(at, -dir, "wood")
		SFX.play_3d("thunk", at, 4.0, 0.7, 50.0)
		SFX.play_3d("boar_grunt", at, 2.0, 1.6, 45.0)

	func hurt(m: Monster, info: Dictionary, _amount: float, _part: String) -> void:
		if info.get("source", "") != "player":
			return
		m.mem["hit"] = true
		m.mem["bluffs"] = 0
		if m.mem.get("bolt", false):
			var p := player(m)
			if p != null and not m.mem.get("relent", false) and m.rng.randf() < 0.55 and not _cornered(m, p.global_position):
				m._flee(p.global_position)
			else:
				# shot again as it ran, or nowhere left to go: it turns
				m.mem["bolt"] = false
				m.mem["relent"] = true
				m.mem["mode"] = "face"

	# ---------------- desperate ----------------
	func desperate(m: Monster) -> void:
		var p := player(m)
		SFX.play_3d("boar_grunt", m.global_position + Vector3.UP * 0.6, 3.0, 1.5, 60.0)
		if p == null or m.mem.get("boss", false) or m.rng.randf() < 0.4 or _cornered(m, p.global_position):
			m.mem["relent"] = true
			return
		m.mem["bolt"] = true
		m.mem["bolt_t"] = 0.0
		m.cancel_attack()
		m.mem["mode"] = "face"
		m._flee(p.global_position)

	# Nowhere to run: something solid within 7 m on the line away from the threat.
	func _cornered(m: Monster, from: Vector3) -> bool:
		var away := BrainBeast.dir_flat(from, m.global_position)
		if away == Vector3.ZERO:
			return false
		return BrainBeast.blocked(m, m.global_position, m.global_position + away * 7.0, 0.5)

	func search(m: Monster, delta: float) -> void:
		m.behaviour = "snuffling about"
		m.set_pose("root", 0.6)
		mill(m, delta, 5.0, float(m.def.walk) * 1.5)

	func calmed(m: Monster) -> void:
		m.hurt_by_player = bool(m.mem.get("hit", false))
		m.mem["mode"] = "face"
		m.mem["bolt"] = false
		m.mem["warn_t"] = 0.0
		m.mem["aw"] = minf(float(m.mem.get("aw", 0.0)), 0.2)

	func far(m: Monster, delta: float) -> void:
		if m.state == "flee":
			m.move_to(m.investigate_pos, float(m.def.run), delta)
		else:
			m.move_to(m.chase_goal(), float(m.def.run) * 0.6, delta)

# ==================================================================================================
# DEER: "the bolt".
#   unaware     a small herd (a lone deer brings one or two with it) grazes, heads down, drifting
#               together; ONE head is always up, and they take that in turns. The grazers see half
#               as well as the sentinel
#   suspicious  it SEES now: something caught its eye and every head in the herd comes up; they
#               freeze, staring at the place. Stay still and low and they go back to grazing (a
#               little warier each time); keep coming upright and they are gone
#   hunting     (fleeing) the herd BOLTS away from the threat in bounding arcs, one after another,
#               runs until it is 55 m clear, regroups there and grazes again. A shot scatters them
#               in all directions at once
# hunting them: a walking survivor is seen at about 34 m by day, a crouch-walking one at about
#           14 m, a crouched and still one at 10 m, and the grazers at half that: creep in while
#           the watcher looks the other way, stop when the heads come up, shoot from 15-25 m.
#           A wounded deer runs slower.
# mem keys: aw, threat, seen_t, wary, rank, n, cen (herd centre), sentinel, run_t, scatter, goal,
#           kin (it was brought by another deer), by_call
# ==================================================================================================
class Deer extends Wild:
	const HERD_R := 28.0
	const SAFE := 55.0
	const WATCH := 7.0              # seconds a deer keeps the watch before the next takes over

	func senses(_m: Monster) -> Dictionary:
		return {"sharp": 0.85, "sus": 0.3, "forget": 0.12, "touch": 4.0}

	func setup(m: Monster) -> void:
		var o := m._opts
		m.mem["aw"] = 0.0
		m.mem["wary"] = 0.0
		m.mem["rank"] = 0
		m.mem["n"] = 1
		m.mem["kin"] = bool(o.get("kin", false))
		if not m.mem.kin and not m.dormant and not bool(o.get("solo", false)):
			_bring_herd.call_deferred(m, m.rng.randi_range(1, 2))

	# A deer is never alone: it brings one or two of its own with it.
	func _bring_herd(m: Monster, n: int) -> void:
		if not is_instance_valid(m) or m.dead or not m.is_inside_tree():
			return
		var w := m.get_parent()
		if w == null or not w.has_method("spawn_monster"):
			return
		for i in n:
			var a := m.rng.randf() * TAU
			var at := m.global_position + Vector3(cos(a), 0, sin(a)) * m.rng.randf_range(3.0, 6.0)
			var g := BrainBeast.ground_at(m, at)
			if g == Vector3.INF:
				continue
			w.call("spawn_monster", "deer", g + Vector3.UP * 0.3, m.level, {"kin": true, "leash": m.leash, "home": m.home})

	func heard(m: Monster, pos: Vector3, nkind: String, dist_: float) -> bool:
		if m.dormant or nkind == "fire":
			return true
		if loud(nkind):
			# a shot scatters the herd, every one its own way
			if m.state != "flee" or float(m.mem.get("run_t", 0.0)) > 1.5:
				_bolt(m, pos, true)
			return true
		if m.state == "flee":
			return true
		var aw := minf(1.2, float(m.mem.get("aw", 0.0)) + 0.25 + 0.5 * clampf(1.0 - dist_ / 10.0, 0.0, 1.0))
		m.mem["aw"] = aw
		m.mem["threat"] = pos
		if aw >= 1.0:
			_bolt(m, pos, false)
		elif aw >= float(m.sense.sus) and m.stage == "unaware":
			m.notice(m.global_position)
		return true

	func think(m: Monster, dt: float) -> void:
		if m.dormant:
			return
		if every(m, "_herd", 1.3):
			_herd(m)
		if m.state == "flee":
			var th: Vector3 = m.mem.get("threat", m.global_position)
			var rt := float(m.mem.get("run_t", 0.0))
			if flat(m.global_position, th) < SAFE and rt < 13.0:
				m.state_t = minf(m.state_t, 3.0)        # not clear yet: keep running
			elif m.state_t < 6.5:
				m.state_t = 6.5
			return
		var w := float(m.mem.get("wary", 0.0))
		if w > 0.0:
			m.mem["wary"] = maxf(0.0, w - dt / 90.0)
		var up: bool = m.mem.get("sentinel", false) or m.stage != "unaware"
		watch(m, player(m), dt, (1.0 if up else 0.5) * (1.0 + 0.25 * w))
		var aw := float(m.mem.get("aw", 0.0))
		if m.stage == "unaware":
			m.awareness = aw
			if aw >= float(m.sense.sus):
				m.notice(m.global_position)
			return
		# heads up: frozen for as long as something is there
		m.awareness = aw if aw < 0.12 else maxf(aw, float(m.sense.sus) + 0.02)
		m.state_t = minf(m.state_t, 4.0)
		if aw >= 1.0:
			_bolt(m, m.mem.get("threat", m.global_position), false)

	# Who is in the herd (deer within HERD_R), where its middle is, and whose turn the watch is.
	func _herd(m: Monster) -> void:
		var id := m.get_instance_id()
		var rank := 0
		var n := 1
		var cen := m.global_position
		var wild_born := false
		for a in allies(m, HERD_R):
			var o := a as Monster
			if o.kind != "deer":
				continue
			n += 1
			cen += o.global_position
			if o.get_instance_id() < id:
				rank += 1
			if not o.mem.get("kin", false):
				wild_born = true
		m.mem["n"] = n
		m.mem["rank"] = rank
		m.mem["cen"] = cen / float(n)
		if n > 1:
			m.mem["sentinel"] = int(Time.get_ticks_msec() / (WATCH * 1000.0)) % n == rank
		else:
			# alone, it lifts its head every so often
			m.mem["sentinel"] = int(Time.get_ticks_msec() / 3500.0 + id) % 3 == 0
		# a deer brought by another goes when that one has gone (the Director frees its own far off)
		if m.mem.get("kin", false) and not wild_born and m._pd > 165.0 and m.state != "flee":
			m.queue_free()

	func _bolt(m: Monster, from: Vector3, scatter: bool) -> void:
		m.mem["threat"] = from
		m.mem["run_t"] = 0.0
		m.mem["aw"] = 1.0
		m.mem["wary"] = minf(3.0, float(m.mem.get("wary", 0.0)) + 1.0)
		m.mem["scatter"] = m.rng.randf_range(-1.25, 1.25) if scatter else m.rng.randf_range(-0.3, 0.3)
		m.mem["_goal_t"] = 0.0
		var was_fleeing := m.state == "flee"
		m._flee(from)
		if not was_fleeing and not scatter and not m.mem.get("by_call", false):
			m.call_allies("bolt", HERD_R, from)

	func ally_called(m: Monster, c: Dictionary) -> void:
		var from = c.get("from", null)
		if from == null or not is_instance_valid(from) or (from as Monster).kind != "deer" or m.state == "flee":
			return
		if String(c.kind) == "bolt":
			m.mem["by_call"] = true
			_bolt(m, c.pos, false)
			m.mem["by_call"] = false
		elif m.stage == "unaware":
			m.mem["aw"] = maxf(float(m.mem.get("aw", 0.0)), 0.5)
			m.mem["threat"] = c.pos
			m.mem["by_call"] = true
			m.notice(m.global_position)
			m.mem["by_call"] = false

	# ---------------- unaware ----------------
	func idle(m: Monster, delta: float) -> void:
		var cen: Vector3 = m.mem.get("cen", m.global_position)
		var apart := flat(m.global_position, cen)
		if int(m.mem.get("n", 1)) > 1 and apart > 9.0:
			m.behaviour = "rejoining the herd"
			m.clear_pose("graze")
			m.clear_pose("scan")
			m.move_to(cen, float(m.def.walk) * (2.4 if apart > 20.0 else 1.5), delta)
			return
		if m.mem.get("sentinel", false):
			m.behaviour = "keeping watch"
			m.clear_pose("graze")
			m.set_pose("scan")
			m.hold(delta)
			return
		m.clear_pose("scan")
		m.wander_step(delta)
		if Vector2(m.velocity.x, m.velocity.z).length() < 0.3:
			m.behaviour = "grazing"
			m.set_pose("graze")
		else:
			m.behaviour = "drifting"
			m.clear_pose("graze")

	# ---------------- suspicious: heads up, frozen ----------------
	func noticed(m: Monster) -> void:
		if not m.mem.get("by_call", false) and every(m, "_call_cd", 5.0):
			m.call_allies("alert", HERD_R, m.mem.get("threat", m.global_position))

	func suspicious(m: Monster, delta: float) -> void:
		m.behaviour = "frozen, staring"
		m.set_pose("alert")
		m.hold(delta, m.mem.get("threat", Vector3.INF), 3.5)

	# ---------------- "hunting": the bolt ----------------
	func hunt(m: Monster, delta: float) -> void:
		if m.state != "flee":
			m.hold(delta)
			return
		var rt := float(m.mem.get("run_t", 0.0)) + delta
		m.mem["run_t"] = rt
		var gp := m.global_position
		if every(m, "_goal_t", 0.5):
			var th: Vector3 = m.mem.get("threat", gp)
			var away := BrainBeast.dir_flat(th, gp)
			if away == Vector3.ZERO:
				away = -m.global_transform.basis.z
			# a bounding arc: the line swings from side to side as it goes
			var ang := float(m.mem.get("scatter", 0.0)) + sin(rt * 1.5 + float(m.get_instance_id() % 13)) * 0.4
			var g := gp + away.rotated(Vector3.UP, ang) * 16.0
			m.mem["goal"] = g
		m.behaviour = "bolting"
		m.set_pose("bolt")
		m.set_pose("bound")
		var spd := float(m.def.run) * (0.7 if m.hp_frac() < 0.6 else 1.0)
		m.move_to(m.mem.get("goal", gp), spd, delta)
		# the bound itself: it springs off the ground every stride
		if m.is_on_floor() and rt > 0.25 and every(m, "_hop", 0.6):
			m.velocity.y = 3.3

	func hurt(m: Monster, info: Dictionary, _amount: float, _part: String) -> void:
		# (Monster.take_hit has already turned it to flee)
		var from: Vector3 = m.global_position - (info.get("dir", Vector3.FORWARD) as Vector3) * 20.0
		var a = info.get("attacker", null)
		if a is Node3D:
			from = (a as Node3D).global_position
		m.mem["threat"] = from
		m.mem["run_t"] = 0.0
		m.mem["aw"] = 1.0
		m.mem["scatter"] = m.rng.randf_range(-0.5, 0.5)
		m.mem["wary"] = 3.0
		# an arrow makes no sound: the others go because this one did
		m.call_allies("bolt", HERD_R, from)

	func calmed(m: Monster) -> void:
		# where it stopped is where it grazes now
		if float(m.mem.get("run_t", 0.0)) > 0.0:
			m.home = m.global_position
			m.wander_to = Vector3.INF
			m.mem["run_t"] = 0.0
		m.mem["aw"] = minf(float(m.mem.get("aw", 0.0)), 0.15)
		m.clear_pose("bound")
