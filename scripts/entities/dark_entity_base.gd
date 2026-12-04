class_name DarkEntityBase
extends CharacterBody3D

const GRAVITY_DEFAULT: float = 9.8
const VOID_COLOR := Color("#121620")

var frenzy_mode: bool = false
var _remote_target_pos: Vector3 = Vector3.ZERO
var _remote_target_yaw: float = 0.0
var _remote_velocity: Vector3 = Vector3.ZERO
var _remote_state_int: int = 0
var _has_remote_snapshot: bool = false

var _light_system: LightSystem = null
var _noise_bus: NoiseBus = null
var _navigator: FacilityNavigator = null
var _current_path: PackedVector3Array = PackedVector3Array()
var _path_index: int = 0
@warning_ignore("unused_private_class_variable")
var _path_recalc_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

var _anim_player: AnimationPlayer = null
var _accent_materials: Array[StandardMaterial3D] = []
var _action_lock_timer: float = 0.0


func _ready() -> void:
	collision_layer = 32
	collision_mask = 1 | 2
	add_to_group("dark_entities")
	_rng.randomize()
	_resolve_services()
	_resolve_animation_player()


func _is_network_client() -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	var nm: Node = get_tree().get_first_node_in_group("network_manager")
	if nm != null and nm.has_method("is_client_peer"):
		return bool(nm.call("is_client_peer"))
	return false


func apply_network_snapshot(pos: Vector3, yaw: float, vel: Vector3, state_int: int, is_frenzy: bool) -> void:
	_remote_target_pos = pos
	_remote_target_yaw = yaw
	_remote_velocity = vel
	_remote_state_int = state_int
	frenzy_mode = is_frenzy
	if not _has_remote_snapshot:
		_has_remote_snapshot = true
		global_position = pos
		rotation.y = yaw


func _process_network_proxy(delta: float) -> void:
	if _has_remote_snapshot:
		global_position = global_position.lerp(_remote_target_pos, clampf(14.0 * delta, 0.0, 1.0))
		rotation.y = lerp_angle(rotation.y, _remote_target_yaw, clampf(12.0 * delta, 0.0, 1.0))
		set("ai_state", _remote_state_int)


func get_network_state_int() -> int:
	var val: Variant = get("ai_state")
	return int(val) if val != null else 0


func _resolve_services() -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	var tree: SceneTree = get_tree()
	var l_node: Node = tree.get_first_node_in_group("light_system")
	if l_node is LightSystem:
		_light_system = l_node as LightSystem
	var n_node: Node = tree.get_first_node_in_group("noise_bus")
	if n_node is NoiseBus:
		_noise_bus = n_node as NoiseBus
	var nav_node: Node = tree.get_first_node_in_group("facility_navigator")
	if nav_node is FacilityNavigator:
		_navigator = nav_node as FacilityNavigator


func _resolve_animation_player() -> void:
	var vis: Node = get_node_or_null("VisualRoot")
	if vis == null:
		return
	var players: Array[Node] = vis.find_children("*", "AnimationPlayer", true, false)
	if not players.is_empty() and players[0] is AnimationPlayer:
		_anim_player = players[0] as AnimationPlayer


func _create_body_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.78
	mat.metallic = 0.18
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return mat


func _create_eye_material(color: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	mat.roughness = 0.25
	return mat


func _setup_entity_visuals(
	body_primary: Color,
	body_secondary: Color,
	emissive_color: Color,
	emissive_energy: float,
	emissive_mat_keys: PackedStringArray = PackedStringArray(["eye", "eyes"])
) -> Array[StandardMaterial3D]:
	_accent_materials.clear()
	var vis: Node = get_node_or_null("VisualRoot")
	if vis == null:
		return _accent_materials

	var primary_mat: StandardMaterial3D = _create_body_material(body_primary)
	var secondary_mat: StandardMaterial3D = _create_body_material(body_secondary)
	var accent_mat: StandardMaterial3D = _create_eye_material(emissive_color, emissive_energy)
	var used_accent := false

	for node: Node in vis.find_children("*", "MeshInstance3D", true, false):
		if not (node is MeshInstance3D):
			continue
		var mesh_node := node as MeshInstance3D
		if mesh_node.mesh == null:
			continue
		var surf_count: int = mesh_node.mesh.get_surface_count()
		for surf_idx: int in range(surf_count):
			var base_mat: Material = mesh_node.mesh.surface_get_material(surf_idx)
			var mat_name: String = ""
			if base_mat != null:
				mat_name = base_mat.resource_name.to_lower()
			var is_emissive := false
			for key: String in emissive_mat_keys:
				if mat_name == key.to_lower() or mat_name.contains(key.to_lower()):
					is_emissive = true
					break
			if is_emissive:
				mesh_node.set_surface_override_material(surf_idx, accent_mat)
				used_accent = true
			elif mat_name.contains("edge") or mat_name.contains("main2") or mat_name.contains("accent"):
				mesh_node.set_surface_override_material(surf_idx, secondary_mat)
			else:
				mesh_node.set_surface_override_material(surf_idx, primary_mat)

	if used_accent:
		_accent_materials.append(accent_mat)
	return _accent_materials


func _resolve_anim_name(keyword: String) -> StringName:
	if not is_instance_valid(_anim_player):
		_resolve_animation_player()
	if not is_instance_valid(_anim_player):
		return &""
	var key_low: String = keyword.to_lower()
	var exact_match: StringName = &""
	var suffix_match: StringName = &""
	var partial_match: StringName = &""
	for anim_name: StringName in _anim_player.get_animation_list():
		var s: String = String(anim_name)
		var s_low: String = s.to_lower()
		if s_low == key_low:
			exact_match = anim_name
			break
		if s_low.ends_with("|" + key_low) or s_low.ends_with("_" + key_low):
			if suffix_match == &"" or s.length() < String(suffix_match).length():
				suffix_match = anim_name
		elif s_low.contains(key_low):
			if partial_match == &"" or s.length() < String(partial_match).length():
				partial_match = anim_name
	if exact_match != &"":
		return exact_match
	if suffix_match != &"":
		return suffix_match
	return partial_match


func _play_loop_anim(keyword: String, speed: float = 1.0) -> void:
	if not is_instance_valid(_anim_player):
		_resolve_animation_player()
	if not is_instance_valid(_anim_player):
		return
	if _action_lock_timer > 0.0 and speed > 0.0:
		return
	_anim_player.speed_scale = speed
	if speed <= 0.0:
		return
	var resolved: StringName = _resolve_anim_name(keyword)
	if resolved == &"":
		return
	if not _anim_player.is_playing() or _anim_player.current_animation != resolved:
		_anim_player.play(resolved, 0.15)


func _play_action_anim(keyword: String, speed: float = 1.25, lock_duration: float = 0.65) -> void:
	if not is_instance_valid(_anim_player):
		_resolve_animation_player()
	if not is_instance_valid(_anim_player):
		return
	var resolved: StringName = _resolve_anim_name(keyword)
	if resolved == &"":
		return
	_action_lock_timer = lock_duration
	_anim_player.speed_scale = speed
	_anim_player.play(resolved, 0.08)


func _tick_action_lock(delta: float) -> void:
	if _action_lock_timer > 0.0:
		_action_lock_timer = maxf(0.0, _action_lock_timer - delta)


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= GRAVITY_DEFAULT * delta
	elif velocity.y < 0.0:
		velocity.y = 0.0


func _recompute_path_to(target_pos: Vector3, avoid_lit: bool = true) -> void:
	if not is_instance_valid(_navigator):
		_resolve_services()
	if is_instance_valid(_navigator):
		_current_path = _navigator.find_world_path(global_position, target_pos, _light_system, avoid_lit)
		_path_index = 0
	else:
		_current_path = PackedVector3Array([target_pos])
		_path_index = 0


func _follow_current_path(delta: float, move_speed: float, stop_before_light: bool = true) -> bool:
	if _current_path.is_empty() or _path_index >= _current_path.size():
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return false

	var waypoint: Vector3 = _current_path[_path_index]
	var to_wp := Vector3(waypoint.x - global_position.x, 0.0, waypoint.z - global_position.z)
	if to_wp.length() <= 0.45:
		_path_index += 1
		if _path_index >= _current_path.size():
			velocity.x = 0.0
			velocity.z = 0.0
			move_and_slide()
			return true
		waypoint = _current_path[_path_index]
		to_wp = Vector3(waypoint.x - global_position.x, 0.0, waypoint.z - global_position.z)

	var dir: Vector3 = to_wp.normalized() if to_wp.length_squared() > 0.0001 else Vector3.ZERO
	if stop_before_light and is_instance_valid(_light_system) and dir.length_squared() > 0.001:
		var probe: Vector3 = global_position + dir * 0.85 + Vector3(0.0, 0.95, 0.0)
		if not _light_system.is_in_zero_darkness(probe, 0.035):
			velocity.x = 0.0
			velocity.z = 0.0
			move_and_slide()
			return false

	velocity.x = dir.x * move_speed
	velocity.z = dir.z * move_speed
	if dir.length_squared() > 0.001:
		var target_yaw: float = atan2(-dir.x, -dir.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, clampf(8.0 * delta, 0.0, 1.0))

	move_and_slide()
	return false


func _get_active_players() -> Array[PlayerController]:
	var list: Array[PlayerController] = []
	if not is_inside_tree() or get_tree() == null:
		return list
	var root: Node = get_tree().current_scene
	if root == null:
		return list
	for node: Node in root.find_children("*", "PlayerController", true, false):
		if node is PlayerController:
			var pc := node as PlayerController
			if pc.current_state != PlayerController.State.ELIMINATED:
				list.append(pc)
	return list


func _relocate_to_dark_cell(min_dist_from_players: float = 18.0) -> bool:
	if not is_instance_valid(_navigator) or not is_instance_valid(_light_system):
		_resolve_services()
	if not is_instance_valid(_navigator) or not is_instance_valid(_light_system):
		return false
	var ref_pos: Vector3 = global_position
	var players: Array[PlayerController] = _get_active_players()
	if not players.is_empty():
		ref_pos = players[0].global_position
	var candidates: Array[Vector3] = _navigator.pick_dark_cells(_light_system, ref_pos, min_dist_from_players, _rng)
	if candidates.is_empty():
		return false
	global_position = candidates[0]
	_current_path = PackedVector3Array()
	_path_index = 0
	return true
