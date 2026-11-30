# E19: Floor-based descent replaces fixed-map raids

Four parts, in order: **E19a** the generator, rooms and maps; **E19b** the run flow and extraction; **E19c** loot
by depth, keys and the special rooms' content; **E19d** quests, operations and the rest of the content on floors,
DESIGN §5 rewritten.

## The requests (verbatim)

1. "Replace the fixed-map raid system with a floor-based descent and update DESIGN.md. From the menu: Enter Raid >
   pick PMC or Scav run > loadout check > start on Floor 1. Each floor is a randomly generated set of rooms (see
   4.2). To go down, I must defeat the floor's boss, which opens the stairs/elevator to the next floor. Before
   descending I can instead walk into an extraction room on the current floor to end the raid. Outcomes:
   Extracted (keep everything, back to the hideout), Killed (lose everything except the secure container and
   insured items). Remove the raid timer and use a soft pressure instead: if I stay on a floor too long (about
   8-10 minutes), stronger enemy waves start spawning in cleared rooms. Track the deepest floor reached as a stat.
   Scav runs start on a random floor from 1-4 with free gear. Show a raid summary with floors cleared, kills,
   bosses, loot value and XP. Save the run's seed so a crash can't be abused to re-roll floors."
2. "Build a procedural floor generator. A floor is a grid of rooms (about 8-12 rooms on floor 1, growing to 18-22
   by floor 12), connected by doors, starting from a Start room. Each room is a hand-built 3D room template
   (gray-box for now) picked from a pool for the floor's theme, so I can add more templates later without code;
   rooms can be different sizes (1x1, 2x1, 2x2, L-shaped). Room types: Start, Combat (enemies; doors lock until
   all are dead, like Isaac), Loot (containers and loose loot, light enemies), Treasure (one guaranteed
   high-rarity chest), Locked Key Room (needs a key, see 4.3), Supply (food, ammo and meds), Wandering Trader (a
   trader NPC who buys, sells and barters at a markup), Secret (hidden behind a destructible wall, hinted by
   cracks), Challenge (optional extra-hard wave fight for a big reward), Extraction (see 4.2a), and Boss. Rules:
   the Boss room is always the farthest room from Start, the Extraction room is never next to the Boss room, and
   every room must be reachable. Combat rooms spawn enemies from the floor's enemy pool scaled by depth. Add a
   minimap in the corner (unexplored rooms hidden, room icons revealed when seen) and a full-floor map on the Map
   button. Use a seed for generation and add a debug option to regenerate a floor and print the room layout."
3. "Every floor has 1-3 extraction rooms placed by the generator: one Always-open extract on every floor (usually
   a few rooms away from Start), plus up to two extra extracts that roll per floor: a Conditional extract (pay
   roubles, need a specific item, or turn on a power switch in another room) or a Hidden extract inside a Secret
   room. Extraction rooms show on the minimap once found. Standing in the extract zone starts a 7-second
   countdown with a progress ring that resets if I leave or take damage. When it finishes, play an extraction
   sound, fade out, show the raid summary, and return me to the hideout with all loot, gear, quest progress and
   found-in-raid status saved. Once the floor boss is dead, the boss room also gets a 'descend' exit next to the
   stairs so I can choose to extract or go deeper. Show a clear prompt before descending: 'Descend to Floor N?
   Loot quality rises, but so does danger.'"
4. "Make loot depend on floor depth instead of map. Each floor tier has a loot multiplier for Rare-and-above rolls
   (floors 1-2 x1.0, 3-4 x1.3, 5-6 x1.6, 7-8 x2.0, 9-10 x2.5, 11-12 x3.0), applied on top of the container and
   room-type multipliers. Legendary items should be nearly impossible on floors 1-4, rare on 5-8, and realistic on
   9-12. Room types bias loot: Treasure rooms roll at least Rare, Locked rooms at least Ultra Rare, Secret rooms
   have a small Legendary chance on any floor. Each floor theme also biases item groups (Foundry: hardware and
   tools, Pinewood: weapons and food, Bayside: jewelry and meds, Megamall: electronics and tech, Lab Zero: stims,
   intel and top-tier gear). Random floor events (an airdrop room, a weapon cache that opens mid-floor) can appear
   from floor 3 down. Add a debug overlay that shows each room's loot rolls so I can check balance."
5. "Keep keys and keycards as items with limited uses, now tied to floors. Locked Key Rooms only generate on
   certain floors (floor 4, 6, 7-8, 9-10 and every Lab Zero floor), and each key opens one floor tier's locked
   rooms (e.g. 'Foundry Office Key' works on floors 3-4, 'Bayside Villa Key' on 7-8, 'Lab Zero Keycard' on
   11-12). Keys are found in raid, dropped by bosses, sold by traders at higher loyalty, or rewarded by quests.
   Locked rooms hold better loot (at least Ultra Rare rolls plus the floor multiplier) and sometimes a guaranteed
   figure, valuable or stim. A locked door shows which key it needs on the minimap and when I walk up to it. Lab
   Zero floors (11-12) can only be entered if I carry a Lab Zero Keycard when I descend from floor 10; it's
   consumed on entry."
6. "Add insurance: before raid I can pay a trader to insure items; if I die and nobody takes them, they're
   returned to my stash after 1-2 real minutes (game time 24h). Add a secure container slot with a small grid
   that is never lost on death; bigger versions are hideout or quest rewards." — **Already built** (DESIGN §2:
   insurers Bulat and Doc Vera, 24–48 game hours = 1–2 real minutes, items taken off your body by nearby AI; the
   secure container slot, Alpha 2×2 starter, Beta from the Workbench, Gamma/Kappa/Omega from quests). Keep it
   working through the floors (E19b): the "taken" roll counts hostile AI near your body on the floor.

The numbers the user refers to ("see 4.2", "4.2a", "4.3") are from their own outline; DESIGN's §4.2 is Scav Waves
and nothing in DESIGN described generated rooms, so the generator is designed here and DESIGN says so.

## Design calls made here (write each into DESIGN; every number in config)

- **Twelve floors in six tiers, one theme per tier**: floors 1–2 **Customs Yard** (the starter theme; the old Test
  Yard and Customs Yard content goes here), 3–4 **Foundry** (was Factory), 5–6 **Pinewood** (was Woodland), 7–8
  **Bayside** (was Shoreline Resort), 9–10 **Megamall** (new), 11–12 **Lab Zero**. Floor 12 is the bottom: its boss
  room has only an extract. Bosses by theme: Customs Krane, Foundry Matvei, Pinewood Leshy, Bayside Reyes,
  Megamall Varga, Lab Zero Varn. The theme rename touches items, quests, POIs and texts (E19d).
- **Rooms per floor**: 8–12 on floor 1 growing evenly to 18–22 on floor 12 (seeded within the range).
- **Room templates are scenes**: gray-box `.tscn` files in `rooms/<theme>/` (and `rooms/common/` for any theme),
  each with a small `RoomTemplate` root script holding its footprint on the room grid (1×1, 2×1, 1×2, 2×2,
  L-shaped), door sockets on its edges, the room types it can serve, a weight, and marker nodes for spawns
  (enemies, containers, loose loot, the trader, the chest, the boss, the stairs, the extract zone, the power
  switch, cracks for secret walls). The generator scans the folders at start: a new template is a new file, no
  code. Gray-box look with a theme tint and a few theme props; original visuals.
- **Layout**: rooms on a grid from the Start room; doors where sockets meet; **Boss is the farthest room from Start
  (graph distance)**; the stairs/elevator sit in the boss room, sealed until the boss and guards are dead, and the
  boss room then also opens an extract next to them; **no Extraction room next to the Boss room**; every room
  reachable (Secret rooms through their destructible wall, Locked rooms through their locked door). Room mix by
  floor in config: Combat most; Loot; one Supply; Treasure on most floors; a Wandering Trader on some floors;
  Secret on some; Challenge from floor 2 on some; Locked Key Rooms only on floors 4, 6, 7–8, 9–10, 11–12.
- **Room behaviour**: Combat rooms lock their doors when you enter until every enemy in them is dead; enemies
  come from the floor's enemy pool (Scavs, AI PMCs, guards) scaled by depth. Loot rooms: containers and loose
  loot, light enemies. Challenge rooms: optional; stepping onto the challenge plate locks the room for wave
  fights much harder than the floor, then a big reward chest. Secret rooms: a wall with cracks you break with
  enough damage (rounds, melee, a grenade). Locked rooms: a door that needs the tier's key (one use taken).
- **Extraction**: 1–3 per floor: one Always-open extract a few rooms from Start; up to two extras per floor, each
  rolled: Conditional (pay roubles; hand over or carry a named item; or a power switch in another room) or
  Hidden (inside a Secret room). Standing in the zone runs a **7-second countdown with a progress ring**, reset
  by leaving or taking damage; then an extraction sound, a fade, the raid summary and the hideout. Before
  descending, a prompt: **"Descend to Floor N? Loot quality rises, but so does danger."**
- **No timer, soft pressure**: after about 8 minutes on a floor a warning, from about 9 minutes stronger waves
  spawn out of sight in rooms you cleared, growing each wave; a new floor resets it. Time of day and weather
  are rolled per run. Outcomes are Extracted and Killed (no MIA); Run Through stays as it is.
- **Seeds and crashes**: the run's seed is saved before floor 1 is built; every floor's layout, rooms, spawns and
  container rolls come from (seed, floor). The profile saves at every floor entry (the run and the gear you
  carry then). After a crash or a closed game mid-run the next start offers RESUME (that floor's arrival point,
  the gear you entered it with, the same floor) or ABANDON (counts as Killed; the insurance "taken" roll uses
  only its base chance).
- **Scav runs** start on a seeded random floor 1–4 with the free Scav kit, karma and cooldown as now.
- **Loot by depth**: the tier multipliers above on Rare-and-above rolls, on top of the container and room-type
  multipliers; room minimums (Treasure ≥ Rare, Locked ≥ Ultra Rare plus sometimes a guaranteed figure, valuable
  or stim, Secret a small Legendary chance on any floor); theme item-group bias (Customs: starter barter goods and
  ammo, designed here; the others as the request says); Legendary targets checked by a seeded simulation in a
  suite (designed here: e.g. under 1 Legendary in 200 floors on 1–4, a few per 100 floors on 5–8, about one
  every few floors on 9–12, written as a generated table). Floor events from floor 3: an airdrop room, a weapon
  cache that opens mid-floor (the existing raid events, moved onto floors).
- **Keys per tier**: one key item per tier with locked rooms (Foundry Office Key 3–4, a Pinewood key 5–6, Bayside
  Villa Key 7–8, a Megamall key 9–10, Lab Zero Keycard 11–12), limited uses; found in raid (deeper tiers' keys
  rarer), dropped by bosses (a chance at the next tier's key), sold by traders at high loyalty, quest rewards.
  Entering floor 11 takes one whole Lab Zero Keycard; opening a Lab Zero locked room takes a use of another.
  Old map keys are converted or retired in the save upgrade (E19d).
- **Old fixed maps**: ENTER RAID always generates; the hand-built Test Yard and Factory scenes stay as the
  Shooting Range / practice level and as test fixtures.

## E19a: generator, rooms, maps

`data/config/floors.json` (tiers, themes, room counts, room mix by floor, depth scaling of enemies, pressure and
extraction numbers for E19b) with `problems()`; `RoomTemplate` and gray-box templates for every theme and room
type and size (enough variety: several per type across sizes, including L-shaped); `FloorGenerator` (seed, floor,
side) → layout data (pure, testable) → built level (world nodes, doors, the combat lock, secret walls with cracks,
locked doors showing their key, the sealed stairs with the post-boss extract, extract zones by kind, the power
switch, spawn markers, the runtime navmesh bake) that `RaidController` can run; a generation time budget. The
**minimap** (corner, unexplored rooms hidden, icons revealed when seen, locked doors with their key) and the
**full-floor map** on the Map button (replacing the fixed-map overlay in raids); compass markers for found
extracts and the stairs. **Debug**: regenerate the floor (a key and a command-line flag with seed and floor) and
print the room layout as text. Tests (`tests/floors_test.gd`): determinism, room counts by floor, every rule
above (boss farthest, no extraction next to boss, all reachable, locked rooms only on their floors, 1–3 extracts,
the always-open one), templates loaded from folders (a new template file is picked up), the combat lock, secret
wall, locked door, the time budget, broken data. Screenshots of a floor of each theme, the minimap and the map.

## E19b: run flow and extraction

ENTER RAID > PMC / Scav > loadout check (insurance there as now) > floor 1 (Scav 1–4). The 7-second ring
countdown (reset on leaving or damage), sound, fade, summary, hideout, everything saved; conditional and hidden
extracts working; the post-boss extract and the descend prompt; descending with a short transition and a save
at floor entry; death outcome with the secure container and insurance; no timer, the soft pressure; HUD floor
number and pressure mark; stats (deepest floor PMC and Scav, floors cleared, bosses); the summary (floors
cleared, deepest floor, kills, bosses, loot value, XP); crash RESUME / ABANDON; save version bump. Tests for each.

## E19c: loot by depth, keys, special rooms

The tier multipliers and room minimums, theme bias, floor events from floor 3, the loot debug overlay; the key
items, their sources, locked rooms' loot and guaranteed extras, the Lab Zero Keycard on descending to floor 11;
Supply, Treasure and Challenge contents and rewards; the Wandering Trader NPC (buys, sells, barters at a markup
from data; a markup that never allows a resale profit). Tests: the seeded Legendary simulation table, minimums,
bias, keys, the trader's prices.

## E19d: content on floors

Quests, operations, POIs, quest spots, exploration XP, extract conditions, bosses per theme, AI PMC numbers per
floor, flippable cover counts and figure drops move onto floors and themes (map objectives become themes;
landmark rooms carry the POIs and quest spots; "Map not open yet" goes; operations roll for tiers you can
reach); the theme renames; old keys converted; DESIGN §2, §4, §5 rewritten as Floors, §11, §15, §16, §18; README;
every suite updated where raids or maps changed, saying why; E19 marked done in docs/plan/README.md.
