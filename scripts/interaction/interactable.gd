class_name Interactable
extends Area3D

signal interacted(interactor: Node3D)
signal hold_completed(interactor: Node3D)
signal hold_progress_changed(ratio: float)

@export var interaction_enabled: bool = true:
	set(value):
		interaction_enabled = value
		if not interaction_enabled:
			set_highlighted(false)
@export var hold_duration: float = 0.0
@export var highlight_meshes: Array[NodePath] = []

var _highlight_material: StandardMaterial3D
var _resolved_meshes: Array[MeshInstance3D] = []


func _ready() -> void:
	collision_layer = 4
	collision_mask = 0
	monitoring = false
	monitorable = true

	_highlight_material = StandardMaterial3D.new()
	_highlight_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_highlight_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_highlight_material.albedo_color = Color(1.0, 0.85, 0.35, 0.14)
	_highlight_material.emission_enabled = true
	_highlight_material.emission = Color(1.0, 0.82, 0.31)
	_highlight_material.emission_energy_multiplier = 0.6

	_resolved_meshes.clear()
	for mesh_path: NodePath in highlight_meshes:
		var node: Node = get_node_or_null(mesh_path)
		if node == null:
			continue
		if node is MeshInstance3D:
			_resolved_meshes.append(node as MeshInstance3D)
		for child: Node in node.find_children("*", "MeshInstance3D", true, false):
			if child is MeshInstance3D and not _resolved_meshes.has(child):
				_resolved_meshes.append(child as MeshInstance3D)


func can_interact() -> bool:
	return interaction_enabled


func trigger_instant(interactor: Node3D) -> void:
	if not interaction_enabled:
		return
	interacted.emit(interactor)


func complete_hold(interactor: Node3D) -> void:
	if not interaction_enabled:
		return
	hold_completed.emit(interactor)


func set_hold_progress(ratio: float) -> void:
	hold_progress_changed.emit(clampf(ratio, 0.0, 1.0))


func set_highlighted(active: bool) -> void:
	var show_highlight: bool = active and interaction_enabled
	for mesh: MeshInstance3D in _resolved_meshes:
		if is_instance_valid(mesh):
			mesh.material_overlay = _highlight_material if show_highlight else null
