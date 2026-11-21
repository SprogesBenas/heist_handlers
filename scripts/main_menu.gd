extends Control

var name_edit := LineEdit.new()
var addr_edit := LineEdit.new()
var code_edit := LineEdit.new()
var status := Label.new()
var menu_box := VBoxContainer.new()
var lobby_box := VBoxContainer.new()
var player_list := Label.new()
var code_label := Label.new()
var copy_btn: Button
var roles_btn: Button
var start_btn: Button
var level_pick := OptionButton.new()
var level_label := Label.new()

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var root := VBoxContainer.new()
	root.custom_minimum_size = Vector2(460, 0)
	root.add_theme_constant_override("separation", 14)
	center.add_child(root)

	root.add_child(_label("HEIST HANDLERS", 40))
	status.add_theme_font_size_override("font_size", 18)
	root.add_child(status)
	root.add_child(menu_box)
	root.add_child(lobby_box)
	menu_box.add_theme_constant_override("separation", 10)
	lobby_box.add_theme_constant_override("separation", 10)

	# --- main menu ---
	var default_name := "Player%d" % randi_range(100, 999)
	if SteamManager.steam_ok:
		default_name = Steam.getPersonaName()
	menu_box.add_child(_label("Your name", 18))
	name_edit.text = default_name
	name_edit.add_theme_font_size_override("font_size", 22)
	menu_box.add_child(name_edit)

	menu_box.add_child(_btn("Host game (Steam)", _on_host_steam))
	menu_box.add_child(_label("Lobby code (to join a Steam game)", 18))
	code_edit.add_theme_font_size_override("font_size", 22)
	menu_box.add_child(code_edit)
	menu_box.add_child(_btn("Join game (Steam)", _on_join_steam))

	menu_box.add_child(_label("--- LAN testing ---", 16))
	menu_box.add_child(_btn("Host game (LAN)", _on_host))
	addr_edit.text = "127.0.0.1"
	addr_edit.add_theme_font_size_override("font_size", 22)
	menu_box.add_child(addr_edit)
	menu_box.add_child(_btn("Join game (LAN)", _on_join))

	# --- lobby ---
	lobby_box.add_child(_label("Lobby", 28))
	code_label.add_theme_font_size_override("font_size", 18)
	lobby_box.add_child(code_label)
	copy_btn = _btn("Copy lobby code", func(): DisplayServer.clipboard_set(str(Net.lobby_id)))
	lobby_box.add_child(copy_btn)
	player_list.add_theme_font_size_override("font_size", 22)
	lobby_box.add_child(player_list)
	roles_btn = _btn("Assign roles (random)", func(): Net.assign_roles())
	lobby_box.add_child(roles_btn)
	level_label.add_theme_font_size_override("font_size", 22)
	lobby_box.add_child(level_label)
	level_pick.add_theme_font_size_override("font_size", 22)
	for i in Net.LEVEL_FILES.size():
		level_pick.add_item(Net.level_name(i), i)
	level_pick.item_selected.connect(func(idx: int): Net.set_level(idx))
	lobby_box.add_child(level_pick)
	start_btn = _btn("Start heist", func(): Net.start_heist())
	lobby_box.add_child(start_btn)
	lobby_box.add_child(_btn("Leave", _on_leave))

	Net.players_changed.connect(_refresh)
	Net.roles_changed.connect(_refresh)
	Net.level_changed.connect(_refresh)
	Net.joined.connect(_show_lobby)
	Net.lobby_ready.connect(_show_lobby)
	Net.connection_failed.connect(_on_connection_failed)
	Net.server_lost.connect(_on_server_lost)
	Net.steam_error.connect(func(msg: String): status.text = msg)

	# coming back from a heist: we are still connected, so show the lobby
	if Net.is_online():
		_show_lobby()
	else:
		_show_menu("")

func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	return l

func _btn(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(cb)
	return b

func _show_menu(msg: String) -> void:
	menu_box.visible = true
	lobby_box.visible = false
	status.text = msg

func _show_lobby() -> void:
	menu_box.visible = false
	lobby_box.visible = true
	status.text = ""
	var is_steam: bool = Net.lobby_id != 0
	code_label.visible = is_steam
	copy_btn.visible = is_steam
	code_label.text = "Lobby code: %d" % Net.lobby_id
	roles_btn.visible = multiplayer.is_server()
	level_pick.visible = multiplayer.is_server()
	level_label.visible = not multiplayer.is_server()
	start_btn.visible = multiplayer.is_server()
	_refresh()

func _on_host_steam() -> void:
	status.text = "Creating Steam lobby..."
	Net.host_steam(name_edit.text)

func _on_join_steam() -> void:
	status.text = "Joining Steam lobby..."
	Net.join_steam(code_edit.text, name_edit.text)

func _on_host() -> void:
	var err: int = Net.host(name_edit.text)
	if err != OK:
		status.text = "Could not host (error %d). Is another window already hosting?" % err
		return
	_show_lobby()

func _on_join() -> void:
	status.text = "Connecting..."
	var err: int = Net.join(addr_edit.text, name_edit.text)
	if err != OK:
		status.text = "Could not start connecting (error %d)." % err

func _on_leave() -> void:
	Net.leave()
	_show_menu("")

func _on_connection_failed() -> void:
	_show_menu("Connection failed. Is the host running?")

func _on_server_lost() -> void:
	_show_menu("Lost connection to the host.")

func _refresh() -> void:
	level_pick.select(Net.level_index)
	level_label.text = "Level: %s (chosen by the host)" % Net.level_name(Net.level_index)
	if start_btn:
		start_btn.disabled = Net.roles.is_empty()
	var lines := PackedStringArray()
	for id in Net.players:
		var line: String = Net.players[id]
		if id == multiplayer.get_unique_id():
			line += " (you)"
		if id == 1:
			line += " [host]"
		if Net.roles.has(id):
			line += "  -  " + Net.roles[id]
		lines.append(line)
	player_list.text = "\n".join(lines)
