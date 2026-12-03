class_name OmbraStatica
extends DarkEntityBase

enum AiState {
	PATROL_DARK,
	INVESTIGATE_NOISE,
	STALK_PLAYER,
	FROZEN_IN_LIGHT,
	RETREAT_COOLDOWN,
}

const EYE_NORMAL := Color("#FF1744")
const EYE_FROZEN := Color("#FF8A80")

@export var patrol_speed: float = 2.6
@export var chase_speed: float = 4.6
@export var attack_range: float = 1.45
@export var hearing_multiplier: float = 1.15

var ai_state: AiState = AiState.PATROL_DARK

var _eye_material: StandardMaterial3D
var _light_exposure_timer: float = 0.0
var _attack_cooldown_timer: float = 0.0
var _investigate_timer: float = 0.0
var _investigate_pos: Vector3 = Vector3.ZERO
var _patrol_target: Vector3 = Vector3.ZERO
var _anim_clock: float = 0.0

@onready var eye_mesh: MeshInstance3D = $VisualRoot/HeadPivot/EyeSlitMesh
@onready var head_pivot: Node3D = $VisualRoot/HeadPivot
@onready var left_arm: Node3D = $VisualRoot/LeftArmPivot
@onready var right_arm: Node3D = $VisualRoot/RightArmPivot
@onready var left_leg: Node3D = $VisualRoot/LeftLegPivot
@onready var right_leg: Node3D = $VisualRoot/RightLegPivot
@onready var drone_audio: AudioStreamPlayer3D = $DroneAudio


func _ready() -> void:
	super._ready()
	_eye_material = _create_eye_material(EYE_NORMAL, 3.2)
	if is_instance_valid(eye_mesh):
		eye_mesh.set_surface_override_material(0, _eye_material)
	if is_instance_valid(drone_audio):
		drone_audio.stream = DiegeticAudioSynth.get_entity_static_drone()
		drone_audio.max_distance = 14.0
		drone_audio.unit_size = 2.2
		drone_audio.volume_db = -14.0
		drone_audio.play()
	_pick_new_dark_patrol()


func _physics_process(delta: float) -> void:
	_anim_clock += delta
	_apply_gravity(delta)

	if _attack_cooldown_timer > 0.0:
		_attack_cooldown_timer = maxf(0.0, _attack_cooldown_timer - delta)

	var in_direct_light: bool = false
	if is_instance_valid(_light_system):
		in_direct_light = _light_system.is_hit_by_direct_light(global_position + Vector3(0.0, 1.15, 0.0), 0.04)

	if in_direct_light:
		ai_state = AiState.FROZEN_IN_LIGHT
		_light_exposure_timer += delta
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		_update_visual_and_audio(true, 0.0)
		if _light_exposure_timer >= 6.5:
			_light_exposure_timer = 0.0
			_relocate_to_dark_cell(18.0)
			ai_state = AiState.PATROL_DARK
			_pick_new_dark_patrol()
		return

	_light_exposure_timer = maxf(0.0, _light_exposure_timer - delta * 2.0)

	if ai_state == AiState.FROZEN_IN_LIGHT:
		ai_state = AiState.PATROL_DARK

	var speed_mult: float = 1.26 if frenzy_mode else 1.0
	var dark_player: PlayerController = _find_nearest_dark_player()

	if _attack_cooldown_timer > 0.0:
		ai_state = AiState.RETREAT_COOLDOWN
		_process_patrol(delta, chase_speed * 0.9 * speed_mult)
	elif is_instance_valid(dark_player):
		ai_state = AiState.STALK_PLAYER
		_process_chase_player(delta, dark_player, chase_speed * speed_mult)
	else:
		_check_noise_cue()
		if _investigate_timer > 0.0:
			ai_state = AiState.INVESTIGATE_NOISE
			_process_investigate(delta, patrol_speed * 1.25 * speed_mult)
		else:
			ai_state = AiState.PATROL_DARK
			_process_patrol(delta, patrol_speed * speed_mult)

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	_update_visual_and_audio(false, horiz_speed)


func _find_nearest_dark_player() -> PlayerController:
	var best: PlayerController = null
	var best_d2: float = 28.0 * 28.0 if frenzy_mode else 18.0 * 18.0
	for pc: PlayerController in _get_active_players():
		if pc.current_state != PlayerController.State.NORMAL:
			continue
		var probe: Vector3 = pc.global_position + Vector3(0.0, 0.95, 0.0)
		var in_dark: bool = true
		if is_instance_valid(_light_system):
			in_dark = _light_system.is_in_zero_darkness(probe, 0.04)
		var d2: float = global_position.distance_squared_to(pc.global_position)
		if (in_dark or frenzy_mode) and d2 < best_d2:
			best_d2 = d2
			best = pc
	return best


func _check_noise_cue() -> void:
	if not is_instance_valid(_noise_bus):
		return
	var evt: Dictionary = _noise_bus.query_strongest_audible_noise(global_position, hearing_multiplier)
	if not evt.is_empty() and float(evt.get("audible_strength", 0.0)) >= 0.08:
		_investigate_pos = evt["origin"] as Vector3
		_investigate_timer = 5.0
		_path_recalc_timer = 0.0


func _process_chase_player(delta: float, target_pc: PlayerController, speed: float) -> void:
	var dist: float = global_position.distance_to(target_pc.global_position)
	if dist <= attack_range and _attack_cooldown_timer <= 0.0:
		var target_probe: Vector3 = target_pc.global_position + Vector3(0.0, 0.95, 0.0)
		var can_hit: bool = not is_instance_valid(_light_system) or _light_system.is_in_zero_darkness(target_probe, 0.045)
		if can_hit:
			target_pc.enter_downed()
			NoiseBus.emit_from(self, global_position, 14.0, 0.95, &"ombra_attack", self)
			_attack_cooldown_timer = 8.0
			_pick_new_dark_patrol()
			return

	_path_recalc_timer -= delta
	if _path_recalc_timer <= 0.0 or _current_path.is_empty():
		_path_recalc_timer = 0.45
		_recompute_path_to(target_pc.global_position, true)

	_follow_current_path(delta, speed, true)


func _process_investigate(delta: float, speed: float) -> void:
	_investigate_timer = maxf(0.0, _investigate_timer - delta)
	_path_recalc_timer -= delta
	if _path_recalc_timer <= 0.0 or _current_path.is_empty():
		_path_recalc_timer = 0.85
		_recompute_path_to(_investigate_pos, true)

	var reached: bool = _follow_current_path(delta, speed, true)
	if reached:
		_investigate_timer = 0.0
		_pick_new_dark_patrol()


func _process_patrol(delta: float, speed: float) -> void:
	_path_recalc_timer -= delta
	if _current_path.is_empty() or _path_recalc_timer <= 0.0:
		_path_recalc_timer = 2.0
		_recompute_path_to(_patrol_target, true)

	var reached: bool = _follow_current_path(delta, speed, true)
	if reached or global_position.distance_to(_patrol_target) < 1.2:
		_pick_new_dark_patrol()


func _pick_new_dark_patrol() -> void:
	if not is_instance_valid(_navigator) or not is_instance_valid(_light_system):
		_patrol_target = global_position
		return
	var cells: Array[Vector3] = _navigator.pick_dark_cells(_light_system, global_position, 6.0, _rng)
	if not cells.is_empty():
		_patrol_target = cells[0]
		_recompute_path_to(_patrol_target, true)


func _update_visual_and_audio(frozen: bool, horiz_speed: float) -> void:
	if is_instance_valid(_eye_material):
		if frozen:
			var jitter: float = 0.4 + 0.6 * absf(sin(_anim_clock * 35.0))
			_eye_material.emission = EYE_FROZEN
			_eye_material.emission_energy_multiplier = 4.2 * jitter
		else:
			_eye_material.emission = EYE_NORMAL
			_eye_material.emission_energy_multiplier = 3.2 if ai_state == AiState.STALK_PLAYER else 2.2

	if is_instance_valid(head_pivot):
		if frozen:
			head_pivot.rotation.z = sin(_anim_clock * 48.0) * 0.14
		else:
			head_pivot.rotation.z = sin(_anim_clock * 2.2) * 0.06

	var swing: float = sin(_anim_clock * (2.6 * maxf(horiz_speed, 0.5))) * clampf(horiz_speed * 0.14, 0.0, 0.55)
	if frozen:
		swing = 0.0
	if is_instance_valid(left_arm):
		left_arm.rotation.x = swing
	if is_instance_valid(right_arm):
		right_arm.rotation.x = -swing
	if is_instance_valid(left_leg):
		left_leg.rotation.x = -swing * 0.85
	if is_instance_valid(right_leg):
		right_leg.rotation.x = swing * 0.85

	if is_instance_valid(drone_audio):
		drone_audio.pitch_scale = 1.45 if frozen else (1.15 if ai_state == AiState.STALK_PLAYER else 0.88)
		drone_audio.volume_db = -8.0 if frozen else (-10.0 if ai_state == AiState.STALK_PLAYER else -17.0)
