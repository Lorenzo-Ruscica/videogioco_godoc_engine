class_name WalkieTalkie
extends PickupItem

const LED_STANDBY := Color("#1B7A43")
const LED_TX := Color("#00E676")
const LED_RX := Color("#40C4FF")
const LED_INTERFERENCE := Color("#FFB300")
const LED_CUTOFF := Color("#FF2A2A")
const LED_OFF := Color("#161B22")

@export var radio_enabled: bool = true
@export var generator_interference_radius: float = 11.5
@export var radio_tx_noise_radius: float = 8.0
@export var radio_tx_noise_loudness: float = 0.55

var is_transmitting: bool = false
var is_receiving: bool = false
var interference_level: float = 0.0

var _primary_held: bool = false
var _ptt_held: bool = false
var _led_material: StandardMaterial3D
var _connected_holder: PlayerController = null
var _tx_noise_timer: float = 0.0
var _cutoff_flash_timer: float = 0.0
var _parasite_lure_timer: float = 0.0
var _clock: float = 0.0

@onready var status_led_mesh: MeshInstance3D = $StatusLedMesh
@onready var status_led_light: OmniLight3D = $StatusLedLight
@onready var static_audio: AudioStreamPlayer3D = $StaticAudio
@onready var squelch_audio: AudioStreamPlayer3D = $SquelchAudio


func _ready() -> void:
	super._ready()
	add_to_group("walkie_talkies")

	_led_material = StandardMaterial3D.new()
	_led_material.albedo_color = LED_STANDBY
	_led_material.emission = LED_STANDBY
	_led_material.emission_enabled = radio_enabled
	_led_material.emission_energy_multiplier = 1.4
	_led_material.roughness = 0.3
	if is_instance_valid(status_led_mesh):
		status_led_mesh.set_surface_override_material(0, _led_material)

	if is_instance_valid(static_audio):
		static_audio.stream = DiegeticAudioSynth.get_radio_static_loop()
		static_audio.max_distance = 10.0
		static_audio.unit_size = 2.0
		static_audio.volume_db = -30.0
	if is_instance_valid(squelch_audio):
		squelch_audio.max_distance = 10.0
		squelch_audio.volume_db = -8.0

	_update_visual_state()


func on_picked_up(new_holder: Node3D, hand_socket: Node3D) -> void:
	_disconnect_holder()
	super.on_picked_up(new_holder, hand_socket)
	if new_holder is PlayerController:
		_connected_holder = new_holder as PlayerController
		if not _connected_holder.state_changed.is_connected(_on_holder_state_changed):
			_connected_holder.state_changed.connect(_on_holder_state_changed)


func on_dropped(world_parent: Node3D, drop_transform: Transform3D, throw_impulse: Vector3) -> void:
	_disconnect_holder()
	super.on_dropped(world_parent, drop_transform, throw_impulse)


func _disconnect_holder() -> void:
	if is_instance_valid(_connected_holder) and _connected_holder.state_changed.is_connected(_on_holder_state_changed):
		_connected_holder.state_changed.disconnect(_on_holder_state_changed)
	_connected_holder = null


func _on_holder_state_changed(new_state: PlayerController.State, _old_state: PlayerController.State) -> void:
	if new_state != PlayerController.State.NORMAL:
		force_cutoff_transmission()


func use_alt() -> void:
	radio_enabled = not radio_enabled
	if not radio_enabled:
		_primary_held = false
		_ptt_held = false
		_set_transmitting(false, false)
	if is_instance_valid(squelch_audio):
		squelch_audio.stream = DiegeticAudioSynth.get_switch_click()
		squelch_audio.play()
	NoiseBus.emit_from(self, global_position, 3.0, 0.18, &"radio_toggle", holder)
	_update_visual_state()


func set_primary_held(pressed: bool) -> void:
	_primary_held = pressed
	_sync_transmission_input()


func set_ptt_held(pressed: bool) -> void:
	_ptt_held = pressed
	_sync_transmission_input()


func _sync_transmission_input() -> void:
	if not radio_enabled or not is_instance_valid(holder):
		_set_transmitting(false, false)
		return
	var want_tx: bool = _primary_held or _ptt_held
	if _connected_holder != null and _connected_holder.current_state != PlayerController.State.NORMAL:
		want_tx = false
	_set_transmitting(want_tx, false)


func force_cutoff_transmission() -> void:
	var was_tx: bool = is_transmitting or is_receiving
	_primary_held = false
	_ptt_held = false
	_set_transmitting(false, was_tx)
	if was_tx:
		_cutoff_flash_timer = 0.45
		NoiseBus.emit_from(self, global_position, radio_tx_noise_radius, 0.65, &"radio_cutoff", holder)


func _set_transmitting(active: bool, is_cutoff: bool) -> void:
	if is_transmitting == active:
		return
	is_transmitting = active
	if is_instance_valid(squelch_audio):
		squelch_audio.stream = DiegeticAudioSynth.get_ptt_squelch(is_cutoff)
		squelch_audio.play()
	if is_transmitting:
		_tx_noise_timer = 0.0
		NoiseBus.emit_from(self, global_position, radio_tx_noise_radius, radio_tx_noise_loudness, &"radio_tx", holder)
	_update_visual_state()


func _process(delta: float) -> void:
	_clock += delta
	if _cutoff_flash_timer > 0.0:
		_cutoff_flash_timer = maxf(0.0, _cutoff_flash_timer - delta)
	if _parasite_lure_timer > 0.0:
		_parasite_lure_timer = maxf(0.0, _parasite_lure_timer - delta)

	interference_level = _compute_generator_interference() if radio_enabled else 0.0
	is_receiving = _check_other_walkie_transmitting() if radio_enabled else false

	if is_transmitting:
		_tx_noise_timer += delta
		if _tx_noise_timer >= 0.50:
			_tx_noise_timer = 0.0
			NoiseBus.emit_from(self, global_position, radio_tx_noise_radius, radio_tx_noise_loudness, &"radio_tx", holder)
	elif interference_level > 0.35:
		_tx_noise_timer += delta
		if _tx_noise_timer >= 0.85:
			_tx_noise_timer = 0.0
			NoiseBus.emit_from(self, global_position, 5.5, 0.28 * interference_level, &"radio_static", holder)

	_update_static_audio()
	_update_visual_state()


func _compute_generator_interference() -> float:
	if not is_inside_tree():
		return 0.0
	var tree: SceneTree = get_tree()
	if tree == null:
		return 0.0
	var max_inter: float = 0.0
	for gen_node: Node in tree.get_nodes_in_group("power_generators"):
		if not (gen_node is PowerGenerator):
			continue
		var gen := gen_node as PowerGenerator
		if not gen.breaker_closed:
			continue
		var dist: float = global_position.distance_to(gen.global_position)
		if dist >= generator_interference_radius:
			continue
		var prox: float = 1.0 - clampf(dist / maxf(generator_interference_radius, 0.1), 0.0, 1.0)
		var load_ratio: float = clampf(gen.current_watts / maxf(gen.max_watts, 1.0), 0.0, 1.2)
		var load_mult: float = 1.35 if load_ratio >= 0.80 else 0.90
		max_inter = maxf(max_inter, clampf(prox * load_mult, 0.0, 1.0))
	return max_inter


func _check_other_walkie_transmitting() -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	for node: Node in get_tree().get_nodes_in_group("walkie_talkies"):
		if node == self:
			continue
		if node is WalkieTalkie and (node as WalkieTalkie).is_transmitting:
			return true
	var players_root: Node = get_tree().current_scene.get_node_or_null("Players") if get_tree().current_scene != null else null
	if players_root != null:
		for p_node: Node in players_root.get_children():
			if p_node is PlayerController:
				var pc := p_node as PlayerController
				if pc != _connected_holder and pc.net_radio_transmitting and pc.current_state == PlayerController.State.NORMAL:
					return true
	return false


func _update_static_audio() -> void:
	if not is_instance_valid(static_audio):
		return
	var active_static: float = 0.0
	if radio_enabled:
		if is_transmitting or is_receiving:
			active_static = maxf(0.28, interference_level)
		elif interference_level > 0.08:
			active_static = interference_level

	if active_static > 0.04:
		static_audio.volume_db = lerpf(-26.0, -4.0, clampf(active_static, 0.0, 1.0))
		if not static_audio.playing:
			static_audio.play()
	elif static_audio.playing:
		static_audio.stop()


func trigger_parasite_lure(duration: float = 1.6, custom_stream: AudioStream = null) -> void:
	if not radio_enabled:
		return
	_parasite_lure_timer = duration
	if is_instance_valid(squelch_audio):
		squelch_audio.stream = custom_stream if custom_stream != null else DiegeticAudioSynth.get_parasite_mimic_clip()
		squelch_audio.play()
	_update_visual_state()


func trigger_remote_cutoff_squelch() -> void:
	if not radio_enabled:
		return
	_cutoff_flash_timer = 0.45
	if is_instance_valid(squelch_audio):
		squelch_audio.stream = DiegeticAudioSynth.get_ptt_squelch(true)
		squelch_audio.play()
	_update_visual_state()


func _update_visual_state() -> void:
	var target_color: Color = LED_OFF
	var emission_energy: float = 0.0
	var light_energy: float = 0.0

	if _cutoff_flash_timer > 0.0:
		var flash: bool = sin(_clock * 40.0) > 0.0
		target_color = LED_CUTOFF if flash else LED_OFF
		emission_energy = 3.2 if flash else 0.0
		light_energy = 0.75 if flash else 0.0
	elif not radio_enabled:
		target_color = LED_OFF
		emission_energy = 0.0
		light_energy = 0.0
	elif _parasite_lure_timer > 0.0:
		var lure_flash: bool = sin(_clock * 24.0) > -0.2
		target_color = Color("#AEEA00") if lure_flash else LED_RX
		emission_energy = 2.8 if lure_flash else 1.2
		light_energy = 0.60 if lure_flash else 0.25
	elif is_transmitting:
		target_color = LED_TX
		emission_energy = 2.8
		light_energy = 0.65
		if interference_level > 0.25 and sin(_clock * 36.0) > 0.55:
			target_color = LED_INTERFERENCE
	elif is_receiving:
		target_color = LED_RX
		emission_energy = 2.6
		light_energy = 0.55
		if interference_level > 0.25 and sin(_clock * 36.0) > 0.55:
			target_color = LED_INTERFERENCE
	elif interference_level > 0.20:
		var crackle_on: bool = sin(_clock * 28.0) * cos(_clock * 17.0) > 0.05
		target_color = LED_INTERFERENCE if crackle_on else LED_STANDBY
		emission_energy = 2.0 if crackle_on else 0.8
		light_energy = 0.35 if crackle_on else 0.1
	else:
		target_color = LED_STANDBY
		emission_energy = 1.1
		light_energy = 0.14

	if is_instance_valid(_led_material):
		_led_material.albedo_color = target_color
		_led_material.emission = target_color
		_led_material.emission_enabled = emission_energy > 0.0
		_led_material.emission_energy_multiplier = emission_energy
	if is_instance_valid(status_led_light):
		status_led_light.visible = light_energy > 0.01
		status_led_light.light_color = target_color
		status_led_light.light_energy = light_energy
