extends Node
# Random sabotage events. The HOST picks them; everybody is told ("sab") and shows what concerns him. Whoever fixes one
# says so ("sabend"). Handler events happen in the shared room (handler_room.gd), Runner events in player.gd.
# At most MAX_ACTIVE run at the same time. (Mom's visit is not back yet: it needs a new design for one shared room.)

signal started(type: int, target: int, serial: int)
signal ended(type: int, target: int)

const MIC := 1        # target = a Handler's number: his mic cable comes out (no sign, except the loose plug on a desk)
const FREEZE := 2     # target = desk: the second monitor shows a frozen picture until it is switched off and on
const POWER := 3      # the whole room goes dark: the breaker is in the fuse room
const LINDA := 5      # target = a Handler: Aunt Linda calls, answer and sit through it
const HEAT := 6       # target = desk: its PC overheats, hold the fan at it
const FLICKER := 7    # Runner: the flashlight flickers (only while he uses it)
const NAUSEA := 8     # Runner: the picture spins and he walks a bit crooked
const SNEEZE := 9     # Runner: mash the key or a guard hears it

const SessionScript := preload("res://scripts/session.gd")
const RUNNER_TYPES := [FLICKER, NAUSEA, SNEEZE]
const WEIGHTS := {MIC: 3.0, FREEZE: 3.0, POWER: 1.5, LINDA: 2.0, HEAT: 2.0, FLICKER: 2.0, NAUSEA: 1.5, SNEEZE: 2.0}
const FIRST_DELAY_MIN := 15.0
const FIRST_DELAY_MAX := 35.0
const INTERVAL_MIN := 18.0
const INTERVAL_MAX := 40.0
const MAX_ACTIVE := 3
const FEED_DESKS := [0, 1, 2]      # the Hacker's second monitor shows no feed
const REPLAY_LINES := 8

# TEMP while testing: numpad 1 mic, 2 frozen feed, 3 power, 5 Aunt Linda, 6 overheating (they hit you / your desk);
# 7 flashlight, 8 nausea, 9 sneeze (the Runner). Set to false before giving the game to playtesters.
const DEBUG_KEYS := true
const DEBUG_MAP := {KEY_KP_1: MIC, KEY_KP_2: FREEZE, KEY_KP_3: POWER, KEY_KP_5: LINDA, KEY_KP_6: HEAT, KEY_KP_7: FLICKER, KEY_KP_8: NAUSEA, KEY_KP_9: SNEEZE}

var building: Node
var room: Node            # handler_room.gd (null for the Runner)
var my_role := ""
var rate := 1.0
var events: Array = []    # {serial, type, target, start, end, failed}
var _t := 0.0
var _next := randf_range(FIRST_DELAY_MIN, FIRST_DELAY_MAX)
var _serial := 0
var _ended := false

func setup(b: Node, room_node: Node, role: String, event_rate: float) -> void:
	building = b
	room = room_node
	my_role = role
	rate = maxf(event_rate, 0.1)
	Net.event_received.connect(_on_event)
	if room != null:
		room.attach_events(self)
	elif building.player_node != null:
		building.player_node.sab_ended.connect(_on_player_ended)

func handlers() -> Array:
	var out: Array = []
	for id in Net.roles:
		if Net.roles[id] != "Runner":
			out.append(id)
	out.sort()
	return out

func active(type: int, target := -1) -> Variant:
	for e in events:
		if e["end"] < 0.0 and e["type"] == type and (target < 0 or e["target"] == target):
			return e
	return null

func active_count() -> int:
	return events.filter(func(e): return e["end"] < 0.0).size()

func _process(delta: float) -> void:
	if building == null:
		return
	if building.won:
		if not _ended:
			_finish()
		return
	if building.prepping:
		return
	_t += delta
	if multiplayer.is_server():
		_next -= delta
		if _next <= 0.0:
			_next = randf_range(INTERVAL_MIN, INTERVAL_MAX) / rate
			_try_fire()

# the flashlight as this machine sees it (the Runner's own, or the copy of him)
func _runner_light_on() -> bool:
	var who: Node = building.player_node if building.player_node != null else building.get("ghost")
	return who != null and who.get("flashlight") != null and who.flashlight.visible

# everything that could happen now: [type, target, weight]
func _options() -> Array:
	var out: Array = []
	var ids := handlers()
	var has_runner: bool = Net.roles.values().has("Runner")
	for type in WEIGHTS:
		var targets: Array = []
		if RUNNER_TYPES.has(type):
			if has_runner and (type != FLICKER or _runner_light_on()):
				targets = [0]
		elif not ids.is_empty():
			match type:
				MIC, LINDA:
					targets = range(ids.size())
				FREEZE:
					targets = FEED_DESKS
				HEAT:
					targets = range(4)
				POWER:
					targets = [0]
		targets = targets.filter(func(x): return active(type, x) == null)
		for x in targets:
			var w: float = WEIGHTS[type] / targets.size()
			if type == MIC:
				w *= SessionScript.mic_weight_factor(Net.session)
			elif type == HEAT:
				w *= SessionScript.heat_weight_factor(Net.session)
			out.append([type, x, w])
	return out

func _try_fire() -> void:
	if active_count() >= MAX_ACTIVE:
		return
	var options := _options()
	var total := 0.0
	for o in options:
		total += o[2]
	var roll := randf() * total
	for o in options:
		roll -= o[2]
		if roll <= 0.0:
			trigger(o[0], o[1])
			return

func trigger(type: int, target: int) -> void:
	if _ended or active_count() >= MAX_ACTIVE or active(type, target) != null:
		return
	_serial += 1
	var serial := _serial * 100 + multiplayer.get_unique_id() % 97   # (debug keys on two machines never clash)
	var value := float(serial * 1000 + type * 100 + target)
	Net.send_event("sab", value)
	_on_event("sab", value)

# somebody fixed it (or it ran out)
func fix(type: int, target := -1, failed := false) -> void:
	var e = active(type, target)
	if e == null:
		return
	var value := float(e["serial"] * 10 + (1 if failed else 0))
	Net.send_event("sabend", value)
	_on_event("sabend", value)

# the Handlers' Fix-it Kit (host)
func fix_all() -> void:
	for e in events.duplicate():
		if e["end"] < 0.0 and not RUNNER_TYPES.has(e["type"]):
			fix(e["type"], e["target"])

func _on_event(kind: String, value: float) -> void:
	var v := int(value)
	match kind:
		"sab":
			var serial := int(v / 1000.0)
			var type := int(v / 100.0) % 10
			var target := v % 100
			if _ended or events.any(func(e): return e["serial"] == serial):
				return
			events.append({"serial": serial, "type": type, "target": target, "start": _t, "end": -1.0, "failed": false})
			if room != null and not RUNNER_TYPES.has(type):
				started.emit(type, target, serial)
			elif my_role == "Runner" and RUNNER_TYPES.has(type) and building.player_node != null:
				building.player_node.sab_start(type)
		"sabend":
			for e in events:
				if e["serial"] == int(v / 10.0) and e["end"] < 0.0:
					e["end"] = _t
					e["failed"] = v % 10 == 1
					ended.emit(e["type"], e["target"])

func _on_player_ended(type: int, failed: bool) -> void:
	fix(type, 0, failed)

func _unhandled_input(event: InputEvent) -> void:
	if not DEBUG_KEYS or _ended or not (event is InputEventKey and event.pressed and not event.echo and DEBUG_MAP.has(event.physical_keycode)):
		return
	var type: int = DEBUG_MAP[event.physical_keycode]
	if RUNNER_TYPES.has(type) != (my_role == "Runner"):
		return
	var target := 0
	if type == MIC or type == LINDA:
		target = maxi(handlers().find(multiplayer.get_unique_id()), 0)
	elif type == FREEZE or type == HEAT:
		target = room.desk
	trigger(type, target)

func _finish() -> void:
	_ended = true
	for e in events:
		if e["end"] < 0.0:
			e["end"] = _t
			e["failed"] = true
			e["open"] = true
	if room != null:
		room.clear_events()
	elif building.player_node != null:
		building.player_node.sab_clear_all()

func replay_text() -> String:
	if not _ended:
		_finish()
	if events.is_empty():
		return ""
	var names := {MIC: "a mic was unplugged", FREEZE: "a feed froze", POWER: "the power went out", LINDA: "Aunt Linda called", HEAT: "a PC overheated",
		FLICKER: "Runner: the flashlight flickered", NAUSEA: "Runner: felt sick", SNEEZE: "Runner: sneeze"}
	var lines: Array = []
	for e in events:
		var line := "%s (%d s)" % [names.get(e["type"], "?"), int(round(e["end"] - e["start"]))]
		if e.get("open", false) and not RUNNER_TYPES.has(e["type"]):
			line += " - never fixed"
		lines.append(line)
	var text := "\n\nWHAT WENT WRONG\n" + "\n".join(lines.slice(0, REPLAY_LINES))
	if lines.size() > REPLAY_LINES:
		text += "\n+ %d more..." % (lines.size() - REPLAY_LINES)
	return text
