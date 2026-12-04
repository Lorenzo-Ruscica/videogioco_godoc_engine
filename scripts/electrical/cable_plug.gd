class_name CablePlug
extends PickupItem

signal socket_state_changed()

var parent_cable: Node3D = null
var attached_socket: PowerSocket = null
var _plug_audio: AudioStreamPlayer3D = null

@onready var cable_anchor: Marker3D = $CableAnchor


func _ready() -> void:
	super._ready()
	add_to_group("cable_plugs")
	_plug_audio = AudioStreamPlayer3D.new()
	_plug_audio.name = "PlugAudio"
	_plug_audio.max_distance = 10.0
	_plug_audio.unit_size = 2.0
	_plug_audio.volume_db = -5.0
	add_child(_plug_audio)


func get_cable_anchor_pos() -> Vector3:
	if is_instance_valid(cable_anchor):
		return cable_anchor.global_position
	return global_position


func _on_interacted(interactor: Node3D) -> void:
	if attached_socket != null:
		detach_from_socket(Vector3.ZERO)
		if interactor is PlayerController and (interactor as PlayerController).held_item == null:
			(interactor as PlayerController).equip_item(self)
		return
	super._on_interacted(interactor)


func attach_to_socket(socket: PowerSocket) -> void:
	if not is_instance_valid(socket) or socket.attached_plug != null:
		return
	if is_instance_valid(holder) and holder.has_method("clear_held_item_if"):
		holder.call("clear_held_item_if", self)
	holder = null
	attached_socket = socket
	socket.attached_plug = self
	if is_instance_valid(socket.interactable):
		socket.interactable.interaction_enabled = false

	freeze = true
	collision_layer = 0
	collision_mask = 0
	reparent(socket.plug_mount, false)
	position = Vector3.ZERO
	rotation = Vector3.ZERO

	if is_instance_valid(interactable):
		interactable.set_highlighted(false)
		interactable.interaction_enabled = true

	if is_instance_valid(_plug_audio) and is_inside_tree():
		_plug_audio.stream = DiegeticAudioSynth.get_plug_socket_thunk(true, socket.is_powered)
		_plug_audio.play()
	socket.connection_changed.emit()
	socket_state_changed.emit()


func detach_from_socket(pop_impulse: Vector3 = Vector3.ZERO) -> void:
	if attached_socket == null:
		return
	var old_socket: PowerSocket = attached_socket
	var world_xform: Transform3D = global_transform
	attached_socket = null
	old_socket.attached_plug = null
	if is_instance_valid(old_socket.interactable):
		old_socket.interactable.interaction_enabled = true

	var world_root: Node3D = get_tree().current_scene.get_node_or_null("Props") as Node3D
	if world_root == null:
		world_root = get_tree().current_scene as Node3D
	reparent(world_root, true)
	global_transform = world_xform
	collision_layer = 8
	collision_mask = 1 | 2 | 8
	freeze = false
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	if pop_impulse.length_squared() > 0.001:
		apply_central_impulse(pop_impulse)

	if is_instance_valid(interactable):
		interactable.interaction_enabled = true

	if is_instance_valid(_plug_audio) and is_inside_tree():
		_plug_audio.stream = DiegeticAudioSynth.get_plug_socket_thunk(false, false)
		_plug_audio.play()
	old_socket.connection_changed.emit()
	socket_state_changed.emit()
