class_name IndustrialSoundscapeManager
extends Node3D

signal blackout_state_changed(is_blackout: bool)

var is_blackout: bool = false

var _players_root: Node = null
var _ventilation_audio: AudioStreamPlayer3D = null
var _initialized: bool = false


func _ready() -> void:
	add_to_group("industrial_soundscape")
	_ensure_audio()


func configure(players_root: Node) -> void:
	_players_root = players_root
	_ensure_audio()
	_sync_power_ambience(true)


func _ensure_audio() -> void:
	if _ventilation_audio == null:
		_ventilation_audio = AudioStreamPlayer3D.new()
		_ventilation_audio.name = "VentilationAudio"
		_ventilation_audio.stream = DiegeticAudioSynth.get_ventilation_air_loop()
		_ventilation_audio.max_distance = 32.0
		_ventilation_audio.unit_size = 5.0
		_ventilation_audio.volume_db = -17.0
		add_child(_ventilation_audio)


func is_ventilation_playing() -> bool:
	return is_instance_valid(_ventilation_audio) and _ventilation_audio.playing


func _process(_delta: float) -> void:
	_follow_local_listener()
	_sync_power_ambience(false)


func _physics_process(_delta: float) -> void:
	_sync_power_ambience(false)


func _follow_local_listener() -> void:
	if not is_instance_valid(_players_root):
		return
	for ch: Node in _players_root.get_children():
		if ch is PlayerController and (ch as PlayerController).is_local_player:
			global_position = (ch as PlayerController).global_position + Vector3(0.0, 2.4, 0.0)
			return


func _sync_power_ambience(force_update: bool) -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	var gens: Array[Node] = get_tree().get_nodes_in_group("power_generators")
	if gens.is_empty():
		return

	var any_closed: bool = false
	for g_node: Node in gens:
		if g_node is PowerGenerator and (g_node as PowerGenerator).breaker_closed:
			any_closed = true
			break

	var next_blackout: bool = not any_closed
	if not _initialized or force_update or next_blackout != is_blackout:
		_initialized = true
		is_blackout = next_blackout
		_ensure_audio()
		if is_blackout:
			# Hard instantaneous silence cut when facility trips to zero darkness
			if _ventilation_audio.playing:
				_ventilation_audio.stop()
		else:
			if not _ventilation_audio.playing:
				_ventilation_audio.play()
		blackout_state_changed.emit(is_blackout)
