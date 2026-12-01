# RIOT TIMES — Game Design

> A first-person survival looter-shooter. Fallout's wasteland mood, Borderlands' lunatic
> raiders and loot, Mad Max's scrap vehicles, DayZ/Unturned's zombie open world, and
> gunplay that is meant to feel as good as Call of Duty or Fortnite on a controller.
> The world is mean, death is permanent, and the night belongs to the monsters.

---

## 1. Pillars

1. **Gunfeel first.** Every shot has recoil, sound, flash, shake, a hit marker and a damage
   number. Aiming is easy on a pad (aim assist, ADS snap, look acceleration), but there is
   still skill in recoil control, headshots and movement.
2. **Greed vs. survival.** The best loot is where the danger is: underground, at night,
   behind noise. Every expedition is a bet: one more store, or get home before dark?
3. **Noise is a resource.** Gunshots, sprinting, engines and horns are heard. Zombies come.
   Hordes come. Something worse comes on all fours. Melee, crossbows and suppressors buy silence.
4. **One life, a lasting world.** Your survivor dies for good. The world remembers: your body
   stays where you fell with everything you carried, and if you died cursed, it gets back up.
5. **Curses are a playstyle, not just a fail state.** A wolf bite, a vampire's kiss, the Rot:
   each one changes how you play until you cure it, or decide not to.

---

## 2. The Core Loop

```
          ┌──────────────── HAVEN (safe zone) ────────────────┐
          │ eat · cook · sleep · trade · upgrade gear · quest │
          └───────────────┬───────────────────▲───────────────┘
                 gear up, pick a goal         │ extract, bank the loot
                          ▼                   │
   DRIVE OUT ─► SCOUT ─► FIGHT/SNEAK ─► LOOT ─► (weight? daylight? noise?) ─► GET HOME
                 ▲                                  │
                 └──── hordes, the Gaunt, nightfall ◄┘
```

### The first ten minutes: Day One
A new survivor wakes in Haven's bunkhouse looking at the stash and the door, with one line on
the HUD and a marker floating over the thing it means. It is 07:00: thirteen hours of light.
**Day One** is six steps, each paid on the spot: arm up at the stash (the first stash in a new
world is not empty: a blade, a pack of ammo for the gun you started with, two bandages, a tin
of beans), read the bounty board, meet Mags, take the buggy out of the east gate to **Last
Chance Gas** and search three containers *inside the mini-mart* (a pillar of light stands on
the station, a sign at the gate points down the road, the mart's doorway is framed in green
tube; the crates and wrecks on the way are a bonus, they do not count), get the haul home, cook
it. The mart is stocked so the run is worth it: between them the first three containers always
give up something for the stove (raw meat or dirty water) and scrap for the bench. And the
third one is the beat that makes it an outing: **THEY HEARD YOU**. One of the dead was in the
mart all along and gets up in whichever corner is behind the survivor's back, another is
already at the door, two walkers come round from behind the building and a runner comes down
the road; eight seconds later a second runner and a straggler arrive from the other side (only
for a survivor who stayed to fight). All at the survivor's own level. The starting kit handles
them (measured over eight bot runs from a new save: an aimbot takes one or two hits, 12 to 21
damage, in 12 to 18 s; a slow one with wandering aim that never backs away takes three to six
hits, 36 to 63 of its 116 HP, in 17 to 19 s, and lives); a new player takes a hit or two and
drives home having fought for the haul. It happens once per survivor. Until Day One is done the
Director holds the rest of the wasteland back: no horde rush, no psycho gangs, no thawing
executives or rogue mechs, and only a thin scatter of walkers on the road. "Home" means through the gate and inside the walls: that
is where the step completes. The gate only hands over raw meat if the pack has nothing to cook.
It teaches the whole loop once: gear up, drive out, loot, fight, get home, turn the haul into
something better. Nothing infects a survivor until Day One is done (see Curses). A survivor who
follows a dead one gets a shorter chain instead: stash, **take back what you died with** (the
marker stands on the grave), cook.

**The grave run is never a death sentence.** The playtest's second life was sent, at level 1 and
at dusk, 192 m to a Pinewood grave and died in 66 s to the werewolf that was standing on it.
Three things stop that. If the chain reaches the grave step at dusk or in the dark (17:30 to
05:30, and not on a siege night), a step is put in front of it: **sleep till morning** (the bunk
now sleeps through to 07:00 from 17:30 on). The step's hint is written from the grave itself:
who, which zone, that zone's level against the survivor's, whether the body got up, and Mags'
offer. And **Mags will haul the pack home**: her trading screen carries the offer whenever a
grave exists ("HAVE IT HAULED TO THE STASH · MAGS KEEPS THE 90 ✦ ON THE BODY"; a body with no
shards on it costs a flat 15), including one whose body has risen and walked off with the pack. Everything goes into the Haven stash, the grave is gone, the step
is done. Walking out pays better (you keep the shards); paying is always possible. Opening a
grave no longer throws a second kit on the ground: it hands over the shards, then what the
survivor can use and carry, best first (upgrades, ammo for the guns in hand, meds, then value
per kilo), and skips gear that is no better than what is worn. What is left stays on the body
(a second visit takes anything that fits; Mags can haul it); inside the walls it goes straight
to the stash.

### After that: the four Roads
Day One ends with "the wasteland is open" and four long chains in the Journal. They run side by
side, in any order, and they are saved with the world, so a death does not reset them.

| Road | What it is | Where it goes |
|---|---|---|
| **THE HUNT** | bosses, beasts and body counts | 15 of the dead → track Old Split-Tusk (a named boar, east of Last Chance Gas) → 3 Pinewood trophies sold to Mags → 12 kills downtown → 6 Scrapjaws at their yard → King Gnasher → the Goliath → 5 night hunters → the Grey Sentinel |
| **THE SALVAGE** | scavenging and exploring | 10 containers → bank 5 finds in the stash → 4 downtown landmarks → a workbench upgrade → 8 containers in the Galleria → sell 10 pieces to Mags → 6 containers in Camp Halberd → the way down to the Black Site |
| **THE CURE** | the story | the Hunter's Journal in the Pinewood cabin → 3 silverleaf on the lake shore → brew a tincture → Mercy General → the Cryo Vault → the Chairman → the G-9 file |
| **HAVEN** | home and survival | cook 3 meals → sleep through a night → 3 fish off the dock → spend 150 shards with Mags → 2 upgrades → hold a siege → level 10 |

Every step names a place and announces the next. **Pay comes home**: XP lands the moment a step
is done, but shards and gear are paid on the spot only inside Haven's walls. Earned out in the
valley they are *owed* (the banner says "Haven owes you…", the HUD says what: "HAVEN OWES YOU
60 ✦ + 1 ITEM"), and Haven pays
the lot the moment the survivor walks or drives back through the gate. That is the pull that
ends every outing at home, next to the stash, the stove and the board. What is owed is saved
with the world, so pay a dead survivor never collected is waiting for the next one. A reward
gun always comes with a small pack of its ammo (bolts for the crossbow).

**The first steps pay step-ups.** A reward token can be `@weapon_up`, `@armor_up`, `@pack_up` or
`@melee_up`: gear rolled Uncommon or better that is always better than what the survivor is
holding (a gun of their class or a heavier one, a level up and a grade up; the next body armor
or pack up its ladder; a heavier melee weapon). The Salvage's first ten containers pay a better
gun, banking five finds pays a bigger pack, the Hunt's first fifteen pay better armor,
Split-Tusk a heavier melee weapon, the Hunter's Journal an Antiviral Shot. So the first trip
home after each road's first step changes what the survivor is carrying.

**Three roads are three trips.** The Hunt used to be eight kill counts, two of them in the same
places as other roads' early steps. Now its second step is a hunt for one named animal with its
own place (a den of bones in the scrub east of Last Chance Gas; the marker follows the beast;
it has a boss bar), its third is a trophy run (deer, boar and wolves leave a trophy in the pack;
the marker points at Pinewood until three are carried, then at Mags), and "6 Scrapjaws" counts
only raiders killed at the yard (`kill_scrapjaw`: the survivor within 115 m of it), not a psycho
shot in the wastes.

**No long silences.** A counted step pays a little XP at a third and two thirds of its goal
(`Journey._milestone`, `GameData.journey_tick`): the tracker plate flashes and thumps, "+25 XP"
pops out of its edge. Smaller rewards are **feats** (`GameData.feat`): a coloured strip in the
pickup feed with a line of field notes, never queued behind a banner. FIRST BLOOD for the first
kill of each kind (its line is the bestiary: "Fast and brittle. It hears a gunshot from across
the street."), three / five / eight / twelve kills inside five seconds of each other, three /
five / eight headshot kills in a row, NEW GROUND for the first step into each zone (with "out of
your depth" when the zone is three levels over the survivor), HELD THE LINE for five or more
kills during a horde rush.

One road is **pinned**: its step sits on the HUD, the compass points at it, and a beacon in the
road's colour stands on the place, a pulsing pillar with a hot core and rings of light climbing
it, wide enough to pick out among the smoke columns from across the valley, fading as you
arrive. Steps with no fixed place follow the thing they want: "@undead" (the nearest of the
dead), "@container" (an unopened container outside Haven and not at Last Chance Gas) and
"@night" (the nearest werewolf or vampire; with none alive the marker falls back on Pinewood
and the hint reads "Wait for dark"). The first steps of the Hunt and the Salvage must not send
the survivor back down the road Day One just used, so the marker prefers **new ground**: the
world remembers which 20 m squares this survivor has walked or driven out of, and a container
(or one of the dead more than 45 m off) on known ground counts as 110 m further away. From
inside the walls distance is the walk by the nearest gate, not the line through the scrap. In
practice both first steps lead out of the north gate, up the **north road**: a jam of wrecks on
the south bank and out along Ash Bridge, ten things to open between the gate and the far end
(crates, toolboxes, an ammo can, a trunk) and a small pack of the dead wandering the bridge. Measured with a bot following the markers from a
new save: both steps end on downtown's doorstep a few minutes after the roads open. A step can carry a `hint_near` that replaces its hint within 25 m of the place
("Search the shelves and the counter. Three containers." instead of "Take the buggy...") and a
`hint_day` shown while the sun is up. The roads do not count until Day One is done: nothing the
tutorial run does pre-fills them. All four roads count whether pinned or not, so a trip to
Pinewood for the journal also feeds the Hunt. Steps finished across the roads add up to
**renown**.

**The stash and the trader.** Both open with the cursor on the far column (the stash's contents;
the first thing in Mags' stock the survivor can afford), never on the first row of the pack,
which is the rifle's ammo; after a transfer the cursor stays where it was. On Day One the stash
column is headed "LEFT BY THE LAST ONES THROUGH. IT IS YOURS: TAKE IT ALL." over a TAKE ALL slab
that has the cursor. Ammo for a gun in hand asks twice before it is banked or sold. The
Salvage's "bank 5 finds" counts *finds*: not the starting kit or the stash gift (recorded with
the survivor), not a stack no bigger than the one they were handed, not ammo for their guns;
rows that count are tagged FIND while the step is on.

**Side jobs.** The bounty board holds three contracts at a time, drawn from twelve. They are
errands on the way, not a second copy of the roads: none asks for what a road step asks for.
Each has a minimum level (Yard Sale 6, Fence Line 8, Hostile Takeover 6, Big Game 5...), and the
board only offers what the survivor is up to: a new one sees Headhunter, Road Patrol and Stew
for the Wall.
Each is a place or a style: *Headhunter* (12 headshot kills), *Leg Breaker* (8 Runners), *Big
Game* (2 Brutes), *Shut Them Up* (3 Screamers), *Hostile Takeover* (3 Frozen Executives), *Road
Patrol* (10 kills in the open wastes), *Fence Line* (8 kills inside Camp Halberd), *Yard Sale*
(4 containers in Scrapjaw Yard), *Cabin Fever* (5 containers in Pinewood), *Night Shift* (6
containers after dark), *Eyes Up* (climb the Ranger Lookout), *Stew for the Wall* (cook 2
stews). They count as you play, are claimed at the board for XP, shards and an item, and a new
one is pinned up in its place.

**The cabins have ramps.** The Pinewood cabins stand on sloping ground, and their floors used to
be a ledge of up to half a metre in the doorway: the Hunter's Journal cabin could only be
entered with a jump. Each door now has a plank ramp down to the ground, and the journal's hit
box is the table top, not the sheet of paper.

**The bunk.** Sleeping from 17:30 or before 06:00 is a night's sleep (it heals, saves and
skips to 07:00, and it is what HAVEN's road asks for); earlier in the day it is a three-hour
rest, and the prompt says which ("Sleep till morning" / "Rest for 3 hours"). On
a siege night the bunk refuses from the evening warning until the siege has been fought: "The
horde comes at 22:00. No sleeping tonight."

### 30 seconds: the fight
Sprint, slide behind a car, mantle onto a bus, ADS and drop three runners with headshots.
Damage numbers pop, the last kill gets a heavy hit marker and a beat of hit-stop. Reload,
swap to the shotgun as the brute closes, melee the crawler at your feet. Every gunshot was
heard for 60 m.

### 5 minutes: the room
Clear a store in the neon mall. Loot shelves (rarity-colored beams show what's worth it).
Check the weight bar. Eat. Decide whether to push to the next store or back out while the
noise you made draws the mall in.

### 30–60 minutes: the expedition
Pick the next step on a road (or a side job off Haven's board: "Fence Line", "Night Shift"), check the clock
(night is coming), drive out. Park the buggy away from the target, because engines are loud.
Raid the Point of Interest. Survive the sudden horde rush that always comes once you feel
comfortable. Drive home over the bodies, bank the haul, cook, sleep through the night or go
out into it on purpose, because night loot is better.

### Session: the build
Level ups give skill points in three trees (Gunslinger, Survivor, Scavenger). Workbench
upgrades push your favorite gun's level up. Haven grows. Every third night is a **Siege**:
the horde comes for the walls and you defend them.

### Life: permadeath
When you die:
- The survivor is gone: name, level and skills go onto the **Memorial** wall.
- Your body stays where you died as a **Grave** with everything you carried.
- If you died **cursed** (Rot, Wolf, Vampire), you rise as a **Revenant**: a named, buffed
  version of your old self that guards your gear. Your new survivor has to kill you to get it back.
- Haven, its stash and its upgrades survive. So does what you learned.

That's the hook: *"My level-14 vampire died in the mall food court with a Legendary Moonshot.
My new level-1 mechanic is going to go get it."*

---

## 3. Gunplay & Movement

| System | Behavior |
|---|---|
| **Recoil** | Per-weapon pattern: vertical kick + horizontal drift + random jitter. ~70% recovers on a spring; ~30% stays as climb you pull down. Visual kick, roll and slide on the viewmodel. |
| **Handling** | ADS time, swap time, sprint-to-fire, reload (tactical vs. empty), sway (idle, move, cold-shiver), move speed while aiming. |
| **Weapon motion** | The first-person rig is all springs and eased keys, integrated in fixed sub-steps so it feels the same at any frame rate: the gun lags the look, leans into strafes, sinks on landing, dips on every footfall (the footstep sound and camera bob share one rhythm), lowers against walls and on ladders. Every reload is choreographed with the support hand: magazines come out and go in, empty reloads rack the action, the shotgun loads shell by shell and pumps the last, the .44 swings its cylinder and takes a speedloader, the LMG opens its cover and swaps the belt can, the crossbow is drawn by hand. Pump and bolt guns are worked between shots; casings fly when the action opens, and the sound lands on the frame the motion does. |
| **Spread** | Hip spread + per-shot bloom (Fortnite-style) shown by the dynamic crosshair. ADS nearly removes it. Moving and jumping widen it. |
| **Damage** | Falloff by range, headshot multiplier per class, crits shown as big yellow numbers. Level and rarity scale damage. |
| **Feedback** | Muzzle flash light, tracers, shells with physics, impact sparks/blood, hit marker (white/orange headshot/red kill), kill chime, hit-stop on heavy kills, trauma-based screen shake, FOV punch, controller rumble. |
| **Melee** | Dedicated button, any weapon. Swing arcs hit multiple targets on heavy weapons. Silent; triple damage on unaware targets. |
| **Throwables** | Frag, Molotov, Noisemaker (beeps to lure hordes, then explodes). |
| **Movement** | Sprint, slide (crouch while sprinting; momentum carries into slide-jumps), crouch, jump, mantle/vault, landing dip. Encumbrance slows you and blocks sprinting. |

### Controller (Xbox layout)
| Input | Action | Input | Action |
|---|---|---|---|
| LS / L3 | Move / Sprint (toggle) | RS / R3 | Look / Melee |
| LT / RT | Aim / Fire | LB / RB | Quick heal / Throw |
| A | Jump, mantle | B | Crouch, slide |
| X | Reload (tap) · Interact (hold) | Y | Swap weapon |
| D-pad ↑ | Flashlight / headlights | D-pad ↓ | Cycle throwable |
| View | Inventory/Skills/Quests | Menu | Pause |

**Aim assist** (pad only, toggleable): slowdown near targets, rotational tracking while
strafing, ADS snap to the nearest target in a cone, head bias when the reticle is close to a head.
**Look curve:** radial deadzone, exponential response, edge acceleration for fast 180s.

### Keyboard & mouse
WASD · Shift sprint · Space jump · C/Ctrl crouch/slide · LMB/RMB fire/aim · R reload ·
E interact · V/Mouse4 melee · 1/2/wheel swap · G throw · H heal · F light · Tab menus · Esc pause

---

## 4. Weapons & Loot

Classes: **Pistol, Revolver, SMG, Assault Rifle, Shotgun, DMR, Sniper, LMG, Crossbow** (silent
projectile). Melee: Knife, Machete, Nail Bat, Fire Axe, Sledgehammer.

**Rarity:** Common (white), Uncommon (green), Rare (blue), Epic (purple), Legendary (orange).
Higher rarity means more damage and more perks. Every item has a **level** (zone-scaled); the
workbench can raise it.

**Perks** (rolled, shown as name prefixes): Hushed (suppressed), Hungry (extended mag),
Snappy (fast reload), Steady (low recoil), Featherweight, Brutal, Leeching, Blazing (fire,
vampires hate it), Silvered (werewolves hate it), Keen (headshots), Twitchy (fire rate).
**Legendaries** have a unique effect: *Graveshaker* (explosive rounds), *Moonshot* (silver,
pierces), *Stake Driver* (vampire slayer), *Meat Grinder*, *Hornet Nest*, *Last Word*,
*Sunday Sermon*, *Chainsaw Choir*, *Widowmaker*.

Loot drops are physics objects with rarity-colored light beams (Rare and up light the ground
and chime as they land).

**Coming home richer.** The playtest that prompted this section picked up 105 things in 25
minutes, 104 of them Common or Uncommon and none Rare, and its survivor was still firing the
level-1 starter rifle at level 5. Four things now make gear move in the first twenty minutes:

- *A floor under the dice* (`ItemDB.pity_roll`, state kept with the survivor). Every container
  counts; the 5th of a life is guaranteed a piece of Uncommon gear if none has turned up, one
  between the 15th and 19th a Rare, and after that the floor comes round every 7th and every
  ~20th container that went by without one. Fridges, tills, shelves and medicine cabinets count
  but never pay a gun: the next real container does. Night and zone level still raise the odds.
- *Step-up rewards* on the first steps of each road (see the Roads).
- *Mags' shelf.* The first two rows are STEP UPS: a gun of the survivor's own class a grade and
  a level better, and the next body armor up (a helmet once the body slot is topped out), at
  0.7 of value capped at 85 + 30 per level: 115 shards at level 1, about one early pay-out and
  a few sales. If the survivor out-gears one, it is swapped for one that is a step up again.
  The rest of the gear is priced at 1.1 of value. A gun bought from Mags comes with a pack of
  its ammo and never sells back for more than half of what was paid. Ammunition is sold by the
  pack at 0.45 of value per round, never under 15 (9 mm x40 for 18, 5.56 x45 for 40, 12 gauge
  x12 for 16): it used to cost 1 to 6 shards a pack because a stack was priced as one round. Loose rounds sell
  for a quarter of value.
- *Trophies.* Deer, boar and werewolves leave antlers, tusks or a pelt (40, 35 and 80 shards at Mags') in the
  pack: a hunting trip is worth shards at Mags' as well as meat for the stove.

**A find is a moment.** Picking up a Rare or better piece raises a card of its own in the
rarity's colour (the piece large, name, level, its perk, and "BETTER THAN YOURS" when it is),
with its own chime; Epic and Legendary also raise a banner and play the fanfare. Any piece that
beats what is worn is tagged "UPGRADE" in the pickup feed.

---

## 5. Enemies

| Enemy | Role |
|---|---|
| **Walker** | "The grab." Unaware it shambles, stands, kneels feeding on a carcass or lies "dead" on the ground (and gets up when someone passes close). It is dim: it sees a walking survivor at 14 m by day, a creeping one at under 6, a running one at 21, half that in the dark. Noticing takes a second or more: it stops, the head comes round, it groans (walkers within 18 m turn toward the same place a beat later) and drifts over; out of its sight, its interest fades. Hunting, it shambles straight at what it can see and to the last place it saw them when it cannot, mills about there and gives up. At arm's reach it grabs: a 0.75 s tell (both arms flung up and wide), then it holds: movement cut to a fifth, a bite about once a second, and "[V] SHOVE IT OFF". A melee shove, a stagger, enough damage or killing it ends the hold, it lets go by itself after 4.5 s, and nothing can take hold again for 2 s. Crippled legs or health under 30% drop it to a crawler: prone, slow, silent, grabs ankles. |
| **Runner** | Sprints, the backbone of horde rushes. |
| **Brute** | Armored tank, heavy swings, knockback. |
| **Screamer** | Screams on sight and calls everything within 70 m. Kill it first. |
| **Bloater** | Explodes into a toxic cloud that spreads the Rot. Gas mask counters it. |
| **Goliath** | 4 m boss zombie. Ground slam, thrown debris. Lives in the mall atrium. |
| **The Gaunt** | SCP-style specimen: a giant pale thing that sprints on all fours toward **noise**. Blind. Stay quiet, stay crouched, stay out of its way. Lives in the Halberd lab and the mall sub-level; roams downtown at night. |
| **Werewolf** | Forest, at night. Fast, leaping. Bite → Lycanthropy. Weak to silver. |
| **Vampire** | Downtown and the mall, at night. Dash, life-drain. Bite → Vampirism. Weak to fire and stakes. |
| **Scrapjaws** | Borderlands-style raider gang. Gunners strafe and shoot; Psychos charge screaming with buzzaxes; King Gnasher runs the camp. They fight zombies too. |
| **Wildlife** | Mutant boar and deer: food for cooking. |

**How they think.** Every monster is in one of five stages: unaware (its own business), suspicious
(it noticed something and looks into the place, not the survivor), hunting (it acts on what it
knows: the survivor while it can see them, the last place it saw or heard them when it cannot),
searching (it got there and found nothing) and desperate (a one-time change when it is badly hurt).
Awareness builds over about one to three seconds with distance, light, stance and speed, and falls
out of sight; being shot or touched is instant. Monsters of one faction call to each other, and a
caller killed before its call gets out calls nobody. Each kind gets its own brain on this framework
(`scripts/MonsterBrain.gd`); the walker has one, the others still run the old shared brain until
theirs is written.

**Director:** keeps a population budget around the player, scales by time of day and zone,
and fires events:
- **Horde Rush**: once you've been calm for a while, a scream, then 16–38 zombies from one direction,
  gathered about 60 m out and kept on your trail until they arrive. Never during Day One, and
  not for five minutes after it: the first outing on the roads is not met by a rush.
- **Ambush at Last Chance Gas**: the first time a survivor turns over the mini-mart: one already
  inside, one at the door, two round the back, a runner down the road, and a second wave of two
  eight seconds later. Their level is the survivor's (capped at 4).
- **Wanderers**: psycho gangs stay out of the open wastes until the survivor is level 5; thawing
  executives and rogue Sentinels until level 7, and the executives come one at a time until level
  10. Downtown, Scrapjaw Yard and Camp Halberd have theirs from the start. An executive's eye beam
  is announced by 1.25 s of rising whine and a gold glare on its pendant.
- **Bosses keep to their arenas**: led out past twice their leash (at least 28 m) by a survivor who
  has left it too, a boss turns round, walks home and mends slowly while nobody fights it. The
  frozen and the sleeping do not wake to noise from beyond their own ground.
- **Haven's guards** shoot the dead out to 58 m from the gate towers; a round that would pass
  through the survivor on the way does them no harm.
- **The sleeping Gaunts** (mall sub-level, Black Site) only wake to noise when the survivor is
  within 60 m on the same floor and Day One is done, and only then does "SOMETHING HEARD YOU"
  show. A Sentinel's rocket on the parade ground used to carry through the floor and wake
  Specimen G-9 with the survivor still in Haven.
- **Siege**: every third night a horde hits Haven's walls. Guards on towers help.
- **Nightfall**: wolves, vampires and the Gaunt come out; density up, temperature down.

---

## 6. Survival

| Need | Effect |
|---|---|
| **Hunger / Thirst** | Drain over time (faster when sprinting/hot). Low = slower stamina, then damage. |
| **Temperature** | Body temp moves toward felt temperature: time of day, underground, water, fires, clothing warmth. Cold makes aim shake, then hypothermia. Heat burns thirst. |
| **Weight** | Every item has weight (ammo too). Over capacity = slower, no sprint, louder. Backpacks and skills raise capacity. |
| **Sickness** | Raw meat and dirty water can poison you. Antibiotics cure it. |
| **Radiation** | Hot zones near the crater and the lab. Rad-Flush clears it. |

**Cooking** at campfires and Haven's stove: raw meat/fish → cooked, dirty → clean water,
stew, pine tea (warms you). **Fishing** at the lake: cast, wait for the bite, react in time.

---

## 7. Curses (getting turned)

| Curse | Caught from | While incubating | Turned form | Cure |
|---|---|---|---|---|
| **The Rot** | Zombie bites, bloater gas | Fever, coughing, max HP drops | **Hollow**: zombies ignore you, huge melee and toughness, melee only, you slowly rot unless you eat raw meat | Antiviral (before turning) · Lazarus Serum (after) |
| **Lycanthropy** | Werewolf bites | Hunger spikes, vision flickers at night | **Wolf** (forced at night): claws, speed, leaps, regen; no guns; ravenous | Silverleaf Tincture (forest herb + clean water) |
| **Vampirism** | Vampire bites | Sun sensitivity grows | **Vampire**: sun burns (hoods/indoors protect), night vision, strength and drain-heal at night; normal food does nothing; you feed on blood | Sanguine Serum (Halberd lab) |

Each curse unlocks a fourth skill branch while you carry it.

**The first one is a story beat, not a silent death.** Nothing infects a survivor until Day One
is done (the mini-mart ambush used to start a hidden twelve-minute timer 76 seconds into the
game). After that, the first time each curse gets into a survivor's blood it starts at no more
than 10%, a bell rings, and the banner says what it is, how long is left and what cures it:
"A bite got through. About 20 minutes until it takes you. Mags sells an Antiviral Shot;
medicine cabinets hold them too." Until it is cured the cure is a job at the top of the
side-jobs plate ("INFECTED · THE ROT 12% / ANTIVIRAL SHOT · ~19 MIN LEFT / MAGS HAS ONE · OR A
PHARMACY", turning green with "IN YOUR PACK: USE IT"). The Rot now climbs at 0.075% a second
(about 20 minutes from a first bite, 17 from a later one). The Antiviral Shot costs 90 shards
at Mags' (it was 288); it is the first row of her shelf while the survivor is infected, and the
first one she ever hands over in a world is on the house. A medicine cabinet or lab cabinet
opened by an infected survivor who has no shot always holds one, and the Cure road pays one for
finding the Hunter's Journal. Dying cursed past 50% still raises a Revenant.

---

## 8. Progression

- **Level 1–30.** XP from kills (headshots and melee pay more), looting, discovering places,
  bounties, cooking and crafting, road steps, their milestones, and feats.
- **Levelling up is a moment.** The level slams in low in the view the instant it happens (it is
  not a notice waiting in the banner queue), the XP bar flares, the level readout thumps, and
  the line under it says what was earned and where to spend it ("+1 SKILL POINT [Tab] SPEND IT
  IN SKILLS"). A chip over the vitals drum ("2 SKILL POINTS TO SPEND") stays until they are.
- **Skill trees** (1–5 ranks each):
  - *Gunslinger*: Steady Hands, Quick Draw, Deadeye, Deep Pockets (mag), Adrenaline, Bullet Ballet
  - *Survivor*: Iron Gut, Thick Skin, Second Wind, Cardio, Antibodies, Last Stand
  - *Scavenger*: Pack Mule, Light Step, Lucky Find, Grease Monkey, Camp Chef, Silent Killer
- **Backgrounds** (pick per life): Soldier, Medic, Mechanic, Hunter, Drifter. Each has a
  different kit and a small edge, so every new life plays differently.

---

## 9. World

| Place | Level | What's there |
|---|---|---|
| **Haven** | 1 | Walled safe zone: trader, workbench, stove, stash, bed, bounty board, guards, your buggy. Gets sieged. |
| **Downtown Plaza** | 3–6 | A street grid of ~30 explorable buildings (apartments, offices, Hotel Lucerne, Mercy General, Precinct 9, KRIOT radio, shops), each with multiple floors, a stairwell, an abandoned elevator shaft, crawlable AC ducts and vent shafts with hidden ladders, breakable windows, boarded rooms and hidden loot on every floor. Skybridges and roof planks link neighbours; fire escapes climb the facades. Landmarks: St. Agnes church and bell tower, the Ash River cannery, the broken I-9 overpass, the riverfront. Vampires at night. |
| **Ash River & the valley** | — | A river runs out of the western mountains through Silver Lake and along downtown's riverfront (two bridges), then cuts a gorge through the eastern range. Rolling hills and ridged mountains wall the valley in. |
| **The Galleria (underground mall)** | 6–10 | Neon-lit dead mall under the plaza: stores, food court, atrium fountain, supermarket, pharmacy, gun store. Resource-rich and packed with zombies of every type. The Goliath. A sub-level where something crawls. |
| **Camp Halberd + Black Site** | 10–14 | Military base, then an underground lab: red emergency light, broken containment, the Gaunt, the best gear and the cures. |
| **Pinewood (forest & lake)** | 2–8 | Cabins, fishing, silverleaf, deer and boar. Werewolves at night. |
| **Scrapjaw Yard** | 5–9 | Raider camp of scrap walls, burning barrels, towers. King Gnasher. |
| **The Highway** | – | Wrecks, a gas station, fuel cans, and nowhere to hide from a horde. |

Day/night cycle: about 20 minutes per day. Night is colder, darker and louder with monsters,
and its loot tables are better.

---

## 10. Tech notes (Godot 4.7)

- Meshes, textures and normal maps are procedural; no imported art yet. This keeps iteration
  fast, and swapping in real models later is a content task, not a rewrite.
- Sound effects are samples generated with ElevenLabs text-to-sound from `tools/sfx_prompts.json`
  (`tools/gen_sfx.py`: onset-trimmed, loops crossfaded, loudness matched to the old synth so the mix
  holds). Frequent sounds have several takes played at random; `SFX.gd` still synthesizes any sound
  that has no sample.
- First-person weapons (`Viewmodels.gd`) are built from extruded side profiles, lathed parts and
  swept wire with a texture-free surface shader (rust, grime, scratches, worn edges from a
  vertex-colour edge mask). They render with their own field of view and near plane, get a fill
  light on their own render layer, merge static parts per material, and are cached as prototypes
  built during the loading screen. `ViewRig.gd` animates them; `scenes/GunDump.tscn` previews them.
- Static world geometry is **batched per material** into merged meshes to keep draw calls low.
- AI paths on per-region baked navmeshes (Haven, the road east of it and Last Chance Gas,
  downtown/mall, base, camp); open ground uses direct steering. Far AI is frozen; the director
  despawns stragglers. Horde rushes and the mini-mart ambush are kept on the survivor by the
  Director for their first 75 s (and steered straight at them off the mesh) so they always arrive.
- Persistence: `user://rt_world.json` (memorial, graves, Haven, stash, day) and
  `user://rt_survivor.json` (deleted on death). Autosaves on a timer, so no save-scumming.
- Dev switches: `RT_DEBUG_AUTOSTART=1`, `RT_DEBUG_GOD=1`, `RT_DEBUG_SPAWN=<poi>`,
  `RT_DEBUG_FPS=1`, `RT_DEBUG_SHOTS=1` (auto screenshots to `user://shots/`).

---

## 11. Build status

See the table at the end of `README.md` for what is playable in the current build and what
is next.
