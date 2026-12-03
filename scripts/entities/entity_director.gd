class_name EntityDirector
extends Node3D

const OMBRA_SCENE: PackedScene = preload("res://scenes/entities/ombra_statica.tscn")
const MANGIACAVI_SCENE: PackedScene = preload("res://scenes/entities/mangiacavi.tscn")
const PARASSITA_SCENE: PackedScene = preload("res://scenes/entities/parassita_radio.tscn")
const SOVRACCARICO_SCENE: PackedScene = preload("res://scenes/entities/sovraccarico_anomaly.tscn")

@export var frenzy_mode: bool = false
@export var min_spawn_distance: float = 16.0

var _entities_root: Node3D = null
var _navigator: FacilityNavigator = null
var _light_system: LightSystem = null
var _noise_bus: NoiseBus = null
var _overload_scan_timer: float = 0.0
var _spawn_token: int = 0


func configure(
	entities_root: Node3D,
	navigator: FacilityNavigator,
	light_system: LightSystem,
	noise_bus: NoiseBus
) -> void:
	_entities_root = entities_root
	_navigator = navigator
	_light_system = light_system
	_noise_bus = noise_bus


func clear_entities() -> void:
	_spawn_token += 1
	if not is_instance_valid(_entities_root):
		return
	var children: Array[Node] = _entities_root.get_children()
	for child: Node in children:
		_entities_root.remove_child(child)
		child.free()


func set_frenzy_mode(active: bool) -> void:
	frenzy_mode = active
	if not is_instance_valid(_entities_root):
		return
	for child: Node in _entities_root.get_children():
		if child is DarkEntityBase:
			(child as DarkEntityBase).frenzy_mode = active


func spawn_round_entities(seed_value: int, player_spawn_pos: Vector3) -> void:
	_spawn_token += 1
	var token: int = _spawn_token
	await get_tree().physics_frame
	if token != _spawn_token or not is_inside_tree():
		return
	if not is_instance_valid(_entities_root) or not is_instance_valid(_navigator) or not is_instance_valid(_light_system):
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 911
	var dark_spots: Array[Vector3] = _navigator.pick_dark_cells(_light_system, player_spawn_pos, min_spawn_distance, rng)
	if dark_spots.is_empty():
		print("Phase 4 EntityDirector | Warning: no dark spawn cells found.")
		return

	var plan_scenes: Array[PackedScene] = [
		OMBRA_SCENE,
		OMBRA_SCENE,
		MANGIACAVI_SCENE,
		MANGIACAVI_SCENE,
		PARASSITA_SCENE,
	]

	var spawned_count: int = 0
	for idx: int in range(plan_scenes.size()):
		var pos: Vector3 = dark_spots[idx % dark_spots.size()]
		var ent := plan_scenes[idx].instantiate() as DarkEntityBase
		ent.frenzy_mode = frenzy_mode
		ent.position = pos
		_entities_root.add_child(ent)
		spawned_count += 1

	var first_exp: float = _light_system.get_light_exposure(dark_spots[0] + Vector3(0.0, 1.0, 0.0))
	print("Phase 4 EntityDirector | Spawned %d dark entities (frenzy=%s, sample_light_exp=%.2f, zero_dark_cells=%d)" % [
		spawned_count,
		str(frenzy_mode),
		first_exp,
		dark_spots.size(),
	])


func _process(delta: float) -> void:
	_overload_scan_timer += delta
	if _overload_scan_timer < 0.25:
		return
	_overload_scan_timer = 0.0
	_check_high_voltage_overloads()


func _check_high_voltage_overloads() -> void:
	if not is_inside_tree() or get_tree() == null or not is_instance_valid(_entities_root):
		return
	for c_node: Node in get_tree().get_nodes_in_group("power_cables"):
		if not (c_node is PowerCable):
			continue
		var cable := c_node as PowerCable
		if not cable.is_energized or cable.has_active_overload:
			continue
		if not is_instance_valid(cable.plug_a) or not is_instance_valid(cable.plug_b):
			continue
		var sock_a: PowerSocket = cable.plug_a.attached_socket
		var sock_b: PowerSocket = cable.plug_b.attached_socket
		if not is_instance_valid(sock_a) or not is_instance_valid(sock_b):
			continue

		if sock_a.role == PowerSocket.Role.OUTPUT and sock_b.role == PowerSocket.Role.OUTPUT:
			var start_from_b: bool = sock_b.owner_device is PowerGenerator and not (sock_a.owner_device is PowerGenerator)
			var tgt: Node = sock_a.owner_device if start_from_b else sock_b.owner_device
			_spawn_overload(cable, tgt, start_from_b)
			continue

		if sock_a.is_high_voltage and sock_b.role == PowerSocket.Role.INPUT:
			if _is_incompatible_hv_target(sock_b.owner_device):
				_spawn_overload(cable, sock_b.owner_device, false)
				continue

		if sock_b.is_high_voltage and sock_a.role == PowerSocket.Role.INPUT:
			if _is_incompatible_hv_target(sock_a.owner_device):
				_spawn_overload(cable, sock_a.owner_device, true)
				continue


func _is_incompatible_hv_target(device: Node) -> bool:
	if device is PowerStrip:
		return true
	if device is PowerConsumer:
		return not (device as PowerConsumer).accepts_high_voltage
	return false


func _spawn_overload(cable: PowerCable, target_dev: Node, start_at_b: bool) -> void:
	if not is_instance_valid(_entities_root):
		return
	var surge := SOVRACCARICO_SCENE.instantiate() as SovraccaricoAnomaly
	surge.target_cable = cable
	surge.target_device = target_dev
	surge.start_at_b = start_at_b
	_entities_root.add_child(surge)
	print("OVERLOAD ANOMALY triggered on %s!" % cable.name)
