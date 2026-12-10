class_name CombatConfig
extends Resource
## Tuning for movement, the dodge roll, cover, bullets and combat feedback (DESIGN.md §13). The values
## live in data/config/combat.tres: edit it in Godot's Inspector or in any text editor. Projectile
## speeds, sizes and patterns are in data/config/projectiles.json (ProjectileTable).

@export_group("Movement")
## The player's speeds (AI use their BotProfile's).
@export_range(1.0, 10.0, 0.1, "suffix:m/s") var walk_speed: float
@export_range(1.0, 12.0, 0.1, "suffix:m/s") var sprint_speed: float
@export_range(0.5, 5.0, 0.1, "suffix:m/s") var crouch_speed: float
## Everyone (player and AI): seconds to reach sprint speed from standing still, and to stop from it.
## Acceleration is sprint speed / accel_time whatever slows you down, so control stays tight when
## weight or an injury lowers the top speed.
@export_range(0.01, 1.0, 0.01, "suffix:s") var accel_time: float
@export_range(0.01, 1.0, 0.01, "suffix:s") var stop_time: float
## How fast the player's body turns to face the aim (near-instant; AI turn at their own rate).
@export_range(90.0, 10000.0, 10.0, "suffix:°/s") var turn_speed: float
## Move stick: tilt below this is ignored (radial); past it, speed grows with tilt to full at the rim.
@export_range(0.0, 0.9, 0.01) var stick_deadzone: float
## Sprinting with the stick needs at least this much tilt (after the deadzone).
@export_range(0.0, 1.0, 0.05) var sprint_min_tilt: float

@export_group("Sprint burst")
## The player's sprint is a burst: at most this long per press of sprint...
@export_range(0.2, 10.0, 0.05, "suffix:s") var sprint_burst_time: float
## ...then this long at walking pace (from when the burst ends or sprint is let go) before the next.
@export_range(0.0, 10.0, 0.05, "suffix:s") var sprint_rest_time: float
## Stamina a second while sprinting.
@export_range(0.0, 100.0, 0.5) var sprint_stamina_cost: float

@export_group("Dodge roll")
## Space rolls this far in this long (ease-out: fast at the start, slowing into the recovery).
@export_range(0.5, 10.0, 0.1, "suffix:m") var roll_distance: float
@export_range(0.1, 2.0, 0.05, "suffix:s") var roll_duration: float
## From the start of a roll, this long projectiles pass through you (more with the Dodge skill); the
## rest of the roll is the vulnerable recovery. No firing or reloading for the whole roll.
@export_range(0.0, 2.0, 0.01, "suffix:s") var roll_iframe_time: float
## Each roll costs this much stamina (none with less, or while exhausted). No cooldown beyond the roll.
@export_range(0.0, 100.0, 1.0) var roll_stamina_cost: float
## How far away AI can hear a roll.
@export_range(0.0, 100.0, 1.0, "suffix:m") var roll_noise: float
## A roll vaults over cover this low (top above your feet) when it clears the far side within its
## distance plus roll_vault_extra (it stretches the roll to land clear); otherwise it stops against it.
@export_range(0.0, 2.0, 0.05, "suffix:m") var roll_vault_height: float
@export_range(0.0, 3.0, 0.05, "suffix:m") var roll_vault_extra: float
## The afterimage trail: a ghost of the body left every interval, fading over its time from its alpha.
@export_range(0.01, 0.5, 0.01, "suffix:s") var roll_afterimage_interval: float
@export_range(0.05, 2.0, 0.01, "suffix:s") var roll_afterimage_time: float
@export_range(0.0, 1.0, 0.05) var roll_afterimage_alpha: float
## Volume of the roll's whoosh.
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var roll_whoosh_db: float

@export_group("Cover")
## Q looks for cover within this distance.
@export_range(0.0, 5.0, 0.1, "suffix:m") var cover_snap_distance: float
## A roll toward cover that ends this close to it snaps into cover.
@export_range(0.0, 5.0, 0.1, "suffix:m") var roll_snap_distance: float
## Cover up to this height is low cover (crouch behind it, peek over). Taller cover: lean, peek around.
@export_range(0.5, 2.0, 0.05, "suffix:m") var low_cover_max_height: float
## Body height while ducked behind low cover.
@export_range(0.7, 1.2, 0.05, "suffix:m") var duck_height: float
## At tall cover you can lean out if one of its ends is within this distance.
@export_range(0.0, 5.0, 0.1, "suffix:m") var peek_edge_reach: float
## Speed when sliding along cover.
@export_range(0.1, 5.0, 0.1, "suffix:m/s") var cover_move_speed: float

@export_group("Bullets")
## Ammo needs at least this penetration to go through wood. Concrete and metal stop every round.
@export_range(0.0, 100.0, 1.0) var wood_min_penetration: float
## Share of damage a round keeps after going through wood.
@export_range(0.0, 1.0, 0.05) var wood_damage_kept: float
## Penetration a round loses going through wood.
@export_range(0.0, 100.0, 1.0) var wood_penetration_loss: float
## How far away AI can hear an unsuppressed shot.
@export_range(0.0, 200.0, 1.0, "suffix:m") var gunshot_noise: float

@export_group("Damage scale")
## Every bullet's damage (the round's damage stat) × this as it leaves the muzzle, so a few hits don't
## kill (DESIGN.md §13.4); shot shell pellets × pellet_damage_scale on top. Armor, penetration and body
## parts work on the scaled damage. Melee and grenades aren't scaled.
@export_range(0.05, 2.0, 0.01) var bullet_damage_scale: float
@export_range(0.05, 2.0, 0.01) var pellet_damage_scale: float
## Gun classes whose bullets take their own scale instead of bullet_damage_scale, class id ->
## scale (a gun's WeaponData.damage_scale overrides both): bolt-action rifles fire so slowly that the
## shared scale left them seconds from a kill.
@export var class_damage_scale: Dictionary = {}
## Rounds with this much damage (stat) or more are heavy: with the rounds of one_shot_head_classes, the
## only ones that may kill from full health in one hit, and only to an unprotected head
## (CombatBalance.problems() checks every round).
@export_range(0.0, 300.0, 1.0) var heavy_round_damage: float
## Gun classes whose rounds may also kill an unprotected head in one hit, heavy or not (still never
## the thorax).
@export var one_shot_head_classes: PackedStringArray = PackedStringArray()

@export_group("Rounds and armor")
## A round's velocity this fast (m/s) or faster reaches the full range (Ballistics.MAX_RANGE) and keeps
## full energy through wood; slower rounds reach proportionally less far (pistols, subsonic).
@export_range(100.0, 1500.0, 10.0, "suffix:m/s") var reference_velocity: float
## The shortest range, as a share of the full range, however slow the round.
@export_range(0.1, 1.0, 0.05) var min_range_factor: float
## Rounds do full damage up to this share of their range, then lose damage in a straight line...
@export_range(0.0, 1.0, 0.05) var falloff_start: float
## ...down to this share of it at the end of their range.
@export_range(0.0, 1.0, 0.05) var range_damage_kept: float
## Armor resistance per class: a class 4 vest resists penetration 40.
@export_range(1.0, 30.0, 0.5) var armor_resistance_per_class: float
## Penetration this far above the armor's resistance always goes through, this far below never;
## halfway, half the time.
@export_range(1.0, 50.0, 0.5) var penetration_window: float
## A worn-out armor piece resists this share of its class (scaled up to full at full durability).
## At 0 durability it stops nothing.
@export_range(0.0, 1.0, 0.05) var armor_min_effectiveness: float
## Share of a round's damage that reaches the body after it goes through armor.
@export_range(0.0, 1.0, 0.05) var penetrated_damage_kept: float
## Blunt damage of a stopped round = damage × the armor's blunt × (penetration / resistance), at least
## this share: a round far below the armor's class pushes little through.
@export_range(0.0, 1.0, 0.05) var blunt_min_push: float
## Armor wear from a round that glances off (ricochets), as a share of a normal hit's.
@export_range(0.0, 1.0, 0.05) var ricochet_wear: float
## A round that fragments in flesh deals this much more damage (0.4: +40%), always starts a light bleed
## and multiplies its heavy-bleed chance by `fragmentation_heavy_bleed`.
@export_range(0.0, 2.0, 0.05) var fragmentation_damage_bonus: float
@export_range(1.0, 5.0, 0.1) var fragmentation_heavy_bleed: float
## Tracer rounds (a longer trail in their colour) warn anyone they pass this close (normal rounds:
## Ballistics.NEAR_MISS_DISTANCE): tracers give the shooter away.
@export_range(0.0, 20.0, 0.5, "suffix:m") var tracer_warn_distance: float

@export_group("Feedback")
## Each effect on or off (Settings also turns screen shake and hit-stop off: Accessibility).
@export var shake_enabled := true
@export var hit_stop_enabled := true
@export var white_flash_enabled := true
@export var casings_enabled := true
@export var impacts_enabled := true
@export var muzzle_flash_enabled := true
## Screen shake (0-1 adds to the camera's shake; Settings scales it): firing is the gun's camera_kick ×
## this; a hit taken shakes by hit_shake plus hit_shake_per_damage per point of damage (at most
## hit_shake_max); an explosion by explosion_shake at its centre, fading to 0 at explosion_shake_range.
@export_range(0.0, 3.0, 0.05) var fire_shake_scale := 1.0
@export_range(0.0, 1.0, 0.01) var hit_shake := 0.2
@export_range(0.0, 0.1, 0.001) var hit_shake_per_damage := 0.02
@export_range(0.0, 1.0, 0.01) var hit_shake_max := 0.6
@export_range(0.0, 1.0, 0.01) var explosion_shake := 0.8
@export_range(1.0, 60.0, 0.5, "suffix:m") var explosion_shake_range := 20.0
## Hit-stop: the game slows to hit_stop_time_scale for a few frames on a big hit: your kill, your
## headshot, or a hit on you of hit_stop_heavy_damage or more. Counted in unscaled frames (never real
## time), and a new one waits hit_stop_cooldown after the last.
@export_range(0.0, 0.2, 0.005, "suffix:s") var hit_stop_kill := 0.06
@export_range(0.0, 0.2, 0.005, "suffix:s") var hit_stop_headshot := 0.045
@export_range(0.0, 0.2, 0.005, "suffix:s") var hit_stop_heavy := 0.05
@export_range(0.0, 200.0, 1.0) var hit_stop_heavy_damage := 18.0
@export_range(0.0, 1.0, 0.01) var hit_stop_time_scale := 0.05
@export_range(0.0, 2.0, 0.01, "suffix:s") var hit_stop_cooldown := 0.25
## White flash on any actor hit by a projectile: how long it fades, and how bright (the player softer).
@export_range(0.01, 0.5, 0.01, "suffix:s") var flash_time := 0.09
@export_range(0.0, 1.0, 0.05) var flash_strength := 0.85
@export_range(0.0, 1.0, 0.05) var player_flash_strength := 0.4
## Shell casings thrown out by each shot: at most this many at once, each lasting casing_time.
@export_range(0, 512) var casing_max := 96
@export_range(0.1, 10.0, 0.1, "suffix:s") var casing_time := 1.4

