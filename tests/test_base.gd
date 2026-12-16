extends SceneTree
## Base of every test suite (tests/<name>_test.gd: `extends "res://tests/test_base.gd"`, then override
## run()). It waits for the autoloads, runs run(), prints the final line ("PASS: 0 failure(s)" or
## "FAIL: n failure(s)") and exits 1 when a check failed. Helpers: section(), check(), wait(),
## frames(), item(), items(), fresh_profile(); for the projectile budget, steady_ticks() and
## check_effects_cost() (rounds with effects timed against plain rounds alongside them).
## Suites load game scripts with load("res://...") (class names can be stale in -s scripts).

const ITEM := "res://scripts/inventory/item_instance.gd"

var fails := 0
var checks := 0
## The autoloads, set before run().
var gs: Node
var db: Node
var sm: Node


func _initialize() -> void:
	await process_frame
	gs = root.get_node("GameState")
	db = root.get_node("ItemDB")
	sm = root.get_node("SaveManager")
	await run()
	finish()


## The suite: override it. May await.
func run() -> void:
	pass


## Prints a section header.
func section(title: String) -> void:
	print(title)


## One assertion: prints "  ok   <what>" or "  FAIL <what>" and returns `condition`.
func check(condition: bool, what: String) -> bool:
	checks += 1
	if condition:
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)
	return condition


## Prints the final line and quits (1 if a check failed).
func finish() -> void:
	print("PASS: 0 failure(s) (%d checks)" % checks if fails == 0 else "FAIL: %d failure(s) (%d checks)" % [fails, checks])
	quit(1 if fails > 0 else 0)


## Waits `seconds` of game time (physics frames at --fixed-fps 60).
func wait(seconds: float) -> void:
	var ticks := int(ceil(seconds * 60.0))
	for i in ticks:
		await physics_frame


## Waits `count` process frames.
func frames(count: int) -> void:
	for i in count:
		await process_frame


## A new item instance of `id` (a stack of `amount`).
func item(id: String, amount := 1) -> RefCounted:
	return load(ITEM).create(id, amount)


## `list` as the Array[ItemInstance] the game's functions want.
func items(list: Array) -> Array:
	return Array(list, TYPE_OBJECT, &"RefCounted", load(ITEM))


## A new profile (faction 0: BEAR, 1: USEC) with no save file on disk.
func fresh_profile(faction := 0) -> void:
	sm.delete_save()
	gs.new_profile(gs.Faction.USEC if faction == 1 else gs.Faction.BEAR)


# --- Timing the projectile update (the budget checks) ----------------------------------------------

## Windows of each kind in a budget measurement, alternating (effects, plain, effects, ...): the
## quietest of each kind counts. The shared test machine runs up to 60% slower for a second or more at
## a time, and its hiccups only ever add time.
const BUDGET_WINDOWS := 4
## Ticks timed in each window, after BUDGET_WARMUP untimed ones (rounds put in flight together settle
## together, a burst no fight makes: a gun fires them over time).
const BUDGET_TICKS := 60
const BUDGET_WARMUP := 5


## The projectile update timed at a steady `count` live rounds, as in a fight that goes on: before every
## tick `fire` (a Callable taking how many it has fired so far) puts rounds in flight until `count` are
## live (firing isn't part of the update's time). `before` (optional, taking the tick's index) runs just
## before each tick and returns microseconds of its own to count (a beam); `after` (optional, taking the
## index) runs just after each tick. The first BUDGET_WARMUP ticks aren't timed. Returns {"ticks": each
## timed tick's microseconds, "fewest": the fewest live after a timed tick, "fired": rounds fired}.
func steady_ticks(projectiles: Node, count: int, fire: Callable, before := Callable(), after := Callable()) -> Dictionary:
	var times: Array[int] = []
	var fewest := count
	var fired := 0
	for i in BUDGET_WARMUP + BUDGET_TICKS:
		while projectiles.live_count() < count:
			fire.call(fired)
			fired += 1
		var own := int(before.call(i)) if before.is_valid() else 0
		await physics_frame
		if i >= BUDGET_WARMUP:
			times.append(projectiles.last_update_usec + own)
			fewest = mini(fewest, projectiles.live_count())
		if after.is_valid():
			after.call(i)
	return {"ticks": times, "fewest": fewest, "fired": fired}


## Average milliseconds a tick of `ticks` (microseconds).
func average_ms(ticks: Array[int]) -> float:
	var total := 0
	for tick in ticks:
		total += tick
	return total / 1000.0 / maxi(ticks.size(), 1)


## Milliseconds 9 ticks of 10 of `ticks` stay within.
func ninth_ms(ticks: Array[int]) -> float:
	var sorted := ticks.duplicate()
	sorted.sort()
	return sorted[sorted.size() * 9 / 10] / 1000.0 if not sorted.is_empty() else 0.0


## The lowest of `measure` (a Callable taking an array of tick microseconds and returning ms) over
## `windows`: the machine's hiccups only ever add time, so the lowest is the truest measure.
func quietest(windows: Array, measure: Callable) -> float:
	var best := INF
	for window: Array[int] in windows:
		best = minf(best, float(measure.call(window)))
	return best


## Rounds with effects against plain rounds timed alongside them (the same count in the same arena, in
## alternate windows, so both meet the machine in the same moments): the quietest window of each kind
## counts, on average and in 9 ticks of 10 (each taken over the windows on its own), and the effects may
## cost at most `ratio` times the plain rounds on both. A ratio holds on any machine; a time in ms
## depends on the machine (ProjectileTable.effects_ratio()).
func check_effects_cost(effects: Array, plain: Array, ratio: float, what: String) -> bool:
	var fx_average := quietest(effects, average_ms)
	var bare_average := quietest(plain, average_ms)
	var fx_ninth := quietest(effects, ninth_ms)
	var bare_ninth := quietest(plain, ninth_ms)
	var on_average := fx_average / maxf(bare_average, 0.001)
	var typical := fx_ninth / maxf(bare_ninth, 0.001)
	var fx_averages: Array[String] = []
	var bare_averages: Array[String] = []
	for window: Array[int] in effects:
		fx_averages.append("%.2f" % average_ms(window))
	for window: Array[int] in plain:
		bare_averages.append("%.2f" % average_ms(window))
	return check(on_average <= ratio and typical <= ratio,
		"%s: %.2fx plain rounds timed alongside on average (%.2f against %.2f ms a tick), %.2fx in 9 ticks of 10 (%.2f against %.2f ms); at most %.1fx (the quietest of %d windows of %d ticks each; averages %s ms with effects, %s ms plain)"
		% [what, on_average, fx_average, bare_average, typical, fx_ninth, bare_ninth, ratio, effects.size(), BUDGET_TICKS,
			", ".join(fx_averages), ", ".join(bare_averages)])
