extends Node

const PORT := 7777
const MAX_PLAYERS := 5
const ROLE_ORDER := ["Navigator", "Eyes", "Locksmith", "Hacker"]

signal players_changed
signal roles_changed
signal joined
signal connection_failed
signal server_lost

var players: Dictionary = {}  # peer_id -> name
var roles: Dictionary = {}    # peer_id -> role
var my_name := "Player"

func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

func host(player_name: String) -> Error:
	my_name = _clean_name(player_name)
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, MAX_PLAYERS)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	players.clear()
	roles.clear()
	players[1] = my_name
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

func leave() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	players.clear()
	roles.clear()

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

func _clean_name(n: String) -> String:
	var s := n.strip_edges().substr(0, 20)
	return s if s != "" else "Player"

# --- connection events ---
func _on_connected_to_server() -> void:
	_register.rpc_id(1, my_name)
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
	_sync_players.rpc(players)
	_sync_roles.rpc({})

# --- RPCs ---
@rpc("any_peer", "reliable")
func _register(player_name: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	players[id] = _clean_name(player_name)
	_sync_players.rpc(players)
	_sync_roles.rpc({})

@rpc("authority", "call_local", "reliable")
func _sync_players(new_players: Dictionary) -> void:
	players = new_players
	players_changed.emit()

@rpc("authority", "call_local", "reliable")
func _sync_roles(new_roles: Dictionary) -> void:
	roles = new_roles
	roles_changed.emit()
