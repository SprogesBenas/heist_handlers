extends RefCounted
# Door codes, labels and clues. Built from the heist seed, so every player's game agrees.

const LABELS := ["Dave's birthday", "the usual", "back-door-ish", "the boss's favorite",
		"sticky note under a keyboard", "123 but fancier", "the year of the merger", "what the intern guessed"]
const PEOPLE := {
	"ACCOUNTING": ["Linda", "Pete", "Marguerite"],
	"BREAK ROOM": ["Dave", "Sandra", "Kevin"],
	"HR": ["Brenda", "Gary", "Tamika"],
	"EXECUTIVE OFFICE": ["Mr. Hargrove", "Ms. Okafor", "Big Tony"],
}

var codes := {}
var labels := {}
var people := {}
var rooms := {}
var order: Array = []   # door ids in the (shuffled) order the Locksmith sees them
var levels := {}        # door id -> clue level, only used on the Locksmith's screen

func generate(seed_value: int, door_rooms: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	if seed_value == 0:
		rng.randomize()
	else:
		rng.seed = seed_value
	var pool: Array = LABELS.duplicate()
	_shuffle(pool, rng)
	var used := {}
	var n := 0
	for id in door_rooms.keys():
		var room: String = door_rooms[id]
		rooms[id] = room
		var code := ""
		while code == "" or used.has(code):
			code = "%04d" % rng.randi_range(1000, 9999)
		used[code] = true
		codes[id] = code
		labels[id] = pool[n % pool.size()]
		var names: Array = PEOPLE.get(room, ["Somebody"])
		people[id] = names[rng.randi_range(0, names.size() - 1)]
		levels[id] = 0
		n += 1
	order = door_rooms.keys()
	_shuffle(order, rng)

func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp

func reveal(id: int) -> void:
	levels[id] = mini(levels[id] + 1, 2)

func clue_text(id: int, level: int) -> String:
	var text := "\"%s\"" % labels[id]
	if level >= 1:
		text += "\n        used by %s" % people[id]
	if level >= 2:
		text += "\n        opens the %s door" % rooms[id]
	return text

func notebook_text() -> String:
	var lines := PackedStringArray(["NOTEBOOK (no Locksmith on the team)"])
	for id in order:
		lines.append("%s  -  \"%s\"" % [codes[id], labels[id]])
	return "\n".join(lines)
