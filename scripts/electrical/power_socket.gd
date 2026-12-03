class_name PowerSocket
extends Node3D

enum Role {
	OUTPUT,
	INPUT,
}

@warning_ignore("unused_signal")
signal connection_changed()

@export var role: Role = Role.OUTPUT
@export var socket_label: String = "socket"
@export var is_high_voltage: bool = false

var attached_plug: Node3D = null
var is_powered: bool = false
var owner_device: Node = null

@onready var plug_mount: Marker3D = $PlugMount
@onready var status_led: LightFixture = $StatusLed
@onready var interactable: Interactable = $Interactable


func _ready() -> void:
	add_to_group("power_sockets")
	if is_instance_valid(interactable):
		interactable.interacted.connect(_on_interacted)
	if is_high_voltage and is_instance_valid(status_led):
		status_led.lamp_color = Color("#FF1744")
	set_powered_state(false)


func set_powered_state(powered: bool) -> void:
	is_powered = powered
	if is_instance_valid(status_led):
		status_led.set_lit(powered)


func _on_interacted(interactor: Node3D) -> void:
	if attached_plug != null:
		return
	if interactor is PlayerController:
		var pc := interactor as PlayerController
		if is_instance_valid(pc.held_item) and pc.held_item.has_method("attach_to_socket"):
			pc.held_item.call("attach_to_socket", self)
