class_name GameSettings
extends RefCounted
# The player's settings (sound, video, camera). Saved in user://game_settings.cfg. Nothing to register: everything here is static.
# The menu that changes them is scripts/pause_menu.gd (Esc).

const PATH := "user://game_settings.cfg"

static var camera_wobble := true     # true: the camera follows the head's movements (bobbing, nodding, swaying); false: it only follows where he looks
static var master_volume := 1.0      # 0 - 1
static var fullscreen := false
static var vsync := true
static var max_fps := 0              # 0 = no limit
static var background_max_fps := 30  # limit while this window is NOT the one you are using (0 = same as the normal limit)
static var focused := true
static var msaa := 0                 # anti-aliasing: 0 = off, 1 = 2x, 2 = 4x
static var _loaded := false

static func load_settings() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	camera_wobble = bool(cfg.get_value("game", "camera_wobble", true))
	master_volume = clampf(float(cfg.get_value("sound", "master_volume", 1.0)), 0.0, 1.0)
	fullscreen = bool(cfg.get_value("video", "fullscreen", false))
	vsync = bool(cfg.get_value("video", "vsync", true))
	max_fps = maxi(0, int(cfg.get_value("video", "max_fps", 0)))
	msaa = clampi(int(cfg.get_value("video", "msaa", 0)), 0, 2)
	background_max_fps = maxi(0, int(cfg.get_value("video", "background_max_fps", 30)))

static func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("game", "camera_wobble", camera_wobble)
	cfg.set_value("sound", "master_volume", master_volume)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("video", "vsync", vsync)
	cfg.set_value("video", "max_fps", max_fps)
	cfg.set_value("video", "msaa", msaa)
	cfg.set_value("video", "background_max_fps", background_max_fps)
	cfg.save(PATH)

# the frame rate limit that counts right now (also called when the window gets or loses focus, see net.gd)
static func apply_fps() -> void:
	var limit := max_fps
	if not focused and background_max_fps > 0:
		limit = background_max_fps if limit == 0 else mini(limit, background_max_fps)
	Engine.max_fps = limit

# puts the sound and video settings to work (the camera setting is read by player.gd when it is needed)
static func apply() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.0001)))
	AudioServer.set_bus_mute(0, master_volume <= 0.001)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	apply_fps()
	var loop := Engine.get_main_loop() as SceneTree
	if loop != null:
		loop.root.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][msaa]
