class_name DiegeticCountdownPanel
extends Node3D

const COL_OFF := Color("#161B22")
const COL_GREEN := Color("#00E676")
const COL_AMBER := Color("#FFB300")
const COL_RED := Color("#FF1744")
const COL_GOLD := Color("#FFD54F")

@export var quota_mode: bool = false

var _segment_mats: Array[StandardMaterial3D] = []


func _ready() -> void:
	add_to_group("quota_displays" if quota_mode else "countdown_displays")
	_build_panel()
	if quota_mode:
		set_quota_count(0)
	else:
		set_standby()


func _build_panel() -> void:
	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color("#1A1F28")
	frame_mat.roughness = 0.82
	frame_mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	frame_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	var frame := MeshInstance3D.new()
	frame.name = "PanelHousing"
	var frame_box := BoxMesh.new()
	frame_box.size = Vector3(0.84, 0.16, 0.07) if quota_mode else Vector3(0.36, 1.15, 0.08)
	frame.mesh = frame_box
	frame.set_surface_override_material(0, frame_mat)
	add_child(frame)

	_segment_mats.clear()
	var count: int = 5 if quota_mode else 10
	for i: int in range(count):
		var bar := MeshInstance3D.new()
		bar.name = "SegmentLed_%d" % i
		bar.set_meta("dynamic_emissive", true)
		var seg_box := BoxMesh.new()
		seg_box.size = Vector3(0.12, 0.09, 0.04) if quota_mode else Vector3(0.24, 0.068, 0.045)
		bar.mesh = seg_box
		if quota_mode:
			bar.position = Vector3(-0.30 + float(i) * 0.15, 0.0, 0.036)
		else:
			bar.position = Vector3(0.0, -0.45 + float(i) * 0.10, 0.040)

		var mat := StandardMaterial3D.new()
		mat.albedo_color = COL_OFF
		mat.emission = COL_OFF
		mat.emission_enabled = false
		mat.emission_energy_multiplier = 2.6
		mat.roughness = 0.35
		bar.set_surface_override_material(0, mat)
		add_child(bar)
		_segment_mats.append(mat)


func set_standby() -> void:
	if quota_mode:
		return
	for mat: StandardMaterial3D in _segment_mats:
		if is_instance_valid(mat):
			mat.albedo_color = COL_OFF
			mat.emission_enabled = false


func set_countdown_ratio(ratio: float, pulse_clock: float) -> void:
	if quota_mode:
		return
	var clamped: float = clampf(ratio, 0.0, 1.0)
	var lit_count: int = int(ceil(clamped * float(_segment_mats.size())))
	var color: Color = COL_GREEN
	var blink: bool = true
	if clamped <= 0.25:
		color = COL_RED
		blink = sin(pulse_clock * 22.0) > -0.2
	elif clamped <= 0.60:
		color = COL_AMBER

	for i: int in range(_segment_mats.size()):
		var mat: StandardMaterial3D = _segment_mats[i]
		if not is_instance_valid(mat):
			continue
		var is_lit: bool = (i < lit_count) and blink
		mat.albedo_color = color if is_lit else COL_OFF
		mat.emission = color
		mat.emission_enabled = is_lit
		mat.emission_energy_multiplier = 3.2 if clamped <= 0.25 else 2.4


func set_quota_count(completed: int) -> void:
	if not quota_mode:
		return
	var capped: int = clampi(completed, 0, _segment_mats.size())
	var col: Color = COL_GOLD if completed > _segment_mats.size() else COL_GREEN
	for i: int in range(_segment_mats.size()):
		var mat: StandardMaterial3D = _segment_mats[i]
		if not is_instance_valid(mat):
			continue
		var lit: bool = i < capped
		mat.albedo_color = col if lit else COL_OFF
		mat.emission = col
		mat.emission_enabled = lit
		mat.emission_energy_multiplier = 2.6
