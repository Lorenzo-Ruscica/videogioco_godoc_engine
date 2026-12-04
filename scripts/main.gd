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
@onready var game_loop_manager: GameLoopManager = $GameLoopManager
@onready var network_manager: NetworkManager = $NetworkManager
@onready var voice_chat_manager: VoiceChatManager = $VoiceChatManager
@onready var soundscape_manager: IndustrialSoundscapeManager = $IndustrialSoundscapeManager
@onready var ui_manager: UIManager = $UIManager
@onready var steam_lobby_manager: SteamLobbyManager = $SteamLobbyManager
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
	if is_instance_valid(game_loop_manager):
		game_loop_manager.configure(self, entity_director, light_system, noise_bus, $Players)
	if is_instance_valid(network_manager):
		network_manager.configure(self, $Players, entities_root, facility_generator, game_loop_manager, voice_chat_manager)
	if is_instance_valid(soundscape_manager):
		soundscape_manager.configure($Players)
	if is_instance_valid(steam_lobby_manager):
		steam_lobby_manager.configure(network_manager)
	if is_instance_valid(ui_manager):
		ui_manager.configure(self, $Players, game_loop_manager, network_manager, voice_chat_manager)
	if is_instance_valid(facility_generator):
		facility_generator.next_round_lever_activated.connect(_on_next_round_lever_activated)
	if is_instance_valid(player):
		player.player_eliminated.connect(_on_player_eliminated)
		player.round_restart_requested.connect(_on_round_restart_requested)

	start_next_round()

	if get_tree() != null and not get_tree().node_added.is_connected(_on_scene_node_added):
		get_tree().node_added.connect(_on_scene_node_added)


func start_next_round() -> void:
	if is_instance_valid(network_manager) and network_manager.is_client_peer():
		return
	var next_round: int = current_round + 1
	var next_seed: int = 0
	if not use_random_seed_each_round and fixed_seed != 0:
		next_seed = fixed_seed
	else:
		var entropy := int(Time.get_unix_time_from_system()) * 131071 + Time.get_ticks_usec() + next_round * 65537
		var seeded_rng := RandomNumberGenerator.new()
		seeded_rng.seed = entropy
		next_seed = int(seeded_rng.randi_range(100000, 99999999))

	load_round_with_seed(next_round, next_seed)
	if is_instance_valid(network_manager):
		var ext_cnt: int = game_loop_manager.completed_extractions if is_instance_valid(game_loop_manager) else 0
		network_manager.on_host_round_loaded(current_round, current_seed, ext_cnt)


func load_round_with_seed(round_num: int, round_seed: int) -> void:
	current_round = round_num
	current_seed = round_seed

	_is_generating_round = true
	if is_instance_valid(entity_director):
		entity_director.clear_entities()

	var players_node: Node = get_node_or_null("Players")
	if players_node != null:
		for ch: Node in players_node.get_children():
			if ch is PlayerController:
				(ch as PlayerController).clear_and_free_held_item()

	var summary: Dictionary = {}
	if is_instance_valid(facility_generator):
		summary = facility_generator.generate_facility(current_seed, facility_geometry, electrical_root, props_root)

	var nav_stats: Dictionary = {}
	if is_instance_valid(facility_navigator) and is_instance_valid(facility_generator):
		nav_stats = facility_navigator.rebuild_from_layout(facility_generator.last_layout)

	var first_spawn_pos := Vector3.ZERO
	if players_node != null and is_instance_valid(facility_generator):
		var slot_fallback: int = 0
		for ch: Node in players_node.get_children():
			if ch is PlayerController:
				var pc := ch as PlayerController
				var s_idx: int = pc.player_slot if pc.player_slot >= 0 else slot_fallback
				var spawn_xform: Transform3D = facility_generator.get_player_spawn_transform(s_idx)
				if slot_fallback == 0:
					first_spawn_pos = spawn_xform.origin
				pc.respawn_for_new_round(spawn_xform)
				slot_fallback += 1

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
		var crew_count: int = maxi(1, players_node.get_child_count() if players_node != null else 1)
		entity_director.spawn_round_entities(current_seed, first_spawn_pos, current_round, crew_count)
	if is_instance_valid(game_loop_manager):
		game_loop_manager.begin_round(current_round)
	if is_instance_valid(network_manager):
		network_manager.on_round_loaded()

	print("=== Round %d | Seed: %d | MacroCells: %d (~%d m2) | Rooms: %d | NavPolys: %d ===" % [
		current_round,
		current_seed,
		int(summary.get("macro_cells", 0)),
		int(summary.get("area_m2", 0)),
		int(summary.get("room_count", 0)),
		int(nav_stats.get("polygons", 0)),
	])


func _on_next_round_lever_activated() -> void:
	if is_instance_valid(game_loop_manager):
		game_loop_manager.on_departure_console_activated()
	else:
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
	if SKIP_MESH_NAMES.has(mesh_node.name) or mesh_node.has_meta("dynamic_emissive"):
		return

	if mesh_node.material_override is StandardMaterial3D and not _is_inside_light_fixture(mesh_node):
		var std_override := mesh_node.material_override as StandardMaterial3D
		if not std_override.emission_enabled and std_override.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
			mesh_node.material_override = _get_or_create_toon_material(std_override)

	var count: int = mesh_node.get_surface_override_material_count()
	for i: int in range(count):
		var override_mat: Material = mesh_node.get_surface_override_material(i)
		if override_mat != null:
			if override_mat is StandardMaterial3D and not _is_inside_light_fixture(mesh_node):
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
	toon_mat.set_shader_parameter("use_detail_tex", true)
	toon_mat.set_shader_parameter("detail_tex", ProceduralSurfaceDetail.get_industrial_grain_texture())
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
