class_name DynamoFlashlight
extends PickupItem

const LED_GREEN := Color("#00E676")
const LED_AMBER := Color("#FFB300")
const LED_RED := Color("#FF3D3D")
const LED_CHARGING := Color("#80FFDB")
const LED_OFF := Color("#181D24")
const LENS_ON := Color("#FFF4D2")
const LENS_OFF := Color("#3A4A58")

@export var starts_on: bool = false
@export var max_battery_sec: float = GameBalance.FLASHLIGHT_MAX_SEC
@export var start_battery_ratio: float = GameBalance.FLASHLIGHT_START_RATIO
@export var crank_charge_rate: float = GameBalance.FLASHLIGHT_CRANK_RATE
@export var base_light_energy: float = 3.2
@export var crank_noise_radius: float = 18.0
@export var crank_noise_loudness: float = 0.95

var is_on: bool = false
var battery_sec: float = 34.5
var is_cranking: bool = false

var _lens_material: StandardMaterial3D
var _led_materials: Array[StandardMaterial3D] = []
var _crank_material: StandardMaterial3D
var _crank_noise_timer: float = 0.0
var _effect_time: float = 0.0

@onready var beam_light: SpotLight3D = $BeamLight
@onready var model_root: Node3D = $Model
@onready var crank_pivot: Node3D = $CrankPivot
@onready var crank_audio: AudioStreamPlayer3D = $CrankAudio
@onready var click_audio: AudioStreamPlayer3D = $ClickAudio


func _ready() -> void:
	super._ready()
	battery_sec = clampf(start_battery_ratio, 0.0, 1.0) * maxf(max_battery_sec, 1.0)
	_setup_lens_material()
	_setup_gauge_and_crank_materials()
	_setup_audio_streams()
	set_flashlight_on(starts_on and battery_sec > 0.05)
	_update_diegetic_leds()


func _setup_lens_material() -> void:
	if not is_instance_valid(model_root):
		return
	for child: Node in model_root.find_children("*", "MeshInstance3D", true, false):
		if child is MeshInstance3D:
			var mesh_node := child as MeshInstance3D
			if mesh_node.mesh == null:
				continue
			var count: int = mesh_node.get_surface_override_material_count()
			for i: int in range(count):
				var base_mat: Material = mesh_node.mesh.surface_get_material(i)
				if base_mat != null and base_mat.resource_name == "LightBlue":
					_lens_material = StandardMaterial3D.new()
					_lens_material.albedo_color = LENS_OFF
					_lens_material.emission = LENS_ON
					_lens_material.emission_energy_multiplier = 2.6
					mesh_node.set_surface_override_material(i, _lens_material)
					return


func _setup_gauge_and_crank_materials() -> void:
	_led_materials.clear()
	for led_name: String in ["BatteryLed1", "BatteryLed2", "BatteryLed3"]:
		var led_node: Node = find_child(led_name, true, false)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = LED_OFF
		mat.emission = LED_OFF
		mat.emission_enabled = false
		mat.emission_energy_multiplier = 2.4
		mat.roughness = 0.35
		if led_node is MeshInstance3D:
			(led_node as MeshInstance3D).set_surface_override_material(0, mat)
		_led_materials.append(mat)

	var knob_node: Node = find_child("CrankKnob", true, false)
	if knob_node is MeshInstance3D:
		_crank_material = StandardMaterial3D.new()
		_crank_material.albedo_color = Color("#F5B700")
		_crank_material.roughness = 0.65
		(knob_node as MeshInstance3D).set_surface_override_material(0, _crank_material)


func _setup_audio_streams() -> void:
	if is_instance_valid(crank_audio):
		crank_audio.stream = DiegeticAudioSynth.get_dynamo_crank_loop()
		crank_audio.max_distance = crank_noise_radius
		crank_audio.unit_size = 2.4
		crank_audio.volume_db = -6.0
	if is_instance_valid(click_audio):
		click_audio.stream = DiegeticAudioSynth.get_switch_click()
		click_audio.max_distance = 5.0
		click_audio.volume_db = -8.0


func _process(delta: float) -> void:
	_effect_time += delta

	if is_cranking:
		battery_sec = minf(max_battery_sec, battery_sec + crank_charge_rate * delta)
		if is_instance_valid(crank_pivot):
			crank_pivot.rotate_x(delta * 15.0)
		if is_instance_valid(holder):
			position = grip_position + Vector3(0.0, sin(_effect_time * 32.0) * 0.008, cos(_effect_time * 32.0) * 0.006)
			rotation_degrees = grip_rotation_degrees + Vector3(sin(_effect_time * 24.0) * 2.5, 0.0, cos(_effect_time * 24.0) * 2.0)
		_crank_noise_timer += delta
		if _crank_noise_timer >= 0.35:
			_crank_noise_timer = 0.0
			NoiseBus.emit_from(self, global_position, crank_noise_radius, crank_noise_loudness, &"dynamo_crank", holder)
	else:
		_crank_noise_timer = 0.35
		if is_instance_valid(holder):
			position = position.lerp(grip_position, clampf(14.0 * delta, 0.0, 1.0))
			rotation_degrees = rotation_degrees.lerp(grip_rotation_degrees, clampf(14.0 * delta, 0.0, 1.0))

	if is_on:
		battery_sec = maxf(0.0, battery_sec - delta)
		if battery_sec <= 0.001:
			battery_sec = 0.0
			set_flashlight_on(false)
			if is_instance_valid(click_audio):
				click_audio.play()
		else:
			_update_beam_strength()

	_update_diegetic_leds()


func use_primary() -> void:
	if is_instance_valid(click_audio):
		click_audio.play()
	NoiseBus.emit_from(self, global_position, 2.5, 0.15, &"torch_click", holder)
	if battery_sec <= 0.05:
		set_flashlight_on(false)
		return
	set_flashlight_on(not is_on)


func set_alt_held(pressed: bool) -> void:
	var want_crank: bool = pressed and holder != null
	if is_cranking == want_crank:
		return
	is_cranking = want_crank
	if is_cranking:
		if is_instance_valid(crank_audio) and not crank_audio.playing:
			crank_audio.play()
		NoiseBus.emit_from(self, global_position, crank_noise_radius, crank_noise_loudness, &"dynamo_crank", holder)
	else:
		if is_instance_valid(crank_audio) and crank_audio.playing:
			crank_audio.stop()


func get_battery_ratio() -> float:
	return clampf(battery_sec / maxf(max_battery_sec, 0.01), 0.0, 1.0)


func recharge_full_silent() -> void:
	battery_sec = max_battery_sec
	_update_beam_strength()
	_update_diegetic_leds()


func set_flashlight_on(active: bool) -> void:
	is_on = active and battery_sec > 0.05
	if is_instance_valid(beam_light):
		beam_light.visible = is_on
		_update_beam_strength()
	if is_instance_valid(_lens_material):
		_lens_material.emission_enabled = is_on
		_lens_material.albedo_color = LENS_ON if is_on else LENS_OFF


func _update_beam_strength() -> void:
	if not is_instance_valid(beam_light) or not is_on:
		return
	var ratio: float = get_battery_ratio()
	var mult: float = 1.0
	if ratio < 0.22:
		var sputter: float = 0.55 + 0.45 * sin(_effect_time * 38.0) * cos(_effect_time * 21.0)
		var low_t: float = clampf(ratio / 0.22, 0.18, 1.0)
		mult = low_t * clampf(sputter, 0.22, 1.0)
	beam_light.light_energy = base_light_energy * mult
	if is_instance_valid(_lens_material):
		_lens_material.emission_energy_multiplier = 2.6 * mult


func _update_diegetic_leds() -> void:
	var ratio: float = get_battery_ratio()
	var active_bars: int = 0
	var bar_color: Color = LED_OFF

	if ratio > 0.66:
		active_bars = 3
		bar_color = LED_GREEN
	elif ratio > 0.33:
		active_bars = 2
		bar_color = LED_AMBER
	elif ratio > 0.01:
		active_bars = 1
		var blink_on: bool = true if ratio >= 0.14 else (sin(_effect_time * 16.0) > 0.0)
		bar_color = LED_RED if blink_on else LED_OFF

	if is_cranking and ratio < 0.99:
		bar_color = LED_CHARGING if active_bars <= 1 else bar_color

	for i: int in range(_led_materials.size()):
		var mat: StandardMaterial3D = _led_materials[i]
		if not is_instance_valid(mat):
			continue
		var lit: bool = (i < active_bars) and bar_color != LED_OFF
		if is_cranking and i == maxi(active_bars - 1, 0) and ratio < 0.99:
			lit = sin(_effect_time * 22.0) > -0.2
		mat.albedo_color = bar_color if lit else LED_OFF
		mat.emission = bar_color
		mat.emission_enabled = lit
		mat.emission_energy_multiplier = 2.6 if is_on or is_cranking else 1.4
