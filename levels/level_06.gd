extends RefCounted
# LEVEL 6 - generated playtest level. Same file format as level_01.gd (see the comments there).

const NAME := "Level 6"

const TIME_LIMIT := 780.0

# Legend: # wall . floor D door l lamp P start/escape elevator E FAKE elevator (looks like P, does nothing) T target 1-8 cameras
const MAP := [
	"##############################################",
	"##############################################",
	"#######...###########....###########...#######",
	"#.....#.l..............l.............l.#.....#",
	"#.....#.....l..2.l.........l..5.l......#.....#",
	"#..l..#................................#..l..#",
	"#.....#...###########....###########...#.....#",
	"#.....#...###########....###########...#.....#",
	"#.....D.l.#.........#..l.#.........#.l.#.....#",
	"#.....#...#.........#....#.........#...D.....#",
	"#..l..#...D..l....l.#....#..l....l.#...#..l..#",
	"#.....#...#.........#....#.........D...#.....#",
	"#.....#...#.........#....#.........#...#.....#",
	"#####P..l.###########..l.###########.l..E#####",
	"#######....E#########....#########E....#######",
	"#.....#...###########....###########...#.....#",
	"#.....#.1.#.........#....#.........#.4.#.....#",
	"#..l..#...#.........#....#.........#...#..l..#",
	"#.....#.l.#..l....l.#..l.#..l....l.#.l.#.....#",
	"#.....#...D.........#....#.........D...#.....#",
	"#.....D...#.........#....#.........#...#.....#",
	"#.....#...#.........#....#.........#...D.....#",
	"#..l..#...#.........#....#.........#...#..l..#",
	"#.....#.l.###########..l.###########.l.#.....#",
	"#.....#................................#..T..#",
	"#.....#.....l..3.l.........l..6.l......#.....#",
	"#.....#................................#.....#",
	"#######...###########....###########...#######",
	"##############################################",
	"##############################################",
]

const CAM_FACING := ["S", "E", "E", "S", "W", "W"]

const HIDING_SPOTS := [
	{"cell": Vector2i(19, 8), "yaw": 0},
	{"cell": Vector2i(26, 8), "yaw": 0},
	{"cell": Vector2i(1, 26), "yaw": 0},
	{"cell": Vector2i(44, 15), "yaw": 0},
	{"cell": Vector2i(19, 16), "yaw": 0},
	{"cell": Vector2i(26, 16), "yaw": 0},
	{"cell": Vector2i(38, 2), "yaw": 0},
]

# furniture and clutter (see scripts/props.gd for the sizes): wardrobe, water_dispenser, mop, water_bucket, trash_bin.
#   cell  = the map cell (column, row) the prop stands in
#   wall  = the side of that cell its back is against: N, E, S or W. That side MUST be a wall, so nothing floats in a room
#   along = optional: slide it along that wall in metres (a cell is 2 m wide; + = east on N/S walls, + = south on E/W walls)
# tools/check_levels.py makes sure nothing blocks a door, the guard's route, a camera, the start, the target or a hiding box.
const PROPS := [
	# accounting
	{"type": "wardrobe", "cell": Vector2i(1, 6), "wall": "W"},
	{"type": "trash_bin", "cell": Vector2i(5, 11), "wall": "E"},
	# HR
	{"type": "wardrobe", "cell": Vector2i(1, 18), "wall": "W"},
	{"type": "trash_bin", "cell": Vector2i(5, 24), "wall": "E"},
	# legal
	{"type": "wardrobe", "cell": Vector2i(14, 12), "wall": "S"},
	{"type": "trash_bin", "cell": Vector2i(19, 10), "wall": "E"},
	# storeroom
	{"type": "wardrobe", "cell": Vector2i(16, 22), "wall": "S"},
	{"type": "mop", "cell": Vector2i(14, 16), "wall": "N", "along": 0.35},
	{"type": "water_bucket", "cell": Vector2i(14, 16), "wall": "N", "along": -0.3},
	# lab
	{"type": "water_dispenser", "cell": Vector2i(30, 12), "wall": "S"},
	{"type": "trash_bin", "cell": Vector2i(26, 12), "wall": "W"},
	# sales
	{"type": "wardrobe", "cell": Vector2i(26, 20), "wall": "W"},
	{"type": "trash_bin", "cell": Vector2i(30, 22), "wall": "S"},
	# security
	{"type": "wardrobe", "cell": Vector2i(44, 6), "wall": "E"},
	{"type": "trash_bin", "cell": Vector2i(44, 11), "wall": "E"},
	# executive office
	{"type": "wardrobe", "cell": Vector2i(44, 19), "wall": "E"},
	# hallways
	{"type": "water_dispenser", "cell": Vector2i(21, 6), "wall": "W"},
	{"type": "water_dispenser", "cell": Vector2i(24, 17), "wall": "E"},
	{"type": "trash_bin", "cell": Vector2i(28, 3), "wall": "N"},
]

const GUARD_WAYPOINTS := [
	Vector2i(22, 4), Vector2i(9, 4), Vector2i(9, 10), Vector2i(15, 10),
	Vector2i(9, 10), Vector2i(3, 8), Vector2i(9, 8), Vector2i(9, 19),
	Vector2i(3, 20), Vector2i(9, 19), Vector2i(15, 19), Vector2i(9, 19),
	Vector2i(9, 25), Vector2i(22, 25), Vector2i(36, 25), Vector2i(36, 19),
	Vector2i(31, 19), Vector2i(36, 19), Vector2i(36, 21), Vector2i(42, 21),
	Vector2i(36, 21), Vector2i(36, 10), Vector2i(30, 10), Vector2i(36, 10),
	Vector2i(36, 9), Vector2i(42, 9), Vector2i(36, 9), Vector2i(36, 4),
	Vector2i(22, 4),
]

# locked: false = a plain door anyone can open (no code, not on the Locksmith's computer)
const DOORS := {
	Vector2i(6, 8): {"room": "ACCOUNTING", "color": Color(0.75, 0.20, 0.20), "dir": Vector3(-1, 0, 0), "locked": false},
	Vector2i(6, 20): {"room": "HR", "color": Color(0.20, 0.65, 0.30), "dir": Vector3(-1, 0, 0), "locked": true},
	Vector2i(10, 10): {"room": "LEGAL", "color": Color(0.20, 0.40, 0.85), "dir": Vector3(1, 0, 0), "locked": false},
	Vector2i(10, 19): {"room": "STOREROOM", "color": Color(0.50, 0.25, 0.70), "dir": Vector3(1, 0, 0), "locked": false},
	Vector2i(39, 9): {"room": "SECURITY", "color": Color(0.90, 0.60, 0.10), "dir": Vector3(1, 0, 0), "locked": true},
	Vector2i(39, 21): {"room": "EXECUTIVE OFFICE", "color": Color(0.10, 0.65, 0.70), "dir": Vector3(1, 0, 0), "locked": true},
	Vector2i(35, 11): {"room": "LAB", "color": Color(0.85, 0.40, 0.60), "dir": Vector3(-1, 0, 0), "locked": false},
	Vector2i(35, 19): {"room": "SALES", "color": Color(0.50, 0.50, 0.55), "dir": Vector3(-1, 0, 0), "locked": true},
}

# ======================================================================
# THE LOCKSMITH'S COMPUTER
#
# The story: the company changed EVERY door code. The team knows the NEW codes and the
# nickname of each OLD code (LABELS). The files below are old stuff they collected before
# the heist, not hacked data: old emails, notes fished out of the trash, photos from social
# media and of people's phones, and the company's public website.
#
# The Locksmith has to connect a nickname to a person (WHOSE) and a person to a room (WHERE).
# Both kinds of clue can turn up in ANY kind of file. One random door per heist has NO
# "whose" clue at all: its code can only be found by elimination.
# ======================================================================

# text shown to the Locksmith on his notepad
const LOCKSMITH_INTRO := "The company changed every door code. You have the NEW codes, and the nickname of each OLD code. Work out who used each old code and where they work. Not every code left a paper trail."

# the four places the files live (id is used below, name is what the Locksmith sees)
const APPS := [
	{"id": "email", "name": "Old Emails"},
	{"id": "note", "name": "Trash Notes"},
	{"id": "photo", "name": "Photos"},
	{"id": "web", "name": "Company Website"},
]

const LABELS := ["Dave's birthday", "the usual", "back-door-ish", "the boss's favorite",
		"sticky note under a keyboard", "123 but fancier", "the year of the merger", "what the intern guessed"]

const PEOPLE := {
	"ACCOUNTING": ["Ingrid", "Marguerite", "Oleg"],
	"HR": ["Tamika", "Pete", "Linda"],
	"LEGAL": ["Sandra", "Dolores", "Ingrid"],
	"STOREROOM": ["Oleg", "Nadia", "Big Tony"],
	"SECURITY": ["Ms. Okafor", "Linda", "Tamika"],
	"EXECUTIVE OFFICE": ["Oleg", "Brenda", "Nadia"],
	"LAB": ["Hector", "Mo", "Dolores"],
	"SALES": ["Dave", "Brenda", "Ingrid"],
}

# Every file is [title, body]. In titles and bodies you can use:
#   {label}   the nickname of the old code      {person}  who used it
#   {room}    the room as written on the plaque {room_l}  the same, in lower case
# For each door the game picks one WHOSE and one WHERE file, from a random place each.
const CLUES := {
	# ---- WHOSE: this old code nickname belonged to this person ----
	"whose": {
		# Old Emails
		"email": [
			["Re: door codes AGAIN", "From: IT Support\nTo: All staff\n\nPlease stop using \"{label}\" as your door code. {person}, we all know it's you. Change it ASAP and let everyone know the new code.\n\n- IT"],
			["FW: security audit", "From: Facilities\nTo: Security\n\nAudit note: the door code \"{label}\" belongs to {person}. Please ask them to change it before Friday."],
			["Quick favor", "From: {person}\nTo: Facilities\n\nCould you reset my door code? Everyone knows \"{label}\" is mine now."],
		],
		# Notes recovered from the trash
		"note": [
			["Sticky note", "{person}'s door code:\n\"{label}\"\n\n(do NOT tell anyone!!)"],
			["Reminder", "Remember: \"{label}\" is {person}'s code, not mine."],
			["Torn post-it", "...told {person} to stop saying \"{label}\" out loud in the elevator"],
		],
		# Photos from social media, and photos of people's phones
		"photo": [
			["Social media post", "[PHOTO: a selfie in an office hallway]\n\nCaption: \"my coworker {person} still uses '{label}' as the door code lol, literally everyone knows\"\n\n47 likes"],
			["Photo of a phone", "[PHOTO: someone holding up a phone, a group chat open on the screen]\n\nJess: what's the door code again\nMo: it's \"{label}\"\nMo: {person} set it, ask them"],
		],
		# Pages from the company website
		"web": [
			["Employee spotlight", "COMPANY BLOG - Employee Spotlight: {person}\n\nFun fact: {person} has used the same door code for years. Our security team still calls it \"{label}\"."],
			["Holiday party recap", "AWARDS NIGHT HIGHLIGHTS\n\nMost Predictable Door Code: {person}, for \"{label}\". Congratulations!"],
		],
	},
	# ---- WHERE: this person works in this room ----
	"where": {
		"email": [
			["Out of office", "From: {person}\nTo: All staff\n\nI'm out until Monday. For anything urgent, come find me in the {room_l}.\n\n- {person}"],
			["Re: desk move", "From: Facilities\nTo: {person}\n\nYour desk move to the {room_l} is confirmed for Monday. Please clear your old locker."],
		],
		"note": [
			["Birthday card", "sign the card for {person} in the {room_l}!!\nvote: lemon cake or chocolate cake"],
			["To do", "bring the signed forms to {person} ({room_l})\nbuy stamps"],
		],
		"photo": [
			["Photo of a phone", "[PHOTO: a hand holding a phone, a chat open on the screen]\n\n{person}: ugh, locked out of the {room_l} three times today\nSandra: just use your code\n{person}: I'M TRYING"],
			["Photo of a phone", "[PHOTO: a hand holding a phone, a chat open on the screen]\n\n{person}: heading back to the {room_l}, I need quiet to finish this report\nGary: good luck"],
			["Social media post", "[PHOTO: a group at a long table]\n\nCaption: \"team lunch! {person} from the {room_l} finally left their desk\""],
		],
		"web": [
			["Meet the team", "OUR TEAM\n\nName: {person}\nBased in: {room}\nSecurity level: standard"],
			["Staff directory", "STAFF DIRECTORY\n\n{person} - {room}\n(ask reception for extensions)"],
		],
	},
}

# files that don't matter, just things to wade through
const DECOYS := {
	"email": [
		["Friday lunch order", "From: Sandra\n\nPizza or tacos on Friday? Vote by noon. Kevin, no pineapple this time."],
		["Fire drill", "From: Facilities\n\nFire drill on Tuesday at 2pm. Please do not use the elevator. Yes, Gary, this means you."],
		["Q3 numbers (DRAFT)", "From: Finance\n\nDraft numbers attached. Please don't forward to the executive office until they're final."],
		["The printer", "From: Facilities\n\nThe printer on the second floor is NOT haunted. It is out of toner."],
	],
	"note": [
		["Shopping", "buy milk\n(oat, not almond)\nbuy stamps"],
		["Wifi", "guest wifi: welcome2024\n(no, not the staff one)"],
		["Dentist", "DENTIST 3pm THURSDAY!!"],
	],
	"photo": [
		["Photo of a phone", "[PHOTO: a hand holding a phone, a chat open on the screen]\n\nKevin: cat photo\nTamika: that's the same cat as last week\nKevin: he's popular"],
		["Photo of a phone", "[PHOTO: a hand holding a phone, a chat open on the screen]\n\nPete: deploy froze again\nLinda: did you try turning it off and on\nPete: ...yes"],
		["Social media post", "[PHOTO: a plate of fries]\n\nCaption: \"office fridge raid again, no regrets\"\n\n12 likes"],
	],
	"web": [
		["About us", "ABOUT US\n\nFounded in 1998, we are a proud family-run company. Our mission: paperwork, but faster."],
		["Careers", "WE'RE HIRING\n\nOffice assistant, part time. Must enjoy printers. Apply at reception."],
		["Press release", "PRESS RELEASE\n\nWe are proud to announce a new coffee machine on the second floor."],
	],
}
