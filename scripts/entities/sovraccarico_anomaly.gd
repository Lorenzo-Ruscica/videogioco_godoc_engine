class_name SovraccaricoAnomaly
extends Node3D

@export var travel_speed: float = 3.8
@export var explosion_stun_radius: float = 3.4

var target_cable: PowerCable = null
var target_device: Node = null
var start_at_b: bool = false

var _progress: float = 0.0
var _exploded: bool = false
var _clock: float = 0.0

@onready var core_orb: MeshInstance3D = $CoreOrbMesh
@onready var arc_particles: GPUParticles3D = $ArcParticles
@onready var surge_light: OmniLight3D = $SurgeLight
@onready var whine_audio: AudioStreamPlayer3D = $WhineAudio
@onready var blast_audio: AudioStreamPlayer3D = $BlastAudio


func _ready() -> void:
	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color("#B388FF")
	core_mat.emission_enabled = true
	core_mat.emission = Color("#E040FB")
	core_mat.emission_energy_multiplier = 4.2
	if is_instance_valid(core_orb):
		core_orb.set_surface_override_material(0, core_mat)

	if is_instance_valid(whine_audio):
		whine_audio.stream = DiegeticAudioSynth.get_overload_whine_loop()
		whine_audio.max_distance = 14.0
		whine_audio.unit_size = 2.0
		whine_audio.volume_db = -6.0
		whine_audio.play()
	if is_instance_valid(blast_audio):
		blast_audio.stream = DiegeticAudioSynth.get_overload_blast()
		blast_audio.max_distance = 24.0
		blast_audio.unit_size = 3.5
		blast_audio.volume_db = -2.0

	if is_instance_valid(target_cable):
		target_cable.has_active_overload = true
		global_position = target_cable.sample_world_point(1.0 if start_at_b else 0.0)


func _process(delta: float) -> void:
	_clock += delta
	if _exploded:
		return

	if not is_instance_valid(target_cable) or not target_cable.is_energized:
		_fizzle_out()
		return

	var cable_len: float = maxf(target_cable.max_length, 2.0)
	_progress += (travel_speed / cable_len) * delta
	var sample_t: float = (1.0 - clampf(_progress, 0.0, 1.0)) if start_at_b else clampf(_progress, 0.0, 1.0)
	global_position = target_cable.sample_world_point(sample_t)

	if is_instance_valid(core_orb):
		var s: float = 1.0 + 0.25 * sin(_clock * 32.0)
		core_orb.scale = Vector3(s, s, s)
	if is_instance_valid(whine_audio):
		whine_audio.pitch_scale = lerpf(0.9, 1.9, clampf(_progress, 0.0, 1.0))
	if is_instance_valid(surge_light):
		surge_light.light_energy = 2.2 + 1.4 * absf(sin(_clock * 28.0))

	if _progress >= 1.0:
		_detonate_at_terminal()


func _fizzle_out() -> void:
	if is_instance_valid(target_cable):
		target_cable.has_active_overload = false
	queue_free()


func _detonate_at_terminal() -> void:
	_exploded = true
	if is_instance_valid(whine_audio):
		whine_audio.stop()
	if is_instance_valid(blast_audio):
		blast_audio.play()
	if is_instance_valid(core_orb):
		core_orb.visible = false
	if is_instance_valid(surge_light):
		surge_light.light_energy = 5.0
		surge_light.omni_range = 3.1

	NoiseBus.emit_from(self, global_position, 24.0, 1.0, &"overload_explosion", self)

	if is_instance_valid(target_cable):
		target_cable.is_damaged = true
		target_cable.has_active_overload = false
		if is_instance_valid(target_cable.plug_a):
			target_cable.plug_a.detach_from_socket(Vector3(0.0, 2.5, 0.0))
		if is_instance_valid(target_cable.plug_b):
			target_cable.plug_b.detach_from_socket(Vector3(0.0, 2.5, 0.0))

	if is_instance_valid(target_device):
		if target_device is PowerStrip:
			var strip := target_device as PowerStrip
			for out_s: PowerSocket in strip.get_output_sockets():
				if is_instance_valid(out_s) and out_s.attached_plug is CablePlug:
					(out_s.attached_plug as CablePlug).detach_from_socket(Vector3(0.0, 2.2, 0.0))
		elif target_device is PowerConsumer:
			var cons := target_device as PowerConsumer
			if is_instance_valid(cons.local_lever):
				cons.local_lever.set_lever_state(false, true)

	if is_inside_tree() and get_tree() != null and get_tree().current_scene != null:
		for node: Node in get_tree().current_scene.find_children("*", "PlayerController", true, false):
			if node is PlayerController:
				var pc := node as PlayerController
				var d: float = pc.global_position.distance_to(global_position)
				if d <= explosion_stun_radius:
					var push_dir: Vector3 = (pc.global_position - global_position)
					push_dir.y = 0.0
					if push_dir.length_squared() < 0.001:
						push_dir = Vector3.BACK
					pc.apply_stun(3.0, push_dir.normalized() * 3.8 + Vector3.UP * 2.2)

	var timer: SceneTreeTimer = get_tree().create_timer(0.65)
	timer.timeout.connect(queue_free)
