class_name TopDownCamera
extends Camera3D
## Top-down camera that smoothly follows a target from a fixed angle (DESIGN.md §1, §15).
## It never turns, so "up" on the screen is always the same direction in the world. Looking through a
## scope pulls it out and leads it toward the aim point (focus_offset, zoom; DESIGN.md §13.6).
## It carries the ears (an AudioListener3D, `ears`) down at the target: positional sounds (voices, raid
## events, a flare) are as loud as they are far from the player, not from the camera up in the air,
## and pan the way the screen faces.
## Every frame it sets the cutaway round the target (Cutaway.update(): the see-through circle in tall
## walls, cover, props and doors, so they never hide the player; DESIGN.md §13.6).
## On a generated floor (DESIGN.md §15) it leans toward where you aim (lean_offset, set by the Player) and
## the level keeps the view in the room you're in (view_bounds: FloorLevel.clamp_view()); a scope's lead
## goes on after that, so a scope still looks past the walls. On the maps it follows freely.

## The node to follow, usually the player.
@export var target: Node3D
## Angle down from the horizon; 90 would look straight down.
@export_range(30.0, 89.0) var pitch_degrees := 60.0
## Distance from the followed point, in metres.
@export var distance := 18.0
## Height above the target's feet to keep centred on screen, in metres.
@export var focus_height := 1.0
## Higher follows more tightly, lower trails further behind.
@export var follow_speed := 6.0
## How far the camera moves at full shake, in metres.
@export var shake_distance := 0.35

## Flat offset of the followed point, e.g. toward the aim point while looking through a scope.
var focus_offset := Vector3.ZERO
## Distance multiplier, e.g. pulled out while looking through a scope.
var zoom := 1.0
## Flat lean toward where you aim (Player: camera.json rooms lean_share of the aim's offset, at most
## lean_cap metres), applied before the view is kept in its room.
var lean_offset := Vector3.ZERO
## Keeps the view in bounds: Callable(at: the target's feet, wanted: the followed point, camera: this one,
## zoom_factor) -> the followed point to use (FloorLevel.clamp_view()). Not valid: free follow (the maps).
var view_bounds := Callable()

## Where positional sounds are heard from: at the target, facing the way the screen does (null without
## a target).
var ears: AudioListener3D

var _follow_position := Vector3.ZERO
var _offset_now := Vector3.ZERO
var _lean_now := Vector3.ZERO
var _zoom_now := 1.0
var _shake := 0.0
var _time := 0.0


func _ready() -> void:
	rotation_degrees = Vector3(-pitch_degrees, 0.0, 0.0)
	Cutaway.configure()
	# This camera moves every frame using the target's already-smoothed position,
	# so Godot's physics interpolation must not smooth it a second time.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_follow_position = global_position
	if target:
		_follow_position = _goal_position()
		global_position = _follow_position
		ears = AudioListener3D.new()
		ears.name = "Ears"
		ears.top_level = true  # Its own place and facing, not the camera's.
		ears.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(ears)
		ears.global_transform = Transform3D(Basis.IDENTITY, _ears_position())
		ears.make_current()


## Shakes the camera. `amount` is 0-1 and adds up; Settings scales it (or turns it off).
func add_shake(amount: float) -> void:
	_shake = clampf(_shake + amount * Settings.camera_shake_scale(), 0.0, 1.0)


## Roughly half the ground area on screen at `zoom_factor` (x: across the screen, y: up and down it),
## in metres around the followed point.
func ground_half_extents(zoom_factor: float) -> Vector2:
	var half_height := tan(deg_to_rad(fov) / 2.0) * distance * zoom_factor
	var aspect := get_viewport().get_visible_rect().size.aspect()
	return Vector2(half_height * aspect, half_height / sin(deg_to_rad(pitch_degrees)))


## The ground in view round the followed point at `zoom_factor`, within `share` of the screen's half width
## and half height from its middle, on the target's floor, in metres from that point: x across the screen's
## middle row (- left, + right), y from the top (-: north, the far side, stretched by the camera's angle) to
## the bottom (+: south, nearer the camera, so shorter).
func ground_view(zoom_factor: float, share := 1.0) -> Rect2:
	var pitch := deg_to_rad(pitch_degrees)
	var half_tan := tan(deg_to_rad(fov) / 2.0)
	var half := atan(share * half_tan)
	var reach := distance * zoom_factor
	var height := focus_height + reach * sin(pitch)  # The camera over the target's floor.
	var back := reach * cos(pitch)  # How far south of the followed point it is.
	var north := height / tan(maxf(pitch - half, 0.05)) - back
	var south := back - height / tan(minf(pitch + half, PI / 2.0 - 0.001))
	var across := share * (reach + focus_height / sin(pitch)) * half_tan * get_viewport().get_visible_rect().size.aspect()
	return Rect2(-across, -north, across * 2.0, north + south)


## How far up the screen (a share of its half height: + up, - down) a point on the target's floor `north`
## metres north of the followed point shows at `zoom_factor` (south: negative).
func screen_share(north: float, zoom_factor: float) -> float:
	var pitch := deg_to_rad(pitch_degrees)
	var reach := distance * zoom_factor
	var height := focus_height + reach * sin(pitch)
	return tan(pitch - atan2(height, reach * cos(pitch) + north)) / tan(deg_to_rad(fov) / 2.0)


## Jumps straight to where it's going, with no pan (after a teleport).
func snap() -> void:
	if target == null:
		return
	_offset_now = focus_offset
	_lean_now = lean_offset
	_zoom_now = zoom
	_follow_position = _goal_position()
	global_position = _follow_position


func _process(delta: float) -> void:
	if target == null:
		return
	_time += delta
	# Exponential smoothing: the same feel at any frame rate.
	var view_blend := 1.0 - exp(-VisionSystem.config.camera_follow_speed * delta)
	_offset_now = _offset_now.lerp(focus_offset, view_blend)
	_lean_now = _lean_now.lerp(lean_offset, view_blend)
	_zoom_now = lerpf(_zoom_now, zoom, view_blend)
	_follow_position = _follow_position.lerp(_goal_position(), 1.0 - exp(-follow_speed * delta))
	var offset := Vector3.ZERO
	if _shake > 0.0:
		var strength := _shake * _shake * shake_distance
		offset = (global_basis.x * sin(_time * 53.0) + global_basis.y * cos(_time * 47.0)) * strength
		_shake = maxf(_shake - delta * 1.8, 0.0)
	global_position = _follow_position + offset
	if ears:
		ears.global_position = _ears_position()
	Cutaway.update(self, target)


func _exit_tree() -> void:
	Cutaway.update(self, null)


## The target's head, where it hears from.
func _ears_position() -> Vector3:
	return target.get_global_transform_interpolated().origin + Vector3.UP * focus_height if target else global_position


## Where the camera heads: over the target leaned toward the aim and kept in bounds (view_bounds), then
## the scope's lead, pulled out by the zoom.
func _goal_position() -> Vector3:
	var at := target.get_global_transform_interpolated().origin
	var followed := at + _lean_now
	if view_bounds.is_valid():
		followed = view_bounds.call(at, followed, self, _zoom_now)
	var focus := followed + Vector3.UP * focus_height + _offset_now
	return focus + global_basis.z * distance * _zoom_now
