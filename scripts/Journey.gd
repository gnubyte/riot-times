class_name Journey
extends RefCounted
# The spine of the game loop: what to do next, and the roads through the wasteland.
#
#   DAY ONE   a short guided chain every new survivor walks the moment they leave the bunkhouse
#             (arm up, read the board, meet the trader, first scavenging run, home, cook).
#   THE ROADS four long chains that all run at once and outlive every survivor (they are saved with
#             the world): THE HUNT (bosses), THE SALVAGE (scavenge and explore), THE CURE (the
#             story) and HAVEN (home and survival). Every step names a place, pays out the moment
#             it is done and announces the next one.
#
# One road is pinned: the HUD shows its current step, the compass and a beacon point at it.
# Everything is driven by plain events: GameData.progress("stat") anywhere in the game calls
# Journey.event("stat"), and a step is just {stat, goal}.
#
# State: GameData.world["journey"] = {"tracks": {id: {"step", "prog", "done"}}, "pin": id}
#        GameData.stats["dayone"]  = {"step", "prog", "done", "kind"}   (per survivor)

const ROADS := ["hunt", "salvage", "cure", "haven"]
const ZONE_NAMES := {"haven": "HAVEN", "wild": "THE WASTES", "forest": "PINEWOOD", "downtown": "DOWNTOWN", "mall": "GALLERIA UNDER",
	"sublevel": "SERVICE LEVEL", "raider": "SCRAPJAW TERRITORY", "military": "CAMP HALBERD", "lab": "BLACK SITE"}
const DOWNTOWN_POIS := ["plaza", "meridian", "garage", "lucerne", "mercy", "precinct", "kriot", "church", "cannery", "freeway"]

const META := {
	"dayone": {"name": "DAY ONE", "tag": "Get your feet under you.", "color": Color(0.95, 0.85, 0.5)},
	"hunt": {"name": "THE HUNT", "tag": "Make the wasteland afraid of you.", "color": Color(0.95, 0.38, 0.28)},
	"salvage": {"name": "THE SALVAGE", "tag": "Everything out there is yours if you can carry it home.", "color": Color(0.95, 0.72, 0.3)},
	"cure": {"name": "THE CURE", "tag": "Someone made this. Someone can unmake it.", "color": Color(0.55, 0.9, 1.0)},
	"haven": {"name": "HAVEN", "tag": "Walls, a hot meal, and a reason to come back.", "color": Color(0.6, 1.0, 0.62)},
}

# step: text (what the HUD says), stat + goal (the event that counts), at (a place id for the marker:
# a POI id, a Haven station kind, "grave", a named spot ("dock", "lakeshore"), a moving target
# ("@undead", "@container", "@night": see World._nearest_target) or "" for nowhere), hint (and an
# optional hint_near, shown instead once the survivor is within 25 m of the place, or hint_day,
# shown instead while the sun is up), rewards.
# XP is paid on the spot. Shards and gear earned outside the walls are OWED: Haven pays them out the
# moment the survivor walks back in, which is what pulls every outing home again.
# Rewards: an item id, or a token GameData.grant_reward rolls ("@weapon", "@weapon_rare", "@weapon_epic",
# "@armor", "@melee", and the early roads' step-ups "@weapon_up", "@armor_up", "@pack_up", "@melee_up":
# Uncommon or better and always better than what the survivor is holding).
# A counted step also pays a little XP at each third of its goal (see _milestone).
const DAYONE_FIRST := [
	{"text": "Arm up at the Haven stash", "stat": "use_stash", "goal": 1, "at": "stash", "hint": "Take what is in it. The stash is shared by every survivor you will ever play.", "xp": 40, "shards": 10},
	{"text": "Read the bounty board", "stat": "use_board", "goal": 1, "at": "board", "hint": "Bounties pay shards and gear. Three are always open.", "xp": 40, "shards": 10},
	{"text": "Meet Mags, the trader", "stat": "use_trader", "goal": 1, "at": "trader", "hint": "Shards buy ammo, meds and guns. Sell what you can't carry.", "xp": 40, "shards": 15},
	{"text": "Search the Last Chance Gas mini-mart", "stat": "loot_gas", "goal": 3, "at": "gas", "hint": "Take the buggy at the east gate and follow the road. Open three containers inside.", "hint_near": "Search the shelves and the counter. Three containers.", "xp": 120, "shards": 30},
	{"text": "Get your haul home to Haven", "stat": "zone_haven", "goal": 1, "at": "haven", "hint": "Nothing is yours until it is behind the walls. Drive through the gate.", "xp": 80, "shards": 20, "reward": "raw_meat", "fallback": true},
	{"text": "Cook a hot meal at the stove", "stat": "cook", "goal": 1, "at": "stove", "hint": "Cook what you brought back. Cooked food heals more and never poisons you.", "xp": 100, "shards": 40, "reward": "@weapon"},
]
# The grave run must never feed the next survivor to whatever killed the last one: when the chain
# reaches it at dusk or in the dark, "sleep till morning" comes first (needs_sleep, see
# _maybe_sleep_first); its hint says where the body is and how dangerous that ground is; and Mags
# will haul the pack home instead (fetch_grave), for the shards on the body.
const DAYONE_AGAIN := [
	{"text": "Arm up at the Haven stash", "stat": "use_stash", "goal": 1, "at": "stash", "hint": "What the last one banked is still here. Take the meat for the stove.", "xp": 40, "shards": 10, "reward": "raw_meat"},
	{"text": "Sleep till morning in your bunk", "stat": "sleep_night", "goal": 1, "at": "bed", "hint": "Your body is out there in the dark with whatever killed you. The bunk heals you and skips to daylight.", "xp": 40, "shards": 0, "needs_sleep": true},
	{"text": "Take back what you died with", "stat": "grave_looted", "goal": 1, "at": "grave", "hint": "Your last body still has your gear. It may not be lying still.", "xp": 200, "shards": 40, "needs_grave": true},
	{"text": "Cook a hot meal at the stove", "stat": "cook", "goal": 1, "at": "stove", "hint": "Then pick a road in the Journal.", "xp": 60, "shards": 20},
]

const STEPS := {
	"hunt": [
		{"text": "Put down 15 of the dead", "stat": "kill_undead", "goal": 15, "at": "@undead", "hint": "The marker follows the nearest of them. Headshots pay more.", "xp": 250, "shards": 50, "reward": "@armor_up"},
		{"text": "Track down Old Split-Tusk", "stat": "kill_beast", "goal": 1, "at": "beast", "hint": "A boar the size of a buggy dens past Last Chance Gas. The marker follows it. It charges in a straight line: step aside, then shoot.", "xp": 350, "shards": 70, "reward": "@melee_up"},
		{"text": "Take 3 trophies in Pinewood and sell them to Mags", "stat": "sell_trophy", "goal": 3, "at": "pinewood", "at_carry": "trader", "hint": "Deer and boar by day: every kill leaves a trophy. A wolf pelt pays double, if you dare the dark.", "hint_carry": "You have the trophies. Mags pays for them.", "xp": 300, "shards": 60, "reward": "@weapon"},
		{"text": "Clear the streets: kill 12 downtown", "stat": "kill_in_downtown", "goal": 12, "at": "plaza", "hint": "The plaza draws them. Fight from the cars and the doorways.", "xp": 400, "shards": 90, "reward": "@weapon"},
		{"text": "Kill 6 Scrapjaws at Scrapjaw Yard", "stat": "kill_scrapjaw", "goal": 6, "at": "scrapjaw", "hint": "Only the ones holding the yard count. They shoot back: pick at the sentries from the wrecks outside the fence.", "xp": 500, "shards": 120, "reward": "@armor"},
		{"text": "Take King Gnasher's crown", "stat": "kill_gnasher", "goal": 1, "at": "scrapjaw", "hint": "He holds the throne at the back of Scrapjaw Yard.", "xp": 900, "shards": 250, "reward": "@weapon_rare"},
		{"text": "Bring down the Goliath", "stat": "kill_goliath", "goal": 1, "at": "mall", "hint": "It sleeps in the Galleria atrium, under the plaza.", "xp": 1000, "shards": 260, "reward": "@weapon_epic"},
		{"text": "Kill 5 things that hunt at night", "stat": "kill_night", "goal": 5, "at": "@night", "hint": "Werewolves in Pinewood, vampires downtown. Silver and fire.", "hint_day": "Wait for dark. Werewolves walk Pinewood at night, vampires hunt downtown.", "xp": 800, "shards": 200, "reward": "@armor"},
		{"text": "Scrap the Grey Sentinel", "stat": "kill_mech", "goal": 1, "at": "halberd", "hint": "It stands dormant in Camp Halberd's motor pool until something gets close.", "xp": 1500, "shards": 400, "reward": "@weapon_epic"},
	],
	"salvage": [
		{"text": "Crack open 10 containers", "stat": "loot", "goal": 10, "at": "@container", "hint": "The marker leads to one unopened, on ground you have not covered. Beams show what is worth it.", "xp": 200, "shards": 60, "reward": "@weapon_up"},
		{"text": "Bank 5 finds in the Haven stash", "stat": "stash_put", "goal": 5, "at": "stash", "hint": "What is in the stash survives you. What is in your pack does not.", "xp": 150, "shards": 40, "reward": "@pack_up"},
		{"text": "Find 4 downtown landmarks", "stat": "discover_downtown", "goal": 4, "at": "plaza", "hint": "The hotel, the hospital, the precinct, the church, the tower...", "xp": 350, "shards": 80, "reward": "@armor"},
		{"text": "Upgrade a piece of gear at the workbench", "stat": "upgrade", "goal": 1, "at": "workbench", "hint": "Dismantle junk for scrap, then push your best gun up a level.", "xp": 300, "shards": 80},
		{"text": "Loot 8 containers in the Galleria", "stat": "loot_mall", "goal": 8, "at": "mall", "hint": "The dead mall under the plaza. Stairs down from the square.", "xp": 600, "shards": 120, "reward": "@weapon"},
		{"text": "Sell 10 pieces of salvage to Mags", "stat": "sell", "goal": 10, "at": "trader", "hint": "Haul it home and turn it into shards. Valuables are worth the weight.", "xp": 300, "shards": 100},
		{"text": "Raid Camp Halberd: crack 6 containers", "stat": "loot_military", "goal": 6, "at": "halberd", "hint": "The best guns in the valley are behind that fence.", "xp": 900, "shards": 220, "reward": "@weapon_rare"},
		{"text": "Find the way down to the Black Site", "stat": "discover_blacksite", "goal": 1, "at": "blacksite", "hint": "Under Camp Halberd. Bring light, and be quiet.", "xp": 1200, "shards": 300, "reward": "@weapon_epic"},
	],
	"cure": [
		{"text": "Find the Hunter's Journal in the Pinewood cabins", "stat": "note_wolf", "goal": 1, "at": "cabins", "hint": "Somebody out there stopped a man from changing.", "xp": 250, "shards": 50, "reward": "antiviral"},
		{"text": "Gather 3 silverleaf on the Silver Lake shore", "stat": "silverleaf", "goal": 3, "at": "lakeshore", "hint": "It glows pale at dusk along the water's edge.", "xp": 350, "shards": 60},
		{"text": "Brew a silverleaf tincture", "stat": "cook_silverleaf_tincture", "goal": 1, "at": "stove", "hint": "Two silverleaf and clean water, at the stove or any fire.", "xp": 400, "shards": 80, "reward": "silverleaf_tincture"},
		{"text": "Search Mercy General for where it started", "stat": "discover_mercy", "goal": 1, "at": "mercy", "hint": "The hospital downtown took the first cases.", "xp": 450, "shards": 100, "reward": "@armor"},
		{"text": "Break into the Cryo Vault", "stat": "discover_cryo", "goal": 1, "at": "cryo", "hint": "The people who paid for all this are still on ice.", "xp": 900, "shards": 220, "reward": "@weapon_rare"},
		{"text": "End the Chairman", "stat": "kill_chairman", "goal": 1, "at": "cryo", "hint": "Fire. Lots of it.", "xp": 2000, "shards": 500, "reward": "@weapon_epic"},
		{"text": "Recover the G-9 file from the Black Site", "stat": "note_g9", "goal": 1, "at": "blacksite", "hint": "Whatever they kept under Camp Halberd, they wrote it down.", "xp": 2500, "shards": 600, "reward": "@weapon_epic"},
	],
	"haven": [
		{"text": "Cook 3 meals", "stat": "cook", "goal": 3, "at": "stove", "hint": "Hunt deer or boar in Pinewood for meat, or boil dirty water clean.", "xp": 150, "shards": 40, "reward": "campfire_kit"},
		{"text": "Sleep through a night in your bunk", "stat": "sleep_night", "goal": 1, "at": "bed", "hint": "After dark, the bunk heals you, saves and skips to morning.", "xp": 150, "shards": 40, "reward": "medkit"},
		{"text": "Catch 3 fish off the Silver Lake dock", "stat": "fish", "goal": 3, "at": "dock", "hint": "There is a rod on the dock. Free food that never runs out.", "xp": 250, "shards": 60, "reward": "stew"},
		{"text": "Spend 150 shards with Mags", "stat": "spend", "goal": 150, "at": "trader", "hint": "Ammo, meds, a better gun. Shards do nothing in your pocket.", "xp": 200, "shards": 0, "reward": "@armor"},
		{"text": "Upgrade your gear twice at the workbench", "stat": "upgrade", "goal": 2, "at": "workbench", "hint": "Scrap comes from dismantling what you don't need.", "xp": 350, "shards": 90},
		{"text": "Hold the walls through a siege", "stat": "siege_survived", "goal": 1, "at": "haven", "hint": "Every third night the horde comes for Haven at 22:00. Do not sleep through it.", "xp": 1000, "shards": 300, "reward": "@weapon_rare"},
		{"text": "Reach level 10", "stat": "level", "goal": 10, "at": "", "hint": "Everything pays XP. Spend the points in the Skills tab.", "xp": 500, "shards": 250, "reward": "@armor", "set": true},
	],
}

# ---------- state ----------
static func _world_state() -> Dictionary:
	var j: Dictionary = GameData.world.get("journey", {})
	if not j.has("tracks"):
		j = {"tracks": {}, "pin": ""}
		GameData.world["journey"] = j
	for tid in ROADS:
		if not (j.tracks as Dictionary).has(tid):
			j.tracks[tid] = {"step": 0, "prog": 0, "done": false}
	return j

static func _dayone_state() -> Dictionary:
	var d: Dictionary = GameData.stats.get("dayone", {})
	if not d.has("step"):
		var again: bool = not (GameData.world.get("memorial", []) as Array).is_empty()
		d = {"step": 0, "prog": 0, "done": false, "kind": "again" if again else "first"}
		# whether the grave run is in this survivor's chain is settled here, once: the list of
		# steps must not change shape under the step counter when the grave is later emptied
		if again:
			d["grave_step"] = not (GameData.world.get("graves", []) as Array).is_empty()
		# a survivor from a save older than the Journey has long since found their feet:
		# no tutorial chain for a veteran, straight to the roads
		if GameData.level >= 5 or GameData.playtime > 1500.0:
			d["done"] = true
		GameData.stats["dayone"] = d
	return d

static func state(tid: String) -> Dictionary:
	if tid == "dayone":
		return _dayone_state()
	return _world_state().tracks.get(tid, {"step": 0, "prog": 0, "done": true})

static func steps(tid: String) -> Array:
	if tid == "dayone":
		var d := _dayone_state()
		if String(d.get("kind", "first")) == "first":
			return DAYONE_FIRST
		var out := []
		var has_grave: bool = not (GameData.world.get("graves", []) as Array).is_empty()
		var grave_on: bool = d.get("grave_step", has_grave)
		for s: Dictionary in DAYONE_AGAIN:
			if s.get("needs_grave", false) and not grave_on:
				continue
			if s.get("needs_sleep", false) and not (grave_on and d.get("sleep_step", false)):
				continue
			out.append(s)
		return out
	return STEPS.get(tid, [])

# The step a road is on now ({} when the road is finished).
static func current(tid: String) -> Dictionary:
	var st := state(tid)
	var ss := steps(tid)
	if st.get("done", false) or int(st.step) >= ss.size():
		return {}
	return ss[int(st.step)]

static func dayone_done() -> bool:
	return bool(_dayone_state().get("done", false))

# Roads shown in the Journal, Day One first while it is still open.
static func track_ids() -> Array:
	var out := []
	if not dayone_done():
		out.append("dayone")
	out.append_array(ROADS)
	return out

# Steps finished across every road: the survivor's standing in the valley.
static func renown() -> int:
	var n := 0
	for tid in ROADS:
		n += int(state(tid).step)
	return n

static func total_steps() -> int:
	var n := 0
	for tid in ROADS:
		n += (STEPS[tid] as Array).size()
	return n

# ---------- the pinned road ----------
static func pinned() -> String:
	if not dayone_done():
		return "dayone"
	var j := _world_state()
	var p := String(j.get("pin", ""))
	if p == "" or current(p).is_empty():
		p = ""
		for tid in ROADS:
			if not current(tid).is_empty():
				p = tid
				break
		j["pin"] = p
	return p

static func pin(tid: String) -> void:
	if tid == "dayone" or not ROADS.has(tid) or current(tid).is_empty():
		return
	_world_state()["pin"] = tid
	GameData.journey_changed.emit()

# Next road that still has something to do (the HUD's quick switch).
static func cycle_pin() -> void:
	if not dayone_done():
		return
	var cur := pinned()
	var i := ROADS.find(cur)
	for k in range(1, ROADS.size() + 1):
		var tid: String = ROADS[(i + k) % ROADS.size()]
		if not current(tid).is_empty():
			pin(tid)
			var m: Dictionary = META[tid]
			GameData.game_message("Tracking %s" % m.name, m.color)
			return

# What the HUD shows: {} when every road is finished.
static func objective() -> Dictionary:
	var tid := pinned()
	if tid == "":
		return {}
	var s := current(tid)
	if s.is_empty():
		return {}
	var st := state(tid)
	var m: Dictionary = META[tid]
	var prog := int(st.prog)
	if String(s.stat) == "level":
		prog = GameData.level
	return {"track": tid, "name": m.name, "color": m.color, "text": s.text, "hint": hint_for(tid, s), "hint_near": s.get("hint_near", ""), "hint_day": s.get("hint_day", ""),
		"prog": mini(prog, int(s.goal)), "goal": int(s.goal), "at": at_for(tid, s),
		"index": int(st.step) + 1, "count": steps(tid).size(), "owed": owed_count()}

# How many of a step's "carry" items (trophies) the survivor has on them.
static func trophies_held() -> int:
	var n := 0
	for e: Dictionary in GameData.inventory:
		if ItemDB.get_def(String(e.id)).get("trophy", false):
			n += int(e.get("count", 1))
	return n

static func _carrying(tid: String, s: Dictionary) -> bool:
	return s.has("at_carry") and trophies_held() >= int(s.goal) - int(state(tid).get("prog", 0))

# Where a step points now: a "bring it home" step turns for home once the survivor carries enough.
static func at_for(tid: String, s: Dictionary) -> String:
	if _carrying(tid, s):
		return String(s.at_carry)
	return String(s.get("at", ""))

# A step's hint as it stands now (the grave run says where the body is and how bad that ground is).
static func hint_for(tid: String, s: Dictionary) -> String:
	if s.get("needs_grave", false):
		var gi := grave_info()
		if not gi.is_empty():
			return String(gi.hint)
	if _carrying(tid, s):
		return String(s.get("hint_carry", s.get("hint", "")))
	return String(s.get("hint", ""))

# ---------- the grave run ----------
static func _world_node() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.get_first_node_in_group("world_root") if tree != null else null

# The newest grave, as the next survivor needs to know it: {gid, name, level, zone, zone_name,
# zone_level, dist, shards, items, risen, fee, fee_from_body, hint}. {} when there is none.
# fee: what Mags takes to haul the pack to the stash: the shards on the body, or (a body already
# picked clean of them) a flat 15 from the survivor's pocket.
static func grave_info() -> Dictionary:
	var graves: Array = GameData.world.get("graves", [])
	if graves.is_empty():
		return {}
	var g: Dictionary = graves.back()
	var pa: Array = g.get("pos", [0, 0, 0])
	var pos := Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
	var w := _world_node()
	var zone := String(w.call("zone_at", pos)) if w != null and w.has_method("zone_at") else "wild"
	var zl := int(World.ZONE_LEVEL.get(zone, 3))
	var body_sh := int(g.get("shards", 0))
	var zn := String(ZONE_NAMES.get(zone, zone.to_upper()))
	var who := String(g.get("name", "The last one"))
	var risen := String(g.get("curse", "")) != ""
	var dist := int(Vector2(pos.x - GameData.player_pos.x, pos.z - GameData.player_pos.z).length())
	var hint := "%s fell in %s: LV %d ground, you are LV %d." % [who, zn, zl, GameData.level]
	if zone == "haven":
		hint = "%s fell just outside the walls. Walk out and take it back." % who
	elif risen:
		hint += " The body got up, wearing your pack."
	elif GameData.is_night():
		hint += " It is dark, and what did it is still there."
	elif zl >= GameData.level + 2:
		hint += " Go by day, go quietly."
	if zone != "haven":
		hint += (" Or Mags hauls the pack home for the %d shards on it." % body_sh) if body_sh > 0 else " Or Mags hauls it home for 15 shards."
	return {"gid": int(g.get("gid", -1)), "name": who, "level": int(g.get("level", 1)), "zone": zone, "zone_name": zn, "zone_level": zl,
		"dist": dist, "shards": body_sh, "items": (g.get("items", []) as Array).size(), "risen": risen,
		"fee": body_sh if body_sh > 0 else 15, "fee_from_body": body_sh > 0, "hint": hint}

# Mags' runner brings the newest grave's pack home: everything on the body goes into the Haven
# stash, Mags keeps her fee, the grave is gone and the grave step (if it is the one in hand) is
# done. False when there is no grave or the survivor cannot cover a pocket fee.
static func fetch_grave() -> bool:
	var gi := grave_info()
	if gi.is_empty():
		return false
	if not gi.fee_from_body:
		if GameData.shards < int(gi.fee):
			return false
		GameData.shards -= int(gi.fee)
	# the grave step, if it is the one in hand, is done by this (and a "sleep till morning" in
	# front of it is no longer needed); counted before the grave goes, while the step still stands
	var d := _dayone_state()
	if not d.get("done", false) and current("dayone").get("needs_sleep", false):
		d["sleep_step"] = false
	event("grave_looted")
	var graves: Array = GameData.world.get("graves", [])
	var g: Dictionary = graves.back()
	var stash: Array = GameData.world.get("stash", [])
	for it: Dictionary in g.get("items", []):
		stash_add(stash, it)
	GameData.world["stash"] = stash
	g["items"] = []
	g["shards"] = 0
	g["fetched"] = true      # (a Revenant still walking with this grave drops nothing when it is laid to rest)
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		for n in tree.get_nodes_in_group("interactable"):
			if n is Interactable and (n as Interactable).kind == "grave" and int((n as Interactable).data.get("gid", -2)) == int(gi.gid):
				n.queue_free()
	GameData.remove_grave(int(gi.gid))
	GameData.save_world()
	GameData.banner("BROUGHT HOME", "%s's pack is in the Haven stash: %d things. Mags kept her cut." % [gi.name, int(gi.items)], Color(0.6, 1.0, 0.7))
	SFX.play("quest", -6.0, 0.8)
	GameData.journey_changed.emit()
	return true

# Put one entry into a stash array (stackables merge).
static func stash_add(stash: Array, it: Dictionary) -> void:
	var id := String(it.get("id", ""))
	if id == "" or not ItemDB.exists(id):
		return
	if not ItemDB.is_unique(id):
		for s: Dictionary in stash:
			if String(s.id) == id:
				s["count"] = int(s.count) + int(it.get("count", 1))
				return
	stash.append(it.duplicate(true))

# The "again" chain has just reached the grave run: at dusk or in the dark, a night in the bunk
# comes first (decided once; not on a siege night, when nobody sleeps).
static func _maybe_sleep_first() -> void:
	var d := _dayone_state()
	if String(d.get("kind", "first")) != "again" or d.get("done", false) or d.has("sleep_step"):
		return
	var cur := current("dayone")
	if cur.is_empty() or not cur.get("needs_grave", false):
		return
	var t := GameData.time_of_day()
	d["sleep_step"] = (t >= 17.5 or t < 5.5) and not GameData.is_siege_night()

# ---------- Old Split-Tusk (THE HUNT, step 2) ----------
# A named boar that dens east of Last Chance Gas (PoiWilds sets World.spots["beast_den"]). It is
# put in the world when the step is the Hunt's current one and the survivor comes within 110 m;
# the step's marker (spots["beast"]) follows it.
static var _beast: Node = null
static func tick() -> void:
	if GameData.world.is_empty() or not GameData.alive or not dayone_done():
		return
	if String(current("hunt").get("stat", "")) != "kill_beast":
		return
	var w := _world_node()
	if w == null or not (w.get("spots") is Dictionary):
		return
	var spots: Dictionary = w.get("spots")
	if not spots.has("beast_den"):
		return
	var den: Vector3 = spots["beast_den"]
	if _beast != null and is_instance_valid(_beast) and not bool(_beast.get("dead")):
		spots["beast"] = (_beast as Node3D).global_position
		return
	_beast = null
	spots["beast"] = den
	if GameData.player_pos.distance_to(den) > 110.0:
		return
	var m: Node = w.call("spawn_monster", "boar", den + Vector3(0, 0.6, 0), maxi(GameData.level + 1, 3),
		{"name": "Old Split-Tusk", "hp_mul": 4.0, "dmg_mul": 1.4, "xp_mul": 6.0, "leash": 40.0, "home": den})
	if m != null:
		m.connect("died", Journey._beast_died)
		_beast = m

static func _beast_died(_m: Variant, _info: Variant) -> void:
	_beast = null
	if not GameData.alive:
		return
	GameData.add_entry({"id": "trophy_splittusk", "count": 1})
	GameData.feat("OLD SPLIT-TUSK IS DEAD", "The east road is quieter. Mags will want that jaw.", Color(0.95, 0.38, 0.28), 60)
	event("kill_beast")

# ---------- pay ----------
# What Haven is holding for the survivor: {"shards": n, "rewards": [tokens]}. Saved with the world,
# so pay earned by one survivor who never made it home is waiting for the next.
static func owed() -> Dictionary:
	var j := _world_state()
	if not j.has("owed"):
		j["owed"] = {"shards": 0, "rewards": []}
	return j["owed"]

static func owed_count() -> int:
	var o := owed()
	return (1 if int(o.get("shards", 0)) > 0 else 0) + (o.get("rewards", []) as Array).size()

static func reward_words(rw: String) -> String:
	match rw:
		"@weapon": return "a weapon"
		"@weapon_rare": return "a rare weapon"
		"@weapon_epic": return "an epic weapon"
		"@armor": return "armor"
		"@melee": return "a melee weapon"
		"@weapon_up": return "a better gun"
		"@armor_up": return "better armor"
		"@pack_up": return "a bigger pack"
		"@melee_up": return "a heavier melee weapon"
		"": return ""
	return String(ItemDB.get_def(rw).get("name", rw))

static func _in_haven() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var w: Node = tree.get_first_node_in_group("world_root") if tree != null else null
	# "home" is inside the walls (World.home), not the wider safe zone round them
	return w != null and bool(w.get("home"))

# Haven pays what it owes. Called when the survivor walks back through the gate.
static func collect() -> void:
	var o := owed()
	var sh := int(o.get("shards", 0))
	var rws: Array = o.get("rewards", [])
	if sh <= 0 and rws.is_empty():
		return
	var parts := []
	if sh > 0:
		GameData.shards += sh
		parts.append("%d shards" % sh)
	for rw: String in rws:
		GameData.grant_reward(rw)
		parts.append(reward_words(rw))
	o["shards"] = 0
	o["rewards"] = []
	GameData.banner("HAVEN PAYS OUT", "+" + ", ".join(parts), Color(0.6, 1.0, 0.62))
	SFX.play("quest", -4.0)
	GameData.journey_changed.emit()
	GameData.touch()

# ---------- events ----------
# n more of `stat` just happened.
static func event(stat: String, n := 1) -> void:
	if stat.begins_with("zone_") and not GameData.world.is_empty() and GameData.alive:
		GameData.note_zone(stat.trim_prefix("zone_"))      # new ground is a small reward of its own
	_apply(stat, n, false)
	GameData.bounty_event(stat, n)      # the side jobs on Haven's board count the same events

# `stat` now stands at `value` (levels and other things that are not counted up one by one).
static func event_set(stat: String, value: int) -> void:
	_apply(stat, value, true)

static func _apply(stat: String, n: int, is_set: bool) -> void:
	if GameData.world.is_empty() or not GameData.alive:
		return
	if stat == "zone_haven":
		collect()
	var changed := false
	# The roads only start counting once Day One is behind you: otherwise the tutorial run fills
	# half of their first steps and the first thing each road asks for is already nearly done.
	var roads_open := dayone_done()
	for tid: String in track_ids():
		if tid != "dayone" and not roads_open:
			continue
		var s := current(tid)
		if s.is_empty() or String(s.stat) != stat:
			continue
		var st := state(tid)
		var before := int(st.prog)
		var counted: bool = not (is_set or s.get("set", false))
		st["prog"] = int(st.prog) + n if counted else maxi(int(st.prog), n)
		changed = true
		if int(st.prog) >= int(s.goal):
			_complete(tid)
		elif counted:
			_milestone(tid, s, before, int(st.prog))
	if changed:
		GameData.journey_changed.emit()
		GameData.touch()

# A third and two thirds of the way through a counted step: a little XP on the spot and a tick the
# HUD's tracker answers (GameData.journey_tick), so a long step is not one long silence.
static func _milestone(tid: String, s: Dictionary, before: int, now: int) -> void:
	var goal := int(s.goal)
	if goal < 3:
		return
	var each := clampi(int(round(float(s.get("xp", 0)) * 0.1 / 5.0)) * 5, 10, 100)
	var xp := 0
	for k: int in [1, 2]:
		var mark := int(ceil(goal * k / 3.0))
		if before < mark and now >= mark and mark < goal:
			xp += each
	if xp <= 0:
		return
	GameData.journey_tick.emit(tid, now, goal, xp)
	GameData.add_xp(xp)

static func _complete(tid: String) -> void:
	var s := current(tid)
	var st := state(tid)
	var m: Dictionary = META[tid]
	if s.get("needs_grave", false):
		st["grave_step"] = true
	# move on before paying: the XP can level the survivor up, which fires the "level" event
	# straight back into here, and a step still current would complete (and pay) twice
	st["step"] = int(st.step) + 1
	st["prog"] = 0
	_skip_satisfied(tid)
	if tid == "dayone":
		_maybe_sleep_first()
	# XP lands at once. Shards and gear are paid at once inside Haven (and all through Day One);
	# earned out in the valley they are owed, and Haven pays when the survivor comes home.
	GameData.add_xp(int(s.get("xp", 0)))
	var sh := int(s.get("shards", 0))
	var rw := String(s.get("reward", ""))
	# a "fallback" reward (raw meat for the Day One stove) is only handed over when the survivor
	# came home with nothing of their own to cook
	if s.get("fallback", false) and GameData.has_cookable():
		rw = ""
	var home := tid == "dayone" or _in_haven()
	if home:
		GameData.shards += sh
		GameData.grant_reward(rw)
	elif sh > 0 or rw != "":
		var o := owed()
		o["shards"] = int(o.get("shards", 0)) + sh
		if rw != "":
			(o["rewards"] as Array).append(rw)
	var nxt := current(tid)
	var pay := "+%d XP" % int(s.get("xp", 0))
	if sh > 0 or rw != "":
		var parts := []
		if sh > 0:
			parts.append("%d shards" % sh)
		if rw != "":
			parts.append(reward_words(rw))
		pay += ("  ·  +" + " and ".join(parts)) if home else ("  ·  Haven owes you " + " and ".join(parts))
	if nxt.is_empty():
		st["done"] = true
		if tid == "dayone":
			GameData.banner("THE WASTELAND IS OPEN", "Four roads are in your Journal [Tab]. Walk any of them, in any order.", Color(0.95, 0.85, 0.5))
		else:
			GameData.banner("%s — ROAD'S END" % m.name, pay, m.color)
	else:
		GameData.banner("%s  ·  %s" % [m.name, String(s.text).to_upper()], "Done. %s   Next: %s" % [pay, nxt.text], m.color)
	SFX.play("quest", -4.0)

# A new step that is already true (a place already found, a level already reached) is ticked off
# at once instead of sending the player to do it again.
static func _skip_satisfied(tid: String) -> void:
	for _i in 8:
		var s := current(tid)
		if s.is_empty():
			return
		var ok := false
		var stat := String(s.stat)
		if stat == "level":
			ok = GameData.level >= int(s.goal)
		elif stat.begins_with("discover_") and stat != "discover_downtown":
			ok = GameData.discovered.has(stat.trim_prefix("discover_"))
		elif stat == "grave_looted" and (GameData.world.get("graves", []) as Array).is_empty():
			ok = true
		elif stat == "discover_downtown":
			# landmarks this survivor found before the step came up still count
			var seen := 0
			for poi: String in DOWNTOWN_POIS:
				if GameData.discovered.has(poi):
					seen += 1
			state(tid)["prog"] = mini(seen, int(s.goal))
			ok = seen >= int(s.goal)
		if not ok:
			return
		var st := state(tid)
		st["step"] = int(st.step) + 1
		st["prog"] = 0

# Called once a survivor is in the world: starts Day One and announces the first thing to do.
static func begin() -> void:
	_world_state()
	var d := _dayone_state()
	_skip_satisfied("dayone")
	_maybe_sleep_first()
	if not d.get("greeted", false):
		d["greeted"] = true
		var o := objective()
		if not o.is_empty():
			GameData.banner(String(o.name), String(o.text), o.color)
	GameData.journey_changed.emit()
