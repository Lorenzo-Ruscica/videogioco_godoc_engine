class_name PowerCable
extends Node3D

@export var max_length: float = 9.5
@export var segment_count: int = 18
@export var cable_radius: float = 0.032
@export var disconnect_stretch_ratio: float = 1.22
@export var is_damaged: bool = false
@export var use_custom_plug_offsets: bool = false
@export var initial_plug_a_offset: Vector3 = Vector3(-0.6, 0.14, 0.0)
@export var initial_plug_b_offset: Vector3 = Vector3(0.6, 0.14, 0.0)

var is_energized: bool = false
var is_flickering: bool = false
var has_active_overload: bool = false

var _points: PackedVector3Array = PackedVector3Array()
var _prev_points: PackedVector3Array = PackedVector3Array()
var _immediate_mesh: ImmediateMesh
var _cable_mat_off: StandardMaterial3D
var _cable_mat_on: StandardMaterial3D
var _strip_mat_on: StandardMaterial3D
var _damage_mat: StandardMaterial3D
var _arc_audio: AudioStreamPlayer3D = null

@onready var plug_a: CablePlug = $PlugA
@onready var plug_b: CablePlug = $PlugB
@onready var mesh_instance: MeshInstance3D = $CableMesh
@onready var damage_sparks: GPUParticles3D = $DamageSparks
@onready var damage_light: OmniLight3D = $DamageLight


func _ready() -> void:
	add_to_group("power_cables")
	if is_instance_valid(plug_a):
		plug_a.parent_cable = self
		if use_custom_plug_offsets:
			plug_a.position = initial_plug_a_offset
	if is_instance_valid(plug_b):
		plug_b.parent_cable = self
		if use_custom_plug_offsets:
			plug_b.position = initial_plug_b_offset

	_points.resize(segment_count + 1)
	_prev_points.resize(segment_count + 1)
	var p0: Vector3 = plug_a.get_cable_anchor_pos() if is_instance_valid(plug_a) else global_position
	var p1: Vector3 = plug_b.get_cable_anchor_pos() if is_instance_valid(plug_b) else global_position + Vector3(1.0, 0.0, 0.0)
	for i: int in range(segment_count + 1):
		var t: float = float(i) / float(segment_count)
		var pt: Vector3 = p0.lerp(p1, t)
		pt.y = maxf(pt.y - sin(t * PI) * 0.25, cable_radius + 0.01)
		_points[i] = pt
		_prev_points[i] = pt

	_immediate_mesh = ImmediateMesh.new()
	if is_instance_valid(mesh_instance):
		mesh_instance.top_level = true
		mesh_instance.global_transform = Transform3D.IDENTITY
		mesh_instance.mesh = _immediate_mesh

	_cable_mat_off = StandardMaterial3D.new()
	_cable_mat_off.albedo_color = Color("#1B2028")
	_cable_mat_off.roughness = 0.85
	_cable_mat_off.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	_cable_mat_off.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	_cable_mat_on = StandardMaterial3D.new()
	_cable_mat_on.albedo_color = Color("#242B35")
	_cable_mat_on.roughness = 0.78
	_cable_mat_on.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	_cable_mat_on.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	_strip_mat_on = StandardMaterial3D.new()
	_strip_mat_on.albedo_color = Color("#FFB300")
	_strip_mat_on.emission_enabled = true
	_strip_mat_on.emission = Color("#FFB300")
	_strip_mat_on.emission_energy_multiplier = 2.0

	_damage_mat = StandardMaterial3D.new()
	_damage_mat.albedo_color = Color("#FF6D00")
	_damage_mat.emission_enabled = true
	_damage_mat.emission = Color("#40C4FF")
	_damage_mat.emission_energy_multiplier = 1.8

	_arc_audio = AudioStreamPlayer3D.new()
	_arc_audio.name = "CableArcAudio"
	_arc_audio.stream = DiegeticAudioSynth.get_electric_arc_sizzle_loop()
	_arc_audio.max_distance = 10.0
	_arc_audio.unit_size = 1.8
	_arc_audio.volume_db = -9.0
	add_child(_arc_audio)


func get_damaged_world_position() -> Vector3:
	var mid_idx: int = int(float(segment_count) * 0.5)
	if mid_idx >= 0 and mid_idx < _points.size():
		return _points[mid_idx]
	return global_position


func sample_world_point(ratio: float) -> Vector3:
	if _points.size() < 2 or segment_count <= 0:
		return global_position
	var clamped: float = clampf(ratio, 0.0, 1.0)
	var scaled: float = clamped * float(segment_count)
	var idx: int = mini(int(floor(scaled)), _points.size() - 2)
	var frac: float = scaled - float(idx)
	return _points[idx].lerp(_points[idx + 1], frac)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(plug_a) or not is_instance_valid(plug_b):
		return

	var p0: Vector3 = plug_a.get_cable_anchor_pos()
	var pn: Vector3 = plug_b.get_cable_anchor_pos()
	var dist: float = p0.distance_to(pn)

	if dist > max_length * 1.02:
		if is_instance_valid(plug_a.holder) and plug_a.holder is CharacterBody3D and (plug_b.attached_socket != null or plug_b.holder != null):
			var pull_a: Vector3 = (pn - p0).normalized()
			(plug_a.holder as CharacterBody3D).velocity += pull_a * 12.0 * delta
		elif is_instance_valid(plug_b.holder) and plug_b.holder is CharacterBody3D and (plug_a.attached_socket != null or plug_a.holder != null):
			var pull_b: Vector3 = (p0 - pn).normalized()
			(plug_b.holder as CharacterBody3D).velocity += pull_b * 12.0 * delta

	if dist > max_length * disconnect_stretch_ratio:
		if plug_b.attached_socket != null:
			NoiseBus.emit_from(self, plug_b.global_position, 12.0, 0.80, &"cable_snap", self)
			plug_b.detach_from_socket((p0 - pn).normalized() * 3.2 + Vector3.UP * 0.8)
			print("Cable tension exceeded! Plug B disconnected.")
		elif plug_a.attached_socket != null:
			NoiseBus.emit_from(self, plug_a.global_position, 12.0, 0.80, &"cable_snap", self)
			plug_a.detach_from_socket((pn - p0).normalized() * 3.2 + Vector3.UP * 0.8)
			print("Cable tension exceeded! Plug A disconnected.")

	var sim_dt: float = minf(delta, 0.033)
	var grav_step: Vector3 = Vector3(0.0, -9.8, 0.0) * (sim_dt * sim_dt)

	for i: int in range(1, segment_count):
		var cur: Vector3 = _points[i]
		var vel: Vector3 = (cur - _prev_points[i]) * 0.94
		_prev_points[i] = cur
		_points[i] = cur + vel + grav_step

	var seg_len: float = max_length / float(segment_count)
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var exclude_rids: Array[RID] = [plug_a.get_rid(), plug_b.get_rid()]

	for iter: int in range(10):
		_points[0] = p0
		_points[segment_count] = pn
		for i: int in range(segment_count):
			var a: Vector3 = _points[i]
			var b: Vector3 = _points[i + 1]
			var diff: Vector3 = b - a
			var d: float = diff.length()
			if d > 0.0001:
				var corr: Vector3 = diff * ((d - seg_len) / d)
				if i == 0:
					_points[i + 1] -= corr
				elif i + 1 == segment_count:
					_points[i] += corr
				else:
					_points[i] += corr * 0.5
					_points[i + 1] -= corr * 0.5

		for i: int in range(1, segment_count):
			if _points[i].y < cable_radius + 0.006:
				_points[i].y = cable_radius + 0.006

	if space_state != null:
		for i: int in range(1, segment_count):
			var query := PhysicsRayQueryParameters3D.create(_prev_points[i], _points[i], 1, exclude_rids)
			var hit: Dictionary = space_state.intersect_ray(query)
			if not hit.is_empty():
				var hit_pos: Vector3 = hit["position"]
				var hit_norm: Vector3 = hit["normal"]
				_points[i] = hit_pos + hit_norm * (cable_radius + 0.012)

	_update_damage_fx()
	_rebuild_mesh()


func _update_damage_fx() -> void:
	var mid_pos: Vector3 = get_damaged_world_position()
	var active: bool = is_damaged and is_energized
	if is_instance_valid(damage_sparks):
		damage_sparks.global_position = mid_pos
		damage_sparks.emitting = active
	if is_instance_valid(damage_light):
		damage_light.global_position = mid_pos + Vector3(0.0, 0.12, 0.0)
		damage_light.visible = active
		if active:
			var t: float = float(Time.get_ticks_msec()) * 0.04
			damage_light.light_energy = 1.2 + 1.0 * absf(sin(t) * cos(t * 1.7))
	if is_instance_valid(_arc_audio) and is_inside_tree():
		_arc_audio.global_position = mid_pos
		if active and not _arc_audio.playing:
			_arc_audio.play()
		elif not active and _arc_audio.playing:
			_arc_audio.stop()


func _rebuild_mesh() -> void:
	if not is_instance_valid(_immediate_mesh):
		return
	_immediate_mesh.clear_surfaces()

	if is_energized:
		var pulse: float = 2.0
		if is_flickering:
			pulse = 0.7 + 1.4 * absf(sin(float(Time.get_ticks_msec()) * 0.025))
		_strip_mat_on.emission_energy_multiplier = pulse

	var body_mat: StandardMaterial3D = _cable_mat_on if is_energized else _cable_mat_off
	_draw_tube_surface(0, segment_count, cable_radius, body_mat)

	if is_energized:
		_draw_strip_surface(_strip_mat_on)

	if is_damaged:
		var mid: int = int(float(segment_count) * 0.5)
		var d_start: int = maxi(mid - 1, 0)
		var d_end: int = mini(mid + 1, segment_count)
		_damage_mat.emission_enabled = is_energized
		_draw_tube_surface(d_start, d_end, cable_radius * 1.22, _damage_mat)


func _draw_tube_surface(start_idx: int, end_idx: int, radius: float, mat: Material) -> void:
	var sides: int = 6
	_immediate_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, mat)
	var rings: Array[PackedVector3Array] = []
	for i: int in range(start_idx, end_idx + 1):
		var tangent: Vector3
		if i == 0:
			tangent = (_points[1] - _points[0]).normalized()
		elif i == segment_count:
			tangent = (_points[segment_count] - _points[segment_count - 1]).normalized()
		else:
			tangent = (_points[i + 1] - _points[i - 1]).normalized()
		if tangent.length_squared() < 0.0001:
			tangent = Vector3.FORWARD
		var up_ref: Vector3 = Vector3.UP if absf(tangent.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
		var side: Vector3 = tangent.cross(up_ref).normalized()
		var normal_up: Vector3 = side.cross(tangent).normalized()

		var ring := PackedVector3Array()
		ring.resize(sides)
		for s: int in range(sides):
			var ang: float = TAU * float(s) / float(sides)
			ring[s] = _points[i] + (side * cos(ang) + normal_up * sin(ang)) * radius
		rings.append(ring)

	for r: int in range(rings.size() - 1):
		var ra: PackedVector3Array = rings[r]
		var rb: PackedVector3Array = rings[r + 1]
		for s: int in range(sides):
			var ns: int = (s + 1) % sides
			var a0: Vector3 = ra[s]
			var a1: Vector3 = ra[ns]
			var b0: Vector3 = rb[s]
			var b1: Vector3 = rb[ns]
			var n0: Vector3 = (a0 - _points[start_idx + r]).normalized()
			var n1: Vector3 = (a1 - _points[start_idx + r]).normalized()
			_immediate_mesh.surface_set_normal(n0)
			_immediate_mesh.surface_add_vertex(a0)
			_immediate_mesh.surface_set_normal(n0)
			_immediate_mesh.surface_add_vertex(b0)
			_immediate_mesh.surface_set_normal(n1)
			_immediate_mesh.surface_add_vertex(b1)

			_immediate_mesh.surface_set_normal(n0)
			_immediate_mesh.surface_add_vertex(a0)
			_immediate_mesh.surface_set_normal(n1)
			_immediate_mesh.surface_add_vertex(b1)
			_immediate_mesh.surface_set_normal(n1)
			_immediate_mesh.surface_add_vertex(a1)
	_immediate_mesh.surface_end()


func _draw_strip_surface(mat: Material) -> void:
	_immediate_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, mat)
	var half_w: float = cable_radius * 0.42
	var y_off: float = cable_radius * 0.98
	for i: int in range(segment_count):
		var p_a: Vector3 = _points[i] + Vector3(0.0, y_off, 0.0)
		var p_b: Vector3 = _points[i + 1] + Vector3(0.0, y_off, 0.0)
		var dir: Vector3 = (p_b - p_a).normalized()
		if dir.length_squared() < 0.0001:
			dir = Vector3.FORWARD
		var right: Vector3 = dir.cross(Vector3.UP).normalized() * half_w
		if right.length_squared() < 0.00001:
			right = Vector3.RIGHT * half_w
		_immediate_mesh.surface_set_normal(Vector3.UP)
		_immediate_mesh.surface_add_vertex(p_a - right)
		_immediate_mesh.surface_set_normal(Vector3.UP)
		_immediate_mesh.surface_add_vertex(p_b - right)
		_immediate_mesh.surface_set_normal(Vector3.UP)
		_immediate_mesh.surface_add_vertex(p_b + right)

		_immediate_mesh.surface_set_normal(Vector3.UP)
		_immediate_mesh.surface_add_vertex(p_a - right)
		_immediate_mesh.surface_set_normal(Vector3.UP)
		_immediate_mesh.surface_add_vertex(p_b + right)
		_immediate_mesh.surface_set_normal(Vector3.UP)
		_immediate_mesh.surface_add_vertex(p_a + right)
	_immediate_mesh.surface_end()
