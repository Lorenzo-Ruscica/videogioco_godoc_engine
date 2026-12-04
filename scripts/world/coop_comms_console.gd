class_name CoopCommsConsole
extends Node3D

signal host_requested()
signal join_requested()

const COMPUTER_SCENE: PackedScene = preload("res://assets/models/props/Props_ComputerSmall.glb")
const ANTENNA_SCENE: PackedScene = preload("res://assets/models/props/Antenna_2.glb")

const STATUS_SOLO := Color("#FFB300")
const STATUS_HOST := Color("#00E676")
const STATUS_CLIENT := Color("#00B0FF")
const SLOT_OFF := Color("#161B22")

var _slot_mats: Array[StandardMaterial3D] = []
var _beacon_mat: StandardMaterial3D
var _beacon_light: OmniLight3D
var _host_btn_mat: StandardMaterial3D
var _join_btn_mat: StandardMaterial3D
var _clock: float = 0.0
var _net_mode: int = 0 # 0=solo, 1=host, 2=client
var _active_slots: Array[bool] = [true, false, false, false]


func _ready() -> void:
	add_to_group("coop_comms_consoles")
	_build_console_geometry()
	update_network_status(_net_mode, _active_slots)


func _build_console_geometry() -> void:
	var comp := COMPUTER_SCENE.instantiate() as Node3D
	add_child(comp)

	var col_body := StaticBody3D.new()
	col_body.collision_layer = 1
	col_body.collision_mask = 0
	var col_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.85, 1.45, 0.7)
	col_shape.shape = box
	col_shape.position = Vector3(0.0, 0.72, 0.0)
	col_body.add_child(col_shape)
	add_child(col_body)

	var ant := ANTENNA_SCENE.instantiate() as Node3D
	ant.scale = Vector3(0.32, 0.32, 0.32)
	ant.position = Vector3(0.28, 1.28, -0.15)
	add_child(ant)

	# Beacon LED on antenna tip
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.albedo_color = STATUS_SOLO
	_beacon_mat.emission_enabled = true
	_beacon_mat.emission = STATUS_SOLO
	_beacon_mat.emission_energy_multiplier = 1.6
	var beacon_mesh := MeshInstance3D.new()
	beacon_mesh.name = "CommsBeaconLed"
	beacon_mesh.set_meta("dynamic_emissive", true)
	var b_sph := SphereMesh.new()
	b_sph.radius = 0.055
	b_sph.height = 0.11
	beacon_mesh.mesh = b_sph
	beacon_mesh.material_override = _beacon_mat
	beacon_mesh.position = Vector3(0.28, 1.88, -0.15)
	add_child(beacon_mesh)

	_beacon_light = OmniLight3D.new()
	_beacon_light.position = Vector3(0.28, 1.92, -0.15)
	_beacon_light.light_color = STATUS_SOLO
	_beacon_light.light_energy = 0.4
	_beacon_light.omni_range = 2.4
	_beacon_light.shadow_enabled = false
	add_child(_beacon_light)

	# 4 Crew Slot LEDs (#F5B700, #FF6D00, #00B0FF, #FF3D00)
	_slot_mats.clear()
	for i: int in range(4):
		var slot_color: Color = PlayerController.CREW_COLORS[i]
		var mat := StandardMaterial3D.new()
		mat.albedo_color = slot_color
		mat.emission_enabled = true
		mat.emission = slot_color
		mat.emission_energy_multiplier = 2.0 if i == 0 else 0.04
		var led := MeshInstance3D.new()
		led.name = "CrewSlotLed_%d" % i
		led.set_meta("dynamic_emissive", true)
		var l_box := BoxMesh.new()
		l_box.size = Vector3(0.085, 0.085, 0.04)
		led.mesh = l_box
		led.material_override = mat
		led.position = Vector3(-0.21 + float(i) * 0.14, 1.48, 0.14)
		add_child(led)
		_slot_mats.append(mat)

	# Physical button 1 (Left): HOST BEACON (Green)
	_host_btn_mat = _create_button(
		"HostBeaconButton",
		Vector3(-0.22, 0.96, 0.34),
		STATUS_HOST,
		func() -> void: host_requested.emit()
	)

	# Physical button 2 (Right): JOIN FREQUENCY (Cyan)
	_join_btn_mat = _create_button(
		"JoinFreqButton",
		Vector3(0.22, 0.96, 0.34),
		STATUS_CLIENT,
		func() -> void: join_requested.emit()
	)


func _create_button(btn_name: String, pos: Vector3, btn_color: Color, on_press: Callable) -> StandardMaterial3D:
	var btn_root := Node3D.new()
	btn_root.name = btn_name
	btn_root.position = pos
	add_child(btn_root)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = btn_color
	mat.emission_enabled = true
	mat.emission = btn_color
	mat.emission_energy_multiplier = 2.2

	var mesh := MeshInstance3D.new()
	mesh.name = "%sMesh" % btn_name
	mesh.set_meta("dynamic_emissive", true)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.085
	cyl.bottom_radius = 0.095
	cyl.height = 0.08
	mesh.mesh = cyl
	mesh.rotation_degrees.x = 72.0
	mesh.material_override = mat
	btn_root.add_child(mesh)

	var area := Interactable.new()
	area.name = "%sInteractable" % btn_name
	area.set_meta("local_ui_only", true)
	area.hold_duration = 0.0
	var paths: Array[NodePath] = [NodePath("../%sMesh" % btn_name)]
	area.highlight_meshes = paths
	area.collision_layer = 4
	area.collision_mask = 0
	area.monitoring = false
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.28, 0.28, 0.28)
	cs.shape = bs
	area.add_child(cs)
	btn_root.add_child(area)
	area.interacted.connect(func(_interactor: Node3D) -> void:
		on_press.call()
	)
	return mat


func _process(delta: float) -> void:
	_clock += delta
	if is_instance_valid(_beacon_mat):
		var pulse: float = 0.65 + 0.35 * sin(_clock * (5.5 if _net_mode > 0 else 2.0))
		_beacon_mat.emission_energy_multiplier = (2.6 if _net_mode > 0 else 1.1) * pulse
		if is_instance_valid(_beacon_light):
			_beacon_light.light_energy = (0.55 if _net_mode > 0 else 0.20) * pulse


func update_network_status(mode: int, slots_occupied: Array[bool]) -> void:
	_net_mode = mode
	_active_slots = slots_occupied.duplicate()
	var status_col: Color = STATUS_SOLO
	if mode == 1:
		status_col = STATUS_HOST
	elif mode == 2:
		status_col = STATUS_CLIENT

	if is_instance_valid(_beacon_mat):
		_beacon_mat.albedo_color = status_col
		_beacon_mat.emission = status_col
	if is_instance_valid(_beacon_light):
		_beacon_light.light_color = status_col

	for i: int in range(mini(_slot_mats.size(), 4)):
		var occ: bool = i < slots_occupied.size() and slots_occupied[i]
		var col: Color = PlayerController.CREW_COLORS[i] if occ else SLOT_OFF
		var m: StandardMaterial3D = _slot_mats[i]
		m.albedo_color = col
		m.emission = col
		m.emission_energy_multiplier = 2.6 if occ else 0.04
