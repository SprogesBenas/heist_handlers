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
const BACKGROUND_FPS_OPTIONS := [0, 15, 30, 60]
const MSAA_NAMES := ["Off", "2x", "4x"]

const MAIN_MENU := "res://scenes/main_menu.tscn"
var is_open := false
var _settings_only := false   # opened straight on the settings page (from the main menu): Esc / Back close it
var _root: Control
var _main_page: Control
var _settings_page: Control
var _settings_scroll: Control
var _capturing := ""          # the action that is waiting for a key
var _key_buttons := {}        # action -> its button on the Keybinds tab
var _players_panel: PanelContainer
var _settings_header: VBoxContainer   # title and tabs: stays put while the page under it scrolls
var _tab_pages := {}          # tab name -> its page
var _tab_buttons := {}
var _keys_tab: Control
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
	Keys.load_keys()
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
	if is_open or not (event is InputEventKey) or not event.pressed or event.echo or not Keys.is_back(event):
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
	if _capturing != "":   # waiting for the new key of an action (Esc: keep the old one)
		if event.pressed and not event.echo:
			if event.physical_keycode != KEY_ESCAPE and event.physical_keycode != 0:
				Keys.set_key(_capturing, event.physical_keycode)
			_capturing = ""
			_refresh_keys()
	elif event.pressed and not event.echo and Keys.is_back(event):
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
	_capturing = ""
	_refresh_keys()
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
	_settings_header.visible = page == _settings_page
	_players_panel.visible = page == _settings_page
	if page == _settings_page:
		_settings_scroll.custom_minimum_size.y = minf(600.0, get_viewport().get_visible_rect().size.y * 0.8 - 130.0)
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
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	center.add_child(row)
	row.add_child(panel)
	_players_panel = PanelContainer.new()
	var psb := sb.duplicate() as StyleBoxFlat
	psb.set_content_margin_all(20)
	psb.set_border_width_all(5)
	_players_panel.add_theme_stylebox_override("panel", psb)
	_players_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_players_panel.custom_minimum_size = Vector2(340, 0)
	row.add_child(_players_panel)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 10)
	_players_panel.add_child(side)
	var head := _title("Player volumes")
	head.add_theme_font_size_override("font_size", 26)
	side.add_child(head)
	var note := Label.new()
	note.text = "Only changes what YOU hear."
	note.add_theme_font_size_override("font_size", 14)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	side.add_child(note)
	_players_box = VBoxContainer.new()
	_players_box.add_theme_constant_override("separation", 10)
	side.add_child(_players_box)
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
	holder.add_child(_settings_header)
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
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	_settings_header = VBoxContainer.new()
	_settings_header.add_theme_constant_override("separation", 12)
	_settings_header.add_child(_title("Settings"))
	var tabs := HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override("separation", 8)
	for t in ["Video", "Audio", "Game", "Keybinds"]:
		var tab := _button(t, _show_tab.bind(t))
		tab.custom_minimum_size = Vector2(142, 40)
		tab.toggle_mode = true
		tabs.add_child(tab)
		_tab_buttons[t] = tab
	_settings_header.add_child(tabs)
	_settings_header.add_child(HSeparator.new())
	var v: VBoxContainer
	var pages := {}
	for t in ["Video", "Audio", "Game"]:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 12)
		pages[t] = box
	v = pages["Audio"]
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
	v = pages["Video"]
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
	var bg := OptionButton.new()
	bg.focus_mode = Control.FOCUS_NONE
	for f in BACKGROUND_FPS_OPTIONS:
		bg.add_item("Same as above" if f == 0 else "%d" % f)
	bg.select(maxi(0, BACKGROUND_FPS_OPTIONS.find(GameSettings.background_max_fps)))
	bg.item_selected.connect(func(i: int):
		GameSettings.background_max_fps = BACKGROUND_FPS_OPTIONS[i]
		GameSettings.apply())
	v.add_child(_row("Limit in background", bg))
	var aa := OptionButton.new()
	aa.focus_mode = Control.FOCUS_NONE
	for n in MSAA_NAMES:
		aa.add_item(n)
	aa.select(GameSettings.msaa)
	aa.item_selected.connect(func(i: int):
		GameSettings.msaa = i
		GameSettings.apply())
	v.add_child(_row("Anti-aliasing", aa))

	v = pages["Game"]
	var wob := _check(GameSettings.camera_wobble, "On", func(on: bool): GameSettings.camera_wobble = on)
	wob.tooltip_text = "On: the view follows the movements of the head (bobbing, nodding, swaying).\nOff: the view only follows where you look. Turn it off if it makes you dizzy."
	v.add_child(_row("Camera wobble", wob))
	var hint := Label.new()
	hint.text = "Off = the view only follows where you look (if the movement makes you dizzy)."
	hint.add_theme_font_size_override("font_size", 14)
	hint.modulate = Color(1, 1, 1, 0.6)
	v.add_child(hint)

	for t in pages:
		_tab_pages[t] = pages[t]
		page.add_child(pages[t])
	_keys_tab = _build_keys_tab()
	_tab_pages["Keybinds"] = _keys_tab
	page.add_child(_keys_tab)
	_show_tab.call_deferred("Video")
	page.add_child(_button("Back", func(): _close(true) if _settings_only else _show_page(_main_page)))
	return page

func _show_tab(tab: String) -> void:
	_capturing = ""
	_refresh_keys()
	for t in _tab_pages:
		(_tab_pages[t] as Control).visible = t == tab
		(_tab_buttons[t] as Button).set_pressed_no_signal(t == tab)
	(_settings_scroll as ScrollContainer).scroll_vertical = 0

func _build_keys_tab() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	var hint := Label.new()
	hint.text = "Click a key, then press the new one. Esc cancels. Red = used twice in the same group."
	hint.add_theme_font_size_override("font_size", 14)
	v.add_child(hint)
	for section in Keys.SECTIONS:
		v.add_child(_heading(section[0]))
		for a in section.slice(1):
			var action: String = a[0]
			var box := HBoxContainer.new()
			var key := _button("", func():
				_capturing = action
				_refresh_keys())
			key.custom_minimum_size = Vector2(190, 36)
			var reset := _button("Default", func():
				_capturing = ""
				Keys.reset(action)
				_refresh_keys())
			reset.custom_minimum_size = Vector2(90, 36)
			reset.add_theme_font_size_override("font_size", 16)
			box.add_child(key)
			box.add_child(reset)
			_key_buttons[action] = key
			v.add_child(_row(a[1], box))
	v.add_child(_button("Reset all keys to default", func():
		_capturing = ""
		Keys.reset()
		_refresh_keys()))
	_refresh_keys()
	return v

func _refresh_keys() -> void:
	for section in Keys.SECTIONS:
		var used := {}
		for a in section.slice(1):
			for c in Keys.codes(a[0]):
				used[c] = int(used.get(c, 0)) + 1
		for a in section.slice(1):
			var b: Button = _key_buttons.get(a[0])
			if b == null:
				continue
			var names := PackedStringArray(Keys.codes(a[0]).map(func(c): return Keys.key_name(c)))
			b.text = "Press a key..." if _capturing == a[0] else " / ".join(names)
			var twice: bool = Keys.codes(a[0]).any(func(c): return used[c] > 1)
			for state in ["font_color", "font_hover_color", "font_pressed_color"]:
				if twice:
					b.add_theme_color_override(state, Color(0.85, 0.1, 0.1))
				else:
					b.remove_theme_color_override(state)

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
		var entry := VBoxContainer.new()
		var who := Label.new()
		who.text = title
		who.add_theme_font_size_override("font_size", 20)
		entry.add_child(who)
		(box.get_child(0) as Control).custom_minimum_size = Vector2(230, 28)
		entry.add_child(box)
		_players_box.add_child(entry)
	if not any:
		var none := Label.new()
		none.text = "No other players are connected."
		_players_box.add_child(none)
