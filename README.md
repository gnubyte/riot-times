# RIOT TIMES

[![Build & Release](https://github.com/gnubyte/riot-times/actions/workflows/build.yml/badge.svg)](https://github.com/gnubyte/riot-times/actions/workflows/build.yml)
[![Latest release](https://img.shields.io/github/v/release/gnubyte/riot-times?label=download)](https://github.com/gnubyte/riot-times/releases/latest)

First-person survival looter-shooter in Godot 4.7. It mixes Fallout's wasteland mood,
Borderlands' raider lunatics and rarity loot, Mad Max scrap buggies, and DayZ/Unturned zombie
hordes, with CoD/Fortnite-style gunplay tuned for a controller. You get one life per
survivor, and the world remembers you.

![The Galleria Under atrium](docs/screenshots/mall_atrium.jpg)

The full design (pillars, core loop, systems) is in **[docs/GAME_DESIGN.md](docs/GAME_DESIGN.md)**.

## Play

- **Download:** get `RiotTimes-windows-x64.zip` from the [latest release](https://github.com/gnubyte/riot-times/releases/latest), unzip it and run `RiotTimes.exe`.
- **From source:** open the folder in Godot **4.7.2** and press F5.
- **Build locally:** `build.bat` (or `build.bat debug`) writes `build\RiotTimes\RiotTimes.exe`.
- **CI/CD:** every push to `main` runs the smoke test, exports the Windows build and publishes it as a GitHub Release ([workflow](.github/workflows/build.yml)). Pushing a tag like `v2.1.0` releases under that name.

You wake in Haven's **bunkhouse** (SE corner) facing the stash and the door. The bounty board
is by the north gate, Mags trades in the NE shack, the workbench and kitchen are on the west
side. Your buggy is parked at the east gate, on the road to Last Chance Gas. Downtown is due
north up the road.

## The Journey: what to do next

The game always has a next step on screen, and a light in the world standing on it.

- **Day One** is a short guided chain every new survivor walks, starting at 07:00 with the whole
  day ahead: arm up at the stash (a new world's stash holds a gift: a blade, a pack of your
  gun's ammo, bandages, a tin, under a **TAKE ALL** slab the cursor starts on), read the bounty
  board, meet Mags, take the buggy out of the east
  gate and search the **Last Chance Gas mini-mart** (three of the six containers *inside* it:
  the doorway is framed in green tube), get the haul home through the gate, and cook it. The
  mart always gives up something to cook and some scrap, and the third container you open in
  there makes enough noise to bring a small pack: **THEY HEARD YOU**. One of the dead was in the
  mart all along and gets up behind you, one is at the door, two come round the back and a
  runner comes down the road; eight seconds later a second runner and a straggler arrive from
  the other side (only if you stayed). All your own level: the starting kit wins it, a bite or
  two the worse. That fight is the day's fight: until Day One is done there are no horde
  rushes, psycho gangs or roaming specials, only a few walkers on the road, and the roads do not
  count yet (nothing Day One does pre-fills them). The first horde rush is at least five
  minutes after Day One ends, and psycho gangs, thawing executives and rogue Sentinels stay out
  of the open wastes until level 5. Nothing infects a survivor on Day One either. A survivor
  who comes after a death gets a shorter chain instead: stash, **take back what you died with**
  (the marker stands on your grave), cook. The grave run is never a death sentence: if the chain
  reaches it at dusk or in the dark, **sleep till morning** comes first (the bunk sleeps through
  to 07:00 from 17:30 on); the step's hint says where the body lies and how bad that ground is
  ("fell in PINEWOOD: LV 4 ground, you are LV 1"); and **Mags will haul the pack to the
  stash** from her trading screen, keeping the shards that were on the body as her cut. A grave
  hands over what you can use and carry, best first, and leaves the rest on the body (no more
  walking home 18 kg over the limit under two copies of the starter kit).
- **The Roads** open after that. Four long chains run side by side, and they belong to the world,
  not the survivor, so they carry on after a death:
  **THE HUNT** (15 of the dead, tracking the named boar Old Split-Tusk to its den past Last
  Chance Gas, three hunting trophies from Pinewood sold to Mags, clearing the downtown streets,
  Scrapjaws killed at their yard, King Gnasher, the Goliath, the things that hunt at night, the
  Grey Sentinel),
  **THE SALVAGE** (containers, banking finds in the stash, downtown landmarks, the workbench,
  the Galleria, selling to Mags, Camp Halberd, the Black Site),
  **THE CURE** (the Hunter's Journal in the Pinewood cabin, silverleaf on the Silver Lake shore,
  a tincture, Mercy General, the Cryo Vault, the Chairman, the G-9 file) and
  **HAVEN** (cook, sleep through a night, fish off the dock, spend shards with Mags, upgrade,
  hold a siege, reach level 10).
- **Pay comes home.** Every step names a place and announces the next one. XP lands the moment a
  step is done. Shards and gear are paid on the spot only inside Haven's walls; earned out in
  the valley they are **owed**, the HUD says what (`HAVEN OWES YOU 60 ✦ + 1 ITEM`), and Haven pays out the moment you come back
  through the gate (`HAVEN PAYS OUT`). What a dead survivor was owed is waiting for the next.
  Reward guns come with a pack of their ammo. The first steps of each road pay **step-ups**:
  gear rolled Uncommon or better and always better than what you are holding (a better gun for
  the Salvage's first ten containers, better armor for the Hunt's first fifteen, a bigger pack
  for banking finds).
- **Rewards along the way.** A counted step ticks at each third of its goal (a chime, a little
  XP, the tracker flashes). **Feats** land in the pickup feed with a line of field notes and a
  little XP: FIRST BLOOD for the first kill of each kind, kill streaks, headshots in a row, the
  first time on new ground (with a warning when it is over your level), holding out against a
  horde. **Levelling up** slams the level in low in the view the moment it happens, with what
  you earned and where to spend it, and a `SKILL POINT TO SPEND` chip stays over the vitals
  until you do. A **Rare or better find** gets a card in its rarity's colour (Epic and up a
  banner too) and says whether it beats what you hold; upgrades are tagged in the feed. Haven's
  pay-out counts its shards up with a coin per chunk, sized to what is paid. A **boss** (or
  anything with a name: a Revenant, Old Split-Tusk) that is fighting you has a named health bar
  under the compass, with phase pips if the monster has `phase` / `phases`.
- **Loot has a floor.** Whatever the dice do, the 5th container of a life holds a piece of
  Uncommon gear and one around the 15th to 19th holds a Rare, and the floor keeps coming round
  (`ItemDB.pity_roll`). **Mags** always keeps two STEP UPS on her shelf, a gun of your class and
  the next armor up, priced within a pay-out or two; ammunition is sold by the pack at a price
  that makes shards matter; hunting trophies (boar tusks, antlers, wolf pelts) sell well.
- **Curses are a story beat.** The first time something gets into a survivor's blood it starts
  low, a banner says what it is, how long is left and what cures it, and the cure sits at the
  top of the side-jobs plate until it is done. The Rot takes about 20 minutes; Mags' first
  Antiviral Shot is on the house (90 shards after that), and a medicine cabinet opened by an
  infected survivor with no shot always holds one.
- One road is **pinned**: the HUD shows its step, the compass points at it, and a tall pulsing
  pillar of light in the road's colour stands on the place (a small spinning marker over the
  station when it is inside Haven). Steps without a fixed place follow what they want: the
  nearest of the dead; an unopened container that is not at Last Chance Gas and, for choice, on
  ground this survivor has not covered yet (so THE SALVAGE's first step leads up the **north
  road**, a jam of wrecks on the south bank and along Ash Bridge with a small pack of the dead
  on it, instead of back down the road
  Day One used); the nearest thing that hunts at night, or Pinewood with "Wait for dark" while
  there is none. From inside Haven, distance is measured by the nearest gate, not through the
  wall. A step's hint changes once you arrive (`hint_near`). Switch roads from the HUD or the
  Journal; all four keep counting whether pinned or not.
- **The stash and Mags** open with the cursor on *their* column (the stash's contents, the first
  thing in Mags' stock you can afford), not on your rifle's ammo, and it stays where it was after
  a transfer. Ammo for a gun in your hands asks twice before it is banked or sold. THE SALVAGE's
  "bank 5 finds" counts finds only: not your starting kit (or the stash gift), not ammo for your
  guns; the rows that count are tagged FIND.
- **Side jobs** are the three contracts on Haven's bounty board: errands no road asks for, each
  a place or a way of doing things (headshots, Runners, Brutes, Screamers, Frozen Executives,
  kills on the open road or inside Camp Halberd, robbing Scrapjaw Yard, the Pinewood cabins,
  looting after dark, the Ranger Lookout, stew for the night watch). Each has a minimum level,
  so a new survivor's board is Headhunter, Road Patrol and Stew for the Wall, not a raid on
  Scrapjaw Yard. They count as you play and are claimed at the board.
- The bunk only counts as **a night's sleep** from 17:30 or before 06:00 (earlier in the day it
  is a three-hour rest), and on a siege night it refuses from the evening warning until the
  siege is over.

## Controls

| Action | Controller (Xbox) | Keyboard / Mouse |
|---|---|---|
| Move / Look | LS / RS | WASD / Mouse |
| Sprint | L3 (toggle) | Shift |
| Jump · Mantle | A | Space |
| Crouch · Slide (while sprinting) | B | C / Ctrl |
| Aim / Fire | LT / RT | RMB / LMB |
| Reload | X (tap) | R |
| Interact · Loot · Drive | X (hold) | E |
| Swap weapon | Y | Q · 1 / 2 · wheel |
| Melee | R3 | V / Mouse 4 |
| Throw / Cycle throwable | RB / D-pad ↓ | G / T |
| Quick heal | LB | H |
| Flashlight · Headlights | D-pad ↑ | F |
| Horn (in vehicle) | D-pad ← | B |
| Menu (inventory, skills, survivor, bounties) | View | Tab |
| Pause | Menu | Esc |

Aim assist (slowdown, rotational tracking, ADS snap), look speed, ADS sensitivity, FOV,
invert-Y, vibration and damage numbers are in **Settings → Controls**.

## What's in this build

| System | Status |
|---|---|
| Gunplay: 9 weapon classes (pistol, revolver, SMG, AR, shotgun, DMR, sniper, LMG, silent crossbow) with per-gun recoil patterns, ADS zoom, bloom, tactical/empty reloads, swap and sprint-to-fire times | ✅ |
| Loot: Common→Legendary rarity, item levels, 11 perks, 15 named legendaries, physics drops with rarity beams | ✅ |
| Feel: hit markers, Borderlands damage numbers and crits, hit-stop, trauma shake, FOV punch, shell casings, tracers, muzzle flash, rumble, post-FX (damage, cold, sickness, curse vision) | ✅ |
| First-person rig: hand-built scavenged weapons with real moving parts; spring recoil with per-gun character, look lag, strafe lean, footstep-synced bob, landing weight; choreographed reloads (magazines, empty-reload racks, shell-by-shell, speedloader, belt and feed cover, crossbow draw), hand-worked pump and bolt, eased draws, holsters and hand-offs between weapons, on-screen melee arcs, throws and healing; everything drawn between physics ticks so it stays smooth at any refresh rate | ✅ |
| Melee (silent, stealth multiplier, cleave), throwables (frag, molotov, noisemaker) | ✅ |
| Movement: sprint, slide, slide-jump, crouch, mantle/vault, landing, fall damage | ✅ |
| Noise system: gunfire, footsteps, engines and horns are heard; floors muffle sound | ✅ |
| Enemies: walker, runner, brute, screamer, bloater, Goliath, the Gaunt, werewolf, vampire, Scrapjaw gunner/psycho/King Gnasher, guards, boar, deer | ✅ |
| Director: population around you, horde rushes when you get comfortable, Haven sieges every 3rd night, night hunters | ✅ |
| World: Haven, Downtown street grid of explorable multi-floor buildings (stairwells, elevator shafts, crawlable vents with hidden ladders, breakable windows, skybridges, fire escapes), St. Agnes church, the cannery, the I-9 overpass, Meridian Tower ruin, drivable parking garage, the Galleria Under mall + sub-level, Camp Halberd + Black Site lab, Pinewood forest + lake + cabins, the Ash River, hills and mountains, Scrapjaw Yard, gas station | ✅ |
| Survival: hunger, thirst, body temperature, weight/encumbrance, food poisoning, radiation | ✅ |
| Cooking (7 recipes), fishing, campfires | ✅ |
| Curses: the Rot / lycanthropy / vampirism → playable Hollow, Wolf and Vampire forms, cures | ✅ |
| Permadeath: memorial, graves with your gear, cursed bodies rise as named revenants, Haven stash survives | ✅ |
| Progression: levels 1–30, 3 skill trees + curse branch, backgrounds, bounties, trader, workbench upgrades | ✅ |
| Scrap buggy: fuel, hull damage, ram kills, headlights, horn, chase cam | ✅ |
| Day/night cycle (20 min), weather-free | ✅ |

**Not built yet (next steps, roughly in priority order):**
1. A tuning pass from real playtests. Every number (damage, recoil, hunger rates, spawn budgets) is a first pass.
2. Real art: meshes and textures are still procedural (code-built), so swapping in authored models is a content job, not a rewrite. Sound effects are generated samples (see Audio).
3. Haven upgrades and base building (designed, `world.haven` exists, no UI yet).
4. Smarter raiders (cover, flanking), more vehicle types, a world map screen.
5. Weather (rain, snow storms) and more diseases.
6. Optional third-person camera; multiplayer is out of scope for this codebase as it stands.

## Code map

| File | What it does |
|---|---|
| `scripts/Main.gd` | Title → creator → loading → game flow, pause, mouse capture, dev switches |
| `scripts/InputSetup.gd` | Builds the whole InputMap (pad + KB/M), button glyphs |
| `scripts/GameData.gd` | The survivor (one life) and the persistent world: needs, curses, inventory, skills, bounties, death, saves |
| `scripts/ItemDB.gd` | Weapons/melee/armor/consumables, rarity and perk rolls, loot tables, procedural icons |
| `scripts/Skills.gd` | Skill tree definitions |
| `scripts/Player.gd` | Movement, weapons state machine, recoil/ADS/bloom, melee, throwables, healing, fishing, camera juice |
| `scripts/AimAssist.gd` | Controller slowdown, rotational tracking, ADS snap |
| `scripts/Viewmodels.gd` | Procedural first-person weapons built from scrap: extruded profiles, lathed parts, swept wire, a wear/rust/grime surface shader, hands and forearms; static parts merged per material, prototypes cached and pre-built during loading |
| `scripts/ViewRig.gd` | The first-person weapon rig: spring recoil, look lag, movement lean, footstep-synced bob, ADS and sprint blends, per-weapon reload choreography (magazine, shell-by-shell, speedloader, belt and cover, crossbow draw), hand-worked pump and bolt, draw/holster, melee arcs, throws; cues sounds and casings on the motion |
| `scripts/Combat.gd`, `FireZone.gd`, `Projectile.gd`, `Throwable.gd` | Tracers, impacts, damage numbers, explosions, fire/gas, bolts, grenades |
| `scripts/Monster.gd`, `MonsterBodies.gd` | All AI (perception, hearing, navmesh, specials, death), the brain framework (stages, awareness, known position, ally calls, wind-ups), procedural bodies and the named pose library (`MonsterBodies.pose_biped` / `pose_quad`) |
| `scripts/MonsterBrain.gd`, `BrainUndead.gd`, `BrainRaider.gd`, `BrainBeast.gd`, `BrainBoss.gd` | Per-kind behaviour on top of that framework: one class per kind, registered in its group file. `MonsterBrain.gd` opens with the developer guide (hooks, helpers, poses, how to test). The walker ("the grab") is the reference kind; a kind with no brain yet runs the legacy brain in `Monster.gd` unchanged |
| `scripts/Director.gd` | Clock, spawns, horde rushes (kept on the survivor's trail until they arrive), the mini-mart ambush, sieges, night hunters |
| `scripts/Journey.gd` | The game loop's spine: Day One (per survivor) and the four Roads (per world) as plain `{stat, goal, at}` steps driven by `GameData.progress()` / `Journey.event()`; the pinned objective for the HUD. `World.objective_pos()` turns a step's place into a position and `World._beacon_update()` puts the light pillar or station marker on it |
| `scripts/World.gd`, `WorldBuilder.gd`, `Poi*.gd` | Terrain, batched geometry + occluders, POIs, lighting, zones, navmesh baking |
| `scripts/Interactable.gd`, `LootPickup.gd`, `Vehicle.gd` | Containers/stations/graves, drops, the buggy |
| `scripts/HUD.gd`, `GameMenu.gd` | HUD and the controller-navigable menus/stations |
| `scripts/Noise.gd` | `Hearing` autoload: noise events |
| `scripts/SFX.gd`, `audio/sfx/` | Sound: generated samples (several takes per sound play at random, loops crossfaded seamless), with the original synthesizer as a fallback for anything missing |
| `tools/gen_sfx.py`, `tools/sfx_prompts.json` | Regenerates `audio/sfx` with ElevenLabs text-to-sound from the prompt list (see Audio below) |

The previous version (v1) is preserved in `_backup_v1/`. Godot ignores it.

## Audio

Every sound effect in `audio/sfx/` was generated with ElevenLabs text-to-sound from the prompts in
`tools/sfx_prompts.json`. `tools/gen_sfx.py` requests only takes that are missing, caches the raw
audio in `tools/.sfx_raw/` (ignored by git), trims leading silence so shots and clicks land on the
frame they're triggered, fades the tails, makes the ambience and engine loops seamless, and matches
each sound's loudness to its synthesized predecessor (`tools/synth_levels.json`, from
`tools/measure_synth.gd`) so the in-game mix stays balanced. The key is read from the environment
and never written to disk:

```bash
ELEVENLABS_API_KEY=... python tools/gen_sfx.py                    # fill in anything missing
ELEVENLABS_API_KEY=... python tools/gen_sfx.py --force --only explosion   # re-roll one sound
python tools/gen_sfx.py --process-only                            # re-run the processing on cached takes
```

Delete a WAV (or a prompt) and `SFX.gd` falls back to its synthesized version of that sound.

## Tests

```bash
"C:/Tools/Godot/Godot_v4.7.2-stable_win64_console.exe" --headless --path . res://scenes/Test.tscn
```

152 checks. It builds the world, walks the Journey straight from `Journey.STEPS` (Day One event by
event without pre-filling the roads, the mini-mart counting only its own containers and springing
its ambush once with a second wave for a survivor who stays, the container marker leading to new
ground and never to the gas station, a road
advancing and paying at home, pay owed outside the walls and paid at the gate, the pin, the
beacon and its moving targets, every step's place resolving, a nap against a night's sleep, the
bunk refusing on a siege night, the stash gift, reward guns arriving with ammo, side jobs counted,
claimed, gated by level and surviving a board saved by an older version, what counts as a find,
saves with and without Journey data), the loop's rewards (the loot floor paying an Uncommon by
the 5th container and a Rare by the 20th, Mags' two step-ups being upgrades within reach and ammo
priced by the pack, step-up rewards beating the starting kit, milestone ticks, first-blood and
streak feats, Scrapjaw kills counting only at the yard, no curse on Day One and the first one
starting low, the grave run putting sleep first at night and Mags hauling the pack home),
shoots, checks the monster brains (awareness takes time, crouch-walking past a walker at 6 m against
sprinting past it, a lost hunter going to the last place it saw the survivor, searching and giving up,
a groan drawing a second walker, the grab holding, biting and being shoved off or ended by a kill, a
crippled leg making a crawler, a kind without a brain still engaging on sight),
melees, reloads, slides, loots, cooks, gets cursed and cured, drives, checks the Gaunt
sleeps through noise nobody is there for and wakes when the survivor is, triggers a horde, explodes, saves/loads, bakes navmeshes, dies permanently and checks the
next survivor gets the grave run. It backs up and restores your real saves around the run.

## Dev switches (environment variables)

`RT_DEBUG_AUTOSTART=1` skip the title · `RT_DEBUG_FRESH=1` new survivor · `RT_DEBUG_BG=hunter`
background · `RT_DEBUG_SPAWN=plaza|mall|atrium|sublevel|military|lab|raiders|forest|downtown|garage|meridian|gas|street|hotel|corridor|room|vent|stairs|skybridge|roof|church|cannery|freeway|river|hills`
· `RT_DEBUG_TIME=22` hour · `RT_DEBUG_GOD=1` · `RT_NO_HORDES=1` · `RT_DEBUG_FPS=1` frame stats ·
`RT_DEBUG_SHOTS=1` screenshots to `user://shots` · `RT_DEBUG_ZOO=walker,gaunt,...` frozen line-up ·
`RT_DEBUG_AUTOFIRE=1` · `RT_DEBUG_QUIT_AFTER=10` · `RT_DEBUG_SHOT_EVERY=0.15` screenshot interval ·
`RT_DEBUG_SHOT_DIR=<path>` screenshot folder · `RT_DEBUG_GUN=shotgun,revolver,axe` start holding those
(guns fill primary then secondary, a melee id replaces the melee slot) with `RT_DEBUG_RARITY=0-4` and
`RT_DEBUG_PERKS=hushed,...` · `RT_DEBUG_THROW=frag|molotov|noisemaker` makes `RT_DEBUG_AUTOFIRE` throw too ·
`RT_DEBUG_JOURNEY=dayone:first,use_stash,use_board,loot_gas:3` fires Journey events at start
(`dayone:first|again|done` restarts or closes Day One, `pin:<road>` pins a road, `<stat>:<n>` counts n) ·
more `RT_DEBUG_SPAWN` spots for the first run: `east_gate`, `gas_road`, `yard`, `cabin`, `dock` ·
`RT_UI_SHOW=<part>+<part>` (after `RT_UI_SHOW_AT` seconds) plays a piece of HUD for a screenshot:
`levelup`, `rare[:rarity[:class]]` (a find lands in the pack), `feat`, `tick[:stat[:n]]` (a road
milestone), `infect[:rot|wolf|vampire]`, `bossbar` (the nearest boss's bar, engaged or not),
`roads+owe:400+home:2` (Haven's pay-out), `station:trader`, and the older `banner`, `feed`, `hurt`...

**Monster brains:** `RT_DEBUG_BRAIN=1` floats a label over every monster (kind, stage, behaviour,
awareness, age of its last known position) and logs a `BRAIN` line on each stage change ·
`RT_BRAIN_OFF=all` (or `walker,...`) forces the legacy brain for A/B runs.
**Behaviour arena** (no world build): `Godot_console.exe --path . res://scenes/BrainLab.tscn`: a flat
yard with a wall, crates and a fire, the real Player driven by a script, monsters of chosen kinds at
chosen ranges, an observer camera, screenshot strips. `RT_LAB_KINDS=walker,walker` `RT_LAB_RANGE=12,16`
`RT_LAB_X=0,3` `RT_LAB_FACE=toward|away|left|right` `RT_LAB_OPTS="idle=feed,idle=dead"` `RT_LAB_TIME=22`
`RT_LAB_GOD=0` `RT_LAB_CAM=wide|close|top|fp` `RT_LAB_OUT=<dir>` `RT_LAB_SHOT_EVERY=0.5`
`RT_LAB_SCRIPT="stand:2,crouch:0:-3,sprint:6:0,hide,aim:2,reload,shoot:3:leg,melee,until:hunting:8,held:5,shot:tag"`
(every step is listed at the top of `scripts/BrainLab.gd`). **Pose sheets:** `scenes/MonDump.tscn` with
`RT_MON=walker,brute RT_MON_POSE=all|crawl,feed,...` (`RT_MON_POSE_MOVE=1` walking).

**Weapon preview** (no world build): `Godot_console.exe --path . res://scenes/GunDump.tscn` renders weapon
sheets to `user://gundump` (`RT_GUN_OUT=<dir>`). `RT_GUN_IDS=ar,smg,...` picks weapons;
`RT_GUN_VIEW=side,fp,ads,sheet,adssheet,anim:<seq>` picks sheets, where `seq` is fire, cycle, reload,
reload_empty, ads, sprint, walk, swap, melee, melee2, throw, use or idle (a 3x3 strip played through the
real rig). `RT_GUN_RARITY`, `RT_GUN_PERKS`; `RT_GUN_BENCH=1` prints build and per-frame rig costs.

| | |
|---|---|
| ![Downtown](docs/screenshots/downtown.jpg) | ![Combat](docs/screenshots/combat.jpg) |
| ![Scrapjaw Yard](docs/screenshots/scrapjaw_yard.jpg) | ![Haven at night](docs/screenshots/haven_night.jpg) |
| ![Undead](docs/screenshots/undead_lineup.jpg) | ![Bosses and raiders](docs/screenshots/bosses_raiders.jpg) |
| ![Pinewood lake](docs/screenshots/pinewood_lake.jpg) | ![Black Site](docs/screenshots/black_site.jpg) |
