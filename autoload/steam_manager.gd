extends Node

var steam_ok := false

func _ready() -> void:
	var result: Dictionary = Steam.steamInitEx(480, true)
	print("Steam init result: ", result)
	steam_ok = result["status"] == Steam.STEAM_API_INIT_RESULT_OK
	if steam_ok:
		print("Hello, ", Steam.getPersonaName(), "!")
	else:
		push_warning("Steam failed to start. Is the Steam client open and logged in?")
