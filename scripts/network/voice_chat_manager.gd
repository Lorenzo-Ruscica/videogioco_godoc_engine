class_name VoiceChatManager
extends Node

const VOICE_RATE: int = 16000
const CHUNK_SAMPLES: int = 640
const CHUNK_BYTES: int = CHUNK_SAMPLES * 2
const GATE_THRESHOLD: float = 0.012
const HOLD_OPEN_SEC: float = 0.24
const MAX_VAULT_CLIPS: int = 8
const MIN_CLIP_BYTES: int = 19200 # ~0.6s @ 16kHz 16-bit
const MAX_CLIP_BYTES: int = 51200 # ~1.6s @ 16kHz 16-bit
const MIC_BUS_NAME := &"MicCapture"

var mic_enabled: bool = true
var last_remote_packets_received: int = 0

var _capture_effect: AudioEffectCapture = null
var _mic_player: AudioStreamPlayer = null
var _gate_hold_timer: float = 0.0
var _local_voice_level: float = 0.0
var _tx_seq: int = 0
var _tx_pcm_accum := PackedByteArray()
var _local_clip_builder := PackedByteArray()
var _peer_clip_builders: Dictionary = {} # peer_id -> PackedByteArray
var _captured_voice_clips: Array[PackedByteArray] = []
var _peer_bus_indices: Dictionary = {} # peer_id -> int
var _peer_lowpass_effects: Dictionary = {} # peer_id -> AudioEffectLowPassFilter
var _peer_last_radio_tx_ms: Dictionary = {} # peer_id -> int
var _occlusion_timer: float = 0.0
var _noise_emit_timer: float = 0.0
var _warp_rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("voice_chat_manager")
	_warp_rng.randomize()
	_setup_mic_capture()


func _setup_mic_capture() -> void:
	var bus_idx: int = AudioServer.get_bus_index(MIC_BUS_NAME)
	if bus_idx == -1:
		AudioServer.add_bus(AudioServer.bus_count)
		bus_idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus_idx, MIC_BUS_NAME)
		AudioServer.set_bus_mute(bus_idx, true)

	_capture_effect = null
	for i: int in range(AudioServer.get_bus_effect_count(bus_idx)):
		var fx: AudioEffect = AudioServer.get_bus_effect(bus_idx, i)
		if fx is AudioEffectCapture:
			_capture_effect = fx as AudioEffectCapture
			break
	if _capture_effect == null:
		_capture_effect = AudioEffectCapture.new()
		_capture_effect.buffer_length = 0.35
		AudioServer.add_bus_effect(bus_idx, _capture_effect)

	if DisplayServer.get_name() == "headless":
		return
	if not bool(ProjectSettings.get_setting("audio/driver/enable_input", false)):
		return
	var inputs: PackedStringArray = AudioServer.get_input_device_list()
	if inputs.is_empty():
		return

	_mic_player = AudioStreamPlayer.new()
	_mic_player.name = "MicInputPlayer"
	_mic_player.bus = MIC_BUS_NAME
	_mic_player.stream = AudioStreamMicrophone.new()
	add_child(_mic_player)
	_mic_player.play()


func _process(delta: float) -> void:
	_gate_hold_timer = maxf(0.0, _gate_hold_timer - delta)
	_noise_emit_timer = maxf(0.0, _noise_emit_timer - delta)
	_local_voice_level = lerpf(_local_voice_level, 0.0, clampf(10.0 * delta, 0.0, 1.0))

	if is_instance_valid(_capture_effect) and mic_enabled:
		var avail: int = _capture_effect.get_frames_available()
		if avail > 0:
			var raw_frames: PackedVector2Array = _capture_effect.get_buffer(avail)
			var resampled: PackedFloat32Array = _resample_to_16k_mono(raw_frames, AudioServer.get_mix_rate())
			var local_pc: PlayerController = _get_local_player()
			var radio_tx: bool = is_instance_valid(local_pc) and local_pc.is_local_transmitting_radio()
			_ingest_outgoing_16k_samples(resampled, radio_tx)
	else:
		var local_pc: PlayerController = _get_local_player()
		if is_instance_valid(local_pc) and _gate_hold_timer <= 0.0:
			local_pc.voice_level = lerpf(local_pc.voice_level, _local_voice_level, clampf(12.0 * delta, 0.0, 1.0))

	_occlusion_timer += delta
	if _occlusion_timer >= 0.10:
		_occlusion_timer = 0.0
		_update_spatial_occlusion()


func inject_synthetic_voice_frames(samples_16k: PackedFloat32Array, force_radio_tx: bool = false) -> void:
	if samples_16k.is_empty():
		return
	var local_pc: PlayerController = _get_local_player()
	var radio_tx: bool = force_radio_tx or (is_instance_valid(local_pc) and local_pc.is_local_transmitting_radio())
	_ingest_outgoing_16k_samples(samples_16k, radio_tx)


func _ingest_outgoing_16k_samples(samples_16k: PackedFloat32Array, radio_tx: bool) -> void:
	if samples_16k.is_empty():
		return
	var sum_sq: float = 0.0
	for s: float in samples_16k:
		sum_sq += s * s
	var rms: float = sqrt(sum_sq / float(samples_16k.size()))
	var norm_level: float = clampf(rms * 5.0, 0.0, 1.0)
	_local_voice_level = maxf(_local_voice_level, norm_level)

	var local_pc: PlayerController = _get_local_player()
	if is_instance_valid(local_pc):
		if local_pc.current_state != PlayerController.State.NORMAL:
			_flush_local_clip_to_vault()
			_tx_pcm_accum.clear()
			local_pc.voice_level = 0.0
			return
		local_pc.voice_level = _local_voice_level

	if rms >= GATE_THRESHOLD:
		_gate_hold_timer = HOLD_OPEN_SEC

	if _gate_hold_timer <= 0.0:
		_flush_local_clip_to_vault()
		_tx_pcm_accum.clear()
		return

	if is_instance_valid(local_pc) and rms > 0.03 and _noise_emit_timer <= 0.0:
		_noise_emit_timer = 0.38
		var voice_radius: float = 4.5 + norm_level * 8.0
		var loudness: float = clampf(0.18 + norm_level * 0.48, 0.15, 0.68)
		NoiseBus.emit_from(local_pc, local_pc.global_position, voice_radius, loudness, &"player_voice", local_pc)

	var pcm := PackedByteArray()
	pcm.resize(samples_16k.size() * 2)
	for i: int in range(samples_16k.size()):
		var cl: float = clampf(samples_16k[i], -0.98, 0.98)
		pcm.encode_s16(i * 2, int(cl * 32767.0))

	_local_clip_builder.append_array(pcm)
	if _local_clip_builder.size() >= MAX_CLIP_BYTES:
		_flush_local_clip_to_vault()

	_tx_pcm_accum.append_array(pcm)
	while _tx_pcm_accum.size() >= CHUNK_BYTES:
		var chunk: PackedByteArray = _tx_pcm_accum.slice(0, CHUNK_BYTES)
		_tx_pcm_accum = _tx_pcm_accum.slice(CHUNK_BYTES)
		_tx_seq += 1
		if multiplayer.has_multiplayer_peer() and not multiplayer.get_peers().is_empty():
			_rpc_voice_packet.rpc(_tx_seq, chunk, radio_tx)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_voice_packet(_seq: int, pcm16: PackedByteArray, radio_tx: bool) -> void:
	if pcm16.is_empty() or (pcm16.size() % 2) != 0:
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 0:
		return
	last_remote_packets_received += 1

	var speaker: PlayerController = _find_player_by_peer_id(sender_id)
	if not is_instance_valid(speaker):
		return
	if speaker.current_state != PlayerController.State.NORMAL:
		return

	_append_peer_clip_bytes(sender_id, pcm16)

	var sample_count: int = pcm16.size() / 2
	var samples := PackedFloat32Array()
	samples.resize(sample_count)
	for i: int in range(sample_count):
		samples[i] = float(pcm16.decode_s16(i * 2)) / 32767.0

	_push_proximity_audio(sender_id, speaker, samples)
	if radio_tx:
		_peer_last_radio_tx_ms[sender_id] = Time.get_ticks_msec()
		_push_walkie_audio(speaker, samples)


func handle_peer_state_changed(speaker: PlayerController, new_state: PlayerController.State, old_state: PlayerController.State) -> void:
	if not is_instance_valid(speaker):
		return
	if old_state == PlayerController.State.NORMAL and new_state != PlayerController.State.NORMAL:
		var last_tx: int = int(_peer_last_radio_tx_ms.get(speaker.peer_id, 0))
		var was_active: bool = speaker.net_radio_transmitting or (Time.get_ticks_msec() - last_tx <= 450)
		if was_active:
			_cutoff_all_walkie_receivers()


func _cutoff_all_walkie_receivers() -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	for node: Node in get_tree().get_nodes_in_group("walkie_talkies"):
		if node is WalkieTalkie:
			var walkie := node as WalkieTalkie
			var radio_pl: Node = walkie.get_node_or_null("RadioVoicePlayer")
			if radio_pl is AudioStreamPlayer3D:
				var p3d := radio_pl as AudioStreamPlayer3D
				if p3d.playing:
					p3d.stop()
					p3d.play()
			walkie.trigger_remote_cutoff_squelch()


func _push_proximity_audio(peer_id: int, speaker: PlayerController, samples: PackedFloat32Array) -> void:
	var bus_name: StringName = _ensure_peer_proximity_bus(peer_id)
	var prox_player: AudioStreamPlayer3D = speaker.get_node_or_null("ProximityVoicePlayer") as AudioStreamPlayer3D
	if prox_player == null:
		prox_player = AudioStreamPlayer3D.new()
		prox_player.name = "ProximityVoicePlayer"
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = float(VOICE_RATE)
		gen.buffer_length = 0.25
		prox_player.stream = gen
		prox_player.bus = bus_name
		prox_player.max_distance = 18.0
		prox_player.unit_size = 2.6
		prox_player.volume_db = 0.0
		var parent_node: Node = speaker.head if is_instance_valid(speaker.head) else speaker
		parent_node.add_child(prox_player)
		prox_player.play()
	elif not prox_player.playing:
		prox_player.play()

	var pb: AudioStreamPlayback = prox_player.get_stream_playback()
	if pb is AudioStreamGeneratorPlayback:
		var gen_pb := pb as AudioStreamGeneratorPlayback
		var to_push: int = mini(samples.size(), gen_pb.get_frames_available())
		var stereo := PackedVector2Array()
		stereo.resize(to_push)
		for i: int in range(to_push):
			var s: float = samples[i]
			stereo[i] = Vector2(s, s)
		if to_push > 0:
			gen_pb.push_buffer(stereo)


func _push_walkie_audio(speaker: PlayerController, samples: PackedFloat32Array) -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	for node: Node in get_tree().get_nodes_in_group("walkie_talkies"):
		if not (node is WalkieTalkie):
			continue
		var walkie := node as WalkieTalkie
		if not walkie.radio_enabled:
			continue
		if walkie.holder == speaker:
			continue

		var radio_pl: AudioStreamPlayer3D = walkie.get_node_or_null("RadioVoicePlayer") as AudioStreamPlayer3D
		if radio_pl == null:
			radio_pl = AudioStreamPlayer3D.new()
			radio_pl.name = "RadioVoicePlayer"
			var gen := AudioStreamGenerator.new()
			gen.mix_rate = float(VOICE_RATE)
			gen.buffer_length = 0.25
			radio_pl.stream = gen
			radio_pl.max_distance = 9.0
			radio_pl.unit_size = 1.6
			radio_pl.volume_db = -1.5
			walkie.add_child(radio_pl)
			radio_pl.play()
		elif not radio_pl.playing:
			radio_pl.play()

		var pb: AudioStreamPlayback = radio_pl.get_stream_playback()
		if pb is AudioStreamGeneratorPlayback:
			var gen_pb := pb as AudioStreamGeneratorPlayback
			var to_push: int = mini(samples.size(), gen_pb.get_frames_available())
			if to_push <= 0:
				continue
			var inter: float = clampf(walkie.interference_level, 0.0, 1.0)
			var stereo := PackedVector2Array()
			stereo.resize(to_push)
			var hp_prev: float = 0.0
			var lp_prev: float = 0.0
			for i: int in range(to_push):
				var x: float = samples[i]
				# Band-limited crisp radio voice + static grit proportional to generator interference
				lp_prev = lerpf(lp_prev, x, 0.45)
				var bp: float = lp_prev - hp_prev
				hp_prev = lerpf(hp_prev, lp_prev, 0.14)
				var static_noise: float = _warp_rng.randf_range(-0.18, 0.18) * (0.12 + inter * 0.88)
				var out_s: float = clampf(bp * 1.45 + static_noise, -0.95, 0.95)
				stereo[i] = Vector2(out_s, out_s)
			gen_pb.push_buffer(stereo)


func _ensure_peer_proximity_bus(peer_id: int) -> StringName:
	if _peer_bus_indices.has(peer_id):
		var cached_idx: int = int(_peer_bus_indices[peer_id])
		if cached_idx >= 0 and cached_idx < AudioServer.bus_count:
			return AudioServer.get_bus_name(cached_idx)

	var bus_name := StringName("VoiceProx_%d" % peer_id)
	var bus_idx: int = AudioServer.get_bus_index(bus_name)
	if bus_idx == -1:
		AudioServer.add_bus(AudioServer.bus_count)
		bus_idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus_idx, bus_name)
		var lpf := AudioEffectLowPassFilter.new()
		lpf.cutoff_hz = 16000.0
		lpf.resonance = 0.5
		AudioServer.add_bus_effect(bus_idx, lpf)
		_peer_lowpass_effects[peer_id] = lpf
	_peer_bus_indices[peer_id] = bus_idx
	return bus_name


func _update_spatial_occlusion() -> void:
	var local_pc: PlayerController = _get_local_player()
	if not is_instance_valid(local_pc) or not is_inside_tree():
		return
	var world_3d: World3D = local_pc.get_world_3d()
	if world_3d == null:
		return
	var space_state: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	var listener_pos: Vector3 = local_pc.get_head_world_position()

	for peer_var: Variant in _peer_bus_indices.keys():
		var p_id: int = int(peer_var)
		var speaker: PlayerController = _find_player_by_peer_id(p_id)
		if not is_instance_valid(speaker):
			continue
		var speaker_pos: Vector3 = speaker.get_head_world_position()
		var occluded: bool = false
		if listener_pos.distance_squared_to(speaker_pos) > 0.25:
			var query := PhysicsRayQueryParameters3D.create(listener_pos, speaker_pos, 1)
			var hit: Dictionary = space_state.intersect_ray(query)
			occluded = not hit.is_empty()

		var bus_idx: int = int(_peer_bus_indices[p_id])
		if bus_idx >= 0 and bus_idx < AudioServer.bus_count:
			AudioServer.set_bus_volume_db(bus_idx, -8.5 if occluded else 0.0)
		var lpf: AudioEffectLowPassFilter = _peer_lowpass_effects.get(p_id, null) as AudioEffectLowPassFilter
		if is_instance_valid(lpf):
			lpf.cutoff_hz = 850.0 if occluded else 16000.0


func _flush_local_clip_to_vault() -> void:
	if _local_clip_builder.size() >= MIN_CLIP_BYTES:
		_push_clip_to_vault(_local_clip_builder.duplicate())
	_local_clip_builder.clear()


func _append_peer_clip_bytes(peer_id: int, pcm16: PackedByteArray) -> void:
	var buf: PackedByteArray = _peer_clip_builders.get(peer_id, PackedByteArray()) as PackedByteArray
	buf.append_array(pcm16)
	if buf.size() >= MAX_CLIP_BYTES:
		_push_clip_to_vault(buf.slice(0, MAX_CLIP_BYTES))
		buf.clear()
	_peer_clip_builders[peer_id] = buf


func _push_clip_to_vault(raw_pcm16: PackedByteArray) -> void:
	if raw_pcm16.size() < MIN_CLIP_BYTES:
		return
	_captured_voice_clips.append(raw_pcm16)
	while _captured_voice_clips.size() > MAX_VAULT_CLIPS:
		_captured_voice_clips.remove_at(0)


func has_captured_voice_clips() -> bool:
	return not _captured_voice_clips.is_empty()


func get_captured_clip_count() -> int:
	return _captured_voice_clips.size()


func get_random_raw_clip(rng: RandomNumberGenerator = null) -> PackedByteArray:
	if _captured_voice_clips.is_empty():
		return PackedByteArray()
	var idx: int = rng.randi_range(0, _captured_voice_clips.size() - 1) if rng != null else _warp_rng.randi_range(0, _captured_voice_clips.size() - 1)
	return _captured_voice_clips[idx]


func build_warped_parasite_wav(raw_pcm16: PackedByteArray, seed_val: int = 1337) -> AudioStreamWAV:
	if raw_pcm16.size() < 64 or (raw_pcm16.size() % 2) != 0:
		return DiegeticAudioSynth.get_parasite_mimic_clip()

	var in_count: int = raw_pcm16.size() / 2
	var out_count: int = clampi(int(float(in_count) * 1.07), in_count, 28000)
	var out_data := PackedByteArray()
	out_data.resize(out_count * 2)

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var lp: float = 0.0
	for i: int in range(out_count):
		var frac: float = float(i) / float(maxi(out_count - 1, 1))
		var t: float = float(i) / float(VOICE_RATE)
		# Slight uncanny pitch wobble & formant stutter
		var wobble: float = sin(t * 9.5) * 0.045
		var src_pos: float = clampf(frac * float(in_count - 2) * (0.94 + wobble), 0.0, float(in_count - 2))
		var i0: int = int(floor(src_pos))
		var mu: float = src_pos - float(i0)
		var s0: float = float(raw_pcm16.decode_s16(i0 * 2)) / 32767.0
		var s1: float = float(raw_pcm16.decode_s16((i0 + 1) * 2)) / 32767.0
		var voice_s: float = lerpf(s0, s1, mu)
		lp = lerpf(lp, voice_s, 0.36)
		var ring_mod: float = 0.82 + 0.18 * sin(TAU * 48.0 * t)
		var env: float = sin(PI * clampf(frac, 0.0, 1.0))
		var static_grit: float = rng.randf_range(-0.14, 0.14) if rng.randf() < 0.25 else 0.0
		var sample: float = clampf((lp * 1.25 * ring_mod + static_grit) * clampf(env * 2.2, 0.15, 1.0), -0.94, 0.94)
		out_data.encode_s16(i * 2, int(sample * 32767.0))

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = VOICE_RATE
	wav.stereo = false
	wav.data = out_data
	return wav


func _resample_to_16k_mono(frames: PackedVector2Array, src_rate: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if frames.is_empty():
		return out
	var safe_src: float = maxf(src_rate, 8000.0)
	var ratio: float = float(VOICE_RATE) / safe_src
	var out_count: int = maxi(1, int(floor(float(frames.size()) * ratio)))
	out.resize(out_count)
	for i: int in range(out_count):
		var src_f: float = clampf(float(i) / ratio, 0.0, float(frames.size() - 1))
		var idx: int = int(floor(src_f))
		var f_uv: Vector2 = frames[idx]
		out[i] = clampf((f_uv.x + f_uv.y) * 0.5, -1.0, 1.0)
	return out


func _find_players_root() -> Node:
	if is_inside_tree() and get_tree() != null and get_tree().current_scene != null:
		var pr: Node = get_tree().current_scene.get_node_or_null("Players")
		if pr != null:
			return pr
	if get_parent() != null:
		return get_parent().get_node_or_null("Players")
	return null


func _get_local_player() -> PlayerController:
	var players_root: Node = _find_players_root()
	if players_root == null:
		return null
	for child: Node in players_root.get_children():
		if child is PlayerController and (child as PlayerController).is_local_player:
			return child as PlayerController
	return null


func _find_player_by_peer_id(p_id: int) -> PlayerController:
	var players_root: Node = _find_players_root()
	if players_root == null:
		return null
	for child: Node in players_root.get_children():
		if child is PlayerController and (child as PlayerController).peer_id == p_id:
			return child as PlayerController
	return null
