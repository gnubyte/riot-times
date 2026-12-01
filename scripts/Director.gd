extends Node
# The Director paces the wasteland: the clock (20 real minutes per day), the ambient
# population around you (cast as ENCOUNTERS: compositions with roles, see the block at the
# end of this file), HORDE RUSHES once you've been comfortable too long (a swarm with a
# spine: a screamer whose death breaks it), Haven SIEGES every third night (five named
# waves), night hunters (werewolves, vampires, a roaming Gaunt), psycho gangs and Scrapjaw
# roadblocks, thawing Illuminati executives, rogue Sentinel mechs and screamer reinforcements.

class_name Director

const DAY_SECONDS := 1200.0
const HORDE_DIST := 62.0      # how far out a horde rush gathers (out of sight, half a minute away)
const POP := {"haven": 2, "wild": 7, "forest": 3, "downtown": 14, "mall": 3, "sublevel": 1, "raider": 1, "military": 7, "lab": 1}

var world: World
var dynamic: Array = []
var calm_t := 0.0
var horde_cd := 260.0
var _spawn_t := 4.0
var _queue: Array = []
var _was_night := false
var _siege_day := -1
var siege_active := false
var siege_wave := 0
var siege_t := 0.0
var siege_mobs: Array = []
var _warned_day := -1
var _night_gaunt: Monster = null
var _gaunt_rolled_day := -1
var _heartbeat_t := 0.0
var _rng := RandomNumberGenerator.new()
# A rush knows where the survivor is. Monsters spawned with "rush" start 60-80 m out, far beyond
# their own eyes, and used to lose a quarry they had never seen after 12 s and wander off where
# they stood: hordes were announced and never arrived. For RUSH_KEEP seconds the Director keeps
# them pointed at the survivor; after that they are ordinary monsters again.
const RUSH_KEEP := 75.0
var _rushers: Array = []      # [Monster, seconds left]
var _rush_t := 0.0
# Every composition the Director has cast and that still has someone standing: {name, at, mons,
# props, pending}. Its props (a barrel fire, a lookout's crate) go when the last of its cast has.
var encounters: Array = []
# The horde's spine: the screamer in the middle of a rush. While it lives its voice carries (it
# can be found); when it dies the rush is over (_horde_break).
var _spine: Monster = null
var _spine_set := false
var _spine_t := 0.0
var horde_breaks := 0         # (read by the smoke test)
var _first_day_cd := 0.0
var _roads_open := true       # Day One was already done last frame (false -> true opens the grace)

func _ready() -> void:
	add_to_group("director")
	_rng.randomize()
	_was_night = GameData.is_night()

func _process(delta: float) -> void:
	if world == null or world.player == null or not GameData.alive:
		return
	_clock(delta)
	_drain_queue()
	var p := world.player
	if _gas_wave_t > 0.0:
		_gas_tick(delta)
	_rush_t -= delta
	if _rush_t <= 0.0 and not _rushers.is_empty():
		_rush_t = 1.0
		_spine_tick(p)
		_keep_rush(p)
		if _rushers.is_empty():
			_spine_set = false      # the rush has run its course: whatever is left is just the dead
	var engaged := false
	for m in get_tree().get_nodes_in_group("monsters"):
		# hunting, searching for or stalking the survivor all count: no horde on top of a fight
		if m.is_engaged(p):
			engaged = true
			break
	calm_t = 0.0 if engaged else calm_t + delta
	_spawn_t -= delta
	if _spawn_t <= 0.0:
		_spawn_t = 2.5
		_population()
	horde_cd -= delta
	# the first outing on the roads is not met by a rush: five minutes' grace from the moment
	# Day One is done
	var roads_open := Journey.dayone_done()
	if roads_open and not _roads_open:
		horde_cd = maxf(horde_cd, 300.0)
	_roads_open = roads_open
	var zone := world.zone_at(p.global_position)
	# no horde on a survivor still walking Day One: the mini-mart ambush is that day's fight
	if horde_cd <= 0.0 and calm_t > 70.0 and zone in ["downtown", "wild", "military", "forest"] and Journey.dayone_done() and OS.get_environment("RT_NO_HORDES") != "1":
		horde_rush()
	_siege(delta)
	# low-HP heartbeat
	if GameData.hp < GameData.hp_max() * 0.3:
		_heartbeat_t -= delta
		if _heartbeat_t <= 0.0:
			_heartbeat_t = 0.85
			SFX.play("heartbeat", -6.0)

# ---------------- clock ----------------
func _clock(delta: float) -> void:
	var t := GameData.time_of_day() + delta * 24.0 / DAY_SECONDS
	if t >= 24.0:
		t -= 24.0
		GameData.world["day"] = GameData.day() + 1
		GameData.stats["days"] = int(GameData.stats.get("days", 0)) + 1
		GameData.banner("DAY %d" % GameData.day(), "You made it through another night.", Color(1.0, 0.85, 0.5))
		GameData.add_xp(60)
	GameData.world["time"] = t
	var night := GameData.is_night()
	if night != _was_night:
		_was_night = night
		if night:
			GameData.banner("NIGHT FALLS", "Colder. Darker. Louder. Better loot, worse company.", Color(0.6, 0.7, 1.0))
		else:
			GameData.banner("DAWN", "The night hunters crawl back into the dark.", Color(1.0, 0.8, 0.5))
	if GameData.is_siege_night() and t >= 19.0 and t < 22.0 and _warned_day != GameData.day():
		_warned_day = GameData.day()
		GameData.banner("SIEGE TONIGHT", "The horde comes for Haven at 22:00. Man the gates.", Color(1.0, 0.35, 0.25))
		SFX.play("bell", -2.0)

func skip_hours(h: float) -> void:
	var t := GameData.time_of_day() + h
	while t >= 24.0:
		t -= 24.0
		GameData.world["day"] = GameData.day() + 1
	GameData.world["time"] = t
	_was_night = GameData.is_night()

func hostiles_near(pos: Vector3, r: float) -> int:
	var n := 0
	for m in get_tree().get_nodes_in_group("monsters"):
		if m.faction in ["undead", "beast", "raider", "illuminati", "mech"] and (m as Node3D).global_position.distance_to(pos) < r:
			n += 1
	return n

# ---------------- population ----------------
func _population() -> void:
	var p := world.player.global_position
	var zone := world.zone_at(p)
	var night := GameData.is_night()
	for i in range(dynamic.size() - 1, -1, -1):
		var m = dynamic[i]
		if not is_instance_valid(m) or m.dead:
			dynamic.remove_at(i)
			continue
		if (m as Node3D).global_position.distance_to(p) > 160.0 and not m.horde and not m.stalking:
			m.queue_free()
			dynamic.remove_at(i)
	var budget: int = POP.get(zone, 5)
	if night:
		budget = int(budget * 1.6) + 2
	# Day One is a first outing, not a siege: a thin scatter of walkers on the road until it is done
	var first_day := not Journey.dayone_done()
	if first_day:
		budget = mini(budget, 3)
		_first_day_cd -= 2.5      # this runs every 2.5 s
	var near := 0
	for m in dynamic:
		if (m as Node3D).global_position.distance_to(p) < 110.0:
			near += 1
	_enc_cleanup(p)
	if near < budget and not (first_day and _first_day_cd > 0.0):
		var under := zone in ["mall", "sublevel", "lab"]
		var sp := _spawn_point(p, 45.0, 85.0, under)
		if sp != Vector3.INF:
			if first_day:
				# one at a time, and not straight after the last: the dead on the first road are a
				# trickle that never empties a starting kit before the mini-mart
				var kind := _pick_kind(zone, night)
				if zone == "wild" and kind == "runner":
					kind = "walker"
				_first_day_cd = 35.0
				_queue.append([kind, sp, {}])
			else:
				var pick := _pick_encounter(zone, night, budget - near, sp)
				queue_encounter(String(pick.name), sp, pick.o)
	_specials(zone, night, p)
	if night:
		if zone == "forest" and _count("werewolf") < 2 and _rng.randf() < 0.25:
			var wp := _spawn_point(p, 50.0, 80.0, false)
			if wp != Vector3.INF:
				queue_encounter("wolf_den", wp, {"extra": {"night_only": true}})
		if zone in ["downtown", "wild"] and _count("vampire") < 2 and _rng.randf() < 0.18:
			var vp := _spawn_point(p, 45.0, 75.0, false)
			if vp != Vector3.INF:
				queue_encounter("vampire_roost", vp, {"extra": {"night_only": true}})
		if zone == "downtown" and _gaunt_rolled_day != GameData.day() and GameData.time_of_day() > 21.0:
			_gaunt_rolled_day = GameData.day()
			if _rng.randf() < 0.4 and (_night_gaunt == null or not is_instance_valid(_night_gaunt)):
				var gp := _spawn_point(p, 90.0, 120.0, false)
				if gp != Vector3.INF:
					_night_gaunt = world.spawn_monster("gaunt", gp, 8, {"night_only": true, "leash": 200.0, "name": "The Gaunt"})
					dynamic.append(_night_gaunt)
					SFX.play("gaunt_shriek", -10.0, 0.8)
					GameData.game_message("Something shrieks in the distance. Keep quiet tonight.", Color(0.8, 0.8, 0.9))

# The rarer wanderers: frozen executives left in their ice out in the wastes, and rogue
# Sentinel mechs patrolling out of Camp Halberd.
func _specials(zone: String, night: bool, p: Vector3) -> void:
	if not Journey.dayone_done():
		return      # no thawing executives or rogue mechs on the road to a new survivor's first run
	# ... and none out in the open wastes until they are level 7 (a pack of them killed a level 5
	# survivor two minutes after they reached it): one at a time until level 10, packs after
	var green := GameData.level < 7
	if zone in ["wild", "forest"] and not green and _count("exec") < 3 and _rng.randf() < 0.05:
		var ep := _spawn_point(p, 40.0, 75.0, false)
		if ep != Vector3.INF:
			queue_encounter("frozen_boardroom", ep, {"n": (1 if GameData.level < 10 else _rng.randi_range(1, 3))})
	if zone == "lab" and _count("exec") < 2 and _rng.randf() < 0.08:
		var lp := _spawn_point(p, 20.0, 40.0, true)
		if lp != Vector3.INF:
			queue_encounter("frozen_boardroom", lp, {"n": 1, "extra": {"leash": 20.0}})
	var mech_cap := 2 if zone == "military" else 1
	var mech_odds := 0.06 if zone == "military" else (0.012 if zone in ["wild", "raider"] else 0.0)
	if night:
		mech_odds *= 1.5
	if green and zone != "military":
		mech_odds = 0.0
	if _count("mech") < mech_cap and _rng.randf() < mech_odds:
		var mp := _spawn_point(p, 60.0, 95.0, false)
		if mp != Vector3.INF:
			_queue.append(["mech", mp, {"leash": 70.0}])

func _count(kind: String) -> int:
	var n := 0
	for m in dynamic:
		if is_instance_valid(m) and m.kind == kind:
			n += 1
	return n

# What to cast next: a weighted draw from the zone's table for the time of day, past the
# survivor's level gates, cut down to what the budget has room for. {"name", "o"}
func _pick_encounter(zone: String, night: bool, room: int, at: Vector3) -> Dictionary:
	var key := zone if TABLES.has(zone) else ("under" if zone in ["mall", "sublevel", "lab"] else "wild")
	var tab: Dictionary = TABLES[key]
	var rows: Array = tab.get("night", tab.day) if night else tab.day
	var total := 0.0
	var ok: Array = []
	for row: Array in rows:
		if GameData.level < int(row[2]):
			continue
		ok.append(row)
		total += float(row[1])
	var name := "drifters"
	var roll := _rng.randf() * total
	for row: Array in ok:
		roll -= float(row[1])
		if roll <= 0.0:
			name = String(row[0])
			break
	var o := {}
	var lvl := world.zone_level(at)
	room = maxi(1, room)
	if enc_specs(name, lvl, o).size() > room + 1:
		o["n"] = room
		if enc_specs(name, lvl, o).size() > room + 1:
			name = "drifters"
			o = {"n": mini(room, 3)}
	return {"name": name, "o": o}

# Cast a composition at a place and queue its members (a few are spawned a frame). The record
# it returns fills in as they arrive: rec.mons, rec.pending.
func queue_encounter(name: String, at: Vector3, o := {}, yaw := INF) -> Dictionary:
	var rec := enc_resolve(world, name, at, yaw if yaw != INF else _rng.randf() * TAU, -1, o)
	for e: Array in rec.members:
		var opts: Dictionary = e[3]
		opts["_enc"] = rec
		_queue.append([e[0], e[1], opts])
	encounters.append(rec)
	return rec

func _enc_cleanup(p: Vector3) -> void:
	for i in range(encounters.size() - 1, -1, -1):
		var rec: Dictionary = encounters[i]
		if int(rec.pending) > 0:
			continue
		var alive := false
		for m in rec.mons:
			if is_instance_valid(m) and not m.dead:
				alive = true
				break
		if alive:
			continue
		var at: Vector3 = rec.at
		if not (rec.props as Array).is_empty() and Vector2(at.x - p.x, at.z - p.z).length() < 45.0:
			continue        # not while they are looking at it
		for pr in rec.props:
			if is_instance_valid(pr):
				(pr as Node).queue_free()
		encounters.remove_at(i)

# (Day One's trickle still draws single kinds: its pacing is tuned and pinned.)
func _pick_kind(zone: String, night: bool) -> String:
	var r := _rng.randf()
	# psycho gangs roam once Day One is done: a new survivor's first drive meets the dead, not them.
	# Out in the open wastes they wait until level 5 as well (a gang of four and a bomber is not a
	# fight for the starting kit); downtown and round Scrapjaw Yard they are there from the start.
	var gangs := Journey.dayone_done() and (zone != "wild" or GameData.level >= 5)
	if zone in ["wild", "downtown", "raider"] and gangs and _rng.randf() < (0.1 if zone != "raider" else 0.5):
		return "psycho"
	match zone:
		"forest":
			if not night and r < 0.5:
				return "deer" if _rng.randf() < 0.6 else "boar"
			return "walker" if r < 0.85 else "runner"
		"military":
			if r < 0.08: return "brute"
			if r < 0.13: return "screamer"
			return "runner" if r < 0.5 else "walker"
		"downtown":
			if r < 0.05: return "brute"
			if r < 0.09: return "screamer"
			if r < 0.15: return "bloater"
			return "runner" if r < (0.45 if night else 0.32) else "walker"
	return "runner" if r < (0.35 if night else 0.22) else "walker"

func _spawn_point(p: Vector3, rmin: float, rmax: float, underground: bool) -> Vector3:
	var space := world.get_world_3d().direct_space_state
	var cam := world.player.cam
	for attempt in 12:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(rmin, rmax)
		var q := p + Vector3(cos(a) * r, 0, sin(a) * r)
		if absf(q.x) > 300.0 or absf(q.z) > 300.0:
			continue
		var from := Vector3(q.x, (p.y + 2.5) if underground else 120.0, q.z)
		var rq := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * (12.0 if underground else 200.0), 1 | 2)
		var hit := space.intersect_ray(rq)
		if hit.is_empty():
			continue
		q = hit.position + Vector3(0, 0.4, 0)
		if underground and absf(q.y - p.y) > 3.0:
			continue
		if not underground and q.y > 3.0 and world.zone_at(q) != "downtown":
			continue
		var z := world.zone_at(q)
		if z == "haven":
			continue
		var to := q + Vector3(0, 1.2, 0) - cam.global_position
		if (-cam.global_transform.basis.z).dot(to.normalized()) > 0.45 and to.length() < 75.0:
			var los := PhysicsRayQueryParameters3D.create(cam.global_position, q + Vector3(0, 1.2, 0), 1 | 2)
			if space.intersect_ray(los).is_empty():
				continue
		return q
	return Vector3.INF

func _drain_queue() -> void:
	var n := 0
	while not _queue.is_empty() and n < 3:
		n += 1
		var e: Array = _queue.pop_front()
		var opts: Dictionary = e[2]
		var rec = opts.get("_enc", null)
		opts.erase("_enc")
		var m := world.spawn_monster(e[0], e[1], int(opts.get("level", -1)), opts)
		dynamic.append(m)
		if rec != null:
			(rec.mons as Array).append(m)
			rec.pending = int(rec.pending) - 1
			if int(rec.pending) <= 0:
				enc_link(rec.mons)
		if opts.get("rush", false) and String(opts.get("role", "")) == "spine":
			_spine = m
			_spine_set = true
			_spine_t = 5.0
		if opts.get("rush", false):
			m.target = world.player
			m.awareness = 2.0
			m.horde = true
			m.last_seen = world.player.global_position
			m._set_state("chase")
			m.tell(world.player.global_position)
			_rushers.append([m, RUSH_KEEP])
		elif opts.has("goto"):
			m.investigate_pos = opts.goto
			m._set_state("investigate")
		if opts.get("siege", false):
			siege_mobs.append(m)

func _keep_rush(p: Player) -> void:
	var pp := p.global_position
	for i in range(_rushers.size() - 1, -1, -1):
		var r: Array = _rushers[i]
		var m: Monster = r[0] if is_instance_valid(r[0]) else null
		r[1] = float(r[1]) - 1.0
		if m == null or m.dead or float(r[1]) <= 0.0 or p.dead:
			_rushers.remove_at(i)
			continue
		m.lost_t = 0.0
		m.last_seen = pp
		if m.state != "chase" and m.state != "scream" and m.stagger <= 0.0:
			m.target = p
			m._set_state("chase")
		# a rush knows where the survivor is for as long as it lasts (a brain's hunt runs on known_pos,
		# and one that had started searching goes back to hunting)
		m.tell(pp)
		_beeline(m, pp)

# The navmesh is a handful of islands (downtown, Haven, the gas station, the camps); the open
# wastes between them have none. Asked for a path from one bare patch of desert to another, the
# pathfinder answers with the nearest island, and a monster that follows it walks away from its
# quarry. A rusher standing off the mesh (or one that has reached the edge of its island while
# the survivor is out in the open) is handed a one-point path instead: straight at the survivor.
func _beeline(m: Monster, pp: Vector3) -> void:
	if not World.nav_ready:
		return
	var map := world.get_world_3d().navigation_map
	var mp := m.global_position
	var m_off := NavigationServer3D.map_get_closest_point(map, mp).distance_to(mp) > 2.5
	if not m_off:
		var edge := NavigationServer3D.map_get_closest_point(map, pp)
		if edge.distance_to(pp) < 2.5 or edge.distance_to(mp) > 4.0:
			return      # both on the mesh, or still on its way to the island's edge: the pathfinder has it
	m.path = PackedVector3Array([pp])
	m.path_i = 0
	m._path_goal = pp
	m.repath_t = 3.0      # hold the straight line until the next look, a second from now

# ---------------- events ----------------
func horde_rush() -> void:
	var p := world.player.global_position
	horde_cd = _rng.randf_range(300.0, 470.0) * (0.7 if GameData.is_night() else 1.0)
	calm_t = 0.0
	var count := clampi(14 + GameData.day() * 2 + (8 if GameData.is_night() else 0), 14, 38)
	# A horde is a swarm on purpose, but it has a shape: a SCREAMER in the middle driving it (the
	# spine: kill it and the rush breaks), a BRUTE at the front once the survivor is past the first
	# levels (two for a seasoned one facing a big horde), walkers in the body behind it, runners
	# out on both flanks.
	var plan: Array = [["screamer", "spine"]]
	if GameData.level >= 4:
		plan.append(["brute", "breaker"])
	if GameData.level >= 9 and count >= 24:
		plan.append(["brute", "breaker"])
	while plan.size() < count:
		plan.append(["runner", "flank"] if _rng.randf() < 0.55 else ["walker", "body"])
	var a := _rng.randf() * TAU
	var center := p + Vector3(cos(a), 0, sin(a)) * HORDE_DIST
	var spawned := 0
	var fl := 0
	# if the chosen side is unspawnable (safe zone, rooftops, cliffs), swing round
	# to another bearing so the horde never fizzles
	for tries in 6:
		var to_p := Vector3(-cos(a), 0, -sin(a))
		var side := Vector3(-to_p.z, 0, to_p.x)
		var left: Array = []
		for e: Array in plan:
			var c := center
			var r := 14.0
			match String(e[1]):
				"spine":
					r = 5.0
				"breaker":
					c = center + to_p * 9.0
					r = 5.0
				"body":
					c = center + to_p * 3.0
					r = 11.0
				"flank":
					fl += 1
					c = center + side * (16.0 if fl % 2 == 0 else -16.0) + to_p * 4.0
					r = 8.0
			var sp := _spawn_point(c, 0.0, r, false)
			if sp == Vector3.INF:
				left.append(e)
				continue
			_queue.append([e[0], sp, {"rush": true, "enc": "horde", "role": e[1]}])
			spawned += 1
		plan = left
		if spawned >= int(count * 0.7):
			break
		a += TAU / 6.0 + _rng.randf_range(-0.3, 0.3)
		center = p + Vector3(cos(a), 0, sin(a)) * HORDE_DIST
	if spawned == 0:
		horde_cd = 45.0      # nowhere to come from just now: try again soon instead of in six minutes
	if spawned > 0:
		GameData.banner("HORDE INCOMING", "A screamer is driving them. Kill it and they lose the scent. Or run.", Color(1.0, 0.3, 0.2))
		SFX.play("horde", 0.0, 0.9)
		SFX.play_3d("scream", center, 10.0, 0.9, 200.0)

# Once a second while a rush lasts. The screamer at the heart of a horde can be found by ear: until
# it has the survivor in sight and screams for itself, its voice carries from where it is.
func _spine_tick(p: Player) -> void:
	if not _spine_set:
		return
	if not is_instance_valid(_spine) or _spine.dead:
		_horde_break(p)
		return
	_spine_t -= 1.0
	if _spine_t <= 0.0:
		_spine_t = 7.0
		if int(_spine.mem.get("screams", 0)) == 0 or _spine.global_position.distance_to(p.global_position) > 45.0:
			SFX.play_3d("scream", _spine.global_position + Vector3.UP * 1.7, 3.0, 1.05, 170.0)

# The screamer is dead: the frenzy ends early. The horde stops being a horde: nothing points it
# at the survivor any more, and every one of them that is not already on top of them loses the
# scent where it stands (it has to find them again with its own eyes, like any of the dead).
func _horde_break(p: Player) -> void:
	_spine_set = false
	_spine = null
	horde_breaks += 1
	var pp := p.global_position
	var left := 0
	for i in range(_rushers.size() - 1, -1, -1):
		var mv = (_rushers[i] as Array)[0]
		if is_instance_valid(mv) and String(mv.get_meta("enc", "")) != "horde":
			continue        # (the mini-mart's pack is not the horde's)
		_rushers.remove_at(i)
		if not is_instance_valid(mv) or mv.dead:
			continue
		var m: Monster = mv
		left += 1
		m.horde = false
		m.mem["frenzy_t"] = -1.0
		if m.global_position.distance_to(pp) > 8.0 and m.windup <= 0.0:
			m.give_up()
			m.awareness = 0.0
			m.stagger = maxf(m.stagger, _rng.randf_range(0.5, 1.3))
			m.play_pose("stumble", 1.0)
	GameData.banner("THE SCREAMER IS DOWN", "The horde loses the scent. %d of them left, and none of them knows where you are." % left, Color(0.55, 1.0, 0.6))

# The first time a survivor turns over the Last Chance Gas mini-mart (the third thing they open
# in there), the noise carries. One of the dead was in the mart all along and gets up behind
# them, another is already at the door, two more come round from the back and a runner comes down
# the road; eight seconds later a second runner and a straggler arrive from the other side. They
# are the survivor's own level: a small fight the starting kit wins, usually a bite or two the
# worse for it. Once per survivor. Called by World.mart_search.
const GAS_WAVE2 := 8.0
var _gas_wave_t := -1.0
func ambush_gas() -> void:
	if GameData.stats.get("gas_ambush", false) or world == null:
		return
	GameData.stats["gas_ambush"] = true
	var m := World.GAS + Vector3(8, 0, 4)
	var pack := [
		["walker", _mart_inside(m)], ["walker", m + Vector3(-3.0, 0, -7.2)],
		["walker", m + Vector3(-9.0, 0, 8.0)], ["walker", m + Vector3(9.0, 0, 7.5)],
		["runner", World.GAS + Vector3(27.0, 0, -15.0)],
	]
	_gas_spawn(pack)
	_gas_wave_t = GAS_WAVE2
	calm_t = 0.0
	horde_cd = maxf(horde_cd, 150.0)      # and nothing bigger on top of it for a while
	GameData.banner("THEY HEARD YOU", "One was in here all along. More are coming round the back. Hold the door, or run for the buggy.", Color(1.0, 0.35, 0.25))
	SFX.play("horde", -6.0, 1.1)
	SFX.play_3d("scream", m + Vector3(0, 1.5, 9.0), 4.0, 0.95, 80.0)

func _gas_spawn(pack: Array) -> void:
	var lvl := clampi(GameData.level, 1, 4)
	for e in pack:
		var sp: Vector3 = e[1]
		sp.y = world.height(sp.x, sp.z) + 0.4
		_queue.append([e[0], sp, {"rush": true, "level": lvl, "leash": 120.0}])

# Somewhere on the mart floor for the one that was in there all along: of the open corners, the
# one most behind the survivor's back (and not on top of them), so it is heard before it is seen.
func _mart_inside(m: Vector3) -> Vector3:
	var p := world.player
	var pp := p.global_position
	var fwd := -p.cam.global_transform.basis.z
	var best := m + Vector3(1.0, 0, 3.4)
	var bs := -1e9
	for o: Vector3 in [Vector3(1.0, 0, 3.4), Vector3(-2.6, 0, 3.4), Vector3(4.4, 0, -3.6), Vector3(-1.5, 0, -3.4), Vector3(1.4, 0, -0.8)]:
		var q := m + o
		var to := q - pp
		to.y = 0.0
		var d := to.length()
		if d < 3.2:
			continue
		var sc := -fwd.dot(to / d) * 4.0 - absf(d - 5.0)
		if sc > bs:
			bs = sc
			best = q
	return best

# The second wave, GAS_WAVE2 seconds after the first: only for a survivor who stayed to fight.
func _gas_tick(delta: float) -> void:
	_gas_wave_t -= delta
	if _gas_wave_t > 0.0:
		return
	_gas_wave_t = -1.0
	if world.player.global_position.distance_to(World.GAS) > 45.0 or world.player.in_vehicle != null:
		return
	_gas_spawn([["runner", World.GAS + Vector3(-25.0, 0, 15.0)], ["walker", World.GAS + Vector3(13.0, 0, -9.0)]])
	SFX.play_3d("runner_shriek", World.GAS + Vector3(-22.0, 1.5, 14.0), 2.0, 0.9, 80.0)

# Why the bunk refuses right now ("" when it does not): on a siege night, from the evening
# warning until the siege has been fought (or the guards fought it without the survivor).
func siege_blocks_sleep() -> String:
	if siege_active:
		return "They are at the walls. No sleeping tonight."
	var t := GameData.time_of_day()
	if GameData.is_siege_night() and t >= 19.0 and _siege_day != GameData.day():
		return "The horde comes at 22:00. No sleeping tonight."
	return ""

func screamer_called(pos: Vector3) -> void:
	var n := _rng.randi_range(3, 6)
	for i in n:
		var sp := _spawn_point(pos, 35.0, 55.0, pos.y < -3.0)
		if sp != Vector3.INF:
			_queue.append(["runner", sp, {"goto": pos}])

# The five waves of a siege, each with its own cast: who comes, in spawn order (they are dealt
# round the three gates in turn). The counts are the old ones (11, 13, 15, 17, 19).
const SIEGE_WAVES := [
	["THE SHAMBLERS", "Slow, and a lot of them. Hold the gates."],
	["THE RUNNERS", "Fast ones on every gate. Watch the flanks."],
	["THE BREACHERS", "Brutes at the gates, with the pack behind them."],
	["THE CHOIR", "A screamer at the back, whipping them on. Silence it."],
	["EVERYTHING", "All of it at once. Last wave."],
]
static func siege_cast(wave: int, n: int) -> Array:
	var out: Array = []
	for i in n:
		var k := "walker"
		match wave:
			1:
				k = "runner" if i % 4 == 3 else "walker"
			2:
				k = "walker" if i % 4 == 3 else "runner"
			3:
				k = "brute" if i < 2 else ("runner" if i % 3 == 2 else "walker")
			4:
				k = "screamer" if i == 0 else ("bloater" if i == 1 else ("runner" if i % 2 == 0 else "walker"))
			_:
				k = "brute" if i == 0 else ("screamer" if i == 1 else ("bloater" if i == 2 else ("runner" if i % 2 == 0 else "walker")))
		out.append(k)
	return out

func _siege(delta: float) -> void:
	var t := GameData.time_of_day()
	var p := world.player.global_position
	if not siege_active and GameData.is_siege_night() and t >= 22.0 and t < 23.5 and _siege_day != GameData.day():
		_siege_day = GameData.day()
		if p.distance_to(World.HAVEN) < 150.0:
			siege_active = true
			siege_wave = 0
			siege_t = 0.0
			siege_mobs.clear()
			GameData.banner("SIEGE!", "They're at the gates. Hold Haven until the waves break.", Color(1.0, 0.25, 0.2))
			SFX.play("bell", 0.0)
			SFX.play("horde", 2.0, 0.8)
		else:
			GameData.game_message("Distant gunfire from Haven. The guards held the walls without you.", Color(0.9, 0.8, 0.6))
	if not siege_active:
		return
	siege_t += delta
	if siege_wave < 5 and siege_t >= siege_wave * 28.0:
		siege_wave += 1
		var gates := [World.HAVEN + Vector3(0, 0, -95), World.HAVEN + Vector3(-95, 0, 0), World.HAVEN + Vector3(95, 0, 0)]
		var cast := siege_cast(siege_wave, 9 + siege_wave * 2)
		for i in cast.size():
			var g: Vector3 = gates[i % 3]
			# the screamers come on behind the pack
			var back: bool = cast[i] == "screamer"
			var sp := _spawn_point(g, 12.0 if back else 0.0, 24.0 if back else 16.0, false)
			if sp == Vector3.INF:
				continue
			_queue.append([cast[i], sp, {"goto": World.HAVEN, "siege": true, "horde": true, "enc": "siege", "role": "wave%d" % siege_wave}])
		var wv: Array = SIEGE_WAVES[siege_wave - 1]
		GameData.banner("WAVE %d/5  -  %s" % [siege_wave, wv[0]], String(wv[1]), Color(1.0, 0.5, 0.4))
		GameData.game_message("Wave %d/5: %s" % [siege_wave, String(wv[0]).capitalize()], Color(1.0, 0.5, 0.4))
	var alive := 0
	for m in siege_mobs:
		if is_instance_valid(m) and not m.dead:
			alive += 1
	if (siege_wave >= 5 and siege_t > 150.0 and alive == 0) or siege_t > 420.0:
		siege_active = false
		GameData.banner("SIEGE BROKEN", "Haven stands. +400 XP, +120 Glowshards.", Color(0.55, 1.0, 0.6))
		Journey.event("siege_survived")
		GameData.add_xp(400)
		GameData.shards += 120
		GameData.give_gun(ItemDB.roll_weapon("", GameData.level, maxi(2, ItemDB.roll_rarity(GameData.level, 0.4))))
		GameData.touch()

# =====================================================================================================
# ENCOUNTERS: the world is populated in COMPOSITIONS, not counts. A composition is a small cast with
# roles, each already busy with its own unaware-stage business when the survivor finds it: a pack
# kneeling round a carcass with a screamer keeping watch from a car roof, two runners crouched behind
# a wreck, a brute hammering on a door, gunners warming their hands at a barrel while a pair walks the
# perimeter. What each member does once it notices the survivor is its brain's affair
# (scripts/Brain*.gd); this only casts the scene.
#
#   Director.enc_spawn(world, "feeding_pack", at, yaw, level, opts) -> Array of Monsters
#   Director.enc_specs(name, level, opts) -> the cast, in the composition's own frame (forward = -Z)
#   RT_DEBUG_ENCOUNTER=<name>[:<level>] (real game) / RT_LAB_ENCOUNTER=<name>[:<level>] (BrainLab)
#
# opts: n (cast size), ground ("ray": physics, the default | "flat": use at.y | "terrain": the
# heightmap, for world-build time when there is no physics yet), lazy (World.spawn_lazy: interiors),
# leash, extra (spawn options for every member, e.g. {"night_only": true}), props (true: bring a
# perch or a fire along when the spot has none; a WorldBuilder: build the fire into the world),
# screamer / bomber / size (per composition, see enc_specs), perch_at (a Vector3 for the lookout),
# wall (false: the brute pounds where it stands instead of looking for a wall).
# Every member is tagged: m.get_meta("enc") = the composition, m.get_meta("role") = its part in it.
# =====================================================================================================
const ENCOUNTERS := ["feeding_pack", "hunting_pair", "brute_door", "bloater_nest", "sleepers", "drifters",
	"screamer_perch", "crawler_wrecks", "roadblock", "psycho_gang", "grazing_herd", "boar_wallow",
	"wolf_den", "vampire_roost", "frozen_boardroom"]

# What walks where, and when: [composition, weight, the survivor's level it waits for]. The zone's
# own level sets the cast's level and size (see _tier); the survivor's level gates the nastier ones.
const TABLES := {
	"wild": {
		"day": [["drifters", 30, 0], ["feeding_pack", 18, 0], ["sleepers", 14, 0], ["crawler_wrecks", 8, 0], ["hunting_pair", 12, 2],
			["screamer_perch", 4, 4], ["bloater_nest", 4, 5], ["brute_door", 4, 6], ["psycho_gang", 9, 5], ["roadblock", 5, 6]],
		"night": [["drifters", 24, 0], ["hunting_pair", 22, 2], ["feeding_pack", 14, 0], ["sleepers", 8, 0], ["crawler_wrecks", 10, 0],
			["screamer_perch", 5, 4], ["bloater_nest", 4, 5], ["brute_door", 5, 6], ["psycho_gang", 8, 5], ["roadblock", 5, 6]],
	},
	"forest": {
		"day": [["grazing_herd", 30, 0], ["boar_wallow", 20, 0], ["drifters", 20, 0], ["feeding_pack", 10, 0], ["sleepers", 8, 0],
			["hunting_pair", 6, 2], ["crawler_wrecks", 5, 0], ["wolf_den", 3, 6]],
		"night": [["drifters", 30, 0], ["hunting_pair", 20, 2], ["feeding_pack", 14, 0], ["sleepers", 8, 0], ["crawler_wrecks", 8, 0]],
	},
	"downtown": {
		"day": [["feeding_pack", 20, 0], ["drifters", 18, 0], ["hunting_pair", 14, 0], ["sleepers", 10, 0], ["crawler_wrecks", 8, 0],
			["bloater_nest", 8, 0], ["brute_door", 7, 0], ["screamer_perch", 6, 0], ["psycho_gang", 8, 0], ["roadblock", 3, 6]],
		"night": [["hunting_pair", 24, 0], ["drifters", 16, 0], ["feeding_pack", 16, 0], ["sleepers", 8, 0], ["crawler_wrecks", 8, 0],
			["bloater_nest", 7, 0], ["brute_door", 7, 0], ["screamer_perch", 7, 0], ["psycho_gang", 7, 0], ["roadblock", 3, 6]],
	},
	"military": {
		"day": [["hunting_pair", 22, 0], ["drifters", 20, 0], ["feeding_pack", 16, 0], ["brute_door", 10, 0], ["screamer_perch", 8, 0],
			["sleepers", 8, 0], ["crawler_wrecks", 6, 0], ["bloater_nest", 5, 0]],
	},
	"raider": {
		"day": [["psycho_gang", 45, 0], ["roadblock", 15, 0], ["drifters", 20, 0], ["hunting_pair", 10, 0], ["feeding_pack", 10, 0]],
	},
	"under": {
		"day": [["drifters", 40, 0], ["hunting_pair", 20, 0], ["sleepers", 20, 0], ["feeding_pack", 20, 0]],
	},
	"haven": {
		"day": [["drifters", 60, 0], ["sleepers", 20, 0], ["crawler_wrecks", 20, 0]],
	},
}

static var _erng := RandomNumberGenerator.new()
static var _prop_mats: Array = []

# How big and how mean a cast is, from the level of the ground it stands on: 0 (the roads round
# Haven), 1 (downtown, the mall), 2 (Scrapjaw Yard, Camp Halberd, the Black Site).
static func _tier(level: int) -> int:
	return 0 if level < 5 else (1 if level < 9 else 2)

static func _mb(kind: String, off: Vector3, yaw: float, role: String, opts := {}, mem := {}, flags := {}) -> Dictionary:
	var d := {"kind": kind, "off": off, "yaw": yaw, "role": role, "opts": opts, "mem": mem}
	d.merge(flags)
	return d

static func _ring(i: int, n: int, r: float, a0 := 0.0) -> Vector3:
	var a := a0 + TAU * i / maxf(1.0, n)
	return Vector3(sin(a) * r, 0, cos(a) * r)

# Facing the composition's centre from an offset (a monster looks down its own -Z).
static func _inward(off: Vector3) -> float:
	return atan2(off.x, off.z)

# The cast of one composition in its own frame: forward is -Z, yaw 0 looks forward.
static func enc_specs(name: String, level: int, o := {}) -> Array:
	var r := _erng
	var t := _tier(level)
	var n := int(o.get("n", 0))
	var out: Array = []
	match name:
		"feeding_pack":
			# two or three kneel over what is left of someone; one lies among the bodies "dead"; one
			# stands with its back turned; sometimes a screamer keeps watch from a car roof or a doorway
			if n <= 0:
				n = 3 + (1 if t >= 1 else 0) + (1 if t >= 2 else 0)
			if n == 1:
				out.append(_mb("walker", Vector3.ZERO, 0.0, "feeder", {"idle": "feed"}))
			else:
				var feeders := 1 if n == 2 else (2 if n < 5 else 3)
				var a0 := r.randf() * TAU
				for i in feeders:
					var off := _ring(i, feeders, 0.95, a0)
					out.append(_mb("walker", off, _inward(off), "feeder", {"idle": "feed"}))
				var doff := _ring(0, 1, r.randf_range(2.2, 3.0), a0 + 1.3)
				out.append(_mb("walker", doff, r.randf() * TAU, "sleeper", {"idle": "dead"}))
				for i in n - feeders - 1:
					var soff := _ring(i, maxi(1, n - feeders - 1), r.randf_range(2.8, 3.8), a0 + 2.9)
					out.append(_mb("walker", soff, _inward(soff) + PI + r.randf_range(-0.5, 0.5), "stander", {"idle": "stand"}))
			var scr: bool = o.get("screamer", t >= 1 and r.randf() < 0.3)
			if scr:
				out.append(_mb("screamer", Vector3(r.randf_range(-2.0, 2.0), 0, 6.0), 0.0, "lookout", {"idle": "watch", "leash": 6.0}, {}, {"perch": true}))
		"hunting_pair":
			# runners crouched behind whatever there is, twitching; they go for the flanks
			if n <= 0:
				n = 2 + (1 if t >= 2 else 0)
			for i in n:
				out.append(_mb("runner", Vector3((i - (n - 1) * 0.5) * 1.8, 0, r.randf_range(-0.4, 0.4)), r.randf_range(-0.6, 0.6), "hunter", {"leash": 9.0}, {"lurk_t": r.randf_range(6.0, 14.0)}, {"cover": true}))
		"brute_door":
			# heard from far off: a brute beating on a door; where the ground is harder, the noise has
			# drawn a couple of walkers who stand and watch it
			out.append(_mb("brute", Vector3.ZERO, 0.0, "pounder", {"idle": "pound", "leash": 30.0}, {}, {"wall": true}))
			if n <= 0:
				n = 1 + (2 if t >= 2 else 0)
			for i in n - 1:
				out.append(_mb("walker", Vector3(-2.6 + i * 5.2, 0, r.randf_range(3.2, 4.4)), r.randf_range(-0.3, 0.3), "drawn", {"idle": "stand"}))
		"bloater_nest":
			# a bloater slumped in a dead end, wheezing, with the dead standing and lying about it
			if n <= 0:
				n = 3 + (1 if t >= 2 else 0)
			out.append(_mb("bloater", Vector3.ZERO, 0.0, "nest", {"idle": "slump", "leash": 8.0}))
			for i in n - 1:
				var boff := _ring(i, n - 1, r.randf_range(2.2, 3.6), r.randf() * 0.8 + 2.2)
				boff.z = -absf(boff.z) - 0.6      # in front of it: the way in
				if i == 0:
					out.append(_mb("walker", boff, r.randf() * TAU, "sleeper", {"idle": "dead", "leash": 12.0}))
				else:
					out.append(_mb("walker", boff, r.randf() * TAU, "stander", {"idle": "stand", "leash": 12.0}))
		"sleepers":
			# bodies in the road. Some of them are only bodies
			if n <= 0:
				n = 3 + (1 if t >= 2 else 0)
			for i in n:
				out.append(_mb("walker", _ring(i, n, r.randf_range(0.8, 3.4), r.randf() * TAU), r.randf() * TAU, "sleeper", {"idle": "dead"}))
		"drifters":
			# the ordinary dead, on the move: what is left of the old scatter
			if n <= 0:
				n = r.randi_range(2, 3)
			for i in n:
				var fast: bool = i == n - 1 and n >= 2 and not o.get("slow", false) and r.randf() < (0.45 if GameData.is_night() else 0.25)
				if fast:
					out.append(_mb("runner", _ring(i, n, r.randf_range(1.0, 2.6), r.randf() * TAU), r.randf() * TAU, "drifter"))
				else:
					out.append(_mb("walker", _ring(i, n, r.randf_range(1.0, 2.6), r.randf() * TAU), r.randf() * TAU, "drifter", {"idle": "wander"}))
		"screamer_perch":
			# a screamer up on a roof with its head back, the dead standing below it
			if n <= 0:
				n = 3 + (1 if t >= 1 else 0)
			out.append(_mb("screamer", Vector3.ZERO, 0.0, "lookout", {"idle": "watch", "leash": 6.0}, {}, {"perch": true}))
			for i in n - 1:
				var poff := _ring(i, n - 1, r.randf_range(2.6, 4.0), r.randf() * TAU)
				out.append(_mb("walker", poff, r.randf() * TAU, "stander", {"idle": "stand"}))
		"crawler_wrecks":
			# legless, low, silent, under and between the wrecks: they take ankles
			if n <= 0:
				n = 1 + (1 if t >= 1 else 0) + (1 if t >= 2 else 0)
			for i in n:
				out.append(_mb("walker", Vector3((i - (n - 1) * 0.5) * 2.4, 0, r.randf_range(-0.8, 0.8)), r.randf() * TAU, "crawler", {"leash": 6.0, "mute": true}, {"crawl": true, "act": "wander"}, {"cover": true}))
		"roadblock":
			# a barrel fire with gunners at it, one on post watching the road, a pair walking the
			# perimeter, a psycho carving something off to one side; at the big ones a bomber in hiding
			var size := String(o.get("size", ""))
			if size == "":
				size = "small" if (n > 0 and n < 5) else ("big" if (t >= 2 or n >= 7) else "medium")
			var at_fire := 2 if size == "big" else 1
			for i in at_fire:
				var foff := _ring(i, 3, 1.7, 0.6)
				out.append(_mb("raider", foff, _inward(foff), "fire", {"leash": 20.0}, {"act": "fire"}, {"fire": true}))
			out.append(_mb("raider", Vector3(0.8, 0, -6.5), 0.0, "post", {"idle": "post", "leash": 20.0}))
			if size != "small":
				var loop: Array = []
				for i in 4:
					loop.append(_ring(i, 4, 9.5, 0.4))
				out.append(_mb("raider", Vector3(-7.0, 0, 3.0), 0.0, "patrol_lead", {"leash": 24.0}, {"act": "patrol", "loop_i": 0, "wait_t": 0.0, "leg_t": 14.0}, {"loop": loop}))
				out.append(_mb("raider", Vector3(-8.2, 0, 4.6), 0.0, "patrol_tail", {"leash": 24.0}, {"act": "follow"}))
			out.append(_mb("psycho", Vector3(5.6, 0, 3.4), r.randf() * TAU, "carver", {"idle": "carve", "leash": 25.0}))
			var bomb: bool = o.get("bomber", size == "big")
			if bomb:
				out.append(_mb("psycho_bomber", Vector3(-2.4, 0, 7.5), PI, "fuse", {"leash": 25.0}, {}, {"cover": true}))
		"psycho_gang":
			# psychos, each at its own madness: one carving, one laughing at nothing, one pacing
			if n <= 0:
				n = r.randi_range(2, 4)
			var bomber: bool = o.get("bomber", n >= 3 and r.randf() < 0.45)
			for i in n:
				var goff := _ring(i, n, r.randf_range(1.8, 3.0), 0.3)
				if bomber and i == n - 1:
					out.append(_mb("psycho_bomber", goff, r.randf() * TAU, "fuse", {"leash": 25.0}))
				else:
					out.append(_mb("psycho", goff, r.randf() * TAU, ["carver", "laugher", "pacer"][i % 3], {"idle": ["carve", "laugh", "pace"][i % 3], "leash": 25.0}))
		"grazing_herd":
			# deer, heads down, one always up
			if n <= 0:
				n = r.randi_range(3, 4)
			for i in n:
				out.append(_mb("deer", _ring(i, n, r.randf_range(2.5, 5.5), r.randf() * TAU), r.randf() * TAU, "grazer", {"kin": true, "leash": 60.0}, {}, {"home": true}))
		"boar_wallow":
			# a sow rooting in her wallow with her yearlings
			if n <= 0:
				n = r.randi_range(2, 3)
			out.append(_mb("boar", Vector3.ZERO, r.randf() * TAU, "sow", {"leash": 16.0, "hp_mul": 1.4, "xp_mul": 1.3, "name": "Mutant Sow"}))
			for i in n - 1:
				out.append(_mb("boar", _ring(i, n - 1, r.randf_range(2.0, 3.4), r.randf() * TAU), r.randf() * TAU, "yearling",
					{"leash": 16.0, "hp_mul": 0.6, "dmg_mul": 0.6, "xp_mul": 0.6, "name": "Yearling Boar", "vscale": 0.72}, {}, {"home": true}))
		"wolf_den":
			# a werewolf's den: by day it sleeps there (leave it), by night it is out hunting from it
			if n <= 0:
				n = 1
			for i in n:
				out.append(_mb("werewolf", Vector3(i * 2.2, 0, 0), r.randf() * TAU, "wolf", {"leash": 70.0}))
		"vampire_roost":
			# hung in its cloak under a ledge, or bent over a kill
			if n <= 0:
				n = 1
			out.append(_mb("vampire", Vector3.ZERO, 0.0, "roost", {"idle": "roost"}))
			for i in n - 1:
				out.append(_mb("vampire", Vector3(3.5 + i * 2.0, 0, 1.5), r.randf() * TAU, "feeder", {"idle": "feed"}))
		"frozen_boardroom":
			# the board, still in session, in its ice
			if n <= 0:
				n = 3 + (1 if t >= 2 else 0)
			for i in n:
				var eoff := Vector3.ZERO if n == 1 else _ring(i, n, 2.6, 0.4)
				out.append(_mb("exec", eoff, _inward(eoff) if n > 1 else 0.0, "frozen", {"frozen": true, "leash": 30.0, "name": "Board Member"}))
		_:
			push_warning("Director: no such encounter '%s'" % name)
	return out

# ---- finding the right spot for a role (physics; only in "ray" ground mode) ----
static func _ray(w: Node3D, a: Vector3, b2: Vector3) -> Dictionary:
	return w.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a, b2, 1 | 2))

static func _ground(w: Node3D, p: Vector3, mode: String) -> Vector3:
	match mode:
		"flat":
			return p
		"terrain":
			return Vector3(p.x, float(w.call("height", p.x, p.z)), p.z) if w.has_method("height") else p
	var hit := _ray(w, p + Vector3.UP * 2.6, p + Vector3.DOWN * 9.0)
	return hit.position if not hit.is_empty() else p

# A wall to pound on: the nearest thing that is still there two metres up. [where to stand, yaw]
static func _find_wall(w: Node3D, at: Vector3, reach := 9.0, back := 1.75) -> Array:
	var best := []
	var bd := reach
	for i in 12:
		var a := TAU * i / 12.0
		var dir := Vector3(sin(a), 0, cos(a))
		var lo := _ray(w, at + Vector3.UP * 1.0, at + Vector3.UP * 1.0 + dir * reach)
		if lo.is_empty() or absf((lo.normal as Vector3).y) > 0.3:
			continue
		var d := (lo.position as Vector3).distance_to(at + Vector3.UP * 1.0)
		if d >= bd or d < 0.6:
			continue
		var hi := _ray(w, at + Vector3.UP * 2.5, at + Vector3.UP * 2.5 + dir * (d + 0.8))
		if hi.is_empty():
			continue
		var nrm: Vector3 = lo.normal
		nrm.y = 0.0
		nrm = nrm.normalized()
		var stand: Vector3 = (lo.position as Vector3) + nrm * back
		stand.y = at.y
		if not _ray(w, stand + Vector3.UP * 2.6, stand + Vector3.UP * 0.3).is_empty():
			continue        # something overhead: inside a shelf or a wreck
		bd = d
		best = [stand, atan2(nrm.x, nrm.z)]
	return best

# Somewhere up off the ground to stand watch from: a car roof, a container, a low ledge.
static func _find_perch(w: Node3D, at: Vector3, reach := 9.0) -> Vector3:
	var g0 := _ground(w, at, "ray").y
	for i in 18:
		var a := _erng.randf() * TAU
		var q := at + Vector3(sin(a), 0, cos(a)) * _erng.randf_range(1.5, reach)
		var hit := _ray(w, Vector3(q.x, g0 + 5.5, q.z), Vector3(q.x, g0 - 0.5, q.z))
		if hit.is_empty() or (hit.normal as Vector3).y < 0.85:
			continue
		var h: float = (hit.position as Vector3).y - g0
		if h < 0.9 or h > 3.8:
			continue
		# room to stand: the same height half a pace either way
		var ok := true
		for o2: Vector3 in [Vector3(0.4, 0, 0), Vector3(-0.4, 0, 0), Vector3(0, 0, 0.4), Vector3(0, 0, -0.4)]:
			var h2 := _ray(w, Vector3(q.x, g0 + 5.5, q.z) + o2, Vector3(q.x, g0 - 0.5, q.z) + o2)
			if h2.is_empty() or absf((h2.position as Vector3).y - (hit.position as Vector3).y) > 0.25:
				ok = false
				break
		if ok:
			return hit.position
	return Vector3.INF

# Tucked in beside the nearest thing to hide behind (a wreck, a wall, a rock).
static func _find_cover(w: Node3D, at: Vector3, reach := 6.0) -> Vector3:
	var best := Vector3.INF
	var bd := reach
	var a0 := _erng.randf() * TAU
	for i in 8:
		var a := a0 + TAU * i / 8.0
		var dir := Vector3(sin(a), 0, cos(a))
		var hit := _ray(w, at + Vector3.UP * 0.6, at + Vector3.UP * 0.6 + dir * reach)
		if hit.is_empty() or absf((hit.normal as Vector3).y) > 0.4:
			continue
		var d := (hit.position as Vector3).distance_to(at + Vector3.UP * 0.6)
		if d < bd:
			bd = d
			var nrm: Vector3 = hit.normal
			nrm.y = 0.0
			best = (hit.position as Vector3) + nrm.normalized() * 0.8
			best.y = at.y
	return best

static func _mat(i: int) -> Material:
	if _prop_mats.is_empty():
		_prop_mats = [MonsterBodies.m(Color(0.3, 0.2, 0.14), 0.8, 0.0, 0.6), MonsterBodies.m(Color(0.26, 0.24, 0.2), 0.9)]
		var fl := StandardMaterial3D.new()
		fl.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fl.albedo_color = Color(1.0, 0.55, 0.15)
		_prop_mats.append(fl)
	return _prop_mats[i]

# A barrel fire for a roadblock that has none: a drum, a glow, a light, and a node in "fires"
# (what gunners warm their hands at, what the night's hunters will not come near).
static func fire_prop(w: Node3D, pos: Vector3) -> Node3D:
	var root := StaticBody3D.new()
	root.collision_layer = 2
	root.collision_mask = 0
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 0.34
	sh.height = 0.9
	cs.shape = sh
	cs.position.y = 0.45
	root.add_child(cs)
	var drum := MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = 0.32
	dm.bottom_radius = 0.32
	dm.height = 0.9
	dm.radial_segments = 10
	dm.rings = 1
	drum.mesh = dm
	drum.material_override = _mat(0)
	drum.position.y = 0.45
	root.add_child(drum)
	var glow := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 0.05
	gm.bottom_radius = 0.26
	gm.height = 0.5
	gm.radial_segments = 6
	gm.rings = 1
	glow.mesh = gm
	glow.material_override = _mat(2)
	glow.position.y = 1.05
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(glow)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.5, 0.15)
	l.omni_range = 9.0
	l.light_energy = 2.2
	l.position.y = 1.3
	l.distance_fade_enabled = true
	l.distance_fade_begin = 60.0
	l.distance_fade_length = 15.0
	root.add_child(l)
	var fire := Node3D.new()
	fire.add_to_group("fires")
	root.add_child(fire)
	w.add_child(root)
	root.global_position = pos
	return root

# Something to stand watch from, for a lookout brought to a place with nothing to climb.
static func perch_prop(w: Node3D, pos: Vector3, yaw: float) -> Node3D:
	var root := StaticBody3D.new()
	root.collision_layer = 2
	root.collision_mask = 0
	var size := Vector3(1.7, 1.5, 2.6)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	cs.position.y = size.y * 0.5
	root.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(1)
	mi.position.y = size.y * 0.5
	root.add_child(mi)
	w.add_child(root)
	root.global_position = pos
	root.rotation.y = yaw
	return root

# Where everyone stands. Returns {"name", "at", "yaw", "members": [[kind, pos, level, opts], ...],
# "props": [Node3D, ...], "mons": [], "pending": n}: nothing is spawned yet (the Director queues
# the members a few a frame).
static func enc_resolve(w: Node3D, name: String, at: Vector3, yaw: float, level := -1, o := {}) -> Dictionary:
	var mode := String(o.get("ground", "ray"))
	var lvl := level
	if lvl <= 0:
		lvl = int(w.call("zone_level", at)) if w.has_method("zone_level") else 3
	var specs := enc_specs(name, lvl, o)
	var res := {"name": name, "at": at, "yaw": yaw, "members": [], "props": [], "mons": [], "pending": specs.size()}
	var bas := Basis(Vector3.UP, yaw)
	var props = o.get("props", false)
	var builder: WorldBuilder = (props as WorldBuilder) if props is WorldBuilder else null
	var want_props: bool = builder != null or (props is bool and bool(props))
	var centre := _ground(w, at, mode)
	var fire_at := Vector3.INF
	var extra: Dictionary = o.get("extra", {})
	for s: Dictionary in specs:
		var off: Vector3 = s.off
		var pos := centre + bas * off
		var myaw := yaw + float(s.yaw)
		var opts: Dictionary = (s.opts as Dictionary).duplicate()
		var mem: Dictionary = (s.mem as Dictionary).duplicate()
		if mode == "ray":
			# not through a wall from the centre of the scene
			var blk := _ray(w, centre + Vector3.UP * 1.0, Vector3(pos.x, centre.y + 1.0, pos.z))
			if not blk.is_empty() and off.length() > 0.5:
				var back := centre - (blk.position as Vector3)
				back.y = 0.0
				pos = (blk.position as Vector3) + back.normalized() * 0.7
			pos = _ground(w, Vector3(pos.x, centre.y, pos.z), mode)
			if s.get("wall", false) and o.get("wall", true):
				var wl := _find_wall(w, pos)
				if not wl.is_empty():
					pos = _ground(w, wl[0], mode)
					myaw = float(wl[1])
			if s.get("cover", false):
				var cv := _find_cover(w, pos)
				if cv != Vector3.INF:
					pos = _ground(w, cv, mode)
		else:
			pos = _ground(w, pos, mode)
		if s.get("perch", false):
			var pp: Vector3 = o.get("perch_at", Vector3.INF)
			if pp == Vector3.INF and mode == "ray":
				pp = _find_perch(w, pos)
			if pp == Vector3.INF and want_props and builder == null:
				(res.props as Array).append(perch_prop(w, pos, yaw + 0.4))
				pp = pos + Vector3.UP * 1.5
			if pp != Vector3.INF:
				pos = pp
				opts["leash"] = 1.5      # it stays up there
		if s.get("fire", false):
			if fire_at == Vector3.INF:
				fire_at = BrainRaider.nearest_fire(centre, 5.0) if mode == "ray" else Vector3.INF
				if fire_at == Vector3.INF:
					fire_at = centre
					if builder != null and w.has_method("burning_barrel"):
						w.call("burning_barrel", centre)
					else:
						(res.props as Array).append(fire_prop(w, centre))
			mem["fire"] = fire_at
			var away := pos - fire_at
			away.y = 0.0
			mem["post"] = Vector3(fire_at.x, pos.y, fire_at.z) + (away.normalized() if away.length() > 0.2 else Vector3(1, 0, 0)) * 1.7
		if s.has("loop"):
			var lp: Array = []
			for q: Vector3 in s.loop:
				lp.append(centre + bas * q)
			mem["loop"] = lp
		if s.get("home", false):
			opts["home"] = centre + Vector3.UP * 0.3
		if o.has("leash") and not opts.has("leash"):
			opts["leash"] = float(o.leash)
		opts.merge(extra, true)
		opts["yaw"] = myaw
		opts["enc"] = name
		opts["role"] = String(s.role)
		if not mem.is_empty():
			opts["mem"] = mem
		(res.members as Array).append([String(s.kind), pos + Vector3.UP * 0.3, level, opts])
	return res

# Cast and spawn a composition now. With opts.lazy the members are World.spawn_lazy residents
# (asleep until the survivor is near) and the returned list is empty.
static func enc_spawn(w: Node3D, name: String, at: Vector3, yaw: float, level := -1, o := {}) -> Array:
	var res := enc_resolve(w, name, at, yaw, level, o)
	var mons: Array = []
	for e: Array in res.members:
		if o.get("lazy", false) and w.has_method("spawn_lazy"):
			w.call("spawn_lazy", e[0], e[1], e[2], e[3])
		else:
			mons.append(w.call("spawn_monster", e[0], e[1], e[2], e[3]))
	enc_link(mons)
	return mons

# What a spawn's options ask of the body once it exists (World.spawn_monster calls this): which
# way it faces, what its brain should already believe, its part in a composition.
static func dress(m: Monster, opts: Dictionary) -> void:
	if opts.has("yaw"):
		m.rotation.y = float(opts.yaw)
		if m.mem.has("face"):
			m.mem["face"] = m.rotation.y
	if opts.has("mem"):
		m.mem.merge(opts.mem as Dictionary, true)
	if opts.get("mute", false):
		m.mute = true
	if opts.has("vscale") and m.parts.has("root"):
		(m.parts.root as Node3D).scale *= float(opts.vscale)
	if opts.has("enc"):
		m.set_meta("enc", String(opts.enc))
		m.set_meta("role", String(opts.get("role", "")))

# The parts that need each other: a patrol's lead and the one who trails it.
static func enc_link(mons: Array) -> void:
	var lead: Monster = null
	var tail: Monster = null
	for m in mons:
		if not is_instance_valid(m):
			continue
		match String((m as Monster).get_meta("role", "")):
			"patrol_lead":
				lead = m
			"patrol_tail":
				tail = m
	if lead != null and tail != null:
		lead.mem["partner"] = tail
		tail.mem["partner"] = lead

static func role_of(m: Node) -> String:
	return String(m.get_meta("role", "")) if is_instance_valid(m) else ""
