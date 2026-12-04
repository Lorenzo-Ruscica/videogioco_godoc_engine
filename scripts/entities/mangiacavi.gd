class_name Mangiacavi
extends DarkEntityBase

enum AiState {
	PATROL_DARK,
	SEEK_CABLE,
	GNAW_CABLE,
	FLEE_PLAYER,
}

const MANDIBLE_COLOR := Color("#00E5FF")

@export var patrol_speed: float = 3.1
@export var seek_speed: float = 3.6
@export var flee_speed: float = 5.4
@export var flee_player_distance: float = 8.5
@export var gnaw_duration_sec: float = 1.8

var ai_state: AiState = AiState.PATROL_DARK

var _target_cable: PowerCable = null
var _target_plug: CablePlug = null
var _gnaw_timer: float = 0.0
var _patrol_target: Vector3 = Vector3.ZERO
var _anim_clock: float = 0.0

@onready var gnaw_sparks: GPUParticles3D = $GnawSparks
@onready var gnaw_audio: AudioStreamPlayer3D = $GnawAudio


func _ready() -> void:
	super._ready()
	_setup_entity_visuals(
		Color("#101A24"),
		Color("#1A2A3A"),
		MANDIBLE_COLOR,
		3.0,
		PackedStringArray(["material.001", "eye"])
	)
	if is_instance_valid(gnaw_audio):
		gnaw_audio.stream = DiegeticAudioSynth.get_cable_gnaw_loop()
		gnaw_audio.max_distance = 11.0
		gnaw_audio.unit_size = 2.0
		gnaw_audio.volume_db = -8.0
	_play_loop_anim("Idle", 1.0)
	_pick_dark_patrol()


func _physics_process(delta: float) -> void:
	_anim_clock += delta
	if _is_network_client():
		_process_network_proxy(delta)
		_update_visual_anim(Vector2(_remote_velocity.x, _remote_velocity.z).length())
		return
	_tick_action_lock(delta)
	_apply_gravity(delta)

	var nearest_player: PlayerController = _find_close_player(flee_player_distance)
	var lit_now: bool = is_instance_valid(_light_system) and _light_system.is_hit_by_direct_light(global_position + Vector3(0.0, 0.55, 0.0), 0.14)

	if is_instance_valid(nearest_player) or lit_now:
		ai_state = AiState.FLEE_PLAYER
		_stop_gnawing_fx()
		var threat_pos: Vector3 = nearest_player.global_position if is_instance_valid(nearest_player) else global_position
		_process_flee(delta, threat_pos)
		_update_visual_anim(Vector2(velocity.x, velocity.z).length())
		return

	var mult: float = 1.25 if frenzy_mode else 1.0
	if not _is_target_plug_valid():
		_target_cable = null
		_target_plug = null
		_find_dark_active_plug()

	if _is_target_plug_valid():
		var plug_pos: Vector3 = _target_plug.global_position
		var dist_to_plug: float = Vector2(global_position.x - plug_pos.x, global_position.z - plug_pos.z).length()
		if dist_to_plug <= 1.25:
			ai_state = AiState.GNAW_CABLE
			velocity.x = 0.0
			velocity.z = 0.0
			move_and_slide()
			_process_gnaw(delta)
		else:
			ai_state = AiState.SEEK_CABLE
			_stop_gnawing_fx()
			_path_recalc_timer -= delta
			if _path_recalc_timer <= 0.0 or _current_path.is_empty():
				_path_recalc_timer = 0.85
				_recompute_path_to(plug_pos, true)
			_follow_current_path(delta, seek_speed * mult, false)
	else:
		ai_state = AiState.PATROL_DARK
		_stop_gnawing_fx()
		_process_patrol(delta, patrol_speed * mult)

	_update_visual_anim(Vector2(velocity.x, velocity.z).length())


func _find_close_player(max_dist: float) -> PlayerController:
	var best: PlayerController = null
	var best_d2: float = max_dist * max_dist
	for pc: PlayerController in _get_active_players():
		var d2: float = global_position.distance_squared_to(pc.global_position)
		if d2 < best_d2:
			best_d2 = d2
			best = pc
	return best


func _is_target_plug_valid() -> bool:
	if not is_instance_valid(_target_cable) or not is_instance_valid(_target_plug):
		return false
	if _target_plug.attached_socket == null:
		return false
	if is_instance_valid(_light_system) and _light_system.get_light_exposure(_target_plug.global_position + Vector3(0.0, 0.3, 0.0)) >= 0.35:
		return false
	return true


func _find_dark_active_plug() -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	var best_score: float = 999999.0
	for c_node: Node in get_tree().get_nodes_in_group("power_cables"):
		if not (c_node is PowerCable):
			continue
		var cable := c_node as PowerCable
		for plug: CablePlug in [cable.plug_a, cable.plug_b]:
			if not is_instance_valid(plug) or plug.attached_socket == null:
				continue
			if is_instance_valid(_light_system):
				var exp_val: float = _light_system.get_light_exposure(plug.global_position + Vector3(0.0, 0.3, 0.0))
				if exp_val >= 0.30:
					continue
			var d: float = global_position.distance_to(plug.global_position)
			var prio: float = d * (0.55 if cable.is_energized else 1.0)
			if prio < best_score:
				best_score = prio
				_target_cable = cable
				_target_plug = plug


func _process_gnaw(delta: float) -> void:
	_gnaw_timer += delta
	if is_instance_valid(gnaw_sparks) and not gnaw_sparks.emitting:
		gnaw_sparks.emitting = true
	if is_instance_valid(gnaw_audio) and not gnaw_audio.playing:
		gnaw_audio.play()
	if is_instance_valid(_target_plug):
		var look_dir: Vector3 = _target_plug.global_position - global_position
		look_dir.y = 0.0
		if look_dir.length_squared() > 0.001:
			rotation.y = atan2(-look_dir.x, -look_dir.z)

	if _gnaw_timer >= gnaw_duration_sec:
		_gnaw_timer = 0.0
		_stop_gnawing_fx()
		if is_instance_valid(_target_cable):
			_target_cable.is_damaged = true
		if is_instance_valid(_target_plug) and _target_plug.attached_socket != null:
			var kick := Vector3(_rng.randf_range(-1.5, 1.5), 1.0, _rng.randf_range(-1.5, 1.5))
			NoiseBus.emit_from(self, _target_plug.global_position, 9.5, 0.72, &"cable_gnaw", self)
			_target_plug.detach_from_socket(kick)
		_target_cable = null
		_target_plug = null
		_pick_dark_patrol()


func _stop_gnawing_fx() -> void:
	_gnaw_timer = 0.0
	if is_instance_valid(gnaw_sparks) and gnaw_sparks.emitting:
		gnaw_sparks.emitting = false
	if is_instance_valid(gnaw_audio) and gnaw_audio.playing:
		gnaw_audio.stop()


func _process_flee(delta: float, threat_pos: Vector3) -> void:
	_path_recalc_timer -= delta
	if _path_recalc_timer <= 0.0 or _current_path.is_empty():
		_path_recalc_timer = 0.75
		if is_instance_valid(_navigator) and is_instance_valid(_light_system):
			var darks: Array[Vector3] = _navigator.pick_dark_cells(_light_system, threat_pos, 14.0, _rng)
			if not darks.is_empty():
				_recompute_path_to(darks[0], true)
	_follow_current_path(delta, flee_speed, true)


func _process_patrol(delta: float, speed: float) -> void:
	_path_recalc_timer -= delta
	if _current_path.is_empty() or _path_recalc_timer <= 0.0:
		_path_recalc_timer = 2.0
		_recompute_path_to(_patrol_target, true)
	var reached: bool = _follow_current_path(delta, speed, true)
	if reached or global_position.distance_to(_patrol_target) < 1.2:
		_pick_dark_patrol()


func _pick_dark_patrol() -> void:
	if not is_instance_valid(_navigator) or not is_instance_valid(_light_system):
		_patrol_target = global_position
		return
	var cells: Array[Vector3] = _navigator.pick_dark_cells(_light_system, global_position, 6.0, _rng)
	if not cells.is_empty():
		_patrol_target = cells[0]
		_recompute_path_to(_patrol_target, true)


func _update_visual_anim(horiz_speed: float) -> void:
	for eye_mat: StandardMaterial3D in _accent_materials:
		if ai_state == AiState.GNAW_CABLE:
			eye_mat.emission_energy_multiplier = 3.2 + 2.0 * absf(sin(_anim_clock * 28.0))
		else:
			eye_mat.emission_energy_multiplier = 2.8

	if ai_state == AiState.GNAW_CABLE:
		_play_loop_anim("Attack", 1.5)
	elif ai_state == AiState.FLEE_PLAYER:
		_play_loop_anim("Walk", 2.2)
	elif horiz_speed > 0.2:
		_play_loop_anim("Walk", 1.35)
	else:
		_play_loop_anim("Idle", 1.0)
