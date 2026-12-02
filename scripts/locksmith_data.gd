extends RefCounted
# Builds the door codes and the documents on the Locksmith's computer.
#
# HOW IT WORKS NOW
# - Every locked door has its own 4-digit code. The Locksmith sees a list of ALL the doors
#   (plaque name + colour) and has to work out each code, one by one.
# - The Locksmith's files give PART of each code: the first two digits, the last two, the middle
#   two, one digit at a given place, or a property ("a double", "no repeats"). Now and then a door
#   has a file with the whole code. Every file is written like a real email, note, chat or web page.
# - The rest comes from the Runner: the keys of a door's keypad that are worn out are the digits
#   that are in that door's code (the Runner reads them out). Worn keys say WHICH digits, the files
#   say WHERE they go.
# - The game checks (by brute force over all 10000 codes) that the files + the worn keys of a door
#   leave exactly ONE possible code. It also tries to make sure the files alone are not enough,
#   so the Runner's worn keys always matter (except for a door that got a full-code file).
# - All TEXT templates are in CLUE_TEXT below. Decoy files still come from the level file (DECOYS).
#   Names of people come from the level file's PEOPLE (optional).

const DAYS := ["Mon", "Tue", "Wed", "Thu", "Fri"]
const ORDINALS := ["first", "second", "third", "fourth"]
const FALLBACK_NAMES := ["Linda", "Pete", "Dave", "Sandra", "Kevin", "Brenda", "Gary", "Tamika"]
const MAX_CLUES_PER_DOOR := 6
const SURNAMES := ["Hartley", "Okafor", "Lindqvist", "Novak", "Duarte", "Whitaker", "Brandt", "Castellano", "Moreau", "Tanaka"]
const PHONE_COUNT := 3          # how many rooms have a phone the Hacker can ring
const NOISE_PER_DOOR := 3       # filler files per door that mention the room but give no digits, so searching a room name finds more than clues
const MIN_DIGITS_BY_ROOM := 3   # searching a room name in the files must turn up at least this many digits of its code
const FULL_CODE_CHANCE := 0.5   # chance that one door per heist gets a file with its whole code (needs 3+ doors)
const DEFAULT_APPS := [
	{"id": "email", "name": "Old Emails"},
	{"id": "note", "name": "Trash Notes"},
	{"id": "photo", "name": "Photos"},
	{"id": "web", "name": "Company Website"},
]
const DEFAULT_INTRO := "Every locked door now has a keypad, and nobody wrote the codes down. Dig through the old files and work out the code of each door below. The files tell you PART of a code. Search for a room name to find the files about its door. The Runner can tell you which keys on a keypad are worn out: those digits are in the code."

var codes := {}      # door id -> "4558"
var worn := {}       # door id -> [4, 5, 8]   the digits whose keys are worn out
var rooms := {}
var colors := {}     # door id -> plaque colour (filled in by the building)
var partial := {}    # door id -> "4__8"      what the Runner's notebook shows when nobody plays the Locksmith
var reserved_people := {}   # names of the phone owners
var phones: Array = []   # [{"number": "555-0142", "room": door id, "person": "Mary"}]  the Hacker knows the numbers, not the rooms
var plans := {}      # door id -> the pieces of the code the files give away (kept for testing)
var order: Array = []
var docs: Array = []
var apps: Array = []
var intro := ""
var _all: PackedStringArray = PackedStringArray()

func generate(seed_value: int, door_rooms: Dictionary, level: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	if seed_value == 0:
		rng.randomize()
	else:
		rng.seed = seed_value
	apps = level.get("APPS", DEFAULT_APPS)
	intro = level.get("CODE_INTRO", DEFAULT_INTRO)
	for i in 10000:
		_all.append("%04d" % i)

	var used := {}
	var ids: Array = door_rooms.keys()
	for id in ids:
		rooms[id] = door_rooms[id]
		var code := ""
		while code == "" or used.has(code) or _digit_set(code).length() < 2:
			code = _all[rng.randi_range(0, 9999)]
		used[code] = true
		codes[id] = code
		var w: Array = []
		for ch in _digit_set(code):
			w.append(int(ch))
		worn[id] = w
		# notebook fallback (nobody plays the Locksmith). If a digit appears more than once in the code, the notebook shows where
		# (5715 -> "5 _ _ 5"): with the worn keys that leaves only a few orders to try. Otherwise two random places are readable.
		var show: Array = _repeated_places(code)
		if show.is_empty():
			var keep := [0, 1, 2, 3]
			_shuffle(keep, rng)
			show = keep.slice(0, 2)
		var chars := PackedStringArray()
		for p in 4:
			chars.append(code[p] if show.has(p) else "_")
		partial[id] = " ".join(chars)
	order = ids.duplicate()
	_shuffle(order, rng)
	_make_docs(rng, level, used)

# the places of the digit that is in the code most often, if it is in it more than once (5715 -> [0, 3]); otherwise []
func _repeated_places(code: String) -> Array:
	var best_digit := ""
	var best_count := 1
	for p in 4:
		var n := code.count(code[p])
		if n > best_count:
			best_count = n
			best_digit = code[p]
	var out: Array = []
	if best_digit != "":
		for p in 4:
			if code[p] == best_digit:
				out.append(p)
	return out

# ---------- documents ----------
func _make_docs(rng: RandomNumberGenerator, level: Dictionary, used: Dictionary) -> void:
	docs.clear()
	var people_pool: Dictionary = level.get("PEOPLE", {})
	var app_ids: Array = []
	for a in apps:
		app_ids.append(a["id"])

	_make_phones(rng, people_pool, app_ids)   # first, so the people who own a phone are not used as "someone else" in other files

	var full_id := -1
	if order.size() >= 3 and rng.randf() < FULL_CODE_CHANCE:
		full_id = order[rng.randi_range(0, order.size() - 1)]

	for id in order:
		var room: String = rooms[id]
		var clues: Array = [{"k": "full", "n": codes[id]}] if id == full_id else _plan_clues(id, rng)
		plans[id] = clues
		for c in clues:
			var vars := _vars(room, people_pool, rng)
			vars["n"] = c.get("n", "")
			vars["d"] = c.get("d", "")
			vars["ord"] = ORDINALS[c["p"]] if c.has("p") else ""
			_add_doc(CLUE_TEXT[c["k"]], app_ids, vars, rng)

	# filler: everyday files that name the room but say nothing about its code
	var fillers: Array = []
	for app in NOISE_TEXT.keys():
		if app_ids.has(app):
			for t in NOISE_TEXT[app]:
				fillers.append([app, t[0], t[1]])
	for id in order:
		var mine: Array = fillers.duplicate()
		_shuffle(mine, rng)
		for t in mine.slice(0, NOISE_PER_DOOR):
			docs.append(_doc(t[0], t[1], t[2], _vars(rooms[id], people_pool, rng), rng))

	var decoys: Dictionary = level.get("DECOYS", {})
	for app in decoys.keys():
		for d in decoys[app]:
			docs.append(_doc(app, d[0], d[1], {}, rng))

	# a few files full of numbers that are NOT door codes
	var pins: Array = PIN_DECOYS.duplicate()
	_shuffle(pins, rng)
	for t in pins.slice(0, 2):
		if not app_ids.has(t[0]):
			continue
		var pin := ""
		while pin == "" or used.has(pin):
			pin = _all[rng.randi_range(0, 9999)]
		docs.append(_doc(t[0], t[1], t[2], {"pin": pin}, rng))
	_shuffle(docs, rng)

# ---------- phones ----------
# Some rooms have a phone. The Hacker is given the NUMBERS only. To learn which room a number rings in he can call it and
# ask the others, or the Locksmith can search the files: one file links the number to a person, another says where the person works.
func _make_phones(rng: RandomNumberGenerator, people_pool: Dictionary, app_ids: Array) -> void:
	phones.clear()
	var ids: Array = order.duplicate()
	_shuffle(ids, rng)
	var used_numbers := {}
	var used_people := {}
	for id in ids.slice(0, mini(PHONE_COUNT, ids.size())):
		var room: String = rooms[id]
		var names: Array = people_pool.get(room, FALLBACK_NAMES)
		var unique: Array = []   # names that only work in this room, so a name points to exactly one room
		for n in names:
			var elsewhere := false
			for r in people_pool.keys():
				if r != room and people_pool[r].has(n):
					elsewhere = true
			if not elsewhere:
				unique.append(n)
		var person: String = ""
		if not unique.is_empty():
			person = unique[rng.randi_range(0, unique.size() - 1)]
		else:
			# every name is shared with another room: add a surname so the full name points to ONE room
			var sur: String = SURNAMES[rng.randi_range(0, SURNAMES.size() - 1)]
			person = "%s %s" % [names[rng.randi_range(0, names.size() - 1)], sur]
			while used_people.has(person):
				sur = SURNAMES[rng.randi_range(0, SURNAMES.size() - 1)]
				person = "%s %s" % [names[rng.randi_range(0, names.size() - 1)], sur]
		used_people[person] = true
		reserved_people[person] = true
		var number := _phone_number(rng, used_numbers)
		phones.append({"number": number, "room": id, "person": person})
		# the file that links the number to the person (a directory, a note or a phone screen)
		var extras: Array = ["Reception", "Facilities", "IT Support", "Cleaning crew", "Front gate"]
		_shuffle(extras, rng)
		var extra1: String = extras[0]
		var extra2: String = extras[1]
		var vars := {"person": person, "number": number, "room": room, "room_l": room if room.length() <= 3 else room.to_lower(),
			"extra1": extra1, "num1": _phone_number(rng, used_numbers), "extra2": extra2, "num2": _phone_number(rng, used_numbers),
			"other": "Reception"}
		_add_doc(PHONE_NUMBER_TEXT, app_ids, vars, rng)
		# the file that says where the person works
		_add_doc(PHONE_ROOM_TEXT, app_ids, vars, rng)

func _phone_number(rng: RandomNumberGenerator, used: Dictionary) -> String:
	var n := ""
	while n == "" or used.has(n):
		n = "555-%04d" % rng.randi_range(100, 9999)
	used[n] = true
	return n

# Chooses which pieces of a code the files will give away. Starts from "every code that uses exactly the
# worn digits" and keeps adding a piece until only the real code is left.
func _plan_clues(id: int, rng: RandomNumberGenerator) -> Array:
	var code: String = codes[id]
	var wset := _digit_set(code)
	var by_worn: Array = []
	var by_files: Array = []   # what is left if you only had the files (no worn keys)
	for c in _all:
		by_files.append(c)
		if _digit_set(c) == wset:
			by_worn.append(c)
	var chosen: Array = []
	var known := {}   # the places (0-3) of the code that the files have given away so far
	var tries := 0
	# keep going until the code is down to one candidate AND the files give away enough places
	while (by_worn.size() > 1 or known.size() < MIN_DIGITS_BY_ROOM) and chosen.size() < MAX_CLUES_PER_DOOR:
		tries += 1
		var cl := _random_clue(code, rng)
		if cl.is_empty() or chosen.has(cl):
			if tries > 400:
				break
			continue
		var new_places := 0
		for p in _places(cl):
			if not known.has(p):
				new_places += 1
		var nw: Array = by_worn.filter(func(x): return _matches(x, cl))
		var needs_places: bool = known.size() < MIN_DIGITS_BY_ROOM and new_places > 0
		if nw.size() >= by_worn.size() and not needs_places:
			continue   # teaches nothing new
		var nf: Array = by_files.filter(func(x): return _matches(x, cl))
		# keep the worn keys useful: don't let the files alone give the answer, unless nothing else works
		if nf.size() <= 1 and tries < 150:
			continue
		by_worn = nw
		by_files = nf
		chosen.append(cl)
		for p in _places(cl):
			known[p] = true
		if tries > 600:
			break
	if by_worn.size() > 1 or known.size() < MIN_DIGITS_BY_ROOM:
		chosen.append({"k": "full", "n": code})   # safety net, should basically never happen
	return chosen

# which places of the code (0 = first digit) a piece gives away
func _places(c: Dictionary) -> Array:
	match c["k"]:
		"first2": return [0, 1]
		"last2": return [2, 3]
		"mid2": return [1, 2]
		"digit": return [c["p"]]
		"full": return [0, 1, 2, 3]
	return []

func _random_clue(code: String, rng: RandomNumberGenerator) -> Dictionary:
	var kinds: Array = ["first2", "first2", "last2", "last2", "mid2", "mid2", "digit", "digit", "digit"]
	if _has_double(code):
		kinds.append("double")
	if _digit_set(code).length() == 4:
		kinds.append("distinct")
	var k: String = kinds[rng.randi_range(0, kinds.size() - 1)]
	match k:
		"first2": return {"k": k, "n": code.substr(0, 2)}
		"last2": return {"k": k, "n": code.substr(2, 2)}
		"mid2": return {"k": k, "n": code.substr(1, 2)}
		"digit":
			var p := rng.randi_range(0, 3)
			return {"k": k, "p": p, "d": code[p]}
	return {"k": k}

func _matches(code: String, c: Dictionary) -> bool:
	match c["k"]:
		"first2": return code.substr(0, 2) == c["n"]
		"last2": return code.substr(2, 2) == c["n"]
		"mid2": return code.substr(1, 2) == c["n"]
		"digit": return code[c["p"]] == c["d"]
		"double": return _has_double(code)
		"distinct": return _digit_set(code).length() == 4
		"full": return code == c["n"]
	return true

func _has_double(code: String) -> bool:
	for i in 3:
		if code[i] == code[i + 1]:
			return true
	return false

# the digits used in a code, sorted, each once: "4558" -> "458"
func _digit_set(code: String) -> String:
	var seen := {}
	for ch in code:
		seen[ch] = true
	var keys: Array = seen.keys()
	keys.sort()
	return "".join(keys)

func _vars(room: String, people_pool: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var mine: Array = people_pool.get(room, FALLBACK_NAMES)
	var person: String = mine[rng.randi_range(0, mine.size() - 1)]
	var everyone: Array = []
	for r in people_pool.keys():
		for p in people_pool[r]:
			if p != person and not reserved_people.has(p):
				everyone.append(p)
	if everyone.is_empty():
		for p in FALLBACK_NAMES:
			if p != person:
				everyone.append(p)
	var other: String = everyone[rng.randi_range(0, everyone.size() - 1)]
	return {"room": room, "room_l": room if room.length() <= 3 else room.to_lower(), "person": person, "other": other}

# picks a random place, then a random file template from it
func _add_doc(by_app: Dictionary, app_ids: Array, vars: Dictionary, rng: RandomNumberGenerator) -> void:
	var places: Array = []
	for a in by_app.keys():
		if app_ids.has(a):
			places.append(a)
	if places.is_empty():
		return
	var app: String = places[rng.randi_range(0, places.size() - 1)]
	var list: Array = by_app[app]
	var t: Array = list[rng.randi_range(0, list.size() - 1)]
	docs.append(_doc(app, t[0], t[1], vars, rng))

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

# what the Runner's notebook shows when there is no Locksmith on the team: half of every code
func notebook_text() -> String:
	var lines := PackedStringArray(["NOTEBOOK (the door codes, but half of every number is smudged)"])
	for id in order:
		lines.append("%s:   %s" % [rooms[id], partial[id]])
	lines.append("Tip: the worn keys on a keypad are the digits in its code. A number that repeats is written where it repeats.")
	return "\n".join(lines)

# ======================================================================
# FILE TEXT. Every entry is [title, body]. You can use:
#   {room} the plaque name   {room_l} the same in lower case   {person} who works there   {other} a colleague
#   {n} the digits the file gives (two digits, or the full code)   {d} one digit   {ord} first/second/third/fourth
# Each kind needs a text for at least one place (email, note, photo, web); more places = more variety.
# Keep every file TRUE: it is generated from the real code.
# ======================================================================
const CLUE_TEXT := {
	# the first two digits
	"first2": {
		"email": [
			["Re: locking up the {room_l} door", "From: {person}\nTo: {other}\n\nYes, the {room_l} door has a keypad now, so you don't need my key anymore. I made the first half of the code my old gym locker number, {n}, so I can't forget it. Ask me for the second half when I'm back from lunch.\n\n- {person}"],
			["Keypad training (reminder)", "From: IT Support\nTo: All staff\n\nA few of you asked how to choose a good door code. Please don't copy {person} from the {room_l} team, who started their code with the number of the bus they take every day, {n}. Pick your own."],
		],
		"note": [
			["Memory trick", "{room} door:\nstarts with the street number of the old office, {n}\nthe rest is on the fridge magnet\n\n(shred this!!)"],
			["Post-it", "{person} - for the {room_l} keypad the first two are our old extension, {n}. Last two I'll tell you in person."],
		],
		"photo": [
			["Photo of a phone", "[PHOTO: a hand holding a phone, a group chat open on the screen]\n\n{other}: what's the {room_l} code, my hands are full of boxes\n{person}: starts with {n}, my jersey number. the rest is on a sticky note under the stapler\n{other}: you are a lifesaver"],
			["Social media post", "[PHOTO: a close-up of a new keypad next to a door, a thumb in the corner]\n\nCaption: \"new keypad for the {room_l} door! the first half of the code is my lucky number, {n}. please nobody tell Facilities\"\n\n23 likes"],
		],
		"web": [
			["Facilities tip of the month", "FACILITIES TIP OF THE MONTH\n\nWant a door code you can actually remember? The {room_l} team starts theirs with the extension of our front desk, {n}. Clever, but please don't pick the same one."],
			["Meet the team: {room}", "MEET THE TEAM: {room}\n\n{person} says the secret to a good door code is your first car's plate number. Their {room_l} code begins with its first two digits, {n}."],
		],
	},
	# the last two digits
	"last2": {
		"email": [
			["Parking spots", "From: Facilities\nTo: {person}\n\nYour new parking spot is number {n}. I also noticed you ended the {room_l} keypad code with your spot number so you remember both. Smart, but please don't tell anyone.\n\n- Facilities"],
			["Re: forgot the code again", "From: {person}\nTo: {other}\n\nFor the {room_l} door, the code ends with the room number from our old building, {n}. Ask whoever has been here longest for the first half.\n\n- {person}"],
		],
		"note": [
			["Keypad", "{room} keypad: the last two are my grandma's age, {n}\n(the first two I keep in my head)"],
			["Torn note", "...and the code for the {room_l} door finishes with {n}, same as the lottery numbers we never won with..."],
		],
		"photo": [
			["Photo of a phone", "[PHOTO: a hand holding a phone, a chat open on the screen]\n\n{other}: ok but how do I get through the {room_l} door\n{person}: ends in {n}, same as the cake number from my last birthday\n{person}: first half you have to guess, I'm not typing it in a group chat"],
			["Social media post", "[PHOTO: a dog in a party hat sitting in front of a door with a keypad]\n\nCaption: \"Biscuit's tag number is {n}. Also, by pure coincidence, the {room_l} code ends the same way\""],
		],
		"web": [
			["Staff newsletter", "STAFF NEWSLETTER\n\nFun fact from the {room_l} team: the end of their new door code is {n}, which is also their table number at pizza night. They are very proud of this."],
		],
	},
	# the two digits in the middle
	"mid2": {
		"email": [
			["Quick question about the {room_l} door", "From: {other}\nTo: {person}\n\nIs it true the {room_l} code has your house number hidden in the middle? Somebody said the two middle digits are {n}. Please say no.\n\nFrom: {person}\nTo: {other}\n\nI will neither confirm nor deny. (It's true.)"],
		],
		"note": [
			["Cheat sheet", "{room} door: sandwich code\nsome digit, then {n}, then some digit\n({n} is our old street number)"],
		],
		"photo": [
			["Photo of a phone", "[PHOTO: a hand holding a phone, a chat open on the screen]\n\n{person}: remember the {room_l} code has our old street number in the middle, {n}\n{other}: and the digits around it?\n{person}: not in writing"],
		],
		"web": [
			["IT Q&A", "IT Q&A\n\nQ: Why does the {room_l} code feel familiar to everybody?\nA: Because its two middle digits, {n}, are the street number of our old office. We are changing it soon."],
		],
	},
	# one digit at a given place
	"digit": {
		"email": [
			["Re: {room} code", "From: {person}\nTo: {other}\n\nJust so you know, the {ord} number of the {room_l} code is my lucky number, {d}. It's the only reason I can remember it at all.\n\n- {person}"],
			["Keypad survey", "From: IT Support\nTo: {person}\n\nThanks for answering the keypad survey. You said the {ord} digit of your {room_l} code is {d} because that's how many floors you walk up. Noted! We still recommend a new code."],
		],
		"note": [
			["Sticky note", "{room} keypad: the {ord} digit is {d}\n(number of cats, don't forget again!!)"],
			["Reminder", "{ord} number in the {room_l} code = {d}, same as my seat on the morning bus"],
		],
		"photo": [
			["Photo of a phone", "[PHOTO: a hand holding a phone, a chat open on the screen]\n\n{other}: I keep messing up the {room_l} code\n{person}: the {ord} one is a {d}, you keep typing something else\n{other}: ahh ok"],
			["Social media post", "[PHOTO: a pair of dice on a desk next to a keypad]\n\nCaption: \"lucky roll: {d}! that's also the {ord} number of the {room_l} code, so I'll be fine\""],
		],
		"web": [
			["Employee spotlight", "EMPLOYEE SPOTLIGHT\n\nMeet our friendly {room_l} team! Their favourite number is {d}, and yes, it shows up as the {ord} digit of their door code."],
		],
	},
	# the code has two identical digits next to each other
	"double": {
		"email": [
			["Door code policy", "From: IT Support\nTo: {room} team\n\nWe noticed your door code has two identical digits right next to each other. That is allowed, but please don't make it a habit.\n\n- IT"],
		],
		"note": [
			["Keypad memo", "{room} code: one digit twice in a row, like a stutter.\nEasy to remember, hard to say out loud."],
		],
		"photo": [
			["Photo of a phone", "[PHOTO: a hand holding a phone, a chat open on the screen]\n\n{other}: does the {room_l} code have a double in it?\n{person}: yes, two of the same digit side by side. that's the only reason I remember it"],
		],
	},
	# all four digits are different
	"distinct": {
		"email": [
			["Door code audit", "From: IT Support\nTo: All staff\n\nAudit result: the {room_l} code passes the 'no repeated digits' check. Well done to whoever set it.\n\n- IT"],
		],
		"note": [
			["Audit", "{room_l}: 4 different numbers, none repeat (IT audit, passed)"],
		],
		"photo": [
			["Photo of a phone", "[PHOTO: a hand holding a phone, a chat open on the screen]\n\n{other}: is the {room_l} code hard?\n{person}: no repeats at all, four different digits, so you can't just tap the same key twice"],
		],
	},
	# the whole code (at most one door per heist)
	"full": {
		"email": [
			["Re: stuck outside the {room_l} door", "From: {person}\nTo: {other}\n\nI'm at the dentist so I can't come and open it. The keypad is next to the door, just type {n} and press Enter. I haven't changed it since the audit, so please don't tell Facilities.\n\n- {person}"],
			["Contractor access", "From: Facilities\nTo: Cleaning crew\n\nFor tonight's deep clean the {room_l} door will use the code {n}. Please do not share this email, and let us know when you are done so we can reset it."],
		],
		"note": [
			["Cleaning crew", "{room_l}: {n} then ENTER\n(they changed it again, third time this month)"],
		],
		"photo": [
			["Photo of a phone", "[PHOTO: a hand holding a phone, a chat open on the screen]\n\n{other}: still locked out of the {room_l} door lol\n{person}: type {n} then Enter, I'm in a meeting"],
		],
	},
}

# files full of numbers that are not door codes: [place, title, body] ({pin} is a random number)
const PIN_DECOYS := [
	["email", "New printer PIN", "From: Facilities\nTo: All staff\n\nThe printer PIN is now {pin}. It opens the printer. It does not open any door. Please stop asking."],
	["note", "Locker", "gym locker: {pin}\n(NOT a door code, I know you are reading this, Kevin)"],
	["photo", "Photo of a phone", "[PHOTO: a hand holding a phone, a chat open on the screen]\n\nMo: guest wifi pin?\nSam: {pin}\nMo: that's the printer\nSam: ...then I don't know"],
	["web", "Customer support", "SUPPORT\n\nHave your case number ready. Yours begins with the digits {pin}. Our team is happy to help."],
]

# everyday files that mention a room but give NO digits at all (keep it that way: no numbers in these texts)
const NOISE_TEXT := {
	"email": [
		["Window in the {room_l}", "From: Facilities\nTo: {person}\n\nPlease remember to close the window in the {room_l} before you leave. It was open all weekend again and the rain got into the carpet.\n\n- Facilities"],
		["Re: coffee machine", "From: {other}\nTo: {person}\n\nNo, the coffee machine is not in the {room_l}, it has always been in the kitchen. Somebody keeps moving it and I am not saying who.\n\n- {other}"],
		["Lost umbrella", "From: Reception\nTo: All staff\n\nA black umbrella was left in the {room_l} after Friday's meeting. It is at the front desk if it is yours.\n\n- Reception"],
		["Cleaning schedule", "From: Facilities\nTo: {room} team\n\nThe cleaners will do the {room_l} on Thursday evening this time. Please clear your desks and take any cups home.\n\n- Facilities"],
		["Re: the keypad beeping", "From: {person}\nTo: Facilities\n\nThe keypad at the {room_l} door beeps twice every time somebody walks past. Is the battery low or is it haunted? Either way, please have a look.\n\n- {person}"],
		["Printer, again", "From: {other}\nTo: {person}\n\nThe printer near the {room_l} is jammed again. I tried turning it off and on like IT said. It still hates us.\n\n- {other}"],
	],
	"note": [
		["Reminder", "{room}: water the plants!!\n(the big one by the window, not the fake one)"],
		["To do", "- ask {other} about the {room_l} lunch order\n- buy milk\n- tell Facilities the light in the {room_l} flickers"],
		["Sticky note", "Whoever keeps eating my yoghurt from the {room_l} fridge: I know who you are."],
		["Meeting notes", "{room_l} team sync\n- new chairs are coming\n- stop leaving cups on the shelves\n- {person} is organising the birthday cake"],
		["Torn note", "...left the {room_l} lights on again. Please switch them off at night, the bill is huge..."],
		["Note to self", "Call the plumber about the leak above the {room_l}. Ask for the nice one this time."],
	],
	"photo": [
		["Photo of a phone", "[PHOTO: a hand holding a phone, a chat open on the screen]\n\n{other}: who left the {room_l} window open??\n{person}: not me!!\n{other}: it's raining inside"],
		["Social media post", "[PHOTO: a half-eaten cake on a desk]\n\nCaption: \"someone's birthday in the {room_l} today, the cake was gone in five minutes, as always\"\n\nA few likes"],
		["Photo of a phone", "[PHOTO: a phone screen with a group chat]\n\n{person}: anyone want lunch from the place around the corner?\n{other}: yes! can you bring mine to the {room_l}?\n{person}: only if you stop stealing my pens"],
		["Photo of a desk", "[PHOTO: a messy desk with a cactus and three coffee cups]\n\nNote on the back: the {room_l} on a Monday morning."],
		["Social media post", "[PHOTO: a cat sitting on a keyboard]\n\nCaption: \"working from the {room_l} today, my new colleague is very productive\""],
		["Photo of a phone", "[PHOTO: a hand holding a phone, a chat open on the screen]\n\n{other}: did anyone fix the heater in the {room_l}?\n{person}: Facilities said they would come soon\n{other}: they said that last month too"],
	],
	"web": [
		["Staff newsletter", "STAFF NEWSLETTER\n\nGood news from the {room_l}: the new coffee beans have arrived and the broken chair has finally been replaced. Thank you for your patience."],
		["Office rules", "OFFICE RULES\n\nPlease keep the {room_l} tidy, switch off the lights when you leave, and do not feed the plants anything other than water."],
		["Meet the team: {room}", "MEET THE TEAM: {room}\n\n{person} loves hiking, bad puns and strong coffee. Ask them about the time they got locked on the roof."],
		["Events", "UPCOMING EVENTS\n\nPizza night is back! The {room_l} team has promised to bring dessert, so expect something with chocolate."],
		["Facilities news", "FACILITIES NEWS\n\nThe {room_l} will be repainted soon. Furniture will be covered, so please do not store anything valuable there over the weekend."],
	],
}

# the file that links a phone number to a person ({person} {number}; {extra1} {num1} {extra2} {num2} are other people, they are not in this building)
const PHONE_NUMBER_TEXT := {
	"web": [
		["Staff directory", "STAFF DIRECTORY\n\n{person}    {number}\n{extra1}    {num1}\n{extra2}    {num2}\n\nReception: dial zero from any desk phone."],
	],
	"note": [
		["Phone numbers", "numbers I can never remember:\n{person}  {number}\n{extra1}  {num1}\nthe dentist  {num2}"],
	],
	"photo": [
		["Photo of a phone", "[PHOTO: a hand holding a phone, the contacts open on the screen]\n\nContacts\n{person}  {number}\n{extra1}  {num1}"],
	],
}

# the file that says where a person works ({person}, {room}, {room_l})
const PHONE_ROOM_TEXT := {
	"email": [
		["Is {person} in today?", "From: {other}\nTo: Reception\n\nIs {person} in today? I need somebody from the {room_l}, it is about the delivery.\n\nFrom: Reception\nTo: {other}\n\nYes, {person} is at their desk in the {room_l} until the evening."],
		["Welcome {person}!", "From: Management\nTo: All staff\n\nPlease welcome {person}, who works in the {room_l}. Their desk is the one by the window, so be nice or they will steal your stapler.\n\n- Management"],
	],
	"web": [
		["Team page: {room}", "OUR {room} TEAM\n\n{person} - desk in the {room_l}, always has a spare pen and a bad joke."],
	],
	"photo": [
		["Desk plate", "[PHOTO: a small desk with a name plate that says {person}, a sign on the wall behind it says {room}]"],
	],
}
