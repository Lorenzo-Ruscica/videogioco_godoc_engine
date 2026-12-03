extends Node3D

const CW_TOON_SHADER: Shader = preload("res://assets/shaders/cw_toon_surface.gdshader")
const SKIP_MESH_NAMES: Array[StringName] = [
	&"OutlinePostQuad",
	&"CableMesh",
	&"PuddleMesh",
	&"BatteryLed1",
	&"BatteryLed2",
	&"BatteryLed3",
	&"StatusLedMesh",
]

@export var use_random_seed_each_round: bool = true
@export var fixed_seed: int = 0

@onready var player: PlayerController = $Players/Player
@onready var facility_generator: ProceduralFacilityGenerator = $ProceduralFacilityGenerator
@onready var facility_geometry: Node3D = $FacilityGeometry
@onready var power_grid_manager: PowerGridManager = $PowerGridManager
@onready var light_system: LightSystem = $LightSystem
@onready var noise_bus: NoiseBus = $NoiseBus
@onready var facility_navigator: FacilityNavigator = $NavigationRegion3D
@onready var entity_director: EntityDirector = $EntityDirector
@onready var entities_root: Node3D = $Entities
@onready var electrical_root: Node3D = $Electrical
@onready var props_root: Node3D = $Props

var current_round: int = 0
var current_seed: int = 0

var _toon_material_cache: Dictionary = {}
var _is_generating_round: bool = false


func _ready() -> void:
	if is_instance_valid(entity_director):
		entity_director.configure(entities_root, facility_navigator, light_system, noise_bus)
	if is_instance_valid(facility_generator):
		facility_generator.next_round_lever_activated.connect(_on_next_round_lever_activated)
	if is_instance_valid(player):
		player.player_eliminated.connect(_on_player_eliminated)
		player.round_restart_requested.connect(_on_round_restart_requested)

	start_next_round()

	if get_tree() != null and not get_tree().node_added.is_connected(_on_scene_node_added):
		get_tree().node_added.connect(_on_scene_node_added)


func start_next_round() -> void:
	current_round += 1
	if not use_random_seed_each_round and fixed_seed != 0:
		current_seed = fixed_seed
	else:
		var entropy := int(Time.get_unix_time_from_system()) * 131071 + Time.get_ticks_usec() + current_round * 65537
		var seeded_rng := RandomNumberGenerator.new()
		seeded_rng.seed = entropy
		current_seed = int(seeded_rng.randi_range(100000, 99999999))

	_is_generating_round = true
	if is_instance_valid(entity_director):
		entity_director.clear_entities()
	if is_instance_valid(player):
		player.clear_and_free_held_item()

	var summary: Dictionary = {}
	if is_instance_valid(facility_generator):
		summary = facility_generator.generate_facility(current_seed, facility_geometry, electrical_root, props_root)

	var nav_stats: Dictionary = {}
	if is_instance_valid(facility_navigator) and is_instance_valid(facility_generator):
		nav_stats = facility_navigator.rebuild_from_layout(facility_generator.last_layout)

	var spawn_xform := Transform3D.IDENTITY
	if is_instance_valid(player) and is_instance_valid(facility_generator):
		spawn_xform = facility_generator.get_player_spawn_transform(0)
		player.respawn_for_new_round(spawn_xform)

	_apply_stylized_toon_materials(self)
	_is_generating_round = false

	if is_instance_valid(power_grid_manager):
		power_grid_manager.call_deferred("rewire_and_recompute")
	if is_instance_valid(noise_bus):
		noise_bus.clear_events()
	if is_instance_valid(light_system):
		light_system.refresh_lights()
		call_deferred("_verify_phase3_sensors")
	if is_instance_valid(entity_director):
		entity_director.spawn_round_entities(current_seed, spawn_xform.origin)

	print("=== Round %d | Seed: %d | MacroCells: %d (~%d m2) | Rooms: %d | NavPolys: %d ===" % [
		current_round,
		current_seed,
		int(summary.get("macro_cells", 0)),
		int(summary.get("area_m2", 0)),
		int(summary.get("room_count", 0)),
		int(nav_stats.get("polygons", 0)),
	])


func _on_next_round_lever_activated() -> void:
	start_next_round()


func _on_round_restart_requested(_requester: PlayerController) -> void:
	start_next_round()


func _on_scene_node_added(node: Node) -> void:
	if _is_generating_round or not is_inside_tree() or not is_instance_valid(node):
		return
	if node == self or is_ancestor_of(node):
		call_deferred("_apply_stylized_toon_materials", node)


func _apply_stylized_toon_materials(root: Node) -> void:
	if not is_instance_valid(root):
		return
	if root is MeshInstance3D:
		_stylize_mesh_instance(root as MeshInstance3D)
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		if node is MeshInstance3D:
			_stylize_mesh_instance(node as MeshInstance3D)


func _stylize_mesh_instance(mesh_node: MeshInstance3D) -> void:
	if not is_instance_valid(mesh_node) or mesh_node.mesh == null:
		return
	if SKIP_MESH_NAMES.has(mesh_node.name):
		return

	if mesh_node.material_override is StandardMaterial3D and not _is_inside_light_fixture(mesh_node):
		var std_override := mesh_node.material_override as StandardMaterial3D
		if not std_override.emission_enabled and std_override.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
			mesh_node.material_override = _get_or_create_toon_material(std_override)

	var count: int = mesh_node.get_surface_override_material_count()
	for i: int in range(count):
		var override_mat: Material = mesh_node.get_surface_override_material(i)
		if override_mat != null:
			if override_mat is StandardMaterial3D:
				var std_ov := override_mat as StandardMaterial3D
				if not std_ov.emission_enabled and std_ov.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
					mesh_node.set_surface_override_material(i, _get_or_create_toon_material(std_ov))
			continue
		var base_mat: Material = mesh_node.mesh.surface_get_material(i)
		if not (base_mat is StandardMaterial3D):
			continue
		var std := base_mat as StandardMaterial3D
		if std.emission_enabled or std.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			continue
		mesh_node.set_surface_override_material(i, _get_or_create_toon_material(std))


func _get_or_create_toon_material(std: StandardMaterial3D) -> ShaderMaterial:
	if _toon_material_cache.has(std):
		return _toon_material_cache[std] as ShaderMaterial

	var toon_mat := ShaderMaterial.new()
	toon_mat.shader = CW_TOON_SHADER
	toon_mat.set_shader_parameter("albedo_color", std.albedo_color)
	toon_mat.set_shader_parameter("use_vertex_color", std.vertex_color_use_as_albedo)
	if std.albedo_texture != null:
		toon_mat.set_shader_parameter("use_albedo_tex", true)
		toon_mat.set_shader_parameter("albedo_tex", std.albedo_texture)
	else:
		toon_mat.set_shader_parameter("use_albedo_tex", false)
	_toon_material_cache[std] = toon_mat
	return toon_mat


func _is_inside_light_fixture(node: Node) -> bool:
	var cur: Node = node.get_parent()
	while cur != null:
		if cur is LightFixture:
			return true
		cur = cur.get_parent()
	return false


func _on_player_eliminated(eliminated_player: PlayerController) -> void:
	print("Round status: %s eliminated — press R for new procedural round." % eliminated_player.name)


func _verify_phase3_sensors() -> void:
	await get_tree().physics_frame
	if not is_instance_valid(light_system) or not is_instance_valid(player):
		return
	var spawn_probe: Vector3 = player.global_position + Vector3(0.0, 1.0, 0.0)
	var corridor_probe := Vector3(0.0, 1.0, -7.0)
	var spawn_exp: float = light_system.get_light_exposure(spawn_probe)
	var corr_exp: float = light_system.get_light_exposure(corridor_probe)
	print("Phase 3 LightSystem check | SpawnBay exp=%.2f (dark=%s) | DarkCorridor exp=%.2f (dark=%s)" % [
		spawn_exp,
		str(light_system.is_in_zero_darkness(spawn_probe)),
		corr_exp,
		str(light_system.is_in_zero_darkness(corridor_probe)),
	])
