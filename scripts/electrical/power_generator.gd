class_name PowerGenerator
extends Node3D

signal state_changed()

@export var max_watts: float = 2000.0
@export var overload_trip_seconds: float = 2.5

var current_watts: float = 0.0
var breaker_closed: bool = true
var breaker_tripped: bool = false
var _overload_timer: float = 0.0

@onready var breaker_lever: IndustrialLever = $BreakerLever
@onready var watt_gauge: WattGauge3D = $WattGauge
@onready var output_socket_a: PowerSocket = $OutputSocketA
@onready var output_socket_b: PowerSocket = $OutputSocketB
@onready var high_voltage_socket: PowerSocket = get_node_or_null("HighVoltageSocket") as PowerSocket


func _ready() -> void:
	add_to_group("power_generators")
	for sock: PowerSocket in get_output_sockets():
		sock.owner_device = self
	if is_instance_valid(breaker_lever):
		breaker_lever.set_lever_state(breaker_closed, false)
		breaker_lever.toggled.connect(_on_breaker_toggled)
	_update_gauge()


func _process(delta: float) -> void:
	if breaker_closed and current_watts > max_watts:
		_overload_timer += delta
		if _overload_timer >= overload_trip_seconds:
			breaker_tripped = true
			breaker_closed = false
			current_watts = 0.0
			_overload_timer = 0.0
			if is_instance_valid(breaker_lever):
				breaker_lever.set_lever_state(false, true)
			NoiseBus.emit_from(self, global_position, 20.0, 1.0, &"breaker_trip", self)
			print("OVERLOAD! Salvavita tripped — blackout!")
			state_changed.emit()
	else:
		_overload_timer = maxf(0.0, _overload_timer - delta * 2.0)

	_update_gauge()


func get_output_sockets() -> Array[PowerSocket]:
	var list: Array[PowerSocket] = []
	if is_instance_valid(output_socket_a):
		list.append(output_socket_a)
	if is_instance_valid(output_socket_b):
		list.append(output_socket_b)
	if is_instance_valid(high_voltage_socket):
		list.append(high_voltage_socket)
	return list


func set_current_watts(watts: float) -> void:
	current_watts = watts
	_update_gauge()


func _update_gauge() -> void:
	if is_instance_valid(watt_gauge):
		watt_gauge.set_reading(current_watts, max_watts, not breaker_closed)


func _on_breaker_toggled(active: bool) -> void:
	breaker_closed = active
	if active:
		breaker_tripped = false
		_overload_timer = 0.0
	else:
		current_watts = 0.0
	_update_gauge()
	state_changed.emit()
