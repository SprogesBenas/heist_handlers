extends RefCounted
# LEVEL 1 - everything that belongs to this level lives in this one file:
# the map, the doors, the cameras, the guard's route, the time limit and every
# email, sticky note and chat log on the Locksmith's computer.
#
# To make another level: copy this file (for example to levels/level_02.gd), change
# whatever you want, and add its path to LEVEL_FILES at the top of scripts/building.gd.
# The game reads everything from here, so nothing else needs to be edited.

const NAME := "Level 1"

# seconds the team has before time runs out
const TIME_LIMIT := 900.0

# ======================================================================
# MAP
# ======================================================================
# Legend: # wall   . floor   D door   l ceiling lamp   P start (elevator) / escape   T target
#         1-8 ceiling camera (numbered in the order the Runner meets them)
# Every row MUST have the same length.
const MAP := [
	"#################################",
	"#...........#..2#################",
	"#...........#.l...............1##",
	"#..l.....l..#......l...l...l...P#",
	"#...........#..................##",
	"#...........D...#################",
	"#...........#.l.#..........######",
	"#..l.....l..#...#..l....l..######",
	"#...........#...#..........######",
	"#...........#...D..........######",
	"#############.l.#..l....l..######",
	"#...............#..........######",
	"#..l..l..l......#################",
	"#3..............#..............##",
	"#############.l.#..............##",
	"#...........#...#...l......l...##",
	"#...........#...#..............##",
	"#..l.....l..#...#..............##",
	"#...........#.l.#...l......l...##",
	"#...........D...D..............##",
	"#...........#...#..............##",
	"#..l.....l..#...#...l......lT..##",
	"#...........#.l.#..............##",
	"#...........#...#..............##",
	"#############4..#################",
	"#################################",
]

# the facing of ceiling cameras 1, 2, 3... (N, E, S or W), in the order they appear in the map
const CAM_FACING := ["W", "S", "E", "N"]

# hiding boxes: the cell (column, row) each one stands in, and "yaw" (0 or 90) = which way its two peek holes
# point (0 = holes face east and west, 90 = north and south). A box fills its whole cell, so keep them out of
# doorways, off the guard's route and off the cells with a camera, the target or the start.
const HIDING_SPOTS := [
	{"cell": Vector2i(1, 1), "yaw": 0},     # accounting, north-west corner
	{"cell": Vector2i(1, 8), "yaw": 0},     # the empty office below it
	{"cell": Vector2i(3, 11), "yaw": 0},    # west hallway, just off the guard's route
	{"cell": Vector2i(20, 4), "yaw": 0},    # the long top corridor, in front of camera 1
	{"cell": Vector2i(25, 6), "yaw": 0},    # break room
	{"cell": Vector2i(1, 22), "yaw": 0},    # HR, south-west corner
	{"cell": Vector2i(30, 15), "yaw": 0},   # executive office, east wall
]

# furniture and clutter (see scripts/props.gd for the sizes): wardrobe, water_dispenser, mop, water_bucket, trash_bin.
#   cell  = the map cell (column, row) the prop stands in
#   wall  = the side of that cell its back is against: N, E, S or W. That side MUST be a wall, so nothing floats in a room
#   along = optional: slide it along that wall in metres (a cell is 2 m wide; + = east on N/S walls, + = south on E/W walls)
# tools/check_levels.py makes sure nothing blocks a door, the guard's route, a camera, the start, the target or a hiding box.
const PROPS := [
	# accounting
	{"type": "wardrobe", "cell": Vector2i(1, 5), "wall": "W"},
	{"type": "trash_bin", "cell": Vector2i(11, 2), "wall": "E"},
	{"type": "trash_bin", "cell": Vector2i(7, 9), "wall": "S"},
	# break room
	{"type": "water_dispenser", "cell": Vector2i(20, 6), "wall": "N"},
	{"type": "trash_bin", "cell": Vector2i(26, 10), "wall": "E"},
	# executive office
	{"type": "wardrobe", "cell": Vector2i(30, 17), "wall": "E"},
	{"type": "trash_bin", "cell": Vector2i(17, 13), "wall": "W"},
	# HR
	{"type": "wardrobe", "cell": Vector2i(1, 18), "wall": "W"},
	{"type": "trash_bin", "cell": Vector2i(11, 23), "wall": "S"},
	# hallways
	{"type": "water_dispenser", "cell": Vector2i(15, 6), "wall": "E"},
	{"type": "trash_bin", "cell": Vector2i(9, 11), "wall": "N"},
	{"type": "mop", "cell": Vector2i(15, 24), "wall": "S", "along": 0.35},
	{"type": "water_bucket", "cell": Vector2i(15, 24), "wall": "S", "along": -0.3},
]

# cells (column, row) the guard walks to, in order, then he starts over
const GUARD_WAYPOINTS := [
	Vector2i(14, 12), Vector2i(6, 12), Vector2i(14, 12), Vector2i(14, 5),
	Vector2i(6, 5), Vector2i(14, 5), Vector2i(14, 9), Vector2i(22, 9),
	Vector2i(14, 9), Vector2i(14, 19), Vector2i(24, 19), Vector2i(24, 15),
	Vector2i(24, 21), Vector2i(24, 19), Vector2i(14, 19), Vector2i(6, 19),
	Vector2i(14, 19),
]

# ======================================================================
# DOORS: keyed by the door's cell in the map.
#   room  = name on the plaque (also used in the Locksmith's files)
#   color = color of the plaque
#   dir   = which way the room lies from the door (used for "locked from the hall side only")
# ======================================================================
const DOORS := {
	Vector2i(12, 5): {"room": "ACCOUNTING", "color": Color(0.6, 0.6, 0.62), "dir": Vector3(-1, 0, 0), "locked": false},
	Vector2i(16, 9): {"room": "BREAK ROOM", "color": Color(0.6, 0.6, 0.62), "dir": Vector3(1, 0, 0), "locked": false},
	Vector2i(12, 19): {"room": "HR", "color": Color(0.6, 0.6, 0.62), "dir": Vector3(-1, 0, 0), "locked": false},
	Vector2i(16, 19): {"room": "EXECUTIVE OFFICE", "color": Color(0.15, 0.85, 0.25), "dir": Vector3(1, 0, 0), "locked": true, "lock": "green"},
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
	"BREAK ROOM": ["Dave", "Sandra", "Kevin"],
	"HR": ["Brenda", "Gary", "Tamika"],
	"EXECUTIVE OFFICE": ["Mr. Hargrove", "Ms. Okafor", "Big Tony"],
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
	{"pos": Vector2(14.5, 7.5), "axis": 0, "len": 6.0},
]
# CARDS: lock colour -> the cell its keycard lies in. A card opens every door of its colour.
const CARDS := {"green": Vector2i(2, 16)}
# cameras inside rooms (numbered after the corridor cameras)
const ROOM_CAMS := [{"cell": Vector2i(1, 15), "facing": "SE"}, {"cell": Vector2i(26, 6), "facing": "SW"}]
