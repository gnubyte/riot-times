class_name BrainBoss
extends MonsterBrain
# The bosses' brains, the frozen board and the machines. One class per kind; register() is the only place a kind is
# switched on. How to write one: the guide at the top of MonsterBrain.gd; the worked example: BrainUndead.Walker.
#
# Every fight here is built the same way: a few moves, each with a tell (a pose, a sound, for the big ones a line),
# each with a counter, and a WINDOW in which the boss is open. A boss with phases is a `Boss` (below): the
# framework calls phase_check, which freezes the fight for a beat (a roar, a pose, a banner, no damage taken)
# and then calls enter_phase. `m.phase` / `m.phases` are plain properties on the monster: the HUD's boss bar
# reads them for its pips.
#
# Hooks this file uses on Monster.gd beyond the guide: brain.absorb(m, info, amount, head) -> amount (weak
# points, armour, the invulnerable beat; set info.note for the damage number's tag) and
# brain.asleep(m, dt, p, pd) -> true to run a kind's own sleep instead of the proximity wake.

static func register(reg: Dictionary) -> void:
	reg["gaunt"] = Gaunt.new()            # "the listener"
	reg["gnasher"] = Gnasher.new()        # "three phases": the minigun, the walk, the club
	reg["exec"] = Exec.new()              # "the cold"
	reg["goliath"] = Goliath.new()        # "three phases": swipes and slams, the club, the charge
	reg["mech"] = Sentinel.new()          # "the walker": scanner, bursts, rockets, a back to get behind
	reg["chairman"] = Chairman.new()      # "three phases": the sweep, the frozen floor, the cross

# ==================================================================================================
# shared tools
# ==================================================================================================
static var _disc: CylinderMesh = null
static var _slab: BoxMesh = null
static var _rod: BoxMesh = null

# The floor under (or just over) a point: Vector3.INF when there is none within reach.
static func floor_at(m: Monster, pos: Vector3, up := 2.5, down := 8.0) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * up, pos + Vector3.DOWN * down, 1 | 2)
	var hit := m.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return Vector3.INF
	return hit.position

# A flat mark painted on the ground that pulses for `secs` and goes: a rocket's circle, a crack about to
# erupt, a band of floor about to freeze. size = (radius, 0) for a disc, (across, along) for a slab.
static func mark(pos: Vector3, size: Vector2, secs: float, col: Color, yaw := 0.0) -> MeshInstance3D:
	var w := Combat.world()
	if w == null:
		return null
	if _disc == null:
		_disc = CylinderMesh.new()
		_disc.top_radius = 1.0
		_disc.bottom_radius = 1.0
		_disc.height = 0.04
		_disc.radial_segments = 28
		_disc.rings = 1
		_slab = BoxMesh.new()
		_slab.size = Vector3(1.0, 0.04, 1.0)
	var mi := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(col.r, col.g, col.b, 0.22)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if size.y <= 0.0:
		mi.mesh = _disc
		mi.scale = Vector3(size.x, 1.0, size.x)
	else:
		mi.mesh = _slab
		mi.scale = Vector3(size.x, 1.0, size.y)
	w.add_child(mi)
	mi.global_position = pos + Vector3.UP * 0.07
	mi.rotation.y = yaw
	# the pulse quickens toward the end: the eye reads "now"
	var tw := mi.create_tween()
	var beats := maxi(2, int(secs / 0.32))
	for i in beats:
		var bt := secs / float(beats)
		tw.tween_property(mat, "albedo_color:a", 0.62, bt * 0.45)
		tw.tween_property(mat, "albedo_color:a", 0.2, bt * 0.55)
	tw.tween_property(mat, "albedo_color", Color(1, 1, 1, 0.85), 0.05)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.3)
	tw.tween_callback(mi.queue_free)
	return mi

# Run f after secs (game time). The callable guards its own monster: see alive().
static func later(m: Monster, secs: float, f: Callable) -> void:
	if m.is_inside_tree():
		m.get_tree().create_timer(maxf(0.01, secs), false).timeout.connect(f)

static func alive(m: Monster) -> bool:
	return is_instance_valid(m) and not m.dead and m.is_inside_tree()

# One round from a gun: the legacy hitscan, plus (pierce) rounds that carry on through thin cover.
static func shoot(m: Monster, from: Vector3, dir: Vector3, reach: float, dmg: float, col: Color, pierce := false) -> void:
	var space := m.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * reach, 1 | 2 | 4 | 32 | 64)
	q.exclude = [m.get_rid()]
	var hit := space.intersect_ray(q)
	var end := from + dir * reach
	if not hit.is_empty():
		end = hit.position
		var c: Object = hit.collider
		if c is Player:
			if m._hostile_to_player():
				GameData.take_damage(dmg, m.display_name, m.global_position)
		elif c is Monster:
			if m._is_enemy(c as Node):
				(c as Monster).take_hit({"dmg": dmg, "pos": hit.position, "dir": dir, "source": "monster", "attacker": m, "head_mul": 1.6})
		elif c != null and c.has_method("take_hit") and c is Node and (c as Node).is_in_group("vehicle"):
			c.call("take_hit", {"dmg": dmg * 0.6, "pos": hit.position, "dir": dir})
		else:
			Combat.impact(hit.position, hit.normal, Combat.surface_of(c))
			if pierce:
				# thin cover (a crate, a door, sheet metal): from a point 0.8 m further on, a ray back
				# finds the far face close by. Inside something thick it finds nothing, or the near face
				var p2: Vector3 = hit.position + dir * 0.8
				var bq := PhysicsRayQueryParameters3D.create(p2, hit.position + dir * 0.02, 1 | 2)
				var back := space.intersect_ray(bq)
				if not back.is_empty() and p2.distance_to(back.position) < 0.7:
					if m.rng.randf() < 0.35:
						Breakable.blast(m.get_tree(), hit.position, 0.7)
					var fq := PhysicsRayQueryParameters3D.create(p2, p2 + dir * reach * 0.5, 1 | 2 | 4 | 32 | 64)
					fq.exclude = [m.get_rid()]
					var h2 := space.intersect_ray(fq)
					end = p2 + dir * reach * 0.5
					if not h2.is_empty():
						end = h2.position
						if h2.collider is Player:
							if m._hostile_to_player():
								GameData.take_damage(dmg * 0.5, m.display_name, m.global_position)
						else:
							Combat.impact(h2.position, h2.normal, Combat.surface_of(h2.collider))
	Combat.tracer(from, end, col)

# The eye's beam along a line: what the line crosses is hit, the survivor once.
static func beam(m: Monster, from: Vector3, dir: Vector3, reach: float, dmg: float) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * reach, 1 | 2 | 4 | 32 | 64)
	q.exclude = [m.get_rid()]
	var hit := m.get_world_3d().direct_space_state.intersect_ray(q)
	var end := from + dir * reach
	if not hit.is_empty():
		end = hit.position
		var c: Object = hit.collider
		if c is Player:
			GameData.take_damage(dmg, m.display_name, m.global_position)
			(c as Player).trauma = minf(1.0, (c as Player).trauma + 0.35)
		elif c is Monster and m._is_enemy(c as Node):
			(c as Monster).take_hit({"dmg": dmg * 1.25, "pos": hit.position, "dir": dir, "source": "monster", "attacker": m, "head_mul": 1.0})
		else:
			Combat.impact(hit.position, hit.normal, Combat.surface_of(c))
	for i in 3:
		Combat.tracer(from, end, Color(1.0, 0.85, 0.35) if i != 1 else Color(0.6, 0.9, 1.0))
	Combat.flash_light(from, Color(1.0, 0.85, 0.4), 7.0, 4.0, 0.2)
	Combat.flash_light(end, Color(0.6, 0.85, 1.0), 4.0, 3.0, 0.2)
	return end

# A melee blow in an arc around `fwd`: the survivor (or the monster it is fighting) inside reach is hit.
static func arc_hit(m: Monster, fwd: Vector3, reach: float, dmg: float, knock: float, min_dot := 0.15, bite := "") -> bool:
	var t := m.target
	if t == null or not is_instance_valid(t):
		return false
	var to := m._target_pos(t) - m.global_position
	var fl := Vector2(to.x, to.z).length()
	if fl > reach or absf(to.y) > 3.0 * maxf(1.0, float(m.def.scale) * 0.6):
		return false
	if fl > 0.5 and fwd.dot(Vector3(to.x, 0, to.z).normalized()) < min_dot:
		return false
	if t is Player:
		var p := t as Player
		if p.in_vehicle != null:
			p.in_vehicle.call("take_hit", {"dmg": dmg, "pos": m.global_position, "dir": to.normalized()})
			GameData.take_damage(dmg * 0.25, m.display_name, m.global_position)
		else:
			GameData.take_damage(dmg, m.display_name, m.global_position, bite)
			var away := Vector3(to.x, 0, to.z).normalized() if fl > 0.1 else fwd
			p.velocity += away * knock + Vector3.UP * minf(6.0, knock * 0.35)
			p.trauma = minf(1.0, p.trauma + 0.4)
		return true
	if t is Monster:
		(t as Monster).take_hit({"dmg": dmg, "pos": (t as Monster).aim_point(false), "dir": to.normalized(), "source": "monster", "attacker": m, "head_mul": 1.0, "melee": true})
		(t as Monster).knockback(to, knock)
		return true
	return false

# White breath, steam, powdered ice: a soft burst.
static func puff(pos: Vector3, dir: Vector3, col: Color, n: int, speed: float, size: float, life: float, spread := 40.0) -> void:
	var w := Combat.world()
	if w != null and not Combat.low_fx():
		Combat._burst(w, pos, dir, col, n, speed, size, life, 0.4, spread)

# Cold that gets into the survivor: slowed for a while, frost creeping in from the edge of the glass.
static func chill(p: Player, secs: float, slow: float) -> void:
	p.daze(secs, {"slow": slow, "ads": true})
	GameData.body_temp = maxf(34.8, minf(GameData.body_temp, 36.3) - 0.9)

static func flat_dir(from: Vector3, to: Vector3) -> Vector3:
	var d := to - from
	d.y = 0.0
	return d.normalized() if d.length() > 0.05 else Vector3.FORWARD

static func yaw_of(d: Vector3) -> float:
	return atan2(-d.x, -d.z)

static func dir_of(yaw: float) -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))

# Where the eye sits (the pendant of the board, else the head).
static func eye_of(m: Monster) -> Vector3:
	if m.parts.has("pendant"):
		return (m.parts.pendant as Node3D).global_position
	return m.global_position + Vector3(0, 1.62 * float(m.def.scale), 0)

# A small emissive lump on a body part (a weak point that glows, a club, a shell of ice).
static func lump(parent: Node3D, mesh: Mesh, pos: Vector3, col: Color, emit: float, alpha := 1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(col.r, col.g, col.b, alpha)
	mat.roughness = 0.35
	if alpha < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emit > 0.0:
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = emit
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.position = pos
	return mi

# The line of light before the eye fires. It swings after the survivor at `rate` (rad/s), LOCKS for the
# last `lock` seconds (it flares white: step off it now), and the beam then goes down the line, not at
# the survivor. With rate 0 it is a fixed line (the Chairman's sweep starts from one).
class Line extends MeshInstance3D:
	var mon: Monster = null
	var until := 0.0
	var lock := 0.35
	var rate := 0.6
	var yaw := 0.0
	var reach := 40.0
	var dir := Vector3.FORWARD
	var mat: StandardMaterial3D = null

	func _init() -> void:
		if BrainBoss._rod == null:
			BrainBoss._rod = BoxMesh.new()
			BrainBoss._rod.size = Vector3(1.0, 1.0, 1.0)
		mesh = BrainBoss._rod
		mat = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.albedo_color = Color(1.0, 0.8, 0.3, 0.35)
		material_override = mat
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	func aim_from(m: Monster, y: float) -> void:
		mon = m
		yaw = y
		_place()

	func _process(dt: float) -> void:
		if not BrainBoss.alive(mon) or mon.age_t > until + 0.05:
			queue_free()
			return
		var left := until - mon.age_t
		var t := mon.target
		if rate > 0.0 and left > lock and t != null and is_instance_valid(t):
			var want := BrainBoss.yaw_of(mon._target_pos(t) - mon.global_position)
			yaw += clampf(wrapf(want - yaw, -PI, PI), -rate * dt, rate * dt)
		var hot := left <= lock
		mat.albedo_color = Color(1.0, 1.0, 0.9, 0.9) if hot else Color(1.0, 0.8, 0.3, 0.3 + 0.15 * sin(mon.age_t * 22.0))
		_place(0.05 if hot else 0.025)

	func _place(thick := 0.025) -> void:
		var from := BrainBoss.eye_of(mon)
		var d := BrainBoss.dir_of(yaw)
		# level in yaw only: the height follows the survivor, so a crouch or a hop is no escape; a step is
		var t := mon.target
		var drop := 0.0
		if t != null and is_instance_valid(t):
			var tp := mon._target_pos(t) + Vector3(0, 1.05, 0)
			var fl := maxf(1.0, Vector2(tp.x - from.x, tp.z - from.z).length())
			drop = (tp.y - from.y) / fl
		dir = (d + Vector3.UP * drop).normalized()
		var span := reach
		global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP).scaled(Vector3(thick, thick, span)), from + dir * span * 0.5)

# ==================================================================================================
# BOSS: the part every phased fight shares.
#   cuts()            the health fractions at which the next phase starts (the fight has cuts + 1 phases)
#   phase_words(ph)   [title, sub, colour] for the banner
#   phase_voice(m, ph), phase_pose()   the roar and the pose of the beat between phases
#   interrupt(m)      drop whatever it was in the middle of
#   enter_phase(m, ph)  the change itself, when the beat ends
#   wound(m, info, amount, head) -> amount   weak points and armour
#   blow(m, attack) -> bool    the kind's strikes (strike() itself handles the beat)
# A hit never carries the health past a cut: the bar stops on the line, the boss takes nothing for the
# length of the beat, and then the next phase starts from there. No phase is ever skipped.
# The charge (Goliath, Gnasher): charge_start / charge_tick, and a wall that answers with a stun.
# mem keys: inv_t, ch_dir, ch_end, ch_spd, ch_t0, ch_stall, stun_t
# ==================================================================================================
class Boss extends MonsterBrain:
	const BEAT := 1.5

	func cuts() -> Array:
		return []

	func phase_words(_ph: int) -> Array:
		return ["", "", Color.WHITE]

	func phase_voice(m: Monster, _ph: int) -> void:
		SFX.play_3d("goliath_roar", m.global_position + Vector3.UP * 2.0, 4.0, 1.0, 120.0)

	func phase_pose() -> String:
		return "roar"

	func interrupt(_m: Monster) -> void:
		pass

	func enter_phase(_m: Monster, _ph: int) -> void:
		pass

	func wound(_m: Monster, _info: Dictionary, amount: float, _head: bool) -> float:
		return amount

	func blow(_m: Monster, _attack: String) -> bool:
		return false

	func setup(m: Monster) -> void:
		m.phases = cuts().size() + 1
		m.phase = 1

	func think(m: Monster, _dt: float) -> void:
		phase_check(m)

	func hurt(m: Monster, _info: Dictionary, _amount: float, _part: String) -> void:
		phase_check(m)

	func far(m: Monster, delta: float) -> void:
		m.move_to(m.chase_goal(), float(m.def.run), delta)

	func immune(m: Monster) -> bool:
		return m.age_t < float(m.mem.get("inv_t", -1.0))

	func stunned(m: Monster) -> bool:
		return m.age_t < float(m.mem.get("stun_t", -1.0))

	func absorb(m: Monster, info: Dictionary, amount: float, head: bool) -> float:
		if immune(m):
			info["note"] = "IMMUNE"
			return 0.0
		amount = wound(m, info, amount, head)
		var c := cuts()
		if m.phase <= c.size():
			var line := m.hp_max * float(c[m.phase - 1]) - 1.0
			if m.hp - amount < line:
				amount = maxf(0.0, m.hp - line)
		return amount

	func phase_check(m: Monster) -> void:
		var c := cuts()
		if m.dead or m.dormant or m.phase > c.size():
			return
		if m.hp_frac() >= float(c[m.phase - 1]):
			return
		m.phase += 1
		m.mem["inv_t"] = m.age_t + BEAT + 0.25
		var p := player(m)
		if p != null and p.held_by(m):
			p.hold_end(m)
		m.cancel_attack()
		interrupt(m)
		if p != null and not p.dead and dist(m, p) < 90.0:
			var w := phase_words(m.phase)
			GameData.banner(String(w[0]), String(w[1]), w[2] as Color)
			phase_voice(m, m.phase)
			p.trauma = minf(1.0, p.trauma + 0.35)
		if Monster.dbg_brain:
			print("BRAIN %s#%d PHASE %d/%d  t=%.1f hp=%.0f%%" % [m.kind, m.get_instance_id() % 10000, m.phase, m.phases, m.age_t, m.hp_frac() * 100.0])
		if m.lod == 0 and m.state == "chase":
			m.behaviour = "phase %d" % m.phase
			m.start_attack("phase", BEAT, maxf(m.attack_cd, 0.8), phase_pose())
		else:
			enter_phase(m, m.phase)

	func strike(m: Monster, attack: String) -> bool:
		if attack == "phase":
			enter_phase(m, m.phase)
			return true
		return blow(m, attack)

	# ---- the charge: a straight line it can barely steer ----
	func charge_start(m: Monster, speed: float, secs: float) -> void:
		m.mem["ch_dir"] = BrainBoss.flat_dir(m.global_position, m.chase_goal())
		m.mem["ch_end"] = m.age_t + secs
		m.mem["ch_spd"] = speed
		m.mem["ch_t0"] = m.age_t
		m.mem["ch_stall"] = 0.0
		m.mem["charging"] = true

	# "" while it runs; then "hit" (it caught the survivor), "wall" (it ran into the world), "spent".
	func charge_tick(m: Monster, delta: float, turn: float, hit_r: float) -> String:
		var dir: Vector3 = m.mem.get("ch_dir", Vector3.FORWARD)
		var spd := float(m.mem.get("ch_spd", 8.0))
		var gp := m.global_position
		var t := m.target
		if t != null and is_instance_valid(t):
			var to := m._target_pos(t) - gp
			to.y = 0.0
			if to.length() > 1.0 and to.normalized().dot(dir) > 0.0:
				var ang := dir.signed_angle_to(to.normalized(), Vector3.UP)
				dir = dir.rotated(Vector3.UP, clampf(ang, -turn * delta, turn * delta))
				m.mem["ch_dir"] = dir
			if t is Player and to.length() < hit_r and absf((t as Player).global_position.y - gp.y) < 3.0:
				return "hit"
		m.velocity.x = dir.x * spd
		m.velocity.z = dir.z * spd
		m._face(dir, delta * 9.0)
		m.set_pose("charge")
		if m.age_t - float(m.mem.get("ch_t0", 0.0)) > 0.25:
			for i in m.get_slide_collision_count():
				var c := m.get_slide_collision(i)
				if c.get_normal().dot(dir) > -0.5:
					continue
				var o := c.get_collider()
				if o is Player:
					return "hit"
				if o is Monster:
					# whatever is in the way goes flying
					var side := dir.cross(Vector3.UP) * (1.0 if m.rng.randf() < 0.5 else -1.0)
					(o as Monster).knockback(dir + side, 16.0)
					(o as Monster).stagger = maxf((o as Monster).stagger, 0.7)
					continue
				if o is RigidBody3D:
					continue
				return "wall"
			var real := m.get_real_velocity()
			if Vector2(real.x, real.z).length() < spd * 0.2:
				m.mem["ch_stall"] = float(m.mem.get("ch_stall", 0.0)) + delta
				if float(m.mem.ch_stall) > 0.35:
					return "wall"
			else:
				m.mem["ch_stall"] = 0.0
		if m.age_t >= float(m.mem.get("ch_end", 0.0)):
			return "spent"
		return ""

	# It ran into the world head first: down on its knees, head hanging, wide open.
	func wall_stun(m: Monster, secs: float) -> void:
		m.mem["charging"] = false
		m.mem["stun_t"] = m.age_t + secs
		m.velocity.x = 0.0
		m.velocity.z = 0.0
		var at := m.global_position - m.global_transform.basis.z * 1.2 * float(m.def.scale)
		SFX.play_3d("slam", at, 5.0, 0.9, 110.0)
		SFX.play_3d("crash", at, 0.0, 0.8, 90.0)
		Combat.impact(at + Vector3.UP * 1.2, m.global_transform.basis.z, "concrete")
		Breakable.blast(m.get_tree(), at, 2.5)
		var p := player(m)
		if p != null and dist(m, p) < 30.0:
			p.trauma = minf(1.0, p.trauma + 0.5)

	func stun_tick(m: Monster, delta: float) -> void:
		m.behaviour = "stunned (open)"
		m.set_pose("stunned")
		m.hold(delta)

# ==================================================================================================
# THE GAUNT: "the listener". It is blind. Light does nothing; noise is everything.
#   unaware     stalks its floor slowly and keeps stopping, head cocked, to listen
#   suspicious  it heard something: the head snaps round, then it glides to the place and stands over it,
#               sniffing. Awareness comes only from the survivor's noise (a sprinting step carries 22 m, a
#               walking one 9, a crouched one 2.5; a shot, a reload, a container are all heard) and drains
#               in silence: a still, silent survivor is passed within arm's reach. A noisemaker, a blast,
#               breaking glass are sounds too: it goes to them
#   hunting     enough noise: it rears and shrieks (the tell), then sprints on all fours to the LAST SOUND
#               and throws a wide blind swipe at that place, and then stops dead and listens again. Every
#               new sound re-aims it; silence lets it go (searching, then back to stalking)
#   desperate   under 30% (its second phase) it shrieks again and again: for 8 s after each shriek it SEES
#               by the echo, hunts the survivor directly and tears through props; then 4.5 s of silence in
#               which it is blind again
#   counter     make your noise, then be somewhere else, quietly: it swipes at where you were and stands
#               listening with its back open (that is the window). Lead it with noisemakers. In the last
#               phase, break line of sight for the 8 s and hit it in the gaps.
# mem keys: sus_t, leg_k, run, listen_t, sw_dir, echo_t, echo_next, rl, tear_t
# ==================================================================================================
class Gaunt extends Boss:
	const ECHO_ON := 8.0
	const ECHO_GAP := 4.5
	const SWIPE_WIND := 0.6
	const SWIPE_DMG := 0.45        # x its damage: a hit you were warned of, not a one-shot

	func cuts() -> Array:
		return [0.3]

	func phase_words(_ph: int) -> Array:
		return ["THE GAUNT SHRIEKS", "It sees by the echo. Hide from the shriek; strike in the silence.", Color(0.85, 0.85, 0.9)]

	func phase_voice(m: Monster, _ph: int) -> void:
		SFX.play_3d("gaunt_shriek", m.global_position + Vector3.UP * 2.0, 6.0, 1.15, 160.0)

	func phase_pose() -> String:
		return "howl"

	func senses(_m: Monster) -> Dictionary:
		return {"grace": 0.0, "forget": 0.1, "search": 6.0, "sus": 0.3}

	func setup(m: Monster) -> void:
		super(m)
		m.mute = true
		m.mem["echo_next"] = 0.0

	# ---- senses: no eyes ----
	func sight_gain(_m: Monster, _p: Player, _d: float) -> float:
		return 0.0

	func echo(m: Monster) -> bool:
		return m.age_t < float(m.mem.get("echo_t", -1.0))

	func can_see(m: Monster, t: Node3D, d: float) -> bool:
		if not (t is Player):
			return d < 9.0
		if m.horde:
			return true
		return echo(m) and d < 45.0 and m.los_to(t as Player)

	func heard(m: Monster, pos: Vector3, nkind: String, d: float) -> bool:
		if nkind == "fire":
			return true
		if m.dormant:
			if not (nkind in ["player", "explosion", "lure", "scream", "vehicle"]):
				return true
			# it sleeps through anything the survivor is not there for (a rocket two floors up)
			if not (Journey.dayone_done() and m._player_close(60.0)):
				return true
			m._wake()
		# how loud it was: the survivor's own noise leaves its radius behind; anything else got here, so
		# it was at least this loud
		var r := d / float(m.def.hearing) + 3.0
		if nkind == "player" or nkind == "vehicle":
			r = maxf(r, Hearing.player_noise)
		_sound(m, pos, nkind, d, r)
		return true

	func _sound(m: Monster, pos: Vector3, nkind: String, d: float, r: float) -> void:
		var eff := maxf(r * float(m.def.hearing), d + 0.5)
		var loud := clampf(1.0 - d / eff, 0.0, 1.0)
		var err := (1.0 - loud) * 2.5
		var at := pos + Vector3(m.rng.randf_range(-err, err), 0, m.rng.randf_range(-err, err))
		var p := player(m)
		var theirs := (nkind == "player" or nkind == "vehicle") and p != null and not p.dead and m._hostile_to_player()
		if m.state == "chase":
			# the newest sound is where it goes: its quarry's, or a noisemaker that pulls it off them
			if m.target is Player and not echo(m):
				m.tell(at)
			return
		if theirs:
			m.awareness = minf(1.2, m.awareness + loud * (1.3 if r >= 20.0 else 0.8) + 0.12)
			if m.awareness >= 1.0:
				m._engage(p)
				m.known_pos = at
				m.last_seen = at
				m.sees_target = false
				return
		else:
			m.awareness = maxf(m.awareness, 0.5)
		m.notice(at)

	func think(m: Monster, dt: float) -> void:
		super(m, dt)
		var p := player(m)
		if p == null or p.dead:
			return
		# a reload is a sound too (the survivor's own noise code does not make one)
		var rl := reloading(p)
		if rl and not m.mem.get("rl", false) and m._hostile_to_player():
			var d := dist(m, p)
			if d < 9.0 * float(m.def.hearing) and absf(p.global_position.y - m.global_position.y) < 5.0:
				_sound(m, p.global_position, "player", d, 9.0)
		m.mem["rl"] = rl
		# the last phase: shriek, see for eight seconds, go blind for four and a half, shriek again
		if m.desperate and m.state == "chase" and m.target is Player and m.windup <= 0.0 and m.stagger <= 0.0 and m.age_t >= float(m.mem.get("echo_next", 0.0)):
			m.mem["echo_next"] = m.age_t + 0.9 + ECHO_ON + ECHO_GAP
			m.behaviour = "shrieking"
			SFX.play_3d("gaunt_shriek", m.global_position + Vector3.UP * 2.0, 6.0, 1.2, 160.0)
			m.start_attack("shriek", 0.9, -1.0, "howl")

	func enter_phase(m: Monster, _ph: int) -> void:
		m.become_desperate()
		m.mem["echo_t"] = m.age_t + ECHO_ON
		m.mem["echo_next"] = m.age_t + ECHO_ON + ECHO_GAP
		m.mem["run"] = true

	func interrupt(m: Monster) -> void:
		m.mem["listen_t"] = 0.0

	# ---- unaware ----
	func idle(m: Monster, delta: float) -> void:
		if fposmod(m.age_t + float(m.get_instance_id() % 9), 9.0) < 3.2:
			_listen(m, delta, "listening")
		else:
			m.behaviour = "stalking"
			m.wander_step(delta)

	func _listen(m: Monster, delta: float, word: String) -> void:
		m.behaviour = word
		m.set_pose("listen")
		m.hold(delta)
		if every(m, "_click", m.rng.randf_range(1.4, 2.6)):
			SFX.play_3d("gaunt_click", m.global_position + Vector3.UP, -6.0, m.rng.randf_range(0.85, 1.1), 40.0)

	# ---- suspicious ----
	func noticed(m: Monster) -> void:
		m.mem["sus_t"] = m.age_t + 0.9
		SFX.play_3d("gaunt_click", m.global_position + Vector3.UP, 0.0, 0.7, 60.0)

	func suspicious(m: Monster, delta: float) -> void:
		var ip := m.investigate_pos
		if m.age_t < float(m.mem.get("sus_t", 0.0)):
			m.behaviour = "head cocked"
			m.set_pose("listen")
			m.hold(delta, ip, 2.5)
			return
		if ip != Vector3.INF and flat(m.global_position, ip) > 2.2:
			m.behaviour = "gliding to the sound"
			m.move_to(ip, float(m.def.walk) * 1.7, delta)
		else:
			m.behaviour = "sniffing the spot"
			m.set_pose("sniff")
			m.hold(delta)
			m.rotation.y += delta * 0.5

	func calmed(m: Monster) -> void:
		m.mem["run"] = false
		if not m.horde:
			m.home = m.global_position

	# ---- hunting ----
	func hunt(m: Monster, delta: float) -> void:
		if not (m.target is Player):
			m.behaviour = "tearing at it"
			m.legacy_chase(delta)
			return
		var p := m.target as Player
		var gp := m.global_position
		if m.known_pos == Vector3.INF:
			m.tell(p.global_position)      # sent by the Director: it was told where
		if m.age_t < float(m.mem.get("listen_t", 0.0)) and not echo(m):
			_listen(m, delta, "listening (open)")
			return
		var reach := float(m.def.reach)
		if echo(m) or m.horde:
			m.behaviour = "sees by the echo"
			m.mem["run"] = true
			m.mem["leg_k"] = m.known_t
			var tp := m.chase_goal()
			if flat(gp, tp) <= reach - 0.5:
				_swipe(m, tp, 0.5)
			else:
				m.move_to(tp, float(m.def.run) * 0.8, delta)
				if every(m, "tear_t", 0.4):
					Breakable.blast(m.get_tree(), gp - m.global_transform.basis.z * 1.6, 2.4)
			return
		# a new sound while it stood: the rear and the shriek before the sprint
		if float(m.mem.get("leg_k", -9.0)) != m.known_t and not m.mem.get("run", false):
			m.mem["leg_k"] = m.known_t
			m.behaviour = "heard you"
			SFX.play_3d("gaunt_shriek", gp + Vector3.UP * 2.0, 3.0, 1.35, 120.0)
			m.start_attack("rear", 0.8, -1.0, "roar")
			return
		m.mem["leg_k"] = m.known_t
		var goal := m.known_pos
		var pp := p.global_position
		var bump := flat(gp, pp) < 2.6 and absf(pp.y - gp.y) < 2.5
		if bump or flat(gp, goal) < 2.8:
			_swipe(m, pp if bump else goal, SWIPE_WIND)
			return
		m.behaviour = "sprinting at the sound"
		m.move_to(goal, float(m.def.run), delta)

	func search(m: Monster, delta: float) -> void:
		if m.mem.get("run", false) and m.attack_cd <= 0.0:
			_swipe(m, m.known_pos if m.known_pos != Vector3.INF else m.global_position, SWIPE_WIND)
			return
		_listen(m, delta, "listening (open)")

	func _swipe(m: Monster, at: Vector3, wind: float) -> void:
		m.behaviour = "blind swipe"
		m.mem["sw_dir"] = BrainBoss.flat_dir(m.global_position, at) if flat(m.global_position, at) > 0.4 else -m.global_transform.basis.z
		SFX.play_3d("zombie_attack", m.global_position + Vector3.UP * 1.5, 2.0, 0.6, 50.0)
		m.start_attack("swipe", wind, 1.2, "grab_wind")

	func blow(m: Monster, attack: String) -> bool:
		match attack:
			"rear":
				m.mem["run"] = true
				return true
			"shriek":
				m.mem["echo_t"] = m.age_t + ECHO_ON
				m.mem["run"] = true
				var p := player(m)
				if p != null and dist(m, p) < 40.0:
					p.trauma = minf(1.0, p.trauma + 0.3)
				return true
			"swipe":
				var fwd: Vector3 = m.mem.get("sw_dir", -m.global_transform.basis.z)
				SFX.play_3d("swing_heavy", m.global_position + Vector3.UP * 1.5, 2.0, 0.7, 40.0)
				var got := BrainBoss.arc_hit(m, fwd, float(m.def.reach) + 0.6, m.dmg * SWIPE_DMG, 9.0, -0.15)
				Breakable.blast(m.get_tree(), m.global_position + fwd * 2.0, 2.6)
				m.mem["run"] = false
				if not echo(m):
					# it hit nothing it can name: it stands and listens, and that is the opening
					m.mem["listen_t"] = m.age_t + (2.0 if got else 2.4)
				return true
		return false

	func wound(m: Monster, info: Dictionary, amount: float, _head: bool) -> float:
		# caught listening after a swipe at nothing: it never heard the blow coming
		if m.age_t < float(m.mem.get("listen_t", 0.0)) and not echo(m):
			info["note"] = "OPEN"
			return amount * 1.5
		return amount

# ==================================================================================================
# KING GNASHER: three phases.
#   unaware / suspicious   on his throne; he does not come down to look
#   P1  THE THRONE. He stays up there with the minigun. Tell: the barrels spin up (a rising whine, the gun
#       shaking, "SPINNING UP!"), then a long burst that SWEEPS across the yard from one side to the
#       other. Two bursts and the gun is too hot: he ducks behind the throne plate (or kneels where he is)
#       for 4.5 s to let it cool: the window. Between bursts he shouts orders ("LEFT SIDE!", "RIGHT
#       SIDE!", "PUSH HIM!") that his gunners hear as calls order_left / order_right / order_push.
#       counter: cross the sweep or put cover between you; move up or shoot while he cools (x1.5 then)
#   P2  (60%) THE WALK. He comes down, firing shorter bursts from the hip that follow you; a stomp if you
#       stand close (leg up, servo whine, "BACK OFF!": step back), and a wave of psychos answers his roar.
#       Three bursts and he kneels to vent the gun in the open (2.8 s).
#       counter: keep 6 m+ off him, kill the psychos first, unload when he kneels
#   P3  (25%) THE CLUB. The gun is dry: he swings it, and charges like a brute (a roar, head down, a
#       straight line he can barely steer). A wall, a wreck or the throne stops him cold: stunned 2.8 s.
#       counter: stand in front of something solid and step aside
#   death: every raider within 80 m hears leader_dead and breaks (the raider brains answer it)
# mem keys: act, act_t, heat, next_burst, n, bt, sw_yaw, sw_side, cover, charging, ch_cd, + Boss
# ==================================================================================================
class Gnasher extends Boss:
	const ORDERS := [["order_left", "LEFT SIDE! GET ON HIS LEFT!"], ["order_right", "RIGHT SIDE! FLANK HIM!"], ["order_push", "PUSH HIM! PUSH HIM!"]]

	func cuts() -> Array:
		return [0.6, 0.25]

	func phase_words(ph: int) -> Array:
		if ph == 2:
			return ["THE KING STANDS", "He is coming down. Keep your distance: he stomps.", Color(1.0, 0.55, 0.25)]
		return ["THE GUN RUNS DRY", "He will charge. Put something solid behind you.", Color(1.0, 0.35, 0.25)]

	func phase_voice(m: Monster, ph: int) -> void:
		SFX.play_3d("raider_shout", m.global_position + Vector3.UP * 2.0, 6.0, 0.55, 120.0)
		m.bark(["GET OFF MY THRONE? FINE. I'LL COME TO YOU!", "BOYS! SKIN HIM!"] if ph == 2 else ["DRY?! THEN I'LL BEAT YOU TO DEATH WITH IT!", "COME HERE!"])

	func senses(_m: Monster) -> Dictionary:
		return {"sharp": 1.2, "grace": 2.5, "search": 12.0}

	func setup(m: Monster) -> void:
		super(m)
		m.mem["act"] = ""
		m.mem["heat"] = 0

	func think(m: Monster, dt: float) -> void:
		super(m, dt)
		# the yard's raiders follow him (the raider brains read mem.leader)
		if every(m, "_lead", 3.0):
			for a in allies(m, 55.0):
				var am := a as Monster
				if am.kind != "gnasher" and not leader_alive(am):
					am.mem["leader"] = m
		# somewhere to cool the gun: one cover search per cooling
		if String(m.mem.get("act", "")) == "cool" and m.phase == 1 and not m.mem.has("cover"):
			var p := player(m)
			m.mem["cover"] = find_cover(m, p.global_position, 6.0) if p != null else Vector3.INF

	func interrupt(m: Monster) -> void:
		m.mem["act"] = ""
		m.mem["charging"] = false
		m.mem["heat"] = 0

	func enter_phase(m: Monster, ph: int) -> void:
		m.mem["next_burst"] = m.age_t + 1.0
		if ph == 2:
			m.call_allies("order_push", 55.0, m.known_pos)
			_wave(m, 3)
		else:
			m.mem["ch_cd"] = m.age_t + 0.6
			if m.parts.has("muzzle"):
				# the belt hangs empty: no more muzzle to speak of
				Combat.impact((m.parts.muzzle as Node3D).global_position, Vector3.UP, "metal")

	func _wave(m: Monster, n: int) -> void:
		var w := m.get_parent()
		if w == null or not w.has_method("spawn_monster"):
			return
		var have := 0
		for a in allies(m, 60.0):
			if (a as Monster).kind == "psycho":
				have += 1
		var p := player(m)
		for i in clampi(4 - have, 0, n):
			var a2 := m.rng.randf() * TAU
			var f := BrainBoss.floor_at(m, m.home + Vector3(cos(a2) * 14.0, 0, sin(a2) * 14.0), 4.0, 12.0)
			if f == Vector3.INF:
				continue
			var ps = w.call("spawn_monster", "psycho", f + Vector3.UP * 0.3, maxi(1, m.level - 2), {"leash": 60.0})
			if ps != null and p != null:
				(ps as Monster).call_deferred("_engage", p)
		SFX.play_3d("psycho_laugh", m.global_position + Vector3.UP * 2.0, 4.0, 0.9, 90.0)

	# ---- unaware / suspicious: the throne ----
	func idle(m: Monster, delta: float) -> void:
		m.behaviour = "on his throne"
		if flat(m.global_position, m.home) > 1.6:
			m.move_to(m.home, float(m.def.walk), delta)
		else:
			m.hold(delta)

	func noticed(m: Monster) -> void:
		m.bark(["WHO'S OUT THERE?!", "EYES UP, YOU MAGGOTS!"])
		m.call_allies("heard", 45.0, m.investigate_pos)

	func suspicious(m: Monster, delta: float) -> void:
		m.behaviour = "who's there"
		m.hold(delta, m.investigate_pos, 3.0)

	func spotted(m: Monster) -> void:
		m.mem["next_burst"] = m.age_t + 0.8
		m.call_allies("found", 55.0, m.known_pos)

	func search(m: Monster, delta: float) -> void:
		m.behaviour = "where did he go"
		if m.phase == 1:
			idle(m, delta)
		else:
			mill(m, delta, 5.0, float(m.def.walk) * 1.3)

	# ---- hunting ----
	func hunt(m: Monster, delta: float) -> void:
		if stunned(m):
			stun_tick(m, delta)
			return
		if not (m.target is Player):
			m.behaviour = "gunning it down"
			m.legacy_chase(delta)
			return
		if m.phase >= 3:
			_club(m, delta)
			return
		var gp := m.global_position
		var tp := m._target_pos(m.target)
		var d := gp.distance_to(tp)
		var act := String(m.mem.get("act", ""))
		var walking := m.phase == 2
		match act:
			"spin":
				m.behaviour = "spinning up"
				m.hold(delta, tp, 5.0)
				m.set_pose("crouch", 0.35)
				if m.age_t >= float(m.mem.act_t):
					m.mem["act"] = "burst"
					m.mem["n"] = 20 if walking else 32
					m.mem["bt"] = 0.0
					var side := 1.0 if m.rng.randf() < 0.5 else -1.0
					m.mem["sw_side"] = side
					m.mem["sw_yaw"] = BrainBoss.yaw_of(tp - gp)
					Hearing.emit_noise(gp, 45.0, "gunfire", false)
					m.call_allies("gunfire", 45.0)
				return
			"burst":
				_burst(m, delta, tp, d, walking)
				return
			"cool":
				_cool(m, delta, tp, walking)
				return
		# between bursts
		if walking and flat(gp, tp) < 4.6 and m.special_cd <= 0.0:
			m.special_cd = 6.0
			m.behaviour = "stomp"
			m.bark(["BACK OFF!", "GET OFF ME!"])
			SFX.play_3d("mech_servo", gp + Vector3.UP * 1.5, 2.0, 1.2, 60.0)
			m.start_attack("stomp", 0.9)
			return
		if every(m, "_order", 9.0) and m.sees_target:
			var o: Array = ORDERS[m.rng.randi() % ORDERS.size()]
			m.bark([String(o[1])])
			m.call_allies(String(o[0]), 55.0, tp)
		if m.sees_target and d < 48.0 and m.age_t >= float(m.mem.get("next_burst", 0.0)):
			m.mem["act"] = "spin"
			m.mem["act_t"] = m.age_t + (0.6 if walking else 0.95)
			SFX.play_3d("mech_servo", gp + Vector3.UP * 1.6, 3.0, 1.5, 80.0)
			SFX.play_3d("rack", gp + Vector3.UP * 1.6, 2.0, 0.7, 60.0)
			if m.rng.randf() < 0.5:
				m.bark(["SPINNING UP!", "EAT THIS!", "DANCE!"])
			return
		if walking:
			m.behaviour = "walking you down"
			if not m.sees_target or d > 13.0:
				m.move_to(m.chase_goal(), float(m.def.walk) * 1.4, delta)
			else:
				m.hold(delta, tp, 5.0)
		else:
			m.behaviour = "on his throne, gun up"
			if flat(gp, m.home) > 1.8:
				m.move_to(m.home, float(m.def.run), delta)
			else:
				m.hold(delta, m.chase_goal(), 5.0)

	func _burst(m: Monster, delta: float, tp: Vector3, d: float, walking: bool) -> void:
		var gp := m.global_position
		var total := 20.0 if walking else 32.0
		var left := int(m.mem.get("n", 0))
		var k := 1.0 - float(left) / total
		# P1: the line of fire starts wide of the survivor and sweeps across them; it follows them only
		# slowly. P2: from the hip, loose, tracking
		var base := float(m.mem.get("sw_yaw", 0.0))
		var want := BrainBoss.yaw_of(tp - gp)
		base += clampf(wrapf(want - base, -PI, PI), -delta * (1.1 if walking else 0.25), delta * (1.1 if walking else 0.25))
		m.mem["sw_yaw"] = base
		var yaw := base + (0.0 if walking else float(m.mem.get("sw_side", 1.0)) * lerpf(-0.24, 0.24, k))
		var fdir := BrainBoss.dir_of(yaw)
		m.behaviour = "firing from the hip" if walking else "sweeping the yard"
		if walking and d > 9.0:
			m.move_to(tp, float(m.def.walk), delta)
			m._face(fdir, delta * 8.0)
		else:
			m.hold(delta, gp + fdir * 5.0, 9.0)
		m.mem["bt"] = float(m.mem.get("bt", 0.0)) - delta
		if float(m.mem.bt) > 0.0:
			return
		m.mem["bt"] = 0.085
		m.mem["n"] = left - 1
		var muzzle := gp + Vector3(0, 1.5 * float(m.def.scale), 0)
		if m.parts.has("muzzle"):
			muzzle = (m.parts.muzzle as Node3D).global_position
		var fl := maxf(2.0, flat(gp, tp))
		var drop := (tp.y + 1.05 - muzzle.y) / fl
		var sp := deg_to_rad(3.6 if walking else 1.3)
		var dir := (fdir + Vector3.UP * drop).normalized().rotated(Vector3.UP, m.rng.randf_range(-sp, sp))
		dir.y += m.rng.randf_range(-sp, sp) * 0.6
		BrainBoss.shoot(m, muzzle, dir.normalized(), 60.0, m.dmg * 0.8, Color(1.0, 0.6, 0.35))
		Combat.flash_light(muzzle, Color(1.0, 0.7, 0.35), 5.0, 2.0)
		SFX.play_3d("shot_lmg", muzzle, -1.0, m.rng.randf_range(0.95, 1.1), 120.0)
		if left - 1 <= 0:
			var heat := int(m.mem.get("heat", 0)) + 1
			m.mem["heat"] = heat
			if heat >= (3 if walking else 2):
				m.mem["act"] = "cool"
				m.mem["act_t"] = m.age_t + (2.8 if walking else 4.5)
				m.mem.erase("cover")
				m.bark(["GUN'S HOT! COVER ME!", "COOKING! KEEP HIM BUSY!"])
				SFX.play_3d("sizzle", muzzle, 4.0, 0.8, 60.0)
				m.call_allies("order_push", 55.0, tp)
			else:
				m.mem["act"] = ""
				m.mem["next_burst"] = m.age_t + m.rng.randf_range(1.0, 1.6)

	func _cool(m: Monster, delta: float, tp: Vector3, walking: bool) -> void:
		m.behaviour = "cooling the gun (open)"
		var cover: Vector3 = m.mem.get("cover", Vector3.INF)
		if not walking and cover != Vector3.INF and flat(m.global_position, cover) > 0.9:
			m.move_to(cover, float(m.def.run), delta)
		else:
			m.set_pose("crouch")
			m.hold(delta, tp, 2.0)
		if every(m, "_steam", 0.5) and m.parts.has("muzzle"):
			BrainBoss.puff((m.parts.muzzle as Node3D).global_position, Vector3.UP, Color(0.8, 0.8, 0.82, 0.6), 6, 1.6, 0.35, 1.0)
		if m.age_t >= float(m.mem.act_t):
			m.mem["act"] = ""
			m.mem["heat"] = 0
			m.mem["next_burst"] = m.age_t + 0.6

	# ---- P3: the gun as a club ----
	func _club(m: Monster, delta: float) -> void:
		var gp := m.global_position
		if m.mem.get("charging", false):
			m.behaviour = "charging"
			match charge_tick(m, delta, 0.55, 2.0):
				"hit":
					m.mem["charging"] = false
					BrainBoss.arc_hit(m, m.mem.ch_dir as Vector3, 3.2, m.dmg * 3.6, 13.0, -1.0)
					SFX.play_3d("melee_hit", gp + Vector3.UP, 4.0, 0.7, 50.0)
					m.stagger = maxf(m.stagger, 0.5)
					m.mem["ch_cd"] = m.age_t + 5.0
				"wall":
					wall_stun(m, 2.8)
					m.mem["ch_cd"] = m.age_t + 6.0
				"spent":
					m.mem["charging"] = false
					m.mem["ch_cd"] = m.age_t + 3.5
					m.play_pose("stumble", 0.7)
					m.stagger = maxf(m.stagger, 0.6)
			return
		var tp := m.chase_goal()
		var fl := flat(gp, tp)
		if m.sees_target and fl > 6.0 and fl < 24.0 and m.age_t >= float(m.mem.get("ch_cd", 0.0)):
			m.mem["ch_cd"] = m.age_t + 9.0
			m.behaviour = "winding up a charge"
			m.bark(["RRRAAAAGH!", "I'LL BREAK YOU!"])
			SFX.play_3d("brute_roar", gp + Vector3.UP * 2.0, 5.0, 1.1, 110.0)
			m.start_attack("charge", 1.0, -1.0, "roar")
			return
		if m.sees_target and fl <= float(m.def.reach) + 0.6:
			m.hold(delta, tp, 8.0)
			if m.attack_cd <= 0.0:
				m.behaviour = "club swing"
				SFX.play_3d("swing_heavy", gp + Vector3.UP * 1.6, 0.0, 0.8, 40.0)
				m.start_attack("club", 0.7, 1.7, "grab_wind")
			return
		m.behaviour = "coming with the club"
		m.move_to(tp, float(m.def.run) * 1.15, delta)

	func blow(m: Monster, attack: String) -> bool:
		match attack:
			"charge":
				charge_start(m, 8.5, 2.4)
				return true
			"club":
				if BrainBoss.arc_hit(m, -m.global_transform.basis.z, float(m.def.reach) + 1.2, m.dmg * 3.0, 8.0, 0.1):
					SFX.play_3d("melee_hit", m.global_position + Vector3.UP, 2.0, 0.8, 40.0)
				return true
		return false       # "stomp" falls through to the legacy stomp

	func wound(m: Monster, info: Dictionary, amount: float, _head: bool) -> float:
		if stunned(m) or String(m.mem.get("act", "")) == "cool":
			info["note"] = "OPEN"
			return amount * 1.5
		return amount

	func died(m: Monster) -> void:
		# the caller is dead, so a normal call would reach nobody: this one is delivered by hand
		var at := m.global_position
		for a in allies(m, 80.0):
			var am := a as Monster
			if am.brain == null:
				continue
			var c := {"kind": "leader_dead", "pos": at, "from": m, "radius": 80.0}
			am.get_tree().create_timer(am.rng.randf_range(0.4, 1.3), false).timeout.connect(func() -> void:
				if BrainBoss.alive(am) and not am.dormant:
					am.brain.ally_called(am, c))

# ==================================================================================================
# FROZEN EXECUTIVE: "the cold".
#   unaware     frozen in its shell. Close in and the shell CRACKS (a rising crackle, the eyes light
#               through the ice) for 1.8 s before it steps out: back off in that time and it settles
#   hunting     it walks. It never runs. Three things to read:
#               the EYE: a rising whine and a line of light that swings after you, then flares white and
#                 LOCKS for a third of a second before the beam goes down it: step off the line
#               the BREATH: within 5 m its head goes back (a hiss), then a cone of frost: slowed for
#                 2.6 s and frost on the glass. Back out of the cone while it inhales
#               the ARMOUR: a shell of ice takes most of every hit until it has soaked a few rounds or
#                 one heavy blow, then it SHATTERS (and staggers it). Leave it alone for 4.5 s and it
#                 re-forms: keep the pressure on. Fire goes straight through it and melts it
#   desperate   under 30% it calls the others out of their shells, and close up it reaches for you
#               (arms spread, "HOLD STILL."): caught, you are frozen solid for 1.7 s (melee breaks it)
#   counter     break the armour and keep hitting; sidestep the locked line; stay out of arm's reach
# mem keys: crack_t, ice, ice_max, ice_t, shell, line, frz
# ==================================================================================================
class Exec extends MonsterBrain:
	static var _shell_mesh: SphereMesh = null

	func senses(_m: Monster) -> Dictionary:
		return {"sharp": 0.9, "grace": 1.5, "search": 8.0, "desperate": 0.3}

	func setup(m: Monster) -> void:
		m.mem["ice_max"] = m.hp_max * 0.14
		m.mem["ice"] = m.hp_max * 0.14
		m.mem["ice_t"] = -99.0
		if _shell_mesh == null:
			_shell_mesh = SphereMesh.new()
			_shell_mesh.radius = 0.5
			_shell_mesh.height = 1.0
			_shell_mesh.radial_segments = 10
			_shell_mesh.rings = 5
		if m.parts.has("torso"):
			var sh := BrainBoss.lump(m.parts.torso as Node3D, _shell_mesh, Vector3(0, 0.26, -0.01), Color(0.7, 0.9, 1.0), 0.25, 0.42)
			sh.scale = Vector3(0.52, 0.66, 0.4)
			sh.visible = false
			m.mem["shell"] = sh

	# the sleep in the ice: crack first, then wake
	func asleep(m: Monster, _dt: float, p: Player, pd: float) -> bool:
		return BrainBoss.thaw(m, p, pd, 1.8)

	func think(m: Monster, _dt: float) -> void:
		var sh = m.mem.get("shell", null)
		var pool := float(m.mem.get("ice", 0.0))
		if pool <= 0.0 and m.burn_t <= 0.0 and m.age_t - float(m.mem.get("ice_t", 0.0)) > 4.5:
			# left alone: the armour grows back
			pool = float(m.mem.ice_max)
			m.mem["ice"] = pool
			if m.lod == 0:
				SFX.play_3d("freeze_crack", m.global_position + Vector3.UP * 1.3, -4.0, 1.7, 30.0)
				BrainBoss.puff(m.aim_point(false), Vector3.UP, Color(0.85, 0.95, 1.0, 0.7), 10, 1.2, 0.3, 0.7)
		if sh != null and is_instance_valid(sh):
			(sh as Node3D).visible = pool > 0.0 and m._ice == null

	func absorb(m: Monster, info: Dictionary, amount: float, _head: bool) -> float:
		if m._ice != null:
			return amount          # still in the block (the old rule: it soaks most of the first hit)
		m.mem["ice_t"] = m.age_t
		var pool := float(m.mem.get("ice", 0.0))
		if pool <= 0.0:
			return amount
		var fire := String(info.get("element", "")) == "fire"
		var heavy: bool = info.get("explosive", false) or info.get("stun", false) or amount >= m.hp_max * 0.1
		if fire or heavy:
			pool = 0.0
		else:
			pool -= amount
		m.mem["ice"] = pool
		if pool <= 0.0:
			_shatter(m)
			return amount * (1.0 if fire else 0.6)
		info["note"] = "ICE"
		return amount * 0.3

	func _shatter(m: Monster) -> void:
		var at := m.aim_point(false)
		SFX.play_3d("freeze_crack", at, 3.0, 1.1, 60.0)
		SFX.play_3d("glass", at, -4.0, 1.3, 40.0)
		Combat.blood(at, Vector3.UP, Color(0.85, 0.95, 1.0), 18)
		m.stagger = maxf(m.stagger, 0.55)
		m.play_pose("stumble", 0.6)
		var sh = m.mem.get("shell", null)
		if sh != null and is_instance_valid(sh):
			(sh as Node3D).visible = false

	func spotted(m: Monster) -> void:
		for e in m.parts.eyes:
			(e as Node3D).scale = Vector3.ONE
		m.special_cd = m.rng.randf_range(1.5, 3.0)

	func desperate(m: Monster) -> void:
		m.bark(["THE BOARD CONVENES.", "MOTION TO LIQUIDATE. SECONDED."])
		m.play_pose("point", 1.0)
		SFX.play_3d("freeze_crack", m.global_position + Vector3.UP * 2.0, 4.0, 0.7, 80.0)
		# the ones still in their shells hear it (a dormant monster takes no calls: wake them by hand)
		for a in allies(m, 26.0):
			var am := a as Monster
			if am.dormant and am._ice != null:
				BrainBoss.later(am, am.rng.randf_range(0.8, 1.6), func() -> void:
					if BrainBoss.alive(am) and am.dormant:
						am._wake())

	func hurt(m: Monster, _info: Dictionary, _amount: float, _part: String) -> void:
		if m.mem.get("frz", false) and m.stagger > 0.0:
			_unfreeze(m)

	func hunt(m: Monster, delta: float) -> void:
		if not (m.target is Player):
			m.behaviour = "passing sentence"
			m.legacy_chase(delta)
			return
		var p := m.target as Player
		if m.mem.get("frz", false):
			if p.held_by(m):
				m.behaviour = "freezing you"
				m.set_pose("grab")
				m.hold(delta, p.global_position, 8.0)
			else:
				_unfreeze(m)
			return
		var gp := m.global_position
		var walk := float(m.def.walk) * 1.5
		if not (m.sees_target or m.lost_t <= float(m.sense.grace)):
			m.behaviour = "walking to where you were"
			if flat(gp, m.known_pos) > 1.5:
				m.move_to(m.known_pos, walk, delta)
			else:
				m.hold(delta)
			return
		var tp := m._target_pos(p)
		var fl := flat(gp, tp)
		var d := gp.distance_to(tp)
		var level := absf(tp.y - gp.y) < 2.5
		if m.desperate and level and fl <= float(m.def.reach) + 0.4 and m.attack_cd <= 0.0 and p.can_be_held():
			m.behaviour = "reaching for you"
			m.bark(["HOLD STILL.", "YOU ARE BEING FROZEN OUT."])
			SFX.play_3d("freeze_crack", gp + Vector3.UP * 1.4, 0.0, 1.5, 40.0)
			m.start_attack("freeze", 0.9, 6.0, "grab_wind")
			return
		if level and fl < 5.0 and m.special_cd2 <= 0.0:
			m.special_cd2 = 7.0
			m.behaviour = "drawing breath"
			SFX.play_3d("vamp_hiss", gp + Vector3.UP * 1.6, 3.0, 0.55, 50.0)
			m.start_attack("frost", 0.85, -1.0, "howl")
			return
		if level and fl <= float(m.def.reach):
			m.hold(delta, tp, 10.0)
			if m.attack_cd <= 0.0:
				m.behaviour = "striking"
				m.start_attack("melee", 0.55, float(m.def.rate))
			return
		if m.special_cd <= 0.0 and d > 6.0 and d < 26.0 and m.sees_target:
			m.special_cd = m.rng.randf_range(6.0, 8.5)
			m.behaviour = "the eye opens"
			BrainBoss.eye_tell(m, 1.5, 0.7, 0.35, BrainBoss.yaw_of(tp - gp))
			return
		m.behaviour = "walking you down"
		m.move_to(m.chase_goal(), walk, delta)

	func _unfreeze(m: Monster) -> void:
		m.mem["frz"] = false
		m.attack_cd = maxf(m.attack_cd, 2.0)
		var p := player(m)
		if p != null and p.held_by(m):
			p.hold_end(m)

	func strike(m: Monster, attack: String) -> bool:
		match attack:
			"beam":
				BrainBoss.eye_fire(m, m.dmg * 1.2)
				return true
			"frost":
				BrainBoss.frost_cone(m, 6.0, 34.0, m.dmg * 0.45)
				return true
			"freeze":
				var p := m.target as Player
				var got := false
				if p != null and is_instance_valid(p) and not p.dead:
					var to := p.global_position - m.global_position
					var fl := Vector2(to.x, to.z).length()
					if fl <= float(m.def.reach) + 0.7 and absf(to.y) < 2.5 and (-m.global_transform.basis.z).dot(Vector3(to.x, 0, to.z).normalized()) > 0.2:
						got = p.hold_begin(m, {"slow": 0.03, "prompt": "BREAK THE ICE", "max": 1.7})
				if got:
					m.mem["frz"] = true
					GameData.take_damage(m.dmg * 0.4, m.display_name, m.global_position)
					BrainBoss.chill(p, 0.0, 1.0)
					SFX.play_3d("freeze_crack", p.global_position + Vector3.UP, 4.0, 0.9, 50.0)
					BrainBoss.puff(p.global_position + Vector3.UP, Vector3.UP, Color(0.85, 0.95, 1.0, 0.8), 20, 2.0, 0.4, 0.8, 80.0)
				else:
					m.behaviour = "missed"
					m.play_pose("stumble", 0.5)
					m.stagger = maxf(m.stagger, 0.45)
				return true
		return false

	func died(m: Monster) -> void:
		var p := player(m)
		if p != null and p.held_by(m):
			p.hold_end(m)

# ---- the frozen board's shared moves (the Executive and the Chairman) ----
# Asleep in the ice: the survivor close by starts the shell cracking; `secs` later it steps out, unless
# they backed right off. True always while it is in the ice (the proximity wake is ours).
static func thaw(m: Monster, p: Player, pd: float, secs: float) -> bool:
	if m._ice == null:
		return false
	if p == null or p.dead or not m._hostile_to_player():
		return true
	var r := (9.0 if p.stance == "crouch" else 13.0) * float(m.def.scale)
	var t0 := float(m.mem.get("crack_t", -1.0))
	var at := m.global_position + Vector3.UP * 1.3 * float(m.def.scale)
	if t0 < 0.0:
		if pd < r and absf(p.global_position.y - m.global_position.y) < 6.0:
			m.mem["crack_t"] = m.age_t
			m.behaviour = "cracking"
			SFX.play_3d("freeze_crack", at, 2.0, 1.5, 60.0)
			for e in m.parts.eyes:
				(e as Node3D).scale = Vector3.ONE * 2.4
		return true
	var k := (m.age_t - t0) / secs
	if k >= 1.0:
		m.mem.erase("crack_t")
		if pd < r * 1.5:
			m._wake()
		else:
			m.behaviour = "settling"
			for e in m.parts.eyes:
				(e as Node3D).scale = Vector3.ONE
		return true
	SFX.play_3d("freeze_crack", at, 0.0 + 4.0 * k, 1.5 - 0.5 * k, 60.0)
	Combat.flash_light(at, Color(1.0, 0.85, 0.4), 4.0 + 3.0 * k, 2.0 + 3.0 * k, 0.25)
	Combat.blood(at, Vector3.UP, Color(0.85, 0.95, 1.0), 6)
	return true

# The eye charges: the whine, the glare, the line that follows and then locks. Roots it for `wind`.
static func eye_tell(m: Monster, wind: float, rate: float, lock: float, yaw: float) -> Line:
	var from := eye_of(m)
	SFX.play_3d("eye_beam", from, 5.0, 0.55, 80.0)
	Combat.flash_light(from - m.global_transform.basis.z * 0.3, Color(1.0, 0.85, 0.35), 6.0, 5.0, wind)
	for e in m.parts.eyes:
		(e as Node3D).scale = Vector3.ONE * 2.2
	var old = m.mem.get("line", null)
	if old != null and is_instance_valid(old):
		(old as Node).queue_free()
	var ln := Line.new()
	ln.rate = rate
	ln.lock = lock
	ln.until = m.age_t + wind
	var w := Combat.world()
	if w != null:
		w.add_child(ln)
		ln.aim_from(m, yaw)
		m.mem["line"] = ln
	m.start_attack("beam", wind)
	return ln

# ... and fires down the line (wherever the line ended up, not at the survivor).
static func eye_fire(m: Monster, dmg: float) -> void:
	for e in m.parts.eyes:
		(e as Node3D).scale = Vector3.ONE
	var from := eye_of(m)
	var dir := -m.global_transform.basis.z
	var ln = m.mem.get("line", null)
	if ln != null and is_instance_valid(ln):
		dir = (ln as Line).dir
		(ln as Node).queue_free()
	elif m.target != null and is_instance_valid(m.target):
		dir = (m._target_pos(m.target) + Vector3(0, 1.05, 0) - from).normalized()
	m.mem.erase("line")
	beam(m, from, dir, 40.0, dmg)
	SFX.play_3d("eye_beam", from, 2.0, 1.0, 80.0)

# A cone of frost from the mouth: whoever stands in it is hurt a little, slowed, and frosted over.
static func frost_cone(m: Monster, reach: float, half_deg: float, dmg: float) -> void:
	var fwd := -m.global_transform.basis.z
	var from := m.global_position + Vector3.UP * 1.45 * float(m.def.scale)
	puff(from + fwd * 0.5, fwd, Color(0.85, 0.95, 1.0, 0.85), 30, reach * 1.6, 0.55, 0.75, half_deg)
	puff(from + fwd * 0.5, fwd, Color(0.7, 0.88, 1.0, 0.6), 16, reach * 1.1, 0.8, 0.9, half_deg * 0.7)
	Combat.flash_light(from + fwd * 2.0, Color(0.6, 0.85, 1.0), reach, 3.0, 0.3)
	SFX.play_3d("whoosh", from, 4.0, 0.6, 50.0)
	SFX.play_3d("freeze_crack", from + fwd * 2.0, 0.0, 1.4, 50.0)
	var p := m._player()
	if p == null or p.dead or not m._hostile_to_player():
		return
	var to := p.global_position - m.global_position
	var fl := Vector2(to.x, to.z).length()
	if fl > reach or absf(to.y) > 2.5:
		return
	if fl > 0.6 and fwd.dot(Vector3(to.x, 0, to.z).normalized()) < cos(deg_to_rad(half_deg)):
		return
	GameData.take_damage(dmg, m.display_name, m.global_position)
	chill(p, 2.6, 0.5)

# ==================================================================================================
# GOLIATH: three phases, in the Galleria atrium.
#   P1  slow. A sweeping arm (a long wind-up: step back out of reach); the SLAM (a roar, both fists up
#       for 1.1 s, then a shockwave along the floor out to 8 m: be in the air or be out of it); beyond
#       12 m it throws a chunk of wreck (arm back, then a slow lobbed rock: sidestep)
#   P2  (66%) it rips a length of pillar loose: the CLUB reaches half as far again. The slam now cracks
#       the floor in three lines toward you; the cracks glow for a second and then erupt. Its roar
#       brings the atrium's walkers
#   P3  (33%) enraged: it CHARGES across the atrium (a roar, head down, a straight line it can barely
#       steer). Into a pillar, the fountain or a wall and it is stunned for 3 s: the window. The boils
#       on its back are swollen and bright now: from behind they take more than double, while its
#       front shrugs off a quarter of everything
#   counter     back off the swipe, jump the slam, step off the cracks, put a pillar between you and the
#               charge and then get behind it
# mem keys: club, boils, charging, ch_cd, + Boss
# ==================================================================================================
class Goliath extends Boss:
	static var _club_mesh: BoxMesh = null
	static var _boil_mesh: SphereMesh = null

	func cuts() -> Array:
		return [0.66, 0.33]

	func phase_words(ph: int) -> Array:
		if ph == 2:
			return ["THE GOLIATH ARMS ITSELF", "A pillar for a club. Watch the cracks in the floor.", Color(0.9, 0.6, 0.35)]
		return ["THE GOLIATH IS ENRAGED", "It will charge. Use the pillars. Its back is open.", Color(1.0, 0.35, 0.25)]

	func phase_voice(m: Monster, ph: int) -> void:
		SFX.play_3d("goliath_roar", m.global_position + Vector3.UP * 4.0, 6.0, 0.85 if ph == 2 else 1.15, 140.0)

	func senses(_m: Monster) -> Dictionary:
		return {"grace": 2.0, "search": 10.0}

	func interrupt(m: Monster) -> void:
		m.mem["charging"] = false

	func enter_phase(m: Monster, ph: int) -> void:
		if ph == 2:
			_arm(m)
			# the roar carries: the atrium's dead turn toward it (brains by call, the rest by ear)
			m.call_allies("roar", 45.0, m.global_position)
			Hearing.emit_noise(m.global_position, 40.0, "scream", false)
		else:
			_arm(m)
			_boils(m)
			m.mem["ch_cd"] = m.age_t + 1.0

	func _arm(m: Monster) -> void:
		if m.mem.has("club") or not m.parts.has("fore_r"):
			return
		if _club_mesh == null:
			_club_mesh = BoxMesh.new()
			_club_mesh.size = Vector3(0.13, 0.13, 0.95)
		var c := BrainBoss.lump(m.parts.fore_r as Node3D, _club_mesh, Vector3(0, -0.3, -0.33), Color(0.52, 0.5, 0.47), 0.0)
		c.rotation = Vector3(0.25, 0.1, 0.3)
		m.mem["club"] = c
		Combat.impact(m.global_position + Vector3.UP * 2.0, Vector3.UP, "concrete")
		SFX.play_3d("crash", m.global_position + Vector3.UP * 2.0, 4.0, 0.7, 100.0)

	func _boils(m: Monster) -> void:
		if m.mem.has("boils") or not m.parts.has("torso"):
			return
		if _boil_mesh == null:
			_boil_mesh = SphereMesh.new()
			_boil_mesh.radius = 0.07
			_boil_mesh.height = 0.14
			_boil_mesh.radial_segments = 8
			_boil_mesh.rings = 4
		var t := m.parts.torso as Node3D
		for q: Vector3 in [Vector3(-0.1, 0.36, 0.17), Vector3(0.09, 0.3, 0.19), Vector3(0.0, 0.18, 0.18), Vector3(0.13, 0.42, 0.14)]:
			var b := BrainBoss.lump(t, _boil_mesh, q, Color(0.95, 0.7, 0.2), 2.2)
			b.scale = Vector3.ONE * m.rng.randf_range(0.8, 1.3)
		m.mem["boils"] = true

	func reach(m: Monster) -> float:
		return float(m.def.reach) * (1.45 if m.phase >= 2 else 1.0)

	func hunt(m: Monster, delta: float) -> void:
		if stunned(m):
			stun_tick(m, delta)
			return
		var gp := m.global_position
		if m.mem.get("charging", false):
			m.behaviour = "charging"
			match charge_tick(m, delta, 0.4, 3.4):
				"hit":
					m.mem["charging"] = false
					BrainBoss.arc_hit(m, m.mem.ch_dir as Vector3, 5.0, m.dmg * 0.9, 16.0, -1.0, "zombie")
					SFX.play_3d("slam", gp, 4.0, 1.0, 100.0)
					m.stagger = maxf(m.stagger, 0.6)
					m.mem["ch_cd"] = m.age_t + 6.0
				"wall":
					wall_stun(m, 3.0)
					m.mem["ch_cd"] = m.age_t + 7.0
				"spent":
					m.mem["charging"] = false
					m.mem["ch_cd"] = m.age_t + 4.0
					m.play_pose("stumble", 0.8)
					m.stagger = maxf(m.stagger, 0.7)
				_:
					# it does not follow anyone out of its hall
					if flat(gp, m.home) > maxf(m.leash * 2.0, 28.0) - 2.0:
						m.mem["charging"] = false
						m.mem["ch_cd"] = m.age_t + 4.0
			return
		if not (m.sees_target or m.lost_t <= float(m.sense.grace)):
			m.behaviour = "to where it saw you"
			if flat(gp, m.known_pos) > 2.0:
				m.move_to(m.known_pos, float(m.def.run), delta)
			else:
				m.hold(delta)
			return
		var tp := m._target_pos(m.target)
		var d := gp.distance_to(tp)
		var fl := flat(gp, tp)
		var mine := m.target is Player
		if m.phase >= 3 and mine and fl > 9.0 and fl < 34.0 and m.age_t >= float(m.mem.get("ch_cd", 0.0)) and m.sees_target:
			m.mem["ch_cd"] = m.age_t + 10.0
			m.behaviour = "winding up a charge"
			SFX.play_3d("goliath_roar", gp + Vector3.UP * 4.0, 6.0, 1.25, 140.0)
			m.start_attack("charge", 1.2, -1.0, "roar")
			return
		if d < 7.5 and m.special_cd <= 0.0:
			m.special_cd = 7.0
			m.behaviour = "slam"
			SFX.play_3d("goliath_roar", gp + Vector3.UP * 4.0, 4.0, 1.0, 120.0)
			m.start_attack("slam", 1.1)
			return
		if d > 12.0 and m.special_cd2 <= 0.0 and m.sees_target:
			m.special_cd2 = 6.0
			m.behaviour = "throwing a wreck"
			m.start_attack("throw", 1.0)
			return
		if fl <= reach(m) and absf(tp.y - gp.y) < 2.5 * float(m.def.scale):
			m.hold(delta, tp, 6.0)
			if m.attack_cd <= 0.0:
				m.behaviour = "club swing" if m.phase >= 2 else "sweeping arm"
				SFX.play_3d("zombie_attack", gp + Vector3.UP * 4.0, 2.0, 0.55, 60.0)
				m.start_attack("melee", 0.95 if m.phase == 1 else 1.05, float(m.def.rate))
			return
		m.behaviour = "bearing down" if m.phase < 3 else "storming at you"
		m.move_to(m.chase_goal(), float(m.def.run) * (0.8 if m.phase == 1 else (0.95 if m.phase == 2 else 1.15)), delta)

	func blow(m: Monster, attack: String) -> bool:
		match attack:
			"charge":
				charge_start(m, 11.0, 3.2)
				return true
			"melee":
				if BrainBoss.arc_hit(m, -m.global_transform.basis.z, reach(m) + 0.7, m.dmg, float(m.def.knock), 0.2, "zombie"):
					SFX.play_3d("melee_hit", m.global_position + Vector3.UP * 2.0, 4.0, 0.6, 60.0)
				return true
			"slam":
				_slam(m)
				return true
		return false       # "throw" is the legacy rock

	# The shockwave runs along the floor: whoever is standing on it within 8 m is thrown; whoever
	# jumped, or backed off, is not. From the second phase three cracks run out toward the survivor
	# and erupt a second later.
	func _slam(m: Monster) -> void:
		var gp := m.global_position
		SFX.play_3d("slam", gp, 6.0, 0.8, 120.0)
		Combat.impact(gp + Vector3.UP * 0.1, Vector3.UP, "dirt")
		var ring := BrainBoss.mark(gp, Vector2(1.0, 0.0), 0.45, Color(0.9, 0.8, 0.6))
		if ring != null:
			ring.create_tween().tween_property(ring, "scale", Vector3(8.0, 1.0, 8.0), 0.4)
		var p := player(m)
		if p == null or p.dead:
			return
		var d := gp.distance_to(p.global_position)
		if d < 8.0 and m._hostile_to_player() and p.is_on_floor() and p.in_vehicle == null:
			GameData.take_damage(m.dmg * 0.6 * (1.0 - d / 11.0), m.display_name, gp, "zombie")
			p.velocity += BrainBoss.flat_dir(gp, p.global_position) * 9.0 + Vector3.UP * 6.0
		if d < 30.0:
			p.trauma = minf(1.0, p.trauma + (1.0 - d / 30.0) * 0.9)
		if m.phase < 2:
			return
		var base := BrainBoss.yaw_of(p.global_position - gp)
		var spots: Array[Vector3] = []
		for a: float in [-0.42, 0.0, 0.42]:
			var dir := BrainBoss.dir_of(base + a)
			for r: float in [4.5, 8.0, 11.5]:
				var f := BrainBoss.floor_at(m, gp + dir * r)
				if f != Vector3.INF and absf(f.y - gp.y) < 2.0:
					spots.append(f)
					BrainBoss.mark(f, Vector2(1.7, 0.0), 1.0, Color(1.0, 0.5, 0.15))
		var dmg := m.dmg * 0.45
		var who := m.display_name
		BrainBoss.later(m, 1.0, func() -> void:
			var w := Combat.world()
			if w == null:
				return
			var pl := w.get_tree().get_first_node_in_group("player") as Player
			var hit := false
			for f: Vector3 in spots:
				Combat.impact(f + Vector3.UP * 0.1, Vector3.UP, "dirt")
				BrainBoss.puff(f + Vector3.UP * 0.2, Vector3.UP, Color(0.5, 0.45, 0.4, 0.8), 10, 5.0, 0.4, 0.7, 30.0)
				if pl != null and not pl.dead and not hit and BrainBoss.flat(pl.global_position, f) < 1.9 and absf(pl.global_position.y - f.y) < 1.2:
					hit = true
					GameData.take_damage(dmg, who, f, "")
					pl.velocity += Vector3.UP * 6.0
					pl.trauma = minf(1.0, pl.trauma + 0.4)
			if not spots.is_empty():
				SFX.play_3d("slam", spots[spots.size() / 2], 2.0, 1.4, 80.0)
				Combat.flash_light(spots[spots.size() / 2] + Vector3.UP, Color(1.0, 0.6, 0.25), 9.0, 3.0, 0.25))

	func wound(m: Monster, info: Dictionary, amount: float, _head: bool) -> float:
		var k := 1.5 if stunned(m) else 1.0
		if m.phase >= 3:
			var dir: Vector3 = info.get("dir", Vector3.ZERO)
			var pos: Vector3 = info.get("pos", Vector3.INF)
			var behind := dir.dot(-m.global_transform.basis.z) > 0.3
			var high := pos == Vector3.INF or pos.y - m.global_position.y > 0.4 * 1.82 * float(m.def.scale)
			if behind and high and not info.get("melee", false):
				info["note"] = "BOILS"
				Combat.blood(pos if pos != Vector3.INF else m.aim_point(false), dir * -1.0, Color(0.75, 0.65, 0.15), 10)
				return amount * 2.3 * k
			return amount * 0.75 * k
		if k > 1.0:
			info["note"] = "OPEN"
		return amount * k

# ==================================================================================================
# GREY SENTINEL (mech): "the walker".
#   unaware     dormant, or patrolling: a red scanner fan sweeps the ground in front of it (17 m, side to
#               side). A dormant one sees NOTHING else: stay out of the fan and you can walk round it
#   suspicious  the fan caught you: it snaps onto the place and flickers, sirens beep, the hull turns
#               (slowly). Break line of sight before it has you (about 1.5 s) and it loses the lock
#   hunting     it turns slowly (get behind it). Three things:
#               the BURST: servos whine and the cannon comes up (0.55 s), then 12 rounds down its line
#                 of fire. They go THROUGH thin cover (crates, doors, sheet) at half strength, and its
#                 gun cannot bear more than 35 degrees off its nose: flank it and it shoots air
#               the ROCKETS: it squats and beeps (1 s), four red circles are painted on the ground,
#                 rockets land in them 1.5 s later: leave the circles
#               the STOMP if you hug it (a leg comes up, 0.9 s): back out of 5.5 m
#               weak points: the COOLANT PACK on its back (x1.7 from behind) and the KNEES (leg hits
#                 worth 10% of its health cripple one: it kneels, cannot walk or stomp, turns slower)
#   desperate   under 30% it vents a cloud of steam and OVERCLOCKS: faster bursts, more rockets, but the
#               coolant pack glows white-hot and takes double again. Under 10% it starts a six-second
#               self-destruct and walks at you: kill it first or be 10 m away
# mem keys: act, act_t, n, bt, knee, kneel, oc, boom_t, scan, scan_hit, glow, rk_at, + Boss
# ==================================================================================================
class Sentinel extends Boss:
	static var _glow_mesh: BoxMesh = null

	func cuts() -> Array:
		return [0.3]

	func phase_words(_ph: int) -> Array:
		return ["SENTINEL OVERCLOCKING", "Coolant breach. The pack on its back is white-hot.", Color(1.0, 0.45, 0.2)]

	func phase_voice(m: Monster, _ph: int) -> void:
		SFX.play_3d("mech_servo", m.global_position + Vector3.UP * 3.0, 6.0, 0.5, 120.0)
		SFX.play_3d("sizzle", m.global_position + Vector3.UP * 3.0, 6.0, 0.7, 100.0)
		m.bark(["COOLANT BREACH. OVERCLOCKING.", "THERMAL LIMITS OVERRIDDEN."])

	func phase_pose() -> String:
		return "stunned"

	func senses(_m: Monster) -> Dictionary:
		return {"sharp": 0.32, "grace": 2.0, "search": 8.0}

	func setup(m: Monster) -> void:
		super(m)
		m.mem["act"] = ""
		m.mem["knee"] = 0.0
		var sc := Scanner.new()
		sc.mon = m
		m.add_child(sc)
		sc.position = Vector3(0, 0.12, 0)
		m.mem["scan"] = sc
		if m.parts.has("torso"):
			if _glow_mesh == null:
				_glow_mesh = BoxMesh.new()
				_glow_mesh.size = Vector3(0.2, 0.16, 0.05)
			var g := BrainBoss.lump(m.parts.torso as Node3D, _glow_mesh, Vector3(0, 0.34, 0.27), Color(0.3, 0.8, 1.0), 1.4)
			m.mem["glow"] = g

	# dormant: only the scanner (and walking into it) wakes it
	func asleep(m: Monster, _dt: float, p: Player, pd: float) -> bool:
		if m.mem.has("scan_hit"):
			m.investigate_pos = m.mem.scan_hit
			m.mem.erase("scan_hit")
			m.awareness = 0.5
			m._wake()
		elif p != null and not p.dead and pd < 3.2 and m._hostile_to_player():
			m.investigate_pos = p.global_position
			m.awareness = 0.6
			m._wake()
		return true

	# Powered down it has no ears: a far shot, a step, a blast across the yard do not start it up
	# (they used to, which made "stay out of the fan" a lie). Something loud right beside it does.
	func heard(m: Monster, _pos: Vector3, _nkind: String, d: float) -> bool:
		return m.dormant and d > 6.0

	func think(m: Monster, dt: float) -> void:
		super(m, dt)
		if m.mem.has("scan_hit"):
			var at: Vector3 = m.mem.scan_hit
			m.mem.erase("scan_hit")
			if m.stage == "unaware":
				m.awareness = maxf(m.awareness, 0.5)
				m.notice(at)
		if m.mem.get("oc", false) and not m.mem.has("boom_t") and m.hp_frac() < 0.1:
			m.mem["boom_t"] = m.age_t + 6.0
			m.mem["act"] = ""
			m.bark(["SELF-DESTRUCT ENGAGED."])
			var p := player(m)
			if p != null and dist(m, p) < 80.0:
				GameData.banner("SELF-DESTRUCT", "Six seconds. Finish it, or get clear.", Color(1.0, 0.25, 0.2))
		if m.mem.has("boom_t") and m.age_t >= float(m.mem.boom_t):
			_self_destruct(m)

	func _self_destruct(m: Monster) -> void:
		var at := m.global_position + Vector3.UP * 1.2 * float(m.def.scale)
		var mine := m.hurt_by_player
		m.hp = 0.0
		m._die({"source": "player" if mine else "self", "dir": Vector3.UP, "force": 8.0}, false)
		(func() -> void: Combat.explode(at, 10.0, 85.0, null)).call_deferred()

	func interrupt(m: Monster) -> void:
		m.mem["act"] = ""

	func enter_phase(m: Monster, _ph: int) -> void:
		m.mem["oc"] = true
		m.become_desperate()
		var g = m.mem.get("glow", null)
		if g != null and is_instance_valid(g):
			var mat := (g as MeshInstance3D).material_override as StandardMaterial3D
			mat.albedo_color = Color(1.0, 0.75, 0.4)
			mat.emission = Color(1.0, 0.6, 0.25)
			mat.emission_energy_multiplier = 6.0
			(g as Node3D).scale = Vector3(1.5, 1.5, 1.5)
		for i in 5:
			BrainBoss.later(m, i * 0.35, func() -> void:
				if BrainBoss.alive(m):
					var c := m.global_position + Vector3.UP * 1.3 * float(m.def.scale)
					BrainBoss.puff(c, Vector3.UP, Color(0.86, 0.87, 0.9, 0.75), 30, 5.0, 1.3, 2.4, 85.0))

	# ---- unaware: the patrol (the scanner sweeps by itself) ----
	func noticed(m: Monster) -> void:
		m.bark(["MOVEMENT DETECTED.", "SCANNING.", "UNIDENTIFIED CONTACT."])
		SFX.play_3d("mech_servo", m.global_position + Vector3.UP * 3.0, 2.0, 0.9, 80.0)

	func suspicious(m: Monster, delta: float) -> void:
		m.behaviour = "scanner locked"
		_kneel_pose(m)
		m.hold(delta, m.investigate_pos, 1.3)
		if every(m, "_siren", 0.55):
			SFX.play_3d("beep", m.global_position + Vector3.UP * 3.5, 0.0, 1.4, 70.0)

	func spotted(m: Monster) -> void:
		m.attack_cd = maxf(m.attack_cd, 0.6)
		m.special_cd2 = maxf(m.special_cd2, 3.5)
		m.call_allies("found", 45.0, m.known_pos)

	func _kneel_pose(m: Monster) -> void:
		if m.mem.get("kneel", false):
			m.set_pose("crouch")
			m.set_pose("limp", 0.8)

	func search(m: Monster, delta: float) -> void:
		m.behaviour = "sweeping for you"
		_kneel_pose(m)
		if m.mem.get("kneel", false):
			m.hold(delta)
			m.rotation.y += delta * 0.5
		else:
			mill(m, delta, 6.0, float(m.def.walk) * 1.2)

	# ---- hunting ----
	func hunt(m: Monster, delta: float) -> void:
		if not (m.target is Player):
			m.behaviour = "sanitising"
			m.legacy_chase(delta)
			return
		var gp := m.global_position
		var kneel: bool = m.mem.get("kneel", false)
		var oc: bool = m.mem.get("oc", false)
		var turn := 0.9 if kneel else (2.0 if oc else 1.5)
		var tp := m._target_pos(m.target)
		var d := gp.distance_to(tp)
		var fl := flat(gp, tp)
		_kneel_pose(m)
		if m.mem.has("boom_t"):
			var left := float(m.mem.boom_t) - m.age_t
			m.behaviour = "SELF-DESTRUCT %d" % int(ceil(left))
			if every(m, "_count", clampf(left * 0.16, 0.12, 1.0)):
				SFX.play_3d("beep", gp + Vector3.UP * 3.0, 4.0, 1.2 + (6.0 - left) * 0.12, 90.0)
				Combat.flash_light(gp + Vector3.UP * 3.0, Color(1.0, 0.2, 0.15), 8.0, 3.0, 0.1)
			if every(m, "_count_say", 1.0):
				m._bark_ex([str(int(ceil(left)))], Color(1.0, 0.25, 0.2), "beep", 0.8)
			if kneel or fl < 3.0:
				m.hold(delta, tp, turn)
			else:
				m.move_to(tp, float(m.def.run), delta)
			return
		var act := String(m.mem.get("act", ""))
		match act:
			"burst_tell":
				m.behaviour = "cannon coming up"
				m.hold(delta, tp, turn)
				if m.age_t >= float(m.mem.act_t):
					m.mem["act"] = "burst"
					m.mem["n"] = 16 if oc else 12
					m.mem["bt"] = 0.0
					Hearing.emit_noise(gp, 45.0, "gunfire", false)
					m.call_allies("gunfire", 45.0)
				return
			"burst":
				m.behaviour = "suppressing"
				m.hold(delta, tp, turn)
				m.mem["bt"] = float(m.mem.get("bt", 0.0)) - delta
				if float(m.mem.bt) <= 0.0:
					m.mem["bt"] = 0.085 if oc else 0.13
					_round(m, tp)
					var left2 := int(m.mem.get("n", 0)) - 1
					m.mem["n"] = left2
					if left2 <= 0:
						m.mem["act"] = ""
						m.attack_cd = m.rng.randf_range(0.7, 1.1) if oc else m.rng.randf_range(1.4, 2.2)
				return
			"rocket_tell":
				m.behaviour = "rockets arming"
				m.set_pose("crouch")
				m.hold(delta, tp, turn)
				if every(m, "_rk_beep", 0.22):
					SFX.play_3d("beep", gp + Vector3.UP * 4.0, 2.0, 0.8, 70.0)
				if m.age_t >= float(m.mem.act_t):
					m.mem["act"] = ""
					_rockets(m)
				return
		if fl < 5.2 and not kneel and m.special_cd <= 0.0 and absf(tp.y - gp.y) < 4.0:
			m.special_cd = 5.0
			m.behaviour = "stomp"
			SFX.play_3d("mech_servo", gp + Vector3.UP * 3.0, 2.0, 0.9, 60.0)
			m.start_attack("stomp", 0.9)
			return
		if m.sees_target and d > 11.0 and d < 60.0 and m.special_cd2 <= 0.0:
			m.special_cd2 = m.rng.randf_range(9.0, 13.0) * (0.65 if oc else 1.0)
			m.mem["act"] = "rocket_tell"
			m.mem["act_t"] = m.age_t + 1.0
			if m.rng.randf() < 0.6:
				m.bark(["ORDNANCE AWAY.", "DESIGNATING IMPACT ZONES."])
			return
		var off := absf(wrapf(BrainBoss.yaw_of(tp - gp) - m.rotation.y, -PI, PI))
		if m.sees_target and d < 48.0 and m.attack_cd <= 0.0 and off < deg_to_rad(50.0):
			m.mem["act"] = "burst_tell"
			m.mem["act_t"] = m.age_t + 0.55
			SFX.play_3d("mech_servo", gp + Vector3.UP * 3.0, 2.0, 1.3, 70.0)
			SFX.play_3d("beep", gp + Vector3.UP * 3.0, 0.0, 1.0, 60.0)
			return
		if kneel:
			m.behaviour = "kneeling (crippled)"
			m.hold(delta, tp, turn)
		elif not m.sees_target and m.lost_t > float(m.sense.grace):
			m.behaviour = "to the last contact"
			if flat(gp, m.known_pos) > 2.5:
				m.move_to(m.known_pos, float(m.def.run), delta)
			else:
				m.hold(delta)
		elif d > 30.0:
			m.behaviour = "closing"
			m.move_to(tp, float(m.def.walk) * 1.6, delta)
		else:
			m.behaviour = "turning on you"
			m.hold(delta, tp, turn)

	# One cannon round. The gun follows the hull: it cannot bear more than 35 degrees off the nose.
	func _round(m: Monster, tp: Vector3) -> void:
		var gp := m.global_position
		var muzzle := gp + Vector3(0, 1.5 * float(m.def.scale), 0)
		if m.parts.has("muzzle"):
			muzzle = (m.parts.muzzle as Node3D).global_position
		var off := clampf(wrapf(BrainBoss.yaw_of(tp - gp) - m.rotation.y, -PI, PI), -0.61, 0.61)
		var fdir := BrainBoss.dir_of(m.rotation.y + off)
		var fl := maxf(3.0, flat(gp, tp))
		var drop := (tp.y + 1.05 - muzzle.y) / fl
		var sp := deg_to_rad(1.7 + clampf(fl / 14.0, 0.0, 2.5))
		var pv := Vector3.ZERO
		if m.target is Player:
			pv = (m.target as Player).velocity
		sp += deg_to_rad(clampf(Vector2(pv.x, pv.z).length() * 0.4, 0.0, 3.0))
		var dir := (fdir + Vector3.UP * drop).normalized().rotated(Vector3.UP, m.rng.randf_range(-sp, sp))
		dir.y += m.rng.randf_range(-sp, sp) * 0.6
		BrainBoss.shoot(m, muzzle, dir.normalized(), 63.0, m.dmg, Color(0.55, 0.95, 1.0), true)
		Combat.flash_light(muzzle, Color(1.0, 0.7, 0.35), 8.0, 2.0)
		SFX.play_3d("shot_lmg", muzzle, 1.0, m.rng.randf_range(0.63, 0.77), 120.0)

	# Four circles painted where the rockets will land; they land a second and a half later.
	func _rockets(m: Monster) -> void:
		if m.target == null or not is_instance_valid(m.target):
			return
		var tp := m._target_pos(m.target)
		var pv := Vector3.ZERO
		if m.target is Player:
			pv = (m.target as Player).velocity
		pv.y = 0.0
		var s := float(m.def.scale)
		var top := m.global_position + Vector3(0, 1.8 * s, 0)
		SFX.play_3d("rocket", top, 3.0, 1.0, 120.0)
		Hearing.emit_noise(m.global_position, 60.0, "gunfire", false)
		var a0 := m.rng.randf() * TAU
		var w := m.get_parent()
		var dmg := m.dmg * 4.0
		for i in 4:
			var c := tp
			if i == 1:
				c = tp + pv * 1.3
			elif i >= 2:
				var a := a0 + PI * float(i)
				c = tp + Vector3(cos(a), 0, sin(a)) * m.rng.randf_range(4.5, 7.0)
			var f := BrainBoss.floor_at(m, c, 3.0, 10.0)
			if f == Vector3.INF:
				continue
			var side := -1.0 if i % 2 == 0 else 1.0
			var pod := top + m.global_transform.basis.x * side * 0.42 * s
			Combat.tracer(pod, pod + Vector3(m.rng.randf_range(-2, 2), 26.0, m.rng.randf_range(-2, 2)), Color(1.0, 0.7, 0.4))
			BrainBoss.puff(pod, Vector3.UP, Color(0.8, 0.8, 0.8, 0.7), 8, 4.0, 0.5, 1.0)
			BrainBoss.mark(f, Vector2(3.3, 0.0), 1.5 + i * 0.1, Color(1.0, 0.15, 0.1))
			var from := f + Vector3(m.rng.randf_range(-3, 3), 26.0, m.rng.randf_range(-3, 3))
			BrainBoss.later(m, 0.45 + i * 0.1, func() -> void:
				if w == null or not is_instance_valid(w):
					return
				var pr := Projectile.new()
				pr.setup("rocket", from, (f - from).normalized() * 25.0, {"dmg": dmg})
				if is_instance_valid(m):
					pr.owner_node = m
				w.add_child(pr))

	func blow(_m: Monster, _attack: String) -> bool:
		return false       # "stomp" is the legacy stomp

	func hurt(m: Monster, info: Dictionary, amount: float, part: String) -> void:
		super(m, info, amount, part)
		if part == "leg" and not m.mem.get("kneel", false):
			var k := float(m.mem.get("knee", 0.0)) + amount
			m.mem["knee"] = k
			if k >= m.hp_max * 0.1:
				m.mem["kneel"] = true
				m.mem["act"] = ""
				m.cancel_attack()
				m.stagger = maxf(m.stagger, 1.2)
				m.bark(["MOBILITY COMPROMISED.", "ACTUATOR FAILURE."])
				SFX.play_3d("crash", m.global_position + Vector3.UP, 4.0, 0.9, 90.0)
				Combat.impact(m.global_position + Vector3.UP * 0.8, Vector3.UP, "metal")

	func wound(m: Monster, info: Dictionary, amount: float, _head: bool) -> float:
		var dir: Vector3 = info.get("dir", Vector3.ZERO)
		var pos: Vector3 = info.get("pos", Vector3.INF)
		var behind := dir.dot(-m.global_transform.basis.z) > 0.3
		var high := pos == Vector3.INF or pos.y - m.global_position.y > 0.4 * 1.82 * float(m.def.scale)
		if behind and high and not info.get("melee", false):
			info["note"] = "COOLANT"
			Combat.flash_light(pos if pos != Vector3.INF else m.aim_point(false), Color(0.5, 0.85, 1.0), 4.0, 3.0, 0.1)
			return amount * (3.4 if m.mem.get("oc", false) else 1.7)
		return amount

	func died(m: Monster) -> void:
		var sc = m.mem.get("scan", null)
		if sc != null and is_instance_valid(sc):
			(sc as Node).queue_free()

# The Sentinel's scanner: a red fan on the ground that sweeps side to side while it is unaware, and
# snaps onto the place and flickers while it is suspicious. It runs by itself (a dormant monster's
# brain does not tick): what it catches goes into mem.scan_hit for the brain to act on.
class Scanner extends MeshInstance3D:
	const REACH := 17.0
	const HALF := 0.2
	static var _fan: ArrayMesh = null
	var mon: Monster = null
	var t := 0.0
	var chk := 0.0

	func _init() -> void:
		if _fan == null:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var n := 6
			for i in n:
				var a0 := lerpf(-HALF, HALF, float(i) / n)
				var a1 := lerpf(-HALF, HALF, float(i + 1) / n)
				st.set_color(Color(1, 1, 1, 0.9))
				st.add_vertex(Vector3.ZERO)
				st.set_color(Color(1, 1, 1, 0.25))
				st.add_vertex(Vector3(-sin(a0), 0, -cos(a0)) * REACH)
				st.set_color(Color(1, 1, 1, 0.25))
				st.add_vertex(Vector3(-sin(a1), 0, -cos(a1)) * REACH)
			_fan = st.commit()
		mesh = _fan
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.vertex_color_use_as_albedo = true
		mat.albedo_color = Color(1.0, 0.12, 0.08, 0.5)
		material_override = mat
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		t = randf() * 10.0

	func _process(dt: float) -> void:
		if not is_instance_valid(mon) or mon.dead:
			queue_free()
			return
		var sus := mon.stage == "suspicious"
		var on := mon.lod == 0 and (mon.stage == "unaware" or sus)
		if not on:
			visible = false
			return
		t += dt
		if sus and mon.investigate_pos != Vector3.INF:
			var l := mon.to_local(mon.investigate_pos)
			rotation.y = atan2(-l.x, -l.z)
			visible = fmod(t, 0.22) < 0.15
			return
		visible = true
		rotation.y = sin(t * 0.55) * 1.0
		chk -= dt
		if chk > 0.0:
			return
		chk = 0.12
		var p := mon._player()
		if p == null or p.dead or not mon._hostile_to_player() or mon.mem.has("scan_hit"):
			return
		var q := to_local(p.global_position)
		var fl := Vector2(q.x, q.z).length()
		if fl > REACH + 0.5 or fl < 0.5 or absf(q.y) > 3.0 or -q.z <= 0.0:
			return
		if absf(atan2(q.x, -q.z)) > HALF + 0.5 / fl:
			return
		if mon.los_to(p):
			mon.mem["scan_hit"] = p.global_position

# ==================================================================================================
# THE CHAIRMAN: three phases, at the Cryo Vault.
#   unaware     frozen. His shell cracks for 2.4 s before he steps out of it
#   P1  THE BOARD. He keeps his distance behind the executives he thaws (arms raised, "BOARD MEMBERS.
#       RISE.": two at a time, never more than four) and SWEEPS the eye: the pyramid over his head
#       opens and swells, a line of light appears to one side of you (1.3 s), then the beam sweeps
#       across the whole yard along the floor in two seconds. JUMP it, or be behind an ice spire.
#       The pyramid is his weak point: sealed it takes less than half, OPEN (from the whine until the
#       sweep ends) it takes triple
#   P2  (60%) THE FLOOR. He points ("THE FLOOR IS MINE."): three bands of floor flash pale blue for
#       1.4 s and then freeze: stand in one and you are hurt, slowed and frosted. He blinks between
#       four daises round the vault (a flash where he was, another where he is), always to the far one
#   P3  (30%) THE CROSS. The pyramid cracks and stays open. Four beams in a cross turn slowly about
#       him for 7 s at a time (4 s between): walk with the turn, or jump an arm as it comes; and he
#       thaws the board twice as often
#   death       every executive within 60 m shatters with him
#   counter     shoot the pyramid while it is open; jump the sweep; get off the flashing bands
# mem keys: open, open_t, sweep, sw_a0, sw_a1, sw_t0, sw_hit, line, band_t, tp_t, dais, cross, cross_t,
#           cross_yaw, cross_hit, cross_next, crown_col, + Boss
# ==================================================================================================
class Chairman extends Boss:
	const SWEEP_T := 2.0
	const SWEEP_HALF := 0.62
	const CROSS_ON := 7.0
	const CROSS_OFF := 4.0
	const CROSS_REACH := 22.0

	func cuts() -> Array:
		return [0.6, 0.3]

	func phase_words(ph: int) -> Array:
		if ph == 2:
			return ["THE FLOOR IS HIS", "Get off the ice when it flashes. He will not stay put.", Color(0.6, 0.85, 1.0)]
		return ["THE PYRAMID CRACKS", "Move with the cross. The eye is open: shoot it.", Color(0.95, 0.82, 0.35)]

	func phase_voice(m: Monster, ph: int) -> void:
		SFX.play_3d("freeze_crack", m.global_position + Vector3.UP * 3.0, 6.0, 0.5, 140.0)
		SFX.play_3d("eye_beam", m.global_position + Vector3.UP * 3.0, 4.0, 0.4, 120.0)
		m.bark(["THIS MEETING IS NOW IN CLOSED SESSION.", "YOU STAND ON MY FLOOR."] if ph == 2 else ["I AM THE EYE!", "THE PYRAMID ENDURES!"])

	func phase_pose() -> String:
		return "howl"

	func senses(_m: Monster) -> Dictionary:
		return {"grace": 3.0, "search": 12.0}

	func setup(m: Monster) -> void:
		super(m)
		if m.parts.has("crown"):
			# something to hit: the pyramid hangs clear of his body
			var cs := CollisionShape3D.new()
			var sp := SphereShape3D.new()
			sp.radius = 0.3 * float(m.def.scale)
			cs.shape = sp
			m.add_child(cs)
			cs.position = Vector3(0, 2.85 * float(m.def.scale) * 0.9, 0)
			m.mem["crown_col"] = cs

	func asleep(m: Monster, _dt: float, p: Player, pd: float) -> bool:
		return BrainBoss.thaw(m, p, pd, 2.4)

	func is_open(m: Monster) -> bool:
		return m.phase >= 3 or m.age_t < float(m.mem.get("open_t", -1.0))

	func think(m: Monster, dt: float) -> void:
		super(m, dt)
		if m.parts.has("crown"):
			var cr := m.parts.crown as Node3D
			var cs = m.mem.get("crown_col", null)
			if cs != null and is_instance_valid(cs):
				(cs as Node3D).global_position = cr.global_position
			var open := is_open(m)
			cr.scale = cr.scale.lerp(Vector3.ONE * (1.7 if open else 1.0), 0.5)
			if open and m.lod == 0 and every(m, "_glint", 0.6):
				Combat.flash_light(cr.global_position, Color(1.0, 0.85, 0.4), 5.0, 3.0, 0.3)
		# the cross: its arms stop at walls (four rays, a few times a second)
		if m.mem.get("cross", null) != null and m.lod == 0:
			_cross_lengths(m)

	func interrupt(m: Monster) -> void:
		m.mem["sweep"] = false
		_cross_off(m)
		var ln = m.mem.get("line", null)
		if ln != null and is_instance_valid(ln):
			(ln as Node).queue_free()
		m.mem.erase("line")
		for e in m.parts.eyes:
			(e as Node3D).scale = Vector3.ONE

	func enter_phase(m: Monster, ph: int) -> void:
		if ph == 2:
			m.mem["band_t"] = m.age_t + 1.5
			m.mem["tp_t"] = m.age_t + 5.0
		else:
			m.mem["cross_next"] = m.age_t + 0.8
			m.special_cd2 = minf(m.special_cd2, 3.0)

	func spotted(m: Monster) -> void:
		for e in m.parts.eyes:
			(e as Node3D).scale = Vector3.ONE
		m.special_cd = 2.5
		m.special_cd2 = 0.8

	func died(m: Monster) -> void:
		interrupt(m)
		# the board goes with him
		var mine := m.hurt_by_player
		var w := Combat.world()
		for a in allies(m, 60.0):
			var am := a as Monster
			if am.kind != "exec":
				continue
			am.get_tree().create_timer(am.rng.randf_range(0.3, 1.4), false).timeout.connect(func() -> void:
				if BrainBoss.alive(am):
					if am.dormant:
						am._wake()
					am.take_hit({"dmg": 999999.0, "pos": am.aim_point(false), "dir": Vector3.UP, "source": "player" if mine else "monster", "explosive": true, "force": 6.0}))
		if w != null:
			SFX.play_3d("glass", m.global_position + Vector3.UP * 2.0, 6.0, 0.6, 140.0)

	func wound(m: Monster, info: Dictionary, amount: float, _head: bool) -> float:
		var pos: Vector3 = info.get("pos", Vector3.INF)
		if pos == Vector3.INF or not m.parts.has("crown") or info.get("melee", false) or info.get("explosive", false):
			return amount
		var c := (m.parts.crown as Node3D).global_position
		if pos.distance_to(c) > 0.42 * float(m.def.scale) * (1.5 if is_open(m) else 1.0):
			return amount
		if is_open(m):
			info["note"] = "THE EYE"
			Combat.flash_light(c, Color(1.0, 0.9, 0.5), 6.0, 4.0, 0.12)
			return amount * 3.0
		info["note"] = "SEALED"
		return amount * 0.4

	# ---- hunting ----
	func hunt(m: Monster, delta: float) -> void:
		if not (m.target is Player):
			m.behaviour = "passing sentence"
			m.legacy_chase(delta)
			return
		var p := m.target as Player
		var gp := m.global_position
		var tp := m._target_pos(p)
		var fl := flat(gp, tp)
		var d := gp.distance_to(tp)
		if m.mem.get("sweep", false):
			_sweep_tick(m, delta, p)
			return
		var cross_on: bool = m.mem.get("cross", null) != null
		if cross_on:
			_cross_tick(m, delta, p)
		# the board
		if m.special_cd2 <= 0.0 and d < 34.0:
			m.special_cd2 = 10.0 if m.phase >= 3 else 20.0
			m.behaviour = "calling the board"
			m.bark(Monster.BARKS_CHAIRMAN)
			m.start_attack("summon", 1.4)
			return
		if cross_on:
			m.behaviour = "the cross turns"
			m.hold(delta)
			return
		if m.phase >= 3 and m.age_t >= float(m.mem.get("cross_next", 0.0)):
			m.mem["cross_next"] = m.age_t + 1.2 + CROSS_ON + CROSS_OFF
			m.behaviour = "the pyramid cracks open"
			m.bark(["RESTRUCTURING.", "ALL ASSETS: LIQUIDATE."])
			SFX.play_3d("eye_beam", BrainBoss.eye_of(m), 5.0, 0.45, 90.0)
			_cross_on(m, false)
			m.start_attack("cross", 1.2, -1.0, "howl")
			return
		if m.phase >= 2:
			if m.age_t >= float(m.mem.get("tp_t", 0.0)) or (fl < 6.0 and m.age_t >= float(m.mem.get("tp_t", 0.0)) - 6.0):
				m.mem["tp_t"] = m.age_t + m.rng.randf_range(10.0, 14.0)
				m.behaviour = "stepping out"
				SFX.play_3d("blink", gp + Vector3.UP, 2.0, 0.7, 60.0)
				Combat.flash_light(gp + Vector3.UP * 1.5, Color(0.6, 0.85, 1.0), 6.0, 4.0, 0.5)
				m.start_attack("blink", 0.55, -1.0, "point")
				return
			if m.age_t >= float(m.mem.get("band_t", 0.0)) and m.sees_target and fl < 40.0:
				m.mem["band_t"] = m.age_t + m.rng.randf_range(8.0, 11.0)
				m.behaviour = "freezing the floor"
				m.bark(["THE FLOOR IS MINE.", "YOU ARE ON THIN ICE."])
				SFX.play_3d("freeze_crack", gp + Vector3.UP * 2.0, 4.0, 0.8, 90.0)
				m.start_attack("bands", 0.9, -1.0, "point")
				return
		if m.special_cd <= 0.0 and m.sees_target and d > 5.0 and d < 34.0:
			m.special_cd = m.rng.randf_range(6.0, 8.0) if m.phase >= 2 else m.rng.randf_range(7.0, 9.5)
			m.behaviour = "the pyramid opens"
			var side := 1.0 if m.rng.randf() < 0.5 else -1.0
			var yaw := BrainBoss.yaw_of(tp - gp)
			m.mem["sw_a0"] = yaw + side * SWEEP_HALF
			m.mem["sw_a1"] = yaw - side * SWEEP_HALF
			m.mem["open_t"] = m.age_t + 1.3 + SWEEP_T + 0.5
			BrainBoss.eye_tell(m, 1.3, 0.0, 0.25, yaw + side * SWEEP_HALF)
			return
		# keeping his distance: he does not close, and he does not let you close
		if fl < 9.0 and flat(gp, m.home) < maxf(m.leash, 20.0):
			m.behaviour = "withdrawing"
			m.move_to(gp + BrainBoss.flat_dir(tp, gp) * 4.0, float(m.def.walk) * 1.7, delta)
			m._face(tp - gp, delta * 6.0)
		elif not m.sees_target and flat(gp, m.chase_goal()) > 14.0:
			m.behaviour = "gliding after you"
			m.move_to(m.chase_goal(), float(m.def.walk) * 1.6, delta)
		else:
			m.behaviour = "presiding"
			m.hold(delta, tp, 4.0)

	func blow(m: Monster, attack: String) -> bool:
		match attack:
			"beam":
				# the fixed line becomes the sweeping beam
				for e in m.parts.eyes:
					(e as Node3D).scale = Vector3.ONE
				m.mem["sweep"] = true
				m.mem["sw_t0"] = m.age_t
				m.mem["sw_hit"] = -9.0
				m.mem["sw_tick"] = 0.0
				var ln = m.mem.get("line", null)
				if ln != null and is_instance_valid(ln):
					(ln as Line).until = m.age_t + SWEEP_T
					(ln as Line).lock = SWEEP_T + 1.0
					(ln as Line).rate = 0.0
				SFX.play_3d("eye_beam", BrainBoss.eye_of(m), 3.0, 0.8, 90.0)
				return true
			"cross":
				_cross_on(m, true)
				return true
			"bands":
				_bands(m)
				return true
			"blink":
				_blink(m)
				return true
		return false       # "summon" is the legacy thaw of the board

	# The sweep: the beam turns from one side of the survivor to the other, low along the floor. It
	# stops at the first wall or spire; a survivor in the air is over it.
	func _sweep_tick(m: Monster, delta: float, p: Player) -> void:
		m.behaviour = "sweeping the eye"
		var k := (m.age_t - float(m.mem.get("sw_t0", 0.0))) / SWEEP_T
		var yaw := lerp_angle(float(m.mem.get("sw_a0", 0.0)), float(m.mem.get("sw_a1", 0.0)), clampf(k, 0.0, 1.0))
		var ln = m.mem.get("line", null)
		if ln != null and is_instance_valid(ln):
			(ln as Line).yaw = yaw
		m.hold(delta, m.global_position + BrainBoss.dir_of(yaw) * 5.0, 10.0)
		m.mem["sw_tick"] = float(m.mem.get("sw_tick", 0.0)) - delta
		if float(m.mem.sw_tick) <= 0.0:
			m.mem["sw_tick"] = 0.07
			var from := BrainBoss.eye_of(m)
			var pf := p.global_position
			var fl := maxf(2.0, flat(from, pf))
			var aim := Vector3(from.x, pf.y + 0.6, from.z) + BrainBoss.dir_of(yaw) * fl
			var dir := (aim - from).normalized()
			var q := PhysicsRayQueryParameters3D.create(from, from + dir * 36.0, 1 | 2)
			var hit := m.get_world_3d().direct_space_state.intersect_ray(q)
			var end: Vector3 = hit.position if not hit.is_empty() else from + dir * 36.0
			Combat.tracer(from, end, Color(1.0, 0.85, 0.35))
			if not hit.is_empty() and m.rng.randf() < 0.4:
				Combat.impact(hit.position, hit.normal, Combat.surface_of(hit.collider))
			if m.age_t - float(m.mem.get("sw_hit", -9.0)) > 0.6 and p.is_on_floor() and _near_seg(pf, from, end, 0.6):
				m.mem["sw_hit"] = m.age_t
				GameData.take_damage(m.dmg * 0.55, m.display_name, m.global_position)
				p.trauma = minf(1.0, p.trauma + 0.4)
		if k >= 1.0:
			m.mem["sweep"] = false
			if ln != null and is_instance_valid(ln):
				(ln as Node).queue_free()
			m.mem.erase("line")

	static func _near_seg(p: Vector3, a: Vector3, b: Vector3, r: float) -> bool:
		var a2 := Vector2(a.x, a.z)
		var b2 := Vector2(b.x, b.z)
		var p2 := Vector2(p.x, p.z)
		var ab := b2 - a2
		var l2 := ab.length_squared()
		if l2 < 0.01:
			return false
		var t := clampf((p2 - a2).dot(ab) / l2, 0.0, 1.0)
		return p2.distance_to(a2 + ab * t) < r

	# Three bands of floor across the line between him and the survivor, one of them under their feet.
	func _bands(m: Monster) -> void:
		var p := player(m)
		if p == null or p.dead:
			return
		var gp := m.global_position
		var pp := p.global_position
		var axis := BrainBoss.flat_dir(gp, pp)
		var yaw := BrainBoss.yaw_of(axis)
		var f0 := BrainBoss.floor_at(m, pp)
		var fy := f0.y if f0 != Vector3.INF else pp.y
		var centres: Array[Vector3] = []
		for k: float in [-6.0, 0.0, 6.0]:
			var c := Vector3(pp.x, fy, pp.z) + axis * k
			centres.append(c)
			BrainBoss.mark(c, Vector2(26.0, 3.0), 1.4, Color(0.6, 0.88, 1.0), yaw)
		var dmg := m.dmg * 0.5
		var who := m.display_name
		BrainBoss.later(m, 1.4, func() -> void:
			var w := Combat.world()
			if w == null:
				return
			var pl := w.get_tree().get_first_node_in_group("player") as Player
			SFX.play_3d("freeze_crack", centres[1], 5.0, 1.0, 90.0)
			for c: Vector3 in centres:
				BrainBoss.puff(c + Vector3.UP * 0.2, Vector3.UP, Color(0.85, 0.95, 1.0, 0.8), 14, 3.0, 0.45, 0.8, 70.0)
				if pl == null or pl.dead or not pl.is_on_floor():
					continue
				var rel := pl.global_position - c
				if absf(rel.y) < 2.0 and absf(rel.dot(axis)) < 1.5 and absf(rel.dot(axis.cross(Vector3.UP))) < 13.0:
					GameData.take_damage(dmg, who, c)
					BrainBoss.chill(pl, 2.6, 0.5)
					pl = null)

	# He steps out of the air at the dais furthest from the survivor.
	func _blink(m: Monster) -> void:
		if not m.mem.has("dais"):
			var ds: Array[Vector3] = []
			for i in 4:
				var a := TAU * i / 4.0 + 0.3
				var f := BrainBoss.floor_at(m, m.home + Vector3(cos(a) * 10.0, 0, sin(a) * 10.0), 3.0, 8.0)
				if f != Vector3.INF and absf(f.y - m.home.y) < 3.0:
					ds.append(f)
			m.mem["dais"] = ds
		var ds2: Array = m.mem.dais
		var p := player(m)
		var best := Vector3.INF
		var bd := -1.0
		for q: Vector3 in ds2:
			if flat(q, m.global_position) < 5.0:
				continue
			var s := flat(q, p.global_position) if p != null else m.rng.randf()
			if s > bd:
				bd = s
				best = q
		if best == Vector3.INF:
			return
		var from := m.global_position
		Combat.blood(from + Vector3.UP * 1.5, Vector3.UP, Color(0.8, 0.92, 1.0), 16)
		Combat.flash_light(from + Vector3.UP * 1.5, Color(0.6, 0.85, 1.0), 7.0, 4.0, 0.3)
		m.global_position = best + Vector3.UP * 0.15
		m.velocity = Vector3.ZERO
		m.path = PackedVector3Array()
		if p != null:
			m._face(p.global_position - m.global_position, 1.0)
		SFX.play_3d("blink", m.global_position + Vector3.UP, 2.0, 0.9, 60.0)
		SFX.play_3d("freeze_crack", m.global_position + Vector3.UP, 0.0, 1.2, 60.0)
		Combat.flash_light(m.global_position + Vector3.UP * 1.5, Color(1.0, 0.85, 0.4), 7.0, 4.0, 0.3)

	# ---- the cross ----
	func _cross_on(m: Monster, hot: bool) -> void:
		var cr = m.mem.get("cross", null)
		if cr == null or not is_instance_valid(cr):
			var w := Combat.world()
			if w == null:
				return
			if BrainBoss._rod == null:
				BrainBoss._rod = BoxMesh.new()
				BrainBoss._rod.size = Vector3(1.0, 1.0, 1.0)
			var n := Node3D.new()
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			for i in 4:
				var mi := MeshInstance3D.new()
				mi.mesh = BrainBoss._rod
				mi.material_override = mat
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				n.add_child(mi)
			w.add_child(n)
			n.set_meta("mat", mat)
			m.mem["cross"] = n
			m.mem["cross_yaw"] = m.rotation.y + PI * 0.25
			m.mem["cross_len"] = [CROSS_REACH, CROSS_REACH, CROSS_REACH, CROSS_REACH]
			cr = n
		var mat2 := (cr as Node3D).get_meta("mat") as StandardMaterial3D
		mat2.albedo_color = Color(1.0, 0.9, 0.55, 0.95) if hot else Color(1.0, 0.8, 0.3, 0.25)
		m.mem["cross_hot"] = hot
		if hot:
			m.mem["cross_t"] = m.age_t + CROSS_ON
			m.mem["cross_hit"] = -9.0
			SFX.play_3d("eye_beam", BrainBoss.eye_of(m), 4.0, 0.9, 100.0)
		_cross_place(m)

	func _cross_off(m: Monster) -> void:
		var cr = m.mem.get("cross", null)
		if cr != null and is_instance_valid(cr):
			(cr as Node).queue_free()
		m.mem["cross"] = null

	func _cross_lengths(m: Monster) -> void:
		var from := m.global_position + Vector3.UP * 0.75
		var yaw := float(m.mem.get("cross_yaw", 0.0))
		var lens: Array = m.mem.get("cross_len", [CROSS_REACH, CROSS_REACH, CROSS_REACH, CROSS_REACH])
		var space := m.get_world_3d().direct_space_state
		for i in 4:
			var dir := BrainBoss.dir_of(yaw + PI * 0.5 * i)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + dir * CROSS_REACH, 1 | 2))
			lens[i] = CROSS_REACH if hit.is_empty() else from.distance_to(hit.position)
		m.mem["cross_len"] = lens

	func _cross_place(m: Monster) -> void:
		var cr = m.mem.get("cross", null)
		if cr == null or not is_instance_valid(cr):
			return
		var n := cr as Node3D
		var from := m.global_position + Vector3.UP * 0.75
		var yaw := float(m.mem.get("cross_yaw", 0.0))
		var lens: Array = m.mem.get("cross_len", [CROSS_REACH, CROSS_REACH, CROSS_REACH, CROSS_REACH])
		var thick := 0.16 if m.mem.get("cross_hot", false) else 0.05
		n.global_transform = Transform3D(Basis.IDENTITY, from)
		for i in 4:
			var dir := BrainBoss.dir_of(yaw + PI * 0.5 * i)
			var span := float(lens[i])
			(n.get_child(i) as Node3D).transform = Transform3D(Basis.looking_at(dir, Vector3.UP).scaled(Vector3(thick, thick, span)), dir * span * 0.5)

	func _cross_tick(m: Monster, delta: float, p: Player) -> void:
		if not m.mem.get("cross_hot", false):
			_cross_place(m)
			return
		if m.age_t >= float(m.mem.get("cross_t", 0.0)):
			_cross_off(m)
			return
		var yaw := float(m.mem.get("cross_yaw", 0.0)) + delta * 0.28
		m.mem["cross_yaw"] = yaw
		_cross_place(m)
		if m.age_t - float(m.mem.get("cross_hit", -9.0)) < 0.7 or not p.is_on_floor():
			return
		var from := m.global_position
		var pp := p.global_position
		if absf(pp.y - from.y) > 2.5:
			return
		var lens: Array = m.mem.get("cross_len", [CROSS_REACH, CROSS_REACH, CROSS_REACH, CROSS_REACH])
		for i in 4:
			var dir := BrainBoss.dir_of(yaw + PI * 0.5 * i)
			if _near_seg(pp, from + dir * 1.2, from + dir * float(lens[i]), 0.55):
				m.mem["cross_hit"] = m.age_t
				GameData.take_damage(m.dmg * 0.4, m.display_name, from)
				p.trauma = minf(1.0, p.trauma + 0.35)
				Combat.flash_light(pp + Vector3.UP, Color(1.0, 0.85, 0.4), 4.0, 3.0, 0.15)
				break
