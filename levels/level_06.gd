extends RefCounted
# LEVEL 6 - The Detour. Target: STOREROOM. Same file format as level_01.gd (see the comments there).

const NAME := "Level 6 - The Detour"

const TIME_LIMIT := 780.0

# Legend: # wall . floor D door l lamp P start/escape elevator E FAKE elevator (looks like P, does nothing) T target 1-8 cameras
const MAP := [
	"##############################################",
	"##############################################",
	"##############..................##############",
	"###..........#..l..3.l....l.....E#############",
	"###..........#.l..............l.##############",
	"###....l.....#...#####D######...#...........##",
	"###..........#...#..........#...#...........##",
	"###..........#...#..........#...#...........##",
	"###..........D...#..........#.4.D...........##",
	"###..........#.l.#..l....l..#.l.#..l....l...##",
	"###....l.....#...#..........#...#...........##",
	"###..........#...#..........#...#...........##",
	"###..........#.2.#..........#...#...........##",
	"###..........#...############...#...........##",
	"##############.l.############.l.#...........##",
	"##############...#..........#...##############",
	"##...............D..l....l..#...............##",
	"#P..l.1..l....l..#..........#....l....l.....E#",
	"##...............#..........#...............##",
	"######D######################.l.##############",
	"##........#........#........#...#...........##",
	"##........#........#........#...#...........##",
	"##...l....#........#........#...#...........##",
	"##........#..T.....D..l.....#...#...........##",
	"##........#........#........#.l.#...........##",
	"##........#........#........#...D..l....l...##",
	"##........#........#........#...#...........##",
	"##...l....#........#........#...#...........##",
	"##........#############D#####...#...........##",
	"############..................l.#...........##",
	"###########E..l....l....l..5.l..#...........##",
	"############....................##############",
	"##############################################",
]

# cameras are numbered along the way from the elevator to the target
const CAM_FACING := ["E", "N", "E", "S", "W"]

const HIDING_SPOTS := [
	{"cell": Vector2i(11, 16), "yaw": 0},
	{"cell": Vector2i(14, 6), "yaw": 90},
	{"cell": Vector2i(31, 5), "yaw": 90},
	{"cell": Vector2i(31, 20), "yaw": 90},
	{"cell": Vector2i(21, 29), "yaw": 0},
	{"cell": Vector2i(3, 3), "yaw": 0},
	{"cell": Vector2i(27, 15), "yaw": 0},
	{"cell": Vector2i(20, 20), "yaw": 0},
]

# furniture and clutter (see scripts/props.gd for the sizes): wardrobe, water_dispenser, mop, water_bucket, trash_bin.
#   cell  = the map cell (column, row) the prop stands in
#   wall  = the side of that cell its back is against: N, E, S or W. That side MUST be a wall, so nothing floats in a room
#   along = optional: slide it along that wall in metres (a cell is 2 m wide; + = east on N/S walls, + = south on E/W walls)
# tools/check_levels.py makes sure nothing blocks a door, the guard's route, a camera, the start, the target or a hiding box.
const PROPS := [
	{"type": "wardrobe", "cell": Vector2i(5, 3), "wall": "N"},
	{"type": "trash_bin", "cell": Vector2i(3, 9), "wall": "W"},
	{"type": "wardrobe", "cell": Vector2i(19, 6), "wall": "N"},
	{"type": "trash_bin", "cell": Vector2i(27, 9), "wall": "E"},
	{"type": "water_dispenser", "cell": Vector2i(20, 15), "wall": "N"},
	{"type": "trash_bin", "cell": Vector2i(27, 17), "wall": "E"},
	{"type": "wardrobe", "cell": Vector2i(9, 20), "wall": "E"},
	{"type": "trash_bin", "cell": Vector2i(9, 24), "wall": "E"},
	{"type": "wardrobe", "cell": Vector2i(24, 20), "wall": "N"},
	{"type": "trash_bin", "cell": Vector2i(27, 24), "wall": "E"},
	{"type": "wardrobe", "cell": Vector2i(16, 20), "wall": "N"},
	{"type": "trash_bin", "cell": Vector2i(11, 25), "wall": "W"},
	{"type": "wardrobe", "cell": Vector2i(39, 5), "wall": "N"},
	{"type": "trash_bin", "cell": Vector2i(43, 10), "wall": "E"},
	{"type": "wardrobe", "cell": Vector2i(40, 20), "wall": "N"},
	{"type": "trash_bin", "cell": Vector2i(43, 26), "wall": "E"},
	{"type": "water_dispenser", "cell": Vector2i(9, 16), "wall": "N"},
	{"type": "trash_bin", "cell": Vector2i(26, 2), "wall": "N"},
	{"type": "water_dispenser", "cell": Vector2i(31, 29), "wall": "E"},
	{"type": "mop", "cell": Vector2i(21, 31), "wall": "S", "along": 0.35},
	{"type": "water_bucket", "cell": Vector2i(21, 31), "wall": "S", "along": -0.3},
]

const GUARD_WAYPOINTS := [
	Vector2i(15, 9), Vector2i(15, 3), Vector2i(30, 3), Vector2i(30, 17),
	Vector2i(41, 17), Vector2i(30, 17), Vector2i(30, 30), Vector2i(15, 30),
	Vector2i(30, 30), Vector2i(30, 3), Vector2i(15, 3), Vector2i(15, 17),
	Vector2i(5, 17), Vector2i(15, 17),
]

# locked: false = a plain door anyone can open (no code, not on the Locksmith's computer)
const DOORS := {
	Vector2i(13, 8): {"room": "ACCOUNTING", "color": Color(0.6, 0.6, 0.62), "dir": Vector3(-1, 0, 0), "locked": false},
	Vector2i(22, 5): {"room": "HR", "color": Color(0.6, 0.6, 0.62), "dir": Vector3(0, 0, 1), "locked": false},
	Vector2i(17, 16): {"room": "BREAK ROOM", "color": Color(0.6, 0.6, 0.62), "dir": Vector3(1, 0, 0), "locked": false},
	Vector2i(6, 19): {"room": "EXECUTIVE OFFICE", "color": Color(0.6, 0.6, 0.62), "dir": Vector3(0, 0, 1), "locked": false},
	Vector2i(23, 28): {"room": "SALES", "color": Color(0.15, 0.85, 0.25), "dir": Vector3(0, 0, -1), "locked": true, "lock": "green"},
	Vector2i(19, 23): {"room": "STOREROOM", "color": Color(0.2, 0.5, 1.0), "dir": Vector3(-1, 0, 0), "locked": true, "lock": "blue"},
	Vector2i(32, 8): {"room": "LEGAL", "color": Color(0.6, 0.6, 0.62), "dir": Vector3(1, 0, 0), "locked": false},
	Vector2i(32, 25): {"room": "SERVER ROOM", "color": Color(0.6, 0.6, 0.62), "dir": Vector3(1, 0, 0), "locked": false},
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
	"HR": ["Brenda", "Gary", "Tamika"],
	"BREAK ROOM": ["Dave", "Sandra", "Kevin"],
	"EXECUTIVE OFFICE": ["Mr. Hargrove", "Ms. Okafor", "Big Tony"],
	"SALES": ["Dave", "Brenda", "Ingrid"],
	"STOREROOM": ["Pete", "Kevin", "Dave"],
	"LEGAL": ["Felix", "Bianca", "Linda"],
	"SERVER ROOM": ["Oleg", "Tamika", "Mo"],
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
	{"pos": Vector2(15.5, 5.5), "axis": 0, "len": 6.0},
	{"pos": Vector2(30.5, 15.5), "axis": 0, "len": 6.0},
]
# CARDS: lock colour -> the cell its keycard lies in. A card opens every door of its colour.
const CARDS := {"green": Vector2i(42, 21), "blue": Vector2i(42, 13)}
# cameras inside rooms (numbered after the corridor cameras)
const ROOM_CAMS := [{"cell": Vector2i(43, 20), "facing": "SW"}, {"cell": Vector2i(43, 14), "facing": "NW"}, {"cell": Vector2i(27, 12), "facing": "NW"}]
