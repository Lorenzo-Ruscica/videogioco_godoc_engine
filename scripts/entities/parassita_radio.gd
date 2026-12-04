class_name ParassitaRadio
extends DarkEntityBase

enum AiState {
	STALK_DARK,
	LURE_BROADCAST,
	RETREAT,
}

const EYE_COLOR := Color("#AEEA00")

@export var patrol_speed: float = 2.7
@export var retreat_speed: float = 4.9
@export var lure_interval_sec: float = 11.0
@export var hearing_multiplier: float = 1.4

var ai_state: AiState = AiState.STALK_DARK
var used_real_voice_mimic: bool = false

var _lure_cooldown: float = 6.5
var _lure_active_timer: float = 0.0
var _patrol_target: Vector3 = Vector3.ZERO
var _anim_clock: float = 0.0

@onready var antenna_pivot: Node3D = $VisualRoot/AntennaPivot
@onready var mimic_audio: AudioStreamPlayer3D = $MimicAudio


func _ready() -> void:
	super._ready()
	_setup_entity_visuals(
		Color("#151C16"),
		Color("#212B22"),
		EYE_COLOR,
		2.8,
		PackedStringArray(["eye"])
	)
	if is_instance_valid(mimic_audio):
		mimic_audio.stream = DiegeticAudioSynth.get_parasite_mimic_clip()
		mimic_audio.max_distance = 18.0
		mimic_audio.unit_size = 2.5
		mimic_audio.volume_db = -6.0
	_play_loop_anim("Idle", 1.0)
	_pick_ambush_dark_cell()


func _physics_process(delta: float) -> void:
	_anim_clock += delta
	if _is_network_client():
		_process_network_proxy(delta)
		if _lure_active_timer > 0.0:
			_lure_active_timer = maxf(0.0, _lure_active_timer - delta)
		_update_visuals(Vector2(_remote_velocity.x, _remote_velocity.z).length())
		return
	_tick_action_lock(delta)
	_apply_gravity(delta)
	_lure_cooldown = maxf(0.0, _lure_cooldown - delta)

	var lit_now: bool = is_instance_valid(_light_system) and _light_system.is_hit_by_direct_light(global_position + Vector3(0.0, 1.0, 0.0), 0.09)
	var close_player: PlayerController = _find_nearest_player(3.8)

	if lit_now or is_instance_valid(close_player):
		ai_state = AiState.RETREAT
		_lure_active_timer = 0.0
		var threat_pos: Vector3 = close_player.global_position if is_instance_valid(close_player) else global_position
		_process_retreat(delta, threat_pos)
		_update_visuals(Vector2(velocity.x, velocity.z).length())
		return

	# Charge lure faster when hearing radio TX or loud sounds
	if is_instance_valid(_noise_bus):
		var evt: Dictionary = _noise_bus.query_strongest_audible_noise(global_position, hearing_multiplier)
		if not evt.is_empty():
			var tag_name: StringName = evt.get("tag", &"") as StringName
			if tag_name == &"radio_tx" or tag_name == &"dynamo_crank":
				_lure_cooldown = maxf(0.0, _lure_cooldown - delta * 2.5)

	if _lure_active_timer > 0.0:
		ai_state = AiState.LURE_BROADCAST
		_lure_active_timer = maxf(0.0, _lure_active_timer - delta)
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		_update_visuals(0.0)
		return

	if _lure_cooldown <= 0.0:
		_trigger_lure_broadcast()
		_update_visuals(0.0)
		return

	ai_state = AiState.STALK_DARK
	var mult: float = 1.25 if frenzy_mode else 1.0
	_path_recalc_timer -= delta
	if _current_path.is_empty() or _path_recalc_timer <= 0.0:
		_path_recalc_timer = 2.2
		_recompute_path_to(_patrol_target, true)
	var reached: bool = _follow_current_path(delta, patrol_speed * mult, true)
	if reached or global_position.distance_to(_patrol_target) < 1.2:
		_pick_ambush_dark_cell()
	_update_visuals(Vector2(velocity.x, velocity.z).length())


func _trigger_lure_broadcast() -> void:
	ai_state = AiState.LURE_BROADCAST
	_lure_active_timer = 1.6
	_lure_cooldown = lure_interval_sec * (0.6 if frenzy_mode else 1.0)

	var raw_clip := PackedByteArray()
	var seed_val: int = _rng.randi_range(100, 99999)
	var vcm: VoiceChatManager = _get_voice_chat_manager()
	if is_instance_valid(vcm) and vcm.has_captured_voice_clips():
		raw_clip = vcm.get_random_raw_clip(_rng)

	play_lure_broadcast(raw_clip, seed_val)

	if is_inside_tree() and get_tree() != null:
		var nm: Node = get_tree().get_first_node_in_group("network_manager")
		if nm != null and nm.has_method("broadcast_parasite_lure"):
			nm.call("broadcast_parasite_lure", self, raw_clip, seed_val)

	NoiseBus.emit_from(self, global_position, 14.0, 0.70, &"parasite_lure", self)


func play_lure_broadcast(raw_pcm16: PackedByteArray, seed_val: int) -> void:
	ai_state = AiState.LURE_BROADCAST
	_lure_active_timer = 1.6
	var lure_stream: AudioStream = DiegeticAudioSynth.get_parasite_mimic_clip()
	used_real_voice_mimic = false

	var vcm: VoiceChatManager = _get_voice_chat_manager()
	if not raw_pcm16.is_empty() and is_instance_valid(vcm):
		lure_stream = vcm.build_warped_parasite_wav(raw_pcm16, seed_val)
		used_real_voice_mimic = true

	if is_instance_valid(mimic_audio):
		mimic_audio.stream = lure_stream
		mimic_audio.play()

	if is_inside_tree() and get_tree() != null:
		for node: Node in get_tree().get_nodes_in_group("walkie_talkies"):
			if node is WalkieTalkie:
				var walkie := node as WalkieTalkie
				if walkie.radio_enabled and walkie.global_position.distance_to(global_position) <= 36.0:
					walkie.trigger_parasite_lure(1.6, lure_stream)


func _get_voice_chat_manager() -> VoiceChatManager:
	if not is_inside_tree() or get_tree() == null:
		return null
	var node: Node = get_tree().get_first_node_in_group("voice_chat_manager")
	return node as VoiceChatManager if node is VoiceChatManager else null


func _find_nearest_player(max_dist: float) -> PlayerController:
	var best: PlayerController = null
	var best_d2: float = max_dist * max_dist
	for pc: PlayerController in _get_active_players():
		var d2: float = global_position.distance_squared_to(pc.global_position)
		if d2 < best_d2:
			best_d2 = d2
			best = pc
	return best


func _process_retreat(delta: float, threat_pos: Vector3) -> void:
	_path_recalc_timer -= delta
	if _path_recalc_timer <= 0.0 or _current_path.is_empty():
		_path_recalc_timer = 0.8
		if is_instance_valid(_navigator) and is_instance_valid(_light_system):
			var cells: Array[Vector3] = _navigator.pick_dark_cells(_light_system, threat_pos, 15.0, _rng)
			if not cells.is_empty():
				_recompute_path_to(cells[0], true)
	_follow_current_path(delta, retreat_speed, true)


func _pick_ambush_dark_cell() -> void:
	if not is_instance_valid(_navigator) or not is_instance_valid(_light_system):
		_patrol_target = global_position
		return
	var ref_pos: Vector3 = global_position
	var players: Array[PlayerController] = _get_active_players()
	if not players.is_empty():
		ref_pos = players[0].global_position
	var cells: Array[Vector3] = _navigator.pick_dark_cells(_light_system, ref_pos, 11.0, _rng)
	if not cells.is_empty():
		_patrol_target = cells[0]
		_recompute_path_to(_patrol_target, true)


func _update_visuals(horiz_speed: float) -> void:
	for eye_mat: StandardMaterial3D in _accent_materials:
		if ai_state == AiState.LURE_BROADCAST:
			eye_mat.emission_energy_multiplier = 3.8 + 1.8 * absf(sin(_anim_clock * 24.0))
		else:
			eye_mat.emission_energy_multiplier = 2.4

	if is_instance_valid(antenna_pivot):
		if ai_state == AiState.LURE_BROADCAST:
			antenna_pivot.rotation.y += 0.14
			antenna_pivot.rotation.z = sin(_anim_clock * 16.0) * 0.18
		else:
			antenna_pivot.rotation.z = sin(_anim_clock * 2.8) * 0.08

	if ai_state == AiState.LURE_BROADCAST:
		_play_loop_anim("Shoot", 1.2)
	elif ai_state == AiState.RETREAT:
		_play_loop_anim("Run", 1.5)
	elif horiz_speed > 0.2:
		_play_loop_anim("Walk", 1.1)
	else:
		_play_loop_anim("Idle", 1.0)
