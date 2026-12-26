extends CanvasLayer
# The menu that opens with Esc (in the waiting room, in a heist, in the shop; not in the main menu):
#   Back to game | Settings | Leave
# Settings: sound (master volume, other players' voices, microphone, speakers, a volume for each player), video (fullscreen, vsync,
# frame rate limit, anti-aliasing) and the camera wobble. The values live in game_settings.gd.
# Net creates this node (net.gd _ready), so it exists in every scene. While it is open Net.menu_open is true: player.gd and
# handler_room.gd ignore their input, and every key press is swallowed here (the game keeps running for the others).
# Esc only opens it when nothing else wanted the Esc (phone, keypad, wardrobe, a monitor: they close first).

const UITheme := preload("res://scripts/ui_theme.gd")   # the bright look of the menus
const NO_MENU_SCENES := ["res://scenes/main_menu.tscn"]
const FPS_OPTIONS := [0, 30, 60, 90, 120, 144, 240]
const MSAA_NAMES := ["Off", "2x", "4x"]

const MAIN_MENU := "res://scenes/main_menu.tscn"
var is_open := false
var _settings_only := false   # opened straight on the settings page (from the main menu): Esc / Back close it
var _root: Control
var _main_page: Control
var _settings_page: Control
var _settings_scroll: Control
var _prev_mouse := Input.MOUSE_MODE_VISIBLE
var _scene_when_opened: Node
var _voice_slider: HSlider
var _voice_label: Label
var _in_opt: OptionButton
var _out_opt: OptionButton
var _level_bar: ProgressBar
var _players_box: VBoxContainer

func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	GameSettings.load_settings()
	GameSettings.apply()
	_build()
	_root.visible = false

func _process(_delta: float) -> void:
	# the scene changed under the open menu (the host started the game, somebody left...): it is over
	if is_open and get_tree().current_scene != _scene_when_opened:
		_close(false)
	if is_open and _settings_scroll.visible and _level_bar != null:
		var mic := get_node_or_null("/root/Mic")
		var db: float = mic.level_db if mic else -80.0
		_level_bar.value = clampf((db + 60.0) / 60.0, 0.0, 1.0) * 100.0

# ---------- keys ----------
func _unhandled_input(event: InputEvent) -> void:
	if is_open or not (event is InputEventKey) or not event.pressed or event.echo or event.physical_keycode != KEY_ESCAPE:
		return
	var f := get_viewport().gui_get_focus_owner()
	if f is LineEdit or f is TextEdit:
		return
	var scene := get_tree().current_scene
	if scene == null or scene.scene_file_path in NO_MENU_SCENES:
		return
	_open()
	get_viewport().set_input_as_handled()

func _input(event: InputEvent) -> void:
	if not is_open or not (event is InputEventKey):
		return
	if event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
		if _settings_scroll.visible and not _settings_only:
			_show_page(_main_page)
		else:
			_close(true)
	get_viewport().set_input_as_handled()   # no key reaches the game behind the menu

# ---------- open / close ----------
func _open() -> void:
	is_open = true
	Net.menu_open = true
	_scene_when_opened = get_tree().current_scene
	_prev_mouse = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_show_page(_main_page)
	_root.visible = true

# the settings button of the main menu
func open_settings() -> void:
	_open()
	_settings_only = true
	_show_page(_settings_page)

func _close(give_mouse_back: bool) -> void:
	if not is_open:
		return
	is_open = false
	_settings_only = false
	Net.menu_open = false
	_root.visible = false
	GameSettings.save_settings()
	var vv := Net.get_node_or_null("Voice")
	if vv != null:
		vv.save_audio_settings()
	if give_mouse_back and _prev_mouse == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _show_page(page: Control) -> void:
	_main_page.visible = page == _main_page
	_settings_scroll.visible = page == _settings_page
	if page == _settings_page:
		_settings_scroll.custom_minimum_size.y = minf(720.0, get_viewport().get_visible_rect().size.y * 0.8)
		_sync_voice_slider()
		_refresh_devices()
		_refresh_players()

func _on_leave() -> void:
	_close(false)
	Net.leave()
	Net.goto_scene(MAIN_MENU)   # (without this the room stayed open with no connection and errored every frame)

# ---------- building the screen ----------
func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP   # clicks never reach the game behind
	_root.theme = UITheme.make()
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(1.0, 0.72, 0.3, 0.55)   # a warm light veil instead of black
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UITheme.CREAM
	sb.set_corner_radius_all(18)
	sb.set_content_margin_all(28)
	sb.border_color = UITheme.ORANGE
	sb.set_border_width_all(3)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var holder := VBoxContainer.new()
	panel.add_child(holder)
	_main_page = _build_main_page()
	_settings_page = _build_settings_page()
	holder.add_child(_main_page)
	var scroll := ScrollContainer.new()   # the settings are long: they scroll
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(620, 0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(_settings_page)
	_settings_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.add_child(scroll)
	_settings_scroll = scroll

func _title(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 30)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(300, 46)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(cb)
	return b

func _heading(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", UITheme.ORANGE_DARK)
	return l

func _build_main_page() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.add_child(_title("Paused"))
	v.add_child(_button("Back to game", func(): _close(true)))
	v.add_child(_button("Settings", func(): _show_page(_settings_page)))
	v.add_child(_button("Leave", _on_leave))
	return v

# a row: a label on the left, the control on the right
func _row(text: String, control: Control) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 16)
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(250, 0)
	l.add_theme_font_size_override("font_size", 18)
	r.add_child(l)
	control.custom_minimum_size.x = maxf(control.custom_minimum_size.x, 240)
	r.add_child(control)
	return r

func _slider(value: float, max_value: float, cb: Callable) -> HBoxContainer:
	var box := HBoxContainer.new()
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = max_value
	s.step = 0.01
	s.value = value
	s.focus_mode = Control.FOCUS_NONE
	s.custom_minimum_size = Vector2(190, 28)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var lbl := Label.new()
	lbl.custom_minimum_size = Vector2(52, 0)
	lbl.text = "%d%%" % int(round(value * 100.0))
	s.value_changed.connect(func(x: float):
		lbl.text = "%d%%" % int(round(x * 100.0))
		cb.call(x))
	box.add_child(s)
	box.add_child(lbl)
	return box

func _check(value: bool, text: String, cb: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = value
	c.focus_mode = Control.FOCUS_NONE
	c.toggled.connect(cb)
	return c

func _build_settings_page() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.add_child(_title("Settings"))

	v.add_child(_heading("Sound"))
	v.add_child(_row("Master volume", _slider(GameSettings.master_volume, 1.0, func(x: float):
		GameSettings.master_volume = x
		GameSettings.apply())))
	var voice_box := _slider(1.0, 2.0, func(x: float):
		var voice := Net.get_node_or_null("Voice")
		if voice != null:
			voice.set_voice_volume(x))
	_voice_slider = voice_box.get_child(0) as HSlider
	_voice_label = voice_box.get_child(1) as Label
	v.add_child(_row("Other players' voices", voice_box))

	_in_opt = OptionButton.new()
	_in_opt.focus_mode = Control.FOCUS_NONE
	_in_opt.item_selected.connect(func(i: int):
		var voice := Net.get_node_or_null("Voice")
		if voice != null:
			voice.set_input_device(_in_opt.get_item_text(i)))
	v.add_child(_row("Microphone", _in_opt))
	_level_bar = ProgressBar.new()
	_level_bar.show_percentage = false
	_level_bar.min_value = 0.0
	_level_bar.max_value = 100.0
	_level_bar.custom_minimum_size = Vector2(240, 14)
	_level_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.add_child(_row("Microphone level", _level_bar))
	_out_opt = OptionButton.new()
	_out_opt.focus_mode = Control.FOCUS_NONE
	_out_opt.item_selected.connect(func(i: int):
		var voice := Net.get_node_or_null("Voice")
		if voice != null:
			voice.set_output_device(_out_opt.get_item_text(i)))
	v.add_child(_row("Speakers / headphones", _out_opt))
	v.add_child(_heading("Each player's volume (only changes what YOU hear)"))
	_players_box = VBoxContainer.new()
	_players_box.add_theme_constant_override("separation", 6)
	v.add_child(_players_box)

	v.add_child(_heading("Video"))
	v.add_child(_row("Fullscreen", _check(GameSettings.fullscreen, "On", func(on: bool):
		GameSettings.fullscreen = on
		GameSettings.apply())))
	v.add_child(_row("VSync", _check(GameSettings.vsync, "On", func(on: bool):
		GameSettings.vsync = on
		GameSettings.apply())))
	var fps := OptionButton.new()
	fps.focus_mode = Control.FOCUS_NONE
	for f in FPS_OPTIONS:
		fps.add_item("No limit" if f == 0 else "%d" % f)
	fps.select(maxi(0, FPS_OPTIONS.find(GameSettings.max_fps)))
	fps.item_selected.connect(func(i: int):
		GameSettings.max_fps = FPS_OPTIONS[i]
		GameSettings.apply())
	v.add_child(_row("Frame rate limit", fps))
	var aa := OptionButton.new()
	aa.focus_mode = Control.FOCUS_NONE
	for n in MSAA_NAMES:
		aa.add_item(n)
	aa.select(GameSettings.msaa)
	aa.item_selected.connect(func(i: int):
		GameSettings.msaa = i
		GameSettings.apply())
	v.add_child(_row("Anti-aliasing", aa))

	v.add_child(_heading("Camera"))
	var wob := _check(GameSettings.camera_wobble, "On", func(on: bool): GameSettings.camera_wobble = on)
	wob.tooltip_text = "On: the view follows the movements of the head (bobbing, nodding, swaying).\nOff: the view only follows where you look. Turn it off if it makes you dizzy."
	v.add_child(_row("Camera wobble", wob))
	var hint := Label.new()
	hint.text = "Off = the view only follows where you look (if the movement makes you dizzy)."
	hint.add_theme_font_size_override("font_size", 14)
	hint.modulate = Color(1, 1, 1, 0.6)
	v.add_child(hint)

	v.add_child(_button("Back", func(): _close(true) if _settings_only else _show_page(_main_page)))
	return v

func _sync_voice_slider() -> void:
	var voice := Net.get_node_or_null("Voice")
	if voice != null and _voice_slider != null:
		_voice_slider.set_value_no_signal(float(voice.voice_volume))
		_voice_label.text = "%d%%" % int(round(float(voice.voice_volume) * 100.0))

func _refresh_devices() -> void:
	var voice := Net.get_node_or_null("Voice")
	if voice == null:
		return
	_fill_options(_in_opt, voice.get_input_devices(), AudioServer.input_device)
	_fill_options(_out_opt, voice.get_output_devices(), AudioServer.output_device)

func _fill_options(opt: OptionButton, devices: PackedStringArray, current: String) -> void:
	opt.clear()
	for i in devices.size():
		opt.add_item(devices[i])
		if devices[i] == current:
			opt.select(i)

# one slider per other player, so a very loud (or very quiet) microphone can be balanced
func _refresh_players() -> void:
	for c in _players_box.get_children():
		c.queue_free()
	var voice := Net.get_node_or_null("Voice")
	if voice == null:
		return
	var me := multiplayer.get_unique_id()
	var any := false
	for id in Net.players:
		if id == me:
			continue
		any = true
		var pname := str(Net.players[id])
		var role := str(Net.roles.get(id, ""))
		var title := pname if role == "" else "%s (%s)" % [pname, role]
		var cur := float(voice.player_volumes.get(pname, 1.0))
		var box := _slider(cur, 2.0, func(x: float): voice.set_player_volume(id, pname, x))
		(box.get_child(0) as HSlider).drag_ended.connect(func(_c: bool): voice.save_audio_settings())
		_players_box.add_child(_row(title, box))
	if not any:
		var none := Label.new()
		none.text = "No other players are connected."
		_players_box.add_child(none)
