class_name BrainUndead
extends MonsterBrain
# The undead's brains. One class per kind; register() is the only place a kind is switched on.
# The Walker is the reference implementation of the framework (see the guide in MonsterBrain.gd).

static func register(reg: Dictionary) -> void:
	reg["walker"] = Walker.new()
	reg["runner"] = Runner.new()        # "the flank"
	reg["brute"] = Brute.new()          # "the charge"
	reg["screamer"] = Screamer.new()    # "the call"
	reg["bloater"] = Bloater.new()      # "the cloud"

# ==================================================================================================
# WALKER: "the grab".
#   unaware     shambles about, stands swaying, kneels feeding on a carcass, or lies "dead" on the
#               ground (and gets up when someone passes close: closer if they creep, further if they run)
#   suspicious  stops, the head comes slowly round, a rising groan; then it drifts over to the place.
#               The groan is a call: walkers within 18 m turn toward the same place a beat later
#   hunting     a slow straight shamble, arms out, at whatever it can see; to the last place it saw
#               them when it cannot. At arm's reach it GRABS: a wind-up tell (both arms flung up and
#               wide, the head drawn back), then it holds on: the survivor is slowed to a crawl and
#               bitten about once a second until they shove it off (melee), stagger it, kill it, or
#               it loses its grip. Its "found them" groan brings the others to that place
#   searching   mills about where it lost them, then gives up
#   desperate   a crippled leg (leg hits worth 30% of its health) or health under 30% drops it to a
#               CRAWLER: prone, slow, silent, and it grabs ankles
# mem keys: act (wander | stand | feed | dead), wake_r, rise_t, sus_t, crawl, leg, hold, hold_n,
#           bite_t, grip, carcass
# ==================================================================================================
class Walker extends MonsterBrain:
	const GROAN_R := 18.0          # how far a groan carries to other walkers
	const GRAB_WIND := 0.75        # the tell before a grab lands (seconds)
	const BITE_EVERY := 1.1
	const BITE_FIRST := 0.9        # a held survivor has this long before the first bite
	const BITE_DMG := 0.55         # x its normal hit: held, it does less per second than it used to by clawing
	const HOLD_MAX := 4.5
	const CRAWL_SPEED := 0.85

	static var _carcass_mats: Array = []

	func senses(_m: Monster) -> Dictionary:
		# dim: it sees a walking survivor at 14 m by day (a creeping one at under 6, a running one at 21)
		return {"sight": 14.0, "sharp": 0.75, "grace": 1.2, "search": 10.0}

	func setup(m: Monster) -> void:
		var o := m._opts
		var act := String(o.get("idle", ""))
		if act == "":
			act = "wander"
			# the ones sent somewhere (hordes, the ambush, sieges, screamers' packs) just walk
			if not (m.horde or o.get("rush", false) or o.has("goto") or o.get("siege", false) or m.dormant or not m.revenant.is_empty()):
				var r := m.rng.randf()
				if r < 0.12:
					act = "dead"
				elif r < 0.26:
					act = "feed"
				elif r < 0.5:
					act = "stand"
		m.mem["act"] = act
		m.mem["wake_r"] = m.rng.randf_range(2.6, 5.0)
		m.mem["leg"] = 0.0

	func think(m: Monster, _dt: float) -> void:
		# a screamer's call: for as long as it lasts it does not lose interest
		if BrainUndead.frenzied(m) and m.state == "investigate":
			m.awareness = maxf(m.awareness, 0.6)

	# ---------------- unaware ----------------
	func idle(m: Monster, delta: float) -> void:
		if m.mem.get("crawl", false):
			_crawl_form(m)
			m.behaviour = "crawling"
			if m.wander_to != Vector3.INF and flat(m.global_position, m.wander_to) > 1.2:
				m.move_to(m.wander_to, CRAWL_SPEED * 0.6, delta)
			else:
				m.hold(delta)
			return
		match String(m.mem.get("act", "wander")):
			"dead":
				m.behaviour = "playing dead"
				m.set_pose("dead")
				m.set_low(m.pose_k("dead") > 0.6)     # the low box once the body is actually down
				m.sense_mul = 0.0
				m.mute = true
				m.hold(delta)
				if every(m, "_dead_chk", 0.3):
					var p := player(m)
					if p != null and not p.dead and m._hostile_to_player():
						var r := float(m.mem.wake_r) * (0.55 if crouched(p) else (1.5 if sprinting(p) else 1.0))
						if dist(m, p) < r:
							m.awareness = maxf(m.awareness, 0.7)
							m.notice(p.global_position)
			"feed":
				m.behaviour = "feeding"
				var c := _carcass(m)
				m.set_pose("feed")
				m.sense_mul = 0.5
				m.hold(delta, c, 3.0)
				if every(m, "_chew", m.rng.randf_range(2.2, 4.5)):
					SFX.play_3d("bite", m.global_position + Vector3.UP * 0.5, -10.0, m.rng.randf_range(0.7, 0.9), 18.0)
			"stand":
				m.behaviour = "standing"
				m.hold(delta)
				m.rotation.y += sin(m.age_t * 0.23 + float(m.get_instance_id() % 17)) * 0.12 * delta
			_:
				m.behaviour = "shambling"
				m.wander_step(delta)

	# ---------------- suspicious ----------------
	func noticed(m: Monster) -> void:
		m.mem["sus_t"] = m.age_t + 0.9
		if m.mem.get("crawl", false):
			return
		_voice(m, "zombie_groan", -1.0, 0.82)
		m.play_pose("groan", 1.1)
		# its groan turns the others' heads (not the ones it was itself called by: no echoing forever)
		if not m.mem.get("by_call", false) and every(m, "_call_cd", 8.0):
			m.call_allies("groan", GROAN_R, m.investigate_pos)

	func suspicious(m: Monster, delta: float) -> void:
		if _getting_up(m, delta):
			return
		_crawl_form(m)
		if m.age_t < float(m.mem.get("sus_t", 0.0)):
			# the tell: it stops and the head comes round before the body follows
			m.behaviour = "listening"
			m.hold(delta, m.investigate_pos, 1.6)
			return
		if m.investigate_pos != Vector3.INF and flat(m.global_position, m.investigate_pos) > 1.6:
			m.behaviour = "drifting over"
			m.move_to(m.investigate_pos, _speed(m, float(m.def.walk) * 1.3), delta)
		else:
			m.behaviour = "looking about"
			m.hold(delta)
			m.rotation.y += delta * 0.7

	func ally_called(m: Monster, c: Dictionary) -> void:
		if String(c.kind) == "scream":
			# a screamer's call: up, faster and braver for ten seconds (crawlers just turn to it)
			m.mem["by_call"] = true
			BrainUndead.take_scream(m, c)
			m.mem.erase("by_call")
			m.mem["sus_t"] = 0.0
			return
		if String(c.kind) == "groan" and BrainUndead.frenzied(m):
			return      # the screamer told it where the survivor is: a groan from the pack does not turn it back
		if m.stage == "unaware" or m.stage == "suspicious":
			# some of the "dead" stay down through it
			if String(m.mem.get("act", "")) == "dead" and m.rng.randf() < 0.5:
				return
			m.mem["by_call"] = true
			m.awareness = maxf(m.awareness, 0.45)
			m.notice(c.pos)
			m.mem.erase("by_call")
		elif String(c.kind) == "found" and not m.sees_target and m.target is Player:
			m.tell(c.pos)

	# ---------------- hunting ----------------
	func spotted(m: Monster) -> void:
		if m.mem.get("crawl", false):
			return
		_voice(m, "zombie_attack", 0.0, m.rng.randf_range(0.85, 1.05))
		m.play_pose("groan", 0.7)
		if not m.horde and m.target is Player and every(m, "_call_cd", 6.0):
			m.call_allies("found", GROAN_R, m.known_pos)

	func hunt(m: Monster, delta: float) -> void:
		if _getting_up(m, delta):
			return
		var crawl: bool = m.mem.get("crawl", false)
		_crawl_form(m)
		if m.mem.get("hold", false):
			_holding(m, delta)
			return
		var gp := m.global_position
		var goal := m.chase_goal()
		if not (m.sees_target or m.lost_t <= float(m.sense.grace)):
			m.behaviour = "to where it saw you"
			if flat(gp, goal) > 1.5:
				m.move_to(goal, _speed(m, float(m.def.run)), delta)
			else:
				m.hold(delta)
			return
		var tp := m._target_pos(m.target)
		var fl := flat(gp, tp)
		if fl <= _reach(m) and absf(tp.y - gp.y) < 2.5:
			m.hold(delta, tp, 10.0)
			if m.attack_cd <= 0.0:
				var p := m.target as Player
				if p != null and p.can_be_held():
					# the grab: a tell the survivor can step back from, then it has hold
					m.behaviour = "grabbing"
					m.start_attack("grab", GRAB_WIND * (0.85 if crawl else 1.0), float(m.def.rate) + 0.6, "grab_wind")
					_voice(m, "zombie_attack", -2.0, m.rng.randf_range(0.7, 0.85))
				else:
					# someone else has them (or it is fighting a raider): the old claw swipe
					m.behaviour = "clawing"
					m.start_attack("melee", maxf(0.22, float(m.def.rate) * 0.32), float(m.def.rate))
					if m.rng.randf() < 0.5:
						_voice(m, "zombie_attack", -4.0, m.rng.randf_range(0.9, 1.2))
			return
		m.behaviour = "crawling at you" if crawl else "shambling at you"
		# the old pace: a slow shamble from far off, quicker once it is close
		m.move_to(goal, _speed(m, float(m.def.run) if gp.distance_to(tp) <= 12.0 else float(m.def.walk) * 1.6), delta)

	func strike(m: Monster, attack: String) -> bool:
		if attack != "grab":
			return false
		var crawl: bool = m.mem.get("crawl", false)
		var p := m.target as Player
		var got := false
		if p != null and is_instance_valid(p) and not p.dead:
			var to := p.global_position - m.global_position
			var fl := Vector2(to.x, to.z).length()
			var fwd := -m.global_transform.basis.z
			if fl <= _reach(m) + 0.5 and absf(to.y) < 2.5 and (fl < 0.4 or fwd.dot(Vector3(to.x, 0, to.z).normalized()) >= 0.2):
				got = p.hold_begin(m, {"slow": 0.3 if crawl else 0.22, "prompt": "KICK IT OFF" if crawl else "SHOVE IT OFF", "max": (HOLD_MAX - 1.0) if crawl else HOLD_MAX})
		if got:
			m.mem["hold"] = true
			m.mem["bite_t"] = BITE_FIRST
			m.mem["hold_n"] = 0
			m.mem["grip"] = m.hp_max * 0.3
			m.behaviour = "holding on"
			SFX.play_3d("zombie_attack", m.global_position + Vector3.UP * 1.5, 0.0, 0.75, 30.0)
		else:
			# it clutched at nothing and pitches forward: the opening for whoever stepped back
			m.behaviour = "missed"
			m.play_pose("stumble", 0.55)
			m.stagger = maxf(m.stagger, 0.5)
			m.attack_cd = maxf(m.attack_cd, 1.3)
		return true

	func _holding(m: Monster, delta: float) -> void:
		var p := m.target as Player
		if p == null or not is_instance_valid(p) or not p.held_by(m):
			_let_go(m)
			return
		m.behaviour = "holding on"
		m.set_pose("grab")
		var tp := p.global_position
		if flat(m.global_position, tp) > 1.15:
			m.move_to(tp, float(m.def.run), delta)
		else:
			m.hold(delta, tp, 10.0)
		var bt := float(m.mem.get("bite_t", BITE_FIRST)) - delta
		if bt <= 0.0:
			bt = BITE_EVERY
			var n := int(m.mem.get("hold_n", 0))
			m.mem["hold_n"] = n + 1
			m.play_pose("bite", 0.3)
			var crawl: bool = m.mem.get("crawl", false)
			# every other bite carries the infection roll, so a hold is no worse for the Rot than a mauling was
			GameData.take_damage(m.dmg * BITE_DMG * (0.8 if crawl else 1.0), m.display_name, m.global_position, String(m.def.get("bite", "")) if n % 2 == 0 else "")
			SFX.play_3d("bite", m.global_position + Vector3.UP * (0.4 if crawl else 1.5), -2.0, m.rng.randf_range(0.85, 1.1), 25.0)
			p.trauma = minf(1.0, p.trauma + 0.25)
		m.mem["bite_t"] = bt

	func _let_go(m: Monster) -> void:
		m.mem["hold"] = false
		m.clear_pose("grab")
		m.attack_cd = maxf(m.attack_cd, 1.8)

	# ---------------- searching ----------------
	func lost(m: Monster) -> void:
		if not m.mem.get("crawl", false):
			_voice(m, "zombie_groan", -3.0, 0.7)

	func search(m: Monster, delta: float) -> void:
		if _getting_up(m, delta):
			return
		_crawl_form(m)
		m.behaviour = "milling about"
		mill(m, delta, 5.0, _speed(m, float(m.def.walk) * 1.2))

	func calmed(m: Monster) -> void:
		m.sense_mul = 1.0

	# ---------------- desperate: the crawler ----------------
	func wants_desperate(m: Monster) -> bool:
		return m.hp_frac() < 0.3

	func desperate(m: Monster) -> void:
		if m.mem.get("crawl", false):
			return
		m.mem["crawl"] = true
		m.mem["act"] = "wander"
		m.mem["rise_t"] = 0.0
		m.sense_mul = 1.0
		m.mute = true
		m.stagger = maxf(m.stagger, 0.7)       # it goes down (and lets go of anyone it had)
		m.set_pose("crawl")
		SFX.play_3d("zombie_groan", m.global_position + Vector3.UP * 0.6, -2.0, 0.6, 30.0)

	func hurt(m: Monster, info: Dictionary, amount: float, part: String) -> void:
		if part == "leg" and not m.mem.get("crawl", false):
			m.mem["leg"] = float(m.mem.get("leg", 0.0)) + amount
			if float(m.mem.leg) >= m.hp_max * 0.3:
				m.become_desperate()
		if m.mem.get("hold", false) and info.get("source", "") == "player":
			# enough lead in it and it loses its grip
			m.mem["grip"] = float(m.mem.get("grip", 0.0)) - amount
			if float(m.mem.grip) <= 0.0:
				var p := m.target as Player
				if p != null and is_instance_valid(p):
					p.hold_end(m)
				m.stagger = maxf(m.stagger, 0.4)

	func died(m: Monster) -> void:
		var p := player(m)
		if p != null:
			p.hold_end(m)
		var c = m.mem.get("carcass", null)
		if c != null and is_instance_valid(c):
			# what it was eating stays where it lies for a while
			var w := m.get_parent()
			var at: Vector3 = (c as Node3D).global_position
			var yaw: float = (c as Node3D).global_rotation.y
			m.remove_child(c)
			if w != null:
				w.add_child(c)
				(c as Node3D).top_level = false
				(c as Node3D).global_position = at
				(c as Node3D).rotation.y = yaw
				var tw := (c as Node3D).create_tween()
				tw.tween_interval(60.0)
				tw.tween_callback(c.queue_free)
			else:
				c.queue_free()

	# ---------------- shared bits ----------------
	func _reach(m: Monster) -> float:
		return float(m.def.reach) * (0.85 if m.mem.get("crawl", false) else 1.0)

	func _speed(m: Monster, spd: float) -> float:
		return CRAWL_SPEED if m.mem.get("crawl", false) else BrainUndead.fspeed(m, spd)

	func _crawl_form(m: Monster) -> void:
		if m.mem.get("crawl", false):
			m.set_pose("crawl")
			# the low box only once the body is actually down: rounds fired during the fall still hit it
			if m.pose_k("crawl") > 0.6:
				m.set_low(true)

	func _voice(m: Monster, snd: String, vol: float, pitch: float) -> void:
		if m.lod == 0:
			SFX.play_3d(snd, m.global_position + Vector3.UP * (0.5 if m._low else 1.6), vol, pitch, 45.0)

	# Whatever it was doing on the ground (feeding, playing dead) it has to get up from first: a
	# second and a bit, with a groan, before it can come at anyone. True while it is still rising.
	func _getting_up(m: Monster, delta: float) -> bool:
		if m.mem.get("crawl", false):
			return false
		var act := String(m.mem.get("act", "wander"))
		if act == "dead" or act == "feed":
			m.mem["act"] = "wander"
			m.mem["rise_t"] = m.age_t + (1.3 if act == "dead" else 0.75)
			m.set_low(false)
			m.sense_mul = 1.0
			m.mute = false
			if act == "dead":
				_voice(m, "zombie_groan", -1.0, 0.7)
		if m.age_t < float(m.mem.get("rise_t", 0.0)):
			m.behaviour = "getting up"
			m.play_pose("rise", 0.15)
			m.hold(delta, m.known_pos if m.state == "chase" else m.investigate_pos, 2.0)
			return true
		return false

	# What a feeding walker kneels over: a cheap heap of what used to be someone, parked in the
	# world a step in front of it (top_level, so it stays put when the walker gets up and leaves).
	func _carcass(m: Monster) -> Vector3:
		var c = m.mem.get("carcass", null)
		if c != null and is_instance_valid(c):
			return (c as Node3D).global_position
		if _carcass_mats.is_empty():
			_carcass_mats = [MonsterBodies.m(Color(0.2, 0.05, 0.04), 0.6), MonsterBodies.m(Color(0.3, 0.27, 0.22), 0.9), MonsterBodies.m(Color(0.09, 0.02, 0.02), 0.35)]
		var root := Node3D.new()
		root.top_level = true
		var pool := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 0.75
		pm.bottom_radius = 0.8
		pm.height = 0.012
		pm.radial_segments = 10
		pool.mesh = pm
		pool.material_override = _carcass_mats[2]
		pool.position.y = 0.012
		pool.scale = Vector3(1.0, 1.0, 0.7)
		pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(pool)
		var trunk := MeshInstance3D.new()
		var tm := CapsuleMesh.new()
		tm.radius = 0.19
		tm.height = 0.95
		tm.radial_segments = 8
		tm.rings = 3
		trunk.mesh = tm
		trunk.material_override = _carcass_mats[1]
		trunk.rotation = Vector3(0, 0.3, PI * 0.5)
		trunk.position = Vector3(0.05, 0.15, 0)
		trunk.scale = Vector3(1.0, 1.0, 0.75)
		root.add_child(trunk)
		var gut := MeshInstance3D.new()
		var gm := SphereMesh.new()
		gm.radius = 0.24
		gm.height = 0.3
		gm.radial_segments = 8
		gm.rings = 4
		gut.mesh = gm
		gut.material_override = _carcass_mats[0]
		gut.position = Vector3(-0.08, 0.17, 0.02)
		root.add_child(gut)
		m.add_child(root)
		var fwd := -m.global_transform.basis.z
		root.global_position = m.global_position + fwd * 0.75 + Vector3(0, 0.02, 0)
		root.rotation.y = m.rotation.y + m.rng.randf_range(-0.6, 0.6)
		m.mem["carcass"] = root
		return root.global_position

# ==================================================================================================
# Shared by the undead: the screamer's call. Every undead brain answers a "scream" call the same
# way: for FRENZY_SECS it is faster and braver (each kind reads frenzied(m) for what braver means),
# and it turns toward where the screamer saw the survivor.
# ==================================================================================================
const FRENZY_SECS := 10.0
const FRENZY_SPEED := 1.3

static func frenzied(m: Monster) -> bool:
	return m.age_t < float(m.mem.get("frenzy_t", -1.0))

static func fspeed(m: Monster, spd: float) -> float:
	return spd * (FRENZY_SPEED if m.age_t < float(m.mem.get("frenzy_t", -1.0)) else 1.0)

static func take_scream(m: Monster, c: Dictionary) -> void:
	m.mem["frenzy_t"] = m.age_t + FRENZY_SECS
	var at: Vector3 = c.pos
	if m.stage == "unaware" or m.stage == "suspicious":
		m.awareness = maxf(m.awareness, 0.8)
		m.notice(at)
	elif not m.sees_target and m.target is Player:
		m.tell(at)
	if m.lod == 0 and not m._low:
		# it answers: the head goes back and it howls with the screamer
		SFX.play_3d("zombie_attack", m.global_position + Vector3.UP * 1.5, -3.0, m.rng.randf_range(1.05, 1.3), 40.0)
		m.play_pose("groan", 0.8)

# A prop a brain parked in the world next to its monster (m.mem[key]) stays behind for a minute
# when the monster dies, then goes.
static func leave_prop(m: Monster, key: String) -> void:
	var c = m.mem.get(key, null)
	if c == null or not is_instance_valid(c):
		return
	var n := c as Node3D
	var w := m.get_parent()
	var at := n.global_position
	var yaw := n.global_rotation.y
	m.remove_child(n)
	if w == null:
		n.queue_free()
		return
	w.add_child(n)
	n.top_level = false
	n.global_position = at
	n.rotation.y = yaw
	var tw := n.create_tween()
	tw.tween_interval(60.0)
	tw.tween_callback(n.queue_free)

# ==================================================================================================
# RUNNER: "the flank".
#   unaware     crouched and twitching in one spot, then a short sprint to the next, and down again
#   suspicious  FREEZES: dead still, staring at the place, not a sound (the stillness is the tell);
#               then creeps over in a crouch. Called by another, it comes at a run
#   hunting     never straight in. It runs a wide arc round the survivor (packs split: every other
#               runner takes the other side), ducks behind cover when watched from a distance,
#               jukes sideways when aimed at, and comes in once it is at their side or back (or has
#               circled long enough). ONE slash, then away 7 m and round again
#   searching   casts about in a crouch, fast
#   desperate   under 35% it stops dodging: it plants its feet and SCREAMS (0.8 s, rooted: the
#               window), then tackles in a straight line it can barely steer. A hit knocks the
#               survivor down for 0.8 s and the runner tumbles past, staggered, so nothing follows
#               up for free; a miss (a sidestep) pitches it on its face for a second
#   counter     back to a wall so the arc has nowhere to go; shoot it while it screams; sidestep
#               the tackle
# mem keys: side (+1 / -1), phase (flank | commit | away), phase_t, goal, away_to, away_t, cover_to,
#           cover_t, lurk_t, dart_end, sus_t, called, tk (tackling), tk_dir, tk_end, and counters
#           the smoke test reads: dodged, tk_hit, tk_down, tk_miss
# ==================================================================================================
class Runner extends MonsterBrain:
	const SLASH_WIND := 0.32
	const AWAY := 7.5              # how far it backs off after its slash
	const TACKLE_WIND := 0.8       # the scream before a tackle (seconds, rooted)
	const TACKLE_CD := 5.0
	const TACKLE_SPEED := 1.25     # x its run
	const TACKLE_STEER := 0.9      # rad/s: it can barely turn once it has launched
	const KNOCK_DOWN := 0.8        # seconds the survivor is on the floor

	func senses(_m: Monster) -> Dictionary:
		return {"sharp": 1.1, "grace": 1.6, "search": 8.0, "desperate": 0.35}

	# Circling, it keeps track of its quarry over its shoulder: inside 16 m only a wall hides them.
	func can_see(m: Monster, t: Node3D, d: float) -> bool:
		if t is Player and d < 16.0 and (t as Player).in_vehicle == null:
			return m.los_to(t as Player)
		return super.can_see(m, t, d)

	func setup(m: Monster) -> void:
		m.mem["side"] = 1.0 if m.rng.randf() < 0.5 else -1.0
		m.mem["phase"] = "flank"
		m.mem["lurk_t"] = m.rng.randf_range(0.5, 3.0)

	# ---------------- unaware ----------------
	func idle(m: Monster, delta: float) -> void:
		if m.age_t < float(m.mem.get("lurk_t", 0.0)) or m.wander_to == Vector3.INF:
			m.behaviour = "lurking"
			m.set_pose("crouch")
			m.hold(delta)
			if every(m, "_twitch", m.rng.randf_range(0.5, 1.7)):
				# the head snaps round at nothing
				m.play_pose("listen", 0.3)
				m.rotation.y += m.rng.randf_range(-0.5, 0.5)
			return
		if flat(m.global_position, m.wander_to) > 1.4 and m.age_t < float(m.mem.get("dart_end", 0.0)):
			m.behaviour = "darting"
			m.clear_pose("crouch")
			m.move_to(m.wander_to, float(m.def.run) * 0.8, delta)
			return
		if float(m.mem.get("dart_end", 0.0)) < m.age_t - 0.5 and flat(m.global_position, m.wander_to) > 1.4:
			m.mem["dart_end"] = m.age_t + 3.0      # up and off to the next spot
			return
		m.mem["lurk_t"] = m.age_t + m.rng.randf_range(2.5, 6.0)

	# ---------------- suspicious ----------------
	func noticed(m: Monster) -> void:
		m.mem["sus_t"] = m.age_t + 1.5
		m.mute = true

	func suspicious(m: Monster, delta: float) -> void:
		var ip := m.investigate_pos
		if m.age_t < float(m.mem.get("sus_t", 0.0)):
			m.behaviour = "frozen"
			m.set_pose("crouch", 0.5)
			m.hold(delta, ip, 14.0)
			return
		var far := flat(m.global_position, ip) if ip != Vector3.INF else 0.0
		if far > 2.0:
			if far > 14.0 or m.mem.get("called", false):
				m.behaviour = "coming fast"
				m.move_to(ip, BrainUndead.fspeed(m, float(m.def.run) * 0.75), delta)
			else:
				m.behaviour = "creeping over"
				m.set_pose("crouch", 0.8)
				m.move_to(ip, float(m.def.walk) * 2.2, delta)
		else:
			m.behaviour = "looking about"
			m.set_pose("sniff")
			m.hold(delta)
			m.rotation.y += delta * 1.2

	func ally_called(m: Monster, c: Dictionary) -> void:
		if String(c.kind) == "scream":
			BrainUndead.take_scream(m, c)
			m.mem["called"] = true
			return
		if m.stage == "unaware" or m.stage == "suspicious":
			m.mem["called"] = true
			m.awareness = maxf(m.awareness, 0.6)
			m.notice(c.pos)
			m.mem["sus_t"] = m.age_t + 0.4       # no long stare: it was told where
		elif not m.sees_target and m.target is Player:
			m.tell(c.pos)

	func calmed(m: Monster) -> void:
		m.mute = false
		m.mem.erase("called")
		m.mem["phase"] = "flank"
		m.mem["tk"] = false

	# ---------------- hunting ----------------
	func spotted(m: Monster) -> void:
		m.mute = false
		m.mem["phase"] = "flank"
		m.mem["phase_t"] = m.age_t
		m.mem["goal"] = Vector3.INF
		m.mem["pick"] = true
		if m.lod == 0:
			SFX.play_3d("runner_shriek", m.global_position + Vector3.UP * 1.6, -2.0, m.rng.randf_range(0.9, 1.1), 55.0)
		if not m.horde and m.target is Player and every(m, "_call_cd", 6.0):
			m.call_allies("found", 24.0, m.known_pos)

	func think(m: Monster, _dt: float) -> void:
		if m.state != "chase" or m.desperate or m.lod > 0 or not (m.target is Player) or not is_instance_valid(m.target):
			return
		var p := m.target as Player
		var gp := m.global_position
		var tp := m._target_pos(p)
		var to_me := gp - tp
		to_me.y = 0.0
		var d := to_me.length()
		# packs split left and right (chosen once each time it starts round)
		if m.mem.get("pick", true):
			m.mem["pick"] = false
			var rank := 0
			var n := 0
			for a in allies(m, 28.0):
				var o := a as Monster
				if o.kind == "runner" and o.state == "chase":
					n += 1
					if o.get_instance_id() < m.get_instance_id():
						rank += 1
			if n > 0:
				m.mem["side"] = 1.0 if rank % 2 == 0 else -1.0
			elif m.rng.randf() < 0.5:
				m.mem["side"] = -float(m.mem.side)
		if String(m.mem.get("phase", "flank")) != "flank" or d < 0.5:
			return
		if not m.sees_target:
			if m.lost_t <= float(m.sense.grace):
				_arc(m, p)
			return
		# watched from a distance: behind something for a moment
		if d > 9.0 and not m.horde and m.age_t >= float(m.mem.get("cover_t", 0.0)) + 3.0 and looking_at(m, p, 10.0) and every(m, "_cov_cd", 4.0):
			var c := find_cover(m, p.global_position, 7.0)
			if c != Vector3.INF:
				m.mem["cover_to"] = c
				m.mem["cover_t"] = m.age_t + 1.5
		# aimed at: a juke sideways
		if d > 3.5 and aiming_at(m, p, 8.0) and every(m, "_dodge_cd", 1.2):
			var sd := 1.0 if m.rng.randf() < 0.5 else -1.0
			var perp := Vector3(-to_me.z, 0, to_me.x).normalized() * sd
			m._sidestep = perp * 1.8
			m._sidestep_t = 0.45
			m.play_pose("lean_l" if sd > 0.0 else "lean_r", 0.45)
			m.mem["dodged"] = int(m.mem.get("dodged", 0)) + 1
		_arc(m, p)

	# The arc: a point round the survivor from where it is now, a little closer in each time; and
	# the moment to come in (at their side or back, or having circled long enough).
	func _arc(m: Monster, p: Player) -> void:
		var tp := m._target_pos(p)
		var to_me := m.global_position - tp
		to_me.y = 0.0
		var d := to_me.length()
		if d < 0.5:
			return
		var pf := -p.global_transform.basis.z
		pf.y = 0.0
		var front := pf.normalized().dot(to_me / d)       # 1 = dead ahead of the survivor, -1 = behind
		var long := m.age_t - float(m.mem.get("phase_t", 0.0)) > (2.0 if (m.horde or BrainUndead.frenzied(m)) else 5.0)
		var since := m.age_t - float(m.mem.get("phase_t", 0.0))
		if d < 3.2 or (front < 0.1 and d < 10.0 and since > 1.0) or long:
			m.mem["phase"] = "commit"
			m.mem["goal"] = Vector3.INF
		elif d > 26.0:
			m.mem["goal"] = Vector3.INF                    # too far off to circle yet: close the distance
		else:
			var ang := float(m.mem.side) * deg_to_rad(50.0 if d > 12.0 else 65.0)
			m.mem["goal"] = tp + (to_me / d).rotated(Vector3.UP, ang) * maxf(d * 0.8, 4.5)

	func hunt(m: Monster, delta: float) -> void:
		if not (m.target is Player):
			m.legacy_chase(delta)
			return
		var p := m.target as Player
		var gp := m.global_position
		var tp := m._target_pos(p)
		var fl := flat(gp, tp)
		var run := float(m.def.run)
		if m.mem.get("tk", false):
			_tackling(m, p, delta)
			return
		if not (m.sees_target or m.lost_t <= float(m.sense.grace)):
			m.behaviour = "to where it saw you"
			var kg := m.chase_goal()
			if flat(gp, kg) > 1.5:
				m.move_to(kg, run, delta)
			else:
				m.hold(delta)
			return
		if m.desperate:
			# the commit: a scream, then the tackle
			if m.special_cd <= 0.0 and m.sees_target and fl > 2.5 and fl < 16.0 and absf(tp.y - gp.y) < 2.0 and m.is_on_floor():
				m.special_cd = TACKLE_CD
				m.behaviour = "screaming"
				m.start_attack("tackle", TACKLE_WIND, -1.0, "roar")
				SFX.play_3d("runner_shriek", gp + Vector3.UP * 1.6, 4.0, 1.2, 70.0)
				return
		else:
			var phase := String(m.mem.get("phase", "flank"))
			if phase == "away":
				var to: Vector3 = m.mem.get("away_to", gp)
				if m.age_t < float(m.mem.get("away_t", 0.0)) and flat(gp, to) > 1.2:
					m.behaviour = "backing off"
					m.move_to(to, run, delta)
					return
				m.mem["phase"] = "flank"
				m.mem["phase_t"] = m.age_t
				m.mem["pick"] = true
				_arc(m, p)
			elif phase == "flank" and m.age_t < float(m.mem.get("cover_t", 0.0)) and fl > 7.0:
				var c: Vector3 = m.mem.get("cover_to", gp)
				if flat(gp, c) > 1.0:
					m.behaviour = "to cover"
					m.move_to(c, run, delta)
				else:
					m.behaviour = "behind cover"
					m.set_pose("crouch", 0.7)
					m.hold(delta, tp, 8.0)
				return
		if fl <= float(m.def.reach) and absf(tp.y - gp.y) < 2.5:
			m.hold(delta, tp, 12.0)
			if m.attack_cd <= 0.0:
				m.behaviour = "slashing"
				m.start_attack("melee", SLASH_WIND, float(m.def.rate) * (1.6 if m.desperate else 1.0))
				if m.lod == 0 and m.rng.randf() < 0.6:
					SFX.play_3d("zombie_attack", gp + Vector3.UP * 1.5, -4.0, m.rng.randf_range(1.2, 1.45), 40.0)
			return
		var goal: Vector3 = m.mem.get("goal", Vector3.INF)
		if m.desperate:
			m.behaviour = "closing"
			m.move_to(m.chase_goal(), run * 0.9, delta)
		elif goal == Vector3.INF or String(m.mem.get("phase", "flank")) == "commit":
			m.behaviour = "coming in"
			m.move_to(m.chase_goal(), BrainUndead.fspeed(m, run), delta)
		elif flat(gp, goal) < 0.9:
			# (on its mark before the next think moves it on: stand, do not push at nothing)
			m.behaviour = "circling"
			m.hold(delta, tp, 10.0)
		else:
			m.behaviour = "flanking left" if float(m.mem.side) > 0.0 else "flanking right"
			m.move_to(goal, BrainUndead.fspeed(m, run), delta)

	func strike(m: Monster, attack: String) -> bool:
		if attack == "tackle":
			var to := m.chase_goal() - m.global_position
			to.y = 0.0
			m.mem["tk"] = true
			m.mem["tk_dir"] = to.normalized() if to.length() > 0.1 else -m.global_transform.basis.z
			m.mem["tk_end"] = m.age_t + 1.5
			return true
		if attack == "melee" and m.target is Player and not m.desperate:
			# hit and run: whether the slash landed or not, it is away again (the old strike does the damage)
			var away := m.global_position - m.target.global_position
			away.y = 0.0
			away = (away.normalized() if away.length() > 0.1 else m.global_transform.basis.z).rotated(Vector3.UP, m.rng.randf_range(-0.7, 0.7))
			var quick: bool = m.horde or BrainUndead.frenzied(m)
			m.mem["phase"] = "away"
			m.mem["away_to"] = m.global_position + away * (AWAY * (0.5 if quick else 1.0))
			m.mem["away_t"] = m.age_t + (0.7 if quick else 1.7)
		return false

	func _tackling(m: Monster, p: Player, delta: float) -> void:
		var gp := m.global_position
		var to := m._target_pos(p) - gp
		var dy := absf(to.y)
		to.y = 0.0
		var fl := to.length()
		var dir: Vector3 = m.mem.get("tk_dir", -m.global_transform.basis.z)
		if fl > 2.5:
			var ang := dir.signed_angle_to(to / fl, Vector3.UP)
			dir = dir.rotated(Vector3.UP, clampf(ang, -TACKLE_STEER * delta, TACKLE_STEER * delta))
			m.mem["tk_dir"] = dir
		var spd := float(m.def.run) * TACKLE_SPEED
		var k := 1.0 - exp(-10.0 * delta)
		m.velocity.x = lerpf(m.velocity.x, dir.x * spd, k)
		m.velocity.z = lerpf(m.velocity.z, dir.z * spd, k)
		m._face(dir, delta * 12.0)
		m.set_pose("charge")
		m.behaviour = "TACKLE"
		if fl < 1.35 and dy < 2.0 and dir.dot(to) > 0.0:
			m.mem["tk"] = false
			var down := false
			if p.in_vehicle == null:
				GameData.take_damage(m.dmg * 1.1, m.display_name, gp, String(m.def.get("bite", "")))
				if p.held == null:
					down = p.daze(KNOCK_DOWN, {"slow": 0.12, "dip": 0.9})
				p.velocity += dir * (5.0 if down else 3.0) + Vector3.UP * 2.0
			m.mem["tk_hit"] = int(m.mem.get("tk_hit", 0)) + 1
			m.mem["tk_down"] = down
			SFX.play_3d("thunk", gp + Vector3.UP, 2.0, 0.8, 40.0)
			# it goes over with them and has to pick itself up: nothing follows the knock-down for free
			m.velocity.x *= 0.3
			m.velocity.z *= 0.3
			m.stagger = maxf(m.stagger, 1.0)
			m.play_pose("stumble", 1.0)
			m.attack_cd = maxf(m.attack_cd, 1.9)
			m.behaviour = "tumbling"
			return
		var passed := dir.dot(to) < 0.0 and fl > 2.0
		var walled := m.is_on_wall() and m.get_real_velocity().length() < spd * 0.3 and m.age_t > float(m.mem.get("tk_end", 0.0)) - 1.2
		if m.age_t > float(m.mem.get("tk_end", 0.0)) or passed or walled:
			# missed: on its face for a second (the opening)
			m.mem["tk"] = false
			m.mem["tk_miss"] = int(m.mem.get("tk_miss", 0)) + 1
			m.stagger = maxf(m.stagger, 1.1)
			m.play_pose("stumble", 1.1)
			m.attack_cd = maxf(m.attack_cd, 1.4)
			m.behaviour = "missed"

	func desperate(m: Monster) -> void:
		m.mem["phase"] = "commit"
		m.mem["goal"] = Vector3.INF
		m.special_cd = minf(m.special_cd, 0.35)

	# ---------------- searching ----------------
	func search(m: Monster, delta: float) -> void:
		m.behaviour = "casting about"
		m.set_pose("crouch", 0.5)
		mill(m, delta, 7.0, float(m.def.run) * 0.45)

# ==================================================================================================
# BRUTE: "the charge".
#   unaware     pounding on a wrecked steel door with both fists (heard from far off), or wandering
#   suspicious  the whole body comes round, nose up, sniffing; then it plods over
#   hunting     WALKS at the survivor with a forearm across its face: head shots from the front are
#               turned aside while it walks (mem.shield). With a clear line at 8-18 m it ROARS
#               (1.15 s, rooted, the brute_roar sound), drops its head and CHARGES: fast, straight,
#               barely steering. It throws the survivor flying, bowls other monsters aside,
#               bursts boards and glass, and if it meets a wall, a wreck or a car head on it is
#               STUNNED for 2.5 s, arm down, head lolling (head shots then do a quarter more).
#               Up close: a slow overhead smash that lands where the survivor WAS when it began
#   searching   mills about, sniffing
#   desperate   under 40% it is enraged: no more shielding, it comes at a run, the roar is
#               shorter, and between charges it tears something up and throws it
#   counter     put a wall or a car behind you, step aside, then the head while it reels
# mem keys: act (pound | wander), sus_t, shield, chg (charging), chg_dir, chg_end, chg_hit, stun_t,
#           skid_t, smash_at, prop, and counters the smoke test reads: blocked, stuns, rams
# ==================================================================================================
class Brute extends MonsterBrain:
	const ROAR := 1.15
	const CHARGE_SPEED := 11.0
	const CHARGE_MAX := 2.3        # seconds: about 23 m
	const CHARGE_STEER := 0.3      # rad/s
	const STUN := 2.5
	const BLOCK := 0.15            # how much of a frontal head shot gets past the forearm
	const SMASH_WIND := 0.95
	const SMASH_R := 1.7           # the blow lands within this of where it was aimed

	static var _prop_mats: Array = []

	func senses(_m: Monster) -> Dictionary:
		return {"sharp": 0.8, "grace": 1.5, "search": 8.0, "desperate": 0.4}

	func setup(m: Monster) -> void:
		var o := m._opts
		var act := String(o.get("idle", ""))
		if act == "":
			act = "wander"
			# (not the named ones, the risen, or those shut in a room: the door it pounds needs open ground)
			if not (m.horde or o.get("rush", false) or o.has("goto") or o.get("siege", false) or m.dormant or o.has("name") or not m.revenant.is_empty() or m.leash < 15.0) and m.rng.randf() < 0.55:
				act = "pound"
		m.mem["act"] = act

	# ---------------- unaware ----------------
	func idle(m: Monster, delta: float) -> void:
		if String(m.mem.get("act", "wander")) == "pound":
			m.behaviour = "pounding"
			var at := _prop(m)
			m.set_pose("pound")
			m.sense_mul = 0.6
			m.hold(delta, at, 3.0)
			if every(m, "_pound", 0.6) and m.lod == 0:
				SFX.play_3d("thunk", at + Vector3.UP * 1.4, 2.0, m.rng.randf_range(0.5, 0.62), 75.0)
				if m.rng.randf() < 0.35:
					SFX.play_3d("hit_metal", at + Vector3.UP * 1.4, -8.0, m.rng.randf_range(0.35, 0.45), 60.0)
		else:
			m.behaviour = "plodding"
			m.wander_step(delta)

	# ---------------- suspicious ----------------
	func noticed(m: Monster) -> void:
		m.mem["sus_t"] = m.age_t + 1.5
		m.sense_mul = 1.0
		_voice(m, "zombie_groan", 0.0, 0.55)

	func suspicious(m: Monster, delta: float) -> void:
		var ip := m.investigate_pos
		if m.age_t < float(m.mem.get("sus_t", 0.0)):
			m.behaviour = "sniffing"
			m.set_pose("sniff")
			m.hold(delta, ip, 2.2)
			return
		if ip != Vector3.INF and flat(m.global_position, ip) > 2.0:
			m.behaviour = "plodding over"
			m.set_pose("sniff", 0.5)
			m.move_to(ip, float(m.def.walk) * 1.5, delta)
		else:
			m.behaviour = "sniffing about"
			m.set_pose("sniff")
			m.hold(delta)
			m.rotation.y += delta * 0.5

	func ally_called(m: Monster, c: Dictionary) -> void:
		if String(c.kind) == "scream":
			BrainUndead.take_scream(m, c)
			return
		super.ally_called(m, c)

	func calmed(m: Monster) -> void:
		m.mem["shield"] = false
		m.mem["chg"] = false

	# ---------------- hunting ----------------
	func spotted(m: Monster) -> void:
		m.sense_mul = 1.0
		_voice(m, "zombie_attack", 2.0, 0.6)
		m.special_cd = maxf(m.special_cd, 1.2)       # a beat of walking before the first roar
		if not m.horde and m.target is Player and every(m, "_call_cd", 8.0):
			m.call_allies("found", 20.0, m.known_pos)

	func hunt(m: Monster, delta: float) -> void:
		var gp := m.global_position
		m.mem["shield"] = false
		if m.age_t < float(m.mem.get("stun_t", 0.0)):
			m.behaviour = "STUNNED"
			m.set_pose("stunned")
			m.hold(delta)
			return
		if m.mem.get("chg", false):
			_charging(m, delta)
			return
		if m.age_t < float(m.mem.get("skid_t", 0.0)):
			m.behaviour = "pulling up"
			m.hold(delta, m.chase_goal(), 3.0)
			return
		var enraged := m.desperate
		var goal := m.chase_goal()
		if not (m.sees_target or m.lost_t <= float(m.sense.grace)):
			m.behaviour = "to where it saw you"
			if flat(gp, goal) > 1.8:
				m.move_to(goal, float(m.def.run) * 0.8, delta)
			else:
				m.hold(delta)
			return
		var tp := m._target_pos(m.target)
		var fl := flat(gp, tp)
		var dy := absf(tp.y - gp.y)
		if m.sees_target and m.special_cd <= 0.0 and fl >= 8.0 and fl <= 18.0 and dy < 2.0 and m.is_on_floor():
			# the roar, then the charge
			var quick: bool = enraged or BrainUndead.frenzied(m)
			m.special_cd = 7.0 if enraged else 10.0
			m.behaviour = "ROARING"
			m.start_attack("roar", ROAR * (0.6 if quick else 1.0), -1.0, "roar")
			SFX.play_3d("brute_roar", gp + Vector3.UP * 2.2, 6.0, 1.15 if quick else 1.0, 110.0)
			m._bark_ex(["RRRAAAAAGH!", "GRRRAAAHHH!", "HRRRAAAAA!"], Color(1.0, 0.4, 0.25), "zombie_attack", 0.5)
			var p0 := m.target as Player
			if p0 != null and fl < 20.0:
				p0.trauma = minf(1.0, p0.trauma + 0.2)
			return
		if enraged and m.sees_target and m.special_cd2 <= 0.0 and fl > 7.0 and fl < 30.0:
			m.special_cd2 = 5.0
			m.behaviour = "tearing something up"
			m.start_attack("hurl", 0.9, -1.0, "panic")
			_voice(m, "zombie_attack", 2.0, 0.5)
			return
		if fl <= float(m.def.reach) and dy < 2.5 * float(m.def.scale):
			m.hold(delta, tp, 6.0)
			if m.attack_cd <= 0.0:
				m.behaviour = "smashing"
				m.mem["smash_at"] = tp
				m.start_attack("slam", SMASH_WIND, float(m.def.rate) + 0.5)
				_voice(m, "zombie_attack", 0.0, 0.55)
			return
		if enraged:
			m.behaviour = "raging at you"
			m.move_to(goal, float(m.def.run), delta)
		else:
			m.behaviour = "walking you down"
			m.mem["shield"] = true
			m.set_pose("forearm")
			m.move_to(goal, BrainUndead.fspeed(m, float(m.def.walk) * 2.3), delta)

	# The forearm: a head shot from the front while it walks is mostly turned aside. Reeling
	# against a wall the head is wide open and takes a quarter more.
	func absorb(m: Monster, info: Dictionary, amount: float, head: bool) -> float:
		if not head or info.get("melee", false) or info.get("explosive", false):
			return amount
		if m.age_t < float(m.mem.get("stun_t", 0.0)):
			return amount * 1.25
		if not m.mem.get("shield", false):
			return amount
		var dir: Vector3 = info.get("dir", Vector3.ZERO)
		dir.y = 0.0
		if dir.length() < 0.1 or dir.normalized().dot(-m.global_transform.basis.z) > -0.35:
			return amount                       # from the side or behind: nothing in the way
		m.mem["blocked"] = int(m.mem.get("blocked", 0)) + 1
		if every(m, "_blk_s", 0.12):
			var pos: Vector3 = info.get("pos", m.aim_point(true))
			Combat.impact(pos, -dir.normalized(), "dirt")
			SFX.play_3d("thunk", pos, -2.0, 1.4, 35.0)
		return amount * BLOCK

	func strike(m: Monster, attack: String) -> bool:
		match attack:
			"roar":
				var to := m.chase_goal() - m.global_position
				to.y = 0.0
				m.mem["chg"] = true
				m.mem["chg_dir"] = to.normalized() if to.length() > 0.1 else -m.global_transform.basis.z
				m.mem["chg_end"] = m.age_t + CHARGE_MAX
				m.mem["chg_t0"] = m.age_t
				m.mem["chg_hit"] = {}
				m.mem["chg_stall"] = 0.0
				return true
			"slam":
				_smash(m)
				return true
			"hurl":
				if m.target != null and is_instance_valid(m.target):
					var s := float(m.def.scale)
					var from := m.global_position + Vector3(0, 2.2 * s, 0) - m.global_transform.basis.z * 0.6
					var tp := m._target_pos(m.target) + Vector3(0, 1.0, 0)
					var flight := clampf(from.distance_to(tp) / 20.0, 0.55, 1.4)
					var v := (tp - from) / flight
					v.y += 0.5 * 14.0 * flight
					var pr := Projectile.new()
					pr.setup("rock", from, v, {"dmg": m.dmg * 0.6})
					pr.owner_node = m
					m.get_parent().add_child(pr)
					SFX.play_3d("brute_roar", from, -2.0, 1.35, 70.0)
				return true
		return false

	func _smash(m: Monster) -> void:
		var at: Vector3 = m.mem.get("smash_at", m.global_position - m.global_transform.basis.z * 1.8)
		SFX.play_3d("slam", at, 2.0, 1.1, 70.0)
		Combat.impact(at + Vector3.UP * 0.1, Vector3.UP, "dirt")
		var p := m.target as Player
		if p != null and is_instance_valid(p) and not p.dead:
			var d := flat(p.global_position, at)
			p.trauma = minf(1.0, p.trauma + clampf(1.0 - m.global_position.distance_to(p.global_position) / 14.0, 0.0, 1.0) * 0.5)
			if d <= SMASH_R and flat(p.global_position, m.global_position) <= float(m.def.reach) + 1.0:
				var push := p.global_position - m.global_position
				push.y = 0.0
				if p.in_vehicle != null:
					p.in_vehicle.call("take_hit", {"dmg": m.dmg * 1.25, "pos": m.global_position, "dir": push.normalized()})
					GameData.take_damage(m.dmg * 0.3, m.display_name, m.global_position)
				else:
					GameData.take_damage(m.dmg * 1.25, m.display_name, m.global_position, String(m.def.get("bite", "")))
					p.velocity += push.normalized() * float(m.def.get("knock", 9.0)) + Vector3.UP * 3.0
		elif m.target is Monster:
			var o := m.target as Monster
			if not o.dead and flat(o.global_position, at) <= SMASH_R + 0.6:
				o.take_hit({"dmg": m.dmg * 1.25, "pos": o.aim_point(false), "dir": (o.global_position - m.global_position).normalized(), "source": "monster", "attacker": m, "head_mul": 1.0, "melee": true})

	func _charging(m: Monster, delta: float) -> void:
		var gp := m.global_position
		var dir: Vector3 = m.mem.get("chg_dir", -m.global_transform.basis.z)
		var to := Vector3.ZERO
		var fl := 999.0
		var has_t := m.target != null and is_instance_valid(m.target)
		if has_t:
			to = m._target_pos(m.target) - gp
		var dy := absf(to.y)
		to.y = 0.0
		if has_t:
			fl = to.length()
			if fl > 5.0 and m.sees_target:
				# it can lean into the line a little, no more
				var ang := dir.signed_angle_to(to / fl, Vector3.UP)
				dir = dir.rotated(Vector3.UP, clampf(ang, -CHARGE_STEER * delta, CHARGE_STEER * delta))
				m.mem["chg_dir"] = dir
		var k := 1.0 - exp(-7.0 * delta)
		m.velocity.x = lerpf(m.velocity.x, dir.x * CHARGE_SPEED, k)
		m.velocity.z = lerpf(m.velocity.z, dir.z * CHARGE_SPEED, k)
		m._face(dir, delta * 10.0)
		m.set_pose("charge")
		m.behaviour = "CHARGING"
		if every(m, "_chg_step", 0.24) and m.lod == 0:
			SFX.play_3d("thunk", gp, 0.0, 0.5, 60.0)
			var pl := player(m)
			if pl != null and gp.distance_to(pl.global_position) < 14.0:
				pl.trauma = minf(1.0, pl.trauma + 0.1)
		# whatever it ran into on the last step
		var hitd: Dictionary = m.mem.get("chg_hit", {})
		var wall: Object = null
		var wall_n := Vector3.ZERO
		var wall_at := gp
		for i in m.get_slide_collision_count():
			var c := m.get_slide_collision(i)
			var n := c.get_normal()
			if n.y > 0.6:
				continue
			var col := c.get_collider()
			if col is Monster:
				var o := col as Monster
				if o.dead or hitd.has(o.get_instance_id()):
					continue
				hitd[o.get_instance_id()] = true
				var side := Vector3(-dir.z, 0, dir.x)
				if side.dot(o.global_position - gp) < 0.0:
					side = -side
				var mine: bool = o == m.target
				o.knockback(dir + side * 0.8, 11.0)
				o.take_hit({"dmg": m.dmg * (1.4 if mine else 0.5), "pos": o.aim_point(false), "dir": dir, "source": "monster", "attacker": m if mine else null, "head_mul": 1.0, "melee": true})
				m.mem["rams"] = int(m.mem.get("rams", 0)) + 1
				if mine:
					_pull_up(m, 0.8)
					return
			elif col is Player:
				continue
			elif col is Breakable:
				(col as Breakable).shatter(dir)
			elif n.dot(dir) < -0.5:
				wall = col
				wall_n = n
				wall_at = c.get_position()
		if wall != null:
			# a kerb or a low crate is not a wall: blocked at the shins but clear at the chest, it goes over
			var chest := gp + Vector3.UP * 1.15 * float(m.def.scale)
			var rq := PhysicsRayQueryParameters3D.create(chest, chest + dir * 1.7, 1 | 2 | 32)
			if m.get_world_3d().direct_space_state.intersect_ray(rq).is_empty():
				if m.is_on_floor():
					m.velocity.y = 6.0
			else:
				_stun(m, dir, wall, wall_n, wall_at)
				return
		# the survivor
		if m.target is Player and fl < 1.55 and dy < 2.2 and dir.dot(to) > 0.0:
			var p := m.target as Player
			m.mem["rams"] = int(m.mem.get("rams", 0)) + 1
			if p.in_vehicle != null:
				p.in_vehicle.call("take_hit", {"dmg": m.dmg * 1.5, "pos": gp, "dir": dir})
				GameData.take_damage(m.dmg * 0.25, m.display_name, gp)
				_stun(m, dir, p.in_vehicle, -dir, gp + dir)
				return
			GameData.take_damage(m.dmg * 1.3, m.display_name, gp)
			# thrown flying, and a moment on their back where they land
			p.velocity += dir * 17.0 + Vector3.UP * 8.0
			p.trauma = minf(1.0, p.trauma + 0.6)
			p.daze(0.7, {"slow": 0.35, "dip": 0.6})
			SFX.play_3d("slam", gp + Vector3.UP, 2.0, 1.2, 60.0)
			_pull_up(m, 0.9)
			return
		# stalled against something the slide did not report head on (a corner, a kerb)
		var real := m.get_real_velocity()
		real.y = 0.0
		var stall := float(m.mem.get("chg_stall", 0.0))
		stall = stall + delta if (real.length() < CHARGE_SPEED * 0.25 and m.age_t > float(m.mem.get("chg_t0", 0.0)) + 0.35) else 0.0
		m.mem["chg_stall"] = stall
		if stall > 0.15:
			_stun(m, dir, null, -dir, gp + dir * 0.6 + Vector3.UP)
			return
		if has_t and dir.dot(to) < 0.0 and fl > 3.0:
			# gone past: it cannot stop on the spot, it thunders on for half a second more
			m.mem["chg_end"] = minf(float(m.mem.get("chg_end", 0.0)), m.age_t + 0.5)
		if m.age_t > float(m.mem.get("chg_end", 0.0)):
			_pull_up(m, 0.7)

	func _pull_up(m: Monster, secs: float) -> void:
		m.mem["chg"] = false
		m.mem["skid_t"] = m.age_t + secs
		m.attack_cd = maxf(m.attack_cd, secs + 0.4)
		m.velocity.x *= 0.5
		m.velocity.z *= 0.5

	func _stun(m: Monster, dir: Vector3, what: Object, n: Vector3, at: Vector3) -> void:
		m.mem["chg"] = false
		m.mem["stun_t"] = m.age_t + STUN
		m.mem["stuns"] = int(m.mem.get("stuns", 0)) + 1
		m.velocity.x = -dir.x * 2.0
		m.velocity.z = -dir.z * 2.0
		m.attack_cd = maxf(m.attack_cd, STUN + 0.5)
		m.special_cd = maxf(m.special_cd, STUN + 3.0)
		m.behaviour = "STUNNED"
		m.set_pose("stunned")
		SFX.play_3d("crash", at, 4.0, 0.7, 90.0)
		SFX.play_3d("slam", at, 2.0, 1.0, 80.0)
		Combat.impact(at, n if n.length() > 0.1 else -dir, "concrete")
		if what is Node and (what as Node).is_in_group("vehicle") and what.has_method("take_hit"):
			what.call("take_hit", {"dmg": m.dmg * 1.5, "pos": at, "dir": dir})
		var pl := player(m)
		if pl != null:
			pl.trauma = minf(1.0, pl.trauma + clampf(1.0 - m.global_position.distance_to(pl.global_position) / 20.0, 0.0, 1.0) * 0.6)

	# ---------------- searching ----------------
	func search(m: Monster, delta: float) -> void:
		m.behaviour = "sniffing about"
		m.set_pose("sniff", 0.6)
		mill(m, delta, 5.0, float(m.def.walk) * 1.4)

	# ---------------- desperate: enraged ----------------
	func desperate(m: Monster) -> void:
		m.mem["shield"] = false
		m.special_cd = minf(m.special_cd, 1.5)
		m.special_cd2 = minf(m.special_cd2, 2.5)
		SFX.play_3d("brute_roar", m.global_position + Vector3.UP * 2.2, 4.0, 1.25, 100.0)
		m.play_pose("roar", 0.8)

	func died(m: Monster) -> void:
		BrainUndead.leave_prop(m, "prop")

	func _voice(m: Monster, snd: String, vol: float, pitch: float) -> void:
		if m.lod == 0:
			SFX.play_3d(snd, m.global_position + Vector3.UP * 2.0, vol, pitch, 60.0)

	# What it pounds on: a buckled steel door propped in the dirt a step in front of it (parked in
	# the world, so it stays put when the brute walks off).
	func _prop(m: Monster) -> Vector3:
		var c = m.mem.get("prop", null)
		if c != null and is_instance_valid(c):
			return (c as Node3D).global_position
		if _prop_mats.is_empty():
			_prop_mats = [MonsterBodies.m(Color(0.3, 0.2, 0.14), 0.75, 0.0, 0.5), MonsterBodies.m(Color(0.16, 0.15, 0.14), 0.9)]
		var root := Node3D.new()
		root.top_level = true
		var door := MeshInstance3D.new()
		var dm := BoxMesh.new()
		dm.size = Vector3(1.25, 2.3, 0.09)
		door.mesh = dm
		door.material_override = _prop_mats[0]
		door.position = Vector3(0, 1.1, 0)
		door.rotation = Vector3(0.14, 0, 0.05)
		root.add_child(door)
		for sx: float in [-0.72, 0.72]:
			var post := MeshInstance3D.new()
			var pm := BoxMesh.new()
			pm.size = Vector3(0.16, 2.5, 0.2)
			post.mesh = pm
			post.material_override = _prop_mats[1]
			post.position = Vector3(sx, 1.2, 0.12)
			root.add_child(post)
		m.add_child(root)
		var fwd := -m.global_transform.basis.z
		root.global_position = m.global_position + fwd * 1.25 * float(m.def.scale)
		root.rotation.y = m.rotation.y
		m.mem["prop"] = root
		return root.global_position

# ==================================================================================================
# SCREAMER: "the call". It never attacks.
#   unaware     stands watch, head tilted back, turning slowly (or wanders)
#   suspicious  its arm comes up and POINTS at the place, with a rattle in its throat; it stays
#               where it is and watches
#   hunting     points, leans back and INHALES for 1.5 s (rooted: kill it, or get out of its sight
#               and the scream dies in its throat), then SCREAMS for 1.6 s: a long-radius noise
#               that wakes the dormant and draws everything in earshot, more runners from the
#               Director (at most every 30 s), and a call that makes every undead within 45 m
#               faster and braver for 10 s. Then it keeps 14-22 m off, backing away with its eyes
#               on the survivor, and screams again every 12 s
#   searching   stands and turns, looking
#   desperate   cornered (inside 4.5 m) or under 30%: a point-blank SHRIEK after a half-second
#               gasp: anyone within 7 m reels (slowed, vision swimming, sights dropped) for 1.6 s,
#               and it bolts
#   counter     kill it first (85 health), or break its line of sight during the inhale
# mem keys: act (watch | wander), sus_t, scream_t (screaming until), back_to, bolt_t, bolt_to, and
#           counters the smoke test reads: screams, choked, shrieks
# ==================================================================================================
class Screamer extends MonsterBrain:
	const INHALE := 1.5
	const SCREAM := 1.6
	const EVERY := 12.0
	const CALL_R := 45.0
	const SHRIEK_R := 7.0
	const DAZE := 1.6
	const NEAR := 14.0
	const FAR := 22.0

	func senses(_m: Monster) -> Dictionary:
		return {"sharp": 1.2, "grace": 2.0, "search": 10.0, "desperate": 0.3}

	func setup(m: Monster) -> void:
		var o := m._opts
		var act := String(o.get("idle", ""))
		if act == "":
			act = "wander" if (m.horde or o.get("rush", false) or o.has("goto") or o.get("siege", false) or m.rng.randf() < 0.3) else "watch"
		m.mem["act"] = act

	func idle(m: Monster, delta: float) -> void:
		if String(m.mem.get("act", "watch")) == "watch":
			m.behaviour = "watching"
			m.set_pose("howl", 0.3)
			m.hold(delta)
			m.rotation.y += sin(m.age_t * 0.31 + float(m.get_instance_id() % 13)) * 0.35 * delta
		else:
			m.behaviour = "drifting"
			m.wander_step(delta)

	func noticed(m: Monster) -> void:
		m.mem["sus_t"] = m.age_t + 3.0
		if m.lod == 0:
			SFX.play_3d("gaunt_click", m.global_position + Vector3.UP * 1.6, -2.0, 0.7, 45.0)
			SFX.play_3d("zombie_groan", m.global_position + Vector3.UP * 1.6, -6.0, 1.7, 40.0)

	func suspicious(m: Monster, delta: float) -> void:
		var ip := m.investigate_pos
		if m.age_t < float(m.mem.get("sus_t", 0.0)) or ip == Vector3.INF or flat(m.global_position, ip) < 12.0:
			m.behaviour = "pointing"
			m.set_pose("point")
			m.hold(delta, ip, 5.0)
			return
		m.behaviour = "going for a look"
		m.move_to(ip, float(m.def.walk) * 1.5, delta)

	func ally_called(m: Monster, c: Dictionary) -> void:
		if String(c.kind) == "scream":
			m.mem["frenzy_t"] = m.age_t + BrainUndead.FRENZY_SECS
			return
		super.ally_called(m, c)

	func spotted(m: Monster) -> void:
		m.special_cd = minf(m.special_cd, 0.4)

	func think(m: Monster, _dt: float) -> void:
		# where to back off to: straight away from the survivor, or round to one side if that way is shut
		if m.state != "chase" or m.lod > 0 or m.target == null or not is_instance_valid(m.target):
			return
		var gp := m.global_position
		var away := gp - m._target_pos(m.target)
		away.y = 0.0
		if away.length() < 0.1 or away.length() > NEAR:
			return
		away = away.normalized()
		var best := gp + away * 8.0
		for a: float in [0.0, 0.9, -0.9, 1.7, -1.7]:
			var q := gp + away.rotated(Vector3.UP, a) * 8.0
			var ray := PhysicsRayQueryParameters3D.create(gp + Vector3.UP * 0.9, q + Vector3.UP * 0.9, 1 | 2)
			if m.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
				best = q
				break
		m.mem["back_to"] = best

	func hunt(m: Monster, delta: float) -> void:
		var gp := m.global_position
		if m.age_t < float(m.mem.get("scream_t", 0.0)):
			m.behaviour = "SCREAMING"
			m.set_pose("howl")
			m.hold(delta, m.chase_goal(), 4.0)
			return
		m.clear_pose("howl")
		if m.age_t < float(m.mem.get("bolt_t", 0.0)):
			m.behaviour = "bolting"
			var bt: Vector3 = m.mem.get("bolt_to", gp)
			if flat(gp, bt) > 1.5:
				m.move_to(bt, float(m.def.run) * 1.15, delta)
			else:
				m.hold(delta)
			return
		var tp := m._target_pos(m.target)
		var fl := flat(gp, tp)
		var seen: bool = m.sees_target
		# cornered, or hurt badly: the shriek
		if seen and m.special_cd2 <= 0.0 and fl < (SHRIEK_R - 0.5 if m.desperate else 4.5):
			m.special_cd2 = 9.0
			m.behaviour = "gasping"
			m.start_attack("shriek", 0.55, -1.0, "inhale")
			if m.lod == 0:
				SFX.play_3d("zombie_groan", gp + Vector3.UP * 1.6, 0.0, 2.0, 40.0)
			return
		if seen and m.special_cd <= 0.0 and fl < 45.0:
			m.special_cd = EVERY
			m.behaviour = "INHALING"
			m.start_attack("call", INHALE, -1.0, "inhale")
			m.play_pose("point", INHALE)
			if m.lod == 0:
				SFX.play_3d("gaunt_click", gp + Vector3.UP * 1.6, 0.0, 0.6, 50.0)
				SFX.play_3d("zombie_groan", gp + Vector3.UP * 1.6, -2.0, 1.8, 50.0)
			return
		if not seen and m.lost_t > float(m.sense.grace):
			m.behaviour = "looking for you"
			var kg := m.chase_goal()
			if flat(gp, kg) > 10.0:
				m.move_to(kg, float(m.def.run) * 0.7, delta)
			else:
				m.hold(delta, kg, 3.0)
			return
		if fl < NEAR:
			m.behaviour = "backing off"
			var bk: Vector3 = m.mem.get("back_to", Vector3.INF)
			if bk != Vector3.INF and flat(gp, bk) > 1.0:
				m.move_to(bk, float(m.def.run), delta)
			else:
				m.hold(delta, tp, 6.0)
		elif fl > FAR + 4.0:
			m.behaviour = "keeping you in sight"
			m.move_to(m.chase_goal(), float(m.def.run) * 0.7, delta)
		else:
			m.behaviour = "watching you"
			m.set_pose("point", 0.7)
			m.hold(delta, tp, 6.0)

	func strike(m: Monster, attack: String) -> bool:
		var gp := m.global_position
		match attack:
			"call":
				if not m.sees_target and m.lost_t > 0.25:
					# they got out of its sight: the scream dies in its throat
					m.mem["choked"] = int(m.mem.get("choked", 0)) + 1
					m.special_cd = 3.0
					m.behaviour = "lost you"
					if m.lod == 0:
						SFX.play_3d("cough", gp + Vector3.UP * 1.6, 0.0, 0.7, 30.0)
					return true
				m.mem["screams"] = int(m.mem.get("screams", 0)) + 1
				m.mem["scream_t"] = m.age_t + SCREAM
				m.behaviour = "SCREAMING"
				m.start_attack("scream", SCREAM, -1.0)      # rooted, in the old scream pose, for as long as it lasts
				SFX.play_3d("scream", gp + Vector3.UP * 1.7, 6.0, m.rng.randf_range(0.95, 1.05), 140.0)
				m._bark_ex(["SKREEEEEEEEE!", "EEEEEEEEEEEE!", "KREEEEAAAAAH!"], Color(0.95, 0.9, 0.55), "runner_shriek", 0.8)
				Hearing.emit_noise(gp, 55.0, "scream", false)
				m.call_allies("scream", CALL_R, m.known_pos if m.known_pos != Vector3.INF else gp)
				if every(m, "_dir_cd", 30.0):
					var dn := m.get_tree().get_first_node_in_group("director")
					if dn != null:
						dn.call("screamer_called", gp)
				var pl := m.target as Player
				if pl != null and gp.distance_to(pl.global_position) < 30.0:
					pl.trauma = minf(1.0, pl.trauma + 0.25)
				return true
			"scream":
				return true
			"shriek":
				m.mem["shrieks"] = int(m.mem.get("shrieks", 0)) + 1
				SFX.play_3d("scream", gp + Vector3.UP * 1.7, 8.0, 1.5, 90.0)
				m.play_pose("howl", 0.5)
				var p := m.target as Player
				var away := Vector3.ZERO
				if m.target != null and is_instance_valid(m.target):
					away = gp - m._target_pos(m.target)
				away.y = 0.0
				away = away.normalized() if away.length() > 0.1 else m.global_transform.basis.z
				if p != null and not p.dead and gp.distance_to(p.global_position) < SHRIEK_R and m.los_to(p):
					m.mem["dazed"] = p.daze(DAZE, {"slow": 0.55, "blur": 1.0})
					p.trauma = minf(1.0, p.trauma + 0.5)
				var bk: Vector3 = m.mem.get("back_to", Vector3.INF)
				if bk != Vector3.INF:
					away = (away + (bk - gp).normalized()).normalized() if (bk - gp).length() > 0.5 else away
				m.mem["bolt_to"] = gp + away * 24.0
				m.mem["bolt_t"] = m.age_t + 4.5
				m.special_cd = maxf(m.special_cd, 5.0)
				return true
		return false

	func search(m: Monster, delta: float) -> void:
		m.behaviour = "looking for you"
		m.hold(delta)
		m.rotation.y += delta * 0.9

	func desperate(m: Monster) -> void:
		m.special_cd2 = minf(m.special_cd2, 0.2)
		if m.target != null and is_instance_valid(m.target) and flat(m.global_position, m._target_pos(m.target)) >= SHRIEK_R - 0.5:
			# too far off to shriek in anyone's face: it just runs
			var away := m.global_position - m._target_pos(m.target)
			away.y = 0.0
			m.mem["bolt_to"] = m.global_position + away.normalized() * 22.0
			m.mem["bolt_t"] = m.age_t + 3.5

# ==================================================================================================
# BLOATER: "the cloud".
#   unaware     sat slumped on the ground, wheezing (or wandering)
#   suspicious  a gurgle, and it heaves itself up (1.8 s); then waddles over
#   hunting     waddles to 6-10 m and VOMITS (0.9 s doubled over, then a slow lobbed glob): where
#               it lands a gas cloud sits for 9 s. The gas is zone denial: it does not hurt the
#               dead. Shot in the belly it leaks: a small cloud where it stands and a trail behind
#               it for six seconds
#   searching   wheezes about
#   desperate   under 35% it stops lobbing and waddles straight in to BURST (0.9 s of swelling:
#               back off): a bigger cloud than its death leaves, and the blast
#   fire        anything burning sets the gas in it off: it DETONATES (an explosion that hurts
#               everything round it, the dead included) and leaves no cloud
#   counter     kill it at range, burn it in the middle of its friends, never fight in its gas
# mem keys: act (slump | wander), rise_t, leak_t, and counters the smoke test reads: vomits, leaks,
#           burst, boom
# ==================================================================================================
class Bloater extends MonsterBrain:
	const VOMIT_WIND := 0.9
	const VOMIT_CD := 4.5
	const VOMIT_MIN := 3.5
	const NEAR := 6.0
	const FAR := 10.0
	const POOL_R := 3.2
	const POOL_SECS := 9.0
	const BURST_R := 6.0
	const BURST_WIND := 0.9

	func senses(_m: Monster) -> Dictionary:
		return {"sharp": 0.7, "grace": 1.5, "search": 8.0, "desperate": 0.35}

	func setup(m: Monster) -> void:
		var o := m._opts
		var act := String(o.get("idle", ""))
		if act == "":
			act = "wander" if (m.horde or o.get("rush", false) or o.has("goto") or o.get("siege", false) or m.dormant or m.rng.randf() < 0.3) else "slump"
		m.mem["act"] = act

	func idle(m: Monster, delta: float) -> void:
		if String(m.mem.get("act", "wander")) == "slump":
			m.behaviour = "slumped"
			m.set_pose("slump")
			m.sense_mul = 0.6
			m.mute = true
			m.hold(delta)
			if every(m, "_wheeze", m.rng.randf_range(2.6, 4.6)) and m.lod == 0:
				SFX.play_3d("zombie_groan", m.global_position + Vector3.UP * 0.8, -8.0, m.rng.randf_range(0.42, 0.5), 22.0)
		else:
			m.behaviour = "waddling"
			m.wander_step(delta)

	func noticed(m: Monster) -> void:
		if m.lod == 0:
			SFX.play_3d("vomit", m.global_position + Vector3.UP, -4.0, 0.55, 35.0)

	func suspicious(m: Monster, delta: float) -> void:
		if _getting_up(m, delta):
			return
		var ip := m.investigate_pos
		if ip != Vector3.INF and flat(m.global_position, ip) > 2.0:
			m.behaviour = "waddling over"
			m.move_to(ip, float(m.def.walk) * 1.4, delta)
		else:
			m.behaviour = "wheezing"
			m.hold(delta)
			m.rotation.y += delta * 0.4

	func ally_called(m: Monster, c: Dictionary) -> void:
		if String(c.kind) == "scream":
			BrainUndead.take_scream(m, c)
			return
		super.ally_called(m, c)

	func calmed(m: Monster) -> void:
		m.sense_mul = 1.0

	func spotted(m: Monster) -> void:
		if m.lod == 0:
			SFX.play_3d("zombie_attack", m.global_position + Vector3.UP * 1.4, 0.0, 0.6, 45.0)

	func think(m: Monster, _dt: float) -> void:
		if on_fire(m):
			_detonate(m)
			return
		# a holed belly leaves a trail
		if m.age_t < float(m.mem.get("leak_t", 0.0)) and m.lod == 0 and every(m, "_trail", 1.4):
			Combat.gas_cloud(m.global_position + Vector3.UP * 0.4, 1.5, 4.5)

	func hunt(m: Monster, delta: float) -> void:
		if _getting_up(m, delta):
			return
		var gp := m.global_position
		var goal := m.chase_goal()
		var run := BrainUndead.fspeed(m, float(m.def.run))
		if not (m.sees_target or m.lost_t <= float(m.sense.grace)):
			m.behaviour = "to where it saw you"
			if flat(gp, goal) > 1.8:
				m.move_to(goal, run, delta)
			else:
				m.hold(delta)
			return
		var tp := m._target_pos(m.target)
		var fl := flat(gp, tp)
		if m.desperate:
			if fl < 2.6:
				m.behaviour = "SWELLING"
				m.start_attack("pop", BURST_WIND, -1.0)
				SFX.play_3d("zombie_groan", gp + Vector3.UP, 2.0, 0.6, 40.0)
				return
			m.behaviour = "coming to burst"
			m.move_to(goal, run * 1.2, delta)
			return
		if m.sees_target and m.attack_cd <= 0.0 and fl >= VOMIT_MIN and fl <= FAR + 1.0 and absf(tp.y - gp.y) < 4.0:
			m.behaviour = "HEAVING"
			m.start_attack("vomit", VOMIT_WIND, VOMIT_CD, "vomit")
			SFX.play_3d("vomit", gp + Vector3.UP * 1.4, 2.0, 0.7, 45.0)
			return
		if fl <= float(m.def.reach) and absf(tp.y - gp.y) < 2.5:
			# someone walked right up to it: a slow shove with both hands
			m.hold(delta, tp, 5.0)
			if m.attack_cd <= 0.0:
				m.behaviour = "shoving"
				m.start_attack("melee", 0.5, float(m.def.rate))
			return
		if fl > FAR - 1.0:
			m.behaviour = "waddling closer"
			m.move_to(goal, run, delta)
		else:
			m.behaviour = "wheezing at you"
			m.hold(delta, tp, 4.0)

	func strike(m: Monster, attack: String) -> bool:
		match attack:
			"vomit":
				if m.target == null or not is_instance_valid(m.target):
					return true
				var s := float(m.def.scale)
				var from := m.global_position + Vector3(0, 1.45 * s, 0) - m.global_transform.basis.z * 0.5
				var tp := m._target_pos(m.target) + Vector3(0, 0.1, 0)
				var flight := clampf(from.distance_to(tp) / 9.0, 0.75, 1.3)
				var v := (tp - from) / flight
				v.y += 0.5 * BrainUndead.Glob.GRAV * flight
				var g := BrainUndead.Glob.new()
				g.vel = v
				g.dmg = m.dmg * 0.8
				g.from = m
				g.position = from
				m.get_parent().add_child(g)
				m.mem["vomits"] = int(m.mem.get("vomits", 0)) + 1
				SFX.play_3d("splash", from, -2.0, 0.6, 40.0)
				return true
			"pop":
				_burst(m)
				return true
		return false

	func hurt(m: Monster, info: Dictionary, _amount: float, part: String) -> void:
		if m.dead or part != "body" or info.get("melee", false) or info.get("explosive", false):
			return
		var pos: Vector3 = info.get("pos", Vector3.INF)
		if pos == Vector3.INF:
			return
		var h := (pos.y - m.global_position.y) / (1.82 * float(m.def.scale))
		if h > 0.42 and h < 0.78 and every(m, "_leak_cd", 1.2):
			# the belly: it leaks
			m.mem["leaks"] = int(m.mem.get("leaks", 0)) + 1
			m.mem["leak_t"] = m.age_t + 6.0
			Combat.gas_cloud(m.global_position + Vector3.UP * 0.4, 1.8, 5.0)
			SFX.play_3d("sizzle", pos, -4.0, 0.7, 30.0)

	# Fire: before the hit lands. It goes up, and nothing of the hit matters after that.
	func absorb(m: Monster, info: Dictionary, amount: float, _head: bool) -> float:
		if String(info.get("element", "")) == "fire" and not m.dead:
			if info.get("source", "") == "player":
				m.hurt_by_player = true
			_detonate(m)
			return 0.0
		return amount

	func _detonate(m: Monster) -> void:
		if m.dead:
			return
		m.mem["boom"] = true
		if m.burn_owner is Player:
			m.hurt_by_player = true
		var at := m.global_position + Vector3.UP * 0.9
		var d := 55.0 + m.dmg * 2.0
		var by: Node = m.burn_owner if (m.burn_owner != null and is_instance_valid(m.burn_owner)) else null
		m._die({"source": "self", "dir": Vector3.UP, "force": 3.0}, false)
		(func(): Combat.explode(at, 5.0, d, by)).call_deferred()

	func _burst(m: Monster) -> void:
		var gp := m.global_position
		m.mem["burst"] = true
		Combat.gas_cloud(gp + Vector3.UP * 0.5, BURST_R, 12.0)
		SFX.play_3d("bloater_pop", gp, 6.0, 0.9, 80.0)
		var p := player(m)
		if p != null and not p.dead and p.global_position.distance_to(gp) < 4.2:
			GameData.take_damage(m.dmg * 2.0, m.display_name, gp, "gas")
			p.trauma = minf(1.0, p.trauma + 0.5)
		for g in m._enemy_groups():
			for n in m._group(g):
				if is_instance_valid(n) and (n as Monster).is_targetable() and gp.distance_to((n as Node3D).global_position) < 4.2:
					(n as Monster).take_hit({"dmg": m.dmg * 2.0, "pos": (n as Monster).aim_point(false), "dir": Vector3.UP, "source": "gas", "head_mul": 1.0, "explosive": true})
		m._die({"source": "self", "dir": Vector3.UP, "force": 2.0}, false)

	# Slumped on the ground it has to heave itself up first: nearly two seconds of gurgling.
	func _getting_up(m: Monster, delta: float) -> bool:
		if String(m.mem.get("act", "wander")) == "slump":
			m.mem["act"] = "wander"
			m.mem["rise_t"] = m.age_t + 1.8
			m.sense_mul = 1.0
			m.mute = false
		if m.age_t < float(m.mem.get("rise_t", 0.0)):
			m.behaviour = "heaving itself up"
			var left := float(m.mem.rise_t) - m.age_t
			if left > 0.7:
				m.set_pose("slump", clampf((left - 0.7) / 0.6, 0.0, 1.0))
			else:
				m.clear_pose("slump")
			m.set_pose("rise", clampf(left / 0.5, 0.0, 1.0) * 0.8)
			m.hold(delta, m.known_pos if m.state == "chase" else m.investigate_pos, 1.5)
			return true
		m.clear_pose("rise")
		m.clear_pose("slump")
		return false

# What a bloater throws up: a slow lobbed glob that bursts into a gas cloud where it lands.
class Glob extends Node3D:
	const GRAV := 14.0
	static var _mesh: SphereMesh = null
	static var _mat: StandardMaterial3D = null
	var vel := Vector3.ZERO
	var dmg := 8.0
	var from: Monster = null
	var life := 4.0

	func _ready() -> void:
		if _mesh == null:
			_mesh = SphereMesh.new()
			_mesh.radius = 0.24
			_mesh.height = 0.42
			_mesh.radial_segments = 8
			_mesh.rings = 4
			_mat = StandardMaterial3D.new()
			_mat.albedo_color = Color(0.42, 0.55, 0.12)
			_mat.roughness = 0.25
			_mat.emission_enabled = true
			_mat.emission = Color(0.3, 0.45, 0.08)
			_mat.emission_energy_multiplier = 0.6
		var mi := MeshInstance3D.new()
		mi.mesh = _mesh
		mi.material_override = _mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)

	func _physics_process(delta: float) -> void:
		life -= delta
		vel.y -= GRAV * delta
		var a := global_position
		var b := a + vel * delta
		var q := PhysicsRayQueryParameters3D.create(a, b, 1 | 2 | 32 | 64)
		if from != null and is_instance_valid(from):
			q.exclude = [from.get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty() and life > 0.0:
			global_position = b
			rotate_x(delta * 5.0)
			return
		var at: Vector3 = hit.position if not hit.is_empty() else b
		Combat.gas_cloud(at + Vector3.UP * 0.3, BrainUndead.Bloater.POOL_R, BrainUndead.Bloater.POOL_SECS)
		Combat.blood(at + Vector3.UP * 0.2, Vector3.UP, Color(0.35, 0.45, 0.1), 14)
		SFX.play_3d("splash", at, 2.0, 0.75, 50.0)
		var p := get_tree().get_first_node_in_group("player") as Player
		if p != null and not p.dead and p.in_vehicle == null and (p.global_position + Vector3.UP * 0.9).distance_to(at) < 1.7:
			GameData.take_damage(dmg, "bloater bile", at, "gas")
			p.trauma = minf(1.0, p.trauma + 0.3)
		queue_free()
