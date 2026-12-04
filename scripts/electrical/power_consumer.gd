class_name PowerConsumer
extends Node3D

signal consumer_changed()
signal power_state_changed(powered: bool)

@export var consumer_name: String = "Substation"
@export var watt_draw: float = 900.0
@export var requires_fuse: bool = false
@export var accepts_high_voltage: bool = false
@export var switch_starts_on: bool = true
@export var locked_online: bool = false
@export var controlled_lights: Array[NodePath] = []
@export var controlled_emissives: Array[NodePath] = []

var is_powered: bool = false
var is_flickering: bool = false
var direct_lights: Array[Light3D] = []
var direct_emissives: Array[Node] = []

var _switch_on: bool = true
var _base_energies: Dictionary = {}
var _resolved_lights: Array[Light3D] = []
var _resolved_emissives: Array[Node] = []
var _output_sockets: Array[PowerSocket] = []
var _cabinet_hum_audio: AudioStreamPlayer3D = null
var _relay_audio: AudioStreamPlayer3D = null

@onready var input_socket: PowerSocket = get_node_or_null("InputSocket") as PowerSocket
@onready var fuse_socket: FuseSocket = get_node_or_null("FuseSocket") as FuseSocket
@onready var local_lever: IndustrialLever = get_node_or_null("LocalLever") as IndustrialLever


func _ready() -> void:
	add_to_group("power_consumers")
	_switch_on = switch_starts_on

	_output_sockets.clear()
	for child: Node in get_children():
		if child is PowerSocket:
			var sock := child as PowerSocket
			sock.owner_device = self
			if sock.role == PowerSocket.Role.INPUT and input_socket == null:
				input_socket = sock
			elif sock.role == PowerSocket.Role.OUTPUT:
				_output_sockets.append(sock)
		elif child is FuseSocket and fuse_socket == null:
			fuse_socket = child as FuseSocket
		elif child is IndustrialLever and local_lever == null:
			local_lever = child as IndustrialLever

	if is_instance_valid(input_socket):
		input_socket.owner_device = self
	if is_instance_valid(fuse_socket):
		fuse_socket.fuse_changed.connect(_on_local_changed)
	if is_instance_valid(local_lever):
		local_lever.set_lever_state(_switch_on, false)
		local_lever.toggled.connect(_on_lever_toggled)

	for path: NodePath in controlled_lights:
		var node: Node = get_node_or_null(path)
		if node is Light3D:
			register_light(node as Light3D)
	for l: Light3D in direct_lights:
		register_light(l)

	for path: NodePath in controlled_emissives:
		var node: Node = get_node_or_null(path)
		if node != null:
			register_emissive(node)
	for em: Node in direct_emissives:
		register_emissive(em)

	_ensure_audio_players()
	set_powered_state(false, false)


func _ensure_audio_players() -> void:
	if _cabinet_hum_audio == null:
		_cabinet_hum_audio = AudioStreamPlayer3D.new()
		_cabinet_hum_audio.name = "CabinetHumAudio"
		_cabinet_hum_audio.stream = DiegeticAudioSynth.get_substation_hum_loop()
		_cabinet_hum_audio.max_distance = 11.0
		_cabinet_hum_audio.unit_size = 1.8
		_cabinet_hum_audio.volume_db = -15.0
		add_child(_cabinet_hum_audio)
	if _relay_audio == null:
		_relay_audio = AudioStreamPlayer3D.new()
		_relay_audio.name = "RelayAudio"
		_relay_audio.stream = DiegeticAudioSynth.get_substation_power_on_clunk()
		_relay_audio.max_distance = 14.0
		_relay_audio.unit_size = 2.4
		_relay_audio.volume_db = -6.0
		add_child(_relay_audio)


func register_light(light: Light3D) -> void:
	if not is_instance_valid(light):
		return
	if not _resolved_lights.has(light):
		_resolved_lights.append(light)
		_base_energies[light.get_instance_id()] = light.light_energy
	light.visible = is_powered


func register_emissive(node: Node) -> void:
	if not is_instance_valid(node):
		return
	if not _resolved_emissives.has(node):
		_resolved_emissives.append(node)
	if node.has_method("set_lit"):
		node.call("set_lit", is_powered)


func _process(_delta: float) -> void:
	if not is_powered or not is_flickering:
		return
	var t: float = float(Time.get_ticks_msec()) * 0.018
	var pulse: float = 0.55 + 0.45 * sin(t) * cos(t * 2.3)
	for light: Light3D in _resolved_lights:
		if is_instance_valid(light):
			var base_e: float = float(_base_energies.get(light.get_instance_id(), 2.4))
			light.light_energy = base_e * clampf(pulse, 0.25, 1.05)


func get_input_socket() -> PowerSocket:
	return input_socket


func get_output_sockets() -> Array[PowerSocket]:
	return _output_sockets


func is_demanding_power() -> bool:
	if not _switch_on:
		return false
	if requires_fuse:
		return is_instance_valid(fuse_socket) and fuse_socket.has_valid_fuse()
	return true


func set_powered_state(powered: bool, high_load_flicker: bool) -> void:
	var prev_powered: bool = is_powered
	var effective_powered: bool = true if locked_online else powered
	is_powered = effective_powered
	is_flickering = high_load_flicker and effective_powered

	for light: Light3D in _resolved_lights:
		if is_instance_valid(light):
			light.visible = effective_powered
			if not is_flickering:
				light.light_energy = float(_base_energies.get(light.get_instance_id(), light.light_energy))

	for em: Node in _resolved_emissives:
		if is_instance_valid(em) and em.has_method("set_lit"):
			em.call("set_lit", effective_powered)

	if prev_powered != is_powered:
		if is_inside_tree():
			_ensure_audio_players()
			if is_powered:
				_relay_audio.play()
				if not _cabinet_hum_audio.playing:
					_cabinet_hum_audio.play()
			else:
				if _cabinet_hum_audio.playing:
					_cabinet_hum_audio.stop()
		power_state_changed.emit(is_powered)
	if is_inside_tree() and is_instance_valid(_cabinet_hum_audio) and is_powered:
		_cabinet_hum_audio.volume_db = -12.0 if is_flickering else -15.5
		_cabinet_hum_audio.pitch_scale = 1.08 if is_flickering else 1.0


func _on_lever_toggled(active: bool) -> void:
	_switch_on = active
	consumer_changed.emit()


func _on_local_changed() -> void:
	consumer_changed.emit()
