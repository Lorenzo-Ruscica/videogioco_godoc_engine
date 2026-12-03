class_name PickupItem
extends RigidBody3D

@export var item_id: String = "item"
@export var grip_position: Vector3 = Vector3.ZERO
@export var grip_rotation_degrees: Vector3 = Vector3.ZERO

var holder: Node3D = null

@onready var interactable: Interactable = $Interactable


func _ready() -> void:
	collision_layer = 8
	collision_mask = 1 | 2 | 8
	if is_instance_valid(interactable):
		interactable.interacted.connect(_on_interacted)


func _on_interacted(interactor: Node3D) -> void:
	if holder != null:
		return
	if is_instance_valid(interactor) and interactor.has_method("equip_item"):
		interactor.equip_item(self)


func on_picked_up(new_holder: Node3D, hand_socket: Node3D) -> void:
	holder = new_holder
	if is_instance_valid(interactable):
		interactable.set_highlighted(false)
		interactable.interaction_enabled = false
	freeze = true
	collision_layer = 0
	collision_mask = 0
	reparent(hand_socket, false)
	position = grip_position
	rotation_degrees = grip_rotation_degrees


func on_dropped(world_parent: Node3D, drop_transform: Transform3D, throw_impulse: Vector3) -> void:
	set_primary_held(false)
	set_alt_held(false)
	set_ptt_held(false)
	holder = null
	reparent(world_parent, true)
	global_transform = drop_transform
	collision_layer = 8
	collision_mask = 1 | 2 | 8
	freeze = false
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	if throw_impulse.length_squared() > 0.0001:
		apply_central_impulse(throw_impulse)
	if throw_impulse.length() > 2.5:
		NoiseBus.emit_from(self, drop_transform.origin, 6.5, 0.45, &"item_throw", null)
	if is_instance_valid(interactable):
		interactable.interaction_enabled = true


func use_primary() -> void:
	pass


func set_primary_held(_pressed: bool) -> void:
	pass


func use_alt() -> void:
	pass


func set_alt_held(_pressed: bool) -> void:
	pass


func set_ptt_held(_pressed: bool) -> void:
	pass


func use_secondary() -> void:
	pass
