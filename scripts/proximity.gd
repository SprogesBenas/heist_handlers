extends RefCounted
# Proximity voice: all the numbers. voice.gd plays the sound; handler_room.gd, waiting_room.gd and building.gd say
# for every speaker where he is (Handlers / waiting room: 3D sound) or how loud he is (the Runner, through the desk mics).

# ---------- people in the same room (3D, directional) ----------
const UNIT_SIZE := 1.5        # metres at which a voice has normal volume; bigger = carries further
const MAX_DISTANCE := 12.0    # silent beyond this
const PANNING := 1.5          # how strongly left / right is heard
const HEAD_UP := 1.2          # mouth height above a character's feet

# ---------- what the Runner hears: one mic per desk, in the order of handler_room.gd DESKS ----------
# full = heard at full strength up to here (m), max = not heard at all beyond (m), gain = how loud the mic is
const MICS := [
	{"full": 1.2, "max": 3.0, "gain": 1.0},    # Navigator: normal
	{"full": 1.5, "max": 3.8, "gain": 0.9},    # Eyes: sensitive, picks up far
	{"full": 0.9, "max": 2.2, "gain": 0.6},    # Locksmith: old and weak
	{"full": 1.0, "max": 2.4, "gain": 1.4},    # Hacker: loud, but short range
]
const MIC_AT := Vector3(-0.38, 0.77, 0.02)   # the mic, seen from its desk

static func mic_position(desk: Dictionary) -> Vector3:
	return (desk["pos"] as Vector3) + Basis(Vector3.UP, deg_to_rad(desk["yaw"])) * MIC_AT

# how loud somebody at "at" (room coordinates) reaches the Runner: the best of the working mics, 0 = not heard
static func heard(at: Vector3, desks: Array, dead: Array) -> float:
	var best := 0.0
	for i in MICS.size():
		if dead.has(i):
			continue
		var m: Dictionary = MICS[i]
		var p := mic_position(desks[i])
		var d := Vector2(at.x - p.x, at.z - p.z).length()
		best = maxf(best, clampf((m["max"] - d) / (m["max"] - m["full"]), 0.0, 1.0) * m["gain"])
	return best
