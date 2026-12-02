extends Node

signal frames_captured(frames: PackedVector2Array)
signal loud_started

const BUS_NAME := "MicCapture"
const SETTINGS_PATH := "user://settings.cfg"

var enabled := false
var level_db := -80.0
var threshold_db := -30.0
var is_loud := false

var _capture: AudioEffectCapture
var _player: AudioStreamPlayer
var _loud_time := 0.0

func _ready() -> void:
	_load_settings()
	if not ProjectSettings.get_setting("audio/driver/enable_input", false):
		push_warning("Mic: 'Enable Input' is off in Project Settings > Audio > Driver.")
		return
	var idx := AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, BUS_NAME)
	_capture = AudioEffectCapture.new()
	AudioServer.add_bus_effect(idx, _capture)
	AudioServer.set_bus_mute(idx, true)  # capture still works, you just don't hear yourself
	_player = AudioStreamPlayer.new()
	_player.stream = AudioStreamMicrophone.new()
	_player.bus = BUS_NAME
	add_child(_player)
	_player.play()
	enabled = true

func _process(delta: float) -> void:
	if not enabled:
		return
	var n := _capture.get_frames_available()
	var target_db := level_db
	if n > 0:
		var frames := _capture.get_buffer(n)
		var sum := 0.0
		for f in frames:
			sum += (f.x * f.x + f.y * f.y) * 0.5
		var rms := sqrt(sum / frames.size())
		target_db = linear_to_db(maxf(rms, 0.00001))
		frames_captured.emit(frames)
	else:
		target_db = -80.0
	var rate := 20.0 if target_db > level_db else 6.0
	level_db = lerpf(level_db, target_db, clampf(delta * rate, 0.0, 1.0))

	if level_db > threshold_db + Net.SessionScript.mic_db(Net.session):   # (a better mic from the shop: phase 11)
		_loud_time = minf(_loud_time + delta, 1.0)
	else:
		_loud_time = maxf(0.0, _loud_time - delta * 2.0)
	var now_loud := _loud_time > 0.25
	if now_loud and not is_loud:
		loud_started.emit()
	is_loud = now_loud

func set_threshold(db: float) -> void:
	threshold_db = clampf(db, -60.0, -5.0)
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("mic", "threshold_db", threshold_db)
	cfg.save(SETTINGS_PATH)

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		threshold_db = cfg.get_value("mic", "threshold_db", threshold_db)
