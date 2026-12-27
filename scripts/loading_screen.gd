extends CanvasLayer
# The loading screen. It covers the game with a bright screen, a progress bar and a percentage while things load behind it.
#   * at the start of the game: the models and scenes are loaded in the background (so they are ready later) while the main menu is built and drawn behind the screen
#   * every time the scene changes (main menu, waiting room, heist, shop): Net.goto_scene(path) -> Loading.goto(path): the new scene is loaded in the background,
#     put in, given a moment to settle, and only then the screen goes away.
# It is created by Net (autoload/net.gd) and is called "Loading" there. All numbers are constants below.

const UITheme := preload("res://scripts/ui_theme.gd")

# everything the game needs, loaded once at the start (a path that does not exist is skipped)
const WARM_UP := [
	"res://assets/character_teen.glb", "res://assets/character_guard.glb", "res://assets/character_woman.glb",
	"res://assets/bed.glb", "res://assets/box.glb", "res://assets/monitor.glb", "res://assets/mop.glb", "res://assets/office_door.glb",
	"res://assets/pc_chair.glb", "res://assets/pc_clock.glb", "res://assets/pc_keyboard.glb", "res://assets/pc_mic.glb",
	"res://assets/pc_mouse.glb", "res://assets/pc_table.glb", "res://assets/table_lamp.glb", "res://assets/trash_bin.glb",
	"res://assets/wardrobe.glb", "res://assets/water_dispenser.glb", "res://assets/water_bucket.glb", "res://assets/phone.glb",
	"res://scenes/player.tscn", "res://scenes/waiting_room.tscn", "res://scenes/building.tscn", "res://scenes/shop.tscn",
]
const MIN_SHOW := 0.6           # seconds: the screen stays at least this long (no flashing)
const FADE_IN := 0.2
const FADE_OUT := 0.35
const SETTLE_FRAMES := 14       # frames the new scene gets behind the screen to build itself and draw once (shaders, first frame)
const SETTLE_FRAMES_BY_SCENE := {"res://scenes/building.tscn": 40, "res://scenes/waiting_room.tscn": 24}
const STALL_TIME := 8.0          # seconds without any progress before the screen gives up waiting for a file and goes on
const BAR_SPEED := 7.0          # how fast the shown bar catches up with the real progress (per second)
const TIPS := [
	"Runner: whisper. The guards have ears.",
	"Navigator: the blueprint never shows where the Runner is. Good luck.",
	"Eyes: swap the camera BEFORE he walks into the picture.",
	"Locksmith: check the sticky notes. People write everything down.",
	"Hacker: solve the captcha before you need the button.",
	"Mom will walk in at the worst moment. Be ready.",
	"A fake treasure looks just like the real one. Ask your Navigator.",
	"Shout all you want, Handlers. Only the Runner has to whisper.",
	"The mic cable was unplugged. Again. Check it.",
]

var busy := false
var _pending := ""
var _root: Control
var _bar: ProgressBar
var _pct: Label
var _status: Label
var _tip: Label
var _target := 0.0
var _value := 0.0
var _shown_at := 0.0
var _tween: Tween

func _ready() -> void:
	layer = 300   # above the Esc menu and every other screen
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_show_now()   # (at the start of the game it is up from the very first frame)
	_boot.call_deferred()

# =====================================================================================================================
# the screen
# =====================================================================================================================
func _build() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP   # nothing behind it can be clicked
	_root.theme = UITheme.make()
	_root.draw.connect(_draw_background)
	_root.resized.connect(_root.queue_redraw)
	add_child(_root)

	var center := VBoxContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	center.grow_vertical = Control.GROW_DIRECTION_BOTH
	center.add_theme_constant_override("separation", 14)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	_root.add_child(center)

	var title := HBoxContainer.new()
	title.alignment = BoxContainer.ALIGNMENT_CENTER
	title.add_theme_constant_override("separation", 18)
	center.add_child(title)
	for part in [["HEIST", Color.WHITE], ["HANDLERS", UITheme.ORANGE]]:
		var l := Label.new()
		l.text = part[0]
		l.add_theme_font_size_override("font_size", 84)
		l.add_theme_color_override("font_color", part[1])
		l.add_theme_color_override("font_outline_color", UITheme.INK)
		l.add_theme_constant_override("outline_size", 18)
		title.add_child(l)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 30)
	center.add_child(gap)

	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(640, 34)
	_bar.show_percentage = false
	_bar.min_value = 0.0
	_bar.max_value = 1.0
	_bar.step = 0.0
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var bg := UITheme.box(Color(1, 1, 1, 0.85), 17, 0)
	bg.set_border_width_all(4)
	bg.border_color = UITheme.INK
	var fill := UITheme.box(UITheme.ORANGE_DARK, 13, 0)
	_bar.add_theme_stylebox_override("background", bg)
	_bar.add_theme_stylebox_override("fill", fill)
	center.add_child(_bar)

	_pct = Label.new()
	_pct.text = "0%"
	_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pct.add_theme_font_size_override("font_size", 40)
	_pct.add_theme_color_override("font_color", Color.WHITE)
	_pct.add_theme_color_override("font_outline_color", UITheme.INK)
	_pct.add_theme_constant_override("outline_size", 12)
	center.add_child(_pct)

	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_font_size_override("font_size", 22)
	_status.add_theme_color_override("font_color", UITheme.INK)
	center.add_child(_status)

	_tip = Label.new()
	_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tip.add_theme_font_size_override("font_size", 20)
	_tip.add_theme_color_override("font_color", Color(1, 1, 1, 0.95))
	_tip.add_theme_color_override("font_outline_color", UITheme.INK)
	_tip.add_theme_constant_override("outline_size", 8)
	_tip.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 48)
	_tip.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_root.add_child(_tip)

func _draw_background() -> void:
	var s := _root.size
	_root.draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(s.x, 0), Vector2(s.x, s.y), Vector2(0, s.y)]),
		PackedColorArray([UITheme.SUN, UITheme.SUN, UITheme.SUN_DEEP, UITheme.SUN_DEEP]))
	_root.draw_colored_polygon(PackedVector2Array([Vector2(0, s.y * 0.55), Vector2(s.x * 0.45, s.y), Vector2(0, s.y)]), Color(1, 1, 1, 0.18))
	_root.draw_colored_polygon(PackedVector2Array([Vector2(s.x * 0.5, 0), Vector2(s.x, 0), Vector2(s.x, s.y * 0.55)]), Color(1, 0.95, 0.6, 0.30))
	_root.draw_colored_polygon(PackedVector2Array([Vector2(s.x * 0.78, s.y), Vector2(s.x, s.y * 0.7), Vector2(s.x, s.y)]), Color(1, 1, 1, 0.22))

func _process(delta: float) -> void:
	if not visible:
		return
	_value = lerpf(_value, _target, 1.0 - exp(-delta * BAR_SPEED))
	if _target >= 1.0 and _value > 0.995:
		_value = 1.0
	_bar.value = _value
	_pct.text = "%d%%" % roundi(_value * 100.0)

func _set_target(t: float, status := "") -> void:
	_target = maxf(_target, clampf(t, 0.0, 1.0))   # (never goes backwards)
	if status != "":
		_status.text = status

func _reset(status: String) -> void:
	_target = 0.0
	_value = 0.0
	_bar.value = 0.0
	_pct.text = "0%"
	_status.text = status
	_tip.text = TIPS[randi() % TIPS.size()]

func _show_now() -> void:
	_reset("Starting up...")
	_root.modulate.a = 1.0
	visible = true
	_shown_at = Time.get_ticks_msec() / 1000.0

func _fade_in() -> void:
	_reset("Loading...")
	_root.modulate.a = 0.0
	visible = true
	_shown_at = Time.get_ticks_msec() / 1000.0
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_root, "modulate:a", 1.0, FADE_IN)
	await _tween.finished

func _fade_out() -> void:
	var left := MIN_SHOW - (Time.get_ticks_msec() / 1000.0 - _shown_at)
	if left > 0.0:
		await get_tree().create_timer(left).timeout
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_root, "modulate:a", 0.0, FADE_OUT)
	await _tween.finished
	visible = false

# =====================================================================================================================
# loading
# =====================================================================================================================
# the start of the game: load everything in the background, give the first screen a moment to be drawn behind us
func _boot() -> void:
	busy = true
	await _load_many(WARM_UP, 0.0, 0.8, "Loading the models...")
	await _settle(SETTLE_FRAMES + 10, 0.8, "Setting up the office...")
	await _fade_out()
	busy = false
	if _pending != "":
		var p := _pending
		_pending = ""
		goto(p)

# called by Net.goto_scene(): load this scene behind the screen and switch to it
func goto(path: String) -> void:
	if busy:
		_pending = path   # (only the last one matters)
		return
	busy = true
	var next := path
	await _fade_in()
	while next != "":
		_pending = ""
		await _switch_to(next)
		next = _pending
		if next != "":
			_reset("Loading...")
	await _fade_out()
	busy = false

func _switch_to(path: String) -> void:
	var tree := get_tree()
	var old := tree.current_scene
	_set_target(0.0, "Loading...")
	var packed: PackedScene = null
	if ResourceLoader.exists(path):
		await _load_many([path], 0.0, 0.6, "Loading...")
		packed = ResourceLoader.load_threaded_get(path) as PackedScene if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_LOADED else null
	_set_target(0.65, "Building the place...")
	await tree.process_frame
	await tree.process_frame   # (so the bar is drawn before the scene is built, that can take a moment)
	if packed != null:
		tree.change_scene_to_packed(packed)
	else:
		tree.change_scene_to_file(path)
	for i in 60:
		await tree.process_frame
		if tree.current_scene != null and tree.current_scene != old:
			break
	await _settle(SETTLE_FRAMES_BY_SCENE.get(path, SETTLE_FRAMES), 0.7, "Almost there...")

# loads the resources on another thread, the bar follows the progress (from..to).
# ONE FILE AT A TIME and without sub-threads, on purpose: asking for everything at once, each on several threads, can make
# Godot's loader deadlock (the files share scripts and models), and the screen then stayed at the same percentage for ever.
func _load_many(paths: Array, from: float, to: float, status: String) -> void:
	var list: Array[String] = []
	for p in paths:
		if ResourceLoader.exists(p):
			list.append(p)
	var tree := get_tree()
	var arr := []
	for i in list.size():
		var path := list[i]
		if ResourceLoader.load_threaded_request(path, "", false) != OK:
			continue
		var last := -1.0
		var moved_at := Time.get_ticks_msec()
		while ResourceLoader.load_threaded_get_status(path, arr) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			var done := float(arr[0]) if arr.size() > 0 else 0.0
			_set_target(from + (to - from) * (i + done) / list.size(), status)
			if done != last:
				last = done
				moved_at = Time.get_ticks_msec()
			elif Time.get_ticks_msec() - moved_at > STALL_TIME * 1000.0:
				push_warning("Loading screen: stuck on %s, going on without waiting" % path)
				_set_target(to, status)
				return   # (the rest is loaded when the game first needs it)
			await tree.process_frame
		_set_target(from + (to - from) * float(i + 1) / list.size(), status)
	_set_target(to, status)

# the new scene builds itself and is drawn a few times behind the screen (so nothing pops in afterwards); the bar goes on to 100%
func _settle(frames: int, from: float, status: String) -> void:
	var tree := get_tree()
	for i in frames:
		_set_target(from + (1.0 - from) * float(i + 1) / float(frames), status)
		await tree.process_frame
	_set_target(1.0, status)
	var t := 0.0
	while _value < 0.995 and t < 1.5:   # (let the bar arrive)
		t += get_process_delta_time()
		await tree.process_frame
