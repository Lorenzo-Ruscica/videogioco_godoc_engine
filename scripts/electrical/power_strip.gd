class_name PowerStrip
extends PickupItem

@onready var input_socket: PowerSocket = $InputSocket
@onready var output_socket_1: PowerSocket = $OutputSocket1
@onready var output_socket_2: PowerSocket = $OutputSocket2
@onready var output_socket_3: PowerSocket = $OutputSocket3


func _ready() -> void:
	super._ready()
	add_to_group("power_strips")
	for sock: PowerSocket in _all_sockets():
		sock.owner_device = self


func _all_sockets() -> Array[PowerSocket]:
	var result: Array[PowerSocket] = []
	for s: PowerSocket in [input_socket, output_socket_1, output_socket_2, output_socket_3]:
		if is_instance_valid(s):
			result.append(s)
	return result


func get_input_socket() -> PowerSocket:
	return input_socket


func get_output_sockets() -> Array[PowerSocket]:
	var result: Array[PowerSocket] = []
	for s: PowerSocket in [output_socket_1, output_socket_2, output_socket_3]:
		if is_instance_valid(s):
			result.append(s)
	return result
