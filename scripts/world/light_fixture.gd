class_name LightFixture
extends Node3D

@export var lamp_color: Color = Color("#FFD27D")
@export var emission_energy: float = 2.4
@export var lit_on_start: bool = true

var _light_materials: Array[StandardMaterial3D] = []


func _ready() -> void:
	_light_materials.clear()
	var meshes: Array[MeshInstance3D] = []
	for child: Node in find_children("*", "MeshInstance3D", true, false):
		if child is MeshInstance3D:
			meshes.append(child as MeshInstance3D)

	for mesh_node: MeshInstance3D in meshes:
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
		var mat := StandardMaterial3D.new()
		mat.albedo_color = lamp_color
		mat.emission = lamp_color
		mat.emission_energy_multiplier = emission_energy
		mat.emission_enabled = lit_on_start
		mesh_node.set_surface_override_material(target_idx, mat)
		_light_materials.append(mat)

	set_lit(lit_on_start)


func set_lit(active: bool) -> void:
	for mat: StandardMaterial3D in _light_materials:
		if is_instance_valid(mat):
			mat.emission_enabled = active
			mat.albedo_color = lamp_color if active else Color("#262B33")
