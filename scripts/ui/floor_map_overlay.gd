class_name FloorMapOverlay
extends CanvasLayer
## The full-floor map on the Map button in a generated floor (DESIGN.md §5.3): the whole floor as far as
## you've seen it (FloorMap, not following you), the floor and theme as a title, a legend, and how to
## close it (Map again, or Back). No map item needed: it replaces the fixed maps' MapOverlay on floors.

var map: FloorMap


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS


func show_floor(level: FloorLevel) -> void:
	var dim := ColorRect.new()
	dim.color = UiTheme.BG
	dim.modulate.a = 0.75
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var title := Label.new()
	title.name = "Title"
	title.text = "FLOOR %d  -  %s" % [level.plan.floor_number, str(level.plan.tier.get("name", "")).to_upper()]
	title.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	title.position.y = 24.0
	title.grow_horizontal = Control.GROW_DIRECTION_BOTH
	UiTheme.display(title, 36)
	add_child(title)
	map = FloorMap.new()
	map.name = "FloorMap"
	map.level = level
	map.follow = false
	map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map.offset_left = 120.0
	map.offset_right = -120.0
	map.offset_top = 90.0
	map.offset_bottom = -90.0
	add_child(map)
	var legend := Label.new()
	legend.name = "Legend"
	legend.text = "EXIT extract    B boss    triangle: the way down    chest: loot room    S supply    $ trader    ! challenge    K locked (needs its key)    ? secret    ◆ landmark        %s  close" % Settings.key_label("map_view")
	legend.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	legend.position.y -= 56.0
	legend.grow_horizontal = Control.GROW_DIRECTION_BOTH
	legend.add_theme_color_override("font_color", UiTheme.TEXT)
	add_child(legend)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("map_view") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


func close() -> void:
	queue_free()
