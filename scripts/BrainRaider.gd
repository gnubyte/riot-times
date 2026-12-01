class_name BrainRaider
extends MonsterBrain
# The Scrapjaws' brains (and Haven's guards). One class per kind; register() is the only place a kind is
# switched on. How to write one: the guide at the top of MonsterBrain.gd; the worked example: BrainUndead.Walker.
#
#   raider         Gunner   "the squad"   cover, peeks, reloads, flanks, molotovs, shouts, breaks
#   psycho         Psycho   "the dare"    serpentine, weaves when aimed at, leaps, speeds up hurt, berserk
#   psycho_bomber  Bomber   "the fuse"    lights a fuse and sprints; legs, the bomb and the kill all differ
#   guard          Guard    Haven's wall  stationary, calls threats, covers the gate, never hurts the survivor
#
# Calls these kinds answer (m.call_allies(kind, radius, pos)), for the boss brain and for each other:
#   "gunfire" / "contact"        come and take positions on pos (or learn where the quarry is)
#   "check"                      a mate is going to look at pos: cover him
#   "order_left" / "order_right" go round that side of the quarry (as the caller sees it); "order_push": close in
#   "bomb"                       a lit Suicide Psycho near you: get clear
#   "leader_dead" / "leader_down" the caller says the leader is dead: morale check (the died signal does this anyway)

static func register(reg: Dictionary) -> void:
	reg["raider"] = Gunner.new()          # "the squad"
	reg["psycho"] = Psycho.new()          # "the dare"
	reg["psycho_bomber"] = Bomber.new()   # "the fuse"
	reg["guard"] = Guard.new()            # "Haven's wall"

# ================= shared by the raider kinds =================
static var _shout_ms := -100000
static var _molo_ms := -100000

# One shouted line over its head: throttled per raider, and across the camp so they do not all
# talk at once. force = this one matters (a tell): it always gets said.
static func say(m: Monster, lines: Array, gap := 3.0, force := false) -> bool:
	if m.dead or m.lod > 0:
		return false
	var now := Time.get_ticks_msec()
	if not force and (m.age_t < float(m.mem.get("_say_t", 0.0)) or now - _shout_ms < 800):
		return false
	m.mem["_say_t"] = m.age_t + gap
	_shout_ms = now
	m.bark(lines)
	return true

# Talk, not a shout: quieter, lower, grey.
static func mutter(m: Monster, lines: Array) -> void:
	m._bark_ex(lines, Color(0.82, 0.78, 0.68), "raider_shout", m.rng.randf_range(0.62, 0.78))

# A pose held only while a per-tick function keeps asking for it (named poses otherwise stay on
# until the stage changes): it lets go a fifth of a second after the last call.
static func pose(m: Monster, pose_name: String, w := 1.0) -> void:
	m.play_pose(pose_name, 0.2, w)

# Something is about to go off at `from`: run clear of it for `secs`.
static func warn_clear(a: Monster, from: Vector3, secs: float) -> void:
	var away := a.global_position - from
	away.y = 0.0
	if away.length() < 0.2:
		away = Vector3(a.rng.randf_range(-1.0, 1.0), 0, a.rng.randf_range(-1.0, 1.0))
	a.mem["clear_from"] = from
	a.mem["clear_t"] = a.age_t + secs
	a.mem["clear_goal"] = a.global_position + away.normalized() * 9.0

# True while it is running clear (the caller's per-tick function returns).
static func clearing(m: Monster, delta: float) -> bool:
	if m.age_t >= float(m.mem.get("clear_t", 0.0)) or m.leash <= 5.0:
		return false
	var from: Vector3 = m.mem.get("clear_from", m.global_position)
	if flat(m.global_position, from) > 8.5:
		return false
	m.behaviour = "getting clear"
	BrainRaider.pose(m, "panic", 0.4)
	m.move_to(m.mem.get("clear_goal", m.global_position), float(m.def.run), delta)
	return true

# Ducked behind something: a short capsule, so rounds that clear the cover clear the raider too.
static func duck(m: Monster, on: bool) -> void:
	if bool(m.mem.get("_duck", false)) == on or m._col == null or m._low:
		return
	m.mem["_duck"] = on
	if on:
		if not m.mem.has("_stand_shape"):
			m.mem["_stand_shape"] = m._col.shape
		var cap: CapsuleShape3D = m.mem.get("_duck_shape", null)
		if cap == null:
			var s := float(m.def.scale)
			cap = CapsuleShape3D.new()
			cap.radius = 0.36 * s
			cap.height = 1.15 * s
			m.mem["_duck_shape"] = cap
		m._col.shape = cap
		m._col.position = Vector3(0, cap.height * 0.5, 0)
	else:
		var st: Shape3D = m.mem.get("_stand_shape", null)
		if st != null:
			m._col.shape = st
			m._col.position = Vector3(0, (st as CapsuleShape3D).height * 0.5 if st is CapsuleShape3D else 0.9, 0)

static func nearest_fire(pos: Vector3, r: float) -> Vector3:
	near_fire(pos, r)      # refreshes the shared list
	var best := Vector3.INF
	var bd := r
	for f in MonsterBrain._fires:
		if is_instance_valid(f):
			var d := (f as Node3D).global_position.distance_to(pos)
			if d < bd:
				bd = d
				best = (f as Node3D).global_position
	return best

# ==================================================================================================
# SCRAPJAW GUNNER: "the squad".
#   unaware     on a post (watching, turning slowly), warming hands at a barrel fire, or walking a
#               loop in a pair (one leads, one trails); they talk, and the other one answers
#   suspicious  "YOU HEAR THAT?": the one who noticed goes to look (rifle up, walking); whoever hears
#               him kneels and covers the place. Gunfire and "contact" calls bring the camp running
#   hunting     fights from COVER. Runs to a spot the quarry cannot see, ducks (a short body: rounds
#               pass over), stands or steps out to fire two bursts (the rifle comes up 0.4 s before
#               the first round: the tell), ducks again. Twelve rounds, then "RELOADING!" and 2.8 s
#               down behind cover with the magazine out: the window to push or flank. With a mate:
#               one shouts "FLANKING!" and runs wide round the quarry while the other lays down long
#               bursts ("COVERING!"). A quarry who sits in one place gets a molotov ("BURN HIM OUT!",
#               0.95 s wind-up with the bottle cocked back and a lit rag). Being hit while peeking puts
#               its head down. It says what it sees: "HE'S BEHIND COVER!", "THERE HE IS!",
#               "HE'S FLANKING US!", "HE'S RELOADING! GO!"
#   searching   sweeps the last known place; a partner trails behind, watching the rear
#   desperate   under 40%: "I'M HIT!", falls back to the next cover further off and jabs a stim
#               (4 s kneeling, heals 35% slowly; any hit wastes it). When the leader dies (King
#               Gnasher: all of them; the squad's own boss: half) they BREAK and run
#   counter     flank the cover, push the reload, interrupt the stim, kill the leader
# mem keys: act (post | fire | patrol | follow | wander), post, fire, loop, loop_i, wait_t, partner,
#   leader, had_leader, leader_boss, is_boss, break_at, rout_until, role (look | cover), sus_t,
#   mode ("" | open | move | duck | peek | reload | stim | flank | push | advance | fallback),
#   mode_t, mode_back, cover, peek, arrived, mag, bursts, supp_t, flank_to, flank_cd, camp_p,
#   camp_t, molo_cd, molo_at, stim_done, stim_end, reload_end, lost_said
# ==================================================================================================
class Gunner extends MonsterBrain:
	const MAG := 12
	const RELOAD := 2.8
	const AIM_TELL := 0.4           # the rifle is up this long before the first round of a peek
	const STIM_TIME := 4.0
	const STIM_HEAL := 0.35
	const MOLO_WIND := 0.95
	const HURT_AT := 0.4

	const IDLE_LINES := ["GNASHER WANTS HIS CUT BY DARK.", "YOU SMELL THAT? SOMETHING DIED.", "MY FEET ARE KILLING ME.", "THE DEAD GOT KESSLER LAST NIGHT.", "I'M SICK OF DOG STEW.", "QUIT HOGGING THE FIRE.", "HEARD HAVEN'S GOT REAL COFFEE.", "WHO TOOK MY GOOD KNIFE?"]
	const REPLY_LINES := ["SHUT UP AND WATCH THE ROAD.", "YEAH, YEAH.", "TELL IT TO GNASHER.", "HA! SERVES HIM RIGHT.", "YOU SAID THAT YESTERDAY.", "QUIET. I'M COUNTING BULLETS."]
	const HEAR_LINES := ["YOU HEAR THAT?", "WHAT WAS THAT?", "SOMETHING'S OUT THERE."]
	const LOOK_LINES := ["I'LL CHECK IT OUT. COVER ME.", "STAY HERE. I'LL LOOK."]
	const COVER_LINES := ["GO ON. I GOT YOU.", "I'M WATCHING. GO."]
	const NOTHING_LINES := ["NOTHING. MUST'VE BEEN RATS.", "HUH. NOBODY HERE."]
	const COVERUP_LINES := ["TAKE COVER!", "GET TO COVER!", "SPREAD OUT!"]
	const RELOAD_LINES := ["RELOADING!", "I'M OUT! RELOADING!", "CHANGING MAGS!"]
	const FLANK_LINES := ["FLANKING!", "GOING ROUND! FLANKING!", "I'M FLANKING HIM!"]
	const SUPP_LINES := ["COVERING!", "KEEP HIS HEAD DOWN!", "COVERING FIRE!"]
	const LOST_LINES := ["HE'S BEHIND COVER!", "HE'S BEHIND THE TRUCK!", "WHERE'D HE GO?", "LOST HIM! HE'S HIDING!"]
	const FOUND_LINES := ["THERE HE IS!", "GOT EYES ON HIM!", "OVER THERE!"]
	const FLANKED_LINES := ["HE'S FLANKING US!", "HE'S ON OUR SIDE! MOVE!", "MOVE! MOVE!"]
	const MOLO_LINES := ["BURN HIM OUT!", "FIRE IN THE HOLE!", "COOK HIM!"]
	const PUNISH_LINES := ["HE'S RELOADING! GO!", "HE'S DRY! PUSH!"]
	const PUSH_LINES := ["PUSHING UP!", "MOVING UP!"]
	const ORDER_LINES := ["ON IT, BOSS!", "YES, KING!", "MOVING!"]
	const HIT_LINES := ["I'M HIT! FALLING BACK!", "I'M BLEEDING! COVER ME!", "AGH! PULLING BACK!"]
	const STIM_LINES := ["PATCHING UP! COVER ME!", "STIM! GIVE ME A SECOND!"]
	const STIM_OK_LINES := ["BACK IN IT!", "THAT'S THE STUFF!"]
	const STIM_FAIL_LINES := ["AGH! DAMN IT!", "MY STIM!"]
	const BREAK_BOSS_LINES := ["GNASHER'S DOWN! RUN!", "THE KING IS DEAD! RUN!", "HE KILLED GNASHER! GO! GO!"]
	const BREAK_LINES := ["SCREW THIS! I'M OUT!", "BOSS IS DOWN! RUN!", "I DIDN'T SIGN UP FOR THIS!"]
	const HOLD_LINES := ["HOLD THE LINE!", "STAND YOUR GROUND!", "HE'LL PAY FOR THAT!"]
	const SEARCH_LINES := ["WHERE'D HE GO?", "SPREAD OUT! FIND HIM!", "COME OUT, COWARD!"]
	const BOMB_LINES := ["BOMBER! GET CLEAR!", "LOOK OUT! HE'S LIT!", "GET AWAY FROM HIM!"]

	func senses(_m: Monster) -> Dictionary:
		return {"sharp": 0.7, "grace": 1.5, "search": 12.0, "desperate": HURT_AT}

	func setup(m: Monster) -> void:
		var o := m._opts
		var act := String(o.get("idle", ""))
		if act == "":
			if m.leash <= 5.0:
				act = "post"
			elif _pushy(m):
				act = "wander"
		m.mem["act"] = act       # "" = decided at its first think (it needs its neighbours and the fires)
		m.mem["post"] = m.home
		m.mem["mag"] = MAG
		m.mem["mode"] = ""
		m.mem["face"] = m.rotation.y

	# Sent somewhere by the Director (a rush, a horde, a siege): it just comes on, firing.
	func _pushy(m: Monster) -> bool:
		return m.horde or m._opts.get("rush", false) or m._opts.has("goto") or m._opts.get("siege", false)

	# On a tower or a fixed post: it fights from where it stands.
	func _fixed(m: Monster) -> bool:
		return m.leash <= 5.0

	func _mode(m: Monster) -> String:
		return String(m.mem.get("mode", ""))

	func _set_mode(m: Monster, mode: String, secs := 0.0) -> void:
		m.mem["mode"] = mode
		m.mem["mode_t"] = m.age_t + secs
		m.mem["arrived"] = false

	func _gunner(n) -> Monster:
		if n == null or not is_instance_valid(n):
			return null
		var a := n as Monster
		if a == null or a.dead or a.kind != "raider":
			return null
		return a

	# ---------------- unaware ----------------
	func _assign(m: Monster) -> void:
		var fire := BrainRaider.nearest_fire(m.home, 16.0)
		if fire != Vector3.INF:
			var away := m.home - fire
			away.y = 0.0
			if away.length() < 0.5:
				var a0 := m.rng.randf() * TAU
				away = Vector3(cos(a0), 0, sin(a0))
			m.mem["act"] = "fire"
			m.mem["fire"] = fire
			m.mem["post"] = Vector3(fire.x, m.global_position.y, fire.z) + away.normalized() * 1.7
			return
		for n in allies(m, 16.0):
			var a := _gunner(n)
			if a != null and String(a.mem.get("act", "x")) == "" and not a.mem.has("partner") and a.state == "wander":
				m.mem["partner"] = a
				a.mem["partner"] = m
				a.mem["act"] = "follow"
				m.mem["act"] = "patrol"
				break
		if String(m.mem.act) == "":
			m.mem["act"] = "post" if m.rng.randf() < 0.55 else "patrol"
		if String(m.mem.act) == "patrol":
			var loop := []
			var r := m.rng.randf_range(6.0, 10.0)
			var a1 := m.rng.randf() * TAU
			for i in 4:
				var a2 := a1 + TAU * i / 4.0
				loop.append(m.home + Vector3(cos(a2) * r, 0, sin(a2) * r))
			m.mem["loop"] = loop
			m.mem["loop_i"] = 0
			m.mem["wait_t"] = 0.0
			m.mem["leg_t"] = m.age_t + 14.0

	func idle(m: Monster, delta: float) -> void:
		BrainRaider.duck(m, false)
		if _routing(m, delta):
			return
		match String(m.mem.get("act", "")):
			"fire":
				var post: Vector3 = m.mem.post
				if flat(m.global_position, post) > 0.8:
					m.behaviour = "to the fire"
					m.move_to(post, float(m.def.walk), delta)
				else:
					m.behaviour = "at the fire"
					m.hold(delta, m.mem.get("fire", post), 3.0)
					BrainRaider.pose(m, "warm")
			"patrol":
				_patrol(m, delta)
			"follow":
				var lead := _gunner(m.mem.get("partner", null))
				if lead == null:
					m.mem["act"] = "post"
					m.mem["post"] = m.global_position
				else:
					m.behaviour = "patrolling (trailing)"
					if every(m, "_fol_t", 0.8):
						m.mem["fol_to"] = lead.global_position + lead.global_transform.basis.z * 1.9 + lead.global_transform.basis.x * 1.0
					var to: Vector3 = m.mem.get("fol_to", m.global_position)
					if flat(m.global_position, to) > 1.2:
						m.move_to(to, float(m.def.walk) * (1.35 if flat(m.global_position, to) > 4.0 else 1.0), delta)
					else:
						m.hold(delta, m.global_position + lead.global_transform.basis.z * 6.0, 1.5)   # watching the rear
			"post":
				m.behaviour = "on post"
				var post2: Vector3 = m.mem.post
				if not _fixed(m) and flat(m.global_position, post2) > 1.5:
					m.move_to(post2, float(m.def.walk), delta)
				else:
					# watching: the body turns slowly through an arc
					var yaw := float(m.mem.get("face", 0.0)) + sin(m.age_t * 0.21 + float(m.get_instance_id() % 13)) * 1.1
					m.hold(delta, m.global_position + Vector3(-sin(yaw), 0, -cos(yaw)) * 5.0, 1.2)
			_:
				m.behaviour = "wandering"
				m.wander_step(delta)
		_chatter(m)

	func _patrol(m: Monster, delta: float) -> void:
		var loop: Array = m.mem.get("loop", [])
		if loop.is_empty():
			m.wander_step(delta)
			return
		var i := int(m.mem.get("loop_i", 0)) % loop.size()
		var to: Vector3 = loop[i]
		if m.age_t < float(m.mem.get("wait_t", 0.0)):
			m.behaviour = "patrolling (looking about)"
			m.hold(delta)
			m.rotation.y += sin(m.age_t * 0.9) * 0.6 * delta
			return
		if flat(m.global_position, to) > 1.3 and m.age_t < float(m.mem.get("leg_t", 0.0)):
			m.behaviour = "patrolling"
			m.move_to(to, float(m.def.walk), delta)
		else:
			m.mem["loop_i"] = i + 1
			m.mem["wait_t"] = m.age_t + m.rng.randf_range(2.5, 5.0)
			m.mem["leg_t"] = m.age_t + 18.0

	func _chatter(m: Monster) -> void:
		if m._pd > 30.0:
			return
		var rt := float(m.mem.get("reply_t", 0.0))
		if rt > 0.0 and m.age_t >= rt:
			m.mem["reply_t"] = 0.0
			BrainRaider.mutter(m, REPLY_LINES)
			return
		if not every(m, "_chat_t", 11.0):
			return
		m.mem["_chat_t"] = m.age_t + m.rng.randf_range(9.0, 17.0)
		if m.age_t < 4.0 or m.rng.randf() < 0.35:
			return
		for n in allies(m, 9.0):
			var a := _gunner(n)
			if a != null and a.stage == "unaware":
				BrainRaider.mutter(m, IDLE_LINES)
				a.mem["reply_t"] = a.age_t + m.rng.randf_range(1.8, 2.6)
				a.mem["_chat_t"] = a.age_t + m.rng.randf_range(9.0, 17.0)
				return

	# ---------------- suspicious ----------------
	func noticed(m: Monster) -> void:
		BrainRaider.duck(m, false)
		var role := "look"
		var quiet: bool = m.mem.get("by_call", false)
		if quiet and not m.mem.get("by_shots", false):
			role = "cover"
		else:
			for n in allies(m, 18.0):
				var a := _gunner(n)
				if a != null and a.stage == "suspicious" and String(a.mem.get("role", "")) == "look":
					role = "cover"
		if _fixed(m):
			role = "cover"
		m.mem["role"] = role
		m.mem["sus_said"] = false
		if m.mem.get("by_shots", false):
			m.mem["sus_t"] = m.age_t + 0.3      # shots: no standing about
			if not _fixed(m):
				m.mem["role"] = "run"
			return
		m.mem["sus_t"] = m.age_t + 1.1
		if role == "look":
			BrainRaider.say(m, HEAR_LINES, 3.0, true)
			if every(m, "_chk_cd", 6.0):
				m.call_allies("check", 18.0, m.investigate_pos)

	func suspicious(m: Monster, delta: float) -> void:
		BrainRaider.duck(m, false)
		if BrainRaider.clearing(m, delta):
			return
		var at := m.investigate_pos
		var role := String(m.mem.get("role", "look"))
		if m.age_t < float(m.mem.get("sus_t", 0.0)):
			m.behaviour = "listening"
			m.hold(delta, at, 4.0)
			BrainRaider.pose(m, "listen")
			return
		if role == "cover" or _fixed(m):
			m.behaviour = "covering"
			m.hold(delta, at, 5.0)
			BrainRaider.pose(m, "crouch", 0.75)
			if not m.mem.get("sus_said", false):
				m.mem["sus_said"] = true
				BrainRaider.say(m, COVER_LINES, 3.0)
			if m.state_t > 11.0 and m.awareness < float(m.sense.sus):
				m.give_up()
			return
		if not m.mem.get("sus_said", false) and role == "look":
			m.mem["sus_said"] = true
			BrainRaider.say(m, LOOK_LINES, 3.0)
		if at != Vector3.INF and flat(m.global_position, at) > 1.8:
			m.behaviour = "running to the shots" if role == "run" else "going to look"
			m.move_to(at, float(m.def.run) * 0.9 if role == "run" else float(m.def.walk) * 1.5, delta)
		else:
			m.behaviour = "looking about"
			m.hold(delta)
			m.rotation.y += delta * 1.1
			if m.state_t > 3.0 and not m.mem.get("sus_done", false):
				m.mem["sus_done"] = true
				BrainRaider.say(m, NOTHING_LINES, 4.0)

	func calmed(m: Monster) -> void:
		BrainRaider.duck(m, false)
		m.mem["mode"] = ""
		m.mem["mag"] = MAG
		m.mem.erase("sus_done")
		m.mem.erase("role")
		m.burst_left = 0

	func ally_called(m: Monster, c: Dictionary) -> void:
		var k := String(c.kind)
		var fr = c.get("from", null)
		var from: Monster = (fr as Monster) if is_instance_valid(fr) else null
		var aware := m.stage != "unaware" and m.stage != "suspicious"
		if m.age_t < float(m.mem.get("rout_until", 0.0)):
			return
		match k:
			"check":
				if m.stage == "unaware":
					m.mem["by_call"] = true
					m.awareness = maxf(m.awareness, 0.45)
					m.notice(c.pos)
					m.mem.erase("by_call")
			"gunfire", "contact", "found":
				if not aware:
					m.mem["by_call"] = true
					m.mem["by_shots"] = true
					m.awareness = maxf(m.awareness, 0.8)
					var was := m.stage
					m.notice(c.pos)
					if was == "suspicious" and not _fixed(m):
						m.mem["role"] = "run"
						m.mem["sus_t"] = minf(float(m.mem.get("sus_t", 0.0)), m.age_t + 0.3)
					m.mem.erase("by_call")
					m.mem.erase("by_shots")
				elif not m.sees_target and m.target is Player:
					m.tell(c.pos)
			"order_left", "order_right", "order_push":
				if from == null or m.desperate or _fixed(m):
					return
				m.mem["leader"] = from
				m.mem["had_leader"] = true
				m.mem["leader_boss"] = bool(from.def.get("boss", false))
				_watch_leader(m, from)
				if not aware:
					if from.target != null and is_instance_valid(from.target):
						m._engage(from.target)
						m.tell(c.pos)
					else:
						return
				var threat: Vector3 = c.pos
				if k == "order_push":
					_set_mode(m, "push", 7.0)
					BrainRaider.say(m, PUSH_LINES, 2.0, true)
				else:
					var fwd := threat - from.global_position
					fwd.y = 0.0
					if fwd.length() < 0.5:
						return
					fwd = fwd.normalized()
					var right := fwd.cross(Vector3.UP)
					m.mem["flank_to"] = threat - fwd * 2.0 + right * (-12.0 if k == "order_left" else 12.0)
					m.mem["flank_cd"] = m.age_t + 14.0
					_set_mode(m, "flank", 8.0)
					BrainRaider.say(m, ORDER_LINES, 2.0, true)
			"bomb":
				if from != null and dist(m, from) < 7.5:
					BrainRaider.warn_clear(m, from.global_position, 2.2)
					BrainRaider.say(m, BOMB_LINES, 3.0)
			"leader_dead", "leader_down", "boss_down", "break":
				if not m.mem.has("break_at"):
					m.mem["leader_boss"] = true
					m.mem["break_at"] = m.age_t + m.rng.randf_range(0.2, 0.9)
			_:
				super.ally_called(m, c)

	# ---------------- hunting ----------------
	func spotted(m: Monster) -> void:
		_set_mode(m, "")
		m.mem["camp_p"] = Vector3.INF
		m.mem["camp_t"] = m.age_t
		m.mem["lost_said"] = false
		m.mem["flank_cd"] = m.age_t + m.rng.randf_range(5.0, 9.0)
		m.mem["molo_cd"] = maxf(float(m.mem.get("molo_cd", 0.0)), m.age_t + 5.0)
		if every(m, "_con_cd", 6.0):
			m.call_allies("contact", 24.0, m.known_pos)

	func think(m: Monster, _dt: float) -> void:
		if String(m.mem.get("act", "x")) == "":
			_assign(m)
		if every(m, "_lead_t", 3.0):
			_leader(m)
		if m.mem.has("break_at") and m.age_t >= float(m.mem.break_at) and not m.mem.get("morale_done", false):
			_leader_down(m)
		if m.state != "chase" or m.target == null or not is_instance_valid(m.target):
			return
		if m.age_t < float(m.mem.get("rout_until", 0.0)):
			return
		var p := m.target as Player       # null when it is fighting the dead
		var threat := m.known_pos if m.known_pos != Vector3.INF else m._target_pos(m.target)
		var gp := m.global_position
		var d := flat(gp, threat)
		var fixed := _fixed(m)
		# what it shouts about what it sees
		if p != null:
			if not m.sees_target and m.lost_t > 2.0 and not m.mem.get("lost_said", false):
				m.mem["lost_said"] = true
				BrainRaider.say(m, LOST_LINES, 3.0)
			elif m.sees_target and m.mem.get("lost_said", false):
				m.mem["lost_said"] = false
				if BrainRaider.say(m, FOUND_LINES, 3.0) and every(m, "_con_cd", 6.0):
					m.call_allies("contact", 24.0, threat)
		# is the quarry sitting in one place?
		var cp: Vector3 = m.mem.get("camp_p", Vector3.INF)
		if cp == Vector3.INF or flat(cp, threat) > 3.0:
			m.mem["camp_p"] = threat
			m.mem["camp_t"] = m.age_t
		if _pushy(m):
			m.mem["mode"] = "open"
			return
		var mode := _mode(m)
		var due := m.age_t >= float(m.mem.get("mode_t", 0.0))
		match mode:
			"":
				if fixed:
					m.mem["cover"] = gp
					m.mem["peek"] = gp
					_set_mode(m, "duck", m.rng.randf_range(0.3, 0.8))
				elif every(m, "_cov_cd", 1.5):
					var c := find_cover(m, threat, 10.0)
					if c == Vector3.INF or flat(c, threat) < 5.0:
						_set_mode(m, "open", m.rng.randf_range(3.5, 5.5))
					else:
						m.mem["cover"] = c
						_set_mode(m, "move", 4.5)
						if m.fight_t < 1.5:
							BrainRaider.say(m, COVERUP_LINES, 3.0)
			"open":
				if due:
					_set_mode(m, "")
			"move":
				if m.mem.get("arrived", false) or due:
					_plan_peek(m, threat)
			"duck", "peek":
				if not fixed:
					if not m.sees_target and m.lost_t > 3.5:
						_set_mode(m, "advance", 9.0)
					elif every(m, "_exp_t", 0.9) and _exposed(m, m.mem.get("cover", gp), threat) and flat(m.mem.get("cover", gp), threat) < 30.0:
						# somebody walked round its cover
						BrainRaider.say(m, FLANKED_LINES, 3.0)
						m.mem["supp_t"] = 0.0
						_set_mode(m, "")
			"advance":
				if m.sees_target or due:
					_set_mode(m, "")
			"flank":
				if due or flat(gp, m.mem.get("flank_to", gp)) < 2.0:
					_set_mode(m, "")
			"push":
				if due:
					_set_mode(m, "")
			"fallback":
				if m.mem.get("arrived", false) or due:
					m.mem["cover"] = gp
					m.mem["peek"] = gp
					_peek_spot(m, threat)
					if m.mem.get("stim_done", false):
						_set_mode(m, "duck", 1.0)
					else:
						_begin_stim(m)
		mode = _mode(m)
		if p == null or m.windup > 0.0 or not (mode in ["duck", "peek", "open"]):
			return
		_maybe_molotov(m, threat, d)
		if fixed or m.desperate:
			return
		if reloading(p) and m.sees_target and d < 24.0 and every(m, "_pun_cd", 9.0) and m.rng.randf() < 0.5:
			BrainRaider.say(m, PUNISH_LINES, 2.0, true)
			_set_mode(m, "push", 3.5)
			return
		_maybe_flank(m, threat)

	# Could the quarry at `threat` see a raider ducked at `at`?
	func _exposed(m: Monster, at: Vector3, threat: Vector3) -> bool:
		var q := PhysicsRayQueryParameters3D.create(threat + Vector3.UP * 1.3, at + Vector3.UP * 0.85, 1 | 2)
		return m.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

	func _clear_shot(m: Monster, from: Vector3, threat: Vector3) -> bool:
		var q := PhysicsRayQueryParameters3D.create(from + Vector3.UP * 1.5, threat + Vector3.UP * 1.1, 1 | 2)
		return m.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

	# Where to fire from at this cover: standing up where it is, or a step out to one side.
	func _peek_spot(m: Monster, threat: Vector3) -> bool:
		var c: Vector3 = m.mem.get("cover", m.global_position)
		if _clear_shot(m, c, threat):
			m.mem["peek"] = c
			return true
		var to := threat - c
		to.y = 0.0
		if to.length() < 0.5:
			return false
		var side := to.normalized().cross(Vector3.UP)
		var s0 := 1.0 if m.rng.randf() < 0.5 else -1.0
		for sd: float in [s0, -s0]:
			for step: float in [1.3, 2.3]:
				var q := c + side * sd * step
				if _clear_shot(m, q, threat):
					m.mem["peek"] = q
					return true
		return false

	# It got to its cover (or as near as it could): is it cover, and where does it fire from?
	func _plan_peek(m: Monster, threat: Vector3) -> void:
		var gp := m.global_position
		m.mem["cover"] = gp
		if _exposed(m, gp, threat) or not _peek_spot(m, threat):
			# nothing between them after all, or nowhere to shoot from: fight in the open a while
			_set_mode(m, "open", m.rng.randf_range(3.5, 5.0))
			return
		_set_mode(m, "duck", m.rng.randf_range(0.4, 0.9))
		m.mem["arrived"] = true

	# A hiding place further from the quarry than it is now (Vector3.INF if none).
	func _far_cover(m: Monster, threat: Vector3) -> Vector3:
		var space := m.get_world_3d().direct_space_state
		var gp := m.global_position
		var best := Vector3.INF
		var bs := -INF
		var a0 := m.rng.randf() * TAU
		var d0 := flat(gp, threat)
		for i in 12:
			var a := a0 + TAU * i / 12.0
			var rr := 14.0 * (0.5 if i % 2 == 0 else 1.0)
			var q := gp + Vector3(cos(a) * rr, 0, sin(a) * rr)
			var dq := flat(q, threat)
			if dq < d0 + 1.0:
				continue
			var ray := PhysicsRayQueryParameters3D.create(threat + Vector3.UP * 1.3, q + Vector3.UP * 1.0, 1 | 2)
			if space.intersect_ray(ray).is_empty():
				continue
			var sc := dq - gp.distance_to(q) * 0.5
			if sc > bs:
				bs = sc
				best = q
		return best

	func _buddy(m: Monster) -> Monster:
		var b := _gunner(m.mem.get("partner", null))
		if b != null and b.state == "chase" and dist(m, b) < 30.0:
			return b
		var best: Monster = null
		var bd := 26.0
		for n in allies(m, 26.0):
			var a := _gunner(n)
			if a != null and a.state == "chase" and a.brain == self and dist(m, a) < bd:
				bd = dist(m, a)
				best = a
		return best

	func _maybe_flank(m: Monster, threat: Vector3) -> void:
		if m.fight_t < 5.0 or m.age_t < float(m.mem.get("flank_cd", 0.0)) or m.age_t < float(m.mem.get("supp_t", 0.0)):
			return
		m.mem["flank_cd"] = m.age_t + m.rng.randf_range(4.0, 7.0)
		if int(m.mem.get("mag", MAG)) <= 0 or m.rng.randf() < 0.35:
			return
		var b := _buddy(m)
		if b == null or b.desperate or b.age_t < float(b.mem.get("rout_until", 0.0)):
			return
		if String(b.mem.get("mode", "")) in ["flank", "stim", "fallback", "move", "push", "advance"]:
			return
		var v := m.global_position - threat
		v.y = 0.0
		var dd := v.length()
		if dd < 4.0:
			return
		v /= dd
		var bv := b.global_position - threat
		bv.y = 0.0
		var side := 1.0 if bv.cross(v).y >= 0.0 else -1.0
		m.mem["flank_to"] = threat + v.rotated(Vector3.UP, side * deg_to_rad(75.0)) * clampf(dd * 0.8, 8.0, 15.0)
		m.mem["flank_cd"] = m.age_t + m.rng.randf_range(15.0, 22.0)
		b.mem["flank_cd"] = b.age_t + m.rng.randf_range(11.0, 16.0)
		b.mem["supp_t"] = b.age_t + 7.0
		_set_mode(m, "flank", 7.5)
		BrainRaider.say(m, FLANK_LINES, 2.0, true)
		b.mem["_say_t"] = 0.0
		b.mem["supp_say"] = b.age_t + 0.9

	func _maybe_molotov(m: Monster, threat: Vector3, d: float) -> void:
		if m.age_t < float(m.mem.get("molo_cd", 0.0)) or d < 7.0 or d > 24.0:
			return
		var camp := m.age_t - float(m.mem.get("camp_t", m.age_t))
		if camp < (10.0 if m.sees_target else 6.0):
			return
		var now := Time.get_ticks_msec()
		if now - BrainRaider._molo_ms < 9000:
			return
		m.mem["molo_cd"] = m.age_t + 3.0
		for n in allies(m, 30.0):
			if flat((n as Node3D).global_position, threat) < 5.5:
				return      # not onto its own people
		BrainRaider._molo_ms = now
		m.mem["molo_cd"] = m.age_t + m.rng.randf_range(16.0, 24.0)
		m.mem["molo_at"] = threat
		m.mem["camp_t"] = m.age_t
		m.burst_left = 0
		BrainRaider.duck(m, false)
		# the tell: up on its feet with a lit bottle cocked back, shouting about it
		m.start_attack("molotov", MOLO_WIND, -1.0, "throw")
		m.behaviour = "lighting a molotov"
		BrainRaider.say(m, MOLO_LINES, 2.0, true)
		var hand := m.global_position + Vector3.UP * 2.0
		SFX.play_3d("sizzle", hand, 0.0, 1.2, 40.0)
		Combat.flash_light(hand, Color(1.0, 0.55, 0.15), 5.0, 2.2, MOLO_WIND)

	func strike(m: Monster, attack: String) -> bool:
		if attack != "molotov":
			return false
		var at: Vector3 = m.mem.get("molo_at", Vector3.INF)
		if at == Vector3.INF:
			return true
		var from := m.global_position + Vector3.UP * 2.0 - m.global_transform.basis.z * 0.4
		at += Vector3(m.rng.randf_range(-1.2, 1.2), 0.2, m.rng.randf_range(-1.2, 1.2))
		var t := Throwable.new()
		t.kind = "molotov"
		t.owner_node = m
		m.get_parent().add_child(t)
		t.global_position = from
		var fl := clampf(flat(from, at) / 10.0, 0.9, 1.9)
		var v := (at - from) / fl
		v.y += 0.5 * 9.8 * fl
		t.linear_velocity = v
		t.angular_velocity = Vector3(m.rng.randf_range(-8, 8), m.rng.randf_range(-8, 8), m.rng.randf_range(-8, 8))
		SFX.play_3d("whoosh", from, -4.0, 1.0, 40.0)
		m.behaviour = "threw a molotov"
		return true

	func hunt(m: Monster, delta: float) -> void:
		if BrainRaider.clearing(m, delta):
			BrainRaider.duck(m, false)
			return
		if m.state == "flee" or m.age_t < float(m.mem.get("rout_until", 0.0)):
			_rout_tick(m, delta)
			return
		var tp := m._target_pos(m.target)
		var gp := m.global_position
		var mode := _mode(m)
		var seen: bool = m.sees_target or m.lost_t <= float(m.sense.grace)
		var mag := int(m.mem.get("mag", MAG))
		var due := m.age_t >= float(m.mem.get("mode_t", 0.0))
		var ducked := false
		var ss := float(m.mem.get("supp_say", 0.0))
		if ss > 0.0 and m.age_t >= ss:
			m.mem["supp_say"] = 0.0
			BrainRaider.say(m, SUPP_LINES, 2.0, true)
		match mode:
			"move", "fallback":
				var c: Vector3 = m.mem.get("cover", gp)
				if flat(gp, c) > 0.9:
					if mode == "fallback":
						m.behaviour = "falling back"
						BrainRaider.pose(m, "limp")
					else:
						m.behaviour = "to cover"
					m.move_to(c, float(m.def.run), delta)
				else:
					m.mem["arrived"] = true
					m.hold(delta, tp, 6.0)
					ducked = true
					BrainRaider.pose(m, "crouch")
			"duck":
				ducked = true
				m.behaviour = "in cover"
				var c2: Vector3 = m.mem.get("cover", gp)
				var there := _fixed(m) or flat(gp, c2) < 0.6
				if there:
					m.hold(delta, tp, 6.0)
				else:
					m.move_to(c2, float(m.def.walk) * 1.7, delta)
				BrainRaider.pose(m, "crouch")
				if due and there:
					if mag <= 0:
						_begin_reload(m, "duck")
					else:
						_set_mode(m, "peek", m.rng.randf_range(3.2, 4.2))
						m.mem["bursts"] = 0
						m.burst_left = 0
						m.attack_cd = AIM_TELL
			"peek":
				var supp := m.age_t < float(m.mem.get("supp_t", 0.0))
				m.behaviour = "suppressing" if supp else "peeking"
				var pk: Vector3 = m.mem.get("peek", gp)
				if not _fixed(m) and flat(gp, pk) > 0.5:
					m.move_to(pk, float(m.def.walk) * 1.7, delta)
					m.attack_cd = maxf(m.attack_cd, AIM_TELL * 0.6)
				elif seen and mag > 0:
					_fire(m, delta, true)
				else:
					m.hold(delta, tp, 6.0)
				mag = int(m.mem.get("mag", MAG))
				if m.burst_left <= 0:
					if mag <= 0:
						_set_mode(m, "duck", 0.0)
					elif (not supp and int(m.mem.get("bursts", 0)) >= 2) or (due and not supp):
						_set_mode(m, "duck", m.rng.randf_range(1.2, 2.4))
			"reload":
				ducked = true
				m.behaviour = "RELOADING"
				var c3: Vector3 = m.mem.get("cover", gp)
				if String(m.mem.get("mode_back", "duck")) != "open" and not _fixed(m) and flat(gp, c3) > 0.6:
					m.move_to(c3, float(m.def.walk) * 1.7, delta)
				else:
					m.hold(delta, tp, 4.0)
				BrainRaider.pose(m, "crouch")
				BrainRaider.pose(m, "reload")
				if m.age_t >= float(m.mem.get("reload_end", 0.0)):
					m.mem["mag"] = MAG
					SFX.play_3d("mag_in", gp + Vector3.UP, -2.0, m.rng.randf_range(0.9, 1.05), 30.0)
					if String(m.mem.get("mode_back", "duck")) == "open":
						_set_mode(m, "open", 3.0)
					else:
						_set_mode(m, "duck", 0.3)
			"stim":
				ducked = true
				m.behaviour = "STIM"
				m.hold(delta, tp, 3.0)
				BrainRaider.pose(m, "crouch")
				BrainRaider.pose(m, "stim")
				m.hp = minf(m.hp_max, m.hp + m.hp_max * STIM_HEAL / STIM_TIME * delta)
				if m.age_t >= float(m.mem.get("stim_end", 0.0)):
					m.mem["stim_done"] = true
					BrainRaider.say(m, STIM_OK_LINES, 2.0)
					_set_mode(m, "duck", 0.4)
			"flank":
				m.behaviour = "FLANKING"
				m.move_to(m.mem.get("flank_to", gp), float(m.def.run), delta)
			"push":
				m.behaviour = "pushing"
				if mag <= 0:
					_begin_reload(m, "open")
				elif seen and flat(gp, tp) < 12.0:
					_fire(m, delta, false)
				else:
					m.move_to(m.chase_goal(), float(m.def.run), delta)
			"advance":
				m.behaviour = "closing in"
				var g := m.chase_goal()
				if flat(gp, g) > 1.5:
					m.move_to(g, float(m.def.walk) * 2.0, delta)
				else:
					m.hold(delta)
			_:
				# "open" (and the beat before it has picked a mode): the old stand-up fight
				m.behaviour = "in the open"
				if mag <= 0 and m.burst_left <= 0:
					_begin_reload(m, "open")
				elif seen:
					_fire(m, delta, false)
				else:
					var g2 := m.chase_goal()
					if flat(gp, g2) > 2.0:
						m.move_to(g2, float(m.def.run), delta)
					else:
						m.hold(delta)
		BrainRaider.duck(m, ducked)

	# One tick of the legacy fire control (bursts, spread, tracers), counting rounds off the magazine.
	func _fire(m: Monster, delta: float, planted: bool) -> void:
		var before := m.burst_left
		m.plant = planted
		m._ranged(delta)
		m.plant = false
		if m.burst_left > before:
			var supp := m.age_t < float(m.mem.get("supp_t", 0.0))
			m.burst_left = mini(int(m.mem.get("mag", MAG)), 6 if supp else int(m.def.burst))
			if planted:
				m.attack_cd = m.rng.randf_range(0.95, 1.2) if supp else m.rng.randf_range(0.8, 1.1)
			else:
				m.attack_cd = m.rng.randf_range(1.2, 2.2)
			m.mem["bursts"] = int(m.mem.get("bursts", 0)) + 1
			if every(m, "_gf_cd", 5.0):
				m.call_allies("gunfire", 45.0, m.known_pos)
		elif m.burst_left < before:
			m.mem["mag"] = int(m.mem.get("mag", MAG)) - 1

	func _begin_reload(m: Monster, back: String) -> void:
		m.mem["mode_back"] = back
		_set_mode(m, "reload", RELOAD)
		m.mem["reload_end"] = m.age_t + RELOAD
		m.burst_left = 0
		BrainRaider.say(m, RELOAD_LINES, 2.0, true)
		SFX.play_3d("mag_out", m.global_position + Vector3.UP, -2.0, m.rng.randf_range(0.9, 1.05), 30.0)

	func _begin_stim(m: Monster) -> void:
		_set_mode(m, "stim", STIM_TIME)
		m.mem["stim_end"] = m.age_t + STIM_TIME
		m.burst_left = 0
		BrainRaider.say(m, STIM_LINES, 2.0, true)
		SFX.play_3d("heal", m.global_position + Vector3.UP, 0.0, 0.9, 30.0)

	func hurt(m: Monster, _info: Dictionary, _amount: float, _part: String) -> void:
		var mode := _mode(m)
		if mode == "stim":
			# the needle goes flying: the stim is wasted
			m.mem["stim_done"] = true
			_set_mode(m, "duck", 1.2)
			BrainRaider.say(m, STIM_FAIL_LINES, 2.0, true)
			SFX.play_3d("glass", m.global_position + Vector3.UP, -8.0, 1.5, 25.0)
			m.stagger = maxf(m.stagger, 0.3)
		elif mode == "peek" and m.age_t >= float(m.mem.get("supp_t", 0.0)) and not _fixed(m) and m.rng.randf() < 0.6:
			# a hit while it is up puts its head down
			m.burst_left = 0
			_set_mode(m, "duck", m.rng.randf_range(1.0, 1.8))

	# ---------------- searching ----------------
	func lost(m: Monster) -> void:
		BrainRaider.duck(m, false)
		BrainRaider.say(m, SEARCH_LINES, 3.0)

	func search(m: Monster, delta: float) -> void:
		BrainRaider.duck(m, false)
		if BrainRaider.clearing(m, delta):
			return
		var b := _gunner(m.mem.get("partner", null))
		if b != null and b.stage == "searching" and b.get_instance_id() < m.get_instance_id():
			# the pair sweeps together: this one trails, watching the way they came
			m.behaviour = "sweeping (rear)"
			if dist(m, b) > 3.5:
				m.move_to(b.global_position, float(m.def.walk) * 1.5, delta)
			else:
				m.hold(delta, m.global_position + b.global_transform.basis.z * 6.0, 2.5)
			return
		m.behaviour = "sweeping"
		mill(m, delta, 7.0, float(m.def.walk) * 1.4)

	# ---------------- desperate ----------------
	func wants_desperate(m: Monster) -> bool:
		return not _pushy(m) and m.hp_frac() < HURT_AT

	func desperate(m: Monster) -> void:
		if m.age_t < float(m.mem.get("rout_until", 0.0)) or m.target == null or not is_instance_valid(m.target):
			return
		BrainRaider.say(m, HIT_LINES, 2.0, true)
		m.burst_left = 0
		m.mem["supp_t"] = 0.0
		if _fixed(m):
			m.mem["cover"] = m.global_position
			_begin_stim(m)
			return
		var threat := m.known_pos if m.known_pos != Vector3.INF else m._target_pos(m.target)
		var c := _far_cover(m, threat)
		if c == Vector3.INF:
			var away := m.global_position - threat
			away.y = 0.0
			c = m.global_position + (away.normalized() if away.length() > 0.1 else Vector3.BACK) * 9.0
		m.mem["cover"] = c
		_set_mode(m, "fallback", 5.5)

	# ---- the leader ----
	func _leader(m: Monster) -> void:
		if leader_alive(m):
			# (King Gnasher's brain names himself the leader of the yard by writing mem.leader)
			var cur := m.mem.get("leader", null) as Monster
			if cur != m:
				m.mem["had_leader"] = true
				m.mem["leader_boss"] = bool(cur.def.get("boss", false))
				_watch_leader(m, cur)
			return
		if m.mem.get("had_leader", false):
			return
		var best: Monster = null
		var guns := 0
		var all := allies(m, 40.0)
		all.append(m)
		for n in all:
			var a := n as Monster
			if a.kind == "gnasher":
				best = a
				guns = 99
				break
			if a.kind != "raider":
				continue
			guns += 1
			if best == null or a.hp_max > best.hp_max or (a.hp_max == best.hp_max and a.get_instance_id() < best.get_instance_id()):
				best = a
		if best == null or guns < 3:
			return
		m.mem["leader"] = best
		m.mem["had_leader"] = true
		m.mem["leader_boss"] = best.kind == "gnasher"
		if best == m:
			if not m.mem.get("is_boss", false) and m.state != "chase":
				# the squad's toughest: a head taller in the hip, a third more to kill, and the one to kill first
				m.mem["is_boss"] = true
				m.hp_max *= 1.3
				m.hp = m.hp_max
				if not m._opts.has("name"):
					m.display_name = "Scrapjaw Boss"
				if m.parts.has("root"):
					(m.parts.root as Node3D).scale *= 1.08
		else:
			_watch_leader(m, best)

	func _watch_leader(m: Monster, l: Monster) -> void:
		if l == m or m.mem.get("_watching", null) == l:
			return
		m.mem["_watching"] = l
		# one connection per (gunner, leader), however often the leader is named again
		var seen: Array = m.mem.get("_watched", [])
		if l.get_instance_id() in seen:
			return
		seen.append(l.get_instance_id())
		m.mem["_watched"] = seen
		var cb := _on_leader_died.bind(m)
		if not l.died.is_connected(cb):
			l.died.connect(cb, CONNECT_ONE_SHOT)

	func _on_leader_died(l: Monster, _info: Dictionary, m: Monster) -> void:
		if not is_instance_valid(m) or m.dead or m.mem.get("leader", null) != l:
			return
		if m.mem.has("break_at"):
			return
		m.mem["leader_boss"] = bool(l.def.get("boss", false))
		m.mem["break_at"] = m.age_t + m.rng.randf_range(0.4, 1.5)

	# The leader is dead: King Gnasher's death breaks every gunner; a squad boss's, about half.
	func _leader_down(m: Monster) -> void:
		m.mem["morale_done"] = true
		var boss: bool = m.mem.get("leader_boss", false)
		if _pushy(m):
			return
		if boss or m.rng.randf() < 0.5:
			m.mem["rout_until"] = m.age_t + (24.0 if boss else 15.0)
			m.mem["broke"] = true
			m.burst_left = 0
			m.cancel_attack()
			BrainRaider.say(m, BREAK_BOSS_LINES if boss else BREAK_LINES, 2.0, true)
			m.become_desperate()
			if not _fixed(m):
				var p := player(m)
				var from := m.known_pos if m.known_pos != Vector3.INF else (p.global_position if p != null else m.global_position + Vector3.FORWARD)
				m._flee(from)
		else:
			BrainRaider.say(m, HOLD_LINES, 2.0)

	func _rout_tick(m: Monster, delta: float) -> void:
		m.burst_left = 0
		if _fixed(m):
			# nowhere to run on a tower: it gets down and stays down
			m.behaviour = "cowering"
			BrainRaider.duck(m, true)
			m.hold(delta)
			BrainRaider.pose(m, "crouch")
			BrainRaider.pose(m, "panic", 0.8)
			return
		BrainRaider.duck(m, false)
		m.behaviour = "BROKEN: running"
		if m.state != "flee" and every(m, "_reflee", 0.8):
			var p := player(m)
			m._flee(m.known_pos if m.known_pos != Vector3.INF else (p.global_position if p != null else m.global_position + Vector3.FORWARD))
		BrainRaider.pose(m, "panic", 0.55)
		if m.state == "flee":
			m.move_to(m.investigate_pos, float(m.def.run) * 1.05, delta)
		else:
			m.hold(delta)

	# Broken and no longer chased: keeps running from the survivor while they are near, then cowers.
	func _routing(m: Monster, delta: float) -> bool:
		if m.age_t >= float(m.mem.get("rout_until", 0.0)):
			return false
		m.target = null
		var p := player(m)
		if _fixed(m):
			_rout_tick(m, delta)
			return true
		if p != null and not p.dead and dist(m, p) < 40.0:
			if every(m, "_reflee", 1.0):
				m._flee(p.global_position)
			m.hold(delta)
		else:
			m.behaviour = "BROKEN: cowering"
			m.hold(delta)
			BrainRaider.pose(m, "crouch", 0.8)
			BrainRaider.pose(m, "panic", 0.7)
		return true

# ==================================================================================================
# PSYCHO: "the dare".
#   unaware     carving at something, hunched; or laughing to itself; or pacing a short line
#   suspicious  goes dead quiet and still (the tell is the silence), THEN laughs and creeps over
#   hunting     sprints in a serpentine. Aimed at down sights it ducks and jinks sideways; when
#               nobody is aiming at it, now and then it stops and DARES you (arms out, 0.9 s: a free
#               shot). The last 4 m it LEAPS: a 0.38 s coil with the blade overhead and a laugh, then
#               it lands where you were standing with an overhead strike (step aside: it stumbles).
#               Every hit it takes makes it faster (up to +30%), laughing higher and twitching more
#   desperate   under 30%: a 0.7 s roar, then 6 s BERSERK: double speed and swing rate, no dodging,
#               cannot be staggered. If it is still alive after that it collapses, spent, for 3 s
#   counter     a heavy hit staggers it early; shoot during the dare or the coil; sidestep the leap;
#               survive the six seconds (or finish it: it is nearly dead) and kill it while spent
# mem keys: act (carve | laugh | pace | wander), pace_a, pace_b, pace_i, sus_t, sus_laughed, rage,
#   aimed, dodge_t, dodge_cd, dodge_dir, taunt_t, taunt_cd, leap_t, leap_cd, leap_air, berserk_until,
#   berserk_done, spent_until, base_dmg
# ==================================================================================================
class Psycho extends MonsterBrain:
	const LEAP_MIN := 2.6
	const LEAP_MAX := 4.6
	const LEAP_WIND := 0.38
	const LEAP_AIR := 0.42
	const RAGE_MAX := 5
	const RAGE_SPEED := 0.06
	const BERSERK_AT := 0.3
	const BERSERK_TIME := 6.0
	const SPENT_TIME := 3.0

	const SUS_LINES := ["I HEAR YOU...", "COME OUT, COME OUT...", "HEHEHE... WHO'S THERE?"]
	const DARE_LINES := ["COME ON! SHOOT ME!", "RIGHT HERE! RIGHT HERE!", "YOU WON'T! YOU WON'T!", "DO IT! DO IT!"]
	const DODGE_LINES := ["MISSED ME!", "TOO SLOW!", "NOPE! NOPE!"]
	const RAGE_LINES := ["FASTER!", "MORE! MORE!", "THAT TICKLES!", "AGAIN! AGAIN!"]
	const LEAP_MISS_LINES := ["HOLD STILL!", "COME BACK!"]
	const BERSERK_LINES := ["HAHAHA! CAN'T STOP ME!", "NOW IT'S A PARTY!", "I CAN'T FEEL ANYTHING!"]
	const SPENT_LINES := ["...so... tired...", "...five more minutes...", "...heh... heh..."]

	func senses(_m: Monster) -> Dictionary:
		return {"sharp": 1.15, "grace": 1.2, "search": 8.0, "desperate": BERSERK_AT}

	func setup(m: Monster) -> void:
		var o := m._opts
		var act := String(o.get("idle", ""))
		if act == "":
			act = "wander"
			if not (m.horde or o.get("rush", false) or o.has("goto") or o.get("siege", false)):
				var r := m.rng.randf()
				act = "carve" if r < 0.4 else ("laugh" if r < 0.7 else "pace")
		m.mem["act"] = act
		m.mem["rage"] = 0
		m.mem["base_dmg"] = m.dmg
		var a := m.rng.randf() * TAU
		m.mem["pace_a"] = m.home + Vector3(cos(a), 0, sin(a)) * 2.2
		m.mem["pace_b"] = m.home - Vector3(cos(a), 0, sin(a)) * 2.2
		m.mem["pace_i"] = 0

	func _laugh(m: Monster, vol: float, pitch: float) -> void:
		SFX.play_3d("psycho_laugh", m.global_position + Vector3.UP * 1.6, vol, pitch, 50.0)

	# ---------------- unaware ----------------
	func idle(m: Monster, delta: float) -> void:
		if _airborne(m) or BrainRaider.clearing(m, delta):
			return
		match String(m.mem.get("act", "wander")):
			"carve":
				m.behaviour = "carving"
				m.hold(delta)
				BrainRaider.pose(m, "crouch", 0.9)
				BrainRaider.pose(m, "carve")
				m.sense_mul = 0.7
				if every(m, "_scr", 1.4):
					m.mem["_scr"] = m.age_t + m.rng.randf_range(0.9, 2.2)
					SFX.play_3d("hit_metal", m.global_position + Vector3.UP * 0.7, -16.0, m.rng.randf_range(0.5, 0.7), 14.0)
			"laugh":
				m.behaviour = "laughing alone"
				m.hold(delta)
				m.rotation.y += sin(m.age_t * 0.5 + float(m.get_instance_id() % 11)) * 0.5 * delta
				if every(m, "_lol", 5.0):
					m.mem["_lol"] = m.age_t + m.rng.randf_range(3.5, 7.5)
					if m.age_t > 1.5:
						_laugh(m, -8.0, m.rng.randf_range(0.8, 1.1))
						m.play_pose("howl", 0.9, 0.55)
			"pace":
				m.behaviour = "pacing"
				var i := int(m.mem.get("pace_i", 0))
				var to: Vector3 = m.mem.pace_a if i % 2 == 0 else m.mem.pace_b
				if flat(m.global_position, to) > 0.9 and m.age_t < float(m.mem.get("pace_t", 6.0)):
					m.move_to(to, float(m.def.walk) * 1.3, delta)
				else:
					m.mem["pace_i"] = i + 1
					m.mem["pace_t"] = m.age_t + 6.0
			_:
				m.behaviour = "prowling"
				m.wander_step(delta)

	# ---------------- suspicious ----------------
	func noticed(m: Monster) -> void:
		m.sense_mul = 1.0
		m.mem["sus_t"] = m.age_t + 1.4
		m.mem["sus_laughed"] = false

	func suspicious(m: Monster, delta: float) -> void:
		if _airborne(m) or BrainRaider.clearing(m, delta):
			return
		if m.age_t < float(m.mem.get("sus_t", 0.0)):
			# the tell is the silence: whatever it was doing, it stops
			m.behaviour = "gone quiet"
			m.hold(delta, m.investigate_pos, 2.5)
			BrainRaider.pose(m, "listen")
			return
		if not m.mem.get("sus_laughed", false):
			m.mem["sus_laughed"] = true
			_laugh(m, -2.0, 0.8)
			m._bark_ex(SUS_LINES, Color(1.0, 0.8, 0.3), "psycho_laugh", 0.75)
			m.play_pose("howl", 0.7, 0.5)
		if m.investigate_pos != Vector3.INF and flat(m.global_position, m.investigate_pos) > 1.6:
			m.behaviour = "creeping over"
			BrainRaider.pose(m, "crouch", 0.45)
			m.move_to(m.investigate_pos, float(m.def.walk) * 1.8, delta)
		else:
			m.behaviour = "looking about"
			m.hold(delta)
			m.rotation.y += delta * 1.6

	func ally_called(m: Monster, c: Dictionary) -> void:
		var k := String(c.kind)
		if k == "bomb":
			var fr = c.get("from", null)
			var from: Monster = (fr as Monster) if is_instance_valid(fr) else null
			if from != null and dist(m, from) < 6.0:
				BrainRaider.warn_clear(m, from.global_position, 1.8)
			return
		if k in ["check", "order_left", "order_right", "leader_dead", "leader_down", "boss_down", "break"]:
			return      # nobody tells a psycho what to do
		if m.stage == "unaware" or m.stage == "suspicious":
			m.awareness = maxf(m.awareness, 0.8)
			m.notice(c.pos)
			m.mem["sus_t"] = minf(float(m.mem.get("sus_t", 0.0)), m.age_t + 0.4)
		elif not m.sees_target:
			m.tell(c.pos)

	# ---------------- hunting ----------------
	func spotted(m: Monster) -> void:
		m.sense_mul = 1.0
		m.mem["taunt_cd"] = m.age_t + m.rng.randf_range(0.5, 1.4)
		m.mem["leap_cd"] = 0.0

	func think(m: Monster, _dt: float) -> void:
		if _berserk(m):
			m.stagger = 0.0
		if m.state != "chase":
			return
		var p := m.target as Player
		m.mem["aimed"] = p != null and m.sees_target and aiming_at(m, p, 8.0)

	func _berserk(m: Monster) -> bool:
		return m.age_t < float(m.mem.get("berserk_until", 0.0))

	func _speed(m: Monster) -> float:
		if _berserk(m):
			return float(m.def.run) * 2.0
		return float(m.def.run) * (1.0 + RAGE_SPEED * float(m.mem.get("rage", 0)))

	func hunt(m: Monster, delta: float) -> void:
		var gp := m.global_position
		if _airborne(m):
			return
		if BrainRaider.clearing(m, delta):
			return
		# berserk runs out: spent
		if m.mem.has("berserk_until") and not m.mem.get("berserk_done", false) and not _berserk(m):
			m.mem["berserk_done"] = true
			m.mem["spent_until"] = m.age_t + SPENT_TIME
			m.mem["rage"] = 0
			m.dmg = float(m.mem.get("base_dmg", m.dmg))
			m._bark_ex(SPENT_LINES, Color(0.8, 0.75, 0.65), "psycho_laugh", 0.5)
		if m.age_t < float(m.mem.get("spent_until", 0.0)):
			m.behaviour = "SPENT"
			m.hold(delta)
			BrainRaider.pose(m, "crouch", 0.9)
			BrainRaider.pose(m, "stunned")
			return
		var berserk := _berserk(m)
		if berserk:
			m.stagger = 0.0
			BrainRaider.pose(m, "charge", 0.45)
			if every(m, "_tw", 0.12):
				m._hflv += Vector3(m.rng.randf_range(-4.0, 4.0), m.rng.randf_range(-7.0, 7.0), m.rng.randf_range(-8.0, 8.0))
		else:
			var rage := int(m.mem.get("rage", 0))
			if rage > 0 and every(m, "_tw", 0.6 - 0.09 * rage):
				m._hflv += Vector3(m.rng.randf_range(-3.0, 3.0), m.rng.randf_range(-6.0, 6.0), m.rng.randf_range(-7.0, 7.0))
		var goal := m.chase_goal()
		var spd := _speed(m)
		if not (m.sees_target or m.lost_t <= float(m.sense.grace)):
			m.behaviour = "to where it saw you"
			if flat(gp, goal) > 1.5:
				m.move_to(goal, spd, delta)
			else:
				m.hold(delta)
			return
		var tp := m._target_pos(m.target)
		var fl := flat(gp, tp)
		var level := absf(tp.y - gp.y) < 2.5
		var p := m.target as Player
		# the taunt: it stops and dares you
		if m.age_t < float(m.mem.get("taunt_t", 0.0)):
			m.behaviour = "DARING YOU"
			m.hold(delta, tp, 8.0)
			BrainRaider.pose(m, "taunt")
			return
		# in reach: swing (twice as often berserk)
		if fl <= float(m.def.reach) and level:
			m.hold(delta, tp, 10.0)
			if m.attack_cd <= 0.0:
				m.behaviour = "swinging"
				var k := 0.5 if berserk else 1.0
				m.start_attack("melee", maxf(0.2, float(m.def.rate) * 0.32 * k), float(m.def.rate) * k)
				if m.rng.randf() < 0.4:
					m.bark(["DIE DIE DIE!", "STAB STAB STAB!", "HOLD STILL!"])
			return
		# the last four metres: the leap
		if fl >= LEAP_MIN and fl <= LEAP_MAX and level and m.is_on_floor() and m.age_t >= float(m.mem.get("leap_cd", 0.0)) and m.attack_cd <= 0.3:
			m.behaviour = "COILING"
			m.mem["leap_cd"] = m.age_t + (2.2 if berserk else m.rng.randf_range(3.0, 4.2))
			m.mem["leap_at"] = tp      # it jumps at where you ARE NOW: move before it lands
			m.start_attack("leap", LEAP_WIND * (0.8 if berserk else 1.0), -1.0, "overhead")
			_laugh(m, 0.0, m.rng.randf_range(1.15, 1.35))
			return
		if berserk:
			m.behaviour = "BERSERK"
			m.move_to(tp, spd, delta)
			return
		# aimed at: duck and jink
		if p != null:
			if m.age_t < float(m.mem.get("dodge_t", 0.0)):
				m.behaviour = "weaving"
				BrainRaider.pose(m, "crouch", 0.85)
				m.move_to(m.mem.get("dodge_to", tp), spd * 1.2, delta)
				return
			if m.mem.get("aimed", false) and fl > 5.0 and m.age_t >= float(m.mem.get("dodge_cd", 0.0)):
				var to := tp - gp
				to.y = 0.0
				var side := to.normalized().cross(Vector3.UP) * (1.0 if m.rng.randf() < 0.5 else -1.0)
				m.mem["dodge_to"] = gp + side * 4.0 + to.normalized() * 2.5
				m.mem["dodge_t"] = m.age_t + 0.38
				m.mem["dodge_cd"] = m.age_t + m.rng.randf_range(1.0, 1.6)
				if m.rng.randf() < 0.3:
					BrainRaider.say(m, DODGE_LINES, 4.0)
				return
			if not m.mem.get("aimed", false) and fl > 9.0 and fl < 22.0 and m.age_t >= float(m.mem.get("taunt_cd", 0.0)):
				m.mem["taunt_cd"] = m.age_t + m.rng.randf_range(6.0, 9.0)
				if m.rng.randf() < 0.6:
					m.mem["taunt_t"] = m.age_t + 0.9
					m.bark(DARE_LINES)
					return
		# the serpentine: never a straight line
		m.behaviour = "serpentine"
		if fl > 5.0:
			var sd := (tp - gp).cross(Vector3.UP).normalized()
			goal += sd * sin(m.state_t * 3.7 + float(m.get_instance_id() % 7)) * minf(4.0, fl * 0.35)
		m.move_to(goal, spd, delta)

	# In the air: the leap carries it, whatever stage it is in by now; it comes down swinging.
	func _airborne(m: Monster) -> bool:
		if not m.mem.get("leap_air", false):
			return false
		m.behaviour = "LEAPING"
		BrainRaider.pose(m, "overhead")
		if m.age_t >= float(m.mem.get("leap_t", 0.0)) or (m.is_on_floor() and m.age_t > float(m.mem.get("leap_t", 0.0)) - LEAP_AIR * 0.45):
			_land(m)
		return true

	func strike(m: Monster, attack: String) -> bool:
		match attack:
			"leap":
				if m.target == null or not is_instance_valid(m.target):
					return true
				var to: Vector3 = m.mem.get("leap_at", m._target_pos(m.target)) - m.global_position
				to.y = 0.0
				var fl := maxf(0.1, to.length())
				var land := clampf(fl - 0.9, 0.5, LEAP_MAX + 1.0)
				m.velocity = to.normalized() * (land / LEAP_AIR) + Vector3.UP * 5.0
				m.mem["leap_air"] = true
				m.mem["leap_t"] = m.age_t + LEAP_AIR + 0.12
				SFX.play_3d("whoosh", m.global_position + Vector3.UP, -6.0, 1.3, 30.0)
				return true
			"berserk":
				m.mem["berserk_until"] = m.age_t + BERSERK_TIME
				m.dmg = float(m.mem.get("base_dmg", m.dmg)) * 0.7      # twice the swings, lighter each
				m.attack_cd = 0.0
				return true
		return false

	# The leap comes down: an overhead strike on whoever is still there.
	func _land(m: Monster) -> void:
		m.mem["leap_air"] = false
		m.velocity.x *= 0.2
		m.velocity.z *= 0.2
		m.attack_cd = float(m.def.rate) * (0.5 if _berserk(m) else 1.0)
		m._atk_t = 0.0
		m._atk_kind = "melee"
		var t := m.target
		var hit := false
		if t != null and is_instance_valid(t):
			var to := m._target_pos(t) - m.global_position
			var fl := Vector2(to.x, to.z).length()
			var fwd := -m.global_transform.basis.z
			if fl <= float(m.def.reach) + 0.2 and absf(to.y) < 2.5 and (fl < 0.5 or fwd.dot(Vector3(to.x, 0, to.z).normalized()) > 0.1):
				hit = true
				if t is Player:
					if (t as Player).in_vehicle == null:
						GameData.take_damage(m.dmg * 1.2, m.display_name, m.global_position)
						(t as Player).trauma = minf(1.0, (t as Player).trauma + 0.35)
				elif t is Monster:
					(t as Monster).take_hit({"dmg": m.dmg * 1.2, "pos": (t as Monster).aim_point(false), "dir": to.normalized(), "source": "monster", "attacker": m, "head_mul": 1.0, "melee": true})
				SFX.play_3d("melee_hit", m.global_position + Vector3.UP, 0.0, 0.9, 30.0)
		if not hit:
			# it came down on nothing: the opening for whoever stepped aside
			m.behaviour = "missed"
			SFX.play_3d("swing_heavy", m.global_position + Vector3.UP, -2.0, 1.0, 25.0)
			if not _berserk(m):
				m.play_pose("stumble", 0.6)
				m.stagger = maxf(m.stagger, 0.55)
				m.attack_cd = maxf(m.attack_cd, 1.2)
				BrainRaider.say(m, LEAP_MISS_LINES, 3.0)

	func hurt(m: Monster, _info: Dictionary, _amount: float, _part: String) -> void:
		if _berserk(m) or (m.windup > 0.0 and m.windup_kind == "berserk"):
			m.stagger = 0.0
			return
		if m.mem.get("berserk_done", false):
			return
		var rage := mini(RAGE_MAX, int(m.mem.get("rage", 0)) + 1)
		m.mem["rage"] = rage
		# it likes it: the laugh climbs with every hit
		if every(m, "_hl", 0.5):
			_laugh(m, -3.0, 0.95 + 0.13 * rage)
		if rage >= 2 and m.rng.randf() < 0.45:
			BrainRaider.say(m, RAGE_LINES, 3.0)
		# a stagger cuts a dare or a dodge short
		m.mem["taunt_t"] = 0.0

	# ---------------- desperate ----------------
	func desperate(m: Monster) -> void:
		if m.mem.has("berserk_until") or m.mem.get("leap_air", false):
			if m.mem.get("leap_air", false):
				m.mem["berserk_until"] = m.age_t + BERSERK_TIME
				m.dmg = float(m.mem.get("base_dmg", m.dmg)) * 0.7
			return
		# the tell: it stops dead, throws its arms wide and howls; then nothing slows it for six seconds
		m.stagger = 0.0
		m.mem["taunt_t"] = 0.0
		m.mem["dodge_t"] = 0.0
		m.start_attack("berserk", 0.7, -1.0, "roar")
		m.behaviour = "GOING BERSERK"
		m.bark(BERSERK_LINES)
		_laugh(m, 4.0, 0.6)
		Combat.flash_light(m.global_position + Vector3.UP * 1.5, Color(1.0, 0.15, 0.1), 5.0, 2.5, 0.7)

	func search(m: Monster, delta: float) -> void:
		if _airborne(m):
			return
		if m.age_t < float(m.mem.get("spent_until", 0.0)):
			m.hold(delta)
			BrainRaider.pose(m, "crouch", 0.9)
			BrainRaider.pose(m, "stunned")
			return
		m.behaviour = "hunting about"
		mill(m, delta, 6.0, float(m.def.walk) * 2.0)
		if every(m, "_sl", 3.5):
			_laugh(m, -6.0, m.rng.randf_range(0.8, 1.0))

# ==================================================================================================
# SUICIDE PSYCHO: "the fuse".
#   unaware     crouched out of the way, giggling to itself (you hear it before you see it)
#   suspicious  creeps toward the place, still giggling
#   hunting     LIGHTS THE FUSE: 0.9 s bent over the vest with sparks and a hiss, a shout, and the
#               raiders near it shout and get clear. Then a dead sprint, straight at you, the beep
#               rising: six seconds on the fuse, and it goes off where it is when they run out (or
#               in your arms, 0.5 s after it gets there, arms flung up)
#   counter     LEGS: any round in the legs drops it to a crawl; the fuse does not stop.
#               KILLED (head, or anything off the vest): it drops the charge, which lies there
#               beeping and goes off when the fuse runs out, on whoever is standing near, its
#               friends included. THE BOMB (a round in the vest from the front, a blast, fire): it goes
#               off at once. Killed before it has lit the fuse, the charge is a dud. Or outrun it.
# mem keys: armed, fuse_end, beep_t, crawl, boomed, no_boom (tells Monster._die the brain does the bang)
# ==================================================================================================
class Bomber extends MonsterBrain:
	const FUSE := 6.0
	const LIGHT_WIND := 0.9
	const CRAWL_SPEED := 1.3
	const BLAST_R := 5.0
	const DROP_R := 4.5

	const LEG_LINES := ["MY LEGS! HAHAHA!", "CRAWLING BOOM! CRAWLING BOOM!"]
	const WARN_LINES := ["BOMBER! GET CLEAR!", "HE DROPPED IT! RUN!", "GET AWAY FROM THAT!"]

	func senses(_m: Monster) -> Dictionary:
		return {"sharp": 1.1, "grace": 1.5, "search": 6.0}

	func setup(m: Monster) -> void:
		m.mem["no_boom"] = true
		m.mem["armed"] = false

	func _giggle(m: Monster, vol: float) -> void:
		SFX.play_3d("psycho_laugh", m.global_position + Vector3.UP * 1.2, vol, m.rng.randf_range(1.45, 1.75), 30.0)

	func _crawl_form(m: Monster) -> bool:
		if not m.mem.get("crawl", false):
			return false
		BrainRaider.pose(m, "crawl")
		m.set_low(m.pose_k("crawl") > 0.6)
		return true

	# The fuse: a rising beep and sparks, and the end of it. True when it has just gone off.
	func _fuse(m: Monster) -> bool:
		if not m.mem.get("armed", false) or m.dead:
			return false
		var left := float(m.mem.get("fuse_end", 0.0)) - m.age_t
		if left <= 0.0:
			_blow(m)
			return true
		if m.age_t >= float(m.mem.get("beep_t", 0.0)):
			var k := clampf(left / FUSE, 0.0, 1.0)
			m.mem["beep_t"] = m.age_t + lerpf(0.09, 0.55, k)
			var at := m.global_position + Vector3.UP * (0.4 if m._low else 1.2)
			SFX.play_3d("beep", at, 0.0, lerpf(2.1, 1.0, k), 45.0)
			if m.lod == 0:
				Combat.flash_light(at - m.global_transform.basis.z * 0.3, Color(1.0, 0.6, 0.2), 3.5, 2.0, 0.08)
				if m.rng.randf() < 0.5:
					Combat.impact(at - m.global_transform.basis.z * 0.25, Vector3.UP, "metal")
		return false

	func _blow(m: Monster) -> void:
		if m.dead or m.mem.get("boomed", false):
			return
		m.mem["boomed"] = true
		m.set_low(false)
		m._detonate()

	# ---------------- unaware / suspicious ----------------
	func idle(m: Monster, delta: float) -> void:
		if _fuse(m):
			return
		if _crawl_form(m):
			m.behaviour = "crawling"
			m.hold(delta)
			return
		if m.horde or m._opts.get("rush", false) or m._opts.has("goto"):
			m.behaviour = "prowling"
			m.wander_step(delta)
		else:
			m.behaviour = "hiding, giggling"
			m.hold(delta)
			BrainRaider.pose(m, "crouch", 0.9)
		if every(m, "_gig", 4.0):
			m.mem["_gig"] = m.age_t + m.rng.randf_range(2.5, 5.5)
			if m.age_t > 1.0 and m._pd < 40.0:
				_giggle(m, -7.0)

	func suspicious(m: Monster, delta: float) -> void:
		if _fuse(m):
			return
		var crawl := _crawl_form(m)
		if m.investigate_pos != Vector3.INF and flat(m.global_position, m.investigate_pos) > 1.6:
			m.behaviour = "creeping over"
			if not crawl:
				BrainRaider.pose(m, "crouch", 0.6)
			m.move_to(m.investigate_pos, CRAWL_SPEED if crawl else float(m.def.walk) * 1.5, delta)
		else:
			m.behaviour = "looking about"
			m.hold(delta)
			m.rotation.y += delta * 1.2
		if every(m, "_gig", 2.5):
			_giggle(m, -5.0)

	func ally_called(m: Monster, c: Dictionary) -> void:
		var k := String(c.kind)
		if k in ["bomb", "check", "order_left", "order_right", "order_push", "leader_dead", "leader_down", "boss_down", "break"]:
			return
		if m.stage == "unaware" or m.stage == "suspicious":
			m.awareness = maxf(m.awareness, 0.8)
			m.notice(c.pos)
		elif not m.sees_target:
			m.tell(c.pos)

	# ---------------- hunting ----------------
	func think(m: Monster, _dt: float) -> void:
		_fuse(m)

	func hunt(m: Monster, delta: float) -> void:
		if _fuse(m):
			return
		var crawl := _crawl_form(m)
		var gp := m.global_position
		if not m.mem.get("armed", false):
			# the tell: bent over the vest, striking the fuse
			m.behaviour = "LIGHTING THE FUSE"
			m.start_attack("light", LIGHT_WIND, -1.0, "" if crawl else "fuse")
			SFX.play_3d("sizzle", gp + Vector3.UP * 1.2, 2.0, 1.5, 45.0)
			Combat.flash_light(gp + Vector3.UP * 1.2 - m.global_transform.basis.z * 0.3, Color(1.0, 0.6, 0.2), 4.0, 2.5, LIGHT_WIND)
			m.call_allies("bomb", 12.0)
			return
		var goal := m.chase_goal()
		var spd := CRAWL_SPEED if crawl else float(m.def.run)
		if m.sees_target or m.lost_t <= float(m.sense.grace):
			var tp := m._target_pos(m.target)
			if flat(gp, tp) <= float(m.def.reach) + (0.2 if crawl else 0.6) and absf(tp.y - gp.y) < 2.5:
				m.behaviour = "HUGGING"
				m.start_attack("boom", 0.5)
				m.bark(Monster.BARKS_BOMBER)
				SFX.play_3d("beep", gp + Vector3.UP * 1.4, 2.0, 2.3, 40.0)
				return
		m.behaviour = "crawling at you, lit" if crawl else "DEAD SPRINT, lit"
		if flat(gp, goal) > 0.8:
			m.move_to(goal, spd, delta)       # straight: no weaving, the fuse is burning
		else:
			m.hold(delta)

	func far(m: Monster, delta: float) -> void:
		if _fuse(m):
			return
		m.move_to(m.chase_goal(), float(m.def.run), delta)

	func search(m: Monster, delta: float) -> void:
		if _fuse(m):
			return
		var crawl := _crawl_form(m)
		m.behaviour = "looking for you, lit"
		mill(m, delta, 5.0, CRAWL_SPEED if crawl else float(m.def.run) * 0.8)

	func strike(m: Monster, attack: String) -> bool:
		match attack:
			"light":
				m.mem["armed"] = true
				m.mem["fuse_end"] = m.age_t + FUSE
				m.mem["beep_t"] = 0.0
				return true
			"boom":
				_blow(m)
				return true
		return false

	# Did that round land in the vest? (the front of the trunk, standing)
	func _bomb_hit(m: Monster, info: Dictionary) -> bool:
		if info.is_empty() or info.get("melee", false) or m._low or not m.parts.has("torso"):
			return false
		var pos: Vector3 = info.get("pos", Vector3.INF)
		if pos == Vector3.INF:
			return false
		var l := (m.parts.torso as Node3D).to_local(pos)
		return l.y > -0.1 and l.y < 0.36 and absf(l.x) < 0.3 and l.z < 0.1

	func _sets_it_off(m: Monster, info: Dictionary) -> bool:
		if info.get("explosive", false) or String(info.get("element", "")) == "fire" or String(info.get("source", "")) == "fire":
			return true
		return _bomb_hit(m, info)

	func hurt(m: Monster, info: Dictionary, _amount: float, part: String) -> void:
		if m.mem.get("boomed", false):
			return
		if _sets_it_off(m, info):
			# a round in the vest, a blast, a flame: it goes off now (deferred: this may be inside another blast)
			var hold := m
			(func() -> void:
				if is_instance_valid(hold) and not hold.dead:
					_blow(hold)).call_deferred()
			return
		if part == "leg" and not m.mem.get("crawl", false):
			m.mem["crawl"] = true
			m.cancel_attack()
			m.play_pose("stumble", 0.4)
			m.bark(LEG_LINES)

	func died(m: Monster) -> void:
		if m.mem.get("boomed", false):
			return
		m.mem["boomed"] = true
		var info: Dictionary = m.mem.get("die_info", {})
		var by: Node = m._player() if m.hurt_by_player else null
		var bd := m.dmg * 0.8
		var at := m.global_position
		if _sets_it_off(m, info) or m.burn_t > 0.0:
			(func() -> void: Combat.explode(at + Vector3.UP * 0.9, DROP_R, bd, by)).call_deferred()
			return
		if not m.mem.get("armed", false):
			return      # never lit: a dud
		# it drops the charge, and the fuse is still burning
		var left := clampf(float(m.mem.get("fuse_end", 0.0)) - m.age_t, 1.2, FUSE)
		var ch := BrainRaider.Charge.new()
		ch.left = left
		ch.total = FUSE
		ch.dmg = bd
		ch.radius = DROP_R
		ch.owner_node = by
		m.get_parent().add_child(ch)
		ch.global_position = at + Vector3.UP * 0.12
		var said := false
		for n in allies(m, 9.0):
			var a := n as Monster
			if a.brain == null or a.kind == "psycho_bomber":
				continue
			BrainRaider.warn_clear(a, at, left + 0.4)
			if not said and a.kind == "raider":
				said = BrainRaider.say(a, WARN_LINES, 2.0, true)

# A dropped charge: lies where the bomber fell, beeping faster, and goes off when the fuse runs out.
class Charge extends Node3D:
	var left := 3.0
	var total := 6.0
	var dmg := 60.0
	var radius := 4.5
	var owner_node: Node = null
	var _beep := 0.0
	var _lamp: OmniLight3D = null

	func _ready() -> void:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.42, 0.1, 0.07)
		mat.roughness = 0.8
		for i in 3:
			var mi := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.035
			cm.bottom_radius = 0.035
			cm.height = 0.26
			cm.radial_segments = 7
			cm.rings = 1
			mi.mesh = cm
			mi.material_override = mat
			mi.rotation.z = PI * 0.5
			mi.position = Vector3(0, 0.04, (i - 1) * 0.075)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
		_lamp = OmniLight3D.new()
		_lamp.light_color = Color(1.0, 0.25, 0.1)
		_lamp.omni_range = 4.0
		_lamp.light_energy = 0.0
		_lamp.position.y = 0.25
		add_child(_lamp)

	func _physics_process(delta: float) -> void:
		left -= delta
		_beep -= delta
		_lamp.light_energy = maxf(0.0, _lamp.light_energy - delta * 14.0)
		if left <= 0.0:
			set_physics_process(false)
			var by: Node = owner_node if owner_node != null and is_instance_valid(owner_node) else null
			Combat.explode(global_position + Vector3.UP * 0.5, radius, dmg, by)
			queue_free()
			return
		if _beep <= 0.0:
			var k := clampf(left / total, 0.0, 1.0)
			_beep = lerpf(0.09, 0.55, k)
			_lamp.light_energy = 2.5
			SFX.play_3d("beep", global_position + Vector3.UP * 0.2, 0.0, lerpf(2.1, 1.0, k), 45.0)
			if randf() < 0.5:
				Combat.impact(global_position + Vector3.UP * 0.15, Vector3.UP, "metal")

# ==================================================================================================
# HAVEN GUARD: Haven's wall. Stationary, ranged, and never a danger to the survivor.
#   unaware   watches from the tower
#   hunting   calls the threat out ("WALKERS ON THE ROAD!") and fires the old two-round bursts. Of
#             everything it can see it shoots whatever is CLOSEST TO THE GATE, not closest to itself
#   It never targets the survivor, never builds awareness of them, and its rounds pass them by
#   (Monster._ranged only hurts a Player it is hostile to: haven never is).
# mem keys: gate, face
# ==================================================================================================
class Guard extends MonsterBrain:
	static var _call_ms := -100000

	func senses(_m: Monster) -> Dictionary:
		return {"grace": 0.5, "search": 1.0}

	func sight_gain(_m: Monster, _p: Player, _d: float) -> float:
		return 0.0

	func heard(_m: Monster, _pos: Vector3, _nkind: String, _dist: float) -> bool:
		return true

	func ally_called(_m: Monster, _c: Dictionary) -> void:
		pass

	func wants_desperate(_m: Monster) -> bool:
		return false

	func _gate(m: Monster) -> Vector3:
		if m.mem.has("gate"):
			return m.mem.gate
		var best := m.home
		var bd := 90.0
		for g: Vector3 in World.GATES:
			var d := flat(g, m.home)
			if d < bd:
				bd = d
				best = g
		m.mem["gate"] = best
		return best

	func _callout(m: Monster, t: Node3D) -> void:
		var tm := t as Monster
		if tm == null or m.lod > 0 or not every(m, "_call_cd", 8.0):
			return
		var now := Time.get_ticks_msec()
		if now - _call_ms < 3000:
			return
		_call_ms = now
		var what := "CONTACT"
		match tm.faction:
			"undead":
				what = "BIG ONE" if tm.def.get("heavy", false) else ("RUNNERS" if tm.kind == "runner" else ("SCREAMER" if tm.kind == "screamer" else "WALKERS"))
			"raider":
				what = "RAIDERS"
			"beast":
				what = "SOMETHING FAST"
			"mech":
				what = "SENTINEL"
			"illuminati":
				what = "SUITS"
		var lines := ["%s AT THE GATE!" % what, "%s ON THE ROAD!" % what, "CONTACT! %s!" % what, "EYES UP! %s!" % what]
		m._bark_ex(lines, Color(0.6, 0.85, 1.0), "raider_shout", m.rng.randf_range(0.7, 0.8))

	func idle(m: Monster, delta: float) -> void:
		m.behaviour = "on the wall"
		m.hold(delta)

	# Watching: it faces out from Haven and sweeps slowly (it used to stand at whatever random
	# angle it spawned with, blind to half the road). mem.face overrides the outward direction.
	func _watch(m: Monster) -> void:
		if not m.mem.has("face"):
			var out := m.home - World.HAVEN
			out.y = 0.0
			m.mem["face"] = atan2(-out.x, -out.z) if out.length() > 3.0 and out.length() < 120.0 else m.rotation.y
		var yaw := float(m.mem.face) + sin(m.age_t * 0.25 + float(m.get_instance_id() % 7)) * 1.0
		m.rotation.y = lerp_angle(m.rotation.y, yaw, 0.35)

	func suspicious(m: Monster, delta: float) -> void:
		m.hold(delta)

	func search(m: Monster, delta: float) -> void:
		m.hold(delta)

	func spotted(m: Monster) -> void:
		if m.target != null and is_instance_valid(m.target):
			_callout(m, m.target)

	func think(m: Monster, _dt: float) -> void:
		if m.target is Player:
			m.give_up()      # never the survivor, whatever happened
			return
		if m.state != "chase":
			if m.lod < 2:
				_watch(m)
			return
		if not m.sees_target and m.lost_t > 3.0:
			m.give_up()
			return
		if not every(m, "_focus_t", 1.2):
			return
		# of what it can see, whatever is nearest the gate
		var gate := _gate(m)
		var gp := m.global_position
		var reach := float(m.def.sight) * 1.2
		var cands: Array = []
		for g in m._enemy_groups():
			for n in m._group(g):
				if not is_instance_valid(n) or not (n is Monster) or not (n as Monster).is_targetable():
					continue
				if gp.distance_to((n as Node3D).global_position) < reach:
					cands.append(n)
		if cands.size() < 2:
			return
		cands.sort_custom(func(a, b) -> bool: return flat((a as Node3D).global_position, gate) < flat((b as Node3D).global_position, gate))
		for i in mini(3, cands.size()):
			var c := cands[i] as Monster
			if c == m.target:
				return
			if m._visibility(c, gp.distance_to(c.global_position)) > 0.0:
				m.target = c
				m.known_pos = c.global_position
				m.last_seen = c.global_position
				m.known_t = m.age_t
				m.sees_target = true
				m.lost_t = 0.0
				m.burst_left = 0
				_callout(m, c)
				return

	func hunt(m: Monster, delta: float) -> void:
		_shoot(m, delta)

	func far(m: Monster, delta: float) -> void:
		_shoot(m, delta)

	func _shoot(m: Monster, delta: float) -> void:
		m._brake(delta)
		var t := m.target as Monster
		if t != null and is_instance_valid(t) and not t.dead:
			m.behaviour = "firing"
			m._ranged(delta)
		else:
			m.behaviour = "on the wall"
