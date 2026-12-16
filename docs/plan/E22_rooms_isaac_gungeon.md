# E22: Rooms that play like The Binding of Isaac and Enter the Gungeon

## The request

"Read DESIGN.md. Make rooms play like a mix of The Binding of Isaac and Enter the Gungeon, building on the
floor generator from 4.2. Layout: keep the room grid, but place rooms Gungeon-style: rooms of many sizes and
shapes (small arenas, long halls, big multi-level rooms, L-shapes) connected by short corridors, so the floor
feels like a connected dungeon rather than identical squares. Entering a combat room: the doors slam shut with
a sound and shake, enemies spawn with a short warning (a glowing marker before they appear), and doors only
open when every enemy is dead, with a 'room cleared' sound. Room-clear rewards (Isaac style): each cleared
combat room has a chance to drop a reward in the center: half or full heart, ammo, a key, roubles, a scratch
ticket, or a small chest, with better odds deeper. Camera (Gungeon style): it follows me and leans toward the
cursor, but stays within the current room's bounds, and pans smoothly through corridors. Add a top-right
minimap (Isaac style) with room icons for Start, Loot, Shop/Wandering Trader, Secret, Challenge, Extraction
and Boss, which reveals neighbouring rooms when I enter one; the full map (Tab or Map button) lets me zoom and
pan. Add Gungeon-style teleporters in about one in four rooms: once a room with one is cleared, I can
fast-travel between activated teleporters from the map, but never while enemies are alive. Every room has
destructible props (barrels that explode, crates with junk), flippable tables for cover, and environmental
hazards on deeper floors (spike traps, fire, toxic puddles, electrified floors). Add 'room challenge'
variants: a timed room, a room with no reloading, an ambush that spawns 2 waves. Keep everything data-driven
so I can add new room templates and enemy waves by adding files."

## Where things are now

All of this is in DESIGN §5 and §13.6.

**The layout** (`FloorGenerator`, `FloorPlan`, `FloorBuilder`, `RoomLibrary`, `rooms/<theme>/*.tscn` and
`rooms/common/*.tscn`):
- Rooms sit on a grid of 12 m cells.
- Footprints are 1×1, 2×1, 1×2, 2×2 and L.
- Neighbouring rooms are joined by a 2 m corridor with a 1.8 m doorway.
- There are 35 gray-box templates. A new template is a new scene file, no code.

**Combat rooms** (`FloorRoom`):
- They lock while you are inside with any of their enemies alive, and open when none is left. There is no
  slam sound, no shake and no "cleared" sound.
- Room enemies spawn quietly at their Enemy markers when you come into the room or a room next door.

**Flippable cover** (`FlipCover`) appears in rooms with a per-theme chance.

**Props** are plain shapes. Nothing in a room explodes or breaks apart, except a Secret room's cracked wall.

**Hazards:**
- There are no hazards in the rooms themselves.
- E21a's player-made hazards (fire trails, poison puddles) live in `Projectiles` and never hurt the player.

**The camera** (`TopDownCamera`):
- It follows the player at a fixed pitch.
- It has no lean toward the cursor (only a scope's `focus_offset`) and no room bounds.
- E20's cutaway keeps the player, enemies and bullets visible.

**The minimap and full map:**
- The minimap sits in the HUD's top left, 200 px.
- A room is "seen" when you stand in it, or within 7 m of an open doorway into it.
- The full map (`FloorMapOverlay`) is on M (`map_view`). It has no zoom or pan.
- The top right holds the floor and theme line and the extracts list.
- **Tab** is `toggle_inventory`.

**The Challenge room** (`FloorChallenge`): a red plate seals it for three waves. Its wave sizes are worked
out in code from `floor_loot.json` "challenge". There are no wave data files.

## Design calls to make (and write into DESIGN)

- **Tab:** Tab opens the inventory today, everywhere. Keep that, and make **holding Tab** (past a short
  threshold) show the full map for as long as it's held, Gungeon-style. M still toggles the map.
  - Tapping Tab must still open the inventory at once on release, or as now if you find a way without lag.
  - The controller has its own map button.
  - Write the choice, its threshold and the controller binding into DESIGN §17.1.
- **HUD:** the minimap moves to the top right, so the floor and extracts panel moves (under the minimap, or
  to the top left). Keep §13.9's fixed places tidy and readable at 1280×720.
- **Spawning:** Combat rooms spawn their enemies **when you enter** (warning markers first), not when you
  come next door. Loot rooms' light enemies and the AI PMCs can stay as they are; say which.
  - Room enemies that were never woken still count as alive for the "never while enemies are alive" rule
    only once their room is entered.
- **Naming:** the Challenge room type stays. The new **room challenge variants** (timed, no reloading,
  ambush) are variants of Combat rooms, under a name that doesn't clash with it (e.g. "trials"). Each one
  shows its rule on entry.
- **"Key"** in the rewards: say what it is. It could be the tier's key at one use, or E21c's lockpick, which
  opens a Military or Gilded center chest. On floors without a tier key, choose something useful.
- **"Heart":** this game has no hearts. A half heart and a full heart become two sizes of a health pickup in
  HP, spread as a med would spread it. Choose the HP and write it.
- **Multi-level rooms:** in a top-down shooter, use raised platforms and ramps or stairs, low enough that
  shots, cover, the cutaway and the AI still work across levels (rounds fly at gun height; say how a round
  fired from a platform meets someone below). Or drop multi-level if it can't be made to play well, and say
  why.
- **"Never while enemies are alive":** define it. For example: no enemy awake in your room, none hunting you,
  and no wave (pressure or trial) in progress.
- **Legendary table:** DESIGN §5.6's table must still meet its targets. Room-clear rewards and junk crates
  are their own rolls: say whether the table counts them, and regenerate it if they add loot it counts.

## E22a: Gungeon layout, camera, minimap and map, teleporters

**Shapes and corridors:**
- Keep the 12 m grid and every rule of §5.2:
  - Boss strictly farthest, with one door;
  - no extract next to the boss;
  - all rooms reachable;
  - Locked and Secret rooms as dead ends;
  - the loot room counts and placement;
  - seeds.
- Add room shapes:
  - small arenas;
  - long halls (3×1, 1×3);
  - big rooms (3×2, 2×3, 3×3), some multi-level (raised platforms with ramps);
  - L and other non-rectangular shapes (T, U if they work).
- Rooms are joined by short corridors, not only wall-to-wall: some neighbours sit a cell or more apart, with
  a narrow corridor (bends allowed) between them. Corridors are not rooms and don't count toward the room
  totals.
- Footprint weights, corridor lengths and how often rooms sit apart go in data (`floors.json` or a new
  file).
- New templates for the new shapes: at least one per shape per type that can use it, gray-box like the
  others, in `rooms/common/`. Some theme ones too where it helps.
- `RoomLibrary.problems()` learns the new footprints.
- `FloorPlan.to_text()` prints corridors and the new shapes.
- The generation budget (under 1.5 s with the bake) still holds on floors 1, 6 and 12.

**Camera:**
- It follows the player and leans toward the cursor: a share of the aim offset, with a cap in metres.
  Controller aim leans too.
- It stays inside the current room's bounds: the view's centre is clamped so it doesn't show much past the
  room's walls. A room smaller than the view is centred.
- In a corridor it pans smoothly from one room's bounds to the next, with no snap at doorways.
- Scopes, binoculars, the cutaway (E20), shake and the fixed maps keep working. The practice yard and fixed
  maps have no rooms, so they keep today's free follow.
- The numbers go in `data/config/camera.json`.

**Minimap (Isaac style), top right:**
- Room shapes drawn as on the grid, plus corridors.
- Icons for Start, Loot, Wandering Trader (shop), Secret, Challenge, Extraction and Boss, and the ones that
  exist today (loot room chest, supply, locked, landmark).
- **Entering a room reveals its neighbours**: their outline and icon, not their contents. Secret rooms stay
  hidden until found.
- The current room is highlighted.

**Full map** (M, or holding Tab):
- Zoom (mouse wheel or triggers) and pan (drag, or the right stick).
- It recentres on you.
- It shows teleporters, and lets you travel with them (below).

**Teleporters:**
- In about 1 in 4 rooms, never the Boss, Secret or Locked rooms (chance and exclusions in data). The Start
  room always has one, so travel can bring you back.
- One is **activated** when its room is cleared: a Combat room once its enemies are dead, any other room on
  entering.
- From the full map, pick an activated teleporter to travel to it: a short fade, then you arrive on its pad.
  This works only while no enemies are alive (the design call above). The map says why when it's refused.
- A teleporter is a pad with a glow; activated ones show on the minimap and map.
- Nothing is saved mid-floor, as today.

**Tests:** a new suite `tests/rooms_test.gd` (E22's suite) checks:
- shapes and corridors over many seeds, with every §5.2 rule;
- template data checks;
- the camera's bounds, lean and corridor pan, as numbers;
- the reveal rules;
- map zoom and pan;
- teleporter activation, travel and refusal;
- the generation budget.

## E22b: combat rooms, enemy waves, rewards, trials

**Entering a Combat room:**
- The doors **slam shut** with a synthesized slam and a camera shake.
- Enemies appear after a short warning: a glowing marker on the floor at each spawn point, for about 0.8 s
  (in data).
- The doors open only when every enemy is dead, with a **"room cleared"** sound and a short banner or flash.

**Enemy waves as data** (e.g. `data/waves/*.json`, read by a loader with `problems()`):
- A wave lists enemy profiles and counts, with the floors and themes it fits and a weight.
- Combat rooms (and the trials' extra waves, and the Challenge room if it fits cleanly) pick their enemies
  from these files, scaled by depth as §5.5's table does today.
- A new wave is a new file, no code.
- The §5.5 numbers (enemies per room by floor, the guard share) stay true, or the table is updated with the
  reasons.

**Room-clear rewards** (data, e.g. `data/config/room_rewards.json`):
- Each cleared Combat room has a chance to drop one reward at its centre: a small or big health pickup,
  ammo, a key, roubles, a scratch ticket or a small chest.
- The chance and the weights rise by floor.
- Seeded by the room, like all floor loot.
- Ammo means rounds for the gun in hand (or a canister for a special weapon).
- The small chest is a Wooden or Iron chest with 1-2 items. It sets E21b's `from_chest` mark.
- No profit loop: nothing a trader sells is cheaper than what it sells for.

**Room challenge variants ("trials")** on Combat rooms, with chances by floor in data:
- **Timed:** clear it within N seconds for a bonus reward. Failing gives no bonus (and maybe a penalty: your
  call).
- **No reloading:** reloads are blocked while it's locked. A special weapon's pool counts as its magazine,
  or say otherwise.
- **Ambush:** a second wave spawns when the first is dead.

Each trial shows its rule when the doors slam, with a timer for the timed one, and gives a better reward
when beaten.

**Tests:** the same suite (or a second one, `tests/combat_rooms_test.gd`) checks:
- the slam and the lock;
- spawn markers before enemies;
- open on the last kill;
- the cleared sound fires;
- wave data and depth scaling;
- reward odds per floor and seeding;
- each trial's rule and reward;
- the §5.5 table.

## E22c: props and hazards

**Destructible props in every room** (placed from template markers, or added by the builder where a
template has none; data says how many):
- **Exploding barrels:** they take damage from rounds and blasts and explode (radius and damage in data,
  hurting anyone including the player). They chain to nearby barrels. They show a warning before they go
  (a fuse flash).
- **Junk crates:** they break from damage and drop a little junk (a seeded roll from a junk table).

**Flippable tables in every room:** extend today's per-theme chance so every room except Secret and Boss
has at least one table or crate to flip (data).

**Environmental hazards from deeper floors** (which floors, how many per room, and their numbers in data):
- **Spike traps:** they cycle up and down with a tell.
- **Fire:** patches that burn (E21a's burn status).
- **Toxic puddles:** poison.
- **Electrified floors:** shock, on a cycle with a hum and a spark tell.

Hazards hurt everyone who stands in them, the player and the AI alike, and the AI avoids them where it can.
They are drawn as E21a's hazards are, readable from the top-down camera and through the cutaway. Reuse
`StatusEffects`.

**Data-driven:** prop and hazard kinds are data, and templates can place them with markers (e.g.
`Barrel`, `JunkCrate`, `Hazard_<kind>`). New kinds are files, not code, where that's practical.

**Budget:** many barrels and hazards must not break the projectile budget or the generation budget.
Measure them.

**Tests:** barrels explode and chain, crates break and drop junk, every room has its props and tables,
hazards appear only from their floors, each hazard applies its status on its cycle, the AI avoids them,
the player's own rounds can set off barrels, and the budgets hold.

**Carried over from E22a and E22b** (found while verifying them; fix in this step):
- **The player under the HUD.** In a big room's corner the player can sit under the bottom-left body
  panel (E22b's timed-trial shots on floor 6 show them at about x 260, y 770 of 1920×1080).
  - `FloorLevel.clamp_view` keeps you inside camera.json rooms `keep_on_screen` with a rectangle on the
    ground from `TopDownCamera.ground_view`. Its width is worked out at the screen's middle, so with the
    camera's pitch the rectangle's near (lower) corners land further out on screen than the share says.
  - Fix it on screen: wherever the room's clamp puts the view, you stay inside a safe area that is both
    within `keep_on_screen` and clear of the HUD's fixed panels (§13.9), at every resolution the HUD
    supports and through a scope's pull-out. Pin it with a check in camera_test or rooms_test that walks
    the player into each corner of a big room and projects them onto the screen.
- **The locked door's "NEEDS: … KEY" label** (`Door`, `_key_label`) is drawn in large red text over the
  bottom-left HUD panel when the door is near the screen's bottom. Keep it readable and off the HUD
  panels (smaller, clamped, or shown only near the door).
- **AI PMCs can start inside a Combat room.** Start them outside Combat rooms (they don't hold its doors),
  or say in DESIGN why not.
- **Rewards and spawn spots:** a room's reward lands at its centre, and E22b's extra spawn spots use each
  cell's middle. Props and hazards keep clear of both, of teleporter pads (`builder.teleporters`), ramps,
  doorway clear zones and the 1.8 m corridors; spawn markers and rewards never land in a hazard.
- **The Legendary table** (§5.6): regenerate it if junk crates add loot it counts, or say why they don't.

## Every step

- Follow docs/plan/README.md's ground rules:
  - DESIGN.md first and updated (§5, §13.6, §13.9, §15, §16, §17.1, §18);
  - data in files with `problems()`;
  - seeded rolls;
  - the save version only for new saved state;
  - pin current behaviour with checks before changing it;
  - screenshots, looked at, under xvfb with opengl3;
  - `tests/run_all.sh` green in one run;
  - frequent pushes.
- Screenshots:
  - E22a: several floors showing the new shapes, corridors and a multi-level room; the camera at a room
    edge; the minimap; the zoomed map; teleporting.
  - E22b: the slam, the spawn markers, the cleared banner, a reward, each trial.
  - E22c: a barrel blast and chain, a broken crate, each hazard, and a busy deep room.
