extends Node
# Phase 9: random sabotage events.
#
# One of these lives in every player's building.gd (Runner and Handlers).
#  - The HOST also runs the director: every 30-60 s (divided by the level's EVENT_RATE) it picks a Handler and an event,
#    never more than MAX_ACTIVE at once and never two at once on the same Handler.
#  - EVERYONE keeps the log (for the end-of-heist replay) and, if the event is for them, applies it to their room.
#
# Messages (through Net.send_event, value = a whole number sent as a float):
#   "sab"    serial * 100 + type * 10 + role_index   an event starts on that role
#   "sabend" serial * 10 + (1 if it ended badly)      the Handler fixed it (or survived / was grounded)
#
# The effects themselves (mic cable, frozen monitor, power out, mom) live in handler_room.gd.

const MIC := 1
const FREEZE := 2
const POWER := 3
const MOM := 4
const LINDA := 5      # Aunt Linda calls: answer the phone and sit through the call (your mic is off)
const HEAT := 6       # the PC overheats: mash any key to cool it down
const FLICKER := 7    # Runner: the flashlight flickers
const INVERT := 8     # Runner: migraine, the controls are inverted for a while
const SNEEZE := 9     # Runner: a sneeze quick-time event (mash SPACE). If it fails a guard hears it

const SessionScript := preload("res://scripts/session.gd")
const EVENTS_ENABLED := false   # switched off while the shared Handler room is being built (some events need the old bedrooms)
const ROLES := ["Navigator", "Eyes", "Locksmith", "Hacker", "Runner"]
const RUNNER_TYPES := [FLICKER, INVERT, SNEEZE]
const WEIGHTS := {MIC: 3.0, FREEZE: 3.0, POWER: 2.0, MOM: 2.0, LINDA: 2.0, HEAT: 2.0, FLICKER: 2.0, INVERT: 1.5, SNEEZE: 2.5}   # how often each one comes up
const FIRST_DELAY_MIN := 15.0   # nothing happens in the first seconds, everybody is still getting ready: the first event comes after a random time between these
const FIRST_DELAY_MAX := 40.0
const INTERVAL_MIN := 30.0
const INTERVAL_MAX := 60.0
const MAX_ACTIVE := 2
const REPLAY_LINES := 8

# TEMP while testing, each one hits YOU: numpad 1 mic muted, 2 frozen feed, 3 power out, 4 mom, 5 Aunt Linda, 6 overheating (Handlers);
# 7 flickering flashlight, 8 inverted controls, 9 sneeze (the Runner).
# Set to false before you give the game to playtesters.
const DEBUG_KEYS := true
const DEBUG_MAP := {KEY_KP_1: MIC, KEY_KP_2: FREEZE, KEY_KP_3: POWER, KEY_KP_4: MOM, KEY_KP_5: LINDA, KEY_KP_6: HEAT, KEY_KP_7: FLICKER, KEY_KP_8: INVERT, KEY_KP_9: SNEEZE}

var building: Node
var room: Node            # handler_room.gd (null for the Runner)
var my_role := ""
var rate := 1.0
var events: Array = []    # {serial, type, role, start, end, failed}
var _t := 0.0
var _next := randf_range(FIRST_DELAY_MIN, FIRST_DELAY_MAX)
var _serial := 0
var _last_type := 0
var _ended := false

func setup(b: Node, room_node: Node, role: String, event_rate: float) -> void:
	building = b
	room = room_node
	my_role = role
	rate = maxf(event_rate, 0.1)
	Net.event_received.connect(_on_event)
	if room != null:
		room.sab_ended.connect(_on_room_ended)
	elif building.player_node != null:
		building.player_node.sab_ended.connect(_on_room_ended)   # the Runner's own events

func _process(delta: float) -> void:
	if building == null:
		return
	if building.won:
		if not _ended:
			_finish()
		return
	if building.prepping:
		return   # no events while the team prepares
	_t += delta
	if Net.is_online() and multiplayer.is_server():
		_next -= delta
		if _next <= 0.0:
			_next = randf_range(INTERVAL_MIN, INTERVAL_MAX) / rate
			_try_fire()

func _unhandled_input(event: InputEvent) -> void:
	if not EVENTS_ENABLED or not DEBUG_KEYS or _ended:
		return
	if event is InputEventKey and event.pressed and not event.echo and DEBUG_MAP.has(event.physical_keycode):
		var ri := ROLES.find(my_role)
		var type: int = DEBUG_MAP[event.physical_keycode]
		if ri != -1 and _active_for_role(ri) == null and RUNNER_TYPES.has(type) == (my_role == "Runner"):
			_announce(type, ri, randi_range(1000, 9999))

# ---------- the director (host only) ----------
func _try_fire() -> void:
	if not EVENTS_ENABLED:
		return
	if _active_count() >= MAX_ACTIVE:
		return
	var options: Array = []   # [type, role_index, weight]
	var total := 0.0
	var present: Array = Net.roles.values()
	for ri in ROLES.size():
		if not present.has(ROLES[ri]) or _active_for_role(ri) != null:
			continue
		for type in WEIGHTS:
			if RUNNER_TYPES.has(type) != (ROLES[ri] == "Runner"):
				continue   # Runner events only for the Runner, the rest only for Handlers
			if type == FREEZE and ROLES[ri] == "Hacker":
				continue   # the Hacker's second monitor has no Runner feed to freeze
			var w: float = WEIGHTS[type]
			if type == MIC:
				w *= SessionScript.mic_weight_factor(Net.session)    # sturdy cables (shop)
			elif type == HEAT:
				w *= SessionScript.heat_weight_factor(Net.session)   # cooling fan (shop)
			if type == _last_type:
				w *= 0.3   # don't repeat the same event twice in a row
			options.append([type, ri, w])
			total += w
	if options.is_empty():
		return
	var roll := randf() * total
	for o in options:
		roll -= o[2]
		if roll <= 0.0:
			_last_type = o[0]
			_serial += 1
			_announce(o[0], o[1], _serial)
			return

func _announce(type: int, role_index: int, serial: int) -> void:
	var value := float(serial * 100 + type * 10 + role_index)
	Net.send_event("sab", value)   # (send_event does not call yourself, so apply it here too)
	_on_event("sab", value)

func _active_count() -> int:
	var n := 0
	for e in events:
		if e["end"] < 0.0:
			n += 1
	return n

func _active_for_role(role_index: int) -> Variant:
	for e in events:
		if e["end"] < 0.0 and e["role"] == role_index:
			return e
	return null

func _find(serial: int) -> Variant:
	for e in events:
		if e["serial"] == serial:
			return e
	return null

# ---------- messages ----------
func _on_event(kind: String, value: float) -> void:
	var v := int(value)
	match kind:
		"sab":
			var serial := int(v / 100.0)
			var type := int(v / 10.0) % 10
			var ri := v % 10
			if _find(serial) != null or _ended or ri >= ROLES.size():
				return
			events.append({"serial": serial, "type": type, "role": ri, "start": _t, "end": -1.0, "failed": false})
			if ROLES[ri] == my_role:
				if room != null:
					room.sab_start(type)
				elif building.player_node != null:
					building.player_node.sab_start(type)
		"sabend":
			var e = _find(int(v / 10.0))
			if e != null and e["end"] < 0.0:
				e["end"] = _t
				e["failed"] = v % 10 == 1

# the Handler fixed it (or mom left / the grounding ended)
func _on_room_ended(type: int, failed: bool) -> void:
	var ri := ROLES.find(my_role)
	var e = _active_for_role(ri)
	if e == null or e["type"] != type:
		return
	var value := float(e["serial"] * 10 + (1 if failed else 0))
	Net.send_event("sabend", value)
	_on_event("sabend", value)

# the heist is over: close the books and clean up the room
func _finish() -> void:
	_ended = true
	for e in events:
		if e["end"] < 0.0:
			e["end"] = _t
			e["failed"] = true
			e["open"] = true   # never fixed
	if room != null:
		room.sab_clear_all()
	elif building.player_node != null:
		building.player_node.sab_clear_all()

# ---------- the end-of-heist replay ----------
func replay_text() -> String:
	if not _ended:
		_finish()
	if events.is_empty():
		return ""
	var lines: Array = []
	for e in events:
		var secs := int(round(e["end"] - e["start"]))
		var who: String = ROLES[e["role"]]
		var open: bool = e.get("open", false)
		var line := ""
		match e["type"]:
			MIC:
				line = "%s: mic muted for %d s" % [who, secs]
			FREEZE:
				line = "%s: Runner feed frozen for %d s" % [who, secs]
			POWER:
				line = "%s: power out for %d s" % [who, secs]
			MOM:
				line = "%s: mom walked in - %s" % [who, "grounded for %d s" % secs if e["failed"] else "survived"]
			LINDA:
				line = "%s: Aunt Linda called (%d s)" % [who, secs]
			HEAT:
				line = "%s: PC overheated for %d s" % [who, secs]
			FLICKER:
				line = "Runner: the flashlight flickered"
			INVERT:
				line = "Runner: controls inverted for %d s" % secs
			SNEEZE:
				line = "Runner: sneeze - %s" % ("a guard heard it" if e["failed"] else "held it in")
		if open and e["type"] != MOM and not RUNNER_TYPES.has(e["type"]):
			line += " (never fixed)"
		lines.append(line)
	var shown := lines.slice(0, REPLAY_LINES)
	var text := "\n\nWHAT WENT WRONG\n" + "\n".join(shown)
	if lines.size() > REPLAY_LINES:
		text += "\n+ %d more..." % (lines.size() - REPLAY_LINES)
	return text
