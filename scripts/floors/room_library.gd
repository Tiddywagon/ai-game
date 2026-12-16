class_name RoomLibrary
extends RefCounted
## The room templates (DESIGN.md §5.3): every RoomTemplate scene in rooms/<theme>/ and rooms/common/,
## found by scanning the folders the first time they're needed (a new template is a new file, no code).
## A theme's pool is its own folder's templates and the common ones. Each is read once into an entry:
## {"path", "name", "theme" (its folder), "shape", "cells", "types", "weight", "sockets" (the edges a door
## can go on, "x,y,side"), "landmarks" (the landmark ids it's built as), "markers" ({kind: count}), "marker_names" (every marker's name in scene order,
## as FloorBuilder meets them: FloorLoot.spots() reads a floor's loot spots from them), "platforms" (its
## raised platforms: a multi-level room has one or more)}.

const ROOT := "res://rooms"
const COMMON := "common"

## The folders scanned (tests add one of their own).
static var roots: PackedStringArray = PackedStringArray([ROOT])
static var _entries: Array[Dictionary] = []
static var _scanned := false


## Scans the folders again (after adding a template, or changing roots).
static func rescan() -> void:
	_entries.clear()
	_scanned = false


static func all() -> Array[Dictionary]:
	if not _scanned:
		_scanned = true
		for root in roots:
			_scan(root)
	return _entries


## The entry of the template at `path`, {} if there's none.
static func entry_of(path: String) -> Dictionary:
	for entry in all():
		if entry.path == path:
			return entry
	return {}


## The pool for `theme`: its own templates and the common ones.
static func for_theme(theme: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry in all():
		if entry.theme == theme or entry.theme == COMMON:
			result.append(entry)
	return result


## The templates of `pool` that serve `type` with footprint `shape` and have a socket on every edge of
## `doors` (template edges, "x,y,side").
static func fitting(pool: Array[Dictionary], type: String, shape: String, doors: PackedStringArray) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry in pool:
		if type in entry.types and entry.shape == shape and Array(doors).all(func(edge: String) -> bool: return edge in entry.sockets):
			result.append(entry)
	return result


static func _scan(root: String) -> void:
	var dir := DirAccess.open(root)
	if dir == null:
		return
	var folders := Array(dir.get_directories())
	folders.sort()
	for folder: String in folders:
		var files := Array(DirAccess.get_files_at(root.path_join(folder)))
		files.sort()
		for file: String in files:
			var path := root.path_join(folder).path_join(file.trim_suffix(".remap"))
			if path.get_extension() != "tscn" or file.get_file().begins_with("_"):
				continue
			var entry := read(path, folder)
			if not entry.is_empty():
				_entries.append(entry)


## Reads the template at `path` into an entry ({} if it isn't one).
static func read(path: String, theme: String) -> Dictionary:
	var scene := load(path) as PackedScene
	if scene == null:
		push_warning("RoomLibrary: %s is not a scene" % path)
		return {}
	var room := scene.instantiate() as RoomTemplate
	if room == null:
		push_warning("RoomLibrary: %s has no RoomTemplate root" % path)
		return {}
	var markers := {}
	var names := PackedStringArray()
	for child in room.find_children("*", "Marker3D", true, false):
		var kind := RoomTemplate.marker_kind(str(child.name))
		markers[kind] = int(markers.get(kind, 0)) + 1
		names.append(str(child.name))
	var entry := {"path": path, "name": path.get_file().get_basename(), "theme": theme, "shape": room.shape,
		"cells": room.cells(), "types": room.types, "weight": room.weight, "sockets": room.socket_edges(),
		"markers": markers, "marker_names": names, "display_name": room.display_name, "landmarks": Array(room.landmarks),
		"platforms": room.find_children("*", "RaisedPlatform", true, false).size(), "problems": room.problems()}
	room.free()
	return entry


## What's wrong with the templates: each one's own problems, and every theme in floors.json needs the
## templates a floor can call for (a 1x1 Start, Secret, Locked, Supply, Treasure, Trader and Extraction
## room, a Boss room and a Challenge room, and Combat rooms in every footprint the layout grows, all with
## a socket on every outer edge so they fit wherever the layout puts them).
static func problems() -> Array[String]:
	var found: Array[String] = []
	for entry in all():
		for problem: String in entry.problems:
			found.append("%s/%s" % [entry.theme, problem])
		for id: String in entry.get("landmarks", []):
			var theme := PoiTable.theme_of(id)
			var landmark := PoiTable.find(theme, id)
			if landmark.is_empty() or (entry.theme != COMMON and theme != entry.theme):
				found.append("%s/%s: landmark %s isn't one of its theme's (pois.json themes)" % [entry.theme, entry.name, id])
			elif not PoiTable.landmark_rooms(landmark).any(func(type: Variant) -> bool: return str(type) in entry.types):
				found.append("%s/%s: it serves no room type landmark %s can name" % [entry.theme, entry.name, id])
	var shapes := PmcAi.dict(FloorConfig.data().get("shapes"))
	for theme: String in PmcAi.dict(FloorConfig.data().get("themes")):
		var pool := for_theme(theme)
		for type in ["start", "secret", "locked", "supply", "treasure", "trader", "extraction", "loot"]:
			if fitting(pool, type, "1x1", RoomTemplate.edges_of([Vector2i.ZERO])).is_empty():
				found.append("rooms: %s has no 1x1 %s template with a door on every side" % [theme, type])
		for type in ["boss", "challenge"]:
			if not pool.any(func(entry: Dictionary) -> bool: return type in entry.types):
				found.append("rooms: %s has no %s template" % [theme, type])
		for shape: String in shapes:
			if float(shapes[shape]) > 0.0 and fitting(pool, "combat", shape, RoomTemplate.edges_of(FloorConfig.SHAPES.get(shape, []))).is_empty():
				found.append("rooms: %s has no %s Combat template with a door on every edge" % [theme, shape])
	return found
