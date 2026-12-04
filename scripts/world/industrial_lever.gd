class_name IndustrialLever
extends Node3D

signal toggled(is_on: bool)

const COLOR_ON := Color("#00E676")
const COLOR_OFF := Color("#FF2A2A")

@export var is_on: bool = false
@export var controlled_lights: Array[NodePath] = []
@export var controlled_emissives: Array[NodePath] = []

var _led_material: StandardMaterial3D
var _controlled_fixtures: Array[Node] = []
var _emissive_materials: Array[StandardMaterial3D] = []
var _handle_tween: Tween
var _lever_top: Node3D
var _base_rot_x: float = 0.0
var _clunk_audio: AudioStreamPlayer3D = null

@onready var lever_model: Node3D = $LeverModel
@onready var status_fixture: Node3D = $StatusFixture
@onready var status_omni: OmniLight3D = $StatusOmni
@onready var interactable: Interactable = $Interactable


func _ready() -> void:
	_led_material = StandardMaterial3D.new()
	_led_material.albedo_color = COLOR_OFF
	_led_material.emission_enabled = true
	_led_material.emission = COLOR_OFF
	_led_material.emission_energy_multiplier = 2.6

	if is_instance_valid(lever_model):
		var found_top: Node = lever_model.find_child("Lever_Top", true, false)
		if found_top is Node3D:
			_lever_top = found_top as Node3D
			_base_rot_x = _lever_top.rotation_degrees.x
			if _lever_top is MeshInstance3D:
				var top_mesh := _lever_top as MeshInstance3D
				if top_mesh.get_surface_override_material_count() > 0:
					var handle_mat := StandardMaterial3D.new()
					handle_mat.albedo_color = Color("#F5B700")
					handle_mat.roughness = 0.48
					top_mesh.set_surface_override_material(0, handle_mat)

	if is_instance_valid(status_fixture):
		for child: Node in status_fixture.find_children("*", "MeshInstance3D", true, false):
			if child is MeshInstance3D:
				var mesh_node := child as MeshInstance3D
				if mesh_node.mesh == null:
					continue
				var surface_count: int = mesh_node.get_surface_override_material_count()
				if surface_count <= 0:
					continue
				var target_idx: int = surface_count - 1
				for i: int in range(surface_count):
					var base_mat: Material = mesh_node.mesh.surface_get_material(i)
					if base_mat != null and base_mat.resource_name == "Light":
						target_idx = i
						break
				mesh_node.set_surface_override_material(target_idx, _led_material)

	_controlled_fixtures.clear()
	_emissive_materials.clear()
	for path: NodePath in controlled_emissives:
		var node: Node = get_node_or_null(path)
		if node == null:
			continue
		if node.has_method("set_lit"):
			_controlled_fixtures.append(node)
		elif node is MeshInstance3D:
			var mesh_node := node as MeshInstance3D
			var mat: StandardMaterial3D = null
			if mesh_node.material_override is StandardMaterial3D:
				mat = (mesh_node.material_override as StandardMaterial3D).duplicate() as StandardMaterial3D
			else:
				var active_mat: Material = mesh_node.get_active_material(0)
				if active_mat is StandardMaterial3D:
					mat = (active_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
			if mat == null:
				mat = StandardMaterial3D.new()
				mat.albedo_color = Color("#E0F7FA")
				mat.emission = Color("#E0F7FA")
				mat.emission_energy_multiplier = 2.0
			mesh_node.material_override = mat
			_emissive_materials.append(mat)

	if is_instance_valid(interactable):
		interactable.interacted.connect(_on_interacted)

	_clunk_audio = AudioStreamPlayer3D.new()
	_clunk_audio.name = "ClunkAudio"
	_clunk_audio.max_distance = 12.0
	_clunk_audio.unit_size = 2.2
	_clunk_audio.volume_db = -4.0
	add_child(_clunk_audio)

	_apply_visual_state(false)


func _on_interacted(_interactor: Node3D) -> void:
	set_lever_state(not is_on, true)


func set_lever_state(active: bool, animate: bool = true) -> void:
	var changed: bool = (is_on != active)
	is_on = active
	_apply_visual_state(animate)
	if changed:
		if animate and is_inside_tree() and is_instance_valid(_clunk_audio):
			_clunk_audio.stream = DiegeticAudioSynth.get_heavy_lever_clunk(is_on)
			_clunk_audio.play()
		NoiseBus.emit_from(self, global_position, 7.0, 0.45, &"lever_toggle", self)
		toggled.emit(is_on)


func _apply_visual_state(animate: bool) -> void:
	var target_angle: float = _base_rot_x + (-25.0 if is_on else 25.0)
	if is_instance_valid(_lever_top):
		if animate and is_inside_tree():
			if is_instance_valid(_handle_tween):
				_handle_tween.kill()
			_handle_tween = create_tween()
			_handle_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			_handle_tween.tween_property(_lever_top, "rotation_degrees:x", target_angle, 0.18)
		else:
			_lever_top.rotation_degrees.x = target_angle

	var led_color: Color = COLOR_ON if is_on else COLOR_OFF
	if is_instance_valid(_led_material):
		_led_material.albedo_color = led_color
		_led_material.emission = led_color
	if is_instance_valid(status_omni):
		status_omni.light_color = led_color

	for path: NodePath in controlled_lights:
		var node: Node = get_node_or_null(path)
		if node is Light3D:
			(node as Light3D).visible = is_on

	for fixture: Node in _controlled_fixtures:
		if is_instance_valid(fixture):
			fixture.call("set_lit", is_on)

	for mat: StandardMaterial3D in _emissive_materials:
		if is_instance_valid(mat):
			mat.emission_enabled = is_on
