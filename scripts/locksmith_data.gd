extends RefCounted
# Builds the door codes and the documents on the Locksmith's computer.
# All the TEXT lives in the level file (levels/level_01.gd). This file only decides, from the
# heist seed, which nickname and which person go with which door, so every player's game agrees.
#
# Nothing here tells the Locksmith the answers: he has to read the files and put the
# clues together himself. One random door gets no "whose" file at all, so its code can only
# be found by elimination.

const DAYS := ["Mon", "Tue", "Wed", "Thu", "Fri"]

var codes := {}
var labels := {}
var people := {}
var rooms := {}
var order: Array = []   # door ids in the (shuffled) order the Locksmith sees them
var docs: Array = []    # every document on the computer
var apps: Array = []    # [{id, name}] the places the files live
var intro := ""
var blind_id := -1      # the door with no paper trail

func generate(seed_value: int, door_rooms: Dictionary, level: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	if seed_value == 0:
		rng.randomize()
	else:
		rng.seed = seed_value
	apps = level["APPS"]
	intro = level.get("LOCKSMITH_INTRO", "")
	var pool: Array = (level["LABELS"] as Array).duplicate()
	_shuffle(pool, rng)
	var people_pool: Dictionary = level["PEOPLE"]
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
		var names: Array = people_pool.get(room, ["Somebody"])
		people[id] = names[rng.randi_range(0, names.size() - 1)]
		n += 1
	order = door_rooms.keys()
	_shuffle(order, rng)
	var ids: Array = door_rooms.keys()
	if ids.size() > 1:
		blind_id = ids[rng.randi_range(0, ids.size() - 1)]
	_make_docs(rng, level)

func _make_docs(rng: RandomNumberGenerator, level: Dictionary) -> void:
	docs.clear()
	var clues: Dictionary = level["CLUES"]
	var decoys: Dictionary = level["DECOYS"]
	var people_pool: Dictionary = level["PEOPLE"]
	var used_people := {}

	for id in rooms.keys():
		used_people[people[id]] = true
		if id == blind_id:
			continue   # no file ever links this door's old nickname to anyone
		var vars := _vars(labels[id], people[id], rooms[id])
		for kind in ["whose", "where"]:
			_add_clue(clues[kind], vars, rng)

	for app in decoys.keys():
		for d in decoys[app]:
			docs.append(_doc(app, d[0], d[1], {}, rng))

	# website entries for staff who don't matter (what they say is true, it just isn't useful)
	var where_web: Array = clues["where"].get("web", [])
	if not where_web.is_empty():
		for room in people_pool.keys():
			for p in people_pool[room]:
				if not used_people.has(p) and rng.randi() % 2 == 0:
					var t: Array = where_web[rng.randi_range(0, where_web.size() - 1)]
					docs.append(_doc("web", t[0], t[1], _vars("", p, room), rng))
	_shuffle(docs, rng)

# picks a random place (email, note, photo, web), then a random file template from it
func _add_clue(by_app: Dictionary, vars: Dictionary, rng: RandomNumberGenerator) -> void:
	var places: Array = by_app.keys()
	if places.is_empty():
		return
	var app: String = places[rng.randi_range(0, places.size() - 1)]
	var list: Array = by_app[app]
	var t: Array = list[rng.randi_range(0, list.size() - 1)]
	docs.append(_doc(app, t[0], t[1], vars, rng))

func _vars(label: String, person: String, room: String) -> Dictionary:
	return {"label": label, "person": person, "room": room, "room_l": room.to_lower()}

func _doc(app: String, title: String, body: String, vars: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var stamp := "%s %d:%02d" % [DAYS[rng.randi_range(0, DAYS.size() - 1)], rng.randi_range(8, 17), rng.randi_range(0, 59)]
	return {
		"app": app,
		"title": "%s  (%s)" % [title.format(vars), stamp],
		"body": body.format(vars),
		"delay": 0.8 + rng.randf() * 1.2,   # seconds the file takes to open: this is what keeps him busy
		"read": false,
	}

func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp

# what the Runner's notebook shows when there is no Locksmith on the team
func notebook_text() -> String:
	var lines := PackedStringArray(["NOTEBOOK (the new door codes, and what the old code was called)"])
	for id in order:
		lines.append("%s  -  \"%s\"" % [codes[id], labels[id]])
	return "\n".join(lines)
