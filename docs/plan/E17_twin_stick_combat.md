# E17: Twin-stick movement and bullet-hell gunplay (E17a player and projectiles, E17b enemies and cover)

Request: "Rework movement and gunplay for the player and all enemies (Scavs, PMCs, bosses) to feel like Enter the
Gungeon, while keeping the top-down 3D camera and the extraction-looter systems. Update DESIGN.md to say so.

Movement: snappy and responsive, with near-instant acceleration and stopping (no slidey momentum), 8-direction
feel with smooth analog support, and aiming fully independent of movement (twin-stick: move with WASD/left stick,
aim with mouse/right stick). Sprint stays but is a short burst, not a long run. Weight and injuries still slow me
down, but keep control tight.

Gunplay: all bullets are visible projectiles with a bright, readable look (glowing rounds, clear trails),
travelling at speeds the player can react to. Each weapon gets a projectile speed, spread pattern and fire pattern
in its data (single shots, bursts, shotgun fans, spraying SMGs, slow heavy sniper rounds). Ammo types change
projectile speed and size slightly (AP faster and smaller, soft rounds slower and bigger). Keep recoil and bloom as
spread on the projectiles. Add punchy feedback: screen shake, short hit-stop on big hits, muzzle flash, shell
casings, bullets sparking on walls, and enemies flashing white when hit. Bullets are stopped by walls and cover,
and some cover can be flipped (tables, crates) by pressing Interact to make instant temporary cover that breaks
after enough hits.

Dodge roll: Space rolls in the movement direction with invincibility frames for the first half of the roll (about
0.3s), so I can roll through bullets, then a short vulnerable recovery at the end. Can't shoot or reload during the
roll (reload continues after). Roll costs a little stamina, has no cooldown beyond its own duration, and is blocked
by a leg fracture or being overweight. Rolling over a gap or low cover vaults it. Show a subtle afterimage trail
and a 'whoosh' sound. Add a Dodge skill that slightly extends i-frames as it levels. Combat roll into cover from
1.1b still works.

Enemies: enemies fire readable bullet patterns instead of instant hits. Scavs fire slow, inaccurate single shots
and short bursts; PMCs fire faster, more accurate bursts and lead their shots; bosses have signature bullet-hell
patterns (spirals, rings, sweeping fans, shotgun bursts) with clear wind-up tells (a flash or sound before
firing). Enemies also dodge-roll: PMCs and bosses roll to avoid my bullets with a cooldown, Scavs rarely. Show a
brief warning glow on enemies right before they shoot. Difficulty comes from patterns and numbers, not instant
damage.

Balance: lower bullet damage so a few hits don't kill instantly, keep armor and body-part damage, and keep
body-part targeting by where the projectile lands on the hitbox. Remove the projectile parry chance from 1.2b if it
conflicts, or keep it as a rare bonus on melee only. Put move speed, roll distance, i-frame length, projectile
speeds and enemy pattern data in config files so I can tune the feel."

Where things are now (DESIGN §13): walk 3.5 m/s and sprint 6 m/s with 25 m/s² acceleration and a 720°/s body
turn (§13.1); a 3 m / 0.5 s combat roll with a 1 s cooldown, a smaller hitbox instead of i-frames, roll-into-cover
snap (§13.2, `data/config/combat.tres`); cover (§13.3, `CoverSystem`, `CoverBox`); **hitscan** shots with tracers,
wood penetration, recoil, bloom, sway, armor, body parts, damage falloff, shot-shell pellets, jams (§13.4,
`scripts/combat/ballistics.gd`, `weapon.gd`, `weapon_stats.gd`, `WeaponData` `.tres` in `data/weapons/`); 360 trick
shots (§13.4.1); melee with a parry stance that parries **melee swings only** (§13.4.2: there is no projectile
parry, so the parry stays melee-only and DESIGN says so); AI in `scripts/actors/bot.gd` (Scavs §4.1, bosses §4.3,
AI PMCs §4.4); skills in `data/config/skills.json` (§12.3). There is no combat suite in `tests/`: E17a adds
`tests/combat_test.gd`.

The feel target is the twin-stick bullet-hell genre the request names, with original content only: no names,
characters, enemies, art, sounds or levels from any existing game. DESIGN §1 and §13 say the feel target in a line.

## E17a: the player, the projectile core, feedback and balance

- **Config** (`data/config/movement.json` or keys in `combat.tres`, one place, documented in DESIGN): walk speed,
  near-instant acceleration and braking (designed here: reach full speed and stop within about 0.05 s), the
  8-direction keyboard feel (diagonals normalised) with smooth analog (radial deadzone, speed by stick tilt),
  aim fully independent of movement (the body turns to the aim at once or near it; mouse aims at the cursor, the
  right stick aims by direction), the sprint burst (a short burst, about 1–1.5 s, with its stamina cost and when it
  can start again), weight and injury slowdowns as caps on top speed only (acceleration stays snappy).
- **Dodge roll** (replaces the 1 s cooldown and the smaller hitbox): Space rolls in the movement direction (toward
  the aim if standing still), distance and duration in config (about 3.5 m in about 0.6 s), **i-frames for the first
  half (about 0.3 s, config)**, then a short vulnerable recovery; no shooting or reloading during the roll (a reload
  in progress pauses and continues after); a small stamina cost; no cooldown beyond the roll; blocked by a leg
  fracture or overweight with the HUD reason; rolling over low cover (at most a config height) or a gap vaults it;
  roll into cover still snaps into cover; a subtle afterimage trail and a synthesized "whoosh". Projectiles pass
  through a rolling actor during i-frames (AI rolls in E17b use the same rules). Noise stays.
- **Dodge skill** (`data/config/skills.json`, §12.3): trained by rolling (more when the i-frames actually avoid a
  projectile), each level adds a little i-frame time (designed here: a small total cap), shown on the character
  screen and in the skills table DESIGN generates.
- **Projectile system**: every gunshot from the player and every AI is a projectile (no hitscan left for guns;
  grenades unchanged). Pooled, not one node per bullet: positions advanced each physics tick with a swept test
  (ray or small shape) from the last to the new position against walls, cover, flipped cover (E17b) and actor
  hitboxes; drawn in batches (MultiMesh or similar) as bright glowing cores with clear trails, readable on every
  map and under the fog of war, colour by side (yours vs enemies') designed here. Walls and cover stop them; wood
  penetration, armor, body parts and damage falloff over range carry over; body parts by where the projectile
  lands on the hitbox (keep the existing hit zones: height from the aim with recoil climb, lateral offset for
  arms). Shot shells fire their pellets as a fan of projectiles. Lifetime from range ÷ speed. Budget: several
  hundred live projectiles (designed here, e.g. 400) at the fixed 60 fps with the update under a stated time,
  checked by the suite.
- **Weapon data**: each `WeaponData` gets a projectile speed, a spread pattern (cone, fan with count and arc,
  line) and a fire pattern (single, burst with count and interval, auto), with class defaults so every gun has
  them: pistols single, SMGs spraying auto, shotguns fans, assault rifles auto/burst, LMGs heavy auto, DMRs and
  bolt-actions slow heavy rounds (bigger, slower). Speeds are in m/s chosen so bullets are readable on the
  top-down camera (designed here: player rounds faster than enemy rounds; enemy speed scales come in E17b).
  Recoil and bloom become spread on the projectiles (the bloom reticle stays honest). Ammo: AP rounds slightly
  faster and smaller, soft and hollow-point rounds slightly slower and bigger (a per-round multiplier with
  defaults from the round's type, in the ammo data).
- **Feedback**: screen shake (firing scaled by the gun, taking hits, explosions), a short hit-stop on big hits
  (kills, headshots, taking heavy damage: tens of milliseconds, config, never breaking raid timers, saves or
  tests), muzzle flash, pooled shell casings that bounce and fade, sparks/dust/splinters where a projectile hits
  by material, and a white flash on any actor hit (player too, softer). All toggles in config; a Settings switch
  for screen shake and hit-stop (accessibility).
- **Balance**: lower bullet damage so a few hits don't kill instantly (a global scale or reworked ammo damage,
  designed here) while armor, penetration and body parts still matter. Write a time-to-kill table into DESIGN,
  generated from the data and checked by the suite (e.g. hits to kill an unarmored and an armored target with
  each gun class; no single round kills from full health unless it is a heavy round to an unprotected head,
  designed here).
- **Keep working**: 360 trick shots (the first projectile carries the bonus), quest kill conditions (weapon,
  class, body part, distance), the Shooting Range, AI that still fights and kills (through projectiles; their
  aim error becomes spread), stats, raid summaries.
- **Tests** (`tests/combat_test.gd`, added to `tests/suites.txt`): acceleration and stopping times, 8-way and
  analog input, aim independent of movement, sprint burst limits, weight and injury caps; roll distance, duration,
  i-frames (a projectile passes in the first half and hits in the recovery), no firing or reloading in a roll and
  the reload resuming, stamina cost, blocked by fracture and overweight, vault over low cover, roll into cover;
  the Dodge skill's i-frame bonus; projectiles travel at their speeds, stop at walls and cover, wood
  penetration, armor and body parts by hit point, pellets fan, ammo speed and size multipliers, range lifetime,
  the live-projectile budget; the TTK table; hit-stop and shake toggles. Update other suites only where this
  step legitimately changes behaviour. Screenshots of firing each gun class, a roll with the afterimage, impacts
  on walls and a white flash, looked at and fixed.

## E17b: enemies, bullet patterns, tells, enemy rolls, flippable cover

- **Pattern data** (`data/config/enemy_patterns.json`, loader with `problems()`): named patterns with parameters:
  single, burst (count, interval), fan (count, arc), ring (count), spiral (arms, turn rate, rate, duration),
  sweeping fan (arc, sweep time, rate), shotgun burst; each with a projectile speed scale, a projectile size and a
  tell (warning glow time, flash, sound). Profiles per enemy type: Scavs fire slow, inaccurate single shots and
  short bursts; PMCs fire faster, more accurate bursts and lead their shots (aim at where you will be, by your
  velocity and the projectile's speed, with an accuracy setting); each boss (`data/config/bosses.json`) gets two
  to four signature patterns (spirals, rings, sweeping fans, shotgun bursts) with wind-up tells, used by range and
  health. The gun an enemy carries still sets damage and penetration (from its ammo); the pattern sets how the
  rounds leave.
- **Tells**: a brief warning glow on every enemy right before it shoots (all enemy types, length in config), a
  stronger flash and sound wind-up for boss patterns; readable under the fog of war only where you can see them.
- **Enemy dodge rolls**: PMCs and bosses roll to avoid your projectiles (seeing one that will hit within a short
  time), with a cooldown each (config); Scavs rarely (a small chance and a long cooldown). Same roll rules and
  i-frames as the player's.
- **Difficulty from patterns and numbers**: retune enemy fire rates, pattern density, accuracy and numbers so
  raids stay dangerous without instant damage; write the reasoning and a per-enemy summary into DESIGN §4.
- **Flippable cover**: some tables and crates on every map (data-driven placement, designed here) can be flipped
  with Interact when close: instant low cover facing away from you, which stops projectiles and breaks after
  enough hits (HP in config, wood penetration rules kept); registered with `CoverSystem` so roll-into-cover and AI
  cover use it; AI PMCs may flip it too (designed here). Broken cover leaves debris and frees the spot.
- **Tests**: extend `tests/combat_test.gd`: every pattern's shape (counts, angles, spiral turn) and speeds from
  the data, broken copies; tells fire before every shot by their time; PMC lead hits a target moving in a line
  more often than Scav fire does; enemy rolls avoid incoming projectiles with their cooldowns; bosses use their
  patterns; flipping cover, it stopping projectiles and breaking after its hits, AI using it; a short raid where AI
  still fights and kills (no hitscan). Screenshots of each boss pattern, a PMC burst with its tell, a Scav, a
  flipped table taking hits, looked at and fixed.
- **Docs**: DESIGN §4 (enemy patterns, rolls, tells), §13 (cover flipping), §15, §16 (Settings switches), §18;
  README; E17 marked done in docs/plan/README.md.
