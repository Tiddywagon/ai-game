class_name StatusMarks
extends Node3D
## The statuses over an actor's head (DESIGN.md §13.5.1, §13.9): one small tag a status in its colour
## ("BURN 2", "CHILL 4", "FROZEN", "CHARMED"), stacked upward from just over the head, always facing the
## camera and drawn over walls like the actor's silhouette. Made by Actor the first time it gets a status
## (the player's show on the HUD instead); hidden while it has none and once it's dead.

const HEIGHT := 2.15
const STEP := 0.26
const REFRESH := 0.1
const FONT_SIZE := 44
const PIXEL := 0.0055

var actor: Actor
var _labels: Array[Label3D] = []
var _clock := 0.0


## Puts marks over `owner`'s head.
static func attach(owner: Actor) -> StatusMarks:
	var marks := StatusMarks.new()
	marks.name = "StatusMarks"
	marks.actor = owner
	owner.add_child(marks)
	return marks


func _ready() -> void:
	position = Vector3.UP * HEIGHT
	_refresh()


func _process(delta: float) -> void:
	_clock += delta
	if _clock >= REFRESH:
		_clock = 0.0
		_refresh()


## The tags as shown now, top-down order reversed (tests read them).
func texts() -> Array[String]:
	var result: Array[String] = []
	for label in _labels:
		if label.visible:
			result.append(label.text)
	return result


func _refresh() -> void:
	var shown: Array[Dictionary] = []
	if actor and not actor.is_dead:
		shown = actor.statuses.list()
	visible = not shown.is_empty()
	while _labels.size() < shown.size():
		var label := Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.render_priority = CombatFx.OVER_WALLS
		label.font_size = FONT_SIZE
		label.pixel_size = PIXEL
		label.outline_size = 10
		label.outline_modulate = Color(UiTheme.BG, 0.85)
		label.font = UiTheme.DISPLAY_FONT
		label.position = Vector3.UP * STEP * _labels.size()
		add_child(label)
		_labels.append(label)
	for i in _labels.size():
		var label := _labels[i]
		label.visible = i < shown.size()
		if not label.visible:
			continue
		var status := shown[i]
		label.text = "%s %d" % [status.tag, int(status.stacks)] if int(status.stacks) > 1 else str(status.tag)
		label.modulate = status.color
