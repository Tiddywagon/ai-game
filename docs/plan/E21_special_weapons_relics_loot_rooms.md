# E21: Special weapons, relics and synergies, loot rooms and chest tiers

Source: the user's prompt pack ("How to Extract: Prompt Pack"), sections **3.1d** (Gungeon-style special
weapons), **3.1e** (bonus items: relics and synergies) and **4.2c** (loot rooms and chests), with the line in
**4.2** that now reads "Treasure/Loot Room (1-3 per floor, with a valuables chest and a center weapon/relic
chest, see 4.2c)". Request: "Use this pack and add any changes found". Every other section of the pack is
already in the game (E1-E20); these three were added to the pack later and nothing of them exists yet (no
relic, special weapon, chest tier, mimic or synergy anywhere in DESIGN, data or scripts).

The pack's tables are copied below so the plan survives without the doc. Three steps, in order, each green
and pushed before the next starts: **E21a** (the effect system and special weapons), **E21b** (relics and
synergies, built on E21a's effects), **E21c** (loot rooms and chest tiers, which hand out both).

## The shared rarity odds (3.1d, used by special weapons, relics and center chests)

Every rarity can drop on every floor; higher ones are much rarer early. Odds for one special weapon or relic
roll, before chest tier and room type multipliers:

| Floors | Common | Uncommon | Rare | Ultra Rare | Epic | Legendary |
|---|---|---|---|---|---|---|
| 1-2 | 60% | 30% | 8% | 1.5% | 0.45% | 0.05% |
| 3-4 | 48% | 32% | 14% | 4% | 1.6% | 0.4% |
| 5-6 | 35% | 32% | 20% | 9% | 3.2% | 0.8% |
| 7-8 | 25% | 28% | 25% | 14% | 6.5% | 1.5% |
| 9-10 | 18% | 24% | 26% | 18% | 10.5% | 3.5% |
| 11-12 | 12% | 20% | 26% | 22% | 14% | 6% |

In a data file (e.g. `data/config/special_odds.json`), read by one loader with a `problems()` check (rows
cover floors 1 to the bottom floor, each sums to 100%). These rolls are their own, like figures and lottery
tickets: they don't count in DESIGN §5.6's Legendary table, and the table says so.

## E21a: the effect system and special weapons

### The effect system

Special weapons carry **effect modules** defined in data. E21b's relics and synergies use the same modules,
so build them once, in one place, to stack and combine on any weapon:

- **Bullet behaviours:** bounce (off walls, n times), pierce (through bodies, n or all), home (curve toward
  the nearest enemy), split (into n after a distance), chain lightning (jump to n nearby enemies), boomerang
  (fly out and come back, hitting on both legs), charge (hold to charge, release to fire), beam (continuous
  ray), orbit (circle the shooter), explode (blast radius and damage on contact or at the end).
- **Status effects:** burn, poison, freeze/chill (chill stacks; enough stacks freeze), shock, slow, bleed
  (the existing light and heavy bleeds of §13.5), charm (the enemy fights on your side for a while). The
  durations, damage, stacks and boss resistances go in one data file (e.g. `data/config/status_effects.json`).
  Every actor can carry them, and the HUD shows them on the player and above enemies.
- **Triggers:** on hit and on kill: heal, money, slow time, reload. Room for E21b's triggers (on roll, on
  room clear, on floor descend).
- Effects stack: two sources of bounce add up, and a burn from a weapon and one from a relic share one burn.
  Order and caps are written in DESIGN.
- Everything runs inside `Projectiles` (pooled data, no node per bullet). The budget stays as it is: 400 live
  projectiles and an update under 3 ms a tick at 400, measured by the test with splitting, homing and bouncing
  rounds in the mix. Beams and orbiters can be their own light structures, but must be measured as well.

### The special weapons

They sit on top of the realistic guns: normal stats plus effects. Every weapon in this table (the pack's):

| Weapon | Rarity | Effect |
|---|---|---|
| Rusty Peashooter | Common | Fast weak shots, never needs reloading |
| Nail Gun | Common | Nails stick in walls and enemies, slow them slightly |
| Flare Pistol | Common | Sets targets on fire, lights dark rooms |
| Sawn-Off Double | Common | Huge close-range spread, knockback |
| Bouncer SMG | Uncommon | Bullets bounce off walls twice |
| Frost Carbine | Uncommon | Hits chill enemies, 5 hits freeze them |
| Shock Revolver | Uncommon | Shots chain lightning to 1 nearby enemy |
| Leech Rifle | Uncommon | Kills heal 1 HP to a random body part |
| Toxic Sprayer | Uncommon | Leaves poison puddles |
| Homing Burst Pistol | Rare | 3-round bursts that curve toward enemies |
| Splitter AR | Rare | Bullets split in two after a short distance |
| Railgun Prototype | Rare | Charge shot that pierces everything in a line |
| Grenade Launcher Mk.II | Rare | Bouncing grenades that explode on enemy contact |
| Boomerang Blade | Rare | Thrown blade that returns and hits twice |
| Black Hole Cannon | Ultra Rare | Slow orb that pulls enemies and bullets in |
| Mirror Shotgun | Ultra Rare | Pellets reflect enemy bullets they touch |
| Swarm Launcher | Ultra Rare | Fires 6 mini homing rockets |
| Ricochet Sniper | Ultra Rare | Shots bounce to the next enemy after a kill |
| Dragonbreath LMG | Epic | Fire rounds that leave burning trails |
| Time-Slip Pistol | Epic | Each kill slows enemy bullets for 2 seconds |
| Gold Rush Rifle | Epic | Kills drop roubles, damage rises with roubles carried |
| Prism Beam | Epic | Continuous laser that splits into 3 beams on hit |
| Extraction Ender | Legendary | Every 10th bullet is a massive explosive round |
| The Last Round | Legendary | One huge shot per mag, reloads instantly on a kill |
| Bullet Storm | Legendary | Fires a bullet-hell spiral of your own |
| Golden 360 | Legendary | Sniper; 360 trick shots deal triple damage and pierce |

Then **40 more original special weapons**, spread across all six rarities. Each of the 66 is easy to tell
apart: its own look (model or procedural shape and colours), its own sound (synthesized like the existing
UI and combat sounds) and its own bullet colour. The bullet colours stay readable against the hostile
pink-red and the warm gold of §13.4.3.

Rules:

- **Rarity is weighted by depth, not locked:** rolls use the shared odds above. Chest tier and room type
  multipliers apply on top (E21c).
- **Own ammo pools.** A special weapon has no caliber. It has its own pool, shown as a bar on the HUD and in
  its tooltip. Ammo pickups in rooms refill it. Design the pickups (where they spawn, how much each gives)
  and write it in DESIGN. The pool is saved on the item.
- **Some attachments:** each special weapon names the few slots it takes (a sight, a laser, a grip, say). It
  never takes a magazine or a barrel.
- **Normal items.** Extract with one and it goes to your stash for future raids. Die with it and it's lost.
  It takes a place in the grid like any gun and goes in a weapon slot. Decide what traders, the flea market,
  insurance, quick buy and auto-equip do with them, and write it into DESIGN. No trader sells them, and
  nothing can be bought and sold on for a profit.
- **Player-only:** AI never carry them; enemies are hit by their effects. The player's own explosions and
  puddles: designed here (Gungeon: they don't hurt you).
- **Where they drop until E21c exists:** a boss's loot (a chance by floor), the Challenge room's reward chest,
  and the Treasure room's chest (one extra roll on the shared odds; E21c moves this to the center chest).
  Add a debug way to spawn any special weapon (the Shooting Range's practice yard, say).
- Trick shots: the Golden 360 uses §13.4.1's spin. A trick shot from it deals ×3 damage, not the usual +50%,
  and pierces. It is the one other exception to §13.4.4's no-one-shot rule. Write the rule into
  `CombatBalance` and DESIGN.

Save version 26: special weapon instances with their pools; older saves load unchanged.

## E21b: relics and synergies

### Relics

Relics are passive items that boost stats or add effects while you carry them, in a new **Relic bar** on the
HUD. It has up to **6 slots**, and a rare relic expands it. Relics last for the current raid only:

- **Lost on death.**
- **On extraction**, each one converts into roubles and Drip, by rarity (a data table). There is a small
  chance to keep one as a **found-in-raid trophy** for the Collectors Shelf (§6.6), which gets a place for
  relic trophies.

They drop with the shared odds (every rarity possible on every floor).

Supported effects:
- flat or % stat changes (damage, fire rate, reload, accuracy, move speed, stamina, armor, carry weight,
  vision);
- E21a's bullet behaviours and status effects;
- triggers: on roll, on kill, on hit, on room clear, on floor descend.

Every relic in this table (the pack's):

| Relic | Rarity | Effect |
|---|---|---|
| Lucky Bullet | Common | +5% damage |
| Running Shoes | Common | +8% move speed |
| Extra Pouch | Common | +20% ammo capacity |
| Bandolier | Uncommon | Faster reloads |
| Steel Plate Insert | Uncommon | +1 hit before armor durability drops |
| Coffee Thermos | Uncommon | Faster stamina regen, shorter roll cooldown |
| Rubber Bullets | Uncommon | All bullets bounce once |
| Scope Polisher | Rare | +15% accuracy, longer vision cone |
| Hot Lead | Rare | 15% chance to set targets on fire |
| Ice Pack | Rare | 15% chance to chill targets |
| Battery Pack | Rare | Shock effects chain to 1 more enemy |
| Ghost Rounds | Ultra Rare | Bullets pass through cover |
| Combat Medic Patch | Ultra Rare | Slow health regen while not shooting |
| Roll Master | Ultra Rare | Rolling leaves a damaging shockwave |
| Bullet Time Watch | Epic | Successful dodges slow time briefly |
| Gold Tooth | Epic | +25% loot value from chests |
| Twin Barrel Charm | Epic | Every shot fires a second bullet |
| Extraction Compass | Legendary | Reveals the whole floor map and the Treasure room |
| Crown of the Deep | Legendary | +10% damage for every floor you descend this raid |

Then **50 more original relics** across all six rarities. Some lines need a design call, written in DESIGN:
- what "+1 hit" counts;
- what "+25% loot value" means without opening a profit (more items, better rolls, or value on extraction);
- what "longer vision cone" means now that there's no fog (§13.6);
- which "slow time" is used (enemies and their bullets only, or the whole game).

Relics count on the realistic guns too; "ammo capacity" says what it does for magazines and for special
pools.

Picking up: from a chest, a boss or the ground, with F. A full bar offers a swap. Until E21c, relics drop
where E21a's special weapons do.

### Synergies

Synergies are data files listing the items needed and the bonus:
- the items: weapon + relic, relic + relic, or weapon + weapon;
- a need can be a class ("any shotgun");
- the bonus: big damage, speed, fire rate or effect boosts.

When you hold everything a synergy needs:
- a **"SYNERGY!"** popup shows its name;
- an icon stays on the HUD while it's active;
- the bonus applies.

"Holding" means in a weapon slot, carried in the raid or in the Relic bar; the plan's author decides and
writes it down.

Every synergy in this table (the pack's):

| Synergy | Needs | Bonus |
|---|---|---|
| Wildfire | Flare Pistol + Hot Lead | Fire spreads between enemies, +30% fire damage |
| Pinball Wizard | Bouncer SMG + Rubber Bullets | Unlimited bounces for 1 second, +25% damage per bounce |
| Absolute Zero | Frost Carbine + Ice Pack | Frozen enemies shatter, damaging nearby enemies |
| Storm Chaser | Shock Revolver + Battery Pack | Lightning chains to 4 enemies |
| Speed Demon | Running Shoes + Coffee Thermos | +20% move speed and +15% fire rate |
| Deadeye | Railgun Prototype + Scope Polisher | Charge time halved, shots crit for double damage |
| Phantom | Ghost Rounds + Ricochet Sniper | Ricochets ignore walls |
| Matrix | Time-Slip Pistol + Bullet Time Watch | Slow-mo lasts twice as long, +25% damage during it |
| Golden Hour | Gold Rush Rifle + Gold Tooth | Roubles from kills doubled, +20% damage |
| Double Trouble | Twin Barrel Charm + any shotgun | Pellet count doubled |
| Spin Doctor | Golden 360 + Roll Master | Rolling counts as half a 360 spin |

Then **at least 40 more**, so that **every special weapon has at least one synergy** (checked by the
loader's `problems()`). Also:

- **Synergy Codex** screen: discovered synergies in full, and undiscovered ones as **"???"** with a hint.
  The discovered set is saved on the profile. Place it in the menus per §16.
- **Hover highlight:** hovering an item (stash, raid inventory, Relic bar, a chest's offer) highlights the
  other items you own that it makes a synergy with.

Save version 27: the Codex's discovered set and relic trophies; older saves load unchanged.

## E21c: loot rooms and chest tiers

This replaces the Treasure room's single chest (§5.6), keeping the room type. Per the pack's 4.2, the
Treasure room is the "Treasure/Loot Room". The existing "Loot" room type (containers, light enemies)
stays as it is.

### Count and placement

- 1 per floor on floors 1-2, 1-2 on floors 3-6, and 2-3 on floors 7-12.
- Never next to the Start room.
- This replaces today's 75% chance of one.
- The counts go in data.

### The two chests in each room

**Valuables chest**, along the wall:
- It rolls 2-5 valuables and junk (jewelry, tech, intel, currency, figures, scratch tickets) using the
  floor's loot multiplier.
- The old Treasure chest goes away (its table, or a new one).

**Center chest**, on a lit pedestal in the middle:
- It holds exactly one special weapon (E21a) or one relic (E21b), roughly 50/50.
- The item is shown floating above the chest as a silhouette until the chest is opened.
- Center chests slightly prefer items that make a synergy with what you hold (a small weighting, in data), so
  builds come together over a run.

### Chest tiers

The tier sets the center chest's rarity range:

| Chest tier | Look | Common from floor | Center chest rolls |
|---|---|---|---|
| Wooden | Brown crate | 1 | Common-Uncommon |
| Iron | Gray, riveted | 2 | Uncommon-Rare |
| Steel | Blue, reinforced | 3 | Rare-Ultra Rare |
| Military | Purple, locked latch | 5 | Ultra Rare-Epic |
| Gilded | Orange-gold trim | 7 | Epic, small Legendary chance |
| Black Vault | Black and gold, glowing | 9 | Legendary guaranteed |

- Inside its range, the roll uses the shared odds of the floor (renormalised to the range).
- Any tier can roll on any floor. The floor in the table is where a tier becomes common; before that, it
  appears much more rarely. On floors 1-2: a Steel chest about 1 in 12 loot rooms, a Gilded chest about 1 in
  100, a Black Vault about 1 in 500.
- The per-floor tier odds go in a data file.

### Opening the higher tiers

Military and Gilded need one of:
- a floor key (the tier's key, using one use; say what a floor whose tier has no key accepts);
- a **lockpick** item (new, with its sources and price in DESIGN);
- shooting it open, which has a chance to destroy the item inside (the chance in data).

Black Vault needs the floor boss to be dead.

### Feel

Each tier has:
- a distinct look;
- an opening animation;
- a sound;
- a rarity-coloured light beam when the item pops out.

### Twists

Some rooms add a twist (chances in data):
- a **pick one of two** pedestal room: taking one, the other goes;
- a **mimic** chest that turns into an enemy, from floor 4. Its fight and drop are designed here;
- a **cursed** chest that gives a better item but spawns an elite wave.

### Everything else

- **Data:** chest tiers, odds, room counts, twists, the lock rules and the synergy weighting all go in data
  files, read by a loader with `problems()`.
- **Map and minimap:** loot rooms get an icon. The Extraction Compass relic reveals them.
- **Debug:** the F10 loot overlay shows the chest tier and the center roll.
- **Legendary table:** DESIGN §5.6's table is regenerated with the new valuables chests and room counts, and
  must still meet its targets. Retune the valuables chest, not the targets.

## Tests and docs (every step)

- **Suites:** E21a `tests/special_weapons_test.gd`, E21b `tests/relics_test.gd`, E21c
  `tests/loot_rooms_test.gd`. Each is added to `tests/run_all.sh` and covers every clause above for its
  step:
  - the odds, rolled many times against the table;
  - every effect, status and trigger doing what it says on real projectiles against real actors;
  - stacking;
  - the budget;
  - pools and pickups;
  - extract keeps, death loses;
  - relic conversion and the trophy;
  - synergies switching on and off;
  - the Codex and its save;
  - room counts and placement over many seeds;
  - tier odds per floor;
  - locks, shooting open, Black Vault and the boss;
  - each twist;
  - the synergy weighting;
  - the Legendary table.
- **Full run:** `tests/run_all.sh` green in one run before a step is called done.
- **Screenshots** (xvfb, opengl3), looked at and fixed before the step is done:
  - the HUD with a special weapon's pool bar, statuses on enemies, and a few weapons' bullets and effects
    mid-fight;
  - the Relic bar, the SYNERGY! popup, the Codex, and a hover highlight;
  - each chest tier, an opening with its beam, the silhouette, a mimic, a cursed chest, and a
    pick-one-of-two room.
- **DESIGN:**
  - new sections for special weapons (§6.9), relics and synergies (§6.10), and status effects (in §13.5 or
    its own);
  - §5.2 (room counts), §5.6 (loot rooms, chests and the regenerated table), §13.4.3 and §13.4.4 (the new
    projectile behaviours and the Golden 360's exception), §13.9 (HUD), §15 (code map, save versions), §16
    (Codex screen), §18 changelog;
  - README;
  - this step marked done in docs/plan/README.md.
