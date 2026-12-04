class_name WaterPuddle
extends Area3D

const PUDDLE_SHADER: Shader = preload("res://assets/shaders/cw_stylized_puddle.gdshader")

@export var puddle_radius: float = 1.65

var is_electrified: bool = false
var _player_cooldowns: Dictionary = {}
var _puddle_shader_mat: ShaderMaterial = null
var _arc_audio: AudioStreamPlayer3D = null

@onready var puddle_mesh: MeshInstance3D = $PuddleMesh
@onready var arc_sparks: GPUParticles3D = $ArcSparks
@onready var arc_light: OmniLight3D = $ArcLight


func _ready() -> void:
	collision_layer = 16
	collision_mask = 2
	monitoring = true
	monitorable = false
	add_to_group("water_puddles")
	_build_puddle_mesh()
	_arc_audio = AudioStreamPlayer3D.new()
	_arc_audio.name = "PuddleArcAudio"
	_arc_audio.stream = DiegeticAudioSynth.get_electric_arc_sizzle_loop()
	_arc_audio.max_distance = 11.0
	_arc_audio.unit_size = 2.0
	_arc_audio.volume_db = -7.0
	add_child(_arc_audio)
	_set_electrified_visuals(false)


func _build_puddle_mesh() -> void:
	if not is_instance_valid(puddle_mesh):
		return
	var segs: int = 28
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var indices := PackedInt32Array()

	verts.append(Vector3(0.0, 0.018, 0.0))
	norms.append(Vector3.UP)

	for i: int in range(segs):
		var a: float = TAU * float(i) / float(segs)
		var r: float = puddle_radius * (0.82 + 0.16 * sin(a * 3.0) + 0.08 * cos(a * 5.0))
		verts.append(Vector3(cos(a) * r, 0.018, sin(a) * r))
		norms.append(Vector3.UP)

	for i: int in range(segs):
		var next_i: int = (i + 1) % segs
		indices.append(0)
		indices.append(1 + next_i)
		indices.append(1 + i)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = indices

	var arr_mesh := ArrayMesh.new()
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	_puddle_shader_mat = ShaderMaterial.new()
	_puddle_shader_mat.shader = PUDDLE_SHADER
	_puddle_shader_mat.set_shader_parameter("ripple_tex", ProceduralSurfaceDetail.get_water_ripple_texture())
	_puddle_shader_mat.set_shader_parameter("electrified", 0.0)
	puddle_mesh.mesh = arr_mesh
	puddle_mesh.material_override = _puddle_shader_mat


func _physics_process(delta: float) -> void:
	for p: Variant in _player_cooldowns.keys():
		_player_cooldowns[p] = float(_player_cooldowns[p]) - delta
		if float(_player_cooldowns[p]) <= 0.0:
			_player_cooldowns.erase(p)

	var energized_touch: bool = false
	for cable_node: Node in get_tree().get_nodes_in_group("power_cables"):
		if cable_node is PowerCable:
			var cable := cable_node as PowerCable
			if cable.is_damaged and cable.is_energized:
				var dpos: Vector3 = cable.get_damaged_world_position()
				var flat_dist: float = Vector2(dpos.x - global_position.x, dpos.z - global_position.z).length()
				if flat_dist <= puddle_radius + 0.40 and dpos.y < 0.65:
					energized_touch = true
					break

	if energized_touch != is_electrified:
		is_electrified = energized_touch
		_set_electrified_visuals(is_electrified)

	if is_electrified:
		if is_instance_valid(arc_light):
			var t: float = float(Time.get_ticks_msec()) * 0.05
			arc_light.light_energy = 1.4 + 1.1 * absf(sin(t))
		for body: Node3D in get_overlapping_bodies():
			if body is PlayerController and not _player_cooldowns.has(body):
				var pc := body as PlayerController
				_player_cooldowns[pc] = 3.5
				var away: Vector3 = (pc.global_position - global_position)
				away.y = 0.0
				away = away.normalized() if away.length_squared() > 0.001 else Vector3.BACK
				pc.apply_stun(3.0, away * 3.2 + Vector3.UP * 1.8)


func _set_electrified_visuals(active: bool) -> void:
	if is_instance_valid(_puddle_shader_mat):
		_puddle_shader_mat.set_shader_parameter("electrified", 1.0 if active else 0.0)
	if is_instance_valid(arc_sparks):
		arc_sparks.emitting = active
	if is_instance_valid(arc_light):
		arc_light.visible = active
	if is_instance_valid(_arc_audio) and is_inside_tree():
		if active and not _arc_audio.playing:
			_arc_audio.play()
		elif not active and _arc_audio.playing:
			_arc_audio.stop()
