extends Node

const PORT := 7777
const MAX_PLAYERS := 5
const ROLE_ORDER := ["Navigator", "Eyes", "Locksmith", "Hacker"]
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

const SHIRT_SETTINGS_PATH := "user://shirt.cfg"
const DEFAULT_SHIRT := Color(0.235, 0.015, 0.906)   # the shirt colour of character_teen.glb

var players: Dictionary = {}  # peer_id -> name
var roles: Dictionary = {}    # peer_id -> role
var my_name := "Player"
var lobby_id := 0             # Steam lobby ID, 0 when not using Steam
var heist_seed := 0
var level_index := 0   # which entry of LEVEL_FILES the next heist uses (the host picks it)
var shirt_colors: Dictionary = {}   # peer_id -> Color (the host keeps the master copy and sends it to everybody)
var my_shirt := DEFAULT_SHIRT
var menu_message := ""   # shown once on the main menu (e.g. "Lost connection to the host.")

func _ready() -> void:
	_load_shirt()
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	# in-game voice chat (see voice.gd); it must always be named "Voice" so the RPC paths match
	var voice := preload("res://autoload/voice.gd").new()
	voice.name = "Voice"
	add_child(voice)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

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
	players_changed.emit()
	lobby_ready.emit()

func join_steam(code: String, player_name: String) -> void:
	my_name = _clean_name(player_name)
	if not SteamManager.steam_ok:
		steam_error.emit("Steam is not running or not logged in.")
		return
	var id := code.strip_edges().to_int()
	if id <= 0:
		steam_error.emit("That lobby code doesn't look right.")
		return
	Steam.lobby_joined.connect(_on_lobby_joined, CONNECT_ONE_SHOT)
	Steam.joinLobby(id)

func _on_lobby_joined(joined_lobby: int, _permissions: int, _locked: bool, response: int) -> void:
	if response != 1:
		steam_error.emit("Could not join the lobby (code %d). Is the code right?" % response)
		return
	lobby_id = joined_lobby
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
	_reset_lists()

func _reset_lists() -> void:
	players.clear()
	roles.clear()
	shirt_colors.clear()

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
			new_roles[ids[i]] = ROLE_ORDER[i - 1]
	_sync_roles.rpc(new_roles)

func level_name(i: int) -> String:
	var s: Script = load(LEVEL_FILES[i])
	return str(s.get_script_constant_map().get("NAME", "Level %d" % (i + 1)))

func set_level(i: int) -> void:
	if multiplayer.is_server():
		_sync_level.rpc(clampi(i, 0, LEVEL_FILES.size() - 1))

func start_heist() -> void:
	if multiplayer.is_server() and not roles.is_empty():
		_begin_heist.rpc(randi(), level_index)

func return_to_lobby() -> void:
	if multiplayer.is_server():
		_back_to_lobby.rpc()

func send_runner_state(pos: Vector3, yaw: float, pitch: float, light: bool) -> void:
	if is_online():
		_runner_state.rpc(pos, yaw, pitch, light)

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
	_sync_players.rpc(players)
	_sync_roles.rpc({})
	_sync_shirts.rpc(shirt_colors)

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
	get_tree().change_scene_to_file("res://scenes/building.tscn")

@rpc("authority", "call_local", "reliable")
func _back_to_lobby() -> void:
	get_tree().change_scene_to_file("res://scenes/waiting_room.tscn")

@rpc("any_peer", "unreliable")
func _runner_state(pos: Vector3, yaw: float, pitch: float, light: bool) -> void:
	if roles.get(multiplayer.get_remote_sender_id(), "") != "Runner":
		return
	runner_state.emit(pos, yaw, pitch, light)

@rpc("any_peer", "reliable")
func _door_state(id: int, open: bool, side: float) -> void:
	door_state.emit(id, open, side)

@rpc("any_peer", "reliable")
func _event(kind: String, value: float) -> void:
	event_received.emit(kind, value)

@rpc("authority", "unreliable")
func _guard_state(id: int, pos: Vector3, yaw: float, state: int) -> void:
	guard_state.emit(id, pos, yaw, state)
