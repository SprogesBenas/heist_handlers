class_name Keys
extends RefCounted
# Every key a player can rebind lives here (Esc menu > Settings > Keybinds). Saved in user://keybinds.cfg.
# The game asks Keys.pressed(event, "interact") or Keys.down("forward"), never a fixed key, and on-screen hints use Keys.label().
# Always fixed: Esc (it also works next to whatever "back" is bound to), and typing (digits, Enter, Backspace on a keypad or in a chat).

const PATH := "user://keybinds.cfg"
# [section, [action, what it is called, default key(s)], ...]
const SECTIONS := [
	["Walking", ["forward", "Walk forward", [KEY_W]], ["back_move", "Walk back", [KEY_S]], ["left", "Walk left", [KEY_A]], ["right", "Walk right", [KEY_D]],
		["sprint", "Sprint", [KEY_SHIFT]], ["crouch", "Crouch / roll", [KEY_C, KEY_CTRL]]],
	["Actions", ["interact", "Use / open / hide", [KEY_E]], ["phone", "Phone", [KEY_P]], ["flash", "Phone flashlight", [KEY_F]], ["rock", "Throw (rock / what you hold)", [KEY_G]],
		["notebook", "Notebook", [KEY_N]], ["sneeze", "Hold in a sneeze", [KEY_SPACE]], ["item1", "Item slot 1", [KEY_1]], ["item2", "Item slot 2", [KEY_2]], ["item3", "Item slot 3", [KEY_3]], ["again", "Continue after a heist", [KEY_R]],
		["mic_up", "Mic line up", [KEY_UP]], ["mic_down", "Mic line down", [KEY_DOWN]]],
	["At your desk", ["monitor1", "Use left monitor", [KEY_1]], ["monitor2", "Use right monitor", [KEY_2]], ["stand", "Stand up", [KEY_SPACE]],
		["other_monitor", "Other monitor", [KEY_TAB]]],
	["Camera operator", ["cam1", "Camera 1", [KEY_1]], ["cam2", "Camera 2", [KEY_2]], ["cam3", "Camera 3", [KEY_3]], ["cam4", "Camera 4", [KEY_4]],
		["cam5", "Camera 5", [KEY_5]], ["cam6", "Camera 6", [KEY_6]], ["cam7", "Camera 7", [KEY_7]], ["cam8", "Camera 8", [KEY_8]], ["cam9", "Camera 9", [KEY_9]],
		["zoom", "Zoom the camera", [KEY_Z]], ["gate", "Switch a laser gate off", [KEY_F]],
		["aim_left", "Aim left", [KEY_LEFT]], ["aim_right", "Aim right", [KEY_RIGHT]],
		["aim_up", "Aim up", [KEY_UP]], ["aim_down", "Aim down", [KEY_DOWN]]],
	["On the phone", ["phone_left", "Left / decline", [KEY_LEFT]], ["phone_right", "Right / answer", [KEY_RIGHT]], ["phone_up", "Up", [KEY_UP]],
		["phone_down", "Down", [KEY_DOWN]], ["phone_open", "Open app", [KEY_ENTER, KEY_KP_ENTER]], ["flap", "Flappy: flap", [KEY_SPACE]]],
	["Other", ["back", "Menu / back", [KEY_ESCAPE]], ["undo", "Undo drawing (with Ctrl)", [KEY_Z]]],
]

static var _custom := {}     # action -> [key] (only the changed ones)
static var _texts: Array = []   # [weakref(node), callable] : texts that name a key and must change with it

static func defaults(action: String) -> Array:
	for s in SECTIONS:
		for a in s.slice(1):
			if a[0] == action:
				return a[2]
	return []

static func codes(action: String) -> Array:
	return _custom.get(action, defaults(action))

static func pressed(event: InputEvent, action: String) -> bool:
	return event is InputEventKey and (event as InputEventKey).physical_keycode in codes(action)

static func down(action: String) -> bool:
	for c in codes(action):
		if Input.is_physical_key_pressed(c):
			return true
	return false

# Esc, or the player's own "back" key. typing = true (keypad, chat): only Esc, so a letter bound to "back" can still be typed
static func is_back(event: InputEvent, typing := false) -> bool:
	if not (event is InputEventKey):
		return false
	return (event as InputEventKey).physical_keycode == KEY_ESCAPE or (not typing and pressed(event, "back"))

static func key_name(code: int) -> String:
	var shown := code
	if DisplayServer.get_name() != "headless":
		var local := DisplayServer.keyboard_get_keycode_from_physical(code)   # (the letter printed on THIS keyboard)
		if local != 0:
			shown = local
	var text := OS.get_keycode_string(shown)
	return {"Escape": "Esc", "Kp Enter": "Keypad Enter"}.get(text, text)

# the key to show in a hint
static func label(action: String) -> String:
	var c := codes(action)
	return "?" if c.is_empty() else key_name(c[0])

# "WASD" / "arrows" while untouched, otherwise the four keys
static func group(actions: Array, default_text: String) -> String:
	for a in actions:
		if _custom.has(a):
			return "/".join(PackedStringArray(actions.map(func(x): return label(x))))
	return default_text

# sets node.text now and again whenever a key is rebound
static func live(node: Object, make: Callable) -> void:
	node.set("text", make.call())
	_texts = _texts.filter(func(t): return t[0].get_ref() != null)
	_texts.append([weakref(node), make])

static func _changed() -> void:
	for t in _texts:
		var node = t[0].get_ref()
		if node != null:
			node.set("text", (t[1] as Callable).call())

static func set_key(action: String, code: int) -> void:
	if defaults(action) == [code]:
		_custom.erase(action)
	else:
		_custom[action] = [code]
	_save()
	_changed()

static func reset(action := "") -> void:
	if action == "":
		_custom.clear()
	else:
		_custom.erase(action)
	_save()
	_changed()

static func load_keys() -> void:
	var cfg := ConfigFile.new()
	_custom.clear()
	if cfg.load(PATH) != OK or not cfg.has_section("keys"):
		return
	for a in cfg.get_section_keys("keys"):
		var code := int(cfg.get_value("keys", a, 0))
		if code != 0 and not defaults(a).is_empty():
			_custom[a] = [code]

static func _save() -> void:
	var cfg := ConfigFile.new()
	for a in _custom:
		cfg.set_value("keys", a, _custom[a][0])
	cfg.save(PATH)
