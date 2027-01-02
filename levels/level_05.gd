extends RefCounted
# LEVEL 5 - The Snake. Target: LAB. Same file format as level_01.gd (see the comments there).

const NAME := "Level 5 - The Snake"

const TIME_LIMIT := 840.0

# Legend: # wall . floor D door l lamp P start/escape elevator E FAKE elevator (looks like P, does nothing) T target 1-8 cameras
const MAP := [
	"##############################################",
	"###P#####################E####################",
	"##...########..............########...########",
	"##...########..l.4..l....l.########...########",
	"##.l.########.l..........l.########.l.########",
	"##...########...########...########...########",
	"##...#......#...#......#...#......#...#......#",
	"##.1.#......#...#......#...#......#...#......#",
	"##...#..l...#...#..l...#.5.#..l...#...#..lT..#",
	"##.l.D......#.l.D......#.l.D......#.l.#......#",
	"##...#......#...#......#...#......#...#......#",
	"##...#......#...#......#...#......#...#......#",
	"##...#......#...#......#...#......#...#......#",
	"##...#......#...#......#...#......#...#..l...#",
	"##.l.########.l.########.l.########.l.#......#",
	"##...########...########...########...#......#",
	"##...########...########...########...###D####",
	"##...#......#...#......#...#......#...#......#",
	"##...#......#...#......#...#......#...#......#",
	"##.l.#..l...#.l.#..l...#.l.#..l...#.l.#..l...#",
	"##...#......#...#......#...#......#...#......#",
	"##...#......D...#......D...#......D...D......#",
	"#E...#......#...#......#...#......#...#......#",
	"##...#......#...#......#...#......#...#......#",
	"##.l.#..l...#.3.#..l...#.l.#..l...#.l.#..l...#",
	"##...#......#...#......#...#......#...#......#",
	"##...#......#...#......#...#......#.6.#......#",
	"##...########...########...########...########",
	"##..............########..............########",
	"##.ll.2..l....l.########.ll....l....l.########",
	"##..............########..............########",
	"##############################################",
]

# cameras are numbered along the way from the elevator to the target
const CAM_FACING := ["S", "E", "N", "E", "S", "N"]

const HIDING_SPOTS := [
	{"cell": Vector2i(2, 16), "yaw": 90},
	{"cell": Vector2i(13, 27), "yaw": 90},
	{"cell": Vector2i(13, 4), "yaw": 90},
	{"cell": Vector2i(24, 17), "yaw": 90},
	{"cell": Vector2i(37, 29), "yaw": 90},
	{"cell": Vector2i(6, 6), "yaw": 0},
	{"cell": Vector2i(22, 6), "yaw": 0},
	{"cell": Vector2i(33, 6), "yaw": 0},
]

# furniture and clutter (see scripts/props.gd for the sizes): wardrobe, water_dispenser, mop, water_bucket, trash_bin.
#   cell  = the map cell (column, row) the prop stands in
#   wall  = the side of that cell its back is against: N, E, S or W. That side MUST be a wall, so nothing floats in a room
#   along = optional: slide it along that wall in metres (a cell is 2 m wide; + = east on N/S walls, + = south on E/W walls)
# tools/check_levels.py makes sure nothing blocks a door, the guard's route, a camera, the start, the target or a hiding box.
const PROPS := [
	{"type": "wardrobe", "cell": Vector2i(8, 6), "wall": "N"},
	{"type": "trash_bin", "cell": Vector2i(11, 10), "wall": "E"},
	{"type": "wardrobe", "cell": Vector2i(7, 17), "wall": "N"},
	{"type": "trash_bin", "cell": Vector2i(6, 23), "wall": "W"},
	{"type": "wardrobe", "cell": Vector2i(19, 6), "wall": "N"},
	{"type": "trash_bin", "cell": Vector2i(22, 10), "wall": "E"},
	{"type": "water_dispenser", "cell": Vector2i(20, 17), "wall": "N"},
	{"type": "trash_bin", "cell": Vector2i(17, 23), "wall": "W"},
	{"type": "wardrobe", "cell": Vector2i(33, 8), "wall": "E"},
	{"type": "trash_bin", "cell": Vector2i(33, 10), "wall": "E"},
	{"type": "wardrobe", "cell": Vector2i(33, 17), "wall": "E"},
	{"type": "trash_bin", "cell": Vector2i(28, 23), "wall": "W"},
	{"type": "wardrobe", "cell": Vector2i(44, 18), "wall": "E"},
	{"type": "trash_bin", "cell": Vector2i(44, 23), "wall": "E"},
	{"type": "wardrobe", "cell": Vector2i(44, 7), "wall": "E"},
	{"type": "trash_bin", "cell": Vector2i(44, 12), "wall": "E"},
	{"type": "water_dispenser", "cell": Vector2i(4, 4), "wall": "E"},
	{"type": "trash_bin", "cell": Vector2i(13, 6), "wall": "W"},
	{"type": "water_dispenser", "cell": Vector2i(24, 8), "wall": "W"},
	{"type": "trash_bin", "cell": Vector2i(37, 9), "wall": "E"},
	{"type": "mop", "cell": Vector2i(11, 30), "wall": "S", "along": 0.35},
	{"type": "water_bucket", "cell": Vector2i(11, 30), "wall": "S", "along": -0.3},
]

const GUARD_WAYPOINTS := [
	Vector2i(3, 12), Vector2i(3, 29), Vector2i(14, 29), Vector2i(14, 3),
	Vector2i(25, 3), Vector2i(25, 29), Vector2i(36, 29), Vector2i(36, 4),
	Vector2i(36, 29), Vector2i(25, 29), Vector2i(25, 3), Vector2i(14, 3),
	Vector2i(14, 29), Vector2i(3, 29),
]

# locked: false = a plain door anyone can open (no code, not on the Locksmith's computer)
const DOORS := {
	Vector2i(5, 9): {"room": "ACCOUNTING", "color": Color(0.6, 0.6, 0.62), "dir": Vector3(1, 0, 0), "locked": false},
	Vector2i(12, 21): {"room": "SALES", "color": Color(0.6, 0.6, 0.62), "dir": Vector3(-1, 0, 0), "locked": false},
	Vector2i(16, 9): {"room": "HR", "color": Color(0.6, 0.6, 0.62), "dir": Vector3(1, 0, 0), "locked": false},
	Vector2i(23, 21): {"room": "BREAK ROOM", "color": Color(0.6, 0.6, 0.62), "dir": Vector3(-1, 0, 0), "locked": false},
	Vector2i(27, 9): {"room": "LEGAL", "color": Color(0.6, 0.6, 0.62), "dir": Vector3(1, 0, 0), "locked": false},
	Vector2i(34, 21): {"room": "STOREROOM", "color": Color(0.6, 0.6, 0.62), "dir": Vector3(-1, 0, 0), "locked": false},
	Vector2i(38, 21): {"room": "SECURITY", "color": Color(0.15, 0.85, 0.25), "dir": Vector3(1, 0, 0), "locked": true, "lock": "green"},
	Vector2i(41, 16): {"room": "LAB", "color": Color(0.2, 0.5, 1.0), "dir": Vector3(0, 0, -1), "locked": true, "lock": "blue"},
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
	"ACCOUNTING": ["Linda", "Pete", "Marguerite"],
	"SALES": ["Dave", "Brenda", "Ingrid"],
	"HR": ["Brenda", "Gary", "Tamika"],
	"BREAK ROOM": ["Dave", "Sandra", "Kevin"],
	"LEGAL": ["Felix", "Bianca", "Linda"],
	"STOREROOM": ["Pete", "Kevin", "Dave"],
	"SECURITY": ["Wendy", "Gary", "Felix"],
	"LAB": ["Hector", "Mo", "Priya"],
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

# ---------- laser gates, keycards and room cameras ----------
# GATES: a wall of red beams across a corridor. "pos" is in cells, axis 0 = the beam runs east-west, len in metres.
const GATES := [
	{"pos": Vector2(14.5, 22.5), "axis": 0, "len": 6.0},
	{"pos": Vector2(25.5, 12.5), "axis": 0, "len": 6.0},
]
# CARDS: lock colour -> the cell its keycard lies in. A card opens every door of its colour.
const CARDS := {"green": Vector2i(33, 25), "blue": Vector2i(22, 25)}
# cameras inside rooms (numbered after the corridor cameras)
const ROOM_CAMS := [{"cell": Vector2i(28, 26), "facing": "NE"}, {"cell": Vector2i(17, 26), "facing": "NE"}, {"cell": Vector2i(33, 13), "facing": "NW"}]
