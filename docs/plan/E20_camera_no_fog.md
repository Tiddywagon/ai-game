# E20: Camera that never hides the player, enemies or bullets; no fog of war

Request: "Fix the camera so the player won't be invisible by the wall and that enemies and bullets won't be hidden
too, also remove the fog of war"

Where things are now: `TopDownCamera` (`scripts/camera/top_down_camera.gd`) follows the player from a fixed
angle (pitch 60°, 18 m) and never turns. Screen "up" is world north, so the camera sits to the south, and any
wall hides the strip just north of it: about 0.58 × the wall's height, so about 2.3 m behind a 4 m wall. A player
standing just north of a corridor wall is hidden, and so are enemies and projectiles there (projectiles draw over
the fog but are depth-tested, so walls hide them). The fog of war is `PlayerVision` (`scripts/world/player_vision.gd`,
DESIGN §13.6). It traces the player's view, draws a mask and darkens everything out of view with a full-screen
shader (`assets/shaders/vision.gdshader`), hides enemies and loot outside the view (`Actor` is told when the player
sees it), passes sounds from unseen sources to the HUD as markers, and makes hostile rounds glow through the dark
(`BulletGlow`). Several things render "over the fog" by priority (projectiles, roll afterimages, the hit flash,
the locked door's key label), and E19d hides extract rings, signs and landmark names until their room is found.

## Camera: nothing that matters is ever hidden

- **The player is always visible.** Walls, tall cover, props and doors between the camera and the player are
  cut away or faded where they hide the player. The usual approaches: a screen-space see-through circle around
  the player in the wall shader, or fading the occluding wall pieces and drawing them with a dither. Pick one and
  say why in DESIGN, along with its shape, size, fade speed and look. The rooms' layout must stay readable, with
  no popping and no flicker as you walk along a wall.
- **Enemies and bullets are never hidden.** Every enemy actor, and every projectile from anyone, stays visible
  when a wall stands between it and the camera. Use the same cutaway around each actor that's hidden, an x-ray
  silhouette or outline drawn only where it's occluded (in its faction or threat colour), or both. Projectiles
  draw over walls the same way. Designed here: what shows for enemies, squad mates, bosses and bullets, keeping
  roll afterimages, the hit flash and the boss tells readable.
- Also check the things that act through the camera: the reticle and aiming at a hidden enemy, scope pull-out,
  the binoculars, camera shake, the camera's angle and distance (changing the pitch a little is allowed if it
  helps, but walls must still read as walls), touch layout, the 1280×720 window, and the Shooting Range and fixed
  maps as well as floors.
- Numbers in config (`data/config/camera.json` or the existing camera/vision config), documented in DESIGN.

## Remove the fog of war

- No darkening or greying of what the player can't see: the full-screen fog pass is gone, and everything on
  screen draws normally (enemies, loot, bodies, containers, extracts, signs) by day and at night. Night, dark
  rooms, fog and rain still change the lighting and the AI's vision, but never black out actors.
- Remove or rework what only existed for the fog:
  - Enemies and loot hidden outside your view: now always drawn.
  - `BulletGlow`: remove it if it's redundant now.
  - Render priorities "over the fog": simplify.
  - Sound markers for unseen sources: keep them for sources that are off screen or out of sight, designed here.
  - Voices and subtitles that depend on "seeing" a PMC: designed here.
  - The F10 fog toggle in the test level: it clashes with the floors' F10 loot overlay.
  - Any Settings option about it.
- Keep the AI's own vision rules (cones, light, weather, sight lines) as they are; they're for AI, not for drawing.
- **Secrets stay secret** (designed here). Without fog, a Secret room is visible from above. Cover it (a roof or a
  dark cover over the room) until its cracked wall is broken, so its hidden exit, loot and landmark name can't be
  seen early. Keep the minimap's unexplored rooms and the "found" rules for extracts (compass, HUD list, maps).
  Show rings and signs on screen once seen on screen; decide and write which.
- Quest and operation conditions that use "seen" or "spotted", the minimap's "seen" rooms, exploration XP, the
  Security report and anything else that read `PlayerVision.sees()` or `is_point_visible()`: give each one a
  sensible replacement, such as on screen with a clear line, or in the same room. Write each into DESIGN.

## Tests and docs

- Tests:
  - The camera: on built floors of every theme and on the fixed maps, put the player (and an enemy and a live
    projectile) just north of walls of every kind (corridor walls, room walls, doors, tall cover, corners). Check
    that each one is visible: either nothing opaque stands between the camera and its body points, or what
    stands there is in its cut-away or faded state, or the silhouette is drawn.
  - The fog: the fog pass no longer exists in a raid, and enemies outside the old view are drawn.
  - Secret rooms stay covered until opened.
  - Every suite that relied on the fog, updated and saying why.
- Screenshots under xvfb/opengl3, looked at and fixed:
  - the player behind a corridor wall
  - an enemy and bullets behind walls
  - a night floor
  - a Secret room before and after
  - a busy fight
  - the Shooting Range
- DESIGN: §13.6 rewritten (vision without fog; the camera's cutaway and silhouettes), §1 and §15 (camera), §16
  (HUD markers), §17 (Settings), §18; README; this step marked done in docs/plan/README.md.
