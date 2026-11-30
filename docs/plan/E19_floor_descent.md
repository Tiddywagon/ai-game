# E19: Floor-based descent replaces fixed-map raids (E19a generator, E19b run flow, E19c content)

Request: "Replace the fixed-map raid system with a floor-based descent and update DESIGN.md. From the menu: Enter
Raid > pick PMC or Scav run > loadout check > start on Floor 1. Each floor is a randomly generated set of rooms
(see 4.2). To go down, I must defeat the floor's boss, which opens the stairs/elevator to the next floor. Before
descending I can instead walk into an extraction room on the current floor to end the raid. Outcomes: Extracted
(keep everything, back to the hideout), Killed (lose everything except the secure container and insured items).
Remove the raid timer and use a soft pressure instead: if I stay on a floor too long (about 8-10 minutes),
stronger enemy waves start spawning in cleared rooms. Track the deepest floor reached as a stat. Scav runs start
on a random floor from 1-4 with free gear. Show a raid summary with floors cleared, kills, bosses, loot value and
XP. Save the run's seed so a crash can't be abused to re-roll floors."

"See 4.2": DESIGN §4.2 is Scav Waves and nothing in DESIGN describes generated rooms, so the generator is designed
here (DESIGN says so); the old waves are replaced by the floor pressure below.

What exists: two hand-built map scenes (`maps/test_level.tscn` for Test Yard, `maps/factory.tscn`) made of world
nodes (`scripts/world/`: CoverBox, Door, LootBox, LootZone, ExtractZone, PointOfInterest, FlipCover, FloorSlab,
Stairs, Lever, PowerSwitch, DarkZone, BossSpawn, MapLabel), `MapInfo` resources in `data/maps/` for six maps (four
without scenes), `RaidLevel` / `RaidController` / `RaidOutcome` / `RaidEvents` / `QuestRaid` / `ScavRuns`
(`scripts/raid/`, `scripts/maps/`), `MapLayout` and the map overlay, extracts (`data/config/extracts.json`), points
of interest (`pois.json`), quest spots (`quest_spots.json`), bosses (`bosses.json`), AI PMC budgets
(`pmc_ai.json`), runtime navmesh baking (FlipCover is placed after it), the raid result screen, stats.

## Design calls made here (write each into DESIGN)

- **Themes by depth**: the six maps become floor themes, each a band of floors with its own look, room kit,
  loot, enemies and boss: floors 1–2 Test Yard (yard), 3–4 Factory, 5–6 Customs Yard, 7–8 Woodland (outdoor
  rooms: clearings joined by paths), 9–10 Shoreline Resort, 11 and deeper Lab Zero (endless, getting harder). The
  elevator down to floor 11 needs a Lab Zero access keycard (used up), as Lab Zero did; without one the floor-10
  boss still opens nothing deeper and you extract. Bands and every number below live in config
  (`data/config/floors.json`).
- **A floor**: about 8–14 rooms (growing a little with depth) on a grid, joined by corridors and doors, every room
  reachable: a start room (where you arrive by stairs or elevator; on floor 1 the entrance), combat rooms, loot
  rooms, landmark rooms (the theme's points of interest and quest spots, so quests and exploration keep working),
  at least one extraction room (more on some floors; some extraction rooms carry the old extract conditions:
  pay, flare, key, power, no backpack), the boss room (the theme's boss and guards, an arena sized for patterns),
  and the stairs/elevator room behind it, sealed until the floor boss is dead. Each room comes from data-driven
  room templates per theme (size, exits, walls, cover, flippable cover, containers from loot tables, enemy and
  loot spawns, lights), so the generator only places and connects them.
- **Depth scaling**: enemy count, the AI PMC gear tier, Scav weapons, boss health and guards, and loot rarity
  weights rise with the floor number (a table in config, generated into DESIGN and checked by a suite).
- **No timer, soft pressure**: no raid clock. After about 8 minutes on a floor a warning ("Something is moving
  through the cleared rooms"), from about 9 minutes stronger waves spawn in rooms you cleared (no living enemy
  left, visited) and out of sight, growing every wave; leaving the floor resets it. Time-of-day and weather are
  rolled per run. Energy, hydration and effects keep running in real time. Old timer rules (raid length, Scav
  fast-forward, "late" AI PMCs, the time-based raid events) are replaced or tied to floor time (designed here).
- **Extracting**: walk into an extraction room and stay for a short countdown (config; leaving cancels).
  Outcomes are Extracted and Killed only (no MIA without a timer); the Run Through rule stays as it is.
- **Seeds and crashes**: a run's seed is saved on the profile before floor 1 is built; every floor's layout,
  spawns and container rolls come from (seed, floor), so nothing re-rolls. The profile saves at every floor
  entry (the run's state and the gear you carry then). After a crash or a closed game mid-run, the next start
  offers RESUME (back at that floor's arrival point with the gear you entered it with; the same floor; what you
  took on it before the crash is gone) or ABANDON (counts as Killed).
- **Scav runs**: start on a random floor from 1 to 4 (seeded by the run), with the free Scav kit, karma and
  cooldown as now, and the same descent rules.
- **Old fixed maps**: ENTER RAID always generates. The two hand-built scenes stay only as the Shooting Range /
  practice level and as test fixtures.

## E19a: the floor generator

- `data/config/floors.json` (bands, scaling table, floor size, pressure, extraction, room mix) and room templates
  per theme (`data/floors/<theme>/*.json` or similar) with loaders and `problems()`.
- `FloorGenerator`: (seed, floor, side) → a floor built from world nodes in a scene: rooms, corridors, doors,
  cover, flippable cover, containers, lights, the boss room and sealed stairs/elevator, extraction rooms,
  landmark rooms (guaranteeing the ones active quests need on that theme), enemy and AI PMC spawns, then the
  navmesh baked at runtime. Each theme has a recognisable look (floor and wall colours, props) with original
  visuals. Generation time budget (designed here, e.g. under 1.5 s including the bake at the fixed 60 fps in
  the headless tests) checked by a suite.
- `MapLayout` and the map overlay read a generated floor (rooms you've seen, extraction rooms and stairs once
  found); the HUD compass marks known extraction rooms and the stairs.
- Tests (`tests/floors_test.gd`): the same (seed, floor) builds the same floor and different seeds differ; every
  room reachable on the navmesh; exactly one boss room, a sealed exit that opens when the boss and guards die,
  at least one extraction room reachable from the start without passing the boss room; themes by depth; depth
  scaling; container rolls seeded; the time budget; broken data copies. Screenshots of a floor of each theme
  from above, looked at and fixed.

## E19b: the run flow

- ENTER RAID > PMC or Scav > the loadout check (the existing raid setup's gear screen) > floor 1 (Scav: floor
  1–4). Descending: the opened stairs/elevator take you to the next floor (a short transition), the floor
  counter in the HUD, a save at floor entry. Extracting and dying as above; insurance, the secure container,
  FIR, Run Through, Scav karma and kit unchanged.
- Soft pressure waves per floor; HUD shows the floor number and, once pressure starts, a subtle pressure mark (no
  countdown).
- Stats: deepest floor reached (PMC and Scav), floors cleared, bosses killed; the character screen shows them.
- The raid summary: floors cleared, deepest floor, kills, bosses, loot value, XP (and what it already shows).
- Crash RESUME / ABANDON on the main menu; save version bump with an upgrade.
- Tests (`tests/floors_test.gd` and `menu_test`): the menu flow, descending after the boss, sealed before it,
  extraction and death outcomes (keep everything / lose all but secure and insured), pressure timing and waves
  in cleared rooms only, Scav start floors 1–4 seeded, the summary numbers, the stat, the save round trip, a
  simulated crash resuming the same floor (no re-roll) and ABANDON as Killed.

## E19c: content on floors

- Quests, operations and their objectives that name maps now name themes (kill on Factory = on Factory floors;
  extract from Woodland = extract from a Woodland floor; visit, place and mark use the landmark rooms); the 37
  quests waiting on maps without scenes become playable; "Map not open yet" goes. Operations roll tasks for
  themes you can reach (by your deepest floor, designed here). Points of interest, exploration XP, raid events,
  extract conditions, the Lab Zero keycard, bosses per theme, AI PMC budgets per floor, flippable cover counts
  and figure drops move onto floors.
- DESIGN §2 (core loop), §4 (waves → pressure), §5 rewritten as Floors (themes table, generator, extraction,
  pressure, crash rule), §11, §15, §16 (Enter Raid flow, the summary), §18; README. Every suite updated where
  raids or maps changed, saying why. E19 marked done in docs/plan/README.md.
