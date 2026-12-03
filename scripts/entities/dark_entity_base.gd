class_name DarkEntityBase
extends CharacterBody3D

const GRAVITY_DEFAULT: float = 9.8
const VOID_COLOR := Color("#05070D")

var frenzy_mode: bool = false

var _light_system: LightSystem = null
var _noise_bus: NoiseBus = null
var _navigator: FacilityNavigator = null
var _current_path: PackedVector3Array = PackedVector3Array()
var _path_index: int = 0
@warning_ignore("unused_private_class_variable")
var _path_recalc_timer: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	collision_layer = 32
	collision_mask = 1 | 2
	add_to_group("dark_entities")
	_rng.randomize()
	_resolve_services()
	_apply_void_silhouette()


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


func _create_void_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = VOID_COLOR
	mat.roughness = 0.96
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


func _apply_void_silhouette() -> void:
	var void_mat: StandardMaterial3D = _create_void_material()
	var vis: Node = get_node_or_null("VisualRoot")
	if vis == null:
		return
	for node: Node in vis.find_children("*", "MeshInstance3D", true, false):
		if node is MeshInstance3D:
			var mesh_node := node as MeshInstance3D
			var n_str: String = String(mesh_node.name)
			if n_str.contains("Eye") or n_str.contains("Core") or n_str.contains("Led"):
				continue
			mesh_node.set_surface_override_material(0, void_mat)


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
