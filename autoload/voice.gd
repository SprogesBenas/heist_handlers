extends Node
# In-game voice chat using Steam Voice. Created by net.gd (it lives at /root/Net/Voice).
#
# SENDING: while the lobby/heist is online and the mic is not muted, every frame we ask Steam
#          for compressed mic audio and send it to everybody with an RPC (host relays it).
# RECEIVING: every sender gets their own AudioStreamPlayer; we decompress and push the audio in.
# MUTING: "muted" simply means we stop recording and sending. Later, game events (the mic cable
#          sabotage) will call Voice.set_muted(true).
#
# Everyone hears everyone. Voice has NOTHING to do with the guards: the guards only react to
# Mic.loud_started, which only the Runner's game listens to (see building.gd).

const SHOW_TEST_BUTTON := true   # TEMP: the mute test button + M key. Set to false to remove it.
const SETTINGS_PATH := "user://voice_settings.cfg"
const GAIN := 1.0
const GEN_BUFFER_SEC := 0.5      # size of each speaker's playback buffer
const MAX_QUEUED_SEC := 0.30     # if more than this is waiting, drop it so the voice doesn't lag behind
const MAX_PACKET_BYTES := 8192

var muted := false
var sample_rate := 24000
var recording := false
var voice_volume := 1.0   # 0.0 - 2.0, how loud the other players sound to you

var _steam_ready := false
var _decompress_args := 2
var _voices := {}    # peer_id -> {"player": AudioStreamPlayer, "pb": AudioStreamGeneratorPlayback}
var _btn: Button
var _ui: Control
var _out_opt: OptionButton
var _vol_slider: HSlider
var _vol_label: Label
var _prev_mouse := Input.MOUSE_MODE_VISIBLE

func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_gone)
	_load_settings()
	_build_top_buttons()
	_build_settings_panel()

# Steam is set up on first use, because the SteamManager autoload may load after this node
func _init_steam() -> void:
	_steam_ready = true
	var rate = Steam.callv("getVoiceOptimalSampleRate", [])
	if rate is int and rate > 0:
		sample_rate = clampi(rate, 11025, 48000)
	var n := _arg_count("decompressVoice")
	if n == 3:
		_decompress_args = 3
	print("[Voice] ready. sample rate %d, decompressVoice takes %d args" % [sample_rate, n])

func _arg_count(method: String) -> int:
	for m in ClassDB.class_get_method_list("Steam", true):
		if m["name"] == method:
			return (m["args"] as Array).size()
	return -1

func _process(_delta: float) -> void:
	var online: bool = Net.is_online() and SteamManager.steam_ok
	if online and not _steam_ready:
		_init_steam()
	var want := online and not muted
	if want and not recording:
		Steam.callv("startVoiceRecording", [])
		recording = true
	elif not want and recording:
		Steam.callv("stopVoiceRecording", [])
		recording = false
	if recording:
		_send_mic()

func set_muted(value: bool) -> void:
	muted = value
	_update_button()

# ---------- sending ----------
func _send_mic() -> void:
	var r = Steam.callv("getVoice", [])
	if not (r is Dictionary):
		return
	if r.has("result") and int(r["result"]) != 0:   # 0 = OK, anything else = nothing to send right now
		return
	var buf: PackedByteArray = r.get("buffer", PackedByteArray())
	var written := int(r.get("written", buf.size()))
	if written <= 0 or buf.is_empty():
		return
	if written < buf.size():
		buf = buf.slice(0, written)
	_voice_packet.rpc(buf)

@rpc("any_peer", "unreliable_ordered")
func _voice_packet(data: PackedByteArray) -> void:
	if not SteamManager.steam_ok or data.is_empty() or data.size() > MAX_PACKET_BYTES:
		return
	if not _steam_ready:
		_init_steam()
	var pcm := _decompress(data)
	if pcm.size() < 2:
		return
	_play(multiplayer.get_remote_sender_id(), pcm)

# ---------- receiving ----------
func _decompress(data: PackedByteArray) -> PackedByteArray:
	var args: Array = [data, sample_rate] if _decompress_args == 2 else [data, data.size(), sample_rate]
	var r = Steam.callv("decompressVoice", args)
	if not (r is Dictionary):
		return PackedByteArray()
	if r.has("result") and int(r["result"]) != 0:
		return PackedByteArray()
	var out: PackedByteArray = r.get("uncompressed", PackedByteArray())
	var size := int(r.get("size", out.size()))
	if size > 0 and size < out.size():
		out = out.slice(0, size)
	return out

func _play(peer_id: int, pcm: PackedByteArray) -> void:
	if not _voices.has(peer_id):
		_make_voice(peer_id)
	var pb: AudioStreamGeneratorPlayback = _voices[peer_id]["pb"]
	var n := pcm.size() >> 1   # 16-bit mono samples
	var frames := PackedVector2Array()
	frames.resize(n)
	for i in n:
		var s := pcm.decode_s16(i * 2) / 32768.0 * GAIN
		frames[i] = Vector2(s, s)
	var capacity := int(sample_rate * GEN_BUFFER_SEC)
	var queued := capacity - pb.get_frames_available()
	if queued > int(sample_rate * MAX_QUEUED_SEC):
		pb.clear_buffer()
	if pb.can_push_buffer(n):
		pb.push_buffer(frames)

func _make_voice(peer_id: int) -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = sample_rate
	gen.buffer_length = GEN_BUFFER_SEC
	var p := AudioStreamPlayer.new()
	p.stream = gen
	p.volume_db = _volume_db()
	add_child(p)
	p.play()
	_voices[peer_id] = {"player": p, "pb": p.get_stream_playback()}

func _on_peer_gone(peer_id: int) -> void:
	if _voices.has(peer_id):
		(_voices[peer_id]["player"] as Node).queue_free()
		_voices.erase(peer_id)

# ---------- settings (saved to disk) ----------
func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	voice_volume = clampf(float(cfg.get_value("voice", "volume", 1.0)), 0.0, 2.0)
	var dev := str(cfg.get_value("voice", "output_device", "Default"))
	if dev in AudioServer.get_output_device_list():
		AudioServer.output_device = dev

func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)   # keep anything else in the file
	cfg.set_value("voice", "volume", voice_volume)
	cfg.set_value("voice", "output_device", AudioServer.output_device)
	cfg.save(SETTINGS_PATH)

func _volume_db() -> float:
	return -80.0 if voice_volume <= 0.001 else linear_to_db(voice_volume)

# ---------- top buttons: TEMP mute test + audio settings ----------
func _build_top_buttons() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_CENTER_TOP)
	row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	row.offset_top = 6.0
	layer.add_child(row)
	if SHOW_TEST_BUTTON:
		_btn = Button.new()
		_btn.focus_mode = Control.FOCUS_NONE   # so Space / Enter in the game never "press" it
		_btn.custom_minimum_size = Vector2(250, 32)
		_btn.pressed.connect(func(): set_muted(not muted))
		row.add_child(_btn)
		_update_button()
	var audio_btn := Button.new()
	audio_btn.text = "Audio settings (F10)"
	audio_btn.focus_mode = Control.FOCUS_NONE
	audio_btn.custom_minimum_size = Vector2(170, 32)
	audio_btn.pressed.connect(_toggle_panel)
	row.add_child(audio_btn)

func _update_button() -> void:
	if _btn == null:
		return
	_btn.text = "TEST: MIC MUTED (M)" if muted else "TEST: mic on (M) - click to mute"
	_btn.modulate = Color(1.0, 0.45, 0.45) if muted else Color.WHITE

# ---------- audio settings panel ----------
func _build_settings_panel() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 101
	add_child(layer)
	_ui = Control.new()
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.visible = false
	layer.add_child(_ui)

	var dim := ColorRect.new()   # swallows clicks so the game behind doesn't react
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.55)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_ui.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 0)
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 18)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)

	var title := Label.new()
	title.text = "Audio settings"
	title.add_theme_font_size_override("font_size", 22)
	box.add_child(title)

	var out_lbl := Label.new()
	out_lbl.text = "Output device (speakers / headphones)"
	box.add_child(out_lbl)
	_out_opt = OptionButton.new()
	_out_opt.focus_mode = Control.FOCUS_NONE
	_out_opt.item_selected.connect(_on_output_selected)
	box.add_child(_out_opt)

	_vol_label = Label.new()
	box.add_child(_vol_label)
	_vol_slider = HSlider.new()
	_vol_slider.focus_mode = Control.FOCUS_NONE
	_vol_slider.min_value = 0.0
	_vol_slider.max_value = 2.0
	_vol_slider.step = 0.05
	_vol_slider.value = voice_volume
	_vol_slider.value_changed.connect(_on_volume_changed)
	box.add_child(_vol_slider)
	_update_volume_label()

	var close := Button.new()
	close.text = "Close"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(_toggle_panel)
	box.add_child(close)

func _toggle_panel() -> void:
	if _ui.visible:
		_ui.visible = false
		Input.mouse_mode = _prev_mouse
	else:
		_refresh_devices()
		_prev_mouse = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_ui.visible = true

func _refresh_devices() -> void:
	_out_opt.clear()
	var current := AudioServer.output_device
	var devices := AudioServer.get_output_device_list()
	for i in devices.size():
		_out_opt.add_item(devices[i])
		if devices[i] == current:
			_out_opt.select(i)

func _on_output_selected(index: int) -> void:
	AudioServer.output_device = _out_opt.get_item_text(index)
	_save_settings()

func _on_volume_changed(value: float) -> void:
	voice_volume = value
	_update_volume_label()
	for id in _voices:
		(_voices[id]["player"] as AudioStreamPlayer).volume_db = _volume_db()
	_save_settings()

func _update_volume_label() -> void:
	_vol_label.text = "Other players' voice volume: %d%%" % int(round(voice_volume * 100.0))

# ---------- keys ----------
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.physical_keycode == KEY_F10:
		_toggle_panel()
	elif SHOW_TEST_BUTTON and key.physical_keycode == KEY_M:
		if not _typing_in_text_field(get_tree().root):   # don't mute while typing a name / code / answer
			set_muted(not muted)

func _typing_in_text_field(n: Node) -> bool:
	if (n is LineEdit or n is TextEdit) and (n as Control).has_focus():
		return true
	for c in n.get_children():
		if _typing_in_text_field(c):
			return true
	return false
