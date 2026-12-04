class_name PlayerController
extends CharacterBody3D

enum State {
	NORMAL,
	RAGDOLL_STUN,
	DOWNED,
	ELIMINATED,
}

signal state_changed(new_state: State, old_state: State)
signal item_equipped(item: PickupItem)
signal item_dropped(item: PickupItem)
signal player_eliminated(player: PlayerController)
signal round_restart_requested(requester: PlayerController)
signal solo_defib_triggered(remaining_charges: int)

const CW_TOON_SHADER: Shader = preload("res://assets/shaders/cw_toon_surface.gdshader")
const HEAD_HEIGHT_NORMAL := 1.55
const HEAD_HEIGHT_STUN := 0.55
const HEAD_HEIGHT_DOWNED := 0.45
const GRAVITY_DEFAULT := 9.8
const VISOR_HEALTHY := Color("#00E676")
const VISOR_STUN := Color("#40C4FF")
const VISOR_DOWNED := Color("#FF5252")
const VISOR_OFF := Color("#10141A")
const CREW_COLORS: Array[Color] = [
	Color("#F5B700"),
	Color("#FF6D00"),
	Color("#00B0FF"),
	Color("#FF3D00"),
]

@export var walk_speed: float = 4.2
@export var sprint_speed: float = 6.8
@export var jump_velocity: float = 4.2
@export var mouse_sensitivity: float = 0.0022
@export var revive_window_sec: float = 20.0
@export var max_stamina: float = 100.0
@export var suit_color: Color = Color("#F5B700")
@export var items_drop_container_path: NodePath
@export var visor_quad_path: NodePath

var peer_id: int = 1
var player_slot: int = 0
var is_local_player: bool = true
var voice_level: float = 0.0
var net_radio_transmitting: bool = false
var stamina: float = 100.0
var ui_input_blocked: bool = false
var invert_look_y: bool = false
var solo_defib_charges: int = GameBalance.SOLO_AUTO_DEFIB_CHARGES
var current_state: State = State.NORMAL
var held_item: PickupItem = null

var _stamina_exhausted: bool = false
var _solo_defib_timer: float = -1.0

var _hovered_interactable: Interactable = null
var _hold_target: Interactable = null
var _hold_elapsed: float = 0.0
var _stun_timer: float = 0.0
var _revive_timer: float = 0.0
var _bob_phase: float = 0.0
var _pitch: float = 0.0
var _effect_clock: float = 0.0
var _last_step_cycle: int = 0
var _was_on_floor: bool = true
var _initial_spawn_transform: Transform3D
var _hand_rest_position: Vector3
var _hand_rest_rotation: Vector3
var _visor_material: StandardMaterial3D
var _helmet_material: ShaderMaterial
var _visor_shader_material: ShaderMaterial
var _anim_player: AnimationPlayer = null
var _remote_target_pos: Vector3 = Vector3.ZERO
var _remote_target_yaw: float = 0.0
var _remote_target_pitch: float = 0.0
var _remote_velocity: Vector3 = Vector3.ZERO
var _has_remote_snapshot: bool = false
var _footstep_audio: AudioStreamPlayer3D = null
var _body_audio: AudioStreamPlayer3D = null

@onready var visuals: Node3D = $Visuals
@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var outline_quad: MeshInstance3D = $Head/Camera3D/OutlinePostQuad
@onready var interaction_ray: RayCast3D = $Head/Camera3D/InteractionRay
@onready var hand_socket: Marker3D = $Head/Camera3D/HandSocket
@onready var revive_interactable: Interactable = $ReviveInteractable


func _ready() -> void:
	_initial_spawn_transform = global_transform
	_remote_target_pos = global_position
	_remote_target_yaw = rotation.y
	collision_layer = 2
	collision_mask = 1 | 8 | 16 | 32

	if is_instance_valid(camera):
		camera.set_cull_mask_value(2, false)
	if is_instance_valid(hand_socket):
		_hand_rest_position = hand_socket.position
		_hand_rest_rotation = hand_socket.rotation

	_helmet_material = ShaderMaterial.new()
	_helmet_material.shader = CW_TOON_SHADER
	_helmet_material.set_shader_parameter("albedo_color", suit_color)
	_helmet_material.set_shader_parameter("use_vertex_color", false)
	_helmet_material.set_shader_parameter("use_albedo_tex", false)

	_visor_material = StandardMaterial3D.new()
	_visor_material.albedo_color = VISOR_HEALTHY
	_visor_material.emission_enabled = true
	_visor_material.emission = VISOR_HEALTHY
	_visor_material.emission_energy_multiplier = 2.0

	_setup_spacesuit_visuals()
	_resolve_animation_player()
	_resolve_visor_shader()
	_ensure_player_audio()
	configure_network_role(peer_id, player_slot, is_local_player, suit_color)

	if is_instance_valid(revive_interactable):
		revive_interactable.interaction_enabled = false
		revive_interactable.hold_duration = 3.0
		revive_interactable.hold_completed.connect(_on_revive_hold_completed)


func configure_network_role(p_peer_id: int, p_slot: int, p_is_local: bool, p_color: Color) -> void:
	peer_id = p_peer_id
	player_slot = clampi(p_slot, 0, CREW_COLORS.size() - 1)
	is_local_player = p_is_local
	suit_color = p_color

	if is_instance_valid(_helmet_material):
		_helmet_material.set_shader_parameter("albedo_color", suit_color)

	var target_layer: int = 2 if is_local_player else 1
	if is_instance_valid(visuals):
		for child: Node in visuals.find_children("*", "VisualInstance3D", true, false):
			if child is VisualInstance3D:
				(child as VisualInstance3D).layers = target_layer

	if is_instance_valid(camera):
		camera.current = is_local_player
	if is_instance_valid(outline_quad):
		outline_quad.visible = is_local_player
	if is_instance_valid(interaction_ray):
		interaction_ray.enabled = is_local_player

	if is_local_player and not ui_input_blocked and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif not is_local_player:
		_clear_interaction_focus()


func set_ui_input_blocked(blocked: bool) -> void:
	ui_input_blocked = blocked
	if blocked:
		_clear_interaction_focus()
		velocity.x = 0.0
		velocity.z = 0.0


func set_preferred_suit_color(slot_idx: int) -> void:
	player_slot = clampi(slot_idx, 0, CREW_COLORS.size() - 1)
	suit_color = get_crew_color_for_slot(player_slot)
	if is_instance_valid(_helmet_material):
		_helmet_material.set_shader_parameter("albedo_color", suit_color)


func get_hovered_interactable() -> Interactable:
	return _hovered_interactable if is_instance_valid(_hovered_interactable) else null


func get_hold_progress_ratio() -> float:
	if is_instance_valid(_hold_target) and _hold_target.hold_duration > 0.0:
		return clampf(_hold_elapsed / _hold_target.hold_duration, 0.0, 1.0)
	return 0.0


func get_revive_remaining_sec() -> float:
	return maxf(0.0, _revive_timer)


func get_crew_color_for_slot(slot_idx: int) -> Color:
	return CREW_COLORS[posmod(slot_idx, CREW_COLORS.size())]


func get_head_world_position() -> Vector3:
	if is_instance_valid(head):
		return head.global_position
	return global_position + Vector3(0.0, HEAD_HEIGHT_NORMAL, 0.0)


func is_local_transmitting_radio() -> bool:
	if is_instance_valid(held_item) and held_item is WalkieTalkie:
		var walkie := held_item as WalkieTalkie
		return walkie.is_transmitting and current_state == State.NORMAL
	return false


func apply_network_snapshot(
	pos: Vector3,
	yaw: float,
	pitch: float,
	vel: Vector3,
	state_int: int,
	v_level: float,
	radio_tx: bool
) -> void:
	_remote_target_pos = pos
	_remote_target_yaw = yaw
	_remote_target_pitch = pitch
	_remote_velocity = vel
	voice_level = clampf(v_level, 0.0, 1.0)
	net_radio_transmitting = radio_tx
	if not _has_remote_snapshot:
		_has_remote_snapshot = true
		global_position = pos
		rotation.y = yaw
		if is_instance_valid(head):
			head.rotation.x = pitch

	var target_state := clampi(state_int, 0, State.ELIMINATED) as State
	if target_state != current_state:
		_apply_remote_state_transition(target_state)


func _apply_remote_state_transition(next_state: State) -> void:
	var prev_state: State = current_state
	_set_state(next_state)
	match next_state:
		State.NORMAL:
			if is_instance_valid(revive_interactable):
				revive_interactable.interaction_enabled = false
			_set_visor_color(VISOR_HEALTHY, 1.8)
		State.RAGDOLL_STUN:
			if is_instance_valid(revive_interactable):
				revive_interactable.interaction_enabled = false
			_set_visor_color(VISOR_STUN, 2.2)
			if is_instance_valid(_body_audio) and is_inside_tree():
				_body_audio.stream = DiegeticAudioSynth.get_electric_shock_zap()
				_body_audio.play()
		State.DOWNED:
			if is_instance_valid(revive_interactable):
				revive_interactable.interaction_enabled = true
			_set_visor_color(VISOR_DOWNED, 2.4)
		State.ELIMINATED:
			if is_instance_valid(revive_interactable):
				revive_interactable.interaction_enabled = false
			_set_visor_color(VISOR_OFF, 0.02)
	if prev_state == State.NORMAL and next_state != State.NORMAL:
		net_radio_transmitting = false


func _resolve_animation_player() -> void:
	if not is_instance_valid(visuals):
		return
	var players: Array[Node] = visuals.find_children("*", "AnimationPlayer", true, false)
	if not players.is_empty() and players[0] is AnimationPlayer:
		_anim_player = players[0] as AnimationPlayer


func _resolve_visor_shader() -> void:
	var quad: CanvasItem = null
	if not visor_quad_path.is_empty():
		var candidate: Node = get_node_or_null(visor_quad_path)
		if candidate is CanvasItem:
			quad = candidate as CanvasItem
	if quad == null and get_tree().current_scene != null:
		var found: Node = get_tree().current_scene.find_child("RetroQuad", true, false)
		if found is CanvasItem:
			quad = found as CanvasItem
	if is_instance_valid(quad) and quad.material is ShaderMaterial:
		_visor_shader_material = quad.material as ShaderMaterial
		_set_visor_shader_effects(0.0, 0.0)


func _set_visor_shader_effects(shock: float, downed: float) -> void:
	if not is_local_player:
		return
	if is_instance_valid(_visor_shader_material):
		_visor_shader_material.set_shader_parameter("shock_glitch", shock)
		_visor_shader_material.set_shader_parameter("downed_pulse", downed)


func _setup_spacesuit_visuals() -> void:
	if not is_instance_valid(visuals):
		return
	var target_layer: int = 2 if is_local_player else 1
	for child: Node in visuals.find_children("*", "VisualInstance3D", true, false):
		if child is VisualInstance3D:
			(child as VisualInstance3D).layers = target_layer

	var accent_surfaces: Dictionary = {
		"SpaceSuit_Head": 1,
		"SpaceSuit_Body": 2,
		"SpaceSuit_Legs": 2,
		"SpaceSuit_Feet": 1,
	}
	for mesh_name: String in accent_surfaces.keys():
		var found: Node = visuals.find_child(mesh_name, true, false)
		if found is MeshInstance3D:
			var mesh_node := found as MeshInstance3D
			mesh_node.set_meta("dynamic_emissive", true)
			var surf_idx: int = int(accent_surfaces[mesh_name])
			if surf_idx < mesh_node.get_surface_override_material_count():
				mesh_node.set_surface_override_material(surf_idx, _helmet_material)

	var head_mesh: Node = visuals.find_child("SpaceSuit_Head", true, false)
	if head_mesh is MeshInstance3D:
		var head_mi := head_mesh as MeshInstance3D
		head_mi.set_meta("dynamic_emissive", true)
		if head_mi.get_surface_override_material_count() > 2:
			head_mi.set_surface_override_material(2, _visor_material)


func _unhandled_input(event: InputEvent) -> void:
	if not is_local_player or ui_input_blocked:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if current_state == State.NORMAL:
			var motion := event as InputEventMouseMotion
			rotate_y(-motion.relative.x * mouse_sensitivity)
			var y_sign: float = 1.0 if invert_look_y else -1.0
			_pitch = clampf(_pitch + motion.relative.y * mouse_sensitivity * y_sign, deg_to_rad(-85.0), deg_to_rad(85.0))
			if is_instance_valid(head):
				head.rotation.x = _pitch
		return

	if event.is_action_pressed("toggle_cursor") and DisplayServer.get_name() != "headless":
		if get_tree() != null and get_tree().get_first_node_in_group("ui_manager") != null:
			return
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return

	if event.is_action_pressed("primary_use"):
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		if current_state == State.NORMAL and is_instance_valid(held_item):
			_send_or_run_item_action(&"primary_press")
		return
	elif event.is_action_released("primary_use"):
		if is_instance_valid(held_item):
			_send_or_run_item_action(&"primary_release")
		return

	if event.is_action_pressed("tool_alt"):
		if current_state == State.NORMAL and is_instance_valid(held_item):
			_send_or_run_item_action(&"alt_press")
		return
	elif event.is_action_released("tool_alt"):
		if is_instance_valid(held_item):
			_send_or_run_item_action(&"alt_release")
		return

	if event.is_action_pressed("push_to_talk"):
		if current_state == State.NORMAL and is_instance_valid(held_item):
			_send_or_run_item_action(&"ptt_press")
		return
	elif event.is_action_released("push_to_talk"):
		if is_instance_valid(held_item):
			_send_or_run_item_action(&"ptt_release")
		return

	if event.is_action_pressed("secondary_use"):
		if current_state == State.NORMAL and is_instance_valid(held_item):
			_send_or_run_item_action(&"drop_throw")
		return

	if event.is_action_pressed("drop_item"):
		if current_state == State.NORMAL and is_instance_valid(held_item):
			_send_or_run_item_action(&"drop_gentle")
		return

	if event.is_action_pressed("debug_stun"):
		if _is_remote_client():
			var nm := _get_network_manager()
			if nm != null and nm.has_method("request_client_debug_state"):
				nm.call("request_client_debug_state", State.RAGDOLL_STUN)
		else:
			apply_stun(3.0, Vector3(0.0, 2.0, 2.5))
		return

	if event.is_action_pressed("debug_down"):
		if current_state == State.NORMAL:
			if _is_remote_client():
				var nm := _get_network_manager()
				if nm != null and nm.has_method("request_client_debug_state"):
					nm.call("request_client_debug_state", State.DOWNED)
			else:
				enter_downed()
		return

	if event.is_action_pressed("debug_revive"):
		if _is_remote_client():
			var nm := _get_network_manager()
			if nm != null and nm.has_method("request_client_debug_state"):
				nm.call("request_client_debug_state", -1)
			return
		if current_state == State.DOWNED:
			revive()
		elif current_state == State.ELIMINATED:
			if round_restart_requested.get_connections().size() > 0:
				round_restart_requested.emit(self)
			else:
				respawn_for_new_round(_initial_spawn_transform)


func _physics_process(delta: float) -> void:
	_effect_clock += delta
	if not is_local_player:
		_process_remote_proxy(delta)
		return

	if not is_on_floor():
		velocity.y -= GRAVITY_DEFAULT * delta

	match current_state:
		State.NORMAL:
			_process_normal_state(delta)
		State.RAGDOLL_STUN:
			_process_stun_state(delta)
		State.DOWNED:
			_process_downed_state(delta)
		State.ELIMINATED:
			_process_eliminated_state(delta)


func _process_normal_state(delta: float) -> void:
	var input_dir: Vector2 = Vector2.ZERO if ui_input_blocked else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var forward_basis: Basis = global_transform.basis
	var wish_dir: Vector3 = (forward_basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	var want_sprint: bool = (not ui_input_blocked) and Input.is_action_pressed("sprint") and wish_dir.length_squared() > 0.001
	if want_sprint and not _stamina_exhausted and stamina > 0.5:
		stamina = maxf(0.0, stamina - 22.0 * delta)
		if stamina <= 0.01:
			_stamina_exhausted = true
	else:
		stamina = minf(max_stamina, stamina + (17.5 if wish_dir.length_squared() < 0.001 else 11.5) * delta)
		if _stamina_exhausted and stamina >= 22.0:
			_stamina_exhausted = false

	var is_sprinting_now: bool = want_sprint and not _stamina_exhausted and stamina > 0.1
	var target_speed: float = sprint_speed if is_sprinting_now else walk_speed

	if wish_dir.length_squared() > 0.001:
		velocity.x = lerpf(velocity.x, wish_dir.x * target_speed, clampf(12.0 * delta, 0.0, 1.0))
		velocity.z = lerpf(velocity.z, wish_dir.z * target_speed, clampf(12.0 * delta, 0.0, 1.0))
	else:
		velocity.x = lerpf(velocity.x, 0.0, clampf(14.0 * delta, 0.0, 1.0))
		velocity.z = lerpf(velocity.z, 0.0, clampf(14.0 * delta, 0.0, 1.0))

	if not ui_input_blocked and Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump_velocity

	var pre_slide_y_vel: float = velocity.y
	move_and_slide()
	if is_on_floor() and not _was_on_floor and pre_slide_y_vel < -2.5:
		NoiseBus.emit_from(self, global_position, 7.5, 0.50, &"jump_land", self)
		_play_footstep_sound(true)
	_was_on_floor = is_on_floor()

	if is_instance_valid(head):
		head.position.y = lerpf(head.position.y, HEAD_HEIGHT_NORMAL, clampf(10.0 * delta, 0.0, 1.0))
		head.rotation.z = lerpf(head.rotation.z, 0.0, clampf(10.0 * delta, 0.0, 1.0))

	if is_instance_valid(camera):
		var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
		if is_on_floor() and horiz_speed > 0.4:
			_bob_phase += delta * horiz_speed * 2.1
			camera.position.y = sin(_bob_phase) * 0.032
			var step_cycle: int = int(floor(_bob_phase / PI))
			if step_cycle != _last_step_cycle:
				_last_step_cycle = step_cycle
				var is_sprinting: bool = is_sprinting_now
				_play_footstep_sound(is_sprinting)
				if is_sprinting:
					NoiseBus.emit_from(self, global_position, 9.5, 0.60, &"sprint_step", self)
				else:
					NoiseBus.emit_from(self, global_position, 2.2, 0.12, &"walk_step", self)
		else:
			camera.position.y = lerpf(camera.position.y, 0.0, clampf(10.0 * delta, 0.0, 1.0))

	net_radio_transmitting = is_local_transmitting_radio()
	_set_visor_color(VISOR_HEALTHY, 1.6 + voice_level * 3.4)
	_set_visor_shader_effects(0.0, 0.0)
	if not ui_input_blocked:
		_update_interaction_focus(delta)


func _process_remote_proxy(delta: float) -> void:
	if _has_remote_snapshot:
		global_position = global_position.lerp(_remote_target_pos, clampf(16.0 * delta, 0.0, 1.0))
		rotation.y = lerp_angle(rotation.y, _remote_target_yaw, clampf(16.0 * delta, 0.0, 1.0))
		if is_instance_valid(head):
			head.rotation.x = lerpf(head.rotation.x, _remote_target_pitch, clampf(16.0 * delta, 0.0, 1.0))

	if is_instance_valid(head):
		var target_y: float = HEAD_HEIGHT_NORMAL
		var target_rz: float = 0.0
		if current_state == State.RAGDOLL_STUN:
			target_y = HEAD_HEIGHT_STUN
			target_rz = deg_to_rad(28.0)
		elif current_state == State.DOWNED or current_state == State.ELIMINATED:
			target_y = HEAD_HEIGHT_DOWNED
			target_rz = deg_to_rad(-22.0)
		head.position.y = lerpf(head.position.y, target_y, clampf(10.0 * delta, 0.0, 1.0))
		head.rotation.z = lerpf(head.rotation.z, target_rz, clampf(10.0 * delta, 0.0, 1.0))

	if is_instance_valid(visuals):
		var suit_tilt: float = deg_to_rad(68.0) if current_state in [State.RAGDOLL_STUN, State.DOWNED, State.ELIMINATED] else 0.0
		visuals.rotation.x = lerpf(visuals.rotation.x, suit_tilt, clampf(10.0 * delta, 0.0, 1.0))

	match current_state:
		State.NORMAL:
			_set_visor_color(VISOR_HEALTHY, 1.6 + voice_level * 3.4)
		State.RAGDOLL_STUN:
			var flicker: float = 0.5 + 0.5 * sin(_effect_clock * 32.0)
			_set_visor_color(VISOR_STUN, 1.0 + flicker * 2.5)
		State.DOWNED:
			var pulse: float = 0.4 + 0.6 * (0.5 + 0.5 * sin(_effect_clock * 8.0))
			_set_visor_color(VISOR_DOWNED, pulse * 2.6)
		State.ELIMINATED:
			_set_visor_color(VISOR_OFF, 0.02)

	var horiz_speed: float = Vector2(_remote_velocity.x, _remote_velocity.z).length()
	if current_state == State.NORMAL and horiz_speed > 0.45:
		_bob_phase += delta * horiz_speed * 2.1
		var rem_step_cycle: int = int(floor(_bob_phase / PI))
		if rem_step_cycle != _last_step_cycle:
			_last_step_cycle = rem_step_cycle
			_play_footstep_sound(horiz_speed > 5.0)
	_update_remote_body_animation(horiz_speed)


func _update_remote_body_animation(horiz_speed: float) -> void:
	if not is_instance_valid(_anim_player):
		_resolve_animation_player()
	if not is_instance_valid(_anim_player):
		return
	var target_kw: String = "Idle"
	var speed: float = 1.0
	if current_state != State.NORMAL:
		target_kw = "Idle"
		speed = 0.6
	elif horiz_speed > 5.0:
		target_kw = "Run"
		speed = 1.15
	elif horiz_speed > 0.35:
		target_kw = "Walk"
		speed = clampf(horiz_speed / walk_speed, 0.75, 1.4)
	var anim_name: StringName = _resolve_anim_name(target_kw)
	if anim_name == &"" and target_kw == "Run":
		anim_name = _resolve_anim_name("Walk")
	if anim_name != &"":
		_anim_player.speed_scale = speed
		if not _anim_player.is_playing() or _anim_player.current_animation != anim_name:
			_anim_player.play(anim_name, 0.15)


func _resolve_anim_name(keyword: String) -> StringName:
	if not is_instance_valid(_anim_player):
		return &""
	var key_low: String = keyword.to_lower()
	var suffix_match: StringName = &""
	var partial_match: StringName = &""
	for anim_name: StringName in _anim_player.get_animation_list():
		var s: String = String(anim_name)
		var s_low: String = s.to_lower()
		if s_low == key_low:
			return anim_name
		if s_low.ends_with("|" + key_low) or s_low.ends_with("_" + key_low):
			if suffix_match == &"" or s.length() < String(suffix_match).length():
				suffix_match = anim_name
		elif s_low.contains(key_low):
			if partial_match == &"" or s.length() < String(partial_match).length():
				partial_match = anim_name
	if suffix_match != &"":
		return suffix_match
	return partial_match


func _process_stun_state(delta: float) -> void:
	velocity.x = lerpf(velocity.x, 0.0, clampf(4.0 * delta, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, 0.0, clampf(4.0 * delta, 0.0, 1.0))
	move_and_slide()

	if is_instance_valid(head):
		head.position.y = lerpf(head.position.y, HEAD_HEIGHT_STUN, clampf(8.0 * delta, 0.0, 1.0))
		head.rotation.z = lerpf(head.rotation.z, deg_to_rad(28.0), clampf(8.0 * delta, 0.0, 1.0))

	var flicker: float = 0.5 + 0.5 * sin(_effect_clock * 32.0)
	_set_visor_color(VISOR_STUN, 1.0 + flicker * 2.5)
	_set_visor_shader_effects(clampf(_stun_timer / 1.5, 0.25, 1.0), 0.0)

	_stun_timer -= delta
	if _stun_timer <= 0.0:
		_set_state(State.NORMAL)
		_set_visor_color(VISOR_HEALTHY, 2.0)
		_set_visor_shader_effects(0.0, 0.0)


func _process_downed_state(delta: float) -> void:
	velocity.x = lerpf(velocity.x, 0.0, clampf(8.0 * delta, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, 0.0, clampf(8.0 * delta, 0.0, 1.0))
	move_and_slide()

	if is_instance_valid(head):
		head.position.y = lerpf(head.position.y, HEAD_HEIGHT_DOWNED, clampf(8.0 * delta, 0.0, 1.0))
		head.rotation.z = lerpf(head.rotation.z, deg_to_rad(-22.0), clampf(8.0 * delta, 0.0, 1.0))

	if _solo_defib_timer > 0.0:
		_solo_defib_timer -= delta
		if _solo_defib_timer <= 0.0:
			_solo_defib_timer = -1.0
			solo_defib_charges = maxi(0, solo_defib_charges - 1)
			if is_instance_valid(_body_audio) and is_inside_tree():
				_body_audio.stream = DiegeticAudioSynth.get_electric_shock_zap()
				_body_audio.play()
			revive()
			solo_defib_triggered.emit(solo_defib_charges)
			return

	_revive_timer -= delta
	var urgency: float = 1.0 - clampf(_revive_timer / maxf(revive_window_sec, 0.1), 0.0, 1.0)
	var pulse_freq: float = lerpf(4.0, 16.0, urgency)
	var pulse: float = 0.4 + 0.6 * (0.5 + 0.5 * sin(_effect_clock * pulse_freq))
	_set_visor_color(VISOR_DOWNED, pulse * 2.6)
	_set_visor_shader_effects(0.0, pulse)

	if _revive_timer <= 0.0:
		_enter_eliminated()


func _process_eliminated_state(delta: float) -> void:
	velocity.x = lerpf(velocity.x, 0.0, clampf(8.0 * delta, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, 0.0, clampf(8.0 * delta, 0.0, 1.0))
	move_and_slide()
	_set_visor_shader_effects(0.0, 0.0)


func _update_interaction_focus(delta: float) -> void:
	var target: Interactable = null
	if is_instance_valid(interaction_ray) and interaction_ray.is_colliding():
		var collider: Object = interaction_ray.get_collider()
		if collider is Interactable:
			var candidate := collider as Interactable
			if candidate != revive_interactable and candidate.can_interact():
				target = candidate

	if target != _hovered_interactable:
		if is_instance_valid(_hovered_interactable):
			_hovered_interactable.set_highlighted(false)
		_hovered_interactable = target
		if is_instance_valid(_hovered_interactable):
			_hovered_interactable.set_highlighted(true)
		_cancel_hold()

	if not is_instance_valid(_hovered_interactable):
		_reset_hand_feedback(delta)
		return

	if _hovered_interactable.hold_duration <= 0.0:
		_reset_hand_feedback(delta)
		if Input.is_action_just_pressed("interact"):
			if _is_remote_client():
				var nm := _get_network_manager()
				if nm != null and nm.has_method("request_client_interact"):
					nm.call("request_client_interact", _hovered_interactable, false)
			else:
				_hovered_interactable.trigger_instant(self)
				var nm_host := _get_network_manager()
				if nm_host != null and nm_host.has_method("on_host_local_interact"):
					nm_host.call("on_host_local_interact", _hovered_interactable, false)
		return

	if Input.is_action_pressed("interact"):
		if _hold_target != _hovered_interactable:
			_hold_target = _hovered_interactable
			_hold_elapsed = 0.0
		_hold_elapsed += delta
		var ratio: float = clampf(_hold_elapsed / _hold_target.hold_duration, 0.0, 1.0)
		_hold_target.set_hold_progress(ratio)
		if is_instance_valid(hand_socket):
			hand_socket.rotation.x = lerpf(_hand_rest_rotation.x, _hand_rest_rotation.x - 0.35 * ratio, 0.5)
		if _hold_elapsed >= _hold_target.hold_duration:
			var completed_target: Interactable = _hold_target
			_cancel_hold()
			if _is_remote_client():
				var nm := _get_network_manager()
				if nm != null and nm.has_method("request_client_interact"):
					nm.call("request_client_interact", completed_target, true)
			else:
				completed_target.complete_hold(self)
				var nm_host := _get_network_manager()
				if nm_host != null and nm_host.has_method("on_host_local_interact"):
					nm_host.call("on_host_local_interact", completed_target, true)
	else:
		_cancel_hold()
		_reset_hand_feedback(delta)


func _cancel_hold() -> void:
	if is_instance_valid(_hold_target):
		_hold_target.set_hold_progress(0.0)
	_hold_target = null
	_hold_elapsed = 0.0


func _reset_hand_feedback(delta: float) -> void:
	if is_instance_valid(hand_socket):
		hand_socket.position = hand_socket.position.lerp(_hand_rest_position, clampf(12.0 * delta, 0.0, 1.0))
		hand_socket.rotation = hand_socket.rotation.lerp(_hand_rest_rotation, clampf(12.0 * delta, 0.0, 1.0))


func _clear_interaction_focus() -> void:
	_cancel_hold()
	if is_instance_valid(_hovered_interactable):
		_hovered_interactable.set_highlighted(false)
	_hovered_interactable = null


func equip_item(item: PickupItem) -> void:
	if current_state != State.NORMAL or not is_instance_valid(item):
		return
	if is_instance_valid(held_item):
		drop_held_item(false)
	held_item = item
	if is_instance_valid(hand_socket):
		held_item.on_picked_up(self, hand_socket)
	item_equipped.emit(held_item)


func clear_held_item_if(item: PickupItem) -> void:
	if held_item == item:
		held_item = null


func drop_held_item(throw_forward: bool = false) -> void:
	if not is_instance_valid(held_item):
		return
	var item_to_drop: PickupItem = held_item
	held_item = null

	var drop_parent: Node3D = null
	if not items_drop_container_path.is_empty():
		var candidate: Node = get_node_or_null(items_drop_container_path)
		if candidate is Node3D:
			drop_parent = candidate as Node3D
	if drop_parent == null and get_tree().current_scene is Node3D:
		drop_parent = get_tree().current_scene as Node3D
	if drop_parent == null and get_parent() is Node3D:
		drop_parent = get_parent() as Node3D

	var drop_xform: Transform3D = hand_socket.global_transform if is_instance_valid(hand_socket) else global_transform
	var forward: Vector3 = -camera.global_transform.basis.z.normalized() if is_instance_valid(camera) else -global_transform.basis.z.normalized()
	var impulse: Vector3 = (forward * 4.5 + Vector3.UP * 1.2) if throw_forward else (forward * 1.1 + Vector3.UP * 0.4)
	item_to_drop.on_dropped(drop_parent, drop_xform, impulse)
	item_dropped.emit(item_to_drop)


func apply_stun(duration: float = 3.0, impulse: Vector3 = Vector3.ZERO) -> void:
	if current_state == State.DOWNED or current_state == State.ELIMINATED:
		return
	_clear_interaction_focus()
	drop_held_item(false)
	velocity += impulse
	_stun_timer = maxf(duration, 0.25)
	_set_state(State.RAGDOLL_STUN)
	if is_instance_valid(_body_audio) and is_inside_tree():
		_body_audio.stream = DiegeticAudioSynth.get_electric_shock_zap()
		_body_audio.play()
	print("Player stunned for %.1fs" % _stun_timer)


func enter_downed() -> void:
	if current_state == State.DOWNED or current_state == State.ELIMINATED:
		return
	_clear_interaction_focus()
	drop_held_item(false)
	_revive_timer = revive_window_sec
	var is_solo_crew: bool = (get_parent() == null or get_parent().get_child_count() <= 1)
	if is_local_player and is_solo_crew and solo_defib_charges > 0:
		_solo_defib_timer = GameBalance.SOLO_DEFIB_DELAY_SEC
	else:
		_solo_defib_timer = -1.0
	if is_instance_valid(revive_interactable):
		revive_interactable.interaction_enabled = true
	_set_state(State.DOWNED)
	print("Player downed! Revive window: %.0fs" % revive_window_sec)


func eliminate_immediately() -> void:
	if current_state == State.ELIMINATED:
		return
	_clear_interaction_focus()
	drop_held_item(false)
	_enter_eliminated()


func revive() -> void:
	if current_state != State.DOWNED:
		return
	if is_instance_valid(revive_interactable):
		revive_interactable.interaction_enabled = false
	_revive_timer = 0.0
	_set_state(State.NORMAL)
	_set_visor_color(VISOR_HEALTHY, 2.0)
	_set_visor_shader_effects(0.0, 0.0)
	print("Player revived!")


func _enter_eliminated() -> void:
	if is_instance_valid(revive_interactable):
		revive_interactable.interaction_enabled = false
	_set_state(State.ELIMINATED)
	_set_visor_color(VISOR_OFF, 0.02)
	_set_visor_shader_effects(0.0, 0.0)
	player_eliminated.emit(self)
	print("Player eliminated for this round.")


func clear_and_free_held_item() -> void:
	_clear_interaction_focus()
	if is_instance_valid(held_item):
		var item: PickupItem = held_item
		held_item = null
		item.holder = null
		if item.get_parent() != null:
			item.get_parent().remove_child(item)
		item.queue_free()
	if is_instance_valid(hand_socket):
		hand_socket.position = _hand_rest_position
		hand_socket.rotation = _hand_rest_rotation


func respawn_for_new_round(spawn_xform: Transform3D) -> void:
	_clear_interaction_focus()
	if is_instance_valid(revive_interactable):
		revive_interactable.interaction_enabled = false
	global_transform = spawn_xform
	velocity = Vector3.ZERO
	_pitch = 0.0
	_stun_timer = 0.0
	_revive_timer = 0.0
	_solo_defib_timer = -1.0
	solo_defib_charges = GameBalance.SOLO_AUTO_DEFIB_CHARGES
	stamina = max_stamina
	_stamina_exhausted = false
	if is_instance_valid(head):
		head.position.y = HEAD_HEIGHT_NORMAL
		head.rotation = Vector3.ZERO
	_set_state(State.NORMAL)
	_set_visor_color(VISOR_HEALTHY, 2.0)
	_set_visor_shader_effects(0.0, 0.0)
	print("Player respawned for new round.")


func _on_revive_hold_completed(_interactor: Node3D) -> void:
	revive()


func _set_state(next_state: State) -> void:
	if current_state == next_state:
		return
	var previous: State = current_state
	current_state = next_state
	if next_state != State.NORMAL:
		net_radio_transmitting = false
		if is_instance_valid(held_item):
			held_item.set_primary_held(false)
			held_item.set_alt_held(false)
			held_item.set_ptt_held(false)
	state_changed.emit(current_state, previous)


func execute_item_action(action_tag: StringName) -> void:
	if action_tag == &"primary_release":
		if is_instance_valid(held_item):
			held_item.set_primary_held(false)
		return
	if action_tag == &"alt_release":
		if is_instance_valid(held_item):
			held_item.set_alt_held(false)
		return
	if action_tag == &"ptt_release":
		if is_instance_valid(held_item):
			held_item.set_ptt_held(false)
		return

	if current_state != State.NORMAL or not is_instance_valid(held_item):
		return

	match action_tag:
		&"primary_press":
			held_item.use_primary()
			held_item.set_primary_held(true)
		&"alt_press":
			held_item.use_alt()
			held_item.set_alt_held(true)
		&"ptt_press":
			held_item.set_ptt_held(true)
		&"drop_throw":
			drop_held_item(true)
		&"drop_gentle":
			drop_held_item(false)


func _send_or_run_item_action(action_tag: StringName) -> void:
	if _is_remote_client():
		var nm: Node = _get_network_manager()
		if nm != null and nm.has_method("request_client_item_action"):
			nm.call("request_client_item_action", action_tag)
			return
	execute_item_action(action_tag)
	var nm_host: Node = _get_network_manager()
	if nm_host != null and nm_host.has_method("on_host_local_item_action"):
		nm_host.call("on_host_local_item_action", action_tag)


func _get_network_manager() -> Node:
	if not is_inside_tree() or get_tree() == null:
		return null
	return get_tree().get_first_node_in_group("network_manager")


func _is_remote_client() -> bool:
	var nm: Node = _get_network_manager()
	if nm != null and nm.has_method("is_client_peer"):
		return bool(nm.call("is_client_peer"))
	return false


func _set_visor_color(color: Color, emission_energy: float) -> void:
	if not is_instance_valid(_visor_material):
		return
	_visor_material.albedo_color = color
	_visor_material.emission_enabled = true
	_visor_material.emission = color
	_visor_material.emission_energy_multiplier = maxf(emission_energy, 0.02)


func _ensure_player_audio() -> void:
	if _footstep_audio == null:
		_footstep_audio = AudioStreamPlayer3D.new()
		_footstep_audio.name = "FootstepAudio"
		_footstep_audio.max_distance = 12.0
		_footstep_audio.unit_size = 2.0
		_footstep_audio.volume_db = -9.0
		add_child(_footstep_audio)
	if _body_audio == null:
		_body_audio = AudioStreamPlayer3D.new()
		_body_audio.name = "BodyImpactAudio"
		_body_audio.max_distance = 14.0
		_body_audio.unit_size = 2.2
		_body_audio.volume_db = -5.0
		add_child(_body_audio)


func _play_footstep_sound(is_sprint: bool) -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	_ensure_player_audio()
	var on_wet: bool = false
	for p_node: Node in get_tree().get_nodes_in_group("water_puddles"):
		if p_node is WaterPuddle:
			var wp := p_node as WaterPuddle
			var d: float = Vector2(global_position.x - wp.global_position.x, global_position.z - wp.global_position.z).length()
			if d <= wp.puddle_radius + 0.15:
				on_wet = true
				break
	_footstep_audio.stream = DiegeticAudioSynth.get_boot_footstep(is_sprint, on_wet)
	_footstep_audio.pitch_scale = randf_range(0.92, 1.08)
	_footstep_audio.volume_db = (-6.0 if is_sprint else -10.5) if not on_wet else -5.5
	_footstep_audio.play()
