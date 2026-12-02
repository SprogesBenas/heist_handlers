extends Node
# In-game voice chat. Created by net.gd (it lives at /root/Net/Voice). Steam is NOT used for voice.
#
# SENDING:   mic (from the Mic autoload) -> mono 16 kHz -> ADPCM packets (voice_codec.gd) -> RPC to everyone
#            (the host relays). Silence is not sent.
# RECEIVING: every sender gets their own AudioStreamPlayer. Packets are decoded, converted to the game's
#            output sample rate and pushed into it.
# MUTING:    "muted" just means we stop sending. Later, game events (the mic-cable sabotage) call
#            Voice.set_muted(true).
#
# Everyone hears everyone. Voice has nothing to do with the guards: they only react to Mic.loud_started,
# which only the Runner's game listens to (see building.gd).

const Codec := preload("res://autoload/voice_codec.gd")

const SHOW_TEST_BUTTON := false   # the mute test button + M key. The sabotage events mute the mic now (set to true to test muting by hand).
const SETTINGS_PATH := "user://voice_settings.cfg"
const GAIN := 1.0
const GATE_RMS := 0.002          # quieter than this counts as silence and isn't sent (whispers are louder)
const HANGOVER_PACKETS := 10     # keep sending this many packets (0.4 s) after the last sound
const GEN_BUFFER_SEC := 0.6      # size of each speaker's playback buffer
const MAX_QUEUED_SEC := 0.35     # if more than this is waiting, drop it so the voice doesn't lag behind
const PREFILL_SEC := 0.06        # small cushion when someone starts talking, against network jitter
const MAX_PACKET_BYTES := 2048

var muted := false
var voice_volume := 1.0   # 0.0 - 2.0, how loud the other players sound to you (everybody)
var player_volumes := {}  # player name -> 0.0 - 2.0: your own mix for each person (saved, so a loud friend stays turned down)

var _codec := Codec.new()
var _pending := PackedFloat32Array()
var _prev_packet := PackedByteArray()
var _gate_hang := 0
var _mic_hooked := false
var _voices := {}    # peer_id -> {"player": AudioStreamPlayer, "pb": AudioStreamGeneratorPlayback, "cap": int}
var _heard := {}     # peer_id -> {"t": msec of the last packet, "lvl": how loud (0..1)}: who is talking (the video call shows it)

var _btn: Button
var _ui: Control
var _in_opt: OptionButton
var _out_opt: OptionButton
var _vol_slider: HSlider
var _vol_label: Label
var _players_box: VBoxContainer
var _level_bar: ProgressBar
var _prev_mouse := Input.MOUSE_MODE_VISIBLE

func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_gone)
	_load_settings()
	_build_top_buttons()
	_build_settings_panel()

func _process(_delta: float) -> void:
	if not _mic_hooked:
		_try_hook_mic()
	if _ui.visible:
		var mic := get_node_or_null("/root/Mic")
		var db: float = mic.level_db if mic else -80.0
		_level_bar.value = clampf((db + 60.0) / 60.0, 0.0, 1.0) * 100.0

# how loud somebody is talking right now, 0..1 (0 = silent). For yourself it is your own microphone.
func talk_level(peer_id: int) -> float:
	if peer_id == multiplayer.get_unique_id():
		if muted:
			return 0.0
		var mic := get_node_or_null("/root/Mic")
		var db: float = mic.level_db if mic else -80.0
		return clampf((db + 45.0) / 30.0, 0.0, 1.0)
	var h = _heard.get(peer_id)
	if h == null or Time.get_ticks_msec() - int(h["t"]) > 350:
		return 0.0
	return float(h["lvl"])

func set_muted(value: bool) -> void:
	muted = value
	_update_button()

# ---------- sending ----------
# The Mic autoload may load after us, so we connect to it the first time it's available
func _try_hook_mic() -> void:
	var mic := get_node_or_null("/root/Mic")
	if mic == null:
		return
	_mic_hooked = true
	if not mic.enabled:
		push_warning("Voice: the microphone is off (Project Settings > Audio > Driver > Enable Input).")
		return
	mic.frames_captured.connect(_on_mic_frames)

func _on_mic_frames(frames: PackedVector2Array) -> void:
	if muted or not Net.is_online() or multiplayer.get_peers().is_empty():
		_pending.clear()
		_codec.reset_downsampler()
		_gate_hang = 0
		return
	_pending.append_array(_codec.downsample(frames, AudioServer.get_mix_rate()))
	while _pending.size() >= Codec.PACKET_SAMPLES:
		var chunk := _pending.slice(0, Codec.PACKET_SAMPLES)
		_pending = _pending.slice(Codec.PACKET_SAMPLES)
		_handle_chunk(chunk)

func _handle_chunk(chunk: PackedFloat32Array) -> void:
	var sum := 0.0
	for s in chunk:
		sum += s * s
	var rms := sqrt(sum / float(chunk.size()))
	var packet := _codec.encode(chunk)   # always encode so the codec state stays continuous
	if rms > GATE_RMS:
		if _gate_hang == 0 and not _prev_packet.is_empty():
			_voice_packet.rpc(_prev_packet)   # the packet just before, so the first syllable isn't cut
		_gate_hang = HANGOVER_PACKETS
	if _gate_hang > 0:
		_voice_packet.rpc(packet)
		_gate_hang -= 1
	_prev_packet = packet

@rpc("any_peer", "unreliable")
func _voice_packet(data: PackedByteArray) -> void:
	if data.size() < 4 or data.size() > MAX_PACKET_BYTES:
		return
	_play(multiplayer.get_remote_sender_id(), Codec.decode(data))

# ---------- receiving ----------
func _play(peer_id: int, samples: PackedFloat32Array) -> void:
	if samples.is_empty():
		return
	var sum := 0.0
	for x in samples:
		sum += x * x
	_heard[peer_id] = {"t": Time.get_ticks_msec(), "lvl": clampf(sqrt(sum / samples.size()) * 6.0, 0.0, 1.0)}
	if not _voices.has(peer_id):
		_make_voice(peer_id)
	var v: Dictionary = _voices[peer_id]
	var pb: AudioStreamGeneratorPlayback = v["pb"]
	var out_rate := AudioServer.get_mix_rate()
	var frames := Codec.to_output(samples, out_rate, GAIN)
	var queued: int = int(v["cap"]) - pb.get_frames_available()
	if queued > int(out_rate * MAX_QUEUED_SEC):
		return   # too much is already waiting (burst / clock drift): drop this packet, the speaker catches up
	if queued < 64:   # speaker was empty: add a small cushion first
		var cushion := PackedVector2Array()
		cushion.resize(int(out_rate * PREFILL_SEC))
		if pb.can_push_buffer(cushion.size()):
			pb.push_buffer(cushion)
	if pb.can_push_buffer(frames.size()):
		pb.push_buffer(frames)

func _make_voice(peer_id: int) -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = AudioServer.get_mix_rate()
	gen.buffer_length = GEN_BUFFER_SEC
	var p := AudioStreamPlayer.new()
	p.stream = gen
	p.volume_db = _peer_db(peer_id)
	add_child(p)
	p.play()
	var pb: AudioStreamGeneratorPlayback = p.get_stream_playback()
	_voices[peer_id] = {"player": p, "pb": pb, "cap": pb.get_frames_available()}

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
	if cfg.has_section("player_volumes"):
		for k in cfg.get_section_keys("player_volumes"):
			player_volumes[k] = clampf(float(cfg.get_value("player_volumes", k)), 0.0, 2.0)
	var out_dev := str(cfg.get_value("voice", "output_device", "Default"))
	if out_dev in AudioServer.get_output_device_list():
		AudioServer.output_device = out_dev
	var in_dev := str(cfg.get_value("voice", "input_device", "Default"))
	if in_dev in AudioServer.get_input_device_list():
		AudioServer.input_device = in_dev

func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)   # keep anything else in the file
	cfg.set_value("voice", "volume", voice_volume)
	for k in player_volumes:
		cfg.set_value("player_volumes", k, player_volumes[k])
	cfg.set_value("voice", "output_device", AudioServer.output_device)
	cfg.set_value("voice", "input_device", AudioServer.input_device)
	cfg.save(SETTINGS_PATH)

# how loud one particular player sounds to you: the master volume times your setting for that person
func _peer_db(peer_id: int) -> float:
	var mult := voice_volume * float(player_volumes.get(str(Net.players.get(peer_id, "")), 1.0))
	return -80.0 if mult <= 0.001 else linear_to_db(mult)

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
	audio_btn.text = "Audio settings"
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

	var in_lbl := Label.new()
	in_lbl.text = "Microphone"
	box.add_child(in_lbl)
	_in_opt = OptionButton.new()
	_in_opt.focus_mode = Control.FOCUS_NONE
	_in_opt.item_selected.connect(_on_input_selected)
	box.add_child(_in_opt)
	_level_bar = ProgressBar.new()
	_level_bar.show_percentage = false
	_level_bar.min_value = 0.0
	_level_bar.max_value = 100.0
	_level_bar.custom_minimum_size = Vector2(0, 14)
	box.add_child(_level_bar)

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

	box.add_child(HSeparator.new())
	var each_lbl := Label.new()
	each_lbl.text = "Each player's volume (only changes what YOU hear)"
	box.add_child(each_lbl)
	_players_box = VBoxContainer.new()
	_players_box.add_theme_constant_override("separation", 6)
	box.add_child(_players_box)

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
		_refresh_players()
		_prev_mouse = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_ui.visible = true

# one slider per other player, so a very loud (or very quiet) microphone can be balanced
func _refresh_players() -> void:
	for c in _players_box.get_children():
		c.queue_free()
	var me := multiplayer.get_unique_id()
	var any := false
	for id in Net.players:
		if id == me:
			continue
		any = true
		var pname := str(Net.players[id])
		var role := str(Net.roles.get(id, ""))
		var title := pname if role == "" else "%s (%s)" % [pname, role]
		var lbl := Label.new()
		_players_box.add_child(lbl)
		var sl := HSlider.new()
		sl.focus_mode = Control.FOCUS_NONE
		sl.min_value = 0.0
		sl.max_value = 2.0
		sl.step = 0.05
		sl.value = float(player_volumes.get(pname, 1.0))
		_players_box.add_child(sl)
		lbl.text = "%s: %d%%" % [title, int(round(sl.value * 100.0))]
		sl.value_changed.connect(_on_player_volume.bind(id, pname, title, lbl))
		sl.drag_ended.connect(func(_changed: bool): _save_settings())
	if not any:
		var none := Label.new()
		none.text = "No other players are connected."
		_players_box.add_child(none)

func _on_player_volume(value: float, id: int, pname: String, title: String, lbl: Label) -> void:
	player_volumes[pname] = value
	lbl.text = "%s: %d%%" % [title, int(round(value * 100.0))]
	if _voices.has(id):
		(_voices[id]["player"] as AudioStreamPlayer).volume_db = _peer_db(id)

func _refresh_devices() -> void:
	_fill_options(_in_opt, AudioServer.get_input_device_list(), AudioServer.input_device)
	_fill_options(_out_opt, AudioServer.get_output_device_list(), AudioServer.output_device)

func _fill_options(opt: OptionButton, devices: PackedStringArray, current: String) -> void:
	opt.clear()
	for i in devices.size():
		opt.add_item(devices[i])
		if devices[i] == current:
			opt.select(i)

func _on_input_selected(index: int) -> void:
	AudioServer.input_device = _in_opt.get_item_text(index)
	_save_settings()

func _on_output_selected(index: int) -> void:
	AudioServer.output_device = _out_opt.get_item_text(index)
	_save_settings()

func _on_volume_changed(value: float) -> void:
	voice_volume = value
	_update_volume_label()
	for id in _voices:
		(_voices[id]["player"] as AudioStreamPlayer).volume_db = _peer_db(id)
	_save_settings()

func _update_volume_label() -> void:
	_vol_label.text = "Other players' voice volume: %d%%" % int(round(voice_volume * 100.0))

# ---------- keys ----------
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if SHOW_TEST_BUTTON and key.physical_keycode == KEY_M:
		if not _typing_in_text_field(get_tree().root):   # don't mute while typing a name / code / answer
			set_muted(not muted)

func _typing_in_text_field(n: Node) -> bool:
	if (n is LineEdit or n is TextEdit) and (n as Control).has_focus():
		return true
	for c in n.get_children():
		if _typing_in_text_field(c):
			return true
	return false
