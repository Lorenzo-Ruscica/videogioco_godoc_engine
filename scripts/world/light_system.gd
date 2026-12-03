class_name LightSystem
extends Node3D

@export var min_tracked_range: float = 3.2

var _tracked_lights: Array[Light3D] = []


func _ready() -> void:
	add_to_group("light_system")
	refresh_lights()
	if get_tree() != null and not get_tree().node_added.is_connected(_on_scene_node_added):
		get_tree().node_added.connect(_on_scene_node_added)


func refresh_lights() -> void:
	_tracked_lights.clear()
	var root: Node = get_tree().current_scene if get_tree() != null else null
	if not is_instance_valid(root):
		return
	for node: Node in root.find_children("*", "Light3D", true, false):
		if node is Light3D:
			_register_light(node as Light3D)


func _on_scene_node_added(node: Node) -> void:
	if not is_inside_tree() or not is_instance_valid(node):
		return
	if node is Light3D:
		_register_light(node as Light3D)
	elif node.get_child_count() > 0:
		call_deferred("_scan_subtree_lights", node)


func _scan_subtree_lights(node: Node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree():
		return
	for child: Node in node.find_children("*", "Light3D", true, false):
		if child is Light3D:
			_register_light(child as Light3D)


func _register_light(light: Light3D) -> void:
	if not is_instance_valid(light) or _tracked_lights.has(light):
		return
	if _get_light_range(light) < min_tracked_range:
		return
	_tracked_lights.append(light)


func _get_light_range(light: Light3D) -> float:
	if light is OmniLight3D:
		return (light as OmniLight3D).omni_range
	if light is SpotLight3D:
		return (light as SpotLight3D).spot_range
	return 0.0


func get_light_exposure(world_pos: Vector3) -> float:
	return _compute_exposure(world_pos, false)


func get_spotlight_exposure(world_pos: Vector3) -> float:
	return _compute_exposure(world_pos, true)


func is_in_zero_darkness(world_pos: Vector3, threshold: float = 0.02) -> bool:
	return get_light_exposure(world_pos) < threshold


func is_hit_by_direct_light(world_pos: Vector3, threshold: float = 0.08) -> bool:
	return get_light_exposure(world_pos) >= threshold


func _compute_exposure(world_pos: Vector3, spotlights_only: bool) -> float:
	if not is_inside_tree():
		return 0.0
	var world_3d: World3D = get_world_3d()
	if world_3d == null:
		return 0.0
	var space_state: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	var total_exposure: float = 0.0

	var valid_lights: Array[Light3D] = []
	for light: Light3D in _tracked_lights:
		if not is_instance_valid(light):
			continue
		valid_lights.append(light)
		if not light.is_inside_tree() or not light.is_visible_in_tree() or light.light_energy <= 0.01:
			continue
		if spotlights_only and not (light is SpotLight3D):
			continue

		var light_pos: Vector3 = light.global_position
		var to_target: Vector3 = world_pos - light_pos
		var dist: float = to_target.length()
		var max_range: float = _get_light_range(light)
		if dist >= max_range:
			continue

		var dist_norm: float = clampf(dist / maxf(max_range, 0.01), 0.0, 1.0)
		var atten: float = pow(1.0 - dist_norm, 1.45)

		if light is SpotLight3D:
			var spot := light as SpotLight3D
			var forward: Vector3 = -spot.global_transform.basis.z.normalized()
			var dir: Vector3 = to_target / maxf(dist, 0.0001)
			var cos_theta: float = forward.dot(dir)
			var cos_limit: float = cos(deg_to_rad(spot.spot_angle))
			if cos_theta < cos_limit:
				continue
			var cone_t: float = clampf((cos_theta - cos_limit) / maxf(1.0 - cos_limit, 0.001), 0.0, 1.0)
			atten *= pow(cone_t, 0.65)

		if dist > 0.14:
			var query := PhysicsRayQueryParameters3D.create(light_pos, world_pos, 1)
			query.hit_from_inside = false
			var hit: Dictionary = space_state.intersect_ray(query)
			if not hit.is_empty():
				var hit_pos: Vector3 = hit["position"] as Vector3
				if hit_pos.distance_to(world_pos) > 0.18:
					continue

		total_exposure += atten * clampf(light.light_energy * 0.45, 0.0, 1.6)
		if total_exposure >= 1.5:
			return 1.5

	_tracked_lights = valid_lights
	return total_exposure
