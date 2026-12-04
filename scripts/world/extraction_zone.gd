class_name ExtractionZone
extends Area3D

const PAD_BASE_SCENE: PackedScene = preload("res://assets/models/props/Props_Base.glb")

const LED_STANDBY := Color("#FFB300")
const LED_READY := Color("#00E676")
const LED_CHARGING := Color("#80FFDB")

var _post_mats: Array[StandardMaterial3D] = []
var _pad_light: OmniLight3D = null


func _ready() -> void:
	add_to_group("extraction_zone")
	collision_layer = 0
	collision_mask = 2
	monitoring = true
	monitorable = false
	_build_pad_visuals()
	set_pad_visual_state(false, 0.0, 0.0)


func _build_pad_visuals() -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.9, 2.4, 2.9)
	shape.shape = box
	shape.position = Vector3(0.0, 1.2, 0.0)
	add_child(shape)

	var pad_mesh := PAD_BASE_SCENE.instantiate() as Node3D
	pad_mesh.transform = Transform3D(Basis.IDENTITY.scaled(Vector3(1.45, 0.9, 1.45)), Vector3(0.0, -0.28, 0.0))
	add_child(pad_mesh)

	var housing_mat := StandardMaterial3D.new()
	housing_mat.albedo_color = Color("#202630")
	housing_mat.roughness = 0.85
	housing_mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	housing_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	_post_mats.clear()
	for cx: float in [-1.25, 1.25]:
		for cz: float in [-1.25, 1.25]:
			var post_base := MeshInstance3D.new()
			var post_cyl := CylinderMesh.new()
			post_cyl.top_radius = 0.055
			post_cyl.bottom_radius = 0.07
			post_cyl.height = 0.55
			post_base.mesh = post_cyl
			post_base.position = Vector3(cx, 0.275, cz)
			post_base.set_surface_override_material(0, housing_mat)
			add_child(post_base)

			var led := MeshInstance3D.new()
			led.name = "PadPostLed"
			led.set_meta("dynamic_emissive", true)
			var led_sph := SphereMesh.new()
			led_sph.radius = 0.065
			led_sph.height = 0.13
			led.mesh = led_sph
			led.position = Vector3(cx, 0.60, cz)
			var mat := StandardMaterial3D.new()
			mat.albedo_color = LED_STANDBY
			mat.emission = LED_STANDBY
			mat.emission_enabled = true
			mat.emission_energy_multiplier = 0.8
			led.set_surface_override_material(0, mat)
			add_child(led)
			_post_mats.append(mat)

	_pad_light = OmniLight3D.new()
	_pad_light.position = Vector3(0.0, 1.1, 0.0)
	_pad_light.light_color = LED_READY
	_pad_light.light_energy = 0.8
	_pad_light.omni_range = 2.8
	_pad_light.visible = false
	add_child(_pad_light)


func get_players_inside() -> Array[PlayerController]:
	var result: Array[PlayerController] = []
	for body: Node3D in get_overlapping_bodies():
		if body is PlayerController:
			var pc := body as PlayerController
			if pc.current_state != PlayerController.State.ELIMINATED:
				result.append(pc)
	return result


func set_pad_visual_state(extraction_active: bool, hold_ratio: float, clock: float) -> void:
	var col: Color = LED_STANDBY
	var energy: float = 0.55
	if extraction_active:
		if hold_ratio > 0.02:
			col = LED_CHARGING.lerp(LED_READY, 0.4)
			energy = lerpf(2.2, 4.5, clampf(hold_ratio, 0.0, 1.0))
		else:
			col = LED_READY
			energy = 1.6 + 0.8 * absf(sin(clock * 4.5))

	for mat: StandardMaterial3D in _post_mats:
		if is_instance_valid(mat):
			mat.albedo_color = col
			mat.emission = col
			mat.emission_enabled = true
			mat.emission_energy_multiplier = energy

	if is_instance_valid(_pad_light):
		_pad_light.visible = extraction_active
		_pad_light.light_color = col
		_pad_light.light_energy = 1.4 + hold_ratio * 1.8 if extraction_active else 0.0
