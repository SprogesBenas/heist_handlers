extends Node

const SessionScript := preload("res://scripts/session.gd")
const FaceScript := preload("res://scripts/face.gd")
const PORT := 7777
const MAX_PLAYERS := 5
const HANDLER := "Handler"   # everybody who is not the Runner: they share one room and may use any of its computers
# every level file, in the order the host sees them in the lobby (add new levels here)
const LEVEL_FILES := [
	"res://levels/level_01.gd", "res://levels/level_02.gd", "res://levels/level_03.gd",
	"res://levels/level_04.gd", "res://levels/level_05.gd", "res://levels/level_06.gd", "res://levels/level_07.gd",
]

signal players_changed
signal roles_changed
signal joined
signal lobby_ready
signal level_changed
signal connection_failed
signal server_lost
signal steam_error(message: String)
signal runner_state(pos: Vector3, yaw: float, pitch: float, light: bool)
signal door_state(id: int, open: bool, side: float)
signal event_received(kind: String, value: float)
signal guard_state(id: int, pos: Vector3, yaw: float, state: int)
signal shirts_changed
signal faces_changed   # somebody's face (eyes, nose, mouth) changed: every character rebuilds it (character_rig.gd)
signal talk_level(id: int, level: float)   # how loud somebody is talking (0..1), only for the video call picture: no audio is sent
signal handler_pose(id: int, pos: Vector3, yaw: float, pitch: float, mode: int, crouch: bool, desk: int)   # where a Handler is in the shared room
signal desk_data(kind: String, data: Variant)   # what was done on one of the shared computers (drawings, charged buttons)
signal phone_frame(id: int, bytes: PackedByteArray)   # a picture of somebody's phone screen (a small JPEG), see phone.gd
signal session_changed   # phase 11: the money / gear / heist number changed

const SHIRT_SETTINGS_PATH := "user://shirt.cfg"
const FACE_SETTINGS_PATH := "user://face.cfg"
const FACE_SEND_INTERVAL := 0.12   # a face you are editing is sent at most this often
const TALK_SEND_INTERVAL := 0.08   # how often everybody's voice level is sent (for the mouths)
const DEFAULT_SHIRT := Color(0.235, 0.015, 0.906)   # the shirt colour of character_teen.glb

var players: Dictionary = {}  # peer_id -> name
var roles: Dictionary = {}    # peer_id -> role
var session: Dictionary = {}   # phase 11: the session (several heists in a row), see scripts/session.gd. Empty = no session
var my_name := "Player"
var lobby_id := 0             # Steam lobby ID, 0 when not using Steam
var lobby_code := ""          # the short code (6 characters) of the Steam lobby: this is what players type to join (the long lobby ID stays the real address)
const CODE_LENGTH := 6
const CODE_CHARS := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"   # no 0/O, 1/I/L: easy to read out loud
const CODE_KEY := "hh_code"   # the Steam lobby data key the code is stored under
var heist_seed := 0
var level_index := 0   # which entry of LEVEL_FILES the next heist uses (the host picks it)
var shirt_colors: Dictionary = {}   # peer_id -> Color (the host keeps the master copy and sends it to everybody)
var my_shirt := DEFAULT_SHIRT
var face_data: Dictionary = {}   # peer_id -> face dictionary (see scripts/face.gd); the host keeps the master copy, like the shirts
var my_face: Dictionary = {}
var talk_levels: Dictionary = {}   # peer_id -> {"t": msec, "lvl": 0..1}
var _face_dirty := false
var _face_sent_at := 0.0
var _talk_timer := 0.0
var menu_message := ""   # shown once on the main menu (e.g. "Lost connection to the host.")

var loading: Node = null   # the loading screen (loading_screen.gd)
var menu_open := false   # the Esc menu is open (pause_menu.gd): players and rooms ignore their input meanwhile

func _ready() -> void:
	_load_shirt()
	my_face = FaceScript.default_face()
	_load_face()
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	# the loading screen (see loading_screen.gd): created first, so it covers the very first frame of the game
	var loading_screen := preload("res://scripts/loading_screen.gd").new()
	loading_screen.name = "Loading"
	add_child(loading_screen)
	loading = loading_screen
	# in-game voice chat (see voice.gd); it must always be named "Voice" so the RPC paths match
	var voice := preload("res://autoload/voice.gd").new()
	voice.name = "Voice"
	add_child(voice)
	# the Esc menu (leave / settings / back to game), see pause_menu.gd; added after Voice so it sees the keys first
	var pause := preload("res://scripts/pause_menu.gd").new()
	pause.name = "PauseMenu"
	add_child(pause)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

# every change of scene goes through here: the loading screen covers it (see loading_screen.gd)
func goto_scene(path: String) -> void:
	if loading != null:
		loading.goto(path)
	else:
		get_tree().change_scene_to_file(path)

func is_online() -> bool:
	var p := multiplayer.multiplayer_peer
	return p != null and not (p is OfflineMultiplayerPeer) \
		and p.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

# ---------- LAN (ENet, for development) ----------
func host(player_name: String) -> Error:
	my_name = _clean_name(player_name)
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, MAX_PLAYERS)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	_reset_lists()
	players[1] = my_name
	shirt_colors[1] = my_shirt
	face_data[1] = my_face
	players_changed.emit()
	return OK

func join(address: String, player_name: String) -> Error:
	my_name = _clean_name(player_name)
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address.strip_edges(), PORT)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	return OK

# ---------- Steam relay ----------
func host_steam(player_name: String) -> void:
	my_name = _clean_name(player_name)
	if not SteamManager.steam_ok:
		steam_error.emit("Steam is not running or not logged in.")
		return
	Steam.lobby_created.connect(_on_lobby_created, CONNECT_ONE_SHOT)
	Steam.createLobby(Steam.LOBBY_TYPE_PUBLIC, MAX_PLAYERS)

func _on_lobby_created(result: int, new_lobby_id: int) -> void:
	if result != 1:
		steam_error.emit("Could not create Steam lobby (code %d)." % result)
		return
	lobby_id = new_lobby_id
	lobby_code = _make_code()
	Steam.setLobbyData(new_lobby_id, CODE_KEY, lobby_code)
	var peer = SteamMultiplayerPeer.new()
	var err: int = peer.host_with_lobby(new_lobby_id)
	if err != OK:
		Steam.leaveLobby(new_lobby_id)
		lobby_id = 0
		steam_error.emit("Could not start Steam host (error %d)." % err)
		return
	multiplayer.multiplayer_peer = peer
	_reset_lists()
	players[1] = my_name
	shirt_colors[1] = my_shirt
	face_data[1] = my_face
	players_changed.emit()
	lobby_ready.emit()

func join_steam(code: String, player_name: String) -> void:
	my_name = _clean_name(player_name)
	if not SteamManager.steam_ok:
		steam_error.emit("Steam is not running or not logged in.")
		return
	var text := code.strip_edges()
	if text.length() > 10 and text.is_valid_int():   # an old long lobby ID still works
		_join_lobby_id(text.to_int())
		return
	text = text.to_upper().replace(" ", "")
	if text.length() != CODE_LENGTH:
		steam_error.emit("The lobby code has %d characters (letters and numbers)." % CODE_LENGTH)
		return
	# look for the public lobby that has this code (worldwide: a friend may be far away)
	Steam.addRequestLobbyListDistanceFilter(Steam.LOBBY_DISTANCE_FILTER_WORLDWIDE)
	Steam.addRequestLobbyListStringFilter(CODE_KEY, text, Steam.LOBBY_COMPARISON_EQUAL)
	Steam.addRequestLobbyListResultCountFilter(5)
	Steam.lobby_match_list.connect(_on_lobby_match_list, CONNECT_ONE_SHOT)
	Steam.requestLobbyList()

func _on_lobby_match_list(lobbies: Array) -> void:
	if lobbies.is_empty():
		steam_error.emit("No game found with that code. Is it right? Is the host still waiting?")
		return
	_join_lobby_id(int(lobbies[0]))

func _join_lobby_id(id: int) -> void:
	if id <= 0:
		steam_error.emit("That lobby code doesn't look right.")
		return
	Steam.lobby_joined.connect(_on_lobby_joined, CONNECT_ONE_SHOT)
	Steam.joinLobby(id)

func _make_code() -> String:
	var c := ""
	for i in CODE_LENGTH:
		c += CODE_CHARS[randi() % CODE_CHARS.length()]
	return c

func _on_lobby_joined(joined_lobby: int, _permissions: int, _locked: bool, response: int) -> void:
	if response != 1:
		steam_error.emit("Could not join the lobby (code %d). Is the code right?" % response)
		return
	lobby_id = joined_lobby
	lobby_code = Steam.getLobbyData(joined_lobby, CODE_KEY)   # (to show it in the waiting room too)
	var peer = SteamMultiplayerPeer.new()
	var err: int = peer.connect_to_lobby(joined_lobby)
	if err != OK:
		Steam.leaveLobby(joined_lobby)
		lobby_id = 0
		steam_error.emit("Could not connect to the host (error %d)." % err)
		return
	multiplayer.multiplayer_peer = peer

# ---------- shared ----------
func leave() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	if lobby_id != 0 and SteamManager.steam_ok:
		Steam.leaveLobby(lobby_id)
	lobby_id = 0
	lobby_code = ""
	_reset_lists()

func _reset_lists() -> void:
	session = {}
	players.clear()
	roles.clear()
	shirt_colors.clear()
	face_data.clear()
	talk_levels.clear()

# ---------- face ----------
# The face you made in the wardrobe: saved on this PC, sent to everybody, and shown on your character everywhere
# (waiting room, mirror, the Runner in the Handlers' feed and cameras, the Handlers in the video call).
func face_of(id: int) -> Dictionary:
	if id == multiplayer.get_unique_id():
		return my_face   # (always the newest, even if the host's copy is a moment behind)
	var f = face_data.get(id)
	return FaceScript.clean(f) if typeof(f) == TYPE_DICTIONARY else FaceScript.default_face()

func set_my_face(d: Dictionary) -> void:
	my_face = FaceScript.clean(d)
	faces_changed.emit()   # you see it at once
	_face_dirty = true     # ...and it is saved and sent in _process (at most every FACE_SEND_INTERVAL, so dragging a slider doesn't flood the network)

func _flush_face() -> void:
	_face_dirty = false
	_face_sent_at = Time.get_ticks_msec() / 1000.0
	var cf := ConfigFile.new()
	cf.set_value("face", "data", my_face)
	cf.save(FACE_SETTINGS_PATH)
	if not is_online():
		return
	if multiplayer.is_server():
		face_data[1] = my_face
		_sync_faces.rpc(face_data)
	else:
		_face_up.rpc_id(1, my_face)

func _load_face() -> void:
	var cf := ConfigFile.new()
	if cf.load(FACE_SETTINGS_PATH) == OK:
		my_face = FaceScript.clean(cf.get_value("face", "data", {}))

# ---------- how loud somebody talks (0..1): the mouths and the red faces use it. Nothing of the voice itself is sent here ----------
func my_talk_level() -> float:
	if not Mic.enabled:
		return 0.0
	var v := get_node_or_null("Voice")
	if v != null and v.get("muted") == true:
		return 0.0   # (a muted mic, e.g. the unplugged-cable sabotage: nobody hears him, so his mouth doesn't move either)
	return clampf((Mic.level_db + 50.0) / 30.0, 0.0, 1.0)

func talk_of(id: int) -> float:
	if id == multiplayer.get_unique_id():
		return my_talk_level()
	var t = talk_levels.get(id)
	if t == null or Time.get_ticks_msec() - int(t["t"]) > 500:
		return 0.0
	return float(t["lvl"])

# the frame rate is limited while the window is in the background (with several instances on one PC this matters a lot)
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		GameSettings.load_settings()
		GameSettings.focused = what == NOTIFICATION_APPLICATION_FOCUS_IN
		GameSettings.apply_fps()

func _process(delta: float) -> void:
	if _face_dirty and Time.get_ticks_msec() / 1000.0 - _face_sent_at >= FACE_SEND_INTERVAL:
		_flush_face()
	_talk_timer += delta
	if _talk_timer >= TALK_SEND_INTERVAL:
		_talk_timer = 0.0
		send_talk(my_talk_level())   # (does nothing offline)

# ---------- shirt colour ----------
func shirt_of(id: int) -> Color:
	var c = shirt_colors.get(id, DEFAULT_SHIRT)
	return c if typeof(c) == TYPE_COLOR else DEFAULT_SHIRT

func set_my_shirt(c: Color) -> void:
	c.a = 1.0
	my_shirt = c
	_save_shirt()
	if not is_online():
		return
	if multiplayer.is_server():
		shirt_colors[1] = c
		_sync_shirts.rpc(shirt_colors)
	else:
		_shirt_up.rpc_id(1, c)

func _load_shirt() -> void:
	var cf := ConfigFile.new()
	if cf.load(SHIRT_SETTINGS_PATH) == OK:
		var c = cf.get_value("shirt", "color", DEFAULT_SHIRT)
		if typeof(c) == TYPE_COLOR:
			my_shirt = c

func _save_shirt() -> void:
	var cf := ConfigFile.new()
	cf.set_value("shirt", "color", my_shirt)
	cf.save(SHIRT_SETTINGS_PATH)

func assign_roles() -> void:
	if not multiplayer.is_server():
		return
	var ids: Array = players.keys()
	ids.shuffle()
	var new_roles := {}
	for i in ids.size():
		if i == 0:
			new_roles[ids[i]] = "Runner"
		else:
			new_roles[ids[i]] = HANDLER
	_sync_roles.rpc(new_roles)

func level_name(i: int) -> String:
	var s: Script = load(LEVEL_FILES[i])
	return str(s.get_script_constant_map().get("NAME", "Level %d" % (i + 1)))

func set_level(i: int) -> void:
	if multiplayer.is_server():
		_sync_level.rpc(clampi(i, 0, LEVEL_FILES.size() - 1))

func start_heist() -> void:
	if multiplayer.is_server() and not roles.is_empty():
		if not SessionScript.is_active(session):
			_sync_session.rpc(SessionScript.new_state())   # the team's money and items stay from heist to heist (until somebody leaves)
		_begin_heist.rpc(randi(), level_index)

# ---------- phase 11: the team's money, items and difficulty (Net.session) ----------
# the heist is over (host only): pay the team
func session_settle(won: bool, time_left: float, alarms: int) -> void:
	if multiplayer.is_server() and SessionScript.is_active(session):
		var n := SessionScript.settle(session, won, time_left, alarms)
		if n != session:
			_sync_session.rpc(n)

# the host buys an item in the shop (it replaces the item the team had in that category)
func session_buy(id: String) -> void:
	if multiplayer.is_server() and SessionScript.is_active(session):
		var n := SessionScript.buy(session, id)
		if n != session:
			_sync_session.rpc(n)

func goto_shop() -> void:
	if multiplayer.is_server():
		_goto_shop.rpc()

# the roles of the people in the next heist (the same function is used by the shop screen to show them)
func next_roles() -> Dictionary:
	# the Runner's job moves on to the next player
	var ids: Array = players.keys()
	ids.sort()
	var runner := -1
	for i in ids.size():
		if roles.get(ids[i], "") == "Runner":
			runner = i
	var out := {}
	for i in ids.size():
		out[ids[i]] = "Runner" if i == (runner + 1) % ids.size() else HANDLER
	return out

# The team leaves the shop: the next heist is a little harder, the roles move one step on, and everybody goes back to the waiting room
# (the host picks the level there and starts the heist). The money and the items the team bought stay.
func leave_shop() -> void:
	if multiplayer.is_server() and SessionScript.is_active(session):
		_sync_session.rpc(SessionScript.return_all(SessionScript.next_heist(session)))
		_sync_roles.rpc(next_roles())
		_back_to_lobby.rpc()

# items: take from the stash, give back, use up
func session_buy_item(id: String) -> void:
	if multiplayer.is_server() and SessionScript.is_active(session):
		var n := SessionScript.buy_item(session, id)
		if n != session:
			_sync_session.rpc(n)

func session_take(item: String) -> void:
	_ask_items("take", item)

func session_give(slot: int) -> void:
	_ask_items("give", slot)

func session_use_item(slot: int) -> void:
	_ask_items("use", slot)

func _ask_items(what: String, arg: Variant) -> void:
	if multiplayer.is_server():
		_items(what, arg)
	elif is_online():
		_items.rpc_id(1, what, arg)

@rpc("any_peer", "reliable")
func _items(what: String, arg: Variant) -> void:
	if not multiplayer.is_server() or not SessionScript.is_active(session):
		return
	var id := multiplayer.get_remote_sender_id()
	if id == 0:
		id = multiplayer.get_unique_id()
	var n := session
	match what:
		"take":
			n = SessionScript.take(session, id, str(arg))
		"give":
			n = SessionScript.empty_slot(session, id, int(arg), true)
		"use":
			n = SessionScript.empty_slot(session, id, int(arg), false)
	if n != session:
		_sync_session.rpc(n)

# the Runner was caught (host)
func session_lose_runner() -> void:
	if multiplayer.is_server() and SessionScript.is_active(session):
		for id in roles:
			if roles[id] == "Runner":
				_sync_session.rpc(SessionScript.lose(session, id))

func return_to_lobby() -> void:
	if multiplayer.is_server() and SessionScript.is_active(session):
		_sync_session.rpc(SessionScript.return_all(session))
	if multiplayer.is_server():
		_back_to_lobby.rpc()

func send_runner_state(pos: Vector3, yaw: float, pitch: float, light: bool) -> void:
	if is_online():
		_runner_state.rpc(pos, yaw, pitch, light)

func send_talk(level: float) -> void:
	if is_online():
		_talk.rpc(level)

func send_handler_pose(pos: Vector3, yaw: float, pitch: float, mode: int, crouch: bool, desk: int) -> void:
	if is_online():
		_handler_pose.rpc(pos, yaw, pitch, mode, crouch, desk)

func send_desk_data(kind: String, data: Variant) -> void:
	if is_online():
		_desk_data.rpc(kind, data)

@rpc("any_peer", "reliable")
func _desk_data(kind: String, data: Variant) -> void:
	if players.has(multiplayer.get_remote_sender_id()):
		desk_data.emit(kind, data)

func send_phone_frame(bytes: PackedByteArray) -> void:
	if is_online():
		_phone_frame.rpc(bytes)

func send_door(id: int, open: bool, side: float) -> void:
	if is_online():
		_door_state.rpc(id, open, side)

func send_event(kind: String, value: float) -> void:
	if is_online():
		_event.rpc(kind, value)

func send_guard(id: int, pos: Vector3, yaw: float, state := 0) -> void:
	if is_online() and multiplayer.is_server():
		_guard_state.rpc(id, pos, yaw, state)

func _clean_name(n: String) -> String:
	var s := n.strip_edges().substr(0, 20)
	return s if s != "" else "Player"

# ---------- connection events ----------
func _on_connected_to_server() -> void:
	_register.rpc_id(1, my_name)
	_shirt_up.rpc_id(1, my_shirt)
	_face_up.rpc_id(1, my_face)
	joined.emit()

func _on_connection_failed() -> void:
	leave()
	connection_failed.emit()

func _on_server_disconnected() -> void:
	leave()
	server_lost.emit()

func _on_peer_disconnected(id: int) -> void:
	if not multiplayer.is_server():
		return
	players.erase(id)
	shirt_colors.erase(id)
	face_data.erase(id)
	talk_levels.erase(id)
	_sync_players.rpc(players)
	_sync_roles.rpc({})
	_sync_shirts.rpc(shirt_colors)
	_sync_faces.rpc(face_data)

# ---------- RPCs ----------
@rpc("any_peer", "reliable")
func _register(player_name: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	players[id] = _clean_name(player_name)
	_sync_players.rpc(players)
	_sync_roles.rpc({})
	_sync_level.rpc(level_index)
	_sync_session.rpc(session)

@rpc("any_peer", "reliable")
func _shirt_up(c: Color) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return
	c.a = 1.0
	shirt_colors[id] = c
	_sync_shirts.rpc(shirt_colors)

@rpc("any_peer", "reliable")
func _face_up(d: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return
	face_data[id] = FaceScript.clean(d)
	_sync_faces.rpc(face_data)

@rpc("authority", "call_local", "reliable")
func _sync_faces(new_faces: Dictionary) -> void:
	face_data = new_faces
	faces_changed.emit()

@rpc("authority", "call_local", "reliable")
func _sync_shirts(new_colors: Dictionary) -> void:
	shirt_colors = new_colors
	shirts_changed.emit()

@rpc("authority", "call_local", "reliable")
func _sync_players(new_players: Dictionary) -> void:
	players = new_players
	players_changed.emit()

@rpc("authority", "call_local", "reliable")
func _sync_roles(new_roles: Dictionary) -> void:
	roles = new_roles
	roles_changed.emit()

@rpc("authority", "call_local", "reliable")
func _sync_level(i: int) -> void:
	level_index = clampi(i, 0, LEVEL_FILES.size() - 1)
	level_changed.emit()

@rpc("authority", "call_local", "reliable")
func _begin_heist(seed_value: int, level: int) -> void:
	heist_seed = seed_value
	level_index = clampi(level, 0, LEVEL_FILES.size() - 1)
	goto_scene("res://scenes/building.tscn")

@rpc("authority", "call_local", "reliable")
func _sync_session(s: Dictionary) -> void:
	session = s
	session_changed.emit()

@rpc("authority", "call_local", "reliable")
func _goto_shop() -> void:
	goto_scene("res://scenes/shop.tscn")

@rpc("authority", "call_local", "reliable")
func _back_to_lobby() -> void:
	goto_scene("res://scenes/waiting_room.tscn")

@rpc("any_peer", "unreliable")
func _runner_state(pos: Vector3, yaw: float, pitch: float, light: bool) -> void:
	if roles.get(multiplayer.get_remote_sender_id(), "") != "Runner":
		return
	runner_state.emit(pos, yaw, pitch, light)

@rpc("any_peer", "unreliable")
func _talk(level: float) -> void:
	var id := multiplayer.get_remote_sender_id()
	level = clampf(level, 0.0, 1.0)
	talk_levels[id] = {"t": Time.get_ticks_msec(), "lvl": level}
	talk_level.emit(id, level)

@rpc("any_peer", "unreliable")
func _handler_pose(pos: Vector3, yaw: float, pitch: float, mode: int, crouch: bool, desk: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if players.has(sender):   # (in the shop the Runner walks around too)
		handler_pose.emit(sender, pos, yaw, pitch, mode, crouch, desk)

@rpc("any_peer", "unreliable")
func _phone_frame(bytes: PackedByteArray) -> void:
	if bytes.size() > 0 and bytes.size() < 30000:
		phone_frame.emit(multiplayer.get_remote_sender_id(), bytes)

@rpc("any_peer", "reliable")
func _door_state(id: int, open: bool, side: float) -> void:
	door_state.emit(id, open, side)

@rpc("any_peer", "reliable")
func _event(kind: String, value: float) -> void:
	event_received.emit(kind, value)

@rpc("authority", "unreliable")
func _guard_state(id: int, pos: Vector3, yaw: float, state: int) -> void:
	guard_state.emit(id, pos, yaw, state)
