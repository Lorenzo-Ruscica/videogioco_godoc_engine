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

const HEAD_HEIGHT_NORMAL := 1.55
const HEAD_HEIGHT_STUN := 0.55
const HEAD_HEIGHT_DOWNED := 0.45
const GRAVITY_DEFAULT := 9.8
const VISOR_HEALTHY := Color("#00E676")
const VISOR_STUN := Color("#40C4FF")
const VISOR_DOWNED := Color("#FF5252")
const VISOR_OFF := Color("#10141A")

@export var walk_speed: float = 4.2
@export var sprint_speed: float = 6.8
@export var jump_velocity: float = 4.2
@export var mouse_sensitivity: float = 0.0022
@export var revive_window_sec: float = 20.0
@export var suit_color: Color = Color("#F5B700")
@export var items_drop_container_path: NodePath
@export var visor_quad_path: NodePath

var current_state: State = State.NORMAL
var held_item: PickupItem = null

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
var _helmet_material: StandardMaterial3D
var _visor_shader_material: ShaderMaterial

@onready var visuals: Node3D = $Visuals
@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var interaction_ray: RayCast3D = $Head/Camera3D/InteractionRay
@onready var hand_socket: Marker3D = $Head/Camera3D/HandSocket
@onready var revive_interactable: Interactable = $ReviveInteractable


func _ready() -> void:
	_initial_spawn_transform = global_transform
	collision_layer = 2
	collision_mask = 1 | 8 | 16 | 32

	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if is_instance_valid(camera):
		camera.set_cull_mask_value(2, false)
	if is_instance_valid(hand_socket):
		_hand_rest_position = hand_socket.position
		_hand_rest_rotation = hand_socket.rotation

	_helmet_material = StandardMaterial3D.new()
	_helmet_material.albedo_color = suit_color
	_helmet_material.roughness = 0.5

	_visor_material = StandardMaterial3D.new()
	_visor_material.albedo_color = VISOR_HEALTHY
	_visor_material.emission_enabled = true
	_visor_material.emission = VISOR_HEALTHY
	_visor_material.emission_energy_multiplier = 2.0

	_setup_spacesuit_visuals()
	_resolve_visor_shader()

	if is_instance_valid(revive_interactable):
		revive_interactable.interaction_enabled = false
		revive_interactable.hold_duration = 3.0
		revive_interactable.hold_completed.connect(_on_revive_hold_completed)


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
	if is_instance_valid(_visor_shader_material):
		_visor_shader_material.set_shader_parameter("shock_glitch", shock)
		_visor_shader_material.set_shader_parameter("downed_pulse", downed)


func _setup_spacesuit_visuals() -> void:
	if not is_instance_valid(visuals):
		return
	for child: Node in visuals.find_children("*", "VisualInstance3D", true, false):
		if child is VisualInstance3D:
			(child as VisualInstance3D).layers = 2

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
			var surf_idx: int = int(accent_surfaces[mesh_name])
			if surf_idx < mesh_node.get_surface_override_material_count():
				mesh_node.set_surface_override_material(surf_idx, _helmet_material)

	var head_mesh: Node = visuals.find_child("SpaceSuit_Head", true, false)
	if head_mesh is MeshInstance3D:
		var head_mi := head_mesh as MeshInstance3D
		if head_mi.get_surface_override_material_count() > 2:
			head_mi.set_surface_override_material(2, _visor_material)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if current_state == State.NORMAL:
			var motion := event as InputEventMouseMotion
			rotate_y(-motion.relative.x * mouse_sensitivity)
			_pitch = clampf(_pitch - motion.relative.y * mouse_sensitivity, deg_to_rad(-85.0), deg_to_rad(85.0))
			if is_instance_valid(head):
				head.rotation.x = _pitch
		return

	if event.is_action_pressed("toggle_cursor") and DisplayServer.get_name() != "headless":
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
			held_item.use_primary()
			held_item.set_primary_held(true)
		return
	elif event.is_action_released("primary_use"):
		if is_instance_valid(held_item):
			held_item.set_primary_held(false)
		return

	if event.is_action_pressed("tool_alt"):
		if current_state == State.NORMAL and is_instance_valid(held_item):
			held_item.use_alt()
			held_item.set_alt_held(true)
		return
	elif event.is_action_released("tool_alt"):
		if is_instance_valid(held_item):
			held_item.set_alt_held(false)
		return

	if event.is_action_pressed("push_to_talk"):
		if current_state == State.NORMAL and is_instance_valid(held_item):
			held_item.set_ptt_held(true)
		return
	elif event.is_action_released("push_to_talk"):
		if is_instance_valid(held_item):
			held_item.set_ptt_held(false)
		return

	if event.is_action_pressed("secondary_use"):
		if current_state == State.NORMAL and is_instance_valid(held_item):
			drop_held_item(true)
		return

	if event.is_action_pressed("drop_item"):
		if current_state == State.NORMAL and is_instance_valid(held_item):
			drop_held_item(false)
		return

	if event.is_action_pressed("debug_stun"):
		apply_stun(3.0, Vector3(0.0, 2.0, 2.5))
		return

	if event.is_action_pressed("debug_down"):
		if current_state == State.NORMAL:
			enter_downed()
		return

	if event.is_action_pressed("debug_revive"):
		if current_state == State.DOWNED:
			revive()
		elif current_state == State.ELIMINATED:
			if round_restart_requested.get_connections().size() > 0:
				round_restart_requested.emit(self)
			else:
				respawn_for_new_round(_initial_spawn_transform)


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= GRAVITY_DEFAULT * delta

	_effect_clock += delta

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
	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var forward_basis: Basis = global_transform.basis
	var wish_dir: Vector3 = (forward_basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	var target_speed: float = sprint_speed if Input.is_action_pressed("sprint") else walk_speed

	if wish_dir.length_squared() > 0.001:
		velocity.x = lerpf(velocity.x, wish_dir.x * target_speed, clampf(12.0 * delta, 0.0, 1.0))
		velocity.z = lerpf(velocity.z, wish_dir.z * target_speed, clampf(12.0 * delta, 0.0, 1.0))
	else:
		velocity.x = lerpf(velocity.x, 0.0, clampf(14.0 * delta, 0.0, 1.0))
		velocity.z = lerpf(velocity.z, 0.0, clampf(14.0 * delta, 0.0, 1.0))

	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump_velocity

	var pre_slide_y_vel: float = velocity.y
	move_and_slide()
	if is_on_floor() and not _was_on_floor and pre_slide_y_vel < -2.5:
		NoiseBus.emit_from(self, global_position, 7.5, 0.50, &"jump_land", self)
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
				if Input.is_action_pressed("sprint"):
					NoiseBus.emit_from(self, global_position, 9.5, 0.60, &"sprint_step", self)
				else:
					NoiseBus.emit_from(self, global_position, 2.2, 0.12, &"walk_step", self)
		else:
			camera.position.y = lerpf(camera.position.y, 0.0, clampf(10.0 * delta, 0.0, 1.0))

	_set_visor_shader_effects(0.0, 0.0)
	_update_interaction_focus(delta)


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
			_hovered_interactable.trigger_instant(self)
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
			completed_target.complete_hold(self)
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
	print("Player stunned for %.1fs" % _stun_timer)


func enter_downed() -> void:
	if current_state == State.DOWNED or current_state == State.ELIMINATED:
		return
	_clear_interaction_focus()
	drop_held_item(false)
	_revive_timer = revive_window_sec
	if is_instance_valid(revive_interactable):
		revive_interactable.interaction_enabled = true
	_set_state(State.DOWNED)
	print("Player downed! Revive window: %.0fs" % revive_window_sec)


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
	_set_visor_color(VISOR_OFF, 0.0)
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
	if next_state != State.NORMAL and is_instance_valid(held_item):
		held_item.set_primary_held(false)
		held_item.set_alt_held(false)
		held_item.set_ptt_held(false)
	state_changed.emit(current_state, previous)


func _set_visor_color(color: Color, emission_energy: float) -> void:
	if not is_instance_valid(_visor_material):
		return
	_visor_material.albedo_color = color
	_visor_material.emission_enabled = emission_energy > 0.0
	_visor_material.emission = color
	_visor_material.emission_energy_multiplier = emission_energy
