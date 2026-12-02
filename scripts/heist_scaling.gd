extends RefCounted
# Phase 10: how a heist changes with the number of players, and the random parts of a heist.
#
# Everything here is decided from the shared heist seed (Net.heist_seed) and the number of players, so every player's
# copy of the building ends up identical (the host runs the guards, but the others must spawn the same number of them).
# All the numbers are meant to be tuned by you after playtests: this is the only place to change them.
#
# A level file can override the scaling table with  const GUARD_SCALING := {2: {"guards": 1, "speed": 1.0}, ...}
# and the amount of random clutter with  const HIDING_KEEP := 0.75  and  const PROPS_KEEP := 0.8  (fractions 0..1).

# players in the heist (Runner + Handlers) -> number of guards and a speed multiplier for ALL of his speeds (patrol, investigate, chase)
const PLAYER_TABLE := {
	1: {"guards": 1, "speed": 0.9},    # (testing alone)
	2: {"guards": 1, "speed": 1.0},
	3: {"guards": 1, "speed": 1.1},
	4: {"guards": 2, "speed": 1.1},
	5: {"guards": 2, "speed": 1.2},
}
const HIDING_KEEP := 1.0          # this fraction of a level's hiding boxes is used in each heist (random ones are left out): 1.0 = all of them, nothing is randomized ...
const HIDING_MIN := 3             # ... but never fewer than this many
const PROPS_KEEP := 1.0           # this fraction of the furniture groups (a mop and its bucket are one group) is used (1.0 = all)
const MIN_START_DIST := 12        # a guard never starts closer than this many cells (Manhattan) to the elevator
const MIN_GUARD_SPACING := 8      # two guards never start closer than this many cells to each other

static func settings(player_count: int, level: Dictionary) -> Dictionary:
	var table: Dictionary = level.get("GUARD_SCALING", PLAYER_TABLE)
	var n := clampi(player_count, 1, 5)
	while n > 1 and not table.has(n):
		n -= 1
	return table.get(n, {"guards": 1, "speed": 1.0})

# keeps `keep` of the items (at least min_keep), chosen with the rng, in their original order
static func pick_subset(items: Array, keep: float, min_keep: int, rng: RandomNumberGenerator) -> Array:
	var n := items.size()
	var want := clampi(roundi(n * keep), mini(min_keep, n), n)
	if want >= n:
		return items.duplicate()
	var idx: Array = range(n)
	_shuffle(idx, rng)
	var chosen := {}
	for i in want:
		chosen[idx[i]] = true
	var out: Array = []
	for i in n:
		if chosen.has(i):
			out.append(items[i])
	return out

# furniture: the pieces that stand in the same cell against the same wall stay together (the mop and its bucket)
static func pick_props(props: Array, keep: float, rng: RandomNumberGenerator) -> Array:
	var groups: Array = []   # each: an Array of specs
	var index := {}
	for spec in props:
		var key := "%s|%s" % [str(spec.get("cell", "")), str(spec.get("wall", ""))]
		if not index.has(key):
			index[key] = groups.size()
			groups.append([])
		groups[index[key]].append(spec)
	var kept := pick_subset(groups, keep, 0, rng)
	var out: Array = []
	for g in kept:
		out.append_array(g)
	return out

# The guards' routes. base_routes = the level's routes (one per guard, at least one), count = how many guards there are.
# Every route is a loop, so it may start at any waypoint and run either way round: that is what changes between heists.
# Guards beyond the level's own routes walk another guard's loop, started somewhere else (and often the other way round).
static func make_routes(base_routes: Array, count: int, start_cell: Vector2i, rng: RandomNumberGenerator) -> Array:
	var routes: Array = []
	var starts: Array = []
	for i in count:
		var base: Array = base_routes[i % base_routes.size()]
		var best: Array = base
		for attempt in 30:
			var cand := _variant(base, rng, i >= base_routes.size() and attempt == 0)
			var s: Vector2i = cand[0]
			if absi(s.x - start_cell.x) + absi(s.y - start_cell.y) < MIN_START_DIST:
				continue
			var ok := true
			for o in starts:
				if absi(s.x - o.x) + absi(s.y - o.y) < MIN_GUARD_SPACING:
					ok = false
			best = cand
			if ok:
				break
		routes.append(best)
		starts.append(best[0])
	return routes

static func _variant(base: Array, rng: RandomNumberGenerator, half_turn: bool) -> Array:
	var n := base.size()
	var shift := rng.randi_range(0, n - 1)
	if half_turn:
		shift = (n / 2 + rng.randi_range(0, maxi(n / 4, 1))) % n   # the other half of the loop
	var out: Array = []
	for i in n:
		out.append(base[(shift + i) % n])
	if rng.randf() < 0.5:
		out.reverse()
	return out

static func _shuffle(a: Array, rng: RandomNumberGenerator) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = a[i]
		a[i] = a[j]
		a[j] = t
