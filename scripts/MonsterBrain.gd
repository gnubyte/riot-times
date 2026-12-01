class_name MonsterBrain
extends RefCounted
# Per-kind monster behaviour. Monster.gd keeps the shared machinery (stages, awareness, knowledge,
# steering, wind-ups, damage, LOD); a brain decides what one kind DOES with it.
#
# ============================== DEVELOPER GUIDE: adding a kind ==============================
#
# 1. WHERE. One brain class per kind, inside its group file: BrainUndead.gd (walker, runner, brute,
#    screamer, bloater), BrainRaider.gd (raider, psycho, psycho_bomber, guard), BrainBeast.gd
#    (werewolf, vampire, boar, deer), BrainBoss.gd (goliath, gaunt, gnasher, exec, chairman, mech).
#    Write `class Runner extends MonsterBrain:` in the group file and add ONE line to that file's
#    `register(reg)`: `reg["runner"] = Runner.new()`. Nothing else is needed: Monster._ready asks
#    MonsterBrain.for_kind(kind). A kind with no entry keeps the old (legacy) brain untouched.
#    A brain is ONE shared, stateless object for every monster of the kind: keep per-monster state
#    in `m.mem` (a Dictionary on the monster), never in member variables of the brain.
#    BrainUndead.Walker is the worked example: read it first.
#
# 2. STAGES. The framework derives `m.stage` and calls you:
#      unaware     idle(m, delta)        every physics tick at LOD 0. Its own business.
#      suspicious  noticed(m) once, then suspicious(m, delta) every tick. It noticed SOMETHING and
#                  looks into m.investigate_pos (a place, not the survivor). Awareness keeps
#                  building while it can see them and falls while it cannot.
#      hunting     spotted(m) once, then hunt(m, delta) every tick. m.target is set. It knows
#                  m.known_pos (where it last saw or heard the quarry) and m.sees_target (line of
#                  sight at the last think). Steer at m.chase_goal(), never at the target directly.
#      searching   lost(m) once, then search(m, delta): it reached known_pos and found nothing.
#                  After sense.search seconds the framework gives up (calmed(m), back to unaware).
#      desperate   desperate(m) ONCE when wants_desperate(m) first returns true (default: health
#                  under sense.desperate); from then on m.desperate stays true and hunt() is still
#                  what runs (the stage reads "desperate" instead of "hunting").
#    Other hooks: setup(m) once at spawn; think(m, dt) every think (0.3 s near, 0.9 / 1.6 s far):
#    put rays and group scans HERE, not in the per-tick functions; hurt(m, info, amount, part) after
#    a hit that did not kill (part = "head" | "leg" | "body"); heard(m, pos, kind, dist) -> true to
#    swallow a noise; ally_called(m, call) when an ally's call reaches it (after its delay);
#    strike(m, attack) -> true when a wind-up you started ends (do the damage here); died(m);
#    far(m, delta) is what runs instead of hunt() beyond 65 m (default: the cheap generic chase);
#    senses(m) returns overrides for the sense profile (see SENSE_DEFAULTS).
#    Every hook has a working default (the generic brain), so start by overriding one.
#
# 3. WHAT YOU MAY CALL ON THE MONSTER (m):
#      m.move_to(pos, speed, delta)     path-follow / steer there (respects the path budget)
#      m.hold(delta, face_pos)          stop, optionally turning to face a point
#      m.wander_step(delta), m.investigate_step(delta), m.legacy_chase(delta)   the generic moves
#      m.chase_goal() -> Vector3        the live target while seen (or within grace), else known_pos
#      m.start_attack(name, windup, cooldown, pose)   roots it, plays `pose` over the wind-up, then
#                                       calls your strike(m, name). m.cancel_attack() aborts.
#      m.set_pose(name, w) / m.play_pose(name, secs, w) / m.clear_pose(name)   see POSES below
#      m.call_allies(kind, radius, pos) allies of its faction hear it 0.5-1.3 s later
#      m.notice(pos)                    become suspicious of a place; m.tell(pos) updates known_pos
#      m._engage(node)                  instant hunting (being shot or touched does this already)
#      m.give_up()                      drop the hunt
#      m.become_desperate()             force the one-shot change yourself (a crippled leg, a dead leader)
#      m.stalking = true                while it shadows the survivor WITHOUT being in "chase": the
#                                       Director's calm timer, the despawn checks and the far-LOD
#                                       skip then treat it as engaged (m.is_engaged(player))
#      m.set_low(true)                  swap to a low collision box (crawling, lying down)
#      m.hp_frac(), m.known_age(), m.fight_t, m.desperate, m.stage, m.state_t, m.age_t, m.rng
#      m.behaviour = "word"             shown by RT_DEBUG_BRAIN; m.sense_mul scales its eyesight
#      m.mute = true                    silences the idle groan loop
#    Static helpers here: player(m), dist(m, p), flat(a, b), aiming_at(m, p), facing_away(m, p),
#    looking_at(m, p), reloading(p), ammo_low(p), sprinting(p), crouched(p), moving(p),
#    in_vehicle(p), near_fire(pos), on_fire(m), allies(m, r), allies_near(m, r), leader_alive(m),
#    every(m, key, secs), los(m, pos), find_cover(m, threat), mill(m, delta, r, speed),
#    signature(p), light_mul(m, p).
#    The survivor can be held: p.hold_begin(m, {slow, prompt, max}) / p.hold_end(m) /
#    p.held_by(m) / p.can_be_held() (see Player.gd "holds": a grab, a pin, a freeze).
#
# 4. POSES (MonsterBodies.POSES, arithmetic in MonsterBodies.pose_biped / pose_quad):
#      bipeds: crawl dead rise feed grab_wind grab bite stunned stumble crouch lean_l lean_r peek
#              howl roar charge taunt sniff listen limp shield panic point groan
#      quadrupeds (boar, deer): charge graze bolt alert paw
#    Poses are cleared by the framework on every stage change: set the ones you want from your
#    per-tick function (set_pose is cheap and idempotent). A wind-up's pose is driven by the
#    wind-up's own progress, so a 2 s tell animates over the whole 2 s.
#
#    Calls: a caller killed before its call is delivered calls nobody (silent kills work). Only
#    monsters WITH a brain receive calls. Legacy raiders and Sentinels do not emit one for their
#    gunfire yet: when the gunner brain exists, call m.call_allies("gunfire", r) from it.
#
# 5. RULES. No new damage without a tell (a wind-up pose and a sound). Respect performance: no
#    rays or group loops per tick; keep moving goals steady (a goal that jumps every tick re-plans
#    the path every tick). Do not rename states: Director, World, Vehicle and the smoke test read
#    m.state ("wander", "investigate", "chase", "flee", "dormant", "guard"). A rusher (Director)
#    is spawned straight into "chase" with target = the survivor and must stay that way.
#
# 6. TESTING. scenes/BrainLab.tscn is the arena (see scripts/BrainLab.gd for every switch):
#      RT_LAB_KINDS=walker RT_LAB_RANGE=10 RT_LAB_SCRIPT="stand:2,crouch:0:-6,sprint:6:0" ...
#    RT_DEBUG_BRAIN=1 (any scene, also the real game) floats a label over every monster: kind,
#    stage, behaviour, awareness, known_pos age, and logs a "BRAIN ..." line on each stage change.
#    RT_BRAIN_OFF=all (or a comma list of kinds) forces the legacy brain for A/B runs.
#    scenes/MonDump.tscn with RT_MON_POSE=<pose> shows one pose on any body.
# ============================================================================================

const FILES := ["BrainUndead", "BrainRaider", "BrainBeast", "BrainBoss"]

const SENSE_DEFAULTS := {
	"sharp": 1.0,        # how fast awareness builds from sight (x 0.35 at the edge of sight .. x 2.0 point blank, per second)
	"touch": 3.5,        # inside this range it notices whatever its facing
	"sus": 0.35,         # awareness at which it becomes suspicious (1.0 = hunting)
	"forget": 0.3,       # awareness lost per second while it cannot see the survivor
	"grace": 1.0,        # seconds after losing sight during which it still knows where they went
	"search": 9.0,       # seconds it searches the last known place before giving up
	"alert_sight": 1.5,  # sight range multiplier once it is hunting
	"desperate": 0.0,    # health fraction under which wants_desperate() fires (0 = never)
}

static var _reg := {}
static var _loaded := false
static var _off := OS.get_environment("RT_BRAIN_OFF")

static func for_kind(kind: String) -> MonsterBrain:
	if not _loaded:
		_loaded = true
		for f: String in FILES:
			var sc = load("res://scripts/%s.gd" % f)
			if sc != null:
				sc.register(_reg)
	if _off == "all" or (_off != "" and kind in _off.split(",")):
		return null
	return _reg.get(kind, null)

# The sense profile of one monster: its DEFS numbers, the defaults above, then the brain's own.
static func sense_for(m: Monster) -> Dictionary:
	var s := SENSE_DEFAULTS.duplicate()
	s["sight"] = float(m.def.sight)
	s["fov"] = float(m.def.fov)
	s["night"] = 1.0 if m.def.get("night_eyes", false) else 0.5
	if m.brain != null:
		s.merge(m.brain.senses(m), true)
	return s

# ================= hooks (override these) =================
func setup(_m: Monster) -> void:
	pass

func senses(_m: Monster) -> Dictionary:
	return {}

func think(_m: Monster, _dt: float) -> void:
	pass

func idle(m: Monster, delta: float) -> void:
	m.wander_step(delta)

func noticed(_m: Monster) -> void:
	pass

func suspicious(m: Monster, delta: float) -> void:
	m.investigate_step(delta)

func spotted(_m: Monster) -> void:
	pass

func hunt(m: Monster, delta: float) -> void:
	m.legacy_chase(delta)

func far(m: Monster, delta: float) -> void:
	m.legacy_chase(delta)

func lost(_m: Monster) -> void:
	pass

func search(m: Monster, delta: float) -> void:
	mill(m, delta, 5.0, float(m.def.walk) * 1.3)

func calmed(_m: Monster) -> void:
	pass

func wants_desperate(m: Monster) -> bool:
	var thr := float(m.sense.get("desperate", 0.0))
	return thr > 0.0 and m.hp_frac() < thr

func desperate(_m: Monster) -> void:
	pass

func hurt(_m: Monster, _info: Dictionary, _amount: float, _part: String) -> void:
	pass

func heard(_m: Monster, _pos: Vector3, _nkind: String, _dist: float) -> bool:
	return false

# call = {kind, pos, from (Monster, may have died since), radius}
func ally_called(m: Monster, c: Dictionary) -> void:
	match m.stage:
		"unaware", "suspicious":
			m.notice(c.pos)
		_:
			if not m.sees_target:
				m.tell(c.pos)

func strike(_m: Monster, _attack: String) -> bool:
	return false

func died(_m: Monster) -> void:
	pass

# Called by the framework whenever m.stage changes; dispatches the one-shots above.
func stage_changed(m: Monster, was: String, now: String) -> void:
	match now:
		"suspicious":
			if was == "unaware":
				noticed(m)
		"hunting", "desperate":
			if was == "unaware" or was == "suspicious":
				spotted(m)
		"searching":
			lost(m)
		"unaware":
			calmed(m)

# ---- perception (override for unusual senses: the Gaunt returns 0 from sight_gain) ----
# Awareness gained per second from seeing the survivor at distance d, 0 when it cannot.
func sight_gain(m: Monster, p: Player, d: float) -> float:
	var sn := m.sense
	var reach := float(sn.sight) * signature(p) * light_mul(m, p)
	if d > reach:
		return 0.0
	if d > float(sn.touch) and not _in_fov(m, p, float(sn.fov) * 0.5):
		return 0.0
	if not m.los_to(p):
		return 0.0
	return float(sn.sharp) * (0.35 + 1.65 * (1.0 - d / reach)) * m.sense_mul

# Can it see its quarry now that it is hunting? (wider, further, no build-up)
func can_see(m: Monster, t: Node3D, d: float) -> bool:
	if not (t is Player):
		return m._visibility(t, d) > 0.0
	var p := t as Player
	var sn := m.sense
	var reach := float(sn.sight) * float(sn.alert_sight) * light_mul(m, p)
	if p.in_vehicle != null:
		reach *= 2.0
	elif p.stance == "crouch":
		reach *= 0.8
	if d > reach:
		return false
	if d > float(sn.touch) and not _in_fov(m, p, minf(180.0, float(sn.fov) * 0.65)):
		return false
	return m.los_to(p)

static func _in_fov(m: Monster, p: Player, half_deg: float) -> bool:
	var to := m._target_pos(p) - m.global_position
	to.y = 0.0
	if to.length() < 0.05:
		return true
	return rad_to_deg((-m.global_transform.basis.z).angle_to(to.normalized())) <= half_deg

# ================= cheap reads =================
static func player(m: Monster) -> Player:
	return m._player()

static func dist(m: Monster, n: Node3D) -> float:
	return m.global_position.distance_to(n.global_position)

static func flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

# How much the survivor stands out: 0.3 crouched and still .. 1.0 walking .. 1.5 sprinting.
static func signature(p: Player) -> float:
	if p.in_vehicle != null:
		return 2.0
	var sp := Vector2(p.velocity.x, p.velocity.z).length()
	if p.stance == "slide":
		return 1.2
	if p.stance == "crouch":
		return 0.4 if sp > 0.6 else 0.3
	if p.sprinting:
		return 1.5
	return 1.0 if sp > 1.2 else 0.8

# Light: the dark halves what most things can see; a torch or a fire gives the survivor away.
static func light_mul(m: Monster, p: Player) -> float:
	var k := 1.0
	var nt := float(m.sense.get("night", 0.5))
	if nt < 1.0:
		if GameData.is_night():
			if p.flashlight.visible:
				k = 1.25
			elif near_fire(p.global_position):
				k = 1.0
			else:
				k = nt
		if m.global_position.y < -4.0:
			k *= 0.7
	return k

static var _fires: Array = []
static var _fires_ms := -100000

# Within r of a burning campfire or barrel (the list is refreshed once a second for everyone).
static func near_fire(pos: Vector3, r := 7.0) -> bool:
	var now := Time.get_ticks_msec()
	if now - _fires_ms > 1000:
		_fires_ms = now
		_fires = (Engine.get_main_loop() as SceneTree).get_nodes_in_group("fires")
	for f in _fires:
		if is_instance_valid(f) and (f as Node3D).global_position.distance_to(pos) < r:
			return true
	return false

# The survivor is aiming down sights at this monster (camera forward within `deg` of it).
static func aiming_at(m: Monster, p: Player, deg := 9.0) -> bool:
	return p.ads_t > 0.5 and looking_at(m, p, deg)

static func looking_at(m: Monster, p: Player, deg := 35.0) -> bool:
	var to := m.aim_point(false) - p.cam.global_position
	if to.length() < 0.1:
		return true
	return (-p.cam.global_transform.basis.z).dot(to.normalized()) > cos(deg_to_rad(deg))

# The survivor has their back to it.
static func facing_away(m: Monster, p: Player) -> bool:
	var to := m.global_position - p.global_position
	to.y = 0.0
	var f := -p.global_transform.basis.z
	return to.length() > 0.1 and f.dot(to.normalized()) < -0.25

static func reloading(p: Player) -> bool:
	return p.act == "reload"

static func ammo_low(p: Player) -> bool:
	return p.vm_mode == "gun" and not p.winst.is_empty() and int(p.winst.get("ammo", 0)) <= maxi(1, int(p._mag_size() * 0.25))

static func sprinting(p: Player) -> bool:
	return p.sprinting

static func crouched(p: Player) -> bool:
	return p.stance == "crouch"

static func moving(p: Player) -> bool:
	return Vector2(p.velocity.x, p.velocity.z).length() > 1.2

static func in_vehicle(p: Player) -> bool:
	return p.in_vehicle != null

static func on_fire(m: Monster) -> bool:
	return m.burn_t > 0.0

# Living monsters of its own faction within r (not itself). A group scan: think-rate only.
static func allies(m: Monster, r: float) -> Array:
	var out := []
	var gp := m.global_position
	for n in m._group(m.faction):
		if n != m and is_instance_valid(n) and not (n as Monster).dead and gp.distance_to((n as Node3D).global_position) < r:
			out.append(n)
	return out

# The same as a count, remembered for a second.
static func allies_near(m: Monster, r := 14.0) -> int:
	if m.age_t - float(m.mem.get("_al_t", -9.0)) > 1.0:
		m.mem["_al_t"] = m.age_t
		m.mem["_al_n"] = allies(m, r).size()
	return int(m.mem.get("_al_n", 0))

# m.mem.leader is whoever this one follows (a brain sets it); true while that monster lives.
static func leader_alive(m: Monster) -> bool:
	var l = m.mem.get("leader", null)
	return l != null and is_instance_valid(l) and not (l as Monster).dead

# True once every `secs` on this monster's clock, per key: a throttle for per-tick functions.
static func every(m: Monster, key: String, secs: float) -> bool:
	if m.age_t < float(m.mem.get(key, 0.0)):
		return false
	m.mem[key] = m.age_t + secs
	return true

# One ray from its eyes to a point (think-rate only).
static func los(m: Monster, pos: Vector3) -> bool:
	return m._has_los(pos)

# A spot within r of the monster that `threat` cannot see (Vector3.INF if none): up to 12 rays,
# so call it from think() with a cooldown, never per tick.
static func find_cover(m: Monster, threat: Vector3, r := 9.0) -> Vector3:
	var space := m.get_world_3d().direct_space_state
	var best := Vector3.INF
	var bd := INF
	var a0 := m.rng.randf() * TAU
	for i in 12:
		var a := a0 + TAU * i / 12.0
		var rr := r * (0.4 if i % 3 == 0 else (0.7 if i % 3 == 1 else 1.0))
		var q := m.global_position + Vector3(cos(a) * rr, 0, sin(a) * rr)
		var ray := PhysicsRayQueryParameters3D.create(threat + Vector3.UP * 1.3, q + Vector3.UP * 1.0, 1 | 2)
		if space.intersect_ray(ray).is_empty():
			continue
		var d := m.global_position.distance_to(q)
		if d < bd:
			bd = d
			best = q
	return best

# Mill about a place: drift between random spots within r of known_pos (a default search).
static func mill(m: Monster, delta: float, r: float, speed: float) -> void:
	var c := m.known_pos if m.known_pos != Vector3.INF else m.global_position
	var to: Vector3 = m.mem.get("_mill", Vector3.INF)
	if to == Vector3.INF or flat(m.global_position, to) < 1.2 or every(m, "_mill_t", 4.0):
		var a := m.rng.randf() * TAU
		var rr := m.rng.randf_range(1.5, r)
		to = c + Vector3(cos(a) * rr, 0, sin(a) * rr)
		m.mem["_mill"] = to
		m.mem["_mill_t"] = m.age_t + m.rng.randf_range(2.5, 4.5)
	m.move_to(to, speed, delta)
