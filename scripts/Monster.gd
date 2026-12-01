extends CharacterBody3D
# Every AI in the wasteland: zombies (walker, runner, brute, screamer, bloater, Goliath),
# the Gaunt, werewolves, vampires, Scrapjaw raiders + psychos, the frozen Illuminati
# executives (thawed out of ancient ice), grey Sentinel mech suits, Haven guards and wildlife.
# Perception = sight cone + awareness meter + hearing (Noise). Movement = navmesh paths
# where baked, direct steering elsewhere. Death = a physics corpse + loot.

class_name Monster

signal died(m: Monster, info: Dictionary)

const DEFS := {
	"walker": {name="Walker", faction="undead", hp=70.0, walk=1.0, run=2.3, dmg=12.0, rate=1.3, reach=1.75, xp=18, sight=22.0, fov=120.0, hearing=1.0, body="zombie", scale=1.0, bite="zombie", loot="zombie", groan=true},
	"runner": {name="Runner", faction="undead", hp=48.0, walk=1.3, run=6.4, dmg=9.0, rate=0.85, reach=1.6, xp=24, sight=30.0, fov=140.0, hearing=1.2, body="zombie_lean", scale=0.97, bite="zombie", loot="zombie", groan=true, runner=true},
	"brute": {name="Brute", faction="undead", hp=430.0, walk=1.0, run=3.4, dmg=32.0, rate=1.9, reach=2.3, xp=95, armor=0.3, sight=24.0, fov=110.0, hearing=0.9, body="zombie_big", scale=1.3, bite="zombie", loot="brute", knock=9.0, heavy=true},
	"screamer": {name="Screamer", faction="undead", hp=85.0, walk=1.2, run=3.8, dmg=8.0, rate=1.0, reach=1.6, xp=45, sight=34.0, fov=160.0, hearing=1.4, body="zombie_thin", scale=1.02, bite="zombie", loot="zombie", screamer=true},
	"bloater": {name="Bloater", faction="undead", hp=150.0, walk=0.9, run=1.9, dmg=10.0, rate=1.4, reach=1.8, xp=50, sight=18.0, fov=110.0, hearing=0.8, body="zombie_fat", scale=1.12, bite="zombie", loot="zombie", bloater=true},
	"goliath": {name="Goliath", faction="undead", hp=3200.0, walk=1.6, run=3.9, dmg=55.0, rate=2.4, reach=4.2, xp=1300, armor=0.2, sight=40.0, fov=150.0, hearing=1.2, body="giant", scale=2.5, bite="zombie", loot="boss", knock=14.0, boss=true, heavy=true},
	"gaunt": {name="The Gaunt", faction="undead", hp=2600.0, walk=2.2, run=12.5, dmg=85.0, rate=1.1, reach=3.6, xp=1600, armor=0.15, sight=5.0, fov=360.0, hearing=1.7, body="gaunt", scale=1.6, loot="boss", boss=true, gaunt=true, heavy=true},
	"werewolf": {name="Werewolf", faction="beast", hp=460.0, walk=2.4, run=8.8, dmg=26.0, rate=0.9, reach=2.3, xp=170, sight=40.0, fov=150.0, hearing=1.4, body="wolf", scale=1.0, bite="wolf", loot="beast", weak="silver", leaps=true, night_eyes=true},
	"vampire": {name="Vampire", faction="beast", hp=330.0, walk=2.0, run=6.6, dmg=20.0, rate=1.0, reach=2.0, xp=160, sight=38.0, fov=140.0, hearing=1.3, body="vampire", scale=1.0, bite="vampire", loot="beast", weak="fire", blinks=true, drain=0.5, night_eyes=true},
	"raider": {name="Scrapjaw Gunner", faction="raider", hp=115.0, walk=1.8, run=4.6, dmg=8.0, rate=1.0, reach=1.8, xp=45, sight=46.0, fov=130.0, hearing=1.2, body="raider", scale=1.0, loot="raider", ranged=true, range=30.0, burst=4, spread=2.6},
	"psycho": {name="Psycho", faction="raider", hp=95.0, walk=2.2, run=7.0, dmg=22.0, rate=0.95, reach=2.1, xp=40, sight=42.0, fov=140.0, hearing=1.3, body="psycho", scale=1.0, loot="raider", frenzy=true},
	"psycho_bomber": {name="Suicide Psycho", faction="raider", hp=55.0, walk=2.4, run=7.8, dmg=75.0, rate=1.0, reach=2.4, xp=35, sight=40.0, fov=150.0, hearing=1.3, body="psycho_bomber", scale=1.0, loot="raider", frenzy=true, bomber=true},
	"exec": {name="Frozen Executive", faction="illuminati", hp=260.0, walk=0.9, run=2.7, dmg=24.0, rate=1.6, reach=1.9, xp=85, armor=0.25, sight=36.0, fov=140.0, hearing=0.9, body="exec", scale=1.0, loot="illuminati", weak="fire", eye_beam=true, night_eyes=true},
	"chairman": {name="The Chairman", faction="illuminati", hp=2400.0, walk=1.1, run=2.5, dmg=42.0, rate=1.8, reach=2.6, xp=1250, armor=0.3, sight=48.0, fov=180.0, hearing=1.1, body="chairman", scale=1.45, loot="boss", weak="fire", eye_beam=true, summons=true, boss=true, heavy=true, night_eyes=true},
	"mech": {name="Grey Sentinel", faction="mech", hp=1400.0, walk=1.4, run=3.6, dmg=13.0, rate=1.0, reach=3.2, xp=420, armor=0.45, sight=60.0, fov=150.0, hearing=1.0, body="mech", scale=2.1, loot="mech", ranged=true, range=42.0, burst=6, spread=2.0, heavy=true, mech=true, rockets=true, night_eyes=true},
	"gnasher": {name="King Gnasher", faction="raider", hp=1650.0, walk=1.5, run=3.2, dmg=9.0, rate=1.0, reach=2.2, xp=650, armor=0.35, sight=50.0, fov=150.0, hearing=1.2, body="raider_boss", scale=1.25, loot="boss", ranged=true, range=34.0, burst=14, spread=3.4, boss=true, heavy=true},
	"guard": {name="Haven Guard", faction="haven", hp=900.0, walk=0.0, run=0.0, dmg=26.0, rate=1.0, reach=1.8, xp=0, sight=58.0, fov=200.0, hearing=1.0, body="guard", scale=1.0, loot="", ranged=true, range=58.0, burst=2, spread=1.2, stationary=true},
	"boar": {name="Mutant Boar", faction="wild", hp=90.0, walk=1.3, run=7.2, dmg=14.0, rate=1.1, reach=1.7, xp=15, sight=20.0, fov=220.0, hearing=1.3, body="boar", scale=1.0, loot="boar", wild="charge"},
	"deer": {name="Deer", faction="wild", hp=55.0, walk=1.5, run=9.5, dmg=0.0, rate=1.0, reach=1.0, xp=12, sight=34.0, fov=280.0, hearing=1.6, body="deer", scale=1.0, loot="deer", wild="flee"},
}

const LOOT := {
	"zombie": [["@ammo", 1, 1, 0.13], ["shards", 2, 8, 0.25], ["bandage", 1, 1, 0.06], ["@food", 1, 1, 0.05], ["@valuable", 1, 1, 0.04], ["cloth", 1, 2, 0.1]],
	"brute": [["@ammo", 1, 2, 0.6], ["shards", 8, 25, 0.8], ["@melee", 1, 1, 0.15], ["@armor", 1, 1, 0.12], ["weapon_parts", 1, 2, 0.3]],
	"boss": [["@weapon_boss", 1, 1, 1.0], ["@ammo", 2, 3, 1.0], ["shards", 80, 200, 1.0], ["@cure", 1, 1, 0.5], ["@armor_good", 1, 1, 0.5]],
	"beast": [["shards", 10, 30, 0.8], ["silverleaf", 1, 1, 0.15], ["blood_pack", 1, 1, 0.15], ["@valuable", 1, 1, 0.2], ["raw_meat", 1, 2, 0.3]],
	"raider": [["@raider_gun", 1, 1, 0.22], ["@ammo", 1, 2, 0.7], ["shards", 5, 20, 0.7], ["@food", 1, 1, 0.2], ["@throwable", 1, 1, 0.12], ["@valuable", 1, 1, 0.12]],
	"boar": [["raw_meat", 2, 3, 1.0]],
	"deer": [["raw_meat", 2, 4, 1.0]],
	"illuminati": [["@valuable", 1, 2, 0.75], ["shards", 15, 45, 0.85], ["@ammo", 1, 1, 0.3], ["@cure", 1, 1, 0.06], ["cloth", 1, 2, 0.2]],
	"mech": [["weapon_parts", 2, 5, 0.95], ["scrap", 3, 8, 0.9], ["@ammo", 2, 3, 0.9], ["shards", 30, 90, 1.0], ["@weapon", 1, 1, 0.3], ["@armor", 1, 1, 0.2]],
}

const BARKS_SPOT := ["MEAT! FRESH MEAT!", "I CALL DIBS ON YOUR TEETH!", "SHINY! GIMME THE SHINY!", "WHO WANTS TO BLEED?", "HAHAHA! A VISITOR!", "YOUR FACE! I WANT IT!", "SCRAPJAWS! WE GOT ONE!"]
const BARKS_HURT := ["OW! RUDE!", "THAT'S MY GOOD SIDE!", "I LIKE IT!", "AGAIN! AGAIN!", "YOU'LL PAY FOR THAT!"]
const BARKS_KILL := ["DIBS ON THE BOOTS!", "HAHAHAHA!", "TOO EASY!", "INTO THE STEW POT!"]
const BARKS_PSYCHO := ["HAHAHAHAHA!", "LET ME HUG YOU!", "I'M GONNA WEAR YOUR SKIN!", "THE VOICES SAY HI!", "PLAY WITH ME!", "STABBY TIME!", "MEAT BICYCLE!"]
const BARKS_BOMBER := ["BOOM BOOM BOOM!", "HUG ME! HUG ME!", "WE GO TOGETHER!", "TICK TOCK TICK TOCK!", "I'M THE FIREWORKS!"]
const BARKS_EXEC := ["THE BOARD WILL SEE YOU NOW.", "YOUR QUARTERLY REVIEW IS OVERDUE.", "WE OWNED THIS WORLD BEFORE IT ENDED.", "ORDO AB CHAO.", "THE EYE SEES ALL.", "SIGN HERE. IN BLOOD.", "YOU ARE A RISK TO SHAREHOLDERS."]
const BARKS_CHAIRMAN := ["THE MEETING IS CALLED TO ORDER.", "I PLANNED THE APOCALYPSE. IT WENT WELL.", "BOARD MEMBERS. RISE.", "YOU ARE BEING RESTRUCTURED."]
const BARKS_MECH := ["TARGET ACQUIRED.", "HOSTILE DESIGNATED.", "ENGAGING.", "PROTOCOL 7: SANITIZE.", "WEAPONS FREE."]
# Factions that wage war on everyone (except their own kind and the wildlife).
const ALL_FACTIONS := ["undead", "beast", "raider", "haven", "illuminati", "mech"]

static var _flash_mat: StandardMaterial3D = null
static var corpses: Array = []

var kind := "walker"
var def := {}
var level := 1
var faction := "undead"
var hp := 100.0
var hp_max := 100.0
var dmg := 10.0
var armor := 0.0
var xp_value := 10
var display_name := ""
var state := "wander"
var state_t := 0.0
var target: Node3D = null
var last_seen := Vector3.INF
var investigate_pos := Vector3.INF
var awareness := 0.0
var home := Vector3.ZERO
var leash := 45.0
var spawn_pos := Vector3.ZERO
var path := PackedVector3Array()
var path_i := 0
var _path_goal := Vector3.INF
var repath_t := 0.0
var think_t := 0.0
var attack_cd := 0.0
var special_cd := 2.0
var special_cd2 := 4.0
var windup := 0.0
var windup_kind := ""
var stagger := 0.0
var burn_t := 0.0
var burn_owner: Node = null
var dead := false
var parts := {}
var anim_t := 0.0
var flash_t := 0.0
var _flash_on := 0.0
static var force_death := ""
# dev: RT_DEBUG_MONPROF=1 prints the worst physics tick's monster costs every 2 s (usec)
static var prof := OS.get_environment("RT_DEBUG_MONPROF") == "1"
# dev probes: RT_DEBUG_MONTRACE=1 logs every monster's range to its quarry once a second,
# RT_DEBUG_MONFAR=<m> throws player-hunting monsters out to that range on their first tick,
# RT_DEBUG_MONNONAV=1 steers in straight lines only (walks them into walls on purpose)
static var trace := OS.get_environment("RT_DEBUG_MONTRACE") == "1"
static var dbg_far := OS.get_environment("RT_DEBUG_MONFAR").to_float()
static var dbg_nonav := OS.get_environment("RT_DEBUG_MONNONAV") == "1"
var _trace_t := 0.0
var _trace_p := Vector3.INF
var _far_done := false

func _trace_tick(delta: float) -> void:
	if dbg_far > 0.0 and not _far_done and target != null and is_instance_valid(target) and target is Player:
		_far_done = true
		var tp0 := target.global_position
		var out := global_position - tp0
		out.y = 0.0
		var p0 := tp0 + out.normalized() * dbg_far
		var q0 := PhysicsRayQueryParameters3D.create(p0 + Vector3.UP * 40.0, p0 - Vector3.UP * 60.0, 1)
		var h0 := get_world_3d().direct_space_state.intersect_ray(q0)
		p0.y = (float(h0.position.y) if not h0.is_empty() else tp0.y) + 0.4
		global_position = p0
		_pp = p0
		_trace_p = p0
	if not trace:
		return
	_trace_t += delta
	if _trace_t < 1.0:
		return
	_trace_t = 0.0
	var d := -1.0
	if target != null and is_instance_valid(target):
		d = global_position.distance_to(target.global_position)
	var mv := 0.0 if _trace_p == Vector3.INF else global_position.distance_to(_trace_p)
	_trace_p = global_position
	print("MONTRACE t=%.1f id=%d %s %s d=%.1f moved=%.2f pos=(%.0f,%.1f,%.0f) path=%d/%d" % [Time.get_ticks_msec() * 0.001, get_instance_id() % 100000, kind, state, d, mv, global_position.x, global_position.y, global_position.z, path_i, path.size()])
static var _pf := -1
static var _pcur := {}
static var _pmax := {}
static var _pmax_tot := 0
static var _plast := 0
static var _ptot := {}

# Faction rosters, fetched from the tree once per physics tick and shared by every monster that
# looks around that tick (perception used to pull a fresh group array per monster per think).
static var _grp_frame := -1
static var _grp := {}

func _group(g: String) -> Array:
	var f := Engine.get_physics_frames()
	if f != _grp_frame:
		_grp_frame = f
		_grp.clear()
	if not _grp.has(g):
		_grp[g] = get_tree().get_nodes_in_group(g)
	return _grp[g]

# A navmesh query downtown costs 2-6 ms, so the whole crowd shares a budget of one per physics tick;
# anyone over it keeps following what it has (or heads straight in) and asks again a beat later.
static var _nav_frame := -1
static var _nav_used := 0
const NAV_PER_TICK := 1

static func _nav_take() -> bool:
	var f := Engine.get_physics_frames()
	if f != _nav_frame:
		_nav_frame = f
		_nav_used = 0
	if _nav_used >= NAV_PER_TICK:
		return false
	_nav_used += 1
	return true

static func _pa(key: String, us: int) -> void:
	var f := Engine.get_physics_frames()
	if f != _pf:
		var tot := 0
		for k in _pcur:
			tot += int(_pcur[k])
		if tot > _pmax_tot:
			_pmax_tot = tot
			_pmax = _pcur.duplicate()
		_pcur = {}
		_pf = f
		var now := Time.get_ticks_msec()
		if now - _plast > 2000:
			_plast = now
			print("MONPROF worst tick %.1fms %s  | 2s totals %s" % [_pmax_tot * 0.001, str(_pmax), str(_ptot)])
			_pmax_tot = 0
			_pmax = {}
			_ptot = {}
	_pcur[key] = int(_pcur.get(key, 0)) + us
	_ptot[key] = int(_ptot.get(key, 0)) + us
     # dev (MonDump): pin the death pose to back|face|side|twist
var groan_t := 5.0
var stuck_t := 0.0
var _stuck_check := Vector3.ZERO
var _sidestep := Vector3.ZERO
var _sidestep_t := 0.0
var _want_spd := 0.0      # ground speed asked for this tick (0 when not trying to go anywhere)
var _want_dist := 0.0     # how far it meant to travel since the last stuck check
var _stuck_side := 1.0
var _stuck_ok := 0
var _no_direct_t := 0.0   # after snagging on something the sight-line shortcut missed: ask the navmesh
var _stuck_n := 0         # stuck checks failed in a row: each one tries the other way round
var _beeline := false     # no usable navmesh route: steer straight at the live destination
var horde := false
var dormant := false
var revenant := {}
var night_only := false
var lod := 0
var hurt_by_player := false
var lost_t := 0.0
var burst_left := 0
var burst_t := 0.0
var strafe_dir := 1.0
var strafe_t := 0.0
var flinch_k := 0.0
var wander_to := Vector3.INF
var head_shape: CollisionShape3D = null
var _burn_fx: Node3D = null
var _bark: Label3D = null
var _bark_tw: Tween = null
var _opts := {}
var _shadows := true
var _anim_skip := 0
var _anim_acc := 0.0
var _pd := 0.0      # distance to the player at the last think
var _anim_ph := randi() % 4

# The camera's place and heading, read once per frame for the whole crowd.
static var _cam_frame := -1
static var _cam_pos := Vector3.ZERO
static var _cam_fwd := Vector3.FORWARD
static var _cam_ok := false

func _anim_every() -> int:
	var f := Engine.get_process_frames()
	if f != _cam_frame:
		_cam_frame = f
		var c := get_viewport().get_camera_3d()
		_cam_ok = c != null
		if _cam_ok:
			_cam_pos = c.global_position
			_cam_fwd = -c.global_transform.basis.z
	if not _cam_ok:
		return 1
	var to := global_position + Vector3.UP - _cam_pos
	var d := to.length()
	if d < 12.0 * float(def.scale):
		return 1
	if _cam_fwd.dot(to / d) < 0.35:
		return 4
	return 2 if d < 30.0 else 3
var _ice: Node3D = null
var _step_ph := 0.0
var rng := RandomNumberGenerator.new()
# --- animation state (visual only) ---
var _idle_t := 0.0
var _seed := 0.0
var _spd := 0.0
var _fl := Vector3.ZERO           # flinch spring: pitch, twist, roll
var _flv := Vector3.ZERO
var _atk_t := 9.0                 # seconds since the last strike landed
var _atk_kind := ""
var _look := Vector2.ZERO         # head yaw / pitch toward whatever it is hunting
var _reach := 0.0
var _stag := 0.0
var _air := 0.0
var _aim := 0.0
var _tr := Vector3.ZERO           # smoothed torso / spine / hip base rotations
var _sr := Vector3.ZERO
var _lunge := 0.0
var _pp := Vector3.INF            # position at the start of this physics tick
var _vis_yaw := 0.0
var _vis_on := false
var _turn := 0.0                  # smoothed visual turn rate (rad/s): turning on the spot steps the feet
var _hfl := Vector3.ZERO          # head flinch spring
var _hflv := Vector3.ZERO
var _hr := Vector3.ZERO           # smoothed head base rotation
var _eye_t := 0.0
var _eye_night := false
var _kfl := Vector2.ZERO          # knee buckle springs (left, right)
var _kflv := Vector2.ZERO
var _push := Vector3.ZERO         # hit shove: the visual root gives ground along the round, and recovers
var _pushv := Vector3.ZERO
var _stum := 0.0                  # a heavy hit knocks one foot back a step
var _stum_s := 1.0
var _clutch := 0.0                # a hand going to the wound
var _clutch_s := 1.0
var _clutch_y := 0.6
var _atk_v := 0                   # which strike this one is: swipe left, swipe right, grab and bite
var _was_wind := false
var _ws := 0.0                    # standing weight: -1 on the left leg, +1 on the right
var _ws_to := 0.0
var _ws_t := 0.0
var _tic_t := 1.0
# --- brain framework (scripts/MonsterBrain.gd has the guide) ---
var brain: MonsterBrain = null    # this kind's behaviour; null = the legacy brain in this file
var stage := "unaware"            # unaware | suspicious | hunting | searching | desperate
var behaviour := ""               # what it is doing, in a word (brains write it, RT_DEBUG_BRAIN shows it)
var known_pos := Vector3.INF      # where it last saw or heard its quarry
var known_t := -1.0               # and when, on its own clock (age_t)
var sees_target := false          # had a line of sight to its quarry at the last think
var desperate := false            # the one-shot change has happened (wounded, crippled, alone...)
var fight_t := 0.0                # seconds in the current hunt
var sense := {}                   # this kind's sense profile (MonsterBrain.sense_for)
var sense_mul := 1.0              # eyesight scale a brain can turn down (feeding, asleep, playing dead)
var mem := {}                     # the brain's own notes about this monster
var age_t := 0.0                  # seconds alive
var mute := false                 # no idle groans (crawlers, the ones playing dead)
var stalking := false             # a brain sets this while it shadows the survivor without chasing: it counts as engaged
var plant := false                # a brain sets this round a _ranged() call: fire from where it stands, no strafing
var pose_rate := 7.0              # how fast named poses blend in and out
var _searching := false
var _search_t := 0.0
var _wind_len := 0.0              # the full length of the current wind-up: poses run on its progress
var _wind_on := false
var _wind_pose := ""
var _poses := {}                  # pose name -> wanted weight
var _pose_k := {}                 # pose name -> eased weight
var _pose_end := {}               # pose name -> age_t at which a timed pose lets go
var _calls := []                  # ally calls waiting out their delay
var _low := false                 # lying or crawling: the low collision box is in
var _col: CollisionShape3D = null
var _col_stand: Shape3D = null
var _dbg: Label3D = null
var _tether_t := 0.0              # a boss walking back to its arena ignores the survivor for this long
var phase := 1                    # a boss fight's phase, 1-based (BrainBoss sets it; the HUD's boss bar reads it)
var phases := 1                   # how many phases this monster has (1 = none to show)
static var dbg_brain := OS.get_environment("RT_DEBUG_BRAIN") == "1"

func setup(k: String, pos: Vector3, lvl: int, opts := {}) -> void:
	kind = k if DEFS.has(k) else "walker"
	def = DEFS[kind]
	level = maxi(1, lvl)
	faction = def.faction
	_opts = opts
	var lv := 1.0 + 0.09 * (level - 1)
	hp_max = float(def.hp) * lv * float(opts.get("hp_mul", 1.0))
	hp = hp_max
	dmg = float(def.dmg) * (1.0 + 0.05 * (level - 1)) * float(opts.get("dmg_mul", 1.0))
	armor = float(def.get("armor", 0.0))
	xp_value = int(float(def.xp) * (1.0 + 0.1 * (level - 1)) * float(opts.get("xp_mul", 1.0)))
	display_name = opts.get("name", def.name)
	spawn_pos = pos
	home = opts.get("home", pos)
	leash = float(opts.get("leash", 45.0))
	dormant = bool(opts.get("dormant", false))
	horde = bool(opts.get("horde", false))
	night_only = bool(opts.get("night_only", false))
	revenant = opts.get("revenant", {})
	if opts.get("frozen", false):
		dormant = true

func _ready() -> void:
	rng.randomize()
	add_to_group("monsters")
	add_to_group(faction)
	collision_layer = 4
	collision_mask = 1 | 2 | 4 | 32 | 64
	if def.get("stationary", false):
		collision_mask = 1 | 2
	floor_snap_length = 0.5
	max_slides = 4
	floor_max_angle = deg_to_rad(50.0)
	var s := float(def.scale)
	var col := CollisionShape3D.new()
	match def.body:
		"gaunt":
			var bs := BoxShape3D.new()
			bs.size = Vector3(1.0, 1.3, 2.4) * s
			col.shape = bs
			col.position = Vector3(0, 0.65, -0.3) * s
		"boar", "deer":
			var qb := BoxShape3D.new()
			qb.size = Vector3(0.5, 0.75 if def.body == "boar" else 1.3, 1.1)
			col.shape = qb
			col.position = Vector3(0, qb.size.y * 0.5, 0)
		_:
			var cap := CapsuleShape3D.new()
			cap.radius = 0.36 * s * (1.2 if def.body in ["zombie_fat", "wolf"] else 1.0)
			cap.height = 1.82 * s * (1.12 if def.body == "wolf" else 1.0)
			col.shape = cap
			col.position = Vector3(0, cap.height * 0.5, 0)
	add_child(col)
	_col = col
	parts = MonsterBodies.build(def.body, rng)
	var root: Node3D = parts.root
	root.scale = Vector3.ONE * s
	add_child(root)
	if parts.has("head_mesh") and def.body in ["gaunt", "giant", "wolf", "boar", "deer", "mech"]:
		head_shape = CollisionShape3D.new()
		var hs := SphereShape3D.new()
		hs.radius = float(parts.get("head_r", 0.17)) * s * 1.2
		head_shape.shape = hs
		add_child(head_shape)
	global_position = spawn_pos
	rotation.y = rng.randf_range(0.0, TAU)
	think_t = rng.randf_range(0.0, 0.5)
	if dormant:
		state = "dormant"
		if def.get("mech", false):
			for e in parts.eyes:
				(e as Node3D).visible = false
	elif def.get("stationary", false):
		state = "guard"
	else:
		state = "wander"
	if not revenant.is_empty():
		_make_revenant_look()
	if _opts.get("frozen", false):
		_encase_in_ice()
	if _flash_mat == null:
		_flash_mat = StandardMaterial3D.new()
		_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_flash_mat.albedo_color = Color(0.32, 0.28, 0.24)
	brain = MonsterBrain.for_kind(kind)
	sense = MonsterBrain.sense_for(self)
	_stage_update()
	if brain != null:
		brain.setup(self)

func _set_flash(k: float) -> void:
	for mi in parts.get("meshes", []):
		if is_instance_valid(mi):
			(mi as GeometryInstance3D).set_instance_shader_parameter("hit_k", k)

func _make_revenant_look() -> void:
	var glow := MonsterBodies.m(Color(0.4, 1.0, 0.6), 0.4, 3.0)
	for e in parts.eyes:
		(e as MeshInstance3D).material_override = glow
	var l := Label3D.new()
	l.text = display_name
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 40
	l.outline_size = 10
	l.modulate = Color(0.6, 1.0, 0.7)
	l.position = Vector3(0, 2.4 * float(def.scale), 0)
	add_child(l)

# Ancient executives sleep in blocks of glacial ice until something gets too close.
func _encase_in_ice() -> void:
	var s := float(def.scale)
	_ice = Node3D.new()
	var ice := StandardMaterial3D.new()
	ice.albedo_color = Color(0.7, 0.88, 1.0, 0.45)
	ice.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ice.roughness = 0.08
	ice.rim_enabled = true
	ice.rim = 0.6
	ice.emission_enabled = true
	ice.emission = Color(0.35, 0.6, 0.9)
	ice.emission_energy_multiplier = 0.25
	var shard := StandardMaterial3D.new()
	shard.albedo_color = Color(0.85, 0.95, 1.0, 0.7)
	shard.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shard.roughness = 0.15
	var block := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.05, 2.25, 0.95) * s
	block.mesh = bm
	block.material_override = ice
	block.position = Vector3(0, 1.08 * s, 0)
	block.rotation = Vector3(rng.randf_range(-0.06, 0.06), rng.randf_range(-0.3, 0.3), rng.randf_range(-0.08, 0.08))
	_ice.add_child(block)
	for i in 7:
		var sp := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(rng.randf_range(0.2, 0.45), rng.randf_range(0.5, 1.2), rng.randf_range(0.2, 0.4)) * s
		sp.mesh = pm
		sp.material_override = shard
		var a := rng.randf() * TAU
		sp.position = Vector3(cos(a) * 0.55 * s, pm.size.y * 0.4, sin(a) * 0.5 * s)
		sp.rotation = Vector3(rng.randf_range(-0.4, 0.4), a, rng.randf_range(-0.5, 0.5))
		_ice.add_child(sp)
	var frost := OmniLight3D.new()
	frost.light_color = Color(0.5, 0.75, 1.0)
	frost.omni_range = 3.5
	frost.light_energy = 0.6
	frost.position.y = 1.2 * s
	_ice.add_child(frost)
	add_child(_ice)
	# frozen mid-gesture, like the cold caught them mid-meeting
	if parts.has("arm_r"):
		(parts.arm_r as Node3D).rotation = Vector3(0.7, 0, -0.25)
	if parts.has("fore_r"):
		(parts.fore_r as Node3D).rotation.x = 1.5
	if parts.has("torso"):
		(parts.torso as Node3D).rotation.x = -0.1
	if parts.has("head"):
		(parts.head as Node3D).rotation = Vector3(0.15, -0.3, 0.1)

func _shatter_ice() -> void:
	if _ice == null:
		return
	var s := float(def.scale)
	var c := global_position + Vector3.UP * 1.1 * s
	Combat.blood(c, Vector3.UP, Color(0.75, 0.92, 1.0), 26)
	Combat.blood(c + Vector3.UP * 0.6, Vector3.UP, Color(0.95, 0.98, 1.0), 14)
	Combat.flash_light(c, Color(0.55, 0.8, 1.0), 7.0, 3.0, 0.25)
	SFX.play_3d("freeze_crack", c, 4.0, rng.randf_range(0.85, 1.05), 70.0)
	_ice.queue_free()
	_ice = null

# ================= public API =================
func is_targetable() -> bool:
	return not dead and is_inside_tree()

func aim_point(head: bool) -> Vector3:
	if head and parts.has("head"):
		return (parts.head as Node3D).to_global(parts.get("head_center", Vector3(0, 0.16, 0)))
	if parts.has("torso") and not parts.get("quad", false):
		return (parts.torso as Node3D).to_global(Vector3(0, 0.38, 0))
	return global_position + Vector3(0, 0.8 * float(def.scale), 0)

func is_unaware() -> bool:
	if brain != null:
		return stage == "unaware" or (stage == "suspicious" and awareness < 0.7)
	return (state == "wander" or state == "dormant" or state == "investigate" or state == "idle") and awareness < 0.7

func hear(pos: Vector3, radius: float, dist: float, nkind: String) -> void:
	if dead or faction == "haven":
		return
	var eff := radius * float(def.hearing)
	if dist > eff:
		return
	# the sleeping and the frozen do not stir for a fight that is not on their own ground: a
	# firefight at Scrapjaw Yard, 110 m off, used to thaw the Chairman
	if dormant and (_ice != null or def.get("boss", false)) and dist > maxf(leash, 20.0):
		return
	if brain != null:
		_hear_brain(pos, dist, eff, nkind)
		return
	if faction == "wild":
		if def.get("wild", "") == "flee" or dist < eff * 0.5:
			_flee(pos)
		return
	if nkind == "player" or nkind == "explosion" or nkind == "lure" or nkind == "scream" or nkind == "vehicle":
		if dormant:
			# A sleeping Gaunt sleeps through anything the survivor is not there for. A Sentinel's
			# rocket on Camp Halberd's parade ground carries 76 m through the floor to Specimen G-9,
			# and used to wake it (and tell a survivor standing in Haven that something had heard them).
			if def.get("gaunt", false) and not (Journey.dayone_done() and _player_close(60.0)):
				return
			_wake()
		if state == "chase" and not def.get("gaunt", false):
			return
		var err := clampf(dist / eff, 0.0, 1.0) * 6.0
		investigate_pos = pos + Vector3(rng.randf_range(-err, err), 0, rng.randf_range(-err, err))
		var p := _player()
		if def.get("gaunt", false):
			if p != null and nkind == "player":
				target = p
				last_seen = pos
				_set_state("chase")
			else:
				_set_state("investigate")
			return
		if nkind == "lure":
			_set_state("investigate")
			return
		if (dist < eff * 0.45 or (nkind == "scream" and dist < 35.0)) and p != null and _hostile_to_player() and p.global_position.distance_to(pos) < 12.0:
			_engage(p)
		elif state != "chase":
			_set_state("investigate")

func take_hit(info: Dictionary) -> Dictionary:
	if dead:
		return {}
	var amount := float(info.get("dmg", 0.0))
	var head := false
	var pos: Vector3 = info.get("pos", Vector3.INF)
	if not info.get("melee", false) and not info.get("explosive", false) and pos != Vector3.INF and parts.has("head"):
		var hc := aim_point(true)
		head = pos.distance_to(hc) <= float(parts.get("head_r", 0.17)) * float(def.scale) * 1.45
	var leg := false
	if brain != null and not head and not _low and pos != Vector3.INF and not info.get("melee", false) and not info.get("explosive", false) and not parts.get("quad", false):
		leg = pos.y - global_position.y < 0.45 * 1.8 * float(def.scale)
	if head:
		amount *= float(info.get("head_mul", 1.5)) * (1.25 if faction == "undead" else 1.0)
	var element: String = info.get("element", "")
	var weak: String = def.get("weak", "")
	if element == "silver":
		amount *= 2.0 if weak == "silver" else (1.25 if kind == "vampire" else 1.0)
	elif element == "fire":
		amount *= 1.6 if weak == "fire" else 1.0
		ignite(3.0, info.get("attacker", null))
	if info.get("stake", false) and kind == "vampire":
		amount *= 3.0
	if def.get("mech", false) and info.get("explosive", false):
		amount *= 1.6   # armor plate shrugs off bullets, not demo charges
	if _ice != null and not info.get("explosive", false):
		amount *= 0.35  # still mostly encased
	amount *= 1.0 - armor * (0.5 if head else 1.0)
	# a brain may turn some of a hit aside before it lands (the brute's forearm across its face):
	# optional hook absorb(m, info, amount, head) -> the damage that gets through
	if brain != null and brain.has_method("absorb"):
		amount = float(brain.call("absorb", self, info, amount, head))
	if info.get("stun", false):
		stagger = 0.8
	var from_player: bool = info.get("source", "") == "player"
	if from_player:
		hurt_by_player = true
	hp -= amount
	flash_t = 0.07
	flinch_k = clampf(amount / maxf(1.0, hp_max * 0.25), 0.3, 1.0)
	if not def.get("heavy", false) and amount > hp_max * 0.22:
		stagger = maxf(stagger, 0.35)
	var dir: Vector3 = info.get("dir", Vector3.FORWARD)
	_hit_react(dir, flinch_k, pos)
	var hp_pos: Vector3 = pos if pos != Vector3.INF else aim_point(false)
	if faction == "mech":
		Combat.impact(hp_pos, -dir, "metal")
	elif faction == "illuminati":
		Combat.blood(hp_pos, -dir, Color(0.55, 0.75, 0.9) if rng.randf() < 0.5 else Color(0.35, 0.05, 0.08))
	elif faction != "raider" or randf() < 0.6:
		Combat.blood(hp_pos, -dir, Color(0.3, 0.32, 0.12) if kind == "bloater" else Color(0.45, 0.04, 0.04))
	if rng.randf() < 0.5 and faction != "mech":
		SFX.play_3d("hit_flesh", global_position + Vector3.UP, -6.0, rng.randf_range(0.85, 1.15), 30.0)
	if faction == "raider" and rng.randf() < 0.2:
		bark(BARKS_HURT if not def.get("frenzy", false) else BARKS_PSYCHO)
	var attacker: Node = info.get("attacker", null)
	if dormant:
		_wake()
	if attacker is Node3D and _is_enemy(attacker):
		_engage(attacker as Node3D)
	elif from_player and _hostile_to_player():
		_engage(_player())
	elif faction == "wild" and def.get("wild", "") == "charge" and from_player:
		_engage(_player())
	elif faction == "wild":
		_flee(global_position - dir * 5.0)
	if brain != null and hp > 0.0:
		brain.hurt(self, info, amount, "head" if head else ("leg" if leg else "body"))
		_desperate_check()
	var killed := false
	if hp <= 0.0:
		killed = true
		_die(info, head)
	return {"dealt": amount, "killed": killed, "head": head, "element": element, "note": String(info.get("note", ""))}

func knockback(dir: Vector3, force: float) -> void:
	if dead or def.get("stationary", false):
		return
	var resist := 0.15 if def.get("heavy", false) else 1.0
	var f := force * resist
	velocity += Vector3(dir.x, 0, dir.z).normalized() * f + Vector3.UP * f * 0.25
	if f > 3.0:
		stagger = maxf(stagger, 0.25)

# `by` is untyped on purpose: whoever lit the fire may already be freed (a thrower that died while
# its molotov was in the air), and a typed Node parameter rejects a freed instance.
func ignite(dur: float, by = null) -> void:
	if dead:
		return
	burn_t = maxf(burn_t, dur)
	burn_owner = by if (by != null and is_instance_valid(by)) else null
	if _burn_fx == null and not Combat.low_fx():
		_burn_fx = Node3D.new()
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.5, 0.15)
		l.omni_range = 4.0
		l.light_energy = 1.5
		l.position.y = 1.0
		_burn_fx.add_child(l)
		var p := GPUParticles3D.new()
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = Vector3(0.25, 0.8, 0.25)
		pm.direction = Vector3.UP
		pm.gravity = Vector3(0, 2.0, 0)
		pm.initial_velocity_min = 0.5
		pm.initial_velocity_max = 1.5
		pm.scale_min = 0.15
		pm.scale_max = 0.35
		pm.color = Color(1.0, 0.55, 0.15)
		p.process_material = pm
		p.draw_pass_1 = Proc.particle_quad(Proc.particle_soft(Color(1, 1, 1, 1)))
		p.amount = 18
		p.lifetime = 0.6
		p.position.y = 0.9
		_burn_fx.add_child(p)
		add_child(_burn_fx)

func bark(lines: Array) -> void:
	var col := Color(1.0, 0.8, 0.3)
	var snd := "raider_shout"
	var pitch := rng.randf_range(0.85, 1.25)
	match faction:
		"illuminati":
			col = Color(0.95, 0.82, 0.35)
			pitch = rng.randf_range(0.55, 0.7)
		"mech":
			col = Color(1.0, 0.25, 0.2)
			snd = "beep"
			pitch = 1.0
	if def.get("frenzy", false):
		snd = "psycho_laugh"
	_bark_ex(lines, col, snd, pitch)

func _bark_ex(lines: Array, col: Color, snd: String, pitch: float) -> void:
	if dead or lod > 0:
		return
	if _bark == null:
		_bark = Label3D.new()
		_bark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		# the same size on screen at any range: readable across a camp, never a wall of text in
		# your face. Right up close the shout is in your ears, not over the crosshair.
		_bark.fixed_size = true
		_bark.pixel_size = 0.0009
		_bark.font_size = 36
		_bark.outline_size = 9
		_bark.offset = Vector2(0, 36)
		_bark.visibility_range_begin = 3.0
		_bark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_bark.position = Vector3(0, 2.05 * float(def.scale), 0)
		add_child(_bark)
	if _bark_tw != null and _bark_tw.is_valid():
		_bark_tw.kill()
	_bark.text = lines[rng.randi() % lines.size()]
	_bark.modulate = col
	_bark.outline_modulate = Color(0.04, 0.03, 0.02, 0.85)
	_bark.visible = true
	# the outline fades with the words, then the label goes away until the next shout
	_bark_tw = _bark.create_tween()
	_bark_tw.tween_interval(1.6)
	_bark_tw.tween_property(_bark, "modulate:a", 0.0, 0.5)
	_bark_tw.parallel().tween_property(_bark, "outline_modulate:a", 0.0, 0.5)
	_bark_tw.tween_callback(_bark.hide)
	SFX.play_3d(snd, global_position + Vector3.UP * 1.6 * float(def.scale), -2.0, pitch, 50.0)

# ================= perception =================
func _player() -> Player:
	return get_tree().get_first_node_in_group("player") as Player

func _hostile_to_player() -> bool:
	match faction:
		"undead": return GameData.form != "zombie"
		"beast":
			if kind == "werewolf" and GameData.form == "wolf": return false
			if kind == "vampire" and GameData.form == "vampire": return false
			return true
		"raider", "illuminati", "mech": return true
		"wild": return def.get("wild", "") == "charge" and hurt_by_player
	return false

func _is_enemy(n: Node) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	if n is Player:
		return _hostile_to_player() or (faction == "wild" and hurt_by_player)
	if n is Monster:
		return (n as Monster).faction in _enemy_groups()
	return false

# Who this faction fights. Undead and beasts leave each other alone; everyone else
# hates the frozen board and the rogue Sentinels, and they hate everyone back.
func _enemy_groups() -> Array:
	match faction:
		"undead", "beast": return ["raider", "haven", "illuminati", "mech"]
		"wild": return []
	var out := []
	for f in ALL_FACTIONS:
		if f != faction:
			out.append(f)
	return out

func _target_pos(t: Node3D) -> Vector3:
	if t is Player and (t as Player).in_vehicle != null:
		return ((t as Player).in_vehicle as Node3D).global_position
	return t.global_position

func _visibility(t: Node3D, d: float) -> float:
	var sight := float(def.sight)
	var night := GameData.is_night()
	if t is Player:
		var p := t as Player
		if night and not def.get("night_eyes", false):
			sight *= 1.25 if p.flashlight.visible else 0.5
		if p.stance == "crouch":
			sight *= 0.6
		if p.in_vehicle != null:
			sight *= 2.0
	if global_position.y < -4.0 and not def.get("night_eyes", false):
		sight *= 0.7
	if d > sight:
		return 0.0
	var to := _target_pos(t) - global_position
	to.y = 0.0
	var fwd := -global_transform.basis.z
	if d > 3.5 and rad_to_deg(fwd.angle_to(to.normalized())) > float(def.fov) * 0.5:
		return 0.0
	var eye := global_position + Vector3(0, 1.5 * float(def.scale), 0)
	var q := PhysicsRayQueryParameters3D.create(eye, _target_pos(t) + Vector3(0, 1.2, 0), 1 | 2)
	if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		return 0.0
	return clampf(1.7 - d / sight, 0.25, 1.7)

func _perceive(dt: float) -> void:
	var best: Node3D = null
	var best_d := INF
	var p := _player()
	if p != null and not p.dead and _hostile_to_player() and _tether_t <= 0.0:
		var d := global_position.distance_to(_target_pos(p))
		if d < float(def.sight) * 2.0:
			var vis := _visibility(p, d)
			if vis > 0.0:
				awareness += vis * dt * 2.6
				if awareness >= 1.0:
					best = p
					best_d = d
			else:
				awareness = maxf(0.0, awareness - dt * 0.25)
	var reach := float(def.sight) * (1.0 if faction != "haven" else 1.2)
	var gp := global_position
	for g in _enemy_groups():
		for n in _group(g):
			if n == self or not is_instance_valid(n):
				continue
			var d2 := gp.distance_to((n as Node3D).global_position)
			if d2 >= best_d or d2 >= reach or not (n as Monster).is_targetable():
				continue
			if true:
				if _visibility(n, d2) > 0.0:
					best = n
					best_d = d2
	if best != null:
		_engage(best)

func _engage(t: Node3D) -> void:
	if t == null or dead:
		return
	if state != "chase" and t is Player:
		if def.get("bomber", false):
			bark(BARKS_BOMBER)
		elif def.get("frenzy", false):
			bark(BARKS_PSYCHO)
		elif faction == "raider":
			bark(BARKS_SPOT)
		elif kind == "chairman":
			bark(BARKS_CHAIRMAN)
		elif faction == "illuminati":
			bark(BARKS_EXEC)
		elif faction == "mech":
			bark(BARKS_MECH)
			SFX.play_3d("mech_servo", global_position + Vector3.UP * 3.0, 0.0, 0.8, 70.0)
	if state != "chase":
		if kind == "werewolf":
			SFX.play_3d("wolf_howl", global_position + Vector3.UP * 2.0, 0.0, rng.randf_range(0.9, 1.1), 120.0)
		elif faction == "undead" and brain == null and not def.get("gaunt", false) and rng.randf() < 0.6:
			SFX.play_3d("runner_shriek" if def.get("runner", false) else "zombie_attack", global_position + Vector3.UP * 1.6, -2.0, rng.randf_range(0.85, 1.15), 55.0)
	target = t
	awareness = 1.5
	last_seen = _target_pos(t)
	known_pos = last_seen
	known_t = age_t
	sees_target = true
	lost_t = 0.0
	if dormant:
		_wake()
	if state != "chase" and state != "scream":
		_set_state("chase")
	elif _searching:
		_searching = false
		_stage_update()

func _wake() -> void:
	if not dormant:
		return
	dormant = false
	if _ice != null:
		_shatter_ice()
		if kind == "chairman":
			GameData.banner("THE CHAIRMAN AWAKENS", "The board meeting has been called to order.", Color(0.95, 0.82, 0.35))
		var p := _player()
		if p != null and not p.dead and p.global_position.distance_to(global_position) < 25.0:
			target = p
			last_seen = p.global_position
			awareness = 1.5
			_set_state("chase")
			bark(BARKS_CHAIRMAN if kind == "chairman" else BARKS_EXEC)
			return
	if def.get("mech", false):
		SFX.play_3d("mech_servo", global_position + Vector3.UP * 3.0, 4.0, 0.6, 90.0)
		for e in parts.eyes:
			(e as Node3D).visible = true
	if def.get("gaunt", false):
		SFX.play_3d("gaunt_shriek", global_position + Vector3.UP, 6.0, 1.0, 160.0)
		if _player_close(60.0):
			GameData.banner("SOMETHING HEARD YOU", "Stay quiet. Stay low. Don't run.", Color(0.85, 0.85, 0.9))
	_set_state("investigate")

# The survivor is within r metres on the flat and on this floor (not a level above or below).
func _player_close(r: float) -> bool:
	var p := _player()
	if p == null or p.dead:
		return false
	var d := p.global_position - global_position
	return Vector2(d.x, d.z).length() < r and absf(d.y) < 6.0

func _flee(from: Vector3) -> void:
	var away := global_position - from
	away.y = 0.0
	investigate_pos = global_position + away.normalized() * 25.0
	_set_state("flee")

func _set_state(s: String, searching := false) -> void:
	state = s
	state_t = 0.0
	path = PackedVector3Array()
	repath_t = 0.0
	_searching = searching
	_stage_update()

# ================= brain =================
func _think(dt: float) -> void:
	var p := _player()
	var pd := 9999.0
	if p != null:
		pd = global_position.distance_to(p.global_position)
	lod = 0 if pd < 65.0 else (1 if pd < 130.0 else 2)
	_pd = pd
	if parts.has("root"):
		(parts.root as Node3D).visible = lod < 2
		var want_shadow := pd < 40.0
		if want_shadow != _shadows:
			_shadows = want_shadow
			for mi in parts.meshes:
				(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if want_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if night_only and not GameData.is_night() and not is_engaged():
		if pd > 40.0:
			queue_free()
			return
	if kind == "vampire" and not GameData.is_night() and not (global_position.y < -3.0):
		ignite(2.0, null)
	if dbg_brain:
		_dbg_update()
	if def.get("boss", false) and not def.get("gaunt", false) and not horde and _boss_tether(dt):
		return
	if brain != null:
		_think_brain(dt, p, pd)
		return
	match state:
		"dormant":
			if (_ice != null or def.get("mech", false)) and p != null and not p.dead:
				var wake_r := 7.0 if p.stance == "crouch" else 11.0
				if pd < wake_r * float(def.scale):
					_wake()
			return
		"guard":
			_perceive(dt)
		"wander", "idle":
			_perceive(dt)
			if wander_to == Vector3.INF or global_position.distance_to(wander_to) < 1.5 or state_t > 14.0:
				state_t = 0.0
				if rng.randf() < 0.35:
					wander_to = global_position
				else:
					var a := rng.randf() * TAU
					var r := rng.randf_range(4.0, 14.0)
					wander_to = home + Vector3(cos(a) * r, 0, sin(a) * r)
		"investigate":
			_perceive(dt)
			if investigate_pos == Vector3.INF or (global_position.distance_to(investigate_pos) < 2.0 and state_t > 3.0) or state_t > 20.0:
				if def.get("gaunt", false) and not horde:
					home = global_position
				_set_state("wander")
		"chase":
			if target == null or not is_instance_valid(target) or (target is Player and (target as Player).dead) or (target is Monster and (target as Monster).dead):
				target = null
				_set_state("wander")
				return
			if target is Player and not _hostile_to_player():
				target = null
				_set_state("wander")
				return
			var d := global_position.distance_to(_target_pos(target))
			var vis := _visibility(target, d) if not def.get("gaunt", false) else (1.0 if d < 6.0 else 0.0)
			sees_target = vis > 0.0
			if vis > 0.0:
				last_seen = _target_pos(target)
				known_pos = last_seen
				known_t = age_t
				lost_t = 0.0
			else:
				lost_t += dt
				if def.get("gaunt", false):
					var quiet := Hearing.player_noise < 4.0 and target is Player
					if quiet and lost_t > 2.5:
						investigate_pos = last_seen
						target = null
						_set_state("investigate", true)
						return
				elif lost_t > (12.0 if horde else 7.0):
					investigate_pos = last_seen
					target = null
					_set_state("investigate", true)
					return
			if not horde and not def.get("boss", false) and global_position.distance_to(home) > leash * 2.5 and d > 20.0:
				target = null
				investigate_pos = home
				_set_state("investigate")
		"flee":
			if state_t > 7.0:
				_set_state("wander")

func _physics_process(delta: float) -> void:
	if dead:
		return
	_pp = global_position
	if trace or dbg_far > 0.0:
		_trace_tick(delta)
	state_t += delta
	age_t += delta
	think_t -= delta
	if think_t <= 0.0:
		var interval := 0.3 if lod == 0 else (0.9 if lod == 1 else 1.6)
		think_t = interval
		var tt := Time.get_ticks_usec() if prof else 0
		_think(interval)
		if prof:
			_pa("think", Time.get_ticks_usec() - tt)
		if dead or not is_inside_tree():
			return
	if lod >= 2 and not horde and state != "chase" and not stalking:
		return
	# out past 65 m nobody notices a zombie standing still: idle crowds cost nothing
	if lod >= 1 and not horde and not stalking and (state == "wander" or state == "idle" or state == "dormant") and burn_t <= 0.0 and is_on_floor():
		return
	attack_cd -= delta
	special_cd -= delta
	special_cd2 -= delta
	stagger -= delta
	if burn_t > 0.0:
		burn_t -= delta
		var bd := 7.0 * delta * (2.0 if kind == "vampire" else 1.0)
		hp -= bd
		if hp <= 0.0:
			_die({"source": "player" if (burn_owner != null and is_instance_valid(burn_owner) and burn_owner is Player) else "fire", "dir": Vector3.UP, "force": 1.0}, false)
			return
		if burn_t <= 0.0 and _burn_fx != null:
			_burn_fx.queue_free()
			_burn_fx = null
	if not is_on_floor():
		velocity.y -= 24.0 * delta
	elif velocity.y < 0.0:
		velocity.y = -0.5
	var want := Vector3.ZERO
	var speed := 0.0
	_want_spd = 0.0
	if stagger > 0.0 or state == "dormant":
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)
	elif windup > 0.0:
		if not _wind_on or windup > _wind_len:
			_wind_on = true
			_wind_len = windup
		windup -= delta
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
		if target != null and is_instance_valid(target):
			_face(_target_pos(target) - global_position, delta * 6.0)
		if windup <= 0.0:
			_wind_on = false
			_strike()
	elif brain != null and _brain_tick(delta):
		pass
	else:
		match state:
			"wander":
				if wander_to != Vector3.INF and global_position.distance_to(wander_to) > 1.2:
					_steer(wander_to, float(def.walk), delta)
				else:
					_brake(delta)
			"investigate":
				var spd := float(def.walk) * 1.5
				if def.get("runner", false) or def.get("gaunt", false):
					spd = float(def.run) * 0.75
				if investigate_pos != Vector3.INF and global_position.distance_to(investigate_pos) > 1.5:
					_steer(investigate_pos, spd, delta)
				else:
					_brake(delta)
					rotation.y += delta * 0.8
			"flee":
				_steer(investigate_pos, float(def.run), delta)
			"guard":
				_brake(delta)
				if target != null and is_instance_valid(target) and not (target as Monster).dead:
					_ranged(delta)
				else:
					target = null
			"chase":
				if target != null and is_instance_valid(target):
					if def.get("ranged", false):
						_ranged(delta)
					else:
						_melee_chase(delta)
			_:
				_brake(delta)
	# standing still on the floor: skip the (expensive) slide entirely
	if is_on_floor() and absf(velocity.x) + absf(velocity.z) < 0.03 and velocity.y <= 0.0:
		return
	# away from the player the body only slides every other tick, twice as far: half the collision
	# work for a crowd nobody is looking at closely (the halves are staggered across the crowd)
	var half := is_on_floor() and stagger <= 0.0 and _pd > (28.0 if state == "chase" else 16.0)
	if half and (Engine.get_physics_frames() + _anim_ph) % 2 == 1:
		return
	var tm := Time.get_ticks_usec() if prof else 0
	if half:
		velocity.x *= 2.0
		velocity.z *= 2.0
	move_and_slide()
	if half:
		velocity.x *= 0.5
		velocity.z *= 0.5
	if prof:
		_pa("slide", Time.get_ticks_usec() - tm)
		_pa("n_slide", 1)
	_unstick(delta * (2.0 if half else 1.0))

func _process(delta: float) -> void:
	if dead:
		return
	if flash_t > 0.0 or _flash_on > 0.0:
		# the hit blink rides the body's own shader (brighter albedo + a warm edge), fading out fast
		flash_t -= delta
		var k := clampf(flash_t / 0.07, 0.0, 1.0)
		k = k * k * 0.55
		if absf(k - _flash_on) > 0.004 or k == 0.0:
			_flash_on = k
			_set_flash(k)
	if lod >= 2:
		return
	_anim_skip += 1
	_anim_acc += delta
	if lod == 1 and _anim_skip % 3 != 0:
		return
	# the pose is re-solved every frame only up close and on screen; further out, or behind the
	# camera, every 2nd-4th frame (staggered across the crowd) with the time it skipped
	var every := 1 if lod == 1 else _anim_every()
	if (_anim_skip + _anim_ph) % every == 0:
		var ta := Time.get_ticks_usec() if prof else 0
		_animate(minf(_anim_acc, 0.12))
		_anim_acc = 0.0
		if prof:
			_pa("anim", Time.get_ticks_usec() - ta)
			_pa("n_anim", 1)
		if head_shape != null and parts.has("head"):
			head_shape.global_position = aim_point(true)
	_smooth_visual(delta)
	if def.get("groan", false) and lod == 0 and not mute:
		groan_t -= delta
		if groan_t <= 0.0:
			groan_t = rng.randf_range(5.0, 13.0)
			SFX.play_3d("zombie_groan", global_position + Vector3.UP * 1.6, -6.0, rng.randf_range(0.8, 1.2), 32.0)
	if def.get("frenzy", false) and state == "chase" and lod == 0:
		groan_t -= delta
		if groan_t <= 0.0:
			groan_t = rng.randf_range(2.5, 6.0)
			SFX.play_3d("psycho_laugh", global_position + Vector3.UP * 1.6, -4.0, rng.randf_range(0.9, 1.35), 45.0)
	if def.get("mech", false) and lod == 0:
		var hsp := Vector2(velocity.x, velocity.z).length()
		if hsp > 0.4:
			var ph := fposmod(anim_t, PI)
			if ph < _step_ph:
				SFX.play_3d("mech_step", global_position, -2.0, rng.randf_range(0.85, 1.0), 60.0)
				var pl := _player()
				if pl != null and pl.global_position.distance_to(global_position) < 18.0:
					pl.trauma = minf(1.0, pl.trauma + 0.06)
			_step_ph = ph
	if def.get("gaunt", false) and state == "chase" and lod == 0:
		groan_t -= delta
		if groan_t <= 0.0:
			groan_t = rng.randf_range(1.2, 2.5)
			SFX.play_3d("gaunt_click", global_position + Vector3.UP, 0.0, rng.randf_range(0.9, 1.1), 50.0)

# ================= movement =================
func _face(dir: Vector3, k: float) -> void:
	dir.y = 0.0
	if dir.length() < 0.05:
		return
	rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), clampf(k, 0.0, 1.0))

func _brake(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 8.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 8.0 * delta)

func _steer(dest: Vector3, speed: float, delta: float) -> void:
	var to := dest - global_position
	to.y = 0.0
	var next := dest
	if World.nav_ready and to.length() > 2.5 and lod == 0 and not dbg_nonav:
		repath_t -= delta
		var far := to.length() > 20.0
		# a chase re-plans on a timer once the quarry has moved off the old goal; a fixed
		# destination re-plans when the path runs out or the spot changes
		var drift := dest.distance_to(_path_goal)
		var periodic := repath_t <= 0.0 and ((state == "chase" and drift > 1.2) or path_i >= path.size())
		if periodic or path.is_empty() or (drift > (6.0 if far else 2.5) and repath_t < 0.3):
			repath_t = rng.randf_range(1.0, 1.6) if far else rng.randf_range(0.45, 0.75)
			# open ground with a clear line: just run at it, skip the pathfinder
			var direct := false
			var tp := Time.get_ticks_usec() if prof else 0
			if _no_direct_t <= 0.0 and absf(dest.y - global_position.y) < 1.5 and to.length() < 25.0:
				var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.8, dest + Vector3.UP * 0.8, 2)
				direct = get_world_3d().direct_space_state.intersect_ray(q).is_empty()
			var fresh := true
			if direct:
				_beeline = false
				path = PackedVector3Array([dest])
			elif not _nav_take():
				fresh = false
				# over this tick's budget: keep the old path if there is one, else head straight in,
				# and try again shortly (spread out so the crowd does not all ask on the same tick)
				repath_t = rng.randf_range(0.03, 0.2)
				if path.is_empty() or path_i >= path.size():
					path = PackedVector3Array([dest])
					path_i = 0
					fresh = true
				if prof:
					_pa("n_defer", 1)
			else:
				_beeline = false
				path = NavigationServer3D.map_get_path(get_world_3d().navigation_map, global_position, dest, true)
				# the navmesh is islands (downtown, Haven, the camps, the east road) and the query
				# snaps both ends onto the nearest one, so out in the open valley the "route" leads
				# to an island instead of the quarry. A route that does not start here is no route.
				if not path.is_empty():
					var a := path[0]
					var b := path[path.size() - 1]
					var ends_there := Vector2(b.x - dest.x, b.z - dest.z).length() <= 3.0
					# (having just snagged on something while cutting across, a route that does
					# reach the quarry is worth walking over to, even from a nook beside the mesh)
					if trace:
						print("MONTRACE nav id=%d n=%d startoff=%.1f endoff=%.1f nodirect=%.1f" % [get_instance_id() % 100000, path.size(), Vector2(a.x - global_position.x, a.z - global_position.z).length(), Vector2(b.x - dest.x, b.z - dest.z).length(), _no_direct_t])
					var reach := 12.0 if _no_direct_t > 0.0 and ends_there else 3.0
					if Vector2(a.x - global_position.x, a.z - global_position.z).length() > reach:
						path = PackedVector3Array()
					elif not ends_there:
						# it stops short: use the mesh as far as it brings us closer, then cut across
						if b.distance_to(dest) < to.length() - 2.0:
							path.append(dest)
						else:
							path = PackedVector3Array()
				if path.is_empty():
					# off the navmesh: head straight there, tracking the target as it moves, and
					# do not bother the pathfinder again for a while
					path = PackedVector3Array([dest])
					_beeline = true
					repath_t = rng.randf_range(1.6, 2.4)
				if prof:
					_pa("n_path", 1)
			if prof:
				_pa("path", Time.get_ticks_usec() - tp)
			if fresh:
				path_i = 0
				# a stand-in straight line does not count as a plan: keep the old goal so it re-asks
				if direct or path.size() > 1 or repath_t > 0.25:
					_path_goal = dest
		while path_i < path.size() and Vector2(path[path_i].x - global_position.x, path[path_i].z - global_position.z).length() < 0.9:
			path_i += 1
		if path_i < path.size() and not _beeline:
			next = path[path_i]
	_want_spd = speed
	_no_direct_t -= delta
	var dir := next - global_position
	dir.y = 0.0
	if dir.length() > 0.01:
		dir = dir.normalized()
	if _sidestep_t > 0.0:
		_sidestep_t -= delta
		dir = (dir + _sidestep).normalized()
	if GameData.is_night() and faction == "undead":
		speed *= 1.15
	var k := 1.0 - exp(-8.0 * delta)
	velocity.x = lerpf(velocity.x, dir.x * speed, k)
	velocity.z = lerpf(velocity.z, dir.z * speed, k)
	_face(dir, delta * 8.0)

func _unstick(delta: float) -> void:
	# "meant to move but did not": measured as ground it wanted to cover against ground covered.
	# (Velocity is no use here: after a slide into a wall it reads zero, exactly when it matters.)
	stuck_t += delta
	_want_dist += _want_spd * delta
	if stuck_t < 0.6:
		return
	var moved := Vector2(global_position.x - _stuck_check.x, global_position.z - _stuck_check.z).length()
	var meant := _want_dist
	_stuck_check = global_position
	stuck_t = 0.0
	_want_dist = 0.0
	if meant < 0.4 or moved > maxf(0.2, meant * 0.3):
		# only a good stretch under its own steam (not mid-dodge) wipes the memory of the
		# obstacle, or it would forget the wall each time it slid along it and try the same side
		if _sidestep_t <= 0.0:
			_stuck_ok += 1
			if _stuck_ok >= 4:
				_stuck_n = 0
		return
	_stuck_ok = 0
	# what is in the way? a wall gives a direction to slide along; a body just needs going round
	var wall := Vector3.ZERO
	var body := false
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var n := c.get_normal()
		if n.y > 0.7:
			continue
		if c.get_collider() is CharacterBody3D:
			body = true
		else:
			wall += Vector3(n.x, 0.0, n.z)
	if body and wall.length() < 0.1:
		# queued up behind the crowd (or toe to toe with the quarry): shuffle sideways, no hopping
		if _stuck_n % 2 == 0:
			_stuck_side = -_stuck_side
		var fw := -global_transform.basis.z
		_sidestep = Vector3(-fw.z, 0.0, fw.x) * _stuck_side * 0.9
		_sidestep_t = 0.6
		_stuck_n += 1
		return
	_stuck_n += 1
	if trace:
		print("MONTRACE unstick id=%d n=%d meant=%.2f moved=%.2f" % [get_instance_id() % 100000, _stuck_n, meant, moved])
	if state == "wander" and _stuck_n >= 2:
		# nowhere it needs to be: stop pushing at the wall and pick another spot to drift to
		wander_to = Vector3.INF
		_stuck_n = 0
		return
	var fwd := -global_transform.basis.z
	var side := Vector3(-fwd.z, 0.0, fwd.x)
	if wall.length() > 0.1:
		# run along the wall; the first try takes the side it was already leaning toward
		wall = wall.normalized()
		side = Vector3(-wall.z, 0.0, wall.x)
		if _stuck_n == 1 and side.dot(fwd) < 0.0:
			_stuck_side = -1.0
		elif _stuck_n == 1:
			_stuck_side = 1.0
	# low things (kerbs, crates, wreck bonnets) get hopped: blocked at the shins but clear at the
	# chest. A real wall is not worth jumping at. Every second failure turns round and tries the
	# other way along it, for longer each time.
	if is_on_floor():
		var into := -wall if wall.length() > 0.1 else fwd
		var from := global_position + Vector3.UP * 0.85 * float(def.scale)
		var q := PhysicsRayQueryParameters3D.create(from, from + into * 1.3 * float(def.scale), collision_mask & ~(2 | 4))
		if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			velocity.y = 6.8
	if _stuck_n > 1 and _stuck_n % 2 == 0:
		_stuck_side = -_stuck_side
	_sidestep = (side * _stuck_side * 1.7 + wall * 0.5)
	_sidestep_t = minf(0.9 + 0.5 * float(_stuck_n), 3.0)
	path = PackedVector3Array()
	repath_t = 0.0
	_no_direct_t = 8.0

# ================= combat =================
func _melee_chase(delta: float) -> void:
	var tp := _target_pos(target)
	var d := global_position.distance_to(tp)
	var flat := Vector2(tp.x - global_position.x, tp.z - global_position.z).length()
	# specials first
	if def.get("screamer", false) and special_cd <= 0.0 and d < 30.0:
		special_cd = 16.0
		windup = 1.6
		windup_kind = "scream"
		SFX.play_3d("scream", global_position + Vector3.UP * 1.7, 6.0, rng.randf_range(0.95, 1.05), 140.0)
		Hearing.emit_noise(global_position, 55.0, "scream", false)
		var dir_n := get_tree().get_first_node_in_group("director")
		if dir_n != null:
			dir_n.call("screamer_called", global_position)
		return
	if def.get("bloater", false) and d < 2.8 and windup <= 0.0:
		windup = 0.75
		windup_kind = "pop"
		SFX.play_3d("zombie_groan", global_position + Vector3.UP, 0.0, 0.6, 30.0)
		return
	if kind == "goliath":
		if d < 6.5 and special_cd <= 0.0:
			special_cd = 6.0
			windup = 0.95
			windup_kind = "slam"
			SFX.play_3d("goliath_roar", global_position + Vector3.UP * 4.0, 4.0, 1.0, 120.0)
			return
		if d > 12.0 and special_cd2 <= 0.0:
			special_cd2 = 5.5
			windup = 0.8
			windup_kind = "throw"
			return
	if def.get("leaps", false) and d > 4.0 and d < 11.0 and special_cd <= 0.0 and is_on_floor():
		special_cd = 3.5
		var ld := (tp - global_position)
		ld.y = 0.0
		velocity = ld.normalized() * 15.0 + Vector3.UP * 6.5
		SFX.play_3d("wolf_snarl", global_position + Vector3.UP * 1.8, 0.0, 1.0, 50.0)
		return
	if def.get("blinks", false) and d > 7.0 and d < 30.0 and special_cd <= 0.0:
		special_cd = 4.5
		_blink(tp)
		return
	if def.get("bomber", false) and d < float(def.reach) + 0.6 and windup <= 0.0:
		windup = 0.55
		windup_kind = "boom"
		bark(BARKS_BOMBER)
		SFX.play_3d("beep", global_position + Vector3.UP * 1.4, 2.0, 1.6, 40.0)
		return
	if def.get("frenzy", false) and d > 4.0 and d < 9.5 and special_cd <= 0.0 and is_on_floor():
		special_cd = rng.randf_range(2.8, 4.5)
		var pd2 := (tp - global_position)
		pd2.y = 0.0
		velocity = pd2.normalized() * 12.5 + Vector3.UP * 5.5
		SFX.play_3d("psycho_laugh", global_position + Vector3.UP * 1.6, 0.0, rng.randf_range(1.05, 1.3), 50.0)
		return
	if def.get("summons", false) and special_cd2 <= 0.0 and d < 30.0:
		special_cd2 = 22.0
		windup = 1.4
		windup_kind = "summon"
		bark(BARKS_CHAIRMAN)
		return
	if def.get("eye_beam", false) and special_cd <= 0.0 and d > 5.0 and d < 28.0 and _has_los(tp):
		special_cd = rng.randf_range(5.0, 8.0) * (0.6 if def.get("boss", false) else 1.0)
		# the tell: a second and a quarter of rising whine and a gold glare swelling on the pendant
		windup = 1.25
		windup_kind = "beam"
		var eye_at := global_position + Vector3.UP * 1.6 * float(def.scale)
		SFX.play_3d("eye_beam", eye_at, 5.0, 0.55, 80.0)
		Combat.flash_light(eye_at - global_transform.basis.z * 0.3, Color(1.0, 0.85, 0.35), 6.0, 5.0, 1.25)
		for e in parts.eyes:
			(e as Node3D).scale = Vector3.ONE * 2.2
		return
	if flat <= float(def.reach) and absf(tp.y - global_position.y) < 2.5 * float(def.scale):
		_face(tp - global_position, delta * 10.0)
		_brake(delta)
		if attack_cd <= 0.0:
			attack_cd = float(def.rate)
			windup = maxf(0.22, float(def.rate) * 0.32)
			windup_kind = "melee"
			if faction == "undead" and rng.randf() < 0.5:
				SFX.play_3d("zombie_attack", global_position + Vector3.UP * 1.6, -4.0, rng.randf_range(0.9, 1.2), 30.0)
			elif kind == "werewolf":
				SFX.play_3d("wolf_snarl", global_position + Vector3.UP * 1.8, -2.0, rng.randf_range(0.9, 1.1), 40.0)
			elif kind == "vampire":
				SFX.play_3d("vamp_hiss", global_position + Vector3.UP * 1.7, -2.0, 1.0, 30.0)
			elif kind == "psycho":
				bark(["DIE DIE DIE!", "STAB STAB STAB!", "HOLD STILL!"])
	else:
		var spd := float(def.run)
		if kind == "walker" and d > 12.0:
			spd = float(def.walk) * 1.6
		var goal := tp
		if def.get("frenzy", false) and d > 5.0:
			# lunatic zig-zag: hard to track, harder to headshot
			var side := (tp - global_position).cross(Vector3.UP).normalized()
			goal += side * sin(state_t * 3.7 + float(get_instance_id() % 7)) * minf(4.0, d * 0.35)
		_steer(goal, spd, delta)

func _strike() -> void:
	_atk_t = 0.0
	_atk_kind = windup_kind
	_wind_pose = ""
	if brain != null and brain.strike(self, windup_kind):
		return
	match windup_kind:
		"scream":
			return
		"pop":
			_pop()
			return
		"boom":
			_detonate()
			return
		"beam":
			_eye_beam()
			return
		"summon":
			_summon_board()
			return
		"stomp":
			_stomp()
			return
		"rockets":
			_rocket_salvo()
			return
		"slam":
			SFX.play_3d("slam", global_position, 6.0, 0.8, 120.0)
			Combat.impact(global_position + Vector3.UP * 0.1, Vector3.UP, "dirt")
			var p := _player()
			if p != null and not p.dead:
				var d := global_position.distance_to(p.global_position)
				if d < 7.0 and _hostile_to_player():
					GameData.take_damage(dmg * 0.85 * (1.0 - d / 9.0), display_name, global_position, "zombie")
					p.velocity += (p.global_position - global_position).normalized() * 9.0 + Vector3.UP * 6.0
				if d < 30.0:
					p.trauma = minf(1.0, p.trauma + (1.0 - d / 30.0) * 0.9)
			return
		"throw":
			if target != null and is_instance_valid(target):
				var from := global_position + Vector3(0, 4.2, 0)
				var tp := _target_pos(target) + Vector3(0, 1.0, 0)
				var flight := clampf(from.distance_to(tp) / 22.0, 0.6, 1.6)
				var v := (tp - from) / flight
				v.y += 0.5 * 14.0 * flight
				var pr := Projectile.new()
				pr.setup("rock", from, v, {"dmg": dmg * 0.8})
				pr.owner_node = self
				get_parent().add_child(pr)
				SFX.play_3d("goliath_roar", from, 0.0, 1.3, 90.0)
			return
	if target == null or not is_instance_valid(target):
		return
	var tp2 := _target_pos(target)
	var to := tp2 - global_position
	var flat := Vector2(to.x, to.z).length()
	var fwd := -global_transform.basis.z
	if flat > float(def.reach) + 0.7 or fwd.dot(Vector3(to.x, 0, to.z).normalized()) < 0.2:
		return
	if target is Player:
		var p2 := target as Player
		if p2.in_vehicle != null:
			p2.in_vehicle.call("take_hit", {"dmg": dmg, "pos": global_position, "dir": to.normalized()})
			GameData.take_damage(dmg * 0.25, display_name, global_position)
		else:
			GameData.take_damage(dmg, display_name, global_position, def.get("bite", ""))
			if def.has("knock"):
				p2.velocity += Vector3(to.x, 0, to.z).normalized() * float(def.knock) + Vector3.UP * 3.0
		if def.has("drain"):
			hp = minf(hp_max, hp + dmg * float(def.drain))
	elif target is Monster:
		var res: Dictionary = (target as Monster).take_hit({"dmg": dmg, "pos": (target as Monster).aim_point(false), "dir": to.normalized(), "source": "monster", "attacker": self, "head_mul": 1.0, "melee": true})
		if res.get("killed", false) and faction == "raider":
			bark(BARKS_KILL)

func _blink(tp: Vector3) -> void:
	var a := rng.randf() * TAU
	var dest := tp + Vector3(cos(a) * 3.0, 0.5, sin(a) * 3.0)
	var q := PhysicsRayQueryParameters3D.create(dest + Vector3.UP * 3.0, dest + Vector3.DOWN * 6.0, 1 | 2)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return
	Combat.flash_light(global_position + Vector3.UP, Color(0.7, 0.1, 0.2), 6.0, 3.0, 0.3)
	Combat.blood(global_position + Vector3.UP, Vector3.UP, Color(0.15, 0.02, 0.05), 16)
	SFX.play_3d("blink", global_position + Vector3.UP, 0.0, 1.0, 40.0)
	global_position = hit.position + Vector3.UP * 0.1
	velocity = Vector3.ZERO
	_face(tp - global_position, 1.0)
	SFX.play_3d("vamp_hiss", global_position + Vector3.UP, 0.0, 1.0, 40.0)
	attack_cd = minf(attack_cd, 0.25)

func _has_los(tp: Vector3) -> bool:
	var eye := global_position + Vector3(0, 1.5 * float(def.scale), 0)
	var q := PhysicsRayQueryParameters3D.create(eye, tp + Vector3(0, 1.1, 0), 1 | 2)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _detonate() -> void:
	if dead:
		return
	var pos := global_position + Vector3.UP * 0.9
	var blast := dmg
	hp = 0.0
	_die({"source": "player" if hurt_by_player else "self", "dir": Vector3.UP, "force": 12.0, "no_boom": true}, false)
	Combat.explode(pos, 5.0, blast, null)

# The all-seeing eye on the executive's pendant charges, then fires a beam of cold gold light.
func _eye_beam() -> void:
	for e in parts.eyes:
		(e as Node3D).scale = Vector3.ONE
	if target == null or not is_instance_valid(target):
		return
	var from := global_position + Vector3(0, 1.62 * float(def.scale), 0)
	if parts.has("pendant"):
		from = (parts.pendant as Node3D).global_position
	var aim := _target_pos(target) + Vector3(0, 1.1, 0)
	var dir := (aim - from).normalized()
	var spread := deg_to_rad(1.6)
	dir = dir.rotated(Vector3.UP, rng.randf_range(-spread, spread))
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 40.0, 1 | 2 | 4 | 32 | 64)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var end := from + dir * 40.0
	if not hit.is_empty():
		end = hit.position
		var col: Object = hit.collider
		if col is Player:
			GameData.take_damage(dmg * 1.3, display_name, global_position)
			(col as Player).trauma = minf(1.0, (col as Player).trauma + 0.35)
		elif col is Monster and _is_enemy(col):
			(col as Monster).take_hit({"dmg": dmg * 1.6, "pos": hit.position, "dir": dir, "source": "monster", "attacker": self, "head_mul": 1.0})
		else:
			Combat.impact(hit.position, hit.normal, Combat.surface_of(col))
	for i in 3:
		Combat.tracer(from, end, Color(1.0, 0.85, 0.35) if i != 1 else Color(0.6, 0.9, 1.0))
	Combat.flash_light(from, Color(1.0, 0.85, 0.4), 7.0, 4.0, 0.2)
	Combat.flash_light(end, Color(0.6, 0.85, 1.0), 4.0, 3.0, 0.2)
	SFX.play_3d("eye_beam", from, 2.0, 1.0, 80.0)

func _summon_board() -> void:
	var w := get_parent()
	if w == null or not w.has_method("spawn_monster"):
		return
	SFX.play_3d("freeze_crack", global_position + Vector3.UP * 2.0, 6.0, 0.6, 120.0)
	Combat.flash_light(global_position + Vector3.UP * 3.0, Color(1.0, 0.85, 0.4), 14.0, 6.0, 0.5)
	var n := 0
	for m in get_tree().get_nodes_in_group("illuminati"):
		if m != self and (m as Node3D).global_position.distance_to(global_position) < 40.0:
			n += 1
	for i in clampi(4 - n, 0, 2):
		var a := rng.randf() * TAU
		var sp := global_position + Vector3(cos(a) * 4.0, 0.3, sin(a) * 4.0)
		var m = w.call("spawn_monster", "exec", sp, level, {"name": "Board Member", "leash": 60.0, "frozen": true})
		if m != null:
			m.call_deferred("_wake")

func _stomp() -> void:
	SFX.play_3d("slam", global_position, 6.0, 0.7, 110.0)
	Combat.impact(global_position + Vector3.UP * 0.1, Vector3.UP, "dirt")
	for n in get_tree().get_nodes_in_group("monsters"):
		if n != self and _is_enemy(n) and (n as Node3D).global_position.distance_to(global_position) < 5.5:
			(n as Monster).take_hit({"dmg": dmg * 3.5, "pos": (n as Monster).aim_point(false), "dir": Vector3.UP, "source": "monster", "attacker": self, "melee": true})
	var ps := _player()
	if ps != null and not ps.dead:
		var dd := global_position.distance_to(ps.global_position)
		if dd < 5.5 and _hostile_to_player():
			GameData.take_damage(dmg * 3.5 * (1.0 - dd / 8.0), display_name, global_position)
			ps.velocity += (ps.global_position - global_position).normalized() * 11.0 + Vector3.UP * 5.0
		if dd < 25.0:
			ps.trauma = minf(1.0, ps.trauma + (1.0 - dd / 25.0) * 0.7)

func _rocket_salvo() -> void:
	if target == null or not is_instance_valid(target):
		return
	var tp := _target_pos(target) + Vector3(0, 0.9, 0)
	var s := float(def.scale)
	for i in 4:
		var side := -1.0 if i % 2 == 0 else 1.0
		var from := global_position + global_transform.basis.x * side * 0.42 * s + Vector3(0, 1.75 * s, 0) + global_transform.basis.z * 0.12 * s
		var aim := tp + Vector3(rng.randf_range(-2.5, 2.5), rng.randf_range(-0.3, 0.8), rng.randf_range(-2.5, 2.5))
		var v := (aim - from).normalized() * 26.0 + Vector3.UP * 3.0
		var pr := Projectile.new()
		pr.setup("rocket", from, v, {"dmg": dmg * 4.0, "delay": i * 0.12})
		pr.owner_node = self
		get_parent().add_child(pr)
	SFX.play_3d("rocket", global_position + Vector3.UP * 4.0, 2.0, 1.0, 120.0)
	Hearing.emit_noise(global_position, 60.0, "gunfire", false)

func _pop() -> void:
	Combat.gas_cloud(global_position + Vector3.UP * 0.5, 4.8, 10.0)
	SFX.play_3d("bloater_pop", global_position, 4.0, 1.0, 70.0)
	var p := _player()
	if p != null and not p.dead and p.global_position.distance_to(global_position) < 3.5:
		GameData.take_damage(dmg * 2.0, display_name, global_position, "gas")
	_die({"source": "player" if hurt_by_player else "self", "dir": Vector3.UP, "force": 2.0}, false)

func _ranged(delta: float) -> void:
	var tp := _target_pos(target)
	var d := global_position.distance_to(tp)
	var stationary: bool = def.get("stationary", false) or plant
	var eye := global_position + Vector3(0, 1.5 * float(def.scale), 0)
	var q := PhysicsRayQueryParameters3D.create(eye, tp + Vector3(0, 1.1, 0), 1 | 2)
	var los := get_world_3d().direct_space_state.intersect_ray(q).is_empty()
	_face(tp - global_position, delta * (7.0 if not def.get("mech", false) else 3.0))
	if def.get("mech", false):
		if d < 5.5 and special_cd <= 0.0:
			special_cd = 4.0
			windup = 0.9
			windup_kind = "stomp"
			SFX.play_3d("mech_servo", global_position + Vector3.UP * 3.0, 2.0, 0.9, 60.0)
			return
		if def.get("rockets", false) and los and d > 10.0 and special_cd2 <= 0.0:
			special_cd2 = rng.randf_range(7.0, 11.0)
			windup = 0.85
			windup_kind = "rockets"
			SFX.play_3d("beep", global_position + Vector3.UP * 4.0, 2.0, 0.8, 60.0)
			return
	if not stationary:
		if d > float(def.range) or not los:
			_steer(tp, float(def.run), delta)
			burst_left = 0
		else:
			strafe_t -= delta
			if strafe_t <= 0.0:
				strafe_t = rng.randf_range(1.2, 2.8)
				strafe_dir = -strafe_dir if rng.randf() < 0.7 else strafe_dir
			var right := global_transform.basis.x
			var mv := right * strafe_dir * float(def.walk) * 1.3
			if d < 8.0:
				mv += (global_position - tp).normalized() * float(def.walk) * 1.5
			velocity.x = lerpf(velocity.x, mv.x, 1.0 - exp(-6.0 * delta))
			velocity.z = lerpf(velocity.z, mv.z, 1.0 - exp(-6.0 * delta))
	if not los or d > float(def.range) * 1.1:
		return
	if burst_left <= 0:
		if attack_cd <= 0.0:
			burst_left = int(def.burst)
			burst_t = 0.0
			attack_cd = rng.randf_range(1.1, 2.4) if not stationary else rng.randf_range(0.7, 1.3)
		return
	burst_t -= delta
	if burst_t > 0.0:
		return
	burst_t = 0.11 if kind != "guard" else 0.35
	if def.get("mech", false):
		burst_t = 0.16
	burst_left -= 1
	var muzzle := eye
	if parts.has("muzzle"):
		muzzle = (parts.muzzle as Node3D).global_position
	var aim := tp + Vector3(0, 1.05, 0)
	var spread := deg_to_rad(float(def.spread) + clampf(d / 12.0, 0.0, 3.0))
	if target is Player:
		var pv := (target as Player).velocity
		spread += deg_to_rad(clampf(Vector2(pv.x, pv.z).length() * 0.45, 0.0, 3.5))
	var dir := (aim - muzzle).normalized()
	dir = dir.rotated(Vector3.UP, rng.randf_range(-spread, spread)).rotated(global_transform.basis.x, rng.randf_range(-spread, spread) * 0.7)
	var sq := PhysicsRayQueryParameters3D.create(muzzle, muzzle + dir * float(def.range) * 1.5, 1 | 2 | 4 | 32 | 64)
	sq.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(sq)
	var end := muzzle + dir * float(def.range) * 1.5
	if not hit.is_empty():
		end = hit.position
		var col: Object = hit.collider
		if col is Player:
			# a Haven guard shooting past the survivor at the dead behind them does not put a round
			# through the survivor (it used to: 31 damage on the north road, from their own wall)
			if _hostile_to_player():
				GameData.take_damage(dmg, display_name, global_position)
		elif col is Monster and col != self:
			if _is_enemy(col):
				(col as Monster).take_hit({"dmg": dmg * (2.2 if faction == "haven" else 1.0), "pos": hit.position, "dir": dir, "source": "monster", "attacker": self, "head_mul": 1.6})
		elif col != null and col.has_method("take_hit") and col is Node and (col as Node).is_in_group("vehicle"):
			col.take_hit({"dmg": dmg * 0.6, "pos": hit.position, "dir": dir})
		else:
			Combat.impact(hit.position, hit.normal, Combat.surface_of(col))
	var mech := faction == "mech"
	Combat.tracer(muzzle, end, Color(0.55, 0.95, 1.0) if mech else Color(1.0, 0.6, 0.35))
	Combat.flash_light(muzzle, Color(1.0, 0.7, 0.35), 8.0 if mech else 5.0, 2.0)
	SFX.play_3d("shot_lmg" if (mech or kind == "gnasher") else "shot_raider", muzzle, 1.0 if mech else -2.0, rng.randf_range(0.9, 1.1) * (0.7 if mech else 1.0), 120.0)
	Hearing.emit_noise(global_position, 45.0, "gunfire", false)

# A boss keeps to its arena: led out past it by a survivor who has left it too, it turns round and
# walks home, shrugging the survivor off for a few seconds, and mends a little while nobody is
# fighting it (King Gnasher used to follow them 80 m down the road). True when it just turned back.
func _boss_tether(dt: float) -> bool:
	_tether_t -= dt
	if state != "chase":
		if hp < hp_max and state != "dormant":
			hp = minf(hp_max, hp + hp_max * 0.015 * dt)
		return false
	if target == null or not is_instance_valid(target) or not (target is Player):
		return false
	var lim := maxf(leash * 2.0, 28.0)
	if global_position.distance_to(home) <= lim or target.global_position.distance_to(home) <= lim:
		return false
	target = null
	awareness = 0.0
	_tether_t = 6.0
	investigate_pos = home
	_set_state("investigate")
	return true

# ================= brain framework =================
# Shared by every kind that has a brain (scripts/MonsterBrain.gd explains how to write one).
# Kinds without one never reach this code, apart from the stage name and the public reads.

func hp_frac() -> float:
	return clampf(hp / maxf(1.0, hp_max), 0.0, 1.0)

# Seconds since it last saw or heard its quarry (a big number when it never has).
func known_age() -> float:
	return age_t - known_t if known_t >= 0.0 else 9999.0

# Hunting, searching for, or (a brain's own word) stalking this node: the Director's calm timer
# and the despawn checks treat it as in the fight.
func is_engaged(with: Node = null) -> bool:
	if dead:
		return false
	if with != null and target != with:
		return false
	return state == "chase" or stalking

func _stage_update() -> void:
	var s := "unaware"
	if state == "chase" or state == "flee":
		s = "searching" if _searching else ("desperate" if desperate else "hunting")
	elif state == "investigate":
		s = "searching" if _searching else "suspicious"
	elif state == "guard" and target != null:
		s = "hunting"
	if s == stage:
		return
	var was := stage
	stage = s
	if dbg_brain:
		print("BRAIN %s#%d %s -> %s  t=%.1f aw=%.2f d=%.1f %s" % [kind, get_instance_id() % 10000, was, s, age_t, awareness, _pd, behaviour])
		_dbg_update()
	if brain != null:
		_poses.clear()
		_pose_end.clear()
		brain.stage_changed(self, was, s)

func _desperate_check() -> void:
	if desperate or dead or brain == null:
		return
	if brain.wants_desperate(self):
		become_desperate()

# The one-shot change. Brains may also call this themselves (a crippled leg, a dead leader).
func become_desperate() -> void:
	if desperate or dead:
		return
	desperate = true
	if dbg_brain:
		print("BRAIN %s#%d DESPERATE  t=%.1f hp=%.0f%%" % [kind, get_instance_id() % 10000, age_t, hp_frac() * 100.0])
	_stage_update()
	if brain != null:
		brain.desperate(self)

# ---- knowledge ----
# Become suspicious of a place (a glimpse, a noise, an ally's call): go and look.
func notice(at: Vector3) -> void:
	if dead or dormant or state == "chase" or state == "flee" or state == "guard":
		return
	investigate_pos = at
	awareness = maxf(awareness, float(sense.get("sus", 0.35)))
	if state != "investigate":
		_set_state("investigate")
	else:
		state_t = 0.0

# Someone or something told it where its quarry is (a noise while hunting, an ally, the Director).
func tell(at: Vector3) -> void:
	known_pos = at
	known_t = age_t
	last_seen = at
	if _searching:
		_searching = false
		_search_t = 0.0
		_stage_update()

# Where a hunter should be heading: at the quarry while it can see them (and for a beat after),
# otherwise at the last place it knew them to be.
func chase_goal() -> Vector3:
	if target != null and is_instance_valid(target) and (sees_target or lost_t <= float(sense.get("grace", 1.0))):
		return _target_pos(target)
	return known_pos if known_pos != Vector3.INF else global_position

func give_up() -> void:
	target = null
	awareness = minf(awareness, 0.2)
	fight_t = 0.0
	sees_target = false
	wander_to = Vector3.INF
	_set_state("wander")

# ---- movement the brains use ----
func move_to(dest: Vector3, speed: float, delta: float) -> void:
	_steer(dest, speed, delta)

func hold(delta: float, face_pos := Vector3.INF, turn := 6.0) -> void:
	_brake(delta)
	if face_pos != Vector3.INF:
		_face(face_pos - global_position, delta * turn)

func wander_step(delta: float) -> void:
	if wander_to != Vector3.INF and global_position.distance_to(wander_to) > 1.2:
		_steer(wander_to, float(def.walk), delta)
	else:
		_brake(delta)

func investigate_step(delta: float) -> void:
	var spd := float(def.walk) * 1.5
	if def.get("runner", false) or def.get("gaunt", false):
		spd = float(def.run) * 0.75
	if investigate_pos != Vector3.INF and global_position.distance_to(investigate_pos) > 1.5:
		_steer(investigate_pos, spd, delta)
	else:
		_brake(delta)
		rotation.y += delta * 0.8

# The generic hunt: the old chase while it can see its quarry, the last known place when not.
func legacy_chase(delta: float) -> void:
	if state == "flee":
		_steer(investigate_pos, float(def.run), delta)
		return
	if target == null or not is_instance_valid(target):
		_brake(delta)
		return
	if brain == null or sees_target or lost_t <= float(sense.get("grace", 1.0)):
		if def.get("ranged", false):
			_ranged(delta)
		else:
			_melee_chase(delta)
	elif known_pos != Vector3.INF and Vector2(known_pos.x - global_position.x, known_pos.z - global_position.z).length() > 1.5:
		_steer(known_pos, float(def.run), delta)
	else:
		_brake(delta)

# ---- attacks ----
# Root, play `pose_name` over the wind-up (driven by its progress), then brain.strike(self, name).
func start_attack(attack: String, wind: float, cooldown := -1.0, pose_name := "") -> void:
	windup = wind
	windup_kind = attack
	_wind_len = wind
	_wind_on = true
	_wind_pose = pose_name
	if cooldown >= 0.0:
		attack_cd = cooldown

func cancel_attack() -> void:
	windup = 0.0
	_wind_on = false
	_wind_pose = ""

# ---- poses ----
func set_pose(pose_name: String, w := 1.0) -> void:
	_poses[pose_name] = w
	_pose_end.erase(pose_name)

func play_pose(pose_name: String, secs: float, w := 1.0) -> void:
	_poses[pose_name] = w
	_pose_end[pose_name] = age_t + secs

func clear_pose(pose_name := "") -> void:
	if pose_name == "":
		_poses.clear()
		_pose_end.clear()
	else:
		_poses.erase(pose_name)
		_pose_end.erase(pose_name)

func pose_k(pose_name: String) -> float:
	return float(_pose_k.get(pose_name, 0.0))

func _pose_ease(dt: float) -> void:
	if not _pose_end.is_empty():
		for n: String in _pose_end.keys():
			if age_t >= float(_pose_end[n]):
				_pose_end.erase(n)
				_poses.erase(n)
	var k := 1.0 - exp(-pose_rate * dt)
	for n: String in _poses:
		if not _pose_k.has(n):
			_pose_k[n] = 0.0
	for n: String in _pose_k.keys():
		var v := lerpf(float(_pose_k[n]), float(_poses.get(n, 0.0)), k)
		if v < 0.01 and not _poses.has(n):
			_pose_k.erase(n)
		else:
			_pose_k[n] = v

# Lying down or crawling: a low box instead of the standing capsule, so rounds pass over it.
func set_low(on: bool) -> void:
	if on == _low or _col == null:
		return
	_low = on
	if on:
		if _col_stand == null:
			_col_stand = _col.shape
		var s := float(def.scale)
		var b := BoxShape3D.new()
		b.size = Vector3(0.62, 0.5, 1.5) * s
		_col.shape = b
		_col.position = Vector3(0, 0.27, -0.25) * s
	else:
		_col.shape = _col_stand
		_col.position = Vector3(0, (_col_stand as CapsuleShape3D).height * 0.5 if _col_stand is CapsuleShape3D else 0.65, 0)

# ---- allies ----
# A call the others of its faction hear a beat later (so the survivor sees it spread). The caller
# makes the sound and strikes the pose; the listeners answer through brain.ally_called.
func call_allies(call_kind: String, radius: float, at := Vector3.INF) -> void:
	var gp := global_position
	var where := at if at != Vector3.INF else gp
	for n in _group(faction):
		if n == self or not is_instance_valid(n):
			continue
		var a := n as Monster
		if a.dead or a.brain == null or gp.distance_to(a.global_position) > radius:
			continue
		a._calls.append({"kind": call_kind, "pos": where, "from": self, "radius": radius, "t": a.age_t + rng.randf_range(0.5, 1.3)})

func _deliver_calls() -> void:
	for i in range(_calls.size() - 1, -1, -1):
		var c: Dictionary = _calls[i]
		if age_t >= float(c.t):
			_calls.remove_at(i)
			# a caller put down before its call got out called nobody: kill the right one first
			var from = c.get("from", null)
			if from == null or not is_instance_valid(from) or (from as Monster).dead:
				continue
			if not dead and not dormant:
				brain.ally_called(self, c)

# ---- senses ----
# One ray from its eyes to the survivor's chest (lower when they crouch).
func los_to(p: Player) -> bool:
	var eye := global_position + Vector3(0, (0.4 if _low else 1.5) * float(def.scale), 0)
	var q := PhysicsRayQueryParameters3D.create(eye, _target_pos(p) + Vector3(0, 0.85 if p.stance != "stand" else 1.2, 0), 1 | 2)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _perceive_brain(dt: float, p: Player) -> void:
	var best: Node3D = null
	var best_d := INF
	if p != null and not p.dead and _hostile_to_player() and _tether_t <= 0.0:
		var tp := _target_pos(p)
		var d := global_position.distance_to(tp)
		var gain := brain.sight_gain(self, p, d) if sense_mul > 0.0 and d < float(sense.sight) * 2.5 else 0.0
		if gain > 0.0:
			awareness = minf(1.2, awareness + gain * dt)
			if awareness >= 1.0:
				best = p
				best_d = d
			elif awareness >= float(sense.sus) and state != "investigate":
				notice(tp)
		else:
			awareness = maxf(0.0, awareness - float(sense.forget) * dt)
	var reach := float(def.sight) * (1.0 if faction != "haven" else 1.2)
	var gp := global_position
	for g in _enemy_groups():
		for n in _group(g):
			if n == self or not is_instance_valid(n):
				continue
			var d2 := gp.distance_to((n as Node3D).global_position)
			if d2 >= best_d or d2 >= reach or not (n as Monster).is_targetable():
				continue
			if _visibility(n, d2) > 0.0:
				best = n
				best_d = d2
	if best != null:
		_engage(best)

func _hear_brain(pos: Vector3, dist: float, eff: float, nkind: String) -> void:
	if brain.heard(self, pos, nkind, dist):
		return
	if faction == "wild":
		if def.get("wild", "") == "flee" or dist < eff * 0.5:
			_flee(pos)
		return
	if not (nkind == "player" or nkind == "explosion" or nkind == "lure" or nkind == "scream" or nkind == "vehicle"):
		return
	if dormant:
		if def.get("gaunt", false) and not (Journey.dayone_done() and _player_close(60.0)):
			return
		_wake()
	var err := clampf(dist / eff, 0.0, 1.0) * 6.0
	var at := pos + Vector3(rng.randf_range(-err, err), 0, rng.randf_range(-err, err))
	var p := _player()
	var hostile := p != null and not p.dead and _hostile_to_player()
	var theirs := (nkind == "player" or nkind == "vehicle") and hostile
	if state == "chase":
		# already hunting: a noise from a quarry it cannot see is the new last known place
		if theirs and target == p and not sees_target:
			tell(at)
		return
	if nkind == "lure":
		notice(at)
		return
	if nkind == "scream" and dist < 35.0 and hostile and p.global_position.distance_to(pos) < 12.0:
		_engage(p)
		return
	if theirs:
		# a faint, far noise never adds up; a close or a loud one does in a step or a shot or two
		awareness = minf(1.2, awareness + clampf(1.0 - dist / eff, 0.0, 1.0) * 0.9 + 0.1)
		if awareness >= 1.0:
			# hunting by ear: it knows where the noise was, not where the survivor is
			_engage(p)
			known_pos = at
			last_seen = at
			sees_target = false
			return
	else:
		awareness = maxf(awareness, float(sense.sus) + 0.15)
	if awareness >= float(sense.sus):
		notice(at)

func _think_brain(dt: float, p: Player, pd: float) -> void:
	if not _calls.is_empty():
		_deliver_calls()
	match state:
		"dormant":
			# a brain may run its own sleep (the Sentinel's scanner, the frozen board's cracking shells)
			if brain.has_method("asleep") and bool(brain.call("asleep", self, dt, p, pd)):
				return
			if (_ice != null or def.get("mech", false)) and p != null and not p.dead:
				var wake_r := 7.0 if p.stance == "crouch" else 11.0
				if pd < wake_r * float(def.scale):
					_wake()
			return
		"guard":
			_perceive_brain(dt, p)
		"wander", "idle":
			_perceive_brain(dt, p)
			if state == "wander" and (wander_to == Vector3.INF or global_position.distance_to(wander_to) < 1.5 or state_t > 14.0):
				state_t = 0.0
				if rng.randf() < 0.35:
					wander_to = global_position
				else:
					var a := rng.randf() * TAU
					var r := rng.randf_range(4.0, 14.0)
					wander_to = home + Vector3(cos(a) * r, 0, sin(a) * r)
		"investigate":
			_perceive_brain(dt, p)
			if state == "investigate":
				var there := investigate_pos == Vector3.INF or global_position.distance_to(investigate_pos) < 2.0
				if (there and state_t > 3.0 and awareness < float(sense.sus)) or state_t > 20.0:
					_set_state("wander")
		"chase":
			if target == null or not is_instance_valid(target) or (target is Player and ((target as Player).dead or not _hostile_to_player())) or (target is Monster and (target as Monster).dead):
				give_up()
				return
			var tp := _target_pos(target)
			var d := global_position.distance_to(tp)
			fight_t += dt
			var grace := float(sense.grace)
			if brain.can_see(self, target, d):
				sees_target = true
				last_seen = tp
				known_pos = tp
				known_t = age_t
				lost_t = 0.0
				if _searching:
					_searching = false
					_stage_update()
			else:
				sees_target = false
				lost_t += dt
				if lost_t <= grace and (known_pos == Vector3.INF or tp.distance_to(known_pos) < 7.0):
					# a beat of grace: it saw which way they went (not where a blink or a lift took them)
					last_seen = tp
					known_pos = tp
					known_t = age_t
				elif not _searching:
					var kd := 0.0 if known_pos == Vector3.INF else Vector2(known_pos.x - global_position.x, known_pos.z - global_position.z).length()
					if kd < 2.5 or lost_t > grace + 14.0:
						_searching = true
						_search_t = 0.0
						_stage_update()
				else:
					_search_t += dt
					if _search_t > float(sense.search) * (1.5 if horde else 1.0):
						give_up()
						return
			if not horde and not def.get("boss", false) and global_position.distance_to(home) > leash * 2.5 and d > 20.0:
				target = null
				investigate_pos = home
				_set_state("investigate")
		"flee":
			if state_t > 7.0:
				_set_state("wander")
	if dead or not is_inside_tree():
		return
	_desperate_check()
	brain.think(self, dt)

# Per physics tick, near the survivor: the kind's own behaviour for the stage it is in. Far off
# (LOD 1+) only hunters run a brain, and a cheap one; the rest fall through to the old steering.
func _brain_tick(delta: float) -> bool:
	if state == "guard":
		return false
	if lod > 0:
		if state == "chase" and target != null and is_instance_valid(target):
			brain.far(self, delta)
			return true
		return false
	match stage:
		"unaware":
			brain.idle(self, delta)
		"suspicious":
			brain.suspicious(self, delta)
		"searching":
			if state == "chase":
				brain.search(self, delta)
			else:
				brain.suspicious(self, delta)
		_:
			if state == "flee" or (target != null and is_instance_valid(target)):
				brain.hunt(self, delta)
			else:
				_brake(delta)
	return true

# dev: RT_DEBUG_BRAIN=1 floats what it is thinking over its head
func _dbg_update() -> void:
	if not is_inside_tree():
		return
	if lod > 0:
		if _dbg != null:
			_dbg.visible = false
		return
	if _dbg == null:
		_dbg = Label3D.new()
		_dbg.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_dbg.fixed_size = true
		_dbg.pixel_size = 0.0008
		_dbg.font_size = 30
		_dbg.outline_size = 8
		_dbg.no_depth_test = true
		_dbg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_dbg.position = Vector3(0, 2.3 * float(def.scale), 0)
		add_child(_dbg)
	_dbg.visible = true
	var col := Color(0.7, 0.85, 0.7)
	match stage:
		"suspicious": col = Color(1.0, 0.9, 0.3)
		"hunting": col = Color(1.0, 0.4, 0.3)
		"searching": col = Color(1.0, 0.65, 0.25)
		"desperate": col = Color(1.0, 0.3, 0.9)
	_dbg.modulate = col
	var known := ""
	if known_pos != Vector3.INF and stage != "unaware":
		known = "  known %.1fs%s" % [known_age(), " (sees)" if sees_target else ""]
	_dbg.text = "%s%s  %s\n%s  aw %.2f%s" % [kind, "" if brain != null else " (legacy)", stage.to_upper(), behaviour if behaviour != "" else state, awareness, known]

# ================= death =================
func _die(info: Dictionary, head: bool) -> void:
	if dead:
		return
	dead = true
	remove_from_group("monsters")
	remove_from_group(faction)
	set_physics_process(false)
	var by_player: bool = info.get("source", "") == "player" or (hurt_by_player and info.get("source", "") in ["fire", "self", "explosion", "gas"])
	if by_player and xp_value > 0:
		GameData.register_kill(kind, faction, head, xp_value)
	died.emit(self, info)
	if brain != null:
		mem["die_info"] = info      # what killed it, for the brain's died() (where the round landed, what kind)
		brain.died(self)
	_drop_loot()
	if def.get("bloater", false) and info.get("source", "") != "self":
		Combat.gas_cloud(global_position + Vector3.UP * 0.5, 4.5, 9.0)
		SFX.play_3d("bloater_pop", global_position, 2.0, 1.0, 60.0)
	var boom_at := global_position
	if def.get("bomber", false) and not info.get("no_boom", false) and not mem.get("no_boom", false):
		# shot the dynamite: chain reaction, deferred so blasts don't recurse mid-loop
		var bd := dmg * 0.8
		(func(): Combat.explode(boom_at + Vector3.UP * 0.9, 4.5, bd, null)).call_deferred()
	if def.get("mech", false):
		var sc := float(def.scale)
		(func(): Combat.explode(boom_at + Vector3.UP * 1.2 * sc, 6.0, 55.0, null)).call_deferred()
		SFX.play_3d("crash", global_position + Vector3.UP * 2.0, 4.0, 0.6, 100.0)
	if faction == "illuminati":
		Combat.blood(global_position + Vector3.UP, Vector3.UP, Color(0.8, 0.92, 1.0), 20)
		SFX.play_3d("freeze_crack", global_position + Vector3.UP, 0.0, 0.8, 50.0)
	if def.get("boss", false):
		SFX.play_3d("goliath_roar" if faction in ["undead", "illuminati"] else "raider_shout", global_position + Vector3.UP * 2.0, 4.0, 0.7, 120.0)
	elif faction == "undead" and rng.randf() < 0.4:
		SFX.play_3d("zombie_groan", global_position + Vector3.UP, -4.0, 0.7, 30.0)
	_ragdoll(info)
	queue_free()

func _drop_loot() -> void:
	var table: Array = LOOT.get(def.get("loot", ""), [])
	var parent := get_parent()
	if parent == null:
		return
	var drops := []
	for row in table:
		if rng.randf() > float(row[3]):
			continue
		var id: String = row[0]
		var n := rng.randi_range(int(row[1]), int(row[2]))
		match id:
			"@weapon_boss":
				drops.append(ItemDB.roll_weapon("", level + 1, maxi(3, ItemDB.roll_rarity(level, 0.6, 3))))
			"@raider_gun":
				drops.append(ItemDB.roll_weapon(["smg", "ar", "shotgun", "pistol", "revolver"][rng.randi() % 5], level))
			"@armor_good":
				drops.append(ItemDB.roll_armor("", level, maxi(2, ItemDB.roll_rarity(level, 0.5, 2))))
			_:
				if id.begins_with("@"):
					for i in n:
						drops.append_array(ItemDB._roll_entry(id, 1, level, float(GameData.derived().luck), GameData.owned_ammo_types()))
				else:
					drops.append({"id": id, "count": n})
	for e in drops:
		var lp := LootPickup.new()
		lp.entry = e
		parent.add_child(lp)
		lp.global_position = global_position + Vector3(rng.randf_range(-0.5, 0.5), 1.0, rng.randf_range(-0.5, 0.5))
		lp.linear_velocity = Vector3(rng.randf_range(-2, 2), rng.randf_range(3, 5), rng.randf_range(-2, 2))

func _ragdoll(info: Dictionary) -> void:
	var parent := get_parent()
	if parent == null or not parts.has("root"):
		return
	var s := float(def.scale)
	var body := Corpse.new()
	body.collision_layer = 16
	body.collision_mask = 1 | 2
	body.mass = 45.0 * s
	body.axis_lock_angular_x = true
	body.axis_lock_angular_z = true
	body.angular_damp = 3.0
	var pm := PhysicsMaterial.new()
	pm.friction = 1.0
	pm.bounce = 0.0
	body.physics_material_override = pm
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.5, 0.3, 0.5) * s
	cs.shape = bs
	cs.position = Vector3(0, bs.size.y * 0.5, 0)
	body.add_child(cs)
	parent.add_child(body)
	body.global_transform = global_transform
	var root: Node3D = parts.root
	root.reparent(body, true)
	_set_flash(0.0)
	var dir: Vector3 = info.get("dir", -global_transform.basis.z)
	var ld := dir * global_transform.basis
	# shot from the front it goes over backwards; from behind, onto its face
	var onback := ld.z > 0.2 or (ld.z > -0.2 and rng.randf() < 0.5)
	body.dur = (1.05 if def.get("heavy", false) else 0.78) * sqrt(maxf(1.0, s))
	body.thud_pitch = clampf(1.0 / s, 0.45, 1.0) * rng.randf_range(0.8, 1.0)
	_death_pose(body, onback)
	var force := clampf(float(info.get("force", 3.0)), 1.5, 22.0)
	var push := Vector3(dir.x, 0, dir.z)
	if push.length() > 0.01:
		push = push.normalized()
	# set the velocity outright: an impulse on a body that only just entered the tree can be
	# applied against the default 1 kg mass and fling the corpse across the map
	body.linear_velocity = push * force * 0.2 + Vector3.UP * (maxf(0.0, dir.y) * force * 0.3 + force * 0.04)
	body.angular_velocity = Vector3(0, rng.randf_range(-1.5, 1.5), 0)
	corpses.append(body)
	while corpses.size() > 14:
		var old = corpses.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	var t := body.create_tween()
	t.tween_interval(9.0 if not def.get("boss", false) else 40.0)
	t.tween_property(root, "position:y", -1.2 * s, 2.0)
	t.tween_callback(func():
		corpses.erase(body)
		body.queue_free())

# Where every joint ends up once the thing has finished falling.
func _death_pose(body: Corpse, onback: bool) -> void:
	if parts.get("quad", false):
		var b: Node3D = parts.torso
		var over := -1.0 if rng.randf() < 0.5 else 1.0
		body.hips = b
		body.hy0 = b.position.y
		body.hy1 = 0.24 if kind == "boar" else 0.2
		body.drop(b, Vector3(0, 0, over * 1.42), 0.0, 0.85)
		var legs: Array = parts.legs
		var lows: Array = parts.get("legs_lo", [])
		for i in legs.size():
			body.drop(legs[i], Vector3((0.5 if i < 2 else -0.5) + rng.randf_range(-0.2, 0.2), 0, -over * 0.25), 0.1, 1.0)
			if i < lows.size():
				# the legs fold as it goes down, some tucked, some kicked out straight
				var fold := rng.randf_range(0.2, 1.3) if rng.randf() < 0.7 else 0.05
				body.drop(lows[i], Vector3(-fold if i < 2 else fold * 0.8, 0, 0), 0.2, 1.0)
		body.drop(parts.head, Vector3(-0.5, 0, over * 0.3), 0.2, 1.0)
		return
	var ps: Dictionary = parts.get("pose", {})
	var mm: Dictionary = parts.get("m", {})
	var g := float(mm.get("g", 1.0))
	if String(ps.get("style", "")) == "gaunt" or _aim > 0.5 and String(ps.get("style", "")) == "wolf":
		onback = false
	var f := 1.0 if onback else -1.0
	var hips: Node3D = parts.hips
	body.hips = hips
	body.hy0 = hips.position.y
	body.hy1 = 0.1 * g + 0.03
	# not every body ends the same way: some fold onto their side with the knees drawn up, some go
	# over backwards twisted at the waist (big, slow bodies just go over)
	var heavy: bool = def.get("heavy", false)
	if not heavy and String(ps.get("style", "")) != "gaunt":
		var roll := rng.randf()
		if force_death != "":
			onback = force_death in ["back", "twist"]
			f = 1.0 if onback else -1.0
			roll = 0.0 if force_death in ["side", "twist"] else 1.0
		if not onback and roll < 0.45:
			_death_side(body, g)
			return
		if onback and roll < 0.4:
			_death_twist(body, g)
			return
	var hips_to := Vector3(0, rng.randf_range(-0.3, 0.3), rng.randf_range(-0.12, 0.12))
	var torso_to := Vector3(f * 1.42, rng.randf_range(-0.25, 0.25), rng.randf_range(-0.15, 0.15))
	var spine_to := Vector3(f * 0.1, rng.randf_range(-0.2, 0.2), rng.randf_range(-0.1, 0.1))
	body.drop(hips, hips_to, 0.0, 0.7)
	body.drop(parts.torso, torso_to, 0.18, 0.92)
	body.drop(parts.get("spine"), spine_to, 0.25, 1.0)
	body.drop(parts.head, Vector3(f * rng.randf_range(0.1, 0.4), rng.randf_range(-0.9, 0.9), rng.randf_range(-0.3, 0.3)), 0.4, 1.0)
	if parts.has("jaw"):
		body.drop(parts.jaw, Vector3(-0.5, 0, 0), 0.3, 0.8)
	if parts.has("tail"):
		# the tail goes down flat along the ground behind it
		body.drop(parts.tail, Vector3(-0.85, rng.randf_range(-0.6, 0.6), 0), 0.2, 0.9)
	# gravity lays the arms down: each one settles flat on the ground somewhere between up beside
	# the head and down along the side, and the elbow only bends where it would fold onto the ground
	var sp_b := Basis.from_euler(hips_to) * Basis.from_euler(torso_to) * Basis.from_euler(spine_to)
	var along := Vector3(sp_b.y.x, 0.0, sp_b.y.z).normalized()
	# one arm usually ends down along the side; the other anywhere from flung up by the head to
	# folded across the body, so the pair almost never lies spread out like a star
	var spread := [rng.randf_range(2.35, 3.0), (rng.randf_range(0.5, 1.3) if rng.randf() < 0.45 else rng.randf_range(2.2, 3.05))]
	if rng.randf() < 0.5:
		spread.reverse()
	for side: float in [-1.0, 1.0]:
		var sfx := "l" if side < 0.0 else "r"
		var bend := rng.randf() < 0.5
		if onback:
			# sits down hard and goes over backwards: one knee stays up, the other slides flat
			body.drop(parts["leg_" + sfx], Vector3(rng.randf_range(2.0, 2.3) if bend else rng.randf_range(1.42, 1.55), 0, side * rng.randf_range(0.1, 0.4)), 0.0, 0.8)
			body.drop(parts.get("shin_" + sfx), Vector3(-rng.randf_range(1.6, 1.9) if bend else -rng.randf_range(0.02, 0.25), 0, 0), 0.0, 0.85)
		else:
			# knees buckle, then it pitches onto its face
			body.drop(parts["leg_" + sfx], Vector3(-rng.randf_range(1.3, 1.45), 0, side * rng.randf_range(0.05, 0.3)), 0.12, 0.92)
			body.drop(parts.get("shin_" + sfx), Vector3(-rng.randf_range(0.05, 0.5), 0, 0), 0.0, 0.9)
		var lat := Vector3(sp_b.x.x * side, 0.0, sp_b.x.z * side).normalized()
		var th: float = spread[0 if side < 0.0 else 1]
		var dw := (along * cos(th) + lat * sin(th)).normalized()
		dw = (dw * cos(0.12) + Vector3.DOWN * sin(0.12)).normalized()
		var dl := sp_b.inverse() * dw
		var arm_to := Vector3(atan2(-dl.z, -dl.y), 0.0, asin(clampf(dl.x, -1.0, 1.0)))
		var arm_b := sp_b * Basis.from_euler(arm_to)
		var best := 0.05
		var best_s := -99.0
		for e: float in [0.05, 0.35, 0.7, 1.05, 1.4]:
			var fy := (arm_b * Vector3(0.0, -cos(e), -sin(e))).y
			var sc := -absf(fy + 0.1) + rng.randf() * 0.15 - e * 0.04
			if fy > 0.12 or fy < -0.55:
				sc -= 2.0
			if sc > best_s:
				best_s = sc
				best = e
		body.drop(parts["arm_" + sfx], arm_to, 0.15 if not onback else 0.2, 1.0)
		body.drop(parts.get("fore_" + sfx), Vector3(best, 0, 0), 0.3, 1.0)
	# whatever it was holding falls out of its hand and lies flat beside it
	_death_drop_held(body)

# Down on its side: the hips roll over, the knees come up, the ground-side arm ends out in front
# under the head and the other drapes over the body; the head lolls onto the ground.
func _death_side(body: Corpse, g: float) -> void:
	var sd := -1.0 if rng.randf() < 0.5 else 1.0          # +1 ends on its right side
	var hips: Node3D = parts.hips
	body.hy1 = 0.13 * g + 0.04
	body.drop(hips, Vector3(rng.randf_range(-0.15, 0.1), rng.randf_range(-0.3, 0.3), -sd * 1.45), 0.05, 0.8)
	body.drop(parts.torso, Vector3(-rng.randf_range(0.15, 0.45), rng.randf_range(-0.2, 0.2), -sd * rng.randf_range(0.0, 0.15)), 0.15, 0.92)
	body.drop(parts.get("spine"), Vector3(-rng.randf_range(0.1, 0.3), rng.randf_range(-0.2, 0.2), 0), 0.2, 1.0)
	body.drop(parts.head, Vector3(rng.randf_range(-0.3, 0.2), rng.randf_range(-0.4, 0.4), sd * rng.randf_range(0.3, 0.6)), 0.35, 1.0)
	if parts.has("jaw"):
		body.drop(parts.jaw, Vector3(-0.45, 0, 0), 0.3, 0.8)
	if parts.has("tail"):
		body.drop(parts.tail, Vector3(-0.6, rng.randf_range(-0.6, 0.6), 0), 0.2, 0.9)
	for side: float in [-1.0, 1.0]:
		var sfx := "l" if side < 0.0 else "r"
		var under := side == sd
		# knees drawn up, the top leg further forward than the one underneath
		body.drop(parts["leg_" + sfx], Vector3(rng.randf_range(0.5, 0.9) if under else rng.randf_range(0.9, 1.45), 0, side * rng.randf_range(0.0, 0.12)), 0.0, 0.85)
		body.drop(parts.get("shin_" + sfx), Vector3(-rng.randf_range(0.7, 1.3) if under else -rng.randf_range(1.2, 1.9), 0, 0), 0.05, 0.9)
		if under:
			body.drop(parts["arm_" + sfx], Vector3(rng.randf_range(1.2, 1.9), 0, side * rng.randf_range(0.0, 0.3)), 0.15, 1.0)
			body.drop(parts.get("fore_" + sfx), Vector3(rng.randf_range(0.1, 0.7), 0, 0), 0.3, 1.0)
		else:
			body.drop(parts["arm_" + sfx], Vector3(rng.randf_range(0.5, 1.0), 0, -side * rng.randf_range(0.2, 0.5)), 0.2, 1.0)
			body.drop(parts.get("fore_" + sfx), Vector3(rng.randf_range(0.6, 1.3), 0, 0), 0.35, 1.0)
	_death_drop_held(body)

# Over backwards but twisted: the hips go over onto one side, the chest stays on its back, one leg
# crossed over the other with the knee bent, the arms thrown the way the trunk turned.
func _death_twist(body: Corpse, g: float) -> void:
	var sd := -1.0 if rng.randf() < 0.5 else 1.0
	var hips: Node3D = parts.hips
	var hr := rng.randf_range(0.7, 1.05)
	body.hy1 = 0.12 * g + 0.035
	var hips_to := Vector3(0, rng.randf_range(-0.25, 0.25), -sd * hr)
	body.drop(hips, hips_to, 0.0, 0.75)
	# the chest ends flat on its back whatever the hips did: undo their roll in the torso's own frame
	var want := Basis.from_euler(Vector3(0, sd * rng.randf_range(0.1, 0.35), 0)) * Basis.from_euler(Vector3(1.42, 0, 0))
	var tb := Basis.from_euler(hips_to).inverse() * want
	body.drop(parts.torso, tb.get_euler(), 0.18, 0.92)
	body.drop(parts.get("spine"), Vector3(0.12, sd * rng.randf_range(0.0, 0.25), sd * 0.12), 0.25, 1.0)
	body.drop(parts.head, Vector3(rng.randf_range(0.1, 0.4), sd * rng.randf_range(0.4, 1.0), rng.randf_range(-0.2, 0.2)), 0.4, 1.0)
	if parts.has("jaw"):
		body.drop(parts.jaw, Vector3(-0.55, 0, 0), 0.3, 0.8)
	if parts.has("tail"):
		body.drop(parts.tail, Vector3(-0.85, rng.randf_range(-0.6, 0.6), 0), 0.2, 0.9)
	for side: float in [-1.0, 1.0]:
		var sfx := "l" if side < 0.0 else "r"
		var top := side != sd
		body.drop(parts["leg_" + sfx], Vector3(rng.randf_range(1.1, 1.5) if top else rng.randf_range(0.3, 0.7), 0, -side * (rng.randf_range(0.2, 0.45) if top else 0.05)), 0.0, 0.85)
		body.drop(parts.get("shin_" + sfx), Vector3(-rng.randf_range(0.9, 1.5) if top else -rng.randf_range(0.2, 0.7), 0, 0), 0.05, 0.9)
		# lying on its back, "forward" is up into the air: the arms lie flat, one thrown out on the side
		# the trunk turned toward (sometimes up past the head), the other loose along the body
		var flung := side == sd
		var ax := (rng.randf_range(2.65, 3.0) if rng.randf() < 0.4 else rng.randf_range(-0.05, 0.25)) if flung else rng.randf_range(-0.1, 0.2)
		body.drop(parts["arm_" + sfx], Vector3(ax, 0, side * (rng.randf_range(0.7, 1.25) if flung else rng.randf_range(0.12, 0.4))), 0.15, 1.0)
		body.drop(parts.get("fore_" + sfx), Vector3(rng.randf_range(0.05, 0.45), 0, 0), 0.3, 1.0)
	_death_drop_held(body)

func _death_drop_held(body: Corpse) -> void:
	for nm in ["gun", "wp", "cane", "brief"]:
		for fsfx in ["fore_r", "fore_l"]:
			var hand: Node3D = parts.get(fsfx)
			var held: Node3D = null
			if hand != null:
				held = hand.get_node_or_null(nm) as Node3D
			if held != null:
				body.loose(held, parts.root as Node3D, rng)

# A corpse: a low physics body that slides and gets thrown about, carrying a figure whose
# joints give way over the next second. Knees fold, hips drop, the torso flops after them.
class Corpse extends RigidBody3D:
	var joints := []
	var hips: Node3D = null
	var hy0 := 0.0
	var hy1 := 0.0
	var t := 0.0
	var dur := 0.8
	var thud := false
	var thud_pitch := 1.0

	func drop(n: Node3D, to: Vector3, t0 := 0.0, t1 := 1.0) -> void:
		if n != null:
			joints.append([n, n.rotation, to, t0, t1])

	# A held weapon slips out of the dead hand and falls flat beside the body, lying on its side.
	func loose(n: Node3D, root: Node3D, r: RandomNumberGenerator) -> void:
		n.reparent(root, true)
		var b := n.transform.basis.orthonormalized()
		var long_y := n.name.begins_with("cane")
		var ax: Vector3 = b.y if long_y else b.z
		var lh := Vector3(ax.x, 0.0, ax.z)
		lh = lh.normalized() if lh.length() > 0.05 else Vector3.RIGHT
		lh = lh.rotated(Vector3.UP, r.randf_range(-0.5, 0.5))
		var tb: Basis
		if long_y:
			var z := Vector3.UP
			tb = Basis(lh.cross(z), lh, z)
		else:
			var x := Vector3.UP if r.randf() < 0.5 else Vector3.DOWN
			tb = Basis(x, lh.cross(x), lh)
		var p := n.position
		var to := Transform3D(tb, Vector3(p.x + r.randf_range(-0.15, 0.15), 0.03, p.z + r.randf_range(-0.15, 0.15)))
		var tw := create_tween()
		tw.tween_property(n, "transform", to, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(func(): SFX.play_3d("land", n.global_position, -13.0, 1.7, 18.0))

	func _process(delta: float) -> void:
		t += delta
		var u := clampf(t / dur, 0.0, 1.0)
		for j in joints:
			var t0: float = j[3]
			var a := clampf((u - t0) / maxf(0.01, float(j[4]) - t0), 0.0, 1.0)
			# a fall accelerates, then settles with a little give
			var e := lerpf(a * a, a * a * (3.0 - 2.0 * a), a)
			(j[0] as Node3D).rotation = (j[1] as Vector3).lerp(j[2], e)
		if hips != null:
			var a2 := clampf(u / 0.62, 0.0, 1.0)
			var bounce := 0.0
			if u > 0.62:
				var b := (u - 0.62) / 0.38
				bounce = sin(b * PI) * 0.035 * (1.0 - b)
			hips.position.y = lerpf(hy0, hy1, a2 * a2) + bounce
		if u >= 0.6 and not thud:
			thud = true
			SFX.play_3d("land", global_position, -9.0, thud_pitch, 26.0)
		if u >= 1.0:
			set_process(false)

# ================= animation =================
# Conventions (everything faces -Z): a pivot whose mass hangs down (arm, fore, leg, shin)
# swings forward with +x; one whose mass stands up (torso, spine, head) bends forward with
# -x. Elbows flex with +x, knees with -x, +y turns left. Left limbs open outward with -z.

# A hit kicks springs where it lands, so the body is knocked the way the round was travelling
# and recovers: a head shot snaps the head back, a body shot pitches and twists the trunk
# about the wound, a leg shot buckles that knee.
func _hit_react(dir: Vector3, k: float, pos := Vector3.INF) -> void:
	var b := global_transform.basis
	var ld := dir * b
	ld.y = 0.0
	if ld.length() > 0.01:
		ld = ld.normalized()
	var w := 0.4 if def.get("heavy", false) else 1.0
	var s := float(def.scale)
	var lp := Vector3(0, 1.0 * s, 0)
	if pos != Vector3.INF:
		lp = (pos - global_position) * b
	var hgt := lp.y / (1.8 * s)
	var kick := (5.0 + 9.0 * k) * w
	# torque about the spine from an off-centre hit: the struck shoulder goes with the round
	var tw := clampf((lp.z * ld.x - lp.x * ld.z) / (0.25 * s), -1.0, 1.0)
	var quad: bool = parts.get("quad", false)
	if hgt > 0.82 and not quad:
		_hflv += Vector3(ld.z * 1.6, tw * 0.9 - ld.x * 0.5, -ld.x * 1.2) * kick * 1.3
		_flv += Vector3(ld.z, tw * 0.4, -ld.x * 0.5) * kick * 0.35
	elif hgt < 0.45 and not quad:
		var side := 1.0 if lp.x > 0.0 else -1.0
		_kflv += Vector2(0.35 if side < 0.0 else 0.12, 0.35 if side > 0.0 else 0.12) * kick * 2.2
		_flv += Vector3(-0.4, tw * 0.5, side * 0.3) * kick * 0.5
	else:
		_flv += Vector3(ld.z, -ld.x * 0.35 + tw * 1.1 + rng.randf_range(-0.25, 0.25), -ld.x) * kick
		# now and then a hand goes to the wound
		if not quad and k > 0.3 and rng.randf() < 0.45:
			_clutch = 1.0
			_clutch_s = 1.0 if lp.x > 0.0 else -1.0
			_clutch_y = hgt
	# the whole body gives ground along the round, and a heavy hit knocks a foot back a step.
	# Autofire stacks into repeated jolts, never a blur: the springs' speed is capped.
	_pushv += ld * (0.35 + 0.75 * k) * w
	if k > 0.55 and not def.get("heavy", false) and not quad:
		_stum = 1.0
		_stum_s = 1.0 if lp.x > 0.0 else -1.0
	_flv = _flv.clamp(Vector3.ONE * -9.0, Vector3.ONE * 9.0)
	_hflv = _hflv.clamp(Vector3.ONE * -13.0, Vector3.ONE * 13.0)
	_kflv = _kflv.clamp(Vector2.ONE * -8.0, Vector2.ONE * 8.0)
	_pushv = _pushv.clamp(Vector3.ONE * -1.6, Vector3.ONE * 1.6)

# Physics moves the body at a fixed tick: draw it between ticks, and ease its turns.
func _smooth_visual(delta: float) -> void:
	if not parts.has("root"):
		return
	var root: Node3D = parts.root
	if lod != 0:
		if _vis_on:
			_vis_on = false
			root.position = Vector3.ZERO
			root.rotation.y = 0.0
			_turn = 0.0
		return
	if not _vis_on:
		_vis_on = true
		_vis_yaw = rotation.y
	var off := Vector3.ZERO
	if _pp != Vector3.INF and is_physics_processing():
		var d := _pp - global_position
		if d.length_squared() < 1.0:
			off = d * (1.0 - Engine.get_physics_interpolation_fraction())
	var prev := _vis_yaw
	_vis_yaw = lerp_angle(_vis_yaw, rotation.y, 1.0 - exp(-16.0 * delta))
	if delta > 0.0:
		_turn = lerpf(_turn, wrapf(_vis_yaw - prev, -PI, PI) / delta, 1.0 - exp(-10.0 * delta))
	var dy := wrapf(_vis_yaw - rotation.y, -PI, PI)
	root.rotation.y = dy
	root.position = off * global_transform.basis + Vector3(0, 0, -_lunge).rotated(Vector3.UP, dy) + Vector3(_push.x, 0.0, _push.z)
	# whatever is clawing at you leans in only so far: never shove a face through the camera
	if parts.has("head") and target != null:
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var hp: Vector3 = (parts.head as Node3D).global_position
			var cp := cam.global_position
			var dd := Vector2(hp.x - cp.x, hp.z - cp.z)
			var lim := 0.62 * maxf(1.0, float(def.scale) * 0.75)
			if dd.length() < lim and absf(hp.y - cp.y) < 1.3 * float(def.scale):
				var away := Vector3(dd.x, 0.0, dd.y) / maxf(dd.length(), 0.001) if dd.length() > 0.01 else global_transform.basis.z
				root.position += (away * (lim - dd.length())) * global_transform.basis

func _animate(delta: float) -> void:
	if parts.is_empty() or _ice != null:
		return
	var dt := minf(delta, 0.1)
	if _seed == 0.0:
		_seed = rng.randf_range(1.0, 60.0)
	_idle_t += dt
	_atk_t += dt
	var hs := Vector2(velocity.x, velocity.z).length()
	_spd = lerpf(_spd, hs, 1.0 - exp(-10.0 * dt))
	flinch_k = lerpf(flinch_k, 0.0, 1.0 - exp(-8.0 * dt))
	var n := 1 + int(dt / 0.017)
	var h := dt / n
	# soft springs: a hit's displaced pose holds for a quarter second before it recovers
	for i in n:
		_flv += (-_fl * 90.0 - _flv * 11.0) * h
		_fl += _flv * h
		_hflv += (-_hfl * 120.0 - _hflv * 12.0) * h
		_hfl += _hflv * h
		_kflv += (-_kfl * 80.0 - _kflv * 10.0) * h
		_kfl += _kflv * h
		_pushv += (-_push * 55.0 - _pushv * 11.0) * h
		_push += _pushv * h
	_push = _push.clamp(Vector3.ONE * -0.22, Vector3.ONE * 0.22)
	_stum = maxf(0.0, _stum - dt * 2.6)
	_clutch = maxf(0.0, _clutch - dt * 1.1)
	_stag = lerpf(_stag, 1.0 if stagger > 0.0 else 0.0, 1.0 - exp(-12.0 * dt))
	# after dark the glints in the sockets burn brighter and flicker (the shared glint material
	# follows the hour), and grow a little, so a crowd still shows its eyes at 10-20 m
	MonsterBodies.update_light()
	_eye_t -= dt
	if _eye_t <= 0.0:
		_eye_t = 2.0 + rng.randf() * 0.5
		var night := GameData.is_night() and revenant.is_empty()
		if night != _eye_night and parts.has("glints") and not def.get("eye_beam", false):
			_eye_night = night
			for e in parts.glints:
				(e as Node3D).scale = Vector3.ONE * (1.35 if night else 1.0)
	if not _poses.is_empty() or not _pose_k.is_empty():
		_pose_ease(dt)
	if parts.get("quad", false):
		_animate_quad(dt)
	else:
		_animate_biped(dt)
		if parts.has("rams") and lod == 0:
			MonsterBodies.aim_rams(parts)
	if parts.has("saw"):
		(parts.saw as Node3D).rotate_object_local(Vector3.UP, dt * 30.0)
	if parts.has("fuse"):
		(parts.fuse as Node3D).scale = Vector3.ONE * (0.7 + absf(sin(_idle_t * 23.0)) * 0.8)
	if parts.has("crown"):
		(parts.crown as Node3D).rotate_y(dt * 1.2)
		(parts.crown as Node3D).position.y = float(parts.get("crown_y", 0.5)) + sin(_idle_t * 0.9) * 0.04

func _animate_quad(dt: float) -> void:
	var body: Node3D = parts.torso
	var head: Node3D = parts.head
	var legs: Array = parts.legs
	var s := float(def.scale)
	var run := clampf(_spd / maxf(1.0, float(def.run)), 0.0, 1.0)
	var mv := clampf(_spd / 0.5, 0.0, 1.0)
	var stride := (0.55 if kind == "boar" else 0.8) * s * lerpf(1.0, 1.9, run)
	anim_t += dt * PI * _spd / maxf(0.2, stride)
	var gallop := smoothstep(0.45, 0.75, run)
	var amp := mv * lerpf(0.42, 0.8, run)
	# trot: diagonal pairs move together. gallop: the fronts reach, then the hinds drive
	var trot := [0.0, PI, PI, 0.0]
	var gal := [0.0, 0.5, PI + 0.3, PI + 0.8]
	var lows: Array = parts.get("legs_lo", [])
	# named poses from the brain (MonsterBodies.pose_quad)
	var qp: MonsterBodies.PoseVars = null
	if not _pose_k.is_empty():
		qp = MonsterBodies.pv
		qp.q_head_x = 0.0
		qp.q_head_y = 0.0
		qp.q_body_x = 0.0
		qp.q_body_y = 0.0
		qp.q_fore = 0.0
		qp.t = _idle_t
		qp.seed = _seed
		qp.mv = mv
		qp.run = run
		for pn: String in _pose_k:
			MonsterBodies.pose_quad(pn, float(_pose_k[pn]), qp)
	for i in legs.size():
		var ph := anim_t + lerpf(float(trot[i]), float(gal[i]), gallop)
		var tgt := sin(ph) * amp - _stag * (0.3 if i < 2 else -0.3)
		if qp != null and i == 0:
			tgt += qp.q_fore
		var lg: Node3D = legs[i]
		lg.rotation.x = lerpf(lg.rotation.x, tgt, 1.0 - exp(-22.0 * dt))
		if i < lows.size():
			# the lower leg folds as the leg comes forward: knee back on a foreleg, hock up behind
			var fold := maxf(0.0, cos(ph)) * amp * (1.2 if i < 2 else 0.9)
			var lo: Node3D = lows[i]
			lo.rotation.x = lerpf(lo.rotation.x, (-fold if i < 2 else fold), 1.0 - exp(-22.0 * dt))
	var base_y := float(parts.get("hips_y", body.position.y))
	var bob := absf(sin(anim_t)) * 0.03 * mv + sin(anim_t) * 0.06 * gallop
	body.position.y = lerpf(body.position.y, base_y + bob - _stag * 0.08 + sin(_idle_t * 1.6 + _seed) * 0.006, 1.0 - exp(-14.0 * dt))
	body.rotation = Vector3(sin(anim_t + 0.6) * 0.09 * gallop + _fl.x * 0.6 + (qp.q_body_x if qp != null else 0.0), _fl.y * 0.5, sin(anim_t) * 0.03 * mv * (1.0 - gallop) + _fl.z * 0.8)
	var hx := -sin(anim_t * (2.0 if gallop < 0.5 else 1.0)) * 0.06 * mv
	if kind == "boar":
		# head down to charge, tossed up through the gore
		hx += (-0.35 if state == "chase" else 0.0) - (0.4 if windup > 0.0 else 0.0) + (0.7 if _atk_t < 0.25 else 0.0)
	else:
		# grazing: the head goes down when nothing is wrong
		var graze := 0.0
		if state == "wander" and mv < 0.2 and brain == null:      # (a brain grazes by pose)
			graze = smoothstep(0.55, 0.8, sin(_idle_t * 0.21 + _seed))
		hx += -1.15 * graze + 0.15 * run
	var hy := sin(_idle_t * 0.5 + _seed) * 0.25 * (1.0 - mv)
	if qp != null:
		hx += qp.q_head_x
		hy += qp.q_head_y
	head.rotation = head.rotation.lerp(Vector3(hx - _fl.x * 0.5, hy, _fl.z * 0.5), 1.0 - exp(-7.0 * dt))

func _animate_biped(dt: float) -> void:
	var ps: Dictionary = parts.get("pose", {})
	var style: String = ps.get("style", "shamble")
	var s := float(def.scale)
	var hips: Node3D = parts.hips
	var torso: Node3D = parts.torso
	var spine: Node3D = parts.spine
	var head: Node3D = parts.head
	var arm_l: Node3D = parts.arm_l
	var arm_r: Node3D = parts.arm_r
	var fore_l: Node3D = parts.fore_l
	var fore_r: Node3D = parts.fore_r
	var leg_l: Node3D = parts.leg_l
	var leg_r: Node3D = parts.leg_r
	var shin_l: Node3D = parts.shin_l
	var shin_r: Node3D = parts.shin_r
	var mm: Dictionary = parts.get("m", {})
	var lth := float(mm.get("th", 0.435))
	var lsn := float(mm.get("sn", 0.415))
	var run := clampf(_spd / maxf(1.0, float(def.run)), 0.0, 1.0)
	# turning on the spot still shuffles the feet round
	var gspd := maxf(_spd, absf(_turn) * 0.28 * s)
	var mv := clampf(gspd / 0.5, 0.0, 1.0)
	var stp := float(ps.get("step", 0.6)) * lerpf(1.0, 1.8, run)
	anim_t += dt * PI * gspd / maxf(0.15, stp * float(mm.get("h", 1.0)) * s)
	var ph := anim_t
	var asleep := state == "dormant"

	# ---- what is it looking at ----
	var hunting := (state == "chase" or state == "guard") and target != null and is_instance_valid(target)
	var tdist := 99.0
	var want := Vector2(sin(_idle_t * 0.37 + _seed) * 0.4 + sin(_idle_t * 0.93 + _seed * 2.0) * 0.12, sin(_idle_t * 0.23 + _seed) * 0.06)
	# a hunter that has lost sight of its quarry looks where it last knew them to be
	var blind := hunting and brain != null and not sees_target and lost_t > 0.6
	if asleep:
		want = Vector2.ZERO
	elif blind:
		if known_pos != Vector3.INF:
			var l3 := (known_pos - global_position) * global_transform.basis
			want = Vector2(clampf(atan2(-l3.x, -l3.z), -1.0, 1.0), 0.0)
	elif hunting:
		var l := (_target_pos(target) + Vector3(0, 1.3, 0) - head.global_position) * global_transform.basis
		tdist = Vector2(l.x, l.z).length()
		want = Vector2(clampf(atan2(-l.x, -l.z), -1.1, 1.1), clampf(atan2(l.y, maxf(0.4, tdist)), -0.6, 0.7))
	elif state == "investigate" and investigate_pos != Vector3.INF:
		var l2 := (investigate_pos - global_position) * global_transform.basis
		want = Vector2(clampf(atan2(-l2.x, -l2.z), -1.0, 1.0), 0.0)
	_look = _look.lerp(want, 1.0 - exp(-(7.0 if hunting else 2.5) * dt))

	# ---- gait: thighs swing, knees fold through the swing, hips drop and roll over the planted leg ----
	var limp: float = ps.get("limp", 0.0)
	var lside: float = ps.get("limp_side", 1.0)
	var phw := ph + limp * 0.5 * sin(ph)
	var sl := sin(phw)
	var cl := cos(phw)
	# the thigh swings exactly far enough for the planted foot to keep pace with the ground
	var amp := asin(clampf(stp / (2.0 * (lth + lsn)), 0.0, 0.72)) * float(ps.get("stride", 1.0)) * mv
	var kamp := float(ps.get("knee", 0.9)) * mv * lerpf(1.0, 1.35, run)
	var th_l := float(ps.get("thigh", 0.0)) + amp * sl
	var th_r := float(ps.get("thigh", 0.0)) - amp * sl
	var kn_l := float(ps.get("shin", -0.06)) - kamp * maxf(0.0, cl)
	var kn_r := float(ps.get("shin", -0.06)) - kamp * maxf(0.0, -cl)
	var hip_y := -float(ps.get("bob", 0.03)) * mv * (1.0 + run) * absf(sl)
	if limp > 0.0:
		# the bad leg barely lifts and the whole body drops onto it
		if lside > 0.0:
			th_r *= 1.0 - limp * 0.55
			kn_r *= 1.0 - limp * 0.7
			hip_y -= limp * 0.05 * mv * maxf(0.0, sl)
		else:
			th_l *= 1.0 - limp * 0.55
			kn_l *= 1.0 - limp * 0.7
			hip_y -= limp * 0.05 * mv * maxf(0.0, -sl)
	var base_y: float = parts.get("hips_y", 0.93)
	var sway := float(ps.get("sway", 0.06)) * mv * lerpf(1.0, 0.5, run)
	var hip_roll := sway * cl + limp * 0.06 * mv * lside * maxf(0.0, lside * sl)
	var twist := amp * 0.35 * sl
	var lean := float(ps.get("lean", 0.05)) + run * float(ps.get("lean_run", 0.15))
	var hunch: float = ps.get("hunch", 0.1)
	var tilt: float = ps.get("tilt", 0.0)
	var head_x := float(ps.get("head_x", 0.0))
	var head_z := float(ps.get("head_z", 0.0)) + sin(_idle_t * 0.45 + _seed) * 0.07
	var jaw_max := float(ps.get("jaw_max", 0.8))
	var jaw := float(ps.get("jaw", 0.2)) * (0.6 + 0.4 * sin(_idle_t * 0.8 + _seed))

	# ---- standing: the weight settles onto one leg, the hips slung out over it and rolled up on that
	# side, the other knee eased, the shoulders tipped against the hips; every few seconds it shifts ----
	_ws_t -= dt
	if _ws_t <= 0.0:
		_ws_t = rng.randf_range(3.0, 7.5)
		_ws_to = ((-1.0 if rng.randf() < 0.5 else 1.0) if _ws_to == 0.0 else -_ws_to)
	_ws = lerpf(_ws, _ws_to, 1.0 - exp(-1.8 * dt))
	var wsw := _ws * float(ps.get("ws", 1.0)) * (1.0 - mv) * (1.0 - 0.7 * _aim) * (0.0 if asleep else 1.0)
	var hip_x := wsw * 0.045 * float(mm.get("g", 1.0))
	var ws_roll := wsw * 0.1
	hip_roll += ws_roll
	tilt -= wsw * 0.09
	head_z += wsw * 0.06
	var free_k := 0.38 * absf(wsw)
	var free_out := 0.07 * absf(wsw)
	if wsw > 0.0:
		kn_l -= free_k
		th_l += free_k * 0.45
	else:
		kn_r -= free_k
		th_r += free_k * 0.45

	# ---- arms: shoulder (x forward, z outward) + elbow ----
	var al: Vector3 = ps.get("arm_l", Vector3(0.08, 0, -0.06))
	var ar: Vector3 = ps.get("arm_r", Vector3(0.08, 0, 0.06))
	var el: float = ps.get("elb_l", 0.25)
	var er: float = ps.get("elb_r", 0.25)
	var swing := amp * 0.9
	var arm_rate := 14.0
	var bend := lean + hunch
	# an arm that just hangs falls plumb, whatever the spine is doing
	var hang := bend * 0.92
	var reach_t := 0.0
	var mode_t := 0.0
	match style:
		"shamble", "brute":
			# dead arms swing loose a beat behind the legs, and come up when there is something to grab
			al.x += hang - swing * 0.6 * sin(ph - 0.7)
			ar.x += hang + swing * 0.6 * sin(ph - 0.7)
			el += 0.12 * sin(ph * 2.0 + 1.0) * mv
			er += 0.12 * sin(ph * 2.0 + 2.2) * mv
			reach_t = 1.0 if (hunting and tdist < 7.0 * s) else 0.0
			if hunting:
				jaw = lerpf(jaw, jaw_max * (0.5 + 0.5 * absf(sin(_idle_t * 3.3 + _seed))), clampf(2.0 - tdist / (3.0 * s), 0.0, 1.0))
		"runner":
			# arms flung back and forth, never quite in time with each other
			al.x += hang * 0.75 - swing * 1.4 * sl
			ar.x += hang * 0.75 + swing * 1.4 * sin(phw + 0.3)
			el += 0.35 * run
			er += 0.3 * run
			reach_t = 1.0 if (hunting and tdist < 3.5) else 0.0
			if hunting:
				jaw = jaw_max * (0.6 + 0.4 * absf(sin(_idle_t * 7.0 + _seed)))
				head_x += 0.1
		"wolf", "vamp":
			al.x += hang * 0.8 - swing * 0.8 * sl
			ar.x += hang * 0.8 + swing * 0.8 * sl
			reach_t = 1.0 if (hunting and tdist < 4.0) else 0.0
			if hunting:
				jaw = jaw_max * (0.45 + 0.25 * sin(_idle_t * 5.0 + _seed))
			mode_t = 1.0 if (style == "wolf" and run > 0.6) else 0.0
		"gaunt":
			mode_t = 1.0
			if hunting:
				jaw = jaw_max * (0.5 + 0.4 * sin(_idle_t * 6.0))
		"gunner", "mech":
			mode_t = 1.0 if hunting else 0.0
			al.x -= swing * 0.3 * sl * (1.0 - _aim)
		"psycho":
			mode_t = 1.0 if hunting else 0.0
			al.x += hang * 0.8 - swing * 0.9 * sl
			ar.x += hang * 0.6 + swing * 0.5 * sl * (1.0 - _aim)
			head_z += sin(_idle_t * 5.3 + _seed) * 0.12 * _aim
		"bomber":
			mode_t = 1.0 if hunting else 0.0
			al.x += hang * 0.8 - swing * 0.6 * sl
			ar.x += hang * 0.8 + swing * 0.6 * sl
			head_z += sin(_idle_t * 6.1 + _seed) * 0.15 * _aim
		"exec":
			# stiff from the cold: the arms barely swing
			al.x += hang - swing * 0.35 * sl
			ar.x += hang + swing * 0.35 * sl
	if not (style in ["gunner", "mech", "gaunt", "exec"]):
		# standing about, the arms settle unevenly: one hangs a touch forward with the elbow soft, the
		# other drifts back and straighter; both sway with the breath, out of step with each other
		var rest_k := (1.0 - mv) * (0.0 if hunting else 1.0) * (0.6 if asleep else 1.0)
		if rest_k > 0.01:
			var asy := sin(_seed * 3.7 + 1.1)
			var br := sin(_idle_t * 1.25 + _seed) * 0.03
			var rk := 0.5 if style == "psycho" else 1.0
			al += Vector3(0.04 + 0.09 * asy + br, 0.12 * asy, -br * 0.6) * rest_k
			ar += Vector3(0.04 - 0.09 * asy - br * 0.8, 0.12 * asy, br * 0.5) * rest_k * rk
			el += (0.16 + 0.2 * asy) * rest_k
			er += (0.16 - 0.2 * asy) * rest_k * rk
	if style == "psycho" or style == "bomber":
		# wired even at rest: knees bouncing, the head ticcing, the weapon kept cocked
		var twitch := (1.0 - mv) * (1.0 - _aim) * (0.0 if asleep else 1.0)
		kn_l -= 0.08 * (0.5 + 0.5 * sin(_idle_t * 8.5 + _seed)) * twitch
		kn_r -= 0.08 * (0.5 + 0.5 * sin(_idle_t * 8.5 + _seed + 0.7)) * twitch
		_tic_t -= dt
		if _tic_t <= 0.0 and twitch > 0.3:
			_tic_t = rng.randf_range(0.5, 2.2)
			_hflv += Vector3(rng.randf_range(-3.0, 3.0), rng.randf_range(-6.0, 6.0), rng.randf_range(-7.0, 7.0))
		if style == "psycho":
			ar.x += 0.55 * twitch
			er += 0.6 * twitch
	_reach = lerpf(_reach, reach_t, 1.0 - exp(-4.0 * dt))
	_aim = lerpf(_aim, mode_t, 1.0 - exp(-7.0 * dt))
	if _reach > 0.01:
		# one hand claws out for the target, the other trails half raised; now and then they trade
		var wob := sin(_idle_t * 2.3 + _seed) * 0.1
		var lead := float(ps.get("lead", 1.0)) * (1.0 if sin(_idle_t * 0.31 + _seed * 3.0) > -0.55 else -1.0)
		var up := bend * 0.85 + _look.y
		var hi_l := Vector3(float(ps.get("reach_l", 1.1)) - 0.15 + up + wob, 0, 0.12)
		var hi_r := Vector3(float(ps.get("reach_r", 1.0)) - 0.15 + up - wob, 0, -0.12)
		var lo_l := Vector3(0.2 + hang - wob - swing * 0.5 * sin(ph - 0.7), 0, -0.1)
		var lo_r := Vector3(0.2 + hang + wob + swing * 0.5 * sin(ph - 0.7), 0, 0.1)
		al = al.lerp(lo_l if lead > 0.0 else hi_l, _reach)
		ar = ar.lerp(hi_r if lead > 0.0 else lo_r, _reach)
		el = lerpf(el, 0.55 if lead > 0.0 else 0.6, _reach)
		er = lerpf(er, 0.6 if lead > 0.0 else 0.55, _reach)
	if _aim > 0.01:
		match style:
			"gunner", "mech":
				# stock into the shoulder, off hand under the barrel, the whole frame tracks the target
				var comp := bend * 0.9 + _look.y
				var aim_l: Vector3 = ps.get("aim_l", al)
				var aim_r: Vector3 = ps.get("aim_r", ar)
				al = al.lerp(aim_l + Vector3(comp, 0, 0), _aim)
				ar = ar.lerp(aim_r + Vector3(comp, 0, 0), _aim)
				el = lerpf(el, float(ps.get("aim_el", el)), _aim)
				er = lerpf(er, float(ps.get("aim_er", er)), _aim)
				if burst_left > 0:
					ar.x += sin(_idle_t * 55.0) * 0.035
					er += sin(_idle_t * 55.0 + 1.0) * 0.03
					arm_rate = 30.0
			"psycho":
				# weapon cocked back over the shoulder, off hand out for balance
				ar = ar.lerp(Vector3(2.25 + bend * 0.5 + sin(_idle_t * 3.1 + _seed) * 0.12, 0, 0.35), _aim)
				er = lerpf(er, 1.3, _aim)
				if ps.get("two", false):
					al = al.lerp(Vector3(2.1 + bend * 0.5 - sin(_idle_t * 3.1 + _seed) * 0.12, 0, -0.35), _aim)
					el = lerpf(el, 1.3, _aim)
				else:
					al = al.lerp(Vector3(0.8 + bend * 0.5, 0, -0.5), _aim)
					el = lerpf(el, 0.9, _aim)
			"bomber":
				# arms opening for a hug, the fuse hand held high where you can see it
				al = al.lerp(Vector3(1.2 + bend * 0.6, 0, -0.5), _aim)
				ar = ar.lerp(Vector3(1.55 + bend * 0.6, 0, 0.45), _aim)
				el = lerpf(el, 0.75, _aim)
				er = lerpf(er, 0.95, _aim)
			"wolf", "gaunt":
				# down on all fours: spine level, hands planting, hind legs folded under and driving
				var gaunt := style == "gaunt"
				var st := maxf(0.25, mv)
				lean = lerpf(lean, 1.15 if gaunt else 1.1, _aim)
				hunch = lerpf(hunch, 0.08, _aim)
				bend = lean + hunch
				var wl := (0.6 if gaunt else 0.1) - 0.45 * st * sl      # upper-arm angle off vertical
				var wr := (0.6 if gaunt else 0.1) + 0.45 * st * sl
				al = al.lerp(Vector3(bend + wl, 0, -0.25 if gaunt else -0.12), _aim)
				ar = ar.lerp(Vector3(bend + wr, 0, 0.25 if gaunt else 0.12), _aim)
				el = lerpf(el, (-wl * 0.9 if gaunt else 0.15) + 0.5 * st * maxf(0.0, -cl), _aim)
				er = lerpf(er, (-wr * 0.9 if gaunt else 0.15) + 0.5 * st * maxf(0.0, cl), _aim)
				th_l = lerpf(th_l, 0.9 + 0.45 * st * sl, _aim)
				th_r = lerpf(th_r, 0.9 - 0.45 * st * sl, _aim)
				kn_l = lerpf(kn_l, (-1.65 if gaunt else -1.15) - 0.35 * st * maxf(0.0, cl), _aim)
				kn_r = lerpf(kn_r, (-1.65 if gaunt else -1.15) - 0.35 * st * maxf(0.0, -cl), _aim)
				hip_y *= 0.5

	# ---- attacks: wind up, strike, follow through ----
	var lunge_t := 0.0
	var swell := 0.0
	var atk_tw := 0.0
	# each new strike picks its form: a swipe from the right, one from the left, or both hands
	# grabbing and the head driving in to bite (walkers only)
	if windup > 0.0 and not _was_wind:
		var nv := 3 if style == "shamble" else 2
		_atk_v = (_atk_v + 1 + rng.randi() % (nv - 1)) % nv
	_was_wind = windup > 0.0
	var sw_s := (1.0 if _atk_v == 0 else -1.0) * float(ps.get("lead", 1.0))
	var grab := _atk_v == 2
	var close := tdist < 1.45 * s
	if windup > 0.0:
		# progress through THIS wind-up, whatever its length (a 1.6 s tell animates over 1.6 s)
		var w := clampf(1.0 - windup / (_wind_len if _wind_len > 0.0 else maxf(0.22, float(def.rate) * 0.32)), 0.0, 1.0)
		var back := sin(minf(1.0, w / 0.65) * PI * 0.5)
		var hi := float(ps.get("atk", 2.3)) + bend * 0.5
		var lead := float(ps.get("lead", 1.0))
		match windup_kind:
			"melee":
				arm_rate = 22.0
				if style == "psycho" and not ps.get("two", false):
					ar = ar.lerp(Vector3(hi + 0.3, 0, 0.3), back)
					er = lerpf(er, 1.5, back)
					al = al.lerp(Vector3(1.2 + bend, 0, 0.1), back)
					atk_tw -= 0.4 * back
				elif style == "wolf" or style == "vamp" or style == "gaunt":
					# one claw cocked high behind the head, the other out low to hook: the trunk winds round
					var hi_c := Vector3(2.25 + bend * 0.5, 0, 0.55)
					var lo_c := Vector3(0.95 + bend, 0, -0.12)
					al = al.lerp(Vector3(hi_c.x, 0, -hi_c.z) if lead < 0.0 else lo_c, back)
					ar = ar.lerp(hi_c if lead > 0.0 else Vector3(lo_c.x, 0, -lo_c.z), back)
					el = lerpf(el, 1.45 if lead < 0.0 else 0.6, back)
					er = lerpf(er, 1.45 if lead > 0.0 else 0.6, back)
					atk_tw -= lead * 0.45 * back
					lead = signf(lead)
					sw_s = lead
				elif grab:
					# both hands come up and open to take hold, the head drawn back to bite
					al = al.lerp(Vector3(1.55 + bend * 0.7, 0, -0.34), back)
					ar = ar.lerp(Vector3(1.6 + bend * 0.7, 0, 0.3), back)
					el = lerpf(el, 0.6, back)
					er = lerpf(er, 0.7, back)
					head_x += 0.15 * back
				else:
					# the striking claw cocked high and back, the other hand out low to hook and hold;
					# the trunk winds away from the blow
					var cock := Vector3(hi - 0.1, 0, 0.58 * sw_s)
					var hook := Vector3(0.95 + bend * 0.7, 0, 0.08 * sw_s)
					al = al.lerp(cock if sw_s < 0.0 else hook, back)
					ar = ar.lerp(cock if sw_s > 0.0 else hook, back)
					el = lerpf(el, 1.55 if sw_s < 0.0 else 0.5, back)
					er = lerpf(er, 1.55 if sw_s > 0.0 else 0.5, back)
					atk_tw -= sw_s * 0.5 * back
				# loading up: hips sink over bent knees, the weight rocks back onto the striking side's
				# leg, the other foot light in front; at point blank it draws back to make room
				var fl_s := -sw_s
				if fl_s > 0.0:
					th_r += 0.2 * back
					th_l -= 0.16 * back
				else:
					th_l += 0.2 * back
					th_r -= 0.16 * back
				kn_l -= 0.38 * back
				kn_r -= 0.38 * back
				hip_y -= 0.07 * back
				lean -= 0.16 * back
				head_x += 0.25 * back
				jaw = lerpf(jaw, jaw_max, back)
				if close:
					lunge_t = -0.22 * s * back
			"scream":
				# chest thrown out, shoulders hiked, arms flung back and down, the head driven forward
				lean -= 0.12
				hunch -= 0.4
				al = Vector3(-0.35 + hang * 0.4, 0, -0.32)
				ar = Vector3(-0.35 + hang * 0.4, 0, 0.32)
				el = 0.75
				er = 0.7
				head_x += 0.5
				jaw = jaw_max + sin(_idle_t * 40.0) * 0.06
			"slam":
				# down into a deep crouch gathering itself, then rearing up tall, both fists raised
				# high together over its head before they come down
				var crouch := sin(minf(1.0, w / 0.45) * PI * 0.5) * (1.0 - smoothstep(0.45, 0.85, w))
				var rise := smoothstep(0.45, 0.9, w)
				th_l += 0.55 * crouch
				th_r += 0.55 * crouch
				kn_l -= 1.0 * crouch
				kn_r -= 1.0 * crouch
				hip_y -= 0.08 * crouch
				hip_y += 0.07 * rise
				lean += 0.3 * crouch - 0.38 * rise
				al = al.lerp(Vector3(0.15 + bend * 0.5, 0, -0.4), crouch).lerp(Vector3(3.0 + bend * 0.4, 0, -0.1), rise)
				ar = ar.lerp(Vector3(0.15 + bend * 0.5, 0, 0.4), crouch).lerp(Vector3(3.0 + bend * 0.4, 0, 0.1), rise)
				el = lerpf(lerpf(el, 0.7, crouch), 0.35, rise)
				er = lerpf(lerpf(er, 0.7, crouch), 0.35, rise)
				head_x += 0.35 * rise
				jaw = lerpf(jaw, jaw_max, rise)
			"throw":
				ar = Vector3(lerpf(2.9, 1.0, w * w) + bend * 0.5, 0, 0.3)
				er = lerpf(1.2, 0.2, w * w)
				lean -= 0.2 * (1.0 - w)
			"beam":
				lean -= 0.12
				hunch -= 0.1
				al = al.lerp(Vector3(0.3, 0, -0.6), back)
				ar = ar.lerp(Vector3(0.3, 0, 0.6), back)
				el = 0.4
				er = 0.4
				head_x += 0.1
			"summon":
				lean -= 0.2
				al = al.lerp(Vector3(2.7, 0, -0.4), back)
				ar = ar.lerp(Vector3(2.7, 0, 0.4), back)
				el = 0.3
				er = 0.3
				head_x += 0.3
			"boom":
				al = Vector3(2.6, 0, -0.6)
				ar = Vector3(2.6, 0, 0.6)
				el = 0.2
				er = 0.2
				lean -= 0.2
				head_x += 0.4
			"stomp":
				th_r = lerpf(1.3, 0.2, w * w)
				kn_r = lerpf(-1.5, -0.1, w * w)
				lean -= 0.1
			"rockets":
				lean += 0.25
				th_l += 0.22
				th_r += 0.22
				kn_l -= 0.45
				kn_r -= 0.45
			"pop":
				# it hugs its swelling gut, rocks back and lets go
				lean -= 0.25 * back
				al = al.lerp(Vector3(0.7 + hang, 0, 0.28), back)
				ar = ar.lerp(Vector3(0.7 + hang, 0, -0.28), back)
				el = lerpf(el, 1.35, back)
				er = lerpf(er, 1.3, back)
				head_x += 0.4
				jaw = jaw_max
				swell = w
	if _atk_t < 0.42:
		var f := 1.0 - _atk_t / 0.42
		var fe := f * f * (3.0 - 2.0 * f)
		match _atk_kind:
			"melee":
				arm_rate = 32.0
				var ld2 := float(ps.get("lead", 1.0))
				if style == "wolf" or style == "vamp" or style == "gaunt":
					# the cocked claw rakes down and across, the other rips back out
					var rake := Vector3(1.05 + bend, 0, -0.55)
					var rip := Vector3(0.55 + bend, 0, 0.35)
					al = al.lerp(Vector3(rake.x, 0, -rake.z) if ld2 < 0.0 else Vector3(rip.x, 0, -rip.z), fe)
					ar = ar.lerp(rake if ld2 > 0.0 else rip, fe)
					el = lerpf(el, 0.35, fe)
					er = lerpf(er, 0.35, fe)
					twist += ld2 * 0.45 * fe
				elif style == "psycho" and not ps.get("two", false):
					ar = ar.lerp(Vector3(0.5 + bend, 0, -0.3), fe)
					er = lerpf(er, 0.2, fe)
					atk_tw += 0.5 * fe
				elif grab:
					# the hands clamp in on what they caught and the head drives in to bite
					al = al.lerp(Vector3(1.2 + bend * 0.8, 0, 0.24), fe)
					ar = ar.lerp(Vector3(1.15 + bend * 0.8, 0, -0.22), fe)
					el = lerpf(el, 1.2, fe)
					er = lerpf(er, 1.1, fe)
					head_x -= 0.3 * fe
					jaw = lerpf(jaw, 0.05, fe)
				else:
					# the claw rakes down and across the body; the other hand rips back the way it came
					var rake := Vector3(0.85 + bend * 0.85, 0, -0.42 * sw_s)
					var rip := Vector3(0.35 + bend * 0.6, 0, -0.25 * sw_s)
					al = al.lerp(rake if sw_s < 0.0 else rip, fe)
					ar = ar.lerp(rake if sw_s > 0.0 else rip, fe)
					el = lerpf(el, 0.35 if sw_s < 0.0 else 1.0, fe)
					er = lerpf(er, 0.35 if sw_s > 0.0 else 1.0, fe)
					atk_tw += sw_s * 0.55 * fe
					jaw = lerpf(jaw, jaw_max * 0.6, fe)
				# the front foot steps in under the blow and the rear leg drives, hips first
				if style != "wolf" and style != "vamp" and style != "gaunt":
					if sw_s > 0.0:
						th_l += 0.4 * fe
						th_r -= 0.3 * fe
						kn_l -= 0.18 * fe
					else:
						th_r += 0.4 * fe
						th_l -= 0.3 * fe
						kn_r -= 0.18 * fe
				lean += 0.42 * fe
				head_x -= 0.2 * fe
				lunge_t = sin(f * PI) * (0.36 if close else 0.28) * s
			"slam":
				arm_rate = 32.0
				al = al.lerp(Vector3(0.6 + bend, 0, -0.1), fe)
				ar = ar.lerp(Vector3(0.6 + bend, 0, 0.1), fe)
				lean += 0.7 * fe
				th_l += 0.35 * fe
				th_r += 0.35 * fe
				kn_l -= 0.7 * fe
				kn_r -= 0.7 * fe
			"throw":
				ar = ar.lerp(Vector3(0.7 + bend, 0, -0.2), fe)
				lean += 0.3 * fe
			"stomp":
				th_l += 0.2 * fe
				th_r += 0.2 * fe
				kn_l -= 0.4 * fe
				kn_r -= 0.4 * fe
	_lunge = lerpf(_lunge, lunge_t, 1.0 - exp(-25.0 * dt))

	# ---- named poses asked for by the brain (the library is MonsterBodies.pose_biped) ----
	var head_y := 0.0
	var p_ground := 0.0
	var p_ground_y := 0.0
	var wp := windup > 0.0 and _wind_pose != ""
	if wp or not _pose_k.is_empty():
		var P := MonsterBodies.pv
		P.lean = lean
		P.hunch = hunch
		P.tilt = tilt
		P.twist = twist
		P.hip_roll = hip_roll
		P.hip_y = hip_y
		P.head_x = head_x
		P.head_y = 0.0
		P.head_z = head_z
		P.jaw = jaw
		P.th_l = th_l
		P.th_r = th_r
		P.kn_l = kn_l
		P.kn_r = kn_r
		P.al = al
		P.ar = ar
		P.el = el
		P.er = er
		P.look = 1.0
		P.ground = 0.0
		P.ground_y = 0.0
		P.arm_rate = arm_rate
		P.t = _idle_t
		P.sl = sl
		P.cl = cl
		P.mv = mv
		P.run = run
		P.bend = bend
		P.hang = hang
		P.jaw_max = jaw_max
		P.seed = _seed
		for pn: String in _pose_k:
			MonsterBodies.pose_biped(pn, float(_pose_k[pn]), P)
		if wp:
			var wk := clampf(1.0 - windup / maxf(0.05, _wind_len), 0.0, 1.0)
			MonsterBodies.pose_biped(_wind_pose, sin(minf(1.0, wk / 0.6) * PI * 0.5), P)
		lean = P.lean
		hunch = P.hunch
		tilt = P.tilt
		twist = P.twist
		hip_roll = P.hip_roll
		hip_y = P.hip_y
		head_x = P.head_x
		head_y = P.head_y
		head_z = P.head_z
		jaw = P.jaw
		th_l = P.th_l
		th_r = P.th_r
		kn_l = P.kn_l
		kn_r = P.kn_r
		al = P.al
		ar = P.ar
		el = P.el
		er = P.er
		arm_rate = P.arm_rate
		p_ground = P.ground
		p_ground_y = P.ground_y
		if P.look < 1.0:
			_look *= P.look

	# ---- reactions ----
	if _stag > 0.01:
		# knocked back off balance: one foot stumbles behind, knees give, arms thrown out to catch itself
		lean -= (0.28 + 0.07 * sin(_idle_t * 11.0)) * _stag
		th_l -= 0.32 * _stag
		th_r += 0.12 * _stag
		kn_l -= 0.45 * _stag
		kn_r -= 0.3 * _stag
		hip_y -= 0.05 * _stag
		al = al.lerp(Vector3(0.35 + hang * 0.5, 0, -0.62), _stag * 0.8)
		ar = ar.lerp(Vector3(0.55 + hang * 0.5, 0, 0.5), _stag * 0.8)
		el = lerpf(el, 0.7, _stag * 0.8)
		er = lerpf(er, 0.5, _stag * 0.8)
		head_x += 0.25 * _stag
		head_z += 0.2 * _stag
	if _stum > 0.01:
		# a heavy hit: one foot steps back to catch the weight, the body rocks back over it
		var st := sin(minf(1.0, (1.0 - _stum) * 1.6) * PI) * _stum
		if _stum_s > 0.0:
			th_r -= 0.42 * st
			kn_r -= 0.4 * st
		else:
			th_l -= 0.42 * st
			kn_l -= 0.4 * st
		lean -= 0.2 * _stum
		head_x += 0.15 * _stum
	if _clutch > 0.01:
		# a hand clamps over the wound: across the body to the chest, or down to the gut
		var ck := smoothstep(0.0, 0.35, _clutch)
		var hi_c := clampf((_clutch_y - 0.45) / 0.37, 0.0, 1.0)
		var cl_arm := Vector3(lerpf(0.55, 1.05, hi_c) + hang * 0.5, 0, -_clutch_s * 0.3)
		var cl_el := lerpf(1.35, 1.85, hi_c)
		if _clutch_s > 0.0:
			al = al.lerp(Vector3(cl_arm.x, 0, 0.3), ck)
			el = lerpf(el, cl_el, ck)
		else:
			ar = ar.lerp(Vector3(cl_arm.x, 0, -0.3), ck)
			er = lerpf(er, cl_el, ck)
		hunch += 0.12 * ck
	# a leg shot buckles that knee and drops the hip over it
	if absf(_kfl.x) + absf(_kfl.y) > 0.001:
		kn_l -= maxf(0.0, _kfl.x) * 1.4
		kn_r -= maxf(0.0, _kfl.y) * 1.4
		th_l += maxf(0.0, _kfl.x) * 0.5
		th_r += maxf(0.0, _kfl.y) * 0.5
		hip_roll += (_kfl.y - _kfl.x) * 0.35
		lean += (absf(_kfl.x) + absf(_kfl.y)) * 0.4
	var airborne := is_physics_processing() and not is_on_floor() and absf(velocity.y) > 1.5
	_air = lerpf(_air, 1.0 if airborne else 0.0, 1.0 - exp(-10.0 * dt))
	if _air > 0.01:
		# a pounce: arms out ahead, legs trailing
		th_l = lerpf(th_l, 0.9, _air)
		th_r = lerpf(th_r, -0.5, _air)
		kn_l = lerpf(kn_l, -1.4, _air)
		kn_r = lerpf(kn_r, -1.0, _air)
		al = al.lerp(Vector3(2.0 + bend, 0, -0.4), _air)
		ar = ar.lerp(Vector3(2.2 + bend, 0, 0.4), _air)
		el = lerpf(el, 0.5, _air)
		er = lerpf(er, 0.5, _air)
		lean += 0.3 * _air
	if asleep:
		# standing dead on its feet, or a machine powered down
		head_x -= 0.35
		hunch += 0.12
		if def.get("mech", false):
			lean = 0.28
			al = Vector3(0.05, 0, 0.05)
			ar = Vector3(0.05, 0, -0.02)
			el = 0.15
			er = 0.1

	# ---- apply: everything eases, nothing snaps ----
	var k := 1.0 - exp(-14.0 * dt)
	var ka := 1.0 - exp(-arm_rate * dt)
	var kl := 1.0 - exp(-24.0 * dt)
	# hips ride on whichever leg reaches further down, so feet neither float nor sink: the roll of the
	# pelvis lifts one hip joint and drops the other, and a digitigrade foot sits off the shin's axis
	var fy := float(mm.get("fy", lsn))
	var fz := float(mm.get("fz", 0.0))
	var gr := 0.095 * float(mm.get("g", 1.0)) * sin(hip_roll)
	var stand := maxf(lth * cos(th_l) + fy * cos(th_l + kn_l) + fz * sin(th_l + kn_l) + gr, lth * cos(th_r) + fy * cos(th_r + kn_r) + fz * sin(th_r + kn_r) - gr) + 0.12
	stand = lerpf(stand, base_y, _air)
	stand = lerpf(stand, p_ground_y, p_ground)
	hips.position.y = lerpf(hips.position.y, stand + hip_y * 0.5 + sin(_idle_t * 1.3 + _seed) * 0.004, 1.0 - exp(-16.0 * dt))
	hips.position.x = lerpf(hips.position.x, hip_x, k)
	hips.rotation = hips.rotation.lerp(Vector3(0, -twist, hip_roll), k)
	# the standing leg stays plumb under the shifted, rolled pelvis
	var legz := -ws_roll - asin(clampf(hip_x / (lth + lsn), -0.3, 0.3))
	_tr = _tr.lerp(Vector3(-lean, twist * 0.5 + _look.x * 0.2 + atk_tw * 0.35, -hip_roll * 0.8), k)
	_sr = _sr.lerp(Vector3(-hunch + sin(_idle_t * 1.3 + _seed) * 0.02, twist * 1.3 + _look.x * 0.25 + atk_tw * 0.75, tilt), k)
	torso.rotation = _tr + Vector3(_fl.x * 0.6, _fl.y * 0.4, _fl.z * 0.6)
	spine.rotation = _sr + Vector3(_fl.x * 0.5, _fl.y * 0.6, _fl.z * 0.4)
	var face := (lean + hunch) * (0.9 if hunting else 0.6)
	_hr = _hr.lerp(Vector3(head_x + face + _look.y - _fl.x * 0.7, _look.x * 0.6 + head_y, head_z - _fl.z * 0.6), k)
	head.rotation = _hr + _hfl
	arm_l.rotation = arm_l.rotation.lerp(al, ka)
	arm_r.rotation = arm_r.rotation.lerp(ar, ka)
	fore_l.rotation.x = lerpf(fore_l.rotation.x, el, ka)
	fore_r.rotation.x = lerpf(fore_r.rotation.x, er, ka)
	var splay: float = ps.get("splay", 0.0)
	# the free leg's foot rests a little out to the side
	var fo_l := -free_out if wsw > 0.0 else 0.0
	var fo_r := free_out if wsw < 0.0 else 0.0
	leg_l.rotation = Vector3(lerpf(leg_l.rotation.x, th_l, kl), 0, -splay + legz + fo_l)
	leg_r.rotation = Vector3(lerpf(leg_r.rotation.x, th_r, kl), 0, splay + legz + fo_r)
	shin_l.rotation.x = lerpf(shin_l.rotation.x, kn_l, kl)
	shin_r.rotation.x = lerpf(shin_r.rotation.x, kn_r, kl)
	if parts.has("jaw"):
		var jw: Node3D = parts.jaw
		jw.rotation.x = lerpf(jw.rotation.x, -jaw, 1.0 - exp(-18.0 * dt))
	if parts.has("tail"):
		var tl: Node3D = parts.tail
		tl.rotation = Vector3(-0.5 * _aim, sin(_idle_t * 1.1 + ph * 0.5) * 0.35, 0)
	if parts.has("hackles"):
		# the mane bristles up when it has something to hunt
		var hk: Node3D = parts.hackles
		var br := 1.0 if hunting else 0.0
		var kb := 1.0 - exp(-5.0 * dt)
		hk.scale = hk.scale.lerp(Vector3(1.0 + 0.15 * br, 1.0 + 0.5 * br, 1.0 + 0.2 * br), kb)
		hk.rotation.x = lerpf(hk.rotation.x, -0.22 * br, kb)
	if def.get("bloater", false):
		spine.scale = Vector3.ONE * lerpf(spine.scale.x, 1.0 + 0.2 * swell, k)
