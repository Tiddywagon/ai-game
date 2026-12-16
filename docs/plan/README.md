# Work plan

Working notes for the feature batch, now complete (the status table below). DESIGN.md stays the source of truth for how the game
behaves; these files say what is left to build and how the work is done, so the plan survives a fresh clone.

## Status

| Step | What | State |
|---|---|---|
| A1-A3, S1 | Scav and boss polish, factions and AI PMC squads, PMC roaming, Scav runs and karma | done |
| E1-E5 | Trader roster and levels, selling and restocks, barters, stash, LOADOUT screen and auto-equip | done |
| T0 | Baseline test suites in `tests/`: smoke, economy, gear, menu (the earlier suites lived outside the repo and were lost) | done |
| E6 | Quick Buy tab and loyalty prices: [E6_quick_buy.md](E6_quick_buy.md) (suite `tests/quickbuy_test.gd`) | done |
| E7 | Flea market: [E7_flea_market.md](E7_flea_market.md) (suite `tests/flea_test.gd`) | done |
| E8 | Hideout overhaul: [E8_hideout.md](E8_hideout.md) (suite `tests/hideout_test.gd`) | done |
| E9 | Faction perks: [E9_faction_perks.md](E9_faction_perks.md) (suite `tests/faction_perks_test.gd`) | done |
| E10 | Collectible figures, Collectors Shelf, set bonuses, Collector quests: [E10_figures.md](E10_figures.md) (suite `tests/figures_test.gd`) | done |
| E11 | Data-driven quest system (more objective types, unlocks, quest log, raid tracker): [E11_quests.md](E11_quests.md) (suite `tests/quests_test.gd`) | done |
| E12 | At least 60 quests across traders, maps, factions and bosses: [E12_quest_content.md](E12_quest_content.md) (suite `tests/quest_content_test.gd`) | done |
| E13 | Levels 1-60, skills that grow by use, lifetime stats, character screen: [E13_levels_skills.md](E13_levels_skills.md) (suite `tests/skills_test.gd`) | done |
| E14 | Daily and weekly operational tasks: [E14_operations.md](E14_operations.md) (suite `tests/operations_test.gd`) | done |
| E15 | Drip economy, cosmetic slot machine, skins, Cosmetics tab: [E15_drip_cosmetics.md](E15_drip_cosmetics.md) (suite `tests/cosmetics_test.gd`) | done |
| E16 | Scratch-off lottery tickets: [E16_lottery_tickets.md](E16_lottery_tickets.md) (suite `tests/lottery_test.gd`) | done |
| E17a | Twin-stick movement, dodge roll, projectiles, feedback, balance: [E17_twin_stick_combat.md](E17_twin_stick_combat.md) (suite `tests/combat_test.gd`) | done |
| E17b | Enemy bullet patterns, tells, enemy rolls, flippable cover: [E17_twin_stick_combat.md](E17_twin_stick_combat.md) (suite `tests/combat_test.gd`) | done |
| E18 | UI polish: one theme, menu order, rarity colours, HUD and compass, settings: [E18_ui_polish.md](E18_ui_polish.md) (suite `tests/ui_test.gd`, and `tests/menu_test.gd`) | done |
| E19a | Floor generator: room templates as scenes, room types and rules, minimap and floor map, debug regenerate: [E19_floor_descent.md](E19_floor_descent.md) (suite `tests/floors_test.gd`) | done |
| E19b | Run flow and extraction (7 s ring, conditional and hidden extracts, descend prompt, pressure, Scav floors 1-4, summary, stats, crash resume): [E19_floor_descent.md](E19_floor_descent.md) (suite `tests/floors_test.gd`, and `tests/menu_test.gd`) | done |
| E19c | Loot by depth, keys per tier, Supply / Treasure / Challenge / Wandering Trader content: [E19_floor_descent.md](E19_floor_descent.md) (suite `tests/floor_loot_test.gd`) | done |
| E19d | Quests, operations, POIs, bosses and the rest of the content on floors and themes; DESIGN §5 rewritten: [E19_floor_descent.md](E19_floor_descent.md) (suites `tests/floors_test.gd`, `tests/quests_test.gd`, `tests/quest_content_test.gd`, `tests/operations_test.gd`, and every suite the themes touched) | done |
| E19 | The floor descent (E19a-E19d): ENTER RAID always generates floors; the fixed maps are the Shooting Range's practice yard and test fixtures | done |
| E20 | Camera that never hides the player, enemies or bullets behind walls (cutaway / silhouettes); the fog of war removed: [E20_camera_no_fog.md](E20_camera_no_fog.md) (suites `tests/camera_test.gd`, `tests/floors_test.gd`) | done |
| E21a | Effect system (bullet behaviours, statuses, triggers) and 66 special weapons with own ammo pools, rarity by depth (pack 3.1d): [E21_special_weapons_relics_loot_rooms.md](E21_special_weapons_relics_loot_rooms.md) (suite `tests/special_weapons_test.gd`) | done |
| E21b | Relics, the Relic bar, extract conversion and trophies; synergies, SYNERGY! popup, Synergy Codex, hover highlight (pack 3.1e): [E21_special_weapons_relics_loot_rooms.md](E21_special_weapons_relics_loot_rooms.md) (suite `tests/relics_test.gd`) | done |
| E21c | Loot rooms 1-3 a floor: valuables and center chests, six chest tiers with per-floor odds, locks, mimic, cursed and pick-one-of-two twists, synergy weighting (pack 4.2c): [E21_special_weapons_relics_loot_rooms.md](E21_special_weapons_relics_loot_rooms.md) (suite `tests/loot_rooms_test.gd`) | done |
| E22a | Gungeon layout (new room shapes, multi-level rooms, short corridors), room-bounded camera that leans toward the cursor, Isaac-style top-right minimap, zoomable map, teleporters: [E22_rooms_isaac_gungeon.md](E22_rooms_isaac_gungeon.md) (suite `tests/rooms_test.gd`) | done |
| E22b | Combat rooms: door slam, spawn warnings, cleared sound; enemy waves as data; room-clear rewards; timed, no-reload and ambush trials: [E22_rooms_isaac_gungeon.md](E22_rooms_isaac_gungeon.md) (suite `tests/combat_rooms_test.gd`) | done |
| E22c | Exploding barrels, junk crates, flippable tables in every room, spike, fire, toxic and electric hazards by depth: [E22_rooms_isaac_gungeon.md](E22_rooms_isaac_gungeon.md) (suite `tests/props_hazards_test.gd`) | done |
| | **The first batch (through E9) is complete**: every step is done and no known bug is open | |

The tables the original requests referred to ("the 6 loadouts from the table", the barter table) never came
through, so their content is designed here; DESIGN.md says so where it matters. The exact wording of the flea
market and hideout requests is no longer available either: E7 and E8 are written from notes.

## Known bugs to fix

(Fixed earlier: auto-equip improving on a second run when a stash rig or backpack held rounds or meds, with E9.)
(Fixed with E13: the quest log's trader dropdown not following the filter, BEAR's last faction quest waiting on a
map with no scene, DESIGN §10's money model citing a suite that no longer existed.)
(Fixed with E14: the Raiders figure set's search speed also speeding up AI bots' searches; `figures_test` checks it.)
(Fixed with E15: money showing with two signs, "20,000 ₽" in reward lines and "RUB 165,000" elsewhere: one sign, "RUB",
through `UiFormat.money()` everywhere; `cosmetics_test` checks it.)
(Fixed with E19d: a Secret room's hidden extract showed its ring and label through the fog before the room was found;
it now shows only once the room is found, and the stairs' and trader stands' signs likewise; `floors_test` checks it.
No known bug is open.)


## Ground rules for every step

- Read the DESIGN.md sections the step touches first (it is large: grep for the section). When behaviour is
  added or changed, update DESIGN.md (the section, the §15 code map, a row at the end of §18 Changelog) and
  README.md where it describes the feature. Plain, concrete writing with the numbers given.
- Match the surrounding code: `##` doc comments, tabs, typed GDScript, static helper classes extending
  RefCounted, data in `data/` (JSON or .tres) read by a loader with a `problems()` check that runs when the items
  load. Tunable numbers go in data/config files, not literals.
- Saves: `scripts/autoload/save_manager.gd` `SAVE_VERSION` (25 now) and its comment block list every version.
  New saved state bumps it once per step, with `GameState.from_dict()` / `SaveManager.upgrade()` loading every
  older save without losing progress.
- Invariants that have bitten before: never lose or create items or rounds; a stack never exceeds its max stack
  (`ItemInstance.split_excess()` / `copy_stack()`); a magazine never holds more than its capacity
  (`trim_magazine()`); the secure container and its contents are never touched by bulk actions; nothing can be
  bought and sold on for a profit; the price shown is the price charged; a dialog over a screen keeps keyboard
  and controller focus inside it.
- Tests live in `tests/` (see tests/README.md). Each step adds a suite covering every clause of its plan file,
  first writing checks that pin down the existing behaviour it is about to change. `tests/run_all.sh` must pass
  in a single run before the step is called done; a failing check that looks unrelated gets its root cause
  found, not a re-run.
- Commit and push to the working branch at every green milestone (the code compiles, the suites that exist
  pass), not only at the end: the cloud machine can be reset at any time and only pushed work survives.
  Never commit temporary `_*.gd` copies in the project root. No pull requests unless asked.
- Screens get a screenshot (xvfb, opengl3) that is looked at before the step is done.
