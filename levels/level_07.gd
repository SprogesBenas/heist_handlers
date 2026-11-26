extends RefCounted
# LEVEL 7 - generated playtest level. Same file format as level_01.gd (see the comments there).

const NAME := "Level 7"

const TIME_LIMIT := 720.0

# Legend: # wall . floor D door l lamp P start/escape elevator E FAKE elevator (looks like P, does nothing) T target 1-8 cameras
const MAP := [
	"###########################################",
	"###########################################",
	"######..........####.................######",
	"######..........####.l...l....1....l..P####",
	"###E##..l....l..####.................######",
	"###.##..........####...#####.#######D######",
	"##...D..........####.2.##########........##",
	"##.l.#..........####...#........#........##",
	"##...#..........####.l.#........#..l.....##",
	"##...#..........####...#..l.....#........##",
	"##...###############...D........#........##",
	"##...##.......######...#........#........##",
	"##.l.##.......######...#........#........##",
	"##...##..l....######.l.#........#..l.....##",
	"##...##.......######...##########........##",
	"##...##.......######...##########........##",
	"##...##.......######...####################",
	"##.l.##.......######...####################",
	"##...##.......####.......##################",
	"##...#####D#######.......##################",
	"##..................l....................##",
	"##..l.5..l....l............l....l...3l...##",
	"##.......................................##",
	"##################.......#######D#####...##",
	"##################.......####.......##.l.##",
	"####################...######.......##...##",
	"####################.l.######..l....##...##",
	"##........##########...######.......##...##",
	"##........##########...######.......##...##",
	"##..l.....#........#...######.......##.l.##",
	"##........#........#...######.......##.6.##",
	"##........#..l.....#.l.######.......##...##",
	"##...T....#........#...###############...##",
	"##........#........#...####..........#...##",
	"##..l.....#........D...####..........#.l.##",
	"##........#........#...####..l....l..#...##",
	"##........##########.4.####..........D...##",
	"######D#############...####..........##.###",
	"######.................####..........##E###",
	"####E...l....l....l....####..........######",
	"######.................####..........######",
	"###########################################",
	"###########################################",
]

const CAM_FACING := ["W", "S", "W", "N", "E", "N"]

const HIDING_SPOTS := [
	{"cell": Vector2i(15, 2), "yaw": 0},
	{"cell": Vector2i(40, 15), "yaw": 0},
	{"cell": Vector2i(31, 7), "yaw": 0},
	{"cell": Vector2i(7, 11), "yaw": 0},
	{"cell": Vector2i(29, 31), "yaw": 0},
	{"cell": Vector2i(2, 27), "yaw": 0},
	{"cell": Vector2i(11, 29), "yaw": 0},
]

# furniture and clutter (see scripts/props.gd for the sizes): wardrobe, water_dispenser, mop, water_bucket, trash_bin.
#   cell  = the map cell (column, row) the prop stands in
#   wall  = the side of that cell its back is against: N, E, S or W. That side MUST be a wall, so nothing floats in a room
#   along = optional: slide it along that wall in metres (a cell is 2 m wide; + = east on N/S walls, + = south on E/W walls)
# tools/check_levels.py makes sure nothing blocks a door, the guard's route, a camera, the start, the target or a hiding box.
const PROPS := [
	# sales
	{"type": "wardrobe", "cell": Vector2i(6, 3), "wall": "W"},
	{"type": "trash_bin", "cell": Vector2i(15, 8), "wall": "E"},
	# accounting
	{"type": "wardrobe", "cell": Vector2i(28, 13), "wall": "S"},
	{"type": "trash_bin", "cell": Vector2i(31, 12), "wall": "E"},
	# HR
	{"type": "wardrobe", "cell": Vector2i(40, 10), "wall": "E"},
	{"type": "water_dispenser", "cell": Vector2i(33, 10), "wall": "W"},
	{"type": "trash_bin", "cell": Vector2i(33, 14), "wall": "W"},
	# legal
	{"type": "wardrobe", "cell": Vector2i(35, 27), "wall": "E"},
	{"type": "trash_bin", "cell": Vector2i(29, 26), "wall": "W"},
	{"type": "water_dispenser", "cell": Vector2i(31, 31), "wall": "S"},
	# security
	{"type": "wardrobe", "cell": Vector2i(27, 36), "wall": "W"},
	{"type": "trash_bin", "cell": Vector2i(36, 40), "wall": "S"},
	{"type": "water_dispenser", "cell": Vector2i(31, 40), "wall": "S"},
	# lab
	{"type": "wardrobe", "cell": Vector2i(9, 29), "wall": "E"},
	{"type": "trash_bin", "cell": Vector2i(2, 34), "wall": "W"},
	# executive office
	{"type": "wardrobe", "cell": Vector2i(13, 14), "wall": "E"},
	{"type": "trash_bin", "cell": Vector2i(7, 17), "wall": "W"},
	# storeroom
	{"type": "wardrobe", "cell": Vector2i(15, 29), "wall": "N"},
	{"type": "mop", "cell": Vector2i(11, 32), "wall": "W", "along": 0.35},
	{"type": "water_bucket", "cell": Vector2i(11, 32), "wall": "W", "along": -0.3},
	# hallways
	{"type": "water_dispenser", "cell": Vector2i(2, 14), "wall": "W"},
	{"type": "water_dispenser", "cell": Vector2i(20, 27), "wall": "W"},
	{"type": "water_dispenser", "cell": Vector2i(28, 2), "wall": "N"},
	{"type": "trash_bin", "cell": Vector2i(8, 22), "wall": "S"},
	{"type": "mop", "cell": Vector2i(22, 31), "wall": "E", "along": 0.35},
	{"type": "water_bucket", "cell": Vector2i(22, 31), "wall": "E", "along": -0.3},
]

const GUARD_WAYPOINTS := [
	Vector2i(21, 10), Vector2i(27, 10), Vector2i(21, 10), Vector2i(21, 3),
	Vector2i(36, 3), Vector2i(36, 9), Vector2i(36, 3), Vector2i(21, 3),
	Vector2i(21, 19), Vector2i(32, 21), Vector2i(32, 27), Vector2i(32, 21),
	Vector2i(39, 21), Vector2i(39, 36), Vector2i(33, 36), Vector2i(39, 36),
	Vector2i(39, 21), Vector2i(23, 21), Vector2i(21, 32), Vector2i(15, 32),
	Vector2i(21, 32), Vector2i(21, 39), Vector2i(6, 39), Vector2i(6, 33),
	Vector2i(6, 39), Vector2i(21, 39), Vector2i(21, 23), Vector2i(10, 21),
	Vector2i(10, 15), Vector2i(10, 21), Vector2i(3, 21), Vector2i(3, 6),
	Vector2i(9, 6), Vector2i(3, 6), Vector2i(3, 21), Vector2i(19, 21),
]

# locked: false = a plain door anyone can open (no code, not on the Locksmith's computer)
const DOORS := {
	Vector2i(23, 10): {"room": "ACCOUNTING", "color": Color(0.75, 0.20, 0.20), "dir": Vector3(1, 0, 0), "locked": false},
	Vector2i(36, 5): {"room": "HR", "color": Color(0.20, 0.65, 0.30), "dir": Vector3(0, 0, 1), "locked": true},
	Vector2i(32, 23): {"room": "LEGAL", "color": Color(0.20, 0.40, 0.85), "dir": Vector3(0, 0, 1), "locked": false},
	Vector2i(37, 36): {"room": "SECURITY", "color": Color(0.50, 0.25, 0.70), "dir": Vector3(-1, 0, 0), "locked": true},
	Vector2i(6, 37): {"room": "LAB", "color": Color(0.90, 0.60, 0.10), "dir": Vector3(0, 0, -1), "locked": true},
	Vector2i(10, 19): {"room": "EXECUTIVE OFFICE", "color": Color(0.10, 0.65, 0.70), "dir": Vector3(0, 0, -1), "locked": true},
	Vector2i(5, 6): {"room": "SALES", "color": Color(0.85, 0.40, 0.60), "dir": Vector3(1, 0, 0), "locked": false},
	Vector2i(19, 34): {"room": "STOREROOM", "color": Color(0.50, 0.50, 0.55), "dir": Vector3(-1, 0, 0), "locked": false},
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
	"ACCOUNTING": ["Ms. Okafor", "Sandra", "Priya"],
	"HR": ["Felix", "Pete", "Marguerite"],
	"LEGAL": ["Mo", "Dave", "Big Tony"],
	"SECURITY": ["Ingrid", "Pete", "Bianca"],
	"LAB": ["Brenda", "Pete", "Marguerite"],
	"EXECUTIVE OFFICE": ["Hector", "Marguerite", "Gary"],
	"SALES": ["Marguerite", "Mo", "Hector"],
	"STOREROOM": ["Pete", "Ingrid", "Dave"],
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
