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
# PROXIMITY: the current scene sets "placer" (numbers: scripts/proximity.gd). Voice has nothing to do with the guards: they only react to Mic.loud_started,
# which only the Runner's game listens to (see building.gd).

const Codec := preload("res://autoload/voice_codec.gd")
const Prox := preload("res://scripts/proximity.gd")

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
# func(peer_id) -> Vector3 (he is there: 3D sound), float (plain sound this loud, 0 = not heard) or null (plain, normal)
var placer := Callable()
var _voices := {}    # peer_id -> {"flat": line, "space": line}; line = {"player", "pb", "cap"}
var _heard := {}     # peer_id -> {"t": msec of the last packet, "lvl": how loud (0..1)}: who is talking (the video call shows it)

var _btn: Button

func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_gone)
	_load_settings()
	_build_test_button()

func _process(_delta: float) -> void:
	if not _mic_hooked:
		_try_hook_mic()
	for id in _voices:
		_place(id)

func _where(peer_id: int) -> Variant:
	return placer.call(peer_id) if placer.is_valid() else null

# volume and position of one speaker's two outputs; only the one in use ever gets sound pushed into it
func _place(peer_id: int) -> void:
	var at = _where(peer_id)
	var v: Dictionary = _voices[peer_id]
	var flat: AudioStreamPlayer = v["flat"]["player"]
	var space: AudioStreamPlayer3D = v["space"]["player"]
	var base := _peer_db(peer_id)
	if at is Vector3:
		space.global_position = at
		space.volume_db = base
		flat.volume_db = -80.0
	else:
		var gain: float = at if at is float else 1.0
		flat.volume_db = -80.0 if gain <= 0.001 else base + linear_to_db(gain)
		space.volume_db = -80.0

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
	_place(peer_id)
	var v: Dictionary = _voices[peer_id]["space" if _where(peer_id) is Vector3 else "flat"]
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
	var space := AudioStreamPlayer3D.new()
	space.unit_size = Prox.UNIT_SIZE
	space.max_distance = Prox.MAX_DISTANCE
	space.panning_strength = Prox.PANNING
	space.max_db = 6.0
	space.attenuation_filter_cutoff_hz = 20500.0   # no muffling with distance
	_voices[peer_id] = {"flat": _make_line(AudioStreamPlayer.new()), "space": _make_line(space)}

func _make_line(p: Node) -> Dictionary:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = AudioServer.get_mix_rate()
	gen.buffer_length = GEN_BUFFER_SEC
	p.set("stream", gen)
	add_child(p)
	p.call("play")
	var pb: AudioStreamGeneratorPlayback = p.call("get_stream_playback")
	return {"player": p, "pb": pb, "cap": pb.get_frames_available()}

func _on_peer_gone(peer_id: int) -> void:
	if _voices.has(peer_id):
		for line in _voices[peer_id].values():
			(line["player"] as Node).queue_free()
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

# ---------- TEMP mute test button (only when SHOW_TEST_BUTTON is true) ----------
func _build_test_button() -> void:
	if not SHOW_TEST_BUTTON:
		return
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_btn = Button.new()
	_btn.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_btn.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_btn.offset_top = 6.0
	_btn.focus_mode = Control.FOCUS_NONE   # so Space / Enter in the game never "press" it
	_btn.custom_minimum_size = Vector2(250, 32)
	_btn.pressed.connect(func(): set_muted(not muted))
	layer.add_child(_btn)
	_update_button()

func _update_button() -> void:
	if _btn == null:
		return
	_btn.text = "TEST: MIC MUTED (M)" if muted else "TEST: mic on (M) - click to mute"
	_btn.modulate = Color(1.0, 0.45, 0.45) if muted else Color.WHITE

# ---------- audio settings: the screen for them is in the Esc menu (pause_menu.gd), these are the functions it uses ----------
func get_input_devices() -> PackedStringArray:
	return AudioServer.get_input_device_list()

func get_output_devices() -> PackedStringArray:
	return AudioServer.get_output_device_list()

func set_input_device(device: String) -> void:
	AudioServer.input_device = device
	_save_settings()

func set_output_device(device: String) -> void:
	AudioServer.output_device = device
	_save_settings()

# how loud everybody sounds to you (0 - 2)
func set_voice_volume(value: float) -> void:
	voice_volume = clampf(value, 0.0, 2.0)
	_save_settings()

# your own mix for one person (0 - 2); id is his peer id, pname his name (the setting is saved by name)
func set_player_volume(id: int, pname: String, value: float) -> void:
	player_volumes[pname] = value

func save_audio_settings() -> void:
	_save_settings()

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
