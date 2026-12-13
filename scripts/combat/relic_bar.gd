class_name RelicBar
extends RefCounted
## The Relic bar (DESIGN.md §6.10; plan E21b): the relics you've picked up this raid (RelicTable ids),
## up to capacity() (relics.json bar slots, more with a "slots" relic such as the Charm Bracelet, up to
## max_slots). Raid-only: it rides along between floors (RaidController.carry_out()/carry_in()), is lost
## with the raid if you die, and converts to roubles and Drip if you extract (RelicConversion). Not a
## grid: relics are never items.
##
## What it adds: stats() (every relic's "stats" and those of the synergies that apply, added up, each
## within its cap: relics.json stats; Crown of the Deep's damage_per_floor × floors_down into damage) and
## modules() (every relic's effect modules and those of the synergies that apply, for
## EffectModules.combine() on top of the gun in hand: realistic or special). The holder (Player) hands
## them to its Weapon and reads the rest itself (move speed, stamina, armor, vision, triggers).
##
## Synergies (SynergyTable): set_guns() says which guns are in the weapon slots and which is in hand;
## active are the synergies every need of which is held, and applying() those whose bonus applies with
## the gun in hand. A synergy that turns active emits synergy_found (the SYNERGY! popup, the Codex).

## The relics or the guns changed (the HUD's Relic bar redraws).
signal changed
## Synergy `id` just turned active.
signal synergy_found(id: String)

var ids: Array[String] = []
## Floors below the floor this raid started on (Crown of the Deep).
var floors_down := 0
## The synergies every need of which is held right now.
var active: Array[String] = []
var _guns: Array[ItemData] = []
var _hand: ItemData
var _stats := {}
var _modules: Array = []
var _combined := {}
var _applying: Array[String] = []


## The slots the bar has now.
func capacity() -> int:
	return capacity_with(ids)


## The slots a bar holding `list` would have.
static func capacity_with(list: Array[String]) -> int:
	var extra := 0.0
	for id in list:
		extra += float(PmcAi.dict(RelicTable.get_relic(id).get("stats")).get("slots", 0.0))
	return clampi(RelicTable.base_slots() + int(extra), 1, RelicTable.max_slots())


func is_full() -> bool:
	return ids.size() >= capacity()


func has(id: String) -> bool:
	return id in ids


## Puts relic `id` in a free slot. False if the bar is full or there's no such relic.
func add(id: String) -> bool:
	if is_full() or not RelicTable.has(id):
		return false
	ids.append(id)
	_refresh()
	return true


## True if relic `id` can take the place of the one in slot `index`: the bar still has room for all
## of them after (swapping out a relic that adds a slot in use can't).
func can_swap(index: int, id: String) -> bool:
	if index < 0 or index >= ids.size() or not RelicTable.has(id):
		return false
	var list := ids.duplicate()
	list[index] = id
	return capacity_with(list) >= list.size()


## Relic `id` takes slot `index`'s place; returns the one it replaced ("" if it can't: can_swap()).
func swap(index: int, id: String) -> String:
	if not can_swap(index, id):
		return ""
	var old := ids[index]
	ids[index] = id
	_refresh()
	return old


## Takes slot `index`'s relic out; returns it ("" if it can't: the bar would overflow).
func remove_at(index: int) -> String:
	if index < 0 or index >= ids.size():
		return ""
	var list := ids.duplicate()
	list.remove_at(index)
	if capacity_with(list) < list.size():
		return ""
	var old := ids[index]
	ids = list
	_refresh()
	return old


## Empties the bar (a new raid).
func clear() -> void:
	ids.clear()
	active.clear()
	_refresh()


## The guns in the weapon slots and the one in hand (Player, on every change).
func set_guns(guns: Array[ItemData], hand: ItemData) -> void:
	if guns == _guns and hand == _hand:
		return
	_guns = guns.duplicate()
	_hand = hand
	_refresh()


## Sets how many floors below the start you are (Crown of the Deep).
func set_floors_down(count: int) -> void:
	if count != floors_down:
		floors_down = maxi(count, 0)
		_refresh()


## The bar's stat `key` (0 if nothing changes it).
func stat(key: String) -> float:
	return float(_stats.get(key, 0.0))


## Every stat the bar changes, added up and capped.
func stats() -> Dictionary:
	return _stats


## The module sets of the relics and of the synergies that apply (for EffectModules.combine()).
func modules() -> Array:
	return _modules


## modules() combined: what the holder reads (on_roll, on_dodge, on_room_clear, on_descend, slow-mo and
## money scales, roll_spin).
func combined() -> Dictionary:
	return _combined


## The active synergies whose bonus applies with the gun in hand.
func applying() -> Array[String]:
	return _applying


## For the save and the carry between floors: the relics and the synergies already announced.
func to_save() -> Dictionary:
	return {"ids": ids.duplicate(), "active": active.duplicate()}


## Back from to_save() (no popup for synergies that were active already).
func from_save(entry: Dictionary) -> void:
	ids.clear()
	for id: Variant in entry.get("ids", []):
		if RelicTable.has(str(id)) and ids.size() < RelicTable.max_slots():
			ids.append(str(id))
	active.clear()
	for id: Variant in entry.get("active", []):
		active.append(str(id))
	_refresh()


func _refresh() -> void:
	var was := active.duplicate()
	active = SynergyTable.active(_guns, ids)
	_applying.clear()
	for id in active:
		if SynergyTable.applies(id, _hand):
			_applying.append(id)
	var totals := {}
	_modules = []
	for id in ids:
		var relic := RelicTable.get_relic(id)
		_add_stats(totals, PmcAi.dict(relic.get("stats")))
		if not PmcAi.dict(relic.get("effects")).is_empty():
			_modules.append(relic.effects)
	for id in _applying:
		var synergy := SynergyTable.get_synergy(id)
		_add_stats(totals, PmcAi.dict(synergy.get("stats")))
		if not PmcAi.dict(synergy.get("effects")).is_empty():
			_modules.append(synergy.effects)
	if totals.has("damage_per_floor"):
		totals.damage = float(totals.get("damage", 0.0)) + float(totals.damage_per_floor) * floors_down
	_stats = {}
	for key: String in totals:
		var limit := RelicTable.stat_cap(key)
		_stats[key] = clampf(float(totals[key]), -limit, limit)
	_combined = EffectModules.combine(_modules) if not _modules.is_empty() else {}
	changed.emit()
	for id in active:
		if not id in was:
			synergy_found.emit(id)


static func _add_stats(totals: Dictionary, adding: Dictionary) -> void:
	for key: String in adding:
		totals[key] = float(totals.get(key, 0.0)) + float(adding[key])
